import Foundation

public enum MahjongContract {
    public static let version: Int = 3
    public static let minPlayerCount: Int = 3
    public static let maxPlayerCount: Int = 4
    public static let defaultPlayerCount: Int = 4
    public static let maxFanTier: Int = 30
    public static let maxScore: Int = Int(Int32.max)
    public static let minScore: Int = Int(Int32.min)
}

public enum MahjongRuleset: String, Codable, CaseIterable, Equatable, Sendable {
    case generic = "generic"
    case sichuanBloodBattle = "sichuan_blood_battle"
}

public enum MahjongFanModel: String, Codable, CaseIterable, Equatable, Sendable {
    case exponential = "exponential"
    case additive = "additive"
    case multiplicative = "multiplicative"
}

public enum MahjongCapMode: String, Codable, CaseIterable, Equatable, Sendable {
    case none = "none"
    case fan = "fan"
    case multiplier = "multiplier"
}

public struct MahjongCapConfig: Codable, Equatable, Sendable {
    public var mode: MahjongCapMode
    public var value: Int

    public init(mode: MahjongCapMode = .none, value: Int = 0) {
        self.mode = mode
        self.value = value
    }
}

public enum MahjongMatchLength: String, Codable, CaseIterable, Equatable, Sendable {
    case free = "free"
    case eastOnly = "east_only"
    case hanchan = "hanchan"
    case custom = "custom"
}

public enum MahjongDealerRule: String, Codable, CaseIterable, Equatable, Sendable {
    case firstWin = "first_win"
    case rotateEachHand = "rotate_each_hand"
    case dealerWinOrDrawStays = "dealer_win_or_draw_stays"
}

public enum MahjongSelfMode: String, Codable, CaseIterable, Equatable, Sendable {
    case plain = "plain"
    case base = "base"
    case fan = "fan"
}

public enum MahjongKongMode: String, Codable, CaseIterable, Equatable, Sendable {
    case none = "none"
    case fixed = "fixed"
    case fan = "fan"
}

public enum MahjongWinKind: String, Codable, CaseIterable, Equatable, Sendable {
    case normal = "normal"
    case rob = "rob"
    case after = "after"
    case flower = "flower"
}

public enum MahjongActionType: String, Codable, CaseIterable, Equatable, Sendable {
    case selfDraw = "self_draw"
    case discardWin = "discard_win"
    case kong = "kong"
    case draw = "draw"
    case notenPenalty = "noten_penalty"
    case flowerPigPenalty = "flower_pig_penalty"
    case kongRefund = "kong_refund"
    case transfer = "transfer"
    case adjustment = "adjustment"
    case seatChange = "seat_change"
}

public enum MahjongKongKind: String, Codable, CaseIterable, Equatable, Sendable {
    case exposed = "exposed"
    case added = "added"
    case concealed = "concealed"
}

public enum MahjongPaymentMode: String, Codable, CaseIterable, Equatable, Sendable {
    case onePayer = "one_payer"
    case allOpponents = "all_opponents"
}

public enum MahjongSeatWind: String, Codable, CaseIterable, Equatable, Sendable {
    case east = "east"
    case south = "south"
    case west = "west"
    case north = "north"

    public static let allFour: [MahjongSeatWind] = [.east, .south, .west, .north]
}

public struct MahjongTableOptions: Codable, Equatable, Sendable {
    public var stayOnDraw: Bool
    public var selfMode: MahjongSelfMode
    public var kongMode: MahjongKongMode
    /// 杠分倍率或加番配置，固定 3 项：[明/直杠, 补杠, 暗杠]
    public var kongs: [Int]
    /// 空串表示彩色模式，否则为纯色十六进制（如 "#16191D"）
    public var color: String

    public init(
        stayOnDraw: Bool = true,
        selfMode: MahjongSelfMode = .plain,
        kongMode: MahjongKongMode = .fixed,
        kongs: [Int] = [2, 1, 2],
        color: String = ""
    ) {
        self.stayOnDraw = stayOnDraw
        self.selfMode = selfMode
        self.kongMode = kongMode
        self.kongs = kongs
        self.color = color
    }
}

