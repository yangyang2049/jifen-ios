import Foundation
import LinkCore

extension Notification.Name {
    static let commonNamesDidChange = Notification.Name("jifen.commonNamesDidChange")
}

enum CommonNamesError: Error {
    case emptyName
    case duplicateName
    case nameNotFound
}

class CommonNamesManager {
    static let shared = CommonNamesManager(userDefaults: AppTestRuntime.persistenceDefaults)

    private let userDefaults: UserDefaults
    private let teamsKey = "commonTeamNames"
    private(set) var rosterOwnerID: String?
    private var rosterKey: String {
        rosterOwnerID.map { "jifen-v3.accountTeamRosters." + $0 } ?? "jifen-v3.guestTeamRosters"
    }
    private let playersKey = "commonPlayerNames"
    private static let revisionKey = "commonNamesSyncRevisionV2"
    private static let processedWatchMutationIDsKey = "processedWatchCommonNameMutationIDsV1"
    private static let processedWatchMutationResultsKey = "processedWatchCommonNameMutationResultsV1"

    /// 「清除本地数据」必须跨重置保留的键：手表按 `revision` 单调校验手机
    /// 快照，revision 被清零后手表会静默拒绝后续所有同步（含手动立即同步）；
    /// 去重账本丢失则让在途的旧 mutation 重放复活刚清空的名单。
    static let resetPreservedKeys: [String] = [
        CommonNamesManager.revisionKey,
        CommonNamesManager.processedWatchMutationIDsKey,
        CommonNamesManager.processedWatchMutationResultsKey,
    ]

    /// 清除本地数据后将常用名同步游标递增 1，确保紧接着的「手动立即同步」
    /// 也严格高于手表已保存的旧游标（`snapshot.revision > revision`），立即清空手表缓存。
    static func advanceRevisionAfterReset(in defaults: UserDefaults) {
        let current = (defaults.object(forKey: revisionKey) as? NSNumber)?.uint64Value ?? 0
        let next = current == .max ? UInt64.max : current + 1
        defaults.set(NSNumber(value: next), forKey: revisionKey)
    }

    // Keep the local cache large enough for the server's canonical snapshot.
    // BASIC/VIP trimming remains a server policy and is reflected back after sync.
    private func maxNames(for type: NameType) -> Int {
        type == .team ? 200 : 300
    }

    /// 预制名称统一由 LinkCore.PresetCommonNames 提供（简繁英合并词库）。

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    var currentRevision: UInt64 {
        if let number = userDefaults.object(forKey: Self.revisionKey) as? NSNumber {
            return number.uint64Value
        }
        return 0
    }

    func currentSyncSnapshot() -> CommonNamesSyncSnapshot {
        CommonNamesSyncSnapshot(
            teams: getNames(type: .team),
            players: getNames(type: .player),
            revision: currentRevision
        )
    }

    private func isPresetName(_ normalized: String) -> Bool {
        PresetCommonNames.isPreset(normalized)
    }

    /// Save a name used in setup or scoring while preserving the local list order.
    func saveNameIfNeeded(_ name: String, _ type: NameType) async {
        let normalized = normalizeName(name)
        guard !normalized.isEmpty else { return }
        if isPresetName(normalized) { return }

        var names = getNames(type: type)
        let key = normalizedKey(normalized)
        if !names.contains(where: { normalizedKey($0) == key }) {
            names.insert(normalized, at: 0)
            saveNames(names, type: type)
        }
        if self === Self.shared {
            CommonDataCloudSyncManager.shared.noteNameUsed(normalized, type: type)
        }
    }

    // Get a list of common names for a given type.
    func getNames(type: NameType) -> [String] {
        let key = (type == .team) ? teamsKey : playersKey
        return userDefaults.stringArray(forKey: key) ?? []
    }

    /// Names remain the watch-compatible [String]. Roster identities and clocks
    /// live separately and are never included in a watch snapshot.
    func teamEntries() -> [SavedTeamEntry] {
        let previous = storedEntries()
        let teams = reconciledEntries(previous, names: getNames(type: .team))
        if teams != previous { storeEntries(teams) }
        return teams
    }

    func saveRoster(_ players: [TeamPlayer], for team: SavedTeamEntry) throws {
        var teams = teamEntries()
        guard team.playersOwnerId == rosterOwnerID,
              let index = teams.firstIndex(of: team) else { throw CommonNamesError.nameNotFound }
        let normalized = TeamRosterRules.normalizePlayers(players)
        guard normalized.count == players.count else { throw CommonNamesError.duplicateName }
        guard normalized != team.players else { return }
        teams[index].players = normalized
        teams[index].playersUpdatedAt = nextRosterStamp(after: team.playersUpdatedAt)
        storeEntries(teams)
        incrementRevisionAndNotify()
    }

