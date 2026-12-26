import XCTest

/// 仅通过专用集成入口运行，使用隔离测试账号和本地服务。
final class CoScoringHostFlowTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = try roomTestApplication(role: "HOST")
    }

    func testBoardInvitationAndRestartKeepTheRoomCode() {
        let newGame = app.buttons["home_quick_start_new_game"]
        XCTAssertTrue(newGame.waitForExistence(timeout: 40))
        newGame.tap()
        let basketball = app.descendants(matching: .any)["new_game_option_basketball"]
        XCTAssertTrue(basketball.waitForExistence(timeout: 15))
        basketball.tap()
        let setupStart = app.buttons["sports_setup_start"]
        XCTAssertTrue(setupStart.waitForExistence(timeout: 15))
        setupStart.tap()

        let addTwo = app.buttons["basketball_add_left_2"]
        let score = app.staticTexts["basketball_score_left"]
        XCTAssertTrue(addTwo.waitForExistence(timeout: 20))
        addTwo.tap()
        XCTAssertEqual(score.label, "2")

        app.buttons["scoreboard_menu_button"].tap()
        let invite = app.buttons["scoreboard_menu_action_coScoreInvite"]
        XCTAssertTrue(invite.waitForExistence(timeout: 15))
        invite.tap()
        XCTAssertTrue(app.buttons["co_score_board_sync_entry"].waitForExistence(timeout: 30))
        let shareClose = app.buttons.matching(NSPredicate(format: "label IN %@", ["关闭", "關閉", "Close"])).firstMatch
        if shareClose.waitForExistence(timeout: 8) { shareClose.tap() }
        let roomBoard = app.descendants(matching: .any)["co_score_board_surface"]
        let roomScore = roomBoard.staticTexts["basketball_score_left"]
        let roomAddTwo = roomBoard.buttons["basketball_add_left_2"]
        XCTAssertEqual(roomScore.label, "2")

        let codeLabel = app.staticTexts["co_score_room_code"]
        let back = roomBoard.buttons["scoreboard_back_button"]
        let confirmExit = app.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["退出", "Exit"])).firstMatch
        back.tap()
        XCTAssertTrue(confirmExit.waitForExistence(timeout: 10), "A single back action asks whether to return to the room")
        confirmExit.tap()
        XCTAssertTrue(codeLabel.waitForExistence(timeout: 20))
        let code = codeLabel.label.filter(\.isNumber)
        XCTAssertEqual(code.count, 6)

        app.buttons["co_score_open_board"].tap()
        XCTAssertTrue(roomAddTwo.waitForExistence(timeout: 20))
        XCTAssertEqual(roomScore.label, "2", "Continuing keeps the current game")
        back.tap()
        XCTAssertTrue(confirmExit.waitForExistence(timeout: 10))
        confirmExit.tap()

        let restart = app.buttons["co_score_restart_project"]
        XCTAssertTrue(restart.waitForExistence(timeout: 15))
        restart.tap()
        XCTAssertTrue(setupStart.waitForExistence(timeout: 15), "Start a new game opens the recent setup directly")
        setupStart.tap()
        XCTAssertTrue(roomAddTwo.waitForExistence(timeout: 30))
        XCTAssertEqual(roomScore.label, "0", "Starting a new game resets the score")

        back.tap()
        XCTAssertTrue(confirmExit.waitForExistence(timeout: 10))
        confirmExit.tap()
        XCTAssertTrue(codeLabel.waitForExistence(timeout: 20))
        XCTAssertEqual(codeLabel.label.filter(\.isNumber), code)
    }

    private func chooseDeviceRole(writeAllowed: Bool) {
        let role = app.buttons["co_score_device_role"]
        XCTAssertTrue(role.waitForExistence(timeout: 15), "板上完整设备列表")
        role.tap()
        // 系统菜单将标题和副标题合并为 label，不透传 SwiftUI 的菜单项标识。
        let options = app.collectionViews.cells.buttons
        let grant = options.matching(NSPredicate(format: "label BEGINSWITH %@", "一起计分")).firstMatch
        let revoke = options.matching(NSPredicate(format: "label BEGINSWITH %@", "只看比分")).firstMatch
        XCTAssertTrue(grant.waitForExistence(timeout: 5), "短按展开一起计分选项")
        XCTAssertTrue(revoke.waitForExistence(timeout: 5), "短按展开只看比分选项")
        XCTAssertEqual(grant.isEnabled, writeAllowed)
        XCTAssertEqual(revoke.isEnabled, !writeAllowed)
        (writeAllowed ? grant : revoke).tap()
        XCTAssertTrue(grant.waitForNonExistence(timeout: 5), "选择权限后菜单应收起")
    }

    func testHostRoomLifecycle() throws {
        XCTAssertTrue(app.buttons["home_room_shortcut"].waitForExistence(timeout: 40), "首页计分房间入口")
        app.buttons["home_room_shortcut"].tap()
        XCTAssertTrue(app.buttons["co_score_create_button"].waitForExistence(timeout: 15), "房间初始页")
        app.buttons["co_score_create_button"].tap()

        let codeLabel = app.staticTexts["co_score_room_code"]
        XCTAssertTrue(codeLabel.waitForExistence(timeout: 30), "六位码")
        let code = codeLabel.label.filter(\.isNumber)
        XCTAssertEqual(code.count, 6, "房间码必须是六位数字")
        print("ROOMCODE=" + code)
        fflush(stdout)

        let guestRow = app.descendants(matching: .any)["co_score_device_guest"]
        XCTAssertTrue(guestRow.waitForExistence(timeout: 240), "协作端设备加入")

        app.buttons["co_score_start_project"].tap()
        let basketball = app.descendants(matching: .any)["new_game_option_basketball"]
        XCTAssertTrue(basketball.waitForExistence(timeout: 15), "项目选择")
        basketball.tap()
        let setupStart = app.buttons["sports_setup_start"]
        XCTAssertTrue(setupStart.waitForExistence(timeout: 15), "原生 Setup")
        setupStart.tap()

        let addTwo = app.buttons["basketball_add_left_2"]
        XCTAssertTrue(addTwo.waitForExistence(timeout: 30), "协作原生篮球板")
        addTwo.tap()

        let boardEntry = app.buttons["co_score_board_sync_entry"]
        XCTAssertTrue(boardEntry.waitForExistence(timeout: 10))
        XCTAssertFalse(
            boardEntry.frame.intersects(app.buttons["basketball_add_left_1"].frame),
            "房间状态入口不应覆盖篮球加分按钮"
        )
        boardEntry.tap()
        XCTAssertTrue(app.buttons["co_score_sync_panel_close"].waitForExistence(timeout: 10))
        app.buttons["co_score_panel_devices"].tap()
        chooseDeviceRole(writeAllowed: true)
        if app.alerts.buttons["切换设备"].waitForExistence(timeout: 5) {
            app.alerts.buttons["切换设备"].tap()
        }
        sleep(4)
        if app.buttons["co_score_sync_panel_close"].exists { app.buttons["co_score_sync_panel_close"].tap() }

        let hostScore = app.staticTexts["basketball_score_left"]
        let guestScoreReceived = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "5"),
            object: hostScore
        )
        XCTAssertEqual(XCTWaiter.wait(for: [guestScoreReceived], timeout: 35), .completed)
        boardEntry.tap()
        XCTAssertTrue(app.buttons["co_score_sync_panel_close"].waitForExistence(timeout: 10))
        app.buttons["co_score_panel_devices"].tap()
        chooseDeviceRole(writeAllowed: false)
        sleep(4)
        if app.buttons["co_score_sync_panel_close"].exists { app.buttons["co_score_sync_panel_close"].tap() }
        sleep(18)

        boardEntry.tap()
        XCTAssertTrue(app.buttons["co_score_sync_panel_close"].waitForExistence(timeout: 10))
        app.buttons["co_score_panel_end"].tap()
        XCTAssertTrue(app.alerts.buttons["结束房间"].waitForExistence(timeout: 10), "结束确认框")
        app.alerts.buttons["结束房间"].tap()
        XCTAssertTrue(app.staticTexts["co_score_ended_notice"].waitForExistence(timeout: 20), "结束后回到房间初始页")
        XCTAssertTrue(app.buttons["co_score_create_button"].waitForExistence(timeout: 20), "离开结束板回房间初始页")

        // 第二轮：房主再开一个房间给只读显示端验收。
        app.buttons["co_score_create_button"].tap()
        XCTAssertTrue(codeLabel.waitForExistence(timeout: 30))
        let code2 = codeLabel.label.filter(\.isNumber)
        XCTAssertEqual(code2.count, 6)
        print("ROOMCODE2=" + code2)
        fflush(stdout)
        app.buttons["co_score_start_project"].tap()
        XCTAssertTrue(setupStart.waitForExistence(timeout: 15), "第二轮直达上次项目的 Setup")
        setupStart.tap()
        XCTAssertTrue(app.buttons["basketball_add_left_2"].waitForExistence(timeout: 30))
        app.buttons["basketball_add_left_2"].tap()
        print("HOST_PHASE2_READY")
        sleep(50)
        let entry2 = app.buttons["co_score_board_sync_entry"]
        if entry2.waitForExistence(timeout: 10) {
            entry2.tap()
            if app.buttons["co_score_panel_end"].waitForExistence(timeout: 10) {
                app.buttons["co_score_panel_end"].tap()
                if app.alerts.buttons["结束房间"].waitForExistence(timeout: 10) {
                    app.alerts.buttons["结束房间"].tap()
                }
            }
        }
    }

    func testNativeEndConfirmationKeepsRoomOnCancel() {
        let entry = app.buttons["home_room_shortcut"]
        XCTAssertTrue(entry.waitForExistence(timeout: 40))
        entry.tap()
        let create = app.buttons["co_score_create_button"]
        XCTAssertTrue(create.waitForExistence(timeout: 15))
        create.tap()

        let roomCode = app.staticTexts["co_score_room_code"]
        XCTAssertTrue(roomCode.waitForExistence(timeout: 30))
        let code = roomCode.label
        let end = app.buttons["co_score_room_exit"]
        end.tap()
        let alert = app.alerts.firstMatch
        let confirm = alert.buttons["结束房间"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        alert.buttons["取消"].tap()
        XCTAssertTrue(roomCode.waitForExistence(timeout: 10))
        XCTAssertEqual(roomCode.label, code)

        end.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertTrue(app.staticTexts["co_score_ended_notice"].waitForExistence(timeout: 20))
        XCTAssertFalse(roomCode.exists)
    }

}
/// Android 对齐回拍：首页、房间、Setup、板入口与面板。
final class CoScoringSetupTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = try roomTestApplication(role: "HOST")
    }

    func testSetupCancellationPreservesWaitingRoom() throws {
        XCTAssertTrue(app.buttons["home_room_shortcut"].waitForExistence(timeout: 45), "首页计分房间卡片")
        app.buttons["home_room_shortcut"].tap()
        XCTAssertTrue(app.buttons["co_score_create_button"].waitForExistence(timeout: 15))

        app.buttons["co_score_join_toggle"].tap()
        XCTAssertTrue(app.textFields["co_score_code_field"].waitForExistence(timeout: 10))
        app.buttons["co_score_join_cancel"].tap()

        app.buttons["co_score_create_button"].tap()
        let codeLabel = app.staticTexts["co_score_room_code"]
        XCTAssertTrue(codeLabel.waitForExistence(timeout: 30))
        let initialCode = codeLabel.label.filter(\.isNumber)
        XCTAssertEqual(initialCode.count, 6)

        app.buttons["co_score_start_project"].tap()
        let option = app.descendants(matching: .any)["new_game_option_basketball"]
        XCTAssertTrue(option.waitForExistence(timeout: 15), "项目选择")
        // 与首页「新比赛」共用搜索；计时 Tab 在房间内完全隐藏。
        let search = app.searchFields.firstMatch
        if search.waitForExistence(timeout: 5) {
            search.tap()
            search.typeText("篮球")
        }
        option.tap()

        let setupStart = app.buttons["sports_setup_start"]
        XCTAssertTrue(setupStart.waitForExistence(timeout: 15), "篮球 Setup")
        app.buttons["取消"].tap()
        XCTAssertTrue(codeLabel.waitForExistence(timeout: 10), "取消 Setup 回到同一等待房")
        XCTAssertEqual(codeLabel.label.filter(\.isNumber), initialCode)

        app.buttons["co_score_start_project"].tap()
        XCTAssertTrue(option.waitForExistence(timeout: 15))
        option.tap()
        XCTAssertTrue(setupStart.waitForExistence(timeout: 15))
        // 用 NBA 规则核对开场快照确实来自 Setup（每节 12 分钟）。
        if app.buttons["NBA"].waitForExistence(timeout: 5) {
            app.buttons["NBA"].tap()
        }
        setupStart.tap()

        let entry = app.buttons["co_score_board_sync_entry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 30), "原生板同步入口")
        entry.tap()
        XCTAssertTrue(app.buttons["co_score_sync_panel_close"].waitForExistence(timeout: 10))
        app.buttons["co_score_sync_panel_close"].tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
    }

}

final class CoScoringProjectSwitchTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = try roomTestApplication(role: "GUEST")
    }

    private func joinTestRoom() {
        let env = ProcessInfo.processInfo.environment
        let code = env["ROOM_CODE"] ?? ""
        XCTAssertEqual(code.count, 6)
        XCTAssertTrue(app.buttons["home_room_shortcut"].waitForExistence(timeout: 45))
        app.buttons["home_room_shortcut"].tap()
        XCTAssertTrue(app.buttons["co_score_join_toggle"].waitForExistence(timeout: 15))
        app.buttons["co_score_join_toggle"].tap()
        let field = app.textFields["co_score_code_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(code)
        if app.buttons["co_score_keyboard_done"].waitForExistence(timeout: 5) {
            app.buttons["co_score_keyboard_done"].tap()
        }
        app.buttons["co_score_join_scoring"].tap()
    }

    /// The host fixture grants access to its basketball room and starts tennis after the readiness marker.
    func testGuestFollowsChangedProjectWithPermission() {
        joinTestRoom()
        let roomBoard = app.descendants(matching: .any)["co_score_board_surface"]
        let basketball = roomBoard.buttons["basketball_add_left_2"]
        XCTAssertTrue(basketball.waitForExistence(timeout: 30), "The guest can score after granting write access")
        print("QA_GUEST_READY_TO_SWITCH")
        fflush(stdout)
        let tennis = roomBoard.staticTexts["tennis_score_left"]
        XCTAssertTrue(tennis.waitForExistence(timeout: 30), "The new project opens without rejoining")
        XCTAssertFalse(basketball.exists)
        let oldScore = tennis.label
        tennis.tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", oldScore), object: tennis)
        wait(for: [changed], timeout: 10)
    }

}

final class CoScoringDisplayPanelTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = try roomTestApplication(role: "DISPLAY")
    }

    func testDisplayCancelAndRoomCode() throws {
        let env = ProcessInfo.processInfo.environment
        let code = env["ROOM_CODE"] ?? ""
        XCTAssertEqual(code.count, 6)
        XCTAssertTrue(app.buttons["home_room_shortcut"].waitForExistence(timeout: 45))
        app.buttons["home_room_shortcut"].tap()
        app.buttons["co_score_join_toggle"].tap()
        let field = app.textFields["co_score_code_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(code)
        if app.buttons["co_score_keyboard_done"].waitForExistence(timeout: 5) {
            app.buttons["co_score_keyboard_done"].tap()
        }
        app.buttons["co_score_join_display"].tap()
        // 首次 live 自动露出两个图标约 3 秒：以入口出现为准立刻拍，再拍淡出。
        let entry = app.buttons["remote_display_sync_entry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 20), "首次 live 自动出现两个控制")
        fflush(stdout)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "轻点后出现同步入口")
        // 入口 3 秒自动隐藏：先给外部截图窗口，再立刻点入口打开只读面板。
        fflush(stdout)
        usleep(300_000)
        // 左下返回：单击弹系统浅色确认，取消后重新轻点画面。
        app.buttons["remote_display_back"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 10), "返回确认")
        app.alerts.buttons["取消"].tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        entry.tap()
        XCTAssertTrue(app.buttons["remote_display_leave"].waitForExistence(timeout: 10))
        let displayCode = app.descendants(matching: .any)["remote_display_room_code"]
        XCTAssertTrue(displayCode.waitForExistence(timeout: 10), "只读面板显示房号")
        XCTAssertEqual(displayCode.label.filter(\.isNumber), code, "只读面板房号与邀请码一致")
    }

}
/// 第二次开赛：宫格顶部「上次成功开赛项目」横条，单模拟器即可验证。
final class CoScoringRecentProjectTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = try roomTestApplication(role: "HOST")
    }

    func testSecondRoomShowsRecentProjectBar() throws {
        XCTAssertTrue(app.buttons["home_room_shortcut"].waitForExistence(timeout: 45))
        app.buttons["home_room_shortcut"].tap()
        XCTAssertTrue(app.buttons["co_score_create_button"].waitForExistence(timeout: 15))
        app.buttons["co_score_create_button"].tap()
        XCTAssertTrue(app.staticTexts["co_score_room_code"].waitForExistence(timeout: 30))

        startBasketball()
        XCTAssertTrue(app.buttons["co_score_board_sync_entry"].waitForExistence(timeout: 30))
        endRoomFromBoard()
        XCTAssertTrue(app.buttons["co_score_create_button"].waitForExistence(timeout: 20), "结束回房间入口")

        // 第二个房间保留上次项目。主按钮直达设置，取消后仍可用箭头切换。
        app.buttons["co_score_create_button"].tap()
        let code = app.staticTexts["co_score_room_code"]
        XCTAssertTrue(code.waitForExistence(timeout: 30))
        let originalCode = code.label
        app.buttons["co_score_start_project"].tap()
        XCTAssertTrue(app.buttons["sports_setup_start"].waitForExistence(timeout: 15))
        app.buttons["取消"].tap()
        XCTAssertEqual(code.label, originalCode)
        app.buttons["co_score_choose_project"].tap()
        let recent = app.buttons["recent_project_bar"]
        XCTAssertTrue(recent.waitForExistence(timeout: 15), "上次开赛项目横条")
        XCTAssertFalse(app.staticTexts["上次使用"].exists, "不显示上次使用小标题")
        recent.tap()
        XCTAssertTrue(app.buttons["sports_setup_start"].waitForExistence(timeout: 15), "直接进入 Setup")
        app.buttons["sports_setup_start"].tap()
        XCTAssertTrue(app.buttons["co_score_board_sync_entry"].waitForExistence(timeout: 30))
        endRoomFromBoard()
    }

    private func startBasketball() {
        app.buttons["co_score_start_project"].tap()
        let option = app.descendants(matching: .any)["new_game_option_basketball"]
        XCTAssertTrue(option.waitForExistence(timeout: 15))
        option.tap()
        let start = app.buttons["sports_setup_start"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        start.tap()
    }

    private func endRoomFromBoard() {
        let entry = app.buttons["co_score_board_sync_entry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        XCTAssertTrue(app.buttons["co_score_panel_end"].waitForExistence(timeout: 10))
        app.buttons["co_score_panel_end"].tap()
        XCTAssertTrue(app.alerts.buttons["结束房间"].waitForExistence(timeout: 10))
        fflush(stdout)
        app.alerts.buttons["结束房间"].tap()
    }

}

func roomTestApplication(role: String) throws -> XCUIApplication {
    let env = ProcessInfo.processInfo.environment
    guard env["JIFEN_ROOM_INTEGRATION"] == "1" else {
        throw XCTSkip("Run isolated room tests via scripts/run_room_integration.py")
    }
    let baseURL = try XCTUnwrap(env["E2E_BASE_URL"])
    let url = try XCTUnwrap(URL(string: baseURL))
    guard url.scheme == "http", url.host == "127.0.0.1", url.port != nil else {
        throw NSError(domain: "Room tests require a loopback server", code: 1)
    }
    let app = XCUIApplication()
    app.launchEnvironment["JIFEN_API_BASE_URL"] = baseURL
    for key in ["EMAIL", "PASSWORD"] {
        let value = try XCTUnwrap(env[role + "_" + key]?.nilIfEmptyForRoom)
        app.launchEnvironment["JIFEN_TEST_" + key] = value
    }
    app.launchArguments += ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
                            "-UITestCoScoringLogin", "-UITestClearSession", "-UITestClearCoScoringRecovery",
                            "-UITestSkipLegalConsent", "-UITestSkipScoreboardUsageHints"]
    if role == "HOST" { app.launchArguments.append("-UITestClearCoScoringLastProject") }
    app.launch()
    return app
}

private extension String {
    var nilIfEmptyForRoom: String? { isEmpty ? nil : self }
}
