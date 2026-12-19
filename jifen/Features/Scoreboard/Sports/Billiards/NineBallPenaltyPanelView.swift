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
    let joinPrevious: Bool
    let onApply: (Int, NineBallPenaltyReceiver, Bool, String, [Int]) -> Bool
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
        joinPrevious: Bool = false,
        initialBalls: [Int] = [],
        onApply: @escaping (Int, NineBallPenaltyReceiver, Bool, String, [Int]) -> Bool,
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
        self.joinPrevious = joinPrevious
        self.onApply = onApply
        self.onClose = onClose
        let initial: Kind = canBlack ? .black : .custom
        _kind = State(initialValue: initial)
        _label = State(initialValue: "")
        _amountText = State(initialValue: String(initial == .black
            ? rules.blackAmount(goldenNine: goldenNine, normalWin: normalWin)
            : NineBallPenaltyAmountPolicy.amount(String(foul), shot: shot)))
        let initialTarget: NineBallPenaltyReceiver = state.playerCount == 2 ? .next
            : (initial == .black
                ? (rules.receiver == .opposite && state.playerCount != 4 ? .next : rules.receiver)
                : .next)
        _target = State(initialValue: initialTarget)
        _saved = State(initialValue: NineBallPenaltyPresetStore.shared.load(classic: classic))
        _balls = State(initialValue: initialBalls)
    }

    private var name: String {
        switch kind {
        case .black: NineBallPenaltyStrings.black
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
        guard let table = state.table else { return [] }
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
                blackNine: kind == .black, overrideShotWin: false,
                roundNumber: state.roundNumber, breakerPlayer: state.breakerPlayer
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
        kind = next
        message = nil
        switch next {
        case .black:
            label = ""
            reasonLabel = ""
            amountText = String(rules.blackAmount(goldenNine: goldenNine, normalWin: normalWin))
            target = playerCount == 2 ? .next : rules.receiver
        case .custom:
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
        if kind == .reason(option.key) {
            select(.custom)
        } else {
            kind = .reason(option.key)
            reasonLabel = option.title
            label = ""
            message = nil
            amountText = String(NineBallPenaltyAmountPolicy.amount(String(foul), shot: shot))
            target = .next
        }
    }

    private func toggleBall(_ number: Int) {
        if let index = balls.firstIndex(of: number) {
            balls.remove(at: index)
        } else {
            balls.append(number)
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
        return kind == .black ? "\(NineBallPenaltyStrings.spot) · \(base)" : base
    }

    private func chip(_ id: Kind, title: String) -> some View {
        let selected = kind == id
        return Button {
            VibrationManager.shared.vibrateSelection()
            select(id)
        } label: {
            Text(title)
                .font(.system(size: 14))
                .lineLimit(1)
                .foregroundStyle(selected ? Color(hex: "98EAB9") : .white)
                .padding(.horizontal, 12).frame(minHeight: 36)
                .background(selected ? Color(hex: "285142") : Color(hex: "393F42"), in: Capsule())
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
                .background(selected ? Color(hex: "285142") : Color(hex: "393F42"), in: Capsule())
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
                .background(selected ? Color(hex: "285142") : Color(hex: "393F42"), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("nine_ball_penalty_reason_\(option.key)")
    }

    private func idIdentifier(_ id: Kind) -> String {
        switch id {
        case .black: "black"
        case .custom: "custom"
        case .saved(let index): "saved_\(index)"
        case .reason(let key): "reason_\(key)"
        }
    }

    private func receiverButton(_ option: NineBallPenaltyReceiver) -> some View {
        let selected = target == option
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
                .background(selected ? Color(hex: "285142") : Color(hex: "393F42"), in: Capsule())
                .overlay(Capsule().stroke(selected ? Color(hex: "98EAB9") : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("nine_ball_penalty_to_\(option.rawValue)")
    }

    private func confirm() {
        guard !submitted else { return }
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
        guard preview.accepted, onApply(amount, target, kind == .black, name, balls) else {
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
                chip(.custom, title: NineBallPenaltyStrings.custom)
                ForEach(displayedSaved, id: \.index) { entry in
                    savedChip(entry.index, entry.item)
                }
            }
        }
    }

    @ViewBuilder
    private var reasonSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(nineBallText("npen_reason_title", "Foul type (optional)"))
                .font(.system(size: 12))
                .foregroundStyle(Color(hex: "CAD3D0"))
            HStack(spacing: 5) {
                if canBlack { chip(.black, title: NineBallPenaltyStrings.black) }
                chip(.custom, title: NineBallPenaltyStrings.custom)
                ForEach(displayedSaved, id: \.index) { entry in
                    savedChip(entry.index, entry.item)
                }
            }
            let rows = stride(from: 0, to: reasonOptions.count, by: 4).map {
                Array(reasonOptions[$0..<min($0 + 4, reasonOptions.count)])
            }
            ForEach(rows.indices, id: \.self) { rowIndex in
                HStack(spacing: 5) {
                    ForEach(rows[rowIndex].indices, id: \.self) { itemIndex in
                        reasonChip(rows[rowIndex][itemIndex])
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var ballRowSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(nineBallText("npen_balls", "Balls pocketed"))
                .font(.system(size: 12))
                .foregroundStyle(Color(hex: "CAD3D0"))
            // 9 球时拆成 5 + 4 两行，其余保持一行；球径按可用宽度放大到 48 上限。
            let rows = stride(from: 0, to: availableBalls.count, by: 5).map {
                Array(availableBalls[$0..<min($0 + 5, availableBalls.count)])
            }
            ForEach(rows.indices, id: \.self) { rowIndex in
                HStack(spacing: 8) {
                    ForEach(rows[rowIndex], id: \.self) { number in
                        let selected = balls.contains(number)
                        Button {
                            VibrationManager.shared.vibrateSelection()
                            toggleBall(number)
                        } label: {
                            ThreePoolNumberBall(value: number, diameter: 36)
                                .frame(width: 36, height: 36)
                                .overlay(Circle().stroke(selected ? Color(hex: "98EAB9") : Color.clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("nine_ball_penalty_pot_\(number)")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var inputsSection: some View {
        if shot {
            reasonSection
            ballRowSection
        } else {
            roomChipsSection
        }
        if kind == .custom {
            TextField(NineBallPenaltyStrings.namePlaceholder, text: Binding(get: { label }, set: { value in
                label = String(value.prefix(NineBallPenaltyItem.maximumNameLength))
                message = nil
            }))
            .font(.system(size: 14)).foregroundStyle(.white)
            .padding(.horizontal, 12).frame(minHeight: 38)
            .background(Color(hex: "39413F"), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityIdentifier("nine_ball_penalty_name")
            if saved.contains(where: { $0.name == label.trimmingCharacters(in: .whitespacesAndNewlines) }) {
                Text(NineBallPenaltyStrings.updateHint)
                    .font(.system(size: 12)).foregroundStyle(Color(hex: "CAD3D0"))
            }
        }
        if !shot {
            scoreValueSection
        }
    }

    @ViewBuilder
    private var scoreValueSection: some View {
        HStack(spacing: 8) {
            Text(NineBallPenaltyStrings.score).font(.system(size: 14)).foregroundStyle(.white)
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
            .background(Color(hex: "39413F"), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    @ViewBuilder
    private var valuesSection: some View {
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
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .center)
            .accessibilityIdentifier("nine_ball_penalty_preview")
        if !classic {
            // 与安卓 / 鸿蒙一致：这行提示整行横向居中，而不是贴左。
            Text(keepText)
                .font(.system(size: 13))
                .foregroundStyle(Color(hex: "CAD3D0"))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
                .accessibilityIdentifier("nine_ball_penalty_keep")
        }
        if let message {
            Text(message).font(.system(size: 12)).foregroundStyle(Color(hex: "F09892"))
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 570 && proxy.size.width > proxy.size.height
            ZStack {
                Theme.scoreboardDialogScrim
                    .ignoresSafeArea()
                    .onTapGesture { onClose() }
                VStack(spacing: 10) {
                    headerRow
                    if wide {
                        HStack(alignment: .top, spacing: 16) {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 9) {
                                    inputsSection
                                }
                            }
                            .frame(maxWidth: .infinity)
                            Rectangle().fill(Color(hex: "424B48")).frame(width: 1).frame(height: proxy.size.height - 28)
                            VStack(spacing: 10) {
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 9) {
                                        valuesSection
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                actionsRow
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .frame(maxHeight: min(300, max(100, proxy.size.height - 52)))
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 9) {
                                inputsSection
                                valuesSection
                            }
                        }
                        .frame(maxHeight: max(70, proxy.size.height - 158))
                        actionsRow
                    }
                }
                .padding(14)
                .frame(width: Theme.dialogWidth(availableWidth: proxy.size.width, phonePreferredWidth: 420, padPreferredWidth: 684))
                .background(Color(hex: "202525"), in: RoundedRectangle(cornerRadius: 20))
                .contentShape(Rectangle())
                .onTapGesture { }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("nine_ball_penalty_dialog")
            }
        }
    }

    private var headerRow: some View {
        HStack {
            Text("\(playerName(player)) · \(shot ? NineBallShotStrings.kindTitle(.foul) : NineBallPenaltyStrings.title)")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer()
        }
    }

    private var actionsRow: some View {
        HStack(spacing: 9) {
            Button(NSLocalizedString("cancel", comment: "")) { onClose() }
                .font(.system(size: 15)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color(hex: "424849"), in: Capsule())
                .buttonStyle(.plain)
            Button(NineBallPenaltyStrings.confirm) { confirm() }
                .font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color(hex: "22854C"), in: Capsule())
                .buttonStyle(.plain)
                .disabled(!preview.accepted)
                .opacity(preview.accepted ? 1 : 0.5)
                .accessibilityIdentifier("nine_ball_penalty_apply")
        }
    }
}
