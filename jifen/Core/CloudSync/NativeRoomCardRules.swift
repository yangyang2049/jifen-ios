import Foundation
import ScoreCore

struct CardRoomRules: SpecialtyRules {
    let game: String
    var codec: String { game == "shengji" ? "shengji-tier-v1" : game+"-v1" }
    private func envelope(_ root: RoomFields) -> RoomSessionEnvelope? {
        RoomSessionEnvelope(root, game:game,schema:48,bodyKey:"game",settingsKey:"settings")
    }
    func revisionKey(_ root: RoomFields, action: SpecialtyAction) -> CoScoreJSON? {
        guard let env = envelope(root) else { return nil }
        switch action {
        case .landlord, .landlordRound:
            let rounds = env.settings["actions"]?.arrayValue?.filter { $0["winners"]?.arrayValue?.isEmpty == false }.count ?? 0
            return .array([.n(rounds), env.settings["startedAt"] ?? .null])
        case .sport("settle", _, _) where game == "shengji": return env.settings["round"]
        case .sport("settle", _, _) where game == "guandan": return env.body["version"]
        case .guandanCorrection: return env.body["version"]
        case .sport("next_game", _, _), .sport("finish", _, _): return env.body["version"]
        default: return root["cardSeries"]?["cardRounds"]?.arrayValue.map { .n($0.count) }
        }
    }
    func seed(_ setup: SportsSetupResult, at: Int) -> RoomFields? {
        let state: RoomFields
        var settings: RoomFields = ["startedAt":.n(at),"actions":.array([])]
        switch game {
        case "guandan":
            guard let encoded = encodeGuandan(.initial(redName:setup.team1Name,blueName:setup.team2Name,
                  aStageMode:setup.guandanTripleA == true ? .tripleA : .singleA,
                  passACondition:setup.guandanPassACondition == "double_up" ? .doubleUp : .notLast,
                  tripleAFallbackRank:setup.guandanTripleAFallbackRank ?? "2",
                  tripleAFailAction:GuandanTripleAFailAction.fromWire(setup.guandanTripleAFailAction))) else { return nil }
            state=encoded; settings["showMatchTime"] = .bool(setup.showMatchTime ?? false); settings["finishedAt"] = .n(0)
        case "shengji":
            state = ["leftIdx":.n(0),"rightIdx":.n(0),"maxTierIndex":.n(12),"finished":.bool(false)]
            settings["team1Name"] = .string(setup.team1Name); settings["team2Name"] = .string(setup.team2Name)
            settings["showMatchTime"] = .bool(setup.showMatchTime ?? false); settings["round"] = .n(0)
        default:
            let values = setup.playerNames ?? [setup.team1Name, setup.team2Name, setup.team3Name ?? "", setup.team4Name].compactMap { $0 }
            let count = setup.playerCount ?? values.count
            guard (3...4).contains(count) else { return nil }
            let names = (0..<count).map { values.indices.contains($0) ? values[$0] : "" }
            state = Dictionary(uniqueKeysWithValues:names.indices.map { ("p\($0+1)",.n(0)) })
            settings["names"] = .array(names.enumerated().map { i,v in .string(v.isEmpty ? String(format:NSLocalizedString("multi_score_player_default_format",comment:""),i+1) : v) })
        }
        let root = RoomSessionEnvelope(game:game,codec:codec,schema:48,family:"S4_DEDICATED",reducer:"s4/"+game,
                                      bodyKey:"game",settingsKey:"settings",state:state,settings:settings).payload
        return game == "doudizhu" ? root : RoomCardProgress(revision: 0).writing(to: root, revision: 0)
    }

    func boardSeed(names: [String], scores: [Int], startedAt: Int, actions: [CoScoreJSON]) -> RoomFields? {
        guard (3...4).contains(names.count), scores.count == names.count else { return nil }
        let state = Dictionary(uniqueKeysWithValues: scores.enumerated().map { ("p\($0.offset + 1)", CoScoreJSON.n($0.element)) })
        return boardSeed(state, settings: ["startedAt": .n(startedAt), "actions": .array(actions),
                                           "names": .array(names.map(CoScoreJSON.string))])
    }