    func selectRosterOwner(_ owner: String?, adoptGuest: Bool = false) {
        guard owner != rosterOwnerID else { return }
        let guest = adoptGuest && rosterOwnerID == nil && owner != nil ? teamEntries() : []
        rosterOwnerID = owner
        if !guest.isEmpty {
            storeEntries(reconciledEntries(guest, names: getNames(type: .team)))
            userDefaults.removeObject(forKey: "jifen-v3.guestTeamRosters")
        }
        NotificationCenter.default.post(name: .commonNamesDidChange, object: nil)
    }

    /// A switch discards the previous user's public name list. Keep only this
    /// user's *unacknowledged* roster edits for upload. Restoring a full cached
    /// list would recreate teams that were deleted on another device.
    func replaceTeamsForAccount(_ owner: String, restoringPending: Bool) {
        rosterOwnerID = owner
        let acknowledged = userDefaults.dictionary(forKey: rosterKey + ".ack") ?? [:]
        let pending = restoringPending ? storedEntries().filter { team in
            let synced = (acknowledged[team.id] as? NSNumber)?.int64Value ?? 0
            return team.playersUpdatedAt > synced
        } : []
        saveNames(pending.map(\.name), type: .team, previousTeams: pending)
    }

    func acknowledgeRosters(_ stamps: [String: Int64]) {
        var acknowledged: [String: Int64] = [:]
        for team in storedEntries() {
            let stamp = stamps[normalizedKey(team.name)] ?? 0
            if stamp > 0 && stamp == team.playersUpdatedAt {
                acknowledged[team.id] = stamp
            }
        }
        userDefaults.set(acknowledged, forKey: rosterKey + ".ack")
    }

    private func storedEntries() -> [SavedTeamEntry] {
        guard let data = userDefaults.data(forKey: rosterKey),
              let teams = try? JSONDecoder().decode([SavedTeamEntry].self, from: data) else { return [] }
        return teams.filter { $0.playersOwnerId == rosterOwnerID }
    }

    private func storeEntries(_ teams: [SavedTeamEntry]) {
        if let data = try? JSONEncoder().encode(teams) {
            userDefaults.set(data, forKey: rosterKey)
        }
    }

    private func reconciledEntries(_ previous: [SavedTeamEntry], names: [String]) -> [SavedTeamEntry] {
        var byName = Dictionary(previous.map { (normalizedKey($0.name), $0) }, uniquingKeysWith: { first, _ in first })
        return names.map { name in
            var team = byName.removeValue(forKey: normalizedKey(name)) ?? SavedTeamEntry(id: UUID().uuidString, name: name)
            team.name = name
            team.playersOwnerId = rosterOwnerID
            return team
        }
    }

    private func nextRosterStamp(after stamp: Int64) -> Int64 {
        max(Int64(Date().timeIntervalSince1970 * 1000), stamp == .max ? stamp : stamp + 1)
    }

    private func renameRoster(in teams: inout [SavedTeamEntry], from old: String, to name: String) {
        guard let index = teams.firstIndex(where: { normalizedKey($0.name) == normalizedKey(old) }) else { return }
        teams[index].name = name
        if normalizedKey(old) != normalizedKey(name) {
            // This is a new server key. Explicitly transfer even an empty roster.
            teams[index].playersUpdatedAt = nextRosterStamp(after: teams[index].playersUpdatedAt)
        }
    }

    @discardableResult
    func addTeam(_ name: String, players: [TeamPlayer]) throws -> SavedTeamEntry {
        let normalized = TeamRosterRules.normalizePlayers(players)
        guard normalized.count == players.count else { throw CommonNamesError.duplicateName }
        let teamName = try insertName(name, type: .team, players: normalized)
        guard let entry = teamEntries().first(where: { $0.name == teamName }) else { throw CommonNamesError.nameNotFound }
        return entry
    }

    @discardableResult
    func addName(_ name: String, type: NameType) throws -> String {
        try insertName(name, type: type, players: [])
    }

    private func insertName(_ name: String, type: NameType, players: [TeamPlayer]) throws -> String {
        let normalized = normalizeName(name)
        guard !normalized.isEmpty else { throw CommonNamesError.emptyName }
        var names = getNames(type: type)
        let key = normalizedKey(normalized)
        guard !isPresetName(normalized), !names.contains(where: { normalizedKey($0) == key }) else {
            throw CommonNamesError.duplicateName
        }
        names.insert(normalized, at: 0)
        let roster = ResolvedRoster(players: players, playersUpdatedAt: nextRosterStamp(after: 0))
        saveNames(names, type: type, rosters: players.isEmpty ? [:] : [key: roster])
        return normalized
    }

