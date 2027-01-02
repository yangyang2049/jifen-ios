import LinkCore
import PersistenceCore
import ScoreCore
import SessionCore
import SwiftUI

struct UnfinishedGameSummary: Sendable {
    enum Source: Sendable {
        case resume(UUID)
        case linked(UUID)
    }

    let source: Source
    let gameType: GameType
    let exactScoreCoreGameType: ScoreCore.GameType
    struct RankPanel: Sendable {
        let name: String
        let rank: String
    }

    private(set) var rankPanels: [RankPanel] = []
    let scoreText: String
    let matchTitle: String
    let linkStatusText: String?
    let linkedSetupResult: SportsSetupResult?
    /// Last real progress time used by the ten-day Home visibility window.
    let lastProgressAt: TimeInterval
    /// 显式「保存进度并退出」的草稿不占首页入口，但仍保留在记录页可续赛。
    let hiddenFromHome: Bool

    var recordIdentifier: String {
        switch source {
        case .resume(let id): id.uuidString
        case .linked(let id): id.uuidString
        }
    }

    nonisolated static func load(session entry: ResumeSessionSummary) async -> Self? {
        await Task.detached(priority: .userInitiated) {
            Self(session: entry)
        }.value
    }

    nonisolated init?(session entry: ResumeSessionSummary) {
        guard let appGameType = GameType(scoreCoreGameType: entry.gameType) else { return nil }
        source = .resume(entry.sessionId)
        gameType = appGameType
        exactScoreCoreGameType = entry.gameType
        matchTitle = Self.matchTitle(participants: entry.participants, gameType: entry.gameType)
        linkStatusText = nil
        linkedSetupResult = nil
        hiddenFromHome = entry.hiddenFromHome == true

        let url = ResumeSessionRepository.defaultRootURL().appendingPathComponent(entry.snapshotPath)
        guard let envelopeData = try? Data(contentsOf: url),
              let envelope = try? JSONDecoder().decode(
                ResumeSessionEnvelope.self,
                from: envelopeData
              ) else { return nil }
        lastProgressAt = Self.effectiveProgressAt(envelope: envelope)
        if envelope.payloadKind == .manualState {
            if appGameType == .guandan || appGameType == .shengji,
               let draft = try? JSONDecoder().decode(ManualScoreboardResumeState.self, from: envelope.payload),
               draft.gameType == appGameType, let data = draft.stateSnapshot {
                // A series summary may contain match wins instead of the two current card ranks.
                if appGameType == .guandan {
                    let decoder = JSONDecoder()
                    if let state = (try? decoder.decode(GuandanResumeState.self, from: data))?.state
                        ?? (try? decoder.decode(GuandanMatchState.self, from: data)) {
                        rankPanels = [
                            RankPanel(name: state.redTeam.name, rank: state.displayRank(for: .red)),
                            RankPanel(name: state.blueTeam.name, rank: state.displayRank(for: .blue))
                        ]
                    }
                } else if let state = ReducerScoreboardRecordPersistence.decodeSnapshot(data, as: ShengjiTierState.self)?.state {
                    let panels = [
                        RankPanel(name: draft.team1Name, rank: shengjiRankLabel(state.leftIndex)),
                        RankPanel(name: draft.team2Name, rank: shengjiRankLabel(state.rightIndex))
                    ]
                    rankPanels = state.sidesSwapped ? Array(panels.reversed()) : panels
                }
            }
            scoreText = envelope.scoreSummary
            return
        }
        let data = envelope.payload
        switch entry.gameType {
        case .basketball, .threeBasketball:
            let session = (try? JSONDecoder().decode(
                ScoreSessionResumeBundle<BasketballMatchState, BasketballMatchEvent, BasketballMatchIntent>.self,
                from: data
            ))?.currentSession ?? (try? JSONDecoder().decode(
                ScoreSession<BasketballMatchState, BasketballMatchEvent>.self,
                from: data
            ))
            guard let session else { return nil }
            scoreText = "\(session.state.leftScore) : \(session.state.rightScore)"
        case .pingpong, .pingpongDoubles, .badminton, .badmintonDoubles, .pickleball, .pickleballDoubles,
             .shuttlecock, .squash, .volleyball, .airVolleyball, .beachVolleyball, .foosball, .foosballDoubles:
            let session = (try? JSONDecoder().decode(
                ScoreSessionResumeBundle<RallyMatchState, RallyMatchEvent, RallyMatchIntent>.self,
                from: data
            ))?.currentSession ?? (try? JSONDecoder().decode(
                ScoreSession<RallyMatchState, RallyMatchEvent>.self,
                from: data
            ))
            guard let session else { return nil }
            scoreText = session.state.leftSets > 0 || session.state.rightSets > 0
                ? "\(session.state.leftSets) : \(session.state.rightSets)"
                : "\(session.state.leftPoints) : \(session.state.rightPoints)"
        case .tennis, .tennisDoubles, .softTennis, .padel:
            let session = (try? JSONDecoder().decode(
                ScoreSessionResumeBundle<TennisMatchState, TennisMatchEvent, TennisMatchIntent>.self,
                from: data
            ))?.currentSession ?? (try? JSONDecoder().decode(
                ScoreSession<TennisMatchState, TennisMatchEvent>.self,
                from: data
            ))
            guard let session else { return nil }
            scoreText = "\(session.state.leftSets) : \(session.state.rightSets)"
        case .eightBall:
            guard let bundle = try? JSONDecoder().decode(
                ScoreSessionResumeBundle<EightBallState, EightBallEvent, EightBallIntent>.self,
                from: data
            ) else { return nil }
            scoreText = "\(bundle.currentSession.state.leftPoints) : \(bundle.currentSession.state.rightPoints)"
        case .nineBall:
            guard let bundle = try? JSONDecoder().decode(
                ScoreSessionResumeBundle<NineBallChaseState, NineBallChaseEvent, NineBallChaseIntent>.self,
                from: data
            ) else { return nil }
            scoreText = bundle.currentSession.state.playerPoints
                .prefix(bundle.currentSession.state.playerCount)
                .map(String.init)
                .joined(separator: " : ")
        case .snooker:
            guard let bundle = try? JSONDecoder().decode(
                ScoreSessionResumeBundle<SnookerState, SnookerEvent, SnookerIntent>.self,
                from: data
            ) else { return nil }
            let state = bundle.currentSession.state
            scoreText = state.maxFrames > 1
                ? "\(state.leftFrames) : \(state.rightFrames)"
                : "\(state.leftScore) : \(state.rightScore)"
        case .archeryDual:
            guard let session = try? JSONDecoder().decode(
                ScoreSession<ArcheryMatchState, ArcheryMatchEvent>.self,
                from: data
            ) else { return nil }
            scoreText = session.state.leftSetPoints > 0 || session.state.rightSetPoints > 0
                ? "\(session.state.leftSetPoints) : \(session.state.rightSetPoints)"
                : "\(session.state.leftArrowSum) : \(session.state.rightArrowSum)"
        default:
            return nil
        }
    }

