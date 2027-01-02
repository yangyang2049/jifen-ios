import Foundation
import LinkCore
import LinkSync
import Observation
import RecordCore
import ScoreCore

struct WatchLinkedIntentUpdate: Equatable {
    let handle: LinkedMatchHandle
    let committedRevision: UInt64
    var presentationSequence: UInt64
    let startEpochMilliseconds: Int64
    let optimisticEpochMilliseconds: Int64
    let latestUndoableOperationId: UUID?
    let confirmedSnapshot: LinkedScoreboardSnapshot
    let displayedSnapshot: LinkedScoreboardSnapshot
    let detailedActions: [DetailedScoreAction]
    let isPendingFinish: Bool
    let excludedScoringOperationCount: Int
    let savedRecordID: String?
}

/// Connects the Watch transport to one durable replay queue per match.
@MainActor
@Observable
final class WatchLinkIntentSync {
    enum Failure: Error {
        case invalidInitialSnapshot
        case missingMatch
        case inconsistentMatchSeed
        case invalidFinishedPayload
        case recordSaveFailed
    }

    private struct MatchMetadata: Codable {
        let handle: LinkedMatchHandle
        let gameType: ScoreCore.GameType
        let startEpochMilliseconds: Int64
        let participantNames: [String]
        let peerSupportsFileTransfer: Bool
    }

    private struct Match {
        let metadata: MatchMetadata
        let coordinator: WatchLinkedIntentCoordinator
    }

    private struct FinishedProjection: Codable {
        let payload: LinkMatchFinishedPayload
        var saved: Bool
    }

    private enum AuthorityFailure: UInt8 {
        case unavailable = 1
        case incompatible = 2
    }

    @ObservationIgnored private weak var service: WatchLinkService?
    @ObservationIgnored private let store: FileLinkDataStore
    @ObservationIgnored private var activeMatch: Match?
    @ObservationIgnored private var activeRecoveryRequestID: UUID?
    @ObservationIgnored private var unpersistedUnavailableHandles: [LinkedMatchHandle: AuthorityFailure] = [:]
    @ObservationIgnored private var activeAuthorityFailure: AuthorityFailure?
    // An older replay queue cannot be reinterpreted by the current reducer.
    // Keep it intact on disk, but do not keep scheduling it on every reconnect.
    @ObservationIgnored private var incompatibleRetainedHandles: Set<LinkedMatchHandle> = []
    @ObservationIgnored private var sendingHandles: Set<LinkedMatchHandle> = []
    @ObservationIgnored private var rackGuardPeers: Set<LinkedMatchHandle> = []
    @ObservationIgnored private var rackGuardProbeIDs: [LinkedMatchHandle: UUID] = [:]
    @ObservationIgnored private var announcedNextMatches: [LinkedMatchHandle: LinkedMatchHandle] = [:]
    @ObservationIgnored private var presentationSequence: UInt64 = 0
    #if DEBUG
    @ObservationIgnored private var diagnosticHandle: LinkedMatchHandle?
    @ObservationIgnored private var diagnosticOutcomes: [UInt64: String] = [:]
    #endif

    /// Called after matchStarted has durably installed the new match seed.
    @ObservationIgnored var onMatchStarted: ((LinkedMatchHandle, LinkedScoreboardSetup) throws -> Void)?
    private(set) var update: WatchLinkedIntentUpdate?
    private(set) var retiredFinishUpdate: WatchLinkedIntentUpdate?
    private(set) var unavailableActiveHandle: LinkedMatchHandle?

    private let adapter = LinkedReducerAdapter()

    init(service: WatchLinkService, store: FileLinkDataStore = WatchStorageContainer.shared.linkDataStore) {
        self.service = service
        self.store = store
    }

    /// The seed timestamp is the phone's initial match timestamp from the handshake.
    func activate(
        handle: LinkedMatchHandle,
        gameType: ScoreCore.GameType,
        initialSnapshot: LinkedScoreboardSnapshot,
        initialEpochMilliseconds: Int64,
        participantNames: [String] = [],
        initialActions: [DetailedScoreAction] = [],
        peerSupportsFileTransfer: Bool = false
    ) throws {
        if let current = try match(for: handle) {
            guard current.metadata.gameType == gameType else { throw Failure.inconsistentMatchSeed }
            try install(current)
            return
        }
        guard let state = adapter.state(gameType: gameType, from: initialSnapshot),
              adapter.snapshot(state) == initialSnapshot else { throw Failure.invalidInitialSnapshot }

        let seedKey = key("seed", handle)
        let metadata: MatchMetadata
        if let stored = try read(MatchMetadata.self, key: seedKey) {
            guard stored.handle == handle, stored.gameType == gameType else { throw Failure.inconsistentMatchSeed }
            metadata = stored
        } else {
            metadata = MatchMetadata(
                handle: handle, gameType: gameType,
                startEpochMilliseconds: initialEpochMilliseconds, participantNames: participantNames,
                peerSupportsFileTransfer: peerSupportsFileTransfer
            )
            try write(metadata, key: seedKey)
        }
        let coordinator = try WatchLinkedIntentCoordinator(
            handle: handle, initialState: state, initialEpochMilliseconds: metadata.startEpochMilliseconds,
            initialActions: initialActions, adapter: adapter, store: store
        )
        try install(Match(metadata: metadata, coordinator: coordinator))
    }

