import Foundation

// Faithful Swift port of HarmonyOS `entry/src/main/ets/scoreboard/poolRabbit/PoolRabbitRules.ts`.
// Pure rules engine for 3–5 player Eight-Ball Rabbit ("抓兔子") local play.

public enum RabbitViewMode: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case dark
    case open
}

public enum RabbitMatchLength: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case single
    case oneRound = "one_round"
    case twoRounds = "two_rounds"
}

public enum RabbitWinMode: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case own
    case chase
}

public enum RabbitOwnRule: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case any
    case `self`
}

public enum RabbitFoulPenalty: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case ball
    case skip
    case card
    case none
}

public enum RabbitWrongRule: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case foul
    case pay
    case none
}

public enum RabbitFoulReason: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case none = ""
    case scratch
    case noHit = "no_hit"
    case offTable = "off_table"
    case touch
}

public enum RabbitPreset: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case simple
    case chase
    case lj
}

public enum RabbitRackEndReason: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case none
    case cleared
    case ownCleared = "own_cleared"
    case sweep
    case missSettle = "miss_settle"
    case early
}

public enum RabbitEventKind: String, Codable, Equatable, Hashable, Sendable {
    case pot
    case miss
    case foul
}

public struct RabbitConfig: Codable, Equatable, Hashable, Sendable {
    public var playerCount: Int
    public var matchLength: RabbitMatchLength
    public var viewMode: RabbitViewMode
    public var winMode: RabbitWinMode
    public var ownRule: RabbitOwnRule
    public var foulPenalty: RabbitFoulPenalty
    public var wrongRule: RabbitWrongRule
    public var netZero: Bool

    public init(
        playerCount: Int = 3,
        matchLength: RabbitMatchLength = .oneRound,
        viewMode: RabbitViewMode = .dark,
        winMode: RabbitWinMode = .own,
        ownRule: RabbitOwnRule = .any,
        foulPenalty: RabbitFoulPenalty = .ball,
        wrongRule: RabbitWrongRule = .foul,
        netZero: Bool = false
    ) {
        self.playerCount = PoolRabbit.normalizePlayerCount(playerCount)
        self.matchLength = matchLength
        self.viewMode = viewMode
        self.winMode = winMode
        self.ownRule = ownRule
        self.foulPenalty = foulPenalty
        self.wrongRule = wrongRule
        self.netZero = netZero
    }

    private enum CodingKeys: String, CodingKey {
        case playerCount, matchLength, viewMode, winMode, ownRule, foulPenalty, wrongRule, netZero, missRule
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawCount = try c.decodeIfPresent(Int.self, forKey: .playerCount) ?? 3
        playerCount = PoolRabbit.normalizePlayerCount(rawCount)
        matchLength = (try? c.decodeIfPresent(RabbitMatchLength.self, forKey: .matchLength)) ?? .oneRound
        viewMode = (try? c.decodeIfPresent(RabbitViewMode.self, forKey: .viewMode)) ?? .dark
        netZero = (try? c.decodeIfPresent(Bool.self, forKey: .netZero)) ?? false

        let decodedWin = try? c.decodeIfPresent(RabbitWinMode.self, forKey: .winMode)
        let decodedOwn = try? c.decodeIfPresent(RabbitOwnRule.self, forKey: .ownRule)
        let decodedFoul = try? c.decodeIfPresent(RabbitFoulPenalty.self, forKey: .foulPenalty)
        let decodedWrong = try? c.decodeIfPresent(RabbitWrongRule.self, forKey: .wrongRule)
        let legacyMiss = try? c.decodeIfPresent(String.self, forKey: .missRule)

        let hasNew = decodedWin != nil || decodedOwn != nil || decodedFoul != nil || decodedWrong != nil
        if !hasNew && legacyMiss != nil {
            winMode = .chase
            ownRule = .any
            foulPenalty = .none
            wrongRule = .none
        } else {
            winMode = decodedWin ?? .own
            ownRule = decodedOwn ?? .any
            foulPenalty = decodedFoul ?? .ball
            wrongRule = decodedWrong ?? .foul
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(playerCount, forKey: .playerCount)
        try c.encode(matchLength, forKey: .matchLength)
        try c.encode(viewMode, forKey: .viewMode)
        try c.encode(winMode, forKey: .winMode)
        try c.encode(ownRule, forKey: .ownRule)
        try c.encode(foulPenalty, forKey: .foulPenalty)
        try c.encode(wrongRule, forKey: .wrongRule)
        try c.encode(netZero, forKey: .netZero)
    }
}

public struct RabbitFlip: Codable, Equatable, Hashable, Sendable {
    public var seat: Int
    public var balls: [Int]

    public init(seat: Int, balls: [Int]) {
        self.seat = seat
        self.balls = balls
    }
}

public struct RabbitCapture: Codable, Equatable, Hashable, Sendable {
    public var seat: Int
    public var ball: Int
    public var value: Int

    public init(seat: Int, ball: Int, value: Int) {
        self.seat = seat
        self.ball = ball
        self.value = value
    }
}

public struct RabbitEvent: Codable, Equatable, Hashable, Sendable {
    public var seq: Int
    public var at: Int64
    public var kind: RabbitEventKind
    public var shooter: Int
    public var balls: [Int]
    public var ownBefore: Int
    public var ownBalls: [Int]
    public var flips: [RabbitFlip]
    public var captures: [RabbitCapture]
    public var clearedOwn: Bool
    public var scored: Int
    public var deducted: [Int]
    public var turnBefore: Int
    public var turnAfter: Int
    public var scoresAfter: [Int]
    public var gotAfter: [Int]
    public var lostAfter: [Int]
    public var finished: Bool
    public var endReason: RabbitRackEndReason
    public var penalty: String
    public var wrong: Bool
    public var spotBack: [Int]
    public var skipped: [Int]
    public var freeBallSeat: Int
    public var penaltyCard: Int
    public var penaltyPoints: Int
    public var winner: Int
    public var foulReason: RabbitFoulReason

