import CoreGraphics
import ScoreCore
@testable import jifen
import XCTest

@MainActor
final class ScoreboardUsageHintTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "ScoreboardUsageHintTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testCatalogAndDoublesCoverEveryExactScoreboardType() {
        XCTAssertEqual(GameCatalog.scoreboardItems.count, 31)

        let baseTypes = GameCatalog.scoreboardItems.compactMap {
            ScoreboardUsageHintDescriptor.resolve(gameType: $0.gameType, setup: nil)?.gameType
        }
        let doublesTypes = singlesDoublesFamilies.compactMap { family in
            var setup = SportsSetupResult(team1Name: "A", team2Name: "B")
            setup.isSingles = false
            return ScoreboardUsageHintDescriptor.resolve(
                gameType: family.appType,
                setup: setup
            )?.gameType
        }
        // 麻将由地区入口单独插入，不在固定的 31 个目录项里。
        let mahjong = ScoreboardUsageHintDescriptor.resolve(gameType: .mahjong, setup: nil)
        XCTAssertEqual(mahjong?.localizationKey, "mahjong_instructions_body")
        let covered = Set(baseTypes + doublesTypes + [mahjong?.gameType].compactMap { $0 })

        XCTAssertEqual(covered.count, 37)
        XCTAssertEqual(covered, Set(ScoreCore.GameType.allCases))
    }

    func testEveryExactTypeHasUniqueCopyAndPermanentStorageKey() {
        let store = ScoreboardUsageHintStore(defaults: defaults)
        let descriptors = ScoreCore.GameType.allCases.map(ScoreboardUsageHintDescriptor.init)

        XCTAssertEqual(Set(descriptors.map(\.localizationKey)).count, descriptors.count)
        XCTAssertEqual(Set(descriptors.map(store.key)).count, descriptors.count)
        XCTAssertTrue(descriptors.allSatisfy {
            store.key(for: $0).hasPrefix("scoreboard_usage_hint_shown_once_")
        })
        for descriptor in descriptors {
            XCTAssertFalse(descriptor.localizedMessage.isEmpty)
            XCTAssertNotEqual(descriptor.localizedMessage, descriptor.localizationKey)
        }
    }

    func testEverySinglesAndDoublesFamilyUsesIndependentCopyAndShownFlag() throws {
        let store = ScoreboardUsageHintStore(defaults: defaults)

        for family in singlesDoublesFamilies {
            var setup = SportsSetupResult(team1Name: "A", team2Name: "B")
            setup.isSingles = true
            let singles = try XCTUnwrap(ScoreboardUsageHintDescriptor.resolve(
                gameType: family.appType,
                setup: setup
            ))

            setup.isSingles = false
            let doubles = try XCTUnwrap(ScoreboardUsageHintDescriptor.resolve(
                gameType: family.appType,
                setup: setup
            ))

            XCTAssertEqual(singles.gameType, family.singlesType)
            XCTAssertEqual(doubles.gameType, family.doublesType)
            XCTAssertNotEqual(singles.localizationKey, doubles.localizationKey)
            XCTAssertNotEqual(store.key(for: singles), store.key(for: doubles))

            store.markShown(singles)
            XCTAssertTrue(store.hasShown(singles))
            XCTAssertFalse(store.hasShown(doubles))
        }
    }

    func testLegacyExactVariantFlagStillSuppressesThatVariantAfterUpgrade() throws {
        let store = ScoreboardUsageHintStore(defaults: defaults)
        var setup = SportsSetupResult(team1Name: "A", team2Name: "B")
        setup.isSingles = false
        let doubles = try XCTUnwrap(ScoreboardUsageHintDescriptor.resolve(
            gameType: .tennis,
            setup: setup
        ))
        defaults.set(
            true,
            forKey: "scoreboard_usage_hint_shown_v1_\(ScoreCore.GameType.tennisDoubles.rawValue)"
        )

        XCTAssertTrue(store.hasShown(doubles))
    }

    func testExactResumeTypeOverridesCollapsedFamilyAndSetup() throws {
        var setup = SportsSetupResult(team1Name: "A", team2Name: "B")
        setup.isSingles = true

        let descriptor = try XCTUnwrap(ScoreboardUsageHintDescriptor.resolve(
            gameType: .tennis,
            setup: setup,
            exactGameType: .tennisDoubles
        ))

        XCTAssertEqual(descriptor.gameType, .tennisDoubles)
    }

    func testCoordinatorOnlyAutoPresentsUntilEitherDismissActionMarksShown() {
        let descriptor = ScoreboardUsageHintDescriptor(gameType: .basketball)
        let store = ScoreboardUsageHintStore(defaults: defaults)
        let coordinator = ScoreboardUsageHintCoordinator(descriptor: descriptor, store: store)

        coordinator.presentAutomaticallyIfNeeded()
        XCTAssertTrue(coordinator.isPresented)

        coordinator.dismissAndMarkShown()
        XCTAssertFalse(coordinator.isPresented)
        XCTAssertTrue(store.hasShown(descriptor))

        coordinator.presentAutomaticallyIfNeeded()
        XCTAssertFalse(coordinator.isPresented)

        coordinator.presentFromMenu()
        XCTAssertTrue(coordinator.isPresented)
        coordinator.dismissAndMarkShown()
        XCTAssertFalse(coordinator.isPresented)
    }

    func testAutomaticPresentationPolicyExcludesRecordReplayAndWatchLinkedStarts() {
        XCTAssertTrue(ScoreboardUsageHintAutomaticPresentationPolicy.allows(
            requested: true,
            setup: nil
        ))
        XCTAssertFalse(ScoreboardUsageHintAutomaticPresentationPolicy.allows(
            requested: false,
            setup: nil
        ))

        var watchSetup = SportsSetupResult(team1Name: "A", team2Name: "B")
        watchSetup.startOnWatch = true
        XCTAssertFalse(ScoreboardUsageHintAutomaticPresentationPolicy.allows(
            requested: true,
            setup: watchSetup
        ))

        watchSetup.startOnWatch = false
        watchSetup.linkedWatchSessionId = UUID()
        XCTAssertFalse(ScoreboardUsageHintAutomaticPresentationPolicy.allows(
            requested: true,
            setup: watchSetup
        ))
    }

    func testUsageHintMenuActionRemainsAvailableWhileWatchScoringIsLocked() {
        XCTAssertTrue(ScoreboardMenuActionPolicy.isAllowedWhileScoringLocked("usageHint"))
    }

    func testDialogTypographyKeepsReadablePhoneBodyAndRoomierPadLayout() {
        let phone = ScoreboardUsageHintDialogMetrics.resolve(
            isPad: false,
            compactHeight: false
        )
        let pad = ScoreboardUsageHintDialogMetrics.resolve(
            isPad: true,
            compactHeight: false
        )

        XCTAssertEqual(phone.titleFontSize, 20)
        XCTAssertEqual(phone.bodyFontSize, 17)
        XCTAssertEqual(phone.bodyLineSpacing, 4)
        XCTAssertEqual(phone.buttonFontSize, 16)
        XCTAssertEqual(phone.buttonHeight, 44)

        XCTAssertEqual(pad.titleFontSize, 24)
        XCTAssertEqual(pad.bodyFontSize, 19)
        XCTAssertEqual(pad.bodyLineSpacing, 7)
        XCTAssertEqual(pad.buttonFontSize, 18)
        XCTAssertEqual(pad.buttonHeight, 50)
        XCTAssertGreaterThan(pad.horizontalPadding, phone.horizontalPadding)
        XCTAssertGreaterThan(pad.verticalPadding, phone.verticalPadding)
    }

    func testCompactPhoneMatchesReadablePadBodyWithoutIncreasingButtonHeight() {
        let compactPhone = ScoreboardUsageHintDialogMetrics.resolve(
            isPad: false,
            compactHeight: true
        )
        let compactPad = ScoreboardUsageHintDialogMetrics.resolve(
            isPad: true,
            compactHeight: true
        )

        XCTAssertEqual(compactPhone.bodyFontSize, 17)
        XCTAssertEqual(compactPhone.bodyLineSpacing, 4)
        XCTAssertEqual(compactPad.bodyFontSize, compactPhone.bodyFontSize)
        XCTAssertEqual(compactPad.bodyLineSpacing, compactPhone.bodyLineSpacing)
        XCTAssertEqual(compactPad.buttonHeight, compactPhone.buttonHeight)
    }

    func testDoubleTapSubtractWhitelistMatchesAndroidTrueSource() {
        // 对齐安卓 supportsScoreboardDoubleTapSubtract：白名单逐项核对。
        let supported: Set<ScoreCore.GameType> = [
            .pingpong, .pingpongDoubles,
            .badminton, .badmintonDoubles, .shuttlecock, .squash,
            .volleyball, .beachVolleyball, .airVolleyball,
            .pickleball, .pickleballDoubles,
            .tennis, .tennisDoubles, .softTennis, .padel,
            .football, .football5v5,
            .foosball, .foosballDoubles,
            .billiards, .eightBall,
            .simpleScore, .multiScoreboard
        ]
        for type in ScoreCore.GameType.allCases {
            XCTAssertEqual(
                ScoreboardUsageHintHelper.supportsDoubleTapSubtract(type),
                supported.contains(type),
                "白名单不一致：\(type.rawValue)"
            )
        }
    }

    func testTouchGuardBlacklistIncludesMahjongAndCardBoards() {
        // 斗地主/掼蛋/升级/UNO/麻将/多分数板固定不启用防误触。
        let disabled: Set<ScoreCore.GameType> = [.doudizhu, .guandan, .shengji, .uno, .mahjong, .multiScoreboard]
        for type in ScoreCore.GameType.allCases {
            XCTAssertEqual(
                ScoreboardUsageHintHelper.disablesTouchGuard(type),
                disabled.contains(type),
                "防误触豁免不一致：\(type.rawValue)"
            )
        }
    }

    func testTouchGuardOffAllowsAnyLocation() {
        let size = CGSize(width: 400, height: 800)
        XCTAssertTrue(ScoreboardTouchGuard.isAllowed(
            location: CGPoint(x: 4, y: 4),
            panelSize: size,
            gameType: .pingpong,
            enabled: false
        ))
        XCTAssertTrue(ScoreboardTouchGuard.isAllowed(
            location: CGPoint(x: 399, y: 799),
            panelSize: size,
            gameType: .pingpong,
            enabled: false
        ))
    }

    func testTouchGuardCenterRegionGeometry() {
        // 400×800 → 可点区域应为居中 60%：x∈[80,320)、y∈[160,640)。
        let size = CGSize(width: 400, height: 800)
        let enabled = true
        XCTAssertTrue(ScoreboardTouchGuard.isAllowed(
            location: CGPoint(x: 200, y: 400),
            panelSize: size,
            gameType: .pingpong,
            enabled: enabled
        ))
        XCTAssertTrue(ScoreboardTouchGuard.isAllowed(
            location: CGPoint(x: 80, y: 160),
            panelSize: size,
            gameType: .pingpong,
            enabled: enabled
        ))
        XCTAssertFalse(ScoreboardTouchGuard.isAllowed(
            location: CGPoint(x: 79, y: 160),
            panelSize: size,
            gameType: .pingpong,
            enabled: enabled
        ))
        XCTAssertFalse(ScoreboardTouchGuard.isAllowed(
            location: CGPoint(x: 200, y: 159),
            panelSize: size,
            gameType: .pingpong,
            enabled: enabled
        ))
        XCTAssertFalse(ScoreboardTouchGuard.isAllowed(
            location: CGPoint(x: 5, y: 700),
            panelSize: size,
            gameType: .pingpong,
            enabled: enabled
        ))
    }

    func testTouchGuardBlacklistIgnoresLocationEvenWhenEnabled() {
        let size = CGSize(width: 400, height: 800)
        for type in [ScoreCore.GameType.guandan, .shengji, .doudizhu, .uno, .multiScoreboard] {
            XCTAssertTrue(ScoreboardTouchGuard.isAllowed(
                location: CGPoint(x: 5, y: 700),
                panelSize: size,
                gameType: type,
                enabled: true
            ), "黑名单项目仍被防误触拦截：\(type.rawValue)")
        }
    }

    private var singlesDoublesFamilies: [(
        appType: jifen.GameType,
        singlesType: ScoreCore.GameType,
        doublesType: ScoreCore.GameType
    )] {
        [
            (.pingpong, .pingpong, .pingpongDoubles),
            (.badminton, .badminton, .badmintonDoubles),
            (.tennis, .tennis, .tennisDoubles),
            (.pickleball, .pickleball, .pickleballDoubles),
            (.foosball, .foosball, .foosballDoubles)
        ]
    }
}

