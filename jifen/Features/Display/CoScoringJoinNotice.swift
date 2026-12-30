import SwiftUI

/// 房主全局加入通知：安全区内顶部居中，旋转不重建、20 秒后由会话统一收起。
private struct CoScoringNoticeFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .null
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if !next.isNull { value = next }
    }
}

struct CoScoringJoinNoticeCard: View {
    let notice: CoScoreGuestJoined
    let landscape: Bool
    var openRoom: (() -> Void)? = nil
    let onDismiss: () -> Void
    let onGrant: () -> Void

    private let actionGreen = Theme.CoScoring.action

    private var headingColor: Color { landscape ? .white : Theme.textPrimary }
    private var detailColor: Color { landscape ? .white.opacity(0.72) : Theme.textSecondary }
    private var circleBackground: Color { landscape ? .white.opacity(0.12) : Theme.controlBackground }

    private var status: String {
        NSLocalizedString("scoring_room_notice_joined", value: "已加入，可以看比分", comment: "")
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: "bell")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(landscape ? Theme.CoScoring.actionOnDark : Theme.accentForeground)
                    .frame(width: ScoreboardDialogCloseButton.touchSize, height: ScoreboardDialogCloseButton.touchSize)
                    .accessibilityHidden(true)
                if let openRoom {
                    Button(action: openRoom) {
                        message.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(NSLocalizedString("scoring_room_room_link", value: "打开房间", comment: ""))
                } else {
                    message
                }
                ScoreboardDialogCloseButton(
                    action: onDismiss,
                    accessibilityIdentifier: "co_score_join_notice_close",
                    tint: headingColor,
                    circleBackground: circleBackground
                )
            }
            HStack(alignment: .center, spacing: 8) {
                permissionAction(
                    NSLocalizedString("scoring_room_notice_view", value: "只看比分", comment: ""),
                    primary: false,
                    action: onDismiss
                )
                permissionAction(
                    NSLocalizedString("scoring_room_notice_score", value: "一起计分", comment: ""),
                    primary: true,
                    action: onGrant
                )
                .disabled(notice.writeAllowed)
                .opacity(notice.writeAllowed ? 0.5 : 1)
            }
        }
        .padding(.horizontal, Theme.sm)
        .padding(.top, Theme.xs)
        .padding(.bottom, Theme.sm)
        .background(landscape ? Theme.scoreboardDialogSurface : Theme.appCardBackground,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }

    private var message: some View {
        ViewThatFits(in: .horizontal) {
            nameText("\(notice.name) · \(status)")
                .fixedSize(horizontal: true, vertical: false)

            VStack(alignment: .leading, spacing: 2) {
                nameText(notice.name)
                Text(verbatim: status)
                    .font(.footnote)
                    .foregroundStyle(detailColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: ScoreboardDialogCloseButton.touchSize, alignment: .leading)
    }

    private func nameText(_ name: String) -> some View {
        Text(verbatim: name)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(headingColor)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private func permissionAction(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(primary ? Color.white : headingColor)
                .padding(Theme.sm)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(
                    primary ? actionGreen : (landscape ? circleBackground : actionGreen.opacity(0.10)),
                    in: RoundedRectangle(cornerRadius: 8)
                )
        }
        .buttonStyle(.plain)
    }
}

struct CoScoringJoinNoticeBanner: View {
    @ObservedObject var session = CoScoringSession.shared
    let landscape: Bool
    var onOpenRoom: () -> Void
    var onFrameChange: (CGRect?) -> Void = { _ in }

    @State private var pending: CoScoringWriterChange?

    var body: some View {
        VStack {
            if session.isHost, let notice = session.joinBanner {
                CoScoringJoinNoticeCard(
                    notice: notice,
                    landscape: landscape,
                    openRoom: {
                        session.dismissJoinBanner()
                        onOpenRoom()
                    },
                    onDismiss: { session.dismissJoinBanner() },
                    onGrant: { choose(notice) }
                )
                .frame(maxWidth: 368)
                .background(GeometryReader { proxy in
                    Color.clear.preference(
                        key: CoScoringNoticeFrameKey.self,
                        value: proxy.frame(in: .global)
                    )
                })
                .accessibilityIdentifier("co_score_join_notice")
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Theme.padding)
        .padding(.top, landscape ? Theme.spacing : Theme.sm)
        .allowsHitTesting(session.isHost && session.joinBanner != nil)
        .animation(.easeInOut(duration: 0.2), value: session.joinBanner)
        .onPreferenceChange(CoScoringNoticeFrameKey.self) { rect in
            onFrameChange(rect.isNull ? nil : rect)
        }
        .onChange(of: session.joinBanner) { _, notice in
            if notice == nil { onFrameChange(nil) }
        }
        .coScoringWriterAlert(pending: $pending) { change in
            session.setDeviceWriteAllowed(
                targetSeatId: change.targetSeatId, writeAllowed: true,
                currentWriterSeatId: change.currentWriterSeatId
            )
        }
    }

    private func choose(_ notice: CoScoreGuestJoined) {
        guard let seat = notice.seatId else { return }
        guard !session.devices.isEmpty else {
            session.setDeviceWriteAllowed(targetSeatId: seat, writeAllowed: true, currentWriterSeatId: nil)
            return
        }
        CoScoringWriterChange.request(devices: session.devices, seatId: seat, writeAllowed: true) { target, allowed, writer in
            session.setDeviceWriteAllowed(targetSeatId: target, writeAllowed: allowed, currentWriterSeatId: writer)
        } confirm: {
            pending = $0
        }
    }
}

extension Notification.Name {
    static let coScoringOpenRoomRequested = Notification.Name("jifen.coScoring.openRoom")
}

/// 应用级加入横幅：独立透明 UIWindow，覆盖普通 tab、任意前台页与 sheet。
/// 仅横幅矩形参与触摸，其余区域透传；窗口随场景/旋转更新，不重建会话或计时。
@MainActor
final class CoScoringNoticeOverlayPresenter {
    static let shared = CoScoringNoticeOverlayPresenter()

    private var window: CoScoringNoticeWindow?

    private init() {}

    func start() {
        attachWindowIfNeeded()
    }

    private func attachWindowIfNeeded() {
        guard window == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            return
        }
        let window = CoScoringNoticeWindow(windowScene: scene)
        window.windowLevel = .alert - 1
        window.backgroundColor = .clear
        window.isOpaque = false
        let root = CoScoringJoinNoticeWindowRoot(
            onOpenRoom: {
                NotificationCenter.default.post(name: .coScoringOpenRoomRequested, object: nil)
            },
            onFrameChange: { [weak window] rect in
                window?.interactiveFrame = rect ?? .null
            }
        )
        let hosting = UIHostingController(rootView: root)
        hosting.view.backgroundColor = .clear
        hosting.view.isOpaque = false
        window.rootViewController = hosting
        window.isHidden = false
        self.window = window
    }
}

private final class CoScoringNoticeWindow: UIWindow {
    var interactiveFrame: CGRect = .null

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0 else { return nil }
        // 确认 alert 覆盖整个窗口时放行，避免确认按钮被横幅矩形裁掉。
        if rootViewController?.presentedViewController != nil {
            return super.hitTest(point, with: event)
        }
        guard !interactiveFrame.isNull, interactiveFrame.contains(point) else { return nil }
        return super.hitTest(point, with: event)
    }
}

private struct CoScoringJoinNoticeWindowRoot: View {
    var onOpenRoom: () -> Void
    var onFrameChange: (CGRect?) -> Void

    var body: some View {
        GeometryReader { proxy in
            CoScoringJoinNoticeBanner(
                landscape: proxy.size.width > proxy.size.height,
                onOpenRoom: onOpenRoom,
                onFrameChange: onFrameChange
            )
        }
        .background(Color.clear)
    }
}
