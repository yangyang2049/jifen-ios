import Foundation

enum ScoreboardTabSection: String, CaseIterable, Identifiable {
    case racketSports
    case football
    case basketball
    case volleyball
    case billiards
    case otherSports
    case cardGames
    case generalScoring

    var id: String { rawValue }

    var title: String {
        switch self {
        case .racketSports:
            return NSLocalizedString("scoreboard_racket_sports", value: "Racket Sports", comment: "Score tab section for racket and paddle sports")
        case .football:
            return GameType.football.displayName
        case .basketball:
            return GameType.basketball.displayName
        case .volleyball:
            return GameType.volleyball.displayName
        case .billiards:
            return NSLocalizedString("scoreboard_billiards", value: "台球", comment: "Billiards section")
        case .otherSports:
            return NSLocalizedString("scoreboard_other_sports", value: "Other Sports", comment: "Score tab section for archery, boxing, foosball and shuttlecock")
        case .cardGames:
            return NSLocalizedString("scoreboard_board_games", value: "棋牌", comment: "Board/card games section")
        case .generalScoring:
            return NSLocalizedString("scoreboard_general_scoring", value: "General Scoring", comment: "Score tab section for simple and multiplayer scoreboards")
        }
    }
}

struct ScoreboardCatalogItem: Identifiable, Hashable {
    let gameType: GameType
    let emoji: String
    let section: ScoreboardTabSection

    var id: String { gameType.rawValue }
    var title: String { gameType.displayName }

}

enum TimerDestination: String, Hashable, CaseIterable, Identifiable {
    case stopwatch
    case go
    case xiangqi
    case chess
    case checkers
    case cube
    case timeout

    var id: String { rawValue }

    var emoji: String {
        switch self {
        case .stopwatch: return "⏱️"
        case .go: return "⚫"
        case .xiangqi: return "🐘"
        case .chess: return "♟️"
        case .checkers: return "⚪"
        case .cube: return "🧩"
        case .timeout: return "⏸️"
        }
    }

    var titleKey: String {
        switch self {
        case .stopwatch: return "tool_stopwatch"
        case .go: return "timer_go"
        case .xiangqi: return "timer_xiangqi"
        case .chess: return "timer_chess"
        case .checkers: return "timer_checkers"
        case .cube: return "timer_cube"
        case .timeout: return "timer_timeout"
        }
    }

    var title: String {
        NSLocalizedString(titleKey, comment: "")
    }

    var mappedGameType: GameType? {
        switch self {
        case .stopwatch: return .stopwatch
        case .go: return .go
        case .xiangqi: return .xiangqi
        case .chess: return .chess
        case .checkers: return .checkers
        default: return nil
        }
    }

    var requiresDualSetup: Bool {
        switch self {
        case .go, .xiangqi, .chess, .checkers:
            return true
        default:
            return false
        }
    }
}

