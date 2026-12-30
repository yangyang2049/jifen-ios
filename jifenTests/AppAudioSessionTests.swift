import AVFoundation
import ScoreCore
import XCTest
@testable import jifen

@MainActor
final class AppAudioSessionTests: XCTestCase {
    func testAnnouncementVolumeReminderThresholdAndCooldown() {
        var reminder = AnnouncementVolumeReminder()
        XCTAssertFalse(reminder.shouldShow(volume: 0.3, now: 1))
        XCTAssertTrue(reminder.shouldShow(volume: 0, now: 2))
        XCTAssertFalse(reminder.shouldShow(volume: 0.2, now: 31))
        XCTAssertTrue(reminder.shouldShow(volume: 0.2, now: 32))
        XCTAssertFalse(reminder.shouldShow(volume: 0.8, now: 33))
        XCTAssertTrue(reminder.shouldShow(volume: 0.1, now: 34))
    }

    func testVoicePreviewCancellationDuringAudioActivationIsScopedToRequest() async {
        let gate = Gate()
        let session = AppAudioPlaybackSession(configure: { await gate.activate($0) })
        let announcer = ScoreVoiceAnnouncer(session: session)
        let id = UUID()
        var phases: [VoicePreviewPhase] = []
        announcer.preview(id: id) { phases.append($0) }
        await fulfillment(of: [gate.entered], timeout: 5)
        announcer.cancelPreview(id: UUID())
        XCTAssertEqual(phases, [.loading])
        announcer.cancelPreview(id: id)
        gate.resume()
        await session.waitUntilIdle()
        XCTAssertEqual(phases, [.loading, .idle])
    }

    func testSetupAndMenuShareSportSpecificVoiceNotes() {
        for type: jifen.GameType in [.pingpong, .badminton, .shuttlecock, .squash, .tennis, .softTennis, .padel,
                                .pickleball, .volleyball, .beachVolleyball, .airVolleyball] {
            let family = VoiceCallNoteFamily(gameType: type)
            for code in ["zh-CN", "en-US"] {
                let key = family?.noteKey(languageCode: code) ?? ""
                XCTAssertFalse(key.isEmpty)
                XCTAssertNotEqual(NSLocalizedString(key, comment: ""), key)
            }
        }
    }

    /// Hold the first request in activation until the test has sent a second command.
    @MainActor
    private final class Gate {
        let entered = XCTestExpectation(description: "First activation started")
        var routes: [AppAudioPlaybackSession.Route] = []
        var cancellations: [Bool] = []
        var restorations = 0
        func restore() { restorations += 1 }
        private var waiting: CheckedContinuation<Void, Never>?

        func activate(_ route: AppAudioPlaybackSession.Route) async {
            routes.append(route)
            if routes.count == 1 {
                await withCheckedContinuation { continuation in
                    waiting = continuation
                    entered.fulfill()
                }
            }
            cancellations.append(Task.isCancelled)
        }

        func resume() {
            waiting?.resume()
            waiting = nil
        }
    }

    @MainActor
    private final class FakeRecorder: VoiceNoteRecorder {
        weak var delegate: AVAudioRecorderDelegate?
        var isRecording = false
        var canStart = true
        var stops = 0

        func record(forDuration duration: TimeInterval) -> Bool {
            isRecording = canStart
            return isRecording
        }

        func stop() { isRecording = false; stops += 1 }
        func updateMeters() {}
        func averagePower(forChannel channelNumber: Int) -> Float { -60 }
    }

    @MainActor
    private final class Speech: ScoreSpeechOutput {
        var isBusy = false
        var checks = 0
        var batches: [[String]] = []
        func hasVoice(for language: SportsVoiceLanguage) -> Bool { checks += 1; return true }
        func speak(_ texts: [String], language: SportsVoiceLanguage) { batches.append(texts) }
        func stop() {}
    }

    private func enableSound() {
        let original = PreferencesManager.shared.soundEnabled
        PreferencesManager.shared.soundEnabled = true
        addTeardownBlock { @MainActor in PreferencesManager.shared.soundEnabled = original }
    }

    func testSecondTapStopsWhistleWhileActivationIsPending() async throws {
        enableSound()
        let gate = Gate()
        let manager = SoundManager(session: AppAudioPlaybackSession(configure: { await gate.activate($0) }))
        var results: [SoundPlaybackOutcome] = []
        let first = try XCTUnwrap(manager.toggleSound("whistle") { results.append($0) })
        await fulfillment(of: [gate.entered], timeout: 3)
        XCTAssertNil(manager.activeSoundName)
        manager.toggleSound("whistle") { results.append($0) }
        gate.resume()
        await first.value
        XCTAssertEqual(results, [.stopped])
        XCTAssertNil(manager.activeSoundName)
        XCTAssertEqual(gate.routes, [.mixedPlayback])
    }

