import Foundation
import RecordCore
import ScoreCore

/// 从已接受的事件生成记录与提示。手表联动时只生成提示，记录由权威快照提供。
struct NineBallRecordProjector {
    struct Output {
        var action: DetailedScoreAction?
        var toast: String?
    }

    let next: NineBallChaseState
    let playerName: (Int) -> String
    let penalty: NineBallPenaltyRecord?
    let shot: NineBallShot?
    let shotBalls: [Int]?
    let joinedPayload: [String: Any]?

    func project(
        _ event: NineBallChaseEvent, intent: NineBallChaseIntent,
        writesLocalHistory: Bool, showOpeningBreakerDialog: Bool
    ) -> Output {
        var result = Output()
        func recordLocalAction(_ action: @autoclosure () -> DetailedScoreAction) {
            if writesLocalHistory { result.action = action() }
        }
        switch event {
        case .chaseApplied(let player, let scorePlayer, let kind, let delta):
            var payload: String?
            if penalty != nil || shot != nil {
                var fields: [String: Any] = [:]
                if let item = penalty {
                    fields["penaltyAmount"] = item.amount
                    fields["penaltyReceiver"] = item.receiver.rawValue
                    fields["blackNine"] = item.blackNine
                    fields["penaltyName"] = item.name
                }
                if let shot, let object = nineBallShotObject(shot) {
                    fields["chaseShot"] = object
                }
                payload = payloadJSON(fields)
            }
            let baseSummary = penalty.map {
                "\(playerName(player)) · \($0.name)：\(playerName(scorePlayer)) \(NineBallChaseText.signedDelta(delta))"
            }
            recordLocalAction(nineBallDetailedAction(
                type: kind == .foul ? .foul : .scoreChanged,
                team: RecordTeam.allCases.indices.contains(scorePlayer)
                    ? RecordTeam.allCases[scorePlayer]
                    : nil,
                delta: delta,
                code: penalty == nil
                    ? "nine_ball_\(kind.rawValue)_actor_\(player + 1)_score_\(scorePlayer + 1)"
                    : "nine_ball_penalty_foul",
                payload: payload,
                summary: (penalty != nil || shot != nil)
                    ? appendShotSummary(baseSummary ?? "", shot: shot) : nil
            ))
        case .chaseTransferred(let player, let kind, let deltas, let payer, let continuePlayer, let roundBefore, let breakerBefore, let nextBreaker, let doubled):
            let reward = next.lastFolkReward
            let combinedDeltas = mergedDeltas(deltas, reward: reward)
            var payload = transferPayload(
                player: player, deltas: combinedDeltas, payer: payer, continuePlayer: continuePlayer,
                round: roundBefore, breaker: breakerBefore, nextBreaker: nextBreaker, doubled: doubled
            )
            if let reward { payload["chaseReward"] = reward.payload }
            if let penalty { payload["penaltyName"] = penalty.name }
            if let shot, let object = nineBallShotObject(shot) {
                payload["chaseShot"] = object
            }
            let summary = transferSummary(
                player: player, deltas: combinedDeltas, handoff: kind == .handoff, continuePlayer: continuePlayer,
                penaltyName: penalty?.name, thirdFoul: next.isTournament && kind == .foul && next.roundNumber > roundBefore,
                title: kind.chaseTitle
            )
            let finalSummary = appendShotSummary(summary, shot: shot)
            recordLocalAction(nineBallDetailedAction(
                type: kind == .foul ? .foul : (kind == .handoff ? .stateChanged : .scoreChanged),
                team: RecordTeam.allCases.indices.contains(player) ? RecordTeam.allCases[player] : nil,
                delta: combinedDeltas[player],
                code: penalty != nil ? "nine_ball_penalty_foul" : "nine_ball_\(next.isTournament ? "tournament" : "transfer")_\(kind.rawValue)",
                roundNumber: roundBefore, payload: payloadJSON(payload), summary: finalSummary
            ))
            result.toast = finalSummary
        case .shotApplied(let player, let kind, let balls, let continuePlayer, let roundBefore, let breakerBefore, let nextBreaker, let endsRound):
            let reward = kind == .pot ? next.lastFolkReward : nil
            let combinedDeltas = mergedDeltas([0, 0, 0, 0], reward: reward)
            var fields: [String: Any] = [
                "ruleVersion": next.ruleVersion,
                "playerId": player + 1,
                "actor": player,
                "chaseEventKind": kind.rawValue,
                "chaseShotBalls": balls,
                "chasePlayerDeltas": combinedDeltas,
                "deltas": combinedDeltas,
                "chaseBreakerPlayer": breakerBefore,
                "chaseNextBreakerPlayer": nextBreaker,
                "chaseEndsRound": endsRound,
                "roundNumber": roundBefore
            ]
            if let reward { fields["chaseReward"] = reward.payload }
            if let continuePlayer { fields["chaseContinuePlayer"] = continuePlayer }
            if let joinedPayload { fields["chaseJoinedPot"] = joinedPayload }
            let summary: String
            switch kind {
            case .pot:
                summary = String(format: nineBallText("nine_ball_shot_summary_pot", "进球 %@"), balls.map(String.init).joined(separator: ", "))
            case .miss:
                summary = nineBallText("nine_ball_shot_summary_miss", "未进换人")
            default:
                summary = String(format: nineBallText("nine_ball_shot_summary_correct", "改为 %@ 击球"), playerName(continuePlayer ?? player))
            }
            recordLocalAction(nineBallDetailedAction(
                type: kind == .pot ? .scoreChanged : .stateChanged,
                team: RecordTeam.allCases.indices.contains(player) ? RecordTeam.allCases[player] : nil,
                delta: reward?.delta(for: player) ?? 0,
                code: "nine_ball_shot_\(kind.rawValue)",
                roundNumber: roundBefore,
                payload: payloadJSON(fields),
                summary: summary
            ))
            // A potted ball is already marked on the rail, including its owner.
            if kind != .pot { result.toast = summary }
        case .shotTransferred(let player, let kind, let deltas, let payer, let continuePlayer, let roundBefore, let breakerBefore, let nextBreaker, let endsRound, let penaltyName, let doubled):
            let effectiveBalls: [Int]? = shotBalls.map { kind == .foul && !endsRound ? $0.filter { $0 != 9 } : $0 }
            let reward = next.lastFolkReward
            let combinedDeltas = mergedDeltas(deltas, reward: reward)
            var fields = transferPayload(
                player: player, deltas: combinedDeltas, payer: payer, continuePlayer: continuePlayer,
                round: roundBefore, breaker: breakerBefore, nextBreaker: nextBreaker, doubled: doubled
            )
            if let reward { fields["chaseReward"] = reward.payload }
            fields["playerId"] = player + 1
            fields["chaseEventKind"] = kind.rawValue
            fields["chaseBreakerPlayer"] = breakerBefore
            fields["chaseNextBreakerPlayer"] = nextBreaker
            fields["chaseEndsRound"] = endsRound
            if let effectiveBalls { fields["chaseShotBalls"] = effectiveBalls }
            let resolvedPenaltyName = penaltyName ?? penalty?.name
            if let resolvedPenaltyName {
                fields["chasePenaltyName"] = resolvedPenaltyName
                fields["penaltyName"] = resolvedPenaltyName
            }
            if let joinedPayload { fields["chaseJoinedPot"] = joinedPayload }
            let summary = transferSummary(
                player: player, deltas: combinedDeltas, handoff: kind == .handoff, continuePlayer: continuePlayer,
                penaltyName: resolvedPenaltyName, thirdFoul: next.isTournament && kind == .foul && next.roundNumber > roundBefore,
                title: NineBallShotStrings.kindTitle(kind)
            )
            recordLocalAction(nineBallDetailedAction(
                type: kind == .foul ? .foul : (kind == .handoff ? .stateChanged : .scoreChanged),
                team: RecordTeam.allCases.indices.contains(player) ? RecordTeam.allCases[player] : nil,
                delta: combinedDeltas[player],
                code: resolvedPenaltyName != nil && kind == .foul
                    ? "nine_ball_penalty_foul"
                    : "nine_ball_\(next.isTournament ? "tournament" : "transfer")_\(kind.rawValue)",
                roundNumber: roundBefore,
                payload: payloadJSON(fields),
                summary: summary
            ))
            result.toast = summary
        case .breakerChanged(let player):
            let summary = String.localizedStringWithFormat(
                NSLocalizedString("nine_ball_breaker_changed_format", value: "本局改为%@开球", comment: ""), playerName(player)
            )
            recordLocalAction(nineBallDetailedAction(
                type: .stateChanged, code: "nine_ball_breaker_changed",
                roundNumber: next.roundNumber, payload: nineBallShotPayloadString(shot), summary: summary
            ))
            if !showOpeningBreakerDialog {
                result.toast = summary
            }
        case .sidesExchanged:
            recordLocalAction(nineBallDetailedAction(type: .sideChanged, code: "exchange_side"))
        case .totalsAdjusted:
            let type: DetailedScoreActionType
            if case .resetScores = intent { type = .reset } else { type = .stateChanged }
            recordLocalAction(nineBallDetailedAction(type: type, code: type == .reset ? "reset" : "nine_ball_edit"))
        case .matchFinished:
            recordLocalAction(nineBallDetailedAction(type: .matchFinished, code: "finish"))
        case .folkRewardApplied(let player, let ball, let points, let deltas):
            let reward = next.lastFolkReward ?? NineBallFolkReward(balls: [ball], deltas: deltas)
            let payload: [String: Any] = [
                "playerId": player + 1,
                "actor": player,
                "deltas": deltas,
                "chasePlayerDeltas": deltas,
                "chaseReward": reward.payload,
                "roundNumber": next.roundNumber
            ]
            let summary = folkRewardSummary(reward)
            recordLocalAction(nineBallDetailedAction(
                type: .scoreChanged,
                team: RecordTeam.allCases.indices.contains(player) ? RecordTeam.allCases[player] : nil,
                delta: points,
                code: "nine_ball_reward",
                roundNumber: next.roundNumber,
                payload: payloadJSON(payload),
                summary: summary
            ))
            result.toast = summary
        }
        return result
    }

