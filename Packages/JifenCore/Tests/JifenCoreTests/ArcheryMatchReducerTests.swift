import Foundation
import Testing
@testable import ScoreCore

@Suite("Archery match reducer")
struct ArcheryMatchReducerTests {
    private let reducer = ArcheryMatchReducer()

    private func initial() -> ArcheryMatchState {
        ArcheryMatchState(leftName: "红方", rightName: "蓝方")
    }

    private func reduce(_ state: ArcheryMatchState, _ intent: ArcheryMatchIntent) -> ArcheryMatchState {
        let result = reducer.reduce(state: state, intent: intent, at: 0)
        #expect(result.accepted)
        return result.state
    }

    @Test
    func teamFormatsRotateRestoreAndResolveShootOff() throws {
        for format in [CompetitionFormat.mixedDoubles, .team] {
            let rules = ArcheryMatchRules.forFormat(format)
            let count = format == .team ? 3 : 2
            let names = (0..<(2 * count)).map { "P\($0)" }
            var state = ArcheryMatchState(leftName: "A", rightName: "B", archers: names, rules: rules)
            var exhausted = state
            exhausted.arrowsLeftThisSet = exhausted.arrowsPerSet
            #expect(exhausted.activeArcher == nil)
            exhausted.currentShooterIsLeft = false
            #expect(exhausted.activeArcher == names[count])
            for _ in 0..<4 {
                for arrow in 0..<(2 * count) {
                    #expect(state.activeArcher == names[arrow % count])
                    state = reduce(state, .recordArrow(side: nil, value: 9))
                    #expect(state.activeArcher == names[count + arrow % count])
                    state = reduce(state, .recordArrow(side: nil, value: 9))
                }
                state = reduce(state, .completeSet(closestToCenterWinner: nil))
            }
            state = try JSONDecoder().decode(ArcheryMatchState.self, from: JSONEncoder().encode(state))
            #expect(state.isShootOffSet)
            #expect(state.rules.competitionFormat == format)
            state = reduce(state, .recordArrow(side: nil, value: 10))
            state = reduce(state, .recordArrow(side: nil, value: 9))
            state = reduce(state, .completeSet(closestToCenterWinner: nil))
            #expect(state.finished && state.leftSetPoints == 5)
            state = reduce(state, .reset)
            #expect(state.arrowsPerSet == 2 * count && state.archers == names)
        }
    }

    @Test
    func normalSetAwardsTwoPointsOnWin() {
        var state = initial()
        for _ in 0..<3 {
            state = reduce(state, .recordArrow(side: nil, value: 10))
            state = reduce(state, .recordArrow(side: nil, value: 9))
        }
        #expect(state.setCompletionPending)
        #expect(state.pendingLeftSetPoints == 2)
        #expect(state.pendingRightSetPoints == 0)
        state = reduce(state, .completeSet(closestToCenterWinner: nil))
        #expect(state.leftSetPoints == 2)
        #expect(state.rightSetPoints == 0)
        #expect(state.currentSet == 2)
        #expect(state.leftArrowSum == 0)
    }

    @Test
    func tiedSetAwardsOnePointEach() {
        var state = initial()
        for _ in 0..<3 {
            state = reduce(state, .recordArrow(side: nil, value: 9))
            state = reduce(state, .recordArrow(side: nil, value: 9))
        }
        state = reduce(state, .completeSet(closestToCenterWinner: nil))
        #expect(state.leftSetPoints == 1)
        #expect(state.rightSetPoints == 1)
    }

    @Test
    func shootOffTieRequiresClosestToCenter() {
        var state = ArcheryMatchState(
            leftName: "A",
            rightName: "B",
            leftSetPoints: 5,
            rightSetPoints: 5,
            arrowsPerSet: 1
        )
        state = reduce(state, .recordArrow(side: nil, value: 10))
        state = reduce(state, .recordArrow(side: nil, value: 10))
        #expect(state.closestToCenterPending)
        let rejected = reducer.reduce(state: state, intent: .completeSet(closestToCenterWinner: nil), at: 0)
        #expect(!rejected.accepted)
        state = reduce(state, .completeSet(closestToCenterWinner: .left))
        #expect(state.finished)
        #expect(state.winnerSide == .left)
        #expect(state.leftSetPoints == 6)
    }

    @Test
    func tiedShootOffCanRepeatUntilResolved() {
        var state = ArcheryMatchState(
            leftName: "A",
            rightName: "B",
            leftSetPoints: 5,
            rightSetPoints: 5,
            arrowsPerSet: 1
        )
        state = reduce(state, .recordArrow(side: nil, value: nil))
        state = reduce(state, .recordArrow(side: nil, value: nil))
        #expect(state.closestToCenterPending)
        state = reduce(state, .repeatShootOff)
        #expect(state.leftSetPoints == 5)
        #expect(state.rightSetPoints == 5)
        #expect(state.leftArrowSum == 0)
        #expect(state.rightArrowSum == 0)
        #expect(state.arrowsLeftThisSet == 0)
        #expect(state.arrowsRightThisSet == 0)
        #expect(state.arrowsPerSet == 1)
        #expect(!state.setCompletionPending)

        state = reduce(state, .recordArrow(side: nil, value: 9))
        state = reduce(state, .recordArrow(side: nil, value: 9))
        state = reduce(state, .repeatShootOff)
        state = reduce(state, .recordArrow(side: nil, value: 10))
        state = reduce(state, .recordArrow(side: nil, value: 9))
        state = reduce(state, .completeSet(closestToCenterWinner: nil))
        #expect(state.finished)
        #expect(state.winnerSide == .left)
    }

