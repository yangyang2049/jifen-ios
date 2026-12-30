import SwiftUI

/// 统一结束比赛弹窗，对齐鸿蒙 `shared/MatchEndDialog.ets`。
/// 新板在菜单「结束比赛」处置 `showMatchEndDialog = true`，并用
/// `.matchEndDialog(isPresented:kind:...)` 挂载，在 `onChoice` 里按
/// `MatchEndSession.finalizedRecordForSave` / `pause` / `discard` 处理。
struct MatchEndDialog: View {
    var kind: MatchEndKind = .target
    var hasProgress: Bool = true
    var canPause: Bool = true
    var canDiscard: Bool = true
    var canSaveCompleted: Bool = false
    var message: String? = nil
    var completedRounds: Int? = nil
    /// 目标制带局分项目（羽毛球/乒乓球/网球等）的当前局分，按屏幕左–右顺序传入，对齐鸿蒙 `match_end_sets_hint`。
    var setScoreLeft: Int? = nil
    var setScoreRight: Int? = nil
    var onChoice: (MatchEndChoice) -> Void
    var onClose: () -> Void

    @State private var confirmingDiscard = false
    @State private var busy = false

    private let dialogBackground = Theme.scoreboardDialogSurface
    private let cardBackground = Theme.scoreboardDialogControl
    private let primaryText = Theme.scoreboardDialogTextPrimary
    private let secondaryText = Theme.scoreboardDialogTextSecondary
    private let dangerText = Theme.Chrome.dangerText
    private let dangerBackground = Theme.Chrome.dangerSurface

    private var titleText: String {
        kind == .training
            ? NSLocalizedString("shot_training_finish", value: "结束训练", comment: "")
            : NSLocalizedString("menu_end_game", value: "结束比赛", comment: "")
    }

    private var hintText: String {
        if !hasProgress {
            return NSLocalizedString(
                "match_end_no_progress",
                value: "尚未产生有效计分，结束后不会生成比赛记录。",
                comment: ""
            )
        }
        if let message, !message.isEmpty { return message }
        if kind == .target, let left = setScoreLeft, let right = setScoreRight {
            let format = NSLocalizedString(
                "match_end_sets_hint",
                value: "当前局分 %d–%d，尚未达到完赛条件。",
                comment: ""
            )
            return String(format: format, left, right)
        }
        if kind == .free, let completedRounds, completedRounds > 0 {
            let format = NSLocalizedString(
                "match_end_rounds_hint",
                value: "已完成 %d 轮，可按累计积分结算。",
                comment: ""
            )
            return String(format: format, completedRounds)
        }
        switch kind {
        case .free:
            return NSLocalizedString("match_end_free", value: "可按当前累计积分结算。", comment: "")
        case .round:
            return NSLocalizedString("match_end_round", value: "本轮还有待确认的积分。", comment: "")
        case .series:
            return NSLocalizedString("match_end_series", value: "保留已完成的局，并选择如何结束系列赛。", comment: "")
        case .training:
            return NSLocalizedString("match_end_training", value: "可保存当前训练统计。", comment: "")
        case .referee:
            return NSLocalizedString("match_end_referee", value: "请确认正式终场，或保存当前比赛进度。", comment: "")
        case .target:
            return NSLocalizedString("match_end_target", value: "比赛尚未达到完赛条件。", comment: "")
        }
    }

    private var saveLabel: String {
        switch kind {
        case .target:
            return NSLocalizedString("match_end_save_early", value: "提前结束并保存", comment: "")
        case .round:
            return NSLocalizedString("match_end_round_current", value: "结算本轮并保存", comment: "")
        case .training, .series, .referee:
            return NSLocalizedString("match_end_save_training", value: "结束并保存", comment: "")
        case .free:
            return NSLocalizedString("match_end_save_result", value: "结算并保存", comment: "")
        }
    }

    private func choose(_ choice: MatchEndChoice) {
        guard !busy else { return }
        busy = true
        onClose()
        onChoice(choice)
    }

    private func handleTap(_ choice: MatchEndChoice) {
        if choice == .discard, hasProgress, !confirmingDiscard {
            withAnimation(.easeInOut(duration: 0.15)) { confirmingDiscard = true }
            return
        }
        choose(choice)
    }

    @ViewBuilder
    private var choiceButtons: some View {
        VStack(spacing: 10) {
            if confirmingDiscard {
                actionButton(
                    label: NSLocalizedString("match_end_discard", value: "结束并丢弃", comment: ""),
                    detail: "",
                    choice: .discard,
                    danger: true
                )
            } else if hasProgress {
                if canPause, kind == .target {
                    actionButton(
                        label: NSLocalizedString("match_end_pause", value: "保存进度并退出", comment: ""),
                        detail: NSLocalizedString("match_end_pause_hint", value: "未完成 · 可在记录中续赛", comment: ""),
                        choice: .pause
                    )
                }
                actionButton(
                    label: saveLabel,
                    detail: NSLocalizedString("match_end_final_hint", value: "正式归档，结束后不可续赛", comment: ""),
                    choice: .save
                )
                if canSaveCompleted {
                    actionButton(
                        label: NSLocalizedString("match_end_round_completed", value: "仅保存已完成轮次", comment: ""),
                        detail: "",
                        choice: .saveCompleted
                    )
                }
                if canPause, kind != .target {
                    actionButton(
                        label: NSLocalizedString("match_end_pause", value: "保存进度并退出", comment: ""),
                        detail: NSLocalizedString("match_end_pause_hint", value: "未完成 · 可在记录中续赛", comment: ""),
                        choice: .pause
                    )
                }
                if canDiscard {
                    actionButton(
                        label: NSLocalizedString("match_end_discard", value: "结束并丢弃", comment: ""),
                        detail: "",
                        choice: .discard,
                        danger: true
                    )
                }
            } else {
                actionButton(
                    label: titleText,
                    detail: "",
                    choice: canDiscard ? .discard : .save
                )
            }
        }
    }

