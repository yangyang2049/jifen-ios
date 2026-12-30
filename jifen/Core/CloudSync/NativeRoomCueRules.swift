import Foundation
import RecordCore
import ScoreCore

/// The Android cue codecs carry versioned actor IDs so the record can correlate each replay entry.
extension RoomSessionEnvelope {
    mutating func advanceCue(_ intent: RoomFields?, state next: RoomFields, at: Int, finished: Bool,
                             replay: (RoomFields, RoomFields, Int) -> RoomFields?) -> Bool {
        guard let version = body["version"]?.roomInt, var entries = body["intentTimeline"]?.arrayValue,
              entries.count <= 256 else { return false }
        if let intent {
            entries.append(.object(["actorId": .string("co-scoring:\(version + 1)"), "at": .n(at), "intent": .object(intent)]))
        }
        if entries.count > 256 {
            let oldest = entries.removeFirst()
            guard let seed = body["replaySeedState"]?.objectValue, let command = oldest["intent"]?.objectValue,
                  let time = oldest["at"]?.roomInt, let advanced = replay(seed, command, time) else { return false }
            body["replaySeedState"] = .object(advanced)
        }
        body["version"] = .n(version + 1)
        body["status"] = .string(finished ? "FINISHED" : "LIVE")
        body["intentTimeline"] = .array(entries)
        body["state"] = .object(next)
        state = next
        return true
    }

    /// True when every retained operation replays from the seed. A room written
    /// by a newer peer can still expose a readable snapshot while its timeline
    /// contains an operation this build cannot explain.
    func cueTimelineReadable(_ replay: (RoomFields, RoomFields, Int) -> RoomFields?) -> Bool {
        guard let seed = body["replaySeedState"]?.objectValue, let timeline = body["intentTimeline"]?.arrayValue else { return false }
        var state = seed
        for entry in timeline {
            guard let intent = entry["intent"]?.objectValue, let at = entry["at"]?.roomInt,
                  let next = replay(state, intent, at) else { return false }
            state = next
        }
        return true
    }

    func cueRecordActions(
        replay: (RoomFields, RoomFields, Int) -> (state: RoomFields, actions: [DetailedScoreAction])?
    ) -> [DetailedScoreAction] {
        guard var seed = body["replaySeedState"]?.objectValue, let timeline = body["intentTimeline"]?.arrayValue else { return [] }
        var actions: [DetailedScoreAction] = []
        for entry in timeline {
            guard let intent = entry["intent"]?.objectValue, let at = entry["at"]?.roomInt,
                  let next = replay(seed, intent, at) else { break }
            seed = next.state
            actions.append(contentsOf: next.actions)
        }
        return actions
    }

    mutating func resetCue(_ start: RoomFields, at: Int) {
        settings["resetRevision"] = .n((body["version"]?.roomInt ?? 0) + 1)
        settings["manualEnd"] = .bool(false)
        settings.removeValue(forKey: "baseActions")
        state = start
        advance([[:]], at: at, finished: false, resetWindow: true)
    }

    static func cueLabels(_ left: String, _ right: String, title: String? = nil) -> RoomFields {
        var labels: RoomFields = ["leftName": .string(String(left.prefix(128))), "rightName": .string(String(right.prefix(128))),
                                  "manualEnd": .bool(false)]
        if let title { labels["title"] = .string(title) }
        return labels
    }
}

struct CueRoomRules: SpecialtyRules {
    let game: String
    private var isEightBall: Bool { game == "eight_ball" }
    var codec: String { isEightBall ? "s2.eight-ball.v1" : "s2.snooker.v1" }
    private var schema: Int { isEightBall ? 44 : 42 }
    private static let snookerStages: [SnookerStage] = [.red, .color, .yellow, .green, .brown, .blue, .pink, .black, .complete]

    private func envelope(_ root: RoomFields) -> RoomSessionEnvelope? {
        RoomSessionEnvelope(root, game: game, schema: schema, bodyKey: "session", settingsKey: "labels")
    }

    func eightBallMatch(_ root: RoomFields) -> EightBallState? {
        envelope(root).flatMap { Self.decodeEight($0.state) }
    }

