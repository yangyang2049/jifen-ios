import Foundation
import ScoreCore
import SessionCore
import Testing

struct SnookerDoublesTests {
    private func start(shot: Bool = false, winnerBreaks: Bool = false) -> SnookerState {
        var state = SnookerState.initial(maxFrames: 3)
        state.doubles = SnookerDoubles(names: ["A", "B", "C", "D"], breaker: .left, byShot: shot, winnerBreaks: winnerBreaks)
        return state
    }

    private func play(_ state: SnookerState, _ intents: SnookerIntent...) -> SnookerState {
        intents.reduce(state) { current, intent in
            let result = SnookerReducer().reduce(state: current, intent: intent, at: 0)
            #expect(result.accepted)
            return result.state
        }
    }

    @Test(arguments: [false, true])
    func rotation(shot: Bool) {
        let run = play(start(shot: shot), .potBall(points: 1), .potBall(points: 7), .potBall(points: 1), .potBall(points: 6))
        #expect(run.leftBreak == 15)
        #expect(run.doubles?.personalPoints == (shot ? [2, 13, 0, 0] : [15, 0, 0, 0]))
        #expect(run.doubles?.highestBreak[0] == (shot ? 0 : 15))
        #expect(run.doubles?.teamHighBreaks == [15, 0])
        let next = play(run, .handover, .miss)
        #expect(next.doubles?.seat(next.striker) == 1)
        let miss = play(start(shot: shot), .potBall(points: 1), .miss)
        #expect(miss.doubles?.seat(.left) == (shot ? 0 : 1))
    }

    @Test func simultaneousRedsAndFreeBall() {
        let next = play(start(shot: true), .potBall(points: 1),
                        .potBallAsSide(side: .left, points: 1, special: "extraRed"),
                        .potBall(points: 7), .miss, .potBall(points: 1))
        #expect(next.doubles?.personalPoints == [2, 7, 1, 0])
        #expect(next.doubles?.next == [1, 3])
        let free = play(start(shot: true), .potBallAsSide(side: .left, points: 1, special: "free"), .potBall(points: 7))
        #expect(free.redBallsRemaining == 15)
        #expect(free.doubles?.next == [0, 2])
        var last = start(shot: true)
        last.redBallsRemaining = 1
        let yellow = play(last, .potBall(points: 1), .miss, .miss)
        #expect(yellow.nextBallStage == .yellow && yellow.doubles?.seat(yellow.striker) == 0)
    }

    @Test(arguments: [false, true])
    func replays(shot: Bool) throws {
        let replay = SnookerIntent.doubles(.foul(points: 4, reds: 1, switchTurn: false, originalPosition: true, wrongOrder: false))
        var state = start(shot: shot)
        state.redBallsRemaining = 2
        let penalties = play(state, replay, replay)
        let restored = try JSONDecoder().decode(SnookerState.self, from: JSONEncoder().encode(penalties))
        #expect(restored.redBallsRemaining == 2 && restored.rightScore == 8)
        let next = play(restored, .potBall(points: 1))
        #expect(next.doubles?.next == [shot ? 1 : 0, 2])
        #expect(next.doubles?.personalPoints == [1, 0, 0, 0])
        let transfer = play(state, .foul(pointsToOpponent: 5, switchTurn: true, redsPocketed: 1))
        #expect(transfer.redBallsRemaining == 1 && transfer.rightScore == 5 && transfer.striker == .right)
    }

