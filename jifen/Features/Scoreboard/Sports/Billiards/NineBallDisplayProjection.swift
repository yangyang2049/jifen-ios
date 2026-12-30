import ScoreCore
import SwiftUI

/// 组装本机与外接屏共用的九球快照，保留旧接收端需要的左右两队字段。
enum NineBallDisplayProjection {
    static func snapshot(
        state: NineBallChaseState, playerName: (Int) -> String,
        appearance: ScoreboardAppearanceSnapshot, typography: ScoreboardTypographyPreference,
        windowIsLandscape: Bool, roomPenaltyRules: NineBallPenaltyRules?,
        shotTable: NineBallShotTable? = nil
    ) -> LocalScoreboardDisplayState {
        func logicalPlayer(forScreenIndex index: Int) -> Int {
            nineBallLogicalPlayerIndex(forScreenIndex: index, playerCount: state.playerCount, sidesSwapped: state.sidesSwapped)
        }
        let leftPlayer = state.playerCount == 2 ? logicalPlayer(forScreenIndex: 0) : 0
        let rightPlayer = state.playerCount == 2 ? logicalPlayer(forScreenIndex: 1) : 1
        var compact = LocalScoreboardDisplayState(
            gameID: GameType.nineBall.canonicalScoreboardIdentifier,
            title: GameType.nineBall.displayName,
            leftName: playerName(leftPlayer),
            rightName: playerName(rightPlayer),
            leftScore: "\(state.playerPoints[leftPlayer])",
            rightScore: "\(state.playerPoints[rightPlayer])",
            leftDetail: nil,
            rightDetail: nil,
            themeID: appearance.theme.rawValue,
            fontID: typography.font.rawValue,
            scoreMultiplier: typography.scoreMultiplier,
            nameMultiplier: typography.nameMultiplier,
            secondaryMultiplier: typography.secondaryMultiplier,
            finished: state.finished,
            revision: 0
        )
        let displayPlayers = (0..<state.playerCount).map { index in
            ScoreboardDisplayPlayer(
                id: "player_\(index)",
                name: playerName(index),
                score: state.playerPoints[index],
                order: index
            )
        }
        compact.externalState = ScoreboardDisplayState.enriched(
            compact: compact,
            layoutKind: state.playerCount > 2 ? .multiGrid : .twoSide,
            orientation: windowIsLandscape ? .landscape : .portrait,
            players: state.playerCount > 2 ? displayPlayers : nil,
            sportState: [
                "chaseRuleVersion": .integer(state.ruleVersion),
                "chaseRoundNumber": .integer(state.roundNumber),
                "chaseBreakerPlayer": .integer(state.breakerPlayer),
                "chasePlayerPoints": .integers(state.playerPoints),
                "chaseSmallGoldAllPay": .boolean(state.config.smallGoldAllPay),
                "chaseGoldRetainsBreak": .boolean(state.config.goldRetainsBreak),
                "chaseFolkBreakRule": .string(state.config.effectiveFolkBreakRule.rawValue),
                "chaseRuleFamily": .string(state.config.ruleFamily.rawValue),
                "chasePointScheme": .string(state.config.pointScheme.rawValue),
                "chaseBreakRule": .string(state.config.breakRule.rawValue),
                "chaseHandoffEnabled": .boolean(state.config.handoffEnabled),
                "chaseHandoffDoubleEnabled": .boolean(state.config.handoffDoubleEnabled == true),
                "chasePendingHandoffFrom": .integer(state.pendingHandoffFrom ?? -1),
                "chasePendingHandoffTo": .integer(state.pendingHandoffTo ?? -1),
                "chasePendingHandoffRound": .integer(state.pendingHandoffRound ?? -1),
                "chaseTotalRacks": .integer(state.config.totalRacks),
                "chaseRackFouls": .integers(state.rackFouls),
                "chasePenaltyRules": .string((roomPenaltyRules ?? state.config.penaltyRules)?.jsonString ?? ""),
                "chasePlayerCount": .integer(state.playerCount),
                "chasePlayerNames": .strings((0..<state.playerCount).map(playerName)),
                "chasePoints": .integerMap([
                    "big_gold": state.config.bigGold,
                    "small_gold": state.config.smallGold,
                    "golden_nine": state.config.goldenNine,
                    "normal_win": state.config.normalWin,
                    "ball_in_hand": state.config.ballInHand,
                    "foul": state.config.foul,
                    "third_foul": state.config.thirdFoul
                ]),
                // 对齐安卓 NineBallScoreScreen：playerCounts 按逻辑玩家顺序，left/right 为 2 人局回退。
                "chasePlayerCounts": .integersArrays(state.playerCounts),
                "chaseLeftCounts": .integers(state.playerCounts.indices.contains(0) ? state.playerCounts[0] : []),
                "chaseRightCounts": .integers(state.playerCounts.indices.contains(1) ? state.playerCounts[1] : []),
                "multiGridColumns": .integer(state.playerCount > 2 ? state.playerCount : 2)
            ]
        )
        // Local projection only. Room snapshots have no shot log, and the wire codec
        // excludes both table fields. Compact teams are already in screen order.
        if state.playerCount == 2, let table = shotTable, table.owners.count == 9,
           [4, 6, 9].contains(table.size) {
            compact.externalState?.sportState?["chaseTableBalls"] = .integers(table.signedBalls)
            compact.externalState?.sportState?["chaseTableOwners"] = .integers(table.owners.map {
                $0 == leftPlayer ? 0 : ($0 == rightPlayer ? 1 : -1)
            })
        }
        if let currentShooter = state.currentShooter {
            compact.externalState?.sportState?["chaseCurrentShooter"] = .integer(currentShooter)
        }
        if state.playerCount > 2 {
            compact.externalState?.teams = displayPlayers.map {
                ScoreboardDisplayTeam(id: $0.id, name: $0.name, score: $0.score ?? 0, order: $0.order)
            }
            if state.finished, let best = state.playerPoints.prefix(state.playerCount).max() {
                let winners = (0..<state.playerCount).filter { state.playerPoints[$0] == best }
                compact.externalState?.result = ScoreboardDisplayResult(
                    ended: true,
                    winnerID: winners.count == 1 ? "player_\(winners[0])" : "draw"
                )
            }
        }
        let multipliers = compact.externalState?.appearance.fontSizeMultipliers
        compact.externalState?.appearance = .init(
            snapshot: appearance,
            fontCode: typography.font.rawValue
        )
        compact.externalState?.appearance.fontSizeMultipliers = multipliers
        return compact
    }
}
