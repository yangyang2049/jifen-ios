import Foundation
import LinkCore
import LinkSync
import Observation
import RecordCore
import ScoreCore

struct LinkedSetupRequest: Codable, Equatable {
    let handle: LinkedMatchHandle
    let messageId: UUID
    let setup: LinkedScoreboardSetup
    var senderEpochMilliseconds: Int64 = 0
    /// Capability intersection negotiated from the request envelope.
    var peerCapabilities: Set<LinkCapability> = []

    var sessionId: UUID { handle.sessionId }
}
struct LinkedSnapshotUpdate: Equatable {
    let sessionId: UUID
    let revision: UInt64
    var matchGeneration: UInt64 = 1
    let snapshot: LinkedScoreboardSnapshot
    var detailedActions: [DetailedScoreAction]
    var removedActionIDs: Set<UUID> = []

    func beginsMatch(after previous: Self?) -> Bool {
        guard let previous, previous.sessionId == sessionId else { return false }
        return previous.matchGeneration < matchGeneration
    }
}


enum WatchPhoneLinkTestState: Equatable {
    case idle
    case testing
    case success
    case failed
}

enum WatchPhoneLinkTestFailure: Equatable {
    case inactive
    case unreachable
    case sendFailed
    case timedOut
}

enum WatchCommonNamesSyncRequestResult: Equatable {
    case requested
    case queuedUntilPhoneAvailable
    case connectionInactive
    case failed
}

struct WatchPhoneLinkProbeTracker: Equatable {
    static let timeoutSeconds: TimeInterval = 8
    private(set) var activeProbeID: UUID?

    mutating func start(_ probeID: UUID) {
        activeProbeID = probeID
    }

    mutating func accept(_ probeID: UUID) -> Bool {
        guard activeProbeID == probeID else { return false }
        activeProbeID = nil
        return true
    }

    mutating func accept(sessionID: UUID, probeID: UUID) -> Bool {
        guard sessionID == probeID else { return false }
        return accept(probeID)
    }

    mutating func timeout(_ probeID: UUID) -> Bool {
        accept(probeID)
    }

    mutating func cancel() {
        activeProbeID = nil
    }

    static func canStart(with status: WatchConnectivityStatus) -> Bool {
        status.isActivated && status.isReachable
    }
}

@MainActor
@Observable
final class WatchLinkService {
    /// Pending setup awaiting user confirm (does not auto-open).
    var pendingConfirmRequest: LinkedSetupRequest?
    /// After accept, active linked setup for scoreboard routing.
    var acceptedSetup: LinkedSetupRequest?
    var latestSnapshot: LinkedSnapshotUpdate?
    /// 联动会话恒为 `.shared`：两端都能计分，不再有主控/跟随角色。
    var connectivityStatus: WatchConnectivityStatus
    var phoneLinkTestState: WatchPhoneLinkTestState = .idle
    var phoneLinkTestFailure: WatchPhoneLinkTestFailure?
    var lastCommunicationAtEpochMilliseconds: Int64
    var commonNamesSyncFailed = false
    var lastLinkErrorMessage: String?

    let transport: any WatchLinkTransport
    let contextStore: any LinkDataStore
    let outboxStore: any LinkDataStore
    let standaloneRecords: WatchRecordManager
    let clock: any LinkClock
    let recordSink: any WatchLinkRecordSink
    let intentStore: FileLinkDataStore
    @ObservationIgnored lazy var intentSessionEngine: LinkSessionEngine = {
        let transport = self.transport
        return LinkSessionEngine(localPeer: .watch, transport: transport, clock: clock) { data, kind in
            try transport.transferFileData(data, metadata: [
                WatchConnectivityTransport.transferFileKindKey: kind.rawValue
            ])
        }
    }()
    @ObservationIgnored lazy var intentSync: WatchLinkIntentSync = {
        let sync = WatchLinkIntentSync(service: self, store: intentStore)
        sync.onMatchStarted = { [weak self] handle, setup in
            guard let self else { throw CancellationError() }
            try installAuthoritativeIntentStart(handle: handle, setup: setup)
        }
        return sync
    }()

    var sequence: UInt64 = 0
    var sessionMachine: LinkSessionStateMachine?
    var negotiatedPeerCapabilities: Set<LinkCapability> = []
    var peerSupportsFileTransfer: Bool { negotiatedPeerCapabilities.contains(.fileTransfer) }

