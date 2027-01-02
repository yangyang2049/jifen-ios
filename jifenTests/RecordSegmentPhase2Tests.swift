import XCTest
import RecordCore
import enum ScoreCore.TennisMatchIntent
import struct ScoreCore.TennisMatchReducer
import struct ScoreCore.TennisMatchState
import SwiftUI
@testable import jifen

/// 第二批小分（射箭、软式网球、斯诺克、黑八）的投影用例。
/// 只验证详情/分享共用的 `RecordSegmentScore.completed` 归一化结果，不依赖 UI。
final class RecordSegmentPhase2Tests: XCTestCase {

    // MARK: - 射箭

    func testRegulationSweepShowsRingTotalsAndHighlightsEachSet() {
        let record = archeryRecord(actions: [
            archerySet(number: 1, left: 29, right: 27, leftSets: 2, rightSets: 0, winner: .team1),
            archerySet(number: 2, left: 28, right: 25, leftSets: 4, rightSets: 0, winner: .team1),
            archerySet(number: 3, left: 26, right: 23, leftSets: 6, rightSets: 0, winner: .team1)
        ])

        let scores = RecordSegmentScore.completed(in: record, unit: .archerySet)

        XCTAssertEqual(scores.map { [$0.left, $0.right] }, [[29, 27], [28, 25], [26, 23]])
        XCTAssertEqual(scores.map(\.winner), [.team1, .team1, .team1])
    }

    func testLegacyRallySetUsesTheWinningPointAndPrefersAnExplicitBoundary() {
        let points: [DetailedScoreAction] = [
            .init(type: .scoreChanged, team: .team1, scores: [20, 15], setScores: [0, 0], scoreChange: 1),
            .init(type: .scoreChanged, team: .team1, scores: [0, 0], setScores: [1, 0], scoreChange: 1)
        ]
        let inferred = RecordSegmentScore.completed(in: record(.badminton, actions: points), unit: .game)
        XCTAssertEqual(inferred.map { [$0.left, $0.right] }, [[21, 15]])
        let explicit = DetailedScoreAction(type: .setFinished, team: .team1, scores: [22, 16], setNumber: 1)
        let finished = RecordSegmentScore.completed(in: record(.badminton, actions: points + [explicit]), unit: .game)
        XCTAssertEqual(finished.map { [$0.left, $0.right] }, [[22, 16]])
    }

    func testTiedRegulationSetKeepsBothValuesAndHighlightsNobody() {
        let record = archeryRecord(actions: [
            archerySet(number: 1, left: 28, right: 28, leftSets: 1, rightSets: 1, winner: nil)
        ])

        let scores = RecordSegmentScore.completed(in: record, unit: .archerySet)

        XCTAssertEqual(scores.map { [$0.left, $0.right] }, [[28, 28]])
        XCTAssertNil(scores[0].winner)
    }

    func testRealZeroZeroSetIsKept() {
        let record = archeryRecord(actions: [
            archerySet(number: 1, left: 0, right: 0, leftSets: 1, rightSets: 1, winner: nil)
        ])

        let scores = RecordSegmentScore.completed(in: record, unit: .archerySet)

        XCTAssertEqual(scores.map { [$0.left, $0.right] }, [[0, 0]])
        XCTAssertNil(scores[0].winner)
    }

    func testClearedRingTotalsFallBackToTheRecordedSetReadySum() {
        // 公共投影可能在状态清零后取值：setFinished 记成 0:0，但同局 setReady 有真实环数。
        let record = archeryRecord(actions: [
            .init(type: .stateChanged, epochMilliseconds: 1_000, scores: [27, 26], setScores: [2, 0],
                  setNumber: 1, operationCode: "archery_set_ready"),
            .init(type: .setFinished, epochMilliseconds: 1_100, team: .team1, scores: [0, 0],
                  setScores: [2, 0], setNumber: 1, winner: .team1, operationCode: "archery_set_completed")
        ])

        let scores = RecordSegmentScore.completed(in: record, unit: .archerySet)

        XCTAssertEqual(scores.map { [$0.left, $0.right] }, [[27, 26]])
        XCTAssertEqual(scores[0].winner, .team1)
    }

