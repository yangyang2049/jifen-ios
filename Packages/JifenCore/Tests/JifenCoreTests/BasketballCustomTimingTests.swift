import Foundation
import Testing
@testable import ScoreCore
@testable import SessionCore

@Test func basketballDisplayedShotClockUsesPeriodStateInsteadOfTheMainClock() {
    var state = BasketballMatchState(leftName: "Home", rightName: "Away", gameMode: .threeXThree)
    state.isOvertime = true
    state.gameTimeSeconds = 0
    state.shotTimeSeconds = 11
    #expect(state.displayedShotClockSeconds == 11)
    state.periodEnded = true
    #expect(state.displayedShotClockSeconds == 0)
    state.periodEnded = false
    state.finished = true
    #expect(state.displayedShotClockSeconds == 0)
}

@Test func basketballPersistsClockBoundariesWithoutOneEventPerSecond() throws {
    var initial = BasketballMatchEngine.initial(leftName: "H", rightName: "A", gameMode: .fiveVFive)
    initial.currentPeriod = 4
    initial.leftScore = 1
    initial.gameTimeSeconds = 3
    initial.gameRunning = true
    var session = ScoreSessionMachine(
        seedSession: ScoreSession<BasketballMatchState, BasketballMatchEvent>(
            gameType: .basketball, ruleFamily: .s2, reducerType: "basketball", state: initial
        ),
        reducer: BasketballMatchReducer(),
        shouldFinish: { _, state in state.finished }
    )
    _ = session.dispatchNonUndoable(actorId: "phone", intent: .tickClock, at: 1_000)
    _ = session.dispatchNonUndoable(actorId: "phone", intent: .tickClock, at: 2_000)
    #expect(session.currentSession.state.gameTimeSeconds == 1)
    #expect(session.currentSession.events.isEmpty)

    _ = session.dispatchNonUndoable(actorId: "phone", intent: .tickClock, at: 3_000)
    #expect(session.currentSession.status == .finished)
    let finish = try #require(session.currentSession.events.first)
    guard case .stateChanged(let at, .tickClock, _, let resultingState) = finish else {
        Issue.record("Expected the clock-driven finish to retain its event")
        return
    }
    #expect(at == 3_000)
    #expect(resultingState.finished)
    #expect(session.currentSession.events.count == 1)
}

@Test func basketballCustomQuartersAndRepeatedOvertime() {
    var state = BasketballMatchEngine.initial(leftName: "H", rightName: "A", gameMode: .fiveVFive,
        ruleSet: .custom, periodDurationSeconds: 1200, overtimeDurationSeconds: 180)
    #expect(state.gameTimeSeconds == 1200)
    state.currentPeriod = 4
    state.gameTimeSeconds = 1
    state.gameRunning = true
    state = BasketballMatchEngine.tickClock(state)
    #expect(!state.isOvertime && state.canAdvancePeriod && state.gameTimeSeconds == 0)
    #expect(BasketballMatchEngine.setClockRunning(state, running: true) == state)
    #expect(BasketballMatchEngine.resetShotClock(state, seconds: 14) == state)
    #expect(BasketballMatchEngine.useTeamTimeout(state, side: .left) == state)
    let corrected = BasketballMatchEngine.addPoints(state, side: .left, points: 1)
    #expect(BasketballMatchEngine.advanceToNextPeriod(corrected).finished)
    state = BasketballMatchEngine.advanceToNextPeriod(state)
    #expect(state.isOvertime && !state.gameRunning && state.gameTimeSeconds == 180)
    #expect(BasketballMatchEngine.resetGameClock(state).isOvertime)
    #expect(BasketballMatchEngine.resetGameClock(state).gameTimeSeconds == 180)
    for _ in 0..<2 {
        state.gameTimeSeconds = 1
        state.gameRunning = true
        state = BasketballMatchEngine.tickClock(state)
        #expect(state.canAdvancePeriod && state.gameTimeSeconds == 0)
        state = BasketballMatchEngine.advanceToNextPeriod(state)
        #expect(state.isOvertime && !state.gameRunning && state.gameTimeSeconds == 180)
    }
    #expect(BasketballMatchEngine.reset(state).gameTimeSeconds == 1200)
}

