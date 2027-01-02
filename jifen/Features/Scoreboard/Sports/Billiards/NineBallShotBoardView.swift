import Foundation
import ScoreCore
import SwiftUI

enum NineBallShotStrings {
    static func kindTitle(_ kind: NineBallShotKind) -> String {
        switch kind {
        case .pot: return nineBallText("nine_ball_shot_pot", "Pot")
        case .miss: return nineBallText("nine_ball_shot_miss", "Miss")
        case .correct: return nineBallText("nine_ball_shot_correct_turn", "Correct turn")
        case .bigGold: return nineBallText("nine_ball_big_gold", "Big gold")
        case .goldenNine: return nineBallText("nine_ball_golden_nine", "Golden 9")
        case .smallGold: return nineBallText("nine_ball_small_gold", "Small gold")
        case .normalWin: return nineBallText("nine_ball_normal_win", "Normal win")
        case .foul: return nineBallText("nine_ball_foul", "Foul")
        case .handoff: return nineBallText("nine_ball_handoff", "Handoff")
        }
    }

    static func ballsText(_ balls: [Int]) -> String {
        balls.map(String.init).joined(separator: ", ")
    }

    static func summary(_ shot: NineBallShot, name: (Int) -> String) -> String {
        switch shot.kind {
        case .pot:
            return String(format: nineBallText("nine_ball_shot_summary_pot", "Pot %@"), ballsText(shot.balls))
        case .miss:
            return nineBallText("nine_ball_shot_summary_miss", "Miss")
        case .correct:
            return String(format: nineBallText("nine_ball_shot_summary_correct", "Turn changed to %@"),
                          name(shot.to ?? shot.player))
        case .handoff:
            return String(format: nineBallText("nine_ball_shot_summary_handoff", "Handoff to %@"),
                          name(shot.to ?? shot.player))
        case .foul:
            let base = String(format: nineBallText("nine_ball_shot_summary_foul", "Foul %@"), ballsText(shot.balls))
            return shot.penaltyName.map { "\($0) · \(base)" } ?? base
        case .bigGold, .goldenNine, .smallGold, .normalWin:
            return String(format: nineBallText("nine_ball_shot_summary_win", "%1$@ %2$@"),
                          kindTitle(shot.kind), ballsText(shot.balls))
        }
    }
}

/// Local folk 4/6/9-ball shot board. Each pot, miss, correction, win and foul
/// is attached to a `NineBallShot` payload on the detailed action timeline.
struct NineBallShotBoardView: View {
    private enum Sheet: Equatable {
        case win, foul, correct, handoff, log, finish
    }

    let state: NineBallChaseState
    let size: Int
    let shots: [NineBallShot]
    let names: [String]
    let handoffEnabled: Bool
    let rackDeltas: [Int: [Int]]
    let onPot: ([Int]) -> Bool
    let onMiss: () -> Bool
    let onWin: (NineBallShotKind, [Int], Int?) -> Bool
    let onFoul: ([Int]) -> Void
    let onCorrect: (Int) -> Bool
    let onHandoff: (Int) -> Bool
    let onUndo: () -> Bool
    let onFinish: () -> Void
    let onClose: () -> Void

    @State private var multi = false
    @State private var picked: [Int] = []
    @State private var sheet: Sheet?
    @State private var winBalls: [Int] = []
    @State private var winKind: NineBallShotKind = .normalWin
    @State private var winPayer: Int?
    @State private var includeTarget = false
    @State private var foulBalls: [Int] = []
    @State private var advancedRack: Int?

    private let green = Color(hex: "28BE5E")
    private let mint = Color(hex: "8BEAAA")
    private let tile = Theme.scoreboardDialogControl
    private let muted = Color(hex: "C5CBCE")
    private let dots: [Color] = [
        Color(hex: "FF6464"), Color(hex: "479FFF"), Color(hex: "38DE94"), Color(hex: "FFC54D")
    ]

