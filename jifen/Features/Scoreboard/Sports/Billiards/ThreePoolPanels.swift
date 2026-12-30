import ScoreCore
import SwiftUI

// MARK: - Shared panel helpers

private func poolString(_ key: String, _ fallback: String) -> String {
    NSLocalizedString(key, value: fallback, comment: "")
}

private func poolFormat(_ key: String, _ fallback: String, _ args: CVarArg...) -> String {
    threePoolLocalizedFormat(key, fallback, arguments: args)
}

private func poolName(_ names: [String], _ seat: Int) -> String {
    names.indices.contains(seat) ? names[seat] : ""
}

private func poolTimestamp(_ ms: Int64) -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm"
    return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(ms) / 1_000))
}

private func threeShotClearance(_ shot: ThreeAction, rules: ThreeEightRules) -> Int {
    switch shot.threeClearanceKind {
    case "first": return rules.runOutPoints
    case "next": return rules.nextRunOutPoints
    default: return 0
    }
}

private func signedValue(_ value: Int) -> String {
    value > 0 ? "+\(value)" : "\(value)"
}

private extension View {
    func threePoolCard(maxWidth: CGFloat = 686) -> some View {
        self
            .padding(Theme.padding)
            .frame(maxWidth: maxWidth)
            .background(ThreePoolPalette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

private struct ThreePoolPanelHeader: View {
    let title: String
    let close: () -> Void
    var trailing: AnyView? = nil

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Color.white)
            if let trailing { trailing }
            Spacer(minLength: 0)
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - RotationTotalsTable

struct ThreePoolScoreRotationTable: View {
    let match: RotationMatch

    private let weights: [CGFloat] = [2.25, 1, 0.75, 0.75, 1.12, 1.48]

    var body: some View {
        let stats = match.stats
        VStack(spacing: 0) {
            ThreePoolWeightedRow(weights: weights) {
                ForEach(Array(headers.enumerated()), id: \.offset) { index, value in
                    cell(value, color: ThreePoolPalette.light, bold: false, size: 13, leading: index == 0, dot: nil)
                }
            }
            .frame(height: 30)

            ForEach(0..<3, id: \.self) { seat in
                let stat = stats.indices.contains(seat) ? stats[seat] : RotationStats()
                let values = rowValues(seat: seat, stat: stat)
                VStack(spacing: 0) {
                    ThreePoolWeightedRow(weights: weights) {
                        ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                            cell(
                                value,
                                color: index == 2 ? ThreePoolPalette.green : Color.white,
                                bold: index == 0 || index == 2,
                                size: index == 2 ? 20 : 16,
                                leading: index == 0,
                                dot: ThreePoolPalette.seatDot(seat)
                            )
                        }
                    }
                    .frame(height: 46)
                    if seat < 2 {
                        Color.white.opacity(0.14).frame(height: 1)
                    }
                }
            }
        }
    }

    private var headers: [String] {
        [
            poolString("rotation_player", "球员"),
            poolString("rotation_played", "出场"),
            poolString("rotation_won", "胜"),
            poolString("rotation_lost", "负"),
            poolString("rotation_rate", "胜率"),
            poolString("rotation_best", "最高连胜")
        ]
    }

    private func rowValues(seat: Int, stat: RotationStats) -> [String] {
        let played = stat.wins + stat.losses
        let rate = played > 0 ? "\(Int((Double(stat.wins) / Double(played) * 100).rounded()))%" : "—"
        return [
            poolName(match.names, seat),
            "\(played)",
            "\(stat.wins)",
            "\(stat.losses)",
            rate,
            "\(stat.best)"
        ]
    }

    private func cell(_ value: String, color: Color, bold: Bool, size: CGFloat, leading: Bool, dot: Color?) -> some View {
        HStack(spacing: 6) {
            if leading, let dot {
                Circle().fill(dot).frame(width: 9, height: 9)
            }
            Text(value)
                .font(.system(size: size, weight: bold ? .bold : .regular))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: leading ? .leading : .center)
    }
}

// MARK: - Rotation result / summary / log

private extension RotationMatch {
    func previewLineup(keep: Bool) -> RotationLineup {
        guard between, var last = racks.last else { return nextLineup() }
        last.rematch = keep
        return last.next(rules: rules)
    }
}

struct RotationBreakerPanel: View {
    let names: [String]
    let rack: RotationRack
    let onCancel: () -> Void
    let onConfirm: (Int) -> Void
    @State private var selected: Int?

    private func role(_ seat: Int) -> String {
        if seat == rack.winner { return poolString("trio_winner", "胜者开球") }
        return seat != rack.lineup.breaker ? poolString("trio_cycle", "轮流开球") : poolString("rotation_break", "开球")
    }

    var body: some View {
        VStack(spacing: 12) {
            Text(poolString("trio_opener", "下一局开球"))
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Color.white)
            HStack(spacing: 10) {
                ForEach([rack.winner, rack.loser], id: \.self) { seat in
                    let picked = selected == seat
                    Button { selected = seat } label: {
                        VStack(spacing: 4) {
                            Text(poolName(names, seat))
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(picked ? ThreePoolPalette.green : Color.white)
                                .lineLimit(1)
                            Text(role(seat))
                                .font(.system(size: 13))
                                .foregroundStyle(picked ? ThreePoolPalette.green : ThreePoolPalette.light)
                                .lineLimit(2)
                        }
                        .padding(.horizontal, Theme.sm)
                        .frame(maxWidth: .infinity, minHeight: 72)
                        .background(picked ? ThreePoolPalette.selectionFill : ThreePoolPalette.inset,
                                    in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16)
                            .strokeBorder(picked ? ThreePoolPalette.green : Color.clear, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("rotation_breaker_\(seat)")
                    .accessibilityAddTraits(picked ? .isSelected : [])
                }
            }
            Text(poolString("rotation_bench", "轮休") + " · " + poolName(names, rack.lineup.bench))
                .font(.system(size: 14)).foregroundStyle(ThreePoolPalette.light).lineLimit(1)
            HStack(spacing: 10) {
                ThreePoolActionButton(label: poolString("cancel", "取消"), buttonID: "rotation_breaker_cancel", action: onCancel)
                ThreePoolActionButton(label: poolString("confirm", "确认"), kind: .primary,
                                      isActive: selected != nil, buttonID: "rotation_breaker_confirm") {
                    if let selected { onConfirm(selected) }
                }
            }
        }
        .padding(Theme.padding)
        .frame(maxWidth: 420)
        .background(ThreePoolPalette.surface, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rotation_breaker_popup")
    }
}

struct RotationResultPanel: View {
    let match: RotationMatch
    @Binding var keep: Bool
    let onRecords: () -> Void
    let onUndo: () -> Void
    let onFinish: () -> Void
    let onAdvance: (Bool) -> Void

    var body: some View {
        if let last = match.racks.last {
            let next = match.previewLineup(keep: keep)
            GeometryReader { proxy in
                let compact = proxy.size.height < 300
                AdaptiveSetupDialogScrollView(maxHeight: proxy.size.height, bottomClearance: 0) {
                    VStack(spacing: compact ? 10 : 14) {
                        header(last)
                        ThreePoolWeightedRow(weights: [1, 0, 1.64]) {
                            winner(last)
                            ThreePoolNextArrows(rack: last.number)
                            preview(last: last, next: next)
                        }
                        HStack(spacing: 10) {
                            ThreePoolActionButton(
                                label: poolString("rotation_finish", "结束整场"),
                                buttonID: "rotation_finish", action: onFinish
                            )
                            ThreePoolActionButton(
                                label: keep ? poolString("rotation_confirm_keep", "确认继续对局")
                                    : poolString("rotation_keep", "继续对局"),
                                kind: keep ? .primary : .normal, buttonID: "rotation_keep"
                            ) { select(keep: true) }
                            ThreePoolActionButton(
                                label: keep ? poolString("rotation_rotate_in", "轮换上场")
                                    : poolString("rotation_confirm_rotate_in", "确认轮换上场"),
                                kind: keep ? .normal : .primary, buttonID: "rotation_continue"
                            ) { select(keep: false) }
                        }
                    }
                    .padding(.horizontal, Theme.padding)
                    .padding(.vertical, compact ? Theme.Inset.control : Theme.Inset.section)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 664)
                .background(ThreePoolPalette.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func select(keep requested: Bool) {
        if requested == keep {
            onAdvance(requested)
        } else {
            keep = requested
            VibrationManager.shared.vibrateSelection()
        }
    }

    private func header(_ last: RotationRack) -> some View {
        HStack(spacing: 8) {
            Text(threePoolRackEndTitle(last.number))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onRecords) {
                HStack(spacing: 6) {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.system(size: 16))
                    Text(poolString("rotation_records", "本场记录"))
                        .font(.system(size: 14))
                }
                .foregroundStyle(ThreePoolPalette.light)
                .frame(minHeight: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("rotation_result_records")
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func winner(_ last: RotationRack) -> some View {
        let stats = match.stats
        let stat = stats.indices.contains(last.winner) ? stats[last.winner] : RotationStats()
        return VStack(spacing: 0) {
            HStack(spacing: 7) {
                Text(poolName(match.names, last.winner))
                    .minimumScaleFactor(0.6)
                    .accessibilityIdentifier("rotation_winner_name")
                Text(poolFormat("rotation_wins", "%1$s 获胜", "").trimmingCharacters(in: .whitespaces))
                    .minimumScaleFactor(0.6)
                    .layoutPriority(1)
                    .accessibilityIdentifier("rotation_winner_wins")
            }
            .lineLimit(1)
            .font(.system(size: 25, weight: .bold))
            .foregroundStyle(ThreePoolPalette.green)
            Text(winnerStatText(stat))
                .font(.system(size: 14))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.top, Theme.Inset.control)
            Button(action: onUndo) {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 15))
                    Text(poolString("rotation_undo", "撤销本局"))
                        .font(.system(size: 13.5, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .foregroundStyle(ThreePoolPalette.green)
                .padding(.horizontal, Theme.sm)
                .frame(minWidth: 70, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("rotation_undo")
            .padding(.top, Theme.Inset.tight)
        }
        .frame(maxWidth: .infinity)
    }

    private func preview(last: RotationRack, next: RotationLineup) -> some View {
        VStack(spacing: 0) {
            Text(poolFormat("rotation_rack", "第 %1$d 局", last.number + 1))
                .font(.system(size: 13))
                .foregroundStyle(ThreePoolPalette.light)
            HStack(alignment: .top, spacing: 6) {
                ForEach(Array(next.active.enumerated()), id: \.offset) { index, seat in
                    if index == 1 {
                        Text("VS")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(ThreePoolPalette.light)
                            .padding(.top, Theme.Inset.mini)
                    }
                    VStack(spacing: 3) {
                        Text(poolName(match.names, seat))
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(Color.white)
                            .minimumScaleFactor(15.0 / 19)
                        Text(roleText(seat: seat, last: last, next: next))
                            .font(.system(size: 13, weight: !keep && seat == next.breaker ? .semibold : .regular))
                            .foregroundStyle(!keep && seat == next.breaker ? Color.white : ThreePoolPalette.light)
                            .minimumScaleFactor(0.65)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, Theme.xs)
            Color.white.opacity(0.14).frame(height: 1).padding(.vertical, Theme.Inset.small)
            HStack(spacing: 12) {
                Text(poolString("rotation_bench", "轮休"))
                    .font(.system(size: 14))
                    .foregroundStyle(ThreePoolPalette.light)
                Text(poolName(match.names, next.bench))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.white)
                    .minimumScaleFactor(15.0 / 17)
            }
            .frame(height: 24)
            // 保留同一行高度，切换阵容时底部按钮不移动。
            Text(keep ? poolFormat("rotation_bench_continue", "已连休 %1$d 局", match.restStreak(next.bench)) : "")
                .font(.system(size: 12))
                .foregroundStyle(Theme.Billiards.bonus)
                .minimumScaleFactor(0.7)
                .frame(height: 16)
        }
        .lineLimit(1)
        .padding(.horizontal, Theme.spacing)
        .padding(.top, Theme.sm)
        .padding(.bottom, Theme.Inset.small)
        .background(ThreePoolPalette.inset, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rotation_next_card")
    }

    private func winnerStatText(_ stat: RotationStats) -> String {
        var text = poolFormat("rotation_stat", "%1$d 胜 %2$d 负", stat.wins, stat.losses)
        if stat.streak > 1 {
            text += " · " + poolFormat("rotation_streak", "%1$d 连胜", stat.streak)
        }
        return text
    }

    private func roleText(seat: Int, last: RotationRack, next: RotationLineup) -> String {
        let isEntrant = !keep && last.lineup.bench == seat
        let role = poolString(isEntrant ? "rotation_enter" : "rotation_stay", isEntrant ? "新上场" : "留台")
        return !keep && seat == next.breaker ? role + " · " + poolString("rotation_break", "开球") : role
    }
}

struct RotationSummaryPanel: View {
    let match: RotationMatch
    let ready: Bool
    let onClose: () -> Void
    let onDetail: () -> Void
    let onAgain: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Text(poolString("rotation_summary", "整场结算"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color.white)
                Text(championText)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(ThreePoolPalette.green)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            ThreePoolScoreRotationTable(match: match)

            ThreePoolWeightedRow(weights: [1, 1, 2], spacing: 10) {
                ThreePoolActionButton(label: poolString("exit", "退出"), buttonID: "rotation_summary_close", action: onClose)
                ThreePoolActionButton(label: poolString("record_detail", "记录详情"), isActive: ready, buttonID: "rotation_details", action: onDetail)
                ThreePoolActionButton(label: poolString("rotation_again", "再来一场"), kind: .primary, isActive: ready, buttonID: "rotation_again", action: onAgain)
            }
        }
        .threePoolCard()
    }

    private var championText: String {
        let leaders = match.leaders
        let names = leaders.map { poolName(match.names, $0) }.joined(separator: poolString("trio_name_sep", ", "))
        return leaders.count > 1
            ? poolFormat("rotation_leaders", "%1$s 并列第一", names)
            : poolFormat("rotation_wins", "%1$s 获胜", names)
    }
}

struct RotationLogPanel: View {
    let match: RotationMatch
    let keep: Bool
    let onClose: () -> Void
    @State private var flow = false
    private let logWeights: [CGFloat] = [0.7, 1, 1, 1, 1, 1.2]

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(poolFormat("rotation_count", "共 %1$d 局", match.racks.count))
                    .font(.system(size: 13))
                    .foregroundStyle(ThreePoolPalette.light)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(poolString("rotation_records", "本场记录"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color.white)
                HStack {
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("rotation_log_close")
                }
                .frame(maxWidth: .infinity)
            }

            HStack(spacing: 0) {
                tab(poolString("rotation_total", "总计"), selected: !flow, id: "rotation_tab_total") { flow = false }
                tab(poolString("rotation_log", "流水"), selected: flow, id: "rotation_tab_log") { flow = true }
            }
            .padding(Theme.Inset.mini)
            .frame(maxWidth: 310)
            .background(ThreePoolPalette.inset)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .frame(maxWidth: .infinity, alignment: .center)

            if flow {
                VStack(spacing: 0) {
                    ThreePoolWeightedRow(weights: logWeights) {
                        ForEach(Array(headers.enumerated()), id: \.offset) { _, value in
                            logCell(value, color: ThreePoolPalette.light, size: 13, align: .center)
                        }
                    }
                    .frame(height: 28)
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            if match.racks.isEmpty {
                                Text(poolString("rotation_empty", "还没有已完成的对局"))
                                    .font(.system(size: 14))
                                    .foregroundStyle(ThreePoolPalette.light)
                                    .frame(maxWidth: .infinity)
                                    .padding(Theme.padding)
                            }
                            ForEach(Array(match.racks.reversed().enumerated()), id: \.offset) { _, rack in
                                VStack(spacing: 0) {
                                    ThreePoolWeightedRow(weights: logWeights) {
                                        rackNumber(rack)
                                        logCell(poolName(match.names, rack.winner), color: ThreePoolPalette.green, size: 15, align: .center)
                                        logCell(poolName(match.names, rack.loser), color: .white, size: 15, align: .center)
                                        logCell(poolName(match.names, rack.lineup.breaker), color: .white, size: 15, align: .center)
                                        logCell(poolName(match.names, rack.lineup.bench), color: ThreePoolPalette.light, size: 15, align: .center)
                                        logCell(rack.scores.map(String.init).joined(separator: " – "), color: .white, size: 15, align: .center)
                                    }
                                    .frame(height: 50)
                                    Color.white.opacity(0.14).frame(height: 1)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 210)
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    ThreePoolScoreRotationTable(match: match)
                }
                .frame(maxHeight: 210)
            }

            let next = match.previewLineup(keep: keep)
            HStack(spacing: 10) {
                Text(poolFormat("rotation_rack", "第 %1$d 局", match.racks.count + 1))
                    .font(.system(size: 14))
                    .foregroundStyle(Color.white)
                ForEach(Array(next.active.enumerated()), id: \.offset) { index, seat in
                    HStack(spacing: 4) {
                        if index > 0 {
                            Text("VS").font(.system(size: 13)).foregroundStyle(ThreePoolPalette.light)
                        }
                        if !(match.between && keep) && seat == next.breaker {
                            Image("ic_snooker_cue")
                                .renderingMode(.template)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 17, height: 17)
                                .foregroundStyle(Color.white)
                                .accessibilityLabel(poolString("rotation_break", "开球"))
                        }
                        Text(poolName(match.names, seat))
                            .font(.system(size: 14))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                            .frame(maxWidth: 120)
                    }
                }
                Text(poolString("rotation_bench", "轮休") + "  " + poolName(match.names, next.bench))
                    .font(.system(size: 13))
                    .foregroundStyle(ThreePoolPalette.light)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, Theme.Inset.field)
            .padding(.vertical, Theme.Inset.control)
            .background(ThreePoolPalette.inset)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .threePoolCard()
        .frame(maxHeight: 360)
    }

    private func rackNumber(_ rack: RotationRack) -> some View {
        let previous = rack.number - 2
        let continued = match.racks.indices.contains(previous) && match.racks[previous].rematch
        return VStack(spacing: 1) {
            HStack(spacing: 4) {
                Text("\(rack.number)")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.white)
                    .layoutPriority(1)
                if continued {
                    Text(poolString("rotation_rematch_tag", "续战"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, Theme.Inset.compact)
                        .padding(.vertical, Theme.Inset.fine)
                        .background(ThreePoolPalette.rematchFill, in: Capsule())
                }
            }
            Text(poolTimestamp(rack.at))
                .font(.system(size: 11))
                .foregroundStyle(ThreePoolPalette.light)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
    }

    private var headers: [String] {
        [
            poolString("rotation_rack_no", "局次"),
            poolString("rotation_winner", "胜方"),
            poolString("rotation_loser", "负方"),
            poolString("rotation_break", "开球"),
            poolString("rotation_bench", "轮休"),
            poolString("rotation_score", "累计胜局")
        ]
    }

    private func tab(_ label: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(selected ? Color.white : ThreePoolPalette.light)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.Inset.compact)
                .background(selected ? ThreePoolPalette.selectedTab : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func logCell(_ value: String, color: Color, size: CGFloat, align: Alignment) -> some View {
        Text(value)
            .font(.system(size: size))
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: align)
    }
}

// MARK: - Three-eight totals table

struct ThreePoolScoreThreeTable: View {
    let match: ThreeEightMatch

    private var racks: [ThreeRack] { (try? match.racks()) ?? [] }
    private var totals: [Int] { (try? match.totals()) ?? [0, 0, 0] }

    private func showFouls() -> Bool {
        match.rules.five || match.shots.contains { $0.threeShot == .foul }
    }

    private var labels: [String] {
        var list = [poolString("rotation_player", "球员"), poolString("trio_balls", "进球")]
        if !match.rules.five { list.append(poolString("trio_miss", "未进")) }
        if showFouls() { list.append(poolString("trio_foul", "犯规")) }
        if !match.rules.five {
            list.append(poolString("trio_black", "黑八"))
        }
        if match.rules.isRanked {
            list.append(poolString("trio_first_label", "第一"))
            list.append(poolString("trio_second_label", "第二"))
            list.append(poolString("trio_third_label", "第三"))
        }
        list.append(poolString(match.rules.five && !match.rules.isRanked ? "trio_won" : "trio_total", match.rules.five && !match.rules.isRanked ? "胜局" : "总分"))
        return list
    }

    private var order: [Int] {
        let values = totals
        return [0, 1, 2].sorted { (values[$0]) > (values[$1]) }
    }

    var body: some View {
        let titles = labels
        let weights: [CGFloat] = [2.25] + Array(repeating: 1, count: max(0, titles.count - 1))
        VStack(spacing: 0) {
            ThreePoolWeightedRow(weights: weights) {
                ForEach(Array(titles.enumerated()), id: \.offset) { index, label in
                    Text(label)
                        .font(.system(size: 14))
                        .foregroundStyle(ThreePoolPalette.light)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: index == 0 ? .leading : .center)
                }
            }
            .frame(height: 30)

            ForEach(Array(order.enumerated()), id: \.offset) { rowIndex, seat in
                let values = rowValues(seat: seat)
                VStack(spacing: 0) {
                    ThreePoolWeightedRow(weights: weights) {
                        ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                            HStack(spacing: 5) {
                                if index == 0 {
                                    Circle().fill(ThreePoolPalette.seatDot(seat)).frame(width: 7, height: 7)
                                }
                                Text(value)
                                    .font(.system(size: 14, weight: index == values.count - 1 ? .bold : .regular))
                                    .foregroundStyle(index == values.count - 1 ? ThreePoolPalette.green : Color.white)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .truncationMode(.tail)
                            }
                            .frame(maxWidth: .infinity, alignment: index == 0 ? .leading : .center)
                        }
                    }
                    .frame(height: 39)
                    if rowIndex < 2 {
                        Color.white.opacity(0.14).frame(height: 1)
                    }
                }
            }
        }
    }

    private func rowValues(seat: Int) -> [String] {
        let shots = match.shots.filter { ThreeSeats.seat(fromTeamType: $0.team) == seat }
        var values = [poolName(match.names, seat)]
        if match.rules.five {
            let balls = racks.reduce(0) { $0 + ($1.scores.indices.contains(seat) ? $1.scores[seat] : 0) }
            values.append("\(balls)")
        } else {
            values.append("\(shots.filter { $0.threeShot == .pot }.count)")
            values.append("\(shots.filter { $0.threeShot == .miss }.count)")
        }
        if showFouls() {
            values.append("\(shots.filter { $0.threeShot == .foul }.count)")
        }
        if !match.rules.five {
            let black = shots
                .filter { $0.threeShot == .priorityEight || $0.threeShot == .rotationEight }
                .reduce(0) { $0 + ($1.scoreChange ?? 0) }
            values.append("\(black)")
        }
        if match.rules.isRanked {
            for rank in 0..<3 {
                values.append("\(racks.filter { $0.places.indices.contains(rank) && $0.places[rank] == seat }.count)")
            }
        }
        values.append("\(totals.indices.contains(seat) ? totals[seat] : 0)")
        return values
    }
}

struct ThreeOrderRow: View {
    let names: [String]
    let opener: Int

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(ThreeSeats.seatOrder(first: opener).enumerated()), id: \.offset) { index, seat in
                HStack(spacing: 4) {
                    Text("\(index + 1)")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 21, height: 21)
                        .background(ThreePoolPalette.seatColor(seat))
                        .clipShape(Circle())
                    Text(poolName(names, seat))
                        .font(.system(size: 14))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: - Three result / summary / log

struct ThreeResultPanel: View {
    let match: ThreeEightMatch
    let onRecords: () -> Void
    let onFinish: () -> Void
    let onUndo: () -> Void
    let onAdvance: () -> Void
    let onChooseNext: (Int) -> Void

    @State private var picking = false

    var body: some View {
        if picking {
            picker
        } else {
            resultContent
        }
    }

    private var rack: ThreeRack? { try? match.currentRack() }
    private var totals: [Int] { (try? match.totals()) ?? [0, 0, 0] }

    private var picker: some View {
        let next = (try? match.nextBreaker()) ?? 0
        return VStack(spacing: 8) {
            ThreePoolPanelHeader(title: poolString("trio_opener", "下一局开球")) {
                picking = false
            }
            ForEach(0..<3, id: \.self) { seat in
                Button {
                    picking = false
                    onChooseNext(seat)
                } label: {
                    Text(poolName(match.names, seat))
                        .font(.system(size: 15))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity)
                        .padding(Theme.spacing)
                        .background(seat == next ? ThreePoolPalette.green : ThreePoolPalette.inset)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("trio_open_\(seat)")
            }
        }
        .threePoolCard(maxWidth: 420)
    }

    private var resultContent: some View {
        let current = rack
        let nextBreaker = (try? match.nextBreaker()) ?? 0
        return VStack(spacing: 12) {
            HStack(spacing: 8) {
                Text(threePoolRackEndTitle(match.number))
                    .font(.system(size: 14))
                    .foregroundStyle(ThreePoolPalette.light)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onRecords) {
                    HStack(spacing: 6) {
                        Image(systemName: "list.bullet.rectangle")
                        Text(poolString("rotation_records", "本场记录"))
                    }
                    .font(.system(size: 14))
                    .foregroundStyle(ThreePoolPalette.light)
                    .frame(height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("trio_result_log")
            }

            ThreePoolWeightedRow(weights: [1, 0, 1.65]) {
                VStack(spacing: 8) {
                    Text(verdict(current?.winners ?? []))
                        .font(.system(size: 23, weight: .bold))
                        .foregroundStyle(Color.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .truncationMode(.tail)
                    Text(reasonText(current: current))
                        .font(.system(size: 14))
                        .foregroundStyle(ThreePoolPalette.green)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)

                ThreePoolNextArrows()

                VStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { row in
                        HStack(spacing: 0) {
                            Text(rowLabel(row))
                                .font(.system(size: 12))
                                .foregroundStyle(ThreePoolPalette.light)
                                .frame(width: 40, alignment: .leading)
                            ForEach(0..<3, id: \.self) { seat in
                                let cellText = resultCell(row: row, seat: seat, current: current)
                                Text(cellText)
                                    .font(.system(size: row == 1 ? 24 : (row == 2 ? 16 : 14),
                                                  weight: row == 1 ? .bold : .medium))
                                    .foregroundStyle(
                                        row == 1 && (current?.winners.contains(seat) ?? false)
                                            ? ThreePoolPalette.green : Color.white
                                    )
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.65)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .frame(height: row == 1 ? 34 : 23)
                    }
                    Color.white.opacity(0.14).frame(height: 1)
                    VStack(spacing: 5) {
                        HStack(spacing: 4) {
                            Text(poolFormat("trio_order", "第 %1$d 局顺序", match.number + 1))
                                .font(.system(size: 13))
                                .foregroundStyle(ThreePoolPalette.light)
                            Image(systemName: "chevron.forward")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(ThreePoolPalette.light)
                        }
                        ThreeOrderRow(names: match.names, opener: nextBreaker)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        VibrationManager.shared.vibrateLight()
                        picking = true
                    }
                    .accessibilityIdentifier("trio_next")
                }
                .padding(.horizontal, Theme.Inset.control)
                .padding(.vertical, Theme.Inset.control)
                .background(ThreePoolPalette.inset)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .frame(maxWidth: .infinity)
            }

            ThreePoolWeightedRow(weights: match.rules.five ? [1, 1.26, 1.46] : [3, 3, 4], spacing: 8) {
                ThreePoolActionButton(
                    label: poolString(match.rules.five ? "trio_undo_pot" : "trio_undo_black", match.rules.five ? "撤销进球" : "撤销黑八"),
                    kind: match.rules.five ? .undo : .normal,
                    buttonID: "trio_undo",
                    action: onUndo
                )
                ThreePoolActionButton(
                    label: poolString("rotation_finish", "结束整场"),
                    buttonID: "trio_finish",
                    action: onFinish
                )
                ThreePoolActionButton(
                    label: poolString("rotation_continue", "继续下一局"),
                    kind: .primary,
                    buttonID: "trio_continue",
                    action: onAdvance
                )
            }
        }
        .threePoolCard()
    }

    private func onlyFirst() -> Bool { match.rules.five && !match.rules.isRanked }

    private func rowLabel(_ row: Int) -> String {
        if row == 0 { return "" }
        if row == 1 { return poolString(onlyFirst() ? "trio_balls" : "trio_points", onlyFirst() ? "进球" : "本局") }
        return poolString(onlyFirst() ? "trio_won" : "trio_total", onlyFirst() ? "胜局" : "总分")
    }

    private func resultCell(row: Int, seat: Int, current: ThreeRack?) -> String {
        if row == 0 { return poolName(match.names, seat) }
        if row == 1 {
            if onlyFirst() { return "\(current.map { $0.scores.indices.contains(seat) ? $0.scores[seat] : 0 } ?? 0)" }
            let points = current?.points ?? [0, 0, 0]
            let value = points.indices.contains(seat) ? points[seat] : 0
            return match.rules.five ? signedValue(value) : "\(value)"
        }
        return "\(totals.indices.contains(seat) ? totals[seat] : 0)"
    }

    private func verdict(_ winners: [Int]) -> String {
        if winners.isEmpty { return poolString("trio_pending", "尚未决出名次") }
        let names = winners.map { poolName(match.names, $0) }.joined(separator: poolString("trio_name_sep", ", "))
        return winners.count > 1
            ? poolFormat("rotation_leaders", "%1$s 并列第一", names)
            : poolFormat("rotation_wins", "%1$s 获胜", names)
    }

    private func reasonText(current: ThreeRack?) -> String {
        let rules = match.rules
        if rules.five && !rules.isRanked { return poolString("trio_clear", "清完 5 颗") }
        if rules.five { return poolFormat("trio_awarded", "本局 +%1$d 分", rules.firstPoints) }
        guard let last = match.shots.last, let current else { return "" }
        let shooter = ThreeSeats.seat(fromTeamType: last.team) ?? 0
        let prefix = current.winners.count == 1 && current.winners[0] == shooter ? "" : poolName(match.names, shooter) + " "
        let kind = last.threeShot == .priorityEight ? "trio_early" : "trio_late"
        let fallback = last.threeShot == .priorityEight ? "优先进黑八 +2" : "轮换进黑八 +1"
        let base = prefix + poolString(kind, fallback)
        let bonus = threeShotClearance(last, rules: rules)
        guard bonus > 0 else { return base }
        let bonusKey = last.threeClearanceKind == "first" ? "trio_run_out" : "trio_take_over"
        let bonusFallback = last.threeClearanceKind == "first" ? "一杆清台 +%1$d" : "接续清 +%1$d"
        return base + "\n" + poolFormat(bonusKey, bonusFallback, bonus)
    }
}

struct ThreeSummaryPanel: View {
    let match: ThreeEightMatch
    let ready: Bool
    let onClose: () -> Void
    let onDetail: () -> Void
    let onAgain: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text(poolString("rotation_summary", "整场结算"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color.white)
                Text(verdict)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(ThreePoolPalette.green)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            Text(description)
                .font(.system(size: 13))
                .foregroundStyle(ThreePoolPalette.light)
                .frame(maxWidth: .infinity, alignment: .leading)

            ThreePoolScoreThreeTable(match: match)

            ThreePoolWeightedRow(weights: [1, 1, 2], spacing: 10) {
                ThreePoolActionButton(label: poolString("exit", "退出"), buttonID: "trio_summary_close", action: onClose)
                ThreePoolActionButton(label: poolString("record_detail", "记录详情"), isActive: ready, buttonID: "trio_details", action: onDetail)
                ThreePoolActionButton(label: poolString("rotation_again", "再来一场"), kind: .primary, isActive: ready, buttonID: "trio_again", action: onAgain)
            }
        }
        .threePoolCard()
    }

    private var verdict: String {
        let leaders = (try? match.leaders()) ?? []
        if leaders.isEmpty { return poolString("trio_pending", "尚未决出名次") }
        let names = leaders.map { poolName(match.names, $0) }.joined(separator: poolString("trio_name_sep", ", "))
        return leaders.count > 1
            ? poolFormat("rotation_leaders", "%1$s 并列第一", names)
            : poolFormat("rotation_wins", "%1$s 获胜", names)
    }

    private var description: String {
        let rules = match.rules
        let label: String
        if !rules.five {
            label = poolString("trio_suits", "花色计分")
        } else if !rules.isRanked {
            label = poolString("trio_only", "只决第一")
        } else {
            label = rules.firstPoints == 3 ? poolString("trio_three", "3 / 1 / 0") : poolString("trio_two", "2 / 1 / 0")
        }
        let racks = (try? match.racks()) ?? []
        let grouping = rules.five && rules.randomGroups ? poolString("trio_random", "随机分组") + " · " : ""
        return grouping + poolFormat("rotation_count", "共 %1$d 局", racks.count) + " · " + label + " · "
            + poolString(rules.winnerBreaks ? "trio_winner" : "trio_cycle", rules.winnerBreaks ? "胜者开球" : "轮流开球")
    }
}

private struct ThreeLogShot: Identifiable {
    let id: Int
    let shot: ThreeAction
    let shotAtBlack: Bool
}

struct ThreeLogPanel: View {
    let match: ThreeEightMatch
    let onClose: () -> Void

    @State private var flow = false
    @State private var filter = 0

    private var racks: [ThreeRack] { (try? match.racks()) ?? [] }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                HStack {
                    if flow {
                        Menu {
                            Button(poolString("trio_all", "全部局次")) { filter = 0 }
                            ForEach(Array(stride(from: match.number, through: 1, by: -1)), id: \.self) { number in
                                Button(poolFormat("rotation_rack", "第 %1$d 局", number)) { filter = number }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(filter == 0 ? poolString("trio_all", "全部局次") : poolFormat("rotation_rack", "第 %1$d 局", filter))
                                Image(systemName: "chevron.down")
                            }
                            .font(.system(size: 13))
                            .foregroundStyle(Color.white)
                        }
                    } else {
                        Text(poolFormat("rotation_count", "共 %1$d 局", racks.count))
                            .font(.system(size: 13))
                            .foregroundStyle(ThreePoolPalette.light)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(poolString("rotation_records", "本场记录"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color.white)
                HStack {
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("trio_log_close")
                }
                .frame(maxWidth: .infinity)
            }

            HStack(spacing: 0) {
                tab(poolString("rotation_total", "总计"), selected: !flow, id: "trio_tab_0") { flow = false }
                tab(poolString("rotation_log", "流水"), selected: flow, id: "trio_tab_1") { flow = true }
            }
            .padding(Theme.Inset.mini)
            .frame(maxWidth: 310)
            .background(ThreePoolPalette.inset)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .frame(maxWidth: .infinity, alignment: .center)

            if flow {
                VStack(spacing: 0) {
                    ThreePoolWeightedRow(weights: [1.3, 1, 1.8, 1.3]) {
                        Text(poolString("rotation_rack_no", "局次"))
                            .font(.system(size: 12)).foregroundStyle(ThreePoolPalette.light)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(poolString("rotation_player", "球员"))
                            .font(.system(size: 12)).foregroundStyle(ThreePoolPalette.light)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(poolString("trio_shot", "操作"))
                            .font(.system(size: 12)).foregroundStyle(ThreePoolPalette.light)
                            .frame(maxWidth: .infinity)
                        Text(poolString(match.rules.five ? "trio_balls" : "trio_points", match.rules.five ? "进球" : "本局"))
                            .font(.system(size: 12)).foregroundStyle(ThreePoolPalette.light)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .padding(.vertical, Theme.xs)

                    ScrollView {
                        LazyVStack(spacing: 0) {
                            let rows = flowRows()
                            if rows.isEmpty {
                                Text(poolString("trio_no_shots", "暂无击球记录"))
                                    .font(.system(size: 13))
                                    .foregroundStyle(ThreePoolPalette.light)
                                    .frame(maxWidth: .infinity)
                                    .padding(Theme.spacing)
                            }
                            ForEach(rows) { row in
                                VStack(spacing: 0) {
                                    ThreePoolWeightedRow(weights: [1.3, 1, 1.8, 1.3]) {
                                        Text(poolFormat("rotation_rack", "第 %1$d 局", row.shot.roundNumber ?? 1) + "  " + poolTimestamp(row.shot.timestamp))
                                            .font(.system(size: 12))
                                            .foregroundStyle(ThreePoolPalette.light)
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity, alignment: .leading)

                                        let shooter = shooter(row.shot)
                                        HStack(spacing: 5) {
                                            Circle().fill(ThreePoolPalette.seatDot(shooter)).frame(width: 7, height: 7)
                                            Text(poolName(match.names, shooter))
                                                .font(.system(size: 13))
                                                .foregroundStyle(Color.white)
                                                .lineLimit(1)
                                                .truncationMode(.tail)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                        Text(shotInfo(row.shot, atBlack: row.shotAtBlack))
                                            .font(.system(size: 13))
                                            .foregroundStyle(Color.white)
                                            .multilineTextAlignment(.center)
                                            .lineLimit(2)
                                            .minimumScaleFactor(0.7)
                                            .frame(maxWidth: .infinity)

                                        Text(shotRackValues(row.shot))
                                            .font(.system(size: 13))
                                            .foregroundStyle(Color.white)
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity, alignment: .trailing)

                                    }
                                    .frame(height: 40)
                                    Theme.Chrome.secondary.opacity(0.15).frame(height: 1)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 210)
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    ThreePoolScoreThreeTable(match: match)
                }
                .frame(maxHeight: 210)
            }

            let current = try? match.currentRack()
            let done = current?.done ?? false
            let nextOpener = match.end == nil && done ? ((try? match.nextBreaker()) ?? match.breaker) : match.breaker
            HStack(spacing: 10) {
                Text(poolFormat("rotation_rack", "第 %1$d 局", match.end == nil && done ? match.number + 1 : match.number))
                    .font(.system(size: 14))
                    .foregroundStyle(ThreePoolPalette.light)
                ThreeOrderRow(names: match.names, opener: nextOpener)
                    .frame(maxWidth: .infinity)
            }
            .padding(Theme.Inset.control)
            .background(ThreePoolPalette.inset)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .threePoolCard()
        .frame(maxHeight: 360)
    }

    private func tab(_ label: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(selected ? Color.white : ThreePoolPalette.light)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.Inset.compact)
                .background(selected ? ThreePoolPalette.selectedTab : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func shooter(_ shot: ThreeAction) -> Int {
        ThreeSeats.seat(fromTeamType: shot.team) ?? 0
    }

    private func flowRows() -> [ThreeLogShot] {
        let blackShots = Set(racks.flatMap { $0.missedOrFouledBlackShots }.map(\.timestamp))
        let reversed = Array(match.shots.reversed())
        var result: [ThreeLogShot] = []
        for (index, shot) in reversed.enumerated() {
            if filter != 0 && shot.roundNumber != filter { continue }
            result.append(ThreeLogShot(id: index, shot: shot, shotAtBlack: blackShots.contains(shot.timestamp)))
        }
        return result
    }

    private func shotRackValues(_ shot: ThreeAction) -> String {
        shot.rackValues.map(String.init).joined(separator: " : ")
    }

    private func shotInfo(_ shot: ThreeAction, atBlack: Bool) -> String {
        let kind = shot.threeShot
        let black = atBlack ? poolString("trio_black", "黑八") + " " : ""
        if kind == .foul, let free = shot.threeFreeSuit, free == 0 || free == 1 {
            let next = poolString(free == 0 ? "trio_solid" : "trio_stripe", free == 0 ? "全色" : "花色")
            let change = shot.scoreChange ?? 0
            let penalty = poolString("trio_foul", "犯规") + (change < 0 ? " " + signedValue(change) : "")
            return black + penalty + "\n" + poolString("trio_free_ball", "自由球") + " → " + next
        }
        let label: String
        switch kind {
        case .solids: label = poolString("trio_solid", "全色")
        case .stripes: label = poolString("trio_stripe", "花色")
        case .transfer: label = poolString("trio_transfer", "更正击球人")
        case .priorityEight: label = poolString("trio_early", "优先进黑八 +2")
        case .rotationEight: label = poolString("trio_late", "轮换进黑八 +1")
        case .foul: label = poolString("trio_foul", "犯规")
        case .miss: label = poolString(atBlack ? "trio_switch" : "trio_miss", atBlack ? "未进换手" : "未进")
        default: label = poolString("trio_balls", "进球")
        }
        let shooter = shooter(shot)
        let values = shot.rackValues
        if match.rules.isRanked, kind == .pot, values.indices.contains(shooter), values[shooter] == 5 {
            let rank = values.filter { $0 == 5 }.count
            let delta = rank == 1 ? match.rules.firstPoints : 1
            let balls = shot.threeBalls.map { $0.map(String.init).joined(separator: " → ") + " " } ?? ""
            return balls + poolFormat("trio_place", "第 %1$d 名", rank) + " +\(delta)"
        }
        let bonus = threeShotClearance(shot, rules: match.rules)
        if bonus > 0 {
            let key = shot.threeClearanceKind == "first" ? "trio_run_out" : "trio_take_over"
            let fallback = shot.threeClearanceKind == "first" ? "一杆清台 +%1$d" : "接续清 +%1$d"
            return label + "\n" + poolFormat(key, fallback, bonus)
        }
        let score: String
        if kind == .priorityEight || kind == .rotationEight {
            score = ""
        } else {
            let change = shot.scoreChange ?? 0
            score = change != 0 ? " " + signedValue(change) : ""
        }
        var prefix = ""
        if let batch = shot.threeBalls, !batch.isEmpty {
            prefix = batch.map(String.init).joined(separator: " → ") + " "
        } else if let ball = shot.threeBall {
            prefix = poolFormat("trio_numbered_ball", "Ball %1$d", ball) + " "
        } else if let group = shot.threeGroup, ThreePoolPalette.bands.indices.contains(group) {
            prefix = ThreePoolPalette.bands[group] + " "
        }
        let suit: String
        if !atBlack, let suitValue = shot.threeSuit, suitValue == 0 || suitValue == 1 {
            suit = poolString(suitValue == 0 ? "trio_solid" : "trio_stripe", suitValue == 0 ? "全色" : "花色") + " "
        } else {
            suit = ""
        }
        return prefix + black + suit + label + score
    }
}