    public init(
        seq: Int,
        at: Int64,
        kind: RabbitEventKind,
        shooter: Int,
        balls: [Int] = [],
        ownBefore: Int = 0,
        ownBalls: [Int] = [],
        flips: [RabbitFlip] = [],
        captures: [RabbitCapture] = [],
        clearedOwn: Bool = false,
        scored: Int = 0,
        deducted: [Int] = [],
        turnBefore: Int = 0,
        turnAfter: Int = 0,
        scoresAfter: [Int] = [],
        gotAfter: [Int] = [],
        lostAfter: [Int] = [],
        finished: Bool = false,
        endReason: RabbitRackEndReason = .none,
        penalty: String = "",
        wrong: Bool = false,
        spotBack: [Int] = [],
        skipped: [Int] = [],
        freeBallSeat: Int = -1,
        penaltyCard: Int = 0,
        penaltyPoints: Int = 0,
        winner: Int = -1,
        foulReason: RabbitFoulReason = .none
    ) {
        self.seq = seq
        self.at = at
        self.kind = kind
        self.shooter = shooter
        self.balls = balls
        self.ownBefore = ownBefore
        self.ownBalls = ownBalls
        self.flips = flips
        self.captures = captures
        self.clearedOwn = clearedOwn
        self.scored = scored
        self.deducted = deducted
        self.turnBefore = turnBefore
        self.turnAfter = turnAfter
        self.scoresAfter = scoresAfter
        self.gotAfter = gotAfter
        self.lostAfter = lostAfter
        self.finished = finished
        self.endReason = endReason
        self.penalty = penalty
        self.wrong = wrong
        self.spotBack = spotBack
        self.skipped = skipped
        self.freeBallSeat = freeBallSeat
        self.penaltyCard = penaltyCard
        self.penaltyPoints = penaltyPoints
        self.winner = winner
        self.foulReason = foulReason
    }

    private enum CodingKeys: String, CodingKey {
        case seq, at, kind, shooter, balls, ownBefore, ownBalls, flips, captures, clearedOwn
        case scored, deducted, turnBefore, turnAfter, scoresAfter, gotAfter, lostAfter
        case finished, endReason, penalty, wrong, spotBack, skipped, freeBallSeat
        case penaltyCard, penaltyPoints, winner, foulReason
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seq = try c.decodeIfPresent(Int.self, forKey: .seq) ?? 1
        at = try c.decodeIfPresent(Int64.self, forKey: .at) ?? 0
        kind = (try? c.decodeIfPresent(RabbitEventKind.self, forKey: .kind)) ?? .pot
        shooter = try c.decodeIfPresent(Int.self, forKey: .shooter) ?? 0
        balls = try c.decodeIfPresent([Int].self, forKey: .balls) ?? []
        ownBefore = try c.decodeIfPresent(Int.self, forKey: .ownBefore) ?? 0
        ownBalls = try c.decodeIfPresent([Int].self, forKey: .ownBalls) ?? []
        flips = try c.decodeIfPresent([RabbitFlip].self, forKey: .flips) ?? []
        captures = try c.decodeIfPresent([RabbitCapture].self, forKey: .captures) ?? []
        clearedOwn = try c.decodeIfPresent(Bool.self, forKey: .clearedOwn) ?? false
        scored = try c.decodeIfPresent(Int.self, forKey: .scored) ?? 0
        deducted = try c.decodeIfPresent([Int].self, forKey: .deducted) ?? []
        turnBefore = try c.decodeIfPresent(Int.self, forKey: .turnBefore) ?? 0
        turnAfter = try c.decodeIfPresent(Int.self, forKey: .turnAfter) ?? 0
        scoresAfter = try c.decodeIfPresent([Int].self, forKey: .scoresAfter) ?? []
        gotAfter = try c.decodeIfPresent([Int].self, forKey: .gotAfter) ?? []
        lostAfter = try c.decodeIfPresent([Int].self, forKey: .lostAfter) ?? []
        finished = try c.decodeIfPresent(Bool.self, forKey: .finished) ?? false
        endReason = (try? c.decodeIfPresent(RabbitRackEndReason.self, forKey: .endReason)) ?? .none
        penalty = try c.decodeIfPresent(String.self, forKey: .penalty) ?? ""
        wrong = try c.decodeIfPresent(Bool.self, forKey: .wrong) ?? false
        spotBack = try c.decodeIfPresent([Int].self, forKey: .spotBack) ?? []
        skipped = try c.decodeIfPresent([Int].self, forKey: .skipped) ?? []
        freeBallSeat = try c.decodeIfPresent(Int.self, forKey: .freeBallSeat) ?? -1
        penaltyCard = try c.decodeIfPresent(Int.self, forKey: .penaltyCard) ?? 0
        penaltyPoints = try c.decodeIfPresent(Int.self, forKey: .penaltyPoints) ?? 0
        winner = try c.decodeIfPresent(Int.self, forKey: .winner) ?? -1
        foulReason = (try? c.decodeIfPresent(RabbitFoulReason.self, forKey: .foulReason)) ?? .none
    }
}

public struct RabbitFoulPreview: Equatable, Sendable {
    public var shooter: Int
    public var penalty: RabbitFoulPenalty
    public var nextSeat: Int
    public var skipped: [Int]
    public var freeBallSeat: Int
    public var penaltyPoints: Int
}

public struct RabbitRackArchive: Codable, Equatable, Hashable, Sendable {
    public var rack: Int
    public var opener: Int
    public var scores: [Int]
    public var got: [Int]
    public var lost: [Int]
    public var endReason: RabbitRackEndReason
    public var events: [RabbitEvent]

    public init(
        rack: Int,
        opener: Int,
        scores: [Int],
        got: [Int],
        lost: [Int],
        endReason: RabbitRackEndReason,
        events: [RabbitEvent]
    ) {
        self.rack = rack
        self.opener = opener
        self.scores = scores
        self.got = got
        self.lost = lost
        self.endReason = endReason
        self.events = events
    }
}

public struct RabbitRackSnapshot: Codable, Equatable, Hashable, Sendable {
    public var turn: Int
    public var left: [[Int]]
    public var pts: [Int]
    public var got: [Int]
    public var lost: [Int]
    public var events: [RabbitEvent]
    public var finished: Bool
    public var endReason: RabbitRackEndReason
    public var skipNext: [Int]
    public var foulCards: [Int]
    public var freeBall: [Bool]
    public var winner: Int

