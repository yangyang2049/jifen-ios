import ScoreCore
import SwiftUI

struct RallyDoublesPanel: View {
    static let flashColor = Color(red: 1, green: 215 / 255, blue: 0).opacity(0.45)

    let court: RallyDoublesCourt
    let screenSide: MatchSide
    let size: CGSize
    let style: RallyPanelStyle
    var hasCards = false
    var breakInset: CGFloat = 0
    let score: Int
    let sets: Int
    let flashSlots: Set<Int>
    let receiverColor: Color?
    let openingCourtLocked: Bool

    private var appearance: ScoreboardAppearanceSnapshot { style.appearance }
    private var palette: ScoreboardPalette { appearance.palette }
    private var side: MatchSide { court.layout.engineSide(onScreen: screenSide) }

    var body: some View {
        let slots = court.slots(on: screenSide)
        let longest = court.doubles.playerNames.max(by: { $0.count < $1.count }) ?? ""
        let measured = style.typography(name: longest, score: "", secondary: "", size: size).nameFontSize
        let fontSize = size.width < 360 ? min(measured, max(14, size.width * 0.12)) : measured
        return CourtDoublesPlayPanel(
            slots: (slots.topPlayerIndex, slots.bottomPlayerIndex), height: size.height
        ) { slot, height in
            nameCell(slot: slot, fontSize: fontSize, height: height)
        } score: { height in
            scoreRow(height: height)
        }
    }

    private func nameCell(slot: Int, fontSize: CGFloat, height: CGFloat) -> some View {
        let doubles = court.doubles
        let name = doubles.playerName(at: slot) ?? ""
        let receiverMarkerSize = max(
            18,
            (ScoreboardLayoutMetrics.serveIndicatorSize(halfViewportSize: size) * 0.62).rounded()
        )
        let isServer = doubles.serverSlotIndex == slot
        let isReceiver = doubles.receiverSlotIndex == slot
        let showsReceiverMarker = isReceiver && receiverColor != nil
        let receiverMarkerTopOffset = max(0, (height * 0.5 - fontSize * 0.43).rounded())
        let nameColor: Color = {
            if isServer { return palette.foreground }
            if isReceiver { return palette.secondary }
            return palette.foreground.opacity(0.85)
        }()
        return ZStack {
            if flashSlots.contains(slot) {
                Self.flashColor
            }
            Text(name)
                .font(appearance.nameFont(size: fontSize, weight: .bold))
                .foregroundStyle(nameColor)
                .truncationMode(.tail)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, showsReceiverMarker ? 8 + receiverMarkerSize : 8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .overlay(alignment: screenSide == .left ? Alignment.topTrailing : Alignment.topLeading) {
            if isReceiver, let receiverColor {
                ReceiverPaddleIndicator(size: receiverMarkerSize, color: receiverColor)
                    .offset(x: screenSide == .left ? -6 : 6, y: receiverMarkerTopOffset)
                    .accessibilityIdentifier("rally_doubles_receiver_marker_\(slot)")
            }
        }
    }

    private func scoreRow(height: CGFloat) -> some View {
        let typography = style.typography(
            name: "",
            score: "\(score)",
            secondary: "\(sets)",
            size: CGSize(width: size.width, height: height),
            secondaryIsInline: true,
            referenceHeight: size.height
        )
        let mainSize = typography.scoreFontSize
        // 局分上限按实际比分区域行高约束，避免窄屏双打局分顶出分数区（对齐鸿蒙 getDoublesMainScoreFontLimit）。
        let setSize = min(
            ScoreboardLayoutMetrics.doublesSecondaryScoreFontSize(regularSize: typography.secondaryFontSize),
            ScoreboardLayoutMetrics.doublesSecondaryFontLimit(rowHeight: height)
        )
        let secondaryColumnWidth = ScoreboardLayoutMetrics.doublesSecondaryColumnWidth(
            halfViewportWidth: size.width
        )
        // 元素级取色（V2 槽位配置优先；未配置时回落旧默认）。
        let slotKey: ScoreboardStyleSlotKeyV2 = side == .left ? .sideLeft : .sideRight
        let scoreColor = appearance.elementForeground(.mainScore, slotKey: slotKey)
        let setsColor: Color = appearance.hasElementColor(.setGameScore, slotKey: slotKey)
            ? appearance.elementForeground(.setGameScore, slotKey: slotKey)
            : palette.secondary

        let main = Text("\(score)")
            .font(style.preference.font.swiftUIFont(size: mainSize))
            .foregroundStyle(scoreColor)
            .styleElementSelectable(.mainScore, slotKey: slotKey)
            .accessibilityIdentifier("rally_doubles_score_\(side == .left ? "left" : "right")")
            .accessibilityHidden(openingCourtLocked)
            .monospacedDigit()
            .minimumScaleFactor(hasCards ? 0.1 : 0.5)
            .lineLimit(1)
            .frame(maxWidth: hasCards ? nil : .infinity)
        let secondary = Text("\(sets)")
            .font(style.preference.font.swiftUIFont(size: setSize))
            .monospacedDigit()
            .foregroundStyle(setsColor)
            .styleElementSelectable(.setGameScore, slotKey: slotKey)
            .minimumScaleFactor(0.7)
            .lineLimit(1)
            .frame(width: secondaryColumnWidth)

        return HStack(spacing: 0) {
            if screenSide == .left {
                main
                secondary
            } else {
                secondary
                main
            }
        }
        .courtScore(left: screenSide == .left, enabled: hasCards, insets: .init(breakInset: breakInset))
        .padding(screenSide == .left ? .trailing : .leading, hasCards ? 0 : breakInset)
        .frame(maxWidth: .infinity)
        .frame(height: height)
    }
}
