//
//  DualTimerSetupView.swift
//  jifen
//
//  Setup dialog aligned to Harmony BoardTimerSettingsView for Go/Xiangqi/Chess.
//

import SwiftUI

struct DualTimerSetupView: View {
    let gameType: GameType
    let emoji: String
    var initialConfig: BoardTimerConfig? = nil
    var onConfirm: (BoardTimerConfig) -> Void
    var onCancel: (() -> Void)? = nil

    @State private var draftConfig: BoardTimerConfig

    init(
        gameType: GameType,
        emoji: String,
        initialConfig: BoardTimerConfig? = nil,
        onConfirm: @escaping (BoardTimerConfig) -> Void,
        onCancel: (() -> Void)? = nil
    ) {
        self.gameType = gameType
        self.emoji = emoji
        self.initialConfig = initialConfig
        self.onConfirm = onConfirm
        self.onCancel = onCancel

        var resolved = initialConfig ?? BoardTimerConfig.default(for: gameType)
        resolved.normalize()
        _draftConfig = State(initialValue: resolved)
    }

    private var title: String {
        gameType.displayName
    }

    private var availableModes: [BoardTimeMode] {
        BoardTimerConfig.availableModes(for: gameType)
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: true) {
                VStack(spacing: SetupTokens.fieldInset) {
                    modeSegment
                    mainTimeSection

                    switch draftConfig.timeMode {
                    case .increment:
                        incrementSection
                    case .byoyomi:
                        byoyomiSection
                    case .delay:
                        delaySection
                    case .countdown:
                        EmptyView()
                    }

                    feedbackSection
                }
                .padding(.horizontal, Theme.padding)
                .padding(.top, SetupTokens.fieldInset)
                .padding(.bottom, SetupTokens.iconColumn)
            }
            .background(Theme.homeDialogBackground)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(SetupTokens.systemHeadline)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(SetupTokens.titleFit)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .cancellationAction) {
                    ModalCloseButton {
                        onCancel?()
                    }
                    .foregroundStyle(Theme.textPrimary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(NSLocalizedString("start_game", value: "开始", comment: "Start game")) {
                        draftConfig.normalize()
                        onConfirm(draftConfig)
                    }
                }
            }
        }
        .background(Theme.homeDialogBackground)
    }

    private var modeSegment: some View {
        Picker("", selection: Binding(
            get: { draftConfig.timeMode },
            set: { draftConfig.applyTimeMode($0) }
        )) {
            ForEach(availableModes) { mode in
                Text(mode.localizedTitle).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .frame(height: SetupTokens.compactControl)
    }

    private var mainTimeSection: some View {
        VStack(alignment: .leading, spacing: Theme.sm) {
            Text(NSLocalizedString("dual_timer_main_time", value: "主时间", comment: ""))
                .settingsLabelStyle()

            HStack(spacing: Theme.sm) {
                numericField(
                    value: Binding(
                        get: { draftConfig.mainMinutes },
                        set: {
                            draftConfig.mainMinutes = max(0, $0)
                            clampMainTime()
                        }
                    ),
                    suffix: NSLocalizedString("minutes", value: "分钟", comment: "")
                )

                numericField(
                    value: Binding(
                        get: { draftConfig.mainSeconds },
                        set: {
                            draftConfig.mainSeconds = min(59, max(0, $0))
                            clampMainTime()
                        }
                    ),
                    suffix: NSLocalizedString("seconds_short", value: "秒", comment: "")
                )
            }
        }
    }

    private var byoyomiSection: some View {
        VStack(alignment: .leading, spacing: Theme.sm) {
            Text(NSLocalizedString("timer_byoyomi", value: "读秒", comment: "Byoyomi"))
                .settingsLabelStyle()

            HStack(spacing: Theme.sm) {
                numericField(
                    value: Binding(
                        get: { draftConfig.byoyomiSeconds },
                        set: { draftConfig.byoyomiSeconds = max(0, $0) }
                    ),
                    suffix: NSLocalizedString("timer_byoyomi_seconds_per_period", value: "秒/次", comment: "Byoyomi seconds per period")
                )

                numericField(
                    value: Binding(
                        get: { draftConfig.byoyomiPeriods },
                        set: { draftConfig.byoyomiPeriods = max(0, $0) }
                    ),
                    suffix: NSLocalizedString("timer_byoyomi_periods", value: "次", comment: "Byoyomi periods")
                )
            }
        }
    }

    private var incrementSection: some View {
        VStack(alignment: .leading, spacing: Theme.sm) {
            Text(NSLocalizedString("timer_increment", value: "加秒", comment: "Increment"))
                .settingsLabelStyle()

            numericField(
                value: Binding(
                    get: { draftConfig.incrementSeconds },
                    set: { draftConfig.incrementSeconds = max(0, $0) }
                ),
                suffix: NSLocalizedString("timer_increment_per_move", value: "秒/步", comment: "Increment per move")
            )
        }
    }

    private var delaySection: some View {
        VStack(alignment: .leading, spacing: Theme.sm) {
            Text(NSLocalizedString("timer_mode_delay", value: "延迟", comment: "Delay"))
                .settingsLabelStyle()

            numericField(
                value: Binding(
                    get: { draftConfig.delaySeconds },
                    set: { draftConfig.delaySeconds = max(0, $0) }
                ),
                suffix: NSLocalizedString("timer_seconds_delay", value: "秒延迟", comment: "Seconds delay")
            )
        }
    }

    private var feedbackSection: some View {
        VStack(spacing: Theme.spacing) {
            feedbackToggle(
                title: NSLocalizedString("timer_voice_announcement", value: "语音播报", comment: ""),
                value: Binding(
                    get: { draftConfig.voiceEnabled },
                    set: { draftConfig.voiceEnabled = $0 }
                )
            )

            feedbackToggle(
                title: NSLocalizedString("timer_vibration_feedback", value: "震动反馈", comment: ""),
                value: Binding(
                    get: { draftConfig.vibrationEnabled },
                    set: { draftConfig.vibrationEnabled = $0 }
                )
            )
        }
    }

    private func feedbackToggle(title: String, value: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .setupFieldLabel()
            Spacer()
            Toggle(title, isOn: value)
                .labelsHidden()
                .tint(Theme.primary)
                .fixedSize()
                .trailingSwitchClearance()
        }
    }

    private func numericField(value: Binding<Int>, suffix: String) -> some View {
        ZStack(alignment: .bottomTrailing) {
            TextField(
                "0",
                value: value,
                format: .number
            )
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .font(SetupTokens.timerValue)
            .foregroundColor(Theme.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: SetupDialogHeaderMetrics.height)
            .background(Theme.dialogControlBackground)
            .clipShape(RoundedRectangle(cornerRadius: SetupTokens.choiceRadius, style: .continuous))

            Text(suffix)
                .font(SetupTokens.smallUnit)
                .foregroundColor(Theme.textSecondary)
                .padding(.trailing, Theme.sm)
                .padding(.bottom, SetupTokens.small)
        }
        .frame(maxWidth: .infinity)
    }

    private func clampMainTime() {
        if draftConfig.mainMinutes == 0 && draftConfig.mainSeconds < BoardTimerConfig.minMainTimeSeconds {
            draftConfig.mainSeconds = BoardTimerConfig.minMainTimeSeconds
        }
    }
}

#Preview {
    DualTimerSetupView(
        gameType: .xiangqi,
        emoji: "🐘",
        initialConfig: BoardTimerConfig.default(for: .xiangqi),
        onConfirm: { _ in }
    )
}
