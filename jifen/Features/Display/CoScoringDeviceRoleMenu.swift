import SwiftUI

/// 房间页与计分板共用原生菜单。选中项始终来自设备名单，切换与确认由房间处理。
struct CoScoringDeviceRoleMenu<Label: View>: View {
    let device: CoScoreDevice
    let onChoose: (Bool) -> Void
    @ViewBuilder var label: () -> Label

    var body: some View {
        Menu {
            Section {
                option(writeAllowed: false)
                option(writeAllowed: true)
            } header: {
                Text(device.displayName)
            }
        } label: {
            label().contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String.localizedStringWithFormat(
            NSLocalizedString("scoring_room_device_role_accessibility", comment: ""), device.displayName))
        .accessibilityValue(title(writeAllowed: device.writeAllowed))
        .accessibilityHint(Text("scoring_room_device_role_hint"))
    }

    private func title(writeAllowed: Bool) -> String {
        writeAllowed
            ? NSLocalizedString("scoring_room_role_guest", comment: "")
            : NSLocalizedString("scoring_room_role_display", comment: "")
    }

    private func option(writeAllowed: Bool) -> some View {
        let selected = device.writeAllowed == writeAllowed
        return Button {
            onChoose(writeAllowed)
        } label: {
            Text(title(writeAllowed: writeAllowed))
            if writeAllowed {
                Text(device.writeAllowed ? "scoring_room_slot_busy" : "scoring_room_scoring_hint")
            } else {
                Text("scoring_room_readonly_hint")
            }
            if selected { Image(systemName: "checkmark") }
        }
        .disabled(selected)
        .accessibilityIdentifier(writeAllowed ? "co_score_role_guest" : "co_score_role_display")
    }
}
