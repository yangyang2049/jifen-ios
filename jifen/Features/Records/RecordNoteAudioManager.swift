//
//  RecordNoteAudioManager.swift
//  jifen
//
//  语音笔记录音/播放单例，1:1 对齐安卓 RecordNoteAudioManager：
//  AAC/m4a、最长 60 秒自动停止、不足 2 秒丢弃、振幅电平表、播放进度回调。
//

import AVFoundation
import Combine
import Foundation

typealias RecordNoteRecordingFailureReason = String

struct RecordNoteRecordingResult {
    let success: Bool
    let relativePath: String?
    let durationMs: Int
    let reason: RecordNoteRecordingFailureReason?

    static func success(path: String, durationMs: Int) -> RecordNoteRecordingResult {
        RecordNoteRecordingResult(success: true, relativePath: path, durationMs: durationMs, reason: nil)
    }

    static func failure(_ reason: RecordNoteRecordingFailureReason) -> RecordNoteRecordingResult {
        RecordNoteRecordingResult(success: false, relativePath: nil, durationMs: 0, reason: reason)
    }
}

typealias RecordNotePlaybackFailureReason = String // missing_file | playback_error
typealias RecordNotePlaybackChanged = @MainActor (_ isPlaying: Bool, _ failure: RecordNotePlaybackFailureReason?) -> Void
typealias RecordNoteRecordingFinished = @MainActor (RecordNoteRecordingResult) -> Void

protocol VoiceNoteRecorder: AnyObject {
    var delegate: AVAudioRecorderDelegate? { get set }
    var isRecording: Bool { get }
    func record(forDuration duration: TimeInterval) -> Bool
    func stop()
    func updateMeters()
    func averagePower(forChannel channelNumber: Int) -> Float
}

extension AVAudioRecorder: VoiceNoteRecorder {}

@MainActor
final class RecordNoteAudioManager: NSObject {
    static let shared = RecordNoteAudioManager()

    private var recorder: VoiceNoteRecorder?
    private var activeTempPath: String?
    private var activeRecordId: String?
    private var recordingStartedAt: Date?
    private var recordingFinished: RecordNoteRecordingFinished?
    private var finishingRecording = false

    private var player: AVAudioPlayer?
    private var playbackChanged: RecordNotePlaybackChanged?
    private var playbackPath: String?

    private let session: AppAudioPlaybackSession
    private let makeRecorder: @MainActor (URL) throws -> VoiceNoteRecorder
    private var interruption: AnyCancellable?
    private var recordingRequest: Task<Void, Never>?
    private var playbackRequest: Task<Void, Never>?

    init(
        session: AppAudioPlaybackSession? = nil,
        makeRecorder: @escaping @MainActor (URL) throws -> VoiceNoteRecorder = RecordNoteAudioManager.createRecorder
    ) {
        self.session = session ?? .shared
        self.makeRecorder = makeRecorder
        super.init()
        interruption = self.session.onInterruption { [weak self] in
            guard let self else { return }
            if isRecording { failActiveRecording("interrupted") }
            stopPlayback()
        }
    }

