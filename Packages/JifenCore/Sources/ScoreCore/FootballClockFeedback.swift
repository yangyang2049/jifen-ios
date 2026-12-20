import Foundation

/// 足球比赛钟的两种「到点」一次性事件计数。
///
/// 仅在「运行中走表」的实时 tick 路径（[recordLiveAdvance]）里递增；恢复存档、
/// 重置、换半场只做对齐（[align]），因此界面可以用「首次组合对齐计数」的方式
/// 做到每次事件只响一次、不因重组重复震动、也不会在回到前台时补响。
///
/// 与 Android `FootballClockFeedback` / `FootballClockHapticLatch` 语义一致：
/// 手机与手表共用同一份计数口径，不持久化、不参与联动协议。
public struct FootballClockFeedback: Equatable, Sendable {
    /// 超过该窗口的旧事件只推进闩锁，不再补震动（防止从后台回来补震）。
    public static let freshnessWindowMilliseconds: Int64 = 3_000

    /// 进入伤停补时（11 人制）的次数。
    public private(set) var injuryTimeEntryCount: Int
    /// 半场/加时半场走满（常规时间 + 补时）停表的次数。
    public private(set) var periodEndCount: Int
    /// 最近一次计数递增对应的墙钟毫秒：事件**真实发生**的时刻，不是被观察到的时刻。
    public private(set) var injuryTimeEntryAtEpochMilliseconds: Int64
    public private(set) var periodEndAtEpochMilliseconds: Int64
    public var lastEventAtEpochMilliseconds: Int64 {
        max(injuryTimeEntryAtEpochMilliseconds, periodEndAtEpochMilliseconds)
    }

    /// 实时观察的上一拍；`nil` 表示尚未对齐（首次组合、恢复、重置后）。
    private var observedStage: Int?
    private var observedElapsedSeconds: Int
    /// 上一拍对应的墙钟毫秒，用于还原冻结恢复后「这一拍真实走了多少秒」。
    private var observedAtEpochMilliseconds: Int64

    public init(
        injuryTimeEntryCount: Int = 0,
        periodEndCount: Int = 0,
        lastEventAtEpochMilliseconds: Int64 = 0
    ) {
        self.injuryTimeEntryCount = injuryTimeEntryCount
        self.periodEndCount = periodEndCount
        self.injuryTimeEntryAtEpochMilliseconds = injuryTimeEntryCount > 0 ? lastEventAtEpochMilliseconds : 0
        self.periodEndAtEpochMilliseconds = periodEndCount > 0 ? lastEventAtEpochMilliseconds : 0
        self.observedStage = nil
        self.observedElapsedSeconds = 0
        self.observedAtEpochMilliseconds = 0
    }

    /// 对齐到刚恢复 / 刚重置 / 刚换半场的状态：只更新观察锚点，不递增任何计数。
    public mutating func align(
        state: FootballMatchState,
        elapsedSeconds: Int,
        at epochMilliseconds: Int64
    ) {
        observedStage = state.timer.stage
        observedElapsedSeconds = max(0, elapsedSeconds)
        observedAtEpochMilliseconds = epochMilliseconds
    }

