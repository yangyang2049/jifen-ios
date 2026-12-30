import Foundation
import ScoreCore

extension BasketballMatchState {
    /// 轻量快照使用屏幕顺序，再交给 enriched 统一还原球队身份。篮球有专用时钟，不填通用 clock。
    func basketballDisplaySnapshot(
        clockStarted: Bool,
        appearance: ScoreboardAppearanceSnapshot,
        typography: ScoreboardTypographyPreference,
        revision: Int = Int(Date().timeIntervalSince1970 * 1_000)
    ) -> LocalScoreboardDisplayState {
        let left = team(onScreen: .left)
        let right = team(onScreen: .right)
        var compact = LocalScoreboardDisplayState(
            gameID: gameMode.appGameType.canonicalScoreboardIdentifier,
            title: "",
            leftName: left.name,
            rightName: right.name,
            leftScore: "\(left.score)",
            rightScore: "\(right.score)",
            leftDetail: left.detail,
            rightDetail: right.detail,
            themeID: appearance.theme.rawValue,
            fontID: typography.font.rawValue,
            scoreMultiplier: typography.scoreMultiplier,
            nameMultiplier: typography.nameMultiplier,
            secondaryMultiplier: typography.secondaryMultiplier,
            finished: finished,
            revision: 0
        )
        var external = ScoreboardDisplayState.enriched(
            compact: compact,
            layoutKind: .twoSide,
            sportState: basketballDisplayFields(clockStarted: clockStarted, revision: revision)
        )
        let multipliers = external.appearance.fontSizeMultipliers
        external.appearance = .init(snapshot: appearance, fontCode: typography.font.rawValue)
        external.appearance.fontSizeMultipliers = multipliers
        compact.externalState = external
        return compact
    }
}
