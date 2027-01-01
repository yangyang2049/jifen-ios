import SwiftUI
import ScoreCore

typealias RoomFields = [String: CoScoreJSON]

enum SpecialtyAction: Hashable {
    case score(seat: Int, delta: Int)
    case rename(seat: Int, name: String)
    case playerEdit(seat: Int, name: String?, score: Int?)
    case roomTitle(String?)
    case snooker(CoScoreJSON)
    case snookerUndo(expectedVersion: Int)
    case shot(points: Int, made: Bool)
    case uno(seat: Int, numbers: Int, actions: Int, wild40: Int, wild50: Int)
    case landlord(seat: Int, otherWinners: Bool, base: Int, multiplier: Int)
    case landlordRound(winners: [Bool], base: Int, multiplier: Int)
    case guandanCorrection(red: String, blue: String, redRank: String, blueRank: String)
    case boxing(left: Int, right: Int)
    case nineBall(seat: Int, event: Int, payer: Int?, next: Int?, interrupted: Bool = false)
    case nineBallPenalty(seat: Int, amount: Int, receiver: String, blackNine: Bool, name: String?, blackGold: Bool = false, endRack: Bool = false)
    case sport(String, Int, Int)
}

struct SpecialtyControl: Identifiable {
    let label: String
    let action: SpecialtyAction
    var id: SpecialtyAction { action }
}

struct SpecialtyProjection {
    var names: [String]
    var scores: [Int]
    var sets: [Int]? = nil
    var sport: [String: ScoreboardDisplayValue] = [:]
    var finished = false
    var usesPlayers = false
    var controls: [SpecialtyControl] = []
    var winner: String? = nil
    var manualEnd = false
}

@MainActor
protocol SpecialtyRules {
    var game: String { get }
    var codec: String { get }
    func revisionKey(_ root: RoomFields, action: SpecialtyAction) -> CoScoreJSON?
    /// Settlements bound to a hand/series decision; non-UNO rules use revisionKey instead.
    func roundSettlementActions(_ root: RoomFields) -> [SpecialtyAction]
    func seed(_ setup: SportsSetupResult, at: Int) -> RoomFields?
    func project(_ root: RoomFields) -> SpecialtyProjection?
    func apply(_ action: SpecialtyAction, to root: RoomFields, at: Int) -> RoomFields?
    /// True when a retained timeline entry cannot be replayed by this build.
    func timelineUnreadable(_ root: RoomFields) -> Bool
}

extension SpecialtyRules {
    func roundSettlementActions(_ root: RoomFields) -> [SpecialtyAction] { [] }
    func revisionKey(_ root: RoomFields, action: SpecialtyAction) -> CoScoreJSON? { nil }
    func timelineUnreadable(_ root: RoomFields) -> Bool { false }
}

@MainActor
enum NativeSpecialtyRoomCatalog {
    nonisolated static let gameTypes: Set<String> = ["basketball_training", "multi_scoreboard", "uno", "guandan", "doudizhu", "shengji",
         "pickleball","pickleball_doubles","foosball","foosball_doubles","archery_dual","boxing","eight_ball","nine_ball","snooker"]
    static func adapter(for gameType: String) -> NativeSpecialtyAdapter? {
        switch gameType {
        case "pickleball","pickleball_doubles","foosball","foosball_doubles","archery_dual":
            return NativeSpecialtyAdapter(NativeRoomCourtRules(game:gameType))
        case "boxing": return NativeSpecialtyAdapter(BoxingRoomRules())
        case "eight_ball", "snooker": return NativeSpecialtyAdapter(CueRoomRules(game: gameType))
        case "nine_ball": return NativeSpecialtyAdapter(NineBallRoomRules())
        case "guandan","doudizhu","shengji": return NativeSpecialtyAdapter(CardRoomRules(game:gameType))
        case "basketball_training": return NativeSpecialtyAdapter(TrainingRoomRules())
        case "multi_scoreboard", "uno": return NativeSpecialtyAdapter(MultiRoomRules(game: gameType))
        default: return nil
        }
    }

