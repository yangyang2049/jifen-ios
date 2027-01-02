import Foundation

/// S1 dual-side rally family (= Android `S1DualSide*` / HOS per-sport rally reducers).
/// Engine `left`/`right` are identity slots (team0/team1). Screen placement uses
/// `sidesSwapped` ↔ `TeamScreenLayout.team0ScreenSide`; UI maps taps via `engineSide(onScreen:)`.

public enum MatchCompletionMode: String, Codable, CaseIterable, Hashable, Sendable {
    case bestOf = "best_of"
    case playAll = "play_all"

    /// Award the unplayed sets without adding fictitious point or set events.
    public func forfeitSetScore(maxSets: Int, left: Int, right: Int, loser: MatchSide) -> (left: Int, right: Int) {
        let count = max(1, maxSets)
        let lost = min(max(0, loser == .left ? left : right), (count - 1) / 2)
        let won = self == .playAll ? count - lost : count / 2 + 1
        return loser == .left ? (lost, won) : (won, lost)
    }

    public func isMatchFinished(maxSets: Int, leftSets: Int, rightSets: Int) -> Bool {
        let normalizedMaxSets = max(1, maxSets)
        if self == .playAll {
            return leftSets + rightSets >= normalizedMaxSets
        }
        let setsToWin = (normalizedMaxSets + 1) / 2
        return leftSets >= setsToWin || rightSets >= setsToWin
    }

    public func allowsSetScore(maxSets: Int, leftSets: Int, rightSets: Int) -> Bool {
        let normalizedMaxSets = max(1, maxSets)
        guard leftSets >= 0, rightSets >= 0, leftSets + rightSets <= normalizedMaxSets else {
            return false
        }
        if self == .playAll {
            return true
        }
        guard normalizedMaxSets.isMultiple(of: 2) == false else { return false }
        let setsToWin = (normalizedMaxSets + 1) / 2
        return leftSets <= setsToWin && rightSets <= setsToWin
    }

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: value) ?? .bestOf
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public func pingPongServeInterval(_ target: Int, everyFive: Bool = false) -> Int { target == 21 && everyFive ? 5 : 2 }

/// Number of completed service turns since the opening serve, including deuce.
public func pingPongServiceTurns(left: Int, right: Int, target: Int, everyFive: Bool = false) -> Int {
    let deuce = max(0, target - 1)
    let interval = pingPongServeInterval(target, everyFive: everyFive)
    let total = left + right
    return left >= deuce && right >= deuce
        ? 2 * deuce / interval + (total - 2 * deuce)
        : total / interval
}

public enum RallyServingModel: String, Codable, Sendable {
    case scorerServes
    case concedingSideServes
    case pingPongTwoServes
}

/// Aligns with Android `PickleballNextSetServingModel`.
public enum RallyNextSetServerModel: String, Codable, Sendable {
    case scorerContinues
    case opening
    case alternateFromOpening
}

public enum RallySportProfile: String, Codable, Sendable {
    case generic
    case pickleball
    /// 羽毛球：判罚（红黄牌/取消资格）通道按安卓 bd_* 语义挂在 badminton profile 下。
    case badminton
}

public struct RallyRuleSet: Codable, Equatable, Sendable {
    public var maxSets: Int
    public var pointsToWinSet: Int
    public var pointCap: Int?
    public var winByTwo: Bool
    /// Optional deciding-set override. Used by foosball where win-by-two and
    /// the score cap apply only to the final configured set.
    public var finalSetPointCap: Int?
    public var finalSetWinByTwo: Bool?
    public var finalSetPointsToWin: Int?
    public var decidingSetSideSwitchPoint: Int?
    public var sideSwitchEveryTotalPoints: Int?
    public var finalSetSideSwitchEveryTotalPoints: Int?
    public var autoChangeSides: Bool
    public var servingModel: RallyServingModel
    public var useRallyScoring: Bool
    public var matchCompletionMode: MatchCompletionMode
    /// Pickleball and alternating-serve sports use `.alternateFromOpening`.
    public var nextSetServerModel: RallyNextSetServerModel
    public var sportProfile: RallySportProfile

    public init(
        maxSets: Int,
        pointsToWinSet: Int,
        pointCap: Int? = nil,
        winByTwo: Bool = true,
        finalSetPointCap: Int? = nil,
        finalSetWinByTwo: Bool? = nil,
        finalSetPointsToWin: Int? = nil,
        decidingSetSideSwitchPoint: Int? = nil,
        sideSwitchEveryTotalPoints: Int? = nil,
        finalSetSideSwitchEveryTotalPoints: Int? = nil,
        autoChangeSides: Bool = false,
        servingModel: RallyServingModel = .scorerServes,
        useRallyScoring: Bool = true,
        matchCompletionMode: MatchCompletionMode = .bestOf,
        nextSetServerModel: RallyNextSetServerModel = .scorerContinues,
        sportProfile: RallySportProfile = .generic
    ) {
        self.maxSets = max(1, maxSets)
        self.pointsToWinSet = max(1, pointsToWinSet)
        self.pointCap = pointCap
        self.winByTwo = winByTwo
        self.finalSetPointCap = finalSetPointCap
        self.finalSetWinByTwo = finalSetWinByTwo
        self.finalSetPointsToWin = finalSetPointsToWin
        self.decidingSetSideSwitchPoint = decidingSetSideSwitchPoint
        self.sideSwitchEveryTotalPoints = sideSwitchEveryTotalPoints
        self.finalSetSideSwitchEveryTotalPoints = finalSetSideSwitchEveryTotalPoints
        self.autoChangeSides = autoChangeSides
        self.servingModel = servingModel
        self.useRallyScoring = useRallyScoring
        self.matchCompletionMode = matchCompletionMode
        self.nextSetServerModel = nextSetServerModel
        self.sportProfile = sportProfile
    }

    public var setsToWin: Int { (maxSets + 1) / 2 }

    public func isMatchFinished(leftSets: Int, rightSets: Int) -> Bool {
        matchCompletionMode.isMatchFinished(maxSets: maxSets, leftSets: leftSets, rightSets: rightSets)
    }

    private enum CodingKeys: String, CodingKey {
        case maxSets
        case pointsToWinSet
        case pointCap
        case winByTwo
        case finalSetPointCap
        case finalSetWinByTwo
        case finalSetPointsToWin
        case decidingSetSideSwitchPoint
        case pingPongServeEveryFive
        case sideSwitchEveryTotalPoints
        case finalSetSideSwitchEveryTotalPoints
        case autoChangeSides
        case servingModel
        case useRallyScoring
        case matchCompletionMode
        case nextSetServerModel
        case sportProfile
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        maxSets = max(1, try container.decode(Int.self, forKey: .maxSets))
        pointsToWinSet = max(1, try container.decode(Int.self, forKey: .pointsToWinSet))
        pointCap = try container.decodeIfPresent(Int.self, forKey: .pointCap)
        winByTwo = try container.decode(Bool.self, forKey: .winByTwo)
        finalSetPointCap = try container.decodeIfPresent(Int.self, forKey: .finalSetPointCap)
        finalSetWinByTwo = try container.decodeIfPresent(Bool.self, forKey: .finalSetWinByTwo)
        finalSetPointsToWin = try container.decodeIfPresent(Int.self, forKey: .finalSetPointsToWin)
        decidingSetSideSwitchPoint = try container.decodeIfPresent(Int.self, forKey: .decidingSetSideSwitchPoint)
        pingPongServeEveryFive = try container.decodeIfPresent(Bool.self, forKey: .pingPongServeEveryFive)
        sideSwitchEveryTotalPoints = try container.decodeIfPresent(Int.self, forKey: .sideSwitchEveryTotalPoints)
        finalSetSideSwitchEveryTotalPoints = try container.decodeIfPresent(Int.self, forKey: .finalSetSideSwitchEveryTotalPoints)
        autoChangeSides = try container.decode(Bool.self, forKey: .autoChangeSides)
        servingModel = try container.decode(RallyServingModel.self, forKey: .servingModel)
        useRallyScoring = try container.decodeIfPresent(Bool.self, forKey: .useRallyScoring) ?? true
        matchCompletionMode = try container.decodeIfPresent(MatchCompletionMode.self, forKey: .matchCompletionMode) ?? .bestOf
        nextSetServerModel = try container.decodeIfPresent(RallyNextSetServerModel.self, forKey: .nextSetServerModel) ?? .scorerContinues
        sportProfile = try container.decodeIfPresent(RallySportProfile.self, forKey: .sportProfile)
            ?? (nextSetServerModel == .alternateFromOpening
                && finalSetPointsToWin == nil
                && servingModel == .scorerServes
                ? .pickleball
                : .generic)
    }

