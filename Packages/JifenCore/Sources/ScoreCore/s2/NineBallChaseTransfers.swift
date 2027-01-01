import Foundation

extension NineBallChaseReducer {
    /// Computes one complete transfer. SessionCore owns the single atomic undo frame.
    func transfer(
        state: NineBallChaseState,
        player: Int,
        kind: NineBallChaseKind,
        payer: Int?,
        continuePlayer: Int?,
        handoffInterrupted: Bool = false
    ) -> ReduceResult<NineBallChaseState, NineBallChaseEvent> {
        let players = 0..<state.playerCount
        guard players.contains(player) else { return .rejected(state: state, reason: "Invalid player") }
        if let payer, !players.contains(payer) { return .rejected(state: state, reason: "Invalid payer") }
        if let continuePlayer, !players.contains(continuePlayer) { return .rejected(state: state, reason: "Invalid continuing player") }
        guard kind != .ballInHand else { return .rejected(state: state, reason: "Ball in hand is included in a foul; use handoff for a non-scoring operation") }

        // C+ 民间追分让杆翻倍：仅当接杆人仍处于同一轮、同一连续击球访问，且
        // 本次是直接获胜（未中途换手）时，由让杆人按普胜/小金单份或全付总额独付双倍。
        let doublingAllowed = state.ruleVersion >= 2 && state.config.ruleFamily == .folk
            && state.config.handoffDoubleEnabled == true && state.config.handoffEnabled
        let pendingFrom = state.pendingHandoffFrom
        let doubled = doublingAllowed && kind.endsRack && !handoffInterrupted
            && isValidHandoffSeat(pendingFrom, count: state.playerCount) && pendingFrom != player
            && state.pendingHandoffRound == state.roundNumber
            && state.pendingHandoffTo == player
            && state.currentShooter == player

        var next = state
        // 任何被接受的结算事件都结束本次让杆挂起；新的 handoff 会在下方重新挂起。
        next.pendingHandoffFrom = nil
        next.pendingHandoffTo = nil
        next.pendingHandoffRound = nil
        var deltas = Array(repeating: 0, count: 4)
        var resolvedPayer: Int?
        var receiver: Int?
        var breakerBefore = state.breakerPlayer
        func pay(_ from: Int, _ to: Int, _ points: Int) {
            deltas[from] -= points
            deltas[to] += points
        }
        func allOthersPay(_ points: Int) {
            for opponent in players where opponent != player { pay(opponent, player, points) }
        }
        func doubledTotal(unit: Int, allPay: Bool) -> Int {
            unit * (allPay ? state.playerCount - 1 : 1) * 2
        }

        switch kind {
        case .bigGold:
            guard player == state.breakerPlayer else { return .rejected(state: state, reason: "Big gold requires the rack breaker") }
            if doubled, let from = pendingFrom {
                resolvedPayer = from
                pay(from, player, doubledTotal(unit: state.config.bigGold, allPay: true))
            } else {
                allOthersPay(state.config.bigGold)
            }
        case .goldenNine:
            if doubled, let from = pendingFrom {
                resolvedPayer = from
                pay(from, player, doubledTotal(unit: state.config.goldenNine, allPay: true))
            } else {
                allOthersPay(state.config.goldenNine)
            }
        case .smallGold:
            if doubled, let from = pendingFrom {
                resolvedPayer = from
                pay(from, player, doubledTotal(unit: state.config.smallGold,
                                               allPay: state.config.smallGoldAllPay))
            } else if state.config.smallGoldAllPay {
                allOthersPay(state.config.smallGold)
            } else {
                let payingPlayer = payer ?? state.breakerPlayer
                guard payingPlayer != player else { return .rejected(state: state, reason: "Small gold winner cannot be the rack breaker; correct the breaker") }
                resolvedPayer = payingPlayer
                breakerBefore = payingPlayer
                pay(payingPlayer, player, state.config.smallGold)
            }
        case .normalWin:
            let defaultPayer = (player + state.playerCount - 1) % state.playerCount
            let payingPlayer = doubled ? pendingFrom! : (payer ?? defaultPayer)
            guard payingPlayer != player else { return .rejected(state: state, reason: "Winner cannot pay themselves") }
            resolvedPayer = payingPlayer
            if doubled, let from = pendingFrom {
                pay(from, player, doubledTotal(unit: state.config.normalWin, allPay: false))
            } else {
                pay(payingPlayer, player, state.config.normalWin)
            }
        case .foul:
            resolvedPayer = player
            receiver = (player + 1) % state.playerCount
            pay(player, receiver!, state.config.foul)
        case .handoff:
            guard state.ruleVersion == 2 || state.config.handoffEnabled else { return .rejected(state: state, reason: "Handoff disabled") }
            let continuing = continuePlayer ?? (state.playerCount == 2 ? (player + 1) % 2 : nil)
            guard let continuing, players.contains(continuing), continuing != player else {
                return .rejected(state: state, reason: "Select another player to continue")
            }
            receiver = continuing
            if doublingAllowed {
                next.pendingHandoffFrom = player
                next.pendingHandoffTo = continuing
                next.pendingHandoffRound = next.roundNumber
            }
        case .ballInHand:
            return .rejected(state: state, reason: "Unsupported legacy event")
        }

        guard deltas.reduce(0, +) == 0 else { return .rejected(state: state, reason: "Unbalanced transfer") }
        for index in players { next.playerPoints[index] += deltas[index] }
        let reward = kind.endsRack
            ? state.folkReward(for: [9], player: player, opening: false, shotMode: false)
            : nil
        if let reward {
            for index in players { next.playerPoints[index] += reward.deltas[index] }
            next.lastFolkReward = reward
            next.lastFolkRewardNet = reward
        }
        guard let index = NineBallChaseKind.allCases.firstIndex(of: kind) else {
            return .rejected(state: state, reason: "Invalid event kind")
        }
        next.playerCounts[player][index] += 1
        if kind.endsRack {
            let rule = state.config.effectiveFolkBreakRule
            let retains = rule == .winner || (rule == .goldOnly && (kind == .bigGold || kind == .goldenNine))
            next.breakerPlayer = retains ? player : (player + 1) % state.playerCount
            next.roundNumber += 1
            next.currentShooter = next.breakerPlayer
            next.folkRewardedBalls = []
        } else {
            next.currentShooter = receiver
            if let reward {
                next.folkRewardedBalls = Array(Set(next.folkRewardedBalls + reward.balls)).sorted()
            }
        }
        if let table = state.table {
            next.table = kind.endsRack ? NineBallShotTable(size: table.size)
                : table.play(player: player, balls: [], changeTurn: true, countsAsShot: kind == .foul)
        }
        var events: [NineBallChaseEvent] = [
            .chaseTransferred(player: player, kind: kind, deltas: deltas, payer: resolvedPayer,
                              continuePlayer: receiver, roundBefore: state.roundNumber,
                              breakerBefore: breakerBefore, nextBreaker: next.breakerPlayer,
                              handoffDoubled: doubled)
        ]
        // 民间追分结束条件（对齐鸿蒙 folkLimit）：简易计分在每局结束后达到
        // 局数或目标净分上限即自然完赛；逐杆模式由局末面板确认结束。
        if kind.endsRack, next.table == nil, !next.finished, next.folkLimitReached {
            next.finished = true
            events.append(.matchFinished)
        }
        return .init(state: next, events: events)
    }