    func snookerMatch(_ root: RoomFields) -> SnookerState? {
        envelope(root).flatMap { Self.decodeSnooker($0.state) }
    }

    func snookerHistoryRows(_ root: RoomFields) -> [CoScoreJSON] {
        let base = envelope(root)?.settings["baseActions"]?.arrayValue ?? []
        return base + CoScoringBoardActionRows.encode(recordActions(root))
    }

    func labels(_ root: RoomFields) -> (left: String, right: String, title: String?)? {
        guard let settings = envelope(root)?.settings,
              let left = settings["leftName"]?.stringValue,
              let right = settings["rightName"]?.stringValue else { return nil }
        return (left, right, settings["title"]?.stringValue)
    }

    func timelineUnreadable(_ root: RoomFields) -> Bool {
        guard let env = envelope(root) else { return true }
        if isEightBall {
            return !env.cueTimelineReadable { before, command, at in Self.replayEight(before, command, at) }
        }
        return !env.cueTimelineReadable { before, command, at in Self.replaySnooker(before, command, at) }
    }

    func seed(_ setup: SportsSetupResult, at: Int) -> RoomFields? {
        let state: RoomFields?
        if isEightBall {
            guard case .eightBall(let target, let handicap, let beneficiary, _)? = setup.billiardsConfiguration(for: .eightBall) else { return nil }
            state = Self.encodeEight(.initial(targetPoints: target, handicapRacks: handicap, handicapBeneficiary: beneficiary))
        } else {
            guard case .snooker(let frames, let firstBreaker)? = setup.billiardsConfiguration(for: .snooker) else { return nil }
            var initial = SnookerState.initial(striker: firstBreaker, maxFrames: frames)
            initial.doubles = setup.snookerPair(firstBreaker: firstBreaker)
            state = Self.encodeSnooker(initial)
        }
        guard let state else { return nil }
        return RoomSessionEnvelope(game: game, codec: codec, schema: schema, family: "S2_DUAL_SIDE_EVENT",
            reducer: "s2/" + game, bodyKey: "session", settingsKey: "labels", state: state,
            settings: RoomSessionEnvelope.cueLabels(setup.team1Name, setup.team2Name, title: ScoreboardMatchTitlePolicy.sanitize(setup.matchTitle))).payload
    }

    func boardSeed(_ value: EightBallState, left: String, right: String, startedAt: Int,
                   actions: [CoScoreJSON]) -> RoomFields? {
        guard let state = Self.encodeEight(value) else { return nil }
        return boardSeed(state, left: left, right: right, title: nil, startedAt: startedAt, actions: actions)
    }

    func boardSeed(_ value: SnookerState, left: String, right: String, title: String?, startedAt: Int,
                   actions: [CoScoreJSON]) -> RoomFields {
        boardSeed(Self.encodeSnooker(value), left: left, right: right, title: title, startedAt: startedAt, actions: actions)
    }

    private func boardSeed(_ state: RoomFields, left: String, right: String, title: String?, startedAt: Int,
                           actions: [CoScoreJSON]) -> RoomFields {
        var labels = RoomSessionEnvelope.cueLabels(left, right, title: ScoreboardMatchTitlePolicy.sanitize(title))
        labels["startedAt"] = .n(startedAt)
        labels["baseActions"] = .array(actions)
        return RoomSessionEnvelope(game: game, codec: codec, schema: schema, family: "S2_DUAL_SIDE_EVENT",
            reducer: "s2/" + game, bodyKey: "session", settingsKey: "labels", state: state, settings: labels).payload
    }

    func revisionKey(_ root: RoomFields, action: SpecialtyAction) -> CoScoreJSON? {
        guard !isEightBall, let env = envelope(root) else { return nil }
        switch action {
        case .snookerUndo:
            return env.body["version"]
        case .snooker, .sport("pot", _, _), .sport("foul", _, _), .sport("foul_continue", _, _), .sport("handover", _, _):
            return .array([env.state["currentFrame"] ?? .null, env.state["strikerIsLeft"] ?? .null, env.state["frameCompletePending"] ?? .null])
        default:
            return env.state["currentFrame"]
        }
    }

