import Foundation
import LinkCore
import LinkSync
import RecordCore
import ScoreCore

extension WatchLinkService {
    var resumeContext: WatchLinkResumeContext? {
        guard let handle = activeHandle, let setup = activeSetup,
              !pendingSessionEnds.contains(where: { $0.handle == handle }) else { return nil }
        return WatchLinkResumeContext(
            handle: handle, setup: setup, revision: activeRevision,
            latestAuthoritativeSnapshot: latestSnapshot?.snapshot,
            detailedActions: mergedDetailedActions, completedMatchIds: publishedFinishedMatchIds,
            pendingTerminalMessageIds: [], negotiatedPeerCapabilities: negotiatedPeerCapabilities
        )
    }

    var activeParticipantNames: [String]? { activeSetup?.participantNames }

    func clearRequestedSetup() {
        pendingConfirmRequest = nil
    }

    func acceptPendingSetup() {
        guard let request = pendingConfirmRequest, let snapshot = request.setup.initialSnapshot else { return }
        let previous = activeHandle
        if request.handle != previous, hasPendingIntentFinish {
            pendingConfirmRequest = nil
            sendSetupRejection(
                handle: request.handle, requestId: request.messageId, reason: .userDeclined, detail: "finish_pending"
            )
            return
        }
        if request.peerCapabilities.contains(.setupCommit) {
            do {
                try contextStore.setOrThrow(JSONEncoder().encode(request), forKey: stagedSetupKey)
            } catch {
                reportPersistenceError(error)
                return
            }
            stagedSetup = request
            pendingConfirmRequest = nil
            retryStagedSetup()
            scheduleRetryIfNeeded()
            return
        }
        if activateSetup(request, snapshot: snapshot) { sendSetupAcceptance(request) }
    }

    func retryStagedSetup() {
        guard transport.isReachable, let request = stagedSetup,
              !hasPendingRemoteEnd(for: request.handle),
              !pendingSessionEnds.contains(where: { $0.handle == request.handle }) else { return }
        sendSetupAcceptance(request)
    }

    func applySetupCommit(_ head: LinkEnvelopeHead) -> Bool {
        guard head.sessionRevision == 0, let request = stagedSetup, head.handle == request.handle,
              head.correlationId == request.messageId, !hasPendingRemoteEnd(for: request.handle),
              !pendingSessionEnds.contains(where: { $0.handle == request.handle }),
              let snapshot = request.setup.initialSnapshot else { return false }
        guard !hasPendingIntentFinish else {
            // A previously active match may have finished while the handshake was in flight.
            pendingSessionEnds.append(.init(handle: request.handle, revision: 0))
            guard persistPendingSessionEnds() else {
                pendingSessionEnds.removeLast()
                return false
            }
            stagedSetup = nil
            contextStore.removeObject(forKey: stagedSetupKey)
            flushPendingSessionEnds()
            rescheduleRetryIfNeeded()
            return true
        }
        guard activateSetup(request, snapshot: snapshot) else { return false }
        stagedSetup = nil
        contextStore.removeObject(forKey: stagedSetupKey)
        rescheduleRetryIfNeeded()
        intentSync.requestRecovery(handle: request.handle)
        return true
    }

    private func activateSetup(_ request: LinkedSetupRequest, snapshot: LinkedScoreboardSnapshot) -> Bool {
        let previous = activeHandle
        do {
            try intentSync.activate(
                handle: request.handle, gameType: request.setup.gameType, initialSnapshot: snapshot,
                initialEpochMilliseconds: request.senderEpochMilliseconds,
                participantNames: request.setup.participantNames, initialActions: request.setup.detailedActions,
                peerSupportsFileTransfer: request.peerCapabilities.contains(.fileTransfer)
            )
            try persistActiveIntentContext(handle: request.handle, setup: request.setup, capabilities: request.peerCapabilities)
            if let previous, previous != request.handle, let previousSetup = activeSetup {
                do {
                    try retireActiveIntentContext(previous)
                } catch {
                    // Keep the prior game resumable when a replacement cannot be committed.
                    try persistActiveIntentContext(handle: previous, setup: previousSetup, capabilities: negotiatedPeerCapabilities)
                    throw error
                }
            }
        } catch {
            if let previous {
                _ = try? intentSync.restoreActiveMatch(handle: previous)
            } else {
                try? intentSync.deactivate(handle: request.handle)
            }
            reportPersistenceError(error)
            return false
        }
        if let previous, previous != request.handle, WatchResumeSessionStore.shared.session?.linkHandle == previous {
            WatchResumeSessionStore.shared.clear()
        }
        installIntentMatch(handle: request.handle, setup: request.setup, capabilities: request.peerCapabilities)
        if pendingConfirmRequest?.messageId == request.messageId { pendingConfirmRequest = nil }
        acceptedSetup = request
        return true
    }

