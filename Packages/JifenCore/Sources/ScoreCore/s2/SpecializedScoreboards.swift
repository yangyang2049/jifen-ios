import Foundation

// MARK: - Eight ball (race-to racks)

public struct EightBallState: Codable, Equatable, Sendable {
    public var leftPoints: Int
    public var rightPoints: Int
    public var leftCounts: [Int]
    public var rightCounts: [Int]
    public var targetPoints: Int
    public var finished: Bool
    public var handicapRacks: Int
    public var handicapBeneficiary: MatchSide?
    public var sidesSwapped: Bool
    /// 让球配置（独立于让局）；只影响展示，不改局分/起始分/完赛判定。旧档缺失为 nil。
    public var ballHandicap: EightBallBallHandicap?

    private enum CodingKeys: String, CodingKey {
        case leftPoints, rightPoints, leftCounts, rightCounts, targetPoints, finished
        case handicapRacks, handicapBeneficiary, sidesSwapped, ballHandicap
    }

    public init(
        leftPoints: Int,
        rightPoints: Int,
        leftCounts: [Int],
        rightCounts: [Int],
        targetPoints: Int,
        finished: Bool,
        handicapRacks: Int,
        handicapBeneficiary: MatchSide?,
        sidesSwapped: Bool = false,
        ballHandicap: EightBallBallHandicap? = nil
    ) {
        self.leftPoints = leftPoints
        self.rightPoints = rightPoints
        self.leftCounts = leftCounts
        self.rightCounts = rightCounts
        self.targetPoints = targetPoints
        self.finished = finished
        self.handicapRacks = handicapRacks
        self.handicapBeneficiary = handicapBeneficiary
        self.sidesSwapped = sidesSwapped
        self.ballHandicap = ballHandicap
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            leftPoints: try container.decode(Int.self, forKey: .leftPoints),
            rightPoints: try container.decode(Int.self, forKey: .rightPoints),
            leftCounts: try container.decode([Int].self, forKey: .leftCounts),
            rightCounts: try container.decode([Int].self, forKey: .rightCounts),
            targetPoints: try container.decode(Int.self, forKey: .targetPoints),
            finished: try container.decode(Bool.self, forKey: .finished),
            handicapRacks: try container.decodeIfPresent(Int.self, forKey: .handicapRacks) ?? 0,
            handicapBeneficiary: try container.decodeIfPresent(MatchSide.self, forKey: .handicapBeneficiary),
            sidesSwapped: try container.decodeIfPresent(Bool.self, forKey: .sidesSwapped) ?? false,
            ballHandicap: try container.decodeIfPresent(EightBallBallHandicap.self, forKey: .ballHandicap)
        )
    }

    public static func initial(
        targetPoints: Int = 9,
        handicapRacks: Int = 0,
        handicapBeneficiary: MatchSide? = nil,
        ballHandicap: EightBallBallHandicap? = nil
    ) -> Self {
        let target = min(99, max(1, targetPoints))
        let handicap = min(max(0, handicapRacks), max(0, target - 1))
        return .init(
            leftPoints: handicapBeneficiary == .left ? handicap : 0,
            rightPoints: handicapBeneficiary == .right ? handicap : 0,
            leftCounts: Array(repeating: 0, count: 15),
            rightCounts: Array(repeating: 0, count: 15),
            targetPoints: target,
            finished: false,
            handicapRacks: handicap,
            handicapBeneficiary: handicapBeneficiary,
            sidesSwapped: false,
            ballHandicap: ballHandicap
        )
    }

    public func canAdjustRacks(side: MatchSide, delta: Int) -> Bool {
        guard delta != 0 else { return false }
        let current = side == .left ? leftPoints : rightPoints
        let minimum = handicapBeneficiary == side ? handicapRacks : 0
        let next = current + delta
        return next >= minimum && next <= max(0, targetPoints - 1)
    }
}

public enum EightBallIntent: Codable, Equatable, Sendable {
    case addRack(MatchSide)
    case applyPot(side: MatchSide, ball: Int)
    case adminAdjust(left: Int, right: Int)
    case exchangeSides
    case reset
    case finishMatch
}

public enum EightBallEvent: Codable, Equatable, Sendable {
    case rackWon(MatchSide)
    case ballPotted(side: MatchSide, ball: Int)
    case adminAdjusted
    case sidesExchanged
    case reset
    case matchFinished
}

public struct EightBallReducer: DomainReducer {
    public init() {}

    public func reduce(state: EightBallState, intent: EightBallIntent, at epochMilliseconds: Int64) -> ReduceResult<EightBallState, EightBallEvent> {
        if state.finished {
            switch intent {
            case .adminAdjust, .reset: break
            default: return .rejected(state: state, reason: "Already finished")
            }
        }
        var next = state
        switch intent {
        case .addRack(let side):
            if side == .left { next.leftPoints += 1 } else { next.rightPoints += 1 }
            next.finished = next.leftPoints >= next.targetPoints || next.rightPoints >= next.targetPoints
            return .init(state: next, events: [.rackWon(side)])
        case .applyPot(let side, let ball):
            guard (1 ... 15).contains(ball) else { return .rejected(state: state, reason: "Invalid ball number") }
            if side == .left {
                next.leftCounts[ball - 1] += 1
                next.leftPoints += 1
            } else {
                next.rightCounts[ball - 1] += 1
                next.rightPoints += 1
            }
            next.finished = next.leftPoints >= next.targetPoints || next.rightPoints >= next.targetPoints
            return .init(state: next, events: [.ballPotted(side: side, ball: ball)])
        case .adminAdjust(let left, let right):
            let maximum = max(0, state.targetPoints - 1)
            let leftMinimum = state.handicapBeneficiary == .left ? state.handicapRacks : 0
            let rightMinimum = state.handicapBeneficiary == .right ? state.handicapRacks : 0
            guard left >= leftMinimum, left <= maximum,
                  right >= rightMinimum, right <= maximum else {
                return .rejected(state: state, reason: "Rack score overflow")
            }
            next.leftPoints = left
            next.rightPoints = right
            next.finished = false
            return .init(state: next, events: [.adminAdjusted])
        case .exchangeSides:
            next.sidesSwapped.toggle()
            return .init(state: next, events: [.sidesExchanged])
        case .reset:
            return .init(state: .initial(targetPoints: state.targetPoints, handicapRacks: state.handicapRacks, handicapBeneficiary: state.handicapBeneficiary, ballHandicap: state.ballHandicap), events: [.reset])
        case .finishMatch:
            next.finished = true
            return .init(state: next, events: [.matchFinished])
        }
    }
}

