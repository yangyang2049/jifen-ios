import Observation
import SwiftUI
import UIKit

extension EnvironmentValues {
    @Entry var scoreboardEntryReady = true
    @Entry var scoreboardEntryHintPending = false
    @Entry var scoreboardEntryGameType: GameType? = nil
    @Entry var scoreboardEntryPresentation: ScoreboardEntryPresentation? = nil
    @Entry var scoreboardEntryTransitionSuppressed = false
}

/// 入口展示协调：转场遮罩结束后才允许首次使用说明出现，使用说明关闭后
/// 才放行计分板内部的开局弹窗（随机分组、站位确认、开球选人等），保证串行。
@MainActor
@Observable
final class ScoreboardEntryPresentation {
    /// 入口转场遮罩正在显示（含退场淡出）。
    var transitionActive = false
    /// 已挂载的入口表面完成首次转场评估。
    var transitionResolved = false
    /// 放行计分板内部的开局弹窗。独立预览/测试没有启动入口时默认 true。
    var openingPopupsAllowed: Bool

    init(openingPopupsAllowed: Bool = true) {
        self.openingPopupsAllowed = openingPopupsAllowed
    }
}

/// Pure policy governing the full-screen scoreboard entry transition across all games.
enum ScoreboardEntryTransitionPolicy {
    /// 对齐鸿蒙 `ScoreboardEntryTransition` 的 1500ms 兜底，超时强制淡出遮罩。
    static let fallbackTimeoutMs: Int = 1_500
    static let readyDismissDelayMs: Int = 80
    /// 跨方向切换时的最小展示时长：与球图标两拍呼吸（0.32s × 2 = 0.64s）对齐，保证图标回到初始大小再退场。
    static let minimumSwitchDisplayDurationMs: Int = 640
    /// 方向尺寸首次就绪后额外预留的收尾时长：iOS 在旋转第 0 帧即交换 bounds 宽高，剩余视觉旋转仍需数百毫秒。
    static let postOrientationReadySettleMs: Int = 360
    /// 无需方向切换（如竖屏/自由方向/平板）时的最小稳定停留时长，与两拍呼吸对齐并确保图标回到初始大小。
    static let sameOrientationDismissDelayMs: Int = 640
    /// 对齐鸿蒙遮罩退场 `OPACITY.animation({ duration: 110 })`。
    static let dismissFadeDuration: Double = 0.11

    static func requestsLandscapeOnly(_ orientation: UIInterfaceOrientationMask?) -> Bool {
        guard let orientation else { return false }
        return orientation.contains(.landscape) && !orientation.contains(.portrait)
    }

    static func requestsPortraitOnly(_ orientation: UIInterfaceOrientationMask?) -> Bool {
        guard let orientation else { return false }
        return orientation.contains(.portrait) && !orientation.contains(.landscape)
    }

    static func requiresOrientationSwitch(
        targetOrientation: UIInterfaceOrientationMask?,
        currentInterfaceOrientation: UIInterfaceOrientation?,
        viewportSize: CGSize
    ) -> Bool {
        let isCurrentlyLandscape: Bool
        let isCurrentlyPortrait: Bool
        if viewportSize.width > 0 && viewportSize.height > 0 {
            isCurrentlyLandscape = viewportSize.width > viewportSize.height
            isCurrentlyPortrait = viewportSize.height > viewportSize.width
        } else if let currentInterfaceOrientation {
            isCurrentlyLandscape = currentInterfaceOrientation.isLandscape
            isCurrentlyPortrait = currentInterfaceOrientation.isPortrait
        } else {
            return false
        }
        if requestsLandscapeOnly(targetOrientation) {
            return isCurrentlyPortrait
        }
        if requestsPortraitOnly(targetOrientation) {
            return isCurrentlyLandscape
        }
        return false
    }

    static func isOrientationReady(
        targetOrientation: UIInterfaceOrientationMask?,
        viewportSize: CGSize
    ) -> Bool {
        guard viewportSize.width > 0 && viewportSize.height > 0 else { return false }
        if requestsLandscapeOnly(targetOrientation) {
            return viewportSize.width > viewportSize.height
        }
        if requestsPortraitOnly(targetOrientation) {
            return viewportSize.height > viewportSize.width
        }
        return true
    }

    static func shouldShowTransition(
        usesPadLayout: Bool,
        targetOrientation: UIInterfaceOrientationMask?,
        currentInterfaceOrientation: UIInterfaceOrientation?,
        viewportSize: CGSize,
        reduceMotion: Bool,
        animationsEnabled: Bool = UIView.areAnimationsEnabled
    ) -> Bool {
        guard !reduceMotion, animationsEnabled else {
            return false
        }
        return true
    }

    static func iconAssetName(for gameType: GameType?) -> String? {
        gameType.map(AppCatalogIconAssets.game)
    }

