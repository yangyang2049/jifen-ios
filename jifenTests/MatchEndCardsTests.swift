import Foundation
import PersistenceCore
import RecordCore
import ScoreCore
import SessionCore
import XCTest
@testable import jifen

/// 牌类板（斗地主 / 掼蛋 / 升级）统一结束比赛流程的定向回归测试。
/// 覆盖三板接入所依赖的共享 API：类型映射、recordID ↔ sessionID 推导、
/// 终场保存的胜者规则，以及暂停隐藏首页 / 丢弃清草稿的生命周期。
@MainActor
final class MatchEndCardsTests: XCTestCase {

    // MARK: - 牌板类型映射（回归：doudizhu 累计型；guandan/shengji 系列赛）

    func testCardBoardKindMapping() {
        XCTAssertEqual(MatchEndSession.kind(for: .doudizhu), .free)
        XCTAssertEqual(MatchEndSession.kind(for: .guandan), .series)
        XCTAssertEqual(MatchEndSession.kind(for: .shengji), .series)
    }

    // MARK: - recordID ↔ sessionID 推导（pause/discard 按派生会话定位草稿）

    func testRecordIDResolvesToResumeSessionID() {
        let prefix = jifen.GameType.doudizhu.canonicalScoreboardIdentifier
        let uuid = UUID()
        XCTAssertEqual(
            ManualResumeSessionStore.sessionID(for: "\(prefix)_\(uuid.uuidString.lowercased())"),
            uuid
        )
        XCTAssertEqual(ManualResumeSessionStore.sessionID(for: uuid.uuidString), uuid)
        XCTAssertNil(ManualResumeSessionStore.sessionID(for: "shengji_no_uuid"))
    }

    // MARK: - 终场保存：free 按累计唯一领先；series 保留既有胜者

    func testDoudizhuFreeSaveSettlesUniqueLeader() {
        let ahead = cardRecord(.doudizhu, left: 9, right: 3)
        let settled = MatchEndSession.finalizedRecordForSave(ahead, early: true)
        XCTAssertFalse(settled.endedEarly)
        XCTAssertEqual(settled.winnerIdentity, .team(.team0))

        let trailing = cardRecord(.doudizhu, left: 3, right: 9)
        XCTAssertEqual(
            MatchEndSession.finalizedRecordForSave(trailing, early: true).winnerIdentity,
            .team(.team1)
        )

        let tied = cardRecord(.doudizhu, left: 5, right: 5)
        XCTAssertNil(MatchEndSession.finalizedRecordForSave(tied, early: true).winnerIdentity)
    }

    func testSeriesCardSaveKeepsExistingWinner() {
        let guandan = cardRecord(.guandan, left: 2, right: 1, winner: .team(.team1))
        let guandanResult = MatchEndSession.finalizedRecordForSave(guandan, early: true)
        XCTAssertFalse(guandanResult.endedEarly)
        XCTAssertEqual(guandanResult.winnerIdentity, .team(.team1))

        let shengji = cardRecord(.shengji, left: 1, right: 2, winner: .team(.team0))
        let shengjiResult = MatchEndSession.finalizedRecordForSave(shengji, early: true)
        XCTAssertFalse(shengjiResult.endedEarly)
        XCTAssertEqual(shengjiResult.winnerIdentity, .team(.team0))
    }

    // MARK: - 暂停 / 丢弃生命周期（牌板草稿按派生会话落盘）

    func testCardDraftPauseHidesFromHomeAndDiscardClears() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("match-end-cards-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let sessionID = UUID()
        let prefix = jifen.GameType.guandan.canonicalScoreboardIdentifier
        let recordID = "\(prefix)_\(sessionID.uuidString.lowercased())"
        let draft = cardRecord(.guandan, left: 3, right: 2, id: recordID, status: .draft)
        let state = ManualScoreboardResumeState(record: draft, scoreCoreGameType: .guandan)
        try ResumeSessionRepository.saveManualPayload(
            sessionId: sessionID,
            gameType: .guandan,
            startedAtEpochMilliseconds: 100_000,
            participants: [
                .init(id: TeamID.team0.rawValue, name: "红", role: "team"),
                .init(id: TeamID.team1.rawValue, name: "蓝", role: "team")
            ],
            scoreSummary: "3 : 2",
            payload: try JSONEncoder().encode(state),
            rootURL: root,
            updatedAtEpochMilliseconds: 101_000
        )
        XCTAssertTrue(MatchEndSession.hasProgress(sessionID: sessionID, rootURL: root))

        // 保存进度并退出：标记隐藏首页，快照仍可从记录页续赛。
        try await MatchEndSession.pause(sessionID: sessionID, rootURL: root)
        XCTAssertTrue(MatchEndSession.isHiddenFromHome(sessionID: sessionID, rootURL: root))
        XCTAssertNotNil(try ResumeDraftRecordLoader.load(recordID: recordID, rootURL: root))

        // 结束并丢弃：清除草稿，不生成正式记录。
        try await MatchEndSession.discard(sessionID: sessionID, rootURL: root)
        XCTAssertNil(try ResumeSessionRepository.loadEnvelope(sessionId: sessionID, rootURL: root))
        XCTAssertNil(try ResumeDraftRecordLoader.load(recordID: recordID, rootURL: root))
    }

    // MARK: - Helpers

    private func cardRecord(
        _ gameType: jifen.GameType,
        left: Int,
        right: Int,
        id: String = UUID().uuidString,
        winner: ScoreboardWinnerIdentity? = nil,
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
            actions: ["+1", "+1"],
            totalScoreChanges: 2,
            status: status
        )
    }
}
