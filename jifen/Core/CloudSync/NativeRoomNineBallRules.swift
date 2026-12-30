import Foundation
import RecordCore
import ScoreCore

struct NineBallRoomRules: SpecialtyRules {
    let game = "nine_ball"
    let codec = "s2.nine-ball.v1"

    private func envelope(_ root: RoomFields) -> RoomSessionEnvelope? {
        guard let native = root["native"]?.objectValue, let names = root["names"]?.arrayValue, names.count == 4,
              names.allSatisfy({ guard let name = $0.stringValue else { return false }; return !name.isEmpty && name.count <= 128 }) else { return nil }
        return RoomSessionEnvelope(native, game: game, schema: 46, bodyKey: "session", settingsKey: "labels")
    }

    func match(_ root: RoomFields) -> NineBallChaseState? {
        guard let env = envelope(root), var state = Self.decode(env.state),
              let names = root["names"]?.arrayValue?.compactMap(\.stringValue) else { return nil }
        state.playerNames = names
        return state
    }

    /// Penalty rules live in room labels on HarmonyOS (`labels.penaltyRules`).
    func penaltyRules(_ root: RoomFields) -> NineBallPenaltyRules? {
        guard let fields = envelope(root)?.settings["penaltyRules"]?.objectValue else { return nil }
        return RoomSessionEnvelope.decode(NineBallPenaltyRules.self, fields)?.normalized
    }

    func canBlackNine(_ root: RoomFields, player: Int) -> Bool {
        guard let env = envelope(root), let state = Self.decode(env.state),
              (0..<state.playerCount).contains(player) else { return false }
        let rules = penaltyRules(root)
        if state.isTournament || state.config.ruleFamily == .tournament || rules?.black == false { return false }
        if state.ruleVersion <= 1 { return true }
        if player != state.breakerPlayer { return false }
        let timeline = env.body["intentTimeline"]?.arrayValue ?? []
        for row in timeline.reversed() {
            // Only chase intents carry eventKind; SetBreaker/DeltaTotal keep the
            // generated intent kind and must not masquerade as the last chase event.
            guard let intent = row["intent"]?.objectValue,
                  let kind = intent["eventKind"]?.stringValue, !kind.isEmpty else { continue }
            return intent["endRack"]?.boolValue == true || ["normal_win", "small_gold", "big_gold", "golden_nine"].contains(kind)
        }
        return env.settings["blockedBlackNineRack"]?.roomInt != state.roundNumber
    }

    func seed(_ setup: SportsSetupResult, at: Int) -> RoomFields? {
        guard case .nineBall(let active, let rawConfig)? = setup.billiardsConfiguration(for: .nineBall) else { return nil }
        // Co-scoring transports scoring events only; shot tracking stays local.
        var config = rawConfig
        // Co-scoring transports scoring events only; shot tracking and folk bonuses stay local.
        config.shotBallCount = nil
        config.folkRules = nil
        let names = (0..<4).map { index in active.indices.contains(index) ? String(active[index].prefix(128)) : "P\(index + 1)" }
        let initial = NineBallChaseState.initial(config: config, playerCount: active.count, playerNames: names,
                                                  ruleVersion: min(3, max(1, setup.nineBallRuleVersion ?? 3)),
                                                  breakerPlayer: setup.nineBallBreakerPlayer ?? 0)
        guard let state = Self.encode(initial) else { return nil }
        var labels = RoomSessionEnvelope.cueLabels(names[0], names[1])
        Self.storePenaltyRules(config.penaltyRules, in: &labels)
        let native = RoomSessionEnvelope(game: game, codec: codec, schema: 46, family: "S2_DUAL_SIDE_EVENT",
            reducer: "s2/nine_ball_chase", bodyKey: "session", settingsKey: "labels", state: state,
            settings: labels).payload
        return ["native": .object(native), "names": .array(names.map(CoScoreJSON.string))]
    }

    static func blockedBlackNineRack(_ actions: [CoScoreJSON], round: Int) -> Int? {
        guard let last = actions.last(where: { isChaseActionCode($0["description"]?.stringValue) }),
              last["roundNumber"]?.roomInt == round else { return nil }
        return round
    }

    static func isChaseActionCode(_ code: String?) -> Bool {
        guard let code else { return false }
        if code == "nine_ball_penalty_foul" { return true }
        if code.hasPrefix("nine_ball_transfer_") || code.hasPrefix("nine_ball_tournament_") { return true }
        return code.hasPrefix("nine_ball_") && code.contains("_actor_")
    }

