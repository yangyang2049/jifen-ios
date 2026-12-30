import ScoreCore
import SwiftUI

/// Persists named custom penalties per rule family, mirroring HarmonyOS
/// `NinePenaltyStore` (`folkPenalties` / `classicPenalties`).
final class NineBallPenaltyPresetStore {
    static let shared = NineBallPenaltyPresetStore()
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func key(classic: Bool) -> String {
        classic ? "nineBallClassicPenalties" : "nineBallFolkPenalties"
    }

    func load(classic: Bool) -> [NineBallPenaltyItem] {
        guard let data = defaults.data(forKey: key(classic: classic)),
              let items = try? JSONDecoder().decode([NineBallPenaltyItem].self, from: data) else { return [] }
        return items.filter(\.isValid)
    }

    @discardableResult
    func save(_ items: [NineBallPenaltyItem], classic: Bool) -> Bool {
        let valid = items.filter(\.isValid)
        guard let data = try? JSONEncoder().encode(valid) else { return false }
        defaults.set(data, forKey: key(classic: classic))
        return true
    }
}

/// Shared copy and naming rules for the nine-ball penalty panel and settings.
enum NineBallPenaltyStrings {
    static var title: String { nineBallText("nine_ball_penalty_title", "Penalty") }
    static var enable: String { nineBallText("nine_ball_penalty_enable", "Enable penalties") }
    static var enabled: String { nineBallText("nine_ball_penalty_enabled", "On") }
    static var disabled: String { nineBallText("nine_ball_penalty_disabled", "Off") }
    static var gold: String { nineBallText("npen_black_gold", "Black Gold") }
    static var black: String { nineBallText("nine_ball_penalty_black", "Black Gold 9") }
    static var normal: String { nineBallText("nine_ball_penalty_normal", "Regular foul") }
    static var custom: String { nineBallText("nine_ball_penalty_custom", "Custom") }
    static var confirm: String { nineBallText("nine_ball_penalty_confirm", "Confirm penalty") }
    static var customEmpty: String { nineBallText("nine_ball_penalty_custom_empty", "No custom penalties") }
    static var namePlaceholder: String { nineBallText("nine_ball_penalty_name_placeholder", "Name (optional, saved on confirmation)") }
    static var updateHint: String { nineBallText("nine_ball_penalty_update", "Updates existing preset") }
    static var invalid: String { nineBallText("nine_ball_penalty_invalid", "Check the name and points (1–99)") }
    static var failed: String { nineBallText("nine_ball_penalty_failed", "Could not save preset") }
    static var fixed: String { nineBallText("nine_ball_penalty_fixed", "Custom points") }
    static var each: String { nineBallText("nine_ball_penalty_each", "Others each") }
    static var score: String { nineBallText("nine_ball_penalty_score", "Points") }
    static var breakHint: String { nineBallText("nine_ball_penalty_break", "Apply one penalty for a foul when pocketing 9 on the break.") }
    static var remove: String { nineBallText("nine_ball_penalty_remove", "Remove preset") }
    static var spot: String { nineBallText("nine_ball_penalty_spot", "Respot 9") }
    static var manage: String { nineBallText("nine_ball_penalty_manage", "Manage") }

    static func keep(_ name: String) -> String {
        String.localizedStringWithFormat(nineBallText("nine_ball_penalty_keep", "%1$@ continues"), name)
    }

    static func followSource(_ source: String) -> String {
        String.localizedStringWithFormat(nineBallText("nine_ball_penalty_follow", "Same as %@"), source)
    }

    static func receiverTitle(_ receiver: NineBallPenaltyReceiver) -> String {
        switch receiver {
        case .next: nineBallText("nine_ball_penalty_next", "Next")
        case .prev: nineBallText("nine_ball_penalty_prev", "Previous")
        case .opposite: nineBallText("nine_ball_penalty_opposite", "Opposite")
        case .all: nineBallText("nine_ball_penalty_all", "Each opponent")
        }
    }

    static var reservedNames: [String] { [black, gold, normal, custom, title] }

    static func canSaveNamedCustom(_ item: NineBallPenaltyItem, existing: [NineBallPenaltyItem], editing: Int?) -> Bool {
        let trimmed = item.trimmedName
        guard item.isValid, !reservedNames.contains(trimmed) else { return false }
        return !existing.enumerated().contains { index, other in index != editing && other.name == trimmed }
    }
}