// MARK: - Nine-ball chase points (2-4 players)

public enum NineBallRuleFamily: String, Codable, CaseIterable, Sendable { case folk, tournament }
public enum NineBallPointScheme: String, Codable, CaseIterable, Sendable { case standard = "14710", classic = "1357" }
public enum NineBallBreakRule: String, Codable, CaseIterable, Sendable { case winner, alternate }

public enum NineBallFolkBreakRule: String, Codable, CaseIterable, Sendable {
    case winner, next, goldOnly = "gold_only"

    public static func resolve(_ rule: Self?, goldRetainsBreak: Bool) -> Self {
        rule ?? (goldRetainsBreak ? .goldOnly : .next)
    }
}

public struct NineBallChaseConfig: Codable, Equatable, Sendable {
    public var bigGold: Int
    public var smallGold: Int
    public var goldenNine: Int
    public var normalWin: Int
    public var ballInHand: Int
    public var foul: Int
    public var smallGoldAllPay: Bool
    public var goldRetainsBreak: Bool
    // Older sessions have only the gold toggle, even when breakRule contains "winner".
    public var folkBreakRule: NineBallFolkBreakRule?
    public var effectiveFolkBreakRule: NineBallFolkBreakRule {
        get { .resolve(folkBreakRule, goldRetainsBreak: goldRetainsBreak) }
        set {
            folkBreakRule = newValue
            goldRetainsBreak = newValue != .next
        }
    }
    public var ruleFamily: NineBallRuleFamily
    public var pointScheme: NineBallPointScheme
    public var handoffEnabled: Bool
    /// C+ optional doubling-after-handoff switch. Absent on legacy configs => false.
    public var handoffDoubleEnabled: Bool?
    public var thirdFoul: Int
    public var breakRule: NineBallBreakRule
    public var totalRacks: Int
    /// Optional so sessions recorded before custom penalties decode as legacy
    /// (no explicit rules stored); setup always writes the selected rules.
    public var penaltyRules: NineBallPenaltyRules?
    /// Folk shot tracking rack size: 4, 6 or 9; nil/absent disables shot mode.
    public var shotBallCount: Int?
    /// Folk designated-ball bonus rules; nil/absent keeps legacy scoring.
    public var folkRules: NineBallFolkRules?

    public init(bigGold: Int = 10, smallGold: Int = 7, goldenNine: Int = 4, normalWin: Int = 4, ballInHand: Int = 1, foul: Int = 1, smallGoldAllPay: Bool = false, goldRetainsBreak: Bool = true, folkBreakRule: NineBallFolkBreakRule? = nil, ruleFamily: NineBallRuleFamily = .folk, pointScheme: NineBallPointScheme = .standard, handoffEnabled: Bool = true, handoffDoubleEnabled: Bool? = nil, thirdFoul: Int = 2, breakRule: NineBallBreakRule = .winner, totalRacks: Int = 10, penaltyRules: NineBallPenaltyRules? = nil, shotBallCount: Int? = nil, folkRules: NineBallFolkRules? = nil) {
        self.bigGold = Self.point(bigGold); self.smallGold = Self.point(smallGold)
        self.goldenNine = Self.point(goldenNine); self.normalWin = Self.point(normalWin)
        self.ballInHand = Self.point(ballInHand); self.foul = Self.point(foul)
        self.smallGoldAllPay = smallGoldAllPay; self.goldRetainsBreak = goldRetainsBreak
        self.folkBreakRule = folkBreakRule
        self.ruleFamily = ruleFamily; self.pointScheme = pointScheme; self.handoffEnabled = handoffEnabled
        self.handoffDoubleEnabled = handoffDoubleEnabled
        self.thirdFoul = Self.point(thirdFoul); self.breakRule = breakRule; self.totalRacks = Self.point(totalRacks)
        self.penaltyRules = penaltyRules?.normalized
        self.shotBallCount = NineBallShotRules.normalizedSize(shotBallCount)
        self.folkRules = folkRules?.normalized
    }
    public static func preset(_ scheme: NineBallPointScheme = .standard, family: NineBallRuleFamily = .folk) -> Self {
        scheme == .classic && family == .folk
            ? .init(bigGold: 7, smallGold: 5, goldenNine: 3, normalWin: 3, folkBreakRule: .winner, pointScheme: scheme)
            : .init(folkBreakRule: family == .folk ? .winner : nil, ruleFamily: family)
    }
    public var normalized: Self {
        .init(bigGold: bigGold, smallGold: smallGold, goldenNine: goldenNine, normalWin: normalWin,
              ballInHand: ballInHand, foul: foul, smallGoldAllPay: smallGoldAllPay,
              goldRetainsBreak: goldRetainsBreak, folkBreakRule: folkBreakRule, ruleFamily: ruleFamily, pointScheme: pointScheme,
              handoffEnabled: handoffEnabled, handoffDoubleEnabled: handoffDoubleEnabled,
              thirdFoul: thirdFoul, breakRule: breakRule, totalRacks: totalRacks,
              penaltyRules: penaltyRules, shotBallCount: shotBallCount, folkRules: folkRules)
    }
    public var maximumRackSwing: Int { 2 * foul + max(bigGold, smallGold, normalWin, thirdFoul) }
    private static func point(_ value: Int) -> Int { min(99, max(1, value)) }
    private enum CodingKeys: String, CodingKey {
        case bigGold, smallGold, goldenNine, normalWin, ballInHand, foul, smallGoldAllPay, goldRetainsBreak, folkBreakRule
        case ruleFamily, pointScheme, handoffEnabled, handoffDoubleEnabled, thirdFoul, breakRule, totalRacks, penaltyRules, shotBallCount, folkRules
    }
    public init(from decoder: Decoder) throws {
        let v = try decoder.container(keyedBy: CodingKeys.self)
        self.init(bigGold: try v.decode(Int.self, forKey: .bigGold), smallGold: try v.decode(Int.self, forKey: .smallGold),
                  goldenNine: try v.decode(Int.self, forKey: .goldenNine), normalWin: try v.decode(Int.self, forKey: .normalWin),
                  ballInHand: try v.decode(Int.self, forKey: .ballInHand), foul: try v.decode(Int.self, forKey: .foul),
                  smallGoldAllPay: try v.decodeIfPresent(Bool.self, forKey: .smallGoldAllPay) ?? false,
                  goldRetainsBreak: try v.decodeIfPresent(Bool.self, forKey: .goldRetainsBreak) ?? true,
                  folkBreakRule: try v.decodeIfPresent(NineBallFolkBreakRule.self, forKey: .folkBreakRule),
                  ruleFamily: try v.decodeIfPresent(NineBallRuleFamily.self, forKey: .ruleFamily) ?? .folk,
                  pointScheme: try v.decodeIfPresent(NineBallPointScheme.self, forKey: .pointScheme) ?? .standard,
                  handoffEnabled: try v.decodeIfPresent(Bool.self, forKey: .handoffEnabled) ?? true,
                  handoffDoubleEnabled: try v.decodeIfPresent(Bool.self, forKey: .handoffDoubleEnabled),
                  thirdFoul: try v.decodeIfPresent(Int.self, forKey: .thirdFoul) ?? 2,
                  breakRule: try v.decodeIfPresent(NineBallBreakRule.self, forKey: .breakRule) ?? .winner,
                  totalRacks: try v.decodeIfPresent(Int.self, forKey: .totalRacks) ?? 10,
                  penaltyRules: try v.decodeIfPresent(NineBallPenaltyRules.self, forKey: .penaltyRules),
                  shotBallCount: try v.decodeIfPresent(Int.self, forKey: .shotBallCount),
                  folkRules: try v.decodeIfPresent(NineBallFolkRules.self, forKey: .folkRules))
    }
}

