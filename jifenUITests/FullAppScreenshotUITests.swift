import XCTest

/// 全页面截图 UI 测试：覆盖 Tab、全部计分板、计时面板、工具、二三级页面。
/// iPhone / iPad 截图带设备前缀，通过显式输出目录写入托管测试批次。
/// 横屏计分/计时页每次结束后 terminate+relaunch，避免方向锁导致后续导航失败。
final class FullAppScreenshotUITests: XCTestCase {
    private var app: XCUIApplication!
    private var testLocaleLanguage = "zh-Hans"

    private let scoreboards: [(id: String, label: String)] = [
        ("pingpong", "乒乓球"),
        ("badminton", "羽毛球"),
        ("tennis", "网球"),
        ("pickleball", "匹克球"),
        ("football", "足球"),
        ("basketball", "篮球"),
        ("three_basketball", "三人篮球"),
        ("volleyball", "排球"),
        ("beach_volleyball", "沙滩排球"),
        ("air_volleyball", "气排球"),
        ("archery", "射箭"),
        ("boxing", "拳击"),
        ("billiards", "普通台球"),
        ("eight_ball", "黑八"),
        ("nine_ball", "追分"),
        ("snooker", "斯诺克"),
        ("doudizhu", "斗地主"),
        ("guandan", "掼蛋"),
        ("shengji", "升级"),
        ("uno", "UNO"),
        ("foosball", "桌上足球"),
        ("simpleScore", "简单计分"),
        ("multiScoreboard", "多人计分"),
    ]

    private let timers: [(id: String, label: String, needsSetup: Bool)] = [
        ("go", "围棋", true),
        ("xiangqi", "象棋", true),
        ("chess", "国际象棋", true),
        ("checkers", "国际跳棋", true),
        ("cube", "魔方", false),
        ("stopwatch", "秒表", false),
        ("timeout", "倒计时", false),
    ]

    private let tools: [(id: String, label: String)] = [
        ("flip_coin", "抛硬币"),
        ("dice", "骰子"),
        ("whistle", "哨子"),
        ("random_team", "随机分组"),
        ("red_yellow_card", "红黄牌"),
        ("fullscreen_barrage", "全屏弹幕"),
        ("points_table", "积分表"),
        ("time", "翻页时钟"),
        ("aa_calculator", "AA计算器"),
        ("ten_second", "掐秒挑战"),
    ]

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    private var isDuoWalkthrough: Bool {
        ProcessInfo.processInfo.environment["DUO_CHAPTER"] != nil
    }

    private var gestureSurface: XCUIElement {
        isDuoWalkthrough ? app.windows.firstMatch : app
    }

    private var fullScoreboardCatalog: [(id: String, label: String)] {
        scoreboards + [
            ("shuttlecock", "毽球"), ("squash", "壁球"),
            ("soft_tennis", "软式网球"), ("padel", "板式网球"),
            ("football_5v5", "五人制足球"), ("basketball_training", "投篮训练")
        ]
    }

    /// Host-selected chapters retain the real navigation and produce a video
    /// plus explicit-display screenshots, including secondary and modal pages.
    func testWalkDuoReviewChapter() throws {
        guard let chapter = ProcessInfo.processInfo.environment["DUO_CHAPTER"] else {
            throw XCTSkip("Requires the host walkthrough recorder")
        }
        switch chapter {
        case "home":
            captureTabRootsAndHomeSecondary()
            captureScheduleFlow()
        case "scoreboards": captureDuoScoreboards()
        case "chrome-safety": captureDuoChromeSafety()
        case "content-width": captureDuoContentWidths()
        case "timers": captureAllTimers()
        case "tools": captureAllTools()
        case "me":
            captureMeSecondaryPages()
            for (identifier, name) in [
                ("settings_membership_entry", "45_membership"),
                ("settings_account_entry", "46_login"),
                ("settings_feedback_entry", "47_feedback")
            ] {
                // 走访录制需要拍到中文面板的账号密码登录页，用开关强制显示该测试通道。
                relaunch(extraArguments: ["-UITestShowPasswordLogin"])
                XCTAssertTrue(selectTab("我的"))
                let entry = app.descendants(matching: .any)[identifier].firstMatch
                if entry.waitForExistence(timeout: 3), entry.isHittable {
                    entry.tap()
                    snap(name)
                    if name == "46_login" {
                        XCTAssertTrue(tapFirstExisting(["账号密码登录"]))
                        XCTAssertTrue(app.buttons["password_login_submit"].firstMatch.waitForExistence(timeout: 4))
                        snap("46_login_password_form")
                    }
                } else { XCTFail("Unavailable entry: \(identifier)") }
            }
        case "me-forms": captureDuoMeForms()
        case "account":
            relaunch(extraArguments: ["-UITestFakeSession"])
            XCTAssertTrue(selectTab("我的"))
            let account = app.descendants(matching: .any)["settings_account_entry"].firstMatch
            XCTAssertTrue(account.waitForExistence(timeout: 5))
            account.tap()
            snap("account_01_fixture_profile")
            swipePage(up: true)
            snap("account_02_fixture_profile_lower")
            swipePage(up: false)
            let avatar = app.buttons["profile_avatar_edit_button"].firstMatch
            if avatar.exists, avatar.isHittable {
                avatar.tap()
                snap("account_03_avatar_source_choices")
            }
        case "connection":
            relaunch()
            XCTAssertTrue(selectTab("首页"))
            XCTAssertTrue(tapContaining("投屏与同步"))
            snap("connection_01_overview")
            swipePage(up: true)
            snap("connection_02_lower_options")
        case "schedules": captureDuoScheduleDetails()
        case "records": captureDuoRecords()
        case "record-actions": captureDuoRecordActions()
        case "record-tail": captureDuoRecordTails()
        case "variants": testCapturePrioritySportsVariants()
        case "styles": testAuditAllScoreboardEditingSurfaces()
        default: XCTFail("Unknown walkthrough chapter: \(chapter)")
        }
    }

    private func captureDuoContentWidths() {
        continueAfterFailure = false
        relaunch(extraArguments: ["-UITestRecordFixtures"])
        for (tab, name) in [("首页", "home"), ("记录", "records"), ("计分", "score"), ("计时", "timer"), ("我的", "me")] {
            XCTAssertTrue(selectTab(tab))
            snap("width_01_tab_" + name)
            if tab == "计分" || tab == "计时" || tab == "我的" {
                swipePage(up: true)
                snap("width_02_tab_" + name + "_lower")
                swipePage(up: false)
            }
        }
        // Inspect the actual tool-list destination, also used by Home navigation.
        relaunch(extraArguments: ["-UITestOpenTools"], waitForTabBar: false)
        XCTAssertTrue(app.navigationBars["工具"].waitForExistence(timeout: 8))
        snap("width_03_tools_list")
        for (identifier, title, name) in [
            ("settings_scoreboard_entry", "计分设置", "scoreboard_settings"),
            ("settings_faq_entry", "常见问题", "faq"),
            ("settings_about_entry", "关于我们", "about")
        ] {
            relaunch()
            XCTAssertTrue(selectTab("我的"))
            tapSettingsEntry(identifier, fallback: title)
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
            snap("width_04_" + name)
            swipePage(up: true)
            snap("width_05_" + name + "_lower")
        }
        for (title, name) in [("常用名称", "common_names"), ("常用地点", "common_places")] {
            relaunch()
            XCTAssertTrue(tapContaining(title))
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
            snap("width_06_" + name)
        }
        relaunch(extraArguments: ["-UITestFakeSession"])
        XCTAssertTrue(selectTab("我的"))
        app.descendants(matching: .any)["settings_account_entry"].firstMatch.tap()
        XCTAssertTrue(app.buttons["profile_avatar_edit_button"].waitForExistence(timeout: 5))
        snap("width_07_account_profile")
    }