    func testLatestSoundWinsAndCancellationDoesNotBypassActiveSessionChange() async throws {
        enableSound()
        preserveAudioSession()
        let gate = Gate()
        let manager = SoundManager(session: AppAudioPlaybackSession(configure: { route in
            await gate.activate(route)
            try Task.checkCancellation()
            try await AppAudioPlaybackSession.activate(route)
        }))
        defer { manager.stopSound() }
        var results: [SoundPlaybackOutcome] = []
        manager.playSound("whistle") { results.append($0) }
        await fulfillment(of: [gate.entered], timeout: 3)
        manager.playSound("dice") { results.append($0) }
        let last = try XCTUnwrap(manager.playSound("buzzer") { results.append($0) })
        manager.stopIfPlaying(["whistle"])
        await Task.yield()
        XCTAssertEqual(gate.routes.count, 1)
        XCTAssertTrue(results.isEmpty)
        gate.resume()
        await last.value
        XCTAssertEqual(gate.routes, [.mixedPlayback, .mixedPlayback])
        XCTAssertEqual(results, [.started])
        XCTAssertEqual(manager.activeSoundName, "buzzer")
    }

    func testLeavingBoardCancelsPendingSignalWithoutPlayingIt() async throws {
        enableSound()
        let gate = Gate()
        let manager = SoundManager(session: AppAudioPlaybackSession(configure: { await gate.activate($0) }))
        let pending = try XCTUnwrap(manager.playSound("basketball_shot_clock") { _ in XCTFail("Late feedback") })
        await fulfillment(of: [gate.entered], timeout: 3)
        manager.stopIfPlaying(["whistle", "buzzer", "basketball_shot_clock"])
        gate.resume()
        await pending.value
        XCTAssertNil(manager.activeSoundName)
    }

    func testActivationFailureClearsSignalAndPermitsRetry() async {
        enableSound()
        let manager = SoundManager(session: AppAudioPlaybackSession(configure: { _ in
            throw AppAudioPlaybackSession.AudioError.activationFailed
        }))
        var outcomes: [SoundPlaybackOutcome] = []
        for _ in 0..<2 {
            await manager.toggleSound("buzzer") { outcomes.append($0) }?.value
            XCTAssertNil(manager.activeSoundName)
        }
        XCTAssertEqual(outcomes, [.unavailable, .unavailable])
    }

    func testNaturalEndClearsActiveSound() async {
        enableSound()
        preserveAudioSession()
        let manager = SoundManager()
        defer { manager.stopSound() }
        await manager.playSound("basketball_shot_clock")?.value
        XCTAssertEqual(manager.activeSoundName, "basketball_shot_clock")
        let deadline = ContinuousClock.now + .seconds(5)
        while manager.activeSoundName != nil && ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertNil(manager.activeSoundName)
    }

    func testRecordingRouteIsPreservedForEffectsAndRestoredForNextRequest() async {
        @MainActor final class RecorderState {
            var active = true
        }
        let recorder = RecorderState()
        let session = AppAudioPlaybackSession(configure: { route in
            XCTAssertEqual(route, .notePlayback)
        }, hasRecorder: { recorder.active })
        var played = false
        await session.enqueue(start: { played = true }, onFailure: { XCTFail("\($0)") }).value
        XCTAssertTrue(played)
        var blocked = false
        await session.enqueue(.notePlayback, start: { XCTFail("Replaced microphone route") }, onFailure: { _ in
            blocked = true
        }).value
        XCTAssertTrue(blocked)
        recorder.active = false
        var restored = false
        await session.enqueue(.notePlayback, start: { restored = true }, onFailure: { XCTFail("\($0)") }).value
        XCTAssertTrue(restored)
    }

    func testQueuedAnnouncementsKeepOrderAndDiscardInvalidatedBatch() async {
        let gate = Gate()
        let session = AppAudioPlaybackSession(configure: { await gate.activate($0) })
        var valid = true
        var order: [Int] = []
        session.enqueue(isCurrent: { valid }, start: { order.append(1) }, onFailure: { XCTFail("\($0)") })
        await fulfillment(of: [gate.entered], timeout: 3)
        valid = false
        session.enqueue(start: { order.append(2) }, onFailure: { XCTFail("\($0)") })
        let last = session.enqueue(start: { order.append(3) }, onFailure: { XCTFail("\($0)") })
        gate.resume()
        await last.value
        XCTAssertEqual(order, [2, 3])
    }

