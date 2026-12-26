import Foundation
import ScoreCore

/// 黑八双人抢局「让球」展示层格式化（对齐鸿蒙 `eightBallBallHandicap.ts` 的预览/短标/姓名解析）。
///
/// 纯展示辅助：规则归一化在 `EightBallBallHandicapNormalizer`；本类型只负责把配置翻译成
/// 设置预览、计分板短标、记录摘要与投屏文案。身份跟随逻辑队，换边不反转。
enum EightBallBallHandicapPresenter {
    struct RoleNames: Equatable {
        let giver: String
        let beneficiary: String
    }

    /// 解析让球方/被让方显示名：去首尾空格；空名回退左方/右方；重名（含重名空串）用当前屏幕左右方区分。
    /// `team0OnRight` 表示逻辑 team1（team2）当前在屏幕右侧。
    static func resolveRoleNames(
        beneficiary: EightBallBallHandicapSide,
        team1Name: String,
        team2Name: String,
        team0OnRight: Bool = false
    ) -> RoleNames {
        let leftSide = NSLocalizedString("eight_ball_ball_handicap_side_left", value: "左方", comment: "")
        let rightSide = NSLocalizedString("eight_ball_ball_handicap_side_right", value: "右方", comment: "")
        let team1Side = team0OnRight ? rightSide : leftSide
        let team2Side = team0OnRight ? leftSide : rightSide
        var name1 = team1Name.trimmingCharacters(in: .whitespacesAndNewlines)
        var name2 = team2Name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name1.isEmpty && name2.isEmpty {
            name1 = team1Side
            name2 = team2Side
        } else if name1 == name2 {
            name1 = team1Side
            name2 = team2Side
        } else {
            if name1.isEmpty { name1 = team1Side }
            if name2.isEmpty { name2 = team2Side }
        }
        let giver = beneficiary == .team1 ? name2 : name1
        let receiver = beneficiary == .team1 ? name1 : name2
        return RoleNames(giver: giver, beneficiary: receiver)
    }

    private static func numeral(_ count: Int) -> String {
        switch count {
        case 1: return NSLocalizedString("eight_ball_ball_handicap_num_1", value: "一", comment: "")
        case 2: return NSLocalizedString("eight_ball_ball_handicap_num_2", value: "二", comment: "")
        default: return NSLocalizedString("eight_ball_ball_handicap_num_3", value: "三", comment: "")
        }
    }

    /// 计分板底部短标：受让方由屏幕位置表达，不含姓名。
    static func badge(config: EightBallBallHandicap) -> String {
        switch config.method {
        case .frontBack:
            return NSLocalizedString("eight_ball_ball_handicap_badge_front_back", value: "前一后一", comment: "")
        case .front:
            return NSLocalizedString("eight_ball_ball_handicap_badge_front", value: "前%1$@", comment: "").replacingOccurrences(of: "%1$@", with: numeral(config.count))
        case .back:
            return NSLocalizedString("eight_ball_ball_handicap_badge_back", value: "后%1$@", comment: "").replacingOccurrences(of: "%1$@", with: numeral(config.count))
        }
    }

    /// 详情/记录用完整标签：`让球方 让 被让方 · 前二 · 小林挑`。
    static func tagText(
        config: EightBallBallHandicap,
        team1Name: String,
        team2Name: String,
        team0OnRight: Bool = false
    ) -> String {
        let names = resolveRoleNames(
            beneficiary: config.beneficiary,
            team1Name: team1Name,
            team2Name: team2Name,
            team0OnRight: team0OnRight
        )
        let nameText = NSLocalizedString("eight_ball_ball_handicap_name", value: "%1$@ 让 %2$@", comment: "")
            .replacingOccurrences(of: "%1$@", with: names.giver)
            .replacingOccurrences(of: "%2$@", with: names.beneficiary)
        let detail = detailText(config: config, names: names)
        return "\(nameText) · \(detail)"
    }

    private static func detailText(config: EightBallBallHandicap, names: RoleNames) -> String {
        switch config.method {
        case .frontBack:
            let pickerName = config.picker == .giver ? names.giver : names.beneficiary
            return NSLocalizedString("eight_ball_ball_handicap_detail_front_back", value: "前一后一 · %1$@挑", comment: "")
                .replacingOccurrences(of: "%1$@", with: pickerName)
        case .back:
            return NSLocalizedString("eight_ball_ball_handicap_detail_back", value: "后%1$@", comment: "")
                .replacingOccurrences(of: "%1$@", with: numeral(config.count))
        case .front:
            let pickerName = config.picker == .giver ? names.giver : names.beneficiary
            return NSLocalizedString("eight_ball_ball_handicap_detail_front", value: "前%1$@ · %2$@挑", comment: "")
                .replacingOccurrences(of: "%1$@", with: numeral(config.count))
                .replacingOccurrences(of: "%2$@", with: pickerName)
        }
    }

    /// 设置页一句话预览。
    static func preview(
        config: EightBallBallHandicap,
        team1Name: String,
        team2Name: String
    ) -> String {
        let names = resolveRoleNames(
            beneficiary: config.beneficiary,
            team1Name: team1Name,
            team2Name: team2Name,
            team0OnRight: false
        )
        switch config.method {
        case .frontBack:
            if config.picker == .giver {
                return NSLocalizedString(
                    "eight_ball_ball_handicap_preview_front_back_giver",
                    value: "定色后，%1$@从%2$@的花色中挑出 1 颗拿走，剩最后一颗时再拿走，随后打黑八。",
                    comment: ""
                ).replacingOccurrences(of: "%1$@", with: names.giver)
                    .replacingOccurrences(of: "%2$@", with: names.beneficiary)
            }
            return NSLocalizedString(
                "eight_ball_ball_handicap_preview_front_back_beneficiary",
                value: "定色后，%1$@从自己的花色中挑出 1 颗拿走，剩最后一颗时再拿走，随后打黑八。",
                comment: ""
            ).replacingOccurrences(of: "%1$@", with: names.beneficiary)
        case .back:
            return NSLocalizedString(
                "eight_ball_ball_handicap_preview_back",
                value: "%1$@的花色剩 %2$d 颗时，拿走余球，再打黑八。",
                comment: ""
            ).replacingOccurrences(of: "%1$@", with: names.beneficiary)
                .replacingOccurrences(of: "%2$d", with: "\(config.count)")
        case .front:
            if config.picker == .giver {
                return NSLocalizedString(
                    "eight_ball_ball_handicap_preview_front_giver",
                    value: "定色后，%1$@从%2$@的花色中挑出 %3$d 颗拿走，%2$@清完其余球再打黑八。",
                    comment: ""
                ).replacingOccurrences(of: "%1$@", with: names.giver)
                    .replacingOccurrences(of: "%2$@", with: names.beneficiary)
                    .replacingOccurrences(of: "%3$d", with: "\(config.count)")
            }
            return NSLocalizedString(
                "eight_ball_ball_handicap_preview_front_beneficiary",
                value: "定色后，%1$@从自己的花色中挑出 %2$d 颗拿走，清完其余球再打黑八。",
                comment: ""
            ).replacingOccurrences(of: "%1$@", with: names.beneficiary)
                .replacingOccurrences(of: "%2$d", with: "\(config.count)")
        }
    }
}
