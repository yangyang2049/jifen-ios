import Foundation
import PersistenceCore
import RecordCore
import ScoreCore
import SwiftUI

// MARK: - Localization

func rabbitText(_ key: String, _ fallback: String) -> String {
    NSLocalizedString(key, value: fallback, comment: "")
}

func rabbitTextFormat(_ key: String, _ fallback: String, _ args: CVarArg...) -> String {
    let format = NSLocalizedString(key, value: fallback, comment: "")
        .replacingOccurrences(of: #"%([0-9]+\$)?s"#, with: "%$1@", options: .regularExpression)
    return String(format: format, arguments: args)
}

// MARK: - Palette

extension PoolRabbitPalette {
    static let keyRows: [[Int]] = [
        [1, 2, 3, 4, 5],
        [6, 7, 8, 9, 10],
        [11, 12, 13, 14, 15]
    ]

    static func seat(_ index: Int) -> Color {
        Color(hex: PoolRabbit.seatColorHex(index))
    }
}

// MARK: - Event & label formatting (mirrors PoolRabbitText.ts)

enum PoolRabbitEventFormatter {
    static func seatName(_ names: [String], seat: Int) -> String {
        if names.indices.contains(seat) {
            let trimmed = names[seat].trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let duplicate = names.indices.contains { $0 != seat && names[$0].trimmingCharacters(in: .whitespacesAndNewlines) == trimmed }
                return duplicate ? "\(trimmed) · \(seat + 1)" : trimmed
            }
        }
        return rabbitTextFormat("rabbit_player_placeholder", "Player %d", seat + 1)
    }

    static func ballList(_ balls: [Int], separator: String? = nil) -> String {
        let sep = separator ?? rabbitText("trio_name_sep", ", ")
        return balls.map(String.init).joined(separator: sep)
    }

    static func foulReasonText(_ reason: RabbitFoulReason) -> String {
        switch reason {
        case .scratch: return rabbitText("rabbit_foul_reason_scratch", "Scratch")
        case .noHit: return rabbitText("rabbit_foul_reason_no_hit", "No contact")
        case .offTable: return rabbitText("rabbit_foul_reason_off_table", "Ball off table")
        case .touch: return rabbitText("rabbit_foul_reason_touch", "Touched ball")
        case .none: return ""
        }
    }

    static func endReasonText(_ reason: RabbitRackEndReason) -> String {
        switch reason {
        case .cleared: return rabbitText("rabbit_end_reason_cleared", "Table cleared")
        case .ownCleared: return rabbitText("rabbit_end_reason_own_cleared", "Cleared hand")
        case .sweep: return rabbitText("rabbit_end_reason_sweep", "Cleared in one visit")
        case .missSettle: return rabbitText("rabbit_end_reason_miss_settle", "Settled on miss")
        case .early: return rabbitText("rabbit_end_reason_early", "Settled early")
        case .none: return rabbitText("rabbit_end_reason_none", "In progress")
        }
    }

    static func eventLines(_ event: RabbitEvent, names: [String]) -> [String] {
        let shooter = seatName(names, seat: event.shooter)
        let sep = rabbitText("trio_name_sep", ", ")
        let header: String
        var summary: [String] = []

        switch event.kind {
        case .pot:
            let ballText = ballList(event.balls, separator: sep)
            header = event.wrong
                ? rabbitTextFormat("rabbit_log_pot_wrong", "%1$@ potted wrong ball %2$@", shooter, ballText)
                : rabbitTextFormat("rabbit_log_pot", "%1$@ potted %2$@", shooter, ballText)
            if !event.captures.isEmpty {
                let parts = event.captures.map { "\(seatName(names, seat: $0.seat)) \($0.ball)" }
                summary.append(parts.joined(separator: sep))
            }
            if event.clearedOwn && !event.finished && !event.ownBalls.isEmpty {
                summary.append(rabbitText("rabbit_log_clean_stage", "Hand cleared · Rabbit stage"))
            }
        case .foul:
            let reason = foulReasonText(event.foulReason)
            header = reason.isEmpty
                ? rabbitTextFormat("rabbit_log_foul", "%1$@ fouled", shooter)
                : rabbitTextFormat("rabbit_log_foul_with_reason", "%1$@ fouled (%2$@)", shooter, reason)
            if !event.balls.isEmpty && !event.flips.isEmpty {
                let flipped = event.flips.flatMap(\.balls).sorted()
                if !flipped.isEmpty {
                    summary.append(rabbitTextFormat("rabbit_log_foul_potted", "Potted %1$@", ballList(flipped, separator: sep)))
                }
            }
        case .miss:
            header = rabbitTextFormat("rabbit_log_miss", "%1$@ missed", shooter)
        }

        if event.scored > 0 {
            summary.append("\(shooter) +\(event.scored)")
        }
        for (seat, points) in event.deducted.enumerated() where points > 0 {
            summary.append("\(seatName(names, seat: seat)) −\(points)")
        }
        if !event.spotBack.isEmpty {
            summary.append(rabbitTextFormat("rabbit_log_spot_back", "Spotted back %1$@", ballList(event.spotBack, separator: sep)))
        }
        if event.penalty == "pay" {
            summary.append(rabbitText("rabbit_wrong_pay", "Spot back 1 own ball"))
        } else if event.penaltyCard > 0 {
            summary.append(rabbitText("rabbit_pen_card", "Penalty card (-1)"))
        } else if event.penalty == "skip" {
            summary.append(rabbitText("rabbit_status_skip", "Skip next turn"))
        }
        if !event.skipped.isEmpty {
            let skippedNames = event.skipped.map { seatName(names, seat: $0) }.joined(separator: sep)
            summary.append(rabbitTextFormat("rabbit_log_skipped", "Skipped %1$@", skippedNames))
        }

        if event.finished {
            if event.winner >= 0 {
                let wName = seatName(names, seat: event.winner)
                summary.append(
                    event.endReason == .sweep
                        ? rabbitTextFormat("rabbit_log_one_shot_all", "%1$@ swept the rack", wName)
                        : rabbitTextFormat("rabbit_log_winner", "%1$@ wins", wName)
                )
            } else {
                summary.append(endReasonText(event.endReason))
            }
        } else if event.turnAfter == event.shooter {
            summary.append(rabbitTextFormat("rabbit_log_stay", "%1$@ continues", shooter))
        } else if event.freeBallSeat == event.turnAfter && event.freeBallSeat >= 0 {
            summary.append(rabbitTextFormat("rabbit_log_switch_free_ball", "%1$@ ball in hand", seatName(names, seat: event.turnAfter)))
        } else {
            summary.append(rabbitTextFormat("rabbit_log_switch", "%1$@ up", seatName(names, seat: event.turnAfter)))
        }

        return summary.isEmpty ? [header] : [header, summary.joined(separator: " · ")]
    }
}

