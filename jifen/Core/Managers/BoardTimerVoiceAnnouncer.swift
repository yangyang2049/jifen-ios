//
//  BoardTimerVoiceAnnouncer.swift
//  jifen
//
//  Pre-recorded board-timer voice clips (Harmony rawfile 1:1).
//

import Combine
import Foundation
import TimerCore

@MainActor
final class BoardTimerVoiceAnnouncer {
    static let shared = BoardTimerVoiceAnnouncer()

    private let primary: SoundManager
    private let secondary: SoundManager
    private var scheduledStart: Task<Void, Never>?
    private var scheduledCue: Task<Void, Never>?
    private var interruption: AnyCancellable?

    init(session: AppAudioPlaybackSession? = nil) {
        let session = session ?? .shared
        primary = SoundManager(session: session)
        secondary = SoundManager(session: session)
        interruption = session.onInterruption { [weak self] in self?.cancelScheduled() }
    }

    func playControl(_ sound: BoardTimerVoice.ControlSound) {
        playBaseName(sound.rawValue)
    }

    /// Player switch cue: neutral ding (Android parity — no color announcements).
    func playPlayerSwitchCue() {
        playBaseName(BoardTimerVoice.countdownCompletionSoundBaseName, preferSecondaryChannel: true, localeAware: false)
    }

    func playByoyomiPhrase(periodsRemaining: Int) {
        let phrase = BoardTimerVoice.byoyomiPhrase(periodsRemaining: periodsRemaining)
        playBaseName(phrase.rawValue)
    }

    /// Standalone countdown completion uses a short neutral ding on every locale.
    func playCountdownCompletion() {
        playBaseName(BoardTimerVoice.countdownCompletionSoundBaseName, localeAware: false)
    }

    /// Start clip, then play the player switch cue after the start clip ends.
    func playStartThenSchedulePlayer1() {
        cancelScheduled()
        let name = BoardTimerVoice.resolvedSoundName(BoardTimerVoice.ControlSound.start.rawValue)
        scheduledStart = primary.playSound(name) { [weak self] result in
            self?.scheduledStart = nil
            guard result == .started else { return }
            // Measure from the actual start, not the request for audio hardware.
            self?.scheduledCue = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(BoardTimerVoice.postStartPlayerAnnouncementDelayMs()))
                guard !Task.isCancelled else { return }
                self?.playPlayerSwitchCue()
            }
        }
    }

    func playResumeWithSwitchCue() {
        cancelScheduled()
        playControl(.resume)
        playPlayerSwitchCue()
    }

    func cancelScheduled() {
        scheduledCue?.cancel()
        scheduledCue = nil
        if let scheduledStart { primary.cancelPending(matching: scheduledStart) }
        scheduledStart = nil
        secondary.cancelPending()
    }

    private func playBaseName(
        _ baseName: String,
        preferSecondaryChannel: Bool = false,
        localeAware: Bool = true
    ) {
        let resolved = localeAware ? BoardTimerVoice.resolvedSoundName(baseName) : baseName
        let channel = preferSecondaryChannel ? secondary : primary
        channel.playSound(resolved)
    }
}
