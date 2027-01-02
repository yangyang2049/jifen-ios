import Foundation
import RecordCore
import ScoreCore

/// M2 统一记录投影器：从 LinkCore.LinkedScoreboardSnapshot 权威快照原子构建
/// CanonicalMatchRecord（手表联动完赛、手机摄取共用一个口径）。
public enum MatchRecordProjector {
    /// 单条投影结果（比分/局分/胜者/参与者/项目配置已按运动类型填充）。
    public struct SnapshotProjection {
        public let team1Name: String
        public let team2Name: String
        public let team1FinalScore: Int
        public let team2FinalScore: Int
        public let team1SetScore: Int?
        public let team2SetScore: Int?
        public let winnerIdentity: ScoreboardWinnerIdentity?
        public let participants: [RecordParticipantScore]?
        public let projectConfiguration: [String: String]

        init(
            team1Name: String,
            team2Name: String,
            team1FinalScore: Int,
            team2FinalScore: Int,
            team1SetScore: Int?,
            team2SetScore: Int?,
            winnerIdentity: ScoreboardWinnerIdentity?,
            participants: [RecordParticipantScore]?,
            projectConfiguration: [String: String]
        ) {
            self.team1Name = team1Name
            self.team2Name = team2Name
            self.team1FinalScore = team1FinalScore
            self.team2FinalScore = team2FinalScore
            self.team1SetScore = team1SetScore
            self.team2SetScore = team2SetScore
            self.winnerIdentity = winnerIdentity
            self.participants = participants
            self.projectConfiguration = projectConfiguration
        }
    }

