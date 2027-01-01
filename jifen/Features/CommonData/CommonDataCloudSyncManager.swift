import Combine
import Foundation
import LinkCore
import Observation

nonisolated enum CommonDataSyncPhase: String, Codable, Sendable {
    case signedOut
    case idle
    case queued
    case syncing
    case synced
    case failed
}

nonisolated struct CommonDataLimits: Codable, Equatable, Sendable {
    var TEAM: Int = 50
    var PLAYER: Int = 150
    var PLACE: Int = 50
}

nonisolated struct CloudNameRecord: Codable, Hashable, Sendable {
    var type: String
    var name: String
    var useCount: Int
    var lastUsed: Int64
    var createTime: Int64
    var updatedAt: Int64
    var players: [TeamPlayer]?
    var playersUpdatedAt: Int64?

    mutating func captureRoster(_ team: SavedTeamEntry?, owner: String, deletedAt: Int64? = nil) {
        guard type == "TEAM", let team, team.playersOwnerId == owner else {
            players = nil
            playersUpdatedAt = nil
            return
        }
        if team.playersUpdatedAt > 0 {
            players = team.players
            playersUpdatedAt = team.playersUpdatedAt
        } else if let deletedAt {
            // Deleting and re-adding before the next push cancels the name
            // tombstone, but still needs to clear the old roster on the server.
            players = []
            playersUpdatedAt = deletedAt
        } else if players?.isEmpty != true {
            players = nil
            playersUpdatedAt = nil
        }
        updatedAt = max(updatedAt, playersUpdatedAt ?? 0)
    }

    func resolvedRoster(previous: SavedTeamEntry?) -> ResolvedRoster {
        TeamRosterRules.resolveRoster(
            incomingPlayers: players,
            incomingPlayersUpdatedAt: playersUpdatedAt,
            recordUpdatedAt: updatedAt,
            previousPlayers: previous?.players,
            previousPlayersUpdatedAt: previous?.playersUpdatedAt
        )
    }
}

nonisolated private struct CloudPlaceRecord: Codable, Hashable, Sendable {
    var name: String
    var useCount: Int
    var lastUsed: Int64
    var createTime: Int64
    var updatedAt: Int64
}

nonisolated private struct DeletedCloudName: Codable, Hashable, Sendable {
    var type: String
    var name: String
    var deletedAt: Int64
}

nonisolated private struct DeletedCloudPlace: Codable, Hashable, Sendable {
    var name: String
    var deletedAt: Int64
}

nonisolated private struct CommonDataSnapshot: Codable, Sendable {
    var names: [CloudNameRecord]
    var places: [CloudPlaceRecord]
    var limits: CommonDataLimits?
    var trimmed: Trimmed?
    var serverTime: Int64?

    struct Trimmed: Codable, Sendable {
        var total: Int
    }
}

nonisolated private struct CommonDataSyncRequest: Encodable, Sendable {
    var names: [CloudNameRecord]
    var places: [CloudPlaceRecord]
    var deletedNames: [DeletedCloudName]
    var deletedPlaces: [DeletedCloudPlace]
}

nonisolated private struct PersistedCommonDataState: Codable {
    var ownerUserId: String?
    var names: [CloudNameRecord] = []
    var places: [CloudPlaceRecord] = []
    var deletedNames: [DeletedCloudName] = []
    var deletedPlaces: [DeletedCloudPlace] = []
    var lastSyncAt: Int64 = 0
    var limits = CommonDataLimits()
}

nonisolated struct CommonDataRateLimit: LocalizedError {
    var error: APIClientError
    var retryAfterSeconds: Double?
    var errorDescription: String? { error.errorDescription }

    func delay(attempt: Int, backoff: UInt64) -> UInt64 {
        let wait = retryAfterSeconds.flatMap { $0.isFinite ? UInt64(min(max(ceil($0), 1), 60)) : nil }
        return attempt == 0 ? (wait ?? 2) : max(wait ?? 0, backoff)
    }
}

nonisolated struct CommonDataSyncEpoch: Equatable, Sendable {
    let userId: String
    let sessionRevision: UInt64
    let mutationRevision: UInt64

    func belongsTo(userId: String?, sessionRevision: UInt64) -> Bool {
        self.userId == userId && self.sessionRevision == sessionRevision
    }

    func canApply(userId: String?, sessionRevision: UInt64, mutationRevision: UInt64) -> Bool {
        belongsTo(userId: userId, sessionRevision: sessionRevision)
            && self.mutationRevision == mutationRevision
    }
}

