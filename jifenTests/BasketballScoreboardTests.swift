import ScoreCore
import SwiftUI
import XCTest
@testable import jifen

@MainActor
final class BasketballScoreboardTests: XCTestCase {
    func testScreenOrderAndStyleFollowExchangeWhileCorrectionsTargetLogicalTeams() throws {
        let state = BasketballMatchState(
            leftName: "A", rightName: "B", gameMode: .fiveVFive,
            leftScore: 4, rightScore: 12, leftFouls: 1, rightFouls: 3, sidesSwapped: true
        )
        let draft = BasketballEditDraft(state)
        XCTAssertEqual(draft.left.name, "B")
        XCTAssertEqual(draft.left.styleSlot, .sideRight)
        XCTAssertEqual(draft.right.styleSlot, .sideLeft)
        XCTAssertTrue(try draft.corrections(to: state).isEmpty)
        draft.left.name = "  West\n"
        draft.left.score += 2
        draft.left.fouls -= 2
        draft.left.timeouts -= 1
        draft.right.name = "  "
        draft.right.score -= 1
        draft.right.fouls += 1
        let edits = try draft.corrections(to: state)
        XCTAssertEqual(edits, [
            .rename(side: .right, name: "West"),
            .adjustScore(side: .right, delta: 2),
            .removeFoul(side: .right), .removeFoul(side: .right),
            .adjustTimeout(side: .right, delta: -1),
            .adjustScore(side: .left, delta: -1),
            .addFoul(side: .left)
        ])
        let result = apply(edits, to: state)
        XCTAssertEqual(result.rightScore, 14)
        XCTAssertEqual(result.rightTimeouts, 1)
        XCTAssertEqual(result.leftName, "A")
        XCTAssertEqual(result.leftFouls, 2)
        XCTAssertTrue(try draft.corrections(to: result).isEmpty)
    }

    func testThreeOnThreeWinningEditAlsoSavesOtherCorrectionsInRegulationAndOvertime() throws {
        for overtime in [false, true] {
            let state = BasketballMatchState(
                leftName: "A", rightName: "B", gameMode: .threeXThree,
                leftScore: overtime ? 11 : 20, rightScore: 10,
                isOvertime: overtime, overtimeStartScore: overtime ? 10 : 0
            )
            let draft = BasketballEditDraft(state)
            draft.left.score += 1
            draft.left.fouls = 2
            draft.right.score += 1
            draft.right.name = "West"
            draft.right.timeouts = 0
            let result = apply(try draft.corrections(to: state), to: state)
            XCTAssertTrue(result.finished)
            XCTAssertEqual(result.leftScore, overtime ? 12 : 21)
            XCTAssertEqual(result.rightScore, 11)
            XCTAssertEqual(result.leftFouls, 2)
            XCTAssertEqual(result.rightName, "West")
            XCTAssertEqual(result.rightTimeouts, 0)
        }
    }

    func testCorrectionsPreserveClocksAndRejectChangesDuringTimeoutOrAfterFinish() throws {
        let state = BasketballMatchState(
            leftName: "A", rightName: "B", gameMode: .fiveVFive,
            gameTimeSeconds: 33, shotTimeSeconds: 7, gameRunning: true, shotRunning: true
        )
        let draft = BasketballEditDraft(state)
        draft.right.fouls = 2
        draft.left.score = 1
        draft.left.timeouts = 0
        let result = apply(try draft.corrections(to: state), to: state)
        XCTAssertEqual(result.gameTimeMs, state.gameTimeMs)
        XCTAssertEqual(result.shotTimeMs, state.shotTimeMs)
        XCTAssertTrue(result.gameRunning && result.shotRunning)
        XCTAssertTrue(try draft.corrections(to: BasketballMatchEngine.useTeamTimeout(state, side: .left)).isEmpty)
        XCTAssertTrue(try draft.corrections(to: BasketballMatchEngine.finish(state)).isEmpty)
    }

