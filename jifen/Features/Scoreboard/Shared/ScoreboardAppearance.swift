import ScoreCore
import SwiftUI

enum ScoreboardTheme: String, CaseIterable, Identifiable, Codable {
    case defaultTheme = "default"
    case proDark = "pro_dark"
    case electronic = "electronic"
    case retro = "retro"
    case brb = "brb"
    case wrb = "wrb"
    // 斗地主专属主题（ddz_*，独立命名空间，对齐安卓 SUPPORTED_DOUDIZHU_THEMES）。
    case ddzClassic = "ddz_classic"
    case ddzProDark = "ddz_pro_dark"
    case ddzElectronic = "ddz_electronic"
    case ddzRetro = "ddz_retro"
    case ddzBrb = "ddz_brb"
    case ddzWrb = "ddz_wrb"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .defaultTheme:
            return NSLocalizedString("scoreboard_theme_default", value: "默认", comment: "")
        case .proDark:
            return NSLocalizedString("scoreboard_theme_pro_dark", value: "专业深色", comment: "")
        case .electronic:
            return NSLocalizedString("scoreboard_theme_electronic", value: "电子屏", comment: "")
        case .retro:
            return NSLocalizedString("scoreboard_theme_retro", value: "复古", comment: "")
        case .brb:
            return NSLocalizedString("scoreboard_theme_brb", value: "黑红蓝", comment: "")
        case .wrb:
            return NSLocalizedString("scoreboard_theme_wrb", value: "白红蓝", comment: "")
        case .ddzClassic:
            return NSLocalizedString("theme_doudizhu_classic", value: "经典", comment: "")
        case .ddzProDark:
            return NSLocalizedString("theme_doudizhu_pro_dark", value: "专业深色", comment: "")
        case .ddzElectronic:
            return NSLocalizedString("theme_doudizhu_electronic", value: "电子屏", comment: "")
        case .ddzRetro:
            return NSLocalizedString("theme_doudizhu_retro", value: "复古", comment: "")
        case .ddzBrb:
            return NSLocalizedString("theme_doudizhu_brb", value: "黑红蓝", comment: "")
        case .ddzWrb:
            return NSLocalizedString("theme_doudizhu_wrb", value: "白红蓝", comment: "")
        }
    }

    /// 非斗地主项目的主题选项（对齐安卓 SUPPORTED_SCOREBOARD_THEMES）。
    static var genericOptions: [ScoreboardTheme] {
        [.defaultTheme, .proDark, .electronic, .retro, .brb, .wrb]
    }

    /// 斗地主项目的主题选项（对齐安卓 SUPPORTED_DOUDIZHU_THEMES）。
    static var doudizhuOptions: [ScoreboardTheme] {
        [.ddzClassic, .ddzProDark, .ddzElectronic, .ddzRetro, .ddzBrb, .ddzWrb]
    }

    /// 纯 `rawValue` 前缀判断，供 nonisolated 的样式代码（如 genericDefault）调用。
    nonisolated var isDoudizhuTheme: Bool { rawValue.hasPrefix("ddz_") }

    /// 斗地主主题码规范化：旧通用主题码迁移到 ddz_*，未知码回落经典斗地主（对齐安卓 doudizhuThemeOrDefault）。
    static func doudizhuNormalized(_ raw: String) -> ScoreboardTheme {
        switch raw {
        case "default", "ddz_classic", "": return .ddzClassic
        case "pro_dark": return .ddzProDark
        case "electronic": return .ddzElectronic
        case "retro": return .ddzRetro
        case "brb": return .ddzBrb
        case "wrb": return .ddzWrb
        default: return isDoudizhuCode(raw) ? (ScoreboardTheme(rawValue: raw) ?? .ddzClassic) : .ddzClassic
        }
    }

    private static func isDoudizhuCode(_ raw: String) -> Bool {
        ScoreboardTheme.doudizhuOptions.contains { $0.rawValue == raw }
    }

    // MARK: 主题基色（hex，1:1 对齐安卓 ui/theme/ScoreboardTheme.kt）

    /// 左侧面板底色。
    var leftPanelHex: String {
        switch self {
        case .defaultTheme, .ddzClassic: return ScoreboardPanelColor.red.hex
        case .proDark: return "8E2428"
        case .ddzProDark: return "972828"
        case .wrb, .ddzWrb: return "FFFFFF"
        case .electronic, .retro, .brb, .ddzElectronic, .ddzRetro, .ddzBrb: return "000000"
        }
    }

    /// 右侧面板底色。
    var rightPanelHex: String {
        switch self {
        case .defaultTheme: return ScoreboardPanelColor.blue.hex
        case .proDark, .ddzProDark: return "155A9C"
        case .ddzClassic: return "1565C0"
        case .wrb, .ddzWrb: return "FFFFFF"
        case .electronic, .retro, .brb, .ddzElectronic, .ddzRetro, .ddzBrb: return "000000"
        }
    }

    /// 中间面板底色（斗地主三栏 / 通用主题的 center 兜底）。
    var centerPanelHex: String {
        switch self {
        case .defaultTheme: return "1B5E20"
        case .proDark: return "15171A"
        case .ddzClassic: return "34C759"
        case .ddzProDark: return "1B1B1F"
        case .ddzWrb: return "FFFFFF"
        case .electronic, .retro, .brb, .wrb, .ddzElectronic, .ddzRetro, .ddzBrb: return "000000"
        }
    }

    /// 主分数前景色。
    var foregroundHex: String {
        switch self {
        case .proDark, .ddzProDark: return "F7F8FA"
        case .retro, .ddzRetro: return "00FF00"
        case .wrb, .ddzWrb: return "111111"
        case .defaultTheme, .electronic, .brb, .ddzClassic, .ddzElectronic, .ddzBrb: return "FFFFFF"
        }
    }

    /// 计分板本体背景（面板之外的底色）。
    var backgroundHex: String {
        switch self {
        case .wrb, .ddzWrb: return "FFFFFF"
        case .ddzProDark: return "15171A"
        default: return "000000"
        }
    }

    /// 计分板本体上的控制色（编辑名称输入框文字/边框、编辑±按钮底色等）。
    /// 对齐安卓 ScoreboardTheme.controlColor：默认白色；白底主题（wrb / 斗地主 wrb）
    /// 用深色 #111111，避免白字白底看不见。
    var controlColor: Color {
        switch self {
        case .wrb, .ddzWrb: return Color(hex: "111111")
        default: return .white
        }
    }

    var palette: ScoreboardPalette {
        // Aligned with HOS scoreboardTheme.ts
        switch self {
        case .defaultTheme:
            return ScoreboardPalette(
                background: .black,
                left: Color(hex: leftPanelHex),
                right: Color(hex: rightPanelHex),
                foreground: .white,
                secondary: .white.opacity(0.7),
                chrome: .black.opacity(0.28)
            )
        case .proDark:
            return ScoreboardPalette(
                background: .black,
                left: Color(hex: leftPanelHex),
                right: Color(hex: rightPanelHex),
                foreground: Color(hex: foregroundHex),
                secondary: Color(hex: foregroundHex).opacity(0.68),
                chrome: Color(hex: "111820").opacity(0.92)
            )
        case .electronic:
            return ScoreboardPalette(
                background: .black,
                left: .black,
                right: .black,
                foreground: .white,
                secondary: .white.opacity(0.72),
                chrome: .black.opacity(0.82)
            )
        case .retro:
            return ScoreboardPalette(
                background: .black,
                left: .black,
                right: .black,
                foreground: Color(hex: foregroundHex),
                secondary: Color(hex: foregroundHex).opacity(0.6),
                chrome: .black.opacity(0.9)
            )
        case .brb:
            return ScoreboardPalette(
                background: .black,
                left: .black,
                right: .black,
                foreground: .white,
                secondary: .white.opacity(0.7),
                chrome: .black.opacity(0.9)
            )
        case .wrb:
            return ScoreboardPalette(
                background: .white,
                left: .white,
                right: .white,
                foreground: Color(hex: foregroundHex),
                secondary: Color(hex: foregroundHex).opacity(0.7),
                chrome: .black.opacity(0.72),
                control: controlColor
            )
        case .ddzClassic:
            return ScoreboardPalette(
                background: .black,
                left: Color(hex: leftPanelHex),
                right: Color(hex: rightPanelHex),
                foreground: .white,
                secondary: .white.opacity(0.7),
                chrome: .black.opacity(0.28)
            )
        case .ddzProDark:
            return ScoreboardPalette(
                background: Color(hex: "15171A"),
                left: Color(hex: leftPanelHex),
                right: Color(hex: rightPanelHex),
                foreground: Color(hex: foregroundHex),
                secondary: Color(hex: foregroundHex).opacity(0.68),
                chrome: Color(hex: "111820").opacity(0.92)
            )
        case .ddzElectronic:
            return ScoreboardPalette(
                background: .black,
                left: .black,
                right: .black,
                foreground: .white,
                secondary: .white.opacity(0.72),
                chrome: .black.opacity(0.82)
            )
        case .ddzRetro:
            return ScoreboardPalette(
                background: .black,
                left: .black,
                right: .black,
                foreground: Color(hex: foregroundHex),
                secondary: Color(hex: foregroundHex).opacity(0.6),
                chrome: .black.opacity(0.9)
            )
        case .ddzBrb:
            return ScoreboardPalette(
                background: .black,
                left: .black,
                right: .black,
                foreground: .white,
                secondary: .white.opacity(0.7),
                chrome: .black.opacity(0.9)
            )
        case .ddzWrb:
            return ScoreboardPalette(
                background: .white,
                left: .white,
                right: .white,
                foreground: Color(hex: foregroundHex),
                secondary: Color(hex: foregroundHex).opacity(0.7),
                chrome: .black.opacity(0.72),
                control: controlColor
            )
        }
    }

    /// 主题迷你预览（对齐安卓 ic_theme_*：背景 + 左右侧 + 前景数字 "3 2"）。
    struct PreviewDescriptor: Equatable {
        var backgroundHex: String
        var leftHex: String?
        var centerHex: String?
        var rightHex: String?
        var seamHex: String?
        var leftDigitHex: String
        var centerDigitHex: String?
        var rightDigitHex: String
    }

    var previewDescriptor: PreviewDescriptor {
        switch self {
        case .defaultTheme:
            // 经典：左右面板铺满，白色数字（ic_theme_classic）。
            return .init(
                backgroundHex: leftPanelHex,
                leftHex: leftPanelHex, centerHex: nil, rightHex: rightPanelHex,
                seamHex: nil,
                leftDigitHex: "FFFFFF", centerDigitHex: nil, rightDigitHex: "FFFFFF"
            )
        case .proDark:
            // 专业深色：暗底 + 暗红/深蓝半区 + 暗色中缝 + 浅色数字（ic_theme_pro_dark）。
            return .init(
                backgroundHex: "15171A",
                leftHex: leftPanelHex, centerHex: nil, rightHex: rightPanelHex,
                seamHex: "15171A",
                leftDigitHex: "F7F8FA", centerDigitHex: nil, rightDigitHex: "F7F8FA"
            )
        case .electronic:
            // 电子屏：纯黑底 + 细缝 + 白色数字（ic_theme_electronic）。
            return .init(
                backgroundHex: "000000",
                leftHex: nil, centerHex: nil, rightHex: nil,
                seamHex: "1A1A1A",
                leftDigitHex: "FFFFFF", centerDigitHex: nil, rightDigitHex: "FFFFFF"
            )
        case .retro:
            // 复古：纯黑底 + 细缝 + 绿色数字（ic_theme_retro）。
            return .init(
                backgroundHex: "000000",
                leftHex: nil, centerHex: nil, rightHex: nil,
                seamHex: "1A1A1A",
                leftDigitHex: "00FF00", centerDigitHex: nil, rightDigitHex: "00FF00"
            )
        case .brb:
            // 黑红蓝：纯黑底 + 细缝 + 红/蓝数字（ic_theme_brb）。
            return .init(
                backgroundHex: "000000",
                leftHex: nil, centerHex: nil, rightHex: nil,
                seamHex: "1A1A1A",
                leftDigitHex: "FF0000", centerDigitHex: nil, rightDigitHex: "1E5BFF"
            )
        case .wrb:
            // 白红蓝：纯白底 + 浅缝 + 红/蓝数字（ic_theme_wrb）。
            return .init(
                backgroundHex: "FFFFFF",
                leftHex: nil, centerHex: nil, rightHex: nil,
                seamHex: "E5E5EA",
                leftDigitHex: "FF0000", centerDigitHex: nil, rightDigitHex: "1E5BFF"
            )
        case .ddzClassic:
            return .init(
                backgroundHex: leftPanelHex,
                leftHex: leftPanelHex, centerHex: centerPanelHex, rightHex: rightPanelHex,
                seamHex: nil,
                leftDigitHex: "FFFFFF", centerDigitHex: "FFFFFF", rightDigitHex: "FFFFFF"
            )
        case .ddzProDark:
            return .init(
                backgroundHex: leftPanelHex,
                leftHex: leftPanelHex, centerHex: centerPanelHex, rightHex: rightPanelHex,
                seamHex: nil,
                leftDigitHex: "FFFFFF", centerDigitHex: "FFFFFF", rightDigitHex: "FFFFFF"
            )
        case .ddzElectronic:
            return .init(
                backgroundHex: "000000",
                leftHex: nil, centerHex: nil, rightHex: nil,
                seamHex: "1A1A1A",
                leftDigitHex: "FFFFFF", centerDigitHex: "FFFFFF", rightDigitHex: "FFFFFF"
            )
        case .ddzRetro:
            return .init(
                backgroundHex: "000000",
                leftHex: nil, centerHex: nil, rightHex: nil,
                seamHex: "1A1A1A",
                leftDigitHex: "4CAF50", centerDigitHex: "4CAF50", rightDigitHex: "4CAF50"
            )
        case .ddzBrb:
            return .init(
                backgroundHex: "000000",
                leftHex: nil, centerHex: nil, rightHex: nil,
                seamHex: "1A1A1A",
                leftDigitHex: "FF0000", centerDigitHex: "34C759", rightDigitHex: "1E5BFF"
            )
        case .ddzWrb:
            return .init(
                backgroundHex: "FFFFFF",
                leftHex: nil, centerHex: nil, rightHex: nil,
                seamHex: "E5E5EA",
                leftDigitHex: "FF0000", centerDigitHex: "1B5E20", rightDigitHex: "1E5BFF"
            )
        }
    }

    /// Auxiliary button fill on colored team panels (HOS SCOREBOARD_AUXILIARY_BUTTON_BG).
    static let auxiliaryButtonBackground = Color.white.opacity(0.14)
    static let auxiliaryButtonBackgroundSubtle = Color.white.opacity(0.08)
}

struct ScoreboardPalette {
    let background: Color
    let left: Color
    let right: Color
    let foreground: Color
    let secondary: Color
    let chrome: Color
    var leftForeground: Color = .white
    var rightForeground: Color = .white
    var centerForeground: Color = .white
    /// 控制色：默认白；白底主题为深色（见 ScoreboardTheme.controlColor）。
    var control: Color = .white

    func applying(_ profile: ScoreboardStyleProfileV2) -> ScoreboardPalette {
        ScoreboardPalette(
            background: profile.background,
            left: profile.color(for: .team0),
            right: profile.color(for: .team1),
            foreground: profile.foreground,
            secondary: profile.foreground.opacity(0.7),
            chrome: chrome,
            leftForeground: profile.textColor(for: .team0),
            rightForeground: profile.textColor(for: .team1),
            centerForeground: profile.textColor(for: .center),
            control: ScoreboardTheme(rawValue: profile.themeCode)?.controlColor ?? .white
        )
    }

    func foreground(for slot: ScoreboardStyleSlot) -> Color {
        switch slot {
        case .team0: leftForeground
        case .team1: rightForeground
        case .center: centerForeground
        }
    }
}