    public init(
        turn: Int,
        left: [[Int]],
        pts: [Int],
        got: [Int],
        lost: [Int],
        events: [RabbitEvent],
        finished: Bool,
        endReason: RabbitRackEndReason,
        skipNext: [Int],
        foulCards: [Int],
        freeBall: [Bool],
        winner: Int
    ) {
        self.turn = turn
        self.left = left
        self.pts = pts
        self.got = got
        self.lost = lost
        self.events = events
        self.finished = finished
        self.endReason = endReason
        self.skipNext = skipNext
        self.foulCards = foulCards
        self.freeBall = freeBall
        self.winner = winner
    }
}

public struct RabbitState: Equatable, Sendable {
    public var version: Int
    public var id: String
    public var config: RabbitConfig
    public var names: [String]
    public var rack: Int
    public var totalRacks: Int
    public var opener: Int
    public var totals: [Int]
    public var hands: [[Int]]
    public var left: [[Int]]
    public var neutral: [Int]
    public var turn: Int
    public var pts: [Int]
    public var got: [Int]
    public var lost: [Int]
    public var events: [RabbitEvent]
    public var finished: Bool
    public var endReason: RabbitRackEndReason
    public var skipNext: [Int]
    public var foulCards: [Int]
    public var freeBall: [Bool]
    public var winner: Int
    public var racks: [RabbitRackArchive]
    public var activeMs: Int64
    public var startedAt: Int64
    public var endedAt: Int64
    public var lastActionAt: Int64
    public var undo: [RabbitRackSnapshot]
    /// 运行期暗号（3 个升序球号以 `-` 连接）；序列化时显式剔除。
    public var keys: [String]
    /// 运行期不可逆摘要；序列化时显式剔除。
    public var keySeals: [String]
    public var claimed: [Bool]
}

public struct RabbitRankEntry: Equatable, Identifiable, Sendable {
    public var id: Int { seat }
    public var seat: Int
    public var name: String
    public var score: Int
    public var rank: Int
    public var got: Int
    public var lost: Int
}

public struct RabbitPotResult: Equatable, Sendable {
    public var state: RabbitState
    public var event: RabbitEvent
    public var changed: Bool
}

public struct RabbitCumulativeStats: Equatable, Sendable {
    public var got: [Int]
    public var lost: [Int]
}

private struct SerializedRabbitState: Codable {
    var version: Int
    var id: String
    var config: RabbitConfig
    var names: [String]
    var rack: Int
    var totalRacks: Int
    var opener: Int
    var totals: [Int]
    var hands: [[Int]]
    var left: [[Int]]
    var neutral: [Int]
    var turn: Int
    var pts: [Int]
    var got: [Int]
    var lost: [Int]
    var events: [RabbitEvent]
    var finished: Bool
    var endReason: RabbitRackEndReason
    var skipNext: [Int]
    var foulCards: [Int]
    var freeBall: [Bool]
    var winner: Int
    var racks: [RabbitRackArchive]
    var activeMs: Int64
    var startedAt: Int64
    var endedAt: Int64
    var lastActionAt: Int64
    var undo: [RabbitRackSnapshot]
    var claimed: [Bool]
    var resetVerifiers: [String]?
}

public enum PoolRabbit {
    public static let rulesVersion: Int = 2
    public static let minPlayers: Int = 3
    public static let maxPlayers: Int = 5
    public static let seatColorHexes: [String] = ["C62828", "086EDF", "128653", "7442B4", "B45412"]
    public static let ballColorHexes: [String] = [
        "F5B512", "2255BB", "E23B2E", "7B3FA8", "E57A1B", "0E8A56", "8E1F2E", "16181D"
    ]

    public static func nowMilliseconds() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    public static func normalizePlayerCount(_ raw: Int) -> Int {
        min(maxPlayers, max(minPlayers, raw))
    }

    public static func defaultConfig() -> RabbitConfig {
        RabbitConfig()
    }

    public static func applyPreset(_ base: RabbitConfig, preset: RabbitPreset) -> RabbitConfig {
        switch preset {
        case .chase:
            return RabbitConfig(
                playerCount: base.playerCount,
                matchLength: base.matchLength,
                viewMode: base.viewMode,
                winMode: .chase,
                ownRule: .self,
                foulPenalty: .none,
                wrongRule: .pay,
                netZero: false
            )
        case .lj:
            return RabbitConfig(
                playerCount: base.playerCount,
                matchLength: base.matchLength,
                viewMode: base.viewMode,
                winMode: .own,
                ownRule: .any,
                foulPenalty: .card,
                wrongRule: .foul,
                netZero: false
            )
        case .simple:
            return RabbitConfig(
                playerCount: base.playerCount,
                matchLength: base.matchLength,
                viewMode: base.viewMode,
                winMode: .own,
                ownRule: .any,
                foulPenalty: .ball,
                wrongRule: .foul,
                netZero: false
            )
        }
    }

    public static func matchPreset(_ config: RabbitConfig) -> RabbitPreset? {
        for preset in RabbitPreset.allCases {
            let expected = applyPreset(config, preset: preset)
            if expected.winMode == config.winMode &&
                expected.ownRule == config.ownRule &&
                expected.foulPenalty == config.foulPenalty &&
                expected.wrongRule == config.wrongRule &&
                expected.netZero == config.netZero {
                return preset
            }
        }
        return nil
    }

    public static func handSize(playerCount: Int) -> Int {
        normalizePlayerCount(playerCount) == 3 ? 5 : 3
    }

    public static func totalRacks(for config: RabbitConfig) -> Int {
        switch config.matchLength {
        case .single: return 1
        case .oneRound: return config.playerCount
        case .twoRounds: return config.playerCount * 2
        }
    }

    public static func seatColorHex(_ seat: Int) -> String {
        let count = seatColorHexes.count
        return seatColorHexes[((seat % count) + count) % count]
    }

    public static func arrangeHand(_ cards: [Int]) -> [Int] {
        cards.sorted()
    }

    public static func keyValid(_ balls: [Int]) -> Bool {
        guard balls.count == 3 else { return false }
        var seen: Set<Int> = []
        for n in balls {
            guard (1...15).contains(n), seen.insert(n).inserted else { return false }
        }
        return true
    }

    public static func keyCanonical(_ balls: [Int]) -> String {
        balls.sorted().map(String.init).joined(separator: "-")
    }

    public static func keyParse(_ key: String) -> [Int] {
        guard !key.isEmpty else { return [] }
        return key.split(separator: "-").compactMap { Int($0) }
    }

    // MARK: - Private helpers

    private static func shuffleDeck(rng: () -> Double) -> [Int] {
        var deck = Array(1...15)
        for i in stride(from: deck.count - 1, through: 1, by: -1) {
            let r = Int(floor(rng() * Double(i + 1)))
            let j = max(0, min(i, r))
            deck.swapAt(i, j)
        }
        return deck
    }

