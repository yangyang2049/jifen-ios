import SwiftUI
import AVFAudio

enum MediaVolumeHint {
    static var message: String {
        NSLocalizedString(
            "media_volume_hint",
            value: "Sound uses media volume. Use the volume buttons to adjust it.",
            comment: "Hint for whistle sounds and enabled voice announcements"
        )
    }
}

/// A shared cooldown avoids repeating the reminder when Setup immediately starts a game.
struct AnnouncementVolumeReminder {
    private var lastShown: TimeInterval?

    mutating func shouldShow(volume: Float, now: TimeInterval) -> Bool {
        guard volume >= 0, volume < 0.3 else { lastShown = nil; return false }
        if let lastShown, now - lastShown < 30 { return false }
        lastShown = now
        return true
    }
}

@MainActor
private enum SportsVolumeReminder {
    static var gate = AnnouncementVolumeReminder()
    static func shouldShow() -> Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-UITestLowSportsVolume") { return true }
        #endif
        return gate.shouldShow(volume: AVAudioSession.sharedInstance().outputVolume, now: ProcessInfo.processInfo.systemUptime)
    }
}
struct VoiceMediaVolumeHint: ViewModifier {
    let isEnabled: Bool
    var sportsOnlyWhenLow = false
    @State private var hasShownHint = false
    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if isVisible {
                    Text(MediaVolumeHint.message)
                        .font(.footnote)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, Theme.padding)
                        .padding(.vertical, 10)
                        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
                        .frame(maxWidth: 480)
                        .padding(.horizontal, Theme.lg)
                        .padding(.bottom, Theme.lg)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("voice_media_volume_hint")
                }
            }
            .task(id: isEnabled) {
                isVisible = false
                guard isEnabled, !hasShownHint else { return }
                guard !sportsOnlyWhenLow || SportsVolumeReminder.shouldShow() else { return }
                hasShownHint = true
                isVisible = true
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
                isVisible = false
            }
            .onDisappear { isVisible = false }
    }
}

extension VoiceCallNoteFamily {
    func noteKey(languageCode: String) -> String {
        let useZh = languageCode == "zh-CN"
        switch self {
        case .pingPong: return useZh ? "voice_call_note_pingpong_zh" : "voice_call_note_pingpong_en"
        case .badminton: return useZh ? "voice_call_note_badminton_zh" : "voice_call_note_badminton_en"
        case .tennis: return useZh ? "voice_call_note_tennis_zh" : "voice_call_note_tennis_en"
        case .pickleball: return useZh ? "voice_call_note_pickleball_zh" : "voice_call_note_pickleball_en"
        case .volleyball: return useZh ? "voice_call_note_volleyball_zh" : "voice_call_note_volleyball_en"
        case .squash: return useZh ? "voice_call_note_squash_zh" : "voice_call_note_squash_en"
        }
    }
}

struct VoiceOptionsHeader: View {
    let languageCode: String
    let color: Color
    @State private var phase = VoicePreviewPhase.idle
    @State private var requestID = UUID()

    var body: some View {
        HStack(spacing: 6) {
            Text(NSLocalizedString("voice_announcement_language", comment: ""))
                .font(.system(size: 12))
                .foregroundStyle(color)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                if phase == .playing || phase == .loading {
                    cancel()
                } else {
                    let id = UUID()
                    requestID = id
                    ScoreVoiceAnnouncer.shared.preview(id: id) { value in
                        if requestID == id { phase = value }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    switch phase {
                    case .loading:
                        ProgressView().controlSize(.small).tint(.white)
                        Text(NSLocalizedString("cancel", comment: ""))
                    case .playing:
                        Image(systemName: "speaker.wave.2").symbolEffect(.pulse, options: .repeating)
                        Text(NSLocalizedString("stop", comment: ""))
                    case .idle, .failed:
                        Image(systemName: "play")
                        Text(NSLocalizedString(phase == .failed ? "retry" : "voice_preview", comment: ""))
                    }
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 84, height: 34)
                .background(Theme.primary, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("voice_preview")
        }
        .onChange(of: languageCode) { _, _ in cancel() }
        .onDisappear { cancel() }
    }

    private func cancel() {
        ScoreVoiceAnnouncer.shared.cancelPreview(id: requestID)
        phase = .idle
    }
}
