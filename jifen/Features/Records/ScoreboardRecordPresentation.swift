import Foundation
import RecordCore
import ScoreCore

/// Local and synced records share the same list labels and score hierarchy.
/// Foreign payloads stay opaque; their common envelope supplies the fallback.
struct RecordListPresentation {
    struct MatchupPair: Equatable {
        let left: String
        let right: String
    }

    static var vsSeparator: String {
        // `vs_separator` 在各生成语言中常不带空格（如 fr="c."、ja="vs"），拼接时必须补回两侧空格。
        let raw = NSLocalizedString("vs_separator", value: " vs ", comment: "")
        let core = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return core.isEmpty ? " vs " : " \(core) "
    }

    var gameType: GameType?
    var title: String
    var matchupPair: MatchupPair?
    var names: String?
    var time: String
    var project: String?
    var duration: TimeInterval?
    var mahjongHandsText: String? = nil
    var score: String?
    var participantCount = 2
    var isSyncedFromWatch = false
    var isDraft = false
    var endedEarly = false

    init(_ record: ScoreboardRecordSummary) {
        gameType = record.gameType
        time = record.time
        project = record.competitionDisplayName
        duration = record.duration
        isSyncedFromWatch = record.isSyncedFromWatch
        isDraft = record.isDraft
        endedEarly = !record.isDraft && record.endedEarly

        if record.gameType == .mahjong {
            let finished = record.status == .finished && !record.endedEarly && !record.winnerSuppressed
            let players = finished
                ? RecordStandings.mahjongPlayers(extraData: record.extraData, fallbackParticipants: record.displayParticipants)
                : []
            let standings = RecordStandings.rankRecordPlayers(players)
            let leaders = standings.filter { $0.rank == 1 }
            if !leaders.isEmpty {
                if leaders.count == 1 {
                    title = String.localizedStringWithFormat(
                        NSLocalizedString("record_first_player", value: "第一名 · %1$@", comment: ""),
                        leaders[0].name
                    )
                } else if leaders.count == players.count {
                    title = NSLocalizedString("game_over_draw", value: "平局", comment: "")
                } else {
                    title = String.localizedStringWithFormat(
                        NSLocalizedString("record_tied_first", value: "%1$d 人并列第一", comment: ""),
                        leaders.count
                    )
                }
                score = String.localizedStringWithFormat(
                    NSLocalizedString("record_mahjong_score", value: "%1$@ 分", comment: ""),
                    String(leaders[0].finalScore)
                )
                if let hands = RecordStandings.mahjongHandsPlayed(extraData: record.extraData), hands > 0 {
                    mahjongHandsText = String.localizedStringWithFormat(
                        NSLocalizedString("record_mahjong_hands", value: "%1$d 局", comment: ""),
                        hands
                    )
                }
            } else {
                title = record.competitionDisplayName
                if let hands = RecordStandings.mahjongHandsPlayed(extraData: record.extraData) {
                    score = String.localizedStringWithFormat(
                        NSLocalizedString("record_mahjong_hands", value: "%1$d 局", comment: ""),
                        hands
                    )
                } else {
                    score = nil
                }
            }
            participantCount = 2
            return
        }

        title = record.displayMatchTitle
        if record.configuredMatchTitle != nil {
            let players = record.displayParticipants.map(\.name)
            names = players.isEmpty
                ? "\(record.team1Name)\(Self.vsSeparator)\(record.team2Name)"
                : players.joined(separator: Self.vsSeparator)
        } else if record.displayParticipants.isEmpty,
                  !record.team1Name.isEmpty, !record.team2Name.isEmpty {
            matchupPair = MatchupPair(left: record.team1Name, right: record.team2Name)
        } else if record.displayParticipants.count == 2 {
            matchupPair = MatchupPair(
                left: record.displayParticipants[0].name,
                right: record.displayParticipants[1].name
            )
        }
        score = record.displayScore()
        participantCount = max(2, record.displayParticipants.count)
    }

    init(_ record: GameRecordSummary) {
        gameType = record.gameType
        title = record.title
        time = record.time
        duration = record.duration
        score = record.winner.map { "\($0) \(NSLocalizedString("wins", value: "获胜", comment: ""))" }
    }

    init(_ record: PersonalRecordEnvelope) {
        if let native = PersonalCloudRecordDecoder.scoreboard(record) {
            self = RecordListPresentation(ScoreboardRecordSummary(from: native))
            isSyncedFromWatch = isSyncedFromWatch || record.origin.sourceSystem == "watch"
            return
        }
        if let native = PersonalCloudRecordDecoder.timer(record) {
            self = RecordListPresentation(native)
            return
        }
        gameType = ScoreCore.GameType(rawValue: record.project).map { GameType(scoreCoreGameType: $0) }
            ?? GameType.allCases.first { $0.canonicalScoreboardIdentifier == record.project }
        let projectName = ScoreCore.GameType(rawValue: record.project)?.scoreboardDisplayName ?? gameType?.displayName
        project = projectName
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        time = formatter.string(from: Date(timeIntervalSince1970: Double(record.playedAt) / 1_000))
        duration = record.summary["durationMs"]?.integer.map { Double($0) / 1_000 }
        isSyncedFromWatch = record.origin.sourceSystem == "watch"
        isDraft = record.isDraftNativePayload

        var playerNames: [String] = []
        var playerScores: [String] = []
        if case .array(let players) = record.summary["players"] {
            for case .object(let player) in players {
                if let name = player["name"]?.string, !name.isEmpty { playerNames.append(name) }
                if let value = player["score"]?.integer { playerScores.append(String(value)) }
            }
        }
        if playerNames.isEmpty {
            let left = record.summary["leftName"]?.string
                ?? Self.sideName(record.participants, keys: ["side:0", "A"])
            let right = record.summary["rightName"]?.string
                ?? Self.sideName(record.participants, keys: ["side:1", "B"])
            playerNames = [left, right].compactMap { $0 }.filter { !$0.isEmpty }
            if playerNames.isEmpty { playerNames = record.participants.map(\.nameSnapshot).filter { !$0.isEmpty } }
        }
        let savedTitle = record.summary["title"]?.string.flatMap { $0.isEmpty || $0 == record.project ? nil : $0 }
        if record.kind == "timer" {
            title = projectName ?? savedTitle ?? identityText("record_detail", "记录详情")
            project = nil
        } else {
            let nameLine = playerNames.joined(separator: Self.vsSeparator)
            title = nameLine.isEmpty ? (projectName ?? savedTitle ?? identityText("record_detail", "记录详情")) : nameLine
            if record.origin.sourceSystem == "group", let savedTitle {
                title = savedTitle
                names = nameLine.isEmpty ? nil : nameLine
            }
            if !playerScores.isEmpty {
                score = playerScores.joined(separator: " : ")
            } else if let left = record.summary["leftScore"]?.integer, let right = record.summary["rightScore"]?.integer {
                score = "\(left) : \(right)"
            }
            participantCount = max(2, playerNames.count)
        }
    }