    func testTwoWinningScoresRequireCorrectionWithoutLosingDraft() throws {
        for overtime in [false, true] {
            for swapped in [false, true] {
                let state = BasketballMatchState(
                    leftName: "A", rightName: "B", gameMode: .threeXThree, leftScore: 19, rightScore: 19,
                    sidesSwapped: swapped, isOvertime: overtime, overtimeStartScore: overtime ? 19 : 0
                )
                let draft = BasketballEditDraft(state)
                draft.left.fouls = 2
                for (left, right) in [(21, 22), (22, 21), (21, 21)] {
                    draft.left.score = left
                    draft.right.score = right
                    XCTAssertThrowsError(try draft.corrections(to: state)) { error in
                        XCTAssertEqual(error as? BasketballEditDraft.CorrectionError, .twoWinningScores)
                    }
                    XCTAssertEqual(draft.left.score, left)
                    XCTAssertEqual(draft.right.score, right)
                }
                draft.left.score = 20
                let result = apply(try draft.corrections(to: state), to: state)
                XCTAssertTrue(result.finished)
                XCTAssertEqual(result.team(onScreen: .left).fouls, 2)
                XCTAssertEqual(result.team(onScreen: .left).score, 20)
                XCTAssertEqual(result.team(onScreen: .right).score, 21)
            }
        }
    }

    func testPanelRulesRemainDistinctAndIgnoreClockOnlyTicks() {
        var state = BasketballMatchState(leftName: "A", rightName: "B", gameMode: .fiveVFive)
        let standard = BasketballPanelStatus(state)
        XCTAssertEqual(standard.points, [1, 2, 3])
        XCTAssertEqual(standard.foulDisplayLimit, 5)
        XCTAssertNil(standard.bonusLabel(fouls: 4))
        XCTAssertEqual(standard.bonusLabel(fouls: 5), "BONUS")
        XCTAssertEqual(standard.timeoutDurationSeconds, 100)
        XCTAssertEqual(state.gameMode.shotResetOptions, [14, 24])
        state.gameTimeElapsedMs = 750
        state.shotTimeElapsedMs = 750
        XCTAssertEqual(BasketballPanelStatus(state), standard)

        let three = BasketballMatchState(leftName: "A", rightName: "B", gameMode: .threeXThree)
        let short = BasketballPanelStatus(three)
        XCTAssertEqual(short.points, [1, 2])
        XCTAssertEqual(short.foulDisplayLimit, 10)
        XCTAssertNil(short.bonusLabel(fouls: 6))
        XCTAssertEqual(short.bonusLabel(fouls: 7), "BONUS")
        XCTAssertEqual(short.bonusLabel(fouls: 10), "DBL")
        XCTAssertEqual(short.timeoutDurationSeconds, 30)
        XCTAssertEqual(three.gameMode.shotResetOptions, [12])
    }

    func testEditTimeoutLimitsMatchTheActivePool() {
        for (rules, first, second, overtime) in [(BasketballRuleSet.fiba, 2, 3, 1), (.nba, 7, 7, 2), (.custom, 2, 3, 1)] {
            var state = BasketballMatchState(leftName: "A", rightName: "B", gameMode: .fiveVFive, ruleSet: rules)
            XCTAssertEqual(BasketballMatchEngine.maximumTimeouts(state), first)
            state = BasketballMatchEngine.selectPeriod(state, period: 3)
            XCTAssertEqual(BasketballMatchEngine.maximumTimeouts(state), second)
            state = BasketballMatchEngine.enterFiveVFiveOvertime(state)
            XCTAssertEqual(BasketballMatchEngine.maximumTimeouts(state), overtime)
        }
        let three = BasketballMatchState(leftName: "A", rightName: "B", gameMode: .threeXThree)
        XCTAssertEqual(BasketballMatchEngine.maximumTimeouts(three), 1)
    }

