import SwiftUI
import ScoreCore

/// 板内居中房间面板：设备角色在设备行展开菜单，不另开页面。
struct CoScoringBoardPanel: View {
    @ObservedObject var board: CoScoringActiveBoard
    let onClose: () -> Void
    let onEnded: () -> Void

    @ObservedObject private var session = CoScoringSession.shared
    @State private var showingDevices = false
    @State private var showEndConfirmation = false
    @State private var showLeaveConfirmation = false
    @State private var ending = false
    @State private var leaving = false
    @State private var endFailed = false
    @State private var pendingRole: CoScoringWriterChange?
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
        let panelContent = VStack(spacing: 10) {
            if showingDevices { devicesContent } else { rootContent }
            if let toast {
                Text(toast)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.syncDialogStatusSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .padding(.horizontal, Theme.padding)
        .padding(.bottom, Theme.Inset.control)

        return GeometryReader { proxy in
            let insets = CoScoringBoardView.windowSafeInsets
            let compact = proxy.size.height < 430
            let top = max(12, insets.top + 8)
            let bottom = max(12, insets.bottom + 8)
            let availableHeight = max(0, proxy.size.height - top - bottom)
            let heightLimit = min(availableHeight, 480)
            ZStack {
                Color.black.opacity(0.48)
                    .ignoresSafeArea()
                    .onTapGesture { if !ending { onClose() } }

                VStack(spacing: 0) {
                    titleBar(compact: compact)
                    ViewThatFits(in: .vertical) {
                        panelContent.fixedSize(horizontal: false, vertical: true)
                        ScrollView(showsIndicators: false) { panelContent }
                    }
                    if !compact, !showingDevices, isHost, !ended {
                        Divider().overlay(Color.white.opacity(0.12))
                        endAction
                            .padding(.bottom, Theme.Inset.small)
                    }
                }
                .frame(maxWidth: 400)
                .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .frame(maxHeight: heightLimit)
                .padding(.horizontal, Theme.Inset.block)
                .padding(.top, top)
                .padding(.bottom, bottom)
            }
            .ignoresSafeArea()
        }
        .id(showingDevices)
        .onChange(of: ended) { _, ended in
            if ended { showingDevices = false }
        }
        .allowsHitTesting(!showLeaveConfirmation)
        .accessibilityHidden(showLeaveConfirmation)
        .overlay {
            if showLeaveConfirmation {
                leaveConfirmationDialog
                    .transition(.opacity)
            }
        }
        .coScoringWriterAlert(pending: $pendingRole) { change in
            applyPermission(targetSeatId: change.targetSeatId, writeAllowed: true,
                            currentWriterSeatId: change.currentWriterSeatId)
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
            if showingDevices {
                Button {
                    guard !ending else { return }
                    showingDevices = false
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
            if compact, !showingDevices, isHost, !ended {
                Button {
                    showEndConfirmation = true
                } label: {
                    Text(NSLocalizedString("scoring_room_end", value: "结束房间", comment: ""))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ending ? Theme.syncDialogStatusSecondary : Theme.CoScoring.destructive)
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
        .padding(Theme.spacing)
    }

    private var pageTitle: String {
        if showingDevices { return NSLocalizedString("scoring_room_devices", value: "房间设备", comment: "") }
        if !session.isActive { return NSLocalizedString("scoring_room_closed_title", value: "房间已结束", comment: "") }
        if isHost { return NSLocalizedString("scoring_room_title", value: "计分房间", comment: "") }
        return session.canWrite
            ? NSLocalizedString("scoring_room_role_guest", value: "一起计分", comment: "")
            : NSLocalizedString("scoring_room_role_display", value: "只看比分", comment: "")
    }

    // MARK: 内容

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
                    .foregroundStyle(Theme.CoScoring.destructive)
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
                        .foregroundStyle(Theme.CoScoring.destructive)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .overlay(Capsule().strokeBorder(Theme.CoScoring.destructive, lineWidth: 1))
                .disabled(leaving)
                .accessibilityIdentifier("co_score_panel_leave")
            }
        }
    }

    private var devicesSummary: some View {
        VStack(spacing: 0) {
            Button {
                showingDevices = true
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
                .padding(.horizontal, Theme.Inset.control)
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
            Text(device.roomRoleLabel)
                .font(.system(size: 12))
                .foregroundStyle(Theme.syncDialogStatusSecondary)
        }
        .padding(.horizontal, Theme.Inset.control)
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
        CoScoreDevice.displayRows(devices, fallbackHostName:
            NSLocalizedString("scoring_room_local_device", value: "本机", comment: ""))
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
                        .fill(device.connected ? Theme.CoScoring.connected : Theme.syncDialogStatusSecondary)
                        .frame(width: 6, height: 6)
                    Text(device.roomConnectionLabel)
                        .font(.system(size: 11))
                        .foregroundStyle(device.connected ? Theme.CoScoring.connected : Theme.syncDialogStatusSecondary)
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
                CoScoringDeviceRoleMenu(device: device, onChoose: { writeAllowed in
                    choose(device, writeAllowed: writeAllowed)
                }) {
                    HStack(spacing: 3) {
                        Text(device.roomRoleLabel)
                            .font(.system(size: 12))
                            .foregroundStyle(permissionBusy ? Theme.syncDialogStatusSecondary : .white)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.syncDialogStatusSecondary)
                    }
                    .frame(minHeight: 32)
                }
                .disabled(permissionBusy)
                .accessibilityIdentifier("co_score_device_role")
            } else {
                Text(device.roomRoleLabel)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.syncDialogStatusSecondary)
            }
        }
        .frame(minHeight: 55)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("co_score_full_device_" + device.role.rawValue)
    }

    private var endAction: some View {
        Button {
            showEndConfirmation = true
        } label: {
            Text(NSLocalizedString("scoring_room_end", value: "结束房间", comment: ""))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ending ? Theme.syncDialogStatusSecondary : Theme.CoScoring.destructive)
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
        guard !permissionBusy, session.canManageDeviceRoles else { return }
        CoScoringWriterChange.request(
            devices: displayDevices, seatId: device.seatId, writeAllowed: writeAllowed,
            apply: applyPermission, confirm: { pendingRole = $0 }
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
        ) {
            showToast(writeAllowed
                ? NSLocalizedString("scoring_room_permission_granted", value: "已允许协作设备计分", comment: "")
                : NSLocalizedString("scoring_room_permission_revoked", value: "已改为只读", comment: ""))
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
            switch await CoScoringShareSupport.shareInvite(using: session) {
            case .invalidCode:
                showToast(NSLocalizedString("scoring_room_code_refresh_failed", value: "房间码刷新失败，请稍后重试", comment: ""))
            case .unavailable:
                showToast(NSLocalizedString(
                    "scoring_room_share_unavailable",
                    value: "系统分享不可用，请改为复制房间码",
                    comment: ""
                ))
            case .noCode, .presented:
                break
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
        case .connected: return Theme.CoScoring.connected
        case .connecting, .reconnecting: return Theme.CoScoring.pending
        case .disconnected: return Theme.syncDialogStatusSecondary
        }
    }
}
