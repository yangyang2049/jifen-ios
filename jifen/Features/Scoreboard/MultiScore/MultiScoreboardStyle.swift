import SwiftUI
import UIKit

/// Appearance is shared across orientations and kept separate from match rules and scores.
nonisolated struct MultiScoreboardStyle: Codable, Equatable, Sendable {
    enum Mode: String, Codable, CaseIterable, Sendable {
        case solid
        case colorful

        var title: String {
            NSLocalizedString("multi_score_style_\(rawValue)", comment: "Multi-player board color mode")
        }
    }

    enum SolidColor: String, Codable, CaseIterable, Sendable {
        case ink, graphite, paper, mist, forest, jade, navy, lake, violet, rose, clay, olive

        var hex: String {
            switch self {
            case .ink: return "16191D"
            case .graphite: return "434B56"
            case .paper: return "F4F3EF"
            case .mist: return "CFD9DD"
            case .forest: return "153A31"
            case .jade: return "237A67"
            case .navy: return "163853"
            case .lake: return "356CA5"
            case .violet: return "5D437F"
            case .rose: return "964858"
            case .clay: return "A05E3B"
            case .olive: return "796332"
            }
        }

        var title: String {
            NSLocalizedString("multi_score_color_\(rawValue)", comment: "Named solid scoreboard background")
        }

        var foregroundHex: String {
            let dark = "191D22"
            let light = "F7F8FA"
            return ScoreboardStyleColorMath.contrastRatio(dark, hex)
                > ScoreboardStyleColorMath.contrastRatio(light, hex) ? dark : light
        }
    }

    // Keep the existing appearance for users who have never selected a style.
    static let `default` = Self(mode: .colorful, solidColor: .ink)
    static let colorfulPalette = [
        "EF4444", "3B82F6", "22C55E", "F59E0B", "A855F7", "EC4899",
        "14B8A6", "F97316", "6366F1", "84CC16", "06B6D4", "E11D48"
    ]

    var mode: Mode
    var solidColor: SolidColor

    /// 多人计分 / UNO 没有主题入口：彩色只按 12 色调色板取色，不受积分板主题影响。
    func backgroundHex(index: Int) -> String {
        if mode == .solid { return solidColor.hex }
        return Self.colorfulPalette[max(0, index) % Self.colorfulPalette.count]
    }

    var foregroundHex: String { mode == .solid ? solidColor.foregroundHex : "FFFFFF" }

    /// 样式行右侧文案：彩色显示「彩色」，纯色显示具体色名。
    var selectionTitle: String { mode == .solid ? solidColor.title : Mode.colorful.title }

    /// Use existing V2 resolved panel/text colors, so receivers need no new protocol fields.
    @MainActor
    func displayStyle(appearance: ScoreboardDisplayAppearance, players: [ScoreboardDisplayPlayer]) -> ScoreboardDisplayStyle {
        var style = appearance.style ?? ScoreboardDisplayStyle(appearance: appearance)
        style.panels = players.enumerated().map { index, player in
            .init(slotKey: "player_\(index)", participantId: player.id,
                  backgroundColor: "#" + backgroundHex(index: index))
        }
        let colors = players.indices.map {
            ScoreboardDisplayStyle.TextColor(slotKey: "player_\($0)", color: "#" + foregroundHex)
        }
        style.elements = ["mainScore", "playerName", "teamName"].map {
            .init(elementKey: $0, textColors: colors)
        }
        return style
    }
}

/// 设置页样式行右侧的小圆点：纯色显示当前色，彩色显示彩虹渐变。
struct MultiScoreboardStyleDot: View {
    let style: MultiScoreboardStyle

    var body: some View {
        Group {
            if style.mode == .solid {
                Circle().fill(Color(hex: style.solidColor.hex))
            } else {
                Circle().fill(AngularGradient(
                    gradient: Gradient(colors: ["E53935", "FDD835", "43A047", "1E88E5", "8E24AA", "E53935"].map { Color(hex: $0) }),
                    center: .center
                ))
            }
        }
        .frame(width: SetupTokens.accessoryIcon, height: SetupTokens.accessoryIcon)
        .overlay(Circle().strokeBorder(SetupTokens.subtleBorder, lineWidth: SetupTokens.hairline))
        .accessibilityHidden(true)
    }
}

struct MultiScoreboardStylePicker: View {
    enum PreviewLayout: Equatable, Sendable {
        case nineGrid
        case mahjongFourSeat

