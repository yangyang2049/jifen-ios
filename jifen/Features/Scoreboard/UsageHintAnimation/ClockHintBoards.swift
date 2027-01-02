import ScoreCore
import SwiftUI

private extension View {
    func at(_ point: HintNormalizedPoint, in size: CGSize) -> some View {
        position(x: size.width * point.x, y: size.height * point.y)
    }
}

private struct HintSignal: View {
    let whistle: Bool
    let active: Bool
    let size: CGFloat
    var body: some View {
        Image(whistle ? "icon_3d_whistle" : "icon_3d_buzzer")
            .resizable().scaledToFit().frame(width: size * 0.6, height: size * 0.6)
            .frame(width: size, height: size)
            .background(active ? Color(hex: "245D45") : .black.opacity(0.32), in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(active ? 0.65 : 0.15)))
    }
}

// Derive every elapsed interval from the gesture track. A replay never touches the live clocks.
private extension HintAnimation {
    func cue(_ index: Int) -> Double {
        guard beats.indices.contains(index) else { return .infinity }
        return beats[index].rippleAt ?? beats[index].time
    }
}

struct BasketballHintBoard: View {
    let state: HintFrameState
    let animation: HintAnimation
    let time: Double
    private var three: Bool { animation.game == .threeBasketball }
    private var scene: String { animation.scene }
    private var first: Double { animation.cue(0) }
    private var second: Double { animation.cue(1) }
    private var third: Double { animation.cue(2) }
    private var pending: Bool { scene == "hint_basket_timeout" && (first..<second).contains(time) }
    private var timeout: Bool { scene == "hint_basket_timeout" && (second..<third).contains(time) }

    private var elapsed: Double {
        switch scene {
        case "hint_basket_clock": max(0, min(second, time) - first)
        case "hint_basket_foul": min(first, time)
        case "hint_basket_timeout", "hint_signals": min(second, time) + max(0, time - third)
        default: 0
        }
    }

    private var running: Bool {
        switch scene {
        case "hint_basket_clock": (first..<second).contains(time)
        case "hint_basket_foul": time < first
        case "hint_basket_timeout", "hint_signals": time < second || time >= third
        default: false
        }
    }

