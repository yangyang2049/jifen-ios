import Observation
import SwiftUI
import UIKit

extension EnvironmentValues {
    @Entry var scoreboardEntryGameType: GameType? = nil
}

/// Pure policy governing the iPhone portrait-to-landscape scoreboard entry transition.
enum ScoreboardEntryTransitionPolicy {
    static let fallbackTimeoutMs: Int = 1_200
    static let readyDismissDelayMs: Int = 80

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

private struct ScoreboardPortraitToLandscapeTransitionOverlay: View {
    let gameType: GameType

    var body: some View {
        ZStack {
            Theme.backgroundColor.ignoresSafeArea()
            VStack(spacing: 14) {
                AppCatalogIcon(gameType: gameType, size: 96, artworkSize: 96)
                    .shadow(color: Color.black.opacity(0.24), radius: 14, y: 6)
                Text(gameType.displayName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            .padding(24)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .accessibilityIdentifier("scoreboard_entry_rotation_transition")
    }
}

struct ScoreboardEntrySurface: ViewModifier {
    let orientation: UIInterfaceOrientationMask?
    @Environment(\.scoreboardEntryGameType) private var entryGameType
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewport: CGSize = .zero
    @State private var hasEvaluatedTransition = false
    @State private var showEntryTransition = false

    func body(content: Content) -> some View {
        content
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
                    showEntryTransition = false
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                if !hasEvaluatedTransition { viewport = size }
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
        }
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
        if animated {
            withAnimation(.easeOut(duration: 0.22)) {
                showEntryTransition = false
            }
        } else {
            showEntryTransition = false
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
        .padding(2)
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