    private static func handKey(_ hand: [Int]) -> String {
        keyCanonical(Array(hand.prefix(3)))
    }

    private static func hex32(_ value: UInt32) -> String {
        String(format: "%08x", value)
    }

    private static func sealOf(salt: String, value: String) -> String {
        let text = salt + "|" + value
        var h1: UInt32 = 0x811c9dc5
        var h2: UInt32 = 0x9e3779b9
        for unit in text.utf16 {
            let c = UInt32(unit)
            h1 ^= c
            h1 = h1 &* 0x01000193
            h2 = ((h2 ^ c) &* 0x85ebca6b) &+ 0x9e3779b9
        }
        return hex32(h1) + hex32(h2)
    }

    private static func keySealOf(id: String, key: String) -> String {
        sealOf(salt: id, value: "k:" + keyCanonical(keyParse(key)))
    }

    private static func snapshotOf(_ state: RabbitState) -> RabbitRackSnapshot {
        RabbitRackSnapshot(
            turn: state.turn,
            left: state.left,
            pts: state.pts,
            got: state.got,
            lost: state.lost,
            events: state.events,
            finished: state.finished,
            endReason: state.endReason,
            skipNext: state.skipNext,
            foulCards: state.foulCards,
            freeBall: state.freeBall,
            winner: state.winner
        )
    }

    private static func clearRack(_ state: inout RabbitState, rng: () -> Double) {
        let n = state.config.playerCount
        let deck = shuffleDeck(rng: rng)
        let size = handSize(playerCount: n)
        var hands: [[Int]] = []
        var left: [[Int]] = []
        var keys: [String] = []
        var keySeals: [String] = []
        var claimed: [Bool] = []
        for i in 0..<n {
            let hand = arrangeHand(Array(deck[(i * size)..<((i + 1) * size)]))
            hands.append(hand)
            left.append(hand)
            let key = handKey(hand)
            keys.append(key)
            keySeals.append(keySealOf(id: state.id, key: key))
            claimed.append(state.config.viewMode == .open)
        }
        let neutral = deck[(n * size)...].sorted()
        state.hands = hands
        state.left = left
        state.neutral = neutral
        state.turn = state.opener
        state.pts = Array(repeating: 0, count: n)
        state.got = Array(repeating: 0, count: n)
        state.lost = Array(repeating: 0, count: n)
        state.events = []
        state.finished = false
        state.endReason = .none
        state.skipNext = Array(repeating: 0, count: n)
        state.foulCards = Array(repeating: 0, count: n)
        state.freeBall = Array(repeating: false, count: n)
        state.winner = -1
        state.undo = []
        state.keys = keys
        state.keySeals = keySeals
        state.claimed = claimed
        if state.lastActionAt <= 0 { state.lastActionAt = state.startedAt }
    }

    private static func insertSorted(_ list: inout [Int], _ ball: Int) {
        guard !list.contains(ball) else { return }
        list.append(ball)
        list.sort()
    }

    private static func advanceSeat(_ state: inout RabbitState, from: Int) -> [Int] {
        let n = state.config.playerCount
        var skipped: [Int] = []
        var seat = from
        var found = false
        for _ in 0..<n {
            seat = (seat + 1) % n
            if state.skipNext[seat] > 0 {
                state.skipNext[seat] -= 1
                skipped.append(seat)
                continue
            }
            found = true
            break
        }
        if !found {
            seat = (from + 1) % n
            var guardSteps = 0
            while guardSteps < n * 4 && state.skipNext[seat] > 0 {
                state.skipNext[seat] -= 1
                skipped.append(seat)
                seat = (seat + 1) % n
                guardSteps += 1
            }
        }
        state.turn = seat
        return skipped
    }

    private struct PenaltyResult {
        var penalty: String
        var skipped: [Int]
        var freeBallSeat: Int
        var penaltyCard: Int
        var penaltyPoints: Int
    }

    private static func applyFoulPenalty(_ state: inout RabbitState, shooter: Int) -> PenaltyResult {
        let cfg = state.config
        var res = PenaltyResult(
            penalty: cfg.foulPenalty.rawValue,
            skipped: [],
            freeBallSeat: -1,
            penaltyCard: 0,
            penaltyPoints: 0
        )
        if cfg.foulPenalty == .skip {
            state.skipNext[shooter] += 1
        }
        if cfg.foulPenalty == .card {
            state.foulCards[shooter] += 1
            state.pts[shooter] -= 1
            res.penaltyCard = 1
            res.penaltyPoints = 1
        }
        res.skipped = advanceSeat(&state, from: shooter)
        if cfg.foulPenalty == .ball {
            state.freeBall[state.turn] = true
            res.freeBallSeat = state.turn
        }
        return res
    }

    // MARK: - Lifecycle

    public static func createMatch(
        id: String,
        now: Int64 = nowMilliseconds(),
        names: [String],
        config: RabbitConfig,
        rng: () -> Double = { Double.random(in: 0..<1) }
    ) -> RabbitState {
        let n = normalizePlayerCount(config.playerCount)
        var normalized = config
        normalized.playerCount = n
        let cleanNames = (0..<n).map { i -> String in
            i < names.count ? names[i].trimmingCharacters(in: .whitespacesAndNewlines) : ""
        }
        let opener = max(0, min(n - 1, Int(floor(rng() * Double(n)))))
        var state = RabbitState(
            version: rulesVersion,
            id: id,
            config: normalized,
            names: cleanNames,
            rack: 1,
            totalRacks: totalRacks(for: normalized),
            opener: opener,
            totals: Array(repeating: 0, count: n),
            hands: [],
            left: [],
            neutral: [],
            turn: opener,
            pts: Array(repeating: 0, count: n),
            got: Array(repeating: 0, count: n),
            lost: Array(repeating: 0, count: n),
            events: [],
            finished: false,
            endReason: .none,
            skipNext: Array(repeating: 0, count: n),
            foulCards: Array(repeating: 0, count: n),
            freeBall: Array(repeating: false, count: n),
            winner: -1,
            racks: [],
            activeMs: 0,
            startedAt: now,
            endedAt: 0,
            lastActionAt: now,
            undo: [],
            keys: [],
            keySeals: [],
            claimed: []
        )
        clearRack(&state, rng: rng)
        return state
    }

