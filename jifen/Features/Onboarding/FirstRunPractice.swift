import SwiftUI
import ScoreCore

struct PracticeMatch: Equatable {
    let sport: GameType
    var scores: [Int]
    var sets: [Int]?
    var active = 0
    private(set) var serveChanged = false
    private var openingServer = 0
    var arrows = 4
    var reds = 15
    var breakPoints = 0
    var rounds = 1
    var events = Array(repeating: 0, count: 12)
    private var tiers = ShengjiTierState()
    private var guandan = GuandanMatchState(phase: .playing, redTeam: .init(name: ""), blueTeam: .init(name: ""))
    var dealer: Int? { tiers.dealer.map { $0 == .left ? 0 : 1 } }
    var levelFinished: Bool { tiers.finished || guandan.phase == .finished }
    static let levels = ["2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A"]
    private(set) var tennisState: TennisMatchState?
    var tennisFinished: Bool { tennisState?.finished == true || (sport == .softTennis && sets?.contains(4) == true) }
    static let tennis = ["0", "15", "30", "40", "AD"]

    init(_ game: GameType) {
        sport = game
        switch game {
        case .tennis, .padel:
            scores = [1, 1]; sets = [2, 1]; active = 1
            var state = TennisMatchState(leftName: "", rightName: "",
                                         rules: .init(autoChangeSides: false, familyProfile: game == .padel ? .padel : .tennis))
            state.leftSets = 1
            state.servingSide = .right
            state.leftGames = 2
            state.rightGames = 1
            state.leftPoints = 1
            state.rightPoints = 1
            tennisState = state
        case .footballShootingTraining: scores = [3, 7]
        case .simpleScore: scores = [3, 2]
        case .multiScoreboard: scores = [5, 3, 2, 4]
        case .douniu: scores = [5, 4]
        case .basketball: scores = [42, 38]
        case .threeBasketball: scores = [8, 6]
        case .pingpong: scores = [7, 5]; sets = [1, 0]
        case .volleyball: scores = [14, 12]; sets = [1, 1]
        case .football, .football5v5: scores = [1, 0]
        case .snooker: scores = [24, 18]
        case .eightBall: scores = [1, 1]
        case .billiards, .foosball: scores = [3, 2]; if game == .foosball { sets = [1, 0] }
        case .nineBall: scores = [5, 4]
        case .pickleball: scores = [6, 4]; sets = [1, 0]
        case .softTennis: scores = [2, 1]; sets = [1, 0]
        case .archery: scores = [18, 17]; sets = [2, 0]; rounds = 2
        case .boxing: scores = [10, 9]; sets = [1, 0]
        case .guandan, .shengji: scores = [0, 0]
        case .doudizhu: scores = [20, 10, 30]
        case .uno: scores = [45, 65]
        case .go: scores = [3600, 3600]
        case .xiangqi: scores = [600, 600]
        case .chess, .checkers: scores = [900, 900]
        default: scores = [5, 3]; sets = [1, 0]
        }
    }