    private static func sideName(_ participants: [PersonalWireParticipant], keys: Set<String>) -> String? {
        let names = participants.filter { $0.sideKey.map(keys.contains) == true }.map(\.nameSnapshot).filter { !$0.isEmpty }
        return names.isEmpty ? nil : names.joined(separator: " / ")
    }
}

/// Missing version metadata denotes the historical
/// cumulative rules; opening a record never replays it under current rules.
enum NineBallRecordRuleVersionPolicy {
    static func resolve(
        extraData: [String: AnyCodable]?,
        projectConfiguration: [String: AnyCodable]?,
        stateSnapshot: Data? = nil
    ) -> Int {
        if let version = version(extraData?["chaseRuleVersion"]?.value) { return version }
        if let version = version(projectConfiguration?["nineBallRuleVersion"]?.value) { return version }
        if let version = version(extraData?["nineBallRuleVersion"]?.value) { return version }
        if let version = version(projectConfiguration?["chaseRuleVersion"]?.value) { return version }
        guard let stateSnapshot,
              let root = try? JSONSerialization.jsonObject(with: stateSnapshot) as? [String: Any] else {
            return 1
        }
        if let version = version(root["ruleVersion"]) { return version }
        if let state = root["state"] as? [String: Any], let version = version(state["ruleVersion"]) {
            return version
        }
        if let current = root["currentSession"] as? [String: Any],
           let state = current["state"] as? [String: Any],
           let version = version(state["ruleVersion"]) {
            return version
        }
        return 1
    }

    static var legacyLabel: String {
        NSLocalizedString("nine_ball_legacy_rules", value: "叠分", comment: "")
    }

    private static func version(_ raw: Any?) -> Int? {
        if let value = raw as? Int, value >= 1 { return value }
        if let value = raw as? String, let number = Int(value), number >= 1 { return number }
        return nil
    }
}

enum ScoreboardRecordDetailLayout: Equatable {
    case standard
    case multiScoreTimeline
}

enum ScoreboardRecordActionTitlePolicy {
    static func nineBallOperationTitle(operationCode: String?, summary: String?, payload: String? = nil) -> String? {
        if operationCode == "nine_ball_foul",
           let penalty = payload?.trimmingCharacters(in: .whitespacesAndNewlines), !penalty.isEmpty {
            if let fields = try? JSONSerialization.jsonObject(with: Data(penalty.utf8)) as? [String: Any] {
                return fields["chasePenaltyName"] as? String
            }
            return penalty
        }
        guard operationCode?.hasPrefix("nine_ball_transfer_") == true || operationCode?.hasPrefix("nine_ball_tournament_") == true
                || operationCode?.hasPrefix("nine_ball_penalty_") == true
                || operationCode?.hasPrefix("nine_ball_shot_") == true
                || operationCode == "nine_ball_breaker_changed",
              let summary = summary?.trimmingCharacters(in: .whitespacesAndNewlines),
              !summary.isEmpty else { return nil }
        return summary
    }

    static func tableTennisAdministrativeTitle(
        operationCode: String?,
        teamName: String?
    ) -> String? {
        let key: String
        switch operationCode?.lowercased() {
        case "yellow_card", "tt_yellow": key = "record_tt_yellow"
        case "red_card", "tt_red": key = "record_tt_red"
        case "timeout", "tt_timeout": key = "record_tt_timeout"
        case "medical_timeout", "tt_medical": key = "record_tt_medical"
        case "forfeit", "tt_forfeit": key = "record_tt_forfeit"
        // 羽毛球判罚：opCode 逐字对齐安卓 bd_*。
        case "bd_yellow": key = "record_bd_yellow"
        case "bd_red": key = "record_bd_red"
        case "bd_disqualify": key = "record_bd_disqualify"
        default: return nil
        }
        let fallbackName = teamName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = fallbackName.flatMap { $0.isEmpty ? nil : $0 }
            ?? NSLocalizedString("player", value: "选手", comment: "")
        let fallbackFormat: String = switch key {
        case "record_tt_yellow": "%@ 黄牌"
        case "record_tt_red": "%@ 红牌"
        case "record_tt_timeout": "%@ 暂停"
        case "record_tt_medical": "%@ 医疗暂停"
        case "record_bd_yellow": "%@ 黄牌"
        case "record_bd_red": "%@ 红牌（对方+1）"
        default: "%@ 取消比赛资格"
        }
        return String.localizedStringWithFormat(
            NSLocalizedString(key, value: fallbackFormat, comment: "Table tennis administrative record action"),
            resolvedName
        )
    }

    /// 投篮训练动作用跨端机器 token（`training_start` / `training_<1|2|3>pt_<made|miss>` /
    /// `training_rate_<n>`）表达，与安卓 `buildShotTrainingActions`、鸿蒙 `ShotTrainingScoreViewModel`
    /// 同口径；这里负责把 token 解析成本地化文案。
    static func shotTrainingTitle(operationCode: String?) -> String? {
        guard let code = operationCode else { return nil }
        if code == "training_start" {
            return NSLocalizedString("game_started", comment: "")
        }
        let ratePrefix = "training_rate_"
        if code.hasPrefix(ratePrefix), let rate = Int(code.dropFirst(ratePrefix.count)) {
            return String.localizedStringWithFormat(
                NSLocalizedString(
                    "record_training_end_rate",
                    value: "训练结束 · 命中率 %1$d%%",
                    comment: "Shot training finished record action"
                ),
                rate
            )
        }
        let isMade = code.hasSuffix("_made")
        guard isMade || code.hasSuffix("_miss") else { return nil }
        let suffix = isMade ? "_made" : "_miss"
        guard code.hasPrefix("training_") else { return nil }
        let pointsToken = code.dropFirst("training_".count).dropLast(suffix.count)
        guard pointsToken.hasSuffix("pt"),
              let points = Int(pointsToken.dropLast(2)),
              (1...3).contains(points) else { return nil }
        let outcome = NSLocalizedString(
            isMade ? "shot_training_made" : "shot_training_miss",
            value: isMade ? "命中" : "未中",
            comment: "Shot training outcome label"
        )
        return String.localizedStringWithFormat(
            NSLocalizedString(
                "record_training_shot",
                value: "%1$d分%2$@",
                comment: "Shot training record action: points and outcome"
            ),
            points,
            outcome
        )
    }

