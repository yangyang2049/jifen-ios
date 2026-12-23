import Combine
import CoreText
import SwiftUI

// MARK: - Three-pool visual tokens (aligned with Harmony RotationBoardView / Android ThreeBoard)

enum ThreePoolPalette {
    static let dark = Color(hex: "1D1D20")
    static let surface = Theme.scoreboardDialogSurface
    static let inset = Theme.scoreboardDialogControl
    static let light = BilliardsScoreboardPalette.secondaryText
    static let green = Color(hex: "30CE5C")
    static let rematchFill = Color(hex: "168348")
    static let selectionFill = Color(hex: "193A28")
    static let selectedTab = Color(hex: "545459")
    static let overlay = Color.black.opacity(0.30)
    static let benchDim = Color.black.opacity(0.42)
    static let badgeFill = Color.black.opacity(0.22)
    static let seatColors: [Color] = [
        Color(hex: "C62828"),
        Color(hex: "007AFF"),
        Color(hex: "128653")
    ]
    static let seatDots: [Color] = [
        Color(hex: "FB605D"),
        Color(hex: "429AFF"),
        Color(hex: "29BE80")
    ]
    static let bands = ["1–5", "6–10", "11–15"]
    static let ballColors: [Color] = [
        Color(hex: "FFBC12"), Color(hex: "2255BB"), Color(hex: "ED3228"), Color(hex: "803DB6"),
        Color(hex: "FF7620"), Color(hex: "078454"), Color(hex: "911E2D"), Color(hex: "121318")
    ]

    static func seatDot(_ seat: Int) -> Color {
        seatDots.indices.contains(seat) ? seatDots[seat] : seatDots[0]
    }

    static func seatColor(_ seat: Int) -> Color {
        seatColors.indices.contains(seat) ? seatColors[seat] : seatColors[0]
    }

    static func ballColor(_ value: Int) -> Color {
        let index = (max(1, abs(value)) - 1) % 8
        return ballColors[index]
    }
}

func threePoolBoardScale(width: CGFloat, height: CGFloat) -> CGFloat {
    max(0.7, min(2.5, min(height / 410, width / 600)))
}

func threePoolControlScale(_ boardScale: CGFloat) -> CGFloat {
    min(1.6, max(1, boardScale))
}

// MARK: - Draw timeline (mirrors scoreboard/threePool/FiveDrawTimeline.ts)

enum ThreePoolDrawTimeline {
    static let durationMs: Int = 3160
    static let landedMs: Int = 1810
    static let sparksEndMs: Int = 2270
    static let toolsMs: Int = 2220
    static let clockMs: Int = 2740

    static func elapsed(start: Int64, now: Int64) -> Int {
        if start < 0 { return 0 }
        if start == 0 { return durationMs }
        return min(durationMs, max(0, Int(now - start)))
    }

    static func progress(_ t: Int, _ from: Int, _ to: Int) -> Double {
        min(1, max(0, Double(t - from) / Double(to - from)))
    }

    static func fade(_ t: Int, _ from: Int, _ to: Int) -> Double {
        let a = progress(t, from, to)
        return a * a * (3 - 2 * a)
    }
}

// MARK: - Reusable controls

struct ThreePoolWeightedRow<Content: View>: View {
    let weights: [CGFloat]
    var spacing: CGFloat = 0
    @ViewBuilder let content: () -> Content

    var body: some View {
        ThreePoolWeightedRowLayout(weights: weights, spacing: spacing) {
            content()
        }
    }
}

private struct ThreePoolWeightedRowLayout: Layout {
    let weights: [CGFloat]
    var spacing: CGFloat = 0

    private func columnWidths(total: CGFloat, subviews: Subviews) -> [CGFloat] {
        let gaps = spacing * CGFloat(max(0, subviews.count - 1))
        var widths = [CGFloat](repeating: 0, count: subviews.count)
        var fixedTotal: CGFloat = 0
        var weightTotal: CGFloat = 0
        for index in subviews.indices {
            let weight = index < weights.count ? weights[index] : 1
            if weight > 0 {
                weightTotal += weight
            } else {
                widths[index] = subviews[index].sizeThatFits(.unspecified).width
                fixedTotal += widths[index]
            }
        }
        let available = max(0, total - gaps - fixedTotal)
        guard weightTotal > 0 else { return widths }
        for index in subviews.indices {
            let weight = index < weights.count ? weights[index] : 1
            if weight > 0 {
                widths[index] = available * weight / weightTotal
            }
        }
        return widths
    }