    private static func storePenaltyRules(_ rules: NineBallPenaltyRules?, in labels: inout RoomFields) {
        guard let rules, let encoded = RoomSessionEnvelope.encode(rules.normalized) else { return }
        labels["penaltyRules"] = .object(encoded)
    }

    func boardSeed(_ value: NineBallChaseState, playerNames: [String], startedAt: Int,
                   actions: [CoScoreJSON]) -> RoomFields? {
        var value = value
        value.config.shotBallCount = nil
        value.config.folkRules = nil
        value.table = nil
        guard let state = Self.encode(value) else { return nil }
        let names = (0..<4).map { index in
            let name = playerNames.indices.contains(index) ? String(playerNames[index].prefix(128)) : ""
            return name.isEmpty ? "P\(index + 1)" : name
        }
        var labels = RoomSessionEnvelope.cueLabels(names[0], names[1])
        labels["startedAt"] = .n(startedAt)
        labels["baseActions"] = .array(actions)
        // Mirror HarmonyOS captureSpecialtyRoom: a local chase action already
        // used this rack, so black nine stays blocked until the rack advances.
        if let blocked = Self.blockedBlackNineRack(actions, round: value.roundNumber) {
            labels["blockedBlackNineRack"] = .n(blocked)
        }
        Self.storePenaltyRules(value.config.penaltyRules, in: &labels)
        let native = RoomSessionEnvelope(game: game, codec: codec, schema: 46, family: "S2_DUAL_SIDE_EVENT",
            reducer: "s2/nine_ball_chase", bodyKey: "session", settingsKey: "labels", state: state, settings: labels)
        return ["native": .object(native.payload), "names": .array(names.map(CoScoreJSON.string))]
    }

    func revisionKey(_ root: RoomFields, action: SpecialtyAction) -> CoScoreJSON? {
        guard let env = envelope(root), let v = Self.decode(env.state) else { return nil }
        switch action {
        case .nineBall where v.ruleVersion > 1, .nineBallPenalty, .sport("breaker", _, _):
            var key: [CoScoreJSON] = [.n(v.roundNumber), .n(v.breakerPlayer), env.settings["resetRevision"] ?? .null]
            if case .nineBall(_, let index, _, _, _) = action,
               NineBallChaseKind.allCases.indices.contains(index), NineBallChaseKind.allCases[index].endsRack,
               let payer = v.activeHandoffPayer, let recipient = v.currentShooter {
                key += [.n(payer), .n(recipient)]
            }
            return .array(key)
        default:
            return env.settings["resetRevision"]
        }
    }

    func timelineUnreadable(_ root: RoomFields) -> Bool {
        guard let env = envelope(root) else { return true }
        return !env.cueTimelineReadable { before, command, at in Self.replay(before, command, at) }
    }

