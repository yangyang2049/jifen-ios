import ScoreCore
import SwiftUI

// MARK: - Shared popup scaffolding (backed by BilliardsDialogScaffold)

typealias PairDoublesPopupButton = BilliardsPopupButton

struct PairDoublesBackdrop<Content: View, Actions: View>: View {
    let onTapOutside: () -> Void
    let maxWidth: CGFloat
    let scrollable: Bool
    let content: () -> Content
    let actions: () -> Actions

    init(
        onTapOutside: @escaping () -> Void,
        maxWidth: CGFloat = 360,
        scrollable: Bool = false,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder actions: @escaping () -> Actions = { EmptyView() }
    ) {
        self.onTapOutside = onTapOutside
        self.maxWidth = maxWidth
        self.scrollable = scrollable
        self.content = content
        self.actions = actions
    }

    var body: some View {
        BilliardsPopupBackdrop(
            onTapOutside: onTapOutside,
            maxWidth: maxWidth,
            scrollable: scrollable,
            surfaceColor: PairDoublesPalette.surface,
            content: content,
            actions: actions
        )
    }
}

// MARK: - Generic confirm

struct PairDoublesConfirmPopup: View {
    let title: String
    let message: String
    let confirmLabel: String
    let cancelLabel: String
    var confirmID: String = "pair_confirm_ok"
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        BilliardsConfirmPopup(
            title: title,
            message: message,
            confirmLabel: confirmLabel,
            cancelLabel: cancelLabel,
            cancelID: "pair_confirm_cancel",
            confirmID: confirmID,
            maxWidth: 360,
            messageMinHeight: 64,
            messageColor: PairDoublesPalette.light,
            onCancel: onCancel,
            onConfirm: onConfirm
        )
    }
}

// MARK: - Edit names (2 or 4 seats)

struct PairDoublesEditNamesPopup: View {
    let names: [String]
    var singles: Bool = false
    let onCancel: () -> Void
    let onSave: ([String]) -> Void

    var body: some View {
        let initialNames = singles
            ? [names.indices.contains(0) ? names[0] : "", names.indices.contains(2) ? names[2] : ""]
            : names
        BilliardsEditNamesPopup(
            seatCount: singles ? 2 : 4,
            names: initialNames,
            title: pairText("rotation_edit", "Edit names"),
            cancelLabel: pairText("cancel", "Cancel"),
            saveLabel: pairText("save", "Save"),
            fieldIDPrefix: "pair_name_field",
            cancelID: "pair_names_cancel",
            saveID: "pair_names_save",
            maxWidth: 360,
            placeholderColor: PairDoublesPalette.light,
            seatDotColor: { singles ? PairDoublesPalette.team($0) : PairDoublesPalette.team($0 >> 1) },
            placeholderForSeat: { pairTextFormat("pair_player_no", "Player %1$d", $0 + 1) },
            onCancel: onCancel,
            onSave: { updated in
                if singles {
                    let red = updated.indices.contains(0) ? updated[0] : ""
                    let blue = updated.indices.contains(1) ? updated[1] : ""
                    onSave([red, red, blue, blue])
                } else {
                    onSave(updated)
                }
            }
        )
    }
}

// MARK: - Foul reason picker

struct PairDoublesFoulReasonPopup: View {
    let facts: PairFoulDraft
    let cancel: () -> Void
    let confirm: ([String]) -> Void
    @State private var pending: [String]