    private func columnHeights(widths: [CGFloat], subviews: Subviews) -> [CGFloat] {
        subviews.indices.map { index in
            subviews[index].sizeThatFits(ProposedViewSize(width: widths[index], height: nil)).height
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let idealWidth = subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width }
            + spacing * CGFloat(max(0, subviews.count - 1))
        let total = proposal.width ?? idealWidth
        let widths = columnWidths(total: total, subviews: subviews)
        let height = columnHeights(widths: widths, subviews: subviews).max() ?? 0
        return CGSize(width: total, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = columnWidths(total: bounds.width, subviews: subviews)
        let heights = columnHeights(widths: widths, subviews: subviews)
        var x = bounds.minX
        for index in subviews.indices {
            subviews[index].place(
                at: CGPoint(x: x, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(width: widths[index], height: heights[index])
            )
            x += widths[index] + spacing
        }
    }
}

struct ThreePoolActionButton: View {
    enum Kind { case normal, primary, undo }

    let label: String
    var kind: Kind = .normal
    var isActive: Bool = true
    var buttonID: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if kind == .undo {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 14, weight: .semibold))
                        .opacity(0.8)
                }
                Text(label)
                    .font(.system(size: 16, weight: kind == .undo ? .medium : .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(kind == .undo ? ThreePoolPalette.light : Color.white)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .padding(.horizontal, 8)
            .background(background)
            .clipShape(Capsule())
            .overlay(
                Capsule().strokeBorder(kind == .undo ? Color(hex: "65656B") : Color.clear, lineWidth: kind == .undo ? 1 : 0)
            )
            .opacity(isActive ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!isActive)
        .accessibilityIdentifier(buttonID)
    }

    private var background: Color {
        switch kind {
        case .primary: return ThreePoolPalette.green
        case .normal: return Color(hex: "39393D")
        case .undo: return Color.clear
        }
    }
}

struct ThreePoolNextArrows: View {
    var rack: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        HStack(spacing: -2) {
            ForEach(0..<2, id: \.self) { index in
                Image(systemName: "chevron.forward")
                    .font(.system(size: 22, weight: .semibold))
                    .opacity((index == 0 ? 0.35 : 0.7) + (pulse ? 0.3 : 0))
                    .offset(x: pulse ? 3 : 0)
                    .animation(.easeInOut(duration: pulse ? 0.28 : 0.47).delay(Double(index) * 0.12), value: pulse)
            }
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 16)
        .task(id: rack) {
            guard rack != nil, !reduceMotion else { return }
            pulse = true
            try? await Task.sleep(for: .milliseconds(280))
            pulse = false
        }
    }
}

struct ThreePoolNumberBall: View {
    let value: Int
    let diameter: CGFloat
    var interactive: Bool = false
    var selected: Bool = false
    var ownerLabel: String = ""
    var ownerColor: Color = .clear
    var prefix: String = "trio_ball"
    var onPick: ((Int) -> Void)? = nil

    private var absoluteValue: Int { abs(value) }
    private var isStripe: Bool { absoluteValue > 8 }
    private var color: Color { ThreePoolPalette.ballColor(absoluteValue) }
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
                    .foregroundStyle(Color(hex: "15171A"))
                Capsule()
                    .fill(Color.white.opacity(0.55))
                    .frame(width: diameter * 0.28, height: diameter * 0.1)
                    .rotationEffect(.degrees(-22))
                    .offset(x: -diameter * 0.16, y: -diameter * 0.32)
            }
            .frame(width: diameter, height: diameter)
            .clipShape(Circle())
            .overlay(Circle().stroke(selected ? ThreePoolPalette.green : Color.white.opacity(0.33), lineWidth: selected ? 3 : 1))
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
                    .overlay(Circle().stroke(Color(hex: "141719"), lineWidth: 1))
                    .offset(x: diameter * 0.09, y: diameter * 0.09)
            } else if isPotted {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: diameter * 0.45, weight: .bold))
                    .foregroundStyle(Color.white, ThreePoolPalette.green)
                    .offset(x: diameter * 0.06, y: diameter * 0.06)
            }
        }
        .frame(width: diameter, height: diameter)
        .contentShape(Circle())
        .onTapGesture {
            if interactive && value > 0 { onPick?(value) }
        }
        .accessibilityLabel(
            String(format: NSLocalizedString("trio_numbered_ball", value: "Ball %1$d", comment: ""), absoluteValue)
            + (isPotted ? " " + NSLocalizedString("trio_potted", value: "Potted", comment: "") : "")
            + (ownerLabel.isEmpty ? "" : " " + ownerLabel)
        )
        .accessibilityIdentifier("\(prefix)_\(absoluteValue)")
    }
}

// MARK: - Five-ball drawing overlay

private enum FiveBallRowLayout {
    static let inset: CGFloat = 4
    static let spacing: CGFloat = 3
}

private struct ThreePoolDrawOverlay: View {
    let t: Int
    let title: String
    let numbers: [Int]
    let diameter: CGFloat
    let bottom: CGFloat

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            guard w > 0, h > 0, numbers.count == 15 else { return }
            let scale = min(w / 1260, h / 570)
            let rowY = h - bottom - FiveBallRowLayout.inset - diameter / 2

