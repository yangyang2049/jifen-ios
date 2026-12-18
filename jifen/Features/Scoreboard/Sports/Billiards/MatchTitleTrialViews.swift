import SwiftUI

/// 斯诺克比赛抬头旁的「限免」胶囊角标（对齐安卓 `MatchTitleFreeBadge` / 鸿蒙 `MatchTitleFreeBadge.ets`）。
struct MatchTitleFreeBadge: View {
    /// 抬头字号；角标字号取一半并夹在 10–24。
    var titleFontSize: CGFloat

    private var fontSize: CGFloat { min(max(titleFontSize * 0.5, 10), 24) }

    var body: some View {
        Text(NSLocalizedString("snooker_match_title_free_badge", value: "限免", comment: ""))
            .font(.system(size: fontSize, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, fontSize * 0.55)
            .padding(.vertical, max(1, fontSize * 0.08))
            .background(Color(hex: "FF6B35"), in: Capsule())
            .accessibilityLabel(Text(NSLocalizedString("snooker_match_title_free_badge_desc", value: "免费试用中", comment: "")))
            .accessibilityIdentifier("match_title_free_badge")
            .allowsHitTesting(false)
    }
}

/// 设置页「比赛抬头」旁的会员小标签。
struct SnookerTitleMembershipBadge: View {
    var body: some View {
        Text(NSLocalizedString("nshot_member", value: "会员", comment: ""))
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color(hex: "FF6B35"), in: Capsule())
    }
}

enum SnookerTitleQuota {
    static var freeMatches: Int { MatchTitleStore.freeTitleMatches }

    static func text(remaining: Int) -> String {
        if remaining <= 0 {
            return NSLocalizedString("nshot_trial_finished", value: "限免已用完", comment: "")
        }
        if remaining >= freeMatches {
            return String(
                format: NSLocalizedString("nshot_trial_free", value: "限免 %d 次", comment: ""),
                freeMatches
            )
        }
        if remaining == 1 {
            return NSLocalizedString("nshot_trial_last", value: "限免剩 1 次", comment: "")
        }
        return String(
            format: NSLocalizedString("nshot_trial_remaining", value: "限免剩 %d 次", comment: ""),
            remaining
        )
    }

    static func color(remaining: Int) -> Color {
        if remaining <= 0 { return Theme.textSecondary }
        if remaining == 1 { return Color(hex: "FF9F0A") }
        return Color(hex: "30D158")
    }
}

/// 限免用尽弹窗 + 会员升级入口；设置页与计分板共用同一条会员路径。
/// 仅在购买生效后回调 `onFinish(true)`，关闭会员页仍未开通则回调 `false`。
private struct MatchTitleTrialGateModifier: ViewModifier {
    @Binding var isPresented: Bool
    @Environment(SessionStore.self) private var session
    let onFinish: (Bool) -> Void
    @State private var showMembership = false
    @State private var openMembershipAfterDismiss = false

    func body(content: Content) -> some View {
        content
            // 透明全屏覆盖保证弹窗始终相对窗口居中（设置页里该修饰器挂在分区 VStack 上，overlay 会被限制在分区范围内）；
            // 关闭后再打开会员页，避免弹窗尚未消失时同时展示 sheet。
            .fullScreenCover(isPresented: $isPresented, onDismiss: {
                if openMembershipAfterDismiss {
                    openMembershipAfterDismiss = false
                    showMembership = true
                } else {
                    onFinish(session.isVIP)
                }
            }) {
                CustomConfirmDialog(
                    title: NSLocalizedString("nshot_trial_finished", value: "限免已用完", comment: ""),
                    message: NSLocalizedString(
                        "match_title_trial_message",
                        value: "开通会员可继续使用比赛抬头。不设置抬头仍可免费计分。",
                        comment: ""
                    ),
                    confirmText: NSLocalizedString("match_trial_upgrade_vip", value: "升级会员", comment: ""),
                    cancelText: NSLocalizedString("nshot_continue_plain", value: "继续只记分", comment: ""),
                    confirmColor: Theme.accentColor,
                    confirmForeground: Theme.textOnPrimary,
                    stacksActionsVertically: true,
                    primaryActionFirst: true,
                    onConfirm: {
                        openMembershipAfterDismiss = true
                        isPresented = false
                    },
                    onCancel: {
                        isPresented = false
                    },
                    onDismiss: {
                        isPresented = false
                    }
                )
                .presentationBackground(.clear)
            }
            .sheet(isPresented: $showMembership, onDismiss: {
                onFinish(session.isVIP)
            }) {
                NavigationStack {
                    MembershipView()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(NSLocalizedString("close", value: "关闭", comment: "")) {
                                    showMembership = false
                                }
                            }
                        }
                }
            }
    }
}

extension View {
    func matchTitleTrialGate(isPresented: Binding<Bool>, onFinish: @escaping (Bool) -> Void) -> some View {
        modifier(MatchTitleTrialGateModifier(isPresented: isPresented, onFinish: onFinish))
    }
}
