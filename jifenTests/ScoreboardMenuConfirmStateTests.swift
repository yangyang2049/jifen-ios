import XCTest
import ScoreCore
@testable import jifen

@MainActor
final class ScoreboardMenuConfirmStateTests: XCTestCase {
    func testVoiceOptionsRequireEnabledVoiceControlAndVisibleContent() {
        let cases = [("zh", false, true), ("zh-Hans", false, true), ("zh-Hant", false, true),
                     ("en", false, false), ("ja", false, false), ("fr", false, false),
                     ("en", true, true), ("ja", true, true), ("zh-Hant", true, true)]
        for (language, hasServeOption, hasVisibleContent) in cases {
            for isVoiceControl in [false, true] {
                for enabled in [false, true] {
                    XCTAssertEqual(SportsVoiceOptionsPolicy.canPresent(
                        isVoiceControl: isVoiceControl, isVoiceEnabled: enabled,
                        hasServeOption: hasServeOption, appLanguage: language
                    ), isVoiceControl && enabled && hasVisibleContent,
                    "language=\(language), voice=\(isVoiceControl), enabled=\(enabled), serve=\(hasServeOption)")
                }
            }
        }
    }

    func testArmThenConfirmExecutes() {
        let state = ScoreboardMenuConfirmState()
        state.prepare(forMenuAction: "reset")
        XCTAssertFalse(state.armOrConfirm(.reset))
        XCTAssertTrue(state.resetConfirming)

        state.prepare(forMenuAction: "reset")
        XCTAssertTrue(state.armOrConfirm(.reset))
        XCTAssertNil(state.pending)
    }

    func testSwitchingConfirmActionReArms() {
        let state = ScoreboardMenuConfirmState()
        state.prepare(forMenuAction: "reset")
        XCTAssertFalse(state.armOrConfirm(.reset))

        state.prepare(forMenuAction: "endGame")
        XCTAssertFalse(state.finishConfirming)
        XCTAssertFalse(state.armOrConfirm(.finish))
        XCTAssertTrue(state.finishConfirming)
        XCTAssertFalse(state.resetConfirming)
    }

    func testNonConfirmActionClearsPending() {
        let state = ScoreboardMenuConfirmState()
        state.prepare(forMenuAction: ScoreboardMenuActionID.exchangeSide.rawValue)
        XCTAssertFalse(state.armOrConfirm(.exchangeSide))
        XCTAssertTrue(state.exchangeConfirming)

        state.prepare(forMenuAction: "undo")
        XCTAssertNil(state.pending)
    }

    func testSharedExchangeMenuUsesTheTypedSingularActionID() throws {
        let items = ScoreboardMenuItemBuilder.defaultItems(showExchangeSide: true)
        let exchangeItem = try XCTUnwrap(items.first { $0.action == ScoreboardMenuActionID.exchangeSide.rawValue })
        XCTAssertEqual(exchangeItem.action, "exchangeSide")
        XCTAssertFalse(items.contains { $0.action == "exchangeSides" })
        XCTAssertEqual(
            ScoreboardMenuConfirmAction.fromMenuAction(exchangeItem.action),
            .exchangeSide
        )
    }

    func testEndGameMapsToFinish() {
        XCTAssertEqual(ScoreboardMenuConfirmAction.fromMenuAction("endGame"), .finish)
        XCTAssertEqual(ScoreboardMenuConfirmAction.fromMenuAction("finish"), .finish)
    }

    func testClear() {
        let state = ScoreboardMenuConfirmState()
        _ = state.armOrConfirm(.settleMatch)
        state.clear()
        XCTAssertNil(state.pending)
    }

    func testDefaultScoreboardMenuIncludesSharedScreenshotAction() {
        let items = ScoreboardMenuItemBuilder.defaultItems()
        XCTAssertEqual(items.filter { $0.action == "screenshot" }.count, 1)
    }

    func testExpiredTapCannotConfirmBeforeTheDismissTaskHasRun() {
        let state = ScoreboardMenuConfirmState(confirmationDuration: .zero)
        XCTAssertFalse(state.armOrConfirm(.reset))
        // Both taps occur on this main-actor turn, with no chance to run the timer.
        XCTAssertFalse(state.armOrConfirm(.reset))
        XCTAssertNil(state.pending)
    }

