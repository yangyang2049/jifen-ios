import Foundation

/// 足球射门训练（`football_shooting_training`）状态契约。
///
/// 五种模式：点球 / 任意球 / 禁区内 / 禁区外（固定，两组计数）与自由（四类八格一步计分）。
/// 与投篮训练（`basketball_training`）完全独立：不复用 1/2/3 分字段，不参与投篮训练的手表联动与协作房间。
/// 记录动作 description 使用跨端机器 token（`football_shooting_start` /
/// `football_shooting_<类别>_<made|miss>` / `football_shooting_rate_<n>`），
/// 与鸿蒙 `shared/src/main/ets/scoreboard/footballShootingTrainingTokens.ts` 同口径。

// MARK: - Mode & category

/// 训练模式：四种固定类别 + 自由。
public enum FootballShootingMode: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case penalty
    case freeKick = "free_kick"
    case inside
    case outside
    case free

    public var id: String { rawValue }

    public var isFree: Bool { self == .free }

    /// 固定模式对应的类别；自由模式返回 nil。
    public var fixedCategory: FootballShootingCategory? {
        switch self {
        case .penalty: return .penalty
        case .freeKick: return .freeKick
        case .inside: return .inside
        case .outside: return .outside
        case .free: return nil
        }
    }

    /// 固定模式的射门类别；自由模式以点球作占位（对齐鸿蒙 `currentCategory`）。
    public var currentCategory: FootballShootingCategory {
        fixedCategory ?? .penalty
    }
}

/// 射门类别：四个稳定字面量，跨端记录与投屏状态共用。
public enum FootballShootingCategory: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case penalty
    case freeKick = "free_kick"
    case inside
    case outside

    public var id: String { rawValue }

    /// 固定类别按契约顺序排列：点球 / 任意球 / 禁区内 / 禁区外。
    public static let fixedOrder: [FootballShootingCategory] = [.penalty, .freeKick, .inside, .outside]
}

// MARK: - Shot

public struct FootballShootingShot: Codable, Hashable, Sendable {
    /// 本地历史身份；打包进状态时只保留类别、结果与毫秒时间。
    public let id: UUID?
    public let category: FootballShootingCategory
    public let made: Bool
    public let timestamp: Date

    public init(id: UUID? = nil, category: FootballShootingCategory, made: Bool, timestamp: Date) {
        self.id = id
        self.category = category
        self.made = made
        self.timestamp = timestamp
    }
}

// MARK: - Counts

/// 四类八项计数（进球 / 未进各四类）。
public struct FootballShootingTrainingCounts: Codable, Hashable, Sendable {
    public private(set) var penaltyMade: Int
    public private(set) var penaltyMiss: Int
    public private(set) var freeKickMade: Int
    public private(set) var freeKickMiss: Int
    public private(set) var insideMade: Int
    public private(set) var insideMiss: Int
    public private(set) var outsideMade: Int
    public private(set) var outsideMiss: Int

    public init(
        penaltyMade: Int = 0, penaltyMiss: Int = 0,
        freeKickMade: Int = 0, freeKickMiss: Int = 0,
        insideMade: Int = 0, insideMiss: Int = 0,
        outsideMade: Int = 0, outsideMiss: Int = 0
    ) {
        self.penaltyMade = max(0, penaltyMade)
        self.penaltyMiss = max(0, penaltyMiss)
        self.freeKickMade = max(0, freeKickMade)
        self.freeKickMiss = max(0, freeKickMiss)
        self.insideMade = max(0, insideMade)
        self.insideMiss = max(0, insideMiss)
        self.outsideMade = max(0, outsideMade)
        self.outsideMiss = max(0, outsideMiss)
    }

    public var totalMade: Int { penaltyMade + freeKickMade + insideMade + outsideMade }
    public var totalMiss: Int { penaltyMiss + freeKickMiss + insideMiss + outsideMiss }
    public var totalShots: Int { totalMade + totalMiss }
    /// 总进球率 0-100；无出手时为 0（四舍五入，对齐鸿蒙 `percentage`）。
    public var percentage: Int {
        let total = totalShots
        guard total > 0 else { return 0 }
        return Int((Double(totalMade) * 100 / Double(total)).rounded())
    }

    public func count(category: FootballShootingCategory, made: Bool) -> Int {
        switch (category, made) {
        case (.penalty, true): return penaltyMade
        case (.penalty, false): return penaltyMiss
        case (.freeKick, true): return freeKickMade
        case (.freeKick, false): return freeKickMiss
        case (.inside, true): return insideMade
        case (.inside, false): return insideMiss
        case (.outside, true): return outsideMade
        case (.outside, false): return outsideMiss
        }
    }

    public func categoryShots(_ category: FootballShootingCategory) -> Int {
        count(category: category, made: true) + count(category: category, made: false)
    }

    public func categoryMade(_ category: FootballShootingCategory) -> Int {
        count(category: category, made: true)
    }

    /// 分类进球率 0-100；无出手时为 0。
    public func categoryPercentage(_ category: FootballShootingCategory) -> Int {
        let shots = categoryShots(category)
        guard shots > 0 else { return 0 }
        return Int((Double(categoryMade(category)) * 100 / Double(shots)).rounded())
    }