    /// 从快照提取展示/胜者/配置投影。winnerSide 缺省时按比分定胜者（平局 nil）。
    public static func project(
        snapshot: LinkedScoreboardSnapshot,
        gameType: ScoreCore.GameType,
        winnerSide: MatchSide?,
        participantNames: [String],
        source: RecordSource = .linkedWatch
    ) -> SnapshotProjection {
        let isStandalone = source == .watchLocal
        func resolvedWinner(
            fallbackLeft: Int,
            fallbackRight: Int,
            declaredSide: MatchSide? = nil
        ) -> ScoreboardWinnerIdentity? {
            switch declaredSide ?? winnerSide {
            case .left:
                return .team(.team0)
            case .right:
                return .team(.team1)
            case nil:
                if fallbackLeft == fallbackRight { return nil }
                return fallbackLeft > fallbackRight ? .team(.team0) : .team(.team1)
            }
        }

        switch snapshot {
        case .rally(let state):
            // 判负完赛（乒乓两红牌判负 / 羽毛球取消资格复用同一字段）：胜方 =
            // 判负边的对面，不能按盘分推断——被判负的可能正是盘分领先的一方。
            let forfeitWinnerSide = state.pingPongForfeitSide.map(\.opposite)
            let isDoubles = state.doubles != nil || gameType == .beachVolleyball
            var configuration: [String: String] = [
                "scoreCoreGameType": gameType.rawValue,
                "isSingles": String(!isDoubles),
                "isDoubles": String(isDoubles),
                "maxSets": String(state.rules.maxSets),
                "pointsPerSet": String(state.rules.pointsToWinSet),
                "useRallyScoring": String(state.rules.useRallyScoring),
                "rallyScoring": String(state.rules.useRallyScoring)
            ]
            if state.rules.usesFivePointService {
                configuration["pingpongServeEvery5"] = "true"
                configuration["autoChangeSides"] = String(state.rules.autoChangeSides)
            }
            if let format = state.competitionFormat {
                configuration["competitionFormat"] = format.rawValue
            }
            if gameType == .beachVolleyball || gameType == .shuttlecock || gameType == .foosballDoubles {
                let seats: [String]
                if let names = state.competitionPlayerNames, !names.isEmpty {
                    seats = names
                } else if let names = state.doubles?.playerNames, names.count == 4 {
                    seats = [names[0], names[2], names[1], names[3]]
                } else {
                    seats = []
                }
                if seats.count == 4 || seats.count == 6 {
                    let teamSize = seats.count / 2
                    for index in seats.indices {
                        let team = index / teamSize + 1
                        let player = index % teamSize + 1
                        configuration["team\(team)Player\(player)Name"] = seats[index]
                    }
                }
            }
            return SnapshotProjection(
                team1Name: state.leftName,
                team2Name: state.rightName,
                team1FinalScore: state.leftPoints,
                team2FinalScore: state.rightPoints,
                team1SetScore: state.leftSets,
                team2SetScore: state.rightSets,
                winnerIdentity: resolvedWinner(
                    fallbackLeft: state.leftSets,
                    fallbackRight: state.rightSets,
                    declaredSide: forfeitWinnerSide ?? winnerSide
                ),
                participants: state.doubles?.playerNames.map {
                    RecordParticipantScore(name: $0, score: 0)
                },
                projectConfiguration: configuration
            )
        case .tennis(let state):
            let isTiebreakOnly = state.rules.setScoringMode == .tiebreakOnly
            let hasCompletedSet = state.leftSets + state.rightSets > 0
            let hasCompletedGame = state.leftGames + state.rightGames > 0
            // 传统网球提前结束口径（参考鸿蒙）：已赢盘数优先，未完成一盘看局数，无完整局看当前小分；抢七单局仍按小分。
            let usePointsForFinalScore = isTiebreakOnly || (!hasCompletedSet && !hasCompletedGame)
            let fallbackLeft = isTiebreakOnly ? state.leftPoints : state.leftSets
            let fallbackRight = isTiebreakOnly ? state.rightPoints : state.rightSets
            var configuration: [String: String] = [
                "scoreCoreGameType": gameType.rawValue,
                "isSingles": String(state.doublesPlayerNames == nil),
                "isDoubles": String(state.doublesPlayerNames != nil),
                "maxSets": String(state.rules.maxSets),
                "tieBreakPoints": String(state.rules.tieBreakPoints),
                "setScoringMode": state.rules.setScoringMode.rawValue,
                "usesNoAdScoring": String(state.rules.usesNoAdScoring)
            ]
            // 与手机 ScoreboardRecordConfiguration.tennis 同口径：传统盘制记录
            // 每盘局数，手表独立/联动完赛同步到手机后编辑、分享仍保留 4/6 局制。
            if !isTiebreakOnly {
                configuration["gamesPerSet"] = String(state.rules.gamesPerSet)
                // Keep numeric point counts for replay. Traditional tennis displays 15/30/40/Ad.
                if usePointsForFinalScore {
                    configuration["tennisLeftPointLabel"] = state.scoreDisplay(for: .left)
                    configuration["tennisRightPointLabel"] = state.scoreDisplay(for: .right)
                }
            }
            return SnapshotProjection(
                team1Name: state.leftName,
                team2Name: state.rightName,
                team1FinalScore: usePointsForFinalScore ? state.leftPoints : state.leftGames,
                team2FinalScore: usePointsForFinalScore ? state.rightPoints : state.rightGames,
                // iPhone v5 原样：抢七局模式下局分为 nil。
                team1SetScore: isTiebreakOnly ? nil : state.leftSets,
                team2SetScore: isTiebreakOnly ? nil : state.rightSets,
                winnerIdentity: resolvedWinner(
                    fallbackLeft: fallbackLeft, fallbackRight: fallbackRight
                ),
                participants: state.doublesPlayerNames?.map {
                    RecordParticipantScore(name: $0, score: 0)
                },
                projectConfiguration: configuration
            )
        case .archery(let state):
            let fmt = state.rules.competitionFormat
            var configuration: [String: String] = [
                "scoreCoreGameType": gameType.rawValue,
                "competitionFormat": fmt.rawValue,
                "isSingles": String(fmt == .singles),
                "servingSide": state.openingShooterIsLeft ? MatchSide.left.rawValue : MatchSide.right.rawValue
            ]
            if let archers = state.archers, archers.count == 4 || archers.count == 6 {
                let count = archers.count / 2
                for (index, name) in archers.enumerated() {
                    configuration["team\(index / count + 1)Player\(index % count + 1)Name"] = name
                }
            }
            let usesSetPoints = state.leftSetPoints + state.rightSetPoints > 0
            return SnapshotProjection(
                team1Name: state.leftName,
                team2Name: state.rightName,
                team1FinalScore: isStandalone && usesSetPoints ? state.leftSetPoints : state.leftArrowSum,
                team2FinalScore: isStandalone && usesSetPoints ? state.rightSetPoints : state.rightArrowSum,
                team1SetScore: usesSetPoints ? state.leftSetPoints : nil,
                team2SetScore: usesSetPoints ? state.rightSetPoints : nil,
                winnerIdentity: resolvedWinner(
                    fallbackLeft: usesSetPoints ? state.leftSetPoints : state.leftArrowSum,
                    fallbackRight: usesSetPoints ? state.rightSetPoints : state.rightArrowSum
                ),
                participants: [
                    RecordParticipantScore(name: state.leftName, score: usesSetPoints ? state.leftSetPoints : state.leftArrowSum),
                    RecordParticipantScore(name: state.rightName, score: usesSetPoints ? state.rightSetPoints : state.rightArrowSum)
                ],
                projectConfiguration: configuration
            )
        case .eightBall(let state):
            let handicapTeam: String = {
                switch state.handicapBeneficiary {
                case .left: return "team1"
                case .right: return "team2"
                case nil: return "none"
                }
            }()
            return SnapshotProjection(
                team1Name: resolvedName(participantNames, 0, fallback: "八球选手 1"),
                team2Name: resolvedName(participantNames, 1, fallback: "八球选手 2"),
                team1FinalScore: state.leftPoints,
                team2FinalScore: state.rightPoints,
                // 抢局制黑八手机 v5 不写局分，避免比分修正弹窗把比分预填为局分。
                team1SetScore: nil,
                team2SetScore: nil,
                winnerIdentity: resolvedWinner(
                    fallbackLeft: state.leftPoints, fallbackRight: state.rightPoints
                ),
                participants: nil,
                projectConfiguration: [
                    "scoreCoreGameType": gameType.rawValue,
                    "maxSets": String(state.targetPoints),
                    "targetScore": String(state.targetPoints),
                    "targetRacks": String(state.targetPoints),
                    "handicapRacks": String(state.handicapRacks),
                    "handicapBeneficiary": handicapTeam,
                    "eightBallHandicapRacks": String(state.handicapRacks),
                    "eightBallHandicapBeneficiary": handicapTeam,
                    "eightBallBallHandicapBeneficiary": state.ballHandicap?.beneficiary.rawValue ?? "none",
                    "eightBallBallHandicapMethod": state.ballHandicap?.method.rawValue ?? "",
                    "eightBallBallHandicapCount": String(state.ballHandicap?.count ?? 0),
                    "eightBallBallHandicapPicker": state.ballHandicap?.picker?.rawValue ?? ""
                ]
            )
        case .nineBall(let state):
            let count = max(2, state.playerCount)
            let points: [Int] = (0..<count).map { index in
                state.playerPoints.indices.contains(index) ? state.playerPoints[index] : 0
            }
            let names = (0..<count).map { index in
                state.resolvedName(
                    at: index,
                    fallback: resolvedName(participantNames, index, fallback: "选手 \(index + 1)")
                )
            }
            let winner: ScoreboardWinnerIdentity? = {
                if count == 2, let winnerSide {
                    return .participant(index: winnerSide == .left ? 0 : 1)
                }
                guard let best = points.max() else { return nil }
                let leaders = points.indices.filter { points[$0] == best }
                return leaders.count == 1 ? .participant(index: leaders[0]) : nil
            }()
            return SnapshotProjection(
                team1Name: names[0],
                team2Name: names[1],
                team1FinalScore: points[0],
                team2FinalScore: points[1],
                team1SetScore: nil,
                team2SetScore: nil,
                winnerIdentity: winner,
                participants: (0..<count).map { index in
                    RecordParticipantScore(name: names[index], score: points[index])
                },
                projectConfiguration: nineBallConfiguration(
                    config: state.config, ruleVersion: state.ruleVersion,
                    playerCount: count, breakerPlayer: state.breakerPlayer, gameType: gameType
                )
            )
        case .snooker(let state):
            let fallbackLeft = state.leftFrames != state.rightFrames ? state.leftFrames : state.leftScore
            let fallbackRight = state.leftFrames != state.rightFrames ? state.rightFrames : state.rightScore
            var configuration: [String: String] = [
                "scoreCoreGameType": gameType.rawValue,
                "maxFrames": String(state.maxFrames),
                // 与手机 ScoreboardRecordConfiguration.snooker 同口径，「再来一场」读取 maxSets / servingSide。
                "maxSets": String(state.maxFrames),
                "servingSide": state.firstBreaker.rawValue,
                "isSingles": String(state.doubles == nil)
            ]
            if state.initialReds != 15 {
                configuration["snookerInitialReds"] = String(state.initialReds)
            }
            return SnapshotProjection(
                team1Name: resolvedName(participantNames, 0, fallback: "斯诺克选手 1"),
                team2Name: resolvedName(participantNames, 1, fallback: "斯诺克选手 2"),
                team1FinalScore: state.leftScore,
                team2FinalScore: state.rightScore,
                team1SetScore: state.leftFrames,
                team2SetScore: state.rightFrames,
                winnerIdentity: resolvedWinner(
                    fallbackLeft: fallbackLeft, fallbackRight: fallbackRight
                ),
                participants: nil,
                projectConfiguration: configuration
            )
        case .football(let state):
            return SnapshotProjection(
                team1Name: state.leftName,
                team2Name: state.rightName,
                team1FinalScore: state.leftScore,
                team2FinalScore: state.rightScore,
                team1SetScore: nil,
                team2SetScore: nil,
                winnerIdentity: resolvedWinner(
                    fallbackLeft: state.leftScore, fallbackRight: state.rightScore
                ),
                participants: nil,
                projectConfiguration: [
                    "scoreCoreGameType": gameType.rawValue,
                    "footballHalfLengthSeconds": String(state.timer.halfLengthSeconds),
                    "showMatchTime": "true"
                ]
            )
        case .basketballTraining(let state):
            let counts = state.counts
            return SnapshotProjection(
                team1Name: resolvedName(
                    participantNames, 0, fallback: NSLocalizedString("shot_training_miss", value: "未中", comment: "")
                ),
                team2Name: resolvedName(
                    participantNames, 1, fallback: NSLocalizedString("shot_training_made", value: "命中", comment: "")
                ),
                team1FinalScore: counts.missed,
                team2FinalScore: counts.made,
                team1SetScore: nil,
                team2SetScore: nil,
                winnerIdentity: nil,
                participants: nil,
                projectConfiguration: [
                    "scoreCoreGameType": gameType.rawValue,
                    "type": "basketball_training",
                    "basketballTrainingScoringMode": state.mode.rawValue
                ]
            )
        }
    }

