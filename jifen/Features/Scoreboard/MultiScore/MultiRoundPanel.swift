import SwiftUI

enum MultiRoundText {
    static func title(_ number: Int) -> String {
        String.localizedStringWithFormat(NSLocalizedString("multi_round_title", comment: ""), number)
    }
    static func count(_ number: Int) -> String {
        String.localizedStringWithFormat(NSLocalizedString("multi_round_count", comment: ""), number)
    }
    static func signed(_ amount: Int) -> String { amount > 0 ? "+\(amount)" : String(amount) }
    static var range: String {
        NSLocalizedString("trio_total", comment: "") + "  −9999 … 9999"
    }
}

struct MultiRoundPanel: Identifiable {
    let id = UUID()
    let number: Int
    let history: Bool
    let finish: Bool
}

struct MultiRoundPanelView: View {
    let panel: MultiRoundPanel
    let ledger: MultiScoreLedger
    let onChange: (Int, Int) -> Void
    let onCancel: () -> Void
    let onConfirm: () -> Bool
    @State private var inputs: [String]
    @State private var saveFailed = false
    @FocusState private var editing: Int?

    init(panel: MultiRoundPanel, ledger: MultiScoreLedger, onChange: @escaping (Int, Int) -> Void,
         onCancel: @escaping () -> Void, onConfirm: @escaping () -> Bool) {
        self.panel = panel
        self.ledger = ledger
        self.onChange = onChange
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        _inputs = State(initialValue: ledger.players.indices.map {
            let value = ledger.delta(at: $0)
            return value == 0 ? "" : String(value)
        })
    }

    private func amount(_ text: String) -> Int? {
        text.isEmpty ? 0 : Int(text.replacingOccurrences(of: "−", with: "-"))
    }

    private func total(_ index: Int) -> Int? {
        guard let number = amount(inputs[index]) else { return nil }
        return ledger.total(at: index, replacingDelta: number)
    }

    private var valid: Bool { inputs.indices.allSatisfy { total($0) != nil } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button(NSLocalizedString("close", comment: ""), action: onCancel)
                    .accessibilityIdentifier("multi_round_close")
                Spacer()
                Text(panel.history ? NSLocalizedString("multi_round_history", comment: "") : MultiRoundText.title(panel.number))
                    .font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                Spacer()
                if !panel.history {
                    if editing != nil {
                        Button { editing = nil } label: {
                            Image(systemName: "keyboard.chevron.compact.down").frame(width: 40, height: 40)
                        }
                        .accessibilityLabel(NSLocalizedString("done", comment: ""))
                        .accessibilityIdentifier("multi_round_hide_keyboard")
                    }
                    Button {
                        editing = nil
                        if !onConfirm() { saveFailed = true }
                    } label: {
                        Text(panel.finish ? NSLocalizedString("match_end_round_current", comment: "")
                                          : NSLocalizedString("confirm", comment: ""))
                            .font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.68)
                            .foregroundStyle(.white)
                            .padding(.horizontal, Theme.padding).frame(minHeight: 40)
                            .background(Theme.primary, in: Capsule())
                    }
                    .disabled(!valid).opacity(valid ? 1 : 0.45)
                    .accessibilityIdentifier("multi_round_confirm")
                }
            }
            .padding(.horizontal).padding(.vertical, Theme.Inset.control)
            Divider()
            if panel.history {
                ScrollView {
                    MultiRoundHistoryView(results: ledger.rounds ?? []).padding()
                }
            } else {
                if !valid || saveFailed {
                    Text(valid ? NSLocalizedString("scoreboard_save_failed", comment: "") : MultiRoundText.range)
                        .foregroundStyle(.red).font(.footnote).padding(.top, Theme.Inset.small)
                }
                HStack {
                    Text(NSLocalizedString("multi_score_player_default", comment: ""))
                    Spacer()
                    Text(NSLocalizedString("multi_round_delta", comment: "")).frame(width: 104)
                    Text(NSLocalizedString("trio_total", comment: "")).frame(width: 65, alignment: .trailing)
                }
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.horizontal).padding(.vertical, Theme.sm)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(ledger.players.indices, id: \.self) { seat in
                            row(seat)
                            Divider()
                        }
                    }.padding(.horizontal)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .frame(maxWidth: 740)
        .presentationDragIndicator(.hidden)
        .onSubmit { editing = nil }
    }

    private func change(_ index: Int, _ text: String) {
        inputs[index] = text
        saveFailed = false
        if let value = amount(text), ledger.total(at: index, replacingDelta: value) != nil {
            onChange(index, value)
        }
    }

    private func row(_ seat: Int) -> some View {
        HStack {
            Text(String(seat + 1)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Text(ledger.players[seat].name).lineLimit(1)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                Button {
                    let raw = inputs[seat]
                    change(seat, raw.hasPrefix("-") ? String(raw.dropFirst()) : "-" + raw)
                    editing = seat
                } label: {
                    Image(systemName: "plus.forwardslash.minus").frame(width: 38, height: 42)
                }
                .accessibilityIdentifier("multi_round_sign_\(seat)")
                TextField("0", text: Binding(get: { inputs[seat] }, set: { change(seat, $0) }))
                    .keyboardType(.numbersAndPunctuation).focused($editing, equals: seat)
                    .multilineTextAlignment(.trailing).monospacedDigit()
                    .padding(.trailing, Theme.sm)
                    .accessibilityIdentifier("multi_round_input_\(seat)")
            }
            .frame(width: 104)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(total(seat) == nil ? Color.red : Color.secondary.opacity(0.25)))
            Text(total(seat).map(String.init) ?? "—")
                .font(.body.weight(.semibold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.75).frame(width: 65, alignment: .trailing)
                .accessibilityIdentifier("multi_round_total_\(seat)")
        }
        .padding(.vertical, Theme.Inset.chip)
    }
}

struct MultiRoundHistoryView: View {
    let results: [MultiRoundResult]

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 14) {
            if results.isEmpty {
                Text(NSLocalizedString("record_empty", comment: "")).foregroundStyle(.secondary)
            }
            ForEach(results.indices.reversed(), id: \.self) { i in
                let result = results[i]
                VStack(spacing: 10) {
                    HStack {
                        Text(MultiRoundText.title(i + 1)).font(.headline)
                            .accessibilityIdentifier("multi_round_result_\(i + 1)")
                        Spacer()
                        Text(NSLocalizedString("multi_round_delta", comment: "")).frame(width: 82)
                        Text(NSLocalizedString("trio_total", comment: "")).frame(width: 64, alignment: .trailing)
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    Divider()
                    ForEach(result.players) { player in
                        HStack {
                            Text(player.name).lineLimit(1)
                            Spacer()
                            let delta = result.deltas[player.id]
                            Text(MultiRoundText.signed(delta))
                                .foregroundStyle(delta == 0 ? Color.secondary : Color.primary)
                                .frame(width: 82)
                            Text(String(player.score)).fontWeight(.semibold)
                                .frame(width: 64, alignment: .trailing)
                        }
                        .monospacedDigit()
                    }
                }
                .padding()
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }
}
