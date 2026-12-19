import SwiftUI
import Combine
import ScoreCore

// MARK: - 计分房间首页（创建即有码 / 六位码加入 / 仅观看）

struct CoScoringRoomHomeView: View {
    @ObservedObject private var session = CoScoringSession.shared
    @Environment(\.dismiss) private var dismiss

    @State private var codeInput = ""
    @State private var joinFormVisible = false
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
            AccountLoginSheet()
        }
        .fullScreenCover(isPresented: $showDisplay) {
            if let displaySession {
                RemoteDisplayView(session: displaySession)
                    .interactiveDismissDisabled()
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
        .padding(.top, 8)
        .padding(.bottom, 4)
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
                    createButton
                    joinToggleButton
                }

                if !joinFormVisible, let errorText {
                    Text(errorText)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.destructiveText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, Theme.pageHorizontalInset)
            .padding(.top, 8)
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
                    } else {
                        Text(String(format: "%d : %d", recovery.confirmedRed ?? 0, recovery.confirmedBlue ?? 0))
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.textPrimary)
                    }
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
        .padding(16)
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
        .padding(12)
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

// MARK: - 房间详情 / 等待房

struct CoScoringRoomScorePreview {
    struct Entry: Identifiable {
        let id: String
        let name: String
        let score: String
    }

    let entries: [Entry]
    var visible: ArraySlice<Entry> { entries.prefix(entries.count > 4 ? 3 : 4) }
    var remaining: Int { entries.count - visible.count }

    init(snapshot: CoScoreSnapshot?, matchID: String?, gameType: String?) {
        guard let snapshot, snapshot.matchId == matchID else {
            entries = []
            return
        }
        let participants = snapshot.participants ?? []
        if let raw = participants.lazy.compactMap({ $0["metadata"]?["displayState"]?.objectValue }).first,
           raw["gameType"]?.stringValue == (snapshot.gameType ?? gameType) {
            if let state = DisplayStateWireCodec.decode(raw.mapValues(\.anyValue)) {
                let orderedTeams = state.teams.sorted { $0.order < $1.order }
                let swapsTwoTeams = orderedTeams.count == 2 && state.sportString("team0ScreenSide") == "right"
                let teams = swapsTwoTeams ? Array(orderedTeams.reversed()) : orderedTeams
                entries = teams.enumerated().map { index, team in
                    let score = teams.count == 2 ? state.formattedTwoSideScore(
                        gameType: state.gameType, isLeft: index == 0, isLogicalTeam0: team.id == "team_0",
                        rawScoreText: state.sportString(index == 0 ? "leftDisplayScore" : "rightDisplayScore")
                            ?? team.score.formatted(),
                        rawScore: team.score
                    ) : team.score.formatted()
                    return Entry(id: team.id, name: team.name, score: score)
                }
            } else {
                let players = raw["players"]?.arrayValue ?? []
                entries = players.sorted { ($0["order"]?.intValue ?? 0) < ($1["order"]?.intValue ?? 0) }
                    .compactMap { player in
                        guard let id = player["id"]?.stringValue, let name = player["name"]?.stringValue else { return nil }
                        return Entry(id: id, name: name, score: player["score"]?.intValue?.formatted() ?? "–")
                    }
            }
        } else if snapshot.projectState == nil {
            entries = [
                Entry(id: "red", name: participants.first?["name"]?.stringValue
                      ?? NSLocalizedString("co_score_default_red", comment: ""), score: snapshot.red.formatted()),
                Entry(id: "blue", name: participants.dropFirst().first?["name"]?.stringValue
                      ?? NSLocalizedString("co_score_default_blue", comment: ""), score: snapshot.blue.formatted())
            ]
        } else {
            entries = []
        }
    }
}

struct CoScoringRoomContent: View {
    static func canEditRoomDeviceRole(isHost: Bool, device: CoScoreDevice, connected: Bool, ending: Bool) -> Bool {
        isHost && device.role == .guest && device.seatId?.isEmpty == false && connected && !ending
    }

    @ObservedObject private var session = CoScoringSession.shared
    let onOpenBoard: (CoScoringActiveBoard) -> Void
    let onExitRequested: () -> Void

    @State private var showProjectPicker = false
    @State private var projectPickerMatchID: String?
    @State private var projectPickedFromSheet: GameType?
    @State private var pickerProjectRevision: Int?
    @State private var setupItem: ScoreboardSetupItem?
    @State private var boardRequested = false
    @State private var roleTarget: CoScoreDevice?
    @State private var copiedToast: String?
    @State private var pendingBannerGrant: CoScoreGuestJoined?
    @State private var pendingRoleChange: PendingRoleChange?

    struct PendingRoleChange {
        let targetSeatId: String
        let targetName: String
        let writeAllowed: Bool
        let currentWriterSeatId: String?
        let currentWriterName: String?
    }

    private var room: CoScoringSession.RoomState? { session.room }
    private var isHost: Bool { room?.role == .host }
    private var waitingGuest: Bool { room?.role == .guest && room?.started != true }

    private var roomProjectTypes: [GameType] {
        GameCatalog.newGameDialogGameTypes.filter {
            CoScoringProjectSupport.collaborativeGameTypes.contains($0.canonicalScoreboardIdentifier)
        }
    }

    private var recentRoomProjects: [GameType] {
        session.recentStartedProjectGameTypes(available: roomProjectTypes)
    }

    var body: some View {
        Group {
            if waitingGuest {
                guestWaiting
            } else {
                roomScroll
            }
        }
        .sheet(isPresented: $showProjectPicker, onDismiss: openProjectPickedFromSheet) {
            NewGameDialogView(
                onSelect: { _, _, gameType in
                    projectPickedFromSheet = gameType
                    showProjectPicker = false
                },
                sourcePage: .home,
                scoreGameTypesOverride: roomProjectTypes,
                showsTimerTab: false,
                recentGameTypes: recentRoomProjects
            )
        }
        .sheet(item: $roleTarget) { device in
            deviceRoleSheet(device)
                .presentationDetents([.height(320)])
        }
        .overlay {
            CenteredSetupDialogPresenter(item: $setupItem, alignment: .center) { item, dismiss, maxDialogHeight in
                scoreboardSetupDialog(
                    for: item.gameType,
                    initialSetup: CoScoringSession.initialProjectSetup(
                        gameType: item.gameType,
                        redName: session.room?.redName ?? "",
                        blueName: session.room?.blueName ?? ""
                    ),
                    maxDialogHeight: maxDialogHeight,
                    onConfirm: { result in
                        setupItem = nil
                        Task {
                            guard projectPickerMatchID == session.room?.matchId else { return }
                            var setup = result
                            let vip = SessionStore.shared.isVIP
                            var confirmedTitle: String? = nil
                            if item.gameType == .snooker,
                               let title = ScoreboardMatchTitlePolicy.sanitize(setup.matchTitle) {
                                if !vip && MatchTitleAccess.remaining() <= 0 {
                                    // 对齐鸿蒙 ScoringRoomPage：限免用尽时本场只计分并提示。
                                    setup.matchTitle = nil
                                    session.showToast(NSLocalizedString(
                                        "match_title_trial_plain",
                                        value: "比赛抬头不可用，本场只计分",
                                        comment: ""
                                    ))
                                } else {
                                    confirmedTitle = title
                                }
                            }
                            if await session.startProject(gameType: item.gameType, setup: setup,
                                                          previousProjectRevision: pickerProjectRevision) {
                                if let confirmedTitle, let room = session.room {
                                    _ = MatchTitleAccess.confirmRoomTitle(
                                        matchId: room.matchId,
                                        revision: session.snapshot?.projectStartRevision ?? 0,
                                        title: confirmedTitle,
                                        existing: false,
                                        isVip: vip
                                    )
                                }
                                openBoard()
                            }
                        }
                    },
                    onCancel: { dismiss() }
                )
            }
        }

        // 等待后开始、开始后才加入、started 先到而检查点后到，三种时序都要自动进板。
        .alert(
            NSLocalizedString("scoring_room_replace_title", value: "切换协作设备？", comment: ""),
            isPresented: Binding(
                get: { pendingRoleChange != nil || pendingBannerGrant != nil },
                set: { if !$0 { pendingRoleChange = nil; pendingBannerGrant = nil } }
            )
        ) {
            Button(NSLocalizedString("cancel", value: "取消", comment: ""), role: .cancel) {
                pendingRoleChange = nil
                pendingBannerGrant = nil
            }
            Button(NSLocalizedString("scoring_room_replace_confirm", value: "切换设备", comment: "")) {
                if let change = pendingRoleChange {
                    pendingRoleChange = nil
                    applyPermission(
                        targetSeatId: change.targetSeatId,
                        writeAllowed: change.writeAllowed,
                        currentWriterSeatId: change.currentWriterSeatId
                    )
                } else if let notice = pendingBannerGrant {
                    pendingBannerGrant = nil
                    grantFromNotice(notice, confirmed: true)
                }
            }
        } message: {
            if let change = pendingRoleChange {
                Text(String.localizedStringWithFormat(
                    NSLocalizedString(
                        "scoring_room_replace_message",
                        value: "同一时间只有一台设备能一起计分。%@ 正在计分；切换到 %@ 后，原设备会保留在房间内只看比分。",
                        comment: ""
                    ),
                    change.currentWriterName ?? "",
                    change.targetName
                ))
            } else if let notice = pendingBannerGrant {
                let current = session.devices.first { $0.isGuest && $0.writeAllowed && $0.seatId != notice.seatId }
                Text(String.localizedStringWithFormat(
                    NSLocalizedString(
                        "scoring_room_replace_message",
                        value: "同一时间只有一台设备能一起计分。%@ 正在计分；切换到 %@ 后，原设备会保留在房间内只看比分。",
                        comment: ""
                    ),
                    current?.displayName ?? "",
                    notice.name
                ))
            }
        }
        .onAppear { scheduleGuestBoardOpen() }
        .onChange(of: room?.started) { _, started in
            if started == true { scheduleGuestBoardOpen() }
        }
        .onChange(of: session.snapshot?.revision) { _, _ in
            scheduleGuestBoardOpen()
        }
    }

