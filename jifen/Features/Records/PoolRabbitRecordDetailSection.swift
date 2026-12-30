import ScoreCore
import SwiftUI

// MARK: - Record model (mirrors PoolRabbitRecordView.ts)

struct PoolRabbitRackViewModel: Identifiable {
    let rack: Int
    let opener: Int
    let scores: [Int]
    let got: [Int]
    let lost: [Int]
    let endReason: RabbitRackEndReason
    let finished: Bool
    let events: [RabbitEvent]
    var id: Int { rack }
}

struct PoolRabbitRecordModel {
    let available: Bool
    let config: RabbitConfig
    let names: [String]
    let playerCount: Int
    let currentRack: Int
    let totalRacks: Int
    let finished: Bool
    let endedEarly: Bool
    let ranking: [RabbitRankEntry]
    let racks: [PoolRabbitRackViewModel]

    init?(record: ScoreboardRecord) {
        guard PoolRabbitRecordSupport.isRabbit(record: record) else { return nil }
        let extra = PoolRabbitRecordSupport.recordExtra(record: record)
        let config = extra?.config ?? PoolRabbit.defaultConfig()
        let n = config.playerCount
        let isFinishedRecord = record.status == .finished

        if let state = PoolRabbitRecordSupport.restoreState(record: record) {
            var rackViews: [PoolRabbitRackViewModel] = state.racks.map { a in
                PoolRabbitRackViewModel(
                    rack: a.rack, opener: a.opener, scores: a.scores, got: a.got,
                    lost: a.lost, endReason: a.endReason, finished: true, events: a.events
                )
            }
            let matchDone = PoolRabbit.matchFinished(state) || isFinishedRecord
            let early = isFinishedRecord && !PoolRabbit.matchFinished(state) &&
                (extra?.endedReason == .early || (record.extraData?["endedEarly"]?.value as? Bool) == true || !state.finished)
            rackViews.append(PoolRabbitRackViewModel(
                rack: state.rack,
                opener: state.opener,
                scores: state.pts,
                got: state.got,
                lost: state.lost,
                endReason: (early && !state.finished) ? .early : state.endReason,
                finished: early ? true : state.finished,
                events: state.events
            ))
            self.available = true
            self.config = state.config
            self.names = state.names
            self.playerCount = state.config.playerCount
            self.currentRack = state.rack
            self.totalRacks = state.totalRacks
            self.finished = matchDone
            self.endedEarly = early
            self.ranking = PoolRabbit.cumulativeRanking(state)
            self.racks = rackViews
            return
        }

        // Graceful fallback when snapshot is missing/corrupted.
        let participants = record.displayParticipants
        let names = (0..<n).map { i -> String in
            if participants.indices.contains(i), !participants[i].name.isEmpty {
                return participants[i].name
            }
            return rabbitTextFormat("rabbit_player_placeholder", "Player %d", i + 1)
        }
        let totals = (0..<n).map { i -> Int in
            if participants.indices.contains(i) { return participants[i].score }
            return i == 0 ? record.team1FinalScore : (i == 1 ? record.team2FinalScore : 0)
        }
        let zeros = Array(repeating: 0, count: n)
        self.available = false
        self.config = config
        self.names = names
        self.playerCount = n
        self.currentRack = extra?.rack ?? 1
        self.totalRacks = extra?.totalRacks ?? 1
        self.finished = isFinishedRecord
        self.endedEarly = isFinishedRecord && ((record.extraData?["endedEarly"]?.value as? Bool) == true || extra?.endedReason == .early)
        self.ranking = PoolRabbit.ranking(scores: totals, got: zeros, lost: zeros, names: names)
        self.racks = []
    }
}

// MARK: - Detail section view (mirrors PoolRabbitRecordSection.ets)

struct PoolRabbitRecordDetailSection: View {
    let model: PoolRabbitRecordModel

    private var lengthLabel: String {
        switch model.config.matchLength {
        case .single: return rabbitText("rabbit_length_single", "Single")
        case .oneRound: return rabbitTextFormat("rabbit_length_one", "%d racks", model.playerCount)
        case .twoRounds: return rabbitTextFormat("rabbit_length_two", "%d racks", model.playerCount * 2)
        }
    }

    private func isTied(_ seat: Int) -> Bool {
        guard let myRank = model.ranking.first(where: { $0.seat == seat })?.rank else { return false }
        return model.ranking.filter { $0.rank == myRank }.count > 1
    }

