import XCTest

/// Focused UI coverage for the iOS structure / team-chain / archery remediation.
final class RemodelFocusUITests: XCTestCase {
    private let remodeledScoreboards: [(id: String, label: String)] = [
        ("pingpong", "乒乓球"),
        ("tennis", "网球"),
        ("basketball", "篮球"),
        ("archery", "射箭"),
        ("doudizhu", "斗地主"),
        ("guandan", "掼蛋"),
    ]

    private let remodeledRecordProjects = [
        "pingpong", "tennis", "basketball", "archery_dual", "doudizhu", "guandan"
    ]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testRemodeledScoreboardsOpenAndShowBackControl() {
        for item in remodeledScoreboards {
            let app = launchChineseApp()
            defer {
                XCUIDevice.shared.orientation = .portrait
                app.terminate()
            }

            XCTAssertTrue(selectTab("计分", in: app), "Missing Score tab for \(item.id)")
            XCTAssertTrue(openCatalogCard(item.id, label: item.label, in: app), "Missing catalog \(item.id)")
            tapStart(in: app)

            XCUIDevice.shared.orientation = .landscapeLeft
            let back = app.descendants(matching: .any)["scoreboard_back_button"]
            XCTAssertTrue(
                back.waitForExistence(timeout: 10),
                "Remodeled scoreboard missing back control: \(item.id)"
            )

            // Open menu once — confirms shared MenuDialog / Cards relocation still wires.
            if let menu = firstHittable(among: ["scoreboard_menu_button", "menu_button"], in: app) {
                menu.tap()
                RunLoop.current.run(until: Date().addingTimeInterval(0.4))
            }

            attachScreenshot("remodel_board_\(item.id)")
        }
    }

    func testTennisScoreboardScoresAndUndoes() {
        let app = launchChineseApp()
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }

        XCTAssertTrue(selectTab("计分", in: app))
        XCTAssertTrue(openCatalogCard("tennis", label: "网球", in: app))
        let watchGuideClose = app.buttons["linked_score_watch_start_guide_close"]
        if watchGuideClose.waitForExistence(timeout: 1.5) {
            XCTAssertTrue(watchGuideClose.isHittable, "Watch start guide close is not tappable")
            watchGuideClose.tap()
        }
        XCTAssertTrue(app.buttons["sports_setup_start"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.descendants(matching: .any)["setup_participant_avatar"].exists)
        XCTAssertTrue(startTennisSetup(in: app), "Tennis setup did not dismiss into the scoreboard")
        XCUIDevice.shared.orientation = .landscapeLeft
        let back = app.descendants(matching: .any)["scoreboard_back_button"]
        XCTAssertTrue(back.waitForExistence(timeout: 10))

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.50)).tap()
        let pointScore = app.staticTexts["15"].firstMatch
        XCTAssertTrue(pointScore.waitForExistence(timeout: 5))

        let menu = app.descendants(matching: .any)["scoreboard_menu_button"]
        XCTAssertTrue(menu.waitForExistence(timeout: 3))
        let edit = app.buttons["tennis_scoreboard_edit_button"]
        XCTAssertFalse(edit.exists)
        let dialog = app.descendants(matching: .any)["scoreboard_menu_dialog"]
        XCTAssertFalse(dialog.exists)
        menu.tap()
        XCTAssertTrue(dialog.waitForExistence(timeout: 3))
        let undo = app.descendants(matching: .any)["scoreboard_menu_action_undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["scoreboard_menu_action_edit"].exists)
        undo.tap()
        app.descendants(matching: .any)["scoreboard_menu_close_button"].tap()
        XCTAssertTrue(dialog.waitForNonExistence(timeout: 3))
        XCTAssertFalse(edit.exists)
        let clearedScore = expectation(
            for: NSPredicate(format: "exists == false"),
            evaluatedWith: pointScore
        )
        wait(for: [clearedScore], timeout: 5)
    }

    func testRemodeledRecordFixturesOpen() {
        defer { clearRecordFixtures() }
        for project in remodeledRecordProjects {
            let app = XCUIApplication()
            app.launchArguments += [
                "-AppleLanguages", UITestLocale.languageValue(UITestLocale.zhHans),
                "-AppleLocale", UITestLocale.zhHans.locale,
                "-UITestSkipLegalConsent",
                "-UITestSkipScoreboardUsageHints",
                "-UITestRecordFixtures", "-UITestRecordDetail", project
            ]
            app.launch()
            defer { app.terminate() }

            XCTAssertTrue(
                app.buttons["再来一场"].waitForExistence(timeout: 8),
                "Record detail missing replay for remodeled project \(project)"
            )
            attachScreenshot("remodel_record_\(project)")
        }
    }

    func testRecordDetailIsSecondaryPageAndHidesTabBar() {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", UITestLocale.languageValue(UITestLocale.zhHans),
            "-AppleLocale", UITestLocale.zhHans.locale,
            "-UITestSkipLegalConsent", "-UITestSkipScoreboardUsageHints", "-UITestRecordFixtures"
        ]
        app.launch()
        defer {
            app.terminate()
            clearRecordFixtures()
        }

        XCTAssertTrue(selectTab("记录", in: app))
        let record = app.buttons["record_row_pingpong"].firstMatch
        XCTAssertTrue(record.waitForExistence(timeout: 8))
        record.tap()

        XCTAssertTrue(app.buttons["再来一场"].waitForExistence(timeout: 8))
        let tabBar = app.tabBars.firstMatch
        let tabBarHidden = expectation(
            for: NSPredicate(format: "exists == false"),
            evaluatedWith: tabBar
        )
        wait(for: [tabBarHidden], timeout: 3)
    }

    func testMeTabSettingsSurviveFolderMove() {
        let app = launchChineseApp(language: "en", locale: "en_US")
        defer { app.terminate() }

        XCTAssertTrue(selectTab("Me", in: app))
        XCTAssertTrue(app.staticTexts["Scoreboard Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Appearance"].exists)
        XCTAssertTrue(app.staticTexts["FAQ"].exists)
        XCTAssertTrue(app.staticTexts["About Us"].exists)
        attachScreenshot("remodel_me_root")
    }

    func testPingPongDoublesStillMapsFourPlayers() {
        let app = launchChineseApp()
        defer { app.terminate() }

        XCTAssertTrue(selectTab("计分", in: app))
        XCTAssertTrue(openCatalogCard("pingpong", label: "乒乓球", in: app))

        let modeControl = app.segmentedControls["singles_doubles_picker"]
        XCTAssertTrue(modeControl.waitForExistence(timeout: 5))
        let doublesOption = app.buttons["doubles_option"]
        if doublesOption.exists {
            doublesOption.tap()
        } else {
            modeControl.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap()
        }
        XCTAssertEqual(modeControl.value as? String, "双打")
        app.buttons["sports_setup_start"].tap()
        let confirm = app.buttons["badminton_opening_confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 6))
        confirm.tap()
        XCTAssertTrue(app.buttons["scoreboard_menu_button"].waitForExistence(timeout: 8))

        for name in ["红A", "红B", "蓝A", "蓝B"] {
            let player = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", name))
                .firstMatch
            XCTAssertTrue(player.waitForExistence(timeout: 8), "Missing doubles player after team-chain remap: \(name)")
        }
        attachScreenshot("remodel_pingpong_doubles")
    }

    func testConservativeArchitectureScoreboardsScoreUndoAndExit() {
        let scoreboards = [
            (id: "simpleScore", label: "简单计分", leftName: "红方", rightName: "蓝方"),
            (id: "billiards", label: "普通台球", leftName: "选手A", rightName: "选手B"),
            (id: "football", label: "足球", leftName: "主队", rightName: "客队")
        ]
        defer { clearRecordFixtures() }

        for item in scoreboards {
            XCUIDevice.shared.orientation = .portrait
            let app = launchChineseApp()
            defer {
                XCUIDevice.shared.orientation = .portrait
                app.terminate()
            }

            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 12))
            XCTAssertTrue(selectTab("计分", in: app), "Missing Score tab for \(item.id)")
            XCTAssertTrue(openCatalogCard(item.id, label: item.label, in: app), "Missing catalog \(item.id)")
            if item.id == "simpleScore" {
                let custom = app.switches["multi_score_custom_adjust_toggle"]
                XCTAssertTrue(custom.waitForExistence(timeout: 5))
                if custom.value as? String == "1" { custom.tap() }
                XCTAssertEqual(custom.value as? String, "0")
            }
            tapStart(in: app)

            XCUIDevice.shared.orientation = .landscapeLeft
            let back = app.descendants(matching: .any)["scoreboard_back_button"]
            XCTAssertTrue(back.waitForExistence(timeout: 10), "Scoreboard did not open: \(item.id)")
            XCTAssertTrue(app.staticTexts[item.leftName].waitForExistence(timeout: 4))
            XCTAssertTrue(app.staticTexts[item.rightName].waitForExistence(timeout: 4))

            let leftPanel = app.descendants(matching: .any)
                .matching(identifier: "scoreboard_left_panel")
                .firstMatch
            XCTAssertTrue(leftPanel.waitForExistence(timeout: 3), "Missing score panel: \(item.id)")
            if item.id == "football" {
                let kickoff = app.buttons["football_timer_toggle"].firstMatch
                XCTAssertTrue(kickoff.waitForExistence(timeout: 5))
                kickoff.tap()
                XCTAssertTrue(app.staticTexts["开球开表"].waitForNonExistence(timeout: 3))
            }
            leftPanel.tap()
            if item.id == "football" {
                let confirm = app.buttons["football_event_confirm"]
                XCTAssertTrue(confirm.wait(for: \.isHittable, toEqual: true, timeout: 5))
                confirm.tap()
                XCTAssertTrue(confirm.waitForNonExistence(timeout: 4))
            }

            let menu = app.descendants(matching: .any)["scoreboard_menu_button"]
            XCTAssertTrue(menu.waitForExistence(timeout: 3), "Missing menu button: \(item.id)")
            XCTAssertTrue(menu.wait(for: \.isHittable, toEqual: true, timeout: 4))
            menu.tap()
            XCTAssertTrue(app.descendants(matching: .any)["scoreboard_menu_dialog"].firstMatch.waitForExistence(timeout: 4))
            let undo = app.descendants(matching: .any)["scoreboard_menu_action_undo"]
            XCTAssertTrue(undo.waitForExistence(timeout: 3), "Missing undo action: \(item.id)")
            undo.tap()

            let closeMenu = app.descendants(matching: .any)["scoreboard_menu_close_button"]
            XCTAssertTrue(closeMenu.waitForExistence(timeout: 3), "Missing menu close button: \(item.id)")
            closeMenu.tap()
            XCTAssertTrue(back.waitForExistence(timeout: 3))
            back.doubleTap()
            let dismissed = expectation(
                for: NSPredicate(format: "exists == false"),
                evaluatedWith: back
            )
            wait(for: [dismissed], timeout: 5)
        }
    }

    func testMahjongCatalogAndPanels() {
        let app = launchChineseApp()
        XCTAssertTrue(selectTab("计分", in: app))
        for mode in ["sichuan", "normal"] {
            let card = app.descendants(matching: .any)["scoreboard_catalog_mahjong_" + mode].firstMatch
            for _ in 0..<9 {
                if card.exists && card.isHittable { break }
                app.swipeUp()
            }
            XCTAssertTrue(card.waitForExistence(timeout: 3))
            XCTAssertFalse(app.descendants(matching: .any)["scoreboard_catalog_mahjong_room"].firstMatch.exists)
            card.tap()
            func tap(_ id: String) {
                let button = app.buttons[id].firstMatch
                XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 5), id)
                button.tap()
            }
            let primary = app.buttons["mahjong_setup_confirm"]
            XCTAssertTrue(primary.waitForExistence(timeout: 7))
            let base = mode == "normal" ? "1" : "2"
            let baseChoice = app.buttons["mahjong_setup_base_" + base]
            XCTAssertTrue(baseChoice.isSelected)
            let modes = app.segmentedControls["mahjong_setup_mode_picker"]
            modes.buttons.element(boundBy: 1).tap()
            XCTAssertEqual(primary.label, "创建房间")
            XCTAssertTrue(baseChoice.isSelected)
            tap("mahjong_setup_toggle_join")
            XCTAssertTrue(app.textFields["mahjong_room_code_input"].waitForExistence(timeout: 3))
            XCTAssertTrue(app.buttons["mahjong_room_scan_button"].exists)
            modes.buttons.element(boundBy: 0).tap()
            XCTAssertEqual(primary.label, "开始")
            attachScreenshot("Mahjong-" + mode)
            XCTAssertFalse(app.buttons["继续单机记分"].exists)
            tap("mahjong_setup_confirm")
            tap("mahjong_quick_self_0")
            tap("mahjong_sheet_submit")
            tap("scoreboard_menu_button")
            tap("scoreboard_menu_action_ledger")
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "自摸")).firstMatch.waitForExistence(timeout: 4))
            tap("mahjong_sheet_submit")
            tap("scoreboard_menu_button")
            tap("scoreboard_menu_action_undo")
            tap("scoreboard_menu_button")
            XCTAssertFalse(app.buttons["scoreboard_menu_action_undo"].isEnabled)
            // Undo emptied the ledger. Verify a new hand can be recorded before saving.
            tap("scoreboard_menu_close_button")
            tap("mahjong_quick_self_0")
            tap("mahjong_sheet_submit")
            tap("scoreboard_menu_button")
            XCTAssertTrue(app.buttons["scoreboard_menu_action_undo"].isEnabled)
            tap("scoreboard_menu_action_finish")
            tap("scoreboard_match_end_save")
            XCTAssertTrue(app.buttons["game_over_action_records"].waitForExistence(timeout: 5))
            tap("game_over_action_exit")
            XCTAssertTrue(app.buttons["scoreboard_menu_button"].waitForNonExistence(timeout: 5))
        }
    }

    // MARK: - Helpers

    private func launchChineseApp(language: String = UITestLocale.zhHans.language, locale: String = UITestLocale.zhHans.locale) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(\(language))",
            "-AppleLocale", locale,
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints"
        ]
        if app.state != .notRunning {
            app.terminate()
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 5))
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 12))
        return app
    }

    private func selectTab(_ name: String, in app: XCUIApplication) -> Bool {
        let tab = app.tabBars.buttons[name]
        if tab.waitForExistence(timeout: 4) {
            tab.tap()
            return true
        }

        // iPad can expose SwiftUI's tab presentation as ordinary buttons
        // instead of an XCUI tab-bar container.
        let regularButton = app.buttons[name].firstMatch
        guard regularButton.waitForExistence(timeout: 4) else { return false }
        regularButton.tap()
        return true
    }

    private func openCatalogCard(_ id: String, label: String, in app: XCUIApplication) -> Bool {
        let identifier = "scoreboard_catalog_\(id)"
        for _ in 0..<10 {
            let card = app.descendants(matching: .any)[identifier]
            if card.exists {
                if !card.isHittable { app.swipeUp() }
                card.tap()
                if ["pingpong", "tennis"].contains(id) {
                    let picker = app.segmentedControls["singles_doubles_picker"]
                    guard picker.waitForExistence(timeout: 5) else { return false }
                    if id == "pingpong" { XCTAssertFalse(app.switches["setup_announce_server_toggle"].exists) }
                    picker.buttons.element(boundBy: 0).tap()
                    return picker.value as? String == "单打" && app.buttons["sports_setup_start"].isHittable
                }
                return app.buttons["开始"].waitForExistence(timeout: 5)
                    || app.buttons["Start"].waitForExistence(timeout: 1)
                    || app.buttons["确认"].waitForExistence(timeout: 1)
            }
            let byLabel = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
            if byLabel.exists {
                byLabel.tap()
                return app.buttons["开始"].waitForExistence(timeout: 5)
            }
            app.swipeUp()
        }
        return false
    }

    private func tapStart(in app: XCUIApplication) {
        for label in ["开始", "Start", "确认"] {
            let button = app.buttons[label]
            if button.waitForExistence(timeout: 2), button.isHittable {
                button.tap()
                return
            }
        }
    }

    private func startTennisSetup(in app: XCUIApplication) -> Bool {
        let start = app.buttons["sports_setup_start"]
        guard start.waitForExistence(timeout: 6) else {
            XCTFail("Tennis setup missing sports_setup_start; buttons=\(app.buttons.allElementsBoundByIndex.map(\.label))")
            return false
        }
        let reachable = expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: start)
        guard XCTWaiter.wait(for: [reachable], timeout: 5) == .completed else {
            XCTFail("sports_setup_start is not hittable; frame=\(start.frame)")
            return false
        }
        start.tap()
        let dismissed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: start)
        guard XCTWaiter.wait(for: [dismissed], timeout: 4) == .completed else {
            XCTFail("Tennis setup did not start; start frame=\(start.frame)")
            return false
        }
        return true
    }

    private func firstHittable(among ids: [String], in app: XCUIApplication) -> XCUIElement? {
        for id in ids {
            let el = app.descendants(matching: .any)[id]
            if el.waitForExistence(timeout: 1), el.isHittable { return el }
        }
        return nil
    }

    private func clearRecordFixtures() {
        let cleanup = XCUIApplication()
        cleanup.launchArguments += [
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints",
            "-UITestClearRecordFixtures"
        ]
        cleanup.launch()
        cleanup.terminate()
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
