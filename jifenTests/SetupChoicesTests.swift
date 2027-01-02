import XCTest
import WebKit
import ScoreCore
@testable import jifen

@MainActor
final class SetupChoicesTests: XCTestCase {
    func testFreshPingPongRemembersFivePointServiceFor21PointsAndPreservesOtherPreferences() throws {
        let suite = "pingpong-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let memory = SetupChoices(.pingpong, defaults: defaults)
        for singles in [true, false] {
            for everyFive in [true, false] {
                var setup = SportsSetupResult(team1Name: "A", team2Name: "B")
                setup.isSingles = singles
                setup.pointsPerSet = 21
                setup.maxSets = 7
                setup.matchCompletionMode = .playAll
                setup.autoChangeSides = false
                setup.servingSide = MatchSide.right.rawValue
                setup.voiceAnnouncement = true
                setup.pingPongServeEveryFive = everyFive
                memory.save(setup)

                // Saving local memory must not mutate the current match payload.
                XCTAssertEqual(setup.pingPongServeEveryFive, everyFive)
                XCTAssertEqual(setup.pingPongRules.usesFivePointService, everyFive)

                let mode = singles ? "singles" : "doubles"
                let remembered = try XCTUnwrap(memory.read(mode))
                XCTAssertEqual(remembered.isSingles, singles)
                XCTAssertEqual(remembered.pointsPerSet, 21)
                XCTAssertEqual(remembered.maxSets, 7)
                XCTAssertEqual(remembered.matchCompletionMode, .playAll)
                XCTAssertEqual(remembered.autoChangeSides, false)
                XCTAssertEqual(remembered.servingSide, MatchSide.right.rawValue)
                XCTAssertEqual(remembered.voiceAnnouncement, true)
                XCTAssertEqual(remembered.pingPongServeEveryFive, everyFive)
                XCTAssertEqual(remembered.pingPongRules.usesFivePointService, everyFive)
                XCTAssertEqual(
                    pingPongServeInterval(
                        remembered.pingPongRules.pointsToWinSet,
                        everyFive: remembered.pingPongRules.usesFivePointService
                    ),
                    everyFive ? 5 : 2
                )

                // New match setup draft restores the remembered 5-serve toggle for 21 points.
                var draft = SportsSetupDraft()
                draft.isSingles = singles
                draft.applyRules(gameType: .pingpong, setup: remembered)
                XCTAssertEqual(draft.pingPongServeEveryFive, everyFive)
                XCTAssertEqual(draft.selectedPointsPerSet, 21)
                XCTAssertEqual(draft.selectedMaxSets, 7)
                XCTAssertEqual(draft.matchCompletionMode, .playAll)
                XCTAssertFalse(draft.autoChangeSides)
                XCTAssertEqual(draft.servingSide, .right)
                XCTAssertTrue(draft.voiceAnnouncement)

                let freshResult = draft.makeResult(gameType: .pingpong, usesDoublesPlayerInputs: !singles)
                XCTAssertEqual(freshResult.pointsPerSet, 21)
                XCTAssertEqual(freshResult.pingPongServeEveryFive, everyFive)
                XCTAssertEqual(freshResult.pingPongRules.usesFivePointService, everyFive)

                // Explicit setup (replay / initialSetup) bypasses local memory (memory holds everyFive).
                // Use 21-point explicit payload with opposite toggle to verify it is not overwritten.
                var explicit = setup
                explicit.pingPongServeEveryFive = !everyFive
                XCTAssertNil(SetupChoices.memoryChoice(initialSetup: explicit, memory: memory, mode: mode))
                XCTAssertEqual(SetupChoices.memoryChoice(initialSetup: nil, memory: memory, mode: mode)?.pointsPerSet, 21)
                XCTAssertEqual(SetupChoices.memoryChoice(initialSetup: nil, memory: memory, mode: mode)?.pingPongServeEveryFive, everyFive)
                draft.applyRules(gameType: .pingpong, setup: explicit)
                XCTAssertEqual(draft.pingPongServeEveryFive, !everyFive)
                let explicitResult = draft.makeResult(gameType: .pingpong, usesDoublesPlayerInputs: !singles)
                XCTAssertEqual(explicitResult.pingPongServeEveryFive, !everyFive)
                XCTAssertEqual(explicitResult.pingPongRules.usesFivePointService, !everyFive)
            }
        }
    }

