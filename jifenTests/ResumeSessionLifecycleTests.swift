import Foundation
import PersistenceCore
import RecordCore
import ScoreCore
import SessionCore
import SwiftUI
import UIKit
import XCTest
@testable import jifen

@MainActor
final class ResumeSessionLifecycleTests: XCTestCase {
    func testTournamentResumeKeepsFoulsRulesAndAtomicUndoAfterReload() async throws {
        let config = NineBallChaseConfig(smallGold: 9, ruleFamily: .tournament,
            thirdFoul: 5, breakRule: .alternate, totalRacks: 3)
        let state = NineBallChaseState.initial(config: config, playerNames: ["A", "B"], ruleVersion: 3, breakerPlayer: 1)
        let seed = ScoreSession<NineBallChaseState, NineBallChaseEvent>(gameType: .nineBall,
            ruleFamily: .s2, reducerType: "nine_ball/v3", state: state, participants: participants)
        let core = ScoreSessionCore(seedSession: seed, reducer: NineBallChaseReducer())
        for _ in 0..<2 { _ = await core.dispatch(actorId: "phone", intent: .tournamentEvent(player: 0, kind: .foul), at: 1) }
        let before = await core.snapshot().state
        let data = try JSONEncoder().encode(await core.resumeBundle())
        let bundle = try JSONDecoder().decode(ScoreSessionResumeBundle<NineBallChaseState, NineBallChaseEvent, NineBallChaseIntent>.self, from: data)
        XCTAssertEqual(bundle.currentSession.state, before)
        XCTAssertEqual(before.rackFouls, [2, 0, 0, 0])
        let restored = ScoreSessionCore(resumeBundle: bundle, reducer: NineBallChaseReducer())
        _ = await restored.dispatch(actorId: "phone", intent: .tournamentEvent(player: 0, kind: .foul), at: 2)
        let after = await restored.snapshot().state
        XCTAssertEqual(after.playerPoints, [0, 7, 0, 0])
        XCTAssertEqual(after.roundNumber, 2)
        XCTAssertEqual(after.breakerPlayer, 0)
        XCTAssertEqual(after.rackFouls, [0, 0, 0, 0])
        let undone = await restored.undo(actorId: "phone")
        XCTAssertTrue(undone)
        let undoneState = await restored.snapshot().state
        XCTAssertEqual(undoneState, before)
        let archived = try XCTUnwrap(AbandonedResumeRecordBuilder.build(envelope: envelope(
            sessionID: seed.sessionId, gameType: .nineBall, payloadKind: .scoreSessionBundle, payload: data),
            abandonedAt: Date(timeIntervalSince1970: 200)))
        XCTAssertEqual(archived.extraData?["chaseRackFouls"]?.value as? [Int], [2, 0, 0, 0])
        let setup = ScoreboardRecordConfiguration.setup(from: archived)
        guard case let .nineBall(_, savedConfig) = setup.billiardsConfiguration(for: .nineBall) else { return XCTFail() }
        XCTAssertEqual(savedConfig, config)
        XCTAssertEqual(setup.nineBallBreakerPlayer, 1)
    }

    func testAbandonedSnookerArchiveAndDraftKeepShortRedsFormat() async throws {
        let state = SnookerReducer().reduce(
            state: SnookerState.initial(striker: .left, maxFrames: 3, initialReds: 10),
            intent: .potBall(points: 1),
            at: 1
        ).state
        let seed = ScoreSession<SnookerState, SnookerEvent>(
            gameType: .snooker,
            ruleFamily: .s2,
            reducerType: "snooker/v1",
            state: state,
            participants: participants
        )
        let core = ScoreSessionCore(seedSession: seed, reducer: SnookerReducer())
        let data = try JSONEncoder().encode(await core.resumeBundle())
        let envelope = envelope(
            sessionID: seed.sessionId,
            gameType: .snooker,
            payloadKind: .scoreSessionBundle,
            payload: data
        )
        let archived = try XCTUnwrap(AbandonedResumeRecordBuilder.build(
            envelope: envelope,
            abandonedAt: Date(timeIntervalSince1970: 200)
        ))
        XCTAssertEqual(archived.mergedProjectConfiguration["snookerInitialReds"]?.value as? Int, 10)
        XCTAssertEqual(archived.mergedProjectConfiguration["maxSets"]?.value as? Int, 3)
        XCTAssertEqual(ScoreboardRecordConfiguration.setup(from: archived).snookerInitialReds, 10)
        let draft = try XCTUnwrap(AbandonedResumeRecordBuilder.buildDraft(envelope: envelope))
        XCTAssertEqual(draft.mergedProjectConfiguration["snookerInitialReds"]?.value as? Int, 10)

        let fullReds = SnookerReducer().reduce(
            state: SnookerState.initial(striker: .left, maxFrames: 1, initialReds: 15),
            intent: .potBall(points: 1),
            at: 1
        ).state
        let fullSeed = ScoreSession<SnookerState, SnookerEvent>(
            gameType: .snooker,
            ruleFamily: .s2,
            reducerType: "snooker/v1",
            state: fullReds,
            participants: participants
        )
        let fullCore = ScoreSessionCore(seedSession: fullSeed, reducer: SnookerReducer())
        let fullData = try JSONEncoder().encode(await fullCore.resumeBundle())
        let fullRecord = try XCTUnwrap(AbandonedResumeRecordBuilder.build(
            envelope: self.envelope(
                sessionID: fullSeed.sessionId,
                gameType: .snooker,
                payloadKind: .scoreSessionBundle,
                payload: fullData
            ),
            abandonedAt: Date(timeIntervalSince1970: 200)
        ))
        XCTAssertNil(fullRecord.mergedProjectConfiguration["snookerInitialReds"])
    }

    func testNineBallHandoffZeroPointDraftIsPreserved() async throws {
        let config = NineBallChaseConfig(handoffEnabled: true)
        let state = NineBallChaseState.initial(config: config, playerNames: ["A", "B"], ruleVersion: 2, breakerPlayer: 0)
        let seed = ScoreSession<NineBallChaseState, NineBallChaseEvent>(
            gameType: .nineBall,
            ruleFamily: .s2,
            reducerType: "nine_ball/v2",
            state: state,
            participants: participants
        )
        let core = ScoreSessionCore(seedSession: seed, reducer: NineBallChaseReducer())
        _ = await core.dispatch(
            actorId: "phone",
            intent: .chaseTransfer(player: 0, kind: .handoff, payer: nil, continuePlayer: 1),
            at: 100_001
        )
        let after = await core.snapshot().state
        XCTAssertEqual(after.playerPoints, [0, 0, 0, 0])
        XCTAssertEqual(after.playerCounts[0][6], 1)
        XCTAssertEqual(after.currentShooter, 1)

        let data = try JSONEncoder().encode(await core.resumeBundle())
        let envelope = envelope(
            sessionID: seed.sessionId,
            gameType: .nineBall,
            payloadKind: .scoreSessionBundle,
            payload: data
        )
        let draft = try XCTUnwrap(AbandonedResumeRecordBuilder.buildDraft(envelope: envelope))
        XCTAssertEqual(draft.status, .draft)
        let archived = try XCTUnwrap(AbandonedResumeRecordBuilder.build(
            envelope: envelope,
            abandonedAt: Date(timeIntervalSince1970: 200)
        ))
        XCTAssertEqual(archived.team1FinalScore, 0)
        XCTAssertEqual(archived.team2FinalScore, 0)
        XCTAssertGreaterThanOrEqual(archived.totalScoreChanges, 1)
    }

    private enum StubError: Error {
        case write
        case remove
    }

    func testEmptyManualResumeIsDeletedWithoutCreatingHistory() async throws {
        let envelope = try manualEnvelope(score: 0, totalScoreChanges: 0)
        var writes: [ScoreboardRecord] = []
        var removals: [UUID] = []
        let coordinator = coordinator(
            envelope: envelope,
            recordLookup: { _ in nil },
            recordWriter: { writes.append($0) },
            resumeRemover: { removals.append($0) }
        )

        let result = try await coordinator.abandon(sessionID: envelope.sessionId)

        XCTAssertEqual(result, .discardedWithoutProgress)
        XCTAssertTrue(writes.isEmpty)
        XCTAssertEqual(removals, [envelope.sessionId])
    }

    func testMeaningfulManualResumeWritesAbandonedRecordBeforeRemoval() async throws {
        let envelope = try manualEnvelope(score: 3, totalScoreChanges: 1)
        var order: [String] = []
        var written: ScoreboardRecord?
        let coordinator = coordinator(
            envelope: envelope,
            recordLookup: { _ in nil },
            recordWriter: {
                order.append("write")
                written = $0
            },
            resumeRemover: { _ in order.append("remove") }
        )

        let result = try await coordinator.abandon(sessionID: envelope.sessionId)

        XCTAssertEqual(order, ["write", "remove"])
        XCTAssertEqual(written?.status, .abandoned)
        XCTAssertEqual(written?.team1FinalScore, 3)
        XCTAssertEqual(result, .archived(recordID: written!.id, recordWritten: true))
    }

    func testRecordWriteFailurePreservesResumeForRetry() async throws {
        let envelope = try manualEnvelope(score: 1, totalScoreChanges: 1)
        var removed = false
        let coordinator = coordinator(
            envelope: envelope,
            recordLookup: { _ in nil },
            recordWriter: { _ in throw StubError.write },
            resumeRemover: { _ in removed = true }
        )

        do {
            _ = try await coordinator.abandon(sessionID: envelope.sessionId)
            XCTFail("Expected archive write failure")
        } catch StubError.write {
            XCTAssertFalse(removed)
        }
    }

    func testCleanupFailureRetriesWithoutRewritingAbandonedRecord() async throws {
        let envelope = try manualEnvelope(score: 2, totalScoreChanges: 1)
        var stored: ScoreboardRecord?
        var writeCount = 0
        var removeCount = 0
        let first = coordinator(
            envelope: envelope,
            recordLookup: { _ in stored },
            recordWriter: {
                writeCount += 1
                stored = $0
            },
            resumeRemover: { _ in
                removeCount += 1
                throw StubError.remove
            }
        )

        do {
            _ = try await first.abandon(sessionID: envelope.sessionId)
            XCTFail("Expected cleanup failure")
        } catch StubError.remove {
            XCTAssertEqual(stored?.status, .abandoned)
            XCTAssertEqual(writeCount, 1)
        }

        let retry = coordinator(
            envelope: envelope,
            recordLookup: { _ in stored },
            recordWriter: { _ in writeCount += 1 },
            resumeRemover: { _ in removeCount += 1 }
        )
        let result = try await retry.abandon(sessionID: envelope.sessionId)

        XCTAssertEqual(writeCount, 1)
        XCTAssertEqual(removeCount, 2)
        XCTAssertEqual(result, .archived(recordID: stored!.id, recordWritten: false))
    }

    func testArchiveIfExpiredUsesStartTimeAndLeavesBoundarySessionResumable() async throws {
        let envelope = try manualEnvelope(
            score: 1,
            totalScoreChanges: 1,
            startedAtMilliseconds: 1_000
        )
        var removed = false
        let coordinator = coordinator(
            envelope: envelope,
            recordLookup: { _ in nil },
            recordWriter: { _ in },
            resumeRemover: { _ in removed = true }
        )
        let boundary = Date(
            timeIntervalSince1970: TimeInterval(1_000 + 48 * 60 * 60 * 1_000) / 1_000
        )

        let retained = try await coordinator.archiveIfExpired(
            sessionID: envelope.sessionId,
            now: boundary
        )

        XCTAssertNil(retained)
        XCTAssertFalse(removed)
    }

    func testManualPayloadPreservesEveryExactCatalogGameType() throws {
        XCTAssertEqual(ScoreCore.GameType.allCases.count, 37)
        for exactType in ScoreCore.GameType.allCases {
            guard let appType = GameType(scoreCoreGameType: exactType) else {
                return XCTFail("Missing app mapping for \(exactType.rawValue)")
            }
            let id = UUID()
            let record = ScoreboardRecord(
                id: id.uuidString,
                gameType: appType,
                startTime: Date(timeIntervalSince1970: 100),
                team1Name: "A",
                team2Name: "B",
                team1FinalScore: 1,
                team2FinalScore: 0,
                totalScoreChanges: 1,
                projectConfiguration: [
                    ScoreboardRecordConfiguration.Key.scoreCoreGameType: AnyCodable(exactType.rawValue)
                ],
                status: .draft
            )
            let state = ManualScoreboardResumeState(record: record, scoreCoreGameType: exactType)
            let envelope = ResumeSessionEnvelope(
                sessionId: id,
                gameType: exactType,
                startedAtEpochMilliseconds: 100_000,
                updatedAtEpochMilliseconds: 101_000,
                participants: participants,
                scoreSummary: "1 : 0",
                payloadKind: .manualState,
                payload: try JSONEncoder().encode(state)
            )

            let archived = try XCTUnwrap(AbandonedResumeRecordBuilder.build(
                envelope: envelope,
                abandonedAt: Date(timeIntervalSince1970: 200)
            ))
            XCTAssertEqual(archived.status, .abandoned, exactType.rawValue)
            XCTAssertEqual(archived.resolvedScoreCoreGameType, exactType, exactType.rawValue)
        }
    }

