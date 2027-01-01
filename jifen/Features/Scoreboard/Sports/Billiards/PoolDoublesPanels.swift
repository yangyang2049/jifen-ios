import ScoreCore
import SwiftUI

// MARK: - Log panel

struct PairDoublesLogPanel: View {
    let rules: PairRules
    let shots: [PairShot]
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(pairText("rotation_records", "Match records"))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.white)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 34, height: 34)
                        .background(PairDoublesPalette.card, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(pairText("close", "Close"))
                .accessibilityIdentifier("pair_log_close")
            }

            ScrollView {
                LazyVStack(spacing: 12) {
                    PairPlayerStatistics(rules: rules, shots: shots, live: true)
                    if shots.isEmpty {
                        Text(pairText("pair_empty", "No shots yet"))
                            .foregroundStyle(PairDoublesPalette.light)
                    }
                    ForEach(shots.indices.reversed(), id: \.self) { index in
                        let shot = shots[index]
                        Divider().overlay(Color.white.opacity(0.15))
                        PairHistoryRow(rules: rules, shot: shot, live: true)
                            .accessibilityIdentifier("pair_log_shot_\(shot.rack)_\(index)")
                    }
                }
                .padding(.bottom, Theme.sm)
            }
        }
        .padding(Theme.padding)
        .frame(maxWidth: 540, maxHeight: 330)
        .background(PairDoublesPalette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, Theme.padding)
    }

}

// MARK: - Shared live and archived shot history

struct PairPlayerStatistics: View {
    let rules: PairRules
    let shots: [PairShot]
    let live: Bool

