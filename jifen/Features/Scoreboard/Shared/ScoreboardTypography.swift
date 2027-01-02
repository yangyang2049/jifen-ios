import Observation
import ScoreCore
import SwiftUI
import UIKit

struct ScoreboardStyleIdentity: Equatable, Sendable {
    let slot: ScoreboardStyleSlot

    static func forTeam(_ team: TeamID) -> Self {
        Self(slot: team == .team0 ? .team0 : .team1)
    }

    static let center = Self(slot: .center)
}

enum ScoreboardFont: String, CaseIterable, Identifiable, Codable, Sendable {
    case `default` = "default"
    case monospaced = "monospaced"
    case sevenSegment = "seven_segment"
    case sports = "sports"

    /// Persisted iOS names remain compatible; transport names follow Android/HarmonyOS.
    init?(displayCode: String) {
        switch displayCode {
        case "digital", "harmony_digit": self = .monospaced
        case "teko": self = .sports
        default:
            guard let font = Self(rawValue: displayCode) else { return nil }
            self = font
        }
    }

    var wireCode: String {
        switch self {
        case .monospaced: "digital"
        case .sports: "teko"
        default: rawValue
        }
    }

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .default:
            return NSLocalizedString("scoreboard_font_default", value: "默认", comment: "")
        case .monospaced:
            return NSLocalizedString("scoreboard_font_monospaced", value: "等宽数字", comment: "")
        case .sevenSegment:
            return NSLocalizedString("scoreboard_font_seven_segment", value: "LED数字", comment: "")
        case .sports:
            return NSLocalizedString("scoreboard_font_sports", value: "运动", comment: "")
        }
    }

    var postScriptName: String? {
        switch self {
        case .default: return nil
        case .monospaced: return "Menlo-Bold"
        case .sevenSegment: return "Segment7"
        case .sports: return "Teko-Light_SemiBold"
        }
    }

    func swiftUIFont(size: CGFloat, weight: Font.Weight = .bold) -> Font {
        switch self {
        case .default:
            return .system(size: size, weight: weight)
        case .monospaced:
            return .system(size: size, weight: weight, design: .monospaced)
        case .sevenSegment, .sports:
            if let postScriptName, UIFont(name: postScriptName, size: size) != nil {
                return .custom(postScriptName, size: size)
            }
            return .system(size: size, weight: weight, design: .monospaced)
        }
    }
}

nonisolated struct ScoreboardStyleID: RawRepresentable, Hashable, Codable, Sendable {
    let rawValue: String

    nonisolated init(rawValue: String) {
        self.rawValue = rawValue
    }

    init(gameType: GameType) {
        self.init(rawValue: gameType.canonicalScoreboardIdentifier)
    }

    nonisolated init(scoreCoreGameType: ScoreCore.GameType) {
        self.init(rawValue: scoreCoreGameType.rawValue)
    }

    /// Launchable scoreboard entries. Timer tools intentionally do not
    /// participate in scoreboard typography storage.
    static let registeredEntryGameTypes: [GameType] = [
        .pingpong, .badminton, .shuttlecock, .squash, .tennis, .softTennis, .padel, .basketball, .threeBasketball, .basketballTraining,
        .football, .football5v5, .footballShootingTraining, .volleyball, .beachVolleyball, .airVolleyball,
        .archery, .boxing, .billiards, .eightBall, .nineBall, .snooker,
        .pickleball, .guandan, .doudizhu, .shengji, .uno, .foosball,
        .simpleScore, .multiScoreboard
    ]

    /// Includes the independent singles/doubles styles used by ScoreCore.
    static let registeredScoreboardStyles: Set<ScoreboardStyleID> = Set(
        ScoreCore.GameType.allCases.map(ScoreboardStyleID.init(scoreCoreGameType:))
    )
}

struct ScoreboardTypographyPreference: Codable, Equatable, Sendable {
    var font: ScoreboardFont
    var scoreMultiplier: Double
    var nameMultiplier: Double
    var secondaryMultiplier: Double
    var elementMultipliers: [String: Double]? = nil

    static func `default`(font: ScoreboardFont) -> ScoreboardTypographyPreference {
        ScoreboardTypographyPreference(
            font: font,
            scoreMultiplier: 1,
            nameMultiplier: 1,
            secondaryMultiplier: 1
        )
    }