    func testBundleAndBareSessionBuildersSupportPreciseRallyTennisAndTimerProgress() throws {
        var rallySeedState = RallyMatchEngine.initial(
            leftName: "A",
            rightName: "B",
            rules: .squash()
        )
        let rallySeed = ScoreSession<RallyMatchState, RallyMatchEvent>(
            gameType: .squash,
            ruleFamily: .s1,
            reducerType: "rally/v1",
            state: rallySeedState,
            participants: participants
        )
        rallySeedState.leftPoints = 1
        let rallyCurrent = ScoreSession<RallyMatchState, RallyMatchEvent>(
            sessionId: rallySeed.sessionId,
            gameType: .squash,
            ruleFamily: .s1,
            reducerType: "rally/v1",
            version: 1,
            state: rallySeedState,
            events: [.pointScored(side: .left, leftPoints: 1, rightPoints: 0)],
            participants: participants
        )
        let rallyBundle = ScoreSessionResumeBundle<RallyMatchState, RallyMatchEvent, RallyMatchIntent>(
            replaySeed: rallySeed,
            currentSession: rallyCurrent,
            undoFrames: [],
            timeline: []
        )
        let rallyEnvelope = envelope(
            sessionID: rallySeed.sessionId,
            gameType: .squash,
            payloadKind: .scoreSessionBundle,
            payload: try JSONEncoder().encode(rallyBundle)
        )
        let rallyRecord = try XCTUnwrap(AbandonedResumeRecordBuilder.build(
            envelope: rallyEnvelope,
            abandonedAt: Date(timeIntervalSince1970: 200)
        ))
        XCTAssertEqual(rallyRecord.resolvedScoreCoreGameType, .squash)

        var tennisState = TennisMatchState(leftName: "A", rightName: "B")
        tennisState.leftPoints = 1
        let tennisSession = ScoreSession<TennisMatchState, TennisMatchEvent>(
            gameType: .padel,
            ruleFamily: .s1,
            reducerType: "tennis/v1",
            version: 1,
            state: tennisState,
            events: [.pointScored(side: .left, left: 1, right: 0)],
            participants: participants
        )
        let tennisRecord = try XCTUnwrap(AbandonedResumeRecordBuilder.build(
            envelope: envelope(
                sessionID: tennisSession.sessionId,
                gameType: .padel,
                payloadKind: .scoreSession,
                payload: try JSONEncoder().encode(tennisSession)
            ),
            abandonedAt: Date(timeIntervalSince1970: 200)
        ))
        XCTAssertEqual(tennisRecord.resolvedScoreCoreGameType, .padel)

        let basketballBefore = BasketballMatchState(
            leftName: "A",
            rightName: "B",
            gameMode: .threeXThree
        )
        var basketballAfter = basketballBefore
        basketballAfter.gameTimeSeconds -= 1
        let basketballSession = ScoreSession<BasketballMatchState, BasketballMatchEvent>(
            gameType: .threeBasketball,
            ruleFamily: .s2,
            reducerType: "basketball/v1",
            version: 1,
            state: basketballAfter,
            events: [.stateChanged(
                at: 101_000,
                intent: .tickClock,
                before: basketballBefore,
                after: basketballAfter
            )],
            participants: participants
        )
        let timerRecord = try XCTUnwrap(AbandonedResumeRecordBuilder.build(
            envelope: envelope(
                sessionID: basketballSession.sessionId,
                gameType: .threeBasketball,
                payloadKind: .scoreSession,
                payload: try JSONEncoder().encode(basketballSession)
            ),
            abandonedAt: Date(timeIntervalSince1970: 200)
        ))
        XCTAssertEqual(timerRecord.status, .abandoned)
        XCTAssertEqual(timerRecord.team1FinalScore, 0)
        XCTAssertEqual(timerRecord.totalScoreChanges, 1)
        XCTAssertEqual(timerRecord.detailedActions?.last?.operationCode, "timer_progress")
    }

    func testBasketballArchiveRetainsClockProgressAfterClockResetWithoutTickEvents() throws {
        let state = BasketballMatchEngine.initial(leftName: "A", rightName: "B", gameMode: .threeXThree)
        let session = ScoreSession<BasketballMatchState, BasketballMatchEvent>(
            gameType: .threeBasketball,
            ruleFamily: .s2,
            reducerType: ScoreboardKernelRegistry.descriptor(for: .threeBasketball).reducerType,
            state: state,
            participants: participants
        )
        var context = ScoreSessionRecordContext()
        context.basketballClockTicks = 12
        let bundle = ScoreSessionResumeBundle<BasketballMatchState, BasketballMatchEvent, BasketballMatchIntent>(
            replaySeed: session,
            currentSession: session,
            undoFrames: [],
            timeline: [],
            auxiliaryPayload: context.encoded
        )
        let record = try XCTUnwrap(AbandonedResumeRecordBuilder.build(
            envelope: envelope(
                sessionID: session.sessionId,
                gameType: .threeBasketball,
                payloadKind: .scoreSessionBundle,
                payload: try JSONEncoder().encode(bundle)
            ),
            abandonedAt: Date(timeIntervalSince1970: 200)
        ))
        XCTAssertEqual(record.totalScoreChanges, 12)
        XCTAssertEqual(record.detailedActions?.last?.operationCode, "timer_progress")
    }

    func testAbandonedBundlePreservesAuxiliaryActionAndDetailedTimelines() throws {
        let initial = LineScoreState(leftName: "A", rightName: "B")
        var scored = initial
        scored.leftScore = 2
        let seed = ScoreSession<LineScoreState, LineScoreEvent>(
            gameType: .simpleScore,
            ruleFamily: .s1,
            reducerType: ScoreboardKernelRegistry.descriptor(for: .simpleScore).reducerType,
            state: initial,
            participants: participants
        )
        let current = ScoreSession<LineScoreState, LineScoreEvent>(
            sessionId: seed.sessionId,
            gameType: .simpleScore,
            ruleFamily: .s1,
            reducerType: ScoreboardKernelRegistry.descriptor(for: .simpleScore).reducerType,
            state: scored,
            events: [.scoreChanged(side: .left, delta: 2, left: 2, right: 0)],
            participants: participants
        )
        let detailed = DetailedScoreAction(
            type: .scoreChanged,
            epochMilliseconds: 100_500,
            team: .team1,
            scores: [2, 0],
            scoreChange: 2,
            operationCode: "preserved_aux_score"
        )
        let context = ScoreSessionRecordContext(
            actionLog: ["100500|snapshot|score_adjust|2,0"],
            detailedActions: [detailed],
            actionCount: 1
        )
        let bundle = ScoreSessionResumeBundle<LineScoreState, LineScoreEvent, LineScoreIntent>(
            replaySeed: seed,
            currentSession: current,
            undoFrames: [],
            timeline: [],
            auxiliaryPayload: context.encoded
        )
        let archived = try XCTUnwrap(AbandonedResumeRecordBuilder.build(
            envelope: envelope(
                sessionID: seed.sessionId,
                gameType: .simpleScore,
                payloadKind: .scoreSessionBundle,
                payload: try JSONEncoder().encode(bundle)
            ),
            abandonedAt: Date(timeIntervalSince1970: 200)
        ))

        XCTAssertEqual(archived.actions, context.actionLog)
        XCTAssertEqual(archived.totalScoreChanges, 1)
        XCTAssertEqual(archived.detailedActions?.first, detailed)
        XCTAssertEqual(archived.detailedActions?.last?.operationCode, "abandoned_snapshot")
    }

    func testFileStoreReturnsAbandonedRecordsAsHistoryButStillRejectsDrafts() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ResumeSessionLifecycleTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScoreboardRecordFileStore(rootURL: root)
        var abandoned = record(score: 1)
        abandoned.status = .abandoned
        try store.save(abandoned)

        XCTAssertEqual(store.loadRecords().map(\.status), [.abandoned])

