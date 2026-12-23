import ScoreCore
import SwiftUI

/// Result handed back to the main view after a shot picker confirms.
struct PairDoublesShotSubmission {
    let kind: PairKind
    let choice: Int
    let balls: [Int]
    let detail: PairShotDetail?
}

// MARK: - Ball grid

private let pairSelectableBalls: [Int] = Array(1...7) + Array(9...15)

struct PairDoublesBallGrid: View {
    @Binding var selection: Set<Int>
    let potted: Set<Int>
    let disabled: Bool
    var prefix = "pair_pick_ball"

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 6)], spacing: 6) {
            ForEach(pairSelectableBalls, id: \.self) { number in
                let selected = selection.contains(number)
                let dimmed = potted.contains(number)
                Button {
                    toggle(number)
                } label: {
                    PairDoublesBallChip(number: number, diameter: 30, dimmed: dimmed)
                        .overlay(
                            Circle()
                                .stroke(selected ? Color(hex: "8DF0B4") : Color.clear, lineWidth: 2)
                        )
                        .opacity(disabled ? 0.5 : 1)
                }
                .buttonStyle(.plain)
                .disabled(disabled || potted.contains(number))
                .accessibilityIdentifier("\(prefix)_\(number)")
            }
        }
    }

    private func toggle(_ number: Int) {
        if selection.contains(number) {
            selection.remove(number)
        } else {
            selection.insert(number)
        }
    }
}

// MARK: - Foul detail editor

struct PairDoublesFoulDetailPopup: View {
    let match: PairMatch
    let onDry: () -> Void
    private var hasObjectEvent: Bool { !balls.isEmpty || !offBalls.isEmpty || black != .onTable }
    private var hasBallEvent: Bool { hasObjectEvent || white != .onTable }
    @State private var playFromSpot = false
    private var canStay: Bool { match.opening && black == .pocketed && white == .onTable }
    private var losesRack: Bool { !match.opening && black != .onTable }
    private var validReasons: [String] {
        reasons.filter { PoolDoubles.foulReasonAvailable(id: $0, hasObjectEvent: hasObjectEvent, hasBallEvent: hasBallEvent) }
    }
    private var foulDetail: PairShotDetail {
        PairShotDetail(white: white, black: black, off: offBalls.sorted(), foul: true,
                       reasons: validReasons, calledPocket: nil, breakDecision: canStay && playFromSpot ? .stay : nil)
    }

    let potted: Set<Int>
    let onCancel: () -> Void
    let onConfirm: (PairShotDetail, [Int]) -> Void

    @State private var balls: Set<Int> = []
    @State private var offBalls: Set<Int> = []
    @State private var white: PairBallEvent = .onTable
    @State private var black: PairBallEvent = .onTable
    @State private var reasons: [String] = []

    init(
        initialDetail: PairShotDetail?,
        initialBalls: [Int] = [],
        match: PairMatch,
        onDry: @escaping () -> Void,
        potted: Set<Int> = [],
        onCancel: @escaping () -> Void,
        onConfirm: @escaping (PairShotDetail, [Int]) -> Void
    ) {
        self.match = match
        self.onDry = onDry
        self.potted = potted
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        _balls = State(initialValue: Set(initialBalls))
        _white = State(initialValue: initialDetail?.white ?? .onTable)
        _black = State(initialValue: initialDetail?.black ?? .onTable)
        _offBalls = State(initialValue: Set(initialDetail?.off ?? []))
        _reasons = State(initialValue: initialDetail?.reasons ?? [])
    }

    private var selectedBalls: [Int] { balls.sorted() }

