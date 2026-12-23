import ScoreCore
import SwiftUI

// MARK: - Shared popup scaffolding

struct PairDoublesBackdrop<Content: View, Actions: View>: View {
    let onTapOutside: () -> Void
    let maxWidth: CGFloat
    let scrollable: Bool
    let content: Content
    let actions: Actions

    init(
        onTapOutside: @escaping () -> Void,
        maxWidth: CGFloat = 360,
        scrollable: Bool = false,
        @ViewBuilder content: () -> Content,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.onTapOutside = onTapOutside
        self.maxWidth = maxWidth
        self.scrollable = scrollable
        self.content = content()
        self.actions = actions()
    }

    var body: some View {
        GeometryReader { proxy in
            let inset: CGFloat = proxy.size.height < 300 ? 8 : 16
            let hasActions = Actions.self != EmptyView.self
            ZStack {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture(perform: onTapOutside)
                VStack(spacing: hasActions ? inset : 0) {
                    AdaptiveSetupDialogScrollView(
                        maxHeight: max(44, proxy.size.height - 2 * inset - (hasActions ? 74 : 12)),
                        bottomClearance: 0
                    ) {
                        content
                    }
                    actions
                }
                .fixedSize(horizontal: false, vertical: scrollable ? false : true)
                .padding(.vertical, inset)
                .padding(.horizontal, 16)
                .frame(maxWidth: maxWidth)
                .background(PairDoublesPalette.surface)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.horizontal, 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct PairDoublesPopupButton: View {
    let label: String
    var primary: Bool = false
    var enabled: Bool = true
    var id: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 16, weight: primary ? .bold : .medium))
                .foregroundStyle(primary ? Color.white : Color.white.opacity(0.9))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(primary ? PairDoublesPalette.green : PairDoublesPalette.card)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityIdentifier(id)
    }
}

private struct PairDoublesPopupHeader: View {
    let title: String
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
            Spacer(minLength: 0)
            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(PairDoublesPalette.light)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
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
        PairDoublesBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 14) {
                Text(title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)
                Text(message)
                    .font(.system(size: 14))
                    .foregroundStyle(PairDoublesPalette.light)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 64, alignment: .center)
                HStack(spacing: 10) {
                    PairDoublesPopupButton(label: cancelLabel, id: "pair_confirm_cancel", action: onCancel)
                    PairDoublesPopupButton(label: confirmLabel, primary: true, id: confirmID, action: onConfirm)
                }
            }
        }
    }
}

// MARK: - Edit names (4 seats)

struct PairDoublesEditNamesPopup: View {
    let names: [String]
    let onCancel: () -> Void
    let onSave: ([String]) -> Void

    @State private var drafts: [String]

    init(names: [String], onCancel: @escaping () -> Void, onSave: @escaping ([String]) -> Void) {
        self.names = names
        self.onCancel = onCancel
        self.onSave = onSave
        _drafts = State(initialValue: Array(names.prefix(4)))
    }

    var body: some View {
        PairDoublesBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 10) {
                PairDoublesPopupHeader(title: pairText("rotation_edit", "Edit names"), onCancel: onCancel)
                ForEach(0..<4, id: \.self) { seat in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(PairDoublesPalette.team(seat >> 1))
                            .frame(width: 9, height: 9)
                        TextField(
                            "",
                            text: bindingForSeat(seat),
                            prompt: Text(pairTextFormat("pair_player_no", "Player %1$d", seat + 1))
                                .foregroundStyle(PairDoublesPalette.light.opacity(0.6))
                        )
                        .font(.system(size: 15))
                        .foregroundStyle(Color.white)
                        .submitLabel(.done)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .frame(height: 42)
                        .background(PairDoublesPalette.card)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityIdentifier("pair_name_field_\(seat)")
                    }
                }
            }
        } actions: {
            HStack(spacing: 10) {
                PairDoublesPopupButton(label: pairText("cancel", "Cancel"), id: "pair_names_cancel", action: onCancel)
                PairDoublesPopupButton(label: pairText("save", "Save"), primary: true, id: "pair_names_save") {
                    onSave(drafts)
                }
            }
        }
    }

    private func bindingForSeat(_ seat: Int) -> Binding<String> {
        Binding(
            get: { drafts.indices.contains(seat) ? drafts[seat] : "" },
            set: { value in
                while drafts.count < 4 { drafts.append("") }
                drafts[seat] = value
            }
        )
    }
}