    var body: some View {
        ZStack {
            Theme.scoreboardDialogScrim
                .ignoresSafeArea()
                .onTapGesture { /* 背景不关闭，与鸿蒙 autoCancel: false 一致 */ }

            VStack(spacing: 12) {
                ZStack {
                    Text(confirmingDiscard
                         ? NSLocalizedString("match_end_discard", value: "结束并丢弃", comment: "")
                         : titleText)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(primaryText)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, Theme.Inset.matchEndAction)
                    HStack {
                        Spacer()
                        Button {
                            if confirmingDiscard {
                                withAnimation(.easeInOut(duration: 0.15)) { confirmingDiscard = false }
                            } else {
                                onClose()
                            }
                        } label: {
                            Text("×")
                                .font(.system(size: 26))
                                .foregroundStyle(secondaryText)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(NSLocalizedString("match_end_close", value: "关闭结束比赛弹窗", comment: ""))
                        .accessibilityIdentifier("scoreboard_match_end_close")
                    }
                }
                .frame(height: 44)

                Text(confirmingDiscard
                     ? NSLocalizedString("match_end_discard_hint", value: "丢弃本场比分、操作过程及未完成记录？", comment: "")
                     : hintText)
                    .font(.system(size: 14))
                    .foregroundStyle(secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                ViewThatFits(in: .vertical) {
                    VStack(spacing: 10) { choiceButtons }
                    ScrollView(.vertical) {
                        VStack(spacing: 10) { choiceButtons }
                    }
                    .scrollIndicators(.hidden)
                    .frame(maxHeight: 380)
                }
            }
            .padding(Theme.Inset.large)
            .frame(maxWidth: 380)
            .background(dialogBackground)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(.horizontal, Theme.Inset.block)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("scoreboard_match_end_dialog")
        }
        .environment(\.colorScheme, .dark)
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    private func actionButton(
        label: String,
        detail: String,
        choice: MatchEndChoice,
        danger: Bool = false
    ) -> some View {
        Button {
            handleTap(choice)
        } label: {
            VStack(spacing: 3) {
                Text(label)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(danger ? dangerText : primaryText)
                    .multilineTextAlignment(.center)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(secondaryText)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.vertical, Theme.Inset.control)
            .padding(.horizontal, Theme.Inset.control)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(danger ? dangerBackground : cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityIdentifier("scoreboard_match_end_\(choice.rawValue)")
    }
}

/// 全屏遮罩 + 居中弹窗的挂载方式，各板直接调用即可。
extension View {
    /// 统一结束比赛弹窗。`hasProgress` / `canPause` / `canDiscard` 默认按当前视图
    /// 传入值；协作房、手表联动或只读模式请把 `canPause` / `canDiscard` 设为 false
    /// 并传 `kind: .referee` 与 `message: match_end_linked`。
    func matchEndDialog(
        isPresented: Binding<Bool>,
        kind: MatchEndKind,
        hasProgress: Bool,
        canPause: Bool = true,
        canDiscard: Bool = true,
        canSaveCompleted: Bool = false,
        message: String? = nil,
        completedRounds: Int? = nil,
        setScoreLeft: Int? = nil,
        setScoreRight: Int? = nil,
        onChoice: @escaping (MatchEndChoice) -> Void
    ) -> some View {
        modifier(MatchEndDialogModifier(
            isPresented: isPresented,
            kind: kind,
            hasProgress: hasProgress,
            canPause: canPause,
            canDiscard: canDiscard,
            canSaveCompleted: canSaveCompleted,
            message: message,
            completedRounds: completedRounds,
            setScoreLeft: setScoreLeft,
            setScoreRight: setScoreRight,
            onChoice: onChoice
        ))
    }
}

private struct MatchEndDialogModifier: ViewModifier {
    @Binding var isPresented: Bool
    let kind: MatchEndKind
    let hasProgress: Bool
    let canPause: Bool
    let canDiscard: Bool
    let canSaveCompleted: Bool
    let message: String?
    let completedRounds: Int?
    let setScoreLeft: Int?
    let setScoreRight: Int?
    let onChoice: (MatchEndChoice) -> Void

    func body(content: Content) -> some View {
        content.overlay {
            if isPresented {
                MatchEndDialog(
                    kind: kind,
                    hasProgress: hasProgress,
                    canPause: canPause,
                    canDiscard: canDiscard,
                    canSaveCompleted: canSaveCompleted,
                    message: message,
                    completedRounds: completedRounds,
                    setScoreLeft: setScoreLeft,
                    setScoreRight: setScoreRight,
                    onChoice: { choice in
                        withAnimation(.easeInOut(duration: 0.15)) { isPresented = false }
                        onChoice(choice)
                    },
                    onClose: {
                        withAnimation(.easeInOut(duration: 0.15)) { isPresented = false }
                    }
                )
                .zIndex(1000)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: isPresented)
    }
}