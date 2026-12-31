import Foundation
import LinkCore
import Observation
import RecordCore
import ScoreCore
import UIKit


extension PhoneWatchLinkService {
    func handleIncoming(_ data: Data) {
        guard case .envelope(let head, let data) = intentSessionEngine.route(data) else { return }
        if head.kind != .setupAccepted && head.kind != .setupRejected {
            guard LinkProtocol.supportsWireVersion(head.protocolVersion) else {
                if head.kind == .resyncRequest {
                    sendRecoveryUnavailable(handle: head.handle, requestID: head.messageId)
                }
                return
            }
        }
        switch head.kind {
        case .commonNamesSyncRequest: _ = handleCommonNamesSyncRequest(data)
        case .connectivityProbe: _ = handleConnectivityProbe(data)
        case .setupAccepted, .setupRejected: _ = handleSetupResponse(data)
        case .intentSubmit: receiveWatchIntent(data)
        case .resyncRequest: receiveWatchIntentRecoveryRequest(data)
        case .scoreboardExitedToHome: _ = handleScoreboardExitedToHome(data)
        case .sessionLeft: _ = handleSessionLeft(data)
        case .sessionEndReceipt: handleSessionEndReceipt(head)
        case .statusQuery, .statusResponse: _ = handleStatus(data)
        case .setupRequest, .setupCommitted, .matchStarted, .intentCommit, .intentCheckpoint, .acknowledgement, .recordAcknowledgement,
             .stateSnapshot, .matchFinished, .connectivityProbeResponse,
             .resyncUnavailable:
            break
        }
    }

    private func handleCommonNamesSyncRequest(_ data: Data) -> Bool {
        guard let envelope = try? JSONDecoder().decode(
            LinkEnvelope<CommonNamesSyncRequestPayload>.self,
            from: data
        ), envelope.sender == .watch,
           envelope.kind == .commonNamesSyncRequest else { return false }
        pushCommonNamesToWatch()
        return true
    }

