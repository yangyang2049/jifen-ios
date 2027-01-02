import CoreImage.CIFilterBuiltins
import ScoreCore
import SwiftUI
import UIKit

/// 原生 SwiftUI 麻将四人在线房间（建房、进房、我的房间、20桌本地归档、长轮询与断线重连、账号变更保护）。
struct MahjongRoomView: View {
    enum InitialAction: Equatable {
        case create(MahjongSetupResult)
        case join(code: String, seat: Int)
        case mine
    }

    let initialAction: InitialAction
    let initialColor: String
    let onClose: () -> Void

    @State private var roomView: MahjongRoomViewModel? = nil
    @State private var session: MahjongSessionState = createMahjongSession(createDefaultMahjongSetup())
    @State private var draft: MahjongFormDraft = createMahjongForm(action: .draw, session: createMahjongSession(createDefaultMahjongSetup()))
    @State private var style: MultiScoreboardStyle
    @State private var rooms: [MahjongRoomSummary] = []
    @State private var savedSummaries: [MahjongRoomSummary] = []
    @State private var scope: String = ""
    @State private var activePanel: Panel? = nil
    @State private var showMenu = false
    @State private var showStylePicker = false
    @State private var showLoginSheet = false
    @State private var showQRScanner = false
    @State private var busy = false
    @State private var offline = false
    @State private var editingJoin = false
    @State private var joinCode = ""
    @State private var joinSeat = 0
    @State private var message = ""
    @State private var retryCommand: MahjongRoomCommand? = nil
    @State private var loginCommand: MahjongRoomCommand? = nil
    @State private var draftRevision = -1
    @State private var fromDraw = false
    @State private var fromList = false
    @State private var accountRevision: UInt64? = nil
    @State private var pollTask: Task<Void, Never>? = nil
    @State private var pollEpoch: Int = 0
    @State private var toastMessage: String? = nil
    @State private var exitGuard = ScoreboardDoubleBackExitGuard()
    @State private var isLandscape = false
    /// 页面可见 / 前台标记：在途请求的 defer 只有同时满足才会续排下一次长轮询，避免退后台或关闭页面后泄漏轮询循环。
    @State private var isVisible = false
    @State private var backgrounded = false
    /// 登录回调正在发送待执行命令时，忽略 scenePhase 的账号变更重置，避免清掉 loginCommand 或打断发送。
    @State private var isResumingLogin = false

    @Environment(\.scenePhase) private var scenePhase

    private enum Panel: Equatable {
        case play, ledger, invite, undo, end, leave
    }