extension ScoreboardUsageHintTests {
    func testGuideCatalogRespectsGameAndOptionalGestures() throws {
        let counts: [(ScoreCore.GameType, Int)] = [
            (.badminton, 3), (.badmintonDoubles, 4),
            (.pingpong, 4), (.pingpongDoubles, 5),
            (.football, 3), (.football5v5, 4), (.billiards, 2), (.eightBall, 3),
            (.basketball, 6), (.threeBasketball, 6)
        ]
        for (game, count) in counts {
            let pages = try XCTUnwrap(UsageHintAnimatedPages.pages(game: game, doubleTap: false, guardEnabled: false))
            XCTAssertEqual(pages.count, count)
            XCTAssertEqual(UsageHintAnimatedPages.pages(game: game, doubleTap: true, guardEnabled: true)?.count,
                           count + (game == .basketball || game == .threeBasketball ? 0 : 2))
            XCTAssertTrue(pages.allSatisfy { $0.animation.game == game })
        }
    }

    func testPoolGuideFollowsBoardAndHasIndependentFirstVisit() throws {
        typealias Descriptor = ScoreboardUsageHintDescriptor
        typealias Guide = Descriptor.PoolGuide
        let store = ScoreboardUsageHintStore(defaults: defaults)
        let race = Descriptor(gameType: .eightBall)
        let scores = Descriptor(gameType: .nineBall)
        store.markShown(race)
        store.markShown(scores)
        XCTAssertNotNil(UsageHintAnimatedPages.pages(for: race))
        XCTAssertNil(UsageHintAnimatedPages.pages(for: scores))
        XCTAssertNil(Guide.eight(.race, rules: .standard))
        XCTAssertEqual(Guide.eight(.rotation, rules: .standard), .rotation)
        XCTAssertEqual(Guide.eight(.three, rules: .init(five: false)), .suits)
        XCTAssertEqual(Guide.eight(.three, rules: .init(randomGroups: false)), .five)
        XCTAssertEqual(Guide.eight(.three, rules: .init(randomGroups: true)), .randomFive)
        XCTAssertEqual(Guide.nine(version: 1, config: .init(), hasTable: false), .classic)
        XCTAssertEqual(Guide.nine(version: 3, config: .init(ruleFamily: .tournament), hasTable: false), .tournament)
        XCTAssertNil(Guide.nine(version: 3, config: .init(), hasTable: false))
        XCTAssertEqual(Guide.nine(version: 3, config: .init(), hasTable: true), .shots)
        for guide in Guide.allCases {
            let descriptor = Descriptor(poolGuide: guide)
            XCTAssertFalse(store.hasShown(descriptor))
            XCTAssertNil(UsageHintAnimatedPages.pages(for: descriptor))
            XCTAssertEqual(descriptor.hintLineLocalizationKeys, [descriptor.localizationKey])
            XCTAssertGreaterThanOrEqual(descriptor.hintLines.count, 3)
            store.markShown(descriptor)
        }
        var setup = SportsSetupResult(team1Name: "A", team2Name: "B")
        setup.billiardsMode = "rotation"
        XCTAssertEqual(Descriptor.resolve(gameType: .eightBall, setup: setup, exactGameType: .eightBall)?.poolGuide, .rotation)
    }