    init?(linked descriptor: PhoneWatchLinkService.LinkedResumeDescriptor) {
        guard let appGameType = GameType(scoreCoreGameType: descriptor.gameType) else {
            return nil
        }
        source = .linked(descriptor.handle.sessionId)
        gameType = appGameType
        exactScoreCoreGameType = descriptor.gameType
        lastProgressAt = Date().timeIntervalSince1970
        hiddenFromHome = false
        let names = descriptor.setup.participantNames

        switch descriptor.snapshot {
        case .rally(let state):
            scoreText = state.leftSets > 0 || state.rightSets > 0
                ? "\(state.leftSets) : \(state.rightSets)"
                : "\(state.leftPoints) : \(state.rightPoints)"
            matchTitle = Self.racketMatchTitle(
                leftName: state.leftName,
                rightName: state.rightName,
                doublesNames: state.doubles?.playerNames
            )
        case .tennis(let state):
            scoreText = "\(state.leftSets) : \(state.rightSets)"
            matchTitle = Self.racketMatchTitle(
                leftName: state.leftName,
                rightName: state.rightName,
                doublesNames: state.doublesPlayerNames
            )
        case .archery(let state):
            scoreText = state.leftSetPoints > 0 || state.rightSetPoints > 0
                ? "\(state.leftSetPoints) : \(state.rightSetPoints)"
                : "\(state.leftArrowSum) : \(state.rightArrowSum)"
            matchTitle = "\(state.leftName) vs \(state.rightName)"
        case .eightBall(let state):
            scoreText = "\(state.leftPoints) : \(state.rightPoints)"
            matchTitle = Self.namesTitle(names)
        case .nineBall(let state):
            scoreText = state.playerPoints.prefix(state.playerCount)
                .map(String.init)
                .joined(separator: " : ")
            matchTitle = (0..<state.playerCount)
                .map { state.resolvedName(at: $0) }
                .joined(separator: " · ")
        case .snooker(let state):
            scoreText = state.maxFrames > 1
                ? "\(state.leftFrames) : \(state.rightFrames)"
                : "\(state.leftScore) : \(state.rightScore)"
            matchTitle = Self.namesTitle(names)
        case .basketballTraining(let state):
            let counts = state.counts
            scoreText = "\(counts.made)/\(counts.attempts) · \(counts.rate)%"
            matchTitle = appGameType.displayName
        case .football(let state):
            scoreText = "\(state.leftScore) : \(state.rightScore)"
            // Football team names are part of the live state (they can be edited
            // during the match); the setup names may be stale.
            matchTitle = Self.namesTitle([state.leftName, state.rightName])
        }

        let linkMode = NSLocalizedString("linked_score_shared_mode", value: "Score on both devices", comment: "")
        let connection: String
        if descriptor.isReachable {
            connection = NSLocalizedString("linked_score_connected", value: "已连接", comment: "")
        } else {
            connection = NSLocalizedString("linked_score_disconnected", value: "已断开", comment: "")
        }
        linkStatusText = "\(linkMode) · \(connection)"
        linkedSetupResult = Self.linkedSetupResult(descriptor)
    }

