import Foundation
import RecordCore
import ScoreCore

struct TrainingRoomRules: SpecialtyRules {
    let game = "basketball_training", codec = "shot-training.v1"
    func seed(_ setup: SportsSetupResult, at: Int) -> RoomFields? {
        let mode = ["fixed_1":"PT1","fixed_2":"PT2","fixed_3":"PT3","free":"FREE"][setup.basketballTrainingScoringMode ?? "free"] ?? "FREE"
        return ["mode": .string(mode), "startedAt": .n(at), "counts": .array(Array(repeating: .n(0), count: 6)), "history": .array([])]
    }

    func project(_ root: RoomFields) -> SpecialtyProjection? {
        guard let raw = root["counts"]?.arrayValue, raw.count == 6, let mode = root["mode"]?.stringValue,
              ["PT1","PT2","PT3","FREE"].contains(mode), let started = root["startedAt"]?.roomInt,
              (0...1_000_000_000_000_000).contains(started), let history = root["history"]?.arrayValue, history.count <= 32768 else { return nil }
        let nums = raw.compactMap(\.roomInt)
        guard nums.count == 6, nums.allSatisfy({ (0...999999).contains($0) }) else { return nil }
        var logged = [Int](repeating: 0, count: 6)
        for entry in history {
            guard let value = entry.roomInt, (0...9_007_199_254_740_991).contains(value) else { return nil }
            let category = value % 6
            logged[(category / 2) * 2 + (category.isMultiple(of: 2) ? 1 : 0)] += 1
        }
        guard zip(logged, nums).allSatisfy({ $0 <= $1 }) else { return nil }
        let made = nums[0]+nums[2]+nums[4], miss = nums[1]+nums[3]+nums[5]
        guard made <= 999999, miss <= 999999 else { return nil }
        let fixed = Int(mode.suffix(1))
        let keys = ["trainingOneMade","trainingOneMiss","trainingTwoMade","trainingTwoMiss","trainingThreeMade","trainingThreeMiss"]
        var sport = Dictionary(uniqueKeysWithValues: zip(keys,nums.map(ScoreboardDisplayValue.integer)))
        sport["trainingPoints"] = .integer(fixed ?? 0); sport["trainingMode"] = .string(fixed.map { "fixed_\($0)" } ?? "free")
        sport["resultScoreLevel"] = .string("score")
        let names = ["shot_training_miss","shot_training_made"].map { NSLocalizedString($0, comment: "") }
        var controls: [SpecialtyControl] = []
        for points in 1...3 where fixed == nil || fixed == points {
            for side in 0..<2 { controls.append(.init(label: "\(names[side])  +\(points)", action: .shot(points: points, made: side == 1))) }
        }
        return SpecialtyProjection(names: names, scores: [miss,made], sport: sport, controls: controls)
    }
    func boardSeed(_ training: ShotTrainingSession) -> RoomFields {
        let start = Int(training.startTime.timeIntervalSince1970 * 1_000)
        let totals = training.counts
        let history: [CoScoreJSON] = training.shots.suffix(32768).map { shot in
            let at = Int(shot.timestamp.timeIntervalSince1970 * 1_000)
            return .n(max(0, at - start) * 6 + (shot.points - 1) * 2 + (shot.made ? 1 : 0))
        }
        return [
            "mode": .string(training.mode.fixedPoints.map { "PT\($0)" } ?? "FREE"),
            "startedAt": .n(start),
            "counts": .array([totals.oneMade, totals.oneMiss, totals.twoMade, totals.twoMiss,
                              totals.threeMade, totals.threeMiss].map(CoScoreJSON.n)),
            "history": .array(history)
        ]
    }

    func trainingSession(_ root: RoomFields) -> ShotTrainingSession? {
        guard let projection = project(root),
              let modeName = projection.sport["trainingMode"]?.stringValue,
              let mode = ShotTrainingMode(rawValue: modeName),
              let start = root["startedAt"]?.roomInt,
              let history = root["history"]?.arrayValue else { return nil }
        let shots: [ShotTrainingShot] = history.compactMap { item in
            guard let packed = item.roomInt else { return nil }
            let outcome = packed % 6
            return .init(points: outcome / 2 + 1, made: !outcome.isMultiple(of: 2),
                         timestamp: Date(timeIntervalSince1970: Double(start + packed / 6) / 1_000))
        }
        let logged = ShotTrainingCounts.build(from: shots)
        let totals = root["counts"]?.arrayValue?.compactMap(\.roomInt) ?? []
        guard totals.count == 6 else { return nil }
        let earlier = ShotTrainingCounts(oneMade: totals[0] - logged.oneMade, oneMiss: totals[1] - logged.oneMiss,
            twoMade: totals[2] - logged.twoMade, twoMiss: totals[3] - logged.twoMiss,
            threeMade: totals[4] - logged.threeMade, threeMiss: totals[5] - logged.threeMiss)
        return .init(mode: mode, startTime: Date(timeIntervalSince1970: Double(start) / 1_000),
                     shots: shots, earlierCounts: earlier)
    }