    var body: some View {
        PairDoublesBackdrop(onTapOutside: onCancel, maxWidth: 590, scrollable: true) {
            VStack(spacing: 12) {
                Text(pairText("pair_confirm_foul", "Confirm foul"))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.white)

                HStack(alignment: .top, spacing: 24) {
                    eventRow(
                        title: pairText("pair_cue", "Cue ball"),
                        event: $white,
                        pocketed: pairText("pair_cue_pocket", "Cue ball pocketed"),
                        off: pairText("pair_cue_off", "Cue ball off table")
                    )
                    eventRow(
                        title: pairText("pair_black", "8-ball"),
                        event: $black,
                        pocketed: pairText("pair_black_pocket", "8-ball pocketed"),
                        off: pairText("pair_black_off", "8-ball off table")
                    )
                }

                if match.opening && !hasBallEvent {
                    Button(pairText("pair_dry", "Illegal dry break"), action: onDry)
                        .foregroundStyle(.white).padding(10)
                        .background(PairDoublesPalette.card, in: Capsule())
                        .accessibilityIdentifier("pair_dry")
                }
                if canStay {
                    Toggle(pairText("pair_stay", "Play from current position"), isOn: $playFromSpot)
                        .tint(PairDoublesPalette.green)
                }
                Text(pairText("pair_this_shot", "Balls pocketed"))
                    .font(.system(size: 13))
                    .foregroundStyle(PairDoublesPalette.light)
                    .frame(maxWidth: .infinity, alignment: .leading)
                PairDoublesBallGrid(selection: $balls, potted: potted.union(offBalls), disabled: false)

                Text(pairText("pair_off_mode", "Off table"))
                    .font(.system(size: 13))
                    .foregroundStyle(PairDoublesPalette.light)
                    .frame(maxWidth: .infinity, alignment: .leading)
                PairDoublesBallGrid(selection: $offBalls, potted: potted.union(balls), disabled: false, prefix: "pair_off_ball")

                reasonSection
            }
        } actions: {
            HStack(spacing: 10) {
                PairDoublesPopupButton(label: pairText("cancel", "Cancel"), id: "pair_foul_cancel", action: onCancel)
                PairDoublesPopupButton(label: losesRack ? pairText("pair_confirm_loss", "Confirm loss") : pairText("pair_confirm_foul", "Confirm foul"), primary: true, id: "pair_foul_confirm") {
                    onConfirm(foulDetail, selectedBalls)
                }
            }
        }
    }

    private func eventRow(
        title: String,
        event: Binding<PairBallEvent>,
        pocketed: String,
        off: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(PairDoublesPalette.light)
            HStack(spacing: 6) {
                eventChip(title: pairText("pair_pocket_mode", "Pot"), selected: event.wrappedValue == .pocketed) {
                    event.wrappedValue = .pocketed
                }
                eventChip(title: pairText("pair_off_mode", "Off table"), selected: event.wrappedValue == .offTable) {
                    event.wrappedValue = .offTable
                }
                if event.wrappedValue != .onTable {
                    eventChip(title: pairText("reset", "Reset"), selected: false) {
                        event.wrappedValue = .onTable
                    }
                }
            }
            if event.wrappedValue == .pocketed {
                Text(pocketed).font(.system(size: 12)).foregroundStyle(PairDoublesPalette.danger)
            }
            if event.wrappedValue == .offTable {
                Text(off).font(.system(size: 12)).foregroundStyle(Color(hex: "FFD18A"))
            }
        }
    }

    private func eventChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(selected ? PairDoublesPalette.highlightText : Color.white)
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(selected ? PairDoublesPalette.highlight : PairDoublesPalette.card)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var reasonSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(pairText("pair_foul_reasons", "Other fouls"))
                .font(.system(size: 13))
                .foregroundStyle(PairDoublesPalette.light)
            reasonGroup(title: pairText("pair_reason_result", "Shot result"), ids: PairDoublesDerive.reasonGroupResult())
            reasonGroup(title: pairText("pair_reason_action", "Shot technique"), ids: PairDoublesDerive.reasonGroupAction())
            reasonGroup(title: pairText("pair_reason_match", "Match rules"), ids: PairDoublesDerive.reasonGroupMatch())
        }
    }

    private func reasonGroup(title: String, ids: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 12)).foregroundStyle(PairDoublesPalette.light)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(ids, id: \.self) { id in
                    reasonChip(id: id)
                }
            }
        }
    }

    private func reasonChip(id: String) -> some View {
        let selected = validReasons.contains(id)
        let enabled = PoolDoubles.foulReasonAvailable(
            id: id,
            hasObjectEvent: hasObjectEvent,
            hasBallEvent: hasBallEvent
        )
        return Button {
            reasons = PoolDoubles.toggleFoulReason(reasons, id: id)
        } label: {
            Text(PairDoublesDerive.reasonText(id))
                .font(.system(size: 12))
                .foregroundStyle(selected ? Color(hex: "8DF0B4") : Color.white)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(selected ? Color(hex: "193F32") : PairDoublesPalette.card)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityIdentifier("pair_reason_\(id)")
    }
}

