import SwiftUI
import ScoreCore

// MARK: - 记录模型

/// 从已存记录还原黑八 2V2 双打对局；无法解释的记录返回 nil。
struct PoolDoublesRecordModel {
    let match: PairMatch
    let flipped: Bool

    static func recognize(_ record: ScoreboardRecord) -> Bool {
        record.gameType == .eightBall && PairDoublesRecordSupport.restoreMatch(record: record) != nil
    }

    init?(record: ScoreboardRecord) {
        guard record.gameType == .eightBall,
              let restored = PairDoublesRecordSupport.restoreMatch(record: record) else { return nil }
        self.match = restored.match
        self.flipped = restored.flipped
    }

    var rules: PairRules { match.rules }
    var names: [String] { match.rules.names }

    func teamName(_ side: Int) -> String {
        if rules.singles {
            let pair = PoolDoubles.raceShotNames(rules)
            return pair.indices.contains(side) ? pair[side] : ""
        }
        let start = side * 2
        guard names.count >= start + 2 else { return "" }
        return "\(names[start]) / \(names[start + 1])"
    }

    func name(_ seat: Int) -> String {
        names.indices.contains(seat) ? names[seat] : ""
    }

    var racks: [PoolDoublesRackSummary] {
        var result: [PoolDoublesRackSummary] = []
        var currentIndex = 0
        let shots = match.shots
        var scores = [0, 0]
        let rules = match.rules
        if rules.receiving == 0 || rules.receiving == 1 {
            scores[rules.receiving] = min(max(0, rules.bonus), rules.target - 1)
        }
        while currentIndex < shots.count {
            let rack = shots[currentIndex].rack
            var end = currentIndex
            while end + 1 < shots.count, shots[end + 1].rack == rack { end += 1 }
            let slice = Array(shots[currentIndex...end])
            var winnerSide: Int?
            var rackClearance: PairClearance?
            var rackPoints = 1.0
            for shot in slice where shot.kind == .win || shot.kind == .loss {
                let side = shot.kind == .loss ? 1 - (shot.seat >> 1) : shot.seat >> 1
                guard scores.indices.contains(side) else { continue }
                let gain = PoolDoubles.clearancePoints(rules, clearance: shot.clearance)
                scores[side] += 1
                rackPoints = gain
                winnerSide = side
                if shot.kind == .win {
                    rackClearance = shot.clearance
                }
            }
            let pots = slice.filter { $0.kind == .pot }.count
            let fouls = slice.filter { PoolDoubles.foul(kind: $0.kind) }.count
            result.append(PoolDoublesRackSummary(
                number: rack,
                shots: slice,
                winnerSide: winnerSide,
                clearance: rackClearance,
                points: rackPoints,
                teamScores: scores,
                potCount: pots,
                foulCount: fouls
            ))
            currentIndex = end + 1
        }
        return result
    }
}

struct PoolDoublesRackSummary: Identifiable {
    let number: Int
    let shots: [PairShot]
    let winnerSide: Int?
    let clearance: PairClearance?
    let points: Double
    let teamScores: [Int]
    let potCount: Int
    let foulCount: Int
    var id: Int { number }
}

// MARK: - 文案

enum PoolDoublesRecordText {
    static func l(_ key: String, _ fallback: String) -> String {
        NSLocalizedString(key, value: fallback, comment: "")
    }

    static func label(shot: PairShot, rules: PairRules) -> String {
        let shooterSide = shot.seat >> 1
        let base = baseLabel(shot: shot, rules: rules)
        switch shot.kind {
        case .pot, .handicap:
            if let balls = shot.balls, !balls.isEmpty {
                let joined = balls.map { String($0) }.joined(separator: ", ")
                return "\(shooterText(shot, rules)) · \(base) \(joined)"
            }
            return "\(shooterText(shot, rules)) · \(base)"
        case .correct:
            return base
        case .remaining:
            return "\(PairDoublesDerive.teamName(shooterSide)) · \(base)"
        default:
            _ = shooterSide
            return "\(shooterText(shot, rules)) · \(base)"
        }
    }

    static func shooterText(_ shot: PairShot, _ rules: PairRules) -> String {
        rules.names.indices.contains(shot.seat) ? rules.names[shot.seat] : ""
    }

