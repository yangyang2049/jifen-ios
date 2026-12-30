import SwiftUI

/// 房间码系统分享：只分享文本，不附带整屏截图。
enum CoScoringShareSupport {
    enum InviteResult: Equatable {
        case noCode, invalidCode, presented, unavailable
    }

    @MainActor
    static func shareInvite(using session: CoScoringSession) async -> InviteResult {
        guard let code = await session.hostInviteCode() else { return .noCode }
        let digits = CoScoreRoomCode.sixDigits(code)
        guard digits.count == 6 else { return .invalidCode }
        session.rememberInviteCode(digits)
        let text = String.localizedStringWithFormat(
            NSLocalizedString(
                "scoring_room_share_text",
                value: "邀请你查看实时比分\n\n房间码：%@\n在「全能计分器」App 或网页输入房间码即可查看。\n\n下载「全能计分器」\nhttps://jifenqi.com/download",
                comment: ""
            ), digits
        )
        return present(text: text) ? .presented : .unavailable
    }

    @discardableResult
    static func present(text: String) -> Bool {
        let activity = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let root = scene.windows.first(where: \.isKeyWindow)?.rootViewController else { return false }
        var presenter = root
        while let presented = presenter.presentedViewController { presenter = presented }
        if let pop = activity.popoverPresentationController {
            pop.sourceView = presenter.view
            pop.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
        }
        presenter.present(activity, animated: true)
        return true
    }
}

// MARK: - 房间确认（深色容器）

struct CoScoringConfirmDialog: View {
    let title: String
    let message: String
    let confirmTitle: String
    let confirmIdentifier: String
    var useBoardAppearance = true
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.48)
                .ignoresSafeArea()
                .onTapGesture(perform: onCancel)

            VStack(spacing: 14) {
                Text(title)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(useBoardAppearance ? Color.white : Theme.textPrimary)
                Text(message)
                    .font(.system(size: 13))
                    .lineSpacing(3)
                    .foregroundStyle(useBoardAppearance ? Theme.syncDialogStatusSecondary : Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button(action: onCancel) {
                        Text(NSLocalizedString("cancel", value: "取消", comment: ""))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(useBoardAppearance ? Color.white.opacity(0.9) : Theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .overlay(Capsule().strokeBorder(useBoardAppearance ? Color.white.opacity(0.35) : Theme.divider, lineWidth: 1))
                    .accessibilityIdentifier("co_score_confirm_cancel")

                    Button(action: onConfirm) {
                        Text(confirmTitle)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .background(Theme.CoScoring.destructive, in: Capsule())
                    .accessibilityIdentifier(confirmIdentifier)
                }
            }
            .padding(Theme.Inset.block)
            .background(useBoardAppearance ? Theme.scoreboardDialogSurface : Theme.appCardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, Theme.Inset.wide)
            .frame(maxWidth: 360)
        }
    }
}