            if t < 1490 {
                let alpha = ThreePoolDrawTimeline.progress(t, 85, 260)
                    * (1 - ThreePoolDrawTimeline.progress(t, 1050, 1490)) * 0.58
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: "060F1F").opacity(alpha)))
            }

            if t < 1230 {
                var burst = context
                burst.translateBy(x: w / 2, y: h / 2 + 3 * scale)
                burst.scaleBy(x: scale, y: scale)
                drawBurst(burst)
                if t > 770 {
                    let u = ThreePoolDrawTimeline.progress(t, 770, 1060)
                    let recoil = ThreePoolDrawTimeline.progress(t, 1060, 1190)
                    let x = -685 + u * 569 - pow(recoil, 0.58) * 119
                    burst.opacity = 1 - recoil
                    for i in -1...1 {
                        var speed = Path()
                        speed.addRect(CGRect(x: x - 170 + CGFloat(i * 30), y: CGFloat(i * 11), width: 140 - CGFloat(i * 30), height: 4))
                        burst.fill(speed, with: .color(Color.white.opacity(0.55)))
                    }
                    drawBall(burst, x: x, y: 0, r: 30, n: 0, spin: 0)
                    if t > 1060 {
                        let p = ThreePoolDrawTimeline.progress(t, 1060, 1230)
                        burst.opacity = 1 - p
                        let rect = CGRect(x: -83 - 154 * p, y: -154 * p, width: 308 * p, height: 308 * p)
                        burst.stroke(Path(ellipseIn: rect), with: .color(Color(hex: "FFEBB4")), lineWidth: 6 * (1 - p))
                    }
                }
            }

            if t > 950 && t < ThreePoolDrawTimeline.landedMs {
                let alpha = ThreePoolDrawTimeline.progress(t, 950, 1028)
                var flying = context
                flying.opacity = alpha
                for i in 0..<15 {
                    let pos = fiveBallFrame(i: i, t: t, width: w, height: h, scale: scale, rowY: rowY)
                    if pos.progress > 0.03 && pos.progress < 1 {
                        let tail = fiveBallFrame(i: i, t: t - 35, width: w, height: h, scale: scale, rowY: rowY)
                        var path = Path()
                        path.move(to: CGPoint(x: tail.x, y: tail.y))
                        path.addLine(to: CGPoint(x: pos.x, y: pos.y))
                        flying.stroke(path, with: .color(Color.white.opacity(0.35)), lineWidth: pos.r * 0.86)
                    }
                    if pos.landing > 0 && pos.landing < 1 {
                        let radius = pos.r + pos.landing * 18 * scale
                        let ring = CGRect(x: pos.x - radius, y: rowY - radius, width: 2 * radius, height: 2 * radius)
                        flying.stroke(Path(ellipseIn: ring), with: .color(.white.opacity(1 - pos.landing)), lineWidth: 2 * scale)
                    }
                    drawBall(flying, x: pos.x, y: pos.y, r: pos.r, n: numbers[i], spin: pos.spin)
                }
            }

            if t > 1600 {
                let p = ThreePoolDrawTimeline.progress(t, 1600, ThreePoolDrawTimeline.sparksEndMs)
                if p > 0 && p < 1 {
                    var sparks = context
                    sparks.opacity = sin(p * .pi)
                    for i in 0..<22 {
                        let sx = CGFloat(((i * 197) % 1200) + 30) / 1260 * w
                        let rise = sin(p * .pi) * Double(((i * 131) % 93) + 73)
                        let sy = rowY - (18 + rise - p * 47) * scale
                        drawSpark(sparks, x: sx, y: sy, angle: CGFloat(i) + p * 8, star: i % 3 == 0,
                                  color: i % 2 == 0 ? Color(hex: "FFE057") : Color.white, scale: scale)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func fiveBallFrame(i: Int, t: Int, width: CGFloat, height: CGFloat, scale: CGFloat, rowY: CGFloat) -> (x: CGFloat, y: CGFloat, r: CGFloat, spin: Double, progress: Double, landing: Double) {
        let seat = i / 5
        let index = i % 5
        let order = index * 3 + seat
        let end = 1360 + order * 19
        let u = ThreePoolDrawTimeline.progress(t, 1060 + order * 6, end)
        let z = ThreePoolDrawTimeline.progress(t, end, end + 139)
        let col = Int((sqrt(1 + 8 * Double(i)) - 1) / 2)
        let row = i - (col + 1) * col / 2
        let x = width / 2 + CGFloat(col * 36 - 66) * scale
        let y = height / 2 + (3 + (CGFloat(row) - CGFloat(col) / 2) * 42) * scale
        let dest = (CGFloat(seat) + 0.5) * width / 3 + (CGFloat(index) - 2) * (diameter + FiveBallRowLayout.spacing)
        let arc = sin(.pi * u) * scale
        let ease = 1 - pow(1 - u, 3)
        return (
            x: x + (dest - x) * ease + (CGFloat(index) - 2) * arc * 16,
            y: y + (rowY - y) * u * u - arc * (55 + CGFloat((i * 7) % 5) * 19) - scale * 13 * sin(z * .pi) * (1 - z),
            r: (1 - ease) * 20 * scale + ease * diameter / 2,
            spin: (1 - u) * (Double(seat - 1) * 2 + Double(index - 2) * 1.16 + 2.6),
            progress: u,
            landing: z
        )
    }

    private func drawBurst(_ source: GraphicsContext) {
        let a = ThreePoolDrawTimeline.progress(t, 130, 250) * (1 - ThreePoolDrawTimeline.progress(t, 955, 1065))
        if a <= 0 { return }
        // 标题的缩放和淡出只作用于这一层，白球沿独立轨迹撞击球堆。
        var context = source
        context.opacity = a
        let pop = 0.79 + 0.21 * a + 0.095 * sin(.pi * ThreePoolDrawTimeline.progress(t, 128, 420))
        context.scaleBy(x: pop, y: pop)
        for i in 0..<42 {
            let angle = 2 * .pi * Double(i) / 42
            let length = 415 + 96 * sin(Double(i) * 7.74 + Double(t) / 250)
            var ray = context
            ray.scaleBy(x: 1, y: 0.59)
            ray.rotate(by: .radians(angle + Double(t) * 0.0001))
            var path = Path()
            path.move(to: CGPoint(x: 152, y: -2))
            path.addLine(to: CGPoint(x: CGFloat(length), y: 0))
            path.addLine(to: CGPoint(x: 152, y: 3))
            path.closeSubpath()
            ray.fill(path, with: .color(Color(hex: "FFED92").opacity(0.28)))
        }
        for side in [-1.0, 1.0] {
            var wing = context
            wing.scaleBy(x: side, y: 1)
            var p1 = Path()
            p1.move(to: CGPoint(x: 115, y: -45))
            p1.addLine(to: CGPoint(x: 184, y: -69))
            p1.addLine(to: CGPoint(x: 175, y: -45))
            p1.addLine(to: CGPoint(x: 300, y: -67))
            p1.addLine(to: CGPoint(x: 201, y: -17))
            p1.addLine(to: CGPoint(x: 221, y: -4))
            p1.addLine(to: CGPoint(x: 129, y: 29))
            p1.closeSubpath()
            wing.fill(p1, with: .color(Color(hex: "FFCF33")))
            var p2 = Path()
            p2.move(to: CGPoint(x: 132, y: 26))
            p2.addLine(to: CGPoint(x: 276, y: 30))
            p2.addLine(to: CGPoint(x: 186, y: 55))
            p2.addLine(to: CGPoint(x: 202, y: 68))
            p2.addLine(to: CGPoint(x: 129, y: 57))
            p2.closeSubpath()
            wing.fill(p2, with: .color(.white))
            for j in 0..<3 {
                let color = j == 1 ? Color.white : Color(hex: "FFE057")
                let rect = CGRect(x: 250 + j * 34, y: -16 + 14 * j, width: 75 + j * 10, height: 6 - j)
                wing.fill(Path(rect), with: .color(color))
            }
        }
        for i in 0..<16 {
            let angle = Double(i) * 2.399 + sin(Double(t) * 0.002 + Double(i)) * 0.07
            let distance = 210 + 90 * Double(i % 4) + 28 * sin(Double(i) * 3 + Double(t) * 0.005)
            drawSpark(context, x: CGFloat(cos(angle) * distance), y: CGFloat(sin(angle) * distance * 0.44),
                      angle: CGFloat(angle) + CGFloat(t) * 0.0025, star: i % 3 == 0,
                      color: i % 2 == 0 ? .white : Color(hex: "FFE057"), scale: 1)
        }
        drawBall(context, x: -320, y: -76 + 9 * CGFloat(sin(Double(t) / 161)), r: 36, n: 1, spin: Double(t) * 0.002)
        drawBall(context, x: 301, y: 66 + 8 * CGFloat(cos(Double(t) / 149)), r: 42, n: 8, spin: -Double(t) * 0.001)
        drawBall(context, x: 192, y: -107 + 7 * CGFloat(sin(Double(t) / 116)), r: 23, n: 11, spin: -0.43)

        let english = title.count > 2
        let fontSize: CGFloat = english ? 110 : 128
        let width: CGFloat = english ? 146 : 138
        for i in 0..<2 {
            let d = ThreePoolDrawTimeline.progress(t, 144 + i * 55, 350 + i * 55)
            let text: String
            if english {
                let chars = Array(title)
                let start = i * 2
                text = start < chars.count ? String(chars[start..<min(chars.count, start + 2)]) : ""
            } else {
                let chars = Array(title)
                text = i < chars.count ? String(chars[i]) : ""
            }
            guard !text.isEmpty else { continue }
            var glyph = context
            glyph.translateBy(x: (CGFloat(i) - 0.5) * width, y: CGFloat(1 - d) * 18)
            let size = 1 + 0.13 * sin(d * .pi)
            glyph.scaleBy(x: size * (english ? 0.87 : 1), y: size)
            glyph.rotate(by: .degrees(-4.5))
            drawTitle(text, in: glyph, size: fontSize, color: i == 0 ? .white : Color(hex: "FFE057"))
        }
    }

    private func drawTitle(_ text: String, in context: GraphicsContext, size: CGFloat, color: Color) {
        let font = UIFont.systemFont(ofSize: size, weight: .semibold)
        let ink = UIColor(Color(hex: "142035"))
        let outline = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: ink, .strokeColor: ink, .strokeWidth: -6
        ]))
        let face = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: UIColor(color)
        ]))
        let bounds = CTLineGetBoundsWithOptions(face, .useGlyphPathBounds)
        context.withCGContext { cg in
            cg.scaleBy(x: 1, y: -1)
            cg.textMatrix = .identity
            cg.setLineJoin(.round)
            cg.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY - 6)
            CTLineDraw(outline, cg)
            cg.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY)
            CTLineDraw(outline, cg)
            cg.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY)
            CTLineDraw(face, cg)
        }
    }

    private func drawSpark(_ context: GraphicsContext, x: CGFloat, y: CGFloat, angle: CGFloat, star: Bool, color: Color, scale: CGFloat) {
        var layer = context
        layer.translateBy(x: x, y: y)
        layer.rotate(by: .radians(Double(angle)))
        layer.scaleBy(x: scale, y: scale)
        if star {
            var p = Path()
            p.move(to: CGPoint(x: 0, y: -13)); p.addLine(to: CGPoint(x: 3, y: -3))
            p.addLine(to: CGPoint(x: 11, y: 0)); p.addLine(to: CGPoint(x: 3, y: 3))
            p.addLine(to: CGPoint(x: 0, y: 13)); p.addLine(to: CGPoint(x: -3, y: 3))
            p.addLine(to: CGPoint(x: -11, y: 0)); p.addLine(to: CGPoint(x: -3, y: -3))
            p.closeSubpath()
            layer.fill(p, with: .color(color))
        } else {
            layer.fill(Path(CGRect(x: -4, y: -9, width: 8, height: 18)), with: .color(color))
        }
    }

    private func drawBall(_ context: GraphicsContext, x: CGFloat, y: CGFloat, r radius: CGFloat, n: Int, spin: Double) {
        // 用球槽的固定字号绘制，再整体缩放，避免飞行途中每帧重新排版 15 个球号。
        let r = diameter / 2
        let scale = radius / r
        var layer = context
        layer.translateBy(x: x, y: y)
        layer.rotate(by: .radians(spin))
        layer.scaleBy(x: scale, y: scale)
        let fill = n == 0 ? Color.white : ThreePoolPalette.ballColor(n)
        let circle = Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
        layer.fill(circle, with: .color(n > 8 ? .white : fill))
        if n > 8 {
            var stripe = layer
            stripe.clip(to: circle)
            stripe.fill(Path(CGRect(x: -r, y: -r * 0.65, width: r * 2, height: r * 1.3)), with: .color(fill))
        }
        if n > 0 {
            layer.fill(Path(ellipseIn: CGRect(x: -r * 0.66, y: -r * 0.66, width: r * 1.32, height: r * 1.32)), with: .color(.white))
            layer.draw(
                Text("\(n)")
                    .font(.system(size: r * 0.86, weight: .bold))
                    .foregroundStyle(Color(hex: "15171A")),
                at: CGPoint(x: 0, y: 0),
                anchor: .center
            )
            layer.stroke(circle, with: .color(.white.opacity(0.33)), lineWidth: 1)
            layer.rotate(by: .radians(-spin))
            layer.translateBy(x: -r * 0.32, y: -r * 0.64)
            layer.rotate(by: .degrees(-22))
            let highlight = CGRect(x: -r * 0.28, y: -r * 0.1, width: r * 0.56, height: r * 0.2)
            layer.fill(Capsule().path(in: highlight), with: .color(.white.opacity(0.55)))
        }
    }
}