    /// Seven independent top-control implementations plus every legacy panel.
    /// Exercise ordinary score editing separately from the V2 style editor.
    private func captureDuoChromeSafety() {
        continueAfterFailure = false
        let ids = ["pingpong", "football", "eight_ball", "tennis", "basketball",
                   "three_basketball", "doudizhu", "nine_ball", "uno", "multiScoreboard"]
        let filter = ProcessInfo.processInfo.environment["DUO_ITEMS"]?.split(separator: ",").map(String.init)
        for id in ids where filter == nil || filter!.contains(id) {
            guard let item = fullScoreboardCatalog.first(where: { $0.id == id }) else { XCTFail(id); return }
            guard openPriorityScoreboardSetup(id: id, label: item.label), tapStart() else {
                XCTFail("Cannot open " + id); return
            }
            let back = app.buttons["scoreboard_back_button"].firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 8))
            if app.staticTexts["横屏体验更佳"].exists {
                app.buttons["保持当前方向"].firstMatch.tap()
            }
            snap("chrome_\(id)_01_board")
            if id == "nine_ball" {
                guard let done = openNineBallScoreEditorFromMenu() else { return }
                snap("chrome_\(id)_02_score_editing")
                done.tap()
                snap("chrome_\(id)_03_score_edit_finished")
            } else if !["uno", "multiScoreboard"].contains(id) {
                let editID = id == "tennis" ? "tennis_scoreboard_edit_button" : "scoreboard_edit_button"
                let edit = app.buttons[editID].firstMatch
                guard edit.waitForExistence(timeout: 5), edit.isHittable, edit.isEnabled else {
                    XCTFail("Ordinary score edit is unreachable: " + id); return
                }
                let original = edit.frame
                let menu = app.buttons["scoreboard_menu_button"].firstMatch
                XCTAssertTrue(menu.exists && menu.isHittable)
                XCTAssertEqual(original.midX, menu.frame.midX, accuracy: 1)
                if ProcessInfo.processInfo.environment["DUO_POSE"] == "unfolded" {
                    XCTAssertLessThan(original.maxY, menu.frame.minY - 7, "Inner Edit must be above Menu")
                    XCTAssertGreaterThan(original.minY, app.windows.firstMatch.frame.midY)
                } else {
                    XCTAssertLessThan(original.midY, app.windows.firstMatch.frame.midY, "Outer and ordinary devices retain top Edit")
                }
                XCTAssertTrue(app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1).contains(original))
                edit.tap()
                // The action label proves this is score editing, not style editing.
                XCTAssertEqual(edit.label, "完成")
                snap("chrome_\(id)_02_score_editing")
                XCTAssertTrue(edit.exists && edit.isHittable)
                XCTAssertEqual(edit.frame.minX, original.minX, accuracy: 1)
                XCTAssertEqual(edit.frame.minY, original.minY, accuracy: 1)
                edit.tap()
                XCTAssertEqual(edit.label, "编辑")
                snap("chrome_\(id)_03_score_edit_finished")
            }
            guard openPriorityScoreboardMenu() else { XCTFail("Missing menu " + id); return }
            XCTAssertTrue(app.descendants(matching: .any)["scoreboard_menu_action_displaySettings"].firstMatch.exists)
            snap("chrome_\(id)_04_menu")
            let settings = app.descendants(matching: .any)["scoreboard_menu_action_displaySettings"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 3) && settings.isHittable)
            settings.tap()
            let hint = app.buttons["知道了"].firstMatch
            if hint.waitForExistence(timeout: 0.4), hint.isHittable { hint.tap() }
            if ["nine_ball", "uno", "multiScoreboard"].contains(id) {
                let panel = app.descendants(matching: .any)["scoreboard_display_settings_panel"].firstMatch
                XCTAssertTrue(panel.waitForExistence(timeout: 4))
                let cancel = app.buttons["取消"].firstMatch
                let apply = app.buttons["应用"].firstMatch
                XCTAssertTrue(cancel.isHittable && apply.isHittable)
                snap("chrome_\(id)_05_legacy_style_panel")
                cancel.tap()
                XCTAssertTrue(panel.waitForNonExistence(timeout: 4))
                XCTAssertTrue(openPriorityScoreboardMenu())
                app.descendants(matching: .any)["scoreboard_menu_action_displaySettings"].firstMatch.tap()
                XCTAssertTrue(panel.waitForExistence(timeout: 4) && apply.isHittable)
                apply.tap()
                XCTAssertTrue(panel.waitForNonExistence(timeout: 4))
                snap("chrome_\(id)_06_legacy_style_applied")
            } else {
                let confirm = app.buttons["确认样式编辑"].firstMatch
                let exit = app.buttons["退出样式编辑"].firstMatch
                XCTAssertTrue(confirm.waitForExistence(timeout: 4) && confirm.isHittable && exit.isHittable)
                snap("chrome_\(id)_05_v2_style_confirmation")
                exit.tap()
            }
        }
    }

    private func captureDuoScoreboards() {
        let filter = ProcessInfo.processInfo.environment["DUO_ITEMS"]?.split(separator: ",").map(String.init)
        for item in fullScoreboardCatalog where filter == nil || filter!.contains(item.id) {
            XCTContext.runActivity(named: "Duo \(item.id)") { _ in
                guard openPriorityScoreboardSetup(id: item.id, label: item.label) else {
                    XCTFail("Missing catalog setup \(item.id)"); return
                }
                if app.segmentedControls["singles_doubles_picker"].exists {
                    XCTAssertTrue(selectSinglesDoublesMode(doubles: false))
                }
                snap("walk_\(item.id)_01_setup")
                guard tapStart() else { XCTFail("Cannot start \(item.id)"); return }
                let back = app.descendants(matching: .any)["scoreboard_back_button"].firstMatch
                XCTAssertTrue(back.waitForExistence(timeout: 8), "Missing scoreboard \(item.id)")
                snap("walk_\(item.id)_02_board")
                guard openPriorityScoreboardMenu() else {
                    XCTFail("Missing menu \(item.id)"); return
                }
                snap("walk_\(item.id)_03_menu")
                let settings = app.descendants(matching: .any)["scoreboard_menu_action_displaySettings"].firstMatch
                if settings.exists, settings.isHittable {
                    settings.tap()
                    let hint = app.buttons["知道了"].firstMatch
                    if hint.waitForExistence(timeout: 0.5), hint.isHittable { hint.tap() }
                    snap("walk_\(item.id)_04_style")
                    let score = app.descendants(matching: .any)["style_element_mainScore_side_left"].firstMatch
                    if score.exists, score.isHittable {
                        score.tap()
                        snap("walk_\(item.id)_05_typography")
                        let close = app.buttons["完成当前面板"].firstMatch
                        if close.exists, close.isHittable { close.tap() }
                    }
                    let palette = app.buttons["样式与颜色"].firstMatch
                    if palette.exists, palette.isHittable {
                        palette.tap()
                        snap("walk_\(item.id)_06_palette")
                    }
                }
            }
        }
    }

    private func captureDuoRecords() {
        // Inject data into the real store, then enter each detail from Records.
        // Do not use -UITestRecordDetail, which replaces the app's root view.
        relaunch(extraArguments: ["-UITestRecordFixtures"])
        XCTAssertTrue(selectTab("记录"))
        snap("records_01_populated_list")
        let filter = ProcessInfo.processInfo.environment["DUO_ITEMS"]?.split(separator: ",").map(String.init)
        for item in fullScoreboardCatalog where filter == nil || filter!.contains(item.id) {
            let recordID = ["archery": "archery_dual", "simpleScore": "simple_score", "multiScoreboard": "multi_scoreboard"][item.id] ?? item.id
            let identifier = "record_row_\(recordID)"
            scrollUntilExists(identifier: identifier)
            let row = app.descendants(matching: .any)[identifier].firstMatch
            guard row.exists, row.isHittable else {
                XCTFail("Missing real record row \(item.id)"); continue
            }
            row.tap()
            let again = app.buttons["再来一场"].firstMatch
            XCTAssertTrue(again.waitForExistence(timeout: 5), "Missing detail \(item.id)")
            snap("record_\(item.id)_01_detail")
            swipePage(up: true)
            snap("record_\(item.id)_02_lower")
            let timeline = app.buttons["明细"].firstMatch
            if timeline.exists, timeline.isHittable {
                timeline.tap()
                snap("record_\(item.id)_03_timeline")
            }
            navigateBack()
        }
    }

    /// Check the end of the longest sample timeline and the chase-score variant.
    private func captureDuoRecordTails() {
        for game in ["pingpong", "nine_ball"] {
            relaunch(extraArguments: ["-UITestRecordFixtures"])
            XCTAssertTrue(selectTab("记录"))
            let identifier = "record_row_" + game
            scrollUntilExists(identifier: identifier)
            let row = app.descendants(matching: .any)[identifier].firstMatch
            XCTAssertTrue(row.exists && row.isHittable)
            guard row.exists, row.isHittable else { continue }
            row.tap()
            XCTAssertTrue(app.buttons["再来一场"].firstMatch.waitForExistence(timeout: 5))
            let timeline = app.buttons["明细"].firstMatch
            for _ in 0..<5 where !timeline.isHittable { swipePage(up: true) }
            XCTAssertTrue(timeline.exists && timeline.isHittable)
            guard timeline.exists, timeline.isHittable else { continue }
            timeline.tap()
            snap("record_tail_" + game + "_01_timeline_top")
            let ending = app.staticTexts["比赛结束"].firstMatch
            for _ in 0..<20 where !ending.isHittable { swipePage(up: true) }
            XCTAssertTrue(ending.exists && ending.isHittable, "Timeline ending must be reachable: " + game)
            snap("record_tail_" + game + "_02_timeline_ending")
        }
    }

    private func captureDuoRecordActions() {
        relaunch(extraArguments: ["-UITestRecordFixtures"])
        XCTAssertTrue(selectTab("记录"))
        app.buttons["更多"].firstMatch.tap()
        XCTAssertTrue(tapFirstExisting(["筛选"]))
        snap("records_actions_01_filters")
        dismissDialog()
        scrollUntilExists(identifier: "record_row_basketball")
        let row = app.descendants(matching: .any)["record_row_basketball"].firstMatch
        XCTAssertTrue(row.exists && row.isHittable)
        row.tap()
        XCTAssertTrue(app.buttons["再来一场"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(tapContaining("笔记"))
        snap("records_actions_02_note_menu")
        XCTAssertTrue(tapFirstExisting(["文字笔记"]))
        XCTAssertTrue(app.textViews.firstMatch.waitForExistence(timeout: 5))
        snap("records_actions_03_text_note_editor")
        let close = app.buttons["modal_close_button"].firstMatch
        if close.exists, close.isHittable { close.tap() }

        relaunch(extraArguments: ["-UITestRecordFixtures"])
        XCTAssertTrue(selectTab("记录"))
        scrollUntilExists(identifier: "record_row_basketball")
        app.descendants(matching: .any)["record_row_basketball"].firstMatch.tap()
        XCTAssertTrue(app.buttons["再来一场"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["再来一场"].firstMatch.tap()
        snap("records_actions_04_play_again_setup")
    }

    /// Run once per Device Hub pose; fold/unfold is controlled on the host.
    /// Use a fresh simulator so the root captures don't depend on an account.
    func testCaptureFoldableWindowLayouts() {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        let pose = environment["DUO_POSE"] ?? environment["TEST_RUNNER_DUO_POSE"] ?? "current"
        relaunch(orientation: nil)
        for (tab, name) in [
            ("首页", "home"), ("记录", "records"), ("计时", "timer"),
            ("我的", "me"), ("计分", "score")
        ] {
            XCTAssertTrue(selectTab(tab), "Missing tab in \(pose): \(tab)")
            if name == "timer" {
                XCTAssertTrue(app.descendants(matching: .any)["timer_dest_stopwatch"].firstMatch.waitForExistence(timeout: 5))
            }
            snapFoldable("duo_\(pose)_\(name)")
        }
        let badminton = app.descendants(matching: .any)["scoreboard_catalog_badminton"].firstMatch
        XCTAssertTrue(badminton.waitForExistence(timeout: 5))
        badminton.tap()
        let title = app.staticTexts["sports_setup_title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        for label in ["开始", "取消"] {
            let button = app.buttons[label].firstMatch
            XCTAssertTrue(button.isHittable, "Setup action unreachable in \(pose): \(label)")
            XCTAssertTrue(app.frame.insetBy(dx: -1, dy: -1).contains(button.frame))
        }
        snapFoldable("duo_\(pose)_badminton_setup")
        let hierarchy = XCTAttachment(string: "App frame: \(app.frame)\n" + app.debugDescription)
        hierarchy.name = "duo_\(pose)_setup_hierarchy"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
        relaunch(extraArguments: ["-UITestOpenTools"], waitForTabBar: false, orientation: nil)
        XCTAssertTrue(app.navigationBars["工具"].waitForExistence(timeout: 8))
        snapFoldable("duo_\(pose)_tools")
    }

    /// The host changes Device Hub's pose at each logged checkpoint.
    func testFoldableDraftAndScoreSurviveLiveResize() throws {
        let environment = ProcessInfo.processInfo.environment
        guard (environment["DUO_LIVE_RESIZE"] ?? environment["TEST_RUNNER_DUO_LIVE_RESIZE"]) == "1" else {
            throw XCTSkip("Requires host-controlled fold/unfold checkpoints")
        }
        continueAfterFailure = false
        relaunch()
        XCTAssertTrue(selectTab("计分"))
        let badminton = app.descendants(matching: .any)["scoreboard_catalog_badminton"].firstMatch
        XCTAssertTrue(badminton.waitForExistence(timeout: 5))
        badminton.tap()
        let mode = app.segmentedControls["singles_doubles_picker"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        mode.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap()
        let selectedMode = mode.value as? String
        XCTAssertEqual(selectedMode, "双打")
        XCTAssertGreaterThanOrEqual(app.textFields.count, 4)
        snapFoldable("duo_live_doubles_before")
        for step in 1...2 {
            waitForHostResize(checkpoint: "draft_\(step)")
            XCTAssertEqual(mode.value as? String, selectedMode, "Resize reset the setup draft")
            XCTAssertGreaterThanOrEqual(app.textFields.count, 4)
            XCTAssertTrue(app.buttons["开始"].firstMatch.isHittable)
            snapFoldable("duo_live_doubles_after_\(step)")
        }
        XCTAssertTrue(tapStart())
        XCTAssertTrue(app.buttons["scoreboard_menu_button"].waitForExistence(timeout: 8))
        let score = app.staticTexts["rally_doubles_score_left"]
        XCTAssertTrue(score.waitForExistence(timeout: 3))
        for points in 1...3 {
            score.tap()
            let updated = expectation(for: NSPredicate(format: "label == %@", String(points)), evaluatedWith: score)
            wait(for: [updated], timeout: 3)
            RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        }
        XCTAssertEqual(score.label, "3")
        snapFoldable("duo_live_score_before")
        for step in 1...2 {
            waitForHostResize(checkpoint: "score_\(step)")
            XCTAssertEqual(score.label, "3", "Resize reset the live score")
            snapFoldable("duo_live_score_after_\(step)")
            let menu = app.buttons["scoreboard_menu_button"]
            let reachable = expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: menu)
            wait(for: [reachable], timeout: 5)
        }
    }

    func testReleaseMultiScoreFirstTouch() {
        continueAfterFailure = false
        openReleaseMultiScoreboard()
        let score = releaseMultiScore(0)
        let center = score.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        assertReleaseMultiScore("0", at: 0)

        score.tap()
        assertReleaseMultiScore("1", at: 0)
        center.press(forDuration: 0.05, thenDragTo: center.withOffset(CGVector(dx: 0, dy: -85)))
        assertReleaseMultiScore("2", at: 0)
        center.press(forDuration: 0.05, thenDragTo: center.withOffset(CGVector(dx: 0, dy: 85)))
        assertReleaseMultiScore("1", at: 0)
        assertReleaseMultiScore("0", at: 1)

        XCTAssertTrue(openPriorityScoreboardMenu())
        XCTAssertFalse(app.buttons["scoreboard_menu_action_roster"].exists)
        let close = app.descendants(matching: .any)["scoreboard_menu_close_button"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 3) && close.isHittable)
        close.tap()
        assertReleaseMultiScore("1", at: 0)
        score.tap()
        assertReleaseMultiScore("2", at: 0)
    }

    func testReleaseMultiScorePaging() {
        continueAfterFailure = false
        openReleaseMultiScoreboard(paged: true)
        let next = app.buttons["multi_score_next_page"].firstMatch
        let previous = app.buttons["multi_score_previous_page"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 8) && next.isHittable)

        XCTAssertTrue(openPriorityScoreboardMenu())
        XCTAssertTrue(app.buttons["scoreboard_menu_action_roster"].waitForExistence(timeout: 3))
        app.buttons["scoreboard_menu_close_button"].firstMatch.tap()

        let firstPage = (0..<50).prefix { releaseMultiScore($0).isHittable }
        guard let bottomPlayer = firstPage.last, bottomPlayer > 0, bottomPlayer < 49 else {
            XCTFail("Expected a full first page and at least one subsequent page")
            return
        }
        let nextPlayer = bottomPlayer + 1
        releaseMultiScore(bottomPlayer).tap()
        assertReleaseMultiScore("1", at: bottomPlayer)
        assertReleaseMultiScore("0", at: 0)

        next.tap()
        assertReleaseMultiScore("0", at: nextPlayer)
        releaseMultiScore(nextPlayer).tap()
        assertReleaseMultiScore("1", at: nextPlayer)
        previous.tap()
        assertReleaseMultiScore("1", at: bottomPlayer)
        assertReleaseMultiScore("0", at: 0)
        next.tap()
        assertReleaseMultiScore("1", at: nextPlayer)
    }

    func testReleaseMultiScoreDoubleExit() {
        continueAfterFailure = false
        openReleaseMultiScoreboard()
        let surface = app.windows.firstMatch
        for (startX, endX) in [(0.004, 0.4), (0.996, 0.6)] {
            let start = surface.coordinate(withNormalizedOffset: CGVector(dx: startX, dy: 0.52))
            let end = surface.coordinate(withNormalizedOffset: CGVector(dx: endX, dy: 0.52))
            start.press(forDuration: 0.05, thenDragTo: end)
            assertReleaseMultiScore("0", at: 0)
        }

        let back = app.buttons["scoreboard_back_button"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 4) && back.isHittable)
        back.tap()
        XCTAssertTrue(releaseMultiScore(0).exists, "A single back must keep the scoreboard open")
        RunLoop.current.run(until: Date().addingTimeInterval(2.25))
        back.doubleTap()
        let scoreCatalog = app.descendants(matching: .any)["scoreboard_catalog_multiScoreboard"].firstMatch
        XCTAssertTrue(scoreCatalog.waitForExistence(timeout: 8), "Confirmation must return to the score catalog")
        XCTAssertFalse(releaseMultiScore(0).exists)
        XCTAssertEqual(app.state, .runningForeground)
    }

    private func openReleaseMultiScoreboard(paged: Bool = false) {
        XCTAssertTrue(openPriorityScoreboardSetup(
            id: "multiScoreboard",
            label: "多人计分",
            extraArguments: ["-multi_scoreboard_use_landscape_layout", "NO", "-scoreboard_double_tap_subtract", "NO"]
        ))
        let four = app.buttons["setup_multi_count_4"].firstMatch
        XCTAssertTrue(four.waitForExistence(timeout: 5) && four.isHittable)
        four.tap()
        if paged {
            app.buttons["setup_multi_count_custom"].firstMatch.tap()
            let fifty = app.buttons["setup_multi_quick_count_50"].firstMatch
            XCTAssertTrue(fifty.waitForExistence(timeout: 4) && fifty.isHittable)
            fifty.tap()
        }
        XCTAssertTrue(tapStart())
        XCTAssertTrue(releaseMultiScore(0).waitForExistence(timeout: 8))
    }

    private func releaseMultiScore(_ index: Int) -> XCUIElement {
        app.staticTexts["multi_score_value_\(index)"].firstMatch
    }

    private func assertReleaseMultiScore(_ value: String, at index: Int, file: StaticString = #filePath, line: UInt = #line) {
        let score = releaseMultiScore(index)
        XCTAssertTrue(score.waitForExistence(timeout: 4), "Missing player \(index + 1)", file: file, line: line)
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", value), object: score)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 4), .completed,
                       "Player \(index + 1) should score \(value), got \(score.label)", file: file, line: line)
    }

    /// Start with Device Hub Open; capture real surfaces despite stale AX frames.
    func testDuoMultiScoreFiftyPlayerPortraitScoreVisibility() throws {
        let environment = ProcessInfo.processInfo.environment
        guard (environment["DUO_SAFEAREA_REGRESSION"] ?? environment["TEST_RUNNER_DUO_SAFEAREA_REGRESSION"]) == "1" else {
            throw XCTSkip("Requires explicit Duo API-driven regression and host screenshots")
        }
        continueAfterFailure = false
        defer { app?.terminate() }
        XCTAssertTrue(openPriorityScoreboardSetup(id: "multiScoreboard", label: "多人计分",
                                                  extraArguments: ["-multi_scoreboard_use_landscape_layout", "YES"]))
        let four = app.buttons["setup_multi_count_4"].firstMatch
        XCTAssertTrue(four.waitForExistence(timeout: 4) && four.isHittable)
        four.tap()
        let custom = app.buttons["setup_multi_count_custom"].firstMatch
        XCTAssertTrue(custom.waitForExistence(timeout: 4) && custom.isHittable)
        custom.tap()
        let fifty = app.buttons["setup_multi_quick_count_50"].firstMatch
        XCTAssertTrue(fifty.waitForExistence(timeout: 4) && fifty.isHittable)
        fifty.tap()
        XCTAssertTrue(tapStart())

        func score(_ index: Int) -> XCUIElement {
            app.windows.firstMatch.staticTexts["multi_score_value_\(index)"].firstMatch
        }
        XCTAssertTrue(score(0).waitForExistence(timeout: 8) && score(0).isHittable)
        score(0).tap()
        let pointAdded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "1"), object: score(0))
        XCTAssertEqual(XCTWaiter.wait(for: [pointAdded], timeout: 4), .completed)

        for step in 0..<3 {
            XCTAssertTrue(openPriorityScoreboardMenu())
            app.buttons["scoreboard_menu_action_layout"].firstMatch.tap()
            let targetPortrait = step.isMultiple(of: 2)
            XCUIDevice.shared.orientation = targetPortrait ? .portrait : .landscapeRight
            RunLoop.current.run(until: Date().addingTimeInterval(0.8))
            // Duo's AX window can retain the previous dimensions. The host
            // captures the explicit inner display; inspect its real pixels.
            snapFoldable("duo_fixed_multi_\(targetPortrait ? "portrait" : "landscape")_\(step)_open")
            for index in 0..<4 {
                XCTAssertTrue(score(index).waitForExistence(timeout: 4) && score(index).isHittable)
                XCTAssertGreaterThanOrEqual(score(index).frame.height, 24, "First-row score must not collapse")
                print("DUO_SCORE_FRAME step=\(step) index=\(index) label=\(score(index).label) frame=\(score(index).frame)")
            }
            XCTAssertEqual(score(0).label, "1", "Layout changes must retain the score")
        }
        let next = app.windows.firstMatch.buttons["multi_score_next_page"].firstMatch
        for _ in 0..<7 where next.isEnabled {
            next.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        XCTAssertFalse(next.isEnabled)
        XCTAssertTrue(score(49).exists && score(49).isHittable)
        snapFoldable("duo_fixed_multi_last_page_open")
        let previous = app.windows.firstMatch.buttons["multi_score_previous_page"].firstMatch
        for _ in 0..<7 where previous.isEnabled {
            previous.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        XCTAssertEqual(score(0).label, "1")
        if (environment["DUO_LIVE_RESIZE"] ?? environment["TEST_RUNNER_DUO_LIVE_RESIZE"]) == "1" {
            for checkpoint in ["multi341_fixed_closed", "multi341_fixed_open"] {
                waitForHostResize(checkpoint: checkpoint)
                XCTAssertEqual(score(0).label, "1", "Folding must retain the score")
                for index in 0..<4 {
                    XCTAssertTrue(score(index).exists && score(index).isHittable)
                    XCTAssertGreaterThanOrEqual(score(index).frame.height, 24)
                }
                snapFoldable("duo_fixed_\(checkpoint)")
            }
        }
    }

    /// Start with Device Hub Closed. The host opens/closes the same running app
    /// at the four named checkpoints; no relaunch occurs between either pair.
    func testFoldable341BasketballTimingAndScoreSurviveLiveResize() throws {
        let environment = ProcessInfo.processInfo.environment
        guard (environment["DUO_LIVE_RESIZE"] ?? environment["TEST_RUNNER_DUO_LIVE_RESIZE"]) == "1" else {
            throw XCTSkip("Requires host-controlled fold/unfold checkpoints")
        }
        continueAfterFailure = false
        defer { app?.terminate() }
        configureBasketballPreMatchTiming()

        func assertTimingDraft() {
            let window = app.windows.firstMatch
            XCTAssertTrue(window.buttons["20"].firstMatch.exists)
            XCTAssertTrue(window.buttons["3"].firstMatch.exists)
            XCTAssertTrue(window.buttons["开始"].firstMatch.isHittable)
            XCTAssertTrue(window.buttons["取消"].firstMatch.isHittable)
        }
        assertTimingDraft()
        snapFoldable("duo_341_basketball_setup_closed_before")
        for checkpoint in ["basket341_setup_open", "basket341_setup_closed"] {
            waitForHostResize(checkpoint: checkpoint)
            assertTimingDraft()
            snapFoldable("duo_341_\(checkpoint)")
        }
        app.windows.firstMatch.buttons["开始"].firstMatch.tap()
        XCTAssertTrue(waitForPriorityScoreboard())
        let addTwo = try XCTUnwrap(app.windows.firstMatch.buttons.matching(NSPredicate(format: "label == %@", "+2"))
            .allElementsBoundByIndex.filter { $0.isHittable }.min { $0.frame.minX < $1.frame.minX })
        addTwo.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        addTwo.tap()

        func assertLiveTimingAndScore() {
            let window = app.windows.firstMatch
            let clock = window.descendants(matching: .any)["basketball_game_clock"].firstMatch
            XCTAssertTrue(clock.waitForExistence(timeout: 4) && clock.isHittable)
            XCTAssertTrue(clock.label.contains("20:00"), "Resize changed the pre-match configured clock: \(clock.label)")
            XCTAssertTrue(window.staticTexts.matching(NSPredicate(format: "label == %@", "4")).allElementsBoundByIndex.contains { $0.isHittable })
            XCTAssertTrue(window.buttons["basketball_clock_toggle"].firstMatch.isHittable)
            revealScoreboardChrome(fromLeftCorner: false)
            let edit = window.buttons["scoreboard_edit_button"].firstMatch
            XCTAssertTrue(edit.waitForExistence(timeout: 4) && edit.isHittable)
            edit.tap()
            XCTAssertFalse(window.buttons["修改时长"].exists, "In-game editing must not change period or overtime durations")
            XCTAssertFalse(window.staticTexts["每节时长（分钟）"].exists)
            edit.tap()
        }
        assertLiveTimingAndScore()
        snapFoldable("duo_341_basketball_score_closed_before")
        for checkpoint in ["basket341_score_open", "basket341_score_closed"] {
            waitForHostResize(checkpoint: checkpoint)
            assertLiveTimingAndScore()
            snapFoldable("duo_341_\(checkpoint)")
        }
    }

    private func waitForHostResize(checkpoint: String) {
        if checkpoint.contains("341") {
            let expectsOpen = checkpoint.hasSuffix("_open")
            let expectsClosed = checkpoint.hasSuffix("_closed")
            guard expectsOpen || expectsClosed else {
                XCTFail("Missing explicit Open/Closed resize target: \(checkpoint)")
                return
            }

            func valid(_ size: CGSize) -> Bool {
                size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0
            }

            func currentWindowSize() -> CGSize? {
                // Re-query the real window every sample: Duo's app.frame may
                // transiently retain the other display's geometry after folding.
                let first = app.windows.firstMatch
                let firstSize = first.exists ? first.frame.size : .zero
                if valid(firstSize), first.isHittable { return firstSize }
                for window in app.windows.allElementsBoundByIndex where window.isHittable {
                    let size = window.frame.size
                    if valid(size) { return size }
                }
                return valid(firstSize) ? firstSize : nil
            }

            func logFrames(_ phase: String) {
                print("DUO_RESIZE_\(phase) \(checkpoint) app=\(app.frame)")
                for (index, window) in app.windows.allElementsBoundByIndex.enumerated() {
                    print("DUO_WINDOW \(checkpoint) \(index) \(window.frame) hittable=\(window.isHittable)")
                }
            }

            guard let original = currentWindowSize() else {
                logFrames("INVALID_WINDOW")
                XCTFail("No valid window before live resize: \(checkpoint)")
                return
            }
            print("DUO_RESIZE_READY \(checkpoint) window=\(original) app=\(app.frame.size)")
            let deadline = ProcessInfo.processInfo.systemUptime + 90
            var candidate: CGSize?
            var stableSince: TimeInterval?
            var lastLoggedSize: CGSize?
            while ProcessInfo.processInfo.systemUptime < deadline {
                let current = currentWindowSize()
                if current != lastLoggedSize {
                    print("DUO_RESIZE_SAMPLE \(checkpoint) window=\(String(describing: current)) app=\(app.frame.size)")
                    lastLoggedSize = current
                }
                let now = ProcessInfo.processInfo.systemUptime
                if let current,
                   (expectsOpen ? min(current.width, current.height) >= 600 : min(current.width, current.height) < 600),
                   abs(current.width - original.width) > 30 || abs(current.height - original.height) > 30 {
                    if candidate == current, let stableSince {
                        if now - stableSince >= 2 {
                            print("DUO_RESIZE_DONE \(checkpoint) window=\(current) stableSeconds=\(now - stableSince)")
                            logFrames("FRAMES")
                            return
                        }
                    } else {
                        candidate = current
                        stableSince = now
                    }
                } else {
                    candidate = nil
                    stableSince = nil
                }
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            logFrames("TIMEOUT")
            XCTFail("Live resize never reached a different, stable \(expectsOpen ? "Open" : "Closed") window for two seconds: \(checkpoint)")
            return
        }
        let original = app.frame.size
        print("DUO_RESIZE_READY \(checkpoint) \(original)")
        let changed = expectation(for: NSPredicate { [weak self] _, _ in
            guard let size = self?.app.frame.size else { return false }
            return abs(size.width - original.width) > 30 || abs(size.height - original.height) > 30
        }, evaluatedWith: app)
        wait(for: [changed], timeout: 90)
        var previous = app.frame.size
        var stableSamples = 0
        for _ in 0..<15 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            let current = app.frame.size
            stableSamples = current == previous ? stableSamples + 1 : 0
            previous = current
            if stableSamples >= 3 { break }
        }
        print("DUO_RESIZE_DONE \(checkpoint) \(app.frame.size)")
    }

    private func snapFoldable(_ name: String) {
        // The current Xcode screenshot service returns black pixels on Duo's
        // inner display. Let the host capture the explicit active display.
        if ProcessInfo.processInfo.environment["DUO_HOST_CAPTURE"] == "1" {
            let marker = FileManager.default.temporaryDirectory.appendingPathComponent("duo-capture.json")
            var size = app.frame.size
            var metadata: [String: Any] = ["name": name, "width": size.width, "height": size.height]
            if isDuoWalkthrough { metadata["hierarchy"] = app.debugDescription }
            do {
                try JSONSerialization.data(withJSONObject: metadata).write(to: marker, options: .atomic)
            } catch {
                XCTFail("Cannot request host screenshot: \(error)")
                return
            }
            let deadline = Date().addingTimeInterval(90)
            while FileManager.default.fileExists(atPath: marker.path), Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.1))
                let current = app.frame.size
                if current != size {
                    size = current
                    let update: [String: Any] = ["name": name, "width": size.width, "height": size.height]
                    try? JSONSerialization.data(withJSONObject: update).write(to: marker, options: .atomic)
                }
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path), "Host screenshot timed out: \(name)")
        } else {
            UITestScreenshotStore.capture(app, name: name, testCase: self)
        }
    }

    func testCaptureFullAppScreenshots() throws {
        UITestScreenshotStore.resetOutputDirectory()
        defer {
            let count = UITestScreenshotStore.writtenFileCount()
            writeManifest(count: count)
        }

        captureTabRootsAndHomeSecondary()
        captureAllScoreboards()
        captureAllTimers()
        captureAllTools()
        captureMeSecondaryPages()
        captureScheduleFlow()
        captureRecordsAndLocalSync()

        // Check named pages, rather than an old total that included the removed local-sync page.
        var required = [
            "01_tab_home", "02_tab_records", "03_tab_score", "04_tab_timer", "05_tab_me",
            "06_home_new_game_dialog", "07_home_common_names", "07b_home_common_names_add",
            "08_home_common_places", "09_home_quick_start_edit", "30_tools_list",
            "40_me_root", "41_me_scoreboard_settings", "42_me_appearance", "43_me_faq", "44_me_about",
            "50_schedule_list", "51_schedule_create", "60_records_root"
        ]
        for (index, item) in fullScoreboardCatalog.enumerated() {
            required += [String(format: "10_%02d_setup_%@", index + 1, item.id), String(format: "11_%02d_board_%@", index + 1, item.id)]
        }
        for (index, item) in timers.enumerated() {
            if item.needsSetup { required.append(String(format: "20_%02d_timer_setup_%@", index + 1, item.id)) }
            required.append(String(format: "21_%02d_timer_%@", index + 1, item.id))
        }
        for (index, item) in tools.enumerated() { required.append(String(format: "31_%02d_tool_%@", index + 1, item.id)) }
        for name in required {
            let file = UITestScreenshotStore.outputDirectory.appendingPathComponent("\(UITestScreenshotStore.devicePrefix)_\(name).png")
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "Required UI page not captured: \(name)")
        }
    }

    /// 复核小字号、透明图层和自绘控件。使用应用内外观设置，避免修改模拟器的系统主题。
    func testCaptureAppearanceControls() {
        continueAfterFailure = false
        for mode in ["light", "dark"] {
            let args = ["-jifen-v2.appAppearanceMode", mode, "-UITestSportsVoiceMissing"]
            relaunch(extraArguments: args + ["-UITestOpenTimer"], waitForTabBar: false)
            let cube = app.descendants(matching: .any)["timer_dest_cube"].firstMatch
            XCTAssertTrue(cube.waitForExistence(timeout: 8))
            cube.tap()
            let confirm = app.buttons["确认"].firstMatch
            if confirm.waitForExistence(timeout: 3) { confirm.tap() }
            snap("appearance_\(mode)_cube")

            relaunch(extraArguments: args + ["-UITestOpenTools"], waitForTabBar: false)
            let random = app.descendants(matching: .any)["tool_card_random_team"].firstMatch
            XCTAssertTrue(random.waitForExistence(timeout: 8))
            random.tap()
            let pairing = app.buttons["配对"].firstMatch
            XCTAssertTrue(pairing.waitForExistence(timeout: 5))
            pairing.tap()
            XCTAssertTrue(app.descendants(matching: .any)["random_team_pair_cell_3"].waitForExistence(timeout: 5))
            snap("appearance_\(mode)_pairing")

            relaunch(extraArguments: args + ["-UITestOpenTools"], waitForTabBar: false)
            let coin = app.descendants(matching: .any)["tool_card_flip_coin"].firstMatch
            XCTAssertTrue(coin.waitForExistence(timeout: 8))
            coin.tap()
            snap("appearance_\(mode)_coin", settle: 5)
        }
        captureScheduleFlow()
    }

    func testCaptureMeSecondaryScreenshots() {
        captureMeSecondaryPages()
        for name in [
            "40_me_root",
            "41_me_scoreboard_settings",
            "42_me_appearance",
            "43_me_faq",
            "44_me_about"
        ] {
            let url = UITestScreenshotStore.outputDirectory
                .appendingPathComponent("\(UITestScreenshotStore.devicePrefix)_\(name).png")
            XCTAssertTrue(
                FileManager.default.fileExists(atPath: url.path),
                "Expected focused Me screenshot: \(url.lastPathComponent)"
            )
        }
    }

    /// Focused, repeatable source captures for the simplified-Chinese App Store art.
    func testCaptureAppStoreSourceScreenshots() {
        relaunch()
        XCTAssertTrue(selectTab("计分"))
        snap("marketing_sports")

        XCTAssertTrue(openPriorityScoreboardSetup(id: "badminton", label: "羽毛球"))
        snap("marketing_badminton_setup")

        XCTAssertTrue(openPriorityScoreboardSetup(id: "basketball", label: "篮球"))
        XCTAssertTrue(tapStart())
        if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeRight }
        snap("marketing_basketball")

        relaunch()
        XCTAssertTrue(selectTab("计时"))
        let go = app.descendants(matching: .any)["timer_dest_go"]
        XCTAssertTrue(go.waitForExistence(timeout: 4))
        go.tap()
        XCTAssertTrue(tapStart())
        if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeLeft }
        snap("marketing_go_timer")
    }

    /// 商店拼贴素材:各运动界面带真实比赛数据(排球/斯诺克/象棋/围棋/UNO/篮球)。
    /// 篮球放最后:它会留下进行中的比赛,干扰后续项目的页面查询。
    func testCaptureMarketingDataScreenshots() {
        captureVolleyballData()
        captureSnookerData()
        captureChessTimerData()
        captureGoTimerData()
        captureUnoRecordData()
        captureBasketballData()
    }

    private func captureVolleyballData() {
        relaunch()
        guard openSportAndStart(id: "volleyball", label: "排球") else { return }
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        // 竖屏下左右半场点按计分(布局对称无歧义),再转横屏截图
        scoreRallySide(left: true, times: 25)
        scoreRallySide(left: false, times: 23)
        if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeLeft }
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        snap("marketing_volleyball_data", settle: 0.5)
    }

    private func captureSnookerData() {
        relaunch()
        guard openSportAndStart(id: "snooker", label: "斯诺克") else { return }
        if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeLeft }
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        // 用球值按钮组合真实比分:红球连击 + 彩球,换手后再打
        scoreSnookerBall(1, times: 12)
        scoreSnookerBall(5, times: 4)
        scoreSnookerBall(3, times: 2)
        tapSnookerHandover()
        scoreSnookerBall(1, times: 9)
        scoreSnookerBall(4, times: 3)
        scoreSnookerBall(7, times: 1)
        snap("marketing_snooker_data", settle: 0.5)
    }

    private func captureChessTimerData() {
        relaunch()
        guard selectTab("计时") else { return }
        scrollUntilExists(identifier: "timer_dest_xiangqi")
        app.descendants(matching: .any)["timer_dest_xiangqi"].firstMatch.tap()
        guard tapStart() else { return }
        if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeLeft }
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        ensureBoardTimerStarted()
        RunLoop.current.run(until: Date().addingTimeInterval(20))
        tapBoardTimerPlayer("2")
        RunLoop.current.run(until: Date().addingTimeInterval(9))
        tapBoardTimerPlayer("1")
        RunLoop.current.run(until: Date().addingTimeInterval(12))
        snap("marketing_xiangqi_data", settle: 0.4)
    }

    private func captureGoTimerData() {
        relaunch()
        guard selectTab("计时") else { return }
        scrollUntilExists(identifier: "timer_dest_go")
        app.descendants(matching: .any)["timer_dest_go"].firstMatch.tap()
        guard tapStart() else { return }
        if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeLeft }
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        ensureBoardTimerStarted()
        RunLoop.current.run(until: Date().addingTimeInterval(30))
        snap("marketing_go_data", settle: 0.4)
    }

    /// 棋类计时:横屏下若仍在设置页(开始按钮还在),再点一次开始
    private func ensureBoardTimerStarted() {
        let startButton = app.buttons["开始"]
        if startButton.exists, startButton.isHittable {
            startButton.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        }
    }

    private func captureUnoRecordData() {
        relaunch(extraArguments: ["-UITestRecordFixtures", "-UITestRecordDetail", "uno"])
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        snap("marketing_uno_data", settle: 0.6)
    }

    private func captureBasketballData() {
        relaunch()
        guard openSportAndStart(id: "basketball", label: "篮球") else { return }
        if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeRight }
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        revealScoreboardChrome(fromLeftCorner: true)
        scoreBasketballPoints(left: true, points: 58)
        scoreBasketballPoints(left: false, points: 49)
        snap("marketing_basketball_data", settle: 0.5)
    }

    // MARK: - 商店源图（en / zh-Hans 两个包共用同一条链路）

    /// 一个语言包的差异点只有：界面语言、Setup 用哪个项目、几组人名、快照名前缀。
    /// 比分与时钟两端完全一致，两个包讲的是同一批对局。
    private struct StorePack {
        let locale: UITestLocale.Configuration
        let prefix: String
        let padPrefix: String
        let setupSportID: String
        let duel: [String]
        let teams: [String]
        let uno: [String]
        let multi: [String]

        /// 人名一律走启动参数注入：CJK 用 typeText 打不出来，
        /// 而且折叠线以下的输入框 isHittable 是概率性的，注入没有这两个坑。
        func names(_ values: [String]) -> [String] {
            var arguments: [String] = []
            for (index, value) in values.enumerated() {
                arguments += ["-UITestSetupName\(index + 1)", value]
            }
            return arguments
        }
    }

    private static let englishStorePack = StorePack(
        locale: UITestLocale.en,
        prefix: "marketing_en_",
        padPrefix: "marketing_pad_en_",
        setupSportID: "tennis",
        duel: ["Sam", "Steven"],
        teams: ["Home", "Away"],
        uno: ["Emma", "Liam", "Mia", "Noah"],
        multi: ["Alex", "Jordan", "Mia", "Sofia"]
    )

    private static let chineseStorePack = StorePack(
        locale: UITestLocale.zhHans,
        prefix: "marketing_zh_",
        padPrefix: "marketing_pad_zh_",
        setupSportID: "badminton",
        duel: ["陈明", "李华"],
        teams: ["主队", "客队"],
        uno: ["陈明", "李华", "王芳", "张伟"],
        multi: ["赵磊", "孙倩", "周涛", "吴敏"]
    )

    /// 篮球放最后：它会留下一场进行中的比赛，干扰后续项目的页面查询。
    func testCaptureAppStoreSourceScreenshotsEnglish() {
        captureStoreScreenshots(Self.englishStorePack)
    }

    func testCaptureAppStoreSourceScreenshotsChinese() {
        captureStoreScreenshots(Self.chineseStorePack)
    }

    private func captureStoreScreenshots(_ pack: StorePack) {
        captureStoreRecordDetail(pack)
        captureStoreSetup(pack)
        captureStoreVolleyball(pack)
        captureStoreSnooker(pack)
        captureStoreUnoLive(pack)
        captureStoreMultiLive(pack)
        captureStoreBoardTimer(pack, timerID: "chess", snapSuffix: "chess", firstWait: 19, secondWait: 41)
        captureStoreBoardTimer(pack, timerID: "go", snapSuffix: "go", firstWait: 45, secondWait: 30)
        captureStoreBasketball(pack)
    }

    private func captureStoreRecordDetail(_ pack: StorePack) {
        relaunch(
            extraArguments: [
                "-UITestRecordFixtures", "-UITestRecordDetail", "pingpong",
                "-UITestRecordTeamName1", pack.duel[0], "-UITestRecordTeamName2", pack.duel[1]
            ],
            locale: pack.locale,
            waitForTabBar: false
        )
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        snap(pack.prefix + "record_detail", settle: 0.8)
    }

    private func captureStoreSetup(_ pack: StorePack) {
        relaunch(extraArguments: pack.names(pack.duel), locale: pack.locale)
        guard openCatalogEntry(pack.setupSportID) else { return }
        snap(pack.prefix + "\(pack.setupSportID)_setup", settle: 0.6)
    }

    private func captureStoreVolleyball(_ pack: StorePack) {
        relaunch(extraArguments: pack.names(pack.teams), locale: pack.locale)
        guard openCatalogEntry("volleyball"), tapStart() else { return }
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        // 24:23 局点，比分会随每一分变化，比整数局分更像在打
        scoreRallySide(left: true, times: 24)
        scoreRallySide(left: false, times: 23)
        if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeLeft }
        snap(pack.prefix + "volleyball", settle: 0.6)
    }

    private func captureStoreSnooker(_ pack: StorePack) {
        relaunch(extraArguments: pack.names(pack.duel), locale: pack.locale)
        guard openCatalogEntry("snooker"), tapStart() else { return }
        if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeLeft }
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        scoreSnookerBall(1, times: 12)
        scoreSnookerBall(5, times: 4)
        scoreSnookerBall(3, times: 2)
        tapSnookerHandover()
        scoreSnookerBall(1, times: 9)
        scoreSnookerBall(4, times: 3)
        scoreSnookerBall(7, times: 1)
        snap(pack.prefix + "snooker", settle: 0.5)
    }

    /// UNO 用实时计分板（横屏布局是默认），比记录页更像"正在打"，也不用改夹具数据
    private func captureStoreUnoLive(_ pack: StorePack) {
        relaunch(extraArguments: pack.names(pack.uno), locale: pack.locale)
        guard openCatalogEntry("uno"), tapStart() else { return }
        if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeLeft }
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        scoreUnoRound(player: pack.uno[0], points: 236)
        scoreUnoRound(player: pack.uno[1], points: 187)
        scoreUnoRound(player: pack.uno[2], points: 312)
        scoreUnoRound(player: pack.uno[3], points: 149)
        snap(pack.prefix + "uno", settle: 0.6)
    }

    private func captureStoreMultiLive(_ pack: StorePack) {
        relaunch(extraArguments: pack.names(pack.multi), locale: pack.locale)
        guard openCatalogEntry("multiScoreboard"), tapStart() else { return }
        if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeLeft }
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        tapMultiScoreCell(player: pack.multi[0], times: 12)
        tapMultiScoreCell(player: pack.multi[1], times: 8)
        tapMultiScoreCell(player: pack.multi[2], times: 15)
        tapMultiScoreCell(player: pack.multi[3], times: 3)
        snap(pack.prefix + "multi", settle: 0.6)
    }

    private func captureStoreBoardTimer(_ pack: StorePack, timerID: String, snapSuffix: String, firstWait: TimeInterval, secondWait: TimeInterval) {
        relaunch(locale: pack.locale)
        guard selectTab("计时") else { return }
        scrollUntilExists(identifier: "timer_dest_\(timerID)")
        let entry = app.descendants(matching: .any)["timer_dest_\(timerID)"].firstMatch
        guard entry.waitForExistence(timeout: 4), entry.isHittable else { return }
        entry.tap()
        guard tapStart() else { return }
        if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeLeft }
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        ensureStoreBoardTimerStarted()
        // 两边都真实走过时间,读秒数才对得上;计时器只认"点自己这侧交权",
        // 所以要按当前行棋方(第 1 手)那侧,钟才会换到对面走
        RunLoop.current.run(until: Date().addingTimeInterval(firstWait))
        tapBoardTimerPlayer("1")
        RunLoop.current.run(until: Date().addingTimeInterval(secondWait))
        snap(pack.prefix + snapSuffix, settle: 0.4)
    }

    private func captureStoreBasketball(_ pack: StorePack) {
        relaunch(extraArguments: pack.names(pack.teams), locale: pack.locale)
        guard openCatalogEntry("basketball"), tapStart() else { return }
        if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeRight }
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        revealScoreboardChrome(fromLeftCorner: true)
        scoreBasketballPoints(left: true, points: 71)
        scoreBasketballPoints(left: false, points: 68)
        // 71:68 只可能出现在末节:先把节次真切到 Q4,再让比赛时钟真实走一段
        selectBasketballPeriod("Q4")
        let clock = app.descendants(matching: .any)["basketball_clock_toggle"]
        if clock.waitForExistence(timeout: 2), clock.isHittable {
            clock.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(20))
            clock.tap()
        }
        snap(pack.prefix + "basketball", settle: 0.5)
    }

    // MARK: - iPad 商店源图（横屏 2752×2064，en / zh-Hans 各一套）

    /// iPad 的卖点全在宽度上：Home 双列、记分牌按视口自缩放、记录详情限宽 920 的图表。
    /// 统一横屏还顺带避开了"始终横屏"一次性提示——那个弹窗只在竖屏进记分牌时弹。
    /// 比分与人名沿用两个手机包同一批数据，三个包讲的是同一场球。
    func testCaptureAppStoreSourceScreenshotsEnglishIPad() {
        capturePadScreenshots(Self.englishStorePack)
    }

    func testCaptureAppStoreSourceScreenshotsChineseIPad() {
        capturePadScreenshots(Self.chineseStorePack)
    }

    private func capturePadScreenshots(_ pack: StorePack) {
        capturePadHome(pack)
        capturePadRecordDetail(pack)
        capturePadSetup(pack)
        capturePadSnooker(pack)
        capturePadBasketball(pack)
    }

    /// Home 在 iPad 是唯一有真结构差异的页（宽 ≥768 才双列），所以要带夹具让右列有内容
    private func capturePadHome(_ pack: StorePack) {
        relaunch(
            extraArguments: [
                "-UITestRecordFixtures",
                "-UITestRecordTeamName1", pack.duel[0],
                "-UITestRecordTeamName2", pack.duel[1]
            ],
            locale: pack.locale,
            orientation: .landscapeLeft
        )
        guard selectTab("首页") else { return }
        snap(pack.padPrefix + "home", settle: 1.0)
    }

    private func capturePadRecordDetail(_ pack: StorePack) {
        relaunch(
            extraArguments: [
                "-UITestRecordFixtures", "-UITestRecordDetail", "pingpong",
                "-UITestRecordTeamName1", pack.duel[0], "-UITestRecordTeamName2", pack.duel[1]
            ],
            locale: pack.locale,
            waitForTabBar: false,
            orientation: .landscapeLeft
        )
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        snap(pack.padPrefix + "record_detail", settle: 0.8)
    }

    private func capturePadSetup(_ pack: StorePack) {
        relaunch(
            extraArguments: pack.names(pack.duel),
            locale: pack.locale,
            orientation: .landscapeLeft
        )
        guard openCatalogEntry(pack.setupSportID) else { return }
        snap(pack.padPrefix + "\(pack.setupSportID)_setup", settle: 0.6)
    }

    private func capturePadSnooker(_ pack: StorePack) {
        relaunch(
            extraArguments: pack.names(pack.duel),
            locale: pack.locale,
            orientation: .landscapeLeft
        )
        guard openCatalogEntry("snooker"), tapStart() else { return }
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        scoreSnookerBall(1, times: 12)
        scoreSnookerBall(5, times: 4)
        scoreSnookerBall(3, times: 2)
        tapSnookerHandover()
        scoreSnookerBall(1, times: 9)
        scoreSnookerBall(4, times: 3)
        scoreSnookerBall(7, times: 1)
        snap(pack.padPrefix + "snooker", settle: 0.5)
    }

    private func capturePadBasketball(_ pack: StorePack) {
        relaunch(
            extraArguments: pack.names(pack.teams),
            locale: pack.locale,
            orientation: .landscapeLeft
        )
        guard openCatalogEntry("basketball"), tapStart() else { return }
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        revealScoreboardChrome(fromLeftCorner: true)
        scoreBasketballPoints(left: true, points: 71)
        scoreBasketballPoints(left: false, points: 68)
        selectBasketballPeriod("Q4")
        let clock = app.descendants(matching: .any)["basketball_clock_toggle"]
        if clock.waitForExistence(timeout: 2), clock.isHittable {
            clock.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(20))
            clock.tap()
        }
        revealScoreboardChrome(fromLeftCorner: true)
        snap(pack.padPrefix + "basketball", settle: 0.5)
    }

    /// 篮球:点节次胶囊开选择器,选到指定节
    private func selectBasketballPeriod(_ period: String) {
        let chip = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Q")).firstMatch
        guard chip.waitForExistence(timeout: 2), chip.isHittable else { return }
        chip.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        let option = app.buttons.matching(NSPredicate(format: "label == %@", period)).firstMatch
        guard option.waitForExistence(timeout: 2), option.isHittable else { return }
        option.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
    }

    /// 打开计分目录里某项目的赛前设置（只开弹窗，不点开始）
    private func openCatalogEntry(_ id: String) -> Bool {
        guard selectTab("计分") else { return false }
        scrollUntilExists(identifier: "scoreboard_catalog_\(id)")
        let card = app.descendants(matching: .any)["scoreboard_catalog_\(id)"]
        guard card.waitForExistence(timeout: 3), card.isHittable else { return false }
        card.tap()
        return true
    }

    /// UNO：点玩家格开结算面板 → 数字牌合计 → 键盘"完成"收起 → 确认记分
    private func scoreUnoRound(player: String, points: Int) {
        let cell = participantCell(named: player)
        guard cell.waitForExistence(timeout: 3), cell.isHittable else { return }
        cell.tap()
        let field = app.textFields.firstMatch
        guard field.waitForExistence(timeout: 3), field.isHittable else { return }
        field.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        field.typeText(String(points))
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        tapFirstExisting(["Done", "完成"])
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        _ = tapFirstExisting(["Confirm score", "确认记分"])
    }

    /// 同一个按钮在两种语言下有两个文案；先判存在再点，别用 tapContaining（它会为找不到的按钮反复滑动）
    @discardableResult
    private func tapFirstExisting(_ labels: [String]) -> Bool {
        for label in labels {
            let button = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
            if button.waitForExistence(timeout: 1.2), button.isHittable {
                button.tap()
                return true
            }
        }
        return false
    }

    /// 多人记分：单击玩家格 +1，间隔要大于 0.24s 的双击窗口，否则会走减分
    private func tapMultiScoreCell(player: String, times: Int) {
        let cell = participantCell(named: player)
        guard cell.waitForExistence(timeout: 3), cell.isHittable else { return }
        for _ in 0..<times {
            cell.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        }
    }

    /// 玩家格上的名字：SwiftUI 可能暴露成 staticText，也可能整格并成一个 button
    private func participantCell(named name: String) -> XCUIElement {
        let text = app.staticTexts.matching(NSPredicate(format: "label == %@", name)).firstMatch
        if text.waitForExistence(timeout: 1.2) { return text }
        return app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    /// 棋类计时：横屏后若仍停在设置页，再点一次开始
    private func ensureStoreBoardTimerStarted() {
        for label in ["开始", "Start"] {
            let button = app.buttons[label]
            if button.exists, button.isHittable {
                button.tap()
                RunLoop.current.run(until: Date().addingTimeInterval(0.8))
                return
            }
        }
    }

    /// 打开某运动的赛前设置并点开始;失败返回 false,由调用方跳过
    private func openSportAndStart(id: String, label: String) -> Bool {
        guard selectTab("计分") else { return false }
        scrollUntilExists(identifier: "scoreboard_catalog_\(id)")
        let card = app.descendants(matching: .any)["scoreboard_catalog_\(id)"]
        if card.waitForExistence(timeout: 3), card.isHittable {
            card.tap()
        } else {
            let byLabel = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
            guard byLabel.waitForExistence(timeout: 3), byLabel.isHittable else { return false }
            byLabel.tap()
        }
        return tapStart()
    }

    /// 排球/斯诺克等点按计分板:点按对应半场 +1
    private func scoreRallySide(left: Bool, times: Int) {
        for _ in 0..<times {
            gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.25 : 0.75, dy: 0.5)).tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
    }

    /// 斯诺克:点按球值按钮计分(红1/黄2/绿3/棕4/蓝5/粉6/黑7)
    private func scoreSnookerBall(_ points: Int, times: Int) {
        let ball = app.descendants(matching: .any)["snooker_ball_\(points)"]
        guard ball.waitForExistence(timeout: 3), ball.isHittable else { return }
        for _ in 0..<times {
            ball.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.12))
        }
    }

    /// 斯诺克:换手(切换击球方)
    private func tapSnookerHandover() {
        let handover = app.descendants(matching: .any)["snooker_action_handover"]
        if handover.waitForExistence(timeout: 2), handover.isHittable {
            handover.tap()
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
    }

    /// 篮球:按半场缓存 +3/+2/+1 按钮引用后连点,组合出目标比分
    private func scoreBasketballPoints(left: Bool, points: Int) {
        var remaining = points
        for value in [3, 2, 1] {
            let matches = app.buttons.matching(NSPredicate(format: "label == %@", "+\(value)")).allElementsBoundByIndex
            let target = matches.first { $0.isHittable && (left ? $0.frame.midX < app.frame.midX : $0.frame.midX > app.frame.midX) }
            guard let target else { continue }
            while remaining >= value {
                target.tap()
                remaining -= value
                RunLoop.current.run(until: Date().addingTimeInterval(0.08))
            }
        }
    }

    /// 双人计时器:点按某侧切换计时权
    private func tapBoardTimerPlayer(_ playerID: String) {
        let player = app.descendants(matching: .any)["board_timer_player_\(playerID)"]
        if player.waitForExistence(timeout: 2), player.isHittable {
            player.tap()
        } else {
            gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: playerID == "1" ? 0.25 : 0.75, dy: 0.5)).tap()
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
    }

    /// 重点项目截图矩阵：四种球类分别覆盖单打/双打，并补齐掼蛋的真实操作状态。
    /// 每个场景都保留设置、初始计分板、操作后和菜单 Overlay 四张截图，方便人工复核。
    func testCapturePrioritySportsVariants() {
        let variants: [(id: String, label: String, doubles: Bool)] = [
            ("pingpong", "乒乓球", false),
            ("pingpong", "乒乓球", true),
            ("badminton", "羽毛球", false),
            ("badminton", "羽毛球", true),
            ("tennis", "网球", false),
            ("tennis", "网球", true),
            ("pickleball", "匹克球", false),
            ("pickleball", "匹克球", true),
        ]

        // Singles already have setup/board/menu/style coverage in the catalog
        // chapters; the Duo review adds the distinct doubles layouts here.
        for (offset, variant) in variants.enumerated() where !isDuoWalkthrough || variant.doubles {
            let index = offset + 1
            let mode = variant.doubles ? "doubles" : "singles"
            XCTContext.runActivity(named: "Priority \(variant.id) \(mode)") { _ in
                XCTAssertTrue(openPriorityScoreboardSetup(id: variant.id, label: variant.label))
                XCTAssertTrue(
                    selectSinglesDoublesMode(doubles: variant.doubles),
                    "Cannot select \(mode) for \(variant.id)"
                )
                snap(String(format: "70_%02d_setup_%@_%@", index, variant.id, mode), settle: 0.5)

                XCTAssertTrue(tapStart(), "Start button not found for \(variant.id) \(mode)")
                XCTAssertTrue(waitForPriorityScoreboard(), "Scoreboard did not open for \(variant.id) \(mode)")

                if variant.doubles {
                    assertDoublesPlayersVisible(for: variant.id)
                }
                snap(String(format: "71_%02d_board_%@_%@", index, variant.id, mode), settle: 0.6)

                tapPriorityScorePanels()
                snap(String(format: "72_%02d_scored_%@_%@", index, variant.id, mode), settle: 0.6)
                XCTAssertTrue(openPriorityScoreboardMenu(), "Menu did not open for \(variant.id) \(mode)")
                snap(String(format: "73_%02d_menu_%@_%@", index, variant.id, mode), settle: 0.4)
            }
        }

        capturePriorityGuandan(index: variants.count + 1)
    }

    func testGuandanDirectUpgradeFlow() {
        capturePriorityGuandan(index: 7)
    }

    func testPingPongTerminalScoreHoldsBeforeNextSet() {
        relaunch()
        XCTAssertTrue(openPriorityScoreboardSetup(id: "pingpong", label: "乒乓球"))
        XCTAssertTrue(selectSinglesDoublesMode(doubles: false))
        XCTAssertTrue(tapStart())
        XCTAssertTrue(waitForPriorityScoreboard())

        for _ in 0..<11 {
            gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.04))
        }

        let terminalScoreWasVisible = app.staticTexts["11"].waitForExistence(timeout: 0.3)
        XCTAssertTrue(terminalScoreWasVisible, "Terminal score must remain visible during the one-second hold")
        snap("74_pingpong_terminal_score_11", settle: 0.1)

        RunLoop.current.run(until: Date().addingTimeInterval(1.05))
        XCTAssertFalse(app.staticTexts["11"].exists)
        XCTAssertTrue(app.staticTexts["0"].exists)
        snap("75_pingpong_next_set", settle: 0.1)
    }

    func testBasketballFoulLongPressDoesNotOpenScoreboardMenu() {
        relaunch()
        XCTAssertTrue(openPriorityScoreboardSetup(id: "basketball", label: "篮球"))
        XCTAssertTrue(tapStart())
        XCTAssertTrue(waitForPriorityScoreboard())

        let foulRow = app.descendants(matching: .any)["basketball_left_foul_row"]
        XCTAssertTrue(foulRow.waitForExistence(timeout: 4))
        foulRow.tap()
        XCTAssertEqual(foulRow.value as? String, "1")

        foulRow.press(forDuration: 0.7)
        XCTAssertEqual(foulRow.value as? String, "0")
        XCTAssertFalse(
            app.descendants(matching: .any)["scoreboard_menu_dialog"].exists,
            "Removing a foul must not also open the whole-board menu"
        )
    }

    func testSnookerFrameScoreHoldsBeforeNextFrame() {
        relaunch()
        XCTAssertTrue(openPriorityScoreboardSetup(id: "snooker", label: "斯诺克"))
        let threeFrames = app.buttons
            .matching(NSPredicate(format: "label == %@", "3"))
            .allElementsBoundByIndex
            .first(where: { $0.isHittable })
        XCTAssertNotNil(threeFrames)
        threeFrames?.tap()
        XCTAssertTrue(tapStart())
        XCTAssertTrue(waitForPriorityScoreboard())

        let redBall = app.descendants(matching: .any)["snooker_ball_1"]
        XCTAssertTrue(redBall.waitForExistence(timeout: 4))
        redBall.tap()
        let leftScoreOne = app.staticTexts.matching(
            NSPredicate(
                format: "identifier == %@ AND label == %@",
                "scoreboard_left_panel",
                "1"
            )
        ).firstMatch
        XCTAssertTrue(leftScoreOne.waitForExistence(timeout: 1))

        XCTAssertTrue(openPriorityScoreboardMenu())
        let menuSettle = app.buttons
            .matching(NSPredicate(format: "label CONTAINS %@", "结算本局"))
            .firstMatch
        XCTAssertTrue(menuSettle.waitForExistence(timeout: 3))
        menuSettle.tap()
        let confirmSettle = app.buttons["结算本局"].firstMatch
        XCTAssertTrue(confirmSettle.waitForExistence(timeout: 3))
        confirmSettle.tap()

        let frameStatus = app.staticTexts.matching(
            NSPredicate(
                format: "identifier == %@ AND label CONTAINS %@",
                "snooker_frame_status",
                "局"
            )
        ).firstMatch
        XCTAssertTrue(frameStatus.waitForExistence(timeout: 0.3))
        XCTAssertTrue(leftScoreOne.exists)
        XCTAssertEqual(frameStatus.value as? String, "0|1|3|0")

        RunLoop.current.run(until: Date().addingTimeInterval(1.05))
        let leftScoreZero = app.staticTexts.matching(
            NSPredicate(
                format: "identifier == %@ AND label == %@",
                "scoreboard_left_panel",
                "0"
            )
        ).firstMatch
        XCTAssertTrue(leftScoreZero.waitForExistence(timeout: 1))
        XCTAssertEqual(frameStatus.value as? String, "1|2|3|0")
    }

    /// 回归：Setup 打开"比赛抬头"并输入后，计分板顶部正中必须显示抬头文本。
    func testSnookerSetupMatchTitleShowsOnScoreboard() {
        relaunch(extraArguments: ["-UITestResetSnookerTitleQuota"])
        XCTAssertTrue(openPriorityScoreboardSetup(id: "snooker", label: "斯诺克"))

        let titleToggle = app.switches.matching(
            NSPredicate(format: "label CONTAINS %@", "比赛抬头")
        ).firstMatch
        XCTAssertTrue(titleToggle.waitForExistence(timeout: 4), "Snooker match title toggle missing")
        if let toggleValue = titleToggle.value as? String, toggleValue == "0" {
            titleToggle.tap()
        }

        let titleInput = app.textFields["setup_snooker_match_title_input"]
        XCTAssertTrue(titleInput.waitForExistence(timeout: 3), "Match title input did not appear after toggle")
        titleInput.tap()
        titleInput.typeText("2026 City Open")

        XCTAssertTrue(tapStart())
        XCTAssertTrue(waitForPriorityScoreboard())

        let title = app.staticTexts["snooker_match_title"]
        XCTAssertTrue(title.waitForExistence(timeout: 4), "Match title not visible on snooker scoreboard")
        XCTAssertEqual(title.label, "2026 City Open")

        // 对齐安卓 persistentTopSupplement：编辑模式下抬头编辑器仍可用。
        app.buttons["scoreboard_menu_button"].tap()
        let editAction = app.buttons["scoreboard_menu_action_edit"].firstMatch
        XCTAssertTrue(editAction.waitForExistence(timeout: 3))
        editAction.tap()
        let editButton = app.buttons["scoreboard_edit_button"].firstMatch
        let titleEditor = app.textFields["snooker_match_title_editor"]
        XCTAssertTrue(titleEditor.waitForExistence(timeout: 3), "Match title editor missing in edit mode")
        if let editorValue = titleEditor.value as? String {
            XCTAssertTrue(editorValue.contains("2026 City Open"), "Editor should prefill the current title, got \(editorValue)")
        }
        editButton.tap()
        XCTAssertTrue(
            app.staticTexts["snooker_match_title"].waitForExistence(timeout: 3),
            "Match title should stay visible after leaving edit mode"
        )
    }

    func testSnookerFoulPanelPresentsAndDismissesWithoutBlockingTheScoreboard() {
        relaunch()
        XCTAssertTrue(openPriorityScoreboardSetup(id: "snooker", label: "斯诺克"))
        XCTAssertTrue(tapStart())
        XCTAssertTrue(waitForPriorityScoreboard())

        let foulButton = app.buttons["snooker_foul_button"]
        XCTAssertTrue(foulButton.waitForExistence(timeout: 4))
        foulButton.tap()

        let closeButton = app.buttons["snooker_foul_close"]
        XCTAssertTrue(closeButton.waitForExistence(timeout: 3))
        closeButton.tap()
        XCTAssertTrue(closeButton.waitForNonExistence(timeout: 3))
        XCTAssertTrue(foulButton.isHittable, "Hidden foul overlay still blocks scoreboard controls")
    }

    private func capturePriorityGuandan(index: Int) {
        XCTContext.runActivity(named: "Priority guandan") { _ in
            XCTAssertTrue(openPriorityScoreboardSetup(id: "guandan", label: "掼蛋"))
            snap(String(format: "70_%02d_setup_guandan", index), settle: 0.5)
            XCTAssertTrue(tapStart(), "Start button not found for guandan")
            XCTAssertTrue(waitForPriorityScoreboard(), "Guandan scoreboard did not open")
            snap(String(format: "71_%02d_board_guandan", index), settle: 0.6)

            let identifiedUpgrade = app.descendants(matching: .any)["guandan_round_red_plus_1"]
            let labeledUpgrade = app.buttons.matching(
                NSPredicate(format: "label == %@", "+1")
            ).firstMatch
            let directUpgrade = identifiedUpgrade.exists ? identifiedUpgrade : labeledUpgrade
            XCTAssertTrue(directUpgrade.waitForExistence(timeout: 3), "Guandan direct +1 control is missing")
            if directUpgrade.exists, directUpgrade.isHittable { directUpgrade.tap() }
            XCTAssertFalse(app.staticTexts["选择升几级"].exists, "Legacy Guandan settlement panel should not appear")
            XCTAssertTrue(
                app.staticTexts["3"].waitForExistence(timeout: 2),
                "Guandan direct +1 should advance the red rank from 2 to 3"
            )
            snap(String(format: "72_%02d_round_result_guandan", index), settle: 0.5)

            XCTAssertTrue(openPriorityScoreboardMenu(), "Menu did not open for guandan")
            snap(String(format: "73_%02d_menu_guandan", index), settle: 0.4)
        }
    }

    /// 回归网球独立计分板与追分紧凑菜单两种非通用布局。
    func testScoreboardMenuLayoutVariants() {
        for item in [(id: "tennis", label: "网球"), (id: "nine_ball", label: "追分")] {
            relaunch()
            XCTAssertTrue(selectTab("计分"))
            scrollUntilExists(identifier: "scoreboard_catalog_\(item.id)")
            let card = app.descendants(matching: .any)["scoreboard_catalog_\(item.id)"]
            XCTAssertTrue(card.waitForExistence(timeout: 3), "Missing \(item.id) card")
            card.tap()
            XCTAssertTrue(tapStart(), "Start button not found for \(item.id)")
            if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeRight }
            RunLoop.current.run(until: Date().addingTimeInterval(0.35))
            revealScoreboardChrome(fromLeftCorner: true)
            XCTAssertTrue(
                app.descendants(matching: .any)["scoreboard_back_button"].waitForExistence(timeout: 8),
                "Scoreboard did not open for \(item.id)"
            )
            if item.id == "tennis" {
                let back = app.descendants(matching: .any)["scoreboard_back_button"]
                XCTAssertLessThan(back.frame.midX, app.frame.midX, "Tennis back button must stay on the left")
                XCTAssertGreaterThan(back.frame.midY, app.frame.midY, "Tennis back button must stay at the bottom")
            }
            exerciseScoreboardChrome(for: item.id)
        }
    }

    func testAuditSpecialEditorsAndPaletteOptions() {
        for item in [(id: "pingpong", label: "乒乓球"), (id: "snooker", label: "斯诺克"),
                     (id: "doudizhu", label: "斗地主"), (id: "uno", label: "UNO"),
                     (id: "multiScoreboard", label: "多人计分")] {
            XCTAssertTrue(openPriorityScoreboardSetup(id: item.id, label: item.label))
            XCTAssertTrue(tapStart())
            if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeRight }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            if item.id == "doudizhu" {
                gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.09)).tap()
                XCTAssertTrue(app.descendants(matching: .any)["doudizhu_player_0_name_editor"].firstMatch.waitForExistence(timeout: 2))
                snap("audit_doudizhu_02_edit", settle: 0.3)
                gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.09)).tap()
            } else if ["uno", "multiScoreboard"].contains(item.id) {
                app.staticTexts["玩家 1"].firstMatch.press(forDuration: 1.2)
                XCTAssertTrue(app.descendants(matching: .any)["multi_score_player_name_editor"].firstMatch.waitForExistence(timeout: 2))
                snap("audit_\(item.id)_02_edit", settle: 0.3)
                let cancel = app.buttons["取消"].firstMatch
                if cancel.exists, cancel.isHittable { cancel.tap() }
            }
            XCTAssertTrue(openPriorityScoreboardMenu())
            app.descendants(matching: .any)["scoreboard_menu_action_displaySettings"].firstMatch.tap()
            let hint = app.buttons["知道了"].firstMatch
            if hint.waitForExistence(timeout: 0.4), hint.isHittable { hint.tap() }
            if ["uno", "multiScoreboard"].contains(item.id) {
                snap("audit_\(item.id)_legacy_settings", settle: 0.3)
                continue
            }
            for (index, title) in ["背景", "主题", "字体"].enumerated() {
                let palette = app.buttons["样式与颜色"].firstMatch
                XCTAssertTrue(palette.waitForExistence(timeout: 2))
                if palette.isHittable { palette.tap() }
                let entry = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
                XCTAssertTrue(entry.waitForExistence(timeout: 2))
                if entry.isHittable { entry.tap() }
                snap("audit_\(item.id)_\(8 + index)_palette_panel", settle: 0.3)
                let complete = app.buttons["完成当前面板"].firstMatch
                XCTAssertTrue(complete.waitForExistence(timeout: 2))
                if complete.isHittable { complete.tap() }
            }
            app.buttons["退出样式编辑"].firstMatch.tap()
        }
    }

    func testAuditDoublesEditing() {
        for item in [(id: "pingpong", label: "乒乓球"), (id: "badminton", label: "羽毛球"),
                     (id: "tennis", label: "网球"), (id: "pickleball", label: "匹克球")] {
            XCTAssertTrue(openPriorityScoreboardSetup(id: item.id, label: item.label))
            XCTAssertTrue(selectSinglesDoublesMode(doubles: true))
            XCTAssertTrue(tapStart())
            XCTAssertTrue(waitForPriorityScoreboard())
            snap("audit_\(item.id)_doubles_01_board", settle: 0.3)
            let editID = item.id == "tennis" ? "tennis_scoreboard_edit_button" : "scoreboard_edit_button"
            let edit = app.buttons[editID].firstMatch
            XCTAssertTrue(edit.waitForExistence(timeout: 2))
            edit.tap()
            snap("audit_\(item.id)_doubles_02_edit", settle: 0.3)
            edit.tap()
            XCTAssertTrue(openPriorityScoreboardMenu())
            app.descendants(matching: .any)["scoreboard_menu_action_displaySettings"].firstMatch.tap()
            let hint = app.buttons["知道了"].firstMatch
            if hint.waitForExistence(timeout: 0.5), hint.isHittable { hint.tap() }
            for key in ["mainScore", "playerName", "setGameScore"] {
                let element = app.descendants(matching: .any)["style_element_\(key)_side_left"].firstMatch
                XCTAssertTrue(element.waitForExistence(timeout: 2), "Missing doubles element \(item.id) \(key)")
                if element.exists { element.tap() }
                let slider = app.sliders.firstMatch
                XCTAssertTrue(slider.waitForExistence(timeout: 2))
                if slider.exists { slider.adjust(toNormalizedSliderPosition: 1) }
                snap("audit_\(item.id)_doubles_\(key)_panel", settle: 0.2)
                let close = app.buttons["完成当前面板"].firstMatch
                if close.exists { close.tap() }
            }
            snap("audit_\(item.id)_doubles_03_style_max", settle: 0.3)
            app.buttons["退出样式编辑"].firstMatch.tap()
        }
    }

    func testFollowupBoxingAndStoppageControls() {
        XCTAssertTrue(openPriorityScoreboardSetup(id: "boxing", label: "拳击"))
        XCTAssertTrue(tapStart())
        if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeRight }
        let add = app.buttons["boxing_ko_entry"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 3))
        XCTAssertEqual(add.frame.midX, app.frame.midX, accuracy: 4)
        XCTAssertGreaterThan(add.frame.midY, app.frame.height * 0.8)
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
        snap("audit_boxing_10_add_round", settle: 0.2)

        XCTAssertTrue(openPriorityScoreboardSetup(id: "football", label: "足球"))
        XCTAssertTrue(tapStart())
        if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeRight }
        XCTAssertFalse(app.descendants(matching: .any)["football_stoppage_menu"].exists)
        XCTAssertTrue(openPriorityScoreboardMenu())
        let injury = app.descendants(matching: .any)["scoreboard_menu_action_footballInjury"].firstMatch
        XCTAssertTrue(injury.waitForExistence(timeout: 3))
        injury.tap()
        let addMinute = app.buttons["football_stoppage_add_60"].firstMatch
        XCTAssertTrue(addMinute.waitForExistence(timeout: 3))
        addMinute.tap()
        XCTAssertTrue(app.staticTexts["+1:00"].firstMatch.waitForExistence(timeout: 2))
        snap("audit_football_10_stoppage_settings", settle: 0.2)
        app.buttons["football_stoppage_undo"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["+0:00"].firstMatch.waitForExistence(timeout: 2))
    }

    func testStyleAutoSwatchRemainsAutomaticWhenSelectedAgain() {
        XCTAssertTrue(openPriorityScoreboardSetup(id: "pingpong", label: "乒乓球",
            extraArguments: ["-UITestSportsVoiceMissing"]))
        XCTAssertTrue(tapStart())
        XCUIDevice.shared.orientation = .landscapeRight
        XCTAssertTrue(openPriorityScoreboardMenu())
        app.descendants(matching: .any)["scoreboard_menu_action_displaySettings"].firstMatch.tap()
        let editor = app.descendants(matching: .any)["scoreboard_style_editor"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 4))
        app.buttons["scoreboard_style_tab_theme"].firstMatch.tap()
        let theme = app.buttons["scoreboard_style_theme_default"].firstMatch
        // 当前主题不会再次出现在可选列表里；默认主题已生效时直接继续。
        if theme.exists {
            scrollStyleOptionIntoView(theme, editor: editor)
            XCTAssertTrue(theme.isHittable)
            theme.tap()
        }
        app.buttons["scoreboard_style_tab_free"].firstMatch.tap()
        let target = app.descendants(matching: .any)["style_element_mainScore_side_right"].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 3))
        target.tap()
        let automatic = app.buttons["scoreboard_style_text_auto"].firstMatch
        XCTAssertTrue(automatic.waitForExistence(timeout: 3))
        XCTAssertTrue(automatic.isSelected)
        for _ in 0..<2 {
            automatic.tap()
            XCTAssertTrue(automatic.isSelected, "Selecting Auto again must not freeze a manual color")
        }
        app.buttons["scoreboard_style_cancel"].firstMatch.tap()
    }

    func testUnifiedStyleFontLayout() {
        XCTAssertTrue(openPriorityScoreboardSetup(id: "pingpong", label: "乒乓球",
            extraArguments: ["-UITestSportsVoiceMissing"]))
        XCTAssertTrue(tapStart())
        XCUIDevice.shared.orientation = .landscapeRight
        XCTAssertTrue(openPriorityScoreboardMenu())
        app.descendants(matching: .any)["scoreboard_menu_action_displaySettings"].firstMatch.tap()
        let editor = app.descendants(matching: .any)["scoreboard_style_editor"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 4))
        assertUnifiedStyleEditorControls(editor)
        app.buttons["scoreboard_style_tab_font"].firstMatch.tap()
        for code in ["default", "rounded", "serif"] {
            XCTAssertTrue(app.buttons["scoreboard_style_name_font_\(code)"].firstMatch.isHittable)
        }
        for code in ["default", "digital", "seven_segment", "teko"] {
            XCTAssertTrue(app.buttons["scoreboard_style_score_font_\(code)"].firstMatch.isHittable)
        }
        snap("unified_font_editor")
        app.buttons["scoreboard_style_cancel"].firstMatch.tap()
        XCTAssertFalse(editor.waitForExistence(timeout: 1))
    }

    func testThemeWorkbenchBasketballAndThreeBasketball() {
        for (id, label) in [("basketball", "篮球"), ("three_basketball", "三人篮球")] {
            XCTAssertTrue(openPriorityScoreboardSetup(id: id, label: label, extraArguments: ["-UITestSportsVoiceMissing"]))
            XCTAssertTrue(tapStart())
            XCUIDevice.shared.orientation = .landscapeRight
            let left = app.staticTexts["basketball_score_left"].firstMatch
            let right = app.staticTexts["basketball_score_right"].firstMatch
            XCTAssertTrue(left.waitForExistence(timeout: 4)); XCTAssertTrue(right.exists)
            let scores = [left.label, right.label]
            XCTAssertTrue(openPriorityScoreboardMenu())
            app.descendants(matching: .any)["scoreboard_menu_action_displaySettings"].firstMatch.tap()
            let editor = app.descendants(matching: .any)["scoreboard_style_editor"].firstMatch
            XCTAssertTrue(editor.waitForExistence(timeout: 4))
            assertUnifiedStyleEditorControls(editor)
            for tab in ["theme", "background", "font", "free"] {
                let button = app.buttons["scoreboard_style_tab_\(tab)"].firstMatch
                XCTAssertTrue(button.exists); button.tap()
            }
            let target = app.descendants(matching: .any)["style_element_mainScore_side_right"].firstMatch
            XCTAssertTrue(target.waitForExistence(timeout: 3)); target.tap()
            XCTAssertTrue(app.buttons["右侧"].firstMatch.isSelected)
            app.buttons["scoreboard_style_tab_font"].firstMatch.tap()
            app.buttons["scoreboard_style_score_font_digital"].firstMatch.tap()
            app.buttons["scoreboard_style_tab_theme"].firstMatch.tap()
            let preset = app.buttons["scoreboard_style_theme_pro_dark"].firstMatch
            if preset.exists { preset.tap() }
            app.descendants(matching: .any)["scoreboard_style_full_preview"].firstMatch.tap()
            let full = app.descendants(matching: .any)["scoreboard_style_full_match_preview"].firstMatch
            touchReadOnlyThemePreview(full)
            snap("basketball_workbench_\(id)")
            app.descendants(matching: .any)["scoreboard_style_back_to_editor"].firstMatch.tap()
            app.buttons["scoreboard_style_save"].firstMatch.tap()
            XCTAssertFalse(editor.waitForExistence(timeout: 1))
            XCTAssertEqual([left.label, right.label], scores, "preview must not change match scores")
            XCTAssertTrue(openPriorityScoreboardMenu())
            app.descendants(matching: .any)["scoreboard_menu_action_displaySettings"].firstMatch.tap()
            XCTAssertTrue(editor.waitForExistence(timeout: 4))
            app.buttons["scoreboard_style_reset"].firstMatch.tap()
            app.buttons["scoreboard_style_cancel"].firstMatch.tap()
            XCTAssertFalse(editor.waitForExistence(timeout: 1))
            XCTAssertEqual([left.label, right.label], scores)
        }
    }

    func testThemeWorkbenchPhotoSinglesAndDoubles() {
        for doubles in [false, true] {
            XCTAssertTrue(openPriorityScoreboardSetup(id: "pingpong", label: "乒乓球", extraArguments: ["-UITestSportsVoiceMissing"]))
            if doubles { XCTAssertTrue(selectSinglesDoublesMode(doubles: true)) }
            XCTAssertTrue(tapStart())
            XCUIDevice.shared.orientation = .landscapeRight
            let leftScoreID = doubles ? "rally_doubles_score_left" : "rally_score_left"
            let rightScoreID = doubles ? "rally_doubles_score_right" : "rally_score_right"
            XCTAssertTrue(app.staticTexts[leftScoreID].firstMatch.waitForExistence(timeout: 3))
            XCTAssertTrue(app.staticTexts[rightScoreID].firstMatch.waitForExistence(timeout: 3))
            let originalLeft = app.staticTexts[leftScoreID].firstMatch.label
            let originalRight = app.staticTexts[rightScoreID].firstMatch.label
            XCTAssertTrue(openPriorityScoreboardMenu())
            let settings = app.descendants(matching: .any)["scoreboard_menu_action_displaySettings"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 3)); settings.tap()
            let editor = app.descendants(matching: .any)["scoreboard_style_editor"].firstMatch
            XCTAssertTrue(editor.waitForExistence(timeout: 4))
            assertUnifiedStyleEditorControls(editor)
            snap(doubles ? "theme_workbench_doubles" : "theme_workbench_singles")
            let free = app.buttons["scoreboard_style_tab_free"].firstMatch
            XCTAssertTrue(free.waitForExistence(timeout: 3)); free.tap()
            let preview = app.descendants(matching: .any)["scoreboard_style_live_preview"].firstMatch
            let score = preview.descendants(matching: .any)["style_element_mainScore_side_right"].firstMatch
            XCTAssertTrue(score.waitForExistence(timeout: 3)); score.tap()
            XCTAssertTrue(app.sliders.firstMatch.waitForExistence(timeout: 2))
            XCTAssertTrue(app.buttons["右侧"].firstMatch.isSelected)
            XCTAssertTrue(app.buttons["主比分"].firstMatch.isSelected)
            app.buttons["scoreboard_style_tab_theme"].firstMatch.tap()
            let fullPreview = app.descendants(matching: .any)["scoreboard_style_full_preview"].firstMatch
            XCTAssertTrue(fullPreview.waitForExistence(timeout: 3)); fullPreview.tap()
            let fullMatch = app.descendants(matching: .any)["scoreboard_style_full_match_preview"].firstMatch
            touchReadOnlyThemePreview(fullMatch)
            app.descendants(matching: .any)["scoreboard_style_back_to_editor"].firstMatch.tap()
            let photo = app.buttons["scoreboard_style_theme_event_background"].firstMatch
            scrollStyleOptionIntoView(photo, editor: editor)
            XCTAssertTrue(photo.waitForExistence(timeout: 3)); photo.tap()
            snap(doubles ? "photo_theme_doubles" : "photo_theme_singles")
            XCTAssertTrue(fullPreview.waitForExistence(timeout: 3)); fullPreview.tap()
            touchReadOnlyThemePreview(fullMatch)
            snap(doubles ? "photo_full_doubles" : "photo_full_singles")
            app.descendants(matching: .any)["scoreboard_style_back_to_editor"].firstMatch.tap()
            // 退出全屏预览后再点背景页：不等预览消失，点击会落在预览层上被吞掉。
            waitForDisappearance(fullMatch)
            let backgroundTab = app.buttons["scoreboard_style_tab_background"].firstMatch
            XCTAssertTrue(backgroundTab.waitForExistence(timeout: 4))
            if !backgroundTab.isSelected { backgroundTab.tap() }
            XCTAssertTrue(backgroundTab.isSelected, "background tab must be active before asserting its controls")
            XCTAssertTrue(app.sliders["scoreboard_style_photo_dim"].waitForExistence(timeout: 4))
            let sportIndicator = app.buttons["scoreboard_style_server_style_sport"].firstMatch
            let arrowIndicator = app.buttons["scoreboard_style_server_style_arrow"].firstMatch
            // 发球指示器排在图片操作与压暗/透明度之后（对齐安卓），需要滚动到可见区。
            revealInSettingsPane(sportIndicator, editor: editor)
            XCTAssertTrue(sportIndicator.waitForExistence(timeout: 3)); sportIndicator.tap()
            XCTAssertTrue(sportIndicator.isSelected)
            arrowIndicator.tap(); XCTAssertTrue(arrowIndicator.isSelected)
            snap(doubles ? "photo_settings_doubles" : "photo_settings_singles")
            app.buttons["scoreboard_style_cancel"].firstMatch.tap()
            XCTAssertFalse(editor.waitForExistence(timeout: 1))
            XCTAssertEqual(app.staticTexts[leftScoreID].firstMatch.label, originalLeft, "Preview taps and swipes must not change the match")
            XCTAssertEqual(app.staticTexts[rightScoreID].firstMatch.label, originalRight, "Preview taps and swipes must not change the match")
        }
    }

    func testFootballPhotoThemeKeepsClockAndMatchTitleEditing() {
        XCTAssertTrue(openPriorityScoreboardSetup(id: "football_5v5", label: "五人制足球"))
        XCTAssertTrue(tapStart())
        XCUIDevice.shared.orientation = .landscapeRight
        let timer = app.descendants(matching: .any)["football_timer_toggle"].firstMatch
        XCTAssertTrue(timer.waitForExistence(timeout: 5))
        XCTAssertTrue(openPriorityScoreboardMenu())
        app.descendants(matching: .any)["scoreboard_menu_action_displaySettings"].firstMatch.tap()
        let editor = app.descendants(matching: .any)["scoreboard_style_editor"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let photo = app.buttons["scoreboard_style_theme_event_background"].firstMatch
        let reset = app.buttons["scoreboard_style_reset"].firstMatch
        if !photo.exists && reset.exists && reset.isEnabled { reset.tap() }
        scrollStyleOptionIntoView(photo, editor: editor)
        guard photo.exists else { XCTFail("Photo background is missing from the theme list"); return }
        photo.tap()
        app.buttons["scoreboard_style_save"].firstMatch.tap()
        waitForDisappearance(editor)
        XCTAssertTrue(app.descendants(matching: .any)["event_background_scoreboard"].firstMatch.waitForExistence(timeout: 5))
        guard timer.isHittable else { XCTFail("The photo scoreboard must retain the football timer"); return }
        let before = timer.label
        timer.tap()
        let clockRunning = expectation(for: NSPredicate(format: "label != %@", before), evaluatedWith: timer)
        wait(for: [clockRunning], timeout: 5)
        let edit = app.buttons["scoreboard_edit_button"].firstMatch
        XCTAssertTrue(edit.isHittable)
        edit.tap()
        XCTAssertTrue(app.textFields["scoreboard_match_title_input"].firstMatch.waitForExistence(timeout: 5))
    }

    private func assertUnifiedStyleEditorControls(_ editor: XCUIElement) {
        let exit = app.buttons["scoreboard_style_cancel"].firstMatch
        let save = app.buttons["scoreboard_style_save"].firstMatch
        let fullPreview = app.buttons["scoreboard_style_full_preview"].firstMatch
        XCTAssertTrue(exit.isHittable)
        XCTAssertTrue(save.isHittable)
        XCTAssertTrue(fullPreview.isHittable)
        XCTAssertLessThan(exit.frame.midX, editor.frame.midX, "Editor exit stays at the top-left")
        XCTAssertLessThan(exit.frame.maxY, editor.frame.minY + 80)
        if editor.frame.width >= editor.frame.height {
            XCTAssertGreaterThan(save.frame.midX, editor.frame.midX, "Save belongs to the settings pane")
            XCTAssertGreaterThan(fullPreview.frame.midX, editor.frame.midX, "Full preview belongs to the settings pane")
            XCTAssertEqual(save.frame.midY, fullPreview.frame.midY, accuracy: 2)
        }
    }

/// 在样式编辑的设置面板内反复上滑，直到目标控件可点击。
    /// 面板的 ScrollView 带 `.id(tab + themeCode)`，切 tab 会重建并复位滚动位置，
    /// 所以不能只依赖一次 swipe，也不能复用旧的滚动容器引用。
/// 轮询等待元素消失。`waitForExistence` 只等"出现"，元素已存在时会立刻返回 true，
    /// 无法用于等待全屏预览这类退出动画；动画期间点击会被吞掉。
    private func waitForDisappearance(_ element: XCUIElement, timeout: TimeInterval = 3) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !element.exists { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
    }

    private func revealInSettingsPane(_ option: XCUIElement, editor: XCUIElement) {
        // 设置面板是编辑栏右侧那块可滚动区域；直接在该区域做拖拽比依赖
        // scrollViews 查询更稳（面板内容较长，需要滚动才能露出后面的控件）。
        let paneCenter = editor.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.62))
        for _ in 0..<8 {
            if option.exists && option.isHittable { return }
            paneCenter.press(
                forDuration: 0.05,
                thenDragTo: editor.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.30)),
                withVelocity: .slow,
                thenHoldForDuration: 0.1
            )
        }
    }

    private func scrollStyleOptionIntoView(_ option: XCUIElement, editor: XCUIElement) {
        for _ in 0..<4 {
            if option.exists && option.isHittable { return }
            XCTContext.runActivity(named: "Reveal style option in the settings pane") { _ in
                if let settings = app.scrollViews.allElementsBoundByIndex.last(where: { $0.frame.height > 100 }) {
                    settings.swipeUp()
                } else {
                    editor.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.7))
                        .press(forDuration: 0.02, thenDragTo: editor.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.28)))
                }
            }
        }
    }

    private func touchReadOnlyThemePreview(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 3))
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
            .press(forDuration: 0.01, thenDragTo: element.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)))
    }

    /// Current catalog audit. Each snapshot is produced by navigating the real app.
    func testAuditAllScoreboardEditingSurfaces() {
        let added = [(id: "shuttlecock", label: "毽球"), (id: "squash", label: "壁球"),
                     (id: "soft_tennis", label: "软式网球"), (id: "padel", label: "板式网球"),
                     (id: "football_5v5", label: "五人制足球")]
        let filter = ProcessInfo.processInfo.environment["AUDIT_GAME"] ?? ProcessInfo.processInfo.environment["TEST_RUNNER_AUDIT_GAME"]
        for item in scoreboards + added where filter == nil || filter!.split(separator: ",").contains(Substring(item.id)) {
            XCTContext.runActivity(named: "Audit \(item.id)") { _ in
                guard openPriorityScoreboardSetup(id: item.id, label: item.label) else {
                    XCTFail("Missing setup: \(item.id)"); return
                }
                guard tapStart() else { XCTFail("Cannot start \(item.id)"); return }
                if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeRight }
                RunLoop.current.run(until: Date().addingTimeInterval(0.6))
                revealScoreboardChrome(fromLeftCorner: true)
                snap("audit_\(item.id)_01_board", settle: 0.3)
                let standardEdit = app.buttons["scoreboard_edit_button"].firstMatch
                let tennisEdit = app.buttons["tennis_scoreboard_edit_button"].firstMatch
                let edit = standardEdit.exists ? standardEdit : (tennisEdit.exists ? tennisEdit : app.buttons["pencil"].firstMatch)
                if item.id == "nine_ball" {
                    guard let done = openNineBallScoreEditorFromMenu() else { return }
                    snap("audit_\(item.id)_02_edit", settle: 0.3)
                    done.tap()
                } else if item.id == "doudizhu" {
                    gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.09)).tap()
                    XCTAssertTrue(app.descendants(matching: .any)["doudizhu_player_0_name_editor"].firstMatch.waitForExistence(timeout: 2))
                    snap("audit_doudizhu_02_edit", settle: 0.3)
                    gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.09)).tap()
                } else if edit.waitForExistence(timeout: 2), edit.isHittable {
                    edit.tap()
                    snap("audit_\(item.id)_02_edit", settle: 0.3)
                    if edit.exists, edit.isHittable { edit.tap() }
                } else if ["uno", "multiScoreboard"].contains(item.id) {
                    app.staticTexts["玩家 1"].firstMatch.press(forDuration: 1.2)
                    XCTAssertTrue(app.descendants(matching: .any)["multi_score_player_name_editor"].firstMatch.waitForExistence(timeout: 2))
                    snap("audit_\(item.id)_02_edit", settle: 0.3)
                    app.buttons["取消"].firstMatch.tap()
                } else {
                    XCTFail("Missing edit control: \(item.id)")
                }
                guard openPriorityScoreboardMenu() else {
                    XCTFail("Missing menu: \(item.id)"); return
                }
                snap("audit_\(item.id)_03_menu", settle: 0.2)
                XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "手表")).firstMatch.exists)
                let settings = app.descendants(matching: .any)["scoreboard_menu_action_displaySettings"].firstMatch
                guard settings.waitForExistence(timeout: 2) else {
                    XCTFail("Missing style entry: \(item.id)"); return
                }
                settings.tap()
                let hint = app.buttons["知道了"].firstMatch
                if hint.waitForExistence(timeout: 0.5), hint.isHittable { hint.tap() }
                let legacyStyle = ["nine_ball", "uno", "multiScoreboard"].contains(item.id)
                if !legacyStyle {
                    XCTAssertTrue(app.descendants(matching: .any)["scoreboard_style_editor"].firstMatch.waitForExistence(timeout: 3))
                }
                snap("audit_\(item.id)_04_style", settle: 0.3)
                // Select the rendered score text to open the actual typography panel.
                if !legacyStyle {
                    let score = app.descendants(matching: .any)["style_element_mainScore_side_left"].firstMatch
                    XCTAssertTrue(score.waitForExistence(timeout: 2), "Missing selectable score: \(item.id)")
                    let originalScore = score.exists ? score.label : ""
                    if score.exists { score.tap() }
                    snap("audit_\(item.id)_05_text_panel", settle: 0.3)
                    let slider = app.sliders.firstMatch
                    XCTAssertTrue(slider.waitForExistence(timeout: 2), "Typography panel unreachable: \(item.id)")
                    if slider.exists, slider.isHittable {
                        slider.adjust(toNormalizedSliderPosition: 1)
                        snap("audit_\(item.id)_06_max_font", settle: 0.3)
                    }
                    let close = app.buttons["完成当前面板"].firstMatch
                    if close.exists { close.tap() }
                    if score.exists { XCTAssertEqual(score.label, originalScore, "Style editing changed the score") }
                    if item.id == "snooker" {
                        for identifier in ["snooker_ball_1", "snooker_foul_button", "snooker_action_handover"] {
                            let action = app.buttons[identifier].firstMatch
                            XCTAssertFalse(action.exists, "Scoring control remained visible during style editing: \(identifier)")
                        }
                    }
                }
                let palette = app.buttons["样式与颜色"].firstMatch
                if palette.exists, palette.isHittable {
                    palette.tap()
                    snap("audit_\(item.id)_07_palette", settle: 0.2)
                    for (index, title) in ["背景", "主题", "字体"].enumerated() {
                        let entry = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title))
                            .allElementsBoundByIndex.first(where: { $0.isHittable })
                        if let entry {
                            entry.tap()
                            snap("audit_\(item.id)_\(8 + index)_palette_panel", settle: 0.3)
                            let close = app.buttons["完成当前面板"].firstMatch
                            XCTAssertTrue(close.waitForExistence(timeout: 1))
                            if close.exists {
                                close.tap()
                                XCTAssertTrue(close.waitForNonExistence(timeout: 3), "Panel did not close: \(item.id)/\(title)")
                            }
                            if index < 2, palette.exists, palette.isHittable { palette.tap() }
                        }
                    }
                }
                let cancel = app.buttons["退出样式编辑"].firstMatch
                if cancel.exists { cancel.tap() }
                if !legacyStyle {
                    guard openPriorityScoreboardMenu() else {
                        XCTFail("Cannot reopen menu after style editing: \(item.id)"); return
                    }
                    app.descendants(matching: .any)["scoreboard_menu_action_displaySettings"].firstMatch.tap()
                    XCTAssertFalse(app.buttons["知道了"].firstMatch.waitForExistence(timeout: 0.5), "Usage hint reappeared")
                    let exit = app.buttons["退出样式编辑"].firstMatch
                    if exit.exists { exit.tap() }
                }
            }
        }
    }

    @objc func testMultiScoreStylePickerAndFixedFooter() {
        continueAfterFailure = false
        defer { app?.terminate() }
        XCTAssertTrue(openPriorityScoreboardSetup(id: "multiScoreboard", label: "多人计分"))
        let adjust = app.switches["multi_score_custom_adjust_toggle"]
        let entry = app.buttons["setup_multi_style"]
        XCTAssertTrue(entry.waitForExistence(timeout: 4) && entry.isHittable)
        XCTAssertTrue(adjust.isHittable)
        XCTAssertGreaterThan(entry.frame.midY, adjust.frame.maxY)
        snap("multi_style_entry_below_existing_adjust")
        entry.tap()
        let modes = app.segmentedControls["multi_score_style_modes"]
        XCTAssertTrue(modes.waitForExistence(timeout: 4))
        modes.buttons["纯色"].tap()
        let paper = app.buttons["multi_score_style_color_paper"]
        XCTAssertTrue(paper.waitForExistence(timeout: 4) && paper.isHittable)
        paper.tap()
        XCTAssertTrue(paper.isSelected)
        snap("multi_style_solid_palette_paper")
        modes.buttons["彩色"].tap()
        XCTAssertFalse(app.buttons["multi_score_style_color_paper"].exists)
        snap("multi_style_colorful_preview")
        modes.buttons["纯色"].tap()
        XCTAssertTrue(app.buttons["multi_score_style_color_paper"].isSelected)
        app.buttons["multi_score_style_done"].tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 4) && entry.isHittable)
        XCTAssertTrue(entry.label.contains("纯色"))
        XCTAssertTrue(tapStart())
        XCTAssertTrue(waitForPriorityScoreboard())
        snap("multi_style_paper_scoreboard")
        // Relaunch through the real setup flow to prove the selection was saved.
        XCTAssertTrue(openPriorityScoreboardSetup(id: "multiScoreboard", label: "多人计分"))
        XCTAssertTrue(app.buttons["setup_multi_style"].label.contains("纯色"))
        app.buttons["setup_multi_style"].tap()
        XCTAssertTrue(app.buttons["multi_score_style_color_paper"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["multi_score_style_color_paper"].isSelected)
    }

    func testShengjiCanRetreatFromAAndMustWinAgainToFinish() {
        continueAfterFailure = false
        defer { app?.terminate() }
        XCTAssertTrue(openPriorityScoreboardSetup(id: "shengji", label: "升级"))
        XCTAssertTrue(tapStart())
        XCTAssertTrue(waitForPriorityScoreboard())

        let left = app.descendants(matching: .any)["scoreboard_left_panel"].firstMatch
        XCTAssertTrue(left.waitForExistence(timeout: 5))
        let atA = app.staticTexts["A"].firstMatch
        let passedA = app.staticTexts["过A"].firstMatch

        for _ in 0..<12 { left.swipeUp() }
        XCTAssertTrue(atA.exists)
        XCTAssertFalse(passedA.exists)
        left.swipeDown()
        XCTAssertTrue(app.staticTexts["K"].firstMatch.exists)
        left.swipeUp()
        XCTAssertTrue(atA.exists)
        left.swipeUp()
        XCTAssertTrue(passedA.waitForExistence(timeout: 5))
        snap("shengji_pass_a")
    }

    func testMultiScoreInvalidPlayerCountPreventsStarting() {
        continueAfterFailure = false
        defer { app?.terminate() }
        XCTAssertTrue(openPriorityScoreboardSetup(id: "multiScoreboard", label: "多人计分"))
        app.buttons["setup_multi_count_4"].tap()
        app.buttons["setup_multi_count_custom"].tap()
        let field = app.textFields["setup_multi_count_custom_input"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        let start = app.buttons["开始"]
        field.typeText("9")
        XCTAssertEqual(field.value as? String, "49")
        XCTAssertTrue(start.isEnabled)
        field.typeText("9")
        XCTAssertEqual(field.value as? String, "49")

        let clearTwoDigits = String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2)
        field.typeText(clearTwoDigits)
        XCTAssertTrue(field.exists)
        XCTAssertFalse(start.isEnabled)
        field.typeText("51")
        XCTAssertEqual(field.value as? String, "51")
        XCTAssertFalse(start.isEnabled)
        field.typeText(clearTwoDigits)
        field.typeText("50")
        XCTAssertEqual(field.value as? String, "50")
        XCTAssertTrue(start.isEnabled)
        if app.buttons["setup_multi_quick_count_50"].exists {
            app.staticTexts["多人计分"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertEqual(field.value as? String, "50")
        XCTAssertTrue(tapStart())
        let next = app.buttons["multi_score_next_page"]
        XCTAssertTrue(next.waitForExistence(timeout: 6))
        for _ in 0..<50 {
            guard next.isEnabled else { break }
            next.tap()
        }
        assertReleaseMultiScore("0", at: 49)
        XCTAssertFalse(releaseMultiScore(50).exists)
    }

    // 同一组交互回归可在 SE 2 真机与模拟器运行，不清空用户数据或保存测试预约。
    func testSE2MultiScoreFiftyPlayerPagingRegression() {
        continueAfterFailure = false
        defer { app?.terminate() }
        XCTAssertTrue(openPriorityScoreboardSetup(id: "multiScoreboard", label: "多人计分"))
        // 单页最密的 9 人布局也检查姓名与大分数，再继续分页回归。
        let countRow = app.buttons["setup_multi_count_4"].frame
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let rowStart = origin.withOffset(CGVector(dx: countRow.maxX, dy: countRow.midY))
        let rowEnd = origin.withOffset(CGVector(dx: 42, dy: countRow.midY))
        let nine = app.buttons["setup_multi_count_9"]
        for _ in 0..<5 where !nine.isHittable {
            rowStart.press(forDuration: 0.05, thenDragTo: rowEnd)
        }
        XCTAssertTrue(nine.isHittable)
        nine.tap()
        XCTAssertTrue(tapStart())
        XCTAssertTrue(waitForPriorityScoreboard())
        snap("se2_multi_nine_player_spacing")
        XCTAssertTrue(openPriorityScoreboardMenu())
        app.buttons["scoreboard_menu_action_layout"].tap()
        snap("se2_multi_nine_player_rotated_spacing")
        XCTAssertTrue(openPriorityScoreboardSetup(id: "multiScoreboard", label: "多人计分"))
        app.buttons["setup_multi_count_4"].tap()
        snap("se2_multi_pencil_entry")
        let custom = app.buttons["setup_multi_count_custom"]
        if custom.exists { custom.tap() }
        else { app.textFields["setup_multi_count_custom_input"].tap() }
        snap("se2_multi_count_popup")
        let hierarchy = XCTAttachment(string: app.debugDescription)
        hierarchy.name = "se2_multi_count_hierarchy"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
        let fifty = app.buttons["setup_multi_quick_count_50"]
        XCTAssertTrue(fifty.waitForExistence(timeout: 4))
        fifty.tap()
        let bulk = app.buttons["setup_multi_bulk_entry"]
        XCTAssertTrue(bulk.waitForExistence(timeout: 4))
        snap("se2_multi_name_header")
        bulk.tap()
        let editor = app.textViews["setup_multi_bulk_input"]
        XCTAssertTrue(editor.waitForExistence(timeout: 4))
        editor.tap()
        editor.typeText("SE2 Alpha\nSE2 Beta\nSE2 Gamma")
        let apply = app.buttons["setup_multi_bulk_apply"]
        XCTAssertTrue(apply.isEnabled && apply.isHittable)
        snap("se2_multi_bulk_names")
        apply.tap()
        let customAdjust = app.switches["multi_score_custom_adjust_toggle"]
        XCTAssertTrue(customAdjust.waitForExistence(timeout: 4) && customAdjust.isHittable)
        let adjustY = customAdjust.frame.midY
        let styleEntry = app.buttons["setup_multi_style"]
        XCTAssertTrue(styleEntry.isHittable)
        let styleY = styleEntry.frame.midY
        let firstName = app.textFields.matching(NSPredicate(format: "value == %@", "SE2 Alpha")).firstMatch
        XCTAssertTrue(firstName.isHittable)
        let firstNameY = firstName.frame.midY
        let nameScrollStart = firstName.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        nameScrollStart.press(forDuration: 0.05, thenDragTo: nameScrollStart.withOffset(CGVector(dx: 0, dy: -150)))
        XCTAssertLessThan(firstName.frame.midY, firstNameY - 40)
        XCTAssertTrue(customAdjust.isHittable)
        XCTAssertEqual(customAdjust.frame.midY, adjustY, accuracy: 2)
        XCTAssertTrue(styleEntry.isHittable)
        XCTAssertEqual(styleEntry.frame.midY, styleY, accuracy: 2)
        snap("se2_multi_fixed_adjust_footer")
        XCTAssertTrue(tapStart())
        let next = app.buttons["multi_score_next_page"]
        XCTAssertTrue(next.waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["SE2 Alpha"].exists)
        snap("se2_multi_first_page")
        next.tap()
        XCTAssertTrue(app.buttons["multi_score_previous_page"].isEnabled)
        XCTAssertFalse(app.staticTexts["SE2 Alpha"].exists)
        for _ in 0..<7 where next.isEnabled { next.tap() }
        XCTAssertFalse(next.isEnabled)
        snap("se2_multi_last_page")
        // 平板旋转会改变每页容量；验证同一锚点玩家仍可见，不假定页码保持不变。
        let visiblePlayerNames = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "玩家 "))
            .allElementsBoundByIndex.filter { $0.isHittable }.map(\.label)
        let anchorName = visiblePlayerNames.min {
            (Int($0.split(separator: " ").last ?? "0") ?? 0) < (Int($1.split(separator: " ").last ?? "0") ?? 0)
        }
        XCTAssertNotNil(anchorName)
        let wasLandscape = app.frame.width > app.frame.height
        XCTAssertTrue(openPriorityScoreboardMenu())
        app.buttons["scoreboard_menu_action_layout"].tap()
        XCUIDevice.shared.orientation = wasLandscape ? .portrait : .landscapeRight
        let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (self.app.frame.width > self.app.frame.height) != wasLandscape
        }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 6), .completed)
        XCTAssertTrue(app.buttons["multi_score_previous_page"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts[anchorName!].isHittable)
        snap("se2_multi_rotated_last_page")
    }

    private func configureBasketballPreMatchTiming() {
        XCTAssertTrue(openPriorityScoreboardSetup(id: "basketball", label: "篮球"))
        let custom = app.buttons["自定义"].firstMatch
        for _ in 0..<5 where !custom.isHittable { swipePage(up: true) }
        XCTAssertTrue(custom.waitForExistence(timeout: 4) && custom.isHittable)
        custom.tap()
        let twenty = app.buttons["20"].firstMatch
        for _ in 0..<5 where !twenty.isHittable { swipePage(up: true) }
        XCTAssertTrue(twenty.isHittable)
        twenty.tap()
        let three = app.buttons["3"].firstMatch
        for _ in 0..<5 where !three.isHittable { swipePage(up: true) }
        XCTAssertTrue(three.isHittable)
        three.tap()
    }

    func testSE2BasketballPreMatchTimingIsLockedRegression() {
        continueAfterFailure = false
        defer { app?.terminate() }
        configureBasketballPreMatchTiming()
        snap("se2_basketball_prematch_custom_timing")
        XCTAssertTrue(tapStart())
        XCTAssertTrue(waitForPriorityScoreboard())
        let window = app.windows.firstMatch
        let clock = window.descendants(matching: .any)["basketball_game_clock"].firstMatch
        XCTAssertTrue(clock.waitForExistence(timeout: 4))
        XCTAssertTrue(clock.label.contains("20:00"), clock.label)
        let edit = window.buttons["scoreboard_edit_button"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 4))
        edit.tap()
        XCTAssertFalse(window.buttons["修改时长"].exists)
        XCTAssertFalse(window.staticTexts["每节时长（分钟）"].exists)
        snap("se2_basketball_edit_without_timing_change")
        edit.tap()
        XCTAssertTrue(clock.label.contains("20:00"), clock.label)
        snap("se2_basketball_prematch_clock_applied")
    }

    func testSE2BookingBasketballCustomFieldsRegression() {
        continueAfterFailure = false
        defer { app?.terminate() }
        captureScheduleFlow()
        let sport = app.buttons["booking_sport_type"].firstMatch
        XCTAssertTrue(sport.waitForExistence(timeout: 5))
        sport.tap()
        let basketball = app.buttons["篮球"].firstMatch
        XCTAssertTrue(basketball.waitForExistence(timeout: 3))
        basketball.tap()
        let rule = app.buttons["booking_basketball_rule_set"]
        for _ in 0..<5 where !rule.isHittable { swipePage(up: true) }
        XCTAssertTrue(rule.exists && rule.isHittable)
        rule.tap()
        app.buttons["自定义"].firstMatch.tap()
        let period = app.textFields["booking_basketball_period_minutes"]
        XCTAssertTrue(period.waitForExistence(timeout: 4))
        XCTAssertTrue(app.textFields["booking_basketball_overtime_minutes"].exists)
        period.tap()
        period.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2) + "24")
        let done = app.buttons["booking_finish_input"]
        if done.exists { done.tap() }
        XCTAssertEqual(period.value as? String, "24")
        snap("se2_booking_basketball_custom")
        // 不保存预约，避免触发通知或写入用户球局。
    }

    @objc func testMultiScoreStyleAllColorsAndCancel() {
        continueAfterFailure = false
        defer { app?.terminate() }
        openStyleAuditSetup(locale: UITestLocale.zhHans)
        let entry = app.buttons["setup_multi_style"]
        let originalLabel = entry.label
        entry.tap()
        let modes = app.segmentedControls["multi_score_style_modes"]
        XCTAssertTrue(modes.waitForExistence(timeout: 4))
        modes.buttons["multi_score_style_mode_solid"].tap()
        let colors = ["ink", "graphite", "paper", "mist", "forest", "jade", "navy", "lake", "violet", "rose", "clay", "olive"]
        let originalColor = colors.first { app.buttons["multi_score_style_color_\($0)"].isSelected }
        XCTAssertNotNil(originalColor)
        let doneY = app.buttons["multi_score_style_done"].frame.midY
        for color in colors {
            let button = app.buttons["multi_score_style_color_\(color)"]
            XCTAssertTrue(button.isHittable, "Color must be reachable: \(color)")
            XCTAssertLessThanOrEqual(button.frame.maxY, app.buttons["multi_score_style_done"].frame.minY)
            button.tap()
            XCTAssertTrue(button.isSelected, color)
            XCTAssertEqual(app.buttons["multi_score_style_done"].frame.midY, doneY, accuracy: 2)
            if ["ink", "paper", "olive"].contains(color) { snap("style_all_colors_\(color)", settle: 0.2) }
        }
        app.buttons["multi_score_style_done"].tap()
        app.buttons["取消"].tap()
        openStyleAuditSetup(locale: UITestLocale.zhHans)
        XCTAssertEqual(app.buttons["setup_multi_style"].label, originalLabel, "Cancel must discard the style draft")
        app.buttons["setup_multi_style"].tap()
        app.segmentedControls["multi_score_style_modes"].buttons["multi_score_style_mode_solid"].tap()
        XCTAssertTrue(app.buttons["multi_score_style_color_\(originalColor!)"].isSelected)
    }

    @objc func testMultiScoreStyleLocalizedPanels() {
        continueAfterFailure = false
        defer { app?.terminate() }
        let cases: [(UITestLocale.Configuration, String, String)] = [
            (UITestLocale.en, "Scoreboard style", "Paper white"),
            (UITestLocale.de, "Anzeigestil", "Papierweiß"),
            (UITestLocale.zhHant, "計分板樣式", "紙白"),
            (UITestLocale.ja, "スコアボードの配色", "紙の白"),
            (UITestLocale.ar, "نمط لوحة النتائج", "أبيض ورقي")
        ]
        for (locale, title, paperName) in cases {
            openStyleAuditSetup(locale: locale)
            let entry = app.buttons["setup_multi_style"]
            XCTAssertTrue(entry.label.contains(title), locale.language)
            snap("style_locale_\(locale.language)_entry", settle: 0.2)
            entry.tap()
            let modes = app.segmentedControls["multi_score_style_modes"]
            XCTAssertTrue(modes.waitForExistence(timeout: 4))
            modes.buttons["multi_score_style_mode_solid"].tap()
            let paper = app.buttons["multi_score_style_color_paper"]
            XCTAssertTrue(paper.waitForExistence(timeout: 4) && paper.isHittable)
            XCTAssertEqual(paper.label, paperName)
            paper.tap()
            XCTAssertTrue(paper.isSelected)
            for color in ["ink", "graphite", "paper", "mist", "forest", "jade", "navy", "lake", "violet", "rose", "clay", "olive"] {
                let button = app.buttons["multi_score_style_color_\(color)"]
                XCTAssertTrue(button.isHittable, "\(locale.language)/\(color)")
                XCTAssertFalse(button.label.contains("multi_score_color_"))
                XCTAssertLessThanOrEqual(button.frame.maxY, app.buttons["multi_score_style_done"].frame.minY)
            }
            if locale.language == "de" {
                XCTAssertGreaterThanOrEqual(app.buttons["multi_score_style_color_ink"].frame.width, 90,
                    "Long German color names need enough width to avoid orphaned final letters")
            }
            snap("style_locale_\(locale.language)_palette", settle: 0.2)
            app.buttons["multi_score_style_done"].tap()
            XCTAssertTrue(entry.waitForExistence(timeout: 4) && entry.isHittable)
        }
    }

    private func openStyleAuditSetup(locale: UITestLocale.Configuration) {
        relaunch(locale: locale)
        XCTAssertTrue(selectTab("计分"))
        scrollUntilExists(identifier: "scoreboard_catalog_multiScoreboard")
        let card = app.descendants(matching: .any)["scoreboard_catalog_multiScoreboard"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 4) && card.isHittable)
        card.tap()
        XCTAssertTrue(app.buttons["setup_multi_style"].waitForExistence(timeout: 4))
    }

    // MARK: - Launch

    /// 手表联动介绍弹层的原版设备素材：真实乒乓球计分板（手机端）。
    /// 三种语言各拍一张；截图保持设备原生分辨率，供与 Apple 原版机身边框合成，不做二次缩放。
    func testCaptureWatchLinkIntroArtwork() throws {
        let locales: [(String, UITestLocale.Configuration, String, String, String)] = [
            ("en", UITestLocale.en, "Adam", "Bob", "Saved Names"),
            ("zh-Hans", UITestLocale.zhHans, "刘备", "曹操", "常用名称"),
            ("zh-Hant", UITestLocale.zhHant, "劉備", "曹操", "常用名稱")
        ]
        for (name, locale, leftName, rightName, pickerTitle) in locales {
            let plistLeft = Self.openStepPlistString(leftName)
            let plistRight = Self.openStepPlistString(rightName)
            relaunch(
                extraArguments: ["-commonPlayerNames", "(\(plistLeft), \(plistRight))"],
                locale: locale
            )
            XCTAssertTrue(selectTab("计分"), "Score tab unreachable: \(name)")
            scrollUntilExists(identifier: "scoreboard_catalog_pingpong")
            let card = app.descendants(matching: .any)["scoreboard_catalog_pingpong"]
            guard card.waitForExistence(timeout: 4), card.isHittable else {
                XCTFail("Ping-pong catalog card missing: \(name)")
                continue
            }
            card.tap()
            if app.segmentedControls["singles_doubles_picker"].exists {
                XCTAssertTrue(selectSinglesDoublesMode(doubles: false))
            }

            let pickers = app.buttons.matching(NSPredicate(format: "label == %@", pickerTitle))
            XCTAssertTrue(pickers.element(boundBy: 0).waitForExistence(timeout: 4), "Left name picker missing: \(name)")
            XCTAssertTrue(pickers.element(boundBy: 1).waitForExistence(timeout: 4), "Right name picker missing: \(name)")

            pickers.element(boundBy: 0).tap()
            let leftOption = app.buttons[leftName].firstMatch
            XCTAssertTrue(leftOption.waitForExistence(timeout: 4), "Common name missing: \(leftName)")
            leftOption.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))

            pickers.element(boundBy: 1).tap()
            let rightOption = app.buttons[rightName].firstMatch
            XCTAssertTrue(rightOption.waitForExistence(timeout: 4), "Common name missing: \(rightName)")
            rightOption.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))

            // zh-Hant 的开始按钮是「開始」，共享 tapStart 只认简/英，这里按语言显式匹配。
            let startLabels = ["开始", "開始", "Start"]
            let startButton = startLabels
                .map { app.buttons[$0].firstMatch }
                .first { $0.exists && $0.isHittable }
            guard let startButton else {
                XCTFail("Cannot start ping-pong: \(name)")
                continue
            }
            startButton.tap()
            XCTAssertTrue(
                app.descendants(matching: .any)["scoreboard_back_button"].firstMatch.waitForExistence(timeout: 8),
                "Scoreboard missing: \(name)"
            )
            // 首局中段比分 7:4，保留真实发球方与局分状态。
            scoreRallySide(left: true, times: 7)
            scoreRallySide(left: false, times: 4)
            snap("watch_link_intro_board_" + name, settle: 1.2)
        }
    }

    private static func openStepPlistString(_ value: String) -> String {
        var result = "\""
        for codeUnit in value.utf16 {
            if codeUnit < 0x80, let scalar = UnicodeScalar(codeUnit), scalar != "\"", scalar != "\\" {
                result.append(Character(scalar))
            } else {
                result += String(format: "\\U%04x", codeUnit)
            }
        }
        result.append("\"")
        return result
    }

    private func relaunch(extraArguments: [String] = [], locale: UITestLocale.Configuration = UITestLocale.zhHans, waitForTabBar: Bool = true, orientation: UIDeviceOrientation? = .portrait) {
        testLocaleLanguage = locale.language
        if app != nil {
            terminateAndWait(app)
        }
        app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", UITestLocale.languageValue(locale),
            "-AppleLocale", locale.locale,
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints",
            "-UITestScreenshotMode", "1"
        ] + extraArguments
        if isDuoWalkthrough {
            // Match the group/tool/timer walkthroughs: these runs validate UI,
            // and cold simulator speech-voice discovery can block app startup.
            app.launchArguments += ["-UITestSportsVoiceMissing"]
        }
        XCTAssertTrue(launchAndWait(app), "Screenshot app failed to reach the foreground")
        // 夹具会把根视图换成详情页，此时没有 Tab Bar 可等
        if waitForTabBar {
            XCTAssertTrue(waitForTabs(timeout: 12), "Tab bar not ready after launch")
        }
        // Ensure portrait for tab navigation
        if let orientation, !isDuoWalkthrough { XCUIDevice.shared.orientation = orientation }
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
    }

    private func launchAndWait(_ app: XCUIApplication) -> Bool {
        for _ in 0..<2 {
            if app.state != .notRunning {
                app.terminate()
                _ = app.wait(for: .notRunning, timeout: 8)
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            app.launch()
            if app.wait(for: .runningForeground, timeout: 12) { return true }
        }
        return false
    }

    private func terminateAndWait(_ app: XCUIApplication) {
        guard app.state != .notRunning else { return }
        app.terminate()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 5), "Screenshot app failed to terminate")
    }

    private func waitForTabs(timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if selectTab("首页") || selectTab("Home") { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return false
    }

    @discardableResult
    private func selectTab(_ name: String) -> Bool {
        let aliases: [String: [String]] = [
            "首页": ["首页", "Home"],
            "记录": ["记录", "Records"],
            "计分": ["计分", "Score"],
            "计时": ["计时", "Timer"],
            "我的": ["我的", "Me"],
            "Home": ["首页", "Home"],
            "Records": ["记录", "Records"],
            "Score": ["计分", "Score"],
            "Timer": ["计时", "Timer"],
            "Me": ["我的", "Me"]
        ]
        var names = aliases[name] ?? [name]
        let tabNames = ["首页", "记录", "计分", "计时", "我的"]
        if let index = tabNames.firstIndex(where: { names.contains($0) }) {
            let localizedTitles = [
                "zh-Hant": ["首頁", "記錄", "計分", "計時", "我的"],
                "de": ["Startseite", "Verlauf", "Punkte", "Timer", "Profil"],
                "ja": ["ホーム", "記録", "スコア", "タイマー", "マイページ"],
                "ar": ["الصفحة الرئيسية", "السجلات", "النتيجة", "مؤقت", "حسابي"]
            ]
            if let localized = localizedTitles[testLocaleLanguage]?[index], !names.contains(localized) {
                names.append(localized)
            }
            let tab = app.descendants(matching: .any)["main_tab_\(index)"].firstMatch
            if tab.waitForExistence(timeout: 2), tab.isHittable {
                if !tab.isSelected { tab.tap() }
                return tab.isSelected
            }
            // iOS 27.1's vertical system toolbar can discard the SwiftUI Label
            // identifier. Match the tab's own symbol to avoid Records filters
            // with the same "Score" / "Timer" labels.
            let symbol = ["house.fill", "list.bullet.clipboard.fill", "sportscourt.fill", "timer", "person.fill"][index]
            for title in names {
                let candidates = app.buttons.matching(NSPredicate(format: "label == %@", title)).allElementsBoundByIndex
                if let renderedTab = candidates.first(where: { $0.images[symbol].exists && $0.isHittable }) {
                    if !renderedTab.isSelected { renderedTab.tap() }
                    // Tab navigation removes same-name content buttons, so a
                    // previously index-bound element can point past the new list.
                    let current = app.buttons.matching(NSPredicate(format: "label == %@", title))
                        .allElementsBoundByIndex.first(where: { $0.images[symbol].exists })
                    return current?.isSelected == true
                }
            }
        }
        for n in names {
            // iPhone: standard tab bar. iPad (iOS 18+/26): may expose tabs outside `tabBars`.
            let candidates: [XCUIElement] = [
                app.tabBars.buttons[n],
                app.buttons[n],
                app.otherElements[n]
            ]
            for button in candidates {
                if button.waitForExistence(timeout: 0.6), button.isHittable {
                    if !button.isSelected { button.tap() }
                    return true
                }
            }
        }
        // Last resort: fuzzy match any hittable control with the tab label.
        for n in names {
            let fuzzy = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@ OR label CONTAINS %@", n, n))
                .allElementsBoundByIndex
                .first(where: { $0.isHittable })
            if let el = fuzzy {
                el.tap()
                return true
            }
        }
        return false
    }

    private func snap(_ name: String, settle: TimeInterval = 0.8) {
        RunLoop.current.run(until: Date().addingTimeInterval(settle))
        if ProcessInfo.processInfo.environment["DUO_HOST_CAPTURE"] == "1" {
            snapFoldable(name)
        } else {
            UITestScreenshotStore.capture(app, name: name, testCase: self, settleNanoseconds: 200_000_000)
        }
    }

    // MARK: - Tabs + home secondary

    private func captureTabRootsAndHomeSecondary() {
        relaunch()
        selectTab("首页"); snap("01_tab_home")
        selectTab("记录"); snap("02_tab_records")
        selectTab("计分"); snap("03_tab_score")
        selectTab("计时")
        // Ensure basketball 24s/12s (below the fold on smaller phones) are visible.
        swipePage(up: true)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        snap("04_tab_timer")
        selectTab("我的"); snap("05_tab_me")

        selectTab("首页")
        let newGame = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "新比赛")).firstMatch
        if newGame.waitForExistence(timeout: 4) {
            newGame.tap()
            snap("06_home_new_game_dialog")
            dismissDialog()
        }

        relaunch()
        XCTAssertTrue(tapContaining("常用名称"), "Cannot open Common Names from Home")
        if app.navigationBars["常用名称"].waitForExistence(timeout: 3) {
            snap("07_home_common_names")
            if tapContaining("添加"), app.navigationBars["添加"].waitForExistence(timeout: 3) {
                snap("07b_home_common_names_add")
                dismissDialog()
            }
            navigateBack()
        }

        relaunch()
        XCTAssertTrue(tapContaining("常用地点"), "Cannot open Common Places from Home")
        if app.navigationBars["常用地点"].waitForExistence(timeout: 3) {
            snap("08_home_common_places")
            navigateBack()
        }

        relaunch()
        let identifiedEdit = app.buttons["home_quick_start_edit"]
        let edit = identifiedEdit.exists
            ? identifiedEdit
            : app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "编辑")).firstMatch
        if edit.exists {
            edit.tap()
            snap("09_home_quick_start_edit")
            dismissDialog()
        }
    }

    // MARK: - Scoreboards

    func testCaptureAdditionalScoreboards() {
        captureAllScoreboards(startingAt: scoreboards.count)
    }

    private func captureAllScoreboards(startingAt startIndex: Int = 0) {
        for (index, item) in fullScoreboardCatalog.enumerated().dropFirst(startIndex) {
            XCTContext.runActivity(named: "Scoreboard \(item.id)") { _ in
                relaunch()
                guard selectTab("计分") else {
                    XCTFail("Cannot open Score tab for \(item.id)")
                    return
                }

                scrollUntilExists(identifier: "scoreboard_catalog_\(item.id)")
                let card = app.descendants(matching: .any)["scoreboard_catalog_\(item.id)"]
                if card.waitForExistence(timeout: 2) {
                    card.tap()
                } else {
                    let byLabel = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", item.label)).firstMatch
                    guard byLabel.waitForExistence(timeout: 3) else {
                        XCTFail("Missing scoreboard card: \(item.id)")
                        return
                    }
                    byLabel.tap()
                }

                snap(String(format: "10_%02d_setup_%@", index + 1, item.id), settle: 0.5)
                XCTAssertTrue(tapStart(), "Start button not found for \(item.id)")

                // 部分计分板仅在横屏尺寸下挂载完整的无障碍树。先完成方向切换，
                // 再检查页面标识，避免把“尚未布局”误判为“未打开”。
                if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeLeft }
                RunLoop.current.run(until: Date().addingTimeInterval(0.35))
                revealScoreboardChrome(fromLeftCorner: true)
                let scoreboard = app.descendants(matching: .any)["scoreboard_back_button"]
                XCTAssertTrue(
                    scoreboard.waitForExistence(timeout: 8),
                    "Scoreboard did not open for \(item.id)"
                )

                snap(String(format: "11_%02d_board_%@", index + 1, item.id), settle: 0.6)
                exerciseScoreboardChrome(for: item.id)
            }
        }
    }

    private func openPriorityScoreboardSetup(id: String, label: String, extraArguments: [String] = []) -> Bool {
        relaunch(extraArguments: extraArguments)
        guard selectTab("计分") else { return false }
        scrollUntilExists(identifier: "scoreboard_catalog_\(id)")

        let card = app.descendants(matching: .any)["scoreboard_catalog_\(id)"]
        if card.waitForExistence(timeout: 3), card.isHittable {
            card.tap()
        } else {
            let byLabel = app.buttons.matching(
                NSPredicate(format: "label CONTAINS %@", label)
            ).firstMatch
            guard byLabel.waitForExistence(timeout: 3), byLabel.isHittable else { return false }
            byLabel.tap()
        }

        dismissWatchStartGuideIfNeeded()
        return app.buttons["开始"].waitForExistence(timeout: 4)
            || app.buttons["Start"].waitForExistence(timeout: 1)
            || app.buttons["确认"].waitForExistence(timeout: 1)
    }

    private func dismissWatchStartGuideIfNeeded() {
        let closeButton = app.buttons["linked_score_watch_start_guide_close"]
        if closeButton.waitForExistence(timeout: 0.8), closeButton.isHittable {
            closeButton.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
    }

    private func selectSinglesDoublesMode(doubles: Bool) -> Bool {
        let picker = app.segmentedControls["singles_doubles_picker"]
        guard picker.waitForExistence(timeout: 4) else { return false }

        let optionID = doubles ? "doubles_option" : "singles_option"
        let option = app.buttons[optionID]
        if option.exists, option.isHittable {
            option.tap()
        } else {
            picker.coordinate(
                withNormalizedOffset: CGVector(dx: doubles ? 0.75 : 0.25, dy: 0.5)
            ).tap()
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))

        // Foosball labels these same options 1V1/2V2. The selected control
        // expresses the mode without depending on a sport-specific title.
        if option.exists { return option.isSelected }
        let expected = doubles ? "双打" : "单打"
        return (picker.value as? String) == expected
    }

    private func waitForPriorityScoreboard() -> Bool {
        if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeLeft }
        RunLoop.current.run(until: Date().addingTimeInterval(0.45))
        revealScoreboardChrome(fromLeftCorner: true)
        return app.descendants(matching: .any)["scoreboard_back_button"]
            .waitForExistence(timeout: 8)
    }

    private func assertDoublesPlayersVisible(for id: String) {
        for name in ["红A", "红B", "蓝A", "蓝B"] {
            let player = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", name))
                .firstMatch
            XCTAssertTrue(player.waitForExistence(timeout: 4), "\(id) doubles player is missing: \(name)")
        }
    }

    private func tapPriorityScorePanels() {
        gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))
    }

    private func dismissScoreboardOpeningGuide() {
        let acknowledge = app.buttons["知道了"].firstMatch
        if acknowledge.exists, acknowledge.isHittable { acknowledge.tap() }
    }

    private func openPriorityScoreboardMenu() -> Bool {
        dismissScoreboardOpeningGuide()
        let dialog = app.descendants(matching: .any)["scoreboard_menu_dialog"]
        if dialog.exists { return true }

        revealScoreboardChrome(fromLeftCorner: false)
        let menu = app.descendants(matching: .any)["scoreboard_menu_button"]
        if menu.waitForExistence(timeout: 2), menu.isHittable {
            menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        } else {
            gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.94)).tap()
        }
        if !dialog.waitForExistence(timeout: 1) {
            gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.94)).tap()
        }
        return dialog.waitForExistence(timeout: 3)
    }

    /// 每个计分板都实际操作菜单与撤销，避免截图存在但按钮失效、遮挡或菜单未挂载。
    private func exerciseScoreboardChrome(for id: String) {
        dismissScoreboardOpeningGuide()
        revealScoreboardChrome(fromLeftCorner: false)
        let dialog = app.descendants(matching: .any)["scoreboard_menu_dialog"]
        let menu = app.descendants(matching: .any)["scoreboard_menu_button"]
        if !dialog.exists {
            XCTAssertTrue(menu.waitForExistence(timeout: 3), "Missing menu button for \(id)")
            if menu.exists {
                menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            } else {
                // 控制栏正在淡出时 identifier 仍可能存在但暂不可点，使用其固定右下角热区。
                gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.94)).tap()
            }
        }

        if !dialog.waitForExistence(timeout: 0.5) {
            gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.94)).tap()
        }

        XCTAssertTrue(dialog.waitForExistence(timeout: 3), "Menu did not open for \(id)")
        guard dialog.exists else { return }

        let undoCandidates = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "撤销")
        ).allElementsBoundByIndex
        let undo = undoCandidates.max(by: { $0.frame.midY < $1.frame.midY })
        XCTAssertNotNil(undo, "Menu undo is missing for \(id)")
        if let undo, undo.exists, undo.isHittable {
            undo.tap()
            if id == "basketball_training" {
                // 投篮训练使用独立菜单，撤销后收起。重新打开以继续验证关闭按钮。
                XCTAssertTrue(dialog.waitForNonExistence(timeout: 2), "Training menu did not dismiss after undo")
                XCTAssertTrue(openPriorityScoreboardMenu(), "Training menu did not reopen")
            } else {
                XCTAssertTrue(dialog.exists, "Undo unexpectedly dismissed menu for \(id)")
            }
        }

        var closedViaMenuAction = false
        let close = app.descendants(matching: .any)["scoreboard_menu_close_button"]
        if close.exists, close.isHittable {
            close.tap()
        } else {
            let closeByLabel = app.buttons.matching(
                NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "关闭", "xmark")
            ).firstMatch
            if closeByLabel.waitForExistence(timeout: 1), closeByLabel.isHittable {
                closeByLabel.tap()
            } else {
                // 追分等紧凑布局可能不暴露 xmark 节点；“显示设置”按设计会先关闭菜单。
                let displayByID = app.descendants(matching: .any)["scoreboard_menu_action_displaySettings"]
                let displayByLabel = app.buttons.matching(
                    NSPredicate(format: "label CONTAINS %@", "显示设置")
                ).firstMatch
                let displaySettings = displayByID.exists ? displayByID : displayByLabel
                XCTAssertTrue(displaySettings.waitForExistence(timeout: 2), "Menu close fallback is missing for \(id)")
                if displaySettings.exists {
                    displaySettings.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                    closedViaMenuAction = true
                }
            }
        }
        XCTAssertTrue(dialog.waitForNonExistence(timeout: 2), "Menu did not close for \(id)")

        if closedViaMenuAction { return }
        if id == "nine_ball" {
            openNineBallScoreEditorFromMenu()?.tap()
            return
        }
        let edit = app.descendants(matching: .any)["scoreboard_edit_button"]
        if edit.exists, edit.isHittable {
            edit.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            let done = app.descendants(matching: .any)["scoreboard_edit_button"]
            XCTAssertTrue(done.exists, "Edit control disappeared for \(id)")
            if done.exists, done.isHittable { done.tap() }
        }
    }

    private func openNineBallScoreEditorFromMenu() -> XCUIElement? {
        XCTAssertFalse(app.buttons["scoreboard_edit_button"].exists)
        guard openPriorityScoreboardMenu() else {
            XCTFail("Nine-ball operations menu is unreachable")
            return nil
        }
        let edit = app.buttons["scoreboard_menu_action_scoreboardEdit"].firstMatch
        guard edit.waitForExistence(timeout: 3), edit.isHittable else {
            XCTFail("Nine-ball menu edit is unreachable")
            return nil
        }
        edit.tap()
        let done = app.buttons["scoreboard_edit_done"].firstMatch
        guard done.waitForExistence(timeout: 3), done.isHittable else {
            XCTFail("Nine-ball edit completion is unreachable")
            return nil
        }
        return done
    }

    /// 沉浸模式会自动隐藏控制栏；角落触摸既是产品支持的唤出方式，也是测试前置条件。
    private func revealScoreboardChrome(fromLeftCorner: Bool) {
        let expectedID = fromLeftCorner ? "scoreboard_back_button" : "scoreboard_menu_button"
        if app.descendants(matching: .any)[expectedID].exists { return }
        gestureSurface.coordinate(
            withNormalizedOffset: CGVector(dx: fromLeftCorner ? 0.02 : 0.98, dy: 0.98)
        ).tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    }

    // MARK: - Timers

    private func captureAllTimers() {
        for (index, item) in timers.enumerated() {
            XCTContext.runActivity(named: "Timer \(item.id)") { _ in
                relaunch()
                guard selectTab("计时") else {
                    XCTFail("Cannot open Timer tab for \(item.id)")
                    return
                }

                scrollUntilExists(identifier: "timer_dest_\(item.id)")
                let card = app.descendants(matching: .any)["timer_dest_\(item.id)"]
                if card.waitForExistence(timeout: 3) {
                    for _ in 0..<4 where !card.isHittable {
                        swipePage(up: true)
                        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
                    }
                    card.tap()
                } else {
                    // Labels may be "篮球 24 秒" / "Basketball 24s" depending on locale strings.
                    let altLabels = [
                        item.label,
                        item.label.replacingOccurrences(of: "篮球24秒", with: "篮球 24"),
                        item.label.replacingOccurrences(of: "篮球12秒", with: "篮球 12"),
                        item.label.replacingOccurrences(of: "篮球24秒", with: "24"),
                        item.label.replacingOccurrences(of: "篮球12秒", with: "12"),
                    ]
                    var tapped = false
                    for label in altLabels {
                        let byLabel = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
                        if byLabel.waitForExistence(timeout: 1.5) {
                            byLabel.tap()
                            tapped = true
                            break
                        }
                    }
                    guard tapped else {
                        XCTFail("Missing timer card: \(item.id)")
                        return
                    }
                }

                if item.needsSetup {
                    snap(String(format: "20_%02d_timer_setup_%@", index + 1, item.id), settle: 0.4)
                    XCTAssertTrue(tapStart(), "Timer start button not found for \(item.id)")
                }

                if !isDuoWalkthrough { XCUIDevice.shared.orientation = .landscapeLeft }
                RunLoop.current.run(until: Date().addingTimeInterval(1.0))
                snap(String(format: "21_%02d_timer_%@", index + 1, item.id), settle: 0.5)
            }
        }
    }

    // MARK: - Tools

    private func captureAllTools() {
        openToolsListFromHome()
        XCTAssertTrue(
            app.navigationBars["工具"].waitForExistence(timeout: 4)
                || app.staticTexts["比赛工具"].waitForExistence(timeout: 2)
                || app.staticTexts["其他工具"].waitForExistence(timeout: 2),
            "Tools list did not open"
        )
        snap("30_tools_list")

        for (index, item) in tools.enumerated() {
            XCTContext.runActivity(named: "Tool \(item.id)") { _ in
                if !app.descendants(matching: .any)["tool_card_\(item.id)"].exists {
                    openToolsListFromHome()
                }

                let card = app.descendants(matching: .any)["tool_card_\(item.id)"]
                if card.waitForExistence(timeout: 3) {
                    for _ in 0..<6 where !card.isHittable {
                        swipePage(up: true)
                    }
                    card.tap()
                } else {
                    let labels = [item.label, item.label.replacingOccurrences(of: "哨子", with: "哨声")]
                    var tapped = false
                    for label in labels {
                        let byLabel = app.descendants(matching: .any)
                            .matching(NSPredicate(format: "label CONTAINS %@", label))
                            .firstMatch
                        if byLabel.waitForExistence(timeout: 2) {
                            byLabel.tap()
                            tapped = true
                            break
                        }
                    }
                    guard tapped else {
                        XCTFail("Missing tool: \(item.id)")
                        return
                    }
                }

                RunLoop.current.run(until: Date().addingTimeInterval(0.8))
                snap(String(format: "31_%02d_tool_%@", index + 1, item.id), settle: item.id == "flip_coin" ? 5 : 0.8)
                navigateBack()
            }
        }
    }

    private func openToolsListFromHome() {
        if isDuoWalkthrough {
            // Regular Home already contains every tool and omits the compact
            // "all tools" header. Open Home's production tools route, then walk
            // every destination through the rendered catalog.
            relaunch(extraArguments: ["-UITestOpenTools"], waitForTabBar: false, orientation: nil)
            XCTAssertTrue(app.navigationBars["工具"].waitForExistence(timeout: 8))
            return
        }
        relaunch()
        selectTab("首页")
        for _ in 0..<6 { swipePage(up: true) }

        let allTools = app.descendants(matching: .any)["home_all_tools_button"]
        if allTools.waitForExistence(timeout: 3) {
            allTools.tap()
            return
        }

        // Fallback for older accessibility trees
        let chevron = app.buttons.matching(NSPredicate(format: "label == %@", "chevron.right")).firstMatch
        if chevron.exists {
            chevron.tap()
            return
        }
        let toolsText = app.staticTexts["工具"]
        if toolsText.exists {
            toolsText.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        }
    }

    // MARK: - Me

    /// Read-only forms: never save an account change or publish feedback.
    private func captureDuoMeForms() {
        for (identifier, name) in [
            ("scoreboard_touch_guard_toggle_help", "me_forms_01_touch_guard_help"),
            ("scoreboard_double_tap_subtract_toggle_help", "me_forms_02_double_tap_help"),
            ("official_breaks_toggle_help", "me_forms_03_official_break_help")
        ] {
            relaunch()
            XCTAssertTrue(selectTab("我的"))
            tapSettingsEntry("settings_scoreboard_entry", fallback: "计分设置")
            let help = app.buttons[identifier].firstMatch
            for _ in 0..<3 where !help.isHittable { swipePage(up: true) }
            XCTAssertTrue(help.exists && help.isHittable)
            guard help.exists, help.isHittable else { continue }
            help.tap()
            snap(name)
        }

        relaunch(extraArguments: ["-UITestFakeSession"])
        XCTAssertTrue(selectTab("我的"))
        tapSettingsEntry("settings_account_entry", fallback: "账号")
        let nickname = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "昵称")).firstMatch
        XCTAssertTrue(nickname.waitForExistence(timeout: 4))
        if nickname.exists, nickname.isHittable {
            nickname.tap()
            let nameField = app.textFields["请输入昵称"].firstMatch
            XCTAssertTrue(nameField.waitForExistence(timeout: 4))
            nameField.tap()
            nameField.typeText(" Review")
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8), "Software keyboard must be visible for the nickname checkpoint")
            snap("me_forms_04_nickname_keyboard_no_save")
        }

        relaunch(extraArguments: ["-UITestFakeSession"])
        XCTAssertTrue(selectTab("我的"))
        tapSettingsEntry("settings_feedback_entry", fallback: "反馈")
        let create = app.buttons["新建反馈"].firstMatch
        XCTAssertTrue(create.waitForExistence(timeout: 8))
        guard create.exists, create.isHittable else { return }
        create.tap()
        XCTAssertTrue(app.textFields["请输入反馈标题"].firstMatch.waitForExistence(timeout: 5))
        snap("me_forms_05_feedback_create_no_publish")
        swipePage(up: true)
        snap("me_forms_06_feedback_create_lower")
        swipePage(up: false)
        for (label, name) in [("功能建议", "me_forms_07_feedback_feature"), ("问题反馈", "me_forms_08_feedback_bug")] {
            let kind = app.buttons[label].firstMatch
            for _ in 0..<3 where !kind.isHittable { swipePage(up: false) }
            XCTAssertTrue(kind.exists && kind.isHittable)
            if kind.exists, kind.isHittable { kind.tap(); snap(name) }
        }
        for (identifier, title, name) in [
            ("settings_about_terms_link", "用户协议", "me_forms_09_terms_web"),
            ("settings_about_privacy_link", "隐私政策", "me_forms_11_privacy_web")
        ] {
            relaunch()
            XCTAssertTrue(selectTab("我的"))
            tapSettingsEntry("settings_about_entry", fallback: "关于我们")
            let link = app.descendants(matching: .any)[identifier].firstMatch
            XCTAssertTrue(link.waitForExistence(timeout: 4))
            guard link.exists, link.isHittable else { XCTFail("Missing About link: " + identifier); continue }
            link.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
            let web = app.webViews.firstMatch
            XCTAssertTrue(web.waitForExistence(timeout: 8))
            XCTAssertTrue(web.staticTexts.firstMatch.waitForExistence(timeout: 15), "Legal web content must actually load")
            XCTAssertFalse(app.buttons["web_load_retry_button"].exists)
            snap(name)
            swipePage(up: true)
            snap(name + "_lower")
        }
    }

    private func captureMeSecondaryPages() {
        relaunch()
        selectTab("我的")
        snap("40_me_root")

        tapSettingsEntry("settings_scoreboard_entry", fallback: "计分设置")
        XCTAssertTrue(app.navigationBars["计分设置"].waitForExistence(timeout: 5))
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        snap("41_me_scoreboard_settings")
        if isDuoWalkthrough {
            for page in 1...3 {
                swipePage(up: true)
                snap("41_me_scoreboard_settings_page_\(page)")
            }
        }
        closeMeDestination("settings_scoreboard_sheet_close")

        selectTab("我的")
        let watchEntry = app.descendants(matching: .any)["settings_watch_link_entry"].firstMatch
        if watchEntry.exists {
            if watchEntry.frame.midY > app.frame.maxY - 100 {
                swipePage(up: true)
            }
            watchEntry.tap()
            if app.navigationBars["手表联动"].waitForExistence(timeout: 5)
                || app.navigationBars["Watch Link"].exists
                || app.descendants(matching: .any)["watch_sync_troubleshooting"].exists {
                snap("41b_me_watch_link")
            } else {
                XCTFail("Watch Link did not open")
            }
            navigateBack()
        }

        selectTab("我的")
        tapRow("外观")
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        snap("42_me_appearance")
        if isDuoWalkthrough, let system = app.buttons.matching(NSPredicate(format: "label == %@", "跟随系统"))
            .allElementsBoundByIndex.first(where: { $0.isHittable }) {
            system.tap()
        } else {
            dismissDialog()
        }

        selectTab("我的")
        tapSettingsEntry("settings_faq_entry", fallback: "常见问题")
        XCTAssertTrue(app.navigationBars["常见问题"].waitForExistence(timeout: 5))
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        snap("43_me_faq")
        if isDuoWalkthrough {
            let questions = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "settings_faq_question_")).allElementsBoundByIndex
            for (index, question) in questions.prefix(4).enumerated() where question.isHittable {
                question.tap()
                snap("43_me_faq_answer_\(index + 1)")
            }
        }
        closeMeDestination("settings_faq_sheet_close")

        selectTab("我的")
        tapSettingsEntry("settings_about_entry", fallback: "关于我们")
        XCTAssertTrue(app.navigationBars["关于我们"].waitForExistence(timeout: 5))
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        snap("44_me_about")
        closeMeDestination("settings_about_sheet_close")
    }

    // MARK: - Schedule / records / sync

    /// Creates only a local simulator appointment, with notifications disabled.
    private func captureDuoScheduleDetails() {
        captureScheduleFlow()
        let location = app.textFields["输入地点"].firstMatch
        for _ in 0..<4 where !location.isHittable { swipePage(up: true) }
        XCTAssertTrue(location.isHittable)
        location.tap()
        let locationName = "Duo Court " + String(Int(Date().timeIntervalSince1970))
        location.typeText(locationName)
        let finishInput = app.buttons["booking_finish_input"].firstMatch
        XCTAssertTrue(finishInput.waitForExistence(timeout: 5))
        finishInput.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        for _ in 0..<4 { swipePage(up: true) }
        for label in ["2 小时前", "30 分钟前", "15 分钟前"] {
            let chip = app.buttons[label].firstMatch
            for _ in 0..<5 where !chip.isHittable { swipePage(up: false) }
            XCTAssertTrue(chip.exists && chip.isHittable && chip.isEnabled, "Reminder chip must be visible")
            if chip.exists, chip.isHittable, chip.isEnabled, chip.isSelected { chip.tap() }
            XCTAssertFalse(chip.isSelected, "Reminder must be off before saving the local QA appointment")
        }
        snap("schedule_01_local_form_lower_no_notifications")
        let save = app.buttons["保存"].firstMatch
        // Compact native sheets may collapse their navigation items while
        // scrolling. Bring the form header back before tapping its Save action.
        for _ in 0..<8 where !save.exists || !save.isHittable { swipePage(up: false) }
        XCTAssertTrue(save.waitForExistence(timeout: 3) && save.isHittable && save.isEnabled)
        snap("schedule_01b_local_ready_to_save")
        save.tap()
        XCTAssertTrue(app.navigationBars["我的球局"].waitForExistence(timeout: 5))
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", locationName)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 4))
        row.tap()
        XCTAssertTrue(app.navigationBars["球局详情"].waitForExistence(timeout: 4))
        snap("schedule_02_local_detail")
        XCTAssertTrue(tapFirstHittableButton(containing: "编辑", maxScrolls: 3))
        XCTAssertTrue(app.textFields["输入地点"].firstMatch.waitForExistence(timeout: 4))
        snap("schedule_03_local_edit")
        for _ in 0..<3 { swipePage(up: true) }
        snap("schedule_04_local_edit_lower")
        let close = app.buttons["modal_close_button"].firstMatch
        for _ in 0..<8 where !close.exists || !close.isHittable { swipePage(up: false) }
        XCTAssertTrue(close.waitForExistence(timeout: 3) && close.isHittable)
        close.tap()
        XCTAssertTrue(app.navigationBars["球局详情"].waitForExistence(timeout: 4))
        XCTAssertTrue(tapFirstHittableButton(containing: "取消预约", maxScrolls: 3))
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 3))
        snap("schedule_05_local_cancel_confirmation")
        app.alerts.buttons["取消"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["球局详情"].exists)
    }

    private func captureScheduleFlow() {
        relaunch()
        selectTab("首页")
        for _ in 0..<4 { swipePage(up: true) }

        let scheduleEntry = app.descendants(matching: .any)["home_schedule_all_button"]
        if scheduleEntry.waitForExistence(timeout: 3) {
            scheduleEntry.tap()
        } else {
            // Prefer the section chevron over the empty-state "预约新球局" CTA
            let chevron = app.buttons.matching(NSPredicate(format: "label == %@", "我的球局")).firstMatch
            if chevron.waitForExistence(timeout: 2) {
                chevron.tap()
            } else {
                tapContaining("查看全部")
            }
        }

        XCTAssertTrue(
            app.navigationBars.matching(NSPredicate(format: "identifier CONTAINS %@ OR label CONTAINS %@", "我的球局", "我的球局")).firstMatch.waitForExistence(timeout: 4)
                || app.staticTexts["暂无待进行球局"].waitForExistence(timeout: 2)
                || app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "预约新球局")).firstMatch.waitForExistence(timeout: 2),
            "Schedule list did not open"
        )
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        snap("50_schedule_list")

        let createTapped = tapFirstHittableButton(containing: "预约新球局", maxScrolls: 3)
            || tapFirstHittableButton(containing: "预约", maxScrolls: 1)
        if createTapped {
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
            snap("51_schedule_create")
        }
    }

    private func captureRecordsAndLocalSync() {
        relaunch()
        selectTab("记录")
        snap("60_records_root")
        // Local sync entry removed from the app; keep records-only capture.
    }

    // MARK: - Helpers

    @discardableResult
    private func tapFirstHittableButton(containing label: String, maxScrolls: Int) -> Bool {
        for pass in 0...maxScrolls {
            let candidates = app.buttons
                .matching(NSPredicate(format: "label CONTAINS %@", label))
                .allElementsBoundByIndex
            if let button = candidates.first(where: { $0.isHittable }) {
                button.tap()
                return true
            }
            if pass < maxScrolls {
                swipePage(up: true)
                RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            }
        }
        return false
    }

    private func scrollUntilExists(identifier: String) {
        let target = app.descendants(matching: .any)[identifier].firstMatch
        for _ in 0..<10 {
            if target.exists, target.isHittable { return }
            swipePage(up: true)
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        for _ in 0..<10 {
            if target.exists, target.isHittable { return }
            swipePage(up: false)
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
    }

    /// Duo's application frame can retain swapped axes while each window and
    /// scroll container reports its real bounds. Keep gestures in visible content.
    private func swipePage(up: Bool) {
        guard isDuoWalkthrough else {
            if up { app.swipeUp() } else { app.swipeDown() }
            return
        }
        let containers = app.scrollViews.allElementsBoundByIndex
            + app.collectionViews.allElementsBoundByIndex + app.tables.allElementsBoundByIndex
        let surface = containers.last(where: { $0.exists && $0.isHittable && $0.frame.height > 150 })
            ?? app.windows.firstMatch
        let frame = surface.frame
        var height = frame.height
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists {
            height = min(height, keyboard.frame.minY - frame.minY - 50)
        }
        guard height > 100 else { return }
        let origin = surface.coordinate(withNormalizedOffset: .zero)
        let top = origin.withOffset(CGVector(dx: frame.width * 0.5, dy: height * 0.25))
        let bottom = origin.withOffset(CGVector(dx: frame.width * 0.5, dy: height * 0.8))
        if up { bottom.press(forDuration: 0.05, thenDragTo: top) }
        else { top.press(forDuration: 0.05, thenDragTo: bottom) }
    }

    @discardableResult
    private func tapStart() -> Bool {
        // 首次进入支持手表联动的项目时，关闭锚定在手表按钮上的一次性引导。
        let guideDismiss = app.buttons["linked_score_watch_start_guide_close"]
        if guideDismiss.waitForExistence(timeout: 0.8), guideDismiss.isHittable {
            guideDismiss.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        for label in ["开始", "Start", "确认"] {
            let button = app.buttons[label].firstMatch
            if button.waitForExistence(timeout: 1.2), button.isHittable {
                button.tap()
                return true
            }
            let fuzzy = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
            if fuzzy.exists, fuzzy.isHittable {
                fuzzy.tap()
                return true
            }
        }
        return false
    }

    @discardableResult
    private func tapContaining(_ text: String) -> Bool {
        for _ in 0..<10 {
            let button = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
            if button.waitForExistence(timeout: 0.5) {
                if button.isHittable {
                    button.tap()
                    return true
                }

                let window = app.windows.firstMatch
                let windowFrame = window.exists ? window.frame : app.frame
                let buttonFrame = button.frame
                if buttonFrame.maxY < windowFrame.minY {
                    swipePage(up: false)
                } else {
                    swipePage(up: true)
                }
            } else {
                swipePage(up: true)
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return false
    }

    private func tapRow(_ text: String) {
        let candidates: [XCUIElement] = [
            app.buttons[text],
            app.staticTexts[text],
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch,
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        ]
        for el in candidates where el.waitForExistence(timeout: 2) {
            if el.isHittable {
                el.tap()
                return
            }
            el.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            return
        }
    }

    private func tapSettingsEntry(_ identifier: String, fallback: String) {
        let entry = app.descendants(matching: .any)[identifier]
        if entry.waitForExistence(timeout: 3) {
            entry.tap()
            return
        }
        tapRow(fallback)
    }

    private func closeMeDestination(_ sheetCloseIdentifier: String) {
        guard UITestScreenshotStore.devicePrefix == "iPad" else {
            navigateBack()
            return
        }

        let closeButton = app.buttons[sheetCloseIdentifier]
        XCTAssertTrue(
            closeButton.waitForExistence(timeout: 3),
            "Missing iPad settings sheet close button: \(sheetCloseIdentifier)"
        )
        closeButton.tap()

        let sheetIdentifier = String(sheetCloseIdentifier.dropLast("_close".count))
        let sheet = app.descendants(matching: .any)[sheetIdentifier]
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "iPad settings sheet did not close")
    }

    private func navigateBack() {
        let explicitBack = app.buttons.matching(identifier: "BackButton").firstMatch
        if explicitBack.exists, explicitBack.isHittable {
            explicitBack.tap()
            return
        }
        if app.navigationBars.buttons.element(boundBy: 0).exists {
            let back = app.navigationBars.buttons.element(boundBy: 0)
            if back.isHittable {
                back.tap()
                return
            }
        }
        for label in ["返回", "关闭", "Close", "Back"] {
            if let button = app.buttons.matching(NSPredicate(format: "label == %@", label))
                .allElementsBoundByIndex.first(where: { $0.isHittable }) {
                button.tap()
                return
            }
        }
        let start = gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
        let end = gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    private func dismissDialog() {
        for label in ["取消", "关闭", "Cancel", "Close", "完成", "Done"] {
            if let button = app.buttons.matching(NSPredicate(format: "label == %@", label))
                .allElementsBoundByIndex.first(where: { $0.isHittable }) {
                button.tap()
                return
            }
        }
        swipePage(up: false)
    }

    // MARK: - Temporary Three-Pool QA captures (remove before commit)

    private func qaTap(_ label: String, scroll: Bool = true) -> Bool {
        for _ in 0..<10 {
            let button = app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
            if button.exists, button.isHittable { button.tap(); return true }
            if !scroll { break }
            swipePage(up: true)
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        let fallback = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
        if fallback.exists, fallback.isHittable { fallback.tap(); return true }
        return false
    }

    private func qaWait(_ id: String, timeout: TimeInterval = 8) -> Bool {
        let el = app.descendants(matching: .any)[id].firstMatch
        return el.waitForExistence(timeout: timeout)
    }

    func testQABilliardsCatalogEntries() {
        continueAfterFailure = false
        defer { app?.terminate() }
        relaunch()
        snap("pool_launch_home", settle: 1.0)
        XCTAssertTrue(selectTab("计分"))
        scrollUntilExists(identifier: "scoreboard_catalog_snooker")
        let entries = [("billiards", "普通台球"), ("eight_ball", "黑八"), ("nine_ball", "追分"), ("snooker", "斯诺克")]
        for (id, title) in entries {
            let card = app.buttons["scoreboard_catalog_\(id)"].firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 3))
            XCTAssertEqual(card.label, title)
        }
        snap("billiards_catalog")
    }

    func testQAPlainBilliardsHelp() {
        continueAfterFailure = false
        defer { app?.terminate() }
        XCTAssertTrue(openPriorityScoreboardSetup(id: "billiards", label: "普通台球"))
        snap("qa_plain_billiards_setup")
    }

    private func assertThreePoolSummaryColumns(_ labels: [String], closeID: String) {
        for label in labels {
            let column = app.staticTexts[label].firstMatch
            XCTAssertTrue(column.isHittable, label)
            XCTAssertGreaterThanOrEqual(column.frame.width, 12, label)
        }
        let close = app.buttons[closeID]
        XCTAssertTrue(close.isHittable)
        XCTAssertGreaterThanOrEqual(close.frame.width, 70)
    }

    func testQAThreePoolSetupRotation() {
        continueAfterFailure = false
        defer { app?.terminate() }
        XCTAssertTrue(openPriorityScoreboardSetup(id: "eight_ball", label: "黑八"))
        snap("qa_trio_setup_race")
        XCTAssertTrue(qaTap("三人"))
        XCTAssertTrue(qaTap("车轮战"))
        snap("qa_trio_setup_rotation")
        XCTAssertTrue(tapStart())
        XCTAssertTrue(qaWait("rotation_seat_0", timeout: 10))
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        snap("qa_trio_rotation_board")
        XCTAssertTrue(openPriorityScoreboardMenu())
        XCTAssertTrue(qaTapID("scoreboard_menu_action_edit", scroll: true))
        XCTAssertTrue(qaTapID("trio_name_field_2"))
        snap("trio_rotation_edit_names")
        let save = app.buttons["trio_names_save"]
        XCTAssertTrue(save.isHittable)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(save.frame))
        if app.keyboards.firstMatch.exists {
            XCTAssertFalse(app.keyboards.firstMatch.frame.intersects(save.frame))
        }
        save.tap()
        XCTAssertTrue(qaWait("rotation_seat_0"))
        app.descendants(matching: .any)["rotation_seat_0"].firstMatch.tap()
        XCTAssertTrue(qaWait("rotation_continue"))
        for id in ["rotation_undo", "rotation_finish", "rotation_keep", "rotation_continue"] {
            let action = app.buttons[id]
            XCTAssertTrue(action.isHittable)
            XCTAssertGreaterThanOrEqual(action.frame.width, 70, id)
        }
        for id in ["rotation_finish", "rotation_keep"] {
            XCTAssertEqual(app.buttons[id].frame.width, app.buttons["rotation_continue"].frame.width, accuracy: 2)
        }
        XCTAssertEqual(app.buttons["rotation_continue"].label, "确认轮换上场")
        snap("qa_trio_rotation_result")
        XCTAssertTrue(qaTapID("rotation_keep"))
        XCTAssertEqual(app.buttons["rotation_keep"].label, "确认继续对局")
        snap("trio_rotation_keep_preview")
        app.descendants(matching: .any)["rotation_result_records"].firstMatch.tap()
        XCTAssertTrue(qaWait("rotation_log_close"))
        snap("qa_trio_rotation_log")
        app.descendants(matching: .any)["rotation_log_close"].firstMatch.tap()
        XCTAssertTrue(qaWait("rotation_finish"))
        XCTAssertEqual(app.buttons["rotation_keep"].label, "确认继续对局")
        XCTAssertTrue(qaTapID("rotation_keep"))
        XCTAssertTrue(qaWait("rotation_breaker_confirm"))
        XCTAssertTrue(qaTapID("rotation_breaker_1"))
        XCTAssertTrue(qaTapID("rotation_breaker_confirm"))
        XCTAssertTrue(qaWait("rotation_seat_1"))
        let records = app.descendants(matching: .any)["rotation_records"].firstMatch
        XCTAssertTrue(records.label.contains("续战"))
        snap("trio_rotation_rematch")
        XCTAssertTrue(qaTapID("rotation_seat_1"))
        XCTAssertTrue(qaWait("rotation_continue"))
        XCTAssertEqual(app.buttons["rotation_continue"].label, "确认轮换上场")
        XCTAssertTrue(qaTapID("rotation_keep"))
        XCTAssertTrue(app.staticTexts["已连休 2 局"].waitForExistence(timeout: 3))
        snap("trio_rotation_rest_streak")
        XCTAssertTrue(qaTapID("rotation_result_records"))
        XCTAssertTrue(qaTapID("rotation_tab_log"))
        XCTAssertTrue(app.staticTexts["续战"].waitForExistence(timeout: 3))
        snap("trio_rotation_flow")
        XCTAssertTrue(qaTapID("rotation_log_close"))
        XCTAssertTrue(qaWait("rotation_keep"))
        XCTAssertTrue(qaTapID("rotation_continue"))
        XCTAssertEqual(app.buttons["rotation_continue"].label, "确认轮换上场")
        XCTAssertTrue(qaTapID("rotation_continue"))
        XCTAssertTrue(qaWait("rotation_seat_2"))
        XCTAssertFalse(records.label.contains("续战"))
        XCTAssertTrue(qaTapID("rotation_seat_2"))
        XCTAssertTrue(qaTapID("rotation_undo"))
        XCTAssertTrue(qaWait("rotation_seat_2"))
        XCTAssertTrue(qaTapID("rotation_seat_2"))
        XCTAssertTrue(qaWait("rotation_finish"))
        app.descendants(matching: .any)["rotation_finish"].firstMatch.tap()
        XCTAssertTrue(qaWait("rotation_details"))
        assertThreePoolSummaryColumns(["出场", "胜率", "最高连胜"], closeID: "rotation_summary_close")
        snap("qa_trio_rotation_summary")
        app.descendants(matching: .any)["rotation_details"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["三人车轮战"].waitForExistence(timeout: 8))
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        snap("qa_trio_rotation_detail", settle: 1.0)
    }

    func testQAThreePoolFiveBall() {
        continueAfterFailure = false
        defer { app?.terminate() }
        XCTAssertTrue(openPriorityScoreboardSetup(id: "eight_ball", label: "黑八"))
        XCTAssertTrue(qaTap("三人"))
        XCTAssertTrue(qaTap("分组五球"))
        snap("qa_trio_setup_five")
        let help = app.buttons["rotation_setup_help"]
        XCTAssertTrue(help.isHittable)
        help.tap()
        XCTAssertTrue(app.buttons["rotation_guide_close"].waitForExistence(timeout: 5))
        snap("qa_trio_five_help")
        app.buttons["rotation_guide_close"].tap()
        scrollUntilExists(identifier: "trio_allocation")
        XCTAssertTrue(app.buttons["随机分组"].firstMatch.isHittable)
        snap("qa_trio_group_picker")
        XCTAssertTrue(qaTap("随机分组", scroll: false))
        snap("qa_trio_setup_five_random")
        XCTAssertTrue(tapStart())
        XCTAssertTrue(qaWait("trio_pot", timeout: 10))
        RunLoop.current.run(until: Date().addingTimeInterval(5.0))
        snap("qa_trio_five_board_drawn", settle: 1.0)
        app.descendants(matching: .any)["trio_pot"].firstMatch.tap()
        let pick = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'trio_pick_'")).firstMatch
        XCTAssertTrue(pick.waitForExistence(timeout: 4))
        snap("qa_trio_pot_popup")
        pick.tap()
        let confirm = app.buttons["trio_confirm_pick"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        snap("qa_trio_five_after_pot")
        // pot remaining four balls to trigger the rack result panel
        for _ in 2...5 {
            XCTAssertTrue(qaWait("trio_pot", timeout: 4))
            app.descendants(matching: .any)["trio_pot"].firstMatch.tap()
            let nextPick = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'trio_pick_'")).firstMatch
            XCTAssertTrue(nextPick.waitForExistence(timeout: 4))
            nextPick.tap()
            let nextConfirm = app.buttons["trio_confirm_pick"]
            XCTAssertTrue(nextConfirm.waitForExistence(timeout: 4))
            nextConfirm.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        }
        XCTAssertTrue(qaWait("trio_result_log", timeout: 6))
        for id in ["trio_undo", "trio_finish", "trio_continue"] {
            let action = app.buttons[id]
            XCTAssertTrue(action.isHittable)
            XCTAssertGreaterThanOrEqual(action.frame.width, 70, id)
        }
        snap("qa_trio_five_result")
        app.descendants(matching: .any)["trio_result_log"].firstMatch.tap()
        XCTAssertTrue(qaWait("trio_log_close"))
        snap("qa_trio_five_log")
        app.descendants(matching: .any)["trio_log_close"].firstMatch.tap()
        XCTAssertTrue(qaWait("trio_continue"))
        app.descendants(matching: .any)["trio_continue"].firstMatch.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        snap("qa_trio_five_next_rack")
        XCTAssertTrue(openPriorityScoreboardMenu())
        let finish = app.descendants(matching: .any)["scoreboard_menu_action_finish"].firstMatch
        XCTAssertTrue(finish.waitForExistence(timeout: 3))
        finish.tap()
        XCTAssertTrue(qaWait("trio_finish_confirm"))
        snap("qa_trio_five_finish_confirm")
        app.descendants(matching: .any)["trio_finish_confirm"].firstMatch.tap()
        XCTAssertTrue(qaWait("trio_details"))
        assertThreePoolSummaryColumns(["进球", "犯规", "胜局"], closeID: "trio_summary_close")
        snap("qa_trio_five_summary")
        app.descendants(matching: .any)["trio_details"].firstMatch.tap()
        XCTAssertFalse(app.staticTexts["未找到记录"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "分组五球")).firstMatch.waitForExistence(timeout: 8))
        snap("qa_trio_five_detail")
    }

    func testQAThreePoolSuit() {
        continueAfterFailure = false
        defer { app?.terminate() }
        XCTAssertTrue(openPriorityScoreboardSetup(id: "eight_ball", label: "黑八"))
        XCTAssertTrue(qaTap("三人"))
        XCTAssertTrue(qaTap("花色计分"))
        snap("qa_trio_setup_suit")
        scrollUntilExists(identifier: "trio_bonus_settings")
        app.buttons["trio_bonus_settings"].tap()
        XCTAssertTrue(app.textFields["trio_first_points_input"].exists)
        XCTAssertTrue(app.textFields["trio_next_points_input"].exists)
        snap("qa_trio_bonus_expanded")
        XCTAssertTrue(tapStart())
        XCTAssertTrue(qaWait("trio_pot", timeout: 10))
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        snap("qa_trio_suit_board")
        app.descendants(matching: .any)["trio_pot"].firstMatch.tap()
        XCTAssertTrue(qaWait("trio_suit_1"))
        snap("qa_trio_suit_popup")
        let confirmPot = app.buttons["trio_confirm_pot"]
        XCTAssertFalse(confirmPot.isEnabled)
        app.descendants(matching: .any)["trio_suit_1"].firstMatch.tap()
        XCTAssertTrue(confirmPot.isEnabled)
        snap("qa_trio_suit_selected")
        confirmPot.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        snap("qa_trio_suit_first_pot")
        app.descendants(matching: .any)["trio_miss"].firstMatch.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        snap("qa_trio_suit_after_miss")
        app.descendants(matching: .any)["trio_foul"].firstMatch.tap()
        XCTAssertTrue(qaWait("trio_confirm_foul"))
        snap("qa_trio_foul_popup")
        app.descendants(matching: .any)["trio_confirm_foul"].firstMatch.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        snap("qa_trio_suit_after_foul")
        app.descendants(matching: .any)["rotation_records"].firstMatch.tap()
        XCTAssertTrue(qaWait("trio_log_close"))
        snap("qa_trio_suit_log")
        app.descendants(matching: .any)["trio_log_close"].firstMatch.tap()
        // finish match via menu
        XCTAssertTrue(openPriorityScoreboardMenu())
        let finish = app.descendants(matching: .any)["scoreboard_menu_action_finish"].firstMatch
        XCTAssertTrue(finish.waitForExistence(timeout: 3))
        finish.tap()
        XCTAssertTrue(qaWait("trio_finish_confirm"))
        snap("qa_trio_finish_confirm")
        app.descendants(matching: .any)["trio_finish_confirm"].firstMatch.tap()
        XCTAssertTrue(qaWait("trio_details"))
        assertThreePoolSummaryColumns(["进球", "未进球", "犯规", "总分"], closeID: "trio_summary_close")
        snap("qa_trio_suit_summary")
        app.descendants(matching: .any)["trio_details"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["三人黑八 · 花色计分"].waitForExistence(timeout: 8))
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        snap("qa_trio_suit_detail", settle: 1.0)
    }

    func testQAThreePoolRackEndToast() {
        continueAfterFailure = false
        defer { app?.terminate() }
        XCTAssertTrue(openPriorityScoreboardSetup(id: "eight_ball", label: "黑八"))
        XCTAssertTrue(qaTap("三人"))
        XCTAssertTrue(qaTap("花色计分"))
        XCTAssertTrue(tapStart())
        for number in 1...2 {
            XCTAssertTrue(qaTapID("trio_pot", timeout: 12))
            XCTAssertTrue(qaTapID("trio_suit_1"))
            XCTAssertTrue(qaTapID("trio_confirm_pot"))
            XCTAssertTrue(qaTapID("trio_eight"))
            XCTAssertTrue(qaTapID("trio_eight_proceed"))
            let priority = app.buttons["trio_eight_priority"]
            XCTAssertTrue(priority.waitForExistence(timeout: 4))
            XCTAssertTrue(priority.isSelected)
            let confirm = app.buttons["trio_confirm_black"]
            XCTAssertEqual(confirm.label, "确认 +2 · 本局 3 分")
            if number == 2 {
                XCTAssertTrue(qaTapID("trio_eight_rotation"))
                XCTAssertTrue(app.buttons["trio_eight_rotation"].isSelected)
                XCTAssertEqual(confirm.label, "确认 +1 · 本局 2 分")
            }
            XCTAssertTrue(qaTapID("trio_confirm_black"))
            let toast = app.staticTexts["three_pool_toast"].firstMatch
            XCTAssertEqual(toast.label, "第 \(number) 局结束")
            let toastFrame = toast.frame
            snap("three_pool_toast_\(number)", settle: 0.05)
            for id in ["trio_undo", "trio_finish", "trio_continue"] {
                let button = app.buttons[id].firstMatch
                XCTAssertTrue(button.isHittable)
                XCTAssertFalse(button.frame.intersects(toastFrame), id)
            }
            if number == 1 { XCTAssertTrue(qaTapID("trio_continue")) }
        }
    }

    func testQAThreePoolFreeBallLongName() {
        continueAfterFailure = false
        defer { app?.terminate() }
        XCTAssertTrue(openPriorityScoreboardSetup(id: "eight_ball", label: "黑八"))
        XCTAssertTrue(qaTap("三人"))
        XCTAssertTrue(qaTap("花色计分"))
        XCTAssertTrue(tapStart())
        XCTAssertTrue(qaWait("trio_foul", timeout: 12))
        XCTAssertTrue(openPriorityScoreboardMenu())
        XCTAssertTrue(qaTapID("scoreboard_menu_action_edit", scroll: true))
        XCTAssertTrue(qaTapID("trio_name_field_1"))
        let longName = "International Billiards Championship Player"
        app.textFields["trio_name_field_1"].typeText(longName)
        XCTAssertTrue(qaTapID("trio_names_save"))
        XCTAssertTrue(qaTapID("trio_foul"))
        XCTAssertTrue(qaTapID("trio_free_ball"))
        XCTAssertTrue(qaWait("trio_free_solid"))
        let caption = app.staticTexts["选花色"].firstMatch
        let name = app.staticTexts["trio_foul_next_player"]
        snap("trio_foul_long_name")
        XCTAssertTrue(caption.exists && name.exists)
        XCTAssertTrue(name.label.contains(longName))
        XCTAssertEqual(name.frame.midY, caption.frame.midY, accuracy: 2)
        XCTAssertLessThanOrEqual(name.frame.maxX, caption.frame.minX)
        XCTAssertLessThanOrEqual(caption.frame.maxX, app.buttons["trio_free_stripe"].frame.maxX)
    }

    func testQAThreePoolSuitFreeBallBlackEight() {
        continueAfterFailure = false
        defer { app?.terminate() }
        XCTAssertTrue(openPriorityScoreboardSetup(id: "eight_ball", label: "黑八"))
        XCTAssertTrue(qaTap("三人"))
        XCTAssertTrue(qaTap("花色计分"))
        scrollUntilExists(identifier: "trio_bonus_settings")
        snap("qa_trio_suit_setup_bonus_collapsed")
        let bonus = app.buttons["trio_bonus_settings"]
        if bonus.waitForExistence(timeout: 2), bonus.isHittable {
            bonus.tap()
            XCTAssertTrue(app.textFields["trio_first_points_input"].waitForExistence(timeout: 3))
            snap("qa_trio_suit_setup_bonus_expanded")
        }
        XCTAssertTrue(tapStart())
        XCTAssertTrue(qaWait("trio_pot", timeout: 12))
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        snap("qa_trio_suit_board_initial")
        app.descendants(matching: .any)["trio_pot"].firstMatch.tap()
        XCTAssertTrue(qaWait("trio_suit_1"))
        app.descendants(matching: .any)["trio_suit_1"].firstMatch.tap()
        XCTAssertTrue(app.buttons["trio_confirm_pot"].waitForExistence(timeout: 2))
        app.buttons["trio_confirm_pot"].tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        snap("qa_trio_suit_after_pot")
        // 首颗进球后提前尝试黑八：记录黑八确认弹窗 + 黑八选择弹窗
        let eightButton = app.descendants(matching: .any)["trio_eight"].firstMatch
        XCTAssertTrue(eightButton.waitForExistence(timeout: 3))
        eightButton.tap()
        if app.descendants(matching: .any)["trio_eight_proceed"].waitForExistence(timeout: 3) {
            snap("qa_trio_eight_confirm_popup")
            app.descendants(matching: .any)["trio_eight_proceed"].firstMatch.tap()
            XCTAssertTrue(qaWait("trio_eight_priority"))
            XCTAssertTrue(app.buttons["trio_eight_priority"].isSelected)
            XCTAssertTrue(app.buttons["trio_confirm_black"].isHittable)
            snap("qa_trio_eight_choice_popup")
            XCTAssertTrue(qaTapID("trio_eight_rotation"))
            XCTAssertTrue(app.buttons["trio_eight_rotation"].isSelected)
            XCTAssertEqual(app.buttons["trio_confirm_black"].label, "确认 +1 · 本局 2 分")
            snap("trio_eight_rotation_selected")
            app.descendants(matching: .any)["trio_eight_close"].firstMatch.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        }
        // 犯规弹窗选择自由球 + 花色
        let foulButton = app.descendants(matching: .any)["trio_foul"].firstMatch
        XCTAssertTrue(foulButton.waitForExistence(timeout: 4))
        foulButton.tap()
        XCTAssertTrue(qaWait("trio_confirm_foul"))
        app.descendants(matching: .any)["trio_free_ball"].firstMatch.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        snap("qa_trio_foul_free_ball_popup")
        app.descendants(matching: .any)["trio_free_stripe"].firstMatch.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        XCTAssertTrue(qaTapID("trio_foul_one"))
        XCTAssertTrue(app.buttons["trio_foul_one"].isSelected)
        snap("trio_foul_free_ball_deduct")
        XCTAssertTrue(qaTapID("trio_foul_zero"))
        XCTAssertTrue(app.buttons["trio_foul_zero"].isSelected)
        snap("qa_trio_foul_free_ball_selected")
        app.descendants(matching: .any)["trio_confirm_foul"].firstMatch.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        snap("qa_trio_after_free_ball")
        // 清完花色 7 球进入打黑八状态（首球已进 1 颗，自由球后轮到下一席补完其余）
        for _ in 0..<7 {
            if app.buttons["进黑八"].firstMatch.exists { break }
            let potButton = app.descendants(matching: .any)["trio_pot"].firstMatch
            guard potButton.waitForExistence(timeout: 5), potButton.isHittable else { break }
            potButton.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.85))
        }
        XCTAssertTrue(app.buttons["进黑八"].firstMatch.waitForExistence(timeout: 5), "未进入打黑八状态")
        snap("qa_trio_shooting_black")
        app.descendants(matching: .any)["trio_eight"].firstMatch.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["trio_eight_rotation"].waitForExistence(timeout: 4)
            || app.descendants(matching: .any)["trio_eight_priority"].waitForExistence(timeout: 1)
        )
        XCTAssertTrue(app.buttons["trio_eight_priority"].isSelected)
        snap("qa_trio_black_eight_popup")
        app.descendants(matching: .any)["trio_eight_rotation"].firstMatch.tap()
        XCTAssertTrue(app.buttons["trio_eight_rotation"].isSelected)
        XCTAssertFalse(app.buttons["trio_undo"].exists)
        XCTAssertTrue(qaTapID("trio_confirm_black"))
        XCTAssertTrue(qaWait("trio_result_log", timeout: 8))
        let undo = app.buttons["trio_undo"]
        let finish = app.buttons["trio_finish"]
        XCTAssertTrue(undo.isHittable && finish.isHittable)
        XCTAssertEqual(undo.label, "撤销黑八")
        XCTAssertEqual(undo.frame.width, finish.frame.width, accuracy: 2)
        XCTAssertEqual(undo.frame.height, finish.frame.height, accuracy: 1)
        snap("qa_trio_black_eight_result")
        undo.tap()
        XCTAssertTrue(app.buttons["进黑八"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(finish.exists)
    }

    func testQAThreePoolRaceLifecycle() {
        continueAfterFailure = false
        defer { app?.terminate() }
        XCTAssertTrue(openPriorityScoreboardSetup(id: "eight_ball", label: "黑八"))
        XCTAssertTrue(qaTap("抢局"))
        snap("qa_eight_ball_race_setup")
        let help = app.buttons["eight_ball_race_help"]
        if help.exists, help.isHittable {
            help.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.8))
            snap("qa_eight_ball_race_help")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06)).tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        XCTAssertTrue(tapStart())
        XCUIDevice.shared.orientation = .landscapeLeft
        RunLoop.current.run(until: Date().addingTimeInterval(1.6))
        snap("qa_eight_ball_race_board")
        let boardReady = ["scoreboard_left_panel", "scoreboard_right_panel", "eight_ball_target", "scoreboard_back_button", "chevron.left"]
            .contains { app.descendants(matching: .any)[$0].firstMatch.exists }
        XCTAssertTrue(boardReady, "抢局计分板未打开")
        gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        snap("qa_eight_ball_race_after_rack")
        XCTAssertTrue(openPriorityScoreboardMenu())
        snap("qa_eight_ball_race_menu")
        let finish = app.descendants(matching: .any)["scoreboard_menu_action_endGame"].firstMatch
        XCTAssertTrue(finish.waitForExistence(timeout: 3))
        finish.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        UITestScreenshotStore.capture(app, name: "qa_eight_ball_race_finish_confirm", testCase: self, settleNanoseconds: 50_000_000)
        if finish.exists { finish.tap() }
        for _ in 0..<3 where !qaWait("game_over_dialog", timeout: 0.8) {
            if finish.exists { finish.tap() }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTAssertTrue(qaWait("game_over_dialog", timeout: 4))
        snap("qa_eight_ball_race_game_over")
    }

    // MARK: - Temporary Nine-Ball Chase QA captures (remove before commit)

    private func qaNineBallOpenSetup(introSeen: Bool = true) -> Bool {
        openPriorityScoreboardSetup(
            id: "nine_ball",
            label: "追分",
            // Each audit should start with shot tracking available, independent of earlier runs.
            extraArguments: ["-nineBall14710BreakerIntroSeen", introSeen ? "YES" : "NO", "-remaining", "3"]
        )
    }

    @discardableResult
    private func qaTapID(_ id: String, timeout: TimeInterval = 5, scroll: Bool = false) -> Bool {
        let element = app.descendants(matching: .any)[id].firstMatch
        if scroll {
            for _ in 0..<8 where !(element.exists && element.isHittable) {
                swipePage(up: true)
                RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            }
        }
        guard element.waitForExistence(timeout: timeout) else { return false }
        for _ in 0..<4 where !element.isHittable {
            swipePage(up: true)
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        guard element.isHittable else { return false }
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        return true
    }

    private func qaSelectNineBallSetup(family: String, count: Int? = 2) {
        let familyButton = app.buttons[family].firstMatch
        XCTAssertTrue(familyButton.waitForExistence(timeout: 4), "Missing family \(family)")
        familyButton.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        if let count {
            XCTAssertTrue(qaTapID("nine_ball_player_count_\(count)"))
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        }
    }

    private func qaNineBallTapPlayerColumn(_ index: Int, count: Int) {
        let position = (Double(index) + 0.5) / Double(count)
        let stacked = count <= 3 && app.frame.width < app.frame.height
        app.coordinate(withNormalizedOffset: stacked
            ? CGVector(dx: 0.5, dy: position)
            : CGVector(dx: position, dy: 0.55)).tap()
    }

    private func qaNineBallConfirmTransfer() {
        let confirm = app.buttons.matching(
            NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@", "nine_ball_transfer_dialog", "确认")
        ).firstMatch
        if confirm.waitForExistence(timeout: 3) {
            confirm.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            return
        }
        let fallback = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "确认")).firstMatch
        XCTAssertTrue(fallback.waitForExistence(timeout: 2), "Missing transfer confirm button")
        fallback.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func qaNineBallConfirmHandoffIfNeeded() {
        // New folk setups enable handoff doubling by default, so a 2-player handoff
        // now opens the confirmation dialog instead of applying immediately.
        let confirm = app.buttons.matching(
            NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@", "nine_ball_transfer_dialog", "确认")
        ).firstMatch
        if confirm.waitForExistence(timeout: 1.5) {
            confirm.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        }
    }

    private func qaSetNineBallShotTracking(_ enabled: Bool) {
        let tracking = app.switches["nine_ball_shot_enabled"].firstMatch
        let any = app.descendants(matching: .any)["nine_ball_shot_enabled"].firstMatch
        let form = app.scrollViews.firstMatch
        // 展开分值后逐杆记录卡片可能被滚到上方；先向上滚（swipeDown）把卡片带回可视区，
        // 再兼容 Switch 与任意元素两种查询。
        for _ in 0..<8 where !(tracking.exists && tracking.isHittable) && !(any.exists && any.isHittable) {
            if form.exists { form.swipeDown() } else { app.swipeDown() }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        XCTAssertTrue(tracking.waitForExistence(timeout: 4) || any.waitForExistence(timeout: 2), "Missing nine_ball_shot_enabled switch")
        let target = tracking.isHittable ? tracking : any
        XCTAssertTrue(target.isHittable, "nine_ball_shot_enabled not hittable")
        if (target.value as? String == "1") != enabled {
            // Hit the switch itself, clear of the wrapping trial label.
            let x = max(0.5, 1 - 24 / max(1, target.frame.width))
            target.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap()
            let deadline = Date().addingTimeInterval(3)
            while Date() < deadline, (target.value as? String) != (enabled ? "1" : "0") {
                RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            }
        }
        XCTAssertEqual(target.value as? String, enabled ? "1" : "0")
    }

    private func qaNineBallWaitOrientation(landscape: Bool, timeout: TimeInterval = 18) {
        let predicate = NSPredicate { [weak self] _, _ in
            guard let window = self?.app?.windows.firstMatch else { return false }
            let frame = window.frame
            return landscape ? frame.width > frame.height : frame.height > frame.width
        }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: timeout),
            .completed,
            landscape ? "Nine-ball scoreboard did not rotate to landscape" : "Nine-ball scoreboard did not rotate to portrait"
        )
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
    }

    private func qaNineBallWaitOpeningBreakerAndConfirm() {
        XCTAssertTrue(qaWait("nine_opening_breaker_dialog", timeout: 8), "Missing opening breaker dialog")
        let confirm = app.buttons["nine_opening_breaker_confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["nine_opening_breaker_dialog"].firstMatch.waitForNonExistence(timeout: 6))
    }

    private func qaNineBallOpenMenu() -> Bool {
        let dialog = app.descendants(matching: .any)["scoreboard_menu_dialog"]
        if dialog.exists { return true }
        let menu = app.buttons["scoreboard_menu_button"]
        if menu.waitForExistence(timeout: 2), menu.isHittable {
            menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.96)).tap()
        }
        return dialog.waitForExistence(timeout: 3)
    }

    private func qaNineBallCloseMenu() {
        let close = app.buttons["scoreboard_menu_close_button"]
        if close.exists, close.isHittable {
            close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06)).tap()
        }
        XCTAssertTrue(app.descendants(matching: .any)["scoreboard_menu_dialog"].waitForNonExistence(timeout: 3))
    }

    private func qaNineBallMenuTap(_ id: String) -> Bool {
        let button = app.buttons[id].firstMatch
        for _ in 0..<5 where !(button.exists && button.isHittable) {
            app.scrollViews.firstMatch.swipeUp()
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        guard button.waitForExistence(timeout: 2), button.isHittable else { return false }
        button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        return true
    }

    private func qaNineBallWaitRecordDetail() -> Bool {
        let close = app.buttons["modal_close_button"].firstMatch
        let nav = app.navigationBars["比赛详情"].firstMatch
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            if close.exists || nav.exists { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return false
    }

    private func qaNineBallFinishViaMenu(_ confirmName: String) {
        XCTAssertTrue(qaNineBallOpenMenu(), "Menu did not open")
        let finish = app.buttons["scoreboard_menu_action_endGame"].firstMatch
        for _ in 0..<5 where !(finish.exists && finish.isHittable) {
            app.scrollViews.firstMatch.swipeUp()
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        XCTAssertTrue(finish.waitForExistence(timeout: 3), "Missing endGame menu item")
        finish.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(qaWait("scoreboard_match_end_dialog"))
        UITestScreenshotStore.capture(app, name: confirmName, testCase: self, settleNanoseconds: 50_000_000)
        XCTAssertTrue(qaTapID("scoreboard_match_end_save"))
        XCTAssertTrue(qaWait("game_over_dialog", timeout: 5), "Game over dialog did not appear")
    }

    func testQANineBallSetupVariants() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        XCTAssertTrue(qaNineBallOpenSetup())
        // 民间追分：2 / 3 / 4 人（逐杆记录关闭 = 只记分）
        qaSelectNineBallSetup(family: "民间追分", count: 2)
        qaSetNineBallShotTracking(false)
        snap("qa_nineball_setup_folk_2p_shot_off")
        XCTAssertTrue(qaTapID("nine_ball_player_count_3"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        snap("qa_nineball_setup_folk_3p_shot_off")
        XCTAssertTrue(qaTapID("nine_ball_player_count_4"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        snap("qa_nineball_setup_folk_4p_shot_off")
        XCTAssertTrue(qaTapID("nine_ball_player_count_2"))

        // 事件分值（分值与开球）：折叠 / 展开
        scrollUntilExists(identifier: "nine_ball_adjust")
        snap("qa_nineball_setup_folk_points_collapsed")
        XCTAssertTrue(qaTapID("nine_ball_adjust"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        if app.scrollViews.firstMatch.exists {
            app.scrollViews.firstMatch.swipeUp()
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        }
        snap("qa_nineball_setup_folk_points_expanded")
        if !qaTapID("nine_ball_adjust", timeout: 1), app.scrollViews.firstMatch.exists {
            app.scrollViews.firstMatch.swipeDown()
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
            qaTapID("nine_ball_adjust", timeout: 2)
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))

        // 开启逐杆记录：4 球 / 6 球 / 9 球
        qaSetNineBallShotTracking(true)
        XCTAssertTrue(app.buttons["nine_ball_shot_size_9"].waitForExistence(timeout: 4))
        snap("qa_nineball_setup_folk_shot_on_9")
        XCTAssertTrue(qaTapID("nine_ball_shot_size_4"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        snap("qa_nineball_setup_folk_shot_on_4")
        XCTAssertTrue(qaTapID("nine_ball_shot_size_6"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        snap("qa_nineball_setup_folk_shot_on_6")
        XCTAssertTrue(qaTapID("nine_ball_shot_size_9"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        snap("qa_nineball_setup_folk_shot_on_9_selected")
        qaSetNineBallShotTracking(false)

        // 玩法说明（赛制说明）
        let help = app.buttons["nine_ball_setup_help"]
        XCTAssertTrue(help.waitForExistence(timeout: 3), "Missing setup help")
        help.tap()
        XCTAssertTrue(app.navigationBars["赛制说明"].waitForExistence(timeout: 6))
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        snap("qa_nineball_rules_guide")
        app.buttons["完成"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["赛制说明"].waitForNonExistence(timeout: 5))
    }

    func testQANineBallOtherFamiliesSetup() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        XCTAssertTrue(qaNineBallOpenSetup())
        // 叠分：2 / 3 / 4 人 + 事件分值展开
        qaSelectNineBallSetup(family: "叠分", count: 2)
        snap("qa_nineball_setup_classic_2p")
        XCTAssertTrue(qaTapID("nine_ball_player_count_3"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        snap("qa_nineball_setup_classic_3p")
        XCTAssertTrue(qaTapID("nine_ball_player_count_4"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        snap("qa_nineball_setup_classic_4p")
        XCTAssertTrue(qaTapID("nine_ball_player_count_2"))
        scrollUntilExists(identifier: "nine_ball_adjust")
        XCTAssertTrue(qaTapID("nine_ball_adjust"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        if app.scrollViews.firstMatch.exists {
            app.scrollViews.firstMatch.swipeUp()
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        }
        snap("qa_nineball_setup_classic_points_expanded")

        // 比赛积分：2 人 + 事件分值展开
        XCTAssertTrue(qaNineBallOpenSetup())
        qaSelectNineBallSetup(family: "比赛积分", count: nil)
        snap("qa_nineball_setup_tournament_2p")
        scrollUntilExists(identifier: "nine_ball_adjust")
        XCTAssertTrue(qaTapID("nine_ball_adjust"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        if app.scrollViews.firstMatch.exists {
            app.scrollViews.firstMatch.swipeUp()
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        }
        snap("qa_nineball_setup_tournament_points_expanded")
    }

    private func qaCheckPenaltyBall(capture: String? = nil) {
        let lastBall = app.buttons["nine_ball_penalty_pot_9"].firstMatch
        XCTAssertTrue(lastBall.waitForExistence(timeout: 3))
        let viewport = app.scrollViews.containing(.button, identifier: "nine_ball_penalty_pot_9").firstMatch
        XCTAssertTrue(viewport.frame.contains(lastBall.frame), "9 号球未完整显示在罚分面板内")
        XCTAssertFalse(app.textFields["nine_ball_penalty_name"].firstMatch.exists)
        // Tapping the screen coordinate prevents XCTest from scrolling a clipped target into view.
        let point = app.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: lastBall.frame.midX - app.frame.minX, dy: lastBall.frame.midY - app.frame.minY)
        )
        point.tap()
        XCTAssertTrue(lastBall.isSelected, "9 号球未选中")
        if let capture { snap(capture) }
        point.tap()
        XCTAssertFalse(lastBall.isSelected, "9 号球未取消选中")
        let toggle = app.buttons["nine_ball_penalty_reasons_toggle"]
        if toggle.exists { toggle.tap() }
        XCTAssertTrue(qaTapID("nine_ball_penalty_chip_custom"))
        let name = app.textFields["nine_ball_penalty_name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 3) && name.isHittable)
    }

    private func qaCheckFoulReasons(capture: String) {
        let toggle = app.buttons["nine_ball_penalty_reasons_toggle"]
        let wrongBall = app.buttons["nine_ball_penalty_reason_npen_reason_wrong"]
        let compact = app.frame.height <= 375 || (app.frame.width <= 375 && app.frame.height <= 667)
        if compact { XCTAssertTrue(toggle.isHittable) }
        if app.frame.height >= 768 { XCTAssertFalse(toggle.exists) }
        let collapsible = toggle.exists
        if collapsible {
            XCTAssertFalse(wrongBall.exists)
            toggle.tap()
            XCTAssertTrue(wrongBall.waitForExistence(timeout: 3))
            if app.frame.width == 667 && app.frame.height == 375 {
                let viewport = app.scrollViews.containing(.button, identifier: "nine_ball_penalty_pot_9").firstMatch
                XCTAssertTrue(viewport.frame.contains(app.buttons["nine_ball_penalty_pot_9"].frame))
            }
            snap(capture + "_expanded")
        }
        XCTAssertTrue(wrongBall.isHittable)
        wrongBall.tap()
        if collapsible {
            XCTAssertTrue(wrongBall.waitForNonExistence(timeout: 3))
            XCTAssertEqual(toggle.value as? String, "打错球")
        } else {
            XCTAssertTrue(wrongBall.isHittable)
        }
        snap(capture + "_selected")
    }

    func testQANineBallShotLifecycle() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        XCTAssertTrue(qaNineBallOpenSetup(introSeen: false))
        qaSelectNineBallSetup(family: "民间追分", count: 2)
        qaSetNineBallShotTracking(true)
        XCTAssertTrue(qaTapID("nine_ball_shot_size_9"))
        snap("qa_nineball_shot_setup_9ball")
        XCTAssertTrue(tapStart())

        // 首局开球人选择 → 球杆标记说明
        let ack = app.buttons["nine_ball_breaker_intro_ack"]
        XCTAssertTrue(qaWait("nine_opening_breaker_dialog", timeout: 8), "Missing opening breaker dialog")
        XCTAssertFalse(ack.exists)
        snap("qa_nineball_shot_opening_breaker")
        let confirmBreaker = app.buttons["nine_opening_breaker_confirm"]
        XCTAssertTrue(confirmBreaker.waitForExistence(timeout: 4))
        confirmBreaker.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["nine_opening_breaker_dialog"].firstMatch.waitForNonExistence(timeout: 6))
        XCTAssertTrue(ack.waitForExistence(timeout: 10), "Missing breaker intro")
        snap("qa_nineball_shot_breaker_intro")
        ack.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        qaNineBallWaitOrientation(landscape: true)
        let ball1 = app.buttons["nine_shot_ball_1"]
        XCTAssertTrue(ball1.waitForExistence(timeout: 12), "Shot panel did not open")
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        snap("qa_nineball_shot_board_landscape")

        // 选球 → 取消 / 确认
        ball1.tap()
        XCTAssertTrue(app.buttons["nine_shot_ok"].waitForExistence(timeout: 4))
        snap("qa_nineball_shot_selected")
        app.buttons["nine_shot_cancel"].tap()
        XCTAssertTrue(app.buttons["nine_shot_miss"].waitForExistence(timeout: 4))
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        snap("qa_nineball_shot_selection_cancelled")
        ball1.tap()
        XCTAssertTrue(app.buttons["nine_shot_ok"].waitForExistence(timeout: 4))
        app.buttons["nine_shot_ok"].tap()
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        snap("qa_nineball_shot_confirmed")

        // 犯规弹窗
        XCTAssertTrue(qaTapID("nine_shot_foul"))
        XCTAssertTrue(qaWait("nine_ball_penalty_dialog", timeout: 5), "Missing penalty dialog")
        snap("qa_nineball_shot_foul_dialog")
        qaCheckPenaltyBall(capture: "qa_nineball_shot_foul_with_nine")
        qaCheckFoulReasons(capture: "qa_shot_foul_2p")
        let cancelPenalty = app.buttons.matching(NSPredicate(format: "label == %@", "取消")).firstMatch
        XCTAssertTrue(cancelPenalty.waitForExistence(timeout: 3))
        cancelPenalty.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["nine_ball_penalty_dialog"].waitForNonExistence(timeout: 4))
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))

        // 更正持杆人
        let score1 = app.staticTexts["nine_shot_score_1"]
        XCTAssertTrue(score1.waitForExistence(timeout: 3))
        score1.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["nine_shot_correct_1"].waitForExistence(timeout: 4), "Missing correct-turn overlay")
        snap("qa_nineball_shot_correct_turn_dialog")
        app.buttons["nine_shot_correct_1"].tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        snap("qa_nineball_shot_after_correct_turn")

        // 换手（未进）
        XCTAssertTrue(app.buttons["nine_shot_miss"].waitForExistence(timeout: 3))
        app.buttons["nine_shot_miss"].tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        snap("qa_nineball_shot_after_miss")

        // 让杆
        let handoff = app.buttons["nine_shot_handoff"]
        XCTAssertTrue(handoff.waitForExistence(timeout: 3), "Missing handoff button")
        handoff.tap()
        XCTAssertTrue(qaWait("nine_ball_transfer_dialog", timeout: 4), "Missing handoff confirmation")
        snap("qa_nineball_shot_handoff_dialog")
        qaNineBallConfirmTransfer()
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        snap("qa_nineball_shot_after_handoff")

        // 菜单
        XCTAssertTrue(qaNineBallOpenMenu(), "Menu did not open")
        snap("qa_nineball_shot_menu")
        qaNineBallCloseMenu()

        // 返回确认（再按一次退出 toast）
        let back = app.buttons["scoreboard_back_button"]
        if !back.exists || !back.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.96)).tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        XCTAssertTrue(back.waitForExistence(timeout: 3))
        back.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        snap("qa_nineball_shot_back_confirm", settle: 0.15)
        RunLoop.current.run(until: Date().addingTimeInterval(2.3))

        // 局末：选 9 号 → 本局结算确认 → 局末状态
        let ball9 = app.buttons["nine_shot_ball_9"]
        XCTAssertTrue(ball9.waitForExistence(timeout: 4))
        ball9.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["nine_shot_ok"].waitForExistence(timeout: 4))
        app.buttons["nine_shot_ok"].tap()
        XCTAssertTrue(qaWait("nine_ball_transfer_dialog", timeout: 4), "Missing win confirmation")
        snap("qa_nineball_shot_win_confirm")
        qaNineBallConfirmTransfer()
        XCTAssertTrue(qaWait("nine_shot_rack_winner", timeout: 6), "Missing completed rack state")
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        snap("qa_nineball_shot_rack_end")

        // 结束确认 → 整场结算
        XCTAssertTrue(qaTapID("nine_shot_finish"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        snap("qa_nineball_shot_finish_confirm")
        let confirmFinish = app.buttons.matching(NSPredicate(format: "label == %@", "结算")).firstMatch
        XCTAssertTrue(confirmFinish.waitForExistence(timeout: 3))
        confirmFinish.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(qaWait("game_over_dialog", timeout: 6), "Missing game over dialog")
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        snap("qa_nineball_shot_game_over")

        // 记录详情
        app.buttons["game_over_action_records"].tap()
        XCTAssertTrue(qaNineBallWaitRecordDetail(), "Missing record detail page")
        RunLoop.current.run(until: Date().addingTimeInterval(1.4))
        snap("qa_nineball_shot_record_detail", settle: 0.8)
    }

    func testQANineBallFourPlayerShotSettlement() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        XCTAssertTrue(qaNineBallOpenSetup())
        qaSelectNineBallSetup(family: "民间追分", count: 4)
        qaSetNineBallShotTracking(true)
        XCTAssertTrue(qaTapID("nine_ball_shot_size_9"))
        XCTAssertTrue(tapStart())
        qaNineBallWaitOpeningBreakerAndConfirm()
        qaNineBallWaitOrientation(landscape: true)
        XCTAssertTrue(qaTapID("nine_shot_ball_9"))
        XCTAssertTrue(qaTapID("nine_shot_ok"))
        XCTAssertTrue(qaWait("nine_ball_transfer_dialog"))
        let normal = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "普通胜")).firstMatch
        XCTAssertTrue(normal.isHittable)
        normal.tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "确认普通胜")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        XCTAssertTrue(confirm.isHittable)
        snap("nineball_four_shot_transfer")
        let points = confirm.label.filter { $0.isNumber }
        XCTAssertFalse(points.isEmpty)
        confirm.tap()
        let winner = app.staticTexts["nine_shot_rack_winner"]
        XCTAssertTrue(winner.waitForExistence(timeout: 5))
        XCTAssertTrue(winner.label.contains("普通胜 +" + points))
        snap("nineball_four_shot_winner")
    }

    private func assertNineBallPenaltyTitle(_ expected: String) {
        let title = app.staticTexts["nine_ball_penalty_title"]
        let player = app.staticTexts["nine_ball_penalty_player"]
        XCTAssertEqual(title.label, expected)
        XCTAssertFalse(player.label.isEmpty)
        XCTAssertLessThan(title.frame.maxY, player.frame.minY)
        XCTAssertEqual(title.frame.minX, player.frame.minX, accuracy: 2)
        let panel = app.descendants(matching: .any)["nine_ball_penalty_dialog"].firstMatch
        XCTAssertLessThan(title.frame.minY - panel.frame.minY, 32)
    }

    func testQANineBallFourPlayerBoardDialogs() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        XCTAssertTrue(qaNineBallOpenSetup())
        qaSelectNineBallSetup(family: "民间追分", count: 4)
        qaSetNineBallShotTracking(false)
        XCTAssertTrue(tapStart())
        qaNineBallWaitOpeningBreakerAndConfirm()
        qaNineBallWaitOrientation(landscape: true)
        snap("nineball_four_board")
        qaNineBallTapPlayerColumn(0, count: 4)
        XCTAssertTrue(qaTapID("nine_ball_action_penalty"))
        XCTAssertTrue(qaWait("nine_ball_penalty_dialog"))
        assertNineBallPenaltyTitle("罚分")
        snap("nineball_four_penalty")
        XCTAssertTrue(qaTapID("nine_ball_penalty_to_prev"))
        XCTAssertTrue(app.buttons["nine_ball_penalty_to_prev"].isSelected)
        snap("nineball_four_penalty_right")
        app.buttons.matching(NSPredicate(format: "label == %@", "取消")).firstMatch.tap()
        qaNineBallTapPlayerColumn(0, count: 4)
        XCTAssertTrue(qaTapID("nine_ball_action_normal_win"))
        XCTAssertTrue(qaWait("nine_ball_transfer_dialog"))
        snap("nineball_four_transfer")
        XCTAssertTrue(app.buttons["确认普通胜"].firstMatch.isHittable)
        XCTAssertTrue(qaTapID("nine_ball_transfer_dialog_close"))
        XCTAssertTrue(app.buttons["scoreboard_menu_button"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["nine_ball_action_normal_win"].exists)
        XCTAssertTrue(qaNineBallOpenMenu())
        XCTAssertTrue(qaNineBallMenuTap("scoreboard_menu_action_layout"))
        qaNineBallWaitOrientation(landscape: false)
        snap("nineball_four_portrait")
    }

    func testQANineBallTournamentActionsWithoutHelp() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        XCTAssertTrue(qaNineBallOpenSetup())
        qaSelectNineBallSetup(family: "比赛积分", count: nil)
        XCTAssertTrue(tapStart())
        qaNineBallWaitOpeningBreakerAndConfirm()
        qaNineBallWaitOrientation(landscape: true)
        qaNineBallTapPlayerColumn(0, count: 2)
        XCTAssertTrue(qaWait("nine_ball_action_dialog"))
        XCTAssertTrue(app.buttons["nine_ball_action_foul"].isHittable)
        XCTAssertFalse(app.buttons["nine_ball_board_help"].exists)
        XCTAssertFalse(app.buttons["赛制说明"].exists)
        snap("nineball_tournament_actions")
        let close = app.buttons["nine_ball_action_close"]
        XCTAssertTrue(close.exists)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(close.frame))
        // Hit the visible X directly. A tap on the surrounding scrim would also dismiss this dialog.
        close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["nine_ball_action_foul"].waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["scoreboard_menu_button"].waitForExistence(timeout: 4))
    }

    func testQANineBallThreePlayerTransferFooter() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        XCTAssertTrue(qaNineBallOpenSetup())
        qaSelectNineBallSetup(family: "民间追分", count: 3)
        qaSetNineBallShotTracking(false)
        XCTAssertTrue(tapStart())
        qaNineBallWaitOpeningBreakerAndConfirm()
        qaNineBallWaitOrientation(landscape: true)
        snap("nineball_three_board")
        qaNineBallTapPlayerColumn(0, count: 3)
        XCTAssertTrue(qaTapID("nine_ball_action_normal_win"))
        XCTAssertTrue(qaWait("nine_ball_transfer_dialog"))
        snap("nineball_transfer_footer")

        // Do not use the scrolling tap helper to verify first-screen actions.
        let back = app.buttons["返回"].firstMatch
        let confirm = app.buttons["确认普通胜"].firstMatch
        XCTAssertTrue(back.isHittable && confirm.isHittable)
        XCTAssertTrue(app.frame.contains(back.frame) && app.frame.contains(confirm.frame))
        XCTAssertEqual(back.frame.midY, confirm.frame.midY, accuracy: 1)
        back.tap()
        XCTAssertTrue(qaWait("nine_ball_action_dialog"))
        XCTAssertTrue(qaTapID("nine_ball_action_normal_win"))
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 4))
        XCTAssertTrue(qaNineBallOpenMenu())
        XCTAssertTrue(qaNineBallMenuTap("scoreboard_menu_action_layout"))
        qaNineBallWaitOrientation(landscape: false)
        snap("nineball_three_portrait")
    }

    func testQANineBallThreePlayerShotOverlays() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        XCTAssertTrue(qaNineBallOpenSetup())
        qaSelectNineBallSetup(family: "民间追分", count: 3)
        qaSetNineBallShotTracking(true)
        XCTAssertTrue(qaTapID("nine_ball_shot_size_9"))
        XCTAssertTrue(tapStart())
        qaNineBallWaitOpeningBreakerAndConfirm()
        if UITestScreenshotStore.devicePrefix == "iPad" {
            // iPad windows follow the device instead of rotating on scoreboard entry.
            XCUIDevice.shared.orientation = .landscapeLeft
        }
        qaNineBallWaitOrientation(landscape: true)
        XCTAssertTrue(qaTapID("nine_shot_ball_1"))
        XCTAssertTrue(qaTapID("nine_shot_ball_2"))
        XCTAssertTrue(qaTapID("nine_shot_ball_3"))
        XCTAssertTrue(qaTapID("nine_shot_ok"))
        XCTAssertTrue(qaTapID("nine_shot_foul"))
        XCTAssertTrue(qaWait("nine_ball_penalty_dialog"))
        assertNineBallPenaltyTitle("犯规")
        snap("nineball_shot_penalty_wide")
        qaCheckPenaltyBall()
        qaCheckFoulReasons(capture: "qa_shot_foul_3p")
        XCTAssertTrue(qaTapID("nine_ball_penalty_to_all"))
        XCTAssertTrue(app.buttons["nine_ball_penalty_to_all"].isSelected)
        snap("nineball_shot_penalty_all")
        let cancel = app.buttons.matching(NSPredicate(format: "label == %@", "取消")).firstMatch
        let apply = app.buttons.matching(NSPredicate(format: "label == %@", "确认罚分")).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 3))
        XCTAssertTrue(apply.waitForExistence(timeout: 3))
        XCTAssertTrue(cancel.isHittable, "Cancel frame \(cancel.frame)")
        XCTAssertTrue(apply.isHittable, "Apply frame \(apply.frame)")
        cancel.tap()
        XCTAssertTrue(app.descendants(matching: .any)["nine_ball_penalty_dialog"].firstMatch.waitForNonExistence(timeout: 4))
        XCTAssertTrue(qaTapID("nine_shot_ball_5"))
        XCTAssertTrue(qaTapID("nine_shot_ball_9"))
        XCTAssertTrue(qaTapID("nine_shot_ok"))
        XCTAssertTrue(qaWait("nine_ball_transfer_dialog"))
        snap("nineball_shot_settlement_wide")
        let bigGold = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "大金")).firstMatch
        XCTAssertTrue(bigGold.isHittable)
        bigGold.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "确认大金")).firstMatch.waitForExistence(timeout: 3))
        snap("nineball_shot_settlement_changed")
        XCTAssertFalse(app.buttons["scoreboard_back_button"].exists)
        XCTAssertFalse(app.buttons["scoreboard_menu_button"].exists)
        cancel.tap()
        XCTAssertTrue(app.buttons["scoreboard_menu_button"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["scoreboard_back_button"].exists)
    }

    func testQANineBallShotThreePlayerPortrait() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        XCTAssertTrue(qaNineBallOpenSetup())
        qaSelectNineBallSetup(family: "民间追分", count: 3)
        qaSetNineBallShotTracking(true)
        XCTAssertTrue(qaTapID("nine_ball_shot_size_9"))
        snap("qa_nineball_setup_folk_3p_shot_on")
        XCTAssertTrue(tapStart())
        qaNineBallWaitOpeningBreakerAndConfirm()
        qaNineBallWaitOrientation(landscape: true)
        XCTAssertTrue(app.buttons["nine_shot_ball_1"].waitForExistence(timeout: 12))
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        snap("qa_nineball_shot_board_3p_landscape")

        XCTAssertTrue(qaNineBallOpenMenu())
        XCTAssertTrue(qaNineBallMenuTap("scoreboard_menu_action_layout"), "Missing layout action")
        qaNineBallWaitOrientation(landscape: false, timeout: 20)
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        let ball1 = app.buttons["nine_shot_ball_1"]
        XCTAssertTrue(ball1.waitForExistence(timeout: 5), "Portrait shot panel missing")
        snap("qa_nineball_shot_board_3p_portrait")

        ball1.tap()
        XCTAssertTrue(app.buttons["nine_shot_ok"].waitForExistence(timeout: 4))
        snap("qa_nineball_shot_selected_3p_portrait")
        app.buttons["nine_shot_cancel"].tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))

        XCTAssertTrue(qaTapID("nine_shot_foul"))
        XCTAssertTrue(qaWait("nine_ball_penalty_dialog", timeout: 5))
        assertNineBallPenaltyTitle("犯规")
        snap("qa_nineball_shot_foul_dialog_3p_portrait")
        qaCheckFoulReasons(capture: "qa_shot_foul_portrait")
        app.buttons.matching(NSPredicate(format: "label == %@", "取消")).firstMatch.tap()
        XCTAssertTrue(qaTapID("nine_shot_ball_9"))
        XCTAssertTrue(qaTapID("nine_shot_ok"))
        XCTAssertTrue(qaWait("nine_ball_transfer_dialog"))
        snap("nineball_shot_settlement_portrait")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "确认")).firstMatch.isHittable)
    }

    func testQANineBallSimpleScoreLifecycle() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        XCTAssertTrue(qaNineBallOpenSetup())
        qaSelectNineBallSetup(family: "民间追分", count: 2)
        snap("qa_nineball_simple_setup")
        qaSetNineBallShotTracking(false)
        XCTAssertTrue(tapStart())
        qaNineBallWaitOpeningBreakerAndConfirm()
        qaNineBallWaitOrientation(landscape: true)
        let p0 = app.descendants(matching: .any)["nine_ball_player_0_tile"].firstMatch
        XCTAssertTrue(p0.waitForExistence(timeout: 12), "Simple scoreboard did not open")
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        snap("qa_nineball_simple_board")
        XCTAssertTrue(qaNineBallOpenMenu())
        XCTAssertTrue(qaNineBallMenuTap("scoreboard_menu_action_layout"))
        qaNineBallWaitOrientation(landscape: false)
        snap("nineball_two_portrait")
        let first = app.descendants(matching: .any)["nine_ball_player_0_tile"].firstMatch
        let second = app.descendants(matching: .any)["nine_ball_player_1_tile"].firstMatch
        XCTAssertLessThan(first.frame.midY, second.frame.midY)
        XCTAssertTrue(qaNineBallOpenMenu())
        XCTAssertTrue(qaNineBallMenuTap("scoreboard_menu_action_layout"))
        qaNineBallWaitOrientation(landscape: true)

        // 加分（普胜）弹窗与确认后
        qaNineBallTapPlayerColumn(0, count: 2)
        XCTAssertTrue(qaWait("nine_ball_action_dialog", timeout: 4), "Missing action dialog")
        snap("qa_nineball_simple_action_dialog")
        XCTAssertTrue(qaTapID("nine_ball_action_normal_win"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        snap("qa_nineball_simple_after_win")

        // 犯规
        let p1 = app.descendants(matching: .any)["nine_ball_player_1_tile"].firstMatch
        XCTAssertTrue(p1.waitForExistence(timeout: 5))
        qaNineBallTapPlayerColumn(1, count: 2)
        XCTAssertTrue(qaWait("nine_ball_action_dialog", timeout: 4))
        XCTAssertTrue(qaTapID("nine_ball_action_foul"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        snap("qa_nineball_simple_after_foul")

        // 换手（让杆）
        qaNineBallTapPlayerColumn(0, count: 2)
        XCTAssertTrue(qaWait("nine_ball_action_dialog", timeout: 4))
        XCTAssertTrue(qaTapID("nine_ball_action_handoff"))
        qaNineBallConfirmHandoffIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        snap("qa_nineball_simple_after_handoff")

        // 撤销
        XCTAssertTrue(qaNineBallOpenMenu())
        XCTAssertTrue(qaNineBallMenuTap("scoreboard_menu_action_undo"), "Missing undo item")
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        snap("qa_nineball_simple_after_undo", settle: 0.2)
        qaNineBallCloseMenu()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))

        // 结束确认 → 整场结算
        qaNineBallFinishViaMenu("qa_nineball_simple_finish_confirm")
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        snap("qa_nineball_simple_game_over")

        // 记录详情
        app.buttons["game_over_action_records"].tap()
        XCTAssertTrue(qaNineBallWaitRecordDetail(), "Missing record detail page")
        RunLoop.current.run(until: Date().addingTimeInterval(1.4))
        snap("qa_nineball_simple_record_detail", settle: 0.8)
    }

    func testQANineBallClassicLifecycle() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        XCTAssertTrue(qaNineBallOpenSetup())
        let classic = app.buttons["叠分"].firstMatch
        XCTAssertTrue(classic.waitForExistence(timeout: 3))
        classic.tap()
        XCTAssertTrue(qaWait("nine_ball_classic_note", timeout: 4))
        XCTAssertTrue(qaTapID("nine_ball_player_count_2"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        snap("qa_nineball_classic_setup")
        XCTAssertTrue(tapStart())
        qaNineBallWaitOrientation(landscape: true)
        let p0 = app.descendants(matching: .any)["nine_ball_player_0_tile"].firstMatch
        XCTAssertTrue(p0.waitForExistence(timeout: 12), "Classic scoreboard did not open")
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        snap("qa_nineball_classic_board")

        // 加分（普胜）弹窗与确认后
        qaNineBallTapPlayerColumn(0, count: 2)
        XCTAssertTrue(qaWait("nine_ball_action_dialog", timeout: 4), "Missing action dialog")
        snap("qa_nineball_classic_action_dialog")
        XCTAssertTrue(qaTapID("nine_ball_action_normal_win"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        snap("qa_nineball_classic_after_win")

        // 犯规
        let p1 = app.descendants(matching: .any)["nine_ball_player_1_tile"].firstMatch
        XCTAssertTrue(p1.waitForExistence(timeout: 5))
        qaNineBallTapPlayerColumn(1, count: 2)
        XCTAssertTrue(qaWait("nine_ball_action_dialog", timeout: 4))
        XCTAssertTrue(qaTapID("nine_ball_action_foul"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        snap("qa_nineball_classic_after_foul")

        // 自由球（叠分模式无“让杆”入口，以自由球覆盖换种类操作）
        qaNineBallTapPlayerColumn(0, count: 2)
        XCTAssertTrue(qaWait("nine_ball_action_dialog", timeout: 4))
        XCTAssertTrue(qaTapID("nine_ball_action_ball_in_hand"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        snap("qa_nineball_classic_after_ball_in_hand")

        // 结束确认 → 整场结算
        qaNineBallFinishViaMenu("qa_nineball_classic_finish_confirm")
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        snap("qa_nineball_classic_game_over")

        // 记录详情
        app.buttons["game_over_action_records"].tap()
        XCTAssertTrue(qaNineBallWaitRecordDetail(), "Missing record detail page")
        RunLoop.current.run(until: Date().addingTimeInterval(1.4))
        snap("qa_nineball_classic_record_detail", settle: 0.8)
    }

    // MARK: - QA v2 setup variants

    func testQANineBallSetupV2() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }

        // 民间追分 2人 · 不开球（只记分）
        XCTAssertTrue(qaNineBallOpenSetup())
        qaSelectNineBallSetup(family: "民间追分", count: 2)
        let form = app.scrollViews.firstMatch
        snap("setup-folk-2-noshot")

        // 民间追分 3人 · 逐杆九球（折叠）
        XCTAssertTrue(qaTapID("nine_ball_player_count_3"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        qaSetNineBallShotTracking(true)
        XCTAssertTrue(qaTapID("nine_ball_shot_size_9"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        for _ in 0..<6 where form.exists {
            form.swipeDown()
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        snap("setup-folk-3-shot9-collapsed")

        // 展开：顶部 / 中段 / 底部
        XCTAssertTrue(qaTapID("nine_ball_adjust"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        for _ in 0..<6 where form.exists {
            form.swipeDown()
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        snap("setup-folk-3-shot9-expanded-top")
        if form.exists { form.swipeUp(); RunLoop.current.run(until: Date().addingTimeInterval(0.3)) }
        snap("setup-folk-3-shot9-expanded-mid")
        if form.exists { form.swipeUp(); RunLoop.current.run(until: Date().addingTimeInterval(0.3)) }
        snap("setup-folk-3-shot9-expanded-bottom")

        // 2人 4/6/9 球；3人 4/6；4人 9球
        XCTAssertTrue(qaNineBallOpenSetup())
        qaSelectNineBallSetup(family: "民间追分", count: 2)
        qaSetNineBallShotTracking(true)
        XCTAssertTrue(qaTapID("nine_ball_shot_size_4")); RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        snap("setup-folk-2-shot4")
        XCTAssertTrue(qaTapID("nine_ball_shot_size_6")); RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        snap("setup-folk-2-shot6")
        XCTAssertTrue(qaTapID("nine_ball_shot_size_9")); RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        snap("setup-folk-2-shot9")

        XCTAssertTrue(qaTapID("nine_ball_player_count_3")); RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        XCTAssertTrue(qaTapID("nine_ball_shot_size_4")); RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        snap("setup-folk-3-shot4")
        XCTAssertTrue(qaTapID("nine_ball_shot_size_6")); RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        snap("setup-folk-3-shot6")

        XCTAssertTrue(qaTapID("nine_ball_player_count_4")); RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        XCTAssertTrue(qaTapID("nine_ball_shot_size_9")); RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        snap("setup-folk-4-shot9")

        // 叠分 2/3/4 + 展开顶/底
        XCTAssertTrue(qaNineBallOpenSetup())
        qaSelectNineBallSetup(family: "叠分", count: 2)
        snap("setup-classic-2")
        XCTAssertTrue(qaTapID("nine_ball_player_count_3")); RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        snap("setup-classic-3")
        XCTAssertTrue(qaTapID("nine_ball_player_count_4")); RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        snap("setup-classic-4")
        XCTAssertTrue(qaTapID("nine_ball_player_count_2")); RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        scrollUntilExists(identifier: "nine_ball_adjust")
        XCTAssertTrue(qaTapID("nine_ball_adjust"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        let cform = app.scrollViews.firstMatch
        for _ in 0..<6 where cform.exists {
            cform.swipeDown()
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        snap("setup-classic-4-expanded-top")
        if cform.exists { cform.swipeUp(); RunLoop.current.run(until: Date().addingTimeInterval(0.3)); cform.swipeUp(); RunLoop.current.run(until: Date().addingTimeInterval(0.3)) }
        snap("setup-classic-4-expanded-bottom")

        // 比赛积分 2人 + 展开顶/底 + 总局数问号说明弹窗
        XCTAssertTrue(qaNineBallOpenSetup())
        qaSelectNineBallSetup(family: "比赛积分", count: nil)
        snap("setup-tournament-2")
        scrollUntilExists(identifier: "nine_ball_adjust")
        XCTAssertTrue(qaTapID("nine_ball_adjust"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        let tform = app.scrollViews.firstMatch
        for _ in 0..<6 where tform.exists {
            tform.swipeDown()
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        snap("setup-tournament-2-expanded-top")
        if tform.exists { tform.swipeUp(); RunLoop.current.run(until: Date().addingTimeInterval(0.3)); tform.swipeUp(); RunLoop.current.run(until: Date().addingTimeInterval(0.3)) }
        snap("setup-tournament-2-expanded-bottom")
        let racksHelp = app.buttons["nine_ball_racks_help"]
        XCTAssertTrue(racksHelp.waitForExistence(timeout: 3), "Missing racks help")
        racksHelp.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        snap("setup-total-racks-help")
        // 问号说明已改成锚定气泡（SystemHelpButton，与五人制足球「半场时长」一致），
        // 不再有「知道了」按钮；点气泡外空白处关闭。
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06)).tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))

        // 赛制说明弹窗（顶部 + 滚动底部）
        XCTAssertTrue(qaNineBallOpenSetup())
        let help = app.buttons["nine_ball_setup_help"]
        XCTAssertTrue(help.waitForExistence(timeout: 3), "Missing setup help")
        help.tap()
        XCTAssertTrue(app.navigationBars["赛制说明"].waitForExistence(timeout: 6), "Missing rules sheet")
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        snap("setup-rules")
        let rform = app.scrollViews.firstMatch
        if rform.exists { rform.swipeUp(); RunLoop.current.run(until: Date().addingTimeInterval(0.4)) }
        snap("setup-rules-bottom")
        app.buttons["完成"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["赛制说明"].waitForNonExistence(timeout: 5))
    }

    // MARK: - QA diagnostic (nine-ball shot toggle hitability)

    func testQANineBallDiagnoseShotToggle() {
        continueAfterFailure = false
        defer { app?.terminate() }
        XCTAssertTrue(qaNineBallOpenSetup())
        let card = app.descendants(matching: .any)["nine_ball_shot_setting"].firstMatch
        let sw = app.switches["nine_ball_shot_enabled"].firstMatch
        let swAny = app.descendants(matching: .any)["nine_ball_shot_enabled"].firstMatch
        for el in [card, sw, swAny] {
            print("DIAG nineball exists=\(el.exists) frame=\(el.frame) hittable=\(el.isHittable) value=\(el.value as? String ?? "nil") label=\(el.label) type=\(el.elementType.rawValue)")
        }
        let children = card.children(matching: .any)
        let n = children.count
        print("DIAG card children count=\(n)")
        for i in 0..<n {
            let c = children.element(boundBy: i)
            print("DIAG child[\(i)] frame=\(c.frame) hittable=\(c.isHittable) label=\(c.label) type=\(c.elementType.rawValue) value=\(c.value as? String ?? "nil")")
        }
        snap("qa_nineball_diag_toggle")
    }

    // MARK: - QA v3 opener + confirm dialog clean capture

    func testQANineBallOpenerConfirmV3() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }

        XCTAssertTrue(qaNineBallOpenSetup(introSeen: false))
        qaSelectNineBallSetup(family: "民间追分", count: 2)
        qaSetNineBallShotTracking(true)
        XCTAssertTrue(qaTapID("nine_ball_shot_size_9"))
        XCTAssertTrue(tapStart())

        // 首局开球人选择 → 开球杆说明
        let ack = app.buttons["nine_ball_breaker_intro_ack"]

        // 等弹窗存在、设备方向稳定为横屏、动画结束后再多等 1.8s 再截图
        XCTAssertTrue(qaWait("nine_opening_breaker_dialog", timeout: 8), "Missing opener dialog")
        XCTAssertFalse(ack.exists)
        qaNineBallWaitOrientation(landscape: true)
        RunLoop.current.run(until: Date().addingTimeInterval(1.8))
        snap("shot-opener")

        let opener = app.descendants(matching: .any)["nine_opening_breaker_dialog"].firstMatch
        print("DIAG V3 opener exists=\(opener.exists) frame=\(opener.frame) hittable=\(opener.isHittable)")
        for id in ["nine_opening_breaker_close", "scoreboard_close", "modal_close_button"] {
            let c = app.buttons[id].firstMatch
            if c.exists { print("DIAG V3 opener close[\(id)] frame=\(c.frame) hittable=\(c.isHittable) label=\(c.label)") }
        }
        let openerButtons = app.buttons.matching(NSPredicate(format: "label IN %@", ["玩家一", "玩家二", "随机", "确定"]))
        var openerLabels: [String] = []
        for i in 0..<openerButtons.count { openerLabels.append(openerButtons.element(boundBy: i).label) }
        print("DIAG V3 opener buttons=\(openerLabels)")

        // 确认开球人
        let confirmBreaker = app.buttons["nine_opening_breaker_confirm"]
        XCTAssertTrue(confirmBreaker.waitForExistence(timeout: 4))
        confirmBreaker.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["nine_opening_breaker_dialog"].firstMatch.waitForNonExistence(timeout: 6))
        XCTAssertTrue(ack.waitForExistence(timeout: 10), "Missing breaker intro")
        ack.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        // 选球（1 号）→ 三按钮底部行（犯规 / 确认本杆 / 取消）
        let ball1 = app.buttons["nine_shot_ball_1"]
        XCTAssertTrue(ball1.waitForExistence(timeout: 12), "Shot panel did not open")
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        ball1.tap()
        XCTAssertTrue(app.buttons["nine_shot_ok"].waitForExistence(timeout: 4))
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        snap("shot-ball-confirm")

        var footer: [String] = []
        for id in ["nine_shot_foul", "nine_shot_ok", "nine_shot_cancel"] {
            let b = app.buttons[id].firstMatch
            if b.exists { footer.append("\(id):\(b.label)") }
        }
        print("DIAG V3 footer buttons=\(footer)")

        // 取消选球，避免直接记 1 号；二级确认弹窗仅在打进 9 号时弹出
        app.buttons["nine_shot_cancel"].tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))

        // 选 9 号 → 点「确认本杆」→ 二级确认弹窗
        let ball9 = app.buttons["nine_shot_ball_9"]
        XCTAssertTrue(ball9.waitForExistence(timeout: 4), "Missing ball 9")
        ball9.tap()
        XCTAssertTrue(app.buttons["nine_shot_ok"].waitForExistence(timeout: 4))
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        app.buttons["nine_shot_ok"].tap()
        XCTAssertTrue(qaWait("nine_ball_transfer_dialog", timeout: 5), "Missing confirm overlay")
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        snap("shot-confirm-dialog-landscape")

        let overlay = app.descendants(matching: .any)["nine_ball_transfer_dialog"].firstMatch
        print("DIAG V3 overlay exists=\(overlay.exists) frame=\(overlay.frame) hittable=\(overlay.isHittable)")
        let back = app.buttons["scoreboard_back_button"].firstMatch
        let menu = app.buttons["scoreboard_menu_button"].firstMatch
        print("DIAG V3 overlay back=\(back.exists) hittable=\(back.isHittable) frame=\(back.frame) menu=\(menu.exists) hittable=\(menu.isHittable) frame=\(menu.frame)")
        // 运行时二级弹窗按钮标识符被外层容器覆盖，按文案定位：取消 / 确认…
        let cancelBtn = app.buttons.matching(NSPredicate(format: "label == %@", "取消")).firstMatch
        let confirmBtn = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "确认")).firstMatch
        print("DIAG V3 overlay cancel=\(cancelBtn.exists) label=\(cancelBtn.label) frame=\(cancelBtn.frame) confirm=\(confirmBtn.exists) label=\(confirmBtn.label) frame=\(confirmBtn.frame)")

        // 提交本杆（二级弹窗确认按钮，按文案定位）
        XCTAssertTrue(confirmBtn.waitForExistence(timeout: 3), "Missing overlay confirm")
        confirmBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))

        // 撤销上一步
        let undo = app.buttons["nine_shot_undo"]
        if undo.waitForExistence(timeout: 3) {
            undo.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.8))
            snap("shot-undo")
        }

        // 结束本场 → 整场结算 → 记录明细
        qaNineBallFinishViaMenu("shot-end-confirm")
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        snap("shot-result")
        app.buttons["game_over_action_records"].tap()
        if qaNineBallWaitRecordDetail() {
            RunLoop.current.run(until: Date().addingTimeInterval(1.2))
            snap("shot-detail")
            let seg = app.segmentedControls.buttons["明细"]
            if seg.waitForExistence(timeout: 3) {
                seg.tap()
                RunLoop.current.run(until: Date().addingTimeInterval(0.9))
                snap("shot-detail-breakdown")
            }
        }
    }

    // MARK: - QA v3 result rack + record detail (no undo, keep the pot)

    func testQANineBallResultRackV3() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        XCTAssertTrue(qaNineBallOpenSetup(introSeen: false))
        qaSelectNineBallSetup(family: "民间追分", count: 2)
        qaSetNineBallShotTracking(true)
        XCTAssertTrue(qaTapID("nine_ball_shot_size_9"))
        XCTAssertTrue(tapStart())

        let ack = app.buttons["nine_ball_breaker_intro_ack"]
        qaNineBallWaitOpeningBreakerAndConfirm()
        XCTAssertTrue(ack.waitForExistence(timeout: 10), "Missing breaker intro")
        ack.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        qaNineBallWaitOrientation(landscape: true)

        let ball9 = app.buttons["nine_shot_ball_9"]
        XCTAssertTrue(ball9.waitForExistence(timeout: 12), "Shot panel did not open")
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
        ball9.tap()
        XCTAssertTrue(app.buttons["nine_shot_ok"].waitForExistence(timeout: 4))
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        app.buttons["nine_shot_ok"].tap()
        XCTAssertTrue(qaWait("nine_ball_transfer_dialog", timeout: 5), "Missing confirm overlay")
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        let confirmBtn = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "确认")).firstMatch
        XCTAssertTrue(confirmBtn.waitForExistence(timeout: 3), "Missing overlay confirm")
        confirmBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))

        // 结束本场 → 整场结算（已记录进九，不撤销）
        qaNineBallFinishViaMenu("shot-end-confirm")
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        snap("shot-result-rack")
        app.buttons["game_over_action_records"].tap()
        if qaNineBallWaitRecordDetail() {
            RunLoop.current.run(until: Date().addingTimeInterval(1.2))
            snap("shot-detail-rack")
            let seg = app.segmentedControls.buttons["明细"]
            if seg.waitForExistence(timeout: 3) {
                seg.tap()
                RunLoop.current.run(until: Date().addingTimeInterval(0.9))
                snap("shot-detail-rack-breakdown")
            }
        }
    }

    // MARK: - QA v2 portrait panels: 只记分 / 叠分

    func testQANineBallNrClassicPortraitV2() {
        continueAfterFailure = true
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }

        // ---------- 只记分（民间追分 2人 · 逐杆关闭）竖屏 ----------
        XCTAssertTrue(qaNineBallOpenSetup())
        qaSelectNineBallSetup(family: "民间追分", count: 2)
        qaSetNineBallShotTracking(false)
        XCTAssertTrue(tapStart())
        qaNineBallWaitOpeningBreakerAndConfirm()
        qaNineBallWaitOrientation(landscape: true)
        if qaNineBallOpenMenu() {
            _ = qaNineBallMenuTap("scoreboard_menu_action_layout")
            qaNineBallWaitOrientation(landscape: false, timeout: 20)
            RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        }
        snap("nr-board")

        qaNineBallTapPlayerColumn(0, count: 2)
        if qaWait("nine_ball_action_dialog", timeout: 4) {
            snap("nr-add")
            _ = qaTapID("nine_ball_action_normal_win")
            RunLoop.current.run(until: Date().addingTimeInterval(0.9))
            snap("nr-after-add")
        }
        qaNineBallTapPlayerColumn(1, count: 2)
        if qaWait("nine_ball_action_dialog", timeout: 4) {
            _ = qaTapID("nine_ball_action_foul")
            RunLoop.current.run(until: Date().addingTimeInterval(0.9))
            snap("nr-after-foul")
        }
        qaNineBallTapPlayerColumn(0, count: 2)
        if qaWait("nine_ball_action_dialog", timeout: 4) {
            snap("nr-handover-panel")
            _ = qaTapID("nine_ball_action_handoff")
            qaNineBallConfirmHandoffIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.9))
            snap("nr-after-handover")
        }
        if qaNineBallOpenMenu() {
            _ = qaNineBallMenuTap("scoreboard_menu_action_undo")
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            snap("nr-undo")
            qaNineBallCloseMenu()
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        }
        qaNineBallFinishViaMenu("nr-end-confirm")
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        snap("nr-result")
        app.buttons["game_over_action_records"].tap()
        if qaNineBallWaitRecordDetail() {
            RunLoop.current.run(until: Date().addingTimeInterval(1.2))
            snap("nr-detail")
            let detailSeg = app.segmentedControls.buttons["明细"]
            if detailSeg.waitForExistence(timeout: 3) {
                detailSeg.tap()
                RunLoop.current.run(until: Date().addingTimeInterval(0.9))
                snap("nr-detail-breakdown")
            }
        }

        // ---------- 叠分（2人）竖屏 ----------
        XCTAssertTrue(qaNineBallOpenSetup())
        let classic = app.buttons["叠分"].firstMatch
        if classic.waitForExistence(timeout: 3) {
            classic.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        }
        XCTAssertTrue(qaTapID("nine_ball_player_count_2"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        XCTAssertTrue(tapStart())
        qaNineBallWaitOrientation(landscape: true)
        if qaNineBallOpenMenu() {
            _ = qaNineBallMenuTap("scoreboard_menu_action_layout")
            qaNineBallWaitOrientation(landscape: false, timeout: 20)
            RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        }
        snap("classic-board")
        qaNineBallTapPlayerColumn(0, count: 2)
        if qaWait("nine_ball_action_dialog", timeout: 4) {
            snap("classic-add")
            _ = qaTapID("nine_ball_action_normal_win")
            RunLoop.current.run(until: Date().addingTimeInterval(0.9))
            snap("classic-after-add")
        }
        qaNineBallTapPlayerColumn(1, count: 2)
        if qaWait("nine_ball_action_dialog", timeout: 4) {
            snap("classic-foul-panel")
            _ = qaTapID("nine_ball_action_foul")
            RunLoop.current.run(until: Date().addingTimeInterval(0.9))
            snap("classic-after-foul")
        }
        qaNineBallTapPlayerColumn(0, count: 2)
        if qaWait("nine_ball_action_dialog", timeout: 4) {
            // 叠分无让杆入口，以自由球覆盖换种类操作
            _ = qaTapID("nine_ball_action_ball_in_hand")
            RunLoop.current.run(until: Date().addingTimeInterval(0.9))
            snap("classic-after-handover")
        }
        qaNineBallFinishViaMenu("classic-end-confirm")
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        snap("classic-result")
        app.buttons["game_over_action_records"].tap()
        if qaNineBallWaitRecordDetail() {
            RunLoop.current.run(until: Date().addingTimeInterval(1.2))
            snap("classic-detail")
            let detailSeg = app.segmentedControls.buttons["明细"]
            if detailSeg.waitForExistence(timeout: 3) {
                detailSeg.tap()
                RunLoop.current.run(until: Date().addingTimeInterval(0.9))
                snap("classic-detail-breakdown")
            }
        }
    }

    // MARK: - C group lifetime membership, daily poster and New Year receipt

    func testCaptureLifetimeMembershipPosterStates() throws {
        continueAfterFailure = false

        func element(_ identifier: String) -> XCUIElement {
            app.descendants(matching: .any)[identifier].firstMatch
        }

        // 1. Lifetime member center panel and daily poster from member center.
        relaunch(extraArguments: ["-UITestFakeSession", "-UITestFakeLifetimeSession", "-UITestRecordFixtures"])
        XCTAssertTrue(selectTab("我的"))
        let membership = element("settings_membership_entry")
        XCTAssertTrue(membership.waitForExistence(timeout: 12))
        membership.tap()
        let panel = element("lifetime_member_panel")
        XCTAssertTrue(panel.waitForExistence(timeout: 12))
        snap("c_member_center_lifetime_panel")
        let memberShare = element("lifetime_member_share")
        XCTAssertTrue(memberShare.waitForExistence(timeout: 5))
        if !memberShare.isHittable { app.swipeUp() }
        memberShare.tap()
        XCTAssertTrue(element("lifetime_poster_image").waitForExistence(timeout: 15))
        snap("c_daily_poster_preview_member_center")
        element("lifetime_poster_back").tap()
        XCTAssertTrue(panel.waitForExistence(timeout: 8))

        // 2. Card zoom.
        element("lifetime_card").tap()
        XCTAssertTrue(element("lifetime_card_zoom").waitForExistence(timeout: 8))
        snap("c_lifetime_card_zoom")
        element("lifetime_card_zoom_close").tap()

        // 3. Me tab recommendation entry and daily poster preview with share-link action.
        relaunch(extraArguments: ["-UITestFakeSession", "-UITestFakeLifetimeSession", "-UITestRecordFixtures"])
        XCTAssertTrue(selectTab("我的"))
        let recommend = element("settings_recommend_friends_entry")
        XCTAssertTrue(recommend.waitForExistence(timeout: 12))
        snap("c_me_tab_recommend_entry")
        recommend.tap()
        XCTAssertTrue(element("lifetime_poster_image").waitForExistence(timeout: 15))
        snap("c_daily_poster_preview_me_tab")
        element("lifetime_poster_back").tap()

        // 4. Receipt fixtures (regular and campaign) and the campaign poster preview.
        relaunch(extraArguments: ["-UITestLifetimePreview", "receipt_regular"], waitForTabBar: false)
        XCTAssertTrue(element("lifetime_receipt").waitForExistence(timeout: 15))
        snap("c_receipt_regular")
        element("lifetime_receipt_poster").tap()
        XCTAssertTrue(element("lifetime_poster_image").waitForExistence(timeout: 15))
        snap("c_daily_poster_preview_from_receipt")

        relaunch(extraArguments: ["-UITestLifetimePreview", "receipt_promo"], waitForTabBar: false)
        XCTAssertTrue(element("lifetime_receipt").waitForExistence(timeout: 15))
        snap("c_receipt_promo")
        element("lifetime_receipt_poster").tap()
        XCTAssertTrue(element("lifetime_poster_image").waitForExistence(timeout: 15))
        snap("c_promo_poster_preview")

        // 5. Dark-mode panel -> fixed-light overlay -> theme restored after close.
        relaunch(extraArguments: [
            "-UITestFakeSession", "-UITestFakeLifetimeSession", "-UITestRecordFixtures",
            "-jifen-v2.appAppearanceMode", "dark"
        ])
        XCTAssertTrue(selectTab("我的"))
        let darkMembership = element("settings_membership_entry")
        XCTAssertTrue(darkMembership.waitForExistence(timeout: 12))
        darkMembership.tap()
        XCTAssertTrue(element("lifetime_member_panel").waitForExistence(timeout: 12))
        snap("c_member_center_dark_panel")
        let darkShare = element("lifetime_member_share")
        XCTAssertTrue(darkShare.waitForExistence(timeout: 5))
        if !darkShare.isHittable { app.swipeUp() }
        darkShare.tap()
        XCTAssertTrue(element("lifetime_poster_image").waitForExistence(timeout: 15))
        snap("c_daily_poster_preview_light_in_dark_app")
        element("lifetime_poster_back").tap()
        XCTAssertTrue(element("lifetime_member_panel").waitForExistence(timeout: 8))
        snap("c_member_center_dark_panel_restored")
    }

    func testCaptureLifetimeHiddenForEnglish() throws {
        continueAfterFailure = false
        func element(_ identifier: String) -> XCUIElement {
            app.descendants(matching: .any)[identifier].firstMatch
        }
        // Non-Simplified-Chinese locales keep the existing membership UI: no Me-tab
        // recommend entry, no lifetime member-center panel, so no new receipt/poster.
        relaunch(extraArguments: ["-UITestFakeSession", "-UITestFakeLifetimeSession", "-UITestRecordFixtures"],
                 locale: UITestLocale.en)
        XCTAssertTrue(selectTab("Me"))
        let membership = element("settings_membership_entry")
        XCTAssertTrue(membership.waitForExistence(timeout: 12))
        XCTAssertFalse(element("settings_recommend_friends_entry").exists)
        snap("c_me_tab_en_no_recommend_entry")
        membership.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        XCTAssertFalse(element("lifetime_member_panel").exists)
        XCTAssertFalse(element("lifetime_card").exists)
        snap("c_member_center_en_no_lifetime_panel")
    }

    private func writeManifest(count: Int) {
        let listing = ((try? FileManager.default.contentsOfDirectory(atPath: UITestScreenshotStore.outputDirectory.path)) ?? [])
            .filter { $0.hasSuffix(".png") }
            .sorted()
            .joined(separator: "\n")
        let manifest = UITestScreenshotStore.outputDirectory.appendingPathComponent("INDEX.txt")
        try? """
        UITestScreenshots index
        generated: \(ISO8601DateFormatter().string(from: Date()))
        \(UITestScreenshotStore.devicePrefix) count: \(count)
        total count: \(UITestScreenshotStore.totalWrittenFileCount())

        \(listing)
        """.write(to: manifest, atomically: true, encoding: .utf8)
    }
}

