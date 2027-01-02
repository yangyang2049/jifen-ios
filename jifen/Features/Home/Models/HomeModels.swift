import Foundation
import ScoreCore
import SwiftUI // For Color (though not directly used here, good practice if views are nearby)
// Assuming GameType is part of the main 'jifen' module
// and formatScoreboardDuration is globally available or imported from the same module



// MARK: - ActivityType Enum
enum ActivityType: Int, Codable, Identifiable {
    var id: Self { self } // Conforming to Identifiable for ForEach loops
    case scoreboard = 0
    case timer = 1
}

enum TimerActionType: String, Codable {
    case start
    case pause
    case resume
    case move
    case timeout
    case manualStop
    case gameEnd
}

struct TimerActionRecord: Identifiable, Codable, Equatable {
    let id: String
    let elapsed: TimeInterval
    let type: TimerActionType
    var actor: String?
    var leftRemaining: Int?
    var rightRemaining: Int?
}

// MARK: - GameRecordSummary Struct (for timer records)
// This struct is inferred from HarmonyOS HomeTab.ets logic for timer activities.
// It will be used to represent a summary of a timer record.
struct GameRecordSummary: Identifiable, Codable, Equatable {
    let id: String
    let gameType: GameType
    let timestamp: TimeInterval
    var duration: TimeInterval?
    var winner: String?
    var actions: [TimerActionRecord]? = nil
    