public enum NineBallChaseKind: String, Codable, CaseIterable, Equatable, Sendable {
    case bigGold = "big_gold"
    case smallGold = "small_gold"
    case goldenNine = "golden_nine"
    case normalWin = "normal_win"
    case ballInHand = "ball_in_hand"
    case foul
    /// A non-scoring choice of who continues. The legacy ball_in_hand slot is never reused.
    case handoff

    public static let legacyKinds: [Self] = [.bigGold, .smallGold, .goldenNine, .normalWin, .ballInHand, .foul]
    public static let transferKinds: [Self] = [.bigGold, .smallGold, .goldenNine, .normalWin, .handoff, .foul]

    public var endsRack: Bool {
        self == .bigGold || self == .smallGold || self == .goldenNine || self == .normalWin
    }
}

public struct NineBallChaseState: Codable, Equatable, Sendable {
    public var playerCount: Int
    public var playerPoints: [Int]
    public var playerCounts: [[Int]]
    public var config: NineBallChaseConfig
    public var finished: Bool
    /// Display names for up to 4 players. Empty slots use UI defaults.
    public var playerNames: [String]
    /// Presentation-only side placement for two-player chase. Player identity,
    /// scores and event counts always remain in logical player order.
    public var sidesSwapped: Bool
    /// Missing on persisted sessions means legacy cumulative scoring, never an implicit upgrade.
    public var ruleVersion: Int
    public var roundNumber: Int
    public var breakerPlayer: Int
    /// The configured opening breaker, kept separately from the current rack.
    public var initialBreakerPlayer: Int
    public var currentShooter: Int?
    /// C+ live handoff whose recipient is still on the same uninterrupted visit.
    /// `pendingHandoffTo` always mirrors `currentShooter` while the visit is live.
    public var pendingHandoffFrom: Int?
    public var pendingHandoffTo: Int?
    public var pendingHandoffRound: Int?

    public var rackFouls: [Int]
    /// Authoritative shot-by-shot table for folk shot mode (4/6/9-ball). Nil when shot tracking is off.
    public var table: NineBallShotTable?
    /// Designated balls already rewarded in the current rack.
    public var folkRewardedBalls: [Int]
    /// Reward applied by the last accepted intent; transient metadata for record projection.
    /// 合并上一杆时按记录口径保存整杆毛额（含被替换的上一杆奖励），保证动作流水与总分一致。
    public var lastFolkReward: NineBallFolkReward?
    /// 本次动作实际计入总分的净奖励（合并上一杆时仅为新增球）。仅用于确认页等增量预览，
    /// 不写入记录流水，避免毛额/净额混用导致预览算式与总分变化不一致。
    public var lastFolkRewardNet: NineBallFolkReward?
    /// 特殊犯规合并上一杆时，流水保留已得奖励，罚分预览只展示，不能再次计分。
    public var carriedFoulReward: NineBallFolkReward? {
        lastFolkRewardNet == nil ? lastFolkReward : nil
    }
    public var isTournament: Bool { ruleVersion == 3 && config.ruleFamily == .tournament }
    /// Folk designated-ball and end-condition config (may be disabled for bonuses
    /// while still carrying rack/target limits).
    public var folkRulesConfig: NineBallFolkRules? {
        guard usesRackRules, !isTournament, config.ruleFamily == .folk,
              let rules = config.folkRules?.normalized else { return nil }
        return rules
    }
    public var activeFolkRules: NineBallFolkRules? {
        guard let rules = folkRulesConfig, rules.enabled else { return nil }
        return rules
    }
    /// True once a completed rack meets the configured rack limit or target.
    public var folkLimitReached: Bool {
        folkLimitReached(elapsedSeconds: 0)
    }
    /// Rack/target/time limit check, mirroring HarmonyOS `folkLimit`.
    public func folkLimitReached(elapsedSeconds: Int) -> Bool {
        guard let rules = folkRulesConfig, rules.hasLimit else { return false }
        return rules.limitReached(completedRacks: max(0, roundNumber - 1),
                                  scores: Array(playerPoints.prefix(playerCount)),
                                  elapsedSeconds: elapsedSeconds)
    }
    public var folkRewardNumbers: [Int] {
        activeFolkRules?.rewardNumbers(size: table?.size) ?? []
    }
    public func folkReward(
        for balls: [Int], player: Int, opening: Bool, shotMode: Bool = false
    ) -> NineBallFolkReward? {
        guard let rules = activeFolkRules else { return nil }
        return rules.reward(
            size: shotMode ? table?.size : nil,
            count: playerCount,
            player: player,
            balls: balls,
            opening: opening,
            shotMode: shotMode
        )
    }
    public var usesRackRules: Bool { ruleVersion == 2 || ruleVersion == 3 }
    /// Opening breaker selection is only offered before the first scoring
    /// event or shot assignment in rack 1 of a rack-rule session.
    public var canChooseOpeningBreaker: Bool {
        usesRackRules && roundNumber == 1 && !finished && currentShooter == nil
            && playerPoints.allSatisfy { $0 == 0 }
            && playerCounts.allSatisfy { $0.allSatisfy { $0 == 0 } }
            && rackFouls.allSatisfy { $0 == 0 }
    }
    public var scoringKinds: [NineBallChaseKind] {
        if ruleVersion == 1 { return NineBallChaseKind.legacyKinds }
        if isTournament { return [.bigGold, .smallGold, .normalWin, .foul] }
        return NineBallChaseKind.transferKinds.filter { ruleVersion == 2 || config.handoffEnabled || $0 != .handoff }
    }

