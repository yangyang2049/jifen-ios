import Foundation
import PersistenceCore
import RecordCore
import ScoreCore
import SessionCore
import XCTest
@testable import jifen

/// 定向回归：简易计分（SimpleScore）与多人计分 / UNO（MultiScore）结束比赛接入。
/// 覆盖类型映射、累计领先结算（平局不判胜）、系列赛既有胜者规则、会话草稿暂停 / 丢弃生命周期。
@MainActor
final class MatchEndSimpleMultiTests: XCTestCase {

    // MARK: - 类型映射

    func testSimpleMultiBoardKindMapping() {
        XCTAssertEqual(MatchEndSession.kind(for: .simpleScore), .free)
        XCTAssertEqual(MatchEndSession.kind(for: .multiScoreboard), .free)
        XCTAssertEqual(MatchEndSession.kind(for: .uno), .series)
    }

    // MARK: - 累计领先结算（free）

    func testFreeBoardsSettleUniqueLeaderAndSupportsTie() {
        let simpleAhead = record(.simpleScore, left: 7, right: 2)
        let simpleSettled = MatchEndSession.finalizedRecordForSave(simpleAhead, early: true)
        XCTAssertFalse(simpleSettled.endedEarly)
        XCTAssertEqual(simpleSettled.winnerIdentity, .team(.team0))

        let multiTrailing = record(.multiScoreboard, left: 2, right: 5)
        XCTAssertEqual(
            MatchEndSession.finalizedRecordForSave(multiTrailing, early: true).winnerIdentity,
            .team(.team1)
        )

        // 平局不判胜：不写胜者，也不按分差推断。
        let tiedSimple = record(.simpleScore, left: 4, right: 4)
        let tied = MatchEndSession.finalizedRecordForSave(tiedSimple, early: true)
        XCTAssertNil(tied.winnerIdentity)
        XCTAssertNil(tied.winner)
    }

    func testMultiScoreLeaderIndexRule() {
        XCTAssertEqual(MultiScoreRules.uniqueLeaderIndex(scores: [3, 1, 2]), 0)
        XCTAssertEqual(MultiScoreRules.uniqueLeaderIndex(scores: [0, -1]), 0)
        XCTAssertNil(MultiScoreRules.uniqueLeaderIndex(scores: [2, 2]))
        XCTAssertNil(MultiScoreRules.uniqueLeaderIndex(scores: [0, 0, 0]))
    }

    // MARK: - UNO 系列赛既有胜者规则

    func testUnoSeriesSaveKeepsExistingWinnerWithoutGapInference() {
        let series = record(.uno, left: 2, right: 1, winner: .team(.team0))
        let result = MatchEndSession.finalizedRecordForSave(series, early: true)
        XCTAssertFalse(result.endedEarly)
        XCTAssertEqual(result.winnerIdentity, .team(.team0))

        // 系列赛草稿没有明确胜者时，归档不按比分差补判胜者。
        let openSeries = record(.uno, left: 5, right: 2, status: .draft)
        let formal = MatchEndSession.formalizedDraftRecord(openSeries)
        XCTAssertTrue(formal.winnerSuppressed)
        XCTAssertNil(formal.resolvedWinnerIdentity)
    }

    // MARK: - 记录 ID → 会话 UUID 解析

    func testRecordIDResolvesToSessionUUID() {
        let uuid = UUID()
        XCTAssertEqual(
            ManualResumeSessionStore.sessionID(for: "simpleScore_\(uuid.uuidString)"),
            uuid
        )
        XCTAssertEqual(
            ManualResumeSessionStore.sessionID(for: "multiScoreboard_\(uuid.uuidString)"),
            uuid
        )
        // 续赛传入本身即 UUID 字符串时直接解析。
        XCTAssertEqual(ManualResumeSessionStore.sessionID(for: uuid.uuidString), uuid)
        XCTAssertNil(ManualResumeSessionStore.sessionID(for: "no-suffix"))
    }

    // MARK: - 草稿：暂停隐藏首页 / 丢弃清草稿 / 零进展

    func testPauseKeepsResumeAndDiscardClearsSimpleDraft() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("match-end-simple-multi-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let sessionID = UUID()
        let draft = record(
            .simpleScore, left: 3, right: 1,
            id: sessionID.uuidString, status: .draft
        )
        let state = ManualScoreboardResumeState(record: draft, scoreCoreGameType: .simpleScore)
        try ResumeSessionRepository.saveManualPayload(
            sessionId: sessionID,
            gameType: .simpleScore,
            startedAtEpochMilliseconds: 100_000,
            participants: participants,
            scoreSummary: "3 : 1",
            payload: try JSONEncoder().encode(state),
            rootURL: root,
            updatedAtEpochMilliseconds: 101_000
        )
        XCTAssertTrue(MatchEndSession.hasProgress(sessionID: sessionID, rootURL: root))

        // 保存进度并退出：首页隐藏，快照仍可续赛。
        try await MatchEndSession.pause(sessionID: sessionID, rootURL: root)
        XCTAssertTrue(MatchEndSession.isHiddenFromHome(sessionID: sessionID, rootURL: root))
        XCTAssertNotNil(try ResumeDraftRecordLoader.load(recordID: draft.id, rootURL: root))

        // 结束并丢弃：清草稿，不生成正式记录。
        try await MatchEndSession.discard(sessionID: sessionID, rootURL: root)
        XCTAssertNil(try ResumeSessionRepository.loadEnvelope(sessionId: sessionID, rootURL: root))
        XCTAssertNil(try ResumeDraftRecordLoader.load(recordID: draft.id, rootURL: root))
    }

    func testZeroProgressMultiDraftHasNoProgressAndDiscardClearsIt() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("match-end-simple-multi-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let sessionID = UUID()
        let draft = record(
            .multiScoreboard, left: 0, right: 0,
            id: sessionID.uuidString, actions: [], status: .draft
        )
        let state = ManualScoreboardResumeState(record: draft, scoreCoreGameType: .multiScoreboard)
        try ResumeSessionRepository.saveManualPayload(
            sessionId: sessionID,
            gameType: .multiScoreboard,
            startedAtEpochMilliseconds: 100_000,
            participants: participants,
            scoreSummary: "0 : 0",
            payload: try JSONEncoder().encode(state),
            rootURL: root,
            updatedAtEpochMilliseconds: 101_000
        )
        XCTAssertFalse(MatchEndSession.hasProgress(sessionID: sessionID, rootURL: root))

        try await MatchEndSession.discard(sessionID: sessionID, rootURL: root)
        XCTAssertNil(try ResumeSessionRepository.loadEnvelope(sessionId: sessionID, rootURL: root))
    }

    // MARK: - Helpers

    private var participants: [SessionParticipant] {
        [
            .init(id: TeamID.team0.rawValue, name: "A", role: "team"),
            .init(id: TeamID.team1.rawValue, name: "B", role: "team")
        ]
    }

    private func record(
        _ gameType: jifen.GameType,
        left: Int,
        right: Int,
        id: String = UUID().uuidString,
        winner: ScoreboardWinnerIdentity? = nil,
        actions: [String] = ["+1", "+1"],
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
            status: status
        )
    }
}