    var publishedFinishedMatchIds: Set<UUID> = []
    var activeSessionId: UUID?
    var activeHandle: LinkedMatchHandle?
    var activeRevision: UInt64 = 0
    var activeGameType: GameType?
    var activeSetup: LinkedScoreboardSetup?
    var mergedDetailedActions: [DetailedScoreAction] = []
    var ackRetryTask: Task<Void, Never>?
    @ObservationIgnored var recordRetryTask: Task<Void, Never>?
    let pendingWatchRecordsKey = "watch_pending_record_transfers_v1"
    var pendingWatchRecords: [WatchRecordTransferPayload] = []
    var lastQueuedCommonNameMutationIDs: [UUID] = []
    var probeTracker = WatchPhoneLinkProbeTracker()
    var probeTimeoutTask: Task<Void, Never>?
    let lastCommunicationAtKey = "watch_phone_link_last_communication_at_v1"
    let contextKey = "watch_intent_active_context"
    let pendingSessionEndsKey = "watch_link_pending_session_ends"
    let stagedSetupKey = "watch_link_staged_setup"
    let remoteSessionEndsKey = "watch_link_remote_session_ends"
    var stagedSetup: LinkedSetupRequest?
    var pendingRemoteSessionEnds: [LinkedMatchHandle: LinkEnvelope<EmptyLinkPayload>] = [:]
    var pendingSessionEnds: [LinkPendingSessionEnd] = []
    var pendingSessionEndInFlight: Set<UUID> = []

    convenience init() {
        self.init(transport: WatchConnectivityTransport(), recoveryStore: .shared)
    }

    init(
        transport: any WatchLinkTransport,
        contextStore: any LinkDataStore = WatchStorageContainer.shared.linkDataStore,
        outboxStore: any LinkDataStore = WatchStorageContainer.shared.linkDataStore,
        clock: any LinkClock = SystemLinkClock(),
        recordSink: (any WatchLinkRecordSink)? = nil,
        intentStore: FileLinkDataStore? = nil,
        recoveryStore: WatchRecordManager? = nil
    ) {
        self.transport = transport
        self.contextStore = contextStore
        self.outboxStore = outboxStore
        self.standaloneRecords = recoveryStore ?? .shared
        self.intentStore = intentStore ?? (contextStore as? FileLinkDataStore) ?? WatchStorageContainer.shared.linkDataStore
        self.clock = clock
        self.recordSink = recordSink ?? DefaultWatchLinkRecordSink()
        connectivityStatus = transport.status
        lastCommunicationAtEpochMilliseconds = WatchPreferences.shared.int64(
            forKey: lastCommunicationAtKey
        )
        if let data = outboxStore.data(forKey: pendingSessionEndsKey),
           let requests = try? JSONDecoder().decode([LinkPendingSessionEnd].self, from: data) {
            pendingSessionEnds = requests
        }
        if let data = outboxStore.data(forKey: remoteSessionEndsKey),
           let ends = try? JSONDecoder().decode([LinkEnvelope<EmptyLinkPayload>].self, from: data) {
            for end in ends { pendingRemoteSessionEnds[end.handle] = end }
        }
        retryRemoteSessionEnds()
        restoreContext()
        if let data = contextStore.data(forKey: stagedSetupKey),
           let request = try? JSONDecoder().decode(LinkedSetupRequest.self, from: data),
           LinkProtocol.supportsScoreSemantics(request.peerCapabilities),
           (try? isRetiredIntentHandle(request.handle)) == false,
           !pendingSessionEnds.contains(where: { $0.handle == request.handle }),
           activeHandle != request.handle {
            stagedSetup = request
        }
        if let data = outboxStore.data(forKey: pendingWatchRecordsKey),
           let payloads = try? JSONDecoder().decode([WatchRecordTransferPayload].self, from: data) {
            pendingWatchRecords = payloads
        }

        if let recoveryStore {
            let recovered = recoveryStore.reconciledTransfers(pendingWatchRecords)
            if recovered != pendingWatchRecords {
                pendingWatchRecords = recovered
                persistPendingWatchRecords()
            }
        }

        transport.onReceive = { [weak self] data in
            DispatchQueue.main.async {
                self?.receive(data)
            }
        }
        transport.onSendError = { [weak self] error in
            DispatchQueue.main.async {
                self?.lastLinkErrorMessage = error.localizedDescription
            }
        }
        transport.onApplicationContext = { [weak self] context in
            DispatchQueue.main.async {
                self?.handleApplicationContext(context)
            }
        }
        transport.onCommonNameMutationAckData = { [weak self] data in
            DispatchQueue.main.async {
                self?.handleCommonNameMutationAcknowledgement(data)
            }
        }
        transport.onReceivedFile = { [weak self] data, metadata in
            DispatchQueue.main.async {
                self?.handleReceivedFile(data, metadata: metadata)
            }
        }
        transport.onStatusChange = { [weak self] status in
            DispatchQueue.main.async {
                guard let self else { return }
                let becameReachable = !self.connectivityStatus.isReachable && status.isReachable
                let becameActivated = !self.connectivityStatus.isActivated && status.isActivated
                self.connectivityStatus = status
                if !status.isReachable || !status.isActivated { self.intentSync.invalidatePeerCapabilities() }
                guard status.isActivated else { return }
                if becameActivated || becameReachable {
                    self.retryStandaloneRecords()
                } else {
                    self.flushPendingWatchRecords()
                }
                self.flushPendingCommonNameMutations(force: false)
                if becameReachable || becameActivated {
                    self.retryRemoteSessionEnds()
                    self.retryStagedSetup()
                    self.intentSync.retryPendingAfterReconnect(probeUnavailableAuthority: true)
                    self.flushPendingSessionEnds()
                }
                self.rescheduleRetryIfNeeded()
                if status.isReachable {
                    self.requestCommonNamesSnapshot()
                }
            }
        }
        standaloneRecords.recordTransferHandler = { [weak self] payload in
            #if DEBUG
            print("[WatchLink] recordTransferHandler fired for \(payload.id)")
            #endif
            self?.transferFinishedRecord(payload)
        }
        transport.onCatchUpRequest = { [weak self] in
            DispatchQueue.main.async {
                self?.respondToCatchUpRequest()
            }
        }
        transport.onClearPendingRequest = { [weak self] ids in
            DispatchQueue.main.async {
                self?.clearPendingWatchRecords(ids: ids)
            }
        }
        standaloneRecords.recordDeletionHandler = { [weak self] ids in
            Task { @MainActor [weak self] in
                guard let self else { return }
                // A record can be saved again before this callback reaches the main actor.
                let deleted = ids.filter { self.standaloneRecords.syncState(for: $0) != .pending }
                self.discardPendingWatchRecords(ids: deleted)
            }
        }
        transport.activate()
        connectivityStatus = transport.status
        retryStandaloneRecords()
        scheduleRetryIfNeeded()
        if connectivityStatus.isActivated {
            retryStagedSetup()
            handleApplicationContext(transport.receivedApplicationContext)
            flushPendingCommonNameMutations(force: false)
            intentSync.retryPendingAfterReconnect(probeUnavailableAuthority: true)
            flushPendingSessionEnds()
            rescheduleRetryIfNeeded()
        }
        #if DEBUG
        print("[WatchLink] recordTransferHandler registered at WatchLinkService init")
        #endif
    }

