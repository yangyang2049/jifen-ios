import Foundation
import RecordCore

/// Parsing, validation and display helpers for durable play segments.
/// Segments mirror HarmonyOS `extraData.playSegments`: start/end timestamps in
/// milliseconds, active duration excluding away gaps, and the [from, to)
/// action range covered by each sitting.
enum PlaySessionTimeline {
    static func validSegments(in record: ScoreboardRecord?) -> [PlaySegment] {
        guard let record else { return [] }
        return validSegments(in: record.extraData)
    }

    static func validSegments(in extraData: [String: AnyCodable]?) -> [PlaySegment] {
        guard let raw = extraData?["playSegments"]?.value else { return [] }
        let rows: [Any]
        if let array = raw as? [Any] {
            rows = array
        } else if let array = raw as? [AnyCodable] {
            rows = array.map(\.value)
        } else if let data = raw as? Data,
                  let decoded = try? JSONDecoder().decode([PlaySegment].self, from: data) {
            return sanitized(decoded)
        } else {
            return []
        }
        let decoded: [PlaySegment] = rows.compactMap { item in
            guard let dictionary = item as? [String: Any],
                  let startedAt = int64(dictionary["startedAt"]),
                  let endedAt = int64(dictionary["endedAt"]),
                  let activeMs = int64(dictionary["activeMs"]),
                  let from = int(dictionary["from"]),
                  let to = int(dictionary["to"]) else { return nil }
            return PlaySegment(
                startedAt: startedAt,
                endedAt: endedAt,
                activeMs: activeMs,
                from: from,
                to: to
            )
        }
        return sanitized(decoded)
    }

    static func encoded(_ segments: [PlaySegment]) -> AnyCodable {
        let rows: [[String: Any]] = segments.map { segment in
            [
                "startedAt": segment.startedAt,
                "endedAt": segment.endedAt,
                "activeMs": segment.activeMs,
                "from": segment.from,
                "to": segment.to
            ]
        }
        return AnyCodable(rows)
    }

    static func totalActiveMs(_ segments: [PlaySegment]) -> Int64 {
        segments.reduce(0) { $0 + $1.activeMs }
    }

    /// Records written before durable segments fall back to their stored
    /// duration, or to the raw start/end subtraction when duration is absent.
    static func effectiveDuration(for record: ScoreboardRecord?) -> TimeInterval? {
        guard let record else { return nil }
        let segments = validSegments(in: record)
        if !segments.isEmpty {
            return TimeInterval(totalActiveMs(segments)) / 1_000
        }
        if let duration = record.duration, duration.isFinite, duration >= 0 {
            return duration
        }
        if let end = record.endTime {
            let elapsed = end.timeIntervalSince(record.startTime)
            if elapsed.isFinite, elapsed >= 0 { return elapsed }
        }
        return nil
    }

    static func spansMultipleDays(
        _ segments: [PlaySegment],
        calendar: Calendar = .current
    ) -> Bool {
        guard let first = segments.first, let last = segments.last else { return false }
        return dayKey(first.startedAt, calendar: calendar) != dayKey(last.endedAt, calendar: calendar)
    }

    /// A same-match divider is only inserted for a real away gap across days.
    /// Continuous play across midnight stays one segment and gets no divider.
    static func resumeDividers(
        segments: [PlaySegment],
        from: Int,
        to: Int,
        calendar: Calendar = .current
    ) -> [(offset: Int, startedAt: Int64)] {
        guard segments.count > 1, from < to else { return [] }
        var dividers: [(offset: Int, startedAt: Int64)] = []
        for index in 1..<segments.count {
            let segment = segments[index]
            let previous = segments[index - 1]
            guard segment.startedAt > previous.endedAt else { continue }
            guard dayKey(segment.startedAt, calendar: calendar)
                != dayKey(previous.endedAt, calendar: calendar) else { continue }
            guard segment.from >= from, segment.from < to else { continue }
            dividers.append((offset: segment.from - from, startedAt: segment.startedAt))
        }
        return dividers
    }

    static func dayKey(_ milliseconds: Int64, calendar: Calendar = .current) -> Int {
        let date = Date(timeIntervalSince1970: Double(milliseconds) / 1_000)
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return (components.year ?? 0) * 10_000
            + (components.month ?? 0) * 100
            + (components.day ?? 0)
    }

