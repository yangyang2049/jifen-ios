import SwiftUI

/// 斗牛开局设置：玩法（1V1 / 车轮战）、人数、球员名、目标分与分制。
/// 数据全部写回 SportsSetupDraft，由 makeResult(.douniu) 归一化后下发。
struct DouniuSetupSection: View {
    @Binding var draft: SportsSetupDraft
    @FocusState private var targetFocused: Bool

    private var mode: DouniuMode { DouniuRules.normalizeMode(draft.douniuMode) }
    private var playerCount: Int { mode == .wheel ? draft.douniuWheelPlayerCount : 2 }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            modeSection
            if mode == .wheel {
                playerCountSection
            }
            namesSection
            targetSection
            scoringSection
            Text(ruleSummary)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 玩法模式

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(NSLocalizedString("douniu_rule_title", value: "玩法", comment: "Douniu mode section title"))
                .settingsLabelStyle()
            HStack(spacing: 0) {
                modeButton(.duel, title: NSLocalizedString("douniu_mode_duel", value: "1V1", comment: "Douniu duel mode"))
                modeButton(.wheel, title: NSLocalizedString("douniu_mode_wheel", value: "车轮战", comment: "Douniu winner-stays mode"))
            }
            .background(Theme.dialogControlBackground)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func modeButton(_ value: DouniuMode, title: String) -> some View {
        let selected = mode == value
        return Button {
            selectMode(value)
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(selected ? Color.white : Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(selected ? Theme.primary : Color.clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("douniu_setup_mode_\(value.rawValue)")
    }

    private func selectMode(_ value: DouniuMode) {
        guard mode != value else { return }
        draft.douniuMode = value.rawValue
        if value == .duel {
            draft.douniuWheelPlayerCount = 3
        }
        let target = DouniuRules.normalizeTarget(
            mode: value,
            raw: Int(draft.douniuCustomTargetText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? draft.douniuTarget
        )
        draft.douniuTarget = target
        if DouniuRules.targetPresets(mode: value).contains(target) {
            draft.douniuCustomTargetText = ""
        }
    }

    // MARK: - 车轮战人数

    private var playerCountSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(NSLocalizedString("douniu_player_count", value: "参赛人数", comment: "Douniu wheel player count title"))
                .settingsLabelStyle()
            HStack(spacing: 8) {
                countButton(3, title: NSLocalizedString("douniu_players_3", value: "3 人", comment: "Three players"))
                countButton(4, title: NSLocalizedString("douniu_players_4", value: "4 人", comment: "Four players"))
            }
        }
    }

    private func countButton(_ count: Int, title: String) -> some View {
        let selected = playerCount == count
        return Button {
            draft.douniuMode = DouniuMode.wheel.rawValue
            draft.douniuWheelPlayerCount = count
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(selected ? Color.white : Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(selected ? Theme.primary : Theme.dialogControlBackground)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("douniu_setup_count_\(count)")
    }

    // MARK: - 球员名

    private var namesSection: some View {
        let placeholders = DouniuSession.defaultNames(count: max(2, playerCount))
        return VStack(alignment: .leading, spacing: 8) {
            Text(NSLocalizedString("douniu_player_names", value: "球员名称", comment: "Douniu player names title"))
                .settingsLabelStyle()
            if mode == .duel {
                HStack(spacing: Theme.sm) {
                    nameField(placeholders[0], text: $draft.team1Name, identifier: "douniu_setup_name_1")
                    Text(NSLocalizedString("vs_separator", value: " vs ", comment: "Versus separator"))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                    nameField(placeholders[1], text: $draft.team2Name, identifier: "douniu_setup_name_2")
                }
            } else {
                VStack(spacing: 8) {
                    ForEach(0..<playerCount, id: \.self) { index in
                        nameField(
                            placeholders[index],
                            text: nameBinding(index),
                            identifier: "douniu_setup_name_\(index + 1)",
                            leadingLabel: String(index + 1)
                        )
                    }
                }
            }
        }
    }

    private func nameBinding(_ index: Int) -> Binding<String> {
        switch index {
        case 0: return $draft.team1Name
        case 1: return $draft.team2Name
        case 2: return $draft.team3Name
        default: return $draft.douniuFourthName
        }
    }

    private func nameField(
        _ placeholder: String,
        text: Binding<String>,
        identifier: String,
        leadingLabel: String? = nil
    ) -> some View {
        HStack(spacing: 0) {
            if let leadingLabel {
                Text(leadingLabel)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 38, height: 44)
                    .background(Theme.primary)
            }
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(leadingLabel == nil ? .center : .leading)
                .padding(.horizontal, Theme.sm)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .accessibilityIdentifier(identifier)
        }
        .background(Theme.dialogControlBackground)
        .clipShape(RoundedRectangle(cornerRadius: Theme.sm, style: .continuous))
    }

    // MARK: - 目标分

    private var targetSection: some View {
        let presets = DouniuRules.targetPresets(mode: mode)
        let customActive = !draft.douniuCustomTargetText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(NSLocalizedString("douniu_target_label", value: "目标分", comment: "Douniu target score label"))
                    .settingsLabelStyle()
                Spacer()
                Text(NSLocalizedString("douniu_target_range", value: "1–999 分", comment: "Douniu custom target range"))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(presets, id: \.self) { value in
                    targetChip(value, selected: !customActive && draft.douniuTarget == value)
                }
                customTargetChip(selected: customActive)
            }
            if customActive {
                TextField(
                    NSLocalizedString("douniu_custom_target_placeholder", value: "输入 1–999 的目标分", comment: "Douniu custom target placeholder"),
                    text: $draft.douniuCustomTargetText
                )
                .keyboardType(.numberPad)
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, Theme.sm)
                .frame(height: 44)
                .background(Theme.dialogControlBackground)
                .clipShape(RoundedRectangle(cornerRadius: Theme.sm, style: .continuous))
                .focused($targetFocused)
                .accessibilityIdentifier("douniu_setup_target_custom_field")
                .onChange(of: draft.douniuCustomTargetText) { _, newValue in
                    let digits = String(newValue.filter(\.isNumber).prefix(3))
                    let clamped = min(999, max(1, Int(digits) ?? 1))
                    let normalized = digits.isEmpty ? "" : String(clamped)
                    if normalized != newValue {
                        draft.douniuCustomTargetText = normalized
                    }
                    if !normalized.isEmpty {
                        draft.douniuTarget = clamped
                    }
                }
            }
        }
    }