    func project(_ root: RoomFields) -> SpecialtyProjection? {
        guard let env = envelope(root), let state = Self.decode(env.state), let namesRaw = root["names"]?.arrayValue else { return nil }
        let names = namesRaw.prefix(state.playerCount).compactMap(\.stringValue)
        var buttons: [SpecialtyControl] = []
        for seat in names.indices {
            for kind in state.scoringKinds {
                if kind == .bigGold && state.usesRackRules && seat != state.breakerPlayer { continue }
                guard let event = NineBallChaseKind.allCases.firstIndex(of: kind) else { continue }
                let description = NSLocalizedString("nine_ball_" + kind.rawValue, comment: "")
                buttons.append(.init(label: "\(names[seat]) · \(description)", action: .nineBall(seat: seat, event: event, payer: nil, next: nil)))
            }
        }
        let active = Array(state.playerPoints.prefix(state.playerCount))
        let players = state.playerCount > 2
        let leaders = active.indices.filter { active[$0] == active.max() }
        let winner = leaders.count == 1 ? "\(players ? "player" : "team")_\(leaders[0])" : "draw"
        let sport: [String: ScoreboardDisplayValue] = [
            "chasePlayerPoints": .integers(state.playerPoints), "chasePlayerCounts": .integersArrays(state.playerCounts),
            "chaseLeftCounts": .integers(state.playerCounts[0]), "chaseRightCounts": .integers(state.playerCounts[1]),
            "chasePlayerCount": .integer(state.playerCount), "chasePlayerNames": .strings(names),
            "chaseRuleVersion": .integer(state.ruleVersion), "chaseRuleFamily": .string(state.config.ruleFamily.rawValue),
            "chaseSmallGoldAllPay": .boolean(state.config.smallGoldAllPay), "chaseRackFouls": .integers(state.rackFouls),
            "chaseRoundNumber": .integer(state.roundNumber), "chaseBreakerPlayer": .integer(state.breakerPlayer),
            "chaseCurrentShooter": .integer(state.currentShooter ?? state.breakerPlayer),
            "chaseGoldRetainsBreak": .boolean(state.config.goldRetainsBreak), "chasePointScheme": .string(state.config.pointScheme.rawValue),
            "chaseFolkBreakRule": .string(state.config.effectiveFolkBreakRule.rawValue),
            "chaseBreakRule": .string(state.config.breakRule.rawValue), "chaseHandoffEnabled": .boolean(state.config.handoffEnabled),
            "chaseHandoffDoubleEnabled": .boolean(state.config.handoffDoubleEnabled == true),
            "chasePendingHandoffFrom": .integer(state.pendingHandoffFrom ?? -1),
            "chasePendingHandoffTo": .integer(state.pendingHandoffTo ?? -1),
            "chasePendingHandoffRound": .integer(state.pendingHandoffRound ?? -1),
            "chaseTotalRacks": .integer(state.config.totalRacks), "multiGridColumns": .integer(state.playerCount),
            "chasePenaltyRules": .string((penaltyRules(root) ?? state.config.penaltyRules)?.jsonString ?? ""),
            "chasePoints": .integerMap(["big_gold":state.config.bigGold, "small_gold":state.config.smallGold,
                "golden_nine":state.config.goldenNine, "normal_win":state.config.normalWin,
                "ball_in_hand":state.config.ballInHand, "foul":state.config.foul, "third_foul":state.config.thirdFoul])
        ]
        return .init(names: names, scores: active, sport: sport, finished: state.finished, usesPlayers: players,
                     controls: buttons, winner: winner, manualEnd: root["earlyFinishManually"]?.boolValue == true)
    }