        static func forGameType(_ gameType: GameType) -> PreviewLayout {
            gameType == .mahjong ? .mahjongFourSeat : .nineGrid
        }
    }

    @Binding var style: MultiScoreboardStyle
    var previewLayout: PreviewLayout = .nineGrid
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let split = size.width >= 540 && size.height < 620 && size.width > size.height
            AdaptiveSetupDialogLayout(maxHeight: size.height) {
                SetupDialogSecondaryTitle(
                    title: NSLocalizedString("multi_score_style", comment: "Scoreboard style")
                )
            } content: { maxHeight in
                if split {
                    let width = (min(size.width, 700) - 2 * Theme.lg - Theme.md) / 2
                    HStack(spacing: Theme.md) {
                        ScrollView { palette(width: width, split: true) }
                            .frame(width: width)
                        preview.frame(width: width)
                    }
                    .frame(height: min(maxHeight, 260))
                    .frame(maxWidth: .infinity)
                } else {
                    AdaptiveSetupDialogScrollView(maxHeight: maxHeight) {
                        VStack(spacing: Theme.md) {
                            preview
                            palette(width: size.width - Theme.lg * 2, split: false)
                        }
                        .padding(.horizontal, Theme.lg)
                        .padding(.vertical, Theme.sm)
                    }
                }
            } actions: {
                Button { dismiss() } label: {
                    Text(NSLocalizedString("done", value: "完成", comment: "Done"))
                        .font(SetupDialogActionMetrics.confirmFont)
                        .foregroundStyle(Theme.textOnPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: SetupDialogActionMetrics.height)
                        .background(Theme.primary, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("multi_score_style_done")
                .padding(.horizontal, Theme.lg)
                .padding(.top, Theme.sm)
                .padding(.bottom, Theme.md)
                .background(Theme.dialogSurfaceBackground)
            }
        }
        .background(Theme.dialogSurfaceBackground)
        // 合并色板后固定弹窗高度，切换彩色/纯色时完成按钮与内容不跳动。
        .compactSetupSheet(height: 540)
    }

