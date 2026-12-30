import ScoreCore
import SwiftUI

/// Matches Android and HarmonyOS: one pause entry, with both kinds and both sides.
struct TableTennisPauseDialog: View {
    let leftName: String
    let rightName: String
    let regularUsedLeft: Bool
    let regularUsedRight: Bool
    let onClose: () -> Void
    let onSelect: (MatchSide, PingPongAdministrativeActionType) -> Void

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Theme.scoreboardDialogScrim.ignoresSafeArea()
                    .onTapGesture(perform: onClose)

                VStack(spacing: 12) {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: 44, height: 44)
                        Text(NSLocalizedString("timeout", value: "暂停", comment: ""))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                            .frame(maxWidth: .infinity)
                        ScoreboardDialogCloseButton(
                            action: onClose,
                            accessibilityIdentifier: "pingpong_pause_close"
                        )
                    }
                    HStack(spacing: 12) {
                        choice(.timeout, side: .left, name: leftName, used: regularUsedLeft)
                        choice(.timeout, side: .right, name: rightName, used: regularUsedRight)
                    }
                    Divider().overlay(Color.white.opacity(0.13))
                    HStack(spacing: 12) {
                        choice(.medicalTimeout, side: .left, name: leftName, used: false)
                        choice(.medicalTimeout, side: .right, name: rightName, used: false)
                    }
                }
                .padding(Theme.padding)
                .frame(width: Theme.dialogWidth(
                    availableWidth: proxy.size.width,
                    phonePreferredWidth: 360,
                    padPreferredWidth: 360
                ))
                .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 20))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("pingpong_pause_dialog")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func choice(
        _ type: PingPongAdministrativeActionType,
        side: MatchSide,
        name: String,
        used: Bool
    ) -> some View {
        let regular = type == .timeout
        let title = regular
            ? NSLocalizedString("timeout", value: "暂停", comment: "")
            : NSLocalizedString("medical_timeout", value: "医疗暂停", comment: "")
        let color = regular ? Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255) : .white
        return Button { onSelect(side, type) } label: {
            VStack(spacing: 0) {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .frame(height: 26)
                    .background(color.opacity(regular ? 0.75 : 0.42))
                Text(name)
                    .font(.system(size: 16, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, Theme.sm)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .background(color.opacity(regular ? 0.45 : 0.26))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(used)
        .opacity(used ? 0.38 : 1)
        .accessibilityLabel("\(name) · \(title)")
        .accessibilityIdentifier("pingpong_pause_\(regular ? "regular" : "medical")_\(side == .left ? "left" : "right")")
    }
}