public struct MahjongCapabilities: Equatable, Sendable {
    public let continueAfterWin: Bool
    public let notenPenalty: Bool
    public let flowerPig: Bool
    public let kongRefund: Bool
    public let fixedKongScoring: Bool
    public let voidSuitMode: Bool
    public let fanModelConfigurable: Bool
    public let capConfigurable: Bool
    public let dealerMultiplierConfigurable: Bool
    public let selfDrawOnlyConfigurable: Bool
    public let minFanConfigurable: Bool
    public let multiWinnerConfigurable: Bool
}

public struct MahjongSetupResult: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var ruleset: MahjongRuleset
    public var playerCount: Int
    public var playerNames: [String]
    public var seatWinds: [MahjongSeatWind]
    public var fanModel: MahjongFanModel
    public var cap: MahjongCapConfig
    public var startScore: Int
    public var baseScore: Int
    public var initialDealerIndex: Int
    public var dealerRule: MahjongDealerRule
    public var matchLength: MahjongMatchLength
    public var customRounds: Int?
    public var minFanToWin: Int
    public var selfDrawOnly: Bool
    public var allowMultiWinner: Bool
    public var dealerMultiplierEnabled: Bool
    public var dealerMultiplierFactor: Int
    public var tableOptions: MahjongTableOptions

    public init(
        schemaVersion: Int = MahjongContract.version,
        ruleset: MahjongRuleset = .generic,
        playerCount: Int = MahjongContract.defaultPlayerCount,
        playerNames: [String] = [],
        seatWinds: [MahjongSeatWind] = MahjongSeatWind.allFour,
        fanModel: MahjongFanModel = .exponential,
        cap: MahjongCapConfig = MahjongCapConfig(mode: .none, value: 0),
        startScore: Int = 0,
        baseScore: Int = 1,
        initialDealerIndex: Int = 0,
        dealerRule: MahjongDealerRule = .dealerWinOrDrawStays,
        matchLength: MahjongMatchLength = .free,
        customRounds: Int? = nil,
        minFanToWin: Int = 0,
        selfDrawOnly: Bool = false,
        allowMultiWinner: Bool = true,
        dealerMultiplierEnabled: Bool = false,
        dealerMultiplierFactor: Int = 2,
        tableOptions: MahjongTableOptions = MahjongTableOptions()
    ) {
        self.schemaVersion = schemaVersion
        self.ruleset = ruleset
        self.playerCount = playerCount
        self.playerNames = playerNames
        self.seatWinds = seatWinds
        self.fanModel = fanModel
        self.cap = cap
        self.startScore = startScore
        self.baseScore = baseScore
        self.initialDealerIndex = initialDealerIndex
        self.dealerRule = dealerRule
        self.matchLength = matchLength
        self.customRounds = customRounds
        self.minFanToWin = minFanToWin
        self.selfDrawOnly = selfDrawOnly
        self.allowMultiWinner = allowMultiWinner
        self.dealerMultiplierEnabled = dealerMultiplierEnabled
        self.dealerMultiplierFactor = dealerMultiplierFactor
        self.tableOptions = tableOptions
    }
}

public struct MahjongSeatAssignment: Codable, Equatable, Sendable {
    public var seatIndex: Int
    public var name: String

    public init(seatIndex: Int, name: String) {
        self.seatIndex = seatIndex
        self.name = name
    }
}

/// 单次胡牌的番数来源拆分：`factor`/`winnerFactors` 仍保存最终总番，供旧版回退与校验。
public struct MahjongWinFanBreakdown: Codable, Equatable, Sendable {
    public var winnerIndex: Int
    public var baseFactor: Int
    public var kongFactor: Int
    public var kongEntryIds: [String]

    public init(winnerIndex: Int, baseFactor: Int, kongFactor: Int, kongEntryIds: [String] = []) {
        self.winnerIndex = winnerIndex
        self.baseFactor = baseFactor
        self.kongFactor = kongFactor
        self.kongEntryIds = kongEntryIds
    }
}

