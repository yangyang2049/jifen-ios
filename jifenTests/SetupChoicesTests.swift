import XCTest
import ScoreCore
@testable import jifen

@MainActor
final class SetupChoicesTests: XCTestCase {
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
