import Foundation

extension NineBallChaseReducer {
    /// Computes one complete transfer. SessionCore owns the single atomic undo frame.
    func transfer(
        state: NineBallChaseState,
        player: Int,
        kind: NineBallChaseKind,
        payer: Int?,
        continuePlayer: Int?
    ) -> ReduceResult<NineBallChaseState, NineBallChaseEvent> {
        let players = 0..<state.playerCount
        guard players.contains(player) else { return .rejected(state: state, reason: "Invalid player") }
        if let payer, !players.contains(payer) { return .rejected(state: state, reason: "Invalid payer") }
        if let continuePlayer, !players.contains(continuePlayer) { return .rejected(state: state, reason: "Invalid continuing player") }
        guard kind != .ballInHand else { return .rejected(state: state, reason: "Ball in hand is included in a foul; use handoff for a non-scoring operation") }

        var next = state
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

        switch kind {
        case .bigGold:
            guard player == state.breakerPlayer else { return .rejected(state: state, reason: "Big gold requires the rack breaker") }
            allOthersPay(state.config.bigGold)
        case .goldenNine:
            allOthersPay(state.config.goldenNine)
        case .smallGold:
            if state.config.smallGoldAllPay {
                allOthersPay(state.config.smallGold)
            } else {
                let payingPlayer = payer ?? state.breakerPlayer
                guard payingPlayer != player else { return .rejected(state: state, reason: "Small gold winner cannot be the rack breaker; correct the breaker") }
                resolvedPayer = payingPlayer
                breakerBefore = payingPlayer
                pay(payingPlayer, player, state.config.smallGold)
            }
        case .normalWin:
            let payingPlayer = payer ?? (player + state.playerCount - 1) % state.playerCount
            guard payingPlayer != player else { return .rejected(state: state, reason: "Winner cannot pay themselves") }
            resolvedPayer = payingPlayer
            pay(payingPlayer, player, state.config.normalWin)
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
        case .ballInHand:
            return .rejected(state: state, reason: "Unsupported legacy event")
        }

        guard deltas.reduce(0, +) == 0 else { return .rejected(state: state, reason: "Unbalanced transfer") }
        for index in players { next.playerPoints[index] += deltas[index] }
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
        } else {
            next.currentShooter = receiver
        }
        if let table = state.table {
            next.table = kind.endsRack ? NineBallShotTable(size: table.size)
                : table.play(player: player, balls: [], changeTurn: true, countsAsShot: kind == .foul)
        }
        return .init(state: next, events: [
            .chaseTransferred(player: player, kind: kind, deltas: deltas, payer: resolvedPayer,
                              continuePlayer: receiver, roundBefore: state.roundNumber,
                              breakerBefore: breakerBefore, nextBreaker: next.breakerPlayer)
        ])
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
        blackGold: Bool, endRack: Bool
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
        if joinPrevious {
            guard let current = table, let before = current.beforeLastPot(player: player) else {
                return reject("Rack context changed")
            }
            let joined = (current.lastPot ?? []) + [9]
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

        var deltas = Array(repeating: 0, count: 4)
        var resolvedPayer: Int?
        var continuing: Int?
        var effectiveBreaker = state.breakerPlayer
        func nextSeat(_ index: Int) -> Int { (index + 1) % count }
        func transfer(_ from: Int, _ to: Int) {
            deltas[from] -= value
            deltas[to] += value
        }
        switch chaseKind {
        case .bigGold:
            guard player == state.breakerPlayer else { return reject("Big gold requires the rack breaker") }
            for other in 0..<count where other != player { transfer(other, player) }
        case .goldenNine:
            for other in 0..<count where other != player { transfer(other, player) }
        case .smallGold:
            if state.config.smallGoldAllPay {
                for other in 0..<count where other != player { transfer(other, player) }
            } else {
                let paying = payer ?? state.breakerPlayer
                guard paying != player else { return reject("Small gold winner cannot be the rack breaker; correct the breaker") }
                resolvedPayer = paying
                effectiveBreaker = paying
                transfer(paying, player)
            }
        case .normalWin:
            let paying = payer ?? (player + count - 1) % count
            guard paying != player else { return reject("Payer cannot be the winner") }
            resolvedPayer = paying
            transfer(paying, player)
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
        for index in 0..<count { next.playerPoints[index] += deltas[index] }
        guard let kindIndex = NineBallChaseKind.allCases.firstIndex(of: chaseKind) else {
            return reject("Invalid event kind")
        }
        next.playerCounts[player][kindIndex] += 1
        if endsRound {
            next.roundNumber = max(1, state.roundNumber) + 1
            next.breakerPlayer = nextBreaker
            next.currentShooter = nextBreaker
        } else {
            next.currentShooter = continuing
        }
        if let table {
            next.table = endsRound ? NineBallShotTable(size: table.size)
                : table.play(player: player, balls: balls, changeTurn: true, countsAsShot: chaseKind == .foul)
        }
        return .init(state: next, events: [
            .shotTransferred(player: player, kind: kind, deltas: deltas, payer: resolvedPayer,
                             continuePlayer: continuing, roundBefore: max(1, state.roundNumber),
                             breakerBefore: effectiveBreaker, nextBreaker: nextBreaker,
                             endsRound: endsRound, penaltyName: penaltyName)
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
