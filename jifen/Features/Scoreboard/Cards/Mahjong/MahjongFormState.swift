import Foundation
import ScoreCore
import SwiftUI

struct MahjongFormDraft: Equatable {
    var action: MahjongActionType
    var winners: [Int]
    var payer: Int
    var fan: String
    var winnerFans: [String]
    var kongKind: MahjongKongKind
    var payment: MahjongPaymentMode
    var deltas: [String]
    var refunds: [String]
    var note: String
    var winKind: MahjongWinKind
    var linkKong: Bool
    var generic: Bool
    var penaltyAmount: String?
}

func activeMahjongPlayers(_ session: MahjongSessionState) -> [Int] {
    let continueAfterWin = mahjongCapabilities(session.setup.ruleset).continueAfterWin
    return mahjongSeatIndexes(session.setup.playerCount).filter {
        !continueAfterWin || !session.currentHandWinnerIndexes.contains($0)
    }
}

func createMahjongForm(action: MahjongActionType, session: MahjongSessionState) -> MahjongFormDraft {
    let active = activeMahjongPlayers(session)
    let count = clampMahjongPlayerCount(session.setup.playerCount)
    let isPenalty = action == .notenPenalty || action == .flowerPigPenalty
    return MahjongFormDraft(
        action: action,
        winners: isPenalty ? [] : Array(active.prefix(1)),
        payer: (!isPenalty && active.count == 2) ? active[1] : -1,
        fan: "0",
        winnerFans: Array(repeating: "0", count: count),
        kongKind: .exposed,
        payment: .onePayer,
        deltas: Array(repeating: "0", count: count),
        refunds: [],
        note: "",
        winKind: .normal,
        linkKong: true,
        generic: false,
        penaltyAmount: isPenalty ? String(session.setup.baseScore) : nil
    )
}

func createMahjongFormForWinner(
    action: MahjongActionType,
    session: MahjongSessionState,
    winnerIndex: Int
) -> MahjongFormDraft {
    var draft = createMahjongForm(action: action, session: session)
    let active = activeMahjongPlayers(session)
    guard active.contains(winnerIndex) else {
        draft.winners = []
        return draft
    }
    draft.winners = [winnerIndex]
    if draft.payer == winnerIndex {
        draft.payer = active.first(where: { $0 != winnerIndex }) ?? -1
    }
    return draft
}

func isMahjongManualAction(_ action: MahjongActionType) -> Bool {
    action == .adjustment || action == .notenPenalty || action == .flowerPigPenalty
}

func mahjongParseInteger(_ text: String, signed: Bool = false) -> Int? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if signed {
        guard let value = Int(trimmed), value >= MahjongContract.minScore, value <= MahjongContract.maxScore else { return nil }
        return value
    } else {
        guard trimmed.allSatisfy(\.isNumber), let value = Int(trimmed), value >= 0, value <= MahjongContract.maxScore else { return nil }
        return value
    }
}

func mahjongOpponentOptions(session: MahjongSessionState, form: MahjongFormDraft) -> [Int] {
    let available = activeMahjongPlayers(session).filter { !form.winners.contains($0) }
    guard form.winners.count == 1, let winner = form.winners.first else { return available }
    let count = session.scores.count
    return available.sorted { a, b in
        ((b - winner + count) % count) < ((a - winner + count) % count)
    }
}

func reconcileMahjongPayer(session: MahjongSessionState, form: MahjongFormDraft) -> MahjongFormDraft {
    var next = form
    let options = mahjongOpponentOptions(session: session, form: next)
    if !options.contains(next.payer) {
        next.payer = options.count == 1 ? options[0] : -1
    }
    return next
}

func mahjongKongLinkHint(session: MahjongSessionState, form: MahjongFormDraft) -> String {
    guard form.action == .discardWin, !form.winners.isEmpty, form.payer >= 0 else { return "" }
    let prior = recentMahjongKongs(session, seatIndex: form.payer)
    if form.winKind == .rob, let first = prior.first, first.kongKind == .added {
        if first.deltas.contains(where: { $0 != 0 }) {
            return NSLocalizedString("mahjong_reverse_added_kong", value: "同时退还上一笔补杠分", comment: "")
        }
        if session.setup.tableOptions.kongMode == .fan {
            return NSLocalizedString("mahjong_remove_added_kong_fan", value: "同时取消上一笔补杠加番", comment: "")
        }
        return ""
    }
    if form.winKind == .after, mahjongCapabilities(session.setup.ruleset).continueAfterWin {
        let total = prior.reduce(0) { $0 + $1.deltas[form.payer] }
        guard total > 0 else { return "" }
        if total % form.winners.count == 0 {
            return String(
                format: NSLocalizedString("mahjong_kong_transfer_each_fmt", value: "呼叫转移：每人转 %d 分", comment: ""),
                total / form.winners.count
            )
        }
        return String(
            format: NSLocalizedString("mahjong_kong_transfer_total_fmt", value: "呼叫转移：共转 %d 分", comment: ""),
            total
        )
    }
    return ""
}