    /// 共享会话下两端都可计分；只有会话未建立时才只读。
    var canEditLinkedMatch: Bool {
        guard let handle = activeHandle, intentSync.update?.handle == handle,
              intentSync.unavailableActiveHandle != handle,
              !hasPendingRemoteEnd(for: handle),
              !pendingSessionEnds.contains(where: { $0.handle == handle }),
              let machine = sessionMachine else { return false }
        return machine.lifecycle == .active || machine.lifecycle == .matchFinished
    }

    /// Read-only projection for callers moving to intentSync.update.

    var hasPendingIntentFinish: Bool {
        guard let update = intentSync.update, update.handle == activeHandle else { return false }
        return update.isPendingFinish || (update.displayedSnapshot.isFinished && !update.confirmedSnapshot.isFinished)
    }

    #if DEBUG
    var hasScheduledRetryForTesting: Bool { ackRetryTask != nil }
    #endif

    func clearLinkError() {
        lastLinkErrorMessage = nil
    }

    /// Watch side of the catch-up handshake: phone pulls queued records.
    /// Same pipeline as regular saves: full encode → channel by byte budget →
    /// ACK dequeue. Oversize frames route through the reliable file channel
    /// (no trimming); the ≤60KB fast-path batches are only an accelerant.
    func respondToCatchUpRequest() {
        for payload in pendingWatchRecords {
            deliverStandaloneRecord(payload)
        }
        flushPendingWatchRecords()
    }

    /// Phone confirmed it ingested these ids; drop them from the local queue.
    /// Only ids that are actually queued can transition to synced: a stale or
    /// out-of-order ACK must never mark a never-queued/overwritten record sent.
    func clearPendingWatchRecords(ids: [String]) {
        let requested = Set(ids)
        let confirmed = Set(pendingWatchRecords.map(\.id).filter { requested.contains($0) })
        guard !confirmed.isEmpty else {
            #if DEBUG
            print("[WatchLink] clearPendingWatchRecords ignored unqueued ids=\(ids)")
            #endif
            return
        }
        standaloneRecords.markSynced(ids: Array(confirmed))
        #if DEBUG
        print("[WatchLink] clearPendingWatchRecords ids=\(Array(confirmed))")
        #endif
        pendingWatchRecords.removeAll { confirmed.contains($0.id) }
        stopRecordRetryIfEmpty()
        persistPendingWatchRecords()
    }

