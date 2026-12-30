import SwiftUI

/// 弹窗本地持有草稿，远端分数更新不会覆盖正在输入的姓名或分数。
struct MultiScorePlayerEditor: View {
    let font: ScoreboardFont
    let useCardPlayerLabel: Bool
    let onCancel: () -> Void
    let onSave: (MultiPlayerItem) -> Void
    @State private var draft: MultiPlayerItem

    init(
        player: MultiPlayerItem,
        font: ScoreboardFont,
        useCardPlayerLabel: Bool = false,
        onCancel: @escaping () -> Void,
        onSave: @escaping (MultiPlayerItem) -> Void
    ) {
        self.font = font
        self.useCardPlayerLabel = useCardPlayerLabel
        self.onCancel = onCancel
        self.onSave = onSave
        _draft = State(initialValue: player)
    }

    var body: some View {
        GeometryReader { proxy in
            let dialogWidth = Theme.dialogWidth(
                availableWidth: proxy.size.width,
                phonePreferredWidth: 320,
                padPreferredWidth: 420
            )

            ZStack {
                Theme.scoreboardDialogScrim
                    .ignoresSafeArea()
                    .onTapGesture { onCancel() }

                VStack(spacing: 16) {
                    Text(NSLocalizedString("multi_score_edit_title", value: "编辑玩家", comment: ""))
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.scoreboardDialogTextPrimary)

                    ScoreboardNameEditorField(
                        placeholder: NSLocalizedString("multi_score_rename_placeholder", value: "玩家名称", comment: ""),
                        text: $draft.name,
                        nameType: .player,
                        scoreboardFont: font,
                        useCardPlayerLabel: useCardPlayerLabel,
                        onSubmit: { onSave(draft) },
                        accessibilityIdentifier: "multi_score_player_name_editor"
                    )

                    VStack(spacing: 8) {
                        Text(NSLocalizedString("multi_score_edit_score_label", value: "分数", comment: ""))
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.scoreboardDialogTextSecondary)

                        HStack(spacing: 12) {
                            playerEditAdjustButton(systemName: "minus") {
                                draft.score = MultiScoreRules.adjustedScore(draft.score, delta: -1)
                            }
                            Text("\(draft.score)")
                                .font(font.swiftUIFont(size: 30))
                                .fontWeight(.bold)
                                .foregroundStyle(.white)
                                .monospacedDigit()
                                .frame(maxWidth: .infinity)
                            playerEditAdjustButton(systemName: "plus") {
                                draft.score = MultiScoreRules.adjustedScore(draft.score, delta: 1)
                            }
                        }
                    }

                    HStack(spacing: 12) {
                        Button {
                            onCancel()
                        } label: {
                            Text(NSLocalizedString("cancel", value: "取消", comment: ""))
                                .font(SetupDialogActionMetrics.cancelFont)
                                .foregroundStyle(Theme.scoreboardDialogTextSecondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: SetupDialogActionMetrics.height)
                                .background(Capsule().fill(Theme.scoreboardDialogControl))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            onSave(draft)
                        } label: {
                            Text(NSLocalizedString("confirm", value: "确定", comment: ""))
                                .font(SetupDialogActionMetrics.confirmFont)
                                .foregroundStyle(Theme.textOnPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: SetupDialogActionMetrics.height)
                                .background(Capsule().fill(Theme.primary))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(Theme.lg)
                .frame(width: dialogWidth)
                .background(
                    RoundedRectangle(cornerRadius: Theme.dialogCornerRadius, style: .continuous)
                        .fill(Theme.scoreboardDialogSurface)
                )
            }
        }
    }

    private func playerEditAdjustButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button {
            VibrationManager.shared.vibrateLight()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 56, height: 44)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.scoreboardDialogControl))
        }
        .buttonStyle(.plain)
    }
}