    func boardSeed(_ value: GuandanMatchState, startedAt: Int, actions: [CoScoreJSON], showMatchTime: Bool) -> RoomFields? {
        guard let state = encodeGuandan(value) else { return nil }
        return boardSeed(state, settings: ["startedAt": .n(startedAt), "finishedAt": .n(0),
                                           "actions": .array(actions), "showMatchTime": .bool(showMatchTime)])
    }

    func boardSeed(_ value: ShengjiTierState, left: String, right: String, startedAt: Int, roundCount: Int,
                   actions: [CoScoreJSON], showMatchTime: Bool) -> RoomFields {
        var state: RoomFields = ["leftIdx": .n(value.leftIndex), "rightIdx": .n(value.rightIndex),
                                 "maxTierIndex": .n(value.maxTierIndex), "finished": .bool(value.finished)]
        state["dealerLeft"] = value.dealer.map { .bool($0 == .left) }
        return boardSeed(state, settings: ["startedAt": .n(startedAt), "round": .n(roundCount),
                                           "actions": .array(actions), "showMatchTime": .bool(showMatchTime),
                                           "team1Name": .string(left), "team2Name": .string(right)])
    }

    private func boardSeed(_ state: RoomFields, settings: RoomFields) -> RoomFields {
        RoomSessionEnvelope(game: game, codec: codec, schema: 48, family: "S4_DEDICATED", reducer: "s4/" + game,
                            bodyKey: "game", settingsKey: "settings", state: state, settings: settings).payload
    }

    private func encodeGuandan(_ state: GuandanMatchState) -> RoomFields? {
        guard var data = RoomSessionEnvelope.encode(state) else { return nil }
        for key in ["phase","roundWinner","lastRoundWinner","aStageTeam","aStageMode","finalWinner"] {
            if let value = data[key]?.stringValue { data[key] = .string(value.uppercased()) }
        }
        return data
    }
    private func guandan(_ env: RoomSessionEnvelope) -> GuandanMatchState? {
        var state = env.state
        for key in ["phase","roundWinner","lastRoundWinner","aStageTeam","aStageMode","finalWinner","tripleAFailAction","finishReason"] {
            if let value = state[key]?.stringValue { state[key] = .string(value.lowercased()) }
        }
        return RoomSessionEnvelope.decode(GuandanMatchState.self,state)
    }

    func guandanMatch(_ root: RoomFields) -> GuandanMatchState? {
        envelope(root).flatMap(guandan)
    }

    func shengjiMatch(_ root: RoomFields) -> ShengjiTierState? {
        guard let env = envelope(root), let left = env.state["leftIdx"]?.roomInt,
              let right = env.state["rightIdx"]?.roomInt else { return nil }
        let dealer = env.state["dealerLeft"]?.boolValue.map { $0 ? MatchSide.left : .right }
        return .init(leftIndex: left, rightIndex: right, finished: env.state["finished"]?.boolValue == true, dealer: dealer)
    }

