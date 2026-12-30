import ScoreCore
import SwiftUI

/// 三列依次选择选手、判罚和确认，取消资格的二次确认仍由计分板处理。
struct BadmintonMisconductDialog: View {
    let leftName: String
    let rightName: String
    @Binding var selectedSide: MatchSide?
    @Binding var selectedKind: BadmintonMisconductKind?
    let onClose: () -> Void
    let onConfirm: () -> Void

    static func label(for kind: BadmintonMisconductKind) -> String {
        switch kind {
        case .yellow: NSLocalizedString("badminton_card_yellow", value: "黄牌", comment: "")
        case .red: NSLocalizedString("badminton_card_red", value: "红牌", comment: "")
        case .disqualify: NSLocalizedString("badminton_card_disqualify", value: "取消资格", comment: "")
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
                .onTapGesture { onClose() }
            VStack(spacing: 16) {
                Text(NSLocalizedString("tool_red_yellow_card", value: "红黄牌", comment: ""))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
                HStack(alignment: .top, spacing: 24) {
                    // 选手列：先选选手，再出牌。
                    VStack(spacing: 10) {
                        badmintonSideButton(.left)
                        badmintonSideButton(.right)
                    }
                    // 判罚列：未选选手时只显示提示。
                    VStack(spacing: 10) {
                        if selectedSide != nil {
                            badmintonKindChip(.yellow)
                            badmintonKindChip(.red)
                            badmintonKindChip(.disqualify)
                        } else {
                            Text(NSLocalizedString("tt_select_side_hint", value: "请先选择选手", comment: ""))
                                .font(.system(size: 14))
                                .foregroundColor(.white.opacity(0.7))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, Theme.spacing)
                        }
                    }
                    .frame(width: 152)
                    // 预览 + 确认列。
                    VStack(spacing: 10) {
                        badmintonPreviewCard
                        Text(badmintonActionTitle)
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.85))
                            .multilineTextAlignment(.center)
                        Button {
                            onConfirm()
                        } label: {
                            Text(badmintonConfirmButtonTitle)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.black)
                                .frame(width: 148, height: 40)
                                .background(Color.white, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("badminton_cards_confirm")
                        .opacity(selectedSide != nil && selectedKind != nil ? 1 : 0.4)
                        .disabled(selectedSide == nil || selectedKind == nil)
                        Button {
                            onClose()
                        } label: {
                            Text(NSLocalizedString("cancel", comment: ""))
                                .font(.system(size: 14))
                                .foregroundColor(.white)
                                .frame(width: 148, height: 36)
                                .background(Color.white.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, Theme.Inset.panel)
            .padding(.vertical, Theme.Inset.action)
            .background(
                Color(red: 0x0C / 255, green: 0x0C / 255, blue: 0x0E / 255).opacity(0.92),
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
            .padding(.horizontal, Theme.Inset.widePanel)
        }
    }

    private func badmintonSideButton(_ side: MatchSide) -> some View {
        let name = side == .left ? leftName : rightName
        let selected = selectedSide == side
        return Button {
            VibrationManager.shared.vibrateSelection()
            selectedSide = side
            selectedKind = nil
        } label: {
            Text(name)
                .font(.system(size: 15, weight: selected ? .semibold : .regular))
                .foregroundColor(selected ? .black : .white)
                .lineLimit(1)
                .frame(width: 132, height: 42)
                .background(
                    selected ? Color.white : Color.white.opacity(0.14),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(side == .left ? "badminton_cards_side_left" : "badminton_cards_side_right")
    }

    private func badmintonKindChip(_ kind: BadmintonMisconductKind) -> some View {
        let selected = selectedKind == kind
        return Button {
            VibrationManager.shared.vibrateSelection()
            selectedKind = kind
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(badmintonPenaltyColor(kind))
                    .frame(width: 14, height: 14)
                Text(Self.label(for: kind))
                    .font(.system(size: 14, weight: selected ? .semibold : .regular))
                    .foregroundColor(.white)
            }
            .frame(width: 132, height: 40)
            .background(
                Color.white.opacity(selected ? 0.28 : 0.14),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("badminton_cards_\(kind.rawValue)")
    }

    private func badmintonPenaltyColor(_ kind: BadmintonMisconductKind) -> Color {
        // 对齐安卓 badmintonPenaltyColor：黄 0xFFF3C94F / 红 0xFFEB575D / 取消资格 0xFF1C1C1E。
        switch kind {
        case .yellow: Color(red: 0xF3 / 255, green: 0xC9 / 255, blue: 0x4F / 255)
        case .red: Color(red: 0xEB / 255, green: 0x57 / 255, blue: 0x5D / 255)
        case .disqualify: Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)
        }
    }

    private var badmintonPreviewCard: some View {
        ZStack {
            if let kind = selectedKind {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(badmintonPenaltyColor(kind))
            } else {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.08))
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(.black.opacity(0.22), lineWidth: 0.75)
        }
        .frame(width: 62, height: 94)
    }

    private var badmintonActionTitle: String {
        switch selectedKind {
        case .yellow:
            NSLocalizedString("tt_action_yellow", value: "出示黄牌", comment: "")
        case .red:
            NSLocalizedString("badminton_action_red", value: "出示红牌", comment: "")
                + " · " + NSLocalizedString("tt_penalty_opponent_plus_one", value: "对手 +1 分", comment: "")
        case .disqualify:
            NSLocalizedString("badminton_action_disqualify", value: "取消比赛资格", comment: "")
        case nil:
            NSLocalizedString("bd_select_kind_hint", value: "请选择判罚", comment: "")
        }
    }

    private var badmintonConfirmButtonTitle: String {
        if selectedSide == nil {
            return NSLocalizedString("tt_select_side_hint", value: "请先选择选手", comment: "")
        }
        if selectedKind == nil {
            return NSLocalizedString("bd_select_kind_hint", value: "请选择判罚", comment: "")
        }
        return NSLocalizedString("confirm", value: "确认", comment: "")
    }
}
