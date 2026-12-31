import Foundation

public enum SnookerBall: Int, Codable, CaseIterable, Sendable {
    case red = 1, yellow, green, brown, blue, pink, black
}

public enum SnookerStage: String, Codable, Sendable {
    case red, color, yellow, green, brown, blue, pink, black, complete

    fileprivate var expectedBall: SnookerBall? {
        switch self {
        case .yellow: .yellow
        case .green: .green
        case .brown: .brown
        case .blue: .blue
        case .pink: .pink
        case .black: .black
        default: nil
        }
    }

    fileprivate var followingClearanceStage: Self {
        switch self {
        case .yellow: .green
        case .green: .brown
        case .brown: .blue
        case .blue: .pink
        case .pink: .black
        case .black: .complete
        default: self
        }
    }
}

public struct SnookerState: Codable, Equatable, Sendable {
    public var leftScore: Int
    public var rightScore: Int
    public var striker: MatchSide
    public var leftBreak: Int
    public var rightBreak: Int
    public var finished: Bool
    public var leftFrames: Int
    public var rightFrames: Int
    public var currentFrame: Int
    public var maxFrames: Int
    public var firstBreaker: MatchSide
    public private(set) var initialReds: Int
    public var redBallsRemaining: Int
    public var nextBallStage: SnookerStage
    public var frameCompletePending: Bool
    public var pendingFrameWinner: MatchSide?
    /// Presentation-only placement; all score fields remain identity keyed.
    public var sidesSwapped: Bool

    public var doubles: SnookerDoubles?

    private enum CodingKeys: String, CodingKey {
        case doubles
        case leftScore, rightScore, striker, leftBreak, rightBreak, finished
        case leftFrames, rightFrames, currentFrame, maxFrames, firstBreaker
        case initialReds, redBallsRemaining, nextBallStage, frameCompletePending, pendingFrameWinner, sidesSwapped
    }

    public init(
        leftScore: Int,
        rightScore: Int,
        striker: MatchSide,
        leftBreak: Int,
        rightBreak: Int,
        finished: Bool,
        leftFrames: Int,
        rightFrames: Int,
        currentFrame: Int,
        maxFrames: Int,
        firstBreaker: MatchSide,
        initialReds: Int = 15,
        redBallsRemaining: Int,
        nextBallStage: SnookerStage,
        frameCompletePending: Bool = false,
        pendingFrameWinner: MatchSide? = nil,
        sidesSwapped: Bool = false
    ) {
        self.leftScore = leftScore
        self.rightScore = rightScore
        self.striker = striker
        self.leftBreak = leftBreak
        self.rightBreak = rightBreak
        self.finished = finished
        self.leftFrames = leftFrames
        self.rightFrames = rightFrames
        self.currentFrame = currentFrame
        self.maxFrames = Self.normalizedMaxFrames(maxFrames)
        self.firstBreaker = firstBreaker
        self.initialReds = Self.normalizedInitialReds(initialReds)
        self.redBallsRemaining = min(self.initialReds, max(0, redBallsRemaining))
        self.nextBallStage = nextBallStage
        self.frameCompletePending = frameCompletePending
        self.pendingFrameWinner = pendingFrameWinner
        self.sidesSwapped = sidesSwapped
    }

    public func canPot(_ points: Int, special: String? = nil) -> Bool {
        guard !finished, !frameCompletePending, doubles?.choosingBlack != true, doubles?.choosingOpeners != true, let ball = SnookerBall(rawValue: points) else { return false }
        if special == "extraRed" {
            return nextBallStage == .color && ball == .red && redBallsRemaining > 0 && (leftBreak > 0 || rightBreak > 0)
        }
        if let special {
            guard special == "free", leftBreak == 0, rightBreak == 0,
                  nextBallStage != .black, nextBallStage != .color else { return false }
        }
        switch nextBallStage {
        case .red: return ball == .red && redBallsRemaining > 0
        case .color: return ball != .red
        default: return redBallsRemaining == 0 && nextBallStage.expectedBall == ball
        }
    }

    public func foulPoints(_ points: Int) -> Int {
        nextBallStage == .black ? 7 : min(7, max(4, points))
    }