    func testConfirmationAutomaticallyExpires() async throws {
        let state = ScoreboardMenuConfirmState(confirmationDuration: .milliseconds(20))
        XCTAssertFalse(state.armOrConfirm(.reset))
        XCTAssertTrue(state.resetConfirming)

        try await Task.sleep(for: .milliseconds(40))

        XCTAssertNil(state.pending)
        XCTAssertFalse(state.resetConfirming)
    }

    func testTerminalHoldReleasesAfterConfiguredDelay() async throws {
        let hold = ScoreboardTerminalHold<Int>(duration: .milliseconds(20))
        var released = false

        hold.begin(11) { released = true }
        XCTAssertEqual(hold.value, 11)

        try await Task.sleep(for: .milliseconds(40))

        XCTAssertNil(hold.value)
        XCTAssertTrue(released)
    }

    func testTerminalHoldCancellationDoesNotReleaseStaleTransition() async throws {
        let hold = ScoreboardTerminalHold<Int>(duration: .milliseconds(20))
        var released = false
        hold.begin(11) { released = true }

        hold.cancel()
        try await Task.sleep(for: .milliseconds(40))

        XCTAssertNil(hold.value)
        XCTAssertFalse(released)
    }

    func testScreenshotIsAllowedWhileScoringIsLocked() {
        XCTAssertTrue(ScoreboardMenuActionPolicy.isAllowedWhileScoringLocked("screenshot"))
        XCTAssertFalse(ScoreboardMenuActionPolicy.isAllowedWhileScoringLocked("undo"))
        XCTAssertFalse(ScoreboardMenuActionPolicy.isAllowedWhileScoringLocked("reset"))
        XCTAssertFalse(ScoreboardMenuActionPolicy.isAllowedWhileScoringLocked("endGame"))
    }

    func testSettlementAppearsBeforeResetAndEndGame() throws {
        let items = ScoreboardMenuItemBuilder.defaultItems(
            showEndGame: true,
            showExchangeSide: false,
            showWhistle: false,
            showScreenshot: false,
            showDisplaySettings: false,
            showSettleMatch: true
        )
        let ordered = ScoreboardMenuItemBuilder.orderedMatchItems(
            items.filter { $0.group == .match }
        )

        XCTAssertEqual(ordered.suffix(3).map(\.action), ["settleMatch", "reset", "endGame"])
    }

    func testSnookerRecordAndSettlementPrecedeResetAndFinish() {
        let items = ScoreboardMenuItemBuilder.defaultItems(
            showEndGame: true,
            showExchangeSide: false,
            showWhistle: false,
            showScreenshot: false,
            showDisplaySettings: false,
            extraItems: [
                ScoreboardMenuItem(
                    title: "记录",
                    action: "frameRecord",
                    group: .match
                ),
                ScoreboardMenuItem(
                    title: "结算本局",
                    action: "settleFrame",
                    group: .match
                )
            ]
        )
        let ordered = ScoreboardMenuItemBuilder.orderedMatchItems(
            items.filter { $0.group == .match }
        )

        XCTAssertEqual(ordered.suffix(4).map(\.action), ["frameRecord", "settleFrame", "reset", "endGame"])
    }

    func testScoreEditingFollowsUndoBeforeResetAndFinish() {
        let actions = ["scoreboardEdit", "undo", "nineBallBreaker", "reset", "endGame"]
        let items = actions.map { ScoreboardMenuItem(title: $0, action: $0, group: .match) }
        XCTAssertEqual(ScoreboardMenuItemBuilder.orderedMatchItems(items).map(\.action),
                       ["undo", "scoreboardEdit", "nineBallBreaker", "reset", "endGame"])
    }

