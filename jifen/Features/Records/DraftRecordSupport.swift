import Foundation
import PersistenceCore
import RecordCore
import ScoreCore

/// Text notes for live drafts. Drafts live in the resume repository and are
/// never written into the historical record store, so their annotation is kept
/// in a small keyed overlay and merged into the formal record when the draft
/// ends.
enum DraftRecordNoteStore {
    private static let lock = NSLock()

    static var defaultFileURL: URL {
        if let root = AppTestRuntime.storageRootURL {
            return root.appendingPathComponent("draft-record-notes.json")
        }
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0]
        return base
            .appendingPathComponent("jifen", isDirectory: true)
            .appendingPathComponent("draft-record-notes.json")
    }

    static func note(for recordID: String, fileURL: URL? = nil) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return load(fileURL: fileURL ?? defaultFileURL)[recordID]
    }

    static func setNote(
        _ note: String?,
        for recordID: String,
        fileURL: URL? = nil
    ) throws {
        lock.lock()
        defer { lock.unlock() }
        let resolved = fileURL ?? defaultFileURL
        var notes = load(fileURL: resolved)
        if let normalized = ScoreboardRecordNote.normalize(note) {
            notes[recordID] = normalized
        } else {
            notes.removeValue(forKey: recordID)
        }
        try save(notes, fileURL: resolved)
    }

    @discardableResult
    static func consumeNote(for recordID: String, fileURL: URL? = nil) -> String? {
        lock.lock()
        defer { lock.unlock() }
        let resolved = fileURL ?? defaultFileURL
        var notes = load(fileURL: resolved)
        guard let note = notes.removeValue(forKey: recordID) else { return nil }
        try? save(notes, fileURL: resolved)
        return note
    }

    // Keep the original text-only JSON readable by older versions. Draft audio
    // uses a separate index and the same local files as completed records.
    private static var voiceIndex: URL {
        defaultFileURL.deletingLastPathComponent().appendingPathComponent("draft-voice-notes.json")
    }

    private static func loadVoiceNotes() throws -> [String: ScoreboardRecordVoiceNote] {
        guard FileManager.default.fileExists(atPath: voiceIndex.path) else { return [:] }
        return try JSONDecoder().decode([String: ScoreboardRecordVoiceNote].self, from: Data(contentsOf: voiceIndex))
    }

    static func voiceNote(for id: String) -> ScoreboardRecordVoiceNote? {
        lock.lock()
        defer { lock.unlock() }
        return try? loadVoiceNotes()[id]
    }

    static func hasAnnotation(for id: String, fileURL: URL? = nil) -> Bool {
        note(for: id, fileURL: fileURL) != nil || voiceNote(for: id) != nil
    }

    static func voicePaths() throws -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return Set(try loadVoiceNotes().values.map { $0.relativePath })
    }

    @discardableResult
    static func setVoiceNote(_ note: ScoreboardRecordVoiceNote?, for id: String) throws -> ScoreboardRecordVoiceNote? {
        lock.lock()
        defer { lock.unlock() }
        var notes = try loadVoiceNotes()
        let previous = notes[id]
        guard previous != note else { return previous }
        notes[id] = note
        try FileManager.default.createDirectory(at: voiceIndex.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(notes).write(to: voiceIndex, options: .atomic)
        return previous
    }

    private static func load(fileURL: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: fileURL),
              let notes = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return notes
    }

    private static func save(_ notes: [String: String], fileURL: URL) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let data = try JSONEncoder().encode(notes)
        try data.write(to: fileURL, options: .atomic)
    }
}

/// One recoverable live draft plus the resume session it came from.
struct ResumeDraftRecord {
    let sessionId: UUID
    let record: ScoreboardRecord
    let readOnly: Bool
    let lastProgressAt: TimeInterval
}