    public static func normalizedMaxFrames(_ value: Int) -> Int {
        let bounded = min(99, max(1, value))
        return bounded.isMultiple(of: 2) ? min(99, bounded + 1) : bounded
    }

    public static func framesToWin(_ maxFrames: Int) -> Int { normalizedMaxFrames(maxFrames) / 2 + 1 }

    public static func normalizedInitialReds(_ count: Int?) -> Int {
        count == 6 ? 6 : count == 10 ? 10 : 15
    }

    public static func initial(striker: MatchSide = .left, maxFrames: Int = 1, initialReds: Int = 15) -> Self {
        .init(
            leftScore: 0, rightScore: 0, striker: striker,
            leftBreak: 0, rightBreak: 0, finished: false,
            leftFrames: 0, rightFrames: 0, currentFrame: 1,
            maxFrames: normalizedMaxFrames(maxFrames), firstBreaker: striker,
            initialReds: initialReds, redBallsRemaining: normalizedInitialReds(initialReds), nextBallStage: .red,
            frameCompletePending: false, pendingFrameWinner: nil
        )
    }

    /// Android 3.0/3.1 persists the result dialog between the automatic frame
    /// settlement and the explicit "next frame" confirmation. Older iOS
    /// snapshots do not contain these fields and resume as an ordinary frame.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        leftScore = try container.decode(Int.self, forKey: .leftScore)
        rightScore = try container.decode(Int.self, forKey: .rightScore)
        striker = try container.decode(MatchSide.self, forKey: .striker)
        leftBreak = try container.decode(Int.self, forKey: .leftBreak)
        rightBreak = try container.decode(Int.self, forKey: .rightBreak)
        finished = try container.decode(Bool.self, forKey: .finished)
        leftFrames = try container.decode(Int.self, forKey: .leftFrames)
        rightFrames = try container.decode(Int.self, forKey: .rightFrames)
        currentFrame = try container.decode(Int.self, forKey: .currentFrame)
        maxFrames = Self.normalizedMaxFrames(try container.decode(Int.self, forKey: .maxFrames))
        firstBreaker = try container.decode(MatchSide.self, forKey: .firstBreaker)
        initialReds = Self.normalizedInitialReds(try container.decodeIfPresent(Int.self, forKey: .initialReds))
        redBallsRemaining = min(initialReds, max(0, try container.decode(Int.self, forKey: .redBallsRemaining)))
        nextBallStage = try container.decode(SnookerStage.self, forKey: .nextBallStage)
        frameCompletePending = try container.decodeIfPresent(Bool.self, forKey: .frameCompletePending) ?? false
        pendingFrameWinner = try container.decodeIfPresent(MatchSide.self, forKey: .pendingFrameWinner)
        if !frameCompletePending { pendingFrameWinner = nil }
        doubles = try container.decodeIfPresent(SnookerDoubles.self, forKey: .doubles)
        if doubles?.valid == false {
            throw DecodingError.dataCorruptedError(forKey: .doubles, in: container, debugDescription: "Invalid doubles seats")
        }
        sidesSwapped = try container.decodeIfPresent(Bool.self, forKey: .sidesSwapped) ?? false
    }
}

public enum SnookerIntent: Codable, Equatable, Sendable {
    case doubles(SnookerDoublesCommand)
    case confirmStriker(MatchSide)
    case potBallAsSide(side: MatchSide, points: Int, special: String? = nil)
    case foulFromSide(side: MatchSide, pointsToOpponent: Int, switchTurn: Bool, redsPocketed: Int? = nil)
    case missFromPanel(MatchSide)
    case handoverFromPanel(MatchSide)
    case potBall(points: Int)
    case foul(pointsToOpponent: Int, switchTurn: Bool, redsPocketed: Int? = nil)
    case miss
    case handover
    case settleFrame(winner: MatchSide)
    case confirmNextFrame
    case exchangeSides
    case finishMatch
    case reset
    case adminCorrect(left: Int, right: Int, striker: MatchSide)
}

public enum SnookerEvent: Codable, Equatable, Sendable {
    case potted(Int)
    case foul(Int)
    case turnChanged(MatchSide)
    case frameSettled(winner: MatchSide, frame: Int)
    case nextFrameStarted(Int)
    case sidesExchanged
    case matchFinished
    case reset
    case adminCorrected
}

