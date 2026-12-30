import CoreGraphics
import Foundation
import LinkCore
import ScoreCore
import XCTest
@testable import jifenWatch_Watch_App

final class WatchTennisAndTrainingGuardTests: XCTestCase {
    // MARK: - 网球提前结束与战绩展示口径

    func testTennisResultScoresAndScoreLineFollowSetGamePointHierarchy() {
        let regularRules = TennisRuleSet(maxSets: 3, gamesPerSet: 6, autoChangeSides: false)
        let binding = WatchBoardBindings.tennis(gameType: .tennis, isDoubles: false)

        // 1) 已有已赢盘数：优先显示盘数
        var withSets = TennisMatchState(leftName: "甲", rightName: "乙", rules: regularRules)
        withSets.leftSets = 1
        withSets.rightSets = 0
        withSets.leftGames = 2
        withSets.rightGames = 4
        withSets.leftPoints = 3
        withSets.rightPoints = 1
        let setsResult = WatchBoardBindings.tennisResultScores(for: withSets)
        XCTAssertEqual(setsResult.left, 1)
        XCTAssertEqual(setsResult.right, 0)
        XCTAssertEqual(WatchBoardBindings.tennisScoreLine(for: withSets), "1 - 0")
        XCTAssertEqual(binding.scoreLine(withSets), "1 - 0")

        // 2) 未完成一盘但有完整局：显示局数
        var withGames = TennisMatchState(leftName: "甲", rightName: "乙", rules: regularRules)
        withGames.leftGames = 3
        withGames.rightGames = 1
        withGames.leftPoints = 1
        withGames.rightPoints = 2
        let gamesResult = WatchBoardBindings.tennisResultScores(for: withGames)
        XCTAssertEqual(gamesResult.left, 3)
        XCTAssertEqual(gamesResult.right, 1)
        XCTAssertEqual(WatchBoardBindings.tennisScoreLine(for: withGames), "3 - 1")
        XCTAssertEqual(binding.scoreLine(withGames), "3 - 1")

        // 3) 无完整局：回退当前小分
        var withPointsOnly = TennisMatchState(leftName: "甲", rightName: "乙", rules: regularRules)
        withPointsOnly.leftPoints = 3
        withPointsOnly.rightPoints = 2
        let pointsResult = WatchBoardBindings.tennisResultScores(for: withPointsOnly)
        XCTAssertEqual(pointsResult.left, 3)
        XCTAssertEqual(pointsResult.right, 2)
        XCTAssertEqual(WatchBoardBindings.tennisScoreLine(for: withPointsOnly), "40 : 30")
        XCTAssertEqual(binding.scoreLine(withPointsOnly), "40 : 30")

        // 4) 全 0 提前结束：显示 0:0
        let empty = TennisMatchState(leftName: "甲", rightName: "乙", rules: regularRules)
        let emptyResult = WatchBoardBindings.tennisResultScores(for: empty)
        XCTAssertEqual(emptyResult.left, 0)
        XCTAssertEqual(emptyResult.right, 0)
        XCTAssertEqual(WatchBoardBindings.tennisScoreLine(for: empty), "0 : 0")

        // 5) 抢七单局：始终按小分
        var tiebreak = TennisMatchState(
            leftName: "甲",
            rightName: "乙",
            rules: TennisRuleSet(setScoringMode: .tiebreakOnly, autoChangeSides: false)
        )
        tiebreak.leftSets = 1
        tiebreak.leftGames = 2
        tiebreak.leftPoints = 6
        tiebreak.rightPoints = 4
        let tbResult = WatchBoardBindings.tennisResultScores(for: tiebreak)
        XCTAssertEqual(tbResult.left, 6)
        XCTAssertEqual(tbResult.right, 4)
        XCTAssertEqual(WatchBoardBindings.tennisScoreLine(for: tiebreak), "6 : 4")
        XCTAssertEqual(binding.scoreLine(tiebreak), "6 : 4")
    }

