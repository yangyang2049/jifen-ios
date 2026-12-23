import Foundation
import Testing
@testable import ScoreCore

/// C+ 民间追分「让杆翻倍」规则与持久化兼容测试。
/// 基准：鸿蒙提交 5fb2c54f `nineBallChaseReducer` 结算段。
@Suite("Nine-ball handoff double")
struct NineBallHandoffDoubleTests {
    let reducer = NineBallChaseReducer()

    private func state(players: Int = 2,
                       ruleVersion: Int = 2,
                       allPaySmallGold: Bool = false,
                       doubleEnabled: Bool? = true,
                       family: NineBallRuleFamily = .folk) -> NineBallChaseState {
        var config = NineBallChaseConfig.preset(.standard, family: family)
        config.handoffEnabled = true
        config.handoffDoubleEnabled = doubleEnabled
        config.smallGoldAllPay = allPaySmallGold
        return .initial(config: config, playerCount: players, ruleVersion: ruleVersion)
    }

    @discardableResult
    private func handoff(_ s: NineBallChaseState, from: Int, to: Int) -> NineBallChaseState {
        let r = reducer.reduce(state: s,
                               intent: .chaseTransfer(player: from, kind: .handoff, payer: nil,
                                                      continuePlayer: to, handoffInterrupted: false),
                               at: 1)
        #expect(r.accepted)
        #expect(r.state.pendingHandoffFrom == from)
        #expect(r.state.pendingHandoffTo == to)
        #expect(r.state.pendingHandoffRound == s.roundNumber)
        return r.state
    }

    private func win(_ s: NineBallChaseState, player: Int, kind: NineBallChaseKind,
                     interrupted: Bool = false, payer: Int? = nil)
    -> (NineBallChaseState, [Int], Bool) {
        let r = reducer.reduce(state: s,
                               intent: .chaseTransfer(player: player, kind: kind, payer: payer,
                                                      continuePlayer: nil,
                                                      handoffInterrupted: interrupted),
                               at: 2)
        #expect(r.accepted)
        guard case let .chaseTransferred(_, _, deltas, _, _, _, _, _, doubled)? = r.events.first else {
            Issue.record("expected chaseTransferred event")
            return (r.state, [], false)
        }
        return (r.state, deltas, doubled == true)
    }

    @Test func twoPlayerDirectWinDoublesNormalScore() {
        let s = handoff(state(), from: 0, to: 1)
        let (next, deltas, doubled) = win(s, player: 1, kind: .normalWin)
        #expect(doubled)
        #expect(deltas == [-8, 8, 0, 0])
        #expect(next.playerPoints[0] == -8)
        #expect(next.playerPoints[1] == 8)
        #expect(next.pendingHandoffFrom == nil)
    }

    @Test func twoPlayerChangedHandSettlesNormally() {
        let s = handoff(state(), from: 0, to: 1)
        let (_, deltas, doubled) = win(s, player: 1, kind: .normalWin, interrupted: true)
        #expect(!doubled)
        #expect(deltas == [-4, 4, 0, 0])
    }

    @Test func fourPlayerGoldenNineDoublesSolePayerTotal() {
        let s = handoff(state(players: 4), from: 0, to: 1)
        let (_, deltas, doubled) = win(s, player: 1, kind: .goldenNine)
        #expect(doubled)
        // 黄金九单份 4，3 名对手 => 总额 12，翻倍 24，全部由让杆人独付。
        #expect(deltas == [-24, 24, 0, 0])
    }

    @Test func threePlayerAllPaySmallGoldDoublesTotal() {
        let s = handoff(state(players: 3, allPaySmallGold: true), from: 1, to: 2)
        let (_, deltas, doubled) = win(s, player: 2, kind: .smallGold)
        #expect(doubled)
        // 全付小金单份 7 × (3-1) = 14，翻倍 28，由让杆人独付。
        #expect(deltas == [0, -28, 28, 0])
    }

    @Test func threePlayerSinglePayerSmallGoldDoublesUnit() {
        let s = handoff(state(players: 3, allPaySmallGold: false), from: 0, to: 2)
        let (_, deltas, doubled) = win(s, player: 2, kind: .smallGold, payer: 1)
        #expect(doubled)
        // 翻倍时忽略常规付分人，由让杆人支付 7×2=14。
        #expect(deltas == [-14, 0, 14, 0])
    }

