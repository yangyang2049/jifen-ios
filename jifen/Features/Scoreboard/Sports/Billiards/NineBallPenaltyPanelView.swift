import ScoreCore
import SwiftUI

/// Amount bounds for the nine-ball penalty panel. Shot-mode fouls may record a
/// no-scoring zero, while ordinary room penalty panels use the unchanged 1–99 range.
enum NineBallPenaltyAmountPolicy {
    static func floor(shot: Bool) -> Int { shot ? 0 : 1 }
    static func amount(_ text: String, shot: Bool) -> Int {
        min(99, max(floor(shot: shot), Int(text) ?? floor(shot: shot)))
    }
}

/// Penalty overlay mirroring HarmonyOS `NinePenaltyPanel`: choose a custom
/// penalty, a saved preset, black gold 9, or (in shot mode) a foul reason and
/// pocketed balls for the selected player.
struct NineBallPenaltyPanelView: View {
    enum Kind: Hashable {
        case black
        case gold
        case normal
        case custom
        case saved(Int)
        case reason(String)
    }

    let player: Int
    let names: [String]
    let state: NineBallChaseState
    let rules: NineBallPenaltyRules
    let canBlack: Bool
    let classic: Bool
    let goldenNine: Int
    let normalWin: Int
    let foul: Int
    let playerCount: Int
    let shot: Bool
    let allowRackEnd: Bool
    let roomPenalty: Bool
    @State private var joinPrevious: Bool
    @State private var endRack = true
    private struct Draft {
        let kind: Kind
        let label: String
        let reason: String
        let amount: String
        let target: NineBallPenaltyReceiver
    }
    @State private var previous: Draft?
    private var gold: Bool {
        kind == .gold || (shot && state.canBlackGold(player: player, join: joinPrevious))
    }
    private var specialAvailable: Bool {
        gold || (canBlack && (!shot || state.table?.shots == (joinPrevious ? 1 : 0)))
    }
    private var specialTitle: String { gold ? NineBallPenaltyStrings.gold : NineBallPenaltyStrings.black }
    private var isSpecial: Bool { kind == .black || kind == .gold }
    private var canEndRack: Bool { allowRackEnd && (shot || roomPenalty) && isSpecial }
    private var ends: Bool { canEndRack && endRack }
    private var needsBall: Bool { kind == .reason("npen_reason_offtable") && balls.isEmpty }
    private var canApply: Bool { !needsBall && !amountText.isEmpty && preview.accepted }
    let onApply: (Int, NineBallPenaltyReceiver, Bool, String, [Int], Bool, Bool, Bool) -> Bool
    let onClose: () -> Void

    @State private var kind: Kind
    @State private var label = ""
    @State private var amountText: String
    @State private var target: NineBallPenaltyReceiver
    @State private var saved: [NineBallPenaltyItem]
    @State private var message: String?
    @State private var submitted = false
    @State private var balls: [Int]
    @State private var reasonLabel = ""
    @State private var reasonsExpanded = false

