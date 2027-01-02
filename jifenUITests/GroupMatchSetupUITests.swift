import XCTest

/// 小组活动排阵后「开始计分」：四个球类 × 单双打复用本机 Setup 定稿控件。
final class GroupMatchSetupUITests: XCTestCase {
    private static let sports = ["badminton", "table_tennis", "tennis", "pickleball"]

    func testTableTennisUsesLocalPointsWhenServerOffersDifferentPresets() {
        let app = launch(sport: "table_tennis", singles: false)
        openActivityMatchSetup(app, format: "doubles")

        for points in ["7", "9", "11", "15"] {
            XCTAssertTrue(app.buttons[points].waitForExistence(timeout: 5), points)
        }
        for points in ["17", "19"] {
            XCTAssertFalse(app.buttons[points].exists, points)
        }
    }

    func testActivityStartScoringShowsFinalizedSetupForEverySportAndFormat() {
        for sport in Self.sports {
            for format in ["doubles", "singles"] {
                let app = launch(sport: sport, singles: format == "singles")
                openActivityMatchSetup(app, format: format)
                assertFinalizedSetupControls(app, sport: sport, format: format)
                capture(app, "activity-match-setup-\(sport)-\(format)")
                app.terminate()
            }
        }
    }

    func testActivitySessionEditAndRecordStayOnTheSelectedMatch() {
        let app = launch(sport: "badminton", singles: true, extra: ["-UITestActivityWrites", "-UITestGroupsExpiredActivity"])
        openActivity(app)
        let second = app.buttons["group_activity_session_2"]
        XCTAssertTrue(second.waitForExistence(timeout: 5), app.debugDescription)
        let quickStart = app.buttons["group_activity_quick_start"]
        for _ in 0..<4 where !second.isHittable || second.frame.maxY >= quickStart.frame.minY {
            app.swipeUp()
        }
        XCTAssertTrue(second.isHittable && second.frame.midY < quickStart.frame.minY, app.debugDescription)
        second.tap()
        XCTAssertTrue(app.navigationBars["场次详情"].waitForExistence(timeout: 5), app.debugDescription)
        let record = app.buttons["group_activity_record_2"]
        let start = app.buttons["group_activity_start_2"]
        XCTAssertTrue(record.exists)
        XCTAssertTrue(start.exists)
        XCTAssertLessThan(record.frame.midX, start.frame.midX)

        tap("group_activity_session_edit", app)
        let court = app.textFields["group_schedule_court"]
        XCTAssertTrue(court.waitForExistence(timeout: 5), app.debugDescription)
        let lastMember = app.buttons["group_member_pick_ui-d"]
        let addMember = app.buttons["group_roster_add_temporary"]
        XCTAssertTrue(lastMember.exists && addMember.exists)
        let followsOnSameRow = abs(addMember.frame.minY - lastMember.frame.minY) < 1
            && addMember.frame.minX >= lastMember.frame.maxX
        XCTAssertTrue(followsOnSameRow || addMember.frame.minY >= lastMember.frame.maxY)
        tap("group_roster_add_temporary", app)
        XCTAssertTrue(app.descendants(matching: .any)["group_temporary_names"].firstMatch.waitForExistence(timeout: 5))
        tap("modal_close_button", app)
        court.tap()
        court.typeText("-draft")
        tap("group_activity_session_edit_cancel", app)
        XCTAssertTrue(app.navigationBars["场次详情"].waitForExistence(timeout: 5))
        tap("group_activity_session_edit", app)
        XCTAssertEqual(court.value as? String, "2 号场")
        court.tap()
        court.typeText("-A")
        tap("group_training_publish", app)
        XCTAssertTrue(app.navigationBars["场次详情"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "2 号场-A")).firstMatch.waitForExistence(timeout: 5))

