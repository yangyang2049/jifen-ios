import SwiftUI

struct PracticeMatch: Equatable {
    var scores: [Int]
    var sets: [Int]?
    var active = 0
    var arrows = 4
    var reds = 15
    var breakPoints = 0
    var dealer: Int?
    static let levels = ["2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A"]
    static let tennis = ["0", "15", "30", "40", "AD"]

    init(_ game: GameType) {
        switch game {
        case .tennis, .padel: scores = [1, 1]; sets = [2, 1]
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
            scores[side] += 9; active = other; arrows += 1
            if arrows == 6 {
                if scores[0] == scores[1] { sets?[0] += 1; sets?[1] += 1 }
                else { sets?[scores[0] > scores[1] ? 0 : 1] += 2 }
                scores = [0, 0]; arrows = 0
            }
        case .guandan, .shengji: scores[side] = min(Self.levels.count - 1, scores[side] + amount)
        case .badminton, .volleyball, .airVolleyball, .beachVolleyball, .pickleball, .squash, .shuttlecock, .pingpong, .softTennis, .foosball:
            scores[side] += 1
            let target: Int
            switch game {
            case .volleyball: target = 25
            case .pingpong, .pickleball, .squash: target = 11
            case .softTennis: target = 4
            case .foosball: target = 5
            default: target = 21
            }
            switch game {
            case .pingpong, .softTennis:
                if scores.reduce(0, +).isMultiple(of: 2) { active = 1 - active }
            case .foosball: active = other
            case .shuttlecock: break
            default: active = side
            }
            if scores[side] >= target && scores[side] - scores[other] >= (game == .foosball ? 1 : 2) {
                sets?[side] += 1; scores = [0, 0]
            }
        default: scores[side] += amount
        }
    }
}

struct FirstRunPractice: View {
    let game: GameType
    @State private var match: PracticeMatch
    @State private var history: [PracticeMatch] = []
    init(game: GameType) { self.game = game; _match = State(initialValue: PracticeMatch(game)) }

    private var clock: Bool { [.chess, .checkers, .go, .xiangqi].contains(game) }
    private var levels: Bool { game == .shengji || game == .guandan }
    private var cue: Bool { game == .snooker || game == .nineBall }

    var body: some View {
        VStack(spacing: 18) {
            Text("onboarding_practice").font(.title.bold())
            Label { Text(game.displayName) } icon: { AppCatalogIcon(gameType: game, size: 26) }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(match.scores.indices, id: \.self) { side in
                    VStack(spacing: 6) {
                        Button {
                            edit("score") { state in
                                if cue { state.active = side }
                                else { state.score(game, side: side, by: match.scores.count > 2 ? 10 : 1) }
                            }
                        } label: {
                            VStack(spacing: 6) {
                                Text(match.scores.count <= 2 ? NSLocalizedString(side == 0 ? "red_team" : "blue_team", comment: "") :
                                        String(format: NSLocalizedString("multi_score_player_default_format", value: "Player %d", comment: ""), side + 1))
                                    .font(.subheadline.bold())
                                Text(scoreText(side)).font(.system(size: 48, weight: .bold, design: .rounded))
                                    .lineLimit(1).minimumScaleFactor(0.45).monospacedDigit()
                                if let sets = match.sets { Text("\(sets[side])").font(.headline.monospacedDigit()) }
                                if (clock || cue || match.sets != nil) && match.active == side {
                                    Image(systemName: "circle.fill").font(.caption2)
                                }
                            }.frame(maxWidth: .infinity, minHeight: 114)
                        }.accessibilityIdentifier("onboarding_demo_side_\(side)")
                        if game == .basketball || game == .threeBasketball || levels || game == .nineBall {
                            extraActions(side)
                        }
                    }
                    .padding(10).frame(maxWidth: .infinity)
                    .foregroundStyle(.white)
                    .background([Color.red, .blue, .orange, .purple][side].gradient,
                                in: RoundedRectangle(cornerRadius: 16))
                }
            }
            if game == .snooker { snookerActions }
            Button { undo() } label: { Label("undo", systemImage: "arrow.uturn.backward") }
                .disabled(history.isEmpty).accessibilityIdentifier("onboarding_demo_undo")
        }
        .buttonStyle(.plain)
        .simultaneousGesture(DragGesture(minimumDistance: 32).onEnded { value in
            if value.translation.width < -44, abs(value.translation.width) > abs(value.translation.height) * 1.5 { undo() }
        })
    }

    @ViewBuilder private func extraActions(_ side: Int) -> some View {
        if game == .nineBall {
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
                ForEach(1...(game == .threeBasketball ? 2 : 3), id: \.self) { points in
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

    private func scoreText(_ side: Int) -> String {
        let n = match.scores[side]
        if clock { return String(format: "%d:%02d", n / 60, n % 60) }
        if levels { return PracticeMatch.levels[n] }
        if game == .tennis || game == .padel { return PracticeMatch.tennis[n] }
        return String(n)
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