    /// 跨方向切换的退场延迟（含 `readyDismissDelayMs` 缓冲）：同时满足最小展示时长与方向就绪后的旋转收尾缓冲。
    /// 方向尺寸尚未就绪时返回 nil，交由后续 geometry 回调再次触发。
    static func switchDismissDelayMs(
        elapsedSinceShowMs: Int,
        orientationReadyOffsetMs: Int?
    ) -> Int? {
        guard let orientationReadyOffsetMs else { return nil }
        let sinceReadyMs = max(0, elapsedSinceShowMs - orientationReadyOffsetMs)
        let minDisplayRemaining = max(0, minimumSwitchDisplayDurationMs - elapsedSinceShowMs)
        let settleRemaining = max(0, postOrientationReadySettleMs - sinceReadyMs)
        return max(minDisplayRemaining, settleRemaining) + readyDismissDelayMs
    }
}

/// Mirrors HarmonyOS `ScoreboardEntryTransition`: a full-bleed surface (pure white in
/// light mode, pure black in dark mode), a hairline ring that expands once and fades,
/// and the game's 3D icon breathing four half-cycles while the board rotates into
/// landscape. Missing artwork falls back to the two crossing dots instead of a title.
private struct ScoreboardPortraitToLandscapeTransitionOverlay: View {
    let gameType: GameType
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false

    /// 数值与鸿蒙 `ScoreboardEntryTransition` 的 build/dots 逐项对齐，改动需同步两端。
    private enum Motion {
        static let ringDiameter: CGFloat = 100
        static let ringLineWidth: CGFloat = 1.5
        static let ringRestScale: CGFloat = 0.9
        static let ringExpandedScale: CGFloat = 1.42
        static let ringDuration: Double = 0.56
        static let iconSide: CGFloat = 88
        static let iconExpandedScale: CGFloat = 1.07
        static let iconHalfCycle: Double = 0.32
        static let iconHalfCycles: Int = 4
        static let dotSide: CGFloat = 22
        static let dotSpacing: CGFloat = 10
        static let dotTravel: CGFloat = 13
        static let dotRestY: CGFloat = 6
        static let dotHalfCycle: Double = 0.31
        static let dotHalfCycles: Int = 4
    }

    private var hasArtwork: Bool {
        UIImage(named: AppCatalogIconAssets.game(gameType)) != nil
    }

    var body: some View {
        ZStack {
            Theme.scoreboardEntrySurface
                .ignoresSafeArea()
            if hasArtwork {
                ring
                AppCatalogIcon(gameType: gameType, size: Motion.iconSide, artworkSize: Motion.iconSide)
                    .scaleEffect(expanded ? Motion.iconExpandedScale : 1)
                    .animation(
                        .easeInOut(duration: Motion.iconHalfCycle)
                            .repeatCount(Motion.iconHalfCycles, autoreverses: true),
                        value: expanded
                    )
            } else {
                dots
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .accessibilityIdentifier("scoreboard_entry_rotation_transition")
        .onAppear {
            guard !reduceMotion else { return }
            expanded = true
        }
    }

    private var ring: some View {
        Circle()
            .strokeBorder(Theme.scoreboardEntryRing, lineWidth: Motion.ringLineWidth)
            .frame(width: Motion.ringDiameter, height: Motion.ringDiameter)
            .scaleEffect(expanded ? Motion.ringExpandedScale : Motion.ringRestScale)
            .opacity(expanded ? 0 : 1)
            .animation(.easeOut(duration: Motion.ringDuration), value: expanded)
    }

    /// 图标资源缺失时的降级：红蓝两点初始上下错位，随后并拢并交替摆动（鸿蒙 dots）。
    private var dots: some View {
        HStack(spacing: Motion.dotSpacing) {
            Circle()
                .fill(Theme.scoreboardEntryDotRed)
                .frame(width: Motion.dotSide, height: Motion.dotSide)
                .offset(
                    x: expanded ? -Motion.dotTravel : 0,
                    y: expanded ? 0 : -Motion.dotRestY
                )
                .animation(dotAnimation, value: expanded)
            Circle()
                .fill(Color(uiColor: .systemBlue))
                .frame(width: Motion.dotSide, height: Motion.dotSide)
                .offset(
                    x: expanded ? Motion.dotTravel : 0,
                    y: expanded ? 0 : Motion.dotRestY
                )
                .animation(dotAnimation, value: expanded)
        }
    }

    private var dotAnimation: Animation {
        .easeInOut(duration: Motion.dotHalfCycle)
            .repeatCount(Motion.dotHalfCycles, autoreverses: true)
    }
}

/// 将全屏开赛转场遮罩直接挂载到应用主 `UIWindow`（而非被 `NavigationStack` 推入的子页面内），
/// 使其从出现首帧起即锁定在窗口坐标系 `(0, 0)` 并完整覆盖安全区与方向切换，不随 push 动画横移露边。
@MainActor
final class ScoreboardEntryTransitionWindowPresenter {
    static let shared = ScoreboardEntryTransitionWindowPresenter()

    private final class ActiveOverlay {
        let ownerID: UUID
        let hostController: UIHostingController<ScoreboardPortraitToLandscapeTransitionOverlay>
        weak var window: UIWindow?
        var colorScheme: ColorScheme
        var isDismissing = false
        var fallbackTask: Task<Void, Never>?
        var onDismiss: (() -> Void)?

        init(
            ownerID: UUID,
            hostController: UIHostingController<ScoreboardPortraitToLandscapeTransitionOverlay>,
            window: UIWindow,
            colorScheme: ColorScheme,
            onDismiss: (() -> Void)?
        ) {
            self.ownerID = ownerID
            self.hostController = hostController
            self.window = window
            self.colorScheme = colorScheme
            self.onDismiss = onDismiss
        }
    }

    private var active: ActiveOverlay?
    /// 已进入退场或已退场的 owner 门闩，防止退场淡出期间或之后因旋转/重绘触发的
    /// `updateUIView` / `didMoveToWindow` 将旧遮罩重新挂回窗口导致永久卡屏。
    private var dismissedOwnerIDs: Set<UUID> = []
    private var dismissedOwnerOrder: [UUID] = []
    private static let maxDismissedOwnerHistory = 64
    private static let postFadeSafetyGraceMs = 250

    var activeOwnerID: UUID? { active?.ownerID }
    var activeHostView: UIView? { active?.hostController.view }
    var isActiveDismissing: Bool { active?.isDismissing == true }

    @discardableResult
    func present(
        ownerID: UUID,
        gameType: GameType,
        colorScheme: ColorScheme,
        preferredWindow: UIWindow? = nil,
        onDismiss: (() -> Void)? = nil
    ) -> Bool {
        guard !dismissedOwnerIDs.contains(ownerID) else {
            return false
        }

        if let current = active, current.ownerID == ownerID {
            guard !current.isDismissing else { return false }
            if let onDismiss {
                current.onDismiss = onDismiss
            }
            applyAppearanceAndWindow(
                to: current,
                colorScheme: colorScheme,
                preferredWindow: preferredWindow
            )
            return true
        }

        guard let targetWindow = preferredWindow ?? Self.activeApplicationWindow() else {
            return false
        }

        // 保证任意时刻窗口内至多存在一层转场遮罩，避免重复叠层。
        if let previous = active {
            tearDown(previous)
        }

        let hostController = UIHostingController(
            rootView: ScoreboardPortraitToLandscapeTransitionOverlay(gameType: gameType)
        )
        let style = Self.interfaceStyle(for: colorScheme)
        hostController.safeAreaRegions = []
        hostController.overrideUserInterfaceStyle = style

        let hostView = hostController.view!
        hostView.overrideUserInterfaceStyle = style
        hostView.backgroundColor = .clear
        hostView.frame = targetWindow.bounds
        hostView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        hostView.alpha = 1
        hostView.isHidden = false
        hostView.isUserInteractionEnabled = false
        hostView.accessibilityIdentifier = "scoreboard_entry_rotation_transition"
        hostView.isAccessibilityElement = false
        hostView.accessibilityElementsHidden = true

        targetWindow.addSubview(hostView)
        targetWindow.bringSubviewToFront(hostView)

        let entry = ActiveOverlay(
            ownerID: ownerID,
            hostController: hostController,
            window: targetWindow,
            colorScheme: colorScheme,
            onDismiss: onDismiss
        )
        let safetyTimeoutMs = ScoreboardEntryTransitionPolicy.fallbackTimeoutMs + 300
        entry.fallbackTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(safetyTimeoutMs))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.dismiss(ownerID: ownerID, animated: false, fadeDuration: 0)
        }
        active = entry
        return true
    }