public struct SnookerReducer: DomainReducer {
    public init() {}

    public func reduce(state: SnookerState, intent: SnookerIntent, at epochMilliseconds: Int64) -> ReduceResult<SnookerState, SnookerEvent> {
        if state.finished {
            switch intent {
            case .adminCorrect, .reset:
                break
            default:
                return .rejected(state: state, reason: "Already finished")
            }
        }
        if state.frameCompletePending {
            switch intent {
            // 局末弹层同时提供「下一局」与「结束比赛」：frameCompletePending 只是
            // 局末确认挂起，胜局计数已在结算时写入，finishMatch 必须可受理，
            // 否则单机与联动的「结束比赛→确认」都会被这里静默拒绝。
            case .confirmNextFrame, .finishMatch, .adminCorrect, .reset:
                break
            default:
                return .rejected(state: state, reason: "Frame pending confirmation")
            }
        }
        if state.doubles?.choosingBlack == true || state.doubles?.choosingOpeners == true {
            switch intent {
            case .doubles(.chooseBlack), .doubles(.chooseOpeners), .finishMatch, .reset: break
            default: return .rejected(state: state, reason: "Select first player")
            }
        }
        switch intent {
        case .doubles(let command):
            guard var pair = state.doubles else { return .rejected(state: state, reason: "Singles") }
            var next = state
            switch command {
            case .chooseBlack(let seat), .correct(let seat):
                let drawing = command == .chooseBlack(seat)
                guard (0..<4).contains(seat), drawing == pair.choosingBlack, !pair.choosingOpeners else {
                    return .rejected(state: state, reason: "Invalid selection")
                }
                pair.select(seat)
                next.striker = seat < 2 ? .left : .right
                if next.striker != state.striker { next.leftBreak = 0; next.rightBreak = 0 }
            case .chooseOpeners(let left, let right):
                guard pair.choosingOpeners else { return .rejected(state: state, reason: "Frame already open") }
                pair.open(leftSecond: left, rightSecond: right)
            case .rename(let names):
                let trimmed = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                guard trimmed.count == 4, !trimmed.contains("") else {
                    return .rejected(state: state, reason: "Invalid doubles names")
                }
                pair.names = trimmed
            case .rerack:
                next = freshFrame(from: state, frame: state.currentFrame)
                next.striker = pair.frameBreaker
                pair.newFrame(breaker: next.striker, rerack: true)
            case .foul(let points, let reds, let transfer, let restore, let wrong):
                guard !restore || (!transfer && state.nextBallStage != .black) else {
                    return .rejected(state: state, reason: "Invalid replay")
                }
                return foul(state: state, fouler: state.striker, points: points, switchTurn: transfer,
                            reds: reds, restore: restore, wrongOrder: wrong)
            }
            next.doubles = pair
            return .init(state: next, events: [.adminCorrected])
        case .confirmStriker(let side):
            var next = state
            next.striker = side
            next.leftBreak = 0
            next.rightBreak = 0
            return .init(state: next, events: [.turnChanged(side)])
        case .potBallAsSide(let side, let points, let special):
            return pot(state: state, side: side, points: points, special: special)
        case .potBall(let points):
            return pot(state: state, side: state.striker, points: points)
        case .foulFromSide(let side, let points, let switchTurn, let reds):
            return foul(state: state, fouler: side, points: points, switchTurn: switchTurn, reds: reds ?? 0)
        case .foul(let points, let switchTurn, let reds):
            return foul(state: state, fouler: state.striker, points: points, switchTurn: switchTurn, reds: reds ?? 0)
        case .missFromPanel(let side), .handoverFromPanel(let side):
            return changeTurn(state: state, to: side.opposite)
        case .miss, .handover:
            return changeTurn(state: state, to: state.striker.opposite)
        case .settleFrame(let winner):
            return settle(state: state, winner: winner)
        case .confirmNextFrame:
            guard state.frameCompletePending else {
                return .rejected(state: state, reason: "No pending frame")
            }
            let nextFrame = state.currentFrame + 1
            let next = freshFrame(from: state, frame: nextFrame)
            return .init(state: next, events: [.nextFrameStarted(nextFrame)])
        case .exchangeSides:
            var next = state
            next.sidesSwapped.toggle()
            return .init(state: next, events: [.sidesExchanged])
        case .finishMatch:
            var next = state
            next.finished = true
            next.frameCompletePending = false
            next.pendingFrameWinner = nil
            next.leftBreak = 0
            next.rightBreak = 0
            return .init(state: next, events: [.matchFinished])
        case .reset:
            var next = SnookerState.initial(striker: state.firstBreaker, maxFrames: state.maxFrames, initialReds: state.initialReds)
            next.doubles = state.doubles?.restarting(breaker: state.firstBreaker)
            return .init(state: next, events: [.reset])
        case .adminCorrect(let left, let right, let striker):
            var next = state
            next.leftScore = max(0, left)
            next.rightScore = max(0, right)
            next.striker = striker
            next.leftFrames = max(0, next.leftFrames)
            next.rightFrames = max(0, next.rightFrames)
            next.currentFrame = max(1, next.currentFrame)
            next.redBallsRemaining = min(state.initialReds, max(0, next.redBallsRemaining))
            next.maxFrames = SnookerState.normalizedMaxFrames(next.maxFrames)
            if next.redBallsRemaining > 0, next.nextBallStage != .red, next.nextBallStage != .color {
                next.nextBallStage = .red
            } else if next.redBallsRemaining == 0, next.nextBallStage == .red {
                next.nextBallStage = .color
            }
            return .init(state: next, events: [.adminCorrected])
        }
    }

