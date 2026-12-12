//
//  Types.swift
//  jifen
//
//  Scoreboard shared types
//

import Foundation
import ScoreCore
import SwiftUI

// MARK: - Game Type

func resolvedScoreboardSetupName(_ name: String?, fallback: String) -> String {
    guard let name else { return fallback }
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? fallback : trimmed
}

/// 语音口令族：每个族的裁判口令口径不同，播报口径提示据此选文案。
/// 壁球虽然归乒乓族播报，但用的是自己一套壁球口令，所以单列。
enum VoiceCallNoteFamily {
    case pingPong, badminton, tennis, pickleball, volleyball, squash

    init?(gameType: GameType?) {
        guard let gameType else { return nil }
        switch gameType {
        case .pingpong: self = .pingPong
        case .badminton, .shuttlecock: self = .badminton
        case .tennis, .softTennis, .padel: self = .tennis
        case .pickleball: self = .pickleball
        case .volleyball, .beachVolleyball, .airVolleyball: self = .volleyball
        case .squash: self = .squash
        default: return nil
        }
    }
}

enum GameType: String, Codable, CaseIterable, Sendable {
    case pingpong = "pingpong"
    case badminton = "badminton"
    case shuttlecock = "shuttlecock"
    case squash = "squash"
    case tennis = "tennis"
    case softTennis = "soft_tennis"
    case padel = "padel"
    case basketball = "basketball"
    case basketballTraining = "basketball_training"
    case threeBasketball = "three_basketball"
    case football = "football"
    case football5v5 = "football_5v5"
    case volleyball = "volleyball"
    case beachVolleyball = "beach_volleyball"
    case airVolleyball = "air_volleyball"
    case checkers = "checkers"
    case boxing = "boxing"
    case billiards = "billiards"
    case eightBall = "eight_ball"
    case nineBall = "nine_ball"
    case snooker = "snooker"
    case pickleball = "pickleball"
    case archery = "archery"
    case guandan = "guandan"
    case doudizhu = "doudizhu"
    case shengji = "shengji"
    case uno = "uno"
    case foosball = "foosball"
    case simpleScore = "simpleScore"
    case multiScoreboard = "multiScoreboard"
    case counter = "counter"
    case stopwatch = "stopwatch"
    case go = "go"
    case xiangqi = "xiangqi"
    case chess = "chess"

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        switch value {
        case "archery_dual": self = .archery
        case "simple_score": self = .simpleScore
        case "multi_scoreboard": self = .multiScoreboard
        default:
            guard let gameType = Self(rawValue: value) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown game type: \(value)")
            }
            self = gameType
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(canonicalScoreboardIdentifier)
    }

    var displayName: String {
        switch self {
        case .pingpong: return NSLocalizedString("game_pingpong", comment: "Ping Pong")
        case .badminton: return NSLocalizedString("game_badminton", comment: "Badminton")
        case .shuttlecock: return NSLocalizedString("game_shuttlecock", value: "毽球", comment: "Shuttlecock")
        case .squash: return NSLocalizedString("game_squash", value: "壁球", comment: "Squash")
        case .tennis: return NSLocalizedString("game_tennis", comment: "Tennis")
        case .softTennis: return NSLocalizedString("game_soft_tennis", value: "软式网球", comment: "Soft Tennis")
        case .padel: return NSLocalizedString("game_padel", value: "板式网球", comment: "Padel")
        case .basketball: return NSLocalizedString("game_basketball", comment: "Basketball")
        case .basketballTraining: return NSLocalizedString("game_basketball_training", value: "投篮训练", comment: "Basketball training")
        case .threeBasketball: return NSLocalizedString("game_three_basketball", value: "三人篮球", comment: "3x3 Basketball")
        case .football: return NSLocalizedString("game_football", comment: "Football")
        case .football5v5: return NSLocalizedString("game_football_5v5", value: "五人制足球", comment: "5×5 Football")
        case .volleyball: return NSLocalizedString("game_volleyball", comment: "Volleyball")
        case .beachVolleyball: return NSLocalizedString("game_beach_volleyball", value: "沙滩排球", comment: "Beach Volleyball")
        case .airVolleyball: return NSLocalizedString("game_air_volleyball", value: "气排球", comment: "Air Volleyball")
        case .checkers: return NSLocalizedString("game_checkers", comment: "Checkers")
        case .boxing: return NSLocalizedString("game_boxing", comment: "Boxing")
        case .billiards: return NSLocalizedString("game_billiards", comment: "Billiards")
        case .eightBall: return NSLocalizedString("game_eight_ball", value: "黑八抢局", comment: "Eight Ball")
        case .nineBall: return NSLocalizedString("game_nine_ball", value: "追分", comment: "Chase Points")
        case .snooker: return NSLocalizedString("game_snooker", value: "斯诺克", comment: "Snooker")
        case .pickleball: return NSLocalizedString("game_pickleball", comment: "Pickleball")
        case .archery: return NSLocalizedString("project_archery", value: "Archery", comment: "Archery")
        case .guandan: return NSLocalizedString("game_guandan", comment: "Guandan")
        case .doudizhu: return NSLocalizedString("game_doudizhu", comment: "Doudizhu")
        case .shengji: return NSLocalizedString("game_shengji", value: "升级", comment: "Shengji")
        case .uno: return NSLocalizedString("game_uno", value: "UNO", comment: "UNO")
        case .foosball: return NSLocalizedString("game_foosball", value: "桌上足球", comment: "Foosball")
        case .simpleScore: return NSLocalizedString("game_simple_score", value: "Simple Score", comment: "Simple Score")
        case .multiScoreboard: return NSLocalizedString("game_multi_scoreboard", value: "Multi-Score", comment: "Multi Scoreboard")
        case .counter: return NSLocalizedString("game_counter", comment: "Counter")
        case .stopwatch: return NSLocalizedString("game_stopwatch", comment: "Stopwatch")
        case .go: return NSLocalizedString("timer_go", comment: "Go")
        case .xiangqi: return NSLocalizedString("timer_xiangqi", comment: "Xiangqi")
        case .chess: return NSLocalizedString("timer_chess", comment: "Chess")
        }
    }

    /// 记录详情页标题。牌类（按 GameCatalog 的棋牌分区收口）叫「牌局详情」，
    /// 投篮训练叫「训练详情」；台球、棋类等其余项目保持「比赛详情」。
    var recordDetailTitle: String {
        if self == .basketballTraining {
            return NSLocalizedString("training_detail", value: "训练详情", comment: "Record detail title for shot training")
        }
        if GameCatalog.section(for: self) == .cardGames {
            return NSLocalizedString("card_round_detail", value: "牌局详情", comment: "Record detail title for card games")
        }
        return Self.defaultRecordDetailTitle
    }

    /// 记录尚未加载出来时的占位标题。
    static var defaultRecordDetailTitle: String {
        NSLocalizedString("match_detail", value: "比赛详情", comment: "Record detail title for matches")
    }

    var icon: String {
        switch self {
        case .pingpong: return "🏓"
        case .badminton: return "🏸"
        case .shuttlecock: return "🏸"
        case .squash: return "🎾"
        case .tennis: return "🎾"
        case .softTennis, .padel: return "🎾"
        case .basketball: return "🏀"
        case .basketballTraining: return "🏀"
        case .threeBasketball: return "🏀"
        case .football: return "⚽"
        case .football5v5: return "⚽"
        case .volleyball: return "🏐"
        case .beachVolleyball, .airVolleyball: return "🏐"
        case .checkers: return "🏁"
        case .boxing: return "🥊"
        case .billiards: return "🎱"
        case .eightBall, .nineBall, .snooker: return "🎱"
        case .pickleball: return "🏓"
        case .archery: return "🏹"
        case .guandan: return "🃏"
        case .doudizhu: return "🃏"
        case .shengji: return "🃏"
        case .uno: return "🎴"
        case .foosball: return "⚽"
        case .simpleScore: return "🔢"
        case .multiScoreboard: return "👥"
        case .counter: return "➕"
        case .stopwatch: return "⏱️"
        case .go: return "⚫"
        case .xiangqi: return "🐘"
        case .chess: return "♟️"
        }
    }

    /// Record-producing scoreboard/timer types shown in Records filter.
    /// Counter and stopwatch are tools and do not belong in this list.
    static var scoreboardFilterTypes: [GameType] {
        [
            .pingpong, .badminton, .shuttlecock, .squash, .tennis, .softTennis, .padel, .pickleball, .football, .football5v5, .basketball, .threeBasketball, .basketballTraining,
            .volleyball, .beachVolleyball, .airVolleyball, .archery, .boxing,
            .billiards, .eightBall, .nineBall, .snooker,
            .doudizhu, .guandan, .shengji, .uno, .foosball, .simpleScore, .multiScoreboard,
            .xiangqi, .go, .chess, .checkers
        ]
    }

    var canonicalScoreboardIdentifier: String {
        switch self {
        case .archery: return "archery_dual"
        case .simpleScore: return "simple_score"
        case .multiScoreboard: return "multi_scoreboard"
        default: return rawValue
        }
    }

    nonisolated init?(scoreCoreGameType: ScoreCore.GameType) {
        switch scoreCoreGameType {
        case .pingpong, .pingpongDoubles: self = .pingpong
        case .badminton, .badmintonDoubles: self = .badminton
        case .shuttlecock: self = .shuttlecock
        case .squash: self = .squash
        case .tennis, .tennisDoubles: self = .tennis
        case .softTennis: self = .softTennis
        case .padel: self = .padel
        case .basketball: self = .basketball
        case .basketballTraining: self = .basketballTraining
        case .threeBasketball: self = .threeBasketball
        case .football: self = .football
        case .football5v5: self = .football5v5
        case .volleyball: self = .volleyball
        case .beachVolleyball: self = .beachVolleyball
        case .airVolleyball: self = .airVolleyball
        case .boxing: self = .boxing
        case .billiards: self = .billiards
        case .eightBall: self = .eightBall
        case .nineBall: self = .nineBall
        case .snooker: self = .snooker
        case .pickleball, .pickleballDoubles: self = .pickleball
        case .archeryDual: self = .archery
        case .guandan: self = .guandan
        case .doudizhu: self = .doudizhu
        case .shengji: self = .shengji
        case .uno: self = .uno
        case .foosball, .foosballDoubles: self = .foosball
        case .simpleScore: self = .simpleScore
        case .multiScoreboard: self = .multiScoreboard
        }
    }

    var scoreCoreGameType: ScoreCore.GameType? {
        ScoreCore.GameType(rawValue: canonicalScoreboardIdentifier)
    }

    /// 是否区分单打/双打两个计分板类型。
    var supportsSinglesAndDoubles: Bool {
        switch self {
        case .pingpong, .badminton, .tennis, .pickleball, .foosball, .softTennis, .padel, .shuttlecock: return true
        default: return false
        }
    }

    /// 应用层项目 → ScoreCore 精确计分板类型，单双打通吃。
    /// 与 `init?(scoreCoreGameType:)` 互为反向，两者收在一处，避免调用方跨功能借用。
    func scoreCoreGameType(isSingles: Bool) -> ScoreCore.GameType? {
        switch self {
        case .pingpong: return isSingles ? .pingpong : .pingpongDoubles
        case .badminton: return isSingles ? .badminton : .badmintonDoubles
        case .tennis: return isSingles ? .tennis : .tennisDoubles
        case .pickleball: return isSingles ? .pickleball : .pickleballDoubles
        case .foosball: return isSingles ? .foosball : .foosballDoubles
        case .shuttlecock: return .shuttlecock
        case .squash: return .squash
        case .softTennis: return .softTennis
        case .padel: return .padel
        case .football5v5: return .football5v5
        default: return scoreCoreGameType
        }
    }
}

