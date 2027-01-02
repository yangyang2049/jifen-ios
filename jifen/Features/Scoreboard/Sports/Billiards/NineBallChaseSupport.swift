import Foundation
import ScoreCore

func nineBallLogicalPlayerIndex(
    forScreenIndex screenIndex: Int,
    playerCount: Int,
    sidesSwapped: Bool
) -> Int {
    guard playerCount == 2, sidesSwapped else { return screenIndex }
    return screenIndex == 0 ? 1 : 0
}

enum NineBallUndoPolicy {
    static func isAllowed(finished: Bool, gameOverPresented: Bool) -> Bool {
        !finished && !gameOverPresented
    }

    @discardableResult
    static func performIfAllowed(
        finished: Bool,
        gameOverPresented: Bool,
        undo: () -> Bool
    ) -> Bool {
        guard isAllowed(finished: finished, gameOverPresented: gameOverPresented) else {
            return false
        }
        return undo()
    }
}

/// The visible rack reviewed by a tap or confirmation. The store checks this
/// against its synchronous queue projection before reserving any undo frame.
struct NineBallTransferContext: Equatable {
    let ruleVersion: Int
    let roundNumber: Int
    let breakerPlayer: Int
    let handoffPayer: Int?
    let handoffRecipient: Int?

    init(state: NineBallChaseState) {
        ruleVersion = state.ruleVersion
        roundNumber = state.roundNumber
        breakerPlayer = state.breakerPlayer
        handoffPayer = state.activeHandoffPayer
        handoffRecipient = handoffPayer == nil ? nil : state.currentShooter
    }

    func matches(_ state: NineBallChaseState) -> Bool {
        // A foul or a new handoff can change who pays without changing the rack.
        (ruleVersion == 2 || ruleVersion == 3) && self == Self(state: state)
    }

    func validatedIntent(_ intent: NineBallChaseIntent, in state: NineBallChaseState) -> NineBallChaseIntent? {
        switch intent {
        case .chaseTransfer, .tournamentEvent: return matches(state) ? intent : nil
        default: return intent
        }
    }
}

struct NineBallPenaltyRecord: Equatable {
    let name: String
    let amount: Int
    let receiver: NineBallPenaltyReceiver
    let blackNine: Bool
    var blackGold = false
    var endRack = false
}

struct NineBallPendingTransfer: Equatable {
    let id = UUID()
    let player: Int
    let kind: NineBallChaseKind
    let context: NineBallTransferContext
    var payer: Int?
    var continuePlayer: Int?
    /// 接杆人在获胜前是否已经中途换手（仅让杆翻倍确认使用）。
    var handoffInterrupted: Bool = false

    var intent: NineBallChaseIntent {
        .chaseTransfer(player: player, kind: kind, payer: payer, continuePlayer: continuePlayer,
                       handoffInterrupted: handoffInterrupted)
    }

    /// Consume the visible confirmation synchronously, before the store queues it.
    /// Handoff leaves the rack context unchanged, so rack validation alone cannot
    /// reject a second tap on the same confirmation.
    func consume(from pending: inout Self?) -> NineBallChaseIntent? {
        guard pending == self else { return nil }
        pending = nil
        return intent
    }
}

enum NineBallScoreboardLayerZIndex {
    static let chaseDialog: Double = 30
    static let penaltyDialog: Double = 35
    static let shotBoard: Double = 38
    static let transferDialog: Double = 40
    static let breakerPicker: Double = 45
    static let openingBreaker: Double = 47
    static let breakerIntro: Double = 50
    /// 终局弹窗必须压在残留在场的追分/罚分/转分/开球弹窗之上。
    static let gameOver: Double = 60
    static let toast: Double = 100
}


enum NineBallChaseText {
    static func rackLabel(_ rack: Int, total: Int = 0) -> String {
        if total > 0 && rack <= total { return "\(rack)/\(total)" }
        return String(format: nineBallText("nine_shot_log_rack", "Rack %d"), rack)
    }

