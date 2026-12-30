import Foundation

/// 三人台球（车轮战与三人黑八）规则与对局模型，对齐鸿蒙
/// `entry/src/main/ets/scoreboard/threePool/{ThreeEightRules,BilliardsRotation,ThreeEightMatch}.ts`。
/// 座位下标 0..2 整场保持不变；本文件不依赖平台模块。

public enum ThreePoolError: Error, Equatable {
    case missingShooter
    case inconsistentRack
    case inconsistentFiveBallShot
    case inconsistentFiveBallScore
    case missingSuit
    case inconsistentGroup
    case invalidDraw
    case missingBreaker
    case invalidRestore
}

// MARK: - Rules

public struct BilliardsRotationRules: Codable, Equatable, Hashable, Sendable {
    public var winnerStays: Bool
    public var entrantBreaks: Bool

    public init(winnerStays: Bool = true, entrantBreaks: Bool = true) {
        self.winnerStays = winnerStays
        self.entrantBreaks = entrantBreaks
    }

    public static let standard = BilliardsRotationRules()

    private enum CodingKeys: String, CodingKey {
        case winnerStays, entrantBreaks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            winnerStays: try container.decodeIfPresent(Bool.self, forKey: .winnerStays) ?? true,
            entrantBreaks: try container.decodeIfPresent(Bool.self, forKey: .entrantBreaks) ?? true
        )
    }
}

public struct ThreeEightRules: Codable, Equatable, Hashable, Sendable {
    public static let maxClearancePoints = 99

    public var five: Bool
    public var randomGroups: Bool
    public var assignBySeat: Bool
    public var playForSecond: Bool
    public var firstPoints: Int
    public var returnBall: Bool
    public var deductMiss: Bool
    public var runOutPoints: Int
    public var nextRunOutPoints: Int
    public var winnerBreaks: Bool

    public init(
        five: Bool = true,
        randomGroups: Bool = true,
        assignBySeat: Bool = false,
        playForSecond: Bool = false,
        firstPoints: Int = 2,
        returnBall: Bool = false,
        deductMiss: Bool = false,
        runOutPoints: Int = 5,
        nextRunOutPoints: Int = 3,
        winnerBreaks: Bool = true
    ) {
        self.five = five
        self.randomGroups = randomGroups
        self.assignBySeat = assignBySeat
        self.playForSecond = playForSecond
        self.firstPoints = firstPoints
        self.returnBall = returnBall
        self.deductMiss = deductMiss
        self.runOutPoints = runOutPoints
        self.nextRunOutPoints = nextRunOutPoints
        self.winnerBreaks = winnerBreaks
    }

    public static let standard = ThreeEightRules()

    private enum CodingKeys: String, CodingKey {
        case five, randomGroups, assignBySeat, playForSecond, firstPoints
        case returnBall, deductMiss, runOutPoints, nextRunOutPoints, winnerBreaks
    }

    /// 字段缺失或类型不对时回退默认值，与鸿蒙 `normalizeThreeEightRules` 同口径：
    /// 旧记录缺少 `randomGroups` 时视为非随机。
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let five = try container.decodeIfPresent(Bool.self, forKey: .five) ?? true
        let randomGroups = try container.decodeIfPresent(Bool.self, forKey: .randomGroups) ?? false
        let assignBySeat = randomGroups ? false
            : (try container.decodeIfPresent(Bool.self, forKey: .assignBySeat) ?? false)
        let playForSecond = try container.decodeIfPresent(Bool.self, forKey: .playForSecond) ?? false
        let returnBall = try container.decodeIfPresent(Bool.self, forKey: .returnBall) ?? false
        let deductMiss = try container.decodeIfPresent(Bool.self, forKey: .deductMiss) ?? false
        let winnerBreaks = try container.decodeIfPresent(Bool.self, forKey: .winnerBreaks) ?? true
        let runOut = Self.readPoints(try container.decodeIfPresent(Int.self, forKey: .runOutPoints), fallback: 5)
        let nextRunOut = Self.readPoints(try container.decodeIfPresent(Int.self, forKey: .nextRunOutPoints), fallback: 3)
        let firstPoints = try container.decodeIfPresent(Int.self, forKey: .firstPoints)
        self.init(
            five: five,
            randomGroups: randomGroups,
            assignBySeat: assignBySeat,
            playForSecond: playForSecond,
            firstPoints: (firstPoints == 2 || firstPoints == 3) ? firstPoints! : 2,
            returnBall: returnBall,
            deductMiss: deductMiss,
            runOutPoints: runOut,
            nextRunOutPoints: nextRunOut,
            winnerBreaks: winnerBreaks
        )
    }

    private static func readPoints(_ value: Int?, fallback: Int) -> Int {
        guard let value, value >= 0, value <= maxClearancePoints else { return fallback }
        return value
    }

    public var isRanked: Bool { five && playForSecond }
}

public enum ThreeShot: String, Codable, Equatable, Sendable, CaseIterable {
    case solids = "SOLIDS"
    case stripes = "STRIPES"
    case pot = "POT"
    case miss = "MISS"
    case foul = "FOUL"
    case priorityEight = "PRIORITY_EIGHT"
    case rotationEight = "ROTATION_EIGHT"
    case transfer = "TRANSFER"

