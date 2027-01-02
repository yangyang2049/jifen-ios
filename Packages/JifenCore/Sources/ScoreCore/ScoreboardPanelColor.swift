import Foundation

/// Default solid score panels only. Feedback, ball markers and alternate themes have their own colors.
public enum ScoreboardPanelColor: UInt32, Sendable {
    case red = 0xC62828
    case blue = 0x007AFF
    case nineBallThird = 0x3DA447
    case nineBallFourth = 0x9B6B43

    public var hex: String { String(format: "%06X", rawValue) }
}
