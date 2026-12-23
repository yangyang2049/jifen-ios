import Foundation
import PersistenceCore
import RecordCore
import ScoreCore
import SessionCore
import XCTest
@testable import jifen

@MainActor
final class MatchEndSessionTests: XCTestCase {
    private var participants: [SessionParticipant] {
        [
            .init(id: TeamID.team0.rawValue, name: "A", role: "team"),
            .init(id: TeamID.team1.rawValue, name: "B", role: "team")
        ]
    }

    // MARK: - Kind 映射

    func testKindMappingMatchesProjectFamilies() {
        XCTAssertEqual(MatchEndSession.kind(for: .badminton), .target)
        XCTAssertEqual(MatchEndSession.kind(for: .tennis), .target)
        XCTAssertEqual(MatchEndSession.kind(for: .basketball), .target)
        XCTAssertEqual(MatchEndSession.kind(for: .billiards), .target)
        XCTAssertEqual(MatchEndSession.kind(for: .eightBall), .target)
        XCTAssertEqual(MatchEndSession.kind(for: .snooker), .target)
        XCTAssertEqual(MatchEndSession.kind(for: .simpleScore), .free)
        XCTAssertEqual(MatchEndSession.kind(for: .multiScoreboard), .free)
        XCTAssertEqual(MatchEndSession.kind(for: .doudizhu), .free)
        XCTAssertEqual(MatchEndSession.kind(for: .nineBall), .free)
        XCTAssertEqual(MatchEndSession.kind(for: .guandan), .series)
        XCTAssertEqual(MatchEndSession.kind(for: .shengji), .series)
        XCTAssertEqual(MatchEndSession.kind(for: .uno), .series)
        XCTAssertEqual(MatchEndSession.kind(for: .basketballTraining), .training)

        let freeBilliards = record(.billiards, left: 3, right: 1)
        XCTAssertEqual(MatchEndSession.kind(for: freeBilliards), .free)
        let seriesBilliards = record(
            .billiards, left: 1, right: 0,
            projectConfiguration: ["maxSets": AnyCodable(3)]
        )
        XCTAssertEqual(MatchEndSession.kind(for: seriesBilliards), .target)
        let threeEight = record(.eightBall, left: 2, right: 0, extraData: ["threeEight": AnyCodable(Data())])
        XCTAssertEqual(MatchEndSession.kind(for: threeEight), .free)
        let rotation = record(.eightBall, left: 2, right: 0, extraData: ["billiardsRotation": AnyCodable(Data())])
        XCTAssertEqual(MatchEndSession.kind(for: rotation), .free)
    }

    // MARK: - 提前结束记录与胜者

    func testTargetEarlyFinishMarksEndedEarlyAndSuppressesWinner() {
        let base = record(.badminton, left: 11, right: 3, winner: .team(.team0))
        let finished = MatchEndSession.finalizedRecordForSave(base, early: true)
        XCTAssertTrue(finished.endedEarly)
        XCTAssertTrue(finished.extraData?["endedEarly"]?.value as? Bool == true)
        XCTAssertNil(finished.winner)
        XCTAssertNil(finished.winnerIdentity)
        XCTAssertNil(finished.resolvedWinnerIdentity)
        XCTAssertNil(finished.resolvedWinnerName)
        // 比分与流水保留
        XCTAssertEqual(finished.team1FinalScore, 11)
        XCTAssertEqual(finished.team2FinalScore, 3)
        XCTAssertEqual(finished.actions, base.actions)

        let summary = ScoreboardRecordSummary(from: finished)
        XCTAssertTrue(summary.endedEarly)
        XCTAssertNil(summary.resolvedWinnerIdentity)

        // 自然完赛不受影响
        let natural = MatchEndSession.finalizedRecordForSave(base, early: false)
        XCTAssertFalse(natural.endedEarly)
        XCTAssertEqual(natural.resolvedWinnerIdentity, .team(.team0))
        XCTAssertEqual(natural.resolvedWinnerName, "A")
    }

    func testFreeKindEarlyFinishSettlesUniqueLeader() {
        let ahead = record(.simpleScore, left: 7, right: 2)
        let settled = MatchEndSession.finalizedRecordForSave(ahead, early: true)
        XCTAssertFalse(settled.endedEarly)
        XCTAssertEqual(settled.winnerIdentity, .team(.team0))
        XCTAssertEqual(settled.winner, ScoreboardWinnerIdentity.team(.team0).legacyToken)

        let trailing = record(.simpleScore, left: 2, right: 7)
        XCTAssertEqual(MatchEndSession.finalizedRecordForSave(trailing, early: true).winnerIdentity, .team(.team1))

        let tied = record(.simpleScore, left: 4, right: 4)
        XCTAssertNil(MatchEndSession.finalizedRecordForSave(tied, early: true).winnerIdentity)
    }

