import Foundation
import ScoreCore
import Testing

/// 足球到点触觉计数：只有「运行中走表」的实时 tick 才递增，
/// 恢复 / 重置 / 换半场只对齐计数（对齐安卓 FootballClockFeedback 语义）。
@Suite struct FootballClockFeedbackTests {
    private func state(
        stage: Int = 1,
        isFiveAside: Bool = false,
        halfLengthSeconds: Int = 2_700,
        extraHalfLengthSeconds: Int = 900,
        elapsedSeconds: Int = 0,
        isRunning: Bool = true,
        stoppageSeconds: [Int] = [0, 0, 0, 0]
    ) -> FootballMatchState {
        FootballMatchState(
            leftName: "Home",
            rightName: "Away",
            timer: FootballTimerStateV2(
                stage: stage,
                halfLengthSeconds: halfLengthSeconds,
                extraHalfLengthSeconds: extraHalfLengthSeconds,
                elapsedSeconds: elapsedSeconds,
                isRunning: isRunning,
                savedWallClockMilliseconds: 0,
                stoppageSeconds: stoppageSeconds
            ),
            isFiveAside: isFiveAside
        )
    }

    /// 逐秒走表，返回是否产生过事件。
    private func drain(
        _ feedback: inout FootballClockFeedback,
        state: FootballMatchState,
        from: Int,
        to: Int,
        wasRunning: Bool = true,
        startEpochMilliseconds: Int64 = 10_000
    ) -> Bool {
        var produced = false
        for elapsed in from...to {
            let step = feedback.recordLiveAdvance(
                state: state,
                elapsedSeconds: elapsed,
                wasRunning: wasRunning,
                at: startEpochMilliseconds + Int64(elapsed - from) * 1_000
            )
            produced = step || produced
        }
        return produced
    }

    // MARK: - 进入伤停补时

    @Test func eleventASideIncrementsOnceWhenTheLiveClockCrossesRegulation() {
        let firstHalf = state(elapsedSeconds: 2_699, stoppageSeconds: [60, 0, 0, 0])
        var feedback = FootballClockFeedback()
        feedback.align(state: firstHalf, elapsedSeconds: 2_699, at: 10_000)

        let reachedRegulation = feedback.recordLiveAdvance(
            state: firstHalf, elapsedSeconds: 2_700, wasRunning: true, at: 11_000
        )
        #expect(!reachedRegulation)
        #expect(feedback.injuryTimeEntryCount == 0)
        #expect(feedback.periodEndCount == 0)

        let enteredStoppage = feedback.recordLiveAdvance(
            state: firstHalf, elapsedSeconds: 2_701, wasRunning: true, at: 12_000
        )
        #expect(enteredStoppage)
        #expect(feedback.injuryTimeEntryCount == 1)
        #expect(feedback.periodEndCount == 0)
        // 事件发生在越过边界的那一秒，就是本拍时刻。
        #expect(feedback.lastEventAtEpochMilliseconds == 12_000)

        let stillInStoppage = feedback.recordLiveAdvance(
            state: firstHalf, elapsedSeconds: 2_702, wasRunning: true, at: 13_000
        )
        #expect(!stillInStoppage)
        #expect(feedback.injuryTimeEntryCount == 1)
    }

    @Test func crossingRegulationIsNotReportedWithoutConfiguredInjuryTime() {
        // 补时为 0 时上限就是常规时间，越过常规时间不算「进入补时」。
        let firstHalf = state(elapsedSeconds: 2_700)
        var feedback = FootballClockFeedback()
        feedback.align(state: firstHalf, elapsedSeconds: 2_700, at: 10_000)
        let produced = feedback.recordLiveAdvance(
            state: firstHalf, elapsedSeconds: 2_701, wasRunning: true, at: 11_000
        )
        #expect(!produced)
        #expect(feedback.injuryTimeEntryCount == 0)
    }

    @Test func fiveASideNeverReportsInjuryTime() {
        let fiveASide = state(isFiveAside: true, halfLengthSeconds: 1_200, elapsedSeconds: 1_199)
        var feedback = FootballClockFeedback()
        feedback.align(state: fiveASide, elapsedSeconds: 1_199, at: 10_000)
        // 显示秒数即使被跳到常规时间之外，5 人制也只有阶段到点。
        let produced = feedback.recordLiveAdvance(
            state: fiveASide, elapsedSeconds: 1_201, wasRunning: true, at: 12_000
        )
        #expect(produced)
        #expect(feedback.injuryTimeEntryCount == 0)
        #expect(feedback.periodEndCount == 1)
    }

    // MARK: - 半场 / 阶段到点