    func testCancelBeforeRecorderStartsCannotOpenMicrophoneLater() async {
        let gate = Gate()
        let session = AppAudioPlaybackSession(
            configure: { await gate.activate($0) }, restore: { await gate.restore() }
        )
        let notes = RecordNoteAudioManager(session: session) { _ in
            XCTFail("A cancelled request must not even create a recorder after successful activation")
            return FakeRecorder()
        }
        var reasons: [String] = []
        let id = UUID().uuidString
        XCTAssertTrue(notes.startRecording(recordId: id) { reasons.append($0.reason ?? "") })
        await fulfillment(of: [gate.entered], timeout: 3)
        XCTAssertTrue(notes.isRecording)
        XCTAssertFalse(notes.hasRecorder)
        XCTAssertFalse(notes.startRecording(recordId: UUID().uuidString) { _ in XCTFail("Duplicate callback") })
        notes.cancelRecording(for: UUID().uuidString)
        XCTAssertTrue(notes.isRecording)
        notes.cancelRecording(for: id)
        notes.stopRecording()
        gate.resume()
        await session.enqueue(start: {}, onFailure: { XCTFail("\($0)") }).value
        XCTAssertEqual(gate.restorations, 1)
        XCTAssertEqual(reasons, ["cancelled"])
        XCTAssertFalse(notes.isRecording)
        XCTAssertEqual(gate.routes, [.recording, .mixedPlayback])
    }

    func testNotePlaybackUsesExclusiveRouteAndReturnsToMixedEffects() async throws {
        preserveAudioSession()
        let path = try ScoreboardRecordManager.createVoiceNoteTempFile(recordId: UUID().uuidString)
        let notes = RecordNoteAudioManager.shared
        defer {
            notes.stopPlayback()
            ScoreboardRecordManager.deleteVoiceNoteFile(path)
        }
        let clip = try XCTUnwrap(Bundle.main.url(forResource: "buzzer", withExtension: "mp3"))
        try Data(contentsOf: clip).write(to: ScoreboardRecordManager.voiceNoteFileURL(path))
        let started = expectation(description: "Note started")
        let stopped = expectation(description: "Note stopped")
        notes.togglePlayback(relativePath: path) { playing, failure in
            XCTAssertNil(failure)
            if playing { started.fulfill() } else { stopped.fulfill() }
        }
        await fulfillment(of: [started], timeout: 5)
        XCTAssertFalse(AVAudioSession.sharedInstance().categoryOptions.contains(.mixWithOthers))
        notes.stopPlayback()
        await fulfillment(of: [stopped], timeout: 3)
        await AppAudioPlaybackSession.shared.waitUntilIdle()
        XCTAssertEqual(AVAudioSession.sharedInstance().category, .playback)
        XCTAssertTrue(AVAudioSession.sharedInstance().categoryOptions.contains(.mixWithOthers))
    }

    func testFailedOrCancelledExclusiveActivationRestoresBeforeNextRequest() async {
        for route: AppAudioPlaybackSession.Route in [.recording, .notePlayback] {
            for cancel in [true, false] {
                let log = Gate()
                let session = AppAudioPlaybackSession(configure: { request in
                    await log.activate(request)
                    if request == route { throw AppAudioPlaybackSession.AudioError.activationFailed }
                }, restore: { await log.restore() })
                var failures = 0
                let activation = session.enqueue(route, start: { XCTFail("Started without audio") },
                                                 onFailure: { _ in failures += 1 })
                await fulfillment(of: [log.entered], timeout: 3)
                if cancel { activation.cancel() }
                let next = session.enqueue(start: {
                    XCTAssertEqual(log.restorations, 1)
                }, onFailure: { XCTFail("\($0)") })
                log.resume()
                await next.value
                XCTAssertEqual(failures, cancel ? 0 : 1)
                XCTAssertEqual(log.routes, [route, .mixedPlayback])
            }
        }
    }

