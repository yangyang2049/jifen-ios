import Charts
import Foundation
import RecordCore
import ScoreCore
import SwiftUI

enum NineChaseScenario {
    case folkShots
    case folkScore
    case tournament
    case legacy
}

struct NineChasePlayerView: Identifiable, Hashable {
    let index: Int
    let name: String
    let finalScore: Int
    var id: Int { index }
}

struct NineChaseEvent: Identifiable, Hashable {
    let id: Int
    let time: String
    let kind: String
    let penaltyName: String?
    let endsRound: Bool
    let actor: Int
    let to: Int
    let shot: Int
    let balls: [Int]
    let origin: Int
    let manual: Bool
    let delta: [Int]
    let after: [Int]
    let payers: [Int]
    let receiver: Int
    let amount: Int?
    /// C+ 让杆后接杆人直接获胜，本笔按翻倍结算。
    var doubled: Bool = false
    /// 民间指定球奖励球号（来自 `chaseReward.balls`），仅用于展示，不参与 delta 重算。
    var rewardBalls: [Int] = []
    /// 该事件给 actor 的奖励净增分（`chaseReward.deltas[actor]`）；胜局/进球事件的 delta 已包含该奖励。
    var rewardPoints: Int = 0
}

struct NineChaseRackView: Identifiable {
    let number: Int
    let extra: Int
    var tied: Bool
    var breaker: Int
    var events: [NineChaseEvent] = []
    var win: NineChaseEvent?
    var net: [Int]
    var after: [Int] = []
    var fouls: [Int]
    var shotCount: Int = 0
    var nextBreaker: Int?
    var id: Int { number }
}

struct NineChaseStat: Identifiable {
    let kind: String
    var values: [Int]
    var id: String { kind }
}

struct NineBallChaseRecordViewData {
    let scenario: NineChaseScenario
    let players: [NineChasePlayerView]
    let numbers: [Int]
    let racks: [NineChaseRackView]
    let timeline: [NineChaseEvent]
    let wins: [NineChaseStat]
    let stats: [NineChaseStat]
    let trend: [[Int]]
    /// 民间指定球规则（仅民间追分场景）；旧记录缺少 `chaseFolkRules` 时为 nil。
    let folk: NineBallFolkRules?
    /// 当前球局规模下配置了分值的奖励球号（`folk.rewardNumbers(size:)`）。
    let folkBalls: [Int]

    static let winKinds: Set<String> = ["big_gold", "small_gold", "golden_nine", "normal_win"]
    static let shotEventKinds: Set<String> = ["pot", "miss", "foul"]