    public var isPlay: Bool {
        self != .solids && self != .stripes && self != .transfer
    }
}

public struct ThreeFoulOptions: Equatable, Sendable {
    public var deduct: Int
    /// 普通犯规不传，传入时为自由球接手人选定的花色。
    public var freeSuit: Int?

    public init(deduct: Bool, freeSuit: Int? = nil) {
        self.init(deduct: deduct ? 1 : 0, freeSuit: freeSuit)
    }

    public init(deduct: Int, freeSuit: Int? = nil) {
        self.deduct = deduct
        self.freeSuit = freeSuit
    }
}

// MARK: - Seats / helpers

public enum ThreeSeats {
    public static let all: [Int] = [0, 1, 2]
    private static let teams: [String] = ["TEAM1", "TEAM2", "TEAM3"]

    public static func isSeat(_ value: Int?) -> Bool {
        guard let value else { return false }
        return value >= 0 && value <= 2
    }

    public static func teamType(for seat: Int) -> String {
        teams[seat]
    }

    public static func seat(fromTeamType team: String?) -> Int? {
        guard let team else { return nil }
        return teams.firstIndex(of: team)
    }

    public static func seatOrder(first: Int) -> [Int] {
        (0..<3).map { (first + $0) % 3 }
    }

    public static func topSeats(_ values: [Int]) -> [Int] {
        guard let max = values.max() else { return [] }
        return values.indices.filter { values[$0] == max }
    }
}

// MARK: - Action wire type

/// 与鸿蒙 `ScoreAction` 对齐的流水行。iOS 端存入记录扩展字段与状态快照。
public struct ThreeAction: Codable, Equatable, Sendable {
    public var timestamp: Int64
    public var actionType: String
    public var team: String?
    public var scoreChange: Int?
    public var losers: [String]?
    public var rotationBreaker: String?
    public var rotationRematch: Bool?
    public var rotationRematchBreaker: String?
    public var roundNumber: Int?
    public var team1Score: Int
    public var team2Score: Int
    public var team3Score: Int
    public var threeBall: Int?
    public var threeBalls: [Int]?
    public var threeShot: ThreeShot?
    public var threeGroup: Int?
    public var threeSuit: Int?
    public var threeFreeSuit: Int?
    public var threeClearanceKind: String?

    public init(
        timestamp: Int64,
        actionType: String,
        team: String? = nil,
        scoreChange: Int? = nil,
        losers: [String]? = nil,
        rotationBreaker: String? = nil,
        rotationRematch: Bool? = nil,
        rotationRematchBreaker: String? = nil,
        roundNumber: Int? = nil,
        team1Score: Int,
        team2Score: Int,
        team3Score: Int,
        threeBall: Int? = nil,
        threeBalls: [Int]? = nil,
        threeShot: ThreeShot? = nil,
        threeGroup: Int? = nil,
        threeSuit: Int? = nil,
        threeFreeSuit: Int? = nil,
        threeClearanceKind: String? = nil
    ) {
        self.timestamp = timestamp
        self.actionType = actionType
        self.team = team
        self.scoreChange = scoreChange
        self.losers = losers
        self.rotationBreaker = rotationBreaker
        self.rotationRematch = rotationRematch
        self.rotationRematchBreaker = rotationRematchBreaker
        self.roundNumber = roundNumber
        self.team1Score = team1Score
        self.team2Score = team2Score
        self.team3Score = team3Score
        self.threeBall = threeBall
        self.threeBalls = threeBalls
        self.threeShot = threeShot
        self.threeGroup = threeGroup
        self.threeSuit = threeSuit
        self.threeFreeSuit = threeFreeSuit
        self.threeClearanceKind = threeClearanceKind
    }

    public var rackValues: [Int] {
        [team1Score, team2Score, team3Score]
    }
}

// MARK: - Rotation match (车轮战)

public struct RotationLineup: Codable, Equatable, Hashable, Sendable {
    /// 轮休座位
    public var bench: Int
    /// 开球座位
    public var breaker: Int

    public init(bench: Int = 2, breaker: Int = 0) {
        self.bench = bench
        self.breaker = breaker
    }

    public var active: [Int] {
        ThreeSeats.all.filter { $0 != bench }
    }
}

public struct RotationRack: Codable, Equatable, Sendable {
    public var number: Int
    public var at: Int64
    public var lineup: RotationLineup
    public var winner: Int
    public var loser: Int
    public var scores: [Int]
    /// 原班续局保持轮休席，旧流水没有指定开球人时沿用负方开球。
    public var rematch: Bool
    public var rematchBreaker: Int?

