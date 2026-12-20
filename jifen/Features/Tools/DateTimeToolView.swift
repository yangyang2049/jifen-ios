//
//  DateTimeToolView.swift
//  jifen
//
//  Full-screen flip clock, aligned with the Android and HarmonyOS versions.
//

import SwiftUI

struct DateTimeToolView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GeometryReader { geometry in
            let layout = FlipClockLayoutMetrics(
                size: geometry.size,
                isPad: Theme.usesPadLayout
            )

            ZStack {
                Color(hex: "0D0D0D")
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    topBar

                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        FlipClockFace(date: context.date, layout: layout)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .padding(.bottom, Theme.padding)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden(true)
        .preferredColorScheme(.dark)
        .onAppear(perform: allowClockOrientations)
        .onDisappear {
            OrientationLock.shared.unlock()
        }
    }

    private var topBar: some View {
        HStack {
            clockToolbarButton(
                systemName: "chevron.left",
                accessibilityLabel: NSLocalizedString("back", value: "返回", comment: "Back")
            ) {
                dismiss()
            }

            Spacer()

            if UIDevice.current.userInterfaceIdiom == .phone {
                clockToolbarButton(
                    systemName: "rectangle.portrait.rotate",
                    accessibilityLabel: NSLocalizedString(
                        "rotate_display",
                        value: "旋转屏幕",
                        comment: "Rotate display"
                    )
                ) {
                    rotateScreen()
                }
            }
        }
        .padding(.horizontal, Theme.padding)
        .padding(.vertical, Theme.sm)
    }

    private func clockToolbarButton(
        systemName: String,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    private func allowClockOrientations() {
        OrientationLock.shared.lock(.allButUpsideDown)
        updateSupportedOrientations()
    }

    private func rotateScreen() {
        guard let windowScene = activeWindowScene else { return }

        let isPortrait = windowScene.effectiveGeometry.interfaceOrientation.isPortrait
        let targetMask: UIInterfaceOrientationMask = isPortrait ? .landscapeRight : .portrait
        AppAnalytics.track(.toolAction, parameters: [
            .itemID: .string("time"),
            .actionName: .string("setting_change"),
            .settingName: .string("display_orientation"),
            .settingValue: .string(isPortrait ? "landscape" : "portrait")
        ])
        OrientationLock.shared.lock(targetMask)
        updateSupportedOrientations(in: windowScene)

        windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: targetMask)) { error in
            #if DEBUG
            print("[DateTimeToolView] Failed to rotate display: \(error.localizedDescription)")
            #endif
        }
    }

    private func updateSupportedOrientations(in scene: UIWindowScene? = nil) {
        let windowScene = scene ?? activeWindowScene
        windowScene?.windows.first(where: \.isKeyWindow)?
            .rootViewController?
            .setNeedsUpdateOfSupportedInterfaceOrientations()
    }

    private var activeWindowScene: UIWindowScene? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }
}

struct FlipClockFace: View {
    let date: Date
    let layout: FlipClockLayoutMetrics
    var showShadow: Bool = true
    var hideCenterSeam: Bool = false

    let mechanical: Bool

    init(date: Date, layout: FlipClockLayoutMetrics) {
        self.mechanical = true
        self.date = date
        self.layout = layout
    }

    /// 固定尺寸横排布局（对齐安卓 DisplayIdleWaitingPanel 的 FlipClockFace 调用）。
    init(
        date: Date,
        cardWidth: CGFloat,
        cardHeight: CGFloat,
        digitGap: CGFloat,
        groupGap: CGFloat,
        showShadow: Bool = true,
        hideCenterSeam: Bool = false,
        mechanical: Bool = false
    ) {
        self.mechanical = mechanical
        self.date = date
        self.layout = FlipClockLayoutMetrics(
            cardWidth: cardWidth,
            cardHeight: cardHeight,
            digitGap: digitGap,
            groupGap: groupGap
        )
        self.showShadow = showShadow
        self.hideCenterSeam = hideCenterSeam
    }

    private var digits: [Int] {
        let components = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0
        let second = components.second ?? 0
        return [hour / 10, hour % 10, minute / 10, minute % 10, second / 10, second % 10]
    }

