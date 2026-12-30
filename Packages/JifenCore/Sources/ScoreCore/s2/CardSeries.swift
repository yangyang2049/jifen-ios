import Foundation

/// One completed or open round inside a card-game series. `from`/`to` are
/// half-open indexes into the original action timeline so every event belongs
/// to exactly one round, matching HarmonyOS `helpers/cardSeries.ts`.
public enum CardSeriesSide: String, Codable, Equatable, Hashable, Sendable {
    case team1 = "TEAM1"
    case team2 = "TEAM2"

    public var opposite: Self { self == .team1 ? .team2 : .team1 }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self).uppercased()
        switch raw {
        case "TEAM1", "TEAM_0", "LEFT", "RED": self = .team1
        case "TEAM2", "TEAM_1", "RIGHT", "BLUE": self = .team2
        default:
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown card series side")
        }
    }
}

public enum CardSeriesOutcome: String, Codable, Equatable, Sendable {
    case pass, agreed, partial
}

public struct CardRound: Codable, Equatable, Sendable {
    public static let endReasonTripleALose = "triple_a_lose"

    public var from: Int
    public var to: Int
    public var left: Int
    public var right: Int
    public var hands: Int
    public var outcome: CardSeriesOutcome
    public var winner: CardSeriesSide?
    public var endReason: String?

    private enum CodingKeys: String, CodingKey {
        case from, to, left, right, hands, outcome, winner, endReason
    }

    public init(
        from: Int, to: Int, left: Int, right: Int, hands: Int,
        outcome: CardSeriesOutcome, winner: CardSeriesSide? = nil,
        endReason: String? = nil
    ) {
        self.from = from
        self.to = to
        self.left = left
        self.right = right
        self.hands = hands
        self.outcome = outcome
        self.winner = winner
        self.endReason = endReason
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            from: try container.decodeIfPresent(Int.self, forKey: .from) ?? 1,
            to: try container.decodeIfPresent(Int.self, forKey: .to) ?? 1,
            left: try container.decodeIfPresent(Int.self, forKey: .left) ?? 0,
            right: try container.decodeIfPresent(Int.self, forKey: .right) ?? 0,
            hands: try container.decodeIfPresent(Int.self, forKey: .hands) ?? 0,
            outcome: try container.decodeIfPresent(CardSeriesOutcome.self, forKey: .outcome) ?? .partial,
            winner: try container.decodeIfPresent(CardSeriesSide.self, forKey: .winner),
            endReason: try container.decodeIfPresent(String.self, forKey: .endReason)
        )
    }

    public var isTripleALose: Bool {
        endReason == Self.endReasonTripleALose
    }

    /// 三 A 不过判负时败方固定展示 A3；其余返回 nil，由调用方沿用级牌文案。
    public func tripleALoseLabel(for side: CardSeriesSide) -> String? {
        guard isTripleALose, let winner, winner.opposite == side else { return nil }
        return "A3"
    }
}

public struct CardSeriesWins: Codable, Equatable, Sendable {
    public var left: Int
    public var right: Int
    public var winner: CardSeriesSide?

    public init(left: Int = 0, right: Int = 0, winner: CardSeriesSide? = nil) {
        self.left = left
        self.right = right
        self.winner = winner
    }
}

public enum CardSeriesRules {
    public static func wins(_ rounds: [CardRound] = []) -> CardSeriesWins {
        var left = 0
        var right = 0
        for round in rounds {
            if round.winner == .team1 { left += 1 }
            if round.winner == .team2 { right += 1 }
        }
        let winner: CardSeriesSide? = left == right ? nil : (left > right ? .team1 : .team2)
        return .init(left: left, right: right, winner: winner)
    }

    public static func roundStart(_ completed: [CardRound]) -> Int {
        completed.last?.to ?? 1
    }

    public static func rounds(
        completed: [CardRound],
        from: Int,
        actionCount: Int,
        lastActionIsGameEnd: Bool,
        hands: Int,
        played: Bool,
        left: Int,
        right: Int,
        passed: CardSeriesSide?,
        award: Bool,
        endReason: String? = nil
    ) -> [CardRound] {
        var to = max(0, actionCount)
        if to > 0, lastActionIsGameEnd { to -= 1 }
        if !played, passed == nil { return completed }
        let winner = passed ?? (award && left != right ? (left > right ? .team1 : .team2) : nil)
        let outcome: CardSeriesOutcome = passed != nil ? .pass : (winner != nil ? .agreed : .partial)
        let current = CardRound(
            from: from, to: to, left: left, right: right, hands: max(0, hands),
            outcome: outcome, winner: winner, endReason: passed != nil ? endReason : nil
        )
        return completed + [current]
    }

    /// Draft snapshots include the open round for auto-archive. Its actions
    /// still belong to the live board when the user resumes.
    public static func completedRounds(_ rounds: [CardRound]?, pending: CardSeriesSide?) -> [CardRound] {
        guard let rounds, !rounds.isEmpty else { return [] }
        if pending != nil || rounds.last?.outcome == .partial {
            return Array(rounds.dropLast())
        }
        return rounds
    }

    public static func seriesScore(_ rounds: [CardRound]?) -> [String]? {
        guard let rounds, rounds.count >= 2 else { return nil }
        let wins = wins(rounds)
        guard wins.left + wins.right > 0 else { return nil }
        return [String(wins.left), String(wins.right)]
    }
}
