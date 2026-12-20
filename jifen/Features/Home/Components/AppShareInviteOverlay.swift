import SwiftUI
import UIKit

/// 首页“邀请好友”弹层。用覆盖层而不是 .sheet：首页同时挂着多个 sheet，
/// 自动弹出时会被其它 presentation 抢占，覆盖层不受这条链影响。
struct AppShareInviteOverlay: View {
    var onShare: () -> Void
    var onLater: () -> Void

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.42)
                .ignoresSafeArea()
                .onTapGesture(perform: onLater)
            VStack(spacing: 14) {
                AppShareBadmintonRally()
                    .frame(height: 124)
                    .accessibilityHidden(true)
                Text(NSLocalizedString("settings_share_app", value: "分享给朋友", comment: ""))
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.center)
                Text(NSLocalizedString(
                    "settings_share_app_message",
                    value: "打球、训练或朋友聚会，用全能计分器轻松记分。支持乒乓球、羽毛球、网球、篮球和多种游戏，比分清楚，还能回看记录。",
                    comment: ""
                ))
                .font(.system(size: 14))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                Button(action: onShare) {
                    Text(NSLocalizedString("share", value: "分享", comment: ""))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.textOnPrimary)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Theme.primary, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("app_share_invite_action")
                Button(action: onLater) {
                    Text(NSLocalizedString("cancel", comment: ""))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("app_share_invite_later")
            }
            .padding(.horizontal, Theme.lg)
            .padding(.top, 10)
            .padding(.bottom, 14)
            .frame(maxWidth: 420)
            .background(Theme.dialogSurfaceBackground, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .onTapGesture {}
            .padding(.horizontal, 20)
            .padding(.bottom, Theme.spacing)
        }
        .transition(.opacity)
    }
}

/// 用系统分享面板；不依赖 SwiftUI sheet，避免与首页其它弹层抢 presentation。
@MainActor
enum AppShareInviteSharing {
    static func present(onDismiss: @escaping () -> Void) {
        let text = NSLocalizedString(
            "settings_share_app_message",
            value: "打球、训练或朋友聚会，用全能计分器轻松记分。支持乒乓球、羽毛球、网球、篮球和多种游戏，比分清楚，还能回看记录。",
            comment: ""
        )
        let controller = UIActivityViewController(activityItems: [text, AppSupportURLs.shareApp], applicationActivities: nil)
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive && $0.keyWindow != nil }),
              let presenter = scene.keyWindow?.rootViewController,
              presenter.presentedViewController == nil else { onDismiss(); return }
        if let popover = controller.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
        controller.completionWithItemsHandler = { _, completed, _, _ in
            if completed { AppAnalytics.trackSuccessfulShare(contentType: "app_link", method: "system_share_sheet") }
            onDismiss()
        }
        presenter.present(controller, animated: true)
    }
}

/// 280 × 160 的羽毛球往返演示，移植自安卓 BadmintonRallyMotion：
/// 每 2.8 秒一次完整往返，球拍跟随挥拍、羽毛球带拖尾与击球涟漪。
private struct AppShareBadmintonRally: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startedAt = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
            Canvas { context, size in
                let scene = CGSize(width: 280, height: 160)
                let scale = min(size.width / scene.width, size.height / scene.height)
                let offset = CGPoint(
                    x: (size.width - scene.width * scale) / 2,
                    y: (size.height - scene.height * scale) / 2
                )
                let elapsed = reduceMotion ? 0.55 : timeline.date.timeIntervalSince(startedAt)
                let frame = AppShareRallyFrame(progress: elapsed / 2.8)
                draw(frame, in: &context, scale: scale, offset: offset)
            }
        }
    }

    private func draw(_ frame: AppShareRallyFrame, in context: inout GraphicsContext, scale: CGFloat, offset: CGPoint) {
        let racketColor = Theme.primary.opacity(0.9)
        let shuttleColor = Theme.textPrimary.opacity(0.9)

        func point(_ value: CGPoint) -> CGPoint {
            CGPoint(x: offset.x + value.x * scale, y: offset.y + value.y * scale)
        }

        // 击球涟漪先画，避免盖住球拍。
        if frame.leftImpact > 0 {
            let center = point(CGPoint(x: 76.15, y: 75.94))
            context.stroke(
                Path(ellipseIn: CGRect(x: center.x - frame.impactRadius * scale, y: center.y - frame.impactRadius * scale,
                                       width: frame.impactRadius * 2 * scale, height: frame.impactRadius * 2 * scale)),
                with: .color(Theme.primary.opacity(Double(frame.leftImpact) * 0.5)),
                lineWidth: 1.5 * scale
            )
        }
        if frame.rightImpact > 0 {
            let center = point(CGPoint(x: 203.85, y: 75.94))
            context.stroke(
                Path(ellipseIn: CGRect(x: center.x - frame.impactRadius * scale, y: center.y - frame.impactRadius * scale,
                                       width: frame.impactRadius * 2 * scale, height: frame.impactRadius * 2 * scale)),
                with: .color(Theme.primary.opacity(Double(frame.rightImpact) * 0.5)),
                lineWidth: 1.5 * scale
            )
        }

        // 球拍：左侧位于 (58, 96)，右侧镜像。
        for (anchorX, angle) in [(CGFloat(58), frame.leftAngle), (CGFloat(222), frame.rightAngle)] {
            var racket = context
            let anchor = point(CGPoint(x: anchorX, y: 96))
            racket.translateBy(x: anchor.x, y: anchor.y)
            racket.scaleBy(x: scale, y: scale)
            racket.rotate(by: .degrees(Double(angle)))
            let head = CGRect(x: -16, y: -78, width: 32, height: 44)
            racket.stroke(Path(ellipseIn: head), with: .color(racketColor), lineWidth: 2)
            racket.stroke(Path { path in
                for index in 0..<3 {
                    let y = head.minY + head.height * (CGFloat(index) + 0.5) / 3
                    path.move(to: CGPoint(x: head.minX + 3, y: y))
                    path.addLine(to: CGPoint(x: head.maxX - 3, y: y))
                }
            }, with: .color(racketColor.opacity(0.55)), lineWidth: 0.8)
            racket.stroke(Path { path in
                path.move(to: CGPoint(x: 0, y: head.maxY))
                path.addLine(to: CGPoint(x: 0, y: 0))
            }, with: .color(racketColor), lineWidth: 2.4)
        }

        // 羽毛球拖尾。
        for (index, trail) in frame.trail.enumerated() {
            let fade = Double(frame.trailOpacity) * (1 - Double(index) / Double(frame.trail.count + 1))
            let center = point(trail)
            let radius = 1.6 * scale
            context.fill(
                Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                with: .color(shuttleColor.opacity(fade))
            )
        }

        // 羽毛球本体（球头 + 羽裙）。
        var shuttle = context
        let shuttleCenter = point(frame.shuttle)
        shuttle.translateBy(x: shuttleCenter.x, y: shuttleCenter.y)
        shuttle.scaleBy(x: scale, y: scale)
        shuttle.rotate(by: .degrees(Double(frame.shuttleAngle)))
        shuttle.fill(
            Path(ellipseIn: CGRect(x: -2.6, y: -2.6, width: 5.2, height: 5.2)),
            with: .color(shuttleColor)
        )
        shuttle.fill(
            Path { path in
                path.move(to: CGPoint(x: -2, y: 0))
                path.addLine(to: CGPoint(x: -10, y: -4.4))
                path.addLine(to: CGPoint(x: -10, y: 4.4))
                path.closeSubpath()
            },
            with: .color(shuttleColor.opacity(0.55))
        )
    }
}