        var draft = record(score: 1)
        draft.status = .draft
        XCTAssertThrowsError(try store.save(draft))
    }

    func testHomeResumeScannerDoesNotPruneOlderEntriesBehindUnreadableNewerEntry() async {
        let damagedNewer = resumeSummary(updatedAt: 300)
        let validFallback = resumeSummary(updatedAt: 200)
        let oldest = resumeSummary(updatedAt: 100)
        var abandoned: [UUID] = []

        let scanner = HomeResumeSessionScanner<String>(
            reconcileCommittedRecord: { _ in false },
            archiveIfExpired: { _ in nil },
            abandon: { sessionID in
                abandoned.append(sessionID)
                return .discardedWithoutProgress
            },
            loadCandidate: { entry in
                entry.sessionId == damagedNewer.sessionId ? nil : entry.sessionId.uuidString
            },
            onFailure: { _, _ in }
        )

        let outcome = await scanner.scan([damagedNewer, validFallback, oldest])

        XCTAssertEqual(outcome.candidate, validFallback.sessionId.uuidString)
        XCTAssertTrue(outcome.shouldReload)
        XCTAssertTrue(outcome.hasUnreadableEntry)
        XCTAssertTrue(
            abandoned.isEmpty,
            "A fallback may be shown, but older data must remain until the newer entry is resolved"
        )
    }

    func testHomeResumeScannerContinuesAfterSingleEntryLifecycleFailure() async {
        let missingEnvelope = resumeSummary(updatedAt: 300)
        let validFallback = resumeSummary(updatedAt: 200)
        var failures: [UUID] = []

        let scanner = HomeResumeSessionScanner<String>(
            reconcileCommittedRecord: { _ in false },
            archiveIfExpired: { sessionID in
                if sessionID == missingEnvelope.sessionId {
                    throw ResumeSessionLifecycleError.missingEnvelope(sessionID)
                }
                return nil
            },
            abandon: { _ in .discardedWithoutProgress },
            loadCandidate: { $0.sessionId.uuidString },
            onFailure: { _, entry in failures.append(entry.sessionId) },
            preservesOlderEntry: { _ in true }
        )

        let outcome = await scanner.scan([missingEnvelope, validFallback])

        XCTAssertEqual(outcome.candidate, validFallback.sessionId.uuidString)
        XCTAssertEqual(failures, [missingEnvelope.sessionId])
        XCTAssertTrue(outcome.shouldReload)
    }

    func testHomeResumeScannerValidatesCandidateBeforeContinuingPastOlderFailure() async {
        let newest = resumeSummary(updatedAt: 300)
        let brokenOlder = resumeSummary(updatedAt: 200)
        let oldest = resumeSummary(updatedAt: 100)
        var events: [String] = []

        let scanner = HomeResumeSessionScanner<String>(
            reconcileCommittedRecord: { _ in false },
            archiveIfExpired: { sessionID in
                if sessionID == brokenOlder.sessionId {
                    events.append("archive-broken")
                    throw ResumeSessionLifecycleError.missingEnvelope(sessionID)
                }
                events.append("archive-oldest")
                return nil
            },
            abandon: { _ in .discardedWithoutProgress },
            loadCandidate: { entry in
                events.append("validate-newest")
                return entry.sessionId.uuidString
            },
            onFailure: { _, _ in },
            preservesOlderEntry: { $0.sessionId != newest.sessionId }
        )

        let outcome = await scanner.scan([newest, brokenOlder, oldest])

        XCTAssertEqual(outcome.candidate, newest.sessionId.uuidString)
        XCTAssertEqual(events, ["validate-newest", "archive-broken", "archive-oldest"])
        XCTAssertTrue(outcome.shouldReload)
    }

    func testHomeScannerKeepsOlderPersonalDraftAndNewestRealProgress() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let resumeRoot = root.appendingPathComponent("resume")
        let history = ScoreboardRecordFileStore(rootURL: root.appendingPathComponent("history"))
        let previous = try manualEnvelope(score: 7, totalScoreChanges: 1, startedAtMilliseconds: 100_000)
        let newest = try manualEnvelope(score: 2, totalScoreChanges: 1, startedAtMilliseconds: 200_000)
        for envelope in [previous, newest] {
            try ResumeSessionRepository.saveManualPayload(
                sessionId: envelope.sessionId, gameType: envelope.gameType,
                startedAtEpochMilliseconds: envelope.startedAtEpochMilliseconds,
                participants: envelope.participants, scoreSummary: envelope.scoreSummary,
                payload: envelope.payload, rootURL: resumeRoot,
                updatedAtEpochMilliseconds: envelope.updatedAtEpochMilliseconds
            )
        }
        let coordinator = AbandonedResumeSessionCoordinator(
            rootURL: resumeRoot,
            recordLookup: { id in history.loadRecords().first { $0.id == id } },
            recordWriter: { try history.save($0) }
        )
        let now = Date(timeIntervalSince1970: 250)
        var failures: [UUID] = []
        let scanner = HomeResumeSessionScanner<UUID>(
            reconcileCommittedRecord: { _ in false },
            archiveIfExpired: { try await coordinator.archiveIfExpired(sessionID: $0, now: now) },
            abandon: { try await coordinator.abandon(sessionID: $0, now: now) },
            loadCandidate: { entry in
                try? ResumeSessionRepository.loadEnvelope(sessionId: entry.sessionId, rootURL: resumeRoot)?.sessionId
            },
            onFailure: { _, entry in failures.append(entry.sessionId) }
        )
        let repository = ResumeSessionRepository(rootURL: resumeRoot)
        let outcome = await scanner.scan(try await repository.liveEntries())

        XCTAssertEqual(outcome.candidate, newest.sessionId)
        XCTAssertFalse(outcome.recordsNeedRefresh)
        XCTAssertTrue(failures.isEmpty)
        let remaining = try await repository.liveEntries()
        XCTAssertEqual(remaining.map(\.sessionId), [newest.sessionId, previous.sessionId])
        XCTAssertTrue(history.loadRecords().isEmpty)
        let saved = try XCTUnwrap(ResumeSessionRepository.loadEnvelope(sessionId: newest.sessionId, rootURL: resumeRoot))
        XCTAssertEqual(saved.payload, newest.payload)
    }

    func testHomeScannerPreservesUnexpiredGroupSessionWhileArchivingOlderPersonalAndExpiredGroupSessions() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let resumeRoot = root.appendingPathComponent("resume")
        let history = ScoreboardRecordFileStore(rootURL: root.appendingPathComponent("history"))

        let newestPersonal = try manualEnvelope(score: 3, totalScoreChanges: 1, startedAtMilliseconds: 199_000_000)
        let activeGroup = try manualEnvelope(score: 4, totalScoreChanges: 1, startedAtMilliseconds: 190_000_000)
        let olderPersonal = try manualEnvelope(score: 5, totalScoreChanges: 1, startedAtMilliseconds: 185_000_000)
        let expiredGroup = try manualEnvelope(score: 9, totalScoreChanges: 1, startedAtMilliseconds: 1_000_000)

        for envelope in [newestPersonal, activeGroup, olderPersonal, expiredGroup] {
            try ResumeSessionRepository.saveManualPayload(
                sessionId: envelope.sessionId, gameType: envelope.gameType,
                startedAtEpochMilliseconds: envelope.startedAtEpochMilliseconds,
                participants: envelope.participants, scoreSummary: envelope.scoreSummary,
                payload: envelope.payload, rootURL: resumeRoot,
                updatedAtEpochMilliseconds: envelope.updatedAtEpochMilliseconds
            )
        }

        let coordinator = AbandonedResumeSessionCoordinator(
            rootURL: resumeRoot,
            recordLookup: { id in history.loadRecords().first { $0.id == id } },
            recordWriter: { try history.save($0) }
        )
        let now = Date(timeIntervalSince1970: 200_000)
        let groupIDs: Set<UUID> = [activeGroup.sessionId, expiredGroup.sessionId]
        var failures: [UUID] = []
        let scanner = HomeResumeSessionScanner<UUID>(
            reconcileCommittedRecord: { _ in false },
            archiveIfExpired: { try await coordinator.archiveIfExpired(sessionID: $0, now: now) },
            abandon: { try await coordinator.abandon(sessionID: $0, now: now) },
            loadCandidate: { entry in
                try? ResumeSessionRepository.loadEnvelope(sessionId: entry.sessionId, rootURL: resumeRoot)?.sessionId
            },
            onFailure: { _, entry in failures.append(entry.sessionId) },
            preservesOlderEntry: { groupIDs.contains($0.sessionId) }
        )

        let repository = ResumeSessionRepository(rootURL: resumeRoot)
        let outcome = await scanner.scan(try await repository.liveEntries())

        XCTAssertEqual(outcome.candidate, newestPersonal.sessionId)
        XCTAssertTrue(outcome.recordsNeedRefresh)
        XCTAssertTrue(failures.isEmpty)

        let remainingIDs = try await repository.liveEntries().map(\.sessionId)
        XCTAssertEqual(remainingIDs, [newestPersonal.sessionId, activeGroup.sessionId, olderPersonal.sessionId])

        let archivedIDs = Set(history.loadRecords().map(\.id))
        XCTAssertEqual(archivedIDs, [expiredGroup.sessionId.uuidString])
        XCTAssertTrue(history.loadRecords().allSatisfy { $0.status == .abandoned })
    }

    func testHomeScannerKeepsBothAlternatingPersonalDraftsAndFollowsLatestProgress() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let resumeRoot = root.appendingPathComponent("resume")
        let history = ScoreboardRecordFileStore(rootURL: root.appendingPathComponent("history"))
        let first = try manualEnvelope(score: 3, totalScoreChanges: 1, startedAtMilliseconds: 100_000)
        let second = try manualEnvelope(score: 5, totalScoreChanges: 1, startedAtMilliseconds: 150_000)
        func save(_ envelope: ResumeSessionEnvelope, updatedAt: Int64) throws {
            try ResumeSessionRepository.saveManualPayload(
                sessionId: envelope.sessionId, gameType: envelope.gameType,
                startedAtEpochMilliseconds: envelope.startedAtEpochMilliseconds,
                participants: envelope.participants, scoreSummary: envelope.scoreSummary,
                payload: envelope.payload, rootURL: resumeRoot,
                updatedAtEpochMilliseconds: updatedAt
            )
        }
        try save(first, updatedAt: 110_000)
        try save(second, updatedAt: 160_000)
        let coordinator = AbandonedResumeSessionCoordinator(
            rootURL: resumeRoot,
            recordLookup: { id in history.loadRecords().first { $0.id == id } },
            recordWriter: { try history.save($0) }
        )
        let scanner = HomeResumeSessionScanner<UUID>(
            reconcileCommittedRecord: { _ in false },
            archiveIfExpired: { try await coordinator.archiveIfExpired(sessionID: $0, now: Date(timeIntervalSince1970: 500_000)) },
            abandon: { try await coordinator.abandon(sessionID: $0, now: Date(timeIntervalSince1970: 500_000)) },
            loadCandidate: { entry in
                try? ResumeSessionRepository.loadEnvelope(sessionId: entry.sessionId, rootURL: resumeRoot)?.sessionId
            },
            onFailure: { _, _ in }
        )
        let repository = ResumeSessionRepository(rootURL: resumeRoot)

        let firstOutcome = await scanner.scan(try await repository.liveEntries())
        XCTAssertEqual(firstOutcome.candidate, second.sessionId)
        let afterFirstScan = try await repository.liveEntries()
        XCTAssertEqual(afterFirstScan.count, 2)

        // Resume A and save progress: A becomes the newest candidate while B stays live.
        try save(first, updatedAt: 300_000)
        let secondOutcome = await scanner.scan(try await repository.liveEntries())
        XCTAssertEqual(secondOutcome.candidate, first.sessionId)
        let afterSecondScan = try await repository.liveEntries()
        XCTAssertEqual(Set(afterSecondScan.map(\.sessionId)), [first.sessionId, second.sessionId])
        XCTAssertTrue(history.loadRecords().isEmpty)

        let drafts = ResumeDraftRecordLoader.summaries(rootURL: resumeRoot)
        XCTAssertEqual(drafts.map(\.id), [first.sessionId.uuidString, second.sessionId.uuidString])
        XCTAssertTrue(drafts.allSatisfy { $0.isDraft && $0.isResumableDraft && !$0.isReadOnlyDraft })
    }

    func testHomeScannerKeepsPersonalDraftBeyondFortyEightHours() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let resumeRoot = root.appendingPathComponent("resume")
        let history = ScoreboardRecordFileStore(rootURL: root.appendingPathComponent("history"))
        let now = Date(timeIntervalSince1970: 500_000)
        let startedAt = Int64((now.timeIntervalSince1970 - 49 * 60 * 60) * 1_000)
        let old = try manualEnvelope(score: 11, totalScoreChanges: 1, startedAtMilliseconds: startedAt)
        try ResumeSessionRepository.saveManualPayload(
            sessionId: old.sessionId, gameType: old.gameType,
            startedAtEpochMilliseconds: old.startedAtEpochMilliseconds,
            participants: old.participants, scoreSummary: old.scoreSummary,
            payload: old.payload, rootURL: resumeRoot,
            updatedAtEpochMilliseconds: startedAt + 1_000
        )
        let coordinator = AbandonedResumeSessionCoordinator(
            rootURL: resumeRoot,
            recordLookup: { id in history.loadRecords().first { $0.id == id } },
            recordWriter: { try history.save($0) }
        )
        let scanner = HomeResumeSessionScanner<UUID>(
            reconcileCommittedRecord: { _ in false },
            archiveIfExpired: { try await coordinator.archiveIfExpired(sessionID: $0, now: now) },
            abandon: { try await coordinator.abandon(sessionID: $0, now: now) },
            loadCandidate: { entry in
                try? ResumeSessionRepository.loadEnvelope(sessionId: entry.sessionId, rootURL: resumeRoot)?.sessionId
            },
            onFailure: { _, _ in }
        )
        let repository = ResumeSessionRepository(rootURL: resumeRoot)

        let outcome = await scanner.scan(try await repository.liveEntries())

        XCTAssertEqual(outcome.candidate, old.sessionId)
        XCTAssertTrue(history.loadRecords().isEmpty)
        let remaining = try await repository.liveEntries()
        XCTAssertEqual(remaining.map(\.sessionId), [old.sessionId])
        let summaries = ResumeDraftRecordLoader.summaries(rootURL: resumeRoot)
        XCTAssertEqual(summaries.count, 1)
        XCTAssertEqual(summaries.first?.isDraft, true)
    }

    func testDraftNoteOverlayRoundTripAndUnknownDraftIsReadOnly() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let resumeRoot = root.appendingPathComponent("resume")
        let noteURL = root.appendingPathComponent("draft-notes.json")
        let envelope = try manualEnvelope(score: 4, totalScoreChanges: 1)
        try ResumeSessionRepository.saveManualPayload(
            sessionId: envelope.sessionId, gameType: envelope.gameType,
            startedAtEpochMilliseconds: envelope.startedAtEpochMilliseconds,
            participants: envelope.participants, scoreSummary: envelope.scoreSummary,
            payload: envelope.payload, rootURL: resumeRoot,
            updatedAtEpochMilliseconds: envelope.updatedAtEpochMilliseconds
        )
        let recordID = try XCTUnwrap(ResumeDraftRecordLoader.loadAll(
            rootURL: resumeRoot, noteFileURL: noteURL
        ).first?.record.id)
        try DraftRecordNoteStore.setNote("  key point  ", for: recordID, fileURL: noteURL)
        XCTAssertEqual(
            DraftRecordNoteStore.note(for: recordID, fileURL: noteURL),
            "key point"
        )
        let draft = try XCTUnwrap(ResumeDraftRecordLoader.load(
            recordID: recordID, rootURL: resumeRoot, noteFileURL: noteURL
        ))
        XCTAssertEqual(draft.record.note, "key point")
        XCTAssertFalse(draft.readOnly)

        // Corrupt snapshot payload: the row stays visible, marked read-only.
        let brokenEnvelope = ResumeSessionEnvelope(
            sessionId: UUID(),
            gameType: .simpleScore,
            startedAtEpochMilliseconds: 100_000,
            updatedAtEpochMilliseconds: 101_000,
            participants: participants,
            scoreSummary: "6 : 1",
            payloadKind: .manualState,
            payload: Data("not-json".utf8)
        )
        try ResumeSessionRepository.saveManualPayload(
            sessionId: brokenEnvelope.sessionId, gameType: brokenEnvelope.gameType,
            startedAtEpochMilliseconds: brokenEnvelope.startedAtEpochMilliseconds,
            participants: brokenEnvelope.participants,
            scoreSummary: brokenEnvelope.scoreSummary,
            payload: brokenEnvelope.payload, rootURL: resumeRoot,
            updatedAtEpochMilliseconds: brokenEnvelope.updatedAtEpochMilliseconds
        )
        let summaries = ResumeDraftRecordLoader.summaries(rootURL: resumeRoot, noteFileURL: noteURL)
        XCTAssertEqual(summaries.count, 2)
        let readOnly = try XCTUnwrap(summaries.first { $0.id == brokenEnvelope.sessionId.uuidString })
        XCTAssertTrue(readOnly.isDraft)
        XCTAssertTrue(readOnly.isReadOnlyDraft)
        XCTAssertEqual(readOnly.displayScore(), "6 : 1")

        let finished = ScoreboardRecordSummary(
            id: recordID,
            gameType: .simpleScore,
            timestamp: 100,
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: 4,
            team2FinalScore: 0
        )
        let merged = ScoreboardDraftList.merge(finished: [finished], drafts: summaries)
        XCTAssertEqual(merged.count, 2, "a finished record wins over a same-ID draft")
        XCTAssertTrue(merged.contains { $0.id == brokenEnvelope.sessionId.uuidString })
    }

    func testDraftNoteCanBeUpdatedThroughRecordManagerWithoutHistoryRecord() async throws {
        let sessionID = UUID()
        let record = ScoreboardRecord(
            id: sessionID.uuidString,
            gameType: .simpleScore,
            startTime: Date(timeIntervalSince1970: 100),
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: 3,
            team2FinalScore: 0,
            totalScoreChanges: 1,
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: AnyCodable(
                    ScoreCore.GameType.simpleScore.rawValue
                )
            ],
            status: .draft
        )
        let state = ManualScoreboardResumeState(record: record, scoreCoreGameType: .simpleScore)
        try ResumeSessionRepository.saveManualPayload(
            sessionId: sessionID,
            gameType: .simpleScore,
            startedAtEpochMilliseconds: 100_000,
            participants: participants,
            scoreSummary: "3 : 0",
            payload: try JSONEncoder().encode(state)
        )
        addTeardownBlock {
            try? await ResumeSessionRepository().remove(sessionId: sessionID)
            try? DraftRecordNoteStore.setNote(nil, for: sessionID.uuidString)
        }

        try ScoreboardRecordManager.shared.updateRecordNote(
            id: sessionID.uuidString,
            note: "clutch finish"
        )
        var draft = try XCTUnwrap(ResumeDraftRecordLoader.load(recordID: sessionID.uuidString))
        XCTAssertEqual(draft.record.note, "clutch finish")
        XCTAssertEqual(
            ResumeDraftRecordLoader.summaries().first { $0.id == sessionID.uuidString }?.status,
            .draft
        )

        try ScoreboardRecordManager.shared.updateRecordNote(
            id: sessionID.uuidString,
            note: nil
        )
        draft = try XCTUnwrap(ResumeDraftRecordLoader.load(recordID: sessionID.uuidString))
        XCTAssertNil(draft.record.note)
    }

    func testLegacyRecordSummaryJSONWithoutStatusDecodesAsFinished() throws {
        let legacy = """
        {"id":"legacy","gameType":"simpleScore","timestamp":100,"team1Name":"A","team2Name":"B","team1FinalScore":3,"team2FinalScore":2}
        """
        let summary = try JSONDecoder().decode(
            ScoreboardRecordSummary.self,
            from: Data(legacy.utf8)
        )
        XCTAssertEqual(summary.status, .finished)
        XCTAssertFalse(summary.isDraft)
        XCTAssertNil(summary.readOnlyDraft)

        var draft = summary
        draft.status = .draft
        draft.readOnlyDraft = true
        let roundTrip = try JSONDecoder().decode(
            ScoreboardRecordSummary.self,
            from: JSONEncoder().encode(draft)
        )
        XCTAssertEqual(roundTrip.status, .draft)
        XCTAssertTrue(roundTrip.isReadOnlyDraft)
    }

    func testHomeTenDayWindowUsesOnlyLastRealProgressAndHidesAtBoundary() {
        let day: TimeInterval = 86_400
        let start = Date(timeIntervalSince1970: 1_000_000)
        let playedAt = start.timeIntervalSince1970 + 5 * day
        var record = ScoreboardRecord(
            id: "a",
            gameType: .simpleScore,
            startTime: start,
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: 1,
            team2FinalScore: 0,
            totalScoreChanges: 1,
            status: .draft
        )
        record.detailedActions = [
            DetailedScoreAction(
                type: .matchStarted,
                epochMilliseconds: Int64(start.timeIntervalSince1970 * 1_000),
                scores: [0, 0]
            ),
            DetailedScoreAction(
                type: .scoreChanged,
                epochMilliseconds: Int64(playedAt * 1_000),
                scores: [1, 0]
            ),
            // Archive checkpoint written later must not renew the clock.
            DetailedScoreAction(
                type: .scoreChanged,
                epochMilliseconds: Int64((playedAt + 3 * day) * 1_000),
                scores: [1, 0],
                operationCode: "abandoned_snapshot"
            )
        ]

        XCTAssertEqual(DraftProgressClock.lastPlayedAt(for: record), playedAt, accuracy: 0.001)
        let shownBefore = HomeUnfinishedRules.isShownOnHome(
            recordID: record.id,
            progressAt: playedAt,
            hidden: nil,
            now: playedAt + 10 * day - 0.001
        )
        let shownAtBoundary = HomeUnfinishedRules.isShownOnHome(
            recordID: record.id,
            progressAt: playedAt,
            hidden: nil,
            now: playedAt + 10 * day
        )
        XCTAssertTrue(shownBefore)
        XCTAssertFalse(shownAtBoundary)
        XCTAssertEqual(HomeUnfinishedRules.homeWindow, 10 * day)
    }

    func testHomeHiddenStateHidesUntilNewProgressOrAnotherRecord() {
        let playedAt = 1_700_000_000.0
        let hidden = HiddenUnfinishedState(id: "a", progressAt: playedAt)
        XCTAssertFalse(HomeUnfinishedRules.isShownOnHome(
            recordID: "a", progressAt: playedAt, hidden: hidden, now: playedAt + 60
        ))
        XCTAssertFalse(HomeUnfinishedRules.isShownOnHome(
            recordID: "a", progressAt: playedAt - 1, hidden: hidden, now: playedAt + 60
        ))
        XCTAssertTrue(HomeUnfinishedRules.isShownOnHome(
            recordID: "a", progressAt: playedAt + 1, hidden: hidden, now: playedAt + 60
        ))
        XCTAssertTrue(HomeUnfinishedRules.isShownOnHome(
            recordID: "b", progressAt: playedAt, hidden: hidden, now: playedAt + 60
        ))
        let decoded = HomeUnfinishedRules.decodeHidden(
            HomeUnfinishedRules.encodeHidden(hidden) ?? ""
        )
        XCTAssertEqual(decoded, hidden)
    }

    func testHomeCloseConfirmationRequiresSameRecordProgressActionWithinThreeSeconds() {
        let now = 1_700_000_000.0
        let pending = PendingUnfinishedClose(
            id: "a",
            progressAt: now,
            action: .hide,
            expiresAt: now + HomeUnfinishedRules.closeTimeout
        )
        XCTAssertEqual(HomeUnfinishedRules.closeTimeout, 3)
        XCTAssertFalse(HomeUnfinishedRules.canConfirm(
            nil, recordID: "a", progressAt: now, action: .hide, now: now
        ))
        XCTAssertTrue(HomeUnfinishedRules.canConfirm(
            pending, recordID: "a", progressAt: now, action: .hide, now: now + 2.999
        ))
        XCTAssertFalse(HomeUnfinishedRules.canConfirm(
            pending, recordID: "a", progressAt: now, action: .hide, now: now + 3
        ))
        XCTAssertFalse(HomeUnfinishedRules.canConfirm(
            pending, recordID: "b", progressAt: now, action: .hide, now: now + 1
        ))
        XCTAssertFalse(HomeUnfinishedRules.canConfirm(
            pending, recordID: "a", progressAt: now + 1, action: .hide, now: now + 1
        ))
        XCTAssertFalse(HomeUnfinishedRules.canConfirm(
            pending, recordID: "a", progressAt: now, action: .discard, now: now + 1
        ))
        let discardPending = PendingUnfinishedClose(
            id: "a",
            progressAt: now,
            action: .discard,
            expiresAt: now + HomeUnfinishedRules.closeTimeout
        )
        XCTAssertTrue(HomeUnfinishedRules.canConfirm(
            discardPending, recordID: "a", progressAt: now, action: .discard, now: now + 1
        ))
        XCTAssertFalse(HomeUnfinishedRules.canConfirm(
            discardPending, recordID: "a", progressAt: now, action: .hide, now: now + 1
        ))
    }

    func testDraftVoiceSurvivesUndoToZeroAndMovesToFinishedRecord() async throws {
        let manager = ScoreboardRecordManager.shared
        let session = try manualEnvelope(score: 2, totalScoreChanges: 2)
        let id = session.sessionId.uuidString
        func write(_ payload: Data, score: String) throws {
            try ResumeSessionRepository.saveManualPayload(
                sessionId: session.sessionId, gameType: session.gameType,
                startedAtEpochMilliseconds: session.startedAtEpochMilliseconds,
                participants: session.participants, scoreSummary: score, payload: payload
            )
        }
        func attach(_ byte: UInt8) throws -> String {
            let temp = try ScoreboardRecordManager.createVoiceNoteTempFile(recordId: id)
            defer { ScoreboardRecordManager.deleteVoiceNoteFile(temp) }
            try Data([byte]).write(to: ScoreboardRecordManager.voiceNoteFileURL(temp))
            try manager.updateRecordVoiceNote(id: id, tempRelativePath: temp, durationMs: 2_500)
            return try XCTUnwrap(ResumeDraftRecordLoader.load(recordID: id)?.record.voiceNote?.relativePath)
        }
        try write(session.payload, score: "2 : 0")
        addTeardownBlock {
            try? await ResumeSessionRepository().remove(sessionId: session.sessionId)
            ScoreboardRecordManager.shared.discardDraftAnnotations(id: id)
            if ScoreboardRecordManager.shared.loadRecord(id: id) != nil {
                _ = await ScoreboardRecordManager.shared.deleteRecord(id)
            }
        }
        let first = try attach(1)
        let second = try attach(2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: ScoreboardRecordManager.voiceNoteFileURL(first).path))
        try manager.deleteRecordVoiceNote(id: id)
        XCTAssertNil(DraftRecordNoteStore.voiceNote(for: id))
        XCTAssertFalse(FileManager.default.fileExists(atPath: ScoreboardRecordManager.voiceNoteFileURL(second).path))

        let saved = try attach(3)
        let blank = try manualEnvelope(score: 0, totalScoreChanges: 0, id: session.sessionId)
        try write(blank.payload, score: "0 : 0")
        XCTAssertEqual(ResumeDraftRecordLoader.closeAction(sessionID: session.sessionId), .hide)
        var result = try XCTUnwrap(ResumeDraftRecordLoader.load(recordID: id)?.record)
        XCTAssertEqual(result.voiceNote?.relativePath, saved)
        XCTAssertNil(manager.loadRecord(id: id))
        result.status = .finished
        result.voiceNote = nil
        try manager.saveScoreboardRecord(result, cleanupResumeAfterWrite: false)
        XCTAssertNil(DraftRecordNoteStore.voiceNote(for: id))
        XCTAssertEqual(manager.loadRecord(id: id)?.voiceNote?.relativePath, saved)
        XCTAssertEqual(try Data(contentsOf: ScoreboardRecordManager.voiceNoteFileURL(saved)), Data([3]))
        XCTAssertTrue(manager.deleteRecord(id, reopeningDraft: true))
        XCTAssertEqual(ResumeDraftRecordLoader.load(recordID: id)?.record.voiceNote?.relativePath, saved)
        manager.discardDraftAnnotations(id: id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: ScoreboardRecordManager.voiceNoteFileURL(saved).path))
    }

    func testHomeCloseActionHidesProgressAndNotesButDiscardsBlankOnly() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let resumeRoot = root.appendingPathComponent("resume")
        let noteURL = root.appendingPathComponent("draft-notes.json")
        let blank = try manualEnvelope(score: 0, totalScoreChanges: 0)
        let scored = try manualEnvelope(score: 2, totalScoreChanges: 1)
        for envelope in [blank, scored] {
            try ResumeSessionRepository.saveManualPayload(
                sessionId: envelope.sessionId, gameType: envelope.gameType,
                startedAtEpochMilliseconds: envelope.startedAtEpochMilliseconds,
                participants: envelope.participants, scoreSummary: envelope.scoreSummary,
                payload: envelope.payload, rootURL: resumeRoot,
                updatedAtEpochMilliseconds: envelope.updatedAtEpochMilliseconds
            )
        }
        XCTAssertEqual(
            ResumeDraftRecordLoader.closeAction(
                sessionID: blank.sessionId, rootURL: resumeRoot, noteFileURL: noteURL
            ),
            .discard
        )
        XCTAssertEqual(
            ResumeDraftRecordLoader.closeAction(
                sessionID: scored.sessionId, rootURL: resumeRoot, noteFileURL: noteURL
            ),
            .hide
        )

        // A note turns an otherwise blank session into user content to keep.
        try DraftRecordNoteStore.setNote(
            "keep me",
            for: blank.sessionId.uuidString,
            fileURL: noteURL
        )
        XCTAssertEqual(
            ResumeDraftRecordLoader.closeAction(
                sessionID: blank.sessionId, rootURL: resumeRoot, noteFileURL: noteURL
            ),
            .hide
        )

        // Damaged/unknown payloads are hidden, never destructively discarded.
        let brokenSession = UUID()
        try ResumeSessionRepository.saveManualPayload(
            sessionId: brokenSession, gameType: .simpleScore,
            startedAtEpochMilliseconds: 100_000,
            participants: participants, scoreSummary: "",
            payload: Data("broken".utf8), rootURL: resumeRoot,
            updatedAtEpochMilliseconds: 101_000
        )
        XCTAssertEqual(
            ResumeDraftRecordLoader.closeAction(
                sessionID: brokenSession, rootURL: resumeRoot, noteFileURL: noteURL
            ),
            .hide
        )
    }

    func testDraftProgressDoesNotRenewOnViewOrNoteButReappearsWithNewScore() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let resumeRoot = root.appendingPathComponent("resume")
        let noteURL = root.appendingPathComponent("draft-notes.json")
        let day: Int64 = 86_400_000
        let startMs: Int64 = 1_700_000_000_000
        let firstProgressMs = startMs + 15 * 60 * 1_000
        let sessionID = UUID()

        let source = ScoreboardRecord(
            id: sessionID.uuidString,
            gameType: .simpleScore,
            startTime: Date(timeIntervalSince1970: Double(startMs) / 1_000),
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: 1,
            team2FinalScore: 0,
            detailedActions: [
                DetailedScoreAction(
                    type: .matchStarted,
                    epochMilliseconds: startMs,
                    scores: [0, 0]
                ),
                DetailedScoreAction(
                    type: .scoreChanged,
                    epochMilliseconds: firstProgressMs,
                    scores: [1, 0]
                )
            ],
            totalScoreChanges: 1,
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: AnyCodable(
                    ScoreCore.GameType.simpleScore.rawValue
                )
            ],
            status: .draft
        )
        var state = ManualScoreboardResumeState(record: source, scoreCoreGameType: .simpleScore)
        func save(updatedAtMs: Int64) throws {
            try ResumeSessionRepository.saveManualPayload(
                sessionId: sessionID, gameType: .simpleScore,
                startedAtEpochMilliseconds: startMs,
                participants: participants, scoreSummary: "\(state.team1FinalScore) : 0",
                payload: try JSONEncoder().encode(state), rootURL: resumeRoot,
                updatedAtEpochMilliseconds: updatedAtMs
            )
        }
        try save(updatedAtMs: firstProgressMs)

        var summary = try XCTUnwrap(
            ResumeDraftRecordLoader.summaries(rootURL: resumeRoot, noteFileURL: noteURL).first
        )
        XCTAssertEqual(summary.lastProgressAt ?? 0, Double(firstProgressMs) / 1_000, accuracy: 0.001)
        let hidden = HiddenUnfinishedState(
            id: summary.id,
            progressAt: summary.lastProgressAt ?? 0
        )
        let laterViewMs = firstProgressMs + day
        try DraftRecordNoteStore.setNote("note only", for: summary.id, fileURL: noteURL)
        try save(updatedAtMs: laterViewMs)

        summary = try XCTUnwrap(
            ResumeDraftRecordLoader.summaries(rootURL: resumeRoot, noteFileURL: noteURL).first
        )
        XCTAssertEqual(summary.lastProgressAt ?? 0, Double(firstProgressMs) / 1_000, accuracy: 0.001)
        XCTAssertFalse(HomeUnfinishedRules.isShownOnHome(
            recordID: summary.id,
            progressAt: summary.lastProgressAt ?? 0,
            hidden: hidden,
            now: Double(laterViewMs) / 1_000 + 60
        ))

        // New real progress shows the match again even though it was hidden.
        let secondProgressMs = laterViewMs + day
        state.team1FinalScore = 2
        state.totalScoreChanges = 2
        state.detailedActions?.append(DetailedScoreAction(
            type: .scoreChanged,
            epochMilliseconds: secondProgressMs,
            scores: [2, 0]
        ))
        try save(updatedAtMs: secondProgressMs)
        summary = try XCTUnwrap(
            ResumeDraftRecordLoader.summaries(rootURL: resumeRoot, noteFileURL: noteURL).first
        )
        XCTAssertEqual(summary.lastProgressAt ?? 0, Double(secondProgressMs) / 1_000, accuracy: 0.001)
        XCTAssertTrue(HomeUnfinishedRules.isShownOnHome(
            recordID: summary.id,
            progressAt: summary.lastProgressAt ?? 0,
            hidden: hidden,
            now: Double(secondProgressMs) / 1_000 + 60
        ))
    }

    func testPlaySegmentsExcludeOvernightGapAndSumFifteenPlusFifteen() {
        let minute: Int64 = 60_000
        let start = Int64(1_766_000_000_000)
        var clock = PlaySegmentClock(startAtMs: start)
        clock.resume(atMilliseconds: start)
        clock.recordProgress(atMilliseconds: start + 15 * minute, from: 1, to: 2)
        XCTAssertEqual(clock.segments.count, 1)
        XCTAssertEqual(clock.totalActiveDuration, 15 * 60, accuracy: 0.001)

        // Viewing/editing later without progress adds no time.
        clock.resume(atMilliseconds: start + 12 * 60 * minute)
        clock.clearPendingResume()
        XCTAssertEqual(clock.totalActiveMs, 15 * minute)

        // Next morning: a new 15-minute segment, not the overnight gap.
        let nextMorning = start + 12 * 60 * minute + 30 * minute
        clock.resume(atMilliseconds: nextMorning)
        clock.recordProgress(atMilliseconds: nextMorning + 15 * minute, from: 2, to: 3)
        XCTAssertEqual(clock.segments.count, 2)
        XCTAssertEqual(clock.segments[0].activeMs, 15 * minute)
        XCTAssertEqual(clock.segments[1].activeMs, 15 * minute)
        XCTAssertEqual(clock.totalActiveMs, 30 * minute)
        XCTAssertEqual(clock.totalActiveDuration, 30 * 60, accuracy: 0.001)

        // Continuous play across midnight stays one segment.
        var midnight = PlaySegmentClock(startAtMs: start)
        midnight.resume(atMilliseconds: start)
        midnight.recordProgress(atMilliseconds: start + 10 * minute, from: 0, to: 1)
        midnight.recordProgress(atMilliseconds: start + 20 * minute, from: 0, to: 2)
        XCTAssertEqual(midnight.segments.count, 1)
        XCTAssertEqual(midnight.totalActiveMs, 20 * minute)
    }

    func testPlaySessionRecordPreparerAccumulatesSegmentsAcrossWeekLongGap() {
        PlaySessionTracker.shared.resetAll()
        defer { PlaySessionTracker.shared.resetAll() }
        let minute: Int64 = 60_000
        let day: Int64 = 86_400_000
        let start: Int64 = 1_766_000_000_000
        let again = start + 6 * day + 16 * 60 * minute
        func move(_ timestamp: Int64) -> DetailedScoreAction {
            DetailedScoreAction(
                type: .scoreChanged,
                epochMilliseconds: timestamp,
                scores: [2, 3],
                operationCode: "point"
            )
        }
        func game(_ id: String, _ endMs: Int64, actions: [DetailedScoreAction]) -> ScoreboardRecord {
            ScoreboardRecord(
                id: id,
                gameType: .simpleScore,
                startTime: Date(timeIntervalSince1970: Double(start) / 1_000),
                endTime: Date(timeIntervalSince1970: Double(endMs) / 1_000),
                duration: TimeInterval(endMs - start) / 1_000,
                team1Name: "A",
                team2Name: "B",
                team1FinalScore: 0,
                team2FinalScore: 0,
                detailedActions: actions,
                totalScoreChanges: actions.count,
                status: .draft
            )
        }
        let started = DetailedScoreAction(
            type: .matchStarted,
            epochMilliseconds: start,
            scores: [0, 0]
        )
        let firstEnd = start + 106 * minute
        let first = PlaySessionRecordPreparer.prepare(
            game("a", firstEnd, actions: [started, move(firstEnd)]),
            previous: nil,
            now: Date(timeIntervalSince1970: Double(firstEnd) / 1_000)
        )
        XCTAssertEqual(first.duration ?? 0, 106 * 60, accuracy: 0.001)
        XCTAssertEqual(PlaySessionTimeline.validSegments(in: first).map { [$0.from, $0.to] }, [[1, 2]])

        PlaySessionTracker.shared.bindResumedBoard(recordID: "a", atMs: again)
        let reopened = PlaySessionRecordPreparer.prepare(
            game("a", again, actions: [started, move(firstEnd)]),
            previous: first,
            now: Date(timeIntervalSince1970: Double(again) / 1_000)
        )
        XCTAssertEqual(reopened.duration ?? 0, 106 * 60, accuracy: 0.001)
        XCTAssertEqual(
            DraftProgressClock.lastPlayedAt(for: reopened),
            Double(firstEnd) / 1_000,
            accuracy: 0.001
        )

        let secondEnd = again + 30 * minute
        let second = PlaySessionRecordPreparer.prepare(
            game("a", secondEnd, actions: [started, move(firstEnd), move(secondEnd)]),
            previous: reopened,
            now: Date(timeIntervalSince1970: Double(secondEnd) / 1_000)
        )
        XCTAssertEqual(second.duration ?? 0, 8_160, accuracy: 0.001)
        let segments = PlaySessionTimeline.validSegments(in: second)
        XCTAssertEqual(segments.count, 2)
        XCTAssertEqual(segments.map { [$0.from, $0.to] }, [[1, 2], [2, 3]])
        XCTAssertEqual(segments[1].startedAt, again)
        XCTAssertEqual(segments[1].activeMs, 30 * minute)
        XCTAssertEqual(
            PlaySessionRecordPreparer.prepare(
                game("a", secondEnd + day, actions: second.detailedActions ?? []),
                previous: second,
                now: Date(timeIntervalSince1970: Double(secondEnd + day) / 1_000)
            ).duration ?? 0,
            8_160,
            accuracy: 0.001
        )
        XCTAssertEqual(PlaySessionTimeline.validSegments(in: first)[0].to, 2)
    }

    func testPlaySessionRecordPreparerFinishedSessionExcludesResumeGap() {
        PlaySessionTracker.shared.resetAll()
        defer { PlaySessionTracker.shared.resetAll() }
        let minute: Int64 = 60_000
        let start: Int64 = 1_766_000_000_000
        let resume = start + 24 * 60 * minute
        let end = resume + 15 * minute
        let sessionID = UUID().uuidString
        PlaySessionTracker.shared.bindResumedBoard(recordID: sessionID, atMs: resume)
        let actions = [
            DetailedScoreAction(type: .matchStarted, epochMilliseconds: start, scores: [0, 0]),
            DetailedScoreAction(
                type: .scoreChanged,
                epochMilliseconds: start + 10 * minute,
                scores: [1, 0],
                operationCode: "point"
            ),
            DetailedScoreAction(
                type: .scoreChanged,
                epochMilliseconds: end,
                scores: [2, 0],
                operationCode: "point"
            ),
            DetailedScoreAction(type: .matchFinished, epochMilliseconds: end, scores: [2, 0])
        ]
        let record = ScoreboardRecord(
            id: sessionID,
            gameType: .simpleScore,
            startTime: Date(timeIntervalSince1970: Double(start) / 1_000),
            endTime: Date(timeIntervalSince1970: Double(end) / 1_000),
            duration: TimeInterval(end - start) / 1_000,
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: 2,
            team2FinalScore: 0,
            detailedActions: actions,
            totalScoreChanges: 2,
            status: .finished
        )
        let prepared = PlaySessionRecordPreparer.prepareFinishedRecord(record)
        let segments = PlaySessionTimeline.validSegments(in: prepared)
        XCTAssertEqual(segments.count, 2)
        XCTAssertEqual(segments[0].startedAt, start)
        XCTAssertEqual(segments[0].activeMs, 10 * minute)
        XCTAssertEqual(segments[1].startedAt, resume)
        XCTAssertEqual(segments[1].activeMs, 15 * minute)
        XCTAssertEqual(prepared.duration ?? 0, 25 * 60, accuracy: 0.001)
        XCTAssertEqual(PlaySessionTimeline.effectiveDuration(for: prepared) ?? 0, 25 * 60, accuracy: 0.001)
    }

    func testPlaySessionTimelineFallsBackToStartEndForLegacyRecords() {
        let minute: Int64 = 60_000
        let start: Int64 = 1_766_000_000_000
        let withDuration = ScoreboardRecord(
            id: "legacy-duration",
            gameType: .simpleScore,
            startTime: Date(timeIntervalSince1970: Double(start) / 1_000),
            endTime: Date(timeIntervalSince1970: Double(start + 60 * minute) / 1_000),
            duration: 3_600,
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: 1,
            team2FinalScore: 0,
            totalScoreChanges: 1,
            status: .finished
        )
        XCTAssertEqual(PlaySessionTimeline.effectiveDuration(for: withDuration) ?? 0, 3_600, accuracy: 0.001)

        let withoutDuration = ScoreboardRecord(
            id: "legacy-end",
            gameType: .simpleScore,
            startTime: Date(timeIntervalSince1970: Double(start) / 1_000),
            endTime: Date(timeIntervalSince1970: Double(start + 90 * minute) / 1_000),
            duration: nil,
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: 1,
            team2FinalScore: 0,
            totalScoreChanges: 1,
            status: .finished
        )
        XCTAssertEqual(PlaySessionTimeline.effectiveDuration(for: withoutDuration) ?? 0, 5_400, accuracy: 0.001)

        let validSegments = [
            PlaySegment(startedAt: start, endedAt: start + 10 * minute, activeMs: 10 * minute, from: 0, to: 1),
            PlaySegment(
                startedAt: start + 20 * minute,
                endedAt: start + 35 * minute,
                activeMs: 15 * minute,
                from: 1,
                to: 2
            )
        ]
        let segmented = ScoreboardRecord(
            id: "segmented",
            gameType: .simpleScore,
            startTime: Date(timeIntervalSince1970: Double(start) / 1_000),
            endTime: Date(timeIntervalSince1970: Double(start + 90 * minute) / 1_000),
            duration: 9_999,
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: 1,
            team2FinalScore: 0,
            totalScoreChanges: 2,
            extraData: ["playSegments": PlaySessionTimeline.encoded(validSegments)],
            status: .finished
        )
        XCTAssertEqual(PlaySessionTimeline.effectiveDuration(for: segmented) ?? 0, 25 * 60, accuracy: 0.001)
        XCTAssertEqual(PlaySessionTimeline.totalActiveMs(PlaySessionTimeline.validSegments(in: segmented)), 25 * minute)

        let invalidSegments = [
            PlaySegment(startedAt: start + 10 * minute, endedAt: start, activeMs: 10 * minute, from: 0, to: 1)
        ]
        let invalid = ScoreboardRecord(
            id: "invalid",
            gameType: .simpleScore,
            startTime: Date(timeIntervalSince1970: Double(start) / 1_000),
            endTime: Date(timeIntervalSince1970: Double(start + 60 * minute) / 1_000),
            duration: 3_600,
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: 1,
            team2FinalScore: 0,
            totalScoreChanges: 1,
            extraData: ["playSegments": PlaySessionTimeline.encoded(invalidSegments)],
            status: .finished
        )
        XCTAssertTrue(PlaySessionTimeline.validSegments(in: invalid).isEmpty)
        XCTAssertEqual(PlaySessionTimeline.effectiveDuration(for: invalid) ?? 0, 3_600, accuracy: 0.001)
    }

    func testNineBallFolkTimeClockExcludesOfflineGapAndSupportsLegacyDrafts() {
        let minute: Int64 = 60_000
        let t0: Int64 = 1_766_000_000_000
        var clock = NineBallFolkTimeClock(accumulatedMs: 0, runningSinceMs: t0)

        // 30-minute match: play 1 minute, exit for 10 minutes, resume -> 29 minutes remaining.
        let pausedAt = t0 + 1 * minute
        XCTAssertEqual(clock.pause(at: pausedAt), 1 * minute)
        XCTAssertFalse(clock.isRunning)

        let resumedAt = pausedAt + 10 * minute
        XCTAssertEqual(clock.elapsedSeconds(at: resumedAt), 60)
        clock.resume(at: resumedAt)
        XCTAssertEqual(clock.elapsedSeconds(at: resumedAt), 60)
        XCTAssertEqual(30 * 60 - clock.elapsedSeconds(at: resumedAt), 29 * 60)

        // Play another 29 minutes -> reaches 30-minute limit.
        XCTAssertEqual(clock.elapsedSeconds(at: resumedAt + 29 * minute), 30 * 60)

        // ScoreSessionRecordContext persists folkTimeElapsedMs cleanly.
        let context = ScoreSessionRecordContext(folkTimeElapsedMs: 60_000)
        let decoded = ScoreSessionRecordContext.decode(context.encoded)
        XCTAssertEqual(decoded?.folkTimeElapsedMs, 60_000)

        // Legacy draft without folkTimeElapsedMs uses latest saved activity, never now - startedAt.
        let legacyWithAction = NineBallFolkTimeClock.restoredAccumulatedMs(
            storedElapsedMs: nil,
            startedAtMs: t0,
            lastActionMs: t0 + 90_000,
            bundleUpdatedAtMs: t0 + 120_000
        )
        XCTAssertEqual(legacyWithAction, 120_000)
        let explicitStored = NineBallFolkTimeClock.restoredAccumulatedMs(
            storedElapsedMs: 60_000,
            startedAtMs: t0,
            lastActionMs: t0 + 600_000,
            bundleUpdatedAtMs: t0 + 900_000
        )
        XCTAssertEqual(explicitStored, 60_000)
        let legacyWithoutAnchors = NineBallFolkTimeClock.restoredAccumulatedMs(
            storedElapsedMs: nil,
            startedAtMs: t0,
            lastActionMs: nil,
            bundleUpdatedAtMs: nil
        )
        XCTAssertEqual(legacyWithoutAnchors, 0)
    }

    func testPlaySessionTrackerNewMatchBackgroundTenMinuteBoundaryAndPreservesPreBackgroundActiveTime() {
        PlaySessionTracker.shared.resetAll()
        defer { PlaySessionTracker.shared.resetAll() }
        let minute: Int64 = 60_000
        let start: Int64 = 1_766_000_000_000
        let started = DetailedScoreAction(type: .matchStarted, epochMilliseconds: start, scores: [0, 0])
        func move(_ ts: Int64, score: Int) -> DetailedScoreAction {
            DetailedScoreAction(type: .scoreChanged, epochMilliseconds: ts, scores: [score, 0], operationCode: "point")
        }
        func draft(_ id: String, endMs: Int64, actions: [DetailedScoreAction]) -> ScoreboardRecord {
            ScoreboardRecord(
                id: id,
                gameType: .simpleScore,
                startTime: Date(timeIntervalSince1970: Double(start) / 1_000),
                endTime: Date(timeIntervalSince1970: Double(endMs) / 1_000),
                duration: TimeInterval(endMs - start) / 1_000,
                team1Name: "A",
                team2Name: "B",
                team1FinalScore: actions.count,
                team2FinalScore: 0,
                detailedActions: actions,
                totalScoreChanges: actions.count,
                status: .draft
            )
        }

        // Case 1: Brand-new match, background exactly 10 minutes (boundary) -> counted as active.
        PlaySessionTracker.shared.beginBoardSession(resumedRecordID: nil, atMs: start)
        let firstScoreAt = start + 3 * minute
        let firstSave = PlaySessionRecordPreparer.prepare(
            draft("new-boundary", endMs: firstScoreAt, actions: [started, move(firstScoreAt, score: 1)]),
            previous: nil,
            now: Date(timeIntervalSince1970: Double(firstScoreAt) / 1_000)
        )
        XCTAssertEqual(firstSave.duration ?? 0, 3 * 60, accuracy: 0.001)

        PlaySessionTracker.shared.pauseBoardClock(atMs: start + 5 * minute)
        PlaySessionTracker.shared.resumeBoardClock(atMs: start + 15 * minute) // exact 10:00
        let secondScoreAt = start + 18 * minute
        let secondSave = PlaySessionRecordPreparer.prepare(
            draft("new-boundary", endMs: secondScoreAt, actions: [started, move(firstScoreAt, score: 1), move(secondScoreAt, score: 2)]),
            previous: firstSave,
            now: Date(timeIntervalSince1970: Double(secondScoreAt) / 1_000)
        )
        XCTAssertEqual(secondSave.duration ?? 0, 18 * 60, accuracy: 0.001)
        PlaySessionTracker.shared.endBoardSession()

        // Case 2: Brand-new match, background 10m01s (> 10m) -> deduct entire 10m01s span
        // while preserving the 4 minutes of active play between score 1 (3m) and background (7m).
        PlaySessionTracker.shared.resetAll()
        PlaySessionTracker.shared.beginBoardSession(resumedRecordID: nil, atMs: start)
        let s1At = start + 3 * minute
        let p1 = PlaySessionRecordPreparer.prepare(
            draft("new-over", endMs: s1At, actions: [started, move(s1At, score: 1)]),
            previous: nil,
            now: Date(timeIntervalSince1970: Double(s1At) / 1_000)
        )
        XCTAssertEqual(p1.duration ?? 0, 3 * 60, accuracy: 0.001)

        let bgStart = start + 7 * minute
        let bgEnd = bgStart + 10 * minute + 1_000 // 10m01s
        PlaySessionTracker.shared.pauseBoardClock(atMs: bgStart)
        PlaySessionTracker.shared.resumeBoardClock(atMs: bgEnd)

        let s2At = bgEnd + 3 * minute
        let p2 = PlaySessionRecordPreparer.prepare(
            draft("new-over", endMs: s2At, actions: [started, move(s1At, score: 1), move(s2At, score: 2)]),
            previous: p1,
            now: Date(timeIntervalSince1970: Double(s2At) / 1_000)
        )
        // Active = 3m (0..3m) + 4m (3m..7m) + 3m (bgEnd..s2At) = 10m (600s).
        XCTAssertEqual(p2.duration ?? 0, 10 * 60, accuracy: 0.001)
    }

    func testPlaySessionTrackerMultipleBackgroundsNoGrowthWithoutProgressAndExplicitExitResume() {
        PlaySessionTracker.shared.resetAll()
        defer { PlaySessionTracker.shared.resetAll() }
        let minute: Int64 = 60_000
        let start: Int64 = 1_766_000_000_000
        let started = DetailedScoreAction(type: .matchStarted, epochMilliseconds: start, scores: [0, 0])
        func move(_ ts: Int64, score: Int) -> DetailedScoreAction {
            DetailedScoreAction(type: .scoreChanged, epochMilliseconds: ts, scores: [score, 0], operationCode: "point")
        }
        func draft(_ id: String, endMs: Int64, actions: [DetailedScoreAction]) -> ScoreboardRecord {
            ScoreboardRecord(
                id: id,
                gameType: .simpleScore,
                startTime: Date(timeIntervalSince1970: Double(start) / 1_000),
                endTime: Date(timeIntervalSince1970: Double(endMs) / 1_000),
                duration: TimeInterval(endMs - start) / 1_000,
                team1Name: "A",
                team2Name: "B",
                team1FinalScore: actions.count,
                team2FinalScore: 0,
                detailedActions: actions,
                totalScoreChanges: actions.count,
                status: .draft
            )
        }

        PlaySessionTracker.shared.beginBoardSession(resumedRecordID: nil, atMs: start)
        PlaySessionTracker.shared.bindActiveBoard(recordID: "multi-bg", isResume: false, atMs: start)
        let s1At = start + 2 * minute
        let p1 = PlaySessionRecordPreparer.prepare(
            draft("multi-bg", endMs: s1At, actions: [started, move(s1At, score: 1)]),
            previous: nil,
            now: Date(timeIntervalSince1970: Double(s1At) / 1_000)
        )

        // Consecutive backgrounds: 12m (>10m, deducted), 5m (<=10m, kept), 15m (>10m, deducted).
        PlaySessionTracker.shared.pauseBoardClock(atMs: start + 4 * minute)
        PlaySessionTracker.shared.resumeBoardClock(atMs: start + 16 * minute)
        PlaySessionTracker.shared.pauseBoardClock(atMs: start + 18 * minute)
        PlaySessionTracker.shared.resumeBoardClock(atMs: start + 23 * minute)
        PlaySessionTracker.shared.pauseBoardClock(atMs: start + 24 * minute)
        PlaySessionTracker.shared.resumeBoardClock(atMs: start + 39 * minute)

        // No new progress after returning -> duration does not grow.
        let noProgress = PlaySessionRecordPreparer.prepare(
            draft("multi-bg", endMs: start + 40 * minute, actions: [started, move(s1At, score: 1)]),
            previous: p1,
            now: Date(timeIntervalSince1970: Double(start + 40 * minute) / 1_000)
        )
        XCTAssertEqual(noProgress.duration ?? 0, 2 * 60, accuracy: 0.001)

        // New score at 40m -> wall 40m minus (12m + 15m) = 13m active.
        let s2At = start + 40 * minute
        let p2 = PlaySessionRecordPreparer.prepare(
            draft("multi-bg", endMs: s2At, actions: [started, move(s1At, score: 1), move(s2At, score: 2)]),
            previous: noProgress,
            now: Date(timeIntervalSince1970: Double(s2At) / 1_000)
        )
        XCTAssertEqual(p2.duration ?? 0, 13 * 60, accuracy: 0.001)

        // Explicit exit & resume after only 2 minutes -> away gap is still excluded & starts segment 2.
        PlaySessionTracker.shared.endBoardSession()
        let resumeAt = s2At + 2 * minute
        PlaySessionTracker.shared.beginBoardSession(resumedRecordID: "multi-bg", atMs: resumeAt)
        let s3At = resumeAt + 4 * minute
        let p3 = PlaySessionRecordPreparer.prepare(
            draft("multi-bg", endMs: s3At, actions: [started, move(s1At, score: 1), move(s2At, score: 2), move(s3At, score: 3)]),
            previous: p2,
            now: Date(timeIntervalSince1970: Double(s3At) / 1_000)
        )
        let segments = PlaySessionTimeline.validSegments(in: p3)
        XCTAssertEqual(segments.count, 2)
        XCTAssertEqual(p3.duration ?? 0, 17 * 60, accuracy: 0.001)

        // Undo removes latest action while preserving valid segment boundaries.
        let undone = PlaySessionRecordPreparer.prepare(
            draft("multi-bg", endMs: s3At + minute, actions: [started, move(s1At, score: 1), move(s2At, score: 2)]),
            previous: p3,
            now: Date(timeIntervalSince1970: Double(s3At + minute) / 1_000)
        )
        XCTAssertFalse(PlaySessionTimeline.validSegments(in: undone).isEmpty)
    }

    func testScoreboardEntryTransitionPolicyRespectsOrientationDeviceAndReduceMotion() {
        let portrait = CGSize(width: 390, height: 844)
        let landscape = CGSize(width: 844, height: 390)

        // All projects entering a scoreboard show the full-screen entry transition (landscape, portrait, free, iPad).
        XCTAssertTrue(ScoreboardEntryTransitionPolicy.shouldShowTransition(
            usesPadLayout: false,
            targetOrientation: .landscape,
            currentInterfaceOrientation: .portrait,
            viewportSize: portrait,
            reduceMotion: false,
            animationsEnabled: true
        ))
        XCTAssertTrue(ScoreboardEntryTransitionPolicy.shouldShowTransition(
            usesPadLayout: false,
            targetOrientation: .portrait,
            currentInterfaceOrientation: .portrait,
            viewportSize: portrait,
            reduceMotion: false,
            animationsEnabled: true
        ))
        XCTAssertTrue(ScoreboardEntryTransitionPolicy.shouldShowTransition(
            usesPadLayout: false,
            targetOrientation: nil,
            currentInterfaceOrientation: .portrait,
            viewportSize: portrait,
            reduceMotion: false,
            animationsEnabled: true
        ))
        XCTAssertTrue(ScoreboardEntryTransitionPolicy.shouldShowTransition(
            usesPadLayout: false,
            targetOrientation: .landscape,
            currentInterfaceOrientation: .landscapeLeft,
            viewportSize: landscape,
            reduceMotion: false,
            animationsEnabled: true
        ))
        XCTAssertTrue(ScoreboardEntryTransitionPolicy.shouldShowTransition(
            usesPadLayout: true,
            targetOrientation: nil,
            currentInterfaceOrientation: .portrait,
            viewportSize: portrait,
            reduceMotion: false,
            animationsEnabled: true
        ))

        // Orientation switch & readiness detection for landscape, portrait, and free orientations.
        XCTAssertTrue(ScoreboardEntryTransitionPolicy.requiresOrientationSwitch(
            targetOrientation: .landscape,
            currentInterfaceOrientation: .portrait,
            viewportSize: portrait
        ))
        XCTAssertFalse(ScoreboardEntryTransitionPolicy.requiresOrientationSwitch(
            targetOrientation: .portrait,
            currentInterfaceOrientation: .portrait,
            viewportSize: portrait
        ))
        XCTAssertTrue(ScoreboardEntryTransitionPolicy.requiresOrientationSwitch(
            targetOrientation: .portrait,
            currentInterfaceOrientation: .landscapeLeft,
            viewportSize: landscape
        ))
        XCTAssertFalse(ScoreboardEntryTransitionPolicy.requiresOrientationSwitch(
            targetOrientation: nil,
            currentInterfaceOrientation: .portrait,
            viewportSize: portrait
        ))
        XCTAssertFalse(ScoreboardEntryTransitionPolicy.isOrientationReady(
            targetOrientation: .landscape,
            viewportSize: portrait
        ))
        XCTAssertTrue(ScoreboardEntryTransitionPolicy.isOrientationReady(
            targetOrientation: .landscape,
            viewportSize: landscape
        ))
        XCTAssertTrue(ScoreboardEntryTransitionPolicy.isOrientationReady(
            targetOrientation: .portrait,
            viewportSize: portrait
        ))
        XCTAssertFalse(ScoreboardEntryTransitionPolicy.isOrientationReady(
            targetOrientation: .portrait,
            viewportSize: landscape
        ))
        XCTAssertTrue(ScoreboardEntryTransitionPolicy.isOrientationReady(
            targetOrientation: nil,
            viewportSize: portrait
        ))

        // Reduce Motion or disabled animations suppress the transition.
        XCTAssertFalse(ScoreboardEntryTransitionPolicy.shouldShowTransition(
            usesPadLayout: false,
            targetOrientation: .landscape,
            currentInterfaceOrientation: .portrait,
            viewportSize: portrait,
            reduceMotion: true,
            animationsEnabled: true
        ))
        XCTAssertFalse(ScoreboardEntryTransitionPolicy.shouldShowTransition(
            usesPadLayout: false,
            targetOrientation: .portrait,
            currentInterfaceOrientation: .portrait,
            viewportSize: portrait,
            reduceMotion: false,
            animationsEnabled: false
        ))

        // Reuses existing 3D icon asset naming across all registered projects.
        for gameType in jifen.GameType.allCases {
            let asset = ScoreboardEntryTransitionPolicy.iconAssetName(for: gameType)
            XCTAssertNotNil(asset, "Missing icon asset mapping for \(gameType.rawValue)")
            XCTAssertTrue(asset?.hasPrefix("icon_3d_") == true, "Unexpected asset \(asset ?? "nil") for \(gameType.rawValue)")
        }
        XCTAssertEqual(ScoreboardEntryTransitionPolicy.iconAssetName(for: .badminton), "icon_3d_badminton")
        XCTAssertEqual(ScoreboardEntryTransitionPolicy.iconAssetName(for: .basketballTraining), "icon_3d_basketball")
        XCTAssertEqual(ScoreboardEntryTransitionPolicy.iconAssetName(for: .footballShootingTraining), "icon_3d_football")
        XCTAssertEqual(ScoreboardEntryTransitionPolicy.iconAssetName(for: .douniu), "icon_3d_basketball")
        XCTAssertEqual(ScoreboardEntryTransitionPolicy.iconAssetName(for: .mahjong), "icon_3d_mahjong")
        XCTAssertEqual(ScoreboardEntryTransitionPolicy.iconAssetName(for: .go), "icon_3d_go")
        XCTAssertGreaterThan(ScoreboardEntryTransitionPolicy.sameOrientationDismissDelayMs, ScoreboardEntryTransitionPolicy.readyDismissDelayMs)
        XCTAssertGreaterThan(ScoreboardEntryTransitionPolicy.fallbackTimeoutMs, ScoreboardEntryTransitionPolicy.sameOrientationDismissDelayMs)
        XCTAssertEqual(ScoreboardEntryTransitionPolicy.sameOrientationDismissDelayMs, ScoreboardEntryTransitionPolicy.minimumSwitchDisplayDurationMs)
        XCTAssertNil(ScoreboardEntryTransitionPolicy.switchDismissDelayMs(elapsedSinceShowMs: 200, orientationReadyOffsetMs: nil))
        // 常规横屏切换：200ms 变横 -> 至少等满 640ms 最小展示后再加 80ms 缓冲（200+520=720ms 起淡出）。
        XCTAssertEqual(ScoreboardEntryTransitionPolicy.switchDismissDelayMs(elapsedSinceShowMs: 200, orientationReadyOffsetMs: 200), 520)
        // 系统推迟旋转（500ms 才变横）：额外等满变横后 360ms 收尾缓冲，且完整消失早于 1500ms 兜底。
        let lateReadyDelay = ScoreboardEntryTransitionPolicy.switchDismissDelayMs(elapsedSinceShowMs: 500, orientationReadyOffsetMs: 500)
        XCTAssertEqual(lateReadyDelay, 440)
        if let lateReadyDelay {
            XCTAssertLessThan(500 + lateReadyDelay + Int(ScoreboardEntryTransitionPolicy.dismissFadeDuration * 1_000), ScoreboardEntryTransitionPolicy.fallbackTimeoutMs)
        }
    }

    func testScoreboardEntryTransitionWindowPresenterCoversWindowWithoutDuplicatesOrResidue() {
        let presenter = ScoreboardEntryTransitionWindowPresenter.shared
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 667))
        let ownerA = UUID()
        let ownerB = UUID()
        defer {
            presenter.dismiss(ownerID: ownerA, animated: false, fadeDuration: 0)
            presenter.dismiss(ownerID: ownerB, animated: false, fadeDuration: 0)
        }

        XCTAssertTrue(presenter.present(ownerID: ownerA, gameType: .douniu, colorScheme: .light, preferredWindow: window))
        XCTAssertEqual(presenter.activeOwnerID, ownerA)
        let hostA = presenter.activeHostView
        XCTAssertNotNil(hostA)
        XCTAssertTrue(hostA?.superview === window)
        XCTAssertEqual(hostA?.frame, window.bounds)
        XCTAssertEqual(hostA?.isUserInteractionEnabled, false)
        XCTAssertEqual(hostA?.accessibilityIdentifier, "scoreboard_entry_rotation_transition")
        XCTAssertEqual(hostA?.overrideUserInterfaceStyle, .light)
        XCTAssertEqual(window.subviews.filter { $0.accessibilityIdentifier == "scoreboard_entry_rotation_transition" }.count, 1)

        // Re-presenting with the same owner is idempotent and does not duplicate subviews.
        XCTAssertTrue(presenter.present(ownerID: ownerA, gameType: .douniu, colorScheme: .dark, preferredWindow: window))
        XCTAssertTrue(presenter.activeHostView === hostA)
        XCTAssertEqual(hostA?.overrideUserInterfaceStyle, .dark)
        XCTAssertEqual(window.subviews.filter { $0.accessibilityIdentifier == "scoreboard_entry_rotation_transition" }.count, 1)

        // A new owner replaces the previous overlay cleanly so only one overlay exists in the window.
        XCTAssertTrue(presenter.present(ownerID: ownerB, gameType: .basketballTraining, colorScheme: .light, preferredWindow: window))
        XCTAssertEqual(presenter.activeOwnerID, ownerB)
        XCTAssertNil(hostA?.superview)
        XCTAssertEqual(window.subviews.filter { $0.accessibilityIdentifier == "scoreboard_entry_rotation_transition" }.count, 1)

        // Stale owner dismissal must not clear the newer owner's overlay.
        presenter.dismiss(ownerID: ownerA, animated: false, fadeDuration: 0)
        XCTAssertEqual(presenter.activeOwnerID, ownerB)
        XCTAssertEqual(window.subviews.filter { $0.accessibilityIdentifier == "scoreboard_entry_rotation_transition" }.count, 1)

        // Matching owner dismissal removes the overlay completely with zero residue.
        presenter.dismiss(ownerID: ownerB, animated: false, fadeDuration: 0)
        XCTAssertNil(presenter.activeOwnerID)
        XCTAssertNil(presenter.activeHostView)
        XCTAssertTrue(window.subviews.filter { $0.accessibilityIdentifier == "scoreboard_entry_rotation_transition" }.isEmpty)
    }

    func testScoreboardEntryTransitionWindowPresenterPreventsResurrectionAndGuaranteesExit() {
        let presenter = ScoreboardEntryTransitionWindowPresenter.shared
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 667))
        let ownerFade = UUID()
        let ownerEarlyDismiss = UUID()
        let ownerAnchorDismantle = UUID()
        let ownerNext = UUID()
        defer {
            presenter.dismiss(ownerID: ownerFade, animated: false, fadeDuration: 0)
            presenter.dismiss(ownerID: ownerEarlyDismiss, animated: false, fadeDuration: 0)
            presenter.dismiss(ownerID: ownerAnchorDismantle, animated: false, fadeDuration: 0)
            presenter.dismiss(ownerID: ownerNext, animated: false, fadeDuration: 0)
        }

        var fadeDismissedCount = 0
        XCTAssertTrue(presenter.present(
            ownerID: ownerFade,
            gameType: .badminton,
            colorScheme: .light,
            preferredWindow: window,
            onDismiss: { fadeDismissedCount += 1 }
        ))
        // 旋转后窗口尺寸变化时 update 同步全屏边界，不重复叠层。
        window.frame = CGRect(x: 0, y: 0, width: 667, height: 375)
        presenter.update(ownerID: ownerFade, colorScheme: .light, preferredWindow: window)
        XCTAssertEqual(presenter.activeHostView?.frame, window.bounds)
        XCTAssertEqual(window.subviews.filter { $0.accessibilityIdentifier == "scoreboard_entry_rotation_transition" }.count, 1)

        // 进入动画淡出后，重复 present/update 不得复活旧遮罩；随后强制无动画退场可立刻移除。
        presenter.dismiss(ownerID: ownerFade, animated: true, fadeDuration: 0.11)
        XCTAssertFalse(presenter.present(ownerID: ownerFade, gameType: .badminton, colorScheme: .light, preferredWindow: window))
        presenter.update(ownerID: ownerFade, colorScheme: .dark, preferredWindow: window)
        presenter.dismiss(ownerID: ownerFade, animated: false, fadeDuration: 0)
        XCTAssertNil(presenter.activeOwnerID)
        XCTAssertEqual(fadeDismissedCount, 1)
        XCTAssertTrue(window.subviews.filter { $0.accessibilityIdentifier == "scoreboard_entry_rotation_transition" }.isEmpty)
        // 退场完成后的迟到 present 同样必须被拒绝。
        XCTAssertFalse(presenter.present(ownerID: ownerFade, gameType: .badminton, colorScheme: .light, preferredWindow: window))
        XCTAssertTrue(window.subviews.filter { $0.accessibilityIdentifier == "scoreboard_entry_rotation_transition" }.isEmpty)

        // 先收到取消/退场再收到迟到的挂载请求时，不得挂回遮罩。
        presenter.dismiss(ownerID: ownerEarlyDismiss, animated: false, fadeDuration: 0)
        XCTAssertFalse(presenter.present(ownerID: ownerEarlyDismiss, gameType: .footballShootingTraining, colorScheme: .light, preferredWindow: window))
        XCTAssertTrue(window.subviews.filter { $0.accessibilityIdentifier == "scoreboard_entry_rotation_transition" }.isEmpty)

        // 锚点卸载兜底可清理未淡出的遮罩，但绝不误关已接管的新窗口 owner。
        XCTAssertTrue(presenter.present(ownerID: ownerAnchorDismantle, gameType: .douniu, colorScheme: .light, preferredWindow: window))
        XCTAssertTrue(presenter.present(ownerID: ownerNext, gameType: .basketballTraining, colorScheme: .dark, preferredWindow: window))
        presenter.dismissIfNotDismissing(ownerID: ownerAnchorDismantle)
        XCTAssertEqual(presenter.activeOwnerID, ownerNext)
        XCTAssertEqual(window.subviews.filter { $0.accessibilityIdentifier == "scoreboard_entry_rotation_transition" }.count, 1)

        presenter.dismissIfNotDismissing(ownerID: ownerNext)
        XCTAssertNil(presenter.activeOwnerID)
        XCTAssertTrue(window.subviews.filter { $0.accessibilityIdentifier == "scoreboard_entry_rotation_transition" }.isEmpty)
    }

    func testMahjongPlayerStatsDerivesHuSelfDrawSingleDealInForMultiWinnerAndPreservesLegacyNil() throws {
        let events: [MahjongLedgerStatEvent] = [
            // Seat 0 self-draw
            .init(kind: "self", winners: [0], payer: nil),
            // Seat 2 discards and both seat 1 & seat 3 win (一炮多响 -> seat 2 deal-in counts ONCE)
            .init(kind: "discard", winners: [1, 3], payer: 2),
            // Seat 0 discards and seat 2 wins
            .init(kind: "discard", winners: [2], payer: 0),
            // Non-hu event (e.g. kong) should not affect hu/self-draw/deal-in counts
            .init(kind: "kong", winners: nil, payer: 1)
        ]
        let scores = [18, 12, -40, 10]
        let stats = try XCTUnwrap(MahjongPlayerStats.derive(from: events, scores: scores))
        let withInitial = try XCTUnwrap(MahjongPlayerStats.derive(from: events, scores: scores.map { $0 + 100 }, initial: 100))
        XCTAssertEqual(withInitial, stats)
        XCTAssertNil(MahjongPlayerStats.derive(from: [.init(kind: nil, winners: nil, payer: nil)], scores: scores))
        XCTAssertEqual(stats.count, 4)
        XCTAssertEqual(stats[0], MahjongPlayerStats(huCount: 1, selfDrawCount: 1, dealInCount: 1, netScore: 18))
        XCTAssertEqual(stats[1], MahjongPlayerStats(huCount: 1, selfDrawCount: 0, dealInCount: 0, netScore: 12))
        XCTAssertEqual(stats[2], MahjongPlayerStats(huCount: 1, selfDrawCount: 0, dealInCount: 1, netScore: -40))
        XCTAssertEqual(stats[3], MahjongPlayerStats(huCount: 1, selfDrawCount: 0, dealInCount: 0, netScore: 10))

        // MahjongRecap decodes structured stats when present, and returns nil (never fabricates) for legacy records.
        let hands = [MahjongRecapHand(hand: 1, net: [18, 12, -40, 10], scores: [18, 12, -40, 10], lines: ["Hand 1"])]
        let handsJSON = String(decoding: try JSONEncoder().encode(hands), as: UTF8.self)
        let statsJSON = String(decoding: try JSONEncoder().encode(stats), as: UTF8.self)

        let structuredRecord = ScoreboardRecord(
            id: "mj-new",
            gameType: .mahjong,
            startTime: Date(timeIntervalSince1970: 100),
            team1Name: "E",
            team2Name: "S",
            team1FinalScore: 18,
            team2FinalScore: 12,
            totalScoreChanges: 4,
            extraData: [
                "mahjongHands": AnyCodable(handsJSON),
                "mahjongSeats": AnyCodable(["E", "S", "W", "N"]),
                "mahjongPlayerStats": AnyCodable(statsJSON)
            ]
        )
        let structuredRecap = try XCTUnwrap(MahjongRecap(record: structuredRecord))
        XCTAssertEqual(structuredRecap.playerStats, stats)

        let legacyRecord = ScoreboardRecord(
            id: "mj-legacy",
            gameType: .mahjong,
            startTime: Date(timeIntervalSince1970: 100),
            team1Name: "E",
            team2Name: "S",
            team1FinalScore: 18,
            team2FinalScore: 12,
            totalScoreChanges: 4,
            extraData: [
                "mahjongHands": AnyCodable(handsJSON),
                "mahjongSeats": AnyCodable(["E", "S", "W", "N"])
            ]
        )
        let legacyRecap = try XCTUnwrap(MahjongRecap(record: legacyRecord))
        XCTAssertNil(legacyRecap.playerStats)

        // Style preview layout: Mahjong uses 4-seat preview; other games keep 9-grid.
        XCTAssertEqual(MultiScoreboardStylePicker.PreviewLayout.forGameType(.mahjong), .mahjongFourSeat)
        XCTAssertEqual(MultiScoreboardStylePicker.PreviewLayout.forGameType(.multiScoreboard), .nineGrid)
        XCTAssertEqual(MultiScoreboardStylePicker.PreviewLayout.forGameType(.uno), .nineGrid)
    }

    private var participants: [SessionParticipant] {
        [
            .init(id: TeamID.team0.rawValue, name: "A", role: "team"),
            .init(id: TeamID.team1.rawValue, name: "B", role: "team")
        ]
    }

    private func resumeSummary(updatedAt: Int64) -> ResumeSessionSummary {
        let sessionID = UUID()
        return ResumeSessionSummary(
            sessionId: sessionID,
            gameType: .simpleScore,
            source: .phoneLocal,
            snapshotPath: "\(sessionID.uuidString).json",
            participants: participants,
            status: .live,
            updatedAtEpochMilliseconds: updatedAt
        )
    }

    private func record(score: Int) -> ScoreboardRecord {
        ScoreboardRecord(
            id: UUID().uuidString,
            gameType: .simpleScore,
            startTime: Date(timeIntervalSince1970: 100),
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: score,
            team2FinalScore: 0,
            totalScoreChanges: score == 0 ? 0 : 1,
            status: .draft
        )
    }

    private func manualEnvelope(
        score: Int,
        totalScoreChanges: Int,
        startedAtMilliseconds: Int64 = 100_000,
        id: UUID = UUID()
    ) throws -> ResumeSessionEnvelope {
        let source = ScoreboardRecord(
            id: id.uuidString,
            gameType: .simpleScore,
            startTime: Date(timeIntervalSince1970: TimeInterval(startedAtMilliseconds) / 1_000),
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: score,
            team2FinalScore: 0,
            totalScoreChanges: totalScoreChanges,
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: AnyCodable(
                    ScoreCore.GameType.simpleScore.rawValue
                )
            ],
            status: .draft
        )
        let state = ManualScoreboardResumeState(record: source, scoreCoreGameType: .simpleScore)
        return ResumeSessionEnvelope(
            sessionId: id,
            gameType: .simpleScore,
            startedAtEpochMilliseconds: startedAtMilliseconds,
            updatedAtEpochMilliseconds: startedAtMilliseconds + 1_000,
            participants: participants,
            scoreSummary: "\(score) : 0",
            payloadKind: .manualState,
            payload: try JSONEncoder().encode(state)
        )
    }

    private func envelope(
        sessionID: UUID,
        gameType: ScoreCore.GameType,
        payloadKind: ResumePayloadKind,
        payload: Data
    ) -> ResumeSessionEnvelope {
        ResumeSessionEnvelope(
            sessionId: sessionID,
            gameType: gameType,
            startedAtEpochMilliseconds: 100_000,
            updatedAtEpochMilliseconds: 101_000,
            participants: participants,
            scoreSummary: "",
            payloadKind: payloadKind,
            payload: payload
        )
    }

    private func coordinator(
        envelope: ResumeSessionEnvelope,
        recordLookup: @escaping AbandonedResumeSessionCoordinator.RecordLookup,
        recordWriter: @escaping AbandonedResumeSessionCoordinator.RecordWriter,
        resumeRemover: @escaping AbandonedResumeSessionCoordinator.ResumeRemover
    ) -> AbandonedResumeSessionCoordinator {
        AbandonedResumeSessionCoordinator(
            envelopeLoader: { sessionID in
                sessionID == envelope.sessionId ? envelope : nil
            },
            recordLookup: recordLookup,
            recordWriter: recordWriter,
            resumeRemover: resumeRemover
        )
    }
}
