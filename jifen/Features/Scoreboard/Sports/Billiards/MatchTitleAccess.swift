import Foundation

/// 斯诺克比赛抬头限免态（对齐安卓 `MatchTitleAccess` / 鸿蒙 `MatchTitleAccess.ts`）。
enum MatchTitleAccessState: String {
    case none
    case trial
    case pendingRoom = "pending_room"
    case vip
    case restored
}

/// 比赛抬头三场限免额度与房间项目结算。
///
/// 本地安装维度独立计数（3 场限免），同场改名、清空或续赛恢复不重复扣次；
/// 房间按 `matchId:projectStartRevision` 记录已结算场次，避免重复扣减。
struct MatchTitleStore {
    static let freeTitleMatches = 3
    static let suiteName = "snooker_local"
    static let remainingKey = "titleMatchesRemaining"
    static let lastRoomProjectKey = "lastTitleProject"

    let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults(suiteName: MatchTitleStore.suiteName) ?? .standard) {
        self.defaults = defaults
    }

    func remaining() -> Int {
        guard let stored = defaults.object(forKey: Self.remainingKey) as? NSNumber else {
            return Self.freeTitleMatches
        }
        let value = stored.intValue
        return (0...Self.freeTitleMatches).contains(value) ? value : 0
    }

    /// 仅首次为本场授予非空抬头时扣减一次；清空或同场改名不重复扣减。
    func authorize(title: String?, currentAccess: String, isVip: Bool) -> String {
        if currentAccess != MatchTitleAccessState.none.rawValue
            || ScoreboardMatchTitlePolicy.sanitize(title) == nil {
            return currentAccess
        }
        if isVip { return MatchTitleAccessState.vip.rawValue }
        let left = remaining()
        if left <= 0 { return MatchTitleAccessState.none.rawValue }
        defaults.set(left - 1, forKey: Self.remainingKey)
        return MatchTitleAccessState.trial.rawValue
    }

    func roomTitleGranted(matchId: String, revision: Int) -> Bool {
        guard !matchId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return defaults.string(forKey: Self.lastRoomProjectKey) == "\(matchId):\(revision)"
    }

    /// 仅用于 UI 测试启动参数，恢复 3 次限免与房间去重记录。
    func reset() {
        defaults.removeObject(forKey: Self.remainingKey)
        defaults.removeObject(forKey: Self.lastRoomProjectKey)
    }

    /// 房间内只有首次确认新增抬头且未结算过该场次时才扣减额度。
    func confirmRoomTitle(
        matchId: String,
        revision: Int,
        title: String?,
        existing: Bool,
        isVip: Bool
    ) -> String {
        guard !matchId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              ScoreboardMatchTitlePolicy.sanitize(title) != nil else {
            return MatchTitleAccessState.none.rawValue
        }
        if roomTitleGranted(matchId: matchId, revision: revision) {
            return isVip ? MatchTitleAccessState.vip.rawValue : MatchTitleAccessState.restored.rawValue
        }
        let access: String
        if existing {
            access = isVip ? MatchTitleAccessState.vip.rawValue : MatchTitleAccessState.restored.rawValue
        } else {
            access = authorize(title: title, currentAccess: MatchTitleAccessState.none.rawValue, isVip: isVip)
        }
        if access == MatchTitleAccessState.none.rawValue { return access }
        defaults.set("\(matchId):\(revision)", forKey: Self.lastRoomProjectKey)
        return access
    }
}

enum MatchTitleAccess {
    static let shared: MatchTitleStore = {
        let store = MatchTitleStore()
        if ProcessInfo.processInfo.arguments.contains("-UITestResetSnookerTitleQuota") {
            store.reset()
        }
        return store
    }()

    static func remaining() -> Int { shared.remaining() }

    static func authorize(title: String?, currentAccess: String, isVip: Bool) -> String {
        shared.authorize(title: title, currentAccess: currentAccess, isVip: isVip)
    }

    static func roomTitleGranted(matchId: String, revision: Int) -> Bool {
        shared.roomTitleGranted(matchId: matchId, revision: revision)
    }

    static func confirmRoomTitle(
        matchId: String,
        revision: Int,
        title: String?,
        existing: Bool,
        isVip: Bool
    ) -> String {
        shared.confirmRoomTitle(
            matchId: matchId,
            revision: revision,
            title: title,
            existing: existing,
            isVip: isVip
        )
    }
}
