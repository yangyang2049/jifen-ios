import Foundation

/// Immutable snapshots. Neither the roster nor a device-local player index is required to read a match.
public struct FootballPlayer: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let number: String
    public init(id: String, name: String, number: String) {
        self.id = id
        self.name = name
        self.number = number
    }

    public var label: String { number.isEmpty ? name : "#\(number) \(name)" }
}

public struct FootballEvent: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case goal = "GOAL", own = "OWN_GOAL", yellow = "YELLOW", second = "SECOND_YELLOW", red = "RED"
        public var scores: Bool { self == .goal || self == .own }
    }

    public var kind: Kind
    public var player: FootballPlayer?
    public var assist: FootballPlayer?
    public var elapsedSubsecondMs: Int?

    public init(kind: Kind, player: FootballPlayer? = nil, assist: FootballPlayer? = nil, elapsedSubsecondMs: Int? = nil) {
        self.kind = kind
        self.player = player
        self.assist = assist
        self.elapsedSubsecondMs = elapsedSubsecondMs
    }
}

public struct FootballReport {
    public struct Row {
        public let team: RecordTeam
        public let player: FootballPlayer
        public var goals = 0, assists = 0, own = 0, yellow = 0, red = 0
    }

    public private(set) var rows: [Row] = []
    public private(set) var events: [DetailedScoreAction] = []
    public private(set) var until = [[Int](), [Int]()]
    public private(set) var yellow = [0, 0], red = [0, 0]

    public init(_ actions: [DetailedScoreAction], five: Bool, half: Int) {
        for action in actions {
            if action.type == .reset { events.removeAll() }
            if action.operationCode == "football_adjust" || (action.scoreChange ?? 0) < 0 {
                events.removeAll { old in
                    let i = old.team == .team1 ? 0 : 1
                    return old.footballEvent?.kind.scores == true && old.scores.count > i &&
                        action.scores.count > i && old.scores[i] > action.scores[i]
                }
            } else if action.footballEvent != nil { events.append(action) }
        }
        for action in events {
            guard let event = action.footballEvent, let team = action.team, team == .team1 || team == .team2 else { continue }
            let n = team == .team1 ? 0 : 1
            let time = ((max(1, min(4, action.footballPeriod ?? 1)) - 1) * min(86400, max(1, half)) +
                min(86400, max(0, action.footballElapsedSeconds ?? 0))) * 1000 + min(999, max(0, event.elapsedSubsecondMs ?? 0))
            for i in 0...1 { until[i].removeAll { $0 <= time } }
            let actor: RecordTeam = event.kind == .own ? (n == 0 ? .team2 : .team1) : team
            if event.kind.scores {
                update(actor, event.player) { if event.kind == .own { $0.own += 1 } else { $0.goals += 1 } }
                if event.kind == .goal { update(team, event.assist) { $0.assists += 1 } }
                if until[1-n].count > until[n].count { until[1-n].removeFirst() }
            } else {
                if event.kind != .red {
                    yellow[n] += 1
                    update(team, event.player) { $0.yellow += 1 }
                }
                if event.kind != .yellow {
                    red[n] += 1
                    update(team, event.player) { $0.red += 1 }
                    if five { until[n].append(time + 120000) }
                }
            }
        }
        rows.sort { $0.goals == $1.goals ? $0.assists > $1.assists : $0.goals > $1.goals }
    }

    private mutating func update(_ team: RecordTeam, _ player: FootballPlayer?, change: (inout Row) -> Void) {
        guard let player else { return }
        if let index = rows.firstIndex(where: { $0.team == team && $0.player.id == player.id }) {
            change(&rows[index])
        } else {
            var row = Row(team: team, player: player)
            change(&row)
            rows.append(row)
        }
    }

    public func eligible(_ team: RecordTeam, _ player: FootballPlayer) -> Bool {
        !rows.contains { $0.team == team && $0.player.id == player.id && $0.red > 0 }
    }

    public func validate(_ event: FootballEvent, team: RecordTeam) -> FootballEvent? {
        var play = event
        let actor: RecordTeam = event.kind == .own ? (team == .team1 ? .team2 : .team1) : team
        if event.kind == .second { return nil }
        if let p = event.player {
            guard eligible(actor, p) else { return nil }
            if event.kind == .yellow && rows.contains(where: { $0.team == actor && $0.player.id == p.id && $0.yellow > 0 }) {
                play.kind = .second
            }
        }
        if let helper = event.assist {
            guard event.kind == .goal, let p = event.player, p.id != helper.id, eligible(team, helper) else { return nil }
        }
        return play
    }
}