    func testSeriesAndTrainingNaturalSaveKeepExistingWinnerRules() {
        let series = record(.guandan, left: 2, right: 1, winner: .team(.team0))
        let result = MatchEndSession.finalizedRecordForSave(series, early: true)
        XCTAssertFalse(result.endedEarly)
        XCTAssertEqual(result.winnerIdentity, .team(.team0))
        let training = record(.basketballTraining, left: 10, right: 0)
        XCTAssertFalse(MatchEndSession.finalizedRecordForSave(training, early: true).endedEarly)
    }

    func testLegacyRecordWithoutFlagIsNotEndedEarly() throws {
        let legacy = record(.billiards, left: 5, right: 1, winner: .team(.team0))
        let data = try JSONEncoder().encode(legacy)
        let decoded = try JSONDecoder().decode(ScoreboardRecord.self, from: data)
        XCTAssertFalse(decoded.endedEarly)
        XCTAssertEqual(decoded.resolvedWinnerIdentity, .team(.team0))
        let summary = try JSONDecoder().decode(ScoreboardRecordSummary.self, from: JSONEncoder().encode(ScoreboardRecordSummary(from: decoded)))
        XCTAssertFalse(summary.endedEarly)
    }

    func testFormalizedDraftRecordBecomesFinishedEarlyRecord() {
        let draft = record(.badminton, left: 5, right: 2, status: .draft)
        let endedAt = Date(timeIntervalSince1970: 1_000)
        let formal = MatchEndSession.formalizedDraftRecord(draft, endTime: endedAt)
        XCTAssertEqual(formal.status, .finished)
        XCTAssertEqual(formal.endTime, endedAt)
        XCTAssertEqual(formal.duration ?? .nan, endedAt.timeIntervalSince(draft.startTime), accuracy: 0.001)
        XCTAssertTrue(formal.endedEarly)
        XCTAssertNil(formal.resolvedWinnerIdentity)
        XCTAssertEqual(formal.resolvedWinnerName, nil)

        // 系列赛草稿归档且无明确胜者时，同样不得按分差推断胜者
        let seriesDraft = record(.guandan, left: 5, right: 2, status: .draft)
        let seriesFormal = MatchEndSession.formalizedDraftRecord(seriesDraft, endTime: endedAt)
        XCTAssertFalse(seriesFormal.endedEarly)
        XCTAssertTrue(seriesFormal.winnerSuppressed)
        XCTAssertNil(seriesFormal.resolvedWinnerIdentity)
    }

    // MARK: - 草稿：暂停隐藏首页 / 丢弃清草稿 / 旧快照兼容

