import Foundation

// Faithful Swift port of HarmonyOS `entry/src/main/ets/scoreboard/poolDoubles/PoolDoubles.ts`.
// Seats 0/1 are the red pair and 2/3 the blue pair. Display swaps never change seats.

/// Kind of single-visit rack clearance on a winning 8-ball shot.
public enum PairClearance: String, Codable, Equatable, Sendable {
    case breakRun
    case tableRun
}

/// Doubles (2v2) eight-ball rules stored on the match and decoded from old HarmonyOS records.
/// JSON keys match `PairRules` in PoolDoubles.ts; optional TS fields (`randomTeams`, `trackBalls`,
/// `callBlack`, `breakRunMultiplier`, `tableRunMultiplier`) decode safely when absent so
/// first-version archives stay readable.
public struct PairRules: Codable, Hashable, Sendable {
    public var names: [String]
    public var randomTeams: Bool
    public var trackBalls: Bool
    public var callBlack: Bool
    public var byVisit: Bool
    public var winnerBreak: Bool
    public var target: Int
    public var receiving: Int
    public var bonus: Int
    /// 单打逐杆模式（1v1 抢局）：仅使用 0 / 2 号位，复用逐杆记录引擎。
    public var singles: Bool
    /// 黑八双人抢局让球配置（仅单打逐杆使用）。
    public var ballHandicap: EightBallBallHandicap?
    // The previous two multiplier keys are retained for decoding saved setups and shot logs.
    public var breakRunMultiplier: Double?
    public var tableRunMultiplier: Double?
    public var normalWinPoints: Double?
    public var clearanceBonusEnabled: Bool?

    public init(
        names: [String] = ["", "", "", ""],
        randomTeams: Bool = false,
        trackBalls: Bool = false,
        callBlack: Bool = false,
        byVisit: Bool = false,
        winnerBreak: Bool = false,
        target: Int = 1,
        receiving: Int = -1,
        bonus: Int = 0,
        singles: Bool = false,
        ballHandicap: EightBallBallHandicap? = nil,
        breakRunMultiplier: Double? = nil,
        tableRunMultiplier: Double? = nil
    ) {
        self.names = names
        self.randomTeams = randomTeams
        self.trackBalls = trackBalls
        self.callBlack = callBlack
        self.byVisit = byVisit
        self.winnerBreak = winnerBreak
        self.target = target
        self.receiving = receiving
        self.bonus = bonus
        self.singles = singles
        self.ballHandicap = ballHandicap
        self.breakRunMultiplier = breakRunMultiplier
        self.tableRunMultiplier = tableRunMultiplier
    }

    private enum CodingKeys: String, CodingKey {
        case names, randomTeams, trackBalls, callBlack, byVisit, winnerBreak, target, receiving, bonus
        case singles, ballHandicap, breakRunMultiplier, tableRunMultiplier, normalWinPoints, clearanceBonusEnabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        names = try c.decodeIfPresent([String].self, forKey: .names) ?? ["", "", "", ""]
        randomTeams = try c.decodeIfPresent(Bool.self, forKey: .randomTeams) ?? false
        trackBalls = try c.decodeIfPresent(Bool.self, forKey: .trackBalls) ?? false
        callBlack = try c.decodeIfPresent(Bool.self, forKey: .callBlack) ?? false
        byVisit = try c.decodeIfPresent(Bool.self, forKey: .byVisit) ?? false
        winnerBreak = try c.decodeIfPresent(Bool.self, forKey: .winnerBreak) ?? false
        target = try c.decodeIfPresent(Int.self, forKey: .target) ?? 1
        receiving = try c.decodeIfPresent(Int.self, forKey: .receiving) ?? -1
        bonus = try c.decodeIfPresent(Int.self, forKey: .bonus) ?? 0
        singles = try c.decodeIfPresent(Bool.self, forKey: .singles) ?? false
        ballHandicap = try c.decodeIfPresent(EightBallBallHandicap.self, forKey: .ballHandicap)
        normalWinPoints = try c.decodeIfPresent(Double.self, forKey: .normalWinPoints)
        clearanceBonusEnabled = try c.decodeIfPresent(Bool.self, forKey: .clearanceBonusEnabled)
        let br = try c.decodeIfPresent(Double.self, forKey: .breakRunMultiplier)
        let tr = try c.decodeIfPresent(Double.self, forKey: .tableRunMultiplier)
        breakRunMultiplier = br
        tableRunMultiplier = tr
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(names, forKey: .names)
        try c.encode(randomTeams, forKey: .randomTeams)
        try c.encode(trackBalls, forKey: .trackBalls)
        try c.encode(callBlack, forKey: .callBlack)
        try c.encode(byVisit, forKey: .byVisit)
        try c.encode(winnerBreak, forKey: .winnerBreak)
        try c.encode(target, forKey: .target)
        try c.encode(receiving, forKey: .receiving)
        try c.encode(bonus, forKey: .bonus)
        if singles { try c.encode(true, forKey: .singles) }
        try c.encodeIfPresent(ballHandicap, forKey: .ballHandicap)
        try c.encodeIfPresent(normalWinPoints, forKey: .normalWinPoints)
        try c.encodeIfPresent(clearanceBonusEnabled, forKey: .clearanceBonusEnabled)
        try c.encodeIfPresent(breakRunMultiplier, forKey: .breakRunMultiplier)
        try c.encodeIfPresent(tableRunMultiplier, forKey: .tableRunMultiplier)
    }
}

