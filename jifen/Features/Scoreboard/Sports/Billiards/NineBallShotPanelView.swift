import Foundation
import RecordCore
import ScoreCore
import SwiftUI

struct NineBallShotRequest {
    let player: Int
    let kind: NineBallShotKind
    let balls: [Int]
    let payer: Int?
    let continuePlayer: Int?
    let joinPrevious: Bool
    let overrideShotWin: Bool
    let penaltyName: String?
    let penaltyAmount: Int?
    let penaltyReceiver: NineBallPenaltyReceiver?
    let blackNine: Bool
}

struct NineBallShotPenaltyRequest {
    let player: Int
    let balls: [Int]
    let joinPrevious: Bool
    let fromWhite: Bool
    let blackNine: Bool?
}

struct NineBallCompletedRack {
    let table: NineBallShotTable
    let action: DetailedScoreAction
}

enum NineBallActionPayload {
    static func object(_ action: DetailedScoreAction) -> [String: Any] {
        guard let raw = action.operationPayload,
              let data = raw.data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return value
    }

    static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let value = value as? Int { return value }
        if let value = value as? String { return Int(value) }
        return nil
    }

    static func ints(_ value: Any?) -> [Int]? {
        if let values = value as? [Int] { return values }
        if let values = value as? [NSNumber] { return values.map(\.intValue) }
        if let values = value as? [Any] { return values.compactMap { int($0) } }
        return nil
    }

    static func string(_ value: Any?) -> String? {
        value as? String
    }
}

extension DetailedScoreAction {
    var nineBallPayload: [String: Any] { NineBallActionPayload.object(self) }

    var nineBallShotBalls: [Int]? {
        let payload = nineBallPayload
        if let balls = NineBallActionPayload.ints(payload["chaseShotBalls"]) { return balls }
        if let shot = payload["chaseShot"] as? [String: Any],
           let balls = NineBallActionPayload.ints(shot["balls"]) {
            return balls
        }
        return nil
    }

    var nineBallEventKind: String? {
        let payload = nineBallPayload
        if let kind = NineBallActionPayload.string(payload["chaseEventKind"]) { return kind }
        if let shot = payload["chaseShot"] as? [String: Any],
           let kind = NineBallActionPayload.string(shot["kind"]) {
            return kind
        }
        if let code = operationCode, code.hasPrefix("nine_ball_shot_") {
            return String(code.dropFirst("nine_ball_shot_".count))
        }
        return nil
    }

    var nineBallActor: Int? {
        let payload = nineBallPayload
        if let player = NineBallActionPayload.int(payload["playerId"]) { return max(0, player - 1) }
        if let actor = NineBallActionPayload.int(payload["actor"]) { return actor }
        if let team, let index = RecordTeam.allCases.firstIndex(of: team) { return index }
        return nil
    }

    var nineBallDeltas: [Int]? {
        NineBallActionPayload.ints(nineBallPayload["chasePlayerDeltas"])
    }

    var nineBallJoinedPotObject: [String: Any]? {
        nineBallPayload["chaseJoinedPot"] as? [String: Any]
    }
}

/// Full-screen shot-by-shot nine-ball board, aligned with Android `NineBallShotPanel`.
struct NineBallShotPanelView: View {
    let state: NineBallChaseState
    let table: NineBallShotTable
    let names: [String]
    let handoffEnabled: Bool
    let penaltyEnabled: Bool
    let seatColor: (Int) -> Color
    let completed: NineBallCompletedRack?
    let canJoinLastPot: (_ player: Int, _ balls: [Int]) -> Bool
    let canBlackNine: (_ joinPrevious: Bool) -> Bool
    let onChangeBreaker: (() -> Void)?
    let onSubmit: (NineBallShotRequest) -> Bool
    let onPenalty: (NineBallShotPenaltyRequest) -> Void
    let onUndo: () -> Bool
    let onFinish: () -> Void
    let onNext: () -> Void
    let onOpenPlayerPanel: (Int) -> Void
    let topSafeInset: CGFloat
    let bottomSafeInset: CGFloat
    let horizontalSafeInset: CGFloat
    let availableWidth: CGFloat
    let portraitLayout: Bool

    @State private var whitePicked = false
    @State private var chosen: [Int] = []
    @State private var confirmation: ConfirmationState?
    @State private var correctTarget: Int?
    @State private var showFinishConfirmation = false
    @State private var advancedRack: Int?

    private let green = Color(hex: "28BE5E")
    private let mint = Color(hex: "8BEAAA")
    private let tile = Color(hex: "303338")
    private let tray = Color(hex: "15191B")
    private let muted = Color(hex: "C5CBCE")
    private let activeBackground = Color(hex: "133B29")
    private let negative = Color(hex: "FF9F93")
    private let foulBackground = Color(hex: "42292B")
    private let foulForeground = Color(hex: "FFADA7")
    private let handoverBackground = Color(hex: "1F3A2B")
    private let handoverForeground = Color(hex: "8BEAAA")
    private let handoverBorder = Color(hex: "8BEAAA").opacity(0.28)

    private struct ConfirmationState {
        var suggested: NineBallShotKind
        var selected: NineBallShotKind
        var manualKind: Bool
        var join: Bool
        var also: Bool
        var payer: Int
        var receiver: Int
        var balls: [Int]
    }

    private var playerCount: Int { state.playerCount }
    private var player: Int { state.currentShooter ?? state.breakerPlayer }
    private var visibleCompleted: NineBallCompletedRack? {
        guard let completed, completed.action.roundNumber != advancedRack else { return nil }
        return completed
    }
    private var complete: Bool { visibleCompleted != nil }
    private var locked: Bool { complete || state.finished }
    private var hasSelection: Bool { whitePicked || !chosen.isEmpty }
    private var settlementKinds: [String] { ["normal_win", "big_gold", "small_gold", "golden_nine"] }

    private func name(_ index: Int) -> String {
        names.indices.contains(index) ? names[index] : "P\(index + 1)"
    }

    private func signed(_ value: Int) -> String {
        value > 0 ? "+\(value)" : value < 0 ? "−\(-value)" : "0"
    }

    private func kindTitle(_ kind: NineBallShotKind) -> String {
        NineBallShotStrings.kindTitle(kind)
    }

    private func eventKindTitle(_ raw: String) -> String {
        NineBallShotKind(rawValue: raw).map(kindTitle) ?? raw
    }

    private func needsPayer(_ kind: NineBallShotKind) -> Bool {
        kind == .normalWin || (kind == .smallGold && !state.config.smallGoldAllPay)
    }

    private func defaultPayer(_ kind: NineBallShotKind, player: Int) -> Int {
        if kind == .smallGold && !state.config.smallGoldAllPay {
            return state.breakerPlayer != player ? state.breakerPlayer : (player + playerCount - 1) % max(1, playerCount)
        }
        return (player + playerCount - 1) % max(1, playerCount)
    }