    func testTimedGuidesRespectScoringAndClockControls() throws {
        let three = try XCTUnwrap(UsageHintAnimatedPages.pages(game: .threeBasketball, doubleTap: true, guardEnabled: true))
        XCTAssertEqual(three.map(\.titleKey), ["hint_basket_clock", "hint_basket_score", "hint_basket_foul",
                                             "hint_basket_timeout", "hint_signals", "hint_basket_shot"])
        let score = three[1].animation
        XCTAssertEqual(HintFrameResolver.state(for: score, at: 4).left, 13)
        XCTAssertEqual(HintFrameResolver.state(for: score, at: 4).right, 12)
        XCTAssertEqual(HintFrameResolver.state(for: score, at: 6).right, 10)
        let timeout = three[3].animation
        XCTAssertEqual(timeout.beats[0].gesture, timeout.beats[1].gesture)
        XCTAssertEqual(three[5].animation.beats.count, 1)
        let five = try XCTUnwrap(UsageHintAnimatedPages.pages(game: .basketball, doubleTap: false, guardEnabled: false))
        XCTAssertEqual(five[5].animation.beats.count, 2)
        let futsal = try XCTUnwrap(UsageHintAnimatedPages.pages(game: .football5v5, doubleTap: false, guardEnabled: false))
        XCTAssertEqual(futsal.suffix(2).map(\.titleKey), ["hint_futsal_clock", "hint_signals"])
        XCTAssertTrue((three + five + futsal).allSatisfy {
            NSLocalizedString($0.titleKey, comment: "") != $0.titleKey
                && NSLocalizedString($0.captionKey!, comment: "") != $0.captionKey
        })
    }