    /// 仅在指定 owner 仍处于活跃且未退场状态时同步配色与窗口尺寸，绝不重新创建或复活已退场遮罩。
    func update(
        ownerID: UUID,
        colorScheme: ColorScheme,
        preferredWindow: UIWindow? = nil
    ) {
        guard !dismissedOwnerIDs.contains(ownerID),
              let current = active,
              current.ownerID == ownerID,
              !current.isDismissing else { return }
        applyAppearanceAndWindow(
            to: current,
            colorScheme: colorScheme,
            preferredWindow: preferredWindow
        )
    }

    /// 视图锚点被 SwiftUI 卸载时的兜底清理：若尚未进入淡出则立刻移除，避免孤儿遮罩；
    /// 若已处于正常淡出中则交由淡出完成回调与淡出后兜底定时器收尾，且绝不误关新 owner。
    func dismissIfNotDismissing(ownerID: UUID) {
        recordDismissed(ownerID)
        guard let current = active, current.ownerID == ownerID, !current.isDismissing else { return }
        tearDown(current)
    }

    func dismiss(ownerID: UUID, animated: Bool, fadeDuration: Double) {
        recordDismissed(ownerID)
        guard let current = active, current.ownerID == ownerID else { return }
        if !animated || fadeDuration <= 0 {
            tearDown(current)
            return
        }
        guard !current.isDismissing else { return }
        current.isDismissing = true
        current.fallbackTask?.cancel()

        // 淡出动画期间保留短超时兜底：若旋转或转场事务中断 UIView.animate 回调，仍确保必删视图。
        let postFadeTimeoutMs = Int((fadeDuration * 1_000).rounded()) + Self.postFadeSafetyGraceMs
        current.fallbackTask = Task { @MainActor [weak self, weak current] in
            do {
                try await Task.sleep(for: .milliseconds(postFadeTimeoutMs))
            } catch {
                return
            }
            guard !Task.isCancelled, let self, let current else { return }
            self.tearDown(current)
        }

        let view = current.hostController.view!
        UIView.animate(
            withDuration: fadeDuration,
            delay: 0,
            options: [.curveEaseOut, .beginFromCurrentState]
        ) {
            view.alpha = 0
        } completion: { [weak self, weak current] _ in
            MainActor.assumeIsolated {
                if let self, let current {
                    self.tearDown(current)
                } else {
                    view.layer.removeAllAnimations()
                    view.isHidden = true
                    view.removeFromSuperview()
                }
            }
        }
    }