// MARK: - Persistence & routing support

struct PoolRabbitRecordExtra: Codable {
    var rulesVersion: Int
    var playerCount: Int
    var config: RabbitConfig
    var snapshot: String
    var rack: Int
    var totalRacks: Int
    var endedReason: RabbitRackEndReason
    var winnerPlayerIds: [Int]
}

enum PoolRabbitRouting {
    static func isRabbit(setupResult: SportsSetupResult?, resumeSessionId: String?) -> Bool {
        if let setupResult {
            if setupResult.billiardsMode == "rabbit" || setupResult.rabbitConfig != nil { return true }
        }
        guard let resumeSessionId else { return false }
        if let session = ManualResumeSessionStore.load(recordID: resumeSessionId) {
            if session.extraData?["rabbit"] != nil { return true }
            if let data = session.stateSnapshot,
               let text = String(data: data, encoding: .utf8),
               PoolRabbit.parseState(text) != nil {
                return true
            }
        }
        return false
    }
}

enum PoolRabbitRecordSupport {
    static func resolveNames(_ raw: [String], count: Int) -> [String] {
        let n = PoolRabbit.normalizePlayerCount(count)
        return (0..<n).map { i in
            let trimmed = raw.indices.contains(i) ? raw[i].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            return trimmed.isEmpty ? rabbitTextFormat("rabbit_player_placeholder", "Player %d", i + 1) : trimmed
        }
    }

    static func isRabbit(record: ScoreboardRecord) -> Bool {
        record.gameType == .eightBall && record.extraData?["rabbit"] != nil
    }

    static func emptyDraftCleanupNeeded(state: RabbitState) -> Bool {
        !PoolRabbit.hasProgress(state)
    }