nonisolated enum CommonDataAccountLinkError: Error { case quota }

nonisolated private struct CommonDataAccountLinkPause: Equatable {
    let context: WechatBindingSessionContext
    let sessionRevision: UInt64
    let paused: Bool
}

@MainActor
@Observable
final class CommonDataCloudSyncManager {
    static let shared = CommonDataCloudSyncManager()

    private(set) var phase: CommonDataSyncPhase = .signedOut
    private(set) var lastSyncAt: Date?
    private(set) var lastError: String?
    private(set) var limits = CommonDataLimits()
    private(set) var lastTrimmedTotal = 0

    let commonNames: CommonNamesManager
    private let client: APIClient
    private let defaults: UserDefaults
    private let storageKey = "jifen-v3.commonDataCloudState"
    private var state: PersistedCommonDataState
    private var activeUserId: String?
    private var activeAuthRevision: UInt64?
    private var inFlight = false
    private var pendingAfterFlight = false
    private var applyingRemote = false
    private var retryIndex = 0
    private var sessionRevision: UInt64 = 0
    private var accountLinkPause: CommonDataAccountLinkPause?
    private var localMutationRevision: UInt64 = 0
    private var scheduledTask: Task<Void, Never>?
    private var needsInitialPullUserId: String?
    private var cancellables = Set<AnyCancellable>()
    private let retryDelays: [UInt64] = [15, 60, 300]

    init(client: APIClient = .shared, defaults: UserDefaults = .standard) {
        commonNames = defaults === UserDefaults.standard ? .shared : CommonNamesManager(userDefaults: defaults)
        self.client = client
        self.defaults = defaults
        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(PersistedCommonDataState.self, from: data) {
            state = decoded
            limits = decoded.limits
            lastSyncAt = decoded.lastSyncAt > 0 ? Date(timeIntervalSince1970: Double(decoded.lastSyncAt) / 1000) : nil
        } else {
            state = PersistedCommonDataState()
        }
        NotificationCenter.default.publisher(for: .commonNamesDidChange)
            .merge(with: NotificationCenter.default.publisher(for: .commonPlacesDidChange))
            .sink { [weak self] _ in self?.localDataChanged() }
            .store(in: &cancellables)
    }

    func sessionDidChange(userId: String?) async {
        scheduledTask?.cancel()
        sessionRevision &+= 1
        accountLinkPause = nil
        activeUserId = userId
        activeAuthRevision = nil
        // Change scope before the first suspension so a new account can
        // never briefly edit or capture the previous account's lineup.
        let switching = userId != nil && state.ownerUserId != nil && state.ownerUserId != userId
        if switching, let userId {
            needsInitialPullUserId = userId
            replaceLocalDataForAccount(userId, restoringPending: true)
        } else {
            if userId == nil { needsInitialPullUserId = nil }
            applyingRemote = true
            commonNames.selectRosterOwner(userId, adoptGuest: state.ownerUserId == nil)
            applyingRemote = false
        }
        guard let userId else {
            phase = .signedOut
            return
        }
        if state.ownerUserId == nil {
            state.ownerUserId = userId
            persist()
        }
        let generation = sessionRevision
        let authRevision = await client.authSessionRevision()
        guard sessionRevision == generation, activeUserId == userId else { return }
        activeAuthRevision = authRevision
        if switching {
            if commonNames.getNames(type: .team).isEmpty && state.deletedNames.isEmpty {
                await pullAndReplace(for: userId)
            } else {
                await syncNow(reason: "resume_rosters", force: true)
            }
            return
        }
        try? await Task.sleep(for: .seconds(1))
        guard !Task.isCancelled, sessionRevision == generation, activeUserId == userId, accountLinkPause == nil else { return }
        await syncNow(reason: "session", force: true)
    }