struct NineBallPenaltySettingRow: View {
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: Theme.sm) {
                Text(NineBallPenaltyStrings.title)
                    .setupFieldLabel()
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(SetupTokens.smallNote).foregroundStyle(Theme.textSecondary)
            }
            .frame(minHeight: SetupDialogFieldMetrics.numberSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("nine_ball_penalty_manage")
    }
}

struct NineBallPenaltySettingsDialog: View {
    var classic: Bool
    var playerCount: Int
    var goldenNine: Int
    var normalWin: Int
    var rules: NineBallPenaltyRules
    var onSave: (NineBallPenaltyRules) -> Void
    var onCancel: () -> Void

    @State private var draftRules: NineBallPenaltyRules
    @State private var draftItems: [NineBallPenaltyItem]
    @State private var editing = -2
    @State private var name = ""
    @State private var amountText = "1"
    @State private var recipient: NineBallPenaltyReceiver = .next
    @State private var blackText: String?
    @State private var error = false
    @State private var saveFailed = false

    init(
        classic: Bool,
        playerCount: Int,
        goldenNine: Int,
        normalWin: Int,
        rules: NineBallPenaltyRules,
        onSave: @escaping (NineBallPenaltyRules) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.classic = classic
        self.playerCount = playerCount
        self.goldenNine = goldenNine
        self.normalWin = normalWin
        self.rules = rules
        self.onSave = onSave
        self.onCancel = onCancel
        _draftRules = State(initialValue: rules.normalized)
        _draftItems = State(initialValue: NineBallPenaltyPresetStore.shared.load(classic: classic))
    }

    private func receivers(black: Bool) -> [NineBallPenaltyReceiver] {
        if classic || playerCount <= 2 { return [.next] }
        return playerCount == 4 ? [.next, .prev, .opposite, .all] : [.next, .prev, .all]
    }

    private var blackAmount: Int { draftRules.blackAmount(goldenNine: goldenNine, normalWin: normalWin) }

    private func update(_ patch: (inout NineBallPenaltyRules) -> Void) {
        var next = draftRules
        patch(&next)
        draftRules = next.normalized
    }

    private var goldSettings: some View {
        let points = draftRules.goldAmount(normalWin: normalWin)
        let follow = NineBallPenaltyStrings.followSource(NineBallPointField.normalWin.title)
        return VStack(alignment: .leading, spacing: Theme.sm) {
            Toggle(NineBallPenaltyStrings.gold, isOn: $draftRules.blackGold)
                .setupFieldLabel()
                .tint(Theme.primary)
                .trailingSwitchClearance()
                .accessibilityIdentifier("nine_ball_penalty_gold_toggle")
            if draftRules.blackGold {
                HStack {
                    Menu(draftRules.blackGoldLink == .fixed ? NineBallPenaltyStrings.fixed : follow) {
                        Button(follow) { draftRules.blackGoldLink = .win }
                        Button(NineBallPenaltyStrings.fixed) {
                            draftRules.blackGoldValue = points
                            draftRules.blackGoldLink = .fixed
                        }
                    }.font(SetupTokens.detail).foregroundStyle(Theme.accentForeground)
                    Spacer()
                    Stepper(String(points), value: Binding(get: { points }, set: { value in
                        draftRules.blackGoldLink = .fixed
                        draftRules.blackGoldValue = value
                    }), in: 1...99).fixedSize()
                }
                if playerCount > 2 {
                    receiverRow(black: true, selection: draftRules.shotReceiver(gold: true, count: playerCount), gold: true) {
                        draftRules.blackGoldReceiver = $0
                    }
                }
            }
        }
    }