    func sendSetupAcceptance(_ request: LinkedSetupRequest) {
        sequence += 1
        let envelope = LinkEnvelope(
            capabilities: request.peerCapabilities,
            // 手机端对 .setupAccepted 强校验该标志（投篮训练缺失即按 .unsupportedSport
            // 拒绝，见 PhoneWatchLinkMessageHandling.handleSetupResponse），必须与
            // 协商结果一致：仅当双方均声明 .compressedFinish 时才置 true。
            supportsCompressedFinish: request.peerCapabilities.contains(.compressedFinish),
            correlationId: request.messageId,
            sessionId: request.sessionId, matchId: request.handle.matchId, matchGeneration: request.handle.matchGeneration,
            kind: .setupAccepted, sender: .watch, senderSequence: sequence, sessionRevision: 0,
            sentAtEpochMilliseconds: nowMs(), payload: EmptyLinkPayload()
        )
        sendReportingError(envelope)
    }

    func rejectPendingSetup() {
        guard let request = pendingConfirmRequest else { return }
        pendingConfirmRequest = nil
        sendSetupRejection(handle: request.handle, requestId: request.messageId, reason: .userDeclined)
    }

    func clearAcceptedSetup() {
        acceptedSetup = nil
    }

    func installAuthoritativeIntentStart(handle: LinkedMatchHandle, setup: LinkedScoreboardSetup) throws {
        guard let current = activeHandle, current.sessionId == handle.sessionId,
              current.matchGeneration < handle.matchGeneration,
              !pendingSessionEnds.contains(where: { $0.handle == current }) else {
            throw WatchLinkIntentSync.Failure.missingMatch
        }
        try persistActiveIntentContext(handle: handle, setup: setup, capabilities: negotiatedPeerCapabilities)
        installIntentMatch(handle: handle, setup: setup, capabilities: negotiatedPeerCapabilities)
        acceptedSetup = .init(
            handle: handle, messageId: UUID(), setup: setup,
            senderEpochMilliseconds: intentSync.update?.startEpochMilliseconds ?? 0,
            peerCapabilities: negotiatedPeerCapabilities
        )
    }

    func installIntentMatch(handle: LinkedMatchHandle, setup: LinkedScoreboardSetup, capabilities: Set<LinkCapability>) {
        activeSetup = setup
        activeSessionId = handle.sessionId
        activeHandle = handle
        activeGameType = setup.gameType
        activeRevision = 0
        latestSnapshot = nil
        mergedDetailedActions = []
        publishedFinishedMatchIds = []
        negotiatedPeerCapabilities = capabilities
        sessionMachine = LinkSessionStateMachine(handle: handle)
        if let update = intentSync.update {
            applyConfirmedIntentProjection(update, actions: intentSync.confirmedActions(for: handle))
        }
    }

    /// A durable coordinator checkpoint is the only source for linked progress.
    func applyConfirmedIntentProjection(_ update: WatchLinkedIntentUpdate, actions: [DetailedScoreAction]) {
        guard update.handle == activeHandle, update.committedRevision >= activeRevision,
              let gameType = activeGameType else { return }
        let changed = activeRevision != update.committedRevision || latestSnapshot?.snapshot != update.confirmedSnapshot
            || actions != mergedDetailedActions
        activeRevision = update.committedRevision
        let finished = update.confirmedSnapshot.isFinished
        publishedFinishedMatchIds = finished ? [update.handle.matchId] : []
        sessionMachine = LinkSessionStateMachine(
            handle: update.handle, revision: activeRevision, completedMatchIds: publishedFinishedMatchIds,
            lifecycle: finished ? .matchFinished : .active
        )
        activeSetup = LinkedScoreboardSetup(
            gameType: gameType, maxSets: maxSets(for: update.confirmedSnapshot),
            initialSnapshot: update.confirmedSnapshot, detailedActions: actions,
            participantNames: activeSetup?.participantNames ?? [], capabilities: activeSetup?.capabilities ?? LinkProtocol.capabilities
        )
        mergedDetailedActions = actions
        latestSnapshot = .init(
            sessionId: update.handle.sessionId, revision: activeRevision, matchGeneration: update.handle.matchGeneration,
            snapshot: update.confirmedSnapshot, detailedActions: actions
        )
        if WatchResumeSessionStore.shared.session?.linkHandle == update.handle {
            if update.savedRecordID != nil {
                WatchResumeSessionStore.shared.clear()
            } else if changed, !finished, let context = resumeContext {
                WatchResumeSessionStore.shared.applyLinkedSnapshot(update.confirmedSnapshot, context: context)
            }
        }
        scheduleRetryIfNeeded()
    }