    private static func sanitized(_ rows: [PlaySegment]) -> [PlaySegment] {
        rows.compactMap { item in
            guard item.startedAt <= item.endedAt,
                  item.to >= item.from,
                  item.from >= 0,
                  item.activeMs >= 0 else {
                return nil
            }
            return PlaySegment(
                startedAt: item.startedAt,
                endedAt: item.endedAt,
                activeMs: min(item.activeMs, item.endedAt - item.startedAt),
                from: item.from,
                to: item.to
            )
        }
        .sorted { left, right in
            if left.startedAt != right.startedAt { return left.startedAt < right.startedAt }
            return left.from < right.from
        }
    }

    private static func int64(_ raw: Any?) -> Int64? {
        guard let raw, !(raw is Bool) else { return nil }
        if let value = raw as? Int64 { return value }
        if let value = raw as? Int { return Int64(value) }
        if let value = raw as? Double {
            guard value.isFinite, value >= Double(Int64.min), value <= Double(Int64.max) else { return nil }
            return Int64(value)
        }
        if let value = raw as? NSNumber {
            let double = value.doubleValue
            guard double.isFinite, double >= Double(Int64.min), double <= Double(Int64.max) else { return nil }
            return Int64(double)
        }
        if let value = raw as? String {
            return int64(Double(value))
        }
        return nil
    }

    private static func int(_ raw: Any?) -> Int? {
        guard let value = int64(raw), value >= Int64(Int.min), value <= Int64(Int.max) else { return nil }
        return Int(value)
    }
}

/// In-memory resume/background clock shared by every scoreboard save path.
/// A resume only opens a new segment once real play progress happens.
final class PlaySessionTracker: @unchecked Sendable {
    static let shared = PlaySessionTracker()

    private let lock = NSLock()
    private var resumedAtByID: [String: Int64] = [:]
    private var resumeEventsByID: [String: [Int64]] = [:]
    private var activeID: String?
    private var backgroundAtMs: Int64 = 0

    static func nowMilliseconds() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1_000)
    }

    func bindResumedBoard(recordID: String, atMs: Int64 = PlaySessionTracker.nowMilliseconds()) {
        lock.lock()
        activeID = recordID
        markSessionResumedLocked(recordID, atMs: atMs)
        lock.unlock()
    }

    func bindResumedBoard(recordID: String, at date: Date) {
        bindResumedBoard(
            recordID: recordID,
            atMs: Int64((date.timeIntervalSince1970 * 1_000).rounded())
        )
    }

    func markSessionResumed(recordID: String, atMs: Int64 = PlaySessionTracker.nowMilliseconds()) {
        lock.lock()
        markSessionResumedLocked(recordID, atMs: atMs)
        lock.unlock()
    }

    func pauseBoardClock(atMs: Int64 = PlaySessionTracker.nowMilliseconds()) {
        lock.lock()
        if activeID != nil, backgroundAtMs == 0 {
            backgroundAtMs = atMs
        }
        lock.unlock()
    }

    func resumeBoardClock(atMs: Int64 = PlaySessionTracker.nowMilliseconds()) {
        lock.lock()
        if let activeID, backgroundAtMs > 0 {
            markSessionResumedLocked(activeID, atMs: max(atMs, backgroundAtMs))
        }
        backgroundAtMs = 0
        lock.unlock()
    }

    func resumedAtMs(forRecordID recordID: String) -> Int64? {
        lock.lock()
        defer { lock.unlock() }
        for key in lookupKeys(for: recordID) {
            if let value = resumedAtByID[key] { return value }
        }
        return nil
    }

    func resumeEventsMs(forRecordID recordID: String) -> [Int64] {
        lock.lock()
        defer { lock.unlock() }
        var events: [Int64] = []
        for key in lookupKeys(for: recordID) {
            events.append(contentsOf: resumeEventsByID[key] ?? [])
        }
        return Array(Set(events)).sorted()
    }

    func forget(recordID: String) {
        lock.lock()
        let keys = lookupKeys(for: recordID) + [recordID]
        for key in Set(keys) {
            resumedAtByID.removeValue(forKey: key)
            resumeEventsByID.removeValue(forKey: key)
        }
        if let activeID, Set(lookupKeys(for: activeID) + [activeID]).contains(recordID) {
            self.activeID = nil
        }
        lock.unlock()
    }

    func resetAll() {
        lock.lock()
        resumedAtByID.removeAll()
        resumeEventsByID.removeAll()
        activeID = nil
        backgroundAtMs = 0
        lock.unlock()
    }

    private func markSessionResumedLocked(_ recordID: String, atMs: Int64) {
        let ids = Set([recordID] + lookupKeys(for: recordID))
        for id in ids where !id.isEmpty {
            resumedAtByID[id] = atMs
            var events = resumeEventsByID[id] ?? []
            if events.last != atMs {
                events.append(atMs)
                events.sort()
            }
            resumeEventsByID[id] = events
        }
    }

    private func lookupKeys(for recordID: String) -> [String] {
        var keys = [recordID]
        if let session = ManualResumeSessionStore.sessionID(for: recordID) {
            let uuid = session.uuidString
            keys.append(uuid)
            keys.append(uuid.lowercased())
        }
        if let suffix = recordID.split(separator: "_").last {
            keys.append(String(suffix))
        }
        var seen = Set<String>()
        return keys.filter { seen.insert($0).inserted }
    }
}

