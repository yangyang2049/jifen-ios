import SwiftUI
import ScoreCore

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
    var summary: String? {
        guard !entries.isEmpty, !entries.contains(where: { $0.score == "–" }) else { return nil }
        return entries.map(\.score).joined(separator: " : ")
    }

    init(snapshot: CoScoreSnapshot?, matchID: String?, gameType: String?, allowLegacyScores: Bool = true) {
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
                    if state.result?.ended == true, ["guandan", "shengji"].contains(state.gameType),
                       state.sportString("resultScoreLevel") == "sets", let wins = team.sets {
                        return Entry(id: team.id, name: team.name, score: String(wins))
                    }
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
        } else if allowLegacyScores && snapshot.projectState == nil {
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
    @State private var copiedToast: String?
    @State private var pendingBannerGrant: CoScoreGuestJoined?
    @State private var permissionBusy = false
    @State private var pendingRoleChange: CoScoringWriterChange?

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
        .overlay {
            CenteredSetupDialogPresenter(item: $setupItem, alignment: .center) { item, dismiss, maxDialogHeight in
                scoreboardSetupDialog(
                    for: item.gameType,
                    isRoomSetup: true,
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

        .coScoringWriterAlert(
            isPresented: Binding(
                get: { pendingRoleChange != nil || pendingBannerGrant != nil },
                set: { if !$0 { pendingRoleChange = nil; pendingBannerGrant = nil } }
            ),
            message: writerChangeMessage
        ) {
            if let change = pendingRoleChange {
                pendingRoleChange = nil
                applyPermission(targetSeatId: change.targetSeatId, writeAllowed: true,
                                currentWriterSeatId: change.currentWriterSeatId)
            } else if let notice = pendingBannerGrant {
                pendingBannerGrant = nil
                // 可能在弹窗等待期间更换了计分设备，通知入口按最新名单重新核对。
                grantFromNotice(notice, confirmed: true)
            }
        }
        // 等待后开始、开始后才加入、started 先到而检查点后到，三种时序都要自动进板。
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
            .padding(.top, Theme.sm)
            .padding(.bottom, Theme.Inset.widePanel)
            .frame(maxWidth: Theme.secondaryPageContentMaxWidth)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: 房间码（Android RoomCodeCard）

    private var codeCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            if room?.started == true {
                matchOverview
                Divider().foregroundStyle(Theme.divider).padding(.vertical, Theme.Inset.small)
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
                        .padding(.horizontal, Theme.Inset.field)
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
        .padding(Theme.padding)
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
                .padding(.top, Theme.xs)

            VStack(spacing: 0) {
                let rows = deviceRows
                ForEach(Array(rows.enumerated()), id: \.offset) { index, device in
                    deviceRow(device)
                    if index != rows.count - 1 {
                        Divider().foregroundStyle(Theme.divider)
                    }
                }
            }
            .padding(.horizontal, Theme.Inset.field)
            .background(Theme.appCardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var deviceRows: [CoScoreDevice] {
        CoScoreDevice.displayRows(session.devices, fallbackHostName:
            NSLocalizedString("scoring_room_role_host", value: "房主", comment: ""))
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
                        : device.roomConnectionLabel)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer(minLength: 0)
            if canEdit {
                CoScoringDeviceRoleMenu(device: device, onChoose: { writeAllowed in
                    requestPermission(device, writeAllowed: writeAllowed)
                }) {
                    HStack(spacing: 3) {
                        Text(device.roomRoleLabel)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textPrimary)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.horizontal, Theme.Inset.control)
                    .padding(.vertical, Theme.Inset.chip)
                    .background(Theme.controlBackground, in: Capsule())
                }
                .disabled(permissionBusy)
                .accessibilityIdentifier("co_score_toggle_write")
            } else {
                Text(device.roomRoleLabel)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.vertical, Theme.Inset.control)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("co_score_device_" + device.role.rawValue)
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
        .padding(.top, Theme.xs)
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
            .padding(.bottom, Theme.Inset.block)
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
                    .padding(.horizontal, Theme.Inset.control)
                    .padding(.leading, pickerWidth + separatorWidth)
                    .padding(.vertical, Theme.Inset.small)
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
            .padding(.top, Theme.sm)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private var writerChangeMessage: String {
        if let pendingRoleChange { return pendingRoleChange.message }
        guard let notice = pendingBannerGrant else { return "" }
        let current = session.devices.first { $0.isGuest && $0.writeAllowed && $0.seatId != notice.seatId }
        return CoScoringWriterChange.message(from: current?.displayName ?? "", to: notice.name)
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
        CoScoringWriterChange.request(
            devices: session.devices, seatId: device.seatId, writeAllowed: writeAllowed,
            apply: applyPermission, confirm: { pendingRoleChange = $0 }
        )
    }

    private func applyPermission(
        targetSeatId: String,
        writeAllowed: Bool,
        currentWriterSeatId: String?
    ) {
        session.applyDeviceRole(
            targetSeatId: targetSeatId, writeAllowed: writeAllowed,
            currentWriterSeatId: currentWriterSeatId, busy: $permissionBusy
        )
    }

    // MARK: 分享 / Toast

    private func shareCode() {
        Task {
            if await CoScoringShareSupport.shareInvite(using: session) == .unavailable {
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