    func updateName(oldName: String, newName: String, type: NameType) throws {
        let oldKey = normalizedKey(normalizeName(oldName))
        let normalizedNew = normalizeName(newName)

        guard !normalizedNew.isEmpty else {
            throw CommonNamesError.emptyName
        }

        var names = getNames(type: type)
        guard let index = names.firstIndex(where: { normalizedKey($0) == oldKey }) else {
            throw CommonNamesError.nameNotFound
        }

        let newKey = normalizedKey(normalizedNew)
        let hasDuplicate = names.enumerated().contains { idx, value in
            idx != index && normalizedKey(value) == newKey
        }
        guard !hasDuplicate else {
            throw CommonNamesError.duplicateName
        }

        names[index] = normalizedNew
        if type == .team {
            var teams = teamEntries()
            renameRoster(in: &teams, from: oldName, to: normalizedNew)
            saveNames(names, type: type, previousTeams: teams)
        } else {
            saveNames(names, type: type)
        }
    }

    func addNamesBatch(_ namesInput: [String], type: NameType) -> (added: Int, skipped: Int) {
        var names = getNames(type: type)
        var existingKeys = Set(names.map { normalizedKey($0) })
        var batchKeys = Set<String>()
        var accepted: [String] = []
        var skipped = 0

        for raw in namesInput {
            let normalized = normalizeName(raw)
            if normalized.isEmpty {
                skipped += 1
                continue
            }
            if isPresetName(normalized) {
                skipped += 1
                continue
            }

            let key = normalizedKey(normalized)
            if batchKeys.contains(key) || existingKeys.contains(key) {
                skipped += 1
                continue
            }

            batchKeys.insert(key)
            existingKeys.insert(key)
            accepted.append(normalized)
        }

        if accepted.isEmpty {
            return (0, skipped)
        }

        names = accepted + names
        if names.count > maxNames(for: type) {
            names = Array(names.prefix(maxNames(for: type)))
        }

        saveNames(names, type: type)
        return (accepted.count, skipped)
    }

    func removeName(_ name: String, type: NameType) {
        var names = getNames(type: type)
        let key = normalizedKey(name)
        names.removeAll { normalizedKey($0) == key }
        saveNames(names, type: type)
    }

    func clearNames(type: NameType) {
        saveNames([], type: type)
    }

    func applyWatchMutations(_ mutations: [CommonNameMutation]) -> CommonNameMutationAcknowledgement {
        var teams = getNames(type: .team)
        var entries = teamEntries()
        var removedAt: [String: Int64] = [:]
        var players = getNames(type: .player)
        var processed = Set(userDefaults.stringArray(forKey: Self.processedWatchMutationIDsKey) ?? [])
        var processedOrder = userDefaults.stringArray(forKey: Self.processedWatchMutationIDsKey) ?? []
        var processedResults = userDefaults.dictionary(forKey: Self.processedWatchMutationResultsKey) as? [String: String] ?? [:]
        var results: [CommonNameMutationResult] = []
        var didChange = false

        for mutation in mutations {
            let id = mutation.id.uuidString
            if processed.contains(id) {
                let previousStatus = processedResults[id].flatMap(CommonNameMutationResultStatus.init(rawValue:))
                    ?? .noChange
                results.append(.init(mutationId: mutation.id, status: previousStatus))
                continue
            }

            let status: CommonNameMutationResultStatus
            switch mutation.nameType {
            case .team:
                status = apply(mutation, to: &teams)
                if status == .applied {
                    switch mutation.kind {
                    case .rename:
                        if let old = mutation.originalName, let new = mutation.newName {
                            renameRoster(in: &entries, from: old, to: normalizeWatchMutationName(new))
                        }
                    case .delete:
                        let key = normalizedKey(mutation.originalName ?? "")
                        if let index = entries.firstIndex(where: { normalizedKey($0.name) == key }) {
                            removedAt[key] = nextRosterStamp(after: entries.remove(at: index).playersUpdatedAt)
                        }
                    case .add:
                        let name = normalizeWatchMutationName(mutation.newName ?? "")
                        entries.append(SavedTeamEntry(id: UUID().uuidString, name: name,
                                                      playersUpdatedAt: removedAt[normalizedKey(name)] ?? 0,
                                                      playersOwnerId: rosterOwnerID))
                    }
                }
            case .player:
                status = apply(mutation, to: &players)
            }
            if status == .applied {
                didChange = true
            }
            results.append(.init(mutationId: mutation.id, status: status))
            processed.insert(id)
            processedOrder.append(id)
            processedResults[id] = status.rawValue
        }

        if processedOrder.count > 500 {
            processedOrder = Array(processedOrder.suffix(500))
        }
        let retainedIDs = Set(processedOrder)
        processedResults = processedResults.filter { retainedIDs.contains($0.key) }
        userDefaults.set(processedOrder, forKey: Self.processedWatchMutationIDsKey)
        userDefaults.set(processedResults, forKey: Self.processedWatchMutationResultsKey)

        if didChange {
            let retained = Array(teams.prefix(maxNames(for: .team)))
            userDefaults.set(retained, forKey: teamsKey)
            storeEntries(reconciledEntries(entries, names: retained))
            userDefaults.set(Array(players.prefix(maxNames(for: .player))), forKey: playersKey)
            incrementRevisionAndNotify()
        }

        return CommonNameMutationAcknowledgement(
            snapshot: currentSyncSnapshot(),
            results: results
        )
    }