func mahjongFormIntent(form: MahjongFormDraft, session: MahjongSessionState) -> MahjongSettlementIntent {
    let manual = isMahjongManualAction(form.action)
    let special = manual || form.action == .draw || form.action == .kongRefund
    let kongMode = session.setup.tableOptions.kongMode
    let kongPays = form.action == .kong && kongMode == .fixed
    var manualDeltas: [Int]?
    if manual {
        var parsed: [Int] = []
        var allValid = true
        for raw in form.deltas {
            guard let value = mahjongParseInteger(raw.isEmpty ? "0" : raw, signed: true),
                  value >= Int(Int32.min), value <= Int(Int32.max) else {
                allValid = false
                break
            }
            parsed.append(value)
        }
        manualDeltas = allValid ? parsed : nil
    }

    if let penaltyRaw = form.penaltyAmount {
        let active = activeMahjongPlayers(session)
        let parsedValue = mahjongParseInteger(penaltyRaw, signed: false)
        let value = parsedValue ?? 0
        let totalCheck = value.multipliedReportingOverflow(by: form.winners.count)
        let fitsInt32 = !totalCheck.overflow
            && totalCheck.partialValue <= Int(Int32.max)
            && value <= Int(Int32.max)
        let valid = active.contains(form.payer)
            && !form.winners.contains(form.payer)
            && !form.winners.isEmpty
            && form.winners.allSatisfy { active.contains($0) }
            && value > 0
            && fitsInt32
        manualDeltas = valid ? mahjongSeatIndexes(session.scores.count).map { i in
            if i == form.payer { return -totalCheck.partialValue }
            return form.winners.contains(i) ? value : 0
        } : nil
    }

    let payerIndexes: [Int] = (form.action == .discardWin || (kongPays && form.payment == .onePayer))
        ? [form.payer]
        : []
    let factor = special ? 0 : (mahjongParseInteger(form.fan.isEmpty ? "0" : form.fan) ?? -1)
    let winnerFactors: [Int]? = form.action == .discardWin
        ? form.winnerFans.map { mahjongParseInteger($0.isEmpty ? "0" : $0) ?? -1 }
        : nil

    return MahjongSettlementIntent(
        actionType: form.action,
        winnerIndexes: special ? [] : form.winners,
        payerIndexes: payerIndexes,
        factor: factor,
        winnerFactors: winnerFactors,
        kongKind: form.action == .kong ? form.kongKind : nil,
        paymentMode: form.action == .kong ? form.payment : nil,
        manualDeltas: manualDeltas,
        sourceIndex: (kongPays && form.kongKind == .exposed && form.payer >= 0) ? form.payer : nil,
        winKind: form.winKind,
        linkKong: form.linkKong && !mahjongKongLinkHint(session: session, form: form).isEmpty,
        refundEntryIds: form.action == .kongRefund ? form.refunds : nil,
        note: form.note
    )
}

func refundableMahjongEntries(_ session: MahjongSessionState) -> [MahjongLedgerEntry] {
    let refunded = Set(session.ledger.flatMap { ($0.refundEntryIds ?? []) + ($0.linkedKongIds ?? []) })
    return session.ledger.filter { entry in
        entry.actionType == .kong
            && entry.handNumber == session.handNumber
            && !refunded.contains(entry.id)
            && entry.deltas.contains(where: { $0 != 0 })
            && !entry.winnerIndexes.contains(where: { session.currentHandWinnerIndexes.contains($0) })
    }
}

func mahjongIsCapped(_ setup: MahjongSetupResult, tier: Int) -> Bool {
    guard let limit = mahjongCapTier(setup) else { return false }
    return tier > limit
}

func mahjongTierUnit(_ fanModel: MahjongFanModel) -> String {
    fanModel == .multiplicative
        ? NSLocalizedString("mahjong_unit_times", value: "倍", comment: "")
        : NSLocalizedString("mahjong_unit_fan", value: "番", comment: "")
}