    init(initialAction: InitialAction, initialColor: String, onClose: @escaping () -> Void) {
        self.initialAction = initialAction
        self.initialColor = initialColor
        self.onClose = onClose
        _style = State(initialValue: MultiScoreboardStyle.fromMahjongColor(initialColor))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Theme.Mahjong.roomBackground.ignoresSafeArea()

                if let view = roomView {
                    ZStack(alignment: .bottom) {
                        MahjongBoardGridView(
                            setup: session.setup,
                            session: session,
                            style: style,
                            mySeat: view.seat,
                            occupied: view.occupied,
                            hideActions: session.finished,
                            blockActions: session.roundLimitReached || busy || retryCommand != nil,
                            onQuick: { action, seat in openAction(action, seat: seat, generic: false) },
                            onTileTap: { seat in openAction(.discardWin, seat: seat, generic: true) }
                        )

                        roomBottomChrome(view: view, isCompactPortrait: geo.size.width < 600 && geo.size.height > geo.size.width)
                    }

                    if !message.isEmpty && activePanel == nil {
                        VStack {
                            noticeBanner
                                .padding(.top, max(16, geo.safeAreaInsets.top + 8))
                            Spacer()
                        }
                        .zIndex(20)
                    }

                    if activePanel == .play || activePanel == .ledger {
                        MahjongActionSheetView(
                            session: session,
                            draft: $draft,
                            showLedger: activePanel == .ledger,
                            isRoom: true,
                            busy: busy,
                            errorMessage: activePanel == .play ? message : "",
                            onSwitchAction: { action in openAction(action) },
                            onDismiss: { closePanel(closeAll: true) },
                            onCancel: { closePanel(closeAll: false) },
                            onSubmit: { submitRoomOp("play") }
                        )
                        .zIndex(30)
                    } else if activePanel == .invite {
                        MahjongRoomInfoSheet(
                            modeTitle: session.setup.ruleset == .sichuanBloodBattle ? MahjongEntry.sichuan.title : MahjongEntry.normal.title,
                            code: view.code,
                            names: session.setup.playerNames,
                            seatLabels: (0..<4).map { mahjongRoomSeatLabel(view: view, index: $0) },
                            seatedCount: view.occupied.filter(\.self).count,
                            ended: session.finished,
                            onCopyCode: { copyCode(view.code) },
                            onClose: { activePanel = nil }
                        )
                        .zIndex(30)
                    } else if let panel = activePanel, [.undo, .end, .leave].contains(panel) {
                        roomConfirmOverlay(panel: panel)
                            .zIndex(35)
                    }
                } else if editingJoin {
                    joinRetryCard
                } else {
                    roomsListCard
                }

                if showMenu {
                    MenuDialog(
                        isVisible: true,
                        onClose: { showMenu = false },
                        onMenuItemClick: handleMenuAction,
                        items: roomMenuItems,
                        analyticsGameType: .mahjong
                    )
                    .zIndex(45)
                }

                if let toastMessage {
                    VStack {
                        Spacer()
                        ToastView(message: toastMessage)
                            .padding(.bottom, Theme.Inset.toastClearance)
                    }
                    .allowsHitTesting(false)
                    .zIndex(80)
                }
            }
            .onChange(of: geo.size) { _, size in
                isLandscape = size.width > size.height
            }
            .onAppear {
                isLandscape = geo.size.width > geo.size.height
            }
        }
        .modifier(ScoreboardEntrySurface(orientation: nil))
        .statusBarHidden()
        .keepsScreenAwake(PreferencesManager.shared.keepScoreboardScreenOn)
        .sheet(isPresented: $showStylePicker) {
            MultiScoreboardStylePicker(style: $style, previewLayout: .mahjongFourSeat)
        }
        .sheet(isPresented: $showLoginSheet, onDismiss: {
            if SessionStore.shared.isAuthenticated, let cmd = loginCommand, !isResumingLogin {
                loginCommand = nil
                isResumingLogin = true
                Task {
                    defer { isResumingLogin = false }
                    accountRevision = await APIClient.shared.authSessionRevision()
                    await sendRequest(cmd)
                }
            }
        }) {
            AccountLoginSheet()
        }
        .sheet(isPresented: $showQRScanner) {
            QRScanSheet(
                hint: NSLocalizedString("mahjong_scan_room_qr_hint", value: "扫描麻将房间二维码", comment: ""),
                prefersPhotoValue: { parseMahjongRoomQRCode($0) != nil }
            ) { raw in
                showQRScanner = false
                if let code = parseMahjongRoomQRCode(raw) {
                    joinCode = code
                    attemptJoin(code: code, seat: joinSeat)
                } else {
                    message = NSLocalizedString("mahjong_err_join_failed", value: "请检查房间码和座位", comment: "")
                    showToast(message)
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            backgrounded = phase != .active
            if phase == .active {
                Task {
                    // 登录弹层或登录回调正在续发命令时不要按账号变更重置，否则会清掉待执行命令、
                    // 让用户停在“请先登录”错误页（对齐安卓：登录后由登录回调继续原命令）。
                    if showLoginSheet || isResumingLogin { return }
                    let rev = await APIClient.shared.authSessionRevision()
                    if let expected = accountRevision, expected != rev {
                        if let pending = loginCommand {
                            accountRevision = rev
                            if SessionStore.shared.isAuthenticated {
                                loginCommand = nil
                                isResumingLogin = true
                                defer { isResumingLogin = false }
                                await sendRequest(pending)
                            }
                            return
                        }
                        resetRoom(reason: NSLocalizedString("mahjong_account_changed_reopen_the_room", value: "账号已变更，请重新进入房间", comment: ""))
                    } else {
                        schedulePoll()
                    }
                }
            } else {
                cancelPoll()
            }
        }
        .onAppear {
            isVisible = true
            backgrounded = scenePhase != .active
            Task {
                accountRevision = await APIClient.shared.authSessionRevision()
                switch initialAction {
                case .create(let setup):
                    await sendRequest(MahjongRoomCommand(op: "create", key: UUID().uuidString, rules: mahjongRoomRules(from: setup)))
                case .join(let code, let seat):
                    attemptJoin(code: code, seat: seat)
                case .mine:
                    fromList = true
                    await sendRequest(MahjongRoomCommand(op: "mine"))
                }
            }
        }
        .onDisappear {
            isVisible = false
            cancelPoll()
            OrientationLock.shared.unlock()
        }
    }

    // MARK: - Bottom Controls

    private func roomBottomChrome(view: MahjongRoomViewModel, isCompactPortrait: Bool) -> some View {
        let joinedCount = view.occupied.filter(\.self).count
        let roomTitle = "\(NSLocalizedString("mahjong_room_code_label", value: "房间码", comment: "")) \(view.code) · \(joinedCount)/4"
        let statusText: String = {
            if session.finished { return NSLocalizedString("mahjong_match_ended", value: "已结束", comment: "") }
            if offline { return NSLocalizedString("mahjong_reconnecting", value: "正在重连…", comment: "") }
            if busy { return NSLocalizedString("mahjong_syncing", value: "正在同步…", comment: "") }
            if session.roundLimitReached { return NSLocalizedString("mahjong_rounds_complete", value: "已达设定圈数", comment: "") }
            return String(
                format: NSLocalizedString("mahjong_hand_base_pill_fmt", value: "第 %1$d 手 · 底分 %2$d", comment: ""),
                session.handNumber,
                session.setup.baseScore
            )
        }()

        return HStack(spacing: 10) {
            Button(action: handleBackTap) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(isCompactPortrait ? Color.clear : Color.black.opacity(0.32)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("mahjong_room_back")

            Spacer()

            Button {
                activePanel = .invite
            } label: {
                HStack(spacing: 6) {
                    VStack(spacing: 1) {
                        Text(roomTitle)
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(statusText)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.82))
                            .lineLimit(1)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.8))
                }
                .padding(.horizontal, Theme.spacing)
                .padding(.vertical, Theme.Inset.small)
                .background(Capsule().fill(Color.black.opacity(0.5)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("mahjong_room_info_pill")

            Spacer()

            Button {
                VibrationManager.shared.vibrateMedium()
                showMenu = true
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(isCompactPortrait ? Color.clear : Color.black.opacity(0.32)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("scoreboard_menu_button")
        }
        .padding(.horizontal, Theme.Inset.large)
        .padding(.bottom, isCompactPortrait ? 14 : 18)
        .disabled(busy)
    }

    // MARK: - Sub-Panels

    private var noticeBanner: some View {
        HStack(spacing: 10) {
            Text(message)
                .font(.footnote)
                .foregroundStyle(.white)
                .lineLimit(2)
            if let retry = retryCommand {
                Button(NSLocalizedString("retry", value: "重试", comment: "")) {
                    Task { await sendRequest(retry) }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.textOnPrimary)
                .padding(.horizontal, Theme.spacing)
                .padding(.vertical, Theme.Inset.small)
                .background(Theme.primary, in: Capsule())
            }
        }
        .padding(.horizontal, Theme.Inset.field)
        .padding(.vertical, Theme.Inset.control)
        .background(Theme.Mahjong.roomToastSurface.opacity(0.94), in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, Theme.padding)
        .onTapGesture {
            if retryCommand == nil { message = "" }
        }
    }

    private var roomsListCard: some View {
        VStack(spacing: 16) {
            Text(busy
                 ? NSLocalizedString("mahjong_connecting", value: "正在连接房间…", comment: "")
                 : (fromList ? NSLocalizedString("mahjong_my_rooms", value: "我的房间", comment: "") : NSLocalizedString("mahjong_mode_room", value: "四人房间", comment: "")))
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)

            if !message.isEmpty {
                noticeBanner
            } else if !rooms.isEmpty {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(rooms) { item in
                            Button {
                                Task { await openSummaryRoom(item) }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("\(item.sichuan ? MahjongEntry.sichuan.title : MahjongEntry.normal.title) · \(item.code)")
                                            .font(.subheadline.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(.white)
                                        Text(String(
                                            format: NSLocalizedString("mahjong_hand_number_format", value: "第 %d 手", comment: ""),
                                            item.hand
                                        ) + " · " + (item.ended
                                            ? NSLocalizedString("mahjong_match_ended", value: "已结束", comment: "")
                                            : NSLocalizedString("mahjong_resume_scoring", value: "继续记分", comment: "")))
                                            .font(.caption)
                                            .foregroundStyle(.white.opacity(0.72))
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.55))
                                }
                                .padding(Theme.spacing)
                                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 360)
            } else if !busy {
                Text(NSLocalizedString("mahjong_no_rooms_yet", value: "暂无房间", comment: ""))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.vertical, Theme.Inset.block)
            }

            HStack(spacing: 12) {
                if loginCommand != nil {
                    Button(NSLocalizedString("cancel", comment: "")) { onClose() }
                        .frame(maxWidth: .infinity).frame(height: 44)
                        .background(Color.white.opacity(0.14), in: Capsule())
                        .foregroundStyle(.white)
                    Button(NSLocalizedString("mahjong_sign_in", value: "登录", comment: "")) {
                        showLoginSheet = true
                    }
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .background(Theme.primary, in: Capsule())
                    .foregroundStyle(Theme.textOnPrimary)
                } else if fromList && !message.isEmpty && retryCommand == nil {
                    Button(NSLocalizedString("back", value: "返回", comment: "")) { onClose() }
                        .frame(maxWidth: .infinity).frame(height: 44)
                        .background(Color.white.opacity(0.14), in: Capsule())
                        .foregroundStyle(.white)
                    Button(NSLocalizedString("mahjong_refresh", value: "刷新", comment: "")) {
                        Task { await sendRequest(MahjongRoomCommand(op: "mine")) }
                    }
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .background(Theme.primary, in: Capsule())
                    .foregroundStyle(Theme.textOnPrimary)
                } else {
                    Button(NSLocalizedString("back", value: "返回", comment: "")) { onClose() }
                        .frame(maxWidth: .infinity).frame(height: 44)
                        .background(Theme.primary, in: Capsule())
                        .foregroundStyle(Theme.textOnPrimary)
                }
            }
            .buttonStyle(.plain)
            .font(.subheadline.weight(.semibold))
        }
        .padding(Theme.Inset.block)
        .frame(maxWidth: 380)
        .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 20))
        .padding(.horizontal, Theme.Inset.block)
    }

    private var joinRetryCard: some View {
        VStack(spacing: 16) {
            Text(NSLocalizedString("mahjong_join_room", value: "加入房间", comment: ""))
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)

            if !message.isEmpty {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Theme.Mahjong.negativeText)
                    .multilineTextAlignment(.center)
            }

            MahjongJoinFieldsView(
                code: $joinCode,
                seat: $joinSeat,
                dark: true,
                onScanTap: { showQRScanner = true },
                onSubmitJoin: { attemptJoin(code: joinCode, seat: joinSeat) }
            )
            .onChange(of: joinCode) { _, _ in
                if !message.isEmpty { message = "" }
            }
            .onChange(of: joinSeat) { _, _ in
                if !message.isEmpty { message = "" }
            }

            HStack(spacing: 12) {
                Button(NSLocalizedString("cancel", comment: "")) { onClose() }
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .background(Color.white.opacity(0.14), in: Capsule())
                    .foregroundStyle(.white)

                let valid = mahjongJoinCommand(code: joinCode, seat: joinSeat) != nil && !busy
                Button(NSLocalizedString("mahjong_join_room", value: "加入房间", comment: "")) {
                    attemptJoin(code: joinCode, seat: joinSeat)
                }
                .frame(maxWidth: .infinity).frame(height: 44)
                .background(valid ? Theme.primary : Color.white.opacity(0.14), in: Capsule())
                .foregroundStyle(valid ? Theme.textOnPrimary : .white.opacity(0.45))
                .disabled(!valid)
            }
            .buttonStyle(.plain)
            .font(.subheadline.weight(.semibold))
        }
        .padding(Theme.Inset.block)
        .frame(maxWidth: 368)
        .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 20))
        .padding(.horizontal, Theme.Inset.block)
    }

    private func roomConfirmOverlay(panel: Panel) -> some View {
        let title: String = {
            switch panel {
            case .undo: return NSLocalizedString("mahjong_confirm_undo_title", value: "撤销最后一笔？", comment: "")
            case .end: return NSLocalizedString("mahjong_confirm_end_title", value: "结束整场？", comment: "")
            default: return NSLocalizedString("mahjong_confirm_leave_title", value: "退出房间？", comment: "")
            }
        }()
        let bodyText: String = {
            switch panel {
            case .undo: return NSLocalizedString("mahjong_confirm_undo_msg", value: "四家分数将同步回退到上一笔之前。", comment: "")
            case .end: return NSLocalizedString("mahjong_confirm_end_msg", value: "结束后所有人都只能查看本桌流水。", comment: "")
            default: return NSLocalizedString("mahjong_confirm_leave_msg", value: "退出会让出座位。如需暂离，请直接返回。", comment: "")
            }
        }()
        let op = panel == .undo ? "undo" : (panel == .end ? "end" : "leave")

        return ZStack {
            Theme.scoreboardDialogScrim.ignoresSafeArea()
                .onTapGesture { activePanel = nil }
            VStack(spacing: 16) {
                Text(title).font(.headline).foregroundStyle(.white)
                Text(bodyText)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
                    .multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    Button(NSLocalizedString("cancel", comment: "")) { activePanel = nil }
                        .frame(maxWidth: .infinity).frame(height: 44)
                        .background(Color.white.opacity(0.14), in: Capsule())
                        .foregroundStyle(.white)
                    Button(busy ? NSLocalizedString("mahjong_saving", value: "保存中…", comment: "") : NSLocalizedString("confirm", value: "确认", comment: "")) {
                        submitRoomOp(op)
                    }
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .background(Theme.primary, in: Capsule())
                    .foregroundStyle(Theme.textOnPrimary)
                    .disabled(busy)
                }
                .buttonStyle(.plain)
                .font(.subheadline.weight(.semibold))
            }
            .padding(Theme.Inset.block)
            .frame(maxWidth: 340)
            .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 20))
        }
    }

    // MARK: - Menu

    private var roomMenuItems: [ScoreboardMenuItem] {
        let locked = session.finished || retryCommand != nil
        let completed = locked || session.roundLimitReached
        let isHost = roomView?.host == true
        return [
            ScoreboardMenuItem(title: NSLocalizedString("undo", value: "撤销", comment: ""), action: "undo", group: .match, icon: "arrow.uturn.backward", enabled: !locked && !session.ledger.isEmpty),
            ScoreboardMenuItem(title: NSLocalizedString("mahjong_ledger", value: "流水", comment: ""), action: "ledger", group: .match, icon: "list.bullet.rectangle"),
            ScoreboardMenuItem(title: NSLocalizedString("mahjong_action_adjust", value: "手动调分", comment: ""), action: "adjust", group: .match, icon: "slider.horizontal.3", enabled: !completed),
            ScoreboardMenuItem(title: NSLocalizedString("mahjong_settle_draw", value: "流局结算", comment: ""), action: "draw", group: .match, icon: "arrow.triangle.2.circlepath", enabled: !completed),
            ScoreboardMenuItem(title: NSLocalizedString("mahjong_rotate", value: "旋转屏幕", comment: ""), action: "rotate", group: .tools, icon: "rotate.right"),
            ScoreboardMenuItem(
                title: isHost ? NSLocalizedString("mahjong_end_match", value: "结束整场", comment: "") : NSLocalizedString("mahjong_leave_room", value: "退出房间", comment: ""),
                action: isHost ? "end" : "leave",
                group: .match,
                icon: "rectangle.portrait.and.arrow.right",
                enabled: !locked
            ),
            ScoreboardMenuItem(title: NSLocalizedString("mahjong_room_info", value: "房间信息", comment: ""), action: "invite", group: .tools, icon: "qrcode"),
            ScoreboardMenuItem(title: NSLocalizedString("multi_score_style", value: "样式", comment: ""), action: "style", group: .tools, icon: "paintpalette")
        ]
    }

    private func handleMenuAction(_ action: String) {
        showMenu = false
        guard let view = roomView, !busy else { return }
        switch action {
        case "rotate":
            OrientationLock.shared.rotate(to: isLandscape ? .portrait : .landscapeRight)
        case "style":
            showStylePicker = true
        case "adjust":
            openAction(.adjustment)
        case "draw":
            openAction(.draw)
        case "undo":
            draftRevision = view.revision
            activePanel = .undo
        case "ledger":
            activePanel = .ledger
        case "end":
            draftRevision = view.revision
            activePanel = .end
        case "leave":
            draftRevision = view.revision
            activePanel = .leave
        case "invite":
            activePanel = .invite
        default:
            break
        }
    }

    // MARK: - Room Networking & State Machine

    private typealias MahjongRoomViewModel = MahjongRoomDTO

    private func attemptJoin(code: String, seat: Int) {
        guard !busy, roomView == nil else { return }
        guard let cmd = mahjongJoinCommand(code: code, seat: seat) else {
            joinCode = code
            joinSeat = seat
            message = NSLocalizedString("mahjong_err_join_code", value: "请输入 6 位数字房间码", comment: "")
            editingJoin = true
            return
        }
        editingJoin = false
        Task { await sendRequest(cmd) }
    }

    private func openAction(_ action: MahjongActionType, seat: Int = -1, generic: Bool = false) {
        guard let view = roomView, !busy, retryCommand == nil, !session.finished else { return }
        if session.roundLimitReached {
            message = NSLocalizedString("mahjong_rounds_complete", value: "已达设定圈数", comment: "")
            return
        }
        if seat >= 0 && session.currentHandWinnerIndexes.contains(seat) { return }
        fromDraw = activePanel == .play && draft.action == .draw && [.flowerPigPenalty, .notenPenalty, .kongRefund].contains(action)
        var form = seat < 0 ? createMahjongForm(action: action, session: session) : createMahjongFormForWinner(action: action, session: session, winnerIndex: seat)
        form.generic = generic
        draft = form
        draftRevision = view.revision
        message = ""
        activePanel = .play
    }

    private func closePanel(closeAll: Bool) {
        if activePanel == .play && fromDraw && !closeAll {
            fromDraw = false
            openAction(.draw)
            return
        }
        activePanel = nil
        fromDraw = false
    }

    private func submitRoomOp(_ op: String) {
        guard let view = roomView, !busy, retryCommand == nil, !session.finished else { return }
        if op == "end" && !view.host { return }
        if draftRevision != view.revision {
            activePanel = nil
            message = NSLocalizedString("mahjong_table_updated_msg", value: "牌桌已更新，请查看流水后重试", comment: "")
            return
        }
        var cmd = MahjongRoomCommand(op: op, id: view.id, revision: draftRevision, key: UUID().uuidString)
        if op == "play" {
            guard let ev = mahjongRoomEvent(from: draft) else { return }
            cmd.event = ev
        }
        Task { await sendRequest(cmd) }
    }

    private func handleBackTap() {
        if activePanel != nil {
            closePanel(closeAll: false)
            return
        }
        if roomView != nil && fromList {
            resetRoom(reason: "")
            Task { await sendRequest(MahjongRoomCommand(op: "mine")) }
            return
        }
        if roomView != nil && !session.finished {
            if exitGuard.armOrConfirm() {
                onClose()
            } else {
                showToast(ScoreboardDoubleBackExitGuard.localizedPrompt)
            }
            return
        }
        onClose()
    }

    private func cancelPoll() {
        pollEpoch += 1
        pollTask?.cancel()
        pollTask = nil
    }

    private func schedulePoll(delayMs: UInt64 = 150) {
        guard isVisible, !backgrounded, let view = roomView, !busy, !session.finished, pollTask == nil else { return }
        let token = pollEpoch
        pollTask = Task {
            try? await Task.sleep(nanoseconds: delayMs * 1_000_000)
            guard !Task.isCancelled, token == pollEpoch, isVisible, !backgrounded, let current = roomView else { return }
            pollTask = nil
            await sendRequest(MahjongRoomCommand(op: "poll", id: current.id, revision: current.revision), isPoll: true)
        }
    }

    private func resetRoom(reason: String) {
        cancelPoll()
        roomView = nil
        session = createMahjongSession(createDefaultMahjongSetup())
        rooms = []
        savedSummaries = []
        scope = ""
        editingJoin = false
        activePanel = nil
        showMenu = false
        retryCommand = nil
        loginCommand = nil
        busy = false
        offline = false
        message = reason
    }

    @MainActor
    private func acceptRoom(_ next: MahjongRoomViewModel, external: Bool) {
        if let current = roomView, (next.id != current.id || next.revision < current.revision) { return }
        let changed = external && roomView != nil && roomView?.revision != next.revision
        session = mahjongRoomSession(from: next)
        roomView = next
        editingJoin = false
        if changed, let panel = activePanel, [.play, .end, .undo, .leave].contains(panel) {
            activePanel = nil
            message = NSLocalizedString("mahjong_table_updated_msg", value: "牌桌已更新，请查看流水后重试", comment: "")
        }
        if changed { showMenu = false }
        if next.table.ended {
            activePanel = .ledger
            retryCommand = nil
            message = NSLocalizedString("mahjong_match_ended", value: "已结束", comment: "")
            Task { @MainActor in
                do {
                    try await MahjongRoomArchiveStore.shared.save(next)
                } catch {
                    if isVisible && roomView?.id == next.id {
                        message = NSLocalizedString("mahjong_save_record_failed_message", value: "仍可在麻将的本机战绩中查看本桌流水。", comment: "")
                    }
                }
            }
        }
        if let retry = retryCommand, next.revision != retry.revision {
            retryCommand = nil
            message = NSLocalizedString("mahjong_scores_synced_msg", value: "分数已同步，请核对流水", comment: "")
        }
    }

    @MainActor
    private func openSummaryRoom(_ item: MahjongRoomSummary) async {
        guard !busy else { return }
        if !item.ended || !savedSummaries.contains(where: { $0.ended && $0.id == item.id }) {
            await sendRequest(MahjongRoomCommand(op: "poll", id: item.id, revision: Int(Int32.max)))
            return
        }
        let requestAccount = accountRevision
        busy = true
        let archived = await MahjongRoomArchiveStore.shared.load(scope: scope, id: item.id)
        let currentRevision = await APIClient.shared.authSessionRevision()
        busy = false
        guard requestAccount == nil || requestAccount == currentRevision else {
            resetRoom(reason: NSLocalizedString("mahjong_account_changed_reopen_the_room", value: "账号已变更，请重新进入房间", comment: ""))
            return
        }
        if let archived {
            acceptRoom(archived, external: false)
        } else {
            message = NSLocalizedString("mahjong_err_read_ledger", value: "无法读取本地流水", comment: "")
        }
    }

    @MainActor
    private func sendRequest(_ cmd: MahjongRoomCommand, isPoll: Bool = false) async {
        guard !busy else { return }
        let currentRev = await APIClient.shared.authSessionRevision()
        if let expected = accountRevision, expected != currentRev {
            resetRoom(reason: NSLocalizedString("mahjong_account_changed_reopen_the_room", value: "账号已变更，请重新进入房间", comment: ""))
            return
        }
        if accountRevision == nil { accountRevision = currentRev }

        if !isPoll {
            cancelPoll()
            busy = true
            message = ""
            retryCommand = nil
        }
        let token = pollEpoch

        defer {
            if !isPoll { busy = false }
            if !isPoll || token == pollEpoch {
                schedulePoll(delayMs: offline ? 2500 : 150)
            }
        }

        do {
            let body = try JSONEncoder().encode(cmd)
            let data = try await APIClient.shared.mahjongRoom(body)
            if isPoll && token != pollEpoch { return }
            if await APIClient.shared.authSessionRevision() != currentRev {
                resetRoom(reason: NSLocalizedString("mahjong_account_changed_reopen_the_room", value: "账号已变更，请重新进入房间", comment: ""))
                return
            }
            offline = false
            let decoded = try JSONDecoder().decode(MahjongRoomResponse.self, from: data)
            if decoded.unchanged == true { return }
            if let onlineRooms = decoded.rooms {
                scope = decoded.scope ?? ""
                let archived = await MahjongRoomArchiveStore.shared.list(scope: scope)
                savedSummaries = archived.filter { row in !onlineRooms.contains(where: { $0.id == row.id }) }
                rooms = onlineRooms + savedSummaries
                return
            }
            if decoded.left == true {
                cancelPoll()
                roomView = nil
                onClose()
                return
            }
            guard let nextView = decoded.asRoomView else { return }
            if !isPoll { activePanel = nil }
            acceptRoom(nextView, external: isPoll)
            if cmd.op == "create" && !session.finished {
                activePanel = .invite
            }
            if cmd.op == "play" && fromDraw && !session.finished {
                fromDraw = false
                activePanel = .play
                draftRevision = roomView?.revision ?? -1
                draft = createMahjongForm(action: .draw, session: session)
            }
        } catch APIClientError.unauthorized, APIClientError.sessionExpired {
            let initial = roomView == nil && ["join", "create", "mine"].contains(cmd.op)
            resetRoom(reason: NSLocalizedString("mahjong_sign_in_prompt", value: "请先登录，再进入麻将房间", comment: ""))
            if initial { loginCommand = cmd }
        } catch let conflict as APIClientRoomConflictError {
            if isPoll && token != pollEpoch { return }
            // 409 冲突响应带最新牌桌：先收敛到服务端状态；若已结束则保留“已结束”提示。
            offline = false
            acceptRoom(conflict.room, external: true)
            if !conflict.room.table.ended {
                message = mahjongRoomServerMessage(
                    status: conflict.status, code: conflict.code, text: conflict.message
                )
            }
        } catch APIClientError.server(let status, let code, let text, _) {
            if isPoll && token != pollEpoch { return }
            if cmd.op == "join" && roomView == nil {
                joinCode = cmd.code ?? ""
                joinSeat = cmd.seat ?? 0
                message = mahjongRoomServerMessage(
                    status: status, code: code, text: text, isJoin: true
                )
                editingJoin = true
                return
            }
            if code == "INVALID_ROOM" || code == "NOT_SEATED" {
                resetRoom(reason: mahjongRoomServerMessage(
                    status: status, code: code, text: text
                ))
                return
            }
            if status >= 500 {
                offline = true
                if !isPoll {
                    retryCommand = cmd
                    message = NSLocalizedString("mahjong_err_network_retry", value: "网络异常，请重试或核对流水", comment: "")
                    activePanel = nil
                }
            } else {
                message = mahjongRoomServerMessage(
                    status: status, code: code, text: text
                )
                if isPoll { offline = true }
            }
        } catch {
            if isPoll && token != pollEpoch { return }
            if cmd.op == "join" && roomView == nil {
                joinCode = cmd.code ?? ""
                joinSeat = cmd.seat ?? 0
                message = NSLocalizedString("mahjong_err_network_retry", value: "网络异常，请重试或核对流水", comment: "")
                editingJoin = true
                return
            }
            offline = true
            if !isPoll {
                retryCommand = cmd
                message = NSLocalizedString("mahjong_err_network_retry", value: "网络异常，请重试或核对流水", comment: "")
                activePanel = nil
            }
        }
    }

    /// 中文保留服务端具体原因，繁体环境转换字形。其他语言仍按错误码映射。
    private func mahjongRoomServerMessage(
        status: Int,
        code: String?,
        text: String?,
        isJoin: Bool = false
    ) -> String {
        if let reason = Self.chineseRoomReason(text, language: Bundle.main.preferredLocalizations.first) {
            return reason
        }
        switch code {
        case "ROOM_FULL":
            return NSLocalizedString("mahjong_err_join_failed", value: "请检查房间码和座位", comment: "")
        case "INVALID_ROOM", "NOT_SEATED":
            return NSLocalizedString("mahjong_err_room_expired", value: "房间已失效", comment: "")
        case "STALE":
            return NSLocalizedString("mahjong_table_updated_msg", value: "牌桌已更新，请查看流水后重试", comment: "")
        case "RATE_LIMITED":
            return NSLocalizedString("group_rate_limited", value: "操作太频繁，请稍后再试", comment: "")
        default:
            if status == 429 {
                return NSLocalizedString("group_rate_limited", value: "操作太频繁，请稍后再试", comment: "")
            }
            if isJoin {
                return NSLocalizedString("mahjong_err_join_failed", value: "请检查房间码和座位", comment: "")
            }
            return NSLocalizedString("mahjong_err_request_failed", value: "操作失败，请重试", comment: "")
        }
    }

    static func chineseRoomReason(_ text: String?, language: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
              let language, language == "zh" || language.hasPrefix("zh-") else { return nil }
        if language.hasPrefix("zh-Hant") {
            return text.applyingTransform(StringTransform("Simplified-Traditional"), reverse: false)
        }
        return text
    }

    private func copyCode(_ code: String) {
        UIPasteboard.general.string = code
        VibrationManager.shared.vibrateLight()
        showToast(NSLocalizedString("scoring_room_copied", value: "已复制房间码", comment: ""))
    }

    private func showToast(_ text: String) {
        toastMessage = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if toastMessage == text { toastMessage = nil }
        }
    }
}