    /// 已打完、等待「继续下一局 / 撤销 / 结束本场」的一局（对齐安卓 completedNineRack）。
    private var completedRack: Int? {
        guard let rack = NineBallShotRules.completedRack(shots: shots, roundNumber: state.roundNumber),
              rack != advancedRack else { return nil }
        return rack
    }

    private var isComplete: Bool { completedRack != nil }

    private var table: NineBallTable {
        NineBallShotRules.table(
            shots: shots, size: size, rack: completedRack ?? state.roundNumber, breaker: state.breakerPlayer
        )
    }

    private var playerCount: Int { state.playerCount }

    private func name(_ index: Int) -> String {
        names.indices.contains(index) ? names[index] : "P\(index + 1)"
    }

    private func signed(_ value: Int) -> String {
        value > 0 ? "+\(value)" : value < 0 ? "−\(-value)" : "0"
    }

    private func dot(_ index: Int) -> Color {
        dots.indices.contains(index) ? dots[index] : muted
    }

    private func held(_ player: Int) -> [Int] {
        shots.filter { $0.rack == table.rack && $0.player == player }
            .flatMap(\.balls).sorted()
    }

    private var activeBalls: [Int] {
        table.numbers.filter { !table.pocketed.contains($0) }
    }

    private func chaseKind(for kind: NineBallShotKind) -> NineBallChaseKind? {
        switch kind {
        case .bigGold: return .bigGold
        case .goldenNine: return .goldenNine
        case .smallGold: return .smallGold
        case .normalWin: return .normalWin
        default: return nil
        }
    }

    private func needsPayer(_ kind: NineBallShotKind) -> Bool {
        kind == .normalWin || (kind == .smallGold && !state.config.smallGoldAllPay)
    }

    private func defaultPayer(for kind: NineBallShotKind) -> Int? {
        guard needsPayer(kind) else { return nil }
        if kind == .smallGold && !state.config.smallGoldAllPay {
            let breaker = table.breaker
            return breaker != table.turn ? breaker : (table.turn + 1) % max(1, playerCount)
        }
        return (table.turn + playerCount - 1) % playerCount
    }

    private func kindDisabled(_ kind: NineBallShotKind) -> Bool {
        if kind == .bigGold { return table.turn != table.breaker }
        if kind == .smallGold && !state.config.smallGoldAllPay && playerCount == 2 {
            return table.turn == table.breaker
        }
        return false
    }

    private func winChaseKind(_ kind: NineBallShotKind) -> NineBallChaseKind? {
        guard let chase = chaseKind(for: kind) else { return nil }
        return chase
    }

    private var winPreview: ReduceResult<NineBallChaseState, NineBallChaseEvent>? {
        guard let chase = winChaseKind(winKind) else { return nil }
        let payer = needsPayer(winKind) ? winPayer : nil
        let intent = NineBallChaseIntent.chaseTransfer(player: table.turn, kind: chase, payer: payer, continuePlayer: nil)
        return NineBallChaseReducer().reduce(state: state, intent: intent, at: 0)
    }

    private var winDeltas: [Int] {
        guard let preview = winPreview, preview.accepted else { return Array(repeating: 0, count: 4) }
        return (0..<4).map { preview.state.playerPoints[$0] - state.playerPoints[$0] }
    }

    private var effectiveWinBalls: [Int] {
        var balls = winBalls
        if includeTarget {
            let target = NineBallShotRules.firstTarget(table)
            if target != 9, !balls.contains(target) { balls.append(target) }
        }
        return balls.sorted()
    }

    private var winBallsValid: Bool {
        NineBallShotRules.shot(table, kind: winKind, balls: effectiveWinBalls) != nil
    }

    private var canConfirmWin: Bool {
        guard kindDisabled(winKind) == false, winBallsValid, let preview = winPreview else { return false }
        return preview.accepted
    }

    private struct ShotRackGroup: Identifiable {
        let rack: Int
        let shots: [NineBallShot]
        var id: Int { rack }
    }

    private var groupedShots: [ShotRackGroup] {
        Dictionary(grouping: shots, by: \.rack)
            .map { ShotRackGroup(rack: $0.key, shots: $0.value) }
            .sorted { $0.rack > $1.rack }
    }