    func multiplier(for metric: ScoreboardFontMetric) -> Double {
        switch metric {
        case .score: return scoreMultiplier
        case .name: return nameMultiplier
        case .secondary: return secondaryMultiplier
        }
    }

    mutating func setMultiplier(_ value: Double, for metric: ScoreboardFontMetric) {
        switch metric {
        case .score: scoreMultiplier = value
        case .name: nameMultiplier = value
        case .secondary: secondaryMultiplier = value
        }
    }

    func multiplier(for element: ScoreboardStyleElementKeyV2) -> Double {
        if let value = elementMultipliers?[element.rawValue] { return value }
        switch element {
        case .mainScore: return scoreMultiplier
        case .teamName, .playerName: return nameMultiplier
        case .setScore, .gameScore, .setGameScore, .matchTitle: return secondaryMultiplier
        }
    }

    var resolvedElementMultipliers: [String: Double] {
        Dictionary(uniqueKeysWithValues: ScoreboardStyleElementKeyV2.allCases.map { ($0.rawValue, multiplier(for: $0)) })
    }

    func resolved(for styleID: ScoreboardStyleID) -> ScoreboardTypographyPreference {
        var copy = self
        let keys = ScoreboardStyleV2Registry.capabilities(for: styleID)?.elementKeys ?? []
        copy.scoreMultiplier = multiplier(for: ScoreboardStyleElementKeyV2.mainScore)
        copy.nameMultiplier = multiplier(for: keys.contains(.playerName) && !keys.contains(.teamName) ? .playerName : .teamName)
        let secondary: ScoreboardStyleElementKeyV2 = keys.contains(.gameScore)
            ? .gameScore : (keys.contains(.setGameScore) && !keys.contains(.setScore) ? .setGameScore : .setScore)
        copy.secondaryMultiplier = multiplier(for: secondary)
        return copy
    }

    func normalized(isLargeScreen: Bool) -> ScoreboardTypographyPreference {
        var copy = self
        for metric in ScoreboardFontMetric.allCases {
            copy.setMultiplier(
                ScoreboardFontSizePolicy.normalized(multiplier(for: metric), isLargeScreen: isLargeScreen),
                for: metric
            )
        }
        copy.elementMultipliers = elementMultipliers?.mapValues {
            ScoreboardFontSizePolicy.normalized($0, isLargeScreen: isLargeScreen)
        }
        return copy
    }
}

@Observable
final class ScoreboardTypographySession {
    private(set) var styleID: ScoreboardStyleID
    private(set) var appliedPreference: ScoreboardTypographyPreference
    private(set) var previewPreference: ScoreboardTypographyPreference?
    private var resetRequested = false

    init(
        styleID: ScoreboardStyleID,
        preferences: PreferencesManager = .shared
    ) {
        self.styleID = styleID
        self.appliedPreference = preferences.scoreboardTypography(for: styleID)
    }

    var effectivePreference: ScoreboardTypographyPreference {
        (previewPreference ?? appliedPreference).resolved(for: styleID)
    }

    func switchStyleID(
        _ newStyleID: ScoreboardStyleID,
        preferences: PreferencesManager = .shared
    ) {
        guard styleID != newStyleID else {
            reload(preferences: preferences)
            return
        }
        styleID = newStyleID
        previewPreference = nil
        resetRequested = false
        appliedPreference = preferences.scoreboardTypography(for: newStyleID)
    }

    func reload(preferences: PreferencesManager = .shared) {
        guard previewPreference == nil else { return }
        appliedPreference = preferences.scoreboardTypography(for: styleID)
    }

    func beginPreview() {
        guard previewPreference == nil else { return }
        previewPreference = appliedPreference
        resetRequested = false
    }

    func updateFont(_ font: ScoreboardFont) {
        beginPreview()
        previewPreference?.font = font
        resetRequested = false
    }

    func updateMultiplier(_ value: Double, for metric: ScoreboardFontMetric, isLargeScreen: Bool) {
        beginPreview()
        previewPreference?.setMultiplier(
            ScoreboardFontSizePolicy.normalized(value, isLargeScreen: isLargeScreen),
            for: metric
        )
        resetRequested = false
    }

