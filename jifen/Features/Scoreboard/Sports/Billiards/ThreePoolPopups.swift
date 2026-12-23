import ScoreCore
import SwiftUI

private func poolText(_ key: String, _ fallback: String) -> String {
    NSLocalizedString(key, value: fallback, comment: "")
}

private func poolTextFormat(_ key: String, _ fallback: String, _ args: CVarArg...) -> String {
    threePoolLocalizedFormat(key, fallback, arguments: args)
}

private struct ThreePoolPopupBackdrop<Content: View, Actions: View>: View {
    let onTapOutside: () -> Void
    let maxWidth: CGFloat
    let content: Content
    let actions: Actions

    init(
        onTapOutside: @escaping () -> Void,
        maxWidth: CGFloat = 340,
        @ViewBuilder content: () -> Content,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.onTapOutside = onTapOutside
        self.maxWidth = maxWidth
        self.content = content()
        self.actions = actions()
    }

    var body: some View {
        GeometryReader { proxy in
            let inset: CGFloat = proxy.size.height < 300 ? 8 : 16
            let hasActions = Actions.self != EmptyView.self
            let footerHeight: CGFloat = hasActions ? 46 + inset : 0
            ZStack {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture(perform: onTapOutside)
                VStack(spacing: hasActions ? inset : 0) {
                    AdaptiveSetupDialogScrollView(
                        maxHeight: max(44, proxy.size.height - 2 * inset - footerHeight - 12),
                        bottomClearance: 0
                    ) {
                        content
                    }
                    .scrollDismissesKeyboard(.interactively)
                    actions
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, inset)
                .padding(.horizontal, 16)
                .frame(maxWidth: maxWidth)
                .background(ThreePoolPalette.surface)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.horizontal, 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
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

private struct ThreePoolPopupHeader: View {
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
                    .foregroundStyle(ThreePoolPalette.light)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

private struct ThreePoolSuitBallIcon: View {
    let stripe: Bool
    let diameter: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            if stripe {
                Color.white
                Color(hex: "EBA017").frame(height: diameter * 0.5)
            } else {
                Color(hex: "EBA017")
            }
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))
    }
}

private struct ThreePoolSuitOption: View {
    let title: String
    let stripe: Bool
    let selected: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        Button {
            if !selected { VibrationManager.shared.vibrateSelection() }
            action()
        } label: {
            VStack(spacing: 8) {
                ThreePoolSuitBallIcon(stripe: stripe, diameter: 34)
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(selected ? ThreePoolPalette.green : Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 84)
            .background(selected ? ThreePoolPalette.selectionFill : ThreePoolPalette.inset)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? ThreePoolPalette.green : Color.clear))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ThreePoolSuitChip: View {
    let title: String
    let stripe: Bool
    let selected: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        Button {
            if !selected { VibrationManager.shared.vibrateSelection() }
            action()
        } label: {
            HStack(spacing: 6) {
                ThreePoolSuitBallIcon(stripe: stripe, diameter: 18)
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(selected ? ThreePoolPalette.green : Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(selected ? ThreePoolPalette.selectionFill : ThreePoolPalette.inset)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? ThreePoolPalette.green : Color.clear))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ThreePoolSelectOption: View {
    let title: String
    let selected: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(selected ? ThreePoolPalette.green : Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(selected ? ThreePoolPalette.selectionFill : ThreePoolPalette.inset)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? ThreePoolPalette.green : Color.clear))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Number / respot

struct ThreePoolNumberPopup: View {
    let playerName: String
    let title: String
    let options: [Int]
    let prefix: String
    var multiple: Bool = true
    let onCancel: () -> Void
    let onConfirm: ([Int]) -> Void
    @State private var selected: [Int] = []

    private func toggle(_ value: Int) {
        if !multiple {
            selected = selected.contains(value) ? [] : [value]
            return
        }
        if selected.contains(value) {
            selected.removeAll { $0 == value }
        } else {
            selected.append(value)
        }
    }

    private func confirm() {
        guard !selected.isEmpty else { return }
        onConfirm(selected)
    }

    var body: some View {
        ThreePoolPopupBackdrop(onTapOutside: onCancel, maxWidth: 340) {
            VStack(spacing: 12) {
                VStack(spacing: 2) {
                    Text(playerName)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Color.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                        .multilineTextAlignment(.center)
                    Text(title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(ThreePoolPalette.light)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                HStack(spacing: 6) {
                    ForEach(options, id: \.self) { value in
                        Button { toggle(value) } label: {
                            ThreePoolNumberBall(value: value, diameter: 52, selected: selected.contains(value), prefix: prefix)
                                .allowsHitTesting(false)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("\(prefix)_\(value)")
                        .accessibilityAddTraits(selected.contains(value) ? .isSelected : [])
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                HStack(spacing: 10) {
                    ThreePoolPopupButton(label: poolText("cancel", "取消"), id: "trio_cancel", action: onCancel)
                    ThreePoolPopupButton(label: poolText("confirm", "确认"), primary: true,
                                         enabled: !selected.isEmpty, id: "trio_confirm_pick", action: confirm)
                }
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
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
    @State private var selected: Int?

    var body: some View {
        ThreePoolPopupBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 8) {
                ThreePoolPopupHeader(title: poolText("trio_pick_suit", "选择花色"), onCancel: onCancel)
                Text(playerName)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity)
                Text(hint)
                    .font(.system(size: 14))
                    .foregroundStyle(ThreePoolPalette.light)
                    .multilineTextAlignment(.center)
                HStack(spacing: 8) {
                    ThreePoolSuitOption(title: poolText("trio_solid", "全色"), stripe: false, selected: selected == 0, id: "trio_suit_0") { selected = 0 }
                    ThreePoolSuitOption(title: poolText("trio_stripe", "花色"), stripe: true, selected: selected == 1, id: "trio_suit_1") { selected = 1 }
                }
                ThreePoolWeightedRow(weights: [1, 2], spacing: 10) {
                    ThreePoolPopupButton(label: poolText("cancel", "取消"), id: "trio_suit_cancel", action: onCancel)
                    ThreePoolPopupButton(label: poolText("trio_confirm_pot", "确认进球 +1"), primary: true, enabled: selected != nil, id: "trio_confirm_pot") {
                        if let selected { onPick(selected) }
                    }
                }
            }
        }
    }
}

// MARK: - Foul popup

private struct ThreePoolFoulTypeCard: View {
    let title: String
    let subtitle: String
    let selected: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        Button {
            if !selected { VibrationManager.shared.vibrateSelection() }
            action()
        } label: {
            VStack(spacing: 3) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(selected ? ThreePoolPalette.green : Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(selected ? ThreePoolPalette.green.opacity(0.85) : Color(hex: "8E8E93"))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 70)
            .background(selected ? ThreePoolPalette.selectionFill : ThreePoolPalette.inset)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(selected ? ThreePoolPalette.green : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ThreePoolFoulDeductBar: View {
    let deducted: Int
    let onSelect: (Int) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(poolText("trio_foul_deduct", "扣分"))
                .font(.system(size: 14))
                .foregroundStyle(Color(hex: "AEAEB2"))
                .lineLimit(1)
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                segment(poolText("trio_foul_zero", "不扣分"), selected: deducted == 0, id: "trio_foul_zero") { onSelect(0) }
                segment(poolText("trio_foul_one", "扣 1 分"), selected: deducted == 1, id: "trio_foul_one") { onSelect(1) }
                segment(poolText("trio_foul_two", "扣 2 分"), selected: deducted == 2, id: "trio_foul_two") { onSelect(2) }
            }
            .padding(2)
            .background(ThreePoolPalette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .background(ThreePoolPalette.inset)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func segment(_ title: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button {
            if !selected { VibrationManager.shared.vibrateSelection() }
            action()
        } label: {
            Text(title)
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.white : Color(hex: "AEAEB2"))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 6)
                .frame(height: 28)
                .background(selected ? ThreePoolPalette.green : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(selected ? ThreePoolPalette.green : Color.clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ThreePoolFoulPopup: View {
    let names: [String]
    let active: Int
    let isFive: Bool
    let hint: String
    let initialDeductFoul: Int
    let initialDeductFreeBall: Int
    let onCancel: () -> Void
    let onConfirm: (_ deduct: Int, _ freeSuit: Int?) -> Void

    @State private var freeBall = false
    @State private var suit: Int = -1
    @State private var localDeductFoul: Int
    @State private var localDeductFreeBall: Int

    init(names: [String], active: Int, isFive: Bool, hint: String, initialDeductFoul: Int, initialDeductFreeBall: Int, onCancel: @escaping () -> Void, onConfirm: @escaping (Int, Int?) -> Void) {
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
    private var deducted: Int { freeBall ? localDeductFreeBall : localDeductFoul }

    var body: some View {
        ThreePoolPopupBackdrop(onTapOutside: onCancel) {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(names.indices.contains(active) ? names[active] : "") \(poolText("trio_foul", "犯规"))")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if isFive {
                    ThreePoolFoulDeductBar(deducted: deducted) { selectDeduction($0) }
                        .padding(.top, 12)
                } else {
                    HStack(spacing: 10) {
                        ThreePoolFoulTypeCard(
                            title: poolText("trio_regular_foul", "普通犯规"),
                            subtitle: poolText("trio_foul_regular_desc", "正常换手，无附加条件"),
                            selected: !freeBall,
                            id: "trio_regular_foul"
                        ) {
                            freeBall = false
                        }
                        ThreePoolFoulTypeCard(
                            title: poolText("trio_free_ball", "自由球"),
                            subtitle: poolText("trio_foul_free_desc", "下一位可指定全色 / 花色"),
                            selected: freeBall,
                            id: "trio_free_ball"
                        ) {
                            freeBall = true
                        }
                    }
                    .padding(.top, 12)
                    ThreePoolFoulDeductBar(deducted: deducted) { selectDeduction($0) }
                        .padding(.top, 12)
                }

                HStack(spacing: 6) {
                    Image("ic_snooker_cue")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 16, height: 16)
                        .foregroundStyle(ThreePoolPalette.light)
                    Text(names.indices.contains(nextSeat) ? names[nextSeat] : "")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .minimumScaleFactor(freeBall ? 1 : 0.7)
                        .accessibilityIdentifier("trio_foul_next_player")
                    Text(freeBall ? poolText("trio_pick_suit", "选择花色") : hint)
                        .font(.system(size: 14))
                        .foregroundStyle(ThreePoolPalette.light)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .layoutPriority(freeBall ? 1 : 0)
                }
                .frame(maxWidth: .infinity, alignment: freeBall ? .center : .leading)
                .padding(.top, 12)
                .padding(.horizontal, 2)

                if freeBall {
                    HStack(spacing: 8) {
                        ThreePoolSuitChip(title: poolText("trio_solid", "全色"), stripe: false, selected: suit == 0, id: "trio_free_solid") { suit = 0 }
                        ThreePoolSuitChip(title: poolText("trio_stripe", "花色"), stripe: true, selected: suit == 1, id: "trio_free_stripe") { suit = 1 }
                    }
                    .padding(.top, 8)
                }
            }
        } actions: {
            ThreePoolWeightedRow(weights: [1, 2], spacing: 10) {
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

    private func selectDeduction(_ value: Int) {
        if freeBall {
            localDeductFreeBall = value
        } else {
            localDeductFoul = value
        }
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
    let rack: ThreeRack
    let hint: String
    let onCancel: () -> Void
    let onConfirm: (_ priority: Bool) -> Void

    @State private var preferPriority = true

    private var prioritySelected: Bool {
        rack.canRecordPriorityEight && preferPriority
    }

    private var confirmLabel: String {
        let delta = (prioritySelected ? 2 : 1) + rack.clearanceBonus
        return poolTextFormat("trio_confirm_black", "确认 +%1$d · 本局 %2$d 分",
                              delta, rack.scores[rack.active] + delta)
    }

    var body: some View {
        ThreePoolPopupBackdrop(onTapOutside: onCancel) {
            VStack(spacing: 12) {
                Text(poolText("trio_pot_black", "记录黑八"))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.white)
                Text(playerName)
                    .font(.system(size: 15))
                    .foregroundStyle(ThreePoolPalette.green)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(hint)
                    .font(.system(size: 13))
                    .foregroundStyle(ThreePoolPalette.light)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                HStack(spacing: 10) {
                    eightOption(priority: true)
                    eightOption(priority: false)
                }
                if rack.clearanceBonus > 0 {
                    Text(rack.clearanceKind == "first"
                         ? poolTextFormat("trio_run_out", "一杆清台 +%1$d", rack.clearanceBonus)
                         : poolTextFormat("trio_take_over", "接续清 +%1$d", rack.clearanceBonus))
                        .font(.system(size: 13))
                        .foregroundStyle(ThreePoolPalette.light)
                        .multilineTextAlignment(.center)
                }
            }
        } actions: {
            ThreePoolWeightedRow(weights: [1, 2], spacing: 10) {
                ThreePoolPopupButton(label: poolText("cancel", "取消"), id: "trio_eight_close", action: onCancel)
                ThreePoolPopupButton(label: confirmLabel, primary: true, id: "trio_confirm_black") {
                    onConfirm(prioritySelected)
                }
            }
        }
    }

    private func eightOption(priority: Bool) -> some View {
        let label = priority ? poolText("trio_early", "优先进黑八 +2") : poolText("trio_late", "轮换进黑八 +1")
        // 战绩也使用同一条完整文案，仅在按钮中拆出分数。
        let scoreRange = label.range(of: #"\+\d+$"#, options: .regularExpression)
        let title = scoreRange.map { label[..<$0.lowerBound].trimmingCharacters(in: .whitespaces) } ?? label
        let selected = priority == prioritySelected
        let enabled = !priority || rack.canRecordPriorityEight
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button {
            if !selected { VibrationManager.shared.vibrateSelection() }
            preferPriority = priority
        } label: {
            VStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 15, weight: selected ? .bold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let scoreRange {
                    Text(String(label[scoreRange]))
                        .font(.system(size: 22, weight: .bold).monospacedDigit())
                }
            }
            .foregroundStyle(selected ? ThreePoolPalette.green : Color.white.opacity(0.9))
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 76)
            .background(selected ? ThreePoolPalette.selectionFill : ThreePoolPalette.inset, in: shape)
            .overlay(shape.strokeBorder(selected ? ThreePoolPalette.green : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel(Text(label))
        .accessibilityIdentifier(priority ? "trio_eight_priority" : "trio_eight_rotation")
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
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                        .submitLabel(.done)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .frame(height: 42)
                        .background(ThreePoolPalette.inset)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityIdentifier("trio_name_field_\(seat)")
                    }
                }
            }
        } actions: {
            HStack(spacing: 10) {
                ThreePoolPopupButton(label: poolText("cancel", "取消"), id: "trio_names_cancel", action: onCancel)
                ThreePoolPopupButton(label: poolText("save", "保存"), primary: true, id: "trio_names_save") {
                    onSave(drafts)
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
            VStack(spacing: 14) {
                Text(title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)
                Text(message)
                    .font(.system(size: 14))
                    .foregroundStyle(ThreePoolPalette.light)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 72, alignment: .center)
                HStack(spacing: 10) {
                    ThreePoolPopupButton(label: cancelLabel, id: "trio_confirm_cancel", action: onCancel)
                    ThreePoolPopupButton(label: confirmLabel, primary: true, id: confirmID, action: onConfirm)
                }
            }
        }
    }
}
