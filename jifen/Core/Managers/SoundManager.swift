//
//  SoundManager.swift
//  jifen
//
//  Sound effects manager
//

import AVFoundation
import Combine
import Foundation
import Observation
import ScoreCore

enum SoundPlaybackOutcome: Equatable {
    case started
    case stopped
    case disabledBySettings
    case unavailable
}

/// A clip owns its player on a background actor. Loading, preparing and releasing
/// audio hardware can all block, even when the session is already active.
private actor SoundClip {
    private var player: AVAudioPlayer?
    private var delegate: Delegate?

    func play(_ url: URL, onFinish: @escaping @MainActor @Sendable () -> Void) throws {
        try Task.checkCancellation()
        let player = try AVAudioPlayer(contentsOf: url)
        let delegate = Delegate(onFinish: onFinish)
        player.delegate = delegate
        guard player.prepareToPlay() else { throw AppAudioPlaybackSession.AudioError.playbackFailed }
        try Task.checkCancellation()
        guard player.play() else { throw AppAudioPlaybackSession.AudioError.playbackFailed }
        self.player = player
        self.delegate = delegate
    }

    func stop() {
        player?.delegate = nil
        player?.stop()
        player = nil
        delegate = nil
    }

    private nonisolated final class Delegate: NSObject, AVAudioPlayerDelegate {
        let onFinish: @MainActor @Sendable () -> Void

        init(onFinish: @escaping @MainActor @Sendable () -> Void) {
            self.onFinish = onFinish
        }

        func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
            Task { @MainActor [onFinish] in onFinish() }
        }

        func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
            Task { @MainActor [onFinish] in onFinish() }
        }
    }
}

/// Each channel has its own current clip. The tool and scoreboard channel is
/// shared, while the board timer can overlap a control phrase with a switch cue.
@MainActor
@Observable
final class SoundManager {
    static let shared = SoundManager()

    private(set) var activeSoundName: String?
    @ObservationIgnored private var pendingName: String?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var clip: SoundClip?
    @ObservationIgnored private let session: AppAudioPlaybackSession

    @ObservationIgnored private var interruption: AnyCancellable?

    init(session: AppAudioPlaybackSession? = nil) {
        self.session = session ?? .shared
        interruption = self.session.onInterruption { [weak self] in self?.stopSound() }
    }

    /// The result describes actual playback. A superseded request sends no late feedback.
    @discardableResult
    func playSound(
        _ soundName: String,
        onResult: ((SoundPlaybackOutcome) -> Void)? = nil
    ) -> Task<Void, Never>? {
        guard PreferencesManager.shared.soundEnabled else {
            onResult?(.disabledBySettings)
            return nil
        }
        guard let url = resolveSoundURL(soundName) else {
            onResult?(.unavailable)
            return nil
        }
        stopSound()
        let next = SoundClip()
        clip = next
        pendingName = soundName
        let finish: @MainActor @Sendable () -> Void = { [weak self, weak next] in
            guard let self, let next, self.clip === next else { return }
            self.stopSound()
        }
        let task = session.enqueue {
            guard PreferencesManager.shared.soundEnabled else {
                self.clear()
                onResult?(.disabledBySettings)
                return
            }
            try await next.play(url, onFinish: finish)
            guard !Task.isCancelled, self.clip === next else { return }
            self.pending = nil
            self.pendingName = nil
            self.activeSoundName = soundName
            onResult?(.started)
        } onFailure: { error in
            self.clear()
            onResult?(.unavailable)
            #if DEBUG
            print("Error playing sound: \(error)")
            #endif
        }
        pending = task
        return task
    }

    @discardableResult
    func toggleSound(
        _ soundName: String,
        onResult: ((SoundPlaybackOutcome) -> Void)? = nil
    ) -> Task<Void, Never>? {
        if (pendingName ?? activeSoundName) == soundName {
            stopSound()
            onResult?(.stopped)
            return nil
        }
        return playSound(soundName, onResult: onResult)
    }

    func stopSound() {
        pending?.cancel()
        if let clip { Task { await clip.stop() } }
        clear()
    }

    private func clear() {
        pending = nil
        pendingName = nil
        clip = nil
        activeSoundName = nil
    }

    func stopIfPlaying(_ names: Set<String>) {
        if let current = pendingName ?? activeSoundName, names.contains(current) {
            stopSound()
        }
    }

    func cancelPending(matching request: Task<Void, Never>? = nil) {
        guard let pending, request == nil || pending == request else { return }
        stopSound()
    }