func mahjongActionLabel(_ action: MahjongActionType) -> String {
    switch action {
    case .selfDraw: return NSLocalizedString("mahjong_stats_self_draw", value: "自摸", comment: "")
    case .discardWin: return NSLocalizedString("mahjong_discard_win", value: "点炮胡", comment: "")
    case .kong: return NSLocalizedString("mahjong_action_kong_points", value: "杠分", comment: "")
    case .draw: return NSLocalizedString("mahjong_action_draw", value: "流局", comment: "")
    case .notenPenalty: return NSLocalizedString("mahjong_action_noten", value: "查叫", comment: "")
    case .flowerPigPenalty: return NSLocalizedString("mahjong_action_flower_pig", value: "花猪", comment: "")
    case .kongRefund: return NSLocalizedString("mahjong_action_kong_refund", value: "退杠分", comment: "")
    case .transfer: return NSLocalizedString("mahjong_action_transfer", value: "转分", comment: "")
    case .adjustment: return NSLocalizedString("mahjong_action_adjust", value: "手动调分", comment: "")
    case .seatChange: return NSLocalizedString("mahjong_action_seat_change", value: "换人", comment: "")
    }
}

func mahjongPanelTitle(_ form: MahjongFormDraft) -> String {
    if form.generic { return NSLocalizedString("mahjong_score_hand", value: "本手记分", comment: "") }
    switch form.action {
    case .discardWin: return NSLocalizedString("mahjong_stats_hu", value: "胡牌", comment: "")
    case .kong: return NSLocalizedString("mahjong_kong_short", value: "杠", comment: "")
    case .adjustment: return NSLocalizedString("mahjong_action_adjust", value: "手动调分", comment: "")
    default: return mahjongActionLabel(form.action)
    }
}

func mahjongEntryNamesList(ledger: [MahjongLedgerEntry], initialNames: [String]) -> [[String]] {
    var current = initialNames
    return ledger.map { entry in
        if let assignment = entry.seatAssignment,
           assignment.seatIndex >= 0, assignment.seatIndex < current.count {
            current[assignment.seatIndex] = assignment.name
        }
        return current
    }
}

struct MahjongLedgerHand: Identifiable, Equatable {
    let handNumber: Int
    var lines: [String]
    var names: [String]
    var net: [Int]
    var total: [Int]
    var id: Int { handNumber }
}

func mahjongLedgerHands(entries: [MahjongLedgerEntry], initialNames: [String]) -> [MahjongLedgerHand] {
    var hands: [MahjongLedgerHand] = []
    let snapshots = mahjongEntryNamesList(ledger: entries, initialNames: initialNames)
    for (index, entry) in entries.enumerated() {
        let names = snapshots[index]
        if hands.last?.handNumber != entry.handNumber {
            hands.append(MahjongLedgerHand(
                handNumber: entry.handNumber,
                lines: [],
                names: names,
                net: Array(repeating: 0, count: entry.deltas.count),
                total: entry.scoresAfter
            ))
        }
        var last = hands.removeLast()
        last.names = names
        last.total = entry.scoresAfter
        var payments: [String] = []
        for (seat, delta) in entry.deltas.enumerated() {
            last.net[seat] += delta
            if delta != 0 && (entry.actionType == .selfDraw || entry.actionType == .discardWin || entry.actionType == .kong) {
                let verb = delta > 0
                    ? NSLocalizedString("mahjong_receives_short", value: "收", comment: "")
                    : NSLocalizedString("mahjong_pays_short", value: "付", comment: "")
                payments.append("\(names[seat])\(verb)\(abs(delta))")
            }
        }
        let desc = mahjongLedgerDescription(entry, names: names)
        last.lines.append(payments.isEmpty ? desc : "\(desc)\n\(payments.joined(separator: "  "))")
        hands.append(last)
    }
    return hands.reversed()
}

