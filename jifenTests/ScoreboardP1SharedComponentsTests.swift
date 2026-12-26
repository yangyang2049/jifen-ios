import ScoreCore
import SwiftUI
import XCTest
@testable import jifen

@MainActor
final class ScoreboardP1SharedComponentsTests: XCTestCase {
    // MARK: - ScoreboardAppearance split parity

    func testScoreboardAppearanceSplitPreservesThemeStyleAndTypographyContracts() {
        let classic = ScoreboardTheme.defaultTheme.palette
        XCTAssertNotNil(classic.left)
        XCTAssertNotNil(classic.right)

        let styleID = ScoreboardStyleID(gameType: .badminton)
        let capabilities = ScoreboardStyleV2Registry.capabilities(for: styleID)
        XCTAssertNotNil(capabilities)
        XCTAssertFalse(capabilities?.slotKeys.isEmpty ?? true)

        let preference = ScoreboardTypographyPreference.default(font: .default)
        XCTAssertEqual(preference.scoreMultiplier, 1.0, accuracy: 0.001)
        XCTAssertEqual(preference.nameMultiplier, 1.0, accuracy: 0.001)

        let snapshot = ScoreboardAppearanceSnapshot.current(styleID: styleID)
        XCTAssertEqual(snapshot.styleProfileV2.themeCode, snapshot.theme.rawValue)

        let breakState = OfficialBreakState(
            sport: .badminton,
            kind: .timeout,
            durationSeconds: 60,
            subjectName: "Team A"
        )
        XCTAssertTrue(OfficialBreakOverlayPresentation.title(for: breakState).contains("Team A"))
        XCTAssertTrue(OfficialBreakOverlayPresentation.showsUndo(for: breakState))
    }

    // MARK: - ScoreboardDoubleBackExitGuard

    func testDoubleBackExitGuardWindowConfirmExpiryAndReset() {
        var guardState = ScoreboardDoubleBackExitGuard(window: 2.0)
        let t0 = Date(timeIntervalSince1970: 1_000)

        XCTAssertFalse(guardState.isArmed(at: t0))
        XCTAssertNil(guardState.remainingInterval(at: t0))

        // First press arms window without exiting.
        XCTAssertFalse(guardState.armOrConfirm(at: t0))
        XCTAssertTrue(guardState.isArmed(at: t0.addingTimeInterval(1.25)))
        XCTAssertEqual(guardState.remainingInterval(at: t0.addingTimeInterval(1.25)) ?? -1, 0.75, accuracy: 0.001)

        // Second press within window confirms exit and clears armed state.
        XCTAssertTrue(guardState.armOrConfirm(at: t0.addingTimeInterval(1.25)))
        XCTAssertFalse(guardState.isArmed(at: t0.addingTimeInterval(1.3)))

        // Press after expiry re-arms instead of exiting.
        XCTAssertFalse(guardState.armOrConfirm(at: t0.addingTimeInterval(5.0)))
        XCTAssertFalse(guardState.armOrConfirm(at: t0.addingTimeInterval(7.5)))
        XCTAssertTrue(guardState.isArmed(at: t0.addingTimeInterval(8.0)))

        guardState.reset()
        XCTAssertFalse(guardState.isArmed(at: t0.addingTimeInterval(8.0)))
    }

    // MARK: - ScoreboardDoubleTapSubtractController

    func testDoubleTapSubtractControllerSameSideSubtractsWithoutDelayedCommit() async {
        let controller = ScoreboardDoubleTapSubtractController<MatchSide>(window: 0.08)
        var commits: [MatchSide] = []
        var subtracts: [MatchSide] = []
        let t0 = Date(timeIntervalSince1970: 2_000)

        controller.handleTap(
            side: .left,
            enabled: true,
            now: t0,
            onCommit: { commits.append($0) },
            onSubtract: { subtracts.append($0) }
        )
        XCTAssertTrue(controller.hasPendingTap)

        controller.handleTap(
            side: .left,
            enabled: true,
            now: t0.addingTimeInterval(0.03),
            onCommit: { commits.append($0) },
            onSubtract: { subtracts.append($0) }
        )
        XCTAssertFalse(controller.hasPendingTap)
        XCTAssertEqual(subtracts, [.left])
        XCTAssertEqual(commits, [])

        try? await Task.sleep(nanoseconds: 120_000_000)
        XCTAssertEqual(commits, [], "Cancelled first tap must not fire after double-tap subtract")
        XCTAssertEqual(subtracts, [.left])
    }

