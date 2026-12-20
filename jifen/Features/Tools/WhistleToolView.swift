//
//  WhistleToolView.swift
//  jifen
//
//  Whistle tool - pixel perfect copy from HarmonyOS
//

import SwiftUI

enum WhistleLayoutPolicy {
    static let expandedLayoutThreshold: CGFloat = 600
    static let expandedContentMaxWidth: CGFloat = 800
    static let expandedOuterPadding: CGFloat = 32
    static let cardSpacing: CGFloat = 24
    static let compactCardSize: CGFloat = 240

    static func iconSize(for cardSize: CGFloat) -> CGFloat {
        min(128, cardSize * 112 / compactCardSize)
    }

    static func expandedCardSize(in containerSize: CGSize) -> CGFloat {
        let availableWidth = max(
            0,
            min(
                expandedContentMaxWidth,
                containerSize.width - expandedOuterPadding * 2
            )
        )
        let widthBasedSize = max(0, (availableWidth - cardSpacing) / 2)
        let heightBasedSize = max(0, containerSize.height - expandedOuterPadding * 2)
        return min(widthBasedSize, heightBasedSize)
    }
}

struct WhistleToolView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var isPlayingShort = false
    @State private var isPlayingLong = false

    private var isPlaying: Bool { isPlayingShort || isPlayingLong }

    var body: some View {
        // A stationary style on purpose: while one sound plays both buttons are
        // disabled, and the system's plain style dims disabled labels to 50%.
        // That repaint made the idle card flash grey for the playback window.
        soundCards
            .buttonStyle(WhistleCardButtonStyle())
            .safeAreaInset(edge: .bottom) {
                Text(MediaVolumeHint.message)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 480)
                    .padding(.horizontal, Theme.lg)
                    .padding(.vertical, Theme.spacing)
                    .frame(maxWidth: .infinity)
                    .background(Theme.backgroundColor)
                    .accessibilityIdentifier("whistle_media_volume_hint")
            }
        .toolbar(DuoToolLayout.isDuo ? .visible : .hidden, for: .navigationBar)
        .overlay(alignment: .topLeading) {
            if !DuoToolLayout.isDuo {
                FloatingBackButton { dismiss() }
                    .padding(.leading, Theme.padding)
                    .padding(.top, Theme.xs)
            }
        }
    }

    private var soundCards: some View {
        GeometryReader { geometry in
            ZStack {
                Theme.backgroundColor.ignoresSafeArea()
                
                // Content based on device type
                if geometry.size.width > WhistleLayoutPolicy.expandedLayoutThreshold {
                    let cardSize = WhistleLayoutPolicy.expandedCardSize(in: geometry.size)

                    // Tablet: Horizontal layout
                    HStack(spacing: WhistleLayoutPolicy.cardSpacing) {
                        buildShortWhistleCard(cardSize: cardSize)
                        buildLongWhistleCard(cardSize: cardSize)
                    }
                    .frame(maxWidth: WhistleLayoutPolicy.expandedContentMaxWidth)
                    .padding(WhistleLayoutPolicy.expandedOuterPadding)
                } else {
                    // Phone: Vertical layout - centered cards
                    VStack(spacing: WhistleLayoutPolicy.cardSpacing) {
                        Spacer()
                        buildShortWhistleCard()
                        buildLongWhistleCard()
                        Spacer()
                    }
                    .padding(.horizontal, 32)
                }
            }
        }
    }

    @ViewBuilder
    private func buildShortWhistleCard(
        cardSize: CGFloat = WhistleLayoutPolicy.compactCardSize
    ) -> some View {
        Button(action: playShortWhistle) {
            VStack(spacing: 12) {
                Image("icon_3d_whistle")
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFit()
                    .frame(width: WhistleLayoutPolicy.iconSize(for: cardSize), height: WhistleLayoutPolicy.iconSize(for: cardSize))
                    .accessibilityHidden(true)
                    .opacity(isPlayingShort ? 0.6 : 1.0)
                    .scaleEffect(isPlayingShort ? 1.2 : 1.0)
                    .animation(.easeInOut(duration: isPlayingShort ? 0.2 : 0.3), value: isPlayingShort)

                Text(NSLocalizedString("short_whistle", comment: "Short whistle"))
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(Theme.textPrimary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(20)
            .frame(width: cardSize, height: cardSize)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(
                        isPlayingShort
                            ? Theme.accentColor.opacity(0.18)
                            : Theme.appCardBackground
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(isPlayingShort ? Theme.accentColor : Theme.accentColor.opacity(0.3), lineWidth: isPlayingShort ? 3 : 1)
                    )
            )
        }
        // Blocked, not greyed: the card style paints the disabled state exactly
        // like the idle one, so tapping the other card does nothing visible.
        // Deliberately not Android/HarmonyOS parity: those keep both cards
        // tappable (re-tap stops, the other card switches) and hold the active
        // state for the whole sample; iOS stays momentary and blocks the tap.
        .disabled(isPlaying)
    }
    
    @ViewBuilder
    private func buildLongWhistleCard(
        cardSize: CGFloat = WhistleLayoutPolicy.compactCardSize
    ) -> some View {
        Button(action: playLongWhistle) {
            VStack(spacing: 12) {
                Image("icon_3d_buzzer")
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFit()
                    .frame(width: WhistleLayoutPolicy.iconSize(for: cardSize), height: WhistleLayoutPolicy.iconSize(for: cardSize))
                    .accessibilityHidden(true)
                    .opacity(isPlayingLong ? 0.6 : 1.0)
                    .scaleEffect(isPlayingLong ? 1.2 : 1.0)
                    .animation(.easeInOut(duration: isPlayingLong ? 1.0 : 0.3), value: isPlayingLong)

                Text(NSLocalizedString("long_whistle", comment: "Long whistle"))
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(Theme.textPrimary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(20)
            .frame(width: cardSize, height: cardSize)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(
                        isPlayingLong
                            ? Theme.toolWhistleRed.opacity(0.18)
                            : Theme.appCardBackground
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(isPlayingLong ? Theme.toolWhistleRed : Theme.toolWhistleRed.opacity(0.3), lineWidth: isPlayingLong ? 3 : 1)
                    )
            )
        }
        .disabled(isPlaying)
    }
    
    private func playShortWhistle() {
        guard !isPlaying else { return }
        AppAnalytics.track(.toolAction, parameters: [
            .itemID: .string("whistle"),
            .actionName: .string("short_whistle")
        ])
        
        isPlayingShort = true
        VibrationManager.shared.vibrateLight()
        SoundManager.shared.playSound("whistle")
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            isPlayingShort = false
        }
    }
    
    private func playLongWhistle() {
        guard !isPlaying else { return }
        AppAnalytics.track(.toolAction, parameters: [
            .itemID: .string("whistle"),
            .actionName: .string("long_whistle")
        ])
        
        isPlayingLong = true
        VibrationManager.shared.vibrateHeavy()
        SoundManager.shared.playSound("buzzer")
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            isPlayingLong = false
        }
    }
}

private struct WhistleCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        // The label already shows playback, so a disabled button must keep the
        // exact same appearance: block the tap, paint nothing. Only the pressed
        // state on an idle card gives feedback.
        configuration.label
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

#Preview {
    NavigationStack {
        WhistleToolView()
    }
}