@Test func basketballCustomModificationKeepsCurrentClockAndUndoKeepsTiming() {
    let original = BasketballMatchEngine.initial(leftName: "H", rightName: "A", gameMode: .fiveVFive, ruleSet: .nba)
    var scored = BasketballMatchEngine.addPoints(original, side: .left, points: 2)
    scored.gameTimeSeconds = 137
    let changed = BasketballMatchEngine.setTiming(scored, period: 900, overtime: 420, resetCurrentClock: false)
    #expect(changed.leftScore == 2 && changed.gameTimeSeconds == 137)
    let undone = BasketballMatchEngine.mergeUndoTiming(original, changed)
    #expect(undone.leftScore == 0 && undone.gameTimeSeconds == 137)
    #expect(undone.ruleSet == .custom && undone.periodDurationSeconds == 900)
    #expect(undone.leftTimeouts == 2)
    #expect(BasketballMatchEngine.setTiming(changed, period: 1200, overtime: 180, resetCurrentClock: true).gameTimeSeconds == 1200)
}

@Test func basketballCustomTimingCodableMigrationAndBounds() throws {
    let state = BasketballMatchEngine.initial(leftName: "H", rightName: "A", gameMode: .fiveVFive,
        ruleSet: .custom, periodDurationSeconds: 5940, overtimeDurationSeconds: 60)
    let data = try JSONEncoder().encode(state)
    #expect(try JSONDecoder().decode(BasketballMatchState.self, from: data) == state)
    var old = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    old.removeValue(forKey: "periodDurationSeconds")
    old.removeValue(forKey: "overtimeDurationSeconds")
    old["ruleSet"] = "nba"
    let migrated = try JSONDecoder().decode(BasketballMatchState.self, from: JSONSerialization.data(withJSONObject: old))
    #expect(migrated.periodDurationSeconds == 720 && migrated.overtimeDurationSeconds == 300)
    old.removeValue(forKey: "gameTimeSeconds")
    old["isOvertime"] = true
    let oldOvertime = try JSONDecoder().decode(BasketballMatchState.self, from: JSONSerialization.data(withJSONObject: old))
    #expect(oldOvertime.gameTimeSeconds == 300)
    old["currentPeriod"] = 4
    old["isOvertime"] = false
    old["gameTimeSeconds"] = 0
    old.removeValue(forKey: "periodEnded")
    old.removeValue(forKey: "canAdvancePeriod")
    let oldFourthQuarter = try JSONDecoder().decode(BasketballMatchState.self, from: JSONSerialization.data(withJSONObject: old))
    #expect(oldFourthQuarter.periodEnded && oldFourthQuarter.canAdvancePeriod)
    #expect(BasketballMatchEngine.periodSeconds(.custom, customSeconds: 61) == 600)
}

@Test func basketballSessionUndoKeepsNonUndoableTimingChange() async {
    let initial = BasketballMatchEngine.initial(leftName: "H", rightName: "A", gameMode: .fiveVFive)
    let core = ScoreSessionCore(seedSession: ScoreSession<BasketballMatchState, BasketballMatchEvent>(
        gameType: .basketball, ruleFamily: .s2, reducerType: "basketball", state: initial),
        reducer: BasketballMatchReducer(), shouldFinish: { _, state in state.finished })
    _ = await core.dispatch(actorId: "phone", intent: .addPoints(side: .left, points: 2), at: 1)
    _ = await core.dispatchNonUndoable(actorId: "phone",
        intent: .setTiming(periodSeconds: 1200, overtimeSeconds: 180, resetCurrentClock: false), at: 2)
    #expect(await core.undo(actorId: "phone", mergingState: BasketballMatchEngine.mergeUndoTiming))
    let result = await core.snapshot()
    #expect(result.state.leftScore == 0)
    #expect(result.state.ruleSet == .custom && result.state.periodDurationSeconds == 1200)
    #expect(result.state.overtimeDurationSeconds == 180)
    #expect(!BasketballMatchEngine.preservesTimingOnUndo(.reset))
}