    func project(_ root: RoomFields) -> SpecialtyProjection? {
        guard let env = envelope(root), let left = env.settings["leftName"]?.stringValue,
              let right = env.settings["rightName"]?.stringValue else { return nil }
        let names = [left, right]
        if isEightBall {
            guard let state = Self.decodeEight(env.state) else { return nil }
            let controls = names.enumerated().flatMap { seat, name in
                [SpecialtyControl(label: "\(name) +1", action: .sport("rack", seat, 1)),
                 SpecialtyControl(label: "\(name) −1", action: .score(seat: seat, delta: -1))]
            }
            return .init(names: names, scores: [state.leftPoints, state.rightPoints],
                         sport: ["eightBallTargetRacks": .integer(state.targetPoints), "eightBallHandicapRacks": .integer(state.handicapRacks),
                                 "eightBallHandicapBeneficiary": .string(state.handicapBeneficiary == .left ? "team1" : state.handicapBeneficiary == .right ? "team2" : "none"),
                                 "team0ScreenSide": .string(state.sidesSwapped ? "right" : "left")],
                         finished: state.finished, controls: controls, winner: Self.winner([state.leftPoints,state.rightPoints]),
                         manualEnd: env.settings["manualEnd"]?.boolValue == true)
        }
        guard let state = Self.decodeSnooker(env.state) else { return nil }
        let side = state.striker == .left ? 0 : 1
        var buttons: [SpecialtyControl]
        if state.frameCompletePending {
            buttons = [.init(label: NSLocalizedString("snooker_next_frame", comment: ""), action: .sport("next_frame", side, 0))]
        } else {
            buttons = (1...7).map { .init(label: "\(NSLocalizedString("snooker_record_pot", comment: "")) \($0)", action: .sport("pot", side, $0)) }
            buttons += (4...7).map { .init(label: "\(NSLocalizedString("snooker_foul_button", comment: "")) \($0)", action: .sport("foul", side, $0)) }
            buttons.append(.init(label: NSLocalizedString("snooker_handover", comment: ""), action: .sport("handover", side, 0)))
            buttons += names.enumerated().map { seat, name in
                .init(label: "\(NSLocalizedString("snooker_settle_frame", comment: "")) · \(name)", action: .sport("settle", seat, 0))
            }
        }
        var sport: [String: ScoreboardDisplayValue] = [
            "servingTeam": .string("team_\(side)"), "currentSet": .integer(state.currentFrame),
            "snookerMaxFrames": .integer(state.maxFrames), "snookerLeftBreak": .integer(state.leftBreak), "snookerRightBreak": .integer(state.rightBreak),
            "redBallsRemaining": .integer(state.redBallsRemaining),
            "nextBallStage": .integer(Self.snookerStages.firstIndex(of: state.nextBallStage) ?? 0)
        ]
        if let pair = state.doubles {
            SnookerDisplayRoster(pair: pair, state: state).write(to: &sport)
            sport["team0ScreenSide"] = .string(state.sidesSwapped ? "right" : "left")
        }
        if let title = env.settings["title"]?.stringValue { sport["matchTitle"] = .string(title) }
        return .init(names: names, scores: [state.leftScore,state.rightScore], sets: [state.leftFrames,state.rightFrames],
                     sport: sport, finished: state.finished, controls: buttons,
                     winner: Self.winner(state.leftFrames + state.rightFrames > 0 ? [state.leftFrames,state.rightFrames] : [state.leftScore,state.rightScore]),
                     manualEnd: env.settings["manualEnd"]?.boolValue == true)
    }

