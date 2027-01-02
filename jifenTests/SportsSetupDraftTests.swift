import ScoreCore
import XCTest
@testable import jifen

@MainActor
final class SportsSetupDraftTests: XCTestCase {
    func testRankDirectStartIsExclusiveAndRunsOnce() {
        let ticket = RankCardLaunch(raw: "guandan")
        XCTAssertEqual(ticket.consume(current: "guandan", unfinished: nil, blocked: false), .start(.guandan))
        XCTAssertEqual(ticket.consume(current: "guandan", unfinished: nil, blocked: false), .home)
        for game in [jifen.GameType.guandan, .shengji] {
            let other: jifen.GameType = game == .guandan ? .shengji : .guandan
            func decision(_ draft: jifen.GameType?, blocked: Bool = false) -> RankCardLaunch.Decision {
                RankCardLaunch(raw: game.rawValue).consume(current: game.rawValue, unfinished: draft, blocked: blocked)
            }
            XCTAssertEqual(decision(game), .preview)
            XCTAssertEqual(decision(other), .home)
            XCTAssertEqual(decision(nil, blocked: true), .home)
            XCTAssertEqual(decision(nil), .start(game))
        }
        XCTAssertNil(RankCardLaunch.game("uno"))
        XCTAssertNil(RankCardLaunch.game(nil))
    }

