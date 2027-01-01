import Foundation

public struct MahjongSettlementIntent: Equatable, Sendable {
    public var actionType: MahjongActionType
    public var winnerIndexes: [Int]
    public var payerIndexes: [Int]
    public var factor: Int
    public var winnerFactors: [Int]?
    public var kongKind: MahjongKongKind?
    public var paymentMode: MahjongPaymentMode?
    public var manualDeltas: [Int]?
    public var sourceIndex: Int?
    public var winKind: MahjongWinKind?
    public var linkKong: Bool
    public var refundEntryIds: [String]?
    public var seatIndex: Int?
    public var seatName: String?
    public var note: String
    public var operationId: String?

    public init(
        actionType: MahjongActionType,
        winnerIndexes: [Int] = [],
        payerIndexes: [Int] = [],
        factor: Int = 0,
        winnerFactors: [Int]? = nil,
        kongKind: MahjongKongKind? = nil,
        paymentMode: MahjongPaymentMode? = nil,
        manualDeltas: [Int]? = nil,
        sourceIndex: Int? = nil,
        winKind: MahjongWinKind? = nil,
        linkKong: Bool = false,
        refundEntryIds: [String]? = nil,
        seatIndex: Int? = nil,
        seatName: String? = nil,
        note: String = "",
        operationId: String? = nil
    ) {
        self.actionType = actionType
        self.winnerIndexes = winnerIndexes
        self.payerIndexes = payerIndexes
        self.factor = factor
        self.winnerFactors = winnerFactors
        self.kongKind = kongKind
        self.paymentMode = paymentMode
        self.manualDeltas = manualDeltas
        self.sourceIndex = sourceIndex
        self.winKind = winKind
        self.linkKong = linkKong
        self.refundEntryIds = refundEntryIds
        self.seatIndex = seatIndex
        self.seatName = seatName
        self.note = note
        self.operationId = operationId
    }
}

public struct MahjongReduceResult: Equatable, Sendable {
    public let accepted: Bool
    public let state: MahjongSessionState
    public let entry: MahjongLedgerEntry?
    public let reason: String?

    public static func reject(_ state: MahjongSessionState, _ reason: String) -> MahjongReduceResult {
        MahjongReduceResult(accepted: false, state: state, entry: nil, reason: reason)
    }

    public static func accept(_ state: MahjongSessionState, entry: MahjongLedgerEntry? = nil) -> MahjongReduceResult {
        MahjongReduceResult(accepted: true, state: state, entry: entry, reason: nil)
    }
}

/// Recent unlinked kong entries by `seatIndex` at the tail of the current hand (contiguous kongs by this seat).
public func recentMahjongKongs(_ session: MahjongSessionState, seatIndex: Int) -> [MahjongLedgerEntry] {
    guard seatIndex >= 0, seatIndex < session.scores.count else { return [] }
    let usedIds = Set(session.ledger.flatMap { ($0.refundEntryIds ?? []) + ($0.linkedKongIds ?? []) })
    var collected: [MahjongLedgerEntry] = []
    for entry in session.ledger.reversed() {
        guard entry.handNumber == session.handNumber else { break }
        if entry.actionType == .seatChange { continue }
        guard entry.actionType == .kong,
              entry.winnerIndexes == [seatIndex],
              !usedIds.contains(entry.id) else { break }
        collected.append(entry)
    }
    return collected
}

private func mahjongKongKindFanValue(_ setup: MahjongSetupResult, kind: MahjongKongKind?) -> Int {
    guard setup.tableOptions.kongMode == .fan else { return 0 }
    let rates = setup.tableOptions.kongs
    let idx: Int
    switch kind {
    case .exposed, .none: idx = 0
    case .added: idx = 1
    case .concealed: idx = 2
    }
    return idx < rates.count ? rates[idx] : 0
}

private func mahjongKongFanBreakdown(_ session: MahjongSessionState, seatIndex: Int) -> (bonus: Int, entryIds: [String]) {
    guard session.setup.tableOptions.kongMode == .fan else { return (0, []) }
    let usedIds = Set(session.ledger.flatMap { ($0.refundEntryIds ?? []) + ($0.linkedKongIds ?? []) })
    var total = 0
    var entryIds: [String] = []
    for entry in session.ledger where entry.handNumber == session.handNumber && entry.actionType == .kong {
        guard entry.winnerIndexes.contains(seatIndex), !usedIds.contains(entry.id) else { continue }
        total += mahjongKongKindFanValue(session.setup, kind: entry.kongKind)
        entryIds.append(entry.id)
    }
    return (total, entryIds)
}

