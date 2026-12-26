import XCTest
@testable import jifen

final class OnboardingPurchaseFlowPolicyTests: XCTestCase {
    func testAuthenticatedPurchaseCompletesDirectly() {
        XCTAssertEqual(
            OnboardingPurchaseFlowPolicy.decide(isAuthenticated: true, entitlementActive: false),
            .completePaid
        )
        XCTAssertEqual(
            OnboardingPurchaseFlowPolicy.decide(isAuthenticated: true, entitlementActive: true),
            .completePaid
        )
    }

    func testGuestWithActiveLocalEntitlementIsPromptedToSignInAndLink() {
        XCTAssertEqual(
            OnboardingPurchaseFlowPolicy.decide(isAuthenticated: false, entitlementActive: true),
            .promptSignInLink
        )
    }

    func testGuestWithoutActiveEntitlementCompletesDirectly() {
        XCTAssertEqual(
            OnboardingPurchaseFlowPolicy.decide(isAuthenticated: false, entitlementActive: false),
            .completePaid
        )
    }

    func testRestoreWithoutRestoredEntitlementStaysOnPlanPage() {
        XCTAssertNil(
            OnboardingPurchaseFlowPolicy.restoreOutcome(isAuthenticated: false, entitlementActive: false)
        )
        XCTAssertNil(
            OnboardingPurchaseFlowPolicy.restoreOutcome(isAuthenticated: true, entitlementActive: false)
        )
    }

    func testGuestRestorePromptsSignInBindingInsteadOfSkipping() {
        XCTAssertEqual(
            OnboardingPurchaseFlowPolicy.restoreOutcome(isAuthenticated: false, entitlementActive: true),
            .promptSignInLink
        )
        XCTAssertEqual(
            OnboardingPurchaseFlowPolicy.restoreOutcome(isAuthenticated: true, entitlementActive: true),
            .completePaid
        )
    }
}

extension OnboardingPurchaseFlowPolicyTests {
    @MainActor
    func testPickerOrdersChineseSportsAndOmitsBasketballTraining() {
        let games = GameCatalog.newGameDialogGameTypes
        let featured: [GameType] = [.pingpong, .badminton, .basketball, .tennis, .pickleball,
                                    .football, .volleyball, .eightBall, .nineBall, .billiards]
        for language in ["zh-Hans", "zh-Hant"] {
            let ordered = FirstRunPolicy.orderedGames(games, localization: language)
            XCTAssertEqual(Array(ordered.prefix(featured.count)), featured)
            XCTAssertEqual(Set(ordered), Set(games).subtracting([.basketballTraining]))
            XCTAssertEqual(ordered.count, Set(ordered).count)
            let tail = ordered.drop(while: { $0 != .multiScoreboard }).prefix(5)
            XCTAssertEqual(Array(tail), [.multiScoreboard, .shuttlecock, .squash, .softTennis, .padel])
        }
        XCTAssertEqual(FirstRunPolicy.orderedGames(games, localization: "en"), games.filter { $0 != .basketballTraining })
    }

    func testPracticeRestartsWithOppositeOpeningServer() {
        for game in [GameType.pingpong, .volleyball, .airVolleyball, .beachVolleyball] {
            var match = PracticeMatch(game)
            for next in [1, 0] {
                let target = game == .pingpong ? 11 : (game == .volleyball ? 25 : 21)
                match.scores = [target - 1, 0]
                match.active = 0
                match.score(game, side: 0)
                XCTAssertEqual(match.active, next, game.rawValue)
            }
        }
    }

    func testSoftTennisPracticeOnlyRotatesEveryTwoPointsInFinalGame() {
        var match = PracticeMatch(.softTennis)
        match.score(.softTennis, side: 0)
        XCTAssertEqual(match.active, 0)
        match.score(.softTennis, side: 0)
        XCTAssertEqual(match.active, 1)
        match.sets = [3, 3]
        for _ in 0..<2 { match.score(.softTennis, side: 0) }
        XCTAssertEqual(match.active, 0)
        for _ in 0..<4 { match.score(.softTennis, side: 0) }
        XCTAssertEqual(match.scores, [6, 0])
        match.score(.softTennis, side: 0)
        XCTAssertEqual(match.sets, [4, 3])
    }

    func testPracticeBoardSpecificScoring() {
        var shots = PracticeMatch(.footballShootingTraining)
        XCTAssertEqual(shots.scores, [3, 7])
        shots.score(.footballShootingTraining, side: 1)
        XCTAssertEqual(shots.scores, [3, 8])
        var duel = PracticeMatch(.douniu)
        for _ in 0..<5 { duel.score(.douniu, side: 0, by: 2) }
        duel.score(.douniu, side: 1)
        XCTAssertEqual(duel.scores, [15, 4])

        var tennis = PracticeMatch(.tennis)
        XCTAssertEqual(tennis.active, 1)
        for _ in 0..<3 { tennis.score(.tennis, side: 0) }
        XCTAssertEqual(tennis.sets, [3, 1])
        XCTAssertEqual(tennis.active, 0)
        let previous = tennis
        tennis.score(.pickleball, side: 0)
        XCTAssertEqual(previous, tennis)
    }