    func testDoublesGuidePagesUseDedicatedCopyAndExistingOptionalPages() throws {
        let badminton = try XCTUnwrap(UsageHintAnimatedPages.pages(game: .badmintonDoubles, doubleTap: false, guardEnabled: false))
        XCTAssertEqual(badminton.map(\.titleKey), [
            "hint_score", "hint_adjust", "hint_badminton_flash", "hint_match_point"
        ])
        XCTAssertEqual(badminton.map(\.captionKey), [
            "hint_score_doubles", "hint_swipe", "hint_badminton_flash_body", "hint_badminton_win"
        ])

        let pingpong = try XCTUnwrap(UsageHintAnimatedPages.pages(game: .pingpongDoubles, doubleTap: false, guardEnabled: false))
        XCTAssertEqual(pingpong.map(\.titleKey), [
            "hint_score", "hint_adjust", "hint_doubles_serve", "hint_deuce", "hint_match_point"
        ])
        XCTAssertEqual(pingpong.map(\.captionKey), [
            "hint_score_doubles", "hint_swipe", "hint_doubles_serve_body", "hint_deuce_body", "hint_pingpong_win"
        ])

        let withExtras = try XCTUnwrap(UsageHintAnimatedPages.pages(game: .badmintonDoubles, doubleTap: true, guardEnabled: true))
        XCTAssertEqual(withExtras.map(\.titleKey), [
            "hint_score", "hint_adjust", "hint_double", "hint_guard", "hint_badminton_flash", "hint_match_point"
        ])
    }