    /// 足球射门训练动作用跨端机器 token（`football_shooting_start` /
    /// `football_shooting_<类别>_<made|miss>` / `football_shooting_rate_<n>`）表达，与鸿蒙
    /// `footballShootingTrainingTokens.ts` 同口径；这里只负责把 token 解析成本地化文案。
    static func footballShootingTitle(operationCode: String?) -> String? {
        guard FootballShootingTokens.isToken(operationCode) else { return nil }
        if operationCode == FootballShootingTokens.startToken {
            return NSLocalizedString("game_started", comment: "")
        }
        if let rate = FootballShootingTokens.parseRate(operationCode) {
            return String.localizedStringWithFormat(
                NSLocalizedString(
                    "record_football_shooting_end_rate",
                    value: "训练结束 · 进球率 %1$d%%",
                    comment: "Football shooting training finished record action"
                ),
                rate
            )
        }
        guard let shot = FootballShootingTokens.parseShot(operationCode) else { return nil }
        let category: String
        switch shot.category {
        case .penalty:
            category = NSLocalizedString("football_shooting_mode_penalty", value: "点球", comment: "Football shooting mode")
        case .freeKick:
            category = NSLocalizedString("football_shooting_mode_free_kick", value: "任意球", comment: "Football shooting mode")
        case .inside:
            category = NSLocalizedString("football_shooting_mode_inside", value: "禁区内", comment: "Football shooting mode")
        case .outside:
            category = NSLocalizedString("football_shooting_mode_outside", value: "禁区外", comment: "Football shooting mode")
        }
        let outcome = NSLocalizedString(
            shot.made ? "football_shooting_made" : "football_shooting_miss",
            value: shot.made ? "进球" : "未进",
            comment: "Football shooting outcome label"
        )
        return String.localizedStringWithFormat(
            NSLocalizedString(
                "record_football_shooting_shot",
                value: "%1$@ · %2$@",
                comment: "Football shooting record action: category and outcome"
            ),
            category,
            outcome
        )
    }

    /// 掼蛋打 A / 三 A 流水动作文案（与安卓/鸿蒙 cardRecordOpCode 对齐）。
    static func guandanOperationTitle(
        operationCode: String?,
        teamName: String?,
        scoreChange: Int?,
        payload: String?
    ) -> String? {
        guard let code = operationCode?.lowercased() else { return nil }
        let fallbackName = teamName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = fallbackName.flatMap { $0.isEmpty ? nil : $0 }
            ?? NSLocalizedString("player", value: "选手", comment: "")
        switch code {
        case "gd_pass_a_ok":
            return String.localizedStringWithFormat(
                NSLocalizedString("record_guandan_pass_a_ok", value: "%@ 过A成功", comment: ""),
                resolvedName
            )
        case "gd_pass_a_fail":
            return String.localizedStringWithFormat(
                NSLocalizedString("record_guandan_pass_a_fail", value: "%@ 打A未过", comment: ""),
                resolvedName
            )
        case "gd_pass_a_fail_triple":
            return String.localizedStringWithFormat(
                NSLocalizedString("record_guandan_pass_a_fail_triple", value: "%@ 打A未过（第%d次）", comment: ""),
                resolvedName,
                max(1, scoreChange ?? 1)
            )
        case "gd_triple_a_fallback":
            return String.localizedStringWithFormat(
                NSLocalizedString("record_guandan_triple_a_fallback", value: "%@ 三A不过退回%@", comment: ""),
                resolvedName,
                payload ?? ""
            )
        case "gd_triple_a_lose":
            return String.localizedStringWithFormat(
                NSLocalizedString("record_guandan_triple_a_lose", value: "%@ 三A不过直接判负", comment: ""),
                resolvedName
            )
        default:
            return nil
        }
    }
}

enum DoudizhuRecordRole: Equatable {
    case landlord
    case farmer
}

/// Card game recaps contain ranks rather than series win counts. Only the
/// native Shengji reducer writes zero-based indices. Room and imported
/// scores, like Guandan scores, already start at 2.
enum CardRecordRankDisplay {
    static func guandanRankLabel(_ score: Int) -> String {
        let index = score - 2
        return guandanRankOrder.indices.contains(index) ? guandanRankOrder[index] : String(score)
    }

    static func line(_ scores: [Int], in record: ScoreboardRecord) -> String? {
        guard scores.count == 2, record.gameType == .shengji || record.gameType == .guandan else { return nil }
        let indexed = record.gameType == .shengji &&
            record.extraData?["canonicalGameType"]?.value as? String == record.gameType.canonicalScoreboardIdentifier
        return scores.map { score in
            let first = indexed ? 0 : 2
            guard score >= first else { return String(score) }
            let index = score - first
            if record.gameType == .shengji, index == guandanRankOrder.count {
                return NSLocalizedString("shengji_pass_a", value: "过A", comment: "")
            }
            return guandanRankOrder.indices.contains(index) ? guandanRankOrder[index] : String(score)
        }.joined(separator: " : ")
    }

    static func roundLine(_ round: CardRound, in record: ScoreboardRecord) -> String? {
        if record.gameType == .guandan {
            let left = round.tripleALoseLabel(for: .team1) ?? guandanRankLabel(round.left)
            let right = round.tripleALoseLabel(for: .team2) ?? guandanRankLabel(round.right)
            return "\(left) : \(right)"
        }
        return line([round.left, round.right], in: record)
    }

    static func actionLine(_ action: DetailedScoreAction, in record: ScoreboardRecord) -> String? {
        if record.gameType == .guandan,
           action.scores.count >= 2,
           action.operationCode?.lowercased() == "gd_triple_a_lose" {
            let left = action.team == .team1 ? "A3" : guandanRankLabel(action.scores[0])
            let right = action.team == .team2 ? "A3" : guandanRankLabel(action.scores[1])
            return "\(left) : \(right)"
        }
        return line(action.scores, in: record)
    }