/// Extra kong fan accumulated by `seatIndex` in the current hand when `kongMode == .fan`.
public func mahjongKongFanBonus(_ session: MahjongSessionState, seatIndex: Int) -> Int {
    mahjongKongFanBreakdown(session, seatIndex: seatIndex).bonus
}

private func isMahjongWinAction(_ action: MahjongActionType) -> Bool {
    action == .selfDraw || action == .discardWin
}

/// 下一手庄家判定（对齐鸿蒙 `nextMahjongDealer`）：
/// - 首胡坐庄：按本手第一笔胡牌判定归属，一炮多响由点炮方接庄，单胡由胡牌者接庄；
/// - 流局：`stayOnDraw` 为真时连庄，否则下家坐庄（不再被血战首庄规则覆盖）；
/// - 庄胡连庄：只有庄家本手胡牌才连庄。
public func nextMahjongDealer(
    _ session: MahjongSessionState,
    actionType: MahjongActionType,
    existingHandWinners: [Int],
    newWinners: [Int],
    payers: [Int] = []
) -> Int {
    let count = clampMahjongPlayerCount(session.setup.playerCount)
    let current = session.dealerIndex
    let rotated = (current + 1) % count
    let rule = session.setup.dealerRule
    let stay = rule == .dealerWinOrDrawStays
    let stayOnDraw = session.setup.tableOptions.stayOnDraw

    var combinedWinners: [Int] = []
    for index in existingHandWinners + newWinners where !combinedWinners.contains(index) {
        combinedWinners.append(index)
    }

    if rule == .firstWin {
        let priorWin = session.ledger.first {
            $0.handNumber == session.handNumber && isMahjongWinAction($0.actionType)
        }
        let winners: [Int]
        let firstPayer: Int?
        if let priorWin {
            winners = priorWin.winnerIndexes
            firstPayer = priorWin.payerIndexes.first
        } else {
            winners = combinedWinners
            firstPayer = payers.first
        }
        if winners.count > 1 {
            // 一炮多响：由点炮方接庄。
            return firstPayer ?? rotated
        }
        if let winner = winners.first {
            return winner
        }
    }

    if actionType == .draw && stayOnDraw { return current }
    if stay && actionType != .draw && combinedWinners.contains(current) { return current }
    return rotated
}

public struct MahjongReducer: Sendable {
    public init() {}

    public func record(
        _ state: MahjongSessionState,
        intent: MahjongSettlementIntent,
        now: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) -> MahjongReduceResult {
        guard !state.finished else { return .reject(state, "match_finished") }
        let count = clampMahjongPlayerCount(state.setup.playerCount)
        guard state.scores.count == count else { return .reject(state, "invalid_state") }

        let entryId = intent.operationId.flatMap { $0.isEmpty ? nil : $0 } ?? "\(now)-\(state.ledger.count)"
        if state.ledger.contains(where: { $0.id == entryId }) {
            return .reject(state, "duplicate_operation")
        }

        let caps = mahjongCapabilities(state.setup.ruleset)
        let activeSeats = mahjongSeatIndexes(count).filter { !caps.continueAfterWin || !state.currentHandWinnerIndexes.contains($0) }

        switch intent.actionType {
        case .seatChange:
            return handleSeatChange(state, intent: intent, entryId: entryId, now: now, count: count)
        case .draw:
            return handleDraw(state, intent: intent, entryId: entryId, now: now, count: count)
        case .adjustment, .notenPenalty, .flowerPigPenalty:
            return handleManualOrPenalty(state, intent: intent, entryId: entryId, now: now, count: count, activeSeats: activeSeats)
        case .kongRefund:
            return handleKongRefund(state, intent: intent, entryId: entryId, now: now, count: count, caps: caps)
        case .kong:
            return handleKong(state, intent: intent, entryId: entryId, now: now, count: count, activeSeats: activeSeats)
        case .selfDraw:
            return handleSelfDraw(state, intent: intent, entryId: entryId, now: now, count: count, activeSeats: activeSeats, caps: caps)
        case .discardWin:
            return handleDiscardWin(state, intent: intent, entryId: entryId, now: now, count: count, activeSeats: activeSeats, caps: caps)
        case .transfer:
            return handleTransfer(state, intent: intent, entryId: entryId, now: now, count: count)
        }
    }

    public func undo(_ state: MahjongSessionState) -> MahjongReduceResult {
        guard !state.finished, !state.ledger.isEmpty else {
            return .reject(state, "empty_ledger")
        }
        let remaining = Array(state.ledger.dropLast())
        var initialSetup = state.setup
        initialSetup.playerNames = state.initialPlayerNames
        let restored = restore(setup: initialSetup, ledger: remaining, initialPlayerNames: state.initialPlayerNames)
        guard restored.accepted else { return restored }
        var next = restored.state
        next.setup.tableOptions.color = state.setup.tableOptions.color
        if next.roundLimitReached {
            next.roundLimitAcknowledged = state.roundLimitAcknowledged
        }
        return .accept(next)
    }

