import Foundation

public enum BasketballGameMode: String, Codable, Sendable {
    case fiveVFive = "five_v_five"
    case threeXThree = "three_x_three"
}

public enum BasketballRuleSet: String, Codable, Sendable {
    case fiba
    case nba
    case custom
}

public struct BasketballTimeoutPools: Codable, Equatable, Sendable {
    public var leftFirstHalf: Int
    public var rightFirstHalf: Int
    public var leftSecondHalf: Int
    public var rightSecondHalf: Int
    public var leftRegular: Int
    public var rightRegular: Int
    public var leftOvertime: Int
    public var rightOvertime: Int

    public init(
        leftFirstHalf: Int = 2,
        rightFirstHalf: Int = 2,
        leftSecondHalf: Int = 3,
        rightSecondHalf: Int = 3,
        leftRegular: Int = 7,
        rightRegular: Int = 7,
        leftOvertime: Int = 1,
        rightOvertime: Int = 1
    ) {
        self.leftFirstHalf = leftFirstHalf
        self.rightFirstHalf = rightFirstHalf
        self.leftSecondHalf = leftSecondHalf
        self.rightSecondHalf = rightSecondHalf
        self.leftRegular = leftRegular
        self.rightRegular = rightRegular
        self.leftOvertime = leftOvertime
        self.rightOvertime = rightOvertime
    }

    private enum CodingKeys: String, CodingKey {
        case leftFirstHalf, rightFirstHalf, leftSecondHalf, rightSecondHalf
        case leftRegular, rightRegular, leftOvertime, rightOvertime
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            leftFirstHalf: try container.decodeIfPresent(Int.self, forKey: .leftFirstHalf) ?? 2,
            rightFirstHalf: try container.decodeIfPresent(Int.self, forKey: .rightFirstHalf) ?? 2,
            leftSecondHalf: try container.decodeIfPresent(Int.self, forKey: .leftSecondHalf) ?? 3,
            rightSecondHalf: try container.decodeIfPresent(Int.self, forKey: .rightSecondHalf) ?? 3,
            leftRegular: try container.decodeIfPresent(Int.self, forKey: .leftRegular) ?? 7,
            rightRegular: try container.decodeIfPresent(Int.self, forKey: .rightRegular) ?? 7,
            leftOvertime: try container.decodeIfPresent(Int.self, forKey: .leftOvertime) ?? 1,
            rightOvertime: try container.decodeIfPresent(Int.self, forKey: .rightOvertime) ?? 1
        )
    }
}

public struct BasketballMatchState: Codable, Equatable, Sendable {
    public var leftName: String
    public var rightName: String
    public var leftScore: Int
    public var rightScore: Int
    public var leftFouls: Int
    public var rightFouls: Int
    public var sidesSwapped: Bool
    public var finished: Bool
    public var gameMode: BasketballGameMode
    public var ruleSet: BasketballRuleSet
    public var currentPeriod: Int
    public var periodEnded: Bool
    public var canAdvancePeriod: Bool
    public var isOvertime: Bool
    public var overtimeStartScore: Int
    public var gameTimeSeconds: Int
    public var shotTimeSeconds: Int
    public var gameTimeElapsedMs: Int = 0
    public var shotTimeElapsedMs: Int = 0
    public var gameTimeMs: Int { max(0, gameTimeSeconds * 1_000 - gameTimeElapsedMs) }
    public var shotTimeMs: Int { max(0, shotTimeSeconds * 1_000 - shotTimeElapsedMs) }
    public var displayedShotClockMs: Int { periodEnded || finished ? 0 : shotTimeMs }
    public var displayedShotClockSeconds: Int { periodEnded || finished ? 0 : shotTimeSeconds }
    public var gameRunning: Bool
    public var shotRunning: Bool
    public var timeoutPools: BasketballTimeoutPools
    public var leftTimeouts: Int
    public var rightTimeouts: Int
    /// Android 3.1 team-timeout state. A timeout remains active at zero until
    /// the operator explicitly resumes with the center clock control.
    public var timeoutActiveSide: MatchSide?
    public var timeoutRemainingSeconds: Int
    public var periodDurationSeconds: Int
    public var overtimeDurationSeconds: Int