    public static func ensureKeys(_ state: inout RabbitState) {
        let n = state.config.playerCount
        while state.keys.count < n { state.keys.append("") }
        while state.keySeals.count < n { state.keySeals.append("") }
        while state.claimed.count < n { state.claimed.append(state.config.viewMode == .open) }
        for i in 0..<n {
            state.hands[i] = arrangeHand(state.hands[i])
            let derived = handKey(state.hands[i])
            if state.keys[i].isEmpty {
                let seal = state.keySeals[i]
                if seal.isEmpty || seal == keySealOf(id: state.id, key: derived) {
                    state.keys[i] = derived
                    state.keySeals[i] = keySealOf(id: state.id, key: derived)
                }
            } else {
                state.keySeals[i] = keySealOf(id: state.id, key: state.keys[i])
            }
        }
        if state.config.viewMode == .open {
            state.claimed = Array(repeating: true, count: n)
        }
    }

    // MARK: - Queries

    public static func matchFinished(_ state: RabbitState) -> Bool {
        state.finished && state.rack >= state.totalRacks
    }

    public static func cleared(_ state: RabbitState, seat: Int) -> Bool {
        state.left.indices.contains(seat) && state.left[seat].isEmpty
    }

    public static func isRabbitStage(_ state: RabbitState) -> Bool {
        !state.finished && cleared(state, seat: state.turn)
    }

    public static func remainingBalls(_ state: RabbitState) -> Int {
        state.left.reduce(0) { $0 + $1.count }
    }

    public static func ownerOf(_ state: RabbitState, ball: Int) -> Int {
        for (seat, cards) in state.left.enumerated() where cards.contains(ball) {
            return seat
        }
        return -1
    }

    public static func revealedCards(_ state: RabbitState, seat: Int) -> [Int] {
        guard state.hands.indices.contains(seat), state.left.indices.contains(seat) else { return [] }
        let remaining = Set(state.left[seat])
        return state.hands[seat].filter { !remaining.contains($0) }.sorted()
    }

    public static func hasProgress(_ state: RabbitState) -> Bool {
        if !state.events.isEmpty || !state.racks.isEmpty || state.finished || state.rack > 1 { return true }
        if state.config.viewMode == .dark && state.claimed.contains(true) { return true }
        return false
    }

    // MARK: - Actions

    public static func pot(_ state: RabbitState, rawBalls: [Int], now: Int64 = nowMilliseconds()) -> RabbitPotResult? {
        guard !state.finished else { return nil }
        let sorted = Array(Set(rawBalls)).sorted()
        guard !sorted.isEmpty else { return nil }
        let shooter = state.turn
        var owners: [Int] = []
        var ownCount = 0
        for b in sorted {
            let owner = ownerOf(state, ball: b)
            guard owner >= 0 else { return nil }
            owners.append(owner)
            if owner == shooter { ownCount += 1 }
        }

        let n = state.config.playerCount
        var next = state
        let ownBefore = next.left[shooter].count
        let leftBeforeShooter = next.left[shooter]
        let ownBalls = zip(sorted, owners).compactMap { $1 == shooter ? $0 : nil }
        let clearedOwn = ownBefore - ownCount == 0
        let clearedBefore = ownBefore == 0
        let otherCount = sorted.count - ownCount
        let beforeSnapshot = snapshotOf(next)
        next.freeBall[shooter] = false

        var removedBySeat = Array(repeating: [Int](), count: n)
        for (ball, owner) in zip(sorted, owners) {
            if let idx = next.left[owner].firstIndex(of: ball) {
                next.left[owner].remove(at: idx)
            }
            removedBySeat[owner].append(ball)
        }

        let cfg = next.config
        var flips: [RabbitFlip] = []
        var captures: [RabbitCapture] = []
        var deducted = Array(repeating: 0, count: n)
        var spotBack: [Int] = []
        var skipped: [Int] = []
        var penalty = ""
        var wrong = false
        var freeBallSeat = -1
        var penaltyCard = 0
        var penaltyPoints = 0
        var scored = 0
        var winner = -1

        if ownBefore > 0 && ownCount == 0 && otherCount > 0 {
            wrong = true
            if cfg.ownRule == .self {
                for (ball, owner) in zip(sorted, owners) {
                    insertSorted(&next.left[owner], ball)
                    spotBack.append(ball)
                }
                removedBySeat = Array(repeating: [], count: n)
                spotBack.sort()
            }
            if cfg.wrongRule == .foul {
                let pen = applyFoulPenalty(&next, shooter: shooter)
                penalty = pen.penalty
                skipped = pen.skipped
                freeBallSeat = pen.freeBallSeat
                penaltyCard = pen.penaltyCard
                penaltyPoints = pen.penaltyPoints
                if penaltyPoints > 0 { deducted[shooter] += penaltyPoints }
            } else if cfg.wrongRule == .pay {
                var restore = -1
                for b in next.hands[shooter] {
                    if !leftBeforeShooter.contains(b) && !next.left[shooter].contains(b) {
                        restore = b
                        break
                    }
                }
                if restore >= 0 {
                    insertSorted(&next.left[shooter], restore)
                    insertSorted(&spotBack, restore)
                    penalty = "pay"
                    skipped = advanceSeat(&next, from: shooter)
                } else {
                    let pen = applyFoulPenalty(&next, shooter: shooter)
                    penalty = pen.penalty
                    skipped = pen.skipped
                    freeBallSeat = pen.freeBallSeat
                    penaltyCard = pen.penaltyCard
                    penaltyPoints = pen.penaltyPoints
                    if penaltyPoints > 0 { deducted[shooter] += penaltyPoints }
                }
            } else {
                penalty = "none"
                skipped = advanceSeat(&next, from: shooter)
            }
        } else {
            next.turn = shooter
            if cfg.winMode == .chase && (clearedBefore || clearedOwn) && otherCount > 0 {
                for (ball, owner) in zip(sorted, owners) where owner != shooter {
                    let value = 1
                    next.got[shooter] += 1
                    next.lost[owner] += 1
                    if cfg.netZero {
                        next.pts[owner] -= value
                        deducted[owner] += value
                    }
                    next.pts[shooter] += value
                    scored += value
                    captures.append(RabbitCapture(seat: owner, ball: ball, value: value))
                }
            } else if cfg.ownRule == .self && ownBefore > 0 && otherCount > 0 {
                for (ball, owner) in zip(sorted, owners) where owner != shooter {
                    insertSorted(&next.left[owner], ball)
                    spotBack.append(ball)
                    removedBySeat[owner] = []
                }
                spotBack.sort()
            }
        }

        for seat in 0..<n where !removedBySeat[seat].isEmpty {
            flips.append(RabbitFlip(seat: seat, balls: removedBySeat[seat].sorted()))
        }

        if cfg.winMode == .own {
            if next.left[shooter].isEmpty {
                winner = shooter
            } else if cfg.ownRule == .any {
                for s in 0..<n where s != shooter && next.left[s].isEmpty {
                    winner = s
                    break
                }
            }
            if winner >= 0 {
                next.pts[winner] += 1
                next.winner = winner
                next.finished = true
                next.endReason = .ownCleared
            }
        } else if remainingBalls(next) == 0 {
            next.finished = true
            next.endReason = .cleared
        }

        if next.finished && freeBallSeat >= 0 {
            next.freeBall[freeBallSeat] = false
            freeBallSeat = -1
        }

        let event = RabbitEvent(
            seq: next.events.count + 1,
            at: now,
            kind: .pot,
            shooter: shooter,
            balls: sorted,
            ownBefore: ownBefore,
            ownBalls: ownBalls,
            flips: flips,
            captures: captures,
            clearedOwn: wrong ? false : clearedOwn,
            scored: scored,
            deducted: deducted,
            turnBefore: shooter,
            turnAfter: next.turn,
            scoresAfter: next.pts,
            gotAfter: next.got,
            lostAfter: next.lost,
            finished: next.finished,
            endReason: next.endReason,
            penalty: penalty,
            wrong: wrong,
            spotBack: spotBack,
            skipped: skipped,
            freeBallSeat: freeBallSeat,
            penaltyCard: penaltyCard,
            penaltyPoints: penaltyPoints,
            winner: winner,
            foulReason: .none
        )
        next.events.append(event)
        next.undo.append(beforeSnapshot)
        next.lastActionAt = now
        if next.finished { next.endedAt = now }
        return RabbitPotResult(state: next, event: event, changed: true)
    }

