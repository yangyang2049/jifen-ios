import ScoreCore
import SwiftUI

/// Result handed back to the main view after a shot picker confirms.
struct PairDoublesShotSubmission {
    let kind: PairKind
    let choice: Int
    let balls: [Int]
    let detail: PairShotDetail?
}

private struct PairPickerScore: View {
    let match: PairMatch
    let flipped: Bool
    let short: Bool

    var body: some View {
        HStack(spacing: 0) {
            ForEach(flipped ? [1, 0] : [0, 1], id: \.self) { side in
                VStack(spacing: 0) {
                    PairPlayerStrip(match: match, side: side, shooter: PairDoublesDerive.shooter(match),
                        waitSeat: PairDoublesDerive.waitSeat(match), batonSeat: -1, pending: false,
                        wide: true, height: short ? 42 : 54)
                    Text(String(match.score.indices.contains(side) ? match.score[side] : 0))
                        .font(.system(size: 140, weight: .bold))
                        .sharedScoreSize(140).lineLimit(1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(PairDoublesPalette.team(side))
            }
        }
        .scoreSizeGroup()
    }
}

// MARK: - Tracked fouls

struct PairFoulDraft {
    var balls: Set<Int> = []
    var off: Set<Int> = []
    var white = PairBallEvent.onTable
    var black = PairBallEvent.onTable
    var reasons: [String] = []
    var wrongPocket = false
    var decision: PairBreakDecision?
    var breaker = -1

    var hasObject: Bool { !balls.isEmpty || !off.isEmpty || black != .onTable }
    var hasFacts: Bool { hasObject || white != .onTable }
    var canSelectDry: Bool { !hasFacts && reasons.allSatisfy { $0 == "noContact" || $0 == "noRail" } }
    func allows(_ id: String) -> Bool {
        PoolDoubles.foulReasonAvailable(id: id, hasObjectEvent: hasObject, hasBallEvent: hasFacts)
    }
    mutating func revise() {
        reasons = reasons.filter { allows($0) }
        if decision == .stay && (white != .onTable || black != .pocketed) { decision = nil }
        if black != .pocketed { wrongPocket = false }
    }
    mutating func pick(_ n: Int, offTable: Bool) {
        let selected = (offTable ? off : balls).contains(n)
        off.remove(n)
        balls.remove(n)
        if !selected {
            if offTable { off.insert(n) } else { balls.insert(n) }
        }
        revise()
    }
    var detail: PairShotDetail {
        PairShotDetail(white: white, black: black, off: off.sorted(), foul: true, reasons: reasons,
                       calledPocket: wrongPocket ? false : nil, breakDecision: decision)
    }
}

struct PairDoublesFoulDetailPopup: View {
    let match: PairMatch
    let flipped: Bool
    let onCancel: () -> Void
    let onConfirm: (PairShotDetail, [Int], Int) -> Void
    @State private var draft: PairFoulDraft
    @State private var loss: Bool
    @State private var dry = false
    @State private var offMode = false
    @State private var extra = false
    @State private var showReasons = false

    init(initialDetail: PairShotDetail?, initialBalls: [Int] = [], match: PairMatch, flipped: Bool = false,
         onCancel: @escaping () -> Void, onConfirm: @escaping (PairShotDetail, [Int], Int) -> Void) {
        self.match = match
        self.flipped = flipped
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        var facts = PairFoulDraft(balls: Set(initialBalls), off: Set(initialDetail?.off ?? []),
                                  white: initialDetail?.white ?? .onTable, black: initialDetail?.black ?? .onTable,
                                  reasons: initialDetail?.reasons ?? [])
        facts.revise()
        _draft = State(initialValue: facts)
        _loss = State(initialValue: !match.opening && facts.black != .onTable)
    }

    private var losing: Bool { loss || (dry && match.warned) }
    private var firstSeat: Int { 2 * PoolDoubles.nextBreakSide(match, won: 1 - match.side) }
    private var choice: Int { losing && draft.breaker < 0 ? firstSeat : draft.breaker }
    private var canConfirm: Bool { !loss || draft.black != .onTable }
    private let green = PairDoublesPalette.pickerAction
    private let panelBackground = PairDoublesPalette.pickerPanel

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > proxy.size.height
            let short = proxy.size.height < 390
            VStack(spacing: 0) {
                PairPickerScore(match: match, flipped: flipped, short: short)
                rulings(short: short)
                BilliardsPanelContent(maxHeight: max(108, proxy.size.height - (wide ? 190 : 270))) {
                    VStack(spacing: 6) {
                        if dry { dryOptions }
                        else if loss && !extra { lossOptions }
                        else { ballGrid(wide: wide) }
                        if !match.rules.singles && losing && !extra && match.score[1 - match.side] + 1 < match.rules.target {
                            nextBreaker
                        }
                    }.padding(.horizontal, Theme.Inset.control).padding(.vertical, Theme.Inset.chip)
                }
                footer(wide: wide).padding(.horizontal, Theme.Inset.control).padding(.bottom, Theme.Inset.small)
            }
            .foregroundStyle(.white).background(panelBackground.ignoresSafeArea())
            .accessibilityHidden(showReasons)
            if showReasons {
                PairDoublesFoulReasonPopup(facts: draft, cancel: { showReasons = false }) {
                    draft.reasons = $0
                    showReasons = false
                }
            }
        }
    }