// MARK: - Team Data

@Observable
class TeamData {
    var name: String = ""
    var score: Int = 0
    var sets: Int? = nil  // 局数（用于乒乓球、排球、羽毛球等）；盘数/Set（用于网球等）
    var games: Int? = nil  // 局数/Game（用于网球等）
    /// Primary logical avatar for this side. For doubles this is the first
    /// member; `memberAvatars` carries the per-player images in seat order.
    var avatar: AvatarRef? = nil
    var memberAvatars: [AvatarRef?] = []

    var hasAnyAvatar: Bool {
        avatar != nil || memberAvatars.contains { $0 != nil }
    }

    var displayAvatars: [AvatarRef?] {
        if memberAvatars.isEmpty { return [avatar] }
        return memberAvatars
    }

    init(name: String = "", score: Int = 0, sets: Int? = nil, games: Int? = nil,
         avatar: AvatarRef? = nil, memberAvatars: [AvatarRef?] = []) {
        self.name = name
        self.score = score
        self.sets = sets
        self.games = games
        self.avatar = avatar
        self.memberAvatars = memberAvatars
    }
}

// MARK: - History Item

struct HistoryItem {
    let left: Int
    let right: Int
    let leftSets: Int?
    let rightSets: Int?
    let leftGames: Int?
    let rightGames: Int?
    let timestamp: Date
    
