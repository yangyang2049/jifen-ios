import SwiftUI

/// A stable score centre and up to three rows, measured in the current team panel.
struct FootballGoalBand {
    let line: CGFloat
    let top: CGFloat
    let rows: Int
    let width: CGFloat
    let shift: CGFloat

    init(width panel: CGFloat, height: CGFloat, stacked: Bool) {
        let above = stacked || height >= 440 || (panel < 280 && height >= 300)
        let preferred = min(29, max(20, min(height / 390, panel / 370) * 25))
        let controls: CGFloat = above ? 84 : 0
        line = max(17, floor(min(preferred, above ? (height * 0.3 - controls) / 3 : height * 0.078)))
        let bottom: CGFloat = above ? controls : round(line * 0.56)
        let offset = max(3 * line + bottom, above ? height * 0.29 : 0)
        top = max(height / 2 + 36, height - offset)
        rows = min(3, max(0, Int((height - top - bottom) / line)))
        width = max(24, panel - (above ? 24 : panel >= 480 ? 240 : 216))
        shift = above ? 0 : 32
    }

    func scoreSlot(panel: CGSize, five: Bool, kickoff: Bool) -> (width: CGFloat, heightLimit: CGFloat) {
        let outside: CGFloat = five ? (panel.width < 280 ? 62 : 80) : 14
        let inside: CGFloat = kickoff ? (panel.width >= 400 ? 130 : 110) : 0
        let available = max(1, panel.width - 2 * max(inside, outside))
        let heightLimit = max(18, (top - panel.height / 2 - 5) / 0.45)
        return (width: available, heightLimit: heightLimit)
    }
}