    private func applyAppearanceAndWindow(
        to current: ActiveOverlay,
        colorScheme: ColorScheme,
        preferredWindow: UIWindow?
    ) {
        if current.colorScheme != colorScheme {
            current.colorScheme = colorScheme
            let style = Self.interfaceStyle(for: colorScheme)
            current.hostController.overrideUserInterfaceStyle = style
            current.hostController.view.overrideUserInterfaceStyle = style
        }
        if let window = preferredWindow ?? current.window ?? Self.activeApplicationWindow() {
            current.window = window
            let hostView = current.hostController.view!
            if hostView.superview !== window {
                hostView.frame = window.bounds
                window.addSubview(hostView)
                window.bringSubviewToFront(hostView)
            } else if hostView.frame != window.bounds {
                hostView.frame = window.bounds
            }
        }
    }

    private func recordDismissed(_ ownerID: UUID) {
        guard dismissedOwnerIDs.insert(ownerID).inserted else { return }
        dismissedOwnerOrder.append(ownerID)
        if dismissedOwnerOrder.count > Self.maxDismissedOwnerHistory {
            let evicted = dismissedOwnerOrder.removeFirst()
            dismissedOwnerIDs.remove(evicted)
        }
    }

    private func tearDown(_ overlay: ActiveOverlay) {
        recordDismissed(overlay.ownerID)
        overlay.fallbackTask?.cancel()
        overlay.fallbackTask = nil
        let view = overlay.hostController.view
        view?.layer.removeAllAnimations()
        view?.alpha = 0
        view?.isHidden = true
        view?.removeFromSuperview()
        if active?.ownerID == overlay.ownerID {
            active = nil
        }
        let callback = overlay.onDismiss
        overlay.onDismiss = nil
        callback?()
    }

    private static func interfaceStyle(for colorScheme: ColorScheme) -> UIUserInterfaceStyle {
        colorScheme == .dark ? .dark : .light
    }

    private static func activeApplicationWindow() -> UIWindow? {
        let appScenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.session.role == .windowApplication }
        let preferredScene = appScenes.first(where: { $0.activationState == .foregroundActive })
            ?? appScenes.first
        return preferredScene?.windows.first(where: \.isKeyWindow)
            ?? preferredScene?.windows.first(where: { !$0.isHidden })
    }
}

/// 在目标视图首次挂载（Frame 0）时同步将全屏转场遮罩挂到 `UIWindow`，避免 `onAppear` 前首帧闪露或随 push 横移。
private struct ScoreboardEntryTransitionWindowAnchor: UIViewRepresentable {
    let ownerID: UUID
    let gameType: GameType
    let colorScheme: ColorScheme
    let onDismiss: () -> Void

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.ownerID = ownerID
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.onWindowChange = { [ownerID, gameType, colorScheme, onDismiss] window in
            guard let window else { return }
            let presenter = ScoreboardEntryTransitionWindowPresenter.shared
            if presenter.activeOwnerID == ownerID {
                presenter.update(
                    ownerID: ownerID,
                    colorScheme: colorScheme,
                    preferredWindow: window
                )
            } else {
                presenter.present(
                    ownerID: ownerID,
                    gameType: gameType,
                    colorScheme: colorScheme,
                    preferredWindow: window,
                    onDismiss: onDismiss
                )
            }
        }
        ScoreboardEntryTransitionWindowPresenter.shared.present(
            ownerID: ownerID,
            gameType: gameType,
            colorScheme: colorScheme,
            preferredWindow: view.window,
            onDismiss: onDismiss
        )
        return view
    }

    func updateUIView(_ uiView: AnchorView, context: Context) {
        uiView.ownerID = ownerID
        ScoreboardEntryTransitionWindowPresenter.shared.update(
            ownerID: ownerID,
            colorScheme: colorScheme,
            preferredWindow: uiView.window
        )
    }

    static func dismantleUIView(_ uiView: AnchorView, coordinator: ()) {
        uiView.onWindowChange = nil
        if let ownerID = uiView.ownerID {
            ScoreboardEntryTransitionWindowPresenter.shared.dismissIfNotDismissing(ownerID: ownerID)
        }
    }

    final class AnchorView: UIView {
        var ownerID: UUID?
        var onWindowChange: ((UIWindow?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onWindowChange?(window)
        }
    }
}