    private func isValidHandoffSeat(_ seat: Int?, count: Int) -> Bool {
        guard let seat else { return false }
        return (0..<count).contains(seat)
    }

    /// Replays a foul with a room-supplied penalty. Mirrors HarmonyOS
    /// `reduceNineBallChase`: `all` charges every opponent once, `opposite`
    /// needs four players, and the next seat still shoots regardless of who
    /// receives the points. Legacy rule version 1 keeps its actor-scored form.
    func penaltyFoul(
        state: NineBallChaseState,
        player: Int,
        amount: Int,
        receiver: NineBallPenaltyReceiver,
        blackNine: Bool
    ) -> ReduceResult<NineBallChaseState, NineBallChaseEvent> {
        let players = 0..<state.playerCount
        guard (1...99).contains(amount), players.contains(player), !state.isTournament,
              receiver != .opposite || state.playerCount == 4,
              !(blackNine && state.ruleVersion >= 2 && player != state.breakerPlayer),
              let foulIndex = NineBallChaseKind.allCases.firstIndex(of: .foul) else {
            return .rejected(state: state, reason: "Invalid penalty")
        }
        var next = state
        next.pendingHandoffFrom = nil
        next.pendingHandoffTo = nil
        next.pendingHandoffRound = nil
        if state.ruleVersion == 1 {
            let scorePlayer = state.playerCount == 2 ? (player == 0 ? 1 : 0) : player
            let scoreDelta = state.playerCount > 2 ? -amount : amount
            next.playerPoints[scorePlayer] += scoreDelta
            next.playerCounts[player][foulIndex] += 1
            return .init(state: next, events: [
                .chaseApplied(player: player, scorePlayer: scorePlayer, kind: .foul, delta: scoreDelta)
            ])
        }
        guard state.usesRackRules else {
            return .rejected(state: state, reason: "Rule v2 requires a transfer event")
        }
        var deltas = Array(repeating: 0, count: 4)
        let nextShooter = (player + 1) % state.playerCount
        switch receiver {
        case .next:
            deltas[player] -= amount
            deltas[nextShooter] += amount
        case .prev:
            deltas[player] -= amount
            deltas[(player + state.playerCount - 1) % state.playerCount] += amount
        case .opposite:
            deltas[player] -= amount
            deltas[(player + 2) % state.playerCount] += amount
        case .all:
            for opponent in players where opponent != player {
                deltas[player] -= amount
                deltas[opponent] += amount
            }
        }
        for index in players { next.playerPoints[index] += deltas[index] }
        next.playerCounts[player][foulIndex] += 1
        next.currentShooter = nextShooter
        if let table = state.table {
            next.table = table.play(player: player, balls: [], changeTurn: true, countsAsShot: true)
        }
        return .init(state: next, events: [
            .chaseTransferred(player: player, kind: .foul, deltas: deltas, payer: player,
                              continuePlayer: nextShooter, roundBefore: state.roundNumber,
                              breakerBefore: state.breakerPlayer, nextBreaker: next.breakerPlayer)
        ])
    }
}


