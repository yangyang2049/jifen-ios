import AVFoundation
import Foundation
import ScoreCore

/// A popup needs an enabled voice control and at least one visible option.
enum SportsVoiceOptionsPolicy {
    static func canPresent(isVoiceControl: Bool, isVoiceEnabled: Bool, hasServeOption: Bool, appLanguage: String) -> Bool {
        isVoiceControl && isVoiceEnabled && (hasServeOption || appLanguage.hasPrefix("zh"))
    }
}

/// Application language, rather than the device's region, determines spoken content.
/// 播报语言偏好(voiceAnnouncementLanguage)显式选择 zh-CN/en-US 时覆盖 App 语言。
enum SportsVoiceSupport {
    static var localization: String { Bundle.main.preferredLocalizations.first ?? "en" }
    static var language: SportsVoiceLanguage? {
        if let override = UserDefaults.standard.string(forKey: "voiceAnnouncementLanguage"),
           override == "zh-CN" || override == "en-US" {
            let key = override == "zh-CN" ? "zh-Hans" : "en"
            if let match = SportsVoiceLanguage.resolve(localization: key, iosMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion) {
                return match
            }
        }
        return SportsVoiceLanguage.resolve(localization: localization, iosMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
    }

    /// "zh-CN"/"en-US" 当前生效值:显式偏好优先,未手动选择时跟随 App 语言。
    static var effectiveAnnouncementLanguageCode: String {
        let override = UserDefaults.standard.string(forKey: "voiceAnnouncementLanguage") ?? "auto"
        if override == "zh-CN" || override == "en-US" { return override }
        return localization.hasPrefix("zh") ? "zh-CN" : "en-US"
    }
    static var isSupported: Bool { language != nil }

    static func voice(for language: SportsVoiceLanguage) -> AVSpeechSynthesisVoice? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-UITestSportsVoiceMissing") { return nil }
        #endif
        // 全量语音列表首次读取可能阻塞。先请求精确地区的语音，缺失时再按原规则匹配。
        if let preferred = AVSpeechSynthesisVoice(language: language.speechLocale),
           preferred.language == language.speechLocale { return preferred }
        let voices = AVSpeechSynthesisVoice.speechVoices()
        guard let matched = language.matchedVoiceLanguage(in: voices.map(\.language)) else { return nil }
        // Apple's locale initializer respects its selected/default voice. Verify its region.
        if let preferred = AVSpeechSynthesisVoice(language: matched), preferred.language == matched { return preferred }
        return voices.first { $0.language == matched }
    }

    static func template(_ key: String, language: SportsVoiceLanguage) -> String? {
        guard let path = Bundle.main.path(forResource: language.localization, ofType: "lproj"),
              let bundle = Bundle(path: path) else { return nil }
        let missing = "__SPORTS_VOICE_MISSING__"
        let value = bundle.localizedString(forKey: key, value: missing, table: "ScoreVoice")
        return value == missing ? nil : value
    }

    static func message(_ payload: VoiceAnnouncementPayload, language: SportsVoiceLanguage, announceServer: Bool = false) -> String? {
        // 英文播报时名字罗马化,避免中文队名/选手名在英文语音里被跳过或乱读。
        let effectivePayload = language.speechLocale.hasPrefix("en") ? NameTransliteration.romanized(payload) : payload
        // 关闭发球方播报时，英文乒乓球开局也只报比分。
        let scoreOnlyOpening = !announceServer && language.localization == "en"
            && [.pingpong, .pingpongDoubles].contains(payload.gameType) && payload.phase == .opening
        let message = scoreOnlyOpening
            ? VoiceAnnouncementMessage.phrase("pingpong.love.all", [])
            : LocalizedVoiceAnnouncementBuilder.buildReviewed(effectivePayload, localization: language.localization)
        guard let line = message.render(
            locale: Locale(identifier: language.speechLocale),
            template: { template($0, language: language) }
        ) else { return nil }
        guard announceServer, [.pingpong, .pingpongDoubles].contains(payload.gameType),
              [.opening, .scoreChange, .breakResume].contains(payload.phase),
              let side = payload.serverSide, !line.isEmpty else { return line }
        let name = effectivePayload.serverName.flatMap { $0.isEmpty ? nil : $0 }
            ?? (side == .left ? effectivePayload.leftTeamName : effectivePayload.rightTeamName)
        guard !name.isEmpty else { return line }
        if payload.phase == .opening {
            let rule = pingpongServeRule(pointsPerSet: effectivePayload.pointsPerSet, everyFive: effectivePayload.pingPongServeEveryFive == true, localization: language.localization)
            if ["zh-Hans", "zh-Hant"].contains(language.localization) {
                let base = VoiceAnnouncementMessage.phrase("%1$@发球，0比0", [.verbatim(name)]).render(
                    locale: Locale(identifier: language.speechLocale),
                    template: { template($0, language: language) }
                ) ?? line
                return rule.map { "\(base)，\($0)" } ?? base
            }
            if language.localization == "en" {
                // 英文开场白已包含发球方（"<name> to serve, love all"），只追加换发说明。
                return rule.map { "\(line), \($0)" } ?? line
            }
        }
        return VoiceAnnouncementMessage.phrase("%1$@. %2$@ to serve", [.verbatim(line), .verbatim(name)]).render(
            locale: Locale(identifier: language.speechLocale),
            template: { template($0, language: language) }
        )
    }

    /// 乒乓球开局换发说明：21 分制可选每 5 分换发，其余每 2 分换发。
    /// 仅对简中/繁中/英文播报，其他语言保持原有开场白，避免新增未翻译的模板键。
    private static func pingpongServeRule(pointsPerSet: Int?, everyFive: Bool, localization: String) -> String? {
        guard let pointsPerSet, pointsPerSet > 0 else { return nil }
        let interval = pingPongServeInterval(pointsPerSet, everyFive: everyFive)
        switch localization {
        case "zh-Hans": return "每\(interval)分换发"
        case "zh-Hant": return "每\(interval)分換發"
        case "en": return "change serve every \(interval) points"
        default: return nil
        }
    }
}

extension Notification.Name {
    static let sportsVoiceNeedsDownload = Notification.Name("sportsVoiceNeedsDownload")
}
