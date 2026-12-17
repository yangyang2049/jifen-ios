import Foundation

/// App Store 公开评分快照（iTunes lookup API）。
struct AppStoreRating: Equatable, Sendable {
    let averageRating: Double
    let ratingCount: Int
}

/// 评分解析与展示规则：纯逻辑、可单测。
nonisolated enum AppStoreRatingPolicy {
    /// 读不到评分时的发版兜底分数。
    static let fallbackRating: Double = 5.0
    static let appStoreID = "6759768784"

    /// 解析 iTunes lookup 响应；结果缺失、评分人数为 0 或字段缺失时返回 nil。
    static func parse(data: Data) -> AppStoreRating? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]],
              let result = results.first else { return nil }

        let ratingCount = intValue(result["userRatingCount"])
        guard ratingCount > 0 else { return nil }
        guard let average = doubleValue(result["averageUserRating"]) else { return nil }
        return AppStoreRating(averageRating: average, ratingCount: ratingCount)
    }

    /// 一位小数评分字符串（5.0 / 4.9）。
    static func formattedScore(_ rating: Double) -> String {
        String(format: "%.1f", clamp(rating, lower: 0, upper: 5))
    }

    /// 填充星级数（0...5），四舍五入到整星。
    static func filledStarCount(for rating: Double) -> Int {
        let rounded = Int(rating.rounded())
        return Swift.min(5, Swift.max(0, rounded))
    }

    /// 地区码映射为 iTunes lookup 的 country 参数（ISO alpha-2，小写）。
    static func countryCode(for regionCode: String?) -> String {
        guard let region = regionCode?.lowercased(), !region.isEmpty else { return "us" }
        return region
    }

    private static func clamp(_ value: Double, lower: Double, upper: Double) -> Double {
        Swift.min(upper, Swift.max(lower, value))
    }

    private static func intValue(_ value: Any?) -> Int {
        (value as? NSNumber)?.intValue ?? 0
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }
}

/// 读取 App Store 公开评分：短超时、失败静默、结果短时缓存。
@MainActor
final class AppStoreRatingService: Sendable {
    static let shared = AppStoreRatingService()

    private let cacheTTL: TimeInterval = 15 * 60
    private let requestTimeout: TimeInterval = 3
    private var cached: AppStoreRating?
    private var cachedAt: Date?

    private init() {}

    /// 返回评分；缓存命中直接返回，否则请求 iTunes lookup。网络失败、超时或
    /// 解析失败均静默返回兜底分数 5.0。
    func rating() async -> AppStoreRating {
        if let cached, let cachedAt, Date().timeIntervalSince(cachedAt) < cacheTTL {
            return cached
        }

        let country = AppStoreRatingPolicy.countryCode(for: storefrontRegionCode())
        guard var components = URLComponents(string: "https://itunes.apple.com/lookup") else {
            return fallback
        }
        components.queryItems = [
            URLQueryItem(name: "id", value: AppStoreRatingPolicy.appStoreID),
            URLQueryItem(name: "country", value: country)
        ]
        guard let url = components.url else { return fallback }

        var request = URLRequest(url: url)
        request.timeoutInterval = requestTimeout
        request.cachePolicy = .reloadIgnoringLocalCacheData

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let rating = AppStoreRatingPolicy.parse(data: data) else {
                return fallback
            }
            cached = rating
            cachedAt = Date()
            return rating
        } catch {
            return fallback
        }
    }

    /// 当前地区码（ISO alpha-2），回退系统地区。
    private func storefrontRegionCode() -> String? {
        Locale.current.region?.identifier
    }

    private var fallback: AppStoreRating {
        AppStoreRating(averageRating: AppStoreRatingPolicy.fallbackRating, ratingCount: 0)
    }
}