/// Every scoring action a doubles stroke may commit. Raw values match the TS `PairKind` union.
public enum PairKind: String, Codable, Equatable, Sendable, CaseIterable {
    case pot, solid, stripe, miss, safe, foul, spot, stay
    case accept, rerack, win, loss, correct, blackMiss, handicap, remaining
}

/// State of white/black ball after a stroke: 0 on table, 1 pocketed, 2 off table.
public enum PairBallEvent: Int, Codable, Equatable, Sendable {
    case onTable = 0
    case pocketed = 1
    case offTable = 2
}

/// Opening-break resolution chosen by the scorer.
public enum PairBreakDecision: String, Codable, Equatable, Sendable, CaseIterable {
    case stay, accept, rerack, loss
}

/// Structured ball/foul detail of one stroke. JSON keys match TS `PairShotDetail`.
public struct PairShotDetail: Codable, Equatable, Sendable {
    public var white: PairBallEvent
    public var black: PairBallEvent
    public var off: [Int]
    public var foul: Bool
    public var reasons: [String]
    public var calledPocket: Bool?
    public var breakDecision: PairBreakDecision?

    public init(
        white: PairBallEvent = .onTable,
        black: PairBallEvent = .onTable,
        off: [Int] = [],
        foul: Bool = false,
        reasons: [String] = [],
        calledPocket: Bool? = nil,
        breakDecision: PairBreakDecision? = nil
    ) {
        self.white = white
        self.black = black
        self.off = off
        self.foul = foul
        self.reasons = reasons
        self.calledPocket = calledPocket
        self.breakDecision = breakDecision
    }

    private enum CodingKeys: String, CodingKey {
        case white, black, off, foul, reasons, calledPocket, breakDecision
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        white = try c.decodeIfPresent(PairBallEvent.self, forKey: .white) ?? .onTable
        black = try c.decodeIfPresent(PairBallEvent.self, forKey: .black) ?? .onTable
        off = try c.decodeIfPresent([Int].self, forKey: .off) ?? []
        foul = try c.decodeIfPresent(Bool.self, forKey: .foul) ?? false
        reasons = try c.decodeIfPresent([String].self, forKey: .reasons) ?? []
        calledPocket = try c.decodeIfPresent(Bool.self, forKey: .calledPocket)
        breakDecision = try c.decodeIfPresent(PairBreakDecision.self, forKey: .breakDecision)
    }
}

/// One recorded stroke. JSON keys match TS `PairShot` so old records replay unchanged.
public struct PairShot: Codable, Equatable, Sendable {
    public var kind: PairKind
    public var seat: Int
    public var rack: Int
    public var stroke: Int
    public var time: Int64
    public var choice: Int
    public var behind: Bool?
    public var balls: [Int]?
    public var opponentOnly: Bool?
    public var detail: PairShotDetail?
    public var clearance: PairClearance?
    public var points: Double?

    public init(
        kind: PairKind,
        seat: Int = 0,
        rack: Int = 1,
        stroke: Int = 0,
        time: Int64 = 0,
        choice: Int = -1,
        behind: Bool? = nil,
        balls: [Int]? = nil,
        opponentOnly: Bool? = nil,
        detail: PairShotDetail? = nil,
        clearance: PairClearance? = nil,
        points: Double? = nil
    ) {
        self.kind = kind
        self.seat = seat
        self.rack = rack
        self.stroke = stroke
        self.time = time
        self.choice = choice
        self.behind = behind
        self.balls = balls
        self.opponentOnly = opponentOnly
        self.detail = detail
        self.clearance = clearance
        self.points = points
    }

