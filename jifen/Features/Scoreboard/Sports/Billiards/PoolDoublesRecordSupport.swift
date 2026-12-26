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
        callBlack: Bool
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
            bonus: bonus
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

/// 新开赛时按会员/免费次数决定逐杆记录是否生效；与九球配额相互独立。
enum PairDoublesShotAccess {
    private static let key = "pairDoublesShotRemaining"
    private static let enabledKey = "pairDoublesShotEnabled"

    static var defaultTracking: Bool {
        remaining() > 0 && (store.object(forKey: enabledKey) as? Bool ?? true)
    }
    private static let freeTrials = 3

    /// 正式运行时为 UserDefaults.standard；UI 测试（-UITest*）下改用 AppTestRuntime 的隔离 suite，
    /// 避免测试消耗写进安装态默认值，或受其它测试遗留数据影响。
    private static var store: UserDefaults { AppTestRuntime.persistenceDefaults }

#if DEBUG
    /// 仅供 UI 测试显式指定配额初始状态（必须在 AppTestRuntime.uiTests 模式）：
    /// -UITestPairDoublesShotQuotaReset 清掉逐杆剩余次数恢复默认 3 次；-UITestPairDoublesShotQuotaSet N 指定剩余 N 次。
    private static let didApplyUITestQuotaBootstrap: Void = {
        guard AppTestRuntime.mode == .uiTests else { return }
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-UITestPairDoublesShotQuotaReset") {
            store.removeObject(forKey: key)
            store.removeObject(forKey: enabledKey)
        } else if let idx = args.firstIndex(of: "-UITestPairDoublesShotQuotaSet"), idx + 1 < args.count, let n = Int(args[idx + 1]) {
            store.set(n, forKey: key)
        } else {
            return
        }
        store.synchronize()
    }()
#endif

    static func remaining() -> Int {
#if DEBUG
        _ = didApplyUITestQuotaBootstrap
#endif
        if SessionStore.shared.isVIP { return freeTrials }
        let value = store.object(forKey: key) == nil ? freeTrials : store.integer(forKey: key)
        return min(freeTrials, max(0, value))
    }

    @MainActor
    static func canUse() -> Bool {
        SessionStore.shared.isVIP || remaining() > 0
    }

    @MainActor
    static func start(trackBalls: Bool) -> Bool {
        guard !trackBalls || canUse() else { return false }
        store.set(trackBalls, forKey: enabledKey)
        guard trackBalls else { return false }
        if SessionStore.shared.isVIP { return true }
        let remaining = remaining()
        guard remaining > 0 else { return false }
        store.set(remaining - 1, forKey: key)
        store.synchronize()
        return true
    }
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
            "billiardsMode": AnyCodable("doubles"),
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
            "playerCount": AnyCodable(4)
        ]
        if let rulesValue = ThreePoolRulesCodec.anyCodable(rules) {
            extraData["poolDoubles"] = rulesValue
        }
        if let shotsValue = ThreePoolRulesCodec.jsonValue(match.shots) {
            extraData["poolShots"] = AnyCodable(shotsValue)
        }
        let resumeState = PairDoublesResumeState(rules: rules, first: match.first, flipped: flipped, match: match)
        let snapshot = PairDoublesRulesCodec.encode(resumeState)
        let team1 = names.count >= 2 ? names[0...1].joined(separator: "/") : (names.first ?? "")
        let team2 = names.count == 4 ? names[2...3].joined(separator: "/") : ""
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
            actions: [],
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

    static func restoreFromResume(
        extraData: [String: AnyCodable]?,
        stateSnapshot: Data?
    ) -> (match: PairMatch, flipped: Bool)? {
        if let state = PairDoublesRulesCodec.decode(PairDoublesResumeState.self, from: stateSnapshot),
           state.rules.names.count == 4, state.rules.target > 0,
           (0..<4).contains(state.first), state.first == state.match.first,
           state.rules == state.match.rules {
            let replayed = PoolDoubles.replay(rules: state.rules, first: state.first, shots: state.match.shots)
            if replayed == state.match {
                return (replayed, state.flipped)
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
        guard record.gameType == .eightBall else { return nil }
        return restoreFromResume(extraData: record.extraData, stateSnapshot: record.stateSnapshot)
    }

    static func emptyDraftCleanupNeeded(match: PairMatch) -> Bool {
        match.shots.isEmpty || match.shots.allSatisfy { $0.kind == .correct }
    }

    @MainActor
    static func prepareNewRules(_ rules: PairRules) -> PairRules {
        var next = rules
        next.trackBalls = PairDoublesShotAccess.start(trackBalls: rules.trackBalls)
        return next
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

    static func displayName(extraData: [String: AnyCodable]?) -> String? {
        guard let extraData,
              let rules = ThreePoolRulesCodec.fromExtraData(PairRules.self, extra: extraData, key: "poolDoubles"),
              rules.names.count == 4 else { return nil }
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
        let team1Name = names.count >= 2 ? names[0...1].joined(separator: " / ") : (names.first ?? "")
        let team2Name = names.count == 4 ? names[2...3].joined(separator: " / ") : ""
        let team1Score = scores.indices.contains(0) ? scores[0] : 0
        let team2Score = scores.indices.contains(1) ? scores[1] : 0
        let accepted = finished || match.done
        let live = !accepted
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
        let waiting = live ? match.next[1 - match.side] : -1
        var compact = LocalScoreboardDisplayState(
            gameID: GameType.eightBall.canonicalScoreboardIdentifier,
            title: NSLocalizedString("pair_title", value: "2V2", comment: "Doubles mode label"),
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
            "pairFlipped": .boolean(flipped),
            "pairTarget": .integer(match.rules.target),
            "pairRack": .integer(match.rack),
            "pairShooter": .integer(shooter),
            "pairWaiting": .integer(waiting),
            "pairSolid": .integer(match.solid),
            "pairTrackBalls": .boolean(match.rules.trackBalls == true),
            "pairPotted": .integers(match.potted),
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