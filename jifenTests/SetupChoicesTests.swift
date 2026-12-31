import XCTest
import WebKit
import ScoreCore
@testable import jifen

@MainActor
final class SetupChoicesTests: XCTestCase {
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
        var draft = SportsSetupDraft()
        draft.applyRules(gameType: .eightBall, setup: memory.read())
        XCTAssertTrue(draft.raceTrackBalls)
        for enabled in [false, true, true, true, true] {
            draft.raceTrackBalls = enabled
            let result = draft.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: false)
            XCTAssertEqual(result.poolDoubles?.trackBalls == true, enabled)
            memory.save(result)
            draft.applyRules(gameType: .eightBall, setup: memory.read())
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
