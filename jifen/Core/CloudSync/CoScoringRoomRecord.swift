import Foundation
import RecordCore
import ScoreCore

/// The room is authoritative for scoring. Only an acknowledged host snapshot can become a local record.
@MainActor
enum CoScoringRoomRecord {
    static func make(id: UUID, gameType: String, project: CoScoreProjectState, end: Date, recordID: String? = nil) -> ScoreboardRecord? {
        guard let sport = ScoreCore.GameType(rawValue: gameType),
              let game = GameType(scoreCoreGameType: sport), !TennisRoomProject.types.contains(sport),
              let root = CoScoreS1WireCodec.unpackProjectScorePayload(project.payload) else { return nil }
        let display: ScoreboardDisplayState
        if let checkpoint = CoScoreBasketballCodec.decode(project, gameType: gameType),
           let frame = CoScoreBasketballDisplay.participants(
                gameType: gameType, state: checkpoint.state,
                updatedAt: Int64(end.timeIntervalSince1970 * 1_000), clockStarted: checkpoint.clockStarted
           ).first?["metadata"]?["displayState"]?.objectValue,
           let basketball = DisplayStateWireCodec.decode(frame.mapValues(\.anyValue)) {
            display = basketball
        } else if let s1 = CoScoreS1WireCodec.decode(project, gameType: sport) {
            display = CoScoreS1Display.displayState(checkpoint: s1, updatedAt: Int64(end.timeIntervalSince1970 * 1_000))
        } else if let view = NativeSpecialtyRoomCatalog.adapter(for: gameType)?.display(project) {
            display = view
        } else { return nil }

        let settings = root["settings"]?.objectValue
        let body = (root["session"] ?? root["game"] ?? root["native"]?["session"])?.objectValue ?? root
        let actions = root["actions"]?.arrayValue ?? settings?["actions"]?.arrayValue ?? settings?["baseActions"]?.arrayValue ?? []
        var steps: [DetailedScoreAction] = switch gameType {
        case "uno": MultiRoomRules(game: "uno").recordActions(root)
        case "eight_ball", "snooker": CueRoomRules(game: gameType).recordActions(root)
        case "nine_ball": NineBallRoomRules().recordActions(root)
        case "boxing" where actions.isEmpty: BoxingRoomRules().recordActions(root)
        default: actions.compactMap(detailedAction)
        }
        if ["eight_ball", "nine_ball", "snooker", "boxing"].contains(gameType), display.result?.ended == true,
           !steps.contains(where: { $0.type == .matchFinished }) {
            steps.append(.init(type: .matchFinished, epochMilliseconds: Int64(end.timeIntervalSince1970 * 1_000),
                               scores: display.teams.isEmpty ? (display.players ?? []).compactMap(\.score) : display.teams.map(\.score),
                               setScores: display.teams.compactMap(\.sets), operationCode: "game_end"))
        }
        let recordKey = recordID ?? id.uuidString
        let stored = ScoreboardRecordManager.shared.getRecordById(recordKey)
        if gameType == "uno", let series = RoomCardProgress.read(root) {
            let initial = DetailedScoreAction(type: .matchStarted,
                epochMilliseconds: root["startedAt"]?.roomInt.map(Int64.init), scores: [])
            let first = steps.first?.epochMilliseconds ?? .max
            let missing = max(0, (series.actionCount ?? 0) - steps.count)
            let prefix = (stored?.detailedActions ?? []).filter {
                $0.type != .matchStarted && $0.type != .matchFinished && ($0.epochMilliseconds ?? .max) < first
            }
            steps = [initial] + prefix.prefix(missing) + steps
        }
        if steps.isEmpty, let stored {
            steps = stored.detailedActions ?? []
        }
        let startedMilliseconds = settings?["startedAt"]?.intValue ?? body["startedAt"]?.intValue ?? root["startedAt"]?.intValue
            ?? body["intentTimeline"]?.arrayValue?.first?["at"]?.intValue
        let epoch = startedMilliseconds.flatMap { $0 > 0 ? $0 : nil }
        let start = min(end, epoch.map { Date(timeIntervalSince1970: Double($0) / 1_000) } ?? stored?.startTime ?? end)
        let players = display.teams.isEmpty ? display.players ?? [] : []
        var extras = stored?.extraData ?? [:]
        extras[ScoreboardRecordConfiguration.Key.scoreCoreGameType] = AnyCodable(sport.rawValue)
        var configuration: [String: AnyCodable]?
        if gameType == "nine_ball" {
            let rules = NineBallRoomRules()
            guard var state = rules.match(root) else { return nil }
            state.config.penaltyRules = rules.penaltyRules(root) ?? state.config.penaltyRules
            extras.merge(state.nineBallRecordExtras.mapValues(AnyCodable.init)) { _, current in current }
            configuration = state.nineBallRecordConfiguration.mapValues(AnyCodable.init)
        }
        var seriesScores: [Int]?
        var seriesWinner: ScoreboardWinnerIdentity?
        if RoomCardProgress.read(root) != nil {
            if gameType == "uno", let series = MultiRoomRules(game: gameType).roomSeries(root) {
                extras["sessionVersion"] = AnyCodable(1)
                extras["unoSeries"] = AnyCodable(UnoSeriesRecordCodec.encode(series) as Any)
                let table = UnoSeriesRules.standings(series)
                seriesScores = series.current.map { seat in table.first { $0.id == seat.id }?.score ?? seat.score }
                let winners = UnoSeriesRules.winnerIds(series)
                extras["winnerPlayerIds"] = AnyCodable(winners)
                if winners.count == 1 { seriesWinner = .participant(index: winners[0]) }
            } else if gameType == "guandan" || gameType == "shengji" {
                let rules = CardRoomRules(game: gameType)
                if let view = rules.project(root) {
                    let rounds = view.finished ? RoomCardProgress.read(root)?.cardRounds ?? [] : rules.roomRounds(root, view: view)
                    extras["sessionVersion"] = AnyCodable(1)
                    extras["cardRounds"] = AnyCodable(CardSeriesRecordCodec.encodeRounds(rounds))
                    if gameType == "guandan", let state = rules.guandanMatch(root) {
                        extras["guandanTripleAEnabled"] = AnyCodable(state.aStageMode == .tripleA)
                        extras["guandanPassACondition"] = AnyCodable(state.passACondition.rawValue)
                        extras["guandanTripleAFallbackRank"] = AnyCodable(state.tripleAFallbackRank)
                        extras["guandanTripleAFailAction"] = AnyCodable(state.tripleAFailAction.rawValue)
                        if let finishReason = state.finishReason {
                            extras["guandanFinishReason"] = AnyCodable(finishReason.rawValue)
                        }
                        extras["guandanPhase"] = AnyCodable(state.projectedPhaseName)
                        extras["guandanRedRank"] = AnyCodable(state.redTeam.currentRank)
                        extras["guandanBlueRank"] = AnyCodable(state.blueTeam.currentRank)
                        if let finalWinner = state.finalWinner {
                            extras["guandanFinalWinner"] = AnyCodable(finalWinner.rawValue)
                        }
                        extras["guandanRedAFailCount"] = AnyCodable(state.aFailCount(for: .red))
                        extras["guandanBlueAFailCount"] = AnyCodable(state.aFailCount(for: .blue))
                    }
                    let wins = CardSeriesRules.wins(rounds)
                    if rounds.count > 1 { seriesScores = [wins.left, wins.right] }
                    seriesWinner = wins.winner.map { .team($0 == .team1 ? .team0 : .team1) }
                }
            }
        }
        if !players.isEmpty {
            extras["players"] = AnyCodable(players.enumerated().map { index, player in
                ["name": player.name, "score": seriesScores?[index] ?? player.score ?? 0] as [String: Any]
            })
        }
        let first = display.teams.first
        let second = display.teams.dropFirst().first
        let outcome = display.result?.winnerID
        let winner: ScoreboardWinnerIdentity? = switch outcome {
        case "team_0": .team(.team0)
        case "team_1": .team(.team1)
        case "draw": nil
        default: players.firstIndex { $0.id == outcome }.map { .participant(index: $0) }
        }
        return ScoreboardRecord(id: recordKey, gameType: game, startTime: start, endTime: end,
            duration: end.timeIntervalSince(start), team1Name: first?.name ?? players.first?.name ?? "",
            team2Name: second?.name ?? players.dropFirst().first?.name ?? "",
            team1FinalScore: seriesScores?.first ?? first?.score ?? players.first?.score ?? 0,
            team2FinalScore: seriesScores?.dropFirst().first ?? second?.score ?? players.dropFirst().first?.score ?? 0,
            team1SetScore: first?.sets, team2SetScore: second?.sets, winnerIdentity: seriesWinner ?? winner,
            detailedActions: steps, totalScoreChanges: steps.filter { $0.type == .scoreChanged }.count,
            extraData: extras, projectConfiguration: configuration)
    }