    private func option(_ title: String, _ selected: Bool, _ id: String, danger: Bool = false,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .medium)).lineLimit(2).minimumScaleFactor(0.72)
                .padding(.horizontal, Theme.Inset.mini).frame(maxWidth: .infinity, minHeight: 40)
                .background(selected ? (danger ? PairDoublesPalette.dangerSelection : green) : PairDoublesPalette.card,
                            in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain).accessibilityIdentifier(id).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func ruling(_ short: Bool, _ title: String, _ selected: Bool, _ id: String,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: short ? 13 : 14, weight: .medium))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.72)
                .padding(.horizontal, Theme.xs)
                .frame(maxWidth: .infinity)
                .frame(height: short ? 36 : 44)
                .background(selected ? green : PairDoublesPalette.card)
                .overlay(alignment: .bottom) {
                    if selected {
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: 9))
                            path.addLine(to: CGPoint(x: 9, y: 0))
                            path.addLine(to: CGPoint(x: 18, y: 9))
                            path.closeSubpath()
                        }
                        .fill(panelBackground)
                        .frame(width: 18, height: 9)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func rulings(short: Bool) -> some View {
        HStack(spacing: 0) {
            if match.opening && draft.black == .pocketed {
                ruling(short, pairText("pair_behind", "Behind the line"), draft.decision != .stay, "pair_penalty_free") { draft.decision = nil }
                ruling(short, pairText("pair_stay", "Play from spot"), draft.decision == .stay, "pair_break_stay") { draft.decision = .stay }
                    .disabled(draft.white != .onTable).opacity(draft.white == .onTable ? 1 : 0.45)
            } else {
                ruling(short, pairText(match.opening ? "pair_behind" : "pair_free", "Ball in hand"), !dry && !loss, "pair_penalty_free") {
                    dry = false
                    loss = false
                    extra = false
                    draft.decision = nil
                    draft.breaker = -1
                    if !match.opening { draft.black = .onTable }
                    draft.revise()
                }
                if match.opening {
                    ruling(short, pairText("pair_break_violation", "Illegal break"), dry, "pair_break_dry") {
                        dry = true
                        draft.decision = match.warned ? .loss : .accept
                        draft.breaker = -1
                    }.disabled(!draft.canSelectDry).opacity(draft.canSelectDry ? 1 : 0.45)
                } else {
                    ruling(short, pairText("pair_loss", "Loss of rack"), loss, "pair_penalty_loss") { loss = true; extra = false }
                }
            }
        }
    }

    private var dryOptions: some View {
        VStack(spacing: 5) {
            Text(pairText("pair_dry", "Illegal break")).font(.caption)
            if match.warned {
                Text(pairText("pair_loss", "Loss of rack")).foregroundStyle(PairDoublesPalette.danger)
            } else {
                HStack {
                    option(pairText("pair_accept", "Accept"), draft.decision == .accept, "pair_accept") {
                        draft.decision = .accept; draft.breaker = -1
                    }
                    option(pairText("pair_repeat", "Retry"), draft.breaker == match.breaker, "pair_repeat") {
                        draft.decision = .rerack; draft.breaker = match.breaker
                    }
                }
                HStack {
                    ForEach(match.rules.singles ? [2 * (1 - match.side)] : [2 * (1 - match.side), 2 * (1 - match.side) + 1], id: \.self) { seat in
                        option(pairTextFormat("pair_retry", "Retry · %@", match.rules.names[seat]), draft.breaker == seat, "pair_retry_\(seat)") {
                            draft.decision = .rerack; draft.breaker = seat
                        }
                    }
                }
            }
        }
    }

    private var lossOptions: some View {
        HStack {
            special(white: false, event: .pocketed)
            special(white: false, event: .offTable)
            if match.rules.callBlack && PoolDoubles.groupCleared(match) {
                option(pairText("pair_wrong_pocket_hint", "Wrong pocket"), draft.wrongPocket, "pair_loss_wrong_pocket", danger: true) {
                    draft.black = .pocketed; draft.wrongPocket = true; draft.revise()
                }
            }
        }
    }

    private var nextBreaker: some View {
        HStack {
            Text(pairText("pair_next_shooter", "Next breaker")).font(.caption)
            ForEach([firstSeat, firstSeat + 1], id: \.self) { seat in
                option(match.rules.names[seat], choice == seat, "pair_next_\(seat)") { draft.breaker = seat }
            }
        }
    }

    private func special(white: Bool, event: PairBallEvent) -> some View {
        let key = (white ? "pair_cue_" : "pair_black_") + (event == .pocketed ? "pocket" : "off")
        let selected = white ? draft.white == event : draft.black == event && !draft.wrongPocket
        return option(pairText(key, key), selected, key, danger: !white && loss) {
            if white { draft.white = selected ? .onTable : event }
            else {
                draft.black = selected ? .onTable : event
                draft.wrongPocket = false
                draft.breaker = -1
            }
            draft.revise()
        }
    }

    private func ballGrid(wide: Bool) -> some View {
        let layout = wide ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 6))
        let tabs = wide ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            tabs {
                option(pairText("pair_pocket_mode", "Pocket"), !offMode, "pair_pocket_mode") { offMode = false }
                option(pairText("pair_off_mode", "Off table"), offMode, "pair_off_mode") { offMode = true }
            }.frame(width: wide ? 54 : nil)
            VStack(spacing: 5) {
                ballRow(1)
                ballRow(9)
            }
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    special(white: true, event: .pocketed)
                    special(white: true, event: .offTable)
                }
                if match.opening {
                    HStack(spacing: 4) {
                        special(white: false, event: .pocketed)
                        special(white: false, event: .offTable)
                    }
                }
            }.frame(width: wide ? 158 : nil)
        }
    }

    private func ballRow(_ start: Int) -> some View {
        HStack(spacing: 2) {
            ForEach(start..<(start + 7), id: \.self) { n in
                let selected = draft.balls.contains(n) || draft.off.contains(n)
                let removed = PoolDoubles.ballRemoved(match, n)
                Button { draft.pick(n, offTable: offMode) } label: {
                    ThreePoolNumberBall(value: removed ? -n : n, diameter: 34)
                        .overlay(Circle().stroke(draft.off.contains(n) ? PairDoublesPalette.danger : PairDoublesPalette.green, lineWidth: selected ? 3 : 0))
                        .frame(maxWidth: .infinity, minHeight: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(removed)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier(offMode ? "pair_off_ball_\(n)" : "pair_pick_ball_\(n)")
            }
        }
    }

    private var quickReasons: some View {
        HStack(spacing: 4) {
            ForEach(PoolDoubles.foulResultReasons, id: \.self) { id in
                let key = id == "noContact" ? "pair_quick_no_contact" : id == "noRail" ? "pair_quick_no_rail" : "pair_wrong_first"
                option(pairText(key, id), draft.reasons.contains(id), "pair_quick_\(id)") {
                    draft.reasons = PoolDoubles.toggleFoulReason(draft.reasons, id: id)
                }.disabled(!draft.allows(id)).opacity(draft.allows(id) ? 1 : 0.4)
            }
        }
    }

    private func footer(wide: Bool) -> some View {
        let quick = !match.opening && !loss && !dry
        let title = !canConfirm ? "pair_choose_loss" : losing ? "pair_confirm_loss" : "pair_confirm_foul"
        let count = draft.reasons.filter { !quick || !PoolDoubles.foulResultReasons.contains($0) }.count
        return VStack(spacing: 6) {
            if quick && !wide { quickReasons }
            HStack(spacing: 8) {
                if quick && wide { quickReasons.frame(maxWidth: 244) }
                if loss {
                    option(pairText("pair_extra_balls", "Other balls"), extra, "pair_extra_balls") { extra.toggle() }
                }
                PairDoublesPopupButton(label: pairText("cancel", "Cancel"), id: "pair_foul_cancel", action: onCancel)
                    .frame(maxWidth: quick && wide ? 106 : 240)
                HStack(spacing: 0) {
                    Button { onConfirm(draft.detail, draft.balls.sorted(), choice) } label: {
                        Text(pairText(title, "Confirm")).font(.system(size: 15, weight: .bold))
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }.disabled(!canConfirm).accessibilityIdentifier("pair_foul_confirm")
                    if !loss && !dry {
                        Divider().overlay(Color.white.opacity(0.4))
                        Button { showReasons = true } label: {
                            HStack(spacing: 4) {
                                Text(pairText("pair_other_short", "Other") + (count > 0 ? " (\(count))" : ""))
                                Image(systemName: "chevron.up")
                            }.font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.65)
                                .frame(width: 76, height: 44).contentShape(Rectangle())
                        }.accessibilityLabel(pairText("pair_foul_reasons", "Other fouls"))
                            .accessibilityValue(String(count))
                            .accessibilityIdentifier("pair_reason_open")
                    }
                }
                .buttonStyle(.plain).foregroundStyle(.white).frame(height: 46)
                .background(losing ? PairDoublesPalette.loss : green, in: Capsule()).opacity(canConfirm ? 1 : 0.55)
            }
        }
    }
}

