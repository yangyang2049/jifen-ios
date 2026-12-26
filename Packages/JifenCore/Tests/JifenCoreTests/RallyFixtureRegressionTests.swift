import Foundation
import Testing
@testable import ScoreCore

/// 接入仓库既有 `scripts/fixtures/rally-v1.tsv`（550 条，pingpong 274 / badminton 276）。
/// 逐条用真实 `RallyMatchReducer` 打完整局：不换边，L/R 只表示 logical left/right，
/// `-` 表示未结束；乒乓球 11 分净胜 2 无封顶，羽毛球 21 分净胜 2 封顶 30。
/// fixture 期望值原样读取，不做任何改写或裁剪。
private struct RallyFixtureRow: Sendable {
    let id: String
    let sport: String
    let actions: String
    let left: Int
    let right: Int
    let winner: String
}

private func fixtureURL() -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // JifenCoreTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // JifenCore
        .deletingLastPathComponent() // Packages
        .deletingLastPathComponent() // jifen-ios
        .appendingPathComponent("scripts/fixtures/rally-v1.tsv")
}

private func loadRallyFixture() throws -> [RallyFixtureRow] {
    let url = fixtureURL()
    let raw = try String(contentsOf: url, encoding: .utf8)
    let lines = raw.split(whereSeparator: \.isNewline).map(String.init)
    guard let header = lines.first else {
        Issue.record("rally-v1.tsv is empty")
        return []
    }
    #expect(header == "id\tsport\tactions\tleft\tright\twinner")
    return lines.dropFirst().compactMap { line in
        let columns = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard columns.count == 6,
              let left = Int(columns[3]),
              let right = Int(columns[4]) else {
            Issue.record("Malformed fixture row: \(line)")
            return nil
        }
        return RallyFixtureRow(
            id: columns[0],
            sport: columns[1],
            actions: columns[2],
            left: left,
            right: right,
            winner: columns[5]
        )
    }
}

private func singleGameRules(for sport: String) -> RallyRuleSet {
    switch sport {
    case "pingpong": RallyRuleSet.pingPong(maxSets: 1)
    case "badminton": RallyRuleSet.badminton(maxSets: 1)
    default: fatalError("Unsupported fixture sport \(sport)")
    }
}

/// 独立参考模型：只描述单局规则，用于校验真实引擎而不是替代它。
private struct SingleGameReference {
    let target: Int
    let cap: Int?
    let winByTwo: Bool

    func isFinished(_ left: Int, _ right: Int) -> Bool {
        if let cap, max(left, right) >= cap {
            return left != right
        }
        guard max(left, right) >= target else { return false }
        if winByTwo && abs(left - right) < 2 { return false }
        return left >= target || right >= target
    }
}

private struct ReplayOutcome {
    let state: RallyMatchState
    let winner: String
    let acceptedPoints: Int
}

@discardableResult
private func replay(
    actions: String,
    rules: RallyRuleSet,
    stopWhenFinished: Bool = true
) -> ReplayOutcome {
    let reducer = RallyMatchReducer()
    var state = RallyMatchEngine.initial(leftName: "L", rightName: "R", rules: rules)
    var winner = "-"
    var accepted = 0
    for (index, character) in actions.enumerated() {
        let side: MatchSide = character == "L" ? .left : .right
        let result = reducer.reduce(state: state, intent: .pointWon(side), at: Int64(index + 1))
        if result.accepted {
            accepted += 1
            state = result.state
        }
        for event in result.events {
            if case .matchFinished(let side?) = event {
                winner = side == .left ? "L" : "R"
            }
        }
        if state.finished && stopWhenFinished { break }
    }
    return ReplayOutcome(state: state, winner: winner, acceptedPoints: accepted)
}

@Suite("Rally fixture v1 (550 rows)")
struct RallyFixtureRegressionTests {
    @Test func rulesMatchProductContract() {
        let pingPong = singleGameRules(for: "pingpong")
        #expect(pingPong.pointsToWinSet == 11)
        #expect(pingPong.winByTwo)
        #expect(pingPong.pointCap == nil)

        let badminton = singleGameRules(for: "badminton")
        #expect(badminton.pointsToWinSet == 21)
        #expect(badminton.winByTwo)
        #expect(badminton.pointCap == 30)
    }

