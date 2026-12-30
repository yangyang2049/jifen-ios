import SwiftUI



// MARK: - GameType Utilities (based on HomeUtils.ts)

import Foundation // For String localization potentially, or just general utilities
// Assuming GameType is part of the main 'jifen' module and thus accessible


// Timer types for quick start (navigate to Timer tab)
let quickStartTimerTypes: Set<GameType> = Set(GameCatalog.timerSelectableGameTypes)

// Colors used by the unfinished game indicator.
let GAME_GRADIENTS: [GameType: [Color]] = [
    .basketball: [Color(hex: "#EA580C"), Color(hex: "#C2410C")],
    .football: [Color(hex: "#10B981"), Color(hex: "#047857")],
    .badminton: [Color(hex: "#3B82F6"), Color(hex: "#1E40AF")],
    .pingpong: [Color(hex: "#EF4444"), Color(hex: "#B91C1C")],
    .tennis: [Color(hex: "#84CC16"), Color(hex: "#4D7C0F")],
    .volleyball: [Color(hex: "#EAB308"), Color(hex: "#A16207")],
    .checkers: [Color(hex: "#A3A3A3"), Color(hex: "#525252")],
    .boxing: [Color(hex: "#DC2626"), Color(hex: "#991B1B")],
    .billiards: [Color(hex: "#0F766E"), Color(hex: "#115E59")],
    .pickleball: [Color(hex: "#14B8A6"), Color(hex: "#0F766E")],
    .archery: [Color(hex: "#E53935"), Color(hex: "#B71C1C")],
    .guandan: [Color(hex: "#8B5CF6"), Color(hex: "#6D28D9")],
    .doudizhu: [Color(hex: "#F97316"), Color(hex: "#C2410C")],
    .mahjong: [Theme.Mahjong.tile, Theme.Mahjong.tileShade],
    .simpleScore: [Color(hex: "#6B7280"), Color(hex: "#374151")],
    .multiScoreboard: [Color(hex: "#6366F1"), Color(hex: "#4338CA")],
    .counter: [Color(hex: "#EC4899"), Color(hex: "#BE185D")],
    .stopwatch: [Color(hex: "#6B7280"), Color(hex: "#374151")],
    .go: [Color(hex: "#57534E"), Color(hex: "#292524")],
    .xiangqi: [Color(hex: "#B45309"), Color(hex: "#78350F")],
    .chess: [Color(hex: "#525252"), Color(hex: "#262626")],
]

// Quick-start card palette shared with HarmonyOS and Android.
private let QUICK_START_GRADIENTS: [GameType: [Color]] = [
    .pingpong: [Color(hex: "#D93636"), Color(hex: "#D93636")],
    .badminton: [Color(hex: "#1D4ED8"), Color(hex: "#1D4ED8")],
    .shuttlecock: [Color(hex: "#168EC8"), Color(hex: "#168EC8")],
    .squash: [Color(hex: "#E06B25"), Color(hex: "#E06B25")],
    .tennis: [Color(hex: "#6EA51B"), Color(hex: "#6EA51B")],
    .softTennis: [Color(hex: "#29A358"), Color(hex: "#29A358")],
    .padel: [Color(hex: "#8556D9"), Color(hex: "#8556D9")],
    .basketball: [Color(hex: "#DE5416"), Color(hex: "#DE5416")],
    .basketballTraining: [Color(hex: "#C16C18"), Color(hex: "#C16C18")],
    .footballShootingTraining: [Color(hex: "#388E3C"), Color(hex: "#388E3C")],
    .threeBasketball: [Color(hex: "#DE5416"), Color(hex: "#DE5416")],
    .football: [Color(hex: "#388E3C"), Color(hex: "#388E3C")],
    .football5v5: [Color(hex: "#388E3C"), Color(hex: "#388E3C")],
    .volleyball: [Color(hex: "#C28C17"), Color(hex: "#C28C17")],
    .beachVolleyball: [Color(hex: "#169BB4"), Color(hex: "#169BB4")],
    .airVolleyball: [Color(hex: "#55A041"), Color(hex: "#55A041")],
    .checkers: [Color(hex: "#43A047"), Color(hex: "#43A047")],
    .boxing: [Color(hex: "#CB3434"), Color(hex: "#CB3434")],
    .billiards: [Color(hex: "#000000"), Color(hex: "#000000")],
    .eightBall: [Color(hex: "#000000"), Color(hex: "#000000")],
    .nineBall: [Color(hex: "#D4A600"), Color(hex: "#D4A600")],
    .snooker: [Color(hex: "#4CAF50"), Color(hex: "#4CAF50")],
    .pickleball: [Color(hex: "#1A96A3"), Color(hex: "#1A96A3")],
    .archery: [Color(hex: "#1976D2"), Color(hex: "#1976D2")],
    .guandan: [Color(hex: "#7142D4"), Color(hex: "#7142D4")],
    .doudizhu: [Color(hex: "#F97316"), Color(hex: "#C2410C")],
    .shengji: [Color(hex: "#7E22CE"), Color(hex: "#7E22CE")],
    .uno: [Color(hex: "#B91C1C"), Color(hex: "#B91C1C")],
    .mahjong: [Theme.Mahjong.tile, Theme.Mahjong.tile],
    .foosball: [Color(hex: "#0EA5E9"), Color(hex: "#0369A1")],
    .simpleScore: [Color(hex: "#2DBD45"), Color(hex: "#2DBD45")],
    .multiScoreboard: [Color(hex: "#4338CA"), Color(hex: "#4338CA")],
    .counter: [Color(hex: "#C73C77"), Color(hex: "#C73C77")],
    .go: [Color(hex: "#000000"), Color(hex: "#000000")],
    .xiangqi: [Color(hex: "#972828"), Color(hex: "#972828")],
    .chess: [Color(hex: "#2563EB"), Color(hex: "#2563EB")],
]

func getQuickStartGameGradient(type: GameType) -> [Color] {
    return QUICK_START_GRADIENTS[type] ?? getGameGradient(type: type)
}

func getGameName(type: GameType) -> String {
    return type.displayName
}

func getGameIcon(type: GameType) -> String {
    return type.icon
}

func getGameGradient(type: GameType) -> [Color] {
    return GAME_GRADIENTS[type] ?? [Color(hex: "#71717A"), Color(hex: "#3F3F46")] // Default gray if not found
}

let quickStartTextTimerTypes: Set<GameType> = quickStartTimerTypes

func isQuickStartTimerType(_ type: GameType) -> Bool {
    quickStartTextTimerTypes.contains(type)
}

// MARK: - 新比赛 / 快速开始编辑 共用网格（列数、间距统一）

/// 新比赛与快速开始设置弹窗共用的网格列与间距，保证两处样式一致
enum GameTypeGridLayout {
    static let spacing: CGFloat = Theme.md
    static let horizontalPadding: CGFloat = Theme.lg * 2
    static let minItemWidth: CGFloat = 110
    static let minColumnCount: Int = 3

    static func columns(containerWidth: CGFloat) -> [GridItem] {
        let availableWidth = max(1, containerWidth - horizontalPadding)
        let estimatedCount = Int((availableWidth + spacing) / (minItemWidth + spacing))
        let columnCount = max(minColumnCount, estimatedCount)
        return Array(repeating: GridItem(.flexible(), spacing: spacing), count: columnCount)
    }
}
