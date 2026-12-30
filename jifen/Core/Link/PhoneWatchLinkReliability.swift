import Foundation
import LinkCore
import Observation
import RecordCore
import ScoreCore
import UIKit


extension PhoneWatchLinkService {
    func startInteractiveSession(
        gameType: ScoreCore.GameType,
        maxSets: Int? = nil,
        initialSnapshot: LinkedScoreboardSnapshot,
        participantNames: [String]? = nil
    ) async throws -> UUID {
        if setupContinuation != nil {
            trackSetupAnalyticsResult(.timeout)
        }
        setupAnalyticsGameType = GameType(scoreCoreGameType: gameType)?.analyticsIdentifier
            ?? String(describing: gameType).lowercased()
        didTrackSetupAnalyticsResult = false
        AppAnalytics.track(.watchLinkStart, parameters: [
            .gameType: .string(setupAnalyticsGameType ?? "unknown"),
            .entryPoint: .string(AnalyticsEntryPoint.watchLink.rawValue),
            .sourceSurface: .string(AnalyticsSourceSurface.phone.rawValue)
        ])
        guard Self.phoneInteractiveStartSupported(gameType) else {
            trackSetupAnalyticsResult(.notReachable)
            throw InteractiveStartError.watchUnavailable
        }
        do {
            try validateInteractiveWatchAvailability()
        } catch {
            trackSetupAnalyticsResult(.notReachable)
            throw error
        }
        if setupContinuation != nil {
            let continuation = setupContinuation
            setupContinuation = nil
            if let existing = activeSession?.sessionId {
                leaveSession(existing)
            } else {
                clearSession()
            }
            continuation?.resume(throwing: InteractiveStartError.setupTimedOut)
        }
        setupTimeoutTask?.cancel()

        let sessionId = UUID()
        let setup = LinkedScoreboardSetup(
            gameType: gameType,
            maxSets: maxSets,
            initialSnapshot: initialSnapshot,
            participantNames: participantNames ?? []
        )
        if let existing = activeSession?.sessionId {
            leaveSession(existing)
        }
        cancelPendingStatusQuery()
        peerSupportsCompressedFinish = false
        negotiatedPeerCapabilities = []
        committedSetupRequestID = nil
        mergedDetailedActions = []
        activeSession = ActiveSession(
            handle: LinkedMatchHandle(sessionId: sessionId),
            gameType: gameType,
            revision: 0,
            setup: setup,
            completedMatchIds: []
        )
        if let session = activeSession {
            installStateMachine(from: session, lifecycle: .starting)
        }
        latestRemoteSnapshot = nil
        finishedRecordId = nil
        lastErrorMessage = nil
        let seedEpochMilliseconds = nowMs()
        sequence += 1
        let envelope = LinkEnvelope(
            supportsCompressedFinish: true,
            sessionId: sessionId,
            matchId: activeSession?.handle.matchId,
            matchGeneration: activeSession?.handle.matchGeneration ?? 1,
            kind: .setupRequest,
            sender: .phone,
            senderSequence: sequence,
            sessionRevision: 0,
            sentAtEpochMilliseconds: seedEpochMilliseconds,
            payload: setup
        )
        pendingSetupMessageId = envelope.messageId
        pendingSetupEpochMilliseconds = seedEpochMilliseconds
        _ = sessionMachine?.beginSetup(correlationId: envelope.messageId)
        return try await withCheckedThrowingContinuation { continuation in
            setupContinuation = continuation
            setupTimeoutTask = Task { [weak self] in
                do {
                    try await Task.sleep(nanoseconds: UInt64(Self.setupTimeoutSeconds * 1_000_000_000))
                } catch {
                    return
                }
                await MainActor.run {
                    self?.expireSetup(requestID: envelope.messageId)
                }
            }
            Task { [weak self] in
                guard let self, self.pendingSetupMessageId == envelope.messageId else { return }
                do {
                    // setup 信封内嵌 LinkedScoreboardSetup（含 detailedActions），
                    // 接管场景下可能超限，统一走裁剪编码。
                    let data = LinkEnvelopeEncoding.encodedData(envelope)
                    try self.transport.sendInteractive(data)
                } catch {
                    guard self.pendingSetupMessageId == envelope.messageId,
                          self.activeSession?.sessionId == sessionId,
                          let cont = self.setupContinuation else { return }
                    self.setupContinuation = nil
                    self.pendingSetupMessageId = nil
                    self.setupTimeoutTask?.cancel()
                    self.setupTimeoutTask = nil
                    self.clearSession()
                    if error as? WatchConnectivityTransportError == .peerNotReachable {
                        self.trackSetupAnalyticsResult(.notReachable)
                        cont.resume(throwing: InteractiveStartError.watchAppNotForeground)
                    } else {
                        self.trackSetupAnalyticsResult(.failed)
                        cont.resume(throwing: error)
                    }
                }
            }
        }
    }