    func testPingPongLegacyDirtyStoredChoicesAreScrubbedOnlyOutside21Points() throws {
        let suite = "pingpong-dirty-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let memory = SetupChoices(.pingpong, defaults: defaults)
        let baseKey = "setupChoices.v1.local.\(jifen.GameType.pingpong.rawValue)"

        for singles in [true, false] {
            let mode = singles ? "singles" : "doubles"
            for dirtyPoints in [21, 11] {
                var dirty = SportsSetupResult(team1Name: "", team2Name: "")
                dirty.isSingles = singles
                dirty.pointsPerSet = dirtyPoints
                dirty.maxSets = 5
                dirty.matchCompletionMode = .bestOf
                dirty.autoChangeSides = false
                dirty.servingSide = MatchSide.right.rawValue
                dirty.pingPongServeEveryFive = true

                defaults.set(try JSONEncoder().encode(dirty), forKey: baseKey + "." + mode)
                defaults.set(mode, forKey: baseKey)

                let scrubbed = try XCTUnwrap(memory.read(mode))
                XCTAssertEqual(scrubbed.pointsPerSet, dirtyPoints)
                XCTAssertEqual(scrubbed.maxSets, 5)
                XCTAssertEqual(scrubbed.autoChangeSides, false)
                XCTAssertEqual(scrubbed.servingSide, MatchSide.right.rawValue)
                let expectedEveryFive = dirtyPoints == 21
                XCTAssertEqual(scrubbed.pingPongServeEveryFive, expectedEveryFive ? true : nil)
                XCTAssertEqual(scrubbed.pingPongRules.usesFivePointService, expectedEveryFive)
                XCTAssertEqual(
                    pingPongServeInterval(
                        scrubbed.pingPongRules.pointsToWinSet,
                        everyFive: scrubbed.pingPongRules.usesFivePointService
                    ),
                    expectedEveryFive ? 5 : 2
                )

                var draft = SportsSetupDraft()
                draft.isSingles = singles
                draft.applyRules(gameType: .pingpong, setup: scrubbed)
                XCTAssertEqual(draft.selectedPointsPerSet, dirtyPoints)
                XCTAssertEqual(draft.pingPongServeEveryFive, expectedEveryFive)
            }
        }
    }