    private func baseProjection(_ root: RoomFields) -> SpecialtyProjection? {
        guard let env = envelope(root) else { return nil }
        switch game {
        case "guandan":
            guard let state = guandan(env) else { return nil }
            let names = [state.redTeam.name,state.blueTeam.name]
            let ranks = [state.redTeam.currentRank,state.blueTeam.currentRank]
            guard let red = guandanRankOrder.firstIndex(of:ranks[0]), let blue = guandanRankOrder.firstIndex(of:ranks[1]) else { return nil }
            let controls = names.enumerated().flatMap { i,name in (1...3).map { SpecialtyControl(label:"\(name) +\($0)",action:.sport("settle",i,$0)) } }
            let winner = state.finalWinner.map { $0 == .red ? "team_0" : "team_1" }
            return .init(names:names,scores:[red+2,blue+2],sport:["leftDisplayScore":.string(state.displayRank(for: .red)),
                         "rightDisplayScore":.string(state.displayRank(for: .blue))], finished:state.phase == .finished,
                         controls:controls, winner:winner, manualEnd:env.settings["manualEnd"]?.boolValue == true)
        case "shengji":
            let names=["team1Name","team2Name"].compactMap { env.settings[$0]?.stringValue }
            let scores=["leftIdx","rightIdx"].compactMap { env.state[$0]?.roomInt }
            guard names.count == 2,scores.count == 2,scores.allSatisfy({ (0...13).contains($0) }),
                  env.state["maxTierIndex"]?.roomInt == 12 else { return nil }
            let dealer = env.state["dealerLeft"]?.boolValue
            var controls:[SpecialtyControl] = []
            for i in 0..<2 {
                let choices = dealer == nil ? [0] : dealer == (i == 0) ? [1, 2, 3] : [0, 1, 2, 3]
                for n in choices {
                    let title = n == 0 ? NSLocalizedString(dealer == nil ? "shengji_claim_dealer" : "shengji_take_dealer", comment: "") : "+\(n)"
                    controls.append(.init(label: names[i] + " " + title, action: .sport(dealer == nil ? "dealer" : "settle", i, n)))
                }
            }
            let rank = scores.map { guandanRankOrder[min(12,$0)] }
            return .init(names:names,scores:scores.map{$0+2},sport:["leftDisplayScore":.string(rank[0]),"rightDisplayScore":.string(rank[1])],
                         finished:env.state["finished"]?.boolValue == true,controls:controls)
        default:
            guard let names = env.settings["names"]?.arrayValue?.compactMap(\.stringValue), (3...4).contains(names.count) else { return nil }
            let scores = names.indices.compactMap { env.state["p\($0+1)"]?.roomInt }
            guard scores.count == names.count else { return nil }
            return .init(names:names,scores:scores,usesPlayers:true)
        }
    }

    func project(_ root: RoomFields) -> SpecialtyProjection? {
        guard var view = baseProjection(root), let env = envelope(root),
              let series = RoomCardProgress.read(root), game == "guandan" || game == "shengji" else {
            return baseProjection(root)
        }
        view.finished = env.body["status"]?.stringValue == "FINISHED"
        let number = max(1, (series.cardRounds?.count ?? 0) + (view.finished ? 0 : 1))
        let rounds = view.finished ? series.cardRounds ?? [] : roomRounds(root, view: view)
        let wins = CardSeriesRules.wins(rounds)
        if number > 1 {
            view.sets = [wins.left, wins.right]
            view.sport["currentSet"] = .integer(number)
            view.sport["resultScoreLevel"] = .string("sets")
        }
        if view.finished {
            view.winner = wins.winner.map { $0 == .team1 ? "team_0" : "team_1" } ?? "draw"
            view.manualEnd = wins.left + wins.right == 0
            if let score = CardSeriesRules.seriesScore(rounds) {
                view.scores = [wins.left, wins.right]
                view.sport["leftDisplayScore"] = .string(score[0])
                view.sport["rightDisplayScore"] = .string(score[1])
            } else if rounds.count == 1, let only = rounds.first {
                view.scores = [only.left, only.right]
                let labels = view.scores.map { score in
                    score >= 15 ? "A+" : guandanRankOrder[max(0, min(guandanRankOrder.count - 1, score - 2))]
                }
                if game == "guandan", let state = guandan(env),
                   GuandanMatchState.rankDisplayScore(state.redTeam.currentRank) == only.left,
                   GuandanMatchState.rankDisplayScore(state.blueTeam.currentRank) == only.right {
                    view.sport["leftDisplayScore"] = .string(state.displayRank(for: .red))
                    view.sport["rightDisplayScore"] = .string(state.displayRank(for: .blue))
                } else {
                    view.sport["leftDisplayScore"] = .string(only.tripleALoseLabel(for: .team1) ?? labels[0])
                    view.sport["rightDisplayScore"] = .string(only.tripleALoseLabel(for: .team2) ?? labels[1])
                }
            }
        }
        if pendingWinner(root) != nil {
            view.controls = [
                .init(label: NSLocalizedString("card_series_next", comment: ""), action: .sport("next_game", 0, 0)),
                .init(label: NSLocalizedString("card_series_end", comment: ""), action: .sport("finish", 0, 0))
            ]
        }
        return view
    }