// MARK: - Win / loss decision (next breaker + called pocket verdict)

struct PairDoublesDecisionPopup: View {
    let won: Bool
    let nextSeats: [Int]
    let names: [String]
    let calledPocket: Bool?
    var clearanceHint: String? = nil
    let onConfirm: (_ choice: Int, _ calledPocket: Bool?) -> Void
    let onCancel: () -> Void

    @State private var chosen: Int

    init(
        won: Bool,
        nextSeats: [Int],
        names: [String],
        calledPocket: Bool?,
        clearanceHint: String? = nil,
        onConfirm: @escaping (Int, Bool?) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.won = won
        self.nextSeats = nextSeats
        self.names = names
        self.calledPocket = calledPocket
        self.clearanceHint = clearanceHint
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        _chosen = State(initialValue: nextSeats.first ?? -1)
    }

    var body: some View {
        PairDoublesBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 14) {
                Text(won ? (clearanceHint ?? pairText("pair_win", "Group cleared, 8 legally potted")) : pairText("pair_loss", "Loss of rack"))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)

                if let calledPocket {
                    Text(calledPocket ? pairText("pair_correct_pocket", "Correct pocket") : pairText("pair_wrong_pocket_hint", "8-ball in the wrong pocket"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(calledPocket ? PairDoublesPalette.selectedText : PairDoublesPalette.danger)
                        .padding(.horizontal, Theme.spacing)
                        .frame(height: 30)
                        .background(calledPocket ? PairDoublesPalette.selected : PairDoublesPalette.uncalled, in: Capsule())
                        .accessibilityIdentifier("pair_decision_pocket")
                }

                if chosen >= 0 {
                    VStack(spacing: 6) {
                        Text(pairText("pair_next", "Next breaker"))
                            .font(.system(size: 13))
                            .foregroundStyle(PairDoublesPalette.light)
                        HStack(spacing: 6) {
                            ForEach(nextSeats, id: \.self) { seat in
                                let name = names.indices.contains(seat) ? names[seat] : ""
                                Button {
                                    chosen = seat
                                } label: {
                                    Text(name)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(Color.white)
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, minHeight: 38)
                                        .background(chosen == seat ? PairDoublesPalette.highlight : PairDoublesPalette.card)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("pair_next_\(seat)")
                            }
                        }
                    }
                }
            }
        } actions: {
            HStack(spacing: 10) {
                PairDoublesPopupButton(label: pairText("cancel", "Cancel"), id: "pair_decision_cancel", action: onCancel)
                PairDoublesPopupButton(
                    label: won ? pairText("pair_confirm_win", "Confirm rack win") : pairText("pair_confirm_loss", "Confirm rack loss"),
                    primary: true,
                    id: "pair_decision_confirm"
                ) {
                    onConfirm(chosen, calledPocket)
                }
            }
        }
    }
}