    private func resetInput() {
        multi = false
        picked = []
        includeTarget = false
        sheet = nil
    }

    private func openWin(_ balls: [Int]) {
        winBalls = balls.sorted()
        let suggested = NineBallShotRules.win(table, balls: winBalls)
        winKind = suggested
        winPayer = defaultPayer(for: suggested)
        includeTarget = false
        sheet = .win
    }

    private func chooseKind(_ kind: NineBallShotKind) {
        winKind = kind
        winPayer = defaultPayer(for: kind)
    }

    private func selectBall(_ ball: Int) {
        guard !table.pocketed.contains(ball) else { return }
        if multi {
            if let index = picked.firstIndex(of: ball) { picked.remove(at: index) } else { picked.append(ball) }
            return
        }
        if ball == 9 {
            openWin([9])
        } else if onPot([ball]) {
            resetInput()
        }
    }

    private func confirmPicked() {
        guard !picked.isEmpty else { return }
        if picked.contains(9) {
            openWin(picked)
        } else if onPot(picked) {
            resetInput()
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black.opacity(0.6).ignoresSafeArea().onTapGesture { onClose() }
                VStack(spacing: 10) {
                    header
                    seats
                    rackBar
                    ballRail
                    tools
                }
                .padding(14)
                .frame(width: min(proxy.size.width - 24, 700), height: min(proxy.size.height - 24, 560))
                .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 20))
                .overlay {
                    RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.06), lineWidth: 1)
                }
                .contentShape(Rectangle())
                .onTapGesture { }

                if let sheet {
                    sheetOverlay(sheet, proxy: proxy)
                }
            }
        }
        .onChange(of: shots) { _, _ in
            picked = []
            multi = false
            advancedRack = nil
            winPayer = winPayer == nil ? defaultPayer(for: winKind) : winPayer
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("nine_ball_shot_dialog")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(nineBallText("nine_ball_shot_board_title", "Shot tracking"))
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
            Spacer()
            Button { sheet = .log } label: {
                Label(nineBallText("nine_ball_shot_log", "Shot log"), systemImage: "list.bullet")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(mint)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 34)
                    .background(Color(hex: "25342E"), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("nine_ball_shot_log")
            Button { onClose() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(tile, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(nineBallText("nine_ball_shot_close", "Close"))
            .accessibilityIdentifier("nine_ball_shot_close")
        }
    }

    private var seats: some View {
        HStack(spacing: 2) {
            ForEach(0..<playerCount, id: \.self) { player in
                VStack(spacing: 3) {
                    HStack(spacing: 4) {
                        if !isComplete, table.turn == player {
                            Circle().fill(dot(player)).frame(width: 8, height: 8)
                        }
                        Text(name(player))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                    }
                    Text("\(state.playerPoints[player])")
                        .font(.system(size: 30, weight: .bold).monospacedDigit())
                        .sharedScoreSize(30)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    HStack(spacing: 2) {
                        let heldBalls = held(player)
                        if heldBalls.isEmpty {
                            Text(!isComplete && table.turn == player
                                 ? nineBallText("nine_ball_shot_rack_format", "Rack %d")
                                 : "")
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.5))
                        } else {
                            ForEach(heldBalls, id: \.self) { ball in
                                Text("\(ball)")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 18, height: 18)
                                    .background(Theme.Chrome.badge, in: Circle())
                            }
                        }
                    }
                    .frame(height: 20)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(tile.opacity(!isComplete && table.turn == player ? 0.95 : 0.55), in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(!isComplete && table.turn == player ? mint : Color.clear, lineWidth: 1.5)
                }
                .accessibilityIdentifier("nine_ball_shot_player_\(player)")
            }
        }
        .scoreSizeGroup()
    }

    private var rackBar: some View {
        HStack(spacing: 8) {
            if isComplete {
                Text(String(format: nineBallText("nine_shot_log_end", "Rack %d complete"), table.rack))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 4)
            } else {
                Circle().fill(dot(table.turn)).frame(width: 9, height: 9)
                Text(name(table.turn))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(String(format: nineBallText("nine_ball_shot_rack_format", "Rack %d"), table.rack))
                    .font(.system(size: 13))
                    .foregroundStyle(muted)
                Text(String(format: nineBallText("nine_ball_shot_shot_format", "Shot %d"), table.shots + 1))
                    .font(.system(size: 13))
                    .foregroundStyle(muted)
                Spacer(minLength: 4)
                Text(String(format: nineBallText("nine_ball_shot_target_hint", "Target %d"),
                            NineBallShotRules.firstTarget(table)))
                    .font(.system(size: 12))
                    .foregroundStyle(muted)
                    .lineLimit(1)
                Button {
                    if onUndo() { resetInput() }
                } label: {
                    Text(nineBallText("nine_ball_shot_undo", "Undo"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 32)
                        .background(tile, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(shots.isEmpty)
                .opacity(shots.isEmpty ? 0.45 : 1)
                .accessibilityIdentifier("nine_ball_shot_undo")
            }
        }
    }

    private var ballRail: some View {
        HStack(spacing: 6) {
            ForEach(table.numbers, id: \.self) { ball in
                let pocketed = table.pocketed.contains(ball)
                let selected = picked.contains(ball)
                Button { selectBall(ball) } label: {
                    Text("\(ball)")
                        .font(.system(size: 17, weight: .bold).monospacedDigit())
                        .foregroundStyle(pocketed ? muted : .white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(
                            pocketed ? Color(hex: "101214") : (ball == 9 ? Color(hex: "8E2A2A") : Color(hex: "2E3338")),
                            in: Circle()
                        )
                        .overlay {
                            Circle().strokeBorder(selected ? mint : Color.white.opacity(0.12), lineWidth: selected ? 2.5 : 1)
                        }
                        .opacity(pocketed ? 0.55 : 1)
                }
                .buttonStyle(.plain)
                .disabled(pocketed || isComplete)
                .accessibilityIdentifier("nine_ball_shot_ball_\(ball)")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var tools: some View {
        VStack(spacing: 8) {
            if isComplete {
                HStack(spacing: 6) {
                    toolButton(nineBallText("nine_ball_shot_undo", "Undo"), id: "nine_ball_shot_undo_complete") {
                        if onUndo() { resetInput() }
                    }
                    toolButton(nineBallText("nine_shot_log_finish", "End match"), id: "nine_shot_finish") {
                        sheet = .finish
                    }
                    toolButton(nineBallText("nine_shot_log_next", "Next rack"), id: "nine_shot_next",
                               foreground: .white, background: green) {
                        advancedRack = completedRack
                        resetInput()
                    }
                }
            } else {
                ZStack {
                    if multi && !picked.isEmpty {
                        Button { confirmPicked() } label: {
                            Text("\(nineBallText("nine_ball_shot_confirm_pot", "Confirm pot")) · \(NineBallShotStrings.ballsText(picked.sorted()))")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                                .padding(.horizontal, 10)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(green, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("nine_ball_shot_pot_confirm")
                    }
                }
                .frame(height: 44)
                HStack(spacing: 6) {
                    toolButton(multi ? NSLocalizedString("cancel", comment: "") : nineBallText("nine_ball_shot_multi", "Multi"),
                               id: "nine_ball_shot_multi", foreground: mint, background: Color(hex: "25342E")) {
                        multi.toggle()
                        picked = []
                    }
                    toolButton(nineBallText("nine_ball_shot_miss", "Miss"), id: "nine_ball_shot_miss") {
                        if onMiss() { resetInput() }
                    }
                    toolButton(nineBallText("nine_ball_foul", "Foul"), id: "nine_ball_shot_foul",
                               foreground: Color(hex: "FFADA7"), background: Color(hex: "42292B")) {
                        foulBalls = []
                        sheet = .foul
                    }
                    toolButton(nineBallText("nine_ball_shot_correct_turn", "Correct turn"), id: "nine_ball_shot_correct") {
                        sheet = .correct
                    }
                    if handoffEnabled {
                        toolButton(nineBallText("nine_ball_handoff", "Handoff"), id: "nine_ball_shot_handoff") {
                            sheet = .handoff
                        }
                    }
                }
            }
        }
    }

    private func toolButton(
        _ title: String, id: String, foreground: Color = .white,
        background: Color? = nil, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity, minHeight: 42)
                .background(background ?? tile, in: RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private func sheetOverlay(_ sheet: Sheet, proxy: GeometryProxy) -> some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea().onTapGesture { self.sheet = nil }
            VStack(spacing: 10) {
                switch sheet {
                case .win: winSheet
                case .foul: foulSheet
                case .correct: targetSheet(handoff: false)
                case .handoff: targetSheet(handoff: true)
                case .log: logSheet
                case .finish: finishSheet
                }
            }
            .padding(14)
            .frame(width: min(proxy.size.width - 48, 520))
            .frame(maxHeight: min(proxy.size.height - 48, 480))
            .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 18))
            .contentShape(Rectangle())
            .onTapGesture { }
        }
    }

    private var winSheet: some View {
        VStack(spacing: 10) {
            HStack {
                Text("\(nineBallText("nine_ball_shot_win_title", "Win")) · \(name(table.turn))")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer()
                if !winBalls.isEmpty {
                    ForEach(winBalls, id: \.self) { ball in
                        Text("\(ball)")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Color(hex: "2E3338"), in: Circle())
                    }
                }
            }
            ScrollView {
                VStack(spacing: 8) {
                    let options: [NineBallShotKind] = [.normalWin, .bigGold, .smallGold, .goldenNine]
                    ForEach(options, id: \.self) { kind in
                        let selected = winKind == kind
                        Button { chooseKind(kind) } label: {
                            HStack {
                                Text(NineBallShotStrings.kindTitle(kind))
                                    .font(.system(size: 14, weight: .medium))
                                Spacer()
                                Text("+\(winPoints(kind))")
                                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            }
                            .foregroundStyle(selected ? mint : .white)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 40)
                            .background(selected ? Color(hex: "133B29") : tile, in: RoundedRectangle(cornerRadius: 10))
                            .overlay {
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(selected ? green : Color.clear, lineWidth: 1.5)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(kindDisabled(kind))
                        .opacity(kindDisabled(kind) ? 0.4 : 1)
                        .accessibilityIdentifier("nine_ball_shot_win_\(kind.rawValue)")
                    }
                    let target = NineBallShotRules.firstTarget(table)
                    if target != 9, !winBalls.contains(target), !table.opening || table.shots > 0 {
                        Button { includeTarget.toggle() } label: {
                            HStack(spacing: 6) {
                                Image(systemName: includeTarget ? "checkmark.circle.fill" : "circle")
                                Text(String(format: nineBallText("nine_ball_shot_include_target", "Also pot %d"), target))
                                    .font(.system(size: 13))
                            }
                            .foregroundStyle(includeTarget ? mint : .white)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(tile, in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("nine_ball_shot_include_target")
                    }
                    if needsPayer(winKind) {
                        Text(nineBallText("nine_ball_payer", "Payer"))
                            .font(.system(size: 12))
                            .foregroundStyle(muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        HStack(spacing: 6) {
                            ForEach((0..<playerCount).filter { $0 != table.turn }, id: \.self) { player in
                                let selected = winPayer == player
                                Button { winPayer = player } label: {
                                    Text(name(player))
                                        .font(.system(size: 13))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                        .foregroundStyle(selected ? mint : .white)
                                        .frame(maxWidth: .infinity, minHeight: 38)
                                        .background(selected ? Color(hex: "133B29") : tile, in: RoundedRectangle(cornerRadius: 9))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 9)
                                                .strokeBorder(selected ? green : Color.clear, lineWidth: 1)
                                        }
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("nine_ball_shot_payer_\(player)")
                            }
                        }
                    }
                    if let preview = winPreview, preview.accepted {
                        HStack(spacing: 8) {
                            ForEach(0..<playerCount, id: \.self) { player in
                                if winDeltas[player] != 0 {
                                    VStack(spacing: 2) {
                                        Text(name(player)).font(.system(size: 11)).lineLimit(1)
                                        Text(signed(winDeltas[player]))
                                            .font(.system(size: 15, weight: .semibold).monospacedDigit())
                                            .foregroundStyle(winDeltas[player] > 0 ? mint : Color(hex: "FF9F93"))
                                    }
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                }
                            }
                        }
                        .padding(8)
                        .background(Theme.scoreboardDialogControl, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .frame(maxHeight: 240)
            HStack(spacing: 8) {
                Button(NSLocalizedString("cancel", comment: "")) { sheet = nil }
                    .font(.system(size: 14)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(tile, in: Capsule())
                    .buttonStyle(.plain)
                Button(nineBallText("nine_ball_shot_confirm", "Confirm")) {
                    let payer = needsPayer(winKind) ? winPayer : nil
                    if onWin(winKind, effectiveWinBalls, payer) { resetInput() }
                }
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 42)
                .background(green, in: Capsule())
                .buttonStyle(.plain)
                .disabled(!canConfirmWin)
                .opacity(canConfirmWin ? 1 : 0.45)
                .accessibilityIdentifier("nine_ball_shot_confirm")
            }
        }
    }

    private func winPoints(_ kind: NineBallShotKind) -> Int {
        switch kind {
        case .bigGold: return state.config.bigGold
        case .smallGold: return state.config.smallGold
        case .goldenNine: return state.config.goldenNine
        case .normalWin: return state.config.normalWin
        default: return 0
        }
    }

    private var foulSheet: some View {
        VStack(spacing: 10) {
            Text("\(nineBallText("nine_ball_foul", "Foul")) · \(name(table.turn))")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                    ForEach(activeBalls, id: \.self) { ball in
                        let selected = foulBalls.contains(ball)
                        Button {
                            if let index = foulBalls.firstIndex(of: ball) { foulBalls.remove(at: index) }
                            else { foulBalls.append(ball) }
                        } label: {
                            Text("\(ball)")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(minHeight: 42)
                                .frame(maxWidth: .infinity)
                                .background(selected ? Color(hex: "133B29") : tile, in: Circle())
                                .overlay {
                                    Circle().strokeBorder(selected ? mint : Color.clear, lineWidth: 2)
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("nine_ball_shot_foul_ball_\(ball)")
                    }
                }
                if foulBalls.contains(9) {
                    Text(nineBallText("nine_ball_shot_respot", "9 is respotted"))
                        .font(.system(size: 13))
                        .foregroundStyle(Color(hex: "F7C980"))
                        .padding(.top, 4)
                }
            }
            .frame(maxHeight: 190)
            HStack(spacing: 8) {
                Button(NSLocalizedString("cancel", comment: "")) { sheet = nil }
                    .font(.system(size: 14)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(tile, in: Capsule())
                    .buttonStyle(.plain)
                Button(nineBallText("nine_ball_shot_confirm", "Confirm")) {
                    let balls = foulBalls
                    sheet = nil
                    onFoul(balls)
                }
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 42)
                .background(green, in: Capsule())
                .buttonStyle(.plain)
                .accessibilityIdentifier("nine_ball_shot_foul_confirm")
            }
        }
    }

    private func targetSheet(handoff: Bool) -> some View {
        VStack(spacing: 10) {
            Text(handoff ? nineBallText("nine_ball_handoff", "Handoff")
                         : nineBallText("nine_ball_shot_correct_turn", "Correct turn"))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(handoff ? .leading : .center)
                .frame(maxWidth: .infinity, alignment: handoff ? .leading : .center)
            if !handoff {
                Text(String(format: nineBallText("nine_ball_shot_correct_from", "Current: %@"), name(table.turn)))
                    .font(.system(size: 12))
                    .foregroundStyle(muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach((0..<playerCount).filter { $0 != table.turn }, id: \.self) { player in
                Button {
                    let success = handoff ? onHandoff(player) : onCorrect(player)
                    if success { sheet = nil }
                } label: {
                    HStack {
                        Text(name(player)).font(.system(size: 15, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 11))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 42)
                    .background(tile, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("nine_ball_shot_\(handoff ? "handoff" : "correct")_\(player)")
            }
            Button(NSLocalizedString("cancel", comment: "")) { sheet = nil }
                .font(.system(size: 14)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(tile, in: Capsule())
                .buttonStyle(.plain)
        }
    }

    /// 结束本场二次确认（对齐安卓 NineBallMatchFinishDialog / 鸿蒙 finish sheet）：
    /// 展示当前总分，取消返回，确认后才真正结算。
    private var finishSheet: some View {
        VStack(spacing: 12) {
            Text(nineBallText("nine_shot_log_finish", "End match"))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .center)
            HStack(spacing: 8) {
                ForEach(0..<playerCount, id: \.self) { player in
                    VStack(spacing: 4) {
                        Text(name(player))
                            .font(.system(size: 12))
                            .foregroundStyle(muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                        Text("\(state.playerPoints[player])")
                            .font(.system(size: 24, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(12)
            .background(Theme.scoreboardDialogControl, in: RoundedRectangle(cornerRadius: 12))
            HStack(spacing: 8) {
                Button(NSLocalizedString("cancel", comment: "")) { sheet = nil }
                    .font(.system(size: 14)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(tile, in: Capsule())
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("nine_shot_finish_cancel")
                Button(NSLocalizedString("settle_match", value: "结算", comment: "")) {
                    sheet = nil
                    onFinish()
                }
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 42)
                .background(green, in: Capsule())
                .buttonStyle(.plain)
                .accessibilityIdentifier("nine_shot_settle")
            }
        }
    }

    private var logSheet: some View {
        VStack(spacing: 8) {
            HStack {
                Text(nineBallText("nine_ball_shot_log", "Shot log"))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Button { sheet = nil } label: {
                    Image(systemName: "xmark").foregroundStyle(.white).frame(width: 32, height: 32)
                }.buttonStyle(.plain)
            }
            if shots.isEmpty {
                Text(nineBallText("nine_ball_shot_empty_log", "No shots yet"))
                    .font(.system(size: 13))
                    .foregroundStyle(muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(groupedShots) { group in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(String(format: nineBallText("nine_ball_shot_rack_total", "Rack %d totals"), group.rack))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(muted)
                                let deltas = rackDeltas[group.rack] ?? Array(repeating: 0, count: 4)
                                let parts = (0..<playerCount).filter { deltas[$0] != 0 }
                                    .map { "\(name($0)) \(signed(deltas[$0]))" }
                                if !parts.isEmpty {
                                    Text(parts.joined(separator: "   "))
                                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                                        .foregroundStyle(mint)
                                }
                                ForEach(Array(group.shots.reversed().enumerated()), id: \.offset) { _, shot in
                                    logRow(shot)
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.scoreboardDialogControl, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
            }
        }
    }

    private func logRow(_ shot: NineBallShot) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(shot.index > 0
                     ? String(format: nineBallText("nine_ball_shot_shot_format", "Shot %d"), shot.index)
                     : nineBallText("nine_ball_shot_correct_turn", "Correct turn"))
                    .font(.system(size: 11))
                    .foregroundStyle(muted)
                Circle().fill(dot(shot.player)).frame(width: 7, height: 7)
                Text(name(shot.player))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(shot.penaltyName ?? NineBallShotStrings.kindTitle(shot.kind))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(mint)
                    .lineLimit(1)
            }
            if !shot.balls.isEmpty || shot.to != nil || shot.origin != nil {
                HStack(spacing: 4) {
                    if let origin = shot.origin {
                        Text("\(origin) → 9").font(.system(size: 12)).foregroundStyle(muted)
                    }
                    ForEach(shot.balls, id: \.self) { ball in
                        Text("\(ball)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(Color(hex: "2E3338"), in: Circle())
                    }
                    if let to = shot.to {
                        Text("→ \(name(to))")
                            .font(.system(size: 12))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                }
            }
        }
    }
}
