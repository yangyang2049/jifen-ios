import Foundation
import RecordCore

/// 首页“邀请好友”弹窗的状态与门槛，对齐安卓 `AppSharePrompt` / `HomePromptDisplayGate`。
enum AppSharePromptOutcome: String, Codable, Equatable {
    case shown, later, shared
}

struct AppSharePromptState: Codable, Equatable {
    var usageDays: Set<Int> = []
    var completedRecordIDs: Set<String> = []
    var lastActionMilliseconds: Int64 = 0
    var outcome: AppSharePromptOutcome = .shown
    var dismissals: Int = 0
    var completionBaseline: Int = 0

    private enum CodingKeys: String, CodingKey {
        case usageDays = "usage_days"
        case completedRecordIDs = "completed_records"
        case lastActionMilliseconds = "last_action_ms"
        case outcome
        case dismissals
        case completionBaseline = "completion_baseline"
    }
}

/// 门槛与冷却：用满 5 天、完成 8 场计分后才第一次出现；
/// 之后 14 天冷却，连续两次“以后再说”变 30 天，分享成功 90 天（且累计 3 次拒绝后不再出现）。
enum AppSharePromptPolicy {
    static let minimumUsageDays = 5
    static let minimumCompletedSessions = 8
    static let dayMilliseconds: Int64 = 86_400_000
    static let requiredNewSessions = 3

    static func qualifies(_ record: ScoreboardRecord) -> Bool {
        guard record.status == .finished else { return false }
        let sets = max(0, record.team1SetScore ?? 0) + max(0, record.team2SetScore ?? 0)
        let rounds = record.detailedActions?.count { $0.type == .roundFinished } ?? 0
        let scoringActions = max(record.totalScoreChanges, record.detailedActions?.scoreChangeCount ?? 0)
        if sets >= 2 || rounds >= 2 || scoringActions >= 8 { return true }

        let duration = record.duration ?? record.endTime?.timeIntervalSince(record.startTime) ?? 0
        let hasScored = scoringActions > 0 || record.team1FinalScore > 0 || record.team2FinalScore > 0
        if duration >= 90, scoringActions >= 3 || (hasScored && record.resolvedWinnerIdentity != nil) {
            return true
        }
        return duration >= 300 && hasScored
    }

    static func cooldownDays(for state: AppSharePromptState) -> Int {
        if state.outcome == .shared { return 90 }
        if state.dismissals >= 2 { return 30 }
        return 14
    }

    static func isEligible(_ state: AppSharePromptState, nowMilliseconds: Int64) -> Bool {
        guard state.usageDays.count >= minimumUsageDays,
              state.completedRecordIDs.count >= minimumCompletedSessions else { return false }
        guard state.lastActionMilliseconds > 0 else { return true }
        guard nowMilliseconds >= state.lastActionMilliseconds else { return false }
        if state.dismissals >= 3 && state.outcome != .shared { return false }
        let cooldown = Int64(cooldownDays(for: state)) * dayMilliseconds
        guard nowMilliseconds - state.lastActionMilliseconds >= cooldown else { return false }
        return state.completedRecordIDs.count - state.completionBaseline >= requiredNewSessions
    }
}

@MainActor
enum AppSharePrompt {
    static let defaultsKey = "app_share_prompt_state_v1"
    private static var presentedThisLaunch = false

    static var isAutomationProcess: Bool {
        let info = ProcessInfo.processInfo
        return info.arguments.contains { $0.hasPrefix("-UITest") }
            || info.environment["XCTestConfigurationFilePath"] != nil
    }

    /// 仅用于 UI 探针：自动化进程默认不弹，避免干扰既有首页用例。
    static var forcesPresentationInAutomation: Bool {
        ProcessInfo.processInfo.arguments.contains("-UITestForceAppSharePrompt")
    }

    static func state(defaults: UserDefaults = .standard) -> AppSharePromptState {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(AppSharePromptState.self, from: data) else {
            return AppSharePromptState()
        }
        return decoded
    }

    private static func save(_ state: AppSharePromptState, defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        defaults.set(data, forKey: defaultsKey)
    }

    static func recordForegroundUsage(now: Date = Date(), defaults: UserDefaults = .standard) {
        guard !isAutomationProcess || forcesPresentationInAutomation else { return }
        recordUsageDay(now: now, defaults: defaults)
    }

    /// 按本地日历日去重记录一天使用（单测直接调用，绕过自动化进程的跳过逻辑）。
    static func recordUsageDay(now: Date = Date(), defaults: UserDefaults = .standard) {
        var current = state(defaults: defaults)
        let offset = Calendar.current.timeZone.secondsFromGMT(for: now)
        let day = Int(floor((now.timeIntervalSince1970 + Double(offset)) / 86_400))
        guard !current.usageDays.contains(day) else { return }
        current.usageDays.insert(day)
        save(current, defaults: defaults)
    }

    static func recordScoreCompleted(_ recordID: String, defaults: UserDefaults = .standard) {
        let trimmed = recordID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var current = state(defaults: defaults)
        guard !current.completedRecordIDs.contains(trimmed) else { return }
        current.completedRecordIDs.insert(trimmed)
        save(current, defaults: defaults)
    }

    static func isEligible(now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        AppSharePromptPolicy.isEligible(
            state(defaults: defaults),
            nowMilliseconds: Int64(now.timeIntervalSince1970 * 1_000)
        )
    }

    /// 每次启动最多占用一次前台弹窗位，并与其它邀请/评价弹窗互斥。
    static func takePresentationSlot(now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        guard !presentedThisLaunch else { return false }
        if isAutomationProcess && !forcesPresentationInAutomation { return false }
        let current = state(defaults: defaults)
        guard forcesPresentationInAutomation
                || AppSharePromptPolicy.isEligible(current, nowMilliseconds: Int64(now.timeIntervalSince1970 * 1_000)) else {
            return false
        }
        presentedThisLaunch = true
        var next = current
        next.lastActionMilliseconds = Int64(now.timeIntervalSince1970 * 1_000)
        next.outcome = .shown
        next.completionBaseline = current.completedRecordIDs.count
        save(next, defaults: defaults)
        AppAnalytics.track(.share, parameters: [
            .entryPoint: .string("home_invite"),
            .result: .string("shown")
        ])
        return true
    }

    static func recordLater(now: Date = Date(), defaults: UserDefaults = .standard) {
        var current = state(defaults: defaults)
        current.lastActionMilliseconds = Int64(now.timeIntervalSince1970 * 1_000)
        current.outcome = .later
        current.dismissals = min(3, current.dismissals + 1)
        current.completionBaseline = current.completedRecordIDs.count
        save(current, defaults: defaults)
        AppAnalytics.track(.share, parameters: [
            .entryPoint: .string("home_invite"),
            .result: .string("later")
        ])
    }

    static func recordShared(fromHomeInvite: Bool = true, now: Date = Date(), defaults: UserDefaults = .standard) {
        var current = state(defaults: defaults)
        current.lastActionMilliseconds = Int64(now.timeIntervalSince1970 * 1_000)
        current.outcome = .shared
        current.dismissals = 0
        current.completionBaseline = current.completedRecordIDs.count
        save(current, defaults: defaults)
        guard fromHomeInvite else { return }
        AppAnalytics.track(.share, parameters: [
            .entryPoint: .string("home_invite"),
            .result: .string("requested")
        ])
    }
}