public struct MahjongLedgerEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var timestamp: Int64
    public var schemaVersion: Int
    public var actionType: MahjongActionType
    public var handNumber: Int
    public var roundOrdinal: Int
    public var dealerIndex: Int
    public var dealerStreak: Int
    public var winnerIndexes: [Int]
    public var payerIndexes: [Int]
    public var kongKind: MahjongKongKind?
    public var paymentMode: MahjongPaymentMode?
    public var baseScore: Int
    public var factor: Int
    public var winnerFactors: [Int]?
    public var capUsed: MahjongCapConfig?
    public var fanModelUsed: MahjongFanModel?
    public var resolvedAmount: Int
    public var deltas: [Int]
    public var scoresAfter: [Int]
    public var zeroSum: Bool
    public var completesHand: Bool
    public var winKind: MahjongWinKind?
    public var sourceIndex: Int?
    public var linkedKongIds: [String]?
    public var refundEntryIds: [String]?
    public var seatAssignment: MahjongSeatAssignment?
    public var note: String
    /// 本次杠实际记下的胡牌附加番；旧记录缺省按 0 处理，不用当前桌规回算。
    public var kongFanAwarded: Int?
    /// 本次胡牌的番数来源拆分（基础番 + 杠番），旧记录缺省。
    public var winFanBreakdowns: [MahjongWinFanBreakdown]?

    public init(
        id: String,
        timestamp: Int64,
        schemaVersion: Int = MahjongContract.version,
        actionType: MahjongActionType,
        handNumber: Int,
        roundOrdinal: Int,
        dealerIndex: Int,
        dealerStreak: Int,
        winnerIndexes: [Int] = [],
        payerIndexes: [Int] = [],
        kongKind: MahjongKongKind? = nil,
        paymentMode: MahjongPaymentMode? = nil,
        baseScore: Int,
        factor: Int = 0,
        winnerFactors: [Int]? = nil,
        capUsed: MahjongCapConfig? = nil,
        fanModelUsed: MahjongFanModel? = nil,
        resolvedAmount: Int = 0,
        deltas: [Int],
        scoresAfter: [Int],
        zeroSum: Bool = true,
        completesHand: Bool = false,
        winKind: MahjongWinKind? = nil,
        sourceIndex: Int? = nil,
        linkedKongIds: [String]? = nil,
        refundEntryIds: [String]? = nil,
        seatAssignment: MahjongSeatAssignment? = nil,
        note: String = "",
        kongFanAwarded: Int? = nil,
        winFanBreakdowns: [MahjongWinFanBreakdown]? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.schemaVersion = schemaVersion
        self.actionType = actionType
        self.handNumber = handNumber
        self.roundOrdinal = roundOrdinal
        self.dealerIndex = dealerIndex
        self.dealerStreak = dealerStreak
        self.winnerIndexes = winnerIndexes
        self.payerIndexes = payerIndexes
        self.kongKind = kongKind
        self.paymentMode = paymentMode
        self.baseScore = baseScore
        self.factor = factor
        self.winnerFactors = winnerFactors
        self.capUsed = capUsed
        self.fanModelUsed = fanModelUsed
        self.resolvedAmount = resolvedAmount
        self.deltas = deltas
        self.scoresAfter = scoresAfter
        self.zeroSum = zeroSum
        self.completesHand = completesHand
        self.winKind = winKind
        self.sourceIndex = sourceIndex
        self.linkedKongIds = linkedKongIds
        self.refundEntryIds = refundEntryIds
        self.seatAssignment = seatAssignment
        self.note = note
        self.kongFanAwarded = kongFanAwarded
        self.winFanBreakdowns = winFanBreakdowns
    }
}

public struct MahjongSessionState: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var setup: MahjongSetupResult
    public var initialPlayerNames: [String]
    public var scores: [Int]
    public var handNumber: Int
    public var roundOrdinal: Int
    public var dealerIndex: Int
    public var dealerStreak: Int
    public var currentHandWinnerIndexes: [Int]
    public var ledger: [MahjongLedgerEntry]
    public var lastDeltas: [Int]
    public var roundLimitReached: Bool
    public var roundLimitAcknowledged: Bool
    public var finished: Bool

    public init(
        schemaVersion: Int = MahjongContract.version,
        setup: MahjongSetupResult,
        initialPlayerNames: [String],
        scores: [Int],
        handNumber: Int = 1,
        roundOrdinal: Int = 0,
        dealerIndex: Int = 0,
        dealerStreak: Int = 0,
        currentHandWinnerIndexes: [Int] = [],
        ledger: [MahjongLedgerEntry] = [],
        lastDeltas: [Int],
        roundLimitReached: Bool = false,
        roundLimitAcknowledged: Bool = false,
        finished: Bool = false
    ) {
        self.schemaVersion = schemaVersion
        self.setup = setup
        self.initialPlayerNames = initialPlayerNames
        self.scores = scores
        self.handNumber = handNumber
        self.roundOrdinal = roundOrdinal
        self.dealerIndex = dealerIndex
        self.dealerStreak = dealerStreak
        self.currentHandWinnerIndexes = currentHandWinnerIndexes
        self.ledger = ledger
        self.lastDeltas = lastDeltas
        self.roundLimitReached = roundLimitReached
        self.roundLimitAcknowledged = roundLimitAcknowledged
        self.finished = finished
    }
}

