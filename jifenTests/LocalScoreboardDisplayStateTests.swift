import XCTest
import ScoreCore
import SwiftUI
import UIKit
@testable import jifen

@MainActor
final class LocalScoreboardDisplayStateTests: XCTestCase {
    func testDoublesFlashResolverTracksRotationAndServerChanges() {
        let pickleballBefore = RallyDoublesState.pickleball(
            playerNames: ["Red A", "Blue A", "Red B", "Blue B"],
            servingTeam0: true
        )
        guard case .pickleball(var pickleballRotation) = pickleballBefore.rotation else {
            return XCTFail("Expected pickleball rotation")
        }
        togglePickleballPartnerSwap(&pickleballRotation, servingTeam0: true)
        refreshPickleballDoublesSlots(&pickleballRotation, servingTeam0: true)
        let pickleballAfter = RallyDoublesState(
            playerNames: pickleballBefore.playerNames,
            rotation: .pickleball(pickleballRotation)
        )

        XCTAssertEqual(pickleballAfter.serverSlotIndex, pickleballBefore.serverSlotIndex)
        XCTAssertEqual(
            RallyDoublesFlashResolver.slots(previous: pickleballBefore, current: pickleballAfter),
            Set([0, 2])
        )

        var nextServerRotation = pickleballRotation
        // A new service turn starts on the right. The server number alone is not a player ID.
        nextServerRotation.serverNumber = 1
        nextServerRotation.isFirstServeOfGame = false
        nextServerRotation.serverSlotIndex = doublesPartnerSlot(pickleballRotation.serverSlotIndex)
        refreshPickleballDoublesSlots(&nextServerRotation, servingTeam0: true)
        XCTAssertNotEqual(pickleballAfter.serverSlotIndex, nextServerRotation.serverSlotIndex)
        let nextServer = RallyDoublesState(
            playerNames: pickleballBefore.playerNames,
            rotation: .pickleball(nextServerRotation)
        )
        XCTAssertEqual(
            RallyDoublesFlashResolver.slots(previous: pickleballAfter, current: nextServer),
            Set([nextServer.serverSlotIndex])
        )

        let badmintonBefore = RallyDoublesState.badminton(
            playerNames: pickleballBefore.playerNames,
            servingTeam0: true
        )
        guard case .badminton(let badmintonRotation) = badmintonBefore.rotation else {
            return XCTFail("Expected badminton rotation")
        }
        let badmintonAfter = RallyDoublesState(
            playerNames: badmintonBefore.playerNames,
            rotation: .badminton(advanceBadmintonDoublesRotation(
                current: badmintonRotation,
                scoringTeam0: true,
                nextTeam0Score: 1,
                nextTeam1Score: 0
            ))
        )
        XCTAssertEqual(
            RallyDoublesFlashResolver.slots(previous: badmintonBefore, current: badmintonAfter),
            Set([0, 2])
        )
    }

    func testMutationPolicyBlocksEditingFinishedAndFollowerStates() {
        XCTAssertTrue(LocalScoreboardMutationPolicy.allowsMutation(
            isEditing: false,
            finished: false,
            scoringLocked: false
        ))
        XCTAssertFalse(LocalScoreboardMutationPolicy.allowsMutation(
            isEditing: true,
            finished: false,
            scoringLocked: false
        ))
        XCTAssertFalse(LocalScoreboardMutationPolicy.allowsMutation(
            isEditing: false,
            finished: true,
            scoringLocked: false
        ))
        XCTAssertFalse(LocalScoreboardMutationPolicy.allowsMutation(
            isEditing: false,
            finished: false,
            scoringLocked: true
        ))
    }

    func testNineBallLocalControllerMapsTwoPlayerActionsAfterSwap() {
        XCTAssertEqual(
            nineBallLogicalPlayerIndex(forScreenIndex: 0, playerCount: 2, sidesSwapped: true),
            1
        )
        XCTAssertEqual(
            nineBallLogicalPlayerIndex(forScreenIndex: 1, playerCount: 2, sidesSwapped: true),
            0
        )
        XCTAssertEqual(
            nineBallLogicalPlayerIndex(forScreenIndex: 0, playerCount: 4, sidesSwapped: true),
            0
        )
    }

    func testRallyLocalSubtractValidatesTheMappedLogicalScore() {
        var state = RallyMatchEngine.initial(
            leftName: "A",
            rightName: "B",
            rules: RallyRuleSet(maxSets: 1, pointsToWinSet: 21)
        )
        state.leftPoints = 0
        state.rightPoints = 3
        state.sidesSwapped = true

        XCTAssertEqual(rallyLocalSubtractSide(onScreen: .left, state: state), .right)
        XCTAssertNil(rallyLocalSubtractSide(onScreen: .right, state: state))

        state.finished = true
        XCTAssertNil(rallyLocalSubtractSide(onScreen: .left, state: state))
    }

    func testGuandanLocalControllerAndSnapshotFollowScreenPlacement() {
        var state = GuandanMatchState.initial(redName: "Red", blueName: "Blue")
        state.phase = .playing
        state.redTeam.currentRank = "5"
        state.blueTeam.currentRank = "9"

        XCTAssertEqual(
            guandanLocalScoreboardAction(for: .addLeft),
            .settleRound(side: .red, step: 1)
        )
        XCTAssertEqual(
            guandanLocalScoreboardAction(for: .subtractRight),
            .adjustRank(side: .blue, delta: -1)
        )
        XCTAssertEqual(
            guandanLocalScoreboardAction(for: .exchangeSides),
            .none
        )

        let snapshot = guandanLocalDisplayState(
            state: state,
            typography: .default(font: .default),
            themeID: "default"
        )
        XCTAssertEqual(snapshot.leftName, "Red")
        XCTAssertEqual(snapshot.rightName, "Blue")
        XCTAssertEqual(snapshot.leftScore, "5")
        XCTAssertEqual(snapshot.rightScore, "9")
        XCTAssertEqual(snapshot.externalState?.sportString("guandanRedRank"), "5")
        XCTAssertEqual(snapshot.externalState?.sportString("guandanBlueRank"), "9")
        XCTAssertEqual(snapshot.externalState?.sportInt("guandanLeftAFailCount"), 0)
        XCTAssertEqual(snapshot.externalState?.sportInt("guandanRightAFailCount"), 0)
        XCTAssertNil(snapshot.externalState?.sportString("guandanBankerTeam"))
    }

