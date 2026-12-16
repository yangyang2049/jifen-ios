import ScoreCore
import SwiftUI

/// 迷你记分板皮肤：1:1 沿用 Rally 真实版式（红/蓝双面板、姓名加粗、
/// 大比分、局分数字、贴中线绿色发球三角），只是整体缩小进弹窗。
struct RallyMiniScoreboard: View {
    let state: HintFrameState
    let time: Double
    let leftName: String
    let rightName: String
    let showSets: Bool
    let guardEnabled: Bool

    private var palette: ScoreboardPalette { ScoreboardTheme.defaultTheme.palette }

    var body: some View {
        GeometryReader { proxy in
            let unit = proxy.size.height
            HStack(spacing: 0) {
                half(side: .left, name: leftName, unit: unit)
                half(side: .right, name: rightName, unit: unit)
            }
            .overlay {
                if showSets && state.setFlashText == nil { serveIndicator(size: proxy.size) }
            }
        }
    }

    private func half(side: MatchSide, name: String, unit: CGFloat) -> some View {
        let isLeft = side == .left
        let score = isLeft ? state.left : state.right
        let sets = isLeft ? state.setsLeft : state.setsRight
        let undoTime = isLeft ? state.undoLeftTime : state.undoRightTime
        let bumpTime = isLeft ? state.bumpLeftTime : state.bumpRightTime
        let undoElapsed = time - undoTime
        return VStack(spacing: 0) {
            Text(name)
                .font(.system(size: unit * 0.11, weight: .bold))
                .foregroundStyle(palette.foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 8)
            Spacer().frame(height: unit * 0.06)
            Text("\(score)")
                .font(.system(size: unit * 0.38, weight: .bold))
                .foregroundStyle(
                    undoElapsed >= 0 && undoElapsed < 0.45
                        ? Color(hex: "FFD23E")
                        : palette.foreground
                )
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .scaleEffect(bumpScale(bumpTime: bumpTime))
                .padding(.horizontal, 10)
                .overlay {
                    if guardEnabled { RoundedRectangle(cornerRadius: 8).stroke(.yellow, lineWidth: 2) }
                }
            Spacer().frame(height: unit * 0.05)
            Text(showSets ? "\(sets)" : " ")
                .font(.system(size: unit * 0.13, weight: .bold))
                .foregroundStyle(palette.foreground.opacity(0.7))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isLeft ? palette.left : palette.right)
    }

    private func bumpScale(bumpTime: Double) -> CGFloat {
        let elapsed = time - bumpTime
        guard elapsed >= 0, elapsed < 0.32 else { return 1 }
        return 1 + 0.22 * CGFloat(sin(.pi * elapsed / 0.32))
    }

    /// 复用真实 CenterLineServeIndicator 保证缘贴中线；但尺寸按面板高度取比例，
    /// 不能用 ScoreboardLayoutMetrics.serveIndicatorSize——它有 36pt 下限（为全屏板调的），
    /// 放进矮弹窗会大到压住比分区数字。
    private func serveIndicator(size: CGSize) -> some View {
        CenterLineServeIndicator(
            isLeftServing: state.serving == .left,
            triangleSize: size.height * 0.075
        )
    }
}

