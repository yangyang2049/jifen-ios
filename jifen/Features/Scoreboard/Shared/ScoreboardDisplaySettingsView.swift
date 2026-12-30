import ScoreCore
import SwiftUI
import UIKit

struct ScoreboardDisplaySettingsView: View {
    @Environment(\.scoreboardMatchClockSession) private var matchClockSession
    let session: ScoreboardTypographySession
    let metrics: [ScoreboardFontMetric]
    var onClose: () -> Void
    @State private var matchTimeDraft = false

    private var isLargeScreen: Bool {
        Theme.usesPadLayout
    }

    private var activeWindowGeometry: (bounds: CGRect, safeAreaInsets: UIEdgeInsets) {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first
        let window = scene?.windows.first(where: \.isKeyWindow)
            ?? scene?.windows.first
        return (window?.bounds ?? .zero, window?.safeAreaInsets ?? .zero)
    }

    var body: some View {
        GeometryReader { proxy in
            let window = activeWindowGeometry
            let extraInsets = ScoreboardOverlaySafeAreaResolver.remainingInsets(
                globalFrame: proxy.frame(in: .global),
                windowBounds: window.bounds,
                windowSafeAreaInsets: window.safeAreaInsets
            )
            let panelWidth = min(
                proxy.size.width,
                Theme.scoreboardDisplaySettingsPanelWidth(availableWidth: proxy.size.width) + extraInsets.trailing
            )
            // Transparent left tap-to-dismiss + semi-transparent right side panel.
            HStack(spacing: 0) {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: cancel)

                panelContent(extraInsets: extraInsets)
                    .accessibilityIdentifier("scoreboard_display_settings_panel")
                    .frame(width: panelWidth)
                    .frame(maxHeight: .infinity)
                    .background { Color.black.opacity(0.68).ignoresSafeArea() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            session.beginPreview()
            matchTimeDraft = matchClockSession?.isVisible ?? false
        }
        .onDisappear {
            // Applying clears the preview first; every other dismissal path is
            // a cancellation and must restore the applied preference.
            if session.previewPreference != nil {
                session.cancelPreview()
            }
        }
    }

    private func panelContent(extraInsets: EdgeInsets) -> some View {
        VStack(spacing: 18) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    if matchClockSession != nil {
                        matchTimeSection
                    }
                    fontSection
                    fontSizeSection
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 12) {
                Button(action: cancel) {
                    Text(NSLocalizedString("cancel", value: "取消", comment: ""))
                        .font(.system(size: isLargeScreen ? 20 : 17, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: isLargeScreen ? 56 : 48)
                        .background(Color.white.opacity(0.14))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Button(action: apply) {
                    Text(NSLocalizedString("apply", value: "应用", comment: ""))
                        .font(.system(size: isLargeScreen ? 20 : 17, weight: .medium))
                        .foregroundStyle(Theme.textOnPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: isLargeScreen ? 56 : 48)
                        .background(Theme.primary)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, Theme.Inset.panel)
        .padding(.trailing, Theme.Inset.panel + extraInsets.trailing)
        .padding(.top, Theme.Inset.block + extraInsets.top)
        .padding(.bottom, Theme.Inset.block + extraInsets.bottom)
    }

    private var matchTimeSection: some View {
        Toggle(isOn: $matchTimeDraft) {
            VStack(alignment: .leading, spacing: 3) {
                Text(NSLocalizedString("show_match_time", value: "显示时间", comment: ""))
                    .font(.system(size: isLargeScreen ? 18 : 15, weight: .medium))
                Text(NSLocalizedString(
                    "scoreboard_match_time_this_game_only",
                    value: "仅影响本局；下次开局仍使用项目设置。",
                    comment: ""
                ))
                .font(.system(size: isLargeScreen ? 14 : 12))
                .foregroundStyle(.white.opacity(0.7))
            }
        }
        .foregroundStyle(.white)
        .tint(Theme.primary)
        .accessibilityIdentifier("scoreboard_match_time_toggle")
    }

    private var fontSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(NSLocalizedString("scoreboard_font", value: "比分字体", comment: ""))
                .font(.system(size: isLargeScreen ? 20 : 16, weight: .medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                ForEach(ScoreboardFont.allCases) { font in
                    fontChip(font)
                }
            }
        }
    }

    private func fontChip(_ font: ScoreboardFont) -> some View {
        let selected = session.effectivePreference.font == font
        return Button {
            session.updateFont(font)
        } label: {
            VStack(spacing: 4) {
                Text("123")
                    .font(font.swiftUIFont(size: isLargeScreen ? 22 : 18, weight: .bold))
                    .foregroundStyle(.white)
                Text(font.localizedTitle)
                    .font(.system(size: isLargeScreen ? 14 : 12))
                    .foregroundStyle(selected ? .white : .white.opacity(0.72))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .frame(height: isLargeScreen ? 78 : 66)
            .background(selected ? Theme.Chrome.selection.opacity(0.28) : Color.white.opacity(0.12))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(selected ? Theme.primary : Color.white.opacity(0.12), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var fontSizeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(NSLocalizedString("scoreboard_font_size", value: "字号调节", comment: ""))
                .font(.system(size: isLargeScreen ? 20 : 16, weight: .medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 12) {
                ForEach(metrics, id: \.rawValue) { metric in
                    fontSizeRow(metric)
                }
            }

            Button {
                session.resetPreview()
            } label: {
                Text(NSLocalizedString("scoreboard_font_size_reset", value: "恢复默认", comment: ""))
                    .font(.system(size: isLargeScreen ? 18 : 16, weight: .medium))
                    // HOS app.color.app_secondary_light
                    .foregroundStyle(Theme.Chrome.highlight)
            }
            .buttonStyle(.plain)
            .padding(.leading, Theme.xs)
            .padding(.bottom, Theme.Inset.tight)
        }
    }

    private func fontSizeRow(_ metric: ScoreboardFontMetric) -> some View {
        let value = session.effectivePreference.multiplier(for: metric)
        return HStack(spacing: 12) {
            Text(metric.localizedTitle(styleID: session.styleID))
                .font(.system(size: isLargeScreen ? 20 : 16, weight: .medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)

            adjustButton(systemName: "minus") {
                updateMetric(metric, delta: -ScoreboardFontSizePolicy.step)
            }

            Text(formatMultiplier(value))
                .font(.system(size: isLargeScreen ? 22 : 17, weight: .bold))
                .foregroundStyle(.white)
                .monospacedDigit()
                .frame(width: isLargeScreen ? 72 : 54)

            adjustButton(systemName: "plus") {
                updateMetric(metric, delta: ScoreboardFontSizePolicy.step)
            }
        }
        .frame(height: isLargeScreen ? 68 : 56)
        .padding(.horizontal, Theme.xs)
    }

    private func adjustButton(systemName: String, action: @escaping () -> Void) -> some View {
        let size: CGFloat = isLargeScreen ? 52 : 40
        return Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: isLargeScreen ? 20 : 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Color.white.opacity(0.14))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private func updateMetric(_ metric: ScoreboardFontMetric, delta: Double) {
        let current = session.effectivePreference.multiplier(for: metric)
        session.updateMultiplier(current + delta, for: metric, isLargeScreen: isLargeScreen)
    }

    private func formatMultiplier(_ value: Double) -> String {
        // Align with HOS formatScoreboardFontSizeMultiplier.
        let normalized = (value / ScoreboardFontSizePolicy.step).rounded() * ScoreboardFontSizePolicy.step
        let fractionDigits = Int(round(normalized * 100)) % 10 == 0 ? 1 : 2
        return normalized.formatted(.number.precision(.fractionLength(fractionDigits))) + "×"
    }

    private func cancel() {
        session.cancelPreview()
        onClose()
    }

    private func apply() {
        if let matchClockSession {
            matchClockSession.isVisible = matchTimeDraft
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        session.applyPreview()
        onClose()
    }
}

extension View {
    /// Harmony-style side panel overlay (not a system sheet).
    func scoreboardDisplaySettingsOverlay(
        isPresented: Binding<Bool>,
        session: ScoreboardTypographySession,
        metrics: [ScoreboardFontMetric]
    ) -> some View {
        overlay {
            if isPresented.wrappedValue {
                ScoreboardDisplaySettingsView(session: session, metrics: metrics) {
                    isPresented.wrappedValue = false
                }
                .transition(.move(edge: .trailing).combined(with: .opacity))
                .zIndex(300)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: isPresented.wrappedValue)
    }
}

private extension ScoreboardFontMetric {
    func localizedTitle(styleID: ScoreboardStyleID) -> String {
        // 仅非样式编辑项目（篮球/3x3/九球/UNO/多分数板）会打开旧版字号面板。
        let isUnoOrMulti = styleID.rawValue == ScoreCore.GameType.uno.rawValue
            || styleID.rawValue == ScoreCore.GameType.multiScoreboard.rawValue
        switch self {
        case .score:
            if isUnoOrMulti {
                return NSLocalizedString("scoreboard_font_metric_main_score", value: "主分数", comment: "")
            }
            if usesTeamScorePanel(styleID) {
                return NSLocalizedString("scoreboard_font_metric_large_score", value: "大分数", comment: "")
            }
            return NSLocalizedString("scoreboard_font_metric_score", value: "主比分", comment: "")
        case .name:
            if isUnoOrMulti {
                return NSLocalizedString("scoreboard_font_metric_player_name", value: "选手名", comment: "")
            }
            if usesTeamScorePanel(styleID) {
                return NSLocalizedString("scoreboard_font_metric_team_name", value: "队名", comment: "")
            }
            return NSLocalizedString("scoreboard_font_metric_name", value: "名称", comment: "")
        case .secondary:
            switch styleID.rawValue {
            case ScoreCore.GameType.nineBall.rawValue:
                return NSLocalizedString(
                    "scoreboard_font_metric_nine_ball_secondary",
                    value: "追分详情",
                    comment: ""
                )
            default:
                return NSLocalizedString(
                    "scoreboard_font_metric_secondary",
                    value: "局分/盘分",
                    comment: ""
                )
            }
        }
    }

    /// 对齐安卓 fontSizePanelItems=TeamScore 的项目（篮球/3x3/九球）：队名 + 大分数。
    private func usesTeamScorePanel(_ styleID: ScoreboardStyleID) -> Bool {
        styleID.rawValue == ScoreCore.GameType.basketball.rawValue
            || styleID.rawValue == ScoreCore.GameType.threeBasketball.rawValue
            || styleID.rawValue == ScoreCore.GameType.nineBall.rawValue
    }
}