    mutating func score(_ game: GameType, side: Int, by amount: Int = 1) {
        guard game == sport, scores.indices.contains(side), !tennisFinished else { return }
        let other = side == 0 ? 1 : 0
        switch game {
        case .tennis, .padel:
            guard var state = tennisState, let games = sets else { return }
            state.leftPoints = scores[0]
            state.rightPoints = scores[1]
            state.leftGames = games[0]
            state.rightGames = games[1]
            state = TennisMatchReducer().reduce(state: state, intent: .pointWon(side == 0 ? .left : .right), at: 0).state
            tennisState = state
            scores = [state.leftPoints, state.rightPoints]
            sets = [state.leftGames, state.rightGames]
            active = state.servingSide == .left ? 0 : 1
        case .chess, .checkers, .go, .xiangqi:
            guard side == active else { return }
            scores[side] = max(0, scores[side] + (game == .go ? 0 : 10)); active = other
        case .archery:
            guard side == active else { return }
            scores[side] += amount; active = other; arrows += 1
            if arrows == 6 {
                if scores[0] == scores[1] { sets?[0] += 1; sets?[1] += 1 }
                else { sets?[scores[0] > scores[1] ? 0 : 1] += 2 }
                scores = [0, 0]; arrows = 0; rounds += 1
            }
        case .doudizhu:
            for i in scores.indices { scores[i] += i == side ? 20 : -10 }
        case .uno: scores[side] += 10
        case .eightBall: if !scores.contains(5) { scores[side] += 1 }
        case .boxing, .billiards: scores[side] = max(0, scores[side] + amount)
        case .shengji:
            let player: ScoreCore.MatchSide = side == 0 ? .left : .right
            let intent: ShengjiTierIntent = dealer == nil ? .claimDealer(player) : .resolveRound(winner: player, delta: amount)
            tiers = ShengjiTierReducer().reduce(state: tiers, intent: intent, at: 0).state
            scores = [tiers.leftIndex, tiers.rightIndex].map { min($0, Self.levels.count - 1) }
        case .guandan:
            let reducer = GuandanSessionReducer()
            let round = reducer.reduce(state: guandan, intent: .beginRoundResult(winner: side == 0 ? .red : .blue), at: 0)
            guandan = reducer.reduce(state: round.state, intent: .applyRoundSettlement(step: amount), at: 0).state
            scores = [guandan.redTeam, guandan.blueTeam].map { Self.levels.firstIndex(of: $0.currentRank) ?? 0 }
        case .badminton, .volleyball, .airVolleyball, .beachVolleyball, .pickleball, .squash, .shuttlecock, .pingpong, .softTennis, .foosball:
            // In traditional singles the receiver first earns the serve, without a point.
            serveChanged = game == .pickleball && side != active
            if serveChanged {
                active = side
                return
            }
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
            case .shuttlecock: active = side
            default: active = side
            }
            if (scores[side] >= target && scores[side] - scores[other] >= (game == .foosball ? 1 : 2)) || (game == .badminton && scores[side] == 30) {
                sets?[side] += 1; scores = [0, 0]
                switch game {
                case .pickleball: active = openingServer
                case .pingpong, .softTennis, .volleyball, .airVolleyball, .beachVolleyball:
                    openingServer = 1 - openingServer
                    active = openingServer
                default: break
                }
            }
        case .douniu: if !scores.contains(where: { $0 >= 15 }) { scores[side] += amount }
        default: scores[side] += amount
        }
    }
}

struct FirstRunPractice: View {
    let game: GameType
    @Binding var match: PracticeMatch
    @Binding var history: [PracticeMatch]

