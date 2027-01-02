import ScoreCore
import SwiftUI

struct TennisEditRowStyle {
    let font: ScoreboardFont
    let palette: ScoreboardPalette
    let controlSize: CGFloat?
    let labelFontSize: CGFloat?
}

struct TennisEditAdjustRow: View {
    let style: TennisEditRowStyle
    let label: String
    let value: String
    let fontSize: CGFloat
    let canDecrement: Bool
    var useSecondaryColor = false
    var labelHorizontalOffset: CGFloat = 0
    let onDecrement: () -> Void
    let onIncrement: () -> Void

    var body: some View {
        let resolvedLabelFontSize = style.labelFontSize ?? (Theme.usesPadLayout ? 20 : 12)
        return HStack(spacing: Theme.usesPadLayout ? 20 : 10) {
            tennisEditControl(
                systemName: "minus",
                enabled: canDecrement,
                size: style.controlSize,
                action: onDecrement
            )
            Text(value)
                .font(style.font.swiftUIFont(size: fontSize, weight: .bold))
                .sharedScoreSize(fontSize, enabled: !useSecondaryColor)
                .foregroundStyle(useSecondaryColor
                    ? style.palette.secondary
                    : style.palette.foreground)
                .monospacedDigit()
                .lineLimit(1)
                .frame(minWidth: Theme.usesPadLayout ? 100 : 70)
            tennisEditControl(
                systemName: "plus",
                enabled: true,
                size: style.controlSize,
                action: onIncrement
            )
        }
        .scoreboardEditControlRow()
        .overlay {
            if !label.isEmpty {
                Text(label)
                    .font(.system(size: resolvedLabelFontSize, weight: .bold))
                    .foregroundStyle(style.palette.secondary)
                    .offset(x: labelHorizontalOffset)
                    .allowsHitTesting(false)
            }
        }
    }

    private func tennisEditControl(
        systemName: String,
        enabled: Bool,
        size: CGFloat? = nil,
        action: @escaping () -> Void
    ) -> some View {
        let visualSize = size ?? (Theme.usesPadLayout ? 48 : 36)
        let hitTargetSize = size == nil
            ? visualSize
            : max(ScoreboardConstants.minimumTouchTarget, visualSize)
        return Button(action: {
            // 对齐安卓 ScoreEditAdjustRows：编辑面板 ± 按钮轻震反馈。
            VibrationManager.shared.vibrateLight()
            action()
        }) {
            Image(systemName: systemName)
                .font(.system(size: Theme.usesPadLayout ? 22 : 17, weight: .bold))
                .foregroundStyle(style.palette.foreground)
                .frame(width: visualSize, height: visualSize)
                .background(Circle().fill(Color.black.opacity(enabled ? 0.24 : 0.1)))
        }
        .frame(width: hitTargetSize, height: hitTargetSize)
        .contentShape(Rectangle())
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }
}