// MARK: - Per-shot tracked picker (pot / cue / 8-ball / group assign / called pocket)

struct PairDoublesTrackPickerPopup: View {
    let match: PairMatch
    let flipped: Bool
    let onFoul: (PairShotDetail, [Int]) -> Void
    let onCancel: () -> Void
    let onConfirm: (_ kind: PairKind, _ choice: Int, _ balls: [Int], _ detail: PairShotDetail) -> Void

    @State private var balls: Set<Int> = []
    @State private var white: PairBallEvent
    @State private var black: PairBallEvent
    @State private var pocket: Int
    @State private var suit: Int = -1
    @State private var chosenNext: Int = -1
    @State private var otherBalls = false

    init(
        match: PairMatch,
        flipped: Bool,
        onFoul: @escaping (PairShotDetail, [Int]) -> Void,
        onCancel: @escaping () -> Void,
        onConfirm: @escaping (PairKind, Int, [Int], PairShotDetail) -> Void
    ) {
        self.match = match
        self.flipped = flipped
        self.onFoul = onFoul
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        let stage = !match.opening && match.rules.trackBalls && PoolDoubles.groupCleared(match)
        _white = State(initialValue: .onTable)
        _black = State(initialValue: stage ? .pocketed : .onTable)
        _pocket = State(initialValue: stage && match.rules.callBlack ? 0 : -1)
    }