    public init(
        playerCount: Int,
        playerPoints: [Int],
        playerCounts: [[Int]],
        config: NineBallChaseConfig,
        finished: Bool,
        playerNames: [String] = [],
        sidesSwapped: Bool = false,
        ruleVersion: Int = 2,
        roundNumber: Int = 1,
        breakerPlayer: Int = 0,
        initialBreakerPlayer: Int? = nil,
        currentShooter: Int? = nil,
        pendingHandoffFrom: Int? = nil,
        pendingHandoffTo: Int? = nil,
        pendingHandoffRound: Int? = nil,
        rackFouls: [Int] = [],
        table: NineBallShotTable? = nil,
        folkRewardedBalls: [Int] = [],
        lastFolkReward: NineBallFolkReward? = nil,
        lastFolkRewardNet: NineBallFolkReward? = nil
    ) {
        let normalizedPlayerCount = ruleVersion == 3 && config.ruleFamily == .tournament ? 2 : min(4, max(2, playerCount))
        self.playerCount = normalizedPlayerCount
        self.ruleVersion = max(1, ruleVersion)
        self.roundNumber = max(1, roundNumber)
        self.breakerPlayer = (0..<self.playerCount).contains(breakerPlayer) ? breakerPlayer : 0
        self.initialBreakerPlayer = (0..<self.playerCount).contains(initialBreakerPlayer ?? breakerPlayer) ? (initialBreakerPlayer ?? breakerPlayer) : 0
        self.currentShooter = currentShooter.flatMap { (0..<normalizedPlayerCount).contains($0) ? $0 : nil }
        if let from = pendingHandoffFrom, let to = pendingHandoffTo, let handoffRound = pendingHandoffRound,
           (0..<normalizedPlayerCount).contains(from), (0..<normalizedPlayerCount).contains(to), from != to,
           handoffRound >= 1 {
            self.pendingHandoffFrom = from
            self.pendingHandoffTo = to
            self.pendingHandoffRound = handoffRound
        } else {
            self.pendingHandoffFrom = nil
            self.pendingHandoffTo = nil
            self.pendingHandoffRound = nil
        }
        self.playerPoints = Array((playerPoints + Array(repeating: 0, count: 4)).prefix(4))
        let count = self.ruleVersion == 1 ? 6 : 7
        self.playerCounts = (0..<4).map { index in
            let source = playerCounts[safe: index] ?? []
            return Array((source + Array(repeating: 0, count: count)).prefix(count))
        }
        self.rackFouls = (0..<4).map { min(2, max(0, rackFouls[safe: $0] ?? 0)) }
        self.config = config.normalized
        self.table = table
        self.folkRewardedBalls = Array(Set(folkRewardedBalls.filter { (1...9).contains($0) })).sorted()
        self.lastFolkReward = lastFolkReward
        self.lastFolkRewardNet = lastFolkRewardNet
        self.finished = finished
        self.playerNames = Self.normalizedNames(playerNames)
        self.sidesSwapped = sidesSwapped
    }

    public static func initial(
        config: NineBallChaseConfig = .init(),
        playerCount: Int = 2,
        playerNames: [String] = [],
        ruleVersion: Int = 2,
        breakerPlayer: Int = 0
    ) -> Self {
        .init(
            playerCount: playerCount,
            playerPoints: Array(repeating: 0, count: 4),
            playerCounts: Array(repeating: Array(repeating: 0, count: ruleVersion == 1 ? 6 : 7), count: 4),
            config: config,
            finished: false,
            playerNames: playerNames,
            ruleVersion: ruleVersion,
            breakerPlayer: breakerPlayer,
            table: ruleVersion >= 2 && !(ruleVersion == 3 && config.ruleFamily == .tournament)
                ? NineBallShotTable.start(config.shotBallCount) : nil
        )
    }

    public var leftPoints: Int { playerPoints[safe: 0] ?? 0 }
    public var rightPoints: Int { playerPoints[safe: 1] ?? 0 }

    public func resolvedName(at index: Int, fallback: String? = nil) -> String {
        let trimmed = playerNames[safe: index]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmed.isEmpty { return trimmed }
        if let fallback, !fallback.isEmpty { return fallback }
        return "P\(index + 1)"
    }