    func updateElementMultiplier(_ value: Double, for element: ScoreboardStyleElementKeyV2, isLargeScreen: Bool) {
        beginPreview()
        guard var preview = previewPreference else { return }
        if preview.elementMultipliers == nil {
            preview.elementMultipliers = preview.resolvedElementMultipliers
        }
        preview.elementMultipliers?[element.rawValue] = ScoreboardFontSizePolicy.normalized(value, isLargeScreen: isLargeScreen)
        previewPreference = preview
        resetRequested = false
    }

    func resetPreview(preferences: PreferencesManager = .shared) {
        previewPreference = .default(font: preferences.resolvedDefaultScoreboardFont)
        resetRequested = true
    }

    func cancelPreview() {
        previewPreference = nil
        resetRequested = false
    }

    func applyPreview(preferences: PreferencesManager = .shared) {
        guard let previewPreference else { return }
        if resetRequested {
            preferences.resetScoreboardTypography(for: styleID)
            appliedPreference = .default(font: preferences.resolvedDefaultScoreboardFont)
        } else {
            let normalized = previewPreference.normalized(isLargeScreen: Theme.usesPadLayout)
            preferences.setScoreboardTypography(normalized, for: styleID)
            appliedPreference = normalized
        }
        self.previewPreference = nil
        resetRequested = false
    }
}

struct ScoreboardAppearanceSnapshot: Equatable {
    let theme: ScoreboardTheme
    let styleProfileV2: ScoreboardStyleProfileV2
    let font: ScoreboardFont
    let keepScreenOn: Bool
    let immersiveMode: Bool
    let touchGuard: Bool
    let doubleTapSubtract: Bool

    static func current(
        styleID: ScoreboardStyleID? = nil,
        _ preferences: PreferencesManager = .shared
    ) -> ScoreboardAppearanceSnapshot {
        let resolvedStyleID = styleID ?? ScoreboardStyleID(rawValue: "default")
        let font = styleID.map { preferences.scoreboardTypography(for: $0).font }
            ?? preferences.resolvedDefaultScoreboardFont
        let profile = preferences.scoreboardStyleProfileV2(for: resolvedStyleID)
        let profileTheme = ScoreboardTheme(rawValue: profile.themeCode)
        return ScoreboardAppearanceSnapshot(
            theme: profileTheme ?? ScoreboardTheme(rawValue: preferences.scoreboardTheme) ?? .defaultTheme,
            styleProfileV2: profile,
            font: font,
            keepScreenOn: preferences.keepScoreboardScreenOn,
            immersiveMode: preferences.scoreboardImmersiveEnabled,
            touchGuard: preferences.scoreboardTouchGuardEnabled,
            doubleTapSubtract: preferences.scoreboardDoubleTapSubtractEnabled
        )
    }

    var palette: ScoreboardPalette {
        theme.palette.applying(styleProfileV2)
    }

    // MARK: V2 渲染取色（对齐安卓渲染读 profile 槽位化字段）

    /// 元素级文字色：V2 元素配置优先；缺失时回落面板级解析色（含 auto 对比）。
    /// slotKey 为逻辑侧（.sideLeft/.sideRight），渲染端负责换边重映射。
    func elementForeground(
        _ elementKey: ScoreboardStyleElementKeyV2,
        slotKey: ScoreboardStyleSlotKeyV2
    ) -> Color {
        Color(hex: styleProfileV2.resolvedElementTextHex(elementKey, slotKey: slotKey))
    }

    /// 元素是否配置过 V2 文字色。未配置时渲染端应保持旧默认（如 70% 透明度）。
    func hasElementColor(
        _ elementKey: ScoreboardStyleElementKeyV2,
        slotKey: ScoreboardStyleSlotKeyV2
    ) -> Bool {
        styleProfileV2.elements?.first(where: { $0.elementKey == elementKey })?
            .textColors.first(where: { $0.slotKey == slotKey }) != nil
    }

    /// 发球指示器颜色（未配置时回落默认绿 30D158）。
    func nameFont(size: CGFloat, weight: Font.Weight = .bold) -> Font {
        ScoreboardNameFont.font(code: styleProfileV2.nameFontCode, inherited: font, size: size, weight: weight)
    }

    var serverIndicatorColor: Color {
        Color(hex: styleProfileV2.serverIndicatorColorHex ?? "30D158")
    }
}

enum ScoreboardFontMetric: String, CaseIterable, Sendable {
    case score
    case name
    case secondary
}

enum ScoreboardFontSizePolicy {
    static let step = 0.05