    public var pingPongServeEveryFive: Bool?

    public var usesFivePointService: Bool {
        servingModel == .pingPongTwoServes && pointsToWinSet == 21 && pingPongServeEveryFive == true
    }

    public func target(for setNumber: Int) -> Int {
        setNumber == maxSets ? finalSetPointsToWin ?? pointsToWinSet : pointsToWinSet
    }

    public func pointCap(for setNumber: Int) -> Int? {
        if setNumber == maxSets, let finalSetPointCap { return finalSetPointCap }
        return pointCap
    }

    public func usesWinByTwo(for setNumber: Int) -> Bool {
        if setNumber == maxSets, let finalSetWinByTwo { return finalSetWinByTwo }
        return winByTwo
    }

    /// Highest score editable without bypassing normal set settlement.
    public func maxEditablePointsBeforeSetWin(opponentScore: Int, setNumber: Int) -> Int {
        let target = target(for: setNumber)
        let maximumBeforeWin: Int
        if usesWinByTwo(for: setNumber) {
            let deuceEdge = max(0, target - 1)
            maximumBeforeWin = opponentScore < deuceEdge ? deuceEdge : opponentScore + 1
        } else {
            maximumBeforeWin = max(0, target - 1)
        }
        guard let cap = pointCap(for: setNumber) else { return maximumBeforeWin }
        return min(maximumBeforeWin, max(0, cap - 1))
    }

    public func allowsPointAdjustment(
        currentScore: Int,
        opponentScore: Int,
        setNumber: Int,
        delta: Int
    ) -> Bool {
        guard delta != 0 else { return false }
        let next = currentScore + delta
        return next >= 0 && next <= maxEditablePointsBeforeSetWin(
            opponentScore: opponentScore,
            setNumber: setNumber
        )
    }

    /// Aligns with Android `resolveRallyDecidingSetSideSwitchPoint`:
    /// ping-pong uses `points/2` (11→5); badminton uses `(points+1)/2` (21→11).
    public static func decidingSetSideSwitchPoint(for gameType: GameType, pointsPerSet: Int) -> Int? {
        let points = max(1, pointsPerSet)
        switch gameType {
        case .pingpong, .pingpongDoubles:
            return max(1, points / 2)
        case .badminton, .badmintonDoubles:
            return max(1, (points + 1) / 2)
        default:
            return nil
        }
    }

    /// iOS badminton formats: 11 → 15, 15 → 21, 21 → 30.
    /// Values between the supported presets follow the next higher cap.
    public static func badmintonPointCap(for pointsPerSet: Int) -> Int? {
        let points = max(1, pointsPerSet)
        if points > 21 { return nil }
        if points <= 11 { return 15 }
        if points < 21 { return 21 }
        return 30
    }

    public static func pingPong(maxSets: Int = 5, matchCompletionMode: MatchCompletionMode = .bestOf) -> Self {
        .init(
            maxSets: maxSets,
            pointsToWinSet: 11,
            decidingSetSideSwitchPoint: decidingSetSideSwitchPoint(for: .pingpong, pointsPerSet: 11),
            servingModel: .pingPongTwoServes,
            matchCompletionMode: matchCompletionMode
        )
    }

    public static func badminton(maxSets: Int = 3, matchCompletionMode: MatchCompletionMode = .bestOf) -> Self {
        .init(
            maxSets: maxSets,
            pointsToWinSet: 21,
            pointCap: badmintonPointCap(for: 21),
            decidingSetSideSwitchPoint: decidingSetSideSwitchPoint(for: .badminton, pointsPerSet: 21),
            matchCompletionMode: matchCompletionMode,
            sportProfile: .badminton
        )
    }

    /// 匹克球可选目标分范围：与安卓 3.4 一致，放开到 1–99 的任意整数。
    public static let pickleballTargetScoreRange = 1...99

    /// 匹克球目标分归一化：1–99 的整数原样保留，缺省或越界回退 11。
    /// 语义对齐安卓 `PickleballMatchEngine.normalizeTargetScore` 与鸿蒙
    /// `normalizePickleballTargetScore`：手表/手机 handoff 与云端记录带来的
    /// 自定义目标分不再被旧的白名单静默改成 11。
    public static func normalizePickleballTargetScore(_ targetScore: Int?) -> Int {
        guard let targetScore, pickleballTargetScoreRange.contains(targetScore) else { return 11 }
        return targetScore
    }

    /// 匹克球规则集。目标分经 `normalizePickleballTargetScore` 归一化后写入，
    /// 调用方不再需要自己过滤 11/15/21 档位。
    public static func pickleball(
        maxSets: Int = 3,
        targetScore: Int? = nil,
        matchCompletionMode: MatchCompletionMode = .bestOf
    ) -> Self {
        .init(
            maxSets: maxSets,
            pointsToWinSet: normalizePickleballTargetScore(targetScore),
            pointCap: nil,
            useRallyScoring: false,
            matchCompletionMode: matchCompletionMode,
            nextSetServerModel: .opening,
            sportProfile: .pickleball
        )
    }

    public static func volleyball(maxSets: Int = 5) -> Self {
        .init(
            maxSets: maxSets,
            pointsToWinSet: 25,
            finalSetPointsToWin: 15,
            decidingSetSideSwitchPoint: 8,
            nextSetServerModel: .alternateFromOpening
        )
    }

    public static func airVolleyball(maxSets: Int = 3) -> Self {
        .init(
            maxSets: maxSets,
            pointsToWinSet: 21,
            finalSetPointsToWin: 15,
            decidingSetSideSwitchPoint: 8,
            nextSetServerModel: .alternateFromOpening
        )
    }

    public static func beachVolleyball(maxSets: Int = 3) -> Self {
        .init(
            maxSets: maxSets,
            pointsToWinSet: 21,
            finalSetPointsToWin: 15,
            sideSwitchEveryTotalPoints: 7,
            finalSetSideSwitchEveryTotalPoints: 5,
            nextSetServerModel: .alternateFromOpening
        )
    }

    public static func foosball(maxSets: Int = 3) -> Self {
        .init(
            maxSets: maxSets,
            pointsToWinSet: 5,
            winByTwo: false,
            servingModel: .concedingSideServes
        )
    }
}

/// ITSF 7.1.1.2. Only local foosball sessions opt in. Missing in legacy snapshots.
public enum FoosballEnds: String, Codable, Sendable {
    case firstGame, pending, alternate, stay
}

public struct RallyMatchState: Codable, Equatable, Sendable {
    public var rules: RallyRuleSet
    public var leftName: String
    public var rightName: String
    public var leftPoints: Int
    public var rightPoints: Int
    public var leftSets: Int
    public var rightSets: Int
    public var servingSide: MatchSide
    public var openingServerSide: MatchSide
    public var firstServerInSet: MatchSide
    public var finished: Bool
    public var sidesSwapped: Bool
    public var doubles: RallyDoublesState?
    /// Optional for completed historical snapshots written before
    /// score-correction replay was introduced.
    public var currentSetReplay: RallyCurrentSetReplay?
    public var foosballEnds: FoosballEnds? = nil
    /// Optional administrative actions added for table-tennis 2.1. Keeping
    /// this optional lets 2.0 snapshots decode unchanged.
    public var pingPongAdministrativeActions: [PingPongAdministrativeAction]?
    /// The penalized side when the referee confirms a loss after two red cards.
    /// Optional so snapshots written before this rule was introduced still decode.
    /// 羽毛球取消资格复用同一字段（对齐安卓 TableTennisForfeit 共用 forfeit 记录）。
    public var pingPongForfeitSide: MatchSide?
    /// 羽毛球判罚记录（红黄牌/取消资格）。可选让旧快照解码不变。
    public var badmintonMisconductActions: [BadmintonMisconductAction]?
    /// New-sport setup metadata kept in the local snapshot so team formats
    /// and names survive draft recovery and record restart.
    public var competitionFormat: CompetitionFormat?
    public var competitionPlayerNames: [String]?
    public var officialBreakState: OfficialBreakState?