    @MainActor
    func testLegacySnapshotWithoutKeyPointStillDecodes() throws {
        let json = #"{"gameID":"badminton","title":"羽毛球","leftName":"A","rightName":"B","leftScore":"20","rightScore":"18","themeID":"default","fontID":"default","finished":false,"revision":3}"#
        let state = try JSONDecoder().decode(LocalScoreboardDisplayState.self, from: Data(json.utf8))

        XCTAssertNil(state.keyPoint)
        XCTAssertEqual(state.revision, 3)
    }

    @MainActor
    func testKeyPointRoundTripPreservesSemanticKindAndScreenSide() throws {
        let state = LocalScoreboardDisplayState(
            gameID: "tennis",
            title: "网球",
            leftName: "A",
            rightName: "B",
            leftScore: "40",
            rightScore: "30",
            themeID: "default",
            fontID: "default",
            finished: false,
            keyPoint: LocalScoreboardKeyPoint(
                status: KeyPointStatus(kind: .set, side: .right),
                sidesSwapped: false
            ),
            revision: 4
        )

        let decoded = try JSONDecoder().decode(
            LocalScoreboardDisplayState.self,
            from: JSONEncoder().encode(state)
        )
        XCTAssertEqual(decoded.keyPoint?.kind, .set)
        XCTAssertEqual(decoded.keyPoint?.side, .right)
        XCTAssertTrue(decoded.keyPoint?.isRenderable == true)
    }

    @MainActor
    func testUnknownKeyPointValuesDoNotRejectTheScoreSnapshot() throws {
        let json = #"{"gameID":"badminton","title":"羽毛球","leftName":"A","rightName":"B","leftScore":"20","rightScore":"18","themeID":"default","fontID":"default","finished":false,"keyPoint":{"kind":"future","side":"middle"},"revision":5}"#
        let state = try JSONDecoder().decode(LocalScoreboardDisplayState.self, from: Data(json.utf8))

        XCTAssertEqual(state.keyPoint?.kind, .unknown)
        XCTAssertEqual(state.keyPoint?.side, .unknown)
        XCTAssertFalse(state.keyPoint?.isRenderable ?? true)
    }

    func testSideSwapIsAppliedBeforePublishing() {
        let keyPoint = LocalScoreboardKeyPoint(
            status: KeyPointStatus(kind: .match, side: .left),
            sidesSwapped: true
        )

        XCTAssertEqual(keyPoint?.kind, .match)
        XCTAssertEqual(keyPoint?.side, .right)
    }

    func testEditingAndFinishedSnapshotsOmitKeyPoint() {
        let keyPoint = LocalScoreboardKeyPoint(
            status: KeyPointStatus(kind: .match, side: .left),
            sidesSwapped: false
        )

        XCTAssertEqual(
            LocalScoreboardKeyPoint.syncValue(keyPoint, finished: false, isEditing: false),
            keyPoint
        )
        XCTAssertNil(LocalScoreboardKeyPoint.syncValue(keyPoint, finished: false, isEditing: true))
        XCTAssertNil(LocalScoreboardKeyPoint.syncValue(keyPoint, finished: true, isEditing: false))
    }

    func testTennisTiebreakOnlySevenAndTenOmitGameAndSetDetails() {
        for target in [7, 10] {
            var state = TennisMatchState(
                leftName: "A",
                rightName: "B",
                rules: TennisRuleSet(
                    maxSets: 1,
                    tieBreakPoints: target,
                    setScoringMode: .tiebreakOnly
                )
            )
            state.leftPoints = target - 1
            state.rightPoints = target - 3
            state.leftGames = 1
            state.leftSets = 1

            XCTAssertNil(tennisLocalSyncDetail(state: state, side: .left))
            XCTAssertNil(tennisLocalSyncDetail(state: state, side: .right))
        }
    }

    func testRegularTennisKeepsGameAndSetDetails() {
        var state = TennisMatchState(leftName: "A", rightName: "B")
        state.leftGames = 5
        state.leftSets = 1

        XCTAssertNotNil(tennisLocalSyncDetail(state: state, side: .left))
    }

    func testBadgeCenterUsesCompactAndLargeViewportSpacing() {
        XCTAssertEqual(
            ScoreboardServeGeometry.keyPointBadgeCenterY(
                height: 360,
                doublesTopRow: nil,
                largeWindow: false,
                triangleSize: 36
            ),
            138
        )
        XCTAssertEqual(
            ScoreboardServeGeometry.keyPointBadgeCenterY(
                height: 640,
                doublesTopRow: nil,
                largeWindow: true,
                triangleSize: 36
            ),
            274
        )
    }

    func testDoublesBadgeFollowsTheActiveServingRow() {
        let topAnchor = ScoreboardServeGeometry.doublesAnchorY(height: 600, topRow: true)
        let bottomAnchor = ScoreboardServeGeometry.doublesAnchorY(height: 600, topRow: false)

        XCTAssertEqual(topAnchor, 100)
        XCTAssertEqual(bottomAnchor, 500)
        XCTAssertEqual(
            ScoreboardServeGeometry.keyPointBadgeCenterY(
                height: 600,
                doublesTopRow: true,
                largeWindow: true,
                triangleSize: 64
            ),
            154
        )
        XCTAssertEqual(
            ScoreboardServeGeometry.keyPointBadgeCenterY(
                height: 600,
                doublesTopRow: false,
                largeWindow: true,
                triangleSize: 64
            ),
            446
        )
    }

    func testBadgeSpacingUsesTheRenderedServeIndicatorSize() {
        XCTAssertEqual(
            ScoreboardServeGeometry.keyPointBadgeCenterY(
                height: 640,
                doublesTopRow: nil,
                largeWindow: true,
                triangleSize: 64
            ),
            260
        )
        XCTAssertEqual(ScoreboardServeGeometry.keyPointBadgeHorizontalOffset(), 40)
        XCTAssertEqual(
            ScoreboardServeGeometry.keyPointBadgeCenterX(width: 800, isLeftSide: true),
            360
        )
        XCTAssertEqual(
            ScoreboardServeGeometry.keyPointBadgeCenterX(width: 800, isLeftSide: false),
            440
        )
    }