    @Test
    func zeroRingAndMissProduceDistinctEvents() {
        let zero = reducer.reduce(
            state: initial(),
            intent: .recordArrow(side: nil, value: 0),
            at: 0
        )
        let miss = reducer.reduce(
            state: initial(),
            intent: .recordArrow(side: nil, value: nil),
            at: 0
        )

        #expect(zero.accepted)
        #expect(miss.accepted)
        #expect(zero.state.leftArrowSum == 0)
        #expect(miss.state.leftArrowSum == 0)
        #expect(zero.state.arrowsLeftThisSet == 1)
        #expect(miss.state.arrowsLeftThisSet == 1)
        #expect(zero.events == [
            .arrowScored(side: .left, points: 0, leftArrowSum: 0, rightArrowSum: 0)
        ])
        #expect(miss.events == [
            .arrowMissed(side: .left, leftArrowSum: 0, rightArrowSum: 0)
        ])
    }

    @Test
    func resetAfterSideExchangeRestoresNamesAndOpeningShooterIdentity() {
        var state = ArcheryMatchState(
            leftName: "A",
            rightName: "B",
            currentShooterIsLeft: true,
            openingShooterIsLeft: true
        )
        state = reduce(state, .exchangeSides)
        #expect(state.sidesSwapped)
        #expect(state.leftName == "A")
        #expect(state.rightName == "B")
        #expect(state.currentShooterIsLeft)
        #expect(state.openingShooterIsLeft)
        state = reduce(state, .reset)
        #expect(state.leftName == "A")
        #expect(state.rightName == "B")
        #expect(state.openingShooterIsLeft)
        #expect(state.currentShooterIsLeft)
        #expect(!state.sidesSwapped)
    }

    @Test
    func firstToSixFinishesMatch() {
        var state = ArcheryMatchState(
            leftName: "A",
            rightName: "B",
            leftSetPoints: 4,
            rightSetPoints: 2
        )
        for _ in 0..<3 {
            state = reduce(state, .recordArrow(side: nil, value: 10))
            state = reduce(state, .recordArrow(side: nil, value: 8))
        }
        state = reduce(state, .completeSet(closestToCenterWinner: nil))
        #expect(state.finished)
        #expect(state.leftSetPoints == 6)
    }

    @Test
    func renamingOnlyTeamKeepsTeammatesInDoublesAndTeamFormats() {
        for format in [CompetitionFormat.mixedDoubles, .team] {
            let rules = ArcheryMatchRules.forFormat(format)
            let count = format == .team ? 3 : 2
            let roster = (0..<(2 * count)).map { "P\($0)" }
            var state = ArcheryMatchState(
                leftName: "A / B",
                rightName: "C / D",
                archers: roster,
                rules: rules
            )
            // 单框只改队名（不含 "/"）时保留原队员名单。
            state = reduce(state, .setNames(left: "红队", right: "蓝队"))
            #expect(state.leftName == "红队" && state.rightName == "蓝队")
            #expect(state.archers == roster)
            // 显式用 "/" 编辑席位时只覆盖给出的席位，空缺/留空保留原队员。
            state = reduce(state, .setNames(left: "新甲 / 新乙", right: "蓝队"))
            var expected = roster
            expected[0] = "新甲"
            expected[1] = "新乙"
            #expect(state.archers == expected)
            state = reduce(state, .setNames(left: "红队", right: " / 新丁"))
            expected[count + 1] = "新丁"
            #expect(state.archers == expected)
        }
    }

    @Test
    func setPointEditEnteringShootOffRequiresCleanArrowCount() {
        // 单打 5:4 时把右侧调到 5:5 会切换到一箭决胜；本局已射箭时必须禁止编辑。
        var state = ArcheryMatchState(
            leftName: "A",
            rightName: "B",
            leftSetPoints: 5,
            rightSetPoints: 4
        )
        #expect(state.canAdjustSetPoints(side: .right, delta: 1))
        var dirty = state
        dirty.arrowsLeftThisSet = 1
        dirty.arrowsRightThisSet = 1
        #expect(!dirty.canAdjustSetPoints(side: .right, delta: 1))
        let rejected = reducer.reduce(state: dirty, intent: .adjustSetPoints(side: .right, delta: 1), at: 0)
        #expect(!rejected.accepted)

        state = reduce(state, .adjustSetPoints(side: .right, delta: 1))
        #expect(state.leftSetPoints == 5 && state.rightSetPoints == 5 && state.arrowsPerSet == 1)

        // 一箭决胜已开箭（5:5、arrowsPerSet == 1）后，缩减局分回到常规箭数同样受已射箭限制。
        var startedShootOff = state
        startedShootOff.arrowsLeftThisSet = 1
        startedShootOff.arrowsRightThisSet = 1
        #expect(!startedShootOff.canAdjustSetPoints(side: .left, delta: -1))
        let denied = reducer.reduce(state: startedShootOff, intent: .adjustSetPoints(side: .left, delta: -1), at: 0)
        #expect(!denied.accepted)
        startedShootOff = reduce(state, .adjustSetPoints(side: .left, delta: -1))
        #expect(startedShootOff.leftSetPoints == 4 && startedShootOff.arrowsPerSet == 3)
    }
}
