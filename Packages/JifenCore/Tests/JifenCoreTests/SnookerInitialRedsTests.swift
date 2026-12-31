import Foundation
import ScoreCore
import Testing

struct SnookerInitialRedsTests {
    @Test(arguments: [6, 10, 15])
    func framesAndRecovery(count: Int) throws {
        var state = SnookerState.initial(maxFrames: 3, initialReds: count)
        func play(_ intent: SnookerIntent) {
            let result = SnookerReducer().reduce(state: state, intent: intent, at: 0)
            #expect(result.accepted)
            state = result.state
        }
        #expect(state.redBallsRemaining == count)
        play(.potBall(points: 1))
        let saved = try JSONEncoder().encode(state)
        state = try JSONDecoder().decode(SnookerState.self, from: saved)
        #expect(state.initialReds == count && state.redBallsRemaining == count - 1)
        play(.settleFrame(winner: .left))
        #expect(state.redBallsRemaining == count)
        play(.reset)
        #expect(state.redBallsRemaining == count)
        state.doubles = SnookerDoubles(names: ["A", "B", "C", "D"], breaker: .left, byShot: false, winnerBreaks: false)
        play(.potBall(points: 1))
        play(.doubles(.rerack))
        #expect(state.redBallsRemaining == count)
        play(.settleFrame(winner: .left))
        // 双打手动结算走两步局间流程（对齐鸿蒙 98943f12）：先挂起局末成绩，点「下一局」后再选双方首位。
        #expect(state.frameCompletePending)
        #expect(state.redBallsRemaining == count)
        play(.confirmNextFrame)
        play(.doubles(.chooseOpeners(leftSecond: false, rightSecond: true)))
        #expect(state.redBallsRemaining == count)
    }

    @Test func legacyState() throws {
        var state = SnookerState.initial()
        state.redBallsRemaining = 6
        let data = try JSONEncoder().encode(state)
        var legacy = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "initialReds")
        let restored = try JSONDecoder().decode(SnookerState.self, from: JSONSerialization.data(withJSONObject: legacy))
        #expect(restored.initialReds == 15 && restored.redBallsRemaining == 6)
        #expect(SnookerState.initial(initialReds: 7).redBallsRemaining == 15)
    }
}