    static func baseLabel(shot: PairShot, rules: PairRules) -> String {
        if shot.opponentOnly == true { return l("pair_opponent", "仅进对方球") }
        switch shot.kind {
        case .pot: return l("pair_h_pot", "进球")
        case .solid: return l("trio_solid", "全色")
        case .stripe: return l("trio_stripe", "花色")
        case .miss: return l("pair_h_miss", "未进")
        case .safe: return l("pair_safe", "防守换手")
        case .foul:
            if shot.behind == true { return l("pair_behind", "对方线后自由球") }
            return l("pair_h_foul", "犯规")
        case .spot: return l("pair_h_spot", "黑八复位")
        case .stay: return l("pair_h_stay", "白球原位")
        case .accept: return l("pair_accept", "接受台面，获得自由球")
        case .rerack:
            if shot.choice == shot.seat { return l("pair_repeat", "原开球人重开并警告") }
            let name = rules.names.indices.contains(shot.choice) ? rules.names[shot.choice] : ""
            return pairTextFormat("pair_retry", "对方重开 · %1$@", name)
        case .win:
            if let clearance = shot.clearance {
                let name = PairDoublesDerive.clearanceName(clearance)
                let pts = shot.points ?? PoolDoubles.clearancePoints(rules, clearance: clearance)
                if PoolDoubles.showsRewardPoints(rules), pts != 1 {
                    return pairTextFormat("pair_clearance_shot_mul_label", "8-ball · %1$@ +%2$@", name, PoolDoubles.pointText(pts))
                }
                return pairTextFormat("pair_clearance_shot_label", "8-ball · %1$@", name)
            }
            return l("pair_black_rack_win", "本局获胜")
        case .loss: return l("pair_loss", "本局判负")
        case .correct:
            let action = l("pair_correct", "更正持杆人")
            return rules.names.indices.contains(shot.choice) ? action + " → " + rules.names[shot.choice] : action
        case .blackMiss: return l("pair_h_black_miss", "黑八未进")
        case .handicap: return l("race_handicap_log", "Handicap removed")
        case .remaining: return pairTextFormat("pair_remaining_count", "%d left", shot.choice)
        }
    }

    static func reasonLabel(_ id: String) -> String {
        switch id {
        case "noContact": return l("pair_no_contact", "未碰球")
        case "wrongFirst": return l("pair_wrong_first", "先碰错球")
        case "noRail": return l("pair_no_rail", "无进球且未碰库")
        case "doubleHit": return l("pair_double_hit", "连击")
        case "push": return l("pair_push", "推杆")
        case "touch": return l("pair_touch", "违规碰球")
        case "moving": return l("pair_moving", "球未停稳出杆")
        case "feet": return l("pair_feet", "双脚离地")
        case "frozen": return l("pair_frozen", "贴球违规")
        case "jumpShot": return l("pair_jump_shot", "跳球违规")
        case "ballInHand": return l("pair_ball_in_hand", "自由球违规")
        case "turnOrder": return l("pair_turn_order", "出杆顺序错误")
        case "timeout": return l("pair_timeout", "出杆超时")
        default: return l("pair_other_reason", "其他犯规")
        }
    }
}

// MARK: - 复盘 / 流水

struct PoolDoublesRecordRecapSection: View {
    let model: PoolDoublesRecordModel