    func testPauseHidesFromHomeKeepsResumeAndDiscardClearsDraft() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("match-end-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let sessionID = UUID()
        let draft = record(.simpleScore, left: 3, right: 1, id: sessionID.uuidString, status: .draft)
        let state = ManualScoreboardResumeState(record: draft, scoreCoreGameType: .simpleScore)
        let payload = try JSONEncoder().encode(state)
        XCTAssertFalse(MatchEndSession.hasProgress(sessionID: sessionID, rootURL: root))
        try ResumeSessionRepository.saveManualPayload(
            sessionId: sessionID,
            gameType: .simpleScore,
            startedAtEpochMilliseconds: 100_000,
            participants: participants,
            scoreSummary: "3 : 1",
            payload: payload,
            rootURL: root,
            updatedAtEpochMilliseconds: 101_000
        )
        XCTAssertTrue(MatchEndSession.hasProgress(sessionID: sessionID, rootURL: root))

        // 保存进度并退出：标记隐藏首页，快照仍可续赛
        try await MatchEndSession.pause(sessionID: sessionID, rootURL: root)
        XCTAssertTrue(MatchEndSession.isHiddenFromHome(sessionID: sessionID, rootURL: root))
        let envelope = try XCTUnwrap(try ResumeSessionRepository.loadEnvelope(sessionId: sessionID, rootURL: root))
        XCTAssertEqual(envelope.hiddenFromHome, true)
        XCTAssertEqual(envelope.payload, payload)
        let repo = ResumeSessionRepository(rootURL: root)
        let live = try await repo.liveEntries()
        XCTAssertEqual(live.count, 1)
        XCTAssertEqual(live.first?.hiddenFromHome, true)
        XCTAssertNotNil(try ResumeDraftRecordLoader.load(recordID: draft.id, rootURL: root))
        let summaries = ResumeDraftRecordLoader.summaries(rootURL: root)
        XCTAssertEqual(summaries.filter { $0.id == draft.id }.count, 1)
        XCTAssertTrue(summaries.first?.isResumableDraft == true)
        XCTAssertEqual(ScoreboardDraftList.merge(finished: [], drafts: summaries).count, 1)

        // 续赛继续保存新快照时保留隐藏标记
        var updated = draft
        updated.team1FinalScore = 4
        updated.totalScoreChanges = 2
        let updatedPayload = try JSONEncoder().encode(
            ManualScoreboardResumeState(record: updated, scoreCoreGameType: .simpleScore)
        )
        try ResumeSessionRepository.saveManualPayload(
            sessionId: sessionID,
            gameType: .simpleScore,
            startedAtEpochMilliseconds: 100_000,
            participants: participants,
            scoreSummary: "4 : 1",
            payload: updatedPayload,
            rootURL: root,
            updatedAtEpochMilliseconds: 102_000
        )
        XCTAssertTrue(MatchEndSession.isHiddenFromHome(sessionID: sessionID, rootURL: root))
        let liveAfterResume = try await repo.liveEntries()
        XCTAssertEqual(liveAfterResume.count, 1)
        XCTAssertEqual(liveAfterResume.first?.hiddenFromHome, true)

        // 结束并丢弃：清草稿，无正式记录
        try await MatchEndSession.discard(sessionID: sessionID, rootURL: root)
        XCTAssertNil(try ResumeSessionRepository.loadEnvelope(sessionId: sessionID, rootURL: root))
        let liveAfterDiscard = try await repo.liveEntries()
        XCTAssertTrue(liveAfterDiscard.isEmpty)
        XCTAssertNil(try ResumeDraftRecordLoader.load(recordID: draft.id, rootURL: root))
    }