    func testDoublesGuideFramesAnimateBadmintonFlashAndSeatSwap() throws {
        let pages = try XCTUnwrap(UsageHintAnimatedPages.pages(game: .badmintonDoubles, doubleTap: false, guardEnabled: false))
        let score = pages[0].animation
        let start = HintFrameResolver.state(for: score, at: 0)
        XCTAssertEqual(start.serving, .left)
        XCTAssertFalse(start.servingTop)
        XCTAssertFalse(start.leftSeatsSwapped)
        XCTAssertFalse(start.flashLeftTop)

        let flashing = HintFrameResolver.state(for: score, at: 1.3)
        XCTAssertEqual(flashing.left, 1)
        XCTAssertTrue(flashing.flashLeftTop)
        XCTAssertTrue(flashing.flashLeftBottom)
        XCTAssertFalse(flashing.leftSeatsSwapped)

        let swapped = HintFrameResolver.state(for: score, at: 2.0)
        XCTAssertTrue(swapped.leftSeatsSwapped)
        XCTAssertTrue(swapped.servingTop)
        XCTAssertEqual(swapped.serving, .left)
        XCTAssertFalse(swapped.flashLeftTop)

        let receiverScores = HintFrameResolver.state(for: score, at: 3.0)
        XCTAssertEqual(receiverScores.right, 1)
        XCTAssertEqual(receiverScores.serving, .right)
        XCTAssertFalse(receiverScores.servingTop)
        XCTAssertFalse(receiverScores.flashRightTop)
        XCTAssertTrue(receiverScores.flashRightBottom)

        let flashPage = HintFrameResolver.state(for: pages[2].animation, at: 2.7)
        XCTAssertTrue(flashPage.leftSeatsSwapped)
        XCTAssertTrue(flashPage.servingTop)
        let flashNewServer = HintFrameResolver.state(for: pages[2].animation, at: 5.2)
        XCTAssertEqual(flashNewServer.serving, .right)
        XCTAssertTrue(flashNewServer.flashRightBottom)
        XCTAssertFalse(flashNewServer.flashRightTop)
    }

