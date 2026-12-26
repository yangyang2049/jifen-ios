import Foundation
import ScoreCore
import SwiftUI

/// Per-project V2 appearance values. Colors are persisted as hex strings so
/// the profile stays local, Codable, and independent of SwiftUI's Color type.
nonisolated struct ScoreboardStyleProfileV2: Codable, Equatable, Sendable {
    var themeCode: String
    var team0Hex: String
    var team1Hex: String
    var centerHex: String
    var team0TextHex: String
    var team1TextHex: String
    var centerTextHex: String
    var foregroundHex: String
    var backgroundHex: String
    var autoContrast: Bool
    /// V2 槽位化扩展（安卓互通字段）。nil = 尚未用新编辑器保存过，读旧扁平字段。
    var panels: [ScoreboardStylePanelV2]?
    var elements: [ScoreboardStyleElementV2]?
    var serverIndicatorColorHex: String?
    var nameFontCode: String? = nil
    var serverIndicatorHidden: Bool = false
    var serverIndicatorStyle: String? = "arrow"
    /// 乒乓球双打接发人球拍标记开关（对齐鸿蒙 `receiverIndicatorHidden`，默认显示）。
    var receiverIndicatorHidden: Bool = false
    var backdrop: ScoreboardBackdrop? = nil

    static func `default`(
        for styleID: ScoreboardStyleID,
        theme: ScoreboardTheme = .defaultTheme
    ) -> Self {
        guard let capabilities = ScoreboardStyleV2Registry.capabilities(for: styleID) else {
            // 未注册样式编辑的项目：维持旧扁平默认（无 V2 槽位数据）。
            return legacyFlatDefault(theme: theme)
        }
        if capabilities.slotKeys.contains(.sideCenter) {
            return doudizhuDefault(theme: theme, capabilities: capabilities)
        }
        return genericDefault(theme: theme, capabilities: capabilities)
    }

    /// 未注册样式编辑项目的旧扁平默认（历史行为，保持不变）。
    private static func legacyFlatDefault(theme: ScoreboardTheme) -> Self {
        let panels: (String, String, String, String, String)
        switch theme {
        case .defaultTheme:
            panels = ("FF3B30", "007AFF", "4CAF50", "FFFFFF", "000000")
        case .proDark:
            panels = ("972828", "007AFF", "4CAF50", "FFFFFF", "000000")
        case .electronic:
            panels = ("000000", "000000", "000000", "FFFFFF", "000000")
        case .retro:
            panels = ("000000", "000000", "000000", "4CAF50", "000000")
        case .brb:
            return Self(
                themeCode: theme.rawValue,
                team0Hex: "000000", team1Hex: "000000", centerHex: "000000",
                team0TextHex: "FF3B30", team1TextHex: "007AFF", centerTextHex: "4CAF50",
                foregroundHex: "FFFFFF", backgroundHex: "000000", autoContrast: false
            )
        case .wrb:
            return Self(
                themeCode: theme.rawValue,
                team0Hex: "FFFFFF", team1Hex: "FFFFFF", centerHex: "FFFFFF",
                team0TextHex: "FF3B30", team1TextHex: "007AFF", centerTextHex: "4CAF50",
                foregroundHex: "111111", backgroundHex: "FFFFFF", autoContrast: false
            )
        case .ddzClassic, .ddzProDark, .ddzElectronic, .ddzRetro, .ddzBrb, .ddzWrb:
            return legacyFlatDefault(theme: .defaultTheme)
        }
        return Self(
            themeCode: theme.rawValue,
            team0Hex: panels.0,
            team1Hex: panels.1,
            centerHex: panels.2,
            team0TextHex: panels.3,
            team1TextHex: panels.3,
            centerTextHex: panels.3,
            foregroundHex: panels.3,
            backgroundHex: panels.4,
            autoContrast: true
        )
    }

    /// 1:1 对齐安卓 defaultScoreboardStyleProfileV2（通用双侧项目）：
    /// V2 panels（左右槽位）+ 每槽位文字色 + 渲染键并集（brb/wrb）。
    private static func genericDefault(
        theme: ScoreboardTheme,
        capabilities: ScoreboardStyleEditCapabilities
    ) -> Self {
        // ddz_* 主题码不属于通用项目，回落 default（对齐安卓 SUPPORTED_SCOREBOARD_THEMES 校验）。
        let normalizedTheme: ScoreboardTheme = theme.isDoudizhuTheme ? .defaultTheme : theme
        let isBrbWrb = normalizedTheme == .brb || normalizedTheme == .wrb
        let leftPanel: String
        let rightPanel: String
        switch normalizedTheme {
        case .wrb:
            leftPanel = "FFFFFF"; rightPanel = "FFFFFF"
        case .brb:
            leftPanel = "000000"; rightPanel = "000000"
        default:
            leftPanel = normalizedTheme.leftPanelHex
            rightPanel = normalizedTheme.rightPanelHex
        }

        let slotTextColors = genericSlotTextColors(normalizedTheme, slotKeys: capabilities.slotKeys)
        // wrb/brb：可编辑键与渲染键的并集全部 MANUAL 红/蓝，避免白底回退白字不可见
        // （对齐安卓 brbWrbProfileElements + BRB_WRB_DISPLAY_ELEMENT_KEYS）。
        var elementKeys = capabilities.elementKeys
        if isBrbWrb {
            for key in [ScoreboardStyleElementKeyV2.teamName, .playerName, .mainScore, .gameScore, .setScore, .setGameScore]
            where !elementKeys.contains(key) {
                elementKeys.append(key)
            }
        }
        let elements = elementKeys.map { key in
            ScoreboardStyleElementV2(elementKey: key, textColors: slotTextColors)
        }

        var profile = Self(
            themeCode: normalizedTheme.rawValue,
            team0Hex: leftPanel,
            team1Hex: rightPanel,
            centerHex: normalizedTheme.centerPanelHex,
            team0TextHex: "FFFFFF",
            team1TextHex: "FFFFFF",
            centerTextHex: "FFFFFF",
            foregroundHex: normalizedTheme.foregroundHex,
            backgroundHex: normalizedTheme.backgroundHex,
            autoContrast: !isBrbWrb
        )
        profile.panels = [
            ScoreboardStylePanelV2(slotKey: .sideLeft, backgroundColorHex: leftPanel),
            ScoreboardStylePanelV2(slotKey: .sideRight, backgroundColorHex: rightPanel)
        ]
        profile.elements = elements
        profile.serverIndicatorColorHex = "30D158"
        // nameFontCode 保持 nil = 队名跟随全局计分字体（`ScoreboardNameFont.font(code:nil)`
        // 回落 inherited），与旧 profile 解码结果一致；写死 "default" 会把队名钉死在系统字体。
        profile.mirrorFlatTextFromElements()
        return profile
    }

    /// 通用主题的每槽位文字色（对齐安卓 brbWrbTextColors）：
    /// pro_dark 全槽位固定白字；brb/wrb 左红右蓝；retro 固定绿字；其余 AUTO 自动对比。
    private static func genericSlotTextColors(
        _ theme: ScoreboardTheme,
        slotKeys: [ScoreboardStyleSlotKeyV2]
    ) -> [ScoreboardStyleTextColorV2] {
        if theme == .proDark {
            return slotKeys.map {
                ScoreboardStyleTextColorV2(slotKey: $0, colorMode: .manual, colorHex: "FFFFFF")
            }
        }
        if theme == .brb || theme == .wrb {
            return slotKeys.map {
                ScoreboardStyleTextColorV2(
                    slotKey: $0,
                    colorMode: .manual,
                    colorHex: $0 == .sideLeft ? "FF0000" : "1E5BFF"
                )
            }
        }
        // 复古主题是黑底绿字：AUTO 会在纯黑底上按对比度选白字，把主题的绿字吃掉，
        // 所以必须显式给手动色（与 `ScoreboardTheme.retro.foregroundHex` 一致）。
        if theme == .retro {
            return slotKeys.map {
                ScoreboardStyleTextColorV2(slotKey: $0, colorMode: .manual, colorHex: "00FF00")
            }
        }
        return slotKeys.map {
            ScoreboardStyleTextColorV2(slotKey: $0, colorMode: .auto, colorHex: "FFFFFF")
        }
    }

    /// 1:1 对齐安卓 defaultDoudizhuStyleProfileV2：三面板（左/中/右）+ 每槽位文字色。
    private static func doudizhuDefault(
        theme: ScoreboardTheme,
        capabilities: ScoreboardStyleEditCapabilities
    ) -> Self {
        let normalizedTheme = ScoreboardTheme.doudizhuNormalized(theme.rawValue)
        let leftPanel = normalizedTheme.leftPanelHex
        let centerPanel = normalizedTheme.centerPanelHex
        let rightPanel = normalizedTheme.rightPanelHex

        var profile = Self(
            themeCode: normalizedTheme.rawValue,
            team0Hex: leftPanel,
            team1Hex: rightPanel,
            centerHex: centerPanel,
            team0TextHex: "FFFFFF",
            team1TextHex: "FFFFFF",
            centerTextHex: "FFFFFF",
            foregroundHex: normalizedTheme.foregroundHex,
            backgroundHex: normalizedTheme.backgroundHex,
            autoContrast: false
        )
        profile.panels = [
            ScoreboardStylePanelV2(slotKey: .sideLeft, backgroundColorHex: leftPanel),
            ScoreboardStylePanelV2(slotKey: .sideCenter, backgroundColorHex: centerPanel),
            ScoreboardStylePanelV2(slotKey: .sideRight, backgroundColorHex: rightPanel)
        ]
        profile.elements = capabilities.elementKeys.map { key in
            ScoreboardStyleElementV2(
                elementKey: key,
                textColors: capabilities.slotKeys.map { slot in
                    doudizhuSlotTextColor(normalizedTheme.rawValue, slot: slot, elementKey: key)
                }
            )
        }
        profile.serverIndicatorColorHex = "30D158"
        // 同 genericDefault：nil = 队名跟随全局计分字体，不再钉死系统字体。
        profile.mirrorFlatTextFromElements()
        return profile
    }

    /// 斗地主主题的每槽位文字色（对齐安卓 doudizhuSlotTextColor）：
    /// 专业深色固定白字，ddz_brb/ddz_wrb 左红/中绿/右蓝，ddz_retro 主分绿，其余走 AUTO。
    private static func doudizhuSlotTextColor(
        _ themeCode: String,
        slot: ScoreboardStyleSlotKeyV2,
        elementKey: ScoreboardStyleElementKeyV2
    ) -> ScoreboardStyleTextColorV2 {
        let manual: Bool
        switch themeCode {
        case "ddz_classic":
            manual = slot == .sideCenter && (elementKey == .teamName || elementKey == .mainScore)
        case "ddz_pro_dark", "ddz_brb", "ddz_wrb":
            manual = elementKey == .teamName || elementKey == .mainScore
        case "ddz_retro":
            manual = elementKey == .mainScore
        default:
            manual = false
        }
        guard manual else {
            return ScoreboardStyleTextColorV2(slotKey: slot, colorMode: .auto, colorHex: "FFFFFF")
        }
        let color: String
        switch themeCode {
        case "ddz_classic", "ddz_pro_dark":
            color = "FFFFFF"
        case "ddz_retro":
            color = "4CAF50"
        case "ddz_wrb":
            switch slot {
            case .sideLeft: color = "FF0000"
            case .sideCenter: color = "1B5E20"
            default: color = "1E5BFF"
            }
        default: // ddz_brb
            switch slot {
            case .sideLeft: color = "FF0000"
            case .sideCenter: color = "34C759"
            default: color = "1E5BFF"
            }
        }
        return ScoreboardStyleTextColorV2(slotKey: slot, colorMode: .manual, colorHex: color)
    }

    private enum CodingKeys: String, CodingKey {
        case themeCode, team0Hex, team1Hex, centerHex
        case team0TextHex, team1TextHex, centerTextHex
        case foregroundHex, backgroundHex, autoContrast
        case panels, elements, nameFontCode, serverIndicatorHidden, serverIndicatorStyle, receiverIndicatorHidden, backdrop
        case serverIndicatorColorHex = "serverIndicatorColor"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        themeCode = try values.decodeIfPresent(String.self, forKey: .themeCode) ?? ScoreboardTheme.defaultTheme.rawValue
        team0Hex = try values.decode(String.self, forKey: .team0Hex)
        team1Hex = try values.decode(String.self, forKey: .team1Hex)
        centerHex = try values.decode(String.self, forKey: .centerHex)
        foregroundHex = try values.decodeIfPresent(String.self, forKey: .foregroundHex) ?? "FFFFFF"
        backgroundHex = try values.decodeIfPresent(String.self, forKey: .backgroundHex) ?? "000000"
        autoContrast = try values.decodeIfPresent(Bool.self, forKey: .autoContrast) ?? true
        team0TextHex = try values.decodeIfPresent(String.self, forKey: .team0TextHex) ?? foregroundHex
        team1TextHex = try values.decodeIfPresent(String.self, forKey: .team1TextHex) ?? foregroundHex
        centerTextHex = try values.decodeIfPresent(String.self, forKey: .centerTextHex) ?? foregroundHex
        panels = try values.decodeIfPresent([ScoreboardStylePanelV2].self, forKey: .panels)
        elements = try values.decodeIfPresent([ScoreboardStyleElementV2].self, forKey: .elements)
        serverIndicatorColorHex = try values.decodeIfPresent(String.self, forKey: .serverIndicatorColorHex)
        nameFontCode = try values.decodeIfPresent(String.self, forKey: .nameFontCode)
        serverIndicatorHidden = try values.decodeIfPresent(Bool.self, forKey: .serverIndicatorHidden) ?? false
        serverIndicatorStyle = try values.decodeIfPresent(String.self, forKey: .serverIndicatorStyle) == "sport" ? "sport" : "arrow"
        receiverIndicatorHidden = try values.decodeIfPresent(Bool.self, forKey: .receiverIndicatorHidden) ?? false
        backdrop = try values.decodeIfPresent(ScoreboardBackdrop.self, forKey: .backdrop)?.normalized()
    }

    init(
        themeCode: String,
        team0Hex: String,
        team1Hex: String,
        centerHex: String,
        team0TextHex: String,
        team1TextHex: String,
        centerTextHex: String,
        foregroundHex: String,
        backgroundHex: String,
        autoContrast: Bool,
        panels: [ScoreboardStylePanelV2]? = nil,
        elements: [ScoreboardStyleElementV2]? = nil,
        serverIndicatorColorHex: String? = nil
    ) {
        self.themeCode = themeCode
        self.team0Hex = team0Hex
        self.team1Hex = team1Hex
        self.centerHex = centerHex
        self.team0TextHex = team0TextHex
        self.team1TextHex = team1TextHex
        self.centerTextHex = centerTextHex
        self.foregroundHex = foregroundHex
        self.backgroundHex = backgroundHex
        self.autoContrast = autoContrast
        self.panels = panels
        self.elements = elements
        self.serverIndicatorColorHex = serverIndicatorColorHex
    }

    func color(for slot: ScoreboardStyleSlot) -> Color {
        switch slot {
        case .team0: return Color(hex: team0Hex)
        case .team1: return Color(hex: team1Hex)
        case .center: return Color(hex: centerHex)
        }
    }

    var foreground: Color { Color(hex: foregroundHex) }
    var background: Color { Color(hex: backgroundHex) }

    func textColor(for slot: ScoreboardStyleSlot) -> Color {
        Color(hex: resolvedTextHex(for: slot))
    }

    func resolvedTextHex(for slot: ScoreboardStyleSlot) -> String {
        let configured: String
        switch slot {
        case .team0: configured = team0TextHex
        case .team1: configured = team1TextHex
        case .center: configured = centerTextHex
        }
        guard autoContrast else { return configured }
        return resolvedAutoTextHex(forSlot: ScoreboardStyleSlotKeyV2.legacySlot(for: slot))
    }

    func panelHex(for slot: ScoreboardStyleSlot) -> String {
        switch slot {
        case .team0: team0Hex
        case .team1: team1Hex
        case .center: centerHex
        }
    }

    nonisolated static func normalizedHex(_ value: String) -> String? {
        let raw = value.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard raw.count == 6, raw.allSatisfy({ $0.isHexDigit }) else { return nil }
        return raw.uppercased()
    }

    static func autoTextHex(for background: String) -> String {
        guard let hex = normalizedHex(background), let value = Int(hex, radix: 16) else { return "FFFFFF" }
        func linear(_ channel: Int) -> Double {
            let component = Double(channel) / 255
            return component <= 0.03928 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear((value >> 16) & 0xFF)
            + 0.7152 * linear((value >> 8) & 0xFF)
            + 0.0722 * linear(value & 0xFF)
        let blackContrast = (luminance + 0.05) / 0.05
        let whiteContrast = 1.05 / (luminance + 0.05)
        return blackContrast > whiteContrast ? "111111" : "FFFFFF"
    }

    // MARK: V2 槽位化访问（编辑器/渲染桥接）

    /// 是否包含新编辑器写入的数据。
    var hasV2StyleData: Bool {
        panels != nil || elements != nil || serverIndicatorColorHex != nil
    }

    /// 面板背景：优先 V2 panels，缺失回落旧扁平字段。
    func slotBackgroundHex(_ slotKey: ScoreboardStyleSlotKeyV2) -> String {
        if let panel = panels?.first(where: { $0.slotKey == slotKey }) {
            return panel.backgroundColorHex
        }
        guard let legacy = slotKey.legacySlot else { return "000000" }
        return panelHex(for: legacy)
    }

    /// 专业深色（pro_dark / ddz_pro_dark）的**主题默认面板色**。
    /// 自动对比的「固定白字」只在面板仍是这里的深色时才成立：
    /// 用户把半区换成浅底后必须回到 WCAG 自动对比，否则白字贴在浅底上直接看不见
    /// （与安卓 isProDarkThemePanelColor / 鸿蒙同一口径）。
    nonisolated static let proDarkThemePanelHexes: Set<String> = ["972828", "8E2428", "155A9C", "15171A", "1B1B1F"]

    /// 该背景是否仍属于专业深色主题的深色默认面板。
    nonisolated static func isProDarkThemePanelHex(_ background: String) -> Bool {
        guard let normalized = normalizedHex(background) else { return false }
        return proDarkThemePanelHexes.contains(normalized)
    }

    /// 自动对比文字色（1:1 对齐安卓 resolvedAutoTextColor）：
    /// pro_dark 系且面板仍是主题深色时固定白字；default 主题左右面板等于主题基色时固定白字
    /// （纯红/纯蓝上 WCAG 数学会误选黑色，与主题设计不符）。
    func resolvedAutoTextHex(forSlot slotKey: ScoreboardStyleSlotKeyV2) -> String {
        let background = slotBackgroundHex(slotKey)
        if themeCode == "pro_dark" || themeCode == "ddz_pro_dark",
           Self.isProDarkThemePanelHex(background) {
            return "FFFFFF"
        }
        if themeCode == "default" || themeCode == "event_background" {
            let defaultBackground: String?
            switch slotKey {
            case .sideLeft: defaultBackground = panels == nil ? "FF3B30" : ScoreboardTheme.defaultTheme.leftPanelHex
            case .sideRight: defaultBackground = ScoreboardTheme.defaultTheme.rightPanelHex
            case .sideCenter: defaultBackground = panels == nil ? "4CAF50" : nil
            default: defaultBackground = nil
            }
            if let defaultBackground,
               Self.normalizedHex(background) == Self.normalizedHex(defaultBackground) {
                return "FFFFFF"
            }
        }
        return Self.autoTextHex(for: background)
    }

    /// 用 mainScore 元素的解析结果镜像旧扁平文字字段（默认样式构造辅助）。
    mutating func mirrorFlatTextFromElements() {
        func flatText(_ slotKey: ScoreboardStyleSlotKeyV2) -> String? {
            guard let color = elements?.first(where: { $0.elementKey == .mainScore })?
                .textColors.first(where: { $0.slotKey == slotKey }) else {
                return nil
            }
            return color.colorMode == .manual ? color.colorHex : resolvedAutoTextHex(forSlot: slotKey)
        }
        if let value = flatText(.sideLeft) { team0TextHex = value }
        if let value = flatText(.sideRight) { team1TextHex = value }
        if let value = flatText(.sideCenter) { centerTextHex = value }
    }

    /// 元素文字色解析：元素 manual 色优先；auto/缺失回落旧扁平 auto 对比。
    func resolvedElementTextHex(
        _ elementKey: ScoreboardStyleElementKeyV2,
        slotKey: ScoreboardStyleSlotKeyV2
    ) -> String {
        if let entry = elements?.first(where: { $0.elementKey == elementKey }),
           let color = entry.textColors.first(where: { $0.slotKey == slotKey }) {
            switch color.colorMode {
            case .manual:
                return color.colorHex
            case .auto:
                return resolvedAutoTextHex(forSlot: slotKey)
            }
        }
        guard let legacy = slotKey.legacySlot else {
            return resolvedAutoTextHex(forSlot: slotKey)
        }
        return resolvedTextHex(for: legacy)
    }

    /// 斯诺克抬头取中间槽位；未配置时保留渲染端原有的白色回落。
    func resolvedMatchTitleTextHex() -> String {
        let configured = elements?.first(where: { $0.elementKey == .matchTitle })?
            .textColors.contains(where: { $0.slotKey == .sideCenter }) == true
        return configured ? resolvedElementTextHex(.matchTitle, slotKey: .sideCenter) : "FFFFFF"
    }

    /// 保存检查与画布使用同一颜色；全局抬头覆盖的所有背景都要检查，每个元素只报告一次。
    func lowContrastTextTargets(
        _ capabilities: ScoreboardStyleEditCapabilities
    ) -> [(elementKey: ScoreboardStyleElementKeyV2, slotKey: ScoreboardStyleSlotKeyV2)] {
        let slots: [ScoreboardStyleSlotKeyV2] = capabilities.slotKeys.isEmpty
            ? [.sideLeft, .sideRight] : capabilities.slotKeys
        return capabilities.elementKeys.compactMap { key in
            let global = capabilities.globalElementKeys.contains(key)
            guard let slot = slots.first(where: { candidate in
                let color = global ? resolvedMatchTitleTextHex()
                    : resolvedElementTextHex(key, slotKey: candidate)
                return !ScoreboardStyleColorMath.isReadableTextColor(color, on: slotBackgroundHex(candidate))
            }) else { return nil }
            return (key, slot)
        }
    }

    /// 指定元素在指定槽位是否有手动色（供投屏/同步端逐元素配色）。
    func elementHasManualColor(
        _ elementKey: ScoreboardStyleElementKeyV2,
        slotKey: ScoreboardStyleSlotKeyV2
    ) -> Bool {
        guard let color = elements?.first(where: { $0.elementKey == elementKey })?
            .textColors.first(where: { $0.slotKey == slotKey }) else {
            return false
        }
        return color.colorMode == .manual
    }

    /// 设置面板背景；同时镜像旧扁平字段，保证未切换的旧渲染路径立即生效。
    func withPanelBackground(_ hex: String, for slotKey: ScoreboardStyleSlotKeyV2) -> Self {
        var copy = self
        let normalized = Self.normalizedHex(hex) ?? "FFFFFF"
        var list = copy.panels ?? []
        if let index = list.firstIndex(where: { $0.slotKey == slotKey }) {
            list[index].backgroundColorHex = normalized
        } else {
            list.append(ScoreboardStylePanelV2(slotKey: slotKey, backgroundColorHex: normalized))
        }
        copy.panels = list
        switch slotKey.legacySlot {
        case .team0: copy.team0Hex = normalized
        case .team1: copy.team1Hex = normalized
        case .center: copy.centerHex = normalized
        case .none: break
        }
        return copy
    }

    /// 设置元素在槽位上的文字颜色。
    func withElementTextColor(
        _ elementKey: ScoreboardStyleElementKeyV2,
        slotKey: ScoreboardStyleSlotKeyV2,
        mode: ScoreboardStyleColorModeV2,
        colorHex: String
    ) -> Self {
        var copy = self
        let normalized = Self.normalizedHex(colorHex) ?? "FFFFFF"
        var list = copy.elements ?? []
        let newColor = ScoreboardStyleTextColorV2(slotKey: slotKey, colorMode: mode, colorHex: normalized)
        guard let index = list.firstIndex(where: { $0.elementKey == elementKey }) else {
            list.append(ScoreboardStyleElementV2(elementKey: elementKey, textColors: [newColor]))
            copy.elements = list
            return copy
        }
        var colors = list[index].textColors
        if let colorIndex = colors.firstIndex(where: { $0.slotKey == slotKey }) {
            colors[colorIndex] = newColor
        } else {
            colors.append(newColor)
        }
        list[index].textColors = colors
        copy.elements = list
        return copy
    }

    /// 把元素文字配置传播到同侧其余元素（对齐安卓 applyTextColorToSameSide）。
    func applyingTextColorToSameSide(
        elementKey: ScoreboardStyleElementKeyV2,
        slotKey: ScoreboardStyleSlotKeyV2,
        capabilities: ScoreboardStyleEditCapabilities
    ) -> Self {
        guard let source = elements?.first(where: { $0.elementKey == elementKey })?
            .textColors.first(where: { $0.slotKey == slotKey }) else {
            return self
        }
        var copy = self
        for key in capabilities.sideElementKeys where key != elementKey {
            copy = copy.withElementTextColor(
                key,
                slotKey: slotKey,
                mode: source.colorMode,
                colorHex: source.colorHex
            )
        }
        return copy
    }

    /// 归一化：丢弃非法色值/空配置（保存前调用，对齐安卓 normalizeScoreboardStyleProfileV2）。
    func normalized() -> Self {
        var copy = self
        copy.nameFontCode = ScoreboardNameFont.normalized(nameFontCode)
        copy.backdrop = backdrop?.normalized()
        if var list = copy.panels {
            list = list.compactMap { panel in
                guard let hex = Self.normalizedHex(panel.backgroundColorHex) else { return nil }
                var cleaned = panel
                cleaned.backgroundColorHex = hex
                return cleaned
            }
            copy.panels = list.isEmpty ? nil : list
        }
        if var list = copy.elements {
            list = list.compactMap { entry in
                var cleaned = entry
                cleaned.textColors = entry.textColors.compactMap { color in
                    guard let hex = Self.normalizedHex(color.colorHex) else { return nil }
                    var cleanedColor = color
                    cleanedColor.colorHex = hex
                    return cleanedColor
                }
                return cleaned.textColors.isEmpty ? nil : cleaned
            }
            copy.elements = list.isEmpty ? nil : list
        }
        if let indicator = copy.serverIndicatorColorHex {
            copy.serverIndicatorColorHex = Self.normalizedHex(indicator)
        }
        return copy
    }
}

nonisolated enum ScoreboardStyleSlot: String, Codable, Sendable {
    case team0
    case team1
    case center
}

// MARK: - V2 槽位化样式模型（对齐安卓 ScoreboardStyleV2.kt）

/// camelCase ↔ snake_case（sideLeft ↔ side_left），兼容安卓 JSON 双写法。
private extension String {
    var snakeCased: String {
        map { $0.isUppercase ? "_\($0.lowercased())" : String($0) }.joined()
    }

    var camelCased: String {
        let parts = split(separator: "_", omittingEmptySubsequences: true)
        guard let first = parts.first else { return self }
        return parts.dropFirst().reduce(String(first)) {
            $0 + $1.prefix(1).uppercased() + $1.dropFirst()
        }
    }
}

/// 视觉槽位：双侧 + 中间（斗地主等）+ 多人布局 player_N。字符串与安卓互通。
nonisolated enum ScoreboardStyleSlotKeyV2: String, Codable, Sendable, CaseIterable {
    case sideLeft = "side_left"
    case sideCenter = "side_center"
    case sideRight = "side_right"
    case player0 = "player_0"
    case player1 = "player_1"
    case player2 = "player_2"
    case player3 = "player_3"
    case player4 = "player_4"
    case player5 = "player_5"
    case player6 = "player_6"
    case player7 = "player_7"
    case player8 = "player_8"

    /// 兼容安卓 camelCase / snake_case 双写法（sideLeft ↔ side_left）。
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        if let value = Self.flexible(raw) {
            self = value
        } else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath,
                debugDescription: "Unknown style slot key: \(raw)"
            ))
        }
    }

    nonisolated static func flexible(_ raw: String) -> Self? {
        if let value = Self(rawValue: raw) { return value }
        return Self(rawValue: raw.snakeCased)
    }

    /// 双侧槽位到既有 ScoreboardStyleSlot 的映射（渲染兼容旧扁平字段）。
    var legacySlot: ScoreboardStyleSlot? {
        switch self {
        case .sideLeft: return .team0
        case .sideRight: return .team1
        case .sideCenter: return .center
        default: return nil
        }
    }

    static func legacySlot(for slot: ScoreboardStyleSlot) -> Self {
        switch slot {
        case .team0: return .sideLeft
        case .team1: return .sideRight
        case .center: return .sideCenter
        }
    }
}