    nonisolated static func effectiveProgressAt(
        envelope: ResumeSessionEnvelope
    ) -> TimeInterval {
        if let draft = try? AbandonedResumeRecordBuilder.buildDraft(envelope: envelope) {
            return DraftProgressClock.lastPlayedAt(for: draft)
        }
        return TimeInterval(envelope.startedAtEpochMilliseconds) / 1_000
    }

    nonisolated static func matchTitle(
        participants: [SessionParticipant],
        gameType: ScoreCore.GameType
    ) -> String {
        let nonemptyName: (SessionParticipant) -> String? = { participant in
            let name = participant.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : name
        }
        let doublesTypes: Set<ScoreCore.GameType> = [
            .pingpongDoubles, .badmintonDoubles, .tennisDoubles,
            .pickleballDoubles, .foosballDoubles
        ]

        if doublesTypes.contains(gameType) {
            var namesByID: [String: String] = [:]
            for participant in participants {
                if let name = nonemptyName(participant) {
                    // Tolerate malformed legacy snapshots that reused a slot ID.
                    namesByID[participant.id] = name
                }
            }
            let left = [namesByID["left-top"], namesByID["left-bottom"]].compactMap { $0 }
            let right = [namesByID["right-top"], namesByID["right-bottom"]].compactMap { $0 }
            if !left.isEmpty, !right.isEmpty {
                return "\(left.joined(separator: "/")) vs \(right.joined(separator: "/"))"
            }

            let names = participants.compactMap(nonemptyName)
            if names.count >= 4 {
                return "\(names[0])/\(names[2]) vs \(names[1])/\(names[3])"
            }
        }

        if gameType == .doudizhu {
            let doudizhuNames = participants.compactMap(nonemptyName)
            if doudizhuNames.count >= 3 {
                return doudizhuNames.joined(separator: " vs ")
            }
        }

        let names = participants.compactMap(nonemptyName)
        return names.count >= 2 ? "\(names[0]) vs \(names[1])" : names.joined(separator: " vs ")
    }

    private static func racketMatchTitle(
        leftName: String,
        rightName: String,
        doublesNames: [String]?
    ) -> String {
        guard let doublesNames, doublesNames.count >= 4 else {
            return "\(leftName) vs \(rightName)"
        }
        return "\(doublesNames[0])/\(doublesNames[2]) vs \(doublesNames[1])/\(doublesNames[3])"
    }

    private static func namesTitle(_ names: [String]) -> String {
        let trimmed = names
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return trimmed.count >= 2
            ? "\(trimmed[0]) vs \(trimmed[1])"
            : trimmed.joined(separator: " vs ")
    }