    init(left: Int, right: Int, leftSets: Int? = nil, rightSets: Int? = nil, leftGames: Int? = nil, rightGames: Int? = nil) {
        self.left = left
        self.right = right
        self.leftSets = leftSets
        self.rightSets = rightSets
        self.leftGames = leftGames
        self.rightGames = rightGames
        self.timestamp = Date()
    }
}

// MARK: - Vibration Type

enum VibrationType {
    case light
    case medium
    case heavy
}

// MARK: - Scoreboard Controller Config

struct ScoreboardControllerConfig {
    let gameType: GameType
    let enableRecording: Bool
    let enableScreenshot: Bool
    let enableUndo: Bool
    let maxHistorySize: Int
    let scoringOptions: [Int]
    
    init(
        gameType: GameType,
        enableRecording: Bool = true,
        enableScreenshot: Bool = true,
        enableUndo: Bool = true,
        maxHistorySize: Int = 50,
        scoringOptions: [Int] = [1]
    ) {
        self.gameType = gameType
        self.enableRecording = enableRecording
        self.enableScreenshot = enableScreenshot
        self.enableUndo = enableUndo
        self.maxHistorySize = maxHistorySize
        self.scoringOptions = scoringOptions
    }
}

// MARK: - Base Controller Protocol

protocol BaseScoreboardControllerProtocol {
    var isTablet: Bool { get }
    var hideButtons: Bool { get set }
    var undoEnabled: Bool { get }
    var swipeScreenshotEnabled: Bool { get }
    