    static func range(isLargeScreen: Bool) -> ClosedRange<Double> {
        isLargeScreen ? 0.7 ... 1.5 : 0.8 ... 1.5
    }

    static func normalized(_ value: Double, isLargeScreen: Bool) -> Double {
        let limits = range(isLargeScreen: isLargeScreen)
        let stepped = (value / step).rounded() * step
        return min(limits.upperBound, max(limits.lowerBound, stepped))
    }
}

enum ScoreboardOverlaySafeAreaResolver {
    static func remainingInsets(
        globalFrame: CGRect,
        windowBounds: CGRect,
        windowSafeAreaInsets: UIEdgeInsets
    ) -> EdgeInsets {
        EdgeInsets(
            top: max(0, windowSafeAreaInsets.top - globalFrame.minY),
            leading: max(0, windowSafeAreaInsets.left - globalFrame.minX),
            bottom: max(0, windowSafeAreaInsets.bottom - max(0, windowBounds.maxY - globalFrame.maxY)),
            trailing: max(0, windowSafeAreaInsets.right - max(0, windowBounds.maxX - globalFrame.maxX))
        )
    }
}

/// Only scores with the same role on the current board share a point size.
/// Bench players in a rotation have a separate, intentionally smaller row.
nonisolated enum ScoreTier: Hashable, Sendable {
    case main, bench
}

nonisolated enum ScoreGroupFit {
    static func limit(points: CGFloat, natural: CGSize, available: CGSize) -> CGFloat? {
        guard points > 0, natural.width > 0, natural.height > 0,
              available.width > 0, available.height > 0 else { return nil }
        return points * min(1, available.width / natural.width, available.height / natural.height)
    }

    static func merge(_ sizes: inout [ScoreTier: CGFloat], _ cells: [ScoreTier: CGFloat]) {
        sizes.merge(cells, uniquingKeysWith: min)
    }
}

private enum ScoreSizeKey: EnvironmentKey, PreferenceKey {
    static let defaultValue: [ScoreTier: CGFloat] = [:]

    static func reduce(value: inout [ScoreTier: CGFloat], nextValue: () -> [ScoreTier: CGFloat]) {
        ScoreGroupFit.merge(&value, nextValue())
    }
}

private struct ScoreSizeGroup: ViewModifier {
    @State private var sizes: [ScoreTier: CGFloat] = [:]

    func body(content: Content) -> some View {
        content
            .environment(\.linkedScoreSizes, sizes)
            .onPreferenceChange(ScoreSizeKey.self) { sizes = $0 }
            .transformPreference(ScoreSizeKey.self) { $0 = [:] }
    }
}

private struct SharedScoreLabel: ViewModifier {
    @Environment(\.linkedScoreSizes) private var sizes
    let points: CGFloat
    let tier: ScoreTier

    func body(content: Content) -> some View {
        // Measure the proposed slot independently of the group result. Only the
        // invisible placeholder can compress in the stack. The visible label uses
        // the exact SwiftUI glyphs, weight and digit features at a single scale.
        content.lineLimit(1).minimumScaleFactor(0.001).hidden()
            .overlay {
                GeometryReader { slot in
                    content.fixedSize().hidden()
                        .overlay {
                            GeometryReader { natural in
                                if let limit = ScoreGroupFit.limit(
                                    points: points, natural: natural.size, available: slot.size
                                ) {
                                    content.fixedSize()
                                        .scaleEffect(min(sizes[tier] ?? limit, limit) / points)
                                        .preference(key: ScoreSizeKey.self, value: [tier: limit])
                                }
                            }
                        }
                        .position(x: slot.size.width / 2, y: slot.size.height / 2)
                }
            }
    }
}

private extension EnvironmentValues {
    var linkedScoreSizes: [ScoreTier: CGFloat] {
        get { self[ScoreSizeKey.self] }
        set { self[ScoreSizeKey.self] = newValue }
    }
}

extension View {
    func scoreSizeGroup() -> some View {
        modifier(ScoreSizeGroup())
    }

    @ViewBuilder
    func sharedScoreSize(_ size: CGFloat, tier: ScoreTier = .main, enabled: Bool = true) -> some View {
        if enabled {
            modifier(SharedScoreLabel(points: size, tier: tier))
        } else {
            minimumScaleFactor(0.5)
        }
    }
}