    private static func normalizedNames(_ names: [String]) -> [String] {
        (0..<4).map { index in
            guard names.indices.contains(index) else { return "" }
            return names[index].trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case playerCount, playerPoints, playerCounts, config, finished, playerNames, sidesSwapped
        case ruleVersion, roundNumber, breakerPlayer, initialBreakerPlayer, currentShooter
        case pendingHandoffFrom, pendingHandoffTo, pendingHandoffRound, rackFouls, table, folkRewardedBalls
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            playerCount: try container.decode(Int.self, forKey: .playerCount),
            playerPoints: try container.decode([Int].self, forKey: .playerPoints),
            playerCounts: try container.decode([[Int]].self, forKey: .playerCounts),
            config: try container.decode(NineBallChaseConfig.self, forKey: .config),
            finished: try container.decode(Bool.self, forKey: .finished),
            playerNames: try container.decodeIfPresent([String].self, forKey: .playerNames) ?? [],
            sidesSwapped: try container.decodeIfPresent(Bool.self, forKey: .sidesSwapped) ?? false,
            ruleVersion: try container.decodeIfPresent(Int.self, forKey: .ruleVersion) ?? 1,
            roundNumber: try container.decodeIfPresent(Int.self, forKey: .roundNumber) ?? 1,
            breakerPlayer: try container.decodeIfPresent(Int.self, forKey: .breakerPlayer) ?? 0,
            initialBreakerPlayer: try container.decodeIfPresent(Int.self, forKey: .initialBreakerPlayer) ?? 0,
            currentShooter: try container.decodeIfPresent(Int.self, forKey: .currentShooter),
            pendingHandoffFrom: try container.decodeIfPresent(Int.self, forKey: .pendingHandoffFrom),
            pendingHandoffTo: try container.decodeIfPresent(Int.self, forKey: .pendingHandoffTo),
            pendingHandoffRound: try container.decodeIfPresent(Int.self, forKey: .pendingHandoffRound),
            rackFouls: try container.decodeIfPresent([Int].self, forKey: .rackFouls) ?? [],
            table: try container.decodeIfPresent(NineBallShotTable.self, forKey: .table),
            folkRewardedBalls: try container.decodeIfPresent([Int].self, forKey: .folkRewardedBalls) ?? []
        )
    }
}

public enum NineBallPenaltyReceiver: String, Codable, CaseIterable, Hashable, Sendable {
    case next, prev, all, opposite
}

public enum NineBallChaseIntent: Codable, Equatable, Sendable {
    /// Only valid for legacy sessions. New sessions require the transfer intent.
    case chaseEvent(player: Int, kind: NineBallChaseKind)
    /// `handoffInterrupted` marks a score-only win after the recipient's visit
    /// was interrupted by a turn change; such a win settles at normal rates.
    case chaseTransfer(player: Int, kind: NineBallChaseKind, payer: Int?, continuePlayer: Int?,
                       handoffInterrupted: Bool? = false)
    /// A foul carrying an explicit room penalty amount and recipient. HarmonyOS
    /// rooms encode these on `chase_transfer` / `chase_event`; older iOS peers
    /// only ever paid the configured foul to the next seat.
    case penaltyFoul(player: Int, amount: Int, receiver: NineBallPenaltyReceiver, blackNine: Bool)
    case tournamentEvent(player: Int, kind: NineBallChaseKind)
    // A distinct wire case prevents older reducers from silently dropping the rack check.
    case checkedChaseTransfer(
        player: Int, kind: NineBallChaseKind, payer: Int?, continuePlayer: Int?,
        roundNumber: Int, breakerPlayer: Int, handoffInterrupted: Bool? = false
    )
    case checkedTournamentEvent(player: Int, kind: NineBallChaseKind, roundNumber: Int, breakerPlayer: Int)
    case checkedSetBreaker(player: Int, roundNumber: Int, breakerPlayer: Int)

    /// Android-compatible full transfer carrying rack context and optional shot table updates.
    case shotTransfer(
        player: Int, kind: NineBallShotKind, payer: Int?, continuePlayer: Int?,
        shotBalls: [Int]?, joinPrevious: Bool, penaltyAmount: Int?,
        penaltyReceiver: NineBallPenaltyReceiver?, penaltyName: String?, blackNine: Bool,
        overrideShotWin: Bool, roundNumber: Int, breakerPlayer: Int,
        blackGold: Bool? = nil, endRack: Bool? = nil, handoffInterrupted: Bool? = false
    )

    public func checkingRack(roundNumber: Int, breakerPlayer: Int) -> Self {
        switch self {
        case .chaseTransfer(let player, let kind, let payer, let continuePlayer, let interrupted):
            return .checkedChaseTransfer(player: player, kind: kind, payer: payer, continuePlayer: continuePlayer,
                                         roundNumber: roundNumber, breakerPlayer: breakerPlayer,
                                         handoffInterrupted: interrupted)
        case .tournamentEvent(let player, let kind):
            return .checkedTournamentEvent(player: player, kind: kind, roundNumber: roundNumber, breakerPlayer: breakerPlayer)
        case .setBreaker(let player):
            return .checkedSetBreaker(player: player, roundNumber: roundNumber, breakerPlayer: breakerPlayer)
        default:
            return self
        }
    }
    case setBreaker(player: Int)
    /// Local opening selection: updates both the current and configured
    /// opening breaker. Room / linked peers continue using `setBreaker`.
    case setOpeningBreaker(player: Int)
    case deltaTotal(player: Int, delta: Int)
    /// Simple (non-shot) folk scoring: award a designated ball once per rack.
    case folkReward(player: Int, ball: Int)
    case adminSetTotals(left: Int, right: Int)
    case adminCorrect(playerNames: [String], playerPoints: [Int])
    case exchangeSides
    case resetScores
    case finishMatch
}