    public init(
        leftName: String,
        rightName: String,
        gameMode: BasketballGameMode,
        ruleSet: BasketballRuleSet = .fiba,
        leftScore: Int = 0,
        rightScore: Int = 0,
        leftFouls: Int = 0,
        rightFouls: Int = 0,
        sidesSwapped: Bool = false,
        finished: Bool = false,
        currentPeriod: Int = 1,
        periodEnded: Bool = false,
        canAdvancePeriod: Bool = false,
        isOvertime: Bool = false,
        overtimeStartScore: Int = 0,
        gameTimeSeconds: Int? = nil,
        shotTimeSeconds: Int? = nil,
        gameRunning: Bool = false,
        shotRunning: Bool = false,
        timeoutPools: BasketballTimeoutPools? = nil,
        leftTimeouts: Int? = nil,
        rightTimeouts: Int? = nil,
        timeoutActiveSide: MatchSide? = nil,
        timeoutRemainingSeconds: Int = 0,
        periodDurationSeconds: Int? = nil,
        overtimeDurationSeconds: Int? = nil
    ) {
        let period = BasketballMatchEngine.periodSeconds(ruleSet, customSeconds: periodDurationSeconds)
        let overtime = ruleSet == .custom ? BasketballMatchEngine.validDuration(overtimeDurationSeconds, fallback: 300) : 300
        let defaultGameTime = gameMode == .threeXThree ? 600 : isOvertime ? overtime : period
        let defaultShotTime = BasketballMatchEngine.defaultShotSeconds(gameMode)
        let pools = timeoutPools ?? BasketballMatchEngine.defaultTimeoutPools(ruleSet)
        let active = BasketballMatchEngine.activeTimeouts(
            gameMode: gameMode,
            ruleSet: ruleSet,
            pools: pools,
            currentPeriod: currentPeriod,
            isOvertime: isOvertime
        )

        self.leftName = leftName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.rightName = rightName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.leftScore = max(0, leftScore)
        self.rightScore = max(0, rightScore)
        self.leftFouls = max(0, leftFouls)
        self.rightFouls = max(0, rightFouls)
        self.sidesSwapped = sidesSwapped
        self.finished = finished
        self.gameMode = gameMode
        self.ruleSet = ruleSet
        self.periodDurationSeconds = period
        self.overtimeDurationSeconds = overtime
        self.currentPeriod = max(1, min(currentPeriod, 4))
        self.periodEnded = periodEnded
        self.canAdvancePeriod = canAdvancePeriod
        self.isOvertime = isOvertime
        self.overtimeStartScore = max(0, overtimeStartScore)
        self.gameTimeSeconds = max(0, gameTimeSeconds ?? defaultGameTime)
        self.shotTimeSeconds = max(0, shotTimeSeconds ?? defaultShotTime)
        self.gameRunning = gameRunning && !finished
        self.shotRunning = shotRunning && !finished
        self.timeoutPools = pools
        self.leftTimeouts = max(0, leftTimeouts ?? active.left)
        self.rightTimeouts = max(0, rightTimeouts ?? active.right)
        let activeTimeoutSide = finished ? nil : timeoutActiveSide
        self.timeoutActiveSide = activeTimeoutSide
        self.timeoutRemainingSeconds = activeTimeoutSide == nil ? 0 : max(0, timeoutRemainingSeconds)
    }

