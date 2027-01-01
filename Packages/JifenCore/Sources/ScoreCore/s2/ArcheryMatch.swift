import Foundation

/// World Archery set-points rules (aligned with HOS `archeryReducer` / Android parity helpers).
public struct ArcheryMatchRules: Codable, Equatable, Sendable {
    public var normalArrowsPerSet: Int
    public var shootOffArrowsPerSet: Int
    public var setPointsToWin: Int
    public var setPointsWin: Int
    public var shootOffSetPointsWin: Int
    public var setPointsTie: Int

    public init(
        normalArrowsPerSet: Int = 3,
        shootOffArrowsPerSet: Int = 1,
        setPointsToWin: Int = 6,
        setPointsWin: Int = 2,
        shootOffSetPointsWin: Int = 1,
        setPointsTie: Int = 1
    ) {
        self.normalArrowsPerSet = max(1, normalArrowsPerSet)
        self.shootOffArrowsPerSet = max(1, shootOffArrowsPerSet)
        self.setPointsToWin = max(1, setPointsToWin)
        self.setPointsWin = max(1, setPointsWin)
        self.shootOffSetPointsWin = max(1, shootOffSetPointsWin)
        self.setPointsTie = max(0, setPointsTie)
    }

    public static let `default` = ArcheryMatchRules()

    public static func forFormat(_ format: CompetitionFormat?) -> Self {
        switch format {
        case .mixedDoubles: return Self(normalArrowsPerSet: 4, setPointsToWin: 5)
        case .team: return Self(normalArrowsPerSet: 6, setPointsToWin: 5)
        default: return .default
        }
    }

    public var competitionFormat: CompetitionFormat {
        switch normalArrowsPerSet {
        case 4: return .mixedDoubles
        case 6: return .team
        default: return .singles
        }
    }
}

public struct ArcheryMatchState: Codable, Equatable, Sendable {
    public var leftName: String
    public var rightName: String
    public var leftArrowSum: Int
    public var rightArrowSum: Int
    public var leftSetPoints: Int
    public var rightSetPoints: Int
    public var currentSet: Int
    public var currentShooterIsLeft: Bool
    public var openingShooterIsLeft: Bool
    public var arrowsLeftThisSet: Int
    public var arrowsRightThisSet: Int
    public var arrowsPerSet: Int
    public var pendingSetNumber: Int
    public var pendingSetWinnerIsLeft: Bool?
    public var pendingLeftSetPoints: Int
    public var pendingRightSetPoints: Int
    public var closestToCenterPending: Bool
    public var finished: Bool
    public var sidesSwapped: Bool
    public var rules: ArcheryMatchRules
    public var archers: [String]?

    public var activeArcher: String? {
        guard !finished, !setCompletionPending, let archers,
              archers.count == rules.normalArrowsPerSet, archers.count >= 4 else { return nil }
        let count = archers.count / 2
        let side = currentShooterIsLeft ? 0 : 1
        let arrow = currentShooterIsLeft ? arrowsLeftThisSet : arrowsRightThisSet
        guard (0..<arrowsPerSet).contains(arrow) else { return nil }
        let name = archers[side * count + arrow % count]
        return name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : name
    }

    public init(
        leftName: String,
        rightName: String,
        leftArrowSum: Int = 0,
        rightArrowSum: Int = 0,
        leftSetPoints: Int = 0,
        rightSetPoints: Int = 0,
        currentSet: Int = 1,
        currentShooterIsLeft: Bool = true,
        openingShooterIsLeft: Bool = true,
        arrowsLeftThisSet: Int = 0,
        arrowsRightThisSet: Int = 0,
        arrowsPerSet: Int? = nil,
        pendingSetNumber: Int = 0,
        pendingSetWinnerIsLeft: Bool? = nil,
        pendingLeftSetPoints: Int = 0,
        pendingRightSetPoints: Int = 0,
        closestToCenterPending: Bool = false,
        finished: Bool = false,
        sidesSwapped: Bool = false,
        archers: [String]? = nil,
        rules: ArcheryMatchRules = .default
    ) {
        self.leftName = leftName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.rightName = rightName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.leftArrowSum = max(0, leftArrowSum)
        self.rightArrowSum = max(0, rightArrowSum)
        self.leftSetPoints = max(0, leftSetPoints)
        self.rightSetPoints = max(0, rightSetPoints)
        self.currentSet = max(1, currentSet)
        self.currentShooterIsLeft = currentShooterIsLeft
        self.openingShooterIsLeft = openingShooterIsLeft
        self.arrowsLeftThisSet = max(0, arrowsLeftThisSet)
        self.arrowsRightThisSet = max(0, arrowsRightThisSet)
        self.arrowsPerSet = max(1, arrowsPerSet ?? rules.normalArrowsPerSet)
        self.pendingSetNumber = max(0, pendingSetNumber)
        self.pendingSetWinnerIsLeft = pendingSetWinnerIsLeft
        self.pendingLeftSetPoints = max(0, pendingLeftSetPoints)
        self.pendingRightSetPoints = max(0, pendingRightSetPoints)
        self.closestToCenterPending = closestToCenterPending
        self.finished = finished
        self.sidesSwapped = sidesSwapped
        self.archers = archers
        self.rules = rules
    }