    var body: some View {
        VStack(spacing: 12) {
            if !model.available {
                Text(rabbitText("rabbit_history_partial", "Detailed rack data unavailable; showing summary only."))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            summaryCard
            ForEach(model.racks) { rack in
                rackCard(rack)
            }
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(rabbitText("rabbit_history_summary_title", "Final Standings"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(model.finished ? rabbitText("rabbit_history_final", "Finished") : rabbitText("rabbit_history_draft", "In progress"))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }

            Text(rabbitTextFormat(
                "rabbit_history_config",
                "%1$dP · %2$@ · %3$@",
                model.playerCount,
                lengthLabel,
                model.config.viewMode == .dark
                    ? rabbitText("rabbit_history_view_mode_dark", "Private")
                    : rabbitText("rabbit_history_view_mode_open", "Open")
            ))
            .font(.system(size: 12))
            .foregroundStyle(Theme.textSecondary)

            VStack(spacing: 0) {
                ForEach(Array(model.ranking.enumerated()), id: \.element.seat) { idx, entry in
                    if idx > 0 { Divider() }
                    HStack(spacing: 10) {
                        Text("\(entry.rank)")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(PoolRabbitPalette.seat(entry.seat), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(PoolRabbitEventFormatter.seatName(model.names, seat: entry.seat))
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                if isTied(entry.seat) {
                                    Text(rabbitText("rabbit_result_tied", "Tied"))
                                        .font(.system(size: 10))
                                        .foregroundStyle(Theme.textSecondary)
                                        .padding(.horizontal, Theme.Inset.compact).padding(.vertical, Theme.Inset.tight)
                                        .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: 4))
                                }
                            }
                            if model.config.winMode == .chase {
                                Text(rabbitTextFormat("rabbit_result_stats", "Caught %1$d · Caught by %2$d", entry.got, entry.lost))
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                        Spacer()
                        Text("\(entry.score)")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                    }
                    .padding(.vertical, Theme.sm)
                    .accessibilityIdentifier("rabbit_history_rank_\(entry.seat)")
                }
            }
        }
        .padding(Theme.md)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityIdentifier("rabbit_history_summary")
    }

    private func rackCard(_ rack: PoolRabbitRackViewModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(rabbitTextFormat(
                    "rabbit_history_rack_title",
                    "Rack %1$d · %2$@",
                    rack.rack,
                    PoolRabbitEventFormatter.seatName(model.names, seat: rack.opener)
                ))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(PoolRabbitEventFormatter.endReasonText(rack.endReason))
                    .font(.system(size: 12))
                    .foregroundStyle(rack.finished ? Theme.primary : Theme.textSecondary)
                    .padding(.horizontal, Theme.Inset.small).padding(.vertical, Theme.Inset.tight)
                    .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: 6))
            }

            VStack(spacing: 6) {
                ForEach(0..<model.playerCount, id: \.self) { seat in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(PoolRabbitPalette.seat(seat))
                            .frame(width: 8, height: 8)
                        Text(PoolRabbitEventFormatter.seatName(model.names, seat: seat))
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        if model.config.winMode == .chase {
                            Text(rabbitTextFormat("rabbit_history_got_lost", "%1$d/%2$d", rack.got.indices.contains(seat) ? rack.got[seat] : 0, rack.lost.indices.contains(seat) ? rack.lost[seat] : 0))
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Text(rabbitTextFormat("rabbit_history_rack_score", "%d pts", rack.scores.indices.contains(seat) ? rack.scores[seat] : 0))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(minWidth: 52, alignment: .trailing)
                    }
                }
            }

            Divider()

            Text(rabbitTextFormat("rabbit_history_events", "Shot log (%d)", rack.events.count))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textSecondary)

            if rack.events.isEmpty {
                Text(rabbitText("rabbit_history_empty", "No shots recorded"))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.vertical, Theme.xs)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(rack.events.reversed().enumerated()), id: \.element.seq) { idx, event in
                        if idx > 0 { Divider() }
                        let lines = PoolRabbitEventFormatter.eventLines(event, names: model.names)
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { lineIdx, line in
                                Text(line)
                                    .font(.system(size: lineIdx == 0 ? 14 : 12, weight: lineIdx == 0 ? .medium : .regular))
                                    .foregroundStyle(lineIdx == 0 ? Theme.textPrimary : Theme.textSecondary)
                            }
                        }
                        .padding(.vertical, Theme.sm)
                        .accessibilityIdentifier("rabbit_history_event_\(event.seq)")
                    }
                }
            }
        }
        .padding(Theme.md)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityIdentifier("rabbit_history_rack_\(rack.rack)")
    }
}
