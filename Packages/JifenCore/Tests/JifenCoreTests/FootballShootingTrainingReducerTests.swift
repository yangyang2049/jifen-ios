import Foundation
import ScoreCore
import Testing

@Suite struct FootballShootingTrainingReducerTests {
    private let reducer = FootballShootingTrainingReducer()
    private let startTime = Date(timeIntervalSince1970: 1_700_000_000)
    private let epoch: Int64 = 1_700_000_000_000

    private func makeState(mode: FootballShootingMode, finished: Bool = false) -> FootballShootingTrainingState {
        FootballShootingTrainingState(mode: mode, startTime: startTime, finished: finished)
    }

    @Test("五种模式 recordShot 接受并累计计数")
    func fiveModesRecordShotAcceptedAndAccumulate() {
        let modes: [(FootballShootingMode, FootballShootingCategory)] = [
            (.penalty, .penalty),
            (.freeKick, .freeKick),
            (.inside, .inside),
            (.outside, .outside),
            (.free, .penalty),
        ]
        for (mode, category) in modes {
            var state = makeState(mode: mode)
            let made = reducer.reduce(
                state: state,
                intent: .recordShot(category: category, made: true),
                at: epoch
            )
            let missed = reducer.reduce(
                state: made.state,
                intent: .recordShot(category: category, made: false),
                at: epoch + 1_000
            )
            state = missed.state
            #expect(made.accepted && missed.accepted)
            #expect(state.totalShots == 2)
            #expect(state.totalMade == 1)
            #expect(state.totalMiss == 1)
            #expect(state.counts.categoryMade(category) == 1)
            #expect(state.counts.categoryShots(category) == 2)
            #expect(made.events == [.shotRecorded(category: category, made: true, counts: made.state.counts)])
            #expect(missed.events == [.shotRecorded(category: category, made: false, counts: missed.state.counts)])
        }
    }

    @Test("固定模式拒绝错类别，state 不变且 events 为空")
    func fixedModeRejectsWrongCategory() {
        let state = makeState(mode: .penalty)
        let rejected = reducer.reduce(
            state: state,
            intent: .recordShot(category: .inside, made: true),
            at: epoch
        )
        #expect(!rejected.accepted)
        #expect(rejected.reason == "Category does not match mode")
        #expect(rejected.state.totalShots == 0)
        #expect(rejected.events.isEmpty)

        let accepted = reducer.reduce(
            state: rejected.state,
            intent: .recordShot(category: .penalty, made: true),
            at: epoch
        )
        #expect(accepted.accepted)
        #expect(accepted.state.totalShots == 1)
    }

    @Test("自由模式四类八项累计与命中率四舍五入")
    func freeModeAccumulatesFourCategoriesAndRoundedPercentage() {
        // 四类各记一笔进 / 一笔未进，八格各为 1。
        var state = makeState(mode: .free)
        let sequence: [(FootballShootingCategory, Bool)] = [
            (.penalty, true), (.penalty, false),
            (.freeKick, true), (.freeKick, false),
            (.inside, true), (.inside, false),
            (.outside, true), (.outside, false),
        ]
        for (category, made) in sequence {
            let result = reducer.reduce(
                state: state,
                intent: .recordShot(category: category, made: made),
                at: epoch
            )
            state = result.state
            #expect(result.accepted)
        }
        let counts = state.counts
        #expect(counts.totalShots == 8)
        #expect(counts.totalMade == 4)
        #expect(counts.totalMiss == 4)
        #expect(counts.penaltyMade == 1 && counts.penaltyMiss == 1)
        #expect(counts.freeKickMade == 1 && counts.freeKickMiss == 1)
        #expect(counts.insideMade == 1 && counts.insideMiss == 1)
        #expect(counts.outsideMade == 1 && counts.outsideMiss == 1)
        #expect(state.percentage == 50)

        // 命中率四舍五入：3/8=38, 2/3=67, 1/3=33, 5/6=83。
        let cases: [(made: Int, miss: Int, expected: Int)] = [
            (3, 5, 38), (2, 1, 67), (1, 2, 33), (5, 1, 83),
        ]
        for (made, miss, expected) in cases {
            var session = FootballShootingTrainingSession(
                mode: .free, startTime: startTime
            )
            var madeLeft = made
            var missLeft = miss
            var ms = epoch
            while madeLeft > 0 || missLeft > 0 {
                if madeLeft > 0 {
                    let result = reducer.reduce(
                        state: session,
                        intent: .recordShot(category: .penalty, made: true),
                        at: ms
                    )
                    session = result.state
                    madeLeft -= 1
                } else if missLeft > 0 {
                    let result = reducer.reduce(
                        state: session,
                        intent: .recordShot(category: .penalty, made: false),
                        at: ms
                    )
                    session = result.state
                    missLeft -= 1
                }
                ms += 1_000
            }
            #expect(session.totalShots == made + miss)
            #expect(session.percentage == expected)
        }
    }