    private static func resolvedName(_ names: [String], _ index: Int, fallback: String) -> String {
        guard names.indices.contains(index) else { return fallback }
        let trimmed = names[index].trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }

    /// 与手机 `NineBallChaseState.nineBallRecordConfiguration` 同键名的字符串字典，
    /// 供 LinkCore 投影器在手表本地/联动九球记录中落全量规则配置（含 ruleVersion）。
    public static func nineBallConfiguration(
        config: NineBallChaseConfig,
        ruleVersion: Int,
        playerCount: Int,
        breakerPlayer: Int,
        gameType: ScoreCore.GameType = .nineBall
    ) -> [String: String] {
        var result: [String: String] = [
            "scoreCoreGameType": gameType.rawValue,
            "playerCount": String(playerCount),
            "isSingles": String(playerCount == 2),
            "nineBallBigGold": String(config.bigGold),
            "nineBallSmallGold": String(config.smallGold),
            "nineBallGoldenNine": String(config.goldenNine),
            "nineBallNormalWin": String(config.normalWin),
            "nineBallBallInHand": String(config.ballInHand),
            "nineBallFoul": String(config.foul),
            "nineBallRuleVersion": String(ruleVersion),
            "nineBallBreakerPlayer": String(breakerPlayer),
            "nineBallSmallGoldAllPay": String(config.smallGoldAllPay),
            "nineBallGoldRetainsBreak": String(config.goldRetainsBreak),
            "nineBallFolkBreakRule": config.effectiveFolkBreakRule.rawValue,
            "nineBallRuleFamily": config.ruleFamily.rawValue,
            "nineBallPointScheme": config.pointScheme.rawValue,
            "nineBallHandoffEnabled": String(config.handoffEnabled),
            "nineBallThirdFoul": String(config.thirdFoul),
            "nineBallBreakRule": config.breakRule.rawValue,
            "nineBallTotalRacks": String(config.totalRacks)
        ]
        if let handoffDouble = config.handoffDoubleEnabled {
            result["nineBallHandoffDoubleEnabled"] = String(handoffDouble)
        }
        if let shotCount = config.shotBallCount {
            result["nineBallShotBallCount"] = String(shotCount)
        }
        if let penaltyJSON = config.penaltyRules?.jsonString {
            result["nineBallPenaltyRules"] = penaltyJSON
        }
        if let folkJSON = config.folkRules?.jsonString {
            result["nineBallFolkRules"] = folkJSON
        }
        return result
    }

