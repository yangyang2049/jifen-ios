import Foundation

// MARK: - Douniu pure rule engine
//
// Value-type port of the HarmonyOS `DouniuRules.ts` engine. Every operation
// returns a new state and never mutates its input. The event list is the single
// source of truth: undo drops the last event and replays from scratch.

extension DouniuRules {
    static let rulesVersion = 1
    static let maxPlayers = 4
    static let colors: [String] = ["#C62828", "#007AFF", "#128653", "#D97706"]
    static let duelTargets: [Int] = [5, 7, 11, 15, 21]
    static let wheelTargets: [Int] = [5, 7, 11]
    static let duelDefaultTarget = 15
    static let wheelDefaultTarget = 7

    // MARK: Configuration

    static func scoringValues(_ system: DouniuScoringSystem) -> [Int] {
        system == .twoThree ? [2, 3] : [1, 2]
    }

    static func colorHex(for playerId: Int) -> String {
        let index = max(0, min(colors.count - 1, playerId - 1))
        return colors[index]
    }

    static func targetPresets(mode: DouniuMode) -> [Int] {
        mode == .wheel ? wheelTargets : duelTargets
    }

    static func defaultTarget(mode: DouniuMode) -> Int {
        mode == .wheel ? wheelDefaultTarget : duelDefaultTarget
    }

    static func normalizeMode(_ raw: String?) -> DouniuMode {
        raw == DouniuMode.wheel.rawValue ? .wheel : .duel
    }

    static func normalizeScoringSystem(_ raw: String?) -> DouniuScoringSystem {
        raw == DouniuScoringSystem.twoThree.rawValue ? .twoThree : .oneTwo
    }

    static func normalizePlayerCount(mode: DouniuMode, raw: Int?) -> Int {
        if mode == .duel { return 2 }
        return raw == 4 ? 4 : 3
    }

    static func normalizeTarget(mode: DouniuMode, raw: Int?) -> Int {
        guard let raw, raw > 0 else { return defaultTarget(mode: mode) }
        return max(1, min(999, raw))
    }

    static func normalizeConfig(_ config: DouniuConfig) -> DouniuConfig {
        let mode = normalizeMode(config.mode.rawValue)
        return DouniuConfig(
            mode: mode,
            playerCount: normalizePlayerCount(mode: mode, raw: config.playerCount),
            target: normalizeTarget(mode: mode, raw: config.target),
            scoringSystem: normalizeScoringSystem(config.scoringSystem.rawValue)
        )
    }

    static func playerCount(config: DouniuConfig) -> Int {
        config.mode == .duel ? 2 : config.playerCount
    }

    /// Trimmed seat names padded with the same `#N` fallback the HOS engine uses.
    static func normalizedNames(_ names: [String], count: Int) -> [String] {
        (0..<count).map { index in
            let raw = index < names.count ? names[index] : ""
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "#\(index + 1)" : trimmed
        }
    }

    // MARK: State lifecycle

    static func createState(config: DouniuConfig, names: [String], now: Int64, id: String = "") -> DouniuState {
        let normalized = normalizeConfig(config)
        let count = playerCount(config: normalized)
        let safeNames = normalizedNames(names, count: count)
        let players = (0..<count).map { index in
            DouniuPlayerState(
                id: index + 1,
                name: safeNames[index],
                score: 0,
                makes: 0,
                misses: 0,
                stops: 0,
                pointsByValue: [0, 0]
            )
        }
        let queue: [Int] = normalized.mode == .wheel
            ? (3...max(3, count)).filter { $0 <= count }
            : []
        return DouniuState(
            version: rulesVersion,
            id: id,
            config: normalized,
            players: players,
            attackerId: 1,
            defenderId: 2,
            queue: queue,
            finished: false,
            winnerId: 0,
            endReason: .none,
            events: [],
            startedAt: now,
            endedAt: 0,
            lastActionAt: now
        )
    }

    static func cloneState(_ state: DouniuState) -> DouniuState {
        var copy = state
        copy.players = state.players.map { player in
            var cloned = player
            if cloned.pointsByValue.count < 2 {
                cloned.pointsByValue += Array(repeating: 0, count: 2 - cloned.pointsByValue.count)
            } else if cloned.pointsByValue.count > 2 {
                cloned.pointsByValue = Array(cloned.pointsByValue.prefix(2))
            }
            return cloned
        }
        copy.queue = state.queue
        copy.events = state.events
        return copy
    }

    // MARK: Queries

    private static func validPlayer(_ state: DouniuState, _ playerId: Int) -> Bool {
        playerId >= 1 && playerId <= state.players.count
    }