    private enum CodingKeys: String, CodingKey {
        case periodDurationSeconds, overtimeDurationSeconds
        case leftName, rightName, leftScore, rightScore, leftFouls, rightFouls
        case sidesSwapped, finished, gameMode, ruleSet, currentPeriod, periodEnded
        case canAdvancePeriod, isOvertime, overtimeStartScore, gameTimeSeconds
        case shotTimeSeconds, gameTimeElapsedMs, shotTimeElapsedMs, gameRunning, shotRunning, timeoutPools
        case leftTimeouts, rightTimeouts, timeoutActiveSide
        case timeoutRemainingSeconds = "timeoutRemainingSec"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            leftName: try container.decode(String.self, forKey: .leftName),
            rightName: try container.decode(String.self, forKey: .rightName),
            gameMode: try container.decode(BasketballGameMode.self, forKey: .gameMode),
            ruleSet: try container.decodeIfPresent(BasketballRuleSet.self, forKey: .ruleSet) ?? .fiba,
            leftScore: try container.decodeIfPresent(Int.self, forKey: .leftScore) ?? 0,
            rightScore: try container.decodeIfPresent(Int.self, forKey: .rightScore) ?? 0,
            leftFouls: try container.decodeIfPresent(Int.self, forKey: .leftFouls) ?? 0,
            rightFouls: try container.decodeIfPresent(Int.self, forKey: .rightFouls) ?? 0,
            sidesSwapped: try container.decodeIfPresent(Bool.self, forKey: .sidesSwapped) ?? false,
            finished: try container.decodeIfPresent(Bool.self, forKey: .finished) ?? false,
            currentPeriod: try container.decodeIfPresent(Int.self, forKey: .currentPeriod) ?? 1,
            periodEnded: try container.decodeIfPresent(Bool.self, forKey: .periodEnded) ?? false,
            canAdvancePeriod: try container.decodeIfPresent(Bool.self, forKey: .canAdvancePeriod) ?? false,
            isOvertime: try container.decodeIfPresent(Bool.self, forKey: .isOvertime) ?? false,
            overtimeStartScore: try container.decodeIfPresent(Int.self, forKey: .overtimeStartScore) ?? 0,
            gameTimeSeconds: try container.decodeIfPresent(Int.self, forKey: .gameTimeSeconds),
            shotTimeSeconds: try container.decodeIfPresent(Int.self, forKey: .shotTimeSeconds),
            gameRunning: try container.decodeIfPresent(Bool.self, forKey: .gameRunning) ?? false,
            shotRunning: try container.decodeIfPresent(Bool.self, forKey: .shotRunning) ?? false,
            timeoutPools: try container.decodeIfPresent(BasketballTimeoutPools.self, forKey: .timeoutPools),
            leftTimeouts: try container.decodeIfPresent(Int.self, forKey: .leftTimeouts),
            rightTimeouts: try container.decodeIfPresent(Int.self, forKey: .rightTimeouts),
            timeoutActiveSide: try container.decodeIfPresent(MatchSide.self, forKey: .timeoutActiveSide),
            timeoutRemainingSeconds: try container.decodeIfPresent(Int.self, forKey: .timeoutRemainingSeconds) ?? 0,
            periodDurationSeconds: try container.decodeIfPresent(Int.self, forKey: .periodDurationSeconds),
            overtimeDurationSeconds: try container.decodeIfPresent(Int.self, forKey: .overtimeDurationSeconds)
        )
        gameTimeElapsedMs = min(999, max(0, try container.decodeIfPresent(Int.self, forKey: .gameTimeElapsedMs) ?? 0))
        shotTimeElapsedMs = min(999, max(0, try container.decodeIfPresent(Int.self, forKey: .shotTimeElapsedMs) ?? 0))
        if gameMode == .threeXThree, isOvertime {
            gameTimeSeconds = 0
        }
        if !finished, !isOvertime, gameMode == .threeXThree || currentPeriod == 4,
           gameTimeSeconds == 0, leftScore == rightScore {
            periodEnded = true
            canAdvancePeriod = true
        }
    }
}

public enum BasketballMatchIntent: Codable, Equatable, Sendable {
    case addPoints(side: MatchSide, points: Int, resetShotClock: Bool = true)
    case adjustScore(side: MatchSide, delta: Int)
    case addFoul(side: MatchSide)
    case removeFoul(side: MatchSide)
    case rename(side: MatchSide, name: String)
    case setTiming(periodSeconds: Int, overtimeSeconds: Int, resetCurrentClock: Bool)
    case setRuleSet(BasketballRuleSet)
    case setClockRunning(Bool)
    case tickClock
    case advanceClock(milliseconds: Int)
    case resetGameClock
    case resetShotClock(seconds: Int? = nil)
    case advanceToNextPeriod
    case enterOvertime
    case selectPeriod(Int)
    case useTimeout(side: MatchSide)
    case tickTimeout
    case endTimeout
    case adjustTimeout(side: MatchSide, delta: Int)
    case exchangeSides
    case reset
    case finish
}

public enum BasketballMatchEvent: Codable, Equatable, Sendable {
    case stateChanged(
        at: Int64,
        intent: BasketballMatchIntent,
        before: BasketballMatchState,
        after: BasketballMatchState
    )
}

public enum BasketballMatchEngine {
    public static func initial(
        leftName: String,
        rightName: String,
        gameMode: BasketballGameMode,
        ruleSet: BasketballRuleSet = .fiba,
        periodDurationSeconds: Int? = nil,
        overtimeDurationSeconds: Int? = nil
    ) -> BasketballMatchState {
        BasketballMatchState(leftName: leftName, rightName: rightName, gameMode: gameMode, ruleSet: ruleSet,
            periodDurationSeconds: periodDurationSeconds, overtimeDurationSeconds: overtimeDurationSeconds)
    }

    public static func hasPeriods(_ state: BasketballMatchState) -> Bool {
        state.gameMode == .fiveVFive
    }

    public static func defaultShotSeconds(_ gameMode: BasketballGameMode) -> Int {
        gameMode == .threeXThree ? 12 : 24
    }

    public static func validDuration(_ seconds: Int?, fallback: Int) -> Int {
        guard let seconds, (60...5940).contains(seconds), seconds % 60 == 0 else { return fallback }
        return seconds
    }

    public static func periodSeconds(_ ruleSet: BasketballRuleSet, customSeconds: Int? = nil) -> Int {
        ruleSet == .nba ? 720 : ruleSet == .custom ? validDuration(customSeconds, fallback: 600) : 600
    }

    public static func periodSeconds(_ state: BasketballMatchState) -> Int {
        periodSeconds(state.ruleSet, customSeconds: state.periodDurationSeconds)
    }

