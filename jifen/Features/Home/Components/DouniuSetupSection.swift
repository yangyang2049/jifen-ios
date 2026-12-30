import SwiftUI

struct DouniuSetupSection: View {
    @Binding var draft: SportsSetupDraft
    @State private var nameIndex: Int?
    private var mode: DouniuMode { DouniuRules.normalizeMode(draft.douniuMode) }

    var body: some View {
        VStack(spacing: Theme.md) {
            Picker(NSLocalizedString("douniu_rule_title", comment: ""), selection: Binding(
                get: { mode },
                set: { draft.selectDouniuMode($0) }
            )) {
                Text(NSLocalizedString("douniu_mode_duel", comment: "")).tag(DouniuMode.duel)
                Text(NSLocalizedString("douniu_mode_wheel", comment: "")).tag(DouniuMode.wheel)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if mode == .duel {
                HStack(spacing: Theme.sm) {
                    nameField(0)
                    Text(NSLocalizedString("vs_separator", comment: ""))
                        .font(SetupTokens.selectedChoice)
                        .foregroundStyle(Theme.textSecondary)
                    nameField(1)
                }
            } else {
                VStack(spacing: Theme.sm) {
                    ForEach(0..<3) { index in nameField(index) }
                    if draft.douniuWheelPlayerCount == 4 {
                        HStack(spacing: Theme.sm) {
                            nameField(3)
                            Button {
                                draft.douniuWheelPlayerCount = 3
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(Theme.destructiveText)
                                    .frame(width: SetupDialogFieldMetrics.numberSize, height: SetupDialogFieldMetrics.numberSize)
                                    .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: Theme.sm))
                            }
                            .accessibilityLabel(NSLocalizedString("delete", comment: ""))
                            .accessibilityIdentifier("douniu_remove_fourth")
                        }
                    } else {
                        Button {
                            draft.douniuWheelPlayerCount = 4
                        } label: {
                            Label(NSLocalizedString("douniu_add_fourth_player", comment: ""), systemImage: "plus")
                                .font(SetupTokens.label)
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.horizontal, Theme.md)
                                .frame(height: SetupDialogFieldMetrics.numberSize)
                                .background(Theme.dialogControlBackground, in: Capsule())
                        }
                        .accessibilityIdentifier("douniu_add_fourth")
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .playerNamePicker(index: $nameIndex, field: nameBinding)
    }

    private func nameField(_ index: Int) -> some View {
        InlineCommonNameTextField(
            placeholder: DouniuSession.defaultName(forSeatIndex: index),
            text: nameBinding(index),
            onChevronTap: { nameIndex = index },
            leadingLabel: mode == .wheel ? String(index + 1) : nil
        )
        .accessibilityIdentifier("douniu_setup_name_\(index + 1)")
    }

    private func nameBinding(_ index: Int) -> Binding<String> {
        switch index {
        case 0: return $draft.team1Name
        case 1: return $draft.team2Name
        case 2: return $draft.team3Name
        default: return $draft.douniuFourthName
        }
    }
}