    private func resolveSoundURL(_ soundName: String) -> URL? {
        // First try: root bundle (most common)
        if let bundleUrl = Bundle.main.url(forResource: soundName, withExtension: "mp3") {
            return bundleUrl
        }
        // Second try: Resources subdirectory
        if let resourceUrl = Bundle.main.url(forResource: soundName, withExtension: "mp3", subdirectory: "Resources") {
            return resourceUrl
        }
        // Third try: direct path in Resources folder
        if let resourcesPath = Bundle.main.resourcePath {
            let filePath = (resourcesPath as NSString).appendingPathComponent("Resources/\(soundName).mp3")
            if FileManager.default.fileExists(atPath: filePath) {
                return URL(fileURLWithPath: filePath)
            }
        }
        return nil
    }
}

@MainActor
protocol ScoreSpeechOutput {
    var isBusy: Bool { get }
    func hasVoice(for language: SportsVoiceLanguage) -> Bool
    func speak(_ texts: [String], language: SportsVoiceLanguage)
    func stop()
}

@MainActor
private final class SystemScoreSpeech: NSObject, ScoreSpeechOutput, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()

    private var preview: AVSpeechUtterance?
    private var onPreview: ((VoicePreviewPhase) -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
        synthesizer.usesApplicationAudioSession = true
    }

    var isBusy: Bool { synthesizer.isSpeaking || synthesizer.isPaused }

    func hasVoice(for language: SportsVoiceLanguage) -> Bool {
        SportsVoiceSupport.voice(for: language) != nil
    }

    func speak(_ texts: [String], language: SportsVoiceLanguage) {
        guard let voice = SportsVoiceSupport.voice(for: language) else { return }
        for text in texts {
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = voice
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate
            synthesizer.speak(utterance)
        }
    }

    func playPreview(voice: AVSpeechSynthesisVoice, sample: String, update: @escaping (VoicePreviewPhase) -> Void) {
        let utterance = AVSpeechUtterance(string: sample)
        utterance.voice = voice
        preview = utterance
        onPreview = update
        synthesizer.speak(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        previewEvent(utterance, phase: .playing)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        previewEvent(utterance, phase: .idle)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        previewEvent(utterance, phase: .idle)
    }

    nonisolated private func previewEvent(_ utterance: AVSpeechUtterance, phase: VoicePreviewPhase) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, let preview, ObjectIdentifier(preview) == id else { return }
            let update = onPreview
            if phase == .idle {
                self.preview = nil
                self.onPreview = nil
            }
            update?(phase)
        }
    }

    func stopPreview() {
        guard preview != nil else { return }
        stop()
    }

    func stop() {
        preview = nil
        onPreview = nil
        synthesizer.stopSpeaking(at: .immediate)
    }
}

enum VoicePreviewPhase: Sendable { case idle, loading, playing, failed }

@MainActor
final class ScoreVoiceAnnouncer {
    static let shared = ScoreVoiceAnnouncer()

    private let session: AppAudioPlaybackSession
    private let output: ScoreSpeechOutput
    private var interruption: AnyCancellable?
    private var speechGeneration: UInt64 = 0
    private var scoreGeneration: UInt64 = 0
    private var scoreChangeTask: Task<Void, Never>?
    private var sessionGate = SportsVoiceSessionGate()

    init(session: AppAudioPlaybackSession? = nil, output: ScoreSpeechOutput? = nil) {
        self.session = session ?? .shared
        self.output = output ?? SystemScoreSpeech()
        interruption = self.session.onInterruption { [weak self] in self?.stop() }
    }

    private var previewID: UUID?
    private var previewUpdate: ((VoicePreviewPhase) -> Void)?
    private var previewTimeout: Task<Void, Never>?