    func testPingPongGuideFollowsSetupAndRestoredRules() throws {
        for (target, interval) in [(11, 2), (21, 2), (21, 5), (15, 2)] {
            for doubles in [false, true] {
                var setup = SportsSetupResult(team1Name: "A", team2Name: "B")
                setup.isSingles = !doubles
                setup.pointsPerSet = target
                setup.pingPongServeEveryFive = interval == 5
                let descriptor = try XCTUnwrap(ScoreboardUsageHintDescriptor.resolve(gameType: .pingpong, setup: setup))
                let pages = try XCTUnwrap(UsageHintAnimatedPages.pages(for: descriptor))
                let serve = try XCTUnwrap(pages.first { $0.titleKey == (doubles ? "hint_doubles_serve" : "hint_score") })
                XCTAssertTrue(serve.captionText.contains(String(interval)), serve.captionText)
                let scoring = try XCTUnwrap(pages.first { $0.titleKey == "hint_score" })
                XCTAssertEqual(HintFrameResolver.state(for: scoring.animation, at: 1.5).serving, interval == 5 ? .right : .left)
                XCTAssertEqual(HintFrameResolver.state(for: scoring.animation, at: 3).serving, .right)
                if doubles {
                    XCTAssertEqual(HintFrameResolver.state(for: serve.animation, at: 2).serving, .left)
                    XCTAssertEqual(HintFrameResolver.state(for: serve.animation, at: 5).serving, .right)
                }
                let deuce = try XCTUnwrap(pages.first { $0.titleKey == "hint_deuce" })
                let win = try XCTUnwrap(pages.first { $0.titleKey == "hint_match_point" })
                XCTAssertTrue(deuce.titleText.contains("\(target - 1)–\(target - 1)"), deuce.titleText)
                for page in [deuce, win] {
                    XCTAssertEqual(page.animation.initialLeft, target - 1)
                    XCTAssertEqual(page.animation.initialRight, target - 1)
                    XCTAssertTrue(page.captionText.contains("\(target - 1)–\(target - 1)"), page.captionText)
                }
                XCTAssertEqual(HintFrameResolver.state(for: deuce.animation, at: 2).serving, .right)
                XCTAssertEqual(HintFrameResolver.state(for: deuce.animation, at: 3).serving, .left)
                XCTAssertEqual(HintFrameResolver.state(for: win.animation, at: 3.6).left, target + 1)
                let resumed = ScoreboardUsageHintCoordinator(descriptor: .init(gameType: descriptor.gameType))
                resumed.usePingPongTarget(target, everyFive: interval == 5)
                XCTAssertEqual(resumed.descriptor, descriptor)
            }
        }
    }