// MARK: - QANineExtra

extension FullAppScreenshotUITests {
    private func qaNineExtraOpenTournament(racks: Int) {
        XCTAssertTrue(qaNineBallOpenSetup())
        qaSelectNineBallSetup(family: "比赛积分", count: nil)
        XCTAssertTrue(qaTapID("nine_ball_racks_\(racks)", scroll: true))
        snap("nine_extra_tournament_setup_\(racks)")
        XCTAssertTrue(tapStart())
        qaNineBallWaitOpeningBreakerAndConfirm()
        qaNineBallWaitOrientation(landscape: true)
        XCTAssertTrue(qaWait("nine_ball_player_0_tile"))
    }

    private func qaNineExtraRotate(landscape: Bool) {
        XCTAssertTrue(qaNineBallOpenMenu())
        XCTAssertTrue(qaNineBallMenuTap("scoreboard_menu_action_layout"))
        qaNineBallWaitOrientation(landscape: landscape)
    }

    private func qaNineExtraEvent(_ kind: String, player: Int, count: Int = 2, panel: String? = nil) {
        qaNineBallTapPlayerColumn(player, count: count)
        XCTAssertTrue(qaWait("nine_ball_action_dialog", timeout: 5))
        if let panel { snap(panel) }
        XCTAssertTrue(qaTapID("nine_ball_action_\(kind)"))
        XCTAssertTrue(app.descendants(matching: .any)["nine_ball_action_dialog"].firstMatch.waitForNonExistence(timeout: 4))
    }