enum GameCatalog {
    static let scoreboardItems: [ScoreboardCatalogItem] = [
        ScoreboardCatalogItem(gameType: .badminton, emoji: "🏸", section: .racketSports),
        ScoreboardCatalogItem(gameType: .tennis, emoji: "🎾", section: .racketSports),
        ScoreboardCatalogItem(gameType: .pingpong, emoji: "🏓", section: .racketSports),
        ScoreboardCatalogItem(gameType: .pickleball, emoji: "🏓", section: .racketSports),
        ScoreboardCatalogItem(gameType: .shuttlecock, emoji: "🏸", section: .otherSports),
        ScoreboardCatalogItem(gameType: .squash, emoji: "🎾", section: .racketSports),
        ScoreboardCatalogItem(gameType: .softTennis, emoji: "🎾", section: .racketSports),
        ScoreboardCatalogItem(gameType: .padel, emoji: "🎾", section: .racketSports),
        ScoreboardCatalogItem(gameType: .football, emoji: "⚽", section: .football),
        ScoreboardCatalogItem(gameType: .football5v5, emoji: "⚽", section: .football),
        ScoreboardCatalogItem(gameType: .footballShootingTraining, emoji: "⚽", section: .football),
        ScoreboardCatalogItem(gameType: .basketball, emoji: "🏀", section: .basketball),
        ScoreboardCatalogItem(gameType: .threeBasketball, emoji: "🏀", section: .basketball),
        ScoreboardCatalogItem(gameType: .basketballTraining, emoji: "🏀", section: .basketball),
        ScoreboardCatalogItem(gameType: .douniu, emoji: "🏀", section: .basketball),
        ScoreboardCatalogItem(gameType: .volleyball, emoji: "🏐", section: .volleyball),
        ScoreboardCatalogItem(gameType: .beachVolleyball, emoji: "🏐", section: .volleyball),
        ScoreboardCatalogItem(gameType: .airVolleyball, emoji: "🏐", section: .volleyball),
        ScoreboardCatalogItem(gameType: .archery, emoji: "🏹", section: .otherSports),
        ScoreboardCatalogItem(gameType: .boxing, emoji: "🥊", section: .otherSports),

        ScoreboardCatalogItem(gameType: .billiards, emoji: "🎱", section: .billiards),
        ScoreboardCatalogItem(gameType: .eightBall, emoji: "🎱", section: .billiards),
        ScoreboardCatalogItem(gameType: .nineBall, emoji: "🎱", section: .billiards),
        ScoreboardCatalogItem(gameType: .snooker, emoji: "🎱", section: .billiards),

        ScoreboardCatalogItem(gameType: .doudizhu, emoji: "🃏", section: .cardGames),
        ScoreboardCatalogItem(gameType: .guandan, emoji: "🃏", section: .cardGames),
        ScoreboardCatalogItem(gameType: .shengji, emoji: "🃏", section: .cardGames),
        ScoreboardCatalogItem(gameType: .uno, emoji: "🎴", section: .cardGames),

        ScoreboardCatalogItem(gameType: .foosball, emoji: "⚽", section: .otherSports),
        ScoreboardCatalogItem(gameType: .simpleScore, emoji: "🔢", section: .generalScoring),
        ScoreboardCatalogItem(gameType: .multiScoreboard, emoji: "👥", section: .generalScoring)
    ]

    private static var uiLocalization: String {
        Bundle.main.preferredLocalizations.first ?? "en"
    }

    /// 与快速开始默认项目一致，按 App 显示语言选择偏好，避免设备地区造成入口顺序不一致。
    static func prefersBadminton(for localization: String) -> Bool {
        let language = Locale(identifier: localization).language.languageCode?.identifier
        let badmintonLanguages: Set<String> = [
            "zh", "ja", "ko", "id", "ms", "th", "vi",
            "hi", "bn", "gu", "kn", "ml", "mr", "or", "pa", "ta", "te", "ur"
        ]
        return language.map { badmintonLanguages.contains($0) } == true
    }

    private static func preferredRacketOrder(for localization: String) -> [GameType] {
        let language = Locale(identifier: localization).language.languageCode?.identifier
        if language == "zh" {
            return [.pingpong, .badminton, .tennis, .pickleball]
        }
        return prefersBadminton(for: localization)
            ? [.badminton, .tennis, .pingpong, .pickleball]
            : [.tennis, .pickleball, .badminton, .pingpong]
    }

    /// 棋牌分区：中文（含简繁及港澳台地区变体）斗地主 → 掼蛋 → 升级 → UNO，其余语言 UNO 置顶后再按 斗地主 → 掼蛋 → 升级。
    static func cardGameOrder(for localization: String) -> [GameType] {
        let language = Locale(identifier: localization).language.languageCode?.identifier
        return language == "zh"
            ? [.doudizhu, .guandan, .shengji, .uno]
            : [.uno, .doudizhu, .guandan, .shengji]
    }

    private static func prioritizing(
        _ leadingTypes: [GameType],
        in items: [ScoreboardCatalogItem]
    ) -> [ScoreboardCatalogItem] {
        let leading = leadingTypes.compactMap { type in items.first { $0.gameType == type } }
        return leading + items.filter { !leadingTypes.contains($0.gameType) }
    }

    static func scoreTabItems(
        in section: ScoreboardTabSection,
        localization: String = uiLocalization
    ) -> [ScoreboardCatalogItem] {
        let language = Locale(identifier: localization).language.languageCode?.identifier
        let items = scoreboardItems.filter {
            $0.section == section && isSelectable($0.gameType, isEnglish: language == "en")
        }
        switch section {
        case .racketSports:
            return prioritizing(preferredRacketOrder(for: localization), in: items)
        case .otherSports:
            return prioritizing([.archery, .boxing, .foosball], in: items)
        case .cardGames:
            return prioritizing(cardGameOrder(for: localization), in: items)
        default:
            return items
        }
    }