    init(
        player: Int,
        names: [String],
        state: NineBallChaseState,
        rules: NineBallPenaltyRules,
        canBlack: Bool,
        classic: Bool,
        goldenNine: Int,
        normalWin: Int,
        foul: Int,
        shot: Bool = false,
        allowRackEnd: Bool = true,
        roomPenalty: Bool = false,
        joinPrevious: Bool = false,
        initialBalls: [Int] = [],
        editingWhite: Bool = false,
        initialBlackNine: Bool? = nil,
        onApply: @escaping (Int, NineBallPenaltyReceiver, Bool, String, [Int], Bool, Bool, Bool) -> Bool,
        onClose: @escaping () -> Void
    ) {
        self.player = player
        self.names = names
        self.state = state
        self.rules = rules
        self.canBlack = canBlack
        self.classic = classic
        self.goldenNine = goldenNine
        self.normalWin = normalWin
        self.foul = foul
        self.playerCount = state.playerCount
        self.shot = shot
        self.roomPenalty = roomPenalty
        self.allowRackEnd = allowRackEnd && !classic
        _joinPrevious = State(initialValue: joinPrevious)
        self.onApply = onApply
        self.onClose = onClose
        let isGold = shot && state.canBlackGold(player: player, join: joinPrevious)
        let useBlack = shot ? initialBalls.contains(9) && (canBlack || isGold) : canBlack && (initialBlackNine ?? true)
        let ordinary: Kind = editingWhite ? .reason("npen_reason_white") : (shot ? .normal : .custom)
        let initial: Kind = useBlack ? .black : ordinary
        if useBlack && editingWhite {
            _previous = State(initialValue: Draft(kind: ordinary, label: "",
                reason: nineBallText("npen_reason_white", "Cue ball pocketed / off table"), amount: String(foul), target: .next))
        }
        if editingWhite && !useBlack {
            _reasonLabel = State(initialValue: nineBallText("npen_reason_white", "白球落袋/飞球"))
        }
        _kind = State(initialValue: initial)
        _label = State(initialValue: "")
        _amountText = State(initialValue: String(initial == .black
            ? (isGold ? rules.goldAmount(normalWin: normalWin) : rules.blackAmount(goldenNine: goldenNine, normalWin: normalWin))
            : NineBallPenaltyAmountPolicy.amount(String(foul), shot: shot)))
        let initialTarget: NineBallPenaltyReceiver = state.playerCount == 2 ? .next
            : (initial == .black
                ? rules.shotReceiver(gold: isGold, count: state.playerCount)
                : .next)
        _target = State(initialValue: initialTarget)
        _saved = State(initialValue: NineBallPenaltyPresetStore.shared.load(classic: classic))
        _balls = State(initialValue: initialBalls)
    }

    private var name: String {
        switch kind {
        case .black, .gold: specialTitle
        case .normal: NineBallPenaltyStrings.normal
        case .custom: label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? NineBallPenaltyStrings.title : label.trimmingCharacters(in: .whitespacesAndNewlines)
        case .saved(let index): saved.indices.contains(index) ? saved[index].name : NineBallPenaltyStrings.title
        case .reason: reasonLabel.isEmpty ? NineBallPenaltyStrings.title : reasonLabel
        }
    }

    private var amount: Int { NineBallPenaltyAmountPolicy.amount(amountText, shot: shot) }

    private var displayedSaved: [(index: Int, item: NineBallPenaltyItem)] {
        saved.enumerated().compactMap { index, item in
            item.isValid && (item.receiver != .opposite || playerCount == 4) ? (index, item) : nil
        }
    }

    private var availableBalls: [Int] {
        guard let table = joinPrevious ? state.table?.beforeLastPot(player: player) : state.table else { return [] }
        let owners = table.owners
        return table.numbers.filter { n in
            owners.indices.contains(n - 1) ? owners[n - 1] < 0 : true
        }
    }

    private var preview: ReduceResult<NineBallChaseState, NineBallChaseEvent> {
        if shot {
            let intent = NineBallChaseIntent.shotTransfer(
                player: player, kind: .foul, payer: nil, continuePlayer: nil,
                shotBalls: balls, joinPrevious: joinPrevious,
                penaltyAmount: amount, penaltyReceiver: target, penaltyName: name,
                blackNine: kind == .black && !gold, overrideShotWin: false,
                roundNumber: state.roundNumber, breakerPlayer: state.breakerPlayer,
                blackGold: kind == .black && gold, endRack: ends
            )
            return NineBallChaseReducer().reduce(state: state, intent: intent, at: 0)
        }
        return NineBallChaseReducer().reduce(
            state: state,
            intent: .penaltyFoul(player: player, amount: amount, receiver: target, blackNine: kind == .black),
            at: 0
        )
    }

    private var deltas: [Int] {
        let next = preview.state.playerPoints
        return (0..<playerCount).map { next[$0] - state.playerPoints[$0] }
    }

    private func playerName(_ index: Int) -> String {
        names.indices.contains(index) ? names[index] : "P\(index + 1)"
    }