    init(facts: PairFoulDraft, cancel: @escaping () -> Void, confirm: @escaping ([String]) -> Void) {
        self.facts = facts
        self.cancel = cancel
        self.confirm = confirm
        _pending = State(initialValue: facts.reasons)
    }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > proxy.size.height
            let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 8)) : AnyLayout(VStackLayout(spacing: 10))
            PairDoublesBackdrop(onTapOutside: cancel, maxWidth: 760, scrollable: true) {
                VStack(spacing: 10) {
                    Text(pairText("pair_foul_reasons", "Other fouls")).font(.headline)
                    layout {
                        group("pair_reason_result", PairDoublesDerive.reasonGroupResult(), columns: wide ? 1 : 2)
                        group("pair_reason_action", PairDoublesDerive.reasonGroupAction(), columns: 2)
                        group("pair_reason_match", PairDoublesDerive.reasonGroupMatch(), columns: wide ? 1 : 2)
                    }
                }
            } actions: {
                HStack(spacing: 10) {
                    PairDoublesPopupButton(label: pairText("cancel", "Cancel"), id: "pair_reason_cancel", action: cancel)
                    PairDoublesPopupButton(label: pairText("ok", "OK"), primary: true, id: "pair_reason_confirm") {
                        confirm(pending)
                    }
                }
            }
        }
        .foregroundStyle(.white)
    }

    private func group(_ title: String, _ ids: [String], columns: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(pairText(title, title)).font(.system(size: 13)).foregroundStyle(PairDoublesPalette.light)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 6) {
                ForEach(ids, id: \.self) { id in
                    let selected = pending.contains(id)
                    Button { pending = PoolDoubles.toggleFoulReason(pending, id: id) } label: {
                        Text(PairDoublesDerive.reasonText(id)).font(.system(size: 13))
                            .lineLimit(2).minimumScaleFactor(0.7).padding(.horizontal, Theme.Inset.mini)
                            .frame(maxWidth: .infinity, minHeight: 39)
                            .foregroundStyle(selected ? PairDoublesPalette.selectedText : .white)
                            .background(selected ? PairDoublesPalette.selected : PairDoublesPalette.card, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? PairDoublesPalette.green : .clear))
                    }
                    .buttonStyle(.plain).disabled(!facts.allows(id)).opacity(facts.allows(id) ? 1 : 0.4)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("pair_reason_\(id)")
                }
            }
        }.frame(maxWidth: .infinity)
    }
}

// MARK: - Option list popup (generic)

struct PairDoublesOption {
    let title: String
    var detail: String? = nil
    var danger: Bool = false
    var selected: Bool = false
    let action: () -> Void
}

struct PairDoublesOptionPopup: View {
    let title: String
    var note: String? = nil
    let options: [PairDoublesOption]
    let onCancel: () -> Void