    func apply(_ action: SpecialtyAction, to root: RoomFields, at: Int) -> RoomFields? {
        guard var env = envelope(root), let before = Self.decode(env.state), !before.finished else { return nil }
        var result = root
        switch action {
        case .sport("reset", _, _):
            guard let next = Self.replay(env.state, ["kind": .string("ResetScores")], at) else { return nil }
            env.resetCue(next, at: at)
            env.settings.removeValue(forKey: "blockedBlackNineRack")
            result.removeValue(forKey: "earlyFinishManually")
        case .sport("finish", _, _), .sport("settle_match", _, _):
            let manualEnd: Bool
            if case .sport("finish", _, _) = action { manualEnd = true } else { manualEnd = false }
            // The cue replay has no Finish intent. Android requires this flag to
            // reconstruct the terminal state. The outer flag distinguishes settle from early exit.
            env.settings["manualEnd"] = .bool(true)
            var next = env.state
            next["finished"] = .bool(true)
            guard env.advanceCue(nil, state: next, at: at, finished: true, replay: Self.replay) else { return nil }
            result["earlyFinishManually"] = .bool(manualEnd)
        case .rename(let seat, let name):
            let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(128))
            guard (0..<before.playerCount).contains(seat), !name.isEmpty,
                  var names = result["names"]?.arrayValue else { return nil }
            names[seat] = .string(name)
            result["names"] = .array(names)
        default:
            if case .nineBallPenalty(let seat, _, _, let blackNine, _, let gold, _) = action {
                guard !before.isTournament,
                      !gold || (before.config.ruleFamily != .tournament && penaltyRules(root)?.blackGold != false),
                      !blackNine || canBlackNine(root, player: seat) else { return nil }
            }
            guard let wire = Self.makeIntent(action, before: before), let next = Self.replay(env.state, wire, at),
                  env.advanceCue(wire, state: next, at: at, finished: next["finished"]?.boolValue == true, replay: Self.replay) else { return nil }
        }
        result["native"] = .object(env.payload)
        return result
    }

    static func action(_ intent: NineBallChaseIntent, in state: NineBallChaseState, penaltyName: String? = nil,
                       blackGold: Bool = false, endRack: Bool = false) -> SpecialtyAction? {
        func event(_ seat: Int, _ kind: NineBallChaseKind, payer: Int? = nil, next: Int? = nil,
                   interrupted: Bool = false) -> SpecialtyAction? {
            guard let index = NineBallChaseKind.allCases.firstIndex(of: kind) else { return nil }
            return .nineBall(seat: seat, event: index, payer: payer, next: next, interrupted: interrupted)
        }
        switch intent {
        case .chaseEvent(let seat, let kind), .tournamentEvent(let seat, let kind):
            return event(seat, kind)
        case .chaseTransfer(let seat, let kind, let payer, let next, let interrupted):
            return event(seat, kind, payer: payer, next: next, interrupted: interrupted ?? false)
        case .checkedChaseTransfer(let seat, let kind, let payer, let next, let round, let breaker, let interrupted)
            where round == state.roundNumber && breaker == state.breakerPlayer:
            return event(seat, kind, payer: payer, next: next, interrupted: interrupted ?? false)
        case .checkedTournamentEvent(let seat, let kind, let round, let breaker)
            where round == state.roundNumber && breaker == state.breakerPlayer:
            return event(seat, kind)
        case .checkedSetBreaker(let seat, let round, let breaker)
            where round == state.roundNumber && breaker == state.breakerPlayer:
            return .sport("breaker", seat, 0)
        case .setBreaker(let seat): return .sport("breaker", seat, 0)
        case .penaltyFoul(let seat, let amount, let receiver, let blackNine):
            return .nineBallPenalty(seat: seat, amount: amount, receiver: receiver.rawValue, blackNine: blackNine,
                                    name: penaltyName, blackGold: blackGold, endRack: endRack)
        case .deltaTotal(let seat, let delta): return .score(seat: seat, delta: delta)
        case .resetScores: return .sport("reset", 0, 0)
        case .finishMatch: return .sport("finish", 0, 0)
        default: return nil
        }
    }

    private static func makeIntent(_ action: SpecialtyAction, before: NineBallChaseState) -> RoomFields? {
        switch action {
        case .nineBallPenalty(let seat, let amount, let receiverRaw, let blackNine, let name, let gold, let endRack):
            guard (0..<before.playerCount).contains(seat), (1...99).contains(amount), !before.isTournament,
                  let receiver = NineBallPenaltyReceiver(rawValue: receiverRaw),
                  receiver != .opposite || before.playerCount == 4,
                  !blackNine || !before.usesRackRules || seat == before.breakerPlayer else { return nil }
            var row: RoomFields = [
                "kind": .string(before.usesRackRules ? "ChaseTransfer" : "ChaseEvent"),
                "side": .string(seat == 0 ? "LEFT" : "RIGHT"),
                "eventKind": .string("foul"), "playerIndex": .n(seat),
                "expectedRoundNumber": .n(before.roundNumber),
                "expectedBreakerPlayer": .n(before.breakerPlayer),
                "penaltyAmount": .n(amount), "penaltyReceiver": .string(receiver.rawValue),
                "blackNine": .bool(blackNine)
            ]
            if gold { row["blackGold"] = .bool(true) }
            if endRack { row["endRack"] = .bool(true) }
            if let name, !name.isEmpty { row["penaltyName"] = .string(String(name.prefix(64))) }
            return row
        case .nineBall(let seat, let index, let payer, let next, let interrupted):
            guard (0..<before.playerCount).contains(seat), NineBallChaseKind.allCases.indices.contains(index) else { return nil }
            let kind = NineBallChaseKind.allCases[index]
            guard before.scoringKinds.contains(kind) else { return nil }
            let name = before.isTournament ? "TournamentEvent" : before.usesRackRules ? "ChaseTransfer" : "ChaseEvent"
            var row: RoomFields = ["kind": .string(name), "side": .string(seat == 0 ? "LEFT" : "RIGHT"),
                                   "eventKind": .string(kind.rawValue), "playerIndex": .n(seat)]
            if before.usesRackRules {
                row["expectedRoundNumber"] = .n(before.roundNumber)
                row["expectedBreakerPlayer"] = .n(before.breakerPlayer)
            }
            if let payer { row["payerPlayer"] = .n(payer) }
            if let next { row["continuePlayer"] = .n(next) }
            // C+ 中途换手标记仅在为 true 时上行，旧端与后端按未知字段忽略。
            if interrupted { row["handoffInterrupted"] = .bool(true) }
            return row
        case .score(let seat, let delta):
            guard (0..<before.playerCount).contains(seat), (-999_999...999_999).contains(delta), delta != 0 else { return nil }
            return ["kind": .string("DeltaTotal"), "side": .string(seat == 0 ? "LEFT" : "RIGHT"),
                    "delta": .n(delta), "playerIndex": .n(seat)]
        case .sport("breaker", let seat, _) where before.usesRackRules && (0..<before.playerCount).contains(seat):
            return ["kind": .string("SetBreaker"), "playerIndex": .n(seat)]
        default: return nil
        }
    }

    func recordActions(_ root: RoomFields) -> [DetailedScoreAction] {
        guard let env = envelope(root) else { return [] }
        let names = root["names"]?.arrayValue?.compactMap(\.stringValue) ?? []
        return env.cueRecordActions { before, command, at in
            guard let step = Self.reduce(before, command, at), let state = Self.encode(step.state, retaining: before) else { return nil }
            var snapshot = step.state
            snapshot.playerNames = names
            let timestamp = Date(timeIntervalSince1970: Double(at) / 1_000)
            return (state, ScoreActionProjector.nineBall(events: step.events, state: snapshot, timestamp: timestamp,
                penaltyName: command["penaltyName"]?.stringValue))
        }
    }

    private static func replay(_ raw: RoomFields, _ wire: RoomFields, _ at: Int) -> RoomFields? {
        guard let reduced = reduce(raw, wire, at) else { return nil }
        var retained = raw
        if wire["kind"]?.stringValue == "ResetScores" { retained.removeValue(forKey: "playerCounts") }
        return encode(reduced.state, retaining: retained)
    }

    private static func reduce(_ raw: RoomFields, _ wire: RoomFields, _ at: Int) -> ReduceResult<NineBallChaseState, NineBallChaseEvent>? {
        guard let state = decode(raw) else { return nil }
        let command: NineBallChaseIntent
        let player = wire["playerIndex"]?.roomInt ?? (wire["side"]?.stringValue == "RIGHT" ? 1 : 0)
        let kind = wire["eventKind"]?.stringValue.flatMap(NineBallChaseKind.init(rawValue:))
        let expectedRound = wire["expectedRoundNumber"]?.roomInt
        let expectedBreaker = wire["expectedBreakerPlayer"]?.roomInt
        guard expectedRound == nil || expectedRound == state.roundNumber,
              expectedBreaker == nil || expectedBreaker == state.breakerPlayer else { return nil }
        let penaltyAmount = wire["penaltyAmount"]?.roomInt
        let penaltyReceiver = wire["penaltyReceiver"]?.stringValue.flatMap(NineBallPenaltyReceiver.init(rawValue:))
        let blackNine = wire["blackNine"]?.boolValue ?? false
        let blackGold = wire["blackGold"]?.boolValue == true
        let endRack = wire["endRack"]?.boolValue == true
        if blackGold || endRack {
            guard state.usesRackRules, !state.isTournament, state.table == nil,
                  wire["kind"]?.stringValue == "ChaseTransfer", kind == .foul,
                  penaltyAmount != nil, blackNine != blackGold else { return nil }
        }
        func penaltyCommand(_ kind: NineBallChaseKind?) -> NineBallChaseIntent? {
            guard let penaltyAmount, kind == .foul, let penaltyReceiver else { return nil }
            return .penaltyFoul(player: player, amount: penaltyAmount, receiver: penaltyReceiver, blackNine: blackNine)
        }
        if penaltyAmount != nil {
            let wireKind = wire["kind"]?.stringValue
            guard wireKind == "ChaseEvent" || wireKind == "ChaseTransfer" else { return nil }
        }
        switch wire["kind"]?.stringValue {
        case "ChaseEvent":
            guard let kind else { return nil }
            if penaltyAmount != nil {
                guard let value = penaltyCommand(kind) else { return nil }
                command = value
            } else {
                command = .chaseEvent(player: player, kind: kind)
            }
        case "ChaseTransfer":
            guard let kind else { return nil }
            if penaltyAmount != nil {
                guard let value = penaltyCommand(kind) else { return nil }
                command = value
            } else {
                command = .chaseTransfer(player: player, kind: kind, payer: wire["payerPlayer"]?.roomInt,
                                         continuePlayer: wire["continuePlayer"]?.roomInt,
                                         handoffInterrupted: wire["handoffInterrupted"]?.boolValue ?? false)
            }
        case "TournamentEvent":
            guard let kind else { return nil }
            command = .tournamentEvent(player: player, kind: kind)
        case "SetBreaker": command = .setBreaker(player: player)
        case "DeltaTotal":
            guard let delta = wire["delta"]?.roomInt, (-999_999...999_999).contains(delta) else { return nil }
            command = .deltaTotal(player: player, delta: delta)
        case "AdminSetTotals":
            guard let left = wire["leftPoints"]?.roomInt, let right = wire["rightPoints"]?.roomInt else { return nil }
            command = .adminSetTotals(left: left, right: right)
        case "ResetScores": command = .resetScores
        default: return nil
        }
        let reduced = NineBallChaseReducer().reduce(state: state, intent: command, at: Int64(at))
        guard reduced.accepted else { return nil }
        guard endRack else { return reduced }
        // A rack-ending foul always passes the break clockwise, regardless of
        // who received the penalty or the winner-breaks setting.
        var next = reduced.state
        guard next.roundNumber < 999_999 else { return nil }
        next.roundNumber += 1
        next.breakerPlayer = (player + 1) % state.playerCount
        next.currentShooter = next.breakerPlayer
        guard case let .chaseTransferred(actor, event, deltas, payer, shooter, round, breaker, _, _) = reduced.events.first else {
            return nil
        }
        return .init(state: next, events: [
            .chaseTransferred(player: actor, kind: event, deltas: deltas, payer: payer,
                              continuePlayer: shooter, roundBefore: round, breakerBefore: breaker,
                              nextBreaker: next.breakerPlayer)
        ])
    }

    private static func decode(_ raw: RoomFields) -> NineBallChaseState? {
        var fields = raw
        // Co-scoring rooms are score-only, matching HarmonyOS state shape.
        fields.removeValue(forKey: "table")
        let version = fields["ruleVersion"]?.roomInt ?? 1
        guard (1...3).contains(version), let left = fields["leftPoints"]?.roomInt, let right = fields["rightPoints"]?.roomInt,
              let leftCounts = fields["leftCounts"], let rightCounts = fields["rightCounts"] else { return nil }
        if fields["playerCount"] == nil { fields["playerCount"] = .n(2) }
        if fields["playerPoints"] == nil { fields["playerPoints"] = .array([.n(left), .n(right), .n(0), .n(0)]) }
        if fields["playerCounts"] == nil { fields["playerCounts"] = .array([leftCounts, rightCounts, .array([]), .array([])]) }
        if var config = fields["config"]?.objectValue {
            config["ruleFamily"] = .string(config["ruleFamily"]?.stringValue?.lowercased() == "tournament" ? "tournament" : "folk")
            config["pointScheme"] = .string(config["pointScheme"]?.stringValue == "1357" ? "1357" : "14710")
            config["breakRule"] = .string(config["breakRule"]?.stringValue?.lowercased() == "alternate" ? "alternate" : "winner")
            fields["config"] = .object(config)
        } else if let config = RoomSessionEnvelope.encode(NineBallChaseConfig(goldenNine: 8)) {
            fields["config"] = .object(config)
        }
        if version == 1 {
            // Legacy reset keeps the current breaker. Transfer sessions use
            // the configured first breaker, defaulting to seat 0 if absent.
            fields["initialBreakerPlayer"] = fields["breakerPlayer"]
        }
        guard let state = RoomSessionEnvelope.decode(NineBallChaseState.self, fields),
              (1...999_999).contains(state.roundNumber),
              state.playerPoints.allSatisfy({ (-1_000_000...1_000_000).contains($0) }),
              state.playerCounts.joined().allSatisfy({ (0...1_000_000).contains($0) }) else { return nil }
        return state
    }

    private static func encode(_ state: NineBallChaseState, retaining previous: RoomFields? = nil) -> RoomFields? {
        guard var fields = RoomSessionEnvelope.encode(state) else { return nil }
        let counts = state.playerCounts.enumerated().map { seat, values in
            let legacyHandoffCount = previous?["playerCounts"]?.arrayValue?[safe: seat]?.arrayValue?[safe: 6]?.roomInt ?? 0
            return values.count == 6 ? values + [legacyHandoffCount] : values
        }
        fields["leftPoints"] = .n(state.leftPoints)
        fields["rightPoints"] = .n(state.rightPoints)
        fields["leftCounts"] = .array(counts[0].map(CoScoreJSON.n))
        fields["rightCounts"] = .array(counts[1].map(CoScoreJSON.n))
        fields["playerCounts"] = .array(counts.map { .array($0.map(CoScoreJSON.n)) })
        fields.removeValue(forKey: "playerNames")
        fields.removeValue(forKey: "sidesSwapped")
        if let originalConfig = previous?["config"] { fields["config"] = originalConfig }
        if let previous, previous["initialBreakerPlayer"] == nil { fields.removeValue(forKey: "initialBreakerPlayer") }
        return fields
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