    private var reasonOptions: [(key: String, title: String)] {
        let keys = [
            "npen_reason_break", "npen_reason_wrong", "npen_reason_rail", "npen_reason_white",
            "npen_reason_handoff", "npen_reason_defense", "npen_reason_push", "npen_reason_offtable"
        ]
        let fallbacks: [String: String] = [
            "npen_reason_break": "Break foul",
            "npen_reason_wrong": "Wrong ball",
            "npen_reason_rail": "No rail / miss",
            "npen_reason_white": "Cue ball pocketed / off table",
            "npen_reason_handoff": "Failed handoff",
            "npen_reason_defense": "Safety foul",
            "npen_reason_push": "Double hit / push",
            "npen_reason_offtable": "Ball off table"
        ]
        return keys.map { ($0, nineBallText($0, fallbacks[$0] ?? $0)) }
    }

    private func select(_ next: Kind, item: NineBallPenaltyItem? = nil) {
        reasonsExpanded = false
        if shot && kind == next { return }
        if shot && kind == .black && next != .black { balls.removeAll { $0 == 9 } }
        if next == .black && kind != .black {
            previous = Draft(kind: kind, label: label, reason: reasonLabel, amount: amountText, target: target)
        }
        if next != .black && joinPrevious {
            joinPrevious = false
            balls.removeAll { state.table?.lastPot?.contains($0) == true }
        }
        kind = next
        message = nil
        switch next {
        case .black, .gold:
            label = ""
            reasonLabel = ""
            if shot && !balls.contains(9) { balls.append(9) }
            endRack = true
            amountText = String(gold ? rules.goldAmount(normalWin: normalWin) : rules.blackAmount(goldenNine: goldenNine, normalWin: normalWin))
            target = rules.shotReceiver(gold: gold, count: playerCount)
        case .custom, .normal:
            label = ""
            reasonLabel = ""
            amountText = String(NineBallPenaltyAmountPolicy.amount(String(foul), shot: shot))
            target = .next
        case .saved:
            label = item?.name ?? ""
            reasonLabel = item?.name ?? ""
            amountText = String(item?.amount
                ?? NineBallPenaltyAmountPolicy.amount(String(foul), shot: shot))
            target = playerCount == 2 ? .next : (item?.receiver ?? .next)
        case .reason:
            label = ""
            amountText = String(NineBallPenaltyAmountPolicy.amount(String(foul), shot: shot))
            target = .next
        }
    }

    private func selectReason(_ option: (key: String, title: String)) {
        if kind == .black && ["npen_reason_white", "npen_reason_offtable"].contains(option.key) {
            previous = Draft(kind: .reason(option.key), label: "", reason: option.title, amount: String(foul), target: .next)
            return
        }
        if kind == .reason(option.key) {
            select(.normal)
        } else {
            select(.reason(option.key))
            reasonLabel = option.title
        }
    }

    private func toggleBall(_ number: Int) {
        if let index = balls.firstIndex(of: number) {
            if joinPrevious && state.table?.lastPot?.contains(number) == true { return }
            balls.remove(at: index)
            if number == 9 && kind == .black {
                select(.normal)
                if let previous {
                    kind = previous.kind
                    reasonLabel = previous.reason
                    label = previous.label
                    amountText = previous.amount
                    target = previous.target
                }
            }
        } else {
            balls.append(number)
            if number == 9 && specialAvailable { select(.black) }
        }
        message = nil
    }

    private var changesText: String {
        let values = deltas
        let positiveCount = values.filter { $0 > 0 }.count
        var parts: [String] = []
        for index in 0..<playerCount where values[index] != 0 {
            if values[index] > 0 && positiveCount > 1 { continue }
            parts.append("\(playerName(index)) \(signed(values[index]))")
        }
        if positiveCount > 1 {
            parts.append("\(NineBallPenaltyStrings.each) +\(amount)")
        }
        return parts.joined(separator: "   ")
    }

    private func signed(_ value: Int) -> String {
        value > 0 ? "+\(value)" : "−\(-value)"
    }

    private func recipientTitle(_ receiver: NineBallPenaltyReceiver) -> String {
        let title = NineBallPenaltyStrings.receiverTitle(receiver)
        guard receiver != .all else { return title }
        let index: Int
        switch receiver {
        case .next: index = (player + 1) % playerCount
        case .prev: index = (player + playerCount - 1) % playerCount
        case .opposite: index = (player + 2) % 4
        case .all: index = player
        }
        return "\(title) · \(playerName(index))"
    }