    func testWatchTennisRecordSummaryDisplaysSetGamePointAndTiebreak() throws {
        let regularRules = TennisRuleSet(maxSets: 3, gamesPerSet: 6, autoChangeSides: false)
        let start = Date(timeIntervalSince1970: 1_750_000_000)
        let end = start.addingTimeInterval(300)

        // 有已赢盘数 -> 战绩展示盘数
        var withSets = TennisMatchState(leftName: "甲", rightName: "乙", rules: regularRules)
        withSets.leftSets = 1
        withSets.rightSets = 0
        withSets.leftGames = 2
        withSets.rightGames = 4
        let setsRecord = try XCTUnwrap(WatchScoreboardRecord(
            localSnapshot: .tennis(withSets),
            gameType: .tennis,
            id: "tennis-sets",
            startTime: start,
            endTime: end,
            detailedActions: [],
            totalScoreChanges: 10
        ))
        XCTAssertFalse(setsRecord.usesPointScoreForDisplay)
        XCTAssertEqual(WatchScoreboardRecordSummary(from: setsRecord).listDisplayText, "甲 1 - 0 乙")

        // 未完成一盘有局数 -> 战绩展示局数而非小分
        var withGames = TennisMatchState(leftName: "甲", rightName: "乙", rules: regularRules)
        withGames.leftGames = 3
        withGames.rightGames = 1
        withGames.leftPoints = 0
        withGames.rightPoints = 2
        let gamesRecord = try XCTUnwrap(WatchScoreboardRecord(
            localSnapshot: .tennis(withGames),
            gameType: .tennis,
            id: "tennis-games",
            startTime: start,
            endTime: end,
            detailedActions: [],
            totalScoreChanges: 8
        ))
        XCTAssertTrue(gamesRecord.usesPointScoreForDisplay)
        XCTAssertEqual(gamesRecord.team1FinalScore, 3)
        XCTAssertEqual(gamesRecord.team2FinalScore, 1)
        XCTAssertEqual(WatchScoreboardRecordSummary(from: gamesRecord).listDisplayText, "甲 3 - 1 乙")

        // 无完整局 -> 战绩展示当前小分
        var withPoints = TennisMatchState(leftName: "甲", rightName: "乙", rules: regularRules)
        withPoints.leftPoints = 3
        withPoints.rightPoints = 2
        let pointsRecord = try XCTUnwrap(WatchScoreboardRecord(
            localSnapshot: .tennis(withPoints),
            gameType: .tennis,
            id: "tennis-points",
            startTime: start,
            endTime: end,
            detailedActions: [],
            totalScoreChanges: 5
        ))
        XCTAssertTrue(pointsRecord.usesPointScoreForDisplay)
        XCTAssertEqual(pointsRecord.team1FinalScore, 3)
        XCTAssertEqual(pointsRecord.team2FinalScore, 2)
        XCTAssertEqual(WatchScoreboardRecordSummary(from: pointsRecord).listDisplayText, "甲 40 - 30 乙")

        // 抢七单局 -> 战绩始终展示小分且 canonical 盘分为 nil
        var tiebreak = TennisMatchState(
            leftName: "甲",
            rightName: "乙",
            rules: TennisRuleSet(setScoringMode: .tiebreakOnly, autoChangeSides: false)
        )
        tiebreak.leftPoints = 6
        tiebreak.rightPoints = 4
        let tiebreakRecord = try XCTUnwrap(WatchScoreboardRecord(
            localSnapshot: .tennis(tiebreak),
            gameType: .tennis,
            id: "tennis-tb",
            startTime: start,
            endTime: end,
            detailedActions: [],
            totalScoreChanges: 10
        ))
        XCTAssertTrue(tiebreakRecord.usesPointScoreForDisplay)
        XCTAssertNil(tiebreakRecord.canonical.team1SetScore)
        XCTAssertNil(tiebreakRecord.canonical.team2SetScore)
        XCTAssertEqual(WatchScoreboardRecordSummary(from: tiebreakRecord).listDisplayText, "甲 6 - 4 乙")
    }