        tap("group_activity_record_2", app)
        XCTAssertTrue(app.navigationBars["记赛果"].waitForExistence(timeout: 5))
        tap("group_match_rules_summary", app)
        let five = app.buttons["5"].firstMatch
        revealAboveSubmit(five, in: app)
        five.tap()
        XCTAssertTrue(five.isSelected)
        tap("group_match_rules_summary", app)
        revealAboveSubmit(app.buttons["group_quick_score_3_1"], in: app)
        tap("group_quick_score_3_1", app)
        tap("group_match_submit", app)
        let toast = app.staticTexts["group_toast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 8))
        XCTAssertEqual(toast.label, "赛果已提交，等待确认")
        XCTAssertTrue(app.buttons["group_activity_result_2"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["group_activity_start_2"].exists)
        XCTAssertFalse(app.buttons["group_activity_session_edit"].exists)
        XCTAssertTrue(app.staticTexts["待确认"].exists)
        tap("group_activity_result_2", app)
        let resultScore = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "3 : 1")).firstMatch
        XCTAssertTrue(resultScore.waitForExistence(timeout: 8), app.debugDescription)
        let voidMessage = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "作废后不再等待确认")).firstMatch
        XCTAssertFalse(voidMessage.exists)
        tap("作废", app)
        XCTAssertTrue(voidMessage.waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["作废原因"].exists)
        app.buttons["取消"].tap()
        XCTAssertTrue(resultScore.waitForExistence(timeout: 5))
        XCTAssertFalse(voidMessage.exists)
    }

    func testAutoConfirmedResultToastReturnsToMatchDetails() {
        let app = launch(sport: "badminton", singles: true,
                         extra: ["-UITestActivityWrites", "-UITestAutoConfirmGroupResult"])
        openActivity(app)
        tap("group_activity_session_1", app)
        tap("group_activity_record_1", app)
        tap("group_quick_score_2_0", app)
        tap("group_match_submit", app)
        let toast = app.staticTexts["group_toast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 8))
        XCTAssertEqual(toast.label, "已确认，已计入战绩")
        XCTAssertTrue(app.buttons["group_activity_result_1"].waitForExistence(timeout: 8))
        app.navigationBars["场次详情"].buttons.firstMatch.tap()
        let next = app.buttons["group_activity_quick_start"]
        XCTAssertTrue(next.waitForExistence(timeout: 8))
        XCTAssertEqual(next.label, "开始第 2 场")
        let progress = app.descendants(matching: .any)["group_activity_progress"].firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        XCTAssertTrue(progress.label.contains("1 / 4"), progress.label)
    }

    func testActivityLineupExpandsFromTheCardAndLocatesMissingPlayers() {
        let app = launch(sport: "badminton", singles: true, extra: ["-UITestActivityWrites"])
        openActivity(app)
        tap("group_activity_quick_edit", app)
        let second = app.buttons["group_schedule_session_2"]
        let save = app.buttons["group_training_publish"]
        let cardPoint = second.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.78))
        // A sliver of the card can be hittable while the test's tap falls below the fixed footer.
        for _ in 0..<5 {
            if second.isHittable && cardPoint.screenPoint.y < save.frame.minY { break }
            app.swipeUp()
        }
        XCTAssertTrue(second.isHittable)
        XCTAssertLessThan(cardPoint.screenPoint.y, save.frame.minY)
        cardPoint.tap()
        tap("group_schedule_done_2", app)
        XCTAssertFalse(app.buttons["group_schedule_done_2"].exists)
        tap("group_schedule_add", app)
        tap("group_schedule_add", app)
        tap("group_schedule_done_6", app)
        XCTAssertTrue(app.descendants(matching: .any)["group_schedule_validation"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["group_schedule_done_6"].exists)
        tap("group_training_publish", app)
        XCTAssertTrue(app.descendants(matching: .any)["group_schedule_validation"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["group_schedule_done_5"].exists)
    }

    func testActivityQuickStartEntersLiveScoring() {
        let app = launch(sport: "badminton", singles: true, extra: ["-UITestActivityWrites"])
        openActivity(app)
        let quick = app.buttons["group_activity_quick_start"]
        XCTAssertTrue(quick.waitForExistence(timeout: 5))
        XCTAssertEqual(quick.label, "开始第 1 场")
        quick.tap()
        tap("group_match_submit", app)
        XCTAssertTrue(app.buttons["scoreboard_menu_button"].waitForExistence(timeout: 12), app.debugDescription)
        let point = app.staticTexts["rally_score_left"]
        XCTAssertTrue(point.waitForExistence(timeout: 5))
        point.tap()
        XCTAssertEqual(point.label, "1")
        let back = app.buttons["scoreboard_back_button"]
        back.tap()
        back.tap()
        let resume = app.buttons["group_activity_quick_resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 8), app.debugDescription)
        resume.tap()
        XCTAssertTrue(point.waitForExistence(timeout: 8))
        XCTAssertEqual(point.label, "1")
    }

    func testActivityDoublesOpeningCourtConfirmEntersLiveScoring() {
        let app = launch(sport: "badminton", singles: false, extra: ["-UITestActivityWrites"])
        defer { app.terminate() }
        openActivity(app)
        let quick = app.buttons["group_activity_quick_start"]
        XCTAssertTrue(quick.waitForExistence(timeout: 5))
        quick.tap()
        let submit = app.buttons["group_match_submit"]
        XCTAssertTrue(submit.waitForExistence(timeout: 8))
        submit.tap()
        let confirm = app.buttons["badminton_opening_confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8), app.debugDescription)
        let cancel = app.buttons["badminton_opening_back"]
        XCTAssertTrue(cancel.exists)
        cancel.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        XCTAssertTrue(submit.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["scoreboard_menu_button"].exists)

        submit.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["scoreboard_menu_button"].waitForExistence(timeout: 12), app.debugDescription)
        let point = app.descendants(matching: .any)["rally_doubles_score_left"].firstMatch
        XCTAssertTrue(point.waitForExistence(timeout: 5))
        point.tap()
        XCTAssertTrue(point.wait(for: \.label, toEqual: "1", timeout: 4))
    }

    func testSecondActivityMatchStartsFromSessionDetail() {
        let app = launch(sport: "badminton", singles: true, extra: ["-UITestActivityWrites"])
        openActivity(app)
        let second = app.buttons["group_activity_session_2"]
        let footer = app.buttons["group_activity_quick_start"]
        XCTAssertTrue(second.waitForExistence(timeout: 6))
        for _ in 0..<4 where !second.isHittable || second.frame.maxY >= footer.frame.minY {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(second.isHittable && second.frame.maxY < footer.frame.minY)
        second.tap()
        tap("group_activity_start_2", app)
        tap("group_match_submit", app)
        let point = app.staticTexts["rally_score_left"]
        XCTAssertTrue(point.waitForExistence(timeout: 12))
        XCTAssertEqual(point.label, "0")
        point.tap()
        XCTAssertTrue(point.wait(for: \.label, toEqual: "1", timeout: 4))
    }

    func testActivityCanBeFinishedFromItsDetail() {
        let app = launch(sport: "badminton", singles: true, extra: ["-UITestActivityWrites", "-UITestActivityFinishReady"])
        openActivity(app)
        XCTAssertFalse(app.buttons["group_activity_quick_start"].exists)
        tap("group_activity_finish", app)
        XCTAssertTrue(app.staticTexts["已完成"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["group_activity_finish"].exists)
    }

    func testMatchCompletionMenuKeepsClassicAndPlayAllNextToSetCount() {
        let app = launch(sport: "badminton", singles: false)
        openActivityMatchSetup(app, format: "doubles")

        let mode = app.buttons["match_completion_mode_selector"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["setup_pickleball_rally_scoring"].exists)
        XCTAssertFalse(app.buttons["setup_pickleball_server_scoring"].exists)
        XCTAssertFalse(app.switches["每球得分"].exists)
        XCTAssertFalse(app.switches["净胜两分"].exists)
        XCTAssertTrue(mode.label.contains("经典"), mode.label)
        XCTAssertTrue(app.buttons["setup_match_sets_3"].exists, "局数预设应与「经典/打满」下拉同一行")

        mode.tap()
        let playAll = app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "打满")).firstMatch
        XCTAssertTrue(playAll.waitForExistence(timeout: 5))
        playAll.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "打满")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["group_match_submit"].isEnabled)
        capture(app, "activity-match-setup-play-all")
        app.terminate()
    }

    /// 匹克球：居中摘要要同时显示计分方式、净胜两分与封顶，并随 13/15 与计分方式切换同步。
    func testPickleballRuleSummaryFollowsScoringMode() {
        let app = launch(sport: "pickleball", singles: false)
        openActivityMatchSetup(app, format: "doubles")

        let line = app.staticTexts["group_match_setup_rule_line"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        let rallyChip = app.buttons["setup_pickleball_rally_scoring"]
        let serverChip = app.buttons["setup_pickleball_server_scoring"]
        XCTAssertTrue(rallyChip.exists && serverChip.exists, "开赛页用「发球方得分／每球得分」两项选择")
        XCTAssertTrue(rallyChip.isSelected, "小组默认每球得分开启")
        XCTAssertFalse(serverChip.isSelected)
        XCTAssertTrue(line.label.contains("每球得分"), line.label)
        XCTAssertTrue(line.label.contains("净胜两分"), line.label)
        XCTAssertTrue(line.label.contains("15"), line.label)
        XCTAssertTrue(rallyChip.isSelected)
        capture(app, "pickleball-default-rally-15")

        // 13 封顶：选中态与摘要同步。
        let thirteen = app.buttons["13"].firstMatch
        XCTAssertTrue(thirteen.waitForExistence(timeout: 5))
        revealAboveSubmit(thirteen, in: app)
        thirteen.tap()
        XCTAssertTrue(thirteen.isSelected, "13 封顶要显示为选中")
        XCTAssertTrue(line.label.contains("13"), line.label)

        // 切到发球方得分：摘要文案立即改写，且所选方仍是发球方选项。
        revealAboveSubmit(serverChip, in: app)
        serverChip.tap()
        XCTAssertTrue(serverChip.isSelected)
        XCTAssertFalse(rallyChip.isSelected)
        let serverText = serverChip.label
        XCTAssertFalse(serverText.isEmpty)
        XCTAssertTrue(line.label.contains(serverText), line.label)
        XCTAssertFalse(line.label.contains("每球得分"), line.label)
        capture(app, "pickleball-server-scoring-13")
        app.terminate()
    }

    func testPickleballTwentyOneCanStillStart() {
        let app = launch(sport: "pickleball", singles: true)
        openActivityMatchSetup(app, format: "singles")
        let target = app.buttons["21"].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        target.tap()
        XCTAssertTrue(app.buttons["group_match_submit"].isEnabled, "21 分必须能开赛")
        capture(app, "activity-match-setup-pickleball-21")
        app.terminate()
    }

    private func launch(sport: String, singles: Bool, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        var arguments = [
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
            "-UITestSkipLegalConsent", "-UITestSkipScoreboardUsageHints", "-UITestSportsVoiceMissing",
            "-UITestFakeSession", "-UITestGroupsFixture", "-UITestGroupsMulti",
            "-UITestMatchSetupSport", sport
        ]
        if singles { arguments.append("-UITestGroupsScheduledSingles") }
        app.launchArguments = arguments + extra
        app.launch()
        XCTAssertTrue(app.buttons["group_create"].waitForExistence(timeout: 20))
        return app
    }

    private func openActivity(_ app: XCUIApplication) {
        tap("group_card_ui-group", app)
        tap("group_tab_1", app)
        tap("周末羽毛球", app)
    }
    private func openActivityMatchSetup(_ app: XCUIApplication, format: String) {
        openActivity(app)
        tap("group_activity_lineup_open", app)
        let start = app.buttons["group_activity_start_1"]
        XCTAssertTrue(start.waitForExistence(timeout: 10), "排阵后的场次要能点「开始记分」")
        XCTAssertTrue(start.isEnabled)
        start.tap()
        XCTAssertTrue(app.descendants(matching: .any)["group_match_setup_summary"].firstMatch.waitForExistence(timeout: 10),
                      "开赛页应使用定稿赛制区")
    }

    private func assertFinalizedSetupControls(_ app: XCUIApplication, sport: String, format: String) {
        let label = "\(sport)/\(format)"
        XCTAssertTrue(app.descendants(matching: .any)["group_match_setup_summary"].firstMatch.exists, "\(label) 缺少规则摘要")
        XCTAssertTrue(app.buttons["match_completion_mode_selector"].exists, "\(label) 缺少经典/打满下拉")
        XCTAssertTrue(app.buttons["group_match_submit"].isEnabled, "\(label) 开始计分不可用")
        // 发球方只保留文字与两侧项目图标。
        XCTAssertTrue(app.staticTexts["发球方"].exists, "\(label) 缺少发球方文字")
        if sport == "tennis" {
            XCTAssertTrue(app.buttons["标准赛制"].exists || app.buttons["常规"].exists, "\(label) 缺少网球赛制切换")
            XCTAssertFalse(app.staticTexts["每局分数"].exists, "网球常规不显示每局分数")
        } else {
            let pointLabel = sport == "pickleball" ? "目标分" : "每局分数"
            XCTAssertTrue(app.staticTexts[pointLabel].exists, "\(label) 缺少 \(pointLabel)")
            if sport == "pickleball" {
                XCTAssertTrue(app.staticTexts["最高分上限"].exists, "匹克球 11 分要能选封顶")
            } else {
                XCTAssertFalse(app.staticTexts["最高分上限"].exists, "\(label) 不显示封顶档位")
            }
        }
        // 席位名称行：单打两行（A1/B1），双打四个位置（A1/A2/B1/B2）。
        let seatIDs = ["group_seat_A1", "group_seat_A2", "group_seat_B1", "group_seat_B2"]
        let visibleSeats = seatIDs.filter { app.descendants(matching: .any)[$0].firstMatch.exists }
        let expectedSeats = format == "singles" ? ["group_seat_A1", "group_seat_B1"] : seatIDs
        XCTAssertEqual(Set(visibleSeats), Set(expectedSeats), "\(label) 席位数量")
        if sport != "tennis" {
            let line = app.staticTexts["group_match_setup_rule_line"].firstMatch
            XCTAssertTrue(line.exists, "\(label) 缺少居中规则摘要")
            XCTAssertTrue(line.label.contains("净胜两分"), line.label)
            if sport != "pickleball" {
                XCTAssertTrue(line.label.contains("每球得分"), line.label)
            }
        }
        // 数字预设是圆角 chip，铅笔 chip 原地变输入框（局数/盘数一定有，网球没有每局分数）。
        XCTAssertTrue(app.buttons["custom_match_sets_button"].exists, "\(label) 缺少局数自定义输入")
        if sport != "tennis" {
            XCTAssertTrue(app.buttons["setup_custom_points_button"].exists
                          || app.buttons["setup_custom_pickleballTarget_button"].exists,
                          "\(label) 缺少分数自定义输入")
        }
    }

    private func revealAboveSubmit(_ element: XCUIElement, in app: XCUIApplication) {
        let footer = app.buttons["group_match_submit"]
        XCTAssertTrue(footer.waitForExistence(timeout: 5))
        for _ in 0..<5 {
            if element.exists, element.isHittable, element.frame.maxY < footer.frame.minY { break }
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(element.isHittable)
        XCTAssertLessThan(element.frame.maxY, footer.frame.minY)
    }

    private func tap(_ identifier: String, _ app: XCUIApplication) {
        let element = app.descendants(matching: .any)[identifier].firstMatch
        if !element.waitForExistence(timeout: 10) || !element.isHittable {
            for _ in 0..<5 where !element.isHittable { app.swipeUp() }
        }
        XCTAssertTrue(element.waitForExistence(timeout: 5), identifier)
        element.tap()
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
