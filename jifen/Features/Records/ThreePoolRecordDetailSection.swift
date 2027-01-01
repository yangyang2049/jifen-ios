import Foundation
import SwiftUI
import ScoreCore

// MARK: - 记录模型还原

/// 从已存记录还原三人台球（车轮战 / 三人黑八）对局；无法解释的流水返回 nil。
/// 对齐 Harmony `ThreePoolRecordSection.ets` 与 Android `RotationRecord.kt` / `ThreeRecord.kt`。
struct ThreePoolRecordModel {
    let mode: ThreePoolMode
    let names: [String]
    let rotation: RotationMatch?
    let three: ThreeEightMatch?

    static func recognize(_ record: ScoreboardRecord) -> Bool {
        record.gameType == .eightBall && ThreePoolRecordDecoder.mode(extraData: record.extraData) != nil
    }

    init?(record: ScoreboardRecord) {
        guard record.gameType == .eightBall,
              let mode = ThreePoolRecordDecoder.mode(extraData: record.extraData),
              let actions = ThreePoolRulesCodec.fromExtraData([ThreeAction].self, extra: record.extraData, key: "threePoolActions"),
              !actions.isEmpty else { return nil }
        let names = ThreePoolRecordDecoder.names(extraData: record.extraData)
        guard names.count == 3 else { return nil }
        self.mode = mode
        self.names = names

        let finished = record.status != .draft
        let startMs = Int64(record.startTime.timeIntervalSince1970 * 1_000)
        let endMs = Int64((record.endTime ?? record.startTime).timeIntervalSince1970 * 1_000)

        if mode == .rotation {
            let awaiting = (record.extraData?["rotationAwaitingNextRack"]?.value as? Bool) ?? false
            guard let match = ThreePoolRotation.restore(
                id: record.id,
                start: startMs,
                names: names,
                endTime: endMs,
                finished: finished,
                rules: ThreePoolRecordDecoder.rotationRules(extraData: record.extraData),
                awaitingNextRack: awaiting,
                actions: actions
            ), !match.racks.isEmpty else { return nil }
            rotation = match
            three = nil
        } else {
            let number = record.extraData?["threeRack"]?.value as? Int
            let breaker = record.extraData?["threeBreaker"]?.value as? Int
            let chosenNext = record.extraData?["threeNextBreaker"]?.value as? Int
            let draws = ThreePoolRulesCodec.fromExtraData([[Int]].self, extra: record.extraData, key: "threeDraws")
            let delay = record.extraData?["threeDrawDelayMs"]?.value as? Int64
            guard let match = ThreeEightMatch.restore(
                id: record.id,
                start: startMs,
                names: names,
                endTime: endMs,
                finished: finished,
                rules: ThreePoolRecordDecoder.threeEightRules(extraData: record.extraData),
                shots: actions,
                number: number,
                breaker: breaker,
                chosenNext: chosenNext,
                draws: draws,
                drawDelayMs: delay
            ), let racks = try? match.racks(), !racks.isEmpty else { return nil }
            rotation = nil
            three = match
        }
    }

    var threeRacks: [ThreeRack] { (try? three?.racks()) ?? [] }
}

// MARK: - 流水标签与分值

enum ThreePoolRecordShotLabel {
    static let bands = ["1–5", "6–10", "11–15"]

    /// 清台奖励：黑八和清台奖励是同一杆，从总增量扣除黑八基础分还原奖励。
    static func clearanceBonus(shot: ThreeAction) -> Int {
        let base: Int
        switch shot.threeShot {
        case .priorityEight: base = 2
        case .rotationEight: base = 1
        default: base = 0
        }
        let extra = (shot.scoreChange ?? 0) - base
        return base > 0 && extra > 0 && extra <= ThreeEightRules.maxClearancePoints ? extra : 0
    }

    static func isFirstRunOut(shot: ThreeAction) -> Bool {
        shot.threeClearanceKind == "first" ||
            (shot.threeClearanceKind == nil && clearanceBonus(shot: shot) == 5)
    }

    static func seatName(_ names: [String], seat: Int) -> String {
        guard seat >= 0, seat < names.count else { return "" }
        return names[seat]
    }

    static func shooter(shot: ThreeAction) -> Int {
        ThreeSeats.seat(fromTeamType: shot.team) ?? -1
    }