    func testRacePresetsAndCustomThirteen() {
        var draft = SportsSetupDraft()
        var setup = SportsSetupResult(team1Name: "A", team2Name: "B")
        setup.maxSets = 13
        draft.initialize(gameType: .eightBall, initialSetup: setup, initialMaxSets: nil,
                         initialPointsPerSet: nil, initialTieBreakPoints: nil)
        XCTAssertEqual(draft.frameCountPresets(for: .eightBall), [1, 3, 5, 7, 9])
        XCTAssertEqual(draft.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: false).maxSets, 13)
    }

    func testSnookerDetailsUseConfiguredFramesAndOnlyLabelShortReds() throws {
        for frames in [1, 3, 5, 7, 11] {
            for reds in [6, 10, 15] {
                let state = SnookerState.initial(maxFrames: frames, initialReds: reds)
                let record = ScoreboardRecord(id: UUID().uuidString, gameType: .snooker, startTime: Date(),
                    team1Name: "A", team2Name: "B", team1FinalScore: 8, team2FinalScore: 0,
                    totalScoreChanges: 2, projectConfiguration: ScoreboardRecordConfiguration.snooker(state: state).mapValues(AnyCodable.init))
                let title = frames == 11
                    ? String.localizedStringWithFormat(NSLocalizedString("billiards_group_snooker_rules", comment: ""), frames)
                    : GroupMatchRules.bestOfTitle(maxSets: frames, sport: .billiards)
                let suffix = reds == 15 ? "" : " · \(reds) " + NSLocalizedString("snooker_reds", comment: "")
                XCTAssertEqual(RecordOverviewFormatText.description(record), title + suffix)
            }
        }
    }

    func testSnookerDoublesRecordRoundTripRestoresRulesAndBreaks() throws {
        for shot in [true, false] {
            var state = SnookerState.initial(striker: .right, maxFrames: 3, initialReds: 10)
            state.doubles = SnookerDoubles(names: ["A", "B", "C", "D"], breaker: .right,
                                            byShot: shot, winnerBreaks: true, rightSecond: true)
            for value in [1, 7] {
                state = SnookerReducer().reduce(state: state, intent: .potBall(points: value), at: 1).state
            }
            let record = ScoreboardRecord(id: UUID().uuidString, gameType: .snooker, startTime: Date(),
                team1Name: "A / B", team2Name: "C / D", team1FinalScore: 0, team2FinalScore: 8,
                totalScoreChanges: 2, projectConfiguration: ScoreboardRecordConfiguration.snooker(state: state).mapValues(AnyCodable.init))
            let saved = try JSONDecoder().decode(ScoreboardRecord.self, from: JSONEncoder().encode(record))
            let stats = try XCTUnwrap(SnookerDoublesRecordStats(saved))
            XCTAssertEqual(stats.teamHighBreaks, [0, 8])
            XCTAssertEqual(stats.points, shot ? [0, 0, 7, 1] : [0, 0, 0, 8])
            XCTAssertEqual(stats.personalHighBreaks, shot ? nil : [0, 0, 0, 8])
            let format = try XCTUnwrap(RecordOverviewFormatText.description(saved))
            XCTAssertTrue(format.hasPrefix(GroupMatchRules.bestOfTitle(maxSets: 3, sport: .billiards) + " · 10 "))
            XCTAssertTrue(format.contains(NSLocalizedString(shot ? "snooker_by_shot" : "snooker_by_visit", comment: "")))
            XCTAssertTrue(format.contains(NSLocalizedString("nine_ball_winner_breaks", comment: "")))
            XCTAssertTrue(format.contains("10"))
            XCTAssertEqual(RecordOverviewContentView(record: saved, forShare: true).overviewTitle,
                           saved.gameType.displayName + " · " + NSLocalizedString("pair_title", comment: ""))
            let setup = ScoreboardRecordConfiguration.setup(from: saved)
            var draft = SportsSetupDraft()
            draft.initialize(gameType: .snooker, initialSetup: setup, initialMaxSets: nil,
                             initialPointsPerSet: nil, initialTieBreakPoints: nil)
            XCTAssertFalse(draft.isSingles)
            let next = draft.makeResult(gameType: .snooker, usesDoublesPlayerInputs: true)
            XCTAssertEqual(next.maxSets, 3)
            XCTAssertEqual(next.snookerInitialReds, 10)
            XCTAssertEqual(next.servingSide, "right")
            let pair = try XCTUnwrap(next.snookerPair(firstBreaker: .right))
            XCTAssertEqual(pair.names, stats.names)
            XCTAssertTrue(pair.winnerBreaks)
            XCTAssertEqual(pair.byShot, shot)
            XCTAssertEqual(pair.next, [0, 3])
            XCTAssertEqual(pair.personalPoints, [0, 0, 0, 0])
            var old = saved
            old.projectConfiguration?["snookerTeamHighBreaks"] = nil
            XCTAssertEqual(SnookerDoublesRecordStats(old)?.teamHighBreaks, shot ? nil : [0, 8])
            old.projectConfiguration?["snookerPoints"] = AnyCodable([1])
            XCTAssertNil(SnookerDoublesRecordStats(old))
        }
    }

    func testSnookerTeamDrawKeepsPeopleWithSeatsAndDoesNotAffectSingles() throws {
        var draft = SportsSetupDraft()
        draft.initialize(gameType: .snooker, initialSetup: nil, initialMaxSets: 3,
                         initialPointsPerSet: nil, initialTieBreakPoints: nil)
        draft.isSingles = false
        draft.snookerRandomTeams = true
        draft.snookerInitialReds = 10
        let names = draft.snookerNames
        let person = ParticipantSelection(name: names[1], personRef: .init(id: "p1", kind: .guest))
        draft.participantSelections["side:0:player:1"] = person
        let setup = draft.makeResult(gameType: .snooker, usesDoublesPlayerInputs: true)
        XCTAssertEqual(setup.snookerRandomTeams, true)
        XCTAssertEqual(draft.snookerNames, names)
        draft.applySnookerTeams(red: [1, 1], blue: [0, 3])
        XCTAssertTrue(draft.snookerRandomTeams)
        XCTAssertEqual(draft.snookerNames, names)
        draft.applySnookerTeams(red: [2, 0], blue: [3, 1])
        XCTAssertFalse(draft.snookerRandomTeams)
        XCTAssertEqual(draft.snookerNames, [names[2], names[0], names[3], names[1]])
        XCTAssertEqual(draft.participantSelections, ["side:1:player:1": person])
        draft.selectSnookerBreaker(seat: 3)
        let drawn = draft.makeResult(gameType: .snooker, usesDoublesPlayerInputs: true)
        XCTAssertEqual(drawn.snookerInitialReds, 10)
        XCTAssertEqual(drawn.snookerPair(firstBreaker: .right)?.seat(.right), 3)
        draft.snookerRandomTeams = true
        draft.isSingles = true
        XCTAssertNil(draft.makeResult(gameType: .snooker, usesDoublesPlayerInputs: false).snookerRandomTeams)
    }

    func testSnookerBreakerDrawPreservesTeamsAndOtherOpener() throws {
        var draft = SportsSetupDraft()
        draft.initialize(gameType: .snooker, initialSetup: nil, initialMaxSets: 3,
                         initialPointsPerSet: nil, initialTieBreakPoints: nil)
        draft.isSingles = false
        let names = draft.snookerNames
        for seat in [1, 3, 0, 2] {
            let other = seat < 2 ? draft.snookerRightSecond : draft.snookerLeftSecond
            draft.selectSnookerBreaker(seat: seat)
            XCTAssertEqual(draft.snookerOpeningSeat, seat)
            XCTAssertEqual(seat < 2 ? draft.snookerRightSecond : draft.snookerLeftSecond, other)
            let setup = draft.makeResult(gameType: .snooker, usesDoublesPlayerInputs: true)
            let side: MatchSide = seat < 2 ? .left : .right
            XCTAssertEqual(setup.servingSide, side.rawValue)
            let pair = try XCTUnwrap(setup.snookerPair(firstBreaker: side))
            XCTAssertEqual(pair.seat(side), seat)
            XCTAssertEqual(pair.names, names)
        }
    }

    func testSnookerDoublesOpeningAndSinglesIsolation() throws {
        var draft = SportsSetupDraft()
        draft.initialize(gameType: .snooker, initialSetup: nil, initialMaxSets: 3,
                         initialPointsPerSet: nil, initialTieBreakPoints: nil)
        XCTAssertTrue(draft.isSingles)
        draft.isSingles = false
        draft.team1Player1Name = " A "
        draft.team1Player2Name = " B "
        draft.team2Player1Name = "C"
        draft.team2Player2Name = ""
        draft.snookerByShot = true
        draft.snookerWinnerBreaks = true
        draft.snookerRightSecond = true
        let setup = draft.makeResult(gameType: .snooker, usesDoublesPlayerInputs: true)
        let pair = try XCTUnwrap(setup.snookerPair(firstBreaker: .right))
        XCTAssertEqual(pair.names, ["A", "B", "C", DefaultParticipantNames.doublesMembers[3]])
        XCTAssertTrue(pair.byShot)
        XCTAssertTrue(pair.winnerBreaks)
        XCTAssertEqual(pair.seat(.right), 3)
        draft.isSingles = true
        let singles = draft.makeResult(gameType: .snooker, usesDoublesPlayerInputs: false)
        XCTAssertNil(singles.snookerPair(firstBreaker: .right))
        XCTAssertNil(singles.snookerByShot)
        XCTAssertNil(singles.team1Player2Name)
    }

    func testThreeBasketballSetupCarriesItsOwnGameMode() {
        let draft = SportsSetupDraft()
        XCTAssertEqual(draft.makeResult(gameType: .threeBasketball, usesDoublesPlayerInputs: false).basketballMode,
                       "three_x_three")
        XCTAssertEqual(draft.makeResult(gameType: .basketball, usesDoublesPlayerInputs: false).basketballMode,
                       "five_v_five")
    }

    func testBasketballCustomPreferencesPresetsAndRecordRestart() throws {
        let suite = "basketball-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = PreferencesManager(defaults: defaults)
        preferences.basketballRuleSet = "custom"
        preferences.basketballPeriodSeconds = 1200
        preferences.basketballOvertimeSeconds = 180
        var draft = SportsSetupDraft()
        draft.initialize(gameType: .basketball, initialSetup: nil, initialMaxSets: nil,
            initialPointsPerSet: nil, initialTieBreakPoints: nil, preferences: preferences)
        XCTAssertEqual(draft.basketballPeriodMinutes, 20)
        XCTAssertEqual(draft.basketballOvertimeMinutes, 3)
        draft.basketballRuleSet = "nba"
        let nba = draft.makeResult(gameType: .basketball, usesDoublesPlayerInputs: false)
        XCTAssertEqual(nba.basketballPeriodSeconds, 720)
        XCTAssertEqual(nba.basketballOvertimeSeconds, 300)
        draft.basketballRuleSet = "custom"
        let custom = draft.makeResult(gameType: .basketball, usesDoublesPlayerInputs: false)
        XCTAssertEqual(custom.basketballPeriodSeconds, 1200)
        XCTAssertEqual(custom.basketballOvertimeSeconds, 180)
        let record = ScoreboardRecord(id: UUID().uuidString, gameType: .basketball, startTime: Date(),
            team1Name: "H", team2Name: "A", team1FinalScore: 10, team2FinalScore: 8, totalScoreChanges: 3,
            extraData: ["basketballRuleSet": AnyCodable("custom"), "basketballPeriodSeconds": AnyCodable(1200),
                "basketballOvertimeSeconds": AnyCodable(180), "basketballGameTime": AnyCodable(137)])
        let restored = try JSONDecoder().decode(ScoreboardRecord.self, from: JSONEncoder().encode(record))
        let restart = ScoreboardRecordConfiguration.setup(from: restored)
        XCTAssertEqual(restart.basketballRuleSet, "custom")
        XCTAssertEqual(restart.basketballPeriodSeconds, 1200)
        XCTAssertEqual(restart.basketballOvertimeSeconds, 180)
    }

    func testNineBallPointResetDoesNotChangeBreakRulesOrTracking() {
        let family = NineBallSetupFamily.tournament
        var config = family.preset()
        config.totalRacks = 17
        config.breakRule = .alternate
        let original = config
        config.bigGold += 1
        config.thirdFoul += 2
        XCTAssertEqual(family.restoringPreset(config), original)
        var folk = NineBallSetupFamily.folk.preset()
        folk.shotBallCount = 9
        folk.ballInHand = 17
        let reset = NineBallSetupFamily.folk.restoringPreset(folk)
        XCTAssertEqual(reset.shotBallCount, 9)
        XCTAssertEqual(reset.ballInHand, 17)
    }

    func testNineBallTournamentSetupRoundTripKeepsRulesAndForcesSingles() throws {
        let original = SportsSetupResult(team1Name: "A", team2Name: "B", nineBallSmallGold: 9,
            nineBallBreakerPlayer: 1, nineBallRuleFamily: "tournament", nineBallPointScheme: "14710",
            nineBallHandoffEnabled: false, nineBallThirdFoul: 5, nineBallBreakRule: "alternate",
            nineBallTotalRacks: 3, playerCount: 4, playerNames: ["A", "B", "C", "D"])
        let setup = try JSONDecoder().decode(SportsSetupResult.self, from: JSONEncoder().encode(original))
        guard case let .nineBall(names, points) = setup.billiardsConfiguration(for: .nineBall) else { return XCTFail() }
        XCTAssertEqual(names, ["A", "B"])
        XCTAssertEqual(points.ruleFamily, .tournament)
        XCTAssertEqual(points.smallGold, 9)
        XCTAssertEqual(points.thirdFoul, 5)
        XCTAssertEqual(points.breakRule, .alternate)
        XCTAssertEqual(points.totalRacks, 3)
        XCTAssertFalse(points.handoffEnabled)
    }

    func testNineBallNewSetupUses14710AndDefaultTransferOptions() throws {
        let setup = SportsSetupResult(team1Name: "甲", team2Name: "乙")
        guard case let .nineBall(names, points) = setup.billiardsConfiguration(for: .nineBall) else {
            return XCTFail("Expected nine-ball configuration")
        }
        XCTAssertEqual(names, ["甲", "乙"])
        XCTAssertEqual(points.bigGold, 10)
        XCTAssertEqual(points.smallGold, 7)
        XCTAssertEqual(points.goldenNine, 4)
        XCTAssertEqual(points.normalWin, 4)
        XCTAssertEqual(points.foul, 1)
        XCTAssertFalse(points.smallGoldAllPay)
        XCTAssertTrue(points.goldRetainsBreak)
        XCTAssertEqual(points.effectiveFolkBreakRule, .winner)
    }

    func testNineBallFolkBreakRuleThroughGroupSetup() throws {
        for count in 2...4 {
            var rules = GroupBilliardsRules.defaults(.folk, count: count)
            XCTAssertEqual(rules.config.effectiveFolkBreakRule, .winner)
            for rule in NineBallFolkBreakRule.allCases {
                rules.config.effectiveFolkBreakRule = rule
                let setup = try rules.setup(names: Array(["A", "B", "C", "D"].prefix(count)))
                let decoded = try JSONDecoder().decode(SportsSetupResult.self, from: JSONEncoder().encode(setup))
                guard case let .nineBall(_, points) = decoded.billiardsConfiguration(for: .nineBall) else { return XCTFail() }
                XCTAssertEqual(points.effectiveFolkBreakRule, rule)
                XCTAssertEqual(points.goldRetainsBreak, rule != .next)
            }
        }
    }

    func testNineBallSetupOptionsRoundTripWithoutChangingLegacyPointValues() throws {
        let setup = SportsSetupResult(
            team1Name: "甲", team2Name: "乙",
            nineBallGoldenNine: 8,
            nineBallBreakerPlayer: 2,
            nineBallSmallGoldAllPay: true,
            nineBallGoldRetainsBreak: false,
            playerCount: 3, playerNames: ["甲", "乙", "丙"]
        )
        let decoded = try JSONDecoder().decode(SportsSetupResult.self, from: JSONEncoder().encode(setup))
        XCTAssertEqual(decoded, setup)
        guard case let .nineBall(_, points) = decoded.billiardsConfiguration(for: .nineBall) else {
            return XCTFail("Expected nine-ball configuration")
        }
        XCTAssertEqual(points.goldenNine, 8, "Explicit saved/custom values are not rewritten")
        XCTAssertTrue(points.smallGoldAllPay)
        XCTAssertFalse(points.goldRetainsBreak)
        XCTAssertEqual(points.effectiveFolkBreakRule, .next)
    }

    // MARK: - Match feature matrix (对齐安卓 SportsSetupMatchFeatures)

    func testMatchFeatureMatrixMirrorsAndroid() {
        // 乒乓球：单打 3 个，双打 2 个。
        XCTAssertEqual(
            SportsSetupMatchFeature.features(for: .pingpong, isSingles: true),
            [.autoChangeSides, .showMatchTime, .voiceAnnouncement]
        )
        XCTAssertEqual(
            SportsSetupMatchFeature.features(for: .pingpong, isSingles: false),
            [.autoChangeSides, .voiceAnnouncement]
        )
        // 拍类：自动换边 + 语音播报。
        for gameType: jifen.GameType in [.badminton, .tennis, .pickleball, .shuttlecock, .squash, .softTennis, .padel] {
            XCTAssertEqual(
                SportsSetupMatchFeature.features(for: gameType, isSingles: true),
                [.autoChangeSides, .voiceAnnouncement]
            )
        }
        // 排球类：自动换边 + 显示时间 + 语音播报（对齐安卓，3 个排球均含语音播报）。
        for gameType: jifen.GameType in [.volleyball, .beachVolleyball, .airVolleyball] {
            XCTAssertEqual(
                SportsSetupMatchFeature.features(for: gameType, isSingles: true),
                [.autoChangeSides, .showMatchTime, .voiceAnnouncement]
            )
        }
        // 其余项目严格对齐安卓 else -> emptyList：无功能区块（含语音播报）。
        for gameType: jifen.GameType in [
            .basketball, .threeBasketball, .boxing, .archery, .foosball,
            .billiards, .eightBall, .nineBall, .snooker,
            .guandan, .doudizhu, .shengji, .uno,
            .simpleScore, .multiScoreboard, .counter
        ] {
            XCTAssertTrue(
                SportsSetupMatchFeature.features(for: gameType, isSingles: true).isEmpty,
                "\(gameType.rawValue) should expose no match features"
            )
        }
        // 纯计时与棋类：无功能区块。
        for gameType: jifen.GameType in [.stopwatch, .football, .football5v5, .go, .xiangqi, .chess, .checkers] {
            XCTAssertTrue(
                SportsSetupMatchFeature.features(for: gameType, isSingles: true).isEmpty,
                "\(gameType.rawValue) should expose no match features"
            )
        }
    }

    func testMakeResultWritesVoiceAnnouncementOnlyWhenFeaturePresent() {
        // 斯诺克不在矩阵内（安卓无功能区块），不输出该字段。
        var snookerDraft = SportsSetupDraft()
        snookerDraft.initialize(
            gameType: .snooker,
            initialSetup: nil,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )
        snookerDraft.voiceAnnouncement = true
        XCTAssertNil(snookerDraft.makeResult(gameType: .snooker, usesDoublesPlayerInputs: false).voiceAnnouncement)

        // 计时项目矩阵为空，不输出该字段。
        var stopwatchDraft = SportsSetupDraft()
        stopwatchDraft.initialize(
            gameType: .stopwatch,
            initialSetup: nil,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )
        stopwatchDraft.voiceAnnouncement = true
        XCTAssertNil(stopwatchDraft.makeResult(gameType: .stopwatch, usesDoublesPlayerInputs: false).voiceAnnouncement)
    }

    func testUnsupportedVoiceLanguageOnlyDisablesSportsWithVoiceFeatures() {
        var draft = SportsSetupDraft()
        draft.voiceAnnouncement = true
        for gameType: jifen.GameType in [.snooker, .stopwatch, .boxing, .multiScoreboard] {
            XCTAssertNil(draft.makeResult(gameType: gameType, usesDoublesPlayerInputs: false, voiceSupported: false).voiceAnnouncement)
        }
        XCTAssertEqual(draft.makeResult(gameType: .pingpong, usesDoublesPlayerInputs: false, voiceSupported: false).voiceAnnouncement, false)
        XCTAssertEqual(draft.makeResult(gameType: .pingpong, usesDoublesPlayerInputs: false, voiceSupported: true).voiceAnnouncement, true)
    }

    func testInitializationAppliesSportDefaults() {
        var draft = SportsSetupDraft()

        draft.initialize(
            gameType: .pingpong,
            initialSetup: nil,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )

        let names = DefaultParticipantNames.resolve(for: .pingpong)
        XCTAssertEqual(draft.team1Name, names.left)
        XCTAssertEqual(draft.team2Name, names.right)
        XCTAssertTrue(draft.isSingles)
        XCTAssertEqual(draft.selectedMaxSets, 5)
        XCTAssertEqual(draft.selectedPointsPerSet, 11)
        XCTAssertEqual(draft.matchCompletionMode, .bestOf)
    }

    func testAndroid31SetupPresetOrderAndSportSpecificSetChoices() {
        var draft = SportsSetupDraft()
        XCTAssertEqual(draft.pointPresets(for: .pingpong), [7, 9, 11, 15, 21])
        XCTAssertEqual(draft.pointPresets(for: .badminton), [11, 15, 21])
        XCTAssertEqual(draft.pointPresets(for: .shuttlecock), [11, 15, 21])
        XCTAssertEqual(draft.pointPresets(for: .foosball), [5, 7, 8])

        draft.matchCompletionMode = .bestOf
        XCTAssertEqual(draft.matchCompletionPresets(for: .tennis), [1, 3, 5, 7])
        XCTAssertEqual(draft.matchCompletionPresets(for: .badminton), [1, 3, 5])
        XCTAssertEqual(draft.matchCompletionPresets(for: .foosball), [1, 3, 5, 7])

        draft.matchCompletionMode = .playAll
        // 对齐安卓 setupMaxSetsPresets：每个分支固定 4 个预设，第 5 局改由自定义输入承接。
        XCTAssertEqual(draft.matchCompletionPresets(for: .tennis), [1, 2, 3, 4])
        XCTAssertEqual(draft.matchCompletionPresets(for: .badminton), [1, 2, 3, 4])
        XCTAssertEqual(draft.matchCompletionPresets(for: .foosball), [1, 3, 5, 7])
    }

    func testNewSportDefaultsAndExplicitSetupProjectionMatchAndroid31() {
        var shuttlecock = SportsSetupDraft()
        shuttlecock.initialize(
            gameType: .shuttlecock,
            initialSetup: nil,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )
        XCTAssertEqual(shuttlecock.selectedMaxSets, 3)
        XCTAssertEqual(shuttlecock.selectedPointsPerSet, 21)
        let shuttlecockResult = shuttlecock.makeResult(gameType: .shuttlecock, usesDoublesPlayerInputs: false)
        XCTAssertEqual(shuttlecockResult.maxSets, 3)
        XCTAssertEqual(shuttlecockResult.matchCompletionMode, .bestOf)

        var squash = SportsSetupDraft()
        squash.initialize(
            gameType: .squash,
            initialSetup: nil,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )
        XCTAssertEqual(squash.selectedMaxSets, 5)

        var softTennis = SportsSetupDraft()
        softTennis.softTennisMatchGames = 9
        let softResult = softTennis.makeResult(gameType: .softTennis, usesDoublesPlayerInputs: true)
        XCTAssertEqual(softResult.maxSets, 1)
        XCTAssertEqual(softResult.gamesPerSet, 4)
        XCTAssertEqual(softResult.tieBreakPoints, 7)
        XCTAssertEqual(softResult.tennisDeuceMode, "advantage")
        XCTAssertEqual(softResult.softTennisMatchGames, 9)

        var padel = SportsSetupDraft()
        padel.padelDeuceMode = .goldenPoint
        let padelResult = padel.makeResult(gameType: .padel, usesDoublesPlayerInputs: true)
        XCTAssertEqual(padelResult.maxSets, 3)
        XCTAssertEqual(padelResult.gamesPerSet, 6)
        XCTAssertEqual(padelResult.tieBreakPoints, 7)
        XCTAssertEqual(padelResult.tennisDeuceMode, PadelDeuceMode.goldenPoint.rawValue)
        XCTAssertEqual(padelResult.padelDeuceMode, .goldenPoint)
    }

    func testPadelIsFixedDoublesAndPreservesFourNamedPlayers() {
        var draft = SportsSetupDraft()
        draft.initialize(
            gameType: .padel,
            initialSetup: nil,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )
        XCTAssertFalse(draft.isSingles)
        XCTAssertEqual(draft.competitionFormat, .doubles)

        draft.team1Player1Name = "甲一"
        draft.team1Player2Name = "甲二"
        draft.team2Player1Name = "乙一"
        draft.team2Player2Name = "乙二"
        let result = draft.makeResult(gameType: .padel, usesDoublesPlayerInputs: true)
        XCTAssertEqual(result.competitionFormat, .doubles)
        XCTAssertEqual(result.isSingles, false)
        XCTAssertEqual(result.team1Name, "甲一/甲二")
        XCTAssertEqual(result.team2Name, "乙一/乙二")
        XCTAssertEqual(result.team1Player1Name, "甲一")
        XCTAssertEqual(result.team1Player2Name, "甲二")
        XCTAssertEqual(result.team2Player1Name, "乙一")
        XCTAssertEqual(result.team2Player2Name, "乙二")
    }

    func testFixedDoublesRoomSetupUsesFourDefaultMembers() {
        let red = NSLocalizedString("co_score_default_red", value: "主队", comment: "")
        let blue = NSLocalizedString("co_score_default_blue", value: "客队", comment: "")
        let defaults = DefaultParticipantNames.doublesMembers
        for game: jifen.GameType in [.padel, .beachVolleyball] {
            var draft = SportsSetupDraft()
            let setup = CoScoringSession.initialProjectSetup(gameType: game, redName: red, blueName: blue)
            draft.initialize(gameType: game, initialSetup: setup, initialMaxSets: nil,
                             initialPointsPerSet: nil, initialTieBreakPoints: nil)
            let result = draft.makeResult(gameType: game, usesDoublesPlayerInputs: true)
            XCTAssertEqual([result.team1Player1Name, result.team1Player2Name,
                            result.team2Player1Name, result.team2Player2Name], defaults.map(Optional.some))

            let named = CoScoringSession.initialProjectSetup(gameType: game, redName: "Ada / Bea", blueName: blue)
            XCTAssertEqual(named.team1Name, "Ada / Bea")
            XCTAssertEqual(named.team2Name, DefaultParticipantNames.doublesSideNames(for: game).right)
        }
        let singles = CoScoringSession.initialProjectSetup(gameType: .badminton, redName: red, blueName: blue)
        XCTAssertEqual(singles.team1Name, red)
        XCTAssertEqual(singles.team2Name, blue)
    }

    func testBeachVolleyballSetupBuildsTwoPlayerLabels() {
        var draft = SportsSetupDraft()
        draft.team1Player1Name = " Ada / Club "
        draft.team1Player2Name = "Bea"
        draft.team2Player1Name = "Cai"
        draft.team2Player2Name = " Dee "
        let result = draft.makeResult(gameType: .beachVolleyball, usesDoublesPlayerInputs: true)
        XCTAssertEqual(result.team1Name, "Ada / Club / Bea")
        XCTAssertEqual(result.team2Name, "Cai / Dee")
        XCTAssertEqual(result.team1Player1Name, "Ada / Club")
        XCTAssertEqual(result.team1Player2Name, "Bea")
        XCTAssertEqual(result.team2Player1Name, "Cai")
        XCTAssertEqual(result.team2Player2Name, "Dee")
        XCTAssertEqual(result.beachVolleyballPlayerNames, ["Ada / Club", "Bea", "Cai", "Dee"])
        XCTAssertEqual(result.competitionFormat, .doubles)
    }

    func testShuttlecockTeamFormatBuildsThreePlayerTeamNames() {
        var draft = SportsSetupDraft()
        draft.initialize(
            gameType: .shuttlecock,
            initialSetup: nil,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )
        XCTAssertEqual(draft.competitionFormat, .team)
        draft.team1Player1Name = "甲一"
        draft.team1Player2Name = "甲二"
        draft.team1Player3Name = "甲三"
        draft.team2Player1Name = "乙一"
        draft.team2Player2Name = "乙二"
        draft.team2Player3Name = "乙三"

        let result = draft.makeResult(gameType: .shuttlecock, usesDoublesPlayerInputs: false)
        XCTAssertEqual(result.team1Name, "甲一/甲二/甲三")
        XCTAssertEqual(result.team2Name, "乙一/乙二/乙三")
        XCTAssertEqual(result.team1Player3Name, "甲三")
        XCTAssertEqual(result.team2Player3Name, "乙三")
    }

    func testSnookerMatchTitleNormalizesWhitespaceAndFortyCodePointLimit() {
        var draft = SportsSetupDraft()
        draft.matchTitleEnabled = true
        draft.matchTitle = "  全国\n邀请赛   决赛  "
        XCTAssertEqual(
            draft.makeResult(gameType: .snooker, usesDoublesPlayerInputs: false).matchTitle,
            "全国 邀请赛 决赛"
        )

        draft.matchTitle = String(repeating: "赛", count: 45)
        let limited = draft.makeResult(gameType: .snooker, usesDoublesPlayerInputs: false).matchTitle
        XCTAssertEqual(limited?.unicodeScalars.count, 40)

        let setup = SportsSetupResult(team1Name: "A", team2Name: "B", matchTitle: "  半决赛  ")
        var restored = SportsSetupDraft()
        restored.initialize(
            gameType: .snooker,
            initialSetup: setup,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )
        XCTAssertTrue(restored.matchTitleEnabled)
        XCTAssertEqual(restored.matchTitle, "  半决赛  ")
        XCTAssertEqual(
            restored.makeResult(gameType: .snooker, usesDoublesPlayerInputs: false).matchTitle,
            "半决赛"
        )
    }

    func testBoxingCustomRoundCountRestoresFromDedicatedField() {
        var setup = SportsSetupResult(team1Name: "A", team2Name: "B")
        setup.maxRounds = 15
        var draft = SportsSetupDraft()
        draft.initialize(
            gameType: .boxing,
            initialSetup: setup,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )

        XCTAssertEqual(draft.selectedMaxSets, 15)
        XCTAssertEqual(draft.customMaxSetsText, "15")
        XCTAssertEqual(
            draft.makeResult(gameType: .boxing, usesDoublesPlayerInputs: false).maxRounds,
            15
        )
    }

    func testPickleballRestoreKeepsAndroid31TargetAndCapInsteadOfReapplyingDefaults() {
        var setup = SportsSetupResult(team1Name: "A", team2Name: "B")
        setup.maxSets = 3
        setup.targetScore = 21
        var restored = SportsSetupDraft()
        restored.initialize(
            gameType: .pickleball,
            initialSetup: setup,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )
        XCTAssertEqual(restored.pickleballTargetScore, 21)

        setup.targetScore = 11
        setup.scoreCap = 15
        restored.initialize(
            gameType: .pickleball,
            initialSetup: setup,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )
        XCTAssertEqual(restored.pickleballTargetScore, 11)
        XCTAssertEqual(restored.pickleballScoreCap, 15)
    }

    func testPickleballPresetSetSelectionUpdatesTargetLikeAndroid31() {
        var draft = SportsSetupDraft()
        draft.initialize(
            gameType: .pickleball,
            initialSetup: nil,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )

        draft.pickleballScoreCap = 15
        draft.selectMatchCompletionPreset(1, gameType: .pickleball)
        XCTAssertEqual(draft.selectedMaxSets, 1)
        XCTAssertEqual(draft.pickleballTargetScore, 15)
        XCTAssertNil(draft.pickleballScoreCap)

        draft.selectMatchCompletionPreset(3, gameType: .pickleball)
        XCTAssertEqual(draft.selectedMaxSets, 3)
        XCTAssertEqual(draft.pickleballTargetScore, 11)
    }

    func testRacketSetupResultProjectsIntoExactScoreCoreRules() {
        var pingPongDraft = SportsSetupDraft()
        pingPongDraft.selectedMaxSets = 7
        pingPongDraft.selectedPointsPerSet = 9
        pingPongDraft.isSingles = false
        pingPongDraft.autoChangeSides = false
        let pingPong = pingPongDraft.makeResult(
            gameType: .pingpong,
            usesDoublesPlayerInputs: true
        )
        XCTAssertEqual(pingPong.pingPongRules.maxSets, 7)
        XCTAssertEqual(pingPong.pingPongRules.pointsToWinSet, 9)
        XCTAssertEqual(pingPong.pingPongRules.decidingSetSideSwitchPoint, 4)
        XCTAssertFalse(pingPong.pingPongRules.autoChangeSides)

        for (target, cap) in [(11, 15), (15, 21), (21, 30)] {
            var badmintonDraft = SportsSetupDraft()
            badmintonDraft.selectedMaxSets = 3
            badmintonDraft.selectedPointsPerSet = target
            badmintonDraft.isSingles = false
            let badminton = badmintonDraft.makeResult(
                gameType: .badminton,
                usesDoublesPlayerInputs: true
            )
            XCTAssertEqual(badminton.badmintonRules.pointsToWinSet, target)
            XCTAssertEqual(badminton.badmintonRules.pointCap, cap)
            XCTAssertEqual(
                badminton.badmintonRules.decidingSetSideSwitchPoint,
                RallyRuleSet.decidingSetSideSwitchPoint(
                    for: .badmintonDoubles,
                    pointsPerSet: target
                )
            )
        }

        var tennisDraft = SportsSetupDraft()
        tennisDraft.selectedMaxSets = 5
        tennisDraft.tennisGamesPerSet = 4
        tennisDraft.regularTieBreakPoints = 10
        tennisDraft.tennisDeuceMode = "no_ad"
        tennisDraft.isSingles = false
        let tennis = tennisDraft.makeResult(gameType: .tennis, usesDoublesPlayerInputs: true)
        XCTAssertEqual(tennis.tennisRules.maxSets, 5)
        XCTAssertEqual(tennis.tennisRules.gamesPerSet, 4)
        XCTAssertEqual(tennis.tennisRules.tieBreakPoints, 10)
        XCTAssertTrue(tennis.tennisRules.usesNoAdScoring)
        XCTAssertEqual(tennis.tennisRules.familyProfile, .tennis)

        var softDraft = SportsSetupDraft()
        softDraft.softTennisMatchGames = 9
        XCTAssertEqual(
            softDraft.makeResult(gameType: .softTennis, usesDoublesPlayerInputs: true)
                .softTennisRules.familyProfile,
            .softTennis
        )
        var padelDraft = SportsSetupDraft()
        padelDraft.padelDeuceMode = .goldenPoint
        let padel = padelDraft.makeResult(gameType: .padel, usesDoublesPlayerInputs: true)
        XCTAssertEqual(padel.padelRules.familyProfile, .padel)
        XCTAssertEqual(padel.padelRules.padelDeuceMode, .goldenPoint)
    }

    func testAndroid31PickleballTargetCapAndRallyScoringReachTheEngineUnchanged() {
        var draft = SportsSetupDraft()
        draft.selectedMaxSets = 3
        draft.isSingles = false
        draft.pickleballTargetScore = 21
        draft.pickleballScoreCap = 15
        draft.pickleballUseRallyScoring = true
        let twentyOne = draft.makeResult(gameType: .pickleball, usesDoublesPlayerInputs: true)
        XCTAssertEqual(twentyOne.targetScore, 21)
        XCTAssertNil(twentyOne.scoreCap, "Android 3.1 only projects a cap for target 11")
        XCTAssertEqual(twentyOne.pickleballRules.pointsToWinSet, 21)
        XCTAssertNil(twentyOne.pickleballRules.pointCap)
        XCTAssertTrue(twentyOne.pickleballRules.useRallyScoring)
        XCTAssertEqual(twentyOne.pickleballRules.nextSetServerModel, .alternateFromOpening)
        XCTAssertEqual(twentyOne.pickleballRules.sportProfile, .pickleball)

        draft.pickleballTargetScore = 11
        draft.pickleballScoreCap = 15
        let eleven = draft.makeResult(gameType: .pickleball, usesDoublesPlayerInputs: true)
        XCTAssertEqual(eleven.pickleballRules.pointsToWinSet, 11)
        XCTAssertEqual(eleven.pickleballRules.pointCap, 15)

        var custom = SportsSetupResult(team1Name: "A", team2Name: "B")
        custom.targetScore = 99
        custom.maxSets = nil
        custom.isSingles = true
        XCTAssertEqual(custom.pickleballRules.pointsToWinSet, 99)
        XCTAssertEqual(custom.pickleballRules.maxSets, 1)
        XCTAssertEqual(custom.pickleballRules.nextSetServerModel, .opening)
    }

    func testPingPongFivePointSwitchIsOptionalAndOnlyAppliesToTwentyOne() throws {
        var draft = SportsSetupDraft()
        draft.applyRules(gameType: .pingpong, setup: nil, initialPointsPerSet: 21)
        XCTAssertFalse(draft.pingPongServeEveryFive)
        let legacy = SportsSetupResult(team1Name: "A", team2Name: "B")
        let oldData = try JSONEncoder().encode(legacy)
        XCTAssertNil(try JSONDecoder().decode(SportsSetupResult.self, from: oldData).pingPongServeEveryFive)
        draft.pingPongServeEveryFive = true
        let saved = draft.makeResult(gameType: .pingpong, usesDoublesPlayerInputs: false)
        let decoded = try JSONDecoder().decode(SportsSetupResult.self, from: JSONEncoder().encode(saved))
        XCTAssertNil(decoded.pingPongRules.sideSwitchEveryTotalPoints)
        XCTAssertTrue(decoded.pingPongRules.usesFivePointService)
        var restored = SportsSetupDraft()
        restored.applyRules(gameType: .pingpong, setup: decoded)
        XCTAssertTrue(restored.pingPongServeEveryFive)
        restored.selectedPointsPerSet = 11
        let short = restored.makeResult(gameType: .pingpong, usesDoublesPlayerInputs: false)
        XCTAssertNil(short.pingPongServeEveryFive)
        XCTAssertNil(short.pingPongRules.sideSwitchEveryTotalPoints)
    }

    func testInitializationRestoresTennisConfiguration() {
        let setup = SportsSetupResult(
            team1Name: "A",
            team2Name: "B",
            maxSets: 1,
            matchCompletionMode: .playAll,
            tieBreakPoints: 10,
            gamesPerSet: 4,
            setScoringMode: "tiebreak_only",
            autoChangeSides: false,
            isSingles: false,
            tennisDeuceMode: "no_ad",
            servingSide: MatchSide.right.rawValue
        )
        var draft = SportsSetupDraft()

        draft.initialize(
            gameType: .tennis,
            initialSetup: setup,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )

        XCTAssertFalse(draft.isSingles)
        XCTAssertEqual(draft.tennisSetScoringMode, "tiebreak_only")
        XCTAssertEqual(draft.matchTieBreakPoints, 10)
        XCTAssertEqual(draft.tennisGamesPerSet, 4)
        XCTAssertEqual(draft.tennisDeuceMode, "no_ad")
        XCTAssertEqual(draft.servingSide, .right)
        XCTAssertFalse(draft.autoChangeSides)
    }

    func testModeSwitchUsesDefaultDoublesMembersAndSportSeparator() {
        var draft = SportsSetupDraft()
        let singles = DefaultParticipantNames.resolve(for: .foosball)
        draft.team1Name = singles.left
        draft.team2Name = singles.right

        draft.applyDefaultsWhenSwitchingToDoubles(
            gameType: .foosball,
            configuredLeftName: singles.left,
            configuredRightName: singles.right
        )

        let members = DefaultParticipantNames.doublesMembers
        XCTAssertEqual(draft.team1Player1Name, members[0])
        XCTAssertEqual(draft.team1Player2Name, members[1])
        XCTAssertEqual(draft.team2Player1Name, members[2])
        XCTAssertEqual(draft.team2Player2Name, members[3])
        XCTAssertEqual(draft.team1Name, "\(members[0])/\(members[1])")
        XCTAssertEqual(draft.team2Name, "\(members[2])/\(members[3])")
    }

    func testValidationCoversCompletionPointsAndFoosballCap() {
        var draft = SportsSetupDraft()
        draft.matchCompletionMode = .bestOf
        draft.selectedMaxSets = 4
        XCTAssertFalse(draft.hasValidMatchCompletionSets)

        draft.matchCompletionMode = .playAll
        XCTAssertTrue(draft.hasValidMatchCompletionSets)

        draft.selectedPointsPerSet = 0
        XCTAssertFalse(draft.hasValidPointsPerSet(for: .pingpong))
        draft.selectedPointsPerSet = 11
        XCTAssertTrue(draft.hasValidPointsPerSet(for: .pingpong))

        draft.foosballWinByTwo = true
        draft.foosballScoreCap = 10
        draft.selectedPointsPerSet = 11
        XCTAssertFalse(draft.hasValidFoosballScoreCap(for: .foosball))
        draft.foosballScoreCap = 15
        XCTAssertTrue(draft.hasValidFoosballScoreCap(for: .foosball))
    }

    /// 对齐安卓 SetupInputCorrection：越界输入在开赛时被夹到合法区间，
    /// 而不是红字报错阻断「开始」。
    func testSetupInputCorrectionClampsInsteadOfBlockingStart() {
        // 通用区间：空 / 非数字 / 0 回落到 fallback，0 不被当作最小值 1。
        XCTAssertEqual(SetupInputCorrection.numberInRange(nil, 1...99, fallback: 3), 3)
        XCTAssertEqual(SetupInputCorrection.numberInRange("", 1...99, fallback: 3), 3)
        XCTAssertEqual(SetupInputCorrection.numberInRange("0", 1...99, fallback: 3), 3)
        XCTAssertEqual(SetupInputCorrection.numberInRange("abc", 1...99, fallback: 3), 3)
        XCTAssertEqual(SetupInputCorrection.numberInRange("150", 1...99, fallback: 3), 99)
        XCTAssertEqual(SetupInputCorrection.numberInRange("7", 1...99, fallback: 3), 7)

        // 局数：经典模式向上取奇数，99 已是上限时保持 99。
        XCTAssertEqual(SetupInputCorrection.sets("4", oddOnly: true, fallback: 3), 5)
        XCTAssertEqual(SetupInputCorrection.sets("4", oddOnly: false, fallback: 3), 4)
        XCTAssertEqual(SetupInputCorrection.sets("99", oddOnly: true, fallback: 3), 99)
        XCTAssertEqual(SetupInputCorrection.sets(nil, oddOnly: true, fallback: 3), 3)

        // 每局分数与封顶分：上限随项目变化，封顶分不低于每局分数。
        XCTAssertEqual(SetupInputCorrection.pointsPerSet("1500", max: 999, fallback: 21), 999)
        XCTAssertEqual(SetupInputCorrection.pointsPerSet("0", max: 99, fallback: 5), 5)
        XCTAssertNil(SetupInputCorrection.scoreCap("10", pointsPerSet: 11, enabled: false))
        XCTAssertEqual(SetupInputCorrection.scoreCap("10", pointsPerSet: 11, enabled: true), 11)
        XCTAssertEqual(SetupInputCorrection.scoreCap(nil, pointsPerSet: 11, enabled: true), 11)
        XCTAssertEqual(SetupInputCorrection.scoreCap("99", pointsPerSet: 11, enabled: true), 99)
    }

    /// 偶数局在开赛时被纠正为奇数，并能识别出「需要提示一次」的场景。
    func testOddSetCorrectionReportsCorrectedValue() {
        var draft = SportsSetupDraft()
        draft.matchCompletionMode = .bestOf
        draft.selectedMaxSets = 4
        XCTAssertEqual(draft.correctedMaxSets(for: .badminton), 5)
        XCTAssertEqual(draft.oddSetsCorrectionApplied(for: .badminton)?.corrected, 5)

        draft.selectedMaxSets = 3
        XCTAssertEqual(draft.correctedMaxSets(for: .badminton), 3)
        XCTAssertNil(draft.oddSetsCorrectionApplied(for: .badminton))

        // 打满模式没有奇数约束，偶数保持原值。
        draft.matchCompletionMode = .playAll
        draft.selectedMaxSets = 4
        XCTAssertEqual(draft.correctedMaxSets(for: .badminton), 4)
        XCTAssertNil(draft.oddSetsCorrectionApplied(for: .badminton))

        // 网球抢七制只用 1 盘，不读局数，不纠正也不提示。
        var tiebreak = SportsSetupDraft()
        tiebreak.matchCompletionMode = .bestOf
        tiebreak.tennisSetScoringMode = "tiebreak_only"
        tiebreak.selectedMaxSets = 4
        XCTAssertFalse(tiebreak.requiresOddSets(for: .tennis))
        XCTAssertNil(tiebreak.oddSetsCorrectionApplied(for: .tennis))
    }

    func testResultMappingPreservesRallyAndEightBallRules() {
        var rally = SportsSetupDraft()
        rally.team1Name = "A"
        rally.team2Name = "B"
        rally.selectedMaxSets = 7
        rally.selectedPointsPerSet = 15
        rally.matchCompletionMode = .playAll
        rally.autoChangeSides = false
        rally.servingSide = .right
        rally.voiceAnnouncement = true

        let pingpong = rally.makeResult(gameType: .pingpong, usesDoublesPlayerInputs: false)
        XCTAssertEqual(pingpong.maxSets, 7)
        XCTAssertEqual(pingpong.pointsPerSet, 15)
        XCTAssertEqual(pingpong.matchCompletionMode, .playAll)
        XCTAssertEqual(pingpong.autoChangeSides, false)
        XCTAssertEqual(pingpong.servingSide, MatchSide.right.rawValue)
        XCTAssertEqual(pingpong.voiceAnnouncement, true)

        var eightBall = rally
        eightBall.selectedMaxSets = 5
        eightBall.eightBallHandicapMode = "team2"
        eightBall.eightBallHandicapRacks = 8
        let result = eightBall.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: false)
        XCTAssertEqual(result.maxSets, 5)
        XCTAssertEqual(result.eightBallHandicapRacks, 4)
        XCTAssertEqual(result.eightBallHandicapBeneficiary, "team2")
    }

    func testMatchTimeDraftUsesProjectPreferenceAndExplicitSetupWins() throws {
        let suiteName = "SportsSetupDraftTests.MatchTime.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = PreferencesManager(defaults: defaults)
        preferences.setScoreboardMatchTimeVisible(true, for: .pingpong)
        preferences.setScoreboardMatchTimeVisible(true, for: .badminton)

        var preferred = SportsSetupDraft()
        preferred.initialize(
            gameType: .pingpong,
            initialSetup: nil,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil,
            preferences: preferences
        )
        XCTAssertTrue(preferred.showMatchTime)

        var explicitOff = SportsSetupDraft()
        explicitOff.initialize(
            gameType: .pingpong,
            initialSetup: SportsSetupResult(
                team1Name: "A",
                team2Name: "B",
                isSingles: true,
                showMatchTime: false
            ),
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil,
            preferences: preferences
        )
        XCTAssertFalse(explicitOff.showMatchTime)

        var unsupported = SportsSetupDraft()
        unsupported.initialize(
            gameType: .badminton,
            initialSetup: nil,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil,
            preferences: preferences
        )
        XCTAssertFalse(unsupported.showMatchTime)
    }

    func testMatchTimeResultIsLimitedToSupportedSportsAndModes() {
        var draft = SportsSetupDraft()
        draft.showMatchTime = true
        draft.isSingles = true

        XCTAssertEqual(
            draft.makeResult(gameType: .pingpong, usesDoublesPlayerInputs: false).showMatchTime,
            true
        )
        XCTAssertEqual(
            draft.makeResult(gameType: .volleyball, usesDoublesPlayerInputs: false).showMatchTime,
            true
        )

        draft.isSingles = false
        XCTAssertNil(
            draft.makeResult(gameType: .pingpong, usesDoublesPlayerInputs: true).showMatchTime
        )
        XCTAssertNil(
            draft.makeResult(gameType: .tennis, usesDoublesPlayerInputs: true).showMatchTime
        )
    }

    func testMatchTimePreferencesStayIndependentAndDedicatedClocksAreExcluded() throws {
        let suiteName = "SportsSetupDraftTests.MatchTimeIsolation.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = PreferencesManager(defaults: defaults)

        preferences.setScoreboardMatchTimeVisible(true, for: .volleyball)
        preferences.setScoreboardMatchTimeVisible(false, for: .beachVolleyball)
        preferences.setScoreboardMatchTimeVisible(true, for: .airVolleyball)
        preferences.setScoreboardMatchTimeVisible(true, for: .guandan)
        preferences.setScoreboardMatchTimeVisible(false, for: .shengji)
        preferences.setScoreboardMatchTimeVisible(true, for: .simpleScore)

        XCTAssertTrue(preferences.scoreboardMatchTimeVisible(for: .volleyball))
        XCTAssertFalse(preferences.scoreboardMatchTimeVisible(for: .beachVolleyball))
        XCTAssertTrue(preferences.scoreboardMatchTimeVisible(for: .airVolleyball))
        XCTAssertTrue(preferences.scoreboardMatchTimeVisible(for: .guandan))
        XCTAssertFalse(preferences.scoreboardMatchTimeVisible(for: .shengji))
        XCTAssertTrue(preferences.scoreboardMatchTimeVisible(for: .simpleScore))

        XCTAssertFalse(ScoreboardMatchTimePolicy.supportsGenericClock(
            for: .pingpong,
            setup: SportsSetupResult(team1Name: "A", team2Name: "B", isSingles: false),
            exactScoreCoreGameType: .pingpongDoubles
        ))
        XCTAssertFalse(ScoreboardMatchTimePolicy.supportsGenericClock(for: .basketball, setup: nil))
        XCTAssertFalse(ScoreboardMatchTimePolicy.supportsGenericClock(for: .football, setup: nil))
    }

    func testInMatchClockToggleDoesNotPersistAndFormatsElapsedTime() throws {
        let suiteName = "SportsSetupDraftTests.MatchClockSession.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = PreferencesManager(defaults: defaults)
        preferences.setScoreboardMatchTimeVisible(true, for: .simpleScore)
        let setup = SportsSetupResult(team1Name: "A", team2Name: "B")
        let session = ScoreboardMatchClockSession(
            isVisible: ScoreboardMatchTimePolicy.initialVisibility(
                for: .simpleScore,
                setup: setup,
                preferences: preferences
            ),
            startedAt: Date(timeIntervalSince1970: 100)
        )

        XCTAssertTrue(session.isVisible)
        session.isVisible = false
        XCTAssertTrue(preferences.scoreboardMatchTimeVisible(for: .simpleScore))
        XCTAssertEqual(session.elapsed(at: Date(timeIntervalSince1970: 161)), 61)
        XCTAssertEqual(ScoreboardMatchClockSession.formatElapsed(61), "01:01")
        XCTAssertEqual(ScoreboardMatchClockSession.formatElapsed(3_661), "1:01:01")
    }

    func testNineBallClassicFamilyUsesLegacyCumulativeScoring() throws {
        XCTAssertEqual(NineBallSetupFamily.classic.ruleVersion, 1)
        XCTAssertEqual(NineBallSetupFamily.classic.ruleFamily, .folk)
        XCTAssertEqual(NineBallSetupFamily.classic.preset().goldenNine, 8)
        XCTAssertEqual(NineBallSetupFamily.classic.pointFields, [.bigGold, .smallGold, .goldenNine, .normalWin, .ballInHand, .foul])
        XCTAssertEqual(NineBallSetupFamily.family(forRuleVersion: 1, ruleFamily: .folk), .classic)
        XCTAssertEqual(NineBallSetupFamily.family(forRuleVersion: 3, ruleFamily: .tournament), .tournament)
        XCTAssertEqual(NineBallSetupFamily.family(forRuleVersion: nil, ruleFamily: .folk), .folk)

        let setup = SportsSetupResult(team1Name: "甲", team2Name: "乙", nineBallGoldenNine: 8,
            nineBallBallInHand: 2, nineBallRuleVersion: 1, playerCount: 3, playerNames: ["甲", "乙", "丙"])
        let decoded = try JSONDecoder().decode(SportsSetupResult.self, from: JSONEncoder().encode(setup))
        XCTAssertEqual(decoded.nineBallRuleVersion, 1)
        guard case let .nineBall(names, points) = decoded.billiardsConfiguration(for: .nineBall) else { return XCTFail() }
        XCTAssertEqual(names.count, 3)
        XCTAssertEqual(points.ruleFamily, .folk)
        XCTAssertEqual(points.goldenNine, 8)
        XCTAssertEqual(points.ballInHand, 2)
    }

    func testNineBallClassicRecordRestartKeepsLegacyRuleVersion() {
        let record = ScoreboardRecord(id: UUID().uuidString, gameType: .nineBall, startTime: Date(),
            team1Name: "甲", team2Name: "乙", team1FinalScore: 20, team2FinalScore: 12, totalScoreChanges: 6,
            extraData: ["nineBallRuleVersion": AnyCodable(1), "nineBallRuleFamily": AnyCodable("folk"),
                "nineBallGoldenNine": AnyCodable(8), "nineBallBallInHand": AnyCodable(2)])
        let restart = ScoreboardRecordConfiguration.setup(from: record)
        XCTAssertEqual(restart.nineBallRuleVersion, 1)
        XCTAssertEqual(restart.nineBallGoldenNine, 8)
        XCTAssertEqual(restart.nineBallBallInHand, 2)
        XCTAssertEqual(restart.nineBallRuleFamily, "folk")
    }

    func testHistoricalNineBallWithoutVersionRestartsAsClassic() {
        let record = ScoreboardRecord(id: UUID().uuidString, gameType: .nineBall, startTime: Date(),
            team1Name: "甲", team2Name: "乙", team1FinalScore: 20, team2FinalScore: 12, totalScoreChanges: 6)
        XCTAssertEqual(ScoreboardRecordConfiguration.setup(from: record).nineBallRuleVersion, 1)
    }

    func testNineBallCasualPresetRespectsSelectedPointScheme() {
        let preset = NineBallSetupFamily.folk.preset(scheme: .classic)
        XCTAssertEqual(preset.pointScheme, .classic)
        XCTAssertEqual(preset.effectiveFolkBreakRule, .winner)
        XCTAssertEqual(preset.bigGold, 7)
        XCTAssertEqual(preset.goldenNine, 3)
        XCTAssertEqual(preset.handoffDoubleEnabled, false)
        XCTAssertEqual(NineBallSetupFamily.folk.preset().handoffDoubleEnabled, false)
    }

    func testNineBallHandoffDoubleDefaultsOffAndPreservesExplicitEnabled() throws {
        XCTAssertEqual(NineBallSetupFamily.folk.preset().handoffDoubleEnabled, false)
        let explicit = SportsSetupResult(
            team1Name: "甲",
            team2Name: "乙",
            nineBallRuleFamily: "folk",
            nineBallHandoffEnabled: true,
            nineBallHandoffDoubleEnabled: true,
            nineBallRuleVersion: 3
        )
        let decoded = try JSONDecoder().decode(SportsSetupResult.self, from: JSONEncoder().encode(explicit))
        guard case let .nineBall(_, config) = decoded.billiardsConfiguration(for: .nineBall) else {
            return XCTFail("Expected nine-ball configuration")
        }
        XCTAssertEqual(config.handoffDoubleEnabled, true)

        let legacyRecord = ScoreboardRecord(
            id: UUID().uuidString,
            gameType: .nineBall,
            startTime: Date(),
            team1Name: "甲",
            team2Name: "乙",
            team1FinalScore: 10,
            team2FinalScore: -10,
            totalScoreChanges: 2,
            extraData: [
                "nineBallRuleVersion": AnyCodable(3),
                "nineBallHandoffDoubleEnabled": AnyCodable(true)
            ]
        )
        XCTAssertEqual(ScoreboardRecordConfiguration.setup(from: legacyRecord).nineBallHandoffDoubleEnabled, true)
    }

    func testNineBallPenaltyAmountAllowsZeroOnlyInShotMode() {
        XCTAssertEqual(NineBallPenaltyAmountPolicy.floor(shot: false), 1)
        XCTAssertEqual(NineBallPenaltyAmountPolicy.floor(shot: true), 0)
        XCTAssertEqual(NineBallPenaltyAmountPolicy.amount("0", shot: false), 1)
        XCTAssertEqual(NineBallPenaltyAmountPolicy.amount("0", shot: true), 0)
        XCTAssertEqual(NineBallPenaltyAmountPolicy.amount("100", shot: false), 99)
        XCTAssertEqual(NineBallPenaltyAmountPolicy.amount("100", shot: true), 99)
        XCTAssertEqual(NineBallPenaltyAmountPolicy.amount("", shot: false), 1)
        XCTAssertEqual(NineBallPenaltyAmountPolicy.amount("", shot: true), 0)
    }

    func testThreePoolSetupRoundTripKeepsModeNamesAndRules() throws {
        var draft = SportsSetupDraft()
        draft.initialize(
            gameType: .eightBall,
            initialSetup: nil,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )
        draft.team1Name = "甲"
        draft.team2Name = "乙"
        draft.team3Name = "丙"
        draft.billiardsMode = "rotation"
        draft.billiardsRotationWinnerStays = false
        draft.billiardsRotationEntrantBreaks = true
        let rotationSetup = draft.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: false)
        XCTAssertEqual(rotationSetup.billiardsMode, "rotation")
        XCTAssertEqual(rotationSetup.team3Name, "丙")
        XCTAssertEqual(rotationSetup.threePoolNames, ["甲", "乙", "丙"])
        XCTAssertEqual(rotationSetup.threePoolRotationRules, BilliardsRotationRules(winnerStays: false, entrantBreaks: true))

        var restored = SportsSetupDraft()
        restored.initialize(
            gameType: .eightBall,
            initialSetup: rotationSetup,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )
        XCTAssertEqual(restored.billiardsMode, "rotation")
        XCTAssertEqual(restored.team3Name, "丙")
        XCTAssertFalse(restored.billiardsRotationWinnerStays)
        XCTAssertTrue(restored.billiardsRotationEntrantBreaks)

        draft.billiardsMode = "three"
        draft.threeEightFive = false
        draft.threeEightPlayForSecond = true
        draft.threeEightFirstPoints = 3
        draft.threeEightRunOutPoints = 7
        let threeSetup = draft.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: false)
        XCTAssertEqual(threeSetup.billiardsMode, "three")
        let rules = threeSetup.threePoolThreeEightRules
        XCTAssertFalse(rules.five)
        XCTAssertTrue(rules.playForSecond)
        XCTAssertEqual(rules.firstPoints, 3)
        XCTAssertEqual(rules.runOutPoints, 7)
        XCTAssertEqual(rules.nextRunOutPoints, 3)
    }

    func testThreePoolSharedLocalizationFormatsNamesAndCounts() {
        let result = threePoolLocalizedFormat(
            "test_three_pool_missing_format", "%1$s / %2$d", arguments: ["Player one", 5]
        )
        XCTAssertEqual(result, "Player one / 5")
    }

    func testThreePoolRackEndTitleIncludesCompletedRackNumber() {
        for number in [1, 2, 12] {
            let title = threePoolRackEndTitle(number)
            XCTAssertTrue(title.contains(String(number)), title)
            XCTAssertFalse(title.contains("%"), title)
        }
    }

    func testThreePoolModeDefaultsAndResolvedNamesMatchTheStartedGame() {
        var draft = SportsSetupDraft()
        draft.initialize(
            gameType: .eightBall,
            initialSetup: nil,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )
        draft.setBilliardsMode("three")
        let defaults = DefaultParticipantNames.threePoolPlayerNames
        XCTAssertEqual(draft.resolvedThreePoolNames, defaults)
        draft.team1Name = " "
        draft.team2Name = defaults[0]
        XCTAssertEqual(Set(draft.resolvedThreePoolNames).count, 2)
        XCTAssertEqual(draft.resolvedThreePoolNames, draft.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: false).threePoolNames)

        draft.team2Name = " Custom "
        draft.setBilliardsMode("rotation")
        XCTAssertEqual(draft.resolvedThreePoolNames, [defaults[0], "Custom", defaults[2]])
        XCTAssertEqual(draft.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: false).threePoolNames, draft.resolvedThreePoolNames)
    }

    func testThreePoolRecordRestoresThreeParticipantsAndRules() throws {
        let rules = ThreeEightRules(five: true, randomGroups: true, playForSecond: true, firstPoints: 3)
        let players: [[String: Any]] = [
            ["name": "甲", "finalScore": 3],
            ["name": "乙", "finalScore": 0],
            ["name": "丙", "finalScore": 1]
        ]
        let record = ScoreboardRecord(
            id: UUID().uuidString,
            gameType: .eightBall,
            startTime: Date(),
            team1Name: "甲",
            team2Name: "乙",
            team1FinalScore: 3,
            team2FinalScore: 0,
            totalScoreChanges: 3,
            extraData: [
                "billiardsMode": AnyCodable("three"),
                "playerCount": AnyCodable(3),
                "players": AnyCodable(players),
                "threeEight": ThreePoolRulesCodec.anyCodable(rules)!,
                "threePoolActions": AnyCodable([])
            ]
        )
        let roundTrip = try JSONDecoder().decode(ScoreboardRecord.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(roundTrip.displayParticipants.map(\.name), ["甲", "乙", "丙"])
        XCTAssertEqual(roundTrip.displayParticipants.map(\.score), [3, 0, 1])
        XCTAssertEqual(roundTrip.finalScoreLine(), "3 : 0 : 1")

        let setup = ScoreboardRecordConfiguration.setup(from: roundTrip)
        XCTAssertEqual(setup.billiardsMode, "three")
        XCTAssertEqual(setup.team3Name, "丙")
        XCTAssertEqual(setup.threePoolThreeEightRules, rules)

        let seats = PersonalRecordAdapter.seatDescriptors(roundTrip)
        XCTAssertEqual(seats.map(\.name), ["甲", "乙", "丙"])
        XCTAssertEqual(seats.map(\.id), ["player:0", "player:1", "player:2"])
    }

    func testThreePoolDraftProgressIgnoresSuitChoiceAndHandoffOnly() throws {
        let rules = ThreeEightRules(five: false, randomGroups: false)
        let base = ThreeEightMatch(id: "draft", start: 0, names: ["A", "B", "C"], rules: rules)
        let handoff = try base.shoot(kind: .transfer, seat: 1, now: 1)
        XCTAssertFalse(ThreePoolDraftPolicy.hasProgress(mode: .three, rotation: nil, three: handoff))
        XCTAssertFalse(ThreePoolDraftPolicy.hasProgress(mode: .three, rotation: nil, three: base))
        XCTAssertFalse(ThreePoolDraftPolicy.hasProgress(mode: .rotation, rotation: RotationMatch(id: "r", start: 0, names: ["A", "B", "C"]), three: nil))
        let played = try handoff.shoot(kind: .pot, group: 0, now: 2)
        XCTAssertTrue(ThreePoolDraftPolicy.hasProgress(mode: .three, rotation: nil, three: played))
        XCTAssertTrue(ThreePoolDraftPolicy.hasProgress(mode: .rotation, rotation: RotationMatch(id: "r", start: 0, names: ["A", "B", "C"]).win(seat: 0, now: 1), three: nil))
    }
}