public struct MahjongDraftState: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var setup: MahjongSetupResult
    public var session: MahjongSessionState
    public var updatedAtEpochMs: Int64

    public init(
        schemaVersion: Int = MahjongContract.version,
        setup: MahjongSetupResult,
        session: MahjongSessionState,
        updatedAtEpochMs: Int64
    ) {
        self.schemaVersion = schemaVersion
        self.setup = setup
        self.session = session
        self.updatedAtEpochMs = updatedAtEpochMs
    }
}

// MARK: - Helpers & Pure Functions

public func clampMahjongPlayerCount(_ count: Int?) -> Int {
    guard let count else { return MahjongContract.defaultPlayerCount }
    return min(MahjongContract.maxPlayerCount, max(MahjongContract.minPlayerCount, count))
}

public func mahjongSeatIndexes(_ playerCount: Int) -> [Int] {
    Array(0..<clampMahjongPlayerCount(playerCount))
}

public func mahjongCapabilities(_ ruleset: MahjongRuleset) -> MahjongCapabilities {
    let blood = ruleset == .sichuanBloodBattle
    return MahjongCapabilities(
        continueAfterWin: blood,
        notenPenalty: blood,
        flowerPig: blood,
        kongRefund: blood,
        fixedKongScoring: blood,
        voidSuitMode: blood,
        fanModelConfigurable: !blood,
        capConfigurable: true,
        dealerMultiplierConfigurable: !blood,
        selfDrawOnlyConfigurable: !blood,
        minFanConfigurable: !blood,
        multiWinnerConfigurable: !blood
    )
}

public func defaultMahjongKongs(sichuan: Bool, mode: MahjongKongMode = .fixed) -> [Int] {
    if mode == .none { return [0, 0, 0] }
    if sichuan || mode == .fan { return [1, 1, 2] }
    return [2, 1, 2]
}

