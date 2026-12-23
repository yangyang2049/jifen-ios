import Foundation
import ScoreCore

/// 足球射门训练模式的本地化名称、帮助文案与标题键。
/// 计分板、设置弹层、结算、记录详情与回放共用，避免各处重复写键名。
enum FootballShootingModeDisplay {
    static func localizationKey(for mode: FootballShootingMode) -> String {
        switch mode {
        case .penalty: return "football_shooting_mode_penalty"
        case .freeKick: return "football_shooting_mode_free_kick"
        case .inside: return "football_shooting_mode_inside"
        case .outside: return "football_shooting_mode_outside"
        case .free: return "football_shooting_mode_free"
        }
    }

    static func fallbackLabel(for mode: FootballShootingMode) -> String {
        switch mode {
        case .penalty: return "点球"
        case .freeKick: return "任意球"
        case .inside: return "禁区内"
        case .outside: return "禁区外"
        case .free: return "自由"
        }
    }

    static func label(for mode: FootballShootingMode) -> String {
        NSLocalizedString(localizationKey(for: mode), value: fallbackLabel(for: mode), comment: "Football shooting mode")
    }

    static func helpLocalizationKey(for mode: FootballShootingMode) -> String {
        switch mode {
        case .penalty: return "football_shooting_help_penalty"
        case .freeKick: return "football_shooting_help_free_kick"
        case .inside: return "football_shooting_help_inside"
        case .outside: return "football_shooting_help_outside"
        case .free: return "football_shooting_help_free"
        }
    }

    static func helpFallback(for mode: FootballShootingMode) -> String {
        switch mode {
        case .penalty: return "只记录点球：左侧点未进、右侧点进球，自动统计点球命中率。"
        case .freeKick: return "只记录任意球：左侧点未进、右侧点进球，自动统计任意球命中率。"
        case .inside: return "只记录禁区内射门：左侧点未进、右侧点进球，自动统计禁区内命中率。"
        case .outside: return "只记录禁区外射门：左侧点未进、右侧点进球，自动统计禁区外命中率。"
        case .free: return "自由记录：八个格子分别对应点球、任意球、禁区内、禁区外的未进与进球，自动汇总各类型命中率。"
        }
    }

    static func help(for mode: FootballShootingMode) -> String {
        NSLocalizedString(helpLocalizationKey(for: mode), value: helpFallback(for: mode), comment: "Football shooting mode help")
    }
}