    func pendingWinner(_ root: RoomFields) -> CardSeriesSide? {
        guard envelope(root)?.body["status"]?.stringValue != "FINISHED" else { return nil }
        if game == "guandan", let state = guandanMatch(root), state.phase == .finished {
            return state.finalWinner.map { $0 == .red ? .team1 : .team2 }
        }
        if game == "shengji", let state = shengjiMatch(root) {
            if state.leftIndex > state.maxTierIndex { return .team1 }
            if state.rightIndex > state.maxTierIndex { return .team2 }
        }
        return nil
    }

    func roomRounds(_ root: RoomFields, view: SpecialtyProjection, award: Bool = false) -> [CardRound] {
        let completed = RoomCardProgress.read(root)?.cardRounds ?? []
        let log = root["settings"]?["actions"]?.arrayValue ?? []
        let from = completed.last?.to ?? (log.first?["actionType"]?.stringValue == "GAME_START" ? 1 : 0)
        let plays = log.dropFirst(from).filter {
            let type = $0["actionType"]?.stringValue
            return type != "GAME_START" && type != "GAME_END" && type != "EDIT_NAME" &&
                $0["cardRecordOpCode"]?.stringValue != "sj_claim_dealer"
        }
        let endReason = game == "guandan" ? guandanMatch(root)?.finishReason?.rawValue : nil
        return CardSeriesRules.rounds(completed: completed, from: from, actionCount: log.count,
            lastActionIsGameEnd: log.last?["actionType"]?.stringValue == "GAME_END",
            hands: plays.filter { $0["actionType"]?.stringValue == "SCORE_ADD" || $0["cardRecordOpCode"]?.stringValue == "sj_take_dealer" }.count,
            played: !plays.isEmpty, left: view.scores[0], right: view.scores[1], passed: pendingWinner(root), award: award,
            endReason: endReason)
    }

