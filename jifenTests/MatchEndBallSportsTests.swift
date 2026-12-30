import Foundation
import PersistenceCore
import RecordCore
import ScoreCore
import SessionCore
import XCTest
@testable import jifen

@MainActor
final class MatchEndBallSportsTests: XCTestCase {
    private func record(
        _ gameType: jifen.GameType,
        left: Int,
        right: Int,
        winner: ScoreboardWinnerIdentity? = .team(.team0)
    ) -> ScoreboardRecord {
        ScoreboardRecord(
            id: UUID().uuidString,
            gameType: gameType,
            startTime: Date(),
            endTime: Date(),
            duration: 60,
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: left,
            team2FinalScore: right,
            winner: winner?.legacyToken,
            winnerIdentity: winner,
            actions: ["1|score"],
            totalScoreChanges: 1,
            status: .finished
        )
    }

    /// 球拍/球类所有目标型项目：提前结束保留比分与流水、标记 endedEarly 且不判定胜者；自然完赛保留胜者。
    func testBallSportsEarlyFinishMarksEndedEarlyAndNaturalFinishKeepsWinner() {
        let targetTypes: [jifen.GameType] = [
            .badminton, .tennis, .pingpong, .pickleball, .volleyball,
            .airVolleyball, .beachVolleyball, .shuttlecock, .squash, .foosball,
            .football, .football5v5, .basketball, .threeBasketball, .archery, .boxing
        ]
        for gameType in targetTypes {
            XCTAssertEqual(MatchEndSession.kind(for: gameType), .target, "\(gameType)")
            let base = record(gameType, left: 5, right: 2)
            let early = MatchEndSession.finalizedRecordForSave(base, early: true)
            XCTAssertTrue(early.endedEarly, "\(gameType)")
            XCTAssertNil(early.winner, "\(gameType)")
            XCTAssertNil(early.winnerIdentity, "\(gameType)")
            XCTAssertNil(early.resolvedWinnerIdentity, "\(gameType)")
            XCTAssertEqual(early.team1FinalScore, 5, "\(gameType)")
            XCTAssertEqual(early.team2FinalScore, 2, "\(gameType)")
            XCTAssertEqual(early.actions, base.actions, "\(gameType)")

            let natural = MatchEndSession.finalizedRecordForSave(base, early: false)
            XCTAssertFalse(natural.endedEarly, "\(gameType)")
            XCTAssertEqual(natural.resolvedWinnerIdentity, .team(.team0), "\(gameType)")
            XCTAssertEqual(natural.resolvedWinnerName, "A", "\(gameType)")
        }
    }

    /// 训练类型沿用既有结算，不写 endedEarly 也不清胜者。
    func testShotTrainingKeepsExistingSettlement() {
        XCTAssertEqual(MatchEndSession.kind(for: .basketballTraining), .training)
        let base = record(.basketballTraining, left: 3, right: 7)
        let finished = MatchEndSession.finalizedRecordForSave(base, early: true)
        XCTAssertFalse(finished.endedEarly)
        XCTAssertEqual(finished.winnerIdentity, .team(.team0))
    }

    /// 足球 hasProgress：无操作、无计时变化时为 false，计分后为 true。
    func testFootballHasProgressTracksScore() {
        let viewModel = FootballViewModel()
        XCTAssertFalse(viewModel.hasMatchProgress)
        viewModel.addScore(isLeft: true, points: 1)
        XCTAssertNotNil(viewModel.pendingEntry)
        if let entry = viewModel.pendingEntry { viewModel.submit(entry, event: .init(kind: .goal)) }
        XCTAssertTrue(viewModel.hasMatchProgress)
    }

    /// 足球提前结束标记：requestEarlyFinish / clearEarlyFinishRequest / reset 正确切换与复位。
    func testFootballEarlyFinishRequestStateAndReset() {
        let viewModel = FootballViewModel()
        XCTAssertFalse(viewModel.earlyFinishRequested)
        viewModel.addScore(isLeft: true, points: 2)
        viewModel.requestEarlyFinish()
        XCTAssertTrue(viewModel.earlyFinishRequested)
        XCTAssertTrue(viewModel.hasMatchProgress)

        viewModel.clearEarlyFinishRequest()
        XCTAssertFalse(viewModel.earlyFinishRequested)

        viewModel.requestEarlyFinish()
        XCTAssertTrue(viewModel.earlyFinishRequested)
        viewModel.reset()
        XCTAssertFalse(viewModel.earlyFinishRequested)
        XCTAssertFalse(viewModel.hasMatchProgress)
    }
}