    func testShootOffColumnAppearsOnlyAfterFiveCompletedRegulationSets() {
        let record = archeryRecord(actions: fiveTiedSets() + [
            shootOffAction(number: 6, left: 10, right: 10, leftSets: 6, rightSets: 5, winner: .team1)
        ])

        let scores = RecordSegmentScore.completed(in: record, unit: .archerySet)
        let shootOff = RecordSegmentScore.archeryShootOff(in: record)

        XCTAssertEqual(scores.count, 5)
        XCTAssertEqual(shootOff?.left, 10)
        XCTAssertEqual(shootOff?.right, 10)
        XCTAssertEqual(shootOff?.winner, .team1, "同环只有明确记录的更近靶心判胜才高亮")
    }

    func testShootOffWithoutClosestWinnerStaysUnhighlighted() {
        let record = archeryRecord(actions: fiveTiedSets() + [
            shootOffAction(number: 6, left: 10, right: 10, leftSets: 6, rightSets: 5, winner: nil)
        ])

        let shootOff = RecordSegmentScore.archeryShootOff(in: record)

        XCTAssertEqual(shootOff?.left, 10)
        XCTAssertEqual(shootOff?.right, 10)
        XCTAssertNil(shootOff?.winner, "禁止从最终比赛赢家推断同环决胜")
    }

    func testShootOffTenNineGoesToTheRecordedWinner() {
        let record = archeryRecord(actions: fiveTiedSets() + [
            shootOffAction(number: 6, left: 9, right: 10, leftSets: 5, rightSets: 6, winner: .team2)
        ])

        let shootOff = RecordSegmentScore.archeryShootOff(in: record)

        XCTAssertEqual(shootOff?.left, 9)
        XCTAssertEqual(shootOff?.right, 10)
        XCTAssertEqual(shootOff?.winner, .team2)
    }

    func testRepeatedShootOffAddsNoExtraColumn() {
        // 多轮重射只有最后一次判胜的 setFinished，序号间隔本身不算一局。
        let record = archeryRecord(actions: fiveTiedSets() + [
            .init(type: .stateChanged, epochMilliseconds: 5_100, scores: [0, 0], setScores: [5, 5],
                  setNumber: 6, operationCode: "archery_repeat_shoot_off"),
            shootOffAction(number: 6, left: 10, right: 9, leftSets: 6, rightSets: 5, winner: .team1)
        ])

        let scores = RecordSegmentScore.completed(in: record, unit: .archerySet)
        let shootOff = RecordSegmentScore.archeryShootOff(in: record)

        XCTAssertEqual(scores.count, 5)
        XCTAssertEqual(shootOff?.left, 10)
        XCTAssertEqual(shootOff?.right, 9)
    }

    func testHalfFinishedSetProducesNoSegment() {
        let record = archeryRecord(actions: [
            .init(type: .scoreChanged, epochMilliseconds: 1_000, team: .team1, scores: [9, 0],
                  setScores: [0, 0], setNumber: 1, operationCode: "archery_arrow")
        ])

        XCTAssertTrue(RecordSegmentScore.completed(in: record, unit: .archerySet).isEmpty)
        XCTAssertNil(RecordSegmentScore.archeryShootOff(in: record))
    }

    func testResetDropsEarlierSegments() {
        let record = archeryRecord(actions: [
            archerySet(number: 1, left: 29, right: 27, leftSets: 2, rightSets: 0, winner: .team1),
            .init(type: .reset, epochMilliseconds: 2_000, scores: [0, 0], operationCode: "reset")
        ])

        XCTAssertTrue(RecordSegmentScore.completed(in: record, unit: .archerySet).isEmpty)
    }

    // MARK: - 软式网球

    func testSoftTennisProjectorCapturesFinalGameBeforeReset() throws {
        var state = TennisMatchState(leftName: "A", rightName: "B", rules: .init(familyProfile: .softTennis))
        state.leftGames = 3
        state.rightGames = 3
        state.leftPoints = 6
        state.rightPoints = 5
        let intent = TennisMatchIntent.pointWon(.left)
        let result = TennisMatchReducer().reduce(state: state, intent: intent, at: 1_000)
        XCTAssertEqual(result.state.leftPoints, 0)
        let actions = ScoreActionProjector.tennis(intent: intent, events: result.events, state: result.state, timestamp: Date())
        let end = try XCTUnwrap(actions.first { $0.operationCode == "soft_tennis_game_end" })
        XCTAssertEqual(end.gameNumber, 7)
        XCTAssertEqual(end.scores, [7, 5])
    }

