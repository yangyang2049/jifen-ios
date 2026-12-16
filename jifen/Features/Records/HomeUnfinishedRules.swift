import Foundation
import RecordCore

/// Durable state of the last unfinished match the user closed from Home.
/// Closing only hides the bar until that same match reports newer progress.
struct HiddenUnfinishedState: Codable, Equatable {
    let id: String
    let progressAt: TimeInterval
}

enum UnfinishedCloseAction: String, Equatable {
    case hide
    case discard
}

/// A first close tap. It becomes executable only when a second tap arrives
/// within three seconds for the same stable id, progress time and action.
struct PendingUnfinishedClose: Equatable {
    let id: String
    let progressAt: TimeInterval
    let action: UnfinishedCloseAction
    let expiresAt: TimeInterval
}

enum HomeUnfinishedRules {
    static let homeWindow: TimeInterval = 10 * 24 * 60 * 60
    static let closeTimeout: TimeInterval = 3
    static let hiddenDefaultsKey = "home_hidden_unfinished_record"

    static func isWithinHomeWindow(
        progressAt: TimeInterval,
        now: TimeInterval
    ) -> Bool {
        now - progressAt < homeWindow
    }

    /// Hidden by the ten-day window or by a manual close with no newer progress.
    static func isShownOnHome(
        recordID: String,
        progressAt: TimeInterval,
        hidden: HiddenUnfinishedState?,
        now: TimeInterval
    ) -> Bool {
        guard isWithinHomeWindow(progressAt: progressAt, now: now) else {
            return false
        }
        if let hidden, !hidden.id.isEmpty,
           hidden.id == recordID, progressAt <= hidden.progressAt {
            return false
        }
        return true
    }

    static func canConfirm(
        _ pending: PendingUnfinishedClose?,
        recordID: String,
        progressAt: TimeInterval,
        action: UnfinishedCloseAction,
        now: TimeInterval
    ) -> Bool {
        guard let pending else { return false }
        return pending.id == recordID
            && pending.progressAt == progressAt
            && pending.action == action
            && now < pending.expiresAt
    }

    static func encodeHidden(_ state: HiddenUnfinishedState) -> String? {
        guard let data = try? JSONEncoder().encode(state) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func decodeHidden(_ raw: String) -> HiddenUnfinishedState? {
        guard let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(HiddenUnfinishedState.self, from: data)
    }
}

/// The last real progress of a draft, used by the ten-day Home window.
/// Viewing, editing notes or syncing never renews it: only progress actions,
/// or an explicit saved `lastProgressAt`, advance the clock.
enum DraftProgressClock {
    static func lastPlayedAt(for record: ScoreboardRecord) -> TimeInterval {
        let start = record.startTime.timeIntervalSince1970
        if let raw = record.extraData?["lastProgressAt"]?.value {
            let value: Double?
            if let number = raw as? Double {
                value = number
            } else if let number = raw as? Int {
                value = Double(number)
            } else if let number = raw as? Int64 {
                value = Double(number)
            } else if let number = raw as? NSNumber {
                value = number.doubleValue
            } else {
                value = nil
            }
            if let value, value.isFinite {
                let seconds = value > 1_000_000_000_000 ? value / 1_000 : value
                if seconds >= start { return seconds }
            }
        }
        if let detailed = record.detailedActions {
            for action in detailed.reversed() where isProgress(action) {
                if let ms = action.epochMilliseconds {
                    let seconds = Double(ms) / 1_000
                    if seconds >= start { return seconds }
                }
            }
        }
        return start
    }

    private static func isProgress(_ action: DetailedScoreAction) -> Bool {
        if action.type == .matchStarted || action.type == .matchFinished {
            return false
        }
        if action.operationCode == "abandoned_snapshot" {
            return false
        }
        return true
    }
}

/// One active play interval. A resume after an away gap opens a new interval
/// instead of counting the gap as match time.
struct PlaySegment: Codable, Equatable, Sendable {
    var startedAt: Int64
    var endedAt: Int64
    var activeMs: Int64
    var from: Int
    var to: Int
}

/// Segment accumulator aligned with the HarmonyOS play-clock rules:
/// leave/reopen time is excluded, continuous midnight stays one segment.
struct PlaySegmentClock: Equatable, Sendable {
    let startAtMs: Int64
    private(set) var segments: [PlaySegment] = []
    private var resumedAtMs: Int64?

    init(startAtMs: Int64) {
        self.startAtMs = startAtMs
    }

    var totalActiveMs: Int64 {
        segments.reduce(0) { $0 + $1.activeMs }
    }

    var totalActiveDuration: TimeInterval {
        TimeInterval(totalActiveMs) / 1_000
    }

    /// Marks when the live board becomes visible again. It fails to open a new
    /// segment until a real progress action happens.
    mutating func resume(atMilliseconds milliseconds: Int64) {
        resumedAtMs = milliseconds
    }

    /// Records a meaningful action. Consecutive progress extends the current
    /// segment; progress after a later resume starts a private segment.
    mutating func recordProgress(
        atMilliseconds milliseconds: Int64,
        from: Int,
        to: Int
    ) {
        if var last = segments.last {
            let resumeAfterLast = (resumedAtMs ?? 0) > last.endedAt
            if !resumeAfterLast {
                let end = max(last.endedAt, milliseconds)
                last.activeMs += end - last.endedAt
                last.endedAt = end
                last.to = max(last.to, to)
                segments[segments.count - 1] = last
                return
            }
        }
        let started = max(
            startAtMs,
            resumedAtMs ?? startAtMs
        )
        let end = max(started, milliseconds)
        segments.append(PlaySegment(
            startedAt: started,
            endedAt: end,
            activeMs: end - started,
            from: from,
            to: to
        ))
    }

    /// Reopening or saving a note without progress must not add any time.
    mutating func clearPendingResume() {
        resumedAtMs = nil
    }
}
