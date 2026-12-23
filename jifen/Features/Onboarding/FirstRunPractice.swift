import SwiftUI

struct PracticeMatch: Equatable {
    var scores: [Int]
    var sets: [Int]?
    var active = 0
    private var openingServer = 0
    var arrows = 4
    var reds = 15
    var breakPoints = 0
    var dealer: Int?
    static let levels = ["2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A"]
    static let tennis = ["0", "15", "30", "40", "AD"]

    init(_ game: GameType) {
        switch game {
        case .tennis, .padel: scores = [1, 1]; sets = [2, 1]
        case .basketballTraining, .footballShootingTraining: scores = [7, 3]
        case .simpleScore: scores = [3, 2]
        case .multiScoreboard: scores = [4, 3, 2, 1]
        case .douniu: scores = [5, 4]
        case .basketball: scores = [42, 38]
        case .threeBasketball: scores = [8, 6]
        case .pingpong: scores = [7, 5]; sets = [1, 0]
        case .volleyball: scores = [14, 12]; sets = [1, 1]
        case .football, .football5v5: scores = [1, 0]
        case .snooker: scores = [24, 18]
        case .eightBall: scores = [4, 3]
        case .billiards, .foosball: scores = [3, 2]; if game == .foosball { sets = [1, 0] }
        case .nineBall: scores = [5, 4]
        case .pickleball: scores = [6, 4]; sets = [1, 0]
        case .softTennis: scores = [2, 1]; sets = [1, 0]
        case .archery: scores = [18, 17]; sets = [2, 1]
        case .boxing: scores = [10, 9]
        case .guandan, .shengji: scores = [0, 0]
        case .doudizhu: scores = [20, 10, 30]
        case .uno: scores = [15, 30, 45, 20]
        case .go: scores = [3600, 3600]
        case .xiangqi: scores = [600, 600]
        case .chess, .checkers: scores = [900, 900]
        default: scores = [5, 3]; sets = [1, 0]
        }
    }

    mutating func score(_ game: GameType, side: Int, by amount: Int = 1) {
        let other = side == 0 ? 1 : 0
        switch game {
        case .tennis, .padel:
            if scores[other] == 4 { scores[other] = 3 }
            else if scores[side] >= 3 && scores[side] > scores[other] {
                scores = [0, 0]; sets?[side] += 1; active = 1 - active
            } else { scores[side] += 1 }
        case .chess, .checkers, .go, .xiangqi:
            guard side == active else { return }
            scores[side] = max(0, scores[side] - 2); active = other
        case .archery:
            guard side == active else { return }
            scores[side] += amount; active = other; arrows += 1
            if arrows == 6 {
                if scores[0] == scores[1] { sets?[0] += 1; sets?[1] += 1 }
                else { sets?[scores[0] > scores[1] ? 0 : 1] += 2 }
                scores = [0, 0]; arrows = 0
            }
        case .doudizhu:
            for i in scores.indices { scores[i] += i == side ? 20 : -10 }
        case .uno: scores[side] += 10
        case .boxing, .eightBall, .billiards: scores[side] = max(0, scores[side] + amount)
        case .guandan, .shengji: scores[side] = min(Self.levels.count - 1, scores[side] + amount)
        case .badminton, .volleyball, .airVolleyball, .beachVolleyball, .pickleball, .squash, .shuttlecock, .pingpong, .softTennis, .foosball:
            scores[side] += 1
            let target: Int
            switch game {
            case .volleyball: target = 25
            case .pingpong, .pickleball, .squash: target = 11
            case .softTennis: target = sets == [3, 3] ? 7 : 4
            case .foosball: target = 5
            default: target = 21
            }
            switch game {
            case .pingpong:
                if (scores[0] + scores[1]).isMultiple(of: 2) || min(scores[0], scores[1]) >= 10 {
                    active = 1 - active
                }
            case .softTennis:
                if target == 7 && (scores[0] + scores[1]).isMultiple(of: 2) { active = 1 - active }
            case .foosball: active = other
            case .shuttlecock: break
            default: active = side
            }
            if (scores[side] >= target && scores[side] - scores[other] >= (game == .foosball ? 1 : 2)) || (game == .badminton && scores[side] == 30) {
                sets?[side] += 1; scores = [0, 0]
                switch game {
                case .pingpong, .softTennis, .volleyball, .airVolleyball, .beachVolleyball:
                    openingServer = 1 - openingServer
                    active = openingServer
                default: break
                }
            }
        default: scores[side] += amount
        }
    }
}

struct FirstRunPractice: View {
    let game: GameType
    @Binding var match: PracticeMatch
    @Binding var history: [PracticeMatch]
    let watch: Bool
    let installed: Bool

    private var clock: Bool { [.chess, .checkers, .go, .xiangqi].contains(game) }
    private var levels: Bool { game == .shengji || game == .guandan }
    private var adjustable: Bool { [.boxing, .eightBall, .billiards].contains(game) }
    private var cue: Bool { game == .snooker || game == .nineBall }