    public var isShootOffSet: Bool {
        arrowsPerSet == rules.shootOffArrowsPerSet
            && leftSetPoints == rules.setPointsToWin - 1
            && rightSetPoints == rules.setPointsToWin - 1
    }

    public var needsClosestToCenter: Bool {
        closestToCenterPending && !finished
    }

    public var setCompletionPending: Bool {
        pendingSetNumber > 0
    }

    public var winnerSide: MatchSide? {
        guard finished else { return nil }
        if leftSetPoints > rightSetPoints { return .left }
        if rightSetPoints > leftSetPoints { return .right }
        return nil
    }

    public var currentShooter: MatchSide {
        currentShooterIsLeft ? .left : .right
    }

    public func canAdjustArrowSum(side: MatchSide, delta: Int) -> Bool {
        guard delta != 0 else { return false }
        let current = side == .left ? leftArrowSum : rightArrowSum
        let maximum = max(0, arrowsPerSet * 10)
        let next = current + delta
        return next >= 0 && next <= maximum
    }

    public func canAdjustSetPoints(side: MatchSide, delta: Int) -> Bool {
        guard delta != 0 else { return false }
        let current = side == .left ? leftSetPoints : rightSetPoints
        let next = current + delta
        // Administrative edits must not settle a match without running the
        // normal set-completion flow, which also updates `finished` and emits
        // the corresponding completion events.
        guard next >= 0 && next < rules.setPointsToWin else { return false }
        // 决胜局（双方都到 regulationSets）会把每局箭数切到决胜箭数；若本局已射箭，
        // 切换会被 reducer 拒绝，这里提前拦住，避免编辑按钮可点但点了没反应。
        let tie = rules.setPointsToWin - 1
        let nextLeft = side == .left ? next : leftSetPoints
        let nextRight = side == .right ? next : rightSetPoints
        let required = nextLeft == tie && nextRight == tie
            ? rules.shootOffArrowsPerSet : rules.normalArrowsPerSet
        return required == arrowsPerSet || (arrowsLeftThisSet == 0 && arrowsRightThisSet == 0)
    }
}

public extension ArcheryMatchState {
    /// Converts snapshots written by the legacy reducer, which physically
    /// swapped team-owned fields when the screen sides were exchanged, into
    /// the stable-identity representation used by the current reducer.
    func normalizedFromLegacyPhysicalSideSwap() -> Self {
        guard sidesSwapped else { return self }
        var next = self
        swap(&next.leftName, &next.rightName)
        swap(&next.leftArrowSum, &next.rightArrowSum)
        swap(&next.leftSetPoints, &next.rightSetPoints)
        swap(&next.arrowsLeftThisSet, &next.arrowsRightThisSet)
        swap(&next.pendingLeftSetPoints, &next.pendingRightSetPoints)
        if let pending = next.pendingSetWinnerIsLeft {
            next.pendingSetWinnerIsLeft = !pending
        }
        next.currentShooterIsLeft.toggle()
        next.openingShooterIsLeft.toggle()
        return next
    }
}

public enum ArcheryMatchIntent: Codable, Equatable, Sendable {
    /// Record one arrow. `side` nil = current shooter; `value` nil = miss, while `0` is a zero-ring arrow.
    case recordArrow(side: MatchSide?, value: Int?)
    /// Apply pending set end. For CTC shootoff ties, pass the winner.
    case completeSet(closestToCenterWinner: MatchSide?)
    /// Continue a 5:5 shoot-off when both arrows miss or remain exactly equidistant.
    case repeatShootOff
    case adjustArrowSum(side: MatchSide, delta: Int)
    case adjustSetPoints(side: MatchSide, delta: Int)
    case setNames(left: String, right: String)
    case setOpeningShooter(isLeft: Bool)
    case selectShooter(isLeft: Bool)
    case exchangeSides
    case finish
    case reset
}