    static func canScore(state: DouniuState, actorId: Int, valueIndex: Int) -> Bool {
        if state.finished || !validPlayer(state, actorId) { return false }
        if valueIndex != 0 && valueIndex != 1 { return false }
        if state.config.mode == .wheel {
            return actorId == state.attackerId
        }
        return true
    }

    static func canMiss(state: DouniuState, actorId: Int) -> Bool {
        if state.finished || state.config.mode != .wheel || !validPlayer(state, actorId) {
            return false
        }
        return actorId == state.attackerId
    }

    static func hasProgress(_ state: DouniuState) -> Bool {
        !state.events.isEmpty || state.finished
    }

    static func canUndo(_ state: DouniuState) -> Bool {
        if state.events.isEmpty { return false }
        return !(state.finished && state.endReason == .early)
    }

    // MARK: Actions

    static func score(state: DouniuState, actorId: Int, valueIndex: Int, now: Int64) -> DouniuState? {
        guard canScore(state: state, actorId: actorId, valueIndex: valueIndex) else { return nil }
        var next = cloneState(state)
        let values = scoringValues(next.config.scoringSystem)
        let points = values[valueIndex]
        let index = actorId - 1
        let defenderId = next.defenderId
        let attackerBefore = next.attackerId
        let defenderBefore = next.defenderId
        let queueBefore = next.queue

        next.players[index].score += points
        next.players[index].makes += 1
        next.players[index].pointsByValue[valueIndex] += 1

        let reached = next.players[index].score >= next.config.target
        var rotation: DouniuRotationKind = .none
        var winnerId = 0
        var endReason: DouniuEndReason = .none

        if reached {
            next.finished = true
            next.endedAt = now
            next.winnerId = actorId
            next.endReason = .natural
            winnerId = actorId
            endReason = .natural
            // Final basket never previews the next rotation: attacker / defender /
            // queue stay where they were before the shot.
        } else if next.config.mode == .wheel {
            rotation = .stay
            if let first = next.queue.first {
                next.defenderId = first
                next.queue = Array(next.queue.dropFirst()) + [defenderBefore]
            }
            next.attackerId = actorId
        }

        next.lastActionAt = now
        let event = DouniuEvent(
            seq: next.events.count,
            at: now,
            kind: .score,
            actorId: actorId,
            defenderId: defenderId,
            points: points,
            valueIndex: valueIndex,
            attackerBefore: attackerBefore,
            defenderBefore: defenderBefore,
            queueBefore: queueBefore,
            attackerAfter: next.attackerId,
            defenderAfter: next.defenderId,
            queueAfter: next.queue,
            scoresAfter: next.players.map(\.score),
            rotation: rotation,
            finished: next.finished,
            winnerId: winnerId,
            endReason: endReason
        )
        next.events.append(event)
        return next
    }

    static func miss(state: DouniuState, actorId: Int, now: Int64) -> DouniuState? {
        guard canMiss(state: state, actorId: actorId) else { return nil }
        var next = cloneState(state)
        let attackerBefore = next.attackerId
        let defenderBefore = next.defenderId
        let queueBefore = next.queue
        next.players[actorId - 1].misses += 1
        next.players[defenderBefore - 1].stops += 1

        // A successful defensive stop only swaps possession; all scores stay put.
        next.attackerId = defenderBefore
        if let first = queueBefore.first {
            next.defenderId = first
            next.queue = Array(queueBefore.dropFirst()) + [attackerBefore]
        } else {
            next.defenderId = attackerBefore
            next.queue = []
        }
        next.lastActionAt = now

        let event = DouniuEvent(
            seq: next.events.count,
            at: now,
            kind: .miss,
            actorId: actorId,
            defenderId: defenderBefore,
            points: 0,
            valueIndex: -1,
            attackerBefore: attackerBefore,
            defenderBefore: defenderBefore,
            queueBefore: queueBefore,
            attackerAfter: next.attackerId,
            defenderAfter: next.defenderId,
            queueAfter: next.queue,
            scoresAfter: next.players.map(\.score),
            rotation: .turn,
            finished: false,
            winnerId: 0,
            endReason: .none
        )
        next.events.append(event)
        return next
    }

    static func undo(state: DouniuState) -> DouniuState? {
        guard !state.events.isEmpty else { return nil }
        if state.finished && state.endReason == .early { return nil }
        let names = state.players.map(\.name)
        return replay(
            config: state.config,
            names: names,
            startedAt: state.startedAt,
            events: Array(state.events.dropLast()),
            id: state.id
        )
    }