    private func mergedDeltas(_ deltas: [Int], reward: NineBallFolkReward?) -> [Int] {
        var combined = Array((deltas + Array(repeating: 0, count: 4)).prefix(4))
        if let reward {
            for index in 0..<4 { combined[index] += reward.deltas[index] }
        }
        return combined
    }

    private func folkRewardSummary(_ reward: NineBallFolkReward) -> String {
        let rules = next.activeFolkRules
        let detail = reward.balls.map { ball -> String in
            let points = rules?.point(for: ball) ?? 0
            return points > 0 ? "\(ball) +\(points)" : "\(ball)"
        }.joined(separator: "、")
        return String(
            format: NSLocalizedString("nine_ball_folk_reward_summary_format", value: "指定球 %@", comment: ""),
            detail
        )
    }

    // 旧记录使用短字段名，逐杆回放使用 chase 前缀。两种转分事件都要保留两套字段。
    private func transferPayload(
        player: Int, deltas: [Int], payer: Int?, continuePlayer: Int?,
        round: Int, breaker: Int, nextBreaker: Int, doubled: Bool?
    ) -> [String: Any] {
        var fields: [String: Any] = [
            "ruleVersion": next.ruleVersion, "actor": player, "deltas": deltas,
            "chasePlayerDeltas": deltas, "chaseHandoffDoubled": doubled == true,
            "roundNumber": round, "breakerBefore": breaker, "nextBreaker": nextBreaker
        ]
        if let payer {
            fields["payer"] = payer
            fields["chasePayerPlayer"] = payer
        }
        if let continuePlayer {
            fields["continuePlayer"] = continuePlayer
            fields["chaseContinuePlayer"] = continuePlayer
        }
        if let penalty {
            fields["penaltyAmount"] = penalty.amount
            fields["penaltyReceiver"] = penalty.receiver.rawValue
            fields["blackNine"] = penalty.blackNine
            if penalty.blackGold { fields["blackGold"] = true }
            if penalty.endRack { fields["endRack"] = true }
        }
        return fields
    }