public enum ArcheryMatchEvent: Codable, Equatable, Sendable {
    case arrowScored(side: MatchSide, points: Int, leftArrowSum: Int, rightArrowSum: Int)
    case arrowMissed(side: MatchSide, leftArrowSum: Int, rightArrowSum: Int)
    case setReady(setNumber: Int, leftArrowSum: Int, rightArrowSum: Int, pendingLeftSetPoints: Int, pendingRightSetPoints: Int)
    case closestToCenterRequired(setNumber: Int, tiedArrowSum: Int)
    case shootOffRepeated(setNumber: Int)
    case setCompleted(setNumber: Int, winner: MatchSide?, leftSetPoints: Int, rightSetPoints: Int)
    case matchFinished(winner: MatchSide?)
    case arrowSumAdjusted(side: MatchSide, delta: Int)
    case setPointsAdjusted(side: MatchSide, delta: Int)
    case namesChanged
    case openingShooterChanged
    case shooterSelected
    case sidesExchanged
    case matchReset
}

public struct ArcheryMatchReducer: DomainReducer {
    public init() {}

    public func reduce(
        state: ArcheryMatchState,
        intent: ArcheryMatchIntent,
        at epochMilliseconds: Int64
    ) -> ReduceResult<ArcheryMatchState, ArcheryMatchEvent> {
        _ = epochMilliseconds
        if state.finished {
            switch intent {
            case .adjustArrowSum, .adjustSetPoints, .setNames, .reset:
                break
            default:
                return .rejected(state: state, reason: "Already finished")
            }
        }

        var next = state
        switch intent {
        case .recordArrow(let side, let value):
            return recordArrow(state: state, side: side, value: value)
        case .completeSet(let closestWinner):
            return completeSet(state: state, closestToCenterWinner: closestWinner)
        case .repeatShootOff:
            return repeatShootOff(state: state)
        case .adjustArrowSum(let side, let delta):
            guard state.canAdjustArrowSum(side: side, delta: delta) else {
                return .rejected(state: state, reason: "Arrow score overflow")
            }
            if side == .left {
                next.leftArrowSum = max(0, next.leftArrowSum + delta)
            } else {
                next.rightArrowSum = max(0, next.rightArrowSum + delta)
            }
            return .init(state: next, events: [.arrowSumAdjusted(side: side, delta: delta)])
        case .adjustSetPoints(let side, let delta):
            guard state.canAdjustSetPoints(side: side, delta: delta) else {
                return .rejected(state: state, reason: "Set score overflow")
            }
            if side == .left {
                next.leftSetPoints = max(0, next.leftSetPoints + delta)
            } else {
                next.rightSetPoints = max(0, next.rightSetPoints + delta)
            }
            let tie = next.rules.setPointsToWin - 1
            let limit = next.leftSetPoints == tie && next.rightSetPoints == tie
                ? next.rules.shootOffArrowsPerSet : next.rules.normalArrowsPerSet
            guard limit == state.arrowsPerSet || (state.arrowsLeftThisSet == 0 && state.arrowsRightThisSet == 0)
                else { return .rejected(state: state, reason: "Cannot switch arrow limits mid-set") }
            next.arrowsPerSet = limit
            next.pendingLeftSetPoints = next.leftSetPoints
            next.pendingRightSetPoints = next.rightSetPoints
            return .init(state: next, events: [.setPointsAdjusted(side: side, delta: delta)])
        case .setNames(let left, let right):
            next.leftName = left.trimmingCharacters(in: .whitespacesAndNewlines)
            next.rightName = right.trimmingCharacters(in: .whitespacesAndNewlines)
            if var players = next.archers, players.count == 4 || players.count == 6 {
                let count = players.count / 2
                for (side, name) in [next.leftName, next.rightName].enumerated() {
                    if name == (side == 0 ? state.leftName : state.rightName) { continue }
                    // 2V2/3V3 记分板上每侧只有一个队名输入框，用户可能只改队名（不含 "/"）。
                    // 仅当显式给出 "/" 多席位串时才按席位覆盖；缺省或留空的席位保留原队员，
                    // 避免单框改名把第 2/3 名队员清空（对齐安卓 ArcheryMatchEngine.rename）。
                    guard name.contains("/") else { continue }
                    let parts = name.components(separatedBy: "/")
                    for index in 0..<count {
                        let supplied = index < parts.count
                            ? parts[index].trimmingCharacters(in: .whitespaces) : ""
                        if !supplied.isEmpty {
                            players[side * count + index] = supplied
                        }
                    }
                }
                next.archers = players
            }
            return .init(state: next, events: [.namesChanged])
        case .setOpeningShooter(let isLeft):
            next.openingShooterIsLeft = isLeft
            if next.currentSet == 1 && next.arrowsLeftThisSet == 0 && next.arrowsRightThisSet == 0 {
                next.currentShooterIsLeft = isLeft
            }
            return .init(state: next, events: [.openingShooterChanged])
        case .selectShooter(let isLeft):
            guard !next.setCompletionPending else {
                return .rejected(state: state, reason: "Set completion pending")
            }
            next.currentShooterIsLeft = isLeft
            return .init(state: next, events: [.shooterSelected])
        case .exchangeSides:
            next.sidesSwapped.toggle()
            return .init(state: next, events: [.sidesExchanged])
        case .finish:
            next.finished = true
            clearPending(&next)
            return .init(state: next, events: [.matchFinished(winner: next.winnerSide)])
        case .reset:
            next = .init(
                leftName: state.leftName,
                rightName: state.rightName,
                currentShooterIsLeft: state.openingShooterIsLeft,
                openingShooterIsLeft: state.openingShooterIsLeft,
                archers: state.archers,
                rules: state.rules
            )
            return .init(state: next, events: [.matchReset])
        }
    }