    func performVibration(type: VibrationType)
    func pushHistory(left: Int, right: Int, leftSets: Int?, rightSets: Int?, leftGames: Int?, rightGames: Int?)
    func popHistory() -> HistoryItem?
    func clearHistory()
    func recordScoreAction(action: String)
    func getScoringOptions() -> [Int]
    func handleExitClick() -> Bool
    /// Seconds remaining in the double-tap exit confirm window, if armed.
    var exitConfirmRemainingSeconds: TimeInterval? { get }
}

// MARK: - Score ViewModel Protocol

protocol ScoreViewModelProtocol: AnyObject {
    var leftTeam: TeamData { get }
    var rightTeam: TeamData { get }
    var gameFinished: Bool { get }
    /// Screen placement only. `leftTeam`/`rightTeam` remain stable team identities.
    var sidesSwapped: Bool { get }
    /// Reducer-backed adapters write an undo snapshot after rolling their
    /// action timeline back. The template must not append a second legacy
    /// `undo` entry for those adapters.
    var recordsUndoActionInternally: Bool { get }
    var recordsExchangeActionInternally: Bool { get }
    var recordsResetActionInternally: Bool { get }
    
    func addScore(isLeft: Bool, points: Int)
    func subtractScore(isLeft: Bool, points: Int)
    func reset()
    func undo() -> Bool
    func exchangeSides()
    /// 结束比赛（足球/篮球等无计时终场时，由菜单「结束比赛」调用）
    func endGame()
    /// 编辑模式下局分 ±（射箭/羽毛球等有局分的项目实现）
    func adjustSets(isLeft: Bool, delta: Int)
}

extension ScoreViewModelProtocol {
    var sidesSwapped: Bool { false }
    var recordsUndoActionInternally: Bool { false }
    var recordsExchangeActionInternally: Bool { false }
    var recordsResetActionInternally: Bool { false }

    func adjustSets(isLeft: Bool, delta: Int) {}

    /// Replaces only missing or old generic labels; restored/custom names remain untouched.
    func applyDefaultParticipantNamesIfNeeded(for gameType: GameType) {
        let defaults = DefaultParticipantNames.resolve(for: gameType)
        let genericLeft: Set<String> = ["Red Team", "红队", "紅隊"]
        let genericRight: Set<String> = ["Blue Team", "蓝队", "藍隊"]

        if leftTeam.name.isEmpty || genericLeft.contains(leftTeam.name) {
            leftTeam.name = defaults.left
        }
        if rightTeam.name.isEmpty || genericRight.contains(rightTeam.name) {
            rightTeam.name = defaults.right
        }
    }

    /// Backward-compatible generic side fallback for callers without a game type.
    func applyStandardTeamNamesIfNeeded() {
        applyDefaultParticipantNamesIfNeeded(for: .simpleScore)
    }

