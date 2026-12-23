import XCTest

/// B 组（iOS37 赛后分享与记录详情）专项 UI 验收：
/// - 记录详情分享入口调起系统分享面板、取消后停留并可再次调起；
/// - 乒乓自然完赛：结算框突出分享、简中「看记录」「分享战绩」，分享取消后结算框仍在，
///   看记录往返后仍在，退出后记录数恰好 +1。
final class RecordShareFlowUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private let shareSheetCloseLabels = ["关闭", "關閉", "Close", "Cancel", "取消"]

    private func shareSheetCloseButton(in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label IN %@", shareSheetCloseLabels)).firstMatch
    }

    private func waitForShareSheet(in app: XCUIApplication, timeout: TimeInterval = 12) -> Bool {
        if shareSheetCloseButton(in: app).waitForExistence(timeout: timeout) { return true }
        return app.otherElements["ActivityListView"].waitForExistence(timeout: 2)
    }

    private func closeShareSheet(in app: XCUIApplication) {
        let close = shareSheetCloseButton(in: app)
        if close.exists && close.isHittable {
            close.tap()
            return
        }
        // iPad/紧凑高度下系统面板可下拉关闭
        app.swipeDown(velocity: .fast)
    }

    private func attach(_ name: String, app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tapCatalogCard(_ identifier: String, tab: String, in app: XCUIApplication) {
        let tabButton = app.tabBars.buttons[tab]
        XCTAssertTrue(tabButton.waitForExistence(timeout: 10), "Missing tab \(tab)")
        tabButton.tap()
        let card = app.descendants(matching: .any)[identifier]
        if !card.waitForExistence(timeout: 3), tabButton.isHittable { tabButton.tap() }
        for _ in 0..<8 where !card.isHittable { app.swipeUp() }
        XCTAssertTrue(card.waitForExistence(timeout: 5), "Missing catalog card \(identifier)")
        XCTAssertTrue(card.isHittable, "Catalog card \(identifier) is not hittable")
        card.tap()
    }

    func testRecordDetailShareCardPresentsSystemSheetAndKeepsPage() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
            "-UITestSkipLegalConsent", "-UITestSkipScoreboardUsageHints",
            "-UITestRecordFixtures", "-UITestRecordDetail", "pingpong"
        ]
        app.launch()
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }

        let share = app.buttons["record_detail_share_button"]
        XCTAssertTrue(share.waitForExistence(timeout: 10), "Record detail share button missing")
        XCTAssertEqual(share.label, "分享")
        attach("record-detail-share-entry", app: app)

        share.tap()
        XCTAssertTrue(waitForShareSheet(in: app), "Share sheet did not present from record detail")
        attach("record-detail-share-sheet", app: app)
        closeShareSheet(in: app)
        XCTAssertTrue(share.waitForExistence(timeout: 6), "Record detail disappeared after cancelling share")

        // 取消后再次点击必须还能调起（无残留 isSharing 锁）
        share.tap()
        XCTAssertTrue(waitForShareSheet(in: app), "Share sheet did not present on the second attempt")
        closeShareSheet(in: app)
        XCTAssertTrue(share.waitForExistence(timeout: 6))
        XCTAssertTrue(share.isHittable)
    }

    func testPingPongNaturalFinishHighlightsShareAndSurvivesRoundTrips() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
            "-UITestSkipLegalConsent", "-UITestSkipScoreboardUsageHints"
        ]
        app.launch()
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }

        // 完赛前的同项目记录数
        let recordsTab = app.tabBars.buttons["记录"]
        XCTAssertTrue(recordsTab.waitForExistence(timeout: 12), "Missing Records tab")
        recordsTab.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        let recordsBefore = app.buttons.matching(identifier: "record_row_pingpong").count

        tapCatalogCard("scoreboard_catalog_pingpong", tab: "计分", in: app)
        let start = app.buttons["sports_setup_start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8), "Ping-pong setup did not open")
        start.tap()

        let left = app.staticTexts["rally_score_left"]
        XCTAssertTrue(left.waitForExistence(timeout: 10), "Ping-pong scoreboard did not open")
        attach("pingpong-before-finish", app: app)

        // 5 局 3 胜，每局 11 分：连点左方 3 局 11:0 自然完赛。
        // 每局结束后官方休息倒计时会盖住计分区域，需要点「继续」并等下一局比分归零后再继续计分。
        let dialog = app.descendants(matching: .any)["game_over_dialog"]
        // SwiftUI may propagate the card identifier to both buttons.
        let continueBreak = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR (identifier == %@ AND label == %@)",
            "official_break_continue", "official_break_card", "继续"
        )).firstMatch
        for set in 1...3 {
            for point in 1...11 {
                if dialog.exists || (set < 3 && continueBreak.exists) { break }
                if !left.isHittable {
                    let retryStart = app.buttons["sports_setup_start"]
                    if retryStart.exists { retryStart.tap() }
                }
                let beforeLabel = left.label
                left.tap()
                if point < 11 {
                    let expected = "\(point)"
                    let advanced = XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "label == %@ OR label != %@", expected, beforeLabel),
                        object: left
                    )
                    if XCTWaiter.wait(for: [advanced], timeout: 1.2) != .completed,
                       !dialog.exists, !continueBreak.exists, left.isHittable {
                        left.tap()
                    }
                }
            }
            if set < 3 {
                if continueBreak.waitForExistence(timeout: 5) {
                    XCTAssertTrue(continueBreak.isHittable, "Official break continue button is not hittable")
                    continueBreak.tap()
                    XCTAssertTrue(
                        continueBreak.waitForNonExistence(timeout: 5),
                        "Official break overlay did not dismiss after tapping continue"
                    )
                }
                let resetToZero = XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "label == '0'"),
                    object: left
                )
                XCTAssertEqual(
                    XCTWaiter.wait(for: [resetToZero], timeout: 5),
                    .completed,
                    "Next set did not reset score to 0 before set \(set + 1)"
                )
            }
        }

        XCTAssertTrue(dialog.waitForExistence(timeout: 10), "Game over dialog did not appear after natural finish")

        let share = app.buttons["game_over_action_share"]
        let records = app.buttons["game_over_action_records"]
        XCTAssertTrue(share.waitForExistence(timeout: 4))
        XCTAssertTrue(records.exists)
        XCTAssertEqual(share.label, "分享战绩", "Simplified Chinese game over must highlight share copy")
        XCTAssertEqual(records.label, "看记录", "Simplified Chinese game over must use short records copy")
        attach("game-over-highlighted-share", app: app)

        share.tap()
        XCTAssertTrue(waitForShareSheet(in: app), "Share sheet did not present from game over dialog")
        attach("game-over-share-sheet", app: app)
        closeShareSheet(in: app)

        XCTAssertTrue(dialog.waitForExistence(timeout: 6), "Share must not dismiss the game over dialog")
        XCTAssertTrue(share.isHittable)
        XCTAssertEqual(share.label, "分享战绩")

        records.tap()
        let recordClose = app.buttons["modal_close_button"]
        XCTAssertTrue(recordClose.waitForExistence(timeout: 8), "Record detail did not open from game over")
        attach("game-over-records-detail", app: app)
        recordClose.tap()
        XCTAssertTrue(dialog.waitForExistence(timeout: 6), "Records must not dismiss the game over dialog")
        XCTAssertTrue(app.buttons["game_over_action_new_game"].isHittable)
        XCTAssertTrue(app.buttons["game_over_action_exit"].isHittable)

        app.buttons["game_over_action_exit"].tap()
        XCTAssertTrue(dialog.waitForNonExistence(timeout: 8), "Exit did not close the game over dialog")

        // 记录数恰好 +1
        let tabAfter = app.tabBars.buttons["记录"]
        if tabAfter.waitForExistence(timeout: 6) {
            tabAfter.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(1.0))
            let recordsAfter = app.buttons.matching(identifier: "record_row_pingpong").count
            XCTAssertEqual(recordsAfter, recordsBefore + 1, "Natural finish must add exactly one ping-pong record")
        }
    }
}