    func testLegacyEnvelopeJSONWithoutHiddenFlagDecodesAsVisible() throws {
        let envelope = ResumeSessionEnvelope(
            sessionId: UUID(),
            gameType: .simpleScore,
            startedAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            participants: participants,
            scoreSummary: "1 : 0",
            payloadKind: .manualState,
            payload: Data("{}".utf8)
        )
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(envelope)) as? [String: Any]
        )
        object.removeValue(forKey: "hiddenFromHome")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(ResumeSessionEnvelope.self, from: legacyData)
        XCTAssertNil(decoded.hiddenFromHome)
        XCTAssertEqual(decoded.sessionId, envelope.sessionId)
    }

    func testZeroProgressPauseKeepsFlagButHasProgressFalse() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("match-end-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let draft = record(.simpleScore, left: 0, right: 0, id: sessionID.uuidString, actions: [], status: .draft)
        let state = ManualScoreboardResumeState(record: draft, scoreCoreGameType: .simpleScore)
        try ResumeSessionRepository.saveManualPayload(
            sessionId: sessionID,
            gameType: .simpleScore,
            startedAtEpochMilliseconds: 100_000,
            participants: participants,
            scoreSummary: "0 : 0",
            payload: try JSONEncoder().encode(state),
            rootURL: root,
            updatedAtEpochMilliseconds: 101_000
        )
        XCTAssertFalse(MatchEndSession.hasProgress(sessionID: sessionID, rootURL: root))
        // 无进展时弹窗仅提供结束退出：丢弃清掉快照即可，不产生记录
        try await MatchEndSession.discard(sessionID: sessionID, rootURL: root)
        XCTAssertNil(try ResumeSessionRepository.loadEnvelope(sessionId: sessionID, rootURL: root))
    }

    /// ReducerScoreboardRecordPersistence：携带 endedEarly=true 时不得在落盘记录中写入胜者，自然完赛正常保留胜者。
    func testReducerPersistenceEndedEarlySuppressesWinnerWhileNaturalFinishKeepsWinner() async throws {
        let earlySessionID = UUID()
        var earlyRecord: ScoreboardRecord?
        let earlyCleanup = expectation(description: "early snooker resume cleanup")
        let earlyCoordinator = FinishedSessionCommitCoordinator(
            recordLookup: { _ in earlyRecord },
            recordWriter: { earlyRecord = $0 },
            resumeRemover: { _ in earlyCleanup.fulfill() }
        )
        var earlyState = SnookerState.initial(striker: .left, maxFrames: 3)
        earlyState.leftScore = 45
        earlyState.rightScore = 12
        earlyState.leftFrames = 1
        earlyState.rightFrames = 0

        let earlySaved = ReducerScoreboardRecordPersistence.saveRecord(
            id: earlySessionID.uuidString,
            gameType: .snooker,
            startedAt: Date(timeIntervalSince1970: 100),
            leftName: "甲",
            rightName: "乙",
            left: earlyState.leftScore,
            right: earlyState.rightScore,
            leftSets: earlyState.leftFrames,
            rightSets: earlyState.rightFrames,
            actionCount: 3,
            actions: ["pot", "pot", "finish"],
            finished: true,
            snapshot: earlyState,
            extra: [MatchEndSession.endedEarlyKey: true],
            finishedSessionId: earlySessionID,
            finishedCommitCoordinator: earlyCoordinator
        )

        XCTAssertTrue(earlySaved)
        let persistedEarly = try XCTUnwrap(earlyRecord)
        XCTAssertTrue(persistedEarly.endedEarly)
        XCTAssertNil(persistedEarly.winner)
        XCTAssertNil(persistedEarly.winnerIdentity)
        XCTAssertNil(persistedEarly.resolvedWinnerIdentity)
        XCTAssertEqual(persistedEarly.team1FinalScore, 45)
        XCTAssertEqual(persistedEarly.team2FinalScore, 12)
        XCTAssertEqual(persistedEarly.team1SetScore, 1)
        XCTAssertEqual(persistedEarly.team2SetScore, 0)
        await fulfillment(of: [earlyCleanup], timeout: 2)

        let naturalSessionID = UUID()
        var naturalRecord: ScoreboardRecord?
        let naturalCleanup = expectation(description: "natural snooker resume cleanup")
        let naturalCoordinator = FinishedSessionCommitCoordinator(
            recordLookup: { _ in naturalRecord },
            recordWriter: { naturalRecord = $0 },
            resumeRemover: { _ in naturalCleanup.fulfill() }
        )
        var naturalState = SnookerState.initial(striker: .left, maxFrames: 3)
        naturalState.leftScore = 72
        naturalState.rightScore = 18
        naturalState.leftFrames = 2
        naturalState.rightFrames = 0
        naturalState.finished = true

        let naturalSaved = ReducerScoreboardRecordPersistence.saveRecord(
            id: naturalSessionID.uuidString,
            gameType: .snooker,
            startedAt: Date(timeIntervalSince1970: 100),
            leftName: "甲",
            rightName: "乙",
            left: naturalState.leftScore,
            right: naturalState.rightScore,
            leftSets: naturalState.leftFrames,
            rightSets: naturalState.rightFrames,
            actionCount: 4,
            actions: ["pot", "pot", "frame", "finish"],
            finished: true,
            snapshot: naturalState,
            finishedSessionId: naturalSessionID,
            finishedCommitCoordinator: naturalCoordinator
        )

        XCTAssertTrue(naturalSaved)
        let persistedNatural = try XCTUnwrap(naturalRecord)
        XCTAssertFalse(persistedNatural.endedEarly)
        XCTAssertEqual(persistedNatural.winnerIdentity, .team(.team0))
        XCTAssertEqual(persistedNatural.resolvedWinnerIdentity, .team(.team0))
        await fulfillment(of: [naturalCleanup], timeout: 2)
    }

    // MARK: - Helpers

    private func record(
        _ gameType: jifen.GameType,
        left: Int,
        right: Int,
        id: String = UUID().uuidString,
        winner: ScoreboardWinnerIdentity? = nil,
        actions: [String] = ["+1", "+1"],
        extraData: [String: AnyCodable]? = nil,
        projectConfiguration: [String: AnyCodable]? = nil,
        status: ScoreboardRecordStatus = .finished
    ) -> ScoreboardRecord {
        ScoreboardRecord(
            id: id,
            gameType: gameType,
            startTime: Date(timeIntervalSince1970: 100),
            endTime: status == .draft ? nil : Date(timeIntervalSince1970: 500),
            duration: status == .draft ? nil : 400,
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: left,
            team2FinalScore: right,
            winner: winner?.legacyToken,
            winnerIdentity: winner,
            actions: actions,
            totalScoreChanges: actions.count,
            extraData: extraData,
            projectConfiguration: projectConfiguration,
            status: status
        )
    }
}