    func testDoubleTapSubtractControllerCrossSideCommitsPreviousImmediatelyThenNewSide() async {
        let controller = ScoreboardDoubleTapSubtractController<MatchSide>(window: 0.06)
        var commits: [MatchSide] = []
        var subtracts: [MatchSide] = []
        let t0 = Date(timeIntervalSince1970: 3_000)

        controller.handleTap(
            side: .left,
            enabled: true,
            now: t0,
            onCommit: { commits.append($0) },
            onSubtract: { subtracts.append($0) }
        )
        controller.handleTap(
            side: .right,
            enabled: true,
            now: t0.addingTimeInterval(0.02),
            onCommit: { commits.append($0) },
            onSubtract: { subtracts.append($0) }
        )

        XCTAssertEqual(commits, [.left])
        XCTAssertTrue(controller.hasPendingTap)

        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(commits, [.left, .right])
        XCTAssertEqual(subtracts, [])
        XCTAssertFalse(controller.hasPendingTap)
    }

    func testDoubleTapSubtractControllerDisabledCommitsImmediatelyAndCancelStopsPending() async {
        let controller = ScoreboardDoubleTapSubtractController<Bool>(window: 0.06)
        var commits: [Bool] = []
        var subtracts: [Bool] = []

        controller.handleTap(
            side: true,
            enabled: false,
            onCommit: { commits.append($0) },
            onSubtract: { subtracts.append($0) }
        )
        controller.handleTap(
            side: true,
            enabled: false,
            onCommit: { commits.append($0) },
            onSubtract: { subtracts.append($0) }
        )
        XCTAssertEqual(commits, [true, true])
        XCTAssertEqual(subtracts, [])

        controller.handleTap(
            side: false,
            enabled: true,
            onCommit: { commits.append($0) },
            onSubtract: { subtracts.append($0) }
        )
        XCTAssertTrue(controller.hasPendingTap)
        controller.cancel()
        XCTAssertFalse(controller.hasPendingTap)

        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(commits, [true, true])
        XCTAssertEqual(subtracts, [])
    }

    // MARK: - ScoreboardImmersiveChromeController & ScoreboardToastPresenter

    func testImmersiveChromeControllerVisibilityAndBlockingRules() {
        let controller = ScoreboardImmersiveChromeController()
        XCTAssertTrue(controller.shouldShowChrome(immersiveMode: true, blocked: false))
        XCTAssertFalse(controller.shouldShowChrome(immersiveMode: true, blocked: true, hiddenByStyleEditor: true))

        controller.updateForBlocking(immersiveMode: true, blocked: true) { true }
        XCTAssertTrue(controller.chromeVisible)

        controller.reveal(immersiveMode: true, blocked: false) { false }
        controller.cancel()
        XCTAssertTrue(controller.chromeVisible)
    }

    func testToastPresenterGenerationPreventsStaleTimerFromClearingNewerToast() async {
        let presenter = ScoreboardToastPresenter(initialMessage: "boot")
        XCTAssertEqual(presenter.message, "boot")

        presenter.show("first", duration: 0.05)
        XCTAssertEqual(presenter.message, "first")

        try? await Task.sleep(nanoseconds: 20_000_000)
        presenter.show("second", duration: 0.15)
        XCTAssertEqual(presenter.message, "second")

        try? await Task.sleep(nanoseconds: 60_000_000)
        XCTAssertEqual(presenter.message, "second", "Expired timer from first toast must not clear second toast")

        presenter.clear()
        XCTAssertNil(presenter.message)
    }

    // MARK: - ScoreboardMatchClockSupport