    public init(number: Int, at: Int64, lineup: RotationLineup, winner: Int, loser: Int, scores: [Int], rematch: Bool = false, rematchBreaker: Int? = nil) {
        self.number = number
        self.at = at
        self.lineup = lineup
        self.winner = winner
        self.loser = loser
        self.scores = scores
        self.rematch = rematch
        self.rematchBreaker = rematch && (rematchBreaker == winner || rematchBreaker == loser) ? rematchBreaker : nil
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            number: try container.decode(Int.self, forKey: .number),
            at: try container.decode(Int64.self, forKey: .at),
            lineup: try container.decode(RotationLineup.self, forKey: .lineup),
            winner: try container.decode(Int.self, forKey: .winner),
            loser: try container.decode(Int.self, forKey: .loser),
            scores: try container.decode([Int].self, forKey: .scores),
            rematch: try container.decodeIfPresent(Bool.self, forKey: .rematch) ?? false,
            rematchBreaker: try container.decodeIfPresent(Int.self, forKey: .rematchBreaker)
        )
    }

    public func next(rules: BilliardsRotationRules) -> RotationLineup {
        if rematch { return RotationLineup(bench: lineup.bench, breaker: rematchBreaker ?? loser) }
        let stay = rules.winnerStays ? winner : loser
        let bench = rules.winnerStays ? loser : winner
        let breaker = rules.entrantBreaks ? lineup.bench : stay
        return RotationLineup(bench: bench, breaker: breaker)
    }
}

public struct RotationStats: Equatable, Sendable {
    public var wins: Int
    public var losses: Int
    public var streak: Int
    public var best: Int

    public init(wins: Int = 0, losses: Int = 0, streak: Int = 0, best: Int = 0) {
        self.wins = wins
        self.losses = losses
        self.streak = streak
        self.best = best
    }
}

public struct RotationMatch: Codable, Equatable, Sendable {
    public var id: String
    public var start: Int64
    public var names: [String]
    public var rules: BilliardsRotationRules
    public var racks: [RotationRack]
    /// 局末待确认（尚未进入下一局）
    public var between: Bool
    public var end: Int64?

    public init(
        id: String,
        start: Int64,
        names: [String],
        rules: BilliardsRotationRules = .standard,
        racks: [RotationRack] = [],
        between: Bool = false,
        end: Int64? = nil
    ) {
        self.id = id
        self.start = start
        self.names = Array(names.prefix(3))
        self.rules = rules
        self.racks = racks
        self.between = between
        self.end = end
    }

    public var isEmpty: Bool { racks.isEmpty }

    public func nextLineup() -> RotationLineup {
        racks.last?.next(rules: rules) ?? RotationLineup()
    }

    /// 当前生效对阵：局末确认期间仍显示刚结束那局的对阵。
    public var lineup: RotationLineup {
        if between, let last = racks.last { return last.lineup }
        return nextLineup()
    }

    public var number: Int {
        between || end != nil ? racks.count : racks.count + 1
    }

    public var scores: [Int] {
        racks.last?.scores ?? [0, 0, 0]
    }

    public var leaders: [Int] {
        ThreeSeats.topSeats(scores)
    }

    public var stats: [RotationStats] {
        ThreePoolRotation.stats(self)
    }

    /// 只统计已结束的局，进入下一局尚未开打时也保留刚结束的轮休次数。
    public func restStreak(_ seat: Int) -> Int {
        racks.reversed().prefix { $0.lineup.bench == seat }.count
    }

    /// 记一局胜；轮休席、局末重复点击、已结束的比赛都原样返回。
    public func win(seat: Int, now: Int64) -> RotationMatch {
        guard end == nil, !between, ThreeSeats.isSeat(seat) else { return self }
        let active = lineup.active
        guard active.contains(seat), let loser = active.first(where: { $0 != seat }) else { return self }
        var nextScores = scores
        nextScores[seat] += 1
        let rack = RotationRack(
            number: number,
            at: now,
            lineup: lineup,
            winner: seat,
            loser: loser,
            scores: nextScores
        )
        var next = self
        next.racks.append(rack)
        next.between = true
        return next
    }

    public func advance(keep: Bool = false, breaker: Int? = nil) -> RotationMatch {
        guard between, end == nil, let last = racks.last else { return self }
        if let breaker, !keep || (breaker != last.winner && breaker != last.loser) { return self }
        var next = self
        next.racks[racks.count - 1].rematch = keep
        next.racks[racks.count - 1].rematchBreaker = breaker
        next.between = false
        return next
    }

    public func undo() -> RotationMatch {
        guard !racks.isEmpty, end == nil else { return self }
        var next = self
        next.racks.removeLast()
        next.between = false
        return next
    }

    public func finish(now: Int64) -> RotationMatch {
        guard !racks.isEmpty, end == nil else { return self }
        var next = self
        next.between = false
        next.end = now
        return next
    }

    public func withNames(_ names: [String]) -> RotationMatch {
        var next = self
        next.names = Array(names.prefix(3))
        return next
    }

    public func actions() -> [ThreeAction] {
        racks.map { rack in
            ThreeAction(
                timestamp: rack.at,
                actionType: "SCORE_ADD",
                team: ThreeSeats.teamType(for: rack.winner),
                scoreChange: 1,
                losers: [ThreeSeats.teamType(for: rack.loser)],
                rotationBreaker: ThreeSeats.teamType(for: rack.lineup.breaker),
                rotationRematch: rack.rematch ? true : nil,
                rotationRematchBreaker: rack.rematchBreaker.map { ThreeSeats.teamType(for: $0) },
                roundNumber: rack.number,
                team1Score: rack.scores[0],
                team2Score: rack.scores[1],
                team3Score: rack.scores[2]
            )
        }
    }