    @Test("undoLastShot 全局撤销，跨类别顺序")
    func undoLastShotGlobalAcrossCategories() {
        var state = makeState(mode: .free)
        let sequence: [(FootballShootingCategory, Bool)] = [
            (.penalty, true), (.freeKick, false), (.inside, true),
        ]
        for (category, made) in sequence {
            let result = reducer.reduce(
                state: state,
                intent: .recordShot(category: category, made: made),
                at: epoch
            )
            state = result.state
            #expect(result.accepted)
        }

        let first = reducer.reduce(state: state, intent: .undoLastShot, at: epoch)
        #expect(first.accepted)
        #expect(first.events == [.shotUndone(category: .inside, made: true, counts: first.state.counts)])
        #expect(first.state.totalShots == 2)

        let second = reducer.reduce(state: first.state, intent: .undoLastShot, at: epoch)
        #expect(second.accepted)
        #expect(second.events == [.shotUndone(category: .freeKick, made: false, counts: second.state.counts)])
        #expect(second.state.totalShots == 1)

        let third = reducer.reduce(state: second.state, intent: .undoLastShot, at: epoch)
        #expect(third.accepted)
        #expect(third.state.totalShots == 0)

        let empty = reducer.reduce(state: third.state, intent: .undoLastShot, at: epoch)
        #expect(!empty.accepted)
        #expect(empty.reason == "No retained shot to undo")
        #expect(empty.events.isEmpty)
    }

    @Test("undoTargeted 分区撤销跳过更晚的其他类别与同类别另一侧")
    func undoTargetedSkipsLaterOtherCategoriesAndOppositeSide() {
        var state = makeState(mode: .free)
        let sequence: [(FootballShootingCategory, Bool)] = [
            (.penalty, true),   // 0
            (.inside, false),   // 1
            (.penalty, false),  // 2
            (.inside, true),    // 3
            (.penalty, true),   // 4
        ]
        for (category, made) in sequence {
            let result = reducer.reduce(
                state: state,
                intent: .recordShot(category: category, made: made),
                at: epoch
            )
            state = result.state
            #expect(result.accepted)
        }

        // 撤销最近一笔 penalty made：索引 4，不碰索引 0。
        let first = reducer.reduce(
            state: state,
            intent: .undoTargeted(category: .penalty, made: true),
            at: epoch
        )
        #expect(first.accepted)
        #expect(first.events == [.shotUndone(category: .penalty, made: true, counts: first.state.counts)])
        #expect(first.state.counts.categoryMade(.penalty) == 1)
        #expect(first.state.counts.count(category: .penalty, made: false) == 1)

        // 撤销最近一笔 inside made：索引 3，保留索引 1 的 inside miss。
        let second = reducer.reduce(
            state: first.state,
            intent: .undoTargeted(category: .inside, made: true),
            at: epoch
        )
        #expect(second.accepted)
        #expect(second.events == [.shotUndone(category: .inside, made: true, counts: second.state.counts)])
        #expect(second.state.counts.count(category: .inside, made: false) == 1)

        // 同类别另一侧：撤销 penalty miss，不应误删 penalty made。
        let third = reducer.reduce(
            state: second.state,
            intent: .undoTargeted(category: .penalty, made: false),
            at: epoch
        )
        #expect(third.accepted)
        #expect(third.events == [.shotUndone(category: .penalty, made: false, counts: third.state.counts)])
        #expect(third.state.counts.categoryMade(.penalty) == 1)

        let missing = reducer.reduce(
            state: third.state,
            intent: .undoTargeted(category: .outside, made: true),
            at: epoch
        )
        #expect(!missing.accepted)
        #expect(missing.events.isEmpty)
    }