    @Test func foulClearsPendingHandoff() {
        let s = handoff(state(), from: 0, to: 1)
        let r = reducer.penaltyFoul(state: s, player: 1, amount: 1, receiver: .next, blackNine: false)
        #expect(r.accepted)
        #expect(r.state.pendingHandoffFrom == nil)
        #expect(r.state.pendingHandoffTo == nil)
        #expect(r.state.pendingHandoffRound == nil)
    }

    @Test func resetClearsPendingHandoff() {
        let s = handoff(state(players: 4), from: 2, to: 0)
        let r = reducer.reduce(state: s, intent: .resetScores, at: 9)
        #expect(r.accepted)
        #expect(r.state.pendingHandoffFrom == nil)
    }

    @Test func disabledConfigNeverDoubles() {
        var s = state(doubleEnabled: false)
        // 关闭翻倍时让杆不记录翻倍挂起，但让杆本身仍可正常切换击球人。
        let h = reducer.reduce(state: s,
                               intent: .chaseTransfer(player: 0, kind: .handoff, payer: nil,
                                                      continuePlayer: 1, handoffInterrupted: false),
                               at: 1)
        #expect(h.accepted)
        #expect(h.state.pendingHandoffFrom == nil)
        s = h.state
        let (_, deltas, doubled) = win(s, player: 1, kind: .normalWin)
        #expect(!doubled)
        #expect(deltas == [-4, 4, 0, 0])
    }

    @Test func missingConfigFlagDecodesAsDisabled() throws {
        let original = state(doubleEnabled: nil).config
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as! [String: Any]
        json.removeValue(forKey: "handoffDoubleEnabled")
        let data = try JSONSerialization.data(withJSONObject: json)
        let decoded = try JSONDecoder().decode(NineBallChaseConfig.self, from: data)
        #expect(decoded.handoffDoubleEnabled == nil)
        var resolved = decoded
        resolved.handoffEnabled = true
        let s = NineBallChaseState.initial(config: resolved, playerCount: 2)
        #expect(!s.isHandoffDoubleEnabled)
    }

    @Test func pendingStateRoundTripsThroughCodable() throws {
        let s = handoff(state(players: 4), from: 3, to: 1)
        let data = try JSONEncoder().encode(s)
        let decoded = try JSONDecoder().decode(NineBallChaseState.self, from: data)
        #expect(decoded.pendingHandoffFrom == 3)
        #expect(decoded.pendingHandoffTo == 1)
        #expect(decoded.pendingHandoffRound == 1)
        #expect(decoded.config.handoffDoubleEnabled == true)
    }

