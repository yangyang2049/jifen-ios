import SwiftUI

// MARK: - 记录详情：概览

/// 斗牛记录顶部的比分概览：按入座顺序展示 2-4 名球员的最终比分。
struct DouniuRecordOverviewSection: View {
    let model: DouniuRecordModel
    /// 分享卡由 ImageRenderer 导出，横向 ScrollView 在离屏渲染时不显示内容，
    /// 因此分享场景改用不滚动的两列网格并允许配置说明换行。
    var forShare: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if forShare {
                VStack(alignment: .leading, spacing: 4) {
                    headerTitle
                    Text(configSummary)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                HStack(spacing: 8) {
                    headerTitle
                    Spacer()
                    Text(configSummary)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }

            if forShare {
                shareScoreGrid
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(playerSlots.enumerated()), id: \.offset) { _, slot in
                            scoreCard(slot)
                        }
                    }
                }
            }

            if model.degraded {
                Text(NSLocalizedString(
                    "douniu_degraded_note",
                    value: "该记录缺少完整的逐球快照，仅展示保存的最终比分。",
                    comment: "Douniu degraded record note"
                ))
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Theme.spacing)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var headerTitle: some View {
        if model.finished {
            HStack(spacing: 8) {
                Image(systemName: model.endReason == .natural ? "trophy.fill" : "flag.checkered")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.accentForeground)
                Text(resultTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
            }
        } else {
            Text(NSLocalizedString("douniu_status_finished", value: "已结束", comment: "Douniu record finished status"))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
        }
    }

    private var shareScoreGrid: some View {
        let slots = playerSlots
        let rows: [[PlayerSlot]] = stride(from: 0, to: slots.count, by: 2).map { start in
            Array(slots[start..<min(start + 2, slots.count)])
        }
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: 10) {
                    ForEach(row, id: \.id) { slot in
                        scoreCard(slot, expands: true)
                    }
                    if row.count == 1 {
                        Color.clear.frame(maxWidth: .infinity, minHeight: 1)
                    }
                }
            }
        }
    }

    private struct PlayerSlot: Identifiable {
        let id: Int
        let name: String
        let score: Int
        let role: DouniuRole
        let isWinner: Bool
    }

    private var playerSlots: [PlayerSlot] {
        let count = max(model.names.count, model.scores.count)
        return (0..<count).map { index in
            let id = index + 1
            let statePlayer = model.players.first { $0.id == id }
            let role: DouniuRole = if let statePlayer {
                statePlayer.role
            } else if model.config.mode == .wheel, let state = model.state {
                state.attackerId == id ? .attack : (state.defenderId == id ? .defense : .bench)
            } else {
                id == 1 ? .attack : .defense
            }
            return PlayerSlot(
                id: id,
                name: model.names.indices.contains(index) && !model.names[index].isEmpty
                    ? model.names[index]
                    : "#\(id)",
                score: model.scores.indices.contains(index) ? model.scores[index] : 0,
                role: role,
                isWinner: model.endReason == .natural && model.winnerId == id
            )
        }
    }

    private func scoreCard(_ slot: PlayerSlot, expands: Bool = false) -> some View {
        let color = Color(hex: DouniuRules.colorHex(for: slot.id))
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(slot.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                if slot.isWinner {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.yellow)
                }
                Spacer(minLength: 12)
            }
            Text("\(slot.score)")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            if model.config.mode == .wheel, model.endReason == .none, let state = model.state, !state.finished {
                Text(roleLabel(slot.role))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.82))
            }
        }
        .padding(Theme.spacing)
        .frame(minWidth: 112, maxWidth: expands ? .infinity : 180, alignment: .leading)
        .background(color.opacity(0.92))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("douniu_record_player_\(slot.id)")
    }

    private var resultTitle: String {
        if model.endReason == .natural, model.winnerId > 0 {
            let name = name(for: model.winnerId)
            return String(
                format: NSLocalizedString("douniu_result_win", value: "%@ 获胜", comment: "Douniu winner"),
                name as NSString
            )
        }
        return NSLocalizedString("douniu_result_early", value: "提前结束", comment: "Douniu ended early")
    }

    private var configSummary: String {
        let scoringKey = model.config.scoringSystem == .oneTwo ? "douniu_rule_scoring_1_2" : "douniu_rule_scoring_2_3"
        let scoringFallback = model.config.scoringSystem == .oneTwo ? "1/2 分制" : "2/3 分制"
        let scoring = NSLocalizedString(scoringKey, value: scoringFallback, comment: "Douniu scoring label")
        let target = String(
            format: NSLocalizedString("douniu_target_capsule", value: "先到 %d 分", comment: "Douniu target capsule"),
            model.config.target
        )
        if forShare {
            let suffix = model.config.mode == .wheel
                ? " · " + NSLocalizedString("douniu_rule_wheel_suffix", value: "进球留场", comment: "Douniu wheel rule suffix") : ""
            return "\(target) · \(scoring)\(suffix)"
        }
        if model.config.mode == .wheel {
            let base = String(
                format: NSLocalizedString("douniu_record_title_wheel", value: "斗牛 · %d 人车轮战", comment: "Douniu wheel record title"),
                model.config.playerCount
            )
            return "\(base) · \(target) · \(scoring) · \(NSLocalizedString("douniu_rule_wheel_suffix", value: "进球留场", comment: "Douniu wheel rule suffix"))"
        }
        return "\(NSLocalizedString("douniu_record_title_duel", value: "斗牛 · 1V1", comment: "Douniu duel record title")) · \(target) · \(scoring)"
    }

    private func name(for playerId: Int) -> String {
        if model.names.indices.contains(playerId - 1), !model.names[playerId - 1].isEmpty {
            return model.names[playerId - 1]
        }
        if let player = model.players.first(where: { $0.id == playerId }) {
            return player.name
        }
        return "#\(playerId)"
    }

    private func roleLabel(_ role: DouniuRole) -> String {
        switch role {
        case .attack:
            return NSLocalizedString("douniu_role_attack", value: "进攻", comment: "Douniu attack role")
        case .defense:
            return NSLocalizedString("douniu_role_defense", value: "防守", comment: "Douniu defense role")
        case .bench:
            return NSLocalizedString("douniu_role_bench", value: "轮休", comment: "Douniu bench role")
        }
    }
}