    static func detailedAction(_ row: CoScoreJSON) -> DetailedScoreAction? {
        guard let raw = row["actionType"]?.stringValue else { return nil }
        let type: DetailedScoreActionType = switch raw {
        case "GAME_START": .matchStarted
        case "GAME_END": .matchFinished
        case "SET_END": .setFinished
        case "ROUND_END": .roundFinished
        case "SCORE_ADD", "SCORE_SUBTRACT", "SCORE_CHANGE", "EDIT_SCORE": .scoreChanged
        case "SIDE_CHANGE", "SWAP_SIDES": .sideChanged
        default: .stateChanged
        }
        let scores = (1...4).compactMap { row["team\($0)Score"]?.intValue }
        let sets = (1...4).compactMap { row["team\($0)SetScore"]?.intValue }
        let rawDelta = row["scoreChange"]?.intValue
        let normalizedScoreChange: Int? = if raw == "SCORE_SUBTRACT", let rawDelta, rawDelta > 0 {
            -rawDelta
        } else {
            rawDelta
        }
        func team(_ value: CoScoreJSON?) -> RecordTeam? {
            value?.stringValue.flatMap { RecordTeam(rawValue: $0.lowercased()) }
        }
        return .init(type: type, epochMilliseconds: row["timestamp"]?.intValue.map(Int64.init), team: team(row["team"]),
            scores: scores, setScores: sets, scoreChange: normalizedScoreChange,
            winner: team(row["winner"]), loser: team(row["loser"]), landlord: team(row["landlord"]),
            winners: row["winners"]?.arrayValue?.compactMap { team($0) },
            losers: row["losers"]?.arrayValue?.compactMap { team($0) },
            farmers: row["farmers"]?.arrayValue?.compactMap { team($0) },
            operationCode: row["cardRecordOpCode"]?.stringValue ?? row["description"]?.stringValue,
            operationPayload: row["cardRecordPayload"]?.stringValue,
            footballPeriod: row["footballPeriod"]?.intValue, footballElapsedSeconds: row["footballElapsedSeconds"]?.intValue)
    }
}