    @MainActor
    func testShootOffAndLongRecordRenderAtShareWidth() {
        let decided = RecordSegmentScore(number: 6, left: 10, right: 10, winner: .team1)
        let archery = RecordSegmentOverview(scores: [], unit: .archerySet, team1: "甲", team2: "乙",
                                            isShare: true, shootOff: decided)
        XCTAssertNotNil(ImageRenderer(content: archery.frame(width: 272)).uiImage)
        let frames = (1...11).map { RecordSegmentScore(number: $0, left: 102, right: 95) }
        let snooker = RecordSegmentOverview(scores: frames, unit: .snookerFrame, team1: "甲", team2: "乙",
                                             isShare: true, shootOff: nil)
        XCTAssertNotNil(ImageRenderer(content: snooker.frame(width: 272)).uiImage)
    }

    func testSoftTennisUsesTheGameEndSnapshotNotCumulativeGames() {
        let record = record(.softTennis, actions: [
            gameCompleted(1_000, left: 5, right: 3, winner: .team1),
            gameCompleted(2_000, left: 4, right: 1, winner: .team1),
            gameCompleted(3_000, left: 7, right: 5, winner: .team1)
        ])

        let scores = RecordSegmentScore.completed(in: record, unit: .softTennisGame)

        XCTAssertEqual(scores.map { [$0.left, $0.right] }, [[5, 3], [4, 1], [7, 5]])
        XCTAssertEqual(scores.map(\.winner), [.team1, .team1, .team1])
    }

    func testSoftTennisIgnoresCumulativeWinTotalsWithoutSnapshots() {
        // 旧记录只有每局后的累计赢局 1:0、1:1，不能反推局末实际分。
        let record = record(.softTennis, actions: [
            .init(type: .stateChanged, epochMilliseconds: 1_000, scores: [1, 0], operationCode: "game_completed"),
            .init(type: .stateChanged, epochMilliseconds: 2_000, scores: [1, 1], operationCode: "game_completed"),
            .init(type: .roundFinished, epochMilliseconds: 3_000, scores: [5, 4], gameNumber: 9,
                  operationCode: "tiebreak_completed")
        ])

        XCTAssertTrue(RecordSegmentScore.completed(in: record, unit: .softTennisGame).isEmpty)
    }

    // MARK: - 斯诺克

    func testSnookerFrameKeepsTableScoreAndExplicitSettlementWinner() {
        // 甲 42:55，乙认输 → 保留原分并高亮甲。
        let record = record(.snooker, actions: [
            .init(type: .setFinished, epochMilliseconds: 1_000, team: .team1, scores: [42, 55],
                  setScores: [1, 0], roundNumber: 1, winner: .team1, operationCode: "snooker_settle_frame")
        ])

        let scores = RecordSegmentScore.completed(in: record, unit: .snookerFrame)

        XCTAssertEqual(scores.map { [$0.left, $0.right] }, [[42, 55]])
        XCTAssertEqual(scores[0].winner, .team1)
    }

    func testSnookerKeepsThreeDigitScores() {
        let record = record(.snooker, actions: [
            .init(type: .setFinished, epochMilliseconds: 1_000, scores: [102, 95],
                  setScores: [1, 0], roundNumber: 1, winner: .team1, operationCode: "snooker_auto_settle_frame")
        ])

        let scores = RecordSegmentScore.completed(in: record, unit: .snookerFrame)

        XCTAssertEqual(scores.map { [$0.left, $0.right] }, [[102, 95]])
    }

    // MARK: - 黑八

    func testEightBallShowsOnlyCompletedRacksInOrder() {
        // 甲让 2 局，实际进行三局：乙、甲、乙。累计胜局不能画进某一局。
        let record = record(.eightBall, actions: [
            rack(1_000, winner: .team2),
            rack(2_000, winner: .team1),
            rack(3_000, winner: .team2),
            .init(type: .stateChanged, epochMilliseconds: 4_000, scores: [3, 5], operationCode: "eight_ball_admin_adjust")
        ])

        let scores = RecordSegmentScore.completed(in: record, unit: .eightBallRack)

        XCTAssertEqual(scores.map(\.winner), [.team2, .team1, .team2])
        XCTAssertTrue(scores.allSatisfy(\.winnerOnly))
    }