    static func finishEarly(state: DouniuState, now: Int64) -> DouniuState? {
        if state.finished || state.events.isEmpty { return nil }
        var next = cloneState(state)
        next.finished = true
        next.winnerId = 0
        next.endReason = .early
        next.endedAt = now
        next.lastActionAt = now
        return next
    }

    static func replay(
        config: DouniuConfig,
        names: [String],
        startedAt: Int64,
        events: [DouniuEvent],
        id: String = ""
    ) -> DouniuState? {
        var state = createState(config: config, names: names, now: startedAt, id: id)
        for event in events {
            let next: DouniuState?
            if event.kind == .miss {
                next = miss(state: state, actorId: event.actorId, now: event.at)
            } else {
                next = score(state: state, actorId: event.actorId, valueIndex: event.valueIndex, now: event.at)
            }
            guard let next else { return nil }
            state = next
        }
        return state
    }

    // MARK: Ranking / views

    static func ranking(_ state: DouniuState) -> [DouniuRankEntry] {
        let sorted = state.players.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.id < rhs.id
        }
        var entries: [DouniuRankEntry] = []
        var lastScore: Int?
        var lastRank = 0
        for (index, player) in sorted.enumerated() {
            let rank = index > 0 && player.score == lastScore ? lastRank : index + 1
            lastScore = player.score
            lastRank = rank
            entries.append(
                DouniuRankEntry(
                    playerId: player.id,
                    name: player.name,
                    score: player.score,
                    rank: rank,
                    isWinner: state.finished && state.endReason == .natural && state.winnerId == player.id
                )
            )
        }
        return entries
    }

    static func playerViews(_ state: DouniuState) -> [DouniuPlayerView] {
        var rankByPlayer: [Int: DouniuRankEntry] = [:]
        for entry in ranking(state) {
            rankByPlayer[entry.playerId] = entry
        }
        return state.players.map { player in
            let role: DouniuRole
            if state.config.mode == .duel {
                role = player.id == state.attackerId ? .attack : .defense
            } else if player.id == state.attackerId {
                role = .attack
            } else if player.id == state.defenderId {
                role = .defense
            } else {
                role = .bench
            }
            let entry = rankByPlayer[player.id]
            return DouniuPlayerView(
                id: player.id,
                name: player.name,
                score: player.score,
                makes: player.makes,
                misses: player.misses,
                stops: player.stops,
                pointsByValue: player.pointsByValue,
                color: colorHex(for: player.id),
                role: role,
                rank: entry?.rank ?? player.id,
                isWinner: state.finished && state.endReason == .natural && state.winnerId == player.id
            )
        }
    }

    // MARK: Serialization

    static func serializeState(_ state: DouniuState) -> String {
        let encoder = JSONEncoder()
        // Deterministic key order keeps snapshots byte-stable across saves.
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(state) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func parseState(_ raw: String?) -> DouniuState? {
        guard let raw, !raw.isEmpty, let data = raw.data(using: .utf8) else { return nil }
        return parseState(data: data)
    }

    static func parseState(data: Data?) -> DouniuState? {
        guard let data, !data.isEmpty else { return nil }
        guard let decoded = try? JSONDecoder().decode(DouniuState.self, from: data) else { return nil }
        return validatedState(decoded)
    }

    /// Replays the stored events and rejects snapshots whose summary disagrees
    /// with the deterministic replay.
    private static func validatedState(_ raw: DouniuState) -> DouniuState? {
        guard raw.version == rulesVersion else { return nil }
        let config = normalizeConfig(raw.config)
        let count = playerCount(config: config)
        guard raw.players.count == count else { return nil }
        for (index, player) in raw.players.enumerated() where player.id != index + 1 {
            return nil
        }
        let names = raw.players.map(\.name)
        guard let replayed = replay(
            config: config,
            names: names,
            startedAt: raw.startedAt,
            events: raw.events,
            id: raw.id
        ) else {
            return nil
        }
        let storedNaturalEnd = raw.finished && raw.endReason == .natural
        if storedNaturalEnd {
            guard replayed.finished, replayed.winnerId == raw.winnerId else { return nil }
        } else if replayed.finished != storedNaturalEnd {
            return nil
        }
        if raw.finished && raw.endReason == .early {
            let now = raw.endedAt > 0 ? raw.endedAt : raw.lastActionAt
            guard let early = finishEarly(state: replayed, now: now) else { return nil }
            return early
        }
        return replayed
    }

    static func renamePlayers(state: DouniuState, names: [String]) -> DouniuState {
        var copy = cloneState(state)
        let safeNames = normalizedNames(names, count: copy.players.count)
        for index in copy.players.indices {
            copy.players[index].name = safeNames[index]
        }
        return copy
    }
}