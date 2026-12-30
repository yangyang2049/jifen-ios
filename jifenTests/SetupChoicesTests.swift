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
    func testEveryMahjongSetupVariableHasANativeValue() throws {
        let path = try XCTUnwrap(Bundle.main.url(forResource: "mahjong-room", withExtension: "html"))
        let bundle = try String(contentsOf: path, encoding: .utf8)
        let stylesheet = try XCTUnwrap(bundle.components(separatedBy: "</style>").first)
        let pattern = try NSRegularExpression(pattern: #"var\((--setup-[a-z-]+)\)"#)
        let names = Set(pattern.matches(in: stylesheet, range: NSRange(stylesheet.startIndex..., in: stylesheet))
            .map { (stylesheet as NSString).substring(with: $0.range(at: 1)) })
        let native = MahjongSetupTheme.styleSheet
        for name in names {
            XCTAssertTrue(native.contains(name + ":"), "Missing native setup token: \(name)")
        }
        XCTAssertTrue(names.contains("--setup-secondary"))
        XCTAssertTrue(names.contains("--setup-on-accent"))
        XCTAssertEqual(native.components(separatedBy: "--setup-surface:").count, 3)
    }

    func testMahjongLocalizedRoomsKeepFourSeatsAndSwitchStyles() async throws {
        for (locale, title, solid) in [("zh-Hans", "普通麻将", "纯色"), ("zh-Hant", "普通麻將", "純色"), ("en", "Standard Mahjong", "Solid")] {
            let file = try XCTUnwrap(Bundle.main.url(forResource: MahjongEntry.roomResource(for: locale), withExtension: "html"))
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            config.userContentController.addUserScript(MahjongSetupTheme.script)
            let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 375, height: 667), configuration: config)
            view.loadFileURL(try XCTUnwrap(URL(string: file.absoluteString + "#local")), allowingReadAccessTo: file)
            for _ in 0..<100 {
                if !view.isLoading, (try? await view.evaluateJavaScript("!!document.querySelector('.mj-setup.solo')") as? Bool) == true { break }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            let result = try await view.evaluateJavaScript("""
                (() => {
                    const heading = document.querySelector('h1').textContent
                    const count = document.querySelectorAll('.mj-setup input[inputmode=text]').length
                    document.querySelector('[data-action=style]').click()
                    const seats = () => Array.from(document.querySelectorAll('.sample > div'))
                    const colors = () => new Set(seats().map(x => x.style.background)).size
                    const before = [heading, count, seats().length, colors()]
                    const button = document.querySelectorAll('.modes button')[1]
                    button.click()
                    return [...before, button.textContent, seats().length, colors()].map(String)
                })()
                """)
            XCTAssertEqual(result as? [String], [title, "4", "4", "4", solid, "4", "1"], locale)
        }
    }

    func testMahjongSetupUsesNativeTypographyAndButtonContrast() async throws {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addUserScript(MahjongSetupTheme.script)
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 375, height: 667), configuration: config)
        let file = try XCTUnwrap(Bundle.main.url(forResource: "mahjong-room", withExtension: "html"))
        let url = try XCTUnwrap(URL(string: file.absoluteString + "#local"))
        view.loadFileURL(url, allowingReadAccessTo: file)
        for _ in 0..<100 {
            if !view.isLoading, (try? await view.evaluateJavaScript("!!document.querySelector('.mj-setup.solo')") as? Bool) == true { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        let result = try await view.evaluateJavaScript("""
            (() => {
              const root = document.querySelector('.mj-setup.solo')
              const css = query => getComputedStyle(root.querySelector(query))
              const label = css('.caption')
              const summaries = Array.from(root.querySelectorAll('.summary'), x => getComputedStyle(x))
              const players = Array.from(root.querySelectorAll('.field input[inputmode=text]'))
              return [players.map(x => x.closest('.field').querySelector('span').textContent).join(''),
                      players.map(x => x.value).join(' '),
                      label.fontSize, label.fontWeight, ...summaries.map(s => s.fontWeight),
                      String(summaries.every(s => s.color === label.color)),
                      ...Array.from(root.querySelectorAll('.row:has(button.summary)'), row => getComputedStyle(row).borderTopWidth),
                      String(label.color !== css('h1').color), css('.foot .primary').color,
                      css('.foot .primary').fontWeight, css('.foot .primary').minHeight,
                      String(root.scrollWidth <= root.clientWidth)]
            })()
            """)
        XCTAssertEqual(result as? [String], [
            "东南西北", "东家 南家 西家 北家",
            "\(Int(SetupDialogFieldMetrics.labelSize))px", "400", "400", "400", "true", "0px", "0px", "true",
            "rgb(255, 255, 255)", "600", "\(Int(SetupDialogActionMetrics.height))px", "true"
        ])
    }
}
