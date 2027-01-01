import Foundation
import Testing
@testable import ScoreCore

/// 九球民间「指定球得分」规则引擎覆盖：
/// - `NineBallFolkRules.reward` 计分矩阵、去重、台型过滤、开球抑制
/// - `limitReached` 局数 / 目标净分上限
/// - 简易计分（table == nil）与逐杆（shot table）两条 reducer 路径
/// - `.folkReward` 手动补奖 intent
/// - Codable 旧数据缺省与 clamp
/// - `activeFolkRules` / `folkRulesConfig` 可用性
@Suite("NineBallFolkRulesTests")
struct NineBallFolkRulesTests {
    private let reducer = NineBallChaseReducer()

    // MARK: - Helpers

    /// 默认积分：3、6 号球各 2 分（开启后与 `enabledDefault` 一致）。
    private let defaultPoints = NineBallFolkRules.defaultPoints

    private func rules(
        enabled: Bool = true,
        points: [Int]? = nil,
        allPay: Bool = false,
        opening: Bool = true,
        rackLimit: Int = 0,
        target: Int = 0,
        timeLimitMinutes: Int = 0,
        timeFinishCurrentRack: Bool = true
    ) -> NineBallFolkRules {
        NineBallFolkRules(
            enabled: enabled,
            points: points ?? defaultPoints,
            allPay: allPay,
            opening: opening,
            rackLimit: rackLimit,
            target: target,
            timeLimitMinutes: timeLimitMinutes,
            timeFinishCurrentRack: timeFinishCurrentRack
        )
    }

    private func simpleState(
        players: Int = 2,
        rules folkRules: NineBallFolkRules? = NineBallFolkRules.enabledDefault,
        ruleVersion: Int = 2,
        family: NineBallRuleFamily = .folk
    ) -> NineBallChaseState {
        var config = NineBallChaseConfig.preset(.standard, family: family)
        config.folkRules = folkRules
        return .initial(config: config, playerCount: players,
                        ruleVersion: ruleVersion, breakerPlayer: 0)
    }

    private func shotState(
        size: Int = 9,
        players: Int = 2,
        rules folkRules: NineBallFolkRules? = NineBallFolkRules.enabledDefault,
        ruleVersion: Int = 3
    ) -> NineBallChaseState {
        var config = NineBallChaseConfig.preset(.standard)
        config.shotBallCount = size
        config.folkRules = folkRules
        return .initial(config: config, playerCount: players,
                        ruleVersion: ruleVersion, breakerPlayer: 0)
    }

    private func shotIntent(
        _ state: NineBallChaseState,
        player: Int,
        kind: NineBallShotKind = .pot,
        balls: [Int]? = [],
        joinPrevious: Bool = false,
        penaltyAmount: Int? = nil,
        penaltyReceiver: NineBallPenaltyReceiver? = nil,
        blackNine: Bool = false,
        overrideShotWin: Bool = false,
        endRack: Bool = false,
        blackGold: Bool = false,
        continuePlayer: Int? = nil
    ) -> NineBallChaseIntent {
        .shotTransfer(
            player: player, kind: kind, payer: nil, continuePlayer: continuePlayer,
            shotBalls: balls, joinPrevious: joinPrevious, penaltyAmount: penaltyAmount,
            penaltyReceiver: penaltyReceiver, penaltyName: nil, blackNine: blackNine,
            overrideShotWin: overrideShotWin, roundNumber: state.roundNumber,
            breakerPlayer: state.breakerPlayer, blackGold: blackGold, endRack: endRack
        )
    }

    private func transfer(
        _ state: NineBallChaseState,
        player: Int,
        kind: NineBallChaseKind,
        payer: Int? = nil,
        continuePlayer: Int? = nil
    ) -> ReduceResult<NineBallChaseState, NineBallChaseEvent> {
        reducer.reduce(
            state: state,
            intent: .chaseTransfer(player: player, kind: kind, payer: payer,
                                   continuePlayer: continuePlayer),
            at: 1
        )
    }

    // MARK: - 1. reward 纯函数

    @Test func firstSetupAndDisabledDefaultCarryDocumentedDefaults() {
        // 新建默认关闭，用户需手动开启；分值预设仍保留 3、6 号各 2 分。
        #expect(!NineBallFolkRules.firstSetup.enabled)
        #expect(NineBallFolkRules.firstSetup.points == [0, 0, 2, 0, 0, 2, 0, 0, 0])
        #expect(NineBallFolkRules.firstSetup.allPay == false)
        #expect(NineBallFolkRules.firstSetup.opening == true)
        #expect(NineBallFolkRules.firstSetup.rackLimit == 0)
        #expect(NineBallFolkRules.firstSetup.target == 0)

        #expect(!NineBallFolkRules.disabledDefault.enabled)
        #expect(NineBallFolkRules.disabledDefault.opening == true)
        #expect(NineBallFolkRules.disabledDefault.points == NineBallFolkRules.defaultPoints)
        #expect(NineBallFolkRules.enabledDefault.enabled)
        #expect(NineBallFolkRules.enabledDefault.points == [0, 0, 2, 0, 0, 2, 0, 0, 0])
        #expect(NineBallFolkRules.firstSetup.normalized == NineBallFolkRules.disabledDefault.normalized)
        // 手动开启后同一配置立即按 3、6 号计分。
        var enabled = NineBallFolkRules.firstSetup
        enabled.enabled = true
        #expect(enabled.reward(size: 9, count: 2, player: 0, balls: [6], opening: false, shotMode: true)?.deltas == [2, -2, 0, 0])
        // 未开启时落袋与胜局均不计指定球奖励。
        #expect(NineBallFolkRules.firstSetup.reward(size: 9, count: 2, player: 0, balls: [6], opening: false, shotMode: true) == nil)
        #expect(NineBallFolkRules.firstSetup.reward(size: nil, count: 2, player: 0, balls: [9], opening: false, shotMode: false) == nil)
    }