    /// 首行结果描述；第二行为奖励/名次说明（若有）。
    static func label(shot: ThreeAction, atBlack: Bool) -> String {
        let black = atBlack ? "\(Self.localized("trio_black", value: "黑八")) " : ""

        if shot.threeShot == .foul, let freeSuit = shot.threeFreeSuit, freeSuit == 0 || freeSuit == 1 {
            let next = Self.localized(freeSuit == 0 ? "trio_solid" : "trio_stripe",
                                      value: freeSuit == 0 ? "全色" : "花色")
            let change = shot.scoreChange ?? 0
            let penalty = Self.localized("trio_foul", value: "犯规") + (change < 0 ? " \(change)" : "")
            return black + penalty + "\n" +
                Self.localized("trio_free_ball", value: "自由球") + " → " + next
        }

        let label: String
        switch shot.threeShot {
        case .solids: label = Self.localized("trio_solid", value: "全色")
        case .stripes: label = Self.localized("trio_stripe", value: "花色")
        case .transfer: label = Self.localized("trio_transfer", value: "更正击球人")
        case .priorityEight: label = Self.localized("trio_early", value: "优先进黑八 +2")
        case .rotationEight: label = Self.localized("trio_late", value: "轮换进黑八 +1")
        case .foul: label = Self.localized("trio_foul", value: "犯规")
        case .miss: label = Self.localized(atBlack ? "trio_switch" : "trio_miss",
                                           value: atBlack ? "未进换手" : "未进球")
        case .pot: label = Self.localized("trio_balls", value: "进球")
        case nil: label = Self.localized("trio_balls", value: "进球")
        }

        let group: String
        if let batch = shot.threeBalls, !batch.isEmpty {
            group = batch.map(String.init).joined(separator: "→") + "\n"
        } else if let ball = shot.threeBall {
            group = String(
                format: Self.localized("trio_numbered_ball", value: "%1$d 号球"), ball
            ) + " "
        } else if let band = shot.threeGroup, band >= 0, band < bands.count {
            group = bands[band] + " "
        } else {
            group = ""
        }

        if shot.threeShot == .priorityEight || shot.threeShot == .rotationEight {
            let bonus = clearanceBonus(shot: shot)
            if bonus == 0 { return label }
            let bonusKey = isFirstRunOut(shot: shot) ? "trio_run_out" : "trio_take_over"
            let bonusValue = isFirstRunOut(shot: shot) ? "一杆清台 +%1$d" : "接续清 +%1$d"
            return label + "\n" + String(format: Self.localized(bonusKey, value: bonusValue), bonus)
        }

        let suit: String
        if !atBlack, let suitKind = shot.threeSuit, suitKind == 0 || suitKind == 1 {
            suit = Self.localized(suitKind == 0 ? "trio_solid" : "trio_stripe",
                                  value: suitKind == 0 ? "全色" : "花色") + " "
        } else {
            suit = ""
        }

        let deltaValue = shot.scoreChange ?? 0
        let delta = deltaValue != 0 ? " \(deltaValue > 0 ? "+" : "")\(deltaValue)" : ""
        return group + black + suit + label + delta
    }

    private static func localized(_ key: String, value: String) -> String {
        NSLocalizedString(key, value: value, comment: "")
    }
}

// MARK: - 配色

enum ThreePoolRecordStyle {
    static let seatDotColors: [Color] = [
        Color(hex: "FB605D"),
        Color(hex: "429AFF"),
        Color(hex: "29BE80")
    ]

    static func seatDot(_ seat: Int) -> Color {
        guard seat >= 0, seat < seatDotColors.count else { return Color.secondary }
        return seatDotColors[seat]
    }
}

// MARK: - 总览段

struct ThreePoolRecordOverviewSection: View {
    let model: ThreePoolRecordModel
    @State private var showAll = false

