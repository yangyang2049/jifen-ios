import Foundation
import LinkCore
import ScoreCore

@MainActor
enum SportsSetupWatchSessionLauncher {
    static func start(
        gameType: GameType,
        config: SportsSetupResult,
        using service: PhoneWatchLinkService
    ) async throws -> UUID {
        let coreGameType: ScoreCore.GameType
        var rules: RallyRuleSet
        switch gameType {
        case .pingpong:
            coreGameType = config.isSingles == false ? .pingpongDoubles : .pingpong
            var configured = RallyRuleSet.pingPong(
                maxSets: config.maxSets ?? 5,
                matchCompletionMode: config.matchCompletionMode ?? .bestOf
            )
            let target = max(1, config.pointsPerSet ?? 11)
            configured.pointsToWinSet = target
            configured.decidingSetSideSwitchPoint = RallyRuleSet.decidingSetSideSwitchPoint(
                for: coreGameType,
                pointsPerSet: target
            )
            configured.autoChangeSides = config.autoChangeSides ?? true
            rules = configured
        case .badminton:
            coreGameType = config.isSingles == false ? .badmintonDoubles : .badminton
            rules = config.badmintonRules
        case .pickleball:
            coreGameType = config.isSingles == false ? .pickleballDoubles : .pickleball
            var configured = RallyRuleSet.pickleball(
                maxSets: config.maxSets ?? 3,
                matchCompletionMode: config.matchCompletionMode ?? .bestOf
            )
            configured.pointsToWinSet = max(1, config.targetScore ?? 11)
            configured.pointCap = config.scoreCap
            configured.winByTwo = config.winByTwo ?? true
            configured.autoChangeSides = config.autoChangeSides ?? true
            configured.useRallyScoring = config.useRallyScoring ?? false
            configured.nextSetServerModel = config.isSingles == false ? .alternateFromOpening : .opening
            rules = configured
        case .tennis:
            let tennisType: ScoreCore.GameType = config.isSingles == false ? .tennisDoubles : .tennis
            let tennisRules = TennisRuleSet(
                maxSets: config.maxSets ?? 3,
                tieBreakPoints: config.tieBreakPoints == 10 ? 10 : 7,
                gamesPerSet: config.gamesPerSet ?? 6,
                setScoringMode: config.setScoringMode == "tiebreak_only" ? .tiebreakOnly : .regular,
                matchCompletionMode: config.matchCompletionMode ?? .bestOf,
                usesNoAdScoring: config.tennisDeuceMode == "no_ad",
                autoChangeSides: config.autoChangeSides ?? true
            )
            let opening: MatchSide = config.servingSide == MatchSide.right.rawValue ? .right : .left
            let defaultMembers = DefaultParticipantNames.doublesMembers
            let doublesNames: [String]? = config.isSingles == false ? [
                config.team1Player1Name ?? defaultMembers[0],
                config.team2Player1Name ?? defaultMembers[2],
                config.team1Player2Name ?? defaultMembers[1],
                config.team2Player2Name ?? defaultMembers[3]
            ] : nil
            let tennisState = TennisMatchState(
                leftName: config.team1Name,
                rightName: config.team2Name,
                rules: tennisRules,
                openingServer: opening,
                doublesPlayerNames: doublesNames,
                team0FirstReceiverSlotIndex: config.team0FirstReceiverSlotIndex,
                team1FirstReceiverSlotIndex: config.team1FirstReceiverSlotIndex
            )
            let tennisParticipantNames: [String]? = config.isSingles == false
                ? [config.team1Player1Name, config.team2Player1Name, config.team1Player2Name, config.team2Player2Name]
                    .compactMap { $0 }
                : [config.team1Name, config.team2Name]
            return try await service.startInteractiveOnWatch(
                gameType: tennisType,
                state: tennisState,
                participantNames: tennisParticipantNames
            )
        case .archery:
            let archery = ArcheryMatchState(
                leftName: config.team1Name,
                rightName: config.team2Name,
                currentShooterIsLeft: config.servingSide != MatchSide.right.rawValue,
                openingShooterIsLeft: config.servingSide != MatchSide.right.rawValue,
                archers: config.archeryPlayers, rules: .forFormat(config.competitionFormat)
            )
            return try await service.startInteractiveOnWatch(
                snapshot: .archery(archery),
                gameType: .archeryDual
            )
        case .eightBall:
            guard case let .some(.eightBall(target, racks, side, ball)) = config.billiardsConfiguration(for: .eightBall) else {
                throw PhoneWatchLinkService.InteractiveStartError.watchUnavailable
            }
            let eight = EightBallState.initial(targetPoints: target, handicapRacks: racks,
                handicapBeneficiary: side, ballHandicap: ball)
            return try await service.startInteractiveOnWatch(
                snapshot: .eightBall(eight),
                gameType: .eightBall,
                participantNames: [config.team1Name, config.team2Name]
            )
        case .nineBall:
            // 与九球设置弹层 confirm(startOnWatch:) 同口径：完整 v3 规则配置
            // （赛制 / 让杆 / 三犯 / 开球规则 / 总盘数）与开球人必须随快照下发，
            // 否则手表端会按旧 6 字段配置开局。
            guard case let .some(.nineBall(projectedNames, nineConfig)) = config.billiardsConfiguration(for: .nineBall) else {
                throw PhoneWatchLinkService.InteractiveStartError.watchUnavailable
            }
            let nine = NineBallChaseState.initial(
                config: nineConfig,
                playerCount: projectedNames.count,
                playerNames: projectedNames,
                ruleVersion: 3,
                breakerPlayer: config.nineBallBreakerPlayer ?? 0
            )
            return try await service.startInteractiveOnWatch(
                snapshot: .nineBall(nine),
                gameType: .nineBall
            )
        case .snooker:
            guard config.isSingles != false else {
                throw PhoneWatchLinkService.InteractiveStartError.watchUnavailable
            }
            let snooker = SnookerState.initial(
                striker: config.servingSide == MatchSide.right.rawValue ? .right : .left,
                maxFrames: config.maxSets ?? 1
            )
            return try await service.startInteractiveOnWatch(
                snapshot: .snooker(snooker),
                gameType: .snooker,
                participantNames: [config.team1Name, config.team2Name]
            )
        case .volleyball:
            coreGameType = .volleyball
            rules = .volleyball(maxSets: config.maxSets ?? 5)
            rules.autoChangeSides = config.autoChangeSides ?? true
        case .beachVolleyball:
            coreGameType = .beachVolleyball
            rules = config.beachVolleyballRules
        case .airVolleyball:
            coreGameType = .airVolleyball
            rules = .airVolleyball(maxSets: config.maxSets ?? 3)
            rules.autoChangeSides = config.autoChangeSides ?? true
        case .shuttlecock:
            coreGameType = .shuttlecock
            rules = config.shuttlecockRules
        case .squash:
            coreGameType = .squash
            rules = config.squashRules
        case .foosball:
            coreGameType = config.isSingles == false ? .foosballDoubles : .foosball
            rules = config.foosballRules
        case .basketballTraining:
            let mode = ShotTrainingMode(rawValue: config.basketballTrainingScoringMode ?? "") ?? .fixed1
            return try await service.startInteractiveOnWatch(
                snapshot: .basketballTraining(.init(mode: mode)),
                gameType: .basketballTraining
            )
        case .football, .football5v5:
            let fiveAside = gameType == .football5v5
            let halfLength = config.footballHalfLengthSeconds
                ?? (fiveAside ? 20 * 60 : 45 * 60)
            // 联动开局同样直接用 Reducer State：时钟锚点、分秒余量（此处为 0）、
            // 补时与换边字段全部随状态下发，5 人制保留未开球态。
            let state = FootballMatchReducer.initial(
                leftName: config.team1Name,
                rightName: config.team2Name,
                isFiveAside: fiveAside,
                halfLengthSeconds: halfLength,
                at: Int64(Date().timeIntervalSince1970 * 1_000)
            )
            return try await service.startInteractiveOnWatch(
                snapshot: .football(state),
                gameType: fiveAside ? .football5v5 : .football,
                participantNames: [config.team1Name, config.team2Name]
            )
        default:
            throw PhoneWatchLinkService.InteractiveStartError.watchUnavailable
        }

        let openingServer: MatchSide = config.servingSide == MatchSide.right.rawValue ? .right : .left
        let state = rallyInitialState(
            config: config,
            coreGameType: coreGameType,
            rules: rules,
            openingServer: openingServer
        )
        return try await service.startInteractiveOnWatch(
            gameType: coreGameType,
            state: state,
            participantNames: Self.rallyParticipantNames(for: config, coreGameType: coreGameType)
        )
    }