    @Test func rewardPayerMatrixForTwoThreeFourPlayers() {
        // 3 号球 2 分；上家付时 payer = (player + count - 1) % count。
        let cases: [(count: Int, player: Int, prev: [Int], allPay: [Int])] = [
            (2, 0, [2, -2, 0, 0], [2, -2, 0, 0]),
            (3, 0, [2, 0, -2, 0], [4, -2, -2, 0]),
            (3, 1, [-2, 2, 0, 0], [-2, 4, -2, 0]),
            (4, 2, [0, -2, 2, 0], [-2, -2, 6, -2])
        ]
        for item in cases {
            let prev = rules(allPay: false).reward(
                size: nil, count: item.count, player: item.player,
                balls: [3], opening: false, shotMode: false)
            #expect(prev?.deltas == item.prev, "prev count=\(item.count) player=\(item.player)")
            #expect(prev?.balls == [3])

            let allPay = rules(allPay: true).reward(
                size: nil, count: item.count, player: item.player,
                balls: [3], opening: false, shotMode: false)
            #expect(allPay?.deltas == item.allPay, "allPay count=\(item.count) player=\(item.player)")
            #expect(allPay?.balls == [3])
        }
    }

    @Test func rewardSumsMultipleBallsAndDedupes() {
        let multi = rules().reward(
            size: nil, count: 2, player: 0, balls: [6, 3],
            opening: false, shotMode: false)
        #expect(multi?.balls == [3, 6])
        #expect(multi?.deltas == [4, -4, 0, 0])

        let duplicated = rules().reward(
            size: nil, count: 2, player: 0, balls: [3, 3, 6, 3],
            opening: false, shotMode: false)
        #expect(duplicated?.balls == [3, 6])
        #expect(duplicated?.deltas == [4, -4, 0, 0])

        // deltas 固定 4 位补零。
        let reward = NineBallFolkReward(balls: [3], deltas: [2, -2])
        #expect(reward.deltas == [2, -2, 0, 0])
        #expect(reward.delta(for: 0) == 2)
        #expect(reward.delta(for: 3) == 0)
    }

    @Test func rewardFiltersBallsByTableSize() {
        // 自定义 9 号球也计分，便于观察台型白名单。
        let custom = rules(points: [0, 0, 2, 0, 0, 2, 0, 0, 3])
        let balls = [3, 6, 9]

        // 4 球台白名单为 1/2/3 + 9（见 NineBallShotRules.numbers(size: 4)）。
        let size4 = custom.reward(size: 4, count: 2, player: 0, balls: balls,
                                  opening: false, shotMode: true)
        #expect(size4?.balls == [3, 9])
        #expect(size4?.deltas == [5, -5, 0, 0])

        // 6 球台白名单为 1...5 + 9，6 号球不在台面上。
        let size6 = custom.reward(size: 6, count: 2, player: 0, balls: balls,
                                  opening: false, shotMode: true)
        #expect(size6?.balls == [3, 9])

        // 9 球台与简易模式（size == nil）允许全部 1...9。
        let size9 = custom.reward(size: 9, count: 2, player: 0, balls: balls,
                                  opening: false, shotMode: true)
        #expect(size9?.balls == [3, 6, 9])
        #expect(size9?.deltas == [7, -7, 0, 0])

        let simple = custom.reward(size: nil, count: 2, player: 0, balls: balls,
                                   opening: true, shotMode: false)
        #expect(simple?.balls == [3, 6, 9])
    }

