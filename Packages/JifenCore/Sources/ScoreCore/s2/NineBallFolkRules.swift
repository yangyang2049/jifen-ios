import Foundation

/// Reward granted by designated balls in folk nine-ball. `deltas` is padded to
/// four seats like the rest of the nine-ball score deltas in ScoreCore.
public struct NineBallFolkReward: Codable, Equatable, Sendable {
    public var balls: [Int]
    public var deltas: [Int]

    public init(balls: [Int], deltas: [Int]) {
        self.balls = balls
        self.deltas = Array(deltas.prefix(4)) + Array(repeating: 0, count: max(0, 4 - deltas.count))
    }

    public func delta(for player: Int) -> Int {
        deltas.indices.contains(player) ? deltas[player] : 0
    }

    public var payload: [String: Any] {
        ["balls": balls, "deltas": deltas]
    }
}

/// Nine-ball folk designated-ball bonuses, aligned with HarmonyOS
/// `NineFolkRules`. New setups start disabled; enabling uses balls 3 and 6 at 2 points each.
public struct NineBallFolkRules: Codable, Hashable, Sendable {
    public static let defaultPoints: [Int] = [0, 0, 2, 0, 0, 2, 0, 0, 0]
    /// New setups start disabled; the user turns the feature on manually. The preset keeps 3/6 at 2 points.
    public static let firstSetup = NineBallFolkRules(enabled: false)
    public static let disabledDefault = NineBallFolkRules(enabled: false)
    public static let enabledDefault = NineBallFolkRules(enabled: true)

    public var enabled: Bool
    public var points: [Int]
    public var allPay: Bool
    public var opening: Bool
    /// Folk rack/target limits (0 = no limit); checked after each completed rack.
    public var rackLimit: Int
    public var target: Int
    /// Time limit in minutes (0 disables), aligned with HarmonyOS `NineFolkRules`.
    public var timeLimitMinutes: Int
    /// true (default) = finish the current rack when time expires; false = end immediately.
    public var timeFinishCurrentRack: Bool

    enum CodingKeys: String, CodingKey {
        case enabled, points, allPay, opening, rackLimit, target, timeLimitMinutes, timeFinishCurrentRack
    }

    public init(
        enabled: Bool = false,
        points: [Int] = NineBallFolkRules.defaultPoints,
        allPay: Bool = false,
        opening: Bool = true,
        rackLimit: Int = 0,
        target: Int = 0,
        timeLimitMinutes: Int = 0,
        timeFinishCurrentRack: Bool = true
    ) {
        self.enabled = enabled
        self.points = Self.normalizedPoints(points)
        self.allPay = allPay
        self.opening = opening
        self.rackLimit = min(999, max(0, rackLimit))
        self.target = min(999, max(0, target))
        self.timeLimitMinutes = min(360, max(0, timeLimitMinutes))
        self.timeFinishCurrentRack = timeFinishCurrentRack
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        points = Self.normalizedPoints(try container.decodeIfPresent([Int].self, forKey: .points) ?? Self.defaultPoints)
        allPay = try container.decodeIfPresent(Bool.self, forKey: .allPay) ?? false
        opening = try container.decodeIfPresent(Bool.self, forKey: .opening) ?? true
        rackLimit = min(999, max(0, try container.decodeIfPresent(Int.self, forKey: .rackLimit) ?? 0))
        target = min(999, max(0, try container.decodeIfPresent(Int.self, forKey: .target) ?? 0))
        timeLimitMinutes = min(360, max(0, try container.decodeIfPresent(Int.self, forKey: .timeLimitMinutes) ?? 0))
        timeFinishCurrentRack = try container.decodeIfPresent(Bool.self, forKey: .timeFinishCurrentRack) ?? true
    }

    public static func resolved(_ saved: NineBallFolkRules?, firstSetup: Bool = false) -> NineBallFolkRules {
        guard let saved else {
            return firstSetup ? .firstSetup : .disabledDefault
        }
        return saved.normalized
    }

    public var normalized: NineBallFolkRules {
        NineBallFolkRules(
            enabled: enabled,
            points: points,
            allPay: allPay,
            opening: opening,
            rackLimit: rackLimit,
            target: target,
            timeLimitMinutes: timeLimitMinutes,
            timeFinishCurrentRack: timeFinishCurrentRack
        )
    }

    public var hasRewardBall: Bool {
        points.contains { $0 > 0 }
    }