    func apply(_ action: SpecialtyAction, to root: RoomFields, at: Int) -> RoomFields? {
        guard var env = envelope(root), let display = project(root) else { return nil }
        if game == "guandan" || game == "shengji" {
            guard !display.finished else { return nil }
            var series = RoomCardProgress.read(root) ?? .init(revision: env.body["version"]?.roomInt ?? 0)
            switch action {
            case .sport("next_game", _, _), .sport("finish", _, _):
                let nextGame = action == .sport("next_game", 0, 0)
                if nextGame && pendingWinner(root) == nil { return nil }
                let rounds = roomRounds(root, view: display, award: action == .sport("finish", 0, 1))
                guard let last = rounds.last else { return nil }
                series.cardRounds = rounds
                if nextGame {
                    if let state = guandan(env) {
                        guard let start = encodeGuandan(.initial(redName: display.names[0], blueName: display.names[1],
                            aStageMode: state.aStageMode, passACondition: state.passACondition,
                            tripleAFallbackRank: state.tripleAFallbackRank,
                            tripleAFailAction: state.tripleAFailAction)) else { return nil }
                        env.state = start
                    } else {
                        env.state = ["leftIdx": .n(0), "rightIdx": .n(0), "maxTierIndex": .n(12), "finished": .bool(false)]
                    }
                    env.settings["actions"] = .array(Array((env.settings["actions"]?.arrayValue ?? []).prefix(last.to)))
                }
                env.settings["finishedAt"] = .n(nextGame ? 0 : at)
                env.advance([[:]], at: at, finished: !nextGame, resetWindow: true)
                return series.writing(to: env.payload, revision: env.body["version"]?.roomInt ?? 0)
            default:
                guard pendingWinner(root) == nil else { return nil }
                let next = game == "guandan" ? applyGuandan(action, to: env, at: at) : applyShengji(action, to: env, at: at)
                guard let next, var body = next["game"]?.objectValue else { return nil }
                var payload = next
                body["status"] = .string("LIVE")
                payload["game"] = .object(body)
                var settings = payload["settings"]?.objectValue ?? [:]
                settings["finishedAt"] = .n(0)
                payload["settings"] = .object(settings)
                if action == .sport("reset", 0, 0) { series.cardRounds = [] }
                return series.writing(to: payload, revision: body["version"]?.roomInt ?? 0)
            }
        }
        guard !display.finished else { return nil }
        var intents: [RoomFields] = []
        switch action {
        case .score(let seat, let delta):
            guard display.scores.indices.contains(seat), (-9999...9999).contains(delta) else { return nil }
            let step = DoudizhuScoreReducer().reduce(state: .init(scores: display.scores),
                intent: .adjustScore(playerIndex: seat, delta: delta), at: Int64(at))
            guard step.accepted else { return nil }
            var row: RoomFields = ["actionType": .string(delta > 0 ? "SCORE_ADD" : "SCORE_SUBTRACT"),
                "description": .string(delta > 0 ? "score_add" : "score_subtract"), "scoreChange": .n(abs(delta)),
                "playerId": .n(seat+1), "playerName": .string(display.names[seat])]
            applyDoudizhuScores(step.state.scores, envelope: &env, record: &row)
            env.log(row, at: at)
            intents = [["kind": .string("AdjustScore"), "playerIndex": .n(seat), "delta": .n(delta)]]
        case .landlord(let seat,let others,let base,let power):
            guard display.scores.indices.contains(seat) else { return nil }
            let won = display.scores.indices.map { others ? $0 != seat : $0 == seat }
            return apply(.landlordRound(winners: won, base: base, multiplier: power), to: root, at: at)
        case .landlordRound(let won, let base, let power):
            guard won.count == display.scores.count else { return nil }
            let r = DoudizhuScoreReducer().reduce(state:.init(scores:display.scores),intent:.confirmRound(winners:won,baseScore:base,multiplierPower:power),at:Int64(at))
            guard r.accepted, case .roundConfirmed(let winners, let losers, let landlord, let farmers, let change, let scores)? = r.events.first else { return nil }
            var intent: RoomFields = ["kind": .string("ConfirmRound"), "baseScore": .n(base), "multiplier": .n(power),
                "roundDescription": .string("")]
            for i in 0..<4 { intent["w\(i+1)"] = .bool(won.indices.contains(i) && won[i]) }
            let team: (Int) -> CoScoreJSON = { .string("TEAM\($0+1)") }
            var row: RoomFields = ["actionType": .string("SCORE_ADD"), "description": .string("doudizhu_round"), "scoreChange": .n(change),
                "winners": .array(winners.map(team)), "losers": .array(losers.map(team)), "landlord": team(landlord), "farmers": .array(farmers.map(team))]
            applyDoudizhuScores(scores, envelope: &env, record: &row)
            env.log(row, at: at)
            intents = [intent]
        default:return nil
        }
        env.advance(intents,at:at,finished:false)
        return env.payload
    }