    @Test("结束后拒绝 record/undo，仅 reset 被接受，finish 后 reset 成功")
    func finishedStateRejectsAllButResetThenResetAccepted() {
        var state = makeState(mode: .free)
        let recorded = reducer.reduce(
            state: state,
            intent: .recordShot(category: .penalty, made: true),
            at: epoch
        )
        state = recorded.state
        let finished = reducer.reduce(state: state, intent: .finish, at: epoch)
        #expect(finished.accepted)
        #expect(finished.events == [.finished(counts: finished.state.counts)])
        #expect(finished.state.finished)

        let rejectedRecord = reducer.reduce(
            state: finished.state,
            intent: .recordShot(category: .inside, made: false),
            at: epoch
        )
        let rejectedUndo = reducer.reduce(state: finished.state, intent: .undoLastShot, at: epoch)
        let rejectedTarget = reducer.reduce(
            state: finished.state,
            intent: .undoTargeted(category: .penalty, made: true),
            at: epoch
        )
        for rejected in [rejectedRecord, rejectedUndo, rejectedTarget] {
            #expect(!rejected.accepted)
            #expect(rejected.reason == "Already finished")
            #expect(rejected.events.isEmpty)
            #expect(rejected.state.finished)
        }

        let reset = reducer.reduce(state: finished.state, intent: .reset, at: epoch + 5_000)
        #expect(reset.accepted)
        #expect(reset.events == [.reset])
        #expect(reset.state.finished == false)
        #expect(reset.state.totalShots == 0)

        let afterReset = reducer.reduce(
            state: reset.state,
            intent: .recordShot(category: .penalty, made: true),
            at: epoch + 6_000
        )
        #expect(afterReset.accepted)
        #expect(afterReset.state.totalShots == 1)
    }

    @Test("空训练 finish 被拒：No shots recorded")
    func emptyTrainingFinishRejected() {
        let state = makeState(mode: .free)
        let result = reducer.reduce(state: state, intent: .finish, at: epoch)
        #expect(!result.accepted)
        #expect(result.reason == "No shots recorded")
        #expect(result.events.isEmpty)
        #expect(result.state.finished == false)
    }

    @Test("reset 保留 mode、时间戳为 epoch、清空计数与 finished")
    func resetPreservesModeClearsCountsAndFinished() {
        var state = makeState(mode: .free)
        let first = reducer.reduce(
            state: state,
            intent: .recordShot(category: .inside, made: true),
            at: epoch
        )
        let second = reducer.reduce(
            state: first.state,
            intent: .recordShot(category: .outside, made: false),
            at: epoch + 1_000
        )
        #expect(second.state.totalShots == 2)

        let reset = reducer.reduce(
            state: second.state,
            intent: .reset,
            at: epoch + 123_000
        )
        #expect(reset.accepted)
        #expect(reset.state.mode == .free)
        #expect(reset.state.startTime == Date(timeIntervalSince1970: Double(epoch + 123_000) / 1_000))
        #expect(reset.state.totalShots == 0)
        #expect(reset.state.totalMade == 0)
        #expect(reset.state.totalMiss == 0)
        #expect(reset.state.finished == false)
    }