    var body: some View {
        PairDoublesBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)
                if let note, !note.isEmpty {
                    Text(note)
                        .font(.system(size: 13))
                        .foregroundStyle(PairDoublesPalette.light)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                    optionRow(option: option)
                }
            }
        }
    }

    private func optionRow(option: PairDoublesOption) -> some View {
        Button(action: option.action) {
            VStack(spacing: 2) {
                Text(option.title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(option.danger ? PairDoublesPalette.danger : Color.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                if let detail = option.detail {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(PairDoublesPalette.light)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, Theme.Inset.control)
            .background(PairDoublesPalette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Simple mode remaining balls picker

struct PairDoublesRemainingPopup: View {
    let side: Int
    let current: Int
    let onPick: (Int) -> Void
    let onCancel: () -> Void

    var body: some View {
        PairDoublesBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 12) {
                Text("\(PairDoublesDerive.teamName(side)) · \(pairText("pair_remaining_adjust", "Adjust balls left"))")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)
                Text(pairText(
                    "pair_remaining_hint",
                    "Choose the number of balls left for this team, excluding the 8-ball. Adjust after the break, multiple pots or fouls."
                ))
                .font(.system(size: 13))
                .foregroundStyle(PairDoublesPalette.light)
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(spacing: 8) {
                    ForEach([0, 4], id: \.self) { start in
                        HStack(spacing: 8) {
                            ForEach(0..<4, id: \.self) { offset in
                                let count = start + offset
                                let selected = current == count
                                Button { onPick(count) } label: {
                                    Text("\(count)")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(selected ? PairDoublesPalette.highlightText : Color.white)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(
                                            selected ? PairDoublesPalette.highlight : PairDoublesPalette.card,
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(selected ? .isSelected : [])
                                .accessibilityIdentifier("pair_remaining_\(count)")
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Clearance celebration banner

struct PairDoublesClearanceBanner: View {
    let teamName: String
    let side: Int
    let kind: PairClearance
    let points: Double?

    private var accentColor: Color {
        kind == .breakRun ? PairDoublesPalette.breakLive : PairDoublesPalette.green
    }

    private var titleColor: Color {
        kind == .breakRun ? PairDoublesPalette.breakSelected : PairDoublesPalette.green
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 7) {
                Circle()
                    .fill(side == 0 ? PairDoublesPalette.redMarker : PairDoublesPalette.blueMarker)
                    .frame(width: 9, height: 9)
                Text(teamName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(PairDoublesPalette.label)
                    .lineLimit(1)
            }

            HStack(spacing: 8) {
                Text("✦")
                    .font(.system(size: 18))
                    .foregroundStyle(accentColor)
                Text(PairDoublesDerive.clearanceName(kind))
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(titleColor)
                    .kerning(3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text("✦")
                    .font(.system(size: 18))
                    .foregroundStyle(accentColor)
            }

            if let points {
                Text(pairTextFormat("pair_clearance_points", "+%@ pts", PoolDoubles.pointText(points)))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(PairDoublesPalette.darkText)
                    .padding(.horizontal, Theme.padding)
                    .padding(.vertical, Theme.Inset.small)
                    .background(accentColor, in: Capsule())
                    .accessibilityIdentifier("pair_clearance_badge")
            }
        }
        .padding(.horizontal, Theme.Inset.wideControl)
        .padding(.vertical, Theme.Inset.large)
        .frame(minWidth: 208, maxWidth: 340)
        .background(PairDoublesPalette.popup.opacity(0.95), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(accentColor, lineWidth: 2)
        )
        .shadow(color: accentColor.opacity(0.4), radius: 24, y: 8)
        .accessibilityIdentifier("pair_clearance_banner")
    }
}

// MARK: - Front ball handicap picker

struct PairDoublesHandicapPickerPopup: View {
    let match: PairMatch
    let onConfirm: ([Int]) -> Void
    let onCancel: () -> Void

    @State private var picked: [Int] = []

    private var beneficiary: Int { PoolDoubles.beneficiarySide(match.rules) }
    private var needed: Int { PoolDoubles.frontHandicapPending(match) }
    private var balls: [Int] { PoolDoubles.tableBalls(match, side: beneficiary) }

    private var hintText: String {
        guard beneficiary >= 0 else { return "" }
        let pickerSide = match.rules.ballHandicap?.picker == .giver ? 1 - beneficiary : beneficiary
        let pickerName = PairDoublesDerive.displaySideName(match, side: pickerSide)
        let suit = match.solid == beneficiary
            ? pairText("trio_solid", "Solids")
            : pairText("trio_stripe", "Stripes")
        return pairTextFormat(
            "race_handicap_pick_hint",
            "%1$@ removes %3$d ball(s) from %2$@",
            pickerName, suit, needed
        )
    }

    var body: some View {
        let ready = needed > 0 && picked.count == needed
        PairDoublesBackdrop(onTapOutside: onCancel, maxWidth: 420) {
            VStack(spacing: 14) {
                Text(pairText("race_handicap_pick_title", "Remove Handicap Balls"))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)
                Text(hintText)
                    .font(.system(size: 13))
                    .foregroundStyle(PairDoublesPalette.light)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: min(max(balls.count, 1), 4)), spacing: 10) {
                    ForEach(balls, id: \.self) { ball in
                        let selected = picked.contains(ball)
                        Button { toggle(ball) } label: {
                            ThreePoolNumberBall(value: ball, diameter: 40, prefix: "race_hc_ball")
                                .frame(width: 48, height: 48)
                                .background(selected ? PairDoublesPalette.selected : Color.clear, in: Circle())
                                .overlay(Circle().stroke(selected ? PairDoublesPalette.green : Color.clear, lineWidth: 2.5))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("race_hc_pick_\(ball)")
                    }
                }
            }
        } actions: {
            Button {
                if ready { onConfirm(picked.sorted()) }
            } label: {
                Text(pairText("race_handicap_pick_confirm", "Confirm Removal"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(ready ? PairDoublesPalette.green : PairDoublesPalette.card, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!ready)
            .opacity(ready ? 1 : 0.45)
            .accessibilityIdentifier("race_hc_confirm")
        }
        .accessibilityIdentifier("race_hc_dialog")
    }

    private func toggle(_ ball: Int) {
        guard needed > 0 else { return }
        VibrationManager.shared.vibrateLight()
        if let idx = picked.firstIndex(of: ball) {
            picked.remove(at: idx)
        } else if picked.count < needed {
            picked.append(ball)
        } else if needed == 1 {
            picked = [ball]
        }
    }
}

// MARK: - Seat choice (correct shooter / next breaker)

struct PairDoublesSeatChoicePopup: View {
    let title: String
    let seats: [Int]
    let names: [String]
    let selected: Int
    let excludeSeat: Int
    var singles: Bool = false
    let onPick: (Int) -> Void
    let onCancel: () -> Void

    var body: some View {
        PairDoublesBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 12) {
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)

                HStack(spacing: 10) {
                    ForEach([0, 1], id: \.self) { side in
                        VStack(spacing: 8) {
                            Text(PairDoublesDerive.teamName(side))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.white)
                            ForEach(PairDoublesDerive.memberSeats(side: side, singles: singles), id: \.self) { seat in
                                if seats.contains(seat) {
                                    seatButton(seat: seat)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private func seatButton(seat: Int) -> some View {
        let name = names.indices.contains(seat) ? names[seat] : ""
        let isSelected = selected == seat
        let disabled = seat == excludeSeat
        return Button(action: { onPick(seat) }) {
            Text(name)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isSelected ? PairDoublesPalette.highlightText : Color.white)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 42)
                .background(isSelected ? PairDoublesPalette.highlight : PairDoublesPalette.card)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .accessibilityIdentifier("pair_correct_\(seat)")
    }
}

// MARK: - Opening breaker picker

/// HarmonyOS DRAW_SEATS order [0, 2, 1, 3].
let pairOpeningBreakerSeats: [Int] = [0, 2, 1, 3]

struct PairDoublesBreakerPickerPopup: View {
    let names: [String]
    var singles: Bool = false
    let onChoose: (Int) -> Void
    let onCancel: () -> Void

    var body: some View {
        let seatOrder = singles ? [0, 2] : pairOpeningBreakerSeats
        NineBallOpeningBreakerDialog(
            names: seatOrder.map { names.indices.contains($0) ? names[$0] : "" },
            breaker: 0,
            showTeams: !singles,
            onCancel: onCancel
        ) { index in
            onChoose(seatOrder[index])
        }
    }
}

// MARK: - Random teams draw

struct PairDoublesTeamsDrawPopup: View {
    let names: [String]
    let onCancel: () -> Void
    let onConfirm: ([Int], [Int]) -> Void

    @State private var stage: Stage = .idle
    @State private var red: [Int] = [0, 1]
    @State private var blue: [Int] = [2, 3]
    @State private var previousKey: String?
    @State private var phases = [0, 0, 0, 0]
    @State private var revealTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Stage { case idle, revealing, drawn }

    var body: some View {
        PairDoublesBackdrop(onTapOutside: stage == .revealing ? {} : onCancel, maxWidth: 440) {
            VStack(spacing: 16) {
                Text(headerTitle)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)

                HStack(spacing: 36) {
                    VStack(spacing: 8) {
                        heading(side: 0)
                        card(red[0], slot: 0)
                        card(red[1], slot: 2)
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 8) {
                        heading(side: 1)
                        card(blue[0], slot: 1)
                        card(blue[1], slot: 3)
                    }
                    .frame(maxWidth: .infinity)
                }
                .overlay {
                    if stage == .idle {
                        Image(systemName: "arrow.left.arrow.right").font(.title3).foregroundStyle(.white)
                    } else {
                        Text(verbatim: "VS").font(.system(size: 16, weight: .bold)).italic()
                            .foregroundStyle(PairDoublesPalette.hint).offset(y: 14)
                    }
                }
            }
        } actions: {
            HStack(spacing: 10) {
                if stage == .idle {
                    PairDoublesPopupButton(label: pairText("back", "Back"), id: "pair_teams_cancel", action: onCancel)
                    PairDoublesPopupButton(label: pairText("pair_h_draw", "Draw teams"), primary: true, showsSwap: true, id: "pair_teams_draw") {
                        shuffle()
                    }
                } else {
                    PairDoublesPopupButton(label: pairText("pair_h_redraw", "Redraw"), showsSwap: true, id: "pair_teams_redraw") {
                        shuffle()
                    }
                    PairDoublesPopupButton(label: pairText("pair_h_confirm_teams", "Confirm teams"), primary: true, id: "pair_teams_confirm") {
                        guard stage == .drawn else { return }
                        onConfirm(red, blue)
                    }
                }
            }
            .disabled(stage == .revealing)
            .opacity(stage == .revealing ? 0.48 : 1)
        }
        .onDisappear { revealTask?.cancel() }
    }

    private var headerTitle: String {
        switch stage {
        case .idle: return pairText("pair_h_draw", "Draw teams")
        case .revealing: return pairText("pair_h_drawing", "Drawing teams…")
        case .drawn: return pairText("pair_h_draw_result", "Teams")
        }
    }

    private func heading(side: Int) -> some View {
        HStack(spacing: 7) {
            Circle()
                .fill(side == 0 ? PairDoublesPalette.redTint : PairDoublesPalette.blueTint)
                .frame(width: 10, height: 10)
            Text(PairDoublesDerive.teamName(side))
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(side == 0 ? PairDoublesPalette.redTint : PairDoublesPalette.blueTint)
        }
        .frame(height: 24)
        .opacity(stage == .idle ? 0 : 1)
    }

    private func card(_ seat: Int, slot: Int) -> some View {
        let left = slot.isMultiple(of: 2)
        let phase = phases[slot]
        let folded = stage == .revealing && phase == 0 && !reduceMotion
        let scale: CGFloat = phase == 1 && !reduceMotion ? 1.045 : 1
        let name = names.indices.contains(seat) ? names[seat] : ""
        return Text(name)
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(Color.white)
            .lineLimit(1)
            .opacity(stage == .idle || phase > 0 ? 1 : 0)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, Theme.sm)
            .background(Color(hex: phase == 0 ? "414145" : (left ? "C62D32" : "077BEB")))
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .scaleEffect(x: folded ? 0.04 : scale, y: folded ? 0.82 : scale)
            .rotation3DEffect(.degrees(folded ? (left ? 86 : -86) : 0), axis: (0, 1, 0))
            .offset(x: folded ? (left ? 46 : -46) : 0, y: folded ? (slot < 2 ? 20 : -20) : 0)
            .animation(revealAnimation(phase: phase, slot: slot), value: phase)
            .accessibilityIdentifier("pair_teams_card_\(slot)")
    }

    private func revealAnimation(phase: Int, slot: Int) -> Animation? {
        guard phase != 0 else { return nil }
        let curve: Animation = phase == 1
            ? .timingCurve(0.18, 0.75, 0.28, 1, duration: 0.4)
            : .easeOut(duration: 0.14)
        return curve.delay(Double(slot) * 0.085)
    }

    private func shuffle() {
        guard stage != .revealing else { return }
        let allPairs: [[Int]] = [[0, 1], [0, 2], [0, 3]]
        let previous = previousKey
        var pool = allPairs.filter { pair in
            let other = Set(0...3).subtracting(Set(pair)).sorted()
            let key = Self.teamKey(pair, Array(other))
            return key != previous
        }
        if pool.isEmpty { pool = allPairs }
        let picked = pool.randomElement() ?? [0, 1]
        let other = Set(0...3).subtracting(Set(picked)).sorted()
        let flip = Bool.random()
        let redPick = flip ? Array(other) : picked
        let bluePick = flip ? picked : Array(other)
        red = redPick.shuffled()
        blue = bluePick.shuffled()
        previousKey = Self.teamKey(picked, other)
        stage = .revealing
        phases = [0, 0, 0, 0]
        revealTask?.cancel()
        revealTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(30))
                phases = [1, 1, 1, 1]
                try await Task.sleep(for: .milliseconds(780))
                phases = [2, 2, 2, 2]
                try await Task.sleep(for: .milliseconds(300))
                stage = .drawn
            } catch { return }
        }
    }

    private static func teamKey(_ a: [Int], _ b: [Int]) -> String {
        let ka = a.sorted().map(String.init).joined(separator: "-")
        let kb = b.sorted().map(String.init).joined(separator: "-")
        return [ka, kb].sorted().joined(separator: "|")
    }
}
