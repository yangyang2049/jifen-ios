import ScoreCore
import SwiftUI

/// 原生 SwiftUI 麻将结算弹窗与流水面板（本机与房间共用同一套表单与预览）。
struct MahjongActionSheetView: View {
    let session: MahjongSessionState
    @Binding var draft: MahjongFormDraft
    let showLedger: Bool
    var isRoom: Bool = false
    var busy: Bool = false
    var errorMessage: String = ""
    var canSubmit: Bool = true
    var onSwitchAction: (MahjongActionType) -> Void
    var onDismiss: () -> Void
    var onCancel: () -> Void
    var onSubmit: () -> Void

    @State private var ledgerCumulative = false
    private let reducer = MahjongReducer()

    private var trial: MahjongReduceResult {
        reducer.record(session, intent: mahjongFormIntent(form: draft, session: session), now: 0)
    }

    private var isBlood: Bool {
        mahjongCapabilities(session.setup.ruleset).continueAfterWin
    }

    private var activeSeats: [Int] {
        activeMahjongPlayers(session)
    }

    private var opponents: [Int] {
        mahjongOpponentOptions(session: session, form: draft)
    }

    private var totalBadgeText: String {
        if showLedger {
            return String(
                format: NSLocalizedString("mahjong_ledger_count_fmt", value: "%d 笔", comment: ""),
                session.ledger.count
            )
        }
        if draft.action == .draw {
            return String(
                format: NSLocalizedString("mahjong_hand_number_format", value: "第 %d 手", comment: ""),
                session.handNumber
            )
        }
        let positive = (trial.entry?.deltas ?? []).filter { $0 > 0 }
        guard !positive.isEmpty else { return "" }
        let sum = positive.reduce(0, +)
        let prefix = NSLocalizedString("mahjong_total_prefix", value: "共", comment: "")
        return positive.count == 1 ? "+\(sum)" : "\(prefix) \(sum)"
    }

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height && geo.size.width >= 520
            let maxCardWidth: CGFloat = isLandscape ? 680 : 420
            let maxScrollHeight = max(120, geo.size.height * 0.84 - (isLandscape ? 120 : 148))

