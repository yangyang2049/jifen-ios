import ScoreCore
import SwiftUI

/// 足球射门训练启动弹层。
/// 三行模式胶囊：点球/任意球、禁区内/禁区外、自由独占一行；选中高亮主色，
/// 下方按所选模式展示帮助文案。无手表入口，对齐鸿蒙 `FootballShootingTrainingLaunchDialog.ets`。
struct FootballShootingSetupDialogView: View {
    var maxDialogHeight: CGFloat = 680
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
        maxDialogHeight: CGFloat = 680,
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
        } content: { _ in
            VStack(alignment: .leading, spacing: Theme.md) {
                ForEach(Self.modeRows, id: \.self) { row in
                    HStack(spacing: 6) {
                        ForEach(row, id: \.self) { option in
                            Button {
                                mode = option
                            } label: {
                                Text(FootballShootingModeDisplay.label(for: option))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(mode == option ? Theme.textOnPrimary : Theme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 40)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10)
                                            .fill(mode == option ? Theme.primary : Theme.dialogControlBackground)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Text(FootballShootingModeDisplay.help(for: mode))
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, Theme.lg)
            .padding(.top, SetupDialogHeaderMetrics.contentTopPadding)
            .padding(.bottom, Theme.md)
        } actions: {
            HStack(spacing: Theme.md) {
                Button(action: { onCancel?() }) {
                    Text(NSLocalizedString("cancel", value: "取消", comment: ""))
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 100, height: 44)
                        .background(Theme.dialogControlBackground, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    onConfirm?(setupResult)
                } label: {
                    Text(NSLocalizedString("start_game", value: "开始", comment: ""))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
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