    private func applyGuandan(_ action: SpecialtyAction, to envelope: RoomSessionEnvelope, at: Int) -> RoomFields? {
        var env = envelope
        guard var current = guandan(env) else { return nil }
        var steps: [(GuandanSessionIntent, RoomFields)] = []
        switch action {
        case .sport("settle", let seat, let delta) where (0...1).contains(seat) && (1...3).contains(delta):
            guard [.notStarted, .playing].contains(current.phase) else { return nil }
            if current.phase == .notStarted { steps.append((.startMatch, ["kind": .string("StartMatch")])) }
            steps.append((.beginRoundResult(winner: seat == 0 ? .red : .blue),
                          ["kind": .string("BeginRoundResult"), "winner": .string(seat == 0 ? "RED" : "BLUE")]))
            steps.append((.applyRoundSettlement(step: delta), ["kind": .string("ApplyRoundSettlement"), "step": .n(delta)]))
        case .score(let seat, let delta) where (0...1).contains(seat) && (-13...13).contains(delta) && delta != 0:
            steps.append((.adjustRank(side: seat == 0 ? .red : .blue, delta: delta),
                          ["kind": .string("AdjustRank"), "side": .string(seat == 0 ? "RED" : "BLUE"), "delta": .n(delta)]))
        case .guandanCorrection(let red, let blue, let redRank, let blueRank):
            steps.append((.adminCorrect(redName: red, blueName: blue, redRank: redRank, blueRank: blueRank),
                          ["kind": .string("AdminCorrect"), "expectedState": .object(env.state),
                           "redName": .string(red), "blueName": .string(blue), "redRank": .string(redRank), "blueRank": .string(blueRank)]))
        case .sport("finish", _, _): steps.append((.finish, ["kind": .string("Finish")]))
        case .sport("reset", _, _):
            let start = GuandanMatchState.initial(redName: current.redTeam.name, blueName: current.blueTeam.name,
                aStageMode: current.aStageMode, passACondition: current.passACondition,
                tripleAFallbackRank: current.tripleAFallbackRank, tripleAFailAction: current.tripleAFailAction)
            guard let encoded = encodeGuandan(start) else { return nil }
            env.state = encoded
            env.settings["startedAt"] = .n(at)
            env.settings["finishedAt"] = .n(0)
            env.settings.removeValue(forKey: "manualEnd")
            env.settings["actions"] = .array([])
            env.advance([[:]], at: at, finished: false, resetWindow: true)
            return env.payload
        default: return nil
        }
        for (intent, _) in steps {
            let update = GuandanSessionReducer().reduce(state: current, intent: intent, at: Int64(at))
            guard update.accepted, update.state != current else { return nil }
            for event in update.events { logGuandan(event, before: current, after: update.state, into: &env, at: at) }
            current = update.state
        }
        guard let encoded = encodeGuandan(current) else { return nil }
        env.state = encoded
        let ended = current.phase == .finished
        env.settings["finishedAt"] = .n(ended ? at : 0)
        if case .sport("finish", _, _) = action { env.settings["manualEnd"] = .bool(true) }
        env.advance(steps.map { $0.1 }, at: at, finished: ended)
        return env.payload
    }
    private func applyDoudizhuScores(_ scores: [Int], envelope: inout RoomSessionEnvelope, record: inout RoomFields) {
        for (index, score) in scores.enumerated() {
            envelope.state["p\(index+1)"] = .n(score)
            record["team\(index+1)Score"] = .n(score)
        }
    }

    private func applyShengji(_ action: SpecialtyAction, to envelope: RoomSessionEnvelope, at: Int) -> RoomFields? {
        var env = envelope
        guard let left = env.state["leftIdx"]?.roomInt, let right = env.state["rightIdx"]?.roomInt else { return nil }
        let dealer = env.state["dealerLeft"]?.boolValue.map { $0 ? MatchSide.left : .right }
        let current = ShengjiTierState(leftIndex: left, rightIndex: right, finished: env.state["finished"]?.boolValue == true, dealer: dealer)
        let cmd: ShengjiTierIntent
        let settlesRound: Bool
        switch action {
        case .sport("dealer", let seat, _) where (0...1).contains(seat):
            cmd = .claimDealer(seat == 0 ? .left : .right); settlesRound = false
        case .sport("settle", let seat, let delta) where (0...1).contains(seat):
            cmd = .resolveRound(winner: seat == 0 ? .left : .right, delta: delta); settlesRound = true
        case .score(let seat, let delta) where (0...1).contains(seat) && (-13...13).contains(delta) && delta != 0:
            let side: MatchSide = seat == 0 ? .left : .right
            cmd = delta > 0 ? .addLevels(side: side, delta: delta) : .subtractLevels(side: side, delta: -delta)
            settlesRound = false
        default: return nil
        }
        let result = ShengjiTierReducer().reduce(state: current, intent: cmd, at: Int64(at))
        guard result.accepted, result.state != current else { return nil }
        let next = result.state
        env.state["leftIdx"] = .n(next.leftIndex); env.state["rightIdx"] = .n(next.rightIndex)
        env.state["dealerLeft"] = next.dealer.map { .bool($0 == .left) }; env.state["finished"] = .bool(next.finished)
        if settlesRound { env.settings["round"] = .n((env.settings["round"]?.roomInt ?? 0) + 1) }
        for event in result.events {
            var row: RoomFields = ["team1Score": .n(next.leftIndex+2), "team2Score": .n(next.rightIndex+2)]
            switch event {
            case .tierAdjusted(let add, let target, let delta, _, _):
                row["actionType"] = .string(add ? "SCORE_ADD" : "SCORE_SUBTRACT")
                row["description"] = .string(add ? "shengji_add" : "shengji_sub")
                row["scoreChange"] = .n(delta)
                row["team"] = .string(target == .left ? "TEAM1" : "TEAM2")
            case .dealerClaimed(let target, let initial):
                row["actionType"] = .string("SCORE_CHANGE"); row["description"] = .string(initial ? "claim_dealer" : "take_dealer")
                row["cardRecordOpCode"] = .string(initial ? "sj_claim_dealer" : "sj_take_dealer")
                row["team"] = .string(target == .left ? "TEAM1" : "TEAM2")
            default: continue
            }
            env.log(row, at: at)
        }
        env.advance([[:]], at: at, finished: next.finished, resetWindow: true)
        return env.payload
    }