    @Test func periodEndIncrementsWhenTheRunningClockReachesTheLimitAndStops() {
        let firstHalf = state(elapsedSeconds: 2_759, stoppageSeconds: [60, 0, 0, 0])
        var feedback = FootballClockFeedback()
        feedback.align(state: firstHalf, elapsedSeconds: 2_759, at: 10_000)

        let idle = feedback.recordLiveAdvance(
            state: firstHalf, elapsedSeconds: 2_759, wasRunning: true, at: 10_000
        )
        #expect(!idle)
        let reachedLimit = feedback.recordLiveAdvance(
            state: firstHalf, elapsedSeconds: 2_760, wasRunning: true, at: 11_000
        )
        #expect(reachedLimit)
        #expect(feedback.periodEndCount == 1)
        #expect(feedback.injuryTimeEntryCount == 0)
        #expect(feedback.lastEventAtEpochMilliseconds == 11_000)

        // 停表后继续刷新不再重复计数。
        let stopped = feedback.recordLiveAdvance(
            state: firstHalf, elapsedSeconds: 2_760, wasRunning: false, at: 12_000
        )
        #expect(!stopped)
        #expect(feedback.periodEndCount == 1)
    }

    @Test(arguments: [
        (stage: 2, periodLength: 2_700, stoppage: [0, 30, 0, 0]),
        (stage: 3, periodLength: 900, stoppage: [0, 0, 30, 0]),
        (stage: 4, periodLength: 900, stoppage: [0, 0, 0, 30])
    ])
    func periodEndIncrementsForEveryEleventASidePeriod(
        stage: Int, periodLength: Int, stoppage: [Int]
    ) {
        let configured = state(
            stage: stage,
            extraHalfLengthSeconds: 900,
            elapsedSeconds: periodLength - 1,
            stoppageSeconds: stoppage
        )
        let target = configured.targetSeconds
        #expect(target == periodLength + 30)

        var feedback = FootballClockFeedback()
        feedback.align(state: configured, elapsedSeconds: periodLength - 1, at: 10_000)
        let produced = drain(&feedback, state: configured, from: periodLength, to: target)
        #expect(produced)
        #expect(feedback.periodEndCount == 1)
        #expect(feedback.injuryTimeEntryCount == 1)
    }

    @Test func periodEndIncrementsForFiveASideHalves() {
        for stage in [1, 2] {
            let fiveASide = state(
                stage: stage,
                isFiveAside: true,
                halfLengthSeconds: 1_200,
                elapsedSeconds: 1_199
            )
            var feedback = FootballClockFeedback()
            feedback.align(state: fiveASide, elapsedSeconds: 1_199, at: 10_000)
            let produced = feedback.recordLiveAdvance(
                state: fiveASide, elapsedSeconds: 1_200, wasRunning: true, at: 11_000
            )
            #expect(produced)
            #expect(feedback.periodEndCount == 1)
            #expect(feedback.injuryTimeEntryCount == 0)
        }
    }

    @Test func aStoppedClockNeverProducesEvents() {
        let firstHalf = state(elapsedSeconds: 2_699, stoppageSeconds: [60, 0, 0, 0])
        var feedback = FootballClockFeedback()
        feedback.align(state: firstHalf, elapsedSeconds: 2_699, at: 10_000)
        let crossedWhilePaused = feedback.recordLiveAdvance(
            state: firstHalf, elapsedSeconds: 2_701, wasRunning: false, at: 12_000
        )
        let endedWhilePaused = feedback.recordLiveAdvance(
            state: firstHalf, elapsedSeconds: 2_760, wasRunning: false, at: 13_000
        )
        #expect(!crossedWhilePaused)
        #expect(!endedWhilePaused)
        #expect(feedback.injuryTimeEntryCount == 0)
        #expect(feedback.periodEndCount == 0)
    }

    // MARK: - 恢复 / 重置 / 换半场不计数

    @Test func aRestoredClockDoesNotIncrementOnItsFirstObservation() {
        // 首次观察（对应冷启动 / 续玩 / 重新打开记分牌）只对齐，不产生事件。
        var feedback = FootballClockFeedback()
        let produced = feedback.recordLiveAdvance(
            state: state(elapsedSeconds: 2_760, stoppageSeconds: [60, 0, 0, 0]),
            elapsedSeconds: 2_760,
            wasRunning: true,
            at: 10_000
        )
        #expect(!produced)
        #expect(feedback.injuryTimeEntryCount == 0)
        #expect(feedback.periodEndCount == 0)
        #expect(feedback.lastEventAtEpochMilliseconds == 0)
    }

