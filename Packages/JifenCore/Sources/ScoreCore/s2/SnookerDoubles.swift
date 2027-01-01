import Foundation

public enum SnookerDoublesCommand: Codable, Equatable, Sendable {
    case chooseBlack(Int)
    case chooseOpeners(leftSecond: Bool, rightSecond: Bool)
    case correct(Int)
    case rename([String])
    case rerack
    case foul(points: Int, reds: Int, switchTurn: Bool, originalPosition: Bool, wrongOrder: Bool)
}

/// Seats 0/1 belong to the left team, 2/3 to the right. Each team keeps
/// its own cursor so a scoring stroke never advances the opposing team.
public struct SnookerDoubles: Codable, Equatable, Sendable {
    public internal(set) var names: [String]
    public let byShot: Bool
    public let winnerBreaks: Bool
    public private(set) var frameBreaker: MatchSide
    public private(set) var first: [Int]
    public private(set) var next: [Int]
    public private(set) var lastShooter: Int?
    public private(set) var personalPoints = [0, 0, 0, 0]
    public private(set) var highestBreak = [0, 0, 0, 0]
    // Optional so a pre-statistics snapshot can still be resumed.
    public private(set) var teamHighBreaks: [Int]? = [0, 0]
    private var priorTeamHighBreaks: [Int]? = [0, 0]
    // 上面三项是整场累计（记录落盘用）；单局结算卡展示本局统计，按局清零。
    private var framePointsStore: [Int]?
    private var frameHighestBreakStore: [Int]?
    private var frameTeamHighBreaksStore: [Int]?
    private var priorFramePointsStore: [Int]?
    private var priorFrameHighestBreakStore: [Int]?
    private var priorFrameTeamHighBreaksStore: [Int]?
    public var framePoints: [Int] { framePointsStore ?? [0, 0, 0, 0] }
    public var frameHighestBreak: [Int] { frameHighestBreakStore ?? [0, 0, 0, 0] }
    public var frameTeamHighBreaks: [Int] { frameTeamHighBreaksStore ?? [0, 0] }
    private var openingSeats: [Int]?
    private var priorPoints = [0, 0, 0, 0]
    private var priorHighest = [0, 0, 0, 0]
    public internal(set) var choosingBlack = false
    public internal(set) var choosingOpeners = false

    public init?(names: [String], breaker: MatchSide, byShot: Bool = false, winnerBreaks: Bool = false,
                 leftSecond: Bool = false, rightSecond: Bool = false) {
        guard names.count == 4 else { return nil }
        self.names = names
        self.byShot = byShot
        self.winnerBreaks = winnerBreaks
        frameBreaker = breaker
        first = [leftSecond ? 1 : 0, rightSecond ? 3 : 2]
        next = first
        openingSeats = first
    }

    var valid: Bool {
        names.count == 4 && [personalPoints, highestBreak, priorPoints, priorHighest].allSatisfy { $0.count == 4 }
            && [teamHighBreaks, priorTeamHighBreaks].compactMap { $0 }.allSatisfy { $0.count == 2 }
            && [framePointsStore, frameHighestBreakStore, priorFramePointsStore, priorFrameHighestBreakStore]
                .compactMap { $0 }.allSatisfy { $0.count == 4 }
            && [frameTeamHighBreaksStore, priorFrameTeamHighBreaksStore]
                .compactMap { $0 }.allSatisfy { $0.count == 2 }
            && [first, next, initialSeats].allSatisfy { $0.count == 2 && (0...1).contains($0[0]) && (2...3).contains($0[1]) }
            && (lastShooter.map { (0..<4).contains($0) } ?? true)
    }

    public func seat(_ side: MatchSide) -> Int { next[side == .left ? 0 : 1] }
    public var initialSeats: [Int] { openingSeats ?? first }

    public func restarting(breaker: MatchSide) -> Self? {
        .init(names: names, breaker: breaker, byShot: byShot, winnerBreaks: winnerBreaks,
              leftSecond: initialSeats[0] == 1, rightSecond: initialSeats[1] == 3)
    }

    mutating func newFrame(breaker: MatchSide, rerack: Bool = false) {
        if rerack {
            personalPoints = priorPoints
            highestBreak = priorHighest
            teamHighBreaks = priorTeamHighBreaks
            // 重开本局（rerack）只回滚整场累计统计，本局统计必须归零，不能把上一局单局统计倒灌回新局。
            framePointsStore = [0, 0, 0, 0]
            frameHighestBreakStore = [0, 0, 0, 0]
            frameTeamHighBreaksStore = [0, 0]
        } else {
            priorPoints = personalPoints
            priorHighest = highestBreak
            priorTeamHighBreaks = teamHighBreaks
            priorFramePointsStore = framePoints
            priorFrameHighestBreakStore = frameHighestBreak
            priorFrameTeamHighBreaksStore = frameTeamHighBreaks
            framePointsStore = [0, 0, 0, 0]
            frameHighestBreakStore = [0, 0, 0, 0]
            frameTeamHighBreaksStore = [0, 0]
        }
        frameBreaker = breaker
        next = first
        lastShooter = nil
        choosingBlack = false
        choosingOpeners = !rerack
    }

    mutating func open(leftSecond: Bool, rightSecond: Bool) {
        first = [leftSecond ? 1 : 0, rightSecond ? 3 : 2]
        next = first
        choosingOpeners = false
    }

    mutating func select(_ seat: Int) {
        next[seat / 2] = seat
        if choosingBlack && !byShot {
            // Rotate the original four-player order to the selected seat.
            let leadingTeam = frameBreaker == .left ? 0 : 1
            let partnerOffset = seat ^ first[seat / 2]
            let other = 1 - seat / 2
            next[other] = first[other] ^ partnerOffset ^ (seat / 2 == leadingTeam ? 0 : 1)
        }
        choosingBlack = false
    }

    mutating func pot(side: MatchSide, points: Int, extra: Bool, teamBreak: Int) {
        let actor = extra ? (lastShooter ?? seat(side)) : seat(side)
        personalPoints[actor] += points
        let team = actor / 2
        if let previous = teamHighBreaks?[team], teamBreak > previous {
            teamHighBreaks?[team] = teamBreak
        }
        if !byShot { highestBreak[actor] = max(highestBreak[actor], teamBreak) }
        var currentFramePoints = framePoints
        currentFramePoints[actor] += points
        framePointsStore = currentFramePoints
        var currentFrameTeamHigh = frameTeamHighBreaks
        if teamBreak > currentFrameTeamHigh[team] { currentFrameTeamHigh[team] = teamBreak }
        frameTeamHighBreaksStore = currentFrameTeamHigh
        if !byShot {
            var currentFrameHighest = frameHighestBreak
            currentFrameHighest[actor] = max(currentFrameHighest[actor], teamBreak)
            frameHighestBreakStore = currentFrameHighest
        }
        if byShot && !extra { next[actor / 2] = actor ^ 1 }
        lastShooter = actor
    }

    mutating func endVisit(side: MatchSide, replay: Bool = false, wrongOrder: Bool = false) {
        let actor = seat(side) ^ (wrongOrder ? 1 : 0)
        lastShooter = actor
        // A partner playing out of turn forfeits the scheduled player's
        // opportunity. With a replay, the actual offender stays at the table.
        next[actor / 2] = (replay || wrongOrder) ? actor : actor ^ 1
    }
}
