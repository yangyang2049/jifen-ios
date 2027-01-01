import Foundation
import RecordCore
import PersistenceCore
import ScoreCore

// MARK: - 规则构造 / 编解码

enum PairDoublesRulesCodec {
    /// 统一构造 PairRules：空值表示关闭对应开关，与鸿蒙 PairRules 的可选字段语义一致。
    static func makeRules(
        names: [String],
        target: Int,
        receiving: Int,
        bonus: Int,
        byVisit: Bool,
        winnerBreak: Bool,
        randomTeams: Bool,
        trackBalls: Bool,
        callBlack: Bool,
        breakRunMultiplier: Double? = nil,
        tableRunMultiplier: Double? = nil
    ) -> PairRules {
        return PairRules(
            names: names,
            randomTeams: randomTeams,
            trackBalls: trackBalls,
            callBlack: callBlack,
            byVisit: byVisit,
            winnerBreak: winnerBreak,
            target: target,
            receiving: receiving,
            bonus: bonus,
            breakRunMultiplier: breakRunMultiplier,
            tableRunMultiplier: tableRunMultiplier
        )
    }

    static func encode<T: Encodable>(_ value: T) -> Data? {
        try? JSONEncoder().encode(value)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data?) -> T? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

// MARK: - 断点续赛状态

struct PairDoublesResumeState: Codable {
    var rules: PairRules
    var first: Int
    var flipped: Bool
    var match: PairMatch
}

// MARK: - 路由

enum PairDoublesRouting {
    /// 只有黑八 2V2 的新建 setup 或续赛快照命中双打路由；旧单打/三人存档不命中，保持原路由。
    static func isPair(setupResult: SportsSetupResult?, resumeSessionId: String?) -> Bool {
        if let setupResult {
            if setupResult.billiardsMode == "doubles" { return true }
            if setupResult.poolDoubles != nil { return true }
        }
        guard let resumeSessionId else { return false }
        if let session = ManualResumeSessionStore.load(recordID: resumeSessionId) {
            if PairDoublesRulesCodec.decode(PairDoublesResumeState.self, from: session.stateSnapshot) != nil {
                return true
            }
            if session.extraData?["poolDoubles"] != nil { return true }
        }
        return false
    }
}

// MARK: - 记录构建 / 还原 / 重开

enum PairDoublesRecordSupport {
    static let recordPrefix = "pairdoubles"

    static func winnerSide(score: [Int], target: Int, done: Bool, endedAt: Date?) -> Int? {
        guard endedAt != nil else { return nil }
        let left = score.indices.contains(0) ? score[0] : 0
        let right = score.indices.contains(1) ? score[1] : 0
        if left == right { return nil }
        if done {
            return left >= target ? 0 : 1
        }
        return left > right ? 0 : 1
    }

