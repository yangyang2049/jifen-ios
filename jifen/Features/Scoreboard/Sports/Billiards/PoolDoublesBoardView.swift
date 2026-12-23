import ScoreCore
import SwiftUI

/// 2V2 doubles board: red/blue team panels side by side, four member seats,
/// group label, potted-ball rack, waiting mark and current-shooter highlight.
/// Layout mirrors the HarmonyOS PoolDoublesScoreboard team panels.
struct PairDoublesBoardView: View {
    let match: PairMatch
    let flipped: Bool
    let shooter: Int
    let waitSeat: Int
    let batonSeat: Int
    let statusLabel: String
    let pendingTeams: Bool
    let raceLabel: String
    let timeLabel: String
    let potLabel: String
    let missLabel: String
    let foulLabel: String
    let blackLabel: String
    let showBlackAction: Bool

    let onBack: () -> Void
    let onMenu: () -> Void
    let onRecords: () -> Void
    let onPot: () -> Void
    let onMiss: () -> Void
    let onFoul: () -> Void
    let onBlack: () -> Void

    private var sideOrder: [Int] { flipped ? [1, 0] : [0, 1] }

    @State private var flashSide: Int?
    @State private var showTurn = false

    private var turnText: String {
        guard match.rules.names.indices.contains(shooter), let shot = match.shots.last else { return "" }
        if batonSeat >= 0 { return statusLabel }
        let current = match.rules.names[shooter]
        if match.opening {
            return pairTextFormat("pair_h_frame", "Rack %1$d", match.rack) + " · " + current + pairText("pair_h_break", " breaks")
        }
        let previous = match.rules.names.indices.contains(shot.seat) ? match.rules.names[shot.seat] : ""
        let action: String
        switch shot.kind {
        case .pot, .solid, .stripe: action = pairText("pair_h_pot", " potted")
        case .miss: action = shot.opponentOnly == true ? pairText("pair_h_opponent_only", " opponent only") : pairText("pair_h_miss", " missed")
        case .blackMiss: action = pairText("pair_h_black_miss", " missed 8")
        case .foul: action = pairText("pair_h_foul", " fouled")
        case .safe: action = pairText("pair_h_safe", " safety")
        case .spot: action = pairText("pair_h_spot", " respot 8")
        case .accept: action = pairText("pair_h_accept", " accepted")
        case .stay: action = pairText("pair_h_stay", " stays")
        case .correct: return pairText("pair_change", "Correction") + " · " + current
        default: return ""
        }
        let next = match.free ? pairTextFormat("pair_h_dot_free", "%1$@ · %2$@", current, statusLabel)
            : current + (shot.seat == shooter ? pairText("pair_h_continue", " continues") : pairText("pair_h_receive", " up"))
        return previous + action + " · " + next
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > proxy.size.height
            let short = proxy.size.height < 390
            let header: CGFloat = wide ? (short ? 42 : 54) : 92
            let foot: CGFloat = wide ? 66 : 120
            ZStack {
                HStack(spacing: 0) {
                    ForEach(sideOrder, id: \.self) { side in
                        VStack(spacing: 0) {
                            PairPlayerStrip(match: match, side: side, shooter: shooter,
                                waitSeat: waitSeat, batonSeat: batonSeat, pending: pendingTeams,
                                wide: wide, height: header)
                            Color.clear.frame(height: short ? 38 : 46)
                            score(side)
                            group(side, wide: wide, width: proxy.size.width / 2)
                        }
                        .padding(.bottom, foot)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(PairDoublesPalette.team(side))
                        .overlay {
                            if let flashSide {
                                Rectangle()
                                    .fill(Color.black.opacity(flashSide == side ? 0 : 0.24))
                                    .overlay(Rectangle().strokeBorder(Color(hex: "FFEF94"), lineWidth: flashSide == side ? 5 : 0))
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                }
                VStack(spacing: 0) {
                    Button(action: onRecords) {
                        HStack(spacing: 12) {
                            Text(raceLabel)
                            separator
                            Text(timeLabel).monospacedDigit()
                        }
                        .font(.system(size: 15, weight: .medium))
                        .padding(.horizontal, 16)
                        .frame(height: 32)
                        .background(Color.black.opacity(0.27), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("pair_top_pill")
                    Spacer(minLength: 0)
                    if showTurn && !turnText.isEmpty {
                        Text(turnText)
                            .font(.system(size: short ? 12 : 14, weight: .semibold))
                            .lineLimit(1).minimumScaleFactor(0.72)
                            .padding(.horizontal, 10).frame(height: 30)
                            .background(Color.black.opacity(0.65), in: Capsule())
                            .frame(maxWidth: proxy.size.width * 0.42)
                            .padding(.bottom, match.rules.trackBalls && match.solid >= 0 ? 48 : 0)
                            .allowsHitTesting(false)
                    }
                    controls(wide: wide)
                        .padding(.horizontal, 14)
                        .padding(.top, 8)
                        .padding(.bottom, 6)
                }
                .padding(.top, header + 5)
            }
            .foregroundStyle(.white)
            .task(id: match.shots.count) {
                showTurn = !match.shots.isEmpty
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if !Task.isCancelled { withAnimation(.easeOut(duration: 0.15)) { showTurn = false } }
            }
            .onChange(of: match.side) { _, side in
                flashSide = reduceMotion ? nil : side
            }
            .task(id: flashSide) {
                guard flashSide != nil else { return }
                try? await Task.sleep(nanoseconds: 280_000_000)
                if !Task.isCancelled { withAnimation(.easeOut(duration: 0.18)) { flashSide = nil } }
            }
        }
    }

    private func score(_ side: Int) -> some View {
        GeometryReader { geo in
            Text(String(match.score.indices.contains(side) ? match.score[side] : 0))
                .font(.system(size: min(450, geo.size.height * 1.04), weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("pair_score_\(side)")
                .overlay(alignment: side == sideOrder.first ? .topTrailing : .topLeading) {
                    if match.free && match.side == side {
                        Text(statusLabel)
                            .font(.system(size: 13))
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(Color.black.opacity(0.3), in: Capsule())
                            .padding(6)
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 12).onEnded { value in
                    if value.translation.height >= 35 && value.translation.height > abs(value.translation.width) { onMiss() }
                }.exclusively(before: TapGesture().onEnded { onPot() }))
                .accessibilityAction(named: Text(potLabel), onPot)
                .accessibilityAction(named: Text(missLabel), onMiss)
        }
    }

    @ViewBuilder private func group(_ side: Int, wide: Bool, width: CGFloat) -> some View {
        let solid = match.solid == side
        if match.rules.trackBalls && match.solid >= 0 {
            let first = solid ? 1 : 9
            let count = wide ? 8 : 4
            let size = min(32, max(14, (width - 24) / CGFloat(count) - 3))
            let cleared = (first..<(first + 7)).allSatisfy { match.potted.contains($0) }
            VStack(spacing: 4) {
                ForEach(0..<(8 / count), id: \.self) { row in
                    HStack(spacing: 3) {
                        ForEach(0..<count, id: \.self) { column in
                            let index = row * count + column
                            let number = index == 7 ? 8 : first + index
                            ThreePoolNumberBall(value: match.potted.contains(number) ? -number : number,
                                diameter: size, prefix: "pair_rack_\(side)")
                                .overlay(Circle().stroke(index == 7 && cleared ? PairDoublesPalette.highlight : Color.clear, lineWidth: 2))
                        }
                    }
                }
            }
            .padding(5).background(Color.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 18))
            .transition(.scale.combined(with: .opacity))
        } else {
            HStack(spacing: 6) {
                if match.solid >= 0 {
                    ThreePoolNumberBall(value: solid ? 1 : 9, diameter: 24)
                    Text(solid ? pairText("trio_solid", "Solids") : pairText("trio_stripe", "Stripes"))
                } else {
                    Text(match.opening && shooter >= 0 && match.side == side ?
                         pairText("rotation_break", "Break") : pairText("pair_open", "Open table"))
                }
            }
            .font(.system(size: 16)).lineLimit(1).minimumScaleFactor(0.65)
            .padding(.horizontal, 12).frame(height: 32)
            .background(Color.black.opacity(0.20), in: Capsule())
            .frame(maxWidth: width * 0.55)
            .accessibilityIdentifier("pair_group_\(side)")
        }
    }

    private var separator: some View {
        Rectangle().fill(Color.white.opacity(0.35)).frame(width: 1, height: 18)
    }

    private func controls(wide: Bool) -> some View {
        VStack(spacing: 6) {
            if !wide { rail }
            HStack(spacing: 10) {
                circleButton(systemImage: "arrow.left", label: pairText("back", "Back"), action: onBack)
                if wide { rail.frame(maxWidth: .infinity) } else { Spacer() }
                circleButton(systemImage: "ellipsis", label: pairText("pair_menu", "More actions"), action: onMenu)
            }
        }
    }

    private var rail: some View {
        HStack(spacing: 2) {
            railButton(title: potLabel, action: onPot)
            separator
            railButton(title: missLabel, action: onMiss)
            separator
            railButton(title: foulLabel, action: onFoul)
            if showBlackAction {
                separator
                railButton(title: blackLabel, action: onBlack)
            }
        }
        .padding(4)
        .frame(maxWidth: 590)
        .background(Color(hex: "191919"), in: Capsule())
    }

    private func circleButton(systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.white)
                .rotationEffect(.degrees(systemImage == "ellipsis" ? 90 : 0))
                .frame(width: 46, height: 46)
                .background(Color.black.opacity(0.27), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(systemImage == "ellipsis" ? "scoreboard_menu_button" : "pair_back_button")
    }

    private func railButton(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 3)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct PairPlayerStrip: View {
    let match: PairMatch
    let side: Int
    let shooter: Int
    let waitSeat: Int
    let batonSeat: Int
    let pending: Bool
    let wide: Bool
    let height: CGFloat

    var body: some View {
        let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            if pending {
                Text(pairText("pair_h_pending_group", "Pending"))
                    .foregroundStyle(.white.opacity(0.7))
            } else {
                ForEach(PairDoublesDerive.memberSeats(side: side), id: \.self) { seat in
                    member(seat)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(Color.black.opacity(0.19))
    }

    private func member(_ seat: Int) -> some View {
        let active = seat == shooter
        let name = match.rules.names.indices.contains(seat) ? match.rules.names[seat] : ""
        return HStack(spacing: 4) {
            if active {
                Image("ic_snooker_cue").renderingMode(.template)
                    .resizable().frame(width: 20, height: 20)
            }
            Text(name).font(.system(size: wide && height > 44 ? 25 : 19, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.65)
        }
        .foregroundStyle(active ? Color.black : Color.white)
        .padding(.horizontal, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(active ? PairDoublesPalette.highlight : Color.clear)
        .overlay(alignment: .bottom) {
            if seat == waitSeat {
                Capsule().fill(.white).frame(width: 26, height: 2).padding(.bottom, 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(seat == waitSeat ? pairText("pair_h_waiting", "Next up") : "")
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("pair_player_\(seat)")
        .overlay(alignment: .bottom) {
            if seat == batonSeat {
                Text(pairText("pair_h_mate", "Next"))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.black).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 9).frame(height: 23)
                    .background(PairDoublesPalette.highlight, in: UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10))
                    .offset(x: seat.isMultiple(of: 2) ? 30 : -30, y: 22)
                    .accessibilityIdentifier("pair_baton_hint")
            }
        }
    }
}