    func testAndroid31MatchOrderingSupportsSortedAndTrailingActions() {
        let items = ScoreboardMenuItemBuilder.defaultItems(
            showEndGame: true,
            showExchangeSide: true,
            showWhistle: false,
            showScreenshot: false,
            showDisplaySettings: false,
            extraItems: [
                ScoreboardMenuItem(title: "Cards", action: "cards", group: .match, sortOrder: 30),
                ScoreboardMenuItem(title: "Pause", action: "pause", group: .match, sortOrder: 20),
                ScoreboardMenuItem(title: "Extra time", action: "extra", group: .match, sortOrder: 10, placeAtEnd: true)
            ]
        )
        let ordered = ScoreboardMenuItemBuilder.orderedMatchItems(
            items.filter { $0.group == .match }
        )

        XCTAssertEqual(ordered.first?.action, "undo")
        XCTAssertLessThan(
            ordered.firstIndex { $0.action == "pause" }!,
            ordered.firstIndex { $0.action == "cards" }!
        )
        XCTAssertLessThan(
            ordered.firstIndex { $0.action == "reset" }!,
            ordered.firstIndex { $0.action == "endGame" }!
        )
        XCTAssertEqual(ordered.suffix(3).map(\.action), ["extra", "reset", "endGame"])
    }

    func testClockFollowsVoiceInTopStrip() {
        let items = [
            ScoreboardMenuItem(title: "Invite", action: "invite", group: .sync),
            ScoreboardMatchClockSupport.menuItem(for: .simpleScore, session: nil),
            ScoreboardMenuItem(title: "Voice", action: "voiceAnnouncement", group: .sync)
        ]
        XCTAssertEqual(ScoreboardMenuItemBuilder.orderedTop(items).map(\.action),
                       ["voiceAnnouncement", "toggleMatchTime", "invite"])
        XCTAssertTrue(ScoreboardMenuItemBuilder.orderedTools(items).isEmpty)
    }

    func testResponsiveMenuOrderAndTools() {
        for (count, sizes) in [(5,[3,2]), (7,[3,4]), (8,[4,4]), (10,[4,4,2])] {
            let rows = balancedMenuRows(Array(0..<count), wide: true)
            XCTAssertEqual(rows.map(\.count), sizes)
            XCTAssertEqual(rows.flatMap { $0 }, Array(0..<count))
        }
        for actions in [
            ["undo", "edit", "frameRecord", "correctShooter", "rerack", "settleFrame", "reset", "endGame"],
            ["undo", "edit", "exchangeSide", "pause", "cards", "toggleReceiverIndicator", "reset", "endGame"]
        ] {
            let items = actions.map { ScoreboardMenuItem(title: $0, action: $0, group: .match) }
            XCTAssertEqual(ScoreboardMenuItemBuilder.orderedMatchItems(items).map(\.action), actions)
            var wide = actions
            let moved = wide.remove(at: 5)
            wide.insert(moved, at: 3)
            XCTAssertEqual(ScoreboardMenuItemBuilder.orderedMatchItems(items, wide: true).map(\.action), wide)
        }
        let tools = ["screenshot", "layout", "whistle"].map {
            ScoreboardMenuItem(title: $0, action: $0, group: $0 == "layout" ? .match : .tools)
        }
        XCTAssertEqual(ScoreboardMenuItemBuilder.orderedTools(tools).map(\.action), ["whistle", "layout", "screenshot"])
    }

    func testReadOnlyLinkedBilliardsDisablesMutatingMenuItemsButKeepsRecordVisible() {
        let items = ScoreboardMenuItemBuilder.defaultItems(
            showEndGame: true,
            showExchangeSide: true,
            showWhistle: false,
            showScreenshot: false,
            showDisplaySettings: true,
            scoringEnabled: false,
            extraItems: [
                ScoreboardMenuItem(title: "记录", action: "frameRecord", group: .match),
                ScoreboardMenuItem(title: "结算本局", action: "settleFrame", group: .match)
            ]
        )

        for action in ["undo", "exchangeSide", "reset", "endGame", "settleFrame"] {
            XCTAssertEqual(items.first { $0.action == action }?.enabled, false)
        }
        XCTAssertEqual(items.first { $0.action == "frameRecord" }?.enabled, true)
        XCTAssertEqual(items.first { $0.action == "displaySettings" }?.enabled, true)
    }