    private func qaNineExtraTournamentResult(_ prefix: String) {
        XCTAssertTrue(qaWait("game_over_dialog"))
        snap("\(prefix)_game_over")
        XCTAssertTrue(qaTapID("game_over_action_records"))
        XCTAssertTrue(qaNineBallWaitRecordDetail())
        snap("\(prefix)_record", settle: 1.3)
    }

    func testQANineExtraTournamentNormalFinish() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        qaNineExtraOpenTournament(racks: 1)
        snap("nine_extra_tournament_initial")
        qaNineExtraEvent("foul", player: 1)
        XCTAssertFalse(app.descendants(matching: .any)["game_over_dialog"].firstMatch.exists)
        snap("nine_extra_tournament_first_foul")
        qaNineExtraRotate(landscape: false)
        snap("nine_extra_tournament_portrait")
        qaNineExtraEvent("normal_win", player: 0, panel: "nine_extra_tournament_portrait_actions")
        qaNineExtraTournamentResult("nine_extra_tournament_normal")
    }

    func testQANineExtraTournamentEarlyFinish() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        qaNineExtraOpenTournament(racks: 5)
        qaNineExtraEvent("foul", player: 1)
        qaNineExtraEvent("foul", player: 1)
        qaNineExtraEvent("foul", player: 1, panel: "nine_extra_tournament_third_foul_warning")
        snap("nine_extra_tournament_third_foul_result")
        // 三犯判负给对方 4 分。随后连赢两局小金，18 分仍能追上，第 4 局结束领先 25 分才提前结束。
        for rack in 2...4 {
            XCTAssertFalse(app.descendants(matching: .any)["game_over_dialog"].firstMatch.exists)
            qaNineExtraEvent("small_gold", player: 0)
            if rack < 4 { snap("nine_extra_tournament_rack_\(rack)") }
        }
        qaNineExtraTournamentResult("nine_extra_tournament_early")
    }

    func testQANineExtraClassicThreePenalty() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        XCTAssertTrue(qaNineBallOpenSetup())
        qaSelectNineBallSetup(family: "叠分", count: 3)
        XCTAssertTrue(tapStart())
        qaNineBallWaitOrientation(landscape: true)
        XCTAssertTrue(qaWait("nine_ball_player_0_tile"))
        snap("nine_extra_classic_three_landscape")
        qaNineExtraEvent("big_gold", player: 0, count: 3)
        snap("nine_extra_classic_three_big_gold")
        qaNineExtraRotate(landscape: false)
        snap("nine_extra_classic_three_portrait")
        qaNineExtraEvent("penalty", player: 0, count: 3, panel: "nine_extra_classic_three_actions")
        XCTAssertTrue(qaWait("nine_ball_penalty_dialog"))
        XCTAssertTrue(qaTapID("nine_ball_penalty_chip_custom"))
        XCTAssertTrue(qaTapID("nine_ball_penalty_more"))
        snap("nine_extra_classic_three_custom_penalty")
        XCTAssertTrue(qaTapID("nine_ball_penalty_apply"))
        XCTAssertTrue(app.descendants(matching: .any)["nine_ball_penalty_dialog"].firstMatch.waitForNonExistence(timeout: 4))
        snap("nine_extra_classic_three_penalty_applied")
        qaNineBallFinishViaMenu("nine_extra_classic_three_end_confirm")
        snap("nine_extra_classic_three_game_over")
    }

    func testQANineExtraFourShotManual() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        XCTAssertTrue(qaNineBallOpenSetup())
        qaSelectNineBallSetup(family: "民间追分", count: 4)
        qaSetNineBallShotTracking(true)
        XCTAssertTrue(qaTapID("nine_ball_shot_size_6"))
        XCTAssertTrue(tapStart())
        qaNineBallWaitOpeningBreakerAndConfirm()
        qaNineBallWaitOrientation(landscape: true)
        XCTAssertTrue(qaWait("nine_shot_manual"))
        snap("nine_extra_four_shot_six_landscape")
        qaNineExtraRotate(landscape: false)
        snap("nine_extra_four_shot_six_portrait")
        XCTAssertTrue(qaTapID("nine_shot_manual"))
        XCTAssertTrue(qaWait("nine_ball_transfer_dialog"))
        snap("nine_extra_four_shot_manual")
        qaNineBallConfirmTransfer()
        XCTAssertTrue(qaWait("nine_shot_rack_winner"))
        snap("nine_extra_four_shot_manual_winner")
        XCTAssertTrue(qaTapID("nine_shot_next"))
        XCTAssertTrue(qaWait("nine_shot_manual"))
        snap("nine_extra_four_shot_next")
        qaNineExtraRotate(landscape: true)
        snap("nine_extra_four_shot_next_landscape")
    }
}