    static func build(_ record: ScoreboardRecord) -> NineBallChaseRecordViewData? {
        guard record.gameType == .nineBall else { return nil }
        let actions = record.detailedActions ?? []
        let scenario = scenario(of: record, actions: actions)
        let players = players(of: record, scenario: scenario)
        let count = players.count
        guard count >= 2 else { return nil }
        let cup = scenario == .tournament
        let legacy = scenario == .legacy
        let shotSize = record.extraData?["chaseShotBallCount"]?.value as? Int
            ?? record.projectConfiguration?["nineBallShotBallCount"]?.value as? Int
            ?? 9
        let folk = Self.folkRules(from: record, scenario: scenario)
        let folkBalls = folk?.rewardNumbers(size: NineBallShotRules.normalizedSize(shotSize)) ?? []
        let total = cup ? max(1, record.extraData?["chaseTotalRacks"]?.value as? Int
            ?? record.projectConfiguration?["nineBallTotalRacks"]?.value as? Int ?? 0) : 0
        let numbers = scenario == .folkShots
            ? (NineBallShotTable.start(shotSize)?.numbers ?? [])
            : []
        var wins = makeTable(
            cup ? ["big_gold", "small_gold", "normal_win", "third_foul"]
                : legacy ? Array(winKinds) + ["ball_in_hand", "foul"]
                : Array(winKinds),
            count: count
        )
        var stats = makeTable(
            cup ? ["foul", "third_foul"]
                : scenario == .folkShots ? ["shots", "pot", "miss", "foul"]
                : legacy ? [] : ["received", "paid", "net"],
            count: count
        )
        var racks: [NineChaseRackView] = []
        var timeline: [NineChaseEvent] = []
        var previous = Array(repeating: 0, count: count)
        var shotCounterByRack: [Int: Int] = [:]
        var id = 0
        var knownTransfers = false

        for action in actions {
            let payload = action.nineBallPayload
            let kind = resolvedKind(action, payload: payload)
            let rawDeltas = (action.nineBallDeltas ?? (payload["deltas"] as? [Int]))
                .map { Array($0.prefix(count)) }
            let hasChaseData = kind != nil || payload["chasePlayerDeltas"] != nil
                || payload["deltas"] != nil || payload["chaseEventKind"] != nil
            if !hasChaseData {
                switch action.type {
                case .scoreChanged, .stateChanged, .foul, .undo, .reset:
                    break
                default:
                    continue
                }
            }
            let number = action.roundNumber ?? NineBallActionPayload.int(payload["roundNumber"]) ?? 0
            let eventKind = kind ?? "edit"
            let shotBalls = action.nineBallShotBalls
            let countsAsShot = scenario == .folkShots && number > 0
                && (shotEventKinds.contains(eventKind)
                    || (winKinds.contains(eventKind) && !(shotBalls ?? []).isEmpty))
            let shotIndex: Int
            if countsAsShot && (eventKind != "foul" || shotBalls != nil) {
                shotIndex = (shotCounterByRack[number] ?? 0) + 1
                shotCounterByRack[number] = shotIndex
            } else {
                shotIndex = 0
            }
            let raw = buildEvent(
                action: action, payload: payload, id: id, count: count,
                previous: previous, scenario: scenario, shotIndex: shotIndex, kind: eventKind
            )
            id += 1
            var resolved = raw.kind
            if raw.after.count == count {
                previous = raw.after
            } else if winKinds.contains(resolved) || ((raw.amount ?? 0) != 0) {
                previous = []
            }
            let actor = raw.actor
            let foul = resolved == "foul"
            var final = raw
            if legacy || number <= 0 {
                timeline.append(final)
            } else {
                let rackIndex: Int
                if let existing = racks.firstIndex(where: { $0.number == number }) {
                    rackIndex = existing
                } else {
                    let initialBreaker = number == 1
                        ? (record.extraData?["chaseInitialBreakerPlayer"]?.value as? Int ?? -1)
                        : -1
                    racks.append(NineChaseRackView(
                        number: number,
                        extra: total > 0 ? max(0, number - total) : 0,
                        tied: false,
                        breaker: seat(initialBreaker, count: count),
                        net: Array(repeating: 0, count: count),
                        fouls: Array(repeating: 0, count: count)
                    ))
                    rackIndex = racks.count - 1
                }
                let breaker = seat(NineBallActionPayload.int(payload["chaseBreakerPlayer"] ?? payload["breakerBefore"]), count: count)
                if breaker >= 0 { racks[rackIndex].breaker = breaker }
                if racks[rackIndex].breaker < 0,
                   number == (record.extraData?["chaseRoundNumber"]?.value as? Int) {
                    racks[rackIndex].breaker = seat(record.extraData?["chaseBreakerPlayer"]?.value as? Int, count: count)
                }
                if foul, (0..<count).contains(actor) {
                    racks[rackIndex].fouls[actor] += 1
                    if cup && racks[rackIndex].fouls[actor] == 3 { resolved = "third_foul" }
                }
                if resolved != final.kind { final = final.withKind(resolved) }
                racks[rackIndex].events.append(final)
                if final.delta.count == count {
                    racks[rackIndex].net = add(final.delta, to: racks[rackIndex].net, count: count)
                } else if winKinds.contains(resolved) || (final.amount ?? 0) != 0 {
                    racks[rackIndex].net = []
                }
                if final.after.count == count {
                    racks[rackIndex].after = final.after
                } else if winKinds.contains(resolved) || (final.amount ?? 0) != 0 {
                    racks[rackIndex].after = []
                }
                if winKinds.contains(resolved) || resolved == "third_foul" {
                    racks[rackIndex].win = final
                    racks[rackIndex].tied = total > 0 && number >= total
                        && final.after.count == 2 && final.after[0] == final.after[1]
                }
                if final.shot > 0 {
                    racks[rackIndex].shotCount += 1
                    increment(&stats, "shots", actor)
                }
            }
            increment(&wins, resolved, resolved == "third_foul" ? final.receiver : actor)
            if foul { increment(&stats, "foul", actor) }
            if resolved == "third_foul" { increment(&stats, "third_foul", actor) }
            if resolved == "miss" { increment(&stats, "miss", actor) }
            if final.shot > 0 { increment(&stats, "pot", actor, final.balls.count) }
            if scenario == .folkScore && resolved != "edit" {
                if !final.delta.isEmpty && resolved != "handoff" { knownTransfers = true }
                for (index, value) in final.delta.enumerated() {
                    increment(&stats, "received", index, max(0, value))
                    increment(&stats, "paid", index, max(0, -value))
                    increment(&stats, "net", index, value)
                }
            }
        }
        // A round counter can advance even when nobody played another rack.
        for next in racks where next.shotCount > 0 || next.win != nil || next.events.contains(where: { $0.kind == "foul" || $0.kind == "handoff" }) {
            guard let index = racks.firstIndex(where: { $0.number == next.number - 1 }),
                  let closing = racks[index].events.last(where: { $0.kind == "foul" && $0.endsRound }) else { continue }
            let breaker = next.breaker >= 0 ? next.breaker : closing.to
            if players.indices.contains(breaker) { racks[index].nextBreaker = breaker }
        }
        if scenario == .folkScore && !knownTransfers { stats = [] }
        let trend: [[Int]]
        if !racks.isEmpty && racks.allSatisfy({ $0.after.count == count }) {
            trend = [Array(repeating: 0, count: count)] + racks.map(\.after)
        } else {
            trend = []
        }
        return NineBallChaseRecordViewData(
            scenario: scenario, players: players, numbers: numbers, racks: racks,
            timeline: timeline, wins: wins, stats: stats, trend: trend,
            folk: folk, folkBalls: folkBalls
        )
    }

    /// 民间指定球规则只属于民间追分（逐杆 / 只记分）场景；锦标赛与旧版记录不解析。
    /// 优先读取 extraData.chaseFolkRules，回退 projectConfiguration.nineBallFolkRules；
    /// 旧记录缺字段或 JSON 非法时返回 nil，不影响复盘其余内容。
    private static func folkRules(
        from record: ScoreboardRecord, scenario: NineChaseScenario
    ) -> NineBallFolkRules? {
        guard scenario == .folkShots || scenario == .folkScore else { return nil }
        let extra = record.extraData?["chaseFolkRules"]?.value
        let config = record.projectConfiguration?["nineBallFolkRules"]?.value
        if let json = (extra as? String) ?? (config as? String),
           let rules = NineBallFolkRules.decode(jsonString: json) {
            return rules
        }
        // 兼容以字典 / 模型对象形式落盘的记录（如云同步解码后）。
        return NineBallFolkRules.decode(any: extra) ?? NineBallFolkRules.decode(any: config)
    }

    private static func scenario(of record: ScoreboardRecord, actions: [DetailedScoreAction]) -> NineChaseScenario {
        let extra = record.extraData
        let config = record.projectConfiguration
        let actionVersion = actions.compactMap { action in
            NineBallActionPayload.int(action.nineBallPayload["ruleVersion"])
        }.last
        let version = extra?["chaseRuleVersion"]?.value as? Int
            ?? config?["nineBallRuleVersion"]?.value as? Int
            ?? actionVersion
            ?? ((extra?["chaseRuleFamily"] != nil || config?["nineBallRuleFamily"] != nil) ? 3 : nil)
        guard version != 1 else { return .legacy }
        let family = extra?["chaseRuleFamily"]?.value as? String
            ?? config?["nineBallRuleFamily"]?.value as? String
        if version == 3 && family == "tournament" { return .tournament }
        let shotCount = extra?["chaseShotBallCount"]?.value as? Int
            ?? config?["nineBallShotBallCount"]?.value as? Int ?? 0
        let hasShotActions = actions.contains { action in
            let kind = action.nineBallEventKind
            return ["pot", "miss", "correct"].contains(kind ?? "")
                || !(action.nineBallShotBalls ?? []).isEmpty
        }
        if hasShotActions || [4, 6, 9].contains(shotCount) { return .folkShots }
        return (version == 2 || version == 3) ? .folkScore : .legacy
    }