    private enum CodingKeys: String, CodingKey {
        case kind, seat, rack, stroke, time, choice, behind, balls, opponentOnly, detail
        case clearance, points
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(PairKind.self, forKey: .kind)
        seat = try c.decodeIfPresent(Int.self, forKey: .seat) ?? 0
        rack = try c.decodeIfPresent(Int.self, forKey: .rack) ?? 1
        stroke = try c.decodeIfPresent(Int.self, forKey: .stroke) ?? 0
        time = try c.decodeIfPresent(Int64.self, forKey: .time) ?? 0
        choice = try c.decodeIfPresent(Int.self, forKey: .choice) ?? -1
        behind = try c.decodeIfPresent(Bool.self, forKey: .behind)
        balls = try c.decodeIfPresent([Int].self, forKey: .balls)
        opponentOnly = try c.decodeIfPresent(Bool.self, forKey: .opponentOnly)
        detail = try c.decodeIfPresent(PairShotDetail.self, forKey: .detail)
        clearance = try c.decodeIfPresent(PairClearance.self, forKey: .clearance)
        points = try c.decodeIfPresent(Double.self, forKey: .points)
    }
}

/// Complete doubles match state. JSON keys match TS `PairMatch`.
public struct PairMatch: Codable, Equatable, Sendable {
    public var rules: PairRules
    public var first: Int
    public var breaker: Int
    public var side: Int
    public var next: [Int]
    public var score: [Int]
    public var rack: Int
    public var stroke: Int
    public var opening: Bool
    public var warned: Bool
    public var solid: Int
    public var free: Bool
    public var behind: Bool
    public var done: Bool
    /// 本局在两队之间交出球权的次数：0 = 炸清资格，1 = 接清资格，>=2 = 普通局
    public var sideChanges: Int
    /// 简易双打仅在分色后估算，不伪造球号。按红蓝队索引，与显示换边无关。
    public var remaining: [Int]?
    public var potted: [Int]
    public var handicapRemoved: [Int]
    public var frontHandicapDone: Bool
    public var backHandicapDone: Bool
    public var lastBackHandicapBalls: [Int]
    public var shots: [PairShot]

    public init(
        rules: PairRules = PairRules(),
        first: Int = 0,
        breaker: Int = 0,
        side: Int = 0,
        next: [Int] = [0, 2],
        score: [Int] = [0, 0],
        rack: Int = 1,
        stroke: Int = 0,
        opening: Bool = true,
        warned: Bool = false,
        solid: Int = -1,
        free: Bool = false,
        behind: Bool = false,
        done: Bool = false,
        sideChanges: Int = 0,
        remaining: [Int]? = nil,
        potted: [Int] = [],
        handicapRemoved: [Int] = [],
        frontHandicapDone: Bool = false,
        backHandicapDone: Bool = false,
        lastBackHandicapBalls: [Int] = [],
        shots: [PairShot] = []
    ) {
        self.rules = rules
        self.first = first
        self.breaker = breaker
        self.side = side
        self.next = next
        self.score = score
        self.rack = rack
        self.stroke = stroke
        self.opening = opening
        self.warned = warned
        self.solid = solid
        self.free = free
        self.behind = behind
        self.done = done
        self.sideChanges = sideChanges
        self.remaining = remaining
        self.potted = potted
        self.handicapRemoved = handicapRemoved
        self.frontHandicapDone = frontHandicapDone
        self.backHandicapDone = backHandicapDone
        self.lastBackHandicapBalls = lastBackHandicapBalls
        self.shots = shots
    }

