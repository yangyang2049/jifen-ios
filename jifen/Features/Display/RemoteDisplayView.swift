import SwiftUI

// MARK: - 显示端全屏页（对齐安卓 RemoteDisplayScreen）

/// 显示端（加入观看）全屏渲染页：连接中 / 等待 / 直播 / 结束 / 错误 五态。
/// 行为对齐安卓：屏幕常亮、点屏唤出返回按钮（3 秒自动隐藏）、
/// 返回按钮 3 秒内双击退出（长按直接退出）。
struct RemoteDisplayView: View {
    @ObservedObject var session: RemoteDisplaySession
    /// 覆盖层（pushCover）展示时由宿主关闭；为空时沿用 dismiss。
    var onClose: (() -> Void)? = nil

    /// 左上联动入口与左下返回共用一个 3 秒可见状态。
    @State private var controlsVisible = false
    @State private var rosterBottom: CGFloat = 0
    @State private var ballRowInset: CGFloat = 0
    @State private var controlsHideRevision = 0
    @State private var showExitConfirmation = false
    @State private var toastMessage: String?
    /// 接收端自己的多人计分分页锚点（对齐安卓 viewerAnchor）：
    /// 横屏每页 15 人、竖屏每页 9 人；翻页只影响本接收端，不改变发送手机的大屏选择。
    @State private var multiScoreViewerAnchor = 0
    /// 纯显示端同步入口默认隐藏：轻点画面与返回按钮一起出现，再点入口打开只读面板。
    @State private var showSyncPanel = false
    @State private var showLeaveConfirmation = false
    @State private var didAutoShowControls = false
    @Environment(\.dismiss) private var dismiss

    private static let backButtonAutoHideMs: UInt64 = 3000