@Test func basketballClockUndoKeepsLaterConfigurationAndTimeoutRules() {
    let before = BasketballMatchEngine.initial(leftName: "H", rightName: "A", gameMode: .fiveVFive, ruleSet: .nba)
    let changed = BasketballMatchEngine.setTiming(before, period: 1200, overtime: 180, resetCurrentClock: false)
    let undoClock = BasketballMatchEngine.mergeUndoConfiguration(before, changed)
    #expect(undoClock.ruleSet == .custom && undoClock.periodDurationSeconds == 1200)
    #expect(undoClock.overtimeDurationSeconds == 180 && undoClock.leftTimeouts == 2)
    var fourth = before
    fourth.currentPeriod = 4
    let overtime = BasketballMatchEngine.enterFiveVFiveOvertime(fourth)
    let customOvertime = BasketballMatchEngine.setTiming(overtime, period: 1200, overtime: 180, resetCurrentClock: false)
    let undoOvertime = BasketballMatchEngine.mergeUndoConfiguration(fourth, customOvertime)
    #expect(!undoOvertime.isOvertime && undoOvertime.leftTimeouts == 3)
}

@Test func basketballUndoDoesNotRefillLegacyExplicitTimeoutCounts() {
    let before = BasketballMatchState(leftName: "H", rightName: "A", gameMode: .fiveVFive, leftTimeouts: 0, rightTimeouts: 0)
    var current = before
    current.gameRunning = true
    let undoClock = BasketballMatchEngine.mergeUndoConfiguration(before, current)
    #expect(undoClock.leftTimeouts == 0 && undoClock.rightTimeouts == 0)
    let undoScore = BasketballMatchEngine.mergeUndoTiming(before, current)
    #expect(undoScore.leftTimeouts == 0 && undoScore.rightTimeouts == 0)
}

@Test func basketballTenthsPersistAcrossPauseAndResumeInBothModes() throws {
    for mode in [BasketballGameMode.fiveVFive, .threeXThree] {
        var state = BasketballMatchEngine.initial(leftName: "A", rightName: "B", gameMode: mode)
        state.gameTimeSeconds = 1
        state.shotTimeSeconds = 5
        state = BasketballMatchEngine.setClockRunning(state, running: true)
        state = BasketballMatchEngine.advanceClock(state, milliseconds: 250)
        state = BasketballMatchEngine.setClockRunning(state, running: false)
        let saved = try JSONEncoder().encode(state)
        let paused = try JSONDecoder().decode(BasketballMatchState.self, from: saved)
        #expect(BasketballClockDisplay.game(paused.gameTimeMs) == "0.8")
        #expect(BasketballClockDisplay.shot(paused.shotTimeMs) == "4.8")
        #expect(BasketballMatchEngine.advanceClock(paused, milliseconds: 500) == paused)
        let resumed = BasketballMatchEngine.setClockRunning(paused, running: true)
        let last = BasketballMatchEngine.advanceClock(resumed, milliseconds: 749)
        #expect(last.gameRunning)
        #expect(BasketballClockDisplay.game(last.gameTimeMs) == "0.1")
        let expired = BasketballMatchEngine.advanceClock(last, milliseconds: 1)
        #expect(expired.periodEnded)
        #expect(!expired.gameRunning)
        #expect(BasketballClockDisplay.game(expired.gameTimeMs) == "0.0")
    }
    #expect(BasketballClockDisplay.game(60_001) == "01:01")
    #expect(BasketballClockDisplay.game(60_000) == "60.0")
    #expect(BasketballClockDisplay.shot(5_000) == "5")
    #expect(BasketballClockDisplay.shot(4_900) == "4.9")
}