    public func restore(
        setup: MahjongSetupResult,
        ledger: [MahjongLedgerEntry],
        initialPlayerNames: [String]? = nil
    ) -> MahjongReduceResult {
        var baseSetup = normalizeMahjongSetup(setup)
        if let initial = initialPlayerNames, initial.count == baseSetup.playerCount {
            baseSetup.playerNames = initial
        }
        var current = createMahjongSession(baseSetup)
        for entry in ledger {
            let intent = MahjongSettlementIntent(
                actionType: entry.actionType,
                winnerIndexes: entry.winnerIndexes,
                payerIndexes: entry.payerIndexes,
                factor: entry.factor,
                winnerFactors: entry.winnerFactors,
                kongKind: entry.kongKind,
                paymentMode: entry.paymentMode,
                manualDeltas: (entry.actionType == .adjustment || entry.actionType == .notenPenalty || entry.actionType == .flowerPigPenalty) ? entry.deltas : nil,
                sourceIndex: entry.sourceIndex,
                winKind: entry.winKind,
                linkKong: !(entry.linkedKongIds ?? []).isEmpty,
                refundEntryIds: entry.refundEntryIds,
                seatIndex: entry.seatAssignment?.seatIndex,
                seatName: entry.seatAssignment?.name,
                note: entry.note,
                operationId: entry.id
            )
            let step = record(current, intent: intent, now: entry.timestamp)
            guard step.accepted else { return step }
            current = step.state
        }
        return .accept(current)
    }

    public func finish(_ state: MahjongSessionState) -> MahjongReduceResult {
        guard !state.finished else { return .reject(state, "already_finished") }
        var next = state
        next.finished = true
        return .accept(next)
    }

    // MARK: - Action Handlers

    private func handleSeatChange(
        _ state: MahjongSessionState,
        intent: MahjongSettlementIntent,
        entryId: String,
        now: Int64,
        count: Int
    ) -> MahjongReduceResult {
        guard let seatIndex = intent.seatIndex,
              seatIndex >= 0, seatIndex < count,
              let rawName = intent.seatName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawName.isEmpty,
              state.setup.playerNames[seatIndex] != rawName else {
            return .reject(state, "invalid_seat_change")
        }
        let deltas = Array(repeating: 0, count: count)
        var next = state
        next.setup.playerNames[seatIndex] = rawName
        let entry = MahjongLedgerEntry(
            id: entryId,
            timestamp: now,
            actionType: .seatChange,
            handNumber: state.handNumber,
            roundOrdinal: state.roundOrdinal,
            dealerIndex: state.dealerIndex,
            dealerStreak: state.dealerStreak,
            baseScore: state.setup.baseScore,
            deltas: deltas,
            scoresAfter: state.scores,
            zeroSum: true,
            completesHand: false,
            seatAssignment: MahjongSeatAssignment(seatIndex: seatIndex, name: rawName),
            note: intent.note
        )
        next.ledger.append(entry)
        return .accept(next, entry: entry)
    }

    private func handleDraw(
        _ state: MahjongSessionState,
        intent: MahjongSettlementIntent,
        entryId: String,
        now: Int64,
        count: Int
    ) -> MahjongReduceResult {
        let deltas = Array(repeating: 0, count: count)
        let nextDealer = nextMahjongDealer(
            state,
            actionType: .draw,
            existingHandWinners: state.currentHandWinnerIndexes,
            newWinners: []
        )
        let dealerChanged = nextDealer != state.dealerIndex
        let nextRoundOrdinal = state.roundOrdinal + (dealerChanged ? 1 : 0)
        let nextStreak = dealerChanged ? 0 : (state.dealerStreak + 1)

        var next = state
        next.handNumber = state.handNumber + 1
        next.roundOrdinal = nextRoundOrdinal
        next.dealerIndex = nextDealer
        next.dealerStreak = nextStreak
        next.currentHandWinnerIndexes = []
        next.lastDeltas = deltas
        next.setup.seatWinds = mahjongSeatWinds(dealerIndex: nextDealer, playerCount: count)
        if let limit = mahjongRoundLimit(next.setup), nextRoundOrdinal >= limit {
            next.roundLimitReached = true
        }

        let entry = MahjongLedgerEntry(
            id: entryId,
            timestamp: now,
            actionType: .draw,
            handNumber: state.handNumber,
            roundOrdinal: state.roundOrdinal,
            dealerIndex: state.dealerIndex,
            dealerStreak: state.dealerStreak,
            baseScore: state.setup.baseScore,
            deltas: deltas,
            scoresAfter: state.scores,
            zeroSum: true,
            completesHand: true,
            note: intent.note
        )
        next.ledger.append(entry)
        return .accept(next, entry: entry)
    }