    @Test func decidingBlackUndoAndRestore() throws {
        var state = start()
        state.nextBallStage = .black
        state.redBallsRemaining = 0
        state.leftScore = 60
        state.rightScore = 53
        let seed = ScoreSession<SnookerState, SnookerEvent>(gameType: .snooker, ruleFamily: .s2,
                                                           reducerType: "snooker/v1", state: state)
        var game = ScoreSessionMachine(seedSession: seed, reducer: SnookerReducer())
        _ = game.dispatch(actorId: "phone", intent: .foul(pointsToOpponent: 4, switchTurn: true), at: 1)
        #expect(game.currentSession.state.doubles?.choosingBlack == true)
        _ = game.dispatch(actorId: "phone", intent: .doubles(.chooseBlack(1)), at: 2)
        _ = game.dispatch(actorId: "phone", intent: .miss, at: 3)
        let before = game.currentSession.state
        #expect(before.doubles?.seat(before.striker) == 3)
        _ = game.dispatch(actorId: "phone", intent: .foul(pointsToOpponent: 7, switchTurn: true), at: 4)
        #expect(game.currentSession.state.leftFrames == 1)
        typealias Bundle = ScoreSessionResumeBundle<SnookerState, SnookerEvent, SnookerIntent>
        let bundle = try JSONDecoder().decode(Bundle.self, from: JSONEncoder().encode(game.resumeBundle()))
        var restored = ScoreSessionMachine(resumeBundle: bundle, reducer: SnookerReducer())
        let undone = restored.undo(actorId: "phone"); #expect(undone)
        #expect(restored.currentSession.state == before)
        for _ in 0..<3 { let undone = restored.undo(actorId: "phone"); #expect(undone) }
        #expect(restored.currentSession.state == state)
    }

    @Test(arguments: [false, true])
    func frameOrder(winnerBreaks: Bool) {
        let settled = play(start(winnerBreaks: winnerBreaks), .settleFrame(winner: .left))
        #expect(settled.frameCompletePending && settled.pendingFrameWinner == .left && settled.currentFrame == 1)
        let next = play(settled, .confirmNextFrame,
                        .doubles(.chooseOpeners(leftSecond: false, rightSecond: true)))
        #expect(next.striker == (winnerBreaks ? .left : .right))
        #expect(next.leftFrames == 1 && next.doubles?.seat(.right) == 3)
        let corrected = play(next, .doubles(.correct(1)))
        #expect(corrected.rightScore == 0)
        let wrong = play(corrected, .doubles(.foul(points: 5, reds: 0, switchTurn: false, originalPosition: false, wrongOrder: true)))
        #expect(wrong.rightScore == 5 && wrong.doubles?.seat(.left) == 0)
        let outOfTurn = play(corrected, .doubles(.foul(points: 5, reds: 0, switchTurn: true, originalPosition: false, wrongOrder: true)), .miss)
        #expect(outOfTurn.doubles?.seat(outOfTurn.striker) == 0)
        let rerack = play(wrong, .potBall(points: 1), .doubles(.rerack))
        #expect(rerack == next)
    }

    @Test func highBreaksSurviveFramesButNotReracksOrRematches() throws {
        let first = play(start(shot: true), .potBall(points: 1), .potBall(points: 7),
                         .settleFrame(winner: .left), .confirmNextFrame,
                         .doubles(.chooseOpeners(leftSecond: true, rightSecond: true)))
        let second = play(first, .potBall(points: 1), .potBall(points: 6))
        let restored = try JSONDecoder().decode(SnookerState.self, from: JSONEncoder().encode(second))
        #expect(restored.doubles?.teamHighBreaks == [8, 7])
        #expect(restored.doubles?.highestBreak == [0, 0, 0, 0])
        #expect(play(restored, .doubles(.rerack)).doubles?.teamHighBreaks == [8, 0])
        let fresh = play(restored, .reset)
        #expect(fresh.doubles?.teamHighBreaks == [0, 0])
        #expect(fresh.doubles?.next == [0, 2])
        var raw = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(second.doubles)) as? [String: Any])
        for key in ["teamHighBreaks", "priorTeamHighBreaks", "openingSeats"] { raw.removeValue(forKey: key) }
        let legacy = try JSONDecoder().decode(SnookerDoubles.self, from: JSONSerialization.data(withJSONObject: raw))
        #expect(legacy.initialSeats == legacy.first)
        #expect(legacy.teamHighBreaks == nil)
    }

    @Test func frameSummaryStatsResetBetweenFramesWhileMatchTotalsSurvive() {
        // 第 1 局：A1/A2 轮流打进 1 + 7，单局结算时本局统计为 8 分。
        let settled = play(start(shot: true), .potBall(points: 1), .potBall(points: 7),
                           .settleFrame(winner: .left))
        #expect(settled.doubles?.framePoints == [1, 7, 0, 0])
        #expect(settled.doubles?.frameTeamHighBreaks == [8, 0])
        #expect(settled.doubles?.personalPoints == [1, 7, 0, 0])
        #expect(settled.doubles?.teamHighBreaks == [8, 0])

        // 确认进入第 2 局后本局统计清零，整场累计保留。
        let next = play(settled, .confirmNextFrame,
                        .doubles(.chooseOpeners(leftSecond: true, rightSecond: true)))
        #expect(next.doubles?.framePoints == [0, 0, 0, 0])
        #expect(next.doubles?.frameTeamHighBreaks == [0, 0])
        #expect(next.doubles?.personalPoints == [1, 7, 0, 0])
        #expect(next.doubles?.teamHighBreaks == [8, 0])

        // 第 2 局：右队打进 1 + 6，单局卡只显示本局 7 分，累计仍保留整场最高。
        let second = play(next, .potBall(points: 1), .potBall(points: 6))
        #expect(second.doubles?.framePoints == [0, 0, 6, 1])
        #expect(second.doubles?.frameTeamHighBreaks == [0, 7])
        #expect(second.doubles?.personalPoints == [1, 7, 6, 1])
        #expect(second.doubles?.teamHighBreaks == [8, 7])

        // 重开第 2 局（rerack）：整场累计回到第 1 局结束，第 2 局单局统计必须清零而不是倒灌第 1 局数据。
        let reracked = play(second, .doubles(.rerack))
        #expect(reracked.doubles?.framePoints == [0, 0, 0, 0])
        #expect(reracked.doubles?.frameHighestBreak == [0, 0, 0, 0])
        #expect(reracked.doubles?.frameTeamHighBreaks == [0, 0])
        #expect(reracked.doubles?.personalPoints == [1, 7, 0, 0])
        #expect(reracked.doubles?.teamHighBreaks == [8, 0])
    }

    @Test func renamedSeatsAndReset() {
        let state = play(start(shot: true), .potBall(points: 1), .doubles(.rename(["A", "A", "C", "D"])))
        #expect(state.doubles?.seat(.left) == 1)
        let next = play(state, .reset)
        #expect(next.doubles?.names == ["A", "A", "C", "D"])
        #expect(next.doubles?.personalPoints == [0, 0, 0, 0])
        #expect(next.doubles?.byShot == true)
    }

    @Test func legacySingles() throws {
        let single = SnookerState.initial()
        let restored = try JSONDecoder().decode(SnookerState.self, from: JSONEncoder().encode(single))
        #expect(restored.doubles == nil)
        #expect(!SnookerReducer().reduce(state: restored, intent: .doubles(.rerack), at: 0).accepted)
    }
}
