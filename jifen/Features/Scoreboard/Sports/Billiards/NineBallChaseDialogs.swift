import ScoreCore
import SwiftUI

/// 主页面拥有弹窗状态，确认时交回主页面，用最新局面校验后再提交。
@MainActor
struct NineBallChaseDialogs {
    let state: NineBallChaseState
    let scoringLocked: Bool
    let penaltyPanelEnabled: Bool
    let playerName: (Int) -> String
    @Binding var activeChasePlayer: Int?
    @Binding var penaltyPlayer: Int?
    @Binding var pendingTransfer: NineBallPendingTransfer?
    @Binding var correctingSmallGoldPayer: Bool
    @Binding var showBreakerPicker: Bool
    @Binding var showBreakerIntro: Bool
    let beginChaseEvent: (NineBallChaseKind, Int) -> Void
    let confirmTransfer: (NineBallPendingTransfer) -> Void
    let selectBreaker: (Int) -> Void
    let onOpeningFlowCompleted: (() -> Void)?
    let folkRewardEnabled: Bool
    let awardFolkReward: (_ player: Int, _ ball: Int) -> Void

    private var nineBallActionRows: [[NineBallChaseKind]] {
        if state.isTournament { return [[.normalWin, .foul], [.bigGold, .smallGold]] }
        return [[.normalWin, .foul], [.bigGold, .smallGold, .goldenNine]]
    }