    func stopRecordRetryIfEmpty() {
        guard pendingWatchRecords.isEmpty else { return }
        recordRetryTask?.cancel()
        recordRetryTask = nil
    }

}

@MainActor
protocol WatchLinkRecordSink {
    @discardableResult
    func ingest(
        payload: LinkMatchFinishedPayload,
        gameType: ScoreCore.GameType,
        matchId: UUID,
        syncState: WatchRecordSyncState
    ) -> String?

    func markSynced(recordId: String)
}

struct DefaultWatchLinkRecordSink: WatchLinkRecordSink {
    nonisolated init() {}

    @discardableResult
    func ingest(
        payload: LinkMatchFinishedPayload,
        gameType: ScoreCore.GameType,
        matchId: UUID,
        syncState: WatchRecordSyncState
    ) -> String? {
        WatchLinkedRecordIngestor.ingest(
            payload: payload,
            gameType: gameType,
            matchId: matchId,
            syncState: syncState
        )
    }

    func markSynced(recordId: String) {
        guard !recordId.isEmpty else { return }
        WatchRecordManager.shared.markSynced(ids: [recordId])
    }
}

/// Persists finished Watch↔Phone linked matches into the Watch local history store
/// without re-triggering standalone `transferToPhone` delivery.
enum WatchLinkedRecordIngestor {
    @MainActor
    @discardableResult
    static func ingest(
        payload: LinkMatchFinishedPayload,
        gameType: ScoreCore.GameType,
        matchId: UUID,
        syncState: WatchRecordSyncState
    ) -> String? {
        guard let record = makeRecord(
            payload: payload, gameType: gameType, matchId: matchId,
            source: syncState == .pending ? .linkedWatch : .linkedPhone
        ) else {
            return nil
        }
        guard WatchRecordManager.shared.saveRecord(record, source: .linked, transferToPhone: false) else {
            return nil
        }
        switch syncState {
        case .sent:
            WatchRecordManager.shared.markSynced(ids: [record.id])
        case .pending:
            WatchRecordManager.shared.setSyncState(.pending, for: record.id)
        }
        return record.id
    }

    @MainActor
    static func makeRecord(
        payload: LinkMatchFinishedPayload,
        gameType: ScoreCore.GameType,
        matchId: UUID,
        source: RecordSource = .linkedWatch
    ) -> WatchScoreboardRecord? {
        let recordId = payload.recordId.isEmpty ? "w_\(matchId.uuidString)" : payload.recordId
        let snapshot = payload.snapshot
        let training = snapshot.basketballTrainingState
        let canonical = MatchRecordProjector.canonicalRecord(
            id: recordId,
            kind: .sport(gameType),
            source: source,
            snapshot: snapshot,
            gameType: gameType,
            winnerSide: payload.winnerSide,
            startEpochMilliseconds: payload.startTimeEpochMilliseconds,
            endEpochMilliseconds: payload.endTimeEpochMilliseconds,
            durationSeconds: max(0, payload.durationSeconds),
            participantNames: participantNames(for: snapshot, announcedNames: payload.participantNames),
            detailedActions: training == nil ? payload.detailedActions : [],
            totalScoreChanges: training?.counts.attempts ?? max(0, payload.totalScoreChanges)
        )
        return WatchScoreboardRecord(canonical: canonical)
    }

    private static func participantNames(for snapshot: LinkedScoreboardSnapshot, announcedNames: [String]) -> [String] {
        let defaults: WatchParticipantNamePair
        switch snapshot {
        case .nineBall(let state):
            let format = NSLocalizedString("multi_score_player_default_format", value: "选手 %d", comment: "")
            return (0..<state.playerCount).map { index in
                state.resolvedName(at: index, fallback: String(format: format, index + 1))
            }
        case .eightBall:
            defaults = WatchDefaultTeamNames.resolve(for: .eightBall)
        case .snooker:
            defaults = WatchDefaultTeamNames.resolve(for: .snooker)
        default:
            return announcedNames
        }
        return [defaults.left, defaults.right].enumerated().map { index, fallback in
            guard announcedNames.indices.contains(index) else { return fallback }
            let name = announcedNames[index].trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? fallback : name
        }
    }
}