    @Test func legacyIntentWithoutInterruptedFlagDecodes() throws {
        let intent = NineBallChaseIntent.chaseTransfer(player: 1, kind: .normalWin, payer: 0,
                                                      continuePlayer: nil, handoffInterrupted: false)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(intent)) as! [String: Any]
        var body = try #require(json["chaseTransfer"] as? [String: Any])
        body.removeValue(forKey: "handoffInterrupted")
        json["chaseTransfer"] = body
        let data = try JSONSerialization.data(withJSONObject: json)
        let decoded = try JSONDecoder().decode(NineBallChaseIntent.self, from: data)
        guard case let .chaseTransfer(_, _, _, _, interrupted) = decoded else {
            Issue.record("wrong case"); return
        }
        #expect((interrupted ?? false) == false)
    }

    @Test func legacyEventWithoutDoubledFlagDecodes() throws {
        let event = NineBallChaseEvent.chaseTransferred(
            player: 1, kind: .normalWin, deltas: [-4, 4, 0, 0], payer: 0, continuePlayer: nil,
            roundBefore: 1, breakerBefore: 0, nextBreaker: 1, handoffDoubled: false)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(event)) as! [String: Any]
        var body = try #require(json["chaseTransferred"] as? [String: Any])
        body.removeValue(forKey: "handoffDoubled")
        json["chaseTransferred"] = body
        let data = try JSONSerialization.data(withJSONObject: json)
        let decoded = try JSONDecoder().decode(NineBallChaseEvent.self, from: data)
        guard case let .chaseTransferred(_, _, _, _, _, _, _, _, doubled) = decoded else {
            Issue.record("wrong case"); return
        }
        #expect((doubled ?? false) == false)
    }

    @Test func previewWinPointsReflectsPendingDoubling() {
        let base = state()
        #expect(base.previewWinPoints(player: 1, kind: .normalWin) == 4)
        let pending = handoff(base, from: 0, to: 1)
        #expect(pending.previewWinPoints(player: 1, kind: .normalWin) == 8)
        // 非接杆人、已失配的挂起不翻倍。
        #expect(pending.previewWinPoints(player: 0, kind: .normalWin) == 4)
        let four = handoff(state(players: 4), from: 0, to: 1)
        #expect(four.previewWinPoints(player: 1, kind: .goldenNine) == 24)
        #expect(four.previewWinPoints(player: 1, kind: .smallGold) == 14)
    }

    @Test func shotTransferPathDirectWinDoublesAndClearsPending() {
        let s = handoff(state(), from: 0, to: 1)
        let r = reducer.reduce(state: s, intent: .shotTransfer(
            player: 1, kind: .normalWin, payer: nil, continuePlayer: nil,
            shotBalls: nil, joinPrevious: false, penaltyAmount: nil,
            penaltyReceiver: nil, penaltyName: nil, blackNine: false,
            overrideShotWin: false, roundNumber: s.roundNumber, breakerPlayer: s.breakerPlayer), at: 2)
        #expect(r.accepted)
        guard case let .shotTransferred(_, _, deltas, payer, _, _, _, _, ends, _, doubled)? = r.events.first else {
            Issue.record("expected shotTransferred event"); return
        }
        #expect(doubled == true)
        #expect(payer == 0)
        #expect(deltas == [-8, 8, 0, 0])
        #expect(ends)
        #expect(r.state.pendingHandoffFrom == nil)
    }

    @Test func shotTransferPathHandoffReArmsAndInterruptedWinSettlesNormally() {
        let initial = state(players: 3)
        let handed = reducer.reduce(state: initial, intent: .shotTransfer(
            player: 0, kind: .handoff, payer: nil, continuePlayer: 2,
            shotBalls: nil, joinPrevious: false, penaltyAmount: nil,
            penaltyReceiver: nil, penaltyName: nil, blackNine: false,
            overrideShotWin: false, roundNumber: initial.roundNumber, breakerPlayer: initial.breakerPlayer), at: 1)
        #expect(handed.accepted)
        #expect(handed.state.pendingHandoffFrom == 0)
        #expect(handed.state.pendingHandoffTo == 2)
        let r = reducer.reduce(state: handed.state, intent: .shotTransfer(
            player: 2, kind: .normalWin, payer: nil, continuePlayer: nil,
            shotBalls: nil, joinPrevious: false, penaltyAmount: nil,
            penaltyReceiver: nil, penaltyName: nil, blackNine: false,
            overrideShotWin: false, roundNumber: handed.state.roundNumber,
            breakerPlayer: handed.state.breakerPlayer, handoffInterrupted: true), at: 2)
        #expect(r.accepted)
        guard case let .shotTransferred(_, _, deltas, _, _, _, _, _, _, _, doubled)? = r.events.first else {
            Issue.record("expected shotTransferred event"); return
        }
        #expect(doubled == false)
        #expect(deltas == [0, -4, 4, 0])
        #expect(r.state.pendingHandoffFrom == nil)
    }

    @Test func newHandoffReplacesOldPayerWithoutCompounding() {
        let first = handoff(state(players: 4), from: 0, to: 1)
        let second = handoff(first, from: 1, to: 2)
        #expect(second.pendingHandoffFrom == 1)
        let (_, deltas, doubled) = win(second, player: 2, kind: .normalWin)
        #expect(doubled)
        #expect(deltas == [0, -8, 8, 0])
    }

    @Test func setBreakerClearsPendingHandoff() {
        let s = handoff(state(players: 4), from: 1, to: 2)
        let r = reducer.reduce(state: s, intent: .setBreaker(player: 3), at: 3)
        #expect(r.accepted)
        #expect(r.state.pendingHandoffFrom == nil)
        #expect(r.state.pendingHandoffTo == nil)
        #expect(r.state.pendingHandoffRound == nil)
    }
}
