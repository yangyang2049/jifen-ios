import Foundation

enum LocalDataResetCategory: String, CaseIterable, Sendable {
    case activeSyncSession
    case scoreboardRecords
    case timerRecords
    case bookingsAndNotifications
    case resumeSessions
    case localPreferencesAndTools
    case legacySyncData
    case watchLinkState

    var localizedTitle: String {
        switch self {
        case .activeSyncSession:
            NSLocalizedString("clear_data_category_active_sync", value: "当前同步会话", comment: "")
        case .scoreboardRecords:
            NSLocalizedString("clear_data_category_scoreboard", value: "计分记录", comment: "")
        case .timerRecords:
            NSLocalizedString("clear_data_category_timer", value: "计时记录", comment: "")
        case .bookingsAndNotifications:
            NSLocalizedString("clear_data_category_bookings", value: "预约与提醒", comment: "")
        case .resumeSessions:
            NSLocalizedString("clear_data_category_resume", value: "续局与草稿", comment: "")
        case .localPreferencesAndTools:
            NSLocalizedString("clear_data_category_preferences", value: "设置与工具数据", comment: "")
        case .legacySyncData:
            NSLocalizedString("clear_data_category_legacy_sync", value: "旧同步数据", comment: "")
        case .watchLinkState:
            NSLocalizedString("clear_data_category_watch", value: "临时手表联动状态", comment: "")
        }
    }
}

struct LocalDataResetFailure: Equatable, Sendable, Identifiable {
    let category: LocalDataResetCategory
    let message: String

    var id: String { category.rawValue }
}

struct LocalDataResetResult: Equatable, Sendable {
    let failures: [LocalDataResetFailure]

    var succeeded: Bool { failures.isEmpty }

    var localizedFailureSummary: String {
        failures.map { "\($0.category.localizedTitle)：\($0.message)" }
            .joined(separator: "\n")
    }
}

@MainActor
struct LocalDataResetStep {
    let category: LocalDataResetCategory
    let operation: @MainActor () async throws -> Void
}

/// Best-effort, category-aware local reset. Every step is independent, so a
/// failed run can be safely retried without recreating already-cleared data.
@MainActor
struct LocalDataResetCoordinator {
    let steps: [LocalDataResetStep]

    init(steps: [LocalDataResetStep]) {
        self.steps = steps
    }

    func clearAll() async -> LocalDataResetResult {
        var failures: [LocalDataResetFailure] = []
        for step in steps {
            do {
                try await step.operation()
            } catch {
                failures.append(LocalDataResetFailure(
                    category: step.category,
                    message: UserFacingError.message(for: error)
                ))
            }
        }
        return LocalDataResetResult(failures: failures)
    }
}

enum LocalPreferenceDataResetter {
    static let postResetInitializationKey = "scoreboard_double_tap_subtract_initialized_v1"

    /// Removes every app-owned UserDefaults value, then restores only the legal
    /// acknowledgement. System notification/photo permissions live outside
    /// UserDefaults and therefore remain untouched.
    static func clear(defaults: UserDefaults) {
        // 法律确认与常用名同步游标/去重账本跨重置保留（见
        // CommonNamesManager.resetPreservedKeys）：revision 清零会让手表静默
        // 拒绝后续所有常用名同步，账本清空会让在途 mutation 重放复活刚清空的名单。
        let preservedKeys = [LegalConsent.acceptedVersionKey] + CommonNamesManager.resetPreservedKeys
        let preservedValues = preservedKeys.compactMap { key -> (String, Any)? in
            guard let value = defaults.object(forKey: key) else { return nil }
            return (key, value)
        }
        for key in defaults.dictionaryRepresentation().keys {
            defaults.removeObject(forKey: key)
        }
        for (key, value) in preservedValues {
            defaults.set(value, forKey: key)
        }
        CommonNamesManager.advanceRevisionAfterReset(in: defaults)
        // Legal consent is intentionally retained, so mark this as an explicit
        // fresh default to prevent the legacy migration from enabling it again.
        defaults.set(true, forKey: postResetInitializationKey)
    }
}