    public var hasLimit: Bool { rackLimit > 0 || target > 0 || timeLimitMinutes > 0 }

    public var timeLimitSeconds: Int { min(360, max(0, timeLimitMinutes)) * 60 }

    /// Elapsed match time has reached the configured minute limit.
    public func timeExpired(_ elapsedSeconds: Int) -> Bool {
        timeLimitSeconds > 0 && max(0, elapsedSeconds) >= timeLimitSeconds
    }

    /// Time expired and the rule says to end immediately instead of finishing the rack.
    public func shouldEndImmediately(_ elapsedSeconds: Int) -> Bool {
        timeExpired(elapsedSeconds) && !timeFinishCurrentRack
    }

    public func remainingSeconds(_ elapsedSeconds: Int) -> Int {
        guard timeLimitSeconds > 0 else { return 0 }
        return max(0, timeLimitSeconds - max(0, elapsedSeconds))
    }

    /// Mirrors HarmonyOS `folkLimit`: evaluated after a completed rack; zero
    /// means no limit. The target compares each player's net score.
    public func limitReached(completedRacks: Int, scores: [Int], elapsedSeconds: Int = 0) -> Bool {
        guard completedRacks > 0 else { return false }
        if rackLimit > 0, completedRacks >= rackLimit { return true }
        if target > 0, scores.prefix(4).contains(where: { $0 >= target }) { return true }
        if timeExpired(elapsedSeconds) { return true }
        return false
    }

    /// Formats remaining time as mm:ss (or h:mm:ss past one hour), matching HarmonyOS.
    public static func formatCountdown(_ remainingSeconds: Int) -> String {
        let safe = max(0, remainingSeconds)
        let hours = safe / 3600
        let minutes = (safe % 3600) / 60
        let seconds = safe % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%02d:%02d", minutes, seconds)
    }

    public func point(for ball: Int) -> Int {
        guard points.indices.contains(ball - 1) else { return 0 }
        return points[ball - 1]
    }

    public func rewardNumbers(size: Int?) -> [Int] {
        guard enabled else { return [] }
        let allowed = size.map { NineBallShotRules.numbers(size: $0) } ?? Array(1...9)
        return allowed.filter { point(for: $0) > 0 }
    }

    /// Mirrors HarmonyOS `rewardFor`: multi-ball pots sum, allPay charges every
    /// opponent, otherwise the previous seat pays, and the opening switch only
    /// suppresses opening-break rewards in shot mode.
    public func reward(
        size: Int?,
        count: Int,
        player: Int,
        balls: [Int],
        opening: Bool,
        shotMode: Bool
    ) -> NineBallFolkReward? {
        guard enabled, (2...4).contains(count), (0..<count).contains(player) else { return nil }
        if shotMode && opening && !self.opening { return nil }
        let allowed = rewardNumbers(size: size)
        var selected: [Int] = []
        for ball in balls where allowed.contains(ball) && !selected.contains(ball) {
            selected.append(ball)
        }
        selected.sort()
        let amount = selected.reduce(0) { $0 + point(for: $1) }
        guard amount > 0 else { return nil }
        var deltas = Array(repeating: 0, count: 4)
        if allPay {
            for other in 0..<count where other != player {
                deltas[other] -= amount
                deltas[player] += amount
            }
        } else {
            let payer = (player + count - 1) % count
            deltas[payer] -= amount
            deltas[player] += amount
        }
        return NineBallFolkReward(balls: selected, deltas: deltas)
    }

    public var dictionary: [String: Any] {
        [
            "enabled": enabled,
            "points": points,
            "allPay": allPay,
            "opening": opening,
            "rackLimit": rackLimit,
            "target": target,
            "timeLimitMinutes": timeLimitMinutes,
            "timeFinishCurrentRack": timeFinishCurrentRack
        ]
    }

    public var jsonString: String? {
        guard let data = try? JSONSerialization.data(withJSONObject: dictionary, options: [.sortedKeys]) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    public static func decode(jsonString: String?) -> NineBallFolkRules? {
        guard let jsonString, let data = jsonString.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    public static func decode(any value: Any?) -> NineBallFolkRules? {
        if let rules = value as? NineBallFolkRules { return rules }
        if let string = value as? String { return decode(jsonString: string) }
        guard let object = value as? [String: Any],
              let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    private static func normalizedPoints(_ points: [Int]) -> [Int] {
        (0..<9).map { index in
            min(99, max(0, points.indices.contains(index) ? points[index] : 0))
        }
    }
}