/// Projects live resume snapshots into draft rows. The historical record store
/// stays finished-only; this catalog is read on demand for the list, detail
/// and note overlay.
enum ResumeDraftRecordLoader {
    static func loadAll(
        rootURL: URL = ResumeSessionRepository.defaultRootURL(),
        noteFileURL: URL? = nil
    ) -> [ResumeDraftRecord] {
        ResumeSessionRepository.liveSummariesSync(rootURL: rootURL).compactMap { entry in
            descriptor(for: entry, rootURL: rootURL, noteFileURL: noteFileURL)
        }
    }

    static func summaries(
        rootURL: URL = ResumeSessionRepository.defaultRootURL(),
        noteFileURL: URL? = nil
    ) -> [ScoreboardRecordSummary] {
        loadAll(rootURL: rootURL, noteFileURL: noteFileURL).map { descriptor in
            var summary = ScoreboardRecordSummary(from: descriptor.record)
            summary.status = .draft
            summary.readOnlyDraft = descriptor.readOnly ? true : nil
            summary.lastProgressAt = descriptor.lastProgressAt
            return summary
        }
    }

    static func load(
        recordID: String,
        rootURL: URL = ResumeSessionRepository.defaultRootURL(),
        noteFileURL: URL? = nil
    ) -> ResumeDraftRecord? {
        loadAll(rootURL: rootURL, noteFileURL: noteFileURL)
            .first { $0.record.id == recordID }
    }

    static func load(
        sessionID: UUID,
        rootURL: URL = ResumeSessionRepository.defaultRootURL(),
        noteFileURL: URL? = nil
    ) -> ResumeDraftRecord? {
        loadAll(rootURL: rootURL, noteFileURL: noteFileURL)
            .first { $0.sessionId == sessionID }
    }

    /// Closing a session with real progress (or a note) hides it from Home;
    /// only a blank session without notes is discarded.
    static func closeAction(
        sessionID: UUID,
        rootURL: URL = ResumeSessionRepository.defaultRootURL(),
        noteFileURL: URL? = nil
    ) -> UnfinishedCloseAction {
        guard let envelope = try? ResumeSessionRepository.loadEnvelope(
            sessionId: sessionID,
            rootURL: rootURL
        ) else {
            return .hide
        }
        if envelope.payloadKind == .manualState {
            guard let state = try? JSONDecoder().decode(
                ManualScoreboardResumeState.self,
                from: envelope.payload
            ), state.schemaVersion == ManualScoreboardResumeState.currentSchemaVersion else {
                return .hide
            }
            if state.hasMeaningfulScoreOrTimerProgress {
                return .hide
            }
            if DraftRecordNoteStore.hasAnnotation(
                for: state.recordId,
                fileURL: noteFileURL
            ) {
                return .hide
            }
            if DraftRecordNoteStore.hasAnnotation(
                for: envelope.sessionId.uuidString,
                fileURL: noteFileURL
            ) {
                return .hide
            }
            return .discard
        }
        do {
            if try AbandonedResumeRecordBuilder.buildDraft(envelope: envelope) != nil {
                return .hide
            }
            return DraftRecordNoteStore.hasAnnotation(
                for: envelope.sessionId.uuidString,
                fileURL: noteFileURL
            ) ? .hide : .discard
        } catch {
            // Unknown or damaged payloads are never destructively discarded.
            return .hide
        }
    }