    func apply(_ action: SpecialtyAction, to root: RoomFields, at: Int) -> RoomFields? {
        guard var env = envelope(root) else { return nil }
        if case .rename(let seat, let name) = action {
            let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(128))
            guard (0...1).contains(seat), !name.isEmpty, env.state["finished"]?.boolValue != true else { return nil }
            env.settings[seat == 0 ? "leftName" : "rightName"] = .string(name)
            return env.payload
        }
        if case .roomTitle(let title) = action, !isEightBall, env.state["finished"]?.boolValue != true {
            env.settings["title"] = ScoreboardMatchTitlePolicy.sanitize(title).map(CoScoreJSON.string)
            return env.payload
        }
        if isEightBall {
            guard let before = Self.decodeEight(env.state), !before.finished else { return nil }
            let wire: RoomFields
            switch action {
            case .score(let seat, let delta):
                guard (0...1).contains(seat), (-99...99).contains(delta), delta != 0 else { return nil }
                let side: MatchSide = seat == 0 ? .left : .right
                guard before.canAdjustRacks(side: side, delta: delta) else { return nil }
                wire = ["kind": .string("AdminAdjustScore"),
                    "leftPoints": .n(before.leftPoints + (seat == 0 ? delta : 0)),
                    "rightPoints": .n(before.rightPoints + (seat == 1 ? delta : 0))]
            case .sport("rack", let seat, _) where (0...1).contains(seat):
                wire = ["kind": .string("AddRack"), "side": .string(seat == 0 ? "LEFT" : "RIGHT")]
            case .sport("pot_ball", let seat, let ball) where (0...1).contains(seat):
                wire = ["kind": .string("ApplyPot"), "side": .string(seat == 0 ? "LEFT" : "RIGHT"), "ballIndex": .n(ball)]
            case .sport("exchange", _, _):
                wire = ["kind": .string("ExchangeSides")]
            case .sport("finish", _, _):
                env.settings["manualEnd"] = .bool(true)
                var next = env.state
                next["finished"] = .bool(true)
                return env.advanceCue(nil, state: next, at: at, finished: true, replay: Self.replayEight) ? env.payload : nil
            case .sport("reset", _, _):
                guard let next = Self.encodeEight(.initial(targetPoints: before.targetPoints, handicapRacks: before.handicapRacks,
                                                         handicapBeneficiary: before.handicapBeneficiary)) else { return nil }
                env.resetCue(next, at: at)
                return env.payload
            default: return nil
            }
            guard let next = Self.replayEight(env.state, wire, at),
                  env.advanceCue(wire, state: next, at: at, finished: next["finished"]?.boolValue == true, replay: Self.replayEight) else { return nil }
        } else {
            guard let before = Self.decodeSnooker(env.state), !before.finished else { return nil }
            if case .snookerUndo(let expectedVersion) = action {
                guard env.body["version"]?.roomInt == expectedVersion,
                      let timeline = env.body["intentTimeline"]?.arrayValue,
                      !timeline.isEmpty,
                      let seed = env.body["replaySeedState"]?.objectValue else { return nil }
                var remaining = timeline
                remaining.removeLast()
                var replayed = seed
                for entry in remaining {
                    guard let intent = entry["intent"]?.objectValue, let at = entry["at"]?.roomInt,
                          let next = Self.replaySnooker(replayed, intent, at) else { return nil }
                    replayed = next
                }
                env.body["version"] = .n(expectedVersion + 1)
                env.body["status"] = .string("LIVE")
                env.body["intentTimeline"] = .array(remaining)
                env.state = replayed
                env.body["state"] = .object(replayed)
                return env.payload
            }
            if case .sport("reset", _, _) = action {
                env.resetCue(Self.encodeSnooker(.initial(striker: before.firstBreaker, maxFrames: before.maxFrames)), at: at)
                return env.payload
            }
            guard let wire = Self.snookerWire(action, before: before), let next = Self.replaySnooker(env.state, wire, at),
                  env.advanceCue(wire, state: next, at: at, finished: next["finished"]?.boolValue == true, replay: Self.replaySnooker) else { return nil }
            if case .sport("finish", _, _) = action { env.settings["manualEnd"] = .bool(true) }
        }
        return env.payload
    }

    func recordActions(_ root: RoomFields) -> [DetailedScoreAction] {
        guard let env = envelope(root) else { return [] }
        return env.cueRecordActions { before, command, at in
            let stamp = Date(timeIntervalSince1970: Double(at) / 1_000)
            if isEightBall {
                guard let result = Self.reduceEight(before, command, at), let state = Self.encodeEight(result.state) else { return nil }
                return (state, ScoreActionProjector.eightBall(events: result.events, state: result.state, timestamp: stamp))
            }
            guard let result = Self.reduceSnooker(before, command, at) else { return nil }
            return (Self.encodeSnooker(result.step.state), ScoreActionProjector.snooker(intent: result.intent, events: result.step.events,
                state: result.step.state, timestamp: stamp))
        }
    }

    private static func winner(_ scores: [Int]) -> String {
        scores[0] == scores[1] ? "draw" : scores[0] > scores[1] ? "team_0" : "team_1"
    }

    private static func decodeEight(_ raw: RoomFields) -> EightBallState? {
        var value = raw
        switch raw["handicapBeneficiary"]?.stringValue {
        case "team1": value["handicapBeneficiary"] = .string("left")
        case "team2": value["handicapBeneficiary"] = .string("right")
        default: value.removeValue(forKey: "handicapBeneficiary")
        }
        guard let state = RoomSessionEnvelope.decode(EightBallState.self, value), (1...99).contains(state.targetPoints),
              (0...99).contains(state.leftPoints), (0...99).contains(state.rightPoints), (0..<state.targetPoints).contains(state.handicapRacks),
              state.leftCounts.count == 15, state.rightCounts.count == 15,
              (state.leftCounts + state.rightCounts).allSatisfy({ (0...9999).contains($0) }) else { return nil }
        return state
    }

    private static func encodeEight(_ state: EightBallState) -> RoomFields? {
        guard var wire = RoomSessionEnvelope.encode(state) else { return nil }
        wire["handicapBeneficiary"] = .string(state.handicapBeneficiary == .left ? "team1" : state.handicapBeneficiary == .right ? "team2" : "none")
        return wire
    }

    private static func replayEight(_ raw: RoomFields, _ wire: RoomFields, _ at: Int) -> RoomFields? {
        reduceEight(raw, wire, at).flatMap { encodeEight($0.state) }
    }

    private static func reduceEight(_ raw: RoomFields, _ wire: RoomFields, _ at: Int) -> ReduceResult<EightBallState, EightBallEvent>? {
        guard let state = decodeEight(raw) else { return nil }
        let side: MatchSide = wire["side"]?.stringValue == "RIGHT" ? .right : .left
        let command: EightBallIntent
        switch wire["kind"]?.stringValue {
        case "ApplyPot":
            guard let ball = wire["ballIndex"]?.roomInt else { return nil }
            command = .applyPot(side: side, ball: ball)
        case "AddRack": command = .addRack(side)
        case "AdminAdjustScore":
            guard let left = wire["leftPoints"]?.roomInt, let right = wire["rightPoints"]?.roomInt else { return nil }
            command = .adminAdjust(left: left, right: right)
        case "ExchangeSides": command = .exchangeSides
        case "Reset": command = .reset
        default: return nil
        }
        let result = EightBallReducer().reduce(state: state, intent: command, at: Int64(at))
        return result.accepted ? result : nil
    }

    private static func decodeSnooker(_ raw: RoomFields) -> SnookerState? {
        var value = raw
        guard let striker = value.removeValue(forKey: "strikerIsLeft")?.boolValue,
              let breaker = value.removeValue(forKey: "firstBreakerIsLeft")?.boolValue,
              let stage = raw["nextBallStage"]?.roomInt, snookerStages.indices.contains(stage) else { return nil }
        value["striker"] = .string(striker ? "left" : "right")
        value["firstBreaker"] = .string(breaker ? "left" : "right")
        value["nextBallStage"] = .string(snookerStages[stage].rawValue)
        if let winner = value.removeValue(forKey: "pendingFrameWinnerIsLeft")?.boolValue {
            value["pendingFrameWinner"] = .string(winner ? "left" : "right")
        }
        guard let state = RoomSessionEnvelope.decode(SnookerState.self, value),
              [state.leftScore,state.rightScore,state.leftBreak,state.rightBreak].allSatisfy({ (0...1_000_000).contains($0) }),
              [state.leftFrames,state.rightFrames,state.currentFrame].allSatisfy({ (0...99).contains($0) }) else { return nil }
        return state
    }

    private static func encodeSnooker(_ state: SnookerState) -> RoomFields {
        var raw: RoomFields = [
            "leftScore": .n(state.leftScore), "rightScore": .n(state.rightScore), "strikerIsLeft": .bool(state.striker == .left),
            "leftBreak": .n(state.leftBreak), "rightBreak": .n(state.rightBreak), "finished": .bool(state.finished),
            "leftFrames": .n(state.leftFrames), "rightFrames": .n(state.rightFrames), "currentFrame": .n(state.currentFrame),
            "maxFrames": .n(state.maxFrames), "firstBreakerIsLeft": .bool(state.firstBreaker == .left),
            "redBallsRemaining": .n(state.redBallsRemaining), "nextBallStage": .n(snookerStages.firstIndex(of: state.nextBallStage) ?? 0),
            "frameCompletePending": .bool(state.frameCompletePending)
        ]
        if let pair = state.doubles, let fields = RoomSessionEnvelope.encode(pair) {
            raw["doubles"] = .object(fields)
            raw["sidesSwapped"] = .bool(state.sidesSwapped)
        }
        if let winner = state.pendingFrameWinner { raw["pendingFrameWinnerIsLeft"] = .bool(winner == .left) }
        return raw
    }

    private static func snookerWire(_ action: SpecialtyAction, before: SnookerState) -> RoomFields? {
        switch action {
        case .snooker(let wire): return wire.objectValue
        case .score(let seat, let delta):
            guard (0...1).contains(seat), (-999_999...999_999).contains(delta), delta != 0 else { return nil }
            let left = min(999_999,max(0,before.leftScore + (seat == 0 ? delta : 0)))
            let right = min(999_999,max(0,before.rightScore + (seat == 1 ? delta : 0)))
            guard left != before.leftScore || right != before.rightScore else { return nil }
            return ["kind": .string("AdminCorrect"), "strikerIsLeft": .bool(before.striker == .left), "leftScore": .n(left), "rightScore": .n(right)]
        case .sport("pot", let seat, let points) where (1...7).contains(points) && (seat == 0) == (before.striker == .left):
            return ["kind": .string("PotBall"), "points": .n(points)]
        case .sport(let key, let seat, let points) where (key == "foul" || key == "foul_continue") && (4...7).contains(points) && (seat == 0) == (before.striker == .left):
            return ["kind": .string("Foul"), "pointsToOpponent": .n(points), "switchTurn": .bool(key == "foul")]
        case .sport("handover", _, _): return ["kind": .string("Handover")]
        case .sport("settle", let seat, _) where (0...1).contains(seat):
            return ["kind": .string("SettleFrame"), "winnerIsLeft": .bool(seat == 0)]
        case .sport("next_frame", _, _): return ["kind": .string("ConfirmNextFrame")]
        case .sport("finish", _, _): return ["kind": .string("FinishMatch")]
        default: return nil
        }
    }

    static func snookerAction(_ intent: SnookerIntent) -> SpecialtyAction? {
        func shot(_ kind: String, _ fields: RoomFields = [:]) -> SpecialtyAction {
            var wire = fields
            wire["kind"] = .string(kind)
            return .snooker(.object(wire))
        }
        switch intent {
        case .doubles: return nil
        case .confirmStriker(let side): return shot("ConfirmStriker", ["strikerIsLeft": .bool(side == .left)])
        case .potBallAsSide(let side, let points, let special):
            var fields: RoomFields = ["scoringIsLeft": .bool(side == .left), "points": .n(points)]
            if let special { fields["special"] = .string(special) }
            return shot("PotBallAsSide", fields)
        case .foulFromSide(let side, let points, let switchTurn, let reds):
            var fields: RoomFields = ["foulerIsLeft": .bool(side == .left), "pointsToOpponent": .n(points), "switchTurn": .bool(switchTurn)]
            if let reds, reds != 0 { fields["redsPocketed"] = .n(reds) }
            return shot("FoulFromSide", fields)
        case .missFromPanel(let side): return shot("MissFromPanel", ["panelLeft": .bool(side == .left)])
        case .handoverFromPanel(let side): return shot("HandoverFromPanel", ["panelLeft": .bool(side == .left)])
        case .potBall(let points): return shot("PotBall", ["points": .n(points)])
        case .foul(let points, let switchTurn, let reds):
            var fields: RoomFields = ["pointsToOpponent": .n(points), "switchTurn": .bool(switchTurn)]
            if let reds, reds != 0 { fields["redsPocketed"] = .n(reds) }
            return shot("Foul", fields)
        case .miss: return shot("Miss")
        case .handover: return shot("Handover")
        case .settleFrame(let winner): return shot("SettleFrame", ["winnerIsLeft": .bool(winner == .left)])
        case .confirmNextFrame: return shot("ConfirmNextFrame")
        case .finishMatch: return .sport("finish", 0, 0)
        case .reset: return .sport("reset", 0, 0)
        case .exchangeSides, .adminCorrect: return nil
        }
    }

    private static func replaySnooker(_ raw: RoomFields, _ wire: RoomFields, _ at: Int) -> RoomFields? {
        reduceSnooker(raw, wire, at).map { encodeSnooker($0.step.state) }
    }

    private static func reduceSnooker(_ raw: RoomFields, _ wire: RoomFields, _ at: Int)
        -> (step: ReduceResult<SnookerState, SnookerEvent>, intent: SnookerIntent)? {
        guard let state = decodeSnooker(raw) else { return nil }
        let intent: SnookerIntent
        let points = wire["points"]?.roomInt ?? 0
        let reds = wire["redsPocketed"]?.roomInt
        if wire["redsPocketed"] != nil && reds == nil { return nil }
        let penalty = wire["pointsToOpponent"]?.roomInt ?? 4
        let switchTurn = wire["switchTurn"]?.boolValue ?? true
        let striker: MatchSide = wire["strikerIsLeft"]?.boolValue == false ? .right : .left
        switch wire["kind"]?.stringValue {
        case "ConfirmStriker": intent = .confirmStriker(striker)
        case "PotBall":
            // HarmonyOS room mode sends extra red / free ball as PotBall with
            // `special`; iOS writes PotBallAsSide. Accept both encodings.
            if let special = wire["special"]?.stringValue {
                intent = .potBallAsSide(side: state.striker, points: points, special: special)
            } else {
                intent = .potBall(points: points)
            }
        case "PotBallAsSide":
            intent = .potBallAsSide(side: wire["scoringIsLeft"]?.boolValue == false ? .right : .left,
                                    points: points, special: wire["special"]?.stringValue)
        case "Foul": intent = .foul(pointsToOpponent: penalty, switchTurn: switchTurn, redsPocketed: reds)
        case "FoulFromSide": intent = .foulFromSide(side: wire["foulerIsLeft"]?.boolValue == false ? .right : .left, pointsToOpponent: penalty, switchTurn: switchTurn, redsPocketed: reds)
        case "Miss": intent = .miss
        case "MissFromPanel": intent = .missFromPanel(wire["panelLeft"]?.boolValue == false ? .right : .left)
        case "Handover": intent = .handover
        case "HandoverFromPanel": intent = .handoverFromPanel(wire["panelLeft"]?.boolValue == false ? .right : .left)
        case "SettleFrame": intent = .settleFrame(winner: wire["winnerIsLeft"]?.boolValue == false ? .right : .left)
        case "ConfirmNextFrame": intent = .confirmNextFrame
        case "AdminCorrect":
            guard let left = wire["leftScore"]?.roomInt, let right = wire["rightScore"]?.roomInt else { return nil }
            intent = .adminCorrect(left: left, right: right, striker: striker)
        case "FinishMatch": intent = .finishMatch
        default: return nil
        }
        let result = SnookerReducer().reduce(state: state, intent: intent, at: Int64(at))
        return result.accepted ? (result, intent) : nil
    }
}