    static func makeRecord(
        state: RabbitState,
        startedAt: Date,
        endedAt: Date?,
        note: String?
    ) -> ScoreboardRecord {
        let n = state.config.playerCount
        let matchFinished = PoolRabbit.matchFinished(state) || endedAt != nil
        let totals = PoolRabbit.cumulativeScores(state)
        let resume = PoolRabbit.serializeState(state, forResume: !matchFinished) ?? ""

        let best = totals.max() ?? 0
        let winnerPlayerIds = (0..<n).compactMap { totals[$0] == best ? ($0 + 1) : nil }
        let players: [[String: Any]] = (0..<n).map { i in
            ["playerId": i + 1, "name": PoolRabbitEventFormatter.seatName(state.names, seat: i), "finalScore": totals[i]]
        }

        let isEndedEarly = matchFinished && (state.endReason == .early || !PoolRabbit.matchFinished(state))
        let resolvedWinnerIds = (matchFinished && !isEndedEarly) ? winnerPlayerIds : []

        let extraPayload = PoolRabbitRecordExtra(
            rulesVersion: state.version,
            playerCount: n,
            config: state.config,
            snapshot: resume,
            rack: state.rack,
            totalRacks: state.totalRacks,
            endedReason: matchFinished ? (isEndedEarly ? .early : state.endReason) : .none,
            winnerPlayerIds: resolvedWinnerIds
        )

        var extraData: [String: AnyCodable] = [
            "billiardsMode": AnyCodable("rabbit"),
            "playerCount": AnyCodable(n),
            "players": AnyCodable(players),
            "winnerPlayerIds": AnyCodable(resolvedWinnerIds),
            // 提前结束兼顾两种路径：单局/决胜局按 endReason == .early，
            // 多局赛正常打完非决胜局后主动结束整场按 !matchFinished(state)。
            "endedEarly": AnyCodable(isEndedEarly)
        ]
        if let extraValue = ThreePoolRulesCodec.anyCodable(extraPayload) {
            extraData["rabbit"] = extraValue
        }

        var winner: String?
        var winnerIdentity: ScoreboardWinnerIdentity?
        if !isEndedEarly, PoolRabbit.matchFinished(state), winnerPlayerIds.count == 1 {
            winnerIdentity = .participant(index: winnerPlayerIds[0] - 1)
            winner = winnerIdentity?.legacyToken
        }

        let end = endedAt ?? (matchFinished && state.endedAt > 0
            ? Date(timeIntervalSince1970: Double(state.endedAt) / 1000)
            : startedAt)

        // 动作时间线用于有效时长分段（PlaySessionRecordPreparer 依赖带时间戳的进度动作），
        // 之前落盘 actions 为空导致超过 10 分钟的退后台区间无法扣除。
        let eventTimes: [Int64] = (state.racks.flatMap { $0.events } + state.events)
            .map(\.at)
            .filter { $0 > 0 }
            .sorted()
        let actions: [String] = eventTimes.enumerated().map { index, at in
            "\(at)|snapshot|rabbit_play_\(index)|"
        }

        return ScoreboardRecord(
            id: state.id,
            gameType: .eightBall,
            startTime: startedAt,
            endTime: matchFinished ? end : nil,
            duration: max(0, end.timeIntervalSince(startedAt)),
            team1Name: PoolRabbitEventFormatter.seatName(state.names, seat: 0),
            team2Name: PoolRabbitEventFormatter.seatName(state.names, seat: 1),
            team1FinalScore: totals.indices.contains(0) ? totals[0] : 0,
            team2FinalScore: totals.indices.contains(1) ? totals[1] : 0,
            team1SetScore: nil,
            team2SetScore: nil,
            winner: winner,
            winnerIdentity: winnerIdentity,
            actions: actions,
            detailedActions: nil,
            setResults: nil,
            totalScoreChanges: state.racks.reduce(state.events.count) { $0 + $1.events.count },
            extraData: extraData,
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: AnyCodable(ScoreCore.GameType.eightBall.rawValue)
            ],
            stateSnapshot: resume.data(using: .utf8),
            note: note,
            status: matchFinished ? .finished : .draft
        )
    }

    static func restoreFromResume(
        recordID: String,
        extraData: [String: AnyCodable]?,
        stateSnapshot: Data?
    ) -> RabbitState? {
        if let stateSnapshot,
           let text = String(data: stateSnapshot, encoding: .utf8),
           var parsed = PoolRabbit.parseState(text) {
            if parsed.id.isEmpty { parsed.id = recordID }
            return parsed
        }
        if let extraData,
           let extra = ThreePoolRulesCodec.fromExtraData(PoolRabbitRecordExtra.self, extra: extraData, key: "rabbit"),
           var parsed = PoolRabbit.parseState(extra.snapshot) {
            if parsed.id.isEmpty { parsed.id = recordID }
            return parsed
        }
        return nil
    }

    static func restoreState(record: ScoreboardRecord) -> RabbitState? {
        guard isRabbit(record: record) else { return nil }
        return restoreFromResume(recordID: record.id, extraData: record.extraData, stateSnapshot: record.stateSnapshot)
    }

    static func recordExtra(record: ScoreboardRecord) -> PoolRabbitRecordExtra? {
        guard let extraData = record.extraData else { return nil }
        return ThreePoolRulesCodec.fromExtraData(PoolRabbitRecordExtra.self, extra: extraData, key: "rabbit")
    }

    static func displayName(extraData: [String: AnyCodable]?) -> String? {
        guard let extraData, extraData["rabbit"] != nil else { return nil }
        let title = rabbitText("rabbit_mode_title", "Rabbit")
        if let extra = ThreePoolRulesCodec.fromExtraData(PoolRabbitRecordExtra.self, extra: extraData, key: "rabbit") {
            return "\(title) · \(extra.playerCount)P"
        }
        return title
    }
}
