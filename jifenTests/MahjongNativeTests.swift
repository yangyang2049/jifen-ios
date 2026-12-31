import ScoreCore
import XCTest
@testable import jifen

@MainActor
final class MahjongNativeTests: XCTestCase {
    private let reducer = MahjongReducer()

    func testDiscardWinExponentialAndCap() {
        var setup = createDefaultMahjongSetup(ruleset: .generic, seatNames: ["东", "南", "西", "北"])
        setup.baseScore = 2
        setup.cap = MahjongCapConfig(mode: .fan, value: 3) // max 2 * 2^3 = 16
        let session = createMahjongSession(setup)

        let res = reducer.record(
            session,
            intent: MahjongSettlementIntent(
                actionType: .discardWin,
                winnerIndexes: [1],
                payerIndexes: [0],
                factor: 5,
                winnerFactors: [0, 5, 0, 0]
            )
        )
        XCTAssertTrue(res.accepted)
        XCTAssertEqual(res.state.scores, [-16, 16, 0, 0])
        XCTAssertEqual(res.state.handNumber, 2)
        XCTAssertEqual(res.state.dealerIndex, 1) // non-dealer won -> rotate
    }

    func testMultiWinnerDiscardWinClockwiseAndZeroSum() {
        var setup = createDefaultMahjongSetup(ruleset: .generic, seatNames: ["东", "南", "西", "北"])
        setup.baseScore = 1
        let session = createMahjongSession(setup)

        let res = reducer.record(
            session,
            intent: MahjongSettlementIntent(
                actionType: .discardWin,
                winnerIndexes: [3, 1],
                payerIndexes: [0],
                factor: 0,
                winnerFactors: [0, 2, 0, 1] // seat 1: 1*4=4, seat 3: 1*2=2
            )
        )
        XCTAssertTrue(res.accepted)
        XCTAssertEqual(res.state.scores, [-6, 4, 0, 2])
        XCTAssertEqual(res.state.scores.reduce(0, +), 0)
        XCTAssertEqual(res.entry?.winnerIndexes, [1, 3]) // clockwise from payer 0
    }

    func testSelfDrawBonusModes() {
        var baseSetup = createDefaultMahjongSetup(ruleset: .generic, seatNames: ["东", "南", "西", "北"])
        baseSetup.baseScore = 2
        baseSetup.tableOptions.selfMode = .base // each pays (2*2^1) + 2 = 6
        let rBase = reducer.record(
            createMahjongSession(baseSetup),
            intent: MahjongSettlementIntent(actionType: .selfDraw, winnerIndexes: [0], factor: 1)
        )
        XCTAssertTrue(rBase.accepted)
        XCTAssertEqual(rBase.state.scores, [18, -6, -6, -6])

        var fanSetup = baseSetup
        fanSetup.tableOptions.selfMode = .fan // fan 1 -> 2, each pays 2*2^2 = 8
        let rFan = reducer.record(
            createMahjongSession(fanSetup),
            intent: MahjongSettlementIntent(actionType: .selfDraw, winnerIndexes: [0], factor: 1)
        )
        XCTAssertTrue(rFan.accepted)
        XCTAssertEqual(rFan.state.scores, [24, -8, -8, -8])
    }

    func testSichuanBloodBattleContinueAfterWinAndThirdWinnerCompletesHand() {
        var setup = createDefaultMahjongSetup(ruleset: .sichuanBloodBattle, seatNames: ["东", "南", "西", "北"])
        setup.baseScore = 1
        setup.tableOptions.selfMode = .plain
        var state = createMahjongSession(setup)

        // 1st winner (seat 1) wins off seat 0
        let r1 = reducer.record(
            state,
            intent: MahjongSettlementIntent(
                actionType: .discardWin,
                winnerIndexes: [1],
                payerIndexes: [0],
                factor: 1,
                winnerFactors: [0, 1, 0, 0]
            )
        )
        XCTAssertTrue(r1.accepted)
        state = r1.state
        XCTAssertEqual(state.handNumber, 1)
        XCTAssertEqual(state.currentHandWinnerIndexes, [1])
        XCTAssertEqual(state.scores, [-2, 2, 0, 0])

        // 2nd winner (seat 2) self-draws -> only active opponents (0 and 3) pay!
        let r2 = reducer.record(
            state,
            intent: MahjongSettlementIntent(actionType: .selfDraw, winnerIndexes: [2], factor: 1)
        )
        XCTAssertTrue(r2.accepted)
        state = r2.state
        XCTAssertEqual(state.handNumber, 1)
        XCTAssertEqual(state.currentHandWinnerIndexes, [1, 2])
        XCTAssertEqual(state.scores, [-4, 2, 4, -2])

        // 3rd winner (seat 3) wins off seat 0 -> completes hand 1!
        let r3 = reducer.record(
            state,
            intent: MahjongSettlementIntent(
                actionType: .discardWin,
                winnerIndexes: [3],
                payerIndexes: [0],
                factor: 0,
                winnerFactors: [0, 0, 0, 0]
            )
        )
        XCTAssertTrue(r3.accepted)
        state = r3.state
        XCTAssertEqual(state.handNumber, 2)
        XCTAssertEqual(state.currentHandWinnerIndexes, [])
        XCTAssertEqual(state.dealerIndex, 1) // firstWin dealer rule -> first winner (seat 1) deals next
    }

