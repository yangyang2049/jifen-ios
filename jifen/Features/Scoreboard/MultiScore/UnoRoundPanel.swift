import ScoreCore
import SwiftUI

/// 预览、房间提交和本地记分都使用本次输入的同一份分值。
struct UnoRoundDraft: Equatable {
    var winnerIndex: Int
    var numberText = ""
    var action20 = 0
    var wild40 = 0
    var wild50 = 0

    var number: Int {
        Int(numberText).map { max(0, min(9999, $0)) } ?? 0
    }

    var total: Int {
        UnoRoundScore.total(number: number, action20: action20, wild40: wild40, wild50: wild50)
    }
}

struct UnoRoundPanel: View {
    let players: [MultiPlayerItem]
    let safeArea: EdgeInsets
    let onCancel: () -> Void
    let onConfirm: (UnoRoundDraft) -> Void
    @State private var draft: UnoRoundDraft
    @FocusState private var numberFieldFocused: Bool

    init(
        players: [MultiPlayerItem],
        initialWinner: Int,
        safeArea: EdgeInsets,
        onCancel: @escaping () -> Void,
        onConfirm: @escaping (UnoRoundDraft) -> Void
    ) {
        self.players = players
        self.safeArea = safeArea
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        _draft = State(initialValue: UnoRoundDraft(winnerIndex: initialWinner))
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture { onCancel() }

            VStack(spacing: 0) {
                Spacer(minLength: 12)
                VStack(alignment: .leading, spacing: 14) {
                    Capsule()
                        .fill(Color.white.opacity(0.32))
                        .frame(width: 44, height: 5)
                        .frame(maxWidth: .infinity)

                    HStack {
                        Text(NSLocalizedString("uno_round_sheet_title", value: "UNO 结算", comment: ""))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                        Spacer()
                        Text(String(
                            format: NSLocalizedString("uno_round_total_format", value: "本局 %d 分", comment: ""),
                            draft.total
                        ))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Theme.primary)
                    }

                    HStack(alignment: .top, spacing: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(NSLocalizedString("uno_round_winner", value: "本局赢家", comment: ""))
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.scoreboardDialogTextSecondary)

                            LazyVGrid(
                                columns: [GridItem(.flexible()), GridItem(.flexible())],
                                spacing: 8
                            ) {
                                ForEach(Array(players.enumerated()), id: \.element.id) { index, player in
                                    Button {
                                        draft.winnerIndex = index
                                        VibrationManager.shared.vibrateLight()
                                    } label: {
                                        Text(player.name)
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.7)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: ScoreboardConstants.minimumTouchTarget)
                                            .background(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .fill(draft.winnerIndex == index ? Theme.primary : Theme.scoreboardDialogControl)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)

                        Divider().overlay(Color.white.opacity(0.12))

                        VStack(spacing: 10) {
                            HStack {
                                Text(NSLocalizedString("uno_number_total", value: "数字牌合计", comment: ""))
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                                Spacer()
                                TextField("0", text: $draft.numberText)
                                    .keyboardType(.numberPad)
                                    .focused($numberFieldFocused)
                                    .onChange(of: draft.numberText) { _, value in
                                        draft.numberText = normalizedDecimalDigits(value, limit: 4)
                                    }
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 100)
                                    .padding(.horizontal, Theme.Inset.control)
                                    .frame(height: 38)
                                    .background(Theme.scoreboardDialogControl)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .toolbar {
                                        ToolbarItemGroup(placement: .keyboard) {
                                            Spacer()
                                            Button(NSLocalizedString("done", value: "完成", comment: "")) {
                                                numberFieldFocused = false
                                            }
                                        }
                                    }
                            }

                            unoCountStepper(
                                title: NSLocalizedString("uno_action_20_count", value: "20 分功能牌张数", comment: ""),
                                hint: NSLocalizedString("uno_action_20_hint", value: "+2 / 跳过 / 反转 x20", comment: ""),
                                value: $draft.action20
                            )
                            unoCountStepper(
                                title: NSLocalizedString("uno_wild_40_count", value: "40 分万能牌张数", comment: ""),
                                hint: NSLocalizedString("uno_wild_40_hint", value: "洗手牌 / 自定义万能牌 x40", comment: ""),
                                value: $draft.wild40
                            )
                            unoCountStepper(
                                title: NSLocalizedString("uno_wild_50_count", value: "50 分万能牌张数", comment: ""),
                                hint: NSLocalizedString("uno_wild_50_hint", value: "万能牌 / +4 x50", comment: ""),
                                value: $draft.wild50
                            )
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }

                    HStack(spacing: 12) {
                        Button {
                            numberFieldFocused = false
                            onCancel()
                        } label: {
                            Text(NSLocalizedString("cancel", value: "取消", comment: ""))
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.scoreboardDialogTextSecondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(Theme.scoreboardDialogControl)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            numberFieldFocused = false
                            onConfirm(draft)
                        } label: {
                            Text(NSLocalizedString("uno_confirm_round", value: "确认记分", comment: ""))
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.textOnPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(Theme.primary)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(Theme.Inset.large)
                .frame(maxWidth: 900)
                .background(Theme.scoreboardDialogSurface)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .padding(.leading, max(Theme.padding, safeArea.leading))
                .padding(.trailing, max(Theme.padding, safeArea.trailing))
                .padding(.bottom, max(Theme.padding, safeArea.bottom))
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func unoCountStepper(title: String, hint: String, value: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                    Text(hint)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.scoreboardDialogTextSecondary)
                }
                Spacer()
                HStack(spacing: 0) {
                    Button {
                        guard value.wrappedValue > 0 else { return }
                        VibrationManager.shared.vibrateLight()
                        value.wrappedValue -= 1
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)

                    Text("\(value.wrappedValue)")
                        .font(.system(size: 16, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                        .frame(minWidth: 32, alignment: .center)

                    Button {
                        guard value.wrappedValue < 20 else { return }
                        VibrationManager.shared.vibrateLight()
                        value.wrappedValue += 1
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                }
                .background(Theme.scoreboardDialogControl)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }
}

struct UnoTargetBadge: View {
    let targetScore: Int
    let gameNumber: Int
    let typography: ScoreboardTypographyPreference

    var body: some View {
        GeometryReader { proxy in
            let targetText = String(
                format: NSLocalizedString("uno_target_badge", value: "目标 %d", comment: ""),
                targetScore
            )
            let badgeText = String(
                format: NSLocalizedString("uno_series_round_format", value: "第 %d 局", comment: ""),
                gameNumber
            ) + " · " + targetText
            let secondarySize = ScoreboardTypographyResolver.resolve(
                ScoreboardTypographyLayoutContext(
                    profile: .uno,
                    containerSize: CGSize(width: min(proxy.size.width * 0.5, 320), height: max(80, proxy.size.height * 0.22)),
                    nameText: "",
                    scoreText: "",
                    secondaryText: badgeText,
                    preference: typography,
                    horizontalPadding: 20,
                    isLargeScreen: Theme.usesPadLayout
                )
            ).secondaryFontSize
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    HStack(spacing: 6) {
                        Text("🎴")
                            .font(.system(size: max(13, secondarySize * 0.45)))
                        Text(badgeText)
                            .font(typography.font.swiftUIFont(
                                size: max(13, secondarySize * 0.45),
                                weight: .medium
                            ))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, Theme.Inset.field)
                    .padding(.vertical, Theme.sm)
                    .background(Capsule().fill(Theme.Chrome.badge))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("uno_target_badge")
                    Spacer()
                }
                .frame(height: ScoreboardConstants.buttonSize)
                .padding(.bottom, ScoreboardConstants.buttonPadding)
            }
        }
        .allowsHitTesting(false)
    }
}