    func apply(_ action: SpecialtyAction, to root: RoomFields, at: Int) -> RoomFields? {
        guard case .shot(let points,let made) = action, (1...3).contains(points),
              let mode = root["mode"]?.stringValue, mode == "FREE" || mode == "PT\(points)",
              let start = root["startedAt"]?.roomInt, var counts = root["counts"]?.arrayValue,
              var history = root["history"]?.arrayValue, history.count < 32768 else { return nil }
        let index = (points-1)*2 + (made ? 0 : 1)
        guard let old = counts[index].roomInt, old < 999999 else { return nil }
        counts[index] = .n(old+1)
        history.append(.n((max(start, at)-start)*6 + (points-1)*2 + (made ? 1 : 0)))
        var result = root; result["counts"] = .array(counts); result["history"] = .array(history)
        return result
    }
}

struct MultiRoomRules: SpecialtyRules {
    let game: String
    let codec = "s3.multi.v1"
    private var uno: Bool { game == "uno" }

    /// Match the UNO hand and series decision that the dialog was opened on,
    /// not just the room revision. A conflict must not turn a chosen winner into
    /// a different pending round after another device has already settled it.
    static func unoRoundRevision(_ root: RoomFields) -> CoScoreJSON? {
        guard let state = root["uno"]?["roundCount"], state.roomInt != nil,
              let version = root["version"]?.roomInt else { return nil }
        let series = RoomCardProgress.read(root) ?? .init(revision: version, actionCount: version)
        let completed = series.unoGames?.count ?? 0
        let hands = state.roomInt ?? 0
        let handCount = CoScoreJSON.number(Double(hands))
        let gameCount = CoScoreJSON.number(Double(completed))
        let resetValue: CoScoreJSON = root["resetAtVersion"] ?? .null
        return .array([handCount, resetValue, gameCount])
    }