    private enum CodingKeys: String, CodingKey {
        case rules, first, breaker, side, next, score, rack, stroke, opening, warned
        case solid, free, behind, done, sideChanges, remaining, potted
        case handicapRemoved, frontHandicapDone, backHandicapDone, lastBackHandicapBalls, shots
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rules = try c.decode(PairRules.self, forKey: .rules)
        first = try c.decodeIfPresent(Int.self, forKey: .first) ?? 0
        breaker = try c.decodeIfPresent(Int.self, forKey: .breaker) ?? first
        side = try c.decodeIfPresent(Int.self, forKey: .side) ?? (first >> 1)
        next = try c.decodeIfPresent([Int].self, forKey: .next) ?? [0, 2]
        score = try c.decodeIfPresent([Int].self, forKey: .score) ?? [0, 0]
        rack = try c.decodeIfPresent(Int.self, forKey: .rack) ?? 1
        stroke = try c.decodeIfPresent(Int.self, forKey: .stroke) ?? 0
        opening = try c.decodeIfPresent(Bool.self, forKey: .opening) ?? true
        warned = try c.decodeIfPresent(Bool.self, forKey: .warned) ?? false
        solid = try c.decodeIfPresent(Int.self, forKey: .solid) ?? -1
        free = try c.decodeIfPresent(Bool.self, forKey: .free) ?? false
        behind = try c.decodeIfPresent(Bool.self, forKey: .behind) ?? false
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
        sideChanges = try c.decodeIfPresent(Int.self, forKey: .sideChanges) ?? 0
        remaining = try c.decodeIfPresent([Int].self, forKey: .remaining)
        potted = try c.decodeIfPresent([Int].self, forKey: .potted) ?? []
        handicapRemoved = try c.decodeIfPresent([Int].self, forKey: .handicapRemoved) ?? []
        frontHandicapDone = try c.decodeIfPresent(Bool.self, forKey: .frontHandicapDone) ?? false
        backHandicapDone = try c.decodeIfPresent(Bool.self, forKey: .backHandicapDone) ?? false
        lastBackHandicapBalls = try c.decodeIfPresent([Int].self, forKey: .lastBackHandicapBalls) ?? []
        shots = try c.decodeIfPresent([PairShot].self, forKey: .shots) ?? []
    }
}

/// Result of `detailedKind`: a decided stroke kind, group assignment, a black-eight call prompt,
/// or nothing yet (pending).
public enum PairDetailedOutcome: Equatable, Sendable {
    case kind(PairKind)
    case assign
    case call
    case pending
}

/// Result of `ballKind`: a decided stroke kind or group assignment.
public enum PairBallOutcome: Equatable, Sendable {
    case kind(PairKind)
    case assign
}

/// Pure rule engine for 2v2 eight-ball doubles. Mirrors `PoolDoubles.ts` line by line.
public enum PoolDoubles {
    public static let foulResultReasons: [String] = ["noContact", "wrongFirst", "noRail"]
    public static let foulActionReasons: [String] = ["doubleHit", "push", "touch", "moving", "feet", "frozen", "jumpShot"]
    public static let foulMatchReasons: [String] = ["ballInHand", "turnOrder", "timeout", "other"]
    public static let foulReasons: [String] = foulResultReasons + foulActionReasons + foulMatchReasons

    /// Default stroke timestamp in milliseconds since epoch.
    public static func nowMilliseconds() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    /// Object-ball movement contradicts no contact; pocketed or off-table balls count as rail contacts.
    public static func foulReasonAvailable(id: String, hasObjectEvent: Bool, hasBallEvent: Bool) -> Bool {
        if id == "noContact" { return !hasObjectEvent }
        if id == "noRail" { return !hasBallEvent }
        return foulReasons.contains(id)
    }

    /// Toggles a foul reason, keeping `noContact` and `wrongFirst` mutually exclusive.
    public static func toggleFoulReason(_ selected: [String], id: String) -> [String] {
        guard foulReasons.contains(id) else { return selected }
        if selected.contains(id) { return selected.filter { $0 != id } }
        let withoutConflict = (id == "noContact" || id == "wrongFirst")
            ? selected.filter { $0 != "noContact" && $0 != "wrongFirst" }
            : selected
        return withoutConflict + [id]
    }

    public static func rewardValue(_ raw: Double?) -> Double {
        guard let raw, raw.isFinite, raw >= 0, raw < 1_000_000_000, (raw * 10).rounded() == raw * 10 else { return 1 }
        return raw
    }

    public static func pointInput(_ input: String) -> String? {
        var value = ""
        for ch in input {
            if ".,٫，。".contains(ch) {
                guard !value.contains(".") else { return nil }
                if value.isEmpty { value = "0" }
                value.append(".")
            } else if ch.isNumber, let digit = ch.wholeNumberValue, (0...9).contains(digit) {
                if value.contains(".") ? !value.hasSuffix(".") : value.count >= 9 { return nil }
                value.append(String(digit))
            } else { return nil }
        }
        return value
    }

