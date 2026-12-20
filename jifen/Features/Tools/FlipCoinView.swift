//
//  FlipCoinView.swift
//  jifen
//
//  Native flip coin tool with the shared 3D coin renderer
//

import ScoreCore
import SwiftUI

struct FlipCoinView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var isFlipping = false
    @State private var currentSide: FlipCoinSide = .heads
    @State private var flipHistory: [FlipCoinResult] = []
    @State private var headsCount = 0
    @State private var tailsCount = 0
    @State private var rotationAngle: Double = 0
    @State private var coinPositionY: CGFloat = 0
    @State private var coinScale: CGFloat = 1.0
    @State private var showHint = false
    @State private var showEnterToast = false
    @State private var flipTimer: Timer?

    private let hintShownKey = "flip_coin_hint_shown"
    var body: some View {
        ZStack {
            Theme.backgroundColor.ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    flipCoin()
                }

            // Keep the native toss position and size; the renderer draws both faces.
            GeometryReader { geometry in
                ZStack {
                    ZStack {
                        CoinWebView(rotationAngle: rotationAngle)
                            .allowsHitTesting(false)
                    }
                    .frame(width: 336, height: 336)
                    .contentShape(Circle())
                    .onTapGesture {
                        flipCoin()
                    }
                    .offset(y: coinPositionY)
                    .scaleEffect(coinScale)
                    .position(x: geometry.size.width / 2, y: geometry.size.height / 2)

                    // Floating results overlay
                    VStack {
                        Spacer()

                        // Hint text (only show once across app installation)
                        if !isFlipping && headsCount + tailsCount == 0 && showHint && !showEnterToast {
                            Text(NSLocalizedString("tap_to_flip", comment: "Tap to flip coin"))
                                .font(.system(size: 18))
                                .foregroundColor(Theme.textSecondary)
                                .padding(.bottom, 100)
                        }

                        // Statistics at bottom center (horizontal layout) - floating
                        if headsCount + tailsCount > 0 {
                            HStack(spacing: 20) {
                                HStack(spacing: 40) {
                                    // Heads count
                                    VStack(spacing: 4) {
                                        Text(NSLocalizedString("heads", comment: "Heads"))
                                            .font(.system(size: 12))
                                            .foregroundColor(Theme.textSecondary)
                                        Text("\(headsCount)")
                                            .font(.system(size: 20, weight: .bold))
                                            .foregroundColor(Theme.goldText)
                                    }

                                    // Tails count
                                    VStack(spacing: 4) {
                                        Text(NSLocalizedString("tails", comment: "Tails"))
                                            .font(.system(size: 12))
                                            .foregroundColor(Theme.textSecondary)
                                        Text("\(tailsCount)")
                                            .font(.system(size: 20, weight: .bold))
                                            .foregroundColor(Theme.goldText)
                                    }

                                    // Total count
                                    VStack(spacing: 4) {
                                        Text(NSLocalizedString("total", comment: "Total"))
                                            .font(.system(size: 12))
                                            .foregroundColor(Theme.textSecondary)
                                        Text("\(headsCount + tailsCount)")
                                            .font(.system(size: 20, weight: .bold))
                                            .foregroundColor(Theme.textPrimary)
                                    }
                                }

                                // 统计与清空之间用竖分隔线，对齐安卓 FlipCoinScreen 的卡片内布局。
                                Rectangle()
                                    .fill(Theme.divider)
                                    .frame(width: 1, height: 36)

                                // 清空是破坏性操作：纯图标按钮（无胶囊底色），红色传达危险语义。
                                // SF Symbols 没有扫帚，图标取自 Lucide 的 broom；
                                // 热区 44pt 不小于系统最小值，图标本身不随热区放大。
                                Button(action: clearHistory) {
                                    Image("ic_broom")
                                        .renderingMode(.template)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 20, height: 20)
                                        .foregroundColor(Theme.destructiveText)
                                }
                                .buttonStyle(.plain)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                                .accessibilityLabel(NSLocalizedString("clear", comment: "Clear flip coin history"))
                            }
                            .padding(.horizontal, Theme.lg)
                            .padding(.vertical, Theme.spacing)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(Theme.appCardBackground)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(Theme.divider.opacity(0.6), lineWidth: 1)
                            )
                            .padding(.bottom, Theme.lg)
                        }

                        // Hidden logs section (takes space but invisible initially)
                        VStack(spacing: 8) {
                            // Recent flips display (hidden but maintains space)
                            if flipHistory.count > 0 {
                                VStack(spacing: 8) {
                                    Text(NSLocalizedString("flip_coin_recent", value: "最近抛掷", comment: ""))
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundColor(Theme.textSecondary)

                                    // Show last 5 flips
                                    HStack(spacing: 12) {
                                        ForEach(flipHistory.prefix(5)) { result in
                                            ZStack {
                                                Circle()
                                                    .fill(result.side == .heads ? Color(hex: "FFD700") : Color(hex: "E5C158"))
                                                    .frame(width: 32, height: 32)
                                                    .opacity(0.8)

                                                Image(systemName: result.side == .heads ? "star.fill" : "laurel.leading")
                                                    .font(.system(size: 16, weight: .semibold))
                                                    .foregroundColor(Color(hex: "8B6914"))
                                            }
                                        }
                                    }
                                }
                                .opacity(0) // Hidden but maintains layout space
                                .frame(height: 60) // Fixed height to prevent shifting
                            }
                        }
                        .padding(.bottom, 20)
                    }
                }
            }

            if showEnterToast {
                ToastView(
                    message: NSLocalizedString(
                        "tap_to_flip",
                        value: "Tap the screen to flip the coin",
                        comment: "Tap the screen to flip the coin"
                    )
                )
                .transition(.opacity)
                .zIndex(2)
                .allowsHitTesting(false)
            }
        }
        .toolbar(DuoToolLayout.isDuo ? .visible : .hidden, for: .navigationBar)
        .overlay(alignment: .topLeading) {
            if !DuoToolLayout.isDuo {
                FloatingBackButton { dismiss() }
                    .padding(.leading, Theme.padding)
                    .padding(.top, Theme.xs)
            }
        }
        .onAppear {
            checkAndShowHint()
        }
        .task {
            showEnterToast = true
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            showEnterToast = false
        }
        .onDisappear {
            flipTimer?.invalidate()
            flipTimer = nil
        }
    }
    
    private func checkAndShowHint() {
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: hintShownKey) {
            showHint = true
            defaults.set(true, forKey: hintShownKey)
        } else {
            showHint = false
        }
    }
    
    private func flipCoin() {
        guard !isFlipping else { return }

        AppAnalytics.track(.toolAction, parameters: [
            .itemID: .string("flip_coin"),
            .actionName: .string("flip")
        ])

        isFlipping = true
        VibrationManager.shared.vibrateMedium()
        SoundManager.shared.playSound("flip_coin")

        let finalResult: FlipCoinSide = Bool.random() ? .heads : .tails
        let isHeads: Bool = (finalResult == .heads)
        let totalDuration: TimeInterval = 2.0

        // Integer rotations so coin lands flat (0° or 180°), aligned with Watch
        let rotationCount = Int.random(in: 4...6)
        let finalAngle: Double = isHeads
            ? Double(rotationCount) * 360.0
            : Double(rotationCount) * 360.0 + 180.0

        let startAngle = rotationAngle
        var targetAngle = finalAngle
        while targetAngle <= startAngle {
            targetAngle += 360.0
        }
        let minRotation = Double(rotationCount) * 360.0
        while (targetAngle - startAngle) < minRotation {
            targetAngle += 360.0
        }

        let startTime = Date()
        let maxHeight: CGFloat = -200

        flipTimer?.invalidate()
        flipTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { timer in
            let elapsed = Date().timeIntervalSince(startTime)
            let progress = min(elapsed / totalDuration, 1.0)
            let easeProgress = 1.0 - pow(1.0 - progress, 3)

            rotationAngle = startAngle + (targetAngle - startAngle) * easeProgress
            coinPositionY = -4 * maxHeight * CGFloat(progress) * CGFloat(progress - 1)
            coinScale = 1.0 + 0.25 * sin(progress * .pi)

            if progress >= 1.0 {
                timer.invalidate()
                flipTimer = nil
                isFlipping = false

                rotationAngle = targetAngle
                coinPositionY = 0
                coinScale = 1.0
                currentSide = isHeads ? .heads : .tails

                if isHeads {
                    headsCount += 1
                } else {
                    tailsCount += 1
                }
                flipHistory.insert(FlipCoinResult(side: isHeads ? .heads : .tails, timestamp: Date()), at: 0)
                if flipHistory.count > 20 {
                    flipHistory = Array(flipHistory.prefix(20))
                }
                AppAnalytics.track(.toolAction, parameters: [
                    .itemID: .string("flip_coin"),
                    .actionName: .string("result"),
                    .result: .string(AnalyticsResult.success.rawValue),
                    .outcome: .string(isHeads ? "heads" : "tails")
                ])
            }
        }
    }
    
    private func clearHistory() {
        flipHistory = []
        headsCount = 0
        tailsCount = 0
        VibrationManager.shared.vibrateLight()
        AppAnalytics.track(.toolAction, parameters: [
            .itemID: .string("flip_coin"),
            .actionName: .string("reset")
        ])
    }
}

#Preview {
    NavigationStack {
        FlipCoinView()
    }
}