    /// 民间追分目标分与倒计时后缀（不含局次，便于局末胶囊复用而不重复或错位局号）。
    static func folkProgressSuffix(state: NineBallChaseState, elapsedSeconds: Int) -> String? {
        guard let rules = state.folkRulesConfig, rules.hasLimit else { return nil }
        var parts: [String] = []
        if rules.target > 0 {
            parts.append(String(format: nineBallText("nine_ball_folk_target_format", "目标 %d 分"), rules.target))
        }
        if rules.timeLimitMinutes > 0 {
            if rules.timeExpired(elapsedSeconds) {
                parts.append(rules.timeFinishCurrentRack
                    ? nineBallText("nine_ball_folk_time_up_finish_rack", "时间已到 · 本局结束")
                    : nineBallText("nine_ball_folk_time_up", "时间已到"))
            } else {
                parts.append(NineBallFolkRules.formatCountdown(rules.remainingSeconds(elapsedSeconds)))
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// 民间追分结束条件进度（对齐鸿蒙 `folkProgress`）：有局数上限时显示 当前/上限，
    /// 有目标分时追加「目标 N 分」，有时间上限时显示倒计时或时间已到状态。
    static func folkProgressText(state: NineBallChaseState, elapsedSeconds: Int) -> String? {
        guard let rules = state.folkRulesConfig, rules.hasLimit else { return nil }
        var text = rackLabel(state.roundNumber, total: rules.rackLimit)
        if let suffix = folkProgressSuffix(state: state, elapsedSeconds: elapsedSeconds) {
            text += " · " + suffix
        }
        return text
    }

    static func signedDelta(_ value: Int) -> String {
        value > 0 ? "+\(value)" : value < 0 ? "−\(-value)" : "0"
    }
}

extension NineBallChaseKind {
    var chaseTitle: String {
        switch self {
        case .bigGold: NSLocalizedString("nine_ball_big_gold", value: "大金", comment: "")
        case .smallGold: NSLocalizedString("nine_ball_small_gold", value: "小金", comment: "")
        case .goldenNine: NSLocalizedString("nine_ball_golden_nine", value: "黄金九", comment: "")
        case .normalWin: NSLocalizedString("nine_ball_normal_win", value: "普胜", comment: "")
        case .ballInHand: NSLocalizedString("nine_ball_ball_in_hand", value: "自由球", comment: "")
        case .foul: NSLocalizedString("nine_ball_foul", value: "犯规", comment: "")
        case .handoff: NSLocalizedString("nine_ball_handoff", value: "让杆", comment: "")
        }
    }

    /// 统计格短标签专用 key（对齐鸿蒙 fourPortrait 与安卓统计格），不改事件弹窗/记录使用的 chaseTitle。
    var gridTitleKey: String {
        switch self {
        case .bigGold: return "nine_grid_big_gold"
        case .smallGold: return "nine_grid_small_gold"
        case .goldenNine: return "nine_grid_golden"
        case .normalWin: return "nine_grid_normal"
        case .ballInHand: return "nine_grid_ball_in_hand"
        case .foul: return "nine_ball_foul"
        case .handoff: return "nine_ball_handoff"
        }
    }

    var gridTitle: String {
        NSLocalizedString(gridTitleKey, value: chaseTitle, comment: "")
    }
}

extension NineBallChaseState {
    func isChaseEventUnavailable(_ kind: NineBallChaseKind, player: Int) -> Bool {
        guard usesRackRules else { return false }
        if kind == .bigGold { return player != breakerPlayer }
        if isTournament { return !scoringKinds.contains(kind) }
        return kind == .smallGold && playerCount == 2 && !config.smallGoldAllPay && player == breakerPlayer
    }
}

/// Active elapsed timer for local folk nine-ball timed matches.
/// Accumulates only while the scoreboard is open and active; leaving the page,
/// backgrounding, or archiving freezes the clock so offline gaps are never deducted.
struct NineBallFolkTimeClock: Equatable, Sendable {
    private(set) var accumulatedMs: Int64
    private(set) var runningSinceMs: Int64?

    init(accumulatedMs: Int64 = 0, runningSinceMs: Int64? = nil) {
        self.accumulatedMs = max(0, accumulatedMs)
        self.runningSinceMs = runningSinceMs
    }

    var isRunning: Bool { runningSinceMs != nil }

    func elapsedMs(at nowMs: Int64) -> Int64 {
        guard let since = runningSinceMs else { return accumulatedMs }
        return accumulatedMs + max(0, nowMs - since)
    }

    func elapsedSeconds(at nowMs: Int64) -> Int {
        Int(elapsedMs(at: nowMs) / 1_000)
    }

    mutating func resume(at nowMs: Int64) {
        guard runningSinceMs == nil else { return }
        runningSinceMs = nowMs
    }

    @discardableResult
    mutating func pause(at nowMs: Int64) -> Int64 {
        let total = elapsedMs(at: nowMs)
        accumulatedMs = total
        runningSinceMs = nil
        return total
    }

    mutating func reset(runningAt nowMs: Int64?) {
        accumulatedMs = 0
        runningSinceMs = nowMs
    }

    /// Restores accumulated active elapsed milliseconds from a resumed draft.
    /// Legacy drafts without `storedElapsedMs` fall back to the latest saved
    /// activity timestamp minus `startedAtMs`, never `now - startedAtMs`.
    static func restoredAccumulatedMs(
        storedElapsedMs: Int64?,
        startedAtMs: Int64,
        lastActionMs: Int64?,
        bundleUpdatedAtMs: Int64?
    ) -> Int64 {
        if let storedElapsedMs, storedElapsedMs >= 0 {
            return storedElapsedMs
        }
        let anchors = [lastActionMs, bundleUpdatedAtMs]
            .compactMap { $0 }
            .filter { $0 >= startedAtMs }
        guard let latestAnchor = anchors.max() else { return 0 }
        return max(0, latestAnchor - startedAtMs)
    }
}