    private func logGuandan(_ event: GuandanSessionEvent, before: GuandanMatchState, after: GuandanMatchState,
                            into env: inout RoomSessionEnvelope, at: Int) {
        let score = GuandanMatchState.rankDisplayScore
        let scores: RoomFields = ["team1Score": .n(score(after.redTeam.currentRank)), "team2Score": .n(score(after.blueTeam.currentRank))]
        switch event {
        case .matchStarted(let left, let right):
            env.log(["actionType": .string("GAME_START"), "team1Score": .n(left), "team2Score": .n(right),
                     "description": .string("game_start")], at: at)
        case .roundSettlementApplied(let winner, let step):
            let team = winner == .red ? "TEAM1" : "TEAM2"
            let beforeScore = score(winner == .red ? before.redTeam.currentRank : before.blueTeam.currentRank)
            let afterScore = score(winner == .red ? after.redTeam.currentRank : after.blueTeam.currentRank)
            var row = scores
            row["actionType"] = .string("SCORE_ADD"); row["team"] = .string(team)
            row["description"] = .string("guandan_upgrade"); row["scoreChange"] = .n(afterScore == beforeScore ? step : afterScore - beforeScore)
            env.log(row, at: at)
            guard let passSide = before.aStageTeam else { return }
            let succeeds = passSide == winner && step >= (before.passACondition == .doubleUp ? 3 : 2)
            var pass = scores
            pass["actionType"] = .string("SCORE_CHANGE"); pass["team"] = .string(passSide == .red ? "TEAM1" : "TEAM2")
            let code = succeeds ? "gd_pass_a_ok" : before.aStageMode == .tripleA ? "gd_pass_a_fail_triple" : "gd_pass_a_fail"
            let attempt = before.aFailCount(for: passSide) + 1
            if code == "gd_pass_a_fail_triple" && attempt >= 3 && before.tripleAFailAction == .lose {
                pass["description"] = .string("gd_triple_a_lose"); pass["cardRecordOpCode"] = .string("gd_triple_a_lose")
                env.log(pass, at: at)
            } else {
                pass["description"] = .string(code); pass["cardRecordOpCode"] = .string(code)
                if code == "gd_pass_a_fail_triple" { pass["scoreChange"] = .n(attempt) }
                env.log(pass, at: at)
                if code == "gd_pass_a_fail_triple" && attempt >= 3 {
                    pass.removeValue(forKey: "scoreChange")
                    pass["description"] = .string("gd_triple_a_fallback"); pass["cardRecordOpCode"] = .string("gd_triple_a_fallback")
                    pass["cardRecordPayload"] = .string(before.tripleAFallbackRank)
                    env.log(pass, at: at)
                }
            }
        case .passARecorded:
            break
        }
    }

}

struct RoomCardProgress: Codable {
    var revision: Int
    var cardRounds: [CardRound]? = nil
    var unoGames: [UnoSeriesGame]? = nil
    var actionCount: Int? = nil

    static func read(_ root: RoomFields) -> Self? {
        root["cardSeries"]?.objectValue.flatMap { RoomSessionEnvelope.decode(Self.self, $0) }
    }

    func writing(to root: RoomFields, revision: Int) -> RoomFields {
        var next = root
        var progress = self
        progress.revision = revision
        next["cardSeries"] = RoomSessionEnvelope.encode(progress).map(CoScoreJSON.object)
        return next
    }
}
