import XCTest

/// 协作端（第二台模拟器）真实房间流程。截图由外部在 SHOT 标记的 5 秒窗口内实拍。
final class CoScoringGuestFlowTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        let env = ProcessInfo.processInfo.environment
        app.launchEnvironment["JIFEN_API_BASE_URL"] = env["E2E_BASE_URL"] ?? "http://127.0.0.1:13067"
        app.launchEnvironment["JIFEN_TEST_EMAIL"] = env["GUEST_EMAIL"] ?? ""
        app.launchEnvironment["JIFEN_TEST_PASSWORD"] = env["GUEST_PASSWORD"] ?? ""
        app.launchArguments += ["-UITestCoScoringLogin", "-UITestClearSession", "-UITestClearCoScoringRecovery"]
        app.launch()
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
        mark("13-join-form-ios-guest")
        if app.buttons["co_score_keyboard_done"].waitForExistence(timeout: 5) {
            app.buttons["co_score_keyboard_done"].tap()
        }
        sleep(1)
        mark("25-join-form-valid-code-guest")
        app.buttons["co_score_join_scoring"].tap()

        let waiting = app.otherElements["co_score_guest_waiting"]
        if waiting.waitForExistence(timeout: 10) {
            mark("14-room-waiting-guest-readonly")
        }

        let readOnly = app.descendants(matching: .any)["co_score_board_read_only"]
        XCTAssertTrue(readOnly.waitForExistence(timeout: 120), "开始后自动进入只读原生板")
        sleep(3)
        mark("16-board-guest-readonly")

        let entry = app.buttons["co_score_board_sync_entry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        XCTAssertTrue(app.buttons["co_score_sync_panel_close"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["只看比分"].waitForExistence(timeout: 5), "未授权面板身份")
        sleep(1)
        mark("17-panel-guest-readonly")
        app.buttons["co_score_sync_panel_close"].tap()

        let addThree = app.buttons["basketball_add_left_3"]
        XCTAssertTrue(addThree.waitForExistence(timeout: 300), "房主授权后切换完整原生板")
        sleep(2)
        mark("18-board-guest-writable")
        addThree.tap()
        sleep(3)
        mark("19-board-guest-scored")

        XCTAssertTrue(readOnly.waitForExistence(timeout: 180), "撤销写权限后回到只读板")
        sleep(2)
        mark("20-board-guest-revoked-readonly")

        entry.tap()
        XCTAssertTrue(app.buttons["co_score_sync_panel_close"].waitForExistence(timeout: 10))
        app.buttons["co_score_panel_leave"].tap()
        XCTAssertTrue(app.buttons["co_score_confirm_leave"].waitForExistence(timeout: 10))
        app.buttons["co_score_confirm_leave"].tap()
        sleep(5)
        mark("21-room-ended-guest")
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
        mark("14-room-waiting-guest-readonly")
        let close = app.buttons["co_score_room_back"]
        let confirmLeave = app.buttons["co_score_confirm_leave"]
        close.tap()
        XCTAssertTrue(confirmLeave.waitForExistence(timeout: 10))
        mark("29-waiting-guest-close-confirm-light-ios")
        app.buttons["co_score_confirm_cancel"].tap()
        XCTAssertTrue(waiting.waitForExistence(timeout: 10), "取消后继续等待")
        close.tap()
        XCTAssertTrue(confirmLeave.waitForExistence(timeout: 10))
        confirmLeave.tap()
        let notice = app.staticTexts["co_score_ended_notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 20))
        XCTAssertEqual(notice.label, "已退出房间")
        XCTAssertFalse(waiting.exists)
        mark("30-waiting-guest-left-ios")
    }

    private func mark(_ name: String) {
        print("SHOT:" + name)
        fflush(stdout)
        sleep(5)
    }
}

/// 只读显示端（第二台模拟器）真实流程。
final class CoScoringDisplayFlowTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        let env = ProcessInfo.processInfo.environment
        app.launchEnvironment["JIFEN_API_BASE_URL"] = env["E2E_BASE_URL"] ?? "http://127.0.0.1:13067"
        app.launchEnvironment["JIFEN_TEST_EMAIL"] = env["DISPLAY_EMAIL"] ?? ""
        app.launchEnvironment["JIFEN_TEST_PASSWORD"] = env["DISPLAY_PASSWORD"] ?? ""
        app.launchArguments += ["-UITestCoScoringLogin", "-UITestClearSession", "-UITestClearCoScoringRecovery"]
        app.launch()
    }

    func testDisplayJoinLiveRoom() throws {
        let env = ProcessInfo.processInfo.environment
        let code = env["ROOM_CODE2"] ?? ""
        XCTAssertEqual(code.count, 6, "需要 ROOM_CODE2")
        XCTAssertTrue(app.buttons["home_room_shortcut"].waitForExistence(timeout: 40))
        app.buttons["home_room_shortcut"].tap()
        XCTAssertTrue(app.buttons["co_score_join_toggle"].waitForExistence(timeout: 15))
        app.buttons["co_score_join_toggle"].tap()
        let field = app.textFields["co_score_code_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        field.typeText(code)
        mark("21-join-form-display-ios")
        app.buttons["co_score_join_display"].tap()

        sleep(8)
        mark("22-display-live-ios")
        sleep(70)
        mark("23-display-after-end-ios")
    }

    private func mark(_ name: String) {
        print("SHOT:" + name)
        fflush(stdout)
        sleep(5)
    }
}
/// 跨 OS 同码房：iOS 作为只读显示端加入外部（鸿蒙 / Android 房主）房间。
final class CoScoringCrossOSDisplayTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        let env = ProcessInfo.processInfo.environment
        app.launchEnvironment["JIFEN_API_BASE_URL"] = env["E2E_BASE_URL"] ?? "http://127.0.0.1:13067"
        app.launchEnvironment["JIFEN_TEST_EMAIL"] = env["DISPLAY_EMAIL"] ?? ""
        app.launchEnvironment["JIFEN_TEST_PASSWORD"] = env["DISPLAY_PASSWORD"] ?? ""
        app.launchArguments += ["-UITestCoScoringLogin", "-UITestClearSession", "-UITestClearCoScoringRecovery"]
        app.launch()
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
        sleep(6)
        mark("26-cross-display-joined")

        let live = app.descendants(matching: .any)["remote_display_live"]
        expectation(for: NSPredicate(format: "exists == true"), evaluatedWith: live)
        waitForExpectations(timeout: 300)
        sleep(3)
        mark("27-cross-display-live")

        let ended = app.descendants(matching: .any)["remote_display_error"]
        expectation(for: NSPredicate(format: "exists == true"), evaluatedWith: ended)
        waitForExpectations(timeout: 300)
        sleep(2)
        mark("28-cross-display-ended")
    }

    private func mark(_ name: String) {
        print("SHOT:" + name)
        fflush(stdout)
        sleep(5)
    }
}