/// 可定制文字元素（对齐安卓 ScoreboardStyleElementKey）。
nonisolated enum ScoreboardStyleElementKeyV2: String, Codable, Sendable, CaseIterable {
    case matchTitle
    case teamName
    case playerName
    case mainScore
    case setScore
    case gameScore
    case setGameScore

    /// 兼容安卓 snake_case JSON（main_score ↔ mainScore）。
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        if let value = Self(rawValue: raw) {
            self = value
        } else if let value = Self(rawValue: raw.camelCased) {
            self = value
        } else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath,
                debugDescription: "Unknown style element key: \(raw)"
            ))
        }
    }
}

nonisolated enum ScoreboardStyleColorModeV2: String, Codable, Sendable {
    case auto
    case manual
}

/// 某元素在某个槽位上的文字颜色配置。
nonisolated struct ScoreboardStyleTextColorV2: Codable, Equatable, Sendable {
    var slotKey: ScoreboardStyleSlotKeyV2
    var colorMode: ScoreboardStyleColorModeV2
    /// colorMode == manual 时生效（不带 # 的 6 位大写 hex）。
    var colorHex: String

    init(slotKey: ScoreboardStyleSlotKeyV2, colorMode: ScoreboardStyleColorModeV2, colorHex: String) {
        self.slotKey = slotKey
        self.colorMode = colorMode
        self.colorHex = colorHex
    }

    private enum CodingKeys: String, CodingKey {
        case slotKey
        case colorMode
        case colorHex
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        slotKey = (try? values.decode(ScoreboardStyleSlotKeyV2.self, forKey: .slotKey)) ?? .sideLeft
        colorMode = (try? values.decode(ScoreboardStyleColorModeV2.self, forKey: .colorMode)) ?? .auto
        // 非法色值保留原样，交由 normalized() 统一清洗（对齐安卓 normalize 行为）。
        colorHex = (try? values.decodeIfPresent(String.self, forKey: .colorHex)) ?? "FFFFFF"
    }
}