    private func handleManualOrPenalty(
        _ state: MahjongSessionState,
        intent: MahjongSettlementIntent,
        entryId: String,
        now: Int64,
        count: Int,
        activeSeats: [Int]
    ) -> MahjongReduceResult {
        guard let deltas = intent.manualDeltas, deltas.count == count else {
            return .reject(state, "invalid_adjustment")
        }
        guard deltas.allSatisfy({ isWithinInt32($0) }) else {
            return .reject(state, "score_overflow")
        }
        guard deltas.contains(where: { $0 != 0 }) else {
            return .reject(state, "invalid_adjustment")
        }
        var sum = 0
        for delta in deltas {
            let (nextSum, overflow) = sum.addingReportingOverflow(delta)
            if overflow { return .reject(state, "score_overflow") }
            sum = nextSum
        }
        if sum != 0 {
            return .reject(state, intent.actionType == .adjustment ? "not_zero_sum" : "penalty_not_zero_sum")
        }
        if intent.actionType == .notenPenalty || intent.actionType == .flowerPigPenalty {
            for (idx, d) in deltas.enumerated() where d != 0 && !activeSeats.contains(idx) {
                return .reject(state, "inactive_player")
            }
        }
        guard let scoresAfter = applyDeltas(state.scores, deltas) else {
            return .reject(state, "score_overflow")
        }
        let winners = deltas.enumerated().compactMap { $0.element > 0 ? $0.offset : nil }
        let payers = deltas.enumerated().compactMap { $0.element < 0 ? $0.offset : nil }

        var next = state
        next.scores = scoresAfter
        next.lastDeltas = deltas
        let entry = MahjongLedgerEntry(
            id: entryId,
            timestamp: now,
            actionType: intent.actionType,
            handNumber: state.handNumber,
            roundOrdinal: state.roundOrdinal,
            dealerIndex: state.dealerIndex,
            dealerStreak: state.dealerStreak,
            winnerIndexes: winners,
            payerIndexes: payers,
            baseScore: state.setup.baseScore,
            resolvedAmount: 0,
            deltas: deltas,
            scoresAfter: scoresAfter,
            zeroSum: true,
            completesHand: false,
            note: intent.note
        )
        next.ledger.append(entry)
        return .accept(next, entry: entry)
    }

    private func handleKongRefund(
        _ state: MahjongSessionState,
        intent: MahjongSettlementIntent,
        entryId: String,
        now: Int64,
        count: Int,
        caps: MahjongCapabilities
    ) -> MahjongReduceResult {
        guard caps.kongRefund, let ids = intent.refundEntryIds, !ids.isEmpty else {
            return .reject(state, "invalid_refund")
        }
        let uniqueIds = Array(NSOrderedSet(array: ids).compactMap { $0 as? String })
        let alreadyRefunded = Set(state.ledger.flatMap { ($0.refundEntryIds ?? []) + ($0.linkedKongIds ?? []) })
        var deltas = Array(repeating: 0, count: count)

        for targetId in uniqueIds {
            guard !alreadyRefunded.contains(targetId),
                  let target = state.ledger.first(where: { $0.id == targetId }),
                  target.actionType == .kong,
                  target.handNumber == state.handNumber,
                  target.deltas.contains(where: { $0 != 0 }),
                  !target.winnerIndexes.contains(where: { state.currentHandWinnerIndexes.contains($0) }) else {
                return .reject(state, "invalid_refund")
            }
            for i in 0..<count {
                let (sum, ov) = deltas[i].subtractingReportingOverflow(target.deltas[i])
                guard !ov, isWithinInt32(sum) else { return .reject(state, "score_overflow") }
                deltas[i] = sum
            }
        }
        guard deltas.contains(where: { $0 != 0 }), let scoresAfter = applyDeltas(state.scores, deltas) else {
            return .reject(state, "score_overflow")
        }
        var next = state
        next.scores = scoresAfter
        next.lastDeltas = deltas
        let entry = MahjongLedgerEntry(
            id: entryId,
            timestamp: now,
            actionType: .kongRefund,
            handNumber: state.handNumber,
            roundOrdinal: state.roundOrdinal,
            dealerIndex: state.dealerIndex,
            dealerStreak: state.dealerStreak,
            winnerIndexes: deltas.enumerated().compactMap { $0.element > 0 ? $0.offset : nil },
            payerIndexes: deltas.enumerated().compactMap { $0.element < 0 ? $0.offset : nil },
            baseScore: state.setup.baseScore,
            resolvedAmount: 0,
            deltas: deltas,
            scoresAfter: scoresAfter,
            zeroSum: true,
            completesHand: false,
            refundEntryIds: uniqueIds,
            note: intent.note
        )
        next.ledger.append(entry)
        return .accept(next, entry: entry)
    }

