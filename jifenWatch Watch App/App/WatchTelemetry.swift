import Foundation
import TelemetryDeck

/// Distribution gate for watch telemetry, mirroring the phone AnalyticsPolicy.
/// Debug builds are silent unless the explicit telemetry test override is set
/// (that path runs TelemetryDeck in testMode only). Simulators, TestFlight and
/// development builds have no separate analytics key configured and must not
/// report to production. Only a production App Store install is enabled.
enum WatchAnalyticsPolicy {
    static let telemetryAppID = "970CC686-8BB7-457C-B580-817A94CC3093"
    /// Dedicated internal test app ID; empty until such a key is provisioned.
    static let internalTelemetryAppID: String? = nil

    #if DEBUG
    static let isDebugBuild = true
    #else
    static let isDebugBuild = false
    #endif

    static var isSimulator: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }

    /// Returns the app ID to initialize TelemetryDeck with, or nil to stay silent.
    static func enabledAppID(
        isDebugBuild: Bool,
        isSimulator: Bool,
        receiptFileName: String?,
        isDebugTestOverride: Bool,
        internalAppID: String? = WatchAnalyticsPolicy.internalTelemetryAppID,
        productionAppID: String = WatchAnalyticsPolicy.telemetryAppID
    ) -> String? {
        let trimmedProduction = productionAppID.trimmingCharacters(in: .whitespacesAndNewlines)
        if isDebugBuild {
            guard isDebugTestOverride, !trimmedProduction.isEmpty else { return nil }
            return trimmedProduction
        }
        if isSimulator { return nil }
        if receiptFileName == "receipt" {
            return trimmedProduction.isEmpty ? nil : trimmedProduction
        }
        if receiptFileName == "sandboxReceipt" {
            guard let trimmedInternal = internalAppID?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmedInternal.isEmpty,
                  trimmedInternal != trimmedProduction else { return nil }
            return trimmedInternal
        }
        return nil
    }

    static func shouldEnableTelemetry(
        isDebugBuild: Bool,
        isSimulator: Bool,
        receiptFileName: String?,
        isDebugTestOverride: Bool,
        internalAppID: String? = WatchAnalyticsPolicy.internalTelemetryAppID,
        productionAppID: String = WatchAnalyticsPolicy.telemetryAppID
    ) -> Bool {
        enabledAppID(
            isDebugBuild: isDebugBuild,
            isSimulator: isSimulator,
            receiptFileName: receiptFileName,
            isDebugTestOverride: isDebugTestOverride,
            internalAppID: internalAppID,
            productionAppID: productionAppID
        ) != nil
    }
}

enum WatchTelemetry {
    private static let lastForegroundKey = "watch_telemetry_last_foreground"

    private static let isEnabled: Bool = {
        let testOverride: Bool
        #if DEBUG
        testOverride = ProcessInfo.processInfo.environment["JIFEN_WATCH_TELEMETRY_TEST"] == "1"
        #else
        testOverride = false
        #endif
        guard let appID = WatchAnalyticsPolicy.enabledAppID(
            isDebugBuild: WatchAnalyticsPolicy.isDebugBuild,
            isSimulator: WatchAnalyticsPolicy.isSimulator,
            receiptFileName: Bundle.main.appStoreReceiptURL?.lastPathComponent,
            isDebugTestOverride: testOverride
        ) else { return false }

        let config = TelemetryDeck.Config(appID: appID)
        #if DEBUG
        config.testMode = true
        #endif
        config.sendNewSessionBeganSignal = false
        config.sessionStatsEnabled = false
        config.cacheLimit = 500
        TelemetryDeck.initialize(config: config)
        return true
    }()

    static func foregrounded() {
        guard isEnabled else { return }
        let defaults = UserDefaults.standard
        let now = Date()
        if let last = defaults.object(forKey: lastForegroundKey) as? Date,
           Calendar.current.isDate(last, inSameDayAs: now) {
            return
        }
        defaults.set(now, forKey: lastForegroundKey)
        TelemetryDeck.signal("Watch.foregrounded")
    }

    static func scoreboardOpened(isLinked: Bool, isResumed: Bool) {
        guard isEnabled else { return }
        TelemetryDeck.signal("Watch.scoreboardOpened", parameters: [
            "mode": isLinked ? "linked" : "standalone",
            "entry": isResumed ? "resume" : "new",
        ])
    }

    static func sessionSaved(gameType: WatchGameType, source: WatchRecordSource) {
        guard let sport = sportName(for: gameType), isEnabled else { return }
        TelemetryDeck.signal("Watch.sessionSaved", parameters: [
            "sport": sport,
            "source": source.rawValue,
        ])
    }

    private static func sportName(for gameType: WatchGameType) -> String? {
        switch gameType {
        case .pingpong: return "pingpong"
        case .badminton: return "badminton"
        case .volleyball, .beachVolleyball, .airVolleyball: return gameType.rawValue
        case .shuttlecock: return "shuttlecock"
        case .squash: return "squash"
        case .foosball: return "foosball"
        case .tennis: return "tennis"
        case .pickleball: return "pickleball"
        case .archery: return "archery"
        case .eightBall: return "eight_ball"
        case .nineBall: return "nine_ball"
        case .snooker: return "snooker"
        case .football: return "football"
        case .football5v5: return "football_5v5"
        case .basketballTraining: return "basketball_training"
        case .douniu, .footballShootingTraining: return gameType.rawValue
        case .counter: return nil
        }
    }
}
