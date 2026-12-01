import Foundation
import LinkCore
import Observation
import RecordCore
import ScoreCore

extension WatchLinkService {
    func sendSetupRejection(
        handle: LinkedMatchHandle,
        requestId: UUID,
        reason: LinkSetupRejectionReason,
        detail: String? = nil
    ) {
        sequence += 1
        let envelope = LinkEnvelope(
            correlationId: requestId,
            sessionId: handle.sessionId,
            matchId: handle.matchId,
            matchGeneration: handle.matchGeneration,
            kind: .setupRejected,
            sender: .watch,
            senderSequence: sequence,
            sessionRevision: 0,
            sentAtEpochMilliseconds: nowMs(),
            payload: LinkSetupRejectedPayload(reason: reason, detail: detail)
        )
        sendReportingError(envelope)
    }

    func receive(_ data: Data) {
        guard case .envelope(let head, let frame) = intentSessionEngine.route(data) else { return }
        let supportsWire = LinkProtocol.supportsWireVersion(head.protocolVersion)
        let peer = head.capabilities ?? []
        let supportsSport = activeGameType.map { LinkProtocol.supportsLinkedSport($0, peer: peer) } ?? true
        if head.kind.carriesLinkedScoreState,
           !supportsWire || !LinkProtocol.supportsScoreSemantics(peer) || (head.handle == activeHandle && !supportsSport) {
            intentSync.markIncompatibleAuthority(for: head.handle)
            return
        }
        guard head.kind == .setupRequest || supportsWire else { return }
        let handled: Bool
        switch head.kind {
        case .setupRequest:
            handled = handleSetupRequest(frame, head: head)
        case .setupCommitted:
            handled = LinkProtocol.supportsScoreSemantics(head.capabilities ?? [])
                && (try? JSONDecoder().decode(LinkEnvelope<EmptyLinkPayload>.self, from: frame)) != nil
                && applySetupCommit(head)
        case .intentCommit, .intentCheckpoint, .matchStarted, .resyncRequest, .resyncUnavailable:
            handled = intentSync.handleIncoming(frame, head: head)
        case .sessionLeft:
            handled = handleSessionLeft(frame)
        case .statusQuery:
            handled = handleStatusQuery(frame)
        case .connectivityProbeResponse:
            handled = handleConnectivityProbeResponse(frame)
        default:
            // Scores and terminal results have exactly one authority: typed intents.
            handled = false
        }
        if handled { markCommunication() }
    }

    private func handleConnectivityProbeResponse(_ data: Data) -> Bool {
        guard let envelope = try? JSONDecoder().decode(
            LinkEnvelope<ConnectivityProbePayload>.self,
            from: data
        ), envelope.sender == .phone,
           envelope.kind == .connectivityProbeResponse,
           probeTracker.accept(
               sessionID: envelope.sessionId,
               probeID: envelope.payload.probeId
           ) else { return false }
        probeTimeoutTask?.cancel()
        probeTimeoutTask = nil
        phoneLinkTestFailure = nil
        phoneLinkTestState = .success
        return true
    }

    private func handleSetupRequest(_ data: Data, head: LinkEnvelopeHead) -> Bool {
        let handle = head.handle
        guard LinkProtocol.supportsWireVersion(head.protocolVersion) else {
            sendSetupRejection(handle: handle, requestId: head.messageId, reason: .incompatibleProtocol)
            return true
        }
        guard let envelope = try? JSONDecoder().decode(LinkEnvelope<LinkedScoreboardSetup>.self, from: data) else {
            sendSetupRejection(handle: handle, requestId: head.messageId, reason: .malformedSetup)
            return true
        }
        let peer = envelope.capabilities.intersection(envelope.payload.capabilities)
        guard LinkProtocol.supportsScoreSemantics(envelope.capabilities),
              LinkProtocol.supportsScoreSemantics(envelope.payload.capabilities),
              let negotiated = LinkProtocol.negotiate(local: LinkProtocol.capabilities, peer: peer),
              negotiated.contains(.sharedIntentSync),
              LinkProtocol.supportsLinkedSport(envelope.payload.gameType, peer: negotiated) else {
            sendSetupRejection(handle: handle, requestId: head.messageId, reason: .incompatibleProtocol)
            return true
        }
        guard envelope.sessionRevision == 0, envelope.payload.initialSnapshot != nil,
              Self.isValidLinkedSetup(envelope.payload) else {
            sendSetupRejection(handle: handle, requestId: head.messageId, reason: .unsupportedSport)
            return true
        }

        do {
            if try isRetiredIntentHandle(handle) || pendingSessionEnds.contains(where: { $0.handle == handle })
                || pendingRemoteSessionEnds[handle] != nil {
                return false
            }
        } catch {
            reportPersistenceError(error)
            return false
        }
        let request = LinkedSetupRequest(
            handle: handle, messageId: envelope.messageId, setup: envelope.payload,
            senderEpochMilliseconds: envelope.sentAtEpochMilliseconds, peerCapabilities: negotiated
        )
        if activeHandle == handle {
            guard activeGameType == request.setup.gameType else { return false }
            sendSetupAcceptance(request)
        } else if stagedSetup?.messageId == request.messageId, stagedSetup?.handle == handle {
            retryStagedSetup()
        } else if hasPendingIntentFinish {
            sendSetupRejection(
                handle: handle, requestId: envelope.messageId, reason: .userDeclined, detail: "finish_pending"
            )
        } else if activeHandle?.sessionId == handle.sessionId {
            return false // A new match in this session requires a phone matchStarted frame.
        } else {
            pendingConfirmRequest = request
        }
        return true
    }

