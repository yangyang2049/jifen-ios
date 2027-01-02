import XCTest

// MARK: - iOS 3.7 A 组专项：三人五球同杆多选、花色犯规扣分、黑八 2V2

final class QA37AGroupAUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints",
            "-UITestScreenshotMode", "1",
            "-UITestFakeSession"
        ] + extra
        app.launch()
        self.app = app
        return app
    }

    private func shot(_ name: String) {
        UITestScreenshotStore.capture(app, name: name, testCase: self)
    }

    private func waitID(_ id: String, timeout: TimeInterval = 8) -> Bool {
        app.descendants(matching: .any)[id].firstMatch.waitForExistence(timeout: timeout)
    }

    private func tapID(_ id: String, timeout: TimeInterval = 5, scroll: Bool = false,
                       file: StaticString = #filePath, line: UInt = #line) {
        let element = app.descendants(matching: .any)[id].firstMatch
        if scroll { scrollTo(element) }
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "missing \(id)", file: file, line: line)
        if element.isHittable {
            element.tap()
        } else {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
    }

    private func openFlowLog() {
        XCTAssertTrue(waitID("trio_log_close"), "记录面板未打开")
        tapID("trio_tab_1")
        usleep(400_000)
    }

    private func logContains(_ text: String, timeout: TimeInterval = 4) -> Bool {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.waitForExistence(timeout: timeout)
    }

    private func tapLabel(_ label: String, scroll: Bool = true, timeout: TimeInterval = 6) -> Bool {
        let button = app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
        if scroll { scrollTo(button) } else if !button.waitForExistence(timeout: timeout) { return false }
        guard button.exists, button.isHittable else { return false }
        button.tap()
        return true
    }

    private func scrollTo(_ element: XCUIElement, maxSwipes: Int = 14) {
        var tries = 0
        while !(element.exists && element.isHittable) && tries < maxSwipes {
            app.swipeUp()
            usleep(300_000)
            tries += 1
        }
    }

    private func setSwitch(_ id: String, on: Bool) {
        let sw = app.switches[id]
        scrollTo(sw)
        if sw.exists && sw.isHittable {
            let isOn = (sw.value as? String) == "1"
            if isOn != on { sw.tap(); usleep(300_000) }
        }
    }

    private func openEightBallSetup(_ extra: [String] = []) {
        _ = launch(extra)
        XCTAssertTrue(app.tabBars.buttons["计分"].waitForExistence(timeout: 12))
        app.tabBars.buttons["计分"].tap()
        let entry = app.buttons["scoreboard_catalog_eight_ball"]
        var tries = 0
        while !(entry.exists && entry.isHittable) && tries < 15 {
            app.swipeUp(); usleep(300_000); tries += 1
        }
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "黑八入口缺失")
        entry.tap()
        XCTAssertTrue(app.buttons["开始"].waitForExistence(timeout: 6), "黑八设置未打开")
        usleep(600_000)
    }

    private func startMatch() {
        let start = app.buttons["sports_setup_start"]
        scrollTo(start, maxSwipes: 16)
        XCTAssertTrue(start.isHittable, "开始按钮不可点")
        start.tap()
    }

    private func openMenu() -> Bool {
        let dialog = app.descendants(matching: .any)["scoreboard_menu_dialog"].firstMatch
        if dialog.exists { return true }
        let ack = app.buttons["知道了"].firstMatch
        if ack.exists && ack.isHittable { ack.tap() }
        let menu = app.descendants(matching: .any)["scoreboard_menu_button"].firstMatch
        if !menu.exists || !menu.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.98)).tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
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

    private func closeApp() {
        app?.terminate()
        XCUIDevice.shared.orientation = .portrait
    }

    private func closeLogIfNeeded() {
        let close = app.descendants(matching: .any)["trio_log_close"].firstMatch
        if close.exists && close.isHittable { close.tap(); usleep(300_000) }
    }

    // MARK: - 三人五球：非升序同杆多选、整杆撤销、记录球序

    func test37AFiveBallMultiSelectOrderUndoAndLog() {
        defer { closeApp() }
        openEightBallSetup()
        XCTAssertTrue(tapLabel("三人"))
        XCTAssertTrue(tapLabel("分组五球"))
        shot("qa37a_trio_five_setup")
        scrollTo(app.descendants(matching: .any)["trio_allocation"].firstMatch)
        XCTAssertTrue(tapLabel("随机分组", scroll: false))
        startMatch()
        usleep(1_500_000)
        XCUIDevice.shared.orientation = .landscapeLeft
        usleep(1_500_000)
        XCTAssertTrue(waitID("trio_pot", timeout: 12))
        RunLoop.current.run(until: Date().addingTimeInterval(4))
        shot("qa37a_five_board")

        tapID("trio_pot")
        let picks = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'trio_pick_'"))
        XCTAssertTrue(picks.firstMatch.waitForExistence(timeout: 5), "五球选球弹窗未出现")
        func number(_ element: XCUIElement) -> Int {
            Int(element.identifier.replacingOccurrences(of: "trio_pick_", with: "")) ?? 0
        }
        let ordered = picks.allElementsBoundByIndex.sorted { number($0) < number($1) }
        XCTAssertGreaterThanOrEqual(ordered.count, 2, "同杆多选至少需要两颗可选球")
        let high = ordered.last!
        let low = ordered.first!
        let highNumber = String(number(high))
        let lowNumber = String(number(low))
        // 先选大号再选小号，确认球序按点选顺序保留而不是自动升序。
        high.tap()
        low.tap()
        XCTAssertTrue(high.isSelected && low.isSelected, "两颗球应同时保持选中")
        shot("qa37a_five_multi_selected_desc")
        tapID("trio_confirm_pick")
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        shot("qa37a_five_after_multi_pot")

        tapID("rotation_records")
        openFlowLog()
        let order = "\(highNumber) → \(lowNumber)"
        XCTAssertTrue(logContains(order), "日志应保留非升序球序 \(order)")
        shot("qa37a_five_log_desc")
        closeLogIfNeeded()

        // 整杆撤销后重新按升序选两球。
        XCTAssertTrue(openMenu(), "菜单未打开")
        tapID("scoreboard_menu_action_undo", timeout: 4)
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        shot("qa37a_five_after_undo")
        tapID("trio_pot")
        XCTAssertTrue(picks.firstMatch.waitForExistence(timeout: 5))
        let again = picks.allElementsBoundByIndex.sorted { number($0) < number($1) }
        again.first!.tap()
        again.last!.tap()
        XCTAssertTrue(again.first!.isSelected && again.last!.isSelected)
        shot("qa37a_five_multi_selected_asc")
        tapID("trio_confirm_pick")
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        shot("qa37a_five_after_second_pot")
        tapID("rotation_records")
        openFlowLog()
        let ascOrder = "\(lowNumber) → \(highNumber)"
        XCTAssertTrue(logContains(ascOrder), "撤销后重选应按新顺序记录 \(ascOrder)")
        shot("qa37a_five_log_asc")
    }

    // MARK: - 三人花色计分：犯规扣 0 / 1 / 2 与取消

    func test37ASuitFoulDeductZeroOneTwoAndCancel() {
        defer { closeApp() }
        openEightBallSetup()
        XCTAssertTrue(tapLabel("三人"))
        XCTAssertTrue(tapLabel("花色计分"))
        usleep(500_000)
        shot("qa37a_suit_setup")
        startMatch()
        usleep(1_500_000)
        XCUIDevice.shared.orientation = .landscapeLeft
        usleep(1_500_000)
        XCTAssertTrue(waitID("trio_foul", timeout: 12))
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        shot("qa37a_suit_board")



        // 扣 0 分：弹窗内确认选中态，确认后日志不显示负值。
        tapID("trio_foul")
        XCTAssertTrue(waitID("trio_confirm_foul"))
        tapID("trio_foul_zero")
        XCTAssertTrue(app.buttons["trio_foul_zero"].isSelected, "扣 0 分应高亮")
        shot("qa37a_suit_foul_zero_selected")
        tapID("trio_confirm_foul")
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        shot("qa37a_suit_after_foul_zero")
        tapID("rotation_records")
        openFlowLog()
        XCTAssertTrue(logContains("犯规"))
        XCTAssertFalse(logContains("犯规 -", timeout: 1), "扣 0 分时不应出现负值")
        shot("qa37a_suit_log_zero")
        closeLogIfNeeded()

        // 扣 2 分：日志显示 -2。
        tapID("trio_foul")
        XCTAssertTrue(waitID("trio_confirm_foul"))
        tapID("trio_foul_two")
        XCTAssertTrue(app.buttons["trio_foul_two"].isSelected, "扣 2 分应高亮")
        shot("qa37a_suit_foul_two_selected")
        tapID("trio_confirm_foul")
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        shot("qa37a_suit_after_foul_two")
        tapID("rotation_records")
        openFlowLog()
        XCTAssertTrue(logContains("犯规 -2"), "扣 2 分应显示 -2")
        shot("qa37a_suit_log_two")
        closeLogIfNeeded()

        // 扣 1 分后取消：不新增记录。
        tapID("trio_foul")
        XCTAssertTrue(waitID("trio_confirm_foul"))
        tapID("trio_foul_one")
        XCTAssertTrue(app.buttons["trio_foul_one"].isSelected, "扣 1 分应高亮")
        shot("qa37a_suit_foul_one_selected")
        tapID("trio_foul_cancel")
        RunLoop.current.run(until: Date().addingTimeInterval(0.7))
        XCTAssertFalse(app.buttons["trio_confirm_foul"].exists, "取消后弹窗应关闭")
        shot("qa37a_suit_after_foul_cancel")
        tapID("rotation_records")
        openFlowLog()
        XCTAssertFalse(logContains("犯规 -1", timeout: 1), "取消不应产生 -1 记录")
        shot("qa37a_suit_log_after_cancel")
        closeLogIfNeeded()

        // 结束并核对记录详情（统一结束比赛弹窗）。
        XCTAssertTrue(openMenu())
        tapID("scoreboard_menu_action_finish", timeout: 4)
        XCTAssertTrue(waitID("scoreboard_match_end_dialog"), "结束比赛应出现统一结束弹窗")
        shot("qa37a_suit_finish_confirm")
        tapID("scoreboard_match_end_save")
        XCTAssertTrue(waitID("trio_details"))
        // Names can be restored from the previous setup. Use the two actual leaders.
        let leaders = [0, 2].map { seat in
            let label = app.buttons["rotation_seat_\(seat)"].label
            return String(label.prefix { $0 != "、" && $0 != "," })
        }
        XCTAssertTrue(leaders.allSatisfy { !$0.isEmpty })
        let verdict = leaders.joined(separator: "、") + " 并列第一"
        shot("qa37a_suit_summary")
        tapID("trio_details")
        XCTAssertTrue(app.staticTexts["三人黑八 · 花色计分"].waitForExistence(timeout: 8))
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        shot("qa37a_suit_verdict")
        if app.frame.height < 400 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.64))
                .press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.31)))
        }
        shot("qa37a_suit_detail")
        for (seat, place) in ["1", "3", "1"].enumerated() {
            XCTAssertEqual(app.staticTexts["record_place_\(seat)"].label, place)
        }
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", verdict)).firstMatch.waitForExistence(timeout: 3), "记录详情页并列第一文案应正确渲染选手名而非 %1$s 乱码")
    }

    private func openTrainingScoreboard(sport: String) -> XCUIElement {
        _ = launch()
        let tab = app.tabBars.buttons["计分"]
        XCTAssertTrue(tab.waitForExistence(timeout: 12))
        tab.tap()
        tapID("scoreboard_catalog_\(sport)", scroll: true)
        let start = app.buttons["开始"].firstMatch
        XCTAssertTrue(start.wait(for: \.isHittable, toEqual: true, timeout: 6))
        start.tap()

        let transition = app.descendants(matching: .any)["scoreboard_entry_rotation_transition"].firstMatch
        XCTAssertTrue(transition.waitForNonExistence(timeout: 5), "\(sport) 开赛全屏转场遮罩未消失")

        let stop = app.buttons["training_quick_finish"]
        XCTAssertTrue(stop.waitForExistence(timeout: 8), "\(sport) 快速结束按钮未出现")
        XCTAssertTrue(stop.wait(for: \.isHittable, toEqual: true, timeout: 6), "\(sport) 快速结束按钮不可点击")
        return stop
    }

    private func tapTrainingElement(_ element: XCUIElement, name: String) {
        XCTAssertTrue(element.waitForExistence(timeout: 6), "缺少 \(name)")
        if element.isHittable {
            element.tap()
        } else {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
    }

    private func runFootballShootingTrainingFinishControls() {
        defer { closeApp() }
        let sport = "football_shooting_training"
        let stop = openTrainingScoreboard(sport: sport)

        let madeZone = app.staticTexts["进球"].firstMatch
        XCTAssertTrue(madeZone.waitForExistence(timeout: 6), "射门训练进球分区未出现")
        XCTAssertTrue(app.staticTexts["0%"].firstMatch.waitForExistence(timeout: 4), "射门训练初始进球率应为 0%")
        XCTAssertFalse(app.staticTexts["1"].firstMatch.exists, "射门训练点命中前不应已有 1 计数")

        tapTrainingElement(madeZone, name: "射门训练进球分区")
        XCTAssertTrue(app.staticTexts["1"].firstMatch.waitForExistence(timeout: 4), "射门训练点进球后计数应变为 1")
        XCTAssertTrue(app.staticTexts["100%"].firstMatch.waitForExistence(timeout: 4), "射门训练点进球后进球率应变为 100%")

        shot("\(sport)_stop")
        stop.tap()
        XCTAssertTrue(waitID("scoreboard_match_end_dialog"), "射门训练结束确认弹窗未出现")
        shot("\(sport)_confirm")
    }

    private func runBasketballTrainingFinishControls() {
        defer { closeApp() }
        let sport = "basketball_training"
        let stop = openTrainingScoreboard(sport: sport)

        let madeCount = app.staticTexts["shot_training_made_count"].firstMatch
        let missCount = app.staticTexts["shot_training_miss_count"].firstMatch
        XCTAssertTrue(madeCount.waitForExistence(timeout: 6), "投篮训练命中计数未出现")
        XCTAssertEqual(madeCount.label, "0", "投篮训练初始命中计数应为 0")
        XCTAssertEqual(missCount.label, "0", "投篮训练初始未中计数应为 0")

        let madeZone = app.staticTexts["命中"].firstMatch
        tapTrainingElement(madeZone, name: "投篮训练命中分区")
        XCTAssertTrue(madeCount.wait(for: \.label, toEqual: "1", timeout: 4), "投篮训练点命中后计数应变为 1")
        XCTAssertEqual(missCount.label, "0", "投篮训练点命中后未中计数应保持 0")

        shot("\(sport)_stop")
        stop.tap()
        XCTAssertTrue(waitID("scoreboard_match_end_dialog"), "投篮训练结束确认弹窗未出现")
        shot("\(sport)_confirm")
    }

    func testFootballShootingTrainingFinishControls() {
        runFootballShootingTrainingFinishControls()
    }

    func testBasketballTrainingFinishControls() {
        runBasketballTrainingFinishControls()
    }

    func testTrainingFinishControls() {
        runFootballShootingTrainingFinishControls()
        runBasketballTrainingFinishControls()
    }

    // MARK: - 黑八 2V2

    private func openDoublesSetup(_ extra: [String] = []) {
        openEightBallSetup(extra)
        let doubles = app.segmentedControls.buttons["2V2"].firstMatch
        XCTAssertTrue(doubles.wait(for: \.isHittable, toEqual: true, timeout: 5), "黑八设置应有 2V2")
        doubles.tap()
        usleep(500_000)
    }

    private func choosePairRule(visit: Bool) {
        tapID("pair_rule_button")
        tapID(visit ? "pair_by_visit" : "pair_by_shot", timeout: 4)
        usleep(400_000)
    }

    private func waitForBreakerResult() {
        let result = app.descendants(matching: .any)["pair_breaker_result"].firstMatch
        let deadline = Date().addingTimeInterval(4)
        while !result.exists && Date() < deadline { usleep(60_000) }
        XCTAssertTrue(result.exists)
    }

    private func chooseBasicBreaker(seat: Int = 0) {
        XCTAssertTrue(app.staticTexts["首局谁开球？"].firstMatch.waitForExistence(timeout: 5), "首局开球弹窗标题")
        XCTAssertTrue(app.buttons["pair_breaker_random"].exists, "首局开球弹窗应有「随机」按钮")
        tapID("pair_breaker_seat_\(seat)")
        tapID("pair_breaker_confirm")
        waitForBreakerResult()
        XCTAssertTrue(app.descendants(matching: .any)["pair_breaker_result"].waitForNonExistence(timeout: 3))
    }

    func test37ADoublesManualPerShotAndRecap() {
        defer { closeApp() }
        openDoublesSetup()
        XCTAssertFalse(app.staticTexts["pair_track_quota_hint"].exists)
        if app.buttons["pair_random"].isSelected { tapID("pair_random") }
        choosePairRule(visit: false)
        setSwitch("pair_track_balls", on: false)
        setSwitch("pair_call_black", on: true)
        shot("qa37a_dbl_setup_manual")
        let three = app.buttons.matching(NSPredicate(format: "label == %@", "3")).firstMatch
        scrollTo(three)
        XCTAssertTrue(three.exists, "抢局 3 档位")
        three.tap()
        usleep(300_000)
        // Saved setups can retain a red-to-blue handicap. This scenario starts level.
        let noHandicap = app.buttons["不让"].firstMatch
        scrollTo(noHandicap)
        XCTAssertTrue(noHandicap.isHittable)
        noHandicap.tap()
        shot("qa37a_dbl_setup_manual_ready")
        startMatch()
        usleep(1_500_000)
        XCUIDevice.shared.orientation = .landscapeLeft
        usleep(1_500_000)
        shot("qa37a_dbl_breaker_dialog")
        chooseBasicBreaker(seat: 0)
        shot("qa37a_dbl_board_start")
        XCTAssertEqual(app.staticTexts["pair_score_0"].label, "0")
        XCTAssertEqual(app.staticTexts["pair_score_1"].label, "0")
        XCTAssertFalse(app.staticTexts["pair_baton_hint"].exists, "开球前不应显示队友接杆")

        app.buttons.matching(NSPredicate(format: "label == %@", "进球")).firstMatch.tap()
        usleep(900_000)
        shot("qa37a_dbl_after_pot_baton")
        XCTAssertTrue(app.staticTexts["pair_baton_hint"].exists, "一人一杆进球后应显示队友接杆")
        XCTAssertTrue(app.staticTexts["红A进球 · 红B接杆"].firstMatch.exists, "顶栏应显示红A进球·红B接杆")
        XCTAssertEqual(app.staticTexts["pair_score_0"].label, "0")

        XCTAssertTrue(app.staticTexts["pair_baton_hint"].waitForNonExistence(timeout: 3.5))
        app.buttons.matching(NSPredicate(format: "label == %@", "未进球")).firstMatch.tap()
        usleep(800_000)
        shot("qa37a_dbl_after_miss")
        XCTAssertFalse(app.staticTexts["pair_baton_hint"].exists, "未进换手后不应显示队友接杆")

        let foul = app.buttons.matching(NSPredicate(format: "label == %@", "犯规")).firstMatch
        XCTAssertTrue(foul.waitForExistence(timeout: 3))
        foul.tap()
        usleep(800_000)
        shot("qa37a_dbl_foul_options")
        let freeOpt = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "对方自由球")).firstMatch
        XCTAssertTrue(freeOpt.waitForExistence(timeout: 3))
        freeOpt.tap()
        usleep(800_000)
        shot("qa37a_dbl_after_foul")

        let black = app.buttons.matching(NSPredicate(format: "label == %@", "黑八")).firstMatch
        XCTAssertTrue(black.waitForExistence(timeout: 3))
        black.tap()
        usleep(800_000)
        shot("qa37a_dbl_black_options")
        let winOpt = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "指定袋")).firstMatch
        XCTAssertTrue(winOpt.waitForExistence(timeout: 3), "叫黑八应要求选择正确袋口/错袋")
        winOpt.tap()
        usleep(800_000)
        shot("qa37a_dbl_decision_popup")
        tapID("pair_decision_confirm")
        usleep(900_000)
        shot("qa37a_dbl_after_rack_win")
        XCTAssertEqual(app.staticTexts["pair_score_0"].label, "1", "红队赢下本局后应得 1 分")

        XCTAssertTrue(openMenu(), "菜单未打开")
        shot("qa37a_dbl_menu")
        tapID("scoreboard_menu_action_records", timeout: 4)
        usleep(800_000)
        shot("qa37a_dbl_match_log")
        XCTAssertTrue(app.staticTexts["本场记录"].firstMatch.waitForExistence(timeout: 3))
        tapID("pair_log_close")
        usleep(500_000)

        XCTAssertTrue(openMenu())
        tapID("scoreboard_menu_action_finish", timeout: 4)
        XCTAssertTrue(waitID("scoreboard_match_end_dialog"), "结束比赛应出现统一结束弹窗")
        shot("qa37a_dbl_end_dialog")
        tapID("scoreboard_match_end_save")
        usleep(1_500_000)
        shot("qa37a_dbl_summary")
        XCTAssertTrue(app.buttons["pair_summary_again"].waitForExistence(timeout: 4), "结束面板应显示再来一场")
        tapID("pair_summary_detail")
        usleep(1_500_000)
        shot("qa37a_dbl_record_detail")
        let close = app.buttons["modal_close_button"].firstMatch
        if close.waitForExistence(timeout: 5) { close.tap(); usleep(600_000) }
        tapID("pair_summary_exit")
        usleep(1_200_000)
        shot("qa37a_dbl_after_exit")
    }

    func test37ADoublesDrawAnimation() {
        defer { closeApp() }
        openDoublesSetup()
        if !app.buttons["pair_random"].isSelected { tapID("pair_random") }
        XCTAssertTrue(app.buttons["pair_random"].isSelected)
        setSwitch("pair_track_balls", on: true)
        startMatch()
        tapID("pair_teams_draw")
        let confirm = app.buttons["pair_teams_confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        XCTAssertTrue(confirm.wait(for: \.isEnabled, toEqual: true, timeout: 3))
        shot("pair_drawn")
        tapID("pair_teams_redraw")
        XCTAssertTrue(confirm.wait(for: \.isEnabled, toEqual: true, timeout: 3))
        tapID("pair_teams_confirm")
        tapID("pair_breaker_random")
        waitForBreakerResult()
        shot("pair_draw_result")
        XCTAssertTrue(app.buttons["未进球"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["黑八"].exists)
    }

    func test37ADoublesRandomVisitTrackResume() {
        defer { closeApp() }
        openDoublesSetup()
        if !app.buttons["pair_random"].isSelected { tapID("pair_random") }
        XCTAssertTrue(app.buttons["pair_random"].isSelected)
        usleep(600_000)
        shot("qa37a_dbl_setup_random")
        choosePairRule(visit: true)
        setSwitch("pair_track_balls", on: true)
        let three = app.buttons.matching(NSPredicate(format: "label == %@", "3")).firstMatch
        scrollTo(three)
        XCTAssertTrue(three.exists)
        three.tap()
        usleep(300_000)
        let give = app.buttons.matching(NSPredicate(format: "label == %@", "红让蓝")).firstMatch
        scrollTo(give)
        XCTAssertTrue(give.exists)
        give.tap()
        usleep(500_000)
        let ones = app.buttons.matching(NSPredicate(format: "label == %@", "1"))
        let lastOne = ones.element(boundBy: max(0, ones.count - 1))
        if lastOne.exists && lastOne.isHittable { lastOne.tap() }
        usleep(700_000)
        shot("qa37a_dbl_setup_random_ready")
        startMatch()
        usleep(1_500_000)
        XCUIDevice.shared.orientation = .landscapeLeft
        usleep(1_500_000)
        shot("qa37a_dbl_teams_draw_idle")
        XCTAssertTrue(app.buttons["pair_teams_draw"].waitForExistence(timeout: 5), "随机分组应先抽签")
        tapID("pair_teams_draw")
        XCTAssertTrue(app.buttons["pair_teams_confirm"].wait(for: \.isEnabled, toEqual: true, timeout: 3))
        shot("qa37a_dbl_teams_drawn")
        XCTAssertTrue(app.buttons["pair_teams_confirm"].waitForExistence(timeout: 4))
        tapID("pair_teams_confirm")
        usleep(800_000)
        shot("qa37a_dbl_breaker_after_draw")
        chooseBasicBreaker(seat: 0)
        shot("qa37a_dbl_board_handicap")
        XCTAssertEqual(app.staticTexts["pair_score_1"].label, "1", "红让蓝应让蓝队开局 1 分")
        XCTAssertEqual(app.staticTexts["pair_score_0"].label, "0")

        app.buttons.matching(NSPredicate(format: "label == %@", "进球")).firstMatch.tap()
        usleep(800_000)
        shot("qa37a_dbl_pot_balls_popup")
        XCTAssertTrue(app.buttons["pair_pick_ball_1"].waitForExistence(timeout: 4), "逐杆记录应弹出选球")
        app.buttons["pair_pick_ball_1"].tap()
        tapID("pair_pot_confirm")
        usleep(800_000)
        shot("qa37a_dbl_after_pot_1")
        XCTAssertFalse(app.staticTexts["pair_baton_hint"].exists, "一人一轮进球后由同一球员继续，不应显示队友接杆")

        app.buttons.matching(NSPredicate(format: "label == %@", "进球")).firstMatch.tap()
        usleep(800_000)
        if app.buttons["pair_pick_ball_2"].waitForExistence(timeout: 4) {
            app.buttons["pair_pick_ball_2"].tap()
            tapID("pair_pot_confirm")
        } else {
            let solid = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "全色")).firstMatch
            if solid.exists { solid.tap() }
        }
        usleep(800_000)
        shot("qa37a_dbl_after_pot_2")

        // 逐杆记录下点「犯规」直接进入确认犯规面板（含球台事件与本杆球）。
        let foul = app.buttons.matching(NSPredicate(format: "label == %@", "犯规")).firstMatch
        if foul.waitForExistence(timeout: 3) {
            foul.tap(); usleep(800_000)
            shot("qa37a_dbl_track_foul_options")
            XCTAssertTrue(waitID("pair_foul_confirm", timeout: 5), "逐杆记录下犯规应进入确认犯规面板")
            shot("qa37a_dbl_track_foul_detail_popup")
            let free = app.buttons["pair_penalty_free"]
            let loss = app.buttons["pair_penalty_loss"]
            XCTAssertTrue(free.isSelected && !loss.isSelected)
            XCTAssertEqual(free.frame.maxX, loss.frame.minX, accuracy: 0.5)
            XCTAssertEqual(free.frame.width, loss.frame.width, accuracy: 0.5)
            XCTAssertEqual(free.frame.midY, loss.frame.midY, accuracy: 0.5)
            tapID("pair_penalty_loss")
            XCTAssertTrue(loss.isSelected && !free.isSelected)
            shot("qa37a_dbl_ruling_loss")
            tapID("pair_penalty_free")
            XCTAssertTrue(free.isSelected && !loss.isSelected)
            tapID("pair_reason_open")
            XCTAssertTrue(waitID("pair_reason_push"))
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'pair_reason_' AND identifier != 'pair_reason_open' AND identifier != 'pair_reason_cancel' AND identifier != 'pair_reason_confirm'")).count, 14)
            tapID("pair_reason_push")
            XCTAssertTrue(app.buttons["pair_reason_push"].isSelected)
            tapID("pair_reason_cancel")
            XCTAssertEqual(app.buttons["pair_reason_open"].value as? String, "0")
            tapID("pair_reason_open")
            XCTAssertFalse(app.buttons["pair_reason_push"].isSelected)
            tapID("pair_reason_push")
            shot("qa37a_dbl_foul_reasons")
            tapID("pair_reason_confirm")
            XCTAssertTrue(waitID("pair_foul_confirm"))
            XCTAssertEqual(app.buttons["pair_reason_open"].value as? String, "1")
            shot("qa37a_dbl_foul_return")
            tapID("pair_reason_open")
            XCTAssertTrue(app.buttons["pair_reason_push"].isSelected)
            tapID("pair_reason_cancel")
            tapID("pair_foul_confirm")
            usleep(900_000)
            shot("qa37a_dbl_track_after_foul")
            XCTAssertFalse(app.buttons["pair_foul_confirm"].exists, "确认犯规后弹窗应关闭")
        }

        XCTAssertTrue(openMenu(), "犯规确认后应能打开菜单")
        tapID("scoreboard_menu_action_finish", timeout: 4)
        usleep(800_000)
        shot("qa37a_dbl_end_dialog_pause")
        tapID("scoreboard_match_end_pause")
        usleep(1_500_000)
        shot("qa37a_dbl_after_pause_exit")
        app.terminate()
        XCUIDevice.shared.orientation = .portrait

        // 重启并从记录页续赛。
        let app2 = launch()
        XCTAssertTrue(app2.tabBars.buttons["记录"].waitForExistence(timeout: 10))
        app2.tabBars.buttons["记录"].tap()
        usleep(1_200_000)
        shot("qa37a_dbl_records_tab")
        let row = app2.buttons["record_row_eight_ball"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "记录页应有黑八 2V2 未完成草稿")
        row.tap()
        usleep(1_200_000)
        shot("qa37a_dbl_draft_detail")
        let cont = app2.buttons["继续原场"]
        XCTAssertTrue(cont.waitForExistence(timeout: 5), "草稿详情应有继续原场入口")
        cont.tap()
        usleep(1_500_000)
        XCUIDevice.shared.orientation = .landscapeLeft
        usleep(1_500_000)
        shot("qa37a_dbl_resumed_board")
        XCTAssertTrue(app2.staticTexts["pair_score_1"].waitForExistence(timeout: 6), "续赛后应回到双打计分板")
        XCTAssertEqual(app2.staticTexts["pair_score_1"].label, "1", "续赛后蓝队让局 1 分应保留")
        XCTAssertTrue(app2.descendants(matching: .any)["pair_top_pill"].firstMatch.exists, "续赛后应保留计时/局数顶栏")
    }

    func test37ADoublesTrackingIsFreeAndOptional() {
        defer { closeApp() }
        openDoublesSetup()
        let sw = app.switches["pair_track_balls"]
        scrollTo(sw)
        XCTAssertTrue(sw.isEnabled)
        XCTAssertFalse(app.staticTexts["pair_track_quota_hint"].exists)
        XCTAssertTrue(app.buttons["pair_track_balls_help"].exists)
        setSwitch("pair_track_balls", on: false)
        setSwitch("pair_track_balls", on: true)
        shot("qa37a_dbl_track_free")
    }
}