    @Test("非法时间戳被拒：-1 与 Int64.max")
    func invalidTimestampRejected() {
        let state = makeState(mode: .free)
        for bad in [-1 as Int64, Int64.max] {
            let result = reducer.reduce(
                state: state,
                intent: .recordShot(category: .penalty, made: true),
                at: bad
            )
            #expect(!result.accepted)
            #expect(result.reason == "Invalid shot timestamp")
            #expect(result.events.isEmpty)
            #expect(result.state.totalShots == 0)
        }

        let good = reducer.reduce(
            state: state,
            intent: .recordShot(category: .penalty, made: true),
            at: epoch
        )
        #expect(good.accepted)
        #expect(good.state.totalShots == 1)
    }

    @Test("JSON 编解码往返：state/session 均可且出手保序")
    func jsonRoundTripStateAndSessionPreservesOrder() throws {
        var state = makeState(mode: .free)
        let sequence: [(FootballShootingCategory, Bool)] = [
            (.penalty, true), (.freeKick, false), (.outside, true),
        ]
        for (category, made) in sequence {
            let result = reducer.reduce(
                state: state,
                intent: .recordShot(category: category, made: made),
                at: epoch
            )
            state = result.state
            #expect(result.accepted)
        }

        let stateData = try JSONEncoder().encode(state)
        let decodedState = try JSONDecoder().decode(
            FootballShootingTrainingState.self,
            from: stateData
        )
        #expect(decodedState.totalShots == state.totalShots)
        #expect(decodedState.totalMade == state.totalMade)
        #expect(decodedState.shots.map { $0.category } == state.shots.map { $0.category })
        #expect(decodedState.shots.map { $0.made } == state.shots.map { $0.made })

        let session = FootballShootingTrainingSession(
            mode: .free,
            startTime: startTime,
            shots: state.shots,
            finished: false
        )
        let sessionData = try JSONEncoder().encode(session)
        let decodedSession = try JSONDecoder().decode(
            FootballShootingTrainingSession.self,
            from: sessionData
        )
        #expect(decodedSession.shots.map { $0.category } == session.shots.map { $0.category })
        #expect(decodedSession.shots.map { $0.made } == session.shots.map { $0.made })
    }

    @Test("超过 4096 明细后 earlierCounts 折算，总计数与命中率不回退")
    func overflowFoldsEarlierCountsWithoutRegressingTotals() {
        let shots: [FootballShootingShot] = (0..<4100).map { i in
            FootballShootingShot(
                category: FootballShootingCategory.fixedOrder[i % 4],
                made: i % 3 == 0,
                timestamp: Date(timeIntervalSince1970: Double(i) / 1_000)
            )
        }
        let expectedMade = shots.filter { $0.made }.count
        let expectedPercentage = Int((Double(expectedMade) * 100 / Double(shots.count)).rounded())

        // state init 路径：最早的出手折入 earlierCounts，总数不回退。
        let state = FootballShootingTrainingState(
            mode: .free,
            startTime: startTime,
            shots: shots
        )
        #expect(state.totalShots == 4100)
        #expect(state.totalMade == expectedMade)
        #expect(state.totalMiss == 4100 - expectedMade)
        #expect(state.percentage == expectedPercentage)

        // DomainReducer 转换路径：经 state reducer 再记一笔，总数继续累计。
        let result = reducer.reduce(
            state: state,
            intent: .recordShot(category: .inside, made: true),
            at: epoch
        )
        #expect(result.accepted)
        #expect(result.state.totalShots == 4101)
        #expect(result.state.totalMade == expectedMade + 1)
        #expect(result.state.totalMiss == 4100 - expectedMade)
    }

