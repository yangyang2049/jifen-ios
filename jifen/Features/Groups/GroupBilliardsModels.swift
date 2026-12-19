import Foundation
import ScoreCore

nonisolated enum GroupBilliardsVariant: String, Codable, CaseIterable, Identifiable, Sendable {
    case folk = "nine_ball_folk", tournament = "nine_ball_tournament", eight = "eight_ball", snooker, standard
    var id: String { rawValue }
    var gameType: GameType { switch self { case .folk, .tournament: .nineBall; case .eight: .eightBall; case .snooker: .snooker; case .standard: .billiards } }
    @MainActor var title: String { switch self { case .folk: billiardsText("folk"); case .tournament: billiardsText("tournament"); default: gameType.displayName } }
    var resultKind: String { switch self { case .folk: "points_ledger"; case .eight: "rack_duel"; case .snooker: "frame_duel"; default: "points_duel" } }
    /// 规则设置是否真的有可调项：普通台球只记净胜分，整块「规则设置」不渲染（对齐安卓 `STANDARD -> Unit`）。
    var hasAdjustableRules: Bool { self != .standard }
}
/// 玩法组：入口页只列 4 项，九球的民间追分 / 比赛积分在页内用分段切换（对齐安卓 `BilliardsVariants.GROUPS`）。
/// 这个值只活在前端（chip 选中态与预选），提交前必须经 `backend(family:)` 还原成后端变体，
/// 不能写进 rules，也不能发给后端。
nonisolated enum GroupBilliardsGroup: String, Codable, CaseIterable, Identifiable, Sendable {
    case nineBall = "nine_ball", eight = "eight_ball", snooker, standard
    var id: String { rawValue }
    /// chip 文案分别是追分 / 黑八 / 斯诺克 / 普通台球，全部复用已复核键
    /// （`schedule_billiards_nine_ball` 与 `GameType.displayName`），不新增 47 语种键。
    @MainActor var title: String {
        switch self {
        case .nineBall: NSLocalizedString("schedule_billiards_nine_ball", value: "Nine-ball", comment: "Billiards group")
        case .eight: GroupBilliardsVariant.eight.gameType.displayName
        case .snooker: GroupBilliardsVariant.snooker.gameType.displayName
        case .standard: GroupBilliardsVariant.standard.gameType.displayName
        }
    }
    /// 后端变体 → 玩法组；已经传玩法组时由调用方直接用，不再二次换算。
    static func group(of variant: GroupBilliardsVariant) -> GroupBilliardsGroup {
        switch variant { case .folk, .tournament: .nineBall; case .eight: .eight; case .snooker: .snooker; case .standard: .standard }
    }
    /// 玩法组 → 后端变体；九球由页内规则族（民间 / 比赛积分）决定，其它玩法与后端变体一一对应。
    func backend(family: String) -> GroupBilliardsVariant {
        switch self { case .nineBall: family == "tournament" ? .tournament : .folk; case .eight: .eight; case .snooker: .snooker; case .standard: .standard }
    }
}
/// 九球的规则族：页内分段（民间追分 / 比赛积分），不再作为两个独立玩法项。
nonisolated enum GroupBilliardsFamily: String, CaseIterable, Identifiable, Sendable {
    case folk, tournament
    var id: String { rawValue }
    /// 复用计分板设置页同一对已复核键：民间追分 / 赛事积分。
    @MainActor var title: String {
        self == .folk
            ? NSLocalizedString("nine_ball_folk", value: "Casual chase", comment: "Nine-ball family")
            : NSLocalizedString("nine_ball_tournament", value: "Tournament points", comment: "Nine-ball family")
    }
}
nonisolated func billiardsText(_ key: String) -> String { NSLocalizedString("billiards_group_" + key, comment: "Billiards groups") }
/// 台球内页新增的短标签一律先复用已复核的 `billiards_group_*` 键；
/// 只有在现有键语义确实不覆盖时才用这个带英文兜底的重载，
/// 避免为了几句新文案给 47 个语种加一轮翻译（与产品口径一致）。
nonisolated func billiardsText(_ key: String, _ fallback: String) -> String {
    NSLocalizedString("billiards_group_" + key, value: fallback, comment: "Billiards groups")
}
nonisolated struct GroupBilliardsConfig: Codable, Hashable, Sendable {
    var pointScheme: String? = nil
    var bigGold: Int? = nil; var smallGold: Int? = nil; var goldenNine: Int? = nil; var normalWin: Int? = nil; var foul: Int? = nil
    var smallGoldAllPay: Bool? = nil; var goldRetainsBreak: Bool? = nil; var handoffEnabled: Bool? = nil
    var folkBreakRule: NineBallFolkBreakRule? = nil
    var effectiveFolkBreakRule: NineBallFolkBreakRule {
        get { .resolve(folkBreakRule, goldRetainsBreak: goldRetainsBreak ?? true) }
        set {
            folkBreakRule = newValue
            goldRetainsBreak = newValue != .next
        }
    }
    var thirdFoul: Int? = nil; var breakRule: String? = nil; var totalRacks: Int? = nil
    var targetRacks: Int? = nil; var handicapRacks: Int? = nil; var handicapBeneficiary: String? = nil; var maxFrames: Int? = nil
}
nonisolated struct GroupBilliardsRules: Codable, Hashable, Sendable {
    var version = 2; var sport = "billiards"; var variant: String; var participantMode: String; var playerCount: Int
    var config: GroupBilliardsConfig; var engineRuleVersion: Int? = nil; var initialBreakerParticipantId: String? = nil
    var knownVariant: GroupBilliardsVariant? { GroupBilliardsVariant(rawValue: variant) }
    func validate() throws {
        guard version == 2, sport == "billiards", let v = knownVariant, (2...4).contains(playerCount),
              participantMode == (v == .folk ? "individuals" : "two_sides"), v == .folk || playerCount == 2,
              initialBreakerParticipantId == nil || (0..<playerCount).map({ "p\($0)" }).contains(initialBreakerParticipantId!) else { throw GroupBilliardsError.rules }
        let c = config
        let keys: Set<String>
        switch v {
        case .folk: keys = ["pointScheme", "bigGold", "smallGold", "goldenNine", "normalWin", "foul", "smallGoldAllPay", "goldRetainsBreak", "handoffEnabled", "folkBreakRule"]
        case .tournament: keys = ["bigGold", "smallGold", "normalWin", "foul", "thirdFoul", "breakRule", "totalRacks"]
        case .eight: keys = ["targetRacks", "handicapRacks", "handicapBeneficiary"]
        case .snooker: keys = ["maxFrames"]
        case .standard: keys = []
        }
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(c)) as? [String: Any] ?? [:]
        guard Set(object.keys).isSubset(of: keys) else { throw GroupBilliardsError.rules }
        func point(_ n: Int?) -> Bool { n.map { (1...99).contains($0) } == true }
        switch v {
        case .folk, .tournament:
            guard engineRuleVersion == 3, point(c.bigGold), point(c.smallGold), point(c.normalWin), point(c.foul) else { throw GroupBilliardsError.rules }
            if v == .folk {
                guard point(c.goldenNine), c.smallGoldAllPay != nil, c.goldRetainsBreak != nil, c.handoffEnabled != nil,
                      c.pointScheme == nil || ["14710", "1357"].contains(c.pointScheme!) else { throw GroupBilliardsError.rules }
            } else { guard point(c.thirdFoul), point(c.totalRacks), ["winner", "alternate"].contains(c.breakRule ?? "") else { throw GroupBilliardsError.rules } }
        case .eight:
            guard point(c.targetRacks), let h = c.handicapRacks, (0..<c.targetRacks!).contains(h),
                  h == 0 ? c.handicapBeneficiary == nil : ["p0", "p1"].contains(c.handicapBeneficiary ?? "") else { throw GroupBilliardsError.rules }
        case .snooker: guard point(c.maxFrames), c.maxFrames! % 2 == 1 else { throw GroupBilliardsError.rules }
        case .standard: break
        }
    }
    static func defaults(_ v: GroupBilliardsVariant, count: Int = 2) -> Self {
        let c: GroupBilliardsConfig
        switch v {
        case .folk: c = .init(pointScheme: "14710", bigGold: 10, smallGold: 7, goldenNine: 4, normalWin: 4, foul: 1, smallGoldAllPay: false, goldRetainsBreak: true, handoffEnabled: true, folkBreakRule: .winner)
        case .tournament: c = .init(bigGold: 10, smallGold: 7, normalWin: 4, foul: 1, thirdFoul: 2, breakRule: "winner", totalRacks: 10)
        case .eight: c = .init(targetRacks: 9, handicapRacks: 0)
        case .snooker: c = .init(maxFrames: 1)
        case .standard: c = .init()
        }
        return .init(variant: v.rawValue, participantMode: v == .folk ? "individuals" : "two_sides", playerCount: v == .folk ? count : 2, config: c, engineRuleVersion: [.folk, .tournament].contains(v) ? 3 : nil)
    }
    /// 当前规则属于哪个玩法组、哪个规则族：入口页的 chip 与页内分段都由此回显。
    var group: GroupBilliardsGroup { GroupBilliardsGroup.group(of: knownVariant ?? .folk) }
    var family: GroupBilliardsFamily { knownVariant == .tournament ? .tournament : .folk }
    static func defaults(for group: GroupBilliardsGroup, family: GroupBilliardsFamily = .folk, count: Int = 2) -> Self {
        defaults(group.backend(family: family.rawValue), count: count)
    }
    /// 切玩法组 / 切规则族。每个变体允许的 config 键由 `validate()` 严格限制，
    /// 所以只能在目标变体的默认值上覆盖同名字段，不能把旧 config 整份搬过去。
    func converting(to target: GroupBilliardsVariant, count: Int = 2) -> Self {
        var next = GroupBilliardsRules.defaults(target, count: count)
        let old = config
        switch target {
        case .folk:
            next.config.bigGold = old.bigGold ?? next.config.bigGold
            next.config.smallGold = old.smallGold ?? next.config.smallGold
            next.config.goldenNine = old.goldenNine ?? next.config.goldenNine
            next.config.normalWin = old.normalWin ?? next.config.normalWin
            next.config.foul = old.foul ?? next.config.foul
        case .tournament:
            next.config.bigGold = old.bigGold ?? next.config.bigGold
            next.config.smallGold = old.smallGold ?? next.config.smallGold
            next.config.normalWin = old.normalWin ?? next.config.normalWin
            next.config.foul = old.foul ?? next.config.foul
            next.config.thirdFoul = old.thirdFoul ?? next.config.thirdFoul
            next.config.totalRacks = old.totalRacks ?? next.config.totalRacks
            next.config.breakRule = old.breakRule ?? next.config.breakRule
        case .eight:
            next.config.targetRacks = old.targetRacks ?? next.config.targetRacks
            next.config.handicapRacks = min(old.handicapRacks ?? 0, max(0, (next.config.targetRacks ?? 9) - 1))
            next.config.handicapBeneficiary = (next.config.handicapRacks ?? 0) > 0 ? (old.handicapBeneficiary ?? "p1") : nil
        case .snooker:
            if let frames = old.maxFrames { next.config.maxFrames = max(1, frames % 2 == 0 ? frames + 1 : frames) }
        case .standard: break
        }
        // 开球位必须落在实际人数里，否则请求会写出不存在的 pN。
        next.initialBreakerParticipantId = initialBreakerParticipantId.flatMap { id in
            guard let index = Int(id.dropFirst()), index < count else { return nil }
            return "p\(index)"
        }
        return next
    }
    @MainActor func setup(names: [String]) throws -> SportsSetupResult {
        try validate()
        var s = SportsSetupResult(team1Name: names.first ?? "", team2Name: names.dropFirst().first ?? "")
        s.team3Name = names.count > 2 ? names[2] : nil; s.team4Name = names.count > 3 ? names[3] : nil
        s.playerCount = playerCount; s.playerNames = names; s.maxSets = config.targetRacks ?? config.maxFrames
        s.eightBallHandicapRacks = config.handicapRacks
        s.eightBallHandicapBeneficiary = config.handicapBeneficiary == "p0" ? "team1" : config.handicapBeneficiary == "p1" ? "team2" : "none"
        s.nineBallBigGold = config.bigGold; s.nineBallSmallGold = config.smallGold; s.nineBallGoldenNine = config.goldenNine
        s.nineBallNormalWin = config.normalWin; s.nineBallFoul = config.foul; s.nineBallSmallGoldAllPay = config.smallGoldAllPay
        s.nineBallFolkBreakRule = config.folkBreakRule?.rawValue
        s.nineBallGoldRetainsBreak = config.goldRetainsBreak; s.nineBallHandoffEnabled = config.handoffEnabled; s.nineBallPointScheme = config.pointScheme
        s.nineBallThirdFoul = config.thirdFoul; s.nineBallBreakRule = config.breakRule; s.nineBallTotalRacks = config.totalRacks
        s.nineBallRuleFamily = knownVariant == .tournament ? "tournament" : "folk"
        s.nineBallBreakerPlayer = Int(initialBreakerParticipantId?.dropFirst() ?? "0"); s.servingSide = initialBreakerParticipantId == "p1" ? "right" : "left"
        return s
    }
}
nonisolated enum GroupBilliardsError: Error, LocalizedError { case rules, participants, result, otherDevice
    var errorDescription: String? { let key = switch self { case .rules: "invalid_rules"; case .participants: "choose_members"; case .result: "invalid_score"; case .otherDevice: "other_device" }; return billiardsText(key) }
}
nonisolated struct GroupBilliardsParticipant: Codable, Hashable, Sendable {
    var participantId: String; var memberId: String; var position: Int
}
nonisolated struct GroupBilliardsScore: Codable, Hashable, Sendable { var participantId: String; var points: Int }
nonisolated struct GroupBilliardsResult: Codable, Equatable, Sendable {
    var resultKind: String; var completion: String; var scores: [GroupBilliardsScore]; var completedRacks: Int? = nil; var frames: [GroupScore]? = nil
    func validate(rules r: GroupBilliardsRules) throws {
        try r.validate()
        let ss = scores.sorted { $0.participantId < $1.participantId }
        guard resultKind == r.knownVariant?.resultKind, ["completed", "early_stop"].contains(completion), ss.count == r.playerCount,
              ss.enumerated().allSatisfy({ $0.element.participantId == "p\($0.offset)" && Int32(exactly: $0.element.points) != nil }) else { throw GroupBilliardsError.result }
        let a = ss[0].points, b = ss[1].points, c = r.config
        if r.knownVariant == .folk {
            guard ss.reduce(Int64(0), { $0 + Int64($1.points) }) == 0, completion == "completed", frames == nil, completedRacks == nil else { throw GroupBilliardsError.result }; return
        }
        guard ss.allSatisfy({ $0.points >= 0 }), r.knownVariant == .snooker || frames == nil,
              r.knownVariant == .tournament || completedRacks == nil else { throw GroupBilliardsError.result }
        var terminal = true
        switch r.knownVariant {
        case .eight:
            let target = c.targetRacks!, h = c.handicapRacks!
            guard a >= (c.handicapBeneficiary == "p0" ? h : 0), b >= (c.handicapBeneficiary == "p1" ? h : 0), max(a,b) <= target else { throw GroupBilliardsError.result }
            terminal = max(a,b) == target && a != b
        case .snooker:
            let need = c.maxFrames! / 2 + 1
            guard max(a,b) <= need else { throw GroupBilliardsError.result }
            terminal = max(a,b) == need && a != b
            if let frames {
                var fa = 0, fb = 0
                for f in frames { guard f.a >= 0, f.b >= 0, f.a != f.b, fa < need, fb < need else { throw GroupBilliardsError.result }; if f.a > f.b { fa += 1 } else { fb += 1 } }
                guard fa == a, fb == b else { throw GroupBilliardsError.result }
            }
        case .tournament:
            guard let racks = completedRacks, (0...100000).contains(racks) else { throw GroupBilliardsError.result }
            let swing = 2*c.foul! + max(c.bigGold!, c.smallGold!, c.normalWin!, c.thirdFoul!)
            terminal = racks > 0 && a != b && (racks >= c.totalRacks! || abs(Int64(a)-Int64(b)) > Int64(max(0,c.totalRacks!-racks))*Int64(swing))
            guard Int64(a)+Int64(b) <= Int64(racks)*Int64(swing) + (completion == "early_stop" ? Int64(2*c.foul!) : 0) else { throw GroupBilliardsError.result }
        default: break
        }
        guard !(completion == "completed" && !terminal), !(completion == "early_stop" && r.knownVariant == .standard) else { throw GroupBilliardsError.result }
    }
}
nonisolated struct GroupBilliardsSubmission: Codable, Sendable {
    var rules: GroupBilliardsRules; var participants: [GroupBilliardsParticipant]; var clientSessionId: String
    var activityId: String? = nil; var activitySessionId: String? = nil; var gameId: String? = nil
    var clientRecordId: String; var playedAt: Int64; var source: String; var result: GroupBilliardsResult
    func validate() throws {
        try rules.validate()
        guard participants.count == rules.playerCount, Set(participants.map(\.memberId)).count == participants.count,
              participants.enumerated().allSatisfy({ $0.element.position == $0.offset && $0.element.participantId == "p\($0.offset)" && !$0.element.memberId.isEmpty }) else { throw GroupBilliardsError.participants }
        try result.validate(rules: rules)
    }
}
nonisolated struct GroupBilliardsRow: Codable, Identifiable, Sendable {
    var sport = "billiards"; var format: GroupFormat? = nil
    var id: String; var groupId: String; var gameId: String; var rules: GroupBilliardsRules; var result: GroupBilliardsResult
    var participants: [GroupBilliardsSeat]; var status: String; var playedAt: Int64; var revision: Int64
    var variant: String? = nil; var outcome: String? = nil; var activityId: String? = nil; var activitySessionId: String? = nil
    var canConfirm: Bool? = nil; var canAuthorityConfirm: Bool? = nil; var canVoid: Bool? = nil; var canCorrect: Bool? = nil
    /// 已生效（confirmed）台球 v2 赛果的原地更正权；旧服务端缺失按 false 处理。
    var canEditScore: Bool? = nil

    var voidConfirmationMessage: String {
        groupText(status == "pending_confirmation" ? "void_pending_message" : "void_confirmed_message",
                  "This result will no longer count toward match statistics.")
    }
}
nonisolated struct GroupBilliardsSeat: Codable, Sendable {
    var participantId: String? = nil; var memberId: String; var position: Int? = nil; var displayName: String? = nil; var side: String? = nil; var seat: Int? = nil
    var canonicalMemberId: String? = nil; var countsForPersonalStats: Bool? = nil
    var participant: GroupBilliardsParticipant { let i = position ?? (side == "individuals" ? seat ?? 0 : side == "B" ? 1 : 0); return .init(participantId: participantId ?? "p\(i)", memberId: memberId, position: i) }
    /// 台球行由服务端/本地按 `participantId/position` 编码，没有 `side/seat`；个人记录链路仍按
    /// `GroupSeat` 读，这里补出等价座位：个人赛缺省 `individuals`，两队制按 `A/B` 两席。
    func groupSeat(individual: Bool) -> GroupSeat { let p = participant; return .init(memberId: memberId, side: side ?? (individual ? "individuals" : (p.position == 0 ? "A" : "B")), seat: seat ?? p.position, displayName: displayName, canonicalMemberId: canonicalMemberId, countsForPersonalStats: countsForPersonalStats) }
}
nonisolated struct GroupBilliardsSource: Codable, Sendable {
    var accountID: String; var groupID: String; var groupName: String; var clientSessionID: String; var gameID: String? = nil
    var activityID: String? = nil; var activitySessionID: String? = nil; var rules: GroupBilliardsRules; var participants: [GroupBilliardsParticipant]; var names: [String]
}
/// 活动列表里台球独有的 `defaultMatchConfig`：活动本身仍是通用 `GroupActivity`，
/// 台球默认规则只在这一层解，避免把台球字段塞进其它项目的活动模型。
nonisolated struct GroupBilliardsActivity: Codable, Sendable, Identifiable {
    var activity: GroupActivity
    var defaultRules: GroupBilliardsRules?
    var id: String { activity.id }
    private enum Keys: String, CodingKey { case defaultMatchConfig }
    init(activity: GroupActivity, defaultRules: GroupBilliardsRules? = nil) {
        self.activity = activity; self.defaultRules = defaultRules
    }
    init(from decoder: Decoder) throws {
        activity = try GroupActivity(from: decoder)
        defaultRules = try decoder.container(keyedBy: Keys.self)
            .decodeIfPresent(GroupBilliardsRules.self, forKey: .defaultMatchConfig)
    }
    func encode(to encoder: Encoder) throws {
        try activity.encode(to: encoder)
        var container = encoder.container(keyedBy: Keys.self)
        try container.encodeIfPresent(defaultRules, forKey: .defaultMatchConfig)
    }
}
nonisolated struct GroupBilliardsRanking: Codable, Sendable {
    var buckets: [GroupBilliardsBucket]? = nil; var items: [GroupBilliardsRank]? = nil; var statsRevision: String? = nil
    /// 服务端回显的「当前规则桶」。本地还没点过桶时用它给 chips 兜底选中态
    /// （对齐安卓 `ranking.text("bucket")`）。
    var bucket: String? = nil
}
nonisolated struct GroupBilliardsBucket: Codable, Identifiable, Sendable {
    var key: String; var rules: GroupBilliardsRules
    var id: String { key }
}
nonisolated struct GroupBilliardsRank: Codable, Identifiable, Sendable {
    var memberId: String; var displayName: String; var rank: Int; var games: Int
    var totalPoints: Int? = nil; var wins: Int? = nil; var losses: Int? = nil
    /// 民间追分榜的场均分（1 位小数）与平局数；其它玩法不需要场均但不影响解码。
    var averagePoints: Double? = nil; var draws: Int? = nil
    var winRateText: String? = nil
    var id: String { memberId }
    var name: String { displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? memberId : displayName }
    /// 净积分带正负号（安卓 `signed()`）：0 与负数原样输出。
    var signedPoints: String { Self.signed(totalPoints ?? 0) }
    var averageText: String { String(format: "%.1f", averagePoints ?? 0) }
    /// 胜率门槛与小组其它玩法一致：不足 5 场不给数字。
    var qualifiedWinRate: String? {
        guard games >= 5, let text = winRateText?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
    static func signed(_ value: Int) -> String { value > 0 ? "+\(value)" : "\(value)" }
}

nonisolated extension GroupResult {
    private enum CodingKeys: String, CodingKey { case id, groupId, activityId, gameId, format, sport, bestOf, setScore, sets, winnerSide, outcome, rules, participants, playedAt, submitterMemberId, confirmedByMemberId, status, source, reason, createdAt, revision, activitySessionId, confirmationMode, canAuthorityConfirm, canEditScore, submitterCanonicalMemberId, confirmedByCanonicalMemberId }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        groupId = try c.decode(String.self, forKey: .groupId)
        gameId = try c.decode(String.self, forKey: .gameId)
        sport = try c.decode(GroupSport.self, forKey: .sport)
        playedAt = try c.decode(Int64.self, forKey: .playedAt)
        status = try c.decode(String.self, forKey: .status)
        revision = try c.decode(Int64.self, forKey: .revision)
        activityId = try c.decodeIfPresent(String.self, forKey: .activityId) ?? ""
        submitterMemberId = try c.decodeIfPresent(String.self, forKey: .submitterMemberId) ?? ""
        confirmedByMemberId = try c.decodeIfPresent(String.self, forKey: .confirmedByMemberId) ?? ""
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? ""
        reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
        createdAt = try c.decodeIfPresent(Int64.self, forKey: .createdAt) ?? playedAt
        bestOf = try c.decodeIfPresent(Int.self, forKey: .bestOf)
        sets = try c.decodeIfPresent([GroupScore].self, forKey: .sets)
        winnerSide = try c.decodeIfPresent(String.self, forKey: .winnerSide)
        outcome = try c.decodeIfPresent(String.self, forKey: .outcome)
        activitySessionId = try c.decodeIfPresent(String.self, forKey: .activitySessionId)
        confirmationMode = try c.decodeIfPresent(String.self, forKey: .confirmationMode)
        canAuthorityConfirm = try c.decodeIfPresent(Bool.self, forKey: .canAuthorityConfirm)
        canEditScore = try c.decodeIfPresent(Bool.self, forKey: .canEditScore)
        submitterCanonicalMemberId = try c.decodeIfPresent(String.self, forKey: .submitterCanonicalMemberId)
        confirmedByCanonicalMemberId = try c.decodeIfPresent(String.self, forKey: .confirmedByCanonicalMemberId)
        if sport == .billiards {
            // 台球行走 `GroupBilliardsRow` 自己的编码：没有 `format`，座位是
            // `participantId/position`，因此必须在这里分流，不能按 `[GroupSeat]` 解。
            let row = try GroupBilliardsRow(from: decoder)
            billiards = row
            // 台球 DTO 的 canEditScore 与台球行同层，统一以行内值回填。
            canEditScore = row.canEditScore ?? canEditScore
            let individual = row.rules.participantMode == "individuals"
            format = try c.decodeIfPresent(GroupFormat.self, forKey: .format) ?? (individual ? .individuals : .singles)
            participants = row.participants.map { $0.groupSeat(individual: individual) }
            setScore = .init(a:0,b:0); rules = nil
        } else {
            format = try c.decodeIfPresent(GroupFormat.self, forKey: .format) ?? .singles
            participants = try c.decodeIfPresent([GroupSeat].self, forKey: .participants) ?? []
            setScore = try c.decode(GroupScore.self, forKey: .setScore)
            rules = try c.decodeIfPresent(GroupMatchRules.self, forKey: .rules)
        }
    }
    func encode(to encoder: Encoder) throws {
        if let billiards { try billiards.encode(to: encoder); return }
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(groupId, forKey: .groupId)
        try c.encode(activityId, forKey: .activityId)
        try c.encode(gameId, forKey: .gameId)
        try c.encode(format, forKey: .format)
        try c.encode(sport, forKey: .sport)
        try c.encodeIfPresent(bestOf, forKey: .bestOf)
        try c.encode(setScore, forKey: .setScore)
        try c.encodeIfPresent(sets, forKey: .sets)
        try c.encodeIfPresent(winnerSide, forKey: .winnerSide)
        try c.encodeIfPresent(outcome, forKey: .outcome)
        try c.encodeIfPresent(rules, forKey: .rules)
        try c.encode(participants, forKey: .participants)
        try c.encode(playedAt, forKey: .playedAt)
        try c.encode(submitterMemberId, forKey: .submitterMemberId)
        try c.encode(confirmedByMemberId, forKey: .confirmedByMemberId)
        try c.encode(status, forKey: .status)
        try c.encode(source, forKey: .source)
        try c.encode(reason, forKey: .reason)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(revision, forKey: .revision)
        try c.encodeIfPresent(activitySessionId, forKey: .activitySessionId)
        try c.encodeIfPresent(confirmationMode, forKey: .confirmationMode)
        try c.encodeIfPresent(canAuthorityConfirm, forKey: .canAuthorityConfirm)
        try c.encodeIfPresent(canEditScore, forKey: .canEditScore)
        try c.encodeIfPresent(submitterCanonicalMemberId, forKey: .submitterCanonicalMemberId)
        try c.encodeIfPresent(confirmedByCanonicalMemberId, forKey: .confirmedByCanonicalMemberId)
    }
}

