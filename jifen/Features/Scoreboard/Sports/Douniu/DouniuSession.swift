import Foundation
import RecordCore
import ScoreCore

// MARK: - Douniu session / record coordination
//
// Bridges the pure DouniuRules state machine with setup results and persisted
// ScoreboardRecord payloads. Pure synchronous helpers so the scoreboard view
// and the record-detail page can share one conversion path.

extension DouniuSession {
    // MARK: Default seat naming

    /// 斗牛默认座位名统一为同一编号家族：中文「选手1/2/3/4」、英文「Player 1/2/3/4」。
    /// 1、2 号位沿用 player1_name / player2_name；3、4 号位按同一编号模板派生，
    /// 不再混入多人计分的「玩家 3 / 玩家 4」。已保存或用户自定义的姓名不经过此处，不受影响。
    static func defaultNames(count: Int) -> [String] {
        let total = max(0, count)
        guard total > 0 else { return [] }
        let pair = DefaultParticipantNames.resolve(for: .douniu)
        var names = [pair.left, pair.right]
        if total > 2 {
            for number in 3...total {
                names.append(defaultNumberedName(number))
            }
        }
        return Array(names.prefix(total))
    }

    static func defaultName(forSeatIndex index: Int) -> String {
        let number = max(1, index + 1)
        let names = defaultNames(count: max(2, number))
        return index < names.count ? names[index] : "#\(number)"
    }

    private static func defaultNumberedName(_ number: Int) -> String {
        let pair = DefaultParticipantNames.resolve(for: .douniu)
        let templates = [
            pair.left,
            NSLocalizedString("player1_name", value: "Player 1", comment: "")
        ]
        for template in templates {
            let trimmed = template.trimmingCharacters(in: .whitespacesAndNewlines)
            if let range = trimmed.range(of: "[0-9]+$", options: .regularExpression) {
                return trimmed.replacingCharacters(in: range, with: "\(number)")
            }
        }
        return DefaultParticipantNames.numberedPlayer(number)
    }

    // MARK: Setup bridge

    static func config(from setup: SportsSetupResult?) -> DouniuConfig {
        let mode = DouniuRules.normalizeMode(setup?.douniuMode)
        let raw = DouniuConfig(
            mode: mode,
            playerCount: setup?.douniuPlayerCount ?? 0,
            target: setup?.douniuTarget ?? 0,
            scoringSystem: DouniuRules.normalizeScoringSystem(setup?.douniuScoringSystem)
        )
        return DouniuRules.normalizeConfig(raw)
    }

    static func names(from setup: SportsSetupResult?, config: DouniuConfig) -> [String] {
        let count = DouniuRules.playerCount(config: config)
        let fallbacks = defaultNames(count: count)
        let raw = [
            setup?.team1Name ?? "",
            setup?.team2Name ?? "",
            setup?.team3Name ?? "",
            setup?.team4Name ?? ""
        ]
        return (0..<count).map { index in
            let trimmed = (index < raw.count ? raw[index] : "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
            return index < fallbacks.count ? fallbacks[index] : "#\(index + 1)"
        }
    }

    // MARK: Record construction

    static func makeRecord(state: DouniuState, showMatchTime: Bool, endDate: Date? = nil) -> ScoreboardRecord {
        let views = DouniuRules.playerViews(state)
        let count = views.count
        let payload: [[String: Any]] = views.map { view in
            [
                "playerId": view.id,
                "name": view.name,
                "finalScore": view.score,
                "score": view.score,
                "makes": view.makes,
                "misses": view.misses,
                "stops": view.stops,
                "pointsByValue": view.pointsByValue
            ]
        }
        let winnerIds: [Int] = {
            if state.finished && state.endReason == .natural && state.winnerId > 0 {
                return [state.winnerId]
            }
            return []
        }()
        let snapshot = DouniuRules.serializeState(state)
        let douniu: [String: Any] = [
            "rulesVersion": state.version,
            "mode": state.config.mode.rawValue,
            "playerCount": count,
            "target": state.config.target,
            "scoringSystem": state.config.scoringSystem.rawValue,
            "snapshot": snapshot,
            "winnerPlayerIds": winnerIds,
            "endReason": state.endReason.rawValue,
            "totalBalls": state.events.count,
            "showMatchTime": showMatchTime
        ]
        var extraData: [String: AnyCodable] = [
            "players": AnyCodable(payload),
            "playerCount": AnyCodable(count),
            "targetScore": AnyCodable(state.config.target),
            "winnerPlayerIds": AnyCodable(winnerIds),
            "showMatchTime": AnyCodable(showMatchTime),
            "ruleProfileVersion": AnyCodable(state.version),
            "douniu": AnyCodable(douniu),
            "douniuMode": AnyCodable(state.config.mode.rawValue),
            "douniuPlayerCount": AnyCodable(count),
            "douniuTarget": AnyCodable(state.config.target),
            "douniuScoringSystem": AnyCodable(state.config.scoringSystem.rawValue)
        ]
        if state.endReason == .early {
            extraData["endedEarly"] = AnyCodable(true)
        }

        let startTime = Date(timeIntervalSince1970: Double(state.startedAt) / 1000.0)
        var endTime: Date?
        var duration: TimeInterval?
        if state.finished {
            let endMs = max(state.endedAt, state.lastActionAt)
            let end = endDate ?? Date(timeIntervalSince1970: Double(endMs) / 1000.0)
            endTime = end
            duration = end.timeIntervalSince(startTime)
        }
        var winnerIdentity: ScoreboardWinnerIdentity?
        var winnerToken: String?
        if state.finished && state.endReason == .natural && state.winnerId > 0 {
            let identity = ScoreboardWinnerIdentity.participant(index: state.winnerId - 1)
            winnerIdentity = identity
            winnerToken = identity.legacyToken
        }
        let totalMakes = state.players.reduce(0) { $0 + $1.makes }

        return ScoreboardRecord(
            id: state.id,
            gameType: .douniu,
            startTime: startTime,
            endTime: endTime,
            duration: duration,
            team1Name: views.first?.name ?? "",
            team2Name: views.count > 1 ? views[1].name : "",
            team1FinalScore: views.first?.score ?? 0,
            team2FinalScore: views.count > 1 ? views[1].score : 0,
            winner: winnerToken,
            winnerIdentity: winnerIdentity,
            actions: [],
            totalScoreChanges: totalMakes,
            extraData: extraData,
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: AnyCodable(ScoreCore.GameType.douniu.rawValue)
            ],
            stateSnapshot: snapshot.data(using: .utf8),
            status: state.finished ? .finished : .draft
        )
    }

