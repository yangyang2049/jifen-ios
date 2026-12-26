import Foundation
import Testing
@testable import ScoreCore

/// 固定种子随机压力：不修改生产规则，只对真实 reducer 做重复/乱序输入、JSON 恢复与终局保护。
private struct StressRNG64 {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    mutating func nextInt(upperBound: Int) -> Int {
        precondition(upperBound > 0)
        return Int(next() % UInt64(upperBound))
    }

    mutating func nextBool() -> Bool {
        next() & 1 == 0
    }
}

@Suite("Score engine robustness")
struct ScoreEngineRobustnessTests {
    private let football = FootballMatchReducer()
    private let archery = ArcheryMatchReducer()

    @Test func footballFixedSeedStressKeepsScoresAndFrozenFinish() throws {
        var rng = StressRNG64(seed: 0xC0FFEE_3627)
        var state = FootballMatchReducer.initial(
            leftName: "Home",
            rightName: "Away",
            halfLengthSeconds: 60,
            extraHalfLengthSeconds: 60,
            at: 10_000
        )
        var expectedLeft = 0
        var expectedRight = 0
        var time: Int64 = 10_000

        for step in 0..<2_400 {
            time += Int64(1 + rng.nextInt(upperBound: 25)) * 1_000
            let intent: FootballMatchIntent
            switch rng.nextInt(upperBound: 12) {
            case 0: intent = .goal(side: .left)
            case 1: intent = .goal(side: .right)
            case 2: intent = .subtractGoal(side: .left)
            case 3: intent = .subtractGoal(side: .right)
            case 4: intent = .toggleClock
            case 5: intent = .startClock
            case 6: intent = .pauseClock
            case 7: intent = .addStoppage(seconds: [5, 15, 30][rng.nextInt(upperBound: 3)])
            case 8: intent = .undoLastStoppage
            case 9: intent = .advanceStage
            case 10: intent = .kickOff
            default: intent = .exchangeSides
            }

            let previous = state
            let result = football.reduce(state: state, intent: intent, at: time)
            if !result.accepted {
                #expect(result.state == previous, "拒绝的意图必须保持状态不变: step \(step)")
            }
            switch intent {
            case .goal(let side):
                if result.accepted {
                    if side == .left { expectedLeft += 1 } else { expectedRight += 1 }
                }
            case .subtractGoal(let side):
                if result.accepted {
                    if side == .left { expectedLeft -= 1 } else { expectedRight -= 1 }
                }
            default:
                break
            }
            #expect(expectedLeft >= 0 && expectedRight >= 0)
            #expect(result.state.leftScore == expectedLeft, "左侧比分漂移: step \(step)")
            #expect(result.state.rightScore == expectedRight, "右侧比分漂移: step \(step)")
            #expect(result.state.leftScore >= 0 && result.state.rightScore >= 0)
            state = result.state

            if step % 23 == 0 {
                let encoded = try JSONEncoder().encode(state)
                let decoded = try JSONDecoder().decode(FootballMatchState.self, from: encoded)
                #expect(decoded == state, "足球状态 JSON 往返不一致: step \(step)")
                state = decoded
            }
        }

        let finishTime = time + 5_000
        let finished = football.reduce(state: state, intent: .finish, at: finishTime)
        #expect(finished.accepted)
        #expect(finished.state.finished)
        #expect(!finished.state.timer.isRunning)
        let frozen = finished.state

        #expect(!football.reduce(state: frozen, intent: .goal(side: .left), at: finishTime + 1_000).accepted)
        #expect(!football.reduce(state: frozen, intent: .goal(side: .right), at: finishTime + 2_000).accepted)
        #expect(!football.reduce(state: frozen, intent: .subtractGoal(side: .left), at: finishTime + 3_000).accepted)
        #expect(football.reduce(state: frozen, intent: .addStoppage(seconds: 30), at: finishTime + 4_000).state == frozen)
        #expect(football.reduce(state: frozen, intent: .exchangeSides, at: finishTime + 5_000).state == frozen)
        #expect(FootballMatchReducer.displayElapsedSeconds(state: frozen, at: finishTime + 60_000)
            == FootballMatchReducer.displayElapsedSeconds(state: frozen, at: finishTime))

        let reset = football.reduce(state: frozen, intent: .reset(halfLengthSeconds: 120), at: finishTime + 6_000)
        #expect(reset.accepted)
        #expect(reset.state.leftScore == 0)
        #expect(reset.state.rightScore == 0)
        #expect(!reset.state.finished)
        #expect(reset.state.timer.halfLengthSeconds == 120)
    }

    @Test func archeryFixedSeedStressCompletesSetsAndFreezesFinishedMatch() throws {
        var rng = StressRNG64(seed: 0xA2C4_E57A_362)
        var state = ArcheryMatchState(leftName: "Red", rightName: "Blue")
        var completedSets = 0

        for step in 0..<2_000 {
            if state.finished { break }

            let intent: ArcheryMatchIntent
            if state.closestToCenterPending {
                intent = .completeSet(closestToCenterWinner: rng.nextBool() ? .left : .right)
            } else if state.setCompletionPending {
                intent = .completeSet(closestToCenterWinner: nil)
            } else {
                let miss = rng.nextInt(upperBound: 7) == 0
                let value = miss ? nil : rng.nextInt(upperBound: 11)
                intent = .recordArrow(side: nil, value: value)
            }

            let previous = state
            let result = archery.reduce(state: state, intent: intent, at: Int64(step))
            if !result.accepted {
                #expect(result.state == previous, "拒绝的射箭意图必须保持状态不变: step \(step)")
            }
            switch intent {
            case .completeSet:
                if result.accepted { completedSets += 1 }
            case .recordArrow(let side, let value):
                if result.accepted, value != nil {
                    #expect(side == nil)
                }
            default:
                break
            }
            #expect(result.state.leftSetPoints >= 0 && result.state.rightSetPoints >= 0)
            #expect(result.state.leftArrowSum >= 0 && result.state.rightArrowSum >= 0)
            state = result.state

            if step % 31 == 0 {
                let encoded = try JSONEncoder().encode(state)
                let decoded = try JSONDecoder().decode(ArcheryMatchState.self, from: encoded)
                #expect(decoded == state, "射箭状态 JSON 往返不一致: step \(step)")
                state = decoded
            }
        }

        #expect(state.finished, "随机合法射箭流程必须在 2000 步内结束")
        #expect(completedSets >= 3)
        #expect(state.winnerSide != nil)

        let frozen = state
        #expect(!archery.reduce(state: frozen, intent: .recordArrow(side: nil, value: 10), at: 99).accepted)
        #expect(!archery.reduce(state: frozen, intent: .completeSet(closestToCenterWinner: .left), at: 99).accepted)
        #expect(archery.reduce(state: frozen, intent: .adjustSetPoints(side: .left, delta: 1), at: 99).state == frozen)
        #expect(archery.reduce(state: frozen, intent: .repeatShootOff, at: 99).state == frozen)

        let encoded = try JSONEncoder().encode(frozen)
        let decoded = try JSONDecoder().decode(ArcheryMatchState.self, from: encoded)
        #expect(decoded == frozen)

        let reset = archery.reduce(state: decoded, intent: .reset, at: 100)
        #expect(reset.accepted)
        #expect(!reset.state.finished)
        #expect(reset.state.leftSetPoints == 0 && reset.state.rightSetPoints == 0)
        #expect(reset.state.leftArrowSum == 0 && reset.state.rightArrowSum == 0)
    }
}