    static func makeRecord(
        match: PairMatch,
        flipped: Bool,
        recordID: String,
        startedAt: Date,
        endedAt: Date?,
        note: String?
    ) -> ScoreboardRecord {
        let rules = match.rules
        let names = rules.names
        let score = match.score
        let finished = endedAt != nil
        let early = finished && !match.done
        let end = endedAt ?? startedAt
        let winnerSide = early ? nil : winnerSide(score: score, target: rules.target, done: match.done, endedAt: endedAt)
        var winner: String?
        var winnerIdentity: ScoreboardWinnerIdentity?
        if let winnerSide {
            let teamID: TeamID = winnerSide == 0 ? .team0 : .team1
            winnerIdentity = .team(teamID)
            winner = winnerIdentity?.legacyToken
        }
        var extraData: [String: AnyCodable] = [
            "billiardsMode": AnyCodable(rules.singles ? "race" : "doubles"),
            "poolFirst": AnyCodable(match.first),
            "poolFlipped": AnyCodable(flipped),
            "maxSets": AnyCodable(rules.target),
            "endedEarly": AnyCodable(early),
            "redTopName": AnyCodable(names.count > 0 ? names[0] : ""),
            "redBottomName": AnyCodable(names.count > 1 ? names[1] : ""),
            "blueTopName": AnyCodable(names.count > 2 ? names[2] : ""),
            "blueBottomName": AnyCodable(names.count > 3 ? names[3] : ""),
            "eightBallHandicapRacks": AnyCodable(rules.bonus),
            "eightBallHandicapBeneficiary": AnyCodable(
                rules.receiving == 0 ? "team1" : (rules.receiving == 1 ? "team2" : "none")
            ),
            "playerCount": AnyCodable(rules.singles ? 2 : 4)
        ]
        if let ballHandicap = rules.ballHandicap,
           let handicapValue = ThreePoolRulesCodec.anyCodable(ballHandicap) {
            extraData["eightBallBallHandicap"] = handicapValue
        }
        if let rulesValue = ThreePoolRulesCodec.anyCodable(rules) {
            extraData["poolDoubles"] = rulesValue
        }
        if let shotsValue = ThreePoolRulesCodec.jsonValue(match.shots) {
            extraData["poolShots"] = AnyCodable(shotsValue)
        }
        // 逐杆时间戳写入动作时间线，供有效时长分段/退后台扣时使用。
        let shotTimes: [Int64] = match.shots.map(\.time).filter { $0 > 0 }.sorted()
        let shotActions: [String] = shotTimes.enumerated().map { index, at in
            "\(at)|snapshot|pool_shot_\(index)|\(score.map(String.init).joined(separator: ","))"
        }
        let resumeState = PairDoublesResumeState(rules: rules, first: match.first, flipped: flipped, match: match)
        let snapshot = PairDoublesRulesCodec.encode(resumeState)
        let team1: String
        let team2: String
        if rules.singles {
            let pair = PoolDoubles.raceShotNames(rules)
            team1 = pair[0]
            team2 = pair[1]
        } else {
            team1 = names.count >= 2 ? names[0...1].joined(separator: "/") : (names.first ?? "")
            team2 = names.count == 4 ? names[2...3].joined(separator: "/") : ""
        }
        return ScoreboardRecord(
            id: recordID,
            gameType: .eightBall,
            startTime: startedAt,
            endTime: finished ? end : nil,
            duration: end.timeIntervalSince(startedAt),
            team1Name: team1,
            team2Name: team2,
            team1FinalScore: score.indices.contains(0) ? score[0] : 0,
            team2FinalScore: score.indices.contains(1) ? score[1] : 0,
            team1SetScore: nil,
            team2SetScore: nil,
            winner: winner,
            winnerIdentity: winnerIdentity,
            actions: shotActions,
            detailedActions: nil,
            setResults: nil,
            totalScoreChanges: match.shots.count,
            extraData: extraData,
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: AnyCodable(ScoreCore.GameType.eightBall.rawValue)
            ],
            stateSnapshot: snapshot,
            note: note,
            status: finished ? .finished : .draft
        )
    }

    // Earlier versions added the clearance award to the rack score. Accept that
    // specific saved total on resume, but keep the replayed rack count for play.
    static func matchesSavedScore(_ saved: [Int], match: PairMatch) -> Bool {
        if saved == match.score { return true }
        guard match.rules.normalWinPoints == nil, match.rules.clearanceBonusEnabled == nil,
              PoolDoubles.hasClearanceBonus(match.rules) else { return false }
        var old = PoolDoubles.start(rules: match.rules, first: match.first).score
        for shot in match.shots where shot.kind == .win || shot.kind == .loss {
            let side = shot.kind == .win ? shot.seat / 2 : 1 - shot.seat / 2
            let award = PoolDoubles.clearancePoints(match.rules, clearance: shot.clearance)
            guard (0...1).contains(side), award == 1 || award == 2 || award == 3 else { return false }
            old[side] += Int(award)
        }
        return saved == old
    }

    static func restoreFromResume(
        extraData: [String: AnyCodable]?,
        stateSnapshot: Data?
    ) -> (match: PairMatch, flipped: Bool)? {
        if let state = PairDoublesRulesCodec.decode(PairDoublesResumeState.self, from: stateSnapshot),
           state.rules.names.count == 4, state.rules.target > 0,
           (0..<4).contains(state.first), state.first == state.match.first,
           state.rules == state.match.rules {
            let replayed = PoolDoubles.replay(rules: state.rules, first: state.first, shots: state.match.shots)
            var comparable = state.match
            if matchesSavedScore(comparable.score, match: replayed) {
                comparable.score = replayed.score
                if replayed == comparable { return (replayed, state.flipped) }
            }
        }
        guard let extraData,
              let rules = ThreePoolRulesCodec.fromExtraData(PairRules.self, extra: extraData, key: "poolDoubles"),
              rules.names.count == 4, rules.target > 0,
              let first = extraData["poolFirst"]?.value as? Int, (0...3).contains(first) else {
            return nil
        }
        guard let shots = ThreePoolRulesCodec.fromExtraData([PairShot].self, extra: extraData, key: "poolShots") else { return nil }
        let match = PoolDoubles.replay(rules: rules, first: first, shots: shots)
        let valid = match.shots.count == shots.count && zip(match.shots, shots).allSatisfy {
            $0.seat == $1.seat && $0.rack == $1.rack && $0.stroke == $1.stroke
        }
        guard valid else { return nil }
        let flipped = (extraData["poolFlipped"]?.value as? Bool) ?? false
        return (match, flipped)
    }