    // MARK: - 投篮训练下滑防误触边界

    func testGestureGuardDefaultsKeepOtherSportsUnchanged() {
        XCTAssertEqual(
            WatchScoreboardGestureGuard.dragMinimumDistance(suppressionThreshold: nil),
            WatchScoreboardGestureGuard.defaultDragMinimumDistance
        )
        XCTAssertFalse(
            WatchScoreboardGestureGuard.shouldSuppressAfterDrag(
                translation: CGSize(width: 0, height: 60),
                threshold: nil
            )
        )
        XCTAssertTrue(
            WatchScoreboardGestureGuard.shouldAllowLongPress(
                enabled: true,
                isDragSuppressing: false
            )
        )
        XCTAssertFalse(
            WatchScoreboardGestureGuard.shouldAllowLongPress(
                enabled: false,
                isDragSuppressing: false
            )
        )
    }

    func testBasketballTrainingGestureGuardBoundaries() {
        let threshold = WatchScoreboardGestureGuard.basketballTrainingDragSuppressionThreshold
        XCTAssertEqual(threshold, 25)
        XCTAssertEqual(
            WatchScoreboardGestureGuard.dragMinimumDistance(suppressionThreshold: threshold),
            25
        )

        // < 25pt：允许正常点击与长按，不触发撤销
        for translation in [
            CGSize(width: 0, height: 0),
            CGSize(width: 0, height: 24.9),
            CGSize(width: 17, height: 17) // hypot ≈ 24.04
        ] {
            XCTAssertFalse(
                WatchScoreboardGestureGuard.shouldSuppressAfterDrag(
                    translation: translation,
                    threshold: threshold
                )
            )
            XCTAssertEqual(
                WatchScoreboardGestureGuard.resolveDragAction(translation: translation),
                .none
            )
        }

        // == 25pt（含斜向 15/20）：立即拦截误点与长按菜单，但未到原撤销阈值(>40)不触发撤销
        for translation in [
            CGSize(width: 0, height: 25),
            CGSize(width: 25, height: 0),
            CGSize(width: 15, height: 20)
        ] {
            XCTAssertTrue(
                WatchScoreboardGestureGuard.shouldSuppressAfterDrag(
                    translation: translation,
                    threshold: threshold
                )
            )
            XCTAssertFalse(
                WatchScoreboardGestureGuard.shouldAllowLongPress(
                    enabled: true,
                    isDragSuppressing: true
                )
            )
            XCTAssertEqual(
                WatchScoreboardGestureGuard.resolveDragAction(translation: translation),
                .none
            )
        }

        // 25pt...40pt 区间（含 40pt 边界）：拦截误点与长按，保留原 dy > 40 撤销阈值
        XCTAssertTrue(
            WatchScoreboardGestureGuard.shouldSuppressAfterDrag(
                translation: CGSize(width: 0, height: 40),
                threshold: threshold
            )
        )
        XCTAssertEqual(
            WatchScoreboardGestureGuard.resolveDragAction(translation: CGSize(width: 0, height: 40)),
            .none
        )

        // > 40pt：触发撤销并保持防误触
        XCTAssertTrue(
            WatchScoreboardGestureGuard.shouldSuppressAfterDrag(
                translation: CGSize(width: 0, height: 40.1),
                threshold: threshold
            )
        )
        XCTAssertEqual(
            WatchScoreboardGestureGuard.resolveDragAction(translation: CGSize(width: 0, height: 40.1)),
            .undo
        )

        // 右滑退出原阈值：dx > 55 && abs(dy) < 50
        XCTAssertEqual(
            WatchScoreboardGestureGuard.resolveDragAction(translation: CGSize(width: 55, height: 0)),
            .none
        )
        XCTAssertEqual(
            WatchScoreboardGestureGuard.resolveDragAction(translation: CGSize(width: 56, height: 49)),
            .exit
        )
        XCTAssertEqual(
            WatchScoreboardGestureGuard.resolveDragAction(translation: CGSize(width: 56, height: 50)),
            .undo
        )
    }
}
