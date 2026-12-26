import Foundation

/// Shared rules for the lifetime-member card, daily poster and New Year receipt.
/// Mirrors the HarmonyOS 3.7 `weekendMembershipPolicy` / `dailyPoster` helpers while
/// keeping the iOS StoreKit quote as the only price source.
nonisolated enum LifetimeMemberCampaign {
    static let newYearCampaign = "new-year-2027"
    /// The legacy artwork bakes in `¥20.27`, which is not the iOS App Store price.
    /// The renderer covers that price row and redraws it from the StoreKit quote.
    static let newYearArtworkPrice = "¥20.27"
    static let newYearRegularYuan = 48
    static let newYearStart = beijingDate(year: 2026, month: 12, day: 25)
    static let newYearEnd = beijingDate(year: 2027, month: 1, day: 4)
    static let receiptSources: Set<String> = ["vip_checkout", "guide_checkout", "weekend_checkout"]
    static let posterSources: Set<String> = ["member_center", "me_tab"]

    static func beijingDate(year: Int, month: Int, day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 0, minute: 0, second: 0))!
    }

    static func isNewYearWindow(_ now: Date) -> Bool {
        now >= newYearStart && now < newYearEnd
    }

    static func beijingDay(_ now: Date) -> Int {
        let offset: TimeInterval = 8 * 60 * 60
        return Int(floor((now.timeIntervalSince1970 + offset) / 86_400))
    }

    static func daysRemaining(_ now: Date) -> Int {
        max(0, beijingDay(newYearEnd) - beijingDay(now))
    }

    /// 北京时间口径的横幅截止提示（对齐鸿蒙 `newYearBannerDeadline`）。
    static func bannerDeadline(days: Int) -> String {
        if days <= 0 { return "" }
        if days == 1 { return "今晚结束" }
        if days <= 3 { return "仅剩 \(days) 天" }
        return "1 月 3 日结束"
    }

    static func hasNewYearDiscount(price: String) -> Bool {
        let trimmed = price.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.hasPrefix("¥") || trimmed.hasPrefix("￥") ? String(trimmed.dropFirst()) : trimmed
        guard let amount = Double(digits.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        return amount > 0 && amount < Double(newYearRegularYuan)
    }

    /// The dated poster can only be shown for a confirmed new-order quote while the
    /// Beijing-time campaign runs. Its price row is repainted with the quoted price,
    /// so the quote (not the legacy artwork) is the only advertised price.
    static func canShowNewYearPoster(confirmed: Bool, price: String, now: Date) -> Bool {
        confirmed && displayAmount(price) != nil && isNewYearWindow(now)
    }

    /// Positive numeric amount from a formatted StoreKit display price (`¥20.00`, `$19.99`).
    static func displayAmount(_ price: String) -> Double? {
        let trimmed = price.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var cleaned = ""
        for scalar in trimmed.unicodeScalars {
            if CharacterSet.decimalDigits.contains(scalar) || scalar == "." || scalar == "," {
                cleaned.unicodeScalars.append(scalar)
            }
        }
        guard !cleaned.isEmpty else { return nil }
        if cleaned.contains(".") {
            // Period is the decimal mark; commas are grouping separators.
            cleaned = cleaned.replacingOccurrences(of: ",", with: "")
            var result = ""
            var sawDot = false
            for character in cleaned {
                if character == "." {
                    if sawDot { continue }
                    sawDot = true
                }
                result.append(character)
            }
            cleaned = result
        } else if cleaned.contains(",") {
            let parts = cleaned.split(separator: ",", omittingEmptySubsequences: false)
            if parts.count == 2, parts[1].count == 2 {
                cleaned = "\(parts[0]).\(parts[1])"
            } else {
                cleaned = cleaned.replacingOccurrences(of: ",", with: "")
            }
        }
        guard let amount = Double(cleaned), amount.isFinite, amount > 0 else { return nil }
        return amount
    }

    /// Only verified new-order receipts from checkout entries may promote the offer.
    static func isNewYearReceiptShare(source: String, offer: Bool, now: Date) -> Bool {
        offer && isNewYearWindow(now) && receiptSources.contains(source)
    }

    /// Simplified Chinese only: `zh`, `zh-Hans`, `zh-CN`, `zh-SG`, but not Hant/TW/HK/MO.
    static func supportsPresentation(language: String) -> Bool {
        let normalized = language.lowercased().replacingOccurrences(of: "_", with: "-")
        guard normalized == "zh" || normalized.hasPrefix("zh-") else { return false }
        if normalized.contains("hant") { return false }
        let regions = ["-tw", "-hk", "-mo"]
        return !regions.contains { normalized == String($0.dropFirst()) || normalized.contains($0) }
    }

    @MainActor
    static func presentationEnabled(bundle: Bundle = .main) -> Bool {
        supportsPresentation(language: bundle.preferredLocalizations.first ?? "en")
    }
}