/// 对齐安卓 badmintonRallyFrame 的取值，UI 只负责把数值画出来。
private struct AppShareRallyFrame {
    var leftAngle: CGFloat
    var rightAngle: CGFloat
    var shuttle: CGPoint
    var shuttleAngle: CGFloat
    var trail: [CGPoint]
    var trailOpacity: CGFloat
    var leftImpact: CGFloat
    var rightImpact: CGFloat
    var impactRadius: CGFloat

    init(progress: Double) {
        let phase = progress.isFinite ? ((progress.truncatingRemainder(dividingBy: 1)) + 1)
            .truncatingRemainder(dividingBy: 1) : 0.24
        let leg = phase < 0.5 ? 0 : 1
        let t = (phase * 2).truncatingRemainder(dividingBy: 1)
        let p = Self.flightProgress(t)
        let vx = leg == 0 ? 127.7 : -127.7
        let vy = -152 * (1 - 2 * p)
        var angle = atan2(vy, vx) * 180 / .pi
        if t < 0.065 {
            let incoming = leg == 0 ? 130.0 : 50.0
            let delta = ((angle - incoming + 540).truncatingRemainder(dividingBy: 360)) - 180
            angle = incoming + delta * Self.smooth(t / 0.065)
        }
        angle += 2.2 * sin(6 * .pi * t) * sin(.pi * t)

        leftAngle = CGFloat(leg == 0 ? Self.followThrough(t) : Self.receiveSwing(t))
        rightAngle = CGFloat(leg == 1 ? -Self.followThrough(t) : -Self.receiveSwing(t))
        shuttle = Self.birdiePoint(leg: leg, t: t)
        shuttleAngle = CGFloat(angle)
        trail = (1...5).reversed().map { step in
            Self.birdiePoint(leg: leg, t: max(0, t - Double(step) * 0.017))
        }
        trailOpacity = CGFloat(min(t / 0.1, 1) * 0.7)
        let impact = t < 0.12 ? 0.5 * (1 - t / 0.12) : 0
        leftImpact = leg == 0 ? CGFloat(impact) : 0
        rightImpact = leg == 1 ? CGFloat(impact) : 0
        impactRadius = CGFloat(5 + 10 * min(t / 0.12, 1))
    }

    private static func smooth(_ value: Double) -> Double {
        let clamped = min(1, max(0, value))
        return clamped * clamped * (3 - 2 * clamped)
    }

    private static func blend(_ from: Double, _ to: Double, _ t: Double) -> Double {
        from + (to - from) * t
    }

    private static func followThrough(_ t: Double) -> Double {
        if t < 0.09 { return blend(32, 41, smooth(t / 0.09)) }
        if t < 0.34 { return blend(41, 20, smooth((t - 0.09) / 0.25)) }
        return 20
    }

    private static func receiveSwing(_ t: Double) -> Double {
        if t < 0.57 { return 20 }
        if t < 0.79 { return blend(20, 12, smooth((t - 0.57) / 0.22)) }
        return blend(12, 32, smooth((t - 0.79) / 0.21))
    }

    private static func flightProgress(_ t: Double) -> Double {
        let clamped = min(1, max(0, t))
        return (1 - exp(-0.65 * clamped)) / (1 - exp(-0.65))
    }

    private static func birdiePoint(leg: Int, t: Double) -> CGPoint {
        let p = flightProgress(t)
        let x = leg == 0 ? blend(76.15, 203.85, p) : blend(203.85, 76.15, p)
        let y = 75.94 - 4 * 38 * p * (1 - p)
        return CGPoint(x: x, y: y)
    }
}