    func testLinkKongRobRefundAndAfterKongTransfer() {
        var setup = createDefaultMahjongSetup(ruleset: .sichuanBloodBattle, seatNames: ["东", "南", "西", "北"])
        setup.baseScore = 1
        var state = createMahjongSession(setup)

        // Seat 0 makes an added kong (each pays 1 -> [+3, -1, -1, -1])
        let kong = reducer.record(
            state,
            intent: MahjongSettlementIntent(
                actionType: .kong,
                winnerIndexes: [0],
                kongKind: .added,
                paymentMode: .allOpponents
            )
        )
        XCTAssertTrue(kong.accepted)
        state = kong.state
        XCTAssertEqual(state.scores, [3, -1, -1, -1])

        // Seat 1 robs seat 0's kong with linkKong=true -> refunds the added kong!
        let rob = reducer.record(
            state,
            intent: MahjongSettlementIntent(
                actionType: .discardWin,
                winnerIndexes: [1],
                payerIndexes: [0],
                factor: 1,
                winnerFactors: [0, 1, 0, 0],
                winKind: .rob,
                linkKong: true
            )
        )
        XCTAssertTrue(rob.accepted)
        // Added kong reversed (-3,+1,+1,+1) + discardWin (-2,+2,0,0) = [-2, 2, 0, 0]
        XCTAssertEqual(rob.state.scores, [-2, 2, 0, 0])
    }

    func testSeatChangeUndoAndDuplicateOperationId() {
        let setup = createDefaultMahjongSetup(ruleset: .generic, seatNames: ["东", "南", "西", "北"])
        var state = createMahjongSession(setup)

        let changed = reducer.record(
            state,
            intent: MahjongSettlementIntent(actionType: .seatChange, seatIndex: 2, seatName: "老王", operationId: "op-1")
        )
        XCTAssertTrue(changed.accepted)
        state = changed.state
        XCTAssertEqual(state.setup.playerNames[2], "老王")

        let dup = reducer.record(
            state,
            intent: MahjongSettlementIntent(actionType: .seatChange, seatIndex: 2, seatName: "小李", operationId: "op-1")
        )
        XCTAssertFalse(dup.accepted)
        XCTAssertEqual(dup.reason, "duplicate_operation")

        let undone = reducer.undo(state)
        XCTAssertTrue(undone.accepted)
        XCTAssertEqual(undone.state.setup.playerNames[2], "西")
    }

    func testRoomAdapterJoinCommandAndSessionMapping() {
        XCTAssertNil(mahjongJoinCommand(code: "123", seat: 0))
        XCTAssertEqual(mahjongJoinCommand(code: "123456", seat: 0)?.seat, nil)
        XCTAssertEqual(mahjongJoinCommand(code: "123456", seat: 2)?.seat, 2)

        let dto = MahjongRoomDTO(
            id: "room-1",
            code: "654321",
            scope: String(repeating: "a", count: 32),
            revision: 3,
            seat: 1,
            host: false,
            occupied: [true, true, false, false],
            table: MahjongRoomTable(
                rules: MahjongRoomRules(
                    names: ["东", "南", "西", "北"],
                    sichuan: false,
                    base: 2,
                    initial: 0,
                    cap: 4,
                    linear: false,
                    first: 0,
                    stay: true,
                    rounds: 1,
                    kongs: [2, 1, 2]
                ),
                scores: [6, -2, -2, -2],
                turn: MahjongRoomTurn(hand: 2, rotations: 0, dealer: 0, streak: 1, won: []),
                ledger: [
                    MahjongRoomEntry(
                        id: "e1",
                        by: 0,
                        turn: MahjongRoomTurn(hand: 1, rotations: 0, dealer: 0, streak: 0, won: []),
                        event: MahjongRoomEvent(kind: "self", winners: [0], fans: [0]),
                        delta: [6, -2, -2, -2],
                        at: 1_700_000_000_000
                    )
                ],
                ended: false
            )
        )
        let session = mahjongRoomSession(from: dto)
        XCTAssertEqual(session.scores, [6, -2, -2, -2])
        XCTAssertEqual(session.handNumber, 2)
        XCTAssertEqual(session.dealerStreak, 1)
        XCTAssertEqual(session.ledger.count, 1)
        XCTAssertEqual(session.ledger[0].actionType, .selfDraw)

        let sichuanDefault = createDefaultMahjongSetup(ruleset: .sichuanBloodBattle, seatNames: ["东", "南", "西", "北"])
        XCTAssertTrue(mahjongRoomRules(from: sichuanDefault).stay)
    }

    func testSeatChangePreservesOriginalNameInEarlierHandSnapshots() {
        let setup = createDefaultMahjongSetup(ruleset: .generic, seatNames: ["东", "南", "西", "北"])
        var state = createMahjongSession(setup)
        state = reducer.record(
            state,
            intent: MahjongSettlementIntent(actionType: .selfDraw, winnerIndexes: [0], factor: 0)
        ).state
        state = reducer.record(
            state,
            intent: MahjongSettlementIntent(actionType: .seatChange, seatIndex: 0, seatName: "新东")
        ).state
        let hands = mahjongLedgerHands(entries: state.ledger, initialNames: state.initialPlayerNames).reversed()
        let list = Array(hands)
        XCTAssertEqual(list.count, 2)
        XCTAssertEqual(list[0].names[0], "东")
        XCTAssertEqual(list[1].names[0], "新东")
    }
}