nonisolated struct ScoreboardStylePanelV2: Codable, Equatable, Sendable {
    var slotKey: ScoreboardStyleSlotKeyV2
    var backgroundColorHex: String

    private enum CodingKeys: String, CodingKey {
        case slotKey
        case backgroundColorHex = "backgroundColor"
    }
}

nonisolated struct ScoreboardStyleElementV2: Codable, Equatable, Sendable {
    var elementKey: ScoreboardStyleElementKeyV2
    var textColors: [ScoreboardStyleTextColorV2]
}

/// 编辑能力（对齐安卓 ScoreboardStyleEditCapabilities）：按项目声明可编辑元素/槽位。
nonisolated struct ScoreboardStyleEditCapabilities: Sendable, Equatable {
    var elementKeys: [ScoreboardStyleElementKeyV2]
    var slotKeys: [ScoreboardStyleSlotKeyV2]
    var supportsServerIndicator: Bool
    /// 乒乓球双打接发人球拍标记（对齐鸿蒙 supportsReceiverIndicator）。
    var supportsReceiverIndicator: Bool = false
    var supportsTheme: Bool
    var supportsFont: Bool
    /// 跨槽位全局元素（如斯诺克 matchTitle），取色/传播时同时写左右。
    var globalElementKeys: Set<ScoreboardStyleElementKeyV2>

    var hasEditableBackground: Bool { !slotKeys.isEmpty }
    var sideElementKeys: [ScoreboardStyleElementKeyV2] {
        elementKeys.filter { !globalElementKeys.contains($0) }
    }
    func canEditBackground(_ slotKey: ScoreboardStyleSlotKeyV2) -> Bool {
        slotKeys.contains(slotKey)
    }

    static func capabilities(
        elementKeys: [ScoreboardStyleElementKeyV2],
        slotKeys: [ScoreboardStyleSlotKeyV2] = [.sideLeft, .sideRight],
        supportsServerIndicator: Bool = true,
        supportsReceiverIndicator: Bool = false,
        supportsTheme: Bool = true,
        supportsFont: Bool = true,
        globalElementKeys: Set<ScoreboardStyleElementKeyV2> = []
    ) -> Self {
        Self(
            elementKeys: elementKeys,
            slotKeys: slotKeys,
            supportsServerIndicator: supportsServerIndicator,
            supportsReceiverIndicator: supportsReceiverIndicator,
            supportsTheme: supportsTheme,
            supportsFont: supportsFont,
            globalElementKeys: globalElementKeys
        )
    }
}