/// Applies the HarmonyOS segment clock rules to an iOS `ScoreboardRecord`.
/// Previous records keep their existing segments; old records are upgraded once
/// they carry enough action data. Group, watch and room-authoritative records
/// are deliberately left untouched.
enum PlaySessionRecordPreparer {
    private struct ActionSnapshot {
        let index: Int
        let timestampMs: Int64?
        let fingerprint: String
        let isProgress: Bool
    }

    private enum Keys {
        static let sessionVersion = "sessionVersion"
        static let lastProgressAt = "lastProgressAt"
        static let playSegments = "playSegments"
    }

    static func preparedForSave(
        _ input: ScoreboardRecord,
        finished: Bool,
        finishedAt: Date = Date(),
        fromCoScoringRoom: Bool = false
    ) -> ScoreboardRecord {
        guard !fromCoScoringRoom else { return input }
        let previous: ScoreboardRecord? = ManualResumeSessionStore.load(recordID: input.id)?.draftRecord
            ?? ScoreboardRecordManager.shared.getRecordById(input.id)
        let now = input.endTime ?? (finished ? finishedAt : Date())
        return prepare(input, previous: previous, now: now)
    }

    static func prepareFinishedRecord(_ input: ScoreboardRecord) -> ScoreboardRecord {
        preparedForSave(input, finished: true, finishedAt: input.endTime ?? Date())
    }

    static func prepare(
        _ input: ScoreboardRecord,
        previous: ScoreboardRecord?,
        now: Date = Date()
    ) -> ScoreboardRecord {
        guard !isExcluded(input) else { return input }
        if let rawVersion = numberOf(input.extraData?[Keys.sessionVersion]),
           Int(rawVersion) != 1 {
            return input
        }
        if input.status == .finished,
           numberOf(input.extraData?[Keys.sessionVersion]) == 1,
           !PlaySessionTimeline.validSegments(in: input).isEmpty {
            return input
        }
        let previous: ScoreboardRecord? = {
            guard let previous,
                  previous.gameType == input.gameType,
                  abs(previous.startTime.timeIntervalSince(input.startTime)) < 0.0005,
                  previous.status != .finished else { return nil }
            return previous
        }()

        let startMs = milliseconds(previous?.startTime ?? input.startTime)
        let nowMs = milliseconds(now)
        let before = snapshots(for: previous)
        let actions = snapshots(for: input)
        let prior = lastProgressIndex(in: before)
        let last = lastProgressIndex(in: actions)

        if previous == nil {
            return prepareFromTimeline(input, actions: actions, startMs: startMs, endMs: endMs(
                record: input,
                startMs: startMs,
                nowMs: nowMs
            ), nowMs: nowMs)
        }

        let changed: Bool = {
            if last != prior { return true }
            guard last >= 0, prior >= 0 else { return false }
            return actions[last].fingerprint != before[prior].fingerprint
        }()

        var intervals = PlaySessionTimeline.validSegments(in: previous)
        if intervals.isEmpty, let previous, prior >= 0 {
            let end = max(startMs, lastPlayedAtMs(previous, snapshots: before))
            let delay = Int64((numberOf(previous.extraData?["threeDrawDelayMs"]) ?? 0).rounded())
            let elapsed: Int64
            if let savedDuration = previous.duration, savedDuration.isFinite {
                elapsed = Int64((savedDuration * 1_000).rounded())
            } else {
                elapsed = end - startMs - delay
            }
            let active = max(0, min(elapsed, end - startMs))
            let first = firstProgressIndex(in: before)
            intervals.append(PlaySegment(
                startedAt: startMs,
                endedAt: end,
                activeMs: active,
                from: first,
                to: prior + 1
            ))
        }

        let priorEnd = intervals.last?.endedAt ?? startMs
        let boundedEnd = max(priorEnd, min(nowMs, milliseconds(input.endTime ?? now)))
        let resume = PlaySessionTracker.shared.resumedAtMs(forRecordID: input.id)
            ?? previous.flatMap { PlaySessionTracker.shared.resumedAtMs(forRecordID: $0.id) }

        if changed {
            let to = max(0, last + 1)
            for index in intervals.indices {
                intervals[index].to = min(intervals[index].to, to)
                intervals[index].from = min(intervals[index].from, intervals[index].to)
            }
            let current = intervals.last
            if current == nil || (resume != nil && resume! > priorEnd) {
                let since = min(boundedEnd, max(resume ?? startMs, priorEnd))
                let from = current?.to ?? firstProgressIndex(in: actions)
                if to > from || boundedEnd > since {
                    intervals.append(PlaySegment(
                        startedAt: since,
                        endedAt: boundedEnd,
                        activeMs: boundedEnd - since,
                        from: from,
                        to: to
                    ))
                }
            } else if let current {
                var extended = current
                extended.activeMs += boundedEnd - extended.endedAt
                extended.endedAt = boundedEnd
                extended.to = to
                intervals[intervals.count - 1] = extended
            }
        }

        var output = input
        output.duration = intervals.isEmpty
            ? input.duration
            : TimeInterval(PlaySessionTimeline.totalActiveMs(intervals)) / 1_000
        var extra = input.extraData ?? [:]
        extra[Keys.sessionVersion] = AnyCodable(1)
        if changed {
            extra[Keys.lastProgressAt] = AnyCodable(boundedEnd)
        } else if let previousLast = previous?.extraData?[Keys.lastProgressAt] {
            extra[Keys.lastProgressAt] = previousLast
        }
        if intervals.isEmpty {
            extra.removeValue(forKey: Keys.playSegments)
        } else {
            extra[Keys.playSegments] = PlaySessionTimeline.encoded(intervals)
        }
        output.extraData = extra
        return output
    }