    func testMatchClockSupportMenuItemAndToggle() {
        let session = ScoreboardMatchClockSession(isVisible: false)
        let previous = PreferencesManager.shared.scoreboardMatchTimeVisible(for: .simpleScore)
        defer { PreferencesManager.shared.setScoreboardMatchTimeVisible(previous, for: .simpleScore) }

        session.bind(startedAt: Date(), isVisible: false)
        let hiddenItem = ScoreboardMatchClockSupport.menuItem(for: .simpleScore, session: session)
        XCTAssertEqual(hiddenItem.action, ScoreboardMatchClockSupport.toggleActionID)
        XCTAssertNil(hiddenItem.activeColor)

        let toggled = ScoreboardMatchClockSupport.toggle(session: session, for: .simpleScore)
        XCTAssertEqual(toggled, true)
        XCTAssertTrue(session.isVisible)
        let shownItem = ScoreboardMatchClockSupport.menuItem(for: .simpleScore, session: session)
        XCTAssertNotNil(shownItem.activeColor)
        XCTAssertNotEqual(
            ScoreboardMatchClockSupport.localizedToast(visible: true),
            ScoreboardMatchClockSupport.localizedToast(visible: false)
        )
    }

    // MARK: - TrainingScoreboardShell primitives

    func testTrainingPaletteMenuBuilderAndTimedFlagController() async {
        XCTAssertEqual(ShotTrainingZonePalette.pageHex, "#0B0B0D")
        XCTAssertEqual(FootballShootingZonePalette.pageHex, TrainingZonePalette.pageHex)
        XCTAssertEqual(TrainingZonePalette.hex(made: true), "#2F9E4F")
        XCTAssertEqual(TrainingZonePalette.hex(made: false), "#B93B3B")
        XCTAssertEqual(TrainingZonePalette.entryPromptHex(made: true), "#18712B")
        XCTAssertEqual(TrainingZonePalette.entryPromptHex(made: false), "#7E1818")

        let confirm = ScoreboardMenuConfirmState()
        let extra = [ScoreboardMenuItem(title: "Sync", action: "resync", group: .tools, icon: "arrow.triangle.2.circlepath")]
        let unlocked = TrainingMenuBuilder.items(
            finishTitle: "Finish",
            undoEnabled: false,
            hideMutatingItems: false,
            menuConfirm: confirm,
            extraItems: extra
        )
        XCTAssertEqual(unlocked.map(\.action), ["undo", "layout", "reset", "finish", "screenshot", "usageHint", "resync"])
        XCTAssertEqual(unlocked.first?.enabled, false)

        let locked = TrainingMenuBuilder.items(
            finishTitle: "Finish",
            undoEnabled: true,
            hideMutatingItems: true,
            menuConfirm: confirm
        )
        XCTAssertEqual(locked.map(\.action), ["layout", "finish", "screenshot", "usageHint"])

        let flag = TrainingTimedFlagController()
        XCTAssertFalse(flag.isVisible)
        flag.show(duration: 0.05)
        XCTAssertTrue(flag.isVisible)
        try? await Task.sleep(nanoseconds: 90_000_000)
        XCTAssertFalse(flag.isVisible)
    }

    // MARK: - BilliardsSharedUI primitives

    func testBilliardsBallPaletteAndWeightedRowLayout() {
        XCTAssertEqual(BilliardsBallPalette.ballHexes.count, 8)
        XCTAssertEqual(ThreePoolPalette.ballColors.count, 8)
        XCTAssertEqual(BilliardsBallPalette.ballHex(1), "FFBC12")
        XCTAssertEqual(BilliardsBallPalette.ballHex(8), "121318")
        XCTAssertEqual(BilliardsBallPalette.ballHex(9), "FFBC12")
        XCTAssertEqual(BilliardsBallPalette.ballHex(-15), "911E2D")
        XCTAssertFalse(BilliardsBallPalette.isStripe(8))
        XCTAssertTrue(BilliardsBallPalette.isStripe(9))
        XCTAssertTrue(BilliardsBallPalette.isStripe(-15))

        let widths = BilliardsWeightedRowLayout.columnWidths(
            total: 320,
            weights: [1, 0, 2],
            fixedWidths: [0, 50, 0],
            spacing: 10
        )
        XCTAssertEqual(widths.count, 3)
        XCTAssertEqual(widths[0], 250.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(widths[1], 50.0, accuracy: 0.001)
        XCTAssertEqual(widths[2], 500.0 / 3.0, accuracy: 0.001)

        XCTAssertEqual(BilliardsShotActionRow.idealWidth(weights: [1, 2, 1], spacing: 10), 500)
        XCTAssertEqual(BilliardsShotActionRow.idealWidth(weights: [1, 2], spacing: 6), 366)
    }
}
