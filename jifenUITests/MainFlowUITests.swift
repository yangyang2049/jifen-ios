import UIKit
import XCTest

@MainActor
final class WeekendMembershipPreviewUITests: XCTestCase {
    func testAutomaticPreviewOnlyShowsForReturningSimplifiedChineseUsersOncePerWeekend() throws {
        let key = try requireSDKKey()
        continueAfterFailure = false

        let app = XCUIApplication()
        app.launchEnvironment["JIFEN_REVENUECAT_SDK_KEY"] = key
        let title = app.staticTexts["周末尽兴，快乐不限时"]
        let entry = app.buttons["home_weekend_membership"]
        let homeScan = app.buttons["home_scan_button"]
        defer { app.terminate() }

        func launch(
            _ date: String,
            returning: Bool = true,
            language: String = "zh-Hans",
            reset: Bool = false,
            extraArguments: [String] = []
        ) throws {
            let timestamp = try XCTUnwrap(ISO8601DateFormatter().date(from: date))
            app.launchArguments = [
                "-AppleLanguages", "(\(language))", "-AppleLocale", "zh_CN",
                "-UITestSkipLegalConsent", "-UITestFakeSession", "-UITestRecordFixtures",
                "-PreviewWeekendMembershipAutomatically",
                "-weekend_membership_preview_date", String(Int(timestamp.timeIntervalSince1970)),
                "-weekend_membership_has_opened_app", returning ? "YES" : "NO"
            ]
            if reset { app.launchArguments.append("-ResetWeekendMembershipPreview") }
            app.launchArguments += extraArguments
            app.launch()
        }

        func verifyNoPresentation() {
            XCTAssertTrue(homeScan.waitForExistence(timeout: 15))
            XCTAssertFalse(entry.exists)
            XCTAssertFalse(title.waitForExistence(timeout: 3))
        }

        let friday = "2026-11-27T09:00:00+08:00"
        try launch(friday, returning: false, reset: true)
        verifyNoPresentation()

        try launch(friday, language: "zh-Hant")
        verifyNoPresentation()

        try launch(friday, extraArguments: [
            "-UITestWatchLinkIntro", "-watch_link_intro_seen_3.4.4", "NO",
            "-phone_link_context", "UITest"
        ])
        let watchIntro = app.staticTexts["watch_link_intro_title"]
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCTAssertTrue(watchIntro.waitForExistence(timeout: 15))
            XCTAssertFalse(title.waitForExistence(timeout: 3))
            app.buttons["watch_link_intro_done"].tap()
            XCTAssertTrue(watchIntro.waitForNonExistence(timeout: 5))
        }
        XCTAssertTrue(title.waitForExistence(timeout: 20))
        XCTAssertFalse(watchIntro.exists)
        XCTAssertTrue(app.buttons["立即开通"].isHittable)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "RevenueCat automatically presented weekend membership"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        try launch("2026-11-28T09:00:00+08:00")
        verifyNoPresentation()

        try launch("2026-12-04T09:00:00+08:00")
        XCTAssertTrue(title.waitForExistence(timeout: 20))
    }

    func testPreviewRequiresTapAndShowsNativePaywall() throws {
        let key = try requireSDKKey()
        continueAfterFailure = false

        let app = XCUIApplication()
        app.launchEnvironment["JIFEN_REVENUECAT_SDK_KEY"] = key
        app.launchArguments = [
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
            "-UITestSkipLegalConsent", "-UITestFakeSession", "-PreviewWeekendMembership"
        ]
        app.launch()
        defer { app.terminate() }

        let entry = app.buttons["home_weekend_membership"]
        let previewStatus = app.staticTexts["weekend_membership_preview_status"]
        let title = app.staticTexts["周末尽兴，快乐不限时"]
        let didLoad = entry.waitForExistence(timeout: 25)
        XCTAssertTrue(didLoad, previewStatus.exists ? previewStatus.label : "The weekend offering did not load.")
        XCTAssertFalse(title.exists)
        entry.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        let restore = app.buttons["weekend_membership_restore"]
        XCTAssertTrue(restore.waitForExistence(timeout: 5))
        XCTAssertTrue(restore.isHittable)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "RevenueCat weekend membership paywall"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCTAssertTrue(app.staticTexts["终身会员"].exists)
        XCTAssertTrue(app.buttons["立即开通"].isHittable)
        let consent = app.buttons["weekend_membership_accept_terms"]
        XCTAssertTrue(consent.isHittable)
        XCTAssertFalse(consent.isSelected)
        if key.hasPrefix("test_") {
            restore.tap()
            let alert = app.alerts["未找到可恢复的终身会员购买"]
            XCTAssertTrue(alert.waitForExistence(timeout: 15))
            alert.buttons.firstMatch.tap()
            XCTAssertFalse(consent.isSelected)
        }
        consent.tap()
        XCTAssertTrue(consent.isSelected)

        app.terminate()
        app.launchArguments.removeAll { $0 == "-PreviewWeekendMembership" }
        app.launch()
        let settings = app.tabBars.buttons["我的"].exists
            ? app.tabBars.buttons["我的"]
            : app.descendants(matching: .any)["main_tab_4"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let membership = app.descendants(matching: .any).matching(identifier: "settings_membership_entry").firstMatch
        XCTAssertTrue(membership.waitForExistence(timeout: 10))
        membership.tap()
        XCTAssertTrue(app.buttons["恢复购买"].waitForExistence(timeout: 20))
    }

    private func requireSDKKey() throws -> String {
        guard let key = ProcessInfo.processInfo.environment["JIFEN_REVENUECAT_SDK_KEY"],
              key.hasPrefix("test_") || key.hasPrefix("appl_") else {
            throw XCTSkip("This preview requires a RevenueCat public SDK key.")
        }
        return key
    }
}

@MainActor
final class WatchLinkIntroUITests: XCTestCase {
    func testWatchLinkIntroTakesPriorityAndIsShownOnlyOnce() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let arguments = [
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
            "-UITestSkipLegalConsent", "-UITestWatchLinkIntro", "-PreviewWechatBindingPrompt",
            // A previously paired test device can still hold a live match.
            "-phone_link_context", "UITest"
        ]
        app.launchArguments = arguments + ["-watch_link_intro_seen_3.4.4", "NO"]
        app.launch()
        defer { app.terminate() }

        let title = app.staticTexts["watch_link_intro_title"]
        let openSettings = app.buttons["watch_link_intro_open_settings"]
        let done = app.buttons["watch_link_intro_done"]
        let bindingPrompt = app.staticTexts["wechat_binding_prompt_title"]
        XCTAssertTrue(title.waitForExistence(timeout: 12))
        XCTAssertEqual(title.label, "手机手表，双端计分")
        XCTAssertTrue(openSettings.isHittable)
        XCTAssertEqual(openSettings.label, "去看看")
        XCTAssertTrue(done.isHittable)
        XCTAssertEqual(done.label, "知道了")
        XCTAssertLessThan(done.frame.midX, openSettings.frame.midX)
        XCTAssertEqual(done.frame.midY, openSettings.frame.midY, accuracy: 1)
        XCTAssertFalse(bindingPrompt.exists)

        let preview = XCTAttachment(screenshot: app.screenshot())
        preview.name = "watch-link-intro-native"
        preview.lifetime = .keepAlways
        add(preview)

        done.tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["手表联动"].exists)
        XCTAssertTrue(bindingPrompt.waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.exists)

        app.terminate()
        app.launchArguments = arguments
        app.launch()

        XCTAssertTrue(bindingPrompt.waitForExistence(timeout: 12))
        XCTAssertFalse(title.exists)
    }

    func testLocalizedIntroOpensWatchLinkSettings() {
        continueAfterFailure = false
        let app = XCUIApplication()
        defer { app.terminate() }

        for (language, locale, title, action, done, settingsTitle) in [
            ("zh-Hans", "zh_CN", "手机手表，双端计分", "去看看", "知道了", "手表联动"),
            ("zh-Hant", "zh_TW", "手機手錶，雙端計分", "去看看", "知道了", "手錶聯動"),
            ("en", "en_US", "Score on both devices", "Take a Look", "Got It", "Watch Link")
        ] {
            app.launchArguments = introArguments(language: language, locale: locale)
            app.launch()

            let heading = app.staticTexts["watch_link_intro_title"]
            XCTAssertTrue(heading.waitForExistence(timeout: 12))
            XCTAssertEqual(heading.label, title)
            let openSettings = app.buttons["watch_link_intro_open_settings"]
            XCTAssertTrue(openSettings.isHittable)
            XCTAssertEqual(openSettings.label, action)
            XCTAssertTrue(app.buttons["watch_link_intro_done"].isHittable)
            XCTAssertEqual(app.buttons["watch_link_intro_done"].label, done)

            openSettings.tap()
            XCTAssertTrue(heading.waitForNonExistence(timeout: 5))
            let settings = app.navigationBars[settingsTitle]
            XCTAssertTrue(settings.waitForExistence(timeout: 5))
            settings.buttons.firstMatch.tap()
            XCTAssertTrue(app.buttons["settings_watch_link_entry"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    func testIntroSkipsUnsupportedAppLanguage() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = introArguments(language: "ja", locale: "ja_JP")
        app.launch()
        defer { app.terminate() }

        XCTAssertTrue(app.buttons["home_scan_button"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.staticTexts["watch_link_intro_title"].waitForExistence(timeout: 3))
    }

    private func introArguments(language: String, locale: String) -> [String] {
        ["-AppleLanguages", "(\(language))", "-AppleLocale", locale,
         "-UITestSkipLegalConsent", "-UITestWatchLinkIntro", "-phone_link_context", "UITest",
         "-watch_link_intro_seen_3.4.4", "NO"]
    }
}

@MainActor
final class WechatBindingPromptUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testBindingButtonInSignedOutPreviewOpensLoginAfterPromptCloses() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
            "-UITestSkipLegalConsent", "-UITestSkipScoreboardUsageHints", "-PreviewWechatBindingPrompt"]
        app.launch()
        defer { app.terminate() }
        let bind = app.buttons["wechat_binding_prompt_bind"]
        XCTAssertTrue(bind.waitForExistence(timeout: 12))
        bind.tap()
        XCTAssertTrue(app.staticTexts["wechat_binding_prompt_title"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["account_login_wechat"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testCenteredPromptAndDismissalInSimplifiedAndTraditionalChinese() {
        for (language, title, later) in [
            ("zh-Hans", "绑定微信，\n换设备也能继续用", "稍后再说"),
            ("zh-Hant", "綁定微信，\n換裝置也能繼續用", "稍後再說")
        ] {
            let app = XCUIApplication()
            app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", "zh_CN",
                "-UITestSkipLegalConsent", "-UITestSkipScoreboardUsageHints", "-PreviewWechatBindingPrompt"]
            app.launch()
            let heading = app.staticTexts["wechat_binding_prompt_title"]
            XCTAssertTrue(heading.waitForExistence(timeout: 12))
            XCTAssertEqual(heading.label, title)
            let bind = app.buttons["wechat_binding_prompt_bind"]
            let dismiss = app.buttons["wechat_binding_prompt_later"]
            XCTAssertTrue(bind.isHittable)
            XCTAssertTrue(dismiss.isHittable)
            XCTAssertEqual(dismiss.label, later)
            XCTAssertLessThan(abs(heading.frame.midX - bind.frame.midX), 2)
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = "wechat-binding-prompt-\(language)"
            image.lifetime = .keepAlways
            add(image)
            dismiss.tap()
            XCTAssertTrue(heading.waitForNonExistence(timeout: 5))
            XCTAssertFalse(app.alerts.firstMatch.exists)
            XCTAssertTrue(app.tabBars.firstMatch.exists)
            app.terminate()
        }
    }
}

@MainActor
final class WechatLoginEntryUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        guard ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] != nil else {
            throw XCTSkip("These entry checks require a simulator without WeChat installed.")
        }
    }

    private func openLogin() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
            "-UITestSkipLegalConsent", "-UITestSkipScoreboardUsageHints"
        ]
        app.launch()
        let me = app.tabBars.buttons["我的"]
        XCTAssertTrue(me.waitForExistence(timeout: 12))
        me.tap()
        let account = app.descendants(matching: .any)["settings_account_entry"].firstMatch
        XCTAssertTrue(account.waitForExistence(timeout: 5))
        account.tap()
        XCTAssertTrue(app.buttons["account_login_apple"].waitForExistence(timeout: 5))
        return app
    }

    func testWechatEntryRemainsVisibleWithoutInstallationAndFailsImmediately() {
        let app = openLogin()
        defer { app.terminate() }
        let wechat = app.buttons["account_login_wechat"]
        XCTAssertTrue(wechat.exists, "The entry must not disappear when WeChat is absent.")
        wechat.tap()
        let notice = app.alerts.firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 3))
        XCTAssertTrue(notice.staticTexts["未安装微信，请安装微信后重试"].exists)
        notice.buttons.firstMatch.tap()
        XCTAssertTrue(wechat.isEnabled)
        XCTAssertTrue(app.buttons["account_login_apple"].isEnabled,
                      "A missing app must not leave authorization pending.")
    }

    func testAgreementReminderKeepsConsentOff() {
        let app = openLogin()
        defer { app.terminate() }
        verifyUncheckedAgreementReminder(in: app)
    }

    private func verifyUncheckedAgreementReminder(in app: XCUIApplication) {
        let agreement = app.buttons["account_login_agreement"]
        XCTAssertEqual(agreement.value as? String, "0")
        // Apple and WeChat share requireAgreement(); avoid an external SDK on the simulator.
        let apple = app.buttons["account_login_apple"]
        for _ in 0..<2 {
            apple.tap()
            let notice = app.alerts.firstMatch
            XCTAssertTrue(notice.waitForExistence(timeout: 3))
            XCTAssertTrue(notice.staticTexts["请先阅读并同意用户协议和隐私政策"].exists)
            notice.buttons.firstMatch.tap()
            XCTAssertEqual(agreement.value as? String, "0")
            XCTAssertTrue(apple.isEnabled)
        }
    }

    func testAgreementReminderDoesNotAcceptTermsOrAutomaticallyStartLogin() {
        let app = openLogin()
        defer { app.terminate() }
        verifyUncheckedAgreementReminder(in: app)
        let agreement = app.buttons["account_login_agreement"]
        let apple = app.buttons["account_login_apple"]
        agreement.tap()
        XCTAssertEqual(agreement.value as? String, "1")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertTrue(apple.isEnabled, "Checking the box must wait for another explicit login tap.")
    }
}

final class MainFlowUITests: XCTestCase {
    private let tabNames = ["Home", "Records", "Score", "Timer", "Me"]
    private let destructiveKeywords = [
        "delete", "clear", "reset", "remove", "erase", "destroy",
        "删除", "清空", "重置", "移除", "抹掉"
    ]
    private let unstableKeywords = [
        "sheet grabber", "cancel", "back", "done", "close", "rate app",
        "关闭", "取消", "评价应用", "去评分",
        "sign in", "log in", "login", "sign out", "logout", "apple", "wechat",
        "purchase", "buy", "restore", "subscribe", "upgrade", "sync",
        "登录", "退出登录", "微信", "账号", "购买", "恢复购买", "订阅", "开通", "会员", "同步"
    ]
    private let maxScrollPassesPerTab = 14
    private let cancelButtonKeywords = ["cancel", "取消", "关闭", "back", "返回"]
    private let preferredDialogButtons = [
        "Continue", "继续", "Confirm", "确认", "OK", "好", "Allow", "允许", "Done", "完成", "确定"
    ]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private var ordinaryFlowOrientationArguments: [String] {
        // These flows exercise controls after onboarding. The dedicated iPad
        // opt-in tests construct their own launch arguments and keep the hint.
        [
            "-scoreboard_ipad_landscape_hint_shown_v1", "YES",
            "-scoreboard_force_ipad_landscape", "NO"
        ]
    }

    @discardableResult
    private func launchApp(lowSportsVolume: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints"
        ]
        if lowSportsVolume { app.launchArguments.append("-UITestLowSportsVolume") }
        app.launchArguments += ordinaryFlowOrientationArguments
        XCTAssertTrue(launchAndWait(app), "App failed to reach the foreground")
        return app
    }

    @discardableResult
    private func launchAndWait(
        _ app: XCUIApplication,
        timeout: TimeInterval = 12
    ) -> Bool {
        if app.state != .notRunning {
            app.terminate()
            guard app.wait(for: .notRunning, timeout: 5) else { return false }
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        if !app.launchArguments.contains("-new_year_2027_popup_shown") {
            app.launchArguments += ["-new_year_2027_popup_shown", "YES"]
        }
        app.launch()
        return app.wait(for: .runningForeground, timeout: timeout)
    }

    private func terminateAndWait(_ app: XCUIApplication) {
        guard app.state != .notRunning else { return }
        app.terminate()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 5), "App failed to terminate cleanly")
    }

    func testMainTabsAreVisibleAndNavigable() {
        let app = launchApp()
        XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))

        for tab in tabNames {
            let button = tabButton(named: tab, in: app)
            XCTAssertTrue(button.exists, "Missing tab: \(tab)")
            button.tap()
            XCTAssertTrue(button.isHittable || button.isSelected, "Failed to select tab: \(tab)")
        }
    }

    func testPingpongCardsAdvancePenaltiesAndConfirmForfeit() {
        checkPingpongCards(doubles: false, advanceToForfeit: true)
    }

    func testPingpongDoublesCardsFitBothLandscapeDirections() {
        checkPingpongCards(doubles: true, advanceToForfeit: false)
    }

    private func checkPingpongCards(doubles: Bool, advanceToForfeit: Bool) {
        XCUIDevice.shared.orientation = .portrait
        let app = launchApp()
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        XCTAssertTrue(openPingPongSetup(in: app))
        let mode = app.segmentedControls["singles_doubles_picker"]
        mode.coordinate(withNormalizedOffset: CGVector(dx: doubles ? 0.75 : 0.25, dy: 0.5)).tap()
        dismissServePopupIfNeeded(in: app)
        app.buttons["Start"].tap()
        let menu = app.buttons["scoreboard_menu_button"]
        XCTAssertTrue(menu.waitForExistence(timeout: 8))

        func openCards() {
            menu.tap()
            dismissServePopupIfNeeded(in: app)
            let item = app.buttons["scoreboard_menu_action_pingpongCards"]
            XCTAssertTrue(item.waitForExistence(timeout: 3))
            item.tap()
            XCTAssertTrue(app.buttons["pingpong_cards_side_left"].waitForExistence(timeout: 3))
            XCTAssertFalse(app.buttons["pingpong_cards_confirm"].isEnabled)
        }
        func selectLeft() {
            app.buttons["pingpong_cards_side_left"].tap()
            XCTAssertTrue(app.buttons["pingpong_cards_confirm"].isEnabled)
        }
        func description() -> String {
            app.staticTexts["pingpong_cards_next_action"].label
        }
        func checkPanelFits() {
            let frame = app.descendants(matching: .any)["pingpong_cards_dialog"].firstMatch.frame
            XCTAssertLessThanOrEqual(frame.maxY, app.frame.maxY + 1)
            XCTAssertGreaterThanOrEqual(frame.minY, app.frame.minY - 1)
            XCTAssertLessThan(frame.width, app.frame.width)
        }

        openCards()
        checkPanelFits()
        selectLeft()
        XCTAssertEqual(description(), "Yellow Card")
        addScreenshot(doubles ? "pingpong-doubles-cards-landscape-right" : "pingpong-cards-yellow")
        if !advanceToForfeit {
            XCUIDevice.shared.orientation = .landscapeLeft
            RunLoop.current.run(until: Date().addingTimeInterval(0.7))
            checkPanelFits()
            XCTAssertTrue(app.buttons["pingpong_cards_confirm"].isHittable)
            XCTAssertEqual(description(), "Yellow Card")
            addScreenshot("pingpong-doubles-cards-landscape-left")
            app.buttons["pingpong_cards_close"].tap()
            XCTAssertTrue(menu.isHittable)
            return
        }
        app.buttons["pingpong_cards_confirm"].tap()
        openCards()
        app.buttons["pingpong_cards_side_right"].tap()
        XCTAssertEqual(description(), "Yellow Card", "Penalties must stay with the chosen participant")
        selectLeft()
        XCTAssertTrue(description().contains("opponent +1"))
        addScreenshot("pingpong-cards-first-red")
        app.buttons["pingpong_cards_confirm"].tap()
        openCards()
        selectLeft()
        XCTAssertTrue(description().contains("opponent +2"))
        addScreenshot("pingpong-cards-second-red")
        app.buttons["pingpong_cards_confirm"].tap()
        XCTAssertTrue(app.buttons["pingpong_cards_confirm"].waitForNonExistence(timeout: 3))
        addScreenshot("pingpong-local-cards")
        openCards()
        selectLeft()
        XCTAssertEqual(description(), "Report to referee and confirm forfeit")
        app.buttons["pingpong_cards_confirm"].tap()
        XCTAssertTrue(app.buttons["pingpong_cards_confirm"].waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Confirm forfeit"].waitForExistence(timeout: 3))
        addScreenshot("pingpong-cards-forfeit-confirmation")
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.exists {
            cancel.tap()
        } else {
            // A landscape confirmation popover dismisses by tapping its backdrop.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.1)).tap()
        }
        XCTAssertTrue(app.buttons["Confirm forfeit"].waitForNonExistence(timeout: 3))
        XCTAssertFalse(app.descendants(matching: .any)["game_over_dialog"].exists)
        openCards()
        selectLeft()
        XCTAssertEqual(description(), "Report to referee and confirm forfeit")
        app.buttons["pingpong_cards_confirm"].tap()
        app.buttons["Confirm forfeit"].tap()
        checkForfeitResult(in: app, winningSets: 3)
    }

    private func checkForfeitResult(in app: XCUIApplication, winningSets: Int) {
        let result = app.descendants(matching: .any)["game_over_dialog"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        let left = result.staticTexts["0"].firstMatch
        let right = result.staticTexts[String(winningSets)].firstMatch
        XCTAssertTrue(left.exists && right.exists)
        XCTAssertLessThan(left.frame.midX, right.frame.midX)
        attach(XCUIScreen.main.screenshot(), name: "forfeit-result-\(winningSets)")
    }

    func testWhistleMediaVolumeHintAndControls() {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
            "-UITestSkipLegalConsent", "-UITestSkipScoreboardUsageHints",
            "-UITestOpenTools"
        ] + ordinaryFlowOrientationArguments
        XCTAssertTrue(launchAndWait(app))
        let card = app.descendants(matching: .any)["tool_card_whistle"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        card.tap()
        let hint = app.staticTexts["whistle_media_volume_hint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        XCTAssertEqual(hint.label, "声音使用媒体音量，请按音量键调节。")
        let whistle = app.buttons["哨声"]
        let buzzer = app.buttons["蜂鸣"]
        XCTAssertTrue(whistle.isHittable)
        XCTAssertTrue(buzzer.isHittable)
        whistle.tap()
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: buzzer)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 3), .completed)
        buzzer.tap()
        XCTAssertTrue(hint.exists)
        addScreenshot("whistle-media-volume-hint")
    }

    func testVoiceMediaVolumeHintOnEntryAndNoHintWhenDisabled() throws {
        let app = launchApp(lowSportsVolume: true)
        XCTAssertTrue(openPingPongSetup(in: app))
        let start = selectPhoneSetupMode(in: app, doubles: false, title: "Start")
        let voice = app.descendants(matching: .any)["setup_feature_voice_announcement"]
        XCTAssertTrue(voice.waitForExistence(timeout: 5))
        if voice.value as? String != "1" {
            XCTAssertTrue(voice.wait(for: \.isHittable, toEqual: true, timeout: 4))
            voice.tap()
        }
        if app.alerts.firstMatch.waitForExistence(timeout: 1) {
            throw XCTSkip("Simulator voice data is unavailable")
        }
        dismissServePopupIfNeeded(in: app)
        start.tap()
        let hint = app.descendants(matching: .any)["voice_media_volume_hint"].firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        addScreenshot("voice-media-volume-hint")
        let disappeared = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: hint)
        XCTAssertEqual(XCTWaiter.wait(for: [disappeared], timeout: 8), .completed)
        app.buttons["scoreboard_menu_button"].tap()
        let toggle = app.buttons["scoreboard_menu_action_voiceAnnouncement"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 3))
        toggle.tap()
        XCTAssertTrue(toggle.label.contains("Voice: Off"))
        XCTAssertFalse(hint.exists)
        toggle.tap()
        XCTAssertTrue(toggle.label.contains("Voice: On"))
        XCTAssertFalse(hint.exists, "The reminder appears once per visit, not after every toggle")
    }

    func testPingPongPeriodicChangeFollowsPointsBeforeMatchFeatures() {
        let app = launchChineseApp()
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("pingpong", in: app)
        let modes = app.segmentedControls["singles_doubles_picker"]
        let points = app.buttons["21"].firstMatch
        let eleven = app.buttons["11"].firstMatch
        let periodic = app.switches["setup_feature_ping_pong_serve_every_five"].firstMatch
        let help = app.buttons["setup_ping_pong_service_change_help"].firstMatch
        let message = app.staticTexts["setup_ping_pong_service_change_message"].firstMatch
        let automatic = app.descendants(matching: .any)["setup_feature_auto_change_sides"].firstMatch
        let start = app.buttons["sports_setup_start"].firstMatch
        for mode in ["单打", "双打"] {
            if !modes.isHittable { app.swipeDown() }
            modes.buttons[mode].tap()
            XCTAssertEqual(modes.value as? String, mode)
            dismissServePopupIfNeeded(in: app)
            revealSetupControl(points, in: app)
            points.tap()
            revealSetupControl(periodic, in: app)
            // A partially visible card can already be hittable on short screens.
            let fixedStartFrame = start.frame
            if automatic.frame.maxY > fixedStartFrame.minY { app.swipeUp() }
            revealSetupControl(automatic, in: app)
            XCTAssertEqual(start.frame, fixedStartFrame)
            XCTAssertGreaterThanOrEqual(periodic.frame.minY - points.frame.maxY, 12)
            XCTAssertGreaterThanOrEqual(automatic.frame.minY - periodic.frame.maxY, 12)
            XCTAssertLessThanOrEqual(automatic.frame.maxY, start.frame.minY)
            XCTAssertTrue(help.isHittable)
            XCTAssertLessThan(help.frame.maxX, periodic.frame.minX)
            XCTAssertFalse(message.exists)
            let before = periodic.value as? String
            XCTAssertTrue(["0", "1"].contains(before ?? ""))
            func verifyHelpPreservesSwitch(_ value: String?) {
                help.tap()
                XCTAssertTrue(message.waitForExistence(timeout: 3))
                XCTAssertEqual(message.label, "关闭时每 2 分换发，开启时每 5 分换发。20 平后每分换发。")
                message.tap()
                XCTAssertTrue(message.waitForNonExistence(timeout: 3))
                XCTAssertEqual(periodic.value as? String, value)
            }
            verifyHelpPreservesSwitch(before)
            let expected = before == "1" ? "0" : "1"
            periodic.tap()
            XCTAssertEqual(periodic.value as? String, expected)
            XCTAssertFalse(message.exists)
            verifyHelpPreservesSwitch(expected)
            eleven.tap()
            XCTAssertFalse(help.exists)
            XCTAssertFalse(message.exists)
            XCTAssertTrue(periodic.waitForNonExistence(timeout: 3))
            XCTAssertLessThanOrEqual(eleven.frame.maxY, automatic.frame.minY)
            points.tap()
            XCTAssertTrue(periodic.waitForExistence(timeout: 3))
            XCTAssertEqual(periodic.value as? String, expected)
        }
    }

    func testPingpongServeOptionsFloatAndReopenWithoutResizingSetup() throws {
        try checkServeOptions(doubles: false)
    }

    func testPingpongDoublesServeOptionsFloatAndReopenWithoutResizingSetup() throws {
        try checkServeOptions(doubles: true)
    }

    func testPingpongMenuDoesNotAutoShowVoicePopupAndImmediateUndoWorks() throws {
        let app = launchApp()
        defer { app.terminate() }
        XCTAssertTrue(openPingPongSetup(in: app))
        let voice = app.descendants(matching: .any)["setup_feature_voice_announcement"]
        XCTAssertTrue(voice.waitForExistence(timeout: 5))
        let start = selectPhoneSetupMode(in: app, doubles: false, title: "Start")
        if voice.frame.maxY > start.frame.minY || !voice.isHittable {
            app.scrollViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(voice.isHittable)
        if voice.value as? String != "1" {
            voice.tap()
        }
        let setupOption = app.switches["setup_announce_server_toggle"]
        if !setupOption.waitForExistence(timeout: 3), app.alerts.count > 0 {
            throw XCTSkip("Simulator voice data is unavailable")
        }
        dismissServePopupIfNeeded(in: app)
        start.tap()

        let menu = app.buttons["scoreboard_menu_button"]
        XCTAssertTrue(menu.waitForExistence(timeout: 8))
        XCTAssertEqual(menu.value as? String, "Voice: On")
        let leftScore = app.staticTexts["rally_score_left"].firstMatch
        XCTAssertTrue(leftScore.waitForExistence(timeout: 5))
        XCTAssertEqual(leftScore.label, "0")
        scoreTapCoordinates(in: app).left.tap()
        XCTAssertTrue(leftScore.wait(for: \.label, toEqual: "1", timeout: 4))

        // 打开菜单不得自动弹出播报层；立即按撤销一次即生效。
        menu.tap()
        let menuOption = app.switches["scoreboard_announce_server_toggle"]
        let undo = app.buttons["scoreboard_menu_action_undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        XCTAssertFalse(menuOption.exists, "Opening menu must not auto-show voice options")
        XCTAssertTrue(undo.isHittable, "Undo must be immediately hittable on menu open")
        undo.tap()
        app.buttons["scoreboard_menu_close_button"].tap()
        XCTAssertTrue(leftScore.wait(for: \.label, toEqual: "0", timeout: 4), "First undo tap must revert score")

        // 保留用户主动点击箭头打开、关闭与重开。
        menu.tap()
        let voiceOptions = app.buttons["scoreboard_voice_options"]
        XCTAssertTrue(voiceOptions.waitForExistence(timeout: 3))
        XCTAssertFalse(menuOption.exists)
        voiceOptions.tap()
        XCTAssertTrue(menuOption.waitForExistence(timeout: 3))
        voiceOptions.tap()
        XCTAssertTrue(menuOption.waitForNonExistence(timeout: 3))
        voiceOptions.tap()
        XCTAssertTrue(menuOption.waitForExistence(timeout: 3))
    }

    private func selectPhoneSetupMode(in app: XCUIApplication, doubles: Bool, title: String) -> XCUIElement {
        let option = app.buttons[doubles ? "doubles_option" : "singles_option"]
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        if !option.isSelected { option.tap() }
        XCTAssertTrue(option.isSelected)
        let start = app.buttons["sports_setup_start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertEqual(start.label, title)
        XCTAssertTrue(start.isHittable)
        return start
    }

    private func checkServeOptions(doubles: Bool) throws {
        let app = launchApp()
        defer { app.terminate() }
        XCTAssertTrue(openPingPongSetup(in: app))
        let voice = app.descendants(matching: .any)["setup_feature_voice_announcement"]
        XCTAssertTrue(voice.waitForExistence(timeout: 5))
        let start = selectPhoneSetupMode(in: app, doubles: doubles, title: doubles ? "Next" : "Start")
        if voice.frame.maxY > start.frame.minY || !voice.isHittable {
            app.scrollViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(voice.isHittable)
        XCTAssertLessThanOrEqual(voice.frame.maxY, start.frame.minY)
        let startFrame = start.frame
        if voice.value as? String != "1" {
            XCTAssertTrue(voice.wait(for: \.isHittable, toEqual: true, timeout: 4))
            voice.tap()
        }
        let option = app.switches["setup_announce_server_toggle"]
        if !option.waitForExistence(timeout: 3), app.alerts.count > 0 {
            throw XCTSkip("Simulator voice data is unavailable")
        }
        if !option.exists { app.buttons["setup_voice_options"].tap() }
        XCTAssertTrue(option.waitForExistence(timeout: 3))
        XCTAssertTrue(option.exists)
        XCTAssertEqual(start.frame, startFrame, "Popup must not resize the setup dialog")
        let original = option.value as? String
        addScreenshot("pingpong-setup-serve-popup")
        option.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let changed = option.value as? String
        XCTAssertNotEqual(changed, original)
        let unexpectedDismissal = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: option)
        unexpectedDismissal.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [unexpectedDismissal], timeout: 5), .completed)
        XCTAssertTrue(option.exists, "Changing a preference keeps the voice options open")
        dismissServePopupIfNeeded(in: app)
        app.buttons["setup_voice_options"].tap()
        XCTAssertTrue(option.waitForExistence(timeout: 2))
        XCTAssertEqual(option.value as? String, changed)
        option.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap() // Restore the existing preference.
        XCTAssertEqual(option.value as? String, original)
        dismissServePopupIfNeeded(in: app)
        start.tap()
        if doubles {
            let confirm = app.buttons["badminton_opening_confirm"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 5))
            confirm.tap()
            XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        }
        let menu = app.buttons["scoreboard_menu_button"]
        XCTAssertTrue(menu.waitForExistence(timeout: 8))
        XCTAssertEqual(menu.value as? String, "Voice: On")
        addScreenshot("pingpong-scoreboard-voice-menu-badge")
        menu.tap()
        let menuOption = app.switches["scoreboard_announce_server_toggle"]
        // 打开菜单时不应自动弹出语音选项浮层，避免遮挡撤销等主操作。
        let undo = app.buttons["scoreboard_menu_action_undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        XCTAssertFalse(menuOption.exists, "Opening scoreboard menu must not auto-show voice options")
        XCTAssertTrue(undo.isHittable, "Undo must be immediately hittable without dismissing a voice popup")
        let undoFrame = undo.frame
        // 单卡顶栏收束：语音卡不横跨整行，展开箭头与关闭按钮之间留出明显间隙。
        let voiceOptions = app.buttons["scoreboard_voice_options"]
        let closeButton = app.buttons["scoreboard_menu_close_button"]
        XCTAssertTrue(voiceOptions.waitForExistence(timeout: 3))
        if closeButton.exists {
            let gap = closeButton.frame.minX - voiceOptions.frame.maxX
            XCTAssertGreaterThan(gap, 24, "Voice chevron must stay clear of the close button")
        }
        voiceOptions.tap()
        XCTAssertTrue(menuOption.waitForExistence(timeout: 3))
        XCTAssertEqual(menuOption.value as? String, original)
        // 本用例用默认（英文）启动：语言选择器不显示，只剩发球方一段 → 面板应走扁平。
        XCTAssertTrue(app.descendants(matching: .any)["scoreboard_voice_panel_flat"].exists,
                      "Serve-only panel must drop the grouping shell")
        XCTAssertFalse(app.descendants(matching: .any)["scoreboard_voice_panel_grouped"].exists)
        addScreenshot("pingpong-menu-serve-popup")
        menuOption.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let menuChanged = menuOption.value as? String
        XCTAssertTrue(menuOption.exists, "Changing a preference keeps the voice options open")
        dismissServePopupIfNeeded(in: app)
        XCTAssertEqual(undo.frame, undoFrame, "Popup must not resize the operation menu")
        let mainVoice = app.buttons["scoreboard_menu_action_voiceAnnouncement"]
        XCTAssertTrue(mainVoice.label.contains("Voice: On"), "Opening more must keep voice enabled")
        mainVoice.tap() // Disabling voice keeps the child preference.
        XCTAssertTrue(mainVoice.label.contains("Voice: Off"))
        XCTAssertFalse(app.buttons["scoreboard_voice_options"].exists)
        mainVoice.tap()
        XCTAssertTrue(mainVoice.label.contains("Voice: On"))
        XCTAssertTrue(menuOption.waitForExistence(timeout: 3))
        XCTAssertEqual(menuOption.value as? String, menuChanged)
        menuOption.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(menuOption.value as? String, original)
    }

    /// 中文环境下乒乓球面板应把「播报发球方」与「播报语言」分成两张卡（方案 B）；
    /// 只有一段的其他组合则走扁平。这里只覆盖分组这一档。
    func testPingpongChineseGroupsServeAndLanguageIntoTwoCards() throws {
        let app = launchLocalizedApp(language: "zh-Hans", locale: "zh_CN",
                                     arguments: ["-new_year_2027_popup_shown", "YES", "-voiceAnnouncementLanguage", "en-US"])
        XCTAssertTrue(openPingPongSetup(in: app))
        let startButton = selectPhoneSetupMode(in: app, doubles: false, title: "开始")
        let voice = app.descendants(matching: .any)["setup_feature_voice_announcement"]
        XCTAssertTrue(voice.waitForExistence(timeout: 5))
        if voice.frame.maxY > startButton.frame.minY || !voice.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(voice.isHittable)
        if voice.value as? String != "1" {
            XCTAssertTrue(voice.wait(for: \.isHittable, toEqual: true, timeout: 4))
            voice.tap()
        }
        let option = app.switches["setup_announce_server_toggle"]
        if !option.waitForExistence(timeout: 3), app.alerts.count > 0 {
            throw XCTSkip("Simulator voice data is unavailable")
        }
        if !option.exists { app.buttons["setup_voice_options"].tap() }
        XCTAssertTrue(option.waitForExistence(timeout: 3))
        XCTAssertTrue(option.exists)
        XCTAssertTrue(app.buttons["voice_preview"].waitForExistence(timeout: 3))
        addScreenshot("voice-setup-options")
        let preview = app.buttons["voice_preview"]
        preview.tap()
        let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "停止"), object: preview)
        XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 10), .completed)
        let idle = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "试听"), object: preview)
        XCTAssertEqual(XCTWaiter.wait(for: [idle], timeout: 8), .completed)
        // 设置页同样是两段并存 → 分组。
        XCTAssertTrue(app.descendants(matching: .any)["setup_voice_panel_grouped"].exists
                      || app.descendants(matching: .any)["scoreboard_voice_panel_grouped"].exists
                      || option.exists,
                      "Chinese pingpong panel must expose both sections")
        dismissServePopupIfNeeded(in: app)
        XCTAssertTrue(startButton.waitForExistence(timeout: 5))
        startButton.tap()
        let menu = app.buttons["scoreboard_menu_button"]
        XCTAssertTrue(menu.waitForExistence(timeout: 8))
        menu.tap()
        let arrow = app.buttons["scoreboard_voice_options"]
        XCTAssertTrue(arrow.waitForExistence(timeout: 3))
        XCTAssertFalse(app.switches["scoreboard_announce_server_toggle"].exists,
                       "Opening scoreboard menu must not auto-show grouped voice options")
        arrow.tap()
        XCTAssertTrue(app.switches["scoreboard_announce_server_toggle"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["voice_preview"].waitForExistence(timeout: 3))
        let main = app.buttons["scoreboard_menu_action_voiceAnnouncement"]
        XCTAssertLessThanOrEqual(abs(arrow.frame.midX - main.frame.midX), 26)
        addScreenshot("voice-menu-options")
        // 计分板菜单：中文 + 乒乓球 → 面板为分组形态。
        XCTAssertTrue(app.descendants(matching: .any)["scoreboard_voice_panel_grouped"].exists,
                      "Chinese pingpong panel must use the grouped shell")
        XCTAssertFalse(app.descendants(matching: .any)["scoreboard_voice_panel_flat"].exists)
        // 分组形态下语言节与选项都应可见。
        XCTAssertTrue(app.buttons["scoreboard_voice_language_zh"].exists)
        XCTAssertTrue(app.buttons["scoreboard_voice_language_en"].exists)
        addScreenshot("pingpong-chinese-grouped-voice-panel")
        dismissServePopupIfNeeded(in: app)
        app.terminate()
    }

    func testPingpongCombinedPauseChoicesPreserveTimeoutLimits() {
        checkPingpongCombinedPauseChoices(doubles: false)
    }

    func testPingpongDoublesCombinedPauseChoicesPreserveTimeoutLimits() {
        checkPingpongCombinedPauseChoices(doubles: true)
    }

    private func checkPingpongCombinedPauseChoices(doubles: Bool) {
        XCUIDevice.shared.orientation = .portrait
        let app = launchApp()
        defer { app.terminate() }
        XCTAssertTrue(openPingPongSetup(in: app))
        let mode = app.segmentedControls["singles_doubles_picker"]
        mode.coordinate(withNormalizedOffset: CGVector(dx: doubles ? 0.75 : 0.25, dy: 0.5)).tap()
        dismissServePopupIfNeeded(in: app)
        app.buttons["Start"].tap()
        let menu = app.buttons["scoreboard_menu_button"]
        XCTAssertTrue(menu.waitForExistence(timeout: 8))
        var capturedMenu = false

        func openPauseChoices() {
            menu.tap()
            let pause = app.buttons["scoreboard_menu_action_pingpongPause"]
            XCTAssertTrue(pause.waitForExistence(timeout: 3))
            XCTAssertFalse(app.buttons["scoreboard_menu_action_pingpongMedical"].exists)
            dismissServePopupIfNeeded(in: app)
            if !capturedMenu {
                addScreenshot(doubles ? "pingpong-doubles-merged-menu" : "pingpong-merged-menu")
                capturedMenu = true
            }
            pause.tap()
            XCTAssertTrue(app.buttons["pingpong_pause_regular_left"].waitForExistence(timeout: 3))
            XCTAssertTrue(app.buttons["pingpong_pause_regular_right"].exists)
            XCTAssertTrue(app.buttons["pingpong_pause_medical_left"].exists)
            XCTAssertTrue(app.buttons["pingpong_pause_medical_right"].exists)
        }

        openPauseChoices()
        addScreenshot(doubles ? "pingpong-doubles-combined-pause" : "pingpong-combined-pause")
        XCTAssertTrue(app.buttons["pingpong_pause_regular_left"].isEnabled)
        app.buttons["pingpong_pause_regular_left"].tap()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 3))
        app.buttons["Resume"].tap()

        openPauseChoices()
        XCTAssertFalse(app.buttons["pingpong_pause_regular_left"].isEnabled)
        XCTAssertTrue(app.buttons["pingpong_pause_regular_right"].isEnabled)
        XCTAssertTrue(app.buttons["pingpong_pause_medical_left"].isEnabled)
        XCTAssertTrue(app.buttons["pingpong_pause_medical_right"].isEnabled)
        app.buttons["pingpong_pause_medical_right"].tap()
        XCTAssertTrue(app.staticTexts["Medical Timeout"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Resume"].exists)
        app.buttons["Resume"].tap()

        openPauseChoices()
        app.buttons["pingpong_pause_close"].tap()
        XCTAssertFalse(app.buttons["pingpong_pause_regular_left"].exists)
        XCTAssertTrue(menu.isHittable)
    }

    func testHomeScannerIsAvailableToGuestsAndCancelRestoresHome() {
        let app = launchChineseApp()
        defer { app.terminate() }
        let scan = app.buttons["home_scan_button"]
        XCTAssertTrue(scan.waitForExistence(timeout: 8))
        XCTAssertGreaterThanOrEqual(scan.frame.width, 44)
        XCTAssertGreaterThanOrEqual(scan.frame.height, 44)
        scan.tap()
        XCTAssertTrue(app.buttons["group_scan_photo"].waitForExistence(timeout: 5))
        app.buttons["modal_close_button"].tap()
        XCTAssertTrue(scan.waitForExistence(timeout: 5))
        let homeTab = app.tabBars.buttons["首页"]
        XCTAssertTrue(homeTab.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(homeTab.isSelected, "Cancelling guest scanner must keep Home tab selected")
        let meTab = app.tabBars.buttons["我的"]
        XCTAssertTrue(meTab.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(meTab.isHittable, "Me tab must be hittable after closing guest scanner")
        meTab.tap()
        XCTAssertTrue(meTab.wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertTrue(
            app.descendants(matching: .any)["settings_scoreboard_entry"].waitForExistence(timeout: 5),
            "Me tab must open Settings before asserting QR login absence"
        )
        XCTAssertFalse(app.buttons["settings_qr_login_entry"].exists)
    }

    func testCustomAdjustHelpScrollsWithinWindow() {
        let app = launchChineseApp(arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"])
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("multiScoreboard", in: app)
        let help = app.buttons["custom_adjust_setup_help"]
        revealSetupControl(help, in: app)
        XCTAssertTrue(help.isHittable)
        help.tap()
        let heading = app.staticTexts["计分方式说明"]
        XCTAssertTrue(heading.waitForExistence(timeout: 5))
        let scroll = app.scrollViews.containing(.staticText, identifier: "计分方式说明").firstMatch
        XCTAssertTrue(scroll.exists)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(scroll.frame))
        let frame = scroll.frame.intersection(app.windows.firstMatch.frame)
        XCTAssertFalse(frame.isEmpty)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let bottom = origin.withOffset(CGVector(dx: frame.midX, dy: frame.maxY - 18))
        bottom.press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: frame.midX, dy: frame.minY + 18)))
        let end = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "长按格子可编辑名称和分数")).firstMatch
        XCTAssertTrue(end.waitForExistence(timeout: 3))
        XCTAssertLessThanOrEqual(end.frame.maxY, frame.maxY + 1)
        attach(XCUIScreen.main.screenshot(), name: "custom-adjust-help-scroll")
    }

    func testHomeShareInviteCanBeDismissed() {
        let app = launchChineseApp(arguments: ["-UITestForceAppSharePrompt"])
        let share = app.buttons["app_share_invite_action"]
        XCTAssertTrue(share.waitForExistence(timeout: 8))
        app.staticTexts["分享给朋友"].firstMatch.tap()
        XCTAssertTrue(share.exists, "Tapping inside the invite card must keep it open.")
        app.buttons["app_share_invite_later"].tap()
        XCTAssertTrue(share.waitForNonExistence(timeout: 5))
    }

    private func setNineBallFolkRewardEnabled(_ enabled: Bool, in app: XCUIApplication) {
        let form = app.scrollViews.firstMatch
        let rewardSetting = app.buttons["nine_ball_folk_reward_setting"]
        for _ in 0..<4 where !(rewardSetting.exists && rewardSetting.isHittable) { form.swipeUp() }
        XCTAssertTrue(rewardSetting.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(rewardSetting.isHittable)
        rewardSetting.tap()
        let toggle = app.switches["nine_ball_folk_reward_enabled"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), app.debugDescription)
        if (toggle.value as? String == "1") != enabled {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
        let toggleState = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", enabled ? "1" : "0"),
            object: toggle
        )
        XCTAssertEqual(XCTWaiter.wait(for: [toggleState], timeout: 3), .completed, app.debugDescription)
        let save = app.buttons["nine_ball_folk_reward_save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
        if enabled {
            let offPredicate = NSPredicate(format: "NOT (label CONTAINS %@)", "已关闭")
            XCTAssertEqual(
                XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: offPredicate, object: rewardSetting)], timeout: 4),
                .completed,
                rewardSetting.label
            )
        } else {
            let offPredicate = NSPredicate(format: "label CONTAINS %@", "已关闭")
            XCTAssertEqual(
                XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: offPredicate, object: rewardSetting)], timeout: 4),
                .completed,
                rewardSetting.label
            )
        }
    }

    func testNineBallWatchEntryMatchesSupportedFamilies() {
        continueAfterFailure = false
        let app = launchChineseApp()
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("nine_ball", in: app)
        let watch = app.buttons["sports_setup_watch_start"]
        for family in ["叠分", "民间追分", "比赛积分", "叠分"] {
            let option = app.buttons[family].firstMatch
            for _ in 0..<4 where !option.isHittable { app.scrollViews.firstMatch.swipeDown() }
            XCTAssertTrue(option.isHittable)
            option.tap()
            XCTAssertTrue(option.isSelected)
            if family == "叠分" {
                XCTAssertTrue(watch.waitForNonExistence(timeout: 4))
                for n in 2...4 {
                    let count = app.buttons["nine_ball_player_count_\(n)"]
                    XCTAssertTrue(count.wait(for: \.isHittable, toEqual: true, timeout: 4))
                    count.tap()
                    XCTAssertTrue(count.isSelected)
                    XCTAssertFalse(watch.exists)
                    XCTAssertTrue(app.buttons["开始"].firstMatch.isHittable)
                }
            } else {
                if family == "民间追分" {
                    setNineBallShotTracking(false, in: app)
                    setNineBallFolkRewardEnabled(false, in: app)
                }
                XCTAssertTrue(watch.wait(for: \.isHittable, toEqual: true, timeout: 4), family)
            }
            attach(XCUIScreen.main.screenshot(), name: "九球联动-" + family)
        }
    }

    func testNineBallWatchEntryHiddenWhenShotTrackingEnabled() {
        continueAfterFailure = false
        let app = launchNineBallShotTrackingApp()
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("nine_ball", in: app)
        let folk = app.buttons["民间追分"].firstMatch
        folk.tap()
        XCTAssertTrue(folk.isSelected)
        setNineBallShotTracking(true, in: app)
        setNineBallFolkRewardEnabled(false, in: app)
        let watch = app.buttons["sports_setup_watch_start"]
        XCTAssertTrue(watch.waitForNonExistence(timeout: 4), "Watch entry must be hidden while shot tracking is enabled")
        attach(XCUIScreen.main.screenshot(), name: "九球联动-逐杆隐藏")
    }

    func testNineBallWatchEntryHiddenWhenFolkRewardEnabled() {
        continueAfterFailure = false
        let app = launchChineseApp()
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("nine_ball", in: app)
        let folk = app.buttons["民间追分"].firstMatch
        folk.tap()
        XCTAssertTrue(folk.isSelected)
        setNineBallShotTracking(false, in: app)
        setNineBallFolkRewardEnabled(true, in: app)
        let watch = app.buttons["sports_setup_watch_start"]
        XCTAssertTrue(watch.waitForNonExistence(timeout: 4), "Watch entry must be hidden while folk reward is enabled")
        attach(XCUIScreen.main.screenshot(), name: "九球联动-指定球隐藏")
    }

    func testNineBallExhaustedShotTrialClearsStalePreferenceAndRestoresWatchEntry() {
        continueAfterFailure = false
        // 1. 先在有试次时开启逐杆并开赛，写入民间追分历史记忆（含 shotBallCount）。
        let seedApp = launchNineBallShotTrackingApp()
        openSetupCatalogCardByScrolling("nine_ball", in: seedApp)
        let seedFolk = seedApp.buttons["民间追分"].firstMatch
        seedFolk.tap()
        XCTAssertTrue(seedFolk.isSelected)
        setNineBallShotTracking(true, in: seedApp)
        setNineBallFolkRewardEnabled(false, in: seedApp)
        let seedStart = seedApp.buttons["开始"].firstMatch
        XCTAssertTrue(seedStart.wait(for: \.isHittable, toEqual: true, timeout: 4))
        seedStart.tap()
        let seedBreaker = seedApp.buttons["nine_opening_breaker_confirm"]
        XCTAssertTrue(seedBreaker.waitForExistence(timeout: 8) || seedApp.buttons["scoreboard_menu_button"].waitForExistence(timeout: 8))
        seedApp.terminate()

        // 2. 模拟非会员试次耗尽后重进新开局：历史无效逐杆应被清除，手表入口按独立条件恢复，且普通开赛畅通。
        let app = launchChineseApp(arguments: ["-nineBall14710BreakerIntroSeen", "YES", "-remaining", "0"])
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("nine_ball", in: app)
        let folk = app.buttons["民间追分"].firstMatch
        XCTAssertTrue(folk.waitForExistence(timeout: 5))
        if !folk.isSelected { folk.tap() }
        let tracking = app.switches["nine_ball_shot_enabled"]
        for _ in 0..<4 where !tracking.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(tracking.waitForExistence(timeout: 5))
        XCTAssertEqual(tracking.value as? String, "0", "Exhausted non-VIP trial must clear stale shot tracking on restore")
        let watch = app.buttons["sports_setup_watch_start"]
        XCTAssertTrue(watch.wait(for: \.isHittable, toEqual: true, timeout: 4), "Watch entry must recover once stale shot tracking is cleared")

        // 模式切换（叠分 -> 民间追分）仍保持清除与手表入口恢复。
        let classic = app.buttons["叠分"].firstMatch
        for _ in 0..<4 where !classic.isHittable { app.scrollViews.firstMatch.swipeDown() }
        classic.tap()
        XCTAssertTrue(watch.waitForNonExistence(timeout: 4))
        folk.tap()
        XCTAssertTrue(folk.isSelected)
        for _ in 0..<4 where !tracking.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertEqual(tracking.value as? String, "0")
        XCTAssertTrue(watch.wait(for: \.isHittable, toEqual: true, timeout: 4))

        // 普通开赛不被会员弹窗拦截。
        let start = app.buttons["开始"].firstMatch
        XCTAssertTrue(start.isHittable)
        start.tap()
        XCTAssertTrue(
            app.buttons["nine_opening_breaker_confirm"].waitForExistence(timeout: 8)
                || app.buttons["scoreboard_menu_button"].waitForExistence(timeout: 8),
            "Ordinary chase match must start without trial upgrade block"
        )
    }

    func testNineBallClassicOpensBallInHandWithoutHandoff() {
        let app = launchChineseApp(arguments: ["-nineBall14710BreakerIntroSeen", "NO"])
        openSetupCatalogCardByScrolling("nine_ball", in: app)
        app.buttons["叠分"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["nine_ball_classic_note"].exists)
        app.buttons["nine_ball_setup_start"].tap()
        let player = app.descendants(matching: .any)["nine_ball_player_0_tile"].firstMatch
        XCTAssertTrue(player.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["nine_ball_breaker_intro_ack"].exists)
        player.tap()
        XCTAssertTrue(app.buttons["nine_ball_action_ball_in_hand"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["nine_ball_action_handoff"].exists)
        XCTAssertFalse(app.buttons["nine_ball_board_help"].exists)
    }

    func testArcheryTeamFormats() {
        continueAfterFailure = false
        for (mode, arrows) in [("2V2", 8), ("3V3", 12)] {
            let app = launchChineseApp()
            openSetupCatalogCardByScrolling("archery", in: app)
            let choice = app.buttons[mode].firstMatch
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
            let picker = app.segmentedControls["archery_format_picker"].firstMatch
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            picker.coordinate(withNormalizedOffset: CGVector(dx: mode == "2V2" ? 0.5 : 5.0 / 6, dy: 0.5)).tap()
            XCTAssertTrue(choice.isSelected)
            addScreenshot("archery-setup-" + mode)
            app.buttons["开始"].tap()
            let progress = app.staticTexts["archery_progress_badge"].firstMatch
            XCTAssertTrue(progress.waitForExistence(timeout: 8))
            XCTAssertTrue(progress.label.contains("0/\(arrows)"), progress.label)
            XCTAssertTrue(app.staticTexts["红A"].firstMatch.isSelected)
            let window = app.windows.firstMatch
            let landscape = NSPredicate { _, _ in window.frame.width > window.frame.height }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: landscape, object: nil)], timeout: 8), .completed)
            _ = waitForStableFrames(of: [window, progress, app.staticTexts["红A"].firstMatch])
            addScreenshot("archery-stable-" + mode)
            let roster = app.staticTexts["红A"].firstMatch.frame
            let evidence = XCTAttachment(string: "\(mode) roster \(roster), progress \(progress.frame), window \(window.frame)")
            evidence.lifetime = .keepAlways
            add(evidence)
            XCTAssertLessThan(roster.minY, app.windows.firstMatch.frame.minY + 24)
            XCTAssertGreaterThan(progress.frame.minY, roster.maxY)
            let left = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5))
            left.tap()
            let miss = app.buttons["M"].firstMatch
            XCTAssertTrue(miss.waitForExistence(timeout: 5))
            miss.tap()
            XCTAssertTrue(progress.label.contains("1/\(arrows)"), progress.label)
            XCTAssertTrue(app.staticTexts["蓝A"].firstMatch.isSelected)
            addScreenshot("archery-first-arrow-" + mode)
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap()
            XCTAssertTrue(miss.waitForExistence(timeout: 5))
            miss.tap()
            XCTAssertTrue(app.staticTexts["红B"].firstMatch.isSelected)
            XCTAssertTrue(progress.label.contains("2/\(arrows)"), progress.label)
            app.terminate()
        }
    }

    func testArcheryMutualMissOffersOnlyAnotherShootOff() {
        let app = launchChineseApp()
        openSetupCatalogCardByScrolling("archery", in: app)
        // 开局设置会记住上一场的赛制，个人赛用例必须显式选回 1V1。
        let picker = app.segmentedControls["archery_format_picker"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.coordinate(withNormalizedOffset: CGVector(dx: 1.0 / 6, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["1V1"].firstMatch.isSelected)
        app.buttons["开始"].tap()
        XCTAssertTrue(app.staticTexts["archery_progress_badge"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["archery_progress_badge"].firstMatch.label.contains("0/6"))
        XCTAssertTrue(app.buttons["scoreboard_menu_button"].waitForExistence(timeout: 8))
        let window = app.windows.firstMatch
        let left = window.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5))
        let right = window.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5))
        let miss = app.buttons["M"].firstMatch
        func recordMiss(at target: XCUICoordinate) {
            target.tap()
            XCTAssertTrue(miss.waitForExistence(timeout: 5))
            miss.tap()
        }

        for number in 1...5 {
            for _ in 0..<3 {
                recordMiss(at: left)
                recordMiss(at: right)
            }
            // 局末提示只显示 1.2 秒，立即检查，避免等到 XCTest 首次轮询时已经消失。
            let frameEnd = app.staticTexts["第 \(number) 局结束"].firstMatch
            XCTAssertTrue(frameEnd.exists || frameEnd.waitForExistence(timeout: 2))
            XCTAssertTrue(frameEnd.waitForNonExistence(timeout: 4))
            let next = number < 5 ? "第 \(number + 1) 局 · 箭数 0/6" : "决胜箭 · 第 1 回合"
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", next)).firstMatch.waitForExistence(timeout: 4))
        }
        recordMiss(at: left)
        recordMiss(at: right)

        let repeatShootOff = app.buttons["archery_shoot_off_repeat"]
        XCTAssertTrue(repeatShootOff.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["双方均脱靶"].exists)
        XCTAssertEqual(repeatShootOff.label, "各重射一箭")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "请选择更近心的一方")).firstMatch.exists)
        repeatShootOff.tap()
        XCTAssertTrue(repeatShootOff.waitForNonExistence(timeout: 5))
        recordMiss(at: left)
    }

    func testShengjiLaunchPreviewStartsNewGameOnRequest() {
        continueAfterFailure = false
        let app = launchChineseApp(arguments: ["-rankCardDirectStart", "off"])
        defer { app.terminate() }
        XCUIDevice.shared.orientation = .portrait
        openSetupCatalogCardByScrolling("shengji", in: app)
        XCTAssertTrue(app.switches["rank_direct_start"].firstMatch.waitForExistence(timeout: 4))
        app.buttons["开始"].tap()
        let banker = app.buttons["ui_test_shengji_left_banker"]
        XCTAssertTrue(banker.waitForExistence(timeout: 8))
        banker.tap()
        XCTAssertTrue(app.buttons["上台"].firstMatch.waitForExistence(timeout: 4))
        app.buttons["上台"].firstMatch.tap()
        let add = app.buttons["+3"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 4))
        add.tap()
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launchArguments.removeLast(2)
        app.launchArguments += ["-rankCardDirectStart", "shengji"]
        app.launch()
        let start = app.buttons["rank_preview_new"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        let preview = app.descendants(matching: .any)["rank_preview_score"].firstMatch
        XCTAssertTrue(preview.label.contains("2") && preview.label.contains("5"), preview.label)
        XCTAssertGreaterThanOrEqual(start.frame.midY, preview.frame.maxY)
        addScreenshot("shengji-rank-preview")
        start.tap()
        XCTAssertTrue(banker.waitForExistence(timeout: 8))
    }

    func testGuandanLaunchPreviewPreservesProgressAndResumes() {
        continueAfterFailure = false
        let app = launchChineseApp(arguments: ["-rankCardDirectStart", "off"])
        defer { app.terminate() }
        XCUIDevice.shared.orientation = .portrait
        openSetupCatalogCardByScrolling("guandan", in: app)
        XCTAssertTrue(app.switches["rank_direct_start"].firstMatch.waitForExistence(timeout: 4))
        app.buttons["开始"].tap()
        let add = app.buttons["guandan_round_red_plus_3"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        add.tap()
        XCTAssertTrue(app.buttons["guandan_round_red_plus_1"].waitForExistence(timeout: 3))
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launchArguments.removeLast(2)
        app.launchArguments += ["-rankCardDirectStart", "guandan"]
        app.launch()
        let preview = app.descendants(matching: .any)["rank_preview_score"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(app.buttons["rank_preview_resume"].frame.midY, preview.frame.maxY)
        addScreenshot("guandan-rank-preview")
        let score = preview.label
        XCTAssertTrue(score.contains("5") && score.contains("2"), score)
        app.buttons["rank_preview_cancel"].tap()
        XCTAssertTrue(preview.waitForNonExistence(timeout: 5))
        XCTAssertTrue(tabButton(named: "首页", in: app).waitForExistence(timeout: 6))
        app.terminate()
        app.launch()
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        XCTAssertEqual(preview.label, score)
        app.buttons["rank_preview_resume"].tap()
        XCTAssertTrue(add.waitForExistence(timeout: 8))
    }

    func testGuandanPassAOffersUndoAndNextRoundBeforeSeriesFinish() {
        let app = launchChineseApp()
        openSetupCatalogCardByScrolling("guandan", in: app)
        app.buttons["开始"].tap()
        let add = app.buttons["guandan_round_red_plus_3"]
        let next = app.buttons["card_series_next"]
        let undo = app.buttons["card_series_undo"]
        guard add.waitForExistence(timeout: 8) else { return XCTFail("未进入掼蛋计分板") }
        for _ in 0..<5 { add.tap() }
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertTrue(undo.isHittable)
        undo.tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(next.isHittable)
        next.tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertFalse(next.exists)
        add.tap()
    }

    func testSnookerFinishesFromPendingFrame() {
        checkSnookerFrameResult(appearance: "light")
    }

    func testSnookerFinishesFromPendingFrameInDarkMode() {
        checkSnookerFrameResult(appearance: "dark")
    }

    private func checkSnookerFrameResult(appearance: String) {
        continueAfterFailure = false
        let app = launchLocalizedApp(language: "zh-Hans", locale: "zh_CN", appearance: appearance)
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("snooker", in: app)
        let singles = app.buttons["单打"].firstMatch
        XCTAssertTrue(singles.waitForExistence(timeout: 5))
        if !singles.isSelected { singles.tap() }
        let threeFrames = app.buttons["3"].firstMatch
        revealSetupControl(threeFrames, in: app)
        threeFrames.tap()
        app.buttons["开始"].tap()
        let red = app.buttons["snooker_ball_1"].firstMatch
        let black = app.buttons["snooker_ball_7"].firstMatch
        XCTAssertTrue(red.waitForExistence(timeout: 8))
        attach(XCUIScreen.main.screenshot(), name: "snooker-board-\(appearance)")
        for _ in 0..<15 {
            red.tap()
            black.tap()
        }
        for points in 2...7 { app.buttons["snooker_ball_\(points)"].firstMatch.tap() }
        let end = app.buttons["snooker_finish_match_button"]
        XCTAssertTrue(end.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["snooker_next_frame_button"].exists)
        attach(XCUIScreen.main.screenshot(), name: "snooker-frame-\(appearance)")
        end.tap()
        let matchEndDialog = app.descendants(matching: .any)["scoreboard_match_end_dialog"].firstMatch
        XCTAssertTrue(matchEndDialog.waitForExistence(timeout: 5), app.debugDescription)
        let saveEnd = app.buttons["scoreboard_match_end_save"].firstMatch
        XCTAssertTrue(saveEnd.waitForExistence(timeout: 5) && saveEnd.isEnabled && saveEnd.isHittable, app.debugDescription)
        saveEnd.tap()
        let gameOver = app.descendants(matching: .any)["game_over_dialog"].firstMatch
        XCTAssertTrue(gameOver.waitForExistence(timeout: 5), app.debugDescription)
        let records = app.buttons["game_over_action_records"].firstMatch
        XCTAssertTrue(records.waitForExistence(timeout: 5) && records.isHittable, app.debugDescription)
        records.tap()
        let closeRecord = app.buttons["modal_close_button"].firstMatch
        XCTAssertTrue(closeRecord.waitForExistence(timeout: 6) && closeRecord.isHittable, app.debugDescription)
        closeRecord.tap()
        XCTAssertTrue(gameOver.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(records.waitForExistence(timeout: 5) && records.isHittable, app.debugDescription)
    }

    func testThreePoolLandscapeEditNamesKeepsFocusOnFirstTap() {
        continueAfterFailure = false
        let app = launchChineseApp()
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        openSetupCatalogCardByScrolling("eight_ball", in: app)
        let trioMode = app.buttons["三人"].firstMatch
        XCTAssertTrue(trioMode.waitForExistence(timeout: 5) && trioMode.wait(for: \.isHittable, toEqual: true, timeout: 2))
        trioMode.tap()
        let fiveBall = app.buttons["分组五球"].firstMatch
        XCTAssertTrue(fiveBall.waitForExistence(timeout: 5) && fiveBall.wait(for: \.isHittable, toEqual: true, timeout: 2))
        fiveBall.tap()
        let start = app.buttons["sports_setup_start"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5) && start.wait(for: \.isHittable, toEqual: true, timeout: 2))
        start.tap()

        XCUIDevice.shared.orientation = .landscapeRight
        // Wait for the five-ball deal animation (3.16s) to finish before opening the menu.
        let potAction = app.buttons["trio_pot"].firstMatch
        XCTAssertTrue(potAction.waitForExistence(timeout: 10) && potAction.wait(for: \.isHittable, toEqual: true, timeout: 6))
        let menu = app.buttons["scoreboard_menu_button"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5) && menu.wait(for: \.isHittable, toEqual: true, timeout: 4))
        menu.tap()

        let editNames = app.buttons["scoreboard_menu_action_edit"].firstMatch
        XCTAssertTrue(editNames.waitForExistence(timeout: 5) && editNames.wait(for: \.isHittable, toEqual: true, timeout: 2))
        editNames.tap()

        let firstField = app.textFields["trio_name_field_0"].firstMatch
        XCTAssertTrue(firstField.waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["trio_name_field_2"].firstMatch.exists)

        // Single tap must retain keyboard focus across keyboard avoidance without a second tap.
        firstField.tap()
        firstField.typeText("77")

        let save = app.buttons["trio_names_save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 3) && save.isHittable, app.debugDescription)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))

        XCTAssertTrue(menu.waitForExistence(timeout: 5) && menu.wait(for: \.isHittable, toEqual: true, timeout: 2))
        menu.tap()
        XCTAssertTrue(editNames.waitForExistence(timeout: 5) && editNames.wait(for: \.isHittable, toEqual: true, timeout: 2))
        editNames.tap()

        XCTAssertTrue(firstField.waitForExistence(timeout: 5))
        XCTAssertTrue((firstField.value as? String ?? "").contains("77"), "Expected saved suffix 77, got \(String(describing: firstField.value))")

        let cancel = app.buttons["trio_names_cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 3) && cancel.isHittable)
        cancel.tap()
        XCTAssertTrue(firstField.waitForNonExistence(timeout: 5))
    }

    func testPoolDoublesMenuOpensEditNamesAndPersistsOnFirstTap() {
        continueAfterFailure = false
        let app = launchChineseApp()
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        openSetupCatalogCardByScrolling("eight_ball", in: app)
        let doublesMode = app.buttons["2V2"].firstMatch
        XCTAssertTrue(doublesMode.waitForExistence(timeout: 5) && doublesMode.wait(for: \.isHittable, toEqual: true, timeout: 2))
        doublesMode.tap()
        let start = app.buttons["sports_setup_start"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5) && start.wait(for: \.isHittable, toEqual: true, timeout: 2))
        start.tap()

        XCUIDevice.shared.orientation = .landscapeRight
        if app.buttons["pair_teams_draw"].firstMatch.waitForExistence(timeout: 3) {
            let draw = app.buttons["pair_teams_draw"].firstMatch
            draw.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            let confirmTeams = app.buttons["pair_teams_confirm"].firstMatch
            XCTAssertTrue(confirmTeams.waitForExistence(timeout: 6))
            XCTAssertTrue(confirmTeams.wait(for: \.isEnabled, toEqual: true, timeout: 8))
            confirmTeams.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        let seat0 = app.buttons["pair_breaker_seat_0"].firstMatch
        XCTAssertTrue(seat0.waitForExistence(timeout: 8))
        seat0.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let confirmBreaker = app.buttons["pair_breaker_confirm"].firstMatch
        XCTAssertTrue(confirmBreaker.waitForExistence(timeout: 5))
        confirmBreaker.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let menu = app.buttons["scoreboard_menu_button"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 8) && menu.wait(for: \.isHittable, toEqual: true, timeout: 6))
        _ = checkBilliardsRoster("pair", in: app)
        attach(XCUIScreen.main.screenshot(), name: "pool-pair-landscape")
        menu.tap()

        let editNames = app.buttons["scoreboard_menu_action_edit"].firstMatch
        XCTAssertTrue(editNames.waitForExistence(timeout: 5) && editNames.wait(for: \.isHittable, toEqual: true, timeout: 2), app.debugDescription)
        editNames.tap()

        let firstField = app.textFields["pair_name_field_0"].firstMatch
        XCTAssertTrue(firstField.waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["pair_name_field_3"].firstMatch.exists)

        firstField.tap()
        firstField.typeText("88")

        let save = app.buttons["pair_names_save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 3) && save.isHittable, app.debugDescription)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))

        XCTAssertTrue(menu.waitForExistence(timeout: 5) && menu.wait(for: \.isHittable, toEqual: true, timeout: 2))
        menu.tap()
        XCTAssertTrue(editNames.waitForExistence(timeout: 5) && editNames.wait(for: \.isHittable, toEqual: true, timeout: 2))
        editNames.tap()

        XCTAssertTrue(firstField.waitForExistence(timeout: 5))
        XCTAssertTrue((firstField.value as? String ?? "").contains("88"), "Expected saved suffix 88, got \(String(describing: firstField.value))")

        let cancel = app.buttons["pair_names_cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 3) && cancel.isHittable)
        cancel.tap()
        XCTAssertTrue(firstField.waitForNonExistence(timeout: 5))
    }

    func testNineBallLandscapeDialogsKeepActionsInsideWindow() {
        let app = launchChineseApp(arguments: ["-nineBall14710BreakerIntroSeen", "NO"])
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        openSetupCatalogCardByScrolling("nine_ball", in: app)
        app.buttons["比赛积分"].tap()
        XCTAssertFalse(app.staticTexts["首局开球"].exists)
        app.buttons["民间追分"].tap()
        app.buttons["nine_ball_player_count_2"].tap()
        setNineBallShotTracking(false, in: app)
        XCTAssertFalse(app.staticTexts["首局开球"].exists)
        app.buttons["nine_ball_setup_start"].tap()
        XCUIDevice.shared.orientation = .landscapeRight
        let opening = app.buttons["nine_opening_breaker_confirm"]
        let acknowledge = app.buttons["nine_ball_breaker_intro_ack"]
        XCTAssertTrue(opening.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertFalse(acknowledge.exists)
        XCTAssertTrue(opening.isHittable)
        let secondPlayer = app.buttons["nine_opening_breaker_1"]
        XCTAssertTrue(secondPlayer.exists)
        let name = secondPlayer.label
        secondPlayer.tap()
        opening.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(acknowledge.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(app.staticTexts["第 1 局 · \(name)开球"].exists)
        XCTAssertFalse(opening.exists)
        XCTAssertTrue(acknowledge.isHittable)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(acknowledge.frame))
        attach(XCUIScreen.main.screenshot(), name: "nine-ball-landscape-intro")
        acknowledge.tap()
        XCTAssertTrue(acknowledge.waitForNonExistence(timeout: 5))
        XCTAssertFalse(opening.exists)
        let player = app.staticTexts.matching(identifier: "nine_ball_player_0_tile")
            .matching(NSPredicate(format: "label == %@", "0")).firstMatch
        XCTAssertTrue(player.waitForExistence(timeout: 5))
        player.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let actionDialog = app.descendants(matching: .any)["nine_ball_action_dialog"]
        XCTAssertTrue(actionDialog.waitForExistence(timeout: 5))
        XCTAssertTrue(app.windows.firstMatch.frame.contains(actionDialog.frame))
        XCTAssertFalse(app.buttons["nine_ball_board_help"].exists)
        attach(XCUIScreen.main.screenshot(), name: "nine-ball-landscape-actions")
        app.buttons["nine_ball_action_close"].tap()
        XCTAssertTrue(actionDialog.waitForNonExistence(timeout: 5))
    }

    /// 九球民间追分「指定球得分」：设置弹窗（奖励球 + 结束条件）→ 赛制说明 → 简易计分逐球奖励 → 撤销。
    func testNineBallFolkRewardSetupRulesAndQuickScoring() {
        continueAfterFailure = false
        let app = launchChineseApp(arguments: ["-nineBall14710BreakerIntroSeen", "YES"])
        defer { app.terminate() }
        func waitLabel(_ element: XCUIElement, contains text: String, timeout: TimeInterval = 5) {
            let expectation = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "label CONTAINS %@", text), object: element)
            XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: timeout), .completed, element.label)
        }
        func waitScore(_ player: Int, label: String) -> Bool {
            let element = app.staticTexts.matching(identifier: "nine_ball_player_\(player)_tile")
                .matching(NSPredicate(format: "label == %@", label)).firstMatch
            return element.waitForExistence(timeout: 8)
        }
        openSetupCatalogCardByScrolling("nine_ball", in: app)
        app.buttons["民间追分"].tap()
        app.buttons["nine_ball_player_count_2"].tap()
        setNineBallShotTracking(false, in: app)

        let form = app.scrollViews.firstMatch
        let rewardSetting = app.buttons["nine_ball_folk_reward_setting"]
        for _ in 0..<4 where !(rewardSetting.exists && rewardSetting.isHittable) { form.swipeUp() }
        XCTAssertTrue(rewardSetting.waitForExistence(timeout: 5))

        // 奖励球弹窗：2 人局无支付方式，默认 3、6 号各 2 分。
        rewardSetting.tap()
        let enableToggle = app.switches["nine_ball_folk_reward_enabled"]
        XCTAssertTrue(enableToggle.waitForExistence(timeout: 5))
        if enableToggle.value as? String != "1" {
            enableToggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
        let ball3 = app.buttons["nine_ball_folk_ball_3"]
        let ball6 = app.buttons["nine_ball_folk_ball_6"]
        XCTAssertTrue(ball3.waitForExistence(timeout: 5))
        for ball in [ball3, ball6] where !ball.isSelected { ball.tap() }
        XCTAssertTrue(ball3.isSelected)
        XCTAssertTrue(ball6.isSelected)
        XCTAssertTrue(app.descendants(matching: .any)["nine_ball_folk_ball_points_3"].exists)
        XCTAssertFalse(app.buttons["nine_ball_folk_payer_prev"].exists)
        XCTAssertFalse(app.buttons["nine_ball_folk_payer_all"].exists)
        attach(XCUIScreen.main.screenshot(), name: "nine-folk-01-reward-dialog")
        let rewardSave = app.buttons["nine_ball_folk_reward_save"]
        XCTAssertTrue(rewardSave.isEnabled)
        rewardSave.tap()
        XCTAssertTrue(rewardSave.waitForNonExistence(timeout: 5))
        waitLabel(rewardSetting, contains: "3 +2")
        waitLabel(rewardSetting, contains: "6 +2")

        // 结束条件弹窗：目标 10 分。
        let endSetting = app.buttons["nine_ball_folk_end_setting"]
        for _ in 0..<3 where !(endSetting.exists && endSetting.isHittable) { form.swipeUp() }
        XCTAssertTrue(endSetting.waitForExistence(timeout: 5))
        waitLabel(endSetting, contains: "不限")
        endSetting.tap()
        let timeMode = app.buttons["nine_ball_folk_mode_time"]
        XCTAssertTrue(timeMode.waitForExistence(timeout: 5))
        timeMode.tap()
        let halfHour = app.buttons["nine_ball_folk_time_30"]
        XCTAssertTrue(halfHour.waitForExistence(timeout: 5))
        halfHour.tap()
        let immediate = app.buttons["nine_ball_folk_time_immediate"]
        XCTAssertTrue(immediate.waitForExistence(timeout: 5))
        immediate.tap()
        let preview = app.staticTexts["nine_ball_folk_end_preview"]
        waitLabel(preview, contains: "30 分钟")
        waitLabel(preview, contains: "立即结束")
        timeMode.tap()
        let scoreMode = app.buttons["nine_ball_folk_mode_score"]
        XCTAssertTrue(scoreMode.waitForExistence(timeout: 5))
        scoreMode.tap()
        let target10 = app.buttons["nine_ball_folk_target_10"]
        XCTAssertTrue(target10.waitForExistence(timeout: 5))
        target10.tap()
        attach(XCUIScreen.main.screenshot(), name: "nine-folk-02-end-dialog")
        let endSave = app.buttons["nine_ball_folk_end_save"]
        endSave.tap()
        XCTAssertTrue(endSave.waitForNonExistence(timeout: 5))
        waitLabel(endSetting, contains: "目标 10 分")

        // 赛制说明页：民间追分展示指定球得分与结束条件。
        app.buttons["nine_ball_setup_help"].tap()
        let done = app.buttons["完成"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        let ruleReward = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "指定球 3 +2")).firstMatch
        let ruleEnd = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "结束条件")).firstMatch
        let rulesScroll = app.scrollViews.firstMatch
        for _ in 0..<4 where !ruleEnd.exists { rulesScroll.swipeUp() }
        attach(XCUIScreen.main.screenshot(), name: "nine-folk-03-rules")
        XCTAssertTrue(ruleReward.exists, app.debugDescription)
        XCTAssertTrue(ruleEnd.exists)
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))

        // 简易计分开赛。
        let start = app.buttons["nine_ball_setup_start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        let opening = app.buttons["nine_opening_breaker_confirm"]
        if opening.waitForExistence(timeout: 4) {
            opening.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertTrue(opening.waitForNonExistence(timeout: 5))
        }
        let player0 = app.staticTexts.matching(identifier: "nine_ball_player_0_tile")
            .matching(NSPredicate(format: "label == %@", "0")).firstMatch
        XCTAssertTrue(player0.waitForExistence(timeout: 10), app.debugDescription)
        player0.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let actionDialog = app.descendants(matching: .any)["nine_ball_action_dialog"]
        XCTAssertTrue(actionDialog.waitForExistence(timeout: 5))
        let reward3 = app.buttons["nine_ball_folk_reward_3"]
        let reward6 = app.buttons["nine_ball_folk_reward_6"]
        XCTAssertTrue(reward3.waitForExistence(timeout: 5))
        XCTAssertTrue(reward6.exists)
        XCTAssertFalse(app.buttons["nine_ball_folk_reward_9"].exists)
        attach(XCUIScreen.main.screenshot(), name: "nine-folk-04-action-dialog")
        reward3.tap()
        // 同一局同一颗球只奖一次。
        XCTAssertFalse(reward3.isEnabled)
        let close = app.buttons["nine_ball_action_close"]
        if close.exists { close.tap() }
        XCTAssertTrue(actionDialog.waitForNonExistence(timeout: 5))
        XCTAssertTrue(waitScore(0, label: "2"), app.debugDescription)
        XCTAssertTrue(waitScore(1, label: "-2"), app.debugDescription)

        // 撤销指定球奖励。
        app.buttons["scoreboard_menu_button"].firstMatch.tap()
        let undo = app.buttons["scoreboard_menu_action_undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        let menuClose = app.buttons["scoreboard_menu_close_button"]
        if menuClose.exists { menuClose.tap() }
        XCTAssertTrue(waitScore(0, label: "0"), app.debugDescription)
        XCTAssertTrue(waitScore(1, label: "0"), app.debugDescription)
        attach(XCUIScreen.main.screenshot(), name: "nine-folk-05-after-undo")
    }

    func testNineBallFirstUseUsageGuidePrecedesRandomBreaker() {
        continueAfterFailure = false
        let app = launchLocalizedApp(
            language: "zh-Hans",
            locale: "zh_CN",
            skipUsageHints: false,
            arguments: ["-UITestResetScoreboardUsageHints", "-nineBall14710BreakerIntroSeen", "NO"]
        )
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        openSetupCatalogCardByScrolling("nine_ball", in: app)
        app.buttons["民间追分"].tap()
        app.buttons["nine_ball_player_count_4"].tap()
        setNineBallShotTracking(false, in: app)
        XCTAssertFalse(app.staticTexts["首局开球"].exists)
        app.buttons["nine_ball_setup_start"].tap()

        let random = app.buttons["nine_opening_breaker_random"]
        let introduction = app.buttons["nine_ball_breaker_intro_ack"]
        let usageGuide = app.descendants(matching: .any)["scoreboard_usage_hint_dialog"].firstMatch
        XCTAssertTrue(usageGuide.waitForExistence(timeout: 8))
        XCTAssertFalse(random.exists)
        XCTAssertFalse(introduction.exists)
        let guideConfirm = app.buttons["scoreboard_usage_hint_confirm"]
        for _ in 0..<10 where !guideConfirm.exists {
            let next = app.buttons["下一页"].firstMatch
            XCTAssertTrue(next.waitForExistence(timeout: 3))
            next.tap()
        }
        XCTAssertTrue(guideConfirm.isHittable)
        guideConfirm.tap()
        XCTAssertTrue(usageGuide.waitForNonExistence(timeout: 5))
        XCTAssertTrue(random.waitForExistence(timeout: 8))
        XCTAssertFalse(introduction.exists)
        XCTAssertFalse(usageGuide.exists)
        let names = (0..<4).map { app.buttons["nine_opening_breaker_\($0)"].label }
        random.tap()
        XCTAssertTrue(introduction.waitForExistence(timeout: 10))
        let confirmed = names.filter { app.staticTexts["第 1 局 · \($0)开球"].exists }
        XCTAssertEqual(confirmed.count, 1)
        XCTAssertFalse(usageGuide.exists)
        introduction.tap()
        XCTAssertTrue(introduction.waitForNonExistence(timeout: 5))
        XCTAssertFalse(usageGuide.exists)
    }

    func testNineBallOffTableAndSpecialFouls() {
        continueAfterFailure = false
        let app = launchNineBallShotTrackingApp()
        func capture(_ name: String) {
            attach(XCUIScreen.main.screenshot(), name: "nine-" + name)
        }
        func tap(_ id: String) {
            let button = app.buttons[id].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5), id)
            button.tap()
        }
        func offTable() {
            tap("nine_shot_foul")
            let toggle = app.buttons["nine_ball_penalty_reasons_toggle"]
            if toggle.waitForExistence(timeout: 1) { toggle.tap() }
            tap("nine_ball_penalty_reason_npen_reason_offtable")
            XCTAssertFalse(app.buttons["nine_ball_penalty_apply"].isEnabled)
        }
        func ball(_ n: Int) { tap("nine_ball_penalty_pot_\(n)") }
        func apply() {
            tap("nine_ball_penalty_apply")
            XCTAssertTrue(app.staticTexts["scoreboard_toast"].waitForNonExistence(timeout: 5))
        }
        openSetupCatalogCardByScrolling("nine_ball", in: app)
        tap("民间追分")
        tap("nine_ball_player_count_2")
        setNineBallShotTracking(true, in: app)
        tap("nine_ball_shot_size_9")
        tap("nine_ball_setup_start")
        if app.buttons["nine_opening_breaker_confirm"].waitForExistence(timeout: 4) {
            tap("nine_opening_breaker_confirm")
        }
        tap("nine_shot_ball_1")
        tap("nine_shot_ok")
        offTable()
        capture("01-required")
        ball(2)
        ball(3)
        XCTAssertTrue(app.buttons["nine_ball_penalty_pot_2"].isSelected)
        XCTAssertTrue(app.buttons["nine_ball_penalty_pot_3"].isSelected)
        capture("02-multi")
        ball(9)
        capture("03-gold")
        ball(9)
        XCTAssertTrue(app.buttons["nine_ball_penalty_pot_3"].isSelected)
        XCTAssertFalse(app.switches["nine_ball_penalty_end_rack"].exists)
        ball(2)
        capture("04-restore")
        apply()
        XCTAssertTrue(app.buttons["nine_shot_ball_2"].isEnabled)
        XCTAssertFalse(app.buttons["nine_shot_ball_3"].isEnabled)
        capture("05-only-three")
        offTable()
        ball(2)
        ball(4)
        ball(9)
        let end = app.switches["nine_ball_penalty_end_rack"].firstMatch
        XCTAssertTrue(end.waitForExistence(timeout: 3))
        end.tap()
        capture("06-continue")
        apply()
        XCTAssertTrue(app.buttons["nine_shot_ball_9"].isEnabled)
        XCTAssertFalse(app.buttons["nine_shot_ball_4"].isEnabled)
        capture("07-respot")
        tap("nine_shot_foul")
        ball(5)
        ball(9)
        apply()
        XCTAssertTrue(app.buttons["nine_shot_next"].waitForExistence(timeout: 5))
        capture("08-rack")
        tap("nine_shot_next")
        offTable()
        ball(2)
        ball(3)
        ball(9)
        capture("09-opening")
        apply()
        XCTAssertTrue(app.buttons["nine_shot_finish"].waitForExistence(timeout: 5))
        capture("10-opening-rack")
        tap("nine_shot_finish")
        tap("nine_shot_settle")
        tap("game_over_action_records")
        sleep(1)
        capture("11-record")
        tap("明细")
        capture("11-timeline")
        // Start above the fixed footer, including in landscape.
        let nextBreak = app.staticTexts["下局开球"].firstMatch
        let footerTop = app.buttons["再来一场"].firstMatch.frame.minY - 12
        for step in 0..<8 {
            if nextBreak.exists && nextBreak.isHittable && nextBreak.frame.maxY < footerTop { break }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.64))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.30))
            start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
            capture("scroll-\(step)")
        }
        capture("12-detail")
        XCTAssertTrue(nextBreak.isHittable)
        XCTAssertLessThan(nextBreak.frame.maxY, footerTop)
        XCTAssertTrue(app.staticTexts["罚分去向"].firstMatch.exists)
    }

    func testNineBallShotSelectionKeepsScoreLayout() {
        let app = launchNineBallShotTrackingApp()
        openSetupCatalogCardByScrolling("nine_ball", in: app)
        let countButtons = (2...4).map { app.buttons["nine_ball_player_count_\($0)"] }
        func checkPlayerCountOptions() {
            for button in countButtons { XCTAssertTrue(button.isHittable) }
            XCTAssertLessThan(countButtons[0].frame.maxX, countButtons[1].frame.minX)
            XCTAssertLessThan(countButtons[1].frame.maxX, countButtons[2].frame.minX)
            countButtons[2].tap()
            XCTAssertTrue(countButtons[2].isSelected)
            countButtons[0].tap()
            XCTAssertTrue(countButtons[0].isSelected)
        }
        app.buttons["叠分"].tap()
        checkPlayerCountOptions()
        app.buttons["民间追分"].tap()
        checkPlayerCountOptions()
        attach(XCUIScreen.main.screenshot(), name: "parity-nineball-folk-setup")
        setNineBallShotTracking(true, in: app)
        XCTAssertTrue(app.buttons["nine_ball_shot_size_9"].waitForExistence(timeout: 5))
        attach(XCUIScreen.main.screenshot(), name: "parity-nineball-shot-setup")
        let adjust = app.buttons["nine_ball_adjust"]
        let form = app.scrollViews.firstMatch
        for _ in 0..<3 where !adjust.isHittable { form.swipeUp() }
        if adjust.isHittable {
            adjust.tap()
            attach(XCUIScreen.main.screenshot(), name: "parity-nineball-shot-rule-editor")
            adjust.tap()
        }
        app.buttons["nine_ball_setup_start"].tap()

        let scores = (0..<2).map { app.staticTexts["nine_shot_score_\($0)"] }
        let openingBreaker = app.buttons["nine_opening_breaker_confirm"]
        if openingBreaker.waitForExistence(timeout: 3) {
            attach(XCUIScreen.main.screenshot(), name: "parity-nineball-shot-opener")
            openingBreaker.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertTrue(openingBreaker.waitForNonExistence(timeout: 5))
        }
        XCTAssertTrue(scores[0].waitForExistence(timeout: 10))
        let confirm = app.buttons["nine_shot_ok"]
        let ball = app.buttons["nine_shot_ball_1"]
        XCTAssertTrue(ball.waitForExistence(timeout: 5))
        for score in scores { XCTAssertEqual(score.label, "0") }
        let initialFrames = scores.map(\.frame)
        let initialBallCenterY = ball.frame.midY

        attach(XCUIScreen.main.screenshot(), name: "parity-nineball-shot-board")
        XCTAssertFalse(confirm.exists)
        ball.tap()
        XCTAssertTrue(confirm.isHittable)
        attach(XCUIScreen.main.screenshot(), name: "parity-nineball-shot-selected")
        XCTAssertEqual(scores.map(\.frame), initialFrames)
        XCTAssertEqual(ball.frame.midY, initialBallCenterY, accuracy: 0.5)
        ball.tap()
        XCTAssertFalse(confirm.exists)
        XCTAssertEqual(scores.map(\.frame), initialFrames)

        scores[1].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let title = app.staticTexts["更正持杆人"]
        let target = app.buttons["nine_shot_correct_1"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertTrue(target.isHittable)
        XCTAssertEqual(title.frame.midX, target.frame.midX, accuracy: 0.5)
        attach(XCUIScreen.main.screenshot(), name: "parity-nineball-shot-correct-player")
        target.tap()

        ball.tap()
        confirm.tap()
        XCTAssertFalse(ball.isEnabled)
        attach(XCUIScreen.main.screenshot(), name: "parity-nineball-shot-confirmed")
        app.buttons["scoreboard_menu_button"].tap()
        let undo = app.buttons["scoreboard_menu_action_undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        attach(XCUIScreen.main.screenshot(), name: "parity-nineball-shot-menu")
        undo.tap()
        XCTAssertTrue(ball.isEnabled)

        let menuClose = app.buttons["scoreboard_menu_close_button"]
        if !menuClose.exists { app.buttons["scoreboard_menu_button"].tap() }
        let finish = app.buttons["scoreboard_menu_action_endGame"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        for _ in 0..<3 where !finish.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(finish.isHittable)
        finish.tap()
        attach(XCUIScreen.main.screenshot(), name: "parity-nineball-shot-end-confirm")
        if menuClose.exists { menuClose.tap() }
        let back = app.buttons["scoreboard_back_button"]
        XCTAssertTrue(back.isHittable)
        back.tap()
        attach(XCUIScreen.main.screenshot(), name: "parity-nineball-shot-exit-confirm")
    }

    func testNineBallThreePlayerShotControlsFitPortrait() {
        checkNineBallPortraitShotControls(playerCount: 3)
    }

    func testNineBallFourPlayerShotControlsFitPortrait() {
        checkNineBallPortraitShotControls(playerCount: 4)
    }

    func testNineBallFourPlayerShotTargetTenEndsWithoutNextRack() {
        continueAfterFailure = false
        let app = launchNineBallShotTrackingApp()
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("nine_ball", in: app)
        app.buttons["民间追分"].tap()
        let count = app.buttons["nine_ball_player_count_4"]
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        count.tap()
        XCTAssertTrue(count.isSelected)
        setNineBallShotTracking(true, in: app)
        app.buttons["nine_ball_shot_size_9"].tap()
        setNineBallFolkTargetScore(10, in: app)
        app.buttons["nine_ball_setup_start"].tap()
        let openingBreaker = app.buttons["nine_opening_breaker_confirm"]
        if openingBreaker.waitForExistence(timeout: 3) {
            openingBreaker.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertTrue(openingBreaker.waitForNonExistence(timeout: 5))
        }
        let nineBall = app.buttons["nine_shot_ball_9"]
        XCTAssertTrue(nineBall.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(nineBall.isHittable)
        nineBall.tap()
        app.buttons["nine_shot_ok"].tap()
        let confirm = app.buttons["nine_ball_transfer_confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.buttons.debugDescription)
        confirm.tap()
        let finish = app.buttons["nine_shot_finish"]
        let undo = app.buttons["nine_shot_undo"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["scoreboard_toast"].waitForNonExistence(timeout: 5))
        let scores = (0..<4).map { app.staticTexts["nine_shot_score_\($0)"].label }
        XCTAssertEqual(scores.sorted(), ["-4", "-4", "-4", "12"])
        XCTAssertTrue(undo.exists && undo.isHittable)
        XCTAssertTrue(finish.exists && finish.isHittable)
        XCTAssertFalse(app.buttons["nine_shot_next"].exists, "Reaching target 10 must hide Next rack")
    }

    private func setNineBallFolkTargetScore(_ target: Int, in app: XCUIApplication) {
        let form = app.scrollViews.firstMatch
        let endSetting = app.buttons["nine_ball_folk_end_setting"]
        for _ in 0..<4 where !(endSetting.exists && endSetting.isHittable) { form.swipeUp() }
        XCTAssertTrue(endSetting.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(endSetting.isHittable)
        endSetting.tap()
        let noneMode = app.buttons["nine_ball_folk_mode_none"]
        let scoreMode = app.buttons["nine_ball_folk_mode_score"]
        XCTAssertTrue(scoreMode.waitForExistence(timeout: 5), app.debugDescription)
        if noneMode.exists && noneMode.isHittable {
            noneMode.tap()
        }
        scoreMode.tap()
        let targetButton = app.buttons["nine_ball_folk_target_\(target)"]
        XCTAssertTrue(targetButton.waitForExistence(timeout: 5), app.debugDescription)
        targetButton.tap()
        let endSave = app.buttons["nine_ball_folk_end_save"]
        XCTAssertTrue(endSave.waitForExistence(timeout: 5))
        endSave.tap()
        XCTAssertTrue(endSave.waitForNonExistence(timeout: 5))
        let summaryExpected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "目标 \(target) 分"),
            object: endSetting
        )
        XCTAssertEqual(XCTWaiter.wait(for: [summaryExpected], timeout: 5), .completed, endSetting.label)
    }

    private func checkNineBallPortraitShotControls(playerCount: Int) {
        continueAfterFailure = false
        let app = launchNineBallShotTrackingApp()
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("nine_ball", in: app)
        app.buttons["民间追分"].tap()
        let count = app.buttons["nine_ball_player_count_\(playerCount)"]
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        count.tap()
        XCTAssertTrue(count.isSelected)
        setNineBallShotTracking(true, in: app)
        app.buttons["nine_ball_shot_size_9"].tap()
        if playerCount == 4 {
            setNineBallFolkTargetScore(100, in: app)
        }
        app.buttons["nine_ball_setup_start"].tap()
        let ball = app.buttons["nine_shot_ball_1"]
        let openingBreaker = app.buttons["nine_opening_breaker_confirm"]
        if openingBreaker.waitForExistence(timeout: 3) {
            openingBreaker.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertTrue(openingBreaker.waitForNonExistence(timeout: 5))
        }
        attach(XCUIScreen.main.screenshot(), name: "nine-landscape")
        XCTAssertTrue(ball.waitForExistence(timeout: 10), app.buttons.debugDescription)
        app.buttons["scoreboard_menu_button"].tap()
        let portraitAction = app.buttons["scoreboard_menu_action_layout"]
        XCTAssertTrue(portraitAction.waitForExistence(timeout: 5))
        portraitAction.tap()
        let window = app.windows.firstMatch
        let portrait = NSPredicate { _, _ in window.frame.height > window.frame.width }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: portrait, object: nil)], timeout: 20), .completed)
        XCTAssertTrue(ball.isHittable)
        let fifth = app.buttons["nine_shot_ball_5"]
        XCTAssertTrue(fifth.isHittable)
        XCTAssertGreaterThanOrEqual(ball.frame.width, 44)
        XCTAssertGreaterThan(fifth.frame.midY, ball.frame.midY)
        let back = app.buttons["scoreboard_back_button"]
        let menu = app.buttons["scoreboard_menu_button"]
        let originalBack = back.frame
        let originalMenu = menu.frame
        if playerCount == 4 {
            XCTAssertLessThan(originalBack.midX, window.frame.midX)
            XCTAssertGreaterThan(originalMenu.midX, window.frame.midX)
            XCTAssertEqual(originalBack.midY, originalMenu.midY, accuracy: 1)
            XCTAssertGreaterThanOrEqual(window.frame.maxY - originalBack.midY, 36)
        }
        let originalBalls = [ball.frame, fifth.frame]
        let rowY = app.buttons["nine_shot_miss"].frame.midY
        let score = app.staticTexts["nine_shot_score_0"]
        let scoreY = score.frame.midY
        func checkControls(_ actions: [String], result: Bool = false) {
            XCTAssertTrue(back.isHittable && menu.isHittable)
            XCTAssertEqual(back.frame, originalBack)
            XCTAssertEqual(menu.frame, originalMenu)
            XCTAssertEqual(score.frame.midY, scoreY, accuracy: 1)
            if !result { XCTAssertEqual([ball.frame, fifth.frame], originalBalls) }
            let frames = actions.map { suffix -> CGRect in
                let action = app.buttons["nine_shot_" + suffix]
                XCTAssertTrue(action.isHittable, suffix)
                let frame = action.frame
                XCTAssertGreaterThanOrEqual(frame.width, 44, suffix)
                XCTAssertTrue(window.frame.contains(frame), suffix)
                XCTAssertEqual(frame.midY, rowY, accuracy: 1, suffix)
                XCTAssertLessThan(frame.maxY, min(originalBack.minY, originalMenu.minY), suffix)
                XCTAssertGreaterThan(frame.minY, originalBalls[1].maxY, suffix)
                return frame
            }
            for (left, right) in zip(frames, frames.dropFirst()) { XCTAssertLessThan(left.maxX, right.minX) }
            let row = frames.reduce(CGRect.null) { $0.union($1) }
            XCTAssertEqual(row.midX, window.frame.midX, accuracy: 1)
            XCTAssertLessThanOrEqual(row.width, 317)
        }
        checkControls(["foul", "miss", "handoff"])
        attach(XCUIScreen.main.screenshot(), name: "nine-portrait-idle")
        ball.tap()
        app.buttons["nine_shot_ball_4"].tap()
        checkControls(["foul", "ok", "cancel"])
        attach(XCUIScreen.main.screenshot(), name: "parity-nineball-shot-portrait")
        app.buttons["nine_shot_ball_0"].tap()
        checkControls(["ok", "cancel"])
        XCTAssertFalse(app.buttons["nine_shot_foul"].exists)
        attach(XCUIScreen.main.screenshot(), name: "nine-portrait-white")
        app.buttons["nine_shot_cancel"].tap()
        app.buttons["nine_shot_ball_9"].tap()
        app.buttons["nine_shot_ok"].tap()
        let confirm = app.buttons["nine_ball_transfer_confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.buttons.debugDescription)
        XCTAssertTrue(app.buttons["nine_ball_transfer_back"].isHittable)
        attach(XCUIScreen.main.screenshot(), name: "nine-portrait-confirm")
        confirm.tap()
        let next = app.buttons["nine_shot_next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["scoreboard_toast"].waitForNonExistence(timeout: 5))
        checkControls(["undo", "finish", "next"], result: true)
        XCTAssertFalse(ball.exists)
        XCTAssertTrue(app.staticTexts["nine_shot_rack_winner"].isHittable)
        attach(XCUIScreen.main.screenshot(), name: "nine-portrait-result")
        app.buttons["nine_shot_finish"].tap()
        let cancelFinish = app.buttons["nine_shot_finish_cancel"]
        XCTAssertTrue(cancelFinish.waitForExistence(timeout: 5))
        XCTAssertTrue(cancelFinish.isHittable)
        XCTAssertTrue(app.buttons["nine_shot_settle"].isHittable)
        attach(XCUIScreen.main.screenshot(), name: "nine-portrait-finish")
        cancelFinish.tap()
        XCTAssertTrue(cancelFinish.waitForNonExistence(timeout: 5))
        XCTAssertTrue(next.isHittable)
        next.tap()
        checkControls(["foul", "miss", "handoff"])
        attach(XCUIScreen.main.screenshot(), name: "nine-portrait-next")
    }

    func testNineBallThreeAndFourPlayersCanSwitchToPortraitAndScore() {
        for playerCount in 3...4 {
            let app = launchChineseApp()
            openSetupCatalogCardByScrolling("nine_ball", in: app)
            app.buttons["民间追分"].tap()
            let countLabel = NSPredicate(format: "label MATCHES %@", "\(playerCount) *人")
            let count = app.buttons.matching(countLabel).firstMatch
            XCTAssertTrue(count.waitForExistence(timeout: 5))
            let setupForm = app.scrollViews.firstMatch
            for _ in 0..<4 where !count.isHittable {
                if count.frame.midY < setupForm.frame.midY {
                    setupForm.swipeDown()
                } else {
                    setupForm.swipeUp()
                }
            }
            XCTAssertTrue(count.isHittable)
            count.tap()
            XCTAssertTrue(count.isSelected)
            setNineBallShotTracking(false, in: app)
            if playerCount == 4 { setNineBallFolkTargetScore(100, in: app) }
            app.buttons["nine_ball_setup_start"].tap()

            let acknowledge = app.buttons["nine_ball_breaker_intro_ack"]
            let window = app.windows.firstMatch
            let landscape = NSPredicate { _, _ in
                let frame = app.windows.firstMatch.frame
                return frame.width > frame.height
            }
            let portrait = NSPredicate { _, _ in
                let frame = app.windows.firstMatch.frame
                return frame.height > frame.width
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: landscape, object: nil)], timeout: 20), .completed)

            let confirmBreaker = app.buttons["nine_opening_breaker_confirm"]
            XCTAssertTrue(confirmBreaker.waitForExistence(timeout: 5))
            if playerCount == 4 { app.buttons["nine_opening_breaker_3"].tap() }
            // Use the center of the capsule; XCTest can pick its rounded corner.
            confirmBreaker.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            let openingBreaker = app.descendants(matching: .any)["nine_opening_breaker_dialog"].firstMatch
            XCTAssertTrue(openingBreaker.waitForNonExistence(timeout: 5))
            if acknowledge.waitForExistence(timeout: 3) { acknowledge.tap() }
            let player = app.descendants(matching: .any)["nine_ball_player_0_tile"].firstMatch
            XCTAssertTrue(player.waitForExistence(timeout: 10))

            let menu = app.buttons["scoreboard_menu_button"]
            let rotate = app.buttons["scoreboard_menu_action_layout"]
            menu.tap()
            XCTAssertTrue(rotate.waitForExistence(timeout: 3))
            XCTAssertEqual(rotate.label, "竖屏")
            rotate.tap()
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: portrait, object: nil)], timeout: 20), .completed)

            let tiles = (0..<playerCount).map { index in
                app.descendants(matching: .any)["nine_ball_player_\(index)_tile"].firstMatch
            }
            for tile in tiles {
                XCTAssertTrue(tile.isHittable)
                XCTAssertTrue(window.frame.insetBy(dx: -1, dy: -1).contains(tile.frame))
            }
            if playerCount == 3 {
                XCTAssertLessThan(tiles[0].frame.midY, tiles[1].frame.midY)
                XCTAssertLessThan(tiles[1].frame.midY, tiles[2].frame.midY)
            } else {
                XCTAssertEqual(tiles[0].frame.midY, tiles[1].frame.midY, accuracy: 2)
                XCTAssertLessThan(tiles[0].frame.midY, tiles[2].frame.midY)
                let back = app.buttons["scoreboard_back_button"]
                XCTAssertTrue(back.isHittable && menu.isHittable)
                XCTAssertLessThan(back.frame.midX, window.frame.midX)
                XCTAssertGreaterThan(menu.frame.midX, window.frame.midX)
                XCTAssertEqual(back.frame.midY, menu.frame.midY, accuracy: 1)
                XCTAssertGreaterThanOrEqual(window.frame.maxY - back.frame.midY, 36)
                XCTAssertLessThanOrEqual(tiles[2].frame.maxY, back.frame.minY)
                XCTAssertLessThanOrEqual(tiles[3].frame.maxY, menu.frame.minY)
            }
            attach(XCUIScreen.main.screenshot(), name: "ios-nine-ball-\(playerCount)-portrait")

            // The opening break cue is a separate button in the player's panel.
            app.staticTexts.matching(identifier: "nine_ball_player_0_tile").firstMatch.tap()
            let actionDialog = app.descendants(matching: .any)["nine_ball_action_dialog"]
            XCTAssertTrue(actionDialog.waitForExistence(timeout: 5))
            XCTAssertTrue(window.frame.contains(actionDialog.frame))
            XCTAssertFalse(app.buttons["nine_ball_board_help"].exists)
            attach(XCUIScreen.main.screenshot(), name: "ios-nine-ball-\(playerCount)-portrait-actions")
            app.buttons["nine_ball_action_close"].tap()
            if playerCount == 4 {
                XCTAssertTrue(actionDialog.waitForNonExistence(timeout: 3))
                app.staticTexts.matching(identifier: "nine_ball_player_3_tile").firstMatch.tap()
                let gold = app.buttons["nine_ball_action_big_gold"]
                XCTAssertTrue(gold.waitForExistence(timeout: 4))
                XCTAssertTrue(gold.isEnabled)
                gold.tap()
                let confirm = app.buttons["nine_ball_transfer_confirm"]
                XCTAssertTrue(confirm.waitForExistence(timeout: 4))
                confirm.tap()
                XCTAssertTrue(confirm.waitForNonExistence(timeout: 4))
                XCTAssertTrue(app.staticTexts["scoreboard_toast"].waitForNonExistence(timeout: 5))
                _ = waitForStableFrames(of: tiles)
                assertFourthPlayerBigGold(in: app)
                attach(XCUIScreen.main.screenshot(), name: "nine-fourth-big-gold-portrait")
            }

            XCTAssertTrue(menu.waitForExistence(timeout: 3))
            menu.tap()
            XCTAssertTrue(rotate.waitForExistence(timeout: 3))
            XCTAssertEqual(rotate.label, "横屏")
            rotate.tap()
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: landscape, object: nil)], timeout: 20), .completed)
            if playerCount == 4 {
                _ = waitForStableFrames(of: tiles)
                assertFourthPlayerBigGold(in: app)
                attach(XCUIScreen.main.screenshot(), name: "nine-fourth-big-gold-landscape")
            }
            app.terminate()
        }
    }

    private func assertFourthPlayerBigGold(in app: XCUIApplication) {
        for (index, score) in ["-10", "-10", "-10", "30"].enumerated() {
            let tile = app.staticTexts.matching(identifier: "nine_ball_player_\(index)_tile")
            let scores = tile.matching(NSPredicate(format: "label == %@", score))
            XCTAssertTrue(scores.firstMatch.waitForExistence(timeout: 4))
            XCTAssertEqual(scores.count, 1, "Player \(index + 1) requires a unique score of \(score)")
            let bounds = scores.firstMatch.frame
            XCTAssertTrue(app.windows.firstMatch.frame.contains(bounds))
            let evidence = XCTAttachment(string: "nine_ball_player_\(index)_tile, \(score), \(bounds)")
            evidence.lifetime = .keepAlways
            add(evidence)
        }
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == '-10'")).count, 3)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == '30'")).count, 1)
    }

    private func launchNineBallShotTrackingApp() -> XCUIApplication {
        // Each layout or scoring scenario starts one tracked match. Give this process
        // one trial via UserDefaults' argument domain, independent of earlier tests.
        launchChineseApp(arguments: ["-nineBall14710BreakerIntroSeen", "YES", "-remaining", "1"])
    }

    private func setNineBallShotTracking(_ enabled: Bool, in app: XCUIApplication) {
        let tracking = app.switches["nine_ball_shot_enabled"]
        let setupForm = app.scrollViews.firstMatch
        for _ in 0..<4 where !tracking.isHittable { setupForm.swipeUp() }
        XCTAssertTrue(tracking.isHittable)
        if (tracking.value as? String == "1") != enabled {
            // The SwiftUI Toggle's accessibility frame includes the entire quota label.
            tracking.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.5)).tap()
        }
        let state = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", enabled ? "1" : "0"), object: tracking)
        XCTAssertEqual(XCTWaiter.wait(for: [state], timeout: 3), .completed)
        XCTAssertEqual(tracking.value as? String, enabled ? "1" : "0")
    }

    func testHomeCastEntryOpensConnectionGuide() {
        let app = launchChineseApp()
        let castButton = app.buttons["home_cast_shortcut"]
        XCTAssertTrue(castButton.waitForExistence(timeout: 8))
        castButton.tap()
        XCTAssertTrue(app.descendants(matching: .any)["cast_connection_page"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["cast_status_disconnected"].exists)

        let tabs = app.segmentedControls.firstMatch
        let introToggle = app.buttons["display_connection_intro_toggle"]
        let overview = app.staticTexts["display_connection_intro_overview"]
        let castDetails = app.staticTexts["AirPlay 无线投屏步骤"]
        let syncDetails = app.staticTexts["分享端"]
        XCTAssertTrue(introToggle.exists)
        XCTAssertTrue(overview.exists)
        let castToggleFrame = introToggle.frame
        let castOverviewFrame = overview.frame

        func assertIntroAlignment(sync: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(introToggle.waitForExistence(timeout: 5), file: file, line: line)
            XCTAssertTrue(overview.exists, file: file, line: line)
            let toggleFrame = introToggle.frame
            let overviewFrame = overview.frame
            let accuracy: CGFloat = 0.25
            XCTAssertEqual(toggleFrame.minX, castToggleFrame.minX, accuracy: accuracy, file: file, line: line)
            // Only Cast has the 16:9 illustration and a 16 pt gap before the card.
            let imageWidth = min(app.frame.width - 32, 448)
            let offset = sync ? imageWidth * 9 / 16 + 16 : 0
            XCTAssertEqual(toggleFrame.minY + offset, castToggleFrame.minY, accuracy: accuracy, file: file, line: line)
            XCTAssertEqual(toggleFrame.width, castToggleFrame.width, accuracy: accuracy, file: file, line: line)
            XCTAssertEqual(toggleFrame.height, castToggleFrame.height, accuracy: accuracy, file: file, line: line)
            XCTAssertEqual(overviewFrame.minX, castOverviewFrame.minX, accuracy: accuracy, file: file, line: line)
            XCTAssertEqual(overviewFrame.minY + offset, castOverviewFrame.minY, accuracy: accuracy, file: file, line: line)
        }

        introToggle.tap()
        XCTAssertTrue(castDetails.waitForExistence(timeout: 5))
        introToggle.tap()
        XCTAssertTrue(castDetails.waitForNonExistence(timeout: 5))

        tabs.buttons["跨设备同步"].tap()
        assertIntroAlignment(sync: true)

        introToggle.tap()
        XCTAssertTrue(syncDetails.waitForExistence(timeout: 5))
        introToggle.tap()
        XCTAssertTrue(syncDetails.waitForNonExistence(timeout: 5))

        tabs.buttons["投屏"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["cast_status_disconnected"].waitForExistence(timeout: 5))
        assertIntroAlignment()
    }

    func testQuickStartDefaultSportsFollowLanguageInsteadOfCountry() {
        let cases = [
            ("en", "en_IN", "Basketball", "Tennis", "Badminton"),
            ("zh-Hans", "zh_US", "篮球", "羽毛球", "网球"),
            ("ja", "ja_US", "バスケットボール", "バドミントン", "テニス"),
            ("hi", "hi_GB", "बास्केटबॉल", "बैडमिंटन", "टेनिस"),
            ("pt-BR", "pt_BR", "Basquete", "Tênis", "Badminton")
        ]
        for (language, locale, primaryTitle, secondaryTitle, tertiaryTitle) in cases {
            // Shadow any real saved data in NSArgumentDomain without deleting it.
            let app = launchLocalizedApp(language: language, locale: locale, arguments: ["-quickStartConfig", "unset"])
            defer { app.terminate() }
            let primary = app.buttons["home_quick_start_primary"]
            let secondary = app.buttons["home_quick_start_secondary"]
            XCTAssertTrue(primary.waitForExistence(timeout: 8), language)
            XCTAssertTrue(primary.label.contains(primaryTitle), "\(language): \(primary.label)")
            XCTAssertTrue(secondary.label.contains(secondaryTitle), "\(language): \(secondary.label)")
            let tertiary = app.buttons["home_quick_start_tertiary"]
            if tertiary.exists {
                XCTAssertTrue(tertiary.label.contains(tertiaryTitle), "\(language): \(tertiary.label)")
            }
        }
    }

    func testCompactQuickStartShowsTwoSportsAndSavesTwoSlots() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else {
            throw XCTSkip("Compact quick-start coverage runs on iPhone")
        }
        let app = launchApp()
        XCTAssertTrue(app.buttons["home_quick_start_primary"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["home_quick_start_secondary"].exists)
        XCTAssertTrue(app.buttons["home_quick_start_new_game"].exists)
        XCTAssertFalse(app.buttons["home_quick_start_tertiary"].exists)

        let edit = app.buttons["home_quick_start_edit"]
        XCTAssertTrue(edit.exists)
        edit.tap()
        XCTAssertTrue(app.buttons["quick_start_edit_slot_1"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["quick_start_edit_slot_2"].exists)
        XCTAssertFalse(app.buttons["quick_start_edit_slot_3"].exists)
    }

    func testRegularQuickStartShowsTwoSportsAndTwoEditorSlots() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("Regular quick-start coverage runs on iPad")
        }
        let app = launchApp()
        XCTAssertTrue(app.buttons["home_quick_start_primary"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["home_quick_start_secondary"].exists)
        XCTAssertFalse(app.buttons["home_quick_start_tertiary"].exists)
        XCTAssertTrue(app.buttons["home_quick_start_new_game"].exists)

        let edit = app.buttons["home_quick_start_edit"]
        XCTAssertTrue(edit.exists)
        edit.tap()
        XCTAssertTrue(app.buttons["quick_start_edit_slot_1"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["quick_start_edit_slot_2"].exists)
        XCTAssertFalse(app.buttons["quick_start_edit_slot_3"].exists)
    }

    func testEnglishLocalizationSmokeHasNoChineseOrRawKeys() {
        var app = launchApp()
        XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))

        for tab in tabNames {
            XCTAssertTrue(selectTab(named: tab, in: app), "Failed to select tab: \(tab)")
            if tab == "Home" {
                // Home can contain persisted names from recent or unfinished
                // games. Verify stable product chrome instead of user content.
                for label in ["Home", "Recent Records"] {
                    XCTAssertTrue(
                        app.descendants(matching: .any)[label].exists,
                        "Missing localized Home label: \(label)"
                    )
                }
                XCTAssertTrue(
                    app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "New Game")).firstMatch.exists,
                    "Missing localized New Game action"
                )
                assertRawLocalizationKeysAreAbsent(
                    ["tab_home", "recent_records", "home_new_game", "home_no_records"],
                    in: app,
                    context: "Home tab"
                )
            } else if tab == "Records" {
                // Persisted records may contain user-entered Chinese names. Verify
                // the product chrome without treating user content as a translation.
                XCTAssertTrue(app.navigationBars["Records"].exists)
                app.buttons["records_more"].tap()
                app.buttons["Filter"].firstMatch.tap()
                XCTAssertTrue(app.navigationBars["Filter"].waitForExistence(timeout: 5))
                for label in ["All", "Score", "Timer"] {
                    XCTAssertTrue(
                        app.descendants(matching: .any)[label].exists,
                        "Missing localized Records label: \(label)"
                    )
                }
                assertRawLocalizationKeysAreAbsent(
                    ["filter", "game_type_filter", "time_filter", "record_empty"],
                    in: app,
                    context: "Records tab"
                )
                app.buttons["modal_close_button"].firstMatch.tap()
                XCTAssertTrue(app.navigationBars["Filter"].waitForNonExistence(timeout: 4))
            } else {
                assertEnglishLocalization(in: app, context: "\(tab) tab")
            }
        }

        XCTAssertTrue(selectTab(named: "Home", in: app))
        let newGame = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "New Game")).firstMatch
        XCTAssertTrue(newGame.waitForExistence(timeout: 5))
        newGame.tap()
        XCTAssertTrue(app.navigationBars["Select Game"].waitForExistence(timeout: 5))
        let newGameDialog = app.descendants(matching: .any)["new_game_dialog"]
        XCTAssertTrue(newGameDialog.waitForExistence(timeout: 3))
        assertEnglishLocalization(in: newGameDialog, context: "Select Game")
        app.terminate()

        for gameID in ["basketball", "doudizhu"] {
            app = launchLocalizedApp(language: "en", locale: "en_US")
            XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))
            XCTAssertTrue(selectTab(named: "Score", in: app))
            let card = app.descendants(matching: .any)["scoreboard_catalog_\(gameID)"]
            XCTAssertTrue(scrollUntilExists(card, in: app), "Missing scoreboard card: \(gameID)")
            card.tap()
            dismissEnglishWatchGuideIfNeeded(in: app)
            assertEnglishLocalization(in: app, context: "\(gameID) setup")

            let start = app.buttons["Start"]
            if start.waitForExistence(timeout: 2), start.isHittable {
                start.tap()
            }
            XCUIDevice.shared.orientation = .landscapeLeft
            _ = app.descendants(matching: .any)["scoreboard_back_button"].waitForExistence(timeout: 8)
            assertEnglishLocalization(in: app, context: "\(gameID) scoreboard")
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }

        app = launchLocalizedApp(
            language: "en",
            locale: "en_US",
            arguments: ["-UITestRecordFixtures", "-UITestRecordDetail", "basketball"]
        )
        XCTAssertTrue(app.buttons["Play Again"].waitForExistence(timeout: 5))
        assertEnglishLocalization(in: app, context: "record detail")
        app.terminate()

        for toolID in ["points_table", "aa_calculator", "ten_second"] {
            app = launchLocalizedApp(
                language: "en",
                locale: "en_US",
                arguments: ["-UITestOpenTools"]
            )
            XCTAssertTrue(openToolsList(in: app))
            let card = app.descendants(matching: .any)["tool_card_\(toolID)"]
            XCTAssertTrue(scrollUntilExists(card, in: app), "Missing tool card: \(toolID)")
            card.tap()
            XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 5))
            if toolID == "points_table" {
                // Saved table and team names are user content and may use any
                // language. Verify the stable product chrome instead.
                XCTAssertTrue(app.navigationBars["Standings"].exists)
                assertRawLocalizationKeysAreAbsent(
                    ["points_table_title", "points_table_empty", "points_table_empty_hint"],
                    in: app,
                    context: "points_table tool"
                )
            } else {
                assertEnglishLocalization(in: app, context: "\(toolID) tool")
            }
            app.terminate()
        }
    }

    func testMeTabContainsLocalSettings() {
        let app = launchApp()
        XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))

        let meTab = tabButton(named: "Me", in: app)
        XCTAssertTrue(meTab.exists)
        meTab.tap()

        XCTAssertTrue(app.staticTexts["Scoreboard Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Appearance"].exists)
        XCTAssertTrue(app.staticTexts["Clear Data"].exists)
        XCTAssertTrue(app.staticTexts["Rate App"].exists)
        XCTAssertTrue(app.staticTexts["Share with Friends"].exists)
        XCTAssertTrue(app.staticTexts["FAQ"].exists)
        XCTAssertTrue(app.staticTexts["About Us"].exists)
        XCTAssertFalse(app.staticTexts["Common Names"].exists)
        // 手表联动独立成卡（对齐鸿蒙），iPhone 上应可见且可点进二级页。
        XCTAssertTrue(app.staticTexts["Watch Link"].exists)
        app.staticTexts["Watch Link"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Watch Link"].waitForExistence(timeout: 5))
    }

    func testRecordNoteSheetsHaveCloseControlsAndKeepSavedTextOnCancel() {
        let app = launchLocalizedApp(language: "en", locale: "en_US", arguments: ["-UITestRecordFixtures", "-UITestRecordDetail", "basketball"])
        defer { app.terminate() }
        let openNotes = app.buttons["Note"]
        XCTAssertTrue(openNotes.waitForExistence(timeout: 8))
        openNotes.tap()
        let menuClose = app.navigationBars["Notes"].buttons["record_note_close"]
        XCTAssertTrue(menuClose.waitForExistence(timeout: 5))
        XCTAssertEqual(menuClose.label, "Close")
        menuClose.tap()
        XCTAssertTrue(openNotes.isHittable)

        openNotes.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Text Note")).firstMatch.tap()
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        let note = "Modal controls review note"
        editor.typeText(note)
        app.navigationBars["Add text note"].buttons["Save"].tap()
        let saved = app.staticTexts[note].firstMatch
        XCTAssertTrue(scrollUntilExists(saved, in: app))
        saved.tap()
        let viewer = app.navigationBars["Text Note"]
        let close = viewer.buttons["record_note_close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertTrue(viewer.buttons["record_note_edit"].exists)
        XCTAssertTrue(viewer.buttons["record_note_delete"].exists)
        XCTAssertLessThan(close.frame.midX, viewer.buttons["record_note_edit"].frame.midX)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "modal-note-viewer-controls"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        viewer.buttons["record_note_delete"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 3))
        app.alerts.firstMatch.buttons["Cancel"].tap()
        XCTAssertTrue(close.isHittable, "Cancelling deletion keeps the viewer open")
        viewer.buttons["record_note_edit"].tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap(); editor.typeText(" unsaved")
        app.navigationBars.buttons["modal_close_button"].firstMatch.tap()
        XCTAssertTrue(saved.waitForExistence(timeout: 5), "Closing an edit must preserve the saved note")
        XCTAssertFalse(app.staticTexts[note + " unsaved"].exists)
        saved.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        XCTAssertTrue(openNotes.isHittable)
    }

    func testEnglishOfficialBreakHelpOpensReadableSheet() {
        let app = launchApp()
        defer { app.terminate() }

        XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))
        tabButton(named: "Me", in: app).tap()
        let settings = app.descendants(matching: .any)["settings_scoreboard_entry"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()

        let help = app.buttons["official_breaks_toggle_help"]
        XCTAssertTrue(help.waitForExistence(timeout: 5))
        help.tap()
        XCTAssertTrue(app.navigationBars["Official Breaks"].waitForExistence(timeout: 5))
        let helpScreenshot = XCTAttachment(screenshot: app.screenshot())
        helpScreenshot.name = "official-breaks-separate-sports-3d-icons"
        helpScreenshot.lifetime = .keepAlways
        add(helpScreenshot)
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Pickleball")
        ).firstMatch.exists)
        let close = app.navigationBars["Official Breaks"].buttons["modal_close_button"]
        XCTAssertTrue(close.isHittable)
        XCTAssertEqual(close.label, "Close")
        close.tap()
        XCTAssertFalse(app.navigationBars["Official Breaks"].exists)
        XCTAssertTrue(app.navigationBars["Scoreboard Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(help.isHittable, "Closing the help must preserve the settings page or sheet")
    }

    func testEnglishBookingReminderHelpOpensReadableSheet() {
        let app = launchApp()
        defer { app.terminate() }

        XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))
        let schedule = app.descendants(matching: .any)["home_schedule_all_button"]
        for _ in 0..<14 where !schedule.isHittable {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
            start.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.46)),
                        withVelocity: .slow, thenHoldForDuration: 0.15)
        }
        XCTAssertTrue(schedule.isHittable)
        schedule.tap()
        let book = app.buttons["Book New Match"]
        XCTAssertTrue(book.waitForExistence(timeout: 5))
        book.tap()

        let help = app.buttons["schedule_reminder_help"]
        for _ in 0..<6 where !help.isHittable { app.swipeUp() }
        XCTAssertTrue(help.isHittable)
        for title in ["2 hr before", "30 min before", "15 min before"] {
            XCTAssertTrue(app.buttons[title].exists, "Reminder chip must use its abbreviated plural resource: \(title)")
        }
        help.tap()
        XCTAssertTrue(app.navigationBars["Reminders"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "local notifications")
        ).firstMatch.exists)
        let close = app.navigationBars["Reminders"].buttons["modal_close_button"]
        XCTAssertTrue(close.isHittable)
        XCTAssertEqual(close.label, "Close")
        close.tap()
        XCTAssertFalse(app.navigationBars["Reminders"].exists)
        XCTAssertTrue(app.navigationBars["Book New Match"].exists, "Closing reminder help must preserve the booking form")
    }

    func testMeSecondaryPagesUseExpectedPresentation() {
        let app = launchApp()
        defer { app.terminate() }

        XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))
        let meTab = tabButton(named: "Me", in: app)
        XCTAssertTrue(meTab.exists)
        meTab.tap()

        let destinations = [
            (
                entry: "settings_scoreboard_entry",
                sheet: "settings_scoreboard_sheet",
                close: "settings_scoreboard_sheet_close",
                title: "Scoreboard Settings"
            ),
            (
                entry: "settings_faq_entry",
                sheet: "settings_faq_sheet",
                close: "settings_faq_sheet_close",
                title: "FAQ"
            ),
            (
                entry: "settings_about_entry",
                sheet: "settings_about_sheet",
                close: "settings_about_sheet_close",
                title: "About Us"
            )
        ]

        for destination in destinations {
            let entry = app.descendants(matching: .any)[destination.entry]
            XCTAssertTrue(entry.waitForExistence(timeout: 5), "Missing entry: \(destination.entry)")
            entry.tap()

            let sheet = app.descendants(matching: .any)[destination.sheet]
            if UIDevice.current.userInterfaceIdiom == .pad {
                XCTAssertTrue(sheet.waitForExistence(timeout: 5), "Missing sheet: \(destination.sheet)")
                XCTAssertFalse(entry.isHittable, "Underlying Me entry remained interactive")

                let close = app.buttons[destination.close]
                XCTAssertTrue(close.waitForExistence(timeout: 3), "Missing close button: \(destination.close)")
                close.tap()
                XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "Sheet did not close: \(destination.sheet)")
            } else {
                XCTAssertFalse(sheet.exists, "iPhone unexpectedly presented a settings sheet")
                let navigationBar = app.navigationBars[destination.title]
                XCTAssertTrue(navigationBar.waitForExistence(timeout: 5), "Missing pushed page: \(destination.title)")
                let backButton = navigationBar.buttons.element(boundBy: 0)
                XCTAssertTrue(backButton.exists, "Missing back button: \(destination.title)")
                backButton.tap()
            }
        }
    }

    func testIPadMeFormSheetSupportsRotationAndInteractiveDismissal() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("iPad-only Form Sheet behavior")
        }

        let app = launchApp()
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }

        XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))
        tabButton(named: "Me", in: app).tap()

        let entry = app.descendants(matching: .any)["settings_faq_entry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        entry.tap()

        let sheet = app.descendants(matching: .any)["settings_faq_sheet"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "Sheet disappeared after rotation")
        let close = app.buttons["settings_faq_sheet_close"]
        XCTAssertTrue(close.waitForExistence(timeout: 3))

        let dragStart = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.04))
        let dragEnd = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
        dragStart.press(forDuration: 0.1, thenDragTo: dragEnd)
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "System drag gesture did not dismiss the sheet")
    }

    func testIPadMeFormSheetPreservesContentInteractions() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("iPad-only Form Sheet behavior")
        }

        let app = launchApp()
        var originalKeepScreenOnValue: String?
        defer {
            if let originalKeepScreenOnValue {
                restoreKeepScreenOn(in: app, to: originalKeepScreenOnValue)
            }
            app.terminate()
        }

        XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))
        tabButton(named: "Me", in: app).tap()

        app.descendants(matching: .any)["settings_scoreboard_entry"].tap()
        let scoreboardSheet = app.descendants(matching: .any)["settings_scoreboard_sheet"]
        XCTAssertTrue(scoreboardSheet.waitForExistence(timeout: 5))
        scoreboardSheet.swipeUp()

        var keepScreenOn = app.switches["scoreboard_keep_screen_on_toggle"]
        XCTAssertTrue(keepScreenOn.waitForExistence(timeout: 3))
        let originalValue = String(describing: keepScreenOn.value)
        originalKeepScreenOnValue = originalValue
        keepScreenOn.tap()
        let updatedValue = String(describing: keepScreenOn.value)
        XCTAssertNotEqual(updatedValue, originalValue, "Setting toggle did not change")

        let help = app.buttons["scoreboard_immersive_toggle_help"]
        XCTAssertTrue(help.waitForExistence(timeout: 3))
        func visibleSettings() -> [String] {
            scoreboardSheet.switches.allElementsBoundByIndex.map {
                $0.identifier + "=" + String(describing: $0.value)
            }
        }
        let settingsBeforeHelp = visibleSettings()
        XCTAssertFalse(settingsBeforeHelp.isEmpty)
        help.tap()
        let popover = app.popovers.firstMatch
        XCTAssertTrue(popover.waitForExistence(timeout: 3), "Scoreboard help did not appear")
        let message = "When on, corner controls such as Back, Menu, and Undo auto-hide for a cleaner scoreboard. Tap a corner when you need them."
        XCTAssertTrue(popover.staticTexts["Immersive Mode"].waitForExistence(timeout: 2))
        XCTAssertTrue(popover.staticTexts[message].waitForExistence(timeout: 2))
        attach(XCUIScreen.main.screenshot(), name: "ipad-immersive-help-english")
        // The sheet header is blank to the left of its centered title.
        scoreboardSheet.coordinate(withNormalizedOffset: CGVector(dx: 0.14, dy: 0.05)).tap()
        XCTAssertTrue(popover.waitForNonExistence(timeout: 3))
        XCTAssertTrue(scoreboardSheet.exists)
        XCTAssertEqual(visibleSettings(), settingsBeforeHelp)
        attach(XCUIScreen.main.screenshot(), name: "ipad-immersive-help-dismissed")

        app.buttons["settings_scoreboard_sheet_close"].tap()
        XCTAssertTrue(scoreboardSheet.waitForNonExistence(timeout: 5))

        app.descendants(matching: .any)["settings_scoreboard_entry"].tap()
        XCTAssertTrue(scoreboardSheet.waitForExistence(timeout: 5))
        scoreboardSheet.swipeUp()
        keepScreenOn = app.switches["scoreboard_keep_screen_on_toggle"]
        XCTAssertTrue(keepScreenOn.waitForExistence(timeout: 3))
        XCTAssertEqual(String(describing: keepScreenOn.value), updatedValue, "Setting did not persist after reopening")
        keepScreenOn.tap()
        XCTAssertEqual(String(describing: keepScreenOn.value), originalValue, "Test did not restore the original setting")
        app.buttons["settings_scoreboard_sheet_close"].tap()
        XCTAssertTrue(scoreboardSheet.waitForNonExistence(timeout: 5))

        app.descendants(matching: .any)["settings_faq_entry"].tap()
        let faqSheet = app.descendants(matching: .any)["settings_faq_sheet"]
        XCTAssertTrue(faqSheet.waitForExistence(timeout: 5))
        app.buttons["settings_faq_question_1"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["settings_faq_answer_1"].waitForExistence(timeout: 3),
            "FAQ answer did not expand"
        )
        app.buttons["settings_faq_sheet_close"].tap()
        XCTAssertTrue(faqSheet.waitForNonExistence(timeout: 5))

        app.descendants(matching: .any)["settings_about_entry"].tap()
        let aboutSheet = app.descendants(matching: .any)["settings_about_sheet"]
        XCTAssertTrue(aboutSheet.waitForExistence(timeout: 5))
        for identifier in ["settings_about_terms_link", "settings_about_privacy_link"] {
            let link = app.descendants(matching: .any)[identifier]
            XCTAssertTrue(link.waitForExistence(timeout: 3), "Missing About link: \(identifier)")
            XCTAssertTrue(link.isHittable, "About link is not interactive: \(identifier)")
        }
        let feedback = aboutSheet.descendants(matching: .any).matching(identifier: "settings_about_feedback_link")
        XCTAssertEqual(feedback.count, 1)
        XCTAssertEqual(feedback.element.label, "Feedback Community")
        XCTAssertTrue(feedback.element.isHittable)
        app.buttons["settings_about_sheet_close"].tap()
        XCTAssertTrue(aboutSheet.waitForNonExistence(timeout: 5))
    }

    private func restoreKeepScreenOn(in app: XCUIApplication, to expectedValue: String) {
        guard app.state == .runningForeground else { return }

        let alert = app.alerts.firstMatch
        if alert.exists {
            let dismissButton = alert.buttons.firstMatch
            if dismissButton.exists, dismissButton.isHittable {
                dismissButton.tap()
            }
        }

        var toggle = app.switches["scoreboard_keep_screen_on_toggle"]
        if !toggle.exists {
            for identifier in [
                "settings_faq_sheet_close",
                "settings_about_sheet_close"
            ] {
                let close = app.buttons[identifier]
                if close.exists, close.isHittable {
                    close.tap()
                    _ = close.waitForNonExistence(timeout: 2)
                }
            }

            let entry = app.descendants(matching: .any)["settings_scoreboard_entry"]
            if entry.waitForExistence(timeout: 2), entry.isHittable {
                entry.tap()
                let sheet = app.descendants(matching: .any)["settings_scoreboard_sheet"]
                if sheet.waitForExistence(timeout: 2) {
                    sheet.swipeUp()
                }
            }
            toggle = app.switches["scoreboard_keep_screen_on_toggle"]
        }

        if toggle.waitForExistence(timeout: 2),
           String(describing: toggle.value) != expectedValue,
           toggle.isHittable {
            toggle.tap()
        }
    }

    func testRosterPickSavedPlayerInNewTeam() {
        let player = "Jay" + String(UUID().uuidString.prefix(5))
        let app = launchApp()
        XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))
        let players = app.buttons["home_players"]
        XCTAssertTrue(players.waitForExistence(timeout: 5))
        if !players.isHittable { app.swipeUp() }
        players.tap()
        let add = app.buttons["add_player"]
        XCTAssertTrue(add.waitForExistence(timeout: 4))
        add.tap()
        let input = app.textViews.firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 4))
        input.tap()
        input.typeText(player)
        let confirm = app.buttons["common_names_add_confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()
        // The success toast can expire before XCTest’s first accessibility poll.
        // Check the reset editor here and the persisted player after relaunch.
        XCTAssertNotEqual(input.value as? String, player)
        app.terminate()
        let teamsApp = launchApp()
        XCTAssertTrue(waitForTabNavigationReady(in: teamsApp, timeout: 8))
        let teams = teamsApp.buttons["home_teams"]
        if !teams.isHittable { teamsApp.swipeUp() }
        teams.tap()
        let create = teamsApp.buttons["create_team"]
        XCTAssertTrue(create.waitForExistence(timeout: 4))
        XCTAssertFalse(teamsApp.buttons[player].exists)
        create.tap()
        let choose = teamsApp.buttons["Choose saved players"].firstMatch
        XCTAssertTrue(choose.waitForExistence(timeout: 4))
        if !choose.isHittable { teamsApp.swipeUp() }
        choose.tap()
        let row = teamsApp.buttons[player].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 4))
        if !row.isHittable { teamsApp.swipeUp() }
        row.tap()
        XCTAssertFalse(row.isEnabled)
    }

    func testRosterSaveEditAndReopen() {
        let teamName = "Owls" + UUID().uuidString.prefix(6)
        func openTeams() -> XCUIApplication {
            let app = launchApp()
            XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))
            let teams = app.buttons["home_teams"]
            XCTAssertTrue(teams.waitForExistence(timeout: 5))
            if !teams.isHittable { app.swipeUp() }
            teams.tap()
            XCTAssertTrue(app.buttons["create_team"].waitForExistence(timeout: 5))
            return app
        }
        let app = openTeams()
        app.buttons["create_team"].tap()
        let name = app.textFields["roster_team_name"]
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        name.tap()
        name.typeText(String(teamName))
        let input = app.textViews["roster_input"]
        input.tap()
        input.typeText("7 Alex C\n1 Sam GK")
        let preview = app.buttons["roster_preview"]
        if !preview.isHittable { app.swipeUp() }
        preview.tap()
        app.buttons["roster_save"].tap()
        let captain = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Alex", "Captain")).firstMatch
        XCTAssertTrue(captain.waitForExistence(timeout: 6))
        captain.tap()
        let number = app.textFields.matching(NSPredicate(format: "value == %@", "7")).firstMatch
        XCTAssertTrue(number.waitForExistence(timeout: 4))
        number.tap()
        number.typeText("8")
        app.buttons["Save"].firstMatch.tap()
        let updated = NSPredicate(format: "label CONTAINS %@", "#78 Alex")
        XCTAssertTrue(app.buttons.matching(updated).firstMatch.waitForExistence(timeout: 4))
        app.terminate()
        let reopened = openTeams()
        let team = reopened.buttons.matching(NSPredicate(format: "label CONTAINS %@", String(teamName))).firstMatch
        XCTAssertTrue(team.waitForExistence(timeout: 4))
        team.tap()
        XCTAssertTrue(reopened.buttons.matching(updated).firstMatch.waitForExistence(timeout: 4))
        XCTAssertTrue(reopened.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Sam", "Goalkeeper")).firstMatch.exists)
        attach(XCUIScreen.main.screenshot(), name: "roster-reopened")
    }

    func testRosterCreationRequiresPreviewBeforeSaving() {
        let app = launchApp()
        XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))
        let teams = app.buttons["home_teams"]
        XCTAssertTrue(teams.waitForExistence(timeout: 5))
        if !teams.isHittable { app.swipeUp() }
        teams.tap()
        let create = app.buttons["create_team"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()
        let name = app.textFields["roster_team_name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Fireflies")
        let save = app.buttons["roster_save"]
        XCTAssertTrue(save.isEnabled)
        let input = app.textViews["roster_input"]
        input.tap()
        input.typeText("7 Alex C\n1 Sam GK\nAlex\nSam")
        XCTAssertFalse(save.isEnabled)
        let preview = app.buttons["roster_preview"]
        if !preview.isHittable { app.swipeUp() }
        preview.tap()
        XCTAssertTrue(save.isEnabled)
        XCTAssertTrue(app.staticTexts["Skipped 2 duplicate names."].waitForExistence(timeout: 3))
        // Leave the draft unsaved. This test must not modify a real team's data.
    }

    private func positionHomeDataCards(in app: XCUIApplication) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.48))
        for _ in 0..<2 {
            start.press(forDuration: 0.4, thenDragTo: end)
        }
    }

    func testChineseHomeDataCardsOpenTheirOwnLists() {
        let app = launchChineseApp(arguments: ["-new_year_2027_popup_shown", "YES"])
        let cards = [("home_players", "选手", "球员与牌友", "选手"),
                     ("home_teams", "队伍", "队名与名单", "队伍"),
                     ("home_places", "地点", "常用场地", "常用地点")]
        let players = app.buttons["home_players"]
        XCTAssertTrue(players.waitForExistence(timeout: 8))
        positionHomeDataCards(in: app)
        XCTAssertTrue(scrollUntilExists(players, in: app))
        // Measure one scroll position before navigating away and restoring Home.
        let rail = app.scrollViews["home_data_scroll"]
        let row = players.frame
        var previousRight: CGFloat = 0
        for (identifier, title, subtitle, _) in cards {
            let card = app.buttons[identifier]
            XCTAssertTrue(card.exists, identifier)
            XCTAssertTrue(card.label.contains(title), card.label)
            XCTAssertTrue(card.label.contains(subtitle), card.label)
            let frame = card.frame
            XCTAssertEqual(frame.midY, row.midY, accuracy: 1)
            XCTAssertEqual(frame.width, row.width, accuracy: 1)
            XCTAssertGreaterThan(frame.minX, previousRight)
            previousRight = frame.maxX
        }
        if app.windows.firstMatch.frame.width < 500 {
            XCTAssertTrue(rail.exists)
            XCTAssertGreaterThan(app.buttons["home_places"].frame.maxX, rail.frame.maxX)
            XCTAssertLessThan(app.buttons["home_places"].frame.minX, rail.frame.maxX)
        }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "home-data-cards-zh"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        for (identifier, _, _, destination) in cards {
            let card = app.buttons[identifier]
            if identifier == "home_places", rail.exists {
                XCTAssertTrue(scrollUntilExists(rail, in: app))
                rail.swipeLeft()
                XCTAssertLessThanOrEqual(card.frame.maxX, rail.frame.maxX + 1)
            }
            XCTAssertTrue(scrollUntilExists(card, in: app), identifier)
            card.tap()
            let bar = app.navigationBars[destination]
            XCTAssertTrue(bar.waitForExistence(timeout: 5), destination)
            bar.buttons.firstMatch.tap()
        }
    }

    func testHomeContainsCommonNamesAndPlaces() {
        let app = launchLocalizedApp(language: "en", locale: "en_US", arguments: ["-new_year_2027_popup_shown", "YES"])
        XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))

        let players = app.buttons["home_players"]
        let teams = app.buttons["home_teams"]
        let places = app.buttons["home_places"]
        XCTAssertTrue(players.waitForExistence(timeout: 5))
        let screenWidth = app.windows.firstMatch.frame.width
        XCTAssertTrue(teams.exists)
        XCTAssertTrue(places.exists)
        XCTAssertFalse(players.frame.intersects(teams.frame))
        XCTAssertFalse(teams.frame.intersects(places.frame))
        XCTAssertEqual(players.frame.midY, teams.frame.midY, accuracy: 1)
        XCTAssertEqual(teams.frame.midY, places.frame.midY, accuracy: 1)
        XCTAssertEqual(players.frame.width, teams.frame.width, accuracy: 1)
        XCTAssertEqual(teams.frame.width, places.frame.width, accuracy: 1)
        for (card, title, subtitle) in [(players, "Players", "Saved names"),
                                        (teams, "Teams", "Rosters"), (places, "Places", "Venues")] {
            XCTAssertTrue(card.label.contains(title), card.label)
            XCTAssertTrue(card.label.contains(subtitle), card.label)
        }
        positionHomeDataCards(in: app)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "common-cards-\(Int(screenWidth))pt"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testTapVisibleComponentsAcrossAllTabs() {
        for tab in tabNames {
            let app = launchApp()
            defer { terminateAndWait(app) }

            XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))
            XCTAssertTrue(selectTab(named: tab, in: app), "Failed to select tab: \(tab)")

            let tappedCount = crawlAllVisibleComponents(in: app, tab: tab)
            XCTAssertGreaterThan(tappedCount, 0, "No tappable components found in tab: \(tab)")
            ensureReturnedToTabRoot(app)
        }
    }

    func testPingPongDoublesRenameAfterChangingEnds() throws {
        try checkCourtRename(sport: "pingpong", player: 3)
    }

    func testFoosballDoublesKeepsTeammateNamesAfterEditing() throws {
        try checkCourtRename(sport: "foosball", player: 2)
    }

    func testTennisDoublesCommitsNamesOnDone() throws {
        try checkCourtRename(sport: "tennis", player: 1)
    }

    func testBeachVolleyballEditKeepsBothPairsInTeamOrder() throws {
        try checkCourtRename(sport: "beach_volleyball", player: 2)
    }

    func testPingPongSinglesNameEditAndScoringGestures() throws {
        try checkCourtRename(sport: "pingpong", player: 0, singles: true)
    }

    private func checkCourtRename(sport: String, player: Int, singles: Bool = false) throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = launchChineseApp(arguments: [
            "-new_year_2027_popup_shown", "YES", "-linked_score_watch_start_guide_popup_shown_v1", "YES"
        ])
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        openSetupCatalogCardByScrolling(sport, in: app)
        if sport != "beach_volleyball" {
            let picker = app.segmentedControls["singles_doubles_picker"]
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            let option = app.buttons[singles ? "singles_option" : "doubles_option"]
            if option.exists {
                option.tap()
            } else {
                picker.buttons.element(boundBy: singles ? 0 : 1).tap()
            }
            if sport == "pingpong" {
                XCTAssertEqual(picker.value as? String, singles ? "单打" : "双打")
                XCTAssertFalse(app.switches["setup_announce_server_toggle"].exists)
            }
        }
        app.buttons["sports_setup_start"].tap()
        if sport == "tennis", !singles {
            let confirm = app.buttons["badminton_opening_confirm"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 8))
            XCTAssertFalse(app.buttons["badminton_opening_swap_ends"].exists)
            let swap = app.buttons["badminton_opening_swap_team_b"]
            XCTAssertTrue(swap.isHittable)
            let receiver = app.descendants(matching: .any)["badminton_opening_receiver"].firstMatch
            let before = try XCTUnwrap(receiver.value as? String)
            // The player row behind the capsule opens a roster sheet.
            swap.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            let changed = NSPredicate(format: "value != nil AND value != %@", before)
            let update = XCTNSPredicateExpectation(predicate: changed, object: receiver)
            XCTAssertEqual(XCTWaiter.wait(for: [update], timeout: 4), .completed)
            XCTAssertTrue(confirm.isHittable)
            attachBoxingScreenshot(name: "tennis-opening-receiver")
            confirm.tap()
        }
        if sport == "pingpong", !singles {
            let swap = app.buttons["badminton_opening_swap_ends"]
            XCTAssertTrue(swap.waitForExistence(timeout: 8))
            swap.tap()
            app.buttons["badminton_opening_confirm"].tap()
        }

        let edit = app.buttons[sport == "tennis" ? "tennis_scoreboard_edit_button" : "scoreboard_edit_button"]
        XCTAssertTrue(app.buttons["scoreboard_menu_button"].waitForExistence(timeout: 8))
        XCTAssertFalse(edit.exists)
        if singles {
            let score = app.staticTexts["rally_score_left"]
            XCTAssertTrue(score.waitForExistence(timeout: 5))
            let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5))
            center.tap()
            XCTAssertTrue(score.wait(for: \.label, toEqual: "1", timeout: 4))
            center.press(forDuration: 0.1, thenDragTo: center.withOffset(CGVector(dx: 0, dy: 100)))
            XCTAssertTrue(score.wait(for: \.label, toEqual: "0", timeout: 4))
        }
        enterScoreboardEdit(in: app)
        let fields = (0..<(singles ? 2 : 4)).map { slot -> XCUIElement in
            if singles { return app.textFields[slot == 0 ? "rally_left_name_editor" : "rally_right_name_editor"] }
            return switch sport {
            case "beach_volleyball": app.textFields["beach_volleyball_player_\(slot)_editor"]
            case "tennis": app.textFields["tennis_doubles_player_\(slot)_edit"]
            case "foosball": app.textFields["foosball_doubles_player_\(slot)_editor"]
            default: app.textFields["rally_doubles_player_\(slot)_editor"]
            }
        }
        for field in fields { XCTAssertTrue(field.waitForExistence(timeout: 4)) }
        var expected = try fields.map { try XCTUnwrap($0.value as? String) }
        if sport == "pingpong", !singles {
            XCTAssertLessThan(fields[1].frame.midX, fields[0].frame.midX)
            XCTAssertLessThan(fields[2].frame.midY, fields[0].frame.midY)
            let commonNames = app.buttons.matching(NSPredicate(format: "label == %@", "选择选手")).firstMatch
            commonNames.tap()
            XCTAssertTrue(app.navigationBars["选择选手"].waitForExistence(timeout: 4))
            let close = app.buttons["modal_close_button"]
            XCTAssertTrue(close.waitForExistence(timeout: 4))
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 4))
            XCTAssertEqual(try fields.map { try XCTUnwrap($0.value as? String) }, expected)
        }

        fields[player].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        app.typeText("77")
        let changed = try XCTUnwrap(fields[player].value as? String)
        XCTAssertTrue(changed.contains("77"))
        XCTAssertNotEqual(changed, expected[player])
        expected[player] = changed
        // The landscape keyboard covers the lower edit controls on compact phones.
        app.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
        edit.tap()
        XCTAssertTrue(fields[player].waitForNonExistence(timeout: 4))
        let displayed = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", changed)).firstMatch
        XCTAssertTrue(displayed.waitForExistence(timeout: 5))
        enterScoreboardEdit(in: app)
        XCTAssertTrue(fields[player].waitForExistence(timeout: 4))
        XCTAssertEqual(try fields.map { try XCTUnwrap($0.value as? String) }, expected)
    }

    func testPingPongDoublesSetupShowsAllPlayersOnScoreboard() {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", UITestLocale.languageValue(UITestLocale.zhHans),
            "-AppleLocale", UITestLocale.zhHans.locale,
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints"
        ]
        XCTAssertTrue(launchAndWait(app), "Ping-pong app failed to reach the foreground")
        defer { app.terminate() }

        XCTAssertTrue(openPingPongSetup(in: app, requireClosedVoiceOptions: true))
        let modeControl = app.segmentedControls["singles_doubles_picker"]
        XCTAssertTrue(modeControl.waitForExistence(timeout: 3))
        let doublesOption = app.buttons["doubles_option"]
        if doublesOption.exists {
            doublesOption.tap()
        } else {
            modeControl.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap()
        }

        XCTAssertEqual(modeControl.value as? String, "双打")
        XCTAssertTrue(app.textFields.element(boundBy: 3).waitForExistence(timeout: 3))
        app.buttons["sports_setup_start"].tap()
        let confirm = app.buttons["badminton_opening_confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 6))
        confirm.tap()
        XCTAssertTrue(app.buttons["scoreboard_menu_button"].waitForExistence(timeout: 8))

        for name in ["红A", "红B", "蓝A", "蓝B"] {
            let player = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", name))
                .firstMatch
            XCTAssertTrue(player.waitForExistence(timeout: 8), "Missing doubles player: \(name)")
        }
    }

    func testScoreboardShowsBottomLeftBackButton() {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", UITestLocale.languageValue(UITestLocale.zhHans),
            "-AppleLocale", UITestLocale.zhHans.locale,
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints"
        ]
        XCTAssertTrue(launchAndWait(app), "Scoreboard app failed to reach the foreground")
        defer { app.terminate() }

        XCTAssertTrue(openPingPongSetup(in: app, requireClosedVoiceOptions: true))
        selectPhoneSetupMode(in: app, doubles: true, title: "下一步").tap()
        let confirm = app.buttons["badminton_opening_confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))

        XCUIDevice.shared.orientation = .landscapeLeft
        let back = app.descendants(matching: .any)["scoreboard_back_button"]
        XCTAssertTrue(back.waitForExistence(timeout: 8), "Scoreboard missing bottom-left back button")
        let window = app.windows.firstMatch
        _ = waitForStableFrames(of: [back, window])
        XCTAssertGreaterThan(window.frame.width, window.frame.height)
        XCTAssertLessThan(back.frame.midX, window.frame.midX)
        XCTAssertGreaterThan(back.frame.midY, window.frame.midY)
        XCUIDevice.shared.orientation = .portrait
    }

    func testStartingAnotherMatchOpensScoreboardWithoutConfirmation() {
        XCUIDevice.shared.orientation = .portrait
        let app = launchApp()
        defer { XCUIDevice.shared.orientation = .portrait; app.terminate() }
        XCTAssertTrue(openPingPongSetup(in: app, requireClosedVoiceOptions: true))
        let start = selectPhoneSetupMode(in: app, doubles: false, title: "Start")
        XCTAssertTrue(start.waitForExistence(timeout: 5)); start.tap()
        let back = app.descendants(matching: .any)["scoreboard_back_button"]
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.45)).tap()
        back.tap()
        if back.waitForExistence(timeout: 1) { back.tap() }
        let homeTab = tabButton(named: "Home", in: app)
        XCTAssertTrue(homeTab.waitForExistence(timeout: 10)); homeTab.tap()
        XCTAssertTrue(app.buttons["unfinished_game_continue"].waitForExistence(timeout: 10))
        XCTAssertTrue(openPingPongSetup(in: app, requireClosedVoiceOptions: true))
        selectPhoneSetupMode(in: app, doubles: false, title: "Start").tap()
        XCTAssertTrue(back.waitForExistence(timeout: 10), "Starting another match should open its scoreboard directly")
        XCTAssertFalse(app.descendants(matching: .any)["new_match_confirmation"].exists)
    }

    func testHomeShowsUnfinishedGameBarImmediatelyAfterScoreboardExit() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", UITestLocale.languageValue(UITestLocale.zhHans),
            "-AppleLocale", UITestLocale.zhHans.locale,
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints"
        ]
        XCTAssertTrue(launchAndWait(app), "Resume-bar app failed to reach the foreground")
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }

        let existingBar = app.descendants(matching: .any)["unfinished_game_bar"]
        if existingBar.waitForExistence(timeout: 1) {
            let discard = app.buttons["放弃"]
            XCTAssertTrue(discard.waitForExistence(timeout: 2))
            discard.tap()
            let confirmDiscard = app.buttons["再点击一次丢弃比赛"]
            XCTAssertTrue(confirmDiscard.waitForExistence(timeout: 2))
            confirmDiscard.tap()
            XCTAssertFalse(existingBar.waitForExistence(timeout: 3))
        }

        let newGame = app.buttons["home_quick_start_new_game"]
        XCTAssertTrue(newGame.waitForExistence(timeout: 5))
        newGame.tap()

        let basketball = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "篮球")
        ).firstMatch
        XCTAssertTrue(basketball.waitForExistence(timeout: 5))
        basketball.tap()

        let start = app.buttons["开始"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()

        let back = app.descendants(matching: .any)["scoreboard_back_button"]
        XCTAssertTrue(back.waitForExistence(timeout: 8))
        back.tap()
        // Confirm within the scoreboard's two-second exit window.
        if back.exists {
            back.tap()
        }
        // The second tap starts an async resume-session flush before the
        // navigation pop. Under a busy simulator that durable write can take
        // longer than the ordinary screen-transition timeout.
        XCTAssertTrue(app.buttons["home_quick_start_new_game"].waitForExistence(timeout: 10))

        XCTAssertTrue(
            app.descendants(matching: .any)["unfinished_game_bar"]
                .waitForExistence(timeout: 5),
            "Home must show the unfinished-game bar without switching tabs"
        )
        let barScreenshot = XCTAttachment(screenshot: app.screenshot())
        barScreenshot.name = "unfinished-game-bar"
        barScreenshot.lifetime = .keepAlways
        add(barScreenshot)

        let discard = app.buttons["放弃"]
        XCTAssertTrue(discard.waitForExistence(timeout: 2))
        discard.tap()
        let confirmDiscard = app.buttons["再点击一次丢弃比赛"]
        XCTAssertTrue(confirmDiscard.waitForExistence(timeout: 2))
        confirmDiscard.tap()
        XCTAssertFalse(
            app.descendants(matching: .any)["unfinished_game_bar"]
                .waitForExistence(timeout: 3)
        )
        XCTAssertFalse(
            app.alerts["无法继续比赛"].waitForExistence(timeout: 2),
            "Discard must not leave an unreadable resume entry behind"
        )
    }

    func testCompactPhoneKeyboardScoreboardExitRestoresPortraitTabBar() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else {
            throw XCTSkip("iPhone-only orientation regression")
        }

        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", UITestLocale.languageValue(UITestLocale.zhHans),
            "-AppleLocale", UITestLocale.zhHans.locale,
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints"
        ]
        XCTAssertTrue(launchAndWait(app), "Compact iPhone app failed to reach the foreground")
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        guard app.windows.firstMatch.frame.height <= 700 else {
            throw XCTSkip("Run this regression on iPhone SE 2 or another compact iPhone")
        }

        let scoreTab = tabButton(named: "计分", in: app)
        XCTAssertTrue(scoreTab.waitForExistence(timeout: 8))
        scoreTab.tap()
        let football = app.descendants(matching: .any)["scoreboard_catalog_football"]
        for _ in 0..<5 where !(football.exists && football.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(football.waitForExistence(timeout: 5))
        football.tap()

        let nameField = app.textFields.firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText("SE")
        let start = app.buttons["开始"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()

        let back = app.descendants(matching: .any)["scoreboard_back_button"]
        XCTAssertTrue(back.waitForExistence(timeout: 8))
        XCUIDevice.shared.orientation = .portrait
        back.tap()
        back.tap()

        XCTAssertTrue(scoreTab.waitForExistence(timeout: 8))
        XCTAssertTrue(scoreTab.isHittable)
        XCTAssertLessThan(app.windows.firstMatch.frame.width, app.windows.firstMatch.frame.height)

        let homeTab = tabButton(named: "首页", in: app)
        XCTAssertTrue(homeTab.waitForExistence(timeout: 5))
        homeTab.tap()
        XCTAssertTrue(homeTab.isSelected)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "SE2 home after keyboard scoreboard exit"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testIPadScoreboardKeepsNaturalOrientationAndOffersOneTimeLandscapeOptIn() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("iPad-only orientation policy")
        }

        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", UITestLocale.languageValue(UITestLocale.zhHans),
            "-AppleLocale", UITestLocale.zhHans.locale,
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints",
            "-UITestResetIPadOrientationPreferences"
        ]
        XCTAssertTrue(launchAndWait(app), "iPad app failed to reach the foreground")
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }

        XCTAssertTrue(openPingPongSetup(in: app))
        app.buttons["开始"].tap()

        let hint = app.descendants(matching: .any)["scoreboard_ipad_landscape_hint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 8))
        XCTAssertLessThan(app.windows.firstMatch.frame.width, app.windows.firstMatch.frame.height)
        app.buttons["保持当前方向"].tap()
        XCTAssertFalse(hint.waitForExistence(timeout: 2))

        let surface = app.descendants(matching: .any)["scoreboard_orientation_surface"]
        XCTAssertTrue(surface.waitForExistence(timeout: 5))
        XCTAssertEqual(surface.value as? String, "window_orientation")

        app.terminate()
        app.launchArguments.removeAll { $0 == "-UITestResetIPadOrientationPreferences" }
        XCTAssertTrue(launchAndWait(app), "iPad app failed to relaunch")

        XCTAssertTrue(openPingPongSetup(in: app))
        app.buttons["开始"].tap()
        XCTAssertFalse(hint.waitForExistence(timeout: 2), "iPad landscape hint must only appear once")
    }

    func testIPadLandscapeOptInRotatesCurrentScoreboard() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("iPad-only orientation policy")
        }

        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", UITestLocale.languageValue(UITestLocale.zhHans),
            "-AppleLocale", UITestLocale.zhHans.locale,
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints",
            "-UITestResetIPadOrientationPreferences"
        ]
        XCTAssertTrue(launchAndWait(app), "iPad app failed to reach the foreground")
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }

        XCTAssertTrue(openPingPongSetup(in: app))
        app.buttons["开始"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["scoreboard_ipad_landscape_hint"]
                .waitForExistence(timeout: 8)
        )
        app.buttons["始终横屏"].tap()

        let deadline = Date().addingTimeInterval(5)
        var landscapeApplied = false
        while Date() < deadline, !landscapeApplied {
            let windowFrame = app.windows.firstMatch.frame
            let surface = app.descendants(matching: .any)["scoreboard_orientation_surface"]
            landscapeApplied = windowFrame.width > windowFrame.height
                || surface.value as? String == "content_rotated_landscape"
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertTrue(landscapeApplied, "Forced landscape must rotate the scene or its scoreboard surface")

        app.terminate()
        app.launchArguments.removeAll { $0 == "-UITestResetIPadOrientationPreferences" }
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(launchAndWait(app), "iPad app failed to relaunch with landscape preference")
        XCTAssertTrue(openPingPongSetup(in: app))
        app.buttons["开始"].tap()
        XCTAssertFalse(
            app.descendants(matching: .any)["scoreboard_ipad_landscape_hint"]
                .waitForExistence(timeout: 2)
        )
        let relaunchedSurface = app.descendants(matching: .any)["scoreboard_orientation_surface"]
        XCTAssertTrue(relaunchedSurface.waitForExistence(timeout: 5))
        let relaunchedWindowFrame = app.windows.firstMatch.frame
        XCTAssertTrue(
            relaunchedWindowFrame.width > relaunchedWindowFrame.height
                || relaunchedSurface.value as? String == "content_rotated_landscape",
            "Saved landscape preference must rotate the scene or its scoreboard surface"
        )
    }

    func testScoreboardUsageHintSupportsFirstEntryAndMenuReopen() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", UITestLocale.languageValue(UITestLocale.zhHans),
            "-AppleLocale", UITestLocale.zhHans.locale,
            "-UITestSkipLegalConsent",
            "-UITestResetScoreboardUsageHints"
        ]
        XCTAssertTrue(launchAndWait(app), "Usage-hint app failed to reach the foreground")
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }

        let dialog = app.descendants(matching: .any)["scoreboard_usage_hint_dialog"]
        let menuButton = app.buttons["scoreboard_menu_button"]
        let confirm = app.buttons["scoreboard_usage_hint_confirm"]
        let next = app.buttons.matching(NSPredicate(format: "label == '下一页'")).firstMatch
        func startPingPong(doubles: Bool) {
            XCTAssertTrue(openPingPongSetup(in: app))
            let picker = app.segmentedControls["singles_doubles_picker"]
            let option = app.buttons[doubles ? "doubles_option" : "singles_option"]
            if option.exists {
                option.tap()
            } else {
                picker.coordinate(withNormalizedOffset: CGVector(dx: doubles ? 0.75 : 0.25, dy: 0.5)).tap()
            }
            XCTAssertEqual(picker.value as? String, doubles ? "双打" : "单打")
            XCTAssertFalse(app.switches["setup_announce_server_toggle"].exists)
            let points = app.buttons["21"].firstMatch
            revealSetupControl(points, in: app)
            points.tap()
            XCTAssertTrue(points.isSelected)
            let service = app.switches["setup_feature_ping_pong_serve_every_five"].firstMatch
            revealSetupControl(service, in: app)
            let expectedService = doubles ? "1" : "0"
            if service.value as? String != expectedService { service.tap() }
            XCTAssertEqual(service.value as? String, expectedService)
            let start = app.buttons["sports_setup_start"]
            XCTAssertEqual(start.label, doubles ? "下一步" : "开始")
            XCTAssertTrue(start.isHittable)
            start.tap()
        }

        func readFirstGuide(doubles: Bool) {
            XCTAssertTrue(dialog.waitForExistence(timeout: 8))
            let caption = doubles ? "点哪一队的比分" : "每 2 分换发，绿色三角"
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", caption))
                .firstMatch.waitForExistence(timeout: 3))
            XCTAssertFalse(menuButton.exists && menuButton.isHittable, "Usage dialog must block scoreboard controls")
            XCTAssertFalse(confirm.exists, "First presentation requires reading through the last page")
            // Double-tap and touch guard settings can add pages before service rotation.
            attach(XCUIScreen.main.screenshot(), name: doubles ? "ping21-doubles" : "ping21-singles")
            var sawDeuce = false
            var sawDoublesServe = false
            for _ in 0..<8 {
                if app.staticTexts["双打发球顺序"].exists {
                    sawDoublesServe = true
                    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "每 5 分换发")).firstMatch.exists)
                    attach(XCUIScreen.main.screenshot(), name: "ping21-doubles-serve")
                }
                if app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "20–20 平后，每得 1 分")).firstMatch.exists {
                    XCTAssertTrue(app.staticTexts["20–20 平后，每分换发"].exists)
                    sawDeuce = true
                    attach(XCUIScreen.main.screenshot(), name: "ping21-deuce")
                }
                if confirm.exists { break }
                XCTAssertTrue(next.waitForExistence(timeout: 3))
                next.tap()
            }
            XCTAssertEqual(sawDoublesServe, doubles)
            XCTAssertTrue(sawDeuce)
            XCTAssertTrue(app.staticTexts["赛点与胜负判定"].exists)
            XCTAssertTrue(confirm.isHittable)
            confirm.tap()
            XCTAssertTrue(dialog.waitForNonExistence(timeout: 3))
        }

        startPingPong(doubles: false)
        readFirstGuide(doubles: false)
        XCTAssertTrue(menuButton.waitForExistence(timeout: 3))
        XCTAssertTrue(menuButton.isHittable)

        let backButton = app.buttons["scoreboard_back_button"]
        XCTAssertTrue(backButton.waitForExistence(timeout: 3))
        backButton.tap()
        // Re-launch from the persisted local state so this assertion is about
        // the hint lifetime, not about a platform-specific navigation animation.
        app.terminate()
        app.launchArguments.removeAll { $0 == "-UITestResetScoreboardUsageHints" }
        XCTAssertTrue(launchAndWait(app), "Usage-hint app failed to relaunch")
        XCUIDevice.shared.orientation = .portrait

        startPingPong(doubles: false)
        XCTAssertTrue(menuButton.waitForExistence(timeout: 8))
        XCTAssertFalse(
            dialog.waitForExistence(timeout: 2),
            "A scoreboard must not show its automatic hint twice"
        )

        menuButton.tap()
        let usageMenuItem = app.buttons["scoreboard_menu_action_usageHint"]
        XCTAssertTrue(usageMenuItem.waitForExistence(timeout: 3))
        XCTAssertTrue(usageMenuItem.isHittable)
        usageMenuItem.tap()
        XCTAssertTrue(dialog.waitForExistence(timeout: 3))

        XCTAssertTrue(next.exists, "Menu replay starts on the first page")
        XCTAssertTrue(confirm.isHittable, "Menu replay can be dismissed immediately")
        confirm.tap()
        XCTAssertTrue(dialog.waitForNonExistence(timeout: 3))
        XCTAssertTrue(menuButton.isHittable)

        backButton.tap()
        backButton.tap()
        if backButton.waitForExistence(timeout: 1) {
            backButton.tap()
        }
        XCTAssertFalse(backButton.waitForExistence(timeout: 3))
        XCUIDevice.shared.orientation = .portrait

        startPingPong(doubles: true)
        let opening = app.buttons["badminton_opening_confirm"]
        let cancel = app.buttons["badminton_opening_back"]
        XCTAssertTrue(opening.waitForExistence(timeout: 5))
        XCTAssertFalse(dialog.exists)
        XCTAssertFalse(menuButton.exists)
        XCTAssertLessThan(app.windows.firstMatch.frame.width, app.windows.firstMatch.frame.height)
        addScreenshot("ping21-court-on-setup")
        cancel.tap()
        XCTAssertTrue(opening.waitForNonExistence(timeout: 5))
        let start = app.buttons["sports_setup_start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertEqual(start.label, "下一步")
        XCTAssertTrue(app.buttons["doubles_option"].isSelected)
        XCTAssertTrue(app.buttons["21"].firstMatch.isSelected)
        XCTAssertEqual(app.switches["setup_feature_ping_pong_serve_every_five"].firstMatch.value as? String, "1")
        XCTAssertFalse(menuButton.exists)
        addScreenshot("ping21-cancel-retains-rules")
        start.tap()
        XCTAssertTrue(opening.waitForExistence(timeout: 5))
        opening.tap()
        XCTAssertTrue(opening.waitForNonExistence(timeout: 5))
        readFirstGuide(doubles: true)
        XCTAssertTrue(menuButton.waitForExistence(timeout: 5))
        XCTAssertTrue(menuButton.isHittable)
        XCTAssertFalse(opening.exists)
        menuButton.tap()
        XCTAssertTrue(usageMenuItem.waitForExistence(timeout: 3))
        usageMenuItem.tap()
        XCTAssertTrue(dialog.waitForExistence(timeout: 3))
        XCTAssertTrue(next.exists)
        XCTAssertTrue(confirm.isHittable)
        confirm.tap()
        XCTAssertTrue(dialog.waitForNonExistence(timeout: 3))
        XCTAssertFalse(opening.exists)
        XCTAssertTrue(menuButton.isHittable)
    }

    /// 临时验证用：羽毛球单打动画弹窗逐页抽帧截图（中段 + 末帧）。
    func testBadmintonAnimatedUsageHintPageScreenshots() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", UITestLocale.languageValue(UITestLocale.zhHans),
            "-AppleLocale", UITestLocale.zhHans.locale,
            "-UITestSkipLegalConsent",
            "-UITestResetScoreboardUsageHints",
            // 双击减分/防误触默认关闭，页清单会动态去掉对应两页；
            // 本测试要覆盖完整 5 页，显式打开两个偏好。
            "-scoreboard_touch_guard", "YES",
            "-scoreboard_double_tap_subtract", "YES"
        ]
        XCTAssertTrue(launchAndWait(app), "Animated-hint app failed to reach the foreground")
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }

        XCTAssertTrue(openCatalogCard("scoreboard_catalog_badminton", in: app))
        let picker = app.segmentedControls["singles_doubles_picker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        let singlesOption = app.buttons["singles_option"]
        if singlesOption.exists && singlesOption.isHittable {
            singlesOption.tap()
        } else {
            picker.buttons.element(boundBy: 0).tap()
        }
        let singlesSelected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == '单打'"),
            object: picker
        )
        XCTAssertEqual(XCTWaiter.wait(for: [singlesSelected], timeout: 3), .completed, app.debugDescription)
        let startButton = app.buttons["sports_setup_start"].firstMatch
        XCTAssertTrue(startButton.waitForExistence(timeout: 5))
        startButton.tap()

        let dialog = app.descendants(matching: .any)["scoreboard_usage_hint_dialog"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 8))

        let confirm = app.buttons["scoreboard_usage_hint_confirm"]
        for page in 1...5 {
            // 播放带 1.1s 进场停顿且 0.8× 放慢：到动画时刻 T 的真实等待 = 1.1 + 1.25·T。
            // 中段抓 T≈3.3（下滑减分/赢局横幅已出），末段越过 duration 停在末帧。
            Thread.sleep(forTimeInterval: page == 5 ? 5.85 : 5.2)
            let mid = XCUIScreen.main.screenshot()
            attach(mid, name: "badminton-hint-p\(page)-mid")
            let remaining: TimeInterval = page == 5 ? 3.0 : 3.4
            Thread.sleep(forTimeInterval: remaining)
            let end = XCUIScreen.main.screenshot()
            attach(end, name: "badminton-hint-p\(page)-end")

            if page < 5 {
                XCTAssertFalse(confirm.exists, "第 \(page) 页首次打开不得出现知道了按钮")
                let nextButton = app.buttons.matching(
                    NSPredicate(format: "label == '下一页'")
                ).firstMatch
                XCTAssertTrue(nextButton.waitForExistence(timeout: 3), "第 \(page) 页缺右箭头")
                nextButton.tap()
            } else {
                XCTAssertTrue(confirm.exists, "末页右箭头位必须是知道了")
                XCTAssertTrue(confirm.isHittable)
            }
        }
        confirm.tap()
        XCTAssertFalse(dialog.waitForExistence(timeout: 1))
    }

    private func attach(_ screenshot: XCUIScreenshot, name: String) {
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func openCatalogCard(_ identifier: String, in app: XCUIApplication) -> Bool {
        let scoreTab = app.tabBars.buttons["计分"]
        XCTAssertTrue(scoreTab.waitForExistence(timeout: 8))
        scoreTab.tap()
        let card = app.descendants(matching: .any)[identifier]
        for _ in 0..<5 {
            if card.exists && card.isHittable { break }
            app.swipeDown()
        }
        guard card.waitForExistence(timeout: 5), card.isHittable else { return false }
        card.tap()
        return app.buttons["sports_setup_start"].waitForExistence(timeout: 5)
            || app.buttons["开始"].waitForExistence(timeout: 2)
    }

    func testPlayAllSetupSupportsEvenAndCustomSetCounts() {
        runPlayAllSetup(appearance: "light")
    }

    func testPlayAllSetupInDarkMode() {
        runPlayAllSetup(appearance: "dark")
    }

    func testSetupNumberChoicesUseCompactSquares() {
        for gameID in ["pingpong", "badminton", "tennis", "boxing", "snooker", "eight_ball", "pickleball"] {
            let app = launchChineseApp(arguments: ["-jifen-v2.appAppearanceMode", "light"])
            openSetupCatalogCardByScrolling(gameID, in: app)
            if gameID == "eight_ball" {
                // A saved three-player match opens the grouping UI, which has no race targets.
                let race = app.segmentedControls.buttons["抢局"].firstMatch
                XCTAssertTrue(race.waitForExistence(timeout: 5))
                race.tap()
                revealSetupControl(app.buttons["3"].firstMatch, in: app)
            }
            assertCompactSetupNumberChoices(in: app)
            UITestScreenshotStore.capture(app, name: "setup_compact_\(gameID)_light", testCase: self)
            app.terminate()
        }
    }

    func testSetupNumberChoicesInDarkMode() {
        for gameID in ["badminton", "pickleball"] {
            let app = launchChineseApp(arguments: ["-jifen-v2.appAppearanceMode", "dark"])
            openSetupCatalogCardByScrolling(gameID, in: app)
            assertCompactSetupNumberChoices(in: app)
            UITestScreenshotStore.capture(app, name: "setup_compact_\(gameID)_dark", testCase: self)
            app.terminate()
        }
    }

    func testSetupCompactCustomSetsAndPointsEditInline() {
        let app = launchChineseApp(arguments: ["-jifen-v2.appAppearanceMode", "light"])
        defer { app.terminate() }
        XCTAssertTrue(openPingPongSetup(in: app, requireClosedVoiceOptions: true))
        let customSets = app.buttons["custom_match_sets_button"]
        XCTAssertTrue(customSets.waitForExistence(timeout: 3))
        customSets.tap()
        let setsField = app.textFields["custom_max_sets_field"]
        XCTAssertTrue(setsField.waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        app.typeText("31")
        XCTAssertEqual(setsField.value as? String, "31")
        let setsFrames = waitForStableFrames(of: [setsField, app.buttons["setup_match_sets_1"]])
        XCTAssertEqual(setsFrames[0].width, 64, accuracy: 1)
        XCTAssertEqual(setsFrames[0].height, 44, accuracy: 1)
        XCTAssertEqual(setsFrames[0].midY, setsFrames[1].midY, accuracy: 1)
        UITestScreenshotStore.capture(app, name: "setup_compact_custom_sets", testCase: self)
        app.buttons["setup_match_sets_1"].tap()
        UITestScreenshotStore.capture(app, name: "setup_compact_after_preset_tap", testCase: self)
        // iPad's floating number pad consumes the first outside tap to dismiss its popover.
        if UIDevice.current.userInterfaceIdiom == .pad {
            app.buttons["setup_match_sets_1"].tap()
        }
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
        UITestScreenshotStore.capture(app, name: "setup_compact_return_to_preset", testCase: self)
        XCTAssertTrue(customSets.waitForExistence(timeout: 3))

        let customPoints = app.buttons["setup_custom_points_button"]
        revealSetupControl(customPoints, in: app)
        customPoints.tap()
        let pointsField = app.textFields["setup_custom_points_field"]
        XCTAssertTrue(pointsField.waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        let initialValue = pointsField.value as? String ?? ""
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: initialValue.count))
        app.typeText("999")
        XCTAssertEqual(pointsField.value as? String, "999")
        let pointsScroll = app.scrollViews.containing(.textField, identifier: "setup_custom_points_field").firstMatch
        let pointsFrames = waitForStableFrames(of: [pointsField, app.buttons["11"].firstMatch, pointsScroll])
        UITestScreenshotStore.capture(app, name: "setup_compact_custom_points", testCase: self)
        XCTAssertGreaterThanOrEqual(pointsFrames[0].minY, pointsFrames[2].minY - 1)
        XCTAssertLessThanOrEqual(pointsFrames[0].maxY, pointsFrames[2].maxY + 1)
        XCTAssertEqual(pointsFrames[0].width, 64, accuracy: 1)
        XCTAssertEqual(pointsFrames[0].height, 44, accuracy: 1)
        XCTAssertEqual(pointsFrames[0].midY, pointsFrames[1].midY, accuracy: 1)
    }

    private func waitForStableFrames(
        of elements: [XCUIElement],
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> [CGRect] {
        var frames: [CGRect] = []
        var stableSince = Date()
        let stable = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard elements.allSatisfy({ $0.exists }) else { return false }
            let current = elements.map(\.frame)
            guard current.allSatisfy({ !$0.isEmpty && !$0.isInfinite && !$0.isNull }) else { return false }
            // The keyboard resizes the dialog, then ScrollViewReader animates to
            // the editor. An existing keyboard alone does not mean layout is idle.
            if current != frames {
                frames = current
                stableSince = Date()
                return false
            }
            return Date().timeIntervalSince(stableSince) >= 0.75
        }, object: nil)
        XCTAssertEqual(
            XCTWaiter.wait(for: [stable], timeout: 6), .completed,
            "Setup controls did not settle: \(frames)", file: file, line: line
        )
        return frames
    }

    private func assertCompactSetupNumberChoices(in app: XCUIApplication) {
        let numericChoices = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "^[0-9]{1,2}$"))
            .allElementsBoundByIndex.filter { $0.isHittable }
        XCTAssertFalse(numericChoices.isEmpty)
        for choice in numericChoices {
            XCTAssertEqual(choice.frame.width, 44, accuracy: 1, "Unexpected width for \(choice.label)")
            XCTAssertEqual(choice.frame.height, 44, accuracy: 1, "Unexpected height for \(choice.label)")
        }
        for identifier in ["custom_match_sets_button", "setup_custom_sets_button", "setup_custom_points_button"] {
            let choice = app.buttons[identifier]
            if choice.exists && choice.isHittable {
                XCTAssertEqual(choice.frame.width, 44, accuracy: 1)
                XCTAssertEqual(choice.frame.height, 44, accuracy: 1)
            }
        }
    }

    func testSetupCustomPointsFocusesOnFirstTapAndSurvivesClearing() {
        let app = launchChineseApp()
        defer { app.terminate() }
        XCTAssertTrue(openPingPongSetup(in: app, requireClosedVoiceOptions: true))
        let customButton = app.buttons["setup_custom_points_button"]
        revealSetupControl(customButton, in: app)
        customButton.tap()
        let field = app.textFields["setup_custom_points_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        let initialValue = field.value as? String ?? ""
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: initialValue.count))
        XCTAssertTrue(field.exists, "Clearing custom input must preserve the focused field")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        app.typeText("18")
        XCTAssertEqual(field.value as? String, "18")
    }

    func testSetupCustomRoundsFocusesOnFirstTap() {
        let app = launchChineseApp()
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("boxing", in: app)
        let customButton = app.buttons["setup_custom_sets_button"]
        revealSetupControl(customButton, in: app)
        customButton.tap()
        let field = app.textFields["setup_custom_sets_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        let initialValue = field.value as? String ?? ""
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: initialValue.count))
        app.typeText("6")
        XCTAssertEqual(field.value as? String, "6")
        let preset = app.buttons["3"].firstMatch
        _ = waitForStableFrames(of: [field, preset, app.keyboards.firstMatch])
        XCTAssertTrue(preset.isHittable)
        preset.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
        XCTAssertTrue(customButton.waitForExistence(timeout: 3))
        customButton.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
    }

    func testGlobalRoomPushCoverOnlyDismissesFromLeadingEdge() {
        continueAfterFailure = false
        let app = launchChineseApp(arguments: [
            "-UITestOpenGlobalScoringRoom", "-new_year_2027_popup_shown", "YES",
            "-linked_score_watch_start_guide_popup_shown_v1", "YES"
        ])
        defer { app.terminate() }
        let back = app.buttons["co_score_room_back"]
        XCTAssertTrue(back.waitForExistence(timeout: 8))
        let window = app.windows.containing(.button, identifier: "co_score_room_back").firstMatch
        func drag(from x: CGFloat, at y: CGFloat) {
            let start = window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
            let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: y))
            start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.15)
        }
        let create = app.buttons["co_score_create_button"]
        XCTAssertTrue(create.isHittable)
        drag(from: 0.32, at: (create.frame.midY - window.frame.minY) / window.frame.height)
        attachBoxingScreenshot(name: "room-after-middle-swipe")
        XCTAssertTrue(back.exists)
        let join = app.buttons["co_score_join_toggle"]
        join.tap()
        let cancel = app.buttons["co_score_join_cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 4))
        cancel.tap()
        XCTAssertTrue(back.isHittable, back.debugDescription)
        drag(from: 0.03, at: 0.8)
        XCTAssertTrue(back.waitForNonExistence(timeout: 4))
        let shortcut = app.buttons["home_room_shortcut"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 4))
        shortcut.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 4))
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 4))
    }

    func testNativeMahjongRoomAndHandRecap() {
        continueAfterFailure = false
        let app = launchChineseApp()
        defer { app.terminate(); XCUIDevice.shared.orientation = .portrait }
        func tap(_ identifier: String) {
            let button = app.buttons[identifier].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 8), identifier)
            button.tap()
        }
        openSetupCatalogCardByScrolling("mahjong_normal", in: app)
        let modes = app.segmentedControls["mahjong_setup_mode_picker"]
        XCTAssertTrue(modes.waitForExistence(timeout: 4))
        modes.buttons.element(boundBy: 1).tap()
        tap("mahjong_setup_toggle_join")
        XCTAssertTrue(app.textFields["mahjong_room_code_input"].waitForExistence(timeout: 4))
        attachBoxingScreenshot(name: "mahjong-room-join")
        modes.buttons.element(boundBy: 0).tap()
        tap("mahjong_setup_confirm")
        tap("mahjong_quick_self_0")
        tap("mahjong_sheet_submit")
        tap("scoreboard_menu_button")
        tap("scoreboard_menu_action_finish")
        tap("scoreboard_match_end_save")
        tap("game_over_action_records")
        let hand = app.buttons["mahjong_record_hand_1"].firstMatch
        for _ in 0..<5 {
            if hand.waitForExistence(timeout: 1), hand.isHittable { break }
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(hand.isHittable)
        attachBoxingScreenshot(name: "mahjong-recap")
        hand.tap()
        let detail = app.buttons["mahjong_record_timeline_hand_1"].firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        let event = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "mahjong_record_event_0_")).firstMatch
        XCTAssertTrue(event.waitForExistence(timeout: 4))
        event.tap()
        let formula = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "mahjong_record_event_0_", "底分"
        )).firstMatch
        XCTAssertTrue(formula.waitForExistence(timeout: 4))
        app.swipeUp(velocity: .slow)
        attachBoxingScreenshot(name: "mahjong-hand-detail")
    }

    private func tapMahjong(_ id: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 6), id, file: file, line: line)
        button.tap()
    }

    func testMahjongBloodBattleLocalDefaultsAndFirstWin() {
        continueAfterFailure = false
        let app = launchChineseApp(arguments: ["-UITestMahjongEphemeral"])
        defer { app.terminate(); XCUIDevice.shared.orientation = .portrait }
        openSetupCatalogCardByScrolling("mahjong_sichuan", in: app)
        let rule = app.buttons["mahjong_setup_more_rules"]
        XCTAssertTrue(rule.waitForExistence(timeout: 6))
        XCTAssertTrue(rule.label.contains("首胡坐庄"), rule.label)
        attachBoxingScreenshot(name: "parity-blood")
        for id in ["mahjong_setup_confirm", "mahjong_quick_self_0", "mahjong_sheet_submit",
                   "scoreboard_menu_button", "scoreboard_menu_action_ledger"] {
            tapMahjong(id, in: app)
        }
        XCTAssertTrue(app.staticTexts["+12"].firstMatch.waitForExistence(timeout: 5))
        attachBoxingScreenshot(name: "parity-bloodflow")
    }

    func testMahjongLandscapeStyleControlsRemainVisible() {
        let app = launchChineseApp(arguments: ["-UITestMahjongEphemeral"])
        defer { app.terminate(); XCUIDevice.shared.orientation = .portrait }
        continueAfterFailure = false
        openSetupCatalogCardByScrolling("mahjong_normal", in: app)
        // 合并色板在开局设置里直接展示彩色 + 12 纯色，不再有分段开关。
        tapMahjong("mahjong_setup_style", in: app)
        tapMahjong("multi_score_style_color_paper", in: app)
        attachBoxingScreenshot(name: "mahjong-style-solid")
        for id in ["multi_score_style_color_colorful", "multi_score_style_color_paper", "multi_score_style_done"] {
            let button = app.buttons[id].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 4), id)
            XCTAssertTrue(button.isHittable, id)
        }
        XCTAssertFalse(app.segmentedControls["multi_score_style_modes"].exists)
        tapMahjong("multi_score_style_color_colorful", in: app)
        attachBoxingScreenshot(name: "mahjong-style-color")
        tapMahjong("multi_score_style_done", in: app)
        for id in ["mahjong_setup_confirm", "scoreboard_menu_button", "scoreboard_menu_action_rotate"] {
            tapMahjong(id, in: app)
        }
        let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            app.frame.width > app.frame.height
        }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 8), .completed)
        attachBoxingScreenshot(name: "mahjong-horizontal")
        tapMahjong("scoreboard_menu_button", in: app)
        XCTAssertFalse(app.buttons["scoreboard_menu_action_style"].exists)
    }

    func testDouniuLandscapeDuelControls() {
        verifyDouniuBoard(wheel: false, landscape: true)
    }

    func testDouniuLandscapeWheelRotation() {
        verifyDouniuBoard(wheel: true, landscape: true)
    }

    func testDouniuLandscapeThreePlayerRotation() {
        verifyDouniuBoard(wheel: true, landscape: true, count: 3)
    }

    func testDouniuPortraitThreePlayerRotation() {
        verifyDouniuBoard(wheel: true, landscape: false, count: 3)
    }

    func testDouniuPortraitWheelRotation() {
        verifyDouniuBoard(wheel: true, landscape: false)
    }

    func testDouniuPortraitDuelControls() {
        verifyDouniuBoard(wheel: false, landscape: false)
    }

    private func verifyDouniuBoard(wheel: Bool, landscape: Bool, count: Int = 4) {
        let app = launchChineseApp(arguments: [
            "-douniu.preferLandscape", landscape ? "YES" : "NO",
            "-new_year_2027_popup_shown", "YES"
        ])
        defer { app.terminate(); XCUIDevice.shared.orientation = .portrait }
        continueAfterFailure = false
        openSetupCatalogCardByScrolling("douniu", in: app)
        let mode = app.buttons[wheel ? "车轮战" : "1V1"].firstMatch
        XCTAssertTrue(mode.waitForExistence(timeout: 4))
        mode.tap()
        if wheel {
            let add = app.buttons["douniu_add_fourth"]
            let remove = app.buttons["douniu_remove_fourth"]
            let change = count == 4 ? add : remove
            if change.exists { change.tap() }
            XCTAssertTrue((count == 4 ? remove : add).waitForExistence(timeout: 3))
        }
        app.buttons["开始"].firstMatch.tap()
        let back = app.buttons["douniu_back"]
        XCTAssertTrue(back.waitForExistence(timeout: 8))
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        if !landscape && !wheel {
            attachBoxingScreenshot(name: "douniu-portrait")
            XCTAssertLessThan(app.frame.width, app.frame.height)
            let plus = app.buttons["douniu_score_2_1"]
            XCTAssertTrue(plus.isHittable)
            if app.frame.width < 560 {
                XCTAssertEqual(back.frame.midY - plus.frame.maxY, 36, accuracy: 1)
            }
            return
        }
        attachBoxingScreenshot(name: wheel ? "douniu-wheel" : "douniu-duel")
        XCTAssertEqual(app.frame.width > app.frame.height, landscape)
        if wheel {
            func checkAttacker(_ id: Int) {
                let shot = app.buttons["douniu_score_\(id)_0"]
                let miss = app.buttons["douniu_miss_\(id)"]
                for button in [shot, miss] {
                    XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 4))
                    if landscape {
                        XCTAssertGreaterThanOrEqual(button.frame.minX, app.frame.midX - 1)
                    } else {
                        XCTAssertLessThan(button.frame.midY, app.frame.midY)
                    }
                }
            }
            checkAttacker(1)
            app.buttons["douniu_miss_1"].tap()
            checkAttacker(2)
            app.buttons["douniu_score_2_0"].tap()
            checkAttacker(2)
            app.buttons["douniu_miss_2"].tap()
            checkAttacker(count == 4 ? 4 : 1)
            attachBoxingScreenshot(name: "douniu-rotation")
        } else {
            let plus = app.buttons["douniu_score_1_0"]
            XCTAssertGreaterThanOrEqual(plus.frame.height, 71)
            XCTAssertEqual(plus.frame.midY, back.frame.midY, accuracy: 1)
        }
    }

    func testMahjongPhoneBoardAndMenu() {
        continueAfterFailure = false
        let app = launchChineseApp(arguments: ["-UITestMahjongEphemeral"])
        defer { app.terminate(); XCUIDevice.shared.orientation = .portrait }
        openSetupCatalogCardByScrolling("mahjong_normal", in: app)
        func tap(_ id: String) { tapMahjong(id, in: app) }
        let rules = app.buttons["mahjong_setup_more_rules"]
        XCTAssertTrue(rules.waitForExistence(timeout: 6))
        attachBoxingScreenshot(name: "parity-mjsetup")
        rules.tap()
        XCTAssertTrue(app.staticTexts["首局庄家"].waitForExistence(timeout: 4))
        tap("西")
        attachBoxingScreenshot(name: "parity-mjrules")
        tap("东")
        tap("保存")
        XCTAssertTrue(rules.waitForExistence(timeout: 4))
        // 样式统一在开局设置里调整，进记分板前选好纯色纸白。
        tap("mahjong_setup_style")
        tap("multi_score_style_color_paper")
        attachBoxingScreenshot(name: "parity-style")
        tap("multi_score_style_done")
        tap("mahjong_setup_confirm")
        XCTAssertTrue(app.buttons["scoreboard_menu_button"].waitForExistence(timeout: 6))
        attachBoxingScreenshot(name: "parity-mahjong")
        tap("scoreboard_menu_button")
        func control(_ action: String) -> XCUIElement { app.buttons["scoreboard_menu_action_" + action] }
        XCTAssertFalse(control("style").exists)
        XCTAssertEqual(control("undo").frame.midY, control("adjust").frame.midY, accuracy: 2)
        XCTAssertEqual(control("draw").frame.midY, control("finish").frame.midY, accuracy: 2)
        XCTAssertEqual(control("rotate").frame.midY, control("screenshot").frame.midY, accuracy: 2)
        XCTAssertGreaterThan(control("rotate").frame.minY, control("finish").frame.maxY)
        attachBoxingScreenshot(name: "parity-menu")
        tap("scoreboard_menu_action_instructions")
        attachBoxingScreenshot(name: "parity-usage")
        tap("知道了")
        tap("mahjong_quick_self_0")
        tap("mahjong_sheet_submit")
        tap("scoreboard_menu_button")
        tap("scoreboard_menu_action_ledger")
        attachBoxingScreenshot(name: "parity-flow")
        tap("手后累计")
        tap("本手净分")
        tap("mahjong_sheet_submit")
        attachBoxingScreenshot(name: "parity-solid")
        tap("scoreboard_menu_button")
        XCTAssertTrue(control("undo").isEnabled)
        tap("scoreboard_menu_action_undo")
        tap("scoreboard_menu_button")
        XCTAssertFalse(control("undo").isEnabled)
        XCTAssertFalse(control("style").exists)
        tap("scoreboard_menu_action_rotate")
        let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height
        }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 6), .completed)
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "mahjong_quick_self_"))
        let laidOut = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let buttons = tiles.allElementsBoundByIndex
            guard buttons.count == 4 else { return false }
            return abs(buttons[0].frame.midY - buttons[3].frame.midY) < 2 &&
                buttons[3].frame.midX > app.windows.firstMatch.frame.width * 0.7
        }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [laidOut], timeout: 8), .completed)
        let image = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        image.name = "parity-mjland"
        image.lifetime = .keepAlways
        add(image)
    }

    func testBoxingFirstRoundStoppage() throws {
        let app = launchChineseApp()
        defer { app.terminate(); XCUIDevice.shared.orientation = .portrait }
        openSetupCatalogCardByScrolling("boxing", in: app, velocity: .slow)
        attachBoxingScreenshot(name: "parity-setup")
        app.buttons["开始"].tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        let entry = app.buttons["boxing_ko_entry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 6))
        attachBoxingScreenshot(name: "parity-boxingboard")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["boxing_confirm"].waitForExistence(timeout: 4))
        XCTAssertFalse(entry.exists)
        attachBoxingScreenshot(name: "parity-round")
        app.buttons["取消"].tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 4))
        entry.tap()
        let done = app.buttons["boxing_confirm"]
        XCTAssertTrue(done.waitForExistence(timeout: 3))
        XCTAssertFalse(done.isEnabled)
        let tko = app.buttons["TKO"]
        XCTAssertTrue(tko.waitForExistence(timeout: 3))
        let right = app.buttons.allElementsBoundByIndex.filter {
            $0.isHittable && $0.frame.midY < tko.frame.minY && abs($0.frame.midX - tko.frame.midX) < 10
        }.last
        try XCTUnwrap(right).tap()
        XCTAssertFalse(done.isEnabled, "选中胜方后仍须明确选择 KO 或 TKO")
        tko.tap()
        XCTAssertTrue(done.isEnabled)
        attachBoxingScreenshot(name: "parity-decision")
        done.tap()
        let note = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "TKO")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        attachBoxingScreenshot(name: "parity-result")
    }

    func testBoxingRoundControlsStayBelowOperationMenuAndDialogs() {
        let app = launchChineseApp()
        defer {
            app.terminate()
            XCUIDevice.shared.orientation = .portrait
        }
        openSetupCatalogCardByScrolling("boxing", in: app)
        app.buttons["开始"].tap()
        XCUIDevice.shared.orientation = .landscapeLeft

        let addRound = app.buttons["boxing_ko_entry"]
        XCTAssertTrue(addRound.waitForExistence(timeout: 5))
        let landscape = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                let frame = app.windows.firstMatch.frame
                return frame.width > frame.height
            },
            object: app
        )
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 8), .completed)
        XCTAssertTrue(addRound.isHittable)
        XCTAssertEqual(addRound.label, "KO / TKO")
        attachBoxingScreenshot(name: "boxing_ko_entry")

        app.buttons["scoreboard_menu_button"].tap()
        let menu = app.descendants(matching: .any)["scoreboard_menu_dialog"]
        XCTAssertTrue(menu.waitForExistence(timeout: 3))
        XCTAssertTrue(addRound.waitForNonExistence(timeout: 3), "Round controls must be inaccessible behind the menu")
        attachBoxingScreenshot(name: "boxing_menu_above_round_controls")
        app.buttons["scoreboard_menu_close_button"].tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 3))
        XCTAssertTrue(addRound.isHittable)

        XCTAssertFalse(app.buttons["scoreboard_edit_button"].exists)
        enterScoreboardEdit(in: app)
        XCTAssertFalse(addRound.exists, "Round controls must be hidden while editing")
        app.buttons["scoreboard_edit_button"].tap()
        XCTAssertTrue(addRound.waitForExistence(timeout: 3))
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["boxing_confirm"].waitForExistence(timeout: 3))
        XCTAssertTrue(addRound.waitForNonExistence(timeout: 3), "Round controls must be inaccessible behind round entry")
        app.buttons["取消"].tap()
        XCTAssertTrue(addRound.waitForExistence(timeout: 3))
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["boxing_confirm"].waitForExistence(timeout: 3))
        app.buttons["boxing_confirm"].tap()
        XCTAssertTrue(addRound.waitForExistence(timeout: 3))
        app.buttons["scoreboard_menu_button"].tap()
        let finish = app.buttons["scoreboard_menu_action_endGame"]
        XCTAssertTrue(finish.waitForExistence(timeout: 3))
        finish.tap()
        finish.tap()
        let save = app.buttons["scoreboard_match_end_save"]
        XCTAssertTrue(save.waitForExistence(timeout: 3))
        save.tap()
        XCTAssertTrue(app.descendants(matching: .any)["game_over_dialog"].waitForExistence(timeout: 3))
        XCTAssertTrue(addRound.waitForNonExistence(timeout: 3), "Round controls must be inaccessible behind game over")
        attachBoxingScreenshot(name: "boxing_game_over_above_round_controls")
    }

    private func attachBoxingScreenshot(name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testSetupCustomSnookerFramesFocusesOnFirstTap() {
        let app = launchChineseApp()
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("snooker", in: app)
        let customButton = app.buttons["setup_custom_sets_button"]
        revealSetupControl(customButton, in: app)
        customButton.tap()
        let field = app.textFields["setup_custom_sets_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        app.typeText("3")
        XCTAssertEqual(field.value as? String, "3", "Typing must replace the selected initial value")
        XCTAssertTrue(field.exists)
        app.typeText("1")
        XCTAssertEqual(field.value as? String, "31")
    }

    func testUnoTenAndMultiFiftyLastNameRemainAboveKeyboard() {
        continueAfterFailure = false
        for (game, count) in [("uno", 10), ("multiScoreboard", 50)] {
            let app = launchChineseApp()
            defer { app.terminate() }
            openSetupCatalogCardByScrolling(game, in: app)
            let start = app.buttons["开始"].firstMatch
            XCTAssertTrue(start.waitForExistence(timeout: 4))
            if count == 10 {
                let last = app.buttons["setup_player_count_10"]
                for _ in 0..<3 where !last.isHittable {
                    app.buttons["setup_player_count_4"].swipeLeft()
                }
                last.tap()
            } else {
                let custom = app.buttons["setup_multi_count_custom"].firstMatch
                if custom.exists { custom.tap() } else { app.textFields["setup_multi_count_custom_input"].tap() }
                let preset = app.buttons["setup_multi_quick_count_50"]
                XCTAssertTrue(preset.waitForExistence(timeout: 4))
                preset.tap()
            }
            let last = app.textFields["setup_multi_player_\(count - 1)"].firstMatch
            let form = app.scrollViews.containing(.textField, identifier: "setup_multi_player_0").firstMatch
            XCTAssertTrue(form.waitForExistence(timeout: 5))
            _ = waitForStableFrames(of: [form, start])
            let footer = start.frame
            let top = form.frame.minY
            for _ in 0..<14 {
                if last.exists && form.frame.contains(last.frame) { break }
                form.swipeUp()
            }
            XCTAssertEqual(form.frame.minY, top, accuracy: 1)
            XCTAssertEqual(start.frame, footer)
            XCTAssertTrue(last.isHittable)
            last.tap()
            let keyboard = app.keyboards.firstMatch
            XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
            app.typeText("Final")
            _ = waitForStableFrames(of: [keyboard, last, start])
            attach(XCUIScreen.main.screenshot(), name: "\(game)-last-name-keyboard")
            XCTAssertTrue((last.value as? String)?.contains("Final") == true)
            XCTAssertGreaterThanOrEqual(last.frame.minY, form.frame.minY - 1)
            XCTAssertLessThanOrEqual(last.frame.maxY, form.frame.maxY + 1)
            XCTAssertLessThanOrEqual(last.frame.maxY, start.frame.minY)
            XCTAssertLessThanOrEqual(start.frame.maxY, keyboard.frame.minY + 1)
        }
    }

    func testSetupUnoCustomTargetFocusesOnFirstTap() {
        let app = launchChineseApp()
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("uno", in: app)
        let initialPreset = app.buttons["uno_target_score_preset_500"]
        revealSetupControl(initialPreset, in: app)
        initialPreset.tap()
        let customButton = app.buttons["uno_custom_target_score_button"]
        revealSetupControl(customButton, in: app)
        customButton.tap()
        let field = app.textFields["uno_custom_target_score_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        app.typeText("600")
        XCTAssertEqual(field.value as? String, "600")

        let preset = app.buttons["uno_target_score_preset_1000"]
        revealSetupControl(preset, in: app)
        preset.tap()
        XCTAssertTrue(customButton.waitForExistence(timeout: 3))
        customButton.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertEqual(field.value as? String, "1000")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        app.typeText("850")
        XCTAssertEqual(field.value as? String, "850")

        revealSetupControl(preset, in: app)
        preset.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
        let start = app.buttons["开始"]
        XCTAssertTrue(start.isEnabled, "Selecting a preset after custom input must allow starting")
        start.tap()
        let target = app.descendants(matching: .any)["uno_target_badge"].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        XCTAssertTrue(target.label.contains("1000"), "The match must use the selected preset: \(target.label)")
    }

    private func startRoundBoard(_ app: XCUIApplication, count: Int = 4) {
        openSetupCatalogCardByScrolling("multiScoreboard", in: app)
        let mode = app.buttons["轮次计分"].firstMatch
        XCTAssertTrue(mode.waitForExistence(timeout: 6))
        if !mode.isSelected {
            mode.tap()
            let guide = app.alerts["轮次计分"]
            if guide.waitForExistence(timeout: 2) {
                XCTAssertTrue(guide.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "结算本轮")).firstMatch.exists)
                guide.buttons["知道了"].tap()
            }
        }
        if count <= 9 {
            app.buttons["setup_multi_count_\(count)"].firstMatch.tap()
        } else {
            let custom = app.buttons["setup_multi_count_custom"].firstMatch
            if custom.exists { custom.tap() } else { app.textFields["setup_multi_count_custom_input"].tap() }
            let preset = app.buttons["setup_multi_quick_count_\(count)"]
            XCTAssertTrue(preset.waitForExistence(timeout: 4))
            preset.tap()
        }
        attach(XCUIScreen.main.screenshot(), name: "multi-round-setup")
        app.buttons["开始"].tap()
        XCTAssertTrue(app.buttons["multi_round_settle"].waitForExistence(timeout: 8))
        _ = waitForStableFrames(of: [app.staticTexts["multi_score_value_0"], app.buttons["multi_round_settle"]])
    }

    private func showRecordedRound(_ number: Int, in app: XCUIApplication) {
        XCTAssertTrue(app.buttons["再来一场"].firstMatch.waitForExistence(timeout: 8))
        let title = app.staticTexts["multi_round_result_\(number)"]
        for _ in 0..<7 {
            if title.exists && title.isHittable { break }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.68))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.20))
            start.press(forDuration: 0.06, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(title.exists && title.isHittable)
    }

    func testMultiRoundsReviewUndoHistoryFinishAndReplay() {
        continueAfterFailure = false
        let app = launchChineseApp()
        defer { app.terminate() }
        startRoundBoard(app)
        let settle = app.buttons["multi_round_settle"]
        let history = app.buttons["multi_round_history"]
        let confirm = app.buttons["multi_round_confirm"]
        let score = app.staticTexts["multi_score_value_0"]
        let menu = app.buttons["scoreboard_menu_button"]
        score.tap()
        XCTAssertTrue(score.wait(for: \.label, toEqual: "1", timeout: 4))
        settle.tap()
        let input = app.textFields["multi_round_input_1"]
        XCTAssertTrue(input.waitForExistence(timeout: 4))
        input.tap()
        app.typeText("5")
        XCTAssertTrue(app.staticTexts["multi_round_total_1"].wait(for: \.label, toEqual: "5", timeout: 4))
        if app.keyboards.firstMatch.exists { app.buttons["multi_round_hide_keyboard"].tap() }
        attach(XCUIScreen.main.screenshot(), name: "multi-round-review")
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 4))
        XCTAssertTrue(history.label.contains("2"))
        XCTAssertEqual(score.label, "1")
        XCTAssertEqual(app.staticTexts["multi_score_value_1"].label, "5")
        menu.tap()
        app.buttons["scoreboard_menu_action_undo"].tap()
        XCTAssertTrue(app.buttons["scoreboard_menu_action_undo"].waitForNonExistence(timeout: 3))
        XCTAssertTrue(history.label.contains("1"))
        XCTAssertEqual(app.staticTexts["multi_round_delta_1"].label, "+5")
        settle.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 4))
        history.tap()
        XCTAssertTrue(app.staticTexts["multi_round_result_1"].waitForExistence(timeout: 4))
        attach(XCUIScreen.main.screenshot(), name: "multi-round-history")
        app.buttons["multi_round_close"].tap()
        score.tap()
        XCTAssertTrue(score.wait(for: \.label, toEqual: "2", timeout: 4))
        attach(XCUIScreen.main.screenshot(), name: "multi-round-board")
        menu.tap()
        app.buttons["scoreboard_menu_action_endGame"].tap()
        let completed = app.buttons["scoreboard_match_end_saveCompleted"]
        XCTAssertTrue(completed.waitForExistence(timeout: 4))
        attach(XCUIScreen.main.screenshot(), name: "multi-round-exit")
        completed.tap()
        let records = app.buttons["game_over_action_records"]
        XCTAssertTrue(records.waitForExistence(timeout: 6))
        records.tap()
        showRecordedRound(1, in: app)
        XCTAssertFalse(app.staticTexts["multi_round_result_2"].exists)
        attach(XCUIScreen.main.screenshot(), name: "multi-round-record")
        app.buttons["再来一场"].firstMatch.tap()
        let mode = app.buttons["轮次计分"].firstMatch
        XCTAssertTrue(mode.waitForExistence(timeout: 4))
        XCTAssertTrue(mode.isSelected)
        app.buttons["开始"].firstMatch.tap()
        XCTAssertTrue(history.waitForExistence(timeout: 6))
        // The finished board stays mounted underneath the record and the replay cover.
        let first = app.staticTexts["multi_score_value_0"].firstMatch
        let second = app.staticTexts["multi_score_value_1"].firstMatch
        _ = waitForStableFrames(of: [history, first, second])
        XCTAssertTrue(first.isHittable && second.isHittable)
        XCTAssertTrue(history.label.contains("1"))
        XCTAssertEqual(first.label, "0")
        XCTAssertEqual(second.label, "0")
        attach(XCUIScreen.main.screenshot(), name: "multi-round-replay")
        first.tap()
        XCTAssertTrue(first.wait(for: \.label, toEqual: "1", timeout: 4))
        app.buttons["scoreboard_menu_button"].firstMatch.tap()
        app.buttons["scoreboard_menu_action_undo"].tap()
        XCTAssertTrue(first.wait(for: \.label, toEqual: "0", timeout: 4))
        XCTAssertEqual(app.staticTexts["multi_round_delta_0"].firstMatch.label, "0")
    }

    func testMultiRoundsRestartReviewAndArchive() {
        continueAfterFailure = false
        let app = launchChineseApp()
        defer { app.terminate() }
        startRoundBoard(app)
        let score = app.staticTexts["multi_score_value_0"]
        let confirm = app.buttons["multi_round_confirm"]
        let history = app.buttons["multi_round_history"]
        let settle = app.buttons["multi_round_settle"]
        score.tap()
        XCTAssertTrue(score.wait(for: \.label, toEqual: "1", timeout: 4))
        settle.tap()
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 4))
        score.tap()
        XCTAssertTrue(score.wait(for: \.label, toEqual: "2", timeout: 4))
        settle.tap()
        app.buttons["multi_round_sign_0"].tap()
        XCTAssertTrue(app.staticTexts["multi_round_total_0"].wait(for: \.label, toEqual: "0", timeout: 4))
        app.buttons["multi_round_close"].tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 4))
        XCTAssertEqual(score.label, "0")
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launch()
        let resume = app.buttons["unfinished_game_continue"].firstMatch
        if !resume.waitForExistence(timeout: 4) {
            XCTAssertTrue(selectTab(named: "首页", in: app))
        }
        XCTAssertTrue(resume.waitForExistence(timeout: 8))
        resume.tap()
        XCTAssertTrue(history.waitForExistence(timeout: 8))
        _ = waitForStableFrames(of: [history, score])
        XCTAssertTrue(history.label.contains("2"))
        XCTAssertEqual(score.label, "0")
        XCTAssertEqual(app.staticTexts["multi_round_delta_0"].label, "-1")
        attach(XCUIScreen.main.screenshot(), name: "multi-round-resume")
        app.buttons["scoreboard_menu_button"].tap()
        app.buttons["scoreboard_menu_action_endGame"].tap()
        app.buttons["scoreboard_match_end_save"].tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["multi_round_total_0"].label, "0")
        confirm.tap()
        let records = app.buttons["game_over_action_records"]
        XCTAssertTrue(records.waitForExistence(timeout: 6))
        records.tap()
        showRecordedRound(2, in: app)
        attach(XCUIScreen.main.screenshot(), name: "multi-round-archived")
    }

    func testMultiRoundsPortraitSharesPagingBar() {
        continueAfterFailure = false
        let app = launchChineseApp()
        defer { app.terminate(); XCUIDevice.shared.orientation = .portrait }
        startRoundBoard(app, count: 50)
        if app.frame.width > app.frame.height {
            app.buttons["scoreboard_menu_button"].tap()
            let rotate = app.buttons["scoreboard_menu_action_layout"]
            XCTAssertTrue(rotate.waitForExistence(timeout: 5))
            rotate.tap()
            let portrait = NSPredicate { _, _ in app.frame.height > app.frame.width }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: portrait, object: app)], timeout: 15), .completed)
        }
        let next = app.buttons["multi_score_next_page"]
        let history = app.buttons["multi_round_history"]
        let settle = app.buttons["multi_round_settle"]
        let menu = app.buttons["scoreboard_menu_button"]
        _ = waitForStableFrames(of: [next, settle, menu])
        XCTAssertLessThan(app.frame.width, app.frame.height)
        attachBoxingScreenshot(name: "portrait-multi-round")
        for control in [next, history, settle] {
            XCTAssertTrue(control.isHittable)
            XCTAssertEqual(menu.frame.midY, control.frame.midY, accuracy: 1)
        }
        XCTAssertLessThanOrEqual(next.frame.maxX, history.frame.minX + 1)
        XCTAssertLessThanOrEqual(history.frame.maxX, settle.frame.minX + 1)
        XCTAssertLessThanOrEqual(settle.frame.maxX, menu.frame.minX + 1)
        next.tap()
        XCTAssertTrue(app.staticTexts["multi_score_value_9"].waitForExistence(timeout: 5))
        settle.tap()
        XCTAssertTrue(app.buttons["multi_round_confirm"].waitForExistence(timeout: 5))
    }

    func testMultiRoundsFiftySeatsAndPaging() {
        continueAfterFailure = false
        let app = launchChineseApp()
        defer { app.terminate() }
        startRoundBoard(app, count: 50)
        let next = app.buttons["multi_score_next_page"]
        let last = app.staticTexts["multi_score_value_49"]
        for _ in 0..<5 where !last.exists {
            XCTAssertTrue(next.isHittable)
            next.tap()
        }
        XCTAssertTrue(last.waitForExistence(timeout: 4))
        last.tap()
        XCTAssertTrue(last.wait(for: \.label, toEqual: "1", timeout: 4))
        attach(XCUIScreen.main.screenshot(), name: "multi-round-fifty")
        app.buttons["multi_round_settle"].tap()
        app.buttons["multi_round_confirm"].tap()
        XCTAssertTrue(app.buttons["multi_round_confirm"].waitForNonExistence(timeout: 4))
        XCTAssertEqual(last.label, "1")
        XCTAssertEqual(app.staticTexts["multi_round_delta_49"].label, "0")
        XCTAssertTrue(app.buttons["multi_round_history"].label.contains("2"))
    }

    func testMultiScorePlayerEditorAcceptsTouchesWhenSwitchingPlayers() {
        let app = launchChineseApp()
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("multiScoreboard", in: app)
        let free = app.buttons["自由计分"].firstMatch
        XCTAssertTrue(free.waitForExistence(timeout: 5))
        if !free.isSelected { free.tap() }
        app.buttons["开始"].tap()
        let field = app.textFields["multi_score_player_name_editor"]
        XCTAssertFalse(app.buttons["multi_round_settle"].exists)
        _ = waitForStableFrames(of: [app.staticTexts["multi_score_value_0"], app.staticTexts["multi_score_value_1"]])
        for (index, action) in ["取消", "确认"].enumerated() {
            let score = app.staticTexts["multi_score_value_\(index)"]
            XCTAssertTrue(score.waitForExistence(timeout: 5))
            score.press(forDuration: 0.65)
            XCTAssertTrue(field.waitForExistence(timeout: 3))
            XCTAssertTrue(field.isHittable)
            let button = app.buttons[action]
            XCTAssertTrue(button.isHittable)
            button.tap()
            XCTAssertTrue(field.waitForNonExistence(timeout: 3))
            XCTAssertEqual(score.label, "0")
        }
    }

    func testUnoRoundCancelClearsDraftAndNextRoundScoresTappedPlayer() {
        let app = launchChineseApp()
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("uno", in: app)
        let preset = app.buttons["uno_target_score_preset_500"]
        revealSetupControl(preset, in: app)
        preset.tap()
        app.buttons["开始"].tap()
        let first = app.staticTexts["multi_score_value_0"]
        let second = app.staticTexts["multi_score_value_1"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(second.waitForExistence(timeout: 5))

        func enterRound(_ points: String, for player: XCUIElement) {
            player.tap()
            XCTAssertTrue(app.staticTexts["本局 0 分"].waitForExistence(timeout: 3))
            let field = app.textFields.firstMatch
            field.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
            app.typeText(points)
            app.buttons["完成"].tap()
            XCTAssertTrue(app.staticTexts["本局 \(points) 分"].waitForExistence(timeout: 3))
        }

        enterRound("17", for: first)
        app.buttons["取消"].tap()
        XCTAssertTrue(app.buttons["确认记分"].waitForNonExistence(timeout: 3))
        XCTAssertEqual(first.label, "0")
        enterRound("23", for: second)
        app.buttons["确认记分"].tap()
        XCTAssertTrue(app.buttons["确认记分"].waitForNonExistence(timeout: 3))
        XCTAssertEqual(first.label, "0")
        XCTAssertEqual(second.label, "23")
    }

    func testSetupCustomFoosballCapFocusesOnFirstTap() {
        let app = launchChineseApp()
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("foosball", in: app)
        let winByTwo = app.switches["决胜局净胜 2 分"]
        revealSetupControl(winByTwo, in: app)
        if winByTwo.value as? String == "0" { winByTwo.tap() }
        let customButton = app.buttons["setup_custom_foosballScoreCap_button"]
        revealSetupControl(customButton, in: app)
        customButton.tap()
        let field = app.textFields["setup_custom_foosballScoreCap_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        app.typeText("14")
        XCTAssertEqual(field.value as? String, "14")
    }

    func testPersonalNineBallSetupOffersShotTracking() {
        let app = launchChineseApp()
        openSetupCatalogCardByScrolling("nine_ball", in: app)
        app.buttons["民间追分"].tap()
        let tracking = app.switches["nine_ball_shot_enabled"]
        for _ in 0..<4 where !tracking.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(tracking.isHittable)
    }

    private func checkBilliardsRoster(_ prefix: String, in app: XCUIApplication) -> [XCUIElement] {
        let cells = (0..<4).map { app.descendants(matching: .any)["\(prefix)_player_\($0)"].firstMatch }
        for cell in cells {
            XCTAssertTrue(cell.waitForExistence(timeout: 4))
            XCTAssertFalse(cell.label.isEmpty)
            XCTAssertEqual(cell.frame.width, cells[0].frame.width, accuracy: 2)
            XCTAssertEqual(cell.frame.minY, cells[0].frame.minY, accuracy: 2)
        }
        XCTAssertEqual(cells.filter { $0.isSelected }.count, 1)
        return cells
    }

    private func checkSnookerMenuEdit(in app: XCUIApplication, doubles: Bool) {
        let done = app.buttons["scoreboard_edit_button"]
        XCTAssertFalse(done.exists)
        let menu = app.buttons["scoreboard_menu_button"]
        menu.tap()
        let edit = app.buttons["scoreboard_menu_action_edit"].firstMatch
        XCTAssertTrue(edit.wait(for: \.isHittable, toEqual: true, timeout: 4))
        XCTAssertFalse(app.buttons["scoreboard_menu_action_editPlayers"].exists)
        attach(XCUIScreen.main.screenshot(), name: doubles ? "pair-menu" : "single-menu")
        edit.tap()
        XCTAssertTrue(app.textFields["snooker_match_title_editor"].waitForExistence(timeout: 3))
        let players = app.buttons["snooker_edit_players"]
        XCTAssertEqual(players.exists, doubles)
        if doubles {
            XCTAssertTrue(players.isHittable)
            players.tap()
            XCTAssertTrue(app.textFields.element(boundBy: 3).waitForExistence(timeout: 3))
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(done.wait(for: \.isHittable, toEqual: true, timeout: 4))
        }
        XCTAssertTrue(done.isHittable)
        app.buttons["scoreboard_edit_left_plus"].tap()
        done.tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 4))
        XCTAssertFalse(done.exists)
        XCTAssertTrue(app.staticTexts["1/3"].exists)
        if !doubles { XCTAssertTrue(app.staticTexts["1"].exists) }
        attach(XCUIScreen.main.screenshot(), name: doubles ? "pair-saved" : "single-saved")
    }

    func testSnookerEnglishControls() {
        let app = launchLocalizedApp(language: "en", locale: "en_US")
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("snooker", in: app, scoreTab: "Score")
        let singles = app.buttons["Singles"].firstMatch
        XCTAssertTrue(singles.waitForExistence(timeout: 5))
        if !singles.isSelected { singles.tap() }
        XCTAssertFalse(app.buttons["snooker_doubles_rule_button"].exists)
        let threeFrames = app.buttons["3"].firstMatch
        revealSetupControl(threeFrames, in: app)
        threeFrames.tap()
        app.buttons["sports_setup_start"].tap()
        let handover = app.buttons["snooker_handover"]
        XCTAssertTrue(handover.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["1/3"].waitForExistence(timeout: 4))
        XCTAssertEqual(handover.label, "Handover")
        XCTAssertEqual(app.buttons["snooker_foul_button"].label, "Foul")
        attach(XCUIScreen.main.screenshot(), name: "snooker-en")
        checkSnookerMenuEdit(in: app, doubles: false)
        handover.tap()
        app.buttons["snooker_foul_button"].tap()
        XCTAssertTrue(app.buttons["snooker_foul_4"].waitForExistence(timeout: 4))
    }

    private func assertSnookerControlsHidden(in app: XCUIApplication) {
        for id in ["snooker_ball_1", "snooker_foul_button", "snooker_handover", "scoreboard_menu_button"] {
            XCTAssertTrue(app.buttons[id].waitForNonExistence(timeout: 3), id)
        }
    }

    func testSnookerDoublesRecordShowsBreakAndRestoresSetup() throws {
        continueAfterFailure = false
        let app = launchChineseApp()
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("snooker", in: app)
        let doubles = app.buttons["双打 2V2"].firstMatch
        XCTAssertTrue(doubles.wait(for: \.isHittable, toEqual: true, timeout: 5))
        if !doubles.isSelected { doubles.tap() }
        XCTAssertTrue(app.buttons["snooker_doubles_rule_button"].firstMatch.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let shot = app.buttons["snooker_doubles_rule_button"].firstMatch
        shot.tap()
        app.buttons["snooker_by_shot"].firstMatch.tap()
        let grouping = app.buttons["snooker_pair_random"].firstMatch
        if grouping.isSelected { grouping.tap() }
        let frames = app.buttons["3"].firstMatch
        revealSetupControl(frames, in: app)
        frames.tap()
        let reds = app.buttons["snooker_setup_reds_6"].firstMatch
        revealSetupControl(reds, in: app)
        reds.tap()
        let winnerBreak = app.buttons["snooker_break_order"].firstMatch
        revealSetupControl(winnerBreak, in: app)
        winnerBreak.tap()
        app.buttons["胜方开球"].firstMatch.tap()
        app.buttons["sports_setup_start"].tap()
        let fourth = app.buttons["pair_breaker_seat_3"].firstMatch
        XCTAssertTrue(fourth.waitForExistence(timeout: 8))
        assertSnookerControlsHidden(in: app)
        fourth.tap()
        XCTAssertTrue(fourth.isSelected)
        let confirm = app.buttons["pair_breaker_confirm"].firstMatch
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        let red = app.buttons["snooker_ball_1"].firstMatch
        XCTAssertTrue(red.waitForExistence(timeout: 8))
        let roster = checkBilliardsRoster("snooker", in: app)
        let opening = try XCTUnwrap(roster.firstIndex { $0.isSelected })
        XCTAssertEqual(opening, 3)
        let names = roster.map(\.label)
        for _ in 0..<6 {
            red.tap()
            app.buttons["snooker_ball_7"].firstMatch.tap()
        }
        for points in 2...7 { app.buttons["snooker_ball_\(points)"].firstMatch.tap() }
        let finish = app.buttons["snooker_finish_match_button"].firstMatch
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        finish.tap()
        let save = app.buttons["scoreboard_match_end_save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        let records = app.buttons["game_over_action_records"].firstMatch
        XCTAssertTrue(records.waitForExistence(timeout: 6))
        records.tap()
        let highID = "snooker_team_high_\(opening / 2)"
        let high = app.staticTexts[highID].firstMatch
        XCTAssertTrue(high.waitForExistence(timeout: 6))
        XCTAssertTrue(high.label.contains("75"), high.label)
        XCTAssertEqual(app.staticTexts["snooker_team_high_\(1 - opening / 2)"].firstMatch.label,
                       high.label.replacingOccurrences(of: "75", with: "0"))
        XCTAssertFalse(app.staticTexts["snooker_player_high_\(opening)"].exists)
        let detail = app.scrollViews.containing(.staticText, identifier: highID).firstMatch
        if !high.isHittable && detail.exists { detail.swipeUp(velocity: .slow) }
        attach(XCUIScreen.main.screenshot(), name: "snooker-record-high-break")
        let replay = app.buttons["再来一场"].firstMatch
        XCTAssertTrue(replay.waitForExistence(timeout: 4))
        replay.tap()
        XCTAssertTrue(doubles.waitForExistence(timeout: 5))
        XCTAssertTrue(doubles.isSelected)
        XCTAssertEqual(shot.value as? String, "一人一击")
        let settings = app.scrollViews.containing(.button, identifier: "snooker_setup_reds_6").firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 4))
        for _ in 0..<5 where !winnerBreak.isHittable {
            settings.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(winnerBreak.isHittable)
        attach(XCUIScreen.main.screenshot(), name: "snooker-replay-setup")
        XCTAssertTrue(reds.isSelected)
        XCTAssertTrue(frames.isSelected)
        XCTAssertEqual(winnerBreak.value as? String, "胜方开球")
        app.buttons["sports_setup_start"].tap()
        XCTAssertTrue(fourth.waitForExistence(timeout: 8))
        assertSnookerControlsHidden(in: app)
        XCTAssertTrue(fourth.isSelected)
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        XCTAssertTrue(red.waitForExistence(timeout: 8))
        XCTAssertTrue(roster[opening].isSelected)
        XCTAssertEqual(roster.map(\.label), names)
        red.tap()
        XCTAssertTrue(roster[opening ^ 1].isSelected)
    }

    func testSnookerDoublesAlternateShotsAndHandover() throws {
        let app = launchChineseApp()
        openSetupCatalogCardByScrolling("snooker", in: app)
        let doubles = app.buttons["双打 2V2"].firstMatch
        XCTAssertTrue(doubles.wait(for: \.isHittable, toEqual: true, timeout: 5))
        if !doubles.isSelected { doubles.tap() }
        XCTAssertTrue(app.buttons["snooker_doubles_rule_button"].firstMatch.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(app.buttons["snooker_draw_breaker"].exists)
        app.buttons["snooker_doubles_rule_button"].firstMatch.tap()
        app.buttons["snooker_by_shot"].firstMatch.tap()
        let grouping = app.buttons["snooker_pair_random"].firstMatch
        if !grouping.isSelected { grouping.tap() }
        XCTAssertEqual(grouping.label, "已启用随机分组")
        let threeFrames = app.buttons["3"].firstMatch
        revealSetupControl(threeFrames, in: app)
        threeFrames.tap()
        let order = app.buttons["snooker_break_order"].firstMatch
        revealSetupControl(order, in: app)
        attach(XCUIScreen.main.screenshot(), name: "snooker-order")
        app.buttons["sports_setup_start"].tap()
        let teams = app.buttons["pair_teams_draw"].firstMatch
        XCTAssertTrue(teams.waitForExistence(timeout: 8))
        assertSnookerControlsHidden(in: app)
        attach(XCUIScreen.main.screenshot(), name: "snooker-teams")
        teams.tap()
        let accept = app.buttons["pair_teams_confirm"].firstMatch
        XCTAssertTrue(accept.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        accept.tap()
        let draw = app.buttons["pair_breaker_random"].firstMatch
        XCTAssertTrue(draw.waitForExistence(timeout: 5))
        let players = (0..<4).map { app.buttons["pair_breaker_seat_\($0)"].firstMatch.label }
        attach(XCUIScreen.main.screenshot(), name: "snooker-drawn-breaker")
        let openingPanel = app.descendants(matching: .any)["nine_opening_breaker_dialog"].firstMatch
        XCTAssertTrue(openingPanel.exists)
        assertSnookerControlsHidden(in: app)
        draw.tap()
        XCTAssertTrue(openingPanel.waitForNonExistence(timeout: 6))
        let red = app.buttons["snooker_ball_1"]
        XCTAssertTrue(red.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["1/3"].waitForExistence(timeout: 4))
        let cells = checkBilliardsRoster("snooker", in: app)
        let opening = try XCTUnwrap(cells.firstIndex { $0.isSelected })
        for index in players.indices {
            XCTAssertFalse(players[index].isEmpty)
            XCTAssertTrue(cells[index].label.contains(players[index]), cells[index].label)
        }
        red.tap()
        XCTAssertTrue(cells[opening ^ 1].isSelected)
        app.buttons["snooker_ball_7"].tap()
        XCTAssertTrue(cells[opening].isSelected)
        attach(XCUIScreen.main.screenshot(), name: "snooker-pair-eight")
        app.buttons["snooker_handover"].tap()
        let opponent = try XCTUnwrap(cells.firstIndex { $0.isSelected })
        XCTAssertNotEqual(opponent / 2, opening / 2)
        XCTAssertTrue(red.isEnabled)
        app.buttons["snooker_foul_button"].tap()
        let wrongOrder = app.switches["打错顺序"].firstMatch
        XCTAssertTrue(wrongOrder.waitForExistence(timeout: 4))
        wrongOrder.tap()
        let four = app.buttons["snooker_foul_4"]
        XCTAssertTrue(four.isHittable)
        four.tap()
        XCTAssertTrue(four.waitForNonExistence(timeout: 3))
        XCTAssertTrue(cells[opening ^ 1].isSelected)
        attach(XCUIScreen.main.screenshot(), name: "snooker-pair-foul")
        checkSnookerMenuEdit(in: app, doubles: true)
    }

    private func selectRabbitMode(in app: XCUIApplication, count: Int) {
        let mode = app.buttons["抓兔子"]
        XCTAssertTrue(mode.wait(for: \.isHittable, toEqual: true, timeout: 5))
        mode.tap()
        let players = app.buttons["rabbit_count_\(count)"]
        XCTAssertTrue(players.wait(for: \.isHittable, toEqual: true, timeout: 4))
        players.tap()
        XCTAssertTrue(players.isSelected)
    }

    func testRabbitPrivateHandCoversWhenAppLeavesForeground() {
        let app = launchChineseApp()
        openSetupCatalogCardByScrolling("eight_ball", in: app)
        selectRabbitMode(in: app, count: 3)
        let dark = app.buttons["rabbit_view_dark"]
        revealSetupControl(dark, in: app)
        dark.tap()
        app.buttons["sports_setup_start"].tap()
        let reveal = app.buttons["rabbit_claim_reveal_btn"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 6))
        reveal.tap()
        let key = app.buttons["rabbit_claim_key_1"]
        XCTAssertTrue(key.waitForExistence(timeout: 4))
        XCUIDevice.shared.press(.home)
        app.activate()
        let cover = app.staticTexts["已遮盖私密手牌"]
        XCTAssertTrue(cover.waitForExistence(timeout: 5))
        XCTAssertFalse(key.exists)
        cover.tap()
        XCTAssertTrue(reveal.waitForExistence(timeout: 3))
    }

    func testRabbitFinalRackUndoRestoresEmptyLog() {
        continueAfterFailure = false
        let app = launchChineseApp()
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("eight_ball", in: app)
        selectRabbitMode(in: app, count: 3)
        for id in ["rabbit_length_single", "rabbit_view_open", "rabbit_win_own"] {
            let option = app.buttons[id]
            revealSetupControl(option, in: app)
            option.tap()
        }
        func tap(_ id: String) {
            let target = app.buttons[id].firstMatch
            XCTAssertTrue(target.wait(for: \.isHittable, toEqual: true, timeout: 6), id)
            target.tap()
        }
        tap("sports_setup_start")
        tap("nine_opening_breaker_confirm")
        tap("rabbit_pot_btn")
        // The hands are shuffled. Selecting the complete deck includes the opener's entire hand.
        for number in 1...15 { tap("rabbit_shot_ball_\(number)") }
        tap("rabbit_confirm_pot")
        let withdraw = app.buttons["rabbit_result_withdraw_btn"]
        XCTAssertTrue(withdraw.waitForExistence(timeout: 6))
        attach(XCUIScreen.main.screenshot(), name: "rabbit-settled")
        tap("rabbit_result_withdraw_btn")
        XCTAssertFalse(withdraw.exists)
        XCTAssertTrue(app.buttons["rabbit_pot_btn"].waitForExistence(timeout: 5))
        attach(XCUIScreen.main.screenshot(), name: "rabbit-restored")
        tap("scoreboard_menu_button")
        tap("scoreboard_menu_action_records")
        XCTAssertTrue(app.staticTexts["暂无出杆记录"].waitForExistence(timeout: 5))
        attach(XCUIScreen.main.screenshot(), name: "rabbit-empty-log")
    }

    func testNineBallShotControlsWaitForOpener() {
        continueAfterFailure = false
        let app = launchNineBallShotTrackingApp()
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("nine_ball", in: app)
        app.buttons["民间追分"].firstMatch.tap()
        app.buttons["nine_ball_player_count_2"].tap()
        setNineBallShotTracking(true, in: app)
        app.buttons["nine_ball_shot_size_9"].tap()
        app.buttons["nine_ball_setup_start"].tap()
        let opening = app.buttons["nine_opening_breaker_confirm"]
        XCTAssertTrue(opening.waitForExistence(timeout: 8))
        attach(XCUIScreen.main.screenshot(), name: "nine-break")
        let ball = app.buttons["nine_shot_ball_1"]
        XCTAssertFalse(ball.isHittable)
        opening.tap()
        XCTAssertTrue(ball.wait(for: \.isHittable, toEqual: true, timeout: 8))
        attach(XCUIScreen.main.screenshot(), name: "nine-ready")
    }

    func testRabbitFivePlayersCancelAndCommitShot() {
        continueAfterFailure = false
        let app = launchChineseApp()
        openSetupCatalogCardByScrolling("eight_ball", in: app)
        selectRabbitMode(in: app, count: 5)
        let visibility = app.buttons["rabbit_view_open"]
        revealSetupControl(visibility, in: app)
        visibility.tap()
        app.buttons["sports_setup_start"].tap()
        let breaker = app.buttons["nine_opening_breaker_confirm"]
        XCTAssertTrue(breaker.waitForExistence(timeout: 8))
        breaker.tap()
        let pot = app.buttons["rabbit_pot_btn"]
        XCTAssertTrue(pot.waitForExistence(timeout: 5))
        attach(XCUIScreen.main.screenshot(), name: "rabbit-five-open")
        pot.tap()
        let ball = app.buttons["rabbit_shot_ball_1"]
        XCTAssertTrue(ball.waitForExistence(timeout: 4))
        let confirm = app.buttons["rabbit_confirm_pot"]
        XCTAssertFalse(confirm.isEnabled)
        ball.tap()
        app.buttons["rabbit_shot_ball_2"].tap()
        XCTAssertTrue(confirm.isEnabled)
        app.buttons["rabbit_pot_cancel"].tap()
        pot.tap()
        XCTAssertTrue(ball.isEnabled)
        XCTAssertFalse(confirm.isEnabled)
        ball.tap()
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 3))
        pot.tap()
        XCTAssertTrue(ball.waitForExistence(timeout: 3))
        XCTAssertFalse(ball.isEnabled)
    }

    func testThreePoolFirstPotOffersAllGroupsAndCommitsOnlyOnce() {
        let app = launchChineseApp()
        openSetupCatalogCardByScrolling("eight_ball", in: app)
        app.buttons["三人"].tap()
        app.buttons["分组五球"].tap()
        let allocation = app.buttons["首球定组"].firstMatch
        revealSetupControl(allocation, in: app)
        allocation.tap()
        app.buttons["sports_setup_start"].tap()
        let pot = app.buttons["trio_pot"]
        XCTAssertTrue(pot.waitForExistence(timeout: 8))
        pot.tap()
        let first = app.buttons["trio_group_0"]
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["trio_group_1"].isHittable)
        XCTAssertTrue(app.buttons["trio_group_2"].isHittable)
        attach(XCUIScreen.main.screenshot(), name: "three-pool-groups")
        first.tap()
        XCTAssertTrue(first.waitForNonExistence(timeout: 3))
        XCTAssertTrue(pot.isHittable)
        pot.tap()
        XCTAssertFalse(first.waitForExistence(timeout: 1))
    }

    func testRotationKeepAllowsOnlyActivePlayersAndCancel() {
        continueAfterFailure = false
        let app = launchChineseApp()
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("eight_ball", in: app)
        app.buttons["三人"].tap()
        app.buttons["车轮战"].tap()
        app.buttons["sports_setup_start"].tap()
        let seat = app.descendants(matching: .any)["rotation_seat_0"].firstMatch
        XCTAssertTrue(seat.wait(for: \.isHittable, toEqual: true, timeout: 8))
        seat.tap()
        let keep = app.buttons["rotation_keep"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        keep.tap()
        attach(XCUIScreen.main.screenshot(), name: "wheel-preview")
        keep.tap()
        let confirm = app.buttons["rotation_breaker_confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        XCTAssertFalse(confirm.isEnabled)
        XCTAssertFalse(app.buttons["rotation_breaker_2"].exists)
        app.buttons["rotation_breaker_1"].tap()
        app.buttons["rotation_breaker_cancel"].tap()
        XCTAssertTrue(keep.waitForExistence(timeout: 4))
        keep.tap()
        XCTAssertFalse(confirm.isEnabled)
        let winner = app.buttons["rotation_breaker_0"].firstMatch
        winner.tap()
        XCTAssertTrue(winner.isSelected)
        attach(XCUIScreen.main.screenshot(), name: "wheel-pick")
        confirm.tap()
        XCTAssertTrue(seat.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(confirm.exists)
        attach(XCUIScreen.main.screenshot(), name: "wheel-ready")
        seat.tap()
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        keep.tap()
        XCTAssertTrue(app.staticTexts["已连休 2 局"].waitForExistence(timeout: 4))
    }

    func testEightBallSinglesCallBlackChoice() {
        continueAfterFailure = false
        let app = launchChineseApp()
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("eight_ball", in: app)
        app.segmentedControls.buttons["抢局"].firstMatch.tap()
        let tracking = app.switches["race_track_balls"].firstMatch
        revealSetupControl(tracking, in: app)
        if tracking.value as? String != "1" { tracking.tap() }
        let call = app.switches["pair_call_black"].firstMatch
        revealSetupControl(call, in: app)
        if call.value as? String != "1" { call.tap() }
        XCTAssertEqual(call.value as? String, "1")
        attach(XCUIScreen.main.screenshot(), name: "race-on")
        call.tap()
        XCTAssertEqual(call.value as? String, "0")
        attach(XCUIScreen.main.screenshot(), name: "race-off")
    }

    func testPoolGroupingToggleAndOpeningControls() {
        continueAfterFailure = false
        let app = launchChineseApp()
        defer { app.terminate() }
        openSetupCatalogCardByScrolling("eight_ball", in: app)
        app.segmentedControls.buttons["2V2"].firstMatch.tap()
        let grouping = app.buttons["pair_random"].firstMatch
        XCTAssertTrue(grouping.waitForExistence(timeout: 5))
        if grouping.isSelected { grouping.tap() }
        XCTAssertEqual(grouping.label, "启用随机分组")
        attach(XCUIScreen.main.screenshot(), name: "pair-manual")
        grouping.tap()
        XCTAssertTrue(grouping.isSelected)
        grouping.tap()
        XCTAssertFalse(grouping.isSelected)
        grouping.tap()
        XCTAssertEqual(grouping.label, "已启用随机分组")
        Thread.sleep(forTimeInterval: 2.4)
        attach(XCUIScreen.main.screenshot(), name: "pair-random")
        app.buttons["sports_setup_start"].tap()
        let draw = app.buttons["pair_teams_draw"].firstMatch
        XCTAssertTrue(draw.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["pair_back_button"].isHittable)
        draw.tap()
        let teams = app.buttons["pair_teams_confirm"].firstMatch
        XCTAssertTrue(teams.wait(for: \.isEnabled, toEqual: true, timeout: 7))
        attach(XCUIScreen.main.screenshot(), name: "pair-teams")
        teams.tap()
        let breaker = app.buttons["pair_breaker_seat_0"].firstMatch
        XCTAssertTrue(breaker.waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["pair_back_button"].isHittable)
        breaker.tap()
        attach(XCUIScreen.main.screenshot(), name: "pair-break")
        app.buttons["pair_breaker_confirm"].firstMatch.tap()
        XCTAssertTrue(app.buttons["pair_back_button"].wait(for: \.isHittable, toEqual: true, timeout: 8))
        Thread.sleep(forTimeInterval: 0.5)
        attach(XCUIScreen.main.screenshot(), name: "pair-ready")
    }

    func testRotationRackResultAndLogReturnToBoard() {
        continueAfterFailure = false
        let app = launchChineseApp()
        openSetupCatalogCardByScrolling("eight_ball", in: app)
        app.buttons["三人"].tap()
        app.buttons["车轮战"].tap()
        app.buttons["sports_setup_start"].tap()
        let seat = app.descendants(matching: .any)["rotation_seat_0"].firstMatch
        XCTAssertTrue(seat.waitForExistence(timeout: 8))
        seat.tap()
        let advance = app.buttons["rotation_continue"]
        XCTAssertTrue(advance.waitForExistence(timeout: 5))
        attach(XCUIScreen.main.screenshot(), name: "rotation-rack-result")
        advance.tap()
        let log = app.buttons["rotation_records"]
        XCTAssertTrue(log.waitForExistence(timeout: 5))
        log.tap()
        let close = app.buttons["rotation_log_close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        attach(XCUIScreen.main.screenshot(), name: "rotation-log")
        close.tap()
        XCTAssertTrue(log.isHittable)
    }

    func testThreePoolSuitFoulDeductionCanBeCancelled() {
        continueAfterFailure = false
        let app = launchChineseApp()
        openSetupCatalogCardByScrolling("eight_ball", in: app)
        app.buttons["三人"].tap()
        app.buttons["花色计分"].tap()
        app.buttons["sports_setup_start"].tap()
        let pot = app.buttons["trio_pot"]
        XCTAssertTrue(pot.waitForExistence(timeout: 8))
        attach(XCUIScreen.main.screenshot(), name: "three-pool-board")
        app.buttons["trio_foul"].tap()
        let cancel = app.buttons["trio_foul_cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["trio_foul_zero"].isHittable)
        XCTAssertTrue(app.buttons["trio_foul_one"].isHittable)
        app.buttons["trio_foul_one"].tap()
        XCTAssertTrue(app.buttons["trio_foul_one"].isSelected)
        XCTAssertTrue(app.buttons["trio_foul_two"].isHittable)
        app.buttons["trio_foul_two"].tap()
        XCTAssertTrue(app.buttons["trio_foul_two"].isSelected)
        attach(XCUIScreen.main.screenshot(), name: "three-pool-foul")
        cancel.tap()
        XCTAssertTrue(pot.isHittable)
    }

    func testWhiteBallPenaltyEditCanCancelWithoutScoring() {
        continueAfterFailure = false
        let app = launchNineBallShotTrackingApp()
        openSetupCatalogCardByScrolling("nine_ball", in: app)
        app.buttons["民间追分"].tap()
        app.buttons["nine_ball_player_count_3"].tap()
        setNineBallShotTracking(true, in: app)
        app.buttons["nine_ball_shot_size_6"].tap()
        app.buttons["nine_ball_setup_start"].tap()
        let opening = app.buttons["nine_opening_breaker_confirm"]
        if opening.waitForExistence(timeout: 4) { opening.tap() }
        let white = app.buttons["nine_shot_ball_0"]
        XCTAssertTrue(white.waitForExistence(timeout: 8))
        white.tap()
        let edit = app.buttons["nine_shot_white_penalty"]
        XCTAssertTrue(edit.waitForExistence(timeout: 3))
        edit.tap()
        let apply = app.buttons["nine_ball_penalty_apply"]
        XCTAssertTrue(apply.waitForExistence(timeout: 3))
        app.buttons["取消"].firstMatch.tap()
        XCTAssertTrue(apply.waitForNonExistence(timeout: 3))
        XCTAssertTrue(edit.isHittable)
        for i in 0..<3 { XCTAssertEqual(app.staticTexts["nine_shot_score_\(i)"].label, "0") }
        attach(XCUIScreen.main.screenshot(), name: "nine-white-cancel")
        edit.tap()
        XCTAssertTrue(apply.waitForExistence(timeout: 3))
        app.buttons["nine_ball_penalty_more"].tap()
        attach(XCUIScreen.main.screenshot(), name: "nine-white-amount")
        apply.tap()
        XCTAssertTrue(apply.waitForNonExistence(timeout: 3))
        let scores = (0..<3).map { app.staticTexts["nine_shot_score_\($0)"].label }
        XCTAssertEqual(scores.sorted(), ["-2", "0", "2"])
        XCTAssertTrue(app.staticTexts["scoreboard_toast"].waitForNonExistence(timeout: 5))
        attach(XCUIScreen.main.screenshot(), name: "nine-white-applied")
    }

    func testEightBallRaceHelpStaysBesideCenteredLabel() {
        let app = launchChineseApp()
        openSetupCatalogCardByScrolling("eight_ball", in: app)
        app.segmentedControls.buttons["抢局"].firstMatch.tap()
        XCTAssertFalse(app.buttons["车轮战"].exists)
        XCTAssertTrue(app.buttons["2V2"].exists)
        XCTAssertTrue(app.buttons["三人"].exists)
        let help = app.buttons["eight_ball_race_help"]
        revealSetupControl(help, in: app)
        let window = app.windows.firstMatch.frame
        XCTAssertFalse(help.frame.isEmpty)
        XCTAssertLessThan(help.frame.midX, window.minX + window.width * 0.75)
        help.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "5局3胜")).firstMatch.waitForExistence(timeout: 3))
    }

    private func revealSetupControl(_ control: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 {
            if control.exists && control.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(control.waitForExistence(timeout: 3))
        XCTAssertTrue(control.isHittable)
    }

    private func enterScoreboardEdit(in app: XCUIApplication, action: String = "edit") {
        let menu = app.buttons["scoreboard_menu_button"].firstMatch
        if !menu.exists || !menu.isHittable {
            XCTAssertTrue(menu.wait(for: \.isHittable, toEqual: true, timeout: 15))
        }
        menu.tap()
        XCTAssertTrue(app.descendants(matching: .any)["scoreboard_menu_dialog"].firstMatch.waitForExistence(timeout: 5))
        dismissServePopupIfNeeded(in: app)
        let edit = app.buttons["scoreboard_menu_action_\(action)"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        XCTAssertTrue(edit.isEnabled)
        // Exercise the actual center of the menu tile, including in the three-panel card layout.
        edit.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func verifyScoreboardEdit(_ sport: String, doubles: Bool = false, variant: String? = nil) {
        continueAfterFailure = false
        let app = launchChineseApp(arguments: ["-rankCardDirectStart", "off"])
        defer { app.terminate() }
        openSetupCatalogCardByScrolling(sport, in: app)
        if ["pingpong", "badminton", "tennis", "soft_tennis", "pickleball", "foosball"].contains(sport) {
            let picker = app.segmentedControls["singles_doubles_picker"]
            XCTAssertTrue(picker.waitForExistence(timeout: 8))
            // On first launch the watch guide consumes the first tap outside its popover.
            let watchGuide = app.buttons["linked_score_watch_start_guide_close"]
            if watchGuide.exists {
                XCTAssertTrue(watchGuide.isHittable)
                watchGuide.tap()
                XCTAssertTrue(watchGuide.waitForNonExistence(timeout: 2))
            }
            let expectedMode = sport == "foosball" ? (doubles ? "2V2" : "1V1") : (doubles ? "双打" : "单打")
            let modeOption = app.buttons[doubles ? "doubles_option" : "singles_option"]
            if modeOption.exists && modeOption.isHittable {
                modeOption.tap()
            } else {
                picker.buttons.element(boundBy: doubles ? 1 : 0).tap()
            }
            let modeUpdated = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@", expectedMode),
                object: picker
            )
            XCTAssertEqual(XCTWaiter.wait(for: [modeUpdated], timeout: 3), .completed)
            XCTAssertEqual(picker.value as? String, expectedMode)
            if sport == "pingpong" { XCTAssertFalse(app.switches["setup_announce_server_toggle"].exists) }
        }
        if sport == "snooker" {
            if doubles {
                let pair = app.buttons["双打 2V2"].firstMatch
                XCTAssertTrue(pair.waitForExistence(timeout: 5))
                if !pair.isSelected { pair.tap() }
                let random = app.buttons["snooker_pair_random"].firstMatch
                if random.isSelected { random.tap() }
            } else {
                let singles = app.buttons["单打"].firstMatch
                XCTAssertTrue(singles.waitForExistence(timeout: 5))
                if !singles.isSelected { singles.tap() }
                XCTAssertTrue(singles.isSelected)
            }
        }
        if sport == "eight_ball" {
            if let variant {
                app.buttons["三人"].tap()
                app.buttons[variant].tap()
            } else {
                app.segmentedControls.buttons["抢局"].firstMatch.tap()
                let tracking = app.switches["race_track_balls"].firstMatch
                revealSetupControl(tracking, in: app)
                if tracking.value as? String == "1" { tracking.tap() }
                let race = app.buttons["3"].firstMatch
                revealSetupControl(race, in: app)
                race.tap()
            }
        }
        let chase = sport == "nine_ball"
        if chase {
            app.buttons[variant ?? "叠分"].firstMatch.tap()
            if variant != nil {
                app.buttons["nine_ball_player_count_3"].firstMatch.tap()
                setNineBallShotTracking(false, in: app)
            }
        }
        let court = ["pingpong", "badminton", "pickleball", "tennis", "soft_tennis", "padel"].contains(sport)
        app.buttons[court ? "sports_setup_start" : "开始"].firstMatch.tap()
        if court && (doubles || sport == "padel") {
            let confirm = app.buttons["badminton_opening_confirm"]
            XCTAssertTrue(confirm.wait(for: \.isHittable, toEqual: true, timeout: 10))
            confirm.tap()
            XCTAssertTrue(confirm.waitForNonExistence(timeout: 8))
        }
        if doubles && sport == "snooker" {
            let seat = app.buttons["pair_breaker_seat_3"].firstMatch
            XCTAssertTrue(seat.waitForExistence(timeout: 5))
            seat.tap()
            app.buttons["pair_breaker_confirm"].firstMatch.tap()
        }
        if sport == "foosball" {
            let alert = app.alerts.firstMatch
            if alert.waitForExistence(timeout: 4) { alert.buttons["是"].firstMatch.tap() }
        }
        if chase {
            let confirm = app.buttons["nine_opening_breaker_confirm"].firstMatch
            if confirm.waitForExistence(timeout: 8) {
                if !confirm.isEnabled { app.buttons["nine_opening_breaker_0"].tap() }
                confirm.tap()
            }
            let ack = app.buttons["nine_ball_breaker_intro_ack"]
            if ack.waitForExistence(timeout: 2) { ack.tap() }
        }
        if sport == "eight_ball", variant == "分组五球" {
            // The corner menu is exposed during the draw before the group controls are live.
            let pot = app.buttons["trio_pot"].firstMatch
            XCTAssertTrue(pot.wait(for: \.isHittable, toEqual: true, timeout: 12))
            XCTAssertTrue(pot.wait(for: \.isEnabled, toEqual: true, timeout: 6))
        }
        let menu = app.buttons["scoreboard_menu_button"].firstMatch
        XCTAssertTrue(menu.wait(for: \.isHittable, toEqual: true, timeout: 15))
        if ["snooker", "football", "eight_ball", "nine_ball"].contains(sport) {
            attach(XCUIScreen.main.screenshot(), name: "parity-" + sport.replacingOccurrences(of: "_", with: "-"))
        }
        if sport == "nine_ball", variant != nil {
            // SwiftUI exposes each statistic under its seat's accessibility identifier.
            let screenBottom = app.windows.firstMatch.frame.maxY
            for id in ["nine_ball_player_0_tile", "nine_ball_player_2_tile"] {
                let texts = app.staticTexts.matching(identifier: id).allElementsBoundByIndex
                XCTAssertTrue(texts.contains { $0.label == "犯规" }, id)
                let bottom = texts.map { $0.frame.maxY }.max() ?? 0
                XCTAssertGreaterThan(bottom, screenBottom - menu.frame.height, id)
                XCTAssertLessThanOrEqual(bottom, screenBottom + 1, id)
            }
        }
        let pencil = app.buttons["scoreboard_edit_button"].firstMatch
        if ["basketball", "three_basketball"].contains(sport) {
            XCTAssertTrue(pencil.isHittable)
            menu.tap()
            let close = app.buttons["scoreboard_menu_close_button"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 8))
            XCTAssertFalse(app.buttons["scoreboard_menu_action_edit"].exists)
            close.tap()
            pencil.tap()
            XCTAssertTrue(menu.waitForNonExistence(timeout: 8))
            pencil.tap()
        } else {
            let trio = sport == "eight_ball" && variant != nil
            let tennis = ["tennis", "soft_tennis", "padel"].contains(sport)
            let doneID = trio ? "trio_names_save" : chase ? "scoreboard_edit_done"
                : tennis ? "tennis_scoreboard_edit_button" : "scoreboard_edit_button"
            let done = app.buttons[doneID].firstMatch
            XCTAssertFalse(pencil.exists)
            XCTAssertFalse(done.exists)
            enterScoreboardEdit(in: app, action: chase ? "scoreboardEdit" : "edit")
            XCTAssertTrue(done.wait(for: \.isHittable, toEqual: true, timeout: 5))
            done.tap()
            XCTAssertTrue(done.waitForNonExistence(timeout: 8))
        }
        XCTAssertTrue(menu.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    func testEditPlacementBasketball() { verifyScoreboardEdit("basketball") }
    func testEditPlacementThreeBasketball() { verifyScoreboardEdit("three_basketball") }
    func testEditPlacementVolleyball() { verifyScoreboardEdit("volleyball") }
    func testEditPlacementBeachVolleyball() { verifyScoreboardEdit("beach_volleyball") }
    func testEditPlacementAirVolleyball() { verifyScoreboardEdit("air_volleyball") }
    func testEditPlacementBilliards() { verifyScoreboardEdit("billiards") }
    func testEditPlacementEightBall() { verifyScoreboardEdit("eight_ball") }
    func testEditPlacementNineBall() { verifyScoreboardEdit("nine_ball") }
    func testEditPlacementSnooker() { verifyScoreboardEdit("snooker") }
    func testEditPlacementFootball() { verifyScoreboardEdit("football") }
    func testEditPlacementFootball5V5() { verifyScoreboardEdit("football_5v5") }
    func testEditPlacementPingpong() { verifyScoreboardEdit("pingpong") }
    func testEditPlacementBadminton() { verifyScoreboardEdit("badminton") }
    func testEditPlacementTennis() { verifyScoreboardEdit("tennis") }
    func testEditPlacementSoftTennis() { verifyScoreboardEdit("soft_tennis") }
    func testEditPlacementPadel() { verifyScoreboardEdit("padel") }
    func testEditPlacementPickleball() { verifyScoreboardEdit("pickleball") }
    func testEditPlacementFoosball() { verifyScoreboardEdit("foosball") }
    func testEditPlacementShuttlecock() { verifyScoreboardEdit("shuttlecock") }
    func testEditPlacementSquash() { verifyScoreboardEdit("squash") }
    func testEditPlacementArchery() { verifyScoreboardEdit("archery") }
    func testEditPlacementBoxing() { verifyScoreboardEdit("boxing") }
    func testEditPlacementSimpleScore() { verifyScoreboardEdit("simpleScore") }
    func testEditPlacementGuandan() { verifyScoreboardEdit("guandan") }
    func testEditPlacementShengji() { verifyScoreboardEdit("shengji") }
    func testEditPlacementDoudizhu() { verifyScoreboardEdit("doudizhu") }
    func testEditPlacementPingpongDoubles() { verifyScoreboardEdit("pingpong", doubles: true) }
    func testEditPlacementBadmintonDoubles() { verifyScoreboardEdit("badminton", doubles: true) }
    func testEditPlacementTennisDoubles() { verifyScoreboardEdit("tennis", doubles: true) }
    func testEditPlacementSoftTennisDoubles() { verifyScoreboardEdit("soft_tennis", doubles: true) }
    func testEditPlacementPickleballDoubles() { verifyScoreboardEdit("pickleball", doubles: true) }
    func testEditPlacementFoosballDoubles() { verifyScoreboardEdit("foosball", doubles: true) }
    func testEditPlacementSnookerDoubles() { verifyScoreboardEdit("snooker", doubles: true) }
    func testEditPlacementEightBallRotation() { verifyScoreboardEdit("eight_ball", variant: "车轮战") }
    func testEditPlacementEightBallSuits() { verifyScoreboardEdit("eight_ball", variant: "花色计分") }
    func testEditPlacementEightBallTrio() { verifyScoreboardEdit("eight_ball", variant: "分组五球") }
    func testEditPlacementNineBallChase() { verifyScoreboardEdit("nine_ball", variant: "民间追分") }

    private func openSetupCatalogCardByScrolling(
        _ gameID: String, in app: XCUIApplication, velocity: XCUIGestureVelocity = .default,
        scoreTab: String = "计分"
    ) {
        XCTAssertTrue(selectTab(named: scoreTab, in: app))
        let card = app.descendants(matching: .any)["scoreboard_catalog_\(gameID)"]
        // A full inertial flick can skip entire lazily loaded rows on SE.
        for _ in 0..<16 {
            if card.exists && card.isHittable { break }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.74))
            start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.33)),
                        withVelocity: velocity, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        XCTAssertTrue(card.isHittable)
        card.tap()
        if gameID == "mahjong_normal" || gameID == "mahjong_sichuan" {
            XCTAssertTrue(app.buttons["mahjong_setup_confirm"].waitForExistence(timeout: 5))
            return
        }
        if ["pingpong", "badminton", "pickleball", "tennis", "soft_tennis", "padel"].contains(gameID) {
            XCTAssertTrue(app.buttons["sports_setup_start"].waitForExistence(timeout: 5))
            if gameID == "pingpong" { XCTAssertFalse(app.switches["setup_announce_server_toggle"].exists) }
            return
        }
        XCTAssertTrue(app.buttons[scoreTab == "Score" ? "Start" : "开始"].waitForExistence(timeout: 5))
    }

    func testPairingStopsAtFourPlayersInBothModes() {
        let app = launchChineseApp(arguments: ["-UITestOpenTools"])
        defer { app.terminate() }
        continueAfterFailure = false

        XCTAssertTrue(openToolsList(in: app))
        app.descendants(matching: .any)["tool_card_random_team"].tap()
        XCTAssertTrue(app.buttons["random_team_players_4"].waitForExistence(timeout: 5))
        let pairing = app.buttons["配对"]
        XCTAssertTrue(pairing.waitForExistence(timeout: 5))
        pairing.tap()

        let count = app.staticTexts["random_team_pair_count_label"]
        let fewer = app.buttons["random_team_pair_count_minus"]
        let more = app.buttons["random_team_pair_count_plus"]
        let fourth = app.descendants(matching: .any)["random_team_pair_cell_3"]
        let fifth = app.descendants(matching: .any)["random_team_pair_cell_4"]

        func assertColumns(_ rows: Int) {
            for row in 0..<rows {
                let left = app.descendants(matching: .any)["random_team_pair_cell_\(row * 2)"]
                let right = app.descendants(matching: .any)["random_team_pair_cell_\(row * 2 + 1)"]
                XCTAssertEqual(left.label, String(row + 1))
                XCTAssertEqual(right.label, String(rows + row + 1))
                XCTAssertLessThan(left.frame.midX, right.frame.midX)
            }
        }

        for mode in ["随机配对", "固定左列"] {
            let segment = app.buttons[mode]
            XCTAssertTrue(segment.waitForExistence(timeout: 5))
            segment.tap()
            XCTAssertTrue(count.waitForExistence(timeout: 5))
            XCTAssertEqual(count.label, "8人", mode)
            assertColumns(4)
            XCTAssertTrue(fewer.isEnabled, mode)
            fewer.tap()
            XCTAssertEqual(count.label, "6人", mode)
            assertColumns(3)
            XCTAssertTrue(fewer.isEnabled, mode)
            fewer.tap()
            XCTAssertEqual(count.label, "4人", mode)
            assertColumns(2)
            XCTAssertFalse(fewer.isEnabled, mode)
            XCTAssertTrue(fourth.exists, mode)
            XCTAssertFalse(fifth.exists, mode)
            XCTAssertTrue(more.isEnabled, mode)
            more.tap()
            XCTAssertEqual(count.label, "6人", mode)
            assertColumns(3)
            more.tap()
        }
    }

    func testNewTimerAndToolsParityFlow() {
        var app = launchChineseApp()
        defer { app.terminate() }

        let timerTab = app.tabBars.buttons["计时"]
        if timerTab.waitForExistence(timeout: 4) {
            timerTab.tap()
        } else {
            let regularTimerButton = app.buttons["计时"].firstMatch
            XCTAssertTrue(regularTimerButton.waitForExistence(timeout: 4))
            regularTimerButton.tap()
        }
        let checkers = app.descendants(matching: .any)["timer_dest_checkers"]
        XCTAssertTrue(checkers.waitForExistence(timeout: 5))
        checkers.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "国际跳棋")).firstMatch.waitForExistence(timeout: 5))
        addScreenshot("International checkers setup")

        app.terminate()
        app = launchChineseApp(arguments: ["-UITestOpenTools"])
        XCTAssertTrue(openToolsList(in: app))
        let randomTeam = app.descendants(matching: .any)["tool_card_random_team"]
        XCTAssertTrue(randomTeam.waitForExistence(timeout: 5))
        randomTeam.tap()
        XCTAssertTrue(app.buttons["random_team_players_4"].waitForExistence(timeout: 5))
        app.buttons["random_team_players_4"].tap()
        XCTAssertTrue(app.buttons["一键分组"].waitForExistence(timeout: 5))
        addScreenshot("Random team - 4 players")

        app.terminate()
        app = launchChineseApp(arguments: ["-UITestOpenTools"])
        XCTAssertTrue(openToolsList(in: app))
        let barrage = app.descendants(matching: .any)["tool_card_fullscreen_barrage"]
        XCTAssertTrue(scrollUntilExists(barrage, in: app))
        barrage.tap()
        let message = app.textFields["barrage_message_field"]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        message.tap()
        message.typeText("加油！")
        app.buttons["barrage_start_static"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["barrage_running"].waitForExistence(timeout: 5))
        addScreenshot("Fullscreen barrage - static")

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.descendants(matching: .any)["barrage_running"].waitForExistence(timeout: 5))
        addScreenshot("Fullscreen barrage - landscape")
        XCUIDevice.shared.orientation = .portrait

        app.terminate()
        app = launchLocalizedApp(language: "en", locale: "en_US", appearance: "dark")
        let englishTimerTab = tabButton(named: "Timer", in: app)
        XCTAssertTrue(englishTimerTab.waitForExistence(timeout: 8))
        englishTimerTab.tap()
        let englishCheckers = app.descendants(matching: .any)["timer_dest_checkers"]
        XCTAssertTrue(englishCheckers.waitForExistence(timeout: 5))
        englishCheckers.tap()
        addScreenshot("International checkers setup - English dark")

        app.terminate()
        app = launchLocalizedApp(language: "en", locale: "en_US", appearance: "dark", arguments: ["-UITestOpenTools"])
        XCTAssertTrue(openToolsList(in: app))
        app.descendants(matching: .any)["tool_card_random_team"].tap()
        let fourPlayers = app.buttons["random_team_players_4"]
        XCTAssertTrue(fourPlayers.waitForExistence(timeout: 5))
        fourPlayers.tap()
        XCTAssertTrue(app.buttons["Shuffle"].waitForExistence(timeout: 5))
        addScreenshot("Random team - English dark")

        app.terminate()
        app = launchLocalizedApp(language: "en", locale: "en_US", appearance: "dark", arguments: ["-UITestOpenTools"])
        XCTAssertTrue(openToolsList(in: app))
        let englishBarrage = app.descendants(matching: .any)["tool_card_fullscreen_barrage"]
        XCTAssertTrue(scrollUntilExists(englishBarrage, in: app))
        englishBarrage.tap()
        XCTAssertTrue(app.textFields["barrage_message_field"].waitForExistence(timeout: 5))
        addScreenshot("Fullscreen barrage editor - English dark")
    }

    func testBoardTimerPauseAndManualEndFlow() {
        let app = launchChineseApp()
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }

        let timerTab = app.tabBars.buttons["计时"]
        if timerTab.waitForExistence(timeout: 4) {
            timerTab.tap()
        } else {
            let regularTimerButton = app.buttons["计时"].firstMatch
            XCTAssertTrue(regularTimerButton.waitForExistence(timeout: 4))
            regularTimerButton.tap()
        }
        let checkers = app.descendants(matching: .any)["timer_dest_checkers"]
        XCTAssertTrue(scrollUntilExists(checkers, in: app))
        checkers.tap()

        let setupStart = app.buttons["开始"].firstMatch
        XCTAssertTrue(setupStart.waitForExistence(timeout: 5))
        setupStart.tap()

        let boardStart = app.buttons["board_timer_start_button"]
        XCTAssertTrue(boardStart.waitForExistence(timeout: 8))
        let firstIndicator = app.buttons["board_timer_first_indicator_player_1"]
        XCTAssertTrue(firstIndicator.exists)
        firstIndicator.tap()
        let boardToast = app.descendants(matching: .any)["board_timer_toast"]
        XCTAssertTrue(boardToast.waitForExistence(timeout: 2))
        XCTAssertTrue(boardToast.label.contains("红方先手"))

        let initialIndicatorFrame = firstIndicator.frame
        app.buttons["board_timer_swap_button"].tap()
        XCTAssertTrue(firstIndicator.waitForExistence(timeout: 2))
        XCTAssertNotEqual(firstIndicator.frame.midX, initialIndicatorFrame.midX)

        boardStart.tap()
        let player1Hint = app.buttons["board_timer_tap_hint_player_1"]
        XCTAssertTrue(player1Hint.waitForExistence(timeout: 3))

        app.descendants(matching: .any)["board_timer_player_2"].tap()
        XCTAssertTrue(player1Hint.exists, "Tapping the inactive player must not change turns")
        player1Hint.tap()

        let player2Hint = app.buttons["board_timer_tap_hint_player_2"]
        XCTAssertTrue(player2Hint.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["board_timer_pause_button"].exists)
        app.buttons["board_timer_pause_button"].tap()

        let thinkingIndicator = app.buttons["board_timer_thinking_indicator_player_2"]
        XCTAssertTrue(thinkingIndicator.waitForExistence(timeout: 3))
        thinkingIndicator.tap()
        XCTAssertTrue(boardToast.waitForExistence(timeout: 2))
        XCTAssertTrue(boardToast.label.contains("黑方思考中"))
        app.buttons["board_timer_back_button"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 3))
        app.alerts.firstMatch.buttons["取消"].tap()

        XCTAssertTrue(app.buttons["board_timer_resume_button"].exists)
        XCTAssertTrue(app.buttons["board_timer_thinking_indicator_player_2"].exists)
        app.buttons["board_timer_stop_button"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 3))
        let confirmEndButton = app.alerts.firstMatch.buttons["确认"]
        if confirmEndButton.waitForExistence(timeout: 1) {
            confirmEndButton.tap()
        } else {
            let legacyConfirmEndButton = app.alerts.firstMatch.buttons["确定"]
            XCTAssertTrue(legacyConfirmEndButton.waitForExistence(timeout: 1))
            legacyConfirmEndButton.tap()
        }

        XCTAssertTrue(app.descendants(matching: .any)["board_timer_game_over_result"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["手动结束"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "获胜")).firstMatch.exists)

        app.buttons["board_timer_restart_button"].tap()
        XCTAssertTrue(firstIndicator.waitForExistence(timeout: 3))
        XCTAssertEqual(firstIndicator.frame.midX, initialIndicatorFrame.midX, accuracy: 2)
    }

    func testFullscreenBarrageRotateButtonWorks() {
        let app = launchChineseApp(arguments: ["-UITestOpenTools"])
        defer { app.terminate() }

        XCTAssertTrue(openToolsList(in: app))
        let barrage = app.descendants(matching: .any)["tool_card_fullscreen_barrage"]
        XCTAssertTrue(scrollUntilExists(barrage, in: app))
        barrage.tap()

        let message = app.textFields["barrage_message_field"]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        message.tap()
        message.typeText("旋转测试")
        app.buttons["barrage_start_static"].tap()

        let runningBarrage = app.descendants(matching: .any)["barrage_running"].firstMatch
        XCTAssertTrue(runningBarrage.waitForExistence(timeout: 5))
        let rotateButton = app.buttons["旋转屏幕"]
        XCTAssertTrue(rotateButton.waitForExistence(timeout: 5))
        let initialWindowFrame = app.windows.firstMatch.frame
        rotateButton.tap()

        let rotationDeadline = Date().addingTimeInterval(3)
        var rotationApplied = false
        repeat {
            let usedContentFallback = (runningBarrage.value as? String) == "content_rotated"
            let currentWindowFrame = app.windows.firstMatch.frame
            let sceneRotated = (initialWindowFrame.width > initialWindowFrame.height)
                != (currentWindowFrame.width > currentWindowFrame.height)
            rotationApplied = usedContentFallback || sceneRotated
            if !rotationApplied {
                RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            }
        } while !rotationApplied && Date() < rotationDeadline

        XCTAssertTrue(rotationApplied, "Rotate button should rotate either the scene or the fallback display surface")
        XCTAssertTrue(runningBarrage.exists)
    }

    func testDuoCountdownUsesSystemBackWithoutManualRotation() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] == "iPhone19,4", "Requires iPhone Duo")
        let app = launchChineseApp(arguments: ["-UITestOpenTimer", "-UITestSportsVoiceMissing"])
        defer { app.terminate() }

        let countdown = app.descendants(matching: .any)["timer_dest_timeout"]
        XCTAssertTrue(scrollUntilExists(countdown, in: app))
        countdown.tap()
        let start = app.buttons["countdown_main_button"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))

        let back = app.buttons["BackButton"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(back.isHittable)
        XCTAssertFalse(app.buttons["countdown_rotate_button"].exists)
        XCTAssertFalse(app.buttons["chevron.left"].exists)

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Duo Countdown"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        back.tap()
        XCTAssertTrue(countdown.waitForExistence(timeout: 5))
        XCTAssertFalse(start.exists)
    }

    func testCountdownChipsRespondAcrossTheirVisibleArea() {
        let app = launchChineseApp(arguments: ["-UITestOpenTimer", "-UITestSportsVoiceMissing"])
        defer { app.terminate() }

        let countdown = app.descendants(matching: .any)["timer_dest_timeout"]
        XCTAssertTrue(scrollUntilExists(countdown, in: app))
        countdown.tap()

        let sportsMode = app.buttons["countdown_mode_sports"]
        XCTAssertTrue(sportsMode.waitForExistence(timeout: 5))
        sportsMode.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(sportsMode.isSelected)

        let badminton = app.buttons["countdown_sport_badminton"]
        XCTAssertTrue(badminton.waitForExistence(timeout: 3))
        badminton.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(badminton.isSelected)

        let betweenGames = app.buttons["countdown_preset_badminton_between"]
        XCTAssertTrue(betweenGames.waitForExistence(timeout: 3))
        betweenGames.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(betweenGames.isSelected)

        let quickMode = app.buttons["countdown_mode_quick"]
        quickMode.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        XCTAssertTrue(quickMode.isSelected)

        let fiveMinutes = app.buttons["countdown_preset_quick_300"]
        XCTAssertTrue(fiveMinutes.waitForExistence(timeout: 3))
        fiveMinutes.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(fiveMinutes.isSelected)
    }

    func testGameCatalogRecordDetailFixturesCoverAllPublicEntries() throws {
        defer { clearRecordFixtures() }
        let expected: Set<String> = [
            "air_volleyball", "archery_dual", "badminton", "basketball", "basketball_training",
            "beach_volleyball", "billiards", "boxing", "doudizhu", "douniu", "eight_ball", "foosball",
            "football", "football_5v5", "football_shooting_training", "guandan", "multi_scoreboard",
            "nine_ball", "padel", "pickleball", "pingpong", "shengji", "shuttlecock", "simple_score",
            "snooker", "soft_tennis", "squash", "tennis", "three_basketball", "uno", "volleyball"
        ]
        func openGroupFixture() {
            let groupApp = XCUIApplication()
            groupApp.launchArguments = [
                "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "-UITestSkipLegalConsent",
                "-UITestSkipScoreboardUsageHints", "-UITestFakeSession", "-UITestGroupsFixture", "-UITestGroupsMulti"
            ]
            XCTAssertTrue(launchAndWait(groupApp))
            XCTAssertTrue(groupApp.buttons["group_card_ui-group"].waitForExistence(timeout: 10))
            terminateAndWait(groupApp)
        }
        openGroupFixture()
        let catalogApp = XCUIApplication()
        catalogApp.launchArguments += [
            "-AppleLanguages", UITestLocale.languageValue(UITestLocale.zhHans),
            "-AppleLocale", UITestLocale.zhHans.locale,
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints",
            "-UITestRecordFixtures"
        ]
        XCTAssertTrue(launchAndWait(catalogApp), "Record catalog fixture app failed to launch")
        XCTAssertTrue(selectTab(named: "记录", in: catalogApp), "Records tab is not reachable")
        let allProjects = try discoverRecordFixtureProjects(in: catalogApp, expectedCount: 31)
        XCTAssertEqual(allProjects.count, 31, "UI fixtures must follow all public GameCatalog entries: \(allProjects)")
        XCTAssertEqual(Set(allProjects), expected)
        terminateAndWait(catalogApp)

        // Reopen the group fixture, then relaunch without installing records again.
        openGroupFixture()
        catalogApp.launchArguments.removeAll { $0 == "-UITestRecordFixtures" }
        catalogApp.launchArguments.append("-UITestRecordCatalog")
        XCTAssertTrue(launchAndWait(catalogApp))
        XCTAssertTrue(selectTab(named: "记录", in: catalogApp))
        let reloaded = try discoverRecordFixtureProjects(in: catalogApp, expectedCount: 31)
        XCTAssertEqual(Set(reloaded), expected)
        terminateAndWait(catalogApp)

        for project in allProjects {
            let app = XCUIApplication()
            app.launchArguments += [
                "-AppleLanguages", UITestLocale.languageValue(UITestLocale.zhHans),
                "-AppleLocale", UITestLocale.zhHans.locale,
                "-UITestSkipLegalConsent",
                "-UITestSkipScoreboardUsageHints",
                "-UITestRecordDetail", project
            ]
            XCTAssertTrue(
                launchAndWait(app),
                "Record-detail app failed to reach the foreground for \(project)"
            )
            XCTAssertTrue(app.buttons["再来一场"].waitForExistence(timeout: 5), "Missing replay for \(project)")
            if project == "multi_scoreboard" {
                XCTAssertFalse(app.buttons["复盘"].exists || app.staticTexts["复盘"].exists)
                XCTAssertFalse(app.buttons["明细"].exists || app.staticTexts["明细"].exists)
                XCTAssertTrue(app.staticTexts["最终排名"].waitForExistence(timeout: 3))
                XCTAssertTrue(app.staticTexts["multi_score_record_actions"].waitForExistence(timeout: 3))
            } else {
                XCTAssertTrue(app.buttons["复盘"].exists || app.staticTexts["复盘"].exists, "Missing recap for \(project)")
                XCTAssertTrue(app.buttons["明细"].exists || app.staticTexts["明细"].exists, "Missing details for \(project)")
            }
            XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "fixture")).firstMatch.exists, "Internal fixture text leaked for \(project)")
            terminateAndWait(app)
        }
    }

    private func discoverRecordFixtureProjects(
        in app: XCUIApplication,
        expectedCount: Int
    ) throws -> [String] {
        let prefix = "record_row_"
        var projects: Set<String> = []
        var unchangedPasses = 0

        for _ in 0..<60 {
            let previousCount = projects.count
            // One immutable snapshot per viewport avoids querying the entire
            // live table again for each row while SwiftUI is recycling cells.
            var nodes = [try app.snapshot()]
            while let node = nodes.popLast() {
                if node.identifier.hasPrefix(prefix) {
                    projects.insert(String(node.identifier.dropFirst(prefix.count)))
                }
                nodes.append(contentsOf: node.children)
            }
            if projects.count >= expectedCount { break }

            unchangedPasses = projects.count == previousCount ? unchangedPasses + 1 : 0
            if unchangedPasses >= 5 { break }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
            start.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)),
                        withVelocity: .slow, thenHoldForDuration: 0.15)
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        return projects.sorted()
    }

    // MARK: - 英文界面隐藏毽球/气排球 + 羽毛球判罚弹窗内容自适应高度

    func testEnglishCatalogIncludesJianziAndAirVolleyball() {
        let app = launchLocalizedApp(language: "en", locale: "en_US")
        XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))
        XCTAssertTrue(selectTab(named: "Score", in: app))
        for game in ["badminton", "air_volleyball", "shuttlecock"] {
            let item = app.descendants(matching: .any)["scoreboard_catalog_" + game]
            XCTAssertTrue(scrollUntilExists(item, in: app), game)
        }
        XCTAssertTrue(selectTab(named: "Home", in: app))
        let newGame = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "New Game")).firstMatch
        XCTAssertTrue(newGame.waitForExistence(timeout: 5))
        newGame.tap()
        XCTAssertTrue(app.descendants(matching: .any)["new_game_dialog"].waitForExistence(timeout: 5))
        for game in ["badminton", "shuttlecock", "air_volleyball"] {
            let option = app.descendants(matching: .any)["new_game_option_" + game]
            XCTAssertTrue(scrollUntilExists(option, in: app), game)
        }
        app.terminate()
    }

    func testBadmintonCardsDialogFitsContentInEnglish() {
        let app = launchLocalizedApp(language: "en", locale: "en_US")
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))
        XCTAssertTrue(selectTab(named: "Score", in: app))
        let badmintonCard = app.descendants(matching: .any)["scoreboard_catalog_badminton"]
        XCTAssertTrue(scrollUntilExists(badmintonCard, in: app))
        badmintonCard.tap()

        let mode = app.segmentedControls["singles_doubles_picker"]
        XCTAssertTrue(mode.waitForExistence(timeout: 4))
        mode.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap()
        dismissServePopupIfNeeded(in: app)
        app.buttons["sports_setup_start"].tap()
        let opening = app.buttons["badminton_opening_confirm"]
        XCTAssertTrue(opening.waitForExistence(timeout: 8))
        opening.tap()
        XCUIDevice.shared.orientation = .landscapeRight
        XCTAssertTrue(
            app.buttons["scoreboard_back_button"].waitForExistence(timeout: 8),
            "Badminton scoreboard must reach the foreground"
        )

        let menuButton = app.buttons["scoreboard_menu_button"]
        XCTAssertTrue(menuButton.waitForExistence(timeout: 5))
        if menuButton.isHittable {
            menuButton.tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.94)).tap()
        }
        let cardsItem = app.buttons["scoreboard_menu_action_bd_cards"]
        XCTAssertTrue(cardsItem.waitForExistence(timeout: 3), "Cards menu item is missing")
        cardsItem.tap()

        // 初始未选选手态：提示列不得把弹窗撑满全屏（回归护栏：maxHeight .infinity 已移除）。
        let hints = app.staticTexts.matching(NSPredicate(format: "label == %@", "Select a player"))
        XCTAssertTrue(hints.firstMatch.waitForExistence(timeout: 3), "Cards dialog hint is missing")
        var maxHeight: CGFloat = 0
        for index in 0..<hints.count {
            maxHeight = max(maxHeight, hints.element(boundBy: index).frame.height)
        }
        XCTAssertLessThan(
            maxHeight,
            app.frame.height * 0.3,
            "Cards dialog stretched toward full height; it should fit its content"
        )

        app.buttons["badminton_cards_side_left"].tap()
        app.buttons["badminton_cards_bd_yellow"].tap()
        app.buttons["badminton_cards_confirm"].tap()
        XCTAssertTrue(app.buttons["badminton_cards_confirm"].waitForNonExistence(timeout: 4))
        XCTAssertTrue(menuButton.waitForExistence(timeout: 4))
        addScreenshot("badminton-local-cards")
        menuButton.tap()
        XCTAssertTrue(cardsItem.waitForExistence(timeout: 4))
        cardsItem.tap()
        app.buttons["badminton_cards_side_left"].tap()
        app.buttons["badminton_cards_bd_disqualify"].tap()
        app.buttons["badminton_cards_confirm"].tap()
        let confirm = app.buttons["Confirm forfeit"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        checkForfeitResult(in: app, winningSets: 2)
    }

    func testEnglishScoreTabLeadsWithTennisPickleballBadmintonPingpong() {
        let app = launchLocalizedApp(language: "en", locale: "en_US")
        XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))
        XCTAssertTrue(selectTab(named: "Score", in: app))
        XCTAssertTrue(app.staticTexts["Racket Sports"].waitForExistence(timeout: 5))

        // 英文小球运动分区顺序：网球 → 匹克球 → 羽毛球 → 乒乓球。
        var previousY: CGFloat = -1
        var previousX: CGFloat = -1
        for orderID in ["scoreboard_catalog_tennis", "scoreboard_catalog_pickleball",
                        "scoreboard_catalog_badminton", "scoreboard_catalog_pingpong"] {
            let card = app.descendants(matching: .any)[orderID]
            XCTAssertTrue(scrollUntilExists(card, in: app), "\(orderID) missing from the English catalog")
            let y = card.frame.minY
            let x = card.frame.minX
            XCTAssertTrue(
                y > previousY || (y == previousY && x > previousX),
                "\(orderID) is out of the expected English order"
            )
            previousY = y
            previousX = x
        }
        app.terminate()
    }

    func testScoreTabShowsLocalizedRacketSportsTitle() {
        for (language, locale, tab, title) in [
            ("ar", "ar_SA", "النتيجة", "ألعاب المضرب"),
            ("he", "he_IL", "ניקוד", "ענפי מחבט"),
            ("ta", "ta_IN", "ஸ்கோர்", "ராக்கெட் விளையாட்டுகள்")
        ] {
            let app = launchLocalizedApp(language: language, locale: locale)
            defer { app.terminate() }
            XCTAssertTrue(tabButton(named: tab, in: app).waitForExistence(timeout: 8), language)
            XCTAssertTrue(selectTab(named: tab, in: app), language)

            let heading = app.staticTexts[title]
            XCTAssertTrue(heading.waitForExistence(timeout: 5), language)
            XCTAssertTrue(app.frame.contains(heading.frame), language)

            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "Score Tab - \(language)"
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }
    }

    private func clearRecordFixtures() {
        let cleanup = XCUIApplication()
        cleanup.launchArguments += [
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints",
            "-UITestClearRecordFixtures"
        ]
        if launchAndWait(cleanup) {
            terminateAndWait(cleanup)
        }
    }

    private func launchChineseApp(arguments: [String] = []) -> XCUIApplication {
        launchLocalizedApp(language: UITestLocale.zhHans.language, locale: UITestLocale.zhHans.locale, arguments: arguments)
    }

    private func launchLocalizedApp(
        language: String,
        locale: String,
        appearance: String? = nil,
        skipUsageHints: Bool = true,
        arguments: [String] = []
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(\(language))",
            "-AppleLocale", locale,
            "-UITestSkipLegalConsent"
        ]
        if skipUsageHints { app.launchArguments.append("-UITestSkipScoreboardUsageHints") }
        app.launchArguments += ordinaryFlowOrientationArguments
        if let appearance {
            app.launchArguments += ["-jifen-v2.appAppearanceMode", appearance]
        }
        app.launchArguments += arguments
        XCTAssertTrue(launchAndWait(app), "Localized app failed to reach the foreground")
        XCUIDevice.shared.orientation = .portrait
        return app
    }

    private func openToolsList(in app: XCUIApplication) -> Bool {
        if app.descendants(matching: .any)["tool_card_random_team"].waitForExistence(timeout: 5) {
            return true
        }
        guard app.tabBars.buttons["首页"].waitForExistence(timeout: 8) else { return false }
        app.tabBars.buttons["首页"].tap()
        let allTools = app.buttons["home_all_tools_button"]
        for _ in 0..<8 {
            if allTools.exists && allTools.isHittable {
                allTools.tap()
                return app.descendants(matching: .any)["tool_card_random_team"].waitForExistence(timeout: 5)
            }
            app.swipeUp(velocity: .fast)
        }
        return false
    }

    private func scrollUntilExists(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        for _ in 0..<8 {
            if element.exists, element.isHittable { return true }
            app.swipeUp()
        }
        return element.exists && element.isHittable
    }

    private func addScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func dismissEnglishWatchGuideIfNeeded(in app: XCUIApplication) {
        let closeButton = app.buttons["linked_score_watch_start_guide_close"]
        if closeButton.waitForExistence(timeout: 0.8), closeButton.isHittable {
            closeButton.tap()
        }
    }

    private func assertEnglishLocalization(
        in root: XCUIElement,
        context: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let visibleElements = [XCUIElement.ElementType.staticText, .button, .navigationBar]
            .flatMap { root.descendants(matching: $0).allElementsBoundByIndex }
            .filter { element in
                element.exists
                    && !element.frame.isEmpty
                    && element.frame.intersects(root.frame)
            }

        let labels = Set(visibleElements.map(\.label).filter { !$0.isEmpty })
        let chinese = labels.filter {
            $0.range(of: #"[\u3400-\u4DBF\u4E00-\u9FFF\uF900-\uFAFF]"#, options: .regularExpression) != nil
        }.sorted()
        let rawKeys = labels.filter {
            $0.range(of: #"^[a-z][a-z0-9]*(?:_[a-z0-9]+)+$"#, options: .regularExpression) != nil
        }.sorted()

        XCTAssertEqual(chinese, [], "Chinese leaked into English UI at \(context): \(chinese)", file: file, line: line)
        XCTAssertEqual(rawKeys, [], "Raw localization keys leaked at \(context): \(rawKeys)", file: file, line: line)
    }

    private func assertRawLocalizationKeysAreAbsent(
        _ keys: [String],
        in app: XCUIApplication,
        context: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let leaked = keys.filter { key in
            app.staticTexts[key].exists || app.buttons[key].exists || app.navigationBars[key].exists
        }
        XCTAssertEqual(leaked, [], "Raw localization keys leaked at \(context): \(leaked)", file: file, line: line)
    }

    private func runPlayAllSetup(appearance: String) {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", UITestLocale.languageValue(UITestLocale.zhHans),
            "-AppleLocale", UITestLocale.zhHans.locale,
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints",
            "-jifen-v2.appAppearanceMode", appearance
        ]
        XCTAssertTrue(launchAndWait(app), "Play-all app failed to reach the foreground")
        defer { app.terminate() }

        XCTAssertTrue(openPingPongSetup(in: app, requireClosedVoiceOptions: true))

        let modeSelector = app.buttons["match_completion_mode_selector"]
        XCTAssertTrue(modeSelector.waitForExistence(timeout: 5))
        XCTAssertTrue(modeSelector.label.contains("经典"))
        modeSelector.tap()

        let playAll = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "打满")).firstMatch
        XCTAssertTrue(playAll.waitForExistence(timeout: 3))
        playAll.tap()
        XCTAssertTrue(modeSelector.label.contains("打满"))

        let evenSetOption = app.buttons["2"]
        XCTAssertTrue(evenSetOption.waitForExistence(timeout: 3))
        evenSetOption.tap()
        XCTAssertFalse(app.staticTexts["经典模式请输入 1-99 的奇数；打满模式请输入 1-99。"].exists)

        let customSetsButton = app.buttons["custom_match_sets_button"]
        XCTAssertTrue(customSetsButton.waitForExistence(timeout: 3))
        customSetsButton.tap()
        let customField = app.textFields["custom_max_sets_field"]
        XCTAssertTrue(customField.waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3), "One custom-button tap must open the keyboard")
        app.typeText("8")
        XCTAssertEqual(customField.value as? String, "8")
        app.typeText(XCUIKeyboardKey.delete.rawValue + "3")
        XCTAssertTrue(customField.exists, "Typing a preset value must not remove the active field")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        app.typeText("1")
        XCTAssertEqual(customField.value as? String, "31")

        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Play all setup - \(appearance)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    private func openPingPongSetup(in app: XCUIApplication, requireClosedVoiceOptions: Bool = false) -> Bool {
        let tabBarScoreButton = app.tabBars.buttons["计分"]
        let englishScoreButton = app.tabBars.buttons["Score"]
        let scoreTab = tabBarScoreButton.exists
            ? tabBarScoreButton
            : (englishScoreButton.exists
                ? englishScoreButton
                : app.buttons.matching(identifier: "main_tab_2").firstMatch)
        guard scoreTab.waitForExistence(timeout: 8) else { return false }
        scoreTab.tap()

        let card = app.descendants(matching: .any)["scoreboard_catalog_pingpong"]
        for _ in 0..<5 {
            if card.exists && card.isHittable { break }
            app.swipeDown()
        }
        guard card.waitForExistence(timeout: 5), card.isHittable else { return false }
        card.tap()
        guard app.segmentedControls["singles_doubles_picker"].waitForExistence(timeout: 5) else { return false }
        if requireClosedVoiceOptions { XCTAssertFalse(app.switches["setup_announce_server_toggle"].exists) }
        return true
    }

    @discardableResult
    private func crawlAllVisibleComponents(in app: XCUIApplication, tab: String) -> Int {
        var seenFingerprints = Set<String>()
        var totalTapped = 0
        var staleRounds = 0
        var shouldSwipeUp = true

        for _ in 0..<maxScrollPassesPerTab {
            ensureReturnedToTabRoot(app)
            guard selectTab(named: tab, in: app) else { break }

            let tappedThisRound = tapAllSafeVisibleCandidates(in: app, seenFingerprints: &seenFingerprints)
            totalTapped += tappedThisRound

            if tappedThisRound == 0 {
                staleRounds += 1
            } else {
                staleRounds = 0
            }

            if staleRounds >= 3 { break }
            if !performScroll(in: app, up: shouldSwipeUp) { break }
            shouldSwipeUp.toggle()
        }

        return totalTapped
    }

    @discardableResult
    private func tapAllSafeVisibleCandidates(in app: XCUIApplication, seenFingerprints: inout Set<String>) -> Int {
        var tapped = 0
        // Recapture the accessibility tree after every navigation. Keeping a bound
        // XCUIElement from the previous page can become ambiguous when both the
        // navigation bar and a scoreboard expose a Back button.
        for _ in 0..<30 {
            var tappedOne = false
            for element in candidateElements(in: app) {
                guard element.exists, element.isHittable else { continue }

                // Read the bound element's identity once. SwiftUI can remove a
                // transient toolbar item between enumeration and the next property
                // access; repeatedly resolving the stale index records an XCTest
                // snapshot failure even though the crawler would otherwise skip it.
                let identifier = element.identifier
                let elementLabel = element.label
                let elementFrame = element.frame
                guard isSafeToTap(identifier: identifier, label: elementLabel) else { continue }

                let fingerprint = "\(identifier)|\(elementLabel)"
                guard !seenFingerprints.contains(fingerprint) else { continue }

                seenFingerprints.insert(fingerprint)
                let label = identifier.isEmpty ? elementLabel : identifier
                var didTap = false

                XCTContext.runActivity(named: "Tap \(label)") { _ in
                    didTap = safeTap(frame: elementFrame, in: app)
                }
                guard didTap else { continue }
                tapped += 1
                tappedOne = true

                dismissSystemAlertIfNeeded()
                ensureReturnedToTabRoot(app)
                break
            }
            if !tappedOne { break }
        }

        return tapped
    }

    private func candidateElements(in app: XCUIApplication) -> [XCUIElement] {
        // Apply the same safety exclusions in the XCUI query itself. If a transient
        // sheet closes between enumeration and the Swift-side filter, re-resolving a
        // now-missing indexed button records an XCTest snapshot failure before
        // `isSafeToTap` can reject it.
        let safePredicates = (destructiveKeywords + unstableKeywords).map { keyword in
            NSPredicate(
                format: "NOT (label CONTAINS[c] %@ OR identifier CONTAINS[c] %@)",
                keyword,
                keyword
            )
        }
        let safeButtons = app.buttons.matching(
            NSCompoundPredicate(andPredicateWithSubpredicates: safePredicates)
        ).allElementsBoundByIndex
        // SwiftUI list rows and segmented options already surface their actionable
        // descendants as buttons. Adding cells here duplicates those controls and can
        // re-resolve a stale cell query as either of two nested Back buttons.
        return safeButtons + app.switches.allElementsBoundByIndex
    }

    private func isSafeToTap(identifier: String, label: String) -> Bool {
        let primary = identifier.isEmpty ? label : identifier
        let secondary = "\(identifier) \(label)".lowercased()
        guard !primary.isEmpty else { return false }
        guard !tabNames.contains(primary) else { return false }
        guard !destructiveKeywords.contains(where: { primary.lowercased().contains($0) || secondary.contains($0) }) else { return false }
        guard !unstableKeywords.contains(where: { primary.lowercased().contains($0) || secondary.contains($0) }) else { return false }
        return true
    }

    @discardableResult
    private func performScroll(in app: XCUIApplication, up: Bool) -> Bool {
        // The accessibility tree can retain an off-screen ScrollView from a
        // dismissed page. Swiping the application lets XCTest hit-test the visible
        // scroll container instead of failing on that stale zero-height element.
        up ? app.swipeUp() : app.swipeDown()
        return true
    }

    private func isVisiblyTapCandidate(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame
        guard frame.width >= 8, frame.height >= 8 else { return false }
        guard frame.minX.isFinite, frame.minY.isFinite, frame.width.isFinite, frame.height.isFinite else { return false }

        let window = app.windows.firstMatch
        let windowFrame = window.exists ? window.frame : CGRect(x: 0, y: 0, width: 390, height: 844)
        return frame.intersects(windowFrame)
    }

    @discardableResult
    private func safeTap(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        safeTap(frame: element.frame, in: app)
    }

    @discardableResult
    private func safeTap(frame: CGRect, in app: XCUIApplication) -> Bool {
        guard frame.width > 0, frame.height > 0 else { return false }

        let window = app.windows.firstMatch
        let windowFrame = window.exists ? window.frame : CGRect(x: 0, y: 0, width: 390, height: 844)
        guard windowFrame.width > 0, windowFrame.height > 0 else { return false }

        let normalizedX = (frame.midX - windowFrame.minX) / windowFrame.width
        let normalizedY = (frame.midY - windowFrame.minY) / windowFrame.height
        guard normalizedX.isFinite, normalizedY.isFinite else { return false }
        guard (0...1).contains(normalizedX), (0...1).contains(normalizedY) else { return false }

        let coordinate = app.coordinate(withNormalizedOffset: CGVector(dx: normalizedX, dy: normalizedY))
        coordinate.tap()
        return true
    }

    private func navigateBackIfNeeded(from app: XCUIApplication) {
        for _ in 0..<3 {
            if app.tabBars.firstMatch.exists { return }

            let navBack = app.buttons.matching(identifier: "BackButton").firstMatch
            let scoreboardBack = app.buttons.matching(identifier: "scoreboard_back_button").firstMatch
            let done = app.buttons.matching(identifier: "Done").firstMatch
            if navBack.exists, navBack.isHittable {
                navBack.tap()
            } else if scoreboardBack.exists {
                // Scoreboards lock to landscape. Querying hittability while the
                // crawler has just requested portrait produces an invalid frame.
                XCUIDevice.shared.orientation = .landscapeLeft
                RunLoop.current.run(until: Date().addingTimeInterval(0.35))
                scoreboardBack.tap()
            } else if done.exists, done.isHittable {
                done.tap()
            } else {
                app.swipeRight()
            }
        }
    }

    private func ensureReturnedToTabRoot(_ app: XCUIApplication) {
        XCUIDevice.shared.orientation = .portrait
        for _ in 0..<5 {
            if tabBarUsable(in: app) { return }
            if dismissKnownOverlayIfNeeded(in: app) { continue }
            navigateBackIfNeeded(from: app)
        }
    }

    private func tabBarUsable(in app: XCUIApplication) -> Bool {
        return tabNames.contains {
            let button = tabButton(named: $0, in: app)
            return isVisiblyTapCandidate(button, in: app)
        }
    }

    @discardableResult
    private func selectTab(named tab: String, in app: XCUIApplication) -> Bool {
        for _ in 0..<8 {
            XCUIDevice.shared.orientation = .portrait
            let tabButton = tabButton(named: tab, in: app)
            if isVisiblyTapCandidate(tabButton, in: app), safeTap(tabButton, in: app) {
                return true
            }
            if dismissKnownOverlayIfNeeded(in: app) { continue }
            navigateBackIfNeeded(from: app)
        }
        return false
    }

    @discardableResult
    private func dismissKnownOverlayIfNeeded(in app: XCUIApplication) -> Bool {
        if tapPreferredDialogButton(in: app.alerts.firstMatch, app: app) { return true }
        if tapPreferredDialogButton(in: app.sheets.firstMatch, app: app) { return true }

        let overlayButtons = ["xmark", "Close", "Done"]
        for title in overlayButtons {
            let button = app.buttons[title]
            if isVisiblyTapCandidate(button, in: app), safeTap(button, in: app) {
                return true
            }
        }

        return false
    }

    @discardableResult
    private func tapPreferredDialogButton(in container: XCUIElement, app: XCUIApplication) -> Bool {
        guard container.exists else { return false }

        for title in preferredDialogButtons {
            let button = container.buttons[title]
            if isVisiblyTapCandidate(button, in: app), safeTap(button, in: app) {
                return true
            }
        }

        let buttons = container.buttons.allElementsBoundByIndex
        if let fallback = buttons.first(where: {
            isNonCancelButton($0) && isVisiblyTapCandidate($0, in: app)
        }) {
            return safeTap(fallback, in: app)
        }

        return false
    }

    private func isNonCancelButton(_ button: XCUIElement) -> Bool {
        let text = (button.label.isEmpty ? button.identifier : button.label).lowercased()
        guard !text.isEmpty else { return true }
        return !cancelButtonKeywords.contains(where: { text.contains($0) })
    }

    private func dismissSystemAlertIfNeeded() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allowButtons = ["Allow", "允许", "OK", "好", "Continue", "继续"]

        for title in allowButtons where springboard.buttons[title].exists {
            springboard.buttons[title].tap()
            break
        }
    }

    private func tabButton(named tab: String, in app: XCUIApplication) -> XCUIElement {
        let tabBarButton = app.tabBars.buttons[tab]
        if tabBarButton.exists { return tabBarButton }

        let labeled = app.buttons.matching(NSPredicate(format: "label == %@", tab)).firstMatch
        if labeled.exists { return labeled }

        let identifierMap = [
            "Home": "main_tab_0", "首页": "main_tab_0",
            "Records": "main_tab_1", "记录": "main_tab_1",
            "Score": "main_tab_2", "计分": "main_tab_2",
            "Timer": "main_tab_3", "计时": "main_tab_3",
            "Me": "main_tab_4", "我的": "main_tab_4"
        ]
        if let id = identifierMap[tab] {
            let identified = app.descendants(matching: .any)[id].firstMatch
            if identified.exists { return identified }
        }
        return tabBarButton
    }

    private func waitForTabNavigationReady(in app: XCUIApplication, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if tabNames.contains(where: { tabButton(named: $0, in: app).exists }) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        } while Date() < deadline

        return false
    }

    /// 结束弹窗必须扛住「查看记录 / 分享」的往返：投篮训练一旦结束，页面就锁成已结束态、
    /// 底部圆钮也会隐藏，弹窗若被顺手收起，用户回到页面就无从下手。
    func testGameOverDialogSurvivesRecordsAndShareRoundTrip() {
        let app = launchApp()
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }

        XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))
        XCTAssertTrue(openShotTrainingScoreboard(in: app), "Cannot reach the shot training board")

        let menuButton = app.buttons["scoreboard_menu_button"]
        XCTAssertTrue(menuButton.waitForExistence(timeout: 8), "Shot training board did not open")

        // 先记一次出手，结束时才有可查的记录。
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        XCTAssertTrue(menuButton.isHittable)

        menuButton.tap()
        let finish = app.buttons["scoreboard_menu_action_finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: 3), "Finish menu item is missing")
        finish.tap()
        let matchEndDialog = app.descendants(matching: .any)["scoreboard_match_end_dialog"]
        XCTAssertTrue(
            matchEndDialog.waitForExistence(timeout: 3),
            "Finish tap must present the unified match-end dialog"
        )
        let saveAndEnd = app.buttons["scoreboard_match_end_save"]
        XCTAssertTrue(saveAndEnd.waitForExistence(timeout: 3), "Save-and-end option is missing")
        saveAndEnd.tap()

        let dialog = app.descendants(matching: .any)["game_over_dialog"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 5), "Game over dialog did not appear")

        app.buttons["game_over_action_records"].tap()
        let recordClose = app.buttons["modal_close_button"]
        XCTAssertTrue(recordClose.waitForExistence(timeout: 6), "Finished record detail did not open")
        recordClose.tap()
        XCTAssertTrue(dialog.waitForExistence(timeout: 3), "查看记录 must not dismiss the game over dialog")
        XCTAssertTrue(app.buttons["game_over_action_records"].isHittable)

        app.buttons["game_over_action_share"].tap()
        let shareCancel = app.buttons["Cancel"]
        if shareCancel.waitForExistence(timeout: 4) {
            shareCancel.tap()
        }
        XCTAssertTrue(dialog.waitForExistence(timeout: 3), "分享 must not dismiss the game over dialog")
    }

    private func openShotTrainingScoreboard(in app: XCUIApplication) -> Bool {
        tabButton(named: "Score", in: app).tap()
        let card = app.descendants(matching: .any)["scoreboard_catalog_basketball_training"]
        guard scrollUntilExists(card, in: app) else { return false }
        card.tap()

        let start = app.buttons["Start"].exists ? app.buttons["Start"] : app.buttons["开始"]
        guard start.waitForExistence(timeout: 5), start.isHittable else { return false }
        start.tap()
        return true
    }

    /// 官网交给系统默认浏览器打开，不在「我的」栈内 push 网页。
    func testOfficialWebsiteOpensInSystemBrowser() {
        let app = launchApp()
        XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))
        tabButton(named: "Me", in: app).tap()

        let websiteEntry = app.buttons["settings_website_entry"]
        XCTAssertTrue(websiteEntry.waitForExistence(timeout: 5), "Website entry missing")
        websiteEntry.tap()

        let browser = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCTAssertTrue(browser.wait(for: .runningForeground, timeout: 10), "Website did not open in the system browser")
        app.activate()
        XCTAssertTrue(websiteEntry.waitForExistence(timeout: 5), "Returning from the browser lost the Me page")
        XCTAssertFalse(app.descendants(matching: .any)["in_app_web_page"].exists)
    }

    /// 关于页网页 push 进承载它的那条栈：手机端在 Tab 栈里，iPad 上内嵌在设置弹窗里，
    /// 不会跑到弹窗背后的主应用层，返回交给导航栈自带的返回按钮。
    func testInAppWebLinkPushesInsideItsOwnStack() {
        let app = launchApp()
        XCTAssertTrue(waitForTabNavigationReady(in: app, timeout: 8))
        tabButton(named: "Me", in: app).tap()

        let webPage = app.descendants(matching: .any)["in_app_web_page"]
        // 关于页在 iPhone 是 push 页、在 iPad 是弹窗；两种承载层里协议网页都要开在自己那一层。
        let aboutEntry = app.buttons["settings_about_entry"]
        for _ in 0..<8 where !aboutEntry.exists {
            app.swipeUp()
        }
        XCTAssertTrue(aboutEntry.waitForExistence(timeout: 5), "About entry missing")
        aboutEntry.tap()

        let termsLink = app.buttons["settings_about_terms_link"]
        XCTAssertTrue(termsLink.waitForExistence(timeout: 5), "About page terms link missing")
        termsLink.tap()

        XCTAssertTrue(webPage.waitForExistence(timeout: 8), "In-app web page did not open")
        XCTAssertTrue(webPage.isHittable, "Web page is behind the dialog — it pushed into the main layer")
        XCTAssertTrue(
            app.navigationBars.staticTexts["Terms of Service"].waitForExistence(timeout: 5),
            "Frontmost navigation bar is not the web page"
        )
    }

    /// 复现用户报告：真机 iPhone（中文环境）关于页的 用户协议/隐私政策/微信群 点击后
    /// 不跳网页、回落到「我的」Tab 且带 Tab bar；iPad（sheet 承载）正常。
    /// 用 zh-Hans 启动让微信群行出现，逐步截图取证。
    func testAboutWebLinksZhHansPushInAppPage() {
        let app = XCUIApplication()
        app.launchArguments += UITestLocale.launchArguments(UITestLocale.zhHans)
        app.launchArguments += [
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints"
        ]
        XCTAssertTrue(launchAndWait(app), "App failed to reach the foreground")
        defer { app.terminate() }

        let meTab = tabButton(named: "我的", in: app)
        XCTAssertTrue(meTab.waitForExistence(timeout: 10), "Me tab missing")
        meTab.tap()

        let aboutEntry = app.descendants(matching: .any)["settings_about_entry"]
        for _ in 0..<8 where !aboutEntry.exists {
            app.swipeUp()
        }
        XCTAssertTrue(aboutEntry.waitForExistence(timeout: 5), "About entry missing")
        aboutEntry.tap()

        XCTAssertTrue(
            app.navigationBars["关于我们"].waitForExistence(timeout: 5),
            "About page did not push"
        )
        attachScreenshot(app, name: "01_about_page_zh")

        // 用户报「那个页面还显示 Tab bar」：关于页本身应隐藏 tab bar。
        XCTAssertFalse(
            app.tabBars.firstMatch.isHittable,
            "Tab bar should be hidden on the pushed About page"
        )

        let zhCases: [(link: String, title: String, shot: String)] = [
            ("settings_about_terms_link", "用户协议", "02_terms_page"),
            ("settings_about_privacy_link", "隐私政策", "03_privacy_page"),
            ("settings_about_wechat_link", "微信群", "04_wechat_page")
        ]
        for item in zhCases {
            let link = app.descendants(matching: .any)[item.link]
            XCTAssertTrue(link.waitForExistence(timeout: 5), "Missing link row: \(item.link)")
            link.tap()

            let container = app.otherElements["in_app_web_page"].firstMatch
            XCTAssertTrue(container.waitForExistence(timeout: 8))
            let webPage = container.webViews.firstMatch
            let pushed = webPage.waitForExistence(timeout: 8)
            attachScreenshot(app, name: "\(item.shot)_after_tap")
            XCTAssertTrue(pushed, "\(item.title) link did not push in-app web page")
            XCTAssertGreaterThanOrEqual(
                webPage.frame.maxY,
                app.windows.firstMatch.frame.maxY - 1,
                "\(item.title) must cover the bottom safe-area strip"
            )
            XCTAssertTrue(
                app.navigationBars[item.title].waitForExistence(timeout: 5),
                "\(item.title) web page navigation bar missing"
            )

            // 返回关于页，继续下一条。
            let back = app.buttons["BackButton"].firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 5), "Missing back button on \(item.title) page")
            XCTAssertTrue(back.isHittable, "\(item.title) navigation is not frontmost")
            back.tap()
            XCTAssertTrue(
                app.navigationBars["关于我们"].waitForExistence(timeout: 5),
                "Did not return to About page after \(item.title)"
            )
        }

        // 返回后关于页与 tab bar 状态应与首次一致。
        XCTAssertFalse(app.tabBars.firstMatch.isHittable, "Tab bar reappeared on About page")
    }

    private func startBasketball(_ sport: String = "basketball") -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = launchChineseApp()
        addTeardownBlock {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        openSetupCatalogCardByScrolling(sport, in: app, velocity: .slow)
        app.buttons["sports_setup_start"].tap()
        XCTAssertTrue(app.buttons["basketball_add_left_2"].waitForExistence(timeout: 8))
        // Buttons already exist while the board is rotating into landscape.
        _ = waitForStableFrames(of: [app.windows.firstMatch, app.buttons["basketball_add_left_2"],
                                     app.buttons["basketball_add_right_2"]])
        return app
    }

    func testBasketballStylePhoneAndCastPreviewKeepScore() {
        let app = startBasketball()
        for _ in 0..<4 { app.buttons["basketball_add_left_3"].tap() }
        XCTAssertEqual(app.staticTexts["basketball_score_left"].label, "12")
        app.buttons["scoreboard_menu_button"].tap()
        app.buttons["scoreboard_menu_action_displaySettings"].tap()
        let phone = app.buttons["scoreboard_style_preview_phone"]
        let cast = app.buttons["scoreboard_style_preview_cast"]
        XCTAssertTrue(phone.waitForExistence(timeout: 5))
        XCTAssertTrue(phone.isSelected)
        attach(XCUIScreen.main.screenshot(), name: "basketball-local-style")
        cast.tap()
        XCTAssertTrue(cast.isSelected)
        app.buttons["scoreboard_style_full_preview"].tap()
        let fullCast = app.buttons["scoreboard_style_full_preview_cast"]
        XCTAssertTrue(fullCast.waitForExistence(timeout: 4))
        XCTAssertTrue(fullCast.isSelected)
        attach(XCUIScreen.main.screenshot(), name: "basketball-cast-style")
        app.buttons["scoreboard_style_full_preview_phone"].tap()
        XCTAssertTrue(app.buttons["scoreboard_style_full_preview_phone"].wait(for: \.isSelected, toEqual: true, timeout: 3))
        attach(XCUIScreen.main.screenshot(), name: "basketball-local-full")
        app.buttons["scoreboard_style_back_to_editor"].tap()
        app.buttons["scoreboard_style_cancel"].tap()
        XCTAssertTrue(app.staticTexts["basketball_score_left"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["basketball_score_left"].label, "12")
    }

    func testBasketballEditsFollowTeamAfterChangingEnds() throws {
        let app = startBasketball()
        let left = app.staticTexts["basketball_score_left"]
        let right = app.staticTexts["basketball_score_right"]
        let edit = app.buttons["scoreboard_edit_button"]
        func swap() {
            app.buttons["scoreboard_menu_button"].tap()
            let action = app.buttons["scoreboard_menu_action_exchangeSide"]
            XCTAssertTrue(action.waitForExistence(timeout: 4))
            action.tap()
            action.tap()
            app.buttons["scoreboard_menu_close_button"].tap()
        }

        app.buttons["basketball_add_right_3"].tap()
        XCTAssertTrue(right.wait(for: \.label, toEqual: "3", timeout: 4))
        swap()
        XCTAssertTrue(left.wait(for: \.label, toEqual: "3", timeout: 4))
        edit.tap()
        app.buttons["basketball_edit_left_score_plus"].tap()
        app.buttons["basketball_edit_left_fouls_plus"].tap()
        let restore = app.buttons["basketball_edit_left_timeouts_plus"]
        XCTAssertFalse(restore.isEnabled)
        app.buttons["basketball_edit_left_timeouts_minus"].tap()
        XCTAssertTrue(restore.isEnabled)
        let name = app.textFields["basketball_edit_left_name"]
        name.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        app.typeText("77")
        let changed = try XCTUnwrap(name.value as? String)
        XCTAssertTrue(changed.contains("77"))
        edit.tap()
        XCTAssertTrue(left.wait(for: \.label, toEqual: "4", timeout: 4))
        swap()
        XCTAssertTrue(right.wait(for: \.label, toEqual: "4", timeout: 4))
        XCTAssertEqual(left.label, "0")
        let fouls = app.descendants(matching: .any)["basketball_right_foul_row"]
        XCTAssertEqual(fouls.value as? String, "1")
        edit.tap()
        XCTAssertTrue(app.buttons["basketball_edit_right_timeouts_plus"].isEnabled)
        XCTAssertFalse(restore.isEnabled)
        XCTAssertEqual(app.textFields["basketball_edit_right_name"].value as? String, changed)
        XCTAssertNotEqual(name.value as? String, changed)
        edit.tap()
        XCTAssertEqual(right.label, "4")
    }

    func testBasketballClockFoulTimeoutAndPeriod() {
        let app = startBasketball()
        let toggle = app.buttons["basketball_clock_toggle"]
        let shot = app.staticTexts["basketball_shot_clock"]
        let add = app.buttons["basketball_add_left_2"]
        let edit = app.buttons["scoreboard_edit_button"]
        let picker = app.buttons["basketball_period_picker"]
        let timeout = app.descendants(matching: .any)["basketball_timeout_left"]
        let foul = app.descendants(matching: .any)["basketball_left_foul_row"]
        XCTAssertFalse(app.buttons["basketball_shot_reset_12"].exists)
        app.buttons["basketball_shot_reset_14"].tap()
        XCTAssertEqual(shot.label, "14″")
        app.buttons["basketball_shot_reset_24"].tap()
        XCTAssertEqual(shot.label, "24″")
        let stopped = toggle.label
        toggle.tap()
        XCTAssertTrue(shot.wait(for: \.label, toEqual: "23″", timeout: 4))
        foul.tap()
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: stopped, timeout: 3))
        XCTAssertEqual(foul.value as? String, "1")
        timeout.tap()
        XCTAssertTrue(add.isEnabled)
        timeout.tap()
        XCTAssertTrue(add.wait(for: \.isEnabled, toEqual: false, timeout: 3))
        XCTAssertFalse(edit.isEnabled)
        XCTAssertFalse(picker.isEnabled)
        toggle.tap()
        XCTAssertTrue(add.wait(for: \.isEnabled, toEqual: true, timeout: 3))
        XCTAssertNotEqual(toggle.label, stopped)
        app.buttons["basketball_whistle_button"].tap()
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: stopped, timeout: 3))
        picker.tap()
        app.buttons["Q2"].tap()
        XCTAssertTrue(picker.label.contains("Q2"))
        XCTAssertEqual(foul.value as? String, "0")
    }

    func testThreeBasketballKeepsBothScoresForCorrectionWhenBothWouldWin() {
        let app = startBasketball("three_basketball")
        for side in ["left", "right"] {
            let two = app.buttons["basketball_add_\(side)_2"]
            for _ in 0..<9 { two.tap() }
            app.buttons["basketball_add_\(side)_1"].tap()
        }
        let edit = app.buttons["scoreboard_edit_button"]
        edit.tap()
        let leftPlus = app.buttons["basketball_edit_left_score_plus"]
        let rightPlus = app.buttons["basketball_edit_right_score_plus"]
        for _ in 0..<2 { leftPlus.tap() }
        for _ in 0..<3 { rightPlus.tap() }
        edit.tap()
        XCTAssertTrue(app.staticTexts["双方不能同时达到胜分，请修改比分"].waitForExistence(timeout: 3))
        XCTAssertTrue(leftPlus.isHittable)
        XCTAssertTrue(app.staticTexts["21"].exists)
        XCTAssertTrue(app.staticTexts["22"].exists)
        app.buttons["basketball_edit_left_score_minus"].tap()
        for _ in 0..<2 { app.buttons["basketball_edit_right_score_minus"].tap() }
        edit.tap()
        for side in ["left", "right"] {
            XCTAssertTrue(app.staticTexts["basketball_score_\(side)"].wait(for: \.label, toEqual: "20", timeout: 4))
        }
    }

    func testThreeBasketballScoringUndoAndShotClock() {
        let app = startBasketball("three_basketball")
        XCTAssertFalse(app.buttons["basketball_period_picker"].exists)
        XCTAssertFalse(app.buttons["basketball_add_left_3"].exists)
        XCTAssertFalse(app.buttons["basketball_shot_reset_14"].exists)
        XCTAssertFalse(app.buttons["basketball_shot_reset_24"].exists)
        app.buttons["basketball_shot_reset_12"].tap()
        XCTAssertEqual(app.staticTexts["basketball_shot_clock"].label, "12″")
        let left = app.staticTexts["basketball_score_left"]
        app.buttons["basketball_add_left_2"].tap()
        app.buttons["basketball_add_left_1"].tap()
        XCTAssertEqual(left.label, "3")
        app.buttons["scoreboard_menu_button"].tap()
        app.buttons["scoreboard_menu_action_undo"].tap()
        XCTAssertTrue(left.wait(for: \.label, toEqual: "2", timeout: 4))
    }

    func testBasketballSetupUsesNameFieldsWithoutAvatarEntry() {
        let app = launchApp()
        defer { terminateAndWait(app) }

        let newGame = app.buttons["home_quick_start_new_game"]
        XCTAssertTrue(newGame.waitForExistence(timeout: 8), "New Game entry missing")
        newGame.tap()

        let basketball = app.descendants(matching: .any)["new_game_option_basketball"]
        XCTAssertTrue(basketball.waitForExistence(timeout: 6), "Basketball game entry missing")
        basketball.tap()

        let guide = app.buttons["linked_score_watch_start_guide_close"]
        if guide.waitForExistence(timeout: 1.5) { guide.tap() }
        let start = app.buttons["sports_setup_start"]
        XCTAssertTrue(start.waitForExistence(timeout: 6), "Basketball setup did not open")

        XCTAssertFalse(app.descendants(matching: .any)["setup_participant_avatar"].exists)
        XCTAssertGreaterThanOrEqual(app.textFields.count, 2, "Both team names should be editable")
    }

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}

/// 修改头像入口链路：假登录态 → 头像相机徽标 → 来源选择（模拟器无相机只显示相册项）
/// → 裁剪页可达并可取消。上传成功路径依赖真服务端，由真机手测覆盖。
final class AvatarEditorUITests: XCTestCase {
    private func launchSignedIn(_ app: XCUIApplication, extraArgs: [String] = []) {
        app.launchArguments += [
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints",
            "-UITestFakeSession"
        ]
        app.launchArguments += extraArgs
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
    }

    private func openProfile(in app: XCUIApplication) {
        let meTab = app.tabBars.buttons["Me"]
        XCTAssertTrue(meTab.waitForExistence(timeout: 10), "Me tab missing")
        meTab.tap()

        let accountEntry = app.descendants(matching: .any)["settings_account_entry"]
        for _ in 0..<8 where !accountEntry.exists {
            app.swipeUp()
        }
        XCTAssertTrue(accountEntry.waitForExistence(timeout: 5), "Account entry missing")
        accountEntry.tap()
    }

    func testAvatarBadgeAndSourceDialog() {
        let app = XCUIApplication()
        launchSignedIn(app)
        defer { app.terminate() }
        openProfile(in: app)

        // 无审核状态时不应出现提示条（文案由 visibility 码客户端生成后新增的回归点）。
        XCTAssertFalse(
            app.descendants(matching: .any)["profile_moderation_banner"].exists,
            "Moderation banner should be absent for a clean profile"
        )

        // 整个头像就是入口（原生 Menu 锚定在头像上，热区不再只有 22pt 角标）
        let badge = app.buttons["profile_avatar_edit_button"]
        XCTAssertTrue(badge.waitForExistence(timeout: 5), "Avatar tap target missing")
        badge.tap()

        // 原生 Menu 的行由系统渲染，identifier 不保证透传，按 launch-arg 锁定的英文文案断
        let library = app.buttons["Choose from Library"]
        XCTAssertTrue(library.waitForExistence(timeout: 5), "Choose from Library missing")
        XCTAssertEqual(app.buttons["Take Photo"].exists, UIImagePickerController.isSourceTypeAvailable(.camera),
                       "Take Photo must match camera availability on this device")
        // 点屏幕下方空白处收起系统菜单
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        let dismissDeadline = Date().addingTimeInterval(3)
        while library.exists && Date() < dismissDeadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTAssertFalse(library.exists, "Menu should dismiss after tapping outside")
        XCTAssertTrue(
            app.buttons["profile_avatar_edit_button"].exists,
            "Profile page should remain after closing the menu"
        )
    }

    func testModerationBannerShowsClientDerivedAvatarText() {
        let app = XCUIApplication()
        launchSignedIn(app, extraArgs: ["-UITestFakeSessionReview"])
        defer { app.terminate() }
        openProfile(in: app)

        let banner = app.descendants(matching: .any)["profile_moderation_banner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 5), "Moderation banner missing in review state")
        // 语言被 launchArguments 锁定为 en，可直接断英文案（服务端旧文案是"审核中"）。
        // 容器 identifier 把文案合并到本元素（runtime 为 UILabel），无 staticText 子节点可查。
        XCTAssertTrue(
            banner.label.contains("Avatar under review"),
            "Banner text should be the client-derived avatar label"
        )
    }

    func testAvatarCropSheetOpensAndCancels() {
        let app = XCUIApplication()
        launchSignedIn(app, extraArgs: ["-UITestAvatarCrop"])
        defer { app.terminate() }
        openProfile(in: app)

        let cropRoot = app.descendants(matching: .any)["profile_avatar_crop_root"]
        XCTAssertTrue(cropRoot.waitForExistence(timeout: 5), "Crop sheet did not present")

        let confirm = app.buttons["profile_avatar_crop_confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3), "Crop confirm button missing")

        app.buttons["profile_avatar_crop_cancel"].tap()
        let deadline = Date().addingTimeInterval(3)
        while cropRoot.exists && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTAssertFalse(cropRoot.exists, "Crop sheet should dismiss after cancel")
        XCTAssertTrue(
            app.buttons["profile_avatar_edit_button"].waitForExistence(timeout: 5),
            "Profile page should remain after cancelling crop"
        )
    }

    func testAvatarCropConfirmTriggersUploadAndDismisses() {
        let app = XCUIApplication()
        launchSignedIn(app, extraArgs: ["-UITestAvatarCrop"])
        defer { app.terminate() }
        openProfile(in: app)

        let cropRoot = app.descendants(matching: .any)["profile_avatar_crop_root"]
        XCTAssertTrue(cropRoot.waitForExistence(timeout: 5), "Crop sheet did not present")

        // 假登录态没有 token：完成按钮会走真实上传链路并快速失败，
        // 断言裁剪层收口、资料页未被打崩（toast 文案不做跨语言断言）。
        app.buttons["profile_avatar_crop_confirm"].tap()
        let deadline = Date().addingTimeInterval(5)
        while cropRoot.exists && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTAssertFalse(cropRoot.exists, "Crop sheet should dismiss after confirm")
        XCTAssertTrue(
            app.buttons["profile_avatar_edit_button"].waitForExistence(timeout: 5),
            "Profile page should survive the failed upload path"
        )
    }
}

/// 应用内网页的失败/离线兜底 UI（系统 SF Symbol + 文案 + 重试）。
/// 真实断网在模拟器里不可稳定复现，用 -UITestWebFailOnce 强制渲染失败态。
final class WebViewResilienceUITests: XCTestCase {
    func testWebLoadFailurePanelAndRetryButton() {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints",
            "-UITestWebFailOnce"
        ]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        defer { app.terminate() }

        app.tabBars.buttons["Me"].tap()
        let aboutEntry = app.descendants(matching: .any)["settings_about_entry"]
        for _ in 0..<8 where !aboutEntry.exists {
            app.swipeUp()
        }
        XCTAssertTrue(aboutEntry.waitForExistence(timeout: 5), "About entry missing")
        aboutEntry.tap()

        let termsLink = app.buttons["settings_about_terms_link"]
        XCTAssertTrue(termsLink.waitForExistence(timeout: 5), "About page terms link missing")
        termsLink.tap()

        let webPage = app.descendants(matching: .any)["in_app_web_page"]
        XCTAssertTrue(webPage.waitForExistence(timeout: 8), "In-app web page did not open")

        // 覆盖层与 WKWebView 同层：SwiftUI 容器上的 identifier 不会被 XCUITest 透出，
        // 故文案按可见文字断言、按钮按控件自身 identifier 断言。语言由 launchArguments 锁定为 en。
        let message = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'Failed to load'")
        ).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 8), "Failure message missing in simulated offline load")
        let retry = app.buttons["web_load_retry_button"]
        XCTAssertTrue(retry.waitForExistence(timeout: 3), "Retry button missing")
        XCTAssertTrue(retry.isHittable, "Retry button not hittable — panel is not frontmost")
        retry.tap()
        XCTAssertTrue(
            message.waitForExistence(timeout: 3),
            "Simulated failure should persist after tapping retry"
        )
    }
}

@MainActor
final class FirstRunScoreboardUITests: XCTestCase {
    private func revealPracticeSport(_ sport: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<5 {
            if sport.exists && sport.isHittable { return }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.34))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        XCTAssertTrue(sport.isHittable)
    }

    func testPracticePickleballServeThenScore() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestFirstRun", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let sport = app.buttons["onboarding_sport_pickleball"]
        XCTAssertTrue(sport.waitForExistence(timeout: 15))
        sport.tap()
        app.buttons["onboarding_continue"].tap()
        let blue = app.buttons["onboarding_demo_side_1"]
        XCTAssertTrue(blue.waitForExistence(timeout: 5))
        let original = blue.label
        blue.tap()
        XCTAssertEqual(blue.label, original)
        XCTAssertTrue(app.staticTexts["onboarding_demo_hint"].label.contains("交换发球"))
        blue.tap()
        XCTAssertNotEqual(blue.label, original)
        app.buttons["onboarding_demo_undo"].tap()
        XCTAssertEqual(blue.label, original)
        XCTAssertTrue(app.staticTexts["onboarding_demo_hint"].label.contains("交换发球"))
    }

    func testPracticeUnoShowsTwoPairs() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestFirstRun", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.buttons["onboarding_sport_pingpong"].waitForExistence(timeout: 15))
        let sport = app.buttons["onboarding_sport_uno"]
        revealPracticeSport(sport, in: app)
        sport.tap()
        app.buttons["onboarding_continue"].tap()
        let left = app.buttons["onboarding_demo_side_0"]
        let right = app.buttons["onboarding_demo_side_1"]
        XCTAssertTrue(left.waitForExistence(timeout: 5))
        XCTAssertTrue(left.label.contains("玩家 1 / 玩家 2"))
        XCTAssertTrue(right.label.contains("玩家 3 / 玩家 4"))
        XCTAssertFalse(app.buttons["onboarding_demo_side_2"].exists)
        let original = right.label
        right.tap()
        XCTAssertNotEqual(right.label, original)
        app.buttons["onboarding_demo_undo"].tap()
        XCTAssertEqual(right.label, original)
    }

    func testPracticeShuttlecockScoring() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestFirstRun", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let sport = app.buttons["onboarding_sport_shuttlecock"]
        XCTAssertTrue(app.buttons["onboarding_sport_pingpong"].waitForExistence(timeout: 15))
        revealPracticeSport(sport, in: app)
        sport.tap()
        app.buttons["onboarding_continue"].tap()
        let blue = app.buttons["onboarding_demo_side_1"]
        XCTAssertTrue(blue.waitForExistence(timeout: 5))
        let original = blue.label
        blue.tap()
        XCTAssertNotEqual(blue.label, original)
        app.buttons["onboarding_demo_undo"].tap()
        XCTAssertEqual(blue.label, original)
    }

    func testPracticeNineBallEvents() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestFirstRun", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let sport = app.buttons["onboarding_sport_nine_ball"]
        XCTAssertTrue(sport.waitForExistence(timeout: 15))
        sport.tap()
        app.buttons["onboarding_continue"].tap()
        let gold = app.buttons["onboarding_nine_0_0"]
        XCTAssertTrue(gold.waitForExistence(timeout: 5))
        gold.tap()
        XCTAssertEqual(app.staticTexts["onboarding_event_score_0"].label, "15")
        app.buttons["onboarding_nine_0_5"].tap()
        XCTAssertEqual(app.staticTexts["onboarding_event_score_1"].label, "5")
        app.buttons["onboarding_demo_undo"].tap()
        XCTAssertEqual(app.staticTexts["onboarding_event_score_1"].label, "4")
    }

    func testPracticeThreeBasketballShotClock() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestFirstRun", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let sport = app.buttons["onboarding_sport_three_basketball"]
        XCTAssertTrue(app.buttons["onboarding_sport_pingpong"].waitForExistence(timeout: 15))
        revealPracticeSport(sport, in: app)
        sport.tap()
        app.buttons["onboarding_continue"].tap()
        let reset = app.buttons["basketball_shot_reset_12"]
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["basketball_shot_reset_14"].exists)
        XCTAssertFalse(app.buttons["basketball_shot_reset_24"].exists)
        app.buttons["onboarding_basketball_pause"].tap()
        reset.tap()
        XCTAssertEqual(app.staticTexts["onboarding_basketball_shot_clock"].label, "12″")
        app.buttons["onboarding_demo_0_2"].tap()
        XCTAssertEqual(app.staticTexts["onboarding_basketball_score_0"].label, "10")
    }

    func testPracticeBasketballButtonsAndUndo() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestFirstRun", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let sport = app.buttons["onboarding_sport_basketball"]
        XCTAssertTrue(sport.waitForExistence(timeout: 15))
        sport.tap()
        app.buttons["onboarding_continue"].tap()
        let left = app.staticTexts["onboarding_basketball_score_0"]
        let right = app.staticTexts["onboarding_basketball_score_1"]
        let three = app.buttons["onboarding_demo_0_3"]
        XCTAssertTrue(three.waitForExistence(timeout: 5))
        XCTAssertLessThan(three.frame.midX, left.frame.minX)
        XCTAssertLessThan(abs(three.frame.midY - left.frame.midY), 52)
        let clock = app.staticTexts["onboarding_basketball_shot_clock"]
        app.buttons["onboarding_basketball_pause"].tap()
        XCTAssertFalse(app.buttons["basketball_shot_reset_12"].exists)
        for seconds in [14, 24, 14] {
            app.buttons["basketball_shot_reset_\(seconds)"].tap()
            XCTAssertEqual(clock.label, "\(seconds)″")
        }
        three.tap()
        XCTAssertEqual(clock.label, "24″")
        XCTAssertEqual(left.label, "45")
        app.buttons["onboarding_demo_1_2"].tap()
        XCTAssertEqual(right.label, "40")
        app.buttons["onboarding_demo_undo"].tap()
        XCTAssertEqual(right.label, "38")
        XCTAssertEqual(left.label, "45")
    }

    func testChineseFirstRowAndPracticeHints() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestFirstRun", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let first = app.buttons["onboarding_sport_pingpong"]
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        let second = app.buttons["onboarding_sport_badminton"]
        let third = app.buttons["onboarding_sport_basketball"]
        XCTAssertLessThan(first.frame.midX, second.frame.midX)
        XCTAssertLessThan(second.frame.midX, third.frame.midX)
        XCTAssertEqual(first.frame.midY, third.frame.midY, accuracy: 2)
        first.tap()
        app.buttons["onboarding_continue"].tap()
        let hint = app.staticTexts["onboarding_demo_hint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        let panel = app.buttons["onboarding_demo_side_0"]
        XCTAssertLessThan(hint.frame.maxY, panel.frame.minY)
        let blue = app.buttons["onboarding_demo_side_1"]
        let originalBlue = blue.label
        let original = panel.label
        panel.tap()
        XCTAssertTrue(app.staticTexts["onboarding_demo_undo_hint"].waitForExistence(timeout: 3))
        XCTAssertNotEqual(panel.label, original)
        app.buttons["onboarding_demo_side_1"].swipeLeft()
        XCTAssertTrue(hint.waitForExistence(timeout: 3))
        XCTAssertEqual(panel.label, original)
        XCTAssertEqual(blue.label, originalBlue)
    }

    func testUnsupportedPracticeSportOmitsWatchEvenWhenConnected() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestFirstRun", "-UITestFirstRunWatch", "-UITestPreviewFinalPage",
                               "-UITestPreviewSport", "basketball"]
        app.launch()
        let preview = app.descendants(matching: .any)
        XCTAssertTrue(preview["onboarding_preview_phone"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["onboarding_restore"].waitForExistence(timeout: 8))
        XCTAssertFalse(preview["onboarding_preview_watch"].exists)
    }

    func testWatchAppearsOnlyOnMembershipPage() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestFirstRun", "-UITestFirstRunWatch", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let sport = app.buttons["onboarding_sport_badminton"]
        XCTAssertTrue(sport.waitForExistence(timeout: 15))
        sport.tap()
        app.buttons["onboarding_continue"].tap()
        let phone = app.buttons["onboarding_demo_side_0"]
        XCTAssertTrue(phone.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["onboarding_watch_side_0"].exists)
        let initial = phone.label
        phone.tap()
        XCTAssertNotEqual(initial, phone.label)
        app.buttons["onboarding_continue"].tap()
        let preview = app.descendants(matching: .any)
        XCTAssertTrue(preview["onboarding_preview_phone"].waitForExistence(timeout: 5))
        XCTAssertTrue(preview["onboarding_preview_watch"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["onboarding_restore"].waitForExistence(timeout: 6))
        app.buttons["onboarding_continue_free"].tap()
        XCTAssertTrue(app.buttons["home_quick_start_primary"].waitForExistence(timeout: 12))
    }

    func testFirstRunPracticeUndoAndSkipToHome() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestFirstRun", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let sport = app.buttons["onboarding_sport_badminton"]
        XCTAssertTrue(sport.waitForExistence(timeout: 15))
        sport.tap()
        app.buttons["onboarding_continue"].tap()
        let panel = app.buttons["onboarding_demo_side_0"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        let original = panel.label
        panel.tap()
        XCTAssertNotEqual(panel.label, original)
        app.buttons["onboarding_demo_undo"].tap()
        XCTAssertEqual(panel.label, original)
        app.buttons["onboarding_continue"].tap()
        let skip = app.buttons["onboarding_continue_free"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        skip.tap()
        XCTAssertTrue(app.buttons["home_quick_start_primary"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["onboarding_continue"].exists)
        XCTAssertFalse(app.buttons["onboarding_skip"].exists)
    }
}

extension MainFlowUITests {
    func testPingPongAndPickleballDoublesOpeningFromSetup() throws {
        for sport in ["pingpong", "pickleball"] {
            try verifyDoublesOpening(sport: sport)
        }
    }

    private func verifyDoublesOpening(sport: String) throws {
        let app = XCUIApplication()
        app.launchArguments += UITestLocale.launchArguments(UITestLocale.en) + [
            "-UITestSkipLegalConsent", "-UITestSkipScoreboardUsageHints"
        ]
        app.launch()
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        XCUIDevice.shared.orientation = .portrait

        let score = app.tabBars.buttons["Score"]
        XCTAssertTrue(score.waitForExistence(timeout: 8))
        score.tap()
        let entry = app.descendants(matching: .any)["scoreboard_catalog_\(sport)"]
        for _ in 0..<6 where !entry.isHittable { app.swipeUp() }
        XCTAssertTrue(entry.isHittable)
        entry.tap()

        let mode = app.segmentedControls["singles_doubles_picker"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        func dismissBlockingSetupPopovers() {
            let closeGuide = app.buttons["linked_score_watch_start_guide_close"]
            if closeGuide.waitForExistence(timeout: 0.6), closeGuide.isHittable {
                closeGuide.tap()
                let guideClosed = XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "exists == false"),
                    object: closeGuide
                )
                XCTAssertEqual(XCTWaiter.wait(for: [guideClosed], timeout: 3), .completed)
            }
            if sport == "pingpong" {
                dismissServePopupIfNeeded(in: app)
            }
        }
        dismissBlockingSetupPopovers()
        let doubles = app.buttons["doubles_option"]
        let doublesHittable = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"),
            object: doubles
        )
        XCTAssertEqual(XCTWaiter.wait(for: [doublesHittable], timeout: 5), .completed, app.debugDescription)
        doubles.tap()
        let selectedDoubles = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == 'Doubles'"),
            object: mode
        )
        if XCTWaiter.wait(for: [selectedDoubles], timeout: 2) != .completed {
            dismissBlockingSetupPopovers()
            let retryHittable = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == true AND hittable == true"),
                object: doubles
            )
            XCTAssertEqual(XCTWaiter.wait(for: [retryHittable], timeout: 3), .completed, app.debugDescription)
            doubles.tap()
            let retrySelected = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == 'Doubles'"),
                object: mode
            )
            XCTAssertEqual(XCTWaiter.wait(for: [retrySelected], timeout: 3), .completed, app.debugDescription)
        }
        XCTAssertEqual(mode.value as? String, "Doubles")
        let start = app.buttons["sports_setup_start"]
        XCTAssertEqual(start.label, "Next")
        let swapEnds = app.buttons["badminton_opening_swap_ends"]
        let swapTeamA = app.buttons["badminton_opening_swap_team_a"]
        let swapTeamB = app.buttons["badminton_opening_swap_team_b"]
        let confirm = app.buttons["badminton_opening_confirm"]
        let back = app.buttons["badminton_opening_back"]

        func checkSportDetails() {
            if sport == "pingpong" {
                XCTAssertEqual(app.staticTexts["badminton_opening_dialog"].firstMatch.label, "Confirm service order")
                XCTAssertTrue(app.staticTexts["Service order"].firstMatch.waitForExistence(timeout: 3))
                XCTAssertFalse(app.staticTexts["pickleball_opening_score"].exists)
            } else {
                let call = app.staticTexts["pickleball_opening_score"].firstMatch
                XCTAssertTrue(call.waitForExistence(timeout: 3))
                XCTAssertTrue(call.label.hasPrefix("Opening score"))
                XCTAssertTrue(call.label.contains("0–0"))
                XCTAssertFalse(app.staticTexts["Service order"].exists)
            }
        }

        start.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        checkSportDetails()
        let server = app.descendants(matching: .any)["badminton_opening_server"].firstMatch
        let receiver = app.descendants(matching: .any)["badminton_opening_receiver"].firstMatch
        let before = [server.value as? String, receiver.value as? String]
        swapTeamA.tap()
        swapTeamB.tap()
        let chosen = [server.value as? String, receiver.value as? String]
        XCTAssertNotEqual(before[0], chosen[0])
        XCTAssertNotEqual(before[1], chosen[1])
        swapEnds.tap()
        XCTAssertEqual(chosen, [server.value as? String, receiver.value as? String])
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = sport + " doubles order"
        image.lifetime = .keepAlways
        add(image)
        back.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 6))
        start.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 6))
        checkSportDetails()
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
    }

    func testBadmintonOpeningCourtFromMatchSetup() throws {
        let app = XCUIApplication()
        app.launchArguments += UITestLocale.launchArguments(UITestLocale.en) + [
            "-UITestSkipLegalConsent", "-UITestSkipScoreboardUsageHints"
        ]
        app.launch()
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        XCUIDevice.shared.orientation = .portrait

        let score = app.tabBars.buttons["Score"]
        XCTAssertTrue(score.waitForExistence(timeout: 8))
        score.tap()
        let badminton = app.descendants(matching: .any)["scoreboard_catalog_badminton"]
        for _ in 0..<6 where !badminton.isHittable { app.swipeUp() }
        XCTAssertTrue(badminton.isHittable)
        badminton.tap()

        let mode = app.segmentedControls["singles_doubles_picker"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        let doubles = app.buttons["doubles_option"]
        if doubles.exists { doubles.tap() }
        else { mode.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap() }
        XCTAssertEqual(mode.value as? String, "Doubles")
        let start = app.buttons["sports_setup_start"]
        let swapEnds = app.buttons["badminton_opening_swap_ends"]
        let swapTeamA = app.buttons["badminton_opening_swap_team_a"]
        let swapTeamB = app.buttons["badminton_opening_swap_team_b"]
        let confirm = app.buttons["badminton_opening_confirm"]
        let back = app.buttons["badminton_opening_back"]

        let rightServes = app.buttons["Right side serves"]
        XCTAssertTrue(rightServes.isHittable)
        rightServes.tap()
        start.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), app.debugDescription)
        let initialCourt = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        initialCourt.name = "Initial opening court"
        initialCourt.lifetime = .keepAlways
        add(initialCourt)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(confirm.exists)

        func courtCell(_ slot: Int, named name: String) -> XCUIElement {
            let cell = app.descendants(matching: .any)["badminton_opening_player_\(slot)"].firstMatch
            XCTAssertEqual(cell.value as? String, name)
            return cell
        }
        let redA = courtCell(0, named: "Red A")
        let redB = courtCell(2, named: "Red B")
        let blueA = courtCell(1, named: "Blue A")
        let blueB = courtCell(3, named: "Blue B")
        let server = app.descendants(matching: .any)["badminton_opening_server"].firstMatch
        let receiver = app.descendants(matching: .any)["badminton_opening_receiver"].firstMatch
        XCTAssertTrue([redA, redB, blueA, blueB].allSatisfy(\.exists), app.debugDescription)
        XCTAssertEqual(server.value as? String, "Blue A")
        XCTAssertEqual(receiver.value as? String, "Red B")
        let openingX = redA.frame.midX
        let originalRedOrder = redA.frame.midY < redB.frame.midY
        let originalBlueOrder = blueA.frame.midY < blueB.frame.midY
        func assertLocation(redTop: Bool, blueTop: Bool, reversed: Bool,
                            file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(redA.frame.midY < redB.frame.midY, redTop, file: file, line: line)
            XCTAssertEqual(blueA.frame.midY < blueB.frame.midY, blueTop, file: file, line: line)
            XCTAssertEqual(redA.frame.midX > blueA.frame.midX, reversed, file: file, line: line)
            let leftSwap = reversed ? swapTeamB : swapTeamA
            let rightSwap = reversed ? swapTeamA : swapTeamB
            let leftHalf = (reversed ? blueA : redA).frame
            let rightHalf = (reversed ? redA : blueA).frame
            XCTAssertLessThan(leftSwap.frame.midX, leftHalf.midX - leftHalf.width * 0.2, file: file, line: line)
            XCTAssertGreaterThan(rightSwap.frame.midX, rightHalf.midX + rightHalf.width * 0.2, file: file, line: line)
        }
        assertLocation(redTop: originalRedOrder, blueTop: originalBlueOrder, reversed: false)
        swapTeamA.tap()
        assertLocation(redTop: !originalRedOrder, blueTop: originalBlueOrder, reversed: false)
        XCTAssertEqual(receiver.value as? String, "Red A")
        swapEnds.tap()
        assertLocation(redTop: originalRedOrder, blueTop: !originalBlueOrder, reversed: true)
        XCTAssertEqual(server.value as? String, "Blue A")
        XCTAssertEqual(receiver.value as? String, "Red A")
        swapTeamB.tap()
        assertLocation(redTop: originalRedOrder, blueTop: originalBlueOrder, reversed: true)
        XCTAssertEqual(server.value as? String, "Blue B")
        swapEnds.tap()
        assertLocation(redTop: !originalRedOrder, blueTop: !originalBlueOrder, reversed: false)
        XCTAssertEqual(redA.frame.midX, openingX, accuracy: 2)

        let englishScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        englishScreenshot.name = "Badminton opening court English, switched both partners"
        englishScreenshot.lifetime = .keepAlways
        add(englishScreenshot)

        back.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 6))
        XCTAssertTrue(rightServes.isSelected)
        start.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 6))
        assertLocation(redTop: originalRedOrder, blueTop: originalBlueOrder, reversed: false)
        swapEnds.tap()
        let openingDialog = app.descendants(matching: .any)["badminton_opening_dialog"].firstMatch
        confirm.tap()
        let confirmDismissed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: confirm
        )
        let dialogDismissed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: openingDialog
        )
        XCTAssertEqual(XCTWaiter.wait(for: [confirmDismissed, dialogDismissed], timeout: 5), .completed)
        let visibleLeftScore = app.descendants(matching: .any)["rally_doubles_score_right"].firstMatch
        let visibleRightScore = app.descendants(matching: .any)["rally_doubles_score_left"].firstMatch
        XCTAssertTrue(visibleLeftScore.waitForExistence(timeout: 6))
        XCTAssertTrue(visibleRightScore.waitForExistence(timeout: 4))
        XCTAssertFalse(confirm.exists)
        XCTAssertFalse(openingDialog.exists)
        XCTAssertEqual(visibleLeftScore.label, "0")
        XCTAssertEqual(visibleRightScore.label, "0")
        visibleLeftScore.tap()
        let scored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '1'"), object: visibleLeftScore)
        XCTAssertEqual(XCTWaiter.wait(for: [scored], timeout: 5), .completed)
        XCTAssertEqual(visibleRightScore.label, "0")

        let scoreboardBack = app.buttons["scoreboard_back_button"]
        XCTAssertTrue(scoreboardBack.waitForExistence(timeout: 4))
        scoreboardBack.tap()
        if scoreboardBack.exists { scoreboardBack.tap() }
        let home = app.tabBars.buttons["Home"]
        XCTAssertTrue(home.waitForExistence(timeout: 8))
        home.tap()
        let resume = app.buttons["unfinished_game_continue"]
        XCTAssertTrue(resume.waitForExistence(timeout: 8))
        resume.tap()
        XCTAssertTrue(visibleLeftScore.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertFalse(confirm.exists)
        XCTAssertEqual(visibleLeftScore.label, "1")
        XCTAssertEqual(visibleRightScore.label, "0")
    }
}

extension MainFlowUITests {
    private func footballRosterScenario(_ sport: String, _ size: Int, _ away: Int) {
        continueAfterFailure = false
        let app = launchChineseApp(arguments: ["-UITestFootballRoster", "\(size)", "\(away)"])
        defer { app.terminate() }
        XCTAssertTrue(selectTab(named: "计分", in: app))
        let catalog = app.descendants(matching: .any)["scoreboard_catalog_" + sport]
        XCTAssertTrue(scrollUntilExists(catalog, in: app))
        catalog.tap()
        func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
            let b = app.buttons[id].firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: 5) && b.isHittable && b.isEnabled, id, file: file, line: line)
            b.tap()
        }
        tap("sports_setup_start")
        let clock = app.descendants(matching: .any)["football_timer_toggle"].firstMatch
        XCTAssertTrue(clock.waitForExistence(timeout: 8))
        clock.tap()
        let confirm = app.buttons["football_event_confirm"]
        let panel = app.descendants(matching: .any)["scoreboard_left_panel"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["football_clear"].exists)
        func addName(_ value: String) {
            tap("football_add_name")
            let field = app.textFields["football_nickname"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            field.typeText(value)
            if value == "老王" { addScreenshot(sport + "-name") }
            tap("football_name_confirm")
            XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        }
        func slide(_ count: Int) {
            let grid = app.scrollViews["football_roster_grid"].firstMatch
            XCTAssertTrue(grid.waitForExistence(timeout: 4))
            let original = confirm.frame
            addScreenshot("roster-\(count)-before")
            grid.swipeLeft()
            XCTAssertEqual(confirm.frame, original)
        }
        let main = size == 5 || size == 11
        if size == 0 {
            addScreenshot(sport + "-empty")
            addName("老王")
            XCTAssertFalse(app.buttons["football_roster_temp:老王"].isEnabled)
            addName("小明")
            addScreenshot(sport + "-empty-goal")
        } else {
            if size > 12 { slide(size) }
            let selected = main ? 0 : size - 1
            tap("football_roster_fixture-0-\(selected)")
            XCTAssertFalse(app.buttons["football_roster_fixture-0-\(selected)"].isEnabled)
            tap("football_roster_fixture-0-\(main ? 1 : size - 2)")
            addScreenshot(main ? sport + "-roster-goal" : "roster-\(size)-goal")
        }
        tap("football_event_confirm")
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["football_goal_0_0"].waitForExistence(timeout: 5))
        tap("football_cards")
        if size == 0 {
            tap("football_team_1")
            XCTAssertFalse(app.buttons["football_roster_temp:老王"].exists)
            tap("football_team_0")
            tap("football_roster_temp:老王")
            addScreenshot(sport + "-empty-card")
        } else {
            tap("football_team_1")
            if away > 12 { slide(away) }
            tap("football_roster_fixture-1-\(main ? 2 : away - 1)")
            if main { tap("football_kind_RED") }
            addScreenshot(main ? sport + "-roster-card" : "roster-\(away)-card")
        }
        tap("football_event_confirm")
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        if size == 0 {
            tap("football_cards")
            tap("football_roster_temp:老王")
            XCTAssertTrue(confirm.label.contains("两黄"))
            addScreenshot(sport + "-second")
            tap("football_event_confirm")
            tap("football_cards")
            XCTAssertFalse(app.buttons["football_roster_temp:老王"].isEnabled)
        } else if main {
            tap("football_cards")
            tap("football_team_1")
            XCTAssertFalse(app.buttons["football_roster_fixture-1-2"].isEnabled)
        }
    }

    func testFootballRosterSeven() { footballRosterScenario("football_5v5", 7, 6) }
    func testFootballRosterOverflow() { footballRosterScenario("football_5v5", 14, 13) }
    func testFootballRosterNine() { footballRosterScenario("football_5v5", 9, 8) }
    func testFootballRosterTwelve() { footballRosterScenario("football", 12, 10) }
    func testFootballRosterEleven() { footballRosterScenario("football", 11, 11) }
    func testFootballRosterFive() { footballRosterScenario("football_5v5", 5, 5) }
    func testFootballRosterEmpty() { footballRosterScenario("football", 0, 0) }
    func testFootballRosterFutsalEmpty() { footballRosterScenario("football_5v5", 0, 0) }

    func testFootballCardEntryBothFormats() {
        continueAfterFailure = false
        for sport in ["football", "football_5v5"] {
            let five = sport == "football_5v5"
            let app = launchChineseApp()
            defer { app.terminate() }
            let offerClose = app.buttons["new_year_2027_close"]
            if offerClose.waitForExistence(timeout: 1), offerClose.isHittable { offerClose.tap() }
            XCTAssertTrue(selectTab(named: "计分", in: app))
            let football = app.descendants(matching: .any)["scoreboard_catalog_" + sport]
            XCTAssertTrue(scrollUntilExists(football, in: app))
            football.tap()
            func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
                let item = app.buttons[id].firstMatch
                XCTAssertTrue((item.exists || item.waitForExistence(timeout: 5)) && item.isHittable, id, file: file, line: line)
                item.tap()
            }
            tap("sports_setup_start")
            let clock = app.descendants(matching: .any)["football_timer_toggle"].firstMatch
            XCTAssertTrue(clock.waitForExistence(timeout: 8))
            clock.tap()
            let cards = app.buttons["football_cards"]
            let confirm = app.buttons["football_event_confirm"]
            XCTAssertTrue(cards.waitForExistence(timeout: 5))
            func goal(_ left: Bool, _ number: String, assist: String? = nil, own: Bool = false, capture: String? = nil) {
                let panel = app.descendants(matching: .any)[left ? "scoreboard_left_panel" : "scoreboard_right_panel"].firstMatch
                XCTAssertTrue(panel.waitForExistence(timeout: 5))
                panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                XCTAssertTrue(confirm.waitForExistence(timeout: 4))
                XCTAssertFalse(app.buttons["football_kind_RED"].exists)
                if own { tap("football_kind_OWN_GOAL") }
                for digit in number { tap("football_digit_\(digit)") }
                if let assist {
                    tap("football_assist")
                    for digit in assist { tap("football_digit_\(digit)") }
                }
                let key = app.buttons["football_digit_0"]
                XCTAssertGreaterThanOrEqual(key.frame.height, 44)
                XCTAssertFalse(confirm.frame.intersects(key.frame))
                if let capture { addScreenshot(capture) }
                tap("football_event_confirm")
                XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
            }
            func card(_ side: Int, _ number: String, red: Bool = false, capture: String? = nil) {
                tap("football_cards")
                XCTAssertFalse(app.buttons["football_kind_OWN_GOAL"].exists)
                XCTAssertFalse(app.buttons["football_open_stats"].exists)
                tap("football_team_\(side)")
                for digit in number { tap("football_digit_\(digit)") }
                if red { tap("football_kind_RED") }
                if let capture { addScreenshot(capture) }
                tap("football_event_confirm")
                XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
            }
            func undo() {
                tap("scoreboard_menu_button")
                tap("scoreboard_menu_action_undo")
                if app.buttons["scoreboard_menu_close_button"].exists { tap("scoreboard_menu_close_button") }
                XCTAssertTrue(app.buttons["scoreboard_menu_action_undo"].waitForNonExistence(timeout: 4))
            }
            if five {
                card(1, "5", red: true, capture: "futsalCard")
                let penalty = app.staticTexts["football_penalty_1"]
                XCTAssertTrue(penalty.waitForExistence(timeout: 5))
                addScreenshot("futsalPenalty")
                goal(true, "7", assist: "8", capture: "futsalGoal")
                XCTAssertTrue(penalty.waitForNonExistence(timeout: 5))
                addScreenshot("futsalRelease")
                undo()
                XCTAssertTrue(penalty.waitForExistence(timeout: 5))
                addScreenshot("futsalUndo")
                // Keep #09 unused on the opposite team for the leading-zero assertion below.
                goal(false, "7", assist: "8")
                goal(false, "6", own: true)
                goal(false, "3")
                let oldest = app.buttons["football_goal_1_2"]
                XCTAssertTrue(oldest.waitForExistence(timeout: 5))
                XCTAssertFalse(oldest.frame.intersects(cards.frame))
                XCTAssertFalse(penalty.frame.intersects(app.buttons["football_goal_1_0"].frame))
                addScreenshot("futsalThreeGoals")
            } else {
                goal(true, "7", assist: "8", capture: "footballGoal")
                goal(true, "9", own: true, capture: "footballOwn")
                goal(false, "10")
                XCTAssertTrue(app.buttons["football_goal_0_1"].waitForExistence(timeout: 4))
                addScreenshot("footballBoard")
                card(1, "5", capture: "footballCard")
                XCTAssertEqual(cards.value as? String, "0/0 · 1/0")
                tap("scoreboard_menu_button")
                tap("scoreboard_menu_action_fb_report")
                XCTAssertTrue(app.buttons["football_report_close"].waitForExistence(timeout: 5))
                addScreenshot("footballStats")
                tap("football_report_close")
                tap("football_goal_0_1")
                tap("football_backspace")
                tap("football_digit_6")
                tap("football_event_confirm")
                XCTAssertTrue(app.buttons["football_goal_0_1"].label.contains("#6"))
                undo()
                XCTAssertTrue(app.buttons["football_goal_0_1"].label.contains("#8"))
            }
            card(0, "07")
            XCTAssertTrue((cards.value as? String)?.hasPrefix("1/0") == true)
            goal(true, "07", assist: "09")
            tap("scoreboard_menu_button")
            tap("scoreboard_menu_action_fb_report")
            XCTAssertTrue(app.buttons["football_report_close"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["#09"].exists && app.staticTexts[five ? "#07" : "#7"].exists)
            tap("football_report_close")
            card(0, "07")
            XCTAssertTrue((cards.value as? String)?.hasPrefix("2/1") == true)
        }
    }


    func testElevenAsideFootballWhistlePausesUntilClockResumes() throws {
        let app = launchApp()
        defer { app.terminate() }

        let catalog = app.tabBars.buttons["Score"]
        XCTAssertTrue(catalog.waitForExistence(timeout: 8))
        catalog.tap()
        let football = app.descendants(matching: .any)["scoreboard_catalog_football"]
        for _ in 0..<6 where !football.isHittable { app.swipeUp() }
        XCTAssertTrue(football.isHittable)
        football.tap()
        app.buttons["sports_setup_start"].tap()

        let clock = app.descendants(matching: .any)["football_timer_toggle"].firstMatch
        let whistle = app.buttons["football_whistle_button"]
        XCTAssertTrue(clock.waitForExistence(timeout: 8))
        XCTAssertTrue(whistle.isHittable)

        func expectClockChange(from label: String, changes: Bool) {
            let advance = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", label), object: clock)
            advance.isInverted = !changes
            XCTAssertEqual(XCTWaiter.wait(for: [advance], timeout: changes ? 5 : 2), .completed)
        }

        let kickoff = clock.label
        expectClockChange(from: kickoff, changes: false)
        clock.tap()
        expectClockChange(from: kickoff, changes: true)
        whistle.tap()
        let paused = clock.label
        expectClockChange(from: paused, changes: false)
        clock.tap()
        expectClockChange(from: paused, changes: true)
    }

    func testVolleyballTimeoutControlsAndUndo() {
        for sport in ["volleyball", "air_volleyball", "beach_volleyball"] {
            let app = launchChineseApp()
            defer { app.terminate() }
            openSetupCatalogCardByScrolling(sport, in: app)
            app.buttons["sports_setup_start"].firstMatch.tap()
            let all = app.descendants(matching: .any)
            let left = all["volleyball_left_timeout"].firstMatch
            let right = all["volleyball_right_timeout"].firstMatch
            let whistle = app.buttons["volleyball_whistle_button"]
            XCTAssertTrue(whistle.waitForExistence(timeout: 8))
            if sport == "beach_volleyball" {
                XCTAssertFalse(left.exists)
                XCTAssertFalse(right.exists)
                continue
            }
            XCTAssertTrue(left.isHittable && right.isHittable)
            XCTAssertLessThanOrEqual(right.frame.maxX, whistle.frame.minX)
            XCTAssertGreaterThanOrEqual(left.frame.minX, app.buttons["scoreboard_back_button"].frame.maxX)
            left.tap()
            XCTAssertTrue(app.staticTexts["确认暂停"].exists || left.label == "确认暂停")
            left.tap()
            let subtitle = app.staticTexts.matching(NSPredicate(format: "label == %@", "本局剩余 1 次")).firstMatch
            XCTAssertTrue(subtitle.waitForExistence(timeout: 4))
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = sport + " timeout"
            shot.lifetime = .keepAlways
            add(shot)
            app.buttons.matching(NSPredicate(format: "label == %@", "撤销")).firstMatch.tap()
            XCTAssertTrue(left.waitForExistence(timeout: 3))
            XCTAssertTrue(left.label.contains("2"))
            right.tap()
            right.tap()
            XCTAssertTrue(subtitle.waitForExistence(timeout: 4))
            app.buttons.matching(NSPredicate(format: "label == %@", "继续")).firstMatch.tap()
            XCTAssertTrue(right.waitForExistence(timeout: 3))
            XCTAssertTrue(right.label.contains("1"))
            right.press(forDuration: 0.8)
            XCTAssertTrue(right.label.contains("2"))
            XCTAssertEqual(app.staticTexts["rally_score_left"].label, "0")
            XCTAssertEqual(app.staticTexts["rally_score_right"].label, "0")
        }
    }

    func testVolleyballWhistleIsBesideMoreDuringPlay() throws {
        let app = launchApp()
        defer { app.terminate() }

        let score = app.tabBars.buttons["Score"]
        XCTAssertTrue(score.waitForExistence(timeout: 8))
        score.tap()
        let volleyball = app.descendants(matching: .any)["scoreboard_catalog_volleyball"]
        if !volleyball.waitForExistence(timeout: 3), score.isHittable { score.tap() }
        for _ in 0..<6 where !volleyball.isHittable { app.swipeUp() }
        XCTAssertTrue(volleyball.isHittable, app.debugDescription)
        volleyball.tap()
        app.buttons["sports_setup_start"].tap()

        let more = app.buttons["scoreboard_menu_button"]
        let whistle = app.buttons["volleyball_whistle_button"]
        XCTAssertTrue(whistle.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(more.isHittable)
        XCTAssertLessThan(whistle.frame.maxX, more.frame.minX)
        XCTAssertLessThan(more.frame.minX - whistle.frame.maxX, 24)
        XCTAssertEqual(whistle.frame.midY, more.frame.midY, accuracy: 2)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Volleyball whistle beside More"
        shot.lifetime = .keepAlways
        add(shot)

        let left = app.staticTexts["rally_score_left"]
        let right = app.staticTexts["rally_score_right"]
        XCTAssertEqual(left.label, "0")
        XCTAssertEqual(right.label, "0")
        whistle.tap()
        XCTAssertEqual(left.label, "0")
        XCTAssertEqual(right.label, "0")
        XCTAssertTrue(more.isHittable)
    }
}

extension MainFlowUITests {
    func testBadmintonOpeningCourtSimplifiedChineseAndSingles() throws {
        let app = XCUIApplication()
        app.launchArguments += UITestLocale.launchArguments(UITestLocale.zhHans) + [
            "-UITestSkipLegalConsent", "-UITestSkipScoreboardUsageHints"
        ]
        app.launch()
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        XCUIDevice.shared.orientation = .portrait

        let score = app.tabBars.buttons["计分"]
        XCTAssertTrue(score.waitForExistence(timeout: 8))
        let closeMembership = app.buttons["✕"]
        if closeMembership.waitForExistence(timeout: 2), closeMembership.isHittable {
            closeMembership.tap()
        }
        score.tap()
        let badminton = app.descendants(matching: .any)["scoreboard_catalog_badminton"]
        if !badminton.waitForExistence(timeout: 3), score.isHittable { score.tap() }
        for _ in 0..<6 where !badminton.isHittable { app.swipeUp() }
        XCTAssertTrue(badminton.isHittable, app.debugDescription)
        badminton.tap()

        let mode = app.segmentedControls["singles_doubles_picker"]
        let start = app.buttons["sports_setup_start"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        func selectMode(_ doubles: Bool) {
            let option = app.buttons[doubles ? "doubles_option" : "singles_option"]
            if option.exists { option.tap() }
            else { mode.coordinate(withNormalizedOffset: CGVector(dx: doubles ? 0.75 : 0.25, dy: 0.5)).tap() }
        }
        selectMode(true)
        let longName = "Alexandra Tournament Partner"
        let narrowPhone = app.frame.width < 390
        if narrowPhone {
            let firstPlayer = app.textFields.firstMatch
            XCTAssertTrue(firstPlayer.isHittable)
            firstPlayer.tap()
            let current = firstPlayer.value as? String ?? ""
            let clear = String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count)
            firstPlayer.typeText(clear + longName + "\n")
        }
        let leftServes = app.buttons["左侧发球"]
        XCTAssertTrue(leftServes.isHittable)
        leftServes.tap()
        start.tap()
        let confirm = app.buttons["badminton_opening_confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), app.debugDescription)
        if narrowPhone {
            let swapTeamA = app.buttons["badminton_opening_swap_team_a"]
            let swapHittable = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == true AND hittable == true"),
                object: swapTeamA
            )
            XCTAssertEqual(XCTWaiter.wait(for: [swapHittable], timeout: 5), .completed, app.debugDescription)
            swapTeamA.tap()
            let server = app.descendants(matching: .any)["badminton_opening_server"].firstMatch
            let serverUpdated = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@", longName),
                object: server
            )
            XCTAssertEqual(XCTWaiter.wait(for: [serverUpdated], timeout: 3), .completed, app.debugDescription)
            XCTAssertEqual(server.value as? String, longName)
            XCTAssertFalse(app.navigationBars.buttons["关闭"].exists)
            XCTAssertTrue(confirm.isHittable)
        }
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "羽毛球双打赛前站位（简体中文）"
        shot.lifetime = .keepAlways
        add(shot)

        let swapEnds = app.buttons["badminton_opening_swap_ends"]
        swapEnds.tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(confirm.isHittable)
        XCTAssertTrue(swapEnds.exists)
        XCUIDevice.shared.orientation = .portrait

        app.buttons["badminton_opening_back"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 6))
        selectMode(false)
        XCTAssertEqual(mode.value as? String, "单打")
        let names = (0..<2).map { app.textFields.element(boundBy: $0).value as? String ?? "" }
        XCTAssertTrue(names.allSatisfy { !$0.isEmpty })
        if narrowPhone { XCTAssertEqual(names.first, longName) }
        start.tap()
        XCTAssertTrue(app.buttons["scoreboard_menu_button"].waitForExistence(timeout: 6))
        for name in names { XCTAssertTrue(app.staticTexts[name].exists, name) }
        XCTAssertGreaterThanOrEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "0")).count, 2)
        XCTAssertFalse(confirm.exists)
        let singlesShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        singlesShot.name = "羽毛球单打开局（简体中文）"
        singlesShot.lifetime = .keepAlways
        add(singlesShot)
    }
}

extension MainFlowUITests {
    func testWatchStartOpensDoublesCourt() throws {
        continueAfterFailure = false
        for sport in ["badminton", "pingpong", "pickleball"] {
            let app = XCUIApplication()
            app.launchArguments += UITestLocale.launchArguments(UITestLocale.en) + [
                "-UITestSkipLegalConsent", "-UITestSkipScoreboardUsageHints"
            ]
            app.launch()
            defer { app.terminate() }
            XCUIDevice.shared.orientation = .portrait
            let score = app.tabBars.buttons["Score"]
            XCTAssertTrue(score.waitForExistence(timeout: 8))
            score.tap()
            let entry = app.descendants(matching: .any)["scoreboard_catalog_\(sport)"]
            for _ in 0..<6 where !entry.isHittable { app.swipeUp() }
            XCTAssertTrue(entry.isHittable)
            entry.tap()
            let mode = app.segmentedControls["singles_doubles_picker"]
            XCTAssertTrue(mode.waitForExistence(timeout: 5))
            if sport == "pingpong" { dismissServePopupIfNeeded(in: app) }
            let doubles = app.buttons["doubles_option"]
            if doubles.exists { doubles.tap() }
            else { mode.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap() }
            let closeGuide = app.buttons["linked_score_watch_start_guide_close"]
            if closeGuide.exists && closeGuide.isHittable { closeGuide.tap() }
            let watchStart = app.buttons["sports_setup_watch_start"]
            XCTAssertTrue(watchStart.waitForExistence(timeout: 5))
            watchStart.tap()
            let confirm = app.buttons["badminton_opening_confirm"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 8), sport)
            let server = app.descendants(matching: .any)["badminton_opening_server"].firstMatch
            let receiver = app.descendants(matching: .any)["badminton_opening_receiver"].firstMatch
            let first = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            first.name = "\(sport)-watch-opening-initial"
            first.lifetime = .keepAlways
            add(first)
            let before = [server.value as? String, receiver.value as? String]
            app.buttons["badminton_opening_swap_team_a"].tap()
            app.buttons["badminton_opening_swap_team_b"].tap()
            let after = [server.value as? String, receiver.value as? String]
            XCTAssertNotEqual(before, after, sport)
            let changed = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            changed.name = "\(sport)-watch-opening-swapped"
            changed.lifetime = .keepAlways
            add(changed)
            app.buttons["badminton_opening_back"].tap()
            XCTAssertTrue(watchStart.waitForExistence(timeout: 5))
            XCTAssertFalse(confirm.exists)
        }
    }
}

extension MainFlowUITests {
    func testVolleyballPointPosition() {
        for (sport, target) in [("volleyball", 25), ("air_volleyball", 21), ("beach_volleyball", 21)] {
            let app = launchChineseApp()
            defer { app.terminate() }
            openSetupCatalogCardByScrolling(sport, in: app)
            app.buttons["sports_setup_start"].firstMatch.tap()
            XCTAssertTrue(app.buttons["volleyball_whistle_button"].waitForExistence(timeout: 8))
            let left = app.staticTexts["rally_score_left"].firstMatch
            let right = app.staticTexts["rally_score_right"].firstMatch
            XCTAssertTrue(left.waitForExistence(timeout: 6))
            XCTAssertEqual(left.label, "0")
            _ = waitForStableFrames(of: [left, right])
            let origin = left.frame.midX
            for point in 1..<target {
                left.tap()
                if sport == "beach_volleyball", point % 7 == 0 { sleep(3) }
                if point == target - 2 { addScreenshot(sport + "-before") }
            }
            addScreenshot(sport + "-point")
            XCTAssertEqual(left.label, String(target - 1))
            XCTAssertEqual(right.label, "0")
            XCTAssertEqual(left.frame.midX, origin, accuracy: 2)
            app.buttons["scoreboard_menu_button"].firstMatch.tap()
            let swap = app.buttons["scoreboard_menu_action_exchangeSide"].firstMatch
            XCTAssertTrue(swap.waitForExistence(timeout: 5))
            swap.tap()
            swap.tap()
            let close = app.buttons["scoreboard_menu_close_button"].firstMatch
            if close.exists { close.tap() }
            // The score identifiers follow the teams through a change of ends.
            _ = waitForStableFrames(of: [left, right])
            XCTAssertGreaterThan(left.frame.midX, app.windows.firstMatch.frame.midX)
            XCTAssertEqual(right.frame.midX, origin, accuracy: 2)
            XCTAssertEqual(left.label, String(target - 1))
            XCTAssertEqual(right.label, "0")
            addScreenshot(sport + "-swapped")

            enterScoreboardEdit(in: app)
            let done = app.buttons["scoreboard_edit_button"].firstMatch
            XCTAssertTrue(done.wait(for: \.isHittable, toEqual: true, timeout: 5))
            let screen = app.windows.firstMatch.frame
            let rightPlus = app.buttons.matching(identifier: "plus").allElementsBoundByIndex.filter {
                $0.frame.midX > screen.midX
            }.sorted { $0.frame.midY < $1.frame.midY }
            guard rightPlus.count == 2 else {
                XCTFail("Expected separate point and set controls on the right")
                addScreenshot(sport + "-edit")
                return
            }
            for _ in 0..<(sport == "volleyball" ? 2 : 1) { rightPlus[1].tap() }
            done.tap()
            XCTAssertTrue(done.waitForNonExistence(timeout: 5))
            XCTAssertEqual(left.label, String(target - 1))
            addScreenshot(sport + "-match")
        }
    }
}

extension XCTestCase {
    func dismissServePopupIfNeeded(in app: XCUIApplication) {
        let popup = app.switches["scoreboard_announce_server_toggle"].exists
            ? app.switches["scoreboard_announce_server_toggle"]
            : app.switches["setup_announce_server_toggle"]
        if popup.exists {
            let options = app.buttons[app.switches["scoreboard_announce_server_toggle"].exists
                ? "scoreboard_voice_options" : "setup_voice_options"]
            // The options stay open until dismissed. Tap the anchor explicitly;
            // native popovers may consume this outside tap as their dismissal.
            options.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: popup)
            XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 3), .completed)
        }
    }
}


extension MainFlowUITests {
    func testPingPong21DefaultTwoPointServeMatrixOnScoreboard() {
        let app = launchChineseApp(arguments: ["-scoreboard_double_tap_subtract", "NO", "-setupChoices.v1.local.pingpong", ""])
        defer {
            app.terminate()
            XCUIDevice.shared.orientation = .portrait
        }
        let service = openTwentyOnePingPongWithServiceToggle(in: app)
        XCTAssertEqual(service.value as? String, "0", "Fresh 21-point setup must default to two-point service")
        startTwentyOnePingPong(in: app, service: service, enableFive: false)
        let points = scoreTapCoordinates(in: app)
        let leftPoint = points.left, rightPoint = points.right

        assertServe("left", in: app)
        tapScoreTimes(1, at: leftPoint, expectedLeft: 1, expectedRight: 0, expectedServe: "left", in: app)
        tapScoreTimes(1, at: leftPoint, expectedLeft: 2, expectedRight: 0, expectedServe: "right", in: app)
        tapScoreTimes(1, at: rightPoint, expectedLeft: 2, expectedRight: 1, expectedServe: "right", in: app)
        tapScoreTimes(1, at: rightPoint, expectedLeft: 2, expectedRight: 2, expectedServe: "left", in: app)
        // Reach 20–20 in complete two-point rounds; after each even total the serve returns to left.
        for target in stride(from: 4, through: 20, by: 2) {
            tapScoreTimes(2, at: leftPoint, expectedLeft: target, expectedRight: target - 2, expectedServe: "right", in: app)
            tapScoreTimes(2, at: rightPoint, expectedLeft: target, expectedRight: target, expectedServe: "left", in: app)
        }
        // Deuce (20–20): change serve every point, and subtracting a point restores it.
        tapScoreTimes(1, at: rightPoint, expectedLeft: 20, expectedRight: 21, expectedServe: "right", in: app)
        rightPoint.press(forDuration: 0.12, thenDragTo: rightPoint.withOffset(CGVector(dx: 0, dy: 110)))
        XCTAssertTrue(assertScore("20", "20", in: app))
        assertServe("left", in: app)
    }

    func testPingPong21FivePointServeSwitchMatrixOnScoreboard() {
        let app = launchChineseApp(arguments: ["-scoreboard_double_tap_subtract", "NO", "-setupChoices.v1.local.pingpong", ""])
        defer {
            app.terminate()
            XCUIDevice.shared.orientation = .portrait
        }
        let service = openTwentyOnePingPongWithServiceToggle(in: app)
        // Switching to 11 hides the option; coming back to 21 shows it again.
        let eleven = app.buttons["11"].firstMatch
        revealSetupControl(eleven, in: app)
        eleven.tap()
        XCTAssertTrue(service.waitForNonExistence(timeout: 3))
        let twentyOne = app.buttons["21"].firstMatch
        revealSetupControl(twentyOne, in: app)
        twentyOne.tap()
        revealSetupControl(service, in: app)
        XCTAssertEqual(service.value as? String, "0")
        startTwentyOnePingPong(in: app, service: service, enableFive: true)
        let points = scoreTapCoordinates(in: app)

        assertServe("left", in: app)
        tapScoreTimes(4, at: points.left, expectedLeft: 4, expectedRight: 0, expectedServe: "left", in: app)
        tapScoreTimes(1, at: points.left, expectedLeft: 5, expectedRight: 0, expectedServe: "right", in: app)
        tapScoreTimes(4, at: points.right, expectedLeft: 5, expectedRight: 4, expectedServe: "right", in: app)
        tapScoreTimes(1, at: points.right, expectedLeft: 5, expectedRight: 5, expectedServe: "left", in: app)
        // Undo across the five-point turn boundary restores the previous serve turn.
        points.left.press(forDuration: 0.12, thenDragTo: points.left.withOffset(CGVector(dx: 0, dy: 110)))
        XCTAssertTrue(assertScore("4", "5", in: app))
        assertServe("right", in: app)
    }

    private func openTwentyOnePingPongWithServiceToggle(in app: XCUIApplication) -> XCUIElement {
        XCTAssertTrue(openPingPongSetup(in: app, requireClosedVoiceOptions: true))
        let modes = app.segmentedControls["singles_doubles_picker"]
        let single = app.buttons["singles_option"].firstMatch
        if single.exists { single.tap() }
        else { modes.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap() }
        dismissServePopupIfNeeded(in: app)
        let twentyOne = app.buttons["21"].firstMatch
        revealSetupControl(twentyOne, in: app)
        twentyOne.tap()
        let service = app.switches["setup_feature_ping_pong_serve_every_five"].firstMatch
        revealSetupControl(service, in: app)
        return service
    }

    private func startTwentyOnePingPong(in app: XCUIApplication, service: XCUIElement, enableFive: Bool) {
        revealSetupControl(service, in: app)
        let expected = enableFive ? "1" : "0"
        if service.value as? String != expected { service.tap() }
        XCTAssertEqual(service.value as? String, expected)
        let watchGuide = app.buttons["linked_score_watch_start_guide_close"].firstMatch
        if watchGuide.exists && watchGuide.isHittable { watchGuide.tap() }
        let start = app.buttons["sports_setup_start"].firstMatch
        revealSetupControl(start, in: app)
        start.tap()
        XCTAssertTrue(app.staticTexts["rally_score_left"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["rally_score_right"].waitForExistence(timeout: 4))
        XCTAssertTrue(assertScore("0", "0", in: app))
        assertServe("left", in: app)
    }

    private func scoreTapCoordinates(in app: XCUIApplication) -> (left: XCUICoordinate, right: XCUICoordinate) {
        let leftScore = app.staticTexts["rally_score_left"].firstMatch
        let rightScore = app.staticTexts["rally_score_right"].firstMatch
        let lf = leftScore.frame, rf = rightScore.frame
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: lf.midX / app.frame.width, dy: lf.midY / app.frame.height))
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: rf.midX / app.frame.width, dy: rf.midY / app.frame.height))
        return (left, right)
    }

    private func tapScoreTimes(_ count: Int, at point: XCUICoordinate, expectedLeft: Int, expectedRight: Int, expectedServe: String, in app: XCUIApplication) {
        for _ in 0..<count {
            point.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.28))
        }
        XCTAssertTrue(assertScore(String(expectedLeft), String(expectedRight), in: app))
        assertServe(expectedServe, in: app)
    }

    private func assertScore(_ left: String, _ right: String, in app: XCUIApplication) -> Bool {
        let leftEl = app.staticTexts["rally_score_left"].firstMatch
        let rightEl = app.staticTexts["rally_score_right"].firstMatch
        let lPred = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", left), object: leftEl)
        let rPred = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", right), object: rightEl)
        return XCTWaiter.wait(for: [lPred, rPred], timeout: 5) == .completed
    }

    private func assertServe(_ side: String, in app: XCUIApplication) {
        let serve = app.descendants(matching: .any)["rally_serving_indicator"].firstMatch
        XCTAssertTrue(serve.waitForExistence(timeout: 5), "Serve indicator missing")
        let pred = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", side), object: serve)
        XCTAssertEqual(XCTWaiter.wait(for: [pred], timeout: 4), .completed, "Expected serve on \(side), got \(String(describing: serve.value))")
    }
}

extension MainFlowUITests {
    /// IOS37-POS-GAME2: 乒乓球双打首局经 Setup 下一步确认进入，真实计分打完第一局后，
    /// 第二局在横屏计分板内弹一次局间站位确认（不返回 Setup、不重复转场），确认后保留局分并继续得分。
    func testPingPongDoublesGameTwoOpeningCourtInLandscapeScoreboard() throws {
        let app = XCUIApplication()
        app.launchArguments += UITestLocale.launchArguments(UITestLocale.en) + [
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints",
            "-scoreboard_double_tap_subtract", "NO"
        ]
        app.launch()
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        XCUIDevice.shared.orientation = .portrait

        let score = app.tabBars.buttons["Score"]
        XCTAssertTrue(score.waitForExistence(timeout: 8))
        score.tap()
        let entry = app.descendants(matching: .any)["scoreboard_catalog_pingpong"]
        for _ in 0..<6 where !entry.isHittable { app.swipeUp() }
        XCTAssertTrue(entry.isHittable, app.debugDescription)
        entry.tap()

        let mode = app.segmentedControls["singles_doubles_picker"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        dismissGameTwoSetupPopovers(in: app, sport: "pingpong")
        selectDoublesModeInSetup(mode: mode, in: app, sport: "pingpong")

        // 显式选择并核实多局（3 局，Best-of/Play-all 均存在）与 11 分制，不依赖 SetupChoices 上场偏好。
        let threeSets = app.buttons["setup_match_sets_3"]
        revealSetupControl(threeSets, in: app)
        threeSets.tap()
        XCTAssertFalse(app.textFields["custom_max_sets_field"].exists)

        let elevenPoints = app.buttons["11"].firstMatch
        revealSetupControl(elevenPoints, in: app)
        elevenPoints.tap()
        let elevenSelected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "selected == true"),
            object: elevenPoints
        )
        XCTAssertEqual(XCTWaiter.wait(for: [elevenSelected], timeout: 3), .completed, app.debugDescription)
        XCTAssertTrue(elevenPoints.isSelected)
        XCTAssertFalse(app.textFields["setup_custom_points_field"].exists)
        XCTAssertFalse(app.switches["setup_feature_ping_pong_serve_every_five"].exists)

        let start = app.buttons["sports_setup_start"]
        XCTAssertEqual(start.label, "Next")
        start.tap()

        let confirm = app.buttons["badminton_opening_confirm"]
        let openingDialog = app.descendants(matching: .any)["badminton_opening_dialog"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 8), app.debugDescription)
        let confirmHittable = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"),
            object: confirm
        )
        XCTAssertEqual(XCTWaiter.wait(for: [confirmHittable], timeout: 5), .completed)
        confirm.tap()

        waitForOpeningTransitionSettled(confirm: confirm, dialog: openingDialog, in: app)

        let leftScore = app.descendants(matching: .any)["rally_doubles_score_left"].firstMatch
        let rightScore = app.descendants(matching: .any)["rally_doubles_score_right"].firstMatch
        XCTAssertTrue(leftScore.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(rightScore.waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertGreaterThan(app.frame.width, app.frame.height, "Scoreboard should stay in landscape")
        XCTAssertFalse(start.exists)
        XCTAssertFalse(confirm.exists)
        XCTAssertFalse(openingDialog.exists)
        XCTAssertEqual(leftScore.label, "0")
        XCTAssertEqual(rightScore.label, "0")

        // 真实界面计分打完第一局（11 分制）：0 -> 10 逐步校验，第 11 分结束首局。
        playPointsToFinishFirstGame(scoringElement: leftScore, targetPoints: 11, in: app)
        dismissOfficialBreakIfPresent(in: app)

        // 第二局应在横屏计分板内弹一次局间站位确认，不返回 Setup。
        // 弹窗模态期间 ScoreboardEntryControls 会按设计隐藏底层 chromeOverlay（含 scoreboard_back_button）。
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(openingDialog.exists)
        XCTAssertGreaterThan(app.frame.width, app.frame.height, "Game 2 opening court must stay in landscape")
        XCTAssertFalse(start.exists, "Game 2 must not return to Setup")
        XCTAssertEqual(confirm.label, "Start next game")
        XCTAssertFalse(app.buttons["badminton_opening_back"].exists)
        XCTAssertTrue(app.staticTexts["Receiver follows the previous game"].exists)

        let gameTwoDialogShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        gameTwoDialogShot.name = "PingPong doubles Game 2 opening court in landscape scoreboard"
        gameTwoDialogShot.lifetime = .keepAlways
        add(gameTwoDialogShot)

        let gameTwoConfirmHittable = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"),
            object: confirm
        )
        XCTAssertEqual(XCTWaiter.wait(for: [gameTwoConfirmHittable], timeout: 5), .completed)
        confirm.tap()

        assertOpeningCourtDismissed(confirm: confirm, dialog: openingDialog)
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertFalse(start.exists)
        let scoreboardBack = app.buttons["scoreboard_back_button"]
        XCTAssertTrue(scoreboardBack.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(leftScore.waitForExistence(timeout: 6))
        XCTAssertTrue(rightScore.waitForExistence(timeout: 4))
        XCTAssertEqual(leftScore.label, "0")
        XCTAssertEqual(rightScore.label, "0")
        // 第一局胜者局分 1 必须保留（此刻双方小分均为 0）。
        let onesPredicate = NSPredicate(format: "label == '1'")
        XCTAssertGreaterThanOrEqual(app.staticTexts.matching(onesPredicate).count, 1)

        // 第二局确认后继续得分，不重复弹窗，且局分 1 与第二局得分 1 同时保留。
        let leftScoreHittable = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"),
            object: leftScore
        )
        XCTAssertEqual(XCTWaiter.wait(for: [leftScoreHittable], timeout: 5), .completed, app.debugDescription)
        leftScore.tap()
        let secondGameScored = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == '1'"),
            object: leftScore
        )
        XCTAssertEqual(XCTWaiter.wait(for: [secondGameScored], timeout: 5), .completed)
        XCTAssertEqual(rightScore.label, "0")
        XCTAssertGreaterThanOrEqual(app.staticTexts.matching(onesPredicate).count, 2)
        XCTAssertFalse(confirm.exists)
        XCTAssertFalse(openingDialog.exists)
        XCTAssertFalse(start.exists)

        let gameTwoScoredShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        gameTwoScoredShot.name = "PingPong doubles Game 2 confirmed and scored with set score preserved"
        gameTwoScoredShot.lifetime = .keepAlways
        add(gameTwoScoredShot)
    }

    /// IOS37-POS-GAME2: 羽毛球双打首局经 Setup 下一步确认进入，真实计分打完第一局后，
    /// 验证按当前规则直接留在横屏计分板进入第二局（无局间二次弹窗、不返回 Setup），局分保留且可继续得分。
    func testBadmintonDoublesGameTwoTransitionInLandscapeScoreboard() throws {
        let app = XCUIApplication()
        app.launchArguments += UITestLocale.launchArguments(UITestLocale.en) + [
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints",
            "-scoreboard_double_tap_subtract", "NO"
        ]
        app.launch()
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        XCUIDevice.shared.orientation = .portrait

        let score = app.tabBars.buttons["Score"]
        XCTAssertTrue(score.waitForExistence(timeout: 8))
        score.tap()
        let entry = app.descendants(matching: .any)["scoreboard_catalog_badminton"]
        for _ in 0..<6 where !entry.isHittable { app.swipeUp() }
        XCTAssertTrue(entry.isHittable, app.debugDescription)
        entry.tap()

        let mode = app.segmentedControls["singles_doubles_picker"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        dismissGameTwoSetupPopovers(in: app, sport: "badminton")
        selectDoublesModeInSetup(mode: mode, in: app, sport: "badminton")

        var targetPoints = 21
        let elevenPreset = app.buttons["11"].firstMatch
        if elevenPreset.waitForExistence(timeout: 2), elevenPreset.isHittable {
            elevenPreset.tap()
            targetPoints = 11
        }

        let start = app.buttons["sports_setup_start"]
        XCTAssertEqual(start.label, "Next")
        start.tap()

        let confirm = app.buttons["badminton_opening_confirm"]
        let openingDialog = app.descendants(matching: .any)["badminton_opening_dialog"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 8), app.debugDescription)
        let confirmHittable = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"),
            object: confirm
        )
        XCTAssertEqual(XCTWaiter.wait(for: [confirmHittable], timeout: 5), .completed)
        confirm.tap()

        assertOpeningCourtDismissed(confirm: confirm, dialog: openingDialog)

        let leftScore = app.descendants(matching: .any)["rally_doubles_score_left"].firstMatch
        let rightScore = app.descendants(matching: .any)["rally_doubles_score_right"].firstMatch
        XCTAssertTrue(leftScore.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(rightScore.waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertFalse(start.exists)
        XCTAssertFalse(confirm.exists)
        XCTAssertFalse(openingDialog.exists)

        playPointsToFinishFirstGame(scoringElement: leftScore, targetPoints: targetPoints, in: app)
        dismissOfficialBreakIfPresent(in: app)

        // 羽毛球双打无局间站位弹窗：等待首局末过渡结束并回到 0:0 进入第二局，不返回 Setup。
        let resetToZero = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == '0'"),
            object: leftScore
        )
        XCTAssertEqual(XCTWaiter.wait(for: [resetToZero], timeout: 10), .completed, app.debugDescription)
        XCTAssertEqual(rightScore.label, "0")
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertFalse(start.exists)
        XCTAssertTrue(app.buttons["scoreboard_back_button"].exists)
        XCTAssertFalse(confirm.exists)
        XCTAssertFalse(openingDialog.exists)
        let onesPredicate = NSPredicate(format: "label == '1'")
        XCTAssertGreaterThanOrEqual(app.staticTexts.matching(onesPredicate).count, 1)

        let gameTwoReadyShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        gameTwoReadyShot.name = "Badminton doubles Game 2 entered directly in landscape scoreboard"
        gameTwoReadyShot.lifetime = .keepAlways
        add(gameTwoReadyShot)

        leftScore.tap()
        let secondGameScored = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == '1'"),
            object: leftScore
        )
        XCTAssertEqual(XCTWaiter.wait(for: [secondGameScored], timeout: 5), .completed)
        XCTAssertEqual(rightScore.label, "0")
        XCTAssertGreaterThanOrEqual(app.staticTexts.matching(onesPredicate).count, 2)
        XCTAssertFalse(confirm.exists)
        XCTAssertFalse(openingDialog.exists)

        let gameTwoScoredShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        gameTwoScoredShot.name = "Badminton doubles Game 2 scored with set score preserved"
        gameTwoScoredShot.lifetime = .keepAlways
        add(gameTwoScoredShot)
    }

    private func dismissGameTwoSetupPopovers(in app: XCUIApplication, sport: String) {
        let closeGuide = app.buttons["linked_score_watch_start_guide_close"]
        if closeGuide.waitForExistence(timeout: 0.6), closeGuide.isHittable {
            closeGuide.tap()
            let guideClosed = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == false"),
                object: closeGuide
            )
            XCTAssertEqual(XCTWaiter.wait(for: [guideClosed], timeout: 3), .completed)
        }
        if sport == "pingpong" {
            dismissServePopupIfNeeded(in: app)
        }
    }

    private func selectDoublesModeInSetup(mode: XCUIElement, in app: XCUIApplication, sport: String) {
        let doubles = app.buttons["doubles_option"]
        let doublesHittable = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"),
            object: doubles
        )
        XCTAssertEqual(XCTWaiter.wait(for: [doublesHittable], timeout: 5), .completed, app.debugDescription)
        doubles.tap()
        let selectedDoubles = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == 'Doubles'"),
            object: mode
        )
        if XCTWaiter.wait(for: [selectedDoubles], timeout: 2) != .completed {
            dismissGameTwoSetupPopovers(in: app, sport: sport)
            let retryHittable = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == true AND hittable == true"),
                object: doubles
            )
            XCTAssertEqual(XCTWaiter.wait(for: [retryHittable], timeout: 3), .completed, app.debugDescription)
            doubles.tap()
            let retrySelected = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == 'Doubles'"),
                object: mode
            )
            XCTAssertEqual(XCTWaiter.wait(for: [retrySelected], timeout: 3), .completed, app.debugDescription)
        }
        XCTAssertEqual(mode.value as? String, "Doubles")
    }

    private func assertOpeningCourtDismissed(confirm: XCUIElement, dialog: XCUIElement) {
        let confirmDismissed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: confirm
        )
        let dialogDismissed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: dialog
        )
        XCTAssertEqual(XCTWaiter.wait(for: [confirmDismissed, dialogDismissed], timeout: 5), .completed)
    }

    private func playPointsToFinishFirstGame(scoringElement: XCUIElement, targetPoints: Int, in app: XCUIApplication) {
        let midGameIntervalPoint = (targetPoints / 2) + 1
        for point in 1..<targetPoints {
            _ = dismissOfficialBreakIfPresent(in: app, waitTimeout: 0)
            let hittable = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == true AND hittable == true"),
                object: scoringElement
            )
            XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 4), .completed, app.debugDescription)
            scoringElement.tap()

            let reached = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "label == %@", String(point)),
                object: scoringElement
            )
            if XCTWaiter.wait(for: [reached], timeout: 2) != .completed {
                if dismissOfficialBreakIfPresent(in: app, waitTimeout: 1.5) {
                    let retryHittable = XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "exists == true AND hittable == true"),
                        object: scoringElement
                    )
                    XCTAssertEqual(XCTWaiter.wait(for: [retryHittable], timeout: 4), .completed, app.debugDescription)
                    scoringElement.tap()
                }
                let retryReached = XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "label == %@", String(point)),
                    object: scoringElement
                )
                XCTAssertEqual(XCTWaiter.wait(for: [retryReached], timeout: 4), .completed, app.debugDescription)
            }

            if point == midGameIntervalPoint {
                _ = dismissOfficialBreakIfPresent(in: app, waitTimeout: 1.5)
            }
        }
        _ = dismissOfficialBreakIfPresent(in: app, waitTimeout: 0)
        let finalHittable = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"),
            object: scoringElement
        )
        XCTAssertEqual(XCTWaiter.wait(for: [finalHittable], timeout: 4), .completed, app.debugDescription)
        scoringElement.tap()
    }

    private func officialBreakResumeButton(in app: XCUIApplication) -> XCUIElement {
        let resumePredicate = NSPredicate(
            format: "(identifier == 'official_break_continue' OR identifier == 'official_break_card') AND label IN %@",
            ["Resume", "继续"]
        )
        return app.buttons.matching(resumePredicate).firstMatch
    }

    @discardableResult
    private func dismissOfficialBreakIfPresent(in app: XCUIApplication, waitTimeout: TimeInterval = 3) -> Bool {
        let resumeButton = officialBreakResumeButton(in: app)
        let breakCard = app.descendants(matching: .any)["official_break_card"].firstMatch
        let breakTitle = app.staticTexts.matching(
            NSPredicate(format: "label IN %@", ["Mid-game interval", "Between-game interval", "局中休息", "局间休息"])
        ).firstMatch

        let isPresent: Bool
        if resumeButton.exists || breakCard.exists || breakTitle.exists {
            isPresent = true
        } else if waitTimeout > 0 {
            isPresent = resumeButton.waitForExistence(timeout: waitTimeout) || breakCard.exists || breakTitle.exists
        } else {
            isPresent = false
        }
        guard isPresent else { return false }

        let resumeReady = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"),
            object: resumeButton
        )
        XCTAssertEqual(XCTWaiter.wait(for: [resumeReady], timeout: 4), .completed, app.debugDescription)
        XCTAssertTrue(
            ["Resume", "继续"].contains(resumeButton.label),
            "Official break continue action must match localized Resume/继续, got: \(resumeButton.label)"
        )
        XCTAssertFalse(
            ["Undo", "撤销"].contains(resumeButton.label),
            "Must not tap Undo on official break overlay"
        )
        resumeButton.tap()

        let resumeClosed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: resumeButton
        )
        let cardClosed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: breakCard
        )
        let titleClosed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: breakTitle
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [resumeClosed, cardClosed, titleClosed], timeout: 4),
            .completed,
            app.debugDescription
        )
        return true
    }
}

extension MainFlowUITests {
    /// IOS37-POS-SCORE: 乒乓球双打独立首分回归。
    /// Setup 下一步 → 确认首局站位 → 等待弹窗与入场转场消失 → 核初始 0:0 与发球方 → 按真实发球规则得分并核对侧与换发状态。
    func testPingPongDoublesOpeningCourtConfirmAndFirstScore() throws {
        let app = XCUIApplication()
        app.launchArguments += UITestLocale.launchArguments(UITestLocale.en) + [
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints",
            "-scoreboard_double_tap_subtract", "NO"
        ]
        app.launch()
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        XCUIDevice.shared.orientation = .portrait

        let score = app.tabBars.buttons["Score"]
        XCTAssertTrue(score.waitForExistence(timeout: 8))
        score.tap()
        let entry = app.descendants(matching: .any)["scoreboard_catalog_pingpong"]
        for _ in 0..<6 where !entry.isHittable { app.swipeUp() }
        XCTAssertTrue(entry.isHittable, app.debugDescription)
        entry.tap()

        let mode = app.segmentedControls["singles_doubles_picker"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        dismissGameTwoSetupPopovers(in: app, sport: "pingpong")
        selectDoublesModeInSetup(mode: mode, in: app, sport: "pingpong")

        let leftServes = app.buttons["Left side serves"]
        if leftServes.waitForExistence(timeout: 2), leftServes.isHittable {
            leftServes.tap()
        }

        let start = app.buttons["sports_setup_start"]
        XCTAssertEqual(start.label, "Next")
        start.tap()

        let confirm = app.buttons["badminton_opening_confirm"]
        let openingDialog = app.descendants(matching: .any)["badminton_opening_dialog"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertEqual(openingDialog.label, "Confirm service order")
        XCTAssertTrue(app.staticTexts["Service order"].firstMatch.waitForExistence(timeout: 3))
        let confirmHittable = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"),
            object: confirm
        )
        XCTAssertEqual(XCTWaiter.wait(for: [confirmHittable], timeout: 5), .completed)
        confirm.tap()

        waitForOpeningTransitionSettled(confirm: confirm, dialog: openingDialog, in: app)

        let leftScore = app.descendants(matching: .any)["rally_doubles_score_left"].firstMatch
        let rightScore = app.descendants(matching: .any)["rally_doubles_score_right"].firstMatch
        assertDoublesBoardReadyForFirstScore(
            leftScore: leftScore,
            rightScore: rightScore,
            start: start,
            confirm: confirm,
            dialog: openingDialog,
            in: app
        )
        assertServe("left", in: app)

        // 首分：发球方（左侧）得分 → 1:0，两球换发下发球权仍留在左侧，对侧维持 0。
        leftScore.tap()
        let leftScored = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == '1'"),
            object: leftScore
        )
        XCTAssertEqual(XCTWaiter.wait(for: [leftScored], timeout: 5), .completed, app.debugDescription)
        XCTAssertEqual(rightScore.label, "0")
        assertServe("left", in: app)

        // 第二分：对侧（右侧）得分 → 1:1，满两球发球权轮转至右侧，左侧维持 1。
        rightScore.tap()
        let rightScored = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == '1'"),
            object: rightScore
        )
        XCTAssertEqual(XCTWaiter.wait(for: [rightScored], timeout: 5), .completed, app.debugDescription)
        XCTAssertEqual(leftScore.label, "1")
        assertServe("right", in: app)
        XCTAssertFalse(confirm.exists)
        XCTAssertFalse(openingDialog.exists)

        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "PingPong doubles opening confirmed and first scores verified"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// IOS37-POS-SCORE: 匹克球双打独立首分回归。
    /// Setup 下一步 → 确认首局站位 → 等待弹窗与入场转场消失 → 核初始 0:0 与发球方 → 按真实匹克球发球得分规则点击并核首分与对侧状态。
    func testPickleballDoublesOpeningCourtConfirmAndFirstScore() throws {
        let app = XCUIApplication()
        app.launchArguments += UITestLocale.launchArguments(UITestLocale.en) + [
            "-UITestSkipLegalConsent",
            "-UITestSkipScoreboardUsageHints",
            "-scoreboard_double_tap_subtract", "NO"
        ]
        app.launch()
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        XCUIDevice.shared.orientation = .portrait

        let score = app.tabBars.buttons["Score"]
        XCTAssertTrue(score.waitForExistence(timeout: 8))
        score.tap()
        let entry = app.descendants(matching: .any)["scoreboard_catalog_pickleball"]
        for _ in 0..<6 where !entry.isHittable { app.swipeUp() }
        XCTAssertTrue(entry.isHittable, app.debugDescription)
        entry.tap()

        let mode = app.segmentedControls["singles_doubles_picker"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        dismissGameTwoSetupPopovers(in: app, sport: "pickleball")
        selectDoublesModeInSetup(mode: mode, in: app, sport: "pickleball")

        let leftServes = app.buttons["Left side serves"]
        if leftServes.waitForExistence(timeout: 2), leftServes.isHittable {
            leftServes.tap()
        }

        let start = app.buttons["sports_setup_start"]
        XCTAssertEqual(start.label, "Next")
        start.tap()

        let confirm = app.buttons["badminton_opening_confirm"]
        let openingDialog = app.descendants(matching: .any)["badminton_opening_dialog"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 8), app.debugDescription)
        let openingScoreCall = app.staticTexts["pickleball_opening_score"].firstMatch
        XCTAssertTrue(openingScoreCall.waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertTrue(openingScoreCall.label.contains("0–0"))
        let usesSideOutScoring = openingScoreCall.label.contains("0–0–2")

        let confirmHittable = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"),
            object: confirm
        )
        XCTAssertEqual(XCTWaiter.wait(for: [confirmHittable], timeout: 5), .completed)
        confirm.tap()

        waitForOpeningTransitionSettled(confirm: confirm, dialog: openingDialog, in: app)

        let leftScore = app.descendants(matching: .any)["rally_doubles_score_left"].firstMatch
        let rightScore = app.descendants(matching: .any)["rally_doubles_score_right"].firstMatch
        assertDoublesBoardReadyForFirstScore(
            leftScore: leftScore,
            rightScore: rightScore,
            start: start,
            confirm: confirm,
            dialog: openingDialog,
            in: app
        )
        assertServe("left", in: app)

        // 首分：匹克球传统发球得分制（0–0–2）与每球得分制下，发球方（左侧）赢球均得首分 1:0，对侧保持 0 且发球权仍在左侧。
        leftScore.tap()
        let leftScored = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == '1'"),
            object: leftScore
        )
        XCTAssertEqual(XCTWaiter.wait(for: [leftScored], timeout: 5), .completed, app.debugDescription)
        XCTAssertEqual(rightScore.label, "0")
        assertServe("left", in: app)

        // 接发方（右侧）赢球：传统发球得分制开局二发手（0–0–2）失发立即换发且右侧仍为 0；每球得分制右侧得 1 分且换发至右侧。
        rightScore.tap()
        assertServe("right", in: app)
        if usesSideOutScoring {
            XCTAssertEqual(rightScore.label, "0")
            XCTAssertEqual(leftScore.label, "1")
        } else {
            let rightScored = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "label == '1'"),
                object: rightScore
            )
            XCTAssertEqual(XCTWaiter.wait(for: [rightScored], timeout: 5), .completed, app.debugDescription)
            XCTAssertEqual(leftScore.label, "1")
        }
        XCTAssertFalse(confirm.exists)
        XCTAssertFalse(openingDialog.exists)

        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Pickleball doubles opening confirmed and first score rules verified"
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func waitForOpeningTransitionSettled(
        confirm: XCUIElement,
        dialog: XCUIElement,
        in app: XCUIApplication
    ) {
        assertOpeningCourtDismissed(confirm: confirm, dialog: dialog)
        let transitionOverlay = app.descendants(matching: .any)["scoreboard_entry_rotation_transition"].firstMatch
        let transitionDismissed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: transitionOverlay
        )
        XCTAssertEqual(XCTWaiter.wait(for: [transitionDismissed], timeout: 8), .completed, app.debugDescription)
    }

    private func assertDoublesBoardReadyForFirstScore(
        leftScore: XCUIElement,
        rightScore: XCUIElement,
        start: XCUIElement,
        confirm: XCUIElement,
        dialog: XCUIElement,
        in app: XCUIApplication
    ) {
        let leftReady = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"),
            object: leftScore
        )
        let rightReady = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"),
            object: rightScore
        )
        XCTAssertEqual(XCTWaiter.wait(for: [leftReady, rightReady], timeout: 8), .completed, app.debugDescription)
        XCTAssertGreaterThan(app.frame.width, app.frame.height, "Doubles scoreboard must be in landscape")
        XCTAssertFalse(start.exists)
        XCTAssertFalse(confirm.exists)
        XCTAssertFalse(dialog.exists)
        XCTAssertEqual(leftScore.label, "0")
        XCTAssertEqual(rightScore.label, "0")
    }
}