    func testResponsiveInlineGapAndServeIndicatorStayWithinBounds() {
        XCTAssertEqual(ScoreboardLayoutMetrics.inlineMainToSecondarySpacing(halfViewportWidth: 320), 32)
        XCTAssertEqual(ScoreboardLayoutMetrics.inlineMainToSecondarySpacing(halfViewportWidth: 600), 60)
        XCTAssertEqual(ScoreboardLayoutMetrics.inlineMainToSecondarySpacing(halfViewportWidth: 1_000), 72)
        XCTAssertEqual(ScoreboardLayoutMetrics.doublesSecondaryColumnWidth(halfViewportWidth: 320), 96)
        XCTAssertEqual(ScoreboardLayoutMetrics.doublesSecondaryColumnWidth(halfViewportWidth: 600), 120)
        XCTAssertEqual(ScoreboardLayoutMetrics.doublesSecondaryColumnWidth(halfViewportWidth: 1_000), 180)
        XCTAssertEqual(ScoreboardLayoutMetrics.doublesSecondaryScoreFontSize(regularSize: 100), 118)

        XCTAssertEqual(
            ScoreboardLayoutMetrics.serveIndicatorSize(
                halfViewportSize: CGSize(width: 320, height: 360)
            ),
            36
        )
        XCTAssertEqual(
            ScoreboardLayoutMetrics.serveIndicatorSize(
                halfViewportSize: CGSize(width: 500, height: 700)
            ),
            52
        )
        XCTAssertEqual(
            ScoreboardLayoutMetrics.serveIndicatorSize(
                halfViewportSize: CGSize(width: 900, height: 700)
            ),
            64
        )

        for shortEdge in stride(from: CGFloat(320), through: 720, by: 20) {
            let size = ScoreboardLayoutMetrics.serveIndicatorSize(
                halfViewportSize: CGSize(width: shortEdge, height: shortEdge + 100)
            )
            XCTAssertEqual(size.truncatingRemainder(dividingBy: 4), 0)
        }
    }

    func testSharedTennisEditLabelsResolveToTheCenterLineFromEitherPanel() {
        XCTAssertEqual(
            ScoreboardLayoutMetrics.sharedCenterLabelHorizontalOffset(
                halfViewportWidth: 500,
                sourceScreenSide: .left
            ),
            250
        )
        XCTAssertEqual(
            ScoreboardLayoutMetrics.sharedCenterLabelHorizontalOffset(
                halfViewportWidth: 500,
                sourceScreenSide: .right
            ),
            -250
        )
    }

    func testDoublesScoreRegionScalesFromPhoneToTabletGeometry() {
        XCTAssertEqual(
            ScoreboardLayoutMetrics.doublesScoreRegionHeight(panelHeight: 360),
            201.6,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ScoreboardLayoutMetrics.doublesScoreRegionHeight(panelHeight: 1_000),
            600,
            accuracy: 0.001
        )
    }