    static func initial(gameType: GameType, setup: SportsSetupResult) -> (any NativeRoomProjectAdapter, CoScoreProjectState)? {
        let wireID = gameType.scoreCoreGameType(isSingles: setup.isSingles ?? true)?.rawValue ?? gameType.canonicalScoreboardIdentifier
        guard let adapter = adapter(for: wireID),
              let payload = adapter.rules.seed(setup, at: Int(Date().timeIntervalSince1970 * 1000)) else { return nil }
        let state = CoScoreProjectState(codec: adapter.rules.codec, payload: .object(payload))
        return adapter.accepts(state) ? (adapter, state) : nil
    }
}

@MainActor
final class NativeSpecialtyAdapter: NativeRoomProjectAdapter {
    let rules: any SpecialtyRules
    init(_ rules: any SpecialtyRules) { self.rules = rules }
    var gameType: String { rules.game }
    func data(_ state: CoScoreProjectState) -> RoomFields? {
        guard state.codec == rules.codec else { return nil }
        return CoScoreS1WireCodec.unpackProjectScorePayload(state.payload)
    }
    func accepts(_ state: CoScoreProjectState) -> Bool { data(state).flatMap(rules.project) != nil }
    func reduce(_ action: SpecialtyAction, project: CoScoreProjectState, at: Int) -> CoScoreProjectState? {
        guard let base = data(project), rules.project(base) != nil, !rules.timelineUnreadable(base),
              let next = rules.apply(action, to: base, at: at), next != base else { return nil }
        // The Android multiplayer and cue codecs decode their room object directly.
        let rawCodecs = ["s3.multi.v1", "s2.eight-ball.v1", "s2.nine-ball.v1", "s2.snooker.v1"]
        guard let payload = rawCodecs.contains(rules.codec) ? CoScoreJSON.object(next) : RoomWirePacking.pack(next) else { return nil }
        return CoScoreProjectState(codec: rules.codec, payload: payload)
    }
    func display(_ project: CoScoreProjectState) -> ScoreboardDisplayState? {
        guard let root = data(project), let view = rules.project(root), view.names.count == view.scores.count else { return nil }
        // 与房主端 / Android MULTI_PLAYER_GRID_COLORS 共用同一 12 色顺序，只读投影不能另起一套调色板。
        let colors = MultiScoreboardStyle.colorfulPalette.map { "#" + $0 }
        let players: [ScoreboardDisplayPlayer]?
        if view.usesPlayers {
            players = view.names.indices.map { i in
                ScoreboardDisplayPlayer(id: "player_\(i)", name: view.names[i], score: view.scores[i], order: i, color: colors[i % colors.count])
            }
        } else {
            players = (rules as? NativeRoomCourtRules)?.displayPlayers(root)
        }
        let teams = view.usesPlayers ? [] : view.names.indices.map { i in
            ScoreboardDisplayTeam(id: "team_\(i)", name: view.names[i], score: view.scores[i],
                                  sets: view.sets?[i], color: colors[i % colors.count], order: i)
        }
        let appearance = ScoreboardAppearanceSnapshot.current(styleID: ScoreboardStyleID(gameType: GameType.allCases.first(where: { $0.canonicalScoreboardIdentifier == gameType }) ?? .simpleScore))
        return ScoreboardDisplayState(gameType: gameType, orientation: .landscape,
            layoutKind: gameType == "basketball_training" ? .shotTrainingGrid : .resolve(gameID: gameType, playerCount: view.names.count),
            teams: teams, matchTitle: view.sport["matchTitle"]?.stringValue, players: players, sportState: view.sport, appearance: .init(snapshot: appearance),
            result: view.finished ? .init(ended: true, manualEnd: view.manualEnd, winnerID: view.winner) : nil, updatedAt: UInt64(Date().timeIntervalSince1970 * 1000))
    }

}

extension CoScoreJSON {
    nonisolated static func n(_ value: Int) -> Self { .number(Double(value)) }
    var roomInt: Int? { if case .number(let value) = self { return Int(exactly: value) }; return nil }
}