    public static func overtimeSeconds(_ state: BasketballMatchState) -> Int {
        state.ruleSet == .custom ? validDuration(state.overtimeDurationSeconds, fallback: 300) : 300
    }

    public static func setTiming(_ state: BasketballMatchState, period: Int, overtime: Int, resetCurrentClock: Bool) -> BasketballMatchState {
        guard state.gameMode == .fiveVFive, !state.finished, state.timeoutActiveSide == nil else { return state }
        var next = state
        next.ruleSet = .custom
        next.periodDurationSeconds = validDuration(period, fallback: 600)
        next.overtimeDurationSeconds = validDuration(overtime, fallback: 300)
        next.timeoutPools.leftOvertime = min(next.timeoutPools.leftOvertime, 1)
        next.timeoutPools.rightOvertime = min(next.timeoutPools.rightOvertime, 1)
        next.gameRunning = false
        next.shotRunning = false
        return refreshActiveTimeouts(resetCurrentClock ? resetGameClock(next) : next)
    }

    public static func overtimeSeconds() -> Int { 5 * 60 }

    public static func preservesTimingOnUndo(_ intent: BasketballMatchIntent) -> Bool {
        switch intent {
        case .addPoints, .adjustScore, .addFoul, .removeFoul, .rename, .adjustTimeout, .exchangeSides: true
        default: false
        }
    }

    public static func mergeUndoConfiguration(_ before: BasketballMatchState, _ current: BasketballMatchState) -> BasketballMatchState {
        var next = before
        next.ruleSet = current.ruleSet
        next.periodDurationSeconds = current.periodDurationSeconds
        next.overtimeDurationSeconds = current.overtimeDurationSeconds
        if before.ruleSet != current.ruleSet {
            next.timeoutPools = current.timeoutPools
            return refreshActiveTimeouts(next)
        }
        return next
    }

    public static func mergeUndoTiming(_ before: BasketballMatchState, _ current: BasketballMatchState) -> BasketballMatchState {
        var next = mergeUndoConfiguration(before, current)
        next.finished = before.finished || (current.finished && before.gameTimeSeconds > 0 && current.gameTimeSeconds == 0)
        next.currentPeriod = current.currentPeriod
        next.periodEnded = current.periodEnded
        next.canAdvancePeriod = current.canAdvancePeriod
        next.isOvertime = current.isOvertime
        next.overtimeStartScore = current.overtimeStartScore
        next.gameTimeSeconds = current.gameTimeSeconds
        next.shotTimeSeconds = current.shotTimeSeconds
        next.gameTimeElapsedMs = current.gameTimeElapsedMs
        next.shotTimeElapsedMs = current.shotTimeElapsedMs
        next.gameRunning = current.gameRunning
        next.shotRunning = current.shotRunning
        next.timeoutActiveSide = current.timeoutActiveSide
        next.timeoutRemainingSeconds = current.timeoutRemainingSeconds
        if before.currentPeriod != current.currentPeriod || before.isOvertime != current.isOvertime {
            next.timeoutPools = current.timeoutPools
            return refreshActiveTimeouts(next)
        }
        return next
    }

    public static func scoringButtons(_ state: BasketballMatchState) -> [Int] {
        state.gameMode == .threeXThree ? [1, 2] : [1, 2, 3]
    }

    public static func foulDisplayLimit(_ state: BasketballMatchState) -> Int {
        state.gameMode == .threeXThree ? 10 : 5
    }

    public static func bonusThreshold(_ state: BasketballMatchState) -> Int {
        state.gameMode == .threeXThree ? 7 : 5
    }

    public static func doubleBonusThreshold(_ state: BasketballMatchState) -> Int {
        state.gameMode == .threeXThree ? 10 : 0
    }

    public static func addPoints(_ state: BasketballMatchState, side: MatchSide, points: Int) -> BasketballMatchState {
        guard !state.finished, points > 0 else { return state }
        var next = state
        if side == .left {
            next.leftScore += points
        } else {
            next.rightScore += points
        }
        return maybeFinishAfterScore(next)
    }

    public static func adjustScore(_ state: BasketballMatchState, side: MatchSide, delta: Int) -> BasketballMatchState {
        guard !state.finished, delta != 0 else { return state }
        var next = state
        if side == .left {
            next.leftScore = max(0, next.leftScore + delta)
        } else {
            next.rightScore = max(0, next.rightScore + delta)
        }
        return next == state ? state : maybeFinishAfterScore(next)
    }

    public static func addFoul(_ state: BasketballMatchState, side: MatchSide) -> BasketballMatchState {
        guard !state.finished else { return state }
        var next = state
        if side == .left { next.leftFouls += 1 } else { next.rightFouls += 1 }
        return next
    }