    var body: some View {
        VStack(spacing: 12) {
            PairPlayerStatistics(rules: model.rules, shots: model.match.shots, live: false)
            if model.match.shots.isEmpty {
                Text(pairText("pair_empty", "No shots yet"))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(Theme.md)
        .frame(maxWidth: .infinity)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct PoolDoublesRecordTimelineSection: View {
    let model: PoolDoublesRecordModel
    @State private var expandedRacks: Set<Int> = []

    var body: some View {
        let racks = model.racks
        LazyVStack(spacing: 12) {
            if !racks.isEmpty, !model.rules.singles {
                doublesRosterCard
            }
            if racks.isEmpty {
                Text(pairText("pair_empty", "No shots yet"))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(Theme.md)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
            }
            ForEach(racks) { rack in
                rackCard(rack, collapsible: racks.count > 1)
            }
        }
    }

    private var doublesRosterCard: some View {
        VStack(spacing: 8) {
            ForEach([0, 1], id: \.self) { row in
                HStack(spacing: 12) {
                    rosterItem(seat: row)
                    rosterItem(seat: row + 2)
                }
            }
        }
        .padding(.horizontal, Theme.Inset.field)
        .padding(.vertical, Theme.spacing)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func rosterItem(seat: Int) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(PairDoublesPalette.team(seat >> 1))
                .frame(width: 7, height: 7)
            Text(PairHistoryRow.seatCode(seat))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 24, alignment: .leading)
            Text(model.name(seat))
                .font(.system(size: 13))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rackCard(_ rack: PoolDoublesRackSummary, collapsible: Bool) -> some View {
        let expanded = !collapsible || expandedRacks.contains(rack.number)
        return VStack(spacing: 0) {
            if collapsible {
                Button {
                    if !expandedRacks.insert(rack.number).inserted {
                        expandedRacks.remove(rack.number)
                    }
                } label: {
                    HStack(spacing: 8) {
                        rackTitle(rack)
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pair_history_rack_\(rack.number)")
            } else {
                rackTitle(rack)
            }
            if expanded {
                Divider()
                HStack(spacing: 8) {
                    Text(pairText("nrec_shot_column", "Shot"))
                        .frame(width: 32, alignment: .leading)
                    if model.rules.singles {
                        Text(pairText("nrec_shooter", "Shooter"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(pairText("nrec_result", "Result"))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    } else {
                        Text(pairText("nrec_shooter", "Shooter"))
                            .frame(width: 46, alignment: .center)
                        Text(pairText("nrec_result", "Result"))
                            .frame(maxWidth: .infinity, alignment: .center)
                        Text(pairText("nrec_next", "Next"))
                            .frame(width: 46, alignment: .center)
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .padding(.vertical, Theme.sm)
                ForEach(rack.shots.indices, id: \.self) { index in
                    Divider()
                    PairHistoryRow(
                        rules: model.rules,
                        shot: rack.shots[index],
                        live: false,
                        nextSeat: model.rules.singles ? nil : PairHistoryRow.inferredNextSeat(in: rack.shots, at: index)
                    )
                }
            }
        }
        .padding(.horizontal, Theme.Inset.field)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func rackTitle(_ rack: PoolDoublesRackSummary) -> some View {
        HStack(spacing: 8) {
            Text(pairTextFormat("pair_h_frame", "Rack %1$d", rack.number))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            if let winner = rack.winnerSide {
                HStack(spacing: 6) {
                    Text(pairTextFormat("rotation_wins", "%1$@ wins", model.teamName(winner)))
                        .foregroundStyle(PairDoublesPalette.team(winner))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let clearance = rack.clearance {
                        let name = PairDoublesDerive.clearanceName(clearance)
                        let tag = PoolDoubles.showsRewardPoints(model.rules)
                            ? pairTextFormat("pair_clearance_tag_mul", "%1$@ %2$@ pts", name, PoolDoubles.pointText(rack.points))
                            : name
                        Text(tag)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(clearance == .breakRun ? PairDoublesPalette.breakText : PairDoublesPalette.clearanceText)
                            .padding(.horizontal, Theme.Inset.chip)
                            .padding(.vertical, Theme.Inset.tight)
                            .background(
                                (clearance == .breakRun ? PairDoublesPalette.breakFill : PairDoublesPalette.green).opacity(0.16),
                                in: Capsule()
                            )
                            .lineLimit(1)
                            .accessibilityIdentifier("pair_rack_clearance_\(rack.number)")
                    } else if PoolDoubles.showsRewardPoints(model.rules) {
                        Text(pairTextFormat("pair_clearance_points", "+%@ pts", PoolDoubles.pointText(rack.points)))
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(pairText("nrec_unfinished", "Unfinished"))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(pairTextFormat("pool_detail_nshots", "%1$d shots", rack.shots.filter { $0.kind != .correct && $0.kind != .remaining && $0.kind != .handicap }.count))
        }
        .font(.system(size: 13))
        .foregroundStyle(Theme.textSecondary)
        .frame(minHeight: 54)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
