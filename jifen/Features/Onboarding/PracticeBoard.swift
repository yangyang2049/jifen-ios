import SwiftUI
import ScoreCore

struct PracticeControls {
    @Binding var paused: Bool
    let undo: () -> Void
    let edit: (String, (inout PracticeMatch) -> Void) -> Void
}

struct PracticeBoard: View {
    let game: GameType
    let match: PracticeMatch
    let controls: PracticeControls
    let tap: (Int) -> Void
    let name: (Int) -> String
    let score: (Int) -> String
    @State private var stopped = false
    @State private var elapsed = 0
    @State private var shotDeadline: Int?
    @Environment(\.scenePhase) private var phase

    private var basketball: Bool { [.basketball, .threeBasketball].contains(game) }
    private var basketballMode: BasketballGameMode { game == .threeBasketball ? .threeXThree : .fiveVFive }
    private var clock: Bool { [.chess, .go, .xiangqi, .checkers].contains(game) }
    private var tennis: Bool { [.tennis, .padel, .softTennis].contains(game) }
    private var timed: Bool { basketball || game == .football || game == .football5v5 }
    private let dark = Color(red: 0.067, green: 0.094, blue: 0.153)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(match.scores.indices, id: \.self) { side in
                    if basketball && side == 1 { basketballClock }
                    column(side).frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background { Rectangle().fill(color(side)) }
                }
            }
            .overlay(alignment: .top) {
                if [.football, .football5v5, .archery, .boxing, .eightBall, .uno, .douniu].contains(game) {
                    header.allowsHitTesting(false)
                }
            }
            .overlay {
                if clock { clockButtons }
                else if game == .boxing || game == .doudizhu {
                    VStack {
                        Spacer()
                        Button { tap(0) } label: {
                            Image(systemName: "plus").font(.title3.bold()).frame(width: 36, height: 36)
                                .background(.black.opacity(0.42), in: Circle())
                        }.accessibilityLabel(Text("add_score")).padding(.bottom, Theme.Inset.compact)
                    }
                } else if match.tennisFinished {
                    Text("game_over_title").font(.caption.bold()).padding(Theme.Inset.small).background(.black, in: Capsule())
                } else if match.sets != nil {
                    CenterLineServeIndicator(isLeftServing: match.active == 0, triangleSize: 16)
                        .allowsHitTesting(false)
                }
            }
            if game == .snooker { snooker }
        }
        .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.38)
        .buttonStyle(PracticePanelButtonStyle())
        .onChange(of: match.scores) { _, _ in
            if basketball { shotDeadline = elapsed + BasketballMatchEngine.defaultShotSeconds(basketballMode) }
        }
        .task(id: phase) {
            guard timed && phase == .active else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                if !stopped { elapsed += 1 }
            }
        }
    }

    private func color(_ side: Int) -> Color {
        if clock { return side == match.active ? .green : Color(white: 0.2) }
        if game == .doudizhu { return [Color.red, .green, .blue][side] }
        if match.scores.count > 2 { return Color(hex: MultiScoreboardStyle.default.backgroundHex(index: side)) }
        if game == .footballShootingTraining { return Color(hex: ShotTrainingZonePalette.hex(made: side == 1)) }
        let theme = ScoreboardTheme.defaultTheme
        return Color(hex: side == 0 ? theme.leftPanelHex : theme.rightPanelHex)
    }

    private func title(_ side: Int) -> String {
        let left = side == 0
        let key: String
        switch game {
        case .football, .football5v5:
            key = left ? "team_home" : "team_away"
        case .go: key = left ? "timer_black_player" : "timer_white_player"
        case .chess: key = left ? "timer_white_player" : "timer_black_player"
        case .xiangqi, .checkers: key = left ? "timer_red_player" : "timer_black_player"
        case .douniu: return format("pair_player_no", side + 1)
        case .nineBall: return format("multi_score_player_default_format", side + 1)
        case .padel, .shuttlecock: key = left ? "doubles_red_a" : "doubles_blue_a"
        case .beachVolleyball:
            let a = NSLocalizedString(left ? "doubles_red_a" : "doubles_blue_a", comment: "")
            let b = NSLocalizedString(left ? "doubles_red_b" : "doubles_blue_b", comment: "")
            return a + " / " + b
        default: return name(side)
        }
        return NSLocalizedString(key, comment: "")
    }

    private func format(_ key: String, _ number: Int) -> String {
        String(format: NSLocalizedString(key, comment: ""), number)
    }

    private func time(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    @ViewBuilder private func column(_ side: Int) -> some View {
        if basketball { basketballSide(side) }
        else if game == .douniu { duel(side) }
        else if game == .footballShootingTraining {
            Button { tap(side) } label: {
                VStack(spacing: 0) {
                    number(side, 80)
                    Text(title(side)).font(.headline)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            }.accessibilityIdentifier("onboarding_demo_side_\(side)")
        }
        else if game == .nineBall || game == .snooker || game == .guandan || game == .shengji {
            VStack(spacing: 0) {
                HStack(spacing: 5) {
                    if game == .shengji && match.dealer == side { Image(systemName: "crown.fill").foregroundStyle(.yellow) }
                    if (game == .nineBall || game == .snooker) && match.active == side { Circle().fill(.yellow).frame(width: 9) }
                    Text(title(side)).font(.headline)
                }.frame(height: 40)
                number(side, 66).frame(maxHeight: .infinity)
                    .accessibilityIdentifier("onboarding_event_score_\(side)")
                switch game {
                case .nineBall: events(side)
                case .snooker:
                    Text(format("snooker_frame_break_format", 1, side == match.active ? match.breakPoints : 0))
                        .font(.caption.bold()).frame(height: 30)
                default:
                    if match.levelFinished { Text("game_over_title").frame(height: 52) }
                    else { levelButtons(side) }
                }
            }
        } else {
            Button { tap(side) } label: {
                VStack(spacing: 2) {
                    HStack(spacing: 3) {
                        if clock {
                            BoardTimerRoleIcon(gameType: game, playerID: side + 1)
                                .scaleEffect(0.66).frame(width: 24, height: 24)
                        }
                        Text(title(side)).font(.system(size: 16, weight: .semibold))
                    }
                        .padding(.top, game == .uno || game == .archery || game == .boxing || game == .eightBall || game == .football || game == .football5v5 ? Theme.Inset.header : 0)
                    HStack(spacing: 6) {
                        if (tennis || game == .shuttlecock) && side == 1 { games(side) }
                        number(side, clock ? 42 : (match.scores.count > 2 ? 47 : 84))
                        if (tennis || game == .shuttlecock) && side == 0 { games(side) }
                    }.frame(height: 84)
                    if match.sets != nil && !tennis && game != .shuttlecock { games(side) }
                    if game == .padel || game == .shuttlecock { Text(LocalizedStringKey(side == 0 ? "doubles_red_b" : "doubles_blue_b")) }
                    if clock { Text(game == .go ? " " : "+10″").font(.caption.bold()).opacity(0.8) }
                }
                .padding(.horizontal, match.scores.count > 2 ? Theme.Inset.compact : Theme.Inset.field)
                .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            }
            .disabled((clock || game == .archery) && side != match.active)
            .accessibilityIdentifier("onboarding_demo_side_\(side)")
        }
    }

    private func format(_ key: String, _ first: Int, _ second: Int) -> String {
        String(format: NSLocalizedString(key, comment: ""), first, second)
    }

    private func number(_ side: Int, _ size: CGFloat) -> some View {
        Text(score(side)).font(.system(size: size, weight: .bold, design: .rounded))
            .monospacedDigit().frame(maxWidth: .infinity)
    }

    private func games(_ side: Int) -> some View {
        VStack(spacing: 4) {
            Text(String(match.sets?[side] ?? 0)).font(.system(size: 28, weight: .bold)).opacity(0.8)
            if let state = match.tennisState, state.leftSets + state.rightSets > 0 {
                Text(String(side == 0 ? state.leftSets : state.rightSets)).font(.system(size: 19, weight: .bold))
                    .frame(width: 26, height: 24).background(Color.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 4))
            }
        }.padding(.horizontal, game == .shuttlecock ? Theme.Inset.row : (tennis ? Theme.Inset.mini : 0))
    }

    @ViewBuilder private var header: some View {
        Group {
            switch game {
            case .football: Text("1H  " + time(min(2700, 1455 + elapsed)))
            case .football5v5: Text("2H  " + time(max(0, 495 - elapsed)))
            case .archery:
                Text(String(format: NSLocalizedString("record_recap_archery_arrows_format", comment: ""),
                            match.rounds, match.arrows, 6))
            case .douniu:
                if match.scores.contains(where: { $0 >= 15 }) { Text("game_over_title") }
                else { Text(format("douniu_target_capsule", 15)) }
            case .boxing:
                if match.rounds >= 3 { Text("game_over_title") }
                else { Text(format("boxing_round_progress", match.rounds + 1, 3)) }
            case .eightBall:
                if match.scores.contains(5) { Text("game_over_title") }
                else { Text("\(Text("eight_ball_race_to")) 5") }
            case .uno: Text("\(Text("uno_target_score")) 500")
            default: EmptyView()
            }
        }.font(.caption2.bold()).padding(Theme.xs).background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 5))
    }

    private func duel(_ side: Int) -> some View {
        VStack(spacing: 0) {
            Text(title(side)).font(.headline).padding(.top, Theme.Inset.title)
            number(side, 76).frame(maxHeight: .infinity)
            HStack(spacing: 0) {
                ForEach(1...2, id: \.self) { value in
                    Button { controls.edit("score_button") { $0.score(.douniu, side: side, by: value) } } label: {
                        Text("+\(value)").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                            .background(.black.opacity(0.26), in: Rectangle()).border(.white.opacity(0.2))
                    }
                }
            }
        }
    }

    private var basketballClock: some View {
        let small = game != .basketball
        let remaining = max(0, (small ? 492 : 252) - elapsed)
        let deadline = shotDeadline ?? BasketballMatchEngine.defaultShotSeconds(basketballMode)
        let shot = remaining == 0 ? 0 : max(0, deadline - elapsed)
        return VStack(spacing: 4) {
            Text(small ? "3×3" : format("display_basketball_period", 2)).font(.caption.bold())
            Text(time(remaining)).font(.title3.bold()).monospacedDigit()
            Button { stopped.toggle() } label: {
                Image(systemName: stopped ? "play.fill" : "pause.fill").frame(width: 38, height: 38)
                    .background(.white.opacity(0.15), in: Circle())
            }.accessibilityLabel(Text(LocalizedStringKey(stopped ? "resume" : "pause")))
            .accessibilityIdentifier("onboarding_basketball_pause")
            .disabled(remaining == 0)
            Text("\(shot)″").bold().monospacedDigit().foregroundStyle(shot == 0 ? Color.red : .yellow)
                .accessibilityIdentifier("onboarding_basketball_shot_clock")
            HStack(spacing: 0) {
                ForEach(basketballMode.shotResetOptions, id: \.self) { seconds in
                    Button {
                        shotDeadline = elapsed + seconds
                        VibrationManager.shared.vibrateLight()
                    } label: {
                        Text(String(seconds)).font(.subheadline.bold()).foregroundStyle(.white)
                            .frame(maxWidth: small ? 52 : 32, minHeight: 32)
                            .background(.white.opacity(0.16), in: Capsule())
                            .frame(maxWidth: .infinity, minHeight: 40).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("basketball_shot_reset_\(seconds)")
                    .disabled(remaining == 0)
                }
            }
        }.frame(width: 80).frame(maxHeight: .infinity).background { Rectangle().fill(dark) }
    }

    private func basketballSide(_ side: Int) -> some View {
        VStack(spacing: 0) {
            Text(title(side)).font(.headline)
            HStack(spacing: 0) {
                if side == 0 { points(side) }
                number(side, 67).accessibilityIdentifier("onboarding_basketball_score_\(side)")
                if side == 1 { points(side) }
            }.padding(.horizontal, Theme.xs)
            Text(format("basketball_fouls_count", 0))
            Text(format("basketball_timeout_remaining", game == .basketball ? 2 : 1))
        }.font(.caption2)
    }

    private func points(_ side: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(1...(game == .basketball ? 3 : 2), id: \.self) { value in
                point(side, value)
            }
        }.frame(height: 114)
    }

    private func point(_ side: Int, _ value: Int) -> some View {
        Button {
            controls.edit("score_button") {
                $0.score(game, side: side, by: value)
            }
        } label: {
            Text("+\(value)").font(.subheadline.bold()).frame(width: 31, height: 31)
                .background(.white.opacity(0.22), in: Circle())
                .frame(maxWidth: 38, minHeight: 38).contentShape(Rectangle())
        }.accessibilityIdentifier("onboarding_demo_\(side)_\(value)")
    }

    private func levelButtons(_ side: Int) -> some View {
        HStack(spacing: 1) {
            if game == .shengji && match.dealer != side {
                Button {
                    controls.edit("dealer") { $0.score(.shengji, side: side, by: 0) }
                } label: {
                    Text(LocalizedStringKey(match.dealer == nil ? "shengji_claim_dealer" : "shengji_take_dealer"))
                        .font(.caption.bold()).padding(Theme.Inset.small).background(.white.opacity(0.2), in: Capsule())
                }
            }
            if game == .guandan || match.dealer != nil {
                ForEach(1...3, id: \.self) { point(side, $0) }
            }
        }.padding(.horizontal, Theme.xs).frame(height: 52)
    }

    private func events(_ side: Int) -> some View {
        let labels = ["nine_ball_big_gold", "nine_ball_small_gold", "nine_ball_golden_nine", "nine_ball_normal_win", "nine_ball_handoff", "nine_ball_foul"]
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 3), spacing: 0) {
            ForEach(labels.indices, id: \.self) { index in
                let slot = side * 6 + index
                Button {
                    controls.edit("nine_ball_event") {
                        let awarded = index >= 4 ? 1 - side : side
                        $0.scores[awarded] += [10, 7, 4, 4, 1, 1][index]
                        $0.active = awarded
                        $0.events[slot] += 1
                    }
                } label: {
                    VStack(spacing: 2) {
                        Text(LocalizedStringKey(labels[index]))
                        Text(String(match.events[slot])).bold()
                    }.font(.caption2).frame(maxWidth: .infinity, minHeight: 44)
                        .background(.black.opacity(0.1), in: Rectangle()).border(.white.opacity(0.15))
                }.accessibilityIdentifier("onboarding_nine_\(side)_\(index)")
            }
        }
    }

    private var snooker: some View {
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                ForEach(1...7, id: \.self) { value in
                    Button {
                        controls.edit("pot_ball") {
                            if value == 1 { $0.reds -= 1 }
                            $0.scores[$0.active] += value
                            $0.breakPoints += value
                        }
                    } label: {
                        Text(String(value)).bold().frame(width: 32, height: 32)
                            .foregroundStyle(value == 2 ? Color.black : .white)
                            .background([Color.red, .yellow, .green, .brown, .blue, .pink, .black][value-1].gradient, in: Circle())
                            .overlay(Circle().stroke(.white.opacity(0.3))).frame(maxWidth: .infinity, minHeight: 40)
                    }.disabled(value == 1 && match.reds == 0)
                }
            }
            HStack {
                Button("nine_ball_foul") {
                    controls.edit("foul") { $0.active = 1 - $0.active; $0.scores[$0.active] += 4; $0.breakPoints = 0 }
                }
                Spacer()
                Circle().fill(.red).frame(width: 11)
                Text("×\(match.reds)")
                Spacer()
                Button("snooker_foul_switch_turn") {
                    controls.edit("switch_turn") { $0.active = 1 - $0.active; $0.breakPoints = 0 }
                }
            }.font(.subheadline.bold()).padding(.horizontal, Theme.Inset.action).frame(height: 34)
        }.padding(.horizontal, Theme.Inset.small).background { Rectangle().fill(dark) }
    }

    private var clockButtons: some View {
        VStack {
            Button(action: controls.undo) { Image(systemName: "arrow.uturn.backward").frame(width: 42, height: 42) }
                .accessibilityLabel(Text("undo"))
            Spacer()
            Button { controls.paused.toggle() } label: {
                Image(systemName: controls.paused ? "play.fill" : "pause.fill").frame(width: 42, height: 42)
            }.accessibilityLabel(Text(LocalizedStringKey(controls.paused ? "resume" : "pause")))
        }.padding(.vertical, Theme.Inset.compact)
    }
}