    /// 掼蛋单局/多局摘要级牌展示：多局展示胜局数，单局三 A 不过判负时败方固定显示 A3、胜方保留真实级牌。
    static func summaryLabels(
        gameType: GameType,
        extraData: [String: AnyCodable]?,
        status: ScoreboardRecordStatus,
        team1Score: Int,
        team2Score: Int
    ) -> (left: String, right: String)? {
        guard gameType == .guandan else { return nil }
        let rounds = CardSeriesRecordCodec.decodeExtra(extraData?["cardRounds"])
        if status != .draft, rounds.count > 1 {
            let wins = CardSeriesRules.wins(rounds)
            return (String(wins.left), String(wins.right))
        }
        if rounds.count == 1, let only = rounds.first {
            let left = only.tripleALoseLabel(for: .team1)
                ?? guandanSideLabel(side: .red, score: only.left, tripleALose: only.isTripleALose, extraData: extraData)
            let right = only.tripleALoseLabel(for: .team2)
                ?? guandanSideLabel(side: .blue, score: only.right, tripleALose: only.isTripleALose, extraData: extraData)
            return (left, right)
        }
        let finishReason = (extraData?["guandanFinishReason"]?.value as? String)?.lowercased()
        let isTripleALose = finishReason == CardRound.endReasonTripleALose
        let rawRed = (extraData?["guandanRedRank"]?.value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawBlue = (extraData?["guandanBlueRank"]?.value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isTripleALose || (rawRed?.isEmpty == false && rawBlue?.isEmpty == false) else { return nil }
        let finalWinner = (extraData?["guandanFinalWinner"]?.value as? String)?.lowercased()
        let left = (isTripleALose && finalWinner == "blue")
            ? "A3"
            : guandanSideLabel(side: .red, score: team1Score, tripleALose: isTripleALose, extraData: extraData)
        let right = (isTripleALose && finalWinner == "red")
            ? "A3"
            : guandanSideLabel(side: .blue, score: team2Score, tripleALose: isTripleALose, extraData: extraData)
        return (left, right)
    }

    private static func guandanSideLabel(
        side: GuandanSide,
        score: Int,
        tripleALose: Bool,
        extraData: [String: AnyCodable]?
    ) -> String {
        let rankKey = side == .red ? "guandanRedRank" : "guandanBlueRank"
        let rawRank = (extraData?[rankKey]?.value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = (rawRank?.isEmpty == false ? rawRank! : guandanRankLabel(score))
        guard base == "A", extraData?["guandanTripleAEnabled"]?.value as? Bool == true else {
            return base
        }
        let finalWinner = (extraData?["guandanFinalWinner"]?.value as? String)?.lowercased()
        let sideToken = side == .red ? "red" : "blue"
        if !tripleALose, finalWinner == sideToken {
            return "A"
        }
        let failKey = side == .red ? "guandanRedAFailCount" : "guandanBlueAFailCount"
        let legacyFailKey = side == .red ? "guandanLeftAFailCount" : "guandanRightAFailCount"
        let failCount = (extraData?[failKey]?.value as? Int)
            ?? (extraData?[legacyFailKey]?.value as? Int)
        guard let failCount else { return base }
        let roundWinner = (extraData?["guandanRoundWinner"]?.value as? String)?.lowercased()
        let step = roundWinner == sideToken ? min(3, max(1, failCount + 1)) : min(3, max(1, failCount))
        return "A\(step)"
    }
}

struct DoudizhuRecordScoreDetail: Equatable {
    let team: RecordTeam
    let playerName: String
    let role: DoudizhuRecordRole?
    let scoreChange: Int?
    let isWinner: Bool
}

/// Android 3.1 `DoudizhuRecordDisplay` and
/// `ScoreboardDetailRecapBuilder` parity. The view only localizes these typed
/// values; score allocation and player identity stay testable here.
enum DoudizhuRecordDetailPolicy {
    static func scoreLine(for action: DetailedScoreAction) -> String? {
        scoreLine(scores: action.scores)
    }

    static func scoreLine(scores: [Int]) -> String? {
        guard scores.count >= 3 else { return nil }
        return scores.prefix(4).map { score in
            score > 0 ? "+\(score)" : "\(score)"
        }.joined(separator: " / ")
    }

    static func winnerNames(
        for action: DetailedScoreAction,
        record: ScoreboardRecord
    ) -> [String] {
        (action.winners ?? []).map { playerName(for: $0, action: action, record: record) }
    }

    static func scoreDetails(
        for action: DetailedScoreAction,
        record: ScoreboardRecord
    ) -> [DoudizhuRecordScoreDetail] {
        guard record.gameType == .doudizhu else { return [] }
        let winners = action.winners ?? []
        let losers = action.losers ?? []
        guard !winners.isEmpty, !losers.isEmpty else { return [] }

        let winnerDetails = winners.map { team in
            DoudizhuRecordScoreDetail(
                team: team,
                playerName: playerName(for: team, action: action, record: record),
                role: role(for: team, action: action),
                scoreChange: action.scoreChange,
                isWinner: true
            )
        }
        let loserChange: Int? = action.scoreChange.map { scoreChange in
            switch winners.count {
            case 1:
                return -scoreChange / max(1, losers.count)
            case let count where count > 1:
                return -scoreChange * winners.count
            default:
                return 0
            }
        }
        let loserDetails = losers.map { team in
            DoudizhuRecordScoreDetail(
                team: team,
                playerName: playerName(for: team, action: action, record: record),
                role: role(for: team, action: action),
                scoreChange: loserChange,
                isWinner: false
            )
        }
        return winnerDetails + loserDetails
    }

    static func signedScore(_ score: Int) -> String {
        score > 0 ? "+\(score)" : "\(score)"
    }

    private static func role(
        for team: RecordTeam,
        action: DetailedScoreAction
    ) -> DoudizhuRecordRole? {
        guard let landlord = action.landlord else { return nil }
        return landlord == team ? .landlord : .farmer
    }

    private static func playerName(
        for team: RecordTeam,
        action: DetailedScoreAction,
        record: ScoreboardRecord
    ) -> String {
        let index = RecordTeam.allCases.firstIndex(of: team) ?? 0
        if action.participants.indices.contains(index) {
            let name = action.participants[index].name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { return name }
        }
        let participants = record.displayParticipants
        if participants.indices.contains(index) { return participants[index].name }
        switch team {
        case .team1: return record.team1Name
        case .team2: return record.team2Name
        case .team3, .team4:
            return "\(NSLocalizedString("player", value: "选手", comment: "")) \(index + 1)"
        }
    }
}

struct ScoreboardRecordProjectPolicy: Equatable {
    enum RecapKind: String {
        case sets, tennisSets, periods, rounds, frames, events, cardRounds, ranking
    }

    let trendAllowed: Bool
    let trendExcludesMultiParticipant: Bool
    let trendRequiresNonNegativeScores: Bool
    let recapKind: RecapKind

    var detailLayout: ScoreboardRecordDetailLayout {
        recapKind == .ranking ? .multiScoreTimeline : .standard
    }

    static func policy(for gameType: GameType) -> Self {
        switch gameType {
        // Trend visibility mirrors Android CHART_UNSUPPORTED_TYPES deny-list:
        // football/basketball/boxing/tennis/eight-ball/card games/multi-score/shot training
        // stay hidden; everything else shows when action data allows.
        case .pingpong, .badminton, .shuttlecock, .squash, .pickleball, .volleyball, .beachVolleyball,
             .airVolleyball, .foosball, .archery, .snooker:
            return .init(trendAllowed: true, trendExcludesMultiParticipant: true, trendRequiresNonNegativeScores: true, recapKind: .sets)
        case .basketball:
            return .init(trendAllowed: false, trendExcludesMultiParticipant: false, trendRequiresNonNegativeScores: false, recapKind: .periods)
        case .basketballTraining, .footballShootingTraining, .threeBasketball, .douniu:
            return .init(trendAllowed: false, trendExcludesMultiParticipant: false, trendRequiresNonNegativeScores: false, recapKind: .events)
        case .billiards, .nineBall, .simpleScore:
            return .init(trendAllowed: true, trendExcludesMultiParticipant: true, trendRequiresNonNegativeScores: true, recapKind: .events)
        case .tennis:
            return .init(trendAllowed: false, trendExcludesMultiParticipant: false, trendRequiresNonNegativeScores: false, recapKind: .tennisSets)
        case .softTennis, .padel:
            return .init(trendAllowed: true, trendExcludesMultiParticipant: true, trendRequiresNonNegativeScores: true, recapKind: .tennisSets)
        case .football, .football5v5:
            return .init(trendAllowed: false, trendExcludesMultiParticipant: false, trendRequiresNonNegativeScores: false, recapKind: .events)
        case .boxing:
            return .init(trendAllowed: false, trendExcludesMultiParticipant: false, trendRequiresNonNegativeScores: false, recapKind: .rounds)
        case .eightBall:
            return .init(trendAllowed: false, trendExcludesMultiParticipant: false, trendRequiresNonNegativeScores: false, recapKind: .frames)
        case .doudizhu, .guandan, .shengji, .uno:
            return .init(trendAllowed: false, trendExcludesMultiParticipant: false, trendRequiresNonNegativeScores: false, recapKind: .cardRounds)
        case .multiScoreboard, .mahjong:
            return .init(trendAllowed: false, trendExcludesMultiParticipant: false, trendRequiresNonNegativeScores: false, recapKind: .ranking)
        case .checkers, .counter, .stopwatch, .go, .xiangqi, .chess:
            return .init(trendAllowed: true, trendExcludesMultiParticipant: true, trendRequiresNonNegativeScores: true, recapKind: .events)
        }
    }

}

struct ScoreboardRecordRecapSection: Identifiable, Equatable {
    let id: String
    let title: String
    let number: Int?
    let resetGeneration: Int
    let result: RecordSetResult?
    let actions: [DetailedScoreAction]
    var outcomeText: String? = nil
    var resultScoreText: String? = nil
}

struct ScoreboardRecordPresentation {
    let detailLayout: ScoreboardRecordDetailLayout
    let actions: [DetailedScoreAction]
    let trendTabs: [ScoreboardRecordTrendTab]
    let recap: [ScoreboardRecordRecapSection]
    let timelineSections: [ScoreboardRecordRecapSection]
    let multiScoreTimelineRows: [MultiScoreRecordDetailRow]
    let recapGroupingQuality: ScoreboardRecordRecapGroupingQuality
    let canShowTrend: Bool
    let isReliableForResume: Bool

    init(record: ScoreboardRecord) {
        let policy = ScoreboardRecordProjectPolicy.policy(for: record.gameType)
        detailLayout = policy.detailLayout
        let recordedActions: [DetailedScoreAction]
        if let detailedActions = record.detailedActions, !detailedActions.isEmpty {
            recordedActions = detailedActions
        } else {
            recordedActions = ScoreboardRecordActionAdapter.actions(for: record)
        }
        if record.isTennisTiebreakOnly {
            actions = recordedActions.filter { $0.type != .matchFinished }
        } else if record.gameType == .basketball {
            actions = recordedActions.filter { $0.operationCode != "basketball_period_end" }
        } else {
            actions = recordedActions
        }
        let recapBuild = ScoreboardRecordRecapBuilder.build(
            record: record,
            actions: actions,
            policy: policy
        )
        recap = recapBuild.sections
        timelineSections = recapBuild.sections
        trendTabs = ScoreboardRecordTrendBuilder.build(
            record: record,
            sections: recapBuild.sections,
            policy: policy
        )
        canShowTrend = !trendTabs.isEmpty
        multiScoreTimelineRows = policy.detailLayout == .multiScoreTimeline
            ? MultiScoreRecordDetailBuilder.build(record: record)
            : []
        recapGroupingQuality = recapBuild.quality
        isReliableForResume = record.status == .finished || record.stateSnapshot != nil
    }

}

enum ScoreboardRecordActionAdapter {
    static func setResults(from actions: [DetailedScoreAction]) -> [RecordSetResult] {
        actions.compactMap { action in
            guard action.type == .setFinished || action.type == .roundFinished || action.type == .periodFinished else { return nil }
            let number: Int
            switch action.type {
            case .setFinished:
                number = action.setNumber ?? action.gameNumber ?? 1
            case .roundFinished:
                number = action.roundNumber ?? 1
            case .periodFinished:
                number = action.periodNumber ?? 1
            default:
                return nil
            }
            return RecordSetResult(
                number: number,
                titleCode: action.operationCode,
                scores: action.scores,
                winner: action.winner ?? action.team,
                finishedAtEpochMilliseconds: action.epochMilliseconds
            )
        }
    }

    static func actions(for record: ScoreboardRecord) -> [DetailedScoreAction] {
        var result: [DetailedScoreAction] = [
            DetailedScoreAction(
                type: .matchStarted,
                epochMilliseconds: milliseconds(record.startTime),
                scores: [0, 0],
                summary: NSLocalizedString("game_started", comment: "")
            )
        ]
        var scores = [0, 0, 0, 0]
        var setScores = [0, 0, 0, 0]
        var setNumber = 1
        var roundNumber = 1
        let periodNumber = 1
        var multiScores = Array(repeating: 0, count: max(4, record.displayParticipants.count))
        // UNO's Next Game clears the board without logging a reset. Series
        // offsets count the synthetic start, but exclude layout-only changes.
        let unoGameStarts: Set<Int> = record.gameType == .uno
            ? Set(UnoSeriesRecordCodec.decodeExtra(record.extraData?["unoSeries"])?.games.map(\.from) ?? [])
            : []

        let matchActions = (record.gameType == .football || record.gameType == .football5v5)
            ? FootballSnapshot.resolved(record.actions) : record.actions
        for raw in matchActions {
            if unoGameStarts.contains(result.count) {
                multiScores = Array(repeating: 0, count: multiScores.count)
            }
            let parts = raw.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            let timestamp = parts.first.flatMap(Int64.init)
            let body = timestamp == nil ? raw : parts.dropFirst().joined(separator: "|")

            if timestamp != nil, parts.count >= 2 {
                switch parts[1] {
                case "point", "score":
                    let side = parts.count > 2 ? parts[2] : ""
                    if parts.count > 3, let parsed = parsePair(parts[3]) { scores[0] = parsed.0; scores[1] = parsed.1 }
                    else { applySide(side, delta: 1, to: &scores) }
                    result.append(action(.scoreChanged, time: timestamp, side: side, scores: scores, sets: setScores, set: setNumber, round: roundNumber, period: periodNumber, delta: 1, raw: raw))
                    continue
                case "set":
                    if parts.count > 4, let parsed = parsePair(parts[4]) { setScores[0] = parsed.0; setScores[1] = parsed.1 }
                    result.append(action(.setFinished, time: timestamp, side: parts[safe: 2], scores: scores, sets: setScores, set: setNumber, raw: raw))
                    setNumber += 1
                    scores[0] = 0; scores[1] = 0
                    continue
                case "settleRound":
                    let deltas = parts[safe: 2]?.split(separator: ",").compactMap { Int($0) } ?? []
                    for index in deltas.indices where index < multiScores.count { multiScores[index] += deltas[index] }
                    result.append(DetailedScoreAction(type: .roundFinished, epochMilliseconds: timestamp, scores: Array(multiScores.prefix(4)), roundNumber: roundNumber, scoreChange: deltas.first, participants: participantSnapshots(record: record, scores: multiScores), operationCode: "settle_round", summary: raw))
                    roundNumber += 1
                    continue
                case "snapshot":
                    let code = parts[safe: 2] ?? "state"
                    let snapshotScores = parts[safe: 3]?.split(separator: ",").compactMap { Int($0) } ?? []
                    let snapshotSets = parts[safe: 4]?.split(separator: ",").compactMap { Int($0) } ?? []
                    // Football goals append "football:<period>:<elapsed>" after
                    // the set-score segment so records can show 53′ / 45+2′.
                    if (record.gameType == .football || record.gameType == .football5v5),
                       let play = FootballSnapshot.parse(raw) {
                        result.append(play)
                        scores.replaceSubrange(0..<2, with: snapshotScores.prefix(2))
                        continue
                    }
                    let footballClock = parts[safe: 5].flatMap(parseFootballClock)
                    let type: DetailedScoreActionType
                    if code == "undo" { type = .undo }
                    else if code == "reset" { type = .reset }
                    else if code == "finish" { type = .matchFinished }
                    else if code.contains("foul") { type = .foul }
                    else if code.contains("exchange") { type = .sideChanged }
                    else if code.contains("edit") || code.contains("name") { type = .stateChanged }
                    else if code.contains("settle") || code.contains("round") { type = .roundFinished }
                    else { type = .scoreChanged }
                    scores.replaceSubrange(0..<min(scores.count, snapshotScores.count), with: snapshotScores.prefix(scores.count))
                    if !snapshotSets.isEmpty { setScores.replaceSubrange(0..<min(setScores.count, snapshotSets.count), with: snapshotSets.prefix(setScores.count)) }
                    result.append(DetailedScoreAction(type: type, epochMilliseconds: timestamp, scores: snapshotScores, setScores: snapshotSets, setNumber: setNumber, roundNumber: roundNumber, periodNumber: periodNumber, operationCode: code, summary: code, footballPeriod: footballClock?.0, footballElapsedSeconds: footballClock?.1))
                    if type == .roundFinished { roundNumber += 1 }
                    continue
                case "reset": result.append(DetailedScoreAction(type: .reset, epochMilliseconds: timestamp, scores: scores, operationCode: "reset", summary: raw)); scores = [0, 0, 0, 0]; continue
                case "undo": result.append(DetailedScoreAction(type: .undo, epochMilliseconds: timestamp, scores: scores, operationCode: "undo", summary: raw)); continue
                case "finish": result.append(DetailedScoreAction(type: .matchFinished, epochMilliseconds: timestamp, scores: scores, operationCode: "finish", summary: raw)); continue
                default: break
                }
            }

            if let parsed = parseLineScoreDelta(body) {
                let previous = scores[parsed.index]
                let minimum = record.gameType == .simpleScore ? -9_999 : 0
                scores[parsed.index] = min(9_999, max(minimum, previous + parsed.delta))
                let appliedDelta = scores[parsed.index] - previous
                guard appliedDelta != 0 else { continue }
                result.append(DetailedScoreAction(
                    type: .scoreChanged,
                    epochMilliseconds: timestamp,
                    team: parsed.index == 0 ? .team1 : .team2,
                    scores: scores,
                    setScores: setScores,
                    setNumber: setNumber,
                    roundNumber: roundNumber,
                    periodNumber: periodNumber,
                    scoreChange: appliedDelta,
                    operationCode: "score_adjust",
                    summary: raw
                ))
            } else if let parsed = parseSideDelta(body) {
                scores[parsed.index] += parsed.delta
                result.append(DetailedScoreAction(type: .scoreChanged, epochMilliseconds: timestamp, team: parsed.index == 0 ? .team1 : .team2, scores: scores, setScores: setScores, setNumber: setNumber, roundNumber: roundNumber, periodNumber: periodNumber, scoreChange: parsed.delta, operationCode: "score_adjust", summary: raw))
            } else if record.gameType == .multiScoreboard, body.hasPrefix("round:"),
                      let number = Int(body.dropFirst(6)) {
                result.append(DetailedScoreAction(
                    type: .roundFinished, epochMilliseconds: timestamp, scores: Array(multiScores.prefix(4)),
                    roundNumber: number, participants: participantSnapshots(record: record, scores: multiScores),
                    operationCode: "settle_round", summary: raw
                ))
                roundNumber = number + 1
            } else if record.gameType == .boxing, body.hasPrefix("boxing_stop|") {
                let parts = body.split(separator: "|").map(String.init)
                guard parts.count == 4, let number = Int(parts[3]), number > 0,
                      ["left", "right"].contains(parts[1]), ["ko", "tko"].contains(parts[2]) else { continue }
                let first = parts[1] == "left"
                let name = first ? record.team1Name : record.team2Name
                let note = String(
                    format: NSLocalizedString("record_boxing_ko_win", value: "第%1$d回合 %2$@ %3$@ 获胜", comment: ""),
                    number,
                    name,
                    parts[2].uppercased()
                )
                result.append(DetailedScoreAction(type: .roundFinished, epochMilliseconds: timestamp,
                    scores: [record.team1FinalScore, record.team2FinalScore], roundNumber: number,
                    winner: first ? .team1 : .team2, operationCode: "boxing_stop", summary: note))
            } else if body.hasPrefix("round "), let pair = parsePair(String(body.dropFirst(6))) {
                result.append(DetailedScoreAction(type: .roundFinished, epochMilliseconds: timestamp, scores: [pair.0, pair.1], roundNumber: roundNumber, operationCode: "boxing_round", summary: raw))
                roundNumber += 1
            } else if body.hasPrefix("adjust:") || body.hasPrefix("uno_round:") {
                let values = body.split(separator: ":").map(String.init)
                if values.count >= 3, let index = Int(values[1]), let delta = Int(values[2]), multiScores.indices.contains(index) {
                    multiScores[index] += delta
                    let type: DetailedScoreActionType = body.hasPrefix("uno_round:") ? .roundFinished : .scoreChanged
                    result.append(DetailedScoreAction(type: type, epochMilliseconds: timestamp, scores: Array(multiScores.prefix(4)), roundNumber: type == .roundFinished ? roundNumber : nil, scoreChange: delta, winner: type == .roundFinished ? recordTeam(index) : nil, participants: participantSnapshots(record: record, scores: multiScores), operationCode: values[0], summary: raw))
                    if type == .roundFinished { roundNumber += 1 }
                }
            } else if body == "reset" {
                result.append(DetailedScoreAction(type: .reset, epochMilliseconds: timestamp, scores: scores, operationCode: "reset", summary: raw))
                scores = [0, 0, 0, 0]
            } else if body == "exchangeSide" || body == "exchangeSides" {
                result.append(DetailedScoreAction(type: .sideChanged, epochMilliseconds: timestamp, scores: scores, operationCode: "exchange_side", summary: raw))
            } else if body == "undo" {
                result.append(DetailedScoreAction(type: .undo, epochMilliseconds: timestamp, scores: scores, operationCode: "undo", summary: raw))
            } else if !body.hasPrefix("layout:") {
                result.append(DetailedScoreAction(type: .stateChanged, epochMilliseconds: timestamp, scores: scores, operationCode: body.components(separatedBy: ":").first, summary: raw))
            }
        }

        if record.status == .finished, result.last?.type != .matchFinished {
            let endMilliseconds = record.endTime.map { Int64($0.timeIntervalSince1970 * 1_000) }
            result.append(DetailedScoreAction(type: .matchFinished, epochMilliseconds: endMilliseconds, scores: [record.team1FinalScore, record.team2FinalScore], setScores: [record.team1SetScore ?? 0, record.team2SetScore ?? 0], winner: record.resolvedWinnerRecordTeam, summary: NSLocalizedString("game_ended", comment: "")))
        }
        return result
    }

    private static func action(_ type: DetailedScoreActionType, time: Int64?, side: String?, scores: [Int], sets: [Int], set: Int? = nil, round: Int? = nil, period: Int? = nil, delta: Int? = nil, raw: String) -> DetailedScoreAction {
        let resolvedTeam: RecordTeam?
        switch side {
        case "left", "team1": resolvedTeam = .team1
        case "right", "team2": resolvedTeam = .team2
        case "team3": resolvedTeam = .team3
        case "team4": resolvedTeam = .team4
        default: resolvedTeam = nil
        }
        return DetailedScoreAction(type: type, epochMilliseconds: time, team: resolvedTeam, scores: scores, setScores: sets, setNumber: set, roundNumber: round, periodNumber: period, scoreChange: delta, operationCode: raw.split(separator: "|").dropFirst().first.map(String.init), summary: raw)
    }

    private static func parseFootballClock(_ token: String) -> (period: Int, elapsed: Int)? {
        guard let decoded = FootballClockAnnotation.decode(token) else { return nil }
        return (decoded.period, decoded.elapsedSeconds)
    }

    private static func parseSideDelta(_ raw: String) -> (index: Int, delta: Int)? {
        let parts = raw.split(separator: " ").map(String.init)
        guard parts.count >= 2, let delta = Int(parts[1]), parts[0] == "left" || parts[0] == "right" else { return nil }
        return (parts[0] == "left" ? 0 : 1, delta)
    }

    private static func parseLineScoreDelta(_ raw: String) -> (index: Int, delta: Int)? {
        let compact = raw.lowercased().filter { !$0.isWhitespace }
        let adjustPrefix = "adjust(side:"
        if compact.hasPrefix(adjustPrefix),
           let deltaMarker = compact.range(of: ",delta:") {
            let sideStart = compact.index(compact.startIndex, offsetBy: adjustPrefix.count)
            let sideToken = String(compact[sideStart..<deltaMarker.lowerBound])
            let deltaToken = String(compact[deltaMarker.upperBound...])
                .trimmingCharacters(in: CharacterSet(charactersIn: ")"))
            guard let index = lineScoreSideIndex(sideToken),
                  let delta = Int(deltaToken) else {
                return nil
            }
            return (index, delta)
        }

        let pointPrefix = "pointwon("
        if compact.hasPrefix(pointPrefix), compact.hasSuffix(")") {
            let sideStart = compact.index(compact.startIndex, offsetBy: pointPrefix.count)
            let sideEnd = compact.index(before: compact.endIndex)
            let sideToken = String(compact[sideStart..<sideEnd])
            guard let index = lineScoreSideIndex(sideToken) else { return nil }
            return (index, 1)
        }
        return nil
    }

    private static func lineScoreSideIndex(_ token: String) -> Int? {
        if token.hasSuffix("left") { return 0 }
        if token.hasSuffix("right") { return 1 }
        return nil
    }

    private static func parsePair(_ raw: String) -> (Int, Int)? {
        let values = raw.split(separator: raw.contains(":") ? ":" : "-").compactMap { Int($0) }
        guard values.count == 2 else { return nil }
        return (values[0], values[1])
    }

    private static func applySide(_ side: String, delta: Int, to scores: inout [Int]) {
        if side == "left" || side == "team1" { scores[0] += delta }
        else if side == "right" || side == "team2" { scores[1] += delta }
    }

    private static func recordTeam(_ index: Int) -> RecordTeam? { RecordTeam.allCases[safe: index] }
    private static func milliseconds(_ date: Date) -> Int64 { Int64(date.timeIntervalSince1970 * 1_000) }

    private static func participantSnapshots(record: ScoreboardRecord, scores: [Int]) -> [ParticipantScoreSnapshot] {
        record.displayParticipants.enumerated().map { index, participant in
            ParticipantScoreSnapshot(id: String(index), name: participant.name, score: scores[safe: index] ?? participant.score)
        }
    }
}

private extension Array {
    subscript(safe index: Index) -> Element? { indices.contains(index) ? self[index] : nil }
}

struct NineBallRecordReplay {
    struct Rack: Identifiable {
        let number: Int
        let actions: [DetailedScoreAction]
        var id: Int { number }
    }

    let record: ScoreboardRecord
    let names: [String]
    let racks: [Rack]

    init?(_ record: ScoreboardRecord) {
        guard record.gameType == .nineBall, let actions = record.detailedActions else { return nil }
        var byRack: [Int: [DetailedScoreAction]] = [:]
        for action in actions {
            let payload = Self.fields(action)
            let shot = NineBallShot.decode(fromPayload: action.operationPayload)
            guard shot != nil || payload?["deltas"] is [Int] || action.operationCode == "nine_ball_penalty_foul",
                  let rack = shot?.rack ?? payload?["roundNumber"] as? Int ?? action.roundNumber, rack > 0 else { continue }
            byRack[rack, default: []].append(action)
        }
        guard !byRack.isEmpty else { return nil }
        self.record = record
        let people = record.displayParticipants.map(\.name)
        names = people.isEmpty ? [record.team1Name, record.team2Name] : Array(people.prefix(4))
        racks = byRack.sorted { $0.key < $1.key }.map { Rack(number: $0.key, actions: $0.value) }
    }

    func name(_ seat: Int) -> String {
        names.indices.contains(seat) ? names[seat] : "—"
    }

    static func shotMode(extraData: [String: AnyCodable]?, configuration: [String: AnyCodable]?) -> String? {
        let count = extraData?["chaseShotBallCount"]?.value as? Int
            ?? configuration?["nineBallShotBallCount"]?.value as? Int
        switch count {
        case 4: return NSLocalizedString("nine_ball_shot_size_4", comment: "")
        case 6: return NSLocalizedString("nine_ball_shot_size_6", comment: "")
        case 9: return NSLocalizedString("nine_ball_shot_size_9", comment: "")
        default: return nil
        }
    }

    private static func fields(_ action: DetailedScoreAction) -> [String: Any]? {
        guard let data = action.operationPayload?.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func deltas(_ action: DetailedScoreAction) -> [Int] {
        if let deltas = fields(action)?["deltas"] as? [Int], (2...4).contains(deltas.count) {
            return deltas
        }
        guard action.operationCode == "nine_ball_penalty_foul", let team = action.team,
              let seat = RecordTeam.allCases.firstIndex(of: team), let delta = action.scoreChange else { return [] }
        return (0...seat).map { $0 == seat ? delta : 0 }
    }
}

struct ThreePoolRecordStatistics {
    let names: [String]
    let rotation: RotationMatch?
    private let shots: [ThreeAction]

    init?(_ record: ScoreboardRecord) {
        guard record.gameType == .eightBall,
              let mode = ThreePoolRecordDecoder.mode(extraData: record.extraData),
              let actions = ThreePoolRulesCodec.fromExtraData([ThreeAction].self, extra: record.extraData, key: "threePoolActions"),
              !actions.isEmpty else { return nil }
        let names = ThreePoolRecordDecoder.names(extraData: record.extraData)
        guard names.count == 3 else { return nil }
        self.names = names
        if mode == .rotation {
            guard let match = ThreePoolRotation.restore(
                id: record.id, start: Int64(record.startTime.timeIntervalSince1970 * 1_000),
                names: names, endTime: nil, finished: record.status != .draft,
                rules: ThreePoolRecordDecoder.rotationRules(extraData: record.extraData),
                awaitingNextRack: false, actions: actions
            ), !match.racks.isEmpty else { return nil }
            rotation = match
            shots = []
        } else {
            rotation = nil
            shots = actions.filter { $0.threeShot?.isPlay == true }
        }
    }

    func personalLine(_ seat: Int) -> String {
        if let rotation {
            let stats = rotation.stats[seat]
            return String.localizedStringWithFormat(NSLocalizedString("three_pool_stats_format", comment: ""),
                                                     stats.wins, stats.losses)
        }
        let plays = shots.filter { ThreeSeats.seat(fromTeamType: $0.team) == seat }
        return [("three_pool_shot_pot", ThreeShot.pot), ("three_pool_shot_miss", .miss), ("three_pool_shot_foul", .foul)]
            .map { key, shot in "\(NSLocalizedString(key, comment: "")) \(plays.filter { $0.threeShot == shot }.count)" }
            .joined(separator: " · ")
    }
}