    private static func players(of record: ScoreboardRecord, scenario: NineChaseScenario) -> [NineChasePlayerView] {
        let extra = record.extraData
        let rawPlayers = (extra?["players"]?.value as? [[String: Any]]) ?? []
        let participantNames = record.displayParticipants.map(\.name)
        let fallbackNames = [record.team1Name, record.team2Name]
        let savedCount = extra?["playerCount"]?.value as? Int
            ?? record.projectConfiguration?["playerCount"]?.value as? Int
            ?? participantNames.count
        let count = scenario == .tournament ? 2 : min(4, max(2, savedCount))
        let points = (extra?["chasePlayerPoints"]?.value as? [Int]) ?? []
        return (0..<count).map { index in
            let item = rawPlayers.first { Number($0["playerId"] ?? $0["id"]) == index + 1 }
                ?? (rawPlayers.indices.contains(index) ? rawPlayers[index] : nil)
            let name: String
            if let itemName = item?["name"] as? String, !itemName.isEmpty {
                name = itemName
            } else if participantNames.indices.contains(index) {
                name = participantNames[index]
            } else if fallbackNames.indices.contains(index) {
                name = fallbackNames[index]
            } else {
                name = ""
            }
            let score = NineBallActionPayload.int(item?["finalScore"])
                ?? (record.displayParticipants.indices.contains(index) ? record.displayParticipants[index].score : nil)
                ?? (points.indices.contains(index) ? points[index] : 0)
            return NineChasePlayerView(index: index, name: name, finalScore: score)
        }
    }

    private static func Number(_ value: Any?) -> Int? {
        NineBallActionPayload.int(value)
    }

    private static func resolvedKind(_ action: DetailedScoreAction, payload: [String: Any]) -> String? {
        if let kind = action.nineBallEventKind, !kind.isEmpty { return kind }
        if let kind = NineBallActionPayload.string(payload["chaseEventKind"]), !kind.isEmpty { return kind }
        let code = action.operationCode ?? ""
        if code == "nine_ball_reward" { return "reward" }
        if code == "nine_ball_penalty_foul" { return "foul" }
        if let range = code.range(of: "nine_ball_transfer_") {
            return String(code[range.upperBound...])
        }
        if let range = code.range(of: "nine_ball_tournament_") {
            return String(code[range.upperBound...])
        }
        if let range = code.range(of: "nine_ball_shot_") {
            return String(code[range.upperBound...])
        }
        if code == "nine_ball_breaker_changed" || code == "nine_ball_set_breaker" { return "set_breaker" }
        // Older room actions used a bare kind and often had no JSON payload.
        if code.hasPrefix("nine_ball_") {
            return NineBallChaseKind(rawValue: String(code.dropFirst("nine_ball_".count)))?.rawValue
        }
        return nil
    }

    private static func buildEvent(
        action: DetailedScoreAction, payload: [String: Any], id: Int, count: Int,
        previous: [Int], scenario: NineChaseScenario, shotIndex: Int, kind: String
    ) -> NineChaseEvent {
        let cup = scenario == .tournament
        let legacy = scenario == .legacy
        // Old room records used the actor's one-based seat as the round number.
        let oldRoomAction = payload["actor"] == nil && action.operationCode == "nine_ball_\(kind)"
            && NineBallChaseKind(rawValue: kind) != nil && action.participants.first?.id == "player_0"
        let actor = seat(oldRoomAction ? action.roundNumber.map { $0 - 1 } : action.nineBallActor, count: count)
        let win = winKinds.contains(kind)
        var delta = (action.nineBallDeltas ?? (payload["deltas"] as? [Int]))
            .map { Array($0.prefix(count)) } ?? []
        if delta.count != count { delta = [] }
        let saved = snapshotScores(action, count: count)
        if oldRoomAction, delta.isEmpty, saved.count == count, previous.count == count {
            delta = zip(saved, previous).map { $0 - $1 }
        }
        if delta.isEmpty && ["pot", "miss", "correct", "handoff"].contains(kind) {
            delta = Array(repeating: 0, count: count)
        }
        let value = action.scoreChange
        let foulMode = NineBallActionPayload.string(payload["chaseFoulMode"])
        let payer = seat(NineBallActionPayload.int(payload["chasePayerPlayer"] ?? payload["payer"]), count: count)
        let continuePlayer = seat(NineBallActionPayload.int(payload["chaseContinuePlayer"] ?? payload["continuePlayer"]), count: count)
        if delta.isEmpty && !cup && !legacy && ["ball_in_hand", "foul"].contains(kind)
            && (value == 0 || (value == nil && payer < 0)) {
            delta = Array(repeating: 0, count: count)
        }
        if delta.isEmpty && kind == "edit" {
            if saved.count == count && previous.count == count {
                delta = (0..<count).map { saved[$0] - previous[$0] }
            } else if value == 0 {
                delta = Array(repeating: 0, count: count)
            } else if actor >= 0, let value {
                delta = Array(repeating: 0, count: count)
                delta[actor] = value
            }
        }
        var receiver = delta.firstIndex(where: { $0 > 0 }) ?? -1
        if receiver < 0 && win { receiver = actor }
        if cup && actor >= 0 && kind == "foul" { receiver = 1 - actor }
        if legacy && kind == "foul" && actor >= 0 && count == 2
            && (foulMode == "opponent_bonus"
                || (saved.count == count && previous.count == count
                    && saved[1 - actor] > previous[1 - actor] && saved[actor] == previous[actor])) {
            receiver = 1 - actor
        }
        if !cup && !legacy && delta.isEmpty, let value, value != 0 {
            if kind == "foul" && payer >= 0 { receiver = continuePlayer }
            if (win || kind == "foul") && payer >= 0 && receiver >= 0 && payer != receiver {
                delta = Array(repeating: 0, count: count)
                delta[payer] = -abs(value)
                delta[receiver] = abs(value)
            }
        }
        if delta.isEmpty && cup && receiver >= 0, let value, value >= 0 {
            delta = Array(repeating: 0, count: count)
            delta[receiver] = value
        }
        if legacy && delta.isEmpty, let value, receiver >= 0 || actor >= 0 {
            let target = receiver >= 0 ? receiver : actor
            if kind != "foul" || foulMode != nil || value < 0 {
                delta = Array(repeating: 0, count: count)
                delta[target] = value
                if kind != "foul" { receiver = target }
            }
        }
        let after = saved.count == count ? saved : (delta.count == count ? add(delta, to: previous, count: count) : [])
        let payers = cup ? [] : delta.enumerated().compactMap { $0.element < 0 ? $0.offset : nil }
        let amount: Int?
        if receiver >= 0 && !delta.isEmpty {
            amount = delta[receiver]
        } else if legacy && kind == "foul" && receiver < 0, let value, value > 0 {
            amount = nil
        } else {
            amount = value
        }
        let doubled = payload["chaseHandoffDoubled"] as? Bool == true
        let endsRound = payload["chaseEndsRound"] as? Bool == true
        // 民间指定球奖励：胜局/进球/让杆事件的 delta 已合并奖励，这里只取展示明细，不再重复加分。
        let rewardPayload = payload["chaseReward"] as? [String: Any]
        let rewardBalls = NineBallActionPayload.ints(rewardPayload?["balls"])?
            .filter { (1...9).contains($0) }
            .reduce(into: [Int]()) { result, ball in
                if !result.contains(ball) { result.append(ball) }
            } ?? []
        let rewardDeltas = NineBallActionPayload.ints(rewardPayload?["deltas"]) ?? []
        let rewardPoints = actor >= 0 && rewardDeltas.indices.contains(actor)
            ? rewardDeltas[actor]
            : 0
        let balls = (action.nineBallShotBalls ?? [])
            .filter { (1...9).contains($0) && !(kind == "foul" && !endsRound && $0 == 9) }
            .reduce(into: [Int]()) { result, ball in if !result.contains(ball) { result.append(ball) } }
        let joinedBalls: [Int] = {
            guard let joined = action.nineBallJoinedPotObject else { return [] }
            if let balls = NineBallActionPayload.ints(joined["chaseShotBalls"]) { return balls }
            if let shot = joined["chaseShot"] as? [String: Any],
               let balls = NineBallActionPayload.ints(shot["balls"]) { return balls }
            return []
        }()
        let joinedFirst = joinedBalls.first { (1...8).contains($0) }
        let origin: Int
        if action.nineBallJoinedPotObject != nil && balls.count > 1 && balls.contains(9) {
            origin = joinedFirst ?? balls.first { $0 != 9 } ?? 0
        } else {
            origin = 0
        }
        let time: String
        if let ms = action.epochMilliseconds, ms > 0 {
            time = Self.clockFormatter.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
        } else {
            time = "—"
        }
        return NineChaseEvent(
            id: id, time: time, kind: kind,
            penaltyName: NineBallActionPayload.string(payload["chasePenaltyName"] ?? payload["penaltyName"]),
            endsRound: endsRound, actor: actor, to: continuePlayer, shot: shotIndex, balls: balls,
            origin: origin, manual: win && shotIndex == 0 && balls.isEmpty,
            delta: delta, after: after, payers: payers, receiver: receiver, amount: amount,
            doubled: doubled, rewardBalls: rewardBalls, rewardPoints: rewardPoints
        )
    }

