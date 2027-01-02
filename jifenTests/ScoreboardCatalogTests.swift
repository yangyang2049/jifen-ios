import XCTest
import PersistenceCore
import RecordCore
import ScoreCore
import SessionCore
import SwiftUI
import UIKit
@testable import jifen

// Expected values here compare against runtime NSLocalizedString output, so
// they stay locale-agnostic by design. Do not "fix" them for zh-Hant.
@MainActor
final class ScoreboardCatalogTests: XCTestCase {
    func testQuickStartDefaultsFollowAsianAndEuropeanUILanguages() {
        let badmintonLocales = [
            "zh-Hans", "zh-Hant", "ja-JP", "ko-KR", "id-ID", "ms-MY", "th-TH", "vi-VN",
            "hi-IN", "bn-BD", "gu-IN", "kn-IN", "ml-IN", "mr-IN", "or-IN", "pa-IN", "ta-IN", "te-IN", "ur-PK"
        ]
        let tennisLocales = [
            "en", "en-US", "en-GB", "en-AU", "en-CA", "de-DE", "fr-FR", "fr-CA",
            "es-ES", "es-MX", "pt-PT", "pt-BR", "ru-RU", "it-IT", "nl-NL", "ar-SA", "he-IL"
        ]
        for localization in badmintonLocales {
            XCTAssertEqual(QuickStartConfig.defaults(for: localization).secondarySport, .badminton, localization)
        }
        for localization in tennisLocales {
            XCTAssertEqual(QuickStartConfig.defaults(for: localization).secondarySport, .tennis, localization)
        }
    }

    func testQuickStartDefaultsIgnoreCountryAndHandleLocaleIdentifierVariants() {
        for localization in ["en-IN", "en_TH", "fr-IN", "es-CN", "EN_us", "unrecognized"] {
            XCTAssertEqual(QuickStartConfig.defaults(for: localization).secondarySport, .tennis, localization)
        }
        for localization in ["zh-US", "hi_GB", "id-US", "JA_de", "ur-GB"] {
            XCTAssertEqual(QuickStartConfig.defaults(for: localization).secondarySport, .badminton, localization)
        }
    }

    func testQuickStartDefaultsKeepBasketballFirstAndDistinctSportsForEveryAppLanguage() {
        for localization in Bundle.main.localizations where localization != "Base" {
            let config = QuickStartConfig.defaults(for: localization)
            XCTAssertEqual(config.primarySport, .basketball, localization)
            XCTAssertEqual(Set([config.primarySport, config.secondarySport, config.tertiarySport]).count, 3, localization)
            for sport in [config.primarySport, config.secondarySport, config.tertiarySport] {
                XCTAssertTrue(QuickStartConfig.selectableGameTypes.contains(sport), localization)
            }
        }
    }

    func testQuickStartFreshAndInvalidStorageKeepLanguageDefaultsAcrossDeviceLayouts() {
        let layouts = [(false, false), (true, false), (true, true)]
        for localization in ["en-IN", "ja", "hi", "de", "pt-BR"] {
            for invalidStorage in [false, true] {
                for (largeScreen, twoInOne) in layouts {
                    let suite = "QuickStartDefaultsTests.\(UUID().uuidString)"
                    let defaults = UserDefaults(suiteName: suite)!
                    defer { defaults.removePersistentDomain(forName: suite) }
                    if invalidStorage { defaults.set(Data([0, 1, 2]), forKey: "quickStartConfig") }
                    let manager = QuickStartConfigManager(userDefaults: defaults, localization: localization)
                    manager.configureDefaultsIfNeeded(isLargeScreen: largeScreen, is2in1: twoInOne)
                    XCTAssertEqual(manager.quickStartConfig, QuickStartConfig.defaults(for: localization))
                    XCTAssertEqual(manager.configurationReadCount, 1)
                    XCTAssertEqual(defaults.data(forKey: "quickStartConfig"), invalidStorage ? Data([0, 1, 2]) : nil)
                }
            }
        }
    }

    func testQuickStartSavedChoicesSurviveLanguageChangesAndCompactEditing() async throws {
        let suite = "QuickStartSavedTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let manager = QuickStartConfigManager(userDefaults: defaults, localization: "en")
        try await manager.setSports(primary: .snooker, secondary: .pingpong, tertiary: .football)
        try await manager.setSports(primary: .boxing, secondary: .badminton, tertiary: nil)
        let savedData = defaults.data(forKey: "quickStartConfig")
        let expected = QuickStartConfig(primarySport: .boxing, secondarySport: .badminton, tertiarySport: .football)
        for localization in ["ja", "hi", "en-GB", "ru"] {
            let restored = QuickStartConfigManager(userDefaults: defaults, localization: localization)
            restored.configureDefaultsIfNeeded(isLargeScreen: true, is2in1: true)
            XCTAssertEqual(restored.quickStartConfig, expected)
            XCTAssertEqual(defaults.data(forKey: "quickStartConfig"), savedData)
            XCTAssertEqual(restored.configurationReadCount, 1)
        }
    }

    func testQuickStartLegacyTwoSlotChoicesRetainTheirMigrationContract() throws {
        let data = Data(#"{"primarySport":"badminton","secondarySport":"snooker"}"#.utf8)
        let restored = try JSONDecoder().decode(QuickStartConfig.self, from: data)
        XCTAssertEqual(restored.primarySport, .badminton)
        XCTAssertEqual(restored.secondarySport, .snooker)
        XCTAssertEqual(restored.tertiarySport, .tennis)
    }

    func testCommonNamePolicyUsesPlayerNamesForSinglesAndDoublesMembers() {
        let playerGames: [jifen.GameType] = [
            .pingpong, .badminton, .tennis, .pickleball, .foosball,
            .archery, .basketballTraining, .footballShootingTraining, .boxing, .billiards, .snooker, .eightBall, .nineBall,
            .doudizhu, .uno, .multiScoreboard
        ]

        for game in playerGames {
            XCTAssertEqual(
                ScoreboardCommonNamePolicy.nameType(for: game),
                .player,
                "\(game) should use common player names"
            )
        }

        let rallyPlayerGames: [ScoreCore.GameType] = [
            .pingpong, .pingpongDoubles,
            .badminton, .badmintonDoubles,
            .tennis, .tennisDoubles,
            .pickleball, .pickleballDoubles,
            .foosball, .foosballDoubles
        ]
        for game in rallyPlayerGames {
            XCTAssertEqual(
                ScoreboardCommonNamePolicy.rallyNameType(for: game),
                .player,
                "\(game) should use common player names"
            )
        }
    }

    func testCommonNamePolicyKeepsActualTeamProjectsOnTeamNames() {
        let teamGames: [jifen.GameType] = [
            .football, .basketball, .threeBasketball,
            .volleyball, .beachVolleyball, .airVolleyball,
            .guandan, .shengji, .simpleScore
        ]

        for game in teamGames {
            XCTAssertEqual(
                ScoreboardCommonNamePolicy.nameType(for: game),
                .team,
                "\(game) should use common team names"
            )
        }

        for game: ScoreCore.GameType in [.volleyball, .beachVolleyball, .airVolleyball] {
            XCTAssertEqual(ScoreboardCommonNamePolicy.rallyNameType(for: game), .team)
        }
    }

    func testCommonNamePolicyExplicitlyPartitionsEveryGameType() {
        let playerGames: Set<jifen.GameType> = [
            .pingpong, .badminton, .shuttlecock, .squash, .tennis, .softTennis, .padel,
            .checkers, .boxing, .billiards, .snooker, .eightBall, .nineBall,
            .pickleball, .archery, .basketballTraining, .footballShootingTraining, .doudizhu, .uno, .foosball,
            .multiScoreboard, .stopwatch, .go, .xiangqi, .chess, .douniu, .mahjong
        ]
        let teamGames: Set<jifen.GameType> = [
            .basketball, .threeBasketball, .football, .football5v5,
            .volleyball, .beachVolleyball, .airVolleyball,
            .guandan, .shengji, .simpleScore, .counter
        ]

        XCTAssertTrue(playerGames.isDisjoint(with: teamGames))
        XCTAssertEqual(playerGames.union(teamGames), Set(jifen.GameType.allCases))

        for game in playerGames {
            XCTAssertEqual(ScoreboardCommonNamePolicy.nameType(for: game), .player)
        }
        for game in teamGames {
            XCTAssertEqual(ScoreboardCommonNamePolicy.nameType(for: game), .team)
        }
    }

    func testUnfinishedDoublesTitleGroupsPlayersByTeam() {
        let participants: [SessionParticipant] = [
            .init(id: "left-top", name: "红A"),
            .init(id: "right-top", name: "蓝A"),
            .init(id: "left-bottom", name: "红B"),
            .init(id: "right-bottom", name: "蓝B")
        ]
        XCTAssertEqual(
            UnfinishedGameSummary.matchTitle(participants: participants, gameType: .tennisDoubles),
            "红A/红B vs 蓝A/蓝B"
        )

        let legacy = participants.map { SessionParticipant(id: UUID().uuidString, name: $0.name) }
        XCTAssertEqual(
            UnfinishedGameSummary.matchTitle(participants: legacy, gameType: .foosballDoubles),
            "红A/红B vs 蓝A/蓝B"
        )
        XCTAssertEqual(
            UnfinishedGameSummary.matchTitle(participants: legacy, gameType: .nineBall),
            "红A vs 蓝A"
        )
        XCTAssertEqual(
            UnfinishedGameSummary.matchTitle(participants: legacy, gameType: .doudizhu),
            "红A vs 蓝A vs 红B vs 蓝B"
        )
    }

    func testFamilyRecordFilterKeepsLegacyUnclassifiedRecordsVisible() {
        let legacyRecord = ScoreboardRecord(
            id: "legacy-unclassified",
            gameType: .tennis,
            startTime: Date(timeIntervalSince1970: 1),
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: 1,
            team2FinalScore: 0,
            totalScoreChanges: 1
        )
        let summary = ScoreboardRecordSummary(from: legacyRecord)
        let family = RecordsProjectFilter(gameType: .tennis, scope: .family)
        let singles = RecordsProjectFilter(gameType: .tennis, scope: .exact(.tennis))
        let doubles = RecordsProjectFilter(gameType: .tennis, scope: .exact(.tennisDoubles))

        XCTAssertTrue(family.matches(scoreboard: summary))
        XCTAssertFalse(singles.matches(scoreboard: summary))
        XCTAssertFalse(doubles.matches(scoreboard: summary))
        XCTAssertTrue(family.matches(scoreCoreGameType: .tennisDoubles))
        XCTAssertFalse(singles.matches(scoreCoreGameType: .tennisDoubles))
    }

    func testRecordsSelectionSelectsAndDeselectsOnlyCurrentVisibleResults() {
        let scoreA = RecordsTabRecordSelectionID.scoreboard("score-a")
        let scoreB = RecordsTabRecordSelectionID.scoreboard("score-b")
        let timerA = RecordsTabRecordSelectionID.timer("timer-a")
        var selection = RecordsTabSelectionState()

        selection.toggleAll([scoreA, scoreB, timerA])
        XCTAssertTrue(selection.containsAll([scoreA, scoreB, timerA]))
        XCTAssertEqual(selection.count, 3)
        XCTAssertEqual(selection.scoreboardRecordIDs, ["score-a", "score-b"])
        XCTAssertEqual(selection.timerRecordIDs, ["timer-a"])

        selection.toggleAll([scoreA, timerA])
        XCTAssertFalse(selection.contains(scoreA))
        XCTAssertTrue(selection.contains(scoreB), "A current-visible deselect must not remove hidden selections")
        XCTAssertFalse(selection.contains(timerA))
    }

    func testRecordsSelectionConvergesAfterSearchFilterTabOrDeletionChanges() {
        let scoreA = RecordsTabRecordSelectionID.scoreboard("score-a")
        let scoreB = RecordsTabRecordSelectionID.scoreboard("score-b")
        let timerA = RecordsTabRecordSelectionID.timer("timer-a")
        var selection = RecordsTabSelectionState()

        selection.toggleAll([scoreA, scoreB, timerA])
        selection.reconcile(with: [scoreB, timerA])
        XCTAssertEqual(selection.count, 2)
        XCTAssertFalse(selection.contains(scoreA))

        selection.replace(with: [.timer("failed-delete")])
        XCTAssertEqual(selection.timerRecordIDs, ["failed-delete"])
        selection.clear()
        XCTAssertTrue(selection.isEmpty)
    }

    func testDialogControlGrayMatchesSegmentedControlFillInLightMode() {
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)
        let darkTraits = UITraitCollection(userInterfaceStyle: .dark)
        let actual = UIColor(Theme.dialogControlBackground)

        XCTAssertTrue(
            actual.resolvedColor(with: lightTraits).isEqual(
                UIColor.tertiarySystemFill.resolvedColor(with: lightTraits)
            )
        )
        XCTAssertTrue(
            actual.resolvedColor(with: darkTraits).isEqual(
                UIColor.secondarySystemFill.resolvedColor(with: darkTraits)
            )
        )
    }

    func testDialogSurfaceUsesElevatedDarkBackgroundAndWhiteLightBackground() {
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)
        let darkTraits = UITraitCollection(userInterfaceStyle: .dark)
        let actual = UIColor(Theme.dialogSurfaceBackground)