func mahjongLedgerDescription(_ entry: MahjongLedgerEntry, names: [String]) -> String {
    var label = mahjongActionLabel(entry.actionType)
    if entry.actionType == .kong {
        switch entry.kongKind {
        case .added: label = NSLocalizedString("mahjong_kong_added", value: "补杠", comment: "")
        case .concealed: label = NSLocalizedString("mahjong_kong_concealed", value: "暗杠", comment: "")
        case .exposed, .none: label = NSLocalizedString("mahjong_kong_exposed", value: "明杠", comment: "")
        }
    }
    if entry.winKind == .flower { label = NSLocalizedString("mahjong_win_after_kong", value: "杠上花", comment: "") }
    if entry.winKind == .rob {
        label = (entry.linkedKongIds?.isEmpty == false)
            ? NSLocalizedString("mahjong_rob_kong_reversed", value: "抢杠胡(退补杠)", comment: "")
            : NSLocalizedString("mahjong_rob_kong", value: "抢杠胡", comment: "")
    }
    if entry.winKind == .after {
        label = (entry.linkedKongIds?.isEmpty == false)
            ? NSLocalizedString("mahjong_after_kong_transfer", value: "杠上炮(转移)", comment: "")
            : NSLocalizedString("mahjong_after_kong", value: "杠上炮", comment: "")
    }
    if entry.actionType == .discardWin, let payer = entry.payerIndexes.first, names.indices.contains(payer) {
        let act = entry.winKind == .rob
            ? "\(names[payer])\(NSLocalizedString("mahjong_robbed_suffix", value: "被抢杠", comment: ""))"
            : "\(names[payer]) · \(NSLocalizedString("mahjong_stats_deal_in", value: "点炮", comment: ""))"
        let winLabel = (entry.winKind == nil || entry.winKind == .normal)
            ? NSLocalizedString("mahjong_stats_hu", value: "胡牌", comment: "")
            : label
        label = "\(act) · \(winLabel)"
    }
    if entry.actionType == .seatChange, let assignment = entry.seatAssignment {
        return String(
            format: NSLocalizedString("mahjong_seat_change_desc_fmt", value: "%1$@ · %2$d座 → %3$@", comment: ""),
            label,
            assignment.seatIndex + 1,
            assignment.name
        )
    }
    let unit = mahjongTierUnit(entry.fanModelUsed ?? .exponential)
    let winners = entry.winnerIndexes.compactMap { idx -> String? in
        guard names.indices.contains(idx) else { return nil }
        let fan = (entry.winnerFactors != nil && idx < entry.winnerFactors!.count) ? entry.winnerFactors![idx] : entry.factor
        if entry.actionType == .discardWin || entry.actionType == .selfDraw {
            return "\(names[idx]) \(fan)\(unit)"
        }
        return names[idx]
    }.joined(separator: "、")

    var parts = [label]
    if !winners.isEmpty { parts.append(winners) }
    if entry.actionType == .kong, !entry.deltas.contains(where: { $0 != 0 }) {
        parts.append(NSLocalizedString("mahjong_no_points", value: "不计分", comment: ""))
    }
    if !entry.note.isEmpty { parts.append(entry.note) }
    return parts.joined(separator: " · ")
}

func mahjongEffectText(session: MahjongSessionState, draft: MahjongFormDraft, trial: MahjongReduceResult) -> String {
    let action = draft.action
    let kongMode = session.setup.tableOptions.kongMode
    if !trial.accepted || trial.entry == nil {
        if trial.reason == "invalid_factor" {
            return NSLocalizedString("mahjong_err_fan_range", value: "番数需为 0～30 的整数", comment: "")
        }
        if trial.reason == "score_overflow" {
            return NSLocalizedString("mahjong_err_score_overflow", value: "分值超出范围，请调小番数", comment: "")
        }
        if action == .adjustment {
            return trial.reason == "not_zero_sum"
                ? NSLocalizedString("mahjong_err_zero_sum", value: "四家分差总和须为 0", comment: "")
                : ""
        }
        if action == .kongRefund { return "" }
        if draft.winners.isEmpty {
            return draft.penaltyAmount != nil
                ? NSLocalizedString("mahjong_hint_select_recipient", value: "请选择收分方", comment: "")
                : NSLocalizedString("mahjong_hint_select_winner", value: "请选择胡牌玩家", comment: "")
        }
        if draft.payer < 0 && !(action == .kong && kongMode != .fixed) {
            if draft.winKind == .rob {
                return NSLocalizedString("mahjong_hint_select_robbed", value: "请选择被抢杠方", comment: "")
            }
            if action == .discardWin {
                return NSLocalizedString("mahjong_hint_select_discarder", value: "请选择点炮方", comment: "")
            }
            return NSLocalizedString("mahjong_hint_select_payer", value: "请选择付分方", comment: "")
        }
        return ""
    }

    if action == .kong {
        if kongMode == .none { return NSLocalizedString("mahjong_kong_no_points_hint", value: "仅记录杠牌，不即时计分", comment: "") }
        if kongMode == .fan {
            let rates = session.setup.tableOptions.kongs
            let idx = draft.kongKind == .exposed ? 0 : (draft.kongKind == .added ? 1 : 2)
            let bonus = idx < rates.count ? rates[idx] : 0
            return String(
                format: NSLocalizedString("mahjong_kong_fan_bonus_fmt", value: "胡牌时自动 +%d 番", comment: ""),
                bonus
            )
        }
        let amount = trial.entry?.resolvedAmount ?? 0
        if draft.payment == .onePayer, session.setup.playerNames.indices.contains(draft.payer) {
            return String(
                format: NSLocalizedString("mahjong_kong_one_pays_fmt", value: "%1$@付 %2$d 分", comment: ""),
                session.setup.playerNames[draft.payer],
                amount
            )
        }
        return String(
            format: NSLocalizedString("mahjong_kong_each_pays_fmt", value: "其余各付 %d 分", comment: ""),
            amount
        )
    }

    guard action == .selfDraw || action == .discardWin else { return "" }
    var items: [String] = []
    if draft.winKind != .normal {
        items.append(NSLocalizedString("mahjong_total_fan_hint", value: "请填含牌型的总番数", comment: ""))
    }
    if action == .selfDraw {
        let bonus = NSLocalizedString("mahjong_self_draw_rule", value: "自摸加分", comment: "")
        switch session.setup.tableOptions.selfMode {
        case .base: items.append(bonus + " · " + NSLocalizedString("mahjong_self_bonus_base", value: "加底", comment: ""))
        case .fan: items.append(bonus + " · " + NSLocalizedString("mahjong_self_bonus_fan", value: "加番", comment: ""))
        case .plain: break
        }
    }
    let next = trial.state
    if next.handNumber != session.handNumber, session.setup.playerNames.indices.contains(next.dealerIndex) {
        items.append(String(
            format: NSLocalizedString("mahjong_next_dealer_fmt", value: "下庄：%@", comment: ""),
            session.setup.playerNames[next.dealerIndex]
        ))
    } else {
        let remaining = max(0, session.scores.count - next.currentHandWinnerIndexes.count)
        items.append(String(
            format: NSLocalizedString("mahjong_remaining_players_fmt", value: "本手余 %d 人未胡", comment: ""),
            remaining
        ))
    }
    return items.joined(separator: " · ")
}

