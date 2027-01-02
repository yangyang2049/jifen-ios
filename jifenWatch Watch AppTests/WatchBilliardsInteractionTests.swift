import ScoreCore
import XCTest
@testable import jifenWatch_Watch_App

final class WatchBilliardsInteractionTests: XCTestCase {
    func testEightBallSubtractRackIntentRespectsHandicapFloorAndFinishedState() {
        // 普通 5:3，左方减一局为 4:3；右方减一局为 5:2。
        var state = EightBallState.initial(targetPoints: 7, handicapRacks: 0, handicapBeneficiary: nil, ballHandicap: nil)
        state.leftPoints = 5
        state.rightPoints = 3
        XCTAssertEqual(
            WatchEightBallScorePresentation.subtractRackIntent(side: .left, in: state),
            .adminAdjust(left: 4, right: 3)
        )
        XCTAssertEqual(
            WatchEightBallScorePresentation.subtractRackIntent(side: .right, in: state),
            .adminAdjust(left: 5, right: 2)
        )

        // 让局 3 局给左方：左方在起始分上不能再减，右方可减到 0 为止。
        var handicap = EightBallState.initial(targetPoints: 7, handicapRacks: 3, handicapBeneficiary: .left, ballHandicap: nil)
        handicap.leftPoints = 3
        handicap.rightPoints = 1
        XCTAssertNil(WatchEightBallScorePresentation.subtractRackIntent(side: .left, in: handicap))
        XCTAssertEqual(
            WatchEightBallScorePresentation.subtractRackIntent(side: .right, in: handicap),
            .adminAdjust(left: 3, right: 0)
        )
        handicap.rightPoints = 0
        XCTAssertNil(WatchEightBallScorePresentation.subtractRackIntent(side: .right, in: handicap))

        // 终局后不减分（与手机 adjustScore 口径一致）。
        var finished = state
        finished.leftPoints = 7
        finished.finished = true
        XCTAssertNil(WatchEightBallScorePresentation.subtractRackIntent(side: .left, in: finished))
    }

    func testNineBallHandoffWinChoiceIntentSettlesDirectOrInterrupted() throws {
        var config = NineBallChaseConfig(ruleFamily: .folk, handoffEnabled: true, handoffDoubleEnabled: true)
        config.normalWin = 4
        var state = NineBallChaseState.initial(config: config, playerCount: 2, playerNames: ["甲", "乙"], ruleVersion: 3)
        let reducer = NineBallChaseReducer()

        let handoff = reducer.reduce(
            state: state,
            intent: .checkedChaseTransfer(
                player: 0, kind: .handoff, payer: nil, continuePlayer: 1,
                roundNumber: state.roundNumber, breakerPlayer: state.breakerPlayer
            ),
            at: 0
        )
        XCTAssertTrue(handoff.accepted)
        state = handoff.state

        // 让杆挂起时：接杆人的获胜事件需要确认；让杆人自己或未让杆时不需要。
        XCTAssertTrue(WatchNineBallSelectionPolicy.requiresHandoffWinChoice(for: .normalWin, player: 1, in: state))
        XCTAssertTrue(WatchNineBallSelectionPolicy.requiresHandoffWinChoice(for: .smallGold, player: 1, in: state))
        XCTAssertFalse(WatchNineBallSelectionPolicy.requiresHandoffWinChoice(for: .normalWin, player: 0, in: state))
        XCTAssertFalse(WatchNineBallSelectionPolicy.requiresHandoffWinChoice(for: .foul, player: 1, in: state))
        XCTAssertFalse(WatchNineBallSelectionPolicy.requiresHandoffWinChoice(for: .handoff, player: 1, in: state))

        let pending = WatchNineBallHandoffWin(
            player: 1, kind: .normalWin,
            roundNumber: state.roundNumber, breakerPlayer: state.breakerPlayer
        )
        XCTAssertEqual(WatchNineBallSelectionPolicy.handoffWinPoints(for: pending, in: state, interrupted: false), 8)
        XCTAssertEqual(WatchNineBallSelectionPolicy.handoffWinPoints(for: pending, in: state, interrupted: true), 4)

        // 直接获胜：让杆人独付双倍（-8 / +8）。
        let direct = reducer.reduce(
            state: state,
            intent: WatchNineBallSelectionPolicy.handoffWinIntent(for: pending, in: state, interrupted: false),
            at: 0
        )
        XCTAssertTrue(direct.accepted)
        XCTAssertEqual(Array(direct.state.playerPoints.prefix(2)), [-8, 8])
        XCTAssertTrue(direct.events.contains {
            if case .chaseTransferred(_, _, _, _, _, _, _, _, let doubled) = $0 { return doubled == true }
            return false
        })

        // 中途已换手：按普通普胜结算（-4 / +4），不翻倍。
        let interrupted = reducer.reduce(
            state: state,
            intent: WatchNineBallSelectionPolicy.handoffWinIntent(for: pending, in: state, interrupted: true),
            at: 0
        )
        XCTAssertTrue(interrupted.accepted)
        XCTAssertEqual(Array(interrupted.state.playerPoints.prefix(2)), [-4, 4])
        XCTAssertTrue(interrupted.events.contains {
            if case .chaseTransferred(_, _, _, _, _, _, _, _, let doubled) = $0 { return doubled == false }
            return false
        })
    }

    func testWatchHomeItemsContainBilliardsButNotMahjong() {
        let rawValues = Set(WatchHomeItem.allCases.map(\.rawValue))
        XCTAssertTrue(rawValues.contains("eightBall"))
        XCTAssertTrue(rawValues.contains("nineBall"))
        XCTAssertTrue(rawValues.contains("snooker"))
        XCTAssertFalse(rawValues.contains("mahjong"))
    }
}
