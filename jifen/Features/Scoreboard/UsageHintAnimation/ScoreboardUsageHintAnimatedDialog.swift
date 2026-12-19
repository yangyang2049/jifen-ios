import ScoreCore
import SwiftUI

/// 动画分页版使用说明弹窗。交互口径（与 HTML 演示稿一致）：
/// - 每页动画播一遍停在末帧，轻点画面重播本页；
/// - 导航行 = 左箭头（首页禁用）· 居中圆点 · 右箭头；
/// - 首次打开：底部无「知道了」，必须滑到末页，右箭头原位变成「知道了」；
/// - 菜单回看：右箭头只用于翻页（末页收起），底部常驻「知道了」。
struct ScoreboardUsageHintAnimatedDialog: View {
    let pages: [HintPage]
    let alreadyShown: Bool
    let onDismiss: () -> Void

    @State private var pageIdx = 0
    @State private var startDates: [Int: Date] = [:]

    var body: some View {
        GeometryReader { proxy in
            let compactHeight = proxy.size.height < 420
            let metrics = ScoreboardUsageHintDialogMetrics.resolve(
                isPad: Theme.usesPadLayout,
                compactHeight: compactHeight
            )
            let dialogWidth = Theme.dialogWidth(
                availableWidth: proxy.size.width,
                role: .informational
            )
            // Reserve the navigation and up to three lines before sizing the demo.
            // A short landscape viewport must also fit the menu replay button.
            let isPad = Theme.usesPadLayout
            let stageRatio: CGFloat = isPad ? 1.78 : (compactHeight ? 2.4 : 2.1)
            let captionHeight = metrics.bodyFontSize * (isPad ? 4.2 : 3.5)
            let spacing: CGFloat = compactHeight ? 6 : metrics.contentSpacing
            let titleHeight = metrics.titleFontSize * (compactHeight ? 1.4 : 1.6)
            let chromeHeight = 2 * metrics.verticalPadding + titleHeight
                + spacing * (alreadyShown ? 4 : 3)
                + metrics.buttonHeight * (alreadyShown ? 2 : 1) + captionHeight
            let stageMaxHeight = max(64, min((dialogWidth - 2 * metrics.horizontalPadding) / stageRatio,
                                             proxy.size.height - chromeHeight - 16))

            ZStack {
                Theme.scoreboardDialogScrim
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { }

                VStack(spacing: spacing) {
                    Text(NSLocalizedString(
                        pages[pageIdx].titleKey,
                        value: "使用说明",
                        comment: "Scoreboard usage hint animated page title"
                    ))
                    .font(.system(size: metrics.titleFontSize, weight: .bold))
                    .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                    .frame(maxWidth: .infinity)
                    .lineLimit(2)
                    .minimumScaleFactor(0.65)
                    .frame(height: titleHeight)
                    .multilineTextAlignment(.center)

                    carousel(ratio: stageRatio, maxHeight: stageMaxHeight)

                    ScrollView {
                        Text(captionText(for: pages[pageIdx]))
                            .font(.system(size: metrics.bodyFontSize * 0.82))
                            .lineSpacing(metrics.bodyLineSpacing * 0.8)
                            .foregroundStyle(Theme.scoreboardDialogTextPrimary.opacity(0.9))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, minHeight: captionHeight)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .id(pageIdx)
                    .frame(height: captionHeight)

                    navRow(metrics: metrics)

                    if alreadyShown {
                        Button(action: onDismiss) {
                            Text(NSLocalizedString(
                                "scoreboard_usage_hint_got_it",
                                value: "知道了",
                                comment: ""
                            ))
                            .font(.system(size: metrics.buttonFontSize, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: metrics.buttonHeight)
                            .background(Theme.accentColor)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("scoreboard_usage_hint_confirm")
                    }
                }
                .padding(.horizontal, metrics.horizontalPadding)
                .padding(.vertical, metrics.verticalPadding)
                .frame(width: dialogWidth)
                .background(Theme.scoreboardDialogSurface)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.2), radius: 24, x: 0, y: 10)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("scoreboard_usage_hint_dialog")
            }
        }
        .ignoresSafeArea()
        .onAppear { replayCurrentPage() }
    }

    private func carousel(ratio: CGFloat, maxHeight: CGFloat) -> some View {
        TabView(selection: $pageIdx) {
            ForEach(pages.indices, id: \.self) { index in
                HintAnimationPlayerView(
                    animation: pages[index].animation,
                    startDate: startDates[index] ?? .distantPast,
                    startDelay: 0.35, playbackRate: 1
                )
                .tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(width: maxHeight * ratio, height: maxHeight)
        .overlay(
            // 轻点画面重播本页；透明层只吃 tap，横向滑动仍由 TabView 处理
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { replayCurrentPage() }
                .accessibilityElement()
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(Text("hint_replay"))
                .accessibilityAction { replayCurrentPage() }
        )
        .onChange(of: pageIdx) { _, _ in
            replayCurrentPage()
        }
    }

    private func replayCurrentPage() {
        startDates[pageIdx] = Date()
    }

    private func navRow(metrics: ScoreboardUsageHintDialogMetrics) -> some View {
        let isLast = pageIdx == pages.count - 1
        return HStack(spacing: 10) {
            navButton(systemName: "chevron.left", enabled: pageIdx > 0) {
                pageIdx -= 1
            }

            HStack(spacing: 7) {
                ForEach(pages.indices, id: \.self) { index in
                    Circle()
                        .fill(index == pageIdx ? Theme.accentColor : Color.white.opacity(0.22))
                        .frame(width: 7, height: 7)
                        .scaleEffect(index == pageIdx ? 1.25 : 1)
                        .onTapGesture { pageIdx = index }
                }
            }
            .frame(maxWidth: .infinity)

            if isLast && !alreadyShown {
                Button(action: onDismiss) {
                    Text(NSLocalizedString(
                        "scoreboard_usage_hint_got_it",
                        value: "知道了",
                        comment: ""
                    ))
                    .font(.system(size: metrics.buttonFontSize, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(height: metrics.buttonHeight * 0.86)
                    .background(Theme.accentColor)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("scoreboard_usage_hint_confirm")
            } else if !(isLast && alreadyShown) {
                navButton(systemName: "chevron.right", enabled: true) {
                    pageIdx += 1
                }
            } else {
                Color.clear
                    .frame(width: 44, height: metrics.buttonHeight * 0.86)
            }
        }
        .frame(minHeight: metrics.buttonHeight)
    }

    private func navButton(systemName: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                .frame(width: 44, height: 36)
                .background(Capsule().fill(Color.white.opacity(0.08)))
                .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(systemName == "chevron.left"
            ? NSLocalizedString("common_previous", value: "上一页", comment: "")
            : NSLocalizedString("common_next", value: "下一页", comment: ""))
    }

    private func captionText(for page: HintPage) -> String {
        guard let key = page.captionKey else { return " " }
        return NSLocalizedString(key, value: "使用说明", comment: "Scoreboard usage hint animated page caption")
    }
}