    public var winnerSeat: Int? {
        guard end != nil, leaders.count == 1 else { return nil }
        return leaders[0]
    }
}

public enum ThreePoolRotation {
    public static func nextLineupAfterRack(_ rack: RotationRack, rules: BilliardsRotationRules) -> RotationLineup {
        rack.next(rules: rules)
    }

    public static func stats(_ match: RotationMatch) -> [RotationStats] {
        (0..<match.names.count).map { seat in
            var result = RotationStats()
            for rack in match.racks {
                if rack.winner == seat {
                    result.wins += 1
                    result.streak += 1
                    result.best = max(result.best, result.streak)
                } else if rack.loser == seat {
                    result.losses += 1
                    result.streak = 0
                }
            }
            return result
        }
    }

    /// 从记录恢复车轮战；无法解释的流水返回 nil。
    public static func restore(
        id: String,
        start: Int64,
        names: [String],
        endTime: Int64?,
        finished: Bool,
        rules: BilliardsRotationRules?,
        awaitingNextRack: Bool,
        actions: [ThreeAction]
    ) -> RotationMatch? {
        guard names.count >= 3, let rules else { return nil }
        var table = RotationLineup()
        var racks: [RotationRack] = []
        for action in actions where action.actionType == "SCORE_ADD" {
            let active = table.active
            guard let winner = ThreeSeats.seat(fromTeamType: action.team),
                  active.contains(winner),
                  let loser = active.first(where: { $0 != winner }) else { return nil }
            let rack = RotationRack(
                number: racks.count + 1,
                at: action.timestamp,
                lineup: table,
                winner: winner,
                loser: loser,
                scores: action.rackValues,
                rematch: action.rotationRematch == true,
                rematchBreaker: ThreeSeats.seat(fromTeamType: action.rotationRematchBreaker)
            )
            racks.append(rack)
            table = nextLineupAfterRack(rack, rules: rules)
        }
        let between = awaitingNextRack && !racks.isEmpty && !finished
        let end = finished ? endTime : nil
        return RotationMatch(
            id: id,
            start: start,
            names: names,
            rules: rules,
            racks: racks,
            between: between,
            end: end
        )
    }
}

// MARK: - Three-eight rack (三人黑八单局)

public struct ThreeRack: Equatable, Sendable {
    public private(set) var balls: [Int]
    public let rules: ThreeEightRules
    public let number: Int
    public let breaker: Int
    public let shots: [ThreeAction]
    public let order: [Int]
    public var groups: [Int?]
    public private(set) var places: [Int]
    public private(set) var scores: [Int]
    public var active: Int
    public private(set) var suitPots: [[Int]] = [[0, 0], [0, 0], [0, 0]]
    private var legacySuits = false
    private var firstPotSeat = -1
    private var firstPotSuit = -1
    private var passesSinceFirstPot = 0
    public private(set) var changes = 0
    public private(set) var streak = 0
    /// 打黑八阶段出现过的未进/犯规（用于优先进黑八资格与日志标注），对齐鸿蒙 `missedOrFouledBlackShots`。
    public private(set) var missedOrFouledBlackShots: [ThreeAction] = []

    public init(rules: ThreeEightRules, number: Int, breaker: Int, shots: [ThreeAction], draw: [Int]? = nil) throws {
        self.balls = draw ?? []
        if rules.five && rules.randomGroups && !Self.validDraw(self.balls) {
            throw ThreePoolError.invalidDraw
        }
        self.rules = rules
        self.number = number
        self.breaker = breaker
        self.shots = shots
        let orderSeats = ThreeSeats.seatOrder(first: breaker)
        self.order = orderSeats
        if rules.five && rules.assignBySeat {
            self.groups = ThreeSeats.all.map { seat in orderSeats.firstIndex(of: seat) }
        } else {
            self.groups = [nil, nil, nil]
        }
        self.places = []
        let last = shots.last
        self.scores = last?.rackValues ?? [0, 0, 0]
        self.active = breaker
        for shot in shots {
            try replay(shot)
        }
    }

    public func seatBalls(_ seat: Int) -> [Int] {
        let start = seat * 5
        guard start >= 0, start + 5 <= balls.count else { return [] }
        return Array(balls[start..<(start + 5)])
    }

    private func validBall(seat: Int, num: Int?, delta: Int) -> Bool {
        if delta == 0 {
            return num == nil
        }
        guard let num, num > 0 else { return false }
        return seatBalls(seat).contains(delta > 0 ? num : -num)
    }

    private func validBatch(_ batch: [Int], seat: Int, kind: ThreeShot?, ball: Int?) -> Bool {
        kind == .pot && ball == nil && !balls.isEmpty && (2...5).contains(batch.count)
            && Set(batch).count == batch.count && batch.allSatisfy { validBall(seat: seat, num: $0, delta: 1) }
    }