public enum NineBallChaseEvent: Codable, Equatable, Sendable {
    case chaseApplied(player: Int, scorePlayer: Int, kind: NineBallChaseKind, delta: Int)
    case totalsAdjusted
    case sidesExchanged
    case matchFinished
    case chaseTransferred(player: Int, kind: NineBallChaseKind, deltas: [Int], payer: Int?, continuePlayer: Int?, roundBefore: Int, breakerBefore: Int, nextBreaker: Int, handoffDoubled: Bool? = false)
    case breakerChanged(player: Int)
    case shotApplied(player: Int, kind: NineBallShotKind, balls: [Int], continuePlayer: Int?, roundBefore: Int, breakerBefore: Int, nextBreaker: Int, endsRound: Bool)
    case shotTransferred(player: Int, kind: NineBallShotKind, deltas: [Int], payer: Int?, continuePlayer: Int?, roundBefore: Int, breakerBefore: Int, nextBreaker: Int, endsRound: Bool, penaltyName: String?, handoffDoubled: Bool? = false)
    case folkRewardApplied(player: Int, ball: Int, points: Int, deltas: [Int])
}

public struct NineBallChaseReducer: DomainReducer {
    public init() {}

    public func reduce(state: NineBallChaseState, intent: NineBallChaseIntent, at epochMilliseconds: Int64) -> ReduceResult<NineBallChaseState, NineBallChaseEvent> {
        guard (1...3).contains(state.ruleVersion) else {
            return .rejected(state: state, reason: "Unsupported nine-ball rule version")
        }
        if state.finished {
            switch intent {
            case .adminSetTotals, .resetScores: break
            default: return .rejected(state: state, reason: "Already finished")
            }
        }
        var next = normalized(state)
        next.lastFolkReward = nil
        next.lastFolkRewardNet = nil
        switch intent {
        case .resetScores:
            next.playerPoints = Array(repeating: 0, count: 4)
            next.playerCounts = Array(repeating: Array(repeating: 0, count: next.ruleVersion == 1 ? 6 : 7), count: 4)
            next.finished = false
            next.sidesSwapped = false
            next.roundNumber = 1
            next.breakerPlayer = next.initialBreakerPlayer
            next.currentShooter = nil
            next.pendingHandoffFrom = nil
            next.pendingHandoffTo = nil
            next.pendingHandoffRound = nil
            next.rackFouls = Array(repeating: 0, count: 4)
            next.table = state.table.map { NineBallShotTable(size: $0.size) }
            next.folkRewardedBalls = []
            return .init(state: next, events: [.totalsAdjusted])
        case .penaltyFoul(let player, let amount, let receiver, let blackNine):
            return penaltyFoul(state: next, player: player, amount: amount, receiver: receiver, blackNine: blackNine)
        case .shotTransfer(let player, let kind, let payer, let continuePlayer, let shotBalls, let joinPrevious,
                           let penaltyAmount, let penaltyReceiver, let penaltyName, let blackNine,
                           let overrideShotWin, let roundNumber, let breakerPlayer, let blackGold, let endRack,
                           let handoffInterrupted):
            return shotTransfer(state: next, player: player, kind: kind, payer: payer, continuePlayer: continuePlayer,
                                shotBalls: shotBalls, joinPrevious: joinPrevious, penaltyAmount: penaltyAmount,
                                penaltyReceiver: penaltyReceiver, penaltyName: penaltyName, blackNine: blackNine,
                                overrideShotWin: overrideShotWin, roundNumber: roundNumber, breakerPlayer: breakerPlayer,
                                blackGold: blackGold ?? false, endRack: endRack ?? false,
                                handoffInterrupted: handoffInterrupted ?? false,
                                previousActionReward: state.lastFolkReward)
        case .chaseEvent(let player, let kind):
            guard next.ruleVersion == 1 else { return .rejected(state: state, reason: "Rule v2 requires a transfer event") }
            guard (0 ..< next.playerCount).contains(player) else { return .rejected(state: state, reason: "Invalid player") }
            let configured = delta(for: kind, config: next.config)
            guard configured != 0 else { return .rejected(state: state, reason: "Invalid point value") }
            let scorePlayer = kind == .foul && next.playerCount == 2 ? (player == 0 ? 1 : 0) : player
            let scoreDelta = kind == .foul && next.playerCount > 2 ? -configured : configured
            guard let kindIndex = NineBallChaseKind.allCases.firstIndex(of: kind) else {
                return .rejected(state: state, reason: "Invalid event kind")
            }
            next.playerPoints[scorePlayer] += scoreDelta
            next.playerCounts[player][kindIndex] += 1
            return .init(state: next, events: [.chaseApplied(player: player, scorePlayer: scorePlayer, kind: kind, delta: scoreDelta)])
        case .chaseTransfer(let player, let kind, let payer, let continuePlayer, let interrupted):
            guard next.usesRackRules, !next.isTournament else { return .rejected(state: state, reason: "Session requires its own scoring intent") }
            return transfer(state: next, player: player, kind: kind, payer: payer, continuePlayer: continuePlayer,
                            handoffInterrupted: interrupted ?? false)
        case .tournamentEvent(let player, let kind):
            return tournament(state: next, player: player, kind: kind)
        case .checkedChaseTransfer(let player, let kind, let payer, let continuePlayer, let round, let breaker, let interrupted):
            guard round == next.roundNumber, breaker == next.breakerPlayer else {
                return .rejected(state: state, reason: "Nine-ball rack changed")
            }
            guard next.usesRackRules, !next.isTournament else { return .rejected(state: state, reason: "Session requires its own scoring intent") }
            return transfer(state: next, player: player, kind: kind, payer: payer, continuePlayer: continuePlayer,
                            handoffInterrupted: interrupted ?? false)
        case .checkedTournamentEvent(let player, let kind, let round, let breaker):
            guard round == next.roundNumber, breaker == next.breakerPlayer else {
                return .rejected(state: state, reason: "Nine-ball rack changed")
            }
            return tournament(state: next, player: player, kind: kind)
        case .setBreaker(let player), .checkedSetBreaker(let player, _, _):
            if case .checkedSetBreaker(_, let round, let breaker) = intent,
               round != next.roundNumber || breaker != next.breakerPlayer {
                return .rejected(state: state, reason: "Nine-ball rack changed")
            }
            guard next.usesRackRules, (0..<next.playerCount).contains(player) else {
                return .rejected(state: state, reason: "Invalid breaker")
            }
            next.breakerPlayer = player
            next.pendingHandoffFrom = nil
            next.pendingHandoffTo = nil
            next.pendingHandoffRound = nil
            next.table = next.table.map { var copy = $0; copy.lastPot = nil; return copy }
            if next.table?.shots == 0 { next.currentShooter = player }
            return .init(state: next, events: [.breakerChanged(player: player)])
        case .setOpeningBreaker(let player):
            guard next.canChooseOpeningBreaker, (0..<next.playerCount).contains(player) else {
                return .rejected(state: state, reason: "Opening breaker is no longer selectable")
            }
            next.breakerPlayer = player
            next.initialBreakerPlayer = player
            next.pendingHandoffFrom = nil
            next.pendingHandoffTo = nil
            next.pendingHandoffRound = nil
            next.table = next.table.map { var copy = $0; copy.lastPot = nil; return copy }
            if next.table?.shots == 0 { next.currentShooter = player }
            return .init(state: next, events: [.breakerChanged(player: player)])
        case .deltaTotal(let player, let delta):
            guard (0 ..< next.playerCount).contains(player) else { return .rejected(state: state, reason: "Invalid player") }
            guard !next.isTournament || next.playerPoints[player] + delta >= 0 else { return .rejected(state: state, reason: "Negative tournament score") }
            next.playerPoints[player] += delta
            next.table = next.table.map { var copy = $0; copy.lastPot = nil; return copy }
            return .init(state: next, events: [.totalsAdjusted])
        case .folkReward(let player, let ball):
            guard next.table == nil, !next.isTournament, next.usesRackRules,
                  next.config.ruleFamily == .folk,
                  (0..<next.playerCount).contains(player),
                  (1...8).contains(ball),
                  !next.finished,
                  !next.folkRewardedBalls.contains(ball),
                  let rules = next.activeFolkRules,
                  rules.point(for: ball) > 0,
                  let reward = next.folkReward(for: [ball], player: player, opening: false, shotMode: false),
                  let points = reward.deltas[safe: player] else {
                return .rejected(state: state, reason: "Invalid designated ball reward")
            }
            for index in 0..<next.playerCount {
                next.playerPoints[index] += reward.deltas[index]
            }
            next.folkRewardedBalls = Array(Set(next.folkRewardedBalls + [ball])).sorted()
            next.lastFolkReward = reward
            next.lastFolkRewardNet = reward
            return .init(state: next, events: [.folkRewardApplied(player: player, ball: ball, points: points, deltas: reward.deltas)])
        case .adminSetTotals(let left, let right):
            guard !next.isTournament || (left >= 0 && right >= 0) else { return .rejected(state: state, reason: "Negative tournament score") }
            next.playerPoints[0] = next.ruleVersion == 1 ? max(0, left) : left
            next.playerPoints[1] = next.ruleVersion == 1 ? max(0, right) : right
            next.table = next.table.map { var copy = $0; copy.lastPot = nil; return copy }
            return .init(state: next, events: [.totalsAdjusted])
        case .adminCorrect(let playerNames, let playerPoints):
            guard !next.isTournament || playerPoints.prefix(next.playerCount).allSatisfy({ $0 >= 0 }) else { return .rejected(state: state, reason: "Negative tournament score") }
            for index in 0 ..< next.playerCount {
                let trimmed = playerNames[safe: index]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !trimmed.isEmpty {
                    next.playerNames[index] = trimmed
                }
                if let points = playerPoints[safe: index] {
                    next.playerPoints[index] = min(9_999, max(-9_999, points))
                }
            }
            next.finished = false
            next.table = next.table.map { var copy = $0; copy.lastPot = nil; return copy }
            return .init(state: next, events: [.totalsAdjusted])
        case .exchangeSides:
            guard next.playerCount == 2 else {
                return .rejected(state: state, reason: "Exchange sides is only available for two players")
            }
            next.sidesSwapped.toggle()
            return .init(state: next, events: [.sidesExchanged])
        case .finishMatch:
            next.finished = true
            return .init(state: next, events: [.matchFinished])
        }
    }