/// Observe the board, not its toolbar. Reopening a menu or editing a score must not
/// start another entry delay. A resize cancels the pending wait during rotation.
struct ScoreboardEntrySurface: ViewModifier {
    let orientation: UIInterfaceOrientationMask?
    @Environment(\.scoreboardEntryGameType) private var entryGameType
    @Environment(\.scoreboardEntryTransitionSuppressed) private var transitionSuppressed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scoreboardEntryPresentation) private var presentation
    @State private var ownerID = UUID()
    @State private var viewport: CGSize = .zero
    @State private var editDoneFrame: CGRect = .zero
    @State private var ready = false
    @State private var hasEvaluatedTransition = false
    @State private var showEntryTransition = false
    @State private var awaitingOrientationSwitch = false
    @State private var dismissTask: Task<Void, Never>?
    @State private var transitionShownAt: Date?
    @State private var orientationReadyOffsetMs: Int?

    /// Frame 0 同步判定是否展示全屏转场遮罩，避免进入计分板首帧在 `onAppear` 前短暂闪露底图。
    private var showsEntryTransitionOverlay: Bool {
        guard !transitionSuppressed, entryGameType != nil else { return false }
        if showEntryTransition { return true }
        guard !hasEvaluatedTransition else { return false }
        return ScoreboardEntryTransitionPolicy.shouldShowTransition(
            usesPadLayout: Theme.usesPadLayout,
            targetOrientation: orientation,
            currentInterfaceOrientation: OrientationLock.shared.currentInterfaceOrientation,
            viewportSize: viewport,
            reduceMotion: reduceMotion
        )
    }

    func body(content: Content) -> some View {
        content
            .environment(\.scoreboardEntryReady, ready)
            .environment(\.scoreboardEditDoneFrame, editDoneFrame)
            .onPreferenceChange(EditDoneFrameKey.self) { editDoneFrame = $0 }
            .background {
                if showsEntryTransitionOverlay, let entryGameType {
                    ScoreboardEntryTransitionWindowAnchor(
                        ownerID: ownerID,
                        gameType: entryGameType,
                        colorScheme: colorScheme,
                        onDismiss: { [presentation] in
                            presentation?.transitionActive = false
                        }
                    )
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .onAppear {
                evaluateInitialTransitionIfNeeded(viewportSize: viewport)
            }
            .onDisappear {
                dismissTask?.cancel()
                dismissTask = nil
                ScoreboardEntryTransitionWindowPresenter.shared.dismiss(
                    ownerID: ownerID,
                    animated: false,
                    fadeDuration: 0
                )
                if showEntryTransition {
                    showEntryTransition = false
                }
                presentation?.transitionActive = false
            }
            .onChange(of: reduceMotion) { _, reduced in
                if reduced && showsEntryTransitionOverlay {
                    endEntryTransition(animated: false)
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                if !ready { viewport = size }
                if !hasEvaluatedTransition, size.width > 0, size.height > 0 {
                    evaluateInitialTransitionIfNeeded(viewportSize: size)
                }
                if showEntryTransition,
                   awaitingOrientationSwitch {
                    scheduleSwitchEntryTransitionDismissIfNeeded(viewportSize: size)
                }
            }
            .task(id: showsEntryTransitionOverlay) {
                guard showsEntryTransitionOverlay else { return }
                do {
                    try await Task.sleep(for: .milliseconds(ScoreboardEntryTransitionPolicy.fallbackTimeoutMs))
                } catch {
                    return
                }
                guard !Task.isCancelled, showsEntryTransitionOverlay else { return }
                endEntryTransition(animated: !reduceMotion && UIView.areAnimationsEnabled)
            }
            .task(id: viewport) {
                guard !ready, viewport.width > 0, viewport.height > 0 else { return }
                let wide = viewport.width > viewport.height
                let awaitingRotation = (orientation == .landscape && !wide) || (orientation == .portrait && wide)
                // The navigation transition can defer the rotation request. Keep a fallback
                // for constrained windows where the system declines the requested orientation.
                do { try await Task.sleep(for: .milliseconds(awaitingRotation ? 1500 : 450)) }
                catch { return }
                if !Task.isCancelled { ready = true }
            }
    }

    private func evaluateInitialTransitionIfNeeded(viewportSize: CGSize) {
        guard !hasEvaluatedTransition else { return }
        let currentInterface = OrientationLock.shared.currentInterfaceOrientation
        if viewportSize == .zero && currentInterface == nil { return }
        hasEvaluatedTransition = true
        guard !transitionSuppressed,
              let entryGameType,
              ScoreboardEntryTransitionPolicy.shouldShowTransition(
                  usesPadLayout: Theme.usesPadLayout,
                  targetOrientation: orientation,
                  currentInterfaceOrientation: currentInterface,
                  viewportSize: viewportSize,
                  reduceMotion: reduceMotion
              ) else {
            awaitingOrientationSwitch = false
            ScoreboardEntryTransitionWindowPresenter.shared.dismiss(
                ownerID: ownerID,
                animated: false,
                fadeDuration: 0
            )
            presentation?.transitionActive = false
            presentation?.transitionResolved = true
            return
        }
        awaitingOrientationSwitch = ScoreboardEntryTransitionPolicy.requiresOrientationSwitch(
            targetOrientation: orientation,
            currentInterfaceOrientation: currentInterface,
            viewportSize: viewportSize
        )
        let presented = ScoreboardEntryTransitionWindowPresenter.shared.present(
            ownerID: ownerID,
            gameType: entryGameType,
            colorScheme: colorScheme,
            onDismiss: { [presentation] in
                presentation?.transitionActive = false
            }
        )
        guard presented else {
            awaitingOrientationSwitch = false
            showEntryTransition = false
            presentation?.transitionActive = false
            presentation?.transitionResolved = true
            return
        }
        showEntryTransition = true
        transitionShownAt = Date()
        orientationReadyOffsetMs = nil
        presentation?.transitionActive = true
        presentation?.transitionResolved = true
        if awaitingOrientationSwitch {
            scheduleSwitchEntryTransitionDismissIfNeeded(viewportSize: viewportSize)
        } else {
            scheduleEntryTransitionDismiss(
                delayMs: ScoreboardEntryTransitionPolicy.sameOrientationDismissDelayMs
            )
        }
    }

    private func scheduleSwitchEntryTransitionDismissIfNeeded(viewportSize: CGSize) {
        guard showEntryTransition,
              dismissTask == nil,
              ScoreboardEntryTransitionPolicy.isOrientationReady(
                  targetOrientation: orientation,
                  viewportSize: viewportSize
              ) else { return }
        let now = Date()
        let shownAt = transitionShownAt ?? now
        transitionShownAt = shownAt
        let elapsedMs = max(0, Int((now.timeIntervalSince(shownAt) * 1_000).rounded()))
        if orientationReadyOffsetMs == nil {
            orientationReadyOffsetMs = elapsedMs
        }
        guard let delayMs = ScoreboardEntryTransitionPolicy.switchDismissDelayMs(
            elapsedSinceShowMs: elapsedMs,
            orientationReadyOffsetMs: orientationReadyOffsetMs
        ) else { return }
        scheduleEntryTransitionDismiss(delayMs: delayMs)
    }

    private func scheduleEntryTransitionDismiss(delayMs: Int) {
        guard showEntryTransition, dismissTask == nil else { return }
        let shouldAnimate = !reduceMotion && UIView.areAnimationsEnabled
        dismissTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(delayMs))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            dismissEntryTransition(animated: shouldAnimate)
        }
    }

    private func dismissEntryTransition(animated: Bool) {
        guard showEntryTransition else { return }
        endEntryTransition(animated: animated)
    }

    /// 遮罩退场（含淡出耗时）后才通知入口：使用说明与开局弹窗都要等遮罩彻底消失。
    private func endEntryTransition(animated: Bool) {
        dismissTask?.cancel()
        dismissTask = nil
        transitionShownAt = nil
        orientationReadyOffsetMs = nil
        hasEvaluatedTransition = true
        let fade = animated ? ScoreboardEntryTransitionPolicy.dismissFadeDuration : 0
        ScoreboardEntryTransitionWindowPresenter.shared.dismiss(
            ownerID: ownerID,
            animated: animated,
            fadeDuration: fade
        )
        guard showEntryTransition else {
            presentation?.transitionActive = false
            presentation?.transitionResolved = true
            return
        }
        let presentation = presentation
        showEntryTransition = false
        guard fade > 0 else {
            presentation?.transitionActive = false
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int((fade * 1000).rounded()) + 16))
            presentation?.transitionActive = false
        }
    }
}