    private var blackStage: Bool {
        !match.opening && match.rules.trackBalls && PoolDoubles.groupCleared(match)
    }

    private var otherGroupStart: Int { match.solid == match.side ? 9 : 1 }
    private var otherGroupNumbers: [Int] { Array(otherGroupStart..<(otherGroupStart + 7)) }
    private var hasOtherGroupBalls: Bool { otherGroupNumbers.contains { !PoolDoubles.ballRemoved(match, $0) } }

    private var detail: PairShotDetail {
        PairShotDetail(
            white: white,
            black: black,
            off: [],
            foul: false,
            reasons: [],
            calledPocket: pocket < 0 ? nil : pocket == 0,
            breakDecision: nil
        )
    }

    private var sortedBalls: [Int] { balls.sorted() }

    private var baseOutcome: PairDetailedOutcome {
        PoolDoubles.detailedKind(match, balls: sortedBalls, detail: detail)
    }

    private var outcome: PairDetailedOutcome {
        if baseOutcome == .assign, suit >= 0 {
            return .kind(suit == 0 ? .solid : .stripe)
        }
        return baseOutcome
    }

    private var decidedKind: PairKind? {
        if case .kind(let k) = outcome { return k }
        return nil
    }

    private var canConfirm: Bool { decidedKind != nil }