            ZStack {
                Theme.scoreboardDialogScrim
                    .ignoresSafeArea()
                    .onTapGesture {
                        if !busy { onDismiss() }
                    }

                VStack(spacing: 12) {
                    // Header
                    HStack {
                        Text(showLedger
                             ? NSLocalizedString("mahjong_ledger", value: "流水", comment: "")
                             : mahjongPanelTitle(draft))
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(.white)
                        Spacer()
                        if !totalBadgeText.isEmpty {
                            Text(totalBadgeText)
                                .font(.system(size: 17, weight: .semibold).monospacedDigit())
                                .foregroundStyle(Theme.primary)
                                .accessibilityIdentifier("mahjong_preview_total")
                        }
                    }

                    ScrollView(.vertical, showsIndicators: true) {
                        if showLedger {
                            ledgerContent
                        } else {
                            formContent(isLandscape: isLandscape)
                                .disabled(busy)
                        }
                    }
                    .frame(maxHeight: maxScrollHeight)

                    if !errorMessage.isEmpty {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(Theme.Mahjong.negativeText)
                            .multilineTextAlignment(.center)
                    }

                    bottomActions
                }
                .padding(Theme.padding)
                .frame(maxWidth: min(geo.size.width - 24, maxCardWidth))
                .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Bottom Buttons

    private var bottomActions: some View {
        HStack(spacing: 12) {
            if !showLedger {
                Button(action: onCancel) {
                    Text(NSLocalizedString("cancel", comment: ""))
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Color.white.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityIdentifier("mahjong_sheet_cancel")
            }

            let submitEnabled = !busy && (showLedger || (canSubmit && trial.accepted))
            Button {
                if showLedger {
                    onCancel()
                } else {
                    onSubmit()
                }
            } label: {
                Text(submitButtonTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(submitEnabled ? Theme.textOnPrimary : Color.white.opacity(0.45))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(submitEnabled ? Theme.primary : Color.white.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!submitEnabled)
            .accessibilityIdentifier("mahjong_sheet_submit")
        }
    }

    private var submitButtonTitle: String {
        if showLedger { return NSLocalizedString("back", value: "返回", comment: "") }
        if busy { return NSLocalizedString("mahjong_saving", value: "保存中…", comment: "") }
        if draft.action == .draw { return NSLocalizedString("mahjong_confirm_draw", value: "确认流局", comment: "") }
        return NSLocalizedString("mahjong_confirm_score", value: "确认记分", comment: "")
    }

    // MARK: - Settlement Form Content

    @ViewBuilder
    private func formContent(isLandscape: Bool) -> some View {
        switch draft.action {
        case .draw:
            drawSection
        case .adjustment:
            adjustmentSection
        case .kongRefund:
            kongRefundSection
        default:
            if isLandscape {
                HStack(alignment: .top, spacing: 16) {
                    mainFieldsSection.frame(maxWidth: .infinity)
                    Divider().background(Color.white.opacity(0.14))
                    detailsSection.frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 12) {
                    mainFieldsSection
                    detailsSection
                }
            }
        }
    }

    // MARK: - Draw Settlement

    private var drawSection: some View {
        let caps = mahjongCapabilities(session.setup.ruleset)
        let subActions: [MahjongActionType] = [
            caps.flowerPig ? .flowerPigPenalty : nil,
            caps.notenPenalty ? .notenPenalty : nil,
            caps.kongRefund ? .kongRefund : nil
        ].compactMap { $0 }

        let nextDealer = nextMahjongDealer(
            session,
            actionType: .draw,
            existingHandWinners: session.currentHandWinnerIndexes,
            newWinners: []
        )
        let stays = nextDealer == session.dealerIndex
        let nextName = session.setup.playerNames.indices.contains(nextDealer) ? session.setup.playerNames[nextDealer] : ""

        return VStack(alignment: .leading, spacing: 14) {
            Text(String(
                format: NSLocalizedString("mahjong_draw_end_hand_fmt", value: "结束第 %d 手并保留当前分数", comment: ""),
                session.handNumber
            ))
            .font(.subheadline)
            .foregroundStyle(.white)

            if !subActions.isEmpty {
                Text(NSLocalizedString("mahjong_before_draw_hint", value: "流局前可先结算：", comment: ""))
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.65))
                HStack(spacing: 8) {
                    ForEach(subActions, id: \.self) { action in
                        Button {
                            onSwitchAction(action)
                        } label: {
                            Text(mahjongActionLabel(action))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(Color.white.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("mahjong_draw_\(action.rawValue)")
                    }
                }
            }

            Text(String(
                format: NSLocalizedString("mahjong_draw_next_dealer_fmt", value: "第 %1$d 手由 %2$@ %3$@", comment: ""),
                session.handNumber + 1,
                nextName,
                stays
                    ? NSLocalizedString("mahjong_stays_dealer", value: "连庄", comment: "")
                    : NSLocalizedString("mahjong_deals", value: "坐庄", comment: "")
            ))
            .font(.footnote)
            .foregroundStyle(.white.opacity(0.68))
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    // MARK: - Main Fields (Action Mode, Win/Kong Kind, Winners, Payer)

    private var mainFieldsSection: some View {
        let isSelf = draft.action == .selfDraw
        let isKong = draft.action == .kong
        let kongFixed = session.setup.tableOptions.kongMode == .fixed
        let needsPayer = draft.action == .discardWin || draft.penaltyAmount != nil || (isKong && kongFixed && draft.payment == .onePayer)

        return VStack(alignment: .leading, spacing: 12) {
            if draft.generic {
                HStack(spacing: 6) {
                    chipButton(NSLocalizedString("mahjong_stats_hu", value: "胡牌", comment: ""), selected: draft.action == .discardWin) {
                        switchGenericMode(.discardWin)
                    }
                    chipButton(NSLocalizedString("mahjong_stats_self_draw", value: "自摸", comment: ""), selected: isSelf) {
                        switchGenericMode(.selfDraw)
                    }
                    chipButton(NSLocalizedString("mahjong_kong_short", value: "杠", comment: ""), selected: isKong) {
                        switchGenericMode(.kong)
                    }
                }
            }

            if isKong {
                HStack(spacing: 6) {
                    chipButton(
                        isBlood ? NSLocalizedString("mahjong_kong_direct", value: "直杠", comment: "") : NSLocalizedString("mahjong_kong_exposed", value: "明杠", comment: ""),
                        selected: draft.kongKind == .exposed
                    ) { selectKongKind(.exposed) }
                    chipButton(NSLocalizedString("mahjong_kong_added", value: "补杠", comment: ""), selected: draft.kongKind == .added) {
                        selectKongKind(.added)
                    }
                    chipButton(NSLocalizedString("mahjong_kong_concealed", value: "暗杠", comment: ""), selected: draft.kongKind == .concealed) {
                        selectKongKind(.concealed)
                    }
                }
            } else if draft.penaltyAmount == nil && !isRoom {
                HStack(spacing: 6) {
                    if isSelf {
                        chipButton(NSLocalizedString("mahjong_stats_self_draw", value: "自摸", comment: ""), selected: draft.winKind == .normal) {
                            setWinKind(.normal)
                        }
                        chipButton(NSLocalizedString("mahjong_win_after_kong", value: "杠上花", comment: ""), selected: draft.winKind == .flower) {
                            setWinKind(.flower)
                        }
                    } else {
                        chipButton(NSLocalizedString("mahjong_discard_win", value: "点炮胡", comment: ""), selected: draft.winKind == .normal) {
                            setWinKind(.normal)
                        }
                        chipButton(NSLocalizedString("mahjong_rob_kong", value: "抢杠胡", comment: ""), selected: draft.winKind == .rob) {
                            setWinKind(.rob)
                        }
                        chipButton(NSLocalizedString("mahjong_after_kong", value: "杠上炮", comment: ""), selected: draft.winKind == .after) {
                            setWinKind(.after)
                        }
                    }
                }
            }

            // Winners / Kong Player
            VStack(alignment: .leading, spacing: 6) {
                Text(winnerSectionTitle)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
                if activeSeats.count == 4 {
                    VStack(spacing: 8) {
                        HStack(spacing: 8) {
                            winnerSeatChip(activeSeats[0])
                            winnerSeatChip(activeSeats[1])
                        }
                        HStack(spacing: 8) {
                            winnerSeatChip(activeSeats[2])
                            winnerSeatChip(activeSeats[3])
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        ForEach(activeSeats, id: \.self) { seat in
                            winnerSeatChip(seat)
                        }
                    }
                }
            }

            if isKong && kongFixed && !isBlood && !isRoom {
                VStack(alignment: .leading, spacing: 6) {
                    Text(NSLocalizedString("mahjong_payment_mode", value: "付分方式", comment: ""))
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.7))
                    HStack(spacing: 8) {
                        chipButton(NSLocalizedString("mahjong_one_pays", value: "一家付", comment: ""), selected: draft.payment == .onePayer) {
                            var next = draft
                            next.payment = .onePayer
                            draft = reconcileMahjongPayer(session: session, form: next)
                        }
                        chipButton(NSLocalizedString("mahjong_all_pay", value: "各家付", comment: ""), selected: draft.payment == .allOpponents) {
                            var next = draft
                            next.payment = .allOpponents
                            draft = reconcileMahjongPayer(session: session, form: next)
                        }
                    }
                }
            }

            // Payer selection or summary
            if needsPayer {
                VStack(alignment: .leading, spacing: 6) {
                    Text(payerSectionTitle)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.7))
                    HStack(spacing: 8) {
                        ForEach(opponents, id: \.self) { seat in
                            let name = session.setup.playerNames[seat]
                            let rel = relativeSeatLabel(seat)
                            chipButton(rel.isEmpty ? name : "\(name) (\(rel))", selected: draft.payer == seat) {
                                var next = draft
                                next.payer = seat
                                draft = next
                            }
                            .accessibilityIdentifier("mahjong_payer_\(seat)")
                        }
                    }
                }
            } else if !draft.winners.isEmpty && !(isKong && !kongFixed) {
                HStack {
                    Text(isBlood
                         ? NSLocalizedString("mahjong_remaining_unwon_pay", value: "其余未胡家付", comment: "")
                         : NSLocalizedString("mahjong_all_opponents_pay", value: "其余各家付分", comment: ""))
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer()
                    Text(opponents.map { session.setup.playerNames[$0] }.joined(separator: "、"))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white)
                }
            }
        }
    }

    // MARK: - Details (Fan Steppers / Penalty Amount / Kong Link / Delta Preview)

    private var detailsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if draft.penaltyAmount != nil {
                HStack {
                    Text(NSLocalizedString("mahjong_per_recipient", value: "每家收分", comment: ""))
                        .font(.subheadline)
                        .foregroundStyle(.white)
                    Spacer()
                    TextField("1", text: Binding(
                        get: { draft.penaltyAmount ?? "" },
                        set: { value in
                            var next = draft
                            next.penaltyAmount = String(value.filter(\.isNumber).prefix(8))
                            draft = next
                        }
                    ))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(width: 110, height: 40)
                    .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                }
            } else if draft.action == .kong {
                if draft.kongKind == .added && !isRoom, let kongPlayer = draft.winners.first {
                    Button {
                        var next = createMahjongForm(action: .discardWin, session: session)
                        next.winKind = .rob
                        next.winners = []
                        next.payer = kongPlayer
                        next.linkKong = false
                        draft = next
                    } label: {
                        Text(NSLocalizedString("mahjong_kong_robbed_shortcut", value: "被抢杠？转记抢杠胡", comment: ""))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.primary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                let linkHint = mahjongKongLinkHint(session: session, form: draft)
                if !linkHint.isEmpty {
                    Toggle(isOn: Binding(
                        get: { draft.linkKong },
                        set: { val in
                            var next = draft
                            next.linkKong = val
                            draft = next
                        }
                    )) {
                        Text(linkHint)
                            .font(.subheadline)
                            .foregroundStyle(.white)
                    }
                    .tint(Theme.primary)
                }

                ForEach(draft.winners, id: \.self) { seat in
                    fanStepperRow(for: seat)
                }
            }

            previewBreakdown
        }
    }

    private func fanStepperRow(for seat: Int) -> some View {
        let isSelf = draft.action == .selfDraw
        let currentStr = isSelf ? draft.fan : (seat < draft.winnerFans.count ? draft.winnerFans[seat] : "0")
        let currentVal = Int(currentStr) ?? 0
        let title = draft.winners.count > 1
            ? "\(session.setup.playerNames[seat]) \(NSLocalizedString("mahjong_fan_count", value: "番数", comment: ""))"
            : NSLocalizedString("mahjong_fan_count", value: "番数", comment: "")

        return HStack(spacing: 10) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer()
            Button {
                updateFan(seat: seat, value: max(0, currentVal - 1))
            } label: {
                Image(systemName: "minus")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 36)
                    .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .disabled(currentVal <= 0)

            Text("\(currentVal)")
                .font(.system(size: 20, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(minWidth: 36)
                .accessibilityIdentifier("mahjong_fan_\(seat)")

            Button {
                updateFan(seat: seat, value: min(MahjongContract.maxFanTier, currentVal + 1))
            } label: {
                Image(systemName: "plus")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 36)
                    .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .disabled(currentVal >= MahjongContract.maxFanTier)
        }
    }

    // MARK: - Manual Adjustment & Kong Refund

    private var adjustmentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            let effect = mahjongEffectText(session: session, draft: draft, trial: trial)
            Text(effect.isEmpty
                 ? NSLocalizedString("mahjong_adjust_hint", value: "输入各家的增减分，合计为 0", comment: "")
                 : effect)
                .font(.footnote)
                .foregroundStyle(effect.isEmpty ? .white.opacity(0.7) : Theme.Mahjong.negativeText)

            ForEach(0..<session.scores.count, id: \.self) { index in
                HStack {
                    Text(session.setup.playerNames[index])
                        .font(.subheadline)
                        .foregroundStyle(.white)
                    Spacer()
                    TextField("0", text: Binding(
                        get: { index < draft.deltas.count ? draft.deltas[index] : "0" },
                        set: { value in
                            var next = draft
                            if index < next.deltas.count {
                                next.deltas[index] = String(value.filter { $0.isNumber || $0 == "-" || $0 == "+" }.prefix(10))
                            }
                            draft = next
                        }
                    ))
                    .keyboardType(.numbersAndPunctuation)
                    .multilineTextAlignment(.center)
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(width: 120, height: 40)
                    .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityIdentifier("mahjong_delta_\(index)")
                }
            }
            previewBreakdown
        }
    }

    private var kongRefundSection: some View {
        let entries = refundableMahjongEntries(session)
        return VStack(alignment: .leading, spacing: 10) {
            if entries.isEmpty {
                Text(NSLocalizedString("mahjong_no_refundable_kongs", value: "本手暂无可退杠分", comment: ""))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.68))
            } else {
                ForEach(entries) { entry in
                    let selected = draft.refunds.contains(entry.id)
                    let maxGain = entry.deltas.max() ?? 0
                    chipButton("\(mahjongLedgerDescription(entry, names: session.setup.playerNames)) · \(maxGain)", selected: selected) {
                        var next = draft
                        if selected {
                            next.refunds.removeAll { $0 == entry.id }
                        } else {
                            next.refunds.append(entry.id)
                        }
                        draft = next
                    }
                }
            }
            previewBreakdown
        }
    }

    // MARK: - Preview Breakdown

    private var previewBreakdown: some View {
        let effect = mahjongEffectText(session: session, draft: draft, trial: trial)
        let preview = trial.entry?.deltas ?? []
        return VStack(spacing: 8) {
            if draft.action != .adjustment && !effect.isEmpty {
                Text(effect)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.72))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            Divider().background(Color.white.opacity(0.16))
            HStack(spacing: 6) {
                ForEach(0..<session.scores.count, id: \.self) { index in
                    VStack(spacing: 3) {
                        Text(session.setup.playerNames[index])
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                        let text: String = preview.indices.contains(index)
                            ? "\(preview[index] > 0 ? "+" : "")\(preview[index])"
                            : "—"
                        Text(text)
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(preview.indices.contains(index) ? .white : .white.opacity(0.5))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .accessibilityIdentifier("mahjong_preview_\(index)")
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.top, Theme.xs)
    }

    // MARK: - Ledger View

    private var ledgerContent: some View {
        let hands = mahjongLedgerHands(entries: session.ledger, initialNames: session.initialPlayerNames)
        return VStack(spacing: 12) {
            if session.finished {
                finishedStandingsCard
            }
            if hands.isEmpty {
                Text(NSLocalizedString("mahjong_no_entries_yet", value: "暂无流水", comment: ""))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.vertical, Theme.lg)
            } else {
                Picker("", selection: $ledgerCumulative) {
                    Text(NSLocalizedString("mahjong_recap_hand_net", value: "本手净分", comment: "")).tag(false)
                    Text(NSLocalizedString("mahjong_recap_cumulative", value: "手后累计", comment: "")).tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                ForEach(hands) { hand in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(String(
                            format: NSLocalizedString("mahjong_hand_number_format", value: "第 %d 手", comment: ""),
                            hand.handNumber
                        ) + " · " + hand.lines.joined(separator: "\n"))
                            .font(.footnote)
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 6) {
                            ForEach(hand.names.indices, id: \.self) { seat in
                                let value = ledgerCumulative ? hand.total[seat] : hand.net[seat]
                                VStack(spacing: 2) {
                                    Text(hand.names[seat])
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.65))
                                        .lineLimit(1)
                                    Text("\(value > 0 && !ledgerCumulative ? "+" : "")\(value)")
                                        .font(.subheadline.weight(.bold).monospacedDigit())
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.6)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .padding(Theme.spacing)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private var finishedStandingsCard: some View {
        let start = session.setup.startScore
        let ranked = (0..<session.scores.count).sorted { session.scores[$0] > session.scores[$1] }
        return VStack(alignment: .leading, spacing: 8) {
            Text(NSLocalizedString("mahjong_final_standings", value: "本桌结算", comment: ""))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white.opacity(0.7))
            ForEach(ranked, id: \.self) { seat in
                let score = session.scores[seat]
                let net = score - start
                let rank = 1 + session.scores.filter { $0 > score }.count
                HStack(spacing: 8) {
                    Text("#\(rank)")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(rank == 1 ? Theme.primary : .white.opacity(0.65))
                        .frame(width: 28, alignment: .leading)
                    Text(session.setup.playerNames[seat])
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer()
                    Text("\(score)")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                    Text("(\(net > 0 ? "+" : "")\(net))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(net > 0 ? Theme.primary : .white.opacity(0.65))
                }
            }
        }
        .padding(Theme.spacing)
        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Helpers

    private func winnerSeatChip(_ seat: Int) -> some View {
        let selected = draft.winners.contains(seat)
        return chipButton(session.setup.playerNames[seat], selected: selected) {
            toggleWinner(seat)
        }
        .accessibilityIdentifier("mahjong_winner_\(seat)")
    }

    private func chipButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            VibrationManager.shared.vibrateSelection()
            action()
        } label: {
            Text(title)
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? Theme.textOnPrimary : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .padding(.horizontal, Theme.sm)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(selected ? Theme.primary : Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    private var winnerSectionTitle: String {
        if draft.action == .kong { return NSLocalizedString("mahjong_kong_player", value: "开杠玩家", comment: "") }
        if draft.action == .selfDraw { return NSLocalizedString("mahjong_self_draw_winner", value: "自摸玩家", comment: "") }
        let base: String = {
            if draft.action == .notenPenalty { return NSLocalizedString("mahjong_noten_ready", value: "听牌收分方", comment: "") }
            if draft.action == .flowerPigPenalty { return NSLocalizedString("mahjong_recipient", value: "收分方", comment: "") }
            return NSLocalizedString("mahjong_winner_label", value: "胡牌玩家", comment: "")
        }()
        return activeSeats.count > 2
            ? "\(base)\(NSLocalizedString("mahjong_multi_select_hint", value: "（可多选）", comment: ""))"
            : base
    }

    private var payerSectionTitle: String {
        if draft.winKind == .rob { return NSLocalizedString("mahjong_robbed_player", value: "被抢杠方", comment: "") }
        if draft.action == .discardWin { return NSLocalizedString("mahjong_discarder", value: "点炮方", comment: "") }
        if draft.action == .flowerPigPenalty { return NSLocalizedString("mahjong_flower_pig_payer", value: "花猪赔付方", comment: "") }
        if draft.action == .notenPenalty { return NSLocalizedString("mahjong_not_ready_payer", value: "未听牌方", comment: "") }
        return draft.kongKind == .exposed
            ? NSLocalizedString("mahjong_kong_discarder", value: "点杠方", comment: "")
            : NSLocalizedString("mahjong_payer_label", value: "付分方", comment: "")
    }

    private func relativeSeatLabel(_ seat: Int) -> String {
        guard draft.winners.count == 1, let winner = draft.winners.first, session.scores.count == 4 else { return "" }
        switch (seat - winner + 4) % 4 {
        case 1: return NSLocalizedString("mahjong_rel_next", value: "下家", comment: "")
        case 2: return NSLocalizedString("mahjong_rel_opposite", value: "对家", comment: "")
        case 3: return NSLocalizedString("mahjong_rel_prev", value: "上家", comment: "")
        default: return ""
        }
    }

    private func toggleWinner(_ seat: Int) {
        var next = draft
        let allowMulti = draft.action == .discardWin || draft.penaltyAmount != nil
        if !allowMulti || activeSeats.count <= 2 {
            next.winners = [seat]
        } else if next.winners.contains(seat) {
            next.winners.removeAll { $0 == seat }
        } else if next.winners.count < activeSeats.count - 1 {
            next.winners.append(seat)
        }
        draft = reconcileMahjongPayer(session: session, form: next)
    }

    private func selectKongKind(_ kind: MahjongKongKind) {
        guard kind != draft.kongKind else { return }
        var next = draft
        next.kongKind = kind
        next.payment = kind == .exposed ? .onePayer : .allOpponents
        next.payer = -1
        draft = reconcileMahjongPayer(session: session, form: next)
    }

    private func setWinKind(_ kind: MahjongWinKind) {
        guard kind != draft.winKind else { return }
        var next = draft
        next.winKind = kind
        next.linkKong = true
        draft = reconcileMahjongPayer(session: session, form: next)
    }

    private func switchGenericMode(_ action: MahjongActionType) {
        guard action != draft.action else { return }
        var next = createMahjongForm(action: action, session: session)
        next.winners = Array(draft.winners.prefix(1))
        next.generic = true
        draft = reconcileMahjongPayer(session: session, form: next)
    }

    private func updateFan(seat: Int, value: Int) {
        var next = draft
        if draft.action == .selfDraw {
            next.fan = String(value)
        } else if seat < next.winnerFans.count {
            next.winnerFans[seat] = String(value)
        }
        draft = next
    }
}