private struct ScoreboardEntryControls: ViewModifier {
    @Environment(\.scoreboardEntryReady) private var ready
    let opening: Bool
    let reservesSpace: Bool
    @State private var dismissing = false

    func body(content: Content) -> some View {
        if ready && !opening && !dismissing {
            content.transition(.identity)
        } else {
            // A floating rail must be absent even from accessibility queries. Inline
            // rails keep a hidden placeholder so the seats above them don't jump.
            Group {
                if reservesSpace {
                    content.hidden().accessibilityHidden(true)
                } else {
                    Color.clear.frame(width: 0, height: 0)
                }
            }
            .allowsHitTesting(false)
            .task(id: opening) {
                if opening {
                    dismissing = true
                } else if dismissing {
                    do { try await Task.sleep(for: .milliseconds(280)) } catch { return }
                    if !Task.isCancelled { dismissing = false }
                }
            }
        }
    }
}

extension View {
    func scoreboardEntryControls(opening: Bool = false, reservesSpace: Bool = false) -> some View {
        modifier(ScoreboardEntryControls(opening: opening, reservesSpace: reservesSpace))
    }
}

/// 双侧计分板和篮球共用的返回、菜单、编辑与完成按钮。
struct ScoreboardChromeButton: View {
    let systemName: String
    let chrome: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: ScoreboardConstants.buttonIconSize))
                .foregroundStyle(.white)
                .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                .background(Circle().fill(systemName == "checkmark" ? Theme.primary : chrome))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .modifier(ScoreboardBackButtonAccessibility(isBack: systemName == "chevron.left"))
    }

    private var identifier: String {
        switch systemName {
        case "chevron.left":
            return ScoreboardConstants.backButtonAccessibilityID
        case "line.3.horizontal":
            return "scoreboard_menu_button"
        case "pencil", "checkmark":
            return "scoreboard_edit_button"
        default:
            return "scoreboard_chrome_\(systemName.replacingOccurrences(of: ".", with: "_"))"
        }
    }
}

/// 沉浸式模式下四角透明热区，轻触唤出工具栏。
struct ImmersiveCornerRevealZones: View {
    let onReveal: () -> Void