    private var clock: Bool { [.chess, .checkers, .go, .xiangqi].contains(game) }
    @State private var picker = false
    @State private var left = 10
    @State private var right = 9
    @State private var winners = [false, false, false]
    @State private var base = 1
    @State private var power = 0
    @State private var paused = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: 18) {
            Text("onboarding_practice").font(.title.bold())
            Label { Text(game.displayName) } icon: { AppCatalogIcon(gameType: game, size: 26) }
            Text("onboarding_intro").font(.subheadline).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            PracticeDevices(match: match, game: match.sport, watch: false, canUndo: !history.isEmpty,
                            controls: PracticeControls(paused: $paused, undo: undo, edit: edit), tap: tap)
                .simultaneousGesture(DragGesture(minimumDistance: 32).onEnded { value in
                    if value.translation.width < -44, abs(value.translation.width) > abs(value.translation.height) * 1.5 { undo() }
                })
            HStack(spacing: 30) {
                Button { undo() } label: { Label("undo", systemImage: "arrow.uturn.backward") }
                    .disabled(history.isEmpty).accessibilityIdentifier("onboarding_demo_undo")
                Button("reset") {
                    match = PracticeMatch(game)
                    history = []
                    paused = false
                    VibrationManager.shared.vibrateLight()
                    track("reset")
                }.disabled(history.isEmpty)
            }
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $picker) {
            scorePicker.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        }
        .task(id: clock && !paused && phase == .active) {
            guard clock && !paused && phase == .active else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard match.scores[match.active] > 0 else { paused = true; return }
                match.scores[match.active] -= 1
            }
        }
    }

    private func tap(_ side: Int) {
        switch game {
        case .archery:
            if side == match.active { picker = true }
        case .boxing:
            if match.rounds < 3 { left = 10; right = 9; picker = true }
        case .doudizhu:
            winners = [false, false, false]; winners[side] = true; picker = true
        case .snooker, .nineBall, .shengji, .guandan: break
        default:
            guard !clock || (!paused && match.scores[side] > 0) else { return }
            edit("score") { $0.score(game, side: side) }
        }
    }

    @ViewBuilder private var scorePicker: some View {
        if game == .boxing {
            BoxingRoundDialog(leftTeamName: NSLocalizedString("red_team", comment: ""),
                              rightTeamName: NSLocalizedString("blue_team", comment: ""),
                              leftScore: $left, rightScore: $right, onConfirm: {
                edit("round") {
                    $0.scores[0] += left
                    $0.scores[1] += right
                    if left != right { $0.sets?[left > right ? 0 : 1] += 1 }
                    $0.rounds += 1
                }
                picker = false
            }, onCancel: { picker = false })
        } else if game == .archery {
            VStack {
                Text(LocalizedStringKey(match.active == 0 ? "archer_a" : "archer_b")).font(.headline)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4)) {
                    ForEach((0...10).reversed(), id: \.self) { value in
                        Button {
                            edit("score") { $0.score(.archery, side: $0.active, by: value) }
                            picker = false
                        } label: {
                            Text(value == 0 ? "M" : String(value)).bold().frame(width: 48, height: 48)
                                .foregroundStyle(value >= 9 || value <= 2 ? Color.black : .white)
                                .background([Color.white, .white, .white, .black, .black, .blue, .blue, .red, .red, .yellow, .yellow][value], in: Circle())
                                .overlay(Circle().stroke(.gray))
                        }
                    }
                }
                Button("cancel") { picker = false }
            }.padding()
        } else {
            Form {
                Section("doudizhu_select_one_or_two_winners") {
                    ForEach(0..<3, id: \.self) { i in
                        Toggle(String(format: NSLocalizedString("multi_score_player_default_format", comment: ""), i+1), isOn: $winners[i])
                    }
                }
                Stepper("\(Text("doudizhu_base_score"))  \(base)", value: $base, in: 1...3)
                Stepper("\(Text("doudizhu_multiplier"))  ×\(1 << power)", value: $power, in: 0...5)
                Button("confirm") {
                    edit("round") {
                        $0.scores = DoudizhuScoreReducer().reduce(state: .init(scores: $0.scores),
                            intent: .confirmRound(winners: winners, baseScore: base, multiplierPower: power), at: 0).state.scores
                    }
                    picker = false
                }.disabled(!winners.contains(true) || !winners.contains(false))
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
    var canUndo = false
    var controls: PracticeControls?
    var tap: ((Int) -> Void)? = nil
    private var clock: Bool { [.chess, .checkers, .go, .xiangqi].contains(game) }
    private var levels: Bool { [.guandan, .shengji].contains(game) }
    private func scoreText(_ side: Int) -> String {
        let n = match.scores[side]
        if clock {
            return n >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, (n / 60) % 60, n % 60)
                : String(format: "%02d:%02d", n / 60, n % 60)
        }
        if levels { return PracticeMatch.levels[n] }
        if let tennis = match.tennisState, !tennis.isTieBreak { return PracticeMatch.tennis[n] }
        return String(n)
    }


    func membershipPreview(showWatch: Bool) -> some View {
        HStack(spacing: 14) {
            board(width: watch ? 192 : 248, height: watch ? 94 : 122, kind: .phone)
                .offset(x: watch && !showWatch ? 44 : 0)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(game.displayName))
                .accessibilityIdentifier("onboarding_preview_phone")
            if watch {
                board(width: 74, height: 88, kind: .wrist)
                    .scaleEffect(showWatch ? 1 : 0.78)
                    .opacity(showWatch ? 1 : 0)
                    .offset(y: showWatch ? 0 : 10)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: "Apple Watch"))
                    .accessibilityIdentifier("onboarding_preview_watch")
                    .accessibilityHidden(!showWatch)
            }
        }
        .frame(height: 136)
        .environment(\.layoutDirection, .leftToRight)
    }

    var body: some View {
        VStack(spacing: 8) {
            practiceHint
            GeometryReader { geo in
                board(width: geo.size.width, height: geo.size.height, kind: .phone)
            }
            .frame(height: minimumHeight)
        }
        .frame(maxWidth: 354)
        .environment(\.layoutDirection, .leftToRight)
    }

    private var minimumHeight: CGFloat {
        switch game {
        case .nineBall: 232
        case .snooker: 220
        case .basketball, .threeBasketball, .douniu: 192
        case .shengji, .guandan: 180
        default: 176
        }
    }

    private var practiceHint: some View {
        let serveChanged = game == .pickleball && match.serveChanged
        let undo = canUndo && !clock && !serveChanged
        let basketball = [.basketball, .threeBasketball, .douniu].contains(game)
        let usesButtons = basketball || [.snooker, .nineBall, .shengji, .guandan].contains(game)
        let key: LocalizedStringKey
        if undo { key = "onboarding_hint_swipe_undo" }
        else if game == .pickleball { key = serveChanged ? "record_serve_changed" : "group_side_out_scoring" }
        else if clock { key = "timer_tap_to_switch" }
        else if usesButtons || game == .doudizhu || game == .boxing { key = "onboarding_hint_button" }
        else if game == .football || game == .football5v5 { key = "hint_goal" }
        else if game == .eightBall || game == .billiards { key = "hint_rack" }
        else { key = "hint_score" }
        let anchor: CGFloat
        if undo { anchor = 0.5 }
        else if basketball { anchor = 0.19 }
        else if usesButtons || game == .boxing || game == .doudizhu { anchor = 0.5 }
        else if (clock || game == .pickleball) && match.active == 1 { anchor = 0.75 }
        else { anchor = 0.25 }
        let color = Color(red: 31 / 255, green: 41 / 255, blue: 55 / 255)
        return PracticeHintLayout(anchor: anchor) {
            Text(key)
                .font(.subheadline.weight(.medium)).foregroundStyle(.white)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Theme.Inset.section).padding(.vertical, Theme.Inset.chip)
                .background(color, in: RoundedRectangle(cornerRadius: 18))
                .accessibilityIdentifier(undo ? "onboarding_demo_undo_hint" : "onboarding_demo_hint")
            Image(systemName: "arrowtriangle.down.fill")
                .resizable().foregroundStyle(color).frame(width: 14, height: 8)
                .accessibilityHidden(true)
        }
        .allowsHitTesting(false)
    }

    private enum Device { case wrist, phone }

    private func board(width: CGFloat, height: CGFloat, kind: Device) -> some View {
        let wrist = kind == .wrist
        let radius = height * (wrist ? 0.24 : 0.16)
        let multi = match.scores.count > 2
        let scale = height * (multi ? 0.51 : 1)
        return Group {
            if !wrist, let controls {
                PracticeBoard(game: game, match: match, controls: controls, tap: { tap?($0) },
                              name: name, score: scoreText)
            } else {
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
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
                    if match.sets != nil && game != .archery && game != .boxing {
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
            }
        }
        .frame(width: width - 10, height: height - 10)
        .clipShape(RoundedRectangle(cornerRadius: radius - 4))
        .padding(Theme.Inset.compact)
        .background(.black, in: RoundedRectangle(cornerRadius: radius))
        .overlay(RoundedRectangle(cornerRadius: radius).stroke(.gray.gradient, lineWidth: 2))
        .overlay(alignment: .leading) {
            // 挖孔向屏内偏移，避免与屏幕左边缘/中框叠在一起（对齐鸿蒙 FirstRunGuide PhoneNotch 与安卓 OnboardingScoreboard 的 offset 5,6）。
            if kind == .phone { Capsule().fill(.black).frame(width: 4, height: 22).offset(x: 5, y: 6).allowsHitTesting(false) }
        }
        .background {
            if wrist {
                RoundedRectangle(cornerRadius: 14).fill(.gray.gradient).frame(width: width * 0.68, height: height * 1.32)
                Capsule().fill(.gray).frame(width: 6, height: height * 0.21).offset(x: width / 2, y: -height / 5)
            }
        }
        .shadow(color: .black.opacity(0.16), radius: 5, y: 4)
    }

    private func name(_ side: Int) -> String {
        let name: String
        switch game {
        case .pingpong, .badminton, .tennis, .softTennis, .pickleball, .squash, .billiards, .eightBall, .snooker, .foosball:
            name = NSLocalizedString(side == 0 ? "player_a" : "player_b", comment: "")
        case .archery:
            name = NSLocalizedString(side == 0 ? "archer_a" : "archer_b", comment: "")
        case .basketball, .threeBasketball, .volleyball, .airVolleyball, .guandan, .shengji:
            name = NSLocalizedString(side == 0 ? "team_a" : "team_b", comment: "")
        case .uno:
            let format = NSLocalizedString("multi_score_player_default_format", comment: "")
            name = [side * 2 + 1, side * 2 + 2].map { String(format: format, $0) }.joined(separator: " / ")
        case .footballShootingTraining:
            name = NSLocalizedString(side == 0 ? "football_shooting_miss" : "football_shooting_made", comment: "")
        default:
            name = match.scores.count > 2
                ? String(format: NSLocalizedString("multi_score_player_default_format", comment: ""), side + 1)
                : NSLocalizedString(side == 0 ? "red_team" : "blue_team", comment: "")
        }
        return name
    }

    private func panel(_ side: Int, scale: CGFloat, wrist: Bool, interactive: Bool) -> some View {
        let name = name(side)
        return Button { tap?(side) } label: {
            let showTurn = match.active == side && (clock || game == .archery || game == .snooker || game == .nineBall)
            Group {
                if wrist {
                    // Anchor the score independently of the name, set count and turn marker.
                    let rowOffset = scale * 0.24
                    ZStack {
                        Text(name).font(.system(size: scale * 0.08, weight: .semibold))
                            .offset(y: -rowOffset)
                        if let tennis = match.tennisState {
                            let wins = side == 0 ? tennis.leftSets : tennis.rightSets
                            HStack(spacing: 1.5) {
                                ForEach(0..<wins, id: \.self) { _ in
                                    Circle().fill(.white.opacity(0.65)).frame(width: 3, height: 3)
                                }
                            }.offset(y: -scale * 0.15)
                        }
                        Text(scoreText(side)).font(.system(size: scale * 0.23, weight: .bold)).monospacedDigit()
                        if let sets = match.sets, match.tennisState == nil || sets != [0, 0] {
                            Text(String(sets[side])).font(.system(size: scale * 0.12, weight: .bold))
                                .offset(y: rowOffset)
                        }
                        if showTurn {
                            Circle().frame(width: 4, height: 4)
                                .offset(y: match.sets == nil ? rowOffset : scale * 0.36)
                        }
                    }
                } else {
                    VStack(spacing: 1) {
                        Text(name).font(.system(size: scale * 0.10, weight: .semibold))
                        Text(scoreText(side)).font(.system(size: scale * 0.34, weight: .bold)).monospacedDigit()
                        if let sets = match.sets { Text(String(sets[side])).font(.system(size: scale * 0.12, weight: .bold)) }
                        if showTurn { Circle().frame(width: 5, height: 5) }
                        else { Color.clear.frame(height: 5) }
                    }
                }
            }
            .lineLimit(1).minimumScaleFactor(0.35).padding(.horizontal, wrist ? Theme.Inset.tight : Theme.Inset.control)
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

/// Keep translated text inside the board while pointing at the same score panel.
private struct PracticeHintLayout: Layout {
    let anchor: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let label = subviews[0].sizeThatFits(.init(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? label.width, height: label.height + 7)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let labelProposal = ProposedViewSize(width: bounds.width, height: nil)
        let width = subviews[0].sizeThatFits(labelProposal).width
        let tip = bounds.minX + bounds.width * anchor
        let x = max(bounds.minX, min(tip - width / 2, bounds.maxX - width))
        subviews[0].place(at: CGPoint(x: x, y: bounds.minY), proposal: labelProposal)
        subviews[1].place(at: CGPoint(x: tip, y: bounds.maxY), anchor: .bottom, proposal: .unspecified)
    }
}

struct PracticePanelButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        // A regular button can fire on release after a swipe inside its bounds.
        configuration.label
            .onTapGesture { configuration.trigger() }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { configuration.trigger() }
    }
}
