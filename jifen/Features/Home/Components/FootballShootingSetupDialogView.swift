import ScoreCore
import SwiftUI

/// 足球射门训练启动弹层。
/// 三行模式胶囊：点球/任意球、禁区内/禁区外、自由独占一行；选中高亮主色，
/// 下方按所选模式展示帮助文案。无手表入口，对齐鸿蒙 `FootballShootingTrainingLaunchDialog.ets`。
struct FootballShootingSetupDialogView: View {
    var maxDialogHeight: CGFloat = SetupTokens.maxHeight
    var initialMode: FootballShootingMode = .penalty
    var onConfirm: ((SportsSetupResult) -> Void)? = nil
    var onCancel: (() -> Void)? = nil

    @State private var mode: FootballShootingMode

    private static let modeRows: [[FootballShootingMode]] = [
        [.penalty, .freeKick],
        [.inside, .outside],
        [.free]
    ]

    init(
        maxDialogHeight: CGFloat = SetupTokens.maxHeight,
        initialMode: FootballShootingMode = .penalty,
        onConfirm: ((SportsSetupResult) -> Void)? = nil,
        onCancel: (() -> Void)? = nil
    ) {
        self.maxDialogHeight = maxDialogHeight
        self.initialMode = initialMode
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        _mode = State(initialValue: initialMode)
    }

    var body: some View {
        AdaptiveSetupDialogLayout(maxHeight: maxDialogHeight) {
            SetupDialogHeaderTitle(
                gameType: .footballShootingTraining,
                title: NSLocalizedString(
                    "tool_football_shooting_training",
                    value: "射门训练",
                    comment: ""
                )
            )
        } content: { maxContentHeight in
            SetupDialogForm(maxHeight: maxContentHeight) {
                VStack(alignment: .leading, spacing: Theme.md) {
                    ForEach(Self.modeRows, id: \.self) { row in
                        HStack(spacing: SetupTokens.small) {
                            ForEach(row, id: \.self) { option in
                                Button {
                                    mode = option
                                } label: {
                                    Text(FootballShootingModeDisplay.label(for: option))
                                        .setupChoiceText(selected: mode == option)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: SetupDialogFieldMetrics.choiceHeight)
                                        .background(
                                            RoundedRectangle(cornerRadius: SetupTokens.choiceRadius)
                                                .fill(mode == option ? Theme.primary : Theme.dialogControlBackground)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Text(FootballShootingModeDisplay.help(for: mode))
                        .setupFieldLabel()
                        .multilineTextAlignment(.leading)
                }
                .padding(.horizontal, Theme.lg)
            }
        } actions: {
            HStack(spacing: Theme.md) {
                Button(action: { onCancel?() }) {
                    Text(NSLocalizedString("cancel", value: "取消", comment: ""))
                        .font(SetupDialogActionMetrics.cancelFont)
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: SetupTokens.cancelWidth, height: SetupDialogActionMetrics.height)
                        .background(Theme.dialogControlBackground, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    onConfirm?(setupResult)
                } label: {
                    Text(NSLocalizedString("start_game", value: "开始", comment: ""))
                        .font(SetupDialogActionMetrics.confirmFont)
                        .foregroundStyle(Theme.textOnPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: SetupDialogActionMetrics.height)
                        .background(Theme.primary)
                }
                .buttonStyle(.plain)
                .clipShape(Capsule())
            }
            .padding(.horizontal, Theme.lg)
            .padding(.top, Theme.sm)
            .padding(.bottom, Theme.md)
        }
    }

    private var setupResult: SportsSetupResult {
        SportsSetupResult(
            team1Name: NSLocalizedString("football_shooting_miss", value: "未进", comment: ""),
            team2Name: NSLocalizedString("football_shooting_made", value: "进球", comment: ""),
            footballShootingTrainingScoringMode: mode.rawValue
        )
    }
}