    public static func build(from shots: [FootballShootingShot], earlier: Self = .init()) -> Self {
        shots.reduce(into: earlier) { $0.add($1) }
    }

    public mutating func add(_ shot: FootballShootingShot) {
        mutate(category: shot.category, made: shot.made, delta: 1)
    }

    /// 返回是否成功调整（结果不能为负）。
    @discardableResult
    public mutating func adjust(category: FootballShootingCategory, made: Bool, delta: Int) -> Bool {
        let current = count(category: category, made: made)
        guard current + delta >= 0 else { return false }
        mutate(category: category, made: made, delta: delta)
        return true
    }

    private mutating func mutate(category: FootballShootingCategory, made: Bool, delta: Int) {
        switch (category, made) {
        case (.penalty, true): penaltyMade += delta
        case (.penalty, false): penaltyMiss += delta
        case (.freeKick, true): freeKickMade += delta
        case (.freeKick, false): freeKickMiss += delta
        case (.inside, true): insideMade += delta
        case (.inside, false): insideMiss += delta
        case (.outside, true): outsideMade += delta
        case (.outside, false): outsideMiss += delta
        }
    }
}

// MARK: - Canonical training state

/// 规范训练状态。每条出手打包进一个 Int64：毫秒时间戳 * 8 +（类别序号 * 2 + 是否进球）。
/// 与投篮训练同一打包思路，便于持久化与快照传输；超出明细上限的早期出手折算进 `earlierCounts`。
public struct FootballShootingTrainingState: Codable, Hashable, Sendable {
    public let mode: FootballShootingMode
    public let startTime: Date
    public let finished: Bool
    public let earlierCounts: FootballShootingTrainingCounts
    private let packedShots: [Int64]

    /// 明细出手上限；超出后最早的出手计入 `earlierCounts`，总数与命中率不回退。
    public static let maxDetailedShots = 4_096

    public init(
        mode: FootballShootingMode,
        startTime: Date = Date(),
        shots: [FootballShootingShot] = [],
        earlierCounts: FootballShootingTrainingCounts = .init(),
        finished: Bool = false
    ) {
        self.mode = mode
        self.startTime = startTime
        self.finished = finished
        var prefix = earlierCounts
        let overflow = max(0, shots.count - Self.maxDetailedShots)
        for shot in shots.prefix(overflow) {
            prefix.add(shot)
        }
        self.earlierCounts = prefix
        packedShots = shots.dropFirst(overflow).map { shot in
            let milliseconds = Int64((shot.timestamp.timeIntervalSince1970 * 1_000).rounded())
            let outcome = Int64(Self.outcomeCode(category: shot.category, made: shot.made))
            return milliseconds * 8 + outcome
        }
    }

    /// 最近保留的明细出手（按记录顺序）。
    public var shots: [FootballShootingShot] {
        packedShots.map { value in
            let outcome = Int(value & 7)
            let category = FootballShootingCategory.allCases[outcome / 2]
            return FootballShootingShot(
                category: category,
                made: outcome % 2 == 1,
                timestamp: Date(timeIntervalSince1970: Double(value >> 3) / 1_000)
            )
        }
    }

    /// 四类八项计数（含已折算进 `earlierCounts` 的早期出手）。
    public var counts: FootballShootingTrainingCounts {
        .build(from: shots, earlier: earlierCounts)
    }

    public var totalShots: Int { counts.totalShots }
    public var totalMade: Int { counts.totalMade }
    public var totalMiss: Int { counts.totalMiss }
    public var percentage: Int { counts.percentage }
    public var isFreeMode: Bool { mode.isFree }
    /// 固定模式下当前类别；自由模式返回点球，仅作占位。
    public var currentCategory: FootballShootingCategory { mode.currentCategory }

    static func outcomeCode(category: FootballShootingCategory, made: Bool) -> Int {
        let index = FootballShootingCategory.allCases.firstIndex(of: category) ?? 0
        return index * 2 + (made ? 1 : 0)
    }
}

// MARK: - Session (full detail, local rules)

/// 本地完整明细会话：保留全部出手 UUID 与时间，供记分页与规则测试使用。
public struct FootballShootingTrainingSession: Codable, Equatable, Sendable {
    public let mode: FootballShootingMode
    public let startTime: Date
    public fileprivate(set) var shots: [FootballShootingShot]
    public let earlierCounts: FootballShootingTrainingCounts
    public fileprivate(set) var finished: Bool

    public init(
        mode: FootballShootingMode,
        startTime: Date,
        shots: [FootballShootingShot] = [],
        earlierCounts: FootballShootingTrainingCounts = .init(),
        finished: Bool = false
    ) {
        self.mode = mode
        self.startTime = startTime
        self.shots = shots
        self.earlierCounts = earlierCounts
        self.finished = finished
    }

    public var counts: FootballShootingTrainingCounts {
        .build(from: shots, earlier: earlierCounts)
    }