    @discardableResult
    func restoreActiveMatch(handle: LinkedMatchHandle) throws -> Bool {
        guard let match = try match(for: handle) else { return false }
        try install(match)
        return true
    }

    func deactivate(handle: LinkedMatchHandle, persistRetirement: () throws -> Void = {}) throws {
        if let activeMatch, activeMatch.metadata.handle == handle {
            try retainIfNeeded(activeMatch, recoverPhoneFinish: false)
        }
        try persistRetirement()
        guard activeMatch?.metadata.handle == handle else { return }
        activeMatch = nil
        activeRecoveryRequestID = nil
        unavailableActiveHandle = nil
        activeAuthorityFailure = nil
        update = nil
    }

    func confirmedActions(for handle: LinkedMatchHandle) -> [DetailedScoreAction] {
        guard activeMatch?.metadata.handle == handle else { return [] }
        return activeMatch?.coordinator.confirmedActions ?? []
    }

    func restoredContext(for pointer: WatchActiveIntentContext) throws -> WatchLinkResumeContext? {
        guard let match = try match(for: pointer.handle), match.metadata.gameType == pointer.setup.gameType else {
            return nil
        }
        let snapshot = match.coordinator.confirmedSnapshot
        let setup = LinkedScoreboardSetup(
            gameType: pointer.setup.gameType, maxSets: pointer.setup.maxSets,
            initialSnapshot: snapshot, detailedActions: match.coordinator.confirmedActions,
            participantNames: pointer.setup.participantNames, capabilities: pointer.setup.capabilities
        )
        return WatchLinkResumeContext(
            handle: pointer.handle, setup: setup, revision: match.coordinator.checkpoint.committedRevision,
            latestAuthoritativeSnapshot: snapshot, detailedActions: match.coordinator.confirmedActions,
            completedMatchIds: snapshot.isFinished ? [pointer.handle.matchId] : [],
            pendingTerminalMessageIds: [], negotiatedPeerCapabilities: pointer.capabilities
        )
    }

    var hasDurableRetryWork: Bool {
        if unavailableActiveHandle != nil, activeRecoveryRequestID != nil { return true }
        do {
            if let activeMatch,
               try !isAuthorityUnavailable(activeMatch.metadata.handle),
               !activeMatch.coordinator.pendingOperations.isEmpty
                || (activeMatch.coordinator.confirmedSnapshot.isFinished && update?.savedRecordID == nil) {
                return true
            }
            return try retainedHandles().subtracting(incompatibleRetainedHandles).contains { try !isAuthorityUnavailable($0) }
        } catch {
            report(error)
            return false
        }
    }

    var hasUnavailableFinishRetryWork: Bool {
        if !unpersistedUnavailableHandles.isEmpty { return true }
        do {
            var handles = try retainedHandles().subtracting(incompatibleRetainedHandles)
            if let unavailableActiveHandle { handles.insert(unavailableActiveHandle) }
            return try handles.contains { handle in
                try isAuthorityUnavailable(handle) && hasUnprojectedLocalFinish(handle)
            }
        } catch {
            report(error)
            return false
        }
    }

    private func hasUnprojectedLocalFinish(_ handle: LinkedMatchHandle) throws -> Bool {
        try read(FinishedProjection.self, key: key("finish", handle))?.saved == false
    }

    private func isAuthorityUnavailable(_ handle: LinkedMatchHandle) throws -> Bool {
        if activeMatch?.metadata.handle == handle { return unavailableActiveHandle == handle }
        return try storedAuthorityFailure(for: handle) != nil
    }

    private func storedAuthorityFailure(for handle: LinkedMatchHandle) throws -> AuthorityFailure? {
        if let failure = unpersistedUnavailableHandles[handle] { return failure }
        guard let data = try store.dataOrThrow(forKey: key("authority-unavailable", handle)) else { return nil }
        return data.first.flatMap(AuthorityFailure.init(rawValue:)) ?? .unavailable
    }

    func invalidatePeerCapabilities() {
        rackGuardPeers.removeAll()
        rackGuardProbeIDs.removeAll()
    }

    func markIncompatibleAuthority(for handle: LinkedMatchHandle) {
        rackGuardPeers.remove(handle)
        rackGuardProbeIDs.removeValue(forKey: handle)
        markAuthorityUnavailable(for: handle, reason: .incompatible)
    }

    private func markAuthorityUnavailable(for handle: LinkedMatchHandle, reason: AuthorityFailure = .unavailable) {
        guard activeMatch?.metadata.handle == handle else { return }
        activeRecoveryRequestID = nil
        unavailableActiveHandle = handle
        activeAuthorityFailure = reason
        persistUnavailableAuthority(handle, reason: reason)
        service?.rescheduleRetryIfNeeded()
    }

    private func persistUnavailableAuthority(_ handle: LinkedMatchHandle, reason: AuthorityFailure) {
        do {
            try store.setOrThrow(Data([reason.rawValue]), forKey: key("authority-unavailable", handle))
            unpersistedUnavailableHandles.removeValue(forKey: handle)
        } catch {
            unpersistedUnavailableHandles[handle] = reason
            report(error)
        }
    }