    static func restoreMatch(record: ScoreboardRecord) -> (match: PairMatch, flipped: Bool)? {
        guard record.gameType == .eightBall,
              var restored = restoreFromResume(extraData: record.extraData, stateSnapshot: record.stateSnapshot)
        else { return nil }
        let published = [record.team1FinalScore, record.team2FinalScore]
        if record.status == .finished, published != restored.match.score,
           matchesSavedScore(published, match: restored.match) {
            restored.match.score = published
            restored.match.done = !record.endedEarly && published.contains { $0 >= restored.match.rules.target }
        }
        return restored
    }

    static func emptyDraftCleanupNeeded(match: PairMatch) -> Bool {
        match.shots.isEmpty || match.shots.allSatisfy { $0.kind == .correct || $0.kind == .remaining || $0.kind == .handicap }
    }

    /// 结果页撤销结算：仅从本场已完赛记录回到草稿并返回可继续的 PairMatch。
    @MainActor
    static func reopenFinished(recordID: String, startedAt: Date, endedAt: Date) -> PairMatch? {
        let manager = ScoreboardRecordManager.shared
        guard let finished = manager.getRecordById(recordID) ?? manager.loadRecord(id: recordID),
              finished.status == .finished,
              abs(finished.startTime.timeIntervalSince(startedAt)) < 1.0,
              let end = finished.endTime, abs(end.timeIntervalSince(endedAt)) < 1.0,
              let restored = restoreMatch(record: finished) else {
            return nil
        }
        let before: PairMatch
        if restored.match.done, !restored.match.shots.isEmpty {
            before = PoolDoubles.replay(
                rules: restored.match.rules,
                first: restored.match.first,
                shots: Array(restored.match.shots.dropLast())
            )
        } else {
            before = restored.match
        }
        var draft = makeRecord(
            match: before,
            flipped: restored.flipped,
            recordID: recordID,
            startedAt: finished.startTime,
            endedAt: nil,
            note: finished.note
        )
        draft.note = finished.note
        draft.voiceNote = finished.voiceNote
        draft.syncMetadata = finished.syncMetadata
        do {
            try ScoreboardLifecyclePersistence.reopen(draft, replacing: finished)
        } catch {
            ScoreboardPersistenceFailureReporter.report(error, context: "Failed to reopen pair doubles draft \(recordID)")
            return nil
        }
        return before
    }

    static func recordedRules(extraData: [String: AnyCodable]?) -> PairRules? {
        guard let extraData,
              let rules = ThreePoolRulesCodec.fromExtraData(PairRules.self, extra: extraData, key: "poolDoubles"),
              rules.names.count == 4 else { return nil }
        return rules
    }

    static func displayName(extraData: [String: AnyCodable]?) -> String? {
        guard let rules = recordedRules(extraData: extraData) else { return nil }
        if rules.singles {
            let base = NSLocalizedString("race_shot_title", value: "8-Ball Race", comment: "Singles race shot mode label")
            let pair = PoolDoubles.raceShotNames(rules)
            return "\(base) · \(pair[0]) vs \(pair[1])"
        }
        let base = NSLocalizedString("pair_title", value: "2V2", comment: "Doubles mode label")
        return "\(base) · \(rules.names[0])/\(rules.names[1]) vs \(rules.names[2])/\(rules.names[3])"
    }

    // MARK: 本机投屏 / 外接屏