    private var roomScroll: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 12) {
                codeCard
                devicesSection
                actions
                if let toast = copiedToast {
                    Text(toast)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.accentForeground)
                        .frame(maxWidth: .infinity)
                }
                if let error = session.errorMessage {
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.destructiveText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, Theme.pageHorizontalInset)
            .padding(.top, 8)
            .padding(.bottom, 40)
            .frame(maxWidth: Theme.secondaryPageContentMaxWidth)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: 房间码（Android RoomCodeCard）

    private var codeCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            if room?.started == true {
                matchOverview
                Divider().foregroundStyle(Theme.divider).padding(.vertical, 6)
            }
            Text(NSLocalizedString("scoring_room_code_label", value: "房间码", comment: ""))
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
            HStack(spacing: 0) {
                Text(CoScoreRoomCode.sixDigits(room?.shortCode))
                    .font(.system(size: 30, weight: .bold))
                    .kerning(2)
                    .foregroundStyle(Theme.accentForeground)
                    .lineLimit(1)
                    .accessibilityIdentifier("co_score_room_code")
                if isHost {
                    Button {
                        Task {
                            guard let code = await session.hostInviteCode() else { return }
                            let digits = CoScoreRoomCode.sixDigits(code)
                            guard digits.count == 6 else { return }
                            UIPasteboard.general.string = digits
                            session.rememberInviteCode(digits)
                            showCopiedToast(NSLocalizedString("scoring_room_copied", value: "已复制房间码", comment: ""))
                        }
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Theme.accentForeground)
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(NSLocalizedString("scoring_room_copy", value: "复制房间码", comment: ""))
                }
                Spacer(minLength: 0)
                if isHost {
                    Button {
                        shareCode()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up")
                            Text(NSLocalizedString("scoring_room_share", value: "分享", comment: ""))
                        }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.textOnPrimary)
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background(Theme.primary, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("co_score_share")
                } else {
                    Text(NSLocalizedString("scoring_room_role_display", value: "只看比分", comment: ""))
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.accentForeground)
                }
            }
            Text(copiedToast ?? NSLocalizedString("scoring_room_help", value: "输入房间码看实时比分。", comment: ""))
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tintedFill(Theme.primary, lightAlpha: 0.10, darkAlpha: 0.18), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var matchOverview: some View {
        let preview = CoScoringRoomScorePreview(
            snapshot: session.snapshot, matchID: room?.matchId, gameType: room?.gameType
        )
        let wireGameType = session.snapshot?.gameType ?? room?.gameType
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                if let gameType = CoScoreS1AppGameTypeBridge.appGameType(forWire: wireGameType) {
                    AppCatalogIcon(gameType: gameType, size: 24)
                }
                Text(CoScoringProjectSupport.displayName(wireGameType))
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(roomConnectionText)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            if preview.entries.count > 2 {
                Text(String.localizedStringWithFormat(
                    NSLocalizedString("players_count_format", comment: ""), preview.entries.count
                ))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            }
            if preview.entries.count == 2 {
                HStack(spacing: 12) {
                    ForEach(preview.visible) { entry in
                        VStack(spacing: 3) {
                            Text(entry.score).font(.title2.bold()).monospacedDigit()
                            Text(entry.name).font(.caption).foregroundStyle(Theme.textSecondary)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                    }
                }
            } else {
                ForEach(preview.visible) { entry in
                    HStack {
                        Text(entry.name).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(entry.score).font(.body.bold()).monospacedDigit()
                    }
                }
                if preview.remaining > 0 {
                    Text("+\(preview.remaining.formatted())")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityLabel(String.localizedStringWithFormat(
                            NSLocalizedString("players_count_format", comment: ""), preview.remaining
                        ))
                }
            }
        }
        .foregroundStyle(Theme.textPrimary)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("co_score_room_match_overview")
    }

    private var roomConnectionText: String {
        switch session.connectionState {
        case .connected: NSLocalizedString("scoring_room_connected", comment: "")
        case .connecting: NSLocalizedString("sync_connecting", comment: "")
        case .reconnecting: NSLocalizedString("sync_reconnecting", comment: "")
        case .disconnected: NSLocalizedString("scoring_room_offline", comment: "")
        }
    }

    // MARK: 设备列表（Android RoomDetail + RoomDeviceRow）

    private var devicesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(NSLocalizedString("scoring_room_devices", value: "房间设备", comment: ""))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .padding(.top, 4)

            VStack(spacing: 0) {
                let rows = deviceRows
                ForEach(Array(rows.enumerated()), id: \.offset) { index, device in
                    deviceRow(device)
                    if index != rows.count - 1 {
                        Divider().foregroundStyle(Theme.divider)
                    }
                }
            }
            .padding(.horizontal, 14)
            .background(Theme.appCardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var deviceRows: [CoScoreDevice] {
        if !session.devices.isEmpty { return session.devices }
        return [CoScoreDevice(
            role: .host,
            name: NSLocalizedString("scoring_room_role_host", value: "房主", comment: ""),
            connected: true,
            writeAllowed: true,
            seatId: nil
        )]
    }

    private func deviceRow(_ device: CoScoreDevice) -> some View {
        let isLocal = device.role == room?.role
        let canEdit = Self.canEditRoomDeviceRole(isHost: isHost, device: device,
            connected: session.connectionState == .connected && session.joined, ending: session.isEnding)
        return HStack(spacing: 9) {
            Image(systemName: device.role == .display ? "rectangle.on.rectangle" : "person.crop.circle")
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.displayName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Circle()
                        .fill(device.connected ? Theme.primary : Theme.textTertiary)
                        .frame(width: 6, height: 6)
                    Text(isLocal
                        ? NSLocalizedString("scoring_room_local_device", value: "本机", comment: "")
                        : (device.connected
                            ? NSLocalizedString("scoring_room_connected", value: "已连接", comment: "")
                            : NSLocalizedString("scoring_room_offline", value: "离线", comment: "")))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer(minLength: 0)
            if canEdit {
                Button {
                    roleTarget = device
                } label: {
                    HStack(spacing: 3) {
                        Text(roleLabel(device))
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textPrimary)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Theme.controlBackground, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("co_score_toggle_write")
            } else {
                Text(roleLabel(device))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.vertical, 10)
        .accessibilityIdentifier("co_score_device_" + device.role.rawValue)
    }

    private func roleLabel(_ device: CoScoreDevice) -> String {
        switch device.role {
        case .host:
            return NSLocalizedString("scoring_room_role_host", value: "房主", comment: "")
        case .guest:
            return device.writeAllowed
                ? NSLocalizedString("scoring_room_role_guest", value: "一起计分", comment: "")
                : NSLocalizedString("scoring_room_role_display", value: "只看比分", comment: "")
        case .display:
            return NSLocalizedString("scoring_room_role_display", value: "只看比分", comment: "")
        }
    }

    // MARK: 修改设备身份（Android DeviceRoleDialog）

    private func deviceRoleSheet(_ device: CoScoreDevice) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(NSLocalizedString("scoring_room_device_role_sheet_title", value: "修改设备身份", comment: ""))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button { roleTarget = nil } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
            }
            Text(device.displayName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)

            roleAction(
                label: NSLocalizedString("scoring_room_role_display", value: "只看比分", comment: ""),
                description: NSLocalizedString("scoring_room_readonly_hint", value: "可以实时看比分", comment: ""),
                identifier: "co_score_role_display",
                enabled: device.writeAllowed && session.connectionState == .connected && !session.isEnding
            ) {
                roleTarget = nil
                requestPermission(device, writeAllowed: false)
            }

            roleAction(
                label: NSLocalizedString("scoring_room_role_guest", value: "一起计分", comment: ""),
                description: device.writeAllowed
                    ? NSLocalizedString("scoring_room_slot_busy", value: "已有一台协同计分设备", comment: "")
                    : NSLocalizedString("scoring_room_scoring_hint", value: "在支持协同的项目中可以改分", comment: ""),
                identifier: "co_score_role_guest",
                enabled: !device.writeAllowed && session.connectionState == .connected && !session.isEnding
            ) {
                roleTarget = nil
                requestPermission(device, writeAllowed: true)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.scoreboardDialogSurface.ignoresSafeArea())
        .presentationBackground(Theme.scoreboardDialogSurface)
    }

    private func roleAction(
        label: String,
        description: String,
        identifier: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(enabled ? Color.white : Theme.syncDialogStatusSecondary)
                Text(description)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.syncDialogStatusSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityIdentifier(identifier)
    }

    // MARK: 操作

    private var actions: some View {
        VStack(spacing: 10) {
            if isHost {
                if room?.started == true {
                    primaryAction(
                        NSLocalizedString("scoring_room_continue_scoring", value: "继续计分", comment: ""),
                        identifier: "co_score_open_board"
                    ) {
                        openBoard()
                    }
                    .disabled(session.snapshot?.projectState == nil || session.isBusy)
                }
                if room?.started != true || session.canRestartProject {
                    startProjectAction(restarting: room?.started == true)
                }

                Button(action: onExitRequested) {
                    Text(NSLocalizedString("scoring_room_end", value: "结束房间", comment: ""))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.destructiveText)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .overlay(Capsule().strokeBorder(Theme.destructiveText.opacity(0.65), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("co_score_room_exit")
            } else {
                if room?.started == true {
                    primaryAction(
                        NSLocalizedString("scoring_room_continue_scoring", value: "继续计分", comment: ""),
                        identifier: "co_score_open_board"
                    ) {
                        openBoard()
                    }
                }
                Button(action: onExitRequested) {
                    Text(NSLocalizedString("scoring_room_leave", value: "退出房间", comment: ""))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.destructiveText)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("co_score_room_exit")
            }
        }
        .padding(.top, 4)
    }

    private func primaryAction(
        _ title: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textOnPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .background(Theme.primary, in: Capsule())
        .accessibilityIdentifier(identifier)
    }

    // MARK: 协作端等待（Android GuestWaitingScreen）

    private var guestWaiting: some View {
        GeometryReader { geometry in
            let ratio = FlipClockLayoutMetrics.mechanicalGapRatio
            let groupGap: CGFloat = 8
            let sidePadding = Theme.pageHorizontalInset * 2
            let digitWidth = min(54, max(18, (geometry.size.width - sidePadding - groupGap * 2) / (6 + 3 * ratio)))
            let digitGap = digitWidth * ratio
            VStack(spacing: 16) {
                Spacer()
                Image("AppLogo")
                    .resizable()
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    FlipClockFace(
                        date: context.date,
                        cardWidth: digitWidth,
                        cardHeight: digitWidth * 1.5,
                        digitGap: digitGap,
                        groupGap: groupGap,
                        showShadow: false,
                        mechanical: true
                    )
                }
                .accessibilityHidden(true)
                VStack(spacing: 5) {
                    Text(NSLocalizedString("scoring_room_waiting_title", value: "等待房主开始计分", comment: ""))
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(NSLocalizedString("scoring_room_waiting_hint", value: "开始后会自动显示比分", comment: ""))
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                }
                .multilineTextAlignment(.center)
                Spacer()
                Button(action: onExitRequested) {
                    Text(NSLocalizedString("scoring_room_leave", value: "退出房间", comment: ""))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.destructiveText)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("co_score_room_exit")
            }
            .padding(.horizontal, Theme.pageHorizontalInset)
            .padding(.bottom, 20)
        }
        .background(Theme.backgroundColor)
        .accessibilityIdentifier("co_score_guest_waiting")
    }

    private func scheduleGuestBoardOpen() {
        guard room?.role == .guest, room?.started == true, !boardRequested else { return }
        Task { @MainActor in
            for _ in 0..<10 {
                if openBoard() { return }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
    }

    @ViewBuilder
    private func startProjectAction(restarting: Bool) -> some View {
        let title = restarting ? NSLocalizedString("scoring_room_start_new_scoring", comment: "")
            : NSLocalizedString("scoring_room_start_scoring", comment: "")
        let identifier = restarting ? "co_score_restart_project" : "co_score_start_project"
        if let last = recentRoomProjects.first {
            let foreground = restarting ? Theme.accentForeground : Color.white
            let pickerWidth: CGFloat = 52
            let separatorWidth: CGFloat = 1
            HStack(spacing: 0) {
                Button {
                    openStartProject(last)
                } label: {
                    VStack(spacing: 2) {
                        Text(title).font(.footnote)
                        Text(getGameName(type: last)).font(.subheadline.weight(.semibold))
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 10)
                    .padding(.leading, pickerWidth + separatorWidth)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier(identifier)
                Rectangle()
                    .fill(foreground.opacity(0.4))
                    .frame(width: separatorWidth, height: 24)
                    .accessibilityHidden(true)
                Button {
                    openStartProject()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: pickerWidth, height: 52)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text("dialog_new_game_title"))
                .accessibilityIdentifier("co_score_choose_project")
            }
            .buttonStyle(.plain)
            .foregroundStyle(foreground)
            .background(restarting ? Color.clear : Theme.primary, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.primary.opacity(0.65), lineWidth: restarting ? 1 : 0))
            .clipShape(Capsule())
            .disabled(session.isBusy)
        } else if restarting {
            Button { openStartProject() } label: {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accentForeground)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Capsule())
                    .overlay(Capsule().strokeBorder(Theme.primary.opacity(0.65), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(session.isBusy)
            .accessibilityIdentifier(identifier)
        } else {
            primaryAction(title, identifier: identifier) { openStartProject() }
                .disabled(session.isBusy)
        }
    }

    private func openStartProject(_ gameType: GameType? = nil) {
        guard let room, isHost, !session.isBusy, !room.started || session.canRestartProject else { return }
        projectPickerMatchID = room.matchId
        pickerProjectRevision = room.started ? session.snapshot?.projectStartRevision : nil
        if let gameType {
            setupItem = ScoreboardSetupItem(gameType: gameType)
        } else {
            projectPickedFromSheet = nil
            showProjectPicker = true
        }
    }

    private func openProjectPickedFromSheet() {
        defer { projectPickedFromSheet = nil }
        guard let gameType = projectPickedFromSheet, let room, projectPickerMatchID == room.matchId,
              !session.isBusy, room.role == .host else { return }
        setupItem = ScoreboardSetupItem(gameType: gameType)
    }

    @discardableResult
    private func openBoard() -> Bool {
        guard let snapshot = session.snapshot,
              let gameType = snapshot.gameType ?? room?.gameType,
              let board = CoScoringActiveBoard.make(snapshot: snapshot, gameType: gameType) else { return false }
        boardRequested = true
        onOpenBoard(board)
        return true
    }

    // MARK: 加入通知横幅

    @ViewBuilder
    private var joinBanner: some View {
        if let notice = session.joinBanner {
            CoScoringJoinNoticeCard(
                notice: notice,
                landscape: false,
                onDismiss: { session.dismissJoinBanner() },
                onGrant: {
                    session.dismissJoinBanner()
                    grantFromNotice(notice, confirmed: false)
                }
            )
            .frame(maxWidth: 368)
            .padding(.horizontal, Theme.pageHorizontalInset)
            .padding(.top, 8)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func grantFromNotice(_ notice: CoScoreGuestJoined, confirmed: Bool) {
        guard let seat = notice.seatId, !seat.isEmpty else { return }
        let device = session.devices.first { $0.role == .guest && $0.seatId == seat }
            ?? CoScoreDevice(
                role: .guest,
                name: notice.name,
                connected: true,
                writeAllowed: notice.writeAllowed,
                seatId: seat,
                deviceType: notice.deviceType
            )
        let decision = CoScorePermissionDecision.decide(
            devices: session.devices.isEmpty ? [device] : session.devices,
            targetSeatId: seat,
            writeAllowed: true
        )
        switch decision {
        case .noRequest:
            if confirmed { applyPermission(targetSeatId: seat, writeAllowed: true, currentWriterSeatId: nil) }
        case .apply(let target, let writer):
            applyPermission(targetSeatId: target, writeAllowed: true, currentWriterSeatId: writer)
        case .confirm(_, _, _, _):
            if confirmed {
                let current = session.devices.first { $0.isGuest && $0.writeAllowed && $0.seatId != seat }
                applyPermission(targetSeatId: seat, writeAllowed: true, currentWriterSeatId: current?.seatId)
            } else {
                pendingBannerGrant = notice
            }
        }
    }

    private func requestPermission(_ device: CoScoreDevice, writeAllowed: Bool) {
        guard Self.canEditRoomDeviceRole(isHost: isHost, device: device,
            connected: session.connectionState == .connected && session.joined, ending: session.isEnding) else { return }
        let decision = CoScorePermissionDecision.decide(
            devices: session.devices,
            targetSeatId: device.seatId,
            writeAllowed: writeAllowed
        )
        switch decision {
        case .noRequest:
            return
        case .apply(let target, let writer):
            applyPermission(targetSeatId: target, writeAllowed: writeAllowed, currentWriterSeatId: writer)
        case .confirm(let target, let writer, let targetName, let currentName):
            pendingRoleChange = PendingRoleChange(
                targetSeatId: target,
                targetName: targetName,
                writeAllowed: writeAllowed,
                currentWriterSeatId: writer,
                currentWriterName: currentName
            )
        }
    }

    private func applyPermission(
        targetSeatId: String,
        writeAllowed: Bool,
        currentWriterSeatId: String?
    ) {
        guard isHost, session.connectionState == .connected, !session.isEnding else { return }
        session.setDeviceWriteAllowed(
            targetSeatId: targetSeatId,
            writeAllowed: writeAllowed,
            currentWriterSeatId: currentWriterSeatId
        ) { _ in }
    }

    // MARK: 分享 / Toast

    private func shareCode() {
        Task {
            guard let code = await session.hostInviteCode() else { return }
            let digits = CoScoreRoomCode.sixDigits(code)
            guard digits.count == 6 else { return }
            session.rememberInviteCode(digits)
            let presented = CoScoringShareSupport.present(text: String.localizedStringWithFormat(
                NSLocalizedString(
                    "scoring_room_share_text",
                    value: "邀请你查看实时比分\n\n房间码：%@\n在「全能计分器」App 或网页输入房间码即可查看。\n\n下载「全能计分器」\nhttps://jifenqi.com/download",
                    comment: ""
                ),
                digits
            ))
            if !presented {
                showCopiedToast(NSLocalizedString(
                    "scoring_room_share_unavailable",
                    value: "系统分享不可用，请改为复制房间码",
                    comment: ""
                ))
            }
        }
    }

    private func showCopiedToast(_ message: String) {
        copiedToast = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if copiedToast == message { copiedToast = nil }
        }
    }
}

// MARK: - 协作计分板（复用原生篮球 / 简单计分板）

@MainActor
final class CoScoringActiveBoard: ObservableObject {
    enum Content {
        case basketball(CoScoringBasketballBridge)
        case s1(CoScoringS1Bridge)
        case native(NativeRoomProjectBridge)
    }

    let content: Content
    let projectStartRevision: Int
    private var cancellable: AnyCancellable?

    init(_ content: Content) {
        self.content = content
        projectStartRevision = CoScoringSession.shared.snapshot?.projectStartRevision ?? 0
        let publisher: ObservableObjectPublisher
        switch content {
        case .basketball(let bridge): publisher = bridge.objectWillChange
        case .s1(let bridge): publisher = bridge.objectWillChange
        case .native(let bridge): publisher = bridge.objectWillChange
        }
        cancellable = publisher.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    var pendingCount: Int {
        switch content {
        case .basketball(let bridge): return bridge.pendingCount
        case .s1(let bridge): return bridge.pendingCount
        case .native(let bridge): return bridge.pendingCount
        }
    }

    var statusText: String {
        switch content {
        case .basketball(let bridge): return bridge.statusText
        case .s1(let bridge): return bridge.statusText
        case .native(let bridge): return bridge.statusText
        }
    }

    /// 待确认的本地计分预览（权限/项目变化后保留，等用户核对）。
    var pendingReview: String? {
        switch content {
        case .basketball(let bridge): return bridge.pendingReview
        case .s1(let bridge): return bridge.pendingReview
        case .native(let bridge): return bridge.pendingReview
        }
    }

    /// 恢复的待确认提交遇到他人改动：无法判断是否已生效，必须先核对。
    var recoveryConflict: Bool {
        switch content {
        case .basketball(let bridge): return bridge.recoveryConflict
        case .s1(let bridge): return bridge.recoveryConflict
        case .native(let bridge): return bridge.recoveryConflict
        }
    }

    var hasPendingReview: Bool { recoveryConflict || pendingReview != nil }

    func resolvePending(discard: Bool) {
        switch content {
        case .basketball(let bridge): bridge.resolvePending(discard: discard)
        case .s1(let bridge): bridge.resolvePending(discard: discard)
        case .native(let bridge): bridge.resolvePending(discard: discard)
        }
    }

    func acknowledgeReview() {
        switch content {
        case .basketball(let bridge): bridge.acknowledgeReview()
        case .s1(let bridge): bridge.acknowledgeReview()
        case .native(let bridge): bridge.acknowledgeReview()
        }
    }

    var readOnlyDisplayState: ScoreboardDisplayState? {
        switch content {
        case .basketball(let bridge): return bridge.readOnlyDisplayState
        case .s1(let bridge): return bridge.projectedDisplayState
        case .native(let bridge): return bridge.adapter.display(bridge.projected)
        }
    }

    var isWritable: Bool {
        switch content {
        case .basketball(let bridge): return !bridge.readOnly
        case .s1(let bridge): return !bridge.readOnly
        case .native(let bridge): return !bridge.readOnly
        }
    }

    var isOfflineScoring: Bool {
        switch content {
        case .basketball(let bridge): return bridge.isOfflineScoring
        case .s1, .native: return false
        }
    }

    func startClock() {
        if case .basketball(let bridge) = content { bridge.store.startClock() }
    }

    func stopClock() {
        if case .basketball(let bridge) = content { bridge.store.stopClock() }
    }

    func detach() {
        switch content {
        case .basketball(let bridge): bridge.detach()
        case .s1(let bridge): bridge.detach()
        case .native(let bridge): bridge.detach()
        }
    }
}

struct CoScoringBoardView: View {
    @ObservedObject var board: CoScoringActiveBoard
    let onExit: () -> Void

    @ObservedObject private var session = CoScoringSession.shared
    @State private var showPanel = false
    private var canShowEntryHint: Bool { session.joinBanner == nil && !showPanel && roomGuide == nil && !board.isOfflineScoring }
    @State private var roomGuide: ScoreboardUsageHintDescriptor?
    @State private var showEntryHint = false
    @State private var showPendingReview = false
    @AppStorage("scoring_room_entry_hint_shown") private var didShowEntryHint = false
    /// 只读协作板返回键沿用首次出现时读取的安全区。
    @State private var stableInsets: UIEdgeInsets = .zero

    var body: some View {
        ZStack(alignment: .topLeading) {
            Group {
                if board.isWritable {
                    writableBoard
                } else {
                    readOnlyBoard
                }
            }
            .zIndex(0)

            // Keep the room controls in their own layer, outside the native
            // writable board's tap and long-press gesture hierarchy.
            GeometryReader { proxy in
                VStack(alignment: .leading, spacing: 4) {
                    if session.isActive {
                        VStack(alignment: .leading, spacing: 6) {
                            syncEntry
                            if board.hasPendingReview {
                                Button { showPendingReview = true } label: {
                                    Label(NSLocalizedString("co_score_pending_review_title",
                                                             value: "待确认的计分", comment: ""),
                                          systemImage: "exclamationmark.triangle.fill")
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1).minimumScaleFactor(0.7)
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 15).frame(height: 36)
                                        .background(Color(hex: "B45309"), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("co_score_pending_review_entry")
                            }
                            if showEntryHint && canShowEntryHint {
                                Button { showEntryHint = false } label: {
                                    Label(NSLocalizedString("scoring_room_entry_hint", comment: ""), systemImage: "arrow.up")
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1).minimumScaleFactor(0.7)
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 15).frame(height: 36)
                                        .background(Color.black.opacity(0.84), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("scoring_room_entry_hint")
                            }
                        }
                        .padding(.trailing, 12)
                        .task(id: canShowEntryHint) {
                            showEntryHint = false
                            guard !didShowEntryHint, canShowEntryHint else { return }
                            do {
                                try await Task.sleep(for: .milliseconds(500))
                                guard !Task.isCancelled, !didShowEntryHint else { return }
                                didShowEntryHint = true
                                showEntryHint = true
                                try await Task.sleep(for: .seconds(7))
                                showEntryHint = false
                            } catch { return }
                        }
                    } else {
                        Button(action: onExit) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(.black.opacity(0.55), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("co_score_board_back")
                    }
                    if board.isOfflineScoring {
                        Text(NSLocalizedString(
                            "co_score_offline_local",
                            value: "已断线 · 本机继续计分",
                            comment: ""
                        ))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.75), in: Capsule())
                        .accessibilityIdentifier("co_score_offline_local")
                    }
                }
                .padding(.leading, 20 + proxy.safeAreaInsets.leading)
                .padding(.top, 20 + proxy.safeAreaInsets.top)
            }
            .zIndex(1)
        }
        .environment(\.isCoScoringBoard, true)
        .environment(\.scoreboardUsageHintPresenter, {
            guard let wire = session.snapshot?.gameType ?? session.room?.gameType,
                  let game = ScoreCore.GameType(rawValue: wire) else { return }
            roomGuide = ScoreboardUsageHintDescriptor(gameType: game)
        })
        .overlay {
            if let roomGuide, session.isActive {
                ScoreboardUsageHintDialog(descriptor: roomGuide, alreadyShown: true) { self.roomGuide = nil }
            } else if showPanel, session.isActive {
                CoScoringBoardPanel(
                    board: board,
                    onClose: { showPanel = false },
                    onEnded: { showPanel = false }
                )
                .transition(.opacity)
                .zIndex(20)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = session.toast {
                ToastView(message: toast)
                    .allowsHitTesting(false)
                    .zIndex(30)
            }
        }
        .onAppear {
            if stableInsets == .zero { stableInsets = readSafeInsets() }
            // 只读协作板也要保留篮球比赛时钟运行（与完整板共用同一 store）。
            board.startClock()
        }
        .onDisappear { board.stopClock() }
        .onChange(of: session.isActive) { _, active in
            if !active { showPanel = false }
        }
        .alert(NSLocalizedString("co_score_pending_review_title", value: "待确认的计分", comment: ""),
               isPresented: $showPendingReview) {
            if board.recoveryConflict {
                Button(NSLocalizedString("co_score_pending_review_discard",
                                          value: "放弃本地待确认", comment: ""), role: .destructive) {
                    board.resolvePending(discard: true)
                }
                Button(NSLocalizedString("cancel", value: "取消", comment: ""), role: .cancel) {}
            } else {
                Button(NSLocalizedString("co_score_pending_review_done",
                                          value: "已核对", comment: "")) {
                    board.acknowledgeReview()
                }
            }
        } message: {
            Text([NSLocalizedString("co_score_pending_review_message",
                                      value: "本机有未确认的计分。请先核对当前比分，再选择是否放弃本地待确认。",
                                      comment: ""),
                       board.pendingReview].compactMap { $0 }.joined(separator: "\n"))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("co_score_board_surface")
    }

    @ViewBuilder
    private var writableBoard: some View {
        switch board.content {
        case .basketball(let bridge):
            BasketballScoreboardView(
                onNavigationBack: onExit,
                collaborative: bridge
            )
        case .native(let bridge):
            if let adapter = bridge.adapter as? TennisRoomProject {
                TennisRoomBoard(bridge: bridge, adapter: adapter, onExit: onExit)
            } else if let adapter = bridge.adapter as? NativeSpecialtyAdapter,
                      let rules = adapter.rules as? NativeRoomCourtRules, !rules.archery {
                NativeRoomRallyBoard(bridge: bridge, adapter: adapter, rules: rules, onExit: onExit)
            } else {
                switch bridge.adapter.gameType {
                case "archery_dual": ArcheryScoreboardView(onNavigationBack: onExit, room: bridge)
                case "boxing": BoxingScoreboardView(onNavigationBack: onExit, room: bridge)
                case "basketball_training": ShotTrainingScoreboardView(onNavigationBack: onExit, room: bridge)
                case "eight_ball": EightBallScoreboardView(onNavigationBack: onExit, room: bridge)
                case "snooker": SnookerScoreboardView(onNavigationBack: onExit, room: bridge)
                case "nine_ball": NineBallChaseScoreboardView(onNavigationBack: onExit, room: bridge)
                case "doudizhu": DoudizhuScoreboardView(onNavigationBack: onExit, room: bridge)
                case "guandan": GuandanScoreboardView(onNavigationBack: onExit, room: bridge)
                case "shengji": ShengjiScoreboardView(onNavigationBack: onExit, room: bridge)
                case "multi_scoreboard", "uno":
                    MultiScoreboardView(gameType: bridge.adapter.gameType == "uno" ? .uno : .multiScoreboard,
                                        onNavigationBack: onExit, room: bridge)
                default: NativeSpecialtyRoomBoard(bridge: bridge, onExit: onExit)
                }
            }
        case .s1(let bridge) where bridge.gameType == .football || bridge.gameType == .football5v5:
            FootballScoreboardView(onNavigationBack: onExit, isFiveAside: bridge.gameType == .football5v5, collaborative: bridge)
        case .s1(let bridge) where bridge.gameType == .simpleScore:
            SimpleScoreboardView(
                onNavigationBack: onExit,
                collaborative: bridge
            )
        case .s1(let bridge) where bridge.gameType == .billiards:
            BilliardsScoreboardView(
                onNavigationBack: onExit,
                collaborative: bridge
            )
        case .s1(let bridge):
            if let store = bridge.rallyStore {
                RallyScoreboardView(leftName: store.state.leftName, rightName: store.state.rightName,
                    gameType: store.gameType, rules: store.state.rules, collaborativeStore: store,
                    onNavigationBack: onExit)
            } else {
                readOnlyBoard
            }
        }
    }

    /// 未授权的协作端：呈现 Android 同款只读比分板，无加分/犯规/计时控件。
    private var readOnlyBoard: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            ZStack {
                Color(hex: "071017").ignoresSafeArea()
                if let state = board.readOnlyDisplayState {
                    ScoreboardExternalLiveView(state: state, projection: .synchronizedDisplay)
                }
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .lockOrientation(.landscape)
        .overlay(alignment: .bottomLeading) {
            if session.isActive {
                Button(action: onExit) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(.black.opacity(0.55), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(ScoreboardConstants.backButtonAccessibilityID)
                .modifier(ScoreboardBackButtonAccessibility(isBack: true))
                .padding(.leading, max(16, stableInsets.left))
                .padding(.bottom, max(16, stableInsets.bottom))
            }
        }
        .accessibilityIdentifier("co_score_board_read_only")
    }

    private var syncEntry: some View {
        Button {
            showPanel = true
        } label: {
            RoomSyncRadioIcon()
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .frame(width: 48, height: 48)
                .background(Color(hex: "22C55E"), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("co_score_board_sync_entry")
        .accessibilityLabel(NSLocalizedString("co_score_board_status", value: "房间状态", comment: ""))
        .accessibilityValue(board.statusText)
    }

    private func readSafeInsets() -> UIEdgeInsets {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        return scene?.windows.first(where: { $0.isKeyWindow })?.safeAreaInsets ?? .zero
    }
}

/// 板内居中房间面板：根页、设备列表、设备身份三个页面共用同一个面板与右上关闭。
private struct CoScoringBoardPanel: View {
    enum Page {
        case root
        case devices
        case role(CoScoreDevice)
    }

    struct PendingRole {
        let targetSeatId: String
        let targetName: String
        let writeAllowed: Bool
        let currentWriterSeatId: String?
        let currentWriterName: String?
    }

    @ObservedObject var board: CoScoringActiveBoard
    let onClose: () -> Void
    let onEnded: () -> Void

    @ObservedObject private var session = CoScoringSession.shared
    @State private var page: Page = .root
    @State private var showEndConfirmation = false
    @State private var showLeaveConfirmation = false
    @State private var ending = false
    @State private var leaving = false
    @State private var endFailed = false
    @State private var pendingRole: PendingRole?
    @State private var permissionBusy = false
    @State private var toast: String?

    private var isHost: Bool { session.room?.role == .host }
    private var ended: Bool { !session.isActive || session.room == nil }
    private var devices: [CoScoreDevice] { session.devices }

    private var summaryDevices: [CoScoreDevice] {
        var list = Array(devices.prefix(3))
        if let writer = devices.first(where: { $0.isGuest && $0.writeAllowed }), !list.contains(writer) {
            if !list.isEmpty { list[list.count - 1] = writer } else { list = [writer] }
        }
        return list
    }

    var body: some View {
        GeometryReader { proxy in
            let insets = safeInsets
            let compact = proxy.size.height > proxy.size.width && proxy.size.height < 430
                || proxy.size.width > proxy.size.height && proxy.size.height < 430
            ZStack {
                Color.black.opacity(0.48)
                    .ignoresSafeArea()
                    .onTapGesture { if !ending { onClose() } }

                VStack(spacing: 0) {
                    titleBar(compact: compact)
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 10) {
                            content
                            if let toast {
                                Text(toast)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.syncDialogStatusSecondary)
                                    .frame(maxWidth: .infinity, alignment: .center)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 10)
                    }
                    .frame(maxHeight: compact ? proxy.size.height - insets.top - insets.bottom - 96 : nil)
                    if !compact, isRootPage, isHost, !ended {
                        Divider().overlay(Color.white.opacity(0.12))
                        endAction
                            .padding(.bottom, 6)
                    }
                }
                .frame(maxWidth: 400)
                .frame(maxHeight: compact ? proxy.size.height - insets.top - insets.bottom - 16 : nil)
                .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 20)
                .padding(.top, max(12, insets.top + 8))
                .padding(.bottom, max(12, insets.bottom + 8))
            }
            .ignoresSafeArea()
        }
        .allowsHitTesting(!showLeaveConfirmation)
        .accessibilityHidden(showLeaveConfirmation)
        .overlay {
            if showLeaveConfirmation {
                leaveConfirmationDialog
                    .transition(.opacity)
            }
        }
        .alert(
            NSLocalizedString("scoring_room_replace_title", value: "切换协作设备？", comment: ""),
            isPresented: Binding(
                get: { pendingRole != nil },
                set: { if !$0 { pendingRole = nil } }
            )
        ) {
            Button(NSLocalizedString("cancel", value: "取消", comment: ""), role: .cancel) {
                pendingRole = nil
            }
            Button(NSLocalizedString("scoring_room_replace_confirm", value: "切换设备", comment: "")) {
                if let pending = pendingRole {
                    pendingRole = nil
                    applyPermission(
                        targetSeatId: pending.targetSeatId,
                        writeAllowed: pending.writeAllowed,
                        currentWriterSeatId: pending.currentWriterSeatId
                    )
                }
            }
        } message: {
            if let pending = pendingRole {
                Text(String.localizedStringWithFormat(
                    NSLocalizedString(
                        "scoring_room_replace_message",
                        value: "同一时间只有一台设备能一起计分。%@ 正在计分；切换到 %@ 后，原设备会保留在房间内只看比分。",
                        comment: ""
                    ),
                    pending.currentWriterName ?? "",
                    pending.targetName
                ))
            }
        }
        .alert(
            NSLocalizedString("co_score_end_confirm_title", value: "结束房间？", comment: ""),
            isPresented: $showEndConfirmation
        ) {
            Button(NSLocalizedString("cancel", value: "取消", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("co_score_end_room", value: "结束房间", comment: ""), role: .destructive) {
                endRoom()
            }
        } message: {
            Text(NSLocalizedString("co_score_end_confirm_message", value: "结束后协作手机和显示端都会断开，恢复记录同时清除。", comment: ""))
        }
    }

    private var leaveConfirmationDialog: some View {
        CoScoringConfirmDialog(
            title: NSLocalizedString("co_score_leave_confirm_title", value: "退出房间？", comment: ""),
            message: NSLocalizedString("co_score_leave_confirm_message", value: "退出后会释放协作名额；房主仍可继续房间。", comment: ""),
            confirmTitle: NSLocalizedString("co_score_leave_room", value: "退出", comment: ""),
            confirmIdentifier: "co_score_confirm_leave",
            onCancel: { showLeaveConfirmation = false },
            onConfirm: {
                showLeaveConfirmation = false
                requestLeave()
            }
        )
    }

    // MARK: 标题栏

    private func titleBar(compact: Bool) -> some View {
        HStack(spacing: 8) {
            if !isRootPage {
                Button {
                    guard !ending else { return }
                    if case .role(_) = page {
                        page = .devices
                    } else {
                        page = .root
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Color.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("co_score_panel_back")
            }
            Text(pageTitle)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer(minLength: 0)
            if compact, isRootPage, isHost, !ended {
                Button {
                    showEndConfirmation = true
                } label: {
                    Text(NSLocalizedString("scoring_room_end", value: "结束房间", comment: ""))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ending ? Theme.syncDialogStatusSecondary : Color(hex: "FF453A"))
                }
                .buttonStyle(.plain)
                .disabled(ending)
                .accessibilityIdentifier("co_score_panel_end")
            }
            ScoreboardDialogCloseButton(
                action: { if !ending { onClose() } },
                accessibilityIdentifier: "co_score_sync_panel_close"
            )
        }
        .padding(12)
    }

    private var isRootPage: Bool {
        if case .root = page { return true }
        return false
    }

    private var pageTitle: String {
        switch page {
        case .root:
            if !session.isActive { return NSLocalizedString("scoring_room_closed_title", value: "房间已结束", comment: "") }
            if isHost { return NSLocalizedString("scoring_room_title", value: "计分房间", comment: "") }
            return session.canWrite
                ? NSLocalizedString("scoring_room_role_guest", value: "一起计分", comment: "")
                : NSLocalizedString("scoring_room_role_display", value: "只看比分", comment: "")
        case .devices:
            return NSLocalizedString("scoring_room_devices", value: "房间设备", comment: "")
        case .role(_):
            return NSLocalizedString("scoring_room_device_role_sheet_title", value: "修改设备身份", comment: "")
        }
    }

    // MARK: 内容

    @ViewBuilder
    private var content: some View {
        switch page {
        case .root:
            rootContent
        case .devices:
            devicesContent
        case .role(let device):
            roleContent(device)
        }
    }

    private var rootContent: some View {
        VStack(spacing: 10) {
            HStack(spacing: 7) {
                Circle()
                    .fill(ended ? Theme.syncDialogStatusSecondary : connectionColor)
                    .frame(width: 7, height: 7)
                Text(ended
                    ? NSLocalizedString("scoring_room_closed_title", value: "房间已结束", comment: "")
                    : connectionText)
                    .font(.system(size: 13))
                    .foregroundStyle(ended ? Theme.syncDialogStatusSecondary : connectionColor)
            }
            .frame(maxWidth: .infinity, alignment: .center)

            if !ended, board.pendingCount > 0 {
                Text(String.localizedStringWithFormat(
                    NSLocalizedString("co_score_pending", value: "待同步 %d 笔", comment: ""),
                    board.pendingCount
                ))
                .font(.system(size: 12))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .center)
            }

            if !ended, isHost, board.isOfflineScoring {
                Text(NSLocalizedString("co_score_offline_local", value: "已断线 · 本机继续计分", comment: ""))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.syncDialogStatusSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            if !ended {
                devicesSummary
                invitationRow
            }

            if ending {
                Text(NSLocalizedString("scoring_room_ending", value: "正在结束房间…", comment: ""))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.syncDialogStatusSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            if endFailed, !ending {
                HStack(spacing: 8) {
                    Text(NSLocalizedString(
                        "scoring_room_end_retry_message",
                        value: "房间仍在，结束失败，请重试。",
                        comment: ""
                    ))
                    .font(.system(size: 13))
                    .foregroundStyle(Color(hex: "FF453A"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button(NSLocalizedString("retry", value: "重试", comment: "")) {
                        endRoom()
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("co_score_panel_end_retry")
                }
            }

            if !isHost, !ended {
                Button {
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
                .disabled(leaving)
                .accessibilityIdentifier("co_score_panel_leave")
            }
        }
    }

    private var devicesSummary: some View {
        VStack(spacing: 0) {
            Button {
                page = .devices
            } label: {
                HStack(spacing: 6) {
                    Text(NSLocalizedString("scoring_room_devices", value: "房间设备", comment: ""))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white)
                    Spacer(minLength: 0)
                    Text(String.localizedStringWithFormat(
                        NSLocalizedString("scoring_room_device_count", value: "%d 台设备", comment: ""),
                        max(devices.count, 1)
                    ))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.syncDialogStatusSecondary)
                    Image(systemName: "chevron.forward")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.syncDialogStatusSecondary)
                }
                .padding(.horizontal, 10)
                .frame(height: 42)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("co_score_panel_devices")

            if !summaryDevices.isEmpty {
                Divider().overlay(Color.white.opacity(0.12))
                ForEach(Array(summaryDevices.enumerated()), id: \.element.id) { index, device in
                    if index > 0 { Divider().overlay(Color.white.opacity(0.12)) }
                    summaryRow(device)
                }
            }
        }
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func summaryRow(_ device: CoScoreDevice) -> some View {
        HStack(spacing: 8) {
            Text(device.displayName)
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer(minLength: 0)
            Text(device.isHost
                ? NSLocalizedString("scoring_room_role_host", value: "房主", comment: "")
                : device.writeAllowed
                    ? NSLocalizedString("scoring_room_role_guest", value: "一起计分", comment: "")
                    : NSLocalizedString("scoring_room_role_display", value: "只看比分", comment: ""))
                .font(.system(size: 12))
                .foregroundStyle(Theme.syncDialogStatusSecondary)
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 40)
        .accessibilityIdentifier("co_score_summary_device_" + device.role.rawValue)
    }

    private var invitationRow: some View {
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                Text(NSLocalizedString("scoring_room_code_label", value: "房间码", comment: ""))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.syncDialogStatusSecondary)
                Text(sixDigitCode)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(1)
                if isHost {
                    Button(action: copyCode) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("co_score_panel_copy")
                    .accessibilityLabel(NSLocalizedString("scoring_room_copy", value: "复制房间码", comment: ""))
                    .disabled(sixDigitCode.isEmpty)
                }
                Spacer(minLength: 0)
                if isHost {
                    Button(action: shareCode) {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up")
                            Text(NSLocalizedString("scoring_room_share", value: "分享", comment: ""))
                        }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(height: 34)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("co_score_panel_share")
                    .disabled(sixDigitCode.isEmpty)
                }
            }
            .frame(maxWidth: .infinity)
            if !isHost {
                Text(session.canWrite
                    ? NSLocalizedString("scoring_room_scoring_hint", value: "在支持协同的项目中可以改分", comment: "")
                    : NSLocalizedString("scoring_room_readonly_hint", value: "可以实时看比分", comment: ""))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.syncDialogStatusSecondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var devicesContent: some View {
        VStack(spacing: 8) {
            invitationRow
            VStack(spacing: 0) {
                ForEach(Array(displayDevices.enumerated()), id: \.element.id) { index, device in
                    if index > 0 { Divider().overlay(Color.white.opacity(0.12)) }
                    fullRow(device)
                }
            }
        }
    }

    private var displayDevices: [CoScoreDevice] {
        if !devices.isEmpty { return devices }
        return [CoScoreDevice(
            role: .host,
            name: NSLocalizedString("scoring_room_local_device", value: "本机", comment: ""),
            connected: true,
            writeAllowed: true,
            seatId: nil
        )]
    }

    private func fullRow(_ device: CoScoreDevice) -> some View {
        HStack(spacing: 8) {
            Image(systemName: device.isDisplay
                ? "rectangle.on.rectangle"
                : device.isTablet ? "ipad" : "iphone")
                .font(.system(size: 17))
                .foregroundStyle(.white)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(device.displayName)
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                HStack(spacing: 5) {
                    Circle()
                        .fill(device.connected ? Color(hex: "87DDA6") : Theme.syncDialogStatusSecondary)
                        .frame(width: 6, height: 6)
                    Text(device.connected
                        ? NSLocalizedString("scoring_room_connected", value: "已连接", comment: "")
                        : NSLocalizedString("scoring_room_offline", value: "离线", comment: ""))
                        .font(.system(size: 11))
                        .foregroundStyle(device.connected ? Color(hex: "87DDA6") : Theme.syncDialogStatusSecondary)
                    if device.isHost {
                        Text(" · " + NSLocalizedString("scoring_room_local_device", value: "本机", comment: ""))
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.syncDialogStatusSecondary)
                    }
                }
            }
            Spacer(minLength: 0)
            if CoScoringRoomContent.canEditRoomDeviceRole(isHost: isHost, device: device,
                connected: session.connectionState == .connected && session.joined,
                ending: session.isEnding || ended) {
                Button {
                    page = .role(device)
                } label: {
                    HStack(spacing: 3) {
                        Text(roleLabel(device))
                            .font(.system(size: 12))
                            .foregroundStyle(permissionBusy ? Theme.syncDialogStatusSecondary : .white)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.syncDialogStatusSecondary)
                    }
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(permissionBusy)
                .accessibilityIdentifier("co_score_device_role")
            } else {
                Text(roleLabel(device))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.syncDialogStatusSecondary)
            }
        }
        .frame(minHeight: 55)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("co_score_full_device_" + device.role.rawValue)
    }

    private func roleContent(_ device: CoScoreDevice) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(device.displayName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
            roleOption(
                label: NSLocalizedString("scoring_room_role_display", value: "只看比分", comment: ""),
                description: NSLocalizedString("scoring_room_readonly_hint", value: "可以实时看比分", comment: ""),
                identifier: "co_score_role_display",
                enabled: device.writeAllowed && !permissionBusy
            ) {
                choose(device, writeAllowed: false)
            }
            roleOption(
                label: NSLocalizedString("scoring_room_role_guest", value: "一起计分", comment: ""),
                description: device.writeAllowed
                    ? NSLocalizedString("scoring_room_slot_busy", value: "已有一台协同计分设备", comment: "")
                    : NSLocalizedString("scoring_room_scoring_hint", value: "在支持协同的项目中可以改分", comment: ""),
                identifier: "co_score_role_guest",
                enabled: !device.writeAllowed && !permissionBusy
            ) {
                choose(device, writeAllowed: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func roleOption(
        label: String,
        description: String,
        identifier: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(enabled ? Color.white : Theme.syncDialogStatusSecondary)
                Text(description)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.syncDialogStatusSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityIdentifier(identifier)
    }

    private var endAction: some View {
        Button {
            showEndConfirmation = true
        } label: {
            Text(NSLocalizedString("scoring_room_end", value: "结束房间", comment: ""))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ending ? Theme.syncDialogStatusSecondary : Color(hex: "FF453A"))
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(ending)
        .accessibilityIdentifier("co_score_panel_end")
    }

    // MARK: 动作

    private func choose(_ device: CoScoreDevice, writeAllowed: Bool) {
        let decision = CoScorePermissionDecision.decide(
            devices: displayDevices,
            targetSeatId: device.seatId,
            writeAllowed: writeAllowed
        )
        switch decision {
        case .noRequest:
            return
        case .apply(let targetSeatId, let currentWriterSeatId):
            applyPermission(
                targetSeatId: targetSeatId,
                writeAllowed: writeAllowed,
                currentWriterSeatId: currentWriterSeatId
            )
        case .confirm(let targetSeatId, let currentWriterSeatId, let targetName, let currentWriterName):
            pendingRole = PendingRole(
                targetSeatId: targetSeatId,
                targetName: targetName,
                writeAllowed: writeAllowed,
                currentWriterSeatId: currentWriterSeatId,
                currentWriterName: currentWriterName
            )
        }
    }

    private func applyPermission(
        targetSeatId: String,
        writeAllowed: Bool,
        currentWriterSeatId: String?
    ) {
        guard !permissionBusy, isHost, session.connectionState == .connected, session.joined, !session.isEnding else { return }
        permissionBusy = true
        session.setDeviceWriteAllowed(
            targetSeatId: targetSeatId,
            writeAllowed: writeAllowed,
            currentWriterSeatId: currentWriterSeatId
        ) { success in
            permissionBusy = false
            if success {
                page = .devices
                showToast(writeAllowed
                    ? NSLocalizedString("scoring_room_permission_granted", value: "已允许协作设备计分", comment: "")
                    : NSLocalizedString("scoring_room_permission_revoked", value: "已改为只读", comment: ""))
            }
        }
    }

    private func requestLeave() {
        guard !leaving else { return }
        leaving = true
        Task {
            if await session.leaveRoom() {
                onEnded()
            } else {
                leaving = false
                showToast(session.errorMessage ?? NSLocalizedString(
                    "scoring_room_leave_failed",
                    value: "退出失败，请稍后重试",
                    comment: ""
                ))
            }
        }
    }

    private func copyCode() {
        Task {
            guard let code = await session.hostInviteCode() else { return }
            let digits = CoScoreRoomCode.sixDigits(code)
            guard digits.count == 6 else {
                showToast(NSLocalizedString("scoring_room_code_refresh_failed", value: "房间码刷新失败，请稍后重试", comment: ""))
                return
            }
            UIPasteboard.general.string = digits
            session.rememberInviteCode(digits)
            showToast(NSLocalizedString("scoring_room_copied", value: "已复制房间码", comment: ""))
        }
    }

    private func shareCode() {
        Task {
            guard let code = await session.hostInviteCode() else { return }
            let digits = CoScoreRoomCode.sixDigits(code)
            guard digits.count == 6 else {
                showToast(NSLocalizedString("scoring_room_code_refresh_failed", value: "房间码刷新失败，请稍后重试", comment: ""))
                return
            }
            session.rememberInviteCode(digits)
            let presented = CoScoringShareSupport.present(text: String.localizedStringWithFormat(
                NSLocalizedString(
                    "scoring_room_share_text",
                    value: "邀请你查看实时比分\n\n房间码：%@\n在「全能计分器」App 或网页输入房间码即可查看。\n\n下载「全能计分器」\nhttps://jifenqi.com/download",
                    comment: ""
                ),
                digits
            ))
            if !presented {
                showToast(NSLocalizedString(
                    "scoring_room_share_unavailable",
                    value: "系统分享不可用，请改为复制房间码",
                    comment: ""
                ))
            }
        }
    }

    private func endRoom() {
        guard !ending else { return }
        ending = true
        endFailed = false
        Task {
            let success = await session.endRoom()
            ending = false
            if success {
                onEnded()
            } else {
                endFailed = true
                showToast(session.errorMessage ?? NSLocalizedString(
                    "scoring_room_end_retry_message",
                    value: "房间仍在，结束失败，请重试。",
                    comment: ""
                ))
            }
        }
    }

    private func showToast(_ message: String) {
        toast = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if toast == message { toast = nil }
        }
    }

    private var sixDigitCode: String {
        CoScoreRoomCode.sixDigits(session.room?.shortCode)
    }

    private func roleLabel(_ device: CoScoreDevice) -> String {
        if device.isHost { return NSLocalizedString("scoring_room_role_host", value: "房主", comment: "") }
        if device.isDisplay { return NSLocalizedString("scoring_room_role_display", value: "只看比分", comment: "") }
        return device.writeAllowed
            ? NSLocalizedString("scoring_room_role_guest", value: "一起计分", comment: "")
            : NSLocalizedString("scoring_room_role_display", value: "只看比分", comment: "")
    }

    private var connectionText: String {
        switch session.connectionState {
        case .connected: return NSLocalizedString("sync_connected_service", value: "已连接到同步服务", comment: "")
        case .connecting: return NSLocalizedString("sync_connecting", value: "正在连接同步服务…", comment: "")
        case .reconnecting: return NSLocalizedString("sync_reconnecting", value: "正在重新连接同步服务…", comment: "")
        case .disconnected: return NSLocalizedString("sync_disconnected", value: "未连接到同步服务", comment: "")
        }
    }

    private var connectionColor: Color {
        switch session.connectionState {
        case .connected: return Color(hex: "87DDA6")
        case .connecting, .reconnecting: return Color(hex: "FFD166")
        case .disconnected: return Theme.syncDialogStatusSecondary
        }
    }

    private var safeInsets: UIEdgeInsets {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        return scene?.windows.first(where: { $0.isKeyWindow })?.safeAreaInsets ?? .zero
    }
}

/// 房主全局加入通知：安全区内顶部居中，旋转不重建、20 秒后由会话统一收起。
private struct CoScoringNoticeFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .null
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if !next.isNull { value = next }
    }
}

private struct CoScoringJoinNoticeCard: View {
    let notice: CoScoreGuestJoined
    let landscape: Bool
    var openRoom: (() -> Void)? = nil
    let onDismiss: () -> Void
    let onGrant: () -> Void

    private let actionGreen = Color(hex: "176646")

    private var headingColor: Color { landscape ? .white : Theme.textPrimary }
    private var detailColor: Color { landscape ? .white.opacity(0.72) : Theme.textSecondary }
    private var circleBackground: Color { landscape ? .white.opacity(0.12) : Theme.controlBackground }

    private var status: String {
        NSLocalizedString("scoring_room_notice_joined", value: "已加入，可以看比分", comment: "")
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: "bell")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(landscape ? Color(hex: "34C759") : Theme.accentForeground)
                    .frame(width: ScoreboardDialogCloseButton.touchSize, height: ScoreboardDialogCloseButton.touchSize)
                    .accessibilityHidden(true)
                if let openRoom {
                    Button(action: openRoom) {
                        message.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(NSLocalizedString("scoring_room_room_link", value: "打开房间", comment: ""))
                } else {
                    message
                }
                ScoreboardDialogCloseButton(
                    action: onDismiss,
                    accessibilityIdentifier: "co_score_join_notice_close",
                    tint: headingColor,
                    circleBackground: circleBackground
                )
            }
            HStack(alignment: .center, spacing: 8) {
                permissionAction(
                    NSLocalizedString("scoring_room_notice_view", value: "只看比分", comment: ""),
                    primary: false,
                    action: onDismiss
                )
                permissionAction(
                    NSLocalizedString("scoring_room_notice_score", value: "一起计分", comment: ""),
                    primary: true,
                    action: onGrant
                )
                .disabled(notice.writeAllowed)
                .opacity(notice.writeAllowed ? 0.5 : 1)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .background(landscape ? Theme.scoreboardDialogSurface : Theme.appCardBackground,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }

    private var message: some View {
        ViewThatFits(in: .horizontal) {
            nameText("\(notice.name) · \(status)")
                .fixedSize(horizontal: true, vertical: false)

            VStack(alignment: .leading, spacing: 2) {
                nameText(notice.name)
                Text(verbatim: status)
                    .font(.footnote)
                    .foregroundStyle(detailColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: ScoreboardDialogCloseButton.touchSize, alignment: .leading)
    }

    private func nameText(_ name: String) -> some View {
        Text(verbatim: name)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(headingColor)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private func permissionAction(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(primary ? Color.white : headingColor)
                .padding(8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(
                    primary ? actionGreen : (landscape ? circleBackground : actionGreen.opacity(0.10)),
                    in: RoundedRectangle(cornerRadius: 8)
                )
        }
        .buttonStyle(.plain)
    }
}

struct CoScoringJoinNoticeBanner: View {
    @ObservedObject var session = CoScoringSession.shared
    let landscape: Bool
    var onOpenRoom: () -> Void
    var onFrameChange: (CGRect?) -> Void = { _ in }

    @State private var pending: PendingGrant?

    struct PendingGrant {
        let seatId: String
        let name: String
        let currentWriterName: String
        let currentWriterSeatId: String?
    }

    var body: some View {
        VStack {
            if session.isHost, let notice = session.joinBanner {
                CoScoringJoinNoticeCard(
                    notice: notice,
                    landscape: landscape,
                    openRoom: {
                        session.dismissJoinBanner()
                        onOpenRoom()
                    },
                    onDismiss: { session.dismissJoinBanner() },
                    onGrant: { choose(notice) }
                )
                .frame(maxWidth: 368)
                .background(GeometryReader { proxy in
                    Color.clear.preference(
                        key: CoScoringNoticeFrameKey.self,
                        value: proxy.frame(in: .global)
                    )
                })
                .accessibilityIdentifier("co_score_join_notice")
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, landscape ? 12 : 8)
        .allowsHitTesting(session.isHost && session.joinBanner != nil)
        .animation(.easeInOut(duration: 0.2), value: session.joinBanner)
        .onPreferenceChange(CoScoringNoticeFrameKey.self) { rect in
            onFrameChange(rect.isNull ? nil : rect)
        }
        .onChange(of: session.joinBanner) { _, notice in
            if notice == nil { onFrameChange(nil) }
        }
        .alert(
            NSLocalizedString("scoring_room_replace_title", value: "切换协作设备？", comment: ""),
            isPresented: Binding(
                get: { pending != nil },
                set: { if !$0 { pending = nil } }
            )
        ) {
            Button(NSLocalizedString("cancel", value: "取消", comment: ""), role: .cancel) { pending = nil }
            Button(NSLocalizedString("scoring_room_replace_confirm", value: "切换设备", comment: "")) {
                guard let p = pending else { return }
                pending = nil
                session.setDeviceWriteAllowed(
                    targetSeatId: p.seatId,
                    writeAllowed: true,
                    currentWriterSeatId: p.currentWriterSeatId
                )
            }
        } message: {
            if let p = pending {
                Text(String.localizedStringWithFormat(
                    NSLocalizedString(
                        "scoring_room_replace_message",
                        value: "同一时间只有一台设备能一起计分。%@ 正在计分；切换到 %@ 后，原设备会保留在房间内只看比分。",
                        comment: ""
                    ),
                    p.currentWriterName,
                    p.name
                ))
            }
        }
    }

    private func choose(_ notice: CoScoreGuestJoined) {
        guard let seat = notice.seatId else { return }
        guard !session.devices.isEmpty else {
            session.setDeviceWriteAllowed(targetSeatId: seat, writeAllowed: true, currentWriterSeatId: nil)
            return
        }
        let decision = CoScorePermissionDecision.decide(
            devices: session.devices,
            targetSeatId: seat,
            writeAllowed: true
        )
        switch decision {
        case .noRequest:
            return
        case .apply(let target, let writer):
            session.setDeviceWriteAllowed(targetSeatId: target, writeAllowed: true, currentWriterSeatId: writer)
        case .confirm(let target, let writerSeat, let targetName, let currentName):
            pending = PendingGrant(
                seatId: target,
                name: targetName,
                currentWriterName: currentName,
                currentWriterSeatId: writerSeat
            )
        }
    }
}

extension Notification.Name {
    static let coScoringOpenRoomRequested = Notification.Name("jifen.coScoring.openRoom")
}

/// 应用级加入横幅：独立透明 UIWindow，覆盖普通 tab、任意前台页与 sheet。
/// 仅横幅矩形参与触摸，其余区域透传；窗口随场景/旋转更新，不重建会话或计时。
@MainActor
final class CoScoringNoticeOverlayPresenter {
    static let shared = CoScoringNoticeOverlayPresenter()

    private var window: CoScoringNoticeWindow?

    private init() {}

    func start() {
        attachWindowIfNeeded()
    }

    private func attachWindowIfNeeded() {
        guard window == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            return
        }
        let window = CoScoringNoticeWindow(windowScene: scene)
        window.windowLevel = .alert - 1
        window.backgroundColor = .clear
        window.isOpaque = false
        let root = CoScoringJoinNoticeWindowRoot(
            onOpenRoom: {
                NotificationCenter.default.post(name: .coScoringOpenRoomRequested, object: nil)
            },
            onFrameChange: { [weak window] rect in
                window?.interactiveFrame = rect ?? .null
            }
        )
        let hosting = UIHostingController(rootView: root)
        hosting.view.backgroundColor = .clear
        hosting.view.isOpaque = false
        window.rootViewController = hosting
        window.isHidden = false
        self.window = window
    }
}

private final class CoScoringNoticeWindow: UIWindow {
    var interactiveFrame: CGRect = .null

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0 else { return nil }
        // 确认 alert 覆盖整个窗口时放行，避免确认按钮被横幅矩形裁掉。
        if rootViewController?.presentedViewController != nil {
            return super.hitTest(point, with: event)
        }
        guard !interactiveFrame.isNull, interactiveFrame.contains(point) else { return nil }
        return super.hitTest(point, with: event)
    }
}

private struct CoScoringJoinNoticeWindowRoot: View {
    var onOpenRoom: () -> Void
    var onFrameChange: (CGRect?) -> Void

    var body: some View {
        GeometryReader { proxy in
            CoScoringJoinNoticeBanner(
                landscape: proxy.size.width > proxy.size.height,
                onOpenRoom: onOpenRoom,
                onFrameChange: onFrameChange
            )
        }
        .background(Color.clear)
    }
}

/// 房间码系统分享：只分享文本，不附带整屏截图。
enum CoScoringShareSupport {
    @discardableResult
    static func present(text: String) -> Bool {
        let activity = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let root = scene.windows.first(where: \.isKeyWindow)?.rootViewController else { return false }
        var presenter = root
        while let presented = presenter.presentedViewController { presenter = presented }
        if let pop = activity.popoverPresentationController {
            pop.sourceView = presenter.view
            pop.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
        }
        presenter.present(activity, animated: true)
        return true
    }
}

// MARK: - 房间确认（深色容器）

struct CoScoringConfirmDialog: View {
    let title: String
    let message: String
    let confirmTitle: String
    let confirmIdentifier: String
    var useBoardAppearance = true
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.48)
                .ignoresSafeArea()
                .onTapGesture(perform: onCancel)

            VStack(spacing: 14) {
                Text(title)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(useBoardAppearance ? Color.white : Theme.textPrimary)
                Text(message)
                    .font(.system(size: 13))
                    .lineSpacing(3)
                    .foregroundStyle(useBoardAppearance ? Theme.syncDialogStatusSecondary : Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button(action: onCancel) {
                        Text(NSLocalizedString("cancel", value: "取消", comment: ""))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(useBoardAppearance ? Color.white.opacity(0.9) : Theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .overlay(Capsule().strokeBorder(useBoardAppearance ? Color.white.opacity(0.35) : Theme.divider, lineWidth: 1))
                    .accessibilityIdentifier("co_score_confirm_cancel")

                    Button(action: onConfirm) {
                        Text(confirmTitle)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .background(Color(hex: "FF453A"), in: Capsule())
                    .accessibilityIdentifier(confirmIdentifier)
                }
            }
            .padding(20)
            .background(useBoardAppearance ? Theme.scoreboardDialogSurface : Theme.appCardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 32)
            .frame(maxWidth: 360)
        }
    }
}