    private func handleConnectivityProbe(_ data: Data) -> Bool {
        guard let envelope = try? JSONDecoder().decode(
            LinkEnvelope<ConnectivityProbePayload>.self,
            from: data
        ), envelope.sender == .watch,
           envelope.kind == .connectivityProbe,
           envelope.sessionId == envelope.payload.probeId else { return false }
        sequence += 1
        let response = LinkEnvelope(
            sessionId: envelope.sessionId,
            kind: .connectivityProbeResponse,
            sender: .phone,
            senderSequence: sequence,
            sessionRevision: 0,
            sentAtEpochMilliseconds: nowMs(),
            payload: envelope.payload
        )
        do {
            let responseData = try JSONEncoder().encode(response)
            try transport.sendInteractive(responseData)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
        return true
    }

    private func handleSetupResponse(_ data: Data) -> Bool {
        if let accepted = try? JSONDecoder().decode(LinkEnvelope<EmptyLinkPayload>.self, from: data),
           accepted.kind == .setupAccepted,
           accepted.sender == .watch,
           let requestID = accepted.correlationId {
            let isPending = setupContinuation != nil && accepted.handle == activeSession?.handle
                && requestID == pendingSetupMessageId
            guard isPending else {
                guard LinkProtocol.supportsWireVersion(accepted.protocolVersion),
                      accepted.capabilities.contains(.setupCommit) else { return false }
                // A staged watch may retry after either process restarts.
                if accepted.handle == activeSession?.handle, requestID == committedSetupRequestID,
                   canEditLinkedMatch {
                    sendIntentFrame(.setupCommitted, payload: EmptyLinkPayload(), handle: accepted.handle,
                                    revision: 0, correlationId: requestID)
                } else if accepted.handle != activeSession?.handle
                            || (setupContinuation == nil && !canEditLinkedMatch) {
                    sendIntentFrame(.sessionLeft, payload: EmptyLinkPayload(), handle: accepted.handle, revision: 0)
                }
                return true
            }
            setupTimeoutTask?.cancel()
            setupTimeoutTask = nil
            guard LinkProtocol.supportsWireVersion(accepted.protocolVersion),
                  let negotiated = LinkProtocol.negotiate(local: LinkProtocol.capabilities, peer: accepted.capabilities) else {
                failSetupAcceptance(sessionId: accepted.sessionId, reason: .incompatibleProtocol)
                return true
            }
            if let gameType = activeSession?.gameType, !LinkProtocol.supportsLinkedSport(gameType, peer: negotiated) {
                failSetupAcceptance(sessionId: accepted.sessionId, reason: .incompatibleProtocol)
                return true
            }
            let supportsCompressedFinish = negotiated.contains(.compressedFinish) && accepted.supportsCompressedFinish == true
            if activeSession?.gameType == .basketballTraining, !supportsCompressedFinish {
                failSetupAcceptance(sessionId: accepted.sessionId, reason: .unsupportedSport)
                return true
            }
            peerSupportsCompressedFinish = supportsCompressedFinish
            negotiatedPeerCapabilities = negotiated
            guard let seedEpoch = pendingSetupEpochMilliseconds, var machine = sessionMachine,
                  machine.resolveSetup(correlationId: requestID, accepted: true) else {
                failSetupAcceptance(sessionId: accepted.sessionId, reason: .malformedSetup)
                return true
            }
            do {
                try prepareIntentMatch(initialEpochMilliseconds: seedEpoch)
            } catch {
                lastErrorMessage = error.localizedDescription
                failSetupAcceptance(sessionId: accepted.sessionId, reason: .malformedSetup)
                return true
            }
            sessionMachine = machine
            synchronizeActiveSessionFromStateMachine()
            if let session = activeSession,
               let snapshot = session.setup.initialSnapshot {
                latestRemoteSnapshot = .init(
                    sessionId: session.sessionId,
                    revision: session.revision,
                    matchGeneration: session.handle.matchGeneration,
                    snapshot: snapshot,
                    detailedActions: session.setup.detailedActions
                )
            }
            committedSetupRequestID = negotiated.contains(.setupCommit) ? requestID : nil
            guard persistContext() else {
                failSetupAcceptance(sessionId: accepted.sessionId, reason: .malformedSetup)
                return true
            }
            pendingSetupMessageId = nil
            pendingSetupEpochMilliseconds = nil
            if committedSetupRequestID != nil {
                sendIntentFrame(.setupCommitted, payload: EmptyLinkPayload(), handle: accepted.handle,
                                revision: 0, correlationId: requestID)
            }
            trackSetupAnalyticsResult(.success)
            setupContinuation?.resume(returning: accepted.sessionId)
            setupContinuation = nil
            return true
        }
        if let rejected = try? JSONDecoder().decode(LinkEnvelope<LinkSetupRejectedPayload>.self, from: data),
           rejected.kind == .setupRejected,
           rejected.sender == .watch,
           setupContinuation != nil,
           let expectedCorrelationId = pendingSetupMessageId,
           rejected.handle == activeSession?.handle,
           rejected.correlationId == expectedCorrelationId {
            setupTimeoutTask?.cancel()
            setupTimeoutTask = nil
            if let correlationId = rejected.correlationId,
               var machine = sessionMachine {
                _ = machine.resolveSetup(
                    correlationId: correlationId,
                    accepted: false
                )
                sessionMachine = machine
            }
            clearSession()
            pendingSetupMessageId = nil
            lastSetupRejectionReason = rejected.payload.reason
            trackSetupAnalyticsResult(.rejected)
            let startError: InteractiveStartError = (
                rejected.payload.reason == .incompatibleProtocol || rejected.payload.reason == .unsupportedSport
            ) ? .watchVersionUpgradeRequired : .setupRejected
            setupContinuation?.resume(throwing: startError)
            setupContinuation = nil
            return true
        }
        return false
    }

    private func failSetupAcceptance(sessionId: UUID, reason: LinkSetupRejectionReason) {
        let continuation = setupContinuation
        setupContinuation = nil
        pendingSetupMessageId = nil
        leaveSession(sessionId)
        clearSession()
        lastSetupRejectionReason = reason
        trackSetupAnalyticsResult(.rejected)
        let startError: InteractiveStartError = (
            reason == .incompatibleProtocol || reason == .unsupportedSport
        ) ? .watchVersionUpgradeRequired : .setupRejected
        continuation?.resume(throwing: startError)
    }

    private func handleSessionLeft(_ data: Data) -> Bool {
        guard let envelope = try? JSONDecoder().decode(LinkEnvelope<EmptyLinkPayload>.self, from: data),
              envelope.sender == .watch,
              envelope.kind == .sessionLeft else { return false }
        guard envelope.handle == activeSession?.handle else { return false }
        let continuation = setupContinuation
        if continuation != nil {
            setupContinuation = nil
            setupTimeoutTask?.cancel()
            setupTimeoutTask = nil
            trackSetupAnalyticsResult(.rejected)
        }
        let pendingCount = pendingSessionEnds.count
        for request in pendingSessionEnds where request.handle.sessionId == envelope.sessionId {
            if let receiptId = request.receiptId { sentSessionEndsAwaitingReceipt.remove(receiptId) }
        }
        pendingSessionEnds.removeAll { $0.handle.sessionId == envelope.sessionId }
        if pendingSessionEnds.count != pendingCount {
            persistPendingSessionEnds()
            rescheduleRetryIfNeeded()
        }
        clearSession()
        continuation?.resume(throwing: InteractiveStartError.setupRejected)
        return true
    }

    private func handleSessionEndReceipt(_ head: LinkEnvelopeHead) {
        guard let receiptId = head.correlationId,
              let request = pendingSessionEnds.first(where: {
                  $0.receiptId == receiptId && $0.handle == head.handle
              }) else { return }
        let previous = pendingSessionEnds
        pendingSessionEnds.removeAll { $0 == request }
        if persistPendingSessionEnds() {
            sentSessionEndsAwaitingReceipt.remove(receiptId)
        } else {
            pendingSessionEnds = previous
        }
        rescheduleRetryIfNeeded()
    }

    private func handleScoreboardExitedToHome(_ data: Data) -> Bool {
        guard let envelope = try? JSONDecoder().decode(LinkEnvelope<EmptyLinkPayload>.self, from: data),
              envelope.sender == .watch,
              envelope.kind == .scoreboardExitedToHome,
              envelope.sessionId == activeSession?.sessionId else { return false }
        // Keep the watch as controller while its resumable game is on the home screen.
        persistContext()
        return true
    }

    private func handleStatus(_ data: Data) -> Bool {
        guard let envelope = try? JSONDecoder().decode(LinkEnvelope<LinkStatusPayload>.self, from: data),
              envelope.sender == .watch,
              envelope.kind == .statusResponse,
              envelope.correlationId == pendingStatusCorrelationId,
              let session = activeSession,
              envelope.sessionId == session.sessionId,
              envelope.handle == session.handle else { return false }
        pendingStatusCorrelationId = nil
        statusTimeoutTask?.cancel()
        statusTimeoutTask = nil
        resumeStatusContinuations(returning: envelope.payload)
        return true
    }
}