// MARK: - Main board

struct ThreePoolBoardView<BoardTools: View>: View {
    let names: [String]
    let scores: [Int]
    let bench: Int
    let breaker: Int
    let rack: Int
    let startMs: Int64
    let endMs: Int64
    let winner: Int
    var rematch = false
    let controls: Bool
    let trio: Bool
    let trioFive: Bool
    let trioShootingBlack: Bool
    let trioOpener: Int
    let trioGroups: [Int]
    let trioBalls: [Int]
    let trioRanks: [Int]
    let drawAt: Int64
    let undoEnabled: Bool
    let topRightUndo: Bool
    let rackLabel: String
    let summaryLabel: String
    let benchLabel: String
    let winsLabel: String
    let breakLabel: String
    let recordsLabel: String
    let backLabel: String
    let menuLabel: String
    let editLabel: String
    let undoLabel: String
    let positionLabel: String
    let waitingLabel: String
    let solidLabel: String
    let stripeLabel: String
    let shootingBlackLabel: String
    let placeLabel: String
    let onNumber: (Int) -> Void
    let onSeat: (Int) -> Void
    let onRecords: () -> Void
    let onBack: () -> Void
    let onMenu: () -> Void
    let onTopRight: () -> Void
    @ViewBuilder let boardTools: () -> BoardTools