    private mutating func replay(_ shot: ThreeAction) throws {
        guard let id = ThreeSeats.seat(fromTeamType: shot.team) else {
            throw ThreePoolError.missingShooter
        }
        if places.contains(id) || places.count >= 2 {
            throw ThreePoolError.inconsistentRack
        }
        if let batch = shot.threeBalls, !validBatch(batch, seat: id, kind: shot.threeShot, ball: shot.threeBall) {
            throw ThreePoolError.inconsistentFiveBallShot
        }
        guard let kind = shot.threeShot else {
            if !balls.isEmpty { throw ThreePoolError.inconsistentFiveBallShot }
            return
        }
        if !balls.isEmpty {
            let sunk = seatBalls(id).filter { $0 < 0 }.count
            let delta: Int
            if kind == .pot {
                delta = shot.threeBalls?.count ?? 1
            } else if kind == .foul && rules.returnBall && sunk > 0 {
                delta = -1
            } else {
                delta = 0
            }
            let allowedKinds: [ThreeShot] = [.pot, .miss, .foul, .transfer]
            if done
                || (kind != .transfer && active != id)
                || !allowedKinds.contains(kind)
                || shot.threeGroup != nil
                || (shot.threeBalls == nil && !validBall(seat: id, num: shot.threeBall, delta: delta))
                || shot.scoreChange != delta {
                throw ThreePoolError.inconsistentFiveBallShot
            }
            if let batch = shot.threeBalls {
                for index in balls.indices where batch.contains(balls[index]) {
                    balls[index] = -balls[index]
                }
            } else if delta != 0, let ball = shot.threeBall {
                let target = ball * delta
                guard let index = balls.firstIndex(of: target) else {
                    throw ThreePoolError.inconsistentFiveBallShot
                }
                balls[index] = -balls[index]
            }
            let values = shot.rackValues
            for seat in ThreeSeats.all {
                let sunkCount = seatBalls(seat).filter { $0 < 0 }.count
                if sunkCount != values[seat] {
                    throw ThreePoolError.inconsistentFiveBallScore
                }
            }
        }
        if kind == .solids || kind == .stripes {
            // 只有旧记录才有单独定色事件，旧局继续按原分组打完。
            legacySuits = true
            let suit = kind == .solids ? 0 : 1
            for (index, seat) in order.enumerated() {
                groups[seat] = index == 1 ? 1 - suit : suit
            }
            return
        }
        if kind == .pot {
            if !rules.five {
                let suit = shot.threeSuit ?? groups[id]
                guard suit == 0 || suit == 1 else {
                    throw ThreePoolError.missingSuit
                }
                groups[id] = suit
                if firstPotSeat < 0 {
                    firstPotSeat = id
                    firstPotSuit = suit!
                }
                suitPots[id][suit!] += 1
                streak += 1
                return
            }
            if let group = shot.threeGroup {
                if groups[id] != nil || groups.contains(group) {
                    throw ThreePoolError.inconsistentGroup
                }
                groups[id] = group
                if groups.filter({ $0 == nil }).count == 1 {
                    let remaining = ThreeSeats.all.first { !groups.contains($0) }
                    let nilIndex = groups.firstIndex(where: { $0 == nil })
                    if let remaining, let nilIndex {
                        groups[nilIndex] = remaining
                    }
                }
            }
            if shot.rackValues[id] == 5 {
                places.append(id)
                let nextOrder = ThreeSeats.seatOrder(first: (id + 1) % 3)
                if let next = nextOrder.first(where: { !places.contains($0) }) {
                    active = next
                }
                if places.count == 2 {
                    places.append(active)
                }
            }
            return
        }
        let pass = kind == .miss || kind == .foul
        if pass || kind == .transfer {
            let suit = groups[active]
            if pass {
                if id == active && blackIsNext {
                    missedOrFouledBlackShots.append(shot)
                }
                changes += 1
                if firstPotSeat >= 0 {
                    passesSinceFirstPot += 1
                }
            }
            streak = 0
            if pass {
                let nextOrder = ThreeSeats.seatOrder(first: (id + 1) % 3)
                if let next = nextOrder.first(where: { !places.contains($0) }) {
                    active = next
                }
            } else {
                active = id
            }
            if kind == .foul, let freeSuit = shot.threeFreeSuit {
                // 一次交接只记一杆，不产生进球。下一次未进或普通犯规按新指定的花色轮换。
                legacySuits = false
                groups = [nil, nil, nil]
                groups[active] = freeSuit
            } else if !rules.five && !legacySuits, let suit {
                // 更正击球人只更正本杆归属，不算换手。
                groups = [nil, nil, nil]
                groups[active] = pass ? 1 - suit : suit
            }
        }
    }

    public var needsSuit: Bool {
        !rules.five && groups[active] == nil
    }

    /// 首球可先选色，定色后全桌共享该色的 7 个球，扣分不补球。
    public var canRecordPot: Bool {
        !done && (rules.five || needsSuit || remainingSuitBalls > 0)
    }