// QAPlainAndSnooker
extension FullAppScreenshotUITests {
    private func qaOpenCueBoard(snooker: Bool, prefix: String) {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(openPriorityScoreboardSetup(
            id: snooker ? "snooker" : "billiards", label: snooker ? "斯诺克" : "普通台球"
        ))
        if snooker {
            let three = app.buttons.matching(NSPredicate(format: "label == %@", "3")).firstMatch
            XCTAssertTrue(three.waitForExistence(timeout: 4))
            three.tap()
        }
        snap(prefix + "_setup")
        XCTAssertTrue(tapStart())
        XCTAssertTrue(waitForPriorityScoreboard())
        qaNineBallWaitOrientation(landscape: true)
        XCTAssertTrue(qaWait(snooker ? "snooker_ball_1" : "scoreboard_left_panel"))
        snap(prefix + "_board")
    }

    private func qaCueScore(_ side: String, _ points: Int) {
        // Snooker exposes the main score and break as separate children of the panel.
        let panel = app.otherElements["scoreboard_\(side)_panel"].firstMatch
        if panel.exists {
            let values = panel.staticTexts.matching(NSPredicate(format: "label == %@", String(points)))
            XCTAssertTrue(values.firstMatch.waitForExistence(timeout: 4), "\(side) score should be \(points)")
            return
        }
        let score = app.staticTexts.matching(
            NSPredicate(format: "identifier == %@ AND label == %@", "scoreboard_\(side)_panel", String(points))
        ).firstMatch
        XCTAssertTrue(score.waitForExistence(timeout: 4), "\(side) score should be \(points)")
    }