    func testPingPongSamePagePointSwitchPreservesToggleAndResumeRules() throws {
        // Temporary point-preset switch on the same setup page (21 -> 11 -> 21) preserves the toggle.
        var draft = SportsSetupDraft()
        draft.applyRules(gameType: .pingpong, setup: nil)
        draft.selectedPointsPerSet = 21
        draft.pingPongServeEveryFive = true

        draft.selectedPointsPerSet = 11
        XCTAssertTrue(draft.pingPongServeEveryFive)
        let elevenResult = draft.makeResult(gameType: .pingpong, usesDoublesPlayerInputs: false)
        XCTAssertEqual(elevenResult.pointsPerSet, 11)
        XCTAssertNil(elevenResult.pingPongServeEveryFive)
        XCTAssertFalse(elevenResult.pingPongRules.usesFivePointService)

        draft.selectedPointsPerSet = 21
        XCTAssertTrue(draft.pingPongServeEveryFive)
        let twentyOneResult = draft.makeResult(gameType: .pingpong, usesDoublesPlayerInputs: false)
        XCTAssertEqual(twentyOneResult.pointsPerSet, 21)
        XCTAssertEqual(twentyOneResult.pingPongServeEveryFive, true)
        XCTAssertTrue(twentyOneResult.pingPongRules.usesFivePointService)

        // Resumed match preserves explicit 5-serve and 2-serve; missing rule defaults to 2.
        var explicitFive = RallyRuleSet.pingPong(maxSets: 5)
        explicitFive.pointsToWinSet = 21
        explicitFive.pingPongServeEveryFive = true
        let decodedFive = try JSONDecoder().decode(RallyRuleSet.self, from: try JSONEncoder().encode(explicitFive))
        XCTAssertEqual(decodedFive.pingPongServeEveryFive, true)
        XCTAssertTrue(decodedFive.usesFivePointService)
        XCTAssertEqual(pingPongServeInterval(decodedFive.pointsToWinSet, everyFive: decodedFive.usesFivePointService), 5)

        var explicitTwo = RallyRuleSet.pingPong(maxSets: 5)
        explicitTwo.pointsToWinSet = 21
        explicitTwo.pingPongServeEveryFive = false
        let decodedTwo = try JSONDecoder().decode(RallyRuleSet.self, from: try JSONEncoder().encode(explicitTwo))
        XCTAssertEqual(decodedTwo.pingPongServeEveryFive, false)
        XCTAssertFalse(decodedTwo.usesFivePointService)
        XCTAssertEqual(pingPongServeInterval(decodedTwo.pointsToWinSet, everyFive: decodedTwo.usesFivePointService), 2)

        let missingRuleJSON = """
        {
          "maxSets": 5,
          "pointsToWinSet": 21,
          "winByTwo": true,
          "autoChangeSides": true,
          "servingModel": "pingPongTwoServes"
        }
        """
        let decodedMissing = try JSONDecoder().decode(RallyRuleSet.self, from: Data(missingRuleJSON.utf8))
        XCTAssertNil(decodedMissing.pingPongServeEveryFive)
        XCTAssertFalse(decodedMissing.usesFivePointService)
        XCTAssertEqual(pingPongServeInterval(decodedMissing.pointsToWinSet, everyFive: decodedMissing.usesFivePointService), 2)

        // At 20-20 deuce, serve alternates every 1 point for both 2-serve and 5-serve rules.
        XCTAssertEqual(pingPongServiceTurns(left: 20, right: 20, target: 21, everyFive: false), 20)
        XCTAssertEqual(pingPongServiceTurns(left: 21, right: 20, target: 21, everyFive: false), 21)
        XCTAssertEqual(pingPongServiceTurns(left: 21, right: 21, target: 21, everyFive: false), 22)
        XCTAssertEqual(pingPongServiceTurns(left: 22, right: 21, target: 21, everyFive: false), 23)

        XCTAssertEqual(pingPongServiceTurns(left: 19, right: 20, target: 21, everyFive: true), 7)
        XCTAssertEqual(pingPongServiceTurns(left: 20, right: 20, target: 21, everyFive: true), 8)
        XCTAssertEqual(pingPongServiceTurns(left: 21, right: 20, target: 21, everyFive: true), 9)
        XCTAssertEqual(pingPongServiceTurns(left: 21, right: 21, target: 21, everyFive: true), 10)
        XCTAssertEqual(pingPongServiceTurns(left: 22, right: 21, target: 21, everyFive: true), 11)
    }

    func testFreshSnookerDefaultsToFifteenButReplayKeepsReds() throws {
        let suite = "snooker-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let memory = SetupChoices(.snooker, defaults: defaults)
        var setup = SportsSetupResult(team1Name: "A", team2Name: "B")
        setup.maxSets = 3
        setup.snookerInitialReds = 10
        memory.save(setup)
        XCTAssertNil(memory.read()?.snookerInitialReds)
        defaults.set(try JSONEncoder().encode(setup), forKey: "setupChoices.v1.local.\(jifen.GameType.snooker.rawValue).main")
        var draft = SportsSetupDraft()
        draft.applyRules(gameType: .snooker, setup: memory.read("main"))
        XCTAssertEqual(draft.snookerInitialReds, 15)
        XCTAssertEqual(draft.selectedMaxSets, 3)
        draft.applyRules(gameType: .snooker, setup: setup)
        XCTAssertEqual(draft.snookerInitialReds, 10)
    }