    @State private var boardScale: CGFloat = 1
    @State private var boardWidth: CGFloat = 0
    @State private var drawMs: Int = ThreePoolDrawTimeline.durationMs
    @State private var clockNow: Int64 = Int64(Date().timeIntervalSince1970 * 1_000)

    private let timer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let scale = threePoolBoardScale(width: width, height: height)
            let control = threePoolControlScale(scale)
            let gap = 16 * scale
            let touch = 48 * control

            ZStack(alignment: .top) {
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { seat in
                        seatColumn(seat: seat, width: width, scale: scale, control: control, gap: gap, touch: touch)
                    }
                }
                .frame(width: width, height: height)

                if drawAt > 0 && drawMs >= 0 && drawMs < ThreePoolDrawTimeline.sparksEndMs && trioBalls.count == 15 {
                    ThreePoolDrawOverlay(
                        t: drawMs,
                        title: NSLocalizedString("trio_draw_title", value: "抽球", comment: ""),
                        numbers: trioBalls,
                        diameter: ballSize(seatWidth: width / 3, control: control),
                        bottom: controls ? touch + gap * 1.85 : gap
                    )
                    .frame(width: width, height: height)
                }

                topClockPill(width: width, scale: scale, gap: gap)
                    .opacity(clockFade)
                    .offset(y: CGFloat(clockFade - 1) * 10 * scale)

