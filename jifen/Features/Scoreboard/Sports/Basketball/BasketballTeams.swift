import Foundation
import Observation
import ScoreCore

extension BasketballGameMode {
    var appGameType: GameType {
        self == .threeXThree ? .threeBasketball : .basketball
    }

    var shotResetOptions: [Int] {
        let full = BasketballMatchEngine.defaultShotSeconds(self)
        return self == .threeXThree ? [full] : [14, full]
    }
}

/// 比分和样式跟随球队身份，按钮的位置跟随屏幕。
struct BasketballTeamValues: Equatable {
    let logicalSide: MatchSide
    var name: String
    var score: Int
    var fouls: Int
    var timeouts: Int

    init(state: BasketballMatchState, logicalSide: MatchSide) {
        self.logicalSide = logicalSide
        let left = logicalSide == .left
        name = left ? state.leftName : state.rightName
        score = left ? state.leftScore : state.rightScore
        fouls = left ? state.leftFouls : state.rightFouls
        timeouts = left ? state.leftTimeouts : state.rightTimeouts
    }

    var styleSlot: ScoreboardStyleSlotKeyV2 {
        logicalSide == .left ? .sideLeft : .sideRight
    }

    var foulLabel: String {
        String.localizedStringWithFormat(
            NSLocalizedString("basketball_fouls_count", value: "Fouls %d", comment: ""), fouls
        )
    }

    var timeoutLabel: String {
        String.localizedStringWithFormat(
            NSLocalizedString("basketball_timeout_remaining", value: "Timeout (%d)", comment: ""), timeouts
        )
    }

    var detail: String { "\(foulLabel) · \(timeoutLabel)" }
}

extension BasketballMatchState {
    func team(onScreen side: MatchSide) -> BasketballTeamValues {
        let logical = TeamScreenLayout(sidesSwapped: sidesSwapped).engineSide(onScreen: side)
        return BasketballTeamValues(state: self, logicalSide: logical)
    }
}

/// 输入框退出时仍可能读取绑定。让它持有本轮草稿，避免读取已清空的可选值。
@Observable
final class BasketballEditDraft {
    var left: BasketballTeamValues
    var right: BasketballTeamValues

    init(_ state: BasketballMatchState) {
        left = state.team(onScreen: .left)
        right = state.team(onScreen: .right)
    }

    enum CorrectionError: Error { case twoWinningScores }

    func corrections(to state: BasketballMatchState) throws(CorrectionError) -> [BasketballMatchIntent] {
        guard !state.finished, state.timeoutActiveSide == nil else { return [] }
        var changes: [BasketballMatchIntent] = []
        var finishingScore: BasketballMatchIntent?
        for team in [left, right] {
            let side = team.logicalSide
            let current = BasketballTeamValues(state: state, logicalSide: side)
            let name = team.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty, name != current.name {
                changes.append(.rename(side: side, name: name))
            }
            let scoreDelta = max(0, team.score) - current.score
            if scoreDelta != 0 {
                let score = BasketballMatchIntent.adjustScore(side: side, delta: scoreDelta)
                // 三人篮球达到胜分后不能再修正犯规或对方比分，先提交其余修改。
                if BasketballMatchEngine.adjustScore(state, side: side, delta: scoreDelta).finished {
                    guard finishingScore == nil else { throw .twoWinningScores }
                    finishingScore = score
                } else {
                    changes.append(score)
                }
            }
            // 编辑只产生逐次修正，保留撤销粒度，不触发比赛中犯规的停表逻辑。
            let fouls = max(0, team.fouls) - current.fouls
            if fouls != 0 {
                let correction = fouls > 0 ? BasketballMatchIntent.addFoul(side: side) : .removeFoul(side: side)
                changes.append(contentsOf: repeatElement(correction, count: abs(fouls)))
            }
            let timeouts = max(0, team.timeouts) - current.timeouts
            if timeouts != 0 { changes.append(.adjustTimeout(side: side, delta: timeouts)) }
        }
        if let finishingScore { changes.append(finishingScore) }
        return changes
    }
}