    private func handleKong(
        _ state: MahjongSessionState,
        intent: MahjongSettlementIntent,
        entryId: String,
        now: Int64,
        count: Int,
        activeSeats: [Int]
    ) -> MahjongReduceResult {
        guard intent.winnerIndexes.count == 1, let winner = intent.winnerIndexes.first,
              winner >= 0, winner < count else {
            return .reject(state, "invalid_kong")
        }
        guard activeSeats.contains(winner) else {
            return .reject(state, "inactive_player")
        }
        let kind = intent.kongKind ?? .exposed
        let kongMode = state.setup.tableOptions.kongMode
        let kongFanValue = mahjongKongKindFanValue(state.setup, kind: kind)
        let paymentMode: MahjongPaymentMode = intent.paymentMode ?? (kind == .exposed ? .onePayer : .allOpponents)

        var deltas = Array(repeating: 0, count: count)
        var payers: [Int] = []
        var resolvedAmount = 0

        if kongMode == .fixed {
            let rates = state.setup.tableOptions.kongs
            let rateIdx: Int
            switch kind {
            case .exposed: rateIdx = 0
            case .added: rateIdx = 1
            case .concealed: rateIdx = 2
            }
            let multiplier = rateIdx < rates.count ? rates[rateIdx] : 0
            let (amount, ov) = state.setup.baseScore.multipliedReportingOverflow(by: multiplier)
            guard !ov, isWithinInt32(amount) else { return .reject(state, "score_overflow") }
            resolvedAmount = amount

            if paymentMode == .onePayer {
                guard intent.payerIndexes.count == 1, let payer = intent.payerIndexes.first,
                      payer >= 0, payer < count, payer != winner else {
                    return .reject(state, "invalid_kong")
                }
                guard activeSeats.contains(payer) else {
                    return .reject(state, "inactive_player")
                }
                payers = [payer]
            } else {
                payers = activeSeats.filter { $0 != winner }
                guard !payers.isEmpty else { return .reject(state, "invalid_kong") }
            }

            if amount > 0 {
                let (totalGain, ovGain) = amount.multipliedReportingOverflow(by: payers.count)
                guard !ovGain, isWithinInt32(totalGain) else { return .reject(state, "score_overflow") }
                deltas[winner] = totalGain
                for payer in payers {
                    deltas[payer] = -amount
                }
            }
        } else {
            // .none or .fan: record kong with 0 immediate points
            if kind == .exposed, let src = intent.sourceIndex, src >= 0, src < count, src != winner {
                payers = [src]
            }
        }

        guard let scoresAfter = applyDeltas(state.scores, deltas) else {
            return .reject(state, "score_overflow")
        }
        var next = state
        next.scores = scoresAfter
        next.lastDeltas = deltas
        let entry = MahjongLedgerEntry(
            id: entryId,
            timestamp: now,
            actionType: .kong,
            handNumber: state.handNumber,
            roundOrdinal: state.roundOrdinal,
            dealerIndex: state.dealerIndex,
            dealerStreak: state.dealerStreak,
            winnerIndexes: [winner],
            payerIndexes: payers,
            kongKind: kind,
            paymentMode: paymentMode,
            baseScore: state.setup.baseScore,
            factor: 0,
            resolvedAmount: resolvedAmount,
            deltas: deltas,
            scoresAfter: scoresAfter,
            zeroSum: true,
            completesHand: false,
            sourceIndex: kind == .exposed ? (intent.sourceIndex ?? payers.first) : nil,
            note: intent.note,
            kongFanAwarded: kongFanValue > 0 ? kongFanValue : nil
        )
        next.ledger.append(entry)
        return .accept(next, entry: entry)
    }

