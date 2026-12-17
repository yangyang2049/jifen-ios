import Foundation

/// Per-shot action recorded in folk 4/6/9-ball shot mode. Raw values match
/// HarmonyOS `NineShotKind` / `ChaseEventKind`.
public enum NineBallShotKind: String, Codable, CaseIterable, Hashable, Sendable {
    case pot, miss, correct
    case bigGold = "big_gold"
    case goldenNine = "golden_nine"
    case smallGold = "small_gold"
    case normalWin = "normal_win"
    case foul, handoff

    public var isWin: Bool {
        self == .bigGold || self == .goldenNine || self == .smallGold || self == .normalWin
    }
}

public struct NineBallShot: Codable, Equatable, Sendable {
    public var rack: Int
    /// 1-based shot number; 0 for a correction without a shot.
    public var index: Int
    public var player: Int
    public var kind: NineBallShotKind
    public var balls: [Int]
    public var penaltyName: String?
    public var origin: Int?
    public var to: Int?

    public init(
        rack: Int, index: Int, player: Int, kind: NineBallShotKind, balls: [Int],
        penaltyName: String? = nil, origin: Int? = nil, to: Int? = nil
    ) {
        self.rack = rack
        self.index = index
        self.player = player
        self.kind = kind
        self.balls = balls
        self.penaltyName = penaltyName
        self.origin = origin
        self.to = to
    }

    /// Reads a shot embedded in a detailed action `operationPayload` under `chaseShot`.
    public static func decode(fromPayload payload: String?) -> Self? {
        guard let payload, let data = payload.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = object["chaseShot"] else { return nil }
        guard let shotData = try? JSONSerialization.data(withJSONObject: raw) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: shotData)
    }
}

public struct NineBallTable: Equatable, Sendable {
    public var rack: Int
    public var breaker: Int
    public var turn: Int
    public var shots: Int
    public var numbers: [Int]
    public var pocketed: [Int]
    public var opening: Bool
    public var small: Bool
    public var last: NineBallShot?

    public init(rack: Int, breaker: Int, turn: Int, shots: Int, numbers: [Int], pocketed: [Int], opening: Bool, small: Bool, last: NineBallShot? = nil) {
        self.rack = rack
        self.breaker = breaker
        self.turn = turn
        self.shots = shots
        self.numbers = numbers
        self.pocketed = pocketed
        self.opening = opening
        self.small = small
        self.last = last
    }
}

public enum NineBallShotRules {
    /// 4-ball: 1–3 + 9; 6-ball: 1–5 + 9; 9-ball: 1–8 + 9.
    public static func numbers(size: Int) -> [Int] {
        guard size == 4 || size == 6 || size == 9 else { return [] }
        return Array(1..<size) + [9]
    }

    public static func normalizedSize(_ size: Int?) -> Int? {
        guard let size, numbers(size: size).isEmpty == false else { return nil }
        return size
    }

    public static func table(
        shots: [NineBallShot], size: Int, rack: Int, breaker: Int, omitLast: Bool = false
    ) -> NineBallTable {
        var table = NineBallTable(
            rack: rack, breaker: breaker, turn: breaker, shots: 0,
            numbers: numbers(size: size), pocketed: [], opening: true, small: false
        )
        let end = shots.count - (omitLast ? 1 : 0)
        guard end > 0 else { return table }
        for index in 0..<min(end, shots.count) {
            let shot = shots[index]
            guard shot.rack == rack else { continue }
            table.shots = max(table.shots, shot.index)
            table.pocketed.append(contentsOf: shot.balls)
            if let to = shot.to {
                table.turn = to
                if shot.kind == .correct {
                    if table.shots == 0 { table.breaker = to }
                } else {
                    table.opening = false
                    table.small = table.shots > 0 && !table.pocketed.contains(1) && !table.pocketed.contains(9)
                }
            }
            if index == end - 1 { table.last = shot }
        }
        return table
    }

    /// Returns the rack number of the just-completed rack that is waiting for
    /// the player to advance, undo or finish the match. Mirrors Android
    /// `completedNineRack` / HarmonyOS `isAwaitingNextShotRack`: the score
    /// engine has already opened the next rack, so the last shot belongs to
    /// `roundNumber - 1` and must be a 9-ball settlement.
    public static func completedRack(shots: [NineBallShot], roundNumber: Int) -> Int? {
        guard let last = shots.last, last.rack == roundNumber - 1 else { return nil }
        let settled = last.balls.contains(9) || (last.balls.isEmpty && last.kind.isWin)
        return settled ? last.rack : nil
    }

    public static func canJoin(_ table: NineBallTable) -> Bool {
        table.last?.kind == .pot && table.last?.player == table.turn
    }

    /// Suggests the first ball to hit; does not restrict which balls are potted.
    public static func firstTarget(_ table: NineBallTable) -> Int {
        table.numbers.first { !table.pocketed.contains($0) } ?? 9
    }

    public static func origin(_ table: NineBallTable) -> Int? {
        if table.opening && table.shots == 0 { return nil }
        let target = firstTarget(table)
        return target == 9 ? nil : target
    }

    public static func win(_ table: NineBallTable, balls: [Int]) -> NineBallShotKind {
        guard balls.contains(9) else { return .normalWin }
        if table.opening && table.shots == 0 { return .goldenNine }
        if table.numbers.contains(where: { !table.pocketed.contains($0) && !balls.contains($0) }) {
            return .normalWin
        }
        if table.opening { return .bigGold }
        return table.small ? .smallGold : .normalWin
    }

    public static func shot(
        _ table: NineBallTable, kind: NineBallShotKind, balls: [Int], to: Int? = nil
    ) -> NineBallShot? {
        let potted = kind == .foul ? balls.filter { $0 != 9 } : balls
        var seen = Set<Int>()
        for ball in potted {
            guard table.numbers.contains(ball), !table.pocketed.contains(ball), seen.insert(ball).inserted else {
                return nil
            }
        }
        if kind == .pot && (potted.isEmpty || potted.contains(9)) { return nil }
        let isShot = !potted.isEmpty || kind == .miss || kind == .foul
        return NineBallShot(
            rack: table.rack,
            index: isShot ? table.shots + 1 : 0,
            player: table.turn,
            kind: kind,
            balls: potted.sorted(),
            origin: potted.contains(9) ? origin(table) : nil,
            to: to
        )
    }
}