public func mahjongTableOptions(sichuan: Bool, raw: MahjongTableOptions?) -> MahjongTableOptions {
    let kongMode = raw?.kongMode ?? .fixed
    let fallbackKongs = defaultMahjongKongs(sichuan: sichuan, mode: kongMode)
    let kongs: [Int]
    if let rawKongs = raw?.kongs, rawKongs.count == 3 {
        kongs = rawKongs.map { min(1000, max(0, $0)) }
    } else {
        kongs = fallbackKongs
    }
    let selfMode = raw?.selfMode ?? (sichuan ? .base : .plain)
    let stayOnDraw = raw?.stayOnDraw ?? true
    let color = (raw?.color ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return MahjongTableOptions(
        stayOnDraw: stayOnDraw,
        selfMode: selfMode,
        kongMode: kongMode,
        kongs: kongs,
        color: color
    )
}

public func mahjongSeatWinds(dealerIndex: Int, playerCount: Int = 4) -> [MahjongSeatWind] {
    let count = clampMahjongPlayerCount(playerCount)
    let safeDealer = ((dealerIndex % count) + count) % count
    return (0..<count).map { seat in
        let offset = (seat - safeDealer + count) % count
        return MahjongSeatWind.allFour[offset % MahjongSeatWind.allFour.count]
    }
}

public func defaultMahjongSeatNames(playerCount: Int = 4, localized: [String]? = nil) -> [String] {
    let fallback = localized ?? ["东", "南", "西", "北"]
    let count = clampMahjongPlayerCount(playerCount)
    return (0..<count).map { index in
        index < fallback.count ? fallback[index] : "玩家\(index + 1)"
    }
}

/// 单机与房间共用的玩法默认值（对齐鸿蒙 `createMahjongTableSetup` / 安卓同名逻辑）：
/// 血战到底单机默认底分 2、首胡坐庄；房间仅支持连庄或轮庄，血战房间默认轮庄且流局不连庄、自摸按原番数结算。
public func createMahjongTableSetup(
    ruleset: MahjongRuleset,
    room: Bool = false,
    seatNames: [String]? = nil
) -> MahjongSetupResult {
    let sichuan = ruleset == .sichuanBloodBattle
    var tableOptions = mahjongTableOptions(sichuan: sichuan, raw: nil)
    if room {
        tableOptions.stayOnDraw = !sichuan
        tableOptions.selfMode = .plain
    }
    return normalizeMahjongSetup(
        MahjongSetupResult(
            schemaVersion: MahjongContract.version,
            ruleset: ruleset,
            playerCount: 4,
            playerNames: defaultMahjongSeatNames(playerCount: 4, localized: seatNames),
            seatWinds: mahjongSeatWinds(dealerIndex: 0, playerCount: 4),
            fanModel: .exponential,
            cap: sichuan ? MahjongCapConfig(mode: .fan, value: 3) : MahjongCapConfig(mode: .none, value: 0),
            startScore: 0,
            baseScore: sichuan ? 2 : 1,
            initialDealerIndex: 0,
            dealerRule: sichuan ? (room ? .rotateEachHand : .firstWin) : .dealerWinOrDrawStays,
            matchLength: .free,
            customRounds: nil,
            minFanToWin: 0,
            selfDrawOnly: false,
            allowMultiWinner: true,
            dealerMultiplierEnabled: false,
            dealerMultiplierFactor: 2,
            tableOptions: tableOptions
        ),
        defaultSeatNames: seatNames
    )
}

public func createDefaultMahjongSetup(
    ruleset: MahjongRuleset = .generic,
    seatNames: [String]? = nil
) -> MahjongSetupResult {
    createMahjongTableSetup(ruleset: ruleset, room: false, seatNames: seatNames)
}

public func normalizeMahjongSetup(
    _ raw: MahjongSetupResult,
    defaultSeatNames: [String]? = nil
) -> MahjongSetupResult {
    let ruleset = raw.ruleset
    let sichuan = ruleset == .sichuanBloodBattle
    let playerCount = clampMahjongPlayerCount(raw.playerCount)
    let fallbackNames = defaultMahjongSeatNames(playerCount: playerCount, localized: defaultSeatNames)
    let playerNames: [String] = (0..<playerCount).map { index in
        if index < raw.playerNames.count {
            let trimmed = raw.playerNames[index].trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return fallbackNames[index]
    }
    let initialDealer = min(playerCount - 1, max(0, raw.initialDealerIndex))
    let baseScore = min(MahjongContract.maxScore, max(1, raw.baseScore))
    let startScore = min(MahjongContract.maxScore, max(0, raw.startScore))
    let fanModel: MahjongFanModel = sichuan ? .exponential : raw.fanModel
    let cap: MahjongCapConfig = {
        let clampedVal = min(MahjongContract.maxFanTier, max(0, raw.cap.value))
        switch raw.cap.mode {
        case .none:
            return sichuan ? MahjongCapConfig(mode: .fan, value: 3) : MahjongCapConfig(mode: .none, value: 0)
        case .fan:
            return MahjongCapConfig(mode: .fan, value: clampedVal)
        case .multiplier:
            return MahjongCapConfig(mode: .multiplier, value: max(1, raw.cap.value))
        }
    }()
    let dealerRule: MahjongDealerRule = {
        if sichuan {
            return raw.dealerRule == .rotateEachHand ? .rotateEachHand : (raw.dealerRule == .dealerWinOrDrawStays ? .dealerWinOrDrawStays : .firstWin)
        }
        return raw.dealerRule == .rotateEachHand ? .rotateEachHand : .dealerWinOrDrawStays
    }()
    let matchLength: MahjongMatchLength = sichuan ? .free : raw.matchLength
    let customRounds: Int? = matchLength == .custom ? min(16, max(1, raw.customRounds ?? 4)) : nil
    let minFan = sichuan ? 0 : min(MahjongContract.maxFanTier, max(0, raw.minFanToWin))
    let selfDrawOnly = sichuan ? false : raw.selfDrawOnly
    let allowMultiWinner = sichuan ? true : raw.allowMultiWinner
    let dealerMultEnabled = sichuan ? false : raw.dealerMultiplierEnabled
    let dealerMultFactor = min(10, max(2, raw.dealerMultiplierFactor))
    let options = mahjongTableOptions(sichuan: sichuan, raw: raw.tableOptions)
    return MahjongSetupResult(
        schemaVersion: MahjongContract.version,
        ruleset: ruleset,
        playerCount: playerCount,
        playerNames: playerNames,
        seatWinds: mahjongSeatWinds(dealerIndex: initialDealer, playerCount: playerCount),
        fanModel: fanModel,
        cap: cap,
        startScore: startScore,
        baseScore: baseScore,
        initialDealerIndex: initialDealer,
        dealerRule: dealerRule,
        matchLength: matchLength,
        customRounds: customRounds,
        minFanToWin: minFan,
        selfDrawOnly: selfDrawOnly,
        allowMultiWinner: allowMultiWinner,
        dealerMultiplierEnabled: dealerMultEnabled,
        dealerMultiplierFactor: dealerMultFactor,
        tableOptions: options
    )
}

public func createMahjongSession(_ setup: MahjongSetupResult) -> MahjongSessionState {
    let normalized = normalizeMahjongSetup(setup)
    let count = normalized.playerCount
    return MahjongSessionState(
        schemaVersion: MahjongContract.version,
        setup: normalized,
        initialPlayerNames: normalized.playerNames,
        scores: Array(repeating: normalized.startScore, count: count),
        handNumber: 1,
        roundOrdinal: 0,
        dealerIndex: normalized.initialDealerIndex,
        dealerStreak: 0,
        currentHandWinnerIndexes: [],
        ledger: [],
        lastDeltas: Array(repeating: 0, count: count),
        roundLimitReached: false,
        roundLimitAcknowledged: false,
        finished: false
    )
}

public func mahjongRoundLimit(_ setup: MahjongSetupResult) -> Int? {
    let count = clampMahjongPlayerCount(setup.playerCount)
    switch setup.matchLength {
    case .free: return nil
    case .eastOnly: return count
    case .hanchan: return count * 2
    case .custom:
        let rounds = min(16, max(1, setup.customRounds ?? 4))
        return count * rounds
    }
}

public func mahjongCapTier(_ setup: MahjongSetupResult) -> Int? {
    switch setup.cap.mode {
    case .none: return nil
    case .fan: return min(MahjongContract.maxFanTier, max(0, setup.cap.value))
    case .multiplier: return nil
    }
}

/// Computes fan weight (multiplier relative to baseScore); returns nil on overflow or invalid input.
public func mahjongFanWeight(_ fanModel: MahjongFanModel, factor: Int, cap: MahjongCapConfig) -> Int? {
    guard factor >= 0, factor <= MahjongContract.maxFanTier else { return nil }
    let effectiveFactor: Int = {
        if cap.mode == .fan {
            return min(factor, max(0, cap.value))
        }
        return factor
    }()
    var weight: Int
    switch fanModel {
    case .exponential:
        // 2^effectiveFactor; effectiveFactor <= 30 fits safely in Int32 (2^30 = 1_073_741_824)
        weight = 1 << effectiveFactor
    case .additive:
        // 累加番与倍数组合一致：0 档按 1 倍底分计（底 × max(1, n)），对齐鸿蒙/安卓。
        weight = max(1, effectiveFactor)
    case .multiplicative:
        weight = max(1, effectiveFactor)
    }
    if cap.mode == .multiplier, cap.value > 0 {
        weight = min(weight, cap.value)
    }
    guard weight >= 0, weight <= MahjongContract.maxScore else { return nil }
    return weight
}

public func resolveMahjongCapScore(_ setup: MahjongSetupResult) -> Int? {
    guard setup.cap.mode != .none else { return nil }
    let tier = setup.cap.mode == .fan ? max(0, setup.cap.value) : MahjongContract.maxFanTier
    guard let weight = mahjongFanWeight(setup.fanModel, factor: tier, cap: setup.cap) else { return nil }
    let (amount, overflow) = setup.baseScore.multipliedReportingOverflow(by: weight)
    guard !overflow, amount <= MahjongContract.maxScore else { return nil }
    return amount
}

public func mahjongDealerMultiplier(setup: MahjongSetupResult, dealerIndex: Int, winnerIndex: Int, payerIndex: Int) -> Int {
    guard setup.dealerMultiplierEnabled else { return 1 }
    return (winnerIndex == dealerIndex || payerIndex == dealerIndex) ? setup.dealerMultiplierFactor : 1
}

/// Whether `seatIndex` won via self-draw in the current hand.
public func mahjongSelfDrawn(_ session: MahjongSessionState, seatIndex: Int) -> Bool {
    session.ledger.contains { entry in
        entry.handNumber == session.handNumber
            && entry.actionType == .selfDraw
            && entry.winnerIndexes.contains(seatIndex)
    }
}