    private func recordArrow(
        state: ArcheryMatchState,
        side: MatchSide?,
        value: Int?
    ) -> ReduceResult<ArcheryMatchState, ArcheryMatchEvent> {
        guard !state.setCompletionPending else {
            return .rejected(state: state, reason: "Set completion pending")
        }
        let shooter = side ?? state.currentShooter
        let arrowsUsed = shooter == .left ? state.arrowsLeftThisSet : state.arrowsRightThisSet
        guard arrowsUsed < state.arrowsPerSet else {
            return .rejected(state: state, reason: "Shooter has no arrows left in this set")
        }

        var next = state
        let points = Self.arrowPoints(value)
        if shooter == .left {
            next.leftArrowSum += points
            next.arrowsLeftThisSet += 1
        } else {
            next.rightArrowSum += points
            next.arrowsRightThisSet += 1
        }
        next.currentShooterIsLeft = shooter == .left ? false : true

        let arrowEvent: ArcheryMatchEvent = if value == nil {
            .arrowMissed(
                side: shooter,
                leftArrowSum: next.leftArrowSum,
                rightArrowSum: next.rightArrowSum
            )
        } else {
            .arrowScored(
                side: shooter,
                points: points,
                leftArrowSum: next.leftArrowSum,
                rightArrowSum: next.rightArrowSum
            )
        }
        var events: [ArcheryMatchEvent] = [arrowEvent]

        if next.arrowsLeftThisSet >= next.arrowsPerSet && next.arrowsRightThisSet >= next.arrowsPerSet {
            prepareSetEnd(&next, events: &events)
        }
        return .init(state: next, events: events)
    }

    private func prepareSetEnd(
        _ state: inout ArcheryMatchState,
        events: inout [ArcheryMatchEvent]
    ) {
        state.pendingSetNumber = state.currentSet
        let shootOff = state.isShootOffSet
        if state.leftArrowSum > state.rightArrowSum {
            state.pendingSetWinnerIsLeft = true
        } else if state.rightArrowSum > state.leftArrowSum {
            state.pendingSetWinnerIsLeft = false
        } else {
            state.pendingSetWinnerIsLeft = nil
        }

        if shootOff && state.pendingSetWinnerIsLeft == nil {
            state.closestToCenterPending = true
            state.pendingLeftSetPoints = state.leftSetPoints
            state.pendingRightSetPoints = state.rightSetPoints
            events.append(
                .closestToCenterRequired(setNumber: state.currentSet, tiedArrowSum: state.leftArrowSum)
            )
            return
        }

        applyPendingSetPoints(&state)
        events.append(
            .setReady(
                setNumber: state.currentSet,
                leftArrowSum: state.leftArrowSum,
                rightArrowSum: state.rightArrowSum,
                pendingLeftSetPoints: state.pendingLeftSetPoints,
                pendingRightSetPoints: state.pendingRightSetPoints
            )
        )
    }