    /// `RallyMatchReducer.setWinner(in:setNumber:)` 最小反例：
    /// 11:11 后右方连得 2 分到 11:13（24 拍，双方均过 10 分且净胜 2），旧实现先判左方达 11 分而误判 .left。
    /// 实际调用范围：仅 `finalizePointResult` → 本函数，供 `ScoreboardSessionFactory.rally` 的 13 个
    /// rally 项目使用（乒乓球/乒乓球双打/羽毛球/羽毛球双打/匹克球/匹克球双打/毽球/壁球/排球/气排球/沙滩排球/桌上足球/桌上足球双打）；
    /// 网球四项目走 `TennisMatch.setWinner`，不经过此函数。
    @Test func minimalRightWinCounterexampleAtDeuceAfterTarget() {
        let rules = singleGameRules(for: "pingpong")
        let actions = String(repeating: "RL", count: 11) + "RR"
        let outcome = replay(actions: actions, rules: rules)
        #expect(outcome.acceptedPoints == 24)
        #expect(outcome.state.leftPoints == 11)
        #expect(outcome.state.rightPoints == 13)
        #expect(outcome.state.leftSets == 0 && outcome.state.rightSets == 1)
        #expect(outcome.state.finished)
        #expect(outcome.winner == "R")
        #expect(outcome.state.sidesSwapped == false)

        let reducer = RallyMatchReducer()
        var state = RallyMatchEngine.initial(leftName: "L", rightName: "R", rules: rules)
        var finalEvents: [RallyMatchEvent] = []
        for (index, character) in actions.enumerated() {
            let side: MatchSide = character == "L" ? .left : .right
            let result = reducer.reduce(state: state, intent: .pointWon(side), at: Int64(index + 1))
            state = result.state
            finalEvents = result.events
        }
        #expect(finalEvents.contains(.setCompleted(
            winner: .right,
            setNumber: 1,
            leftPoints: 11,
            rightPoints: 13,
            leftSets: 0,
            rightSets: 1
        )))
        #expect(finalEvents.contains(.matchFinished(winner: .right)))

        // 对称对照：左方 13:11 仍判左方胜，证明修复不是简单翻转左右。
        let mirror = replay(actions: String(repeating: "RL", count: 11) + "LL", rules: rules)
        #expect(mirror.acceptedPoints == 24)
        #expect(mirror.state.leftPoints == 13 && mirror.state.rightPoints == 11)
        #expect(mirror.state.leftSets == 1 && mirror.state.rightSets == 0)
        #expect(mirror.state.finished)
        #expect(mirror.winner == "L")
    }

    @Test func everyFixtureRowMatchesRealEngineScoreAndWinner() throws {
        let rows = try loadRallyFixture()
        #expect(rows.count == 550)
        #expect(rows.filter { $0.sport == "pingpong" }.count == 274)
        #expect(rows.filter { $0.sport == "badminton" }.count == 276)

        for row in rows {
            let rules = singleGameRules(for: row.sport)
            let outcome = replay(actions: row.actions, rules: rules)
            let actualWinner = outcome.state.finished ? outcome.winner : "-"

            #expect(
                outcome.state.leftPoints == row.left,
                "\(row.id) left score mismatch: actions=\(row.actions)"
            )
            #expect(
                outcome.state.rightPoints == row.right,
                "\(row.id) right score mismatch: actions=\(row.actions)"
            )
            #expect(
                actualWinner == row.winner,
                "\(row.id) winner mismatch: expected \(row.winner), got \(actualWinner), sets \(outcome.state.leftSets):\(outcome.state.rightSets), finished=\(outcome.state.finished)"
            )
            #expect(
                outcome.state.finished == (row.winner != "-"),
                "\(row.id) finished flag mismatch"
            )
            // 不换边：标识始终绑定 logical left/right，sidesSwapped 不被夹具驱动改写。
            #expect(outcome.state.sidesSwapped == false, "\(row.id) must not swap sides")
            #expect(
                outcome.acceptedPoints == row.actions.count,
                "\(row.id) fixture must stop exactly at the terminal point"
            )
        }
    }

    @Test func fixtureRowsAgreeWithIndependentReferenceModel() throws {
        let rows = try loadRallyFixture()
        for row in rows {
            let reference: SingleGameReference
            if row.sport == "pingpong" {
                reference = SingleGameReference(target: 11, cap: nil, winByTwo: true)
            } else {
                reference = SingleGameReference(target: 21, cap: 30, winByTwo: true)
            }
            var left = 0
            var right = 0
            for character in row.actions {
                if character == "L" { left += 1 } else { right += 1 }
            }
            #expect(left == row.left && right == row.right, "\(row.id) action tally mismatch")
            #expect(
                reference.isFinished(left, right) == (row.winner != "-"),
                "\(row.id) reference finish disagreement"
            )
        }
    }
}