    func hasPendingOperations(for handle: LinkedMatchHandle) -> Bool {
        do {
            return try match(for: handle)?.coordinator.pendingOperations.isEmpty == false
        } catch {
            report(error)
            return true
        }
    }

    func replayPending(handle: LinkedMatchHandle) {
        sendPending(handle: handle)
    }

    @discardableResult
    func submit(
        _ intent: LinkedScoreboardIntent,
        handle: LinkedMatchHandle,
        createdAtEpochMilliseconds: Int64,
        opId: UUID = UUID()
    ) throws -> LinkOperation {
        let match = try requireActive(handle)
        let operation = try match.coordinator.enqueue(
            intent, opId: opId, createdAtEpochMilliseconds: createdAtEpochMilliseconds
        )
        publish(match, savedRecordID: update?.savedRecordID)
        sendPending(handle: handle)
        return operation
    }

    @discardableResult
    func undo(
        handle: LinkedMatchHandle, targetOpId: UUID? = nil, createdAtEpochMilliseconds: Int64
    ) throws -> Bool {
        let match = try requireActive(handle)
        // L-P1-3：状态不一致的 checkpoint 安装会重置本地重放步，此时以权威端
        // 随 commit/checkpoint 下发的可撤销目标提交（具体目标，不再依赖
        // nil 目标的 baseRevision 约束）；权威端无可撤目标或已排队同目标撤销时不再重复入队。
        if let target = targetOpId ?? effectiveLatestUndoableOperationId(for: match.coordinator) {
            if try match.coordinator.cancelUnsentScore(target) {
                publish(match, savedRecordID: update?.savedRecordID)
                return true
            }
            try submit(.undo(targetOpId: target), handle: handle, createdAtEpochMilliseconds: createdAtEpochMilliseconds)
            return true
        }
        return false
    }

    private func effectiveLatestUndoableOperationId(
        for coordinator: WatchLinkedIntentCoordinator
    ) -> UUID? {
        if adapter.isFinished(coordinator.displayedState) { return nil }
        if let localTarget = coordinator.displayedState.latestWatchUndoTargetId {
            return localTarget
        }
        guard let remoteTarget = coordinator.checkpoint.latestUndoableOperationId else { return nil }
        let alreadyQueued = coordinator.pendingOperations.contains { pending in
            if case .undo(let id) = pending.operation.intent {
                return id == remoteTarget || id == nil
            }
            return false
        }
        return alreadyQueued ? nil : remoteTarget
    }

    /// Replay the current match and any matches replaced with work still pending.
    func retryPendingAfterReconnect(probeUnavailableAuthority: Bool = false) {
        for (handle, reason) in unpersistedUnavailableHandles { persistUnavailableAuthority(handle, reason: reason) }
        do {
            var handles = try retainedHandles().subtracting(incompatibleRetainedHandles)
            if let handle = activeMatch?.metadata.handle { handles.insert(handle) }
            for handle in handles {
                var retired = false
                do {
                    if try isAuthorityUnavailable(handle) {
                        if try hasUnprojectedLocalFinish(handle), let match = try match(for: handle) {
                            let savedRecordID = try projectFinishedRecord(match)
                            publish(match, savedRecordID: savedRecordID)
                        }
                        if handle != activeMatch?.metadata.handle { removeFromRetainedSets(handle) }
                        else if activeRecoveryRequestID != nil ||
                            (probeUnavailableAuthority && activeAuthorityFailure == .incompatible) {
                            requestRecovery(handle: handle, retryUnavailable: true)
                        }
                        continue
                    }
                    if let match = try match(for: handle) {
                        let savedRecordID = try projectFinishedRecord(match)
                        publish(match, savedRecordID: savedRecordID)
                        retired = try retireIfComplete(match, savedRecordID: savedRecordID)
                    } else {
                        // 数据已不存在的孤儿句柄直接退役，避免重试循环持续空转。
                        try retireOrphanHandle(handle)
                        retired = true
                    }
                } catch WatchLinkedIntentCoordinator.RecoveryError.incompatibleScoreSemantics
                    where handle != activeMatch?.metadata.handle {
                    incompatibleRetainedHandles.insert(handle)
                    continue
                } catch {
                    report(error)
                }
                guard !retired else { continue }
                requestRecovery(handle: handle)
                sendPending(handle: handle)
            }
        } catch {
            report(error)
        }
    }