        XCTAssertTrue(
            actual.resolvedColor(with: lightTraits).isEqual(
                UIColor.systemBackground.resolvedColor(with: lightTraits)
            )
        )
        XCTAssertTrue(
            actual.resolvedColor(with: darkTraits).isEqual(
                UIColor.secondarySystemBackground.resolvedColor(with: darkTraits)
            )
        )
    }

    func testPrimaryPageCardsShareTheSameStableSurfaceColor() {
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)
        let darkTraits = UITraitCollection(userInterfaceStyle: .dark)
        let standard = UIColor(Theme.appCardBackground)
        let expectedDark = UIColor(red: 32 / 255, green: 32 / 255, blue: 34 / 255, alpha: 1)

        XCTAssertTrue(standard.resolvedColor(with: lightTraits).isEqual(UIColor.white))
        XCTAssertTrue(standard.resolvedColor(with: darkTraits).isEqual(expectedDark))

        for cardColor in [Theme.homeNeutralCardBackground, Theme.homeCardDark, Theme.surface] {
            let actual = UIColor(cardColor)
            XCTAssertTrue(
                actual.resolvedColor(with: lightTraits).isEqual(
                    standard.resolvedColor(with: lightTraits)
                )
            )
            XCTAssertTrue(
                actual.resolvedColor(with: darkTraits).isEqual(
                    standard.resolvedColor(with: darkTraits)
                )
            )
        }
    }

    func testTennisInlineScoresReserveCenterLineSpace() {
        // 安卓基准：网球主分与羽毛球共用 halfPanelMainScoreSp，无行内缩减。
        let halfPanel = CGSize(width: 912, height: 1_365)
        let indicator = ScoreboardLayoutMetrics.serveIndicatorSize(halfViewportSize: halfPanel)
        let clearance = ScoreboardLayoutMetrics.tennisCenterLineClearance(halfViewportSize: halfPanel)
        XCTAssertGreaterThan(clearance, indicator)

        let nameRegion = ScoreboardLayoutMetrics.tennisSinglesNameRegionHeight(
            panelHeight: halfPanel.height,
            nameFontSize: 72
        )
        XCTAssertGreaterThan(nameRegion, 72)
    }

    func testNineBallScoresShareAFontWithoutClippingEdgeColumns() {
        for count in 3...4 {
            for size in [CGSize(width: 874, height: 402), CGSize(width: 667, height: 375),
                         CGSize(width: 402, height: 874), CGSize(width: 375, height: 667)] {
                let columns = ScoreboardPlayerGridLayout.nineBallRows(
                    playerCount: count, containerSize: size, forceWide: size.width > size.height
                )[0].count
                let width = size.width / CGFloat(columns)
                let edge: CGFloat = size.width == 874 ? 62 : 0
                for scores in [Array(["-10", "-10", "-10", "30"].prefix(count)),
                               Array(["-1024", "5", "-76", "1095"].prefix(count))] {
                    let limit = ScoreboardPlayerGridLayout.nineBallScoreWidthLimit(
                        scores: scores, columns: columns, columnWidth: width, edgeInset: edge, font: .default
                    )
                    XCTAssertGreaterThan(limit, 24)
                    let font = UIFont.monospacedDigitSystemFont(ofSize: limit, weight: .bold)
                    for (index, text) in scores.enumerated() {
                        let measured = (text as NSString).size(withAttributes: [.font: font]).width
                        let outer = index % columns == 0 || index % columns == columns - 1
                        XCTAssertLessThanOrEqual(measured + 2 * Theme.xs, width - (outer ? edge : 0))
                    }
                }
            }
        }
    }

    func testEditDoneOnlyDisplacesOverlappingRows() {
        let done = CGRect(x: 599, y: 307, width: 48, height: 48)
        let row = CGRect(x: 375, y: 292, width: 240, height: 50)
        let shift = ScoreboardLayoutMetrics.editRowOffset(row: row, done: done)
        XCTAssertEqual(shift, -20)
        XCTAssertEqual(row.maxX + shift, done.minX - 4)
        XCTAssertEqual(ScoreboardLayoutMetrics.editRowOffset(row: row.offsetBy(dx: -20, dy: 0), done: done), 0)
        XCTAssertEqual(ScoreboardLayoutMetrics.editRowOffset(row: row.offsetBy(dx: 0, dy: -70), done: done), 0)
        XCTAssertEqual(ScoreboardLayoutMetrics.editRowOffset(row: row, done: .zero), 0)
    }

    func testTennisDoublesEditLayoutFitsShortAndRegularLandscapeHeights() {
        func metrics(
            panelHeight: CGFloat,
            screenWidth: CGFloat,
            isLargeScreen: Bool,
            secondaryRowCount: Int = 2
        ) -> TennisDoublesEditLayoutMetrics {
            let namesHeight = ScoreboardLayoutMetrics.doublesEditNamesRegionHeight(
                isLargeScreen: isLargeScreen,
                screenWidth: screenWidth
            )
            return ScoreboardLayoutMetrics.tennisDoublesEditLayout(
                regularMainSize: 148,
                regularSecondarySize: 58,
                panelHeight: panelHeight,
                namesRegionHeight: namesHeight,
                secondaryRowCount: secondaryRowCount,
                isLargeScreen: isLargeScreen
            )
        }

        let compact375 = metrics(panelHeight: 375, screenWidth: 844, isLargeScreen: false)
        let compact390 = metrics(panelHeight: 390, screenWidth: 844, isLargeScreen: false)
        let regular430 = metrics(panelHeight: 430, screenWidth: 932, isLargeScreen: false)
        let tablet684 = metrics(panelHeight: 684, screenWidth: 1_366, isLargeScreen: true)

        for result in [compact375, compact390, regular430, tablet684] {
            XCTAssertLessThanOrEqual(
                result.estimatedContentHeight,
                result.availableScoreHeight + 0.01
            )
        }

        XCTAssertGreaterThan(compact375.mainFontSize, 34)
        XCTAssertGreaterThan(compact375.secondaryFontSize, 24)
        // 局分/盘分标签现在与数值同行、跨中线显示；375pt 已能容纳完整目标字号，
        // 因此 390pt 不应再人为放大，两个短屏档位都保持稳定字号。
        XCTAssertEqual(
            compact375.mainFontSize,
            ScoreboardLayoutMetrics.tennisDoublesEditMainScoreFontSize(
                regularSize: 148,
                isLargeScreen: false
            )
        )
        XCTAssertEqual(compact390.mainFontSize, compact375.mainFontSize)
        XCTAssertEqual(
            regular430.mainFontSize,
            ScoreboardLayoutMetrics.tennisDoublesEditMainScoreFontSize(
                regularSize: 148,
                isLargeScreen: false
            )
        )
        XCTAssertEqual(
            tablet684.mainFontSize,
            ScoreboardLayoutMetrics.tennisDoublesEditMainScoreFontSize(
                regularSize: 148,
                isLargeScreen: true
            )
        )

        let tieBreakOnly = metrics(
            panelHeight: 375,
            screenWidth: 844,
            isLargeScreen: false,
            secondaryRowCount: 0
        )
        XCTAssertEqual(tieBreakOnly.mainFontSize, regular430.mainFontSize)
        XCTAssertLessThanOrEqual(
            tieBreakOnly.estimatedContentHeight,
            tieBreakOnly.availableScoreHeight + 0.01
        )
    }

    func testScoreboardNameEditorBreakpointsAndDoublesRegionFitFields() {
        XCTAssertEqual(ScoreboardLayoutMetrics.scoreboardNameEditorWidth(screenWidth: 667), 180)
        XCTAssertEqual(ScoreboardLayoutMetrics.scoreboardNameEditorWidth(screenWidth: 844), 220)
        XCTAssertEqual(ScoreboardLayoutMetrics.scoreboardNameEditorWidth(screenWidth: 1_024), 252)
        XCTAssertEqual(ScoreboardLayoutMetrics.scoreboardNameEditorWidth(screenWidth: 1_200), 300)
        XCTAssertEqual(ScoreboardLayoutMetrics.scoreboardNameEditorWidth(screenWidth: 1_400), 330)
        XCTAssertEqual(ScoreboardLayoutMetrics.scoreboardNameEditorWidth(screenWidth: 1_600), 360)

        XCTAssertEqual(
            ScoreboardLayoutMetrics.scoreboardNameEditorHeight(screenWidth: 844),
            ScoreboardConstants.minimumTouchTarget
        )
        XCTAssertEqual(ScoreboardLayoutMetrics.scoreboardNameEditorHeight(screenWidth: 1_200), 46)
        XCTAssertEqual(ScoreboardLayoutMetrics.scoreboardNameEditorHeight(screenWidth: 1_400), 48)
        XCTAssertEqual(ScoreboardLayoutMetrics.scoreboardNameEditorHeight(screenWidth: 1_600), 52)

        let phoneNamesHeight = ScoreboardLayoutMetrics.doublesEditNamesRegionHeight(
            isLargeScreen: false,
            screenWidth: 844
        )
        let phoneFieldsHeight = ScoreboardConstants.minimumTouchTarget * 2 + 4 + 6 + 4
        XCTAssertGreaterThanOrEqual(phoneNamesHeight, phoneFieldsHeight)
        XCTAssertEqual(
            ScoreboardLayoutMetrics.doublesEditNamesRegionHeight(
                isLargeScreen: true,
                screenWidth: 1_366
            ),
            138
        )
    }

    func testThreeDigitRallyScoresCompactOnTopOfTheUserMultiplier() {
        XCTAssertEqual(ScoreboardLayoutMetrics.threeDigitMainScoreScale(scoreText: "99"), 1)
        XCTAssertEqual(ScoreboardLayoutMetrics.threeDigitMainScoreScale(scoreText: "100"), 0.75)
        XCTAssertEqual(ScoreboardLayoutMetrics.threeDigitMainScoreScale(scoreText: "-100"), 0.75)
        XCTAssertEqual(ScoreboardLayoutMetrics.threeDigitMainScoreScale(scoreText: "1,000"), 0.75)

        let preference = ScoreboardTypographyPreference(
            font: .default,
            scoreMultiplier: 1.4,
            nameMultiplier: 1,
            secondaryMultiplier: 1
        )
        let twoDigit = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .rally,
                containerSize: CGSize(width: 2_000, height: 720),
                nameText: "",
                scoreText: "99",
                preference: preference,
                isLargeScreen: true
            )
        )
        let threeDigit = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .rally,
                containerSize: CGSize(width: 2_000, height: 720),
                nameText: "",
                scoreText: "100",
                preference: preference,
                scoreBaseScale: ScoreboardLayoutMetrics.threeDigitMainScoreScale(scoreText: "100"),
                isLargeScreen: true
            )
        )

        XCTAssertEqual(
            threeDigit.scoreFontSize,
            (twoDigit.scoreFontSize * 0.75).rounded(),
            accuracy: 1
        )
    }

    func testFullscreenBarrageControlsClearSafeAreasInPortraitAndLandscape() {
        let portrait = FullscreenBarrageOverlayLayout.padding(
            for: UIEdgeInsets(top: 59, left: 0, bottom: 34, right: 0),
            rotatesContentClockwise: false
        )
        XCTAssertEqual(portrait.top, 65)
        XCTAssertEqual(portrait.bottom, 40)
        XCTAssertEqual(portrait.leading, 16)
        XCTAssertEqual(portrait.trailing, 16)

        let landscape = FullscreenBarrageOverlayLayout.padding(
            for: UIEdgeInsets(top: 0, left: 59, bottom: 21, right: 59),
            rotatesContentClockwise: false
        )
        XCTAssertEqual(landscape.top, 6)
        XCTAssertEqual(landscape.bottom, 27)
        XCTAssertEqual(landscape.leading, 65)
        XCTAssertEqual(landscape.trailing, 65)
    }

    func testFullscreenBarrageControlsRemapSafeAreasForRotatedWindowContent() {
        let rotated = FullscreenBarrageOverlayLayout.padding(
            for: UIEdgeInsets(top: 24, left: 8, bottom: 20, right: 12),
            rotatesContentClockwise: true
        )

        XCTAssertEqual(rotated.top, 18)
        XCTAssertEqual(rotated.bottom, 14)
        XCTAssertEqual(rotated.leading, 30)
        XCTAssertEqual(rotated.trailing, 26)
    }

    func testTimerAndToolCatalogCountsIncludeNewParityFeatures() {
        XCTAssertEqual(GameCatalog.timerAllItems.count, 7)
        XCTAssertEqual(Set(GameCatalog.timerAllItems).count, 7)
        XCTAssertTrue(GameCatalog.timerAllItems.contains(.checkers))
        XCTAssertEqual(ToolItem.allTools.count, 10)
        XCTAssertTrue(ToolItem.allTools.contains { $0.id == "random_team" })
        XCTAssertTrue(ToolItem.allTools.contains { $0.id == "fullscreen_barrage" })
    }

    func testHomeUsesWideLayoutForExpandedWindowsRegardlessOfDevice() {
        // Expanded windows can belong to an iPad or an unfolded phone.
        XCTAssertTrue(
            HomeLayoutPolicy.usesWideLayout(
                size: CGSize(width: 1_366, height: 1_024),
                usesExpandedLayout: true
            )
        )
        XCTAssertTrue(
            HomeLayoutPolicy.usesWideLayout(
                size: CGSize(width: 1_024, height: 1_366),
                usesExpandedLayout: true
            )
        )
        XCTAssertFalse(
            HomeLayoutPolicy.usesWideLayout(
                size: CGSize(width: 700, height: 500),
                usesExpandedLayout: true
            )
        )
        XCTAssertTrue(HomeLayoutPolicy.usesWideLayout(size: CGSize(width: 890, height: 626), usesExpandedLayout: true))
        XCTAssertFalse(HomeLayoutPolicy.usesWideLayout(size: CGSize(width: 466, height: 678), usesExpandedLayout: false))
        XCTAssertFalse(
            HomeLayoutPolicy.usesWideLayout(
                size: CGSize(width: 932, height: 430),
                usesExpandedLayout: false
            )
        )
    }

    func testCatalogColumnsFitCompactAndExpandedWindows() {
        XCTAssertEqual(Theme.catalogColumnCount(availableWidth: 288, usesExpandedLayout: false), 2)
        XCTAssertEqual(Theme.catalogColumnCount(availableWidth: 328, usesExpandedLayout: false), 3)
        XCTAssertEqual(Theme.catalogColumnCount(availableWidth: 578, usesExpandedLayout: true), 4)
        XCTAssertEqual(Theme.catalogColumnCount(availableWidth: 288, usesExpandedLayout: true), 2)
        XCTAssertEqual(Theme.catalogColumnCount(availableWidth: 419, usesExpandedLayout: true), 3)
        XCTAssertEqual(Theme.catalogColumnCount(availableWidth: 420, usesExpandedLayout: true), 4)
    }

    func testSetupDialogUsesCurrentWindowAndClampsSmallWidths() {
        XCTAssertEqual(Theme.dialogWidth(availableWidth: 466, role: .setup, usesExpandedLayout: false), 340)
        XCTAssertEqual(Theme.dialogWidth(availableWidth: 890, role: .setup, usesExpandedLayout: true), 480)
        XCTAssertEqual(Theme.dialogWidth(availableWidth: 320, role: .setup, usesExpandedLayout: true), 288)
        XCTAssertEqual(Theme.pageHorizontalInset(for: .regular), 24)
        XCTAssertEqual(Theme.pageHorizontalInset(for: .compact), 16)
        XCTAssertEqual(Theme.pageHorizontalInset(for: nil), 16)
    }

    func testNormalPageOrientationPolicyAllowsIPadRotationButLocksPhonePortrait() {
        XCTAssertEqual(OrientationLock.defaultOrientation(for: .pad), .all)
        XCTAssertEqual(OrientationLock.defaultOrientation(for: .phone), .portrait)
    }

    func testScoreboardOrientationPolicyKeepsIPadNaturalUntilUserOptsIn() {
        XCTAssertEqual(
            ScoreboardOrientationPolicy.requestedOrientation(
                .landscape,
                usesPadLayout: false,
                forceIPadLandscape: false
            ),
            .landscape
        )
        XCTAssertNil(
            ScoreboardOrientationPolicy.requestedOrientation(
                .landscape,
                usesPadLayout: true,
                forceIPadLandscape: false
            )
        )
        XCTAssertEqual(
            ScoreboardOrientationPolicy.requestedOrientation(
                .portrait,
                usesPadLayout: true,
                forceIPadLandscape: true
            ),
            .landscape
        )
    }

    func testIPadLandscapeHintOnlyAppearsOnceWhenEnteringInPortrait() {
        XCTAssertTrue(
            ScoreboardOrientationPolicy.shouldShowIPadLandscapeHint(
                usesPadLayout: true,
                forceIPadLandscape: false,
                hasShownHint: false,
                interfaceOrientation: .portrait
            )
        )
        XCTAssertFalse(
            ScoreboardOrientationPolicy.shouldShowIPadLandscapeHint(
                usesPadLayout: true,
                forceIPadLandscape: false,
                hasShownHint: false,
                interfaceOrientation: .landscapeLeft
            )
        )
        XCTAssertFalse(
            ScoreboardOrientationPolicy.shouldShowIPadLandscapeHint(
                usesPadLayout: true,
                forceIPadLandscape: true,
                hasShownHint: false,
                interfaceOrientation: .portrait
            )
        )
        XCTAssertFalse(
            ScoreboardOrientationPolicy.shouldShowIPadLandscapeHint(
                usesPadLayout: true,
                forceIPadLandscape: false,
                hasShownHint: true,
                interfaceOrientation: .portrait
            )
        )
    }

    func testOrientationMaskMatchingCoversPortraitAndLandscapeFamilies() {
        XCTAssertTrue(OrientationLock.interfaceOrientation(.portrait, isAllowedBy: .portrait))
        XCTAssertFalse(OrientationLock.interfaceOrientation(.landscapeLeft, isAllowedBy: .portrait))
        XCTAssertTrue(OrientationLock.interfaceOrientation(.landscapeLeft, isAllowedBy: .landscape))
        XCTAssertTrue(OrientationLock.interfaceOrientation(.landscapeRight, isAllowedBy: .all))
    }

    func testPadHomeShowsAtMostTenToolsAndPhoneKeepsCuratedTools() {
        XCTAssertEqual(
            HomeToolsLayoutPolicy.tools(isPad: true).map(\.id),
            Array(ToolItem.allTools.prefix(10)).map(\.id)
        )
        XCTAssertLessThanOrEqual(HomeToolsLayoutPolicy.tools(isPad: true).count, 10)

        let compactIDs = HomeToolsLayoutPolicy.tools(isPad: false).map(\.id)
        XCTAssertEqual(compactIDs, [
            "whistle", "flip_coin", "points_table", "random_team", "dice",
            "ten_second", "red_yellow_card", "fullscreen_barrage", "time", "aa_calculator"
        ])
    }

    func testHomeToolUsageChangesOnlyOnNextLaunch() throws {
        let suite = "HomeToolUsageTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let phone = HomeToolsLayoutPolicy.tools(isPad: false)
        let pad = HomeToolsLayoutPolicy.tools(isPad: true)
        let team = try XCTUnwrap(phone.first { $0.id == "random_team" })
        let dice = try XCTUnwrap(phone.first { $0.id == "dice" })
        let aa = try XCTUnwrap(phone.first { $0.id == "aa_calculator" })
        let first = HomeToolUsage(defaults: defaults)
        for tool in [team, team, dice, aa] {
            first.recordOpen(tool)
            XCTAssertEqual(first.ordered(phone), phone)
            XCTAssertEqual(first.ordered(pad), pad)
        }
        let second = HomeToolUsage(defaults: defaults)
        for tools in [phone, pad] {
            let used = [team, aa, dice]
            XCTAssertEqual(second.ordered(tools), used + tools.filter { !used.contains($0) })
        }
        second.recordOpen(dice)
        XCTAssertEqual(second.ordered(phone).first, team)
        XCTAssertEqual(HomeToolUsage(defaults: defaults).ordered(phone).first, dice)
    }

    func testHomeToolOpenIsRecordedOnlyAfterDestinationAppearsOnce() throws {
        let suite = "HomeToolUsageTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let usage = HomeToolUsage(defaults: defaults)
        let tool = try XCTUnwrap(HomeToolsLayoutPolicy.tools(isPad: false).first { $0.id == "random_team" })
        var recorder = ToolOpenRecorderState()
        XCTAssertEqual(usage.openCount(for: tool.id), 0)
        recorder.destinationAppeared(tool: tool, usage: usage)
        recorder.destinationAppeared(tool: tool, usage: usage)
        XCTAssertEqual(usage.openCount(for: tool.id), 1)
        XCTAssertEqual(usage.ordered(HomeToolsLayoutPolicy.tools(isPad: false)), HomeToolsLayoutPolicy.tools(isPad: false))
        XCTAssertEqual(HomeToolUsage(defaults: defaults).ordered(HomeToolsLayoutPolicy.tools(isPad: false)).first?.id, tool.id)
    }

    func testWideHomeToolGridUsesFourToTenColumns() {
        XCTAssertEqual(HomeToolsLayoutPolicy.wideColumnCount(forWidth: 348, toolCount: 10), 4)
        XCTAssertEqual(HomeToolsLayoutPolicy.wideColumnCount(forWidth: 476, toolCount: 10), 4)
        XCTAssertEqual(HomeToolsLayoutPolicy.wideColumnCount(forWidth: 647, toolCount: 10), 6)
        XCTAssertEqual(HomeToolsLayoutPolicy.wideColumnCount(forWidth: 900, toolCount: 10), 9)
        XCTAssertEqual(HomeToolsLayoutPolicy.wideColumnCount(forWidth: 1_200, toolCount: 10), 10)
        XCTAssertEqual(HomeToolsLayoutPolicy.wideColumnCount(forWidth: 2_000, toolCount: 20), 10)
        XCTAssertEqual(HomeToolsLayoutPolicy.wideColumnCount(forWidth: 900, toolCount: 3), 3)
    }

    func testExpandedWhistleCardsUseUpToEightHundredPointsOfContentWidth() {
        XCTAssertEqual(
            WhistleLayoutPolicy.expandedCardSize(
                in: CGSize(width: 1_366, height: 1_024)
            ),
            388
        )
        XCTAssertEqual(
            WhistleLayoutPolicy.expandedCardSize(
                in: CGSize(width: 768, height: 1_024)
            ),
            340
        )
        XCTAssertEqual(
            WhistleLayoutPolicy.expandedCardSize(
                in: CGSize(width: 1_366, height: 300)
            ),
            236
        )
    }

    func testVisibleCatalogMatchesReferenceOrder() {
        XCTAssertEqual(GameCatalog.scoreboardItems.map(\.gameType), [
            .badminton, .tennis, .pingpong, .pickleball, .shuttlecock, .squash, .softTennis, .padel,
            .football, .football5v5, .footballShootingTraining, .basketball, .threeBasketball, .douniu, .basketballTraining,
            .volleyball, .beachVolleyball, .airVolleyball, .archery, .boxing,
            .billiards, .eightBall, .nineBall, .snooker,
            .doudizhu, .guandan, .shengji, .uno,
            .foosball, .simpleScore, .multiScoreboard
        ])
        XCTAssertEqual(GameCatalog.scoreboardItems.count, 31)
    }

    func testBilliardsOrderInScoreTabAndQuickStart() {
        let expected: [jifen.GameType] = [.billiards, .eightBall, .nineBall, .snooker]
        for locale in ["zh-Hans", "zh-Hant", "en"] {
            let tab = GameCatalog.scoreTabItems(in: .billiards, localization: locale)
            let quickStart = GameCatalog.selectableScoreboardGameTypes(localization: locale)
            XCTAssertEqual(tab.map(\.gameType), expected)
            XCTAssertEqual(quickStart.filter(expected.contains), expected)
        }
    }

    func testCardGamesOrderFollowsDisplayLanguage() {
        let chinese: [jifen.GameType] = [.doudizhu, .guandan, .shengji, .uno]
        for locale in ["zh-Hans", "zh-Hant-TW"] {
            XCTAssertEqual(GameCatalog.scoreTabItems(in: .cardGames, localization: locale).map(\.gameType), chinese)
            let quickStart = GameCatalog.selectableScoreboardGameTypes(localization: locale)
            XCTAssertEqual(quickStart.filter(chinese.contains), chinese)
        }
        let international: [jifen.GameType] = [.uno, .doudizhu, .guandan, .shengji]
        for locale in ["en", "en-GB", "ja", "ko", "fr-CA"] {
            XCTAssertEqual(GameCatalog.scoreTabItems(in: .cardGames, localization: locale).map(\.gameType), international)
            let quickStart = GameCatalog.selectableScoreboardGameTypes(localization: locale)
            XCTAssertEqual(quickStart.filter(international.contains), international)
        }
    }

    func testScoreTabGroupsAndOrdersSportsByDisplayLanguage() {
        for localization in ["zh-Hans", "zh-Hant-TW"] {
            XCTAssertEqual(
                GameCatalog.scoreTabItems(in: .racketSports, localization: localization).map(\.gameType),
                [.pingpong, .badminton, .tennis, .pickleball, .squash, .softTennis, .padel]
            )
        }
        XCTAssertEqual(
            GameCatalog.scoreTabItems(in: .racketSports, localization: "en-GB").prefix(4).map(\.gameType),
            [.tennis, .pickleball, .badminton, .pingpong]
        )
        XCTAssertEqual(
            GameCatalog.scoreTabItems(in: .racketSports, localization: "ja").prefix(4).map(\.gameType),
            [.badminton, .tennis, .pingpong, .pickleball]
        )
        XCTAssertEqual(
            GameCatalog.scoreTabItems(in: .football, localization: "en").map(\.gameType),
            [.football, .football5v5, .footballShootingTraining]
        )
        XCTAssertEqual(
            GameCatalog.scoreTabItems(in: .basketball, localization: "en").map(\.gameType),
            [.basketball, .threeBasketball, .douniu, .basketballTraining]
        )
        XCTAssertEqual(
            GameCatalog.scoreTabItems(in: .volleyball, localization: "en").map(\.gameType),
            [.volleyball, .beachVolleyball, .airVolleyball]
        )
        XCTAssertEqual(
            GameCatalog.scoreTabItems(in: .otherSports, localization: "zh-Hans").map(\.gameType),
            [.archery, .boxing, .foosball, .shuttlecock]
        )
        XCTAssertEqual(
            GameCatalog.scoreTabItems(in: .otherSports, localization: "en").map(\.gameType),
            [.archery, .boxing, .foosball, .shuttlecock]
        )
        XCTAssertEqual(
            GameCatalog.scoreTabItems(in: .generalScoring, localization: "en").map(\.gameType),
            [.simpleScore, .multiScoreboard]
        )
        let allItems = ScoreboardTabSection.allCases.flatMap {
            GameCatalog.scoreTabItems(in: $0, localization: "zh-Hans").map(\.gameType)
        }
        XCTAssertEqual(allItems.count, Set(allItems).count)
        XCTAssertEqual(Set(allItems), Set(GameCatalog.scoreboardGameTypes))

        for localization in ["zh-Hans", "zh-Hant-TW"] {
            XCTAssertEqual(
                Array(GameCatalog.selectableScoreboardGameTypes(localization: localization).prefix(4)),
                [.pingpong, .badminton, .tennis, .pickleball]
            )
        }
        XCTAssertEqual(
            Array(GameCatalog.selectableScoreboardGameTypes(localization: "ja").prefix(4)),
            [.badminton, .tennis, .pingpong, .pickleball]
        )
        XCTAssertEqual(
            Array(GameCatalog.selectableScoreboardGameTypes(localization: "en-GB").prefix(4)),
            [.tennis, .pickleball, .badminton, .pingpong]
        )
        XCTAssertTrue(GameCatalog.selectableScoreboardGameTypes(localization: "en").contains(.shuttlecock))
        XCTAssertTrue(GameCatalog.selectableScoreboardGameTypes(localization: "en").contains(.airVolleyball))
    }

    func testExactScoreboardIdentifiersMatchAndroidReference() {
        let expected: Set<String> = [
            "football", "football_5v5", "football_shooting_training", "basketball", "basketball_training", "three_basketball",
            "volleyball", "air_volleyball", "beach_volleyball",
            "pingpong", "pingpong_doubles", "tennis", "tennis_doubles",
            "badminton", "badminton_doubles", "shuttlecock", "squash",
            "soft_tennis", "padel", "pickleball", "pickleball_doubles",
            "archery_dual", "boxing", "billiards", "eight_ball", "nine_ball",
            "snooker", "guandan", "shengji", "uno", "doudizhu", "foosball",
            "foosball_doubles", "simple_score", "multi_scoreboard", "douniu", "mahjong"
        ]

        XCTAssertEqual(ScoreCore.GameType.allCases.count, 37)
        XCTAssertEqual(Set(ScoreCore.GameType.allCases.map(\.rawValue)), expected)
    }

    func testBilliardsNewMatchUsesFreshUUIDAndClearsControllerLifecycle() throws {
        let resumedID = "legacy-billiards-record"
        XCTAssertEqual(BilliardsRecordIdentity.initial(resuming: resumedID), resumedID)

        let freshID = BilliardsRecordIdentity.initial(resuming: nil)
        let nextID = BilliardsRecordIdentity.next()
        XCTAssertNotNil(UUID(uuidString: freshID))
        XCTAssertNotNil(UUID(uuidString: nextID))
        XCTAssertNotEqual(freshID, nextID)

        let controller = BaseScoreboardController.billiards()
        controller.gameActions = ["old-action"]
        controller.gameRecordSaved = true
        let newStart = Date(timeIntervalSince1970: 123)
        controller.beginNewMatch(at: newStart)

        XCTAssertEqual(controller.gameStartTime, newStart)
        XCTAssertTrue(controller.gameActions.isEmpty)
        XCTAssertFalse(controller.gameRecordSaved)
    }

    func testSnookerResetRuntimeClearsUndoAndRecordProjection() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("snooker-reset-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let resumeRepository = ResumeSessionRepository(rootURL: root)
        let store = BilliardsSessionStore(
            gameType: ScoreCore.GameType.snooker,
            state: SnookerState.initial(striker: .right, maxFrames: 5),
            reducer: SnookerReducer(),
            participants: [
                .init(id: TeamID.team0.rawValue, name: "甲", role: "team"),
                .init(id: TeamID.team1.rawValue, name: "乙", role: "team")
            ],
            startedAt: Date(timeIntervalSince1970: 1),
            recordID: UUID().uuidString,
            resumeRepository: resumeRepository
        )

        let scored = expectation(description: "score accepted")
        store.send(.potBall(points: 1), completion: { _, next, _ in
            store.updateRecordContext(
                actionLog: ["1|snapshot|potball_points_1|0,1|0,0"],
                detailedActions: [
                    .init(type: .scoreChanged, team: .team2, scores: [0, 1], operationCode: "snooker_pot_1")
                ],
                actionCount: 1
            )
            XCTAssertEqual(next.rightScore, 1)
            scored.fulfill()
        })
        await fulfillment(of: [scored], timeout: 2)

        let scoreFlushed = expectation(description: "score and record projection persisted atomically")
        store.flush { scoreFlushed.fulfill() }
        await fulfillment(of: [scoreFlushed], timeout: 2)
        let restoredAfterScore = try await resumeRepository.loadResumeBundle(
            sessionId: store.sessionId,
            as: BilliardsSessionStore<SnookerReducer>.ResumeBundle.self
        )
        XCTAssertEqual(restoredAfterScore?.currentSession.state.rightScore, 1)
        let restoredRecordContext = restoredAfterScore.flatMap {
            ScoreSessionRecordContext.decode($0.auxiliaryPayload)
        }
        XCTAssertEqual(restoredRecordContext?.actionCount, 1)
        XCTAssertEqual(restoredRecordContext?.detailedActions.first?.operationCode, "snooker_pot_1")

        let reset = expectation(description: "runtime reset")
        store.resetRuntime(to: .initial(striker: .right, maxFrames: 5)) { next in
            XCTAssertEqual(next, .initial(striker: .right, maxFrames: 5))
            reset.fulfill()
        }
        await fulfillment(of: [reset], timeout: 2)

        XCTAssertEqual(store.recordContext, .init())
        XCTAssertTrue(store.undoStates.isEmpty)
        XCTAssertFalse(store.undo(), "Reset is a new runtime boundary and must not restore the old frame")
    }

    func testBilliardsImmediateSendThenUndoReservesQueuedAcceptedFrameExactlyOnce() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("billiards-send-undo-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let resumeRepository = ResumeSessionRepository(rootURL: root)
        let initial = SnookerState.initial(striker: .left, maxFrames: 3)
        let store = BilliardsSessionStore(
            gameType: ScoreCore.GameType.snooker,
            state: initial,
            reducer: SnookerReducer(),
            participants: [
                .init(id: TeamID.team0.rawValue, name: "甲", role: "team"),
                .init(id: TeamID.team1.rawValue, name: "乙", role: "team")
            ],
            startedAt: Date(timeIntervalSince1970: 1),
            recordID: UUID().uuidString,
            resumeRepository: resumeRepository
        )

        store.send(.potBall(points: 1), completion: { _, next, _ in
            store.updateRecordContext(
                actionLog: ["point"],
                detailedActions: [
                    .init(type: .scoreChanged, team: .team1, scores: [next.leftScore, next.rightScore], operationCode: "snooker_pot_1")
                ],
                actionCount: 1
            )
        })

        let undoFinished = expectation(description: "queued score is undone")
        XCTAssertTrue(store.undo { succeeded, restored in
            XCTAssertTrue(succeeded)
            XCTAssertEqual(restored, initial)
            undoFinished.fulfill()
        })
        XCTAssertFalse(store.undo(), "A second rapid Undo must not reserve the same queued frame")
        await fulfillment(of: [undoFinished], timeout: 2)

        let flushed = expectation(description: "undo persistence flushed")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 2)

        XCTAssertEqual(store.state, initial)
        XCTAssertTrue(store.undoStates.isEmpty)
        XCTAssertEqual(store.recordContext, .init())
        let restored = try await resumeRepository.loadResumeBundle(
            sessionId: store.sessionId,
            as: BilliardsSessionStore<SnookerReducer>.ResumeBundle.self
        )
        XCTAssertEqual(restored?.currentSession.state, initial)
        XCTAssertTrue(restored?.undoFrames.isEmpty == true)
        XCTAssertEqual(
            restored.flatMap { ScoreSessionRecordContext.decode($0.auxiliaryPayload) },
            .init()
        )
    }

    func testBilliardsFreshNilDerivedIntentDoesNotAdvertiseUndo() async {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("billiards-derived-nil-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let initial = SnookerState.initial(striker: .left, maxFrames: 3)
        let store = BilliardsSessionStore(
            gameType: ScoreCore.GameType.snooker,
            state: initial,
            reducer: SnookerReducer(),
            participants: [],
            startedAt: Date(timeIntervalSince1970: 1),
            recordID: UUID().uuidString,
            resumeRepository: ResumeSessionRepository(rootURL: root)
        )
        var completionCalled = false

        store.sendDerived(
            { _ -> SnookerIntent? in nil },
            completion: { _, _, _, _ in completionCalled = true }
        )

        XCTAssertFalse(store.undo(), "A nil derivation must not reserve a future undo frame")
        let flushed = expectation(description: "nil derivation queue flushed")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 2)
        XCTAssertFalse(completionCalled)
        XCTAssertEqual(store.state, initial)
        XCTAssertTrue(store.undoStates.isEmpty)
    }

    func testBilliardsBoundaryNilDerivedIntentDoesNotAdvertiseUndo() async {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("billiards-derived-boundary-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let initial = EightBallState.initial(targetPoints: 9)
        let store = BilliardsSessionStore(
            gameType: ScoreCore.GameType.eightBall,
            state: initial,
            reducer: EightBallReducer(),
            participants: [],
            startedAt: Date(timeIntervalSince1970: 1),
            recordID: UUID().uuidString,
            resumeRepository: ResumeSessionRepository(rootURL: root)
        )

        store.sendDerived { current in
            guard current.canAdjustRacks(side: .left, delta: -1) else { return nil }
            return .adminAdjust(
                left: current.leftPoints - 1,
                right: current.rightPoints
            )
        }

        XCTAssertFalse(store.undo(), "A lower-bound no-op must not create optimistic Undo capacity")
        let flushed = expectation(description: "boundary derivation queue flushed")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 2)
        XCTAssertEqual(store.state, initial)
        XCTAssertTrue(store.undoStates.isEmpty)
    }

    func testBilliardsRejectedDerivedIntentDoesNotAdvertiseUndo() async {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("billiards-derived-rejected-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let initial = EightBallState.initial(targetPoints: 9)
        let store = BilliardsSessionStore(
            gameType: ScoreCore.GameType.eightBall,
            state: initial,
            reducer: EightBallReducer(),
            participants: [],
            startedAt: Date(timeIntervalSince1970: 1),
            recordID: UUID().uuidString,
            resumeRepository: ResumeSessionRepository(rootURL: root)
        )

        store.sendDerived { _ in
            .adminAdjust(left: -1, right: 0)
        }

        XCTAssertFalse(store.undo(), "A reducer-rejected preview must not reserve Undo capacity")
        let flushed = expectation(description: "rejected derivation queue flushed")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 2)
        XCTAssertEqual(store.state, initial)
        XCTAssertTrue(store.undoStates.isEmpty)
    }

    func testSnookerRapidDerivedAbsoluteCorrectionsUseLatestQueuedState() async {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("snooker-derived-adjust-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = BilliardsSessionStore(
            gameType: ScoreCore.GameType.snooker,
            state: SnookerState.initial(striker: .left, maxFrames: 3),
            reducer: SnookerReducer(),
            participants: [],
            startedAt: Date(timeIntervalSince1970: 1),
            recordID: UUID().uuidString,
            resumeRepository: ResumeSessionRepository(rootURL: root)
        )

        for _ in 0..<2 {
            store.sendDerived(
                { current in
                    .adminCorrect(
                        left: current.leftScore + 1,
                        right: current.rightScore,
                        striker: current.striker
                    )
                },
                completion: { _, _, next, _ in
                    let nextCount = store.recordContext.actionCount + 1
                    store.updateRecordContext(
                        actionLog: store.recordContext.actionLog + ["edit-\(nextCount)"],
                        detailedActions: store.recordContext.detailedActions + [
                            .init(type: .stateChanged, scores: [next.leftScore, next.rightScore], operationCode: "snooker_edit")
                        ],
                        actionCount: nextCount
                    )
                }
            )
        }

        let flushed = expectation(description: "two derived corrections flushed")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 2)

        XCTAssertEqual(store.state.leftScore, 2)
        XCTAssertEqual(store.undoStates.map(\.leftScore), [0, 1])
        XCTAssertEqual(store.recordContext.actionCount, 2)
    }

    func testEightBallRapidDerivedAbsoluteCorrectionsUseLatestQueuedState() async {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("eight-ball-derived-adjust-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = BilliardsSessionStore(
            gameType: ScoreCore.GameType.eightBall,
            state: EightBallState.initial(targetPoints: 9),
            reducer: EightBallReducer(),
            participants: [],
            startedAt: Date(timeIntervalSince1970: 1),
            recordID: UUID().uuidString,
            resumeRepository: ResumeSessionRepository(rootURL: root)
        )

        for _ in 0..<2 {
            store.sendDerived { current in
                .adminAdjust(left: current.leftPoints + 1, right: current.rightPoints)
            }
        }

        let flushed = expectation(description: "two eight-ball corrections flushed")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 2)

        XCTAssertEqual(store.state.leftPoints, 2)
        XCTAssertEqual(store.undoStates.map(\.leftPoints), [0, 1])
    }

    func testNineBallWinRejectsStaleSmallGoldWithoutUndoOrRecord() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("nine-ball-stale-transfer-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = ResumeSessionRepository(rootURL: root)
        let initial = NineBallChaseState.initial(playerCount: 3, breakerPlayer: 0)
        let store = BilliardsSessionStore(
            gameType: ScoreCore.GameType.nineBall, state: initial,
            reducer: NineBallChaseReducer(), participants: [],
            startedAt: Date(timeIntervalSince1970: 1), recordID: UUID().uuidString,
            resumeRepository: repository
        )
        let reviewedContext = NineBallTransferContext(state: store.state)
        let intents: [NineBallChaseIntent] = [
            .chaseTransfer(player: 1, kind: .normalWin, payer: 0, continuePlayer: nil),
            // This would otherwise be accepted as a correction and charge the
            // previous breaker for a rack whose breaker has already changed.
            .chaseTransfer(player: 2, kind: .smallGold, payer: 0, continuePlayer: nil)
        ]
        var rejected = 0
        for intent in intents {
            store.sendDerived(
                { reserved in
                    let validated = reviewedContext.validatedIntent(intent, in: reserved)
                    if validated == nil { rejected += 1 }
                    return validated
                },
                completion: { _, _, next, _ in
                    store.updateRecordContext(
                        actionLog: store.recordContext.actionLog + ["accepted"],
                        detailedActions: store.recordContext.detailedActions + [
                            .init(type: .scoreChanged, scores: next.playerPoints)
                        ],
                        actionCount: store.recordContext.actionCount + 1
                    )
                }
            )
        }
        XCTAssertEqual(store.state.playerPoints, [-4, 4, 0, 0])
        XCTAssertEqual(store.state.roundNumber, 2)
        XCTAssertEqual(store.state.breakerPlayer, 2)
        XCTAssertEqual(rejected, 1)
        let flushed = expectation(description: "nine-ball stale transfer flushed")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 2)
        XCTAssertEqual(store.undoStates.count, 1)
        XCTAssertEqual(store.recordContext.actionCount, 1)
        XCTAssertEqual(store.recordContext.actionLog.count, 1)
        XCTAssertEqual(store.recordContext.detailedActions.count, 1)
        let restored = try await repository.loadResumeBundle(
            sessionId: store.sessionId,
            as: BilliardsSessionStore<NineBallChaseReducer>.ResumeBundle.self
        )
        XCTAssertEqual(restored?.timeline.count, 1)
        XCTAssertEqual(restored?.undoFrames.count, 1)
        XCTAssertEqual(restored.flatMap { ScoreSessionRecordContext.decode($0.auxiliaryPayload) }?.actionCount, 1)
    }

    func testNineBallRecordProjectionPreservesJoinedShotAndSkipsLinkedHistory() throws {
        let state = NineBallChaseState.initial(playerCount: 3, breakerPlayer: 0)
        let projector = NineBallRecordProjector(
            next: state, playerName: { "P\($0)" },
            penalty: NineBallPenaltyRecord(name: "Penalty", amount: 2, receiver: .next, blackNine: false),
            shot: nil, shotBalls: [2, 7, 9], joinedPayload: ["chaseShotBalls": [2, 7]]
        )
        let intent = NineBallChaseIntent.penaltyFoul(player: 1, amount: 2, receiver: .next, blackNine: false)
        let event = NineBallChaseEvent.shotTransferred(
            player: 1, kind: .foul, deltas: [0, -2, 2, 0], payer: 1, continuePlayer: 2,
            roundBefore: 1, breakerBefore: 0, nextBreaker: 0, endsRound: false, penaltyName: nil
        )
        let local = projector.project(event, intent: intent, writesLocalHistory: true, showOpeningBreakerDialog: false)
        let action = try XCTUnwrap(local.action)
        XCTAssertEqual(action.operationCode, "nine_ball_penalty_foul")
        XCTAssertEqual(action.nineBallShotBalls, [2, 7])
        XCTAssertEqual(action.scoreChange, -2)
        XCTAssertEqual(action.nineBallPayload["chasePlayerDeltas"] as? [Int], [0, -2, 2, 0])
        XCTAssertEqual(action.nineBallPayload["penaltyReceiver"] as? String, "next")
        XCTAssertEqual(action.nineBallPayload["chasePenaltyName"] as? String, "Penalty")
        let joined = try XCTUnwrap(action.nineBallPayload["chaseJoinedPot"] as? [String: Any])
        XCTAssertEqual(joined["chaseShotBalls"] as? [Int], [2, 7])
        XCTAssertTrue(try XCTUnwrap(local.toast).contains("Penalty"))

        let linked = projector.project(event, intent: intent, writesLocalHistory: false, showOpeningBreakerDialog: false)
        XCTAssertNil(linked.action)
        XCTAssertEqual(linked.toast, local.toast)
    }

    func testNineBallShotProjectionOmitsMissingContinuationAndPreservesSeatZero() throws {
        let projector = NineBallRecordProjector(
            next: .initial(playerCount: 3, breakerPlayer: 0), playerName: { "P\($0)" },
            penalty: nil, shot: nil, shotBalls: [2], joinedPayload: nil
        )
        for seat: Int? in [nil, 0, 2] {
            let output = projector.project(
                .shotApplied(player: 0, kind: .pot, balls: [2], continuePlayer: seat,
                             roundBefore: 1, breakerBefore: 0, nextBreaker: 0, endsRound: false),
                intent: .shotTransfer(player: 0, kind: .pot, payer: nil, continuePlayer: seat, shotBalls: [2],
                                      joinPrevious: false, penaltyAmount: nil, penaltyReceiver: nil, penaltyName: nil,
                                      blackNine: false, overrideShotWin: false, roundNumber: 1, breakerPlayer: 0),
                writesLocalHistory: true, showOpeningBreakerDialog: false
            )
            let payload = try XCTUnwrap(output.action).nineBallPayload
            XCTAssertEqual(payload["chaseShotBalls"] as? [Int], [2])
            XCTAssertEqual(payload.keys.contains("chaseContinuePlayer"), seat != nil)
            XCTAssertEqual(payload["chaseContinuePlayer"] as? Int, seat)
        }
    }

    func testNineBallRecordProjectionKeepsTransferAliasesAndDoubledFlag() throws {
        let state = NineBallChaseState.initial(playerCount: 3, breakerPlayer: 0)
        let projector = NineBallRecordProjector(
            next: state, playerName: { "P\($0)" }, penalty: nil, shot: nil, shotBalls: nil, joinedPayload: nil
        )
        let output = projector.project(
            .chaseTransferred(player: 1, kind: .normalWin, deltas: [-8, 8, 0, 0], payer: 0, continuePlayer: nil,
                              roundBefore: 1, breakerBefore: 0, nextBreaker: 1, handoffDoubled: true),
            intent: .chaseTransfer(player: 1, kind: .normalWin, payer: 0, continuePlayer: nil),
            writesLocalHistory: true, showOpeningBreakerDialog: false
        )
        let action = try XCTUnwrap(output.action)
        let payload = action.nineBallPayload
        XCTAssertEqual(payload["payer"] as? Int, 0)
        XCTAssertEqual(payload["chasePayerPlayer"] as? Int, 0)
        XCTAssertEqual(payload["chaseHandoffDoubled"] as? Bool, true)
        XCTAssertEqual(payload["deltas"] as? [Int], [-8, 8, 0, 0])
        XCTAssertEqual(payload["chasePlayerDeltas"] as? [Int], [-8, 8, 0, 0])
        XCTAssertEqual(action.scoreChange, 8)
        XCTAssertEqual(action.roundNumber, 1)
    }

    func testNineBallHandoffConfirmationCannotQueueTwiceOrConsumeAReopenedDialog() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("nine-ball-confirmation-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = ResumeSessionRepository(rootURL: root)
        let initial = NineBallChaseState.initial(playerCount: 3, breakerPlayer: 0)
        let store = BilliardsSessionStore(
            gameType: ScoreCore.GameType.nineBall, state: initial,
            reducer: NineBallChaseReducer(), participants: [],
            startedAt: Date(timeIntervalSince1970: 1), recordID: UUID().uuidString,
            resumeRepository: repository
        )
        let reviewed = NineBallPendingTransfer(
            player: 1, kind: .handoff, context: NineBallTransferContext(state: initial),
            continuePlayer: 2
        )
        var pending: NineBallPendingTransfer? = reviewed
        var rejected = 0
        for _ in 0..<2 {
            guard let intent = reviewed.consume(from: &pending) else { rejected += 1; continue }
            store.sendDerived(
                { reviewed.context.validatedIntent(intent, in: $0) },
                completion: { _, _, _, _ in
                    store.updateRecordContext(
                        actionLog: store.recordContext.actionLog + ["handoff"],
                        detailedActions: store.recordContext.detailedActions,
                        actionCount: store.recordContext.actionCount + 1
                    )
                }
            )
        }
        XCTAssertEqual(rejected, 1)
        XCTAssertNil(pending)
        let flushed = expectation(description: "one handoff confirmation flushed")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 2)
        XCTAssertEqual(store.state.playerPoints, initial.playerPoints)
        XCTAssertEqual(store.state.playerCounts[1][6], 1)
        XCTAssertEqual(store.state.currentShooter, 2)
        XCTAssertEqual(store.state.roundNumber, initial.roundNumber)
        XCTAssertEqual(store.undoStates.count, 1)
        XCTAssertEqual(store.recordContext.actionCount, 1)
        let saved = try await repository.loadResumeBundle(
            sessionId: store.sessionId,
            as: BilliardsSessionStore<NineBallChaseReducer>.ResumeBundle.self
        )
        XCTAssertEqual(saved?.timeline.count, 1)
        XCTAssertEqual(saved?.undoFrames.count, 1)

        // A late callback from the closed dialog must not consume a fresh one,
        // even when its player, choices and rack context are identical.
        let reopened = NineBallPendingTransfer(
            player: 1, kind: .handoff, context: reviewed.context, continuePlayer: 2
        )
        pending = reopened
        XCTAssertNil(reviewed.consume(from: &pending))
        XCTAssertEqual(pending, reopened)
        XCTAssertNotNil(reopened.consume(from: &pending))
        XCTAssertNil(pending)
    }

    func testNineBallConfirmationExpiresWhenHandoffChangesInSameRack() {
        let initial = NineBallChaseState.initial(config: .init(handoffDoubleEnabled: true), playerCount: 3)
        let reducer = NineBallChaseReducer()
        let active = reducer.reduce(state: initial, intent: .chaseTransfer(
            player: 0, kind: .handoff, payer: nil, continuePlayer: 1), at: 1).state
        let context = NineBallTransferContext(state: active)
        let win = NineBallChaseIntent.chaseTransfer(player: 1, kind: .normalWin, payer: 2, continuePlayer: nil)
        XCTAssertNotNil(context.validatedIntent(win, in: active))
        XCTAssertNil(NineBallTransferContext(state: initial).validatedIntent(win, in: active))
        for change in [
            NineBallChaseIntent.chaseTransfer(player: 1, kind: .foul, payer: nil, continuePlayer: nil),
            .chaseTransfer(player: 1, kind: .handoff, payer: nil, continuePlayer: 2)
        ] {
            let step = reducer.reduce(state: active, intent: change, at: 2)
            XCTAssertTrue(step.accepted)
            XCTAssertEqual(step.state.roundNumber, active.roundNumber)
            XCTAssertNil(context.validatedIntent(win, in: step.state))
        }
    }

    func testNineBallSameRackFoulAndHandoffCanQueueFromOneReviewedContext() async {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("nine-ball-same-rack-transfer-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let initial = NineBallChaseState.initial(playerCount: 3, breakerPlayer: 0)
        let store = BilliardsSessionStore(
            gameType: ScoreCore.GameType.nineBall, state: initial,
            reducer: NineBallChaseReducer(), participants: [],
            startedAt: Date(timeIntervalSince1970: 1), recordID: UUID().uuidString,
            resumeRepository: ResumeSessionRepository(rootURL: root)
        )
        let reviewedContext = NineBallTransferContext(state: store.state)
        let intents: [NineBallChaseIntent] = [
            .chaseTransfer(player: 1, kind: .foul, payer: nil, continuePlayer: nil),
            .chaseTransfer(player: 2, kind: .handoff, payer: nil, continuePlayer: 0)
        ]
        var acceptedKinds: [NineBallChaseKind] = []
        for intent in intents {
            store.sendDerived(
                { reviewedContext.validatedIntent(intent, in: $0) },
                completion: { _, _, next, events in
                    for event in events {
                        if case .chaseTransferred(_, let kind, _, _, _, _, _, _, _) = event { acceptedKinds.append(kind) }
                    }
                    store.updateRecordContext(
                        actionLog: store.recordContext.actionLog + ["accepted"],
                        detailedActions: store.recordContext.detailedActions + [
                            .init(type: .stateChanged, scores: next.playerPoints)
                        ],
                        actionCount: store.recordContext.actionCount + 1
                    )
                }
            )
        }
        let flushed = expectation(description: "nine-ball same-rack transfers flushed")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 2)

        XCTAssertEqual(acceptedKinds, [.foul, .handoff])
        XCTAssertEqual(store.state.playerPoints, [0, -1, 1, 0])
        XCTAssertEqual(store.state.currentShooter, 0)
        XCTAssertEqual(store.state.roundNumber, initial.roundNumber)
        XCTAssertEqual(store.state.breakerPlayer, initial.breakerPlayer)
        XCTAssertEqual(store.undoStates.count, 2)
        XCTAssertEqual(store.recordContext.actionCount, 2)
        XCTAssertEqual(store.recordContext.detailedActions.count, 2)
    }

    func testSnookerQueuedPointThenSettleUsesOneAuthoritativeTerminalTransitionAndSnapshot() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("snooker-point-settle-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = BilliardsSessionStore(
            gameType: ScoreCore.GameType.snooker,
            state: SnookerState.initial(striker: .left, maxFrames: 1),
            reducer: SnookerReducer(),
            participants: [],
            startedAt: Date(timeIntervalSince1970: 1),
            recordID: UUID().uuidString,
            resumeRepository: ResumeSessionRepository(rootURL: root)
        )
        var terminalPresentationState: SnookerState?
        var finalizedBundle: BilliardsSessionStore<SnookerReducer>.ResumeBundle?

        store.send(.potBallAsSide(side: .left, points: 1), completion: { _, next, _ in
            store.updateRecordContext(
                actionLog: ["point"],
                detailedActions: [
                    .init(type: .scoreChanged, team: .team1, scores: [next.leftScore, next.rightScore], operationCode: "snooker_pot_1")
                ],
                actionCount: 1
            )
        })

        let finalized = expectation(description: "settlement state and record context finalized")
        store.send(
            .settleFrame(winner: .left),
            completion: { previous, next, _ in
                terminalPresentationState = previous
                store.updateRecordContext(
                    actionLog: store.recordContext.actionLog + ["settle"],
                    detailedActions: store.recordContext.detailedActions + [
                        .init(
                            type: .setFinished,
                            team: .team1,
                            scores: [previous.leftScore, previous.rightScore],
                            setScores: [next.leftFrames, next.rightFrames],
                            operationCode: "snooker_settle_frame"
                        )
                    ],
                    actionCount: 2
                )
            },
            afterFinalized: { _, next, _ in
                XCTAssertTrue(next.finished)
                finalizedBundle = store.encodedResumeBundle.flatMap {
                    try? JSONDecoder().decode(
                        BilliardsSessionStore<SnookerReducer>.ResumeBundle.self,
                        from: $0
                    )
                }
                finalized.fulfill()
            }
        )
        await fulfillment(of: [finalized], timeout: 2)

        XCTAssertEqual(terminalPresentationState?.leftScore, 1)
        XCTAssertEqual(terminalPresentationState?.leftFrames, 0)
        XCTAssertEqual(finalizedBundle?.currentSession.state.leftScore, 1)
        XCTAssertEqual(finalizedBundle?.currentSession.state.leftFrames, 1)
        XCTAssertTrue(finalizedBundle?.currentSession.state.finished == true)
        let context = finalizedBundle.flatMap {
            ScoreSessionRecordContext.decode($0.auxiliaryPayload)
        }
        XCTAssertEqual(context?.actionLog, ["point", "settle"])
        XCTAssertEqual(context?.actionCount, 2)
        XCTAssertEqual(context?.detailedActions.last?.operationCode, "snooker_settle_frame")
    }

    func testSnookerCommittedFinishUndoAndRefinishRefreshesCommitLifecycle() async {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("snooker-refinish-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = BilliardsSessionStore(
            gameType: ScoreCore.GameType.snooker,
            state: SnookerState.initial(striker: .left, maxFrames: 1),
            reducer: SnookerReducer(),
            participants: [],
            startedAt: Date(timeIntervalSince1970: 1),
            recordID: UUID().uuidString,
            resumeRepository: ResumeSessionRepository(rootURL: root)
        )

        let firstFinish = expectation(description: "first formal finish committed")
        store.send(
            .finishMatch,
            completion: { _, _, _ in
                store.updateRecordContext(
                    actionLog: ["finish-1"],
                    detailedActions: [.init(type: .matchFinished, operationCode: "finish")],
                    actionCount: 1
                )
            },
            afterFinalized: { _, _, _ in
                store.markFinishedRecordCommitted()
                firstFinish.fulfill()
            }
        )
        await fulfillment(of: [firstFinish], timeout: 2)
        XCTAssertTrue(store.hasCommittedFinishedRecord)

        let undone = expectation(description: "terminal hold undo restored live match")
        XCTAssertTrue(store.undo { succeeded, restored in
            XCTAssertTrue(succeeded)
            XCTAssertFalse(restored.finished)
            undone.fulfill()
        })
        await fulfillment(of: [undone], timeout: 2)
        XCTAssertFalse(store.hasCommittedFinishedRecord)
        XCTAssertTrue(store.shouldReplaceCommittedFinishedRecord)
        let reopenedResumeID = store.recordContext.reopenedResumeID
        XCTAssertNotNil(reopenedResumeID)
        XCTAssertEqual(store.recordContext, .init(reopenedResumeID: reopenedResumeID))

        var requestedReplacement = false
        let secondFinish = expectation(description: "replacement finish committed")
        store.send(
            .finishMatch,
            completion: { _, _, _ in
                store.updateRecordContext(
                    actionLog: ["finish-2"],
                    detailedActions: [.init(type: .matchFinished, operationCode: "finish")],
                    actionCount: 1
                )
            },
            afterFinalized: { _, _, _ in
                requestedReplacement = store.shouldReplaceCommittedFinishedRecord
                store.markFinishedRecordCommitted()
                secondFinish.fulfill()
            }
        )
        await fulfillment(of: [secondFinish], timeout: 2)

        XCTAssertTrue(requestedReplacement)
        XCTAssertTrue(store.hasCommittedFinishedRecord)
        XCTAssertFalse(store.shouldReplaceCommittedFinishedRecord)
        XCTAssertEqual(store.recordContext.actionLog, ["finish-2"])
    }

    func testStaleFinishedCleanupCannotDeleteSnookerLiveResumeSavedAfterTerminalUndo() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("snooker-cleanup-generation-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let resumeRepository = ResumeSessionRepository(rootURL: root)
        let store = BilliardsSessionStore(
            gameType: ScoreCore.GameType.snooker,
            state: SnookerState.initial(striker: .left, maxFrames: 1),
            reducer: SnookerReducer(),
            participants: [],
            startedAt: Date(timeIntervalSince1970: 1),
            recordID: UUID().uuidString,
            resumeRepository: resumeRepository
        )

        store.send(.potBallAsSide(side: .left, points: 1), completion: { _, next, _ in
            store.updateRecordContext(
                actionLog: ["point"],
                detailedActions: [
                    .init(type: .scoreChanged, team: .team1, scores: [next.leftScore, next.rightScore], operationCode: "snooker_pot_1")
                ],
                actionCount: 1
            )
        })
        let pointFlushed = expectation(description: "pre-finish live snapshot persisted")
        store.flush { pointFlushed.fulfill() }
        await fulfillment(of: [pointFlushed], timeout: 2)

        let finished = expectation(description: "terminal state finalized")
        store.send(
            .finishMatch,
            completion: { _, _, _ in
                store.updateRecordContext(
                    actionLog: ["point", "finish"],
                    detailedActions: store.recordContext.detailedActions + [
                        .init(type: .matchFinished, operationCode: "finish")
                    ],
                    actionCount: 2
                )
            },
            afterFinalized: { _, _, _ in
                store.markFinishedRecordCommitted()
                finished.fulfill()
            }
        )
        await fulfillment(of: [finished], timeout: 2)
        // This coordinator holds the exact pre-undo resume generation, just as
        // the asynchronous formal-record cleanup task does in production.
        let staleFinishedCoordinator = store.finishedCommitCoordinator

        let undone = expectation(description: "terminal undo persisted a new live generation")
        XCTAssertTrue(store.undo { succeeded, restored in
            XCTAssertTrue(succeeded)
            XCTAssertFalse(restored.finished)
            undone.fulfill()
        })
        await fulfillment(of: [undone], timeout: 2)
        let undoFlushed = expectation(description: "new live generation flushed")
        store.flush { undoFlushed.fulfill() }
        await fulfillment(of: [undoFlushed], timeout: 2)

        let cleanupResult = await staleFinishedCoordinator.cleanupResume(
            after: FinishedSessionRecordCommit(
                sessionId: store.sessionId,
                recordWritten: true
            )
        )
        XCTAssertNil(cleanupResult.cleanupError)
        let restored = try await resumeRepository.loadResumeBundle(
            sessionId: store.sessionId,
            as: BilliardsSessionStore<SnookerReducer>.ResumeBundle.self
        )
        XCTAssertEqual(restored?.currentSession.status, .live)
        XCTAssertEqual(restored?.currentSession.state.leftScore, 1)
        XCTAssertFalse(restored?.currentSession.state.finished ?? true)
        XCTAssertEqual(
            ScoreSessionRecordContext.decode(restored?.auxiliaryPayload)?.actionLog,
            ["point"]
        )
        let liveEntries = try await resumeRepository.liveEntries()
        XCTAssertTrue(liveEntries.contains {
            $0.sessionId == store.sessionId
        })
    }

    func testSnookerRecordHelpersUseNormalizedCodeAndFoulerIdentity() {
        XCTAssertEqual(
            snookerNormalizedRecordCode("1|snapshot|potBall(points: 7)|7,0|"),
            "potball(points: 7)"
        )
        XCTAssertEqual(snookerFoulRecordTeam(fouler: .left), .team1)
        XCTAssertEqual(snookerFoulRecordTeam(fouler: .right), .team2)
    }

    func testScoreboardRecordIdentityPreservesResumeIDAndUsesFreshUUIDSuffixes() {
        let resumedID = "legacy-record"
        XCTAssertEqual(
            ScoreboardRecordIdentity.initial(prefix: "boxing", resuming: resumedID),
            resumedID
        )

        let prefixes = [
            "simple_score", "multi_scoreboard", "archery_dual", "boxing", "football",
            "guandan", "doudizhu", "shengji", "go", "xiangqi", "chess", "checkers"
        ]
        let ids = prefixes.map { ScoreboardRecordIdentity.next(prefix: $0) }
        XCTAssertEqual(Set(ids).count, ids.count)
        for (prefix, id) in zip(prefixes, ids) {
            XCTAssertTrue(id.hasPrefix("\(prefix)_"))
            XCTAssertNotNil(UUID(uuidString: String(id.dropFirst(prefix.count + 1))))
        }
    }

    func testManualResumeStatesRoundTripWithoutLosingUndoState() throws {
        let lineState = LineScoreState(
            leftName: "红方",
            rightName: "蓝方",
            rules: .freeCounter,
            leftScore: -3,
            rightScore: 8,
            sidesSwapped: true
        )
        let lineResume = LineScoreResumeState(
            state: lineState,
            undoHistory: [.init(state: lineState, restoresNames: true)],
            intentTimeline: ["line-action"]
        )
        XCTAssertEqual(
            try JSONDecoder().decode(
                LineScoreResumeState.self,
                from: JSONEncoder().encode(lineResume)
            ).state,
            lineState
        )

        let multiResume = MultiScoreResumeState(
            players: [
                .init(id: 0, name: "甲", score: 12),
                .init(id: 1, name: "乙", score: -2),
                .init(id: 2, name: "丙", score: 7)
            ],
            undoHistory: [[11, -2, 7]],
            intentTimeline: ["multi-action"],
            unoRoundCount: 2,
            targetScore: 500,
            customAdjustEnabled: true,
            useLandscapeLayout: false
        )
        XCTAssertEqual(
            try JSONDecoder().decode(
                MultiScoreResumeState.self,
                from: JSONEncoder().encode(multiResume)
            ),
            multiResume
        )

        var withNameUndo = multiResume
        withNameUndo.undoEntries = [
            .init(scores: [11, -2, 7], names: ["原名", "乙", "丙"], actionIndex: 0, unoRoundCount: 2)
        ]
        XCTAssertEqual(
            try JSONDecoder().decode(
                MultiScoreResumeState.self,
                from: JSONEncoder().encode(withNameUndo)
            ).undoEntries,
            withNameUndo.undoEntries
        )

        let boxingState = BoxingMatchState(
            leftName: "拳手 A",
            rightName: "拳手 B",
            maxRounds: 3,
            leftTotal: 10,
            rightTotal: 9,
            leftRoundsWon: 1,
            currentRound: 2
        )
        let boxingResume = BoxingResumeState(
            state: boxingState,
            undoHistory: [.init(state: boxingState, restoresNames: false)],
            intentTimeline: ["boxing-action"]
        )
        XCTAssertEqual(
            try JSONDecoder().decode(
                BoxingResumeState.self,
                from: JSONEncoder().encode(boxingResume)
            ),
            boxingResume
        )

        let archeryState = ArcheryMatchState(
            leftName: "射手 A",
            rightName: "射手 B",
            leftArrowSum: 19,
            rightArrowSum: 18,
            leftSetPoints: 2,
            currentSet: 2,
            arrowsLeftThisSet: 2,
            arrowsRightThisSet: 2
        )
        let archeryResume = ArcheryResumeState(
            state: archeryState,
            undoHistory: [archeryState],
            intentTimeline: ["archery-action"],
            detailedActions: [
                DetailedScoreAction(
                    type: .scoreChanged,
                    epochMilliseconds: 123,
                    team: .team1,
                    scores: [19, 18],
                    setScores: [2, 0],
                    setNumber: 2,
                    scoreChange: 10,
                    operationCode: "archery_arrow"
                )
            ]
        )
        XCTAssertEqual(
            try JSONDecoder().decode(
                ArcheryResumeState.self,
                from: JSONEncoder().encode(archeryResume)
            ),
            archeryResume
        )
    }

    func testLegacyPhysicallySwappedResumeStatesMigrateToStableTeamIdentity() throws {
        func removingSchemaVersion<T: Encodable>(_ value: T) throws -> Data {
            var object = try XCTUnwrap(
                JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any]
            )
            object.removeValue(forKey: "schemaVersion")
            return try JSONSerialization.data(withJSONObject: object)
        }

        let legacyLineState = LineScoreState(
            leftName: "客队",
            rightName: "主队",
            leftScore: 1,
            rightScore: 3,
            sidesSwapped: true
        )
        let lineResume = try JSONDecoder().decode(
            LineScoreResumeState.self,
            from: removingSchemaVersion(LineScoreResumeState(
                state: legacyLineState,
                undoHistory: [.init(state: legacyLineState, restoresNames: true)],
                intentTimeline: ["exchange"]
            ))
        )
        XCTAssertEqual(lineResume.schemaVersion, 1)
        let lineViewModel = LineScoreViewModel(
            controller: BaseScoreboardController.simpleScore(),
            rules: .nonNegative
        )
        lineViewModel.restoreSession(lineResume)
        XCTAssertEqual(lineViewModel.leftTeam.name, "主队")
        XCTAssertEqual(lineViewModel.rightTeam.name, "客队")
        XCTAssertEqual(lineViewModel.leftTeam.score, 3)
        XCTAssertEqual(lineViewModel.rightTeam.score, 1)
        XCTAssertTrue(lineViewModel.sidesSwapped)

        let legacyBoxingState = BoxingMatchState(
            leftName: "蓝拳手",
            rightName: "红拳手",
            maxRounds: 5,
            leftTotal: 18,
            rightTotal: 20,
            leftRoundsWon: 1,
            rightRoundsWon: 2,
            currentRound: 3,
            sidesSwapped: true
        )
        let boxingResume = try JSONDecoder().decode(
            BoxingResumeState.self,
            from: removingSchemaVersion(BoxingResumeState(
                state: legacyBoxingState,
                undoHistory: [.init(state: legacyBoxingState, restoresNames: true)],
                intentTimeline: ["exchange"]
            ))
        )
        XCTAssertEqual(boxingResume.schemaVersion, 1)
        let boxingViewModel = BoxingViewModel(controller: BaseScoreboardController.boxing())
        boxingViewModel.restoreSession(boxingResume)
        XCTAssertEqual(boxingViewModel.leftTeam.name, "红拳手")
        XCTAssertEqual(boxingViewModel.rightTeam.name, "蓝拳手")
        XCTAssertEqual(boxingViewModel.leftTeam.score, 20)
        XCTAssertEqual(boxingViewModel.rightTeam.score, 18)
        XCTAssertEqual(boxingViewModel.leftTeam.sets, 2)
        XCTAssertEqual(boxingViewModel.rightTeam.sets, 1)
        XCTAssertTrue(boxingViewModel.sidesSwapped)

        let legacyArcheryState = ArcheryMatchState(
            leftName: "蓝射手",
            rightName: "红射手",
            leftArrowSum: 18,
            rightArrowSum: 19,
            leftSetPoints: 0,
            rightSetPoints: 2,
            currentShooterIsLeft: false,
            openingShooterIsLeft: false,
            sidesSwapped: true
        )
        let archeryResume = try JSONDecoder().decode(
            ArcheryResumeState.self,
            from: removingSchemaVersion(ArcheryResumeState(
                state: legacyArcheryState,
                undoHistory: [legacyArcheryState],
                intentTimeline: ["exchange"]
            ))
        )
        XCTAssertEqual(archeryResume.schemaVersion, 1)
        let archeryViewModel = ArcheryViewModel()
        archeryViewModel.restoreSession(archeryResume)
        XCTAssertEqual(archeryViewModel.match.leftName, "红射手")
        XCTAssertEqual(archeryViewModel.match.rightName, "蓝射手")
        XCTAssertEqual(archeryViewModel.match.leftArrowSum, 19)
        XCTAssertEqual(archeryViewModel.match.rightArrowSum, 18)
        XCTAssertEqual(archeryViewModel.match.leftSetPoints, 2)
        XCTAssertEqual(archeryViewModel.match.rightSetPoints, 0)
        XCTAssertTrue(archeryViewModel.match.currentShooterIsLeft)
        XCTAssertTrue(archeryViewModel.match.openingShooterIsLeft)
        XCTAssertTrue(archeryViewModel.match.sidesSwapped)
    }

    func testBoxingRestoredSessionKeepsUndoAndNewMatchClearsIt() {
        let controller = BaseScoreboardController.boxing()
        let viewModel = BoxingViewModel(controller: controller)
        let beforeRound = BoxingMatchState(leftName: "A", rightName: "B", maxRounds: 3)
        let afterRound = BoxingMatchState(
            leftName: "A",
            rightName: "B",
            maxRounds: 3,
            leftTotal: 10,
            rightTotal: 9,
            leftRoundsWon: 1,
            currentRound: 2
        )
        viewModel.restoreSession(BoxingResumeState(
            state: afterRound,
            undoHistory: [.init(state: beforeRound, restoresNames: false)],
            intentTimeline: ["round"]
        ))

        XCTAssertTrue(viewModel.undo())
        XCTAssertEqual(viewModel.leftTeam.score, 0)
        XCTAssertEqual(viewModel.currentRound, 1)

        viewModel.addRoundScore(leftPoints: 10, rightPoints: 9)
        viewModel.startNewMatch()
        XCTAssertEqual(viewModel.leftTeam.score, 0)
        XCTAssertEqual(viewModel.rightTeam.score, 0)
        XCTAssertFalse(viewModel.undo())
    }

    func testFootballCloudFromAndroidAndHarmony() throws {
        for platform in ["android", "harmonyos"] {
            for project in ["football", "football_5v5"] {
                let raw = """
                {"id":"match","team1Name":"A","team2Name":"B","team1FinalScore":1,"team2FinalScore":0,
                 "actions":[
                  {"actionType":"SCORE_ADD","team":"TEAM1","timestamp":1,"team1Score":1,"team2Score":0,
                   "footballPeriod":1,"footballElapsedSeconds":70,
                   "footballEvent":{"kind":"GOAL","player":{"id":"1","name":"Lin","number":"07"},"assist":{"id":"2","name":"Li","number":"9"}}},
                  {"actionType":"FOOTBALL_CARD","team":"TEAM2","timestamp":2,"team1Score":1,"team2Score":0,
                   "footballPeriod":2,"footballElapsedSeconds":40,"footballEvent":{"kind":"RED","player":{"id":"3","name":"Chen","number":"2"}}}]}
                """
                let payload = try JSONDecoder().decode([String: PersonalJSON].self, from: Data(raw.utf8))
                let envelope = PersonalRecordEnvelope(libraryId: "library", recordKey: "match", kind: "score", project: project,
                    playedAt: 1700000000000, participantMode: "team", participants: [], summary: [:],
                    origin: .init(platform: platform, nativeSchemaVersion: 1), nativePayload: payload, assetIds: [])
                let record = try XCTUnwrap(PersonalCloudRecordDecoder.scoreboard(envelope))
                let report = FootballReport(try XCTUnwrap(record.detailedActions), five: project == "football_5v5", half: 1200)
                XCTAssertEqual(report.rows.first?.player.label, "#07 Lin")
                XCTAssertEqual(report.rows.first(where: { $0.player.id == "2" })?.assists, 1)
                XCTAssertEqual(report.red, [0, 1])
                XCTAssertEqual(report.events.last?.footballPeriod, 2)
                let image = try XCTUnwrap(RecordShareExporter.makeCardImage(record: record, scale: 1))
                if platform == "android" {
                    let shot = XCTAttachment(image: image)
                    shot.name = "share-" + project
                    shot.lifetime = .keepAlways
                    add(shot)
                }
                var summary = record
                summary.detailedActions = []
                let baseline = try XCTUnwrap(RecordShareExporter.makeCardImage(record: summary, scale: 1))
                XCTAssertGreaterThan(image.size.height, baseline.size.height)
                XCTAssertEqual(image.size.width, baseline.size.width)
            }
        }
    }

    func testFootballEventSnapshotsUndoAndSuspension() throws {
        for game in [ScoreCore.GameType.football, .football5v5] {
            let controller = BaseScoreboardController.football(gameType: game == .football ? .football : .football5v5)
            let vm = FootballViewModel(controller: controller, gameType: game)
            let p = FootballPlayer(id: "p", name: "Lin|林", number: "07")
            let q = FootballPlayer(id: "q", name: "Li", number: "5")
            func send(_ left: Bool, _ play: FootballEvent) {
                let request = FootballViewModel.Entry(left: left, kind: play.kind, period: 1, elapsed: 30,
                                                      subsecond: 100, players: [[p, q], [q]], registered: [true, true],
                                                      revision: vm.persistenceRevision)
                vm.submit(request, event: play)
            }
            send(true, .init(kind: .goal, player: p, assist: q))
            XCTAssertEqual(vm.footballReport.rows.first?.player, p)
            XCTAssertEqual(vm.footballReport.rows.last?.assists, 1)
            send(true, .init(kind: .yellow, player: p))
            send(true, .init(kind: .yellow, player: p))
            XCTAssertEqual(vm.footballReport.events.last?.footballEvent?.kind, .second)
            XCTAssertEqual(vm.footballReport.red, [1, 0])
            XCTAssertEqual(vm.footballReport.until[0], game == .football ? [] : [150100])
            send(true, .init(kind: .goal, player: p))
            XCTAssertEqual(vm.leftTeam.score, 1)
            send(false, .init(kind: .own, player: q))
            XCTAssertEqual(vm.footballReport.rows.first(where: { $0.player.id == "q" })?.own, 1)
            XCTAssertEqual(vm.footballReport.until[0], [])
            XCTAssertTrue(vm.undo())
            XCTAssertEqual(vm.footballReport.until[0], game == .football ? [] : [150100])
            XCTAssertTrue(vm.undo())
            XCTAssertEqual(vm.footballReport.red, [0, 0])
            XCTAssertEqual(vm.footballReport.yellow, [1, 0])
        }
    }

    func testFootballCorrectionPreservesGoalTimeScoreAndUndo() throws {
        for sport in [ScoreCore.GameType.football, .football5v5] {
            let controller = BaseScoreboardController.football(gameType: sport)
            let vm = FootballViewModel(controller: controller, gameType: sport)
            let player = FootballPlayer(id: "7", name: "Lin", number: "7")
            vm.addScore(isLeft: true, points: 1)
            XCTAssertEqual(vm.leftTeam.score, 0)
            vm.submit(try XCTUnwrap(vm.pendingEntry), event: .init(kind: .goal))
            let original = try XCTUnwrap(vm.footballReport.events.first)
            vm.openEntry(left: false, kind: .yellow)
            vm.submit(try XCTUnwrap(vm.pendingEntry), event: .init(kind: .red, player: player), left: true)
            vm.openEntry(left: true, kind: .goal, target: original)
            vm.submit(try XCTUnwrap(vm.pendingEntry), event: .init(kind: .goal, player: player))
            let revised = try XCTUnwrap(vm.footballReport.events.first)
            XCTAssertEqual(revised.footballEvent?.player, player)
            XCTAssertEqual(revised.epochMilliseconds, original.epochMilliseconds)
            XCTAssertEqual(revised.footballElapsedSeconds, original.footballElapsedSeconds)
            XCTAssertEqual(vm.footballReport.events.count, 2)
            XCTAssertEqual(vm.footballReport.red, [1, 0])
            XCTAssertEqual(vm.leftTeam.score, 1)
            XCTAssertTrue(vm.undo())
            XCTAssertNil(vm.footballReport.events.first?.footballEvent?.player)
            XCTAssertEqual(vm.leftTeam.score, 1)
            XCTAssertEqual(vm.footballReport.red, [1, 0])
        }
    }

    func testFootballRestoredSessionKeepsUndoAndNewLifecycleClearsControllerState() {
        let controller = BaseScoreboardController.football()
        let viewModel = FootballViewModel(controller: controller)
        let initial = LineScoreState(leftName: "主队", rightName: "客队")
        let scored = LineScoreState(
            leftName: "主队",
            rightName: "客队",
            leftScore: 1,
            rightScore: 0
        )
        viewModel.restoreSession(
            state: scored,
            history: [.init(state: initial, restoresNames: false)]
        )
        controller.gameActions = ["goal"]
        controller.gameRecordSaved = true

        XCTAssertTrue(viewModel.undo())
        XCTAssertEqual(viewModel.leftTeam.score, 0)

        controller.beginNewMatch(at: Date(timeIntervalSince1970: 456))
        viewModel.restoreSession(state: initial, history: [])
        XCTAssertEqual(controller.gameStartTime, Date(timeIntervalSince1970: 456))
        XCTAssertTrue(controller.gameActions.isEmpty)
        XCTAssertFalse(controller.gameRecordSaved)
        XCTAssertFalse(viewModel.undo())
    }

    func testPublishedFootballDraftResumesAtTheSameScoreAndPeriod() throws {
        let controller = BaseScoreboardController.football(gameType: .football5v5)
        let viewModel = FootballViewModel(controller: controller, gameType: .football5v5)
        let draft = FootballResumeStateV2(
            lineScore: .init(
                state: .init(leftName: "A", rightName: "B", leftScore: 2, rightScore: 1),
                undoHistory: [], intentTimeline: []
            ),
            timer: .init(stage: 2, halfLengthSeconds: 1_200, elapsedSeconds: 125)
        )
        let stored = try JSONEncoder().encode(draft)
        viewModel.restoreFootballSession(try JSONDecoder().decode(FootballResumeStateV2.self, from: stored))

        XCTAssertEqual(viewModel.clockStage, 2)
        XCTAssertEqual(viewModel.clockElapsedSeconds, 125)
        XCTAssertFalse(viewModel.clockIsRunning)
        viewModel.addScore(isLeft: true, points: 1)
        XCTAssertNotNil(viewModel.pendingEntry)
        if let entry = viewModel.pendingEntry { viewModel.submit(entry, event: .init(kind: .goal)) }
        XCTAssertEqual(viewModel.leftTeam.score, 3)
        XCTAssertEqual(viewModel.rightTeam.score, 1)
        XCTAssertTrue(viewModel.undo())
        XCTAssertEqual(viewModel.leftTeam.score, 2)
        XCTAssertEqual(viewModel.clockElapsedSeconds, 125)
    }

    func testFootballScoreUndoDoesNotConsumeInterleavedStoppageHistory() {
        let controller = BaseScoreboardController.football()
        let viewModel = FootballViewModel(controller: controller, gameType: .football)

        viewModel.addStoppage(60)
        viewModel.addScore(isLeft: true, points: 1)
        XCTAssertNotNil(viewModel.pendingEntry)
        if let entry = viewModel.pendingEntry { viewModel.submit(entry, event: .init(kind: .goal)) }

        XCTAssertEqual(viewModel.leftTeam.score, 1)
        XCTAssertEqual(viewModel.clockStoppageSeconds, 60)
        XCTAssertTrue(viewModel.undo(), "The generic scoreboard undo must consume the goal")
        XCTAssertEqual(viewModel.leftTeam.score, 0)
        XCTAssertEqual(
            viewModel.clockStoppageSeconds,
            60,
            "Score undo must not consume the football injury-time stack"
        )
        XCTAssertTrue(viewModel.canUndoLastStoppage)

        viewModel.undoLastStoppage()
        XCTAssertEqual(viewModel.clockStoppageSeconds, 0)
        XCTAssertFalse(viewModel.canUndoLastStoppage)
        XCTAssertFalse(viewModel.undo())
    }

    func testFiveAsideClockToggleDoesNotStealFollowingGoalUndo() {
        let controller = BaseScoreboardController.football(gameType: .football5v5)
        let viewModel = FootballViewModel(
            controller: controller,
            gameType: .football5v5,
            halfLengthSeconds: 20 * 60
        )

        XCTAssertFalse(viewModel.clockIsRunning)
        viewModel.toggleClock()
        XCTAssertTrue(viewModel.clockIsRunning)
        viewModel.addScore(isLeft: false, points: 1)
        XCTAssertNotNil(viewModel.pendingEntry)
        if let entry = viewModel.pendingEntry { viewModel.submit(entry, event: .init(kind: .goal)) }

        XCTAssertTrue(viewModel.undo())
        XCTAssertEqual(viewModel.rightTeam.score, 0)
        XCTAssertTrue(viewModel.clockIsRunning, "Score undo must preserve the independent match clock")

        viewModel.toggleClock()
        XCTAssertFalse(viewModel.clockIsRunning)
        XCTAssertFalse(viewModel.undo(), "Clock controls never enter the score undo stack")
    }

    func testFootballDedicatedStoppageUndoDoesNotResurrectViaScoreUndo() {
        let controller = BaseScoreboardController.football()
        let viewModel = FootballViewModel(controller: controller, gameType: .football)

        viewModel.addScore(isLeft: true, points: 1)
        XCTAssertNotNil(viewModel.pendingEntry)
        if let entry = viewModel.pendingEntry { viewModel.submit(entry, event: .init(kind: .goal)) }
        viewModel.addStoppage(90)
        viewModel.undoLastStoppage()
        XCTAssertEqual(viewModel.clockStoppageSeconds, 0)

        XCTAssertTrue(viewModel.undo())
        XCTAssertEqual(viewModel.leftTeam.score, 0)
        XCTAssertEqual(
            viewModel.clockStoppageSeconds,
            0,
            "The generic score undo must not redo a separately-undone stoppage addition"
        )
    }

    func testLineScoreFreshMatchRestoresOriginalSidesAndClearsFinishedState() {
        let controller = BaseScoreboardController.simpleScore()
        let viewModel = LineScoreViewModel(controller: controller, rules: .freeCounter)
        viewModel.leftTeam.name = "A"
        viewModel.rightTeam.name = "B"
        viewModel.adjustScore(isLeft: true, delta: 3)
        viewModel.exchangeSides()
        viewModel.endGame()

        let fresh = viewModel.makeFreshMatchState()
        XCTAssertEqual(fresh.leftName, "A")
        XCTAssertEqual(fresh.rightName, "B")
        XCTAssertEqual(fresh.leftScore, 0)
        XCTAssertEqual(fresh.rightScore, 0)
        XCTAssertFalse(fresh.sidesSwapped)
        XCTAssertFalse(fresh.finished)
    }

    func testPhoneWatchStartScopeIncludesTrainingAndSupportedMatchProjects() {
        // 手机目录通过 isSingles 表示支持单打、双打的项目。
        let supported: Set<jifen.GameType> = [
            .pingpong, .badminton, .tennis, .pickleball,
            .volleyball, .airVolleyball, .beachVolleyball,
            .archery, .eightBall, .nineBall, .snooker,
            .shuttlecock, .squash, .foosball,
            .football, .football5v5, .basketballTraining
        ]
        let actual = Set(GameCatalog.scoreboardItems.map(\.gameType).filter {
            AppFeatureFlags.isWatchLinkSupportedProject($0)
        })
        XCTAssertEqual(actual, supported)
        XCTAssertFalse(AppFeatureFlags.isWatchLinkSupportedProject(.basketball))
        XCTAssertFalse(AppFeatureFlags.isWatchLinkSupportedProject(.threeBasketball))
        XCTAssertTrue(AppFeatureFlags.isWatchLinkSupportedSetup(gameType: .basketballTraining))
        XCTAssertTrue(AppFeatureFlags.isWatchLinkSupportedProject(.foosball))
        XCTAssertTrue(AppFeatureFlags.isWatchLinkSupportedSetup(gameType: .pingpong, isSingles: true))
        XCTAssertTrue(AppFeatureFlags.isWatchLinkSupportedSetup(gameType: .pingpong, isSingles: false))
        XCTAssertTrue(AppFeatureFlags.isWatchLinkSupportedSetup(gameType: .nineBall, nineBallPlayerCount: 2))
        XCTAssertTrue(AppFeatureFlags.isWatchLinkSupportedSetup(gameType: .nineBall, nineBallPlayerCount: 4))
        XCTAssertFalse(AppFeatureFlags.isWatchLinkSupportedSetup(gameType: .nineBall, nineBallPlayerCount: 5))
        // 手表抢分板是双人双色板，6 人毽球团队赛不放行。
        XCTAssertFalse(AppFeatureFlags.isWatchLinkSupportedSetup(gameType: .shuttlecock, competitionFormat: .team))
        XCTAssertTrue(AppFeatureFlags.isWatchLinkSupportedSetup(gameType: .shuttlecock, competitionFormat: .singles))
        XCTAssertTrue(AppFeatureFlags.isWatchLinkSupportedSetup(gameType: .shuttlecock, competitionFormat: .doubles))
        XCTAssertTrue(AppFeatureFlags.isWatchLinkSupportedSetup(gameType: .shuttlecock, competitionFormat: .mixedDoubles))
    }

    func testWatchLinkEntryIsAvailableOnlyOnPhone() {
        XCTAssertTrue(AppFeatureFlags.isWatchLinkSupportedHostDevice(.phone))
        XCTAssertFalse(AppFeatureFlags.isWatchLinkSupportedHostDevice(.pad))
        XCTAssertFalse(AppFeatureFlags.isWatchLinkSupportedHostDevice(.mac))
        XCTAssertFalse(AppFeatureFlags.isWatchLinkSupportedHostDevice(.tv))
    }

    func testPhoneModeAuditMatrixIncludesBasketballTraining() {
        let phoneModes = GameCatalog.scoreboardItems.count
            + GameCatalog.scoreboardItems.map(\.gameType).filter(\.supportsSinglesAndDoubles).count
        XCTAssertEqual(phoneModes, 39)
        XCTAssertTrue(GameCatalog.scoreboardItems.contains { $0.gameType == .basketballTraining })
    }

    func testPickleballUsesTableTennisIcon() throws {
        let pickleballItem = try XCTUnwrap(
            GameCatalog.scoreboardItems.first { $0.gameType == .pickleball }
        )
        XCTAssertEqual(jifen.GameType.pickleball.icon, jifen.GameType.pingpong.icon)
        XCTAssertEqual(pickleballItem.emoji, jifen.GameType.pingpong.icon)
    }

    func testLegacyAndCanonicalGameIdentifiersDecode() throws {
        let decoder = JSONDecoder()
        XCTAssertEqual(try decoder.decode(jifen.GameType.self, from: Data("\"archery\"".utf8)), .archery)
        XCTAssertEqual(try decoder.decode(jifen.GameType.self, from: Data("\"archery_dual\"".utf8)), .archery)
        XCTAssertEqual(try decoder.decode(jifen.GameType.self, from: Data("\"simpleScore\"".utf8)), .simpleScore)
        XCTAssertEqual(try decoder.decode(jifen.GameType.self, from: Data("\"simple_score\"".utf8)), .simpleScore)
        XCTAssertEqual(try decoder.decode(jifen.GameType.self, from: Data("\"multiScoreboard\"".utf8)), .multiScoreboard)
        XCTAssertEqual(try decoder.decode(jifen.GameType.self, from: Data("\"multi_scoreboard\"".utf8)), .multiScoreboard)
    }

    func testScoreGroupFitsTheTightestPeerAndReboundsAfterUndo() throws {
        func fit(_ widths: [CGFloat]) throws -> [ScoreTier: CGFloat] {
            var result: [ScoreTier: CGFloat] = [:]
            for width in widths {
                let limit = try XCTUnwrap(ScoreGroupFit.limit(points: 100,
                    natural: CGSize(width: width, height: 100), available: CGSize(width: 120, height: 90)))
                ScoreGroupFit.merge(&result, [.main: limit])
            }
            ScoreGroupFit.merge(&result, [.bench: 18])
            return result
        }
        for count in 2...50 {
            var widths = Array(repeating: CGFloat(75), count: count)
            XCTAssertEqual(try fit(widths)[.main], 90)
            widths[count - 1] = 400
            XCTAssertEqual(try fit(widths), [.main: 30, .bench: 18])
            widths[count - 1] = 80
            XCTAssertEqual(try fit(widths)[.main], 90)
        }
    }

    func testFontSizePolicyUsesPhoneAndLargeScreenBounds() {
        XCTAssertEqual(ScoreboardFontSizePolicy.normalized(0.5, isLargeScreen: false), 0.8)
        XCTAssertEqual(ScoreboardFontSizePolicy.normalized(0.5, isLargeScreen: true), 0.7)
        XCTAssertEqual(ScoreboardFontSizePolicy.normalized(1.57, isLargeScreen: false), 1.5)
        XCTAssertEqual(ScoreboardFontSizePolicy.normalized(1.13, isLargeScreen: false), 1.15, accuracy: 0.000_001)
    }

    func testFoosballSetupMapsEveryRuleFieldIntoReducerRules() {
        let setup = SportsSetupResult(
            team1Name: "A",
            team2Name: "B",
            maxSets: 5,
            matchCompletionMode: .playAll,
            pointsPerSet: 7,
            servingSide: "right",
            winByTwo: true,
            scoreCap: 10
        )
        let rules = setup.foosballRules
        XCTAssertEqual(rules.maxSets, 5)
        XCTAssertEqual(rules.matchCompletionMode, .playAll)
        XCTAssertEqual(rules.pointsToWinSet, 7)
        XCTAssertEqual(rules.finalSetWinByTwo, true)
        XCTAssertEqual(rules.finalSetPointCap, 10)
        XCTAssertEqual(rules.pointCap, nil)
        XCTAssertEqual(rules.servingModel, .concedingSideServes)
        XCTAssertEqual(RallyScoreboardLaunch.openingServer(for: setup), .right)
        XCTAssertEqual(RallyScoreboardLaunch.openingServer(for: nil), .left)
    }

    func testFoosballSetupRejectsScoreCapBelowTarget() {
        let setup = SportsSetupResult(
            team1Name: "A",
            team2Name: "B",
            pointsPerSet: 8,
            winByTwo: true,
            scoreCap: 7
        )

        XCTAssertNil(setup.foosballRules.finalSetPointCap)
    }

    func testSingleSetRallyResultPresentsFinalPointsInsteadOfOneNilSetScore() {
        var state = RallyMatchEngine.initial(
            leftName: "A",
            rightName: "B",
            rules: .foosball(maxSets: 1)
        )
        state.leftPoints = 5
        state.rightPoints = 3
        state.leftSets = 1
        state.finished = true

        let scores = RallyFinishedScorePresentation.scores(for: state)
        XCTAssertEqual(scores.left, 5)
        XCTAssertEqual(scores.right, 3)
    }

    func testPhoneBadmintonSinglesAndDoublesUseConfiguredPointCaps() {
        for isSingles in [true, false] {
            for (target, cap) in [(11, 15), (15, 21), (21, 30)] {
                let setup = SportsSetupResult(
                    team1Name: "A",
                    team2Name: "B",
                    pointsPerSet: target,
                    isSingles: isSingles
                )
                XCTAssertEqual(setup.badmintonRules.pointsToWinSet, target)
                XCTAssertEqual(setup.badmintonRules.pointCap, cap)
            }
        }
    }

    func testNineBallSetupFieldsRoundTripWithoutDroppingPlayersOrPoints() throws {
        let setup = SportsSetupResult(
            team1Name: "A", team2Name: "B", team3Name: "C", team4Name: "D",
            nineBallBigGold: 12, nineBallSmallGold: 8, nineBallGoldenNine: 9,
            nineBallNormalWin: 5, nineBallBallInHand: 2, nineBallFoul: 3,
            playerCount: 4, playerNames: ["A", "B", "C", "D"]
        )
        let restored = try JSONDecoder().decode(SportsSetupResult.self, from: JSONEncoder().encode(setup))
        XCTAssertEqual(restored.playerCount, 4)
        XCTAssertEqual(restored.playerNames, ["A", "B", "C", "D"])
        XCTAssertEqual(restored.nineBallBigGold, 12)
        XCTAssertEqual(restored.nineBallFoul, 3)
    }

    func testTypedBilliardsSetupProjectionNormalizesEveryRule() throws {
        let eight = SportsSetupResult(
            team1Name: "A",
            team2Name: "B",
            maxSets: 5,
            eightBallHandicapRacks: 9,
            eightBallHandicapBeneficiary: "team2"
        )
        guard case let .eightBall(target, handicap, beneficiary, ballHandicap) = eight.billiardsConfiguration(for: .eightBall) else {
            return XCTFail("missing eight-ball projection")
        }
        XCTAssertEqual(target, 5)
        XCTAssertEqual(handicap, 4)
        XCTAssertEqual(beneficiary, .right)
        XCTAssertNil(ballHandicap)

        let nine = SportsSetupResult(
            team1Name: "A", team2Name: "B", team3Name: "C",
            nineBallBigGold: 120, nineBallFoul: -1,
            playerCount: 3, playerNames: ["A", "B", "C"]
        )
        guard case let .nineBall(names, points) = nine.billiardsConfiguration(for: .nineBall) else {
            return XCTFail("missing nine-ball projection")
        }
        XCTAssertEqual(names, ["A", "B", "C"])
        XCTAssertEqual(points.bigGold, 99)
        XCTAssertEqual(points.foul, 1)

        let snooker = SportsSetupResult(team1Name: "A", team2Name: "B", maxSets: 4, servingSide: "right")
        guard case let .snooker(frames, breaker) = snooker.billiardsConfiguration(for: .snooker) else {
            return XCTFail("missing snooker projection")
        }
        XCTAssertEqual(frames, 5)
        XCTAssertEqual(breaker, .right)
    }


    func testMultiParticipantRecordDisplayUsesEveryStoredPlayer() {
        let record = ScoreboardRecord(
            id: "multi-test",
            gameType: .multiScoreboard,
            startTime: Date(timeIntervalSince1970: 1),
            team1Name: "甲",
            team2Name: "乙",
            team1FinalScore: 1,
            team2FinalScore: 2,
            totalScoreChanges: 3,
            extraData: [
                "players": AnyCodable([
                    ["name": "甲", "finalScore": 1] as [String: Any],
                    ["name": "乙", "finalScore": 2] as [String: Any],
                    ["name": "丙", "finalScore": 3] as [String: Any]
                ])
            ]
        )
        let summary = ScoreboardRecordSummary(from: record)
        XCTAssertEqual(summary.displayMatchTitle, "甲 vs 乙 vs 丙")
        XCTAssertEqual(summary.displayScore(), "1 : 2 : 3")
    }

    func testMahjongDisplayUsesCurrentHandNotThePreviousKong() throws {
        let frame = MahjongDisplayFrame(names: ["东","南","西","北"], scores: [3,-9,5,1],
            last: [3,-9,5,1], deltas: [2,-6,4,0], won: [0,2], hand: 3, dealer: 1, streak: 2,
            rotations: 1, base: 1, cap: 4, sichuan: true, ended: false, landscape: false,
            event: "抢杠胡", color: "", selfDraws: [0,3])
        let display = try XCTUnwrap(frame.snapshot()?.externalState)
        XCTAssertEqual(display.players?.map(\.name), frame.names)
        XCTAssertEqual(display.sportState?["mahjongSeatWinds"], .strings(["north","east","south","west"]))
        XCTAssertEqual(display.sportState?["mahjongHandWinnerIndexes"], .integers([0,2]))
        XCTAssertEqual(display.sportState?["mahjongHandSelfDrawIndexes"], .integers([0]))
        XCTAssertEqual(display.sportState?["mahjongRoundLabel"], .string("东2局"))
        let wire = try XCTUnwrap(DisplayStateWireCodec.encode(display))
        XCTAssertEqual(DisplayStateWireCodec.decode(wire)?.sportState?["mahjongHandSelfDrawIndexes"], .integers([0]))
        XCTAssertEqual(display.sportState?["mahjongCurrentHandDeltas"], .integers(frame.deltas))
        XCTAssertEqual(display.sportInt("mahjongHandNumber"), 3)
    }

    func testMahjongCatalogAndFourSeatSummary() {
        XCTAssertEqual(MahjongEntry.allCases.map(\.id), ["normal", "sichuan"])
        XCTAssertEqual(MahjongEntry.allCases.map(\.title), [
            NSLocalizedString("mahjong_mode_normal", comment: ""),
            NSLocalizedString("mahjong_mode_sichuan", comment: "")
        ])
        XCTAssertEqual(jifen.GameType.scoreboardFilterTypes.contains(.mahjong), MahjongEntry.available)
        let players: [[String: Any]] = [
            ["name": "甲", "finalScore": 2], ["name": "乙", "finalScore": 8],
            ["name": "丙", "finalScore": 0], ["name": "丁", "finalScore": -10]
        ]
        let record = ScoreboardRecord(
            id: "mahjong-test", gameType: .mahjong,
            startTime: Date(timeIntervalSince1970: 1),
            team1Name: "甲", team2Name: "乙", team1FinalScore: 2, team2FinalScore: 8,
            totalScoreChanges: 1, extraData: ["players": AnyCodable(players)])
        let summary = ScoreboardRecordSummary(from: record)
        XCTAssertEqual(summary.displayMatchTitle, "甲 vs 乙 vs 丙 vs 丁")
        XCTAssertEqual(summary.displayScore(), "2 : 8 : 0 : -10")
    }

    func testNineBallRecordDisplayUsesAllFourPlayers() {
        let players: [[String: Any]] = (0..<4).map { index in
            ["name": "P\(index + 1)", "finalScore": index * 3]
        }
        let record = ScoreboardRecord(
            id: "nine-four",
            gameType: .nineBall,
            startTime: Date(timeIntervalSince1970: 1),
            team1Name: "P1",
            team2Name: "P2",
            team1FinalScore: 0,
            team2FinalScore: 3,
            totalScoreChanges: 1,
            extraData: ["players": AnyCodable(players)]
        )
        XCTAssertEqual(record.displayParticipants.map(\.name), ["P1", "P2", "P3", "P4"])
        XCTAssertEqual(record.displayParticipants.map(\.score), [0, 3, 6, 9])
    }

    func testDoublesMetadataDoesNotReplaceTwoTeamRecordDisplay() {
        let record = ScoreboardRecord(
            id: "foosball-test",
            gameType: .foosball,
            startTime: Date(timeIntervalSince1970: 1),
            team1Name: "红A/红B",
            team2Name: "蓝A/蓝B",
            team1FinalScore: 2,
            team2FinalScore: 1,
            totalScoreChanges: 3,
            extraData: ["players": AnyCodable([["name": "红A"], ["name": "蓝A"], ["name": "红B"], ["name": "蓝B"]])]
        )
        XCTAssertEqual(record.displayMatchTitle, "红A/红B vs 蓝A/蓝B")
        XCTAssertEqual(record.displayScore(), "2 : 1")
    }

    func testFootballBoundariesExchangeUndoResetAndFinishLock() {
        let controller = BaseScoreboardController.football()
        let viewModel = FootballViewModel(controller: controller)
        viewModel.leftTeam.name = "主队"
        viewModel.rightTeam.name = "客队"

        viewModel.subtractScore(isLeft: true, points: 1)
        XCTAssertEqual(viewModel.leftTeam.score, 0)
        viewModel.addScore(isLeft: true, points: 2)
        viewModel.addScore(isLeft: false, points: 1)
        XCTAssertNotNil(viewModel.pendingEntry)
        if let entry = viewModel.pendingEntry { viewModel.submit(entry, event: .init(kind: .goal)) }

        viewModel.exchangeSides()
        XCTAssertTrue(viewModel.sidesSwapped)
        XCTAssertEqual(viewModel.leftTeam.name, "主队")
        XCTAssertEqual(viewModel.leftTeam.score, 2)
        XCTAssertEqual(viewModel.rightTeam.name, "客队")
        XCTAssertEqual(viewModel.rightTeam.score, 1)
        XCTAssertTrue(viewModel.undo())
        XCTAssertFalse(viewModel.sidesSwapped)
        XCTAssertEqual(viewModel.leftTeam.name, "主队")
        XCTAssertEqual(viewModel.leftTeam.score, 2)

        viewModel.exchangeSides()
        viewModel.reset()
        XCTAssertEqual(viewModel.leftTeam.name, "主队")
        XCTAssertEqual(viewModel.rightTeam.name, "客队")
        XCTAssertEqual(viewModel.leftTeam.score, 0)
        XCTAssertEqual(viewModel.rightTeam.score, 0)

        viewModel.endGame()
        viewModel.addScore(isLeft: true, points: 1)
        XCTAssertEqual(viewModel.leftTeam.score, 0)
        XCTAssertTrue(viewModel.undo())
        XCTAssertFalse(viewModel.gameFinished)
    }

    func testLegacyBoxingStoppageRequiresEvidenceOfMethod() {
        let partial: [String: Any] = ["winner": "right", "round": 4]
        let stop = "1700000000000|boxing_stop|right|tko|4"
        let expected = BoxingOutcome(winner: .right, method: .tko, round: 4)
        XCTAssertEqual(BoxingResumeState.legacyOutcome(metadata: partial, actions: [stop]), expected)
        XCTAssertEqual(BoxingResumeState.legacyOutcome(metadata: nil, actions: [stop]), expected)
        XCTAssertEqual(BoxingResumeState.legacyOutcome(
            metadata: ["winner": "right", "round": 4, "method": "TKO"], actions: []), expected)
        XCTAssertNil(BoxingResumeState.legacyOutcome(metadata: partial, actions: []))
        XCTAssertNil(BoxingResumeState.legacyOutcome(metadata: partial, actions: [stop, "reset"]))
        XCTAssertNil(BoxingResumeState.legacyOutcome(metadata: ["winner": "left"], actions: [stop]))
    }

    func testBoxingStoppagePreservesIdentityAndRound() throws {
        let controller = BaseScoreboardController.boxing()
        let board = BoxingViewModel(controller: controller)
        board.leftTeam.name = "Red"
        board.rightTeam.name = "Blue"
        board.addRoundScore(leftPoints: 10, rightPoints: 9)
        board.exchangeSides()
        board.stop(winnerOnScreen: .left, method: .tko)
        XCTAssertEqual(board.getWinnerName(), "Blue")
        XCTAssertEqual(board.matchState.completedRounds, 1)
        XCTAssertEqual(board.outcome?.round, 2)
        let saved = try JSONEncoder().encode(board.matchState)
        XCTAssertEqual(try JSONDecoder().decode(BoxingMatchState.self, from: saved), board.matchState)
        var bad = try XCTUnwrap(JSONSerialization.jsonObject(with: saved) as? [String: Any])
        bad["finished"] = false
        XCTAssertThrowsError(try JSONDecoder().decode(BoxingMatchState.self, from: JSONSerialization.data(withJSONObject: bad)))
        XCTAssertTrue(board.undo())
        XCTAssertNil(board.outcome)
        XCTAssertFalse(board.gameFinished)
        board.startNewMatch()
        board.stop(winnerOnScreen: .right, method: .ko)
        XCTAssertEqual(board.matchState.completedRounds, 0)
        XCTAssertEqual(board.outcome?.winner, .right)
        board.startNewMatch()
        XCTAssertNil(board.outcome)
        XCTAssertEqual(board.currentRound, 1)
    }

    func testBoxingWinnerUsesTotalsWhenRoundWinsDisagree() {
        let controller = BaseScoreboardController.boxing()
        let board = BoxingViewModel(controller: controller)
        board.leftTeam.name = "Left"
        board.rightTeam.name = "Right"
        board.setMaxRounds(3)

        board.addRoundScore(leftPoints: 10, rightPoints: 9)
        board.addRoundScore(leftPoints: 10, rightPoints: 9)
        board.addRoundScore(leftPoints: 7, rightPoints: 10)

        XCTAssertTrue(board.gameFinished)
        XCTAssertEqual(board.leftTeam.score, 27)
        XCTAssertEqual(board.rightTeam.score, 28)
        XCTAssertEqual(board.leftTeam.sets, 2)
        XCTAssertEqual(board.rightTeam.sets, 1)
        XCTAssertEqual(board.getWinnerName(), "Right")
    }

    func testBoxingFinalRoundUndoRestoresAnEditableMatch() {
        let controller = BaseScoreboardController.boxing()
        let viewModel = BoxingViewModel(controller: controller)
        viewModel.leftTeam.name = "红方"
        viewModel.rightTeam.name = "蓝方"
        viewModel.setMaxRounds(2)

        viewModel.addRoundScore(leftPoints: 10, rightPoints: 10)
        XCTAssertEqual(viewModel.currentRound, 2)
        XCTAssertEqual(viewModel.leftTeam.sets, 0)
        XCTAssertEqual(viewModel.rightTeam.sets, 0)

        viewModel.addRoundScore(leftPoints: 10, rightPoints: 9)
        XCTAssertTrue(viewModel.gameFinished)
        XCTAssertEqual(viewModel.leftTeam.score, 20)
        XCTAssertTrue(viewModel.undo())
        XCTAssertFalse(viewModel.gameFinished)
        XCTAssertEqual(viewModel.currentRound, 2)
        XCTAssertEqual(viewModel.leftTeam.score, 10)
        XCTAssertEqual(viewModel.rightTeam.score, 10)

        viewModel.exchangeSides()
        XCTAssertTrue(viewModel.sidesSwapped)
        XCTAssertEqual(viewModel.leftTeam.name, "红方")
        XCTAssertEqual(viewModel.rightTeam.name, "蓝方")
        XCTAssertTrue(viewModel.undo())
        XCTAssertFalse(viewModel.sidesSwapped)
        XCTAssertEqual(viewModel.leftTeam.name, "红方")
        XCTAssertEqual(viewModel.rightTeam.name, "蓝方")
    }

    func testGenericBilliardsScoreBoundariesAndUndo() {
        let controller = BaseScoreboardController.billiards()
        let viewModel = BaseScoreViewModel(controller: controller, scoreRange: 0 ... 9999)

        XCTAssertEqual(controller.getScoringOptions(), [])
        viewModel.subtractScore(isLeft: true, points: 1)
        XCTAssertEqual(viewModel.leftTeam.score, 0)
        viewModel.adjustScore(isLeft: true, delta: 20_000)
        XCTAssertEqual(viewModel.leftTeam.score, 9999)
        XCTAssertTrue(viewModel.undo())
        XCTAssertEqual(viewModel.leftTeam.score, 0)
    }

    func testSimpleScoreAllowsNegativeValuesButRespectsHardBounds() {
        let controller = BaseScoreboardController.simpleScore()
        let viewModel = LineScoreViewModel(controller: controller, rules: .freeCounter)

        viewModel.adjustScore(isLeft: true, delta: -20_000)
        XCTAssertEqual(viewModel.leftTeam.score, -9999)
        viewModel.adjustScore(isLeft: true, delta: 40_000)
        XCTAssertEqual(viewModel.leftTeam.score, 9999)
        XCTAssertTrue(viewModel.undo())
        XCTAssertEqual(viewModel.leftTeam.score, -9999)
    }

    func testBaseScoreboardControllerFactoriesAndRealtimeSave() throws {
        let simple = BaseScoreboardController.simpleScore()
        XCTAssertEqual(simple.config.gameType, .simpleScore)
        XCTAssertEqual(simple.getScoringOptions(), [1])

        let football = BaseScoreboardController.football()
        XCTAssertEqual(football.config.gameType, .football)
        XCTAssertEqual(football.getScoringOptions(), [1])

        let football5v5 = BaseScoreboardController.football(gameType: .football5v5)
        XCTAssertEqual(football5v5.config.gameType, .football5v5)
        XCTAssertEqual(football5v5.getScoringOptions(), [1])

        let billiards = BaseScoreboardController.billiards()
        XCTAssertEqual(billiards.config.gameType, .billiards)
        XCTAssertEqual(billiards.getScoringOptions(), [])

        let boxing = BaseScoreboardController.boxing()
        XCTAssertEqual(boxing.config.gameType, .boxing)
        XCTAssertEqual(boxing.getScoringOptions(), [])

        let archery = BaseScoreboardController.archery()
        XCTAssertEqual(archery.config.gameType, .archery)
        XCTAssertEqual(archery.config.maxHistorySize, 80)
        XCTAssertEqual(archery.getScoringOptions(), [])

        let skippedID = ScoreboardRecordIdentity.next(prefix: "boxing_skip")
        boxing.saveRealtimeRecord(
            id: skippedID,
            hasProgress: false,
            isFinished: false,
            team1Name: "红方",
            team2Name: "蓝方",
            team1FinalScore: 0,
            team2FinalScore: 0,
            snapshot: ["state": "empty"],
            snapshotErrorLabel: "boxing"
        )
        XCTAssertNil(ScoreboardRecordManager.shared.getRecordById(skippedID))

        let savedID = ScoreboardRecordIdentity.next(prefix: "boxing_test")
        defer { _ = ScoreboardRecordManager.shared.deleteRecord(savedID) }
        boxing.saveRealtimeRecord(
            id: savedID,
            hasProgress: true,
            isFinished: true,
            team1Name: "红方",
            team2Name: "蓝方",
            team1FinalScore: 20,
            team2FinalScore: 30,
            team1SetScore: 2,
            team2SetScore: 1,
            winnerComparison: (left: 2, right: 1),
            snapshot: ["round": 3],
            snapshotErrorLabel: "boxing"
        )

        let saved = try XCTUnwrap(ScoreboardRecordManager.shared.getRecordById(savedID))
        XCTAssertEqual(saved.team1FinalScore, 20)
        XCTAssertEqual(saved.team2FinalScore, 30)
        XCTAssertEqual(saved.team1SetScore, 2)
        XCTAssertEqual(saved.team2SetScore, 1)
        XCTAssertEqual(saved.winnerIdentity, .team(.team0))
        XCTAssertEqual(saved.winner, TeamID.team0.rawValue)
    }

    func testStandardTeamNamesNormalizeEmptyAndLegacyLabelsWithoutReplacingCustomNames() {
        let expectedRed = NSLocalizedString("watch_team_red", value: "红方", comment: "")
        let expectedBlue = NSLocalizedString("watch_team_blue", value: "蓝方", comment: "")

        let emptyNames = BaseScoreViewModel()
        emptyNames.leftTeam.name = ""
        emptyNames.rightTeam.name = ""
        emptyNames.applyStandardTeamNamesIfNeeded()
        XCTAssertEqual(emptyNames.leftTeam.name, expectedRed)
        XCTAssertEqual(emptyNames.rightTeam.name, expectedBlue)

        let legacyNames = BaseScoreViewModel()
        legacyNames.leftTeam.name = "Red Team"
        legacyNames.rightTeam.name = "Blue Team"
        legacyNames.applyStandardTeamNamesIfNeeded()
        XCTAssertEqual(legacyNames.leftTeam.name, expectedRed)
        XCTAssertEqual(legacyNames.rightTeam.name, expectedBlue)

        let customNames = BaseScoreViewModel()
        customNames.leftTeam.name = "主队"
        customNames.rightTeam.name = "客队"
        customNames.applyStandardTeamNamesIfNeeded()
        XCTAssertEqual(customNames.leftTeam.name, "主队")
        XCTAssertEqual(customNames.rightTeam.name, "客队")

        let colorNamedPlayers = BaseScoreViewModel()
        colorNamedPlayers.leftTeam.name = "Red"
        colorNamedPlayers.rightTeam.name = "Blue"
        colorNamedPlayers.applyDefaultParticipantNamesIfNeeded(for: .billiards)
        XCTAssertEqual(colorNamedPlayers.leftTeam.name, "Red")
        XCTAssertEqual(colorNamedPlayers.rightTeam.name, "Blue")
    }

    func testMultiScorePlayerScoreAndWinnerBoundaries() {
        XCTAssertEqual(MultiScoreRules.normalizedPlayerCount(1, gameType: .multiScoreboard), 3)
        XCTAssertEqual(MultiScoreRules.normalizedPlayerCount(12, gameType: .multiScoreboard), 12)
        XCTAssertEqual(MultiScoreRules.normalizedPlayerCount(50, gameType: .multiScoreboard), 50)
        XCTAssertEqual(MultiScoreRules.normalizedPlayerCount(51, gameType: .multiScoreboard), 50)
        XCTAssertEqual(MultiScoreRules.normalizedPlayerCount(1, gameType: .uno), 2)
        XCTAssertEqual(MultiScoreRules.normalizedPlayerCount(12, gameType: .uno), 10)
        XCTAssertEqual(MultiScoreRules.adjustedScore(9990, delta: 100), 9999)
        XCTAssertEqual(MultiScoreRules.adjustedScore(-9990, delta: -100), -9999)
        XCTAssertNil(MultiScoreRules.uniqueLeaderIndex(scores: [8, 8, 3]))
        XCTAssertEqual(MultiScoreRules.uniqueLeaderIndex(scores: [8, 6, 3]), 0)
        XCTAssertEqual(MultiScoreRules.targetWinnerIndex(scores: [499, 500, 700], target: 500), 1)
    }

    func testUnoTargetScorePolicyKeepsPresetsAndCustomValues() {
        XCTAssertEqual(UnoTargetScorePolicy.presets, [300, 500, 700, 1000])
        XCTAssertEqual(UnoTargetScorePolicy.allowedRange, 1...99999)

        let preset = UnoTargetScorePolicy.initialSelection(for: 700)
        XCTAssertEqual(preset.targetScore, 700)
        XCTAssertEqual(preset.customText, "")

        let custom = UnoTargetScorePolicy.initialSelection(for: 850)
        XCTAssertEqual(custom.targetScore, 850)
        XCTAssertEqual(custom.customText, "850")

        let invalid = UnoTargetScorePolicy.initialSelection(for: 0)
        XCTAssertEqual(invalid.targetScore, 500)
        XCTAssertEqual(invalid.customText, "")

        XCTAssertEqual(UnoTargetScorePolicy.sanitizedInput("8a50分"), "850")
        XCTAssertEqual(UnoTargetScorePolicy.sanitizedInput("123456"), "12345")
        XCTAssertEqual(UnoTargetScorePolicy.customValue(from: "850"), 850)
        XCTAssertNil(UnoTargetScorePolicy.customValue(from: ""))
        XCTAssertNil(UnoTargetScorePolicy.customValue(from: "0"))
        XCTAssertEqual(UnoTargetScorePolicy.customValue(from: "10000"), 10000)
        XCTAssertNil(UnoTargetScorePolicy.customValue(from: "100000"))
    }

    func testNumericInputAcceptsLocalizedDecimalDigitsAndPreservesLimits() {
        for input in ["٢١", "۲۱", "२१", "২১", "๒๑", "２１"] {
            XCTAssertEqual(normalizedDecimalDigits(input, limit: 2), "21", input)
        }
        XCTAssertEqual(normalizedDecimalDigits("a٠１२३x٤५", limit: 4), "0123")
        XCTAssertEqual(normalizedDecimalDigits("²Ⅳ①1️⃣⅕", limit: 5), "")
        XCTAssertEqual(normalizedDecimalDigits("123", limit: 0), "")
        XCTAssertEqual(normalizedDecimalDigits("123", limit: -1), "")

        XCTAssertEqual(UnoTargetScorePolicy.sanitizedInput("٨٥٠"), "850")
        XCTAssertEqual(UnoTargetScorePolicy.sanitizedInput("１２３４５６"), "12345")
        XCTAssertEqual(UnoTargetScorePolicy.customValue(from: "८५०"), 850)
        XCTAssertNil(UnoTargetScorePolicy.customValue(from: "8a50"))
        XCTAssertNil(UnoTargetScorePolicy.customValue(from: "١٠٠٠٠٠"))
    }

    func testFootball31SetupUsesFixedElevenAsideDefaultAndConfigurableFiveAsideRange() {
        var elevenAside = SportsSetupDraft()
        elevenAside.initialize(
            gameType: .football,
            initialSetup: nil,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )
        XCTAssertEqual(elevenAside.footballHalfLengthSeconds, 45 * 60)

        var fiveAside = SportsSetupDraft()
        fiveAside.initialize(
            gameType: .football5v5,
            initialSetup: nil,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )
        XCTAssertEqual(fiveAside.footballHalfLengthSeconds, 20 * 60)

        var outOfRange = SportsSetupResult(team1Name: "A", team2Name: "B")
        outOfRange.footballHalfLengthSeconds = 91 * 60
        fiveAside.initialize(
            gameType: .football5v5,
            initialSetup: outOfRange,
            initialMaxSets: nil,
            initialPointsPerSet: nil,
            initialTieBreakPoints: nil
        )
        XCTAssertEqual(fiveAside.footballHalfLengthSeconds, 90 * 60)
    }

    func testOfficialTeamAndSideDefaultParticipantNames() {
        assertDefaultParticipantPair(.basketball, "team_a", "team_b")
        assertDefaultParticipantPair(.threeBasketball, "team_a", "team_b")
        assertDefaultParticipantPair(.volleyball, "team_a", "team_b")
        assertDefaultParticipantPair(.beachVolleyball, "team_a", "team_b")
        assertDefaultParticipantPair(.airVolleyball, "team_a", "team_b")
        assertDefaultParticipantPair(.football, "team_home", "team_away")
        assertDefaultParticipantPair(.boxing, "watch_team_red", "watch_team_blue")
        assertDefaultParticipantPair(.guandan, "team_a", "team_b")
        assertDefaultParticipantPair(.shengji, "team_a", "team_b")
        assertDefaultParticipantPair(.simpleScore, "watch_team_red", "watch_team_blue")
    }

    func testIndividualDefaultParticipantNamesDoNotUseTeamLabels() {
        assertDefaultParticipantPair(.archery, "archer_a", "archer_b")
        for gameType in [
            jifen.GameType.pingpong, .badminton, .tennis, .pickleball, .foosball,
            .billiards, .eightBall, .snooker
        ] {
            assertDefaultParticipantPair(gameType, "player_a", "player_b")
        }
    }

    func testDoublesDefaultParticipantNamesUseRedAndBlueMembers() {
        let expectedMembers = [
            NSLocalizedString("doubles_red_a", comment: ""),
            NSLocalizedString("doubles_red_b", comment: ""),
            NSLocalizedString("doubles_blue_a", comment: ""),
            NSLocalizedString("doubles_blue_b", comment: "")
        ]
        XCTAssertEqual(DefaultParticipantNames.doublesMembers, expectedMembers)

        for gameType in [jifen.GameType.pingpong, .badminton, .tennis, .pickleball] {
            let pair = DefaultParticipantNames.resolve(for: gameType, isSingles: false)
            XCTAssertEqual(pair.left, "\(expectedMembers[0]) / \(expectedMembers[1])")
            XCTAssertEqual(pair.right, "\(expectedMembers[2]) / \(expectedMembers[3])")
            XCTAssertEqual(pair.members, expectedMembers)
        }

        let foosball = DefaultParticipantNames.resolve(for: .foosball, isSingles: false)
        XCTAssertEqual(foosball.left, "\(expectedMembers[0])/\(expectedMembers[1])")
        XCTAssertEqual(foosball.right, "\(expectedMembers[2])/\(expectedMembers[3])")
        XCTAssertEqual(foosball.members, expectedMembers)
    }

    func testDoublesModeRoundTripPreservesCustomSecondMembers() {
        let preserved = DefaultParticipantNames.doublesMembersAfterModeSwitch(
            currentSideName: "Alice",
            existingFirst: "Alice",
            existingSecond: "Bob",
            singlesDefaultName: "Player A",
            configuredDefaultName: "Player A",
            defaultFirst: "Red A",
            defaultSecond: "Red B"
        )
        XCTAssertEqual(preserved, ParticipantMemberPair(first: "Alice", second: "Bob"))

        let reopenedDoublesSetup = DefaultParticipantNames.doublesMembersAfterModeSwitch(
            currentSideName: "Alice / Bob",
            existingFirst: "Alice",
            existingSecond: "Bob",
            singlesDefaultName: "Player A",
            configuredDefaultName: "Player A",
            defaultFirst: "Red A",
            defaultSecond: "Red B"
        )
        XCTAssertEqual(reopenedDoublesSetup, ParticipantMemberPair(first: "Alice", second: "Bob"))

        let renamedFirst = DefaultParticipantNames.doublesMembersAfterModeSwitch(
            currentSideName: "Alicia",
            existingFirst: "Alice",
            existingSecond: "Bob",
            singlesDefaultName: "Player A",
            configuredDefaultName: "Player A",
            defaultFirst: "Red A",
            defaultSecond: "Red B"
        )
        XCTAssertEqual(renamedFirst, ParticipantMemberPair(first: "Alicia", second: "Bob"))

        let systemDefaults = DefaultParticipantNames.doublesMembersAfterModeSwitch(
            currentSideName: "Player A",
            existingFirst: "Red A",
            existingSecond: "Red B",
            singlesDefaultName: "Player A",
            configuredDefaultName: "Player A",
            defaultFirst: "Red A",
            defaultSecond: "Red B"
        )
        XCTAssertEqual(systemDefaults, ParticipantMemberPair(first: "Red A", second: "Red B"))

        let firstDoublesSwitch = DefaultParticipantNames.doublesMembersAfterModeSwitch(
            currentSideName: "Alice",
            existingFirst: "Alice",
            existingSecond: "",
            singlesDefaultName: "Player A",
            configuredDefaultName: "Player A",
            defaultFirst: "Red A",
            defaultSecond: "Red B"
        )
        XCTAssertEqual(firstDoublesSwitch, ParticipantMemberPair(first: "Alice", second: "Red B"))
    }

    func testBoardAndNumberedProjectsKeepExistingDefaultConventions() {
        assertDefaultParticipantPair(.nineBall, "player1_name", "player2_name")
        assertDefaultParticipantPair(.doudizhu, "player1_name", "player2_name")
        assertDefaultParticipantPair(.uno, "player1_name", "player2_name")
        assertDefaultParticipantPair(.multiScoreboard, "player1_name", "player2_name")
        assertDefaultParticipantPair(.go, "timer_black_player", "timer_white_player")
        assertDefaultParticipantPair(.xiangqi, "timer_red_player", "timer_black_player")
        assertDefaultParticipantPair(.chess, "timer_white_player", "timer_black_player")
        assertDefaultParticipantPair(.checkers, "timer_red_player", "timer_black_player")
        assertDefaultParticipantPair(.counter, "watch_team_red", "watch_team_blue")
        assertDefaultParticipantPair(.stopwatch, "watch_team_red", "watch_team_blue")
    }

    func testEveryGameTypeResolvesToNonEmptyDefaultParticipantNames() {
        for gameType in jifen.GameType.allCases {
            let pair = DefaultParticipantNames.resolve(for: gameType)
            XCTAssertFalse(pair.left.isEmpty, "\(gameType) left default is empty")
            XCTAssertFalse(pair.right.isEmpty, "\(gameType) right default is empty")
        }
    }

    func testNewDefaultParticipantNamesAreNotSavedAsCommonNames() async {
        let suite = "DefaultParticipantNamesTests.\(UUID().uuidString)"
        let defaults = try! XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let manager = CommonNamesManager(userDefaults: defaults)

        for name in [
            "Team A", "Team B", "Player A", "Player B", "Archer A", "Archer B",
            "Red A", "Red B", "Blue A", "Blue B", "A队", "B队", "射手A", "射手B"
        ] {
            await manager.saveNameIfNeeded(name, .player)
        }

        XCTAssertEqual(manager.getNames(type: .player), [])
    }

    func testRecordDetailAndShareCardsShowProjectName() {
        let projects: [jifen.GameType] = [
            .doudizhu, .guandan, .shengji, .uno, .basketballTraining, .footballShootingTraining,
            .billiards, .snooker, .eightBall, .nineBall, .go, .xiangqi, .chess, .checkers,
            .basketball, .tennis, .boxing, .multiScoreboard, .simpleScore
        ]
        for gameType in projects {
            let record = ScoreboardRecord(
                id: gameType.rawValue, gameType: gameType, startTime: Date(),
                team1Name: "A", team2Name: "B", team1FinalScore: 1, team2FinalScore: 0,
                totalScoreChanges: 1
            )
            for forShare in [false, true] {
                let card = RecordOverviewContentView(record: record, forShare: forShare)
                XCTAssertEqual(card.overviewTitle, gameType.displayName, "\(gameType), forShare=\(forShare)")
            }
        }
    }

    private func assertDefaultParticipantPair(
        _ gameType: jifen.GameType,
        _ leftKey: String,
        _ rightKey: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let pair = DefaultParticipantNames.resolve(for: gameType)
        XCTAssertEqual(pair.left, NSLocalizedString(leftKey, comment: ""), file: file, line: line)
        XCTAssertEqual(pair.right, NSLocalizedString(rightKey, comment: ""), file: file, line: line)
    }

    func testRecordsFilterSheetRendersRecordTypeSegmentWithoutOuterCardBackground() throws {
        func findSegmentedControl(in view: UIView) -> UISegmentedControl? {
            if let control = view as? UISegmentedControl { return control }
            for subview in view.subviews {
                if let match = findSegmentedControl(in: subview) { return match }
            }
            return nil
        }

        let size = CGSize(width: 402, height: 620)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = .light
        window.frame = CGRect(origin: .zero, size: size)
        let hosting = UIHostingController(rootView: RecordsTab().recordsFilterSheet.environment(\.colorScheme, .light))
        window.rootViewController = hosting
        window.makeKeyAndVisible()
        hosting.view.frame = window.bounds
        hosting.view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        defer {
            window.rootViewController = nil
            window.isHidden = true
        }

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            hosting.view.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        if let outputPath = ProcessInfo.processInfo.environment["TEST_RECORDS_FILTER_SNAPSHOT_PATH"],
           !outputPath.isEmpty,
           let pngData = image.pngData() {
            try pngData.write(to: URL(fileURLWithPath: outputPath))
        }

        let segmentedControl = try XCTUnwrap(findSegmentedControl(in: hosting.view))
        XCTAssertEqual(segmentedControl.numberOfSegments, 3)
        let segmentFrame = segmentedControl.convert(segmentedControl.bounds, to: hosting.view)
        XCTAssertGreaterThanOrEqual(segmentFrame.height, 28)
        XCTAssertGreaterThanOrEqual(segmentFrame.width, 340)

        let cgImage = try XCTUnwrap(image.cgImage)
        let width = cgImage.width
        let height = cgImage.height
        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: height * bytesPerRow)
        let context = try XCTUnwrap(CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let corners = [
            (Int(segmentFrame.minX + 1), Int(segmentFrame.minY + 1)),
            (Int(segmentFrame.maxX - 2), Int(segmentFrame.minY + 1)),
            (Int(segmentFrame.minX + 1), Int(segmentFrame.maxY - 2)),
            (Int(segmentFrame.maxX - 2), Int(segmentFrame.maxY - 2)),
        ]
        for (x, y) in corners {
            let clampedX = max(0, min(width - 1, x))
            let clampedY = max(0, min(height - 1, y))
            let offset = (clampedY * width + clampedX) * 4
            let r = Int(buffer[offset])
            let g = Int(buffer[offset + 1])
            let b = Int(buffer[offset + 2])
            XCTAssertGreaterThanOrEqual(r, 252, "Expected pure white surface outside segment capsule at (\(clampedX), \(clampedY)), got (\(r), \(g), \(b))")
            XCTAssertGreaterThanOrEqual(g, 252, "Expected pure white surface outside segment capsule at (\(clampedX), \(clampedY)), got (\(r), \(g), \(b))")
            XCTAssertGreaterThanOrEqual(b, 252, "Expected pure white surface outside segment capsule at (\(clampedX), \(clampedY)), got (\(r), \(g), \(b))")
        }
    }

    func testSetupDialogHeaderMetricsAndRendering() throws {
        XCTAssertEqual(SetupDialogHeaderMetrics.height, 56)
        XCTAssertEqual(SetupDialogHeaderMetrics.iconSize, 24)
        XCTAssertEqual(SetupDialogHeaderMetrics.iconArtworkSize, 30)
        XCTAssertGreaterThan(SetupDialogHeaderMetrics.iconArtworkSize, SetupDialogHeaderMetrics.iconSize)
        XCTAssertLessThanOrEqual(SetupDialogHeaderMetrics.iconArtworkSize, SetupDialogHeaderMetrics.height)
        XCTAssertEqual(SetupDialogHeaderMetrics.contentVerticalPadding, 16)
        XCTAssertEqual(SetupDialogFieldMetrics.labelGap, 8)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let watchLink = PhoneWatchLinkService(
            transport: FakeWatchLinkTransport(),
            contextStore: InMemoryLinkDataStore(),
            outboxStore: InMemoryLinkDataStore()
        )
        let snapshotDir = ProcessInfo.processInfo.environment["TEST_SETUP_DIALOG_SNAPSHOT_DIR"]

        func renderSetupDialog<Content: View>(
            name: String,
            size: CGSize,
            @ViewBuilder dialog: @escaping (_ maxHeight: CGFloat) -> Content
        ) throws {
            let rootView = CenteredSetupDialogContainer(onBackdropTap: {}) { maximum in
                dialog(maximum)
            }
            .environment(watchLink)
            .environment(SessionStore())
            .environment(\.colorScheme, .light)
            .frame(width: size.width, height: size.height)

            let window = UIWindow(windowScene: scene)
            window.overrideUserInterfaceStyle = .light
            window.frame = CGRect(origin: .zero, size: size)
            let hosting = UIHostingController(rootView: rootView)
            window.rootViewController = hosting
            window.makeKeyAndVisible()
            hosting.view.frame = window.bounds
            hosting.view.layoutIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            defer {
                window.rootViewController = nil
                window.isHidden = true
            }

            let image = UIGraphicsImageRenderer(size: size).image { _ in
                hosting.view.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let pngData = try XCTUnwrap(image.pngData())
            XCTAssertGreaterThan(pngData.count, 10_000, "Expected non-empty render for \(name)")

            if let snapshotDir, !snapshotDir.isEmpty {
                let outputURL = URL(fileURLWithPath: snapshotDir).appendingPathComponent("\(name).png")
                try pngData.write(to: outputURL)
            }
        }

        let phoneSize = CGSize(width: 393, height: 852)
        let compactSize = CGSize(width: 320, height: 667)

        for gameType in [jifen.GameType.pickleball, .foosball, .badminton, .pingpong, .snooker] {
            let defaults = DefaultParticipantNames.resolve(for: gameType)
            try renderSetupDialog(name: "\(gameType.rawValue)_393", size: phoneSize) { maximum in
                SportsSetupDialogView(
                    gameType: gameType,
                    defaultTeam1Name: defaults.left,
                    defaultTeam2Name: defaults.right,
                    maxDialogHeight: maximum
                )
            }
        }

        try renderSetupDialog(name: "multi_score_393", size: phoneSize) { maximum in
            MultiScoreSetupDialogView(
                gameType: .multiScoreboard,
                defaultPlayerCount: 4,
                titleEmoji: jifen.GameType.multiScoreboard.icon,
                titleKey: "game_multi_scoreboard",
                titleFallback: jifen.GameType.multiScoreboard.displayName,
                maxDialogHeight: maximum
            )
        }

        try renderSetupDialog(name: "nine_ball_393", size: phoneSize) { maximum in
            NineBallSetupDialogView(maxDialogHeight: maximum, onConfirm: { _ in })
        }

        try renderSetupDialog(name: "nine_ball_320", size: compactSize) { maximum in
            NineBallSetupDialogView(maxDialogHeight: maximum, onConfirm: { _ in })
        }

        try renderSetupDialog(name: "football_training_320", size: compactSize) { maximum in
            FootballShootingSetupDialogView(maxDialogHeight: maximum)
        }

        try renderSetupDialog(name: "shot_training_393", size: phoneSize) { maximum in
            ShotTrainingSetupDialogView(maxDialogHeight: maximum)
        }
    }

    func testCardGamesOrderCoversAllChineseVariantsAndInternationalLanguages() {
        let chinese: [jifen.GameType] = [.doudizhu, .guandan, .shengji, .uno]
        let chineseLocales = [
            "zh", "zh-Hans", "zh-Hans-CN", "zh-Hans-SG", "zh-CN", "zh_CN",
            "zh-Hant", "zh-Hant-TW", "zh-Hant-HK", "zh-Hant-MO",
            "zh-TW", "zh-HK", "zh-MO", "zh_TW", "zh_HK", "zh_MO"
        ]
        for locale in chineseLocales {
            XCTAssertEqual(GameCatalog.cardGameOrder(for: locale), chinese, locale)
            XCTAssertEqual(
                GameCatalog.scoreTabItems(in: .cardGames, localization: locale).map(\.gameType),
                chinese,
                locale
            )
            let quickStart = GameCatalog.selectableScoreboardGameTypes(localization: locale)
            XCTAssertEqual(quickStart.filter(chinese.contains), chinese, locale)
            XCTAssertEqual(QuickStartConfig.selectableGameTypes(for: locale).filter(chinese.contains), chinese, locale)
        }

        let international: [jifen.GameType] = [.uno, .doudizhu, .guandan, .shengji]
        let internationalLocales = [
            "en", "en-US", "en-GB", "ja", "ja-JP", "ko", "ko-KR",
            "fr", "fr-CA", "de", "es-ES", "es-MX", "pt-BR", "pt-PT",
            "ru", "uk", "ar", "he", "hi", "th", "vi", "id", "ms", "tr"
        ]
        for locale in internationalLocales {
            XCTAssertEqual(GameCatalog.cardGameOrder(for: locale), international, locale)
            XCTAssertEqual(
                GameCatalog.scoreTabItems(in: .cardGames, localization: locale).map(\.gameType),
                international,
                locale
            )
            let quickStart = GameCatalog.selectableScoreboardGameTypes(localization: locale)
            XCTAssertEqual(quickStart.filter(international.contains), international, locale)
            XCTAssertEqual(QuickStartConfig.selectableGameTypes(for: locale).filter(international.contains), international, locale)
        }
    }

    func testPersistedQuickStartCustomOrderIsPreservedAcrossCatalogOrdering() async throws {
        let suite = "QuickStartOrderTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let custom = QuickStartConfig(primarySport: .uno, secondarySport: .doudizhu, tertiarySport: .shengji)
        let manager = QuickStartConfigManager(userDefaults: defaults, localization: "zh-Hans")
        try await manager.setSports(primary: .uno, secondary: .doudizhu, tertiary: .shengji)
        let stored = try XCTUnwrap(defaults.data(forKey: "quickStartConfig"))
        let decoded = try JSONDecoder().decode(QuickStartConfig.self, from: stored)
        XCTAssertEqual(decoded, custom)
        XCTAssertEqual(manager.quickStartConfig, custom)

        let reloadedZh = QuickStartConfigManager(userDefaults: defaults, localization: "zh-Hans")
        XCTAssertEqual(reloadedZh.quickStartConfig, custom)
        let reloadedEn = QuickStartConfigManager(userDefaults: defaults, localization: "en")
        XCTAssertEqual(reloadedEn.quickStartConfig, custom, "A persisted custom order must not be reordered by display language")

        let zhDefaults = QuickStartConfig.defaults(for: "zh-Hans")
        XCTAssertEqual(zhDefaults.primarySport, .basketball)
        XCTAssertEqual(zhDefaults.secondarySport, .badminton)
        let enDefaults = QuickStartConfig.defaults(for: "en")
        XCTAssertEqual(enDefaults.primarySport, .basketball)
        XCTAssertEqual(enDefaults.secondarySport, .tennis)
    }

    func testCardGameDefaultSeatsAndVipLabelsStayLocalized() {
        assertDefaultParticipantPair(.doudizhu, "player1_name", "player2_name")
        assertDefaultParticipantPair(.uno, "player1_name", "player2_name")
        assertDefaultParticipantPair(.guandan, "team_a", "team_b")
        assertDefaultParticipantPair(.shengji, "team_a", "team_b")
        XCTAssertEqual(restoredDoudizhuName("adam", seat: 0), "adam", "Preserve case-sensitive custom names")
        XCTAssertEqual(restoredDoudizhuName("Adam", seat: 0), NSLocalizedString("doudizhu_player_adam", comment: ""))
        XCTAssertEqual(restoredDoudizhuName("custom-seat", seat: 0), "custom-seat")
        for key in ["nshot_member", "nine_ball_vip_unlimited", "match_trial_upgrade_vip"] {
            let value = NSLocalizedString(key, comment: "")
            XCTAssertFalse(value.isEmpty, key)
            XCTAssertNotEqual(value, key, "Missing localization for \(key)")
        }
    }
}

