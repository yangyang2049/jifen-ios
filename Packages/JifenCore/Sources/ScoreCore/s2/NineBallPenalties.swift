import Foundation

/// How the black-nine penalty derives its amount. Mirrors HarmonyOS
/// `NinePenaltyRules.link`: follow golden nine, follow normal win, or a fixed value.
public enum NineBallPenaltyLink: String, Codable, CaseIterable, Sendable {
    case nine, win, fixed
}

/// Room/local penalty rules stored on the nine-ball setup and room labels.
/// The JSON shape matches HarmonyOS `NinePenaltyRules`.
public struct NineBallPenaltyRules: Codable, Hashable, Sendable {
    public var enabled: Bool
    public var black: Bool
    public var link: NineBallPenaltyLink
    public var value: Int
    public var receiver: NineBallPenaltyReceiver
    public var blackGold: Bool
    public var blackGoldLink: NineBallPenaltyLink
    public var blackGoldValue: Int
    public var blackGoldReceiver: NineBallPenaltyReceiver

    public func goldAmount(normalWin: Int) -> Int {
        Self.point(blackGoldLink == .fixed ? blackGoldValue : normalWin)
    }

    public func shotReceiver(gold: Bool, count: Int) -> NineBallPenaltyReceiver {
        let seat = gold ? blackGoldReceiver : receiver
        return count == 2 || (seat == .opposite && count != 4) ? .next : seat
    }

    public static let `default` = NineBallPenaltyRules()

    public init(
        enabled: Bool = true,
        black: Bool = true,
        link: NineBallPenaltyLink = .nine,
        value: Int = 4,
        receiver: NineBallPenaltyReceiver = .all,
        blackGold: Bool = true, blackGoldLink: NineBallPenaltyLink = .win,
        blackGoldValue: Int = 4, blackGoldReceiver: NineBallPenaltyReceiver = .next
    ) {
        self.enabled = enabled
        self.black = black
        self.link = link
        self.value = Self.point(value)
        self.blackGold = blackGold
        self.blackGoldLink = blackGoldLink == .fixed ? .fixed : .win
        self.blackGoldValue = Self.point(blackGoldValue)
        self.blackGoldReceiver = blackGoldReceiver
        self.receiver = receiver
    }

    /// 对齐安卓 `resolvedPenaltyRules`：罚分始终启用，历史记录里的关闭态按开启处理。
    public var normalized: Self {
        var copy = self
        copy.enabled = true
        return copy
    }

    /// Black-nine points: follow golden nine, normal win, or the fixed custom value.
    public func blackAmount(goldenNine: Int, normalWin: Int) -> Int {
        let source: Int
        switch link {
        case .nine: source = goldenNine
        case .win: source = normalWin
        case .fixed: source = value
        }
        return (1...99).contains(source) ? source : 1
    }

    private static func point(_ value: Int) -> Int { min(99, max(1, value)) }

    private enum CodingKeys: String, CodingKey {
        case enabled, black, link, value, receiver, blackGold, blackGoldLink, blackGoldValue, blackGoldReceiver
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            enabled: try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true,
            black: try container.decodeIfPresent(Bool.self, forKey: .black) ?? true,
            link: try container.decodeIfPresent(NineBallPenaltyLink.self, forKey: .link) ?? .nine,
            value: try container.decodeIfPresent(Int.self, forKey: .value) ?? 4,
            receiver: try container.decodeIfPresent(NineBallPenaltyReceiver.self, forKey: .receiver) ?? .all,
            blackGold: try container.decodeIfPresent(Bool.self, forKey: .blackGold) ?? true,
            blackGoldLink: try container.decodeIfPresent(NineBallPenaltyLink.self, forKey: .blackGoldLink) ?? .win,
            blackGoldValue: try container.decodeIfPresent(Int.self, forKey: .blackGoldValue) ?? 4,
            blackGoldReceiver: try container.decodeIfPresent(NineBallPenaltyReceiver.self, forKey: .blackGoldReceiver) ?? .next
        )
    }
}

/// A named custom penalty saved on the device and offered in the penalty panel.
public struct NineBallPenaltyItem: Codable, Hashable, Sendable, Identifiable {
    public static let maximumNameLength = 10

    public var name: String
    public var amount: Int
    public var receiver: NineBallPenaltyReceiver
    public var black: Bool?

    public var id: String { name }

    public init(name: String, amount: Int, receiver: NineBallPenaltyReceiver, black: Bool? = nil) {
        self.name = name
        self.amount = amount
        self.receiver = receiver
        self.black = black
    }

    public var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var isValid: Bool {
        let trimmed = trimmedName
        return !trimmed.isEmpty && trimmed.count <= Self.maximumNameLength
            && (1...99).contains(amount)
    }

    /// Replaces the item at `index`, otherwise a same-name item, otherwise appends.
    public static func upsert(_ items: [Self], _ item: Self, at index: Int = -1) -> [Self] {
        var next = items
        let position = index >= 0 && index < next.count ? index : next.firstIndex { $0.name == item.name } ?? -1
        if position < 0 { next.append(item) } else { next[position] = item }
        return next
    }
}

extension NineBallPenaltyRules {
    public var jsonString: String? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func decode(jsonString: String?) -> Self? {
        guard let jsonString, let data = jsonString.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}

/// Filters a saved preset list to entries usable in the current session.
public func nineBallValidPenalties(_ items: [NineBallPenaltyItem], playerCount: Int) -> [NineBallPenaltyItem] {
    items.filter { $0.isValid && ($0.receiver != .opposite || playerCount == 4) }
}

extension NineBallChaseState {
    public func canBlackGold(player: Int, join: Bool) -> Bool {
        guard usesRackRules, !isTournament, (config.penaltyRules ?? .default).blackGold,
              player == (currentShooter ?? breakerPlayer),
              let table = join ? table?.beforeLastPot(player: player) : table else { return false }
        return !(table.opening && table.shots == 0) && table.owners[8] < 0
    }
}
