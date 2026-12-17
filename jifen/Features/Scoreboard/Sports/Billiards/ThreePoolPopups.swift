import ScoreCore
import SwiftUI

private func poolText(_ key: String, _ fallback: String) -> String {
    NSLocalizedString(key, value: fallback, comment: "")
}

private func poolTextFormat(_ key: String, _ fallback: String, _ args: CVarArg...) -> String {
    String(format: NSLocalizedString(key, value: fallback, comment: ""), arguments: args)
}

private struct ThreePoolPopupBackdrop<Content: View>: View {
    let onTapOutside: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture(perform: onTapOutside)
            content()
                .padding(16)
                .background(ThreePoolPalette.dark)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .frame(maxWidth: 460)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ThreePoolPopupButton: View {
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
                .background(primary ? ThreePoolPalette.green : ThreePoolPalette.inset)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityIdentifier(id)
    }
}

// MARK: - Number / respot

struct ThreePoolNumberPopup: View {
    let title: String
    let options: [Int]
    let prefix: String
    let hint: String
    let onCancel: () -> Void
    let onPick: (Int) -> Void
    @State private var hidden = false

    var body: some View {
        ThreePoolPopupBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 12) {
                HStack {
                    Text(title)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                    Spacer()
                    Button(action: onCancel) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: min(5, max(3, options.count))), spacing: 10) {
                    ForEach(options, id: \.self) { value in
                        Button {
                            onPick(value)
                        } label: {
                            ZStack {
                                ThreePoolNumberBall(value: value, diameter: 44, prefix: prefix)
                                    .allowsHitTesting(false)
                                if hidden {
                                    Circle()
                                        .fill(Color(hex: "1D1D20"))
                                        .frame(width: 43, height: 43)
                                    Text("?")
                                        .font(.system(size: 20, weight: .bold))
                                        .foregroundStyle(Color.white)
                                }
                            }
                            .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("\(prefix)_\(value)")
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        hidden.toggle()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: hidden ? "eye.slash" : "eye")
                            Text(poolText("rotation_hide_numbers", "隐藏号码"))
                        }
                        .font(.system(size: 13))
                        .foregroundStyle(ThreePoolPalette.light)
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(ThreePoolPalette.inset)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Text(hint)
                        .font(.system(size: 12))
                        .foregroundStyle(ThreePoolPalette.light)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(2)
                }

                ThreePoolPopupButton(label: poolText("cancel", "取消"), action: onCancel)
            }
        }
    }
}

// MARK: - Group allocation

struct ThreePoolGroupPopup: View {
    let options: [Int]
    let onCancel: () -> Void
    let onPick: (Int) -> Void

    var body: some View {
        ThreePoolPopupBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 12) {
                HStack {
                    Text(poolText("trio_band", "选择首颗进球"))
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Color.white)
                    Spacer()
                    Button(action: onCancel) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)
                }
                HStack(spacing: 10) {
                    ForEach(options, id: \.self) { group in
                        Button {
                            onPick(group)
                        } label: {
                            Text(ThreePoolPalette.bands.indices.contains(group) ? ThreePoolPalette.bands[group] : "\(group)")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(Color.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(ThreePoolPalette.inset)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("trio_group_\(group)")
                    }
                }
                ThreePoolPopupButton(label: poolText("cancel", "取消"), action: onCancel)
            }
        }
    }
}

// MARK: - Suit choice

struct ThreePoolSuitPopup: View {
    let playerName: String
    let hint: String
    let onCancel: () -> Void
    let onPick: (Int) -> Void

    var body: some View {
        ThreePoolPopupBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 12) {
                HStack {
                    Text(poolFormatPlayer(poolText("trio_pick_suit", "选择花色"), playerName))
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Color.white)
                    Spacer()
                    Button(action: onCancel) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)
                }
                Text(hint)
                    .font(.system(size: 13))
                    .foregroundStyle(ThreePoolPalette.light)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 12) {
                    suitButton(group: 0, label: poolText("trio_solid", "全色"))
                    suitButton(group: 1, label: poolText("trio_stripe", "花色"))
                }
                ThreePoolPopupButton(label: poolText("cancel", "取消"), action: onCancel)
            }
        }
    }

    private func poolFormatPlayer(_ title: String, _ name: String) -> String {
        name.isEmpty ? title : "\(name) · \(title)"
    }

    private func suitButton(group: Int, label: String) -> some View {
        Button {
            onPick(group)
        } label: {
            VStack(spacing: 10) {
                ZStack {
                    if group == 1 {
                        VStack(spacing: 0) {
                            Color(hex: "EBA017").frame(height: 22)
                            Color.white
                        }
                    } else {
                        Color(hex: "EBA017")
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1))
                Text(label)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.white)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(ThreePoolPalette.inset)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("trio_suit_\(group)")
    }
}

// MARK: - Foul popup

struct ThreePoolFoulPopup: View {
    let names: [String]
    let active: Int
    let isFive: Bool
    let hint: String
    let initialDeductFoul: Bool
    let initialDeductFreeBall: Bool
    let onCancel: () -> Void
    let onConfirm: (_ deduct: Bool, _ freeSuit: Int?) -> Void

