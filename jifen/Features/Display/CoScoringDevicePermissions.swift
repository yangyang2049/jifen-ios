import SwiftUI

extension CoScoreDevice {
    /// 空名单只补展示行，不修改真实设备或权限。
    static func displayRows(_ devices: [Self], fallbackHostName: @autoclosure () -> String) -> [Self] {
        guard devices.isEmpty else { return devices }
        return [Self(role: .host, name: fallbackHostName(), connected: true, writeAllowed: true, seatId: nil)]
    }

    var roomConnectionLabel: String {
        connected
            ? NSLocalizedString("scoring_room_connected", value: "已连接", comment: "")
            : NSLocalizedString("scoring_room_offline", value: "离线", comment: "")
    }

    var roomRoleLabel: String {
        if isHost { return NSLocalizedString("scoring_room_role_host", value: "房主", comment: "") }
        return isGuest && writeAllowed
            ? NSLocalizedString("scoring_room_role_guest", value: "一起计分", comment: "")
            : NSLocalizedString("scoring_room_role_display", value: "只看比分", comment: "")
    }
}

/// 切换时保留两台设备的座位和名称。直接授权、降权和无操作仍由协议层判定。
struct CoScoringWriterChange: Equatable {
    let targetSeatId: String
    let currentWriterSeatId: String
    let targetName: String
    let currentWriterName: String

    static func request(
        devices: [CoScoreDevice], seatId: String?, writeAllowed: Bool,
        apply: (String, Bool, String?) -> Void, confirm: (Self) -> Void
    ) {
        switch CoScorePermissionDecision.decide(devices: devices, targetSeatId: seatId, writeAllowed: writeAllowed) {
        case .noRequest:
            return
        case .apply(let target, let writer):
            apply(target, writeAllowed, writer)
        case .confirm(let target, let writer, let targetName, let writerName):
            confirm(Self(targetSeatId: target, currentWriterSeatId: writer,
                         targetName: targetName, currentWriterName: writerName))
        }
    }

    var message: String { Self.message(from: currentWriterName, to: targetName) }

    static func message(from current: String, to target: String) -> String {
        String.localizedStringWithFormat(
            NSLocalizedString(
                "scoring_room_replace_message",
                value: "同一时间只有一台设备能一起计分。%@ 正在计分；切换到 %@ 后，原设备会保留在房间内只看比分。",
                comment: ""
            ),
            current, target
        )
    }
}

extension CoScoringSession {
    var canManageDeviceRoles: Bool {
        isHost && connectionState == .connected && joined && !isEnding
    }

    /// 房间页和板内设备列表各自持有忙碌状态，确认后再次检查房间可写性。
    func applyDeviceRole(
        targetSeatId: String, writeAllowed: Bool, currentWriterSeatId: String?,
        busy: Binding<Bool>, onSuccess: @escaping () -> Void = {}
    ) {
        guard !busy.wrappedValue, canManageDeviceRoles else { return }
        busy.wrappedValue = true
        setDeviceWriteAllowed(
            targetSeatId: targetSeatId, writeAllowed: writeAllowed, currentWriterSeatId: currentWriterSeatId
        ) { success in
            busy.wrappedValue = false
            if success { onSuccess() }
        }
    }
}

extension View {
    func coScoringWriterAlert(
        pending: Binding<CoScoringWriterChange?>,
        confirm: @escaping (CoScoringWriterChange) -> Void
    ) -> some View {
        coScoringWriterAlert(
            isPresented: Binding(
                get: { pending.wrappedValue != nil },
                set: { if !$0 { pending.wrappedValue = nil } }
            ),
            message: pending.wrappedValue?.message ?? ""
        ) {
            guard let change = pending.wrappedValue else { return }
            pending.wrappedValue = nil
            confirm(change)
        }
    }

    func coScoringWriterAlert(
        isPresented: Binding<Bool>, message: String, confirm: @escaping () -> Void
    ) -> some View {
        alert(
            NSLocalizedString("scoring_room_replace_title", value: "切换协作设备？", comment: ""),
            isPresented: isPresented
        ) {
            Button(NSLocalizedString("cancel", value: "取消", comment: ""), role: .cancel) {
                isPresented.wrappedValue = false
            }
            Button(NSLocalizedString("scoring_room_replace_confirm", value: "切换设备", comment: ""), action: confirm)
        } message: {
            Text(message)
        }
    }
}