    /// 首球前自由球可以提前指定花色，但仍须实际进球才能记黑八。
    public var canRecordEight: Bool {
        !rules.five && !done && !needsSuit && (firstPotSeat >= 0 || legacySuits)
    }

    /// 本局还未出现过黑八未进/犯规时，才可选择优先进黑八。
    public var canRecordPriorityEight: Bool {
        canRecordEight && missedOrFouledBlackShots.isEmpty
    }

    private var blackIsNext: Bool {
        !rules.five && !needsSuit && remainingSuitBalls == 0
    }

    /// 花色已清完，当前这一杆直接打黑八。
    public var shootingBlack: Bool {
        !done && blackIsNext
    }

    public func remainingBallsOfSuit(_ suit: Int) -> Int {
        guard !rules.five, suit == 0 || suit == 1 else { return 0 }
        let pots = suitPots.reduce(0) { $0 + $1[suit] }
        return max(0, 7 - pots)
    }

    /// 按实际进球累计，同一人可能在不同轮次打进两种花色。
    public var remainingSuitBalls: Int {
        guard !rules.five, let suit = groups[active] else { return 0 }
        return remainingBallsOfSuit(suit)
    }

    /// 同一人本次上手打完当前花色，预选优先；换手后直接打黑八则预选轮换。
    public var suggestedBlackPoints: Int {
        guard canRecordEight else { return 0 }
        return canRecordPriorityEight && shootingBlack && streak > 0 ? 2 : 1
    }

    /// 首次进球之前的空杆不影响资格。只有首进者的当杆和紧接着的异色一杆可获奖励。
    public var clearanceKind: String? {
        guard !rules.five, !done, firstPotSeat >= 0, streak == 7, remainingSuitBalls == 0 else {
            return nil
        }
        let suit = groups[active]
        if passesSinceFirstPot == 0 && active == firstPotSeat && suit == firstPotSuit {
            return "first"
        }
        if passesSinceFirstPot == 1 && active == (firstPotSeat + 1) % 3 && suit == 1 - firstPotSuit {
            return "next"
        }
        return nil
    }

    public var clearanceBonus: Int {
        switch clearanceKind {
        case "first": return rules.runOutPoints
        case "next": return rules.nextRunOutPoints
        default: return 0
        }
    }

    public var done: Bool {
        if rules.five {
            return places.count >= (rules.isRanked ? 2 : 1)
        }
        let kind = shots.last?.threeShot
        return kind == .priorityEight || kind == .rotationEight
    }

    /// 本局是否已有真实击球（选花色、更正击球人不算）。
    public var played: Bool {
        shots.contains { $0.threeShot?.isPlay == true }
    }

    public var winners: [Int] {
        if rules.five {
            return Array(places.prefix(1))
        }
        return done ? ThreeSeats.topSeats(scores) : []
    }

    /// 本局各席得分：花色计分直接用比分；五球按名次给分。
    public var points: [Int] {
        ThreeSeats.all.map { id in
            if !rules.five { return scores[id] }
            guard let place = places.firstIndex(of: id) else { return 0 }
            if place == 0 {
                return rules.isRanked ? rules.firstPoints : 1
            }
            return place == 1 ? 1 : 0
        }
    }

    public func rank(of seat: Int) -> Int? {
        places.firstIndex(of: seat)
    }

    /// 生成一条击球流水；不合法时返回 nil（界面据此保持原状）。
    public func action(
        kind: ThreeShot,
        id: Int,
        group: Int? = nil,
        time: Int64,
        clearance: Int = 0,
        foul: ThreeFoulOptions? = nil,
        ball: Int? = nil,
        batch: [Int]? = nil
    ) -> ThreeAction? {
        guard !done, ThreeSeats.isSeat(id), !places.contains(id) else { return nil }
        if let foul {
            if rules.five || kind != .foul || !(0...2).contains(foul.deduct) || (foul.freeSuit != nil && foul.freeSuit != 0 && foul.freeSuit != 1) {
                return nil
            }
        }
        let black = kind == .priorityEight || kind == .rotationEight
        if clearance != 0 && (!black || clearance != clearanceBonus) {
            return nil
        }
        var delta = 0
        if kind == .transfer {
            if id == active { return nil }
        } else {
            if id != active { return nil }
            if kind == .pot {
                if !canRecordPot { return nil }
                if !rules.five {
                    if needsSuit {
                        if group != 0 && group != 1 { return nil }
                    } else if group != nil {
                        return nil
                    }
                }
                if rules.five && !rules.randomGroups && groups[id] == nil {
                    guard let group, ThreeSeats.isSeat(group), !groups.contains(group) else { return nil }
                }
                delta = 1
            } else if kind == .miss {
                delta = !rules.five && rules.deductMiss ? -1 : 0
            } else if kind == .foul {
                delta = rules.five
                    ? (rules.returnBall && scores[id] > 0 ? -1 : 0)
                    : -(foul?.deduct ?? 0)
            } else if black && (kind == .priorityEight ? canRecordPriorityEight : canRecordEight) {
                delta = (kind == .priorityEight ? 2 : 1) + clearance
            } else {
                return nil
            }
        }
        if let batch {
            guard group == nil, validBatch(batch, seat: id, kind: kind, ball: ball) else { return nil }
            delta = batch.count
        } else if !balls.isEmpty {
            if group != nil || !validBall(seat: id, num: ball, delta: delta) {
                return nil
            }
        } else if ball != nil {
            return nil
        }
        var after = scores
        after[id] += delta
        var action = ThreeAction(
            timestamp: time,
            actionType: "SCORE_CHANGE",
            team: ThreeSeats.teamType(for: id),
            scoreChange: delta,
            rotationBreaker: ThreeSeats.teamType(for: breaker),
            roundNumber: number,
            team1Score: after[0],
            team2Score: after[1],
            team3Score: after[2],
            threeBall: ball,
            threeBalls: batch,
            threeShot: kind
        )
        if kind == .pot && rules.five && groups[id] == nil, let group {
            action.threeGroup = group
        }
        if !rules.five && kind != .transfer && !black {
            let suit = groups[id] ?? (kind == .pot ? group : nil)
            if let suit {
                action.threeSuit = suit
            }
        }
        if let freeSuit = foul?.freeSuit {
            action.threeFreeSuit = freeSuit
        }
        if clearance > 0 {
            action.threeClearanceKind = clearanceKind
        }
        return action
    }