    @Test func aResetClockOnlyRealigns() {
        let running = state(elapsedSeconds: 2_701, stoppageSeconds: [60, 0, 0, 0])
        var feedback = FootballClockFeedback()
        feedback.align(state: running, elapsedSeconds: 2_701, at: 10_000)
        // 重置后秒数回退：只对齐。
        let afterReset = feedback.recordLiveAdvance(
            state: state(elapsedSeconds: 0, stoppageSeconds: [60, 0, 0, 0]),
            elapsedSeconds: 0,
            wasRunning: true,
            at: 11_000
        )
        #expect(!afterReset)
        #expect(feedback.injuryTimeEntryCount == 0)
        #expect(feedback.periodEndCount == 0)
        // 对齐后新的走表照常计数。
        let crossedAgain = feedback.recordLiveAdvance(
            state: state(elapsedSeconds: 2_700, stoppageSeconds: [60, 0, 0, 0]),
            elapsedSeconds: 2_701,
            wasRunning: true,
            at: 12_000
        )
        #expect(crossedAgain)
        #expect(feedback.injuryTimeEntryCount == 1)
    }

    @Test func switchingHalfDoesNotIncrementAndTheNextHalfStillFires() {
        let firstHalf = state(elapsedSeconds: 2_760, stoppageSeconds: [60, 0, 0, 0])
        var feedback = FootballClockFeedback()
        feedback.align(state: firstHalf, elapsedSeconds: 2_760, at: 10_000)

        // 进入下半场：阶段变化 + 秒数归零，两者都不产生事件。
        let secondHalf = state(stage: 2, elapsedSeconds: 0, stoppageSeconds: [0, 60, 0, 0])
        let afterSwitch = feedback.recordLiveAdvance(
            state: secondHalf, elapsedSeconds: 0, wasRunning: true, at: 11_000
        )
        #expect(!afterSwitch)
        #expect(feedback.injuryTimeEntryCount == 0)
        #expect(feedback.periodEndCount == 0)

        let produced = drain(
            &feedback, state: secondHalf, from: 2_699, to: 2_701, startEpochMilliseconds: 20_000
        )
        #expect(produced)
        #expect(feedback.injuryTimeEntryCount == 1)
        #expect(feedback.periodEndCount == 0)
    }

    // MARK: - 新鲜窗口与闩锁

    @Test func theLatchAlignsAtFirstCompositionAndOnlyVoicesNewEvents() {
        var feedback = FootballClockFeedback()
        var latch = FootballClockHapticLatch(feedback: feedback)
        #expect(!latch.consume(feedback, nowEpochMilliseconds: 10_000).any)

        let crossing = state(elapsedSeconds: 2_699, stoppageSeconds: [60, 0, 0, 0])
        feedback.align(state: crossing, elapsedSeconds: 2_699, at: 10_000)
        let produced = feedback.recordLiveAdvance(
            state: crossing, elapsedSeconds: 2_701, wasRunning: true, at: 12_000
        )
        #expect(produced)

        let decision = latch.consume(feedback, nowEpochMilliseconds: 12_100)
        #expect(decision.injuryTimeEntry)
        #expect(!decision.periodEnd)
        // 重组重复消费同一份计数不会再响。
        #expect(!latch.consume(feedback, nowEpochMilliseconds: 12_200).any)
    }

    @Test func bothEventsInTheSameTickAreVoicedOnce() {
        let period = state(elapsedSeconds: 2_699, stoppageSeconds: [2, 0, 0, 0])
        var feedback = FootballClockFeedback()
        feedback.align(state: period, elapsedSeconds: 2_699, at: 18_000)
        let produced = feedback.recordLiveAdvance(
            state: period, elapsedSeconds: 2_702, wasRunning: true, at: 21_000
        )
        #expect(produced)
        #expect(feedback.injuryTimeEntryCount == 1)
        #expect(feedback.periodEndCount == 1)
        #expect(feedback.lastEventAtEpochMilliseconds == 21_000)

        var latch = FootballClockHapticLatch(feedback: FootballClockFeedback())
        let decision = latch.consume(feedback, nowEpochMilliseconds: 21_100)
        #expect(decision.injuryTimeEntry)
        #expect(decision.periodEnd)
        #expect(!latch.consume(feedback, nowEpochMilliseconds: 21_200).any)
    }

