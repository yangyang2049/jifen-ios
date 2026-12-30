import SwiftUI
import UIKit

/// 左右两队采用同一组安全区和排版尺寸，横屏刘海只在一侧时也保持对称。
struct BasketballBoardLayout {
    let centerWidth: CGFloat
    let panelSize: CGSize
    let outerInset: CGFloat
    let bottomInset: CGFloat
    let teamPanel: BasketballTeamPanelLayoutMetrics

    init(viewport: CGSize, safeArea: EdgeInsets, windowInsets: UIEdgeInsets, scoreButtonCount: Int, isLargeScreen: Bool) {
        // 旋转过渡时的宽度可能小于中央区的目标宽度。
        let width = max(0, viewport.width)
        centerWidth = min(width, ScoreboardLayoutMetrics.basketballCenterWidth(screenWidth: width))
        panelSize = CGSize(width: (width - centerWidth) / 2, height: max(0, viewport.height))
        outerInset = max(safeArea.leading, safeArea.trailing, windowInsets.left, windowInsets.right)
        bottomInset = max(safeArea.bottom, windowInsets.bottom)
        teamPanel = ScoreboardLayoutMetrics.basketballTeamPanelLayout(
            panelSize: panelSize,
            outerSafeAreaInset: outerInset,
            isLargeScreen: isLargeScreen,
            scoreButtonsInRow: ScoreboardLayoutMetrics.basketballUsesScoreButtonRow(viewport: viewport),
            scoreButtonCount: scoreButtonCount
        )
    }
}