    func testDoublesTypographyUsesFullPanelBaselineAndMeasuredOverlayLimits() {
        let preference = ScoreboardTypographyPreference.default(font: .default)
        let cellSize = CGSize(width: 500, height: 380)
        let rowBased = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .rally,
                containerSize: cellSize,
                nameText: "",
                scoreText: "15",
                preference: preference
            )
        )
        let panelBased = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .rally,
                containerSize: cellSize,
                nameText: "",
                scoreText: "15",
                preference: preference,
                referenceHeight: 700
            )
        )

        XCTAssertGreaterThan(panelBased.scoreFontSize, rowBased.scoreFontSize)
        XCTAssertLessThanOrEqual(panelBased.scoreFontSize, cellSize.height * 0.88)
    }

    func testInlineSecondaryUsesWidthBudgetWithoutStealingScoreHeight() {
        let preference = ScoreboardTypographyPreference.default(font: .default)
        let stacked = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .rally,
                containerSize: CGSize(width: 500, height: 220),
                nameText: "",
                scoreText: "15",
                secondaryText: "2",
                preference: preference,
                referenceHeight: 680
            )
        )
        let inline = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .rally,
                containerSize: CGSize(width: 500, height: 220),
                nameText: "",
                scoreText: "15",
                secondaryText: "2",
                preference: preference,
                secondaryIsInline: true,
                referenceHeight: 680
            )
        )

        XCTAssertGreaterThan(inline.scoreFontSize, stacked.scoreFontSize)
        XCTAssertEqual(inline.mainToSecondarySpacing, 50)
    }

    func testCenterLineServeIndicatorTouchesLineAndPointsTowardServer() {
        XCTAssertEqual(ScoreboardServeGeometry.centerLineDirection(isLeftServing: true), .left)
        XCTAssertEqual(ScoreboardServeGeometry.centerLineDirection(isLeftServing: false), .right)
        XCTAssertEqual(
            ScoreboardServeGeometry.centerLineOffsetX(isLeftServing: true, triangleSize: 52),
            -26
        )
        XCTAssertEqual(
            ScoreboardServeGeometry.centerLineOffsetX(isLeftServing: false, triangleSize: 52),
            26
        )
    }

    func testTennisTiebreakIndicatorUsesTheTopCenterAwayFromServeIndicators() {
        let viewport = CGSize(width: 1_824, height: 1_366)
        let position = TennisTieBreakIndicatorLayout.topCenter(
            viewportSize: viewport,
            safeAreaTop: 24
        )

        XCTAssertEqual(position.x, viewport.width / 2)
        XCTAssertEqual(position.y, 48)
        XCTAssertLessThan(position.y, viewport.height / 2)
        XCTAssertLessThan(
            position.y,
            ScoreboardServeGeometry.doublesAnchorY(height: viewport.height, topRow: true)
        )
    }

    func testResponsiveTeamNameSizeUsesTheSharedHeightCurve() {
        XCTAssertEqual(ScoreboardLayoutMetrics.teamNameFontSize(halfViewportHeight: 360), 36)
        XCTAssertEqual(ScoreboardLayoutMetrics.teamNameFontSize(halfViewportHeight: 600), 48)
        XCTAssertEqual(ScoreboardLayoutMetrics.teamNameFontSize(halfViewportHeight: 1_200), 72)
    }

    func testAdditionalDialogRolesUseSharedWidthPolicy() {
        let regularRoleExpectations: [(Theme.DialogWidthRole, CGFloat, CGFloat)] = [
            (.setup, 340, 480),
            (.scoreboardMenu, 320, 480),
            (.gameOver, 360, 480),
            (.informational, 360, 480),
            (.scoreboardDisplaySettings, 360, 480),
        ]
        for (role, phoneWidth, padWidth) in regularRoleExpectations {
            XCTAssertEqual(
                Theme.dialogPreferredWidth(role: role),
                Theme.usesPadLayout ? padWidth : phoneWidth
            )
        }
        XCTAssertEqual(
            Theme.dialogWidth(availableWidth: 300, role: .scoreAdjustment),
            268
        )
        XCTAssertEqual(
            Theme.dialogPreferredWidth(role: .scoreAdjustment),
            600
        )
        XCTAssertEqual(
            Theme.scoreboardDisplaySettingsPanelWidth(availableWidth: 1_024),
            Theme.usesPadLayout ? 471.04 : 360,
            accuracy: 0.01
        )
    }

    func testTypographyRegistryCoversAllScoreboardEntriesAndVariants() {
        let entryStyles = Set(
            ScoreboardStyleID.registeredEntryGameTypes.map(ScoreboardStyleID.init(gameType:))
        )
        XCTAssertEqual(ScoreboardStyleID.registeredEntryGameTypes.count, 29)
        XCTAssertEqual(entryStyles.count, 29)
        XCTAssertTrue(entryStyles.isSubset(of: ScoreboardStyleID.registeredScoreboardStyles))
        for gameType in ScoreCore.GameType.allCases {
            XCTAssertTrue(
                ScoreboardStyleID.registeredScoreboardStyles.contains(
                    ScoreboardStyleID(scoreCoreGameType: gameType)
                ),
                "Missing typography style for \(gameType.rawValue)"
            )
        }
        XCTAssertNotEqual(
            ScoreboardStyleID(scoreCoreGameType: .tennis),
            ScoreboardStyleID(scoreCoreGameType: .tennisDoubles)
        )
        XCTAssertNotEqual(
            ScoreboardStyleID(scoreCoreGameType: .foosball),
            ScoreboardStyleID(scoreCoreGameType: .foosballDoubles)
        )
    }

    func testTypographyResolverLimitsLongNamesAndMultiDigitScores() {
        let preference = ScoreboardTypographyPreference.default(font: .default)
        let short = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .standard,
                containerSize: CGSize(width: 260, height: 520),
                nameText: "A",
                scoreText: "9",
                preference: preference
            )
        )
        let constrained = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .standard,
                containerSize: CGSize(width: 260, height: 520),
                nameText: "这是一个很长很长的队伍名称",
                scoreText: "-123456789",
                preference: preference
            )
        )

        XCTAssertLessThan(constrained.nameFontSize, short.nameFontSize)
        XCTAssertLessThan(constrained.scoreFontSize, short.scoreFontSize)
        XCTAssertLessThanOrEqual(constrained.nameToScoreSpacing, short.nameToScoreSpacing)
    }

    func testBasketballButtonColumnsRespectSafeEdgeAndDefaultEdgePadding() {
        let panel = CGSize(width: 259, height: 466)
        let inset = ScoreboardLayoutMetrics.basketballTeamPanelLayout(
            panelSize: panel, outerSafeAreaInset: 61, isLargeScreen: false
        )
        let clear = ScoreboardLayoutMetrics.basketballTeamPanelLayout(
            panelSize: panel, outerSafeAreaInset: 0, isLargeScreen: false
        )

        XCTAssertEqual(inset.scoreButtonSize, 50)
        XCTAssertEqual(inset.outerPadding, 69)
        XCTAssertEqual(clear.outerPadding, 32)
        XCTAssertEqual(inset.nameOuterPadding, 69)
        XCTAssertEqual(inset.scoreContentWidth, 124)
        XCTAssertEqual(clear.scoreContentWidth, 161)
        XCTAssertEqual(inset.nameContentWidth, 182)
        XCTAssertEqual(clear.nameContentWidth, 243)
        XCTAssertEqual(clear.nameOuterPadding, 8)

        let iphone18ProPanel = CGSize(width: 347, height: 402)
        let pro5v5 = ScoreboardLayoutMetrics.basketballTeamPanelLayout(
            panelSize: iphone18ProPanel, outerSafeAreaInset: 62, isLargeScreen: false, scoreButtonCount: 3
        )
        let pro3x3 = ScoreboardLayoutMetrics.basketballTeamPanelLayout(
            panelSize: iphone18ProPanel, outerSafeAreaInset: 62, isLargeScreen: false, scoreButtonCount: 2
        )
        XCTAssertEqual(pro5v5.outerPadding, 70)
        XCTAssertEqual(pro5v5.nameOuterPadding, 70)
        XCTAssertEqual(pro5v5.scoreContentWidth, 211)
        XCTAssertEqual(pro5v5.nameContentWidth, 269)
        XCTAssertEqual(pro3x3.outerPadding, 70)
        XCTAssertEqual(pro3x3.nameOuterPadding, 70)
        XCTAssertEqual(pro3x3.scoreContentWidth, 211)
        XCTAssertEqual(pro3x3.nameContentWidth, 269)

        let iphoneSEPanel = CGSize(width: 253.5, height: 375)
        let seLayout = ScoreboardLayoutMetrics.basketballTeamPanelLayout(
            panelSize: iphoneSEPanel, outerSafeAreaInset: 0, isLargeScreen: false
        )
        XCTAssertEqual(seLayout.outerPadding, 32)
        XCTAssertEqual(seLayout.nameOuterPadding, 8)
        XCTAssertEqual(seLayout.scoreContentWidth, 155.5)

        let ultraNarrow = ScoreboardLayoutMetrics.basketballTeamPanelLayout(
            panelSize: CGSize(width: 140, height: 480), outerSafeAreaInset: 0, isLargeScreen: false
        )
        XCTAssertEqual(ultraNarrow.outerPadding, 8)
    }

    func testBasketballScoreButtonsRequireFullTouchTargetsToUseARow() {
        let viewport = CGSize(width: 440, height: 480)
        let narrow = ScoreboardLayoutMetrics.basketballTeamPanelLayout(
            panelSize: CGSize(width: 140, height: 480), outerSafeAreaInset: 0, isLargeScreen: false,
            scoreButtonsInRow: ScoreboardLayoutMetrics.basketballUsesScoreButtonRow(viewport: viewport)
        )
        XCTAssertFalse(narrow.scoreButtonsInRow)
        XCTAssertGreaterThanOrEqual(narrow.scoreButtonSize, 44)
        let wide = ScoreboardLayoutMetrics.basketballTeamPanelLayout(
            panelSize: CGSize(width: 180, height: 480), outerSafeAreaInset: 0, isLargeScreen: false,
            scoreButtonsInRow: true
        )
        XCTAssertTrue(wide.scoreButtonsInRow)
        XCTAssertGreaterThanOrEqual(wide.scoreButtonSize, 44)
        XCTAssertLessThanOrEqual(wide.scoreButtonSize * 3 + wide.scoreButtonSpacing * 2, wide.scoreContentWidth)
        XCTAssertFalse(ScoreboardLayoutMetrics.basketballUsesScoreButtonRow(viewport: CGSize(width: 844, height: 390)))
    }

    func testBasketballTeamsUseTheSameReadableScoreSizeWithAnAsymmetricSafeArea() {
        let panel = CGSize(width: 259, height: 466)
        let left = ScoreboardLayoutMetrics.basketballTeamPanelLayout(
            panelSize: panel, outerSafeAreaInset: 61, isLargeScreen: false
        )
        let right = ScoreboardLayoutMetrics.basketballTeamPanelLayout(
            panelSize: panel, outerSafeAreaInset: 0, isLargeScreen: false
        )
        let preference = ScoreboardTypographyPreference.default(font: .default)
        func result(name: String) -> ScoreboardTypographyResult {
            ScoreboardTypographyResolver.resolve(
                ScoreboardTypographyLayoutContext(
                    profile: .basketball,
                    containerSize: panel,
                    nameText: name,
                    scoreText: "0",
                    secondaryText: "0 0",
                    preference: preference,
                    horizontalPadding: 0,
                    nameAvailableWidth: min(left.nameContentWidth, right.nameContentWidth),
                    scoreAvailableWidth: min(left.scoreContentWidth, right.scoreContentWidth),
                    reservedHeight: 76
                )
            )
        }
        let leftText = result(name: "A队")
        let rightText = result(name: "B队")

        XCTAssertEqual(leftText.scoreFontSize, rightText.scoreFontSize)
        XCTAssertEqual(leftText.nameFontSize, rightText.nameFontSize)
        XCTAssertGreaterThan(leftText.scoreFontSize, 100)
        XCTAssertGreaterThan(leftText.nameFontSize, 30)
        XCTAssertLessThanOrEqual(leftText.scoreFontSize * 0.64, left.scoreContentWidth + 1)
    }

    func testBasketballNameUsesItsOwnTrackWhileMultiDigitScoreStaysWithinButtons() {
        let preference = ScoreboardTypographyPreference(
            font: .default, scoreMultiplier: 1.4, nameMultiplier: 1.3, secondaryMultiplier: 1
        )
        let before = preference
        func result(nameWidth: CGFloat) -> ScoreboardTypographyResult {
            ScoreboardTypographyResolver.resolve(
                ScoreboardTypographyLayoutContext(
                    profile: .basketball,
                    containerSize: CGSize(width: 259, height: 466),
                    nameText: "Duo Review",
                    scoreText: "123",
                    secondaryText: "0 0",
                    preference: preference,
                    horizontalPadding: 0,
                    nameAvailableWidth: nameWidth,
                    scoreAvailableWidth: 124,
                    reservedHeight: 76
                )
            )
        }
        let separateTracks = result(nameWidth: 182)
        let buttonLimitedName = result(nameWidth: 124)

        XCTAssertGreaterThan(separateTracks.nameFontSize, buttonLimitedName.nameFontSize)
        XCTAssertEqual(separateTracks.scoreFontSize, buttonLimitedName.scoreFontSize)
        XCTAssertLessThanOrEqual(separateTracks.scoreFontSize * 3 * 0.64, 125)
        XCTAssertEqual(preference, before)
    }

    func testTypographyResolverReservesExtraUnoAndNineBallRegions() {
        let preference = ScoreboardTypographyPreference.default(font: .default)
        func result(_ profile: ScoreboardTypographyProfile) -> ScoreboardTypographyResult {
            ScoreboardTypographyResolver.resolve(
                ScoreboardTypographyLayoutContext(
                    profile: profile,
                    containerSize: CGSize(width: 600, height: 150),
                    nameText: "Player",
                    scoreText: "128",
                    secondaryText: "500 372 UNO",
                    preference: preference
                )
            )
        }

        XCTAssertLessThan(result(.uno).scoreFontSize, result(.multi).scoreFontSize)
        XCTAssertLessThanOrEqual(result(.nineBall).scoreFontSize, result(.multi).scoreFontSize)
    }

    func testNineBallRowsAdaptForTwoThreeAndFourPlayers() {
        let wide = CGSize(width: 1_000, height: 500)
        let narrow = CGSize(width: 500, height: 800)

        XCTAssertEqual(ScoreboardPlayerGridLayout.nineBallRows(playerCount: 2, containerSize: narrow), [[0, 1]])
        XCTAssertEqual(ScoreboardPlayerGridLayout.nineBallRows(playerCount: 3, containerSize: wide), [[0, 1, 2]])
        XCTAssertEqual(ScoreboardPlayerGridLayout.nineBallRows(playerCount: 4, containerSize: wide), [[0, 1, 2, 3]])
        XCTAssertEqual(ScoreboardPlayerGridLayout.nineBallRows(playerCount: 3, containerSize: narrow), [[0], [1], [2]])
        XCTAssertEqual(ScoreboardPlayerGridLayout.nineBallRows(playerCount: 4, containerSize: narrow), [[0, 1], [2, 3]])
    }

    func testMultiRowsCoverTwoThroughTenPlayersAndCountPlaceholdersInWidth() {
        for count in 2...10 {
            for usesWideLayout in [false, true] {
                let rows = ScoreboardPlayerGridLayout.multiRows(
                    playerCount: count,
                    usesWideLayout: usesWideLayout
                )
                let playerIndices = rows.flatMap { $0 }.compactMap { $0 }
                XCTAssertEqual(playerIndices.sorted(), Array(0..<count))
            }
        }
        XCTAssertEqual(
            ScoreboardPlayerGridLayout.multiRows(playerCount: 5, usesWideLayout: true).map(\.count),
            [3, 3]
        )
        XCTAssertEqual(
            ScoreboardPlayerGridLayout.multiRows(playerCount: 8, usesWideLayout: false)[1],
            [3, nil, 4]
        )
    }

    func testTypographyMultiplierScalesWithoutChangingTheStoredRequest() {
        let normalPreference = ScoreboardTypographyPreference.default(font: .default)
        let enlargedPreference = ScoreboardTypographyPreference(
            font: .default,
            scoreMultiplier: 1.5,
            nameMultiplier: 1.5,
            secondaryMultiplier: 1.5
        )
        let size = CGSize(width: 900, height: 700)
        let normal = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .standard,
                containerSize: size,
                nameText: "A",
                scoreText: "8",
                secondaryText: "1",
                preference: normalPreference
            )
        )
        let enlarged = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .standard,
                containerSize: size,
                nameText: "A",
                scoreText: "8",
                secondaryText: "1",
                preference: enlargedPreference
            )
        )

        XCTAssertGreaterThan(enlarged.nameFontSize, normal.nameFontSize)
        XCTAssertGreaterThan(enlarged.scoreFontSize, normal.scoreFontSize)
        XCTAssertGreaterThan(enlarged.secondaryFontSize, normal.secondaryFontSize)
        XCTAssertEqual(enlargedPreference.scoreMultiplier, 1.5)
    }

    func testTypographyMultiplierRangesDifferOnlyAtTheLowerBound() {
        XCTAssertEqual(ScoreboardFontSizePolicy.range(isLargeScreen: false), 0.8 ... 1.5)
        XCTAssertEqual(ScoreboardFontSizePolicy.range(isLargeScreen: true), 0.7 ... 1.5)
        XCTAssertEqual(ScoreboardFontSizePolicy.normalized(0.71, isLargeScreen: true), 0.7, accuracy: 0.0001)
        XCTAssertEqual(ScoreboardFontSizePolicy.normalized(0.71, isLargeScreen: false), 0.8, accuracy: 0.0001)
        XCTAssertEqual(ScoreboardFontSizePolicy.normalized(1.53, isLargeScreen: false), 1.5, accuracy: 0.0001)
    }

    func testProjectTypographyStorageIsIsolatedAndUnversioned() throws {
        let preferences = PreferencesManager.shared
        let first = ScoreboardStyleID(rawValue: "test_\(UUID().uuidString)")
        let second = ScoreboardStyleID(rawValue: "test_\(UUID().uuidString)")
        defer {
            preferences.resetScoreboardTypography(for: first)
            preferences.resetScoreboardTypography(for: second)
        }
        let defaultFontBefore = preferences.defaultScoreboardFont
        let revisionBefore = preferences.scoreboardRevision
        let stored = ScoreboardTypographyPreference(
            font: .sports,
            scoreMultiplier: 1.25,
            nameMultiplier: 0.9,
            secondaryMultiplier: 1.1
        )

        preferences.setScoreboardTypography(stored, for: first)

        XCTAssertEqual(preferences.scoreboardTypography(for: first), stored)
        XCTAssertNotEqual(preferences.scoreboardTypography(for: second), stored)
        XCTAssertEqual(preferences.defaultScoreboardFont, defaultFontBefore)
        XCTAssertEqual(preferences.scoreboardRevision, revisionBefore)
        let key = "scoreboard_typography_\(first.rawValue)"
        let data = try XCTUnwrap(UserDefaults.standard.data(forKey: key))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(
            Set(object.keys),
            Set(["font", "scoreMultiplier", "nameMultiplier", "secondaryMultiplier"])
        )
    }

    func testRequiredScoreboardStylePairsRemainIndependent() {
        let preferences = PreferencesManager.shared
        let pairs: [(ScoreboardStyleID, ScoreboardStyleID)] = [
            (
                ScoreboardStyleID(scoreCoreGameType: .tennis),
                ScoreboardStyleID(scoreCoreGameType: .tennisDoubles)
            ),
            (
                ScoreboardStyleID(gameType: .multiScoreboard),
                ScoreboardStyleID(gameType: .uno)
            ),
            (
                ScoreboardStyleID(gameType: .doudizhu),
                ScoreboardStyleID(gameType: .nineBall)
            )
        ]
        let stored = ScoreboardTypographyPreference(
            font: .sports,
            scoreMultiplier: 1.25,
            nameMultiplier: 1.15,
            secondaryMultiplier: 0.9
        )
        let originalData = Dictionary(uniqueKeysWithValues: pairs
            .flatMap { [$0.0, $0.1] }
            .map { styleID in
                let key = "scoreboard_typography_\(styleID.rawValue)"
                return (key, UserDefaults.standard.data(forKey: key))
            })
        defer {
            for (key, data) in originalData {
                if let data {
                    UserDefaults.standard.set(data, forKey: key)
                } else {
                    UserDefaults.standard.removeObject(forKey: key)
                }
            }
        }

        for pair in pairs {
            preferences.resetScoreboardTypography(for: pair.0)
            preferences.resetScoreboardTypography(for: pair.1)
            preferences.setScoreboardTypography(stored, for: pair.0)
            let actual = preferences.scoreboardTypography(for: pair.0)
            XCTAssertEqual(actual.font, stored.font)
            XCTAssertEqual(actual.scoreMultiplier, stored.scoreMultiplier, accuracy: 0.0001)
            XCTAssertEqual(actual.nameMultiplier, stored.nameMultiplier, accuracy: 0.0001)
            XCTAssertEqual(actual.secondaryMultiplier, stored.secondaryMultiplier, accuracy: 0.0001)
            XCTAssertNotEqual(preferences.scoreboardTypography(for: pair.1), stored)
        }
    }

    func testDefaultFontOnlyAffectsUnconfiguredScoreboardsAndResetRemovesOverride() {
        let preferences = PreferencesManager.shared
        let configured = ScoreboardStyleID(rawValue: "test_\(UUID().uuidString)")
        let unconfigured = ScoreboardStyleID(rawValue: "test_\(UUID().uuidString)")
        let originalDefault = preferences.defaultScoreboardFont
        defer {
            preferences.resetScoreboardTypography(for: configured)
            preferences.resetScoreboardTypography(for: unconfigured)
            preferences.defaultScoreboardFont = originalDefault
        }
        preferences.setScoreboardTypography(
            ScoreboardTypographyPreference(
                font: .sports,
                scoreMultiplier: 1.2,
                nameMultiplier: 1.1,
                secondaryMultiplier: 0.9
            ),
            for: configured
        )

        preferences.defaultScoreboardFont = ScoreboardFont.monospaced.rawValue

        XCTAssertEqual(preferences.scoreboardTypography(for: configured).font, .sports)
        XCTAssertEqual(preferences.scoreboardTypography(for: unconfigured).font, .monospaced)
        preferences.resetScoreboardTypography(for: configured)
        XCTAssertFalse(preferences.hasScoreboardTypography(for: configured))
        XCTAssertEqual(preferences.scoreboardTypography(for: configured).font, .monospaced)
    }

    func testElementTypographyKeepsIndependentRolesAndPersists() {
        let preferences = PreferencesManager.shared
        let style = ScoreboardStyleID(rawValue: "test_\(UUID().uuidString)")
        defer { preferences.resetScoreboardTypography(for: style) }
        let session = ScoreboardTypographySession(styleID: style, preferences: preferences)
        session.updateElementMultiplier(1.4, for: .gameScore, isLargeScreen: false)
        XCTAssertEqual(session.effectivePreference.multiplier(for: ScoreboardStyleElementKeyV2.gameScore), 1.4, accuracy: 0.0001)
        XCTAssertEqual(session.effectivePreference.multiplier(for: ScoreboardStyleElementKeyV2.setScore), 1)
        XCTAssertEqual(session.effectivePreference.multiplier(for: ScoreboardStyleElementKeyV2.matchTitle), 1)
        session.updateElementMultiplier(1.2, for: .setScore, isLargeScreen: false)
        session.applyPreview(preferences: preferences)
        let restored = ScoreboardTypographySession(styleID: style, preferences: preferences)
        XCTAssertEqual(restored.effectivePreference.multiplier(for: ScoreboardStyleElementKeyV2.gameScore), 1.4, accuracy: 0.0001)
        XCTAssertEqual(restored.effectivePreference.multiplier(for: ScoreboardStyleElementKeyV2.setScore), 1.2, accuracy: 0.0001)
        restored.updateElementMultiplier(1.5, for: .matchTitle, isLargeScreen: false)
        restored.cancelPreview()
        XCTAssertEqual(restored.effectivePreference.multiplier(for: ScoreboardStyleElementKeyV2.matchTitle), 1)
    }

    func testTypographySessionPreviewsCancelsAppliesAndResetsAtomically() {
        let preferences = PreferencesManager.shared
        let style = ScoreboardStyleID(rawValue: "test_\(UUID().uuidString)")
        defer { preferences.resetScoreboardTypography(for: style) }
        let session = ScoreboardTypographySession(styleID: style, preferences: preferences)

        session.updateFont(.sports)
        session.updateMultiplier(1.25, for: .score, isLargeScreen: false)
        XCTAssertEqual(session.effectivePreference.font, .sports)
        XCTAssertFalse(preferences.hasScoreboardTypography(for: style))

        session.cancelPreview()
        XCTAssertEqual(session.effectivePreference.font, preferences.resolvedDefaultScoreboardFont)
        XCTAssertFalse(preferences.hasScoreboardTypography(for: style))

        session.updateFont(.sports)
        session.updateMultiplier(1.25, for: .score, isLargeScreen: false)
        session.applyPreview(preferences: preferences)
        XCTAssertTrue(preferences.hasScoreboardTypography(for: style))
        XCTAssertEqual(preferences.scoreboardTypography(for: style).scoreMultiplier, 1.25)

        session.resetPreview(preferences: preferences)
        XCTAssertTrue(preferences.hasScoreboardTypography(for: style))
        session.applyPreview(preferences: preferences)
        XCTAssertFalse(preferences.hasScoreboardTypography(for: style))
    }

    func testLocalDisplaySnapshotCarriesTypographyMultipliers() throws {
        let state = LocalScoreboardDisplayState(
            gameID: "uno",
            title: "UNO",
            leftName: "A",
            rightName: "B",
            leftScore: "25",
            rightScore: "40",
            leftDetail: nil,
            rightDetail: nil,
            themeID: "default",
            fontID: "sports",
            scoreMultiplier: 1.25,
            nameMultiplier: 0.9,
            secondaryMultiplier: 1.1,
            finished: false,
            revision: 1
        )
        let decoded = try JSONDecoder().decode(
            LocalScoreboardDisplayState.self,
            from: JSONEncoder().encode(state)
        )

        XCTAssertEqual(decoded.scoreMultiplier, 1.25)
        XCTAssertEqual(decoded.nameMultiplier, 0.9)
        XCTAssertEqual(decoded.secondaryMultiplier, 1.1)
    }

    func testDialogGridControlsFitNarrowAndRegularWidths() {
        XCTAssertEqual(
            ScoreboardLayoutMetrics.fittedGridItemSize(
                containerWidth: 288,
                columns: 4,
                spacing: 10,
                horizontalPadding: 16,
                preferredSize: 60,
                minimumSize: 36
            ),
            56
        )
        XCTAssertEqual(
            ScoreboardLayoutMetrics.fittedGridItemSize(
                containerWidth: 144,
                columns: 3,
                spacing: 6,
                horizontalPadding: 4,
                preferredSize: 56,
                minimumSize: 28
            ),
            41
        )
        XCTAssertEqual(
            ScoreboardLayoutMetrics.fittedGridItemSize(
                containerWidth: 250,
                columns: 4,
                spacing: 10,
                horizontalPadding: 16,
                preferredSize: 60,
                minimumSize: 36
            ),
            47
        )
    }

    func testStyleV2DecodesLegacyProfileAndKeepsTextCompatibility() throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "team0Hex": "112233",
            "team1Hex": "445566",
            "centerHex": "778899",
            "foregroundHex": "ABCDEF",
            "backgroundHex": "000000",
            "autoContrast": false
        ])
        let profile = try JSONDecoder().decode(ScoreboardStyleProfileV2.self, from: data)

        XCTAssertEqual(profile.themeCode, ScoreboardTheme.defaultTheme.rawValue)
        XCTAssertEqual(profile.team0TextHex, "ABCDEF")
        XCTAssertEqual(profile.team1TextHex, "ABCDEF")
        XCTAssertEqual(profile.centerTextHex, "ABCDEF")
    }

    func testStyleV2SupportsCrossPlatformThemesAndAutomaticContrast() {
        XCTAssertEqual(Set(ScoreboardTheme.allCases.map(\.rawValue)), [
            "default", "pro_dark", "electronic", "retro", "brb", "wrb",
            "ddz_classic", "ddz_pro_dark", "ddz_electronic", "ddz_retro", "ddz_brb", "ddz_wrb"
        ])
        XCTAssertEqual(ScoreboardTheme.genericOptions.map(\.rawValue), [
            "default", "pro_dark", "electronic", "retro", "brb", "wrb"
        ])
        XCTAssertEqual(ScoreboardTheme.doudizhuOptions.map(\.rawValue), [
            "ddz_classic", "ddz_pro_dark", "ddz_electronic", "ddz_retro", "ddz_brb", "ddz_wrb"
        ])
        XCTAssertEqual(ScoreboardStyleProfileV2.autoTextHex(for: "FFFFFF"), "111111")
        XCTAssertEqual(ScoreboardStyleProfileV2.autoTextHex(for: "000000"), "FFFFFF")

        // 斗地主 wrb：白面板 + 左红/中绿/右蓝固定文字（对齐安卓 defaultDoudizhuStyleProfileV2）。
        let wrb = ScoreboardStyleProfileV2.default(
            for: ScoreboardStyleID(gameType: .doudizhu),
            theme: .wrb
        )
        XCTAssertEqual(wrb.themeCode, "ddz_wrb")
        XCTAssertEqual(wrb.team0Hex, "FFFFFF")
        XCTAssertEqual(wrb.team0TextHex, "FF0000")
        XCTAssertEqual(wrb.team1TextHex, "1E5BFF")
        XCTAssertEqual(wrb.centerTextHex, "1B5E20")
        XCTAssertFalse(wrb.autoContrast)
    }

    func testStyleV2PersistsPerProjectAndTracksRecentColors() {
        let preferences = PreferencesManager.shared
        let first = ScoreboardStyleID(rawValue: "style_test_\(UUID().uuidString)")
        let second = ScoreboardStyleID(rawValue: "style_test_\(UUID().uuidString)")
        let oldRecent = preferences.scoreboardRecentStyleColors
        defer {
            preferences.resetScoreboardStyleProfileV2(for: first)
            preferences.resetScoreboardStyleProfileV2(for: second)
            preferences.scoreboardRecentStyleColors = oldRecent
        }

        let profile = ScoreboardStyleProfileV2.default(for: first, theme: .brb)
        preferences.setScoreboardStyleProfileV2(profile, for: first)
        preferences.rememberScoreboardStyleColors(["#123456", "abcdef", "bad"])

        XCTAssertEqual(preferences.scoreboardStyleProfileV2(for: first), profile)
        XCTAssertNotEqual(preferences.scoreboardStyleProfileV2(for: second), profile)
        XCTAssertEqual(Array(preferences.scoreboardRecentStyleColors.prefix(2)), ["123456", "ABCDEF"])
    }

    func testLocalProjectionAvatarsAreClearedOnReleaseAndExcludedFromCodable() throws {
        let compact = LocalScoreboardDisplayState(
            gameID: "basketball",
            title: "",
            leftName: "A",
            rightName: "B",
            leftScore: "0",
            rightScore: "0",
            leftDetail: nil,
            rightDetail: nil,
            themeID: "dark",
            fontID: "system",
            finished: false,
            revision: 1,
            participantAvatars: [
                LocalProjectionAvatarSeat.left: .asset(String(repeating: "a", count: 64))
            ]
        )
        let state = ScoreboardDisplayState(compactState: compact)
        let outputs = ScoreboardDisplayOutputs.shared
        let owner = "avatar-test-\(UUID().uuidString)"
        let lease = outputs.bind(ownerID: owner, initial: state,
                                 localParticipantAvatars: compact.participantAvatars ?? [:])
        XCTAssertEqual(outputs.localParticipantAvatars[LocalProjectionAvatarSeat.left]?.assetSha256,
                       String(repeating: "a", count: 64))
        outputs.release(ownerID: owner, leaseID: lease)
        XCTAssertTrue(outputs.localParticipantAvatars.isEmpty)
        XCTAssertFalse(String(data: try JSONEncoder().encode(compact), encoding: .utf8)?.contains("participantAvatars") == true)
    }

    func testScoreboardOverlaySafeAreaResolverAvoidsDoublePadding() {
        let windowBounds = CGRect(x: 0, y: 0, width: 874, height: 402)
        let windowInsets = UIEdgeInsets(top: 0, left: 62, bottom: 21, right: 62)

        let fullBleed = ScoreboardOverlaySafeAreaResolver.remainingInsets(
            globalFrame: windowBounds,
            windowBounds: windowBounds,
            windowSafeAreaInsets: windowInsets
        )
        XCTAssertEqual(fullBleed.top, 0)
        XCTAssertEqual(fullBleed.leading, 62)
        XCTAssertEqual(fullBleed.bottom, 21)
        XCTAssertEqual(fullBleed.trailing, 62)

        let alreadySafe = ScoreboardOverlaySafeAreaResolver.remainingInsets(
            globalFrame: CGRect(x: 62, y: 0, width: 750, height: 381),
            windowBounds: windowBounds,
            windowSafeAreaInsets: windowInsets
        )
        XCTAssertEqual(alreadySafe.top, 0)
        XCTAssertEqual(alreadySafe.leading, 0)
        XCTAssertEqual(alreadySafe.bottom, 0)
        XCTAssertEqual(alreadySafe.trailing, 0)

        let portraitFullBleed = ScoreboardOverlaySafeAreaResolver.remainingInsets(
            globalFrame: CGRect(x: 0, y: 0, width: 402, height: 874),
            windowBounds: CGRect(x: 0, y: 0, width: 402, height: 874),
            windowSafeAreaInsets: UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0)
        )
        XCTAssertEqual(portraitFullBleed.top, 62)
        XCTAssertEqual(portraitFullBleed.bottom, 34)
        XCTAssertEqual(portraitFullBleed.leading, 0)
        XCTAssertEqual(portraitFullBleed.trailing, 0)
    }
}
