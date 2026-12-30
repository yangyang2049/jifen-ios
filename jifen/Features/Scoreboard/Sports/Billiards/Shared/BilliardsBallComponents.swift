import SwiftUI

/// 台球数字球共用色板（1–8 号实色、9–15 号花色条纹复用 1–7 号主色）。
nonisolated enum BilliardsBallPalette {
    static let ballHexes: [String] = [
        "FFBC12", "2255BB", "ED3228", "803DB6",
        "FF7620", "078454", "911E2D", "121318"
    ]

    static func ballHex(_ value: Int) -> String {
        let index = (max(1, abs(value)) - 1) % ballHexes.count
        return ballHexes[index]
    }

    static func isStripe(_ value: Int) -> Bool {
        abs(value) > 8
    }

    @MainActor
    static let ballColors: [Color] = ballHexes.map { Color(hex: $0) }

    @MainActor
    static func ballColor(_ value: Int) -> Color {
        let index = (max(1, abs(value)) - 1) % ballColors.count
        return ballColors[index]
    }
}

/// 进球标记样式：手机端操作面板使用系统绿勾图标，跨设备投屏使用对齐鸿蒙的描边对勾。
enum BilliardsPottedBadgeStyle: Equatable {
    case systemCheckmark
    case projectionStroke
}

/// 台球共用数字球组件（供三人台球、双打黑八、追分九球、投屏端及历史记录共用）。
/// 负值表示已进球，自动降低饱和度/亮度并显示进球标记或归属人角标。
struct BilliardsNumberBall: View {
    let value: Int
    let diameter: CGFloat
    var interactive: Bool = false
    var selected: Bool = false
    var ownerLabel: String = ""
    var ownerColor: Color = .clear
    var prefix: String = "trio_ball"
    var pottedBadgeStyle: BilliardsPottedBadgeStyle = .systemCheckmark
    var simpleAccessibilityLabel: Bool = false
    var onPick: ((Int) -> Void)? = nil

    private var absoluteValue: Int { abs(value) }
    private var isStripe: Bool { BilliardsBallPalette.isStripe(absoluteValue) }
    private var color: Color { BilliardsBallPalette.ballColor(absoluteValue) }
    private var isPotted: Bool { value < 0 }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                if isStripe {
                    ZStack {
                        Color.white
                        color.frame(height: diameter * 0.65)
                    }
                } else {
                    color
                }
                Circle()
                    .fill(Color.white)
                    .frame(width: diameter * 0.66, height: diameter * 0.66)
                Text("\(absoluteValue)")
                    .font(.system(size: diameter * 0.43, weight: .bold))
                    .foregroundStyle(Theme.Billiards.ballNumber)
                Capsule()
                    .fill(Color.white.opacity(0.55))
                    .frame(width: diameter * 0.28, height: diameter * 0.1)
                    .rotationEffect(.degrees(-22))
                    .offset(x: -diameter * 0.16, y: -diameter * 0.32)
            }
            .frame(width: diameter, height: diameter)
            .clipShape(Circle())
            .overlay(
                Circle().stroke(
                    selected ? Theme.Billiards.selected : Color.white.opacity(0.33),
                    lineWidth: selected ? 3 : 1
                )
            )
            .saturation(isPotted ? 0.46 : 1)
            .brightness(isPotted ? -0.15 : 0)

            if isPotted && !ownerLabel.isEmpty {
                Text(ownerLabel)
                    .font(.system(size: diameter * 0.295, weight: .bold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .frame(width: diameter * 0.53, height: diameter * 0.53)
                    .background(ownerColor)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Theme.Billiards.rail, lineWidth: 1))
                    .offset(x: diameter * 0.09, y: diameter * 0.09)
            } else if isPotted {
                pottedBadge
            }
        }
        .frame(width: diameter, height: diameter)
        .contentShape(Circle())
        .onTapGesture {
            if interactive && value > 0 { onPick?(value) }
        }
        .accessibilityLabel(accessibilityText)
        .accessibilityIdentifier(simpleAccessibilityLabel ? "" : "\(prefix)_\(absoluteValue)")
    }

    @ViewBuilder
    private var pottedBadge: some View {
        switch pottedBadgeStyle {
        case .systemCheckmark:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: diameter * 0.45, weight: .bold))
                .foregroundStyle(Color.white, Theme.Billiards.selected)
                .offset(x: diameter * 0.06, y: diameter * 0.06)
        case .projectionStroke:
            let checkSize = diameter * 0.49
            ZStack {
                BilliardsPottedCheckShape()
                    .stroke(
                        Theme.Chrome.ballShade,
                        style: StrokeStyle(lineWidth: checkSize * 6.4 / 24, lineCap: .round, lineJoin: .round)
                    )
                BilliardsPottedCheckShape()
                    .stroke(
                        Theme.Billiards.selectionRing,
                        style: StrokeStyle(lineWidth: checkSize * 4.8 / 24, lineCap: .round, lineJoin: .round)
                    )
            }
            .frame(width: checkSize, height: checkSize)
        }
    }

    private var accessibilityText: String {
        if simpleAccessibilityLabel {
            return "\(absoluteValue)"
        }
        return String(format: NSLocalizedString("trio_numbered_ball", value: "Ball %1$d", comment: ""), absoluteValue)
            + (isPotted ? " " + NSLocalizedString("trio_potted", value: "Potted", comment: "") : "")
            + (ownerLabel.isEmpty ? "" : " " + ownerLabel)
    }
}

private struct BilliardsPottedCheckShape: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        var path = Path()
        path.move(to: CGPoint(x: 4 * scale, y: 12.6 * scale))
        path.addLine(to: CGPoint(x: 9.2 * scale, y: 17.6 * scale))
        path.addLine(to: CGPoint(x: 20 * scale, y: 6.5 * scale))
        return path
    }
}

/// 台球全色 / 花色球图标（供三人台球花色选择与双打黑八板面共用）。
struct BilliardsSuitBallIcon: View {
    let stripe: Bool
    let diameter: CGFloat

    var body: some View {
        ZStack {
            if stripe {
                Color.white
                Theme.Billiards.stripe.frame(height: diameter * 0.5)
            } else {
                Theme.Billiards.stripe
            }
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))
    }
}

typealias ThreePoolNumberBall = BilliardsNumberBall
typealias ThreePoolSuitBallIcon = BilliardsSuitBallIcon