// MARK: - Win / loss decision (next breaker + called pocket verdict)

struct PairDoublesDecisionPopup: View {
    let won: Bool
    let nextSeats: [Int]
    let names: [String]
    let calledPocket: Bool?
    let onConfirm: (_ choice: Int, _ calledPocket: Bool?) -> Void
    let onCancel: () -> Void

    @State private var chosen: Int

    init(
        won: Bool,
        nextSeats: [Int],
        names: [String],
        calledPocket: Bool?,
        onConfirm: @escaping (Int, Bool?) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.won = won
        self.nextSeats = nextSeats
        self.names = names
        self.calledPocket = calledPocket
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        _chosen = State(initialValue: nextSeats.first ?? -1)
    }

    var body: some View {
        PairDoublesBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 14) {
                Text(won ? pairText("pair_win", "Group cleared, 8 legally potted") : pairText("pair_loss", "Loss of rack"))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)

                if let calledPocket {
                    Text(calledPocket ? pairText("pair_correct_pocket", "Correct pocket") : pairText("pair_wrong_pocket_hint", "8-ball in the wrong pocket"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(calledPocket ? Color(hex: "8DF0B4") : PairDoublesPalette.danger)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(calledPocket ? Color(hex: "193F32") : Color(hex: "4A292B"), in: Capsule())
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
    private var hasOtherGroupBalls: Bool { otherGroupNumbers.contains { !match.potted.contains($0) } }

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
        guard let w = winnerSideForOutcome else { return false }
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
            case .win: return pairText("pair_win", "Group cleared, 8 legally potted")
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
                return match.rules.byVisit
                    ? pairText("pair_continue", "Team potted, same player continues")
                    : pairText("pair_partner", "Team potted, partner takes over")
            case .correct: return pairText("pair_correct", "Correct shooter")
            }
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let short = proxy.size.height < 390
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(flipped ? [1, 0] : [0, 1], id: \.self) { side in
                        VStack(spacing: 0) {
                            PairPlayerStrip(match: match, side: side, shooter: PairDoublesDerive.shooter(match),
                                waitSeat: PairDoublesDerive.waitSeat(match), batonSeat: -1, pending: false,
                                wide: true, height: short ? 42 : 54)
                            Text(String(match.score.indices.contains(side) ? match.score[side] : 0))
                                .font(.system(size: 140, weight: .bold)).lineLimit(1).minimumScaleFactor(0.15)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .background(PairDoublesPalette.team(side))
                    }
                }
                AdaptiveSetupDialogScrollView(maxHeight: max(126, proxy.size.height - 146), bottomClearance: 0) {
                    choices.padding(.horizontal, 16)
                }
                HStack(spacing: 10) {
                    PairDoublesPopupButton(label: pairText("cancel", "Cancel"), id: "pair_pot_cancel", action: onCancel)
                    PairDoublesPopupButton(label: confirmTitle, primary: true, enabled: canConfirm, id: "pair_pot_confirm", action: confirm)
                    PairDoublesPopupButton(label: pairText("trio_foul", "Foul"), id: "pair_edit_foul") {
                        onFoul(detail, balls.sorted())
                    }
                }
                .frame(maxWidth: 510)
                .padding(.vertical, 6)
            }
            .foregroundStyle(.white)
            .background(Color(hex: "28282A").ignoresSafeArea())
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
                                    .padding(.horizontal, 14)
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
                let isPotted = match.potted.contains(n)
                let selected = balls.contains(n)
                Button { toggleBall(n) } label: {
                    ThreePoolNumberBall(value: isPotted ? -n : n, diameter: 38, selected: selected)
                        .allowsHitTesting(false)
                        .contentShape(Circle())
                        .overlay(
                            Circle()
                                .stroke(selected ? Color(hex: "8DF0B4") : Color.clear, lineWidth: 2)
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
        let accent = danger ? Color(hex: "FFACA3") : Color(hex: "8DF0B4")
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
            .padding(.horizontal, 6)
            .background(selected ? (danger ? Color(hex: "4A292B") : Color(hex: "193F32")) : PairDoublesPalette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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
            .background(selected ? Color(hex: "217440") : PairDoublesPalette.card, in: RoundedRectangle(cornerRadius: 10))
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
        guard !match.potted.contains(n) else { return }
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