/// Pure decision table for the post-purchase receipt and its optional campaign poster.
nonisolated enum LifetimePurchaseOutcome: Equatable, Sendable {
    case purchased(productID: String, isNewOrder: Bool)
    case restored
    case alreadyMember
    case cancelled
    case pending
    case failed
}

/// A re-confirmed local StoreKit quote that authorises the campaign poster.
nonisolated struct LifetimePromotionQuote: Equatable, Sendable {
    let price: String
    let regular: String
    let validUntil: Date
}

nonisolated enum LifetimeReceiptPolicy {
    static let lifetimeProductID = "iscoreboard_lifetime_vip"

    static func shouldShowReceipt(
        outcome: LifetimePurchaseOutcome,
        presentationEnabled: Bool
    ) -> Bool {
        guard presentationEnabled else { return false }
        guard case .purchased(let productID, let isNewOrder) = outcome else { return false }
        return isNewOrder && productID == lifetimeProductID
    }

    static func allowsPromoPoster(confirmed: Bool, displayedPrice: String, now: Date) -> Bool {
        LifetimeMemberCampaign.canShowNewYearPoster(confirmed: confirmed, price: displayedPrice, now: now)
    }

    /// Promo poster is only valid for a short confirmed window; after it expires the
    /// quote must be re-confirmed before export or the overlay falls back to daily.
    static func promoValidity(confirmedAt: Date, now: Date, windowEnd: Date = LifetimeMemberCampaign.newYearEnd) -> Date? {
        guard confirmedAt <= now, now < windowEnd else { return nil }
        return min(windowEnd, confirmedAt.addingTimeInterval(60))
    }

    static func isQuoteExpired(validUntil: Date?, now: Date) -> Bool {
        guard let validUntil else { return true }
        return !LifetimeMemberCampaign.isNewYearWindow(now) || now >= validUntil
    }
}

nonisolated enum LifetimeSaveDecision: Equatable {
    case save
    case requestPermission
    case permissionDenied

    static func resolve(status: ScreenshotPhotoLibraryAccess) -> LifetimeSaveDecision {
        switch status {
        case .allowed: return .save
        case .notDetermined: return .requestPermission
        case .denied: return .permissionDenied
        }
    }
}

nonisolated enum LifetimeShareResult: String {
    case entryView = "entry_view"
    case receiptView = "receipt_view"
    case posterView = "poster_view"
    case saved
    case sharePanel = "share_panel"
    case saveFailed = "save_failed"
    case shareFailed = "share_failed"
}

@MainActor
enum LifetimeShareAnalytics {
    static let contentType = "lifetime_share"

    static func track(source: String, promo: Bool, result: LifetimeShareResult) {
        AppAnalytics.track(.selectContent, parameters: [
            .sourcePage: .string(source),
            .contentType: .string(contentType),
            .itemID: .string(promo ? LifetimeMemberCampaign.newYearCampaign : "daily"),
            .result: .string(result.rawValue)
        ])
    }
}

/// Deduplicates one exposure per overlay/panel presentation.
@MainActor
final class LifetimeShareImpression {
    private var consumed: Set<String> = []

    func consume(_ key: String) -> Bool {
        consumed.insert(key).inserted
    }
}