extension NineBallChaseReducer {
    private func chaseKind(for kind: NineBallShotKind) -> NineBallChaseKind? {
        switch kind {
        case .bigGold: .bigGold
        case .smallGold: .smallGold
        case .goldenNine: .goldenNine
        case .normalWin: .normalWin
        case .foul: .foul
        case .handoff: .handoff
        case .pot, .miss, .correct: nil
        }
    }

    private func isValidCustomPenalty(
        state: NineBallChaseState, kind: NineBallShotKind, player: Int,
        amount: Int?, receiver: NineBallPenaltyReceiver?, blackNine: Bool
    ) -> Bool {
        guard let amount else { return true }
        let count = state.playerCount
        return kind == .foul && (0...99).contains(amount) && !state.isTournament
            && (0..<count).contains(player) && receiver != nil
            && !(receiver == .opposite && count != 4)
            && !(blackNine && state.ruleVersion >= 2 && player != state.breakerPlayer)
    }

    /// Port of Android `NineBallChaseReducer.applyTransfer` with shot table support.
    func shotTransfer(
        state: NineBallChaseState, player: Int, kind: NineBallShotKind,
        payer: Int?, continuePlayer: Int?, shotBalls: [Int]?, joinPrevious: Bool,
        penaltyAmount: Int?, penaltyReceiver: NineBallPenaltyReceiver?, penaltyName: String?,
        blackNine: Bool, overrideShotWin: Bool, roundNumber: Int, breakerPlayer: Int,
        blackGold: Bool, endRack: Bool, handoffInterrupted: Bool = false,
        previousActionReward: NineBallFolkReward? = nil
    ) -> ReduceResult<NineBallChaseState, NineBallChaseEvent> {
        func reject(_ reason: String) -> ReduceResult<NineBallChaseState, NineBallChaseEvent> {
            .rejected(state: state, reason: reason)
        }
        guard state.ruleVersion == 2 || state.ruleVersion == 3 else {
            return reject("Unsupported nine-ball rule version")
        }
        guard roundNumber == state.roundNumber, breakerPlayer == state.breakerPlayer else {
            return reject("Rack context changed")
        }
        let count = state.playerCount
        guard isValidCustomPenalty(state: state, kind: kind, player: player, amount: penaltyAmount,
                                   receiver: penaltyReceiver, blackNine: blackNine) else {
            return reject("Invalid penalty")
        }
        guard (0..<count).contains(player) else { return reject("Invalid player") }
        guard (0..<count).contains(state.breakerPlayer) else { return reject("Invalid breaker") }

        let selected = shotBalls ?? []
        let special = blackNine || blackGold
        if endRack && !special { return reject("Invalid end rack") }
        let endsRound = kind.isWin || endRack
        if overrideShotWin && (!endsRound || !selected.contains(9)) {
            return reject("Invalid shot result")
        }
        var table = state.table
        let joinedPotBalls = joinPrevious ? (state.table?.lastPot ?? []) : []
        if joinPrevious {
            guard let current = table, let before = current.beforeLastPot(player: player) else {
                return reject("Rack context changed")
            }
            let joined = joinedPotBalls + [9]
            let also = before.nineOrigin.flatMap { joined.contains($0) ? nil : $0 }
            if kind == .foul && !special { return reject("Rack context changed") }
            if kind == .foul {
                guard selected.starts(with: joined) else { return reject("Rack context changed") }
            } else if selected != joined && (also == nil || selected != joined + [also!]) {
                return reject("Rack context changed")
            }
            table = before
        }
        if special {
            let rules = state.config.penaltyRules ?? .default
            let opening = table?.opening == true && table?.shots == 0
            guard kind == .foul, penaltyAmount != nil, selected.contains(9), blackNine != blackGold,
                  blackNine == opening, opening ? rules.black : rules.blackGold else {
                return reject("Invalid special foul")
            }
        }
        let balls = kind == .foul ? selected.filter { $0 != 9 } : selected
        if shotBalls != nil {
            guard let table else { return reject("Rack context changed") }
            let shooter = state.currentShooter ?? state.breakerPlayer
            guard player == shooter,
                  Set(selected).count == selected.count,
                  selected.allSatisfy({ table.numbers.contains($0) && table.owners[$0 - 1] < 0 }),
                  !(balls.contains(9) && (!endsRound || (!overrideShotWin && table.winKind(balls: balls) != kind.rawValue))),
                  !(!balls.isEmpty && !balls.contains(9) && kind != .pot && kind != .foul) else {
                return reject("Rack context changed")
            }
            if kind == .pot || kind == .miss || kind == .correct {
                let target: Int
                switch kind {
                case .miss:
                    target = (player + 1) % count
                case .correct:
                    guard let continuePlayer, (0..<count).contains(continuePlayer),
                          continuePlayer != player else { return reject("Invalid shooter") }
                    target = continuePlayer
                default:
                    guard !balls.isEmpty else { return reject("Missing ball") }
                    target = player
                }
                var next = state
                next.table = table.play(player: player, balls: balls, changeTurn: kind == .miss,
                                        countsAsShot: kind != .correct)
                next.breakerPlayer = (kind == .correct && table.shots == 0) ? target : state.breakerPlayer
                next.currentShooter = target
                if kind == .pot,
                   let reward = state.folkReward(for: balls, player: player, opening: table.shots == 0, shotMode: true) {
                    for index in 0..<count { next.playerPoints[index] += reward.deltas[index] }
                    next.folkRewardedBalls = Array(Set(next.folkRewardedBalls + reward.balls)).sorted()
                    next.lastFolkReward = reward
                    next.lastFolkRewardNet = reward
                }
                // 未进/更正击球人都会中断接杆访问；连续合法进球（pot）保留挂起。
                if kind != .pot {
                    next.pendingHandoffFrom = nil
                    next.pendingHandoffTo = nil
                    next.pendingHandoffRound = nil
                }
                return .init(state: next, events: [
                    .shotApplied(player: player, kind: kind, balls: balls, continuePlayer: target,
                                 roundBefore: state.roundNumber, breakerBefore: state.breakerPlayer,
                                 nextBreaker: next.breakerPlayer, endsRound: false)
                ])
            }
        }
        guard let chaseKind = chaseKind(for: kind), chaseKind != .ballInHand else {
            return reject("Unknown event")
        }
        if let payer, !(0..<count).contains(payer) { return reject("Invalid payer") }
        if let continuePlayer, !(0..<count).contains(continuePlayer) { return reject("Invalid next player") }
        let value = chaseKind == .handoff ? 0 : (penaltyAmount ?? chaseValue(chaseKind, config: state.config))
        let minimumValue = (chaseKind == .foul && penaltyAmount == 0) ? 0 : 1
        if chaseKind != .handoff && !(minimumValue...99).contains(value) { return reject("Invalid point value") }

        // C+ 让杆翻倍（逐杆路径）：只有真正的获胜结算且接杆访问未中断才翻倍。
        let doublingAllowed = state.ruleVersion >= 2 && state.config.ruleFamily == .folk
            && state.config.handoffDoubleEnabled == true && state.config.handoffEnabled
        let pendingFrom = state.pendingHandoffFrom
        let doubled = doublingAllowed && chaseKind.endsRack && !handoffInterrupted
            && (0..<count).contains(pendingFrom ?? -1) && pendingFrom != player
            && state.pendingHandoffRound == state.roundNumber
            && state.pendingHandoffTo == player
            && state.currentShooter == player
        var deltas = Array(repeating: 0, count: 4)
        var resolvedPayer: Int?
        var continuing: Int?
        var effectiveBreaker = state.breakerPlayer
        func nextSeat(_ index: Int) -> Int { (index + 1) % count }
        func transfer(_ from: Int, _ to: Int) {
            deltas[from] -= value
            deltas[to] += value
        }
        func transferAmount(_ from: Int, _ to: Int, _ amount: Int) {
            deltas[from] -= amount
            deltas[to] += amount
        }
        switch chaseKind {
        case .bigGold:
            guard player == state.breakerPlayer else { return reject("Big gold requires the rack breaker") }
            if doubled, let from = pendingFrom {
                resolvedPayer = from
                transferAmount(from, player, value * (count - 1) * 2)
            } else {
                for other in 0..<count where other != player { transfer(other, player) }
            }
        case .goldenNine:
            if doubled, let from = pendingFrom {
                resolvedPayer = from
                transferAmount(from, player, value * (count - 1) * 2)
            } else {
                for other in 0..<count where other != player { transfer(other, player) }
            }
        case .smallGold:
            if doubled, let from = pendingFrom {
                resolvedPayer = from
                transferAmount(from, player, value * (state.config.smallGoldAllPay ? count - 1 : 1) * 2)
            } else if state.config.smallGoldAllPay {
                for other in 0..<count where other != player { transfer(other, player) }
            } else {
                let paying = payer ?? state.breakerPlayer
                guard paying != player else { return reject("Small gold winner cannot be the rack breaker; correct the breaker") }
                resolvedPayer = paying
                effectiveBreaker = paying
                transfer(paying, player)
            }
        case .normalWin:
            let defaultPayer = (player + count - 1) % count
            let paying = doubled ? pendingFrom! : (payer ?? defaultPayer)
            guard paying != player else { return reject("Payer cannot be the winner") }
            resolvedPayer = paying
            if doubled, let from = pendingFrom {
                transferAmount(from, player, value * 2)
            } else {
                transfer(paying, player)
            }
        case .foul:
            resolvedPayer = player
            continuing = nextSeat(player)
            let recipient = penaltyAmount == nil ? NineBallPenaltyReceiver.next : (penaltyReceiver ?? .next)
            switch recipient {
            case .all:
                for other in 0..<count where other != player { transfer(player, other) }
            case .prev:
                transfer(player, (player + count - 1) % count)
            case .opposite:
                guard count == 4 else { return reject("Invalid penalty") }
                transfer(player, (player + 2) % count)
            case .next:
                transfer(player, continuing!)
            }
        case .handoff:
            if state.ruleVersion == 3 && !state.config.handoffEnabled {
                return reject("Handoff disabled")
            }
            continuing = continuePlayer ?? (count == 2 ? nextSeat(player) : nil)
            guard let continuing, continuousInRange(continuing, count), continuing != player else {
                return reject("Select another player to continue")
            }
        case .ballInHand:
            return reject("Unsupported legacy event")
        }
        guard deltas.reduce(0, +) == 0 else { return reject("Unbalanced transfer") }
        let nextBreaker: Int
        if !endsRound {
            nextBreaker = state.breakerPlayer
        } else {
            let rule = state.config.effectiveFolkBreakRule
            let retains = rule == .winner || (rule == .goldOnly && (chaseKind == .bigGold || chaseKind == .goldenNine))
            nextBreaker = retains && !endRack ? player : nextSeat(player)
        }
        var next = state
        // 结算/犯规后挂起失效；若本次是让杆，则在同一原子操作内重新挂起。
        next.pendingHandoffFrom = nil
        next.pendingHandoffTo = nil
        next.pendingHandoffRound = nil
        if chaseKind == .handoff, doublingAllowed, let continuing {
            next.pendingHandoffFrom = player
            next.pendingHandoffTo = continuing
            next.pendingHandoffRound = state.roundNumber
        }
        let reward: NineBallFolkReward?
        let previousReward: NineBallFolkReward?
        let carriedReward: NineBallFolkReward?
        if chaseKind.endsRack && chaseKind != .foul && chaseKind != .handoff {
            if shotBalls != nil {
                let opening = (table?.shots ?? 0) == 0
                reward = state.folkReward(for: balls, player: player, opening: opening, shotMode: true)
                if joinPrevious, let current = state.table, let lastPot = current.lastPot {
                    previousReward = state.folkReward(
                        for: lastPot, player: player, opening: opening, shotMode: true
                    )
                } else {
                    previousReward = nil
                }
            } else {
                reward = state.folkReward(for: [9], player: player, opening: false, shotMode: false)
                previousReward = nil
            }
            carriedReward = nil
        } else if chaseKind == .foul && joinPrevious && shotBalls != nil {
            // 合并上一杆进特殊犯规：上一杆奖励球已计入总分且其流水会被本次合并替换，
            // 这里按上一杆进球确定性重算并结转到犯规流水，即使续局或中途换边清掉了 transient lastFolkReward 也不丢流水。
            reward = nil
            previousReward = nil
            if !joinedPotBalls.isEmpty {
                let recomputed = state.folkReward(
                    for: joinedPotBalls,
                    player: player,
                    opening: table?.shots == 0,
                    shotMode: true
                )
                if let recomputed {
                    carriedReward = recomputed
                } else if let last = previousActionReward,
                          Set(last.balls).isSubset(of: Set(joinedPotBalls)) {
                    carriedReward = last
                } else {
                    carriedReward = nil
                }
            } else {
                carriedReward = nil
            }
        } else {
            reward = nil
            previousReward = nil
            carriedReward = nil
        }
        for index in 0..<count {
            next.playerPoints[index] += deltas[index]
                + (reward?.deltas[index] ?? 0)
                - (previousReward?.deltas[index] ?? 0)
        }
        if let reward {
            next.lastFolkReward = reward
            if let previousReward {
                // 记录口径保留整杆毛额；确认页等增量预览只用本次新增球的净额。
                let previousBalls = Set(previousReward.balls)
                next.lastFolkRewardNet = NineBallFolkReward(
                    balls: reward.balls.filter { !previousBalls.contains($0) },
                    deltas: (0..<4).map { reward.deltas[$0] - previousReward.deltas[$0] }
                )
            } else {
                next.lastFolkRewardNet = reward
            }
        } else if let carriedReward {
            next.lastFolkReward = carriedReward
            next.lastFolkRewardNet = nil
        }
        guard let kindIndex = NineBallChaseKind.allCases.firstIndex(of: chaseKind) else {
            return reject("Invalid event kind")
        }
        next.playerCounts[player][kindIndex] += 1
        if endsRound {
            next.roundNumber = max(1, state.roundNumber) + 1
            next.breakerPlayer = nextBreaker
            next.currentShooter = nextBreaker
            next.folkRewardedBalls = []
        } else {
            next.currentShooter = continuing
            if let reward {
                next.folkRewardedBalls = Array(Set(next.folkRewardedBalls + reward.balls)).sorted()
            }
        }
        if let table {
            next.table = endsRound ? NineBallShotTable(size: table.size)
                : table.play(player: player, balls: balls, changeTurn: true, countsAsShot: chaseKind == .foul)
        }
        return .init(state: next, events: [
            .shotTransferred(player: player, kind: kind, deltas: deltas, payer: resolvedPayer,
                             continuePlayer: continuing, roundBefore: max(1, state.roundNumber),
                             breakerBefore: effectiveBreaker, nextBreaker: nextBreaker,
                             endsRound: endsRound, penaltyName: penaltyName,
                             handoffDoubled: doubled)
        ])
    }