    func preview(id: UUID, update: @escaping (VoicePreviewPhase) -> Void) {
        guard let speech = output as? SystemScoreSpeech, !speech.isBusy, scoreChangeTask == nil,
              let language = SportsVoiceSupport.language else { update(.failed); return }
        cancelPreview()
        previewID = id
        previewUpdate = update
        update(.loading)
        previewTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled else { return }
            self?.cancelPreview(id: id, failed: true)
        }
        session.enqueue(isCurrent: { [weak self] in self?.previewID == id }) { [weak self] in
            guard let self, self.previewID == id else { return }
            guard !speech.isBusy, language == SportsVoiceSupport.language,
                  let voice = SportsVoiceSupport.voice(for: language) else {
                self.cancelPreview(id: id, failed: true)
                return
            }
            let sample = language.localization.hasPrefix("zh") ? "语音播报，一比零" : "Score announcement. One, zero."
            speech.playPreview(voice: voice, sample: sample) { [weak self] phase in
                guard let self, self.previewID == id else { return }
                if phase == .idle { self.cancelPreview(id: id) }
                else { self.previewUpdate?(phase) }
            }
        } onFailure: { [weak self] _ in self?.cancelPreview(id: id, failed: true) }
    }

    func cancelPreview(id: UUID? = nil, failed: Bool = false) {
        guard let current = previewID, id == nil || current == id else { return }
        previewID = nil
        previewTimeout?.cancel()
        previewTimeout = nil
        (output as? SystemScoreSpeech)?.stopPreview()
        let update = previewUpdate
        previewUpdate = nil
        update?(failed ? .failed : .idle)
    }

    func beginSession(_ id: UUID) {
        guard sessionGate.beginSession(id) else { return }
        stop()
    }

    @discardableResult
    func prepareToEnable() -> Bool {
        guard let language = SportsVoiceSupport.language else { return false }
        guard output.hasVoice(for: language) else {
            presentDownloadGuide(language)
            return false
        }
        return true
    }

    func refreshAfterForeground() {
        // Leaving the foreground cancels speech. An idle app must not wait for
        // the system voice service. Enabling and playing both recheck voices.
        guard scoreChangeTask != nil || output.isBusy else { return }
        guard let language = SportsVoiceSupport.language,
              output.hasVoice(for: language) else { stop(); return }
    }

    private func presentDownloadGuide(_ language: SportsVoiceLanguage) {
        NotificationCenter.default.post(name: .sportsVoiceNeedsDownload, object: nil, userInfo: [
            "title": SportsVoiceSupport.template("voice_download_title", language: language) ?? "",
            "message": SportsVoiceSupport.template("voice_download_guide", language: language) ?? ""
        ])
    }

    /// Validate restored voice-enabled matches even when their opening call was already spoken.
    func checkSessionVoice() {
        _ = playbackLanguage()
    }

    private func playbackLanguage() -> SportsVoiceLanguage? {
        let target = SportsVoiceSupport.language
        let available = target.map { output.hasVoice(for: $0) } ?? false
        switch sessionGate.evaluate(language: target, voiceAvailable: available) {
        case .unsupported: stop(); return nil
        case .missingVoice(let showDownloadGuide):
            stop()
            if showDownloadGuide, let language = target { presentDownloadGuide(language) }
            return nil
        case .ready: return target
        }
    }

    /// International-standard scoreboard voice (BWF / ITTF / ITF).
    func speak(_ payload: VoiceAnnouncementPayload) {
        speak([payload])
    }

    /// Speaks one reducer event as an atomic, ordered batch. This prevents a
    /// delayed score call from interrupting the following interval/change-ends call.
    func speak(_ payloads: [VoiceAnnouncementPayload]) {
        guard let language = playbackLanguage() else { return }
        var texts: [String] = []
        for payload in payloads {
            let announceServer = UserDefaults.standard.object(forKey: "pingpongAnnounceServer") as? Bool ?? true
            guard let text = SportsVoiceSupport.message(payload, language: language, announceServer: announceServer) else { stop(); return }
            if !text.isEmpty { texts.append(text) }
        }
        guard !texts.isEmpty else { return }

        cancelPreview()
        let policy = VoiceAnnouncementBatchPolicy.queuePolicy(payloads)
        // An append supersedes a sleeping debounce, but follows a score already
        // in the session queue. Undo and a newer score can still invalidate it.
        cancelDebounce()
        if policy == .latestScore {
            scoreGeneration &+= 1
            scoreChangeTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(420))
                guard !Task.isCancelled, let self else { return }
                self.scoreChangeTask = nil
                self.speakTexts(texts, language: language, policy: policy)
            }
        } else {
            speakTexts(texts, language: language, policy: policy)
        }
    }

    private func cancelDebounce() {
        scoreChangeTask?.cancel()
        scoreChangeTask = nil
    }

    func cancelPendingScore() {
        cancelDebounce()
        scoreGeneration &+= 1
    }

    func stop() {
        cancelPreview()
        cancelPendingScore()
        speechGeneration &+= 1
        output.stop()
    }

    private func speakTexts(
        _ texts: [String],
        language: SportsVoiceLanguage,
        policy: VoiceAnnouncementQueuePolicy
    ) {
        if policy != .append {
            speechGeneration &+= 1
            output.stop()
        }
        let generation = speechGeneration
        let score = scoreGeneration
        session.enqueue(isCurrent: { [weak self] in
            self?.speechGeneration == generation
                && (policy != .latestScore || self?.scoreGeneration == score)
                && SportsVoiceSupport.language == language
        }) { [weak self] in
            self?.output.speak(texts, language: language)
        } onFailure: { error in
            #if DEBUG
            print("Error preparing speech audio: \(error)")
            #endif
        }
    }
}