@MainActor extension GroupBilliardsRow {
    func personalSummary(groupName:String)->[String:PersonalJSON] {
        var summary:[String:PersonalJSON]=["title":.string(groupName),"groupGameId":.string(gameId)]
        summary["players"] = .array(result.scores.map { score in .object(["seatKey":.string(score.participantId),"name":.string(participants.first{$0.participant.participantId==score.participantId}?.displayName ?? ""),"score":.integer(Int64(score.points))]) })
        return summary
    }
}

@MainActor extension GroupBilliardsRow {
    /// 分享文本与安卓 `BilliardsResultCard` 同序：玩法名 / 状态 / 规则摘要 / 每人一行「姓名 +分数」。
    var shareText:String {
        let variantTitle = rules.knownVariant?.title ?? billiardsText("unsupported")
        let statusText = billiardsText(status=="confirmed" ? "confirmed":status=="voided" ? "voided":"pending")
        let lines = result.scores.map { score in
            let name = participants.first { $0.participant.participantId == score.participantId }?.displayName ?? billiardsText("unknown")
            let signed = rules.knownVariant == .folk && score.points > 0 ? "+" : ""
            return name + "  " + signed + String(score.points)
        }
        return ([variantTitle, statusText, rules.summary] + lines).joined(separator: "\n")
    }
}