    private var shot: Int {
        let full = three ? 12 : 24
        switch scene {
        case "hint_basket_score": return time < first ? full - 6 : full
        case "hint_basket_foul": return full - 6 - Int(elapsed)
        case "hint_basket_timeout":
            return time < second ? full - 4 - Int(elapsed) : full - Int(max(0, time - third))
        case "hint_signals": return full - 5 - Int(elapsed)
        case "hint_basket_shot": return time < first ? 7 : three ? 12 : time < second ? 14 : 24
        default: return full - Int(elapsed)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let palette = ScoreboardTheme.defaultTheme.palette
            ZStack {
                HStack(spacing: 0) {
                    palette.left
                    Theme.Basketball.center.frame(width: size.width * BasketballHintLayout.centerFraction)
                    palette.right
                }
                team(true, size)
                team(false, size)
                clock(size)
            }
            .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6).monospacedDigit()
        }
    }

    @ViewBuilder private func team(_ left: Bool, _ size: CGSize) -> some View {
        let h = size.height
        let names = DefaultParticipantNames.resolve(for: three ? .threeBasketball : .basketball)
        let count = left && scene == "hint_basket_foul"
            ? (three ? 6 : 4) + ((first..<second).contains(time) ? 1 : 0) : 2
        let signal = left ? BasketballHintLayout.buzzer : BasketballHintLayout.whistle
        let playing = scene == "hint_signals" && (left ? (first..<second) : (second..<third)).contains(time)
        Text(left ? names.left : names.right)
            .font(.system(size: h * 0.112, weight: .bold))
            .frame(width: size.width * 0.34).at(.init(left ? 0.194 : 0.806, 0.125), in: size)
        Text(String(left ? state.left : state.right))
            .font(.system(size: h * 0.33, weight: .bold))
            .frame(width: size.width * 0.25).at(.init(left ? 0.245 : 0.755, 0.5), in: size)
        ForEach(1..<(three ? 3 : 4), id: \.self) { n in
            Text("+\(n)").font(.system(size: h * 0.064, weight: .bold))
                .frame(width: h * 0.132, height: h * 0.132)
                .background(.black.opacity(0.24), in: Circle()).opacity(timeout ? 0.45 : 1)
                .at(BasketballHintLayout.score(left, n, three), in: size)
        }
        HStack(spacing: h * 0.015) {
            Text(String.localizedStringWithFormat(NSLocalizedString("basketball_fouls_count", comment: ""), count))
            VStack(spacing: h * 0.006) {
                ForEach(0..<(three ? 2 : 1), id: \.self) { row in
                    HStack(spacing: h * 0.008) {
                        ForEach(0..<5, id: \.self) { i in
                            Circle().fill(.white.opacity(row * 5 + i < count ? 1 : 0.28))
                                .frame(width: h * 0.022, height: h * 0.022)
                        }
                    }
                }
            }
            if count >= (three ? 7 : 5) { Text("BONUS").bold() }
        }
        .font(.system(size: h * 0.054)).frame(width: size.width * 0.37).opacity(timeout ? 0.45 : 1)
        .at(left ? BasketballHintLayout.foul : .init(0.806, 0.757), in: size)
        timeoutChip(left, size)
        HintSignal(whistle: !left, active: playing, size: h * 0.128).at(signal, in: size)
    }

    private func timeoutChip(_ left: Bool, _ size: CGSize) -> some View {
        let remaining = (three ? 1 : 2) - (left && scene == "hint_basket_timeout" && time >= second ? 1 : 0)
        return Group {
            if left && timeout {
                let seconds = (three ? 30 : 100) - Int(time - second)
                Text(String(format: "Ⅱ %d:%02d", seconds / 60, seconds % 60))
            } else if left && pending {
                Text("basketball_timeout_confirm")
            } else {
                Text(String.localizedStringWithFormat(NSLocalizedString("basketball_timeout_remaining", comment: ""), remaining))
            }
        }
        .font(.system(size: size.height * 0.058, weight: .semibold))
        .frame(width: size.width * 0.19, height: size.height * 0.096)
        .background(.white.opacity(left && (pending || timeout) ? 0.2 : 0), in: Capsule())
        .at(left ? BasketballHintLayout.timeout : .init(0.802, 0.878), in: size)
    }

    @ViewBuilder private func clock(_ size: CGSize) -> some View {
        let h = size.height
        let seconds = 240 - Int(elapsed)
        let width = size.width * BasketballHintLayout.centerFraction
        let options = (three ? BasketballGameMode.threeXThree : .fiveVFive).shotResetOptions
        let resetHeight = width / 2
        let scale = h / 402
        let playSize = min(h * 0.215, h - resetHeight - h * 0.48)
        let period = Text(verbatim: three ? "3x3" : "Q2")
            .font(.system(size: 20 * scale, weight: .bold))

        if three {
            period.frame(height: 40 * scale)
                .position(x: size.width / 2, y: 20 * scale)
        } else {
            HStack(spacing: 4 * scale) {
                period
                Image(systemName: "chevron.down")
                    .font(.system(size: 12 * scale, weight: .bold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .frame(height: 44 * scale)
            .padding(.horizontal, Theme.Inset.control * scale)
            .background(
                Color.white.opacity(0.08),
                in: UnevenRoundedRectangle(bottomLeadingRadius: 12 * scale, bottomTrailingRadius: 12 * scale)
            )
            .opacity(timeout ? 0.45 : 1)
            .position(x: size.width / 2, y: 22 * scale)
        }
        Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
            .font(.system(size: h * 0.115, weight: .bold)).frame(width: width - 6 * scale)
            .at(.init(0.5, three ? 0.195 : 0.205), in: size)
        Image(systemName: running ? "pause.fill" : "play.fill")
            .font(.system(size: playSize * 0.45, weight: .bold))
            .frame(width: playSize, height: playSize)
            .background(running ? Theme.Basketball.clockPause : Theme.Basketball.clockStart, in: Circle())
            .at(BasketballHintLayout.play(three), in: size)
        Text("\(shot)″")
            .font(.system(size: h * 0.085, weight: .bold))
            .foregroundStyle(Theme.Basketball.warning)
            .position(x: size.width / 2, y: h - resetHeight - h * 0.064)
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { value in
                if value != options.first {
                    Rectangle().fill(Theme.Basketball.center).frame(width: max(0.5, scale))
                }
                Text(String(value))
                    .font(.system(size: 20 * scale, weight: .medium))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(0.10))
            }
        }
        .frame(width: width, height: resetHeight)
        .position(x: size.width / 2, y: h - resetHeight / 2)
    }
}