    private let foldThreshold = 14
    private let foldedCount = 7

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let rotation = model.rotation {
                rotationOverview(rotation)
            } else if let three = model.three {
                threeOverview(three)
            }
        }
    }

    private func verdictText(_ leaders: [Int]) -> String {
        if leaders.isEmpty {
            return NSLocalizedString("trio_pending", value: "尚未决出名次", comment: "No places decided")
        }
        let names = leaders.map { ThreePoolRecordShotLabel.seatName(model.names, seat: $0) }
            .joined(separator: NSLocalizedString("trio_name_sep", value: "、", comment: "Name separator"))
        let key = leaders.count > 1 ? "rotation_leaders" : "rotation_wins"
        let fallback = leaders.count > 1 ? "%1$s 并列第一" : "%1$s 获胜"
        // 本地化目录使用 %1$s 占位符，需经 threePoolLocalizedFormat 转成 %@ 再格式化。
        return threePoolLocalizedFormat(key, fallback, arguments: [names])
    }

    private func rotationDescription(_ match: RotationMatch) -> String {
        let stay = match.rules.winnerStays
            ? NSLocalizedString("rotation_win_stays", value: "赢家留台", comment: "Winner stays")
            : NSLocalizedString("rotation_loss_stays", value: "输家留台", comment: "Loser stays")
        let breakRule = match.rules.entrantBreaks
            ? NSLocalizedString("rotation_new_breaks", value: "新上场者开球", comment: "New player breaks")
            : NSLocalizedString("rotation_stay_breaks", value: "留台者开球", comment: "Stayer breaks")
        return String(format: NSLocalizedString("rotation_count", value: "共 %1$d 局", comment: "Rack count"),
                      match.racks.count) + " · \(stay) · \(breakRule)"
    }

    private func threeDescription(_ match: ThreeEightMatch) -> String {
        let rules = match.rules
        let label: String
        if !rules.five {
            label = NSLocalizedString("trio_suits", value: "花色计分", comment: "Suits")
        } else if !rules.isRanked {
            label = NSLocalizedString("trio_only", value: "只决第一", comment: "First only")
        } else {
            label = rules.firstPoints == 3
                ? NSLocalizedString("trio_three", value: "3 / 1 / 0", comment: "3/1/0 points")
                : NSLocalizedString("trio_two", value: "2 / 1 / 0", comment: "2/1/0 points")
        }
        var prefix = ""
        if rules.five {
            prefix = NSLocalizedString("trio_five", value: "分组五球", comment: "Five balls") + " · "
        }
        var randomPart = ""
        if rules.randomGroups {
            randomPart = NSLocalizedString("pool_detail_random", value: "随机分组", comment: "Random draw") + " · "
        }
        let breakRule = rules.winnerBreaks
            ? NSLocalizedString("trio_winner", value: "胜者开球", comment: "Winner breaks")
            : NSLocalizedString("trio_cycle", value: "轮流开球", comment: "Break in order")
        let rackCount = String(format: NSLocalizedString("rotation_count", value: "共 %1$d 局", comment: "Rack count"),
                               model.threeRacks.count)
        return prefix + randomPart + rackCount + " · \(label) · \(breakRule)"
    }

    private func rotationOverview(_ match: RotationMatch) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if match.end != nil, !match.racks.isEmpty {
                Text(verdictText(match.leaders))
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.accentForeground)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
            Text(rotationDescription(match))
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)

            let shown = visibleRacks(match.racks.count)
            if !shown.isEmpty {
                rackTable {
                    HStack(spacing: 0) {
                        overviewHeader(NSLocalizedString("rotation_rack_no", value: "局次", comment: "Rack header"))
                        ForEach(model.names.indices, id: \.self) { seat in
                            overviewHeader(model.names[seat])
                        }
                    }
                    ForEach(shown, id: \.self) { index in
                        let rack = match.racks[index]
                        HStack(spacing: 0) {
                            overviewCell(String(rack.number), color: Theme.textSecondary)
                            ForEach(0..<3, id: \.self) { seat in
                                if seat == rack.winner {
                                    overviewCell("✓", color: Theme.accentForeground, bold: true)
                                } else {
                                    let text = seat == rack.loser
                                        ? NSLocalizedString("rotation_lost", value: "负", comment: "Lost")
                                        : NSLocalizedString("rotation_rest_short", value: "休", comment: "Rest short")
                                    overviewCell(text, color: seat == rack.loser ? Theme.textPrimary : Theme.textSecondary)
                                }
                            }
                        }
                    }
                }
            }
            foldButton(match.racks.count)
        }
    }

    private func threeOverview(_ match: ThreeEightMatch) -> some View {
        let racks = model.threeRacks
        return VStack(alignment: .leading, spacing: 8) {
            if match.end != nil {
                Text(verdictText((try? match.leaders()) ?? []))
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.accentForeground)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
            Text(threeDescription(match))
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)

            let shown = visibleRacks(racks.count)
            if !shown.isEmpty {
                rackTable {
                    HStack(spacing: 0) {
                        overviewHeader(NSLocalizedString("rotation_rack_no", value: "局次", comment: "Rack header"))
                        ForEach(model.names.indices, id: \.self) { seat in
                            overviewHeader(model.names[seat])
                        }
                    }
                    ForEach(shown, id: \.self) { index in
                        let rack = racks[index]
                        HStack(spacing: 0) {
                            overviewCell(String(rack.number), color: Theme.textSecondary)
                            ForEach(0..<3, id: \.self) { seat in
                                let score = threeRackScore(rack, seat: seat)
                                let isWinner = rack.winners.contains(seat)
                                overviewCell(score, color: isWinner ? Theme.accentForeground : Theme.textPrimary,
                                             bold: isWinner)
                            }
                        }
                    }
                }
            }
            foldButton(racks.count)
        }
    }

    private func threeRackScore(_ rack: ThreeRack, seat: Int) -> String {
        if rack.rules.five, !rack.places.contains(seat), !rack.done {
            return "—"
        }
        return String(rack.points[seat])
    }

    private func visibleRacks(_ total: Int) -> [Int] {
        showAll || total <= foldThreshold ? Array(0..<total) : Array(0..<foldedCount)
    }

    @ViewBuilder
    private func rackTable<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 6) {
            content()
        }
        .padding(Theme.sm)
        .background(Theme.controlBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func overviewHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .frame(height: 24)
    }

    private func overviewCell(_ text: String, color: Color, bold: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 12, weight: bold ? .semibold : .regular))
            .foregroundStyle(color)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .frame(height: 24)
    }

    @ViewBuilder
    private func foldButton(_ total: Int) -> some View {
        if total > foldThreshold {
            Button {
                showAll.toggle()
            } label: {
                Text(NSLocalizedString(showAll ? "rotation_less" : "rotation_more",
                                       value: showAll ? "收起" : "展开全部",
                                       comment: "Fold/expand racks"))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.accentForeground)
                    .padding(.top, Theme.sm)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - 复盘段（个人战绩 + 两两交手）

struct ThreePoolRecordRecapSection: View {
    let model: ThreePoolRecordModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(NSLocalizedString("rotation_personal", value: "个人战绩", comment: "Player stats title"))
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)

            if let rotation = model.rotation {
                RotationTotalsTable(model: model, match: rotation)
            } else if let three = model.three {
                ThreeTotalsTable(model: model, match: three)
            }

            if let rotation = model.rotation {
                pairingsCard(rotation)
            }
        }
        .padding(Theme.spacing)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func pairScore(_ match: RotationMatch, left: Int, right: Int) -> String {
        var a = 0
        var b = 0
        for rack in match.racks {
            if rack.winner == left && rack.loser == right { a += 1 }
            if rack.winner == right && rack.loser == left { b += 1 }
        }
        return "\(a) – \(b)"
    }

    private func pairingsCard(_ match: RotationMatch) -> some View {
        VStack(spacing: 0) {
            Text(NSLocalizedString("rotation_h2h", value: "两两交手", comment: "Head to head title"))
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                .padding(.bottom, Theme.sm)

            ForEach([[0, 1], [0, 2], [1, 2]], id: \.self) { pair in
                HStack(spacing: 8) {
                    Text(model.names[pair[0]])
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                    Text(pairScore(match, left: pair[0], right: pair[1]))
                        .font(.system(size: 16, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                        .frame(minWidth: 68)
                    Text(model.names[pair[1]])
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
                .frame(height: 38)
                if pair != [1, 2] {
                    Divider()
                }
            }
        }
        .padding(Theme.spacing)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

/// 车轮战个人战绩表。
private struct RotationTotalsTable: View {
    let model: ThreePoolRecordModel
    let match: RotationMatch

    private let headers = [
        NSLocalizedString("rotation_player", value: "球员", comment: "Player header"),
        NSLocalizedString("rotation_played", value: "出场", comment: "Played header"),
        NSLocalizedString("rotation_won", value: "胜", comment: "Won header"),
        NSLocalizedString("rotation_lost", value: "负", comment: "Lost header"),
        NSLocalizedString("rotation_rate", value: "胜率", comment: "Win rate header"),
        NSLocalizedString("rotation_best", value: "最高连胜", comment: "Best run header")
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(headers.indices, id: \.self) { index in
                    Text(headers[index])
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 30)

            ForEach(model.names.indices, id: \.self) { seat in
                let stats = match.stats[seat]
                HStack(spacing: 0) {
                    playerCell(seat)
                    cell(String(stats.wins + stats.losses))
                    cell(String(stats.wins), accent: true, bold: true)
                    cell(String(stats.losses))
                    cell(rate(stats))
                    cell(String(stats.best))
                }
                .frame(height: 46)
                if seat < 2 { Divider() }
            }
        }
    }

    private func rate(_ stats: RotationStats) -> String {
        let played = stats.wins + stats.losses
        guard played > 0 else { return "—" }
        return "\(Int(round(100.0 * Double(stats.wins) / Double(played))))%"
    }

    private func playerCell(_ seat: Int) -> some View {
        HStack(spacing: 6) {
            Circle()
                .frame(width: 9, height: 9)
                .foregroundStyle(ThreePoolRecordStyle.seatDot(seat))
            Text(model.names[seat])
                .font(.system(size: 16))
                .fontWeight(.medium)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cell(_ text: String, accent: Bool = false, bold: Bool = false) -> some View {
        Text(text)
            .font(.system(size: accent ? 20 : 16, weight: bold ? .semibold : .regular))
            .foregroundStyle(accent ? Theme.accentForeground : Theme.textPrimary)
            .monospacedDigit()
            .frame(maxWidth: .infinity)
    }
}

/// 三人黑八个人战绩表（列随规则变化；竖屏名次模式拆分为名次统计 + 技术统计，避免多列挤压）。
private struct ThreeTotalsTable: View {
    enum GroupKind {
        case combined
        case places
        case shots
    }

    let model: ThreePoolRecordModel
    let match: ThreeEightMatch

    private var racks: [ThreeRack] { model.threeRacks }

    private var showFouls: Bool {
        match.rules.five || match.shots.contains { $0.threeShot == .foul }
    }

    private func labels(for group: GroupKind) -> [String] {
        var list: [String] = [
            NSLocalizedString("rotation_player", value: "球员", comment: "Player header")
        ]
        if group != .places {
            list.append(NSLocalizedString("trio_balls", value: "进球", comment: "Pots header"))
            if !match.rules.five {
                list.append(NSLocalizedString("trio_miss", value: "未进球", comment: "Miss header"))
            }
            if showFouls {
                list.append(NSLocalizedString("trio_foul", value: "犯规", comment: "Foul header"))
            }
            if !match.rules.five {
                list.append(NSLocalizedString("trio_black", value: "黑八", comment: "8-ball header"))
                list.append(NSLocalizedString("trio_bonus", value: "奖励", comment: "Bonus header"))
            }
        }
        if group != .shots {
            if match.rules.isRanked {
                list.append(NSLocalizedString("trio_first_label", value: "第一", comment: "1st header"))
                list.append(NSLocalizedString("trio_second_label", value: "第二", comment: "2nd header"))
                list.append(NSLocalizedString("trio_third_label", value: "第三", comment: "3rd header"))
            }
            let lastKey = match.rules.five && !match.rules.isRanked ? "trio_won" : "trio_total"
            let lastValue = match.rules.five && !match.rules.isRanked ? "胜局" : "总分"
            list.append(NSLocalizedString(lastKey, value: lastValue, comment: "Totals header"))
        }
        return list
    }

    private func rowValues(_ seat: Int, group: GroupKind) -> [String] {
        let rules = match.rules
        let plays = match.shots.filter { ThreeSeats.seat(fromTeamType: $0.team) == seat }
        var values: [String] = [model.names[seat]]

        if group != .places {
            if rules.five {
                let balls = racks.reduce(0) { $0 + $1.scores[seat] }
                values.append(String(balls))
            } else {
                values.append(String(plays.filter { $0.threeShot == .pot }.count))
                values.append(String(plays.filter { $0.threeShot == .miss }.count))
            }
            if showFouls {
                values.append(String(plays.filter { $0.threeShot == .foul }.count))
            }
            if !rules.five {
                var black = 0
                var bonus = 0
                for shot in plays {
                    guard shot.threeShot == .priorityEight || shot.threeShot == .rotationEight else { continue }
                    let extra = ThreePoolRecordShotLabel.clearanceBonus(shot: shot)
                    black += (shot.scoreChange ?? 0) - extra
                    bonus += extra
                }
                values.append(String(black))
                values.append(String(bonus))
            }
        }
        if group != .shots {
            if rules.isRanked {
                for rank in 0..<3 {
                    values.append(String(racks.filter { $0.places[safe: rank] == seat }.count))
                }
            }
            let totals = (try? match.totals()) ?? [0, 0, 0]
            values.append(String(totals[seat]))
        }
        return values
    }

    private var order: [Int] {
        let totals = (try? match.totals()) ?? [0, 0, 0]
        return ThreeSeats.all.sorted { totals[$0] > totals[$1] }
    }

    var body: some View {
        if match.rules.isRanked {
            VStack(alignment: .leading, spacing: 8) {
                groupTitle(NSLocalizedString("record_pool_places", value: "名次统计", comment: "Placements section title"))
                statsTable(group: .places)
                Divider()
                groupTitle(NSLocalizedString("record_pool_technique", value: "技术统计", comment: "Shot stats section title"))
                statsTable(group: .shots)
            }
        } else {
            statsTable(group: .combined)
        }
    }

    private func groupTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(Theme.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, Theme.xs)
    }

    private func statsTable(group: GroupKind) -> some View {
        let columnLabels = labels(for: group)
        return VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(columnLabels.indices, id: \.self) { index in
                    Text(columnLabels[index])
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .frame(
                            minWidth: index == 0 ? 84 : nil,
                            maxWidth: .infinity,
                            alignment: index == 0 ? .leading : .center
                        )
                }
            }
            .frame(height: 30)

            ForEach(order, id: \.self) { seat in
                let values = rowValues(seat, group: group)
                HStack(spacing: 4) {
                    ForEach(values.indices, id: \.self) { index in
                        let highlightTotal = group != .shots && index == values.count - 1
                        HStack(spacing: 5) {
                            if index == 0 {
                                Circle()
                                    .frame(width: 7, height: 7)
                                    .foregroundStyle(ThreePoolRecordStyle.seatDot(seat))
                            }
                            Text(values[index])
                                .font(.system(size: 14, weight: highlightTotal ? .semibold : .regular))
                                .foregroundStyle(highlightTotal ? Theme.accentForeground : Theme.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(
                            minWidth: index == 0 ? 84 : nil,
                            maxWidth: .infinity,
                            alignment: index == 0 ? .leading : .center
                        )
                    }
                }
                .frame(minHeight: 39)
                if seat != order.last { Divider() }
            }
        }
    }
}

// MARK: - 逐局流水段

struct ThreePoolRecordTimelineSection: View {
    let model: ThreePoolRecordModel
    @State private var expandedRack: Int = -1

    var body: some View {
        VStack(spacing: 12) {
            if let rotation = model.rotation {
                rotationTimeline(rotation)
            } else if let three = model.three {
                threeTimeline(three)
            }
        }
    }

    // MARK: 车轮战流水

    private func rotationTimeline(_ match: RotationMatch) -> some View {
        VStack(spacing: 12) {
            ForEach(match.racks, id: \.number) { rack in
                VStack(spacing: 12) {
                    HStack(spacing: 6) {
                        Text(String(format: NSLocalizedString("rotation_rack", value: "第 %1$d 局", comment: "Rack label"),
                                    rack.number))
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textSecondary)
                        let previous = rack.number - 2
                        if match.racks.indices.contains(previous), match.racks[previous].rematch {
                            Text(NSLocalizedString("rotation_rematch_tag", value: "续战", comment: ""))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 5)
                                .background(ThreePoolPalette.rematchFill, in: Capsule())
                        }
                        Text(timeText(rack.at))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text(NSLocalizedString("rotation_score", value: "累计胜局", comment: "Wins label"))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                        Text(rack.scores.map(String.init).joined(separator: " : "))
                            .font(.system(size: 14, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textPrimary)
                    }

                    HStack {
                        rotationPlayer(match.names[rack.winner], seat: rack.winner)
                        Text(NSLocalizedString("rotation_won", value: "胜", comment: "Won badge"))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Theme.accentForeground)
                            .padding(.horizontal, Theme.padding)
                            .padding(.vertical, Theme.xs)
                            .background(Theme.accentForeground.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        rotationPlayer(match.names[rack.loser], seat: rack.loser)
                    }

                    Divider()

                    HStack(spacing: 6) {
                        Text(NSLocalizedString("rotation_break", value: "开球", comment: "Break label"))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                        rotationPlayer(match.names[rack.lineup.breaker], seat: rack.lineup.breaker)
                        Text(NSLocalizedString("rotation_bench", value: "轮休", comment: "Bench label"))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                        rotationPlayer(match.names[rack.lineup.bench], seat: rack.lineup.bench)
                    }
                }
                .padding(13)
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private func rotationPlayer(_ name: String, seat: Int) -> some View {
        HStack(spacing: 5) {
            Circle()
                .frame(width: 7, height: 7)
                .foregroundStyle(ThreePoolRecordStyle.seatDot(seat))
            Text(name)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 三人黑八流水

    private func threeTimeline(_ match: ThreeEightMatch) -> some View {
        VStack(spacing: 10) {
            ForEach(model.threeRacks, id: \.number) { rack in
                VStack(spacing: 10) {
                    Button {
                        expandedRack = expandedRack == rack.number ? -1 : rack.number
                    } label: {
                        HStack(spacing: 6) {
                            Text(String(format: NSLocalizedString("rotation_rack", value: "第 %1$d 局", comment: "Rack label"),
                                        rack.number))
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.textSecondary)
                            Text(rack.winners.isEmpty
                                 ? NSLocalizedString("trio_incomplete", value: "未完成", comment: "Unfinished rack")
                                 : verdictText(match.names, winners: rack.winners))
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if rack.rules.five {
                                Text(NSLocalizedString("pool_detail_rack_points", value: "本局积分", comment: "Rack points"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            Text([0, 1, 2].map { threeRackScore(rack, seat: $0) }.joined(separator: " : "))
                                .font(.system(size: 15, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(Theme.textPrimary)
                            Image(systemName: "chevron.forward")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.textSecondary)
                                .rotationEffect(.degrees(expandedRack == rack.number ? -90 : 90))
                        }
                        .frame(height: 40)
                    }
                    .buttonStyle(.plain)

                    if expandedRack == rack.number {
                        HStack(spacing: 5) {
                            Image(systemName: "circle.fill")
                                .font(.system(size: 17))
                                .foregroundStyle(Theme.accentForeground)
                            Text(NSLocalizedString("rotation_break", value: "开球", comment: "Break label"))
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.textSecondary)
                            Text(match.names[rack.breaker])
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        threeSummary(match, rack: rack)
                        threeLedger(match, rack: rack)
                    }
                    Divider()
                }
                .padding(.vertical, 6)
            }
        }
    }

    private func verdictText(_ names: [String], winners: [Int]) -> String {
        if winners.isEmpty {
            return NSLocalizedString("trio_pending", value: "尚未决出名次", comment: "No places decided")
        }
        let joined = winners.map { ThreePoolRecordShotLabel.seatName(names, seat: $0) }
            .joined(separator: NSLocalizedString("trio_name_sep", value: "、", comment: "Name separator"))
        let key = winners.count > 1 ? "rotation_leaders" : "rotation_wins"
        let fallback = winners.count > 1 ? "%1$s 并列第一" : "%1$s 获胜"
        return threePoolLocalizedFormat(key, fallback, arguments: [joined])
    }

    private func threeRackScore(_ rack: ThreeRack, seat: Int) -> String {
        if rack.rules.five, !rack.places.contains(seat), !rack.done {
            return "—"
        }
        return String(rack.points[seat])
    }

    /// 单局三人席位汇总：分组号段 / 进球数 / 名次。
    private func threeSummary(_ match: ThreeEightMatch, rack: ThreeRack) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { seat in
                if seat > 0 {
                    Rectangle()
                        .frame(width: 1, height: rack.rules.five ? 91 : 46)
                        .foregroundStyle(Theme.divider)
                }
                VStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Circle()
                            .frame(width: 7, height: 7)
                            .foregroundStyle(ThreePoolRecordStyle.seatDot(seat))
                        Text(match.names[seat])
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                    }
                    if rack.rules.five {
                        if rack.balls.count > 0 {
                            HStack(spacing: 7) {
                                ForEach(rack.seatBalls(seat), id: \.self) { ball in
                                    VStack(spacing: 7) {
                                        Text(String(abs(ball)))
                                            .font(.system(size: 11))
                                            .foregroundStyle(Theme.textSecondary)
                                            .lineLimit(1)
                                        Circle()
                                            .frame(width: 9, height: 9)
                                            .foregroundStyle(ball < 0
                                                             ? ThreePoolRecordStyle.seatDot(seat)
                                                             : Theme.divider)
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                            }
                            .frame(maxWidth: .infinity)
                        } else {
                            Text(ballList(rack, seat: seat))
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                            HStack(spacing: 5) {
                                ForEach(0..<5, id: \.self) { index in
                                    Circle()
                                        .frame(width: 9, height: 9)
                                        .foregroundStyle(index < rack.scores[seat]
                                                         ? ThreePoolRecordStyle.seatDot(seat)
                                                         : Theme.divider)
                                }
                            }
                        }
                        HStack(spacing: 4) {
                            Text("\(NSLocalizedString("trio_balls", value: "进球", comment: "Pots")) \(rack.scores[seat])")
                                .font(.system(size: 12))
                                .foregroundStyle(rack.places.first == seat
                                                 ? Theme.accentForeground : Theme.textPrimary)
                            if rack.places.contains(seat) {
                                Rectangle()
                                    .frame(width: 1, height: 12)
                                    .foregroundStyle(Theme.divider)
                                Text(placeText(rack, seat: seat))
                                    .font(.system(size: 11))
                                    .fontWeight(.medium)
                                    .foregroundStyle(rack.places.first == seat
                                                     ? Theme.accentForeground : Theme.textSecondary)
                            }
                        }
                    } else {
                        HStack(spacing: 8) {
                            ForEach(0..<2, id: \.self) { suit in
                                let count = rack.suitPots[seat][suit]
                                Text(NSLocalizedString(suit == 0 ? "trio_solid" : "trio_stripe",
                                                       value: suit == 0 ? "全色" : "花色", comment: "Suit label")
                                    + " \(count)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(count > 0 ? Theme.textPrimary : Theme.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 3)
            }
        }
        .padding(.vertical, 15)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func ballList(_ rack: ThreeRack, seat: Int) -> String {
        guard let group = rack.groups[seat] else {
            return NSLocalizedString("trio_waiting", value: "待定组", comment: "Unassigned group")
        }
        return ThreePoolRecordShotLabel.bands[group]
    }

    private func placeText(_ rack: ThreeRack, seat: Int) -> String {
        guard let index = rack.places.firstIndex(of: seat) else { return "" }
        return String(format: NSLocalizedString("trio_place", value: "第 %1$d 名", comment: "Place rank"),
                      index + 1)
    }

    /// 单局逐杆明细。
    private func threeLedger(_ match: ThreeEightMatch, rack: ThreeRack) -> some View {
        let playShots = rack.shots.filter { $0.threeShot?.isPlay == true }
        let blackShots = rack.missedOrFouledBlackShots
        return VStack(spacing: 0) {
            HStack(spacing: 5) {
                Text(NSLocalizedString("pool_detail_ledger", value: "逐杆明细", comment: "Shot details title"))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(String(format: NSLocalizedString("pool_detail_nshots", value: "共 %1$d 杆", comment: "Shot count"),
                            playShots.count))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.top, 6)

            HStack(spacing: 5) {
                ledgerHeader(NSLocalizedString("pool_detail_time", value: "时间", comment: "Time header"), width: 42)
                ledgerHeader(NSLocalizedString("pool_detail_player", value: "选手", comment: "Player header"), flex: 1)
                ledgerHeader(NSLocalizedString("pool_detail_outcome", value: "击球结果", comment: "Outcome header"), flex: 1.6)
                ledgerHeader(rack.rules.five
                             ? NSLocalizedString("pool_detail_balls", value: "进球数", comment: "Balls header")
                             : NSLocalizedString("pool_detail_score", value: "比分", comment: "Score header"),
                             width: 66, align: .trailing)
            }
            .frame(height: 34)

            ForEach(Array(rack.shots.enumerated()), id: \.offset) { index, shot in
                let atBlack = blackShots.contains(shot)
                let label = ThreePoolRecordShotLabel.label(shot: shot, atBlack: atBlack)
                let lines = label.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                let outcome = shot.threeBalls == nil ? (lines.first ?? "") : label
                let award = awardText(rack: rack, shot: shot, lines: lines)
                if index == 0 || rack.shots[index - 1].team != shot.team {
                    Divider()
                }
                VStack(spacing: 2) {
                    HStack(spacing: 5) {
                        Text(timeText(shot.timestamp))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: 42)
                        HStack(spacing: 4) {
                            Circle()
                                .frame(width: 7, height: 7)
                                .foregroundStyle(ThreePoolRecordStyle.seatDot(ThreePoolRecordShotLabel.shooter(shot: shot)))
                            Text(match.names[safe: ThreePoolRecordShotLabel.shooter(shot: shot)] ?? "")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(outcome)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(shot.threeBalls == nil ? 1 : 2)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(shot.rackValues.map(String.init).joined(separator: " : "))
                            .font(.system(size: 13))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                            .frame(width: 66, alignment: .trailing)
                    }
                    if !award.isEmpty {
                        HStack(spacing: 5) {
                            Spacer().frame(width: 42)
                            Spacer().frame(maxWidth: .infinity)
                            Text(award)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.accentForeground)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Spacer().frame(width: 66)
                        }
                    }
                }
                .padding(.vertical, Theme.sm)
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func awardText(rack: ThreeRack, shot: ThreeAction, lines: [String]) -> String {
        let seat = ThreePoolRecordShotLabel.shooter(shot: shot)
        if rack.rules.five, seat >= 0, shot.threeShot == .pot,
           shot.rackValues[seat] == 5, rack.places.contains(seat) {
            let place = (rack.places.firstIndex(of: seat) ?? 0) + 1
            return String(format: NSLocalizedString("pool_detail_place", value: "第 %1$d 名 · +%2$d 分", comment: "Place and points"),
                          place, rack.points[seat])
        }
        return shot.threeBalls == nil && lines.count > 1 ? lines[1] : ""
    }

    private func ledgerHeader(_ text: String, width: CGFloat? = nil, flex: CGFloat? = nil,
                             align: Alignment = .leading) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Theme.textSecondary)
            .frame(width: width, alignment: align)
            .frame(maxWidth: flex.map { _ in .infinity })
    }

    private func timeText(_ milliseconds: Int64) -> String {
        let date = Date(timeIntervalSince1970: Double(milliseconds) / 1_000)
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - 安全下标

private extension Array {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - 容器入口

/// 挂入标准记录详情流程：仅在记录是三人台球时渲染，不影响其他运动。
struct ThreePoolRecordDetailSection: View {
    let record: ScoreboardRecord
    let detailView: String

    var body: some View {
        if let model = ThreePoolRecordModel(record: record) {
            switch detailView {
            case "overview":
                ThreePoolRecordOverviewSection(model: model)
            case "recap":
                ThreePoolRecordRecapSection(model: model)
            default:
                ThreePoolRecordTimelineSection(model: model)
            }
        }
    }
}