extension NativeRoomProjectBridge {
    /// A dialog can pass the frame it opened on to pin its command to that round.
    @discardableResult
    func submitSpecialty(_ action: SpecialtyAction, from displayed: CoScoreProjectState? = nil) -> Bool {
        guard let adapter = adapter as? NativeSpecialtyAdapter,
              let root = adapter.data(displayed ?? projected),
              let openingRoot = adapter.data(projected),
              !adapter.rules.timelineUnreadable(root), !adapter.rules.timelineUnreadable(openingRoot) else { return false }
        let expected = adapter.rules.revisionKey(root, action: action)
        var roundAction: SpecialtyAction?
        if case .uno = action {
            guard adapter.rules.revisionKey(openingRoot, action: action) == expected else {
                rejectRound(action)
                return false
            }
            roundAction = action
        }
        let now = Int(Date().timeIntervalSince1970 * 1_000)
        return enqueue({ project in
            guard let root = adapter.data(project),
                  adapter.rules.revisionKey(root, action: action) == expected else { return nil }
            return adapter.reduce(action, project: project, at: now)
        }, roundAction: roundAction)
    }
}

extension View {
    @ViewBuilder
    func observeSpecialtyRoom(_ room: NativeRoomProjectBridge?, onUpdate: @escaping (RoomFields) -> Void) -> some View {
        if let room, let adapter = room.adapter as? NativeSpecialtyAdapter {
            onReceive(room.$projected) { state in
                if let root = adapter.data(state) { onUpdate(root) }
            }
        } else {
            self
        }
    }
}

struct RoomSeriesChoiceView: View {
    @ObservedObject var room: NativeRoomProjectBridge
    @Binding var manualEnd: Bool
    @State private var choiceSize = CGSize.zero
    @State private var blockingLateTap = false

    init(room: NativeRoomProjectBridge, manualEnd: Binding<Bool> = .constant(false)) {
        self.room = room
        _manualEnd = manualEnd
    }