    /// Applies the match-start avatar snapshot without changing names/score.
    /// Doubles uses per-member seats (redTop/redBottom, blueTop/blueBottom).
    func applyParticipantAvatars(
        from setup: SportsSetupResult,
        isDoubles: Bool,
        memberCount: Int = 2
    ) {
        func apply(_ team: TeamData, firstTeam: Bool) {
            if isDoubles {
                let values = setup.memberAvatars(isLeft: firstTeam, isDoubles: true, memberCount: memberCount)
                team.memberAvatars = values
                team.avatar = values.compactMap { $0 }.first
            } else {
                team.avatar = setup.sideAvatar(isLeft: firstTeam, isDoubles: false)
                team.memberAvatars = [team.avatar]
            }
        }
        apply(leftTeam, firstTeam: true)
        apply(rightTeam, firstTeam: false)
    }

    /// Logical seat snapshot shared by local record persistence and private sync.
    func participantAvatarSnapshot(isDoubles: Bool) -> [String: AvatarRef] {
        var result: [String: AvatarRef] = [:]
        func add(_ team: TeamData, firstTeam: Bool) {
            if isDoubles {
                let values = team.memberAvatars.isEmpty ? [team.avatar] : team.memberAvatars
                for (index, value) in values.enumerated() {
                    if let value { result[AvatarSeatKeys.doubles(firstTeam: firstTeam, index: index)] = value }
                }
            } else if let value = team.avatar {
                result[AvatarSeatKeys.side(firstTeam: firstTeam)] = value
            }
        }
        add(leftTeam, firstTeam: true)
        add(rightTeam, firstTeam: false)
        return result
    }
}

protocol ScoreEditGuarding: AnyObject {
    func canAdjustMainScore(isLeft: Bool, delta: Int) -> Bool
    func canAdjustSetScore(isLeft: Bool, delta: Int) -> Bool
}

extension ScoreEditGuarding {
    func canAdjustMainScore(isLeft: Bool, delta: Int) -> Bool { true }
    func canAdjustSetScore(isLeft: Bool, delta: Int) -> Bool { true }
}

// MARK: - Template Config

struct TemplateConfig {
    let gameType: GameType
    var controller: BaseScoreboardControllerProtocol
    let viewModel: ScoreViewModelProtocol
    let scoreFontSize: CGFloat
    let nameType: NameType
    let isDoublesModeProvider: (() -> Bool)?
    let scoreTextProvider: ((Bool, TeamData) -> String)?
    let tapToAddEnabled: Bool
    /// 插在左右半区之上、编辑/底部按钮与菜单之下的中间层；第一个参数为 isEditMode（编辑模式下可隐藏或禁用交互），
    /// 第二个参数为当前样式的发球指示器色（未配置时回落默认绿），编辑模式下不提供。
    let contentOverlayProvider: ((Bool, Color) -> AnyView)?
    /// 编辑模式变化时回调，供父视图隐藏发球指示器等（编辑模式下不显示）
    let onEditModeChange: ((Bool) -> Void)?
    let showEndGame: Bool
    let showSettleMatch: Bool
    /// Shared boards hide edit / undo / exchange / reset / finish / settle
    /// chrome while Android keeps them unavailable during co-scoring.
    let showsLocalMutatingChrome: Bool
    let showsUndo: Bool
    let showsExchangeSides: Bool
    let onEndGame: (() -> Void)?
    let extraMenuItemsProvider: (() -> [ScoreboardMenuItem])?
    let onMenuAction: ((String) -> Void)?
    /// Shared mutation gate for linked/follower scoreboards hosted by the template.
    let scoringEnabledProvider: (() -> Bool)?
    /// Optional semantic key-point state for local display snapshots.
    let syncKeyPointProvider: (() -> LocalScoreboardKeyPoint?)?
    /// 项目专属 sportState 键（同步/投屏显示端渲染用，如 archeryCurrentShooter）。
    let syncSportStateProvider: (() -> [String: ScoreboardDisplayValue])?
    /// Adds project-specific clock/foul/metadata to the dedicated display
    /// while keeping the compact in-process snapshot available.
    let externalStateEnricher: ((LocalScoreboardDisplayState) -> ScoreboardDisplayState)?
    /// When set, replaces default tap-to-+1 / double-tap scoring for that panel side.
    let onScorePanelTap: ((Bool) -> Void)?