    var body: some View {
        Group {
            if layout.isHorizontal {
                HStack(spacing: layout.groupGap) {
                    digitPair(startingAt: 0)
                    digitPair(startingAt: 2)
                    digitPair(startingAt: 4)
                }
            } else {
                VStack(spacing: layout.groupGap) {
                    digitPair(startingAt: 0)
                    digitPair(startingAt: 2)
                    digitPair(startingAt: 4)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityTime)
    }

    private func digitPair(startingAt index: Int) -> some View {
        HStack(spacing: layout.digitGap) {
            card(digits[index])
            card(digits[index + 1])
        }
    }

    @ViewBuilder private func card(_ digit: Int) -> some View {
        if mechanical {
            MechanicalClockDigit(digit: digit, layout: layout, showShadow: showShadow)
        } else {
            FlipDigitView(
                digit: digit,
                cardWidth: layout.cardWidth,
                cardHeight: layout.cardHeight,
                showShadow: showShadow,
                hideCenterSeam: hideCenterSeam
            )
        }
    }

    private var accessibilityTime: String {
        date.formatted(date: .omitted, time: .standard)
    }
}

private struct MechanicalClockDigit: View {
    let digit: Int
    let layout: FlipClockLayoutMetrics
    let showShadow: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var previous: Int
    @State private var target: Int

    init(digit: Int, layout: FlipClockLayoutMetrics, showShadow: Bool) {
        self.digit = digit
        self.layout = layout
        self.showShadow = showShadow
        _previous = State(initialValue: digit)
        _target = State(initialValue: digit)
    }

    var body: some View {
        let old = previous
        let current = target
        let reduced = reduceMotion
        return RoundedRectangle(cornerRadius: 8)
            .fill(Color(hex: "0A0A0A"))
            .frame(width: layout.cardWidth, height: layout.cardHeight)
            .shadow(color: .black.opacity(showShadow ? 0.58 : 0), radius: 6, y: 3)
            .keyframeAnimator(initialValue: 2.0, trigger: target) { backing, turn in
                backing.overlay {
                    MechanicalPlates(layout: layout, previous: old, target: current, turn: reduced ? 2 : turn)
                }
            } keyframes: { _ in
                MoveKeyframe(0.0)
                LinearKeyframe(0.29, duration: 0.150, timingCurve: .easeIn)
                LinearKeyframe(1.0, duration: 0.190)
                LinearKeyframe(2.0, duration: 0.265)
                LinearKeyframe(1.955, duration: 0.035)
                LinearKeyframe(2.0, duration: 0.040)
            }
            .overlay { hinge }
            .onChange(of: digit) { old, new in
                previous = old
                target = new
            }
    }

    private var hinge: some View {
        let width = min(6, max(3, layout.cardWidth * 0.042))
        let pin = Capsule()
            .fill(LinearGradient(colors: [Color(hex: "252525"), Color(hex: "979797"),
                                          Color(hex: "484848"), Color(hex: "181818")],
                                 startPoint: .top, endPoint: .bottom))
            .frame(width: width, height: width * 2.55)
            .overlay { Capsule().stroke(Color(hex: "090909"), lineWidth: 0.9) }
        return ZStack {
            Color(hex: "0A0A0A").frame(height: 2)
            HStack(spacing: 0) {
                pin
                Spacer(minLength: 0)
                pin
            }.padding(.horizontal, 0.9)
        }
    }
}

private struct MechanicalPlates: View {
    let layout: FlipClockLayoutMetrics
    let previous: Int
    let target: Int
    let turn: Double

    // One quarter turn per unit. Swap faces only when the moving leaf is edge-on.
    var body: some View {
        let upper = turn < 1
        let fold = upper ? turn : 2 - turn
        let moving = turn < 2 && previous != target
        let half = layout.cardHeight / 2
        return ZStack(alignment: .top) {
            plate(target, .top)
            plate(moving ? previous : target, .bottom, shade: moving ? min(0.68, max(0, turn - 0.55)) : 0)
                .offset(y: half)
            if moving {
                plate(upper ? previous : target, upper ? .top : .bottom,
                      shade: upper ? 0 : 0.42 * fold, light: upper ? 0.16 * fold : 0)
                    .rotation3DEffect(.degrees((upper ? -90 : 90) * fold),
                                      axis: (x: 1, y: 0, z: 0), anchor: upper ? .bottom : .top,
                                      perspective: max(layout.cardWidth, half) / (5.8 * layout.cardHeight))
                    .offset(y: upper ? 0 : half)
            }
        }
        .frame(width: layout.cardWidth, height: layout.cardHeight, alignment: .top)
    }

    private func plate(_ value: Int, _ side: FlipDigitHalf.Half, shade: Double = 0, light: Double = 0) -> some View {
        FlipDigitHalf(digit: value, cardWidth: layout.cardWidth, cardHeight: layout.cardHeight,
                      panelHeight: layout.cardHeight / 2, half: side,
                      shadeOpacity: shade, highlightOpacity: light, mechanical: true)
    }
}

struct FlipDigitView: View {
    private static let seamHeight: CGFloat = 2.6
    private static let flipOutDuration: TimeInterval = 0.175
    private static let flipInDuration: TimeInterval = 0.215

    let digit: Int
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let showShadow: Bool
    let hideCenterSeam: Bool

    @State private var displayDigit: Int
    @State private var topFlapDigit: Int
    @State private var bottomFlapDigit: Int
    @State private var topFlapAngle: Double = 0
    @State private var bottomFlapAngle: Double = 0
    @State private var topShadeOpacity: Double = 0
    @State private var bottomShadeOpacity: Double = 0
    @State private var bottomHighlightOpacity: Double = 0
    @State private var hingeShadowOpacity: Double = 0
    @State private var topFlapZIndex: Double = 3
    @State private var bottomFlapZIndex: Double = 2

    init(
        digit: Int,
        cardWidth: CGFloat,
        cardHeight: CGFloat,
        showShadow: Bool = true,
        hideCenterSeam: Bool = false
    ) {
        let normalizedDigit = min(max(digit, 0), 9)
        self.digit = normalizedDigit
        self.cardWidth = cardWidth
        self.cardHeight = cardHeight
        self.showShadow = showShadow
        self.hideCenterSeam = hideCenterSeam
        _displayDigit = State(initialValue: normalizedDigit)
        _topFlapDigit = State(initialValue: normalizedDigit)
        _bottomFlapDigit = State(initialValue: normalizedDigit)
    }

    var body: some View {
        ZStack(alignment: .top) {
            FlipDigitHalf(
                digit: displayDigit,
                cardWidth: cardWidth,
                cardHeight: cardHeight,
                panelHeight: panelHeight,
                half: .top
            )
            .zIndex(0)

            FlipDigitHalf(
                digit: displayDigit,
                cardWidth: cardWidth,
                cardHeight: cardHeight,
                panelHeight: panelHeight,
                half: .bottom
            )
            .offset(y: bottomOffset)
            .zIndex(0)

            FlipDigitHalf(
                digit: topFlapDigit,
                cardWidth: cardWidth,
                cardHeight: cardHeight,
                panelHeight: panelHeight,
                half: .top,
                shadeOpacity: topShadeOpacity
            )
            .rotation3DEffect(
                .degrees(topFlapAngle),
                axis: (x: 1, y: 0, z: 0),
                anchor: .bottom,
                perspective: perspective
            )
            .zIndex(topFlapZIndex)

            FlipDigitHalf(
                digit: bottomFlapDigit,
                cardWidth: cardWidth,
                cardHeight: cardHeight,
                panelHeight: panelHeight,
                half: .bottom,
                shadeOpacity: bottomShadeOpacity,
                highlightOpacity: bottomHighlightOpacity
            )
            .rotation3DEffect(
                .degrees(bottomFlapAngle),
                axis: (x: 1, y: 0, z: 0),
                anchor: .top,
                perspective: perspective
            )
            .offset(y: bottomOffset)
            .zIndex(bottomFlapZIndex)

            if !hideCenterSeam {
                Color(hex: "0A0A0A")
                    .frame(width: cardWidth, height: Self.seamHeight)
                    .offset(y: cardHeight / 2 - Self.seamHeight / 2)
                    .zIndex(10)
            }
        }
        .frame(width: cardWidth, height: cardHeight, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .shadow(
            color: .black.opacity(showShadow ? 0.58 + hingeShadowOpacity * 0.22 : 0),
            radius: showShadow ? 6 + hingeShadowOpacity * 10 : 0,
            y: showShadow ? 3 + hingeShadowOpacity * 5 : 0
        )
        .task(id: digit) {
            await flip(to: digit)
        }
    }

    /// 半面板高度：隐藏中缝时上下留出 seam 间距（对齐安卓 hideCenterSeam 布局）。
    private var panelHeight: CGFloat {
        hideCenterSeam ? (cardHeight - Self.seamHeight) / 2 : cardHeight / 2
    }

    private var bottomOffset: CGFloat {
        hideCenterSeam ? panelHeight + Self.seamHeight : cardHeight / 2
    }

    private var perspective: CGFloat {
        1 / max(cardHeight * 3.2, 360)
    }

    @MainActor
    private func flip(to newDigit: Int) async {
        guard displayDigit != newDigit else { return }

        let oldDigit = displayDigit
        topFlapDigit = oldDigit
        bottomFlapDigit = newDigit
        topFlapAngle = 0
        bottomFlapAngle = 90
        topShadeOpacity = 0
        bottomShadeOpacity = 0.68
        bottomHighlightOpacity = 0.16
        hingeShadowOpacity = 0
        topFlapZIndex = 4
        bottomFlapZIndex = 2

        withAnimation(.timingCurve(0.55, 0.05, 0.85, 0.35, duration: Self.flipOutDuration)) {
            topFlapAngle = -90
            topShadeOpacity = 0.74
            hingeShadowOpacity = 0.32
        }

        do {
            try await Task.sleep(nanoseconds: UInt64(Self.flipOutDuration * 1_000_000_000))
        } catch {
            return
        }
        guard !Task.isCancelled else { return }

        displayDigit = newDigit
        topFlapDigit = newDigit
        topFlapAngle = 0
        topShadeOpacity = 0
        topFlapZIndex = 2
        bottomFlapZIndex = 4

        withAnimation(.timingCurve(0.12, 0.75, 0.18, 1, duration: Self.flipInDuration)) {
            bottomFlapAngle = 0
            bottomShadeOpacity = 0
            bottomHighlightOpacity = 0
            hingeShadowOpacity = 0
        }

        do {
            try await Task.sleep(nanoseconds: UInt64(Self.flipInDuration * 1_000_000_000))
        } catch {
            return
        }
        guard !Task.isCancelled else { return }
        topFlapZIndex = 3
        bottomFlapZIndex = 2
    }
}

struct FlipDigitHalf: View {
    enum Half {
        case top
        case bottom
    }

    let digit: Int
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let panelHeight: CGFloat
    let half: Half
    var shadeOpacity: Double = 0
    var highlightOpacity: Double = 0
    var mechanical = false

    var body: some View {
        ZStack(alignment: .top) {
            if mechanical {
                LinearGradient(colors: [Color(hex: half == .top ? "292929" : "1B1B1B"),
                                        Color(hex: half == .top ? "202020" : "242424")],
                               startPoint: .top, endPoint: .bottom)
            } else {
                Color(hex: "181818")
            }

            Canvas { context, size in
                let glyph = context.resolve(
                    Text(String(digit))
                        .font(.system(size: cardHeight * 0.72, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                )
                context.draw(
                    glyph,
                    at: CGPoint(
                        x: size.width / 2,
                        y: half == .top ? cardHeight / 2 : 0
                    ),
                    anchor: .center
                )
            }
            .frame(width: cardWidth, height: panelHeight)

            if shadeOpacity > 0 {
                Color.black.opacity(shadeOpacity)
            }

            if highlightOpacity > 0 {
                Color.white.opacity(highlightOpacity)
            }
        }
        .frame(width: cardWidth, height: panelHeight)
        .clipShape(halfShape)
    }

    private var halfShape: UnevenRoundedRectangle {
        switch half {
        case .top:
            UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8)
        case .bottom:
            UnevenRoundedRectangle(bottomLeadingRadius: 8, bottomTrailingRadius: 8)
        }
    }
}

struct FlipClockLayoutMetrics {
    static let mechanicalGapRatio: CGFloat = 0.116
    private static let landscapeCardAspect: CGFloat = 1.55

    let isHorizontal: Bool
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let digitGap: CGFloat
    let groupGap: CGFloat

    /// 固定卡片尺寸（宽高显式指定，横排）。
    init(cardWidth: CGFloat, cardHeight: CGFloat, digitGap: CGFloat, groupGap: CGFloat) {
        isHorizontal = true
        self.cardWidth = cardWidth
        self.cardHeight = cardHeight
        self.digitGap = digitGap
        self.groupGap = groupGap
    }

    init(size: CGSize, isPad: Bool) {
        isHorizontal = isPad || size.width > size.height

        if isHorizontal {
            groupGap = isPad ? 32 : 12

            let totalGroupSpacing = groupGap * 2
            let widthLimit = max((size.width - 48 - totalGroupSpacing) / (6 + 3 * Self.mechanicalGapRatio), 1)
            let heightLimit = max((size.height - 80) * 0.88 / Self.landscapeCardAspect, 1)
            let platformMaximum: CGFloat = isPad ? 160 : .greatestFiniteMagnitude
            cardWidth = min(widthLimit, heightLimit, platformMaximum)
            cardHeight = cardWidth * Self.landscapeCardAspect
        } else {
            groupGap = 20

            let availableWidth = max(min(size.width - 64, 340), 1)
            cardWidth = availableWidth * 0.42
            let heightLimit = max((size.height - 120 - groupGap * 2) / 3, 1)
            cardHeight = min(heightLimit, cardWidth * 1.55)
        }
        digitGap = cardWidth * Self.mechanicalGapRatio
    }
}

#if DEBUG
    #Preview {
        NavigationStack {
            DateTimeToolView()
        }
    }
#endif