    var title: String {
        gameType.displayName
    }
    var description: String {
        if let duration = duration {
            return "Duration: \(formatDuration(duration))"
        }
        return ""
    }
    var date: String {
        let date = Date(timeIntervalSince1970: timestamp)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
    var time: String {
        let date = Date(timeIntervalSince1970: timestamp)
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    // Equatable conformance
    static func == (lhs: GameRecordSummary, rhs: GameRecordSummary) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - RecentActivity Struct
// This struct combines common fields from both timer and scoreboard records
// to be displayed in the recent activities list.
struct RecentActivity: Identifiable, Codable {
    let id: String
    let activityType: ActivityType
    let gameType: GameType
    let timestamp: TimeInterval // Unix timestamp
    let title: String
    let description: String
    /// Matches phone `extraData.syncFrom == "watch"` for Watch-originated records.
    var syncFrom: String? = nil

    var isSyncedFromWatch: Bool { syncFrom == "watch" }
}

// MARK: - SourcePage Enum
enum SourcePage: String, Codable {
    case home = "HOME"
    case newGameDialog = "NEW_GAME_DIALOG" // Added based on typical usage
    // Add other cases as needed from HarmonyOS project
}

// MARK: - GameItem Struct
struct GameItem: Identifiable {
    let id = UUID() // Using UUID for Identifiable conformance
    let type: GameType
    let nameKey: String // Using key for localization $r('app.string.tab_volleyball') etc.
    let emoji: String // Icon
    let route: String // String for route, to be translated to NavigationLink later
}

// MARK: - QuickStartConfig Struct
struct QuickStartConfig: Codable, Equatable {
    var primarySport: GameType
    var secondarySport: GameType
    var tertiarySport: GameType

    init(
        primarySport: GameType,
        secondarySport: GameType,
        tertiarySport: GameType = .tennis
    ) {
        self.primarySport = primarySport
        self.secondarySport = secondarySport
        self.tertiarySport = tertiarySport
    }

    private enum CodingKeys: String, CodingKey {
        case primarySport
        case secondarySport
        case tertiarySport
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        primarySport = try Self.decodeStoredGameType(from: container, forKey: .primarySport)
        secondarySport = try Self.decodeStoredGameType(from: container, forKey: .secondarySport)
        // Versions before the wide quick-start layout persisted only two slots.
        tertiarySport = try Self.decodeStoredGameTypeIfPresent(from: container, forKey: .tertiarySport) ?? .tennis
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.persistedIdentifier(for: primarySport), forKey: .primarySport)
        try container.encode(Self.persistedIdentifier(for: secondarySport), forKey: .secondarySport)
        try container.encode(Self.persistedIdentifier(for: tertiarySport), forKey: .tertiarySport)
    }

    /// Android 3.1 persists table tennis as `table_tennis`; older iOS builds
    /// used `pingpong`. Decode both spellings and write only the canonical one.
    private static func decodeStoredGameType(
        from container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) throws -> GameType {
        let identifier = try container.decode(String.self, forKey: key)
        guard let value = gameType(forPersistedIdentifier: identifier) else {
            throw DecodingError.dataCorruptedError(
                forKey: key,
                in: container,
                debugDescription: "Unknown quick-start game type: \(identifier)"
            )
        }
        return value
    }

    private static func decodeStoredGameTypeIfPresent(
        from container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) throws -> GameType? {
        guard container.contains(key) else { return nil }
        guard !(try container.decodeNil(forKey: key)) else { return nil }
        return try decodeStoredGameType(from: container, forKey: key)
    }

    private static func gameType(forPersistedIdentifier identifier: String) -> GameType? {
        switch identifier {
        case "table_tennis", "pingpong": return .pingpong
        case "archery_dual": return .archery
        case "simple_score": return .simpleScore
        case "multi_scoreboard": return .multiScoreboard
        default: return GameType(rawValue: identifier)
        }
    }

    private static func persistedIdentifier(for gameType: GameType) -> String {
        gameType == .pingpong ? "table_tennis" : gameType.canonicalScoreboardIdentifier
    }

    /// Quick-start customization follows the shared catalog and excludes the
    /// standalone stopwatch, matching the new-game picker contract.
    static var selectableGameTypes: [GameType] {
        selectableGameTypes(for: Bundle.main.preferredLocalizations.first ?? "en")
    }

    static func selectableGameTypes(for localization: String) -> [GameType] {
        GameCatalog.quickStartSelectableGameTypes(for: localization).filter { $0 != .stopwatch }
    }

    /// Product defaults follow the displayed language, never the device's region.
    /// East, Southeast and South Asian languages prefer badminton; English and
    /// other languages prefer tennis. Persisted choices are handled separately.
    static func defaults(for localization: String) -> QuickStartConfig {
        let secondary: GameType = GameCatalog.prefersBadminton(for: localization)
            ? .badminton : .tennis
        return QuickStartConfig(
            primarySport: .basketball,
            secondarySport: secondary,
            tertiarySport: secondary == .tennis ? .badminton : .tennis
        )
    }

    static var defaultPhoneConfig: QuickStartConfig {
        defaults(for: Bundle.main.preferredLocalizations.first ?? "en")
    }
    static var defaultTabletConfig: QuickStartConfig { defaultPhoneConfig }
    static var default2In1Config: QuickStartConfig { defaultPhoneConfig }
}

enum QuickStartLayoutPolicy {
    static func showsTertiarySlot(
        horizontalSizeClass: UserInterfaceSizeClass?,
        isPad: Bool
    ) -> Bool {
        // All window sizes use one compact row: primary sport, secondary sport, New Game.
        return false
    }
}

// MARK: - ScoreboardSetupItem (for sheet(item:) so content is never empty)
struct ScoreboardSetupItem: Identifiable {
    let gameType: GameType
    var id: String { gameType.rawValue }
}

// MARK: - SportsSetupResult Struct (refined for 6 supported sports)
// Based on HarmonyOS SportsSetupDialog.ets, excluding pickleball-specific fields
struct SportsSetupResult: Codable, Hashable {
    var team1Name: String
    var team2Name: String
    var participantSelections: [String: ParticipantSelection]? = nil
    /// Optional snooker event/match heading. Normalized to 40 Unicode code points.
    var matchTitle: String? = nil
    var team3Name: String? = nil
    var team4Name: String? = nil
    var maxSets: Int? = nil
    var matchCompletionMode: MatchCompletionMode? = nil
    var pointsPerSet: Int? = nil
    var tieBreakPoints: Int? = nil
    var gamesPerSet: Int? = nil // Tennis traditional format: 4 or 6
    var setScoringMode: String? = nil // "regular" or "tiebreak_only"
    var pingPongServeEveryFive: Bool? = nil
    var autoChangeSides: Bool? = nil // autoChangeSides (Pingpong, Tennis, Badminton, Volleyball)
    var isSingles: Bool? = nil // 乒乓球/羽毛球/网球：true=单打，false=双打
    var team1Player1Name: String? = nil
    var team1Player2Name: String? = nil
    var team2Player1Name: String? = nil
    var team2Player2Name: String? = nil
    var team1Player3Name: String? = nil
    var team2Player3Name: String? = nil
    var basketballMode: String? = nil // "five_v_five" or "three_x_three"
    var basketballTrainingScoringMode: String? = nil // "fixed_1/2/3" or "free"
    /// 足球射门训练模式：penalty / free_kick / inside / outside / free。
    var footballShootingTrainingScoringMode: String? = nil
    var basketballRuleSet: String? = nil // fiba / nba / custom
    var basketballPeriodSeconds: Int? = nil
    var basketballOvertimeSeconds: Int? = nil
    var tennisDeuceMode: String? = nil // "advantage" or "no_ad"
    var servingSide: String? = nil // "left" or "right"
    /// 网球双打/板式网球/软式网球双打首接发槽位：队 0 为 0/2，队 1 为 1/3。
    var team0FirstReceiverSlotIndex: Int? = nil
    var team1FirstReceiverSlotIndex: Int? = nil
    var voiceAnnouncement: Bool? = nil
    var targetScore: Int? = nil
    var winByTwo: Bool? = nil
    /// Exact server rules for a group match, including a deliberately absent cap.
    var groupMatchRules: GroupMatchRules? = nil
    var scoreCap: Int? = nil
    var useRallyScoring: Bool? = nil
    var maxRounds: Int? = nil
    var eightBallHandicapRacks: Int? = nil
    var eightBallHandicapBeneficiary: String? = nil // "team1", "team2", or "none"
    /// 黑八双人抢局「让球」独立配置；仅本机普通黑八 + 抢局生效，其余模式为 nil。
    var eightBallBallHandicap: EightBallBallHandicap? = nil
    /// 黑八玩法：nil/"race" 为双人抢局，rotation 为三人车轮战，three 为三人黑八，doubles 为黑八 2V2，rabbit 为抓兔子。
    var billiardsMode: String? = nil
    /// 每局开球时的红球数，未指定时按 15 颗处理。
    var snookerInitialReds: Int?
    var snookerByShot: Bool?
    var snookerRandomTeams: Bool?
    var snookerWinnerBreaks: Bool?
    var snookerLeftSecond: Bool?
    var snookerRightSecond: Bool?
    /// 黑八 2V2 双打或单打逐杆规则。
    var poolDoubles: PairRules? = nil
    /// 黑八抓兔子规则配置（仅 billiardsMode == "rabbit" 时有值）。
    var rabbitConfig: RabbitConfig? = nil
    /// 黑八抓兔子 3–5 人名单（与 rabbitConfig.playerCount 对齐）。
    var rabbitPlayerNames: [String]? = nil
    var billiardsRotationRulesJSON: String? = nil
    var threeEightRulesJSON: String? = nil
    var nineBallBigGold: Int? = nil
    var nineBallSmallGold: Int? = nil
    var nineBallGoldenNine: Int? = nil
    var nineBallNormalWin: Int? = nil
    var nineBallBallInHand: Int? = nil
    var nineBallFoul: Int? = nil
    var nineBallBreakerPlayer: Int? = nil
    var nineBallSmallGoldAllPay: Bool? = nil
    var nineBallGoldRetainsBreak: Bool? = nil
    var nineBallFolkBreakRule: String? = nil
    var nineBallRuleFamily: String? = nil
    var nineBallPointScheme: String? = nil
    var nineBallHandoffEnabled: Bool? = nil
    /// C+ 民间追分让杆翻倍子开关；仅民间规则生效，旧记录/旧配置缺省为关闭。
    var nineBallHandoffDoubleEnabled: Bool? = nil
    var nineBallThirdFoul: Int? = nil
    var nineBallBreakRule: String? = nil
    var nineBallTotalRacks: Int? = nil
    var nineBallPenaltyRules: NineBallPenaltyRules? = nil
    var nineBallShotBallCount: Int? = nil
    /// 民间九球指定球奖励；小组和房间开局不携带。
    var nineBallFolkRules: NineBallFolkRules? = nil
    /// 1 = classic cumulative scoring ("叠分"), absent = modern chase. Round-trips
    /// through records so "再来一场" keeps the family the match started with.
    var nineBallRuleVersion: Int? = nil
    var playerCount: Int? = nil // 多人计分：3-50（UNO 仍 2-10）
    var startOnWatch: Bool? = nil
    var linkedWatchSessionId: UUID? = nil
    var playerNames: [String]? = nil // 多人计分玩家名
    /// Simple score: tap opens ±N panel instead of +1. Aligns with Android/HOS.
    var multiScoreCustomAdjustEnabled: Bool? = nil
    var multiScoreMode: MultiScoreMode?
    /// 掼蛋：三 A / 过 A / 回退级牌 / 三 A 不过判负（对齐 CardGameSetupResult）
    var guandanTripleA: Bool? = nil
    var guandanPassACondition: String? = nil // "not_last" | "double_up"
    var guandanTripleAFallbackRank: String? = nil
    var guandanTripleAFailAction: String? = nil // "fallback" | "lose"
    var competitionFormat: CompetitionFormat? = nil
    var softTennisMatchGames: Int? = nil
    var padelDeuceMode: PadelDeuceMode? = nil
    var ruleProfileVersion: Int? = nil
    var footballHalfLengthSeconds: Int? = nil
    var showMatchTime: Bool? = nil
    /// 斗牛：1V1（duel）或 3/4 人车轮战（wheel）、目标分与 1/2、2/3 分制。
    var douniuMode: String? = nil
    var douniuPlayerCount: Int? = nil
    var douniuTarget: Int? = nil
    var douniuScoringSystem: String? = nil
    /// Confirmed doubles court placement before a match is sent to Watch.
    var doublesOpeningCourt: BadmintonOpeningCourt? = nil
}

enum ScoreboardMatchTitlePolicy {
    static let maximumCodePoints = 40

    static func sanitize(_ value: String?) -> String? {
        guard let value else { return nil }
        let normalized = value
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !normalized.isEmpty else { return nil }
        return limitInput(normalized)
    }

    static func limitInput(_ value: String) -> String {
        let scalars = value.unicodeScalars
        guard scalars.count > maximumCodePoints else { return value }
        let end = scalars.index(scalars.startIndex, offsetBy: maximumCodePoints)
        return String(value[..<end])
    }
}

/// Typed projection used by every billiards entry path (fresh setup, resume,
/// replay and Watch setup). `SportsSetupResult` remains the compatibility
/// payload for existing records and navigation state.
enum BilliardsSetupConfiguration: Codable, Equatable {
    case billiards
    case eightBall(targetRacks: Int, handicapRacks: Int, beneficiary: MatchSide?, ballHandicap: EightBallBallHandicap?)
    case nineBall(playerNames: [String], points: NineBallChaseConfig)
    case snooker(maxFrames: Int, firstBreaker: MatchSide)
}

extension SportsSetupResult {
    func billiardsConfiguration(for gameType: GameType) -> BilliardsSetupConfiguration? {
        switch gameType {
        case .billiards:
            return .billiards
        case .eightBall:
            let target = min(99, max(1, maxSets ?? 9))
            let handicap = min(max(0, eightBallHandicapRacks ?? 0), max(0, target - 1))
            let beneficiary: MatchSide? = eightBallHandicapBeneficiary == "team1" ? .left
                : (eightBallHandicapBeneficiary == "team2" ? .right : nil)
            return .eightBall(
                targetRacks: target,
                handicapRacks: beneficiary == nil ? 0 : handicap,
                beneficiary: beneficiary,
                ballHandicap: eightBallBallHandicap
            )
        case .nineBall:
            let candidates = playerNames ?? [team1Name, team2Name, team3Name, team4Name].compactMap { $0 }
            // Room setup can supply just the player names, without a saved rule set.
            let freshFolk = nineBallRuleVersion == nil && nineBallRuleFamily != "tournament" &&
                nineBallGoldRetainsBreak == nil && nineBallBigGold == nil
            let folkBreak = nineBallFolkBreakRule.flatMap(NineBallFolkBreakRule.init(rawValue:))
                ?? (freshFolk ? NineBallFolkBreakRule.winner : nil)
            let count = nineBallRuleFamily == "tournament" ? 2 : min(4, max(2, playerCount ?? candidates.count))
            let names = (0..<count).map { index in
                let trimmed = index < candidates.count
                    ? candidates[index].trimmingCharacters(in: .whitespacesAndNewlines)
                    : ""
                return trimmed.isEmpty ? "P\(index + 1)" : trimmed
            }
            return .nineBall(
                playerNames: names,
                points: NineBallChaseConfig(
                    bigGold: min(99, max(1, nineBallBigGold ?? 10)),
                    smallGold: min(99, max(1, nineBallSmallGold ?? 7)),
                    goldenNine: min(99, max(1, nineBallGoldenNine ?? 4)),
                    normalWin: min(99, max(1, nineBallNormalWin ?? 4)),
                    ballInHand: min(99, max(1, nineBallBallInHand ?? 1)),
                    foul: min(99, max(1, nineBallFoul ?? 1)),
                    smallGoldAllPay: nineBallSmallGoldAllPay ?? false,
                    goldRetainsBreak: nineBallGoldRetainsBreak ?? true,
                    folkBreakRule: nineBallRuleFamily == "tournament" ? nil : folkBreak,
                    ruleFamily: NineBallRuleFamily(rawValue: nineBallRuleFamily ?? "") ?? .folk,
                    pointScheme: NineBallPointScheme(rawValue: nineBallPointScheme ?? "") ?? .standard,
                    handoffEnabled: nineBallHandoffEnabled ?? true,
                    handoffDoubleEnabled: nineBallRuleFamily == "tournament" ? nil : nineBallHandoffDoubleEnabled,
                    thirdFoul: nineBallThirdFoul ?? 2,
                    breakRule: NineBallBreakRule(rawValue: nineBallBreakRule ?? "") ?? .winner,
                    totalRacks: nineBallTotalRacks ?? 10,
                    penaltyRules: nineBallRuleFamily == "tournament" ? nil : nineBallPenaltyRules,
                    shotBallCount: nineBallRuleFamily == "tournament" ? nil : nineBallShotBallCount,
                    folkRules: nineBallRuleFamily == "tournament" ? nil : nineBallFolkRules
                )
            )
        case .snooker:
            return .snooker(
                maxFrames: SnookerState.normalizedMaxFrames(maxSets ?? 3),
                firstBreaker: servingSide == MatchSide.right.rawValue ? .right : .left
            )
        default:
            return nil
        }
    }
}

extension SportsSetupResult {
    /// 黑八 2V2 规则：优先读取显式 poolDoubles，其次由旧版重复字段兜底还原。
    var poolDoublesRules: PairRules? {
        if let poolDoubles { return poolDoubles }
        guard billiardsMode == "doubles" else { return nil }
        let raw = [team1Player1Name, team1Player2Name, team2Player1Name, team2Player2Name]
        let fallbacks = DefaultParticipantNames.doublesMembers
        let names = raw.enumerated().map { index, value -> String in
            let trimmed = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? fallbacks[index] : trimmed
        }
        let target = max(1, maxSets ?? 5)
        let bonus = min(max(0, eightBallHandicapRacks ?? 0), target - 1)
        let receiving: Int
        if bonus > 0, eightBallHandicapBeneficiary == "team1" {
            receiving = 0
        } else if bonus > 0, eightBallHandicapBeneficiary == "team2" {
            receiving = 1
        } else {
            receiving = -1
        }
        return PairRules(names: names, randomTeams: false, trackBalls: false, callBlack: true,
                         byVisit: false, winnerBreak: false, target: target,
                         receiving: receiving, bonus: bonus)
    }

    var pingPongRules: RallyRuleSet {
        var rules = RallyRuleSet.pingPong(
            maxSets: maxSets.flatMap { $0 > 0 ? $0 : nil } ?? 5,
            matchCompletionMode: matchCompletionMode ?? .bestOf
        )
        let target = max(1, pointsPerSet ?? 11)
        let coreType: ScoreCore.GameType = isSingles == false ? .pingpongDoubles : .pingpong
        rules.pointsToWinSet = target
        rules.decidingSetSideSwitchPoint = RallyRuleSet.decidingSetSideSwitchPoint(
            for: coreType,
            pointsPerSet: target
        )
        rules.autoChangeSides = autoChangeSides ?? true
        rules = applyingGroupRules(to: rules, sport: .tableTennis, coreType: coreType)
        // 小组规则只覆盖局数/分数，不吞掉 21 分“每 5 分换发”开关；以最终生效的目标分判定。
        rules.pingPongServeEveryFive = rules.pointsToWinSet == 21 && pingPongServeEveryFive == true ? true : nil
        return rules
    }

    var badmintonRules: RallyRuleSet {
        var rules = RallyRuleSet.badminton(
            maxSets: maxSets ?? 3,
            matchCompletionMode: matchCompletionMode ?? .bestOf
        )
        let target = max(1, pointsPerSet ?? 21)
        let coreType: ScoreCore.GameType = isSingles == false ? .badmintonDoubles : .badminton
        rules.pointsToWinSet = target
        rules.pointCap = RallyRuleSet.badmintonPointCap(for: target)
        rules.decidingSetSideSwitchPoint = RallyRuleSet.decidingSetSideSwitchPoint(
            for: coreType,
            pointsPerSet: target
        )
        rules.autoChangeSides = autoChangeSides ?? true
        return applyingGroupRules(to: rules, sport: .badminton, coreType: coreType)
    }

    var pickleballRules: RallyRuleSet {
        // 安卓 3.4 起目标分放开到 1–99（`normalizeTargetScore` 同鸿蒙语义），
        // 归一化收口在 ScoreCore，非 11 的任意整数都会原样进入引擎。
        let target = RallyRuleSet.normalizePickleballTargetScore(targetScore)
        let defaultMaxSets = target == 11 ? 3 : 1
        var rules = RallyRuleSet.pickleball(
            maxSets: maxSets.flatMap { $0 > 0 ? $0 : nil } ?? defaultMaxSets,
            targetScore: target,
            matchCompletionMode: matchCompletionMode ?? .bestOf
        )
        rules.pointCap = scoreCap.flatMap { $0 > 0 ? $0 : nil }
        rules.winByTwo = winByTwo ?? true
        rules.autoChangeSides = autoChangeSides ?? true
        rules.useRallyScoring = useRallyScoring ?? false
        rules.nextSetServerModel = isSingles == false ? .alternateFromOpening : .opening
        return applyingGroupRules(to: rules, sport: .pickleball, coreType: isSingles == false ? .pickleballDoubles : .pickleball)
    }

    private func applyingGroupRules(to original: RallyRuleSet, sport: GroupSport, coreType: ScoreCore.GameType) -> RallyRuleSet {
        guard let group = groupMatchRules, group.sport == sport, group.isValid else { return original }
        var rules = original
        rules.maxSets = group.maxSets; rules.matchCompletionMode = group.matchCompletionMode == "play_all" ? .playAll : .bestOf
        rules.pointsToWinSet = group.pointsToWinSet; rules.pointCap = group.pointCap
        rules.winByTwo = group.winByTwo; rules.useRallyScoring = group.useRallyScoring
        rules.decidingSetSideSwitchPoint = RallyRuleSet.decidingSetSideSwitchPoint(for: coreType, pointsPerSet: group.pointsToWinSet)
        return rules
    }

    var tennisRules: TennisRuleSet {
        TennisRuleSet(
            maxSets: maxSets.flatMap { $0 > 0 ? $0 : nil } ?? 3,
            tieBreakPoints: tieBreakPoints == 10 ? 10 : 7,
            gamesPerSet: gamesPerSet == 4 ? 4 : 6,
            setScoringMode: setScoringMode == "tiebreak_only" ? .tiebreakOnly : .regular,
            matchCompletionMode: matchCompletionMode ?? .bestOf,
            usesNoAdScoring: tennisDeuceMode == "no_ad",
            autoChangeSides: autoChangeSides ?? true
        )
    }

    var foosballRules: RallyRuleSet {
        var rules = RallyRuleSet.foosball(maxSets: maxSets ?? 3)
        rules.matchCompletionMode = matchCompletionMode ?? .bestOf
        let pointsToWin = max(1, pointsPerSet ?? targetScore ?? 5)
        rules.pointsToWinSet = pointsToWin
        rules.finalSetWinByTwo = winByTwo ?? false
        rules.finalSetPointCap = winByTwo == true
            ? scoreCap.flatMap { (pointsToWin...99).contains($0) ? $0 : nil }
            : nil
        return rules
    }

    var shuttlecockRules: RallyRuleSet {
        var rules = RallyRuleSet.shuttlecock(
            maxSets: maxSets ?? 3,
            pointsPerSet: pointsPerSet ?? 21,
            matchCompletionMode: matchCompletionMode ?? .bestOf
        )
        rules.autoChangeSides = autoChangeSides ?? true
        return rules
    }

    var squashRules: RallyRuleSet {
        var rules = RallyRuleSet.squash(
            maxSets: maxSets ?? 5,
            matchCompletionMode: matchCompletionMode ?? .bestOf
        )
        rules.autoChangeSides = autoChangeSides ?? true
        return rules
    }

    var softTennisRules: TennisRuleSet {
        TennisRuleSet.softTennis(
            maxSets: maxSets ?? 3,
            gamesPerSet: softTennisMatchGames ?? 7,
            matchCompletionMode: matchCompletionMode ?? .bestOf,
            autoChangeSides: autoChangeSides ?? true
        )
    }

    var padelRules: TennisRuleSet {
        TennisRuleSet.padel(
            maxSets: maxSets ?? 3,
            deuceMode: padelDeuceMode ?? .starPoint,
            autoChangeSides: autoChangeSides ?? true
        )
    }
}

extension SportsSetupResult {
    func snookerPair(firstBreaker: MatchSide) -> SnookerDoubles? {
        guard isSingles == false, linkedWatchSessionId == nil else { return nil }
        let defaults = DefaultParticipantNames.doublesMembers
        let names = [team1Player1Name, team1Player2Name, team2Player1Name, team2Player2Name]
            .enumerated().map { index, name -> String in
                let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return trimmed.isEmpty ? defaults[index] : trimmed
            }
        return SnookerDoubles(names: names, breaker: firstBreaker, byShot: snookerByShot == true,
                               winnerBreaks: snookerWinnerBreaks == true, leftSecond: snookerLeftSecond == true,
                               rightSecond: snookerRightSecond == true)
    }
}
