import SwiftUI
import Combine
import ScoreCore

// MARK: - 计分房间首页（创建即有码 / 六位码加入 / 仅观看）

struct CoScoringRoomHomeView: View {
    @ObservedObject private var session = CoScoringSession.shared
    @Environment(\.dismiss) private var dismiss

    @State private var codeInput = ""
    @State private var joinFormVisible = false
    @GestureState private var swipingRoomAction = false
    @State private var introExpanded = false
    @State private var activeBoard: CoScoringActiveBoard?
    @State private var showBoard = false
    @FocusState private var codeFocused: Bool
    @State private var errorText: String?
    @State private var busy = false
    @State private var showLoginSheet = false
    @State private var pendingAction: PendingAction?
    @State private var displaySession: RemoteDisplaySession?
    @State private var showDisplay = false
    private enum LandingNotice {
        case ended
        case left
    }

    @State private var endedNotice: LandingNotice?
    @State private var showEndConfirmation = false
    @State private var showLeaveConfirmation = false
    @State private var showReturnToRoom = false

    private let onExit: (() -> Void)?

    init(initialBoard: CoScoringActiveBoard? = nil, onExit: (() -> Void)? = nil) {
        _activeBoard = State(initialValue: initialBoard)
        _showBoard = State(initialValue: initialBoard != nil)
        self.onExit = onExit
    }

    enum PendingAction {
        case create
        case joinCoScoring
        case joinDisplay
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                if session.isActive {
                    CoScoringRoomContent(
                        onOpenBoard: { board in
                            if activeBoard !== board { activeBoard?.detach() }
                            activeBoard = board
                            showBoard = true
                        },
                        onExitRequested: {
                            if session.isHost {
                                showEndConfirmation = true
                            } else {
                                showLeaveConfirmation = true
                            }
                        }
                    )
                } else {
                    landing
                }
            }
            .accessibilityHidden(showBoard)