    private func transferSummary(
        player: Int, deltas: [Int], handoff: Bool, continuePlayer: Int?,
        penaltyName: String?, thirdFoul: Bool, title: String
    ) -> String {
        if handoff, let continuePlayer {
            return String.localizedStringWithFormat(
                NSLocalizedString("nine_ball_handoff_summary_format", value: "%1$@让杆，%2$@继续击球", comment: ""),
                playerName(player), playerName(continuePlayer)
            )
        }
        let changes = (0..<next.playerCount).filter { deltas[$0] != 0 }
            .map { "\(playerName($0)) \(NineBallChaseText.signedDelta(deltas[$0]))" }.joined(separator: " · ")
        let label = penaltyName ?? (thirdFoul ? nineBallText("nine_ball_third_foul", "Third-foul loss") : title)
        return "\(playerName(player)) · \(label)：\(changes)"
    }

    private func payloadJSON(_ fields: [String: Any]) -> String? {
        (try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) }
    }

    private func nineBallShotObject(_ shot: NineBallShot) -> Any? {
        guard let data = try? JSONEncoder().encode(shot) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private func nineBallShotPayloadString(_ shot: NineBallShot?) -> String? {
        guard let shot, let object = nineBallShotObject(shot) else { return nil }
        return payloadJSON(["chaseShot": object])
    }

    private func appendShotSummary(_ summary: String, shot: NineBallShot?) -> String {
        guard let shot else { return summary }
        let detail = NineBallShotStrings.summary(shot, name: playerName)
        return summary.isEmpty ? detail : "\(summary) · \(detail)"
    }

    private func nineBallDetailedAction(
        type: DetailedScoreActionType,
        team: RecordTeam? = nil,
        delta: Int? = nil,
        code: String,
        roundNumber: Int? = nil,
        payload: String? = nil,
        summary: String? = nil
    ) -> DetailedScoreAction {
        let participants = (0..<next.playerCount).map { index in
            ParticipantScoreSnapshot(
                id: "player_\(index + 1)",
                name: playerName(index),
                score: next.playerPoints[index],
                role: next.playerCounts[index].map(String.init).joined(separator: ",")
            )
        }
        return DetailedScoreAction(
            type: type,
            epochMilliseconds: ReducerScoreboardRecordPersistence.nowMilliseconds(),
            team: team,
            scores: Array(next.playerPoints.prefix(next.playerCount)),
            roundNumber: roundNumber,
            scoreChange: delta,
            participants: participants,
            operationCode: code,
            operationPayload: payload,
            summary: summary
        )
    }
}