    func expireSetup(requestID: UUID) {
        guard requestID == pendingSetupMessageId, let sessionId = activeSession?.sessionId,
              let continuation = setupContinuation else { return }
        setupContinuation = nil
        pendingSetupMessageId = nil
        setupTimeoutTask?.cancel()
        setupTimeoutTask = nil
        trackSetupAnalyticsResult(.timeout)
        leaveSession(sessionId)
        continuation.resume(throwing: InteractiveStartError.setupTimedOut)
    }

    func sendEnvelope<Payload: Codable & Sendable>(_ envelope: LinkEnvelope<Payload>) async throws {
        try await transport.sendRealtime(JSONEncoder().encode(envelope))
    }

    func scheduleRetryIfNeeded() {
        guard ackRetryTask == nil,
              let delayNanoseconds = nextRetryDelayNanoseconds() else { return }
        ackRetryTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: delayNanoseconds)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.ackRetryTask = nil
            self.performRetryWork()
            self.scheduleRetryIfNeeded()
        }
    }

    func rescheduleRetryIfNeeded() {
        ackRetryTask?.cancel()
        ackRetryTask = nil
        scheduleRetryIfNeeded()
    }

    private func nextRetryDelayNanoseconds() -> UInt64? {
        guard transport.status.isActivated else { return nil }
        return intentSessionEngine.nextRetryDelayNanoseconds(hasPendingSessionEnd: pendingSessionEnds.contains {
            shouldSendSessionEnd($0)
        })
    }

    func performRetryWork() {
        flushPendingSessionEnds()
    }

    func nowMs() -> Int64 { clock.nowEpochMilliseconds() }

    @discardableResult
    func persistPendingSessionEnds() -> Bool {
        do {
            if pendingSessionEnds.isEmpty {
                try outboxStore.removeOrThrow(forKey: pendingSessionEndsKey)
            } else {
                let data = try JSONEncoder().encode(pendingSessionEnds)
                try outboxStore.setOrThrow(data, forKey: pendingSessionEndsKey)
            }
            return true
        } catch {
            reportPersistenceError(error)
            return false
        }
    }

    func flushPendingSessionEnds() {
        guard transport.status.isActivated, !pendingSessionEnds.isEmpty, persistPendingSessionEnds() else { return }
        for request in pendingSessionEnds where shouldSendSessionEnd(request) {
            let sessionId = request.handle.sessionId
            pendingSessionEndInFlight.insert(sessionId)
            sequence += 1
            let envelope = LinkEnvelope(
                messageId: request.receiptId ?? UUID(),
                sessionId: sessionId,
                matchId: request.handle.matchId,
                matchGeneration: request.handle.matchGeneration,
                kind: .sessionLeft,
                sender: .phone,
                senderSequence: sequence,
                sessionRevision: request.revision,
                sentAtEpochMilliseconds: nowMs(),
                payload: EmptyLinkPayload()
            )
            Task { [weak self] in
                guard let self else { return }
                defer {
                    self.pendingSessionEndInFlight.remove(sessionId)
                    self.rescheduleRetryIfNeeded()
                }
                guard self.pendingSessionEnds.contains(request) else { return }
                do {
                    let data = try JSONEncoder().encode(envelope)
                    if self.activeSession?.handle == request.handle {
                        // Retire the durable resume pointer before dropping the queued end.
                        try self.contextStore.removeOrThrow(forKey: self.contextKey)
                        self.clearSession()
                    }
                    if let receiptId = request.receiptId {
                        // Queue once for background delivery. A reachable
                        // Watch can receive retries until its receipt arrives.
                        if self.sentSessionEndsAwaitingReceipt.contains(receiptId) {
                            try self.transport.sendInteractive(data)
                        } else {
                            try self.transport.enqueueDurable(data)
                            self.sentSessionEndsAwaitingReceipt.insert(receiptId)
                        }
                        return
                    }
                    try self.transport.enqueueDurable(data)
                    let previousRequests = self.pendingSessionEnds
                    self.pendingSessionEnds.removeAll { $0 == request }
                    if !self.persistPendingSessionEnds() {
                        self.pendingSessionEnds = previousRequests
                    }
                } catch {
                    // 入队失败（会话未激活等）静默留在队列，重试循环与连接恢复时
                    // 的 flush 会继续投递。
                    #if DEBUG
                    print("[PhoneLink] flushPendingSessionEnds failed: \(error.localizedDescription)")
                    #endif
                }
            }
        }
    }

    private func shouldSendSessionEnd(_ request: LinkPendingSessionEnd) -> Bool {
        guard !pendingSessionEndInFlight.contains(request.handle.sessionId) else { return false }
        guard let receiptId = request.receiptId else { return true }
        return transport.isReachable || !sentSessionEndsAwaitingReceipt.contains(receiptId)
    }

    @discardableResult
    func persistContext() -> Bool {
        do {
            guard let session = activeSession else {
                try contextStore.removeOrThrow(forKey: contextKey)
                return true
            }
            let context = PhoneLinkResumeContext(
                handle: session.handle,
                setup: LinkedScoreboardSetup(
                    gameType: session.gameType, participantNames: session.setup.participantNames
                ),
                revision: 0,
                latestAuthoritativeSnapshot: nil,
                detailedActions: [],
                completedMatchIds: [],
                pendingTerminalMessageIds: [],
                finishedRecordId: nil,
                peerSupportsCompressedFinish: peerSupportsCompressedFinish,
                negotiatedPeerCapabilities: negotiatedPeerCapabilities,
                committedSetupRequestID: committedSetupRequestID
            )
            try contextStore.setOrThrow(JSONEncoder().encode(context), forKey: contextKey)
            return true
        } catch {
            reportPersistenceError(error)
            return false
        }
    }

    private func reportPersistenceError(_ error: Error) {
        lastErrorMessage = String(
            format: NSLocalizedString(
                "linked_score_persistence_failed",
                value: "无法保存联动恢复数据：%@",
                comment: ""
            ),
            error.localizedDescription
        )
    }

    func restoreContext() {
        guard let data = contextStore.data(forKey: contextKey),
              let context = try? JSONDecoder().decode(PhoneLinkResumeContext.self, from: data),
              let capabilities = context.negotiatedPeerCapabilities,
              LinkProtocol.requiredCapabilities.isSubset(of: capabilities),
              LinkProtocol.supportsScoreSemantics(capabilities),
              !pendingSessionEnds.contains(where: { $0.handle == context.handle }) else {
            contextStore.removeObject(forKey: contextKey)
            return
        }
        let session = ActiveSession(
            handle: context.handle, gameType: context.setup.gameType,
            revision: 0, setup: context.setup, completedMatchIds: []
        )
        activeSession = session
        installStateMachine(from: session)
        peerSupportsCompressedFinish = context.peerSupportsCompressedFinish == true
        negotiatedPeerCapabilities = capabilities
        committedSetupRequestID = context.committedSetupRequestID
    }
}