            // 原生板覆盖整个房间页（含标题栏），退出后回到同一房间详情。
            if showBoard, let activeBoard {
                CoScoringBoardView(board: activeBoard, onExit: requestBoardExit)
                .id(ObjectIdentifier(activeBoard))
                .transition(.opacity)
                .zIndex(10)
            }
        }
        .background(Theme.backgroundColor.ignoresSafeArea())
        .allowsHitTesting(!showLeaveConfirmation)
        .accessibilityHidden(showLeaveConfirmation)
        .overlay {
            if showLeaveConfirmation {
                leaveConfirmationDialog
                    .transition(.opacity)
            }
        }
        .alert(
            NSLocalizedString("co_score_end_confirm_title", value: "结束房间？", comment: ""),
            isPresented: $showEndConfirmation
        ) {
            Button(NSLocalizedString("cancel", value: "取消", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("co_score_end_room", value: "结束房间", comment: ""), role: .destructive) {
                Task {
                    if await session.endRoom() {
                        endedNotice = .ended
                    }
                }
            }
        } message: {
            Text(NSLocalizedString("co_score_end_confirm_message", value: "结束后协作手机和显示端都会断开，恢复记录同时清除。", comment: ""))
        }
        .alert(
            NSLocalizedString("exit", value: "退出", comment: ""),
            isPresented: $showReturnToRoom
        ) {
            Button("cancel", role: .cancel) {}
            Button("exit") {
                Task {
                    if await session.returnToRoomDetails() { closePresentedBoard() }
                }
            }
        } message: {
            Text("co_score_host_leave_message")
        }
        .onChange(of: session.snapshot?.projectStartRevision ?? 0) { _, generation in
            guard showBoard, let activeBoard, activeBoard.projectStartRevision != generation,
                  let frame = session.snapshot, let gameType = frame.gameType else { return }
            activeBoard.detach()
            if let replacement = CoScoringActiveBoard.make(snapshot: frame, gameType: gameType) {
                self.activeBoard = replacement
            } else {
                self.activeBoard = nil
                showBoard = false
            }
        }
        .interactiveDismissDisabled(session.isGuest || showEndConfirmation || showLeaveConfirmation)
        .onChange(of: session.isActive) { _, active in
            if active {
                endedNotice = nil
            } else {
                showEndConfirmation = false
                showLeaveConfirmation = false
            }
        }
        .onChange(of: session.lastServerEndedRoomID) { _, roomID in
            guard roomID != nil, !session.isActive else { return }
            closePresentedBoard()
            joinFormVisible = false
            endedNotice = .ended
        }
        .sheet(isPresented: $showLoginSheet, onDismiss: consumePendingAction) {
            RoomLoginPrompt()
        }
        // 显示端是整页页面：从右侧推入，但保留 3 秒双击/长按防误退保护，禁用单次左滑关闭。
        .pushCover(isPresented: $showDisplay, allowsEdgeSwipe: false) {
            if let displaySession {
                RemoteDisplayView(session: displaySession, onClose: { showDisplay = false })
            }
        }
        .onAppear { session.refreshRecovery() }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(NSLocalizedString("done", value: "完成", comment: "")) {
                    codeFocused = false
                }
                .accessibilityIdentifier("co_score_keyboard_done")
            }
        }
    }

    private var leaveConfirmationDialog: some View {
        CoScoringConfirmDialog(
            title: NSLocalizedString("co_score_leave_confirm_title", value: "退出房间？", comment: ""),
            message: NSLocalizedString("co_score_leave_confirm_message", value: "退出后会释放协作名额；房主仍可继续房间。", comment: ""),
            confirmTitle: NSLocalizedString("co_score_leave_room", value: "退出", comment: ""),
            confirmIdentifier: "co_score_confirm_leave",
            useBoardAppearance: showBoard,
            onCancel: { showLeaveConfirmation = false },
            onConfirm: {
                showLeaveConfirmation = false
                Task {
                    if await session.leaveRoom() {
                        closePresentedBoard()
                        endedNotice = .left
                    }
                }
            }
        )
    }

    private func requestBoardExit() {
        guard session.isActive else { closePresentedBoard(); return }
        if session.isHost { showReturnToRoom = true }
        else { showLeaveConfirmation = true }
    }

    private func closePresentedBoard() {
        activeBoard?.detach()
        activeBoard = nil
        showBoard = false
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button(action: headerBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("back", value: "返回", comment: ""))
            .accessibilityIdentifier("co_score_room_back")

            Text(NSLocalizedString("scoring_room_title", value: "计分房间", comment: ""))
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.pageHorizontalInset)
        .padding(.top, Theme.sm)
        .padding(.bottom, Theme.xs)
        .background(Theme.backgroundColor)
    }

    private func headerBack() {
        if session.isGuest {
            showLeaveConfirmation = true
        } else if let onExit {
            onExit()
        } else {
            dismiss()
        }
    }

    private var landing: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 12) {
                if !joinFormVisible {
                    if endedNotice == .ended {
                        roomEndedBanner
                    } else if endedNotice == .left {
                        Text(NSLocalizedString("co_score_left", value: "已退出房间", comment: ""))
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("co_score_ended_notice")
                    }
                }

                if !joinFormVisible {
                    ScoreSyncIllustration(scene: .room)
                }
                introCard

                if let recovery = session.recovery {
                    recoveryCard(recovery)
                }

                if joinFormVisible {
                    joinFormCard
                        .task { codeFocused = true }
                } else {
                    VStack(spacing: 12) {
                        createButton
                        joinToggleButton
                    }
                    // 横滑的起点和终点都可能在同一长按钮内，滑动期间取消按钮按压。
                    .disabled(swipingRoomAction)
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 12, coordinateSpace: .global)
                            .updating($swipingRoomAction) { value, swiping, _ in
                                if abs(value.translation.width) > abs(value.translation.height) {
                                    swiping = true
                                }
                            }
                    )
                }

                if !joinFormVisible, let errorText {
                    Text(errorText)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.destructiveText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Theme.xs)
                }
            }
            .padding(.horizontal, Theme.pageHorizontalInset)
            .padding(.top, Theme.sm)
            .padding(.bottom, 40)
            .frame(maxWidth: Theme.secondaryPageContentMaxWidth)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var roomEndedBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle")
                .font(.system(size: 19))
                .accessibilityHidden(true)
            Text(NSLocalizedString("co_score_ended", value: "房间已结束", comment: ""))
                .font(.system(size: 16, weight: .semibold))
                .accessibilityIdentifier("co_score_ended_notice")
        }
        .foregroundStyle(Theme.accentForeground)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .background(Theme.tintedFill(Theme.accentColor, lightAlpha: 0.10, darkAlpha: 0.18),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var introCard: some View {
        DisplayConnectionIntroCard(
            title: NSLocalizedString("scoring_room_lead_title", value: "如何使用计分房间", comment: ""),
            overview: NSLocalizedString(
                "scoring_room_lead_hint",
                value: "用 6 位房间码，让计分和看比分的设备连到同一块记分板。",
                comment: ""
            ),
            expandTitle: NSLocalizedString("co_score_intro_expand", value: "展开说明", comment: ""),
            collapseTitle: NSLocalizedString("co_score_intro_collapse", value: "收起", comment: ""),
            expanded: $introExpanded,
            icon: "HomeRoomIcon",
            toggleIdentifier: "co_score_intro_toggle"
        ) {
            VStack(alignment: .leading, spacing: 8) {
                Divider().foregroundStyle(Theme.divider)
                introSection(
                    heading: NSLocalizedString("scoring_room_role_host", value: "房主", comment: ""),
                    steps: [
                        NSLocalizedString("scoring_room_intro_host_create", value: "点「创建房间」，把 6 位房间码发给其他设备。", comment: ""),
                        NSLocalizedString("scoring_room_intro_host_start", value: "点「开始计分」并选择项目。需要别人帮忙时，在房间设备里授权「一起计分」。", comment: "")
                    ]
                )
                Divider().foregroundStyle(Theme.divider)
                introSection(
                    heading: NSLocalizedString("scoring_room_join", value: "加入房间", comment: ""),
                    steps: [
                        NSLocalizedString("scoring_room_intro_guest_join", value: "在另一台设备点「加入房间」，输入房间码。", comment: ""),
                        NSLocalizedString("scoring_room_intro_guest_view", value: "房主开始计分后，比分会自动显示。获得授权后也能一起计分。", comment: "")
                    ]
                )
            }
        }
    }

    private func introSection(heading: String, steps: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Theme.primary)
                    .frame(width: 3, height: 18)
                Text(heading)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
            }
            ForEach(steps, id: \.self) { step in
                HStack(alignment: .top, spacing: 8) {
                    Text("•")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.accentForeground)
                    Text(step)
                        .font(.system(size: 13))
                        .lineSpacing(4)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func recoveryCard(_ recovery: CoScoringSession.Recovery) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(NSLocalizedString("scoring_room_resume_title", value: "未结束的房间", comment: ""))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            if !recovery.shortCode.isEmpty {
                Text(recovery.shortCode)
                    .font(.system(size: 22, weight: .bold))
                    .kerning(2)
                    .foregroundStyle(Theme.accentForeground)
            }
            if let gameType = recovery.gameType {
                HStack(spacing: 8) {
                    Text(CoScoringProjectSupport.displayName(gameType))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                    if !recovery.started {
                        Text(NSLocalizedString("scoring_room_waiting_short", value: "待开赛", comment: ""))
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textSecondary)
                    } else if let score = recovery.scoreText {
                        Text(score)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("co_score_resume_score")
                    }
                }
                if recovery.scoreText != nil, let time = recovery.confirmedAt {
                    Label(time.formatted(date: .abbreviated, time: .shortened), systemImage: "clock")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            HStack(spacing: 8) {
                Button {
                    Task {
                        busy = true
                        let restored = await session.resumeFromRecovery()
                        busy = false
                        errorText = restored ? nil : session.errorMessage ?? NSLocalizedString(
                            "co_score_recovery_failed", value: "无法恢复该房间，可能已结束", comment: ""
                        )
                    }
                } label: {
                    Text(NSLocalizedString("scoring_room_resume", value: "继续房间", comment: ""))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Theme.primary, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityIdentifier("co_score_resume_button")

                Button {
                    session.forgetRecovery()
                } label: {
                    Text(NSLocalizedString("scoring_room_forget", value: "忘记该房间", comment: ""))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(height: 46)
                }
                .buttonStyle(.plain)
                .disabled(busy)
            }
        }
        .padding(Theme.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tintedFill(Theme.primary, lightAlpha: 0.10, darkAlpha: 0.18), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var createButton: some View {
        Button {
            requireLogin(.create) {
                Task {
                    busy = true
                    let created = await session.createRoom()
                    busy = false
                    if created {
                        joinFormVisible = false
                    } else {
                        errorText = session.errorMessage
                    }
                }
            }
        } label: {
            ZStack {
                if busy {
                    ProgressView().tint(.white)
                } else {
                    Text(NSLocalizedString("scoring_room_create", value: "创建房间", comment: ""))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.textOnPrimary)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .background(Theme.primary, in: Capsule())
        .disabled(busy || session.recovery != nil)
        .accessibilityIdentifier("co_score_create_button")
    }

    private var joinToggleButton: some View {
        Button {
            joinFormVisible = true
            errorText = nil
        } label: {
            Text(NSLocalizedString("scoring_room_join", value: "加入房间", comment: ""))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Theme.dialogControlBackground, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(busy || session.recovery != nil)
        .accessibilityIdentifier("co_score_join_toggle")
    }

    private var joinFormCard: some View {
        VStack(spacing: 8) {
            TextField(
                "",
                text: Binding(
                    get: { codeInput.map(String.init).joined(separator: " ") },
                    set: { newValue in
                        errorText = nil
                        codeInput = normalizedDecimalDigits(newValue, limit: 6)
                    }
                ),
                prompt: Text(NSLocalizedString("co_score_code_placeholder", value: "0 0 0 0 0 0", comment: ""))
                    .foregroundStyle(Theme.homeNeutralCardTextTertiary)
            )
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .focused($codeFocused)
            .accessibilityIdentifier("co_score_code_field")
            .font(.system(size: 20, weight: .medium))
            .foregroundStyle(Theme.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityLabel(NSLocalizedString("scoring_room_join_code_label", value: "6 位房间码", comment: ""))

            if let errorText {
                Text(errorText)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.destructiveText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                requireLogin(.joinCoScoring) { Task { await joinCoScoring() } }
            } label: {
                ZStack {
                    if busy {
                        ProgressView().tint(.white)
                    } else {
                        Text(NSLocalizedString("scoring_room_join", value: "加入房间", comment: ""))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(codeInput.count == 6 ? Color.white : Theme.textTertiary)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .background(codeInput.count == 6 ? Theme.primary : Theme.dialogControlBackground, in: Capsule())
            .disabled(busy || codeInput.count != 6)
            .accessibilityIdentifier("co_score_join_scoring")

            Button {
                requireLogin(.joinDisplay) { Task { await joinDisplay() } }
            } label: {
                Text(NSLocalizedString("scoring_room_join_watch", value: "只看比分", comment: ""))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(codeInput.count == 6 ? Theme.accentForeground : Theme.textTertiary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .overlay(Capsule().strokeBorder(codeInput.count == 6 ? Theme.primary : Theme.divider, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(busy || codeInput.count != 6)
            .accessibilityIdentifier("co_score_join_display")

            Button {
                codeFocused = false
                joinFormVisible = false
                codeInput = ""
                errorText = nil
            } label: {
                Text(NSLocalizedString("cancel", value: "取消", comment: ""))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("co_score_join_cancel")
        }
        .padding(Theme.spacing)
        .frame(maxWidth: .infinity)
        .background(Theme.appCardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func joinButtonLabel(_ title: String, filled: Bool) -> some View {
        Text(title)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(filled ? Theme.primaryDark : Color.white)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .contentShape(Capsule())
    }

    private func requireLogin(_ action: PendingAction, proceed: @escaping () -> Void) {
        if SessionStore.shared.isAuthenticated {
            proceed()
        } else {
            pendingAction = action
            showLoginSheet = true
        }
    }

    private func consumePendingAction() {
        guard let pendingAction, SessionStore.shared.isAuthenticated else {
            pendingAction = nil
            return
        }
        self.pendingAction = nil
        switch pendingAction {
        case .create:
            Task {
                busy = true
                _ = await session.createRoom()
                busy = false
                errorText = session.errorMessage
            }
        case .joinCoScoring:
            Task { await joinCoScoring() }
        case .joinDisplay:
            Task { await joinDisplay() }
        }
    }

    private func joinCoScoring() async {
        guard !busy else { return }
        busy = true
        errorText = nil
        let joined = await session.joinCoScoring(code: codeInput)
        busy = false
        if !joined { errorText = session.errorMessage }
    }

    private func joinDisplay() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        errorText = nil
        switch await session.joinRoomForViewing(code: codeInput) {
        case .joined:
            joinFormVisible = false
            return
        case .failed:
            errorText = session.errorMessage
            return
        case .displayOnly:
            break
        }
        let display = session.makeDisplaySession(code: codeInput)
        do {
            try await display.connect()
            displaySession = display
            showDisplay = true
        } catch {
            display.stop()
            errorText = CoScoringErrorMapper.joinMessage(error)
        }
    }
}

/// Keep the hint visible above the login sheet, including when presented from a board.
struct RoomLoginPrompt: View {
    @State private var showingHint = true

    var body: some View {
        AccountLoginSheet()
            .overlay(alignment: .top) {
                if showingHint {
                    ToastView(message: NSLocalizedString("group_need_login", comment: ""))
                        .allowsHitTesting(false)
                }
            }
            .task {
                try? await Task.sleep(for: .seconds(2))
                showingHint = false
            }
    }
}
