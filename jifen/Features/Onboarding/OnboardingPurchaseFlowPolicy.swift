import Foundation

/// 引导内购买完成后的去向决策（纯逻辑、可单测）。
nonisolated enum OnboardingPurchaseFlowPolicy {
    enum Outcome: Equatable {
        /// 直接完成引导：已登录，或本机权益尚未生效。
        case completePaid
        /// 游客本机权益已生效：先弹确认框，引导登录并绑定会员。
        case promptSignInLink
    }

    static func decide(isAuthenticated: Bool, entitlementActive: Bool) -> Outcome {
        if isAuthenticated { return .completePaid }
        guard entitlementActive else { return .completePaid }
        return .promptSignInLink
    }
}