    // MARK: Record reading

    static func restore(from record: ScoreboardRecord?) -> DouniuState? {
        guard let record, record.gameType == .douniu else { return nil }
        let nested = douniuDict(record)
        var state = DouniuRules.parseState(stringValue(nested["snapshot"]))
        if state == nil {
            state = DouniuRules.parseState(data: record.stateSnapshot)
        }
        guard var restored = state else { return nil }
        if restored.id.isEmpty { restored.id = record.id }
        return restored
    }

    static func showMatchTime(from record: ScoreboardRecord?) -> Bool {
        guard let record else { return false }
        let nested = douniuDict(record)
        if let nestedFlag = boolValue(nested["showMatchTime"]) { return nestedFlag }
        if let topFlag = boolValue(record.extraData?["showMatchTime"]?.value) { return topFlag }
        return false
    }

    static func recordModel(from record: ScoreboardRecord) -> DouniuRecordModel? {
        guard record.gameType == .douniu else { return nil }
        let showTime = showMatchTime(from: record)
        if let state = restore(from: record) {
            return DouniuRecordModel(
                state: state,
                config: state.config,
                names: state.players.map(\.name),
                scores: state.players.map(\.score),
                finished: state.finished,
                winnerId: state.winnerId,
                endReason: state.endReason,
                events: state.events,
                players: DouniuRules.playerViews(state),
                showMatchTime: showTime,
                degraded: false
            )
        }

        let config = fallbackConfig(from: record)
        let count = DouniuRules.playerCount(config: config)
        let extracted = degradedSeats(from: record, count: count)
        let nested = douniuDict(record)
        let extra = extraValues(record)
        let finished = record.status != .draft
        var winnerIds = intArray(extra["winnerPlayerIds"])
        if winnerIds.isEmpty { winnerIds = intArray(nested["winnerPlayerIds"]) }
        var winnerId = winnerIds.first { $0 >= 1 && $0 <= count } ?? 0
        if winnerId == 0,
           let identity = record.winnerIdentity,
           case .participant(let index) = identity,
           index >= 0, index < count {
            winnerId = index + 1
        }
        var endReason: DouniuEndReason = .none
        if let rawReason = stringValue(nested["endReason"]),
           let parsed = DouniuEndReason(rawValue: rawReason) {
            endReason = parsed
        } else if boolValue(extra["endedEarly"]) == true {
            endReason = .early
        }
        if endReason == .none {
            if winnerId > 0 {
                endReason = .natural
            } else if finished {
                endReason = .early
            }
        }
        if endReason != .natural || !finished {
            winnerId = 0
        }
        if endReason == .natural && winnerId == 0 {
            endReason = finished ? .early : .none
        }

        return DouniuRecordModel(
            state: nil,
            config: config,
            names: extracted.names,
            scores: extracted.scores,
            finished: finished,
            winnerId: winnerId,
            endReason: endReason,
            events: [],
            players: [],
            showMatchTime: showTime,
            degraded: true
        )
    }

    static func displayName(for record: ScoreboardRecord) -> String? {
        guard record.gameType == .douniu else { return nil }
        let config = restore(from: record)?.config ?? fallbackConfig(from: record)
        switch config.mode {
        case .duel:
            return NSLocalizedString("douniu_record_title_duel", value: "斗牛 · 1V1", comment: "Douniu record title (1v1)")
        case .wheel:
            let format = NSLocalizedString("douniu_record_title_wheel", value: "斗牛 · %d人车轮战", comment: "Douniu record title (wheel)")
            return String(format: format, DouniuRules.playerCount(config: config))
        }
    }