    public static func previewFoul(_ state: RabbitState) -> RabbitFoulPreview {
        guard let res = foul(state, now: state.lastActionAt) else {
            return RabbitFoulPreview(
                shooter: state.turn,
                penalty: state.config.foulPenalty,
                nextSeat: state.turn,
                skipped: [],
                freeBallSeat: -1,
                penaltyPoints: 0
            )
        }
        return RabbitFoulPreview(
            shooter: res.event.shooter,
            penalty: state.config.foulPenalty,
            nextSeat: res.event.turnAfter,
            skipped: res.event.skipped,
            freeBallSeat: res.event.freeBallSeat,
            penaltyPoints: res.event.penaltyPoints
        )
    }

    public static func foul(
        _ state: RabbitState,
        now: Int64 = nowMilliseconds(),
        reason: RabbitFoulReason = .none,
        rawBalls: [Int] = []
    ) -> RabbitPotResult? {
        guard !state.finished else { return nil }
        let sorted = Array(Set(rawBalls)).sorted()
        var owners: [Int] = []
        for b in sorted {
            let owner = ownerOf(state, ball: b)
            guard owner >= 0 else { return nil }
            owners.append(owner)
        }
        let n = state.config.playerCount
        let shooter = state.turn
        let wasCleared = cleared(state, seat: shooter)
        var next = state
        let beforeSnapshot = snapshotOf(next)
        next.freeBall[shooter] = false
        var deducted = Array(repeating: 0, count: n)
        var removedBySeat = Array(repeating: [Int](), count: n)
        var spotBack: [Int] = []
        let cfg = next.config

        for (ball, owner) in zip(sorted, owners) {
            if owner == shooter || cfg.ownRule == .self {
                spotBack.append(ball)
            } else {
                if let idx = next.left[owner].firstIndex(of: ball) {
                    next.left[owner].remove(at: idx)
                }
                removedBySeat[owner].append(ball)
            }
        }
        spotBack.sort()
        var flips: [RabbitFlip] = []
        for seat in 0..<n where !removedBySeat[seat].isEmpty {
            flips.append(RabbitFlip(seat: seat, balls: removedBySeat[seat].sorted()))
        }

        let pen = applyFoulPenalty(&next, shooter: shooter)
        var freeBallSeat = pen.freeBallSeat
        if pen.penaltyPoints > 0 { deducted[shooter] += pen.penaltyPoints }

        var winner = -1
        if cfg.ownRule == .any && !flips.isEmpty {
            if cfg.winMode == .own {
                for s in 0..<n where s != shooter && next.left[s].isEmpty {
                    winner = s
                    break
                }
                if winner >= 0 {
                    next.pts[winner] += 1
                    next.winner = winner
                    next.finished = true
                    next.endReason = .ownCleared
                }
            } else if remainingBalls(next) == 0 {
                next.finished = true
                next.endReason = .cleared
            }
        }
        if next.finished && freeBallSeat >= 0 {
            next.freeBall[freeBallSeat] = false
            freeBallSeat = -1
        }

        let event = RabbitEvent(
            seq: next.events.count + 1,
            at: now,
            kind: .foul,
            shooter: shooter,
            balls: sorted,
            ownBefore: state.left[shooter].count,
            ownBalls: [],
            flips: flips,
            captures: [],
            clearedOwn: wasCleared,
            scored: 0,
            deducted: deducted,
            turnBefore: shooter,
            turnAfter: next.turn,
            scoresAfter: next.pts,
            gotAfter: next.got,
            lostAfter: next.lost,
            finished: next.finished,
            endReason: next.endReason,
            penalty: pen.penalty,
            wrong: false,
            spotBack: spotBack,
            skipped: pen.skipped,
            freeBallSeat: freeBallSeat,
            penaltyCard: pen.penaltyCard,
            penaltyPoints: pen.penaltyPoints,
            winner: winner,
            foulReason: reason
        )
        next.events.append(event)
        next.undo.append(beforeSnapshot)
        next.lastActionAt = now
        if next.finished { next.endedAt = now }
        return RabbitPotResult(state: next, event: event, changed: true)
    }