    private func handleSelfDraw(
        _ state: MahjongSessionState,
        intent: MahjongSettlementIntent,
        entryId: String,
        now: Int64,
        count: Int,
        activeSeats: [Int],
        caps: MahjongCapabilities
    ) -> MahjongReduceResult {
        guard intent.winnerIndexes.count == 1, let winner = intent.winnerIndexes.first,
              winner >= 0, winner < count else {
            return .reject(state, "invalid_self_draw")
        }
        guard activeSeats.contains(winner) else {
            return .reject(state, "inactive_player")
        }
        let rawFactor = intent.factor
        guard rawFactor >= 0, rawFactor <= MahjongContract.maxFanTier else {
            return .reject(state, "invalid_factor")
        }
        if rawFactor < state.setup.minFanToWin {
            return .reject(state, "below_min_fan")
        }
        let payers = activeSeats.filter { $0 != winner }
        guard !payers.isEmpty else { return .reject(state, "invalid_self_draw") }

        let selfMode = state.setup.tableOptions.selfMode
        let selfFan = selfMode == .fan ? 1 : 0
        let kongBreakdown = mahjongKongFanBreakdown(state, seatIndex: winner)
        let kongBonus = kongBreakdown.bonus
        let baseFactor = rawFactor + selfFan
        let effectiveFan = min(MahjongContract.maxFanTier, baseFactor + kongBonus)
        guard let weight = mahjongFanWeight(state.setup.fanModel, factor: effectiveFan, cap: state.setup.cap) else {
            return .reject(state, "score_overflow")
        }
        let (baseWin, ovBase) = state.setup.baseScore.multipliedReportingOverflow(by: weight)
        guard !ovBase, isWithinInt32(baseWin) else { return .reject(state, "score_overflow") }
        let extraBase = selfMode == .base ? state.setup.baseScore : 0
        let (perOpponentBase, ovExtra) = baseWin.addingReportingOverflow(extraBase)
        guard !ovExtra, isWithinInt32(perOpponentBase) else { return .reject(state, "score_overflow") }

        var deltas = Array(repeating: 0, count: count)
        var totalGain = 0
        for payer in payers {
            let mult = mahjongDealerMultiplier(setup: state.setup, dealerIndex: state.dealerIndex, winnerIndex: winner, payerIndex: payer)
            let (pay, ovPay) = perOpponentBase.multipliedReportingOverflow(by: mult)
            guard !ovPay, isWithinInt32(pay) else { return .reject(state, "score_overflow") }
            deltas[payer] = -pay
            let (nextGain, ovGain) = totalGain.addingReportingOverflow(pay)
            guard !ovGain, isWithinInt32(nextGain) else { return .reject(state, "score_overflow") }
            totalGain = nextGain
        }
        deltas[winner] = totalGain

        guard let scoresAfter = applyDeltas(state.scores, deltas) else {
            return .reject(state, "score_overflow")
        }

        let newHandWinners = state.currentHandWinnerIndexes + [winner]
        let handComplete = !caps.continueAfterWin || newHandWinners.count >= count - 1
        var next = state
        next.scores = scoresAfter
        next.lastDeltas = deltas
        if handComplete {
            let nextDealer = nextMahjongDealer(state, actionType: .selfDraw, existingHandWinners: state.currentHandWinnerIndexes, newWinners: [winner], payers: payers)
            let dealerChanged = nextDealer != state.dealerIndex
            next.handNumber = state.handNumber + 1
            next.roundOrdinal = state.roundOrdinal + (dealerChanged ? 1 : 0)
            next.dealerIndex = nextDealer
            next.dealerStreak = dealerChanged ? 0 : (state.dealerStreak + 1)
            next.currentHandWinnerIndexes = []
            next.setup.seatWinds = mahjongSeatWinds(dealerIndex: nextDealer, playerCount: count)
            if let limit = mahjongRoundLimit(next.setup), next.roundOrdinal >= limit {
                next.roundLimitReached = true
            }
        } else {
            next.currentHandWinnerIndexes = newHandWinners
        }

        let entry = MahjongLedgerEntry(
            id: entryId,
            timestamp: now,
            actionType: .selfDraw,
            handNumber: state.handNumber,
            roundOrdinal: state.roundOrdinal,
            dealerIndex: state.dealerIndex,
            dealerStreak: state.dealerStreak,
            winnerIndexes: [winner],
            payerIndexes: payers,
            baseScore: state.setup.baseScore,
            factor: rawFactor,
            capUsed: state.setup.cap,
            fanModelUsed: state.setup.fanModel,
            resolvedAmount: perOpponentBase,
            deltas: deltas,
            scoresAfter: scoresAfter,
            zeroSum: true,
            completesHand: handComplete,
            winKind: intent.winKind == .flower ? .flower : .normal,
            note: intent.note,
            winFanBreakdowns: [
                MahjongWinFanBreakdown(
                    winnerIndex: winner,
                    baseFactor: baseFactor,
                    kongFactor: kongBonus,
                    kongEntryIds: kongBreakdown.entryIds
                )
            ]
        )
        next.ledger.append(entry)
        return .accept(next, entry: entry)
    }