    private func pot(state: SnookerState, side: MatchSide, points: Int, special: String? = nil) -> ReduceResult<SnookerState, SnookerEvent> {
        guard state.doubles == nil || side == state.striker, state.canPot(points, special: special), special == nil || side == state.striker,
              let ball = SnookerBall(rawValue: points) else {
            return .rejected(state: state, reason: "Unexpected snooker ball")
        }
        var next = state
        next.striker = side
        if side == .left {
            next.leftScore += points
            next.leftBreak += points
            next.rightBreak = 0
        } else {
            next.rightScore += points
            next.rightBreak += points
            next.leftBreak = 0
        }
        if special == "free" {
            // A substituted colour is re-spotted, the actual ball on remains.
            if ball == .red { next.nextBallStage = .color }
        } else {
            advanceBallFlow(&next, ball: ball)
        }
        next.doubles?.pot(side: side, points: points, extra: special == "extraRed",
                          teamBreak: side == .left ? next.leftBreak : next.rightBreak)
        let autoSettled = autoSettleFrameIfComplete(next)
        return .init(state: autoSettled.state, events: [.potted(points)] + autoSettled.events)
    }

    private func foul(state: SnookerState, fouler: MatchSide, points: Int, switchTurn: Bool, reds: Int, restore: Bool = false, wrongOrder: Bool = false) -> ReduceResult<SnookerState, SnookerEvent> {
        guard state.doubles == nil || fouler == state.striker, reds >= 0, reds <= state.redBallsRemaining else {
            return .rejected(state: state, reason: "Invalid number of reds pocketed")
        }
        let gift = state.foulPoints(points)
        var next = state
        let opponent = fouler.opposite
        if opponent == .left { next.leftScore += gift } else { next.rightScore += gift }
        next.leftBreak = 0
        next.rightBreak = 0
        next.doubles?.endVisit(side: fouler, replay: !switchTurn, wrongOrder: wrongOrder)
        if !restore { next.redBallsRemaining -= reds }
        next.striker = switchTurn ? opponent : fouler
        if !restore { normalizeStageAfterMiss(&next) }
        var events: [SnookerEvent] = [.foul(gift)]
        if next.striker != state.striker { events.append(.turnChanged(next.striker)) }
        if state.nextBallStage == .black {
            next.nextBallStage = .complete
            let settled = autoSettleFrameIfComplete(next)
            return .init(state: settled.state, events: events + settled.events)
        }
        return .init(state: next, events: events)
    }

    private func changeTurn(state: SnookerState, to side: MatchSide) -> ReduceResult<SnookerState, SnookerEvent> {
        var next = state
        next.striker = side
        next.doubles?.endVisit(side: state.striker)
        next.leftBreak = 0
        next.rightBreak = 0
        normalizeStageAfterMiss(&next)
        return .init(state: next, events: [.turnChanged(side)])
    }