    func requestRecovery(handle: LinkedMatchHandle, retryUnavailable: Bool = false) {
        guard let service, service.transport.isReachable,
              !service.hasPendingRemoteEnd(for: handle) else { return }
        do {
            guard try retryUnavailable || !isAuthorityUnavailable(handle) else { return }
            guard let match = try match(for: handle) else { return }
            let coordinator = match.coordinator
            let request = LinkIntentRecoveryRequest(
                confirmedRevision: coordinator.checkpoint.committedRevision,
                pendingOperationIds: coordinator.pendingOperations.map(\.operation.opId)
            )
            // Retries share an ID until the phone answers the active request.
            let isActive = activeMatch?.metadata.handle == handle
            let checksRackGuard = match.metadata.gameType == .nineBall && !rackGuardPeers.contains(handle)
            let requestID = (isActive ? activeRecoveryRequestID : rackGuardProbeIDs[handle]) ?? UUID()
            if checksRackGuard { rackGuardProbeIDs[handle] = requestID }
            if isActive {
                activeRecoveryRequestID = requestID
                service.scheduleRetryIfNeeded()
            }
            let frame = envelope(
                kind: .resyncRequest, handle: handle, revision: request.confirmedRevision,
                payload: request, messageId: requestID, using: service
            )
            let canTransfer = match.metadata.peerSupportsFileTransfer
            Task { [weak self, weak service] in
                guard let self, let service,
                      !isActive || (activeMatch?.metadata.handle == handle && activeRecoveryRequestID == requestID) else { return }
                do {
                    let data = try JSONEncoder().encode(frame)
                    try await service.sendReplayableIntentFrame(data, peerSupportsFileTransfer: canTransfer)
                } catch {
                    guard activeMatch?.metadata.handle == handle, activeRecoveryRequestID == requestID else { return }
                    report(error)
                }
            }
        } catch {
            report(error)
        }
    }

    /// Entry for realtime, application-context and intent-file deliveries.
    @discardableResult
    func handleIncoming(_ data: Data, head: LinkEnvelopeHead) -> Bool {
        guard head.sender == .phone, service?.hasPendingRemoteEnd(for: head.handle) == false else { return false }
        let decoder = JSONDecoder()
        do {
            switch head.kind {
            case .intentCommit:
                let frame = try decoder.decode(LinkEnvelope<LinkOperationCommitPayload>.self, from: data)
                guard frame.handle == frame.payload.op.handle,
                      frame.sessionRevision == frame.payload.committedRevision,
                      let match = try match(for: frame.handle) else { return false }
                try receiveCommit(frame, match: match)
                if frame.handle == unavailableActiveHandle, activeAuthorityFailure == .incompatible,
                   activeRecoveryRequestID == nil {
                    requestRecovery(handle: frame.handle, retryUnavailable: true)
                }
            case .intentCheckpoint:
                let frame = try decoder.decode(LinkEnvelope<LinkIntentRecoveryPayload>.self, from: data)
                guard frame.handle == frame.payload.checkpoint.handle,
                      frame.sessionRevision == frame.payload.checkpoint.committedRevision,
                      let match = try match(for: frame.handle) else { return false }
                if match.metadata.gameType == .nineBall {
                    guard LinkProtocol.supportsLinkedSport(.nineBall, peer: head.capabilities ?? []) else {
                        markIncompatibleAuthority(for: frame.handle)
                        return false
                    }
                    // A correlated checkpoint confirms the peer on this connection.
                    // A delayed frame from before reconnect cannot unlock a legacy queue.
                    if let probeID = rackGuardProbeIDs[frame.handle], frame.correlationId == probeID {
                        rackGuardPeers.insert(frame.handle)
                        rackGuardProbeIDs.removeValue(forKey: frame.handle)
                    }
                }
                try receiveCheckpoint(frame, match: match)
            case .resyncRequest:
                let frame = try decoder.decode(LinkEnvelope<EmptyLinkPayload>.self, from: data)
                guard try match(for: frame.handle) != nil else { return false }
                requestRecovery(handle: frame.handle, retryUnavailable: true)
                sendPending(handle: frame.handle)
            case .resyncUnavailable:
                let frame = try decoder.decode(LinkEnvelope<EmptyLinkPayload>.self, from: data)
                if frame.handle == activeMatch?.metadata.handle {
                    guard let activeRecoveryRequestID, frame.correlationId == activeRecoveryRequestID else {
                        return false
                    }
                    markAuthorityUnavailable(for: frame.handle)
                } else {
                    try retireUnavailableHandle(frame.handle)
                }
            case .matchStarted:
                let frame = try decoder.decode(LinkEnvelope<LinkedScoreboardSetup>.self, from: data)
                return try receiveMatchStart(frame)
            default:
                return false
            }
            return true
        } catch {
            report(error)
            return true
        }
    }

    private func receiveCommit(_ frame: LinkEnvelope<LinkOperationCommitPayload>, match: Match) throws {
        let commit = frame.payload
        switch try match.coordinator.receive(commit) {
        case .wrongHandle:
            return
        case .needsResync:
            requestRecovery(handle: frame.handle)
        case .advanced, .alreadyConfirmed:
            #if DEBUG
            rememberOutcomes([LinkProcessedOperation(commit: commit)], for: frame.handle)
            #endif
            if commit.outcome == .accepted, case .nextMatch(let matchId, let generation) = commit.op.intent {
                announceNextMatch(
                    LinkedMatchHandle(sessionId: frame.handle.sessionId, matchId: matchId, matchGeneration: generation),
                    after: frame.handle
                )
            }
            let finish = finishedPayload(for: commit, match: match)
            try projectAndAcknowledge(frame, match: match, authority: finish)
        }
    }