    public var currentSet: Int { leftSets + rightSets + 1 }

    fileprivate mutating func finishByForfeit(_ side: MatchSide) {
        (leftSets, rightSets) = rules.matchCompletionMode.forfeitSetScore(
            maxSets: rules.maxSets, left: leftSets, right: rightSets, loser: side)
        pingPongForfeitSide = side
        finished = true
    }
}

public enum PingPongAdministrativeActionType: String, Codable, Equatable, Sendable {
    case timeout
    case medicalTimeout = "medical_timeout"
    case yellowCard = "yellow_card"
    case redCard = "red_card"
    case forfeit
}

/// 判罚动作的确定性 id（联动 P0）：手机与手表会对同一判罚意图各自独立 reduce，
/// 随机 `UUID()` 会进入权威快照，使 LinkStateHash 必然失配并触发整场重同步。
/// id 改为对 (领域, 类型, 边, 时间戳, 前序条数) 的 FNV-1a 双车道派生；这些输入在
/// 联动提交、乐观显示与撤销重放路径上都是双端一致的确定值。旧持久化中的随机
/// UUID 仍按字段原值解码，互不影响。
enum RallyActionId {
    static func uuid(
        domain: String,
        discriminator: String,
        side: MatchSide,
        epochMilliseconds: Int64,
        priorCount: Int
    ) -> UUID {
        let canonical = "\(domain)|\(discriminator)|\(side.rawValue)|\(epochMilliseconds)|\(priorCount)"
        let bytes = Array(canonical.utf8)
        func fnv1a(suffix: UInt8) -> UInt64 {
            var hash: UInt64 = 0xCBF2_9CE4_8422_2325
            for byte in bytes {
                hash ^= UInt64(byte)
                hash = hash &* 0x0000_0100_0000_01B3
            }
            hash ^= UInt64(suffix)
            return hash &* 0x0000_0100_0000_01B3
        }
        let high = withUnsafeBytes(of: fnv1a(suffix: 0x01).bigEndian, Array.init)
        let low = withUnsafeBytes(of: fnv1a(suffix: 0x02).bigEndian, Array.init)
        return UUID(uuid: (
            high[0], high[1], high[2], high[3], high[4], high[5], (high[6] & 0x0f) | 0x40, high[7],
            (low[0] & 0x3f) | 0x80, low[1], low[2], low[3], low[4], low[5], low[6], low[7]
        ))
    }
}

public struct PingPongAdministrativeAction: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let type: PingPongAdministrativeActionType
    public let side: MatchSide
    public let epochMilliseconds: Int64

    public init(
        id: UUID = UUID(),
        type: PingPongAdministrativeActionType,
        side: MatchSide,
        epochMilliseconds: Int64
    ) {
        self.id = id
        self.type = type
        self.side = side
        self.epochMilliseconds = epochMilliseconds
    }

    /// Reducer 入口：由可复现输入派生跨端一致的 id（见 `RallyActionId`）。
    /// `priorCount` 是该通道判罚数组在追加本条之前的前序条数。
    init(
        type: PingPongAdministrativeActionType,
        side: MatchSide,
        epochMilliseconds: Int64,
        priorCount: Int
    ) {
        self.init(
            id: RallyActionId.uuid(
                domain: "jifen.rally.pingpong-admin", discriminator: type.rawValue,
                side: side, epochMilliseconds: epochMilliseconds, priorCount: priorCount
            ),
            type: type, side: side, epochMilliseconds: epochMilliseconds
        )
    }
}

public struct PingPongAdministrativeStatus: Equatable, Sendable {
    public let timeoutUsed: Bool
    public let medicalTimeoutCount: Int
    public let hasYellowCard: Bool
    public let redCardCount: Int
}

public enum PingPongPenaltyStage: String, Codable, Equatable, Sendable {
    case yellow
    case firstRed = "first_red"
    case secondRed = "second_red"
    case report

    public var administrativeActionType: PingPongAdministrativeActionType? {
        switch self {
        case .yellow: .yellowCard
        case .firstRed, .secondRed: .redCard
        case .report: nil
        }
    }

    public var opponentPenaltyPoints: Int {
        switch self {
        case .firstRed: 1
        case .secondRed: 2
        case .yellow, .report: 0
        }
    }
}

/// 羽毛球判罚档位。rawValue 逐字对齐安卓 `S1DualSideSessionViewModel` 的
/// bd_yellow / bd_red / bd_disqualify，保证跨端记录与投屏互通。
public enum BadmintonMisconductKind: String, Codable, Equatable, Sendable {
    /// 黄牌：仅记录，不加分。
    case yellow = "bd_yellow"
    /// 红牌：判给对方 1 分（罚分被引擎吞掉时不落牌）。
    case red = "bd_red"
    /// 取消资格：判负完赛，胜方由判负事件推导。
    case disqualify = "bd_disqualify"
}

public struct BadmintonMisconductAction: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let kind: BadmintonMisconductKind
    public let side: MatchSide
    public let epochMilliseconds: Int64

    public init(
        id: UUID = UUID(),
        kind: BadmintonMisconductKind,
        side: MatchSide,
        epochMilliseconds: Int64
    ) {
        self.id = id
        self.kind = kind
        self.side = side
        self.epochMilliseconds = epochMilliseconds
    }

    /// Reducer 入口：由可复现输入派生跨端一致的 id（见 `RallyActionId`）。
    init(
        kind: BadmintonMisconductKind,
        side: MatchSide,
        epochMilliseconds: Int64,
        priorCount: Int
    ) {
        self.init(
            id: RallyActionId.uuid(
                domain: "jifen.rally.badminton-misconduct", discriminator: kind.rawValue,
                side: side, epochMilliseconds: epochMilliseconds, priorCount: priorCount
            ),
            kind: kind, side: side, epochMilliseconds: epochMilliseconds
        )
    }
}

public struct BadmintonMisconductStatus: Equatable, Sendable {
    public let yellowCount: Int
    public let redCount: Int
    public let disqualified: Bool
}

public extension RallyMatchState {
    func pingPongAdministrativeStatus(for side: MatchSide) -> PingPongAdministrativeStatus {
        let actions = (pingPongAdministrativeActions ?? []).filter { $0.side == side }
        return PingPongAdministrativeStatus(
            timeoutUsed: actions.contains { $0.type == .timeout },
            medicalTimeoutCount: actions.filter { $0.type == .medicalTimeout }.count,
            // Android 3.1 renders a yellow marker for either an explicit yellow
            // card or any red card; a red card therefore always implies yellow.
            hasYellowCard: actions.contains { $0.type == .yellowCard || $0.type == .redCard },
            redCardCount: actions.filter { $0.type == .redCard }.count
        )
    }

    func pingPongPenaltyStage(for side: MatchSide) -> PingPongPenaltyStage {
        let status = pingPongAdministrativeStatus(for: side)
        if status.redCardCount >= 2 { return .report }
        if status.redCardCount == 1 { return .secondRed }
        if status.hasYellowCard { return .firstRed }
        return .yellow
    }

    /// 羽毛球判罚状态：黄牌累计张数、红牌张数、是否已被取消资格。
    /// 对齐安卓 resolveBadmintonMarkerStates（黄/红不设上限钳制，由 UI 决定展示）。
    func badmintonMisconductStatus(for side: MatchSide) -> BadmintonMisconductStatus {
        let actions = (badmintonMisconductActions ?? []).filter { $0.side == side }
        return BadmintonMisconductStatus(
            yellowCount: actions.filter { $0.kind == .yellow }.count,
            redCount: actions.filter { $0.kind == .red }.count,
            disqualified: actions.contains { $0.kind == .disqualify }
        )
    }
}

public enum RallyCurrentSetReplayAction: Codable, Equatable, Sendable {
    case pointWon(MatchSide)
    case exchangeSides
}

