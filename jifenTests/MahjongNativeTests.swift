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
        var existing = dto
        existing.table.rules.sichuan = true
        existing.table.turn.dealer = 2
        existing.table.turn.streak = 3
        let restored = mahjongRoomSession(from: existing)
        XCTAssertEqual(restored.setup.dealerRule, .dealerWinOrDrawStays)
        XCTAssertEqual(restored.dealerIndex, 2)
        XCTAssertEqual(restored.dealerStreak, 3)

        // 血战到底单机默认首胡坐庄，映射到房间时只支持「庄胡连庄 / 每手轮庄」，
        // 因此默认房间规则应为轮庄（stay=false），与鸿蒙/安卓房间一致。
        let sichuanDefault = createDefaultMahjongSetup(ruleset: .sichuanBloodBattle, seatNames: ["东", "南", "西", "北"])
        XCTAssertFalse(mahjongRoomRules(from: sichuanDefault).stay)
        var sichuanStay = sichuanDefault
        sichuanStay.dealerRule = .dealerWinOrDrawStays
        XCTAssertTrue(mahjongRoomRules(from: sichuanStay).stay)
        let sichuanRoom = createMahjongTableSetup(ruleset: .sichuanBloodBattle, room: true, seatNames: ["东", "南", "西", "北"])
        XCTAssertEqual(sichuanRoom.dealerRule, .rotateEachHand)
        XCTAssertEqual(sichuanRoom.baseScore, 2)
        XCTAssertFalse(sichuanRoom.tableOptions.stayOnDraw)
        XCTAssertEqual(sichuanRoom.tableOptions.selfMode, .plain)
    }

    func testAdditiveFanWeightMatchesHarmonyBaseTimesFactor() {
        // 累加番 0 档 = 1 倍底分，n 档 = n 倍底分（底 × max(1, n)），不再多算 1 倍。
        XCTAssertEqual(mahjongFanWeight(.additive, factor: 0, cap: MahjongCapConfig(mode: .none, value: 0)), 1)
        XCTAssertEqual(mahjongFanWeight(.additive, factor: 2, cap: MahjongCapConfig(mode: .none, value: 0)), 2)
        XCTAssertEqual(mahjongFanWeight(.additive, factor: 5, cap: MahjongCapConfig(mode: .none, value: 0)), 5)
        XCTAssertEqual(mahjongFanWeight(.additive, factor: 5, cap: MahjongCapConfig(mode: .fan, value: 3)), 3)
        XCTAssertEqual(mahjongFanWeight(.multiplicative, factor: 0, cap: MahjongCapConfig(mode: .none, value: 0)), 1)

        var setup = createDefaultMahjongSetup(ruleset: .generic, seatNames: ["东", "南", "西", "北"])
        setup.fanModel = .additive
        setup.baseScore = 2
        setup.tableOptions.selfMode = .plain
        let result = reducer.record(
            createMahjongSession(setup),
            intent: MahjongSettlementIntent(actionType: .selfDraw, winnerIndexes: [0], factor: 3)
        )
        XCTAssertTrue(result.accepted)
        // 底 2 × 3 档 = 6，三家各付 6。
        XCTAssertEqual(result.state.scores, [18, -6, -6, -6])
    }

    func testLegacyAdditiveExplanationRequiresExactPaymentAndNoModernBreakdown() {
        var entry = MahjongLedgerEntry(id: "old", timestamp: 1, actionType: .selfDraw,
            handNumber: 1, roundOrdinal: 0, dealerIndex: 0, dealerStreak: 0,
            winnerIndexes: [0], payerIndexes: [1, 2, 3], baseScore: 2, factor: 2,
            fanModelUsed: .additive, deltas: [18, -6, -6, -6], scoresAfter: [18, -6, -6, -6])
        func formula() -> String? { mahjongRecapTransferExplanation(entry, names: []).last }
        XCTAssertTrue(formula()?.hasSuffix("2 × 3 × 3 = 18") == true)
        entry.capUsed = .init(mode: .fan, value: 1)
        XCTAssertNil(formula())
        entry.capUsed = nil
        entry.winFanBreakdowns = [.init(winnerIndex: 0, baseFactor: 2, kongFactor: 0)]
        XCTAssertNil(formula())
        entry.deltas = [12, -4, -4, -4]
        XCTAssertTrue(formula()?.hasSuffix("2 × 2 × 3 = 12") == true)
    }

    func testBloodBattleMultiWinnerAwardsDealerToPayer() {
        var setup = createDefaultMahjongSetup(ruleset: .sichuanBloodBattle, seatNames: ["东", "南", "西", "北"])
        setup.baseScore = 1
        setup.tableOptions.selfMode = .plain
        var state = createMahjongSession(setup)

        // 本手首胡即为座位 0 点炮、座位 1/3 一炮多响 -> 剩余座位 2 荒庄结束本手，由点炮方（座位 0）接庄
        state = reducer.record(
            state,
            intent: MahjongSettlementIntent(
                actionType: .discardWin,
                winnerIndexes: [1, 3],
                payerIndexes: [0],
                factor: 0,
                winnerFactors: [0, 0, 0, 0]
            )
        ).state
        XCTAssertEqual(state.currentHandWinnerIndexes, [1, 3])
        let drawn = reducer.record(state, intent: MahjongSettlementIntent(actionType: .draw))
        XCTAssertTrue(drawn.accepted)
        XCTAssertEqual(drawn.state.handNumber, 2)
        XCTAssertEqual(drawn.state.dealerIndex, 0)
    }

    func testBloodBattleEarlierSingleFirstWinKeepsFirstWinnerAsDealer() {
        var setup = createDefaultMahjongSetup(ruleset: .sichuanBloodBattle, seatNames: ["东", "南", "西", "北"])
        setup.baseScore = 1
        setup.tableOptions.selfMode = .plain
        var state = createMahjongSession(setup)

        // 首胡为座位 2 单人自摸 -> 即使后续出现一炮多响，下局仍由首胡者（座位 2）坐庄
        state = reducer.record(
            state,
            intent: MahjongSettlementIntent(actionType: .selfDraw, winnerIndexes: [2], factor: 0)
        ).state
        let multi = reducer.record(
            state,
            intent: MahjongSettlementIntent(
                actionType: .discardWin,
                winnerIndexes: [1, 3],
                payerIndexes: [0],
                factor: 0,
                winnerFactors: [0, 0, 0, 0]
            )
        )
        XCTAssertTrue(multi.accepted)
        XCTAssertEqual(multi.state.handNumber, 2)
        XCTAssertEqual(multi.state.dealerIndex, 2)
    }

    func testManualAdjustmentOverflowDoesNotCrash() {
        let setup = createDefaultMahjongSetup(ruleset: .generic, seatNames: ["东", "南", "西", "北"])
        let state = createMahjongSession(setup)
        var form = createMahjongForm(action: .adjustment, session: state)
        form.deltas = ["-", "-", "0", "0"]
        let intent = mahjongFormIntent(form: form, session: state)
        XCTAssertNil(intent.manualDeltas)
        XCTAssertFalse(reducer.record(state, intent: intent).accepted)

        var penalty = createMahjongForm(action: .notenPenalty, session: state)
        penalty.payer = 0
        penalty.winners = [1, 2, 3]
        penalty.penaltyAmount = "2000000000"
        let penaltyIntent = mahjongFormIntent(form: penalty, session: state)
        XCTAssertNil(penaltyIntent.manualDeltas)
        XCTAssertFalse(reducer.record(state, intent: penaltyIntent).accepted)
    }

    func testMahjongActiveDurationPreservesActivePlayAroundBackgroundGap() {
        let start: Double = 1_000_000
        // 打 3 分钟 -> 切后台 11 分钟 -> 打 3 分钟后记第 1 手并结束，应保留 6 分钟活跃时长
        let gap = PlayBackgroundGap(
            startedAt: Int64(start + 3 * 60_000),
            endedAt: Int64(start + 14 * 60_000)
        )
        let duration = MahjongArchive.activeDuration(
            startTimestampMs: start,
            entryTimestampsMs: [start + 17 * 60_000],
            endTimestampMs: start + 17 * 60_000,
            backgroundGaps: [gap]
        )
        XCTAssertEqual(duration, 360, accuracy: 0.001)
    }

    func testMahjongRoomReasonKeepsDetailsInBothChineseScripts() {
        XCTAssertEqual(MahjongRoomView.chineseRoomReason("房间已满", language: "zh-Hans"), "房间已满")
        XCTAssertEqual(MahjongRoomView.chineseRoomReason("房间已满", language: "zh-Hant-TW"), "房間已滿")
        XCTAssertNil(MahjongRoomView.chineseRoomReason("房间已满", language: "en"))
        XCTAssertNil(MahjongRoomView.chineseRoomReason(" ", language: "zh-Hant"))
    }

    func testMahjongRoomQRCodeStrictValidation() {
        XCTAssertEqual(parseMahjongRoomQRCode("JIFEN-MJ:123456"), "123456")
        XCTAssertNil(parseMahjongRoomQRCode("JIFEN-MJ:GARBAGE123456"))
        XCTAssertNil(parseMahjongRoomQRCode("JIFEN-MJ:12345"))
        XCTAssertNil(parseMahjongRoomQRCode("OTHER:123456"))
    }

    func testBloodBattleDrawKeepsDealerWinOrDrawRule() {
        var setup = createDefaultMahjongSetup(ruleset: .sichuanBloodBattle, seatNames: ["东", "南", "西", "北"])
        setup.dealerRule = .dealerWinOrDrawStays
        setup.tableOptions.stayOnDraw = true
        var state = createMahjongSession(setup)

        state = reducer.record(
            state,
            intent: MahjongSettlementIntent(
                actionType: .discardWin,
                winnerIndexes: [1],
                payerIndexes: [2],
                factor: 0,
                winnerFactors: [0, 0, 0, 0]
            )
        ).state
        XCTAssertEqual(state.dealerIndex, 0)

        let draw = reducer.record(state, intent: MahjongSettlementIntent(actionType: .draw))
        XCTAssertTrue(draw.accepted)
        // 庄胡连庄 + 流局连庄：荒庄后仍由原庄家（座位 0）坐庄，而不是被首胡者覆盖。
        XCTAssertEqual(draw.state.dealerIndex, 0)
        XCTAssertEqual(draw.state.handNumber, 2)
    }

    func testMahjongSegmentsUseLedgerOffsetsAcrossIdleAndExplicitGaps() {
        let day = 86_400_000.0
        let segments = MahjongArchive.activeSegments(
            startTimestampMs: day,
            entryTimestampsMs: [day + 1000, day + 2000, 2 * day, 2 * day + 5000, 2 * day + 6000],
            endTimestampMs: 2 * day + 7000, actionCount: 5,
            backgroundGaps: [.init(startedAt: Int64(2 * day + 3000), endedAt: Int64(2 * day + 5000))]
        )
        XCTAssertEqual(segments.map(\.from), [0, 2, 3])
        XCTAssertEqual(segments.map(\.to), [2, 3, 5])
        XCTAssertEqual(segments.map(\.activeMs), [2000, 3000, 2000])
        let dividers = PlaySessionTimeline.resumeDividers(segments: segments, from: 0, to: 5)
        XCTAssertEqual(dividers.map(\.offset), [2])
    }

    func testMahjongActiveDurationCountsFromStartTime() {
        let start: Double = 1_000_000
        // 只记了 1 手后直接结束：起点到记分 60 秒 + 记分到结束 60 秒。
        let single = MahjongArchive.activeDuration(
            startTimestampMs: start,
            entryTimestampsMs: [start + 60_000],
            endTimestampMs: start + 120_000
        )
        XCTAssertEqual(single, 120, accuracy: 0.001)

        // 未传后台区间时，两次记分相隔 21 分钟，整段按超时空闲扣除。
        let awayStart = start + 60_000
        let awayEnd = awayStart + 20 * 60_000
        let withAway = MahjongArchive.activeDuration(
            startTimestampMs: start,
            entryTimestampsMs: [start + 60_000, awayEnd + 60_000],
            endTimestampMs: awayEnd + 120_000
        )
        XCTAssertEqual(withAway, 120, accuracy: 0.001)

        // 相邻操作间隔超过 10 分钟（无显式快照）同样扣除。
        let crossDay = MahjongArchive.activeDuration(
            startTimestampMs: start,
            entryTimestampsMs: [start + 30_000, start + 30_000 + 12 * 3_600_000],
            endTimestampMs: start + 30_000 + 12 * 3_600_000 + 30_000
        )
        XCTAssertEqual(crossDay, 60, accuracy: 0.001)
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