    private func receiveCheckpoint(_ frame: LinkEnvelope<LinkIntentRecoveryPayload>, match: Match) throws {
        let payload = frame.payload
        if let finished = payload.finishedPayload {
            guard finished.snapshot.isFinished, finished.snapshot == payload.checkpoint.snapshot,
                  finished.recordId == recordID(frame.handle) else { throw Failure.invalidFinishedPayload }
        }
        switch try match.coordinator.receive(payload.checkpoint, confirmedActions: payload.detailedActions) {
        case .wrongHandle:
            return
        case .needsResync:
            requestRecovery(handle: frame.handle)
        case .advanced, .alreadyConfirmed:
            let answersRecovery = frame.correlationId != nil && frame.correlationId == activeRecoveryRequestID
                && frame.sessionRevision == match.coordinator.checkpoint.committedRevision
            if answersRecovery {
                try restoreActiveAuthority(for: frame.handle)
            }
            #if DEBUG
            rememberOutcomes(payload.checkpoint.watchResults, for: frame.handle)
            #endif
            if let next = payload.nextMatchHandle { announceNextMatch(next, after: frame.handle) }
            let authoritativeFinish = payload.finishedPayload.flatMap { terminal -> LinkMatchFinishedPayload? in
                guard terminal.snapshot == match.coordinator.confirmedSnapshot else { return nil }
                var complete = terminal
                complete.detailedActions = match.coordinator.confirmedActions
                return complete
            }
            try projectAndAcknowledge(frame, match: match, authority: authoritativeFinish)
        }
    }

    private func projectAndAcknowledge<Payload: Codable & Sendable>(
        _ frame: LinkEnvelope<Payload>, match: Match, authority: LinkMatchFinishedPayload? = nil
    ) throws {
        defer { sendPending(handle: frame.handle) }
        do {
            let savedRecordID = try projectFinishedRecord(match, authority: authority)
            publish(match, savedRecordID: savedRecordID)
            if match.coordinator.confirmedSnapshot.isFinished, savedRecordID == nil {
                if frame.kind == .intentCommit { requestRecovery(handle: frame.handle) }
                return
            }
            try retireIfComplete(match, savedRecordID: savedRecordID)
            acknowledge(frame)
        } catch {
            publish(match, savedRecordID: nil)
            service?.scheduleRetryIfNeeded()
            throw error
        }
    }

    private func receiveMatchStart(_ frame: LinkEnvelope<LinkedScoreboardSetup>) throws -> Bool {
        guard let current = activeMatch, let service,
              service.negotiatedPeerCapabilities.contains(.sharedIntentSync),
              frame.sessionId == current.metadata.handle.sessionId, frame.sessionRevision == 0,
              frame.payload.gameType == current.metadata.gameType,
              WatchLinkService.isValidLinkedSetup(frame.payload),
              let snapshot = frame.payload.initialSnapshot else { return false }

        let previous = current.metadata.handle
        if frame.handle == previous { return true }
        guard frame.matchGeneration > previous.matchGeneration, frame.matchId != previous.matchId,
              try !service.isRetiredIntentHandle(frame.handle) else { return false }
        if let expected = announcedNextMatches[previous],
           frame.matchGeneration == expected.matchGeneration, frame.handle != expected { return false }

        do {
            try activate(
                handle: frame.handle, gameType: frame.payload.gameType, initialSnapshot: snapshot,
                initialEpochMilliseconds: frame.sentAtEpochMilliseconds,
                participantNames: frame.payload.participantNames, initialActions: frame.payload.detailedActions,
                peerSupportsFileTransfer: service.peerSupportsFileTransfer
            )
            try onMatchStarted?(frame.handle, frame.payload)
        } catch {
            _ = try? restoreActiveMatch(handle: previous)
            throw error
        }
        requestRecovery(handle: previous)
        sendPending(handle: previous)
        return true
    }

    private func announceNextMatch(_ next: LinkedMatchHandle, after previous: LinkedMatchHandle) {
        guard next.sessionId == previous.sessionId, next.matchId != previous.matchId,
              previous.matchGeneration < UInt64.max,
              next.matchGeneration == previous.matchGeneration + 1 else { return }
        announcedNextMatches[previous] = next
    }

    private func sendPending(handle: LinkedMatchHandle) {
        guard handle != unavailableActiveHandle, service?.transport.isReachable == true,
              service?.hasPendingRemoteEnd(for: handle) == false,
              sendingHandles.insert(handle).inserted else { return }
        Task { [weak self] in
            guard let self else { return }
            defer { sendingHandles.remove(handle) }
            do {
                guard let service else { return }
                var attempted: Set<UUID> = []
                while service.transport.isReachable, try !isAuthorityUnavailable(handle),
                      !service.hasPendingRemoteEnd(for: handle) {
                    guard let match = try match(for: handle),
                          let pending = match.coordinator.pendingOperations.first(where: {
                              !attempted.contains($0.operation.opId)
                          }) else { return }
                    if case .nineBall(let intent) = pending.operation.intent {
                        switch intent {
                        case .chaseTransfer, .tournamentEvent, .setBreaker:
                            // A pre-upgrade operation has no trustworthy rack identity.
                            // Only a verified new host may receive it and retire its sequence.
                            guard rackGuardPeers.contains(handle) else { return }
                        default:
                            break
                        }
                    }
                    let id = pending.operation.opId
                    attempted.insert(id)
                    guard let operation = try match.coordinator.markSent(id) else { continue }
                    let frame = envelope(
                        kind: .intentSubmit, handle: handle, revision: operation.baseRevision,
                        payload: operation, messageId: operation.opId, using: service
                    )
                    let data = try JSONEncoder().encode(frame)
                    let queued = try await service.sendReplayableIntentFrame(
                        data, peerSupportsFileTransfer: match.metadata.peerSupportsFileTransfer
                    )
                    // A durable delivery on a different channel must be confirmed
                    // before later sequences resume realtime delivery.
                    if queued { return }
                }
            } catch {
                guard activeMatch?.metadata.handle == handle else { return }
                report(error)
            }
        }
    }

