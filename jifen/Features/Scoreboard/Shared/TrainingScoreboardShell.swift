import Observation
import ScoreCore
import SwiftUI

/// 训练类记分板（篮球投篮训练 / 足球射门训练）共用配色口径：
/// 页面底色 `#0B0B0D`、未中/未进红 `#B93B3B`、命中/进球绿 `#2F9E4F`。
/// 只暴露十六进制，避免手机端与跨设备投屏端受主线程隔离的 `Color` 初始化影响。
nonisolated enum TrainingZonePalette {
    static let pageHex = "#0B0B0D"
    static let missHex = "#B93B3B"
    static let madeHex = "#2F9E4F"
    /// 自由模式入场提示层用半透明叠在分区上，色值与分区实色区分开。
    static let entryPromptMissHex = "#7E1818"
    static let entryPromptMadeHex = "#18712B"

    static func hex(made: Bool) -> String {
        made ? madeHex : missHex
    }

    static func entryPromptHex(made: Bool) -> String {
        made ? entryPromptMadeHex : entryPromptMissHex
    }
}

typealias ShotTrainingZonePalette = TrainingZonePalette
typealias FootballShootingZonePalette = TrainingZonePalette

/// 训练类记分板短暂提示（入场分区说明 2s / 快速结束引导 3s）的统一自动隐藏控制器。
@MainActor
@Observable
final class TrainingTimedFlagController {
    private(set) var isVisible = false
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var hideTask: Task<Void, Never>?

    func show(duration: TimeInterval) {
        generation &+= 1
        let token = generation
        isVisible = true
        hideTask?.cancel()
        hideTask = Task { @MainActor [weak self] in
            let nanos = UInt64(max(0, duration) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled, let self, self.generation == token else { return }
            self.isVisible = false
        }
    }

    func hide() {
        generation &+= 1
        hideTask?.cancel()
        hideTask = nil
        isVisible = false
    }
}

/// 训练类记分板菜单构建器（撤销 / 旋转方向 / 重置二次确认 / 结束训练 / 截图 / 使用说明）。
enum TrainingMenuBuilder {
    static func items(
        finishTitle: String,
        undoEnabled: Bool = true,
        hideMutatingItems: Bool = false,
        menuConfirm: ScoreboardMenuConfirmState,
        extraItems: [ScoreboardMenuItem] = []
    ) -> [ScoreboardMenuItem] {
        let baseItems = [
            ScoreboardMenuItem(
                title: NSLocalizedString("menu_undo", comment: "Undo"),
                action: "undo",
                group: .match,
                icon: "arrow.uturn.backward",
                enabled: undoEnabled
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("scoreboard_rotate_orientation", value: "旋转方向", comment: ""),
                action: "layout",
                group: .match,
                icon: "rotate.left"
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("menu_reset", comment: "Reset"),
                action: "reset",
                group: .match,
                icon: "arrow.counterclockwise",
                keepDialogOpen: true,
                confirming: menuConfirm.resetConfirming
            ),
            ScoreboardMenuItem(
                title: finishTitle,
                action: "finish",
                group: .match,
                icon: "flag.checkered",
                keepDialogOpen: true,
                confirming: menuConfirm.finishConfirming
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("menu_screenshot", comment: "Screenshot"),
                action: "screenshot",
                group: .tools,
                icon: "camera.fill"
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("scoreboard_usage_hint_menu", value: "使用说明", comment: ""),
                action: "usageHint",
                group: .tools,
                icon: "info.circle",
                keepDialogOpen: true
            )
        ]
        let availableItems = hideMutatingItems
            ? baseItems.filter { !["undo", "reset"].contains($0.action) }
            : baseItems
        return availableItems + extraItems
    }
}

/// 训练记分板快速结束圆钮。
struct TrainingQuickFinishButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "stop.fill")
                .font(.system(size: 24))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(Theme.Chrome.control, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier("training_quick_finish")
    }
}