    private var winnerSideForOutcome: Int? {
        guard let k = decidedKind else { return nil }
        if k == .win { return match.side }
        if k == .loss { return 1 - match.side }
        return nil
    }

    private var canChooseNextBreak: Bool {
        guard !match.rules.singles, let k = decidedKind, let w = winnerSideForOutcome else { return false }
        let current = match.score.indices.contains(w) ? match.score[w] : 0
        return current + 1 < match.rules.target
    }

    private var nextSideForOutcome: Int {
        guard let w = winnerSideForOutcome else { return match.side }
        return PoolDoubles.nextBreakSide(match, won: w)
    }

    private var choiceSeat: Int {
        guard let k = decidedKind, k == .win || k == .loss, canChooseNextBreak else { return -1 }
        let side = nextSideForOutcome
        return chosenNext >= 0 && (chosenNext >> 1) == side ? chosenNext : side * 2
    }

    private var confirmTitle: String {
        switch outcome {
        case .assign: return pairText("pair_assign", "Choose group")
        case .call: return pairText("pair_choose_pocket", "Was the 8-ball in the nominated pocket?")
        case .pending: return pairText("pair_confirm_shot", "Confirm shot")
        case .kind(let k):
            if k == .loss { return pairText("pair_confirm_loss", "Confirm rack loss") }
            if k == .win { return pairText("pair_confirm_win", "Confirm rack win") }
            if k == .foul { return pairText("pair_confirm_foul", "Confirm foul") }
            return pairText("pair_confirm_shot", "Confirm shot")
        }
    }

