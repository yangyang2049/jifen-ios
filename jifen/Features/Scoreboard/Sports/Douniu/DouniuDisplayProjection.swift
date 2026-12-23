import Foundation

/// 斗牛计分区与丰富投屏状态（外接屏 / 云投屏协议）之间的桥接。
/// 只负责字段投影，不持有会话状态。
enum DouniuDisplayProjection {
    static func sportFields(from state: DouniuState, showMatchTime: Bool) -> [String: ScoreboardDisplayValue] {
        let endMs: Int64 = state.finished ? max(state.endedAt, state.lastActionAt) : -1
        return [
            "douniuMode": .string(state.config.mode.rawValue),
            "douniuTarget": .integer(state.config.target),
            "douniuAttacker": .integer(state.attackerId),
            "douniuDefender": .integer(state.defenderId),
            "douniuQueue": .integers(state.queue),
            "douniuBallCount": .integer(state.events.count),
            "douniuStart": .integer(Int(state.startedAt)),
            "douniuEnd": .integer(Int(endMs)),
            "douniuWinner": .integer(state.winnerId),
            "douniuShowTime": .boolean(showMatchTime)
        ]
    }

    static func displayPlayers(from state: DouniuState) -> [ScoreboardDisplayPlayer] {
        state.players.enumerated().map { index, player in
            ScoreboardDisplayPlayer(
                id: "player_\(player.id)",
                name: player.name,
                score: player.score,
                teamID: nil,
                slot: nil,
                order: index,
                color: DouniuRules.colorHex(for: player.id),
                isServer: player.id == state.attackerId,
                rank: nil
            )
        }
    }

    static func model(from state: ScoreboardDisplayState) -> DouniuProjectionModel {
        let seats = (state.players ?? []).sorted { left, right in
            if left.order != right.order { return left.order < right.order }
            return left.id < right.id
        }
        let teams = state.teams.sorted { $0.order < $1.order }
        let names = seats.isEmpty ? teams.map(\.name) : seats.map(\.name)
        let scores = seats.isEmpty ? teams.map(\.score) : seats.map { $0.score ?? 0 }
        let queue: [Int] = {
            if case .integers(let values)? = state.sportState?["douniuQueue"] { return values }
            if let raw = state.sportString("douniuQueue") {
                return raw.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            }
            return []
        }()
        let start = state.sportInt("douniuStart") ?? 0
        let end = state.sportInt("douniuEnd") ?? -1
        let winner = state.sportInt("douniuWinner") ?? 0
        let ballCount = state.sportInt("douniuBallCount") ?? 0
        let attacker = state.sportInt("douniuAttacker") ?? 1
        let defender = state.sportInt("douniuDefender") ?? 2
        let target = state.sportInt("douniuTarget") ?? 15
        let wheel = state.sportString("douniuMode") == DouniuMode.wheel.rawValue
        let showTime: Bool = {
            if case .boolean(let value)? = state.sportState?["douniuShowTime"] { return value }
            return false
        }()
        return DouniuProjectionModel(
            names: names,
            scores: scores,
            wheel: wheel,
            target: target,
            attacker: attacker,
            defender: defender,
            queue: queue,
            ballCount: ballCount,
            start: Int64(start),
            end: Int64(end),
            winner: winner,
            showTime: showTime
        )
    }

    static func title(for state: DouniuState) -> String {
        if state.config.mode == .wheel {
            return String(
                format: NSLocalizedString("douniu_record_title_wheel", value: "斗牛 · %d 人车轮战", comment: "Douniu wheel record title"),
                state.config.playerCount
            )
        }
        return NSLocalizedString("douniu_record_title_duel", value: "斗牛 · 1V1", comment: "Douniu duel record title")
    }
}