    init(
        gameType: GameType,
        controller: BaseScoreboardControllerProtocol,
        viewModel: ScoreViewModelProtocol,
        scoreFontSize: CGFloat = 96,
        nameType: NameType? = nil,
        isDoublesModeProvider: (() -> Bool)? = nil,
        scoreTextProvider: ((Bool, TeamData) -> String)? = nil,
        tapToAddEnabled: Bool = true,
        contentOverlayProvider: ((Bool, Color) -> AnyView)? = nil,
        onEditModeChange: ((Bool) -> Void)? = nil,
        showEndGame: Bool = false,
        showSettleMatch: Bool = false,
        showsLocalMutatingChrome: Bool = true,
        showsUndo: Bool = true,
        showsExchangeSides: Bool = true,
        onEndGame: (() -> Void)? = nil,
        extraMenuItemsProvider: (() -> [ScoreboardMenuItem])? = nil,
        onMenuAction: ((String) -> Void)? = nil,
        scoringEnabledProvider: (() -> Bool)? = nil,
        syncKeyPointProvider: (() -> LocalScoreboardKeyPoint?)? = nil,
        syncSportStateProvider: (() -> [String: ScoreboardDisplayValue])? = nil,
        externalStateEnricher: ((LocalScoreboardDisplayState) -> ScoreboardDisplayState)? = nil,
        onScorePanelTap: ((Bool) -> Void)? = nil
    ) {
        self.gameType = gameType
        self.controller = controller
        self.viewModel = viewModel
        self.scoreFontSize = scoreFontSize
        self.nameType = nameType ?? ScoreboardCommonNamePolicy.nameType(for: gameType)
        self.isDoublesModeProvider = isDoublesModeProvider
        self.scoreTextProvider = scoreTextProvider
        self.tapToAddEnabled = tapToAddEnabled
        self.contentOverlayProvider = contentOverlayProvider
        self.onEditModeChange = onEditModeChange
        self.showEndGame = showEndGame
        self.showSettleMatch = showSettleMatch
        self.showsLocalMutatingChrome = showsLocalMutatingChrome
        self.showsUndo = showsUndo
        self.showsExchangeSides = showsExchangeSides
        self.onEndGame = onEndGame
        self.extraMenuItemsProvider = extraMenuItemsProvider
        self.onMenuAction = onMenuAction
        self.scoringEnabledProvider = scoringEnabledProvider
        self.syncKeyPointProvider = syncKeyPointProvider
        self.syncSportStateProvider = syncSportStateProvider
        self.externalStateEnricher = externalStateEnricher
        self.onScorePanelTap = onScorePanelTap
    }
}

// MARK: - Name Type

enum NameType: String, Codable {
    case team = "TEAM"
    case player = "PLAYER"
}

/// Keeps setup and in-game name editors on the same common-name collection.
/// Individual and doubles-member fields use player names; actual team sports
/// and two-team card/general scoreboards use team names.
enum ScoreboardCommonNamePolicy {
    static func nameType(for gameType: GameType) -> NameType {
        switch gameType {
        case .pingpong, .badminton, .shuttlecock, .squash, .tennis, .softTennis, .padel,
             .checkers, .boxing, .billiards, .eightBall, .nineBall, .snooker,
             .pickleball, .archery, .basketballTraining, .doudizhu, .uno, .foosball,
             .multiScoreboard, .go, .xiangqi, .chess:
            .player
        case .basketball, .threeBasketball, .football, .football5v5,
             .volleyball, .beachVolleyball, .airVolleyball,
             .guandan, .shengji, .simpleScore, .counter:
            .team
        case .stopwatch:
            .player
        }
    }

    static func rallyNameType(for gameType: ScoreCore.GameType) -> NameType {
        switch gameType {
        case .pingpong, .pingpongDoubles,
             .tennis, .tennisDoubles,
             .badminton, .badmintonDoubles, .shuttlecock, .squash,
             .softTennis, .padel,
             .pickleball, .pickleballDoubles,
             .foosball, .foosballDoubles:
            .player
        default:
            .team
        }
    }
}

// MARK: - Set End Callback Data

struct SetEndCallbackData {
    let finalLeftScore: Int
    let finalRightScore: Int
    let winnerName: String
    let setNumber: Int
    let leftSets: Int
    let rightSets: Int
    let leftGames: Int?
    let rightGames: Int?
    let shouldChangeSides: Bool
    let isGameFinished: Bool
    let continueUpdate: () -> Void
}