    func testNoteNaturalEndReleasesExclusiveSessionWithoutAnotherPlaybackRequest() async throws {
        preserveAudioSession()
        let path = try ScoreboardRecordManager.createVoiceNoteTempFile(recordId: UUID().uuidString)
        let notes = RecordNoteAudioManager.shared
        defer {
            notes.stopPlayback()
            ScoreboardRecordManager.deleteVoiceNoteFile(path)
        }
        let clip = try XCTUnwrap(Bundle.main.url(forResource: "basketball_shot_clock", withExtension: "mp3"))
        try Data(contentsOf: clip).write(to: ScoreboardRecordManager.voiceNoteFileURL(path))
        let finished = expectation(description: "Note finished naturally")
        var changes: [Bool] = []
        notes.togglePlayback(relativePath: path) { playing, failure in
            XCTAssertNil(failure)
            changes.append(playing)
            if !playing { finished.fulfill() }
        }
        await fulfillment(of: [finished], timeout: 5)
        await AppAudioPlaybackSession.shared.waitUntilIdle()
        XCTAssertEqual(changes, [true, false])
        XCTAssertTrue(AVAudioSession.sharedInstance().categoryOptions.contains(.mixWithOthers))
    }

    func testScoreSurvivesAppendWhileActivatingAndGoesIdleAfterward() async throws {
        let gate = Gate()
        let session = AppAudioPlaybackSession(configure: { await gate.activate($0) })
        let speech = Speech()
        let announcer = ScoreVoiceAnnouncer(session: session, output: speech)
        // English badminton has a reviewed change-ends cue. Numeric-only locales omit it.
        let defaults = UserDefaults.standard
        let key = "voiceAnnouncementLanguage"
        let original = defaults.object(forKey: key)
        defer { defaults.set(original, forKey: key) }
        defaults.set("en-US", forKey: key)
        let language = try XCTUnwrap(SportsVoiceSupport.language)
        let score = VoiceAnnouncementPayload(
            gameType: .badminton, phase: .scoreChange, leftTeamName: "A", rightTeamName: "B",
            leftScore: 5, rightScore: 3, serverSide: .left
        )
        var change = score
        change.phase = .sideChange
        var warning = score
        warning.phase = .breakWarning
        warning.breakCue = .twentySeconds
        let expected = try [score, change, warning].map {
            try XCTUnwrap(SportsVoiceSupport.message($0, language: language))
        }
        XCTAssertTrue(expected.allSatisfy { !$0.isEmpty })
        announcer.speak(score)
        await fulfillment(of: [gate.entered], timeout: 3)
        announcer.speak(change)
        announcer.speak(warning)
        gate.resume()
        await session.waitUntilIdle()
        XCTAssertEqual(speech.batches, expected.map { [$0] })

        // An isolated score used to leave a completed task in the foreground guard.
        let nextGate = Gate()
        let next = AppAudioPlaybackSession(configure: { await nextGate.activate($0) })
        let single = ScoreVoiceAnnouncer(session: next, output: speech)
        single.speak(score)
        await fulfillment(of: [nextGate.entered], timeout: 3)
        nextGate.resume()
        await next.waitUntilIdle()
        XCTAssertEqual(speech.batches.last, [expected[0]])
        let checks = speech.checks
        single.refreshAfterForeground()
        XCTAssertEqual(speech.checks, checks)
    }

    func testUndoStillDropsScoreWaitingForActivation() async {
        let gate = Gate()
        let session = AppAudioPlaybackSession(configure: { await gate.activate($0) })
        let speech = Speech()
        let announcer = ScoreVoiceAnnouncer(session: session, output: speech)
        announcer.speak(.init(gameType: .badminton, phase: .scoreChange, leftTeamName: "A",
                             rightTeamName: "B", leftScore: 2, rightScore: 1, serverSide: .left))
        await fulfillment(of: [gate.entered], timeout: 3)
        announcer.cancelPendingScore()
        gate.resume()
        await session.waitUntilIdle()
        XCTAssertTrue(speech.batches.isEmpty)
    }

    func testSwitchOnlyCancelsScheduledStartAndNeverResumeOrByoyomi() async {
        enableSound()
        for cue in ["scheduled", "resume", "byoyomi"] {
            let gate = Gate()
            let session = AppAudioPlaybackSession(configure: { route in
                await gate.activate(route)
                throw AppAudioPlaybackSession.AudioError.activationFailed
            })
            let timer = BoardTimerVoiceAnnouncer(session: session)
            switch cue {
            case "scheduled": timer.playStartThenSchedulePlayer1()
            case "resume": timer.playResumeWithSwitchCue()
            default: timer.playByoyomiPhrase(periodsRemaining: 2)
            }
            await fulfillment(of: [gate.entered], timeout: 3)
            timer.cancelScheduled()
            timer.playPlayerSwitchCue()
            gate.resume()
            await session.waitUntilIdle()
            XCTAssertEqual(gate.cancellations, [cue == "scheduled", false], cue)
        }
    }