    func testModesRetainRulesWithoutRosterOrWatchSession() throws {
        let suite = "choices-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for game: jifen.GameType in [.tennis, .pingpong, .badminton, .pickleball, .softTennis, .foosball] {
            let memory = SetupChoices(game, defaults: defaults)
            var result = SportsSetupResult(team1Name: "private", team2Name: "private")
            result.team1Player1Name = "private"
            result.playerNames = ["private"]
            result.matchTitle = "private"
            result.linkedWatchSessionId = UUID()
            result.isSingles = true
            result.maxSets = 3
            memory.save(result)
            result.isSingles = false
            result.autoChangeSides = false
            result.targetScore = 23
            result.maxSets = 7
            memory.save(result)
            let saved = try XCTUnwrap(memory.read())
            XCTAssertFalse(String(decoding: try JSONEncoder().encode(saved), as: UTF8.self).contains("private"))
            XCTAssertNil(saved.linkedWatchSessionId)
            XCTAssertEqual(saved.isSingles, false)
            XCTAssertEqual(saved.maxSets, 7)
            XCTAssertEqual(saved.autoChangeSides, false)
            XCTAssertEqual(memory.read("singles")?.maxSets, 3)
            XCTAssertNil(SetupChoices(game, scope: "group", defaults: defaults).read())
            var draft = SportsSetupDraft()
            draft.applyRules(gameType: game, setup: saved)
            if game == .pickleball {
                XCTAssertEqual(draft.pickleballTargetScore, 23)
                XCTAssertEqual(draft.customPickleballTargetText, "23")
            }
        }
    }

    func testExplicitSetupWinsOverMemoryAndOpeningCourtIsNotRemembered() throws {
        let suite = "choices-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let memory = SetupChoices(.badminton, defaults: defaults)
        var saved = SportsSetupResult(team1Name: "a", team2Name: "b")
        saved.isSingles = false
        saved.maxSets = 3
        saved.autoChangeSides = false
        saved.startOnWatch = true
        saved.doublesOpeningCourt = BadmintonOpeningCourt(redSwapped: true, blueSwapped: false, endsSwapped: true)
        memory.save(saved)

        let remembered = try XCTUnwrap(memory.read())
        XCTAssertEqual(remembered.maxSets, 3)
        XCTAssertNil(remembered.startOnWatch)
        XCTAssertNil(remembered.doublesOpeningCourt)

        var preset = SportsSetupResult(team1Name: "preset-a", team2Name: "preset-b")
        preset.maxSets = 5
        preset.autoChangeSides = true
        XCTAssertNil(SetupChoices.memoryChoice(initialSetup: preset, memory: memory))
        XCTAssertNil(SetupChoices.memoryChoice(initialSetup: preset, memory: memory, mode: "doubles"))
        XCTAssertEqual(SetupChoices.memoryChoice(initialSetup: nil, memory: memory)?.maxSets, 3)
        XCTAssertEqual(SetupChoices.memoryChoice(initialSetup: nil, memory: memory, mode: "doubles")?.maxSets, 3)
        XCTAssertNil(SetupChoices.memoryChoice(initialSetup: nil, memory: memory, mode: "singles"))
        XCTAssertNil(SetupChoices.memoryChoice(
            initialSetup: nil,
            memory: SetupChoices(.badminton, scope: "group", defaults: defaults)
        ))
    }

    func testEightBallTrackingDefaultsOnAndRemembersScoreOnly() throws {
        let suite = "eight-tracking-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let memory = SetupChoices(.eightBall, defaults: defaults)
        let preferences = PreferencesManager(defaults: defaults)
        var draft = SportsSetupDraft()
        draft.applyRules(gameType: .eightBall, setup: memory.read(), preferences: preferences)
        XCTAssertTrue(draft.raceTrackBalls)
        // With no saved rules, the draft reads the isolated single-player preference.
        for enabled in [false, true] {
            preferences.eightBallRaceTrackBalls = enabled
            draft.applyRules(gameType: .eightBall, setup: nil, preferences: preferences)
            XCTAssertEqual(draft.raceTrackBalls, enabled)
            XCTAssertTrue(draft.pairTrackBalls)
        }
        for enabled in [false, true, true, true, true] {
            draft.raceTrackBalls = enabled
            let result = draft.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: false)
            XCTAssertEqual(result.poolDoubles?.trackBalls == true, enabled)
            memory.save(result)
            draft.applyRules(gameType: .eightBall, setup: memory.read(), preferences: preferences)
            XCTAssertEqual(draft.raceTrackBalls, enabled)
        }
    }

    func testPoolAndCardChoices() throws {
        let suite = "choices-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let memory = SetupChoices(.nineBall, defaults: defaults)
        var result = SportsSetupResult(team1Name: "a", team2Name: "b")
        result.nineBallPointScheme = "1357"
        result.playerCount = 4
        memory.save(result)
        result.nineBallRuleVersion = 1
        result.playerCount = 3
        memory.save(result)
        XCTAssertEqual(memory.read("folk")?.nineBallPointScheme, "1357")
        XCTAssertEqual(memory.read("folk")?.playerCount, 4)
        XCTAssertEqual(memory.read()?.playerCount, 3)
        let cards = SetupChoices(.doudizhu, defaults: defaults)
        XCTAssertNil(cards.read())
        result.playerCount = 4
        cards.save(result)
        XCTAssertEqual(cards.read()?.playerCount, 4)
    }

    func testNineBallShotAccessClearsExhaustedFolkShotAndRestoresWatchEligibilityIndependently() throws {
        let suite = "nine-ball-shot-access-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var folk = NineBallSetupFamily.folk.preset()
        folk.shotBallCount = 9
        folk.folkRules = .disabledDefault

        // 非会员且次数耗尽：清掉无效逐杆，保留其余规则，并在未开指定球时恢复手表联动资格。
        let exhausted = NineBallShotAccess.reconciled(folk, allowsShotTracking: true, isVIP: false, remaining: 0)
        XCTAssertNil(exhausted.shotBallCount)
        XCTAssertEqual(exhausted.folkRules, .disabledDefault)
        XCTAssertTrue(SportsSetupWatchSessionLauncher.nineBallSupportsWatchLink(exhausted))

        // 指定球仍开启时，即使清掉逐杆也不得错误放行手表入口。
        var folkWithRewards = folk
        folkWithRewards.folkRules = NineBallFolkRules(enabled: true, points: [0, 0, 2, 0, 0, 2, 0, 0, 0])
        let exhaustedWithRewards = NineBallShotAccess.reconciled(
            folkWithRewards, allowsShotTracking: true, isVIP: false, remaining: 0
        )
        XCTAssertNil(exhaustedWithRewards.shotBallCount)
        XCTAssertEqual(exhaustedWithRewards.folkRules?.enabled, true)
        XCTAssertFalse(SportsSetupWatchSessionLauncher.nineBallSupportsWatchLink(exhaustedWithRewards))

        // 会员（即便 remaining == 0）与有剩余次数的非会员保留合法 4/6/9 球，非法球数归 nil。
        for size in [4, 6, 9] {
            var candidate = folk
            candidate.shotBallCount = size
            let vipKept = NineBallShotAccess.reconciled(candidate, allowsShotTracking: true, isVIP: true, remaining: 0)
            XCTAssertEqual(vipKept.shotBallCount, size)
            XCTAssertFalse(SportsSetupWatchSessionLauncher.nineBallSupportsWatchLink(vipKept))

            let trialKept = NineBallShotAccess.reconciled(candidate, allowsShotTracking: true, isVIP: false, remaining: 1)
            XCTAssertEqual(trialKept.shotBallCount, size)
        }
        var invalidSize = folk
        invalidSize.shotBallCount = 7
        XCTAssertNil(NineBallShotAccess.reconciled(invalidSize, allowsShotTracking: true, isVIP: true, remaining: 3).shotBallCount)

        // 叠分/小组/房间等不支持逐杆场景，即使会员也清除逐杆且保留规则字段。
        var classic = NineBallSetupFamily.classic.preset()
        classic.shotBallCount = 9
        let reconciledClassic = NineBallShotAccess.reconciled(classic, allowsShotTracking: false, isVIP: true, remaining: 3)
        XCTAssertNil(reconciledClassic.shotBallCount)
        XCTAssertEqual(reconciledClassic.goldenNine, classic.goldenNine)

        // 计费拦截与不重复扣费校验（独立 UserDefaults，不污染本机持久化）。
        defaults.set(1, forKey: "remaining")
        XCTAssertEqual(NineBallShotAccess.resolve(requested: 9, isVIP: false, in: defaults), 9)
        // resolve 仅校验不扣次。
        XCTAssertEqual(NineBallShotAccess.remaining(in: defaults), 1)
        // 非逐杆开赛 commit 不扣次。
        XCTAssertNil(NineBallShotAccess.commit(requested: nil, isVIP: false, in: defaults))
        XCTAssertEqual(NineBallShotAccess.remaining(in: defaults), 1)
        // 合法逐杆开赛仅扣 1 次。
        XCTAssertEqual(NineBallShotAccess.commit(requested: 9, isVIP: false, in: defaults), 9)
        XCTAssertEqual(NineBallShotAccess.remaining(in: defaults), 0)
        // 次数耗尽后 resolve 与 commit 均拦截且不再多扣。
        XCTAssertNil(NineBallShotAccess.resolve(requested: 9, isVIP: false, in: defaults))
        XCTAssertNil(NineBallShotAccess.commit(requested: 9, isVIP: false, in: defaults))
        XCTAssertEqual(NineBallShotAccess.remaining(in: defaults), 0)
        XCTAssertFalse(defaults.bool(forKey: "enabled"))
        // 会员开赛放行且不扣试次。
        XCTAssertEqual(NineBallShotAccess.resolve(requested: 6, isVIP: true, in: defaults), 6)
        XCTAssertEqual(NineBallShotAccess.commit(requested: 6, isVIP: true, in: defaults), 6)
        XCTAssertEqual(NineBallShotAccess.remaining(in: defaults), 0)
    }
}