    static func syncSnapshot(
        match: PairMatch,
        flipped: Bool,
        startMs: Int64,
        endMs: Int64?,
        finished: Bool,
        themeID: String,
        fontID: String,
        scoreMultiplier: Double?,
        nameMultiplier: Double?,
        secondaryMultiplier: Double?,
        revision: UInt64
    ) -> LocalScoreboardDisplayState {
        let names = match.rules.names
        let scores = match.score
        let team1Name: String
        let team2Name: String
        if match.rules.singles {
            let pair = PoolDoubles.raceShotNames(match.rules)
            team1Name = pair[0]
            team2Name = pair[1]
        } else {
            team1Name = names.count >= 2 ? names[0...1].joined(separator: " / ") : (names.first ?? "")
            team2Name = names.count == 4 ? names[2...3].joined(separator: " / ") : ""
        }
        let team1Score = scores.indices.contains(0) ? scores[0] : 0
        let team2Score = scores.indices.contains(1) ? scores[1] : 0
        let accepted = finished || match.done
        let live = !accepted && startMs > 0 && endMs == nil
        let endMsValue: Int64 = endMs ?? -1
        let winner: Int
        if accepted {
            if team1Score == team2Score {
                winner = -1
            } else if match.done {
                winner = team1Score >= match.rules.target ? 0 : 1
            } else {
                winner = team1Score > team2Score ? 0 : 1
            }
        } else {
            winner = -1
        }
        let shooter = live ? match.next[match.side] : -1
        let waiting = live && !match.rules.singles ? match.next[1 - match.side] : -1
        var compact = LocalScoreboardDisplayState(
            gameID: GameType.eightBall.canonicalScoreboardIdentifier,
            title: match.rules.singles
                ? NSLocalizedString("race_shot_title", value: "8-Ball Race", comment: "Singles race shot mode label")
                : NSLocalizedString("pair_title", value: "2V2", comment: "Doubles mode label"),
            leftName: team1Name,
            rightName: team2Name,
            leftScore: "\(team1Score)",
            rightScore: "\(team2Score)",
            leftDetail: nil,
            rightDetail: nil,
            themeID: themeID,
            fontID: fontID,
            scoreMultiplier: scoreMultiplier,
            nameMultiplier: nameMultiplier,
            secondaryMultiplier: secondaryMultiplier,
            finished: accepted,
            revision: revision
        )
        let teams = [
            ScoreboardDisplayTeam(id: "team_0", name: team1Name, score: team1Score, order: 0),
            ScoreboardDisplayTeam(id: "team_1", name: team2Name, score: team2Score, order: 1)
        ]
        let players = (0..<4).map { seat -> ScoreboardDisplayPlayer in
            ScoreboardDisplayPlayer(
                id: "pair_player_\(seat)",
                name: names.indices.contains(seat) ? names[seat] : "",
                score: 0,
                order: seat
            )
        }
        let sportState: [String: ScoreboardDisplayValue] = [
            "pairNames": .strings(names),
            "pairSingles": .boolean(match.rules.singles),
            "pairFlipped": .boolean(flipped),
            "pairTarget": .integer(match.rules.target),
            "pairRack": .integer(match.rack),
            "pairShooter": .integer(shooter),
            "pairWaiting": .integer(waiting),
            "pairSolid": .integer(match.solid),
            "pairTrackBalls": .boolean(match.rules.trackBalls == true),
            "pairPotted": .integers(match.potted + match.handicapRemoved),
            "pairOpening": .boolean(match.opening),
            "pairFree": .boolean(match.free),
            "pairBehind": .boolean(match.behind),
            "pairStart": .integer(Int(startMs)),
            "pairEnd": .integer(Int(endMsValue)),
            "pairWinner": .integer(winner)
        ]
        var value = ScoreboardDisplayState.enriched(
            compact: compact,
            layoutKind: .poolDoubles,
            orientation: .landscape,
            players: players,
            sportState: sportState
        )
        value.teams = teams
        let multipliers = value.appearance.fontSizeMultipliers
        value.appearance = .init(snapshot: ScoreboardAppearanceSnapshot.current(styleID: ScoreboardStyleID(gameType: .eightBall)),
                                 fontCode: fontID)
        value.appearance.fontSizeMultipliers = multipliers
        if winner >= 0 {
            value.result = ScoreboardDisplayResult(
                ended: true,
                winnerID: "team_\(winner)",
                finalScores: [
                    "team_0": ScoreboardDisplayFinalScore(score: team1Score),
                    "team_1": ScoreboardDisplayFinalScore(score: team2Score)
                ]
            )
        }
        compact.externalState = value
        return compact
    }
}