    static func selectableScoreboardGameTypes(localization: String = uiLocalization) -> [GameType] {
        let language = Locale(identifier: localization).language.languageCode?.identifier
        let eligible = scoreboardItems.filter { isSelectable($0.gameType, isEnglish: language == "en") }
        let ordered = prioritizing(preferredRacketOrder(for: localization), in: eligible)
        guard let firstCard = ordered.firstIndex(where: { $0.section == .cardGames }) else {
            return ordered.map(\.gameType)
        }
        // Quick start orders the card section by display language: zh keeps 斗地主 → 掼蛋 → 升级 → UNO, others put UNO first.
        let tail = prioritizing(cardGameOrder(for: localization), in: Array(ordered[firstCard...]))
        return (ordered[..<firstCard] + tail).map(\.gameType)
    }

    static var selectableScoreboardGameTypes: [GameType] {
        selectableScoreboardGameTypes(localization: uiLocalization)
    }

    /// 英文界面隐藏的项目：毽球只在中文等其余语言展示，英文版不再提供入口。
    /// 记录目录不受影响（`scoreboardItems` 保持完整），已有对局与筛选不受影响。
    private static let hiddenInEnglishGameTypes: Set<GameType> = [.shuttlecock]

    /// 跟随 App 显示语言（与 timerBoardGameItems 同口径），英文界面为 true。
    static let isEnglishUI: Bool = {
        let localization = Bundle.main.preferredLocalizations.first ?? "en"
        let language = Locale(identifier: localization).language.languageCode?.identifier
        return language == "en"
    }()

    static func isSelectable(_ gameType: GameType) -> Bool {
        isSelectable(gameType, isEnglish: isEnglishUI)
    }

    static func isSelectable(_ gameType: GameType, isEnglish: Bool) -> Bool {
        !(isEnglish && hiddenInEnglishGameTypes.contains(gameType))
    }

    /// 项目所属的计分板分区；目录只收计分板项目，其余（计时类棋类等）返回 nil。
    static func section(for gameType: GameType) -> ScoreboardTabSection? {
        scoreboardItems.first { $0.gameType == gameType }?.section
    }

    /// Follow the app's displayed language, including regional Chinese variants.
    static let timerBoardGameItems: [TimerDestination] = {
        let localization = Bundle.main.preferredLocalizations.first ?? "en"
        let language = Locale(identifier: localization).language.languageCode?.identifier
        if language == "zh" || language == "ja" || language == "ko" {
            return [.go, .xiangqi, .chess, .checkers]
        }
        return [.chess, .go, .checkers, .xiangqi]
    }()
    static let timerOtherItems: [TimerDestination] = [.cube, .stopwatch, .timeout]
    static let timerAllItems: [TimerDestination] = timerBoardGameItems + timerOtherItems

    static let scoreboardGameTypes: [GameType] = scoreboardItems.map(\.gameType)
    static let timerSelectableGameTypes: [GameType] = timerAllItems.compactMap(\.mappedGameType)
    static var quickStartSelectableGameTypes: [GameType] {
        quickStartSelectableGameTypes(for: uiLocalization)
    }

    static func quickStartSelectableGameTypes(for localization: String) -> [GameType] {
        unique(selectableScoreboardGameTypes(localization: localization) + timerSelectableGameTypes)
    }
    /// 新比赛弹窗展示的项目（不含秒表，秒表仅在计时 Tab 中使用）
    static var newGameDialogGameTypes: [GameType] {
        quickStartSelectableGameTypes.filter { $0 != .stopwatch }
    }

    static func timerDestination(for gameType: GameType) -> TimerDestination? {
        timerAllItems.first { $0.mappedGameType == gameType }
    }

    private static func unique(_ source: [GameType]) -> [GameType] {
        var seen: Set<GameType> = []
        var result: [GameType] = []
        for item in source where !seen.contains(item) {
            seen.insert(item)
            result.append(item)
        }
        return result
    }
}