    var body: some View {
        if let adapter = room.adapter as? NativeSpecialtyAdapter,
           let root = adapter.data(room.projected),
           let view = adapter.rules.project(root) {
            let frame = room.projected
            let completed = root["cardSeries"]?["cardRounds"]?.arrayValue?.count
                ?? root["cardSeries"]?["unoGames"]?.arrayValue?.count ?? 0
            let pending = view.controls.contains { $0.action == .sport("next_game", 0, 0) }
            ZStack {
                if pending {
                    let loseHeadline: String? = {
                        guard let rules = adapter.rules as? CardRoomRules, rules.game == "guandan",
                              let match = rules.guandanMatch(root),
                              match.finishReason == .tripleALose,
                              let winner = match.finalWinner else { return nil }
                        let winnerName = winner == .red ? match.redTeam.name : match.blueTeam.name
                        return String(
                            format: NSLocalizedString("guandan_triple_a_lose_headline", value: "三 A 不过判负 · %@ 获胜", comment: ""),
                            winnerName
                        )
                    }()
                    Theme.scoreboardDialogScrim.ignoresSafeArea().onTapGesture {}
                    VStack(spacing: 12) {
                        Text(String(format: NSLocalizedString("card_series_ended_format", comment: ""), completed + 1))
                            .font(.headline)
                        if let loseHeadline {
                            Text(loseHeadline)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.primary)
                        }
                        if !room.readOnly {
                            HStack {
                                ForEach(view.controls) { control in
                                    Button(control.label) {
                                        if room.submitSpecialty(control.action, from: frame) {
                                            VibrationManager.shared.vibrateMedium()
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .foregroundStyle(.white)
                                }
                            }
                        }
                    }
                    .padding(20)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { choiceSize = $0 }
                } else if manualEnd, !room.readOnly, !view.finished, let rules = adapter.rules as? CardRoomRules {
                    finishDialog(rules, root: root, view: view, frame: frame)
                } else if let sets = view.sets, sets.count == 2, let number = view.sport["currentSet"]?.intValue {
                    HStack(spacing: 12) {
                        Text(String(sets[0])).bold()
                        Text(String(format: NSLocalizedString("card_series_round_format", comment: ""), number))
                        Text(String(sets[1])).bold()
                    }
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, Theme.padding).padding(.vertical, 7)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(.top, root["settings"]?["showMatchTime"]?.boolValue == true ? 52 : 12)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("room_card_series_score")
                }
                if blockingLateTap, !pending {
                    // Absorb a single late tap only where the dismissed dialog was.
                    Color.clear
                        .frame(width: choiceSize.width, height: choiceSize.height)
                        .contentShape(Rectangle())
                        .onTapGesture { blockingLateTap = false }
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: frame) { _, _ in manualEnd = false }
            .onChange(of: pending) { wasPending, isPending in
                // A peer can dismiss the dialog while this device is still tapping Next.
                blockingLateTap = wasPending && !isPending && !view.finished && !room.readOnly
            }
            .task(id: blockingLateTap) {
                guard blockingLateTap else { return }
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                blockingLateTap = false
            }
        }
    }

    private func finishDialog(_ rules: CardRoomRules, root: RoomFields, view: SpecialtyProjection,
                              frame: CoScoreProjectState) -> some View {
        let rounds = rules.roomRounds(root, view: view)
        let awarded = rules.roomRounds(root, view: view, award: true)
        let wins = CardSeriesRules.wins(rounds)
        let awardWins = CardSeriesRules.wins(awarded)
        let leader = wins.left != awardWins.left ? view.names[0] : wins.right != awardWins.right ? view.names[1] : ""
        let left = view.sport["leftDisplayScore"]?.stringValue ?? String(view.scores[0])
        let right = view.sport["rightDisplayScore"]?.stringValue ?? String(view.scores[1])
        return CardSeriesRoundDialog(
            title: NSLocalizedString("card_series_end", comment: ""),
            passed: false, empty: rounds.isEmpty, undoable: false,
            ranks: "\(view.names[0]) \(left) · \(view.names[1]) \(right)", leader: leader,
            showWins: rounds.count > 1, winLine: "\(wins.left) - \(wins.right)",
            agreedLine: "\(awardWins.left) - \(awardWins.right)",
            onNext: {}, onKeep: { manualEnd = false }, onUndo: {},
            onFinish: { award in
                if room.submitSpecialty(.sport("finish", 0, award ? 1 : 0), from: frame) {
                    manualEnd = false
                }
            },
            onCancel: { manualEnd = false }
        )
    }
}

struct NativeSpecialtyRoomBoard: View {
    @ObservedObject var bridge: NativeRoomProjectBridge
    let onExit: () -> Void
    @State private var selectedSeat = 0
    @State private var base = 1
    @State private var power = 0
    @State private var othersWin = false
    private struct NineBallSelection {
        let seat: Int
        let event: Int
        let selectingPayer: Bool
        let revision: CoScoreJSON?
    }