    /// 对齐安卓 `late_catch_up_backdates_the_event_so_it_is_not_replayed`：
    /// 进程被冻结 25 分钟后恢复，阶段到点其实发生在 5 分钟前，新鲜窗口必须丢弃它。
    @Test func lateCatchUpBackdatesTheEventSoItIsNotReplayed() {
        let fiveASide = state(isFiveAside: true, halfLengthSeconds: 1_200, elapsedSeconds: 0)
        var feedback = FootballClockFeedback()
        feedback.align(state: fiveASide, elapsedSeconds: 0, at: 1_000_000)
        // 冻结 25 分钟：显示秒数被封顶在 1_200，但墙钟真实过去了 1_500 秒。
        let now: Int64 = 1_000_000 + 1_500_000
        let produced = feedback.recordLiveAdvance(
            state: fiveASide, elapsedSeconds: 1_200, wasRunning: true, at: now
        )
        #expect(produced)
        #expect(feedback.periodEndCount == 1)
        #expect(feedback.lastEventAtEpochMilliseconds == now - 5 * 60 * 1_000)

        var latch = FootballClockHapticLatch(feedback: FootballClockFeedback())
        #expect(!latch.consume(feedback, nowEpochMilliseconds: now).any)
        // 闩锁已推进：同一份旧计数不会再响。
        #expect(!latch.consume(feedback, nowEpochMilliseconds: now + 100).any)
    }

    @Test func aStaleInjuryEntryAloneIsDroppedButAFreshPeriodEndIsVoiced() {
        // 恢复时补时已开始 59 秒，半场刚刚结束。
        let period = state(elapsedSeconds: 2_699, stoppageSeconds: [60, 0, 0, 0])
        var feedback = FootballClockFeedback()
        feedback.align(state: period, elapsedSeconds: 2_699, at: 1_000_000)
        let now: Int64 = 1_000_000 + 61_000
        let produced = feedback.recordLiveAdvance(
            state: period, elapsedSeconds: 2_760, wasRunning: true, at: now
        )
        #expect(produced)
        #expect(feedback.injuryTimeEntryCount == 1)
        #expect(feedback.periodEndCount == 1)
        #expect(feedback.lastEventAtEpochMilliseconds == now)

        var latch = FootballClockHapticLatch(feedback: FootballClockFeedback())
        let decision = latch.consume(feedback, nowEpochMilliseconds: now + 200)
        #expect(decision.periodEnd)
        #expect(!decision.injuryTimeEntry)
        #expect(!latch.consume(feedback, nowEpochMilliseconds: now + 300).any)
    }

    @Test func anInjuryEntryOlderThanTheWindowIsNotReplayedOnItsOwn() {
        let firstHalf = state(elapsedSeconds: 2_699, stoppageSeconds: [60, 0, 0, 0])
        var feedback = FootballClockFeedback()
        feedback.align(state: firstHalf, elapsedSeconds: 2_699, at: 1_000_000)
        // 冻结 10 秒后恢复：补时事件发生在 8 秒前，超出 3 秒新鲜窗口。
        let now: Int64 = 1_000_000 + 11_000
        let produced = feedback.recordLiveAdvance(
            state: firstHalf, elapsedSeconds: 2_710, wasRunning: true, at: now
        )
        #expect(produced)
        #expect(feedback.injuryTimeEntryCount == 1)
        // 走了 11 秒才越过 2701，事件发生在 9 秒前。
        #expect(feedback.lastEventAtEpochMilliseconds == 1_002_000)

        var latch = FootballClockHapticLatch(feedback: FootballClockFeedback())
        #expect(!latch.consume(feedback, nowEpochMilliseconds: now).any)
        #expect(!latch.consume(feedback, nowEpochMilliseconds: now + 100).any)
    }

    @Test func anEventOlderThanTheFreshnessWindowAdvancesTheLatchSilently() {
        let period = state(elapsedSeconds: 2_699, stoppageSeconds: [60, 0, 0, 0])
        var feedback = FootballClockFeedback()
        feedback.align(state: period, elapsedSeconds: 2_699, at: 10_000)
        // 从后台回来时一跳 32 秒：事件真实发生在 30 秒前。
        let jumped = feedback.recordLiveAdvance(
            state: period, elapsedSeconds: 2_731, wasRunning: true, at: 42_000
        )
        #expect(jumped)
        #expect(feedback.injuryTimeEntryCount == 1)
        #expect(feedback.lastEventAtEpochMilliseconds == 12_000)

        var latch = FootballClockHapticLatch(feedback: FootballClockFeedback())
        #expect(!latch.consume(feedback, nowEpochMilliseconds: 42_000).any)
        // 闩锁已推进：同一份旧计数不会再响。
        #expect(!latch.consume(feedback, nowEpochMilliseconds: 42_100).any)
        // 之后真正新鲜的事件照常响。
        let ended = feedback.recordLiveAdvance(
            state: state(elapsedSeconds: 2_760, stoppageSeconds: [60, 0, 0, 0]),
            elapsedSeconds: 2_760,
            wasRunning: true,
            at: 71_000
        )
        #expect(ended)
        #expect(latch.consume(feedback, nowEpochMilliseconds: 71_200).periodEnd)
    }
}
