import Observation
import SwiftUI
import UIKit

extension EnvironmentValues {
    @Entry var scoreboardEntryReady = true
    @Entry var scoreboardEntryHintPending = false
    @Entry var scoreboardEntryGameType: GameType? = nil
    @Entry var scoreboardEntryPresentation: ScoreboardEntryPresentation? = nil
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

/// Pure policy governing the iPhone portrait-to-landscape scoreboard entry transition.
enum ScoreboardEntryTransitionPolicy {
    /// 对齐鸿蒙 `ScoreboardEntryTransition` 的 1500ms 兜底，超时强制淡出遮罩。
    static let fallbackTimeoutMs: Int = 1_500
    static let readyDismissDelayMs: Int = 80
    /// 对齐鸿蒙遮罩退场 `OPACITY.animation({ duration: 110 })`。
    static let dismissFadeDuration: Double = 0.11

    static func requestsLandscapeOnly(_ orientation: UIInterfaceOrientationMask?) -> Bool {
        guard let orientation else { return false }
        return orientation.contains(.landscape) && !orientation.contains(.portrait)
    }

    static func isOrientationReady(
        targetOrientation: UIInterfaceOrientationMask?,
        viewportSize: CGSize
    ) -> Bool {
        guard requestsLandscapeOnly(targetOrientation) else { return true }
        return viewportSize.width > 0
            && viewportSize.height > 0
            && viewportSize.width > viewportSize.height
    }

    static func shouldShowTransition(
        usesPadLayout: Bool,
        targetOrientation: UIInterfaceOrientationMask?,
        currentInterfaceOrientation: UIInterfaceOrientation?,
        viewportSize: CGSize,
        reduceMotion: Bool,
        animationsEnabled: Bool = UIView.areAnimationsEnabled
    ) -> Bool {
        guard !usesPadLayout,
              !reduceMotion,
              animationsEnabled,
              requestsLandscapeOnly(targetOrientation) else {
            return false
        }
        if viewportSize.width > 0 && viewportSize.height > 0 {
            return viewportSize.height > viewportSize.width
        }
        return currentInterfaceOrientation?.isPortrait == true
    }

    static func iconAssetName(for gameType: GameType?) -> String? {
        gameType.map(AppCatalogIconAssets.game)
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

/// Observe the board, not its toolbar. Reopening a menu or editing a score must not
/// start another entry delay. A resize cancels the pending wait during rotation.
struct ScoreboardEntrySurface: ViewModifier {
    let orientation: UIInterfaceOrientationMask?
    @Environment(\.scoreboardEntryGameType) private var entryGameType
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scoreboardEntryPresentation) private var presentation
    @State private var viewport: CGSize = .zero
    @State private var ready = false
    @State private var hasEvaluatedTransition = false
    @State private var showEntryTransition = false

    func body(content: Content) -> some View {
        content
            .environment(\.scoreboardEntryReady, ready)
            .overlay {
                if showEntryTransition, let entryGameType {
                    ScoreboardPortraitToLandscapeTransitionOverlay(gameType: entryGameType)
                        .transition(.opacity)
                        .zIndex(9_500)
                }
            }
            .onAppear {
                evaluateInitialTransitionIfNeeded(viewportSize: viewport)
            }
            .onChange(of: reduceMotion) { _, reduced in
                if reduced && showEntryTransition {
                    endEntryTransition(animated: false)
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                if !ready { viewport = size }
                if !hasEvaluatedTransition, size.width > 0, size.height > 0 {
                    evaluateInitialTransitionIfNeeded(viewportSize: size)
                }
                if showEntryTransition,
                   ScoreboardEntryTransitionPolicy.isOrientationReady(
                       targetOrientation: orientation,
                       viewportSize: size
                   ) {
                    dismissEntryTransitionAfterSettle()
                }
            }
            .task(id: showEntryTransition) {
                guard showEntryTransition else { return }
                do {
                    try await Task.sleep(for: .milliseconds(ScoreboardEntryTransitionPolicy.fallbackTimeoutMs))
                } catch {
                    return
                }
                guard !Task.isCancelled, showEntryTransition else { return }
                dismissEntryTransition(animated: !reduceMotion && UIView.areAnimationsEnabled)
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
        if ScoreboardEntryTransitionPolicy.shouldShowTransition(
            usesPadLayout: Theme.usesPadLayout,
            targetOrientation: orientation,
            currentInterfaceOrientation: currentInterface,
            viewportSize: viewportSize,
            reduceMotion: reduceMotion
        ) {
            showEntryTransition = true
            presentation?.transitionActive = true
        } else {
            presentation?.transitionActive = false
        }
        presentation?.transitionResolved = true
    }

    private func dismissEntryTransitionAfterSettle() {
        let shouldAnimate = !reduceMotion && UIView.areAnimationsEnabled
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(ScoreboardEntryTransitionPolicy.readyDismissDelayMs))
            dismissEntryTransition(animated: shouldAnimate)
        }
    }

    private func dismissEntryTransition(animated: Bool) {
        guard showEntryTransition else { return }
        endEntryTransition(animated: animated)
    }

    /// 遮罩退场（含淡出耗时）后才通知入口：使用说明与开局弹窗都要等遮罩彻底消失。
    private func endEntryTransition(animated: Bool) {
        guard showEntryTransition else {
            presentation?.transitionActive = false
            return
        }
        let presentation = presentation
        let fade = animated ? ScoreboardEntryTransitionPolicy.dismissFadeDuration : 0
        if animated {
            withAnimation(.easeOut(duration: fade)) {
                showEntryTransition = false
            }
        } else {
            showEntryTransition = false
        }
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
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(NSLocalizedString("done", value: "完成", comment: ""))
        .padding([.bottom, .trailing], ScoreboardConstants.buttonPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }
}
