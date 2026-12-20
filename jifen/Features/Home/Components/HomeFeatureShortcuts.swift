import SwiftUI

/// 首页标题栏下方的两个并列入口，1:1 对齐 Android HomeFeatureShortcuts：
/// 系统投屏 / 计分房间，同尺寸、同图标位、同状态点与配色。
struct HomeFeatureShortcuts: View {
    var onCast: () -> Void
    var onRooms: () -> Void

    @ObservedObject private var externalDisplay = ExternalDisplayCoordinator.shared
    @ObservedObject private var cloudSync = CloudSyncSession.shared
    @ObservedObject private var roomSession = CoScoringSession.shared

    private var casting: Bool {
        externalDisplay.status == .dedicated
            || cloudSync.isSharingActive()
            || cloudSync.controller?.state.connectionState == .connected
    }

    private var inRoom: Bool { roomSession.isActive }

    var body: some View {
        HStack(spacing: 8) {
            card(
                label: NSLocalizedString("display_connection_tab_cast", value: "投屏", comment: ""),
                status: casting ? NSLocalizedString("cast_active", value: "投屏中", comment: "") : nil,
                icon: "HomeCastIcon",
                container: casting
                    ? Theme.adaptive(Color(hex: "0055FF"), Color(hex: "0061FF"))
                    : Theme.adaptive(Color(hex: "D3E5FC"), Color(hex: "30496A")),
                foreground: casting
                    ? .white
                    : Theme.adaptive(Color(hex: "204C81"), Color(hex: "CAE0FE")),
                action: onCast
            )
            .accessibilityIdentifier("home_cast_shortcut")

            card(
                label: NSLocalizedString("co_score_home_entry", value: "计分房间", comment: ""),
                status: inRoom ? NSLocalizedString("co_score_home_active", value: "房间中", comment: "") : nil,
                icon: "HomeRoomIcon",
                container: inRoom
                    ? Theme.adaptive(Color(hex: "00D566"), Color(hex: "00E676"))
                    : Theme.adaptive(Color(hex: "D5EEDF"), Color(hex: "2F533E")),
                foreground: inRoom
                    ? Color(hex: "06281A")
                    : Theme.adaptive(Color(hex: "245A3C"), Color(hex: "BDEBD0")),
                action: onRooms
            )
            .accessibilityIdentifier("home_room_shortcut")
        }
        .frame(maxWidth: .infinity)
    }

    private func card(
        label: String,
        status: String?,
        icon: String,
        container: Color,
        foreground: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(icon)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(foreground)
                    .frame(width: 26, height: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(foreground)
                        .lineLimit(2)
                    if let status {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(foreground)
                                .frame(width: 5, height: 5)
                            Text(status)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(foreground)
                                .lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, Theme.sm)
            .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
            .background(container, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