    var body: some View {
        VStack(spacing: 18) {
            Text("onboarding_practice").font(.title.bold())
            Label { Text(game.displayName) } icon: { AppCatalogIcon(gameType: game, size: 26) }
            if watch {
                Text(LocalizedStringKey(installed ? "watch_sync_usage_tab_live_scoring" : "watch_sync_usage_prerequisite"))
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            } else {
                Text("onboarding_intro").font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            PracticeDevices(match: match, game: game, watch: watch) { side in
                edit("score") { state in
                    if cue { state.active = side }
                    else { state.score(game, side: side, by: game == .archery ? 9 : 1) }
                }
            }
            if game == .basketball || game == .threeBasketball || game == .douniu || levels || game == .nineBall || adjustable {
                HStack {
                    ForEach(0..<2, id: \.self) { side in
                        VStack { extraActions(side) }
                            .padding(8).frame(maxWidth: .infinity)
                            .background(side == 0 ? Color.red : Color.blue, in: RoundedRectangle(cornerRadius: 14))
                            .foregroundStyle(.white)
                    }
                }
            }
            if game == .snooker { snookerActions }
            if game == .archery {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6)) {
                    ForEach(0...10, id: \.self) { value in
                        Button(String(value)) {
                            edit("score") { state in state.score(.archery, side: state.active, by: value) }
                        }.buttonStyle(.bordered)
                    }
                }
            }
            HStack(spacing: 30) {
                Button { undo() } label: { Label("undo", systemImage: "arrow.uturn.backward") }
                    .disabled(history.isEmpty).accessibilityIdentifier("onboarding_demo_undo")
                Button("reset") {
                    match = PracticeMatch(game)
                    history = []
                    VibrationManager.shared.vibrateLight()
                    track("reset")
                }.disabled(history.isEmpty)
            }
        }
        .buttonStyle(.plain)
        .simultaneousGesture(DragGesture(minimumDistance: 32).onEnded { value in
            if value.translation.width < -44, abs(value.translation.width) > abs(value.translation.height) * 1.5 { undo() }
        })
    }

    @ViewBuilder private func extraActions(_ side: Int) -> some View {
        if adjustable {
            HStack {
                ForEach([-1, 1], id: \.self) { amount in
                    Button(amount < 0 ? "−1" : "+1") {
                        edit("score") { $0.score(game, side: side, by: amount) }
                    }.frame(minWidth: 44, minHeight: 44)
                }
            }
        } else if game == .nineBall {
            let names = ["nine_ball_big_gold", "nine_ball_small_gold", "nine_ball_golden_nine", "nine_ball_normal_win", "nine_ball_handoff", "nine_ball_foul"]
            ForEach(names.indices, id: \.self) { index in
                Button(LocalizedStringKey(names[index])) {
                    edit("nine_ball_event") {
                        let awarded = index >= 4 ? 1 - side : side
                        $0.score(game, side: awarded, by: [10, 7, 4, 4, 1, 1][index]); $0.active = awarded
                    }
                }.font(.caption.bold()).padding(Theme.xs)
            }
        } else {
            HStack {
                ForEach(1...(game == .threeBasketball || game == .douniu ? 2 : 3), id: \.self) { points in
                    Button("+\(points)") { edit("score_button") { $0.score(game, side: side, by: points) } }
                        .padding(6).background(.white.opacity(0.2), in: Capsule())
                }
            }
            if game == .shengji {
                Button("shengji_claim_dealer") { edit("dealer") { $0.dealer = side } }
                    .fontWeight(match.dealer == side ? .heavy : .regular)
            }
        }
    }

    private var snookerActions: some View {
        VStack {
            HStack {
                ForEach(1...7, id: \.self) { points in
                    Button("\(points)") {
                        edit("pot_ball") {
                            guard points != 1 || $0.reds > 0 else { return }
                            if points == 1 { $0.reds -= 1 }
                            $0.scores[$0.active] += points; $0.breakPoints += points
                        }
                    }.frame(maxWidth: .infinity, minHeight: 32)
                        .background([Color.red, .yellow, .green, .brown, .blue, .pink, .black][points-1], in: Circle())
                        .foregroundStyle(points == 2 ? .black : .white)
                }
            }
            HStack {
                Button("snooker_foul_switch_turn") { edit("switch_turn") { $0.active = 1 - $0.active; $0.breakPoints = 0 } }
                Spacer()
                Button("nine_ball_foul") { edit("foul") { $0.active = 1 - $0.active; $0.scores[$0.active] += 4; $0.breakPoints = 0 } }
            }
        }
    }

    private func edit(_ action: String, _ apply: (inout PracticeMatch) -> Void) {
        var next = match; apply(&next)
        guard next != match else { return }
        history.append(match); match = next
        VibrationManager.shared.vibrateLight()
        track(action)
    }

    private func undo() {
        guard let previous = history.popLast() else { return }
        match = previous
        VibrationManager.shared.vibrateLight()
        track("undo")
    }

    private func track(_ action: String) {
        AppAnalytics.track(.onboardingDemo, parameters: [.actionName: .string(action), .gameType: .string(game.rawValue)])
    }
}