    @State private var freeBall = false
    @State private var suit: Int = -1
    @State private var localDeductFoul: Bool
    @State private var localDeductFreeBall: Bool

    init(names: [String], active: Int, isFive: Bool, hint: String, initialDeductFoul: Bool, initialDeductFreeBall: Bool, onCancel: @escaping () -> Void, onConfirm: @escaping (Bool, Int?) -> Void) {
        self.names = names
        self.active = active
        self.isFive = isFive
        self.hint = hint
        self.initialDeductFoul = initialDeductFoul
        self.initialDeductFreeBall = initialDeductFreeBall
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        _localDeductFoul = State(initialValue: initialDeductFoul)
        _localDeductFreeBall = State(initialValue: initialDeductFreeBall)
    }

    private var nextSeat: Int { (active + 1) % 3 }
    private var deducted: Bool { freeBall ? localDeductFreeBall : localDeductFoul }

    var body: some View {
        ThreePoolPopupBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 10) {
                Text(poolTextFormat("trio_foul_title", "%1$s 犯规", names.indices.contains(active) ? names[active] : ""))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if isFive {
                    HStack(spacing: 8) {
                        optionButton(poolText("trio_foul_zero", "不扣分"), selected: !deducted, id: "trio_foul_zero") {
                            if freeBall { localDeductFreeBall = false } else { localDeductFoul = false }
                        }
                        optionButton(poolText("trio_foul_one", "扣 1 分"), selected: deducted, id: "trio_foul_one") {
                            if freeBall { localDeductFreeBall = true } else { localDeductFoul = true }
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        optionButton(poolText("trio_regular_foul", "普通犯规"), selected: !freeBall, id: "trio_regular_foul") {
                            freeBall = false
                        }
                        optionButton(poolText("trio_free_ball", "自由球"), selected: freeBall, id: "trio_free_ball") {
                            freeBall = true
                        }
                    }
                    HStack(spacing: 8) {
                        optionButton(poolText("trio_foul_zero", "不扣分"), selected: !deducted, id: "trio_foul_zero") {
                            if freeBall { localDeductFreeBall = false } else { localDeductFoul = false }
                        }
                        optionButton(poolText("trio_foul_one", "扣 1 分"), selected: deducted, id: "trio_foul_one") {
                            if freeBall { localDeductFreeBall = true } else { localDeductFoul = true }
                        }
                    }
                }

                HStack(spacing: 8) {
                    Circle().fill(ThreePoolPalette.seatDot(nextSeat)).frame(width: 9, height: 9)
                    Text(names.indices.contains(nextSeat) ? names[nextSeat] : "")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if freeBall {
                        Text(poolText("trio_pick_suit", "选择花色"))
                            .font(.system(size: 13))
                            .foregroundStyle(ThreePoolPalette.light)
                        optionButton(poolText("trio_solid", "全色"), selected: suit == 0, id: "trio_free_solid") { suit = 0 }
                        optionButton(poolText("trio_stripe", "花色"), selected: suit == 1, id: "trio_free_stripe") { suit = 1 }
                    } else {
                        Text(hint)
                            .font(.system(size: 14))
                            .foregroundStyle(ThreePoolPalette.light)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(minHeight: 44)

                HStack(spacing: 10) {
                    ThreePoolPopupButton(label: poolText("cancel", "取消"), id: "trio_foul_cancel", action: onCancel)
                    ThreePoolPopupButton(
                        label: poolText("trio_confirm_foul", "确认换手"),
                        primary: true,
                        enabled: !freeBall || suit >= 0,
                        id: "trio_confirm_foul"
                    ) {
                        if !freeBall || suit >= 0 {
                            onConfirm(deducted, freeBall ? suit : nil)
                        }
                    }
                }
            }
        }
    }

    private func optionButton(_ title: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: selected ? .bold : .regular))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .padding(.horizontal, 4)
                .background(selected ? ThreePoolPalette.green : ThreePoolPalette.inset)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

// MARK: - Confirm eight

struct ThreePoolConfirmEightPopup: View {
    let playerName: String
    let message: String
    let onCancel: () -> Void
    let onProceed: () -> Void

    var body: some View {
        ThreePoolPopupBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 14) {
                Text(poolText("trio_pot_black", "记录黑八"))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.white)
                Text(playerName)
                    .font(.system(size: 15))
                    .foregroundStyle(ThreePoolPalette.green)
                Text(message)
                    .font(.system(size: 14))
                    .foregroundStyle(ThreePoolPalette.light)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    ThreePoolPopupButton(label: poolText("cancel", "取消"), id: "trio_eight_cancel", action: onCancel)
                    ThreePoolPopupButton(label: poolText("trio_eight_proceed", "继续"), primary: true, id: "trio_eight_proceed", action: onProceed)
                }
            }
        }
    }
}

// MARK: - Black eight choice