    func testEightBallIgnoresPotEventsAndUnfinishedRacks() {
        let record = record(.eightBall, actions: [
            .init(type: .scoreChanged, epochMilliseconds: 1_000, team: .team1, scores: [1, 0],
                  roundNumber: 1, scoreChange: 1, operationCode: "eight_ball_pot_8")
        ])

        XCTAssertTrue(RecordSegmentScore.completed(in: record, unit: .eightBallRack).isEmpty)
    }

    // MARK: - Helpers

    private func record(_ gameType: GameType, actions: [DetailedScoreAction]) -> ScoreboardRecord {
        var record = ScoreboardRecord(
            id: "phase2-\(gameType.rawValue)",
            gameType: gameType,
            startTime: Date(timeIntervalSince1970: 1_700_000_000),
            endTime: Date(timeIntervalSince1970: 1_700_000_600),
            duration: 600,
            team1Name: "甲",
            team2Name: "乙",
            team1FinalScore: 0,
            team2FinalScore: 0,
            actions: [],
            totalScoreChanges: actions.count
        )
        record.detailedActions = actions
        return record
    }

    private func archeryRecord(actions: [DetailedScoreAction]) -> ScoreboardRecord {
        record(.archery, actions: actions)
    }

    private func archerySet(
        number: Int, left: Int, right: Int, leftSets: Int, rightSets: Int, winner: RecordTeam?
    ) -> DetailedScoreAction {
        .init(type: .setFinished, epochMilliseconds: Int64(number * 1_000), team: winner, scores: [left, right],
              setScores: [leftSets, rightSets], setNumber: number, winner: winner,
              operationCode: "archery_set_completed")
    }

    private func shootOffAction(
        number: Int, left: Int, right: Int, leftSets: Int, rightSets: Int, winner: RecordTeam?
    ) -> DetailedScoreAction {
        .init(type: .setFinished, epochMilliseconds: Int64(number * 1_000), team: winner, scores: [left, right],
              setScores: [leftSets, rightSets], setNumber: number, winner: winner,
              operationCode: "archery_set_completed")
    }

    /// 五个常规局：双方交替各得 2 局分与一次同环各得 1 分，最终 5:5。
    private func fiveTiedSets() -> [DetailedScoreAction] {
        [
            archerySet(number: 1, left: 29, right: 27, leftSets: 2, rightSets: 0, winner: .team1),
            archerySet(number: 2, left: 26, right: 28, leftSets: 2, rightSets: 2, winner: .team2),
            archerySet(number: 3, left: 28, right: 28, leftSets: 3, rightSets: 3, winner: nil),
            archerySet(number: 4, left: 29, right: 25, leftSets: 5, rightSets: 3, winner: .team1),
            archerySet(number: 5, left: 27, right: 29, leftSets: 5, rightSets: 5, winner: .team2)
        ]
    }

    private func gameCompleted(_ ms: Int64, left: Int, right: Int, winner: RecordTeam) -> DetailedScoreAction {
        .init(type: .stateChanged, epochMilliseconds: ms, team: winner, scores: [left, right],
              gameNumber: Int(ms / 1_000), operationCode: "soft_tennis_game_end")
    }

    private func rack(_ ms: Int64, winner: RecordTeam) -> DetailedScoreAction {
        .init(type: .scoreChanged, epochMilliseconds: ms, team: winner, scores: [0, 0],
              scoreChange: 1, operationCode: "eight_ball_rack")
    }

    // MARK: - B4 顶卡比分缩放与列宽纯函数

