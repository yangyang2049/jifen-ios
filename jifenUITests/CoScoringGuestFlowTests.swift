import XCTest

/// 仅通过专用集成入口运行，使用隔离测试账号和本地服务。
final class CoScoringGuestFlowTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = try roomTestApplication(role: "GUEST")
    }

    func testGuestJoinReadOnlyThenWrite() throws {
        let env = ProcessInfo.processInfo.environment
        let code = env["ROOM_CODE"] ?? ""
        XCTAssertEqual(code.count, 6, "需要 ROOM_CODE")
        XCTAssertTrue(app.buttons["home_room_shortcut"].waitForExistence(timeout: 40))
        app.buttons["home_room_shortcut"].tap()
        XCTAssertTrue(app.buttons["co_score_join_toggle"].waitForExistence(timeout: 15))
        app.buttons["co_score_join_toggle"].tap()
        let field = app.textFields["co_score_code_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 15), "加入表单")
        field.tap()
        field.typeText(code)
        if app.buttons["co_score_keyboard_done"].waitForExistence(timeout: 5) {
            app.buttons["co_score_keyboard_done"].tap()
        }
        app.buttons["co_score_join_scoring"].tap()

        let waiting = app.otherElements["co_score_guest_waiting"]
        XCTAssertTrue(waiting.waitForExistence(timeout: 30))

        let readOnly = app.descendants(matching: .any)["co_score_board_read_only"]
        XCTAssertTrue(readOnly.waitForExistence(timeout: 120), "开始后自动进入只读原生板")

        let entry = app.buttons["co_score_board_sync_entry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        XCTAssertTrue(app.buttons["co_score_sync_panel_close"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["只看比分"].waitForExistence(timeout: 5), "未授权面板身份")
        app.buttons["co_score_sync_panel_close"].tap()

        let addThree = app.buttons["basketball_add_left_3"]
        XCTAssertTrue(addThree.waitForExistence(timeout: 300), "房主授权后切换完整原生板")
        addThree.tap()

        XCTAssertTrue(readOnly.waitForExistence(timeout: 180), "撤销写权限后回到只读板")

        entry.tap()
        XCTAssertTrue(app.buttons["co_score_sync_panel_close"].waitForExistence(timeout: 10))
        app.buttons["co_score_panel_leave"].tap()
        XCTAssertTrue(app.buttons["co_score_confirm_leave"].waitForExistence(timeout: 10))
        app.buttons["co_score_confirm_leave"].tap()
    }

    func testWaitingGuestConfirmsCloseFromHeader() {
        let code = ProcessInfo.processInfo.environment["ROOM_CODE"] ?? ""
        XCTAssertEqual(code.count, 6)
        let entry = app.buttons["home_room_shortcut"]
        XCTAssertTrue(entry.waitForExistence(timeout: 40))
        entry.tap()
        XCTAssertTrue(app.buttons["co_score_join_toggle"].waitForExistence(timeout: 15))
        app.buttons["co_score_join_toggle"].tap()
        let field = app.textFields["co_score_code_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        field.typeText(code)
        let keyboardDone = app.buttons["co_score_keyboard_done"]
        if keyboardDone.exists { keyboardDone.tap() }
        app.buttons["co_score_join_scoring"].tap()

        let waiting = app.staticTexts["等待房主开始计分"]
        XCTAssertTrue(waiting.waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["co_score_open_board"].exists, "等待房还未开始")
        let close = app.buttons["co_score_room_back"]
        let confirmLeave = app.buttons["co_score_confirm_leave"]
        close.tap()
        XCTAssertTrue(confirmLeave.waitForExistence(timeout: 10))
        app.buttons["co_score_confirm_cancel"].tap()
        XCTAssertTrue(waiting.waitForExistence(timeout: 10), "取消后继续等待")
        close.tap()
        XCTAssertTrue(confirmLeave.waitForExistence(timeout: 10))
        confirmLeave.tap()
        let notice = app.staticTexts["co_score_ended_notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 20))
        XCTAssertEqual(notice.label, "已退出房间")
        XCTAssertFalse(waiting.exists)
    }

}

/// 只读显示端（第二台模拟器）真实流程。
/// iOS 作为只读显示端加入任一平台房主的房间。
final class CoScoringCrossOSDisplayTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = try roomTestApplication(role: "DISPLAY")
    }

    func testJoinExternalRoomAsDisplay() throws {
        let env = ProcessInfo.processInfo.environment
        let code = env["ROOM_CODE"] ?? ""
        XCTAssertEqual(code.count, 6, "需要外部房间 ROOM_CODE")
        XCTAssertTrue(app.buttons["home_room_shortcut"].waitForExistence(timeout: 40))
        app.buttons["home_room_shortcut"].tap()
        XCTAssertTrue(app.buttons["co_score_join_toggle"].waitForExistence(timeout: 15))
        app.buttons["co_score_join_toggle"].tap()
        let field = app.textFields["co_score_code_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        field.typeText(code)
        if app.buttons["co_score_keyboard_done"].waitForExistence(timeout: 5) {
            app.buttons["co_score_keyboard_done"].tap()
        }
        app.buttons["co_score_join_display"].tap()

        let live = app.descendants(matching: .any)["remote_display_live"]
        expectation(for: NSPredicate(format: "exists == true"), evaluatedWith: live)
        waitForExpectations(timeout: 300)

        let ended = app.descendants(matching: .any)["remote_display_error"]
        expectation(for: NSPredicate(format: "exists == true"), evaluatedWith: ended)
        waitForExpectations(timeout: 300)
    }

}