public struct RallyCurrentSetReplay: Codable, Equatable, Sendable {
    public let baselineLeftPoints: Int
    public let baselineRightPoints: Int
    public let baselineServingSide: MatchSide
    public let baselineFirstServerInSet: MatchSide
    public let baselineSidesSwapped: Bool
    public let baselineDoubles: RallyDoublesState?
    public var actions: [RallyCurrentSetReplayAction]

    public init(
        baselineLeftPoints: Int,
        baselineRightPoints: Int,
        baselineServingSide: MatchSide,
        baselineFirstServerInSet: MatchSide,
        baselineSidesSwapped: Bool,
        baselineDoubles: RallyDoublesState?,
        actions: [RallyCurrentSetReplayAction] = []
    ) {
        self.baselineLeftPoints = baselineLeftPoints
        self.baselineRightPoints = baselineRightPoints
        self.baselineServingSide = baselineServingSide
        self.baselineFirstServerInSet = baselineFirstServerInSet
        self.baselineSidesSwapped = baselineSidesSwapped
        self.baselineDoubles = baselineDoubles
        self.actions = actions
    }
}

public enum RallyMatchIntent: Codable, Equatable, Sendable {
    case pointWon(MatchSide)
    case setNames(left: String, right: String)
    case setBeachVolleyballPlayers([String])
    case adjustPoints(side: MatchSide, delta: Int)
    case adjustSets(side: MatchSide, delta: Int)
    case setDoublesPlayerName(slot: Int, name: String)
    /// Retained for decoding and replaying timelines written by older clients.
    case confirmPingPongDoublesOpening(serverSlot: Int, receiverSlot: Int?)
    case exchangeSides
    case chooseFoosballEnds(alternate: Bool)
    case finish
    case reset
    case pingPongAdministrativeAction(type: PingPongAdministrativeActionType, side: MatchSide)
    case pingPongForfeit(side: MatchSide)
    /// 羽毛球判罚（红黄牌/取消资格）。取消资格即判负完赛。
    case badmintonMisconduct(side: MatchSide, kind: BadmintonMisconductKind)
    case setOfficialBreakState(OfficialBreakState?)
}

public enum RallyMatchEvent: Codable, Equatable, Sendable {
    case pointScored(side: MatchSide, leftPoints: Int, rightPoints: Int)
    case pointsAdjusted(side: MatchSide, delta: Int, leftPoints: Int, rightPoints: Int)
    case sideOut(servingSide: MatchSide, leftPoints: Int, rightPoints: Int)
    case pickleballSecondServer(servingSide: MatchSide, leftPoints: Int, rightPoints: Int)
    case setCompleted(winner: MatchSide, setNumber: Int, leftPoints: Int, rightPoints: Int, leftSets: Int, rightSets: Int)
    case sidesExchangeReminder
    case sidesExchanged
    case matchFinished(winner: MatchSide?)
    case matchReset
    case pingPongAdministrativeAction(PingPongAdministrativeAction)
    case badmintonMisconduct(BadmintonMisconductAction)
    case officialBreakChanged(OfficialBreakState?)
}

public enum RallyMatchEngine {
    public static func initial(
        leftName: String,
        rightName: String,
        rules: RallyRuleSet,
        openingServer: MatchSide = .left,
        doubles: RallyDoublesState? = nil,
        competitionFormat: CompetitionFormat? = nil,
        competitionPlayerNames: [String]? = nil
    ) -> RallyMatchState {
        var state = RallyMatchState(
            rules: rules,
            leftName: leftName,
            rightName: rightName,
            leftPoints: 0,
            rightPoints: 0,
            leftSets: 0,
            rightSets: 0,
            servingSide: openingServer,
            openingServerSide: openingServer,
            firstServerInSet: openingServer,
            finished: false,
            sidesSwapped: false,
            doubles: doubles,
            currentSetReplay: nil,
            pingPongAdministrativeActions: nil,
            pingPongForfeitSide: nil,
            badmintonMisconductActions: nil,
            competitionFormat: competitionFormat,
            competitionPlayerNames: competitionPlayerNames,
            officialBreakState: nil
        )
        if rules.useRallyScoring, case .pickleball(var rotation) = state.doubles?.rotation {
            rotation.serverNumber = 1
            state.doubles?.rotation = .pickleball(rotation)
        }
        state.currentSetReplay = RallyCurrentSetReplay(
            baselineLeftPoints: 0,
            baselineRightPoints: 0,
            baselineServingSide: openingServer,
            baselineFirstServerInSet: openingServer,
            baselineSidesSwapped: false,
            baselineDoubles: state.doubles
        )
        return state
    }

    public static func score(for side: MatchSide, in state: RallyMatchState) -> Int {
        side == .left ? state.leftPoints : state.rightPoints
    }
}

public struct RallyMatchReducer: DomainReducer {
    public init() {}