// MARK: - Foul reason picker

struct PairDoublesFoulReasonPopup: View {
    let initialReasons: [String]
    let hasObjectEvent: Bool
    let hasBallEvent: Bool
    let onCancel: () -> Void
    let onConfirm: ([String]) -> Void

    @State private var draft: [String]

    init(
        initialReasons: [String],
        hasObjectEvent: Bool,
        hasBallEvent: Bool,
        onCancel: @escaping () -> Void,
        onConfirm: @escaping ([String]) -> Void
    ) {
        self.initialReasons = initialReasons
        self.hasObjectEvent = hasObjectEvent
        self.hasBallEvent = hasBallEvent
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        _draft = State(initialValue: initialReasons)
    }

    private func available(_ id: String) -> Bool {
        PoolDoubles.foulReasonAvailable(id: id, hasObjectEvent: hasObjectEvent, hasBallEvent: hasBallEvent)
    }

    var body: some View {
        PairDoublesBackdrop(onTapOutside: onCancel, maxWidth: 470) {
            VStack(spacing: 10) {
                Text(pairText("pair_foul_reasons", "Other fouls"))
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)

                reasonGroup(title: pairText("pair_reason_result", "Shot result"), ids: PairDoublesDerive.reasonGroupResult())
                reasonGroup(title: pairText("pair_reason_action", "Shot technique"), ids: PairDoublesDerive.reasonGroupAction())
                reasonGroup(title: pairText("pair_reason_match", "Match rules"), ids: PairDoublesDerive.reasonGroupMatch())
            }
        } actions: {
            HStack(spacing: 10) {
                PairDoublesPopupButton(label: pairText("cancel", "Cancel"), id: "pair_reason_cancel", action: onCancel)
                PairDoublesPopupButton(label: pairText("ok", "OK"), primary: true, id: "pair_reason_confirm") {
                    onConfirm(draft)
                }
            }
        }
    }

    private func reasonGroup(title: String, ids: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(PairDoublesPalette.light)
            FlexibleWrap {
                ForEach(ids, id: \.self) { id in
                    reasonChip(id: id)
                }
            }
        }
    }

    private func reasonChip(id: String) -> some View {
        let selected = draft.contains(id)
        let enabled = available(id)
        return Button {
            draft = PoolDoubles.toggleFoulReason(draft, id: id)
            VibrationManager.shared.vibrateLight()
        } label: {
            Text(PairDoublesDerive.reasonText(id))
                .font(.system(size: 13))
                .foregroundStyle(selected ? Color(hex: "8DF0B4") : Color.white)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 38)
                .padding(.horizontal, 8)
                .background(selected ? Color(hex: "193F32") : PairDoublesPalette.card)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(selected ? Color(hex: "8DF0B4") : Color.clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityIdentifier("pair_reason_\(id)")
    }
}