    private func acknowledge<Payload: Codable & Sendable>(_ frame: LinkEnvelope<Payload>) {
        guard let service else { return }
        let ack = envelope(
            kind: .acknowledgement, handle: frame.handle, revision: frame.sessionRevision,
            payload: LinkAcknowledgementPayload(
                acknowledgedMessageId: frame.messageId, acknowledgedRevision: frame.sessionRevision
            ),
            correlationId: frame.messageId, using: service
        )
        Task { [weak self, weak service] in
            guard let service, service.transport.status.isActivated else { return }
            do {
                let data = try JSONEncoder().encode(ack)
                try await service.sendReplayableIntentFrame(data, peerSupportsFileTransfer: false)
            } catch {
                guard self?.activeMatch?.metadata.handle == frame.handle else { return }
                self?.report(error)
            }
        }
    }

    private func envelope<Payload: Codable & Sendable>(
        kind: LinkMessageKind, handle: LinkedMatchHandle, revision: UInt64,
        payload: Payload, messageId: UUID = UUID(), correlationId: UUID? = nil,
        using service: WatchLinkService
    ) -> LinkEnvelope<Payload> {
        service.sequence += 1
        return LinkEnvelope(
            messageId: messageId, correlationId: correlationId,
            sessionId: handle.sessionId, matchId: handle.matchId, matchGeneration: handle.matchGeneration,
            kind: kind, sender: .watch, senderSequence: service.sequence, sessionRevision: revision,
            sentAtEpochMilliseconds: service.nowMs(), payload: payload
        )
    }

    private func projectFinishedRecord(
        _ match: Match, authority: LinkMatchFinishedPayload? = nil
    ) throws -> String? {
        let coordinator = match.coordinator
        guard coordinator.confirmedSnapshot.isFinished else { return nil }
        let handle = match.metadata.handle
        let id = recordID(handle)
        let storageKey = key("finish", handle)
        var projection: FinishedProjection
        if let stored = try read(FinishedProjection.self, key: storageKey) {
            guard stored.payload.recordId == id, stored.payload.snapshot == coordinator.confirmedSnapshot else {
                throw Failure.invalidFinishedPayload
            }
            projection = stored
        } else {
            // A restored checkpoint can be ahead of the record write. Ask
            // the phone for the original finish before projecting that record.
            guard let authority else { return nil }
            projection = FinishedProjection(payload: authority, saved: false)
            // Keep the first confirmed finish across an interruption or failed record write.
            try write(projection, key: storageKey)
        }
        if !projection.saved {
            guard let service,
                  service.recordSink.ingest(
                      payload: projection.payload, gameType: match.metadata.gameType,
                      matchId: handle.matchId, syncState: .sent
                  ) == id else { throw Failure.recordSaveFailed }
            projection.saved = true
            try write(projection, key: storageKey)
        }
        return id
    }

    private func finishedPayload(
        for commit: LinkOperationCommitPayload, match: Match
    ) -> LinkMatchFinishedPayload? {
        if case .nextMatch = commit.op.intent { return nil }
        let coordinator = match.coordinator
        guard commit.outcome == .accepted, let snapshot = commit.authoritativeSnapshot,
              snapshot.isFinished, snapshot == coordinator.confirmedSnapshot else { return nil }

        let start = match.metadata.startEpochMilliseconds
        let end = commit.effectiveEpochMilliseconds
        let actions = coordinator.confirmedActions
        return LinkMatchFinishedPayload(
            snapshot: snapshot,
            recordId: recordID(match.metadata.handle), manualEnd: commit.op.intent == .finish,
            startTimeEpochMilliseconds: start, endTimeEpochMilliseconds: end,
            durationSeconds: max(0, (Double(end) - Double(start)) / 1_000),
            totalScoreChanges: actions.scoreChangeCount,
            detailedActions: actions, participantNames: match.metadata.participantNames
        )
    }

    private func install(_ match: Match) throws {
        let handle = match.metadata.handle
        if activeMatch?.metadata.handle != handle {
            let failure = try storedAuthorityFailure(for: handle)
            if let activeMatch {
                try retainIfNeeded(activeMatch, recoverPhoneFinish: activeMatch.metadata.handle.sessionId == handle.sessionId)
            }
            activeRecoveryRequestID = nil
            activeAuthorityFailure = failure
            unavailableActiveHandle = failure != nil ? handle : nil
        }
        activeMatch = match
        do {
            let savedRecordID = try projectFinishedRecord(match)
            publish(match, savedRecordID: savedRecordID)
        } catch {
            publish(match, savedRecordID: nil)
            throw error
        }
    }