struct FootballHintControls: View {
    let animation: HintAnimation
    let time: Double
    private var futsal: Bool { animation.game == .football5v5 }
    private var injury: Bool { animation.scene == "hint_football_clock" }
    private var signals: Bool { animation.scene == "hint_signals" }
    private var kickoff: Bool { animation.scene == "hint_futsal_clock" }
    private var first: Double { animation.cue(0) }
    private var second: Double { animation.cue(1) }
    private var running: Bool {
        if kickoff { return (first..<second).contains(time) || time >= animation.cue(2) }
        if signals { return time < second }
        return !injury || !(first..<second).contains(time)
    }
    private var elapsed: Int {
        injury ? 2694 + Int(min(first, time) + max(0, time - second)) : 754 + Int(time)
    }
    private var clock: String {
        if futsal {
            let remaining = kickoff
                ? 1200 - max(0, min(time, second) - first) - max(0, time - animation.cue(2))
                : 580 - (signals ? min(time, second) : time)
            return formatFootballCountdownTenths(remainingMilliseconds: Int64(remaining * 1000))
        }
        return String(format: "%02d:%02d", min(elapsed, 2700) / 60, min(elapsed, 2700) % 60)
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let h = size.height
            ZStack {
                HintSignal(whistle: false, active: signals && (first..<second).contains(time), size: h * 0.12)
                    .at(.init(0.325, 0.105), in: size)
                HintSignal(whistle: true, active: signals && time >= second, size: h * 0.12)
                    .at(.init(0.675, 0.105), in: size)
                HStack(spacing: h * 0.016) {
                    Text(verbatim: "1H").font(.system(size: h * 0.05, weight: .bold))
                        .padding(h * 0.01).background(.green.opacity(0.6), in: RoundedRectangle(cornerRadius: 2))
                    Text(clock)
                    if elapsed > 2700 {
                        Text(String(format: "+00:%02d", elapsed - 2700)).foregroundStyle(.yellow)
                    }
                    Image(systemName: running ? "pause.fill" : "play.fill").font(.system(size: h * 0.05))
                }
                .font(.system(size: h * 0.075, weight: .bold)).monospacedDigit()
                .frame(width: size.width * 0.275, height: h * 0.126)
                .background(.black.opacity(0.56), in: Capsule()).at(.init(0.5, 0.105), in: size)
                Image(systemName: "line.3.horizontal").font(.system(size: h * 0.06))
                    .frame(width: h * 0.125, height: h * 0.125).background(.black.opacity(0.4), in: Circle())
                    .at(.init(0.94, 0.87), in: size)
                if injury && time >= animation.cue(2) && time < animation.cue(5) {
                    Color.black.opacity(0.5)
                    if time < animation.cue(3) {
                        Label("football_injury_title", systemImage: "stopwatch")
                            .font(.system(size: h * 0.09, weight: .bold)).padding(h * 0.07)
                            .background(Color(hex: "272B31"), in: RoundedRectangle(cornerRadius: 10))
                    } else {
                        stoppage(size)
                    }
                }
            }
            .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.55)
        }
    }

    @ViewBuilder private func stoppage(_ size: CGSize) -> some View {
        let h = size.height
        RoundedRectangle(cornerRadius: 12).fill(Color(hex: "272B31"))
            .frame(width: size.width * 0.56, height: h * 0.62)
        Text("football_injury_title").font(.system(size: h * 0.08, weight: .bold))
            .frame(width: size.width * 0.39).at(.init(0.5, 0.28), in: size)
        Image(systemName: "xmark.circle.fill").font(.system(size: h * 0.09))
            .at(.init(0.74, 0.28), in: size)
        Text(verbatim: time < animation.cue(4) ? "+0:00" : "+1:00")
            .font(.system(size: h * 0.121, weight: .bold)).at(.init(0.5, 0.43), in: size)
        ForEach(Array([15, 30, 60, 90].enumerated()), id: \.offset) { index, value in
            Text("+\(value) " + NSLocalizedString("seconds_short", comment: ""))
                .font(.system(size: h * 0.065, weight: .bold))
                .frame(width: size.width * 0.108, height: h * 0.11)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                .at(.init(0.32 + Double(index) * 0.12, 0.6), in: size)
        }
        Text("football_undo_stoppage").font(.system(size: h * 0.055))
            .frame(width: size.width * 0.5).opacity(time < animation.cue(4) ? 0.4 : 1)
            .at(.init(0.5, 0.735), in: size)
    }
}