    private func handleDiscardWin(
        _ state: MahjongSessionState,
        intent: MahjongSettlementIntent,
        entryId: String,
        now: Int64,
        count: Int,
        activeSeats: [Int],
        caps: MahjongCapabilities
    ) -> MahjongReduceResult {
        if state.setup.selfDrawOnly {
            return .reject(state, "self_draw_only")
        }
        guard intent.payerIndexes.count == 1, let payer = intent.payerIndexes.first,
              payer >= 0, payer < count else {
            return .reject(state, "invalid_discard_win")
        }
        guard activeSeats.contains(payer) else {
            return .reject(state, "inactive_player")
        }
        // Sort winners clockwise from payer so multi-winner ordering is deterministic
        let uniqueWinners = Array(Set(intent.winnerIndexes)).sorted { a, b in
            ((a - payer + count) % count) < ((b - payer + count) % count)
        }
        guard !uniqueWinners.isEmpty, uniqueWinners.count < activeSeats.count else {
            return .reject(state, "invalid_discard_win")
        }
        if uniqueWinners.contains(payer) {
            return .reject(state, "invalid_players")
        }
        if !uniqueWinners.allSatisfy({ activeSeats.contains($0) }) {
            return .reject(state, "inactive_player")
        }
        if uniqueWinners.count > 1 && !state.setup.allowMultiWinner {
            return .reject(state, "multi_winner_unsupported")
        }

        var deltas = Array(repeating: 0, count: count)
        var resolvedFactors = Array(repeating: 0, count: count)
        var winBreakdowns: [MahjongWinFanBreakdown] = []
        var maxWinAmount = 0

        for winner in uniqueWinners {
            let rawFactor: Int
            if let wf = intent.winnerFactors, winner < wf.count {
                rawFactor = wf[winner]
            } else {
                rawFactor = intent.factor
            }
            guard rawFactor >= 0, rawFactor <= MahjongContract.maxFanTier else {
                return .reject(state, "invalid_factor")
            }
            if rawFactor < state.setup.minFanToWin {
                return .reject(state, "below_min_fan")
            }
            resolvedFactors[winner] = rawFactor
            let kongBreakdown = mahjongKongFanBreakdown(state, seatIndex: winner)
            let kongBonus = kongBreakdown.bonus
            winBreakdowns.append(MahjongWinFanBreakdown(
                winnerIndex: winner,
                baseFactor: rawFactor,
                kongFactor: kongBonus,
                kongEntryIds: kongBreakdown.entryIds
            ))
            let effectiveFan = min(MahjongContract.maxFanTier, rawFactor + kongBonus)
            guard let weight = mahjongFanWeight(state.setup.fanModel, factor: effectiveFan, cap: state.setup.cap) else {
                return .reject(state, "score_overflow")
            }
            let mult = mahjongDealerMultiplier(setup: state.setup, dealerIndex: state.dealerIndex, winnerIndex: winner, payerIndex: payer)
            let (basePay, ov1) = state.setup.baseScore.multipliedReportingOverflow(by: weight)
            guard !ov1, isWithinInt32(basePay) else { return .reject(state, "score_overflow") }
            let (pay, ov2) = basePay.multipliedReportingOverflow(by: mult)
            guard !ov2, isWithinInt32(pay) else { return .reject(state, "score_overflow") }

            let (wDelta, ovW) = deltas[winner].addingReportingOverflow(pay)
            let (pDelta, ovP) = deltas[payer].subtractingReportingOverflow(pay)
            guard !ovW, !ovP, isWithinInt32(wDelta), isWithinInt32(pDelta) else {
                return .reject(state, "score_overflow")
            }
            deltas[winner] = wDelta
            deltas[payer] = pDelta
            maxWinAmount = max(maxWinAmount, pay)
        }

        // Handle linkKong: ROB reverses prior ADDED kong; AFTER in Sichuan redistributes recent kongs of payer clockwise
        var linkedKongIds: [String]? = nil
        let winKind = intent.winKind ?? .normal
        if intent.linkKong {
            let prior = recentMahjongKongs(state, seatIndex: payer)
            if winKind == .rob, let lastKong = prior.first, lastKong.kongKind == .added {
                linkedKongIds = [lastKong.id]
                for i in 0..<count {
                    let (adj, ov) = deltas[i].subtractingReportingOverflow(lastKong.deltas[i])
                    guard !ov, isWithinInt32(adj) else { return .reject(state, "score_overflow") }
                    deltas[i] = adj
                }
            } else if winKind == .after, caps.continueAfterWin, !prior.isEmpty {
                let totalKongGain = prior.reduce(0) { $0 + $1.deltas[payer] }
                if totalKongGain > 0 {
                    linkedKongIds = prior.map(\.id)
                    let baseShare = totalKongGain / uniqueWinners.count
                    let remainder = totalKongGain % uniqueWinners.count
                    for (idx, winner) in uniqueWinners.enumerated() {
                        let share = baseShare + (idx < remainder ? 1 : 0)
                        let (wNext, ovW) = deltas[winner].addingReportingOverflow(share)
                        let (pNext, ovP) = deltas[payer].subtractingReportingOverflow(share)
                        guard !ovW, !ovP, isWithinInt32(wNext), isWithinInt32(pNext) else {
                            return .reject(state, "score_overflow")
                        }
                        deltas[winner] = wNext
                        deltas[payer] = pNext
                    }
                }
            }
        }

        guard let scoresAfter = applyDeltas(state.scores, deltas) else {
            return .reject(state, "score_overflow")
        }

        let newHandWinners = state.currentHandWinnerIndexes + uniqueWinners
        let handComplete = !caps.continueAfterWin || newHandWinners.count >= count - 1
        var next = state
        next.scores = scoresAfter
        next.lastDeltas = deltas
        if handComplete {
            let nextDealer = nextMahjongDealer(state, actionType: .discardWin, existingHandWinners: state.currentHandWinnerIndexes, newWinners: uniqueWinners, payers: [payer])
            let dealerChanged = nextDealer != state.dealerIndex
            next.handNumber = state.handNumber + 1
            next.roundOrdinal = state.roundOrdinal + (dealerChanged ? 1 : 0)
            next.dealerIndex = nextDealer
            next.dealerStreak = dealerChanged ? 0 : (state.dealerStreak + 1)
            next.currentHandWinnerIndexes = []
            next.setup.seatWinds = mahjongSeatWinds(dealerIndex: nextDealer, playerCount: count)
            if let limit = mahjongRoundLimit(next.setup), next.roundOrdinal >= limit {
                next.roundLimitReached = true
            }
        } else {
            next.currentHandWinnerIndexes = newHandWinners
        }

        let entry = MahjongLedgerEntry(
            id: entryId,
            timestamp: now,
            actionType: .discardWin,
            handNumber: state.handNumber,
            roundOrdinal: state.roundOrdinal,
            dealerIndex: state.dealerIndex,
            dealerStreak: state.dealerStreak,
            winnerIndexes: uniqueWinners,
            payerIndexes: [payer],
            baseScore: state.setup.baseScore,
            factor: resolvedFactors[uniqueWinners[0]],
            winnerFactors: resolvedFactors,
            capUsed: state.setup.cap,
            fanModelUsed: state.setup.fanModel,
            resolvedAmount: maxWinAmount,
            deltas: deltas,
            scoresAfter: scoresAfter,
            zeroSum: true,
            completesHand: handComplete,
            winKind: winKind,
            linkedKongIds: linkedKongIds,
            note: intent.note,
            winFanBreakdowns: winBreakdowns
        )
        next.ledger.append(entry)
        return .accept(next, entry: entry)
    }