    private func sourcePicker() -> some View {
        Menu {
            Button(NineBallPenaltyStrings.followSource(NineBallPointField.goldenNine.title)) {
                blackText = nil
                update { $0.link = .nine }
            }
            Button(NineBallPenaltyStrings.followSource(NineBallPointField.normalWin.title)) {
                blackText = nil
                update { $0.link = .win }
            }
            Button(NineBallPenaltyStrings.fixed) {
                let value = blackAmount
                blackText = nil
                update { $0.link = .fixed; $0.value = value }
            }
        } label: {
            HStack(spacing: Theme.xs) {
                Text(sourceLabel).font(SetupTokens.detail).foregroundStyle(Theme.accentForeground).lineLimit(1)
                Image(systemName: "chevron.down").font(SetupTokens.micro).foregroundStyle(Theme.accentForeground)
            }
            .padding(.horizontal, SetupTokens.controlInset).frame(minHeight: SetupTokens.inlineControl)
            .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: SetupTokens.choiceRadius, style: .continuous))
        }
        .accessibilityIdentifier("nine_ball_penalty_link")
    }

    private var sourceLabel: String {
        switch draftRules.link {
        case .nine: NineBallPenaltyStrings.followSource(NineBallPointField.goldenNine.title)
        case .win: NineBallPenaltyStrings.followSource(NineBallPointField.normalWin.title)
        case .fixed: NineBallPenaltyStrings.fixed
        }
    }

    private func stepper(_ value: Int, black: Bool) -> some View {
        HStack(spacing: 0) {
            Button {
                setPoints(black: black, value - 1)
            } label: {
                Image(systemName: "minus").frame(width: SetupTokens.compactControl, height: SetupTokens.inlineControl).foregroundStyle(Theme.textPrimary)
            }.accessibilityLabel("−")
            TextField("", text: Binding(
                get: { black ? (blackText ?? String(blackAmount)) : amountText },
                set: { text in
                    let digits = String(text.filter(\.isNumber).prefix(2))
                    if black {
                        blackText = digits
                        if let n = Int(digits), (1...99).contains(n) {
                            update { $0.link = .fixed; $0.value = n }
                        }
                    } else {
                        amountText = digits
                    }
                }
            ))
            .keyboardType(.numberPad).multilineTextAlignment(.center).monospacedDigit()
            .frame(width: SetupTokens.inlineControl, height: SetupTokens.inlineControl).foregroundStyle(Theme.textPrimary)
            .onChange(of: blackText) { _, _ in }
            .accessibilityIdentifier(black ? "nine_ball_penalty_black_amount" : "nine_ball_penalty_custom_amount")
            Button {
                setPoints(black: black, (black ? blackAmount : Int(amountText) ?? 1) + 1)
            } label: {
                Image(systemName: "plus").frame(width: SetupTokens.compactControl, height: SetupTokens.inlineControl).foregroundStyle(Theme.textPrimary)
            }.accessibilityLabel("+")
        }
        .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: SetupTokens.choiceRadius, style: .continuous))
    }

    private func setPoints(black: Bool, _ input: Int) {
        let value = min(99, max(1, input))
        if black {
            if blackText != nil { blackText = String(value) }
            update { $0.link = .fixed; $0.value = value }
        } else {
            amountText = String(value)
        }
    }

    private func receiverRow(black: Bool, selection: NineBallPenaltyReceiver, gold: Bool = false, set: @escaping (NineBallPenaltyReceiver) -> Void) -> some View {
        HStack(spacing: SetupTokens.small) {
            ForEach(receivers(black: black), id: \.self) { option in
                let selected = selection == option
                let shape = RoundedRectangle(cornerRadius: SetupTokens.choiceRadius, style: .continuous)
                Button {
                    set(option)
                } label: {
                    Text(NineBallPenaltyStrings.receiverTitle(option))
                        .setupChoiceText(selected: selected)
                        .lineLimit(1).minimumScaleFactor(SetupTokens.compactFit)
                        .frame(maxWidth: .infinity, minHeight: SetupTokens.compactControl)
                        .padding(.horizontal, Theme.xs)
                        .background(selected ? Theme.primary : Theme.dialogControlBackground, in: shape)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("nine_ball_penalty_\(gold ? "gold" : black ? "black" : "custom")_to_\(option.rawValue)")
            }
        }
    }

    private func startAdd() {
        error = false; saveFailed = false; blackText = nil
        if editing == -1 { editing = -2; return }
        editing = -1; name = ""; amountText = "1"; recipient = .next
    }

    private func startEdit(_ index: Int) {
        error = false; saveFailed = false; blackText = nil
        editing = editing == index ? -2 : index
        if editing >= 0, draftItems.indices.contains(editing) {
            let item = draftItems[editing]
            name = item.name; amountText = String(item.amount); recipient = item.receiver
        }
    }

    private func applyCustomDraft() -> Bool {
        let amount = min(99, max(1, Int(amountText) ?? 0))
        let target: NineBallPenaltyReceiver = classic || playerCount <= 2 ? .next : recipient
        let item = NineBallPenaltyItem(name: name.trimmingCharacters(in: .whitespacesAndNewlines), amount: amount, receiver: target)
        guard NineBallPenaltyStrings.canSaveNamedCustom(item, existing: draftItems, editing: editing >= 0 ? editing : nil) else {
            error = true
            return false
        }
        error = false
        draftItems = NineBallPenaltyItem.upsert(draftItems, item, at: editing >= 0 ? editing : -1)
        editing = -2
        return true
    }

    private func removeCustomDraft() {
        guard editing >= 0, draftItems.indices.contains(editing) else { editing = -2; return }
        draftItems.remove(at: editing)
        editing = -2; error = false
    }

    private func handleSave() {
        if editing >= 0 || (editing == -1 && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
            guard applyCustomDraft() else { return }
        }
        guard NineBallPenaltyPresetStore.shared.save(draftItems, classic: classic) else {
            saveFailed = true
            return
        }
        onSave(draftRules.normalized)
    }

    var body: some View {
        VStack(spacing: Theme.spacing) {
            SetupDialogSecondaryTitle(title: NineBallPenaltyStrings.title)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: SetupTokens.controlInset) {
                    HStack {
                        Text(NineBallPenaltyStrings.black).setupFieldLabel()
                        Spacer()
                        Toggle("", isOn: Binding(get: { draftRules.black }, set: { value in
                            blackText = nil
                            update { $0.black = value }
                        })).labelsHidden().tint(Theme.primary).fixedSize()
                            .accessibilityIdentifier("nine_ball_penalty_black_toggle")
                    }.frame(minHeight: SetupDialogFieldMetrics.choiceHeight).trailingSwitchClearance()
                    if draftRules.black {
                        Text(NineBallPenaltyStrings.breakHint)
                            .font(SetupTokens.caption).foregroundStyle(Theme.textSecondary)
                        HStack(spacing: Theme.sm) {
                            sourcePicker()
                            Spacer()
                            stepper(blackAmount, black: true)
                        }
                        if receivers(black: true).count > 1 {
                            receiverRow(black: true, selection: draftRules.receiver) { value in
                                update { $0.receiver = value }
                            }
                        }
                    }
                    if !classic {
                        Divider()
                        goldSettings
                    }
                    Divider()
                    HStack(spacing: Theme.sm) {
                        Text(NineBallPenaltyStrings.custom).font(SetupTokens.rowTitle).foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Button {
                            startAdd()
                        } label: {
                            HStack(spacing: Theme.xs) {
                                Image(systemName: "plus").font(SetupTokens.smallNote)
                                Text(NSLocalizedString("common_names_add", value: "添加", comment: "")).font(SetupTokens.caption)
                            }
                            .foregroundStyle(Theme.textOnPrimary)
                            .padding(.horizontal, SetupTokens.controlInset).frame(minHeight: SetupTokens.accessory)
                            .background(Theme.primary, in: Capsule())
                        }.buttonStyle(.plain).accessibilityIdentifier("nine_ball_penalty_custom_add")
                    }
                    if editing == -1 { customEditor(isNew: true) }
                    if draftItems.isEmpty && editing != -1 {
                        Text(NineBallPenaltyStrings.customEmpty).font(SetupTokens.caption).foregroundStyle(Theme.textSecondary)
                    }
                    ForEach(Array(draftItems.enumerated()), id: \.element.id) { index, item in
                        Button {
                            startEdit(index)
                        } label: {
                            HStack {
                                Text(item.name).font(SetupTokens.label).foregroundStyle(Theme.textPrimary).lineLimit(1)
                                Spacer()
                                if !classic && playerCount > 2 {
                                    Text(NineBallPenaltyStrings.receiverTitle(item.receiver))
                                        .font(SetupTokens.caption).foregroundStyle(Theme.textSecondary)
                                }
                                Text(String(item.amount)).font(SetupTokens.selectedChoice)
                                    .foregroundStyle(Theme.accentForeground)
                                Image(systemName: editing == index ? "chevron.up" : "chevron.down")
                                    .font(SetupTokens.micro).foregroundStyle(Theme.accentForeground)
                            }
                            .frame(minHeight: SetupDialogFieldMetrics.choiceHeight).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if editing == index { customEditor(isNew: false) }
                    }
                }
            }.frame(maxHeight: SetupTokens.scrollLimit)
            if error {
                Text(NineBallPenaltyStrings.invalid).font(SetupTokens.caption).foregroundStyle(Theme.destructiveText)
            }
            if saveFailed {
                Text(NineBallPenaltyStrings.failed).font(SetupTokens.caption).foregroundStyle(Theme.destructiveText)
            }
            HStack(spacing: Theme.spacing) {
                Button(action: onCancel) {
                    Text(NSLocalizedString("cancel", comment: ""))
                        .font(SetupDialogActionMetrics.cancelFont).foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: SetupDialogActionMetrics.height)
                        .background(Theme.dialogControlBackground, in: Capsule())
                }.buttonStyle(.plain)
                Button(action: handleSave) {
                    Text(NSLocalizedString("save", comment: ""))
                        .font(SetupDialogActionMetrics.confirmFont).foregroundStyle(Theme.textOnPrimary)
                        .frame(maxWidth: .infinity, minHeight: SetupDialogActionMetrics.height)
                        .background(Theme.primary, in: Capsule())
                }.buttonStyle(.plain).accessibilityIdentifier("nine_ball_penalty_dialog_save")
            }
        }
        .padding(.horizontal, SetupTokens.blockGap).padding(.bottom, SetupTokens.largeInset)
        .background(Theme.homeDialogBackground.ignoresSafeArea())
        .compactSetupSheet(height: SetupTokens.rosterSheetHeight)
    }

    private func customEditor(isNew: Bool) -> some View {
        VStack(alignment: .leading, spacing: SetupTokens.controlInset) {
            TextField(NineBallPenaltyStrings.namePlaceholder, text: Binding(get: { name }, set: { value in
                name = String(value.prefix(NineBallPenaltyItem.maximumNameLength))
            }))
            .font(SetupTokens.label).foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, Theme.spacing).frame(minHeight: SetupDialogFieldMetrics.choiceHeight)
            .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: SetupTokens.choiceRadius))
            .accessibilityIdentifier("nine_ball_penalty_name")
            if draftItems.contains(where: { $0.name == name.trimmingCharacters(in: .whitespacesAndNewlines) }) {
                Text(NineBallPenaltyStrings.updateHint).font(SetupTokens.caption).foregroundStyle(Theme.textSecondary)
            }
            HStack {
                Spacer()
                stepper(min(99, max(1, Int(amountText) ?? 1)), black: false)
            }
            if receivers(black: false).count > 1 {
                receiverRow(black: false, selection: recipient) { recipient = $0 }
            }
            if error {
                Text(NineBallPenaltyStrings.invalid).font(SetupTokens.caption).foregroundStyle(Theme.destructiveText)
            }
            HStack(spacing: Theme.sm) {
                if isNew {
                    Button(NSLocalizedString("cancel", comment: "")) {
                        editing = -2; error = false
                    }.font(SetupDialogActionMetrics.cancelFont).foregroundStyle(Theme.textPrimary).buttonStyle(.plain)
                } else {
                    Button(NineBallPenaltyStrings.remove) { removeCustomDraft() }
                        .font(SetupDialogActionMetrics.cancelFont).foregroundStyle(Theme.destructiveText).buttonStyle(.plain)
                }
                Spacer()
                Button(NSLocalizedString("confirm", comment: "")) {
                    _ = applyCustomDraft()
                }
                .font(SetupDialogActionMetrics.confirmFont).foregroundStyle(Theme.textOnPrimary)
                .padding(.horizontal, SetupTokens.fieldInset).frame(minHeight: SetupDialogActionMetrics.height)
                .background(Theme.primary, in: Capsule()).buttonStyle(.plain)
                .accessibilityIdentifier("nine_ball_penalty_custom_confirm")
            }
        }
        .padding(SetupTokens.controlInset)
        .background(SetupTokens.softSurface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
    }
}