    var body: some View {
        ZStack {
            Color(hex: "071017").ignoresSafeArea()

            content

            if session.controllerStatus == .away, session.displayState != nil {
                controllerAwayOverlay
            }

            if session.controllerStatus == .disconnected {
                controllerDisconnectedOverlay
            }

            floatingBackButton

            if shouldShowDisplaySyncEntry {
                displaySyncEntry
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: controlsVisible)
        .onPreferenceChange(SnookerRosterBottomKey.self) { rosterBottom = $0 }
        .onPreferenceChange(PoolBallRowInsetKey.self) { ballRowInset = $0 }
        .onAppear { autoShowControlsOnFirstLive() }
        .onChange(of: session.mode) { _, _ in
            autoShowControlsOnFirstLive()
        }
        .alert(
            NSLocalizedString("scoring_room_leave_confirm_title", value: "退出房间？", comment: ""),
            isPresented: $showExitConfirmation
        ) {
            Button(NSLocalizedString("cancel", value: "取消", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("scoring_room_leave", value: "退出房间", comment: ""), role: .destructive) {
                exitImmediately()
            }
        } message: {
            Text(NSLocalizedString("scoring_room_leave_confirm_message", value: "退出后会断开和本房间的连接。再次加入时，请重新输入房间码。", comment: ""))
        }
        .overlay {
            if showSyncPanel {
                displaySyncPanel.transition(.opacity)
            }
        }
        .overlay {
            if showLeaveConfirmation {
                CoScoringConfirmDialog(
                    title: NSLocalizedString("scoring_room_leave_confirm_title", value: "退出房间？", comment: ""),
                    message: NSLocalizedString("scoring_room_leave_confirm_message", value: "退出后会断开和本房间的连接。再次加入时，请重新输入房间码。", comment: ""),
                    confirmTitle: NSLocalizedString("scoring_room_confirm_leave", value: "确认退出", comment: ""),
                    confirmIdentifier: "co_score_display_confirm_leave",
                    onCancel: { showLeaveConfirmation = false },
                    onConfirm: {
                        showLeaveConfirmation = false
                        exitImmediately()
                    }
                )
                .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        // 对齐安卓 RemoteDisplayHost：整页锁定方向（等待/连接/直播/结束均如此），
        // 手机默认横屏（OrientationPolicy.resolveScoreboardOrientation），
        // iPad 无强制横屏偏好时跟随设备；推分状态携带 orientation 时按其锁定。
        .lockOrientation(displayOrientationMask)
        .toolbar(.hidden, for: .tabBar)
        .toolbar(.hidden, for: .navigationBar)
        .persistentSystemOverlays(.hidden)
        .contentShape(Rectangle())
        .onTapGesture { revealBackButton() }
        .keepsScreenAwake()
        .onDisappear {
            // 兜底：显示页被父级关闭时也要断开连接并注销监听。
            session.stop()
        }
        .overlay {
            if let toastMessage {
                ToastView(message: toastMessage)
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: 方向

    private var displayOrientationMask: UIInterfaceOrientationMask {
        if let orientation = session.displayState?.orientation {
            return orientationMask(for: orientation)
        }
        // 无推分状态时：手机默认横屏；iPad 由 lockOrientation 按偏好决定是否跟随设备。
        return .landscape
    }

    private func orientationMask(for orientation: ScoreboardDisplayOrientation) -> UIInterfaceOrientationMask {
        switch orientation {
        case .landscape: return .landscape
        case .portrait: return .portrait
        }
    }

    // MARK: 内容态

    @ViewBuilder
    private var content: some View {
        switch session.mode {
        case .live, .finished:
            if let state = session.displayState {
                ScoreboardExternalLiveView(
                    state: state,
                    projection: .synchronizedDisplay,
                    multiScoreAnchorPlayer: multiScoreViewerAnchor,
                    onMultiScorePage: multiScorePageCallback(for: state),
                    // 断线/离开时状态横幅优先，休息时间条让位（对齐安卓 controllerStatus 判定）。
                    restBarEnabled: session.controllerStatus == .none || session.controllerStatus == .away,
                    onExit: exitImmediately
                )
                .accessibilityIdentifier("remote_display_live")
                .id("\(state.gameType)-\(state.layoutKind.rawValue)")
                .transition(.opacity)
                // 重新开局（结束态回到进行中）回到第一屏，与安卓 viewerAnchor 复位一致。
                .onChange(of: state.result?.ended ?? false) { wasEnded, ended in
                    if wasEnded, !ended { multiScoreViewerAnchor = 0 }
                }
                // 名单变短时把锚点夹回有效范围，避免名单再变长时停在旧屏。
                .onChange(of: state.players?.count ?? 0) { _, count in
                    multiScoreViewerAnchor = min(multiScoreViewerAnchor, max(0, count - 1))
                }
            } else {
                waitingPanel
            }
        case .connecting:
            ProgressView()
                .tint(.white)
                .scaleEffect(1.4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .error:
            errorPanel
        case .waiting:
            waitingPanel
        }
    }

    /// 接收端分页回调：参数是目标屏首位的全局锚点玩家下标（翻页只改本接收端）。
    /// 结束态与安卓一致不再提供箭头，只留圆点展示当前屏。
    private func multiScorePageCallback(for state: ScoreboardDisplayState) -> ((Int) -> Void)? {
        guard state.result?.ended != true else { return nil }
        return { anchor in multiScoreViewerAnchor = anchor }
    }

    /// 等待/无内容态：App 图标 + 横排翻页时钟 + 等待文案（对齐安卓 DisplayIdleWaitingPanel）。
    private var waitingPanel: some View {
        let isLargeDisplay = Theme.usesPadLayout
        return GeometryReader { proxy in
            let baseCardWidth: CGFloat = isLargeDisplay ? 140 : 72
            let ratio = FlipClockLayoutMetrics.mechanicalGapRatio
            let groupGap: CGFloat = isLargeDisplay ? 28 : 16
            let horizontalPadding: CGFloat = isLargeDisplay ? 64 : 32
            let availableWidth = max(proxy.size.width - horizontalPadding, 1)
            let fittedCardWidth = max((availableWidth - groupGap * 2) / (6 + 3 * ratio), 1)
            let cardWidth = min(baseCardWidth, fittedCardWidth)
            let digitPairGap = cardWidth * ratio
            let cardHeight = cardWidth * 1.5

            VStack(spacing: isLargeDisplay ? 32 : 24) {
                Image("AppLogo")
                    .resizable()
                    .frame(width: isLargeDisplay ? 72 : 48, height: isLargeDisplay ? 72 : 48)
                    .clipShape(RoundedRectangle(
                        cornerRadius: isLargeDisplay ? 17 : 12,
                        style: .continuous
                    ))
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    FlipClockFace(
                        date: context.date,
                        cardWidth: cardWidth,
                        cardHeight: cardHeight,
                        digitGap: digitPairGap,
                        groupGap: groupGap,
                        showShadow: false,
                        mechanical: true
                    )
                }
                if session.controllerStatus != .disconnected {
                    Text(NSLocalizedString("sync_display_waiting_title", value: "等待分享端推分", comment: ""))
                        .font(.system(size: isLargeDisplay ? 20 : 18, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.horizontal, 32)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var errorPanel: some View {
        VStack(spacing: 20) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(.white.opacity(0.72))
            Text(session.errorMessage ?? NSLocalizedString(
                "sync_display_error_generic",
                value: "连接已断开",
                comment: ""
            ))
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Theme.lg)

            Button {
                exitImmediately()
            } label: {
                Text(NSLocalizedString("sync_display_exit", value: "退出显示端", comment: ""))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 160, height: 48)
            }
            .background(.white.opacity(0.14), in: Capsule())
        }
        .accessibilityIdentifier("remote_display_error")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: 遮罩

    // 对齐安卓 RemoteDisplayAwayPill：右上角小胶囊（黑 46% + 琥珀圆点），避免遮挡比赛信息。
    private var controllerAwayOverlay: some View {
        VStack {
            HStack {
                Spacer()
                HStack(spacing: 7) {
                    Circle()
                        .fill(Color(hex: "FFC44D").opacity(0.68))
                        .frame(width: 6, height: 6)
                    Text(NSLocalizedString("cast_controller_away", value: "控制端暂离", comment: ""))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }
                .padding(.horizontal, Theme.spacing)
                .padding(.vertical, 7)
                .background(.black.opacity(0.46), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.top, Theme.padding)
                .padding(.trailing, Theme.padding)
            }
            Spacer()
        }
        .allowsHitTesting(false)
    }

    private var controllerDisconnectedOverlay: some View {
        ZStack {
            Color.black.opacity(0.62).ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "wifi.slash")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(.white.opacity(0.8))
                Text(NSLocalizedString(
                    "sync_display_disconnected_title",
                    value: "与分享端的连接已断开",
                    comment: ""
                ))
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                Text(NSLocalizedString(
                    "sync_display_disconnected_message",
                    value: "正在尝试自动重连，你也可以退出显示端",
                    comment: ""
                ))
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.68))

                Button {
                    exitImmediately()
                } label: {
                    Text(NSLocalizedString("sync_display_exit", value: "退出显示端", comment: ""))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 160, height: 48)
                }
                .background(.white.opacity(0.14), in: Capsule())
            }
            .padding(Theme.lg)
        }
    }

    // MARK: 纯显示同步入口（默认隐藏）

    private var shouldShowDisplaySyncEntry: Bool {
        controlsVisible &&
            session.mode != .connecting &&
            session.mode != .error &&
            session.controllerStatus != .disconnected
    }

    private var displaySyncEntry: some View {
        VStack {
            HStack {
                Button {
                    showSyncPanel = true
                } label: {
                    RoomSyncRadioIcon()
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .frame(width: 48, height: 48)
                        .background(Color(hex: "22C55E"), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("remote_display_sync_entry")
                Spacer()
            }
            .padding(.leading, 20 + displaySafeInsets.left)
            .padding(.top, max(20, rosterBottom + 6))
            Spacer()
        }
    }

    private var displaySyncPanel: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { showSyncPanel = false }
            VStack(spacing: 12) {
                HStack {
                    Text(NSLocalizedString("scoring_room_role_display", value: "只看比分", comment: ""))
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Button { showSyncPanel = false } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(.white.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                Text(displayConnectionText)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.syncDialogStatusSecondary)
                HStack(spacing: 6) {
                    Text(NSLocalizedString("scoring_room_code_label", value: "房间码", comment: ""))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.syncDialogStatusSecondary)
                    Text(CoScoreRoomCode.sixDigits(session.joinedCode))
                        .font(.system(size: 20, weight: .semibold, design: .monospaced))
                        .kerning(2)
                        .foregroundStyle(.white)
                        .accessibilityIdentifier("remote_display_room_code")
                }
                Text(NSLocalizedString("scoring_room_readonly_hint", value: "可以实时看比分", comment: ""))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.syncDialogStatusSecondary)
                Button {
                    showSyncPanel = false
                    showLeaveConfirmation = true
                } label: {
                    Text(NSLocalizedString("scoring_room_leave", value: "退出房间", comment: ""))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color(hex: "FF453A"))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .overlay(Capsule().strokeBorder(Color(hex: "FF453A"), lineWidth: 1))
                .accessibilityIdentifier("remote_display_leave")
            }
            .padding(20)
            .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, Theme.lg)
            .frame(maxWidth: 360)
        }
    }

    private var displayConnectionText: String {
        switch session.connectionState {
        case .connected: return NSLocalizedString("sync_connected_service", value: "已连接到同步服务", comment: "")
        case .connecting: return NSLocalizedString("sync_connecting", value: "正在连接同步服务…", comment: "")
        case .reconnecting: return NSLocalizedString("sync_reconnecting", value: "正在重新连接同步服务…", comment: "")
        case .disconnected: return NSLocalizedString("sync_disconnected", value: "未连接到同步服务", comment: "")
        }
    }

    private var displaySafeInsets: UIEdgeInsets {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        return scene?.windows.first(where: { $0.isKeyWindow })?.safeAreaInsets ?? .zero
    }

    // MARK: 悬浮返回按钮

    /// 对齐安卓 shouldShowRemoteDisplayBackButton：结束态 / 断开遮罩已有退出入口时隐藏。
    private var shouldShowBackButton: Bool {
        session.mode != .finished &&
            session.controllerStatus != .disconnected &&
            session.mode != .error &&
            controlsVisible
    }

    private var floatingBackButton: some View {
        VStack {
            Spacer()
            HStack {
                if shouldShowBackButton {
                    Button {
                        // 单击左下返回：弹出系统浅色确认框，不再依赖双击。
                        showExitConfirmation = true
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .background(.black.opacity(0.55), in: Circle())
                    }
                    .accessibilityIdentifier("remote_display_back")
                    .transition(.opacity)
                }
                Spacer()
            }
            .padding(.leading, 20)
            .padding(.bottom, max(20, ballRowInset))
        }
        .animation(.easeInOut(duration: 0.2), value: shouldShowBackButton)
    }

    /// 首次 live 与 Android LaunchedEffect 一致：同时露出同步入口和返回，3 秒后一起淡出。
    private func autoShowControlsOnFirstLive() {
        guard session.mode == .live, !didAutoShowControls else { return }
        didAutoShowControls = true
        withAnimation(.easeInOut(duration: 0.2)) { controlsVisible = true }
        controlsHideRevision += 1
        scheduleControlsHide()
    }

    private func revealBackButton() {
        guard session.mode != .finished,
              session.controllerStatus != .disconnected,
              session.mode != .error else { return }
        withAnimation(.easeInOut(duration: 0.2)) { controlsVisible = true }
        controlsHideRevision += 1
        scheduleControlsHide()
    }

    private func scheduleControlsHide() {
        let revision = controlsHideRevision
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: Self.backButtonAutoHideMs * 1_000_000)
            guard revision == controlsHideRevision, !showSyncPanel else { return }
            withAnimation(.easeInOut(duration: 0.2)) { controlsVisible = false }
        }
    }

    // MARK: 退出

    private func exitImmediately() {
        session.stop()
        if let onClose { onClose() } else { dismiss() }
    }

    private func showToast(_ message: String) {
        toastMessage = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            toastMessage = nil
        }
    }
}