    /// Flush before the server takes its preview, then freeze local deltas.
    /// The checkpoint also preserves unsynced/tombstone state for manual recovery.
    func pauseForAccountLink(context: WechatBindingSessionContext) async throws {
        if accountLinkPause?.context == context, accountLinkPause?.paused == true {
            try await validateAccountLinkPause(context)
            return
        }
        guard activeUserId == context.accountID, accountLinkPause == nil else { throw CancellationError() }
        // Register ownership before the first suspension so closing the sheet
        // can invalidate a pause that is still waiting for an in-flight sync.
        accountLinkPause = .init(context: context, sessionRevision: sessionRevision, paused: false)
        do {
            try await validateAccountLinkPause(context)
            let deadline = Date().addingTimeInterval(25)
            while inFlight {
                guard Date() < deadline else { throw URLError(.timedOut) }
                try await Task.sleep(for: .milliseconds(100))
                try await validateAccountLinkPause(context)
            }
            captureLocalChanges()
            let original = state
            if let checkpoint = try? JSONEncoder().encode(original) {
                defaults.set(checkpoint, forKey: "jifen-v3.commonDataLinkArchive." + context.accountID)
            }
            guard original.names.filter({ $0.type == "TEAM" }).count <= limits.TEAM,
                  original.names.filter({ $0.type == "PLAYER" }).count <= limits.PLAYER,
                  original.places.count <= limits.PLACE else { throw CommonDataAccountLinkError.quota }
            await syncNow(reason: "account_link", force: true)
            try await validateAccountLinkPause(context)
            guard phase == .synced else { throw URLError(.cannotConnectToHost) }
            if lastTrimmedTotal > 0 {
                // Only the still-current source session may restore its checkpoint.
                applyingRemote = true
                commonNames.replaceNamesFromCloud(
                    original.names.filter { $0.type == "TEAM" }.map(\.name), type: .team,
                    rosters: resolvedRosters(original.names, previous: [])
                )
                commonNames.replaceNamesFromCloud(original.names.filter { $0.type == "PLAYER" }.map(\.name), type: .player)
                CommonPlacesManager.shared.replacePlacesFromCloud(original.places.map(\.name))
                applyingRemote = false
                state = original
                persist()
                throw CommonDataAccountLinkError.quota
            }
            scheduledTask?.cancel()
            scheduledTask = nil
            sessionRevision &+= 1
            accountLinkPause = .init(context: context, sessionRevision: sessionRevision, paused: true)
            pendingAfterFlight = false
            activeUserId = nil
        } catch {
            if accountLinkPause?.context == context { accountLinkPause = nil }
            throw error
        }
    }

    private func validateAccountLinkPause(_ context: WechatBindingSessionContext) async throws {
        try Task.checkCancellation()
        guard let pause = accountLinkPause, pause.context == context,
              pause.sessionRevision == sessionRevision else { throw CancellationError() }
        let authRevision = await client.authSessionRevision()
        guard accountLinkPause == pause, sessionRevision == pause.sessionRevision,
              authRevision == context.authRevision,
              pause.paused ? (activeUserId == nil && state.ownerUserId == context.accountID)
                           : activeUserId == context.accountID else { throw CancellationError() }
        try Task.checkCancellation()
    }

    func cancelAccountLink(context: WechatBindingSessionContext) async {
        guard let pause = accountLinkPause, pause.context == context else { return }
        accountLinkPause = nil
        guard pause.paused, pause.sessionRevision == sessionRevision,
              activeUserId == nil, state.ownerUserId == context.accountID else { return }
        let authRevision = await client.authSessionRevision()
        guard accountLinkPause == nil, sessionRevision == pause.sessionRevision,
              authRevision == context.authRevision, activeUserId == nil else { return }
        await sessionDidChange(userId: context.accountID)
    }

    /// Pull the committed cloud baseline before allowing any old local deletion
    /// delta to run, including when the selected master has the same ID.
    func completeAccountLink(userID: String, context: WechatBindingSessionContext) async throws {
        guard let pause = accountLinkPause, pause.context == context, pause.paused,
              pause.sessionRevision == sessionRevision, activeUserId == nil,
              state.ownerUserId == context.accountID else { throw CancellationError() }
        accountLinkPause = nil
        scheduledTask?.cancel()
        sessionRevision &+= 1
        let generation = sessionRevision
        let authRevision = await client.authSessionRevision()
        guard sessionRevision == generation else { throw CancellationError() }
        activeUserId = userID
        activeAuthRevision = authRevision
        pendingAfterFlight = false
        needsInitialPullUserId = userID
        replaceLocalDataForAccount(userID)
        await pullAndReplace(for: userID)
    }

    func forceSync() async {
        await syncNow(reason: "manual", force: true)
    }

    func appBecameActive() {
        guard activeUserId != nil else { return }
        if let lastSyncAt, Date().timeIntervalSince(lastSyncAt) < 5 * 60 { return }
        schedule(reason: "foreground", delaySeconds: 0)
    }