    public func reduce(
        state: RallyMatchState,
        intent: RallyMatchIntent,
        at epochMilliseconds: Int64
    ) -> ReduceResult<RallyMatchState, RallyMatchEvent> {
        if state.officialBreakState?.isRunning == true {
            switch intent {
            case .pointWon, .adjustPoints, .adjustSets:
                return .rejected(state: state, reason: "Scoring is unavailable during an official break")
            default:
                break
            }
        }

        switch intent {
        case .pointWon(let side):
            return pointWon(side, state: state)
        case .setNames(let left, let right):
            return .init(state: withNames(left: left, right: right, state: state))
        case .setBeachVolleyballPlayers(let names):
            guard names.count == 4 else { return .init(state: state) }
            var next = withNames(
                left: BeachVolleyballNames.join(names[0], names[1]),
                right: BeachVolleyballNames.join(names[2], names[3]),
                state: state
            )
            guard !next.leftName.isEmpty, !next.rightName.isEmpty else { return .init(state: state) }
            next.competitionFormat = .doubles
            next.competitionPlayerNames = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            return .init(state: next)
        case .adjustPoints(let side, let delta):
            return adjustPoints(side: side, delta: delta, state: state)
        case .adjustSets(let side, let delta):
            return adjustSets(side: side, delta: delta, state: state)
        case .setDoublesPlayerName(let slot, let name):
            return setDoublesPlayerName(slot: slot, name: name, state: state)
        case .confirmPingPongDoublesOpening(let serverSlot, let receiverSlot):
            return confirmPingPongDoublesOpening(
                serverSlot: serverSlot,
                receiverSlot: receiverSlot,
                state: state
            )
        case .chooseFoosballEnds(let alternate):
            guard state.foosballEnds == .pending, state.currentSet == 2, !state.finished,
                  state.leftPoints == 0, state.rightPoints == 0 else {
                return .rejected(state: state, reason: "No pending foosball side choice")
            }
            var next = alternate ? exchanged(state, recordsReplay: false) : state
            next.foosballEnds = alternate ? .alternate : .stay
            next.currentSetReplay = makeCurrentSetReplayBaseline(from: next)
            return .init(state: next, events: alternate ? [.sidesExchanged] : [])
        case .exchangeSides:
            return .init(state: exchanged(state, recordsReplay: true), events: [.sidesExchanged])
        case .finish:
            guard !state.finished else { return .rejected(state: state, reason: "Match is already finished") }
            return .init(state: finished(state), events: [.matchFinished(winner: winner(of: state))])
        case .reset:
            let reset = RallyMatchEngine.initial(
                leftName: state.leftName,
                rightName: state.rightName,
                rules: state.rules,
                openingServer: state.openingServerSide,
                doubles: resetDoubles(state.doubles, openingServer: state.openingServerSide),
                competitionFormat: state.competitionFormat,
                competitionPlayerNames: state.competitionPlayerNames
            )
            var restoredReset = reset
            restoredReset.officialBreakState = nil
            if state.foosballEnds != nil { restoredReset.foosballEnds = .firstGame }
            return .init(state: restoredReset, events: [.matchReset])
        case .pingPongAdministrativeAction(let type, let side):
            guard state.rules.servingModel == .pingPongTwoServes, !state.finished else {
                return .rejected(state: state, reason: "Administrative action is unavailable")
            }
            let status = state.pingPongAdministrativeStatus(for: side)
            if type == .timeout, status.timeoutUsed {
                return .rejected(state: state, reason: "Timeout has already been used")
            }
            if type == .forfeit {
                return .rejected(state: state, reason: "Use the forfeit confirmation intent")
            }
            if type == .yellowCard || type == .redCard {
                guard state.pingPongPenaltyStage(for: side).administrativeActionType == type else {
                    return .rejected(state: state, reason: "Penalty must follow the automatic sequence")
                }
            }
            let action = PingPongAdministrativeAction(
                type: type,
                side: side,
                epochMilliseconds: epochMilliseconds,
                priorCount: (state.pingPongAdministrativeActions ?? []).count
            )
            var next = state
            next.pingPongAdministrativeActions = (next.pingPongAdministrativeActions ?? []) + [action]
            let penaltyPoints = type == .redCard
                ? state.pingPongPenaltyStage(for: side).opponentPenaltyPoints
                : 0
            guard penaltyPoints > 0 else {
                return .init(state: next, events: [.pingPongAdministrativeAction(action)])
            }

            var events: [RallyMatchEvent] = [.pingPongAdministrativeAction(action)]
            for _ in 0..<penaltyPoints where !next.finished {
                let pointResult = pointWon(side.opposite, state: next)
                guard pointResult.accepted else { break }
                next = pointResult.state
                events.append(contentsOf: pointResult.events)
            }
            return .init(state: next, events: events)
        case .pingPongForfeit(let side):
            guard state.rules.servingModel == .pingPongTwoServes,
                  !state.finished,
                  state.pingPongPenaltyStage(for: side) == .report else {
                return .rejected(state: state, reason: "Forfeit is unavailable before two red cards")
            }
            let action = PingPongAdministrativeAction(
                type: .forfeit,
                side: side,
                epochMilliseconds: epochMilliseconds,
                priorCount: (state.pingPongAdministrativeActions ?? []).count
            )
            var next = state
            next.pingPongAdministrativeActions = (next.pingPongAdministrativeActions ?? []) + [action]
            next.finishByForfeit(side)
            return .init(
                state: next,
                events: [.pingPongAdministrativeAction(action), .matchFinished(winner: side.opposite)]
            )
        case .badmintonMisconduct(let side, let kind):
            // 对齐安卓羽毛球判罚：仅 badminton profile 可用；判负后不再受理。
            guard state.rules.sportProfile == .badminton, !state.finished else {
                return .rejected(state: state, reason: "Badminton misconduct is unavailable")
            }
            let action = BadmintonMisconductAction(
                kind: kind,
                side: side,
                epochMilliseconds: epochMilliseconds,
                priorCount: (state.badmintonMisconductActions ?? []).count
            )
            var next = state
            next.badmintonMisconductActions = (next.badmintonMisconductActions ?? []) + [action]
            switch kind {
            case .yellow:
                // 黄牌仅记录，不加分。
                return .init(state: next, events: [.badmintonMisconduct(action)])
            case .red:
                // 红牌判给对方 1 分；罚分被引擎吞掉（无得分事件）时不落牌。
                let pointResult = pointWon(side.opposite, state: next)
                guard pointResult.accepted,
                      pointResult.events.contains(where: { event in
                          if case .pointScored = event { return true }
                          return false
                      }) else {
                    return .rejected(state: state, reason: "Red-card penalty point was not awarded")
                }
                var events: [RallyMatchEvent] = [.badmintonMisconduct(action)]
                events.append(contentsOf: pointResult.events)
                return .init(state: pointResult.state, events: events)
            case .disqualify:
                next.finishByForfeit(side)
                return .init(
                    state: next,
                    events: [.badmintonMisconduct(action), .matchFinished(winner: side.opposite)]
                )
            }
        case .setOfficialBreakState(let breakState):
            var next = state
            next.officialBreakState = breakState
            return .init(state: next, events: [.officialBreakChanged(breakState)])
        }
    }

    private func pointWon(
        _ side: MatchSide,
        state: RallyMatchState,
        recordsReplay: Bool = true
    ) -> ReduceResult<RallyMatchState, RallyMatchEvent> {
        guard !state.finished else { return .rejected(state: state, reason: "Match is already finished") }

        var prepared = state
        if var doubles = prepared.doubles,
           case .pingPong(var rotation) = doubles.rotation,
           rotation.pendingGameOpening != nil {
            // Older saved matches may still contain the retired opening-order prompt.
            // Clear it on the first rally so those matches can continue normally.
            rotation.pendingGameOpening = nil
            doubles.rotation = .pingPong(rotation)
            prepared.doubles = doubles
        }
        if recordsReplay, state.rules.useRallyScoring {
            if prepared.currentSetReplay == nil {
                prepared.currentSetReplay = makeCurrentSetReplayBaseline(from: prepared)
            }
            prepared.currentSetReplay?.actions.append(.pointWon(side))
        }

        if usesPickleballServeRules(prepared) {
            return pickleballPointWon(side, state: prepared)
        }

        if !prepared.rules.useRallyScoring,
           prepared.rules.servingModel == .scorerServes,
           side != prepared.servingSide {
            var next = prepared
            next.servingSide = side
            return .init(state: next)
        }
        var next = prepared
        if side == .left { next.leftPoints += 1 } else { next.rightPoints += 1 }
        if let cap = effectivePointCap(in: state, setNumber: state.currentSet) {
            next.leftPoints = min(next.leftPoints, cap)
            next.rightPoints = min(next.rightPoints, cap)
        }
        next.doubles = advanceDoubles(previous: prepared, next: next, scorer: side)
        next.servingSide = nextServer(after: side, state: next)
        return finalizePointResult(previous: prepared, next: next, scoredSide: side)
    }

    private func usesPickleballServeRules(_ state: RallyMatchState) -> Bool {
        if state.rules.sportProfile == .pickleball { return true }
        if case .pickleball = state.doubles?.rotation { return true }
        // Pickleball is the only singles rally-family ruleset using side-out scoring.
        return !state.rules.useRallyScoring
    }

    /// Aligns with Android `PickleballMatchEngine.recordRally`.
    private func pickleballPointWon(
        _ side: MatchSide,
        state: RallyMatchState
    ) -> ReduceResult<RallyMatchState, RallyMatchEvent> {
        if state.rules.useRallyScoring {
            return pickleballRallyPointWon(side, state: state)
        }
        return pickleballTraditionalPointWon(side, state: state)
    }

    private func pickleballTraditionalPointWon(
        _ side: MatchSide,
        state: RallyMatchState
    ) -> ReduceResult<RallyMatchState, RallyMatchEvent> {
        if side != state.servingSide {
            var next = state
            applyPickleballSideOut(&next)
            let event: RallyMatchEvent = next.servingSide == state.servingSide
                ? .pickleballSecondServer(servingSide: next.servingSide, leftPoints: next.leftPoints, rightPoints: next.rightPoints)
                : .sideOut(servingSide: next.servingSide, leftPoints: next.leftPoints, rightPoints: next.rightPoints)
            return .init(state: next, events: [event])
        }

        var next = state
        if side == .left { next.leftPoints += 1 } else { next.rightPoints += 1 }
        if let cap = effectivePointCap(in: state, setNumber: state.currentSet) {
            next.leftPoints = min(next.leftPoints, cap)
            next.rightPoints = min(next.rightPoints, cap)
        }
        if case .pickleball(var rotation) = next.doubles?.rotation {
            togglePickleballPartnerSwap(&rotation, servingTeam0: state.servingSide == .left)
            if rotation.isFirstServeOfGame {
                rotation.isFirstServeOfGame = false
            }
            refreshPickleballDoublesSlots(&rotation, servingTeam0: next.servingSide == .left)
            next.doubles?.rotation = .pickleball(rotation)
        }
        next.servingSide = side
        return finalizePointResult(previous: state, next: next, scoredSide: side)
    }