// MARK: - Room Info & QR Modal

struct MahjongRoomInfoSheet: View {
    let modeTitle: String
    let code: String
    let names: [String]
    let seatLabels: [String]
    let seatedCount: Int
    let ended: Bool
    let onCopyCode: () -> Void
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Theme.scoreboardDialogScrim
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)

            VStack(spacing: 14) {
                Text("\(modeTitle) · \(ended ? NSLocalizedString("mahjong_match_ended", value: "已结束", comment: "") : "\(seatedCount)/4")")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)

                Button(action: { if !ended { onCopyCode() } }) {
                    HStack(spacing: 8) {
                        Text(NSLocalizedString("mahjong_room_code_label", value: "房间码", comment: ""))
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.68))
                        Text(code)
                            .font(.system(size: 26, weight: .bold, design: .monospaced))
                            .tracking(2)
                            .foregroundStyle(.white)
                        if !ended {
                            Image(systemName: "doc.on.doc")
                                .font(.footnote)
                                .foregroundStyle(.white.opacity(0.8))
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("mahjong_room_copy_code")

                if !ended, let qrImage = generateQRCode(from: "JIFEN-MJ:\(code)") {
                    Image(uiImage: qrImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 164, height: 164)
                        .padding(Theme.spacing)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(0..<min(4, names.count), id: \.self) { idx in
                        HStack(spacing: 4) {
                            Text("\(idx + 1) \(names[idx])")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            Text(idx < seatLabels.count ? seatLabels[idx] : "")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.72))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, Theme.Inset.control)
                        .frame(height: 36)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    }
                }

                Text(ended
                     ? NSLocalizedString("mahjong_ledger_available", value: "可查看本桌流水", comment: "")
                     : NSLocalizedString("mahjong_all_players_can_score", value: "四人均可记分与撤销，返回暂离保留座位。", comment: ""))
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.68))
                    .multilineTextAlignment(.center)

                Button(action: onClose) {
                    Text(NSLocalizedString("mahjong_back_to_board", value: "返回牌桌", comment: ""))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textOnPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Theme.primary, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(Theme.Inset.block)
            .frame(maxWidth: 360)
            .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 20))
            .padding(.horizontal, Theme.Inset.block)
        }
    }

    private func generateQRCode(from string: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