    func testOfficialBreakPreservesScoreWidthOnCompactScreens() {
        for width: CGFloat in [320, 390, 480, 560, 640, 760, 804, 1024] {
            let inset = OfficialBreakPanel.inset(halfWidth: width / 2)
            XCTAssertEqual(inset, min(140, max(0, width / 2 - 240)))
            XCTAssertEqual(CourtScoreInsets(breakInset: inset).inner, max(74, inset + 6))
        }
        XCTAssertEqual(OfficialBreakPanel.fittedWidth(viewport: 480), 208)
        XCTAssertEqual(OfficialBreakPanel.fittedWidth(viewport: 804), 280)
    }

    func testDoublesScoreFontLimitsAndStatsScaleFollowRowHeight() {
        // 对齐鸿蒙 getDoublesMainScoreFontLimit：行高 60 时上限 (52 / 1.08) 向下取整 = 48；矮行按 24 兜底。
        XCTAssertEqual(ScoreboardLayoutMetrics.doublesSecondaryFontLimit(rowHeight: 60), 48)
        XCTAssertEqual(ScoreboardLayoutMetrics.doublesSecondaryFontLimit(rowHeight: 20), 24)
        // 网球双打：内容高 52、局分 34 + 盘分框 54 + 间距 8 = 96 → 缩放 52/96。
        XCTAssertEqual(
            TennisScoreRow.doublesStatsScale(rowHeight: 60, gameLineHeight: 34, setBoxSize: 54, gap: 8, showsSets: true),
            52 / 96,
            accuracy: 0.0001
        )
        // 只显示局分时不为隐藏盘分留位；空间充足时不放大。
        XCTAssertEqual(
            TennisScoreRow.doublesStatsScale(rowHeight: 60, gameLineHeight: 34, setBoxSize: 54, gap: 8, showsSets: false),
            1
        )
        XCTAssertEqual(
            TennisScoreRow.doublesStatsScale(rowHeight: 200, gameLineHeight: 34, setBoxSize: 54, gap: 8, showsSets: true),
            1
        )
    }

    func testOfficialBreakOverlayKeepsAdministrativeTitleAndUndoForEveryKind() {
        let timeout = OfficialBreakState(
            sport: .pingpong,
            kind: .timeout,
            durationSeconds: 60,
            subjectName: "张三",
            title: "暂停 · 张三"
        )
        let medical = OfficialBreakState(
            sport: .pingpong,
            kind: .medical,
            durationSeconds: 600
        )

        XCTAssertEqual(
            OfficialBreakOverlayPresentation.title(for: timeout),
            "\(NSLocalizedString("timeout", value: "暂停", comment: "")) · 张三"
        )
        XCTAssertEqual(
            OfficialBreakOverlayPresentation.title(for: medical),
            NSLocalizedString("medical_timeout", value: "医疗暂停", comment: "")
        )
        XCTAssertTrue(OfficialBreakOverlayPresentation.showsUndo(for: timeout))
        XCTAssertTrue(OfficialBreakOverlayPresentation.showsUndo(for: medical))
    }

    func testFinishedDoudizhuUndoPolicyLeavesScoreAndRecordTimelineUntouched() {
        var scores = [12, -6, -6]
        var actionLog = ["round", "finish"]
        var detailedActionCount = 2

        let performed = DoudizhuUndoPolicy.performIfAllowed(gameFinished: true) {
            scores = [0, 0, 0]
            actionLog.removeLast()
            detailedActionCount -= 1
        }

        XCTAssertFalse(performed)
        XCTAssertEqual(scores, [12, -6, -6])
        XCTAssertEqual(actionLog, ["round", "finish"])
        XCTAssertEqual(detailedActionCount, 2)
        XCTAssertFalse(DoudizhuUndoPolicy.isAllowed(gameFinished: true))
        XCTAssertTrue(DoudizhuUndoPolicy.isAllowed(gameFinished: false))
    }