    private func restoreActiveAuthority(for handle: LinkedMatchHandle) throws {
        guard activeMatch?.metadata.handle == handle else { return }
        if unavailableActiveHandle == handle {
            try store.removeOrThrow(forKey: key("authority-unavailable", handle))
            unpersistedUnavailableHandles.removeValue(forKey: handle)
            unavailableActiveHandle = nil
            activeAuthorityFailure = nil
        }
        activeRecoveryRequestID = nil
    }

    private func publish(_ match: Match, savedRecordID: String?) {
        let handle = match.metadata.handle
        let isActive = activeMatch?.metadata.handle == handle
        let coordinator = match.coordinator
        guard isActive || coordinator.confirmedSnapshot.isFinished else { return }
        let previous = isActive ? update : retiredFinishUpdate
        let displayed = coordinator.displayedState
        let optimisticTime = coordinator.pendingOperations.reduce(coordinator.checkpoint.effectiveEpochMilliseconds) {
            max($0, $1.operation.createdAtEpochMilliseconds)
        }
        var projection = WatchLinkedIntentUpdate(
            handle: handle, committedRevision: coordinator.checkpoint.committedRevision,
            presentationSequence: previous?.presentationSequence ?? presentationSequence,
            startEpochMilliseconds: match.metadata.startEpochMilliseconds, optimisticEpochMilliseconds: optimisticTime,
            // Prefer the newest displayed target so a pending local goal still
            // wins over an older phone target recovered from a checkpoint.
            latestUndoableOperationId: effectiveLatestUndoableOperationId(for: coordinator),
            confirmedSnapshot: coordinator.confirmedSnapshot, displayedSnapshot: adapter.snapshot(displayed),
            detailedActions: coordinator.displayedActions, isPendingFinish: coordinator.isPendingFinish,
            excludedScoringOperationCount: coordinator.excludedScoringOperationCount, savedRecordID: savedRecordID
        )
        guard projection != previous else { return }
        presentationSequence &+= 1
        projection.presentationSequence = presentationSequence
        if isActive {
            update = projection
            service?.applyConfirmedIntentProjection(projection, actions: coordinator.confirmedActions)
        } else {
            retiredFinishUpdate = projection
        }
        service?.scheduleRetryIfNeeded()
    }

    #if DEBUG
    func diagnosticSummary() -> String? {
        guard let match = activeMatch,
              let hash = try? LinkStateHash.snapshot(match.coordinator.confirmedSnapshot) else { return nil }
        let handle = match.metadata.handle
        let revision = match.coordinator.checkpoint.committedRevision
        let recent = diagnosticHandle == handle
            ? diagnosticOutcomes.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
            : []
        return "match=\(handle.matchId) revision=\(revision) hash=\(String(hash, radix: 16)) pending=\(match.coordinator.pendingOperations.count) outcomes=\(recent)"
    }

    private func rememberOutcomes(_ outcomes: [LinkProcessedOperation], for handle: LinkedMatchHandle) {
        guard activeMatch?.metadata.handle == handle else { return }
        if diagnosticHandle != handle {
            diagnosticHandle = handle
            diagnosticOutcomes.removeAll()
        }
        for outcome in outcomes {
            diagnosticOutcomes[outcome.committedRevision] = outcome.rejectionReason ?? outcome.outcome.rawValue
        }
        for older in diagnosticOutcomes.keys.sorted().dropLast(20) {
            diagnosticOutcomes.removeValue(forKey: older)
        }
    }
    #endif

    private static let recoverFinishRetainedKey = "watch-intent-retained-recover-finish"

    private func retainIfNeeded(_ match: Match, recoverPhoneFinish: Bool) throws {
        let coordinator = match.coordinator
        let handle = match.metadata.handle
        if try isAuthorityUnavailable(handle) {
            // Preserve only the local record write. The authority cannot replay scores.
            if try hasUnprojectedLocalFinish(handle) {
                var retained = try retainedHandles()
                if retained.insert(handle).inserted { try write(retained, key: "watch-intent-retained") }
            }
            return
        }
        let finish = try read(FinishedProjection.self, key: key("finish", handle))
        // Recover the old handle even if the Watch has no queue and the phone
        // might have finished while it was offline.
        let mayHaveUnprojectedFinish = (recoverPhoneFinish || coordinator.confirmedSnapshot.isFinished)
            && finish?.saved != true
        guard !coordinator.pendingOperations.isEmpty || mayHaveUnprojectedFinish else { return }
        var retained = try retainedHandles()
        if retained.insert(handle).inserted { try write(retained, key: "watch-intent-retained") }
        if recoverPhoneFinish {
            // 替换场景（rollover retain）标记：本地未完赛时手机端可能已完赛，
            // 不能只凭局部快照未完赛就提前退役（L-P1-4 验收口径）。
            var recoverRetained = try read(
                Set<LinkedMatchHandle>.self, key: Self.recoverFinishRetainedKey
            ) ?? []
            if recoverRetained.insert(handle).inserted {
                try write(recoverRetained, key: Self.recoverFinishRetainedKey)
            }
        }
    }