    private func continuousInRange(_ index: Int, _ count: Int) -> Bool { (0..<count).contains(index) }

    private func chaseValue(_ kind: NineBallChaseKind, config: NineBallChaseConfig) -> Int {
        switch kind {
        case .bigGold: config.bigGold
        case .smallGold: config.smallGold
        case .goldenNine: config.goldenNine
        case .normalWin: config.normalWin
        case .ballInHand: config.ballInHand
        case .foul: config.foul
        case .handoff: 0
        }
    }
}

// MARK: - C+ handoff doubling presentation helpers

public extension NineBallChaseState {
    /// 民间追分让杆翻倍总开关（旧配置缺字段为 false）。
    var isHandoffDoubleEnabled: Bool {
        ruleVersion >= 2 && config.ruleFamily == .folk
            && config.handoffDoubleEnabled == true && config.handoffEnabled
    }

    /// 该座位是否为当前有效让杆的接杆人（同一轮、同一连续访问、仍在击球）。
    func hasPendingHandoff(for recipient: Int) -> Bool {
        guard isHandoffDoubleEnabled,
              let from = pendingHandoffFrom, let to = pendingHandoffTo,
              (0..<playerCount).contains(from), (0..<playerCount).contains(to), from != to,
              pendingHandoffRound == roundNumber, to == recipient,
              currentShooter == recipient else { return false }
        return true
    }