@MainActor
final class SetupTokenTests: XCTestCase {
    func testMahjongNativeSetupStyleRoundTripsThroughMultiScoreboardStyle() {
        let colorful = MultiScoreboardStyle.fromMahjongColor("")
        XCTAssertEqual(colorful.mode, .colorful)
        XCTAssertEqual(colorful.mahjongColorString, "")

        for color in MultiScoreboardStyle.SolidColor.allCases {
            let parsed = MultiScoreboardStyle.fromMahjongColor("#" + color.hex)
            XCTAssertEqual(parsed.mode, .solid)
            XCTAssertEqual(parsed.solidColor, color)
            XCTAssertEqual(parsed.mahjongColorString, "#" + color.hex)
        }
    }

    func testMahjongNativeSetupDefaultsHaveFourSeatsAndValidRuleset() {
        let normal = createDefaultMahjongSetup(ruleset: .generic, seatNames: MahjongSetupMemory.localizedDefaultSeats())
        XCTAssertEqual(normal.playerCount, 4)
        XCTAssertEqual(normal.playerNames.count, 4)
        XCTAssertEqual(normal.baseScore, 1)

        let sichuan = createDefaultMahjongSetup(ruleset: .sichuanBloodBattle, seatNames: MahjongSetupMemory.localizedDefaultSeats())
        XCTAssertEqual(sichuan.playerCount, 4)
        XCTAssertEqual(sichuan.playerNames.count, 4)
        XCTAssertEqual(sichuan.ruleset, .sichuanBloodBattle)
        XCTAssertEqual(sichuan.cap.mode, .fan)
    }
}