    private func kindDisabled(_ kind: NineBallShotKind, player: Int) -> Bool {
        kind == .bigGold && player != state.breakerPlayer
    }

    private func preview(for request: NineBallShotRequest) -> ReduceResult<NineBallChaseState, NineBallChaseEvent> {
        NineBallChaseReducer().reduce(state: state, intent: intent(for: request), at: 0)
    }

    private func intent(for request: NineBallShotRequest) -> NineBallChaseIntent {
        .shotTransfer(
            player: request.player, kind: request.kind, payer: request.payer,
            continuePlayer: request.continuePlayer, shotBalls: request.balls,
            joinPrevious: request.joinPrevious, penaltyAmount: request.penaltyAmount,
            penaltyReceiver: request.penaltyReceiver, penaltyName: request.penaltyName,
            blackNine: request.blackNine, overrideShotWin: request.overrideShotWin,
            roundNumber: state.roundNumber, breakerPlayer: state.breakerPlayer
        )
    }

    private func submit(_ request: NineBallShotRequest) -> Bool {
        let accepted = preview(for: request).accepted
        guard accepted, onSubmit(request) else {
            return false
        }
        resetInput()
        return true
    }

    private func resetInput() {
        whitePicked = false
        chosen = []
        confirmation = nil
    }

    private func resetForNewState() {
        whitePicked = false
        chosen = []
        confirmation = nil
        correctTarget = nil
        showFinishConfirmation = false
    }

    private func toggle(ball: Int) {
        guard !locked else { return }
        if ball == 0 {
            whitePicked.toggle()
        } else if let index = chosen.firstIndex(of: ball) {
            chosen.remove(at: index)
        } else {
            chosen.append(ball)
        }
    }

    private func submitChosen() {
        if whitePicked {
            let black = chosen.contains(9) && canBlackNine(false)
            onPenalty(NineBallShotPenaltyRequest(
                player: player, balls: chosen, joinPrevious: false, fromWhite: true, blackNine: black
            ))
            resetInput()
            return
        }
        guard !chosen.isEmpty else { return }
        if chosen.contains(9) {
            let suggestedString = table.winKind(balls: chosen)
            let suggested = NineBallShotKind(rawValue: suggestedString) ?? .normalWin
            let joinable = chosen == [9]
                && canJoinLastPot(player, (table.lastPot ?? []) + [9])
                && table.beforeLastPot(player: player) != nil
            confirmation = ConfirmationState(
                suggested: suggested, selected: suggested, manualKind: false,
                join: false, also: false,
                payer: defaultPayer(suggested, player: player),
                receiver: (player + 1) % max(1, playerCount),
                balls: chosen
            )
            _ = joinable
            return
        }
        _ = submit(NineBallShotRequest(
            player: player, kind: .pot, balls: chosen.sorted(), payer: nil, continuePlayer: nil,
            joinPrevious: false, overrideShotWin: false, penaltyName: nil, penaltyAmount: nil,
            penaltyReceiver: nil, blackNine: false
        ))
    }

    private var confirmationBalls: [Int] {
        guard let confirmation else { return [] }
        let joinedBalls = (table.lastPot ?? []) + [9]
        let joinableBefore = confirmation.join && confirmation.balls == [9]
            ? table.beforeLastPot(player: player) : nil
        let preTable = joinableBefore ?? table
        let base = confirmation.join && joinableBefore != nil ? joinedBalls : confirmation.balls
        var balls = base
        if confirmation.also, let origin = preTable.nineOrigin, !balls.contains(origin) {
            balls.append(origin)
        }
        return balls
    }

    private func updateConfirmationKind(_ kind: NineBallShotKind) {
        guard var current = confirmation else { return }
        if kind != current.suggested {
            current.manualKind = true
        }
        current.selected = kind
        current.payer = defaultPayer(kind, player: player)
        confirmation = current
    }

    private func updateConfirmationJoin(_ join: Bool) {
        guard var current = confirmation else { return }
        current.join = join
        if current.balls == [9] {
            current.also = false
        }
        if !current.manualKind {
            let joinedBalls = join ? (table.lastPot ?? []) + [9] : [9]
            let preTable = join ? (table.beforeLastPot(player: player) ?? table) : table
            let suggested = NineBallShotKind(rawValue: preTable.winKind(balls: joinedBalls)) ?? .normalWin
            current.suggested = suggested
            current.selected = suggested
            current.payer = defaultPayer(suggested, player: player)
        }
        confirmation = current
    }

    private func updateConfirmationAlso(_ also: Bool) {
        guard var current = confirmation else { return }
        current.also = also
        if !current.manualKind {
            let joinedBalls = current.join ? (table.lastPot ?? []) + [9] : current.balls
            let preTable = current.join ? (table.beforeLastPot(player: player) ?? table) : table
            var balls = joinedBalls
            if also, let origin = preTable.nineOrigin, !balls.contains(origin) { balls.append(origin) }
            let suggested = NineBallShotKind(rawValue: preTable.winKind(balls: balls)) ?? .normalWin
            current.suggested = suggested
            current.selected = suggested
            current.payer = defaultPayer(suggested, player: player)
        }
        confirmation = current
    }

    private func commitConfirmation() {
        guard let current = confirmation else { return }
        if current.selected == .handoff {
            let request = NineBallShotRequest(
                player: player, kind: .handoff, balls: [], payer: nil,
                continuePlayer: current.receiver, joinPrevious: false, overrideShotWin: false,
                penaltyName: nil, penaltyAmount: nil, penaltyReceiver: nil, blackNine: false
            )
            _ = submit(request)
            return
        }
        let balls = confirmationBalls
        let override = current.manualKind && balls.contains(9)
        let request = NineBallShotRequest(
            player: player, kind: current.selected, balls: balls,
            payer: needsPayer(current.selected) ? current.payer : nil,
            continuePlayer: current.selected == .handoff ? current.receiver : nil,
            joinPrevious: current.join, overrideShotWin: override,
            penaltyName: nil, penaltyAmount: nil, penaltyReceiver: nil, blackNine: false
        )
        _ = submit(request)
    }

    private func requestFoul() {
        if penaltyEnabled {
            onPenalty(NineBallShotPenaltyRequest(
                player: player, balls: chosen, joinPrevious: false, fromWhite: false, blackNine: nil
            ))
            resetInput()
        } else {
            _ = submit(NineBallShotRequest(
                player: player, kind: .foul, balls: chosen, payer: nil, continuePlayer: nil,
                joinPrevious: false, overrideShotWin: false, penaltyName: nil, penaltyAmount: nil,
                penaltyReceiver: nil, blackNine: false
            ))
        }
    }