    func revisionKey(_ root: RoomFields, action: SpecialtyAction) -> CoScoreJSON? {
        guard uno else { return root["resetAtVersion"] }
        switch action {
        case .sport("next_game", _, _), .sport("finish", _, _): return root["version"]
        case .uno: return Self.unoRoundRevision(root)
        default: return .n(root["cardSeries"]?["unoGames"]?.arrayValue?.count ?? 0)
        }
    }
    func roundSettlementActions(_ root: RoomFields) -> [SpecialtyAction] {
        uno ? [.uno(seat: 0, numbers: 0, actions: 0, wild40: 0, wild50: 0)] : []
    }
    func seed(_ setup: SportsSetupResult, at: Int) -> RoomFields? {
        let count = setup.playerCount ?? setup.playerNames?.count ?? (uno ? 4 : 3)
        guard (uno ? 2...10 : 3...50).contains(count) else { return nil }
        let target = min(99999, max(1, setup.targetScore ?? 500))
        let players: [CoScoreJSON] = (0..<count).map { i in
            let value = setup.playerNames.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? ""
            return .object(["id": .string("p\(i)"), "name": .string(value.isEmpty ? String(format: NSLocalizedString("multi_score_player_default_format",comment:""),i+1) : value), "score": .n(0)])
        }
        let state: CoScoreJSON = .object(["participants": .array(players), "finished": .bool(false),
            "allowRemoveWhileHasScore": .bool(false), "minScore": .n(-9999), "maxScore": .n(uno ? max(9999,target) : 9999)])
        var root: RoomFields = ["schema": .n(20), "sessionId": .string(codec), "version": .n(0), "gameType": .string(game),
            "ruleFamily": .string("S3_MULTI_PARTICIPANT"), "reducerType": .string("s3/multi"), "status": .string("LIVE"),
            "metadataTitle": .null, "participants": .array([]), "intentTimeline": .array([]), "state": state, "replaySeedState": state,
            "customAdjustEnabled": .bool(setup.multiScoreCustomAdjustEnabled ?? false), "manualEnd": .bool(false)]
        if uno {
            root["uno"] = .object(["targetScore": .n(target), "roundCount": .n(0), "rounds": .object([:])])
            root = RoomCardProgress(revision: 0).writing(to: root, revision: 0)
        }
        return root
    }
    func project(_ root: RoomFields) -> SpecialtyProjection? {
        guard root["schema"]?.roomInt == 20, root["gameType"]?.stringValue == game, root["reducerType"]?.stringValue == "s3/multi",
              let state = root["state"]?.objectValue, let finished = state["finished"]?.boolValue,
              let players = state["participants"]?.arrayValue, (uno ? 2...10 : 3...50).contains(players.count),
              let version = root["version"]?.roomInt, version >= 0, version < Int.max-2,
              let history = root["intentTimeline"]?.arrayValue, history.count <= min(version,256),
              state["minScore"]?.roomInt == -9999, let bound = state["maxScore"]?.roomInt, (9999...99999).contains(bound),
              root["replaySeedState"]?["participants"]?.arrayValue?.count == players.count else { return nil }
        let names = players.compactMap { $0["name"]?.stringValue }
        let scores = players.compactMap { $0["score"]?.roomInt }
        guard names.count == players.count, scores.count == players.count, scores.allSatisfy({ (-9999...bound).contains($0) }),
              players.enumerated().allSatisfy({ $0.element["id"]?.stringValue == "p\($0.offset)" }) else { return nil }
        var sport: [String: ScoreboardDisplayValue] = [:]
        if uno {
            guard let data = root["uno"]?.objectValue, let target = data["targetScore"]?.roomInt,
                  (1...99999).contains(target), let rounds = data["roundCount"]?.roomInt, rounds >= 0, rounds < Int.max,
                  data["rounds"]?.objectValue != nil, bound == max(9999,target) else { return nil }
            sport["unoTargetScore"] = .integer(target); sport["unoRoundCount"] = .integer(rounds)
        }
        if uno, let series = roomSeries(root) {
            let number = max(1, series.completedCount + (finished ? 0 : 1))
            if number > 1 {
                sport["currentSet"] = .integer(number)
                sport["unoGameWins"] = .integers(series.current.map { UnoSeriesRules.wins(series.games, id: $0.id) })
            }
            let winners = UnoSeriesRules.winnerIds(series)
            let standings = UnoSeriesRules.standings(series)
            return .init(names: names, scores: finished ? names.indices.map { id in
                standings.first { $0.id == id }?.score ?? scores[id]
            } : scores, sport: sport, finished: finished, usesPlayers: true,
            controls: !finished && series.games.dropFirst(series.completedCount).first?.outcome == .target ? [
                .init(label: NSLocalizedString("card_series_next", comment: ""), action: .sport("next_game", 0, 0)),
                .init(label: NSLocalizedString("card_series_end", comment: ""), action: .sport("finish", 0, 0))
            ] : [], winner: winners.count == 1 ? "player_\(winners[0])" : "draw",
            manualEnd: finished && winners.isEmpty)
        }
        return SpecialtyProjection(names: names, scores: scores, sport: sport, finished: finished, usesPlayers: true,
                                   manualEnd: root["manualEnd"]?.boolValue == true)
    }

    func roomSeries(_ root: RoomFields, award: Bool = false) -> UnoSeriesState? {
        guard uno, let players = root["state"]?["participants"]?.arrayValue,
              let rules = root["uno"]?.objectValue else { return nil }
        let seats = players.enumerated().map { index, player in
            UnoSeriesPlayer(id: index, name: player["name"]?.stringValue ?? "", score: player["score"]?.roomInt ?? 0)
        }
        let progress = RoomCardProgress.read(root) ?? .init(revision: root["version"]?.roomInt ?? 0)
        let completed = progress.unoGames ?? []
        if root["status"]?.stringValue == "FINISHED" {
            return .init(games: completed, current: seats, completedCount: completed.count)
        }
        return UnoSeriesRules.snapshot(completed: completed, players: seats,
            nextAction: (progress.actionCount ?? progress.revision) + 1, totalHands: rules["roundCount"]?.roomInt ?? 0,
            target: rules["targetScore"]?.roomInt ?? 500, award: award)
    }

    func boardSeed(names: [String], scores: [Int], startedAt: Int, target: Int,
                   roundCount: Int, customAdjust: Bool) -> RoomFields? {
        guard names.count >= 2, names.count == scores.count else { return nil }
        var setup = SportsSetupResult(team1Name: names[0], team2Name: names[1])
        setup.playerNames = names
        setup.targetScore = target
        setup.multiScoreCustomAdjustEnabled = customAdjust
        guard var root = seed(setup, at: startedAt), var state = root["state"]?.objectValue,
              let players = state["participants"]?.arrayValue else { return nil }
        state["participants"] = .array(zip(players, scores).map { player, score in
            var value = player.objectValue ?? [:]
            value["score"] = .n(score)
            return .object(value)
        })
        root["state"] = .object(state)
        root["replaySeedState"] = .object(state)
        root["startedAt"] = .n(startedAt)
        if var rules = root["uno"]?.objectValue {
            rules["roundCount"] = .n(roundCount)
            root["uno"] = .object(rules)
        }
        return root
    }