    private static func createRecorder(_ url: URL) throws -> VoiceNoteRecorder {
        let recorder = try AVAudioRecorder(url: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ])
        recorder.isMeteringEnabled = true
        return recorder
    }

    var hasRecorder: Bool { recorder != nil }
    var isRecording: Bool { recordingFinished != nil || finishingRecording }

    // ---- 录音 ----

    /// 返回 true 表示已接受录音请求，等待会话就绪时同样可以取消。
    @discardableResult
    func startRecording(
        recordId: String,
        onStarted: @escaping @MainActor () -> Void = {},
        onFinished: @escaping RecordNoteRecordingFinished
    ) -> Bool {
        guard !isRecording else { return false }
        let tempPath: String
        do {
            tempPath = try ScoreboardRecordManager.createVoiceNoteTempFile(recordId: recordId)
        } catch {
            onFinished(.failure("file_create_failed"))
            return false
        }
        stopPlayback()
        activeTempPath = tempPath
        activeRecordId = recordId
        recordingFinished = onFinished
        recordingRequest = session.enqueue(.recording) { [weak self] in
            guard let self else { throw CancellationError() }
            let recorder = try self.makeRecorder(ScoreboardRecordManager.voiceNoteFileURL(tempPath))
            recorder.delegate = self
            guard recorder.record(forDuration: Double(ScoreboardRecordVoiceNoteLimits.maximumDurationMs) / 1_000) else {
                recorder.delegate = nil
                throw AppAudioPlaybackSession.AudioError.activationFailed
            }
            self.recordingRequest = nil
            self.recorder = recorder
            self.recordingStartedAt = Date()
            onStarted()
        } onFailure: { [weak self] _ in
            self?.failActiveRecording("recording_failed")
        }
        return true
    }

    /// 用户取消：先摘除回调所有权再 stop，阻断 delegate 重入；删除临时文件并回调 cancelled。
    func cancelRecording(for recordId: String? = nil) {
        guard recordId == nil || recordId == activeRecordId else { return }
        failActiveRecording("cancelled")
    }

    /// 用户停止：同步收尾（stop 会关闭文件），不再依赖 delegate 回调。
    func stopRecording() {
        if recordingRequest != nil {
            cancelRecording()
            return
        }
        guard let recorder else { return }
        guard recorder.isRecording else {
            failActiveRecording("interrupted")
            return
        }
        completeRecording(success: true)
    }

    func currentRecordingDurationMs() -> Int {
        guard let startedAt = recordingStartedAt else { return 0 }
        let elapsed = Int(Date().timeIntervalSince(startedAt) * 1_000)
        return min(max(elapsed, 0), ScoreboardRecordVoiceNoteLimits.maximumDurationMs)
    }

    /// 归一化振幅 0...1（averagePower 由 -60dB 映射）。
    func readCurrentRecordingAmplitude() -> Float {
        guard let recorder else { return 0 }
        recorder.updateMeters()
        let power = recorder.averagePower(forChannel: 0)
        let normalized = (power + 60) / 60
        return min(max(normalized, 0), 1)
    }

    private func failActiveRecording(_ reason: RecordNoteRecordingFailureReason) {
        guard let callback = recordingFinished, !finishingRecording else { return }
        finishingRecording = true
        recordingRequest?.cancel()
        let path = activeTempPath
        recordingFinished = nil
        recorder?.delegate = nil
        recorder?.stop()
        if let path {
            ScoreboardRecordManager.deleteVoiceNoteFile(path)
        }
        cleanupRecordingState()
        callback(.failure(reason))
    }

    private func cleanupRecordingState() {
        recordingRequest = nil
        if recorder != nil { session.endExclusive(.recording) }
        recorder = nil
        activeTempPath = nil
        activeRecordId = nil
        recordingStartedAt = nil
        finishingRecording = false
    }

    /// 统一收尾：校验时长并经 ScoreboardRecordManager 落盘（delegate 与手动停止共用）。
    private func completeRecording(success: Bool) {
        guard let path = activeTempPath, let recordId = activeRecordId,
              let callback = recordingFinished, !finishingRecording else { return }
        finishingRecording = true
        let durationMs = currentRecordingDurationMs()
        recordingFinished = nil
        recorder?.delegate = nil
        recorder?.stop()
        cleanupRecordingState()
        guard success else {
            ScoreboardRecordManager.deleteVoiceNoteFile(path)
            callback(.failure("file_failed"))
            return
        }
        guard ScoreboardRecordVoiceNoteLimits.isDurationValid(durationMs) else {
            ScoreboardRecordManager.deleteVoiceNoteFile(path)
            callback(.failure("too_short"))
            return
        }
        do {
            try ScoreboardRecordManager.shared.updateRecordVoiceNote(
                id: recordId,
                tempRelativePath: path,
                durationMs: durationMs
            )
            callback(.success(path: path, durationMs: durationMs))
        } catch RecordNoteError.recordMissing {
            ScoreboardRecordManager.deleteVoiceNoteFile(path)
            callback(.failure("record_unavailable"))
        } catch {
            ScoreboardRecordManager.deleteVoiceNoteFile(path)
            callback(.failure("save_failed"))
        }
    }
}

extension RecordNoteAudioManager: AVAudioRecorderDelegate {
    /// 只处理 record(forDuration:) 60s 到时的自动停止；用户停止/取消已摘除 delegate，不会进入此回调。
    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        Task { @MainActor [weak self, weak recorder] in
            guard let self, let recorder, self.recorder === recorder else { return }
            self.completeRecording(success: flag)
        }
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        Task { @MainActor [weak self, weak recorder] in
            guard let self, let recorder, self.recorder === recorder else { return }
            self.failActiveRecording("file_failed")
        }
    }
}

// ---- 播放 ----

extension RecordNoteAudioManager: AVAudioPlayerDelegate {
    func togglePlayback(relativePath: String, onChanged: @escaping RecordNotePlaybackChanged) {
        guard !isRecording else { return }
        if playbackPath == relativePath {
            stopPlayback()
            return
        }
        stopPlayback()
        let url = ScoreboardRecordManager.voiceNoteFileURL(relativePath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            onChanged(false, "missing_file")
            return
        }
        playbackPath = relativePath
        playbackChanged = onChanged
        playbackRequest = session.enqueue(.notePlayback) { [weak self] in
            let player = try await Self.preparePlayback(url)
            guard let self, !Task.isCancelled else { throw CancellationError() }
            player.delegate = self
            guard player.play() else { throw AppAudioPlaybackSession.AudioError.playbackFailed }
            self.playbackRequest = nil
            self.player = player
            onChanged(true, nil)
        } onFailure: { [weak self] _ in
            self?.releasePlayer("playback_error")
        }
    }

    @concurrent
    private nonisolated static func preparePlayback(_ url: URL) async throws -> sending AVAudioPlayer {
        let player = try AVAudioPlayer(contentsOf: url)
        guard player.prepareToPlay() else { throw AppAudioPlaybackSession.AudioError.playbackFailed }
        return player
    }

    func stopPlayback() {
        guard playbackPath != nil else { return }
        playbackRequest?.cancel()
        releasePlayer(nil)
    }

    func currentPlaybackPositionMs() -> Int {
        Int((player?.currentTime ?? 0) * 1_000)
    }

    private func releasePlayer(_ failure: RecordNotePlaybackFailureReason?) {
        playbackRequest = nil
        player?.delegate = nil
        player?.stop()
        if player != nil { session.endExclusive(.notePlayback) }
        player = nil
        playbackPath = nil
        let callback = playbackChanged
        playbackChanged = nil
        callback?(false, failure)
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        guard self.player === player else { return }
        releasePlayer(flag ? nil : "playback_error")
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        guard self.player === player else { return }
        releasePlayer("playback_error")
    }
}