/// 训练记分板底部通用圆形控制按钮（返回 / 菜单）。
struct TrainingChromeCircleButton: View {
    let systemName: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: ScoreboardConstants.buttonIconSize))
                .foregroundStyle(.white)
                .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                .background(Circle().fill(ScoreboardTheme.defaultTheme.palette.chrome))
        }
        .buttonStyle(.plain)
    }
}

/// 训练记分板固定模式单侧计分区（大号计数 + 底部状态标签，支持点击与上下滑动）。
struct TrainingFixedZonePanel: View {
    let count: Int
    let label: String
    let made: Bool
    let isLandscape: Bool
    var countAccessibilityID: String? = nil
    let onTap: () -> Void
    let onSwipeUp: () -> Void
    let onSwipeDown: () -> Void

    var body: some View {
        GeometryReader { proxy in
            let labelHeight = (isLandscape ? 20 : 24) * 1.3 + 10
            let scoreSize = ScoreboardTypographyResolver.resolve(
                ScoreboardTypographyLayoutContext(
                    profile: .twoSide,
                    containerSize: proxy.size,
                    nameText: "",
                    scoreText: "\(count)",
                    preference: .default(font: .default),
                    horizontalPadding: 20,
                    reservedHeight: labelHeight,
                    isLargeScreen: Theme.usesPadLayout
                )
            ).linkedScoreSize
            VStack(spacing: 10) {
                scoreCountText(scoreSize: scoreSize)
                Text(label)
                    .font(.system(size: isLandscape ? 20 : 24, weight: .medium))
                    .foregroundStyle(.white.opacity(0.68))
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(Color(hex: TrainingZonePalette.hex(made: made)))
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .trainingZoneSwipeGesture(onSwipeUp: onSwipeUp, onSwipeDown: onSwipeDown)
    }

    @ViewBuilder
    private func scoreCountText(scoreSize: CGFloat) -> some View {
        let base = Text("\(count)")
            .font(.system(size: scoreSize, weight: .heavy))
            .monospacedDigit()
            .sharedScoreSize(scoreSize)
            .lineLimit(1)
            .foregroundStyle(.white)
        if let countAccessibilityID {
            base.accessibilityIdentifier(countAccessibilityID)
        } else {
            base
        }
    }
}

/// 自由模式入场 2 秒分区语义提示层（不拦截整格点击）。
struct TrainingEntrySidePromptOverlay: View {
    let missLabel: String
    let madeLabel: String
    let isLandscape: Bool

    var body: some View {
        if isLandscape {
            VStack(spacing: 0) {
                panel(made: false)
                panel(made: true)
            }
        } else {
            HStack(spacing: 0) {
                panel(made: false)
                panel(made: true)
            }
        }
    }

    private func panel(made: Bool) -> some View {
        Text(made ? madeLabel : missLabel)
            .font(.system(size: isLandscape ? 26 : 30, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: TrainingZonePalette.entryPromptHex(made: made)).opacity(0.70))
    }
}

extension View {
    /// 训练分区上下滑动手势：上滑记一次出手，下滑撤销该分区最近一次出手。
    func trainingZoneSwipeGesture(
        onSwipeUp: @escaping () -> Void,
        onSwipeDown: @escaping () -> Void
    ) -> some View {
        simultaneousGesture(
            DragGesture(minimumDistance: 50)
                .onEnded { value in
                    guard abs(value.translation.height) > 50,
                          abs(value.translation.width) < 50 else { return }
                    if value.translation.height < 0 {
                        onSwipeUp()
                    } else {
                        onSwipeDown()
                    }
                }
        )
    }

    /// 训练整屏左滑全局撤销手势（对齐鸿蒙 PanGesture(Left, 50)）。
    func trainingUndoSwipeGesture(
        enabled: Bool,
        onUndo: @escaping () -> Void
    ) -> some View {
        simultaneousGesture(
            DragGesture(minimumDistance: 50)
                .onEnded { value in
                    guard enabled,
                          value.translation.width < -50,
                          abs(value.translation.width) > abs(value.translation.height) else { return }
                    onUndo()
                }
        )
    }
}

/// 篮球投篮训练与足球射门训练共用的记分板壳层：
/// 统一承接满屏色区底板、自由模式中心徽标/入场提示层、底部浮动控制栏、全局左滑撤销、
/// 方向锁、菜单弹窗、Toast、屏幕常亮及完赛记录详情页。
struct TrainingScoreboardShell<
    ScoringContent: View,
    CenterOverlay: View,
    BottomCenterChrome: View,
    ExtraChrome: View,
    GameOverOverlay: View
>: View {
    let gameType: GameType
    let isFreeMode: Bool
    let gameFinished: Bool
    let preferLandscape: Bool
    let missLabel: String
    let madeLabel: String
    let showEntrySidePrompt: Bool
    @Binding var showMenu: Bool
    let menuItems: [ScoreboardMenuItem]
    let onCloseMenu: () -> Void
    let onMenuAction: (String) -> Void
    let toastMessage: String?
    let undoSwipeEnabled: Bool
    let onUndoSwipe: () -> Void
    let onBack: () -> Void
    let onOpenMenu: () -> Void
    let showGameOver: Bool
    @Binding var showFinishedRecordDetail: Bool
    let finishedRecordID: String
    @ViewBuilder let scoringContent: (_ isLandscape: Bool) -> ScoringContent
    @ViewBuilder let centerOverlay: (_ isLandscape: Bool) -> CenterOverlay
    @ViewBuilder let bottomCenterChrome: (_ availableWidth: CGFloat, _ isLandscape: Bool) -> BottomCenterChrome
    @ViewBuilder let extraChrome: () -> ExtraChrome
    @ViewBuilder let gameOverOverlay: () -> GameOverOverlay

    var body: some View {
        GeometryReader { proxy in
            let isLandscape = proxy.size.width > proxy.size.height
            ZStack {
                Color(hex: TrainingZonePalette.pageHex)

                scoringContent(isLandscape)

                if isFreeMode {
                    centerOverlay(isLandscape)
                        .allowsHitTesting(false)
                }

                if isFreeMode, showEntrySidePrompt, !gameFinished, !showMenu {
                    TrainingEntrySidePromptOverlay(
                        missLabel: missLabel,
                        madeLabel: madeLabel,
                        isLandscape: isLandscape
                    )
                    .allowsHitTesting(false)
                }

                if !gameFinished {
                    VStack {
                        Spacer()
                        HStack(spacing: 8) {
                            TrainingChromeCircleButton(systemName: "chevron.left", action: onBack)
                                .modifier(ScoreboardBackButtonAccessibility(isBack: true))
                            bottomCenterChrome(proxy.size.width, isLandscape)
                            TrainingChromeCircleButton(systemName: "line.3.horizontal", action: onOpenMenu)
                                .accessibilityIdentifier("scoreboard_menu_button")
                        }
                    }
                    .padding(ScoreboardConstants.buttonPadding)
                    .scoreboardEntryControls()

                    extraChrome()
                }

                if showGameOver {
                    gameOverOverlay()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .trainingUndoSwipeGesture(
                enabled: undoSwipeEnabled && !showMenu && !gameFinished,
                onUndo: onUndoSwipe
            )
        }
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .lockOrientation(preferLandscape ? .landscape : .portrait)
        .overlay {
            MenuDialog(
                isVisible: showMenu,
                onClose: onCloseMenu,
                onMenuItemClick: onMenuAction,
                showEndGame: false,
                items: menuItems,
                analyticsGameType: gameType
            )
        }
        .overlay {
            if let toastMessage {
                ToastView(message: toastMessage)
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showGameOver)
        .keepsScreenAwake(PreferencesManager.shared.keepScoreboardScreenOn)
        .scoreboardRecordDetailCover(
            isPresented: $showFinishedRecordDetail,
            recordID: finishedRecordID
        )
    }
}