    private func pickleballRallyPointWon(
        _ side: MatchSide,
        state: RallyMatchState
    ) -> ReduceResult<RallyMatchState, RallyMatchEvent> {
        var next = state
        if side == .left { next.leftPoints += 1 } else { next.rightPoints += 1 }
        if let cap = effectivePointCap(in: state, setNumber: state.currentSet) {
            next.leftPoints = min(next.leftPoints, cap)
            next.rightPoints = min(next.rightPoints, cap)
        }

        if case .pickleball(var rotation) = next.doubles?.rotation {
            togglePickleballPartnerSwap(&rotation, servingTeam0: side == .left)
            rotation.serverNumber = 1
            rotation.isFirstServeOfGame = false
            if side == state.servingSide {
                refreshPickleballDoublesSlots(&rotation, servingTeam0: side == .left)
            } else {
                next.servingSide = side
                startPickleballDoublesService(&rotation, servingTeam0: side == .left)
            }
            next.doubles?.rotation = .pickleball(rotation)
        } else {
            next.servingSide = state.servingSide.opposite
        }

        return finalizePointResult(previous: state, next: next, scoredSide: side)
    }

    private func applyPickleballSideOut(_ state: inout RallyMatchState) {
        if case .pickleball(var rotation) = state.doubles?.rotation {
            if !rotation.isFirstServeOfGame && rotation.serverNumber == 1 {
                rotation.serverNumber = 2
                rotation.serverSlotIndex = doublesPartnerSlot(rotation.serverSlotIndex)
                refreshPickleballDoublesSlots(&rotation, servingTeam0: state.servingSide == .left)
            } else {
                state.servingSide = state.servingSide.opposite
                rotation.isFirstServeOfGame = false
                startPickleballDoublesService(&rotation, servingTeam0: state.servingSide == .left)
            }
            state.doubles?.rotation = .pickleball(rotation)
        } else {
            state.servingSide = state.servingSide.opposite
        }
    }

    private func finalizePointResult(
        previous: RallyMatchState,
        next initialNext: RallyMatchState,
        scoredSide: MatchSide
    ) -> ReduceResult<RallyMatchState, RallyMatchEvent> {
        var next = initialNext
        var events: [RallyMatchEvent] = [
            .pointScored(side: scoredSide, leftPoints: next.leftPoints, rightPoints: next.rightPoints)
        ]

        let setNumber = previous.currentSet
        if let setWinner = setWinner(in: next, setNumber: setNumber) {
            let finalLeftPoints = next.leftPoints
            let finalRightPoints = next.rightPoints
            if setWinner == .left { next.leftSets += 1 } else { next.rightSets += 1 }
            events.append(.setCompleted(
                winner: setWinner,
                setNumber: setNumber,
                leftPoints: finalLeftPoints,
                rightPoints: finalRightPoints,
                leftSets: next.leftSets,
                rightSets: next.rightSets
            ))
            if next.rules.isMatchFinished(leftSets: next.leftSets, rightSets: next.rightSets) {
                next.finished = true
                events.append(.matchFinished(winner: winner(of: next)))
                return .init(state: next, events: events)
            }
            next.leftPoints = 0
            next.rightPoints = 0
            next.firstServerInSet = nextFirstServer(for: next)
            next.servingSide = next.firstServerInSet
            next.doubles = startNextSetDoubles(
                next.doubles, servingSide: next.firstServerInSet, useRallyScoring: next.rules.useRallyScoring
            )
            if next.foosballEnds == .firstGame && setNumber == 1 {
                next.foosballEnds = .pending
            } else if next.foosballEnds == .alternate || (next.foosballEnds == nil && next.rules.autoChangeSides) {
                next = exchanged(next, recordsReplay: false)
                events.append(.sidesExchanged)
            }
            next.currentSetReplay = makeCurrentSetReplayBaseline(from: next)
            return .init(state: next, events: events)
        }

        if previous.rules.useRallyScoring, case .pickleball = next.doubles?.rotation,
           previous.servingSide != next.servingSide {
            events.append(.sideOut(servingSide: next.servingSide, leftPoints: next.leftPoints, rightPoints: next.rightPoints))
        }

        if shouldRemindSideChange(previous: previous, next: next) {
            if next.rules.autoChangeSides {
                next = exchanged(next, recordsReplay: false)
                events.append(.sidesExchanged)
            } else {
                events.append(.sidesExchangeReminder)
            }
        }
        return .init(state: next, events: events)
    }

    private func setWinner(in state: RallyMatchState, setNumber: Int) -> MatchSide? {
        let target = state.rules.target(for: setNumber)
        if let cap = effectivePointCap(in: state, setNumber: setNumber), max(state.leftPoints, state.rightPoints) >= cap {
            return state.leftPoints == state.rightPoints ? nil : (state.leftPoints > state.rightPoints ? .left : .right)
        }
        if effectiveWinByTwo(in: state, setNumber: setNumber) {
            guard abs(state.leftPoints - state.rightPoints) >= 2 else { return nil }
        }
        guard max(state.leftPoints, state.rightPoints) >= target else { return nil }
        if state.leftPoints == state.rightPoints { return nil }
        return state.leftPoints > state.rightPoints ? .left : .right
    }

    private func effectivePointCap(in state: RallyMatchState, setNumber: Int) -> Int? {
        if setNumber == state.rules.maxSets, let finalCap = state.rules.finalSetPointCap {
            return finalCap
        }
        return state.rules.pointCap
    }

    private func effectiveWinByTwo(in state: RallyMatchState, setNumber: Int) -> Bool {
        if setNumber == state.rules.maxSets, let finalWinByTwo = state.rules.finalSetWinByTwo {
            return finalWinByTwo
        }
        return state.rules.winByTwo
    }

    private func nextServer(after scorer: MatchSide, state: RallyMatchState) -> MatchSide {
        switch state.rules.servingModel {
        case .scorerServes:
            return scorer
        case .concedingSideServes:
            return scorer.opposite
        case .pingPongTwoServes:
            let turns = pingPongServiceTurns(left: state.leftPoints, right: state.rightPoints,
                                             target: state.rules.target(for: state.currentSet),
                                             everyFive: state.rules.usesFivePointService)
            return turns.isMultiple(of: 2) ? state.firstServerInSet : state.firstServerInSet.opposite
        }
    }

    private func nextFirstServer(for state: RallyMatchState) -> MatchSide {
        if state.rules.sportProfile == .pickleball {
            if case .pickleball = state.doubles?.rotation {
                return state.currentSet.isMultiple(of: 2)
                    ? state.openingServerSide.opposite
                    : state.openingServerSide
            }
            return state.openingServerSide
        }
        switch state.rules.nextSetServerModel {
        case .opening:
            return state.openingServerSide
        case .alternateFromOpening:
            return state.currentSet.isMultiple(of: 2)
                ? state.openingServerSide.opposite
                : state.openingServerSide
        case .scorerContinues:
            break
        }
        guard state.rules.servingModel == .pingPongTwoServes else { return state.servingSide }
        return state.currentSet.isMultiple(of: 2) ? state.openingServerSide.opposite : state.openingServerSide
    }

    private func shouldRemindSideChange(previous: RallyMatchState, next: RallyMatchState) -> Bool {
        let isFinalSet = previous.currentSet == previous.rules.maxSets
        let interval = isFinalSet
            ? previous.rules.finalSetSideSwitchEveryTotalPoints ?? previous.rules.sideSwitchEveryTotalPoints
            : previous.rules.sideSwitchEveryTotalPoints
        let allowsInterval = previous.rules.servingModel != .pingPongTwoServes
        if allowsInterval, let interval, interval > 0 {
            let previousTotal = previous.leftPoints + previous.rightPoints
            let nextTotal = next.leftPoints + next.rightPoints
            if previousTotal / interval < nextTotal / interval {
                return true
            }
        }
        guard previous.currentSet == previous.rules.maxSets,
              let point = previous.rules.decidingSetSideSwitchPoint else { return false }
        return max(previous.leftPoints, previous.rightPoints) < point && max(next.leftPoints, next.rightPoints) >= point
    }