    /// First save (or session-store finish without a persisted draft): derive
    /// segments from the action timeline, splitting at every actual resume.
    private static func prepareFromTimeline(
        _ input: ScoreboardRecord,
        actions: [ActionSnapshot],
        startMs: Int64,
        endMs: Int64,
        nowMs: Int64
    ) -> ScoreboardRecord {
        let progress = actions.filter { $0.isProgress }
        guard !progress.isEmpty else { return input }

        let events = PlaySessionTracker.shared.resumeEventsMs(forRecordID: input.id)
            .filter { $0 > startMs && $0 < endMs }
        let starts = [startMs] + events.sorted()
        var intervals: [PlaySegment] = []

        for (sittingIndex, sittingStart) in starts.enumerated() {
            let isLast = sittingIndex == starts.count - 1
            let nextStart = isLast ? endMs + 1 : starts[sittingIndex + 1]
            let sittingProgress = progress.filter { entry in
                guard let timestamp = entry.timestampMs else { return false }
                if isLast { return timestamp >= sittingStart && timestamp <= endMs }
                return timestamp >= sittingStart && timestamp < nextStart
            }
            guard let first = sittingProgress.first, let last = sittingProgress.last else { continue }
            let sittingEnd: Int64
            if isLast, input.status == .finished {
                sittingEnd = max(sittingStart, endMs)
            } else {
                sittingEnd = max(sittingStart, last.timestampMs ?? sittingStart)
            }
            let active = max(0, sittingEnd - sittingStart)
            intervals.append(PlaySegment(
                startedAt: sittingStart,
                endedAt: sittingEnd,
                activeMs: active,
                from: first.index,
                to: last.index + 1
            ))
        }
        guard !intervals.isEmpty else { return input }

        var output = input
        output.duration = TimeInterval(PlaySessionTimeline.totalActiveMs(intervals)) / 1_000
        var extra = input.extraData ?? [:]
        extra[Keys.sessionVersion] = AnyCodable(1)
        let lastProgress = progress.last?.timestampMs ?? (input.status == .finished ? endMs : nowMs)
        extra[Keys.lastProgressAt] = AnyCodable(max(startMs, lastProgress))
        extra[Keys.playSegments] = PlaySessionTimeline.encoded(intervals)
        output.extraData = extra
        return output
    }

    private static func isExcluded(_ record: ScoreboardRecord) -> Bool {
        if let syncFrom = record.extraData?["syncFrom"]?.value as? String, syncFrom == "watch" {
            return true
        }
        if record.extraData?["sourceGroupId"] != nil
            || record.extraData?["groupBilliardsSource"] != nil {
            return true
        }
        return false
    }