    public static func miss(_ state: RabbitState, foul isFoul: Bool = false, now: Int64 = nowMilliseconds()) -> RabbitPotResult? {
        if isFoul { return foul(state, now: now) }
        guard !state.finished else { return nil }
        let shooter = state.turn
        let wasCleared = cleared(state, seat: shooter)
        var next = state
        let beforeSnapshot = snapshotOf(next)
        next.freeBall[shooter] = false
        let skipped = advanceSeat(&next, from: shooter)
        let event = RabbitEvent(
            seq: next.events.count + 1,
            at: now,
            kind: .miss,
            shooter: shooter,
            balls: [],
            ownBefore: state.left[shooter].count,
            ownBalls: [],
            flips: [],
            captures: [],
            clearedOwn: wasCleared,
            scored: 0,
            deducted: Array(repeating: 0, count: state.config.playerCount),
            turnBefore: shooter,
            turnAfter: next.turn,
            scoresAfter: next.pts,
            gotAfter: next.got,
            lostAfter: next.lost,
            finished: next.finished,
            endReason: next.endReason,
            penalty: "",
            wrong: false,
            spotBack: [],
            skipped: skipped,
            freeBallSeat: -1,
            penaltyCard: 0,
            penaltyPoints: 0,
            winner: -1,
            foulReason: .none
        )
        next.events.append(event)
        next.undo.append(beforeSnapshot)
        next.lastActionAt = now
        if next.finished { next.endedAt = now }
        return RabbitPotResult(state: next, event: event, changed: true)
    }

    public static func finishEarly(_ state: RabbitState, now: Int64 = nowMilliseconds()) -> RabbitState? {
        guard !state.finished else { return nil }
        var next = state
        next.undo.append(snapshotOf(next))
        next.finished = true
        next.endReason = .early
        next.lastActionAt = now
        next.endedAt = now
        return next
    }

    public static func canUndo(_ state: RabbitState) -> Bool {
        !state.undo.isEmpty
    }

    public static func undo(_ state: RabbitState) -> RabbitState? {
        guard !state.undo.isEmpty else { return nil }
        var next = state
        let snap = next.undo.removeLast()
        next.turn = snap.turn
        next.left = snap.left
        next.pts = snap.pts
        next.got = snap.got
        next.lost = snap.lost
        next.events = snap.events
        next.finished = snap.finished
        next.endReason = snap.endReason
        next.skipNext = snap.skipNext
        next.foulCards = snap.foulCards
        next.freeBall = snap.freeBall
        next.winner = snap.winner
        if !next.finished { next.endedAt = 0 }
        return next
    }

    public static func nextRack(
        _ state: RabbitState,
        now: Int64 = nowMilliseconds(),
        rng: () -> Double = { Double.random(in: 0..<1) }
    ) -> RabbitState? {
        guard state.finished, state.rack < state.totalRacks else { return nil }
        var next = state
        for i in 0..<next.totals.count where next.pts.indices.contains(i) {
            next.totals[i] += next.pts[i]
        }
        next.racks.append(RabbitRackArchive(
            rack: next.rack,
            opener: next.opener,
            scores: next.pts,
            got: next.got,
            lost: next.lost,
            endReason: next.endReason,
            events: next.events
        ))
        next.rack += 1
        next.opener = (next.opener + 1) % next.config.playerCount
        next.lastActionAt = now
        next.endedAt = 0
        clearRack(&next, rng: rng)
        return next
    }

    public static func setOpener(_ state: RabbitState, seat: Int) -> RabbitState {
        guard !state.finished, state.events.isEmpty, (0..<state.config.playerCount).contains(seat) else {
            return state
        }
        var next = state
        next.opener = seat
        next.turn = seat
        return next
    }

    public static func rematch(
        _ state: RabbitState,
        id: String,
        now: Int64 = nowMilliseconds(),
        rng: () -> Double = { Double.random(in: 0..<1) }
    ) -> RabbitState {
        createMatch(id: id, now: now, names: state.names, config: state.config, rng: rng)
    }

    public static func withdrawSettle(_ state: RabbitState) -> RabbitState? {
        guard state.finished else { return nil }
        return undo(state)
    }

    // MARK: - Rankings & stats

    public static func ranking(scores: [Int], got: [Int], lost: [Int], names: [String]) -> [RabbitRankEntry] {
        let order = (0..<scores.count).sorted { a, b in
            if scores[b] != scores[a] { return scores[b] < scores[a] }
            return a < b
        }
        var entries: [RabbitRankEntry] = []
        var lastScore: Int?
        var lastRank = 0
        for (idx, seat) in order.enumerated() {
            let rank = (idx > 0 && scores[seat] == lastScore) ? lastRank : idx + 1
            lastScore = scores[seat]
            lastRank = rank
            entries.append(RabbitRankEntry(
                seat: seat,
                name: names.indices.contains(seat) ? names[seat] : "",
                score: scores[seat],
                rank: rank,
                got: got.indices.contains(seat) ? got[seat] : 0,
                lost: lost.indices.contains(seat) ? lost[seat] : 0
            ))
        }
        return entries
    }

    public static func currentRanking(_ state: RabbitState) -> [RabbitRankEntry] {
        ranking(scores: state.pts, got: state.got, lost: state.lost, names: state.names)
    }

    public static func cumulativeScores(_ state: RabbitState) -> [Int] {
        (0..<state.pts.count).map { i in
            (state.totals.indices.contains(i) ? state.totals[i] : 0) + state.pts[i]
        }
    }

    public static func cumulativeStats(_ state: RabbitState) -> RabbitCumulativeStats {
        let n = state.config.playerCount
        var got = (0..<n).map { state.got.indices.contains($0) ? state.got[$0] : 0 }
        var lost = (0..<n).map { state.lost.indices.contains($0) ? state.lost[$0] : 0 }
        for rack in state.racks {
            for i in 0..<n {
                if rack.got.indices.contains(i) { got[i] += rack.got[i] }
                if rack.lost.indices.contains(i) { lost[i] += rack.lost[i] }
            }
        }
        return RabbitCumulativeStats(got: got, lost: lost)
    }

    public static func cumulativeRanking(_ state: RabbitState) -> [RabbitRankEntry] {
        let scores = cumulativeScores(state)
        let stats = cumulativeStats(state)
        return ranking(scores: scores, got: stats.got, lost: stats.lost, names: state.names)
    }

    // MARK: - Secret keys

    public static func checkKey(_ state: RabbitState, seat: Int, balls: [Int]) -> Bool {
        guard (0..<state.config.playerCount).contains(seat) else { return false }
        if state.config.viewMode == .open { return true }
        guard keyValid(balls) else { return false }
        let canonical = keyCanonical(balls)
        let expected = state.keys.indices.contains(seat) ? state.keys[seat] : ""
        if !expected.isEmpty {
            return canonical == keyCanonical(keyParse(expected))
        }
        let seal = state.keySeals.indices.contains(seat) ? state.keySeals[seat] : ""
        return !seal.isEmpty && keySealOf(id: state.id, key: canonical) == seal
    }