/// 动画舞台：TimelineView 驱动，帧 = f(t) 纯函数，播完停在末帧。
/// 重播由外层更换 `startDate` 触发。
struct HintAnimationPlayerView: View {
    let animation: HintAnimation
    let startDate: Date
    /// 进场停顿：避免一打开就播，用户来不及反应。
    var startDelay: Double = 1.1
    /// 播放倍速：<1 整体放慢。
    var playbackRate: Double = 0.8

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: false)) { context in
            let elapsed = context.date.timeIntervalSince(startDate)
            let time = min(max((elapsed - startDelay) * playbackRate, 0), animation.duration)
            let state = HintFrameResolver.state(for: animation, at: time)
            let camera = HintFrameResolver.camera(for: animation, at: time)

            GeometryReader { proxy in
                let size = proxy.size
                ZStack {
                    Color(hex: "12151B")
                    boardLayer(state: state, time: time, camera: camera, size: size)
                    overlayLayer(state: state, time: time, size: size)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .accessibilityIdentifier("scoreboard_usage_hint_animation")
    }

    private func boardLayer(
        state: HintFrameState,
        time: Double,
        camera: (scale: Double, focus: HintNormalizedPoint),
        size: CGSize
    ) -> some View {
        // 相机平移要夹在放大余量内：focus 靠近边缘时若照搬 (0.5-focus)·scale 的偏移，
        // 会把记分板远边拉进画面、露出深色底。夹到 ±(scale-1)/2 保证永远盖满舞台。
        let scale = CGFloat(camera.scale)
        let maxOffsetX = max(0, (scale - 1) * size.width / 2)
        let maxOffsetY = max(0, (scale - 1) * size.height / 2)
        let dx = min(max((CGFloat(0.5 - camera.focus.x) * size.width) * scale, -maxOffsetX), maxOffsetX)
        let dy = min(max((CGFloat(0.5 - camera.focus.y) * size.height) * scale, -maxOffsetY), maxOffsetY)
        return ZStack {
            // 示例名字跟随应用语言：与记分板缺省名同源（选手A/选手B…），见 DefaultParticipantNames。
            if animation.game == .basketball {
                BasketballHintBoard(state: state, scene: animation.scene, time: time)
            } else if animation.game == .badmintonDoubles || animation.game == .pingpongDoubles {
                let members = DefaultParticipantNames.doublesMembers
                DoublesMiniScoreboard(
                    state: state, time: time,
                    leftTopName: state.leftSeatsSwapped ? members[1] : members[0],
                    leftBottomName: state.leftSeatsSwapped ? members[0] : members[1],
                    rightTopName: state.rightSeatsSwapped ? members[3] : members[2],
                    rightBottomName: state.rightSeatsSwapped ? members[2] : members[3],
                    guardEnabled: animation.scene == "hint_guard"
                )
            } else {
                let names = DefaultParticipantNames.resolve(for: GameType(scoreCoreGameType: animation.game) ?? .badminton)
                RallyMiniScoreboard(state: state, time: time, leftName: names.left, rightName: names.right,
                                    showSets: animation.game == .pingpong || animation.game == .badminton,
                                    guardEnabled: animation.scene == "hint_guard")
                if animation.game == .football {
                    footballClock(height: size.height, time: time)
                }
            }
            gestureLayer(time: time, size: size)
        }
        .scaleEffect(scale)
        .offset(x: dx, y: dy)
    }

    private func footballClock(height: CGFloat, time: Double) -> some View {
        let demo = animation.scene == "hint_football_clock"
        let paused = demo && time >= 1.2 && time < 2.6
        let elapsed = (demo ? 2698 : 754) + Int(time - (demo ? min(1.4, max(0, time - 1.2)) : 0))
        return HStack(spacing: 5) {
            Image(systemName: paused ? "play.fill" : "pause.fill")
            Text(String(format: "%02d:%02d", min(45, elapsed / 60), elapsed >= 2700 ? 0 : elapsed % 60))
            if elapsed >= 2700 { Text(String(format: "+00:%02d", elapsed - 2700)).foregroundStyle(.yellow) }
        }
        .font(.system(size: height * 0.105, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
        .padding(6).background(.black.opacity(0.85), in: Capsule())
        .offset(y: -height * 0.32)
    }

    private func gestureLayer(time: Double, size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            if let gesture = HintFrameResolver.gesture(for: animation, at: time) {
                if let trail = gesture.trail {
                    ForEach(Array(trail.enumerated()), id: \.offset) { index, point in
                        Circle()
                            .fill(Color.white.opacity(0.45))
                            .frame(width: 6, height: 6)
                            .offset(
                                x: CGFloat(point.x) * size.width - 3,
                                y: CGFloat(point.y) * size.height - 3
                            )
                            .opacity(0.25 + Double(index) * 0.1)
                    }
                }
                Circle()
                    .stroke(Color.white.opacity(0.9), lineWidth: 2)
                    .background(Circle().fill(Color.white.opacity(0.14)))
                    .frame(width: 30, height: 30)
                    .offset(
                        x: CGFloat(gesture.position.x) * size.width - 15,
                        y: CGFloat(gesture.position.y) * size.height - 15
                    )
            }
            ForEach(Array(HintFrameResolver.ripples(for: animation, at: time).enumerated()), id: \.offset) { _, ripple in
                Circle()
                    .stroke(Color.white.opacity(0.85 * (1 - ripple.progress)), lineWidth: 2)
                    .frame(width: 30, height: 30)
                    .scaleEffect(0.5 + 1.4 * CGFloat(ripple.progress))
                    .offset(
                        x: CGFloat(ripple.position.x) * size.width - 15,
                        y: CGFloat(ripple.position.y) * size.height - 15
                    )
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private func overlayLayer(state: HintFrameState, time: Double, size: CGSize) -> some View {
        let unit = size.height
        return ZStack {
            if state.matchPoint {
                badge(
                    text: NSLocalizedString("scoreboard_usage_hint_anim_match_point", value: "赛点", comment: ""),
                    foreground: Color(hex: "FF9D9D"),
                    background: Color(hex: "FF5050")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, unit * 0.05)
            }
            if let text = state.setFlashText, time >= state.setFlashTime {
                Text(text)
                    .font(.system(size: max(13, unit * 0.09), weight: .heavy))
                    .foregroundStyle(Color(hex: "3DDC84"))
                    .padding(5).background(.black.opacity(0.85), in: Capsule())
                    .padding(.horizontal, 12)
                    .multilineTextAlignment(.center)
                    // 局分结果横幅放顶部，避开中线上的绿色发球三角（两者都在正中会叠字）
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, unit * 0.17)
            }
            if state.guardNotice, time - beatTime(of: .guardIgnored) < 2.6 {
                badge(
                    text: NSLocalizedString("scoreboard_usage_hint_anim_guard_ignored", value: "已忽略连续快速点击", comment: ""),
                    foreground: Color(hex: "FFD23E"),
                    background: Color(hex: "FFD23E")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, unit * 0.05)
            }
            if state.finalFlash {
                Color(hex: "2F7BFF")
                    .opacity(max(0, 0.14 - (time - beatTime(of: .finalFlash)) * 0.2))
                    .allowsHitTesting(false)
            }
        }
    }

    private func badge(text: String, foreground: Color, background: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(background.opacity(0.16)))
            .overlay(Capsule().stroke(background.opacity(0.45), lineWidth: 1))
    }

    private func beatTime(of action: HintAction) -> Double {
        for beat in animation.beats where beat.action == action {
            return beat.time
        }
        return .infinity
    }
}

private struct DoublesMiniScoreboard: View {
    let state: HintFrameState
    let time: Double
    let leftTopName: String
    let leftBottomName: String
    let rightTopName: String
    let rightBottomName: String
    let guardEnabled: Bool

    private var palette: ScoreboardPalette { ScoreboardTheme.defaultTheme.palette }

    var body: some View {
        GeometryReader { proxy in
            let unit = proxy.size.height
            HStack(spacing: 0) {
                half(side: .left, topName: leftTopName, bottomName: leftBottomName,
                     flashTop: state.flashLeftTop, flashBottom: state.flashLeftBottom, unit: unit)
                half(side: .right, topName: rightTopName, bottomName: rightBottomName,
                     flashTop: state.flashRightTop, flashBottom: state.flashRightBottom, unit: unit)
            }
            .overlay {
                if state.setFlashText == nil { serveIndicator(size: proxy.size) }
            }
        }
    }

    private func half(
        side: MatchSide,
        topName: String,
        bottomName: String,
        flashTop: Bool,
        flashBottom: Bool,
        unit: CGFloat
    ) -> some View {
        let isLeft = side == .left
        let score = isLeft ? state.left : state.right
        let sets = isLeft ? state.setsLeft : state.setsRight
        let undoTime = isLeft ? state.undoLeftTime : state.undoRightTime
        let bumpTime = isLeft ? state.bumpLeftTime : state.bumpRightTime
        let undoElapsed = time - undoTime
        return VStack(spacing: 0) {
            seat(name: topName, flash: flashTop, unit: unit)
                .frame(height: unit / 3)
            ZStack {
                Text("\(score)")
                    .font(.system(size: unit * 0.32, weight: .bold))
                    .foregroundStyle(
                        undoElapsed >= 0 && undoElapsed < 0.45
                            ? Color(hex: "FFD23E")
                            : palette.foreground
                    )
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .scaleEffect(bumpScale(bumpTime: bumpTime))
                    .overlay {
                        if guardEnabled { RoundedRectangle(cornerRadius: 8).stroke(.yellow, lineWidth: 2) }
                    }
                HStack {
                    if isLeft {
                        Spacer()
                    }
                    Text("\(sets)")
                        .font(.system(size: unit * 0.11, weight: .bold))
                        .foregroundStyle(palette.foreground.opacity(0.7))
                        .monospacedDigit()
                    if !isLeft {
                        Spacer()
                    }
                }
                .padding(.horizontal, unit * 0.05)
            }
            .frame(height: unit / 3)
            seat(name: bottomName, flash: flashBottom, unit: unit)
                .frame(height: unit / 3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isLeft ? palette.left : palette.right)
    }

    private func seat(name: String, flash: Bool, unit: CGFloat) -> some View {
        Text(name)
            .font(.system(size: unit * 0.11, weight: .bold))
            .foregroundStyle(palette.foreground)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                flash
                    ? Color(red: 1, green: 215 / 255, blue: 0).opacity(0.45)
                    : Color.clear
            )
    }

    private func bumpScale(bumpTime: Double) -> CGFloat {
        let elapsed = time - bumpTime
        guard elapsed >= 0, elapsed < 0.32 else { return 1 }
        return 1 + 0.22 * CGFloat(sin(.pi * elapsed / 0.32))
    }

    private func serveIndicator(size: CGSize) -> some View {
        CenterLineServeIndicator(
            isLeftServing: state.serving == .left,
            triangleSize: size.height * 0.075
        )
        .position(
            x: size.width / 2,
            y: ScoreboardServeGeometry.doublesAnchorY(height: size.height, topRow: state.servingTop)
        )
    }
}

private struct BasketballHintBoard: View {
    let state: HintFrameState
    let scene: String
    let time: Double

    private var foul: Bool { scene == "hint_basket_foul" }
    private var timeout: Bool { scene == "hint_basket_timeout" }
    private var elapsed: Double {
        switch scene {
        case "hint_basket_clock": min(2.6, max(0, time - 0.9))
        case "hint_basket_foul": min(1.6, time)
        case "hint_basket_timeout": min(time, 2.2) + max(0, time - 4.65)
        case "hint_basket_whistle": min(time, 2.25)
        default: 0
        }
    }
    private var running: Bool {
        switch scene {
        case "hint_basket_clock": (0.9..<3.5).contains(time)
        case "hint_basket_foul": time < 1.6
        case "hint_basket_timeout": time < 2.2 || time >= 4.65
        case "hint_basket_whistle": time < 2.25
        default: false
        }
    }
    private var shot: Int {
        switch scene {
        case "hint_basket_score": time < 0.9 ? 18 : 24
        case "hint_basket_foul": 14 - Int(elapsed)
        case "hint_basket_timeout": 20 - Int(elapsed)
        case "hint_basket_whistle": 16 - Int(elapsed)
        default: 24 - Int(elapsed)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let h = proxy.size.height
            let seconds = 240 - Int(elapsed)
            let inTimeout = timeout && (2.2..<4.65).contains(time)
            HStack(spacing: 0) {
                half(left: true, h: h)
                VStack(spacing: h * 0.035) {
                    Text("Q2")
                    Text(inTimeout ? String(format: "1:%02d", 40 - Int(time - 2.2)) :
                         String(format: "%02d:%02d", seconds / 60, seconds % 60))
                        .foregroundStyle(.yellow)
                    Image(systemName: running ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: h * 0.19))
                    Text(String(shot)).foregroundStyle(.orange)
                }
                .font(.system(size: h * 0.112, weight: .bold)).monospacedDigit()
                .frame(width: proxy.size.width * 0.22)
                half(left: false, h: h)
            }
            .foregroundStyle(.white)
            .overlay {
                if timeout && (0.9..<2.2).contains(time) {
                    Text("basketball_timeout_confirm").font(.system(size: h * 0.1, weight: .semibold))
                        .foregroundStyle(.white).padding(10).background(Theme.primaryDark, in: Capsule())
                }
            }
        }
    }

    private func half(left: Bool, h: CGFloat) -> some View {
        let bonus = left && foul && (1.6..<3.65).contains(time)
        let count = left && foul ? (bonus ? 5 : 4) : 2
        return VStack(spacing: 0) {
            HStack(spacing: 3) {
                Text(bonus ? "BONUS" : NSLocalizedString("basketball_fouls", comment: ""))
                ForEach(0..<5, id: \.self) { i in
                    Circle().fill(i < count ? Color.yellow : Color.white.opacity(0.26)).frame(width: h * 0.046)
                }
            }.frame(height: h * 0.2)
            Text(String(left ? state.left : state.right))
                .font(.system(size: h * 0.34, weight: .bold)).monospacedDigit().frame(height: h * 0.34)
            HStack(spacing: 0) {
                ForEach(1...3, id: \.self) { n in
                    Text("+\(n)").font(.system(size: h * 0.115, weight: .bold)).frame(maxWidth: .infinity)
                }
            }.frame(height: h * 0.22).background(.black.opacity(0.18))
            HStack {
                Text("basketball_timeout")
                Text(left && timeout && time >= 2.2 ? "1" : "2")
                if !left { Image("icon_3d_whistle").resizable().scaledToFit().frame(width: h * 0.18) }
            }.frame(height: h * 0.24)
        }
        .font(.system(size: h * 0.078, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.55)
        .frame(maxWidth: .infinity)
        .background(left ? ScoreboardTheme.defaultTheme.palette.left : ScoreboardTheme.defaultTheme.palette.right)
    }
}
