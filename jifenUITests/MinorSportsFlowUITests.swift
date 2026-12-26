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
        Project(catalogID: "tennis", title: "网球", needsDoublesSelection: true, boardAnchor: "scoreboard_menu_button", backAnchor: "scoreboard_back_button", openingConfirmID: nil),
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
            for _ in 0..<8 {
                if card.exists && card.isHittable { break }
                app.swipeUp()
            }
            XCTAssertTrue(card.waitForExistence(timeout: 5), "\(project.title): 缺少目录卡片 \(project.catalogID)")
            XCTAssertTrue(card.isHittable, "\(project.title): 目录卡片不可点击")
            card.tap()

            let start = app.buttons["开始"]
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
                if confirm.waitForExistence(timeout: 4) {
                    confirm.tap()
                }
            }

            let anchor = app.descendants(matching: .any)[project.boardAnchor]
            XCTAssertTrue(anchor.waitForExistence(timeout: 10), "\(project.title): 未进入计分板（缺少 \(project.boardAnchor)）")
            XCTAssertFalse(app.buttons["开始"].exists, "\(project.title): 已进入计分板但设置页开始按钮仍在")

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

    private func launchChineseApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(zh-Hans)",
            "-AppleLocale", "zh_CN",
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints",
            "-jifen-v2.appAppearanceMode", "light",
        ]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "中文应用未进入前台")
        return app
    }
}