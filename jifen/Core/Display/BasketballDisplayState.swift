import Foundation
import ScoreCore

extension BasketballMatchState {
    /// 本地投屏和协同房间共用协议字段。犯规按球队身份传输，显示端按 team0ScreenSide 排列。
    nonisolated func basketballDisplayFields(clockStarted: Bool, revision: Int) -> [String: ScoreboardDisplayValue] {
        [
            "team0ScreenSide": .string(TeamScreenLayout(sidesSwapped: sidesSwapped).team0ScreenSide.rawValue),
            "basketballLeftFouls": .integer(leftFouls),
            "basketballRightFouls": .integer(rightFouls),
            "basketballRuleSet": .string(ruleSet.rawValue),
            "basketballPeriodSeconds": .integer(periodDurationSeconds),
            "basketballOvertimeSeconds": .integer(overtimeDurationSeconds),
            "basketballCurrentPeriod": .integer(currentPeriod),
            "basketballIsOT": .boolean(isOvertime),
            "basketballGameTime": .integer(gameTimeSeconds),
            "basketballShotTime": .integer(displayedShotClockSeconds),
            "basketballGameTimeMs": .integer(gameTimeMs),
            "basketballShotTimeMs": .integer(displayedShotClockMs),
            "basketballClockRevision": .integer(revision),
            "basketballGameRunning": .boolean(gameRunning),
            "basketballShotRunning": .boolean(shotRunning),
            "basketballClockStarted": .boolean(clockStarted),
            "basketballTimeoutActive": .boolean(timeoutActiveSide != nil)
        ]
    }
}
