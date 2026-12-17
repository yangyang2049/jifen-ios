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
}
