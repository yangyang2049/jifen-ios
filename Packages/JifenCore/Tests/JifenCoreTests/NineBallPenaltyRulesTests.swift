import Foundation
import Testing
import ScoreCore
import SessionCore

@Suite struct NineBallPenaltyRulesTests {
    @Test func configLegacyDecodeAndPenaltyRulesRoundTrip() throws {
        let modern = NineBallChaseConfig(
            goldenNine: 6, normalWin: 5,
            penaltyRules: .init(enabled: true, black: false, link: .win, value: 7, receiver: .opposite)
        )
        let data = try JSONEncoder().encode(modern)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let rules = try #require(object["penaltyRules"] as? [String: Any])
        #expect(rules["enabled"] as? Bool == true)
        #expect(rules["black"] as? Bool == false)
        #expect(rules["link"] as? String == "win")
        #expect(rules["value"] as? Int == 7)
        #expect(rules["receiver"] as? String == "opposite")
        #expect(try JSONDecoder().decode(NineBallChaseConfig.self, from: data).penaltyRules == modern.penaltyRules)

        var legacy = object
        legacy.removeValue(forKey: "penaltyRules")
        let legacyData = try JSONSerialization.data(withJSONObject: legacy)
        #expect(try JSONDecoder().decode(NineBallChaseConfig.self, from: legacyData).penaltyRules == nil)

        let clamped = NineBallChaseConfig(penaltyRules: .init(value: 0))
        #expect(clamped.penaltyRules?.value == 1)
        #expect(NineBallPenaltyRules.default.enabled == true)
        #expect(NineBallPenaltyRules(enabled: false).normalized.enabled == true)
        let legacyDisabled = try JSONDecoder().decode(
            NineBallPenaltyRules.self,
            from: Data(#"{"enabled":false,"black":true,"link":"nine","value":4,"receiver":"all"}"#.utf8)
        )
        #expect(legacyDisabled.enabled == false)
        #expect(legacyDisabled.normalized.enabled == true)
        let legacyMissingEnabled = try JSONDecoder().decode(
            NineBallPenaltyRules.self,
            from: Data(#"{"black":true,"link":"nine","value":4,"receiver":"all"}"#.utf8)
        )
        #expect(legacyMissingEnabled.enabled == true)
        let state = NineBallChaseState.initial(config: NineBallChaseConfig(penaltyRules: .init(enabled: true, receiver: .all)), playerCount: 4)
        let restored = try JSONDecoder().decode(NineBallChaseState.self, from: JSONEncoder().encode(state))
        #expect(restored.config.penaltyRules?.enabled == true)
        #expect(restored.config.penaltyRules?.receiver == .all)
    }

    @Test func blackNineAmountFollowsGoldenNineNormalWinOrFixedValue() {
        let nine = NineBallPenaltyRules(link: .nine)
        let win = NineBallPenaltyRules(link: .win)
        let fixed = NineBallPenaltyRules(link: .fixed, value: 9)
        #expect(nine.blackAmount(goldenNine: 4, normalWin: 7) == 4)
        #expect(win.blackAmount(goldenNine: 4, normalWin: 7) == 7)
        #expect(fixed.blackAmount(goldenNine: 4, normalWin: 7) == 9)
        #expect(fixed.blackAmount(goldenNine: 0, normalWin: 0) == 9)
        let invalidSource = NineBallPenaltyRules(link: .nine)
        #expect(invalidSource.blackAmount(goldenNine: 0, normalWin: 7) == 1)
    }

    @Test func customPenaltyValidationAndUpsert() {
        #expect(NineBallPenaltyItem(name: "  ", amount: 4, receiver: .next).isValid == false)
        #expect(NineBallPenaltyItem(name: String(repeating: "a", count: 11), amount: 4, receiver: .next).isValid == false)
        #expect(NineBallPenaltyItem(name: "延迟", amount: 0, receiver: .next).isValid == false)
        #expect(NineBallPenaltyItem(name: "延迟", amount: 100, receiver: .next).isValid == false)
        #expect(NineBallPenaltyItem(name: "延迟", amount: 4, receiver: .next).isValid)
        #expect(NineBallPenaltyItem(name: "对家罚", amount: 6, receiver: .opposite).isValid)

        let first = NineBallPenaltyItem(name: "延迟", amount: 4, receiver: .next)
        let second = NineBallPenaltyItem(name: "推杆", amount: 2, receiver: .prev)
        var items = NineBallPenaltyItem.upsert([], first)
        items = NineBallPenaltyItem.upsert(items, second)
        #expect(items.map(\.name) == ["延迟", "推杆"])
        items = NineBallPenaltyItem.upsert(items, NineBallPenaltyItem(name: "延迟", amount: 7, receiver: .all))
        #expect(items.map(\.name) == ["延迟", "推杆"])
        #expect(items[0].amount == 7 && items[0].receiver == .all)
        items = NineBallPenaltyItem.upsert(items, NineBallPenaltyItem(name: "滑杆", amount: 3, receiver: .prev), at: 0)
        #expect(items.map(\.name) == ["滑杆", "推杆"])

        let third = NineBallPenaltyItem(name: "对家罚", amount: 6, receiver: .opposite)
        let two = NineBallPenaltyItem(name: "延迟", amount: 4, receiver: .next)
        #expect(nineBallValidPenalties([third, two], playerCount: 3).map(\.name) == ["延迟"])
        #expect(nineBallValidPenalties([third, two], playerCount: 4).count == 2)
    }

    @Test func penaltyReceiversConservePointsForTwoThreeAndFourPlayers() {
        let reducer = NineBallChaseReducer()
        for count in 2...4 {
            let initial = NineBallChaseState.initial(playerCount: count, ruleVersion: 2)
            for receiver in NineBallPenaltyReceiver.allCases {
                let result = reducer.reduce(state: initial, intent: .penaltyFoul(player: 0, amount: 5, receiver: receiver, blackNine: false), at: 1)
                if receiver == .opposite && count != 4 {
                    #expect(!result.accepted)
                    continue
                }
                #expect(result.accepted)
                #expect(result.state.playerPoints.prefix(count).reduce(0, +) == 0)
                #expect(result.state.playerPoints[0] == -5 * (receiver == .all ? count - 1 : 1))
                #expect(result.state.currentShooter == 1)
                #expect(result.state.roundNumber == 1)
                #expect(result.state.breakerPlayer == 0)
            }
        }
    }

    @Test func penaltyFoulKeepsRackContextAndNextRackBreakerFollowsRule() {
        let reducer = NineBallChaseReducer()
        let config = NineBallChaseConfig(folkBreakRule: .next, pointScheme: .standard)
        let initial = NineBallChaseState.initial(config: config, playerCount: 4, ruleVersion: 2, breakerPlayer: 1)
        let penalty = reducer.reduce(
            state: initial,
            intent: .penaltyFoul(player: 1, amount: 4, receiver: .all, blackNine: true),
            at: 1
        )
        #expect(penalty.accepted)
        #expect(penalty.state.playerPoints == [4, -12, 4, 4])
        #expect(penalty.state.breakerPlayer == 1)
        #expect(penalty.state.roundNumber == 1)
        #expect(penalty.state.currentShooter == 2)

        let win = reducer.reduce(
            state: penalty.state,
            intent: .chaseTransfer(player: 2, kind: .normalWin, payer: 0, continuePlayer: nil),
            at: 2
        )
        #expect(win.accepted)
        #expect(win.state.roundNumber == 2)
        #expect(win.state.breakerPlayer == 3)
        #expect(win.state.currentShooter == 3)
        #expect(win.state.playerPoints.prefix(4).reduce(0, +) == 0)
    }

    @Test func blackNineRestrictions() {
        let reducer = NineBallChaseReducer()
        var v2 = NineBallChaseState.initial(playerCount: 4, ruleVersion: 2)
        v2.breakerPlayer = 2
        #expect(!reducer.reduce(state: v2, intent: .penaltyFoul(player: 0, amount: 4, receiver: .all, blackNine: true), at: 1).accepted)
        #expect(reducer.reduce(state: v2, intent: .penaltyFoul(player: 2, amount: 8, receiver: .prev, blackNine: true), at: 2).accepted)

        let v1 = NineBallChaseState.initial(playerCount: 2, ruleVersion: 1)
        let legacy = reducer.reduce(state: v1, intent: .penaltyFoul(player: 0, amount: 6, receiver: .next, blackNine: true), at: 3)
        #expect(legacy.accepted)
        #expect(legacy.state.playerPoints == [0, 6, 0, 0])

        let tournament = NineBallChaseState.initial(config: NineBallChaseConfig(ruleFamily: .tournament), playerCount: 2, ruleVersion: 3)
        #expect(!reducer.reduce(state: tournament, intent: .penaltyFoul(player: 0, amount: 4, receiver: .next, blackNine: false), at: 4).accepted)
    }

    @Test func undoReversesPenaltyAndAllowsDifferentRuling() async {
        let initial = NineBallChaseState.initial(playerCount: 4, playerNames: ["A", "B", "C", "D"], ruleVersion: 2)
        let seed = ScoreSession<NineBallChaseState, NineBallChaseEvent>(
            gameType: .nineBall, ruleFamily: .s2, reducerType: "nine_ball/v1", state: initial
        )
        let core = ScoreSessionCore(seedSession: seed, reducer: NineBallChaseReducer())
        _ = await core.dispatch(
            actorId: "phone",
            intent: .penaltyFoul(player: 0, amount: 4, receiver: .all, blackNine: false),
            at: 1
        )
        #expect(await core.snapshot().state.playerPoints == [-12, 4, 4, 4])
        #expect(await core.undo(actorId: "phone"))
        #expect(await core.snapshot().state == initial)

        _ = await core.dispatch(
            actorId: "phone",
            intent: .penaltyFoul(player: 0, amount: 4, receiver: .opposite, blackNine: false),
            at: 2
        )
        #expect(await core.snapshot().state.playerPoints == [-4, 0, 4, 0])
        #expect(await core.snapshot().state.currentShooter == 1)
        #expect(!(await core.undo(actorId: "phone")) == false)
    }
}

@Test func trackedFoulKeepsTheLowestBallAndResolvesNineByPhase() throws {
    let reducer = NineBallChaseReducer()
    let rules = try #require(NineBallPenaltyRules.decode(jsonString: #"{"black":false}"#))
    #expect(rules.blackGold && rules.goldAmount(normalWin: 6) == 6)
    for count in 2...4 {
        var state = NineBallChaseState(playerCount: count, playerPoints: [], playerCounts: [],
            config: .init(penaltyRules: rules, shotBallCount: 9), finished: false, ruleVersion: 3,
            table: NineBallShotTable(size: 9))
        func foul(_ balls: [Int], gold: Bool = false, end: Bool = false) -> NineBallChaseIntent {
            .shotTransfer(player: 0, kind: .foul, payer: nil, continuePlayer: nil, shotBalls: balls,
                joinPrevious: false, penaltyAmount: 6, penaltyReceiver: count == 4 ? .opposite : .all,
                penaltyName: nil, blackNine: false, overrideShotWin: false, roundNumber: 1,
                breakerPlayer: 0, blackGold: gold, endRack: end)
        }
        #expect(!reducer.reduce(state: state, intent: foul([9], gold: true), at: 0).accepted)
        state.table = state.table?.play(player: 0, balls: [1], changeTurn: false, countsAsShot: true)
        let legacy = foul([2, 3])
        let data = try JSONEncoder().encode(legacy)
        #expect(try JSONDecoder().decode(NineBallChaseIntent.self, from: data) == legacy)
        let both = reducer.reduce(state: state, intent: legacy, at: 1).state
        #expect(both.table?.nineOrigin == 4)
        var disabled = state
        disabled.config.penaltyRules?.blackGold = false
        #expect(!reducer.reduce(state: disabled, intent: foul([3, 9], gold: true), at: 1).accepted)
        let single = reducer.reduce(state: disabled, intent: foul([3, 9]), at: 1).state
        #expect(single.table?.owners[1] == -1 && single.table?.owners[2] == 0 && single.table?.owners[8] == -1)
        #expect(single.currentShooter == 1)
        let keep = reducer.reduce(state: state, intent: foul([2, 3, 9], gold: true), at: 2).state
        #expect(keep.table?.owners[1] == 0 && keep.table?.owners[2] == 0 && keep.table?.owners[8] == -1)
        #expect(keep.playerPoints[count == 4 ? 2 : 1] == 6)
        let end = reducer.reduce(state: state, intent: foul([3, 9], gold: true, end: true), at: 3).state
        #expect(end.roundNumber == 2 && end.breakerPlayer == 1 && end.table?.shots == 0)
    }
}

@Test func openingAndLaterNinePenaltiesHaveIndependentAmountsAndRecipients() throws {
    let rules = NineBallPenaltyRules.default
    let custom = NineBallPenaltyRules(link: .fixed, value: 11, receiver: .next,
        blackGoldLink: .fixed, blackGoldValue: 8, blackGoldReceiver: .opposite)
    #expect(NineBallPenaltyRules.decode(jsonString: custom.jsonString) == custom)
    #expect(custom.blackAmount(goldenNine: 7, normalWin: 3) == 11)
    #expect(custom.goldAmount(normalWin: 3) == 8)
    for count in 2...4 {
        #expect(custom.shotReceiver(gold: false, count: count) == .next)
        #expect(custom.shotReceiver(gold: true, count: count) == (count == 4 ? .opposite : .next))
        var state = NineBallChaseState(playerCount: count, playerPoints: [], playerCounts: [],
            config: .init(goldenNine: 7, normalWin: 3, penaltyRules: rules, shotBallCount: 9),
            finished: false, ruleVersion: 3, table: NineBallShotTable(size: 9))
        let reducer = NineBallChaseReducer()
        func special(_ opening: Bool) -> NineBallChaseIntent {
            .shotTransfer(player: 0, kind: .foul, payer: nil, continuePlayer: nil, shotBalls: [3, 9],
                joinPrevious: false, penaltyAmount: opening
                    ? rules.blackAmount(goldenNine: 7, normalWin: 3) : rules.goldAmount(normalWin: 3),
                penaltyReceiver: rules.shotReceiver(gold: !opening, count: count), penaltyName: nil,
                blackNine: opening, overrideShotWin: false, roundNumber: 1, breakerPlayer: 0,
                blackGold: !opening, endRack: true)
        }
        let opening = reducer.reduce(state: state, intent: special(true), at: 1)
        try #require(opening.accepted)
        #expect(opening.state.playerPoints[0] == -7 * (count - 1))
        #expect(opening.state.playerPoints[1..<count].allSatisfy { $0 == 7 })
        state.config.penaltyRules?.black = false
        #expect(!reducer.reduce(state: state, intent: special(true), at: 1).accepted)
        let ordinary = NineBallChaseIntent.shotTransfer(player: 0, kind: .foul, payer: nil,
            continuePlayer: nil, shotBalls: [3, 9], joinPrevious: false, penaltyAmount: 1,
            penaltyReceiver: .next, penaltyName: nil, blackNine: false, overrideShotWin: false,
            roundNumber: 1, breakerPlayer: 0)
        let fallback = reducer.reduce(state: state, intent: ordinary, at: 1)
        try #require(fallback.accepted)
        #expect(fallback.state.playerPoints.prefix(2) == [-1, 1])
        #expect(fallback.state.roundNumber == 1 && fallback.state.currentShooter == 1)
        #expect(fallback.state.table?.owners[2] == 0 && fallback.state.table?.owners[8] == -1)
        state.table = state.table?.play(player: 0, balls: [1], changeTurn: false, countsAsShot: true)
        let later = reducer.reduce(state: state, intent: special(false), at: 2)
        try #require(later.accepted)
        #expect(later.state.playerPoints.prefix(2) == [-3, 3])
        #expect(later.state.playerPoints.dropFirst(2).allSatisfy { $0 == 0 })
    }
}