    var body: some View {
        VStack(spacing: 10) {
            Text(rules.singles
                 ? pairText("race_shot_title", "8-Ball Race")
                 : (rules.byVisit ? pairText("pair_visit", "By visit") : pairText("pair_shot", "By shot")))
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(live ? Color.white : Theme.textPrimary)
            PairSettlementRows(rules: rules, shots: shots, flipped: false, live: live)
            if !live {
                Text(ruleSummary)
                    .font(.system(size: 13))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.textSecondary)
            }
            ForEach(rules.singles ? [0, 2] : [0, 1, 2, 3], id: \.self) { seat in
                let played = shots.filter { $0.seat == seat && $0.kind != .correct && $0.kind != .remaining && $0.kind != .handicap }
                let fouls = played.filter { PoolDoubles.foul(kind: $0.kind) }.count
                HStack(spacing: 8) {
                    Circle().fill(Color(hex: seat < 2 ? "F55252" : "3896FF")).frame(width: 9, height: 9)
                    Text(rules.names.indices.contains(seat) ? rules.names[seat] : "—")
                        .lineLimit(1)
                        .font(.system(size: 15))
                        .foregroundStyle(live ? Color.white : Theme.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(pairTextFormat("pair_shots", "%1$d shots · %2$d fouls", played.count, fouls))
                        .font(.system(size: 14))
                        .foregroundStyle(live ? PairDoublesPalette.light : Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .layoutPriority(1)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("pair_stats_seat_\(seat)")
            }
        }
    }

    private var ruleSummary: String {
        var parts = [pairTextFormat("pair_target", "Race to %1$d", rules.target)]
        if rules.target > 1 {
            parts.append(rules.winnerBreak ? pairText("nine_ball_winner_breaks", "Winner breaks")
                         : pairText("nine_ball_alternate_breaks", "Alternate breaks"))
        }
        if rules.bonus > 0, (0...1).contains(rules.receiving) {
            let direction = rules.receiving == 0 ? pairText("pair_blue_gives", "Blue gives red")
                : pairText("pair_red_gives", "Red gives blue")
            parts.append("\(direction) \(rules.bonus)")
        }
        if let ball = rules.ballHandicap {
            let badge = EightBallBallHandicapPresenter.badge(config: ball)
            if !badge.isEmpty { parts.append(badge) }
        }
        if rules.callBlack { parts.append(pairText("pair_call_black", "Call the 8")) }
        if PoolDoubles.showsRewardPoints(rules) {
            parts.append(pairText("pair_regular_points", "Regular win points") + " " +
                PoolDoubles.pointText(PoolDoubles.clearancePoints(rules, clearance: nil)))
            for kind in [PairClearance.breakRun, .tableRun] {
                parts.append(pairTextFormat("pair_clearance_tag_mul", "%1$@ %2$@ pts",
                    PairDoublesDerive.clearanceName(kind), PoolDoubles.pointText(PoolDoubles.clearancePoints(rules, clearance: kind))))
            }
        }
        if rules.trackBalls { parts.append(pairText("nine_ball_shot_mode", "Shot tracking")) }
        let played = shots.filter { $0.kind != .correct && $0.kind != .remaining && $0.kind != .handicap }
        let fouls = played.filter { PoolDoubles.foul(kind: $0.kind) }.count
        let totals = pairTextFormat("pair_shots", "%1$d shots · %2$d fouls", played.count, fouls)
        return parts.joined(separator: " · ") + "\n" + totals
    }
}

struct PairHistoryRow: View {
    let rules: PairRules
    let shot: PairShot
    let live: Bool
    /// 非单打记录详情传入：使用 `A1/A2/B1/B2` 席位码并在右侧展示下一杆席位。
    var nextSeat: Int? = nil

    private var usesSeatColumns: Bool { !live && !rules.singles && nextSeat != nil }
    private var secondary: Color { live ? PairDoublesPalette.light : Theme.textSecondary }
    private var primary: Color { live ? Color.white : Theme.textPrimary }

    private static let seatCodes = ["A1", "A2", "B1", "B2"]

    static func seatCode(_ seat: Int) -> String {
        seatCodes.indices.contains(seat) ? seatCodes[seat] : "—"
    }

    /// 推算本局下一杆持杆席位（更正/重开取明确目标；调余球/让球跳过）。
    static func inferredNextSeat(in shots: [PairShot], at index: Int) -> Int {
        guard shots.indices.contains(index) else { return -1 }
        let shot = shots[index]
        if shot.kind == .correct || shot.kind == .rerack { return shot.choice }
        if shot.kind == .win || shot.kind == .loss || shot.kind == .remaining || shot.kind == .handicap { return -1 }
        if index + 1 < shots.count {
            for nextIndex in (index + 1)..<shots.count {
                let next = shots[nextIndex]
                if next.rack != shot.rack { break }
                if next.kind != .remaining && next.kind != .handicap { return next.seat }
            }
        }
        return -1
    }

    private var result: String {
        if usesSeatColumns {
            if shot.kind == .correct { return pairText("pair_correct", "Correct shooter") }
            if shot.kind == .rerack, shot.choice != shot.seat {
                return pairText("record_pool_opponent_breaks", "Opponent breaks")
            }
        }
        let label = PairDoublesDerive.shotLabel(match: PairMatch(rules: rules, first: 0), shot: shot)
        if shot.kind == .correct, !live { return pairText("pair_correct", "Correct shooter") + " → " + label }
        return label
    }

    private var resultColor: Color {
        if PoolDoubles.foul(kind: shot.kind) { return live ? PairDoublesPalette.danger : .red }
        if shot.kind == .win {
            if shot.clearance == .breakRun { return live ? PairDoublesPalette.breakLive : PairDoublesPalette.breakLabel }
            if shot.clearance == .tableRun { return live ? PairDoublesPalette.green : PairDoublesPalette.clearanceText }
            return live ? .mint : Theme.primary
        }
        if !live && [.miss, .blackMiss, .correct, .handicap].contains(shot.kind) { return secondary }
        return primary
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 8) {
                if !live {
                    Text(shot.kind == .correct || shot.kind == .remaining || shot.kind == .handicap ? "—" : String(shot.stroke))
                        .font(.system(size: 13)).foregroundStyle(secondary)
                        .frame(width: 32, alignment: .leading)
                }
                if usesSeatColumns {
                    seatTag(shot.kind == .remaining ? -1 : shot.seat, teamFallback: shot.kind == .remaining ? (shot.seat >> 1) : nil)
                    Text(result)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(resultColor)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .center)
                    seatTag(nextSeat ?? -1)
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        if live {
                            Text(shot.kind == .remaining ? pairText("pair_remaining_adjust", "Adjust balls left")
                                 : shot.kind == .handicap ? pairText("race_handicap_log", "Handicap removed")
                                 : shot.kind == .correct ? pairText("pair_correct", "Correct shooter")
                                 : pairTextFormat("pair_index", "Rack %1$d · Shot %2$d", shot.rack, shot.stroke))
                                .font(.system(size: 12)).foregroundStyle(secondary)
                        }
                        HStack(spacing: 6) {
                            Circle().fill(PairDoublesPalette.team(shot.seat >> 1)).frame(width: 7, height: 7)
                            Text(shot.kind == .remaining ? PairDoublesDerive.teamName(shot.seat >> 1)
                                 : (rules.names.indices.contains(shot.seat) ? rules.names[shot.seat] : "—"))
                                .font(.system(size: 14, weight: .medium)).lineLimit(1).foregroundStyle(primary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(result)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(resultColor)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            if let detail = shot.detail { detailViews(detail: detail) }
            if let balls = shot.balls, !balls.isEmpty { ballRows(balls) }
        }
        .padding(.vertical, Theme.Inset.compact)
        .frame(minHeight: live ? 38 : 44)
    }

    private func seatTag(_ seat: Int, teamFallback: Int? = nil) -> some View {
        HStack(spacing: 4) {
            if seat >= 0 {
                Circle().fill(PairDoublesPalette.team(seat >> 1)).frame(width: 7, height: 7)
            } else if let teamFallback {
                Circle().fill(PairDoublesPalette.team(teamFallback)).frame(width: 7, height: 7)
            }
            let code = seat >= 0
                ? Self.seatCode(seat)
                : (teamFallback.map { $0 == 0 ? "A" : "B" } ?? "—")
            Text(code)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(seat >= 0 || teamFallback != nil ? primary : secondary)
                .lineLimit(1)
        }
        .frame(width: 46, alignment: .center)
        .accessibilityLabel(
            seat >= 0 && rules.names.indices.contains(seat)
                ? "\(Self.seatCode(seat)) \(rules.names[seat])"
                : (teamFallback.map { PairDoublesDerive.teamName($0) } ?? "—")
        )
    }

    private func ballRows(_ balls: [Int]) -> some View {
        VStack(alignment: .trailing, spacing: 3) {
            ForEach(Array(stride(from: 0, to: balls.count, by: 7)), id: \.self) { start in
                HStack(spacing: 4) {
                    ForEach(start..<min(start + 7, balls.count), id: \.self) { index in
                        PairDoublesBallChip(number: balls[index], diameter: 23)
                            .overlay(Circle().strokeBorder(live ? Color.clear : Theme.textPrimary.opacity(0.22), lineWidth: 1))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func detailViews(detail: PairShotDetail) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            if detail.white != .onTable {
                Text(detail.white == .pocketed
                     ? pairText("pair_cue_pocket", "Cue ball pocketed")
                     : pairText("pair_cue_off", "Cue ball off table"))
                    .font(.system(size: 12))
                    .foregroundStyle(live ? PairDoublesPalette.danger : Color.red)
            }
            if detail.black != .onTable {
                Text(blackDetailText(detail: detail))
                    .font(.system(size: 12))
                    .foregroundStyle(primary)
            }
            if !detail.off.isEmpty {
                VStack(alignment: .trailing, spacing: 4) {
                    Text(pairText("pair_off_mode", "Off table"))
                        .font(.system(size: 12))
                        .foregroundStyle(live ? PairDoublesPalette.liveHint : Theme.textSecondary)
                    ballRows(detail.off)
                }
            }
            ForEach(detail.reasons, id: \.self) { reason in
                Text(PairDoublesDerive.reasonText(reason))
                    .font(.system(size: 12))
                    .foregroundStyle(live ? PairDoublesPalette.danger : Color.red)
            }
        }
    }

    private func blackDetailText(detail: PairShotDetail) -> String {
        if detail.black == .offTable { return pairText("pair_black_off", "8-ball off table") }
        if detail.calledPocket == false { return pairText("pair_wrong_pocket_hint", "8-ball in the wrong pocket") }
        return pairText("pair_black_pocket", "8-ball pocketed")
    }
}

// MARK: - Summary / result panel

private struct PairSettlementRows: View {
    let rules: PairRules
    let shots: [PairShot]
    let flipped: Bool
    let live: Bool

    var body: some View {
        let totals = PoolDoubles.Settlement(rules: rules, shots: shots)
        VStack(spacing: 4) {
            if PoolDoubles.showsRewardPoints(rules) {
                row("pair_reward_total", totals.points.map(PoolDoubles.pointText))
            }
            row("pair_break_run_count", totals.breakRuns.map(String.init))
            row("pair_table_run_count", totals.tableRuns.map(String.init))
        }
        .foregroundStyle(live ? Color.white : Theme.textPrimary)
    }

    private func row(_ key: String, _ values: [String]) -> some View {
        HStack {
            Text(values[flipped ? 1 : 0]).frame(maxWidth: .infinity)
            Text(NSLocalizedString(key, comment: "")).multilineTextAlignment(.center)
                .font(.system(size: 13)).foregroundStyle(live ? PairDoublesPalette.light : Theme.textSecondary)
            Text(values[flipped ? 0 : 1]).frame(maxWidth: .infinity)
        }
        .font(.system(size: 15, weight: .medium))
        .accessibilityIdentifier(key)
    }
}

struct PairDoublesSummaryPanel: View {
    let match: PairMatch
    let flipped: Bool
    let onAgain: () -> Void
    let onDetail: () -> Void
    let onUndo: () -> Void
    let onExit: () -> Void

    private var winnerSide: Int? {
        guard match.score.count == 2 else { return nil }
        if match.score[0] == match.score[1] { return nil }
        return match.score[0] > match.score[1] ? 0 : 1
    }

    private var title: String {
        winnerSide == nil
            ? pairText("game_over_draw", "Draw")
            : pairText("game_over_title", "Game over")
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            summary.fixedSize(horizontal: false, vertical: true)
            ScrollView { summary }
        }
    }

    private var summary: some View {
        VStack(spacing: 12) {
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Color.white)
                .multilineTextAlignment(.center)

            HStack(spacing: 8) {
                Text(match.rules.singles ? pairText("race_shot_title", "8-Ball Race") : pairText("pair_title", "2V2"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(PairDoublesPalette.light)
            }

            HStack(alignment: .top, spacing: 12) {
                let order = flipped ? [1, 0] : [0, 1]
                ForEach(order, id: \.self) { side in
                    resultTeam(side: side)
                }
            }

            PairSettlementRows(rules: match.rules, shots: match.shots, flipped: flipped, live: true)
            summaryButton(id: "pair_summary_again", label: pairText("rotation_again", "再来一场"), primary: true, action: onAgain)
            HStack(spacing: 10) {
                summaryButton(id: "pair_summary_detail", label: pairText("rotation_records", "本场记录"), action: onDetail)
                summaryButton(id: "pair_summary_undo", label: pairText("trio_undo", "撤销上一步"), action: onUndo)
                summaryButton(id: "pair_summary_exit", label: pairText("exit", "退出"), action: onExit)
            }
        }
        .padding(Theme.padding)
        .frame(maxWidth: 560)
        .background(PairDoublesPalette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, Theme.padding)
    }

    private func resultTeam(side: Int) -> some View {
        let seats = PairDoublesDerive.memberSeats(side: side, singles: match.rules.singles)
        let score = match.score.indices.contains(side) ? match.score[side] : 0
        let isWinner = winnerSide == side
        return VStack(spacing: 6) {
            if match.rules.singles {
                Text(PairDoublesDerive.displaySideName(match, side: side))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
            } else {
                Text(PairDoublesDerive.teamName(side))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.white)
                VStack(spacing: 2) {
                    ForEach(seats, id: \.self) { seat in
                        let name = match.rules.names.indices.contains(seat) ? match.rules.names[seat] : ""
                        Text(name)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                    }
                }
            }
            Text("\(score)")
                .font(.system(size: 34, weight: .heavy))
                .foregroundStyle(isWinner ? PairDoublesPalette.green : Color.white)
        }
        .frame(maxWidth: .infinity)
    }

    private func summaryButton(id: String, label: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 15, weight: primary ? .bold : .medium))
                .foregroundStyle(primary ? Color.white : Color.white.opacity(0.9))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(primary ? PairDoublesPalette.green : PairDoublesPalette.card)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}