    func testPracticeDealerAndLevelSettlement() {
        var tiers = PracticeMatch(.shengji)
        tiers.score(.shengji, side: 0, by: 0)
        XCTAssertEqual(tiers.dealer, 0)
        tiers.score(.shengji, side: 1, by: 0)
        XCTAssertEqual(tiers.dealer, 1)
        XCTAssertEqual(tiers.scores, [0, 0])
        tiers.score(.shengji, side: 1, by: 3)
        XCTAssertEqual(tiers.scores, [0, 3])

        var cards = PracticeMatch(.guandan)
        cards.score(.guandan, side: 0, by: 3)
        XCTAssertEqual(cards.scores, [3, 0])
        var race = PracticeMatch(.eightBall)
        for _ in 0..<6 { race.score(.eightBall, side: 0) }
        race.score(.eightBall, side: 1)
        XCTAssertEqual(race.scores, [5, 1])
    }

    func testPracticeScoringFamilies() {
        let targets: [(GameType, Int)] = [
            (.badminton, 21), (.pingpong, 11), (.volleyball, 25), (.airVolleyball, 21),
            (.beachVolleyball, 21), (.pickleball, 11), (.softTennis, 4), (.squash, 11),
            (.shuttlecock, 21), (.foosball, 5)
        ]
        for (game, target) in targets {
            var state = PracticeMatch(game)
            state.scores = [target - 1, target - 2]
            let initial = state.sets
            state.score(game, side: 0)
            XCTAssertEqual(state.scores, [0, 0], game.rawValue)
            XCTAssertEqual(state.sets?[0], (initial?[0] ?? 0) + 1, game.rawValue)
        }
        for game in [GameType.tennis, .padel] {
            var state = PracticeMatch(game)
            state.scores = [3, 3]
            state.score(game, side: 0)
            XCTAssertEqual(state.scores, [4, 3])
            state.score(game, side: 1)
            XCTAssertEqual(state.scores, [3, 3])
            state.score(game, side: 1)
            state.score(game, side: 1)
            XCTAssertEqual(state.sets, [2, 2])
        }
        for game in [GameType.go, .checkers, .xiangqi, .chess] {
            var state = PracticeMatch(game)
            let before = state
            state.score(game, side: 1)
            XCTAssertEqual(state, before)
            state.score(game, side: 0)
            XCTAssertEqual(state.active, 1)
            XCTAssertEqual(state.scores[0], before.scores[0] + (game == .go ? 0 : 10))
        }
        var archery = PracticeMatch(.archery)
        archery.score(.archery, side: 0, by: 10)
        archery.score(.archery, side: 1, by: 7)
        XCTAssertEqual(archery.sets, [4, 0])
        XCTAssertEqual(archery.scores, [0, 0])
        var cards = PracticeMatch(.doudizhu)
        cards.score(.doudizhu, side: 2)
        XCTAssertEqual(cards.scores, [10, 0, 50])
        var uno = PracticeMatch(.uno)
        uno.score(.uno, side: 1)
        XCTAssertEqual(uno.scores, [45, 75])
    }

    @MainActor
    func testOnboardingWatchSupportMatchesLinkedSports() {
        let supported: Set<GameType> = [.pingpong, .badminton, .pickleball, .shuttlecock, .volleyball,
                                        .beachVolleyball, .airVolleyball, .squash, .foosball, .tennis,
                                        .archery, .eightBall, .nineBall, .snooker, .football, .football5v5]
        for game in FirstRunPolicy.catalog {
            XCTAssertEqual(AppFeatureFlags.isWatchLinkSupportedProject(game), supported.contains(game), game.rawValue)
        }
    }

    func testPracticePickleballOnlyScoresOnServe() {
        var game = PracticeMatch(.pickleball)
        game.score(.pickleball, side: 1)
        XCTAssertEqual(game.scores, [6, 4])
        XCTAssertTrue(game.serveChanged)
        XCTAssertEqual(game.active, 1)
        game.score(.pickleball, side: 1)
        XCTAssertEqual(game.scores, [6, 5])
        XCTAssertFalse(game.serveChanged)
        game.score(.pickleball, side: 0)
        XCTAssertEqual(game.scores, [6, 5])
        XCTAssertEqual(game.active, 0)
        game.score(.pickleball, side: 0)
        XCTAssertEqual(game.scores, [7, 5])
        game.scores = [8, 10]
        game.score(.pickleball, side: 1)
        XCTAssertEqual(game.scores, [8, 10])
        game.score(.pickleball, side: 1)
        XCTAssertEqual(game.scores, [0, 0])
        XCTAssertEqual(game.active, 0)
    }

    @MainActor
    func testFirstTwoPicksBecomeDistinctQuickStarts() {
        let base = QuickStartConfig.defaults(for: "en")
        let slots = FirstRunPolicy.slots(for: [.tennis, .football, .basketball], base: base)
        XCTAssertEqual(Array(slots.prefix(2)), [.tennis, .football])
        XCTAssertEqual(Set(slots).count, slots.count)
    }
}