    private static func linkedSetupResult(
        _ descriptor: PhoneWatchLinkService.LinkedResumeDescriptor
    ) -> SportsSetupResult {
        let fallbackNames = descriptor.setup.participantNames
        var result = SportsSetupResult(
            team1Name: fallbackNames.first ?? "",
            team2Name: fallbackNames.dropFirst().first ?? ""
        )
        result.linkedWatchSessionId = descriptor.handle.sessionId
        result.startOnWatch = false
        result.isSingles = !descriptor.gameType.isDoublesScoreboard

        switch descriptor.snapshot {
        case .basketballTraining(let state):
            result.basketballTrainingScoringMode = state.mode.rawValue
        case .football(let state):
            result.team1Name = state.leftName
            result.team2Name = state.rightName
            result.footballHalfLengthSeconds = state.timer.halfLengthSeconds
        case .rally(let state):
            result.team1Name = state.leftName
            result.team2Name = state.rightName
            if descriptor.gameType == .shuttlecock {
                result.competitionFormat = state.competitionFormat ?? (state.doubles == nil ? .singles : .doubles)
                result.isSingles = state.doubles == nil
            }
            result.maxSets = state.rules.maxSets
            result.matchCompletionMode = state.rules.matchCompletionMode
            result.pointsPerSet = state.rules.pointsToWinSet
            result.targetScore = state.rules.pointsToWinSet
            result.winByTwo = state.rules.winByTwo
            result.scoreCap = state.rules.pointCap
            result.autoChangeSides = state.rules.autoChangeSides
            result.pingPongServeEveryFive = state.rules.usesFivePointService ? true : nil
            result.useRallyScoring = state.rules.useRallyScoring
            result.servingSide = state.openingServerSide.rawValue
            if let names = state.doubles?.playerNames, names.count >= 4 {
                result.team1Player1Name = names[0]
                result.team2Player1Name = names[1]
                result.team1Player2Name = names[2]
                result.team2Player2Name = names[3]
            }
        case .tennis(let state):
            result.team1Name = state.leftName
            result.team2Name = state.rightName
            result.maxSets = state.rules.maxSets
            result.matchCompletionMode = state.rules.matchCompletionMode
            result.tieBreakPoints = state.rules.tieBreakPoints
            result.gamesPerSet = state.rules.gamesPerSet
            if state.rules.familyProfile == .softTennis {
                result.softTennisMatchGames = state.rules.softTennisMatchGames ?? 7
            }
            result.setScoringMode = state.rules.setScoringMode.rawValue
            result.tennisDeuceMode = state.rules.usesNoAdScoring ? "no_ad" : "advantage"
            result.autoChangeSides = state.rules.autoChangeSides
            result.servingSide = state.openingServerSide.rawValue
            result.team0FirstReceiverSlotIndex = state.team0FirstReceiverSlotIndex
            result.team1FirstReceiverSlotIndex = state.team1FirstReceiverSlotIndex
            if let names = state.doublesPlayerNames, names.count >= 4 {
                result.team1Player1Name = names[0]
                result.team2Player1Name = names[1]
                result.team1Player2Name = names[2]
                result.team2Player2Name = names[3]
            }
        case .archery(let state):
            result.team1Name = state.leftName
            result.team2Name = state.rightName
            result.servingSide = state.openingShooterIsLeft ? "left" : "right"
        case .eightBall(let state):
            result.maxSets = state.targetPoints
            result.eightBallHandicapRacks = state.handicapRacks
            result.eightBallHandicapBeneficiary = state.handicapBeneficiary == .left
                ? "team1"
                : (state.handicapBeneficiary == .right ? "team2" : "none")
        case .nineBall(let state):
            result.playerCount = state.playerCount
            result.playerNames = (0..<state.playerCount).map {
                state.resolvedName(at: $0)
            }
            result.nineBallBigGold = state.config.bigGold
            result.nineBallSmallGold = state.config.smallGold
            result.nineBallGoldenNine = state.config.goldenNine
            result.nineBallNormalWin = state.config.normalWin
            result.nineBallBallInHand = state.config.ballInHand
            result.nineBallFoul = state.config.foul
            // v3 规则必须完整带回，否则首页续玩联动九球会丢赛制/让杆/开球等配置。
            result.nineBallSmallGoldAllPay = state.config.smallGoldAllPay
            result.nineBallGoldRetainsBreak = state.config.goldRetainsBreak
            result.nineBallFolkBreakRule = state.config.folkBreakRule?.rawValue
            result.nineBallRuleFamily = state.config.ruleFamily.rawValue
            result.nineBallPointScheme = state.config.pointScheme.rawValue
            result.nineBallHandoffEnabled = state.config.handoffEnabled
            result.nineBallHandoffDoubleEnabled = state.config.handoffDoubleEnabled
            result.nineBallThirdFoul = state.config.thirdFoul
            result.nineBallBreakRule = state.config.breakRule.rawValue
            result.nineBallTotalRacks = state.config.totalRacks
            result.nineBallFolkRules = state.config.folkRules
            result.nineBallRuleVersion = state.ruleVersion
            result.nineBallBreakerPlayer = state.breakerPlayer
        case .snooker(let state):
            result.maxSets = state.maxFrames
            result.servingSide = state.firstBreaker.rawValue
        }
        return result
    }
}

struct UnfinishedGameBarView: View {
    let record: UnfinishedGameSummary
    var isClosePending = false
    var onContinue: () -> Void
    var onClose: () -> Void

