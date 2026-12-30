import Foundation
import UserNotifications

enum StopwatchPolicy {
    static let maximumLapCount = 99
}

enum StopwatchPhase: String, Codable {
    case idle
    case running
    case paused
}

struct StopwatchPersistedState: Codable {
    var phase: StopwatchPhase = .idle
    var baseMilliseconds: Double = 0
    var runStartedAt: TimeInterval = 0
    var lapCumulativeMilliseconds: [Double] = []

    func elapsedMilliseconds(at date: Date = Date()) -> Double {
        guard phase == .running else { return max(0, baseMilliseconds) }
        return max(0, baseMilliseconds + date.timeIntervalSince1970 * 1_000 - runStartedAt)
    }
}

struct StopwatchRuntime {
    private var running: (runStartedAt: TimeInterval, instant: ContinuousClock.Instant, elapsed: Double)?

    mutating func elapsedMilliseconds(
        for state: StopwatchPersistedState,
        now: ContinuousClock.Instant = .now,
        wallNow: Date = Date()
    ) -> Double {
        guard state.phase == .running else { return state.elapsedMilliseconds(at: wallNow) }
        if let running, running.runStartedAt == state.runStartedAt {
            let parts = (now - running.instant).components
            return running.elapsed + max(0, Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15)
        }
        let elapsed = max(state.elapsedMilliseconds(at: wallNow),
                          state.baseMilliseconds, state.lapCumulativeMilliseconds.last ?? 0)
        running = (state.runStartedAt, now, elapsed)
        return elapsed
    }
}

enum StopwatchSummaryFormatter {
    static func elapsed(_ milliseconds: Double) -> String {
        let totalSeconds = max(0, Int(milliseconds) / 1_000)
        if totalSeconds >= 3_600 {
            return String(
                format: "%02d:%02d:%02d",
                totalSeconds / 3_600,
                totalSeconds / 60 % 60,
                totalSeconds % 60
            )
        }
        return String(format: "%02d:%02d", totalSeconds / 60, totalSeconds % 60)
    }
}

enum CountdownPhase: String, Codable {
    case idle
    case running
    case paused
    case ended
}

struct CountdownPersistedState: Codable {
    var phase: CountdownPhase = .idle
    var durationSeconds: Int = 30
    var lastDurationSeconds: Int = 30
    var endAt: TimeInterval = 0
    var remainingMilliseconds: Double = 0

    func remainingMilliseconds(at date: Date = Date()) -> Double {
        guard phase == .running else {
            if phase == .idle { return Double(durationSeconds) * 1_000 }
            return max(0, remainingMilliseconds)
        }
        return max(0, (endAt - date.timeIntervalSince1970) * 1_000)
    }
}

struct CountdownRuntime {
    private var running: (endAt: TimeInterval, deadline: ContinuousClock.Instant)?

    mutating func start(endAt: TimeInterval, remainingMilliseconds: Double, now: ContinuousClock.Instant = .now) {
        running = (endAt, now.advanced(by: .seconds(max(0, remainingMilliseconds) / 1_000)))
    }

    mutating func remainingMilliseconds(
        for state: CountdownPersistedState,
        now: ContinuousClock.Instant = .now,
        wallNow: Date = Date()
    ) -> Double {
        guard state.phase == .running else { return state.remainingMilliseconds(at: wallNow) }
        if let running, running.endAt == state.endAt {
            let parts = (running.deadline - now).components
            return max(0, Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15)
        }
        let remaining = state.remainingMilliseconds(at: wallNow)
        start(endAt: state.endAt, remainingMilliseconds: remaining, now: now)
        return remaining
    }
}

enum TimerToolStateStore {
    static let stopwatchKey = "timer.tool.stopwatch.state.v1"
    static let countdownKey = "timer.tool.countdown.state.v1"

    static func loadStopwatch(defaults: UserDefaults = .standard) -> StopwatchPersistedState {
        load(StopwatchPersistedState.self, key: stopwatchKey, defaults: defaults) ?? StopwatchPersistedState()
    }

    static func saveStopwatch(_ state: StopwatchPersistedState, defaults: UserDefaults = .standard) {
        save(state, key: stopwatchKey, defaults: defaults)
    }

    static func loadCountdown(defaults: UserDefaults = .standard) -> CountdownPersistedState {
        load(CountdownPersistedState.self, key: countdownKey, defaults: defaults) ?? CountdownPersistedState()
    }

    static func saveCountdown(_ state: CountdownPersistedState, defaults: UserDefaults = .standard) {
        save(state, key: countdownKey, defaults: defaults)
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: stopwatchKey)
        defaults.removeObject(forKey: countdownKey)
    }

    private static func load<T: Decodable>(
        _ type: T.Type,
        key: String,
        defaults: UserDefaults
    ) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func save<T: Encodable>(
        _ value: T,
        key: String,
        defaults: UserDefaults
    ) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }
}

@MainActor @Observable
final class CountdownReminderRoute {
    static let shared = CountdownReminderRoute()
    var requested = false
    var openTimer = false

    func receive(identifier: String) {
        if identifier == CountdownNotificationManager.notificationID { requested = true }
    }
}

final class CountdownNotificationManager {
    static let shared = CountdownNotificationManager()

    static let notificationID = "timer.tool.countdown.finished"
    private let identifier = CountdownNotificationManager.notificationID
    private var generation = UUID()

    private init() {}

    func schedule(after seconds: TimeInterval) {
        guard seconds > 0, Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        let token = UUID()
        generation = token
        let deadline = Date().addingTimeInterval(seconds)
        let soundEnabled = PreferencesManager.shared.soundEnabled
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        ensureAuthorization(center: center) { [weak self, identifier, soundEnabled] granted in
            Task { @MainActor in
                guard granted, self?.generation == token, deadline.timeIntervalSinceNow > 0 else { return }
                let content = UNMutableNotificationContent()
                content.title = NSLocalizedString(
                    "timer_countdown_notification_title",
                    value: "倒计时结束",
                    comment: "Countdown notification title"
                )
                content.body = NSLocalizedString(
                    "timer_countdown_notification_content",
                    value: "倒计时已结束，点按返回查看。",
                    comment: "Countdown notification body"
                )
                if soundEnabled {
                    content.sound = UNNotificationSound(
                        named: UNNotificationSoundName(rawValue: "ding.caf")
                    )
                }
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, deadline.timeIntervalSinceNow), repeats: false)
                center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)) { _ in }
            }
        }
    }

    func cancel() {
        generation = UUID()
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }

    private func ensureAuthorization(center: UNUserNotificationCenter, completion: @escaping (Bool) -> Void) {
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                completion(true)
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in completion(granted) }
            case .denied:
                completion(false)
            @unknown default:
                completion(false)
            }
        }
    }
}