    @discardableResult
    private func retireIfComplete(_ match: Match, savedRecordID: String?) throws -> Bool {
        let handle = match.metadata.handle
        guard handle != activeMatch?.metadata.handle,
              match.coordinator.pendingOperations.isEmpty else { return false }
        // 保留句柄只有两类工作：未送达的待发操作、未落账的终局投影。队列清空
        // 且终局已落账（或根本没有终局）时必须退役；否则未完赛句柄会永远滞留
        // 并驱动 3 秒一次的 resyncRequest 空转。终局未落账时仍保持等待。
        // 替换场景标记（recover-finish）的句柄即使局部未完赛也继续等待，
        // 直到终局落账或手机端确认会话不存在（resyncUnavailable）。
        let recoverFinishRetained = try read(
            Set<LinkedMatchHandle>.self, key: Self.recoverFinishRetainedKey
        ) ?? []
        let finishProjectionSettled = savedRecordID != nil
            || (!match.coordinator.confirmedSnapshot.isFinished && !recoverFinishRetained.contains(handle))
        guard finishProjectionSettled else { return false }
        removeFromRetainedSets(handle)
        return true
    }

    /// An unavailable retained match no longer needs background recovery.
    private func retireUnavailableHandle(_ handle: LinkedMatchHandle) throws {
        if let service {
            let previous = service.pendingSessionEnds
            service.pendingSessionEnds.removeAll { $0.handle == handle }
            if service.pendingSessionEnds.count != previous.count, !service.persistPendingSessionEnds() {
                service.pendingSessionEnds = previous
                return
            }
        }
        if try retainedHandles().contains(handle), try hasUnprojectedLocalFinish(handle) {
            persistUnavailableAuthority(handle, reason: .unavailable)
        } else {
            removeFromRetainedSets(handle)
        }
        service?.rescheduleRetryIfNeeded()
    }

    private func removeFromRetainedSets(_ handle: LinkedMatchHandle) {
        if activeMatch?.metadata.handle != handle {
            rackGuardPeers.remove(handle)
            rackGuardProbeIDs.removeValue(forKey: handle)
        }
        do {
            var retained = try retainedHandles()
            if retained.remove(handle) != nil { try write(retained, key: "watch-intent-retained") }
            var recoverRetained = try read(
                Set<LinkedMatchHandle>.self, key: Self.recoverFinishRetainedKey
            ) ?? []
            if recoverRetained.remove(handle) != nil {
                try write(recoverRetained, key: Self.recoverFinishRetainedKey)
            }
        } catch {
            report(error)
        }
    }

    /// 句柄数据已不存在时的残留清理（如记录淘汰/存储迁移后的孤儿句柄）。
    private func retireOrphanHandle(_ handle: LinkedMatchHandle) throws {
        guard handle != activeMatch?.metadata.handle else { return }
        removeFromRetainedSets(handle)
    }

    private func retainedHandles() throws -> Set<LinkedMatchHandle> {
        try read(Set<LinkedMatchHandle>.self, key: "watch-intent-retained") ?? []
    }

    private func requireActive(_ handle: LinkedMatchHandle) throws -> Match {
        guard let activeMatch, activeMatch.metadata.handle == handle, service?.canEditLinkedMatch == true else {
            throw Failure.missingMatch
        }
        return activeMatch
    }

    private func match(for handle: LinkedMatchHandle) throws -> Match? {
        if let activeMatch, activeMatch.metadata.handle == handle { return activeMatch }
        guard let metadata = try read(MatchMetadata.self, key: key("seed", handle)) else { return nil }
        guard metadata.handle == handle else { throw Failure.inconsistentMatchSeed }
        guard let coordinator = try WatchLinkedIntentCoordinator.restore(handle: handle, adapter: adapter, store: store) else {
            return nil
        }
        guard metadata.gameType == coordinator.checkpoint.confirmedState.gameType else { throw Failure.inconsistentMatchSeed }
        return Match(metadata: metadata, coordinator: coordinator)
    }

    private func key(_ category: String, _ handle: LinkedMatchHandle) -> String {
        "watch-intent-\(category)-\(handle.sessionId.uuidString)-\(handle.matchId.uuidString)-\(handle.matchGeneration)"
    }

    private func recordID(_ handle: LinkedMatchHandle) -> String {
        "w_\(handle.matchId.uuidString)"
    }

    private func read<Value: Decodable>(_ type: Value.Type, key: String) throws -> Value? {
        guard let data = try store.dataOrThrow(forKey: key) else { return nil }
        return try JSONDecoder().decode(type, from: data)
    }

    private func write<Value: Encodable>(_ value: Value, key: String) throws {
        try store.setOrThrow(JSONEncoder().encode(value), forKey: key)
    }

    func report(_ error: Error) {
        if let queueError = error as? WatchReplayQueueError,
           queueError == .queueFull || queueError == .queueTooOld {
            service?.lastLinkErrorMessage = NSLocalizedString(
                "linked_score_reconnect_to_continue",
                value: "Reconnect to your iPhone to continue scoring.",
                comment: "The queue has reached its offline limit"
            )
            return
        }
        service?.lastLinkErrorMessage = error.localizedDescription
    }
}