    /// Builds the exact initial rally state shared with the Watch snapshot.
    /// A confirmed doubles court is applied before the handshake so the
    /// roster, serve order, swaps and sides are identical on every surface.
    static func rallyInitialState(
        config: SportsSetupResult,
        coreGameType: ScoreCore.GameType,
        rules: RallyRuleSet,
        openingServer: MatchSide
    ) -> RallyMatchState {
        let competitionPlayerNames: [String]? = {
            if coreGameType == .beachVolleyball { return config.beachVolleyballPlayerNames }
            guard coreGameType == .shuttlecock, config.competitionFormat == .team else { return nil }
            return [
                config.team1Player1Name,
                config.team1Player2Name,
                config.team1Player3Name,
                config.team2Player1Name,
                config.team2Player2Name,
                config.team2Player3Name
            ].map { $0?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        }()
        let state = RallyMatchEngine.initial(
            leftName: config.team1Name,
            rightName: config.team2Name,
            rules: rules,
            openingServer: openingServer,
            doubles: linkedDoublesState(for: coreGameType, config: config, openingServer: openingServer),
            competitionFormat: coreGameType == .beachVolleyball ? .doubles : config.competitionFormat,
            competitionPlayerNames: competitionPlayerNames
        )
        guard [.badmintonDoubles, .pingpongDoubles, .pickleballDoubles].contains(coreGameType),
              let court = config.doublesOpeningCourt else { return state }
        return court.applying(to: state)
    }

    private static func rallyParticipantNames(
        for config: SportsSetupResult,
        coreGameType: ScoreCore.GameType
    ) -> [String] {
        if [.volleyball, .beachVolleyball, .airVolleyball].contains(coreGameType) {
            return [config.team1Name, config.team2Name]
        }
        let usesDoublesRoster: Bool
        if coreGameType == .shuttlecock {
            usesDoublesRoster = config.competitionFormat == .doubles || config.competitionFormat == .mixedDoubles
        } else {
            usesDoublesRoster = config.isSingles == false
        }
        if usesDoublesRoster {
            let defaultMembers = DefaultParticipantNames.doublesMembers
            return [
                config.team1Player1Name ?? defaultMembers[0],
                config.team2Player1Name ?? defaultMembers[2],
                config.team1Player2Name ?? defaultMembers[1],
                config.team2Player2Name ?? defaultMembers[3]
            ]
        }
        return [config.team1Name, config.team2Name]
    }

    private static func linkedDoublesState(
        for gameType: ScoreCore.GameType,
        config: SportsSetupResult,
        openingServer: MatchSide
    ) -> RallyDoublesState? {
        let usesDoublesRoster: Bool
        if gameType == .shuttlecock {
            usesDoublesRoster = config.competitionFormat == .doubles || config.competitionFormat == .mixedDoubles
        } else {
            usesDoublesRoster = config.isSingles == false
        }
        guard usesDoublesRoster else { return nil }
        let defaultMembers = DefaultParticipantNames.doublesMembers
        let names = [
            config.team1Player1Name ?? defaultMembers[0],
            config.team2Player1Name ?? defaultMembers[2],
            config.team1Player2Name ?? defaultMembers[1],
            config.team2Player2Name ?? defaultMembers[3]
        ]
        switch gameType {
        case .pingpongDoubles:
            return .pingPong(
                playerNames: names,
                openingServerSlotIndex: openingServer == .left ? 0 : 1,
                openingReceiverSlotIndex: openingServer == .left ? 1 : 0
            )
        case .badmintonDoubles, .shuttlecock:
            return .badminton(playerNames: names, servingTeam0: openingServer == .left)
        case .pickleballDoubles:
            return .pickleball(playerNames: names, servingTeam0: openingServer == .left)
        case .foosballDoubles:
            return .foosball(playerNames: names)
        default:
            return nil
        }
    }
}