    private func applyPendingSetPoints(_ state: inout ArcheryMatchState) {
        let winPoints = state.isShootOffSet ? state.rules.shootOffSetPointsWin : state.rules.setPointsWin
        var left = state.leftSetPoints
        var right = state.rightSetPoints
        if state.pendingSetWinnerIsLeft == true {
            left += winPoints
        } else if state.pendingSetWinnerIsLeft == false {
            right += winPoints
        } else {
            left += state.rules.setPointsTie
            right += state.rules.setPointsTie
        }
        state.pendingLeftSetPoints = left
        state.pendingRightSetPoints = right
        state.closestToCenterPending = false
    }

    private func completeSet(
        state: ArcheryMatchState,
        closestToCenterWinner: MatchSide?
    ) -> ReduceResult<ArcheryMatchState, ArcheryMatchEvent> {
        guard state.setCompletionPending else {
            return .rejected(state: state, reason: "No set completion pending")
        }

        var next = state
        if next.closestToCenterPending {
            guard let winner = closestToCenterWinner else {
                return .rejected(state: state, reason: "Closest-to-center winner required")
            }
            next.pendingSetWinnerIsLeft = winner == .left
            next.pendingLeftSetPoints = next.leftSetPoints + (winner == .left ? next.rules.shootOffSetPointsWin : 0)
            next.pendingRightSetPoints = next.rightSetPoints + (winner == .right ? next.rules.shootOffSetPointsWin : 0)
            next.closestToCenterPending = false
        }

        let setNumber = next.pendingSetNumber
        let winner: MatchSide? = {
            if next.pendingSetWinnerIsLeft == true { return .left }
            if next.pendingSetWinnerIsLeft == false { return .right }
            return nil
        }()

        next.leftSetPoints = next.pendingLeftSetPoints
        next.rightSetPoints = next.pendingRightSetPoints

        var events: [ArcheryMatchEvent] = [
            .setCompleted(
                setNumber: setNumber,
                winner: winner,
                leftSetPoints: next.leftSetPoints,
                rightSetPoints: next.rightSetPoints
            )
        ]

        if next.leftSetPoints >= next.rules.setPointsToWin || next.rightSetPoints >= next.rules.setPointsToWin {
            next.finished = true
            clearPending(&next)
            events.append(.matchFinished(winner: next.winnerSide))
            return .init(state: next, events: events)
        }

        next.currentSet += 1
        next.leftArrowSum = 0
        next.rightArrowSum = 0
        next.arrowsLeftThisSet = 0
        next.arrowsRightThisSet = 0
        next.arrowsPerSet = (next.leftSetPoints == next.rules.setPointsToWin - 1
            && next.rightSetPoints == next.rules.setPointsToWin - 1)
            ? next.rules.shootOffArrowsPerSet
            : next.rules.normalArrowsPerSet
        next.currentShooterIsLeft = ArcheryShooterRules.nextStartingIsLeft(
            leftSetPoints: next.leftSetPoints,
            rightSetPoints: next.rightSetPoints,
            openingIsLeft: next.openingShooterIsLeft
        )
        clearPending(&next)
        return .init(state: next, events: events)
    }

    private func repeatShootOff(
        state: ArcheryMatchState
    ) -> ReduceResult<ArcheryMatchState, ArcheryMatchEvent> {
        guard state.isShootOffSet, state.closestToCenterPending, state.setCompletionPending else {
            return .rejected(state: state, reason: "No tied shoot-off to repeat")
        }
        var next = state
        let setNumber = next.pendingSetNumber
        next.leftArrowSum = 0
        next.rightArrowSum = 0
        next.arrowsLeftThisSet = 0
        next.arrowsRightThisSet = 0
        next.arrowsPerSet = next.rules.shootOffArrowsPerSet
        next.currentShooterIsLeft = next.openingShooterIsLeft
        clearPending(&next)
        return .init(state: next, events: [.shootOffRepeated(setNumber: setNumber)])
    }

    private func clearPending(_ state: inout ArcheryMatchState) {
        state.pendingSetNumber = 0
        state.pendingSetWinnerIsLeft = nil
        state.pendingLeftSetPoints = state.leftSetPoints
        state.pendingRightSetPoints = state.rightSetPoints
        state.closestToCenterPending = false
    }

    public static func arrowPoints(_ value: Int?) -> Int {
        guard let value else { return 0 }
        return max(0, min(10, value))
    }
}
