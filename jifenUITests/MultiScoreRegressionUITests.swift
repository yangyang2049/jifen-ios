import XCTest

/// 多人计分核心交互回归（首触、翻页、双击退出）。
/// 属于默认 `jifen` scheme 的全量 UI 测试（`ui_full`），不再作为独立发布门禁脚本运行。
final class MultiScoreRegressionUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        app?.terminate()
        XCUIDevice.shared.orientation = .portrait
        app = nil
    }

    func testMultiScoreFirstTouch() {
        openMultiScoreboard()
        let score = multiScore(0)
        let center = score.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        assertMultiScore("0", at: 0)

        score.tap()
        assertMultiScore("1", at: 0)
        center.press(forDuration: 0.05, thenDragTo: center.withOffset(CGVector(dx: 0, dy: -85)))
        assertMultiScore("2", at: 0)
        center.press(forDuration: 0.05, thenDragTo: center.withOffset(CGVector(dx: 0, dy: 85)))
        assertMultiScore("1", at: 0)
        assertMultiScore("0", at: 1)

        XCTAssertTrue(openScoreboardMenu())
        XCTAssertFalse(app.buttons["scoreboard_menu_action_roster"].exists)
        let close = app.descendants(matching: .any)["scoreboard_menu_close_button"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 3) && close.isHittable)
        close.tap()
        assertMultiScore("1", at: 0)
        score.tap()
        assertMultiScore("2", at: 0)
    }

    func testMultiScorePaging() {
        openMultiScoreboard(paged: true)
        let next = app.buttons["multi_score_next_page"].firstMatch
        let previous = app.buttons["multi_score_previous_page"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 8) && next.isHittable)

        XCTAssertTrue(openScoreboardMenu())
        XCTAssertTrue(app.buttons["scoreboard_menu_action_roster"].waitForExistence(timeout: 3))
        app.buttons["scoreboard_menu_close_button"].firstMatch.tap()

        let firstPage = (0..<50).prefix { multiScore($0).isHittable }
        guard let bottomPlayer = firstPage.last, bottomPlayer > 0, bottomPlayer < 49 else {
            XCTFail("Expected a full first page and at least one subsequent page")
            return
        }
        let nextPlayer = bottomPlayer + 1
        multiScore(bottomPlayer).tap()
        assertMultiScore("1", at: bottomPlayer)
        assertMultiScore("0", at: 0)

        next.tap()
        assertMultiScore("0", at: nextPlayer)
        multiScore(nextPlayer).tap()
        assertMultiScore("1", at: nextPlayer)
        previous.tap()
        assertMultiScore("1", at: bottomPlayer)
        assertMultiScore("0", at: 0)
        next.tap()
        assertMultiScore("1", at: nextPlayer)
    }

    func testMultiScoreDoubleExit() {
        openMultiScoreboard()
        let surface = app.windows.firstMatch
        for (startX, endX) in [(0.004, 0.4), (0.996, 0.6)] {
            let start = surface.coordinate(withNormalizedOffset: CGVector(dx: startX, dy: 0.52))
            let end = surface.coordinate(withNormalizedOffset: CGVector(dx: endX, dy: 0.52))
            start.press(forDuration: 0.05, thenDragTo: end)
            assertMultiScore("0", at: 0)
        }

        let back = app.buttons["scoreboard_back_button"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 4) && back.isHittable)
        back.tap()
        XCTAssertTrue(multiScore(0).exists, "A single back must keep the scoreboard open")
        RunLoop.current.run(until: Date().addingTimeInterval(2.25))
        back.doubleTap()
        let scoreCatalog = app.descendants(matching: .any)["scoreboard_catalog_multiScoreboard"].firstMatch
        // Rotation can leave the last LazyVGrid row below the fold on an SE.
        // Verify the actual destination before moving the catalog to expose that row.
        let catalogCard = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "scoreboard_catalog_")).firstMatch
        XCTAssertTrue(catalogCard.waitForExistence(timeout: 8), "Confirmation must return to the score catalog")
        XCTAssertFalse(multiScore(0).exists)
        for _ in 0..<4 where !scoreCatalog.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(scoreCatalog.waitForExistence(timeout: 8), "Missing multiplayer catalog entry after exit")
        XCTAssertTrue(scoreCatalog.isHittable)
        XCTAssertFalse(multiScore(0).exists)
        XCTAssertEqual(app.state, .runningForeground)
    }

    private func openMultiScoreboard(paged: Bool = false) {
        XCTAssertTrue(openMultiScoreSetup())
        let four = app.buttons["setup_multi_count_4"].firstMatch
        XCTAssertTrue(four.waitForExistence(timeout: 5) && four.isHittable)
        four.tap()
        let custom = app.switches["multi_score_custom_adjust_toggle"]
        XCTAssertTrue(custom.waitForExistence(timeout: 5))
        if custom.value as? String == "1" { custom.tap() }
        XCTAssertEqual(custom.value as? String, "0")
        if paged {
            app.buttons["setup_multi_count_custom"].firstMatch.tap()
            let fifty = app.buttons["setup_multi_quick_count_50"].firstMatch
            XCTAssertTrue(fifty.waitForExistence(timeout: 4) && fifty.isHittable)
            fifty.tap()
        }
        XCTAssertTrue(tapStart())
        XCTAssertTrue(multiScore(0).waitForExistence(timeout: 8))
    }

    private func openMultiScoreSetup() -> Bool {
        relaunch(extraArguments: [
            "-multi_scoreboard_use_landscape_layout", "NO",
            "-scoreboard_double_tap_subtract", "NO",
        ])
        XCTAssertTrue(selectScoreTab())
        let card = app.descendants(matching: .any)["scoreboard_catalog_multiScoreboard"].firstMatch
        for _ in 0..<10 where !(card.exists && card.isHittable) {
            app.swipeUp()
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        if !(card.exists && card.isHittable) {
            for _ in 0..<10 where !(card.exists && card.isHittable) {
                app.swipeDown()
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
        }
        if card.waitForExistence(timeout: 3), card.isHittable {
            card.tap()
        } else {
            let byLabel = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "多人计分")).firstMatch
            guard byLabel.waitForExistence(timeout: 3), byLabel.isHittable else { return false }
            byLabel.tap()
        }
        let watchGuideClose = app.buttons["linked_score_watch_start_guide_close"]
        if watchGuideClose.waitForExistence(timeout: 0.8), watchGuideClose.isHittable {
            watchGuideClose.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return app.buttons["sports_setup_start"].waitForExistence(timeout: 4)
            || app.buttons["开始"].waitForExistence(timeout: 1)
            || app.buttons["Start"].waitForExistence(timeout: 1)
    }

    private func relaunch(extraArguments: [String]) {
        if app != nil {
            app.terminate()
            _ = app.wait(for: .notRunning, timeout: 8)
        }
        app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", UITestLocale.languageValue(UITestLocale.zhHans),
            "-AppleLocale", UITestLocale.zhHans.locale,
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints",
            "-UITestScreenshotMode", "1",
        ] + extraArguments
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 12), "App failed to reach foreground")
    }

    private func selectScoreTab() -> Bool {
        for button in [app.tabBars.buttons["计分"], app.tabBars.buttons["Score"], app.descendants(matching: .any)["main_tab_2"].firstMatch] {
            if button.waitForExistence(timeout: 3), button.isHittable {
                button.tap()
                return true
            }
        }
        return false
    }

    private func openScoreboardMenu() -> Bool {
        let acknowledge = app.buttons["知道了"].firstMatch
        if acknowledge.exists, acknowledge.isHittable { acknowledge.tap() }
        let dialog = app.descendants(matching: .any)["scoreboard_menu_dialog"]
        if dialog.exists { return true }

        let menu = app.descendants(matching: .any)["scoreboard_menu_button"]
        if !menu.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.98)).tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        if menu.waitForExistence(timeout: 2), menu.isHittable {
            menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.94)).tap()
        }
        if !dialog.waitForExistence(timeout: 1) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.94)).tap()
        }
        return dialog.waitForExistence(timeout: 3)
    }

    private func tapStart() -> Bool {
        let guideDismiss = app.buttons["linked_score_watch_start_guide_close"]
        if guideDismiss.waitForExistence(timeout: 0.8), guideDismiss.isHittable {
            guideDismiss.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        for button in [app.buttons["sports_setup_start"].firstMatch, app.buttons["开始"].firstMatch, app.buttons["Start"].firstMatch] {
            if button.waitForExistence(timeout: 1.2), button.isHittable {
                button.tap()
                return true
            }
        }
        return false
    }

    private func multiScore(_ index: Int) -> XCUIElement {
        app.staticTexts["multi_score_value_\(index)"].firstMatch
    }

    private func assertMultiScore(_ value: String, at index: Int, file: StaticString = #filePath, line: UInt = #line) {
        let score = multiScore(index)
        XCTAssertTrue(score.waitForExistence(timeout: 4), "Missing player \(index + 1)", file: file, line: line)
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", value), object: score)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 4), .completed,
                       "Player \(index + 1) should score \(value), got \(score.label)", file: file, line: line)
    }
}