    // Project the ScoreCore score/edit rules back into the original wire fields.
    private func applying(_ intent: RoomFields, state: RoomFields) -> RoomFields? {
        guard var players = state["participants"]?.arrayValue, let kind = intent["kind"]?.stringValue,
              let lo = state["minScore"]?.roomInt, let hi = state["maxScore"]?.roomInt, lo <= hi else { return nil }
        var next = state
        if kind == "Finish" { next["finished"] = .bool(true); return next }
        if kind == "Reset" {
            next["participants"] = .array(players.map { value in
                var player = value.objectValue ?? [:]
                player["score"] = .n(0)
                return .object(player)
            })
            next["finished"] = .bool(false)
            return next
        }
        guard let id = intent["id"]?.stringValue, let i = players.firstIndex(where: { $0["id"]?.stringValue == id }),
              var player = players[i].objectValue, let old = player["score"]?.roomInt,
              let name = player["name"]?.stringValue else { return nil }
        let command: MultiParticipantIntent
        switch kind {
        case "AdjustScore":
            guard let delta = intent["delta"]?.roomInt else { return nil }
            guard !old.addingReportingOverflow(delta).overflow else { return nil }
            command = .adjustScore(id: id, delta: delta)
        case "SetScore","EditParticipant":
            guard let score = intent["score"]?.roomInt else { return nil }
            if let newName = intent["newName"] {
                guard let value = newName.stringValue else { return nil }
                command = .editParticipant(id: id, newName: value, score: score)
            } else {
                command = .setScore(id: id, score: score)
            }
        case "RenameParticipant":
            guard let newName = intent["newName"]?.stringValue else { return nil }
            command = .renameParticipant(id: id, newName: newName)
        default: return nil
        }
        let core = MultiParticipantState(participants: [.init(id: id, name: name, score: old)],
                                         minScore: lo, maxScore: hi)
        let update = MultiParticipantReducer().reduce(state: core, intent: command, at: 0)
        guard update.accepted, let participant = update.state.participants.first else { return nil }
        player["score"] = .n(participant.score)
        player["name"] = .string(participant.name)
        players[i] = .object(player); next["participants"] = .array(players)
        return next
    }

    func recordActions(_ root: RoomFields) -> [DetailedScoreAction] {
        guard uno, var state = root["replaySeedState"]?.objectValue,
              let rows = root["intentTimeline"]?.arrayValue else { return [] }
        return rows.compactMap { row in
            guard let intent = row["intent"]?.objectValue,
                  let next = applying(intent, state: state) else { return nil }
            let previous = state
            state = next
            guard let id = intent["id"]?.stringValue,
                  let players = next["participants"]?.arrayValue,
                  let seat = players.firstIndex(where: { $0["id"]?.stringValue == id }) else { return nil }
            let scores = players.map { $0["score"]?.roomInt ?? 0 }
            let old = previous["participants"]?.arrayValue?[seat]["score"]?.roomInt ?? 0
            return .init(type: scores[seat] == old ? .stateChanged : .scoreChanged,
                epochMilliseconds: row["at"]?.roomInt.map(Int64.init), scores: scores,
                scoreChange: scores[seat] - old, operationCode: intent["kind"]?.stringValue)
        }
    }