    private let barPadding: CGFloat = 8
    private let closeButtonGap: CGFloat = 12
    private let iconSize: CGFloat = 52

    private var barHeight: CGFloat {
        barPadding + iconSize + barPadding
    }

    private var iconBackgroundColor: Color {
        (getGameGradient(type: record.gameType).first ?? Color(hex: "#71717A")).opacity(0.5)
    }


    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                ZStack(alignment: .bottomTrailing) {
                    AppCatalogIcon(gameType: record.gameType, size: 36, artworkSize: 40)
                        .frame(width: iconSize, height: iconSize)
                        .background {
                            // 对齐安卓 UnfinishedPhoneDockBar：运动类无背景圆，
                            // 仅非运动类（桌上足球、棋牌等）保留圆形底色。
                            if !record.gameType.isSportsResumeIcon {
                                Circle().fill(iconBackgroundColor)
                            }
                        }

                    if case .linked = record.source {
                        Image(systemName: "applewatch")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 18, height: 18)
                            .background(Theme.primary)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Theme.homeNeutralCardBackground, lineWidth: 2))
                            .offset(x: 3, y: 3)
                    }
                }
                .padding(.trailing, Theme.padding)

                VStack(alignment: .leading, spacing: 2) {
                    Text(displayScore)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(Theme.homeNeutralCardTextPrimary)
                        .lineLimit(1)

                    Text(record.matchTitle)
                        .font(.system(size: 12))
                        .foregroundColor(Theme.homeNeutralCardTextSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onContinue)

            // 36pt 圆形关闭钮；二次确认态向左展开为红色"丢弃"胶囊（对齐安卓 UnfinishedPhoneDockBar）。
            Button(action: onClose) {
                ZStack {
                    closeButtonBackgroundColor
                    ZStack {
                        Image(systemName: "xmark")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(Theme.homeNeutralCardTextSecondary)
                            .opacity(isClosePending ? 0 : 1)
                        Text(NSLocalizedString("unfinished_discard_confirm_button", value: "确认放弃", comment: "Discard an unfinished match"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 5)
                            .opacity(isClosePending ? 1 : 0)
                    }
                }
                .frame(width: isClosePending ? 72 : 36, height: 36)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.trailing, closeButtonGap)
            .accessibilityLabel(
                isClosePending
                    ? NSLocalizedString("unfinished_abandon_confirm", value: "再点击一次丢弃比赛", comment: "")
                    : NSLocalizedString("unfinished_discard_button", value: "放弃", comment: "")
            )

            Button(action: onContinue) {
                Image(systemName: "play.fill")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundColor(Theme.textOnPrimary)
                    .frame(width: iconSize, height: iconSize)
                    .background(Theme.primary)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("unfinished_game_continue")
        }
        .padding(barPadding)
        .frame(height: barHeight)
        .background(Theme.homeNeutralCardBackground)
        .clipShape(Capsule())
        .shadow(color: Theme.lightModeShadow(0.22), radius: 8, x: 0, y: 0)
        .animation(.easeInOut(duration: 0.44), value: isClosePending)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("unfinished_game_bar")
    }

    private var closeButtonBackgroundColor: Color {
        if isClosePending {
            // 对齐安卓 ToolWhistleRed。
            return Color(red: 1, green: 0x3B / 255, blue: 0x30 / 255)
        }
        return Theme.quietChipFill
    }

    private var displayScore: String {
        record.scoreText
    }
}

struct UnfinishedGameDiscardToast: View {
    var body: some View {
        Text(NSLocalizedString("unfinished_abandon_confirm", value: "再点击一次丢弃比赛", comment: ""))
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(Theme.homeNeutralCardTextPrimary)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Theme.homeNeutralCardBackground)
            .clipShape(Capsule())
            .shadow(color: Theme.overlayShadow, radius: 4, x: 0, y: -2)
    }
}

// 对齐安卓 HomeUnfinishedRecentComponents.kt 的 GameType.isSportsResumeIcon：
// 运动类未完赛条图标为无背景圆的大 emoji，非运动类（桌上足球、棋牌、简单/多人计分等）保留圆形底色。
extension GameType {
    var isSportsResumeIcon: Bool {
        switch self {
        case .football, .football5v5, .basketball, .basketballTraining, .threeBasketball, .douniu,
             .volleyball, .airVolleyball, .beachVolleyball,
             .pingpong, .tennis, .shuttlecock, .squash, .softTennis, .padel,
             .badminton, .boxing, .billiards, .eightBall, .nineBall, .snooker,
             .pickleball, .archery:
            return true
        default:
            return false
        }
    }
}