    public var totalShots: Int { counts.totalShots }
    public var totalMade: Int { counts.totalMade }
    public var totalMiss: Int { counts.totalMiss }
    public var percentage: Int { counts.percentage }
    public var isFreeMode: Bool { mode.isFree }
    public var currentCategory: FootballShootingCategory { mode.currentCategory }
}

// MARK: - Intents & events

public enum FootballShootingTrainingIntent: Codable, Equatable, Sendable {
    /// 记录一次射门。固定模式只接受当前模式的类别；自由模式接受任意类别。
    case recordShot(category: FootballShootingCategory, made: Bool)
    /// 全局撤销：移除最后一笔出手。
    case undoLastShot
    /// 分区撤销：移除最近一次匹配「类别 + 命中侧」的出手。
    case undoTargeted(category: FootballShootingCategory, made: Bool)
    /// 结束训练并进入统计；无出手时拒绝。
    case finish
    /// 清零重新开始，保留当前模式。
    case reset
}

public enum FootballShootingTrainingEvent: Codable, Equatable, Sendable {
    case shotRecorded(category: FootballShootingCategory, made: Bool, counts: FootballShootingTrainingCounts)
    case shotUndone(category: FootballShootingCategory, made: Bool, counts: FootballShootingTrainingCounts)
    case finished(counts: FootballShootingTrainingCounts)
    case reset
}

// MARK: - Machine tokens (record action descriptions)

public struct FootballShootingShotToken: Equatable, Sendable {
    public let category: FootballShootingCategory
    public let made: Bool

    public init(category: FootballShootingCategory, made: Bool) {
        self.category = category
        self.made = made
    }
}

/// 足球射门训练动作 description 的跨端机器 token。
/// 与投篮训练的 `training_` 前缀完全独立，类别只写 penalty / free_kick / inside / outside 四个稳定字面量。
public enum FootballShootingTokens {
    public static let startToken = "football_shooting_start"
    public static let prefix = "football_shooting_"
    public static let ratePrefix = "football_shooting_rate_"

    public static func shotToken(category: FootballShootingCategory, made: Bool) -> String {
        "\(prefix)\(category.rawValue)_\(made ? "made" : "miss")"
    }

    public static func rateToken(_ percentage: Int) -> String {
        "\(ratePrefix)\(percentage)"
    }

    /// 带 `football_shooting_` 前缀的 description 都不能原样展示给用户。
    public static func isToken(_ description: String?) -> Bool {
        guard let description else { return false }
        return description.hasPrefix(prefix)
    }

    public static func parseShot(_ description: String?) -> FootballShootingShotToken? {
        guard let description, description.hasPrefix(prefix) else { return nil }
        let made = description.hasSuffix("_made")
        guard made || description.hasSuffix("_miss") else { return nil }
        let suffixLength = made ? "_made".count : "_miss".count
        let head = description.dropFirst(prefix.count).dropLast(suffixLength)
        guard let category = FootballShootingCategory(rawValue: String(head)) else { return nil }
        return FootballShootingShotToken(category: category, made: made)
    }

    public static func parseRate(_ description: String?) -> Int? {
        guard let description, description.hasPrefix(ratePrefix) else { return nil }
        let raw = description.dropFirst(ratePrefix.count)
        guard !raw.isEmpty else { return nil }
        return Int(raw)
    }
}

// MARK: - Cast / external display sportState contract

/// 射门训练投屏与云端显示状态的稳定键（对齐鸿蒙 FootballShootingTrainingCloudDisplayState）。
/// team_0 恒为未进、team_1 恒为进球；固定模式只投当前类别两组计数，自由模式投四类八项。
public enum FootballShootingSportState {
    public static let layoutKind = "football_shooting_grid"
    public static let gameType = "football_shooting_training"
    public static let mode = "shootingMode"
    public static let penaltyMade = "shootingPenaltyMade"
    public static let penaltyMiss = "shootingPenaltyMiss"
    public static let freeKickMade = "shootingFreeKickMade"
    public static let freeKickMiss = "shootingFreeKickMiss"
    public static let insideMade = "shootingInsideMade"
    public static let insideMiss = "shootingInsideMiss"
    public static let outsideMade = "shootingOutsideMade"
    public static let outsideMiss = "shootingOutsideMiss"
    public static let resultScoreLevel = "resultScoreLevel"

    public static let allKeys: [String] = [
        mode,
        penaltyMade, penaltyMiss,
        freeKickMade, freeKickMiss,
        insideMade, insideMiss,
        outsideMade, outsideMiss,
        resultScoreLevel
    ]

    /// 从任意键值表读取四类八项计数（缺失键按 0 处理）。
    public static func counts(from lookup: (String) -> Int?) -> FootballShootingTrainingCounts {
        FootballShootingTrainingCounts(
            penaltyMade: lookup(penaltyMade) ?? 0,
            penaltyMiss: lookup(penaltyMiss) ?? 0,
            freeKickMade: lookup(freeKickMade) ?? 0,
            freeKickMiss: lookup(freeKickMiss) ?? 0,
            insideMade: lookup(insideMade) ?? 0,
            insideMiss: lookup(insideMiss) ?? 0,
            outsideMade: lookup(outsideMade) ?? 0,
            outsideMiss: lookup(outsideMiss) ?? 0
        )
    }
}