    func apply(_ action: SpecialtyAction, to root: RoomFields, at: Int) -> RoomFields? {
        guard let view = project(root), !view.finished, var state = root["state"]?.objectValue,
              var seed = root["replaySeedState"]?.objectValue, var timeline = root["intentTimeline"]?.arrayValue,
              var version = root["version"]?.roomInt else { return nil }
        let intent: RoomFields
        var u = root["uno"]?.objectValue, rounds = u?["rounds"]?.objectValue ?? [:]
        var unoRound: (seat: Int, numbers: Int, actions: Int, wild40: Int, wild50: Int)?
        var result = root
        var progress = uno ? RoomCardProgress.read(root) ?? .init(revision: version, actionCount: version) : nil
        let series = roomSeries(root, award: action == .sport("finish", 0, 1))
        let pending = series?.games.dropFirst(series?.completedCount ?? 0).first?.outcome == .target
        let deciding = [SpecialtyAction.sport("finish", 0, 0), .sport("finish", 0, 1), .sport("next_game", 0, 0)].contains(action)
        if pending && !deciding { return nil }
        func playerID(_ seat: Int) -> CoScoreJSON? {
            view.scores.indices.contains(seat) ? .string("p\(seat)") : nil
        }
        switch action {
        case .uno(let seat, let numbers, let actions, let wild40, let wild50):
            guard uno, Self.unoRoundRevision(root) != nil,
                  let id = playerID(seat), (0...9999).contains(numbers),
                  [actions,wild40,wild50].allSatisfy({ (0...99).contains($0) }) else { return nil }
            let points = numbers + 20 * actions + 40 * wild40 + 50 * wild50
            guard points > 0 else { return nil }
            intent = ["kind": .string("AdjustScore"), "id": id, "delta": .n(points)]
            unoRound = (seat, numbers, actions, wild40, wild50)
        case .score(let i,let delta):
            guard !uno, let id = playerID(i), (-9999...9999).contains(delta), delta != 0 else { return nil }
            intent = ["kind": .string("AdjustScore"), "id": id, "delta": .n(delta)]
        case .playerEdit(let seat, let name, let score):
            guard let id = playerID(seat) else { return nil }
            let name = name.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(128)) }
            if let name, name.isEmpty { return nil }
            switch (name, score) {
            case (.some(let name), .some(let score)):
                intent = ["kind": .string("EditParticipant"), "id": id, "newName": .string(name), "score": .n(score)]
            case (.some(let name), nil):
                intent = ["kind": .string("RenameParticipant"), "id": id, "newName": .string(name)]
            case (nil, .some(let score)):
                intent = ["kind": .string("SetScore"), "id": id, "score": .n(score)]
            case (nil, nil):
                return nil
            }
        case .sport("reset", _, _):
            guard !uno else { return nil }
            guard let participants = state["participants"]?.arrayValue else { return nil }
            state["participants"] = .array(participants.map { participant in
                var entry = participant.objectValue ?? [:]
                entry["score"] = .n(0)
                return .object(entry)
            })
            result["state"] = .object(state)
            result["replaySeedState"] = .object(state)
            result["intentTimeline"] = .array([])
            result["version"] = .n(version + 1)
            result["resetAtVersion"] = .n(version + 1)
            if var u {
                u["roundCount"] = .n(0)
                u["rounds"] = .object([:])
                result["uno"] = .object(u)
            }
            return result
        case .sport("finish", _, _):
            if uno {
                guard let series, !series.games.isEmpty else { return nil }
                progress?.unoGames = series.games
                result["manualEnd"] = .bool(!UnoSeriesRules.hasWins(series))
            } else {
                result["manualEnd"] = .bool(true)
            }
            intent = ["kind": .string("Finish")]
        case .sport("next_game", _, _) where uno:
            guard pending, let series else { return nil }
            progress?.unoGames = series.games
            intent = ["kind": .string("Reset")]
        case .sport("settle_match", _, _) where !uno:
            intent = ["kind": .string("Finish")]
        default: return nil
        }
        guard let adjusted = applying(intent,state:state), adjusted != state else { return nil }
        if let (_, numbers, actions, wild40, wild50) = unoRound, let n = u?["roundCount"]?.roomInt {
            let detail: RoomFields = ["numberTotal":.n(numbers),"action20Count":.n(actions),"wild40Count":.n(wild40),"wild50Count":.n(wild50)]
            rounds[String(version+1)] = .object(["number":.n(n+1),"breakdown":.object(detail)])
            u?["roundCount"] = .n(n+1)
        }
        state=adjusted
        func append(_ item: RoomFields) { timeline.append(.object(["actorId":.string("co-scoring"),"at":.n(at),"intent":.object(item)])); version += 1 }
        append(intent)
        result["status"] = .string(state["finished"]?.boolValue == true ? "FINISHED" : "LIVE")
        while timeline.count > 256 {
            guard let old = timeline.first?["intent"]?.objectValue, let expanded = applying(old,state:seed) else { return nil }
            seed=expanded; timeline.removeFirst()
        }
        u?["rounds"] = .object(rounds.filter { (Int($0.key) ?? 0) > version-timeline.count })
        if let u { result["uno"] = .object(u) }
        result["state"] = .object(state); result["replaySeedState"] = .object(seed)
        result["intentTimeline"] = .array(timeline); result["version"] = .n(version)
        if var progress {
            progress.actionCount = (progress.actionCount ?? progress.revision) + (deciding ? 0 : 1)
            result = progress.writing(to: result, revision: version)
        }
        return result
    }
}