    func testFinishedNineBallUndoPolicyLeavesStateAndCommittedTimelineUntouched() {
        var scores = [9, 5, 2]
        var actionLog = ["normal_win", "finish"]
        var committedRecordID: String? = "nine-ball-finished"

        let performed = NineBallUndoPolicy.performIfAllowed(
            finished: true,
            gameOverPresented: true
        ) {
            scores[0] = 0
            actionLog.removeLast()
            committedRecordID = nil
            return true
        }

        XCTAssertFalse(performed)
        XCTAssertEqual(scores, [9, 5, 2])
        XCTAssertEqual(actionLog, ["normal_win", "finish"])
        XCTAssertEqual(committedRecordID, "nine-ball-finished")
        XCTAssertFalse(NineBallUndoPolicy.isAllowed(finished: true, gameOverPresented: false))
        XCTAssertFalse(NineBallUndoPolicy.isAllowed(finished: false, gameOverPresented: true))
        XCTAssertTrue(NineBallUndoPolicy.isAllowed(finished: false, gameOverPresented: false))
    }

    func testBasketballMenuKeepsSwapSidesInMatchGroupRemovesWhistleAndAddsAutoBuzzer() throws {
        let enabledItems = BasketballMenuItemPolicy.items(
            resetConfirming: false,
            exchangeConfirming: false,
            finishConfirming: false,
            autoBuzzerEnabled: true,
            finished: false,
            sharingActive: false
        )
        let orderedMatch = ScoreboardMenuItemBuilder.orderedMatchItems(
            enabledItems.filter { $0.group == .match }
        )
        XCTAssertEqual(
            orderedMatch.map(\.action),
            ["undo", ScoreboardMenuActionID.exchangeSide.rawValue, "reset", "endGame"]
        )

        let tools = enabledItems.filter { $0.group == .tools }
        XCTAssertFalse(tools.contains { $0.action == "whistle" })
        XCTAssertFalse(tools.contains { $0.action == ScoreboardMenuActionID.exchangeSide.rawValue })

        let exchange = try XCTUnwrap(orderedMatch.first { $0.action == ScoreboardMenuActionID.exchangeSide.rawValue })
        XCTAssertTrue(exchange.enabled)
        XCTAssertFalse(exchange.confirming)
        XCTAssertTrue(exchange.keepDialogOpen)

        let autoBuzzer = try XCTUnwrap(tools.first { $0.action == BasketballMenuItemPolicy.autoBuzzerActionID })
        XCTAssertEqual(autoBuzzer.icon, "bell.fill")
        XCTAssertNotNil(autoBuzzer.activeColor)
        XCTAssertTrue(autoBuzzer.enabled)
        XCTAssertTrue(autoBuzzer.keepDialogOpen)

        let disabledFinishedItems = BasketballMenuItemPolicy.items(
            resetConfirming: false,
            exchangeConfirming: true,
            finishConfirming: false,
            autoBuzzerEnabled: false,
            finished: true,
            sharingActive: false
        )
        let disabledMatch = disabledFinishedItems.filter { $0.group == .match }
        let disabledExchange = try XCTUnwrap(disabledMatch.first { $0.action == ScoreboardMenuActionID.exchangeSide.rawValue })
        XCTAssertFalse(disabledExchange.enabled)
        XCTAssertTrue(disabledExchange.confirming)

        let disabledTools = disabledFinishedItems.filter { $0.group == .tools }
        XCTAssertFalse(disabledTools.contains { $0.action == ScoreboardMenuActionID.exchangeSide.rawValue })
        let disabledAutoBuzzer = try XCTUnwrap(disabledTools.first { $0.action == BasketballMenuItemPolicy.autoBuzzerActionID })
        XCTAssertEqual(disabledAutoBuzzer.icon, "bell.slash")
        XCTAssertNil(disabledAutoBuzzer.activeColor)
        XCTAssertTrue(disabledAutoBuzzer.enabled)
    }