    private func advanceDoubles(
        previous: RallyMatchState,
        next: RallyMatchState,
        scorer: MatchSide
    ) -> RallyDoublesState? {
        guard var doubles = previous.doubles else { return nil }
        switch doubles.rotation {
        case .pingPong(let rotation):
            let result = advancePingPongDoublesRotation(
                current: rotation,
                previousTeam0Score: previous.leftPoints,
                previousTeam1Score: previous.rightPoints,
                nextTeam0Score: next.leftPoints,
                nextTeam1Score: next.rightPoints,
                pointsToWin: previous.rules.target(for: previous.currentSet),
                isDecidingSet: previous.currentSet == previous.rules.maxSets,
                everyFive: previous.rules.usesFivePointService
            )
            doubles.rotation = .pingPong(result.state)
        case .badminton(let rotation):
            doubles.rotation = .badminton(advanceBadmintonDoublesRotation(
                current: rotation,
                scoringTeam0: scorer == .left,
                nextTeam0Score: next.leftPoints,
                nextTeam1Score: next.rightPoints
            ))
        case .pickleball:
            break
        case .foosball:
            break
        }
        return doubles
    }

    private func startNextSetDoubles(
        _ doubles: RallyDoublesState?,
        servingSide: MatchSide,
        useRallyScoring: Bool
    ) -> RallyDoublesState? {
        guard var doubles else { return nil }
        switch doubles.rotation {
        case .pingPong(let rotation):
            let interactive = rotation.confirmedOpeningOrder == true
            let server = interactive ? rotation.openingReceiverSlotIndex : (servingSide == .left ? 0 : 1)
            let receiver = pingPongDoublesReceiverForNextGame(
                chosenServerSlotIndex: server,
                previousOpeningServerSlotIndex: rotation.openingServerSlotIndex,
                previousOpeningReceiverSlotIndex: rotation.openingReceiverSlotIndex
            ) ?? (server == 0 ? 1 : 0)
            var next = createPingPongDoublesRotation(
                openingServerSlotIndex: server,
                openingReceiverSlotIndex: receiver,
                pendingGameOpening: interactive ? .init(
                    servingTeam0: servingSide == .left,
                    previousOpeningServerSlotIndex: rotation.openingServerSlotIndex,
                    previousOpeningReceiverSlotIndex: rotation.openingReceiverSlotIndex
                ) : nil
            )
            next.confirmedOpeningOrder = rotation.confirmedOpeningOrder
            doubles.rotation = .pingPong(next)
        case .badminton(let rotation):
            let servingTeam0 = servingSide == .left
            let server = badmintonPlayerAtServiceCourt(
                team0: servingTeam0,
                rightCourt: true,
                team0CourtOrderSwapped: rotation.team0CourtOrderSwapped,
                team1CourtOrderSwapped: rotation.team1CourtOrderSwapped
            )
            let receiver = badmintonPlayerAtServiceCourt(
                team0: !servingTeam0,
                rightCourt: true,
                team0CourtOrderSwapped: rotation.team0CourtOrderSwapped,
                team1CourtOrderSwapped: rotation.team1CourtOrderSwapped
            )
            doubles.rotation = .badminton(.init(
                serverSlotIndex: server,
                receiverSlotIndex: receiver,
                team0CourtOrderSwapped: rotation.team0CourtOrderSwapped,
                team1CourtOrderSwapped: rotation.team1CourtOrderSwapped
            ))
        case .pickleball:
            var rotation = createPickleballDoublesRotation(servingTeam0: servingSide == .left)
            if useRallyScoring { rotation.serverNumber = 1 }
            doubles.rotation = .pickleball(rotation)
        case .foosball:
            break
        }
        return doubles
    }

    private func resetDoubles(
        _ doubles: RallyDoublesState?,
        openingServer: MatchSide
    ) -> RallyDoublesState? {
        guard let doubles else { return nil }
        switch doubles.rotation {
        case .pingPong:
            let server = openingServer == .left ? 0 : 1
            return .pingPong(
                playerNames: doubles.playerNames,
                openingServerSlotIndex: server,
                openingReceiverSlotIndex: server == 0 ? 1 : 0
            )
        case .badminton:
            return .badminton(playerNames: doubles.playerNames, servingTeam0: openingServer == .left)
        case .pickleball:
            return .pickleball(playerNames: doubles.playerNames, servingTeam0: openingServer == .left)
        case .foosball:
            return .foosball(playerNames: doubles.playerNames)
        }
    }

    private func adjustPoints(side: MatchSide, delta: Int, state: RallyMatchState) -> ReduceResult<RallyMatchState, RallyMatchEvent> {
        guard delta != 0 else { return .rejected(state: state, reason: "Zero delta") }
        guard !state.finished else { return .rejected(state: state, reason: "Match is already finished") }
        if delta > 0 {
            let current = side == .left ? state.leftPoints : state.rightPoints
            let opponent = side == .left ? state.rightPoints : state.leftPoints
            guard state.rules.allowsPointAdjustment(
                currentScore: current,
                opponentScore: opponent,
                setNumber: state.currentSet,
                delta: delta
            ) else {
                return .rejected(state: state, reason: "Point score overflow")
            }
            var next = state
            if side == .left { next.leftPoints += delta } else { next.rightPoints += delta }
            if var replay = next.currentSetReplay {
                replay.actions.append(contentsOf: Array(repeating: .pointWon(side), count: delta))
                // 编辑加分也要推进发球/双打轮转：从本局开局基线重放整局，与正常得分一致。
                // 仅当重放能还原预期比分时才采用；分数被直接改写（replay 与比分不同步）时退回仅更新分数。
                let corrected = replayCurrentSet(state: state, replay: replay)
                if corrected.accepted &&
                    corrected.state.leftPoints == next.leftPoints &&
                    corrected.state.rightPoints == next.rightPoints {
                    return .init(state: corrected.state, events: [.pointsAdjusted(
                        side: side,
                        delta: delta,
                        leftPoints: corrected.state.leftPoints,
                        rightPoints: corrected.state.rightPoints
                    )])
                }
                next.currentSetReplay = replay
            }
            if !delta.isMultiple(of: 2), case .pickleball(var rotation) = next.doubles?.rotation {
                togglePickleballPartnerSwap(&rotation, servingTeam0: side == .left)
                refreshPickleballDoublesSlots(&rotation, servingTeam0: next.servingSide == .left)
                next.doubles?.rotation = .pickleball(rotation)
            }
            return .init(state: next, events: [.pointsAdjusted(
                side: side,
                delta: delta,
                leftPoints: next.leftPoints,
                rightPoints: next.rightPoints
            )])
        }

        let steps = -delta
        let currentPoints = side == .left ? state.leftPoints : state.rightPoints
        guard steps > 0, currentPoints >= steps else {
            return .rejected(state: state, reason: "Rotation correction required")
        }
        let availableReplay = state.currentSetReplay ?? legacyPingPongReplay(from: state)
        guard var replay = availableReplay else {
            return .rejected(state: state, reason: "Rotation correction required")
        }
        let scoredCount = replay.actions.reduce(into: 0) { count, action in
            if case .pointWon(let scorer) = action, scorer == side { count += 1 }
        }
        guard scoredCount >= steps else {
            return .rejected(state: state, reason: "Rotation correction required")
        }
        for _ in 0..<steps {
            guard let removalIndex = replay.actions.lastIndex(where: {
                if case .pointWon(let scorer) = $0 { return scorer == side }
                return false
            }) else {
                return .rejected(state: state, reason: "Rotation correction required")
            }
            replay.actions.remove(at: removalIndex)
        }
        let corrected = replayCurrentSet(state: state, replay: replay)
        guard corrected.accepted else { return corrected }
        return .init(
            state: corrected.state,
            events: [.pointsAdjusted(
                side: side,
                delta: delta,
                leftPoints: corrected.state.leftPoints,
                rightPoints: corrected.state.rightPoints
            )]
        )
    }