    private func normalized(_ state: NineBallChaseState) -> NineBallChaseState {
        .init(playerCount: state.playerCount, playerPoints: state.playerPoints, playerCounts: state.playerCounts,
              config: state.config, finished: state.finished, playerNames: state.playerNames,
              sidesSwapped: state.sidesSwapped, ruleVersion: state.ruleVersion, roundNumber: state.roundNumber,
              breakerPlayer: state.breakerPlayer, initialBreakerPlayer: state.initialBreakerPlayer, currentShooter: state.currentShooter,
              pendingHandoffFrom: state.pendingHandoffFrom, pendingHandoffTo: state.pendingHandoffTo,
              pendingHandoffRound: state.pendingHandoffRound,
              rackFouls: state.rackFouls, table: state.table,
              folkRewardedBalls: state.folkRewardedBalls, lastFolkReward: state.lastFolkReward,
              lastFolkRewardNet: state.lastFolkRewardNet)
    }

    private func delta(for kind: NineBallChaseKind, config: NineBallChaseConfig) -> Int {
        switch kind {
        case .bigGold: config.bigGold
        case .smallGold: config.smallGold
        case .goldenNine: config.goldenNine
        case .normalWin: config.normalWin
        case .ballInHand: config.ballInHand
        case .foul: config.foul
        case .handoff: 0
        }
    }
}

// MARK: - Shengji tier state machine

public struct ShengjiTierState: Codable, Equatable, Sendable {
    public var leftIndex: Int
    public var rightIndex: Int
    public var maxTierIndex: Int
    public var finished: Bool
    public var dealer: MatchSide?
    public var sidesSwapped: Bool

    private enum CodingKeys: String, CodingKey {
        case leftIndex, rightIndex, maxTierIndex, finished, dealer, sidesSwapped
    }