    @Test func openingSwitchOnlySuppressesShotModeBreakReward() {
        let closed = rules(opening: false)

        // 逐杆模式 + 开球杆（opening 实参为 true）且规则关闭开球奖励 → 抑制。
        #expect(closed.reward(size: 9, count: 2, player: 0, balls: [3],
                              opening: true, shotMode: true) == nil)
        // 同一规则下非开球杆照常计奖。
        #expect(closed.reward(size: 9, count: 2, player: 0, balls: [3],
                             opening: false, shotMode: true) != nil)
        // 简易计分模式不看 opening 开关，即使 opening 实参为 true 也不抑制。
        #expect(closed.reward(size: nil, count: 2, player: 0, balls: [3],
                              opening: true, shotMode: false) != nil)

        let open = rules(opening: true)
        #expect(open.reward(size: 9, count: 2, player: 0, balls: [3],
                           opening: true, shotMode: true) != nil)
        #expect(open.reward(size: nil, count: 2, player: 0, balls: [3],
                           opening: true, shotMode: false) != nil)
    }

    @Test func rewardReturnsNilWhenDisabledUnmatchedOrInvalid() {
        #expect(rules(enabled: false).reward(
            size: nil, count: 2, player: 0, balls: [3],
            opening: false, shotMode: false) == nil)

        let noRewardPoints = rules(points: Array(repeating: 0, count: 9))
        #expect(noRewardPoints.reward(
            size: nil, count: 2, player: 0, balls: [3],
            opening: false, shotMode: false) == nil)

        // 未配置积分的球。
        #expect(rules().reward(
            size: nil, count: 2, player: 0, balls: [1],
            opening: false, shotMode: false) == nil)

        // 人数 / 座位非法。
        #expect(rules().reward(size: nil, count: 1, player: 0, balls: [3],
                               opening: false, shotMode: false) == nil)
        #expect(rules().reward(size: nil, count: 5, player: 0, balls: [3],
                               opening: false, shotMode: false) == nil)
        #expect(rules().reward(size: nil, count: 2, player: -1, balls: [3],
                               opening: false, shotMode: false) == nil)
        #expect(rules().reward(size: nil, count: 2, player: 2, balls: [3],
                               opening: false, shotMode: false) == nil)
    }

    @Test func rewardNumbersRespectEnabledAndSize() {
        #expect(rules(enabled: false).rewardNumbers(size: nil) == [])
        #expect(rules().rewardNumbers(size: nil) == [3, 6])
        #expect(rules().rewardNumbers(size: 9) == [3, 6])
        #expect(rules().rewardNumbers(size: 4) == [3])
        #expect(rules().rewardNumbers(size: 6) == [3])
        // 非法台型（5 球）没有白名单。
        #expect(rules().rewardNumbers(size: 5) == [])
    }

    // MARK: - 2. limitReached

    @Test func limitReachedRackLimitBoundaries() {
        let limit2 = rules(rackLimit: 2)
        #expect(!limit2.limitReached(completedRacks: 0, scores: [100, -100]))
        #expect(!limit2.limitReached(completedRacks: 1, scores: [0, 0]))
        #expect(limit2.limitReached(completedRacks: 2, scores: [0, 0]))
        #expect(limit2.limitReached(completedRacks: 3, scores: [0, 0]))

        let noLimit = rules(rackLimit: 0, target: 0)
        #expect(!noLimit.limitReached(completedRacks: 99, scores: [999, -999]))
    }

    @Test func limitReachedTargetBoundariesAndPrefixFour() {
        let target10 = rules(target: 10)
        #expect(!target10.limitReached(completedRacks: 0, scores: [10, 0]))
        #expect(!target10.limitReached(completedRacks: 1, scores: [9, 0]))
        #expect(target10.limitReached(completedRacks: 1, scores: [10, 0]))
        #expect(target10.limitReached(completedRacks: 1, scores: [0, 10]))
        #expect(target10.limitReached(completedRacks: 1, scores: [0, 0, 10, 0]))
        // 只比较前 4 个座位。
        #expect(!target10.limitReached(completedRacks: 1, scores: [0, 0, 0, 0, 10]))

        let noTarget = rules(rackLimit: 0, target: 0)
        #expect(!noTarget.limitReached(completedRacks: 1, scores: [100, 100]))
    }

    // MARK: - 6. Codable / clamp（先测纯值，便于后续状态用例）

    @Test func clampPointsAndLimitsOnInitAndDecode() throws {
        let clamped = NineBallFolkRules(
            enabled: true,
            points: [-1, 150, 3],
            rackLimit: -5,
            target: 5000
        )
        #expect(clamped.points == [0, 99, 3, 0, 0, 0, 0, 0, 0])
        #expect(clamped.rackLimit == 0)
        #expect(clamped.target == 999)
        #expect(NineBallFolkRules(enabled: true, rackLimit: 5000, target: -1)
            .normalized.rackLimit == 999)
        #expect(NineBallFolkRules(enabled: true, rackLimit: 5000, target: -1)
            .normalized.target == 0)

        let decoded = try #require(NineBallFolkRules.decode(jsonString: #"{"points":[200,-9],"rackLimit":99999,"target":-10}"#))
        #expect(decoded.points == [99, 0, 0, 0, 0, 0, 0, 0, 0])
        #expect(decoded.rackLimit == 999)
        #expect(decoded.target == 0)
    }

    @Test func missingFieldsDecodeAsDocumentedDefaults() throws {
        let empty = try #require(NineBallFolkRules.decode(jsonString: "{}"))
        #expect(empty.enabled == false)
        #expect(empty.allPay == false)
        #expect(empty.opening == true)
        #expect(empty.rackLimit == 0)
        #expect(empty.target == 0)
        #expect(empty.points == NineBallFolkRules.defaultPoints)

        // 旧配置整体缺少 folkRules 键时解码为 nil，而不是崩溃。
        let config = NineBallChaseConfig.preset(.standard)
        var json = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(config)) as? [String: Any]
        )
        json.removeValue(forKey: "folkRules")
        let restored = try JSONDecoder().decode(
            NineBallChaseConfig.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(restored.folkRules == nil)
    }

    @Test func roundTripAndDecodeAnyVariants() throws {
        let original = NineBallFolkRules(
            enabled: true,
            points: [1, 2, 3, 4, 5, 6, 7, 8, 9],
            allPay: true,
            opening: false,
            rackLimit: 12,
            target: 34
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(NineBallFolkRules.self, from: data)
        #expect(decoded == original)

        let jsonString = try #require(original.jsonString)
        #expect(NineBallFolkRules.decode(jsonString: jsonString) == original)
        #expect(NineBallFolkRules.decode(any: original) == original)
        #expect(NineBallFolkRules.decode(any: jsonString) == original)

        let dict = try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        #expect(NineBallFolkRules.decode(any: dict) == original)
        #expect(NineBallFolkRules.decode(any: nil) == nil)
        #expect(NineBallFolkRules.decode(jsonString: nil) == nil)

        // 状态级 round-trip 保留 folk 配置与已奖球记录（lastFolkReward 为瞬态不持久化）。
        let state = simpleState(players: 3, rules: original)
        var rewarded = state
        rewarded.folkRewardedBalls = [3, 6]
        let stateData = try JSONEncoder().encode(rewarded)
        let stateBack = try JSONDecoder().decode(NineBallChaseState.self, from: stateData)
        #expect(stateBack.config.folkRules == original)
        #expect(stateBack.folkRewardedBalls == [3, 6])
    }

    // MARK: - 7. activeFolkRules / folkRulesConfig

    @Test func activeFolkRulesAvailabilityAcrossFamiliesAndVersions() {
        let enabled = rules(rackLimit: 2)
        let enabledState = simpleState(rules: enabled)
        #expect(enabledState.folkRulesConfig == enabled)
        #expect(enabledState.activeFolkRules == enabled)
        #expect(enabledState.folkRewardNumbers == [3, 6])

        // 关闭奖励但保留局数限制：config 仍非 nil，active 为 nil，限制仍可判定。
        let disabledWithLimit = rules(enabled: false, rackLimit: 2)
        let limitedState = simpleState(rules: disabledWithLimit)
        #expect(limitedState.folkRulesConfig == disabledWithLimit)
        #expect(limitedState.activeFolkRules == nil)
        #expect(limitedState.folkRewardNumbers == [])
        var progressed = limitedState
        progressed.roundNumber = 3 // 已完成 2 局
        #expect(progressed.folkLimitReached)

        // tournament（v3）整体不启用民间规则。
        let tournament = simpleState(rules: enabled, ruleVersion: 3, family: .tournament)
        #expect(tournament.folkRulesConfig == nil)
        #expect(tournament.activeFolkRules == nil)
        #expect(tournament.folkLimitReached == false)

        // ruleVersion 1 没有局规则层。
        let v1 = simpleState(rules: enabled, ruleVersion: 1)
        #expect(v1.folkRulesConfig == nil)
        #expect(v1.activeFolkRules == nil)
        #expect(v1.folkLimitReached == false)
    }

    @Test func folkRewardNumbersFollowShotTableSize() {
        let size4 = shotState(size: 4)
        #expect(size4.table?.size == 4)
        #expect(size4.folkRewardNumbers == [3])

        let size9 = shotState(size: 9)
        #expect(size9.folkRewardNumbers == [3, 6])

        let disabled = shotState(size: 9, rules: .disabledDefault)
        #expect(disabled.folkRewardNumbers == [])
    }

    // MARK: - 3. 简易计分 reducer 完赛

    @Test func simpleRackLimitFinishesAfterConfiguredRacks() {
        let state = simpleState(players: 2, rules: rules(rackLimit: 2))

        let first = transfer(state, player: 0, kind: .normalWin)
        #expect(first.accepted)
        #expect(!first.state.finished)
        #expect(!first.state.folkLimitReached)
        #expect(first.state.roundNumber == 2)
        #expect(!first.events.contains(.matchFinished))
        #expect(first.state.playerPoints == [4, -4, 0, 0])

        let second = transfer(first.state, player: 0, kind: .normalWin)
        #expect(second.accepted)
        #expect(second.state.finished)
        #expect(second.state.folkLimitReached)
        #expect(second.events.contains(.matchFinished))
        #expect(second.state.roundNumber == 3)
    }

    @Test func simpleTargetFinishesOnlyWhenReached() {
        let target8 = simpleState(players: 2, rules: rules(target: 8))

        let first = transfer(target8, player: 0, kind: .normalWin)
        #expect(first.accepted)
        #expect(first.state.playerPoints == [4, -4, 0, 0])
        #expect(!first.state.folkLimitReached)
        #expect(!first.state.finished)

        let second = transfer(first.state, player: 0, kind: .normalWin)
        #expect(second.accepted)
        #expect(second.state.playerPoints == [8, -8, 0, 0])
        #expect(second.state.folkLimitReached)
        #expect(second.state.finished)
        #expect(second.events.contains(.matchFinished))

        // 未达目标不完赛。
        let target100 = simpleState(players: 2, rules: rules(target: 100))
        let a = transfer(target100, player: 0, kind: .normalWin).state
        let b = transfer(a, player: 0, kind: .normalWin)
        #expect(b.accepted)
        #expect(b.state.playerPoints == [8, -8, 0, 0])
        #expect(!b.state.folkLimitReached)
        #expect(!b.state.finished)
        #expect(!b.events.contains(.matchFinished))
    }

    @Test func regularPayerAndAllPayTransfersUnaffectedByFolkRules() {
        // 默认积分下 9 号球 0 分，胜局不会产生民间奖励，常规转分保持原样。
        let state = simpleState(players: 2, rules: rules())

        let explicitPayer = transfer(state, player: 0, kind: .normalWin, payer: 1)
        #expect(explicitPayer.accepted)
        #expect(explicitPayer.state.playerPoints == [4, -4, 0, 0])
        #expect(explicitPayer.state.lastFolkReward == nil)

        let bigGold = transfer(state, player: 0, kind: .bigGold)
        #expect(bigGold.accepted)
        #expect(bigGold.state.playerPoints == [10, -10, 0, 0])

        let three = simpleState(players: 3, rules: rules())
        let defaultPayer = transfer(three, player: 0, kind: .normalWin)
        #expect(defaultPayer.accepted)
        #expect(defaultPayer.state.playerPoints == [4, 0, -4, 0])
    }

    @Test func tournamentAndRuleVersionOneDoNotTriggerFolkFinish() {
        let enabled = rules(rackLimit: 2)

        // tournament v3：民间规则整体不生效，tournamentEvent 也不会产生 matchFinished。
        let tournament = simpleState(players: 2, rules: enabled,
                                     ruleVersion: 3, family: .tournament)
        #expect(!tournament.folkLimitReached)
        #expect(!reducer.reduce(state: tournament,
                                intent: .chaseTransfer(player: 0, kind: .normalWin,
                                                       payer: nil, continuePlayer: nil),
                                at: 1).accepted)
        var tState = tournament
        for _ in 0..<2 {
            let result = reducer.reduce(
                state: tState,
                intent: .tournamentEvent(player: 0, kind: .normalWin), at: 1)
            #expect(result.accepted)
            #expect(!result.events.contains(.matchFinished))
            tState = result.state
        }
        #expect(tState.roundNumber == 3)
        #expect(!tState.finished)

        // ruleVersion 1：只有旧 chaseEvent，不进入局规则 / 民间上限。
        let v1 = simpleState(players: 2, rules: enabled, ruleVersion: 1)
        #expect(v1.folkRulesConfig == nil)
        var v1State = v1
        for _ in 0..<2 {
            let result = reducer.reduce(
                state: v1State,
                intent: .chaseEvent(player: 0, kind: .normalWin), at: 1)
            #expect(result.accepted)
            #expect(!result.events.contains(.matchFinished))
            v1State = result.state
        }
        #expect(!v1State.finished)
        #expect(v1State.folkLimitReached == false)
    }

    @Test func simpleWinAutoRewardsNineBallAndNonWinDoesNot() {
        let ninePoints = rules(points: [0, 0, 2, 0, 0, 2, 0, 0, 3])

        // 2 人、上家付：普胜 4 分 + 9 号球 3 分。
        let two = simpleState(players: 2, rules: ninePoints)
        let win = transfer(two, player: 0, kind: .normalWin)
        #expect(win.accepted)
        #expect(win.state.playerPoints == [7, -7, 0, 0])
        #expect(win.state.lastFolkReward?.balls == [9])
        #expect(win.state.lastFolkReward?.deltas == [3, -3, 0, 0])

        // 3 人、allPay：常规普胜由上家付 4；9 号奖励其余两人各付 3。
        let threeAllPay = simpleState(
            players: 3,
            rules: rules(points: [0, 0, 2, 0, 0, 2, 0, 0, 3], allPay: true))
        let win3 = transfer(threeAllPay, player: 0, kind: .normalWin)
        #expect(win3.accepted)
        #expect(win3.state.playerPoints == [10, -3, -7, 0])
        #expect(win3.state.lastFolkReward?.deltas == [6, -3, -3, 0])

        // 非胜局（犯规）不自动加 9 号奖励。
        let foul = transfer(two, player: 0, kind: .foul)
        #expect(foul.accepted)
        #expect(foul.state.playerPoints == [-1, 1, 0, 0])
        #expect(foul.state.lastFolkReward == nil)

        // 简易模式（shotMode == false）下 opening 开关不抑制胜局 9 号奖励。
        let openingClosed = simpleState(
            players: 2,
            rules: rules(points: [0, 0, 2, 0, 0, 2, 0, 0, 3], opening: false))
        let winClosed = transfer(openingClosed, player: 0, kind: .normalWin)
        #expect(winClosed.accepted)
        #expect(winClosed.state.playerPoints == [7, -7, 0, 0])
        #expect(winClosed.state.lastFolkReward?.balls == [9])
    }

    // MARK: - 4. .folkReward 手动补奖 intent

    @Test func manualFolkRewardAcceptedOncePerBallAndRecords() throws {
        let state = simpleState(players: 2, rules: rules())

        let first = reducer.reduce(state: state, intent: .folkReward(player: 0, ball: 3), at: 1)
        #expect(first.accepted)
        #expect(first.state.playerPoints == [2, -2, 0, 0])
        #expect(first.state.folkRewardedBalls == [3])
        #expect(first.state.lastFolkReward?.balls == [3])
        guard case let .folkRewardApplied(player, ball, points, deltas) =
                try #require(first.events.first) else {
            Issue.record("missing folkRewardApplied event")
            return
        }
        #expect(player == 0 && ball == 3 && points == 2)
        #expect(deltas == [2, -2, 0, 0])

        // 同球重复被拒，状态不变。
        let duplicate = reducer.reduce(state: first.state,
                                       intent: .folkReward(player: 0, ball: 3), at: 2)
        #expect(!duplicate.accepted)
        #expect(duplicate.state == first.state)
        #expect(duplicate.events.isEmpty)

        // 另一颗指定球可再奖。
        let second = reducer.reduce(state: first.state,
                                    intent: .folkReward(player: 0, ball: 6), at: 3)
        #expect(second.accepted)
        #expect(second.state.playerPoints == [4, -4, 0, 0])
        #expect(second.state.folkRewardedBalls == [3, 6])

        // 非 1...8 球被拒（9 号只走胜局自动奖励）。
        for ball in [0, 9, -1] {
            let rejected = reducer.reduce(state: second.state,
                                          intent: .folkReward(player: 0, ball: ball), at: 4)
            #expect(!rejected.accepted, "ball \(ball) should be rejected")
            #expect(rejected.state == second.state)
        }
    }

    @Test func manualFolkRewardRejectedWhenDisabledWrongFamilyOrFinished() {
        // disabled：activeFolkRules 为 nil。
        let disabled = simpleState(rules: .disabledDefault)
        #expect(!reducer.reduce(state: disabled,
                                intent: .folkReward(player: 0, ball: 3), at: 1).accepted)

        // v2 但 ruleFamily == .tournament。
        let v2Tournament = simpleState(rules: rules(), ruleVersion: 2, family: .tournament)
        #expect(!reducer.reduce(state: v2Tournament,
                                intent: .folkReward(player: 0, ball: 3), at: 1).accepted)

        // v3 tournament。
        let v3Tournament = simpleState(rules: rules(), ruleVersion: 3, family: .tournament)
        #expect(!reducer.reduce(state: v3Tournament,
                                intent: .folkReward(player: 0, ball: 3), at: 1).accepted)

        // 已完赛。
        let finished = reducer.reduce(state: simpleState(rules: rules()),
                                      intent: .finishMatch, at: 1)
        #expect(finished.accepted)
        #expect(finished.state.finished)
        let afterFinish = reducer.reduce(state: finished.state,
                                         intent: .folkReward(player: 0, ball: 3), at: 2)
        #expect(!afterFinish.accepted)
        #expect(afterFinish.state == finished.state)
    }

    @Test func manualFolkRewardedBallsClearAfterRackEndAndCanBeRewardedAgain() {
        let state = simpleState(players: 2, rules: rules())
        let rewarded = reducer.reduce(state: state,
                                      intent: .folkReward(player: 0, ball: 3), at: 1)
        #expect(rewarded.accepted)
        #expect(rewarded.state.folkRewardedBalls == [3])

        let rackEnd = transfer(rewarded.state, player: 0, kind: .normalWin)
        #expect(rackEnd.accepted)
        #expect(rackEnd.state.folkRewardedBalls == [])

        let again = reducer.reduce(state: rackEnd.state,
                                   intent: .folkReward(player: 0, ball: 3), at: 3)
        #expect(again.accepted)
        #expect(again.state.folkRewardedBalls == [3])
    }

    // MARK: - 5. 逐杆 reducer

    @Test func shotPotRewardsDesignatedBallAndRecordsLastReward() throws {
        let state = shotState(size: 9, rules: rules())
        let result = reducer.reduce(
            state: state,
            intent: shotIntent(state, player: 0, kind: .pot, balls: [3]),
            at: 1
        )
        #expect(result.accepted)
        #expect(result.state.playerPoints == [2, -2, 0, 0])
        #expect(result.state.folkRewardedBalls == [3])
        #expect(result.state.lastFolkReward?.balls == [3])
        #expect(result.state.lastFolkReward?.deltas == [2, -2, 0, 0])
        #expect(result.state.table?.shots == 1)
        #expect(result.state.table?.owners[2] == 0)
        #expect(result.state.currentShooter == 0)

        guard case let .shotApplied(player, kind, balls, _, _, _, _, endsRound) =
                try #require(result.events.first) else {
            Issue.record("missing shotApplied event")
            return
        }
        #expect(player == 0 && kind == .pot && balls == [3] && !endsRound)
    }

    @Test func shotBreakSuppressionAndLaterShotReward() {
        // 规则关闭开球奖励：开球杆（table.shots == 0）不计奖，第二杆起计奖。
        let closed = shotState(size: 9, rules: rules(opening: false))

        let breakPot = reducer.reduce(
            state: closed,
            intent: shotIntent(closed, player: 0, kind: .pot, balls: [3]),
            at: 1
        )
        #expect(breakPot.accepted)
        #expect(breakPot.state.playerPoints == [0, 0, 0, 0])
        #expect(breakPot.state.lastFolkReward == nil)
        #expect(breakPot.state.folkRewardedBalls == [])

        let secondPot = reducer.reduce(
            state: breakPot.state,
            intent: shotIntent(breakPot.state, player: 0, kind: .pot, balls: [6]),
            at: 2
        )
        #expect(secondPot.accepted)
        #expect(secondPot.state.playerPoints == [2, -2, 0, 0])
        #expect(secondPot.state.lastFolkReward?.balls == [6])

        // 规则默认开启开球奖励：第一杆即计奖。
        let open = shotState(size: 9, rules: rules(opening: true))
        let openBreak = reducer.reduce(
            state: open,
            intent: shotIntent(open, player: 0, kind: .pot, balls: [3]),
            at: 1
        )
        #expect(openBreak.accepted)
        #expect(openBreak.state.playerPoints == [2, -2, 0, 0])
    }

    @Test func shotJoinPreviousOnlyChargesTheNewlyAddedBall() {
        // 3 号球 2 分、9 号球 3 分；上家付，2 人。
        let nineRules = rules(points: [0, 0, 2, 0, 0, 2, 0, 0, 3])
        let state = shotState(size: 9, rules: nineRules)

        // 第一杆正常打进 3 号并已计奖。
        let first = reducer.reduce(
            state: state,
            intent: shotIntent(state, player: 0, kind: .pot, balls: [3]),
            at: 1
        )
        #expect(first.accepted)
        #expect(first.state.playerPoints == [2, -2, 0, 0])
        #expect(first.state.table?.lastPot == [3])

        // 合并上一杆的 [3] 与 9 号结算：引擎先按 [3,9] 计全额，再冲回上一杆 [3]，
        // 净效果只对新增的 9 号球计奖（外加黄金九常规转分 4 分）。
        let joined = reducer.reduce(
            state: first.state,
            intent: shotIntent(first.state, player: 0, kind: .goldenNine,
                               balls: [3, 9], joinPrevious: true),
            at: 2
        )
        #expect(joined.accepted)
        // 2（首杆 3 号）+ 常规黄金九 [4,-4] + 9 号奖励 [3,-3] = [9,-9]；
        // 若 3 号被重复计奖会是 [11,-11]。
        #expect(joined.state.playerPoints == [9, -9, 0, 0])
        #expect(joined.state.folkRewardedBalls == [])
        #expect(joined.state.roundNumber == 2)
        #expect(joined.state.table?.shots == 0)
        // 记录口径保留合并杆毛额（用于替换上一杆流水）；确认页等增量预览只用新增球净额。
        #expect(joined.state.lastFolkReward?.balls == [3, 9])
        #expect(joined.state.lastFolkReward?.deltas == [5, -5, 0, 0])
        #expect(joined.state.lastFolkRewardNet?.balls == [9])
        #expect(joined.state.lastFolkRewardNet?.deltas == [3, -3, 0, 0])
        // 本次实际总分变化 = 净额奖励 + 黄金九转分，与预览 2 + 7 = 9 一致。
        #expect(joined.state.playerPoints[0] - first.state.playerPoints[0]
                == 4 + (joined.state.lastFolkRewardNet?.deltas[0] ?? 0))
    }

    @Test func specialFoulJoinPreviousCarriesThePottedRewardIntoTheFoulLedger() {
        // 首杆开球进球 3 号得 2 分，随后合并上一杆进黑九（特殊犯规、终局）。
        let nineRules = rules(points: [0, 0, 2, 0, 0, 2, 0, 0, 3])
        let state = shotState(size: 9, rules: nineRules)
        let first = reducer.reduce(
            state: state,
            intent: shotIntent(state, player: 0, kind: .pot, balls: [3]),
            at: 1
        )
        #expect(first.accepted)
        #expect(first.state.playerPoints == [2, -2, 0, 0])

        let foul = reducer.reduce(
            state: first.state,
            intent: shotIntent(
                first.state, player: 0, kind: .foul, balls: [3, 9],
                joinPrevious: true, penaltyAmount: 4, penaltyReceiver: .next,
                blackNine: true, endRack: true
            ),
            at: 2
        )
        #expect(foul.accepted)
        // 犯规罚 4 分：首杆 +2 保留，总分由 [2,-2] 变为 [-2,2]。
        #expect(foul.state.playerPoints == [-2, 2, 0, 0])
        #expect(foul.state.roundNumber == 2)
        // 记录口径必须结转首杆奖励，否则合并替换上一杆流水后总分对不上。
        #expect(foul.state.lastFolkReward?.balls == [3])
        #expect(foul.state.lastFolkReward?.deltas == [2, -2, 0, 0])
        #expect(foul.state.lastFolkRewardNet == nil)
        #expect(foul.state.carriedFoulReward == first.state.lastFolkReward)
        #expect(first.state.carriedFoulReward == nil)
        // 犯规流水记录的 delta = 罚分 -4 + 结转奖励 +2 = -2，与总分变化一致。
        guard case let .shotTransferred(player, kind, deltas, _, _, _, _, _, endsRound, _, _) =
                try? #require(foul.events.first) else {
            Issue.record("missing shotTransferred event")
            return
        }
        #expect(player == 0 && kind == .foul && endsRound)
        #expect(deltas[0] + (foul.state.lastFolkReward?.deltas[0] ?? 0) == -2)
    }

    @Test func joinedFoulUsesPrePotTableAndRejectsInterruptedPots() throws {
        let state = shotState(rules: rules(points: [0, 0, 2, 0, 0, 0, 0, 0, 0], opening: false))
        let miss = reducer.reduce(state: state, intent: shotIntent(state, player: 0, kind: .miss), at: 1)
        try #require(miss.accepted)
        let pot = reducer.reduce(state: miss.state, intent: shotIntent(miss.state, player: 1, balls: [3]), at: 2)
        try #require(pot.accepted)
        let foul = shotIntent(pot.state, player: 1, kind: .foul, balls: [3, 9], joinPrevious: true,
                              penaltyAmount: 4, penaltyReceiver: .next, endRack: true, blackGold: true)
        var restored = pot.state
        restored.lastFolkReward = nil
        restored.lastFolkRewardNet = nil
        let joined = reducer.reduce(state: restored, intent: foul, at: 3)
        try #require(joined.accepted)
        #expect(joined.state.carriedFoulReward?.delta(for: 1) == 2)
        #expect(joined.state.playerPoints[1] == pot.state.playerPoints[1] - 4)
        for kind in [NineBallShotKind.miss, .correct] {
            let interrupted = reducer.reduce(state: pot.state, intent: shotIntent(
                pot.state, player: 1, kind: kind, continuePlayer: 0), at: 3)
            try #require(interrupted.accepted)
            #expect(interrupted.state.table?.lastPot == nil)
            #expect(!reducer.reduce(state: interrupted.state, intent: foul, at: 4).accepted)
        }
    }

    @Test func shotWinAppliesNineRewardButLimitDoesNotAutoFinish() throws {
        let state = shotState(size: 9,
                              rules: rules(points: [0, 0, 2, 0, 0, 2, 0, 0, 3],
                                           rackLimit: 1))

        // 开球黄金九 [9]：常规黄金九 allPay 4 分 + 9 号民间奖励 3 分（上家付）。
        let result = reducer.reduce(
            state: state,
            intent: shotIntent(state, player: 0, kind: .goldenNine, balls: [9]),
            at: 1
        )
        #expect(result.accepted)
        #expect(result.state.playerPoints == [7, -7, 0, 0])
        #expect(result.state.lastFolkReward?.balls == [9])
        #expect(result.state.folkRewardedBalls == [])
        #expect(result.state.roundNumber == 2)
        #expect(result.state.table?.shots == 0)

        // 逐杆模式达到局数上限也不自动 finished，由局末面板确认。
        #expect(result.state.folkLimitReached)
        #expect(!result.state.finished)
        #expect(!result.events.contains(.matchFinished))
        guard case let .shotTransferred(_, _, deltas, _, _, _, _, _, endsRound, _, _) =
                try #require(result.events.first) else {
            Issue.record("missing shotTransferred event")
            return
        }
        #expect(endsRound)
        #expect(deltas == [4, -4, 0, 0])
    }

    @Test func shotPotWithoutEnabledRulesStillScoresButNoFolkReward() {
        let state = shotState(size: 9, rules: .disabledDefault)
        let result = reducer.reduce(
            state: state,
            intent: shotIntent(state, player: 0, kind: .pot, balls: [3]),
            at: 1
        )
        #expect(result.accepted)
        #expect(result.state.playerPoints == [0, 0, 0, 0])
        #expect(result.state.lastFolkReward == nil)
        #expect(result.state.folkRewardedBalls == [])
    }
    // MARK: - 时间上限（对齐鸿蒙 NineFolkRules）

    @Test func timeLimitFieldsClampDecodeAndDefaults() throws {
        let legacy = try #require(NineBallFolkRules.decode(jsonString: #"{"target":10}"#))
        #expect(legacy.timeLimitMinutes == 0)
        #expect(legacy.timeFinishCurrentRack == true)
        #expect(legacy.target == 10)
        #expect(legacy.hasLimit) // 旧数据只有目标分上限，不含时间上限
        let noLimit = try #require(NineBallFolkRules.decode(jsonString: #"{}"#))
        #expect(!noLimit.hasLimit)

        let clamped = NineBallFolkRules(timeLimitMinutes: -5)
        #expect(clamped.timeLimitMinutes == 0)
        #expect(NineBallFolkRules(timeLimitMinutes: 999).timeLimitMinutes == 360)

        let decoded = try #require(NineBallFolkRules.decode(
            jsonString: #"{"timeLimitMinutes":30,"timeFinishCurrentRack":false}"#))
        #expect(decoded.timeLimitMinutes == 30)
        #expect(!decoded.timeFinishCurrentRack)
        #expect(decoded.hasLimit)
        #expect(decoded.timeLimitSeconds == 1800)
        #expect(NineBallFolkRules.decode(any: decoded.dictionary) == decoded)
    }

    @Test func timeLimitExpiryAndFinishModes() {
        let finishRack = rules(timeLimitMinutes: 30, timeFinishCurrentRack: true)
        #expect(!finishRack.timeExpired(1799))
        #expect(finishRack.timeExpired(1800))
        #expect(!finishRack.shouldEndImmediately(1800))
        #expect(finishRack.remainingSeconds(60) == 1740)
        #expect(finishRack.limitReached(completedRacks: 1, scores: [0, 0], elapsedSeconds: 1800))
        #expect(!finishRack.limitReached(completedRacks: 1, scores: [0, 0], elapsedSeconds: 1799))

        let immediate = rules(timeLimitMinutes: 1, timeFinishCurrentRack: false)
        #expect(!immediate.shouldEndImmediately(59))
        #expect(immediate.shouldEndImmediately(60))
        #expect(immediate.limitReached(completedRacks: 1, scores: [0, 0], elapsedSeconds: 60))

        #expect(NineBallFolkRules.formatCountdown(5) == "00:05")
        #expect(NineBallFolkRules.formatCountdown(3661) == "1:01:01")
    }
}