    func testSegmentNameWidthMatchesColumnTiers() {
        XCTAssertEqual(RecordDetailLayoutHelper.segmentNameWidth(columns: 1), 0.44, accuracy: 0.001)
        XCTAssertEqual(RecordDetailLayoutHelper.segmentNameWidth(columns: 3), 0.44, accuracy: 0.001)
        XCTAssertEqual(RecordDetailLayoutHelper.segmentNameWidth(columns: 4), 0.40, accuracy: 0.001)
        XCTAssertEqual(RecordDetailLayoutHelper.segmentNameWidth(columns: 5), 0.35, accuracy: 0.001)
        XCTAssertEqual(RecordDetailLayoutHelper.segmentNameWidth(columns: 6), 0.30, accuracy: 0.001)
        XCTAssertEqual(RecordDetailLayoutHelper.segmentNameWidth(columns: 7), 0.27, accuracy: 0.001)
        XCTAssertEqual(RecordDetailLayoutHelper.segmentNameWidth(columns: 10), 0.27, accuracy: 0.001)
    }

    func testFitRecordScoresHandlesNormalShrinkStackedAndSingleCount() {
        // Single item never divides by zero
        let single = RecordDetailLayoutHelper.fitRecordScores(
            availableWidth: 200, count: 1, dash: false, preferred: 42, widestMeasured: 60
        )
        XCTAssertEqual(single.fontSize, 42)
        XCTAssertEqual(single.gap, 0)
        XCTAssertFalse(single.stacked)

        // Wide enough: keeps preferred font size and initial gap
        let wide = RecordDetailLayoutHelper.fitRecordScores(
            availableWidth: 320, count: 2, dash: true, preferred: 42, widestMeasured: 80
        )
        XCTAssertEqual(wide.fontSize, 42)
        XCTAssertEqual(wide.gap, 40)
        XCTAssertFalse(wide.stacked)

        // Medium width: shrinks uniformly without stacking
        let medium = RecordDetailLayoutHelper.fitRecordScores(
            availableWidth: 220, count: 2, dash: true, preferred: 42, widestMeasured: 130
        )
        XCTAssertLessThan(medium.fontSize, 42)
        XCTAssertGreaterThanOrEqual(medium.fontSize, 20)
        XCTAssertEqual(medium.gap, 14)
        XCTAssertFalse(medium.stacked)

        // Ultra-narrow dash pair: fitted < 20 triggers stacked layout
        let narrow = RecordDetailLayoutHelper.fitRecordScores(
            availableWidth: 160, count: 2, dash: true, preferred: 42, widestMeasured: 180
        )
        XCTAssertLessThan(narrow.fontSize, 20)
        XCTAssertGreaterThanOrEqual(narrow.fontSize, 12)
        XCTAssertTrue(narrow.stacked)
    }

    // MARK: - D 趋势图纵轴留白与横轴刻度

    func testTrendChartYPositionAppliesVerticalInsetAndClampsBounds() {
        XCTAssertEqual(
            ScoreboardTrendChartGeometry.yPosition(score: 10, maxScore: 10, plotHeight: 100),
            8,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ScoreboardTrendChartGeometry.yPosition(score: 0, maxScore: 10, plotHeight: 100),
            92,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ScoreboardTrendChartGeometry.yPosition(score: 5, maxScore: 10, plotHeight: 100),
            50,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ScoreboardTrendChartGeometry.yPosition(score: 0, maxScore: 0, plotHeight: 100),
            92,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ScoreboardTrendChartGeometry.yPosition(score: 99, maxScore: 10, plotHeight: 100),
            8,
            accuracy: 0.001
        )
    }

    func testTrendChartXAxisLabelIndicesCoverEndpointsWithoutDuplicates() {
        XCTAssertEqual(ScoreboardTrendChartGeometry.xAxisLabelIndices(pointCount: 0), [])
        XCTAssertEqual(ScoreboardTrendChartGeometry.xAxisLabelIndices(pointCount: 1), [])
        XCTAssertEqual(ScoreboardTrendChartGeometry.xAxisLabelIndices(pointCount: 4), [0, 1, 2, 3])
        XCTAssertEqual(ScoreboardTrendChartGeometry.xAxisLabelIndices(pointCount: 21), [0, 5, 10, 15, 20])
        let medium = ScoreboardTrendChartGeometry.xAxisLabelIndices(pointCount: 10)
        XCTAssertEqual(medium.first, 0)
        XCTAssertEqual(medium.last, 9)
        XCTAssertEqual(medium, Array(Set(medium)).sorted())
    }
}