    /// 彩色与 12 纯色合并为一张色板：首项「彩色」+ 12 纯色圆点。
    private func palette(width: CGFloat, split: Bool) -> some View {
        let count = paletteColumnCount(width: width, split: split)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: SetupTokens.small), count: count), spacing: Theme.sm) {
            colorfulButton
            ForEach(MultiScoreboardStyle.SolidColor.allCases, id: \.self) { color in
                colorButton(color)
            }
        }
        .accessibilityIdentifier("multi_score_style_palette")
    }

    private func paletteColumnCount(width: CGFloat, split: Bool) -> Int {
        // Keep long localized words readable instead of orphaning their last letters.
        let longestWord = ([MultiScoreboardStyle.Mode.colorful.title] + MultiScoreboardStyle.SolidColor.allCases.map(\.title))
            .flatMap { $0.split(whereSeparator: { $0.isWhitespace || $0 == "-" }) }
            .map { (String($0) as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: Theme.fontCaption)]).width }
            .max() ?? 0
        let available = max(1, width)
        // 13 项避免 6+6+1 孤行，优先 5 列（5+5+3）或 4/3 列。
        for count in (split ? [5, 4, 3, 2] : [5, 4, 3, 2]) {
            if (available - CGFloat(count - 1) * SetupTokens.small) / CGFloat(count) >= max(SetupTokens.accessory + Theme.xs * 2, longestWord + Theme.sm) {
                return count
            }
        }
        return 2
    }

    private var preview: some View {
        Group {
            switch previewLayout {
            case .nineGrid:
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Inset.fine), count: 3), spacing: Theme.Inset.fine) {
                    ForEach(Array([8, 12, 6, 4, 9, 16, 7, 2, 11].enumerated()), id: \.offset) { index, score in
                        Text("\(score)")
                            .font(SetupTokens.paletteScore)
                            .foregroundStyle(Color(hex: style.foregroundHex))
                            .frame(maxWidth: .infinity)
                            .frame(height: SetupTokens.previewCellHeight)
                            .background(Color(hex: style.backgroundHex(index: index)))
                    }
                }
            case .mahjongFourSeat:
                let seats = [
                    NSLocalizedString("mahjong_seat_east", value: "东", comment: ""),
                    NSLocalizedString("mahjong_seat_south", value: "南", comment: ""),
                    NSLocalizedString("mahjong_seat_west", value: "西", comment: ""),
                    NSLocalizedString("mahjong_seat_north", value: "北", comment: "")
                ]
                let scores = [24, -8, 12, -28]
                let dealerLabel = NSLocalizedString("mahjong_seat_dealer", value: "庄", comment: "")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Inset.fine), count: 2), spacing: Theme.Inset.fine) {
                    ForEach(0..<4, id: \.self) { index in
                        let score = scores[index]
                        VStack(spacing: SetupTokens.tight) {
                            HStack(spacing: SetupTokens.tight) {
                                Text(seats[index])
                                    .font(SetupTokens.captionSelected)
                                if index == 0 {
                                    Text(dealerLabel)
                                        .font(SetupTokens.microBadge)
                                        .padding(.horizontal, SetupTokens.badgeInset)
                                        .padding(.vertical, Theme.Inset.fine)
                                        .background(Color(hex: style.foregroundHex).opacity(0.22), in: Capsule())
                                }
                            }
                            Text((score > 0 ? "+" : "") + String(score))
                                .font(SetupTokens.paletteScore)
                        }
                        .foregroundStyle(Color(hex: style.foregroundHex))
                        .frame(maxWidth: .infinity)
                        .lineLimit(1).minimumScaleFactor(SetupTokens.tightFit)
                        .frame(height: SetupTokens.previewCellHeight * 1.5)
                        .background(Color(hex: style.backgroundHex(index: index)))
                    }
                }
            }
        }
        .background(Color(hex: style.foregroundHex).opacity(SetupTokens.previewBackgroundOpacity))
        .clipShape(RoundedRectangle(cornerRadius: Theme.sm))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(style.mode.title)
        .accessibilityIdentifier(previewLayout == .mahjongFourSeat ? "mahjong_style_preview" : "multi_score_style_preview")
    }

    /// 彩色圆点：与安卓 MahjongRuleEditor 同一组六色环形渐变。
    private var colorfulButton: some View {
        let selected = style.mode == .colorful
        let gradientColors = ["E53935", "FDD835", "43A047", "1E88E5", "8E24AA", "E53935"]
        return Button { style.mode = .colorful } label: {
            VStack(spacing: SetupTokens.small) {
                ZStack {
                    Circle().fill(AngularGradient(
                        gradient: Gradient(colors: gradientColors.map { Color(hex: $0) }),
                        center: .center
                    ))
                    Circle().strokeBorder(SetupTokens.paletteOutline, lineWidth: SetupTokens.hairline)
                    if selected {
                        Image(systemName: "checkmark")
                            .font(SetupTokens.detailEmphasis)
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: SetupTokens.accessory, height: SetupTokens.accessory)
                .padding(Theme.xs)
                .overlay {
                    Circle().strokeBorder(selected ? Theme.primary : Theme.transparent, lineWidth: SetupTokens.selectionBorder)
                }
                Text(MultiScoreboardStyle.Mode.colorful.title)
                    .font(SetupTokens.caption)
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: SetupTokens.swatchMinHeight, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(MultiScoreboardStyle.Mode.colorful.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("multi_score_style_color_colorful")
    }

    private func colorButton(_ color: MultiScoreboardStyle.SolidColor) -> some View {
        let selected = style.mode == .solid && style.solidColor == color
        return Button { style = MultiScoreboardStyle(mode: .solid, solidColor: color) } label: {
            VStack(spacing: SetupTokens.small) {
                ZStack {
                    Circle().fill(Color(hex: color.hex))
                    Circle().strokeBorder(SetupTokens.paletteOutline, lineWidth: SetupTokens.hairline)
                    if selected {
                        Image(systemName: "checkmark")
                            .font(SetupTokens.detailEmphasis)
                            .foregroundStyle(Color(hex: color.foregroundHex))
                    }
                }
                .frame(width: SetupTokens.accessory, height: SetupTokens.accessory)
                .padding(Theme.xs)
                .overlay {
                    Circle().strokeBorder(selected ? Theme.primary : Theme.transparent, lineWidth: SetupTokens.selectionBorder)
                }
                Text(color.title)
                    .font(SetupTokens.caption)
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: SetupTokens.swatchMinHeight, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(color.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("multi_score_style_color_\(color.rawValue)")
    }
}