    public static func validDraw(_ draw: [Int]) -> Bool {
        guard draw.count == 15 else { return false }
        guard draw.allSatisfy({ $0 >= 1 && $0 <= 15 }) else { return false }
        return Set(draw).count == 15
    }

    /// 公开随机抽取：15 个不重复球号按每 5 个一席切分，席内升序。
    public static func drawFive() -> [Int] {
        var pool = Array(1...15)
        for index in stride(from: pool.count - 1, through: 1, by: -1) {
            let other = Int.random(in: 0...index)
            pool.swapAt(index, other)
        }
        var drawn: [Int] = []
        for offset in stride(from: 0, to: 15, by: 5) {
            drawn.append(contentsOf: pool[offset..<(offset + 5)].sorted())
        }
        return drawn
    }
}

// MARK: - Three-eight match (三人黑八)

public struct ThreeEightMatch: Codable, Equatable, Sendable {
    public var draws: [[Int]]?
    /// 已播放的抽球时长，撤销进球不回退此值。
    public var drawDelayMs: Int64?
    public var id: String
    public var start: Int64
    public var names: [String]
    public var rules: ThreeEightRules
    public var shots: [ThreeAction]
    /// 当前局次（从 1 起）
    public var number: Int
    /// 当前局开球人
    public var breaker: Int
    /// 局末手动指定的下一局开球人
    public var chosenNext: Int?
    public var end: Int64?

    public init(
        id: String,
        start: Int64,
        names: [String],
        rules: ThreeEightRules,
        shots: [ThreeAction] = [],
        number: Int = 1,
        breaker: Int = 0,
        chosenNext: Int? = nil,
        end: Int64? = nil,
        draws: [[Int]]? = nil
    ) {
        self.id = id
        self.start = start
        self.names = Array(names.prefix(3))
        self.rules = rules
        self.shots = shots
        self.number = number
        self.breaker = breaker
        self.chosenNext = chosenNext
        self.end = end
        if rules.five && rules.randomGroups {
            self.draws = draws ?? [ThreeRack.drawFive()]
        } else {
            self.draws = nil
        }
    }

    public var isEmpty: Bool { shots.isEmpty }

    private func shots(ofRack number: Int) -> [ThreeAction] {
        shots.filter { $0.roundNumber == number }
    }

    public func currentRack() throws -> ThreeRack {
        let draw = draws.flatMap { number >= 1 && number <= $0.count ? $0[number - 1] : nil }
        return try ThreeRack(
            rules: rules,
            number: number,
            breaker: breaker,
            shots: shots(ofRack: number),
            draw: draw
        )
    }

    /// 已打过球的局（按首次出现顺序），含当前局。
    public func racks() throws -> [ThreeRack] {
        var order: [Int] = []
        var grouped: [Int: [ThreeAction]] = [:]
        for shot in shots {
            guard let round = shot.roundNumber else { continue }
            if grouped[round] == nil {
                grouped[round] = [shot]
                order.append(round)
            } else {
                grouped[round]?.append(shot)
            }
        }
        let current = try currentRack()
        var result: [ThreeRack] = []
        for round in order {
            if round == number {
                result.append(current)
                continue
            }
            let items = grouped[round] ?? []
            guard let first = items.first,
                  let breaker = ThreeSeats.seat(fromTeamType: first.rotationBreaker) else {
                throw ThreePoolError.missingBreaker
            }
            let draw = draws.flatMap { round >= 1 && round <= $0.count ? $0[round - 1] : nil }
            result.append(try ThreeRack(rules: rules, number: round, breaker: breaker, shots: items, draw: draw))
        }
        return result.filter(\.played)
    }

    public func totals() throws -> [Int] {
        let racks = try racks()
        return ThreeSeats.all.map { seat in
            racks.reduce(0) { $0 + $1.points[seat] }
        }
    }