    private static func snapshots(for record: ScoreboardRecord?) -> [ActionSnapshot] {
        guard let record else { return [] }
        if let detailed = record.detailedActions, !detailed.isEmpty {
            return detailed.enumerated().map { index, action in
                ActionSnapshot(
                    index: index,
                    timestampMs: action.epochMilliseconds,
                    fingerprint: fingerprint(action),
                    isProgress: isProgress(action)
                )
            }
        }
        return record.actions.enumerated().map { index, raw in
            let parts = raw.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            let timestampMs = parts.first.flatMap { Double($0) }.flatMap { value -> Int64? in
                guard value.isFinite else { return nil }
                if value > 1_000_000_000_000 { return Int64(value.rounded()) }
                if value > 1_000_000_000 { return Int64((value * 1_000).rounded()) }
                return nil
            }
            let command = parts.count > 1 ? String(parts[1]) : raw
            let normalized = command.lowercased()
            let isProgress = !(normalized.contains("layout:")
                || normalized.hasPrefix("rename")
                || normalized.contains("|rename")
                || normalized == "start"
                || normalized == "finish"
                || normalized == "game_end"
                || normalized == "game_start")
            return ActionSnapshot(
                index: index,
                timestampMs: timestampMs,
                fingerprint: raw,
                isProgress: isProgress
            )
        }
    }

    private static func isProgress(_ action: DetailedScoreAction) -> Bool {
        switch action.type {
        case .matchStarted, .matchFinished:
            return false
        default:
            break
        }
        if let code = action.operationCode {
            if code == "abandoned_snapshot" || code == "sj_claim_dealer" { return false }
        }
        return true
    }

    private static func fingerprint(_ action: DetailedScoreAction) -> String {
        [
            action.type.rawValue,
            action.epochMilliseconds.map(String.init) ?? "",
            action.operationCode ?? "",
            action.operationPayload ?? "",
            action.team?.rawValue ?? "",
            action.scores.map(String.init).joined(separator: ","),
            action.setScores.map(String.init).joined(separator: ","),
            action.scoreChange.map(String.init) ?? "",
            action.winner?.rawValue ?? ""
        ].joined(separator: "|")
    }

    private static func lastProgressIndex(in actions: [ActionSnapshot]) -> Int {
        actions.lastIndex(where: \.isProgress) ?? -1
    }

    private static func firstProgressIndex(in actions: [ActionSnapshot]) -> Int {
        actions.firstIndex(where: \.isProgress) ?? 0
    }

    private static func lastPlayedAtMs(
        _ record: ScoreboardRecord,
        snapshots: [ActionSnapshot]
    ) -> Int64 {
        let startMs = milliseconds(record.startTime)
        if let saved = numberOf(record.extraData?[Keys.lastProgressAt]) {
            let value = saved > 1_000_000_000_000 ? Int64(saved) : Int64((saved * 1_000).rounded())
            if value >= startMs { return value }
        }
        if let timestamp = snapshots.last(where: \.isProgress)?.timestampMs, timestamp >= startMs {
            return timestamp
        }
        return startMs
    }

    private static func endMs(record: ScoreboardRecord, startMs: Int64, nowMs: Int64) -> Int64 {
        max(startMs, min(nowMs, milliseconds(record.endTime ?? Date(timeIntervalSince1970: Double(nowMs) / 1_000))))
    }

    private static func milliseconds(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1_000).rounded())
    }

    private static func numberOf(_ raw: AnyCodable?) -> Double? {
        guard let value = raw?.value, !(value is Bool) else { return nil }
        if let number = value as? Double { return number.isFinite ? number : nil }
        if let number = value as? Int { return Double(number) }
        if let number = value as? Int64 { return Double(number) }
        if let number = value as? NSNumber {
            let double = number.doubleValue
            return double.isFinite ? double : nil
        }
        return nil
    }
}

extension ManualScoreboardResumeState {
    /// A read-only projection of the live manual draft used as the previous
    /// record when computing play segments. It never enters the history store.
    var draftRecord: ScoreboardRecord {
        ScoreboardRecord(
            id: recordId,
            gameType: gameType,
            startTime: startTime,
            endTime: nil,
            duration: max(0, updatedAt.timeIntervalSince(startTime)),
            team1Name: team1Name,
            team2Name: team2Name,
            team1FinalScore: team1FinalScore,
            team2FinalScore: team2FinalScore,
            team1SetScore: team1SetScore,
            team2SetScore: team2SetScore,
            winner: winner,
            winnerIdentity: winnerIdentity,
            actions: actions,
            detailedActions: detailedActions,
            setResults: setResults,
            totalScoreChanges: totalScoreChanges,
            extraData: extraData,
            projectConfiguration: projectConfiguration,
            stateSnapshot: stateSnapshot,
            status: .draft
        )
    }
}