    public static func removeFoul(_ state: BasketballMatchState, side: MatchSide) -> BasketballMatchState {
        guard !state.finished else { return state }
        var next = state
        if side == .left {
            guard next.leftFouls > 0 else { return state }
            next.leftFouls -= 1
        } else {
            guard next.rightFouls > 0 else { return state }
            next.rightFouls -= 1
        }
        return next
    }

    public static func rename(_ state: BasketballMatchState, side: MatchSide, name: String) -> BasketballMatchState {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return state }
        var next = state
        if side == .left { next.leftName = trimmed } else { next.rightName = trimmed }
        return next
    }

    public static func exchangeSides(_ state: BasketballMatchState) -> BasketballMatchState {
        guard !state.finished else { return state }
        var next = state
        next.sidesSwapped.toggle()
        return next
    }

    public static func finish(_ state: BasketballMatchState) -> BasketballMatchState {
        guard !state.finished else { return state }
        var next = state
        next.finished = true
        next.gameRunning = false
        next.shotRunning = false
        next.timeoutActiveSide = nil
        next.timeoutRemainingSeconds = 0
        return next
    }

    public static func reset(_ state: BasketballMatchState) -> BasketballMatchState {
        initial(leftName: state.leftName, rightName: state.rightName, gameMode: state.gameMode, ruleSet: state.ruleSet, periodDurationSeconds: state.periodDurationSeconds, overtimeDurationSeconds: state.overtimeDurationSeconds)
    }

    public static func setRuleSet(_ state: BasketballMatchState, ruleSet: BasketballRuleSet) -> BasketballMatchState {
        var next = state
        next.ruleSet = ruleSet
        next.periodDurationSeconds = periodSeconds(ruleSet, customSeconds: state.periodDurationSeconds)
        next.overtimeDurationSeconds = ruleSet == .custom ? state.overtimeDurationSeconds : 300
        if next.gameMode == .fiveVFive && !next.isOvertime {
            next.gameTimeSeconds = periodSeconds(next)
            next.gameTimeElapsedMs = 0
        }
        next.timeoutPools.leftOvertime = ruleSet == .nba ? 2 : 1
        next.timeoutPools.rightOvertime = ruleSet == .nba ? 2 : 1
        return refreshActiveTimeouts(next)
    }

    public static func setClockRunning(_ state: BasketballMatchState, running: Bool) -> BasketballMatchState {
        guard !state.finished, !running || !state.periodEnded else { return state }
        var next = state
        next.gameRunning = running
        next.shotRunning = running
        return next
    }

    public static func tickClock(_ state: BasketballMatchState) -> BasketballMatchState {
        advanceClock(state, milliseconds: 1_000)
    }

    public static func advanceClock(_ state: BasketballMatchState, milliseconds: Int) -> BasketballMatchState {
        guard state.gameRunning, !state.periodEnded, !state.finished, milliseconds > 0 else { return state }
        let shotOnly = state.gameMode == .threeXThree && state.isOvertime
        let gameMs = state.gameTimeMs
        guard shotOnly || gameMs > 0 else { return state }
        let elapsed = shotOnly ? milliseconds : min(gameMs, milliseconds)
        let gameRemaining = shotOnly ? gameMs : gameMs - elapsed
        let shotRemaining = state.shotRunning ? max(0, state.shotTimeMs - elapsed) : state.shotTimeMs
        var next = state
        next.gameTimeSeconds = (gameRemaining + 999) / 1_000
        next.shotTimeSeconds = (shotRemaining + 999) / 1_000
        next.gameTimeElapsedMs = next.gameTimeSeconds * 1_000 - gameRemaining
        next.shotTimeElapsedMs = next.shotTimeSeconds * 1_000 - shotRemaining
        guard !shotOnly, gameRemaining == 0 else { return next }

        next.gameRunning = false
        next.shotRunning = false
        if next.gameMode == .threeXThree {
            return next.leftScore == next.rightScore ? markPeriodEnded(next) : finish(next)
        }
        return handleFiveVFivePeriodExpired(next)
    }

    public static func resetGameClock(_ state: BasketballMatchState) -> BasketballMatchState {
        guard state.gameMode != .threeXThree || !state.isOvertime else { return state }
        var next = state
        next.gameRunning = false
        next.shotRunning = false
        next.periodEnded = false
        next.canAdvancePeriod = false
        next.isOvertime = state.isOvertime && state.gameMode == .fiveVFive
        next.overtimeStartScore = next.isOvertime ? state.overtimeStartScore : 0
        next.gameTimeSeconds = next.gameMode == .threeXThree ? 600 : next.isOvertime ? overtimeSeconds(next) : periodSeconds(next)
        next.gameTimeElapsedMs = 0
        next.shotTimeSeconds = defaultShotSeconds(next.gameMode)
        next.shotTimeElapsedMs = 0
        next.timeoutActiveSide = nil
        next.timeoutRemainingSeconds = 0
        return next
    }

    public static func resetShotClock(_ state: BasketballMatchState, seconds: Int? = nil) -> BasketballMatchState {
        guard !state.periodEnded, !state.finished else { return state }
        var next = state
        next.shotTimeSeconds = max(0, seconds ?? defaultShotSeconds(next.gameMode))
        next.shotTimeElapsedMs = 0
        return next
    }

    public static func advanceToNextPeriod(_ state: BasketballMatchState) -> BasketballMatchState {
        guard state.canAdvancePeriod, !state.finished else { return state }
        if state.gameMode == .threeXThree {
            guard !state.isOvertime else { return state }
            return state.leftScore == state.rightScore ? startThreeXThreeOvertime(state) : finish(state)
        }
        if state.isOvertime || state.currentPeriod >= 4 {
            return state.leftScore == state.rightScore ? enterFiveVFiveOvertime(state) : finish(state)
        }

        let previousPeriod = state.currentPeriod
        var next = state
        next.currentPeriod += 1
        next.leftFouls = 0
        next.rightFouls = 0
        next.periodEnded = false
        next.canAdvancePeriod = false
        next.isOvertime = false
        next.overtimeStartScore = 0
        next.gameTimeSeconds = periodSeconds(next)
        next.gameTimeElapsedMs = 0
        next.shotTimeSeconds = defaultShotSeconds(next.gameMode)
        next.shotTimeElapsedMs = 0
        next.gameRunning = false
        next.shotRunning = false
        next.timeoutActiveSide = nil
        next.timeoutRemainingSeconds = 0
        return next.ruleSet != .nba && previousPeriod == 2 ? refreshActiveTimeouts(next) : next
    }

    public static func enterFiveVFiveOvertime(_ state: BasketballMatchState) -> BasketballMatchState {
        guard state.gameMode == .fiveVFive, !state.finished else { return state }
        if state.periodEnded, state.isOvertime || state.currentPeriod >= 4, state.leftScore != state.rightScore {
            return state
        }
        var next = state
        next.timeoutPools.leftOvertime = next.ruleSet == .nba ? 2 : 1
        next.timeoutPools.rightOvertime = next.ruleSet == .nba ? 2 : 1
        next.isOvertime = true
        next.periodEnded = false
        next.canAdvancePeriod = false
        next.overtimeStartScore = next.leftScore
        next.gameTimeSeconds = overtimeSeconds(next)
        next.gameTimeElapsedMs = 0
        next.shotTimeSeconds = defaultShotSeconds(next.gameMode)
        next.shotTimeElapsedMs = 0
        next.leftFouls = 0
        next.rightFouls = 0
        next.finished = false
        next.gameRunning = false
        next.shotRunning = false
        next.timeoutActiveSide = nil
        next.timeoutRemainingSeconds = 0
        return refreshActiveTimeouts(next)
    }

    public static func selectPeriod(_ state: BasketballMatchState, period: Int) -> BasketballMatchState {
        guard state.gameMode == .fiveVFive else { return state }
        let target = min(max(period, 1), 4)
        guard !state.isOvertime, target != state.currentPeriod else { return state }
        var next = state
        next.currentPeriod = target
        next.isOvertime = false
        next.overtimeStartScore = 0
        next.finished = false
        next.leftFouls = 0
        next.rightFouls = 0
        next.periodEnded = false
        next.canAdvancePeriod = false
        next.timeoutActiveSide = nil
        next.timeoutRemainingSeconds = 0
        return refreshActiveTimeouts(resetGameClock(next))
    }

    public static func useTeamTimeout(_ state: BasketballMatchState, side: MatchSide) -> BasketballMatchState {
        guard !state.periodEnded, !state.finished else { return state }
        let current = side == .left ? state.leftTimeouts : state.rightTimeouts
        guard current > 0 else { return state }
        var next = setActiveTimeout(state, side: side, value: current - 1)
        next.gameRunning = false
        next.shotRunning = false
        next.timeoutActiveSide = side
        next.timeoutRemainingSeconds = timeoutDurationSeconds(next)
        return resetShotClock(next)
    }

    public static func timeoutDurationSeconds(_ state: BasketballMatchState) -> Int {
        state.gameMode == .threeXThree ? 30 : 100
    }

    public static func tickTimeout(_ state: BasketballMatchState) -> BasketballMatchState {
        guard state.timeoutActiveSide != nil, state.timeoutRemainingSeconds > 0 else { return state }
        var next = state
        next.timeoutRemainingSeconds -= 1
        return next
    }

    public static func endTimeout(_ state: BasketballMatchState) -> BasketballMatchState {
        guard state.timeoutActiveSide != nil, !state.finished else { return state }
        var next = state
        next.timeoutActiveSide = nil
        next.timeoutRemainingSeconds = 0
        next.gameRunning = true
        next.shotRunning = true
        return next
    }

    public static func adjustTimeout(_ state: BasketballMatchState, side: MatchSide, delta: Int) -> BasketballMatchState {
        let current = side == .left ? state.leftTimeouts : state.rightTimeouts
        return setActiveTimeout(state, side: side, value: current + delta)
    }

    public static func defaultTimeoutPools(_ ruleSet: BasketballRuleSet) -> BasketballTimeoutPools {
        BasketballTimeoutPools(leftOvertime: ruleSet == .nba ? 2 : 1, rightOvertime: ruleSet == .nba ? 2 : 1)
    }

    public static func activeTimeouts(
        gameMode: BasketballGameMode,
        ruleSet: BasketballRuleSet,
        pools: BasketballTimeoutPools,
        currentPeriod: Int,
        isOvertime: Bool
    ) -> (left: Int, right: Int) {
        if gameMode == .threeXThree { return (1, 1) }
        if isOvertime { return (pools.leftOvertime, pools.rightOvertime) }
        if ruleSet == .nba { return (pools.leftRegular, pools.rightRegular) }
        return currentPeriod <= 2
            ? (pools.leftFirstHalf, pools.rightFirstHalf)
            : (pools.leftSecondHalf, pools.rightSecondHalf)
    }

    private static func maybeFinishAfterScore(_ state: BasketballMatchState) -> BasketballMatchState {
        guard state.gameMode == .threeXThree, !state.periodEnded else { return state }
        let overtimeWinner = state.isOvertime && (
            state.leftScore >= state.overtimeStartScore + 2 || state.rightScore >= state.overtimeStartScore + 2
        )
        guard overtimeWinner || (!state.isOvertime && (state.leftScore >= 21 || state.rightScore >= 21)) else {
            return state
        }
        return finish(state)
    }

    private static func startThreeXThreeOvertime(_ state: BasketballMatchState) -> BasketballMatchState {
        var next = state
        next.isOvertime = true
        next.periodEnded = false
        next.canAdvancePeriod = false
        next.overtimeStartScore = next.leftScore
        next.gameTimeSeconds = 0
        next.gameTimeElapsedMs = 0
        next.shotTimeSeconds = defaultShotSeconds(next.gameMode)
        next.shotTimeElapsedMs = 0
        next.finished = false
        next.gameRunning = false
        next.shotRunning = false
        return next
    }

    private static func handleFiveVFivePeriodExpired(_ state: BasketballMatchState) -> BasketballMatchState {
        if state.isOvertime {
            return state.leftScore == state.rightScore ? markPeriodEnded(state) : finish(state)
        }
        if state.currentPeriod < 4 { return markPeriodEnded(state) }
        return state.leftScore == state.rightScore ? markPeriodEnded(state) : finish(state)
    }

    private static func markPeriodEnded(_ state: BasketballMatchState) -> BasketballMatchState {
        var next = state
        next.periodEnded = true
        next.canAdvancePeriod = true
        return next
    }

    private static func refreshActiveTimeouts(_ state: BasketballMatchState) -> BasketballMatchState {
        var next = state
        let active = activeTimeouts(
            gameMode: next.gameMode,
            ruleSet: next.ruleSet,
            pools: next.timeoutPools,
            currentPeriod: next.currentPeriod,
            isOvertime: next.isOvertime
        )
        next.leftTimeouts = active.left
        next.rightTimeouts = active.right
        return next
    }

    /// The editor and reducer use the same cap for this ruleset and period.
    public static func maximumTimeouts(_ state: BasketballMatchState) -> Int {
        if state.gameMode == .threeXThree { return 1 }
        if state.isOvertime { return state.ruleSet == .nba ? 2 : 1 }
        if state.ruleSet == .nba { return 7 }
        return state.currentPeriod <= 2 ? 2 : 3
    }

    private static func setActiveTimeout(_ state: BasketballMatchState, side: MatchSide, value: Int) -> BasketballMatchState {
        let clamped = min(max(value, 0), maximumTimeouts(state))
        if state.gameMode == .threeXThree {
            var next = state
            if side == .left { next.leftTimeouts = clamped } else { next.rightTimeouts = clamped }
            return next
        }

        var next = state
        if next.isOvertime {
            if side == .left { next.timeoutPools.leftOvertime = clamped } else { next.timeoutPools.rightOvertime = clamped }
        } else if next.ruleSet == .nba {
            if side == .left { next.timeoutPools.leftRegular = clamped } else { next.timeoutPools.rightRegular = clamped }
        } else if next.currentPeriod <= 2 {
            if side == .left { next.timeoutPools.leftFirstHalf = clamped } else { next.timeoutPools.rightFirstHalf = clamped }
        } else if side == .left {
            next.timeoutPools.leftSecondHalf = clamped
        } else {
            next.timeoutPools.rightSecondHalf = clamped
        }
        return refreshActiveTimeouts(next)
    }
}