    private func qaCueFinish(action: String, prefix: String) {
        XCTAssertTrue(openPriorityScoreboardMenu())
        let button = app.buttons["scoreboard_menu_action_" + action].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 4) && button.isHittable)
        let center = button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.tap()
        XCTAssertFalse(app.descendants(matching: .any)["game_over_dialog"].firstMatch.exists)
        UITestScreenshotStore.capture(app, name: prefix + "_confirm", testCase: self, settleNanoseconds: 50_000_000)
        // The screenshot can outlast the two-second confirmation window on a busy simulator.
        // Check expiry separately, then send two individual taps without a screenshot in between.
        RunLoop.current.run(until: Date().addingTimeInterval(2.2))
        XCTAssertTrue(button.isHittable)
        XCTAssertFalse(app.descendants(matching: .any)["game_over_dialog"].firstMatch.exists)
        center.tap()
        center.tap()
        XCTAssertTrue(qaWait("scoreboard_match_end_dialog"))
        XCTAssertTrue(qaTapID("scoreboard_match_end_save"))
        XCTAssertTrue(qaWait("game_over_dialog"))
        snap(prefix + "_result")
    }

    func testQAPlainBilliardsSettlement() {
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        qaOpenCueBoard(snooker: false, prefix: "plain_pool")
        for (side, points) in [("left", 1), ("right", 1), ("left", 2)] {
            gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: side == "left" ? 0.25 : 0.75, dy: 0.5)).tap()
            qaCueScore(side, points)
        }
        snap("plain_pool_scored")
        qaCueFinish(action: "settleMatch", prefix: "plain_pool_settle")
    }

    func testQAPlainBilliardsEarlyEnd() {
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        qaOpenCueBoard(snooker: false, prefix: "plain_pool_early")
        gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap()
        qaCueScore("right", 1)
        qaCueFinish(action: "endGame", prefix: "plain_pool_early")
    }

    func testQASnookerClearance() {
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        qaOpenCueBoard(snooker: true, prefix: "snooker_pool")
        // 15 reds with blacks followed by the six colours, then settle the second frame.
        for _ in 0..<15 {
            app.buttons["snooker_ball_1"].tap()
            app.buttons["snooker_ball_7"].tap()
        }
        qaCueScore("left", 120)
        snap("snooker_pool_colours")
        for points in 2...7 { app.buttons["snooker_ball_\(points)"].tap() }
        XCTAssertTrue(qaWait("snooker_next_frame_button"))
        XCTAssertTrue(app.buttons["snooker_finish_match_button"].isHittable)
        snap("snooker_pool_frame_result")
        XCTAssertTrue(qaTapID("snooker_next_frame_button"))
        qaCueScore("left", 0)
        snap("snooker_pool_next_frame")
        // The second frame opens on the right. A foul gives the first-frame winner the lead.
        XCTAssertTrue(qaTapID("snooker_foul_button"))
        XCTAssertTrue(qaTapID("snooker_foul_4"))
        qaCueScore("left", 4)
        XCTAssertTrue(openPriorityScoreboardMenu())
        XCTAssertTrue(qaNineBallMenuTap("scoreboard_menu_action_settleFrame"))
        XCTAssertTrue(app.staticTexts["选择本局胜方"].firstMatch.waitForExistence(timeout: 5))
        snap("snooker_pool_settle_frame")
        app.buttons["结算本局"].firstMatch.tap()
        XCTAssertTrue(qaWait("game_over_dialog"))
        snap("snooker_pool_match_result")
    }

    func testQASnookerFoulEarlyEnd() {
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        qaOpenCueBoard(snooker: true, prefix: "snooker_pool_early")
        XCTAssertTrue(qaTapID("snooker_ball_1"))
        XCTAssertTrue(qaTapID("snooker_ball_7"))
        qaCueScore("left", 8)
        snap("snooker_pool_scored")
        XCTAssertTrue(qaTapID("snooker_foul_button"))
        for points in 4...7 {
            let button = app.buttons["snooker_foul_\(points)"]
            XCTAssertTrue(button.waitForExistence(timeout: 3) && button.isHittable)
            XCTAssertTrue(app.windows.firstMatch.frame.contains(button.frame))
        }
        snap("snooker_pool_foul")
        XCTAssertTrue(qaTapID("snooker_red_increment"))
        XCTAssertEqual(app.staticTexts["snooker_foul_reds"].label, "1")
        XCTAssertFalse(app.buttons["snooker_special_pot"].exists, "连续得分期间没有自由球")
        XCTAssertTrue(qaTapID("snooker_red_decrement"))
        XCTAssertFalse(app.buttons["snooker_red_decrement"].isEnabled)
        XCTAssertTrue(qaTapID("snooker_red_increment"))
        snap("snooker_pool_foul_red")
        XCTAssertTrue(qaTapID("snooker_foul_5"))
        qaCueScore("right", 5)
        XCTAssertTrue(app.buttons["snooker_ball_1"].label.contains("13"))
        snap("snooker_pool_after_foul")
        XCTAssertTrue(qaTapID("snooker_foul_button"))
        let special = app.buttons["snooker_special_pot"]
        XCTAssertTrue(special.waitForExistence(timeout: 3) && special.isEnabled)
        XCTAssertEqual(app.staticTexts["snooker_foul_reds"].label, "0")
        XCTAssertTrue(qaTapID("snooker_red_increment"))
        XCTAssertFalse(special.isEnabled)
        snap("snooker_pool_free_blocked")
        XCTAssertTrue(qaTapID("snooker_foul_close"))
        qaCueScore("right", 5)
        qaCueFinish(action: "endGame", prefix: "snooker_pool_early")
    }
}