    private var receiverOptions: [NineBallPenaltyReceiver] {
        if classic || playerCount <= 2 { return [] }
        return playerCount == 4 ? [.next, .prev, .opposite, .all] : [.next, .prev, .all]
    }

    private var keepText: String {
        let next = (player + 1) % playerCount
        let base = NineBallPenaltyStrings.keep(playerName(next))
        if ends {
            return String(format: nineBallText("nine_shot_log_next_breaker", "Next break: %@"), playerName(next))
        }
        return isSpecial || balls.contains(9) ? "\(NineBallPenaltyStrings.spot) · \(base)" : base
    }

    private func chip(_ id: Kind, title: String) -> some View {
        let selected = kind == id
        return Button {
            VibrationManager.shared.vibrateSelection()
            if shot && selected && id == .black { toggleBall(9) }
            else { select(shot && selected ? .normal : id) }
        } label: {
            Text(title)
                .font(.system(size: 14))
                .lineLimit(1)
                .foregroundStyle(selected ? Color(hex: "98EAB9") : .white)
                .padding(.horizontal, 12).frame(minHeight: 36)
                .background(selected ? Color(hex: "285142") : Theme.scoreboardDialogControl, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("nine_ball_penalty_chip_\(idIdentifier(id))")
    }

    private func savedChip(_ index: Int, _ item: NineBallPenaltyItem) -> some View {
        let selected = kind == .saved(index)
        return Button {
            VibrationManager.shared.vibrateSelection()
            select(.saved(index), item: item)
        } label: {
            Text(item.name)
                .font(.system(size: 14))
                .lineLimit(1)
                .foregroundStyle(selected ? Color(hex: "98EAB9") : .white)
                .padding(.horizontal, 12).frame(minHeight: 36)
                .background(selected ? Color(hex: "285142") : Theme.scoreboardDialogControl, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("nine_ball_penalty_saved_\(index)")
    }

    private func reasonChip(_ option: (key: String, title: String)) -> some View {
        let selected = kind == .reason(option.key)
        return Button {
            VibrationManager.shared.vibrateSelection()
            selectReason(option)
        } label: {
            Text(option.title)
                .font(.system(size: 12))
                .lineLimit(1)
                .foregroundStyle(selected ? Color(hex: "98EAB9") : .white)
                .padding(.horizontal, 8).frame(minHeight: 30)
                .background(selected ? Color(hex: "285142") : Theme.scoreboardDialogControl, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("nine_ball_penalty_reason_\(option.key)")
    }

    private func idIdentifier(_ id: Kind) -> String {
        switch id {
        case .black: "black"
        case .gold: "gold"
        case .normal: "normal"
        case .custom: "custom"
        case .saved(let index): "saved_\(index)"
        case .reason(let key): "reason_\(key)"
        }
    }

    private func receiverButton(_ option: NineBallPenaltyReceiver) -> some View {
        let selected = target == option
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button {
            VibrationManager.shared.vibrateSelection()
            target = option
            message = nil
        } label: {
            Text(recipientTitle(option))
                .font(.system(size: 13))
                .lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(selected ? Color(hex: "98EAB9") : .white)
                .frame(maxWidth: .infinity, minHeight: 38)
                .padding(.horizontal, 6)
                .background(selected ? Color(hex: "285142") : Theme.scoreboardDialogControl, in: shape)
                .overlay(shape.strokeBorder(selected ? Color(hex: "98EAB9") : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("nine_ball_penalty_to_\(option.rawValue)")
    }

    private func confirm() {
        guard !submitted && canApply else { return }
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let customItem: NineBallPenaltyItem?
        if kind == .custom, !trimmed.isEmpty {
            let item = NineBallPenaltyItem(name: trimmed, amount: amount, receiver: target)
            guard NineBallPenaltyStrings.canSaveNamedCustom(item, existing: saved, editing: nil) else {
                message = NineBallPenaltyStrings.invalid
                return
            }
            customItem = item
        } else {
            customItem = nil
        }
        guard onApply(amount, target, kind == .black && !gold, name, balls, isSpecial && gold, ends, joinPrevious) else {
            message = NineBallPenaltyStrings.invalid
            return
        }
        submitted = true
        if let customItem {
            let updated = NineBallPenaltyItem.upsert(saved, customItem)
            if NineBallPenaltyPresetStore.shared.save(updated, classic: classic) {
                saved = updated
            } else {
                message = NineBallPenaltyStrings.failed
            }
        }
        onClose()
    }

    // MARK: - Input sections

    @ViewBuilder
    private var roomChipsSection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if canBlack { chip(.black, title: NineBallPenaltyStrings.black) }
                if roomPenalty && !classic && !state.isTournament && rules.blackGold {
                    chip(.gold, title: NineBallPenaltyStrings.gold)
                }
                chip(.custom, title: NineBallPenaltyStrings.custom)
                ForEach(displayedSaved, id: \.index) { entry in
                    savedChip(entry.index, entry.item)
                }
            }
        }
    }

    private func reasonSection(collapsible: Bool) -> some View {
        let title = nineBallText("npen_reason_title", "Foul type (optional)")
        let selection = kind == .custom ? NineBallPenaltyStrings.custom : name
        return VStack(alignment: .leading, spacing: 5) {
            if collapsible {
                Button {
                    VibrationManager.shared.vibrateLight()
                    reasonsExpanded.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.system(size: 12))
                            .foregroundStyle(Color(hex: "CAD3D0"))
                        Spacer(minLength: 0)
                        Text(reasonsExpanded ? nineBallText("npen_reasons_less", "Less") : selection)
                            .font(.system(size: 14, weight: .medium))
                        Image(systemName: reasonsExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .lineLimit(1)
                    .foregroundStyle(Color(hex: "98EAB9"))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 40)
                    .background(Theme.scoreboardDialogControl, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityValue(selection)
                .accessibilityHint(reasonsExpanded ? nineBallText("npen_reasons_less", "Less") : nineBallText("npen_reasons_more", "More"))
                .accessibilityIdentifier("nine_ball_penalty_reasons_toggle")
            } else {
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(hex: "CAD3D0"))
            }
            if !collapsible || reasonsExpanded {
                NineBallWrappingLayout(spacing: 5) {
                    if specialAvailable { chip(.black, title: specialTitle) }
                    ForEach(reasonOptions, id: \.key) { option in
                        reasonChip(option)
                    }
                    chip(.custom, title: NineBallPenaltyStrings.custom)
                    ForEach(displayedSaved, id: \.index) { entry in
                        savedChip(entry.index, entry.item)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func ballRowSection(width: CGFloat, wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: wide ? 6 : 8) {
            Text((needsBall ? nineBallText("npen_offtable_required", "Select the balls knocked off the table")
                  : nineBallText("npen_balls", "Balls pocketed or off the table")) + " · " + nineBallText("nine_ball_shot_multi", "Multi-select"))
                .font(.system(size: 12))
                .foregroundStyle(Color(hex: needsBall ? "98EAB9" : "CAD3D0"))
            let numbers = availableBalls
            let columns = numbers.count > 6 ? 5 : max(1, numbers.count)
            let maxDiameter: CGFloat = wide && numbers.count > columns ? 40 : 48
            let diameter = min(maxDiameter, max(30, (width - CGFloat(columns - 1) * 8) / CGFloat(columns)))
            let rows = stride(from: 0, to: numbers.count, by: columns).map {
                Array(numbers[$0..<min($0 + columns, numbers.count)])
            }
            ForEach(rows.indices, id: \.self) { rowIndex in
                HStack(spacing: 8) {
                    ForEach(rows[rowIndex], id: \.self) { number in
                        let selected = balls.contains(number)
                        Button {
                            VibrationManager.shared.vibrateSelection()
                            toggleBall(number)
                        } label: {
                            ZStack {
                                ThreePoolNumberBall(value: number, diameter: selected ? diameter - 10 : diameter - 4)
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                                Circle()
                                    .strokeBorder(selected ? Color(hex: "98EAB9") : Color.clear, lineWidth: 3)
                                    .allowsHitTesting(false)
                            }
                            .frame(width: diameter, height: diameter)
                            .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .contentShape(Circle())
                        .accessibilityLabel(String(format: NSLocalizedString("trio_numbered_ball", value: "Ball %1$d", comment: ""), number))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("nine_ball_penalty_pot_\(number)")
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func inputsSection(width: CGFloat, wide: Bool, collapsibleReasons: Bool) -> some View {
        if shot {
            reasonSection(collapsible: collapsibleReasons)
            ballRowSection(width: width, wide: wide)
        } else {
            roomChipsSection
        }
        if !wide || !shot { penaltyNameField }
        if !shot { scoreValueSection }
    }

    @ViewBuilder
    private var penaltyNameField: some View {
        if kind == .custom {
            TextField(NineBallPenaltyStrings.namePlaceholder, text: Binding(get: { label }, set: { value in
                label = String(value.prefix(NineBallPenaltyItem.maximumNameLength))
                message = nil
            }), prompt: Text(NineBallPenaltyStrings.namePlaceholder).foregroundColor(Color(hex: "CAD3D0")))
            .font(.system(size: 14)).foregroundStyle(.white)
            .submitLabel(.done)
            .padding(.horizontal, 12).frame(minHeight: 38)
            .background(Theme.scoreboardDialogControl, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityIdentifier("nine_ball_penalty_name")
            if saved.contains(where: { $0.name == label.trimmingCharacters(in: .whitespacesAndNewlines) }) {
                Text(NineBallPenaltyStrings.updateHint)
                    .font(.system(size: 12)).foregroundStyle(Color(hex: "CAD3D0"))
            }
        }
    }

    @ViewBuilder
    private var scoreValueSection: some View {
        HStack(spacing: 8) {
            Text(NineBallPenaltyStrings.score).font(.system(size: 14)).foregroundStyle(.white)
                .lineLimit(2).minimumScaleFactor(0.7)
            Spacer()
            HStack(spacing: 0) {
                Button {
                    let next = NineBallPenaltyAmountPolicy.amount(String(amount - 1), shot: shot)
                    if next != amount { VibrationManager.shared.vibrateLight() }
                    amountText = String(next)
                    message = nil
                } label: {
                    Image(systemName: "minus").frame(width: 40, height: 40).foregroundStyle(.white)
                }.buttonStyle(.plain).accessibilityLabel("−")
                    .accessibilityIdentifier("nine_ball_penalty_less")
                TextField("", text: Binding(get: { amountText }, set: { value in
                    let digits = String(value.filter(\.isNumber).prefix(2))
                    amountText = digits.isEmpty ? "" : String(NineBallPenaltyAmountPolicy.amount(digits, shot: shot))
                    message = nil
                }))
                .keyboardType(.numberPad).multilineTextAlignment(.center).monospacedDigit()
                .frame(width: 40, height: 40).foregroundStyle(.white)
                .accessibilityIdentifier("nine_ball_penalty_amount")
                Button {
                    if amount < 99 { VibrationManager.shared.vibrateLight() }
                    amountText = String(min(99, amount + 1))
                    message = nil
                } label: {
                    Image(systemName: "plus").frame(width: 40, height: 40).foregroundStyle(.white)
                }.buttonStyle(.plain).accessibilityLabel("+")
                    .accessibilityIdentifier("nine_ball_penalty_more")
            }
            .background(Theme.scoreboardDialogControl, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    @ViewBuilder
    private var valuesSection: some View {
        if canEndRack {
            Toggle(specialTitle + " · " + nineBallText("npen_end_rack", "End rack after penalty"), isOn: $endRack)
                .font(.system(size: 14, weight: .medium)).foregroundStyle(Color(hex: "FFE08A"))
                .tint(Theme.primary).trailingSwitchClearance().accessibilityIdentifier("nine_ball_penalty_end_rack")
        }
        if shot {
            scoreValueSection
        }
        if !receiverOptions.isEmpty {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    receiverButton(.next)
                    receiverButton(.prev)
                }
                HStack(spacing: 6) {
                    if receiverOptions.contains(.opposite) { receiverButton(.opposite) }
                    receiverButton(.all)
                }
            }
        }
        Text(changesText)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.75)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .center)
            .accessibilityIdentifier("nine_ball_penalty_preview")
        if joinPrevious, preview.accepted, let carried = preview.state.carriedFoulReward {
            Text(nineBallText("nine_ball_previous_reward_counted", "Previous shot bonus already counted")
                 + " · " + signed(carried.delta(for: player)))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.NineBall.gold)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("nine_ball_penalty_previous_reward")
        }
        if !classic {
            // 与安卓 / 鸿蒙一致：这行提示整行横向居中，而不是贴左。
            Text(keepText)
                .font(.system(size: 13))
                .foregroundStyle(Color(hex: "CAD3D0"))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
                .accessibilityIdentifier("nine_ball_penalty_keep")
                .padding(.top, 13)
        }
        if let message {
            Text(message).font(.system(size: 12)).foregroundStyle(Color(hex: "F09892"))
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let availableWidth = max(0, proxy.size.width - 24)
            let wide = availableWidth >= 570 && proxy.size.width > proxy.size.height
            let dialogWidth = min(availableWidth, wide ? 684 : 420)
            let columnHeight = max(0, proxy.size.height - 52)
            let scrollHeight = max(44, proxy.size.height - 158)
            // The single column also needs space for the name, amount and recipients.
            let collapsibleReasons = wide ? columnHeight < 380 : scrollHeight < 560
            ZStack {
                Theme.scoreboardDialogScrim
                    .ignoresSafeArea()
                    .onTapGesture { onClose() }
                VStack(spacing: 10) {
                    if wide {
                        let columnWidth = (dialogWidth - 28 - 2 * 16 - 1) / 2
                        HStack(alignment: .top, spacing: 16) {
                            VStack(alignment: .leading, spacing: 8) {
                                headerRow(showClose: false)
                                ScrollView {
                                    VStack(alignment: .leading, spacing: shot ? 6 : 9) {
                                        playerLabel
                                        inputsSection(width: columnWidth, wide: true, collapsibleReasons: collapsibleReasons)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .defaultScrollAnchor(.center, for: .alignment)
                            }
                            .frame(width: columnWidth)
                            Rectangle().fill(Theme.scoreboardDialogControl).frame(width: 1)
                            VStack(spacing: 10) {
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 9) {
                                        if shot { penaltyNameField }
                                        valuesSection
                                    }
                                }
                                .defaultScrollAnchor(.center, for: .alignment)
                                .frame(maxWidth: .infinity)
                                actionsRow
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .frame(height: min(shot ? 380 : 300, columnHeight))
                    } else {
                        headerRow(showClose: shot && proxy.size.height >= proxy.size.width)
                        AdaptiveSetupDialogScrollView(maxHeight: scrollHeight, bottomClearance: 0) {
                            VStack(alignment: .leading, spacing: 9) {
                                playerLabel
                                inputsSection(width: dialogWidth - 28, wide: false, collapsibleReasons: collapsibleReasons)
                                valuesSection
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        actionsRow
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                .padding(14)
                .frame(width: dialogWidth)
                .background(Theme.scoreboardDialogSurface)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .contentShape(Rectangle())
                .onTapGesture { }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("nine_ball_penalty_dialog")
            }
        }
    }

    private var playerLabel: some View {
        Text(playerName(player))
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityIdentifier("nine_ball_penalty_player")
    }

    private func headerRow(showClose: Bool) -> some View {
        HStack {
            Text(shot ? NineBallShotStrings.kindTitle(.foul) : NineBallPenaltyStrings.title)
                .accessibilityIdentifier("nine_ball_penalty_title")
                .accessibilityAddTraits(.isHeader)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            if showClose {
                ScoreboardDialogCloseButton(action: onClose, accessibilityIdentifier: "nine_ball_penalty_close")
            }
        }
    }

    private var actionsRow: some View {
        HStack(spacing: 9) {
            Button(action: onClose) {
                Text(NSLocalizedString("cancel", comment: ""))
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Theme.scoreboardDialogControl, in: Capsule())
            }
            .buttonStyle(.plain)
            Button(action: confirm) {
                Text(ends ? nineBallText("npen_end_rack", "End rack after penalty") : NineBallPenaltyStrings.confirm)
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color(hex: "22854C"), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!canApply)
            .opacity(canApply ? 1 : 0.5)
            .accessibilityIdentifier("nine_ball_penalty_apply")
        }
        .lineLimit(1).minimumScaleFactor(0.65)
    }
}