    private func targetChip(_ value: Int, selected: Bool) -> some View {
        Button {
            draft.douniuTarget = value
            draft.douniuCustomTargetText = ""
        } label: {
            Text(String(format: NSLocalizedString("douniu_target_chip", value: "%d 分", comment: "Douniu target chip"), value))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(selected ? Color.white : Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(selected ? Theme.primary : Theme.dialogControlBackground)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("douniu_setup_target_\(value)")
    }

    private func customTargetChip(selected: Bool) -> some View {
        Button {
            if draft.douniuCustomTargetText.isEmpty {
                let current = DouniuRules.normalizeTarget(mode: mode, raw: draft.douniuTarget)
                if !DouniuRules.targetPresets(mode: mode).contains(current) {
                    draft.douniuCustomTargetText = String(current)
                } else {
                    draft.douniuCustomTargetText = String(DouniuRules.defaultTarget(mode: mode))
                }
                draft.douniuTarget = Int(draft.douniuCustomTargetText) ?? draft.douniuTarget
            }
            targetFocused = true
        } label: {
            Text(NSLocalizedString("douniu_custom_target", value: "自定义", comment: "Douniu custom target chip"))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(selected ? Color.white : Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(selected ? Theme.primary : Theme.dialogControlBackground)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("douniu_setup_target_custom")
    }

    // MARK: - 分制

    private var scoringSection: some View {
        let selected = DouniuRules.normalizeScoringSystem(draft.douniuScoringSystem)
        return VStack(alignment: .leading, spacing: 8) {
            Text(NSLocalizedString("douniu_scoring_label", value: "分制", comment: "Douniu scoring system label"))
                .settingsLabelStyle()
            HStack(spacing: 0) {
                scoringButton(
                    .oneTwo,
                    title: NSLocalizedString("douniu_scoring_1_2", value: "1/2 分制", comment: "Douniu 1/2 scoring"),
                    selected: selected == .oneTwo
                )
                scoringButton(
                    .twoThree,
                    title: NSLocalizedString("douniu_scoring_2_3", value: "2/3 分制", comment: "Douniu 2/3 scoring"),
                    selected: selected == .twoThree
                )
            }
            .background(Theme.dialogControlBackground)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func scoringButton(_ system: DouniuScoringSystem, title: String, selected: Bool) -> some View {
        Button {
            draft.douniuScoringSystem = system.rawValue
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(selected ? Color.white : Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(selected ? Theme.primary : Color.clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("douniu_setup_scoring_\(system.rawValue)")
    }

    private var ruleSummary: String {
        let scoring = DouniuRules.scoringValues(DouniuRules.normalizeScoringSystem(draft.douniuScoringSystem))
            .map { "+\($0)" }
            .joined(separator: " / ")
        let target = DouniuRules.normalizeTarget(
            mode: mode,
            raw: Int(draft.douniuCustomTargetText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? draft.douniuTarget
        )
        if mode == .duel {
            return String(
                format: NSLocalizedString("douniu_setup_summary_duel", value: "1V1 · 先到 %1$d 分 · 每次命中 %2$@", comment: "Douniu duel setup summary"),
                target, scoring
            )
        }
        return String(
            format: NSLocalizedString("douniu_setup_summary_wheel", value: "%1$d 人车轮战 · 先到 %2$d 分 · 每次命中 %3$@ · 进球留场，未进换防", comment: "Douniu wheel setup summary"),
            playerCount, target, scoring
        )
    }
}