    /// Old completed table-tennis snapshots did not persist rally history. Their serving and
    /// doubles receiving order depend on total points rather than who won each
    /// rally, so an aggregate-score replay is deterministic and safe.
    private func legacyPingPongReplay(from state: RallyMatchState) -> RallyCurrentSetReplay? {
        guard state.rules.servingModel == .pingPongTwoServes else { return nil }
        let baselineDoubles: RallyDoublesState?
        if let doubles = state.doubles, case .pingPong(let rotation) = doubles.rotation {
            var opening = createPingPongDoublesRotation(
                openingServerSlotIndex: rotation.openingServerSlotIndex,
                openingReceiverSlotIndex: rotation.openingReceiverSlotIndex
            )
            opening.confirmedOpeningOrder = rotation.confirmedOpeningOrder
            baselineDoubles = .init(playerNames: doubles.playerNames, rotation: .pingPong(opening))
        } else {
            baselineDoubles = state.doubles
        }
        var actions: [RallyCurrentSetReplayAction] = []
        let pairedPoints = min(state.leftPoints, state.rightPoints)
        for _ in 0..<pairedPoints {
            actions.append(.pointWon(.left))
            actions.append(.pointWon(.right))
        }
        if state.leftPoints > pairedPoints {
            actions.append(contentsOf: Array(
                repeating: .pointWon(.left),
                count: state.leftPoints - pairedPoints
            ))
        }
        if state.rightPoints > pairedPoints {
            actions.append(contentsOf: Array(
                repeating: .pointWon(.right),
                count: state.rightPoints - pairedPoints
            ))
        }
        return RallyCurrentSetReplay(
            baselineLeftPoints: 0,
            baselineRightPoints: 0,
            baselineServingSide: state.firstServerInSet,
            baselineFirstServerInSet: state.firstServerInSet,
            baselineSidesSwapped: state.sidesSwapped,
            baselineDoubles: baselineDoubles,
            actions: actions
        )
    }

    private func replayCurrentSet(
        state: RallyMatchState,
        replay: RallyCurrentSetReplay
    ) -> ReduceResult<RallyMatchState, RallyMatchEvent> {
        var next = state
        next.leftPoints = replay.baselineLeftPoints
        next.rightPoints = replay.baselineRightPoints
        next.servingSide = replay.baselineServingSide
        next.firstServerInSet = replay.baselineFirstServerInSet
        next.sidesSwapped = replay.baselineSidesSwapped
        next.doubles = replay.baselineDoubles
        next.currentSetReplay = RallyCurrentSetReplay(
            baselineLeftPoints: replay.baselineLeftPoints,
            baselineRightPoints: replay.baselineRightPoints,
            baselineServingSide: replay.baselineServingSide,
            baselineFirstServerInSet: replay.baselineFirstServerInSet,
            baselineSidesSwapped: replay.baselineSidesSwapped,
            baselineDoubles: replay.baselineDoubles
        )
        for action in replay.actions {
            switch action {
            case .pointWon(let scorer):
                let result = pointWon(scorer, state: next, recordsReplay: false)
                guard result.accepted else { return result }
                next = result.state
            case .exchangeSides:
                next = exchanged(next, recordsReplay: false)
            }
        }
        next.currentSetReplay = replay
        return .init(state: next)
    }

    private func makeCurrentSetReplayBaseline(from state: RallyMatchState) -> RallyCurrentSetReplay {
        RallyCurrentSetReplay(
            baselineLeftPoints: state.leftPoints,
            baselineRightPoints: state.rightPoints,
            baselineServingSide: state.servingSide,
            baselineFirstServerInSet: state.firstServerInSet,
            baselineSidesSwapped: state.sidesSwapped,
            baselineDoubles: state.doubles
        )
    }

    private func confirmPingPongDoublesOpening(
        serverSlot: Int,
        receiverSlot: Int?,
        state: RallyMatchState
    ) -> ReduceResult<RallyMatchState, RallyMatchEvent> {
        guard var doubles = state.doubles,
              case .pingPong(let rotation) = doubles.rotation,
              let pending = rotation.pendingGameOpening,
              (0..<4).contains(serverSlot),
              isTeam0DoublesSlot(serverSlot) == pending.servingTeam0 else {
            return .rejected(state: state, reason: "Invalid ping-pong doubles opening server")
        }

        let resolvedReceiver: Int?
        if pending.isFirstGame {
            resolvedReceiver = receiverSlot.flatMap { candidate in
                (0..<4).contains(candidate) && isTeam0DoublesSlot(candidate) != pending.servingTeam0
                    ? candidate
                    : nil
            }
        } else if let previousServer = pending.previousOpeningServerSlotIndex,
                  let previousReceiver = pending.previousOpeningReceiverSlotIndex {
            resolvedReceiver = pingPongDoublesReceiverForNextGame(
                chosenServerSlotIndex: serverSlot,
                previousOpeningServerSlotIndex: previousServer,
                previousOpeningReceiverSlotIndex: previousReceiver
            )
        } else {
            resolvedReceiver = nil
        }
        guard let resolvedReceiver else {
            return .rejected(state: state, reason: "Invalid ping-pong doubles opening receiver")
        }

        var confirmed = createPingPongDoublesRotation(
            openingServerSlotIndex: serverSlot,
            openingReceiverSlotIndex: resolvedReceiver
        )
        confirmed.confirmedOpeningOrder = rotation.confirmedOpeningOrder
        doubles.rotation = .pingPong(confirmed)
        var next = state
        next.doubles = doubles
        next.servingSide = pending.servingTeam0 ? .left : .right
        next.firstServerInSet = next.servingSide
        next.currentSetReplay = makeCurrentSetReplayBaseline(from: next)
        return .init(state: next)
    }

    private func adjustSets(side: MatchSide, delta: Int, state: RallyMatchState) -> ReduceResult<RallyMatchState, RallyMatchEvent> {
        guard delta != 0 else { return .rejected(state: state, reason: "Zero delta") }
        var nextLeft = state.leftSets
        var nextRight = state.rightSets
        if side == .left {
            nextLeft = max(0, nextLeft + delta)
        } else {
            nextRight = max(0, nextRight + delta)
        }
        guard state.rules.matchCompletionMode.allowsSetScore(
            maxSets: state.rules.maxSets,
            leftSets: nextLeft,
            rightSets: nextRight
        ) else {
            return .rejected(state: state, reason: "Set score overflow")
        }
        var next = state
        next.leftSets = nextLeft
        next.rightSets = nextRight
        next.finished = state.rules.isMatchFinished(leftSets: nextLeft, rightSets: nextRight)
        return .init(state: next)
    }

    private func setDoublesPlayerName(slot: Int, name: String, state: RallyMatchState) -> ReduceResult<RallyMatchState, RallyMatchEvent> {
        guard var doubles = state.doubles, (0..<4).contains(slot) else {
            return .rejected(state: state, reason: "Invalid doubles slot")
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .rejected(state: state, reason: "Empty name") }
        doubles.playerNames[slot] = trimmed
        var next = state
        next.doubles = doubles
        if case .foosball = doubles.rotation {
            next.leftName = [doubles.playerName(at: 0), doubles.playerName(at: 2)]
                .compactMap { $0 }
                .joined(separator: "/")
            next.rightName = [doubles.playerName(at: 1), doubles.playerName(at: 3)]
                .compactMap { $0 }
                .joined(separator: "/")
        }
        return .init(state: next)
    }

    private func withNames(left: String, right: String, state: RallyMatchState) -> RallyMatchState {
        var next = state
        next.leftName = left.trimmingCharacters(in: .whitespacesAndNewlines)
        next.rightName = right.trimmingCharacters(in: .whitespacesAndNewlines)
        return next
    }

    private func exchanged(_ state: RallyMatchState, recordsReplay: Bool) -> RallyMatchState {
        var next = state
        next.sidesSwapped.toggle()
        if recordsReplay {
            if next.currentSetReplay == nil {
                next.currentSetReplay = makeCurrentSetReplayBaseline(from: state)
            }
            next.currentSetReplay?.actions.append(.exchangeSides)
        }
        return next
    }

    private func finished(_ state: RallyMatchState) -> RallyMatchState {
        var next = state
        next.finished = true
        return next
    }

    private func winner(of state: RallyMatchState) -> MatchSide? {
        if let forfeitingSide = state.pingPongForfeitSide {
            return forfeitingSide.opposite
        }
        return state.leftSets == state.rightSets ? nil : (state.leftSets > state.rightSets ? .left : .right)
    }
}


/// Beach volleyball names use the same side labels as other rally sports on the wire.
public enum BeachVolleyballNames {
    public static func split(_ name: String, first: String? = nil, second: String? = nil) -> [String] {
        if first != nil || second != nil { return [first ?? "", second ?? ""] }
        let names = name.components(separatedBy: " / ")
        return names.count == 2 && names.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            ? names : [name, ""]
    }

    public static func join(_ first: String, _ second: String) -> String {
        [first, second].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " / ")
    }
}