    /// 实时走表的一拍。调用方只需传入本拍的显示秒数；上一拍由本类型自己维护。
    ///
    /// - Parameters:
    ///   - state: 本拍所在半场（阶段、半场长度、补时配置）的状态。
    ///   - elapsedSeconds: 本拍的显示流逝秒数（已按 常规时间 + 补时 封顶）。
    ///   - wasRunning: 本拍期间比赛钟是否在走（停表时不产生事件）。
    ///   - epochMilliseconds: 本拍的墙钟毫秒，用于把事件时刻回推到它真正发生的时刻。
    /// - Returns: 本拍是否产生了新事件。
    @discardableResult
    public mutating func recordLiveAdvance(
        state: FootballMatchState,
        elapsedSeconds: Int,
        wasRunning: Bool,
        at epochMilliseconds: Int64
    ) -> Bool {
        let stage = state.timer.stage
        let elapsed = max(0, elapsedSeconds)
        // 首次观察、换半场、重置（秒数回退）都只对齐，不产生事件。
        guard let observedStage, observedStage == stage, elapsed >= observedElapsedSeconds else {
            align(state: state, elapsedSeconds: elapsed, at: epochMilliseconds)
            return false
        }
        let previous = observedElapsedSeconds
        let displayedAdvance = elapsed - previous
        guard displayedAdvance > 0 else {
            observedAtEpochMilliseconds = epochMilliseconds
            return false
        }
        // 显示秒数在到点处会被封顶，冻结恢复时（后台/锁屏）一跳可能真实走了几分钟。
        // 用墙钟补回被封顶吞掉的那段，才能算出「越过边界后又走了多久」。
        let wallClockAdvance = observedAtEpochMilliseconds > 0
            ? max(0, (epochMilliseconds - observedAtEpochMilliseconds) / 1_000)
            : Int64(displayedAdvance)
        let advancedSeconds = max(Int64(displayedAdvance), wallClockAdvance)
        let advancedToSeconds = Int64(previous) + advancedSeconds
        observedElapsedSeconds = elapsed
        observedAtEpochMilliseconds = epochMilliseconds
        guard wasRunning else { return false }

        let periodLength = state.currentPeriodLengthSeconds
        let target = state.targetSeconds
        // 11 人制才配置补时；补时为 0 时不存在「进入补时」。
        let hasConfiguredStoppage = !state.isFiveAside && target > periodLength
        let enteredStoppage = hasConfiguredStoppage && previous <= periodLength && elapsed > periodLength
        let periodEnded = previous < target && elapsed >= target
        guard enteredStoppage || periodEnded else { return false }

        // 事件时刻 = 本拍时刻 - 越过边界之后又走了多少秒，钳制在 >= 0。
        if enteredStoppage {
            injuryTimeEntryCount += 1
            injuryTimeEntryAtEpochMilliseconds = Self.eventEpochMilliseconds(
                at: epochMilliseconds,
                advancedToSeconds: advancedToSeconds,
                boundarySeconds: Int64(periodLength) + 1
            )
        }
        if periodEnded {
            periodEndCount += 1
            periodEndAtEpochMilliseconds = Self.eventEpochMilliseconds(
                at: epochMilliseconds,
                advancedToSeconds: advancedToSeconds,
                boundarySeconds: Int64(target)
            )
        }
        return true
    }

    /// 进入补时边界 = 半场长度 + 1 秒；阶段结束边界 = 半场长度 + 补时。
    private static func eventEpochMilliseconds(
        at epochMilliseconds: Int64,
        advancedToSeconds: Int64,
        boundarySeconds: Int64
    ) -> Int64 {
        let overshootSeconds = max(0, advancedToSeconds - boundarySeconds)
        return max(0, epochMilliseconds - overshootSeconds * 1_000)
    }
}

/// 一次性触觉闩锁：界面首次组合时用当时的计数构造（对齐），之后只对「新产生」
/// 且在新鲜窗口内的事件放行。
public struct FootballClockHapticLatch: Equatable, Sendable {
    public struct Decision: Equatable, Sendable {
        /// 进入伤停补时（中等震动）。
        public var injuryTimeEntry: Bool
        /// 半场/阶段到点停表（强烈震动）。
        public var periodEnd: Bool

        public init(injuryTimeEntry: Bool = false, periodEnd: Bool = false) {
            self.injuryTimeEntry = injuryTimeEntry
            self.periodEnd = periodEnd
        }

        public var any: Bool { injuryTimeEntry || periodEnd }
    }

    private var handledInjuryTimeEntryCount: Int
    private var handledPeriodEndCount: Int
    private let freshnessWindowMilliseconds: Int64

    public init(
        feedback: FootballClockFeedback,
        freshnessWindowMilliseconds: Int64 = FootballClockFeedback.freshnessWindowMilliseconds
    ) {
        self.handledInjuryTimeEntryCount = feedback.injuryTimeEntryCount
        self.handledPeriodEndCount = feedback.periodEndCount
        self.freshnessWindowMilliseconds = max(0, freshnessWindowMilliseconds)
    }

    /// 消费一次计数快照。计数只增不减，闩锁也只前进。
    public mutating func consume(
        _ feedback: FootballClockFeedback,
        nowEpochMilliseconds: Int64
    ) -> Decision {
        let injuryTimeEntry = feedback.injuryTimeEntryCount > handledInjuryTimeEntryCount
        let periodEnd = feedback.periodEndCount > handledPeriodEndCount
        handledInjuryTimeEntryCount = max(handledInjuryTimeEntryCount, feedback.injuryTimeEntryCount)
        handledPeriodEndCount = max(handledPeriodEndCount, feedback.periodEndCount)
        func isFresh(_ timestamp: Int64) -> Bool {
            timestamp > 0 && nowEpochMilliseconds >= timestamp
                && nowEpochMilliseconds - timestamp <= freshnessWindowMilliseconds
        }
        return Decision(
            injuryTimeEntry: injuryTimeEntry && isFresh(feedback.injuryTimeEntryAtEpochMilliseconds),
            periodEnd: periodEnd && isFresh(feedback.periodEndAtEpochMilliseconds)
        )
    }
}