    private func handleTransfer(
        _ state: MahjongSessionState,
        intent: MahjongSettlementIntent,
        entryId: String,
        now: Int64,
        count: Int
    ) -> MahjongReduceResult {
        guard intent.winnerIndexes.count == 1, intent.payerIndexes.count == 1,
              let receiver = intent.winnerIndexes.first, let sender = intent.payerIndexes.first,
              receiver >= 0, receiver < count, sender >= 0, sender < count, receiver != sender,
              intent.factor > 0, isWithinInt32(intent.factor) else {
            return .reject(state, "invalid_transfer")
        }
        var deltas = Array(repeating: 0, count: count)
        deltas[receiver] = intent.factor
        deltas[sender] = -intent.factor
        guard let scoresAfter = applyDeltas(state.scores, deltas) else {
            return .reject(state, "score_overflow")
        }
        var next = state
        next.scores = scoresAfter
        next.lastDeltas = deltas
        let entry = MahjongLedgerEntry(
            id: entryId,
            timestamp: now,
            actionType: .transfer,
            handNumber: state.handNumber,
            roundOrdinal: state.roundOrdinal,
            dealerIndex: state.dealerIndex,
            dealerStreak: state.dealerStreak,
            winnerIndexes: [receiver],
            payerIndexes: [sender],
            baseScore: state.setup.baseScore,
            factor: intent.factor,
            resolvedAmount: intent.factor,
            deltas: deltas,
            scoresAfter: scoresAfter,
            zeroSum: true,
            completesHand: false,
            note: intent.note
        )
        next.ledger.append(entry)
        return .accept(next, entry: entry)
    }

    private func applyDeltas(_ scores: [Int], _ deltas: [Int]) -> [Int]? {
        guard scores.count == deltas.count else { return nil }
        var result: [Int] = []
        result.reserveCapacity(scores.count)
        for i in 0..<scores.count {
            let (next, overflow) = scores[i].addingReportingOverflow(deltas[i])
            guard !overflow, isWithinInt32(next) else { return nil }
            result.append(next)
        }
        return result
    }

    private func isWithinInt32(_ value: Int) -> Bool {
        value >= MahjongContract.minScore && value <= MahjongContract.maxScore
    }
}