/// Pure project/headline/score rules for the daily poster (mirrors `helpers/dailyPoster.ts`).
nonisolated struct LifetimePosterProject: Equatable, Sendable {
    let game: GameType
    let assetName: String
    let count: Int
    let first: Int
}

nonisolated enum LifetimePosterPolicy {
    static let defaultGames: [GameType] = [.basketball, .badminton]

    static func assetName(for game: GameType) -> String {
        AppCatalogIconAssets.game(game)
    }

    static func projects(games: [GameType]) -> [LifetimePosterProject] {
        var groups: [LifetimePosterProject] = []
        var frequency: [GameType: Int] = [:]
        for (index, game) in games.enumerated() {
            let asset = assetName(for: game)
            let count = (frequency[game] ?? 0) + 1
            frequency[game] = count
            if let groupIndex = groups.firstIndex(where: { $0.assetName == asset }) {
                var group = groups[groupIndex]
                group = LifetimePosterProject(game: group.game, assetName: group.assetName,
                                              count: group.count + 1, first: group.first)
                if count > (frequency[group.game] ?? 0) { group = LifetimePosterProject(game: game, assetName: asset, count: group.count, first: group.first) }
                groups[groupIndex] = group
            } else {
                groups.append(LifetimePosterProject(game: game, assetName: asset, count: 1, first: index))
            }
        }
        return Array(groups.sorted { $0.count != $1.count ? $0.count > $1.count : $0.first < $1.first }.prefix(2))
    }

    static func complete(ranked: [LifetimePosterProject], home: [GameType]) -> [LifetimePosterProject] {
        var picks = Array(ranked.prefix(2))
        for game in home + defaultGames where picks.count < 2 {
            let asset = assetName(for: game)
            if !picks.contains(where: { $0.assetName == asset }) {
                picks.append(LifetimePosterProject(game: game, assetName: asset, count: 0, first: picks.count))
            }
        }
        return picks
    }

    static func headline(picks: [LifetimePosterProject]) -> String {
        let hasHistory = picks.contains { $0.count > 0 }
        for pick in picks where !(hasHistory && pick.count == 0) {
            switch pick.game {
            case .guandan, .shengji, .doudizhu, .uno, .xiangqi, .go, .chess, .checkers:
                return "打球、打牌，都能记分"
            default:
                continue
            }
        }
        return "记录每一场精彩对决"
    }

    static func sampleScore(for game: GameType) -> [String] {
        switch game {
        case .basketball: return ["86", "82"]
        case .football, .football5v5, .footballShootingTraining, .xiangqi, .chess, .go, .checkers:
            return ["3", "2"]
        case .tennis, .softTennis, .padel, .archery:
            return ["6", "4"]
        case .volleyball: return ["25", "22"]
        case .billiards, .eightBall, .foosball:
            return ["7", "5"]
        case .nineBall: return ["9", "6"]
        case .snooker: return ["68", "54"]
        case .pingpong, .pickleball, .squash, .douniu:
            return ["11", "9"]
        case .boxing: return ["10", "9"]
        case .guandan, .shengji: return ["K", "9"]
        default: return ["21", "18"]
        }
    }

    static func posterQRURL(promo: Bool) -> String {
        promo
            ? "https://jifenqi.com/download?utm_source=ios&utm_medium=qr&utm_campaign=vip_ny2027"
            : "https://jifenqi.com/download?utm_source=ios&utm_medium=qr&utm_campaign=vip_daily"
    }

    @MainActor
    static func recentGames(from records: [ScoreboardRecordSummary], limit: Int = 30) -> [GameType] {
        records
            .filter { !$0.isDraft }
            .sorted { $0.timestamp == $1.timestamp ? $0.id > $1.id : $0.timestamp > $1.timestamp }
            .prefix(limit)
            .map(\.gameType)
    }

    @MainActor
    static func picks(records: [ScoreboardRecordSummary], config: QuickStartConfig, isWide: Bool) -> [LifetimePosterProject] {
        let ranked = projects(games: recentGames(from: records))
        var home: [GameType] = [config.primarySport, config.secondarySport]
        if isWide { home.append(config.tertiarySport) }
        return complete(ranked: ranked, home: home)
    }
}
