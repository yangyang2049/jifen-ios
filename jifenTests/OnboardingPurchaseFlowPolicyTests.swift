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
            XCTAssertEqual(state.scores[0], before.scores[0] - 2)
        }
        var archery = PracticeMatch(.archery)
        archery.score(.archery, side: 0, by: 10)
        archery.score(.archery, side: 1, by: 7)
        XCTAssertEqual(archery.sets, [4, 1])
        XCTAssertEqual(archery.scores, [0, 0])
        var cards = PracticeMatch(.doudizhu)
        cards.score(.doudizhu, side: 2)
        XCTAssertEqual(cards.scores, [10, 0, 50])
        var uno = PracticeMatch(.uno)
        uno.score(.uno, side: 3)
        XCTAssertEqual(uno.scores, [15, 30, 45, 30])
    }

    @MainActor
    func testFirstTwoPicksBecomeDistinctQuickStarts() {
        let base = QuickStartConfig.defaults(for: "en")
        let slots = FirstRunPolicy.slots(for: [.tennis, .football, .basketball], base: base)
        XCTAssertEqual(Array(slots.prefix(2)), [.tennis, .football])
        XCTAssertEqual(Set(slots).count, slots.count)
    }
}
