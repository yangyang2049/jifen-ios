import Foundation
import RecordCore
import ScoreCore

struct BoxingRoomRules: SpecialtyRules {
    let game = "boxing"
    let codec = "boxing-v1"

    private func envelope(_ root: RoomFields) -> RoomSessionEnvelope? {
        guard let value = RoomSessionEnvelope(root, game: game, schema: 48, bodyKey: "session", settingsKey: "settings"),
              value.body["reducerType"]?.stringValue == "s2/boxing" else { return nil }
        return value
    }

    func seed(_ setup: SportsSetupResult, at: Int) -> RoomFields? {
        let value = BoxingMatchState(leftName: setup.team1Name, rightName: setup.team2Name, maxRounds: setup.maxRounds ?? 3)
        guard let state = encode(value, withRoundLimit: true) else { return nil }
        return RoomSessionEnvelope(game: game, codec: "project-score", schema: 48, family: "S2_DUAL_SIDE_EVENT",
            reducer: "s2/boxing", bodyKey: "session", settingsKey: "settings", state: state,
            settings: ["leftName": .string(value.leftName), "rightName": .string(value.rightName), "startedAt": .n(at),
                       "finishedAt": .n(0), "actions": .array([])]).payload
    }

    func boardSeed(_ value: BoxingMatchState, startedAt: Int, actions: [CoScoreJSON]) -> RoomFields? {
        guard let state = encode(value, withRoundLimit: true) else { return nil }
        return RoomSessionEnvelope(game: game, codec: "project-score", schema: 48, family: "S2_DUAL_SIDE_EVENT",
            reducer: "s2/boxing", bodyKey: "session", settingsKey: "settings", state: state,
            settings: ["leftName": .string(value.leftName), "rightName": .string(value.rightName),
                       "startedAt": .n(startedAt), "finishedAt": .n(0), "actions": .array(actions)]).payload
    }

    func match(_ root: RoomFields) -> BoxingMatchState? {
        envelope(root).flatMap(decode)
    }

    func project(_ root: RoomFields) -> SpecialtyProjection? {
        guard let envelope = envelope(root), let value = decode(envelope) else { return nil }
        let names = [value.leftName, value.rightName]
        let controls = names.enumerated().flatMap { seat, name in
            [-1, 1].map { change in
                SpecialtyControl(label: "\(name) \(change > 0 ? "+1" : "−1")", action: .score(seat: seat, delta: change))
            }
        }
        var sport: [String: ScoreboardDisplayValue] = ["boxingCurrentRound": .integer(value.currentRound)]
        if let limit = envelope.state["maxRounds"]?.roomInt { sport["boxingMaxRounds"] = .integer(limit) }
        return .init(names: names, scores: [value.leftTotal, value.rightTotal],
                     sets: [value.leftRoundsWon, value.rightRoundsWon], sport: sport,
                     finished: value.finished, controls: controls,
                     winner: value.leftTotal == value.rightTotal ? "draw" : value.leftTotal > value.rightTotal ? "team_0" : "team_1",
                     manualEnd: envelope.body["intentTimeline"]?.arrayValue?.last?["intent"]?["kind"]?.stringValue == "FinishMatch")
    }

    func revisionKey(_ root: RoomFields, action: SpecialtyAction) -> CoScoreJSON? {
        switch action {
        case .boxing, .sport("boxing_next_round", _, _), .sport("finish", _, _):
            return envelope(root)?.body["version"]
        default: return nil
        }
    }