/// 能力注册表：key = ScoreboardStyleID rawValue（单双打各自独立），1:1 对齐安卓 ScoreboardStyleV2Registry。
nonisolated enum ScoreboardStyleV2Registry {
    private static let setBased: [ScoreboardStyleElementKeyV2] = [.teamName, .mainScore, .setScore]
    private static let plain: [ScoreboardStyleElementKeyV2] = [.teamName, .mainScore]
    private static let doubles: [ScoreboardStyleElementKeyV2] = [.playerName, .mainScore, .setGameScore]
    private static let tennis: [ScoreboardStyleElementKeyV2] = [.teamName, .mainScore, .gameScore, .setScore]
    private static let flexibleSinglesAndDoubles: [ScoreboardStyleElementKeyV2] =
        [.teamName, .playerName, .mainScore, .gameScore, .setScore, .setGameScore]
    private static let setBasedOrDoubles: [ScoreboardStyleElementKeyV2] =
        [.teamName, .playerName, .mainScore, .setScore, .setGameScore]

    private static let capabilities: [String: ScoreboardStyleEditCapabilities] = {
        var map: [String: ScoreboardStyleEditCapabilities] = [:]
        for identifier in [
            "pingpong", "badminton", "volleyball", "air_volleyball",
            "beach_volleyball", "squash", "pickleball", "foosball"
        ] {
            map[identifier] = .capabilities(elementKeys: setBased)
        }
        map["shuttlecock"] = .capabilities(elementKeys: setBasedOrDoubles, supportsServerIndicator: false)
        map["doudizhu"] = .capabilities(
            elementKeys: plain,
            slotKeys: [.sideLeft, .sideCenter, .sideRight],
            supportsServerIndicator: false
        )
        for identifier in [
            "pingpong_doubles", "badminton_doubles", "tennis_doubles",
            "pickleball_doubles", "padel", "foosball_doubles"
        ] {
            map[identifier] = .capabilities(elementKeys: doubles)
        }
        // 只有乒乓球双打画接发人球拍；其余双打不声明该能力（与鸿蒙能力表一致）。
        map["pingpong_doubles"] = .capabilities(
            elementKeys: doubles,
            supportsReceiverIndicator: true
        )
        map["soft_tennis"] = .capabilities(elementKeys: flexibleSinglesAndDoubles)
        map["tennis"] = .capabilities(elementKeys: tennis)
        map["archery_dual"] = .capabilities(elementKeys: setBased)
        map["snooker"] = .capabilities(
            elementKeys: [.matchTitle] + setBased,
            globalElementKeys: [.matchTitle]
        )
        map["guandan"] = .capabilities(elementKeys: plain)
        map["shengji"] = .capabilities(elementKeys: plain)
        for identifier in [
            "billiards", "football", "football_5v5", "boxing", "eight_ball", "simple_score",
            "basketball", "three_basketball"
        ] {
            map[identifier] = .capabilities(elementKeys: plain, supportsServerIndicator: false)
        }
        return map
    }()

    static func capabilities(for styleID: ScoreboardStyleID) -> ScoreboardStyleEditCapabilities? {
        capabilities[styleID.rawValue]
    }

    static func isEnabled(_ styleID: ScoreboardStyleID) -> Bool {
        capabilities[styleID.rawValue] != nil
    }

    static var enabledStyleIDs: Set<ScoreboardStyleID> {
        Set(capabilities.keys.map(ScoreboardStyleID.init(rawValue:)))
    }
}