final class NineBallFourPortraitLayoutTests: XCTestCase {
    func testFourPortraitBarHeightFollowsButtonPlusInsetsFormula() {
        // 48 按钮 + 12 上间距 + max(12, 底部安全区)：对齐鸿蒙 fourPortraitBar，替代旧 106 高实现。
        XCTAssertEqual(Theme.NineBall.fourPortraitBarHeight(bottomSafeInset: 0), 72)
        XCTAssertEqual(Theme.NineBall.fourPortraitBarHeight(bottomSafeInset: 12), 72)
        XCTAssertEqual(Theme.NineBall.fourPortraitBarHeight(bottomSafeInset: 24), 84)
        XCTAssertEqual(Theme.NineBall.fourPortraitBarHeight(bottomSafeInset: 34), 94)
        XCTAssertEqual(Theme.NineBall.fourPortraitProgressReserve, 28)
    }

    func testStatGridTitlesUseDedicatedKeysWithoutChangingDialogTitles() {
        XCTAssertEqual(NineBallChaseKind.bigGold.gridTitleKey, "nine_grid_big_gold")
        XCTAssertEqual(NineBallChaseKind.smallGold.gridTitleKey, "nine_grid_small_gold")
        XCTAssertEqual(NineBallChaseKind.goldenNine.gridTitleKey, "nine_grid_golden")
        XCTAssertEqual(NineBallChaseKind.normalWin.gridTitleKey, "nine_grid_normal")
        XCTAssertEqual(NineBallChaseKind.ballInHand.gridTitleKey, "nine_grid_ball_in_hand")
        XCTAssertEqual(NineBallChaseKind.foul.gridTitleKey, "nine_ball_foul")
        XCTAssertEqual(NineBallChaseKind.handoff.gridTitleKey, "nine_ball_handoff")
        XCTAssertEqual(NineBallChaseKind.normalWin.chaseTitle, NSLocalizedString("nine_ball_normal_win", value: "", comment: ""))
    }

    func testFourPortraitStatMetricsScaleByPanelHeight() {
        let ultraShort = NineBallFourPortraitStatMetrics.resolve(panelHeight: 200)
        XCTAssertEqual(ultraShort.barHeight, 56)
        XCTAssertEqual(ultraShort.labelFont, 10)
        XCTAssertEqual(ultraShort.labelMinScale, 0.8)
        XCTAssertEqual(ultraShort.valueFont, 13)
        XCTAssertEqual(ultraShort.nameTopExtra, 2)

        let compact = NineBallFourPortraitStatMetrics.resolve(panelHeight: 240)
        XCTAssertEqual(compact.barHeight, 68)
        XCTAssertEqual(compact.labelFont, 13)
        XCTAssertEqual(compact.valueFont, 16)

        let regular = NineBallFourPortraitStatMetrics.resolve(panelHeight: 300)
        XCTAssertEqual(regular.barHeight, 85)
        XCTAssertEqual(regular.labelFont, 13)
        XCTAssertEqual(regular.valueFont, 16)
    }
}