/// Lightweight wrapping flow layout for reason chips.
private struct FlexibleWrap<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // The two-column wrap keeps the dialog compact on phones.
            let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]
            LazyVGrid(columns: columns, spacing: 6) {
                content()
            }
        }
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
    let options: [PairDoublesOption]
    let onCancel: () -> Void

    var body: some View {
        PairDoublesBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)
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
            .padding(.horizontal, 10)
            .background(PairDoublesPalette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Seat choice (correct shooter / next breaker)

struct PairDoublesSeatChoicePopup: View {
    let title: String
    let seats: [Int]
    let names: [String]
    let selected: Int
    let excludeSeat: Int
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
                            ForEach(PairDoublesDerive.memberSeats(side: side), id: \.self) { seat in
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
    let onChoose: (Int) -> Void
    let onCancel: () -> Void

    @State private var selected: Int = 0

    private func name(_ seat: Int) -> String {
        names.indices.contains(seat) ? names[seat] : ""
    }

    var body: some View {
        PairDoublesBackdrop(onTapOutside: onCancel, maxWidth: 384) {
            VStack(spacing: 12) {
                Text(pairText("nine_ball_opening_breaker_title", "首局谁开球？"))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.white)
                HStack(alignment: .top, spacing: 10) {
                    teamColumn(side: 0)
                    teamColumn(side: 1)
                }
                HStack(spacing: 10) {
                    PairDoublesPopupButton(
                        label: pairText("nine_ball_opening_breaker_random", "随机选一人"),
                        id: "pair_breaker_random"
                    ) {
                        selected = pairOpeningBreakerSeats.randomElement() ?? 0
                    }
                    PairDoublesPopupButton(
                        label: pairText("ok", "确定"),
                        primary: true,
                        id: "pair_breaker_confirm"
                    ) {
                        onChoose(selected)
                    }
                }
            }
        }
    }

    private func teamColumn(side: Int) -> some View {
        VStack(spacing: 8) {
            Text(PairDoublesDerive.teamName(side))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(side == 0 ? Color(hex: "FF8989") : Color(hex: "81C5FF"))
            ForEach(PairDoublesDerive.memberSeats(side: side), id: \.self) { seat in
                let isSelected = selected == seat
                Button {
                    selected = seat
                } label: {
                    Text(name(seat))
                        .font(.system(size: 15, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(PairDoublesPalette.card)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(isSelected ? Color(hex: "30CE5C") : Color.clear, lineWidth: 2)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pair_breaker_seat_\(seat)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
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

    private enum Stage { case idle, revealing, drawn }

    var body: some View {
        PairDoublesBackdrop(onTapOutside: stage == .revealing ? {} : onCancel) {
            VStack(spacing: 16) {
                Text(headerTitle)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)

                HStack(spacing: 36) {
                    VStack(spacing: 8) {
                        heading(side: 0)
                        card(red[0], side: 0)
                        card(red[1], side: 0)
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 8) {
                        heading(side: 1)
                        card(blue[0], side: 1)
                        card(blue[1], side: 1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        } actions: {
            HStack(spacing: 10) {
                if stage == .idle {
                    PairDoublesPopupButton(label: pairText("back", "Back"), id: "pair_teams_cancel", action: onCancel)
                    PairDoublesPopupButton(label: pairText("pair_h_draw", "Draw teams"), primary: true, id: "pair_teams_draw") {
                        shuffle()
                    }
                } else {
                    PairDoublesPopupButton(label: pairText("pair_h_redraw", "Redraw"), id: "pair_teams_redraw") {
                        shuffle()
                    }
                    PairDoublesPopupButton(label: pairText("pair_h_confirm_teams", "Confirm teams"), primary: true, id: "pair_teams_confirm") {
                        onConfirm(red, blue)
                    }
                }
            }
        }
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
                .fill(side == 0 ? Color(hex: "FF9690") : Color(hex: "8FC9FF"))
                .frame(width: 10, height: 10)
            Text(PairDoublesDerive.teamName(side))
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(side == 0 ? Color(hex: "FF9690") : Color(hex: "8FC9FF"))
        }
    }

    private func card(_ seat: Int, side: Int) -> some View {
        let name = names.indices.contains(seat) ? names[seat] : ""
        return Text(name)
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(Color.white)
            .lineLimit(1)
            .opacity(stage == .idle || stage == .drawn ? 1 : 0)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(PairDoublesPalette.team(side))
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .accessibilityIdentifier("pair_teams_card_\(seat)")
    }

    private func shuffle() {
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
        red = redPick.reversed()
        blue = bluePick.reversed()
        previousKey = Self.teamKey(picked, other)
        stage = .drawn
    }

    private static func teamKey(_ a: [Int], _ b: [Int]) -> String {
        let ka = a.sorted().map(String.init).joined(separator: "-")
        let kb = b.sorted().map(String.init).joined(separator: "-")
        return [ka, kb].sorted().joined(separator: "|")
    }
}