    @Test("FootballShootingTokens 生成与解析")
    func tokensGenerateAndParse() {
        for category in FootballShootingCategory.fixedOrder {
            let madeToken = FootballShootingTokens.shotToken(category: category, made: true)
            let missToken = FootballShootingTokens.shotToken(category: category, made: false)
            #expect(madeToken == "football_shooting_\(category.rawValue)_made")
            #expect(missToken == "football_shooting_\(category.rawValue)_miss")
            #expect(FootballShootingTokens.parseShot(madeToken)?.category == category)
            #expect(FootballShootingTokens.parseShot(madeToken)?.made == true)
            #expect(FootballShootingTokens.parseShot(missToken)?.category == category)
            #expect(FootballShootingTokens.parseShot(missToken)?.made == false)
            #expect(FootballShootingTokens.isToken(madeToken))
            #expect(FootballShootingTokens.isToken(missToken))
        }

        #expect(FootballShootingTokens.rateToken(83) == "football_shooting_rate_83")
        #expect(FootballShootingTokens.parseRate("football_shooting_rate_83") == 83)
        #expect(FootballShootingTokens.parseRate("football_shooting_rate_0") == 0)
        #expect(FootballShootingTokens.rateToken(38) == "football_shooting_rate_38")

        #expect(FootballShootingTokens.isToken("足球射门训练") == false)
        #expect(FootballShootingTokens.isToken(nil) == false)
        #expect(FootballShootingTokens.parseShot("football_shooting_penalty") == nil)
        #expect(FootballShootingTokens.parseRate("football_shooting_rate_abc") == nil)
        #expect(FootballShootingTokens.parseShot("football_shooting_rate_83") == nil)
    }

    @Test("state 与 session 两条 reducer 路径计数一致")
    func stateAndSessionReducerPathsAgree() {
        let session = FootballShootingTrainingSession(mode: .free, startTime: startTime)
        let sessionResult = reducer.reduce(
            state: session,
            intent: .recordShot(category: .inside, made: true),
            at: epoch
        )
        let state = makeState(mode: .free)
        let stateResult = reducer.reduce(
            state: state,
            intent: .recordShot(category: .inside, made: true),
            at: epoch
        )
        #expect(sessionResult.accepted == stateResult.accepted)
        #expect(stateResult.state.totalShots == sessionResult.state.totalShots)
        #expect(stateResult.state.totalMade == sessionResult.state.totalMade)
        #expect(stateResult.state.counts.categoryMade(.inside) == 1)
    }

    @Test("4 射 2 进在固定模式与自由模式均为 50%")
    func fourShotsTwoMadeEqualsFiftyPercentAcrossModes() throws {
        // 固定模式：4 射 2 进 -> 50%
        for (mode, category) in [
            (FootballShootingMode.penalty, FootballShootingCategory.penalty),
            (.freeKick, .freeKick),
            (.inside, .inside),
            (.outside, .outside),
        ] {
            var state = makeState(mode: mode)
            for (offset, made) in [true, false, true, false].enumerated() {
                let result = reducer.reduce(
                    state: state,
                    intent: .recordShot(category: category, made: made),
                    at: epoch + Int64(offset * 1_000)
                )
                #expect(result.accepted)
                state = result.state
            }
            #expect(state.totalShots == 4)
            #expect(state.totalMade == 2)
            #expect(state.totalMiss == 2)
            #expect(state.percentage == 50)
            #expect(state.counts.categoryPercentage(category) == 50)
        }

        // 自由模式：跨四类 4 射 2 进 -> 50%，并验证结束与 JSON 恢复保持一致。
        var freeState = makeState(mode: .free)
        let freeSequence: [(FootballShootingCategory, Bool)] = [
            (.penalty, true),
            (.freeKick, false),
            (.inside, true),
            (.outside, false),
        ]
        for (offset, item) in freeSequence.enumerated() {
            let result = reducer.reduce(
                state: freeState,
                intent: .recordShot(category: item.0, made: item.1),
                at: epoch + Int64(offset * 1_000)
            )
            #expect(result.accepted)
            freeState = result.state
        }
        let finished = reducer.reduce(state: freeState, intent: .finish, at: epoch + 5_000)
        #expect(finished.accepted)
        #expect(finished.state.totalShots == 4)
        #expect(finished.state.totalMade == 2)
        #expect(finished.state.percentage == 50)

        let restored = try JSONDecoder().decode(
            FootballShootingTrainingState.self,
            from: JSONEncoder().encode(finished.state)
        )
        #expect(restored.totalShots == 4)
        #expect(restored.totalMade == 2)
        #expect(restored.percentage == 50)
        #expect(restored.finished)
    }
}