                if controls {
                    cornerControls(scale: scale, control: control, gap: gap, touch: touch)
                        .opacity(toolsFade)

                    boardTools()
                        .frame(width: width, height: height)
                        .opacity(toolsFade)
                        .offset(y: CGFloat(1 - toolsFade) * 24 * scale)
                }
            }
            .frame(width: width, height: height)
            .background(Color.black)
            .onAppear {
                boardScale = scale
                boardWidth = width
                syncDraw()
                clockNow = nowMs()
            }
            .onChange(of: width) { _, newValue in boardWidth = newValue }
            .onChange(of: scale) { _, newValue in boardScale = newValue }
            .onChange(of: drawAt) { _, _ in syncDraw() }
            .onReceive(timer) { date in
                clockNow = Int64(date.timeIntervalSince1970 * 1_000)
                if drawAt > 0 {
                    let elapsed = clockNow < drawAt ? -1 : ThreePoolDrawTimeline.elapsed(start: drawAt, now: clockNow)
                    if elapsed != drawMs {
                        if elapsed >= ThreePoolDrawTimeline.durationMs {
                            drawMs = ThreePoolDrawTimeline.durationMs
                        } else if drawMs != elapsed {
                            drawMs = elapsed
                        }
                    }
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
    }

    private func nowMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1_000) }

    private func syncDraw() {
        if drawAt <= 0 {
            drawMs = ThreePoolDrawTimeline.durationMs
        } else {
            let now = nowMs()
            drawMs = now < drawAt ? -1 : ThreePoolDrawTimeline.elapsed(start: drawAt, now: now)
        }
    }

    private var toolsFade: Double {
        if drawAt <= 0 { return 1 }
        return ThreePoolDrawTimeline.fade(drawMs, ThreePoolDrawTimeline.toolsMs, 2860)
    }

    private var clockFade: Double {
        if drawAt <= 0 { return 1 }
        return ThreePoolDrawTimeline.fade(drawMs, ThreePoolDrawTimeline.clockMs, ThreePoolDrawTimeline.durationMs)
    }

    private func ballSize(seatWidth: CGFloat, control: CGFloat) -> CGFloat {
        max(16, min(42 * control, (seatWidth - 34) / 5))
    }

    private func nameFontSize(width: CGFloat, scale: CGFloat) -> CGFloat {
        let base = 36 * scale
        return width > 0 ? max(15, min(base, width * 0.2)) : base
    }

    private func scoreFontSize(seat: Int, width: CGFloat, scale: CGFloat) -> CGFloat {
        let digits = max(1, "\(scores[safe: seat] ?? 0)".count)
        let base = (trioBalls.count > 0 ? 124 : 150) * scale
        if width <= 0 { return base }
        return max(24, min(base, (width * 0.8) / (CGFloat(digits) * 0.62)))
    }

    private func isBench(_ seat: Int) -> Bool {
        endMs < 0 && seat == bench
    }

    private func seatLabel(_ seat: Int) -> String {
        if trio && endMs < 0 { return "" }
        if isBench(seat) { return benchLabel }
        if endMs >= 0 && trio && trioFive && scores.allSatisfy({ $0 == 0 }) { return "" }
        let top = max(scores[safe: 0] ?? 0, scores[safe: 1] ?? 0, scores[safe: 2] ?? 0)
        if winner == seat || (endMs >= 0 && (scores[safe: seat] ?? 0) == top) { return winsLabel }
        return ""
    }

    private func badgeText(_ seat: Int) -> String {
        if !trioFive {
            guard seat == breaker else { return "" }
            if trioShootingBlack { return shootingBlackLabel }
            let suit = trioGroups[safe: seat] ?? -1
            if suit == 0 { return solidLabel }
            if suit == 1 { return stripeLabel }
            return ""
        }
        let rank = trioRanks[safe: seat] ?? -1
        if rank >= 0 {
            return placeLabel.replacingOccurrences(of: "%1$d", with: "\(rank + 1)")
        }
        let group = trioGroups[safe: seat] ?? -1
        return group >= 0 && group < ThreePoolPalette.bands.count ? ThreePoolPalette.bands[group] : waitingLabel
    }

    private func clockText() -> String {
        let drawing = drawAt > 0 && drawMs < ThreePoolDrawTimeline.durationMs
        let now: Int64 = drawing
            ? drawAt + Int64(ThreePoolDrawTimeline.durationMs)
            : (endMs >= 0 ? endMs : clockNow)
        let elapsed = max(Int64(0), now - startMs)
        let total = Int(elapsed / 1000)
        return String(format: "%02d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60)
    }

    @ViewBuilder
    private func seatColumn(seat: Int, width: CGFloat, scale: CGFloat, control: CGFloat, gap: CGFloat, touch: CGFloat) -> some View {
        let seatWidth = width / 3
        let topInset = touch + gap
        let ballDiameter = ballSize(seatWidth: seatWidth, control: control)
        let hasBallGroup = trioBalls.count == 15 && endMs < 0
        let bottomInset: CGFloat = {
            if hasBallGroup {
                return (controls ? topInset : 0) + ballDiameter + 33 * control
            }
            return trio && endMs < 0 ? topInset + 39 * scale : topInset
        }()

        ZStack(alignment: .bottom) {
            ThreePoolPalette.seatColor(seat)
            if isBench(seat) {
                ThreePoolPalette.benchDim
            }

            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    if endMs < 0 && seat == breaker {
                        Image("ic_snooker_cue")
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                            .foregroundStyle(Color.white)
                            .frame(width: 34 * scale, height: 34 * scale)
                            .accessibilityLabel(breakLabel)
                    }
                    Text(names[safe: seat] ?? "")
                        .font(.system(size: nameFontSize(width: seatWidth, scale: scale), weight: .bold))
                        .foregroundStyle(isBench(seat) ? Color.white.opacity(0.72) : Color.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(1)
                    if endMs < 0 && trioBalls.count == 15 && (trioRanks[safe: seat] ?? -1) >= 0 {
                        Text(badgeText(seat))
                            .font(.system(size: 13 * control, weight: .medium))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(ThreePoolPalette.badgeFill)
                            .clipShape(Capsule())
                    }
                }
                .frame(width: seatWidth, height: 64 * scale)

                Text("\(scores[safe: seat] ?? 0)")
                    .font(.system(size: scoreFontSize(seat: seat, width: seatWidth, scale: scale), weight: .bold, design: .rounded))
                    .foregroundStyle(isBench(seat) ? Color.white.opacity(0.72) : Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
            .padding(.horizontal, 10)
            .padding(.top, topInset)
            .padding(.bottom, bottomInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if hasBallGroup {
                let balls = Array(trioBalls[(seat * 5)..<min(trioBalls.count, seat * 5 + 5)])
                HStack(spacing: FiveBallRowLayout.spacing) {
                    ForEach(Array(balls.enumerated()), id: \.offset) { _, value in
                        ThreePoolNumberBall(
                            value: value,
                            diameter: ballDiameter,
                            interactive: controls && seat == breaker && drawMs >= ThreePoolDrawTimeline.durationMs,
                            prefix: "trio_ball",
                            onPick: { n in onNumber(n) }
                        )
                        .opacity(drawMs < ThreePoolDrawTimeline.landedMs ? 0 : 1)
                    }
                }
                .padding(FiveBallRowLayout.inset)
                .background(ThreePoolPalette.badgeFill)
                .clipShape(Capsule())
                .overlay(
                    Capsule().strokeBorder(seat == breaker ? Color.white.opacity(0.85) : Color.clear, lineWidth: 1.5)
                )
                .padding(.bottom, controls ? touch + gap * 1.85 : gap)
                .opacity(ThreePoolDrawTimeline.fade(drawMs, 1100, 1330))
                .onTapGesture {}
            } else if trio && endMs < 0 && (trioFive || !badgeText(seat).isEmpty) {
                HStack(spacing: 7 * control) {
                    if trioFive {
                        Text(positionLabel.replacingOccurrences(of: "%1$d", with: "\(((seat - trioOpener + 3) % 3) + 1)"))
                            .font(.system(size: 13 * control))
                            .foregroundStyle(Color.white)
                    }
                    if !badgeText(seat).isEmpty {
                        if trioFive {
                            Color(hex: "C7C7CC").frame(width: 1, height: 14 * control)
                        }
                        if !trioFive && trioShootingBlack {
                            ThreePoolNumberBall(value: 8, diameter: 15 * control, prefix: "trio_black_badge")
                        } else if !trioFive {
                            suitBall(seat: seat, control: control)
                        }
                        Text(badgeText(seat))
                            .font(.system(size: 14 * control, weight: .medium))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                    }
                }
                .padding(.horizontal, 12 * control)
                .padding(.vertical, 6 * control)
                .background(trioFive ? ThreePoolPalette.badgeFill : (badgeText(seat).isEmpty ? Color.clear : Color(hex: "B3101722")))
                .clipShape(Capsule())
                .overlay(
                    Capsule().strokeBorder(
                        !trioFive && !badgeText(seat).isEmpty ? Color.white.opacity(0.9) : Color.clear,
                        lineWidth: 1.5
                    )
                )
                .padding(.bottom, controls ? touch + gap * 1.5 : gap)
                .accessibilityIdentifier("trio_badge_\(seat)")
                .onTapGesture {}
            }

            if !seatLabel(seat).isEmpty {
                Text(seatLabel(seat))
                    .font(.system(size: 18 * scale, weight: .medium))
                    .foregroundStyle(Color.white)
                    .padding(.bottom, gap * 1.55)
            }
        }
        .frame(width: seatWidth)
        .frame(maxHeight: .infinity)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture {
            if controls && endMs < 0 && !isBench(seat) {
                onSeat(seat)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("rotation_seat_\(seat)")
    }

    @ViewBuilder
    private func suitBall(seat: Int, control: CGFloat) -> some View {
        ZStack {
            if (trioGroups[safe: seat] ?? -1) == 1 {
                Color.white
                Color(hex: "EBA017").frame(height: 15 * control * 0.65)
            } else {
                Color(hex: "EBA017")
            }
        }
        .frame(width: 15 * control, height: 15 * control)
        .clipShape(Circle())
        .rotationEffect(.degrees(-18))
    }

    @ViewBuilder
    private func topClockPill(width: CGFloat, scale: CGFloat, gap: CGFloat) -> some View {
        let compact = width < 700
        HStack(spacing: gap * (compact ? 0.5 : 0.65)) {
            if controls {
                Image(systemName: "list.bullet.rectangle")
                    .font(.system(size: 14 * scale, weight: .semibold))
                    .foregroundStyle(Color.white)
                Color.white.opacity(0.35).frame(width: 1, height: 14 * scale)
            }
            Text(endMs < 0 ? rackLabel : summaryLabel)
                .font(.system(size: 15 * scale))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .truncationMode(.tail)
            if rematch && endMs < 0 {
                Text(NSLocalizedString("rotation_rematch_tag", value: "续战", comment: ""))
                    .font(.system(size: 12 * scale, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .padding(.horizontal, 8 * scale)
                    .padding(.vertical, 2 * scale)
                    .background(ThreePoolPalette.rematchFill, in: Capsule())
            }
            Text(clockText())
                .font(.system(size: 15 * scale, weight: .medium).monospacedDigit())
                .foregroundStyle(Color.white)
                .fixedSize()
        }
        .padding(.horizontal, compact ? gap * 0.8 : gap)
        .padding(.vertical, gap * 0.5)
        .background(ThreePoolPalette.overlay)
        .clipShape(Capsule())
        .padding(.top, gap * 0.7)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("rotation_records")
        .onTapGesture {
            if controls { onRecords() }
        }
    }

    @ViewBuilder
    private func cornerControls(scale: CGFloat, control: CGFloat, gap: CGFloat, touch: CGFloat) -> some View {
        VStack {
            HStack {
                Spacer()
                cornerButton(
                    icon: topRightUndo ? "arrow.uturn.backward" : "pencil",
                    label: topRightUndo ? undoLabel : editLabel,
                    control: control,
                    touch: touch,
                    dimmed: topRightUndo && !undoEnabled
                ) {
                    if !topRightUndo || undoEnabled { onTopRight() }
                }
            }
            Spacer()
            HStack {
                cornerButton(icon: "chevron.left", label: backLabel, control: control, touch: touch) {
                    onBack()
                }
                Spacer()
                cornerButton(icon: "ellipsis", label: menuLabel, control: control, touch: touch) {
                    onMenu()
                }
                .accessibilityIdentifier("scoreboard_menu_button")
            }
        }
        .padding(gap)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(true)
    }

    private func cornerButton(icon: String, label: String, control: CGFloat, touch: CGFloat, dimmed: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18 * control, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: 42 * control, height: 42 * control)
                .background(ThreePoolPalette.overlay)
                .clipShape(Circle())
                .frame(width: touch, height: touch)
                .contentShape(Rectangle())
                .opacity(dimmed ? 0.45 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

extension ThreePoolBoardView where BoardTools == EmptyView {
    static func rotation(
        names: [String], scores: [Int], bench: Int, breaker: Int, rack: Int,
        start: Int64, end: Int64?, winner: Int?, rematch: Bool,
        onSeat: ((Int) -> Void)? = nil,
        onRecords: @escaping () -> Void = {},
        onBack: @escaping () -> Void = {},
        onMenu: @escaping () -> Void = {},
        onEdit: @escaping () -> Void = {}
    ) -> Self {
        Self(
            names: names, scores: scores, bench: bench, breaker: breaker, rack: rack,
            startMs: start, endMs: end ?? -1, winner: winner ?? -1,
            rematch: rematch, controls: onSeat != nil,
            trio: false,
            trioFive: true,
            trioShootingBlack: false,
            trioOpener: 0,
            trioGroups: [-1, -1, -1],
            trioBalls: [],
            trioRanks: [-1, -1, -1],
            drawAt: 0,
            undoEnabled: rack > 1,
            topRightUndo: false,
            rackLabel: threePoolLocalizedFormat("rotation_rack", "第 %1$d 局", arguments: [rack]),
            summaryLabel: NSLocalizedString("rotation_summary", value: "整场结算", comment: ""),
            benchLabel: NSLocalizedString("rotation_bench", value: "轮休", comment: ""),
            winsLabel: NSLocalizedString("rotation_wins_short", value: "胜", comment: ""),
            breakLabel: NSLocalizedString("rotation_break", value: "开球", comment: ""),
            recordsLabel: NSLocalizedString("rotation_records", value: "本场记录", comment: ""),
            backLabel: NSLocalizedString("back", value: "返回", comment: ""),
            menuLabel: NSLocalizedString("three_pool_menu", value: "更多", comment: ""),
            editLabel: NSLocalizedString("rotation_edit", value: "修改名称", comment: ""),
            undoLabel: NSLocalizedString("rotation_previous", value: "撤销上一局", comment: ""),
            positionLabel: NSLocalizedString("trio_position", value: "第 %1$d 位", comment: ""),
            waitingLabel: NSLocalizedString("trio_waiting", value: "待分配", comment: ""),
            solidLabel: NSLocalizedString("trio_solid", value: "全色", comment: ""),
            stripeLabel: NSLocalizedString("trio_stripe", value: "花色", comment: ""),
            shootingBlackLabel: NSLocalizedString("trio_shooting_black", value: "打黑八", comment: ""),
            placeLabel: NSLocalizedString("trio_place", value: "第 %1$d 名", comment: ""),
            onNumber: { _ in },
            onSeat: onSeat ?? { _ in },
            onRecords: onRecords,
            onBack: onBack,
            onMenu: onMenu,
            onTopRight: onEdit
        ) { EmptyView() }
    }
}