public struct BasketballMatchReducer: DomainReducer {
    public init() {}

    public func reduce(
        state: BasketballMatchState,
        intent: BasketballMatchIntent,
        at epochMilliseconds: Int64
    ) -> ReduceResult<BasketballMatchState, BasketballMatchEvent> {
        let next: BasketballMatchState
        switch intent {
        case .addPoints(let side, let points, let resetShotClock):
            let scored = BasketballMatchEngine.addPoints(state, side: side, points: points)
            next = resetShotClock && !scored.finished
                ? BasketballMatchEngine.resetShotClock(scored)
                : scored
        case .adjustScore(let side, let delta):
            next = BasketballMatchEngine.adjustScore(state, side: side, delta: delta)
        case .addFoul(let side):
            next = BasketballMatchEngine.addFoul(state, side: side)
        case .removeFoul(let side):
            next = BasketballMatchEngine.removeFoul(state, side: side)
        case .rename(let side, let name):
            next = BasketballMatchEngine.rename(state, side: side, name: name)
        case .setTiming(let period, let overtime, let reset):
            next = BasketballMatchEngine.setTiming(state, period: period, overtime: overtime, resetCurrentClock: reset)
        case .setRuleSet(let ruleSet):
            next = BasketballMatchEngine.setRuleSet(state, ruleSet: ruleSet)
        case .setClockRunning(let running):
            next = BasketballMatchEngine.setClockRunning(state, running: running)
        case .tickClock:
            next = BasketballMatchEngine.tickClock(state)
        case .advanceClock(let milliseconds):
            next = BasketballMatchEngine.advanceClock(state, milliseconds: milliseconds)
        case .resetGameClock:
            next = BasketballMatchEngine.resetGameClock(state)
        case .resetShotClock(let seconds):
            next = BasketballMatchEngine.resetShotClock(state, seconds: seconds)
        case .advanceToNextPeriod:
            next = BasketballMatchEngine.advanceToNextPeriod(state)
        case .enterOvertime:
            next = BasketballMatchEngine.enterFiveVFiveOvertime(state)
        case .selectPeriod(let period):
            next = BasketballMatchEngine.selectPeriod(state, period: period)
        case .useTimeout(let side):
            next = BasketballMatchEngine.useTeamTimeout(state, side: side)
        case .tickTimeout:
            next = BasketballMatchEngine.tickTimeout(state)
        case .endTimeout:
            next = BasketballMatchEngine.endTimeout(state)
        case .adjustTimeout(let side, let delta):
            next = BasketballMatchEngine.adjustTimeout(state, side: side, delta: delta)
        case .exchangeSides:
            next = BasketballMatchEngine.exchangeSides(state)
        case .reset:
            next = BasketballMatchEngine.reset(state)
        case .finish:
            next = BasketballMatchEngine.finish(state)
        }

        guard next != state else {
            return .rejected(state: state, reason: "State unchanged")
        }
        if case .advanceClock = intent, next.gameRunning == state.gameRunning, next.finished == state.finished {
            return .init(state: next, events: [])
        }
        // The current state already holds the clock values. Keep tick events
        // only at clock boundaries so the saved history does not grow per second.
        switch intent {
        case .tickClock where next.gameRunning == state.gameRunning
                && next.shotRunning == state.shotRunning
                && next.periodEnded == state.periodEnded
                && next.isOvertime == state.isOvertime
                && next.finished == state.finished,
             .tickTimeout where next.timeoutRemainingSeconds > 0:
            return .init(state: next, events: [])
        default:
            break
        }
        return .init(
            state: next,
            events: [.stateChanged(at: epochMilliseconds, intent: intent, before: state, after: next)]
        )
    }
}

public enum BasketballClockDisplay {
    public static func units(_ ms: Int, threshold: Int) -> Int {
        let remaining = max(0, ms)
        return remaining <= threshold * 1_000 ? (remaining + 99) / 100 : ((remaining + 999) / 1_000) * 10
    }

    public static func game(_ ms: Int) -> String {
        let tenths = units(ms, threshold: 60)
        if tenths <= 600 { return "\(tenths / 10).\(tenths % 10)" }
        let seconds = tenths / 10
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    public static func shot(_ ms: Int) -> String {
        let tenths = units(ms, threshold: 5)
        return tenths < 50 ? "\(tenths / 10).\(tenths % 10)" : String(tenths / 10)
    }
}
