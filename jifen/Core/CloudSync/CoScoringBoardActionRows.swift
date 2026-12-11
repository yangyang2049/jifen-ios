import RecordCore

/// Existing local record events become the Android room's base action history.
enum CoScoringBoardActionRows {
    static func encode(_ actions: [DetailedScoreAction]) -> [CoScoreJSON] {
        actions.compactMap { action in
            let type: String
            switch action.type {
            case .matchStarted: type = "GAME_START"
            case .matchFinished: type = "GAME_END"
            case .setFinished: type = "SET_END"
            case .roundFinished: type = "ROUND_END"
            case .periodFinished: type = "PERIOD_END"
            case .scoreChanged:
                if action.operationCode?.hasPrefix("tt_") == true || action.operationCode?.hasPrefix("bd_") == true {
                    type = "TABLE_TENNIS_EVENT"
                } else {
                    type = (action.scoreChange ?? 0) < 0 ? "SCORE_SUBTRACT" : "SCORE_ADD"
                }
            case .sideChanged: type = "SIDE_CHANGE"
            case .stateChanged, .serveChanged, .timeout, .foul, .undo, .reset:
                if action.operationCode?.hasPrefix("tt_") == true || action.operationCode?.hasPrefix("bd_") == true {
                    type = "TABLE_TENNIS_EVENT"
                } else {
                    type = "SCORE_CHANGE"
                }
            }
            guard let time = action.epochMilliseconds else { return nil }
            var row: RoomFields = ["timestamp": .n(Int(time)), "actionType": .string(type)]
            for (index, score) in action.scores.enumerated() { row["team\(index + 1)Score"] = .n(score) }
            for (index, score) in action.setScores.enumerated() { row["team\(index + 1)SetScore"] = .n(score) }
            row["team"] = action.team.map { .string($0.rawValue.uppercased()) }
            row["scoreChange"] = action.scoreChange.map { delta in
                .n(type == "SCORE_SUBTRACT" ? Int(clamping: delta.magnitude) : delta)
            }
            row["setNumber"] = action.setNumber.map(CoScoreJSON.n)
            row["roundNumber"] = action.roundNumber.map(CoScoreJSON.n)
            row["footballPeriod"] = action.footballPeriod.map(CoScoreJSON.n)
            row["footballElapsedSeconds"] = action.footballElapsedSeconds.map(CoScoreJSON.n)
            row["winner"] = action.winner.map { .string($0.rawValue.uppercased()) }
            row["loser"] = action.loser.map { .string($0.rawValue.uppercased()) }
            row["landlord"] = action.landlord.map { .string($0.rawValue.uppercased()) }
            row["winners"] = action.winners.map { .array($0.map { .string($0.rawValue.uppercased()) }) }
            row["losers"] = action.losers.map { .array($0.map { .string($0.rawValue.uppercased()) }) }
            row["farmers"] = action.farmers.map { .array($0.map { .string($0.rawValue.uppercased()) }) }
            row["cardRecordOpCode"] = action.operationCode.map(CoScoreJSON.string)
            row["description"] = (action.operationCode ?? action.summary).map(CoScoreJSON.string)
            row["cardRecordPayload"] = action.operationPayload.map(CoScoreJSON.string)
            return .object(row)
        }
    }
}