    func apply(_ action: SpecialtyAction, to root: RoomFields, at: Int) -> RoomFields? {
        guard var envelope = envelope(root), let before = decode(envelope), !before.finished else { return nil }
        let withRoundLimit = envelope.state["maxRounds"]?.roomInt != nil
        let intent: BoxingMatchIntent
        let wire: RoomFields
        var adjustment = false
        switch action {
        case .rename(let seat, let name) where (0...1).contains(seat):
            let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(128))
            guard !name.isEmpty else { return nil }
            envelope.settings[seat == 0 ? "leftName" : "rightName"] = .string(name)
            return envelope.payload
        case .boxing(let left, let right) where (0...10).contains(left) && (0...10).contains(right):
            intent = .submitRound(left: left, right: right)
            wire = ["kind": .string("SubmitRoundScores"), "leftPoints": .n(left), "rightPoints": .n(right)]
        case .score(let seat, let delta), .sport("boxing_adjust_rounds", let seat, let delta):
            guard (0...1).contains(seat), (-9999...9999).contains(delta), delta != 0 else { return nil }
            let adjustsRounds: Bool
            if case .sport = action { adjustsRounds = true } else { adjustsRounds = false }
            let left = adjustsRounds ? before.leftTotal : max(0, before.leftTotal + (seat == 0 ? delta : 0))
            let right = adjustsRounds ? before.rightTotal : max(0, before.rightTotal + (seat == 1 ? delta : 0))
            let leftRounds = adjustsRounds && seat == 0 ? max(0, before.leftRoundsWon + delta) : before.leftRoundsWon
            let rightRounds = adjustsRounds && seat == 1 ? max(0, before.rightRoundsWon + delta) : before.rightRoundsWon
            intent = .adjust(leftTotal: left, rightTotal: right, currentRound: before.currentRound,
                             leftRoundsWon: leftRounds, rightRoundsWon: rightRounds)
            wire = ["kind": .string("AdminAdjust"), "leftTotal": .n(left), "rightTotal": .n(right), "currentRound": .n(before.currentRound),
                    "leftRoundsWon": .n(leftRounds), "rightRoundsWon": .n(rightRounds)]
            adjustment = true
        case .sport("boxing_next_round", _, _):
            intent = .nextRound
            wire = ["kind": .string("NextRound")]
        case .sport("finish", _, _):
            intent = .finish
            wire = ["kind": .string("FinishMatch")]
        case .sport("reset", _, _):
            guard let state = encode(.init(leftName: before.leftName, rightName: before.rightName, maxRounds: before.maxRounds),
                                     withRoundLimit: withRoundLimit) else { return nil }
            envelope.state = state
            envelope.settings["startedAt"] = .n(at)
            envelope.settings["finishedAt"] = .n(0)
            envelope.settings["actions"] = .array([])
            envelope.advance([[:]], at: at, finished: false, resetWindow: true)
            return envelope.payload
        default: return nil
        }
        let step = BoxingMatchReducer().reduce(state: before, intent: intent, at: Int64(at))
        guard step.accepted, step.state != before else { return nil }
        var next = step.state
        if case .nextRound = intent { next.currentRound = before.currentRound + 1 }
        guard let state = encode(next, withRoundLimit: withRoundLimit) else { return nil }
        envelope.state = state
        envelope.settings["finishedAt"] = .n(next.finished ? at : 0)
        if case .boxing = action {
            envelope.log(["actionType": .string("SET_END"), "team1Score": .n(next.leftTotal), "team2Score": .n(next.rightTotal),
                          "team1SetScore": .n(next.leftRoundsWon), "team2SetScore": .n(next.rightRoundsWon),
                          "roundNumber": .n(before.currentRound), "description": .string("boxing_round_end")], at: at)
        } else if adjustment {
            envelope.log(["actionType": .string("EDIT_SCORE"), "team1Score": .n(next.leftTotal), "team2Score": .n(next.rightTotal),
                          "description": .string("boxing_edit_total")], at: at)
        }
        envelope.advance([wire], at: at, finished: next.finished)
        return envelope.payload
    }

    func recordActions(_ root: RoomFields) -> [DetailedScoreAction] {
        guard let env = envelope(root) else { return [] }
        return env.cueRecordActions { raw, wire, at in
            var working = env
            working.state = raw
            guard let before = decode(working) else { return nil }
            let intent: BoxingMatchIntent
            let recordType: DetailedScoreActionType?
            let code: String?
            switch wire["kind"]?.stringValue {
            case "SubmitRoundScores":
                guard let left = wire["leftPoints"]?.roomInt, let right = wire["rightPoints"]?.roomInt,
                      (0...10).contains(left), (0...10).contains(right) else { return nil }
                intent = .submitRound(left: left, right: right); recordType = .setFinished; code = "boxing_round_end"
            case "AddRoundPoints":
                guard let points = wire["points"]?.roomInt, (1...9999).contains(points) else { return nil }
                intent = .addPoints(side: wire["side"]?.stringValue == "RIGHT" ? .right : .left, points: points)
                recordType = .scoreChanged; code = "boxing_round_points"
            case "AdminAdjust":
                guard let left = wire["leftTotal"]?.roomInt, let right = wire["rightTotal"]?.roomInt,
                      let round = wire["currentRound"]?.roomInt, let leftWins = wire["leftRoundsWon"]?.roomInt,
                      let rightWins = wire["rightRoundsWon"]?.roomInt else { return nil }
                intent = .adjust(leftTotal: left, rightTotal: right, currentRound: round, leftRoundsWon: leftWins, rightRoundsWon: rightWins)
                recordType = .stateChanged; code = "boxing_edit_total"
            case "NextRound": intent = .nextRound; recordType = nil; code = nil
            case "FinishMatch": intent = .finish; recordType = .matchFinished; code = "game_end"
            default: return nil
            }
            let step = BoxingMatchReducer().reduce(state: before, intent: intent, at: Int64(at))
            guard step.accepted else { return nil }
            var next = step.state
            if case .nextRound = intent { next.currentRound = before.currentRound + 1 }
            guard let encoded = encode(next, withRoundLimit: raw["maxRounds"] != nil) else { return nil }
            let actions: [DetailedScoreAction] = recordType.map { type in
                [.init(type: type, epochMilliseconds: Int64(at), scores: [next.leftTotal, next.rightTotal],
                       setScores: [next.leftRoundsWon, next.rightRoundsWon], roundNumber: before.currentRound, operationCode: code)]
            } ?? []
            return (encoded, actions)
        }
    }

    private func decode(_ envelope: RoomSessionEnvelope) -> BoxingMatchState? {
        let state = envelope.state
        guard let left = envelope.settings["leftName"]?.stringValue, let right = envelope.settings["rightName"]?.stringValue,
              let l = state["leftTotal"]?.roomInt, let r = state["rightTotal"]?.roomInt,
              let leftRounds = state["leftRoundsWon"]?.roomInt, let rightRounds = state["rightRoundsWon"]?.roomInt,
              let round = state["currentRound"]?.roomInt, (1...999_999).contains(round),
              let finished = state["finished"]?.boolValue,
              [l, r, leftRounds, rightRounds].allSatisfy({ (0...1_000_000).contains($0) }) else { return nil }
        let limit = state["maxRounds"]?.roomInt ?? 1_000_000
        guard (1...1_000_000).contains(limit) else { return nil }
        return .init(leftName: left, rightName: right, maxRounds: limit, leftTotal: l, rightTotal: r,
                     leftRoundsWon: leftRounds, rightRoundsWon: rightRounds, currentRound: round, finished: finished)
    }

    private func encode(_ state: BoxingMatchState, withRoundLimit: Bool) -> RoomFields? {
        guard var result = RoomSessionEnvelope.encode(state) else { return nil }
        for field in ["leftName", "rightName", "sidesSwapped"] { result.removeValue(forKey: field) }
        if !withRoundLimit { result.removeValue(forKey: "maxRounds") }
        return result
    }
}