    private static func descriptor(
        for entry: ResumeSessionSummary,
        rootURL: URL,
        noteFileURL: URL?
    ) -> ResumeDraftRecord? {
        guard let envelope = try? ResumeSessionRepository.loadEnvelope(
            sessionId: entry.sessionId,
            rootURL: rootURL
        ) else {
            return readOnlyFallback(
                for: entry,
                scoreSummary: "",
                noteFileURL: noteFileURL
            )
        }
        do {
            guard var record = try AbandonedResumeRecordBuilder.buildDraft(
                envelope: envelope
            ) else {
                return nil
            }
            if let note = DraftRecordNoteStore.note(
                for: record.id,
                fileURL: noteFileURL
            ) {
                record.note = note
            }
            record.voiceNote = DraftRecordNoteStore.voiceNote(for: record.id) ?? record.voiceNote
            return ResumeDraftRecord(
                sessionId: entry.sessionId,
                record: record,
                readOnly: false,
                lastProgressAt: DraftProgressClock.lastPlayedAt(for: record)
            )
        } catch {
            // Unsupported payload kinds or unknown snapshot versions keep a
            // visible read-only row instead of silently dropping the session.
            return readOnlyFallback(
                for: entry,
                sessionId: envelope.sessionId,
                gameType: envelope.gameType,
                scoreSummary: envelope.scoreSummary,
                startedAtMilliseconds: envelope.startedAtEpochMilliseconds,
                noteFileURL: noteFileURL
            )
        }
    }

    private static func readOnlyFallback(
        for entry: ResumeSessionSummary,
        sessionId: UUID? = nil,
        gameType overrideGameType: ScoreCore.GameType? = nil,
        scoreSummary: String,
        startedAtMilliseconds: Int64? = nil,
        noteFileURL: URL?
    ) -> ResumeDraftRecord? {
        let scoreType = overrideGameType ?? entry.gameType
        guard let appGameType = GameType(scoreCoreGameType: scoreType) else {
            return nil
        }
        let resolvedSessionId = sessionId ?? entry.sessionId
        let left = entry.participants.indices.contains(0)
            ? entry.participants[0].name : "A"
        let right = entry.participants.indices.contains(1)
            ? entry.participants[1].name : "B"
        let scores = parseSummaryScore(scoreSummary)
        var record = ScoreboardRecord(
            id: resolvedSessionId.uuidString,
            gameType: appGameType,
            startTime: Date(
                timeIntervalSince1970: TimeInterval(
                    startedAtMilliseconds ?? entry.updatedAtEpochMilliseconds
                ) / 1_000
            ),
            team1Name: left,
            team2Name: right,
            team1FinalScore: scores.0,
            team2FinalScore: scores.1,
            totalScoreChanges: scores.0 != 0 || scores.1 != 0 ? 1 : 0,
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: AnyCodable(scoreType.rawValue)
            ],
            syncMetadata: ["draftReadOnly": "true"],
            status: .draft
        )
        if let note = DraftRecordNoteStore.note(
            for: record.id,
            fileURL: noteFileURL
        ) {
            record.note = note
        }
        return ResumeDraftRecord(
            sessionId: entry.sessionId,
            record: record,
            readOnly: true,
            lastProgressAt: TimeInterval(entry.updatedAtEpochMilliseconds) / 1_000
        )
    }

    private static func parseSummaryScore(_ summary: String) -> (Int, Int) {
        let parts = summary.split(separator: ":").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard parts.count >= 2,
              let left = Int(parts[0]),
              let right = Int(parts[1]) else {
            return (0, 0)
        }
        return (left, right)
    }
}

/// Finished rows win over a same-ID draft; drafts are otherwise shown without
/// a time limit. Ordering matches the history list (newest start first).
enum ScoreboardDraftList {
    static func merge(
        finished: [ScoreboardRecordSummary],
        drafts: [ScoreboardRecordSummary]
    ) -> [ScoreboardRecordSummary] {
        let finishedIDs = Set(finished.map(\.id))
        var seen = Set<String>()
        var merged = finished
        for draft in drafts where !finishedIDs.contains(draft.id) {
            guard seen.insert(draft.id).inserted else { continue }
            merged.append(draft)
        }
        return merged.sorted {
            $0.timestamp == $1.timestamp ? $0.id < $1.id : $0.timestamp > $1.timestamp
        }
    }
}

extension PersonalRecordEnvelope {
    /// Legacy cloud drafts remain readable but can never be resumed or finished.
    var isDraftNativePayload: Bool {
        nativePayload["status"]?.string == "draft"
    }
}