    /// 常用名 / 队伍名列表每次进入时立即向云端同步，不受前台 5 分钟节流限制，
    /// 避免刚在另一台设备新增的名字要等节流窗口结束才出现（对齐安卓重进列表即刷新）。
    func refreshOnPageAppear() {
        guard activeUserId != nil else { return }
        if inFlight {
            pendingAfterFlight = true
            return
        }
        schedule(reason: "page_appear", delaySeconds: 0)
    }

    func noteNameUsed(_ name: String, type: NameType) {
        guard activeUserId != nil, !applyingRemote else { return }
        let key = normalized(name)
        if let index = state.names.firstIndex(where: { $0.type == cloudType(type) && normalized($0.name) == key }) {
            localMutationRevision &+= 1
            if state.names[index].useCount < Int(Int32.max) {
                state.names[index].useCount += 1
            }
            state.names[index].lastUsed = nowMillis
            state.names[index].updatedAt = max(nowMillis, state.names[index].playersUpdatedAt ?? 0)
            persist()
            schedule(reason: "name_used")
        }
    }

    func notePlaceUsed(_ name: String) {
        guard activeUserId != nil, !applyingRemote else { return }
        let key = normalized(name)
        if let index = state.places.firstIndex(where: { normalized($0.name) == key }) {
            localMutationRevision &+= 1
            if state.places[index].useCount < Int(Int32.max) {
                state.places[index].useCount += 1
            }
            state.places[index].lastUsed = nowMillis
            state.places[index].updatedAt = nowMillis
            persist()
            schedule(reason: "place_used")
        }
    }

    private func localDataChanged() {
        guard !applyingRemote, activeUserId != nil else { return }
        localMutationRevision &+= 1
        captureLocalChanges()
        schedule(reason: "local_change")
    }