    public static func markClaimed(_ state: RabbitState, seat: Int) -> RabbitState {
        guard state.claimed.indices.contains(seat) else { return state }
        var next = state
        next.claimed[seat] = true
        return next
    }

    public static func resetKeyWithTwoSeats(
        _ state: RabbitState,
        seat: Int,
        approvers: [Int],
        approverKeys: [[Int]],
        newBalls: [Int]
    ) -> RabbitState? {
        let n = state.config.playerCount
        guard (0..<n).contains(seat), keyValid(newBalls),
              approvers.count == 2, approverKeys.count == 2 else { return nil }
        let a = approvers[0]
        let b = approvers[1]
        guard a != b, a != seat, b != seat,
              (0..<n).contains(a), (0..<n).contains(b),
              checkKey(state, seat: a, balls: approverKeys[0]),
              checkKey(state, seat: b, balls: approverKeys[1]) else { return nil }
        var next = state
        ensureKeys(&next)
        let canonical = keyCanonical(newBalls)
        next.keys[seat] = canonical
        next.keySeals[seat] = keySealOf(id: next.id, key: canonical)
        next.claimed[seat] = true
        return next
    }

    public static func validateNewKey(first: [Int], second: [Int]) -> String {
        if !keyValid(first) { return "invalid" }
        if keyCanonical(first) != keyCanonical(second) { return "mismatch" }
        return ""
    }

    // MARK: - Serialization (explicitly strips keys & keySeals)

    public static func serializeState(_ state: RabbitState, forResume: Bool = true) -> String? {
        // Only a local resume needs verification for seats that changed their original key.
        let verifiers = state.hands.enumerated().map { seat, hand -> String in
            guard forResume, state.keySeals.indices.contains(seat),
                  state.keySeals[seat] != keySealOf(id: state.id, key: handKey(hand)) else { return "" }
            return state.keySeals[seat]
        }
        let serializedUndo = state.undo.map { snap in
            RabbitRackSnapshot(
                turn: snap.turn,
                left: snap.left.map { $0.sorted() },
                pts: snap.pts,
                got: snap.got,
                lost: snap.lost,
                events: snap.events,
                finished: snap.finished,
                endReason: snap.endReason,
                skipNext: snap.skipNext,
                foulCards: snap.foulCards,
                freeBall: snap.freeBall,
                winner: snap.winner
            )
        }
        let payload = SerializedRabbitState(
            version: state.version,
            id: state.id,
            config: state.config,
            names: state.names,
            rack: state.rack,
            totalRacks: state.totalRacks,
            opener: state.opener,
            totals: state.totals,
            hands: state.hands.map { $0.sorted() },
            left: state.left.map { $0.sorted() },
            neutral: state.neutral.sorted(),
            turn: state.turn,
            pts: state.pts,
            got: state.got,
            lost: state.lost,
            events: state.events,
            finished: state.finished,
            endReason: state.endReason,
            skipNext: state.skipNext,
            foulCards: state.foulCards,
            freeBall: state.freeBall,
            winner: state.winner,
            racks: state.racks,
            activeMs: state.activeMs,
            startedAt: state.startedAt,
            endedAt: state.endedAt,
            lastActionAt: state.lastActionAt,
            undo: serializedUndo,
            claimed: state.claimed,
            resetVerifiers: verifiers.allSatisfy(\.isEmpty) ? nil : verifiers
        )
        guard let data = try? JSONEncoder().encode(payload) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func parseState(_ snapshot: String?) -> RabbitState? {
        guard let snapshot, !snapshot.isEmpty, let data = snapshot.data(using: .utf8) else { return nil }
        guard let decoded = try? JSONDecoder().decode(SerializedRabbitState.self, from: data) else { return nil }
        let n = normalizePlayerCount(decoded.config.playerCount)
        var config = decoded.config
        config.playerCount = n
        let maxHand = handSize(playerCount: n)
        guard decoded.hands.count >= n, decoded.left.count >= n else { return nil }
        var hands: [[Int]] = []
        var left: [[Int]] = []
        for i in 0..<n {
            let h = decoded.hands[i].sorted()
            let l = decoded.left[i].sorted()
            guard (1...maxHand).contains(h.count), l.count <= h.count else { return nil }
            hands.append(h)
            left.append(l)
        }
        func padInts(_ src: [Int]) -> [Int] {
            (0..<n).map { src.indices.contains($0) ? src[$0] : 0 }
        }
        func padBools(_ src: [Bool], fallback: Bool = false) -> [Bool] {
            (0..<n).map { src.indices.contains($0) ? src[$0] : fallback }
        }
        let names = (0..<n).map { decoded.names.indices.contains($0) ? decoded.names[$0] : "" }
        var state = RabbitState(
            version: rulesVersion,
            id: decoded.id,
            config: config,
            names: names,
            rack: max(1, decoded.rack),
            totalRacks: max(1, decoded.totalRacks),
            opener: max(0, min(n - 1, decoded.opener)),
            totals: padInts(decoded.totals),
            hands: hands,
            left: left,
            neutral: decoded.neutral.sorted(),
            turn: max(0, min(n - 1, decoded.turn)),
            pts: padInts(decoded.pts),
            got: padInts(decoded.got),
            lost: padInts(decoded.lost),
            events: decoded.events,
            finished: decoded.finished,
            endReason: decoded.endReason,
            skipNext: padInts(decoded.skipNext),
            foulCards: padInts(decoded.foulCards),
            freeBall: padBools(decoded.freeBall),
            winner: decoded.winner,
            racks: decoded.racks,
            activeMs: decoded.activeMs,
            startedAt: decoded.startedAt,
            endedAt: decoded.endedAt,
            lastActionAt: decoded.lastActionAt > 0 ? decoded.lastActionAt : decoded.startedAt,
            undo: decoded.undo,
            keys: Array(repeating: "", count: n),
            keySeals: decoded.resetVerifiers ?? [],
            claimed: padBools(decoded.claimed, fallback: config.viewMode == .open)
        )
        ensureKeys(&state)
        return state
    }

    public static func textHasSecrets(_ text: String) -> Bool {
        text.contains("\"keys\"") || text.contains("\"key\"") || text.contains("\"keySeals\"")
            || text.contains("\\\"keys\\\"") || text.contains("\\\"keySeals\\\"")
    }
}