    public init(leftIndex: Int = 0, rightIndex: Int = 0, maxTierIndex: Int = 12, finished: Bool = false, dealer: MatchSide? = nil, sidesSwapped: Bool = false) {
        self.leftIndex = leftIndex
        self.rightIndex = rightIndex
        self.maxTierIndex = maxTierIndex
        self.finished = finished
        self.dealer = dealer
        self.sidesSwapped = sidesSwapped
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            leftIndex: try container.decode(Int.self, forKey: .leftIndex),
            rightIndex: try container.decode(Int.self, forKey: .rightIndex),
            maxTierIndex: try container.decode(Int.self, forKey: .maxTierIndex),
            finished: try container.decode(Bool.self, forKey: .finished),
            dealer: try container.decodeIfPresent(MatchSide.self, forKey: .dealer),
            sidesSwapped: try container.decodeIfPresent(Bool.self, forKey: .sidesSwapped) ?? false
        )
    }

    public var winnerSide: MatchSide? {
        guard finished, leftIndex != rightIndex else { return nil }
        return leftIndex > rightIndex ? .left : .right
    }
}

public enum ShengjiTierIntent: Codable, Sendable {
    case addLevels(side: MatchSide, delta: Int)
    case subtractLevels(side: MatchSide, delta: Int)
    case claimDealer(MatchSide)
    case resolveRound(winner: MatchSide, delta: Int)
    case adminCorrect(left: Int, right: Int)
    case exchangeSides
    case reset
    case finish
}

public enum ShengjiTierEvent: Codable, Equatable, Sendable {
    case tierAdjusted(add: Bool, side: MatchSide, delta: Int, left: Int, right: Int)
    case dealerClaimed(side: MatchSide, initial: Bool)
    case administrativeCorrection(left: Int, right: Int)
    case sidesExchanged
    case matchReset
    case matchFinished
}

public struct ShengjiTierReducer: DomainReducer {
    public init() {}

    /// 级牌推进（打A规则，与安卓 ShengjiTierReducer.advanceTier 同口径）：
    /// 未到 A 时按步长前进并封顶到 A（index == cap，开始打 A，不结束）；
    /// 已在 A 时再赢一局（delta > 0）即「过A」（index = cap + 1，比赛结束）。
    private func advanceTier(_ current: Int, _ delta: Int, _ cap: Int) -> Int {
        if delta <= 0 { return current }
        if current >= cap { return cap + 1 }
        return min(current + delta, cap)
    }

    public func reduce(state: ShengjiTierState, intent: ShengjiTierIntent, at epochMilliseconds: Int64) -> ReduceResult<ShengjiTierState, ShengjiTierEvent> {
        var current = state
        let cap = max(0, current.maxTierIndex)
        // 打A规则：升到 A（index == cap）只是开始打 A，比赛并未结束；
        // 任一方在 A 阶段再赢一局（index 升到 cap + 1）才算「过A」结束比赛。
        current.finished = current.finished || current.leftIndex > cap || current.rightIndex > cap
        if current.finished {
            switch intent {
            case .subtractLevels, .adminCorrect, .reset:
                break
            default:
                return .rejected(state: current, reason: "Already finished")
            }
        }
        switch intent {
        case .adminCorrect(let left, let right):
            // 修正允许把级牌改到「过A」（cap + 1），再多没有意义。
            current.leftIndex = min(max(0, left), cap + 1)
            current.rightIndex = min(max(0, right), cap + 1)
            current.finished = current.leftIndex > cap || current.rightIndex > cap
            return .init(
                state: current,
                events: [.administrativeCorrection(left: current.leftIndex, right: current.rightIndex)]
            )
        case .reset:
            return .init(
                state: ShengjiTierState(maxTierIndex: current.maxTierIndex),
                events: [.matchReset]
            )
        case .exchangeSides:
            current.sidesSwapped.toggle()
            return .init(state: current, events: [.sidesExchanged])
        case .finish:
            guard !current.finished else { return .rejected(state: current, reason: "Already finished") }
            current.finished = true
            return .init(state: current, events: [.matchFinished])
        case .claimDealer(let side):
            guard current.dealer == nil else { return .rejected(state: current, reason: "Dealer already selected") }
            current.dealer = side
            return .init(state: current, events: [.dealerClaimed(side: side, initial: true)])
        case .addLevels(let side, let delta):
            return adjust(state: current, side: side, delta: delta, add: true, cap: cap)
        case .subtractLevels(let side, let delta):
            return adjust(state: current, side: side, delta: delta, add: false, cap: cap)
        case .resolveRound(let winner, let delta):
            guard let dealer = current.dealer else { return .rejected(state: current, reason: "Dealer not selected") }
            guard (0 ... 3).contains(delta), !(delta == 0 && winner == dealer) else { return .rejected(state: current, reason: "Invalid delta") }
            let previousDealer = dealer
            if delta > 0 {
                let result = adjust(state: current, side: winner, delta: delta, add: true, cap: cap)
                current = result.state
            }
            current.dealer = winner == previousDealer ? previousDealer : winner
            var events: [ShengjiTierEvent] = []
            if delta > 0 { events.append(.tierAdjusted(add: true, side: winner, delta: delta, left: current.leftIndex, right: current.rightIndex)) }
            if current.dealer != previousDealer { events.append(.dealerClaimed(side: winner, initial: false)) }
            return .init(state: current, events: events)
        }
    }

    private func adjust(state: ShengjiTierState, side: MatchSide, delta: Int, add: Bool, cap: Int) -> ReduceResult<ShengjiTierState, ShengjiTierEvent> {
        guard delta > 0 else { return .rejected(state: state, reason: "Invalid delta") }
        var next = state
        if side == .left {
            next.leftIndex = add ? advanceTier(next.leftIndex, delta, cap) : max(0, next.leftIndex - delta)
        } else {
            next.rightIndex = add ? advanceTier(next.rightIndex, delta, cap) : max(0, next.rightIndex - delta)
        }
        next.finished = next.leftIndex > cap || next.rightIndex > cap
        return .init(state: next, events: [.tierAdjusted(add: add, side: side, delta: delta, left: next.leftIndex, right: next.rightIndex)])
    }
}

private extension Array {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