    public static func pointText(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).grouping(.never))
    }

    public static func clearancePoints(_ rules: PairRules, clearance: PairClearance?) -> Double {
        guard rules.clearanceBonusEnabled != false else { return 1 }
        switch clearance {
        case .breakRun: return rewardValue(rules.breakRunMultiplier)
        case .tableRun: return rewardValue(rules.tableRunMultiplier)
        case nil: return rewardValue(rules.normalWinPoints)
        }
    }

    public static func hasClearanceBonus(_ rules: PairRules) -> Bool {
        rules.clearanceBonusEnabled ?? (rules.normalWinPoints != nil || rewardValue(rules.breakRunMultiplier) != 1
            || rewardValue(rules.tableRunMultiplier) != 1)
    }

    // Visibility depends on the configured awards, even before either side earns points.
    public static func showsRewardPoints(_ rules: PairRules) -> Bool {
        hasClearanceBonus(rules) && (clearancePoints(rules, clearance: nil) > 0
            || clearancePoints(rules, clearance: .breakRun) > 0
            || clearancePoints(rules, clearance: .tableRun) > 0)
    }

    public struct Settlement: Equatable, Sendable {
        public private(set) var tenths = [0, 0]
        public private(set) var breakRuns = [0, 0]
        public private(set) var tableRuns = [0, 0]
        public var points: [Double] { tenths.map { Double($0) / 10 } }

        public init(rules: PairRules, shots: [PairShot]) {
            for shot in shots where (shot.kind == .win || shot.kind == .loss) && (0...3).contains(shot.seat) {
                let winner = shot.kind == .win ? shot.seat / 2 : 1 - shot.seat / 2
                let clearance = shot.kind == .win ? shot.clearance : nil
                if clearance == .breakRun { breakRuns[winner] += 1 }
                if clearance == .tableRun { tableRuns[winner] += 1 }
                tenths[winner] += Int((PoolDoubles.clearancePoints(rules, clearance: clearance) * 10).rounded())
            }
        }
    }

    public static func winClearance(_ m: PairMatch) -> PairClearance? {
        if m.done || m.opening || m.solid < 0 { return nil }
        let breakerSide = m.breaker >> 1
        if m.sideChanges == 0 && m.side == breakerSide { return .breakRun }
        if m.sideChanges == 1 && m.side != breakerSide { return .tableRun }
        return nil
    }

    /// 单打只使用 0、2 号位，沿用原逐杆引擎的四席快照，不改变旧记录及回放的座位编号。
    public static func raceShotSeat(side: Int) -> Int {
        side == 0 ? 0 : 2
    }

    public static func raceShotNames(_ rules: PairRules) -> [String] {
        let s0 = raceShotSeat(side: 0)
        let s1 = raceShotSeat(side: 1)
        return [
            rules.names.indices.contains(s0) ? rules.names[s0] : "",
            rules.names.indices.contains(s1) ? rules.names[s1] : ""
        ]
    }

    public static func raceShotRules(
        red: String,
        blue: String,
        target: Int,
        callBlack: Bool = false,
        bonus: Int = 0,
        beneficiary: String? = nil,
        ballHandicap: EightBallBallHandicap? = nil,
        breakRunMultiplier: Double? = nil,
        tableRunMultiplier: Double? = nil
    ) -> PairRules {
        let receiving = beneficiary == "team1" ? 0 : (beneficiary == "team2" ? 1 : -1)
        return PairRules(
            names: [red, red, blue, blue],
            randomTeams: false,
            trackBalls: true,
            callBlack: callBlack,
            byVisit: false,
            winnerBreak: false,
            target: target,
            receiving: receiving,
            bonus: bonus,
            singles: true,
            ballHandicap: ballHandicap,
            breakRunMultiplier: breakRunMultiplier,
            tableRunMultiplier: tableRunMultiplier
        )
    }

    public static func start(rules: PairRules, first: Int) -> PairMatch {
        var score = [0, 0]
        if rules.receiving == 0 || rules.receiving == 1 {
            score[rules.receiving] = min(max(0, rules.bonus), rules.target - 1)
        }
        let normalizedFirst = rules.singles ? ((first >> 1) * 2) : first
        var next = [0, 2]
        let side = normalizedFirst >> 1
        if (0..<2).contains(side) { next[side] = normalizedFirst }
        return PairMatch(
            rules: rules, first: normalizedFirst, breaker: normalizedFirst, side: side, next: next, score: score,
            rack: 1, stroke: 0, opening: true, warned: false, solid: -1, free: false,
            behind: false, done: false, sideChanges: 0, remaining: nil, potted: [],
            handicapRemoved: [], frontHandicapDone: false, backHandicapDone: false,
            lastBackHandicapBalls: [], shots: []
        )
    }

    /// Value-type copy kept for API parity with TS `copyPair`.
    public static func copy(_ m: PairMatch) -> PairMatch { m }

    public static func foul(kind: PairKind) -> Bool {
        switch kind {
        case .foul, .stay, .accept, .rerack, .loss: return true
        default: return false
        }
    }

    public static func nextBreakSide(_ m: PairMatch, won: Int) -> Int {
        m.rules.winnerBreak ? won : 1 - (m.breaker >> 1)
    }

    private static func resetTable(_ m: inout PairMatch, seat: Int) {
        m.breaker = seat
        m.side = seat >> 1
        m.next = [0, 2]
        if (0..<2).contains(m.side) { m.next[m.side] = seat }
        m.remaining = nil
        m.potted = []
        m.handicapRemoved = []
        m.frontHandicapDone = false
        m.backHandicapDone = false
        m.lastBackHandicapBalls = []
        m.opening = true
        m.solid = -1
        m.warned = false
        m.free = false
        m.behind = false
        m.sideChanges = 0
    }

    /// Pocketed balls stay down. A foul is an independent decision by the scorer.
    public static func ballKind(_ m: PairMatch, balls: [Int], foul: Bool) -> PairBallOutcome {
        if foul { return .kind(.foul) }
        if m.opening { return .kind(.pot) }
        let solid = balls.contains { $0 < 8 }
        let stripe = balls.contains { $0 > 8 }
        if m.solid < 0 {
            if solid && stripe { return .assign }
            return .kind(solid ? .solid : .stripe)
        }
        let own = m.solid == m.side
        return (own ? solid : stripe) ? .kind(.pot) : .kind(.miss)
    }

    public static func ballRemoved(_ m: PairMatch, _ n: Int) -> Bool {
        m.potted.contains(n) || m.handicapRemoved.contains(n)
    }

    public static func beneficiarySide(_ rules: PairRules) -> Int {
        guard let cfg = rules.ballHandicap else { return -1 }
        return cfg.beneficiary == .team1 ? 0 : 1
    }

    public static func tableBalls(_ m: PairMatch, side: Int) -> [Int] {
        guard m.solid >= 0, side == 0 || side == 1 else { return [] }
        let start = m.solid == side ? 1 : 9
        return (start..<(start + 7)).filter { !ballRemoved(m, $0) }
    }

    public static func frontHandicapPending(_ m: PairMatch) -> Int {
        guard m.solid >= 0, !m.frontHandicapDone, !m.done, let cfg = m.rules.ballHandicap else { return 0 }
        let need: Int
        switch cfg.method {
        case .front: need = cfg.count
        case .frontBack: need = 1
        case .back: need = 0
        }
        guard need > 0 else { return 0 }
        let beneficiary = beneficiarySide(m.rules)
        guard beneficiary >= 0 else { return 0 }
        return min(need, tableBalls(m, side: beneficiary).count)
    }

    public static func backHandicapThreshold(_ rules: PairRules) -> Int {
        guard let cfg = rules.ballHandicap else { return 0 }
        switch cfg.method {
        case .back: return cfg.count
        case .frontBack: return 1
        case .front: return 0
        }
    }

    private static func applyAutoBackHandicap(_ m: inout PairMatch) {
        guard m.solid >= 0, !m.backHandicapDone, !m.done else { return }
        guard frontHandicapPending(m) == 0 else { return }
        let threshold = backHandicapThreshold(m.rules)
        guard threshold > 0 else { return }
        let beneficiary = beneficiarySide(m.rules)
        guard beneficiary >= 0 else { return }
        let rem = tableBalls(m, side: beneficiary)
        if rem.isEmpty {
            m.backHandicapDone = true
            return
        }
        if rem.count <= threshold {
            m.handicapRemoved += rem
            m.backHandicapDone = true
            m.lastBackHandicapBalls = rem
        }
    }

    public static func groupCleared(_ m: PairMatch, side: Int? = nil) -> Bool {
        let targetSide = side ?? m.side
        if m.solid < 0 { return false }
        if !m.rules.trackBalls {
            guard let remaining = m.remaining, remaining.indices.contains(targetSide) else { return false }
            return remaining[targetSide] == 0
        }
        let start = m.solid == targetSide ? 1 : 9
        for n in start..<(start + 7) where !ballRemoved(m, n) { return false }
        return true
    }

    /// One stroke can pocket or remove several balls and still be a foul.
    public static func detailedKind(_ m: PairMatch, balls: [Int], detail: PairShotDetail) -> PairDetailedOutcome {
        let foul = detail.foul || detail.white != .onTable || detail.black == .offTable
            || !detail.off.isEmpty || !detail.reasons.isEmpty
        if m.opening {
            if let decision = detail.breakDecision, decision == .accept || decision == .rerack || decision == .loss {
                if !balls.isEmpty || detail.white != .onTable || detail.black != .onTable || !detail.off.isEmpty {
                    return .pending
                }
                if m.warned { return decision == .loss ? .kind(.loss) : .pending }
                if decision == .loss { return .pending }
                return .kind(decision == .accept ? .accept : .rerack)
            }
            if detail.black == .pocketed && foul && detail.breakDecision == .stay && detail.white == .onTable {
                return .kind(.stay)
            }
            if foul { return .kind(.foul) }
            if detail.black == .pocketed { return .kind(.spot) }
            return balls.isEmpty ? .pending : .kind(.pot)
        }
        if detail.black != .onTable {
            if foul || (m.rules.trackBalls && !groupCleared(m)) { return .kind(.loss) }
            if m.rules.callBlack {
                guard let called = detail.calledPocket else { return .call }
                if !called { return .kind(.loss) }
            }
            return .kind(.win)
        }
        if balls.isEmpty && !foul { return .pending }
        switch ballKind(m, balls: balls, foul: foul) {
        case .kind(let k): return .kind(k)
        case .assign: return .assign
        }
    }

    private static func validBalls(_ m: PairMatch, _ balls: [Int]) -> Bool {
        if balls.isEmpty { return true }
        guard m.rules.trackBalls else { return false }
        for (i, n) in balls.enumerated() {
            guard n >= 1 && n <= 15 && n != 8 else { return false }
            guard balls.firstIndex(of: n) == i else { return false }
            guard !ballRemoved(m, n) else { return false }
        }
        return true
    }

    /// Every action passes through here, including replay after undo and restoring a draft.
    /// Invalid input is rejected silently without mutating `m`.
    public static func play(
        _ m: inout PairMatch,
        kind: PairKind,
        choice: Int = -1,
        time: Int64 = PoolDoubles.nowMilliseconds(),
        balls: [Int] = [],
        detail: PairShotDetail? = nil
    ) {
        if m.done || kind == .remaining || !validBalls(m, balls) { return }
        m.lastBackHandicapBalls = []
        if kind == .handicap {
            let need = frontHandicapPending(m)
            let beneficiary = beneficiarySide(m.rules)
            guard need > 0, beneficiary >= 0, balls.count == need else { return }
            let allowed = tableBalls(m, side: beneficiary)
            guard balls.allSatisfy({ allowed.contains($0) }) else { return }
            m.handicapRemoved += balls
            m.frontHandicapDone = true
            m.shots.append(PairShot(
                kind: .handicap, seat: beneficiary * 2, rack: m.rack,
                stroke: m.stroke, time: time, choice: -1, balls: balls
            ))
            applyAutoBackHandicap(&m)
            return
        }
        if let detail {
            guard validBalls(m, balls + detail.off) else { return }
            guard detail.reasons.allSatisfy({ foulReasons.contains($0) }) else { return }
            switch detailedKind(m, balls: balls, detail: detail) {
            case .assign:
                if kind != .solid && kind != .stripe { return }
            case .kind(let expected):
                if kind != expected { return }
            case .call, .pending:
                return
            }
        } else if !balls.isEmpty {
            switch ballKind(m, balls: balls, foul: kind == .foul) {
            case .assign:
                if kind != .solid && kind != .stripe { return }
            case .kind(let expected):
                if kind != expected { return }
            }
        }
        let side = m.side
        guard (0..<2).contains(side), m.next.indices.contains(side) else { return }
        let who = m.next[side]
        let validSeat = choice >= 0 && choice < 4
        if kind == .correct && (!validSeat || choice == who) { return }
        if kind == .rerack && (!m.opening || !validSeat) { return }
        if m.opening && (kind == .solid || kind == .stripe || kind == .win) { return }
        if !m.opening && (kind == .spot || kind == .accept || kind == .stay) { return }
        if m.solid >= 0 && (kind == .solid || kind == .stripe) { return }
        if kind != .correct { m.stroke += 1 }
        let offBalls = detail?.off ?? []
        if !balls.isEmpty || !offBalls.isEmpty {
            m.potted += balls
            m.potted += offBalls
        }
        let recordedDetail = detail.map {
            PairShotDetail(
                white: $0.white, black: $0.black, off: $0.off, foul: $0.foul,
                reasons: $0.reasons, calledPocket: $0.calledPocket, breakDecision: $0.breakDecision
            )
        }
        let clearance = kind == .win ? winClearance(m) : nil
        let winPoints = clearancePoints(m.rules, clearance: clearance)
        let shot = PairShot(
            kind: kind, seat: who, rack: m.rack, stroke: m.stroke, time: time, choice: choice,
            behind: (m.opening && kind == .foul) ? true : nil,
            balls: balls.isEmpty ? nil : balls,
            opponentOnly: (!balls.isEmpty && kind == .miss) ? true : nil,
            detail: recordedDetail,
            clearance: clearance,
            points: ((kind == .win || kind == .loss) && winPoints != 1) ? winPoints : nil
        )
        m.shots.append(shot)
        if kind == .correct {
            if !m.opening && (choice >> 1) != side { m.sideChanges += 1 }
            m.side = choice >> 1
            m.next[m.side] = choice
            if m.opening {
                m.breaker = choice
                m.warned = false
            }
            return
        }
        if kind == .rerack {
            let warn = choice == m.breaker
            resetTable(&m, seat: choice)
            m.warned = warn
            return
        }
        if kind == .win || kind == .loss {
            let won = kind == .win ? side : 1 - side
            m.score[won] += 1
            if m.score[won] >= m.rules.target {
                m.done = true
                return
            }
            let nextSide = nextBreakSide(m, won: won)
            resetTable(&m, seat: validSeat && (choice >> 1) == nextSide ? choice : nextSide * 2)
            m.rack += 1
            m.stroke = 0
            return
        }
        if kind == .solid || kind == .stripe {
            m.solid = kind == .solid ? side : 1 - side
            if !m.rules.trackBalls && !m.rules.singles { m.remaining = [7, 7] }
        }
        // 保留旧记录中超过七次的进球及轮次，只有显示的余球数在零处封底。
        if var remaining = m.remaining, remaining.indices.contains(side),
           kind == .solid || kind == .stripe || kind == .pot {
            remaining[side] = max(0, remaining[side] - 1)
            m.remaining = remaining
        }
        let keep = kind == .pot || kind == .solid || kind == .stripe || kind == .spot
        if m.rules.singles {
            m.next = [0, 2]
        } else if !m.rules.byVisit || !keep {
            m.next[side] = who ^ 1
        }
        if !keep {
            m.side = 1 - side
            m.sideChanges += 1
        }
        m.free = kind == .foul || kind == .accept
        m.behind = m.opening && kind == .foul
        m.opening = false
        applyAutoBackHandicap(&m)
    }

    /// 余球修正是一条可撤销的队伍记录，不算击球，也不改变球权或清台资格。
    public static func setRemaining(
        _ m: inout PairMatch,
        side: Int,
        count: Int,
        time: Int64 = PoolDoubles.nowMilliseconds()
    ) {
        guard !m.done,
              var remaining = m.remaining,
              (0..<2).contains(side),
              remaining.indices.contains(side),
              (0...7).contains(count),
              remaining[side] != count else { return }
        remaining[side] = count
        m.remaining = remaining
        m.shots.append(PairShot(kind: .remaining, seat: side * 2, rack: m.rack, stroke: m.stroke, time: time, choice: count))
    }

    public static func replay(rules: PairRules, first: Int, shots: [PairShot]) -> PairMatch {
        var m = start(rules: rules, first: first)
        for shot in shots {
            if shot.kind == .remaining {
                setRemaining(&m, side: shot.seat / 2, count: shot.choice, time: shot.time)
            } else {
                play(&m, kind: shot.kind, choice: shot.choice, time: shot.time, balls: shot.balls ?? [], detail: shot.detail)
            }
        }
        return m
    }
}