    func testRecorderOnlyPresentsAfterSuccessfulStartAndCleansUpOnInterruption() async {
        let notifications = NotificationCenter()
        let gate = Gate()
        let session = AppAudioPlaybackSession(
            configure: { await gate.activate($0) }, restore: { await gate.restore() }, notifications: notifications
        )
        let recorder = FakeRecorder()
        var url: URL?
        let notes = RecordNoteAudioManager(session: session) { url = $0; return recorder }
        var events: [String] = []
        let finished = expectation(description: "System interruption closed recorder")
        notes.startRecording(recordId: UUID().uuidString, onStarted: {
            XCTAssertTrue(recorder.isRecording)
            events.append("ready")
        }) { result in
            events.append(result.reason ?? "")
            finished.fulfill()
        }
        await fulfillment(of: [gate.entered], timeout: 3)
        XCTAssertTrue(events.isEmpty)
        gate.resume()
        await session.waitUntilIdle()
        XCTAssertTrue(notes.hasRecorder)
        XCTAssertEqual(events, ["ready"])
        recorder.isRecording = false
        notifications.post(name: AVAudioSession.interruptionNotification, object: nil,
                           userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
        await fulfillment(of: [finished], timeout: 3)
        notes.stopRecording()
        await session.waitUntilIdle()
        XCTAssertEqual(events, ["ready", "interrupted"])
        XCTAssertEqual(recorder.stops, 1)
        XCTAssertFalse(notes.isRecording || notes.hasRecorder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url?.path ?? ""))
        XCTAssertEqual(gate.restorations, 1)
        await session.enqueue(.notePlayback, start: {}, onFailure: { XCTFail("\($0)") }).value
        XCTAssertEqual(gate.routes, [.recording, .notePlayback])
        session.endExclusive(.notePlayback)
        await session.waitUntilIdle()
    }

    func testRecorderStartFailureAndPausedStopBothReleaseSession() async {
        let log = Gate()
        let session = AppAudioPlaybackSession(configure: { _ in }, restore: { await log.restore() })
        let recorder = FakeRecorder()
        let notes = RecordNoteAudioManager(session: session) { _ in recorder }
        var events: [String] = []
        for canStart in [false, true] {
            recorder.canStart = canStart
            notes.startRecording(recordId: UUID().uuidString, onStarted: { events.append("ready") }) {
                events.append($0.reason ?? "")
            }
            await session.waitUntilIdle()
            recorder.isRecording = false
            notes.stopRecording()
            await session.waitUntilIdle()
            XCTAssertFalse(notes.isRecording || notes.hasRecorder)
        }
        XCTAssertEqual(events, ["recording_failed", "ready", "interrupted"])
        XCTAssertEqual(log.restorations, 2)
    }

    func testLosingHeadphonesStopsNoteAndEffectButCategoryChangeDoesNot() async throws {
        preserveAudioSession()
        enableSound()
        let notifications = NotificationCenter()
        let log = Gate()
        let session = AppAudioPlaybackSession(
            configure: { try await AppAudioPlaybackSession.activate($0) },
            restore: { await log.restore() }, notifications: notifications
        )
        let notes = RecordNoteAudioManager(session: session)
        let effects = SoundManager(session: session)
        let path = try ScoreboardRecordManager.createVoiceNoteTempFile(recordId: UUID().uuidString)
        defer {
            effects.stopSound()
            notes.stopPlayback()
            ScoreboardRecordManager.deleteVoiceNoteFile(path)
        }
        let url = try XCTUnwrap(Bundle.main.url(forResource: "buzzer", withExtension: "mp3"))
        try Data(contentsOf: url).write(to: ScoreboardRecordManager.voiceNoteFileURL(path))
        var changes: [Bool] = []
        notes.togglePlayback(relativePath: path) { playing, failure in
            XCTAssertNil(failure)
            changes.append(playing)
        }
        await effects.playSound("buzzer")?.value
        func routeChanged(_ reason: AVAudioSession.RouteChangeReason) async {
            notifications.post(name: AVAudioSession.routeChangeNotification, object: nil,
                               userInfo: [AVAudioSessionRouteChangeReasonKey: reason.rawValue])
            await withCheckedContinuation { continuation in
                DispatchQueue.main.async { continuation.resume() }
            }
            await session.waitUntilIdle()
        }
        await routeChanged(.categoryChange)
        XCTAssertEqual(changes, [true])
        XCTAssertEqual(effects.activeSoundName, "buzzer")
        await routeChanged(.oldDeviceUnavailable)
        XCTAssertEqual(changes, [true, false])
        XCTAssertNil(effects.activeSoundName)
        XCTAssertEqual(log.restorations, 1)
    }
}