    func testBasketballFoulDotRowsAndBottomStatsLayout() {
        XCTAssertEqual(BasketballTeamPanelStatsLayout.foulDotRows(limit: 5), [[0, 1, 2, 3, 4]])
        XCTAssertEqual(
            BasketballTeamPanelStatsLayout.foulDotRows(limit: 10),
            [[0, 1, 2, 3, 4], [5, 6, 7, 8, 9]]
        )
        XCTAssertEqual(
            BasketballTeamPanelStatsLayout.foulDotRows(limit: 12),
            [[0, 1, 2, 3, 4], [5, 6, 7, 8, 9]]
        )
        XCTAssertEqual(BasketballTeamPanelStatsLayout.timeoutBottomPadding, ScoreboardConstants.buttonPadding)
        XCTAssertGreaterThan(
            BasketballTeamPanelStatsLayout.foulBottomPadding(usesPadLayout: false),
            ScoreboardConstants.buttonPadding + ScoreboardConstants.buttonSize
        )
        XCTAssertGreaterThan(
            BasketballTeamPanelStatsLayout.foulBottomPadding(usesPadLayout: true),
            ScoreboardConstants.buttonPadding + ScoreboardConstants.buttonSize
        )
    }

    func testBasketballMainClockExpirationSoundsBeforeOvertimeConfirmation() {
        var fiveVFive = BasketballMatchEngine.initial(leftName: "A", rightName: "B", gameMode: .fiveVFive)
        fiveVFive.gameRunning = true
        fiveVFive.shotRunning = true
        fiveVFive.gameTimeSeconds = 1
        XCTAssertTrue(BasketballSessionStore.mainClockExpires(from: fiveVFive, with: .tickClock))

        fiveVFive.currentPeriod = 4
        fiveVFive.leftScore = 10
        fiveVFive.rightScore = 10
        let tiedFourthQuarter = BasketballMatchEngine.tickClock(fiveVFive)
        XCTAssertTrue(tiedFourthQuarter.periodEnded)
        XCTAssertTrue(tiedFourthQuarter.canAdvancePeriod)
        XCTAssertFalse(tiedFourthQuarter.isOvertime)
        XCTAssertEqual(tiedFourthQuarter.gameTimeSeconds, 0)
        XCTAssertTrue(BasketballSessionStore.mainClockExpires(from: fiveVFive, with: .tickClock))
        XCTAssertFalse(BasketballSessionStore.mainClockExpires(from: tiedFourthQuarter, with: .advanceToNextPeriod))
        XCTAssertFalse(BasketballSessionStore.mainClockExpires(from: tiedFourthQuarter, with: .tickClock))
        XCTAssertFalse(BasketballSessionStore.mainClockExpires(from: fiveVFive, with: .finish))
        XCTAssertFalse(BasketballSessionStore.mainClockExpires(from: fiveVFive, with: .reset))

        var overtime = BasketballMatchEngine.advanceToNextPeriod(tiedFourthQuarter)
        XCTAssertTrue(overtime.isOvertime)
        XCTAssertFalse(overtime.gameRunning)
        overtime.gameRunning = true
        overtime.gameTimeSeconds = 1
        XCTAssertTrue(BasketballSessionStore.mainClockExpires(from: overtime, with: .tickClock))
        overtime.gameRunning = false
        XCTAssertFalse(BasketballSessionStore.mainClockExpires(from: overtime, with: .tickClock))

        fiveVFive.gameTimeSeconds = 100
        fiveVFive.shotTimeSeconds = 1
        XCTAssertFalse(BasketballSessionStore.mainClockExpires(from: fiveVFive, with: .tickClock))
    }

    func testBasketballMainClockExpirationExcludesThreeOnThreeOvertimeShotClock() {
        var threeXThree = BasketballMatchEngine.initial(leftName: "A", rightName: "B", gameMode: .threeXThree)
        threeXThree.gameRunning = true
        threeXThree.shotRunning = true
        threeXThree.gameTimeSeconds = 1
        XCTAssertTrue(BasketballSessionStore.mainClockExpires(from: threeXThree, with: .tickClock))
        let ended = BasketballMatchEngine.tickClock(threeXThree)
        XCTAssertTrue(ended.periodEnded)
        XCTAssertFalse(ended.isOvertime)
        XCTAssertFalse(BasketballSessionStore.mainClockExpires(from: ended, with: .advanceToNextPeriod))
        var overtime = BasketballMatchEngine.advanceToNextPeriod(ended)
        XCTAssertTrue(overtime.isOvertime)
        overtime.gameRunning = true
        overtime.shotRunning = true
        overtime.shotTimeSeconds = 1
        XCTAssertFalse(BasketballSessionStore.mainClockExpires(from: overtime, with: .tickClock))
    }