// QABlackExtra
extension FullAppScreenshotUITests {
    func testQABlackExtraRaceNormal() {
        continueAfterFailure = false
        defer { app?.terminate(); XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(openPriorityScoreboardSetup(id: "eight_ball", label: "黑八"))
        XCTAssertTrue(qaTap("抢局"))
        XCTAssertTrue(tapStart())
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(qaWait("eight_ball_target", timeout: 12))
        let badge = app.descendants(matching: .any)["eight_ball_target"].firstMatch
        guard let raw = badge.value as? String, let target = Int(raw), target > 0 else { return XCTFail("抢局目标无效") }
        for rack in 1...target {
            if rack == target { snap("black_race_match_point") }
            gestureSurface.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        }
        XCTAssertTrue(qaWait("game_over_dialog"))
        snap("black_race_target_reached")
    }

    func testQABlackExtraRotationEarly() {
        continueAfterFailure = false
        defer { app?.terminate() }
        XCTAssertTrue(openPriorityScoreboardSetup(id: "eight_ball", label: "黑八"))
        XCTAssertTrue(qaTap("三人"))
        XCTAssertTrue(qaTap("车轮战"))
        XCTAssertTrue(tapStart())
        XCTAssertTrue(qaTapID("rotation_seat_0", timeout: 12))
        XCTAssertTrue(qaTapID("rotation_continue"))
        XCTAssertTrue(qaWait("rotation_seat_2"))
        XCTAssertTrue(openPriorityScoreboardMenu())
        snap("black_rotation_menu")
        XCTAssertTrue(qaTapID("scoreboard_menu_action_finish"))
        XCTAssertTrue(qaWait("scoreboard_match_end_dialog"))
        snap("black_rotation_early_confirm")
        XCTAssertTrue(qaTapID("scoreboard_match_end_save"))
        XCTAssertTrue(qaWait("rotation_details"))
        snap("black_rotation_early_summary")
    }

    private func qaStartFiveBall(respot: Bool) {
        XCTAssertTrue(openPriorityScoreboardSetup(id: "eight_ball", label: "黑八"))
        XCTAssertTrue(qaTap("三人"))
        XCTAssertTrue(qaTap("分组五球"))
        scrollUntilExists(identifier: "trio_allocation")
        XCTAssertTrue(qaTap("随机分组", scroll: false))
        if respot {
            scrollUntilExists(identifier: "trio_foul")
            XCTAssertTrue(qaTapID("trio_foul", scroll: true))
            XCTAssertTrue(qaTap("退一球", scroll: false))
            snap("black_five_respot_setup")
        }
        XCTAssertTrue(tapStart())
        XCTAssertTrue(qaWait("trio_pot", timeout: 12))
        RunLoop.current.run(until: Date().addingTimeInterval(5))
    }

    private func qaPotFiveBall() {
        XCTAssertTrue(qaTapID("trio_pot"))
        let pick = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'trio_pick_'")).firstMatch
        XCTAssertTrue(pick.waitForExistence(timeout: 4))
        pick.tap()
        let confirm = app.buttons["trio_confirm_pick"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
    }

    func testQAFiveBallRespot() {
        continueAfterFailure = false
        defer { app?.terminate() }
        qaStartFiveBall(respot: true)
        qaPotFiveBall()
        snap("black_five_before_return")
        XCTAssertTrue(qaTapID("trio_foul"))
        let ball = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'trio_respot_'")).firstMatch
        XCTAssertTrue(ball.waitForExistence(timeout: 4))
        snap("black_five_choose_return")
        ball.tap()
        let confirm = app.buttons["trio_confirm_pick"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()
        XCTAssertTrue(ball.waitForNonExistence(timeout: 4))
        snap("black_five_after_return")
    }

    func testQABlackExtraFiveNormal() {
        continueAfterFailure = false
        defer { app?.terminate() }
        qaStartFiveBall(respot: false)
        for _ in 1...5 { qaPotFiveBall() }
        XCTAssertTrue(qaWait("trio_finish"))
        snap("black_five_complete_rack")
        XCTAssertTrue(qaTapID("trio_finish"))
        XCTAssertTrue(qaWait("trio_details"))
        snap("black_five_complete_summary")
    }

    private func qaClearStripes() {
        XCTAssertTrue(openPriorityScoreboardSetup(id: "eight_ball", label: "黑八"))
        XCTAssertTrue(qaTap("三人"))
        XCTAssertTrue(qaTap("花色计分"))
        XCTAssertTrue(tapStart())
        XCTAssertTrue(qaTapID("trio_pot", timeout: 12))
        XCTAssertTrue(qaTapID("trio_suit_1"))
        XCTAssertTrue(qaTapID("trio_confirm_pot"))
        for _ in 2...7 { XCTAssertTrue(qaTapID("trio_pot")) }
        XCTAssertFalse(app.buttons["trio_pot"].exists)
    }

    func testQABlackFreeBallAfterClearance() {
        continueAfterFailure = false
        defer { app?.terminate() }
        qaClearStripes()
        XCTAssertTrue(qaTapID("trio_foul"))
        XCTAssertTrue(qaTapID("trio_free_ball"))
        XCTAssertTrue(qaTapID("trio_free_stripe"))
        snap("black_suit_free_empty")
        XCTAssertTrue(qaTapID("trio_confirm_foul"))
        XCTAssertTrue(app.buttons["进黑八"].firstMatch.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["trio_pot"].exists)
        snap("black_suit_free_black")
    }

    func testQABlackExtraSuitRotationOnly() {
        continueAfterFailure = false
        defer { app?.terminate() }
        qaClearStripes()
        snap("black_suit_cleared")
        XCTAssertTrue(qaTapID("trio_eight"))
        XCTAssertTrue(qaWait("trio_confirm_black"))
        snap("black_suit_clearance_bonus")
        XCTAssertTrue(qaTapID("trio_eight_close"))
        XCTAssertTrue(qaTapID("trio_miss"))
        XCTAssertTrue(qaTapID("trio_eight"))
        XCTAssertTrue(qaTapID("trio_eight_proceed"))
        let priority = app.buttons["trio_eight_priority"]
        XCTAssertTrue(priority.waitForExistence(timeout: 4))
        XCTAssertFalse(priority.isEnabled)
        XCTAssertTrue(app.buttons["trio_eight_rotation"].isSelected)
        XCTAssertTrue(app.buttons["trio_confirm_black"].label.hasPrefix("确认 +1"))
        snap("black_suit_rotation_only")
        XCTAssertTrue(qaTapID("trio_confirm_black"))
        XCTAssertTrue(qaWait("trio_finish"))
        snap("black_suit_complete_rack")
        XCTAssertTrue(qaTapID("trio_finish"))
        XCTAssertTrue(qaWait("trio_details"))
        snap("black_suit_complete_summary")
    }
}

extension FullAppScreenshotUITests {
    func testQANineFourBallFoulAndFinish() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        XCTAssertTrue(qaNineBallOpenSetup())
        qaSelectNineBallSetup(family: "民间追分", count: 2)
        qaSetNineBallShotTracking(true)
        XCTAssertTrue(qaTapID("nine_ball_shot_size_4"))
        XCTAssertTrue(tapStart())
        qaNineBallWaitOpeningBreakerAndConfirm()
        qaNineBallWaitOrientation(landscape: true)
        XCTAssertTrue(qaWait("nine_shot_foul"))
        snap("four_balls_board")
        XCTAssertTrue(qaTapID("nine_shot_foul"))
        XCTAssertTrue(qaWait("nine_ball_penalty_dialog"))
        snap("four_balls_foul")
        XCTAssertTrue(qaTapID("nine_ball_penalty_apply"))
        XCTAssertTrue(app.descendants(matching: .any)["nine_ball_penalty_dialog"].firstMatch.waitForNonExistence(timeout: 5))
        snap("four_balls_foul_applied")
        qaNineExtraRotate(landscape: false)
        snap("four_balls_vertical")
        XCTAssertTrue(qaTapID("nine_shot_ball_9"))
        XCTAssertTrue(qaTapID("nine_shot_ok"))
        XCTAssertTrue(qaWait("nine_ball_transfer_dialog"))
        snap("four_balls_win")
        qaNineBallConfirmTransfer()
        XCTAssertTrue(qaWait("nine_shot_rack_winner"))
        snap("four_balls_rack")
        XCTAssertTrue(qaTapID("nine_shot_finish"))
        XCTAssertTrue(app.buttons["结算"].firstMatch.waitForExistence(timeout: 4))
        snap("four_balls_finish")
        app.buttons["结算"].firstMatch.tap()
        XCTAssertTrue(qaWait("game_over_dialog"))
        snap("four_balls_result")
    }

    func testQANineFourClassic() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait; app?.terminate() }
        XCTAssertTrue(qaNineBallOpenSetup())
        qaSelectNineBallSetup(family: "叠分", count: 4)
        XCTAssertTrue(tapStart())
        qaNineBallWaitOrientation(landscape: true)
        XCTAssertTrue(qaWait("nine_ball_player_0_tile"))
        snap("four_classic_board")
        qaNineExtraEvent("big_gold", player: 0, count: 4, panel: "four_classic_actions")
        snap("four_classic_win")
        qaNineExtraRotate(landscape: false)
        snap("four_classic_vertical")
        qaNineBallFinishViaMenu("four_classic_confirm")
        XCTAssertTrue(qaWait("game_over_dialog"))
        snap("four_classic_result")
    }
}