    func testSharedLayoutHandlesAsymmetricInsetsTabletAndRotation() {
        func layout(_ width: CGFloat, _ height: CGFloat, pad: Bool = false) -> BasketballBoardLayout {
            BasketballBoardLayout(
                viewport: CGSize(width: width, height: height),
                safeArea: EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 24),
                windowInsets: UIEdgeInsets(top: 0, left: 47, bottom: 21, right: 0),
                scoreButtonCount: 3, isLargeScreen: pad
            )
        }
        let compact = layout(667, 375)
        XCTAssertEqual(compact.outerInset, 47)
        XCTAssertEqual(compact.bottomInset, 21)
        XCTAssertEqual(compact.centerWidth + compact.panelSize.width * 2, 667)
        XCTAssertGreaterThanOrEqual(compact.teamPanel.outerPadding, 47)
        XCTAssertFalse(compact.teamPanel.scoreButtonsInRow)
        XCTAssertTrue(layout(1024, 768, pad: true).teamPanel.scoreButtonsInRow)
        XCTAssertEqual(layout(83, 375).panelSize.width, 0)
        XCTAssertEqual(layout(0, 0).centerWidth, 0)
    }

    func testSwappedDisplayKeepsLogicalFoulsAndMatchesRoomFields() throws {
        var state = BasketballMatchState(
            leftName: "A", rightName: "B", gameMode: .fiveVFive, ruleSet: .nba,
            leftScore: 12, rightScore: 34, leftFouls: 1, rightFouls: 4, sidesSwapped: true,
            currentPeriod: 3, gameTimeSeconds: 30, shotTimeSeconds: 9,
            timeoutActiveSide: .right, timeoutRemainingSeconds: 45
        )
        state.gameTimeElapsedMs = 250
        state.shotTimeElapsedMs = 700
        let appearance = ScoreboardAppearanceSnapshot.current()
        var typography = ScoreboardTypographyPreference.default(font: appearance.font)
        typography.scoreMultiplier = 1.2
        let snapshot = state.basketballDisplaySnapshot(
            clockStarted: true, appearance: appearance, typography: typography, revision: 123
        )
        XCTAssertEqual(snapshot.gameID, "basketball")
        XCTAssertEqual(snapshot.leftName, "B")
        XCTAssertEqual(snapshot.leftScore, "34")
        XCTAssertEqual(snapshot.leftDetail, state.team(onScreen: .left).detail)
        let external = try XCTUnwrap(snapshot.externalState)
        XCTAssertNil(external.clock)
        XCTAssertEqual(external.teams.map(\.name), ["A", "B"])
        XCTAssertEqual(external.teams.map(\.score), [12, 34])
        XCTAssertEqual(external.appearance.fontSizeMultipliers?["mainScore"], 1.2)
        let sport = try XCTUnwrap(external.sportState)
        XCTAssertEqual(sport["team0ScreenSide"], .string("right"))
        XCTAssertEqual(sport["basketballLeftFouls"], .integer(1))
        XCTAssertEqual(sport["basketballRightFouls"], .integer(4))
        XCTAssertEqual(sport["basketballGameTimeMs"], .integer(29_750))
        XCTAssertEqual(sport["basketballShotTimeMs"], .integer(8_300))
        XCTAssertEqual(sport["basketballTimeoutActive"], .boolean(true))
        XCTAssertEqual(sport["basketballClockRevision"], .integer(123))
        let participants = CoScoreBasketballDisplay.participants(
            gameType: snapshot.gameID, state: state, updatedAt: 123, clockStarted: true
        )
        let room = try XCTUnwrap(participants.first?["metadata"]?["displayState"]?["sportState"])
        let fields = try JSONDecoder().decode([String: ScoreboardDisplayValue].self, from: JSONEncoder().encode(room))
        XCTAssertEqual(fields.count, 17)
        for (key, value) in fields { XCTAssertEqual(sport[key], value, key) }
    }

    func testThreeOnThreeFinishedSnapshotSuppressesShotClock() throws {
        let state = BasketballMatchState(
            leftName: "A", rightName: "B", gameMode: .threeXThree, leftScore: 21, finished: true
        )
        let appearance = ScoreboardAppearanceSnapshot.current()
        let snapshot = state.basketballDisplaySnapshot(
            clockStarted: true, appearance: appearance, typography: .default(font: appearance.font)
        )
        XCTAssertEqual(snapshot.gameID, "three_basketball")
        let fields = try XCTUnwrap(snapshot.externalState?.sportState)
        XCTAssertEqual(fields["basketballShotTime"], .integer(0))
        XCTAssertEqual(fields["basketballShotTimeMs"], .integer(0))
    }

    private func apply(_ intents: [BasketballMatchIntent], to state: BasketballMatchState) -> BasketballMatchState {
        intents.reduce(state) { current, intent in
            let result = BasketballMatchReducer().reduce(state: current, intent: intent, at: 0)
            XCTAssertTrue(result.accepted, "\(intent)")
            return result.state
        }
    }
}