    /// 原子构建 CanonicalMatchRecord（完赛载荷/回传记录的唯一入口）。
    public static func canonicalRecord(
        id: String,
        kind: RecordGameKind,
        source: RecordSource,
        snapshot: LinkedScoreboardSnapshot,
        gameType: ScoreCore.GameType,
        winnerSide: MatchSide?,
        startEpochMilliseconds: Int64,
        endEpochMilliseconds: Int64,
        durationSeconds: Double,
        participantNames: [String],
        detailedActions: [DetailedScoreAction],
        totalScoreChanges: Int,
        additionalConfiguration: [String: String] = [:]
    ) -> CanonicalMatchRecord {
        let projection = project(
            snapshot: snapshot,
            gameType: gameType,
            winnerSide: winnerSide,
            participantNames: participantNames,
            source: source
        )
        let training: ScoreCore.ShotTrainingState?
        var effectiveActions = detailedActions
        var effectiveTotalChanges = totalScoreChanges
        if case .basketballTraining(let state) = snapshot {
            training = state
            // 投篮训练：即使调用方传空明细/0 总数，也必须从状态本身得到动作
            // 和完整尝试数（含 earlierCounts 折叠部分）。
            if effectiveActions.isEmpty {
                effectiveActions = state.detailedActions(endingAt: Date(
                    timeIntervalSince1970: Double(endEpochMilliseconds) / 1_000
                ))
            }
            if effectiveTotalChanges == 0 {
                effectiveTotalChanges = state.counts.attempts
            }
        } else {
            training = nil
        }
        return CanonicalMatchRecord(
            id: id,
            kind: kind,
            source: source,
            startEpochMilliseconds: startEpochMilliseconds,
            endEpochMilliseconds: endEpochMilliseconds,
            durationSeconds: durationSeconds,
            team1Name: projection.team1Name,
            team2Name: projection.team2Name,
            team1FinalScore: projection.team1FinalScore,
            team2FinalScore: projection.team2FinalScore,
            team1SetScore: projection.team1SetScore,
            team2SetScore: projection.team2SetScore,
            winnerIdentity: projection.winnerIdentity,
            detailedActions: effectiveActions,
            totalScoreChanges: effectiveTotalChanges,
            participants: projection.participants,
            projectConfiguration: projection.projectConfiguration.merging(additionalConfiguration) { _, additional in additional },
            basketballTraining: training
        )
    }
}