    var body: some View {
        VStack {
            HStack {
                Spacer()
                revealButton
            }
            Spacer()
            HStack {
                revealButton
                Spacer()
                revealButton
            }
        }
        .padding(Theme.Inset.tight)
    }

    private var revealButton: some View {
        Button(action: onReveal) {
            Color.clear.frame(width: 88, height: 88)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(NSLocalizedString("scoreboard_show_controls", value: "显示计分板控制按钮", comment: ""))
    }
}

/// 统一双击退出防误触守门器（2 秒窗口，对齐安卓 / 鸿蒙 DoubleTapExitGuard）。
struct ScoreboardDoubleBackExitGuard: Equatable {
    static let defaultWindow: TimeInterval = 2.0

    private(set) var deadline: Date?
    let window: TimeInterval

    init(window: TimeInterval = Self.defaultWindow) {
        self.window = window
    }

    static var localizedPrompt: String {
        NSLocalizedString("press_again_to_exit", comment: "Press again to exit")
    }

    func isArmed(at now: Date = Date()) -> Bool {
        guard let deadline else { return false }
        return now <= deadline
    }

    func remainingInterval(at now: Date = Date()) -> TimeInterval? {
        guard let deadline, now <= deadline else { return nil }
        return max(0, deadline.timeIntervalSince(now))
    }

    /// 首次按返回进入确认窗口并返回 `false`；窗口内再次触发则清空并返回 `true`。
    mutating func armOrConfirm(at now: Date = Date()) -> Bool {
        if isArmed(at: now) {
            deadline = nil
            return true
        }
        deadline = now.addingTimeInterval(window)
        return false
    }

    mutating func reset() {
        deadline = nil
    }
}

/// 统一计分板短暂 Toast 状态控制器（代次防旧任务误清）。
@MainActor
@Observable
final class ScoreboardToastPresenter {
    private(set) var message: String?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var dismissTask: Task<Void, Never>?

    init(initialMessage: String? = nil) {
        self.message = initialMessage
    }

    func show(_ text: String, duration: TimeInterval = 2.0) {
        generation &+= 1
        let token = generation
        message = text
        dismissTask?.cancel()
        dismissTask = Task { @MainActor [weak self] in
            let nanos = UInt64(max(0, duration) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled, let self, self.generation == token else { return }
            self.message = nil
        }
    }

    func clear() {
        generation &+= 1
        dismissTask?.cancel()
        dismissTask = nil
        message = nil
    }
}

/// 统一沉浸式工具栏显隐状态控制器（1.5 秒自动隐藏，退出确认窗口期间自动延长）。
@MainActor
@Observable
final class ScoreboardImmersiveChromeController {
    private(set) var chromeVisible = true
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var hideTask: Task<Void, Never>?

    func shouldShowChrome(
        immersiveMode: Bool,
        blocked: Bool,
        hiddenByStyleEditor: Bool = false
    ) -> Bool {
        !hiddenByStyleEditor && (!immersiveMode || chromeVisible || blocked)
    }

    func reveal(
        immersiveMode: Bool,
        blocked: Bool,
        exitDeadline: Date? = nil,
        shouldKeepVisible: @escaping () -> Bool
    ) {
        chromeVisible = true
        generation &+= 1
        hideTask?.cancel()
        hideTask = nil
        guard immersiveMode, !blocked else { return }
        let hideDelay: TimeInterval
        if let exitDeadline, Date() <= exitDeadline {
            hideDelay = max(exitDeadline.timeIntervalSinceNow, 0) + 0.05
        } else {
            hideDelay = 1.5
        }
        let token = generation
        hideTask = Task { @MainActor [weak self] in
            let nanos = UInt64(max(0, hideDelay) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled, let self, self.generation == token else { return }
            guard !shouldKeepVisible() else { return }
            self.chromeVisible = false
        }
    }

    func updateForBlocking(
        immersiveMode: Bool,
        blocked: Bool,
        exitDeadline: Date? = nil,
        shouldKeepVisible: @escaping () -> Bool
    ) {
        if blocked || !immersiveMode {
            cancel()
            chromeVisible = true
        } else {
            reveal(
                immersiveMode: immersiveMode,
                blocked: false,
                exitDeadline: exitDeadline,
                shouldKeepVisible: shouldKeepVisible
            )
        }
    }

    func cancel() {
        generation &+= 1
        hideTask?.cancel()
        hideTask = nil
    }
}

/// 统一 240ms 单双击分流控制器（对齐安卓 ScoreboardDoubleTapSubtractHandler）。
///
/// 挂起窗口内同侧第二次点击触发 `onSubtract`；异侧点击先立刻结算挂起侧 `onCommit`，
/// 再为新侧重新开启挂起窗口；窗口到期自动结算单击。
@MainActor
@Observable
final class ScoreboardDoubleTapSubtractController<Side: Equatable> {
    static var defaultWindow: TimeInterval { 0.24 }

    @ObservationIgnored private var pendingSide: Side?
    @ObservationIgnored private var pendingAt: Date = .distantPast
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var commitTask: Task<Void, Never>?
    let window: TimeInterval

    init(window: TimeInterval = 0.24) {
        self.window = window
    }

    var hasPendingTap: Bool { pendingSide != nil }