    private var hint: String {
        switch outcome {
        case .pending:
            return pairText("pair_track_hint", "Select pocketed balls; several per shot allowed")
        case .call:
            return pairText("pair_choose_pocket", "Was the 8-ball in the nominated pocket?")
        case .assign:
            return pairText("pair_choose", "Both groups were potted, choose your group")
        case .kind(let k):
            switch k {
            case .win:
                if let clearance = PoolDoubles.winClearance(match) {
                    return PairDoublesDerive.clearanceWinHint(match: match, clearance: clearance)
                }
                return pairText("pair_win", "Group cleared, 8 legally potted")
            case .loss:
                if black == .offTable { return pairText("pair_black_off", "8-ball off table") }
                if pocket == 1 { return pairText("pair_wrong_pocket_hint", "8-ball in the wrong pocket") }
                return pairText("pair_loss", "Loss of rack")
            case .foul:
                if match.opening && black == .offTable { return pairText("pair_break_black_off", "8 spotted, ball in hand behind the line") }
                return match.opening
                    ? pairText("pair_behind", "Ball in hand behind the head string")
                    : pairText("pair_free", "Opponent has ball in hand")
            case .miss: return pairText("pair_theirs", "Only opponent balls potted, change of turn")
            case .solid: return pairText("pair_set_solid", "Your group is solids, opponent is stripes")
            case .stripe: return pairText("pair_set_stripe", "Your group is stripes, opponent is solids")
            case .spot: return pairText("pair_spot", "Spot the 8 and continue")
            case .stay: return pairText("pair_stay", "Cue ball stays, play from where it lies")
            case .accept: return pairText("pair_accept", "Accept table with ball in hand")
            case .rerack: return pairText("pair_break_violation", "Break violation")
            case .blackMiss: return pairText("pair_black_miss", "Missed 8, pass play")
            case .safe: return pairText("pair_safe", "Safety, change of turn")
            case .pot:
                if match.opening { return pairText("pair_break_open", "Open table on the break, same team continues") }
                return (match.rules.singles || match.rules.byVisit)
                    ? pairText("pair_continue", "Team potted, same player continues")
                    : pairText("pair_partner", "Team potted, partner takes over")
            case .correct: return pairText("pair_correct", "Correct shooter")
            case .handicap: return pairText("race_handicap_log", "Handicap removed")
            case .remaining: return pairText("pair_remaining_adjust", "Adjust balls left")
            }
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let short = proxy.size.height < 390
            VStack(spacing: 0) {
                PairPickerScore(match: match, flipped: flipped, short: short)
                BilliardsPanelContent(maxHeight: max(126, proxy.size.height - 146)) {
                    choices
                        .padding(.horizontal, Theme.padding)
                        .padding(.top, Theme.Inset.control)
                }
                BilliardsShotActionRow(weights: [1, 2, 1], spacing: 10) {
                    PairDoublesPopupButton(label: pairText("cancel", "Cancel"), id: "pair_pot_cancel", action: onCancel)
                    PairDoublesPopupButton(label: confirmTitle, primary: true, enabled: canConfirm, id: "pair_pot_confirm", action: confirm)
                    PairDoublesPopupButton(label: pairText("trio_foul", "Foul"), id: "pair_edit_foul") {
                        onFoul(detail, balls.sorted())
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Theme.spacing)
                .padding(.vertical, Theme.Inset.small)
            }
            .foregroundStyle(.white)
            .background(PairDoublesPalette.pickerPanel.ignoresSafeArea())
        }
    }

    private var choices: some View {
            VStack(spacing: 8) {
                Text(blackStage ? pairText("pair_black_stage", "Your group is cleared · play the 8-ball") : pairText("pair_this_shot", "Balls pocketed"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(blackStage ? PairDoublesPalette.highlight : Color.white)

                if outcome == .assign || suit >= 0 {
                    HStack(spacing: 8) {
                        selectChip(title: pairText("trio_solid", "Solids"), selected: suit == 0, id: "pair_assign_solid") { suit = 0 }
                        selectChip(title: pairText("trio_stripe", "Stripes"), selected: suit == 1, id: "pair_assign_stripe") { suit = 1 }
                    }
                }

                if blackStage {
                    HStack(alignment: .center, spacing: 8) {
                        if match.rules.callBlack {
                            blackPocketChoice(pocket: 0, title: pairText("pair_correct_pocket", "Correct pocket"), danger: false, id: "pair_pick_8")
                            blackPocketChoice(pocket: 1, title: pairText("pair_wrong_pocket", "Wrong pocket"), danger: true, id: "pair_black_wrong_pocket")
                        } else {
                            blackPocketChoice(pocket: -1, title: pairText("pair_black_pocket", "8-ball pocketed"), danger: false, id: "pair_pick_8")
                        }
                        VStack(spacing: 6) {
                            toggleChip(title: pairText("pair_cue_pocket", "Cue ball pocketed"), selected: white == .pocketed, id: "pair_pick_0") { toggleWhite() }
                            if hasOtherGroupBalls {
                                toggleChip(
                                    title: otherBalls ? pairText("pair_extra_balls", "Other balls") : pairText("pair_other_group_pots", "Add opponent balls"),
                                    selected: otherBalls,
                                    id: "pair_black_other_balls"
                                ) { otherBalls.toggle() }
                            }
                        }
                        .frame(width: 128)
                    }
                    if otherBalls && hasOtherGroupBalls {
                        ballRow(otherGroupNumbers)
                    }
                } else {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(spacing: 6) {
                            ballRow(Array(1...7))
                            ballRow(Array(9...15))
                        }
                        VStack(spacing: 6) {
                            toggleChip(title: pairText("pair_cue_pocket", "Cue ball pocketed"), selected: white == .pocketed, id: "pair_pick_0") { toggleWhite() }
                            toggleChip(title: pairText("pair_black_pocket", "8-ball pocketed"), selected: black == .pocketed, id: "pair_pick_8") { toggleBlackPocketed() }
                        }
                        .frame(width: 124)
                    }
                }

                if canChooseNextBreak {
                    HStack(spacing: 8) {
                        Text(pairText("pair_next_shooter", "Next breaker"))
                            .font(.system(size: 12))
                            .foregroundStyle(PairDoublesPalette.light)
                        ForEach([nextSideForOutcome * 2, nextSideForOutcome * 2 + 1], id: \.self) { seat in
                            let name = match.rules.names.indices.contains(seat) ? match.rules.names[seat] : ""
                            let selected = choiceSeat == seat
                            Button { chosenNext = seat } label: {
                                Text(name)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(selected ? PairDoublesPalette.highlightText : Color.white)
                                    .lineLimit(1)
                                    .padding(.horizontal, Theme.Inset.field)
                                    .frame(height: 32)
                                    .background(selected ? PairDoublesPalette.highlight : PairDoublesPalette.card, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("pair_next_\(seat)")
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }

                Text(hint)
                    .font(.system(size: 12))
                    .foregroundStyle(PairDoublesPalette.light)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("pair_shot_preview")
            }
    }

    private func ballRow(_ numbers: [Int]) -> some View {
        HStack(spacing: 4) {
            ForEach(numbers, id: \.self) { n in
                let isPotted = PoolDoubles.ballRemoved(match, n)
                let selected = balls.contains(n)
                Button { toggleBall(n) } label: {
                    ThreePoolNumberBall(value: isPotted ? -n : n, diameter: 38, selected: selected)
                        .allowsHitTesting(false)
                        .contentShape(Circle())
                        .overlay(
                            Circle()
                                .stroke(selected ? PairDoublesPalette.selectedText : Color.clear, lineWidth: 2)
                        )
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .disabled(isPotted)
                .accessibilityIdentifier("pair_pick_ball_\(n)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func blackPocketChoice(pocket value: Int, title: String, danger: Bool, id: String) -> some View {
        let selected = black == .pocketed && (value < 0 ? true : pocket == value)
        let subtitle: String = {
            if value < 0 {
                return white == .onTable ? pairText("pair_black_rack_win", "Rack win") : pairText("pair_loss", "Loss of rack")
            }
            return danger || white != .onTable ? pairText("pair_loss", "Loss of rack") : pairText("pair_black_rack_win", "Rack win")
        }()
        let accent = danger ? PairDoublesPalette.dangerAccent : PairDoublesPalette.selectedText
        return Button {
            black = .pocketed
            pocket = value
        } label: {
            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(selected ? accent : Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(PairDoublesPalette.light)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .padding(.horizontal, Theme.Inset.small)
            .background(selected ? (danger ? PairDoublesPalette.uncalled : PairDoublesPalette.selected) : PairDoublesPalette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(selected ? accent : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func toggleChip(title: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if id == "pair_pick_0" {
                    Circle().fill(.white).frame(width: 20, height: 20)
                } else if id == "pair_pick_8" {
                    ThreePoolNumberBall(value: 8, diameter: 20).allowsHitTesting(false)
                }
                Text(title).font(.system(size: 13, weight: .medium))
                    .lineLimit(1).minimumScaleFactor(0.72)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(selected ? PairDoublesPalette.pickerSelection : PairDoublesPalette.card, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func selectChip(title: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(selected ? PairDoublesPalette.highlightText : Color.white)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(selected ? PairDoublesPalette.highlight : PairDoublesPalette.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func toggleBall(_ n: Int) {
        guard !PoolDoubles.ballRemoved(match, n) else { return }
        if balls.contains(n) {
            balls.remove(n)
        } else {
            balls.insert(n)
        }
    }

    private func toggleWhite() {
        white = white == .pocketed ? .onTable : .pocketed
    }

    private func toggleBlackPocketed() {
        if black == .pocketed {
            black = .onTable
            pocket = -1
        } else {
            black = .pocketed
            pocket = -1
        }
    }

    private func confirm() {
        guard let kind = decidedKind else { return }
        onConfirm(kind, choiceSeat, sortedBalls, detail)
    }
}