    private func requestMiss() {
        _ = submit(NineBallShotRequest(
            player: player, kind: .miss, balls: [], payer: nil, continuePlayer: nil,
            joinPrevious: false, overrideShotWin: false, penaltyName: nil, penaltyAmount: nil,
            penaltyReceiver: nil, blackNine: false
        ))
    }

    private func openHandoff() {
        confirmation = ConfirmationState(
            suggested: .handoff, selected: .handoff, manualKind: false,
            join: false, also: false, payer: 0,
            receiver: (player + 1) % max(1, playerCount), balls: []
        )
    }

    var body: some View {
        ZStack {
            tray.ignoresSafeArea()
            GeometryReader { proxy in
                VStack(spacing: 0) {
                    seats
                    rail(viewport: proxy.size)
                    footer
                }
                .padding(.top, topSafeInset)
            }
            if let confirmation {
                confirmationOverlay(confirmation)
            }
            if let correctTarget {
                correctionOverlay(correctTarget)
            }
            if showFinishConfirmation, complete, !state.finished {
                finishOverlay
            }
        }
        .onChange(of: state.roundNumber) { _, _ in resetForNewState() }
        .onChange(of: table) { _, _ in
            if confirmation == nil { resetInput() }
        }
        .onChange(of: completed?.action.id) { _, _ in resetForNewState() }
    }