/// 颜色数学（对齐安卓 ScoreboardStyleColorMath.kt）。
nonisolated enum ScoreboardStyleColorMath {
    /// WCAG 对比度（0...21）。
    static func contrastRatio(_ hexA: String, _ hexB: String) -> Double {
        func luminance(_ hex: String) -> Double? {
            guard let value = ScoreboardStyleProfileV2.normalizedHex(hex).flatMap({ Int($0, radix: 16) }) else {
                return nil
            }
            func linear(_ channel: Int) -> Double {
                let component = Double(channel) / 255
                return component <= 0.03928 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear((value >> 16) & 0xFF)
                + 0.7152 * linear((value >> 8) & 0xFF)
                + 0.0722 * linear(value & 0xFF)
        }
        guard let la = luminance(hexA), let lb = luminance(hexB) else { return 1 }
        let lighter = max(la, lb), darker = min(la, lb)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// 元素面板红字警示阈值（安卓 styleIsReadableTextColor）。
    static func isReadableTextColor(_ textHex: String, on backgroundHex: String) -> Bool {
        contrastRatio(textHex, backgroundHex) >= 3.0
    }

    struct HSV {
        var hue: Double // 0...360
        var saturation: Double // 0...1
        var value: Double // 0...1
    }

    static func hsvToHex(_ hsv: HSV) -> String {
        let h = (hsv.hue.truncatingRemainder(dividingBy: 360) + 360)
            .truncatingRemainder(dividingBy: 360) / 60
        let s = min(max(hsv.saturation, 0), 1)
        let v = min(max(hsv.value, 0), 1)
        let c = v * s
        let x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1))
        let m = v - c
        let rgb: [Double]
        switch h {
        case 0..<1: rgb = [c, x, 0]
        case 1..<2: rgb = [x, c, 0]
        case 2..<3: rgb = [0, c, x]
        case 3..<4: rgb = [0, x, c]
        case 4..<5: rgb = [x, 0, c]
        default: rgb = [c, 0, x]
        }
        let hex = rgb.map { String(Int(round(($0 + m) * 255)), radix: 16) }
            .map { $0.count == 1 ? "0" + $0 : $0 }
            .joined()
        return hex.uppercased()
    }

    static func colorToHsv(_ hex: String) -> HSV? {
        guard let value = ScoreboardStyleProfileV2.normalizedHex(hex).flatMap({ Int($0, radix: 16) }) else {
            return nil
        }
        let r = Double((value >> 16) & 0xFF) / 255
        let g = Double((value >> 8) & 0xFF) / 255
        let b = Double(value & 0xFF) / 255
        let maxValue = max(r, g, b), minValue = min(r, g, b)
        let delta = maxValue - minValue
        let hue: Double
        if delta == 0 {
            hue = 0
        } else if maxValue == r {
            hue = 60 * (((g - b) / delta).truncatingRemainder(dividingBy: 6))
        } else if maxValue == g {
            hue = 60 * ((b - r) / delta + 2)
        } else {
            hue = 60 * ((r - g) / delta + 4)
        }
        return HSV(
            hue: hue < 0 ? hue + 360 : hue,
            saturation: maxValue == 0 ? 0 : delta / maxValue,
            value: maxValue
        )
    }

    /// 色轮坐标 → hex：中心白、边缘饱和，角度即色相。pointX/pointY 相对半径归一（-1...1）。
    static func colorWheelPointToHex(pointX: Double, pointY: Double) -> String {
        let distance = sqrt(pointX * pointX + pointY * pointY)
        let normalized = min(distance, 1)
        var hue = atan2(pointY, pointX) * 180 / .pi
        if hue < 0 { hue += 360 }
        return hsvToHex(HSV(hue: hue, saturation: normalized, value: 1))
    }

    /// 线性插值两个 hex（t = 0...1）。
    static func mixHex(_ from: String, _ to: String, t: Double) -> String? {
        guard let a = ScoreboardStyleProfileV2.normalizedHex(from).flatMap({ Int($0, radix: 16) }),
              let b = ScoreboardStyleProfileV2.normalizedHex(to).flatMap({ Int($0, radix: 16) }) else {
            return nil
        }
        let clamped = min(max(t, 0), 1)
        func mix(_ shift: Int) -> Int {
            let ca = Double((a >> shift) & 0xFF)
            let cb = Double((b >> shift) & 0xFF)
            return Int(round(ca + (cb - ca) * clamped))
        }
        let hex = String(max(min(mix(16), 255), 0), radix: 16).leftPaddedTo(2)
            + String(max(min(mix(8), 255), 0), radix: 16).leftPaddedTo(2)
            + String(max(min(mix(0), 255), 0), radix: 16).leftPaddedTo(2)
        return hex.uppercased()
    }
}

private extension String {
    /// "f" → "0f"，用于拼 RGB hex。
    func leftPaddedTo(_ length: Int) -> String {
        count >= length ? self : String(repeating: "0", count: length - count) + self
    }
}