@Suite("Rally deterministic stress and recovery")
struct RallyStressRegressionTests {
    private struct SeededGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            // SplitMix64: fixed seed, platform-independent sequence.
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func nextBool() -> Bool { next() & 1 == 1 }
    }

    @Test func fixedSeedRandomRalliesMatchReferenceAndStopAtFinish() {
        for sport in ["pingpong", "badminton"] {
            let rules = singleGameRules(for: sport)
            let reference = sport == "pingpong"
                ? SingleGameReference(target: 11, cap: nil, winByTwo: true)
                : SingleGameReference(target: 21, cap: 30, winByTwo: true)
            var generator = SeededGenerator(state: sport == "pingpong" ? 0x362_0001 : 0x362_0002)
            let reducer = RallyMatchReducer()

            for game in 0..<200 {
                var state = RallyMatchEngine.initial(leftName: "L", rightName: "R", rules: rules)
                var expectedLeft = 0
                var expectedRight = 0
                var points = 0
                while !state.finished && points < 400 {
                    let side: MatchSide = generator.nextBool() ? .left : .right
                    let result = reducer.reduce(state: state, intent: .pointWon(side), at: Int64(points + 1))
                    #expect(result.accepted)
                    state = result.state
                    if side == .left { expectedLeft += 1 } else { expectedRight += 1 }
                    points += 1
                    // 到达终局的那一分允许撞到 cap 或超过 target；其余时刻比分必须与参考一致。
                    if let cap = reference.cap {
                        expectedLeft = min(expectedLeft, cap)
                        expectedRight = min(expectedRight, cap)
                    }
                    #expect(state.leftPoints == expectedLeft, "\(sport) game \(game) left")
                    #expect(state.rightPoints == expectedRight, "\(sport) game \(game) right")
                    #expect(state.sidesSwapped == false)
                    if reference.isFinished(expectedLeft, expectedRight) {
                        #expect(state.finished, "\(sport) game \(game) must finish as soon as reference is terminal")
                        #expect(points == expectedLeft + expectedRight || reference.cap != nil)
                    }
                }
                #expect(state.finished, "\(sport) game \(game) should finish under 400 rallies")

                // 结束后保护：任何计分/改分都不得改变终局。
                let frozen = state
                for side in [MatchSide.left, .right] {
                    let rejectedPoint = reducer.reduce(state: frozen, intent: .pointWon(side), at: 1)
                    #expect(!rejectedPoint.accepted)
                    #expect(rejectedPoint.state == frozen)
                    let rejectedAdjust = reducer.reduce(
                        state: frozen, intent: .adjustPoints(side: side, delta: 1), at: 2
                    )
                    #expect(!rejectedAdjust.accepted)
                    #expect(rejectedAdjust.state == frozen)
                }
            }
        }
    }

    @Test func interruptedGameResumesFromSerializedSnapshotAtEveryCutPoint() throws {
        let rules = singleGameRules(for: "pingpong")
        let actions = "LRLRLRLRLRLRLRLRLRLR" + "LLLRRR" + "LL"
        // 15:13 终局之前的任意切点都能 JSON 往返恢复后继续到同一结果。
        for cut in 0...actions.count {
            let prefix = String(actions.prefix(cut))
            let suffix = String(actions.dropFirst(cut))
            let direct = replay(actions: actions, rules: rules)

            var state = RallyMatchEngine.initial(leftName: "L", rightName: "R", rules: rules)
            let reducer = RallyMatchReducer()
            var winner = "-"
            var index = 0
            for character in prefix {
                let side: MatchSide = character == "L" ? .left : .right
                let result = reducer.reduce(state: state, intent: .pointWon(side), at: Int64(index + 1))
                if result.accepted { state = result.state }
                for event in result.events {
                    if case .matchFinished(let side?) = event {
                        winner = side == .left ? "L" : "R"
                    }
                }
                index += 1
            }
            // 模拟异常中断后从持久化快照恢复。
            let data = try JSONEncoder().encode(state)
            state = try JSONDecoder().decode(RallyMatchState.self, from: data)
            #expect(state.sidesSwapped == false)

            var events: [RallyMatchEvent] = []
            for character in suffix where !state.finished {
                let side: MatchSide = character == "L" ? .left : .right
                let result = reducer.reduce(state: state, intent: .pointWon(side), at: Int64(index + 1))
                if result.accepted { state = result.state }
                events.append(contentsOf: result.events)
                index += 1
            }
            for event in events {
                if case .matchFinished(let side?) = event { winner = side == .left ? "L" : "R" }
            }
            #expect(state == direct.state, "cut \(cut) diverged after JSON restore")
            #expect(winner == direct.winner)
        }
    }

    @Test func undoByReplayRestoresDeletedPointAndForfeitEndsMatch() {
        let rules = singleGameRules(for: "pingpong")
        let reducer = RallyMatchReducer()
        var state = RallyMatchEngine.initial(leftName: "L", rightName: "R", rules: rules)
        for _ in 0..<4 {
            state = reducer.reduce(state: state, intent: .pointWon(.left), at: 1).state
        }
        state = reducer.reduce(state: state, intent: .pointWon(.right), at: 2).state
        #expect(state.leftPoints == 4 && state.rightPoints == 1)

        // 撤销最后一分（按当前局回放去掉最后动作）与重放前 4 分状态一致。
        var replayPrefix = RallyMatchEngine.initial(leftName: "L", rightName: "R", rules: rules)
        for _ in 0..<4 {
            replayPrefix = reducer.reduce(state: replayPrefix, intent: .pointWon(.left), at: 1).state
        }
        #expect(state.currentSetReplay?.actions.last == .pointWon(.right))
        #expect(replayPrefix.leftPoints == 4 && replayPrefix.rightPoints == 0)

        // 乒乓放弃：必须走完黄牌 → 红牌 → 红牌（report）序列，随后放弃直接判负并保护终局。
        var carded = RallyMatchEngine.initial(leftName: "L", rightName: "R", rules: rules)
        for type in [PingPongAdministrativeActionType.yellowCard, .redCard, .redCard] {
            let result = reducer.reduce(
                state: carded,
                intent: .pingPongAdministrativeAction(type: type, side: .left),
                at: 3
            )
            #expect(result.accepted)
            carded = result.state
        }
        #expect(carded.pingPongPenaltyStage(for: .left) == .report)
        let forfeit = reducer.reduce(state: carded, intent: .pingPongForfeit(side: .left), at: 4)
        #expect(forfeit.accepted)
        #expect(forfeit.state.finished)
        #expect(forfeit.state.pingPongForfeitSide == .left)
        #expect(forfeit.events.contains(.matchFinished(winner: .right)))
        let after = reducer.reduce(state: forfeit.state, intent: .pointWon(.right), at: 5)
        #expect(!after.accepted)
        #expect(after.state == forfeit.state)

        // 羽毛球取消资格直接判负；结束后的判罚与得分均被拒绝。
        let badmintonRules = singleGameRules(for: "badminton")
        var badminton = RallyMatchEngine.initial(leftName: "L", rightName: "R", rules: badmintonRules)
        let disqualify = reducer.reduce(
            state: badminton,
            intent: .badmintonMisconduct(side: .right, kind: .disqualify),
            at: 6
        )
        #expect(disqualify.accepted)
        badminton = disqualify.state
        #expect(badminton.finished)
        #expect(disqualify.events.contains(.matchFinished(winner: .left)))
        let lateMisconduct = reducer.reduce(
            state: badminton,
            intent: .badmintonMisconduct(side: .left, kind: .yellow),
            at: 7
        )
        #expect(!lateMisconduct.accepted)
        #expect(lateMisconduct.state == badminton)
    }
}