    func testDoublesGuideFramesAnimatePingpongServeRotation() throws {
        let pages = try XCTUnwrap(UsageHintAnimatedPages.pages(game: .pingpongDoubles, doubleTap: false, guardEnabled: false))
        let score = pages[0].animation
        let start = HintFrameResolver.state(for: score, at: 0)
        XCTAssertEqual(start.left, 2)
        XCTAssertEqual(start.serving, .left)
        XCTAssertFalse(start.servingTop)

        let leftPoint = HintFrameResolver.state(for: score, at: 1.0)
        XCTAssertEqual(leftPoint.left, 3)
        XCTAssertEqual(leftPoint.serving, .left)
        let rightPoint = HintFrameResolver.state(for: score, at: 3.0)
        XCTAssertEqual(rightPoint.right, 3)
        XCTAssertEqual(rightPoint.serving, .right)
        XCTAssertFalse(rightPoint.servingTop)

        let servePage = pages[2].animation
        XCTAssertEqual(HintFrameResolver.state(for: servePage, at: 0).serving, .left)
        XCTAssertTrue(HintFrameResolver.state(for: servePage, at: 0).servingTop)
        XCTAssertEqual(HintFrameResolver.state(for: servePage, at: 2.0).serving, .left)
        let serveChanged = HintFrameResolver.state(for: servePage, at: 5.0)
        XCTAssertEqual(serveChanged.left, 1)
        XCTAssertEqual(serveChanged.right, 1)
        XCTAssertEqual(serveChanged.serving, .right)
        XCTAssertTrue(serveChanged.servingTop)

        let deucePage = pages[3].animation
        XCTAssertEqual(HintFrameResolver.state(for: deucePage, at: 0).serving, .left)
        XCTAssertFalse(HintFrameResolver.state(for: deucePage, at: 0).servingTop)
        XCTAssertEqual(HintFrameResolver.state(for: deucePage, at: 2.0).serving, .right)
        XCTAssertEqual(HintFrameResolver.state(for: deucePage, at: 3.0).serving, .left)
        XCTAssertTrue(HintFrameResolver.state(for: deucePage, at: 3.0).servingTop)
        XCTAssertEqual(HintFrameResolver.state(for: deucePage, at: 5.0).serving, .right)
        XCTAssertTrue(HintFrameResolver.state(for: deucePage, at: 5.0).servingTop)
    }

    func testGuideMatchPointsUndoAndReplay() throws {
        func frame(_ game: ScoreCore.GameType, _ index: Int, _ time: Double) throws -> HintFrameState {
            let pages = try XCTUnwrap(UsageHintAnimatedPages.pages(game: game, doubleTap: false, guardEnabled: false))
            return HintFrameResolver.state(for: pages[index].animation, at: time)
        }
        XCTAssertEqual(try frame(.badminton, 2, 4).setsLeft, 2)
        XCTAssertTrue(try frame(.pingpong, 3, 2).matchPoint)
        XCTAssertEqual(try frame(.pingpong, 3, 5).setsLeft, 3)
        XCTAssertEqual(try frame(.eightBall, 2, 4).left, 3)
        XCTAssertEqual(try frame(.basketball, 1, 4).left, 44)
        XCTAssertEqual(try frame(.basketball, 1, 6).left, 41)
        XCTAssertEqual(try frame(.basketball, 1, 0).left, 40)
    }
}
