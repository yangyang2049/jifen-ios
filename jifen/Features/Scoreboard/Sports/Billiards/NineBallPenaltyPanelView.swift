import ScoreCore
import SwiftUI

/// Penalty overlay mirroring HarmonyOS `NinePenaltyPanel`: choose a custom
/// penalty, a saved preset, or black gold 9 for the selected player.
struct NineBallPenaltyPanelView: View {
    enum Kind: Hashable {
        case black
        case custom
        case saved(Int)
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
    let onApply: (Int, NineBallPenaltyReceiver, Bool, String) -> Bool
    let onClose: () -> Void

    @State private var kind: Kind
    @State private var label = ""
    @State private var amountText: String
    @State private var target: NineBallPenaltyReceiver
    @State private var saved: [NineBallPenaltyItem]
    @State private var message: String?
    @State private var submitted = false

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
        onApply: @escaping (Int, NineBallPenaltyReceiver, Bool, String) -> Bool,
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
        self.onApply = onApply
        self.onClose = onClose
        let initial: Kind = canBlack ? .black : .custom
        _kind = State(initialValue: initial)
        _label = State(initialValue: "")
        _amountText = State(initialValue: String(initial == .black
            ? rules.blackAmount(goldenNine: goldenNine, normalWin: normalWin)
            : max(1, foul)))
        let initialTarget: NineBallPenaltyReceiver = state.playerCount == 2 ? .next
            : (initial == .black
                ? (rules.receiver == .opposite && state.playerCount != 4 ? .next : rules.receiver)
                : .next)
        _target = State(initialValue: initialTarget)
        _saved = State(initialValue: NineBallPenaltyPresetStore.shared.load(classic: classic))
    }

    private var name: String {
        switch kind {
        case .black: NineBallPenaltyStrings.black
        case .custom: label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? NineBallPenaltyStrings.title : label.trimmingCharacters(in: .whitespacesAndNewlines)
        case .saved(let index): saved.indices.contains(index) ? saved[index].name : NineBallPenaltyStrings.title
        }
    }

    private var amount: Int { min(99, max(1, Int(amountText) ?? 0)) }

    private var displayedSaved: [(index: Int, item: NineBallPenaltyItem)] {
        saved.enumerated().compactMap { index, item in
            item.isValid && (item.receiver != .opposite || playerCount == 4) ? (index, item) : nil
        }
    }

    private var preview: ReduceResult<NineBallChaseState, NineBallChaseEvent> {
        NineBallChaseReducer().reduce(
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

    private func select(_ next: Kind, item: NineBallPenaltyItem? = nil) {
        kind = next
        message = nil
        switch next {
        case .black:
            label = ""
            amountText = String(rules.blackAmount(goldenNine: goldenNine, normalWin: normalWin))
            target = playerCount == 2 ? .next : rules.receiver
        case .custom:
            label = ""
            amountText = String(max(1, foul))
            target = .next
        case .saved:
            label = item?.name ?? ""
            amountText = String(item?.amount ?? max(1, foul))
            target = playerCount == 2 ? .next : (item?.receiver ?? .next)
        }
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

    private func idIdentifier(_ id: Kind) -> String {
        switch id {
        case .black: "black"
        case .custom: "custom"
        case .saved(let index): "saved_\(index)"
        }
    }

    private func receiverButton(_ option: NineBallPenaltyReceiver) -> some View {
        let selected = target == option
        return Button {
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
        // Validate a named custom preset before applying, matching HarmonyOS.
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
        guard preview.accepted, onApply(amount, target, kind == .black, name) else {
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

    var body: some View {
        GeometryReader { proxy in
            let width = Theme.dialogWidth(availableWidth: proxy.size.width, phonePreferredWidth: 420, padPreferredWidth: 684)
            ZStack {
                Theme.scoreboardDialogScrim
                    .ignoresSafeArea()
                    .onTapGesture { onClose() }
                VStack(spacing: 10) {
                    HStack {
                        Text("\(playerName(player)) · \(NineBallPenaltyStrings.title)")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer()
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 9) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    if canBlack { chip(.black, title: NineBallPenaltyStrings.black) }
                                    chip(.custom, title: NineBallPenaltyStrings.custom)
                                    ForEach(displayedSaved, id: \.index) { entry in
                                        savedChip(entry.index, entry.item)
                                    }
                                }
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
                            HStack(spacing: 8) {
                                Text(NineBallPenaltyStrings.score).font(.system(size: 14)).foregroundStyle(.white)
                                Spacer()
                                HStack(spacing: 0) {
                                    Button {
                                        amountText = String(max(1, amount - 1))
                                        message = nil
                                    } label: {
                                        Image(systemName: "minus").frame(width: 40, height: 40).foregroundStyle(.white)
                                    }.buttonStyle(.plain).accessibilityLabel("−")
                                        .accessibilityIdentifier("nine_ball_penalty_less")
                                    TextField("", text: Binding(get: { amountText }, set: { value in
                                        amountText = String(value.filter(\.isNumber).prefix(2))
                                        message = nil
                                    }))
                                    .keyboardType(.numberPad).multilineTextAlignment(.center).monospacedDigit()
                                    .frame(width: 40, height: 40).foregroundStyle(.white)
                                    .accessibilityIdentifier("nine_ball_penalty_amount")
                                    Button {
                                        amountText = String(min(99, amount + 1))
                                        message = nil
                                    } label: {
                                        Image(systemName: "plus").frame(width: 40, height: 40).foregroundStyle(.white)
                                    }.buttonStyle(.plain).accessibilityLabel("+")
                                        .accessibilityIdentifier("nine_ball_penalty_more")
                                }
                                .background(Color(hex: "39413F"), in: RoundedRectangle(cornerRadius: 10))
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
                                Text(keepText).font(.system(size: 13)).foregroundStyle(Color(hex: "CAD3D0"))
                            }
                            if let message {
                                Text(message).font(.system(size: 12)).foregroundStyle(Color(hex: "F09892"))
                            }
                        }
                    }.frame(maxHeight: max(120, proxy.size.height - 220))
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
                .padding(14)
                .frame(width: width)
                .background(Color(hex: "202525"), in: RoundedRectangle(cornerRadius: 20))
                .contentShape(Rectangle())
                .onTapGesture { }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("nine_ball_penalty_dialog")
            }
        }
    }
}