    /// 让杆人座位（存在有效挂起时）。
    var activeHandoffPayer: Int? {
        guard let to = currentShooter, hasPendingHandoff(for: to) else { return nil }
        return pendingHandoffFrom
    }

    /// 面板按钮上的获胜预览分：接杆人有效挂起时显示翻倍后的实得总额，
    /// 否则显示常规应付总额（与鸿蒙 `previewWinPoints` 同口径）。
    func previewWinPoints(player: Int, kind: NineBallChaseKind) -> Int {
        guard kind.endsRack, (0..<playerCount).contains(player) else { return 0 }
        let base: Int
        switch kind {
        case .bigGold: base = config.bigGold
        case .smallGold: base = config.smallGold
        case .goldenNine: base = config.goldenNine
        case .normalWin: base = config.normalWin
        default: return 0
        }
        let allPay = kind == .bigGold || kind == .goldenNine
            || (kind == .smallGold && config.smallGoldAllPay)
        let regular = base * (allPay ? max(1, playerCount - 1) : 1)
        guard hasPendingHandoff(for: player) else { return regular }
        let preview = previewChaseTransfer(player: player, kind: kind)
        if preview.accepted,
           case .chaseTransferred(_, _, let deltas, _, _, _, _, _, let doubled)? = preview.events.first,
           doubled == true, deltas.indices.contains(player), deltas[player] > 0 {
            return deltas[player]
        }
        return regular
    }

    /// 不提交地预览一次只记分转账，供确认弹窗展示翻倍结果。
    func previewChaseTransfer(
        player: Int, kind: NineBallChaseKind, payer: Int? = nil,
        continuePlayer: Int? = nil, handoffInterrupted: Bool = false
    ) -> ReduceResult<NineBallChaseState, NineBallChaseEvent> {
        NineBallChaseReducer().reduce(
            state: self,
            intent: .chaseTransfer(player: player, kind: kind, payer: payer,
                                  continuePlayer: continuePlayer,
                                  handoffInterrupted: handoffInterrupted),
            at: 0
        )
    }
}