    func cancel() {
        pendingSide = nil
        generation &+= 1
        commitTask?.cancel()
        commitTask = nil
    }

    func handleTap(
        side: Side,
        enabled: Bool,
        now: Date = Date(),
        onCommit: @escaping (Side) -> Void,
        onSubtract: @escaping (Side) -> Void
    ) {
        guard enabled else {
            cancel()
            onCommit(side)
            return
        }
        if let previous = pendingSide {
            if previous == side, now.timeIntervalSince(pendingAt) <= window {
                cancel()
                onSubtract(side)
                return
            }
            cancel()
            onCommit(previous)
        }
        pendingSide = side
        pendingAt = now
        generation &+= 1
        let token = generation
        let delay = window
        commitTask = Task { @MainActor [weak self] in
            let nanos = UInt64(max(0, delay) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled, let self,
                  self.generation == token,
                  self.pendingSide == side else { return }
            self.pendingSide = nil
            onCommit(side)
        }
    }
}

/// 统一完赛查看记录详情的全屏弹窗壳。
private struct ScoreboardRecordDetailCoverModifier: ViewModifier {
    @Binding var isPresented: Bool
    let recordID: String

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $isPresented) {
            NavigationStack {
                ScoreboardRecordDetailPage(recordId: recordID)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            ModalCloseButton { isPresented = false }
                        }
                    }
            }
        }
    }
}

/// 统一计分面板左滑撤销 / 上滑加分 / 下滑减分手势（与单击手势共存，不拦截点击）。
private struct ScoreboardPanelSwipeGestureModifier: ViewModifier {
    let enabled: Bool
    let onSwipeStart: (() -> Void)?
    let onUndo: () -> Void
    let onSwipeUp: () -> Void
    let onSwipeDown: () -> Void

    func body(content: Content) -> some View {
        content.simultaneousGesture(
            DragGesture(minimumDistance: 50)
                .onEnded { value in
                    guard enabled else { return }
                    onSwipeStart?()
                    if value.translation.width < -50 && abs(value.translation.height) < 50 {
                        onUndo()
                    } else if value.translation.height < -50 && abs(value.translation.width) < 50 {
                        onSwipeUp()
                    } else if value.translation.height > 50 && abs(value.translation.width) < 50 {
                        onSwipeDown()
                    }
                }
        )
    }
}

extension View {
    func scoreboardRecordDetailCover(
        isPresented: Binding<Bool>,
        recordID: String
    ) -> some View {
        modifier(ScoreboardRecordDetailCoverModifier(isPresented: isPresented, recordID: recordID))
    }

    func scoreboardPanelSwipeGesture(
        enabled: Bool,
        onSwipeStart: (() -> Void)? = nil,
        onUndo: @escaping () -> Void,
        onSwipeUp: @escaping () -> Void,
        onSwipeDown: @escaping () -> Void
    ) -> some View {
        modifier(
            ScoreboardPanelSwipeGestureModifier(
                enabled: enabled,
                onSwipeStart: onSwipeStart,
                onUndo: onUndo,
                onSwipeUp: onSwipeUp,
                onSwipeDown: onSwipeDown
            )
        )
    }
}

private struct EditDoneFrameKey: PreferenceKey {
    static let defaultValue = CGRect.zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if !next.isEmpty { value = next }
    }
}

private extension EnvironmentValues {
    @Entry var scoreboardEditDoneFrame: CGRect = .zero
}

private struct ScoreboardEditControlRow: ViewModifier {
    @Environment(\.scoreboardEditDoneFrame) private var done
    @State private var row = CGRect.zero
    var pairedWidth: CGFloat?

    private var adjustment: CGSize {
        if let pairedWidth, !done.isEmpty, !row.isEmpty {
            let rightRow = row.midX < pairedWidth / 2
                ? row.offsetBy(dx: pairedWidth - 2 * row.midX, dy: 0) : row
            // Basketball's two wide metric groups fill their panels. Keep both rows
            // aligned by taking just the actual overlap out of their gap to the score.
            if rightRow.intersects(done) {
                return CGSize(width: 0, height: done.minY - row.maxY - 4)
            }
            return .zero
        }
        return CGSize(width: ScoreboardLayoutMetrics.editRowOffset(row: row, done: done), height: 0)
    }

    func body(content: Content) -> some View {
        // Measure the unshifted hit area so moving the row never feeds back into layout.
        content
            .offset(adjustment)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { row = $0 }
    }
}

extension View {
    func scoreboardEditControlRow(pairedWidth: CGFloat? = nil) -> some View {
        modifier(ScoreboardEditControlRow(pairedWidth: pairedWidth))
    }
}

/// Editing replaces the lower-right menu with one always-visible commit button.
struct ScoreboardEditDoneButton: View {
    var identifier = "scoreboard_edit_button"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "checkmark")
                .font(.system(size: ScoreboardConstants.buttonIconSize))
                .foregroundStyle(Color.white)
                .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                .background(Circle().fill(Theme.primary))
        }
        .buttonStyle(.plain)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: EditDoneFrameKey.self, value: proxy.frame(in: .global))
            }
        }
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(NSLocalizedString("done", value: "完成", comment: ""))
        .padding([.bottom, .trailing], ScoreboardConstants.buttonPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }
}