    private func settle(state: SnookerState, winner: MatchSide) -> ReduceResult<SnookerState, SnookerEvent> {
        var next = state
        if winner == .left { next.leftFrames += 1 } else { next.rightFrames += 1 }
        let frame = state.currentFrame
        let matchFinished = next.leftFrames >= SnookerState.framesToWin(next.maxFrames) || next.rightFrames >= SnookerState.framesToWin(next.maxFrames)
        var events: [SnookerEvent] = [.frameSettled(winner: winner, frame: frame)]
        if matchFinished || next.maxFrames == 1 {
            next.finished = true
            next.leftBreak = 0
            next.rightBreak = 0
            events.append(.matchFinished)
        } else if next.doubles != nil {
            // 对齐鸿蒙 98943f12：斯诺克双打手动结算同样走两步局间流程（先成绩页，点「下一局」后再选双方首位），
            // 单打保持手动结算直接进入下一局。
            next.leftBreak = 0
            next.rightBreak = 0
            next.frameCompletePending = true
            next.pendingFrameWinner = winner
        } else {
            next.pendingFrameWinner = winner
            next = freshFrame(from: next, frame: frame + 1)
        }
        return .init(state: next, events: events)
    }

    /// Android 3.0/3.1 settles a completed clearance immediately. A tied last
    /// black is re-spotted; a non-terminal multi-frame match keeps the final
    /// score visible until the user confirms the next frame.
    private func autoSettleFrameIfComplete(_ state: SnookerState) -> ReduceResult<SnookerState, SnookerEvent> {
        guard state.nextBallStage == .complete else { return .init(state: state) }
        if state.leftScore == state.rightScore {
            var next = state
            next.nextBallStage = .black
            next.doubles?.choosingBlack = true
            next.leftBreak = 0
            next.rightBreak = 0
            return .init(state: next)
        }

        let winner: MatchSide = state.leftScore > state.rightScore ? .left : .right
        let nextLeftFrames = state.leftFrames + (winner == .left ? 1 : 0)
        let nextRightFrames = state.rightFrames + (winner == .right ? 1 : 0)
        let matchFinished = nextLeftFrames >= SnookerState.framesToWin(state.maxFrames)
            || nextRightFrames >= SnookerState.framesToWin(state.maxFrames)
        if state.maxFrames <= 1 || matchFinished {
            return settle(state: state, winner: winner)
        }

        var next = state
        next.leftFrames = nextLeftFrames
        next.rightFrames = nextRightFrames
        next.leftBreak = 0
        next.rightBreak = 0
        next.frameCompletePending = true
        next.pendingFrameWinner = winner
        return .init(
            state: next,
            events: [.frameSettled(winner: winner, frame: state.currentFrame)]
        )
    }

    private func freshFrame(from state: SnookerState, frame: Int) -> SnookerState {
        var next = state
        next.leftScore = 0
        next.rightScore = 0
        next.leftBreak = 0
        next.rightBreak = 0
        next.currentFrame = frame
        next.striker = state.firstBreaker == .left ? (frame.isMultiple(of: 2) ? .right : .left) : (frame.isMultiple(of: 2) ? .left : .right)
        if state.doubles?.winnerBreaks == true, let winner = state.pendingFrameWinner { next.striker = winner }
        next.doubles?.newFrame(breaker: next.striker)
        next.redBallsRemaining = state.initialReds
        next.nextBallStage = .red
        next.frameCompletePending = false
        next.pendingFrameWinner = nil
        return next
    }

    private func advanceBallFlow(_ state: inout SnookerState, ball: SnookerBall) {
        if ball == .red {
            if state.redBallsRemaining > 0 {
                state.redBallsRemaining -= 1
                state.nextBallStage = .color
            }
        } else if state.nextBallStage == .color {
            state.nextBallStage = state.redBallsRemaining > 0 ? .red : .yellow
        } else if state.nextBallStage.expectedBall == ball {
            state.nextBallStage = state.nextBallStage.followingClearanceStage
        }
    }

    private func normalizeStageAfterMiss(_ state: inout SnookerState) {
        if state.redBallsRemaining > 0 {
            state.nextBallStage = .red
        } else if state.nextBallStage == .red || state.nextBallStage == .color {
            state.nextBallStage = .yellow
        }
    }
}