    public func leaders() throws -> [Int] {
        let racks = try racks()
        let totals = try totals()
        if racks.isEmpty || (rules.five && totals.reduce(0, +) == 0) {
            return []
        }
        return ThreeSeats.topSeats(totals)
    }

    public func nextBreaker() throws -> Int {
        if let chosenNext { return chosenNext }
        let winners = try currentRack().winners
        if winners.count == 1 && rules.winnerBreaks {
            return winners[0]
        }
        return (breaker + 1) % 3
    }

    public func between() throws -> Bool {
        try currentRack().done && end == nil
    }

    public func shoot(
        kind: ThreeShot,
        seat: Int? = nil,
        group: Int? = nil,
        now: Int64,
        clearance: Int = 0,
        foul: ThreeFoulOptions? = nil,
        ball: Int? = nil,
        batch: [Int]? = nil
    ) throws -> ThreeEightMatch {
        if end != nil { return self }
        let current = try currentRack()
        let shooter = seat ?? current.active
        guard let shot = current.action(
            kind: kind,
            id: shooter,
            group: group,
            time: now,
            clearance: clearance,
            foul: foul,
            ball: ball,
            batch: batch
        ) else { return self }
        var next = self
        next.shots.append(shot)
        return next
    }

    public func chooseNext(_ id: Int) throws -> ThreeEightMatch {
        guard try between(), ThreeSeats.isSeat(id) else { return self }
        var next = self
        next.chosenNext = id
        return next
    }

    public func advance() throws -> ThreeEightMatch {
        guard try between() else { return self }
        let nextBreaker = try nextBreaker()
        var next = self
        if next.draws != nil && next.draws?.count == number {
            next.draws?.append(ThreeRack.drawFive())
        }
        next.number = number + 1
        next.breaker = nextBreaker
        next.chosenNext = nil
        return next
    }

    public func undo() -> ThreeEightMatch {
        guard end == nil, let last = shots.last,
              let round = last.roundNumber,
              let breaker = ThreeSeats.seat(fromTeamType: last.rotationBreaker) else {
            return self
        }
        var next = self
        next.shots.removeLast()
        next.number = round
        next.breaker = breaker
        next.chosenNext = nil
        return next
    }

    public func finish(now: Int64) throws -> ThreeEightMatch {
        guard !(try racks()).isEmpty, end == nil else { return self }
        var next = self
        next.end = now
        return next
    }

    public func withNames(_ names: [String]) -> ThreeEightMatch {
        var next = self
        next.names = Array(names.prefix(3))
        return next
    }

    public var winnerSeat: Int? {
        guard end != nil, let leaders = try? leaders(), leaders.count == 1 else { return nil }
        return leaders[0]
    }

    /// 从记录恢复三人黑八；自相矛盾的流水或非法抽球返回 nil。
    public static func restore(
        id: String,
        start: Int64,
        names: [String],
        endTime: Int64?,
        finished: Bool,
        rules: ThreeEightRules?,
        shots: [ThreeAction],
        number: Int?,
        breaker: Int?,
        chosenNext: Int?,
        draws: [[Int]]?,
        drawDelayMs: Int64?
    ) -> ThreeEightMatch? {
        guard names.count >= 3, let rules, let breaker, ThreeSeats.isSeat(breaker) else { return nil }
        let filtered = shots.filter { $0.actionType == "SCORE_CHANGE" }
        let resolvedNumber = number ?? filtered.last?.roundNumber ?? 1
        guard resolvedNumber >= 1 else { return nil }
        if let chosenNext, !ThreeSeats.isSeat(chosenNext) { return nil }
        if rules.five && rules.randomGroups {
            guard let draws, draws.count >= resolvedNumber, draws.allSatisfy(ThreeRack.validDraw) else {
                return nil
            }
        }
        for shot in filtered {
            guard shot.threeShot != nil,
                  ThreeSeats.seat(fromTeamType: shot.team) != nil,
                  ThreeSeats.seat(fromTeamType: shot.rotationBreaker) != nil,
                  let round = shot.roundNumber, round >= 1, round <= resolvedNumber else {
                return nil
            }
            if let suit = shot.threeSuit, rules.five || (suit != 0 && suit != 1) {
                return nil
            }
            if let freeSuit = shot.threeFreeSuit,
               rules.five || shot.threeShot != .foul || (freeSuit != 0 && freeSuit != 1) {
                return nil
            }
            if let group = shot.threeGroup, !ThreeSeats.isSeat(group) {
                return nil
            }
        }
        let end = finished ? endTime : nil
        var match = ThreeEightMatch(
            id: id,
            start: start,
            names: names,
            rules: rules,
            shots: filtered,
            number: resolvedNumber,
            breaker: breaker,
            chosenNext: chosenNext,
            end: end,
            draws: rules.five && rules.randomGroups ? draws : nil
        )
        if match.draws != nil, let drawDelayMs, drawDelayMs > 0 {
            match.drawDelayMs = drawDelayMs
        }
        do {
            _ = try match.racks()
            return match
        } catch {
            return nil
        }
    }
}