    private func handleSessionLeft(_ data: Data) -> Bool {
        guard let envelope = try? JSONDecoder().decode(LinkEnvelope<EmptyLinkPayload>.self, from: data) else {
            return false
        }
        pendingRemoteSessionEnds[envelope.handle] = envelope
        retryRemoteSessionEnds()
        rescheduleRetryIfNeeded()
        return true
    }

    func retryRemoteSessionEnds() {
        guard !pendingRemoteSessionEnds.isEmpty else { return }
        for (handle, envelope) in pendingRemoteSessionEnds {
            if pendingConfirmRequest?.handle == handle { pendingConfirmRequest = nil }
            if handle == activeHandle {
                guard endLocalSession() else { continue }
                if WatchResumeSessionStore.shared.session?.linkHandle == handle {
                    WatchResumeSessionStore.shared.clear()
                }
            } else {
                do {
                    try retireActiveIntentContext(handle)
                } catch {
                    reportPersistenceError(error)
                    continue
                }
            }
            if stagedSetup?.handle == handle {
                stagedSetup = nil
                contextStore.removeObject(forKey: stagedSetupKey)
            }
            pendingRemoteSessionEnds.removeValue(forKey: handle)
            if envelope.capabilities.contains(.sessionEndReceipt) { sendSessionEndReceipt(for: envelope) }
        }
        do {
            if pendingRemoteSessionEnds.isEmpty {
                try outboxStore.removeOrThrow(forKey: remoteSessionEndsKey)
            } else {
                try outboxStore.setOrThrow(
                    JSONEncoder().encode(Array(pendingRemoteSessionEnds.values)), forKey: remoteSessionEndsKey
                )
            }
        } catch {
            reportPersistenceError(error)
        }
    }

    func hasPendingRemoteEnd(for handle: LinkedMatchHandle) -> Bool {
        pendingRemoteSessionEnds[handle] != nil
    }

    private func sendSessionEndReceipt(for end: LinkEnvelope<EmptyLinkPayload>) {
        sequence += 1
        let receipt = LinkEnvelope(
            correlationId: end.messageId,
            sessionId: end.sessionId, matchId: end.matchId, matchGeneration: end.matchGeneration,
            kind: .sessionEndReceipt, sender: .watch, senderSequence: sequence,
            sessionRevision: end.sessionRevision, sentAtEpochMilliseconds: nowMs(), payload: EmptyLinkPayload()
        )
        Task {
            guard let data = try? JSONEncoder().encode(receipt) else { return }
            _ = try? await sendReplayableIntentFrame(data, peerSupportsFileTransfer: false)
        }
    }

    private func handleStatusQuery(_ data: Data) -> Bool {
        guard let envelope = try? JSONDecoder().decode(LinkEnvelope<EmptyLinkPayload>.self, from: data),
              envelope.sender == .phone,
              envelope.kind == .statusQuery,
              let sessionId = activeSessionId,
              envelope.handle == activeHandle else { return false }
        sequence += 1
        let response = LinkEnvelope(
            correlationId: envelope.messageId,
            sessionId: sessionId,
            matchId: activeHandle?.matchId,
            matchGeneration: activeHandle?.matchGeneration ?? 1,
            kind: .statusResponse,
            sender: .watch,
            senderSequence: sequence,
            sessionRevision: activeRevision,
            sentAtEpochMilliseconds: nowMs(),
            payload: LinkStatusPayload(revision: activeRevision)
        )
        sendReportingError(response)
        return true
    }

}