    func action(player: Int) -> some View {
        let classic = state.ruleVersion == 1
        let showHandoff = !state.isTournament && (classic || state.scoringKinds.contains(.handoff))
        return nineBallDialog(
            title: playerName(player),
            identifier: "nine_ball_action_dialog",
            onClose: { activeChasePlayer = nil },
            closeIdentifier: "nine_ball_action_close",
            hasActions: penaltyPanelEnabled || showHandoff
        ) {
            VStack(spacing: 10) {
                ForEach(nineBallActionRows.indices, id: \.self) { rowIndex in
                    HStack(spacing: 10) {
                        ForEach(nineBallActionRows[rowIndex], id: \.self) { kind in
                            nineBallActionButton(kind, player: player)
                        }
                    }
                }
                if let rules = state.activeFolkRules, folkRewardEnabled,
                   state.table == nil, !state.folkRewardNumbers.isEmpty {
                    folkRewardRows(rules: rules, player: player)
                }
            }
        } actions: {
            if penaltyPanelEnabled || showHandoff {
                HStack(spacing: 10) {
                    if penaltyPanelEnabled {
                        Button {
                            VibrationManager.shared.vibrateSelection()
                            activeChasePlayer = nil
                            penaltyPlayer = player
                        } label: {
                            Text(NineBallPenaltyStrings.title)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Color.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 11))
                        }
                        .disabled(scoringLocked || state.finished)
                        .accessibilityIdentifier("nine_ball_action_penalty")
                    }
                    if showHandoff {
                        Button {
                            beginChaseEvent(classic ? .ballInHand : .handoff, player)
                        } label: {
                            Text(classic ? "\(NineBallChaseKind.handoff.chaseTitle) +\(state.config.ballInHand)" : NineBallChaseKind.handoff.chaseTitle)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Color.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 11))
                        }
                        .disabled(scoringLocked || state.finished)
                        .accessibilityIdentifier(classic ? "nine_ball_action_ball_in_hand" : "nine_ball_action_handoff")
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .padding(.horizontal, Theme.Inset.large)
                .padding(.bottom, Theme.Inset.field)
            }
        }
    }

    @ViewBuilder
    private func folkRewardRows(rules: NineBallFolkRules, player: Int) -> some View {
        VStack(spacing: 8) {
            ForEach(state.folkRewardNumbers, id: \.self) { ball in
                let used = state.folkRewardedBalls.contains(ball)
                let autoNine = ball == 9
                let points = rules.point(for: ball)
                Button {
                    guard !autoNine, !used else { return }
                    VibrationManager.shared.vibrateSelection()
                    awardFolkReward(player, ball)
                } label: {
                    HStack(spacing: 8) {
                        ThreePoolNumberBall(value: ball, diameter: 24)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        Text(String(format: nineBallText("nine_ball_folk_row_title", "指定球 %d 号"), ball))
                            .font(.system(size: 13, weight: .medium))
                            .lineLimit(1)
                        if autoNine {
                            Text(nineBallText("nine_ball_folk_auto", "胜局自动"))
                                .font(.system(size: 11))
                                .foregroundStyle(Color.white.opacity(0.65))
                        } else if used {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Theme.Billiards.positive)
                        }
                        Spacer(minLength: 4)
                        Text("+\(points)")
                            .font(.system(size: 15, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Theme.Billiards.positive)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, Theme.Inset.control)
                    .frame(minHeight: 40)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
                    .opacity(autoNine || used ? 0.55 : 1)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(autoNine || used || scoringLocked || state.finished)
                .accessibilityIdentifier("nine_ball_folk_reward_\(ball)")
            }
        }
        .padding(.top, Theme.Inset.tight)
    }

    private func nineBallActionButton(_ kind: NineBallChaseKind, player: Int) -> some View {
        Button {
            beginChaseEvent(kind, player)
        } label: {
            VStack(spacing: 0) {
                Text(kind.chaseTitle)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .frame(height: 26)
                    .background(nineBallActionBandColor(kind))
                Text(ScoreAdditionTypography.attributedLabel(
                    chasePointDescription(kind, player: player),
                    numberFontSize: 16
                ))
                    .font(.system(size: 16, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 74)
            .background(nineBallActionBackground(kind))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(scoringLocked || state.finished || state.isChaseEventUnavailable(kind, player: player))
        .opacity(state.isChaseEventUnavailable(kind, player: player) ? 0.4 : 1)
        .accessibilityHint(state.isChaseEventUnavailable(kind, player: player)
            ? NSLocalizedString("nine_ball_correct_breaker_hint", value: "请更正本局开球人", comment: "") : "")
        .accessibilityIdentifier("nine_ball_action_\(kind.rawValue)")
    }

    private func nineBallDialog<Content: View>(
        title: String,
        identifier: String,
        onClose: (() -> Void)?,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        nineBallDialog(title: title, identifier: identifier, onClose: onClose, content: content) {
            EmptyView()
        }
    }

    private func nineBallDialog<Content: View, Actions: View>(
        title: String,
        identifier: String,
        onClose: (() -> Void)?,
        closeIdentifier: String? = nil,
        hasActions: Bool = true,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder actions: @escaping () -> Actions
    ) -> some View {
        GeometryReader { proxy in
            let width = Theme.dialogWidth(availableWidth: proxy.size.width, phonePreferredWidth: 400, padPreferredWidth: 480)
            ZStack {
                Theme.scoreboardDialogScrim
                    .ignoresSafeArea()
                    .onTapGesture { onClose?() }
                AdaptiveSetupDialogLayout(maxHeight: max(150, proxy.size.height - 32), initialActionsHeight: hasActions && Actions.self != EmptyView.self ? 64 : 0) {
                    Text(title)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, onClose == nil ? Theme.Inset.action : Theme.Inset.closeButton)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                } content: { maxContentHeight in
                    AdaptiveSetupDialogScrollView(maxHeight: maxContentHeight, bottomClearance: 0) {
                        content().padding(.horizontal, Theme.Inset.large).padding(.bottom, Theme.Inset.panelBottom)
                    }
                } actions: {
                    actions()
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: width)
                .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.05), lineWidth: 1)
                        .allowsHitTesting(false)
                }
                .overlay(alignment: .topTrailing) {
                    if let onClose {
                        ScoreboardDialogCloseButton(action: onClose, accessibilityIdentifier: closeIdentifier ?? "\(identifier)_close")
                            .padding(Theme.xs)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(identifier)
            }
        }
    }

    var breakerIntro: some View {
        nineBallDialog(
            title: String.localizedStringWithFormat(NSLocalizedString(
                "nine_ball_breaker_intro_title", value: "第 %1$d 局 · %2$@开球", comment: ""
            ), state.roundNumber, playerName(state.breakerPlayer)),
            identifier: "nine_ball_breaker_intro",
            onClose: nil
        ) {
            VStack(spacing: 16) {
                Image("ic_snooker_cue")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 40, height: 40)
                    .foregroundStyle(.white)
                    .accessibilityHidden(true)
                Text(NSLocalizedString("nine_ball_breaker_intro_message", value: "球杆标记表示本局开球人，不代表当前击球人。", comment: ""))
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } actions: {
            nineBallPrimaryButton(NSLocalizedString("got_it", value: "知道了", comment: "")) {
                UserDefaults.standard.set(true, forKey: "nineBall14710BreakerIntroSeen")
                showBreakerIntro = false
                onOpeningFlowCompleted?()
            }
            .accessibilityIdentifier("nine_ball_breaker_intro_ack")
            .padding(.horizontal, Theme.Inset.large)
            .padding(.top, Theme.spacing)
            .padding(.bottom, Theme.Inset.panelBottom)
        }
    }

    var breakerPicker: some View {
        nineBallDialog(
            title: NSLocalizedString("nine_ball_current_breaker", value: "本局开球人", comment: ""),
            identifier: "nine_ball_breaker_dialog",
            onClose: { showBreakerPicker = false }
        ) {
            VStack(spacing: 8) {
                ForEach(0..<state.playerCount, id: \.self) { player in
                    Button {
                        VibrationManager.shared.vibrateSelection()
                        selectBreaker(player)
                        showBreakerPicker = false
                    } label: {
                        HStack {
                            Text(playerName(player))
                            Spacer()
                            if player == state.breakerPlayer { Image(systemName: "checkmark") }
                        }
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(player == state.breakerPlayer ? Theme.Billiards.positive : .white)
                        .padding(.horizontal, Theme.Inset.section)
                        .frame(minHeight: 44)
                        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("nine_ball_breaker_\(player)")
                }
            }
        }
    }

    /// 从预览事件中提取让杆翻倍结果：(让杆人, 获胜总得分, 单份基数 T)。
    private func handoffDoubleOutcome(
        _ preview: ReduceResult<NineBallChaseState, NineBallChaseEvent>
    ) -> (payer: Int, total: Int, base: Int)? {
        for event in preview.events {
            if case .chaseTransferred(_, _, let deltas, let payer, _, _, _, _, let doubled) = event,
               doubled == true, let payer,
               let winIndex = deltas.enumerated().max(by: { $0.element < $1.element })?.offset,
               deltas[winIndex] > 0 {
                let total = deltas[winIndex]
                return (payer, total, total / 2)
            }
        }
        return nil
    }

    func transfer(_ pending: NineBallPendingTransfer) -> some View {
        let preview = NineBallChaseReducer().reduce(state: state, intent: pending.intent, at: 0)
        let deltas = (0..<state.playerCount).map { preview.state.playerPoints[$0] - state.playerPoints[$0] }
        let singleSmall = pending.kind == .smallGold && !state.config.smallGoldAllPay
        let isWin = pending.kind.endsRack
        let asksVisitChoice = isWin && state.hasPendingHandoff(for: pending.player)
        let doubleOutcome = preview.accepted ? handoffDoubleOutcome(preview) : nil
        let doubled = doubleOutcome != nil
        let showPayerOptions = !doubled && (
            pending.kind == .normalWin ||
            (singleSmall && (correctingSmallGoldPayer || !preview.accepted))
        )
        let showSmallGoldSummary = singleSmall && !doubled &&
            !(correctingSmallGoldPayer || !preview.accepted)
        let deltaPlayers: [Int] = doubled
            ? Array(0..<state.playerCount)
            : (0..<state.playerCount).filter { deltas[$0] != 0 }
        return nineBallDialog(
            title: "\(playerName(pending.player)) · \(pending.kind.chaseTitle)",
            identifier: "nine_ball_transfer_dialog",
            onClose: {
                pendingTransfer = nil
                activeChasePlayer = nil
            }
        ) {
            VStack(spacing: 10) {
                if asksVisitChoice {
                    // C+：接杆人获胜时选择直接获胜或中途已换手。
                    HStack(spacing: 10) {
                        nineBallVisitChoiceButton(
                            title: NSLocalizedString("nine_ball_handoff_direct_win", value: "直接获胜", comment: ""),
                            selected: !pending.handoffInterrupted,
                            identifier: "nine_ball_handoff_direct"
                        ) {
                            pendingTransfer?.handoffInterrupted = false
                        }
                        nineBallVisitChoiceButton(
                            title: NSLocalizedString("nine_ball_handoff_changed_hand", value: "中途已换手", comment: ""),
                            selected: pending.handoffInterrupted,
                            identifier: "nine_ball_handoff_interrupted"
                        ) {
                            pendingTransfer?.handoffInterrupted = true
                        }
                    }
                }

                if showPayerOptions {
                    nineBallReviewLabel(NSLocalizedString("nine_ball_payer", value: "付分人", comment: ""))
                    nineBallPlayerOptions(pending, continuing: false)
                } else if showSmallGoldSummary {
                    nineBallReviewLabel(NSLocalizedString("nine_ball_breaker_pays", value: "开球人付分", comment: ""))
                    HStack(spacing: 7) {
                        Text(playerName(pending.payer ?? state.breakerPlayer))
                            .lineLimit(1).minimumScaleFactor(0.7)
                        if preview.accepted {
                            Text("−\(state.config.smallGold)").foregroundStyle(Theme.NineBall.loss)
                            Spacer(minLength: 4)
                            Image(systemName: "arrow.right").accessibilityHidden(true)
                            Spacer(minLength: 4)
                            Text(playerName(pending.player))
                                .lineLimit(1).minimumScaleFactor(0.7)
                            Text("+\(state.config.smallGold)").foregroundStyle(Theme.Billiards.positive)
                        } else {
                            Spacer()
                        }
                        Button(NSLocalizedString("nine_ball_correct", value: "更正", comment: "")) {
                            VibrationManager.shared.vibrateSelection()
                            correctingSmallGoldPayer.toggle()
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.Billiards.positive)
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(Theme.spacing)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
                } else if pending.kind == .handoff {
                    nineBallReviewLabel(NSLocalizedString("nine_ball_continue_player", value: "选择继续击球的选手", comment: ""))
                    nineBallPlayerOptions(pending, continuing: true)
                    if state.isHandoffDoubleEnabled {
                        Text(NSLocalizedString(
                            "nine_ball_handoff_confirm_hint",
                            value: "让杆后，接杆选手继续击球；若其直接获胜，让杆人按当前规则双倍支付。",
                            comment: ""
                        ))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.45))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let outcome = doubleOutcome {
                    Text(state.playerCount == 2
                         ? String.localizedStringWithFormat(
                            NSLocalizedString("nine_ball_handoff_formula_two",
                                              value: "让杆翻倍 · %1$d × 2 = %2$d", comment: ""),
                            outcome.base, outcome.total)
                         : String.localizedStringWithFormat(
                            NSLocalizedString("nine_ball_handoff_formula_many",
                                              value: "%1$@ 独付 · %2$d × 2 = %3$d", comment: ""),
                            playerName(outcome.payer), outcome.base, outcome.total))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.NineBall.gold)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("nine_ball_handoff_formula")
                }

                if preview.accepted, let reward = preview.state.lastFolkRewardNet,
                   !reward.balls.isEmpty, pending.kind != .handoff {
                    Text(folkRewardLine(reward, winner: pending.player, rules: state.activeFolkRules))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.NineBall.gold)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("nine_ball_folk_bonus")
                }

                if !preview.accepted {
                    Text(NSLocalizedString("nine_ball_correct_breaker_hint", value: "请更正本局开球人", comment: ""))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.NineBall.loss)
                } else if (doubled || !singleSmall) && pending.kind != .handoff && !deltaPlayers.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(deltaPlayers, id: \.self) { player in
                            VStack(spacing: 5) {
                                Text(playerName(player))
                                    .font(.system(size: 13))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                Text(NineBallChaseText.signedDelta(deltas[player]))
                                    .lineLimit(1).minimumScaleFactor(0.6)
                                    .font(.system(size: 20, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(deltas[player] > 0 ? Theme.Billiards.positive : Theme.NineBall.loss)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 49)
                            .padding(.vertical, Theme.sm)
                            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }

                if preview.accepted && pending.kind.endsRack {
                    HStack {
                        Text(NSLocalizedString("nine_ball_next_breaker", value: "下局开球", comment: ""))
                            .foregroundStyle(Color.white.opacity(0.65))
                        Spacer()
                        Text(playerName(preview.state.breakerPlayer))
                            .lineLimit(1).minimumScaleFactor(0.65)
                            .foregroundStyle(.white)
                    }
                    .font(.system(size: 12))
                    .padding(Theme.Inset.badge)
                    .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        } actions: {
            GeometryReader { proxy in
                HStack(spacing: 10) {
                    Button {
                        pendingTransfer = nil
                        activeChasePlayer = nil
                    } label: {
                        Text(NSLocalizedString("cancel", value: "取消", comment: ""))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: (proxy.size.width - 10) / 3, height: 44)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("nine_ball_transfer_cancel")
                    nineBallPrimaryButton(String.localizedStringWithFormat(
                        NSLocalizedString("nine_ball_confirm_event_format", value: "确认%@", comment: ""), pending.kind.chaseTitle
                    )) {
                        confirmTransfer(pending)
                    }
                    .disabled(!preview.accepted)
                    .opacity(preview.accepted ? 1 : 0.4)
                    .accessibilityIdentifier("nine_ball_transfer_confirm")
                }
            }
            .frame(height: 44)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, Theme.Inset.large)
            .padding(.bottom, Theme.Inset.panelBottom)
        }
    }

    private func nineBallVisitChoiceButton(title: String, selected: Bool, identifier: String,
                                           action: @escaping () -> Void) -> some View {
        Button {
            VibrationManager.shared.vibrateSelection()
            action()
        } label: {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(selected ? .white : Color.white.opacity(0.72))
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(
                    selected ? Theme.primary : Color.white.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 12)
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private func nineBallReviewLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Color.white.opacity(0.65))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func nineBallPlayerOptions(_ pending: NineBallPendingTransfer, continuing: Bool) -> some View {
        HStack(spacing: 8) {
            ForEach((0..<state.playerCount).filter { $0 != pending.player }, id: \.self) { player in
                let selected = (continuing ? pending.continuePlayer : pending.payer) == player
                Button {
                    VibrationManager.shared.vibrateSelection()
                    if continuing { pendingTransfer?.continuePlayer = player }
                    else { pendingTransfer?.payer = player }
                } label: {
                    HStack(spacing: 4) {
                        Text(playerName(player)).lineLimit(1).minimumScaleFactor(0.6)
                        if selected { Image(systemName: "checkmark").font(.system(size: 10)) }
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(selected ? Theme.Billiards.positive : .white)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(Color.white.opacity(selected ? 0.13 : 0.06), in: RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(selected ? Theme.Billiards.positive : Color.white.opacity(0.12), lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("nine_ball_\(continuing ? "continue" : "payer")_\(player)")
            }
        }
    }

    private func folkRewardLine(_ reward: NineBallFolkReward, winner: Int, rules: NineBallFolkRules?) -> String {
        let detail = reward.balls.map { ball -> String in
            let points = rules?.point(for: ball) ?? 0
            return points > 0 ? "\(ball) +\(points)" : "\(ball)"
        }.joined(separator: "、")
        let gain = reward.deltas.indices.contains(winner) ? reward.deltas[winner] : 0
        let mode = rules?.allPay == true && state.playerCount > 2
            ? nineBallText("nine_ball_folk_payer_all", "全员付")
            : nineBallText("nine_ball_folk_payer_prev", "上家付")
        return String(
            format: nineBallText("nine_ball_folk_bonus_format", "指定球 %@ · %@ +%d"),
            detail, mode, gain
        )
    }

    private func nineBallPrimaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Theme.primary, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func nineBallActionBackground(_ kind: NineBallChaseKind) -> Color {
        switch kind {
        case .normalWin:
            Theme.NineBall.win.opacity(0.45)
        case .foul:
            Theme.Billiards.foul.opacity(0.45)
        default:
            Color.white.opacity(0.26)
        }
    }

    private func nineBallActionBandColor(_ kind: NineBallChaseKind) -> Color {
        switch kind {
        case .normalWin:
            Theme.NineBall.win.opacity(0.75)
        case .foul:
            Theme.Billiards.foul.opacity(0.75)
        default:
            Color.white.opacity(0.42)
        }
    }

    private func chasePointDescription(_ kind: NineBallChaseKind, player: Int) -> String {
        let value: Int
        switch kind {
        case .bigGold: value = state.config.bigGold
        case .smallGold: value = state.config.smallGold
        case .goldenNine: value = state.config.goldenNine
        case .normalWin: value = state.config.normalWin
        case .ballInHand: value = state.config.ballInHand
        case .foul: value = state.config.foul
        case .handoff: return NSLocalizedString("nine_ball_no_score", value: "不计分", comment: "")
        }
        if state.isTournament {
            if kind == .foul {
                let points = state.rackFouls[player] == 2 ? state.config.thirdFoul : state.config.foul
                return String.localizedStringWithFormat(nineBallText("nine_ball_foul_opponent_points", "Opponent +%d"), points)
                    + (state.rackFouls[player] == 2 ? " · " + nineBallText("nine_ball_third_foul", "Third-foul loss") : "")
            }
            return "+\(value)"
        }
        if state.usesRackRules {
            if kind == .foul {
                return String.localizedStringWithFormat(NSLocalizedString(
                    state.playerCount == 2 ? "nine_ball_foul_transfer_opponent_format" : "nine_ball_foul_transfer_next_format",
                    value: state.playerCount == 2 ? "本人 −%1$d  对手 +%1$d" : "本人 −%1$d  下家 +%1$d",
                    comment: ""
                ), value)
            }
            return "+\(state.previewWinPoints(player: player, kind: kind))"
        }
        if kind == .foul, state.playerCount > 2 { return "-\(value)" }
        if kind == .foul { return String.localizedStringWithFormat(NSLocalizedString("nine_ball_foul_opponent_points", value: "对手 +%d", comment: ""), value) }
        return "+\(value)"
    }
}