func mahjongReasonText(_ reason: String?) -> String {
    switch reason {
    case "invalid_factor": return NSLocalizedString("mahjong_err_fan_range", value: "番数需为 0～30 的整数", comment: "")
    case "not_zero_sum", "penalty_not_zero_sum": return NSLocalizedString("mahjong_err_zero_sum", value: "四家分差总和须为 0", comment: "")
    case "score_overflow": return NSLocalizedString("mahjong_err_score_overflow", value: "分值超出范围，请调小番数", comment: "")
    case "invalid_seat_change": return NSLocalizedString("mahjong_err_seat_change", value: "请输入新的玩家名称", comment: "")
    default: return NSLocalizedString("mahjong_err_invalid_entry", value: "请检查录入信息", comment: "")
    }
}

// MARK: - Style & Setup Memory

extension MultiScoreboardStyle {
    static func fromMahjongColor(_ color: String) -> MultiScoreboardStyle {
        let upper = color.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if let solid = SolidColor.allCases.first(where: { "#" + $0.hex == upper || $0.hex == upper }) {
            return MultiScoreboardStyle(mode: .solid, solidColor: solid)
        }
        return MultiScoreboardStyle(mode: .colorful, solidColor: .ink)
    }

    var mahjongColorString: String {
        mode == .solid ? "#" + solidColor.hex : ""
    }
}

enum MahjongSetupMemory {
    private static func key(for ruleset: MahjongRuleset) -> String {
        "mahjong_native_setup_\(ruleset.rawValue)"
    }

    static func localizedDefaultSeats() -> [String] {
        [
            NSLocalizedString("mahjong_seat_east", value: "东", comment: ""),
            NSLocalizedString("mahjong_seat_south", value: "南", comment: ""),
            NSLocalizedString("mahjong_seat_west", value: "西", comment: ""),
            NSLocalizedString("mahjong_seat_north", value: "北", comment: "")
        ]
    }

    static func load(ruleset: MahjongRuleset) -> MahjongSetupResult {
        if let data = UserDefaults.standard.data(forKey: key(for: ruleset)),
           let decoded = try? JSONDecoder().decode(MahjongSetupResult.self, from: data) {
            return normalizeMahjongSetup(decoded, defaultSeatNames: localizedDefaultSeats())
        }
        return createDefaultMahjongSetup(ruleset: ruleset, seatNames: localizedDefaultSeats())
    }

    static func save(_ setup: MahjongSetupResult) {
        let normalized = normalizeMahjongSetup(setup, defaultSeatNames: localizedDefaultSeats())
        if let data = try? JSONEncoder().encode(normalized) {
            UserDefaults.standard.set(data, forKey: key(for: normalized.ruleset))
        }
    }

    static func updateColor(_ color: String, for ruleset: MahjongRuleset) {
        var current = load(ruleset: ruleset)
        current.tableOptions.color = color
        save(current)
    }
}