struct PracticeDevices: View {
    let match: PracticeMatch
    let game: GameType
    let watch: Bool
    var tap: ((Int) -> Void)? = nil
    private var clock: Bool { [.chess, .checkers, .go, .xiangqi].contains(game) }
    private var levels: Bool { [.guandan, .shengji].contains(game) }
    private func scoreText(_ side: Int) -> String {
        let n = match.scores[side]
        if clock { return String(format: "%d:%02d", n / 60, n % 60) }
        if levels { return PracticeMatch.levels[n] }
        if game == .tennis || game == .padel { return PracticeMatch.tennis[n] }
        return String(n)
    }


    var body: some View {
        Group {
            if tap == nil {
                HStack(spacing: 14) {
                    board(width: watch ? 192 : 248, height: watch ? 94 : 122, kind: .phone)
                    if watch { board(width: 74, height: 88, kind: .wrist) }
                }
                .frame(height: 136)
                .accessibilityHidden(true)
            } else {
                VStack(spacing: 24) {
                    if watch {
                        board(width: 112, height: 128, kind: .wrist).padding(.vertical, 22)
                    }
                    GeometryReader { geo in
                        let w = min(geo.size.width - 6, 354)
                        board(width: w, height: w * 0.49, kind: .phone)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }.frame(height: 178)
                }
            }
        }.environment(\.layoutDirection, .leftToRight)
    }

    private enum Device { case wrist, phone }

    private func board(width: CGFloat, height: CGFloat, kind: Device) -> some View {
        let wrist = kind == .wrist
        let radius = height * (wrist ? 0.24 : 0.16)
        let multi = match.scores.count > 2
        let scale = height * (multi ? 0.51 : 1)
        return Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(0..<(multi ? 2 : 1), id: \.self) { row in
                GridRow {
                    ForEach(0..<2, id: \.self) { column in
                        let side = row * 2 + column
                        if side < match.scores.count {
                            panel(side, scale: scale, wrist: wrist, interactive: tap != nil)
                        } else { Color.black }
                    }
                }
            }
        }
        .frame(width: width - 10, height: height - 10)
        .overlay {
            if match.sets != nil && game != .archery {
                let left = match.active == 0
                if wrist {
                    ServeTriangleIndicator(direction: left ? .right : .left, triangleSize: width * 0.055)
                        .frame(maxWidth: .infinity, alignment: left ? .leading : .trailing)
                        .allowsHitTesting(false)
                } else {
                    CenterLineServeIndicator(isLeftServing: left, triangleSize: height * 0.105)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: radius - 4))
        .padding(5)
        .background(.black, in: RoundedRectangle(cornerRadius: radius))
        .overlay(RoundedRectangle(cornerRadius: radius).stroke(.gray.gradient, lineWidth: 2))
        .overlay(alignment: .leading) {
            if kind == .phone { Capsule().fill(.black).frame(width: width * 0.027, height: height * 0.32).padding(.leading, 8) }
        }
        .background {
            if wrist {
                RoundedRectangle(cornerRadius: 14).fill(.gray.gradient).frame(width: width * 0.68, height: height * 1.32)
                Capsule().fill(.gray).frame(width: 6, height: height * 0.21).offset(x: width / 2, y: -height / 5)
            }
        }
        .shadow(color: .black.opacity(0.16), radius: 5, y: 4)
    }

    private func panel(_ side: Int, scale: CGFloat, wrist: Bool, interactive: Bool) -> some View {
        let name: String
        switch game {
        case .basketballTraining:
            name = NSLocalizedString(side == 0 ? "shot_training_made" : "shot_training_miss", comment: "")
        case .footballShootingTraining:
            name = NSLocalizedString(side == 0 ? "football_shooting_made" : "football_shooting_miss", comment: "")
        default:
            name = match.scores.count > 2
                ? String(format: NSLocalizedString("multi_score_player_default_format", comment: ""), side + 1)
                : NSLocalizedString(side == 0 ? "red_team" : "blue_team", comment: "")
        }
        return Button { tap?(side) } label: {
            VStack(spacing: 1) {
                Text(name).font(.system(size: scale * 0.10, weight: .semibold))
                Text(scoreText(side)).font(.system(size: scale * (wrist ? 0.23 : 0.34), weight: .bold)).monospacedDigit()
                if let sets = match.sets { Text(String(sets[side])).font(.system(size: scale * 0.12, weight: .bold)) }
                if match.active == side && (clock || game == .archery || game == .snooker || game == .nineBall) {
                    Circle().frame(width: 5, height: 5)
                } else { Color.clear.frame(height: 5) }
            }
            .lineLimit(1).minimumScaleFactor(0.35).padding(.horizontal, wrist ? 2 : 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity).foregroundStyle(.white)
            .contentShape(Rectangle())
        }
        .buttonStyle(PracticePanelButtonStyle())
        .background([Color.red, .blue, .orange, .purple][side].gradient, in: Rectangle())
        .allowsHitTesting(interactive)
        .accessibilityHidden(!interactive)
            .accessibilityIdentifier((wrist ? "onboarding_watch_side_" : "onboarding_demo_side_") + String(side))
    }
}

private struct PracticePanelButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.8 : 1)
    }
}