    private func schedule(reason: String, delaySeconds: UInt64 = 1) {
        phase = .queued
        scheduledTask?.cancel()
        scheduledTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Double(delaySeconds) + (delaySeconds == 1 ? 0.5 : 0)))
            guard !Task.isCancelled else { return }
            await self?.syncNow(reason: reason)
        }
    }

    private func syncNow(reason: String, force: Bool = false) async {
        guard let userId = activeUserId, let authRevision = activeAuthRevision else { phase = .signedOut; return }
        if inFlight {
            pendingAfterFlight = true
            return
        }
        if needsInitialPullUserId == userId || (!force && state.ownerUserId != userId) {
            await pullAndReplace(for: userId)
            return
        }
        inFlight = true
        phase = .syncing
        lastError = nil
        captureLocalChanges()
        let requestEpoch = CommonDataSyncEpoch(
            userId: userId,
            sessionRevision: sessionRevision,
            mutationRevision: localMutationRevision
        )
        let request = CommonDataSyncRequest(
            names: Array(state.names.prefix(500)),
            places: Array(state.places.prefix(500)),
            deletedNames: Array(state.deletedNames.prefix(500)),
            deletedPlaces: Array(state.deletedPlaces.prefix(500))
        )
        do {
            let snapshot: CommonDataSnapshot = try await client.request(
                "/api/common-data/sync",
                method: .post,
                body: request,
                requiresAuth: true, expectedAuthRevision: authRevision
            )
            // An A-account response may arrive after the user has switched to
            // B. Never apply it, and never let it seed B's follow-up request.
            if requestEpoch.canApply(
                userId: activeUserId,
                sessionRevision: sessionRevision,
                mutationRevision: localMutationRevision
            ) {
                apply(snapshot, ownerUserId: userId)
                retryIndex = 0
                phase = .synced
            } else if requestEpoch.belongsTo(userId: activeUserId, sessionRevision: sessionRevision) {
                // Local edits made during the request stay authoritative until
                // the immediate follow-up round merges them with the cloud.
                pendingAfterFlight = true
            }
        } catch {
            if requestEpoch.belongsTo(userId: activeUserId, sessionRevision: sessionRevision) {
                lastError = error.localizedDescription
                phase = .failed
                let delay = nextRetryDelay(for: error)
                schedule(reason: "retry_\(reason)", delaySeconds: delay)
            }
        }
        inFlight = false
        if pendingAfterFlight {
            pendingAfterFlight = false
            // 换号后不能强制 POST：新账号的第一次同步必须先只读拉取，再合并本地数据。
            if let nextUser = activeUserId, needsInitialPullUserId == nextUser {
                await pullAndReplace(for: nextUser)
            } else {
                await syncNow(reason: "followup", force: activeUserId == userId)
            }
        }
    }

    private func nextRetryDelay(for error: Error) -> UInt64 {
        let backoff = retryDelays[min(retryIndex, retryDelays.count - 1)]
        defer { retryIndex = min(retryIndex + 1, retryDelays.count - 1) }
        return (error as? CommonDataRateLimit)?.delay(attempt: retryIndex, backoff: backoff) ?? backoff
    }

    private func pullAndReplace(for userId: String) async {
        guard let authRevision = activeAuthRevision, userId == activeUserId else { return }
        guard !inFlight else { pendingAfterFlight = true; return }
        inFlight = true
        phase = .syncing
        let requestEpoch = CommonDataSyncEpoch(
            userId: userId,
            sessionRevision: sessionRevision,
            mutationRevision: localMutationRevision
        )
        do {
            let snapshot: CommonDataSnapshot = try await client.request(
                "/api/common-data",
                requiresAuth: true, expectedAuthRevision: authRevision
            )
            if requestEpoch.canApply(
                userId: activeUserId,
                sessionRevision: sessionRevision,
                mutationRevision: localMutationRevision
            ) {
                apply(snapshot, ownerUserId: userId)
                if needsInitialPullUserId == userId {
                    needsInitialPullUserId = nil
                }
                retryIndex = 0
                phase = .synced
                lastError = nil
            } else if requestEpoch.belongsTo(userId: activeUserId, sessionRevision: sessionRevision) {
                if needsInitialPullUserId == userId {
                    needsInitialPullUserId = nil
                }
                pendingAfterFlight = true
            }
        } catch {
            if requestEpoch.belongsTo(userId: activeUserId, sessionRevision: sessionRevision) {
                phase = .failed
                lastError = error.localizedDescription
                let delay = nextRetryDelay(for: error)
                schedule(reason: "account_switch_retry", delaySeconds: delay)
            }
        }
        inFlight = false
        if pendingAfterFlight {
            pendingAfterFlight = false
            if let nextUser = activeUserId, needsInitialPullUserId == nextUser {
                await pullAndReplace(for: nextUser)
            } else {
                await syncNow(reason: "pull_followup", force: activeUserId == userId)
            }
        }
    }

    /// Account-scoped common data must never remain visible after switching
    /// users, including while the new account's first pull is offline.
    private func replaceLocalDataForAccount(_ userId: String, restoringPending: Bool = false) {
        let key = "jifen-v3.pendingTeamDeletes."
        if restoringPending, let outgoing = state.ownerUserId,
           let data = try? JSONEncoder().encode(state.deletedNames.filter { $0.type == "TEAM" }) {
            defaults.set(data, forKey: key + outgoing)
        }
        applyingRemote = true
        commonNames.replaceTeamsForAccount(userId, restoringPending: restoringPending)
        commonNames.replaceNamesFromCloud([], type: .player)
        CommonPlacesManager.shared.replacePlacesFromCloud([])
        applyingRemote = false
        state = PersistedCommonDataState(ownerUserId: userId)
        if restoringPending, let data = defaults.data(forKey: key + userId),
           let deleted = try? JSONDecoder().decode([DeletedCloudName].self, from: data) {
            state.deletedNames = deleted
        }
        limits = state.limits
        lastSyncAt = nil
        lastTrimmedTotal = 0
        retryIndex = 0
        lastError = nil
        persist()
        defaults.removeObject(forKey: key + userId)
    }

    private func apply(_ snapshot: CommonDataSnapshot, ownerUserId: String) {
        applyingRemote = true
        let rosters = resolvedRosters(snapshot.names, previous: commonNames.teamEntries())
        for type in [NameType.team, .player] {
            let serverNames = snapshot.names.filter { $0.type == cloudType(type) }.map(\.name)
            commonNames.replaceNamesFromCloud(
                retainingLocalOrder(commonNames.getNames(type: type), server: serverNames),
                type: type, rosters: type == .team ? rosters : [:]
            )
        }
        // A tied, nonempty response does not acknowledge a pending clear.
        // Compare the actual payload as well as its independent timestamp.
        var acknowledged: [String: Int64] = [:]
        for record in snapshot.names where record.type == "TEAM" {
            let key = normalized(record.name)
            let remote = record.resolvedRoster(previous: nil)
            if remote == rosters[key] { acknowledged[key] = remote.playersUpdatedAt }
        }
        commonNames.acknowledgeRosters(acknowledged)
        let places = CommonPlacesManager.shared
        places.replacePlacesFromCloud(retainingLocalOrder(places.getAllPlaces().map(\.name), server: snapshot.places.map(\.name)))
        applyingRemote = false
        let now = snapshot.serverTime ?? nowMillis
        state = PersistedCommonDataState(
            ownerUserId: ownerUserId,
            names: snapshot.names,
            places: snapshot.places,
            deletedNames: [],
            deletedPlaces: [],
            lastSyncAt: now,
            limits: snapshot.limits ?? state.limits
        )
        limits = state.limits
        lastTrimmedTotal = snapshot.trimmed?.total ?? 0
        lastSyncAt = Date(timeIntervalSince1970: Double(now) / 1000)
        persist()
    }

    private func resolvedRosters(_ records: [CloudNameRecord], previous: [SavedTeamEntry]) -> [String: ResolvedRoster] {
        let local = Dictionary(previous.map { (normalized($0.name), $0) }, uniquingKeysWith: { first, _ in first })
        var result: [String: ResolvedRoster] = [:]
        for record in records where record.type == "TEAM" {
            let key = normalized(record.name)
            result[key] = record.resolvedRoster(previous: local[key])
        }
        return result
    }

    private func retainingLocalOrder(_ local: [String], server: [String]) -> [String] {
        var namesByKey = Dictionary(server.map { (normalized($0), $0) }, uniquingKeysWith: { first, _ in first })
        let retained = local.compactMap { namesByKey.removeValue(forKey: normalized($0)) }
        return retained + server.compactMap { namesByKey.removeValue(forKey: normalized($0)) }
    }

    private func captureLocalChanges() {
        let now = nowMillis
        guard let owner = activeUserId, commonNames.rosterOwnerID == owner else { return }
        let localNames: [(String, String, SavedTeamEntry?)] =
            commonNames.teamEntries().map { ("TEAM", $0.name, $0) } +
            commonNames.getNames(type: .player).map { ("PLAYER", $0, nil) }
        let localNameKeys = Set(localNames.map { "\($0.0)::\(normalized($0.1))" })
        let oldNames = state.names
        for (type, name, team) in localNames {
            let key = "\(type)::\(normalized(name))"
            let index: Int
            if let existing = state.names.firstIndex(where: { "\($0.type)::\(normalized($0.name))" == key }) {
                index = existing
                if state.names[index].name != name {
                    state.names[index].name = name
                    state.names[index].updatedAt = now
                }
            } else {
                index = state.names.count
                state.names.append(.init(type: type, name: name, useCount: 0, lastUsed: 0, createTime: now, updatedAt: now))
            }
            let deletion = state.deletedNames.first { $0.type == type && normalized($0.name) == normalized(name) }
            state.names[index].captureRoster(team, owner: owner, deletedAt: deletion?.deletedAt)
            state.deletedNames.removeAll { $0.type == type && normalized($0.name) == normalized(name) }
        }
        for old in oldNames where !localNameKeys.contains("\(old.type)::\(normalized(old.name))") {
            if !state.deletedNames.contains(where: { $0.type == old.type && normalized($0.name) == normalized(old.name) }) {
                state.deletedNames.append(.init(type: old.type, name: old.name, deletedAt: max(now, old.playersUpdatedAt ?? 0)))
            }
        }
        state.names.removeAll { !localNameKeys.contains("\($0.type)::\(normalized($0.name))") }

        let localPlaces = CommonPlacesManager.shared.getAllPlaces().map(\.name)
        let localPlaceKeys = Set(localPlaces.map(normalized))
        let oldPlaces = state.places
        for name in localPlaces {
            if let index = state.places.firstIndex(where: { normalized($0.name) == normalized(name) }) {
                if state.places[index].name != name {
                    state.places[index].name = name
                    state.places[index].updatedAt = now
                }
            } else {
                state.places.append(.init(name: name, useCount: 0, lastUsed: 0, createTime: now, updatedAt: now))
            }
            state.deletedPlaces.removeAll { normalized($0.name) == normalized(name) }
        }
        for old in oldPlaces where !localPlaceKeys.contains(normalized(old.name)) {
            if !state.deletedPlaces.contains(where: { normalized($0.name) == normalized(old.name) }) {
                state.deletedPlaces.append(.init(name: old.name, deletedAt: now))
            }
        }
        state.places.removeAll { !localPlaceKeys.contains(normalized($0.name)) }
        persist()
    }

    private var nowMillis: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
    private func cloudType(_ type: NameType) -> String { type == .team ? "TEAM" : "PLAYER" }
    private func normalized(_ value: String) -> String {
        value.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }
    private func persist() {
        if let data = try? JSONEncoder().encode(state) { defaults.set(data, forKey: storageKey) }
    }
}