    private var seats: some View {
        GeometryReader { proxy in
            let landscape = proxy.size.width > proxy.size.height
            // 竖屏四人按 2×2 排布，避免一行四列把姓名和分数挤得过窄。
            let twoByTwo = playerCount == 4 && portraitLayout
            let columns = twoByTwo ? 2 : max(1, playerCount)
            let rows = twoByTwo ? 2 : 1
            // 分数区实际可用高度 = 单元格高度 - 顶部留白 38 - 名字行 34 - 持杆行 20 - 底部留白 11；
            // 同时受每列宽度约束，保证小屏手机与大屏 iPad 都按视口自适应且不溢出。
            let seatWidth = proxy.size.width / CGFloat(columns)
            let scoreAreaHeight = max(0, proxy.size.height / CGFloat(rows) - 103)
            let scoreSize = max(44, min(scoreAreaHeight * 0.84, seatWidth * 0.72))
            Group {
                if twoByTwo {
                    VStack(spacing: 0) {
                        ForEach(0..<2, id: \.self) { row in
                            HStack(spacing: 0) {
                                ForEach(0..<2, id: \.self) { column in
                                    seat(index: row * 2 + column, landscape: landscape, scoreSize: scoreSize,
                                         topPadding: row == 0 ? 38 : 14)
                                }
                            }
                            .frame(height: proxy.size.height / 2)
                        }
                    }
                } else {
                    HStack(spacing: 0) {
                        ForEach(0..<playerCount, id: \.self) { index in
                            seat(index: index, landscape: landscape, scoreSize: scoreSize, topPadding: 38)
                        }
                    }
                }
            }
            .overlay(alignment: .top) {
                let round = visibleCompleted?.action.roundNumber
                Text(round.map { String(format: nineBallText("nine_shot_log_end", "第 %d 局结束"), $0) }
                     ?? String(format: nineBallText("nine_shot_log_rack", "第 %d 局"), state.roundNumber))
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(Color.black.opacity(0.33), in: Capsule())
                    .padding(.top, 7)
                    .accessibilityIdentifier("nine_shot_rack")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }


    private func seat(index: Int, landscape: Bool, scoreSize: CGFloat, topPadding: CGFloat) -> some View {
        let turn = !locked && index == player
        return ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                HStack(spacing: 3) {
                    if turn {
                        if index == state.breakerPlayer, let onChangeBreaker {
                            Button(action: onChangeBreaker) {
                                Image("ic_snooker_cue")
                                    .renderingMode(.template)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 17, height: 17)
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(nineBallText("nine_ball_current_breaker", "本局开球人"))
                        } else {
                            Image("ic_snooker_cue")
                                .renderingMode(.template)
                                .resizable()
                                .scaledToFit()
                                .frame(width: landscape ? 24 : 17, height: landscape ? 24 : 17)
                                .foregroundStyle(.white)
                        }
                    }
                    Text(name(index))
                        .font(.system(size: landscape ? 22 : 17, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                }
                .frame(height: 34)
                Text("\(state.playerPoints[index])")
                    .font(.system(size: scoreSize, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("nine_shot_score_\(index)")
                ZStack {
                    if turn {
                        Text(nineBallText("nine_shot_log_hold", "持杆"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.2), in: Capsule())
                    }
                }
                .frame(height: 20)
            }
            .padding(.horizontal, 5)
            .padding(.top, topPadding)
            .padding(.bottom, 11)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(seatColor(index))
            .contentShape(Rectangle())
            .onTapGesture {
                guard !locked, !hasSelection else { return }
                if index == player {
                    onOpenPlayerPanel(index)
                } else {
                    correctTarget = index
                }
            }
            // 竖屏面板纵向排布，底部三角只指向下一行或屏幕外，仅在横屏一行到底时显示。
            if turn && !portraitLayout {
                Triangle()
                    .fill(tray)
                    .frame(width: 18, height: 9)
                    .accessibilityIdentifier("nine_shot_turn_\(index)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("nine_shot_player_\(index)")
    }

    private func rail(viewport: CGSize) -> some View {
        let landscape = !portraitLayout
        let firstRow = table.size == 6 ? 4 : 5
        let columns = landscape ? table.size + 1 : firstRow
        let diameter = max(1, min((viewport.width - 24) / CGFloat(max(1, columns)) - 5, landscape ? 54 : 48))
        let allBalls = [0] + table.signedBalls
        let rows: [[Int]] = landscape ? [allBalls] : stride(from: 0, to: allBalls.count, by: firstRow).map {
            Array(allBalls[$0..<min(allBalls.count, $0 + firstRow)])
        }
        let statusHeight: CGFloat = complete ? 0 : 42
        let railHeight = statusHeight + diameter * CGFloat(rows.count) + 4 * CGFloat(max(0, rows.count - 1))
        return GeometryReader { _ in
            if let completed = visibleCompleted {
                let action = completed.action
                let winnerIndex = (action.nineBallActor ?? 0)
                let winner = name(winnerIndex)
                let rawKind = action.nineBallEventKind ?? "normal_win"
                let kind = eventKindTitle(rawKind)
                let deltas = action.nineBallDeltas ?? []
                let points = deltas.indices.contains(winnerIndex)
                    ? deltas[winnerIndex] : (action.scoreChange ?? 0)
                VStack(spacing: 5) {
                    Spacer(minLength: 0)
                    Text("\(winner) · \(kind) \(signed(points))")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(mint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .accessibilityIdentifier("nine_shot_rack_winner")
                    Text(String(
                        format: nineBallText("nine_shot_log_next_breaker", "下局开球：%@"),
                        name(state.breakerPlayer)
                    ))
                    .font(.system(size: 13))
                    .foregroundStyle(muted)
                    .accessibilityIdentifier("nine_shot_next_breaker")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.horizontal, 6)
            } else {
                VStack(spacing: 4) {
                    HStack(spacing: 4) {
                        Text(String(format: nineBallText("nine_shot_log_shot", "第 %d 杆"), table.shots + 1))
                            .font(.system(size: 14))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(hasSelection
                             ? String(format: nineBallText("nine_shot_log_pick", "已选 %d 颗"),
                                      chosen.count + (whitePicked ? 1 : 0))
                             : String(format: nineBallText("nine_shot_log_choose", "先碰 %d 号 · 点进袋球"),
                                      table.signedBalls.first(where: { $0 > 0 }) ?? 9))
                            .font(.system(size: 14))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if whitePicked && penaltyEnabled {
                            Button {
                                onPenalty(NineBallShotPenaltyRequest(
                                    player: player, balls: chosen, joinPrevious: false,
                                    fromWhite: true, blackNine: chosen.contains(9) && canBlackNine(false)
                                ))
                                resetInput()
                            } label: {
                                Text(nineBallText("npen_edit_shot", "改罚分"))
                                    .font(.system(size: 13))
                                    .foregroundStyle(mint)
                                    .frame(minHeight: 34)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("nine_shot_white_penalty")
                        } else if !hasSelection && !locked {
                            Button {
                                let kind: NineBallShotKind = .normalWin
                                confirmation = ConfirmationState(
                                    suggested: kind, selected: kind, manualKind: true,
                                    join: false, also: false,
                                    payer: defaultPayer(kind, player: player),
                                    receiver: (player + 1) % max(1, playerCount),
                                    balls: []
                                )
                            } label: {
                                Text(nineBallText("nrec_manual", "手动结算"))
                                    .font(.system(size: 13))
                                    .foregroundStyle(.white)
                                    .frame(minHeight: 34)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("nine_shot_manual")
                        }
                    }
                    .frame(height: 42)
                    .padding(.horizontal, 6)
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 4) {
                            ForEach(row, id: \.self) { value in
                                let n = abs(value)
                                if value == 0 {
                                    Button {
                                        guard !locked else { return }
                                        toggle(ball: 0)
                                    } label: {
                                        Text(nineBallText("npen_cue_mark", "白"))
                                            .font(.system(size: diameter * 0.34, weight: .semibold))
                                            .foregroundStyle(Color(hex: "4B5558"))
                                            .frame(width: diameter, height: diameter)
                                            .background(Color(hex: "F2F4F4"), in: Circle())
                                            .overlay {
                                                Circle().stroke(
                                                    whitePicked ? foulForeground : Color.clear,
                                                    lineWidth: 2
                                                )
                                            }
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(nineBallText("npen_reason_white", "白球落袋/飞球"))
                                    .accessibilityIdentifier("nine_shot_ball_0")
                                    if landscape {
                                        Rectangle()
                                            .fill(Color(hex: "626B6D"))
                                            .frame(width: 1, height: diameter * 0.7)
                                    }
                                } else {
                                    let owner = table.owners.indices.contains(n - 1) ? table.owners[n - 1] : -1
                                    let pocketed = value < 0
                                    let picked = chosen.contains(n)
                                    let ownerLabel = owner >= 0 && owner < playerCount ? "\(owner + 1)" : ""
                                    Button {
                                        guard !locked, !pocketed else { return }
                                        toggle(ball: n)
                                    } label: {
                                        ZStack {
                                            ThreePoolNumberBall(
                                                value: pocketed ? -n : n,
                                                diameter: diameter,
                                                ownerLabel: ownerLabel,
                                                ownerColor: owner >= 0 && owner < playerCount
                                                    ? seatColor(owner) : .clear
                                            )
                                            .allowsHitTesting(false)
                                            .accessibilityHidden(true)
                                            if pocketed && !ownerLabel.isEmpty {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: diameter * 0.42, weight: .bold))
                                                    .foregroundStyle(Color(hex: "4CAF50"))
                                                    .allowsHitTesting(false)
                                                    .accessibilityHidden(true)
                                            }
                                            if picked {
                                                Circle()
                                                    .stroke(mint, lineWidth: 3)
                                                    .frame(width: diameter, height: diameter)
                                                    .allowsHitTesting(false)
                                            }
                                        }
                                        .frame(width: diameter, height: diameter)
                                        .contentShape(Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .contentShape(Circle())
                                    .disabled(pocketed || locked)
                                    .accessibilityLabel("\(n)")
                                    .accessibilityIdentifier("nine_shot_ball_\(n)")
                                }
                            }
                        }
                    }
                }
            }
        }
        .frame(height: railHeight)
        .padding(.horizontal, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("nine_shot_status")
    }

    /// Android caps the action row width (300/320/220dp) and distributes the
    /// remaining width by weight. Using SwiftUI `layoutPriority` for that made
    /// the lower-priority buttons collapse to zero width, so widths are
    /// resolved explicitly here.
    private var footerMaxWidth: CGFloat {
        if complete { return 300 }
        if hasSelection { return 320 }
        return handoffEnabled ? 300 : 220
    }

    private var footerHorizontalPadding: CGFloat {
        let cornerReserve = ScoreboardConstants.buttonSize + ScoreboardConstants.buttonPadding
        let preferred: CGFloat = 80
        let side: CGFloat
        if portraitLayout {
            let roomForMaxRow = max(0, (availableWidth - footerMaxWidth) / 2)
            side = min(preferred, max(cornerReserve, roomForMaxRow))
        } else {
            side = preferred
        }
        return max(horizontalSafeInset, side)
    }

    private var footer: some View {
        WeightedActionRow(weights: footerWeights) {
            if complete {
                shotButton(nineBallText("undo", "撤销"), id: "nine_shot_undo",
                           foreground: .white, background: tile) {
                    if onUndo() { resetInput() }
                }
                .disabled(state.finished)
                shotButton(nineBallText("nine_shot_log_finish", "结束本场"), id: "nine_shot_finish",
                           foreground: .white, background: tile) {
                    showFinishConfirmation = true
                }
                .disabled(state.finished)
                shotButton(nineBallText("nine_shot_log_next", "继续下一局"), id: "nine_shot_next",
                           foreground: .white, background: green) {
                    advancedRack = completed?.action.roundNumber
                    resetForNewState()
                }
                .disabled(state.finished)
            } else if hasSelection {
                if !whitePicked {
                    shotButton(nineBallText("nine_ball_event_foul", "犯规"), id: "nine_shot_foul",
                               foreground: foulForeground, background: foulBackground) {
                        requestFoul()
                    }
                    .disabled(state.finished)
                }
                shotButton(nineBallText("nine_shot_log_ok", "确认本杆"), id: "nine_shot_ok",
                           foreground: .white, background: green) {
                    submitChosen()
                }
                .disabled(state.finished)
                shotButton(NSLocalizedString("cancel", comment: ""), id: "nine_shot_cancel",
                           foreground: .white, background: tile) {
                    resetInput()
                }
            } else {
                shotButton(nineBallText("nine_ball_event_foul", "犯规"), id: "nine_shot_foul",
                           foreground: foulForeground, background: foulBackground) {
                    requestFoul()
                }
                .disabled(state.finished)
                shotButton(nineBallText("snooker_foul_switch_turn", "换手"), id: "nine_shot_miss",
                           foreground: handoverForeground, background: handoverBackground,
                           bold: true, border: handoverBorder) {
                    requestMiss()
                }
                .disabled(state.finished)
                if handoffEnabled {
                    shotButton(nineBallText("nine_ball_event_handoff", "让杆"), id: "nine_shot_handoff",
                               foreground: .white, background: tile) {
                        openHandoff()
                    }
                    .disabled(state.finished)
                }
            }
        }
        .frame(maxWidth: footerMaxWidth)
        .padding(.horizontal, footerHorizontalPadding)
        .padding(.top, 8)
        .padding(.bottom, max(16, bottomSafeInset))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("nine_shot_action_row")
    }

    private var footerWeights: [CGFloat] {
        if complete { return [0.55, 1, 1] }
        if hasSelection { return whitePicked ? [1, 1] : [1, 1, 1] }
        return handoffEnabled ? [1, 1.7, 1] : [1, 1.7]
    }

    private func shotButton(
        _ title: String, id: String, foreground: Color, background: Color,
        bold: Bool = false, border: Color = .clear, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: bold ? .bold : .semibold))
                .foregroundStyle(foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(background, in: Capsule())
                .overlay { Capsule().stroke(border, lineWidth: 1) }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, minHeight: 44)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private func confirmationOverlay(_ confirmation: ConfirmationState) -> some View {
        let handoff = confirmation.selected == .handoff
        let joinedBalls = (table.lastPot ?? []) + [9]
        let joinableBefore = confirmation.balls == [9]
            && canJoinLastPot(player, joinedBalls) && table.beforeLastPot(player: player) != nil
            ? table.beforeLastPot(player: player) : nil
        let preTable = confirmation.join && joinableBefore != nil ? (joinableBefore ?? table) : table
        let baseBalls = confirmation.join && joinableBefore != nil ? joinedBalls : confirmation.balls
        let origin: Int? = preTable.nineOrigin.flatMap { value in
            baseBalls.contains(value) ? nil : value
        }
        let balls = confirmationBalls
        let request = NineBallShotRequest(
            player: player, kind: confirmation.selected, balls: balls,
            payer: needsPayer(confirmation.selected) ? confirmation.payer : nil,
            continuePlayer: handoff ? confirmation.receiver : nil,
            joinPrevious: confirmation.join,
            overrideShotWin: confirmation.manualKind && balls.contains(9),
            penaltyName: nil, penaltyAmount: nil, penaltyReceiver: nil, blackNine: false
        )
        let result = preview(for: request)
        let deltas = result.events.first.flatMap { event -> [Int]? in
            switch event {
            case .shotTransferred(_, _, let deltas, _, _, _, _, _, _, _): return deltas
            default: return nil
            }
        } ?? []
        let nextBreaker: Int? = {
            guard result.accepted else { return nil }
            if case .shotTransferred(_, _, _, _, _, _, _, _, let ends, _) = result.events.first, ends {
                return result.state.breakerPlayer
            }
            return nil
        }()
        let manual = confirmation.balls.isEmpty && !handoff
        let scratchAllowed = 9 <= 9 && balls.contains(9) && penaltyEnabled && canBlackNine(confirmation.join)
        GeometryReader { proxy in
        let wide = proxy.size.width >= 570 && proxy.size.width > proxy.size.height && !handoff
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea()
                .onTapGesture { self.confirmation = nil }
            if wide {
                confirmationWideContent(
                    confirmation, deltas: deltas, result: result,
                    nextBreaker: nextBreaker, scratchAllowed: scratchAllowed, available: proxy.size
                )
            } else {
            VStack(spacing: 10) {
                HStack(spacing: 4) {
                    Text(handoff ? kindTitle(.handoff) : manual
                         ? nineBallText("nrec_manual", "手动结算")
                         : nineBallText("nine_shot_log_win", "本局结算"))
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                    Text("· \(name(player))")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if scratchAllowed {
                        Button {
                            onPenalty(NineBallShotPenaltyRequest(
                                player: player, balls: balls, joinPrevious: confirmation.join,
                                fromWhite: false, blackNine: true
                            ))
                            self.confirmation = nil
                            resetInput()
                        } label: {
                            Text(nineBallText("npen_scratch", "改记黑金九"))
                                .font(.system(size: 13))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .frame(height: 32)
                                .background(tile, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("nine_ball_scratch_to_penalty")
                    }
                }
                ScrollView {
                    VStack(spacing: 10) {
                        if handoff {
                            Text(nineBallText("nine_ball_continue_player", "继续击球"))
                                .font(.system(size: 12))
                                .foregroundStyle(muted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            HStack(spacing: 6) {
                                ForEach((0..<playerCount).filter { $0 != player }, id: \.self) { index in
                                    optionButton(name(index), selected: confirmation.receiver == index,
                                                 enabled: true, id: "nine_ball_continue_\(index)") {
                                        var next = confirmation
                                        next.receiver = index
                                        self.confirmation = next
                                    }
                                }
                            }
                        } else {
                            if !balls.isEmpty {
                                if joinableBefore != nil {
                                    HStack(spacing: 8) {
                                        optionButton(String(format: nineBallText("nine_shot_log_join", "与第 %d 杆同进"),
                                                            table.shots),
                                                     selected: confirmation.join, enabled: true,
                                                     id: "nine_shot_join") {
                                            updateConfirmationJoin(true)
                                        }
                                        optionButton(String(format: nineBallText("nine_shot_log_single", "第 %d 杆进九"),
                                                            table.shots + 1),
                                                     selected: !confirmation.join, enabled: true,
                                                     id: "nine_shot_single") {
                                            updateConfirmationJoin(false)
                                        }
                                    }
                                }
                                HStack(spacing: 6) {
                                    Text(String(format: nineBallText("nine_shot_log_shot", "第 %d 杆"),
                                                (preTable.shots) + 1))
                                        .font(.system(size: 13))
                                        .foregroundStyle(muted)
                                    if let originValue = origin {
                                        ballBadge(originValue, size: 28)
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(mint)
                                    }
                                    ballBadge(9, size: 28)
                                    Text(origin != nil
                                         ? nineBallText("nine_shot_log_combo", "传九进袋")
                                         : ((preTable.shots + 1) == 1
                                            ? nineBallText("nine_shot_log_break", "开球进九")
                                            : nineBallText("nine_shot_log_nine_in", "打进 9 号")))
                                        .font(.system(size: 14))
                                        .foregroundStyle(.white)
                                }
                                .frame(maxWidth: .infinity)
                                let others = balls.filter { $0 != 9 }
                                if !others.isEmpty {
                                    HStack(spacing: 3) {
                                        Text(nineBallText("nine_shot_log_same", "同杆进袋"))
                                            .font(.system(size: 12))
                                            .foregroundStyle(muted)
                                        ForEach(others, id: \.self) { value in
                                            ballBadge(value, size: 20)
                                        }
                                    }
                                }
                                if let originValue = origin {
                                    Button {
                                        updateConfirmationAlso(!confirmation.also)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: confirmation.also ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(confirmation.also ? mint : .white)
                                            Text(String(format: nineBallText("nine_shot_log_also", "%d 号球也进袋"), originValue))
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundStyle(confirmation.also ? mint : .white)
                                        }
                                        .frame(maxWidth: .infinity, minHeight: 38)
                                        .background(confirmation.also ? activeBackground : tile,
                                                    in: RoundedRectangle(cornerRadius: 11))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 11)
                                                .stroke(confirmation.also ? green : Color(hex: "818B94"),
                                                        lineWidth: confirmation.also ? 1.5 : 1)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("nine_shot_also")
                                }
                            } else {
                                Text(nineBallText("npen_manual_note", "保留已有记录，不新增杆数或球号。"))
                                    .font(.system(size: 13))
                                    .foregroundStyle(muted)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                            }
                            if manual || confirmation.selected != confirmation.suggested {
                                VStack(spacing: 8) {
                                    ForEach([[NineBallShotKind.normalWin, .bigGold],
                                             [.smallGold, .goldenNine]], id: \.self) { row in
                                        HStack(spacing: 8) {
                                            ForEach(row, id: \.self) { kind in
                                                let active = confirmation.selected == kind
                                                let disabled = kindDisabled(kind, player: player)
                                                Button {
                                                    guard !disabled, !active else { return }
                                                    updateConfirmationKind(kind)
                                                } label: {
                                                    Text("\(kindTitle(kind)) \(signed(winPoints(kind)))")
                                                        .font(.system(size: 14, weight: .medium))
                                                        .foregroundStyle(active ? mint : .white)
                                                        .lineLimit(1)
                                                        .minimumScaleFactor(0.65)
                                                        .frame(maxWidth: .infinity, minHeight: 40)
                                                        .background(active ? activeBackground : tile,
                                                                    in: RoundedRectangle(cornerRadius: 11))
                                                        .overlay {
                                                            RoundedRectangle(cornerRadius: 11)
                                                                .stroke(active ? green : Color.clear, lineWidth: 1.5)
                                                        }
                                                }
                                                .buttonStyle(.plain)
                                                .disabled(disabled)
                                                .opacity(disabled ? 0.38 : 1)
                                                .accessibilityIdentifier("nine_shot_manual_\(kind.rawValue)")
                                            }
                                        }
                                    }
                                }
                            }
                            if playerCount > 2 && !handoff {
                                paymentBlock(confirmation, result: result)
                            } else if needsPayer(confirmation.selected) && playerCount > 2 {
                                payerOptions(confirmation)
                            }
                            if !result.accepted {
                                Text(nineBallText("nine_ball_correct_breaker_hint", "请更正本局开球人"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(.red)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
                .frame(maxHeight: max(140, proxy.size.height - 230))
                if !handoff {
                    totalsBlock(deltas: deltas)
                }
                HStack(spacing: 10) {
                    Button {
                        self.confirmation = nil
                    } label: {
                        Text(NSLocalizedString("cancel", comment: ""))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(tile, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("nine_ball_transfer_back")
                    Button {
                        commitConfirmation()
                    } label: {
                        Text(handoff
                             ? NSLocalizedString("confirm", comment: "")
                             : String(format: nineBallText("nine_ball_confirm_event_format", "确认%@"),
                                      "\(kindTitle(confirmation.selected)) \(handoff ? "" : signed(deltas.indices.contains(player) ? deltas[player] : 0))"))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(green, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!result.accepted)
                    .opacity(result.accepted ? 1 : 0.45)
                    .accessibilityIdentifier("nine_ball_transfer_confirm")
                }
            }
            .padding(14)
            .frame(width: min(UIScreen.main.bounds.width - 32, 460))
            .background(Color(hex: "202525"), in: RoundedRectangle(cornerRadius: 18))
            }
        }
        }
        .accessibilityIdentifier("nine_ball_transfer_dialog")
    }

    /// Landscape / wide settlement: two columns matching Android `wideShot` / HOS `wideWinDialog`.
    @ViewBuilder
    private func confirmationWideContent(
        _ confirmation: ConfirmationState,
        deltas: [Int],
        result: ReduceResult<NineBallChaseState, NineBallChaseEvent>,
        nextBreaker: Int?,
        scratchAllowed: Bool,
        available: CGSize
    ) -> some View {
        let manual = confirmation.balls.isEmpty
        let width = min(available.width - 24, 700)
        let height = min(available.height - 24, 334)
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                confirmationHeaderRow(confirmation, scratchAllowed: scratchAllowed)
                ScrollView {
                    confirmationShotInfo(confirmation)
                        .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                totalsBlock(deltas: deltas, background: Color(hex: "30353C"))
            }
            .padding(.leading, 18)
            .padding(.trailing, 16)
            .padding(.top, 14)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color(hex: "24282D"))

            VStack(alignment: .leading, spacing: 14) {
                confirmationScoreHeader(nextBreaker: nextBreaker)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if manual || confirmation.selected != confirmation.suggested {
                            confirmationKindOptions(confirmation)
                        }
                        if playerCount > 2 {
                            paymentBlock(confirmation, result: result)
                        } else if needsPayer(confirmation.selected) && playerCount > 2 {
                            payerOptions(confirmation)
                        }
                        if !result.accepted {
                            Text(nineBallText("nine_ball_correct_breaker_hint", "请更正本局开球人"))
                                .font(.system(size: 12))
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                confirmationFooter(confirmation, deltas: deltas, accepted: result.accepted, confirmWeight: 2)
            }
            .padding(.leading, 16)
            .padding(.trailing, 18)
            .padding(.top, 14)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color(hex: "1C1F21"))
        }
        .frame(width: max(280, width), height: max(200, height))
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder
    private func confirmationHeaderRow(_ confirmation: ConfirmationState, scratchAllowed: Bool) -> some View {
        HStack(spacing: 4) {
            Text(nineBallText("nine_shot_log_win", "本局结算"))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
            Text("· \(name(player))")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer(minLength: 4)
            if scratchAllowed {
                Button {
                    onPenalty(NineBallShotPenaltyRequest(
                        player: player, balls: confirmationBalls, joinPrevious: confirmation.join,
                        fromWhite: false, blackNine: true
                    ))
                    self.confirmation = nil
                    resetInput()
                } label: {
                    Text(nineBallText("npen_scratch", "改记黑金九"))
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(tile, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("nine_ball_scratch_to_penalty")
            }
        }
        .frame(height: 32)
    }

    @ViewBuilder
    private func confirmationScoreHeader(nextBreaker: Int?) -> some View {
        HStack(spacing: 10) {
            Text(nineBallText("scoreboard_title", "计分"))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
            Spacer(minLength: 4)
            if let nextBreaker {
                HStack(spacing: 6) {
                    Image("ic_snooker_cue")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 17, height: 17)
                        .foregroundStyle(.white)
                    Text(nineBallText("nine_ball_next_breaker", "下局开球"))
                        .font(.system(size: 13))
                        .foregroundStyle(Color(hex: "D7DEE2"))
                        .lineLimit(1)
                    Text(name(nextBreaker))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(mint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                }
            }
        }
        .frame(height: 32)
    }

    @ViewBuilder
    private func confirmationShotInfo(_ confirmation: ConfirmationState) -> some View {
        let joinedBalls = (table.lastPot ?? []) + [9]
        let joinableBefore = confirmation.balls == [9]
            && canJoinLastPot(player, joinedBalls) && table.beforeLastPot(player: player) != nil
            ? table.beforeLastPot(player: player) : nil
        let preTable = confirmation.join && joinableBefore != nil ? (joinableBefore ?? table) : table
        let baseBalls = confirmation.join && joinableBefore != nil ? joinedBalls : confirmation.balls
        let origin: Int? = preTable.nineOrigin.flatMap { value in
            baseBalls.contains(value) ? nil : value
        }
        let balls = confirmationBalls
        let others = balls.filter { $0 != 9 }
        VStack(spacing: 10) {
            if balls.isEmpty {
                Text(nineBallText("npen_manual_note", "保留已有记录，不新增杆数或球号。"))
                    .font(.system(size: 13))
                    .foregroundStyle(muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            } else {
                if joinableBefore != nil {
                    HStack(spacing: 8) {
                        optionButton(String(format: nineBallText("nine_shot_log_join", "与第 %d 杆同进"),
                                            table.shots),
                                     selected: confirmation.join, enabled: true,
                                     id: "nine_shot_join") {
                            updateConfirmationJoin(true)
                        }
                        optionButton(String(format: nineBallText("nine_shot_log_single", "第 %d 杆进九"),
                                            table.shots + 1),
                                     selected: !confirmation.join, enabled: true,
                                     id: "nine_shot_single") {
                            updateConfirmationJoin(false)
                        }
                    }
                }
                HStack(spacing: 6) {
                    Text(String(format: nineBallText("nine_shot_log_shot", "第 %d 杆"),
                                (preTable.shots) + 1))
                        .font(.system(size: 13))
                        .foregroundStyle(muted)
                    if let originValue = origin {
                        ballBadge(originValue, size: 28)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(mint)
                    }
                    ballBadge(9, size: 28)
                    Text(origin != nil
                         ? nineBallText("nine_shot_log_combo", "传九进袋")
                         : ((preTable.shots + 1) == 1
                            ? nineBallText("nine_shot_log_break", "开球进九")
                            : nineBallText("nine_shot_log_nine_in", "打进 9 号")))
                        .font(.system(size: 14))
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
                if !others.isEmpty {
                    HStack(spacing: 3) {
                        Text(nineBallText("nine_shot_log_same", "同杆进袋"))
                            .font(.system(size: 12))
                            .foregroundStyle(muted)
                        ForEach(others, id: \.self) { value in
                            ballBadge(value, size: 20)
                        }
                    }
                }
                if let originValue = origin {
                    Button {
                        updateConfirmationAlso(!confirmation.also)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: confirmation.also ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(confirmation.also ? mint : .white)
                            Text(String(format: nineBallText("nine_shot_log_also", "%d 号球也进袋"), originValue))
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(confirmation.also ? mint : .white)
                        }
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(confirmation.also ? activeBackground : tile,
                                    in: RoundedRectangle(cornerRadius: 11))
                        .overlay {
                            RoundedRectangle(cornerRadius: 11)
                                .stroke(confirmation.also ? green : Color(hex: "818B94"),
                                        lineWidth: confirmation.also ? 1.5 : 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("nine_shot_also")
                }
            }
        }
    }

    @ViewBuilder
    private func confirmationKindOptions(_ confirmation: ConfirmationState) -> some View {
        VStack(spacing: 8) {
            ForEach([[NineBallShotKind.normalWin, .bigGold],
                     [.smallGold, .goldenNine]], id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { kind in
                        let active = confirmation.selected == kind
                        let disabled = kindDisabled(kind, player: player)
                        Button {
                            guard !disabled, !active else { return }
                            updateConfirmationKind(kind)
                        } label: {
                            Text("\(kindTitle(kind)) \(signed(winPoints(kind)))")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(active ? mint : .white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(active ? activeBackground : tile,
                                            in: RoundedRectangle(cornerRadius: 11))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 11)
                                        .stroke(active ? green : Color.clear, lineWidth: 1.5)
                                }
                        }
                        .buttonStyle(.plain)
                        .disabled(disabled)
                        .opacity(disabled ? 0.38 : 1)
                        .accessibilityIdentifier("nine_shot_manual_\(kind.rawValue)")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func confirmationFooter(_ confirmation: ConfirmationState, deltas: [Int], accepted: Bool, confirmWeight: CGFloat) -> some View {
        let total = 1 + max(0.1, confirmWeight)
        GeometryReader { geo in
            let usable = max(0, geo.size.width - 10)
            HStack(spacing: 10) {
                Button {
                    self.confirmation = nil
                } label: {
                    Text(NSLocalizedString("cancel", comment: ""))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(tile, in: Capsule())
                }
                .buttonStyle(.plain)
                .frame(width: usable / total)
                .accessibilityIdentifier("nine_ball_transfer_back")
                Button {
                    commitConfirmation()
                } label: {
                    Text(String(format: nineBallText("nine_ball_confirm_event_format", "确认%@"),
                                "\(kindTitle(confirmation.selected)) \(signed(deltas.indices.contains(player) ? deltas[player] : 0))"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(green, in: Capsule())
                }
                .buttonStyle(.plain)
                .frame(width: usable * max(0.1, confirmWeight) / total)
                .disabled(!accepted)
                .opacity(accepted ? 1 : 0.45)
                .accessibilityIdentifier("nine_ball_transfer_confirm")
            }
        }
        .frame(height: 44)
    }

    private func optionButton(_ title: String, selected: Bool, enabled: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(selected ? mint : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity, minHeight: 40)
                .padding(.horizontal, 4)
                .background(selected ? activeBackground : tile, in: RoundedRectangle(cornerRadius: 11))
                .overlay {
                    RoundedRectangle(cornerRadius: 11)
                        .stroke(selected ? green : Color.clear, lineWidth: 1.5)
                }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityIdentifier(id)
    }

    private func winPoints(_ kind: NineBallShotKind) -> Int {
        let base: Int
        switch kind {
        case .bigGold: base = state.config.bigGold
        case .smallGold: base = state.config.smallGold
        case .goldenNine: base = state.config.goldenNine
        default: base = state.config.normalWin
        }
        let allPay = kind == .bigGold || kind == .goldenNine
            || (kind == .smallGold && state.config.smallGoldAllPay)
        return base * (allPay ? max(1, playerCount - 1) : 1)
    }

    @ViewBuilder
    private func payerOptions(_ confirmation: ConfirmationState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(nineBallText("nine_ball_payer", "付分人"))
                .font(.system(size: 12))
                .foregroundStyle(muted)
            HStack(spacing: 6) {
                ForEach((0..<playerCount).filter { $0 != player }, id: \.self) { index in
                    optionButton(name(index), selected: confirmation.payer == index,
                                 enabled: true, id: "nine_ball_payer_\(index)") {
                        var next = confirmation
                        next.payer = index
                        self.confirmation = next
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func paymentBlock(_ confirmation: ConfirmationState, result: ReduceResult<NineBallChaseState, NineBallChaseEvent>) -> some View {
        let needs = needsPayer(confirmation.selected)
        VStack(alignment: .leading, spacing: 8) {
            Text(needs ? nineBallText("nine_ball_payer", "付分人")
                 : nineBallText("nine_shot_log_pay_all", "全员付分"))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
            if needs {
                payerOptions(confirmation)
            } else {
                HStack(spacing: 9) {
                    Text(String(format: nineBallText("nine_shot_log_pay_each", "每人 %1$d 分 × %2$d 人"),
                                basePoints(confirmation.selected), max(0, playerCount - 1)))
                        .font(.system(size: 14))
                        .foregroundStyle(muted)
                    Spacer(minLength: 4)
                    let delta = playerDelta(result, player: player)
                    Text(String(format: nineBallText("nine_shot_log_received", "共收 %d 分"), delta))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(mint)
                }
            }
        }
        .padding(10)
        .background(tile.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
    }

    private func basePoints(_ kind: NineBallShotKind) -> Int {
        switch kind {
        case .bigGold: state.config.bigGold
        case .smallGold: state.config.smallGold
        case .goldenNine: state.config.goldenNine
        default: state.config.normalWin
        }
    }

    private func playerDelta(_ result: ReduceResult<NineBallChaseState, NineBallChaseEvent>, player: Int) -> Int {
        guard result.accepted,
              case .shotTransferred(_, _, let deltas, _, _, _, _, _, _, _) = result.events.first,
              deltas.indices.contains(player) else { return 0 }
        return deltas[player]
    }

    @ViewBuilder
    private func totalsBlock(deltas: [Int], background: Color = Color(hex: "1E2426")) -> some View {
        HStack(alignment: .bottom, spacing: 0) {
            Text(nineBallText("nine_shot_log_total", "总分"))
                .font(.system(size: 11))
                .foregroundStyle(muted)
                .padding(.trailing, 4)
            ForEach(0..<playerCount, id: \.self) { index in
                let delta = deltas.indices.contains(index) ? deltas[index] : 0
                VStack(spacing: 3) {
                    Text(name(index))
                        .font(.system(size: 12))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    Text(signed(delta))
                        .font(.system(size: 19, weight: .bold).monospacedDigit())
                        .foregroundStyle(delta > 0 ? mint : delta < 0 ? negative : .white)
                    Text("\(state.playerPoints[index] + delta)")
                        .font(.system(size: 11))
                        .foregroundStyle(muted)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
        .background(background, in: RoundedRectangle(cornerRadius: 12))
    }

    private func ballBadge(_ number: Int, size: CGFloat) -> some View {
        ThreePoolNumberBall(value: number, diameter: size)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func correctionOverlay(_ target: Int) -> some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea()
                .onTapGesture { correctTarget = nil }
            VStack(spacing: 10) {
                Text(nineBallText("nine_shot_log_correct", "更正持杆人"))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                Button {
                    correctTarget = nil
                    _ = submit(NineBallShotRequest(
                        player: player, kind: .correct, balls: [], payer: nil, continuePlayer: target,
                        joinPrevious: false, overrideShotWin: false, penaltyName: nil,
                        penaltyAmount: nil, penaltyReceiver: nil, blackNine: false
                    ))
                } label: {
                    Text(name(target))
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("nine_shot_correct_\(target)")
            }
            .padding(14)
            .frame(width: min(UIScreen.main.bounds.width - 48, 360))
            .background(Color(hex: "202525"), in: RoundedRectangle(cornerRadius: 18))
        }
    }

    private var finishOverlay: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea()
            VStack(spacing: 12) {
                Text(nineBallText("nine_shot_log_finish", "结束本场"))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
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
                .background(Color(hex: "282C30"), in: RoundedRectangle(cornerRadius: 12))
                HStack(spacing: 10) {
                    Button {
                        showFinishConfirmation = false
                    } label: {
                        Text(NSLocalizedString("cancel", comment: ""))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(tile, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Button {
                        showFinishConfirmation = false
                        onFinish()
                    } label: {
                        Text(NSLocalizedString("confirm", comment: ""))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(green, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
            .frame(width: min(UIScreen.main.bounds.width - 48, 320))
            .background(Color(hex: "202525"), in: RoundedRectangle(cornerRadius: 18))
        }
    }
}

private struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
/// Lay out action buttons proportionally, matching Compose `Row(weight)`.
private struct WeightedActionRow: Layout {
    let weights: [CGFloat]
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width }
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 44
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let total = max(1, weights.prefix(subviews.count).reduce(0, +))
        let gaps = spacing * CGFloat(max(0, subviews.count - 1))
        let available = max(0, bounds.width - gaps)
        var x = bounds.minX
        for (index, view) in subviews.enumerated() {
            let weight = index < weights.count ? weights[index] : 1
            let width = available * weight / total
            view.place(
                at: CGPoint(x: x, y: bounds.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: width, height: bounds.height)
            )
            x += width + spacing
        }
    }
}