    func syncLinkedScores() {
        guard let handle = activeHandle else { return }
        #if DEBUG
        if let summary = intentSync.diagnosticSummary() { print("[WatchLink] \(summary)") }
        #endif
        intentSync.requestRecovery(handle: handle, retryUnavailable: true)
        intentSync.replayPending(handle: handle)
    }

    func leaveSession() {
        guard let handle = activeHandle else { return }
        if intentSync.unavailableActiveHandle == handle {
            _ = endLocalSession()
            return
        }
        let previous = pendingSessionEnds
        pendingSessionEnds.removeAll { $0.handle == handle }
        pendingSessionEnds.append(.init(handle: handle, revision: activeRevision))
        guard persistPendingSessionEnds() else {
            pendingSessionEnds = previous
            return
        }
        _ = endLocalSession()
        flushPendingSessionEnds()
        rescheduleRetryIfNeeded()
    }

    func exitScoreboard(sessionId: UUID) {
        guard activeHandle?.sessionId == sessionId else { return }
        if isLinkedAuthorityUnavailable(sessionId: sessionId) || intentSync.update?.savedRecordID != nil {
            leaveSession()
        } else {
            exitScoreboardToHome()
        }
    }

    func canExitScoreboard(sessionId: UUID?, isPendingFinish: Bool) -> Bool {
        !isPendingFinish || isLinkedAuthorityUnavailable(sessionId: sessionId)
    }

    private func isLinkedAuthorityUnavailable(sessionId: UUID?) -> Bool {
        guard let sessionId, let handle = activeHandle, handle.sessionId == sessionId else { return false }
        return intentSync.unavailableActiveHandle == handle
    }

    func exitScoreboardToHome() {
        guard let handle = activeHandle else { return }
        sequence += 1
        let envelope = LinkEnvelope(
            sessionId: handle.sessionId, matchId: handle.matchId, matchGeneration: handle.matchGeneration,
            kind: .scoreboardExitedToHome, sender: .watch, senderSequence: sequence,
            sessionRevision: activeRevision, sentAtEpochMilliseconds: nowMs(), payload: EmptyLinkPayload()
        )
        sendReportingError(envelope)
    }

    func discardResumableSession() {
        leaveSession()
    }

    @discardableResult
    func restoreSuspendedSession(_ context: WatchLinkResumeContext) -> Bool {
        if let live = activeHandle { return live == context.handle && intentSync.update?.handle == live }
        return restoreActiveIntentMatch(matching: context.handle)
    }

    @discardableResult
    func endLocalSession() -> Bool {
        guard let handle = activeHandle else { return true }
        do {
            try intentSync.deactivate(handle: handle) {
                try retireActiveIntentContext(handle)
            }
        } catch {
            reportPersistenceError(error)
            return false
        }
        activeSessionId = nil
        activeHandle = nil
        activeRevision = 0
        activeGameType = nil
        activeSetup = nil
        sessionMachine = nil
        acceptedSetup = nil
        latestSnapshot = nil
        mergedDetailedActions = []
        publishedFinishedMatchIds = []
        negotiatedPeerCapabilities = []
        rescheduleRetryIfNeeded()
        return true
    }

    func maxSets(for snapshot: LinkedScoreboardSnapshot) -> Int? {
        switch snapshot {
        case .rally(let state): return state.rules.maxSets
        case .tennis(let state): return state.rules.maxSets
        case .snooker(let state): return state.maxFrames
        default: return nil
        }
    }

    static func isValidLinkedSetup(_ setup: LinkedScoreboardSetup) -> Bool {
        WatchSportRegistry.isValidLinkedSetup(setup)
    }
}