    func testBasketballAutoBuzzerPreferenceDefaultsOnPersistsAndResets() throws {
        let suite = "basketball-auto-buzzer-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let preferences = PreferencesManager(defaults: defaults)
        XCTAssertTrue(preferences.basketballAutoBuzzerEnabled)

        preferences.basketballAutoBuzzerEnabled = false
        XCTAssertFalse(PreferencesManager(defaults: defaults).basketballAutoBuzzerEnabled)

        preferences.resetToOfflineReleaseDefaults()
        XCTAssertTrue(PreferencesManager(defaults: defaults).basketballAutoBuzzerEnabled)
    }

    func testMenuVoicePopupDoesNotAutoOpenOnAppearOrPreferenceRestore() {
        var state = ScoreboardMenuVoicePopupState()
        // 打开菜单且语音已开时不自动弹出。
        state.reset()
        XCTAssertFalse(state.isVisible)
        XCTAssertFalse(state.pendingUserEnable)

        // 偏好恢复或联动同步把语音置为 true，不得自动弹出。
        state.handleVoiceEnabledChange(true, hasVoiceOptions: true)
        XCTAssertFalse(state.isVisible)
        XCTAssertFalse(state.pendingUserEnable)
    }

    func testMenuVoicePopupSupportsActiveEnableManualToggleTimeoutAndNonVoiceDismiss() {
        var state = ScoreboardMenuVoicePopupState()

        // 用户主动点击下拉箭头：打开 -> 关闭 -> 重开。
        state.toggleManual(hasVoiceOptions: true)
        XCTAssertTrue(state.isVisible)
        state.toggleManual(hasVoiceOptions: true)
        XCTAssertFalse(state.isVisible)
        state.toggleManual(hasVoiceOptions: true)
        XCTAssertTrue(state.isVisible)

        // 点击非语音菜单项（如撤销/重置）时收起浮层并清挂起标记。
        state.handleNonVoiceActionTap()
        XCTAssertFalse(state.isVisible)
        XCTAssertFalse(state.pendingUserEnable)

        // 用户主动把语音从关切到开：挂起令牌到位后收到 enabled=true 才弹出。
        let token = state.handleVoiceActionTap(currentlyEnabled: false)
        XCTAssertNotNil(token)
        XCTAssertTrue(state.pendingUserEnable)
        XCTAssertFalse(state.isVisible)
        state.handleVoiceEnabledChange(true, hasVoiceOptions: true)
        XCTAssertTrue(state.isVisible)
        XCTAssertFalse(state.pendingUserEnable)

        // 关闭语音立即收起。
        XCTAssertNil(state.handleVoiceActionTap(currentlyEnabled: true))
        XCTAssertFalse(state.isVisible)
        state.handleVoiceEnabledChange(false, hasVoiceOptions: false)
        XCTAssertFalse(state.isVisible)

        // 主动开启被拦截（未切换为 true）且超时后，后续偏好恢复不得误弹。
        let failedToken = state.handleVoiceActionTap(currentlyEnabled: false)
        XCTAssertNotNil(failedToken)
        if let failedToken {
            state.expirePendingUserEnable(token: failedToken)
        }
        XCTAssertFalse(state.pendingUserEnable)
        state.handleVoiceEnabledChange(true, hasVoiceOptions: true)
        XCTAssertFalse(state.isVisible)

        // 过期令牌不得误清更新一次的用户点击。
        let firstToken = state.handleVoiceActionTap(currentlyEnabled: false)
        let secondToken = state.handleVoiceActionTap(currentlyEnabled: false)
        XCTAssertNotEqual(firstToken, secondToken)
        if let firstToken {
            state.expirePendingUserEnable(token: firstToken)
        }
        XCTAssertTrue(state.pendingUserEnable)
        state.handleVoiceEnabledChange(true, hasVoiceOptions: true)
        XCTAssertTrue(state.isVisible)

        // 无可用选项时手动点击也不弹出。
        state.dismiss()
        XCTAssertFalse(state.isVisible)
        state.toggleManual(hasVoiceOptions: false)
        XCTAssertFalse(state.isVisible)
    }
}