    static func setup(from record: ScoreboardRecord) -> SportsSetupResult? {
        guard record.gameType == .douniu else { return nil }
        let config: DouniuConfig
        let names: [String]
        if let state = restore(from: record) {
            config = state.config
            names = state.players.map(\.name)
        } else {
            config = fallbackConfig(from: record)
            names = degradedSeats(from: record, count: DouniuRules.playerCount(config: config)).names
        }
        var setup = SportsSetupResult(
            team1Name: names.first ?? "",
            team2Name: names.count > 1 ? names[1] : ""
        )
        setup.team3Name = names.count > 2 ? names[2] : nil
        setup.team4Name = names.count > 3 ? names[3] : nil
        setup.douniuMode = config.mode.rawValue
        setup.douniuPlayerCount = config.playerCount
        setup.douniuTarget = config.target
        setup.douniuScoringSystem = config.scoringSystem.rawValue
        setup.showMatchTime = showMatchTime(from: record)
        return setup
    }

    // MARK: Private decoding helpers

    private static func extraValues(_ record: ScoreboardRecord) -> [String: Any] {
        (record.extraData ?? [:]).mapValues { $0.value }
    }

    private static func dictionaryValue(_ value: Any?) -> [String: Any]? {
        if let dict = value as? [String: Any] { return dict }
        if let dict = value as? [String: AnyCodable] { return dict.mapValues { $0.value } }
        return nil
    }

    private static func arrayValue(_ value: Any?) -> [Any]? {
        if let array = value as? [Any] { return array }
        if let array = value as? [AnyCodable] { return array.map { $0.value } }
        return nil
    }

    private static func stringValue(_ value: Any?) -> String? {
        value as? String
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let int = value as? Int { return int }
        if let int64 = value as? Int64 { return Int(clamping: int64) }
        if let double = value as? Double { return Int(double) }
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }

    private static func boolValue(_ value: Any?) -> Bool? {
        if let bool = value as? Bool { return bool }
        if let int = value as? Int { return int != 0 }
        if let string = value as? String { return (string as NSString).boolValue }
        return nil
    }

    private static func intArray(_ value: Any?) -> [Int] {
        (arrayValue(value) ?? []).compactMap { intValue($0) }
    }

    private static func douniuDict(_ record: ScoreboardRecord) -> [String: Any] {
        dictionaryValue(record.extraData?["douniu"]?.value) ?? [:]
    }

    /// Config recovered from extra fields when the snapshot is missing/corrupt.
    private static func fallbackConfig(from record: ScoreboardRecord) -> DouniuConfig {
        let extra = extraValues(record)
        let nested = douniuDict(record)
        let mode = DouniuRules.normalizeMode(
            stringValue(extra["douniuMode"]) ?? stringValue(nested["mode"])
        )
        let count = intValue(extra["douniuPlayerCount"])
            ?? intValue(nested["playerCount"])
            ?? intValue(extra["playerCount"])
        let target = intValue(extra["douniuTarget"])
            ?? intValue(nested["target"])
            ?? intValue(extra["targetScore"])
        let scoring = DouniuRules.normalizeScoringSystem(
            stringValue(extra["douniuScoringSystem"]) ?? stringValue(nested["scoringSystem"])
        )
        return DouniuRules.normalizeConfig(
            DouniuConfig(
                mode: mode,
                playerCount: count ?? 0,
                target: target ?? 0,
                scoringSystem: scoring
            )
        )
    }

    private struct DegradedSeatPayload {
        let id: Int
        let name: String
        let score: Int
    }

    private static func degradedSeats(
        from record: ScoreboardRecord,
        count: Int
    ) -> (names: [String], scores: [Int]) {
        let extra = extraValues(record)
        var payload: [DegradedSeatPayload] = []
        if let rawPlayers = arrayValue(extra["players"]) {
            for (index, item) in rawPlayers.enumerated() {
                guard let dict = dictionaryValue(item) else { continue }
                let id = intValue(dict["playerId"]) ?? (index + 1)
                let name = stringValue(dict["name"]) ?? ""
                let score = intValue(dict["finalScore"]) ?? intValue(dict["score"]) ?? 0
                payload.append(DegradedSeatPayload(id: id, name: name, score: score))
            }
        }
        var byId: [Int: DegradedSeatPayload] = [:]
        for entry in payload where byId[entry.id] == nil {
            byId[entry.id] = entry
        }
        let fallbackNames = defaultNames(count: count)
        let recordNames = [record.team1Name, record.team2Name]
        let recordScores = [record.team1FinalScore, record.team2FinalScore]

        var names: [String] = []
        var scores: [Int] = []
        for index in 0..<count {
            let entry = byId[index + 1] ?? (index < payload.count ? payload[index] : nil)
            var name = (entry?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty, index < recordNames.count {
                name = recordNames[index].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if name.isEmpty {
                name = index < fallbackNames.count ? fallbackNames[index] : "#\(index + 1)"
            }
            let score: Int
            if let entry {
                score = entry.score
            } else if index < recordScores.count {
                score = recordScores[index]
            } else {
                score = 0
            }
            names.append(name)
            scores.append(score)
        }
        return (names, scores)
    }
}