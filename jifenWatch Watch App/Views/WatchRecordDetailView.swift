import RecordCore
import SwiftUI
import ScoreCore

struct WatchRecordDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let recordID: String
    @State private var record: WatchScoreboardRecord? = nil
    @State private var loading = true
    @State private var showDeleteAlert = false
    @State private var syncState: WatchRecordSyncState?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if loading {
                    ProgressView()
                        .tint(WatchTheme.accent)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else if let record = record {
                    titleHeader
                    gameInfoCard(record)
                    if let details = record.basketballTrainingDetails {
                        basketballDetailsCard(details)
                    }
                    if record.doublesTeamNames == nil,
                       let participants = record.participants,
                       participants.count > 2 {
                        participantsCard(participants, record: record)
                    }
                    if record.gameType == .footballShootingTraining,
                       let data = record.projectConfiguration?["shootingSnapshot"]?.data(using: .utf8),
                       let state = try? JSONDecoder().decode(FootballShootingTrainingState.self, from: data) {
                        let counts = state.counts
                        Text(verbatim: "\(counts.totalMade) / \(counts.totalShots)   ·   \(counts.percentage)%")
                            .font(.headline.monospacedDigit()).foregroundStyle(WatchTheme.accent)
                        ForEach(FootballShootingCategory.fixedOrder) { category in
                            if counts.categoryShots(category) > 0 {
                                HStack {
                                    Text(NSLocalizedString("football_shooting_mode_" + category.rawValue, comment: ""))
                                    Spacer()
                                    Text("\(counts.categoryMade(category)) / \(counts.categoryShots(category))").bold()
                                }.font(.caption)
                            }
                        }
                    } else if record.gameType == .douniu,
                              let state = DouniuRules.parseState(record.projectConfiguration?["douniuSnapshot"]) {
                        Text(String(format: NSLocalizedString("douniu_target_capsule", comment: ""), state.config.target))
                        if state.endReason == .early { Text("douniu_result_early").foregroundStyle(.secondary) }
                    } else {
                        actionsCard(record)
                    }
                    if record.gameType != .counter {
                        syncCard(record)
                    }
                    deleteButton
                } else {
                    VStack(spacing: 10) {
                        WatchEmptyStateCourtIcon(size: 44)
                        Text(NSLocalizedString("record_not_found", comment: "Record not found"))
                            .font(.system(size: 14))
                            .foregroundColor(WatchTheme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, minHeight: 120)
                }
            }
            .padding(.horizontal, WatchLayout.pageHorizontalPadding)
            .padding(.bottom, 12)
        }
        .background(WatchTheme.background)
        .onAppear {
            loadRecord()
        }
        .onReceive(NotificationCenter.default.publisher(for: WatchRecordManager.didSyncRecords)) { event in
            guard let ids = event.object as? Set<String>, ids.contains(recordID) else { return }
            syncState = WatchRecordManager.shared.syncState(for: recordID)
        }
        .alert(NSLocalizedString("confirm_deletion", comment: "Confirm Deletion"), isPresented: $showDeleteAlert) {
            Button(NSLocalizedString("cancel", comment: "Cancel"), role: .cancel) {}
            Button(NSLocalizedString("delete", comment: "Delete"), role: .destructive) {
                deleteRecord()
            }
        } message: {
            Text(NSLocalizedString("cannot_be_recovered_after_deletion", comment: "Cannot be recovered after deletion"))
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .gesture(
            DragGesture(minimumDistance: 30, coordinateSpace: .local)
                .onEnded { value in
                    if value.translation.width > 50 && abs(value.translation.height) < 50 {
                        dismiss()
                    }
                }
        )
    }

    private var titleHeader: some View {
        Text(NSLocalizedString("match_details", comment: "Match Details"))
            .font(.system(size: 16, weight: .medium))
            .foregroundColor(WatchTheme.primaryText)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
    }

    private func gameInfoCard(_ record: WatchScoreboardRecord) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                WatchCatalogIcon(gameType: record.gameType, size: 20)
                Text(record.gameType.displayName)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(WatchTheme.primaryText)
            }

            scoreRow(record)

            if let winner = record.winnerName {
                Text(String.localizedStringWithFormat(
                    NSLocalizedString("watch_winner_format", value: "%@ 获胜", comment: "Match winner"),
                    winner
                ))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(WatchTheme.accent)
            }

            VStack(spacing: 2) {
                infoRow(label: NSLocalizedString("date", comment: "Date"), value: formatDate(record.startTime))
                infoRow(label: NSLocalizedString("time", comment: "Time"), value: formatTime(record.startTime))
                infoRow(label: NSLocalizedString("duration", comment: "Duration"), value: watchFormatDuration(record.duration))
            }
        }
        .padding(WatchLayout.cardContentPadding)
        .frame(maxWidth: .infinity)
        .background(WatchTheme.card)
        .cornerRadius(12)
    }

    @ViewBuilder
    private func scoreRow(_ record: WatchScoreboardRecord) -> some View {
        if record.gameType == .counter {
            Text("\(record.team1FinalScore)")
                .font(WatchScoreTypography.primaryScore(size: 28))
                .monospacedDigit()
                .foregroundColor(WatchTheme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
        } else {
            let usePoints = record.usesPointScoreForDisplay
            let leftScore = usePoints ? record.team1FinalScore : record.team1SetScore
            let rightScore = usePoints ? record.team2FinalScore : record.team2SetScore
            let teamNames = record.doublesTeamNames ?? (record.team1Name, record.team2Name)
            VStack(spacing: 6) {
                HStack(spacing: 0) {
                    VStack(spacing: 2) {
                        Text(teamNames.left)
                            .font(.system(size: 11))
                            .foregroundColor(WatchTheme.secondaryText)
                        Text(record.projectConfiguration?["tennisLeftPointLabel"] ?? String(leftScore))
                            .font(WatchScoreTypography.primaryScore(size: 24))
                            .monospacedDigit()
                            .foregroundColor(record.isWinner(at: 0) ? WatchTheme.accent : WatchTheme.primaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text("-")
                        .font(.system(size: 18))
                        .foregroundColor(WatchTheme.secondaryText)
                    VStack(spacing: 2) {
                        Text(teamNames.right)
                            .font(.system(size: 11))
                            .foregroundColor(WatchTheme.secondaryText)
                        Text(record.projectConfiguration?["tennisRightPointLabel"] ?? String(rightScore))
                            .font(WatchScoreTypography.primaryScore(size: 24))
                            .monospacedDigit()
                            .foregroundColor(record.isWinner(at: 1) ? WatchTheme.accent : WatchTheme.primaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                if record.gameType == .basketballTraining {
                    Text("\(NSLocalizedString("watch_bb_hit_rate", comment: "Hit rate")): \(basketballHitRate(record))")
                        .font(.system(size: 11))
                        .foregroundColor(WatchTheme.accent)
                }
            }
        }
    }

    private func basketballHitRate(_ record: WatchScoreboardRecord) -> String {
        let counts = record.basketballTrainingDetails?.counts
        let made = counts?.made ?? record.team2FinalScore
        let shots = counts?.attempts ?? (made + record.team1FinalScore)
        let pct = shots == 0 ? 0 : Int((Double(made) / Double(shots) * 100).rounded())
        return "\(made)/\(shots) = \(pct)%"
    }

    private func basketballDetailsCard(_ details: ScoreCore.ShotTrainingState) -> some View {
        let counts = details.counts
        return VStack(spacing: 7) {
            Text(NSLocalizedString("watch_training_breakdown", value: "投篮明细", comment: ""))
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(WatchTheme.primaryText)
            ForEach([1, 2, 3], id: \.self) { points in
                HStack {
                    Text(
                        String.localizedStringWithFormat(
                            NSLocalizedString("watch_training_point_value", value: "%d分", comment: ""),
                            points
                        )
                    )
                    Spacer()
                    Text("\(NSLocalizedString("watch_training_miss", value: "未中", comment: "")) \(counts.count(points: points, made: false))")
                    Text("\(NSLocalizedString("watch_training_made", value: "命中", comment: "")) \(counts.count(points: points, made: true))")
                }
                .font(.system(size: 11))
                .foregroundStyle(WatchTheme.secondaryText)
            }
        }
        .padding(WatchLayout.cardContentPadding)
        .frame(maxWidth: .infinity)
        .background(WatchTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func participantsCard(_ participants: [WatchRecordParticipant], record: WatchScoreboardRecord) -> some View {
        VStack(spacing: 6) {
            ForEach(Array(participants.enumerated()), id: \.offset) { index, participant in
                HStack {
                    Text(participant.name)
                        .font(.system(size: 12))
                        .lineLimit(1)
                    Spacer()
                    Text("\(participant.score)")
                        .font(WatchScoreTypography.secondaryScore(size: 12))
                        .monospacedDigit()
                }
                .foregroundStyle(record.isWinner(at: index) ? WatchTheme.accent : WatchTheme.primaryText)
            }
        }
        .padding(WatchLayout.cardContentPadding)
        .frame(maxWidth: .infinity)
        .background(WatchTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func actionsCard(_ record: WatchScoreboardRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(NSLocalizedString("match_record", comment: "Match Record"))
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(WatchTheme.primaryText)

            if record.actions.isEmpty {
                Text(NSLocalizedString(
                    "watch_record_actions_unavailable",
                    value: "此记录未保存动作详情",
                    comment: ""
                ))
                .font(.system(size: 11))
                .foregroundColor(WatchTheme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            }

            ForEach(record.actions) { action in
                HStack(spacing: 8) {
                    Text(actionTimeLabel(action, record: record))
                        .font(.system(size: 10))
                        .foregroundColor(WatchTheme.secondaryText)
                        .frame(width: 42, alignment: .leading)

                    Text(displayActionDescription(action, record: record))
                        .font(.system(size: 12))
                        .foregroundColor(isSpecialAction(action) ? WatchTheme.accent : WatchTheme.primaryText)
                        .lineLimit(2)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let scoreText = actionScoreText(action, record: record) {
                        Text(scoreText)
                            .font(.system(size: 11))
                            .foregroundColor(WatchTheme.secondaryText)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(WatchLayout.cardContentPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WatchTheme.card)
        .cornerRadius(12)
    }

    /// Football goals show the match minute ("53′" / "45+2′") like the phone
    /// and HarmonyOS; every other action keeps the relative timestamp.
    private func actionTimeLabel(
        _ action: DetailedScoreAction,
        record: WatchScoreboardRecord
    ) -> String {
        if action.type == .scoreChanged,
           action.operationCode == "goal",
           record.gameType == .football || record.gameType == .football5v5,
           let label = WatchFootballRules.goalMinuteLabel(
               isFiveAside: record.gameType == .football5v5,
               halfLengthSeconds: footballHalfLengthSeconds(record),
               period: action.footballPeriod,
               elapsedSeconds: action.footballElapsedSeconds
           ) {
            return label
        }
        guard let milliseconds = action.epochMilliseconds else { return "–" }
        let timestamp = Date(timeIntervalSince1970: Double(milliseconds) / 1_000)
        return formatRelativeTimestamp(actionTime: timestamp, startTime: record.startTime)
    }

    private func footballHalfLengthSeconds(_ record: WatchScoreboardRecord) -> Int {
        if let raw = record.projectConfiguration?["footballHalfLengthSeconds"], let value = Int(raw) {
            return value
        }
        return record.gameType == .football5v5 ? 20 * 60 : 45 * 60
    }

    /// Relative timestamp from match start (MM:SS or HH:MM:SS), aligned with HarmonyOS WatchRecordDetail formatRelativeTimestamp.
    private func formatRelativeTimestamp(actionTime: Date, startTime: Date) -> String {
        let relativeSeconds = max(0, Int(actionTime.timeIntervalSince(startTime)))
        let hours = relativeSeconds / 3600
        let minutes = (relativeSeconds % 3600) / 60
        let seconds = relativeSeconds % 60

        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    private func isSpecialAction(_ action: DetailedScoreAction) -> Bool {
        switch action.type {
        case .setFinished, .matchFinished: return true
        default: return false
        }
    }

    /// Phone sync status with a manual retry, matching Harmony's record detail.
    private func syncCard(_ record: WatchScoreboardRecord) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: syncIcon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(syncState == .sent ? WatchTheme.accent : WatchTheme.secondaryText)
                Text(syncText)
                    .font(.system(size: 12))
                    .foregroundColor(WatchTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            if syncState != .sent {
                Button {
                    syncNow(record)
                } label: {
                    Text(NSLocalizedString(
                        "watch_record_sync_action",
                        value: "同步到手机",
                        comment: ""
                    ))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(WatchTheme.primaryText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .background(Color.white.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(WatchLayout.cardContentPadding)
        .frame(maxWidth: .infinity)
        .background(WatchTheme.card)
        .cornerRadius(12)
    }

    private var syncIcon: String {
        switch syncState {
        case .sent: return "checkmark.circle.fill"
        case .pending: return "arrow.triangle.2.circlepath"
        case .none: return "icloud.slash"
        }
    }

    private var syncText: String {
        switch syncState {
        case .sent:
            return NSLocalizedString("watch_record_sync_sent", value: "已同步到手机", comment: "")
        case .pending:
            return NSLocalizedString("watch_record_sync_pending", value: "等待同步到手机", comment: "")
        case .none:
            return NSLocalizedString("watch_record_sync_not_synced", value: "未同步到手机", comment: "")
        }
    }

    private func syncNow(_ record: WatchScoreboardRecord) {
        guard WatchRecordManager.shared.requestTransfer(recordID: record.id) else { return }
        syncState = WatchRecordManager.shared.syncState(for: record.id)
        WatchHaptics.shared.play(.light)
    }

    private var deleteButton: some View {
        Button {
            showDeleteAlert = true
        } label: {
            Text(NSLocalizedString("delete_record", comment: "Delete Record"))
                .font(.system(size: 14))
                .foregroundColor(WatchTheme.dangerRed)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(WatchTheme.dangerRed, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .frame(height: 40)
        .padding(.top, 8)
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(WatchTheme.secondaryText)
                .frame(width: 40, alignment: .leading)
            Text(value)
                .font(.system(size: 11))
                .foregroundColor(WatchTheme.primaryText)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func actionScoreText(
        _ action: DetailedScoreAction,
        record: WatchScoreboardRecord
    ) -> String? {
        if !record.usesPointScoreForDisplay, action.setScores.count >= 2,
           action.type == .setFinished || action.type == .matchFinished {
            return "\(action.setScores[0]) - \(action.setScores[1])"
        }
        guard action.scores.count >= 2 else { return nil }
        return "\(action.scores[0]) - \(action.scores[1])"
    }

    private func displayActionDescription(
        _ action: DetailedScoreAction,
        record: WatchScoreboardRecord
    ) -> String {
        if record.gameType != .basketballTraining {
            return structuredActionDescription(action, record: record)
        }
        // 手表产生的完赛动作 operationCode 固定为 "training_finished"，命中率写在
        // summary；只有旧手机端记录才把比率直接放进 operationCode。
        var code = action.operationCode ?? action.summary ?? action.type.rawValue
        if code == "training_finished", let summary = action.summary, summary.hasPrefix("training_rate_") {
            code = summary
        }
        if code == "training_start" {
            return NSLocalizedString("watch_training_start", value: "训练开始", comment: "")
        }
        if code == "training_finished" {
            return NSLocalizedString("watch_match_finished", value: "比赛结束", comment: "")
        }
        if code == "training_undo" {
            return NSLocalizedString("menu_undo", value: "撤销", comment: "")
        }
        if code.hasPrefix("training_rate_"),
           let rate = Int(code.replacingOccurrences(of: "training_rate_", with: "")) {
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_training_rate_format", value: "命中率 %d%%", comment: ""),
                rate
            )
        }

        let values = code.split(separator: "_")
        guard values.count == 3,
              values[0] == "training",
              let points = Int(values[1].replacingOccurrences(of: "pt", with: "")) else {
            return code
        }
        let status = values[2] == "made"
            ? NSLocalizedString("watch_training_made", value: "命中", comment: "")
            : NSLocalizedString("watch_training_miss", value: "未中", comment: "")
        if record.basketballTrainingDetails?.mode != .free {
            return status
        }
        return String.localizedStringWithFormat(
            NSLocalizedString("watch_training_action_format", value: "%d分 · %@", comment: ""),
            points,
            status
        )
    }

    private func structuredActionDescription(
        _ action: DetailedScoreAction,
        record: WatchScoreboardRecord
    ) -> String {
        let actor = actionActorName(action, record: record)
        let actorPrefix = actor.map { "\($0) " } ?? ""
        let delta = action.scoreChange ?? 0
        let code = action.operationCode ?? action.summary ?? action.type.rawValue
        switch code {
        case "game_start":
            return NSLocalizedString("watch_match_start", value: "比赛开始", comment: "")
        case "game_end":
            return NSLocalizedString("watch_match_finished", value: "比赛结束", comment: "")
        case "goal":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_football_goal_format", value: "%@进球 +%d", comment: ""),
                actorPrefix, max(1, delta)
            )
        case "football_stage_advanced":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_football_period_format", value: "开始%@", comment: ""),
                WatchFootballRules.stageTitle(action.footballPeriod ?? action.periodNumber ?? 1)
            )
        case "football_stoppage_add":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_football_stoppage_format", value: "补时 +%d 秒", comment: ""),
                delta
            )
        case "football_stoppage_undo":
            return NSLocalizedString("football_undo_stoppage", value: "撤销补时", comment: "")
        case "football_clock_start", "football_kick_off":
            return NSLocalizedString("watch_action_football_clock_start", value: "开始计时", comment: "")
        case "football_clock_pause":
            return NSLocalizedString("watch_action_football_clock_pause", value: "暂停计时", comment: "")
        case "goal_subtracted":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_adjust_score_format", value: "%@调整比分", comment: ""),
                actorPrefix
            )
        case "undo":
            return NSLocalizedString("menu_undo", value: "撤销", comment: "")
        case "point", "tennis_point", "basketball_score":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_score_format", value: "%@得分 +%d", comment: ""),
                actorPrefix, delta
            )
        case "side_out", "second_server":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_side_out_format", value: "%@获得发球权", comment: ""),
                action.operationPayload ?? actor ?? ""
            )
        // L-P1-9（验收口径）：不改 44 个生成 locale 的键值语义，恢复两个键的
        // 原始文案（game=盘/Set，set=局/Game），改为按 operationCode 路由——
        // 网球每盘（tennis_set_completed）→ game_finished_format（盘/Set）；
        // 通用球拍每局（set_completed/archery_set_completed）与网球每局
        // （game_completed/tiebreak_completed）→ set_finished_format（局/Game）。
        // 法语两键原值同为 "Set"，术语歧义如实保留（coverage 只校验键与占位符）。
        case "tennis_set_completed":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_game_finished_format", value: "第 %d 盘结束 · %@获胜", comment: ""),
                action.setNumber ?? 0, actor ?? ""
            )
        case "set_completed", "archery_set_completed":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_set_finished_format", value: "第 %d 局结束 · %@获胜", comment: ""),
                action.setNumber ?? 0, actor ?? ""
            )
        case "game_completed", "tiebreak_completed":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_set_finished_format", value: "第 %d 局结束 · %@获胜", comment: ""),
                action.gameNumber ?? 0, actor ?? ""
            )
        case "exchange_sides":
            return NSLocalizedString("watch_action_exchange_sides", value: "交换场地", comment: "")
        case "side_change_reminder":
            return NSLocalizedString("watch_action_exchange_sides_reminder", value: "提示交换场地", comment: "")
        case "adjust_points", "adjust_sets", "edit_score", "basketball_adjust_score",
             "archery_adjust_arrow_sum", "archery_adjust_set_points", "eight_ball_admin_adjust",
             "nine_ball_adjust_total", "snooker_admin_correct":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_adjust_score_format", value: "%@调整比分", comment: ""),
                actorPrefix
            )
        case "archery_arrow":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_archery_arrow_format", value: "%@命中 %d 环", comment: ""),
                actorPrefix, delta
            )
        case "archery_miss":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_archery_miss_format", value: "%@脱靶", comment: ""),
                actorPrefix
            )
        case "archery_set_ready":
            return NSLocalizedString("watch_action_archery_set_ready", value: "本组射箭完成", comment: "")
        case "archery_closest_to_center":
            return NSLocalizedString("watch_action_archery_closest", value: "进入近心决胜", comment: "")
        case "archery_shooter_changed":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_shooter_format", value: "%@开始射箭", comment: ""),
                actor ?? ""
            )
        case "eight_ball_rack":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_rack_won_format", value: "%@赢得一局", comment: ""),
                actor ?? ""
            )
        case let value where value.hasPrefix("eight_ball_pot_"):
            let ball = value.replacingOccurrences(of: "eight_ball_pot_", with: "")
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_ball_potted_format", value: "%@打进 %@ 号球", comment: ""),
                actor ?? "", ball
            )
        case let value where value.hasPrefix("nine_ball_"):
            let event = nineBallActionName(String(value.dropFirst("nine_ball_".count)))
            if action.scoreChange == nil {
                return actor.map { "\($0) · \(event)" } ?? event
            }
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_nine_ball_format", value: "%@ · %@ (%+d)", comment: ""),
                actor ?? "", event, delta
            )
        case "snooker_pot":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_snooker_pot_format", value: "%@进球 +%d", comment: ""),
                actorPrefix, delta
            )
        case "snooker_foul":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_snooker_foul_format", value: "%@犯规，对手 +%d", comment: ""),
                actorPrefix, delta
            )
        case "snooker_foul_continue":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_snooker_foul_continue_format", value: "%@犯规，对手 +%d，继续击球", comment: ""),
                actorPrefix, delta
            )
        case "snooker_miss":
            return String.localizedStringWithFormat(NSLocalizedString("watch_action_snooker_miss_format", value: "%@未进", comment: ""), actorPrefix)
        case "snooker_handover", "snooker_turn_changed":
            return String.localizedStringWithFormat(NSLocalizedString("watch_action_snooker_handover_format", value: "交接给 %@", comment: ""), actor ?? "")
        case "snooker_frame_settled":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_snooker_frame_format", value: "第 %d 局结算 · %@获胜", comment: ""),
                action.roundNumber ?? 0, actor ?? ""
            )
        case "snooker_next_frame":
            return String.localizedStringWithFormat(
                NSLocalizedString("watch_action_snooker_next_frame_format", value: "开始第 %d 局", comment: ""),
                action.roundNumber ?? 0
            )
        case "basketball_foul", "basketball_foul_adjust":
            return String.localizedStringWithFormat(NSLocalizedString("watch_action_basketball_foul_format", value: "%@犯规", comment: ""), actorPrefix)
        case "basketball_timeout", "basketball_timeout_adjust":
            return String.localizedStringWithFormat(NSLocalizedString("watch_action_basketball_timeout_format", value: "%@暂停", comment: ""), actorPrefix)
        case "basketball_period_changed":
            return String.localizedStringWithFormat(NSLocalizedString("watch_action_basketball_period_format", value: "进入第 %d 节", comment: ""), action.periodNumber ?? 0)
        case "basketball_overtime":
            return NSLocalizedString("watch_bball_overtime", value: "进入加时", comment: "")
        case "edit_name":
            return NSLocalizedString("watch_action_edit_name", value: "修改名称", comment: "")
        default:
            return action.summary ?? code
        }
    }

    private func actionActorName(_ action: DetailedScoreAction, record: WatchScoreboardRecord) -> String? {
        // Older nine-ball actions stored the seat in roundNumber instead of the rack.
        if action.operationCode?.hasPrefix("nine_ball_") == true,
           let raw = action.operationPayload,
           let fields = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
           let actor = fields["actor"] as? Int, action.participants.indices.contains(actor) {
            return action.participants[actor].name
        }
        if let index = action.roundNumber.map({ $0 - 1 }),
           action.operationCode?.hasPrefix("nine_ball_") == true,
           action.participants.indices.contains(index) {
            return action.participants[index].name
        }
        let names = record.doublesTeamNames ?? (record.team1Name, record.team2Name)
        switch action.team {
        case .team1: return names.left
        case .team2: return names.right
        case .team3:
            return action.participants.indices.contains(2) ? action.participants[2].name : nil
        case .team4:
            return action.participants.indices.contains(3) ? action.participants[3].name : nil
        case nil: return nil
        }
    }

    private func nineBallActionName(_ code: String) -> String {
        switch code {
        case "big_gold": NSLocalizedString("nine_ball_big_gold", value: "大金", comment: "")
        case "small_gold": NSLocalizedString("nine_ball_small_gold", value: "小金", comment: "")
        case "golden_nine": NSLocalizedString("nine_ball_golden_nine", value: "金九", comment: "")
        case "normal_win": NSLocalizedString("nine_ball_normal_win", value: "普通胜", comment: "")
        case "ball_in_hand": NSLocalizedString("nine_ball_ball_in_hand", value: "自由球", comment: "")
        case "foul": NSLocalizedString("nine_ball_foul", value: "犯规", comment: "")
        case "handoff": NSLocalizedString("nine_ball_handoff", value: "让杆", comment: "")
        default: code
        }
    }

    private func loadRecord() {
        record = WatchRecordManager.shared.getRecord(id: recordID)
        syncState = WatchRecordManager.shared.syncState(for: recordID)
        loading = false
    }

    private func deleteRecord() {
        guard let record = record else { return }
        if WatchRecordManager.shared.deleteRecord(id: record.id) {
            self.record = nil
            dismiss()
        }
    }

    private func formatDate(_ date: Date) -> String {
        let monthAndDay = Date.FormatStyle.dateTime.month(.defaultDigits).day()
        if Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year) {
            return date.formatted(monthAndDay)
        }
        return date.formatted(monthAndDay.year())
    }

    private func formatTime(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}