struct ThreePoolEightPopup: View {
    let playerName: String
    let canPriority: Bool
    let hint: String
    let onCancel: () -> Void
    let onPick: (_ priority: Bool) -> Void

    var body: some View {
        ThreePoolPopupBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 12) {
                Text(poolText("trio_pot_black", "记录黑八"))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.white)
                Text(playerName)
                    .font(.system(size: 15))
                    .foregroundStyle(ThreePoolPalette.green)
                Text(hint)
                    .font(.system(size: 13))
                    .foregroundStyle(ThreePoolPalette.light)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 10) {
                    ThreePoolPopupButton(
                        label: poolText("trio_early", "优先进黑八 +2"),
                        primary: true,
                        enabled: canPriority,
                        id: "trio_eight_priority"
                    ) {
                        onPick(true)
                    }
                    ThreePoolPopupButton(
                        label: poolText("trio_late", "轮换进黑八 +1"),
                        primary: !canPriority,
                        id: "trio_eight_rotation"
                    ) {
                        onPick(false)
                    }
                }
                ThreePoolPopupButton(label: poolText("cancel", "取消"), id: "trio_eight_close", action: onCancel)
            }
        }
    }
}

// MARK: - Transfer turn

struct ThreePoolTransferPopup: View {
    let names: [String]
    let active: Int
    let onCancel: () -> Void
    let onPick: (Int) -> Void

    var body: some View {
        ThreePoolPopupBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 10) {
                Text(poolText("trio_transfer", "更正击球人"))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(0..<3, id: \.self) { seat in
                    Button {
                        onPick(seat)
                    } label: {
                        HStack(spacing: 8) {
                            Circle().fill(ThreePoolPalette.seatDot(seat)).frame(width: 9, height: 9)
                            Text(names.indices.contains(seat) ? names[seat] : "")
                                .font(.system(size: 16))
                                .foregroundStyle(seat == active ? ThreePoolPalette.light.opacity(0.45) : Color.white)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer()
                            if seat == active {
                                Text(poolText("trio_transfer", "更正击球人"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(ThreePoolPalette.light)
                            }
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 46)
                        .background(ThreePoolPalette.inset)
                        .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(seat == active)
                    .accessibilityIdentifier("trio_transfer_\(seat)")
                }
                ThreePoolPopupButton(label: poolText("cancel", "取消"), id: "trio_transfer_cancel", action: onCancel)
            }
        }
    }
}

// MARK: - Edit names

struct ThreePoolEditNamesPopup: View {
    let names: [String]
    let onCancel: () -> Void
    let onSave: ([String]) -> Void

    @State private var drafts: [String]

    init(names: [String], onCancel: @escaping () -> Void, onSave: @escaping ([String]) -> Void) {
        self.names = names
        self.onCancel = onCancel
        self.onSave = onSave
        _drafts = State(initialValue: Array(names.prefix(3)))
    }

    var body: some View {
        ThreePoolPopupBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 10) {
                HStack {
                    Text(poolText("rotation_edit", "修改名称"))
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Color.white)
                    Spacer()
                    Button(action: onCancel) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)
                }
                ForEach(0..<3, id: \.self) { seat in
                    HStack(spacing: 8) {
                        Circle().fill(ThreePoolPalette.seatDot(seat)).frame(width: 9, height: 9)
                        TextField(
                            "",
                            text: bindingForSeat(seat),
                            prompt: Text(poolTextFormat("trio_player_n", "玩家 %1$d", seat + 1)).foregroundStyle(ThreePoolPalette.light.opacity(0.6))
                        )
                        .font(.system(size: 15))
                        .foregroundStyle(Color.white)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .frame(height: 42)
                        .background(ThreePoolPalette.inset)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityIdentifier("trio_name_field_\(seat)")
                    }
                }
                HStack(spacing: 10) {
                    ThreePoolPopupButton(label: poolText("cancel", "取消"), id: "trio_names_cancel", action: onCancel)
                    ThreePoolPopupButton(label: poolText("save", "保存"), primary: true, id: "trio_names_save") {
                        onSave(drafts)
                    }
                }
            }
        }
    }

    private func bindingForSeat(_ seat: Int) -> Binding<String> {
        Binding(
            get: { drafts.indices.contains(seat) ? drafts[seat] : "" },
            set: { value in
                while drafts.count < 3 { drafts.append("") }
                drafts[seat] = value
            }
        )
    }
}

// MARK: - Confirm end / generic confirm

struct ThreePoolConfirmPopup: View {
    let title: String
    let message: String
    let confirmLabel: String
    let cancelLabel: String
    var confirmID: String = "trio_confirm_ok"
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        ThreePoolPopupBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 12) {
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)
                Text(message)
                    .font(.system(size: 14))
                    .foregroundStyle(ThreePoolPalette.light)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    ThreePoolPopupButton(label: cancelLabel, id: "trio_confirm_cancel", action: onCancel)
                    ThreePoolPopupButton(label: confirmLabel, primary: true, id: confirmID, action: onConfirm)
                }
            }
        }
    }
}