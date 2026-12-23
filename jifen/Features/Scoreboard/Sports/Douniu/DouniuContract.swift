import Foundation

// MARK: - Douniu shared state contract
//
// Pure-value types shared by the rule engine, scoreboard, record detail and
// projection layers. Rule/session implementations live in DouniuRules.swift
// and DouniuSession.swift; this file intentionally contains no game logic.

enum DouniuMode: String, Codable, CaseIterable, Sendable {
    case duel
    case wheel
}

enum DouniuScoringSystem: String, Codable, CaseIterable, Sendable {
    case oneTwo = "1_2"
    case twoThree = "2_3"
}

enum DouniuEndReason: String, Codable, Sendable {
    case none
    case natural
    case early
}

enum DouniuRotationKind: String, Codable, Sendable {
    case none
    case stay
    case turn
}

enum DouniuEventKind: String, Codable, Sendable {
    case score
    case miss
}

enum DouniuRole: String, Codable, Sendable {
    case attack
    case defense
    case bench
}

struct DouniuConfig: Codable, Equatable, Sendable {
    var mode: DouniuMode = .duel
    var playerCount: Int = 2
    var target: Int = 15
    var scoringSystem: DouniuScoringSystem = .oneTwo
}

struct DouniuPlayerState: Codable, Equatable, Sendable, Identifiable {
    var id: Int
    var name: String
    var score: Int = 0
    var makes: Int = 0
    var misses: Int = 0
    var stops: Int = 0
    /// Index 0 is the low value, index 1 the high value of the active scoring system.
    var pointsByValue: [Int] = [0, 0]
}

struct DouniuEvent: Codable, Equatable, Sendable, Identifiable {
    var seq: Int
    var at: Int64
    var kind: DouniuEventKind
    var actorId: Int
    var defenderId: Int
    var points: Int
    /// 0 low value, 1 high value, -1 for a miss.
    var valueIndex: Int
    var attackerBefore: Int
    var defenderBefore: Int
    var queueBefore: [Int]
    var attackerAfter: Int
    var defenderAfter: Int
    var queueAfter: [Int]
    var scoresAfter: [Int]
    var rotation: DouniuRotationKind
    var finished: Bool
    var winnerId: Int
    var endReason: DouniuEndReason

    var id: Int { seq }
}

struct DouniuState: Codable, Equatable, Sendable, Identifiable {
    var version: Int
    /// Stable record identifier; empty means not bound to a record yet.
    var id: String
    var config: DouniuConfig
    var players: [DouniuPlayerState]
    var attackerId: Int
    var defenderId: Int
    var queue: [Int]
    var finished: Bool
    var winnerId: Int
    var endReason: DouniuEndReason
    var events: [DouniuEvent]
    /// Epoch milliseconds, matching the shared wire/record timestamps.
    var startedAt: Int64
    var endedAt: Int64
    var lastActionAt: Int64
}

struct DouniuRankEntry: Equatable, Sendable {
    var playerId: Int
    var name: String
    var score: Int
    var rank: Int
    var isWinner: Bool
}

struct DouniuPlayerView: Equatable, Sendable, Identifiable {
    var id: Int
    var name: String
    var score: Int
    var makes: Int
    var misses: Int
    var stops: Int
    var pointsByValue: [Int]
    var color: String
    var role: DouniuRole
    var rank: Int
    var isWinner: Bool
}

/// Namespace for the pure rule engine (implemented in DouniuRules.swift).
enum DouniuRules {}

/// Namespace for record/session coordination (implemented in DouniuSession.swift).
enum DouniuSession {}

/// Record-detail view model. `state` is nil when a legacy/corrupt record only
/// has final scores; `degraded` lets the detail page say so explicitly.
struct DouniuRecordModel: Equatable, Sendable {
    var state: DouniuState?
    var config: DouniuConfig
    var names: [String]
    var scores: [Int]
    var finished: Bool
    var winnerId: Int
    var endReason: DouniuEndReason
    var events: [DouniuEvent]
    var players: [DouniuPlayerView]
    var showMatchTime: Bool
    var degraded: Bool
}

/// Projection fields shared by the local scoreboard snapshot, the cloud wire
/// protocol and the dedicated external-display view.
struct DouniuProjectionModel: Equatable, Sendable {
    var names: [String]
    var scores: [Int]
    var wheel: Bool
    var target: Int
    var attacker: Int
    var defender: Int
    var queue: [Int]
    var ballCount: Int
    var start: Int64
    var end: Int64
    var winner: Int
    var showTime: Bool

    init(
        names: [String] = [],
        scores: [Int] = [],
        wheel: Bool = false,
        target: Int = 15,
        attacker: Int = 1,
        defender: Int = 2,
        queue: [Int] = [],
        ballCount: Int = 0,
        start: Int64 = 0,
        end: Int64 = -1,
        winner: Int = 0,
        showTime: Bool = false
    ) {
        self.names = names
        self.scores = scores
        self.wheel = wheel
        self.target = target
        self.attacker = attacker
        self.defender = defender
        self.queue = queue
        self.ballCount = ballCount
        self.start = start
        self.end = end
        self.winner = winner
        self.showTime = showTime
    }
}