    @State private var boxingVersion: CoScoreJSON?
    @State private var nineBallSelection: NineBallSelection?
    @State private var confirmCommand: SpecialtyAction?
    @State private var snookerSwitchTurn = true
    @State private var leftRoundPoints = 10
    @State private var rightRoundPoints = 9
    @State private var selectedUnoSeat: Int?
    @State private var numbers = 0
    @State private var actions = 0
    @State private var wild40 = 0
    @State private var wild50 = 0
    var body: some View {
        if let adapter = bridge.adapter as? NativeSpecialtyAdapter, let root = adapter.data(bridge.projected),
           let projection = adapter.rules.project(root) {
            let replayBlocked = adapter.rules.timelineUnreadable(root)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Button(action: onExit) { Image(systemName: "chevron.backward").frame(width: 44, height: 44) }
                            .accessibilityLabel(Text("back"))
                        Text((GameType.allCases.first(where: { $0.canonicalScoreboardIdentifier == adapter.gameType }) ?? .simpleScore).displayName).font(.title2.bold())
                        Spacer()
                        if bridge.pendingCount > 0 { ProgressView() }
                        if !projection.finished && !bridge.readOnly && !replayBlocked && ["boxing", "eight_ball", "nine_ball", "snooker"].contains(adapter.gameType) {
                            specialtyMenu(adapter, projection: projection)
                        }
                    }
                    if replayBlocked {
                        Text("co_score_replay_blocked")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.yellow.opacity(0.16), in: RoundedRectangle(cornerRadius: 10))
                            .accessibilityIdentifier("specialty_replay_blocked")
                    }
                    if let title = projection.sport["matchTitle"]?.stringValue { Text(title).font(.headline) }
                    if let round = projection.sport["boxingCurrentRound"]?.intValue {
                        Text(String(format: NSLocalizedString("boxing_round_n", comment: ""), round))
                    }
                    if let maxFrames = projection.sport["snookerMaxFrames"]?.intValue, let frame = projection.sport["currentSet"]?.intValue {
                        Text(verbatim: "\(frame)/\(maxFrames)")
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140))], spacing: 10) {
                        ForEach(displayOrder(projection), id: \.self) { i in
                            VStack(spacing: 8) {
                                Text(projection.names[i]).font(.headline)
                                Text(projection.sport[i == 0 ? "leftDisplayScore" : "rightDisplayScore"]?.stringValue ?? String(projection.scores[i]))
                                    .font(.system(size: 54, weight: .bold, design: .rounded)).monospacedDigit()
                                if projection.sport["currentShooter"]?.stringValue == "team_\(i)" ||
                                    projection.sport["servingTeam"]?.stringValue == "team_\(i)" ||
                                    projection.sport["chaseBreakerPlayer"]?.intValue == i {
                                    Label(projection.sport["serverNumber"]?.intValue.map(String.init) ?? "", systemImage: "circle.fill")
                                        .font(.caption.bold()).foregroundStyle(Theme.accentForeground)
                                }
                                if let sets = projection.sets {
                                    if let breakScore = projection.sport[i == 0 ? "snookerLeftBreak" : "snookerRightBreak"]?.intValue {
                                        Text(String(format: NSLocalizedString("snooker_frame_break_format", comment: ""), sets[i], breakScore)).font(.caption)
                                    } else {
                                        Text("\(sets[i])").font(.title3)
                                    }
                                }
                                if !bridge.readOnly && !replayBlocked && adapter.gameType == "shengji" {
                                    HStack {
                                        Button("−1") { send(.score(seat: i, delta: -1), adapter) }
                                        if !projection.finished {
                                            Button("+1") { send(.score(seat: i, delta: 1), adapter) }
                                        }
                                    }.buttonStyle(.bordered)
                                }
                                if !projection.finished && !bridge.readOnly && !replayBlocked {
                                    if adapter.gameType == "uno" {
                                        Button("settle_match") { selectedUnoSeat = i; numbers = 0; actions = 0; wild40 = 0; wild50 = 0 }
                                    } else if ["multi_scoreboard", "nine_ball", "doudizhu"].contains(adapter.gameType) {
                                        HStack { Button("−1") { send(.score(seat:i,delta:-1), adapter) }
                                            Button("+1") { send(.score(seat:i,delta:1), adapter) } }.buttonStyle(.bordered)
                                    }
                                }
                            }.frame(maxWidth: .infinity, minHeight: 112).padding(Theme.sm)
                                .background((i.isMultiple(of: 2) ? Color.red : .blue).opacity(0.13), in: RoundedRectangle(cornerRadius: 16))
                        }
                    }
                    if !projection.finished && !bridge.readOnly && !replayBlocked {
                        if adapter.gameType == "doudizhu" {
                            Picker("doudizhu_role_landlord", selection: $selectedSeat) {
                                ForEach(projection.names.indices, id: \.self) { Text(projection.names[$0]).tag($0) }
                            }.pickerStyle(.segmented)
                            Toggle("doudizhu_role_farmer", isOn: $othersWin)
                            Stepper("\(NSLocalizedString("doudizhu_base_score",comment:""))  \(base)", value: $base, in: 1...3)
                            Stepper("\(NSLocalizedString("doudizhu_multiplier",comment:""))  ×\(1 << power)", value: $power, in: 0...5)
                            Button("settle_match") { send(.landlord(seat:selectedSeat,otherWinners:othersWin,base:base,multiplier:power), adapter) }
                        }
                        if adapter.gameType == "boxing" {
                            Button("boxing_end_round") {
                                let action: SpecialtyAction = .boxing(left: 10, right: 9)
                                boxingVersion = adapter.rules.revisionKey(root, action: action)
                                leftRoundPoints = 10
                                rightRoundPoints = 9
                            }.buttonStyle(.borderedProminent).foregroundStyle(.white)
                        }
                        if adapter.gameType == "snooker", projection.controls.contains(where: { item in
                            if case .sport("foul", _, _) = item.action { return true }; return false
                        }) {
                            Toggle("snooker_foul_switch_turn", isOn: $snookerSwitchTurn)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140))]) {
                            ForEach(projection.controls) { item in
                                Button(item.label) { activate(item.action, adapter, root: root, projection: projection) }.buttonStyle(.borderedProminent).foregroundStyle(.white)
                            }
                        }
                    }
                }.padding().frame(maxWidth: 820)
            }
            .confirmationDialog(
                LocalizedStringKey(nineBallSelection?.selectingPayer == true ? "nine_ball_payer" : "nine_ball_continue_player"),
                isPresented: Binding(get: { nineBallSelection != nil }, set: { if !$0 { nineBallSelection = nil } })
            ) {
                if let selection = nineBallSelection {
                    ForEach(projection.names.indices.filter { $0 != selection.seat }, id: \.self) { seat in
                        Button(projection.names[seat]) {
                            let action = SpecialtyAction.nineBall(seat: selection.seat, event: selection.event,
                                payer: selection.selectingPayer ? seat : nil, next: selection.selectingPayer ? nil : seat)
                            send(action, adapter, expectedRevision: selection.revision)
                        }
                    }
                }
                Button("cancel", role: .cancel) {}
            }
            .confirmationDialog(
                LocalizedStringKey(confirmCommand == .sport("reset", 0, 0) ? "reset" : "finish"),
                isPresented: Binding(get: { confirmCommand != nil }, set: { if !$0 { confirmCommand = nil } })
            ) {
                if let command = confirmCommand {
                    Button("confirm", role: .destructive) { send(command, adapter) }
                }
                Button("cancel", role: .cancel) {}
            }
            .sheet(isPresented: Binding(get: { boxingVersion != nil }, set: { if !$0 { boxingVersion = nil } })) {
                if projection.names.count == 2 {
                    VStack(spacing: 16) {
                        Stepper("\(projection.names[0])   \(leftRoundPoints)", value: $leftRoundPoints, in: 0...10)
                        Stepper("\(projection.names[1])   \(rightRoundPoints)", value: $rightRoundPoints, in: 0...10)
                        Button("confirm") {
                            let action = SpecialtyAction.boxing(left: leftRoundPoints, right: rightRoundPoints)
                            if let boxingVersion { send(action, adapter, expectedRevision: boxingVersion) }
                            boxingVersion = nil
                        }.buttonStyle(.borderedProminent).foregroundStyle(.white)
                            .disabled(bridge.readOnly || replayBlocked || leftRoundPoints + rightRoundPoints == 0)
                    }.padding().presentationDetents([.medium])
                }
            }
            .sheet(isPresented: Binding(get: { selectedUnoSeat != nil }, set: { if !$0 { selectedUnoSeat = nil } })) {
                VStack(spacing: 16) {
                    Stepper("\(NSLocalizedString("uno_number_total", comment: ""))  \(numbers)", value: $numbers, in: 0...9999)
                    Stepper("×20   \(actions)", value: $actions, in: 0...99)
                    Stepper("×40   \(wild40)", value: $wild40, in: 0...99)
                    Stepper("×50   \(wild50)", value: $wild50, in: 0...99)
                    Button("confirm") {
                        if let i = selectedUnoSeat { send(.uno(seat:i,numbers:numbers,actions:actions,wild40:wild40,wild50:wild50), adapter) }
                        selectedUnoSeat = nil
                    }.buttonStyle(.borderedProminent).foregroundStyle(.white)
                        .disabled(bridge.readOnly || replayBlocked || numbers + actions + wild40 + wild50 == 0)
                }.padding().presentationDetents([.medium])
            }
        }
    }
    private func displayOrder(_ projection: SpecialtyProjection) -> [Int] {
        if projection.names.count == 2 && projection.sport["team0ScreenSide"] == .string("right") { return [1, 0] }
        return Array(projection.names.indices)
    }

    private func activate(_ action: SpecialtyAction, _ adapter: NativeSpecialtyAdapter, root: RoomFields, projection: SpecialtyProjection) {
        if case .sport("foul", let seat, let points) = action, !snookerSwitchTurn {
            send(.sport("foul_continue", seat, points), adapter)
            return
        }
        if case .nineBall(let seat, let event, _, _, _) = action, NineBallChaseKind.allCases.indices.contains(event),
           (projection.sport["chaseRuleVersion"]?.intValue ?? 1) > 1, projection.sport["chaseRuleFamily"] != .string("tournament") {
            let kind = NineBallChaseKind.allCases[event]
            let payer = kind == .normalWin || (kind == .smallGold && projection.sport["chaseSmallGoldAllPay"] != .boolean(true))
            if payer || kind == .handoff {
                nineBallSelection = .init(seat: seat, event: event, selectingPayer: payer, revision: adapter.rules.revisionKey(root, action: action))
                return
            }
        }
        send(action, adapter)
    }

    private func specialtyMenu(_ adapter: NativeSpecialtyAdapter, projection: SpecialtyProjection) -> some View {
        Menu {
            if adapter.gameType == "boxing" {
                Menu("boxing_rounds") {
                    ForEach(projection.names.indices, id: \.self) { seat in
                        Button(projection.names[seat] + " +1") { send(.sport("boxing_adjust_rounds", seat, 1), adapter) }
                        Button(projection.names[seat] + " −1") { send(.sport("boxing_adjust_rounds", seat, -1), adapter) }
                    }
                }
            }
            if adapter.gameType == "eight_ball" {
                Button("change_sides") { send(.sport("exchange", 0, 0), adapter) }
            }
            if adapter.gameType == "snooker" {
                Menu("nine_ball_adjust") {
                    ForEach(projection.names.indices, id: \.self) { seat in
                        Button(projection.names[seat] + " +1") { send(.score(seat: seat, delta: 1), adapter) }
                        Button(projection.names[seat] + " −1") { send(.score(seat: seat, delta: -1), adapter) }
                    }
                }
            }
            if adapter.gameType == "nine_ball", (projection.sport["chaseRuleVersion"]?.intValue ?? 0) > 1 {
                Menu("nine_ball_current_breaker") {
                    ForEach(projection.names.indices, id: \.self) { seat in
                        Button(projection.names[seat]) { send(.sport("breaker", seat, 0), adapter) }
                    }
                }
            }
            Button("reset", role: .destructive) { confirmCommand = .sport("reset", 0, 0) }
            Button("finish", role: .destructive) { confirmCommand = .sport("finish", 0, 0) }
        } label: {
            Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
        }.accessibilityLabel(Text("menu"))
    }

    private func send(_ action: SpecialtyAction, _ adapter: NativeSpecialtyAdapter, expectedRevision: CoScoreJSON? = nil) {
        let now = Int(Date().timeIntervalSince1970 * 1000)
        guard let shown = adapter.data(bridge.projected), !adapter.rules.timelineUnreadable(shown) else { return }
        let shownRevision = adapter.rules.revisionKey(shown, action: action)
        guard expectedRevision == nil || expectedRevision == shownRevision else { return }
        let expected = expectedRevision ?? shownRevision
        let submitted = bridge.enqueue { project in
            guard let root = adapter.data(project), adapter.rules.revisionKey(root,action:action) == expected else { return nil }
            return adapter.reduce(action,project:project,at:now)
        }
        if submitted { VibrationManager.shared.vibrateLight() }
    }
}