// MARK: - 记录详情：复盘 / 计分过程

struct DouniuRecordDetailSection: View {
    let model: DouniuRecordModel
    let recap: Bool

    var body: some View {
        if recap {
            recapCard
        } else {
            timelineCard
        }
    }

    private var recapCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(NSLocalizedString("douniu_stat_title", value: "个人战绩", comment: "Douniu player stats title"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                if !model.degraded {
                    Text(totalSummary)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            if model.players.isEmpty {
                Text(NSLocalizedString("douniu_timeline_empty", value: "暂无计分记录", comment: "Douniu empty timeline"))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, Theme.md)
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(rankedPlayers.enumerated()), id: \.offset) { index, player in
                        statRow(index: index, player: player)
                    }
                }
            }
        }
        .padding(Theme.spacing)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douniu_record_recap")
    }

    private func statRow(index: Int, player: DouniuPlayerView) -> some View {
        let color = Color(hex: DouniuRules.colorHex(for: player.id))
        let values = DouniuRules.scoringValues(model.config.scoringSystem)
        let makeText = NSLocalizedString("douniu_stat_makes", value: "进球", comment: "Douniu makes")
        let missText = NSLocalizedString("douniu_stat_misses", value: "未进", comment: "Douniu misses")
        let stopText = NSLocalizedString("douniu_stat_stops", value: "防守", comment: "Douniu stops")
        let points = player.pointsByValue.enumerated().compactMap { valueIndex, count -> String? in
            guard count > 0 else { return nil }
            let pointsValue = values.indices.contains(valueIndex) ? values[valueIndex] : valueIndex + 1
            let valueLabel = String(
                format: NSLocalizedString("douniu_stat_value", value: "%d 分", comment: "Douniu shot value"),
                pointsValue
            )
            return "\(valueLabel) ×\(count)"
        }.joined(separator: " · ")
        return HStack(alignment: .center, spacing: 10) {
            Text("\(player.rank)")
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(player.rank == 1 ? Theme.accentForeground : Theme.textSecondary)
                .frame(width: 22)
            Circle()
                .fill(color)
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(player.name)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if player.isWinner {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.accentForeground)
                    }
                }
                Text("\(makeText) \(player.makes) · \(missText) \(player.misses) · \(stopText) \(player.stops)")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if !points.isEmpty {
                    Text(points)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            Spacer(minLength: 8)
            Text("\(player.score)")
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
        }
        .padding(.horizontal, Theme.Inset.control)
        .padding(.vertical, Theme.Inset.row)
        .background(Theme.controlBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("douniu_record_stat_\(player.id)")
    }

    private var rankedPlayers: [DouniuPlayerView] {
        model.players.sorted { left, right in
            if left.rank != right.rank { return left.rank < right.rank }
            return left.id < right.id
        }
    }

    private var timelineCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(NSLocalizedString("douniu_timeline_title", value: "计分过程", comment: "Douniu timeline title"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(totalSummary)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }
            if model.events.isEmpty {
                Text(NSLocalizedString("douniu_timeline_empty", value: "暂无计分记录", comment: "Douniu empty timeline"))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, Theme.md)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(model.events.enumerated()), id: \.offset) { index, event in
                        eventRow(event)
                        if index < model.events.count - 1 {
                            Divider().opacity(0.35)
                        }
                    }
                }
            }
        }
        .padding(Theme.spacing)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douniu_record_timeline")
    }

    private func eventRow(_ event: DouniuEvent) -> some View {
        let color = Color(hex: DouniuRules.colorHex(for: event.actorId))
        let actor = name(for: event.actorId)
        let title: String = if event.kind == .score {
            "\(actor) +\(event.points)"
        } else {
            "\(actor) \(NSLocalizedString("douniu_miss", value: "未进", comment: "Douniu miss"))"
        }
        return HStack(alignment: .top, spacing: 10) {
            Text("#\(event.seq)")
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 30, alignment: .leading)
            Circle()
                .fill(color)
                .frame(width: 9, height: 9)
                .padding(.top, Theme.xs)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(scoreAfter(event))
                        .font(.system(size: 13, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Text(detailText(event, actorName: actor))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, Theme.Inset.row)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("douniu_record_event_\(event.seq)")
    }

    private func detailText(_ event: DouniuEvent, actorName: String) -> String {
        if event.finished, event.endReason == .natural {
            return String(
                format: NSLocalizedString("douniu_change_final", value: "%@ 达到目标分", comment: "Douniu reached target"),
                actorName
            )
        }
        switch event.rotation {
        case .stay:
            return String(
                format: NSLocalizedString("douniu_change_stay", value: "%1$@ 留场 · %2$@ 下场 · %3$@ 防守", comment: "Douniu scorer stays"),
                actorName,
                name(for: event.defenderBefore),
                name(for: event.defenderAfter)
            )
        case .turn:
            return String(
                format: NSLocalizedString("douniu_change_turn", value: "%1$@ 未进 · %2$@ 进攻 · %3$@ 防守", comment: "Douniu missed turn"),
                actorName,
                name(for: event.attackerAfter),
                name(for: event.defenderAfter)
            )
        case .none:
            if model.config.mode == .duel {
                return String(
                    format: NSLocalizedString("douniu_change_next", value: "%1$@ 进攻 · %2$@ 防守", comment: "Douniu next lineup"),
                    name(for: event.attackerAfter),
                    name(for: event.defenderAfter)
                )
            }
            return event.finished && event.endReason == .early
                ? NSLocalizedString("douniu_result_early", value: "提前结束", comment: "Douniu ended early")
                : ""
        }
    }

    private func scoreAfter(_ event: DouniuEvent) -> String {
        let scores = event.scoresAfter
        let names = scores.indices.map { name(for: $0 + 1) }
        return zip(names, scores).map { "\($0) \($1)" }.joined(separator: " · ")
    }

    private func name(for playerId: Int) -> String {
        if model.names.indices.contains(playerId - 1), !model.names[playerId - 1].isEmpty {
            return model.names[playerId - 1]
        }
        if let player = model.players.first(where: { $0.id == playerId }) {
            return player.name
        }
        return "#\(playerId)"
    }

    private var totalSummary: String {
        let makes = model.events.filter { $0.kind == .score }.count
        if model.config.mode == .wheel {
            return String(
                format: NSLocalizedString("douniu_timeline_count_wheel", value: "共 %d 球", comment: "Douniu total balls"),
                model.events.count
            )
        }
        return String(
            format: NSLocalizedString("douniu_timeline_count_duel", value: "共 %d 次得分", comment: "Douniu total makes"),
            makes
        )
    }
}