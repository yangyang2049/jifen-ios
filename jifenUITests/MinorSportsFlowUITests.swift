import XCTest

/// 补齐此前没有独立 UI 流程用例的项目：斗牛、网球双打、羽毛球双打、桌上足球双打。
/// 覆盖目录卡片 → 设置页 → 开始 → 真实计分板锚点，验证项目入口和主界面可以打开。
final class MinorSportsFlowUITests: XCTestCase {
    private struct Project {
        let catalogID: String
        let title: String
        let needsDoublesSelection: Bool
        let boardAnchor: String
        let backAnchor: String
        let openingConfirmID: String?
    }

    private let projects: [Project] = [
        Project(catalogID: "douniu", title: "斗牛", needsDoublesSelection: false, boardAnchor: "douniu_menu", backAnchor: "douniu_back", openingConfirmID: nil),
        Project(catalogID: "tennis", title: "网球", needsDoublesSelection: true, boardAnchor: "scoreboard_menu_button", backAnchor: "scoreboard_back_button", openingConfirmID: "badminton_opening_confirm"),
        Project(catalogID: "badminton", title: "羽毛球", needsDoublesSelection: true, boardAnchor: "scoreboard_menu_button", backAnchor: "scoreboard_back_button", openingConfirmID: "badminton_opening_confirm"),
        Project(catalogID: "foosball", title: "桌上足球", needsDoublesSelection: true, boardAnchor: "scoreboard_menu_button", backAnchor: "scoreboard_back_button", openingConfirmID: nil),
    ]

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testMissingProjectsOpenSetupAndScoreboard() {
        let app = launchChineseApp()
        defer {
            app.terminate()
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 5), "应用未能正常退出")
        }
        for project in projects {
            let scoreTab = app.tabBars.buttons["计分"]
            XCTAssertTrue(scoreTab.waitForExistence(timeout: 8), "\(project.title): 缺少计分 tab")
            scoreTab.tap()

            let card = app.descendants(matching: .any)["scoreboard_catalog_\(project.catalogID)"]
            // The catalog keeps the scroll position when returning from a match.
            // Tennis follows Douniu in this test but precedes it in the catalog.
            for _ in 0..<16 {
                if card.exists && card.isHittable { break }
                let up = card.exists ? card.frame.midY > app.frame.midY : project.catalogID != "tennis"
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.74 : 0.33))
                let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.33 : 0.74))
                from.press(forDuration: 0.08, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0.2)
            }
            XCTAssertTrue(card.waitForExistence(timeout: 5), "\(project.title): 缺少目录卡片 \(project.catalogID)")
            XCTAssertTrue(card.isHittable, "\(project.title): 目录卡片不可点击")
            card.tap()

            let start = app.buttons["sports_setup_start"]
            XCTAssertTrue(start.waitForExistence(timeout: 6), "\(project.title): 未进入设置页")
            XCTAssertTrue(start.isHittable, "\(project.title): 开始按钮不可点击")
            XCTAssertTrue(
                app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", project.title)).firstMatch.exists
                    || app.navigationBars[project.title].exists
                    || app.staticTexts[project.title].exists,
                "\(project.title): 设置页未展示项目名称"
            )
            if project.needsDoublesSelection {
                let picker = app.segmentedControls["singles_doubles_picker"]
                XCTAssertTrue(picker.waitForExistence(timeout: 4), "\(project.title): 缺少单双打选择器")
                let doublesOption = app.buttons["doubles_option"]
                if doublesOption.exists && doublesOption.isHittable {
                    doublesOption.tap()
                } else {
                    picker.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap()
                }
                let expectedMode = project.catalogID == "foosball" ? "2V2" : "双打"
                XCTAssertEqual(picker.value as? String, expectedMode, "\(project.title): 未切到双打模式")
            }
            start.tap()
            if let openingConfirmID = project.openingConfirmID {
                let confirm = app.buttons[openingConfirmID]
                XCTAssertTrue(confirm.waitForExistence(timeout: 8), "\(project.title): 缺少开赛站位确认")
                confirm.tap()
            }

            let anchor = app.descendants(matching: .any)[project.boardAnchor]
            XCTAssertTrue(anchor.waitForExistence(timeout: 10), "\(project.title): 未进入计分板（缺少 \(project.boardAnchor)）")
            XCTAssertFalse(app.buttons["sports_setup_start"].exists, "\(project.title): 已进入计分板但设置页开始按钮仍在")

            // 记录进入成功，便于报告核对四个项目都实际打开过计分板。
            add(XCTAttachment(string: "opened \(project.catalogID) doubles=\(project.needsDoublesSelection) -> \(project.boardAnchor)"))

            // 返回目录，继续下一个项目；若出现二次确认则再点一次返回。
            let back = app.descendants(matching: .any)[project.backAnchor]
            XCTAssertTrue(back.waitForExistence(timeout: 5), "\(project.title): 缺少返回按钮 \(project.backAnchor)")
            back.tap()
            if back.waitForExistence(timeout: 1) {
                back.tap()
            }
            XCTAssertTrue(anchor.waitForNonExistence(timeout: 10), "\(project.title): 未能返回目录")
        }
    }

    func testFoosballEnds() {
        let app = launchChineseApp()
        defer { app.terminate() }
        app.tabBars.buttons["计分"].tap()
        let card = app.descendants(matching: .any)["scoreboard_catalog_foosball"]
        for _ in 0..<8 {
            if card.exists && card.isHittable { break }
            app.swipeUp()
        }
        card.tap()
        let start = app.buttons["sports_setup_start"]
        XCTAssertTrue(start.waitForExistence(timeout: 6))
        start.tap()
        let red = app.staticTexts["rally_score_left"]
        let blue = app.staticTexts["rally_score_right"]
        XCTAssertTrue(red.waitForExistence(timeout: 10))
        XCTAssertLessThan(red.frame.midX, blue.frame.midX)
        for _ in 0..<5 { red.tap() }
        let title = app.staticTexts["自动换边"]
        XCTAssertTrue(title.waitForExistence(timeout: 6))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertTrue(app.buttons["否"].isHittable)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "第1局结束")).firstMatch.exists)
        let dialog = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        dialog.name = "Foosball first-game custom confirmation"
        dialog.lifetime = .keepAlways
        add(dialog)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.45)).tap()
        XCTAssertTrue(title.exists)
        app.buttons["是"].tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 3))
        // 测试标识跟随逻辑队伍。第二局左侧应为蓝方，决胜局恢复红方在左。
        XCTAssertLessThan(blue.frame.midX, red.frame.midX)
        for _ in 0..<5 { blue.tap() }
        XCTAssertTrue(blue.wait(for: \.label, toEqual: "0", timeout: 5))
        XCTAssertLessThan(red.frame.midX, blue.frame.midX)
        XCTAssertFalse(title.exists)
        red.tap()
        XCTAssertTrue(red.wait(for: \.label, toEqual: "1", timeout: 3))
    }

    private func launchChineseApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(zh-Hans)",
            "-AppleLocale", "zh_CN",
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints",
            "-new_year_2027_popup_shown", "YES",
            "-jifen-v2.appAppearanceMode", "light",
        ]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "中文应用未进入前台")
        return app
    }
}