    private static let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static func snapshotScores(_ action: DetailedScoreAction, count: Int) -> [Int] {
        if action.scores.count == count { return action.scores }
        if action.scores.count > count { return Array(action.scores.prefix(count)) }
        let base = action.participants.contains { $0.id == "player_0" } ? 0 : 1
        var values: [Int] = []
        for index in 0..<count {
            if let participant = action.participants.first(where: { $0.id == "player_\(index + base)" }) {
                values.append(participant.score)
            }
        }
        return values.count == count ? values : []
    }

    fileprivate static func seat(_ value: Int?, count: Int) -> Int {
        guard let value, (0..<count).contains(value) else { return -1 }
        return value
    }

    private static func makeTable(_ keys: [String], count: Int) -> [NineChaseStat] {
        keys.map { NineChaseStat(kind: $0, values: Array(repeating: 0, count: count)) }
    }

    private static func increment(_ rows: inout [NineChaseStat], _ kind: String, _ index: Int, _ value: Int = 1) {
        guard let row = rows.firstIndex(where: { $0.kind == kind }), rows[row].values.indices.contains(index) else { return }
        rows[row].values[index] += value
    }

    fileprivate static func add(_ left: [Int], to right: [Int], count: Int) -> [Int] {
        guard left.count == count else { return [] }
        if right.count != count { return left }
        return (0..<count).map { left[$0] + right[$0] }
    }
}

private extension NineChaseEvent {
    func withKind(_ kind: String) -> NineChaseEvent {
        NineChaseEvent(
            id: id, time: time, kind: kind, penaltyName: penaltyName, endsRound: endsRound, actor: actor, to: to,
            shot: shot, balls: balls, origin: origin, manual: manual, delta: delta,
            after: after, payers: payers, receiver: receiver, amount: amount,
            doubled: doubled, rewardBalls: rewardBalls, rewardPoints: rewardPoints
        )
    }
}

struct NineBallChaseRecordSectionView: View {
    let record: ScoreboardRecord
    let viewData: NineBallChaseRecordViewData
    let recap: Bool
    let onOpenTimeline: () -> Void
    @State private var expandedRacks: Set<Int>

    init(record: ScoreboardRecord, viewData: NineBallChaseRecordViewData, recap: Bool, onOpenTimeline: @escaping () -> Void) {
        self.record = record
        self.viewData = viewData
        self.recap = recap
        self.onOpenTimeline = onOpenTimeline
        let first = viewData.racks.first?.number
        _expandedRacks = State(initialValue: first.map { [$0] } ?? [])
    }

    var body: some View {
        Group {
            if viewData.racks.isEmpty && viewData.timeline.isEmpty {
                Text(nineBallText("nrec_empty", "暂无九球追分记录"))
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if recap {
                recapBody
            } else {
                timelineBody
            }
        }
    }

    private var recapBody: some View {
        VStack(spacing: 12) {
            if let folk = viewData.folk, folk.enabled || folk.hasLimit {
                folkSummaryCard(folk)
            }
            if viewData.trend.count > 1 {
                trendCard
            }
            if !viewData.racks.isEmpty {
                rackNetCard
            }
            statsCard(
                title: nineBallText(viewData.scenario == .legacy ? "nrec_events" : "nrec_wins",
                                    viewData.scenario == .legacy ? "事件" : "胜局"),
                rows: viewData.wins, isWin: true
            )
            if !viewData.stats.isEmpty {
                statsCard(
                    title: nineBallText(viewData.scenario == .tournament ? "nrec_penalty"
                                        : viewData.scenario == .folkShots ? "nrec_play" : "nrec_ledger",
                                        viewData.scenario == .tournament ? "犯规" : viewData.scenario == .folkShots ? "逐杆" : "收支"),
                    rows: viewData.stats, isWin: false
                )
            }
            if viewData.scenario == .legacy {
                VStack(alignment: .leading, spacing: 8) {
                    heading(nineBallText("nrec_total_score", "总分"))
                    ForEach(viewData.players) { player in
                        HStack {
                            playerLabel(player.index, player.name)
                            Spacer()
                            Text("\(player.finalScore)").font(.system(size: 15)).foregroundStyle(Theme.textPrimary)
                        }
                    }
                }
                .cardStyle()
            }
        }
    }

    /// 民间指定球得分 + 结束条件摘要，口径对齐鸿蒙 `NineChaseRecordSection.review`。
    private func folkSummaryCard(_ rules: NineBallFolkRules) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if rules.enabled {
                summaryLine(
                    nineBallText("nine_ball_folk_rewards", "指定球得分"),
                    folkRewardSummaryValue(rules)
                )
            }
            summaryLine(
                nineBallText("nine_ball_folk_end", "结束条件"),
                folkLimitSummaryValue(rules)
            )
        }
        .cardStyle()
    }

    private func folkRewardSummaryValue(_ rules: NineBallFolkRules) -> String {
        let detail = viewData.folkBalls
            .map { "\($0) +\(rules.point(for: $0))" }
            .joined(separator: "、")
        var parts: [String] = []
        if detail.isEmpty {
            parts.append(nineBallText("nine_ball_folk_none", "未选择奖励球"))
        } else {
            parts.append(detail)
            // 两人局的付款方恒为上家，鸿蒙仅在 3 人及以上展示支付方式。
            if viewData.players.count > 2 {
                parts.append(rules.allPay
                    ? nineBallText("nine_ball_folk_payer_all", "全员付")
                    : nineBallText("nine_ball_folk_payer_prev", "上家付"))
            }
            // 开球进球是否计分只在逐杆模式下有意义；只记分模式由快捷说明覆盖。
            if viewData.scenario == .folkShots {
                parts.append(rules.opening
                    ? nineBallText("nine_ball_folk_rules_opening", "开球打进指定球也有奖励。")
                    : nineBallText("nine_ball_folk_rules_no_opening", "开球打进指定球不奖励。"))
            }
        }
        return parts.joined(separator: " · ")
    }

    private func folkLimitSummaryValue(_ rules: NineBallFolkRules) -> String {
        var parts: [String] = []
        if rules.target > 0 {
            parts.append(String(
                format: nineBallText("nine_ball_folk_target_format", "目标 %d 分"),
                rules.target
            ))
        }
        if rules.rackLimit > 0 {
            parts.append(String(
                format: nineBallText("nine_ball_folk_racks_format", "%d 局"),
                rules.rackLimit
            ))
        }
        if rules.timeLimitMinutes > 0 {
            parts.append(String(
                format: nineBallText("nine_ball_folk_time_format", "%d 分钟"),
                rules.timeLimitMinutes
            ))
        }
        if parts.isEmpty {
            return nineBallText("nine_ball_folk_limit_free", "全部不限")
        }
        return parts.joined(separator: " · ")
    }

    private var rackNetCard: some View {
        let cup = viewData.scenario == .tournament
        return VStack(alignment: .leading, spacing: 0) {
            heading(nineBallText(cup ? "nrec_points" : "nrec_per", cup ? "本局分" : "每局净分"),
                    hint: nineBallText("nrec_detail", "点击查看明细"))
            tableHeader(nineBallText("nrec_round", "局"))
            ForEach(viewData.racks) { rack in
                cells(title: rackTitle(rack), values: rack.net, cup: cup, total: false)
                    .contentShape(Rectangle())
                    .onTapGesture { onOpenTimeline() }
            }
            Divider()
            cells(
                title: nineBallText("nrec_total_score", "总分"),
                values: viewData.players.map(\.finalScore), cup: cup, total: true
            )
        }
        .cardStyle()
    }

    private func statsCard(title: String, rows: [NineChaseStat], isWin: Bool) -> some View {
        let cup = viewData.scenario == .tournament
        let shots = viewData.scenario == .folkShots
        return VStack(alignment: .leading, spacing: 0) {
            heading(title)
            tableHeader(nineBallText("nrec_player", "球员"))
            ForEach(rows) { stat in
                cells(
                    title: stat.kind == "third_foul" && isWin
                        ? nineBallText("nrec_third", "三犯判负")
                        : label(stat.kind),
                    values: stat.values, cup: cup, total: stat.kind != "net"
                )
            }
            if !isWin && (shots || !cup) {
                Text(nineBallText(shots ? "nrec_note" : "nrec_partial",
                                  shots ? "逐杆统计含进球、未进、犯规等。"
                                        : "部分旧记录没有完整转账明细，仅展示可统计的部分。"))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.top, 6)
            }
        }
        .cardStyle()
    }

    private var trendCard: some View {
        let values = viewData.trend.flatMap { $0 }
        let high = max(0, values.max() ?? 0)
        let low = min(0, values.min() ?? 0)
        return VStack(alignment: .leading, spacing: 8) {
            heading(nineBallText("nrec_trend", "比分趋势"))
            Chart {
                ForEach(viewData.players) { player in
                    ForEach(Array(viewData.trend.enumerated()), id: \.offset) { index, scores in
                        LineMark(
                            x: .value("Rack", index),
                            y: .value("Score", scores.indices.contains(player.index) ? scores[player.index] : 0)
                        )
                        .foregroundStyle(by: .value("Player", player.name))
                        .symbol(.circle)
                        .interpolationMethod(.catmullRom)
                    }
                }
            }
            .chartYScale(domain: low...max(low + 1, high))
            .frame(height: 150)
            if let last = viewData.racks.last {
                HStack(spacing: 8) {
                    Text(rackTitle(last)).font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Text(scores(last.after)).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.textPrimary)
                }
            }
        }
        .cardStyle()
    }

    private var timelineBody: some View {
        VStack(spacing: 12) {
            ForEach(viewData.racks) { rack in
                rackCard(rack)
            }
            if !viewData.timeline.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(nineBallText(viewData.scenario == .legacy ? "nrec_legacy" : "nrec_unassigned",
                                      "未记录局次的调整"))
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                    ForEach(viewData.timeline) { event in
                        eventLine(event)
                    }
                }
                .cardStyle()
            }
        }
    }

    private func rackCard(_ rack: NineChaseRackView) -> some View {
        let expanded = expandedRacks.contains(rack.number)
        return VStack(spacing: 0) {
            Button {
                if expanded { expandedRacks.remove(rack.number) }
                else { expandedRacks.insert(rack.number) }
            } label: {
                HStack(spacing: 8) {
                    Text(rackTitle(rack))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    if let win = rack.win {
                        let receiver = win.receiver >= 0 ? win.receiver : win.actor
                        playerLabel(receiver, name(receiver))
                        Text(win.kind == "third_foul" ? nineBallText("nrec_third", "三犯判负") : label(win.kind))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                        if let amount = win.amount {
                            Text(signed(amount))
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(valueColor(amount))
                        }
                    } else {
                        Spacer()
                        let closing = rack.events.last
                        let ended = closing?.kind == "foul" && closing?.endsRound == true
                        Text(ended ? [closing?.penaltyName, nineBallText("record_set_finished", "Rack finished")]
                            .compactMap { $0 }.joined(separator: " · ") : nineBallText("nrec_unfinished", "未完成"))
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                .frame(minHeight: 54)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expanded {
                rackDetails(rack)
            }
        }
        .padding(.horizontal, 14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    private func rackDetails(_ rack: NineChaseRackView) -> some View {
        let shots = viewData.scenario == .folkShots
        let cup = viewData.scenario == .tournament
        return VStack(alignment: .leading, spacing: 8) {
            Divider()
            HStack(spacing: 6) {
                if viewData.players.indices.contains(rack.breaker) {
                    Image("ic_snooker_cue")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 17, height: 17)
                        .foregroundStyle(Theme.accentForeground)
                    Text(nineBallText("nrec_open", "开球"))
                        .font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
                    playerLabel(rack.breaker, name(rack.breaker))
                }
                Spacer()
                if shots {
                    Text(String(format: nineBallText("nrec_shot_count", "%d 杆"), rack.shotCount))
                        .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                }
            }
            if shots && !viewData.numbers.isEmpty {
                ballRail(rack)
            }
            if shots && !rack.events.isEmpty {
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Text(nineBallText("nrec_shot_column", "杆")).frame(width: 30, alignment: .leading)
                        Text(nineBallText("nrec_shooter", "击球人")).frame(maxWidth: .infinity, alignment: .leading)
                        Text(nineBallText("nrec_result", "结果")).frame(maxWidth: .infinity, alignment: .trailing)
                        if viewData.players.count > 2 {
                            Text(nineBallText("nrec_next", "下一杆")).frame(width: 58, alignment: .trailing)
                        }
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.vertical, Theme.xs)
                    Divider()
                    ForEach(rack.events) { event in
                        shotRow(event, rack: rack)
                    }
                }
            } else {
                ForEach(rack.events) { event in
                    if cup {
                        eventLine(event)
                    } else {
                        transferLine(event)
                    }
                }
            }
            if rack.tied {
                Text(nineBallText("nrec_tie", "总分打平，进入加局"))
                    .font(.system(size: 13)).foregroundStyle(Theme.accentForeground)
            }
            VStack(alignment: .leading, spacing: 8) {
                if shots {
                    if let win = rack.win {
                        outcomeSummary(win)
                        Divider()
                    }
                    ForEach(rack.events.filter { event in
                        event.id != rack.win?.id && !event.payers.isEmpty && event.kind != "foul"
                    }) { event in
                        transferLine(event)
                    }
                    netScores(rack)
                } else {
                    summaryLine(cup ? nineBallText("nrec_rack_points", "本局分") : nineBallText("nrec_net", "本局净分"),
                                scores(rack.net))
                    summaryLine(nineBallText("nrec_total", "累计"), scores(rack.after))
                }
            }
            .padding(10)
            .background(Theme.backgroundColor, in: RoundedRectangle(cornerRadius: 10))
            .padding(.bottom, 14)
        }
    }

    private func ballRail(_ rack: NineChaseRackView) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(viewData.numbers, id: \.self) { number in
                    let hit = rack.events.first { $0.balls.contains(number) } ?? rack.events.first { $0.origin == number }
                    let owner = rack.events.first { $0.balls.contains(number) }?.actor
                    let via = hit != nil && !(hit?.balls.contains(number) ?? false)
                    VStack(spacing: 2) {
                        ZStack(alignment: .bottomTrailing) {
                            ballBadge(number, size: 32)
                                .opacity(owner == nil && hit == nil ? 0.45 : 1)
                            if let owner, (0..<viewData.players.count).contains(owner) {
                                Text("\(owner + 1)")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 14, height: 14)
                                    .background(playerColor(owner), in: Circle())
                            }
                        }
                        Text(hit == nil ? "—" : via ? "传" : "\(hit?.shot ?? 0)")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .accessibilityLabel("\(number) \(hit.map { name($0.actor) } ?? "")")
                }
            }
            .padding(.vertical, Theme.xs)
        }
    }

    private func shotDetail(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label)
            Spacer(minLength: 0)
            Text(value).multilineTextAlignment(.trailing)
        }
        .font(.system(size: 12))
        .foregroundStyle(Theme.textSecondary)
        .padding(.leading, 36)
    }

    private func shotRow(_ event: NineChaseEvent, rack: NineChaseRackView) -> some View {
        VStack(spacing: 4) {
            shotSummary(event, rack: rack)
            if event.kind == "foul" {
                let recipients = event.delta.indices.filter { event.delta[$0] > 0 }
                if !recipients.isEmpty {
                    shotDetail(nineBallText("nrec_penalty_destination", "Penalty recipient"),
                               recipients.map { "\(name($0)) \(signed(event.delta[$0]))" }.joined(separator: " · "))
                }
                if event.endsRound, let breaker = rack.nextBreaker {
                    shotDetail(nineBallText("nine_ball_next_breaker", "Next break"), name(breaker))
                }
            }
        }
        .padding(.vertical, 6)
        .frame(minHeight: 44)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func shotSummary(_ event: NineChaseEvent, rack: NineChaseRackView) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(event.shot > 0 ? "\(event.shot)" : "—")
                .frame(width: 30, alignment: .leading)
            HStack(spacing: 4) {
                if (0..<viewData.players.count).contains(event.actor) {
                    Circle().fill(playerColor(event.actor)).frame(width: 7, height: 7)
                }
                Text(name(event.actor)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 2) {
                if event.manual {
                    Text(nineBallText("nrec_manual", "手动结算")).font(.system(size: 13, weight: .medium))
                } else if NineBallChaseRecordViewData.winKinds.contains(event.kind) || event.kind == "third_foul" {
                    Text(label(event.kind)).font(.system(size: 13, weight: .medium))
                } else if event.kind == "pot" {
                    HStack(spacing: 3) {
                        ForEach(event.balls, id: \.self) { ball in
                            ballBadge(ball, size: 18)
                        }
                    }
                } else if event.kind == "foul" {
                    Text(event.penaltyName ?? label(event.kind)).font(.system(size: 13, weight: .medium))
                    if !event.balls.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 18, maximum: 22), spacing: 3)], alignment: .trailing) {
                            ForEach(event.balls, id: \.self) { ball in ballBadge(ball, size: 18) }
                        }
                    }
                    ForEach(event.delta.indices.filter { event.delta[$0] < 0 }, id: \.self) { index in
                        Text("\(name(index)) \(signed(event.delta[index]))")
                            .font(.system(size: 12)).foregroundStyle(valueColor(event.delta[index]))
                    }
                    if !event.endsRound && event.to >= 0 {
                        Text(nineBallText("nrec_next", "Next shot") + " · " + name(event.to))
                            .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    }
                } else if event.kind == "correct" {
                    Text("→ \(name(event.to))").font(.system(size: 13, weight: .medium))
                } else if event.kind == "handoff" {
                    Text("→ \(name(event.to))").font(.system(size: 13, weight: .medium))
                } else {
                    Text(label(event.kind)).font(.system(size: 13, weight: .medium))
                }
                if let origin = event.origin == 0 ? nil : event.origin {
                    Text(String(format: nineBallText("nrec_via", "经由 %d 号"), origin))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }
                if event.kind != "foul", !event.payers.isEmpty, let amount = event.amount, amount >= 0 {
                    Text("\(event.payers.map(name).joined(separator: "、")) \(signed(-amount))")
                        .font(.system(size: 11))
                        .foregroundStyle(valueColor(-amount))
                }
                if event.rewardPoints != 0 {
                    Text(String(
                        format: nineBallText("nine_ball_folk_added_format", "奖励 +%d"),
                        event.rewardPoints
                    ))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                }
                if rack.win?.id == event.id && event.kind != "foul" {
                    if let amount = event.amount, amount != 0 {
                        Text("\(name(event.receiver >= 0 ? event.receiver : event.actor)) \(signed(amount))")
                            .font(.system(size: 11))
                            .foregroundStyle(valueColor(amount))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            if viewData.players.count > 2 {
                Text(event.kind == "foul" ? "" : event.to >= 0 ? name(event.to) : "—")
                    .frame(width: 58, alignment: .trailing)
                    .lineLimit(1)
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(Theme.textPrimary)
    }

    private func eventLine(_ event: NineChaseEvent) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(event.time).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                Text(label(event.kind)).font(.system(size: 13, weight: .medium))
                if event.doubled {
                    Text("×2")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color(hex: "F5C451"))
                }
                if !event.balls.isEmpty {
                    Text(event.balls.map { "\($0)" }.joined(separator: "、"))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                if let amount = event.amount, amount != 0 {
                    Text(signed(amount))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(valueColor(amount))
                }
            }
            let detail = eventDetail(event)
            if !detail.isEmpty {
                Text(detail).font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
            }
            rewardBreakdown(event)
            handoffFormulaLabel(event)
        }
        .padding(.vertical, 3)
    }

    /// 带 `chaseReward` 的事件在结算金额之外展示奖励球与“奖励 +N”；
    /// 奖励已包含在事件 delta / amount 内，这里仅做拆分说明，不重复计分。
    @ViewBuilder
    private func rewardBreakdown(_ event: NineChaseEvent) -> some View {
        if event.rewardPoints != 0 || !event.rewardBalls.isEmpty {
            HStack(spacing: 4) {
                if event.rewardPoints != 0, let amount = event.amount, amount > event.rewardPoints {
                    Text(signed(amount - event.rewardPoints))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
                ForEach(event.rewardBalls, id: \.self) { ball in
                    ballBadge(ball, size: 15)
                }
                if event.rewardPoints != 0 {
                    Text(String(
                        format: nineBallText("nine_ball_folk_added_format", "奖励 +%d"),
                        event.rewardPoints
                    ))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
            }
        }
    }

    /// C+ 让杆翻倍算式（记录详情/流水共用）。
    private func handoffFormulaText(_ event: NineChaseEvent) -> String? {
        guard event.doubled, let amount = event.amount, amount > 0 else { return nil }
        let base = amount / 2
        if viewData.players.count == 2 {
            return String.localizedStringWithFormat(
                nineBallText("nine_ball_handoff_formula_two",
                             "让杆翻倍 · %1$d × 2 = %2$d"), base, amount)
        }
        if let payer = event.payers.first(where: { $0 != event.receiver && $0 != event.actor })
            ?? event.payers.first {
            return String.localizedStringWithFormat(
                nineBallText("nine_ball_handoff_formula_many",
                             "%1$@ 独付 · %2$d × 2 = %3$d"),
                name(payer), base, amount)
        }
        return nil
    }

    @ViewBuilder
    private func handoffFormulaLabel(_ event: NineChaseEvent) -> some View {
        if let formula = handoffFormulaText(event) {
            Text(formula)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(hex: "F5C451"))
        }
    }

    private func transferLine(_ event: NineChaseEvent) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(event.time).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                Text(label(event.kind)).font(.system(size: 13, weight: .medium))
                if event.doubled {
                    Text("×2")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color(hex: "F5C451"))
                }
                if let penalty = event.penaltyName, !penalty.isEmpty {
                    Text(penalty).font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                if let amount = event.amount, amount != 0 {
                    Text(signed(amount))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(valueColor(amount))
                }
            }
            let changes = event.delta.enumerated().filter { $0.element != 0 }.map {
                "\(name($0.offset)) \(signed($0.element))"
            }
            if !changes.isEmpty {
                Text(changes.joined(separator: " · "))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            } else if event.kind == "handoff" {
                Text("→ \(name(event.to))").font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
            }
            rewardBreakdown(event)
            handoffFormulaLabel(event)
        }
        .padding(.vertical, 3)
    }

    private func outcomeSummary(_ win: NineChaseEvent) -> some View {
        let receiver = win.receiver >= 0 ? win.receiver : win.actor
        let changes = win.delta.enumerated().filter { $0.element != 0 }.map {
            "\(name($0.offset)) \(signed($0.element))"
        }
        return VStack(alignment: .leading, spacing: 4) {
            Text(String(format: nineBallText("nrec_win_line", "%@ · %@"), name(receiver), label(win.kind)))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(valueColor(win.amount ?? 0))
            if !changes.isEmpty {
                Text(changes.joined(separator: " · "))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }
            rewardBreakdown(win)
            handoffFormulaLabel(win)
        }
    }

    private func netScores(_ rack: NineChaseRackView) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            summaryLine(nineBallText("nrec_net", "本局净分"), scores(rack.net))
            summaryLine(nineBallText("nrec_total", "累计"), scores(rack.after))
        }
    }

    private func eventDetail(_ event: NineChaseEvent) -> String {
        var parts: [String] = []
        if event.actor >= 0 { parts.append(name(event.actor)) }
        if event.to >= 0 && (event.kind == "handoff" || event.kind == "correct" || event.kind == "miss") {
            parts.append("→ \(name(event.to))")
        }
        let changes = event.delta.enumerated().filter { $0.element != 0 }.map {
            "\(name($0.offset)) \(signed($0.element))"
        }
        if !changes.isEmpty { parts.append(changes.joined(separator: " · ")) }
        return parts.joined(separator: " · ")
    }

    private func heading(_ title: String, hint: String? = nil) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            if let hint {
                Spacer(minLength: 4)
                Text(hint)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
        }
    }

    private func tableHeader(_ title: String) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 65, alignment: .leading)
            ForEach(viewData.players) { player in
                playerLabel(player.index, player.name)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private func cells(title: String, values: [Int], cup: Bool, total: Bool) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(2)
                .frame(width: 65, alignment: .leading)
            ForEach(viewData.players) { player in
                let value = values.indices.contains(player.index) ? values[player.index] : nil
                Text(value.map { total || cup ? "\($0)" : signed($0) } ?? "—")
                    .font(.system(size: 14, weight: .medium).monospacedDigit())
                    .foregroundStyle(total || value == nil ? Theme.textPrimary : valueColor(value ?? 0))
                    .frame(maxWidth: .infinity)
                    .lineLimit(1)
            }
        }
        .frame(minHeight: 36)
    }

    private func summaryLine(_ title: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func playerLabel(_ index: Int, _ name: String) -> some View {
        HStack(spacing: 4) {
            if (0..<viewData.players.count).contains(index) {
                Circle().fill(playerColor(index)).frame(width: 7, height: 7)
            }
            Text(name)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
        }
    }

    private func ballBadge(_ number: Int, size: CGFloat) -> some View {
        ThreePoolNumberBall(value: number, diameter: size, prefix: "nine_record_ball")
            .overlay(Circle().strokeBorder(Theme.textPrimary.opacity(0.22), lineWidth: 1))
            .allowsHitTesting(false)
    }

    private func name(_ index: Int) -> String {
        guard viewData.players.indices.contains(index) else {
            return nineBallText("nrec_unknown", "未知")
        }
        let value = viewData.players[index].name
        return value.isEmpty ? nineBallText("nrec_unknown", "未知") : value
    }

    private func rackTitle(_ rack: NineChaseRackView) -> String {
        rack.extra > 0
            ? String(format: nineBallText("nrec_extra", "加局 %d"), rack.extra)
            : String(format: nineBallText("nine_shot_log_rack", "第 %d 局"), rack.number)
    }

    private func scores(_ values: [Int]) -> String {
        guard !values.isEmpty else { return "—" }
        let plain = viewData.scenario == .tournament || viewData.scenario == .legacy
        return values.map { plain ? "\($0)" : signed($0) }.joined(separator: "  :  ")
    }

    private func signed(_ value: Int) -> String {
        value > 0 ? "+\(value)" : "\(value)"
    }

    private func valueColor(_ value: Int) -> Color {
        value > 0 ? Color(hex: "2DBE6C") : value < 0 ? Color(hex: "E8615A") : Theme.textPrimary
    }

    private func label(_ kind: String) -> String {
        switch kind {
        case "ball_in_hand": nineBallText("nine_ball_event_ball_in_hand", "自由球")
        case "third_foul": nineBallText("nine_ball_third_foul", "三犯判负")
        case "shots": nineBallText("nrec_shots", "杆数")
        case "received": nineBallText("nrec_received", "收入")
        case "paid": nineBallText("nrec_paid", "支出")
        case "net": nineBallText("nrec_balance", "净分")
        case "pot": nineBallText("nrec_owner", "进球")
        case "foul": nineBallText("nine_ball_event_foul", "犯规")
        case "normal_win": nineBallText("nine_ball_event_normal_win", "普胜")
        case "big_gold": nineBallText("nine_ball_event_big_gold", "大金")
        case "small_gold": nineBallText("nine_ball_event_small_gold", "小金")
        case "golden_nine": nineBallText("nine_ball_event_golden_nine", "黄金九")
        case "correct": nineBallText("nine_shot_log_correct", "更正")
        case "handoff": nineBallText("nine_ball_event_handoff", "让杆")
        case "reward": nineBallText("nine_ball_folk_rewards", "指定球得分")
        case "miss": nineBallText("nine_shot_log_miss", "未进")
        case "set_breaker": nineBallText("nine_ball_current_breaker", "本局开球人")
        default: nineBallText("nrec_adjust", "调整")
        }
    }

    private func playerColor(_ index: Int) -> Color {
        switch index {
        case 0: Color(hex: "E5484D")
        case 1: Color(hex: "3B82F6")
        case 2: Color(hex: "3DA447")
        default: Color(hex: "9B6B43")
        }
    }


}

private extension View {
    func cardStyle() -> some View {
        self
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
    }
}