    private func apply(
        _ mutation: CommonNameMutation,
        to names: inout [String]
    ) -> CommonNameMutationResultStatus {
        switch mutation.kind {
        case .add:
            guard let raw = mutation.newName else { return .invalid }
            let value = normalizeWatchMutationName(raw)
            guard !value.isEmpty, !isPresetName(value) else { return .invalid }
            if names.contains(where: { normalizedKey($0) == normalizedKey(value) }) {
                return .noChange
            }
            names.insert(value, at: 0)
            return .applied

        case .delete:
            guard let raw = mutation.originalName else { return .invalid }
            let key = normalizedKey(raw)
            guard !key.isEmpty else { return .invalid }
            let before = names.count
            names.removeAll { normalizedKey($0) == key }
            return names.count == before ? .noChange : .applied

        case .rename:
            guard let oldRaw = mutation.originalName,
                  let newRaw = mutation.newName else { return .invalid }
            let oldKey = normalizedKey(oldRaw)
            guard !oldKey.isEmpty else { return .invalid }
            let newValue = normalizeWatchMutationName(newRaw)
            guard !newValue.isEmpty, !isPresetName(newValue) else { return .invalid }
            let newKey = normalizedKey(newValue)
            guard let oldIndex = names.firstIndex(where: { normalizedKey($0) == oldKey }) else {
                return names.contains(where: { normalizedKey($0) == newKey }) ? .noChange : .conflict
            }
            if let duplicateIndex = names.firstIndex(where: { normalizedKey($0) == newKey }),
               duplicateIndex != oldIndex {
                return .conflict
            }
            if normalizedKey(names[oldIndex]) == newKey, names[oldIndex] == newValue {
                return .noChange
            }
            names[oldIndex] = newValue
            return .applied
        }
    }

    private func saveNames(
        _ names: [String], type: NameType,
        rosters: [String: ResolvedRoster] = [:], previousTeams: [SavedTeamEntry]? = nil
    ) {
        let key = (type == .team) ? teamsKey : playersKey
        let retained = Array(names.prefix(maxNames(for: type)))
        if type == .team {
            var teams = reconciledEntries(previousTeams ?? storedEntries(), names: retained)
            for index in teams.indices {
                guard let roster = rosters[normalizedKey(teams[index].name)] else { continue }
                teams[index].players = roster.players ?? []
                teams[index].playersUpdatedAt = roster.playersUpdatedAt ?? 0
            }
            storeEntries(teams)
        }
        userDefaults.set(retained, forKey: key)
        incrementRevisionAndNotify()
    }

    /// Replaces the canonical list returned by the backend. The same write
    /// path increments the Watch revision so phone, cloud and Watch converge.
    func replaceNamesFromCloud(_ names: [String], type: NameType, rosters: [String: ResolvedRoster] = [:]) {
        let normalized = names
            .map(normalizeName)
            .filter { !$0.isEmpty && !isPresetName($0) }
        var seen = Set<String>()
        let deduplicated = normalized.filter {
            seen.insert(normalizedKey($0)).inserted
        }
        saveNames(deduplicated, type: type, rosters: rosters)
    }

    private func incrementRevisionAndNotify() {
        let nextRevision = currentRevision == .max ? UInt64.max : currentRevision + 1
        userDefaults.set(NSNumber(value: nextRevision), forKey: Self.revisionKey)
        NotificationCenter.default.post(name: .commonNamesDidChange, object: nil)
    }

    private func normalizeWatchMutationName(_ raw: String) -> String {
        String(normalizeName(raw).prefix(24))
    }

    private func normalizeName(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func normalizedKey(_ raw: String) -> String {
        normalizeName(raw).lowercased()
    }
}
