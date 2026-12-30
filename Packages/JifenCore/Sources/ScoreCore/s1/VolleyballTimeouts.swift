import Foundation

/// Serialized under settings.volleyballTimeouts in an S1 room. The screen side may change mid-set.
public struct VolleyballTimeout: Codable, Equatable, Sendable {
    public let setNumber: Int
    public let team: TeamID
    public let startedAt: Int64
    public let endedAt: Int64?
}

public enum VolleyballTimeoutAction: Sendable {
    case start, resume, cancel, restore, deduct
}

public struct VolleyballTimeoutIntent: Sendable {
    let action: VolleyballTimeoutAction
    let set: Int
    let team: TeamID
    let expectedStart: Int64
    let at: Int64
}

/// The ledger is kept outside the point undo stack. Replaying a rally never refunds a timeout.
public struct VolleyballTimeouts: Equatable, Sendable {
    public static let limit = 2
    public static let duration = 30
    private static let validTimes: ClosedRange<Int64> = 1...9_007_199_254_740_991
    public private(set) var events: [VolleyballTimeout] = []

    public static func supports(_ game: GameType) -> Bool { game == .volleyball || game == .airVolleyball }

    public init(_ events: [VolleyballTimeout] = []) {
        guard events.count <= 5 * 2 * Self.limit else { return }
        for event in events {
            guard (1...5).contains(event.setNumber), Self.validTimes.contains(event.startedAt),
                  event.endedAt.map({ $0 >= event.startedAt && Self.validTimes.contains($0) }) ?? true,
                  self.events.isEmpty || self.events.last?.endedAt != nil,
                  remaining(event.team, in: event.setNumber) > 0 else {
                self.events = []
                return
            }
            self.events.append(event)
        }
    }

    public func remaining(_ team: TeamID, in set: Int) -> Int {
        Self.limit - events.filter { $0.setNumber == set && $0.team == team }.count
    }

    public func active(in set: Int) -> VolleyballTimeout? {
        guard let last = events.last, last.setNumber == set, last.endedAt == nil else { return nil }
        return last
    }

    public func intent(_ action: VolleyballTimeoutAction, team: TeamID, set: Int, at: Int64) -> VolleyballTimeoutIntent {
        let last = events.last { $0.team == team && $0.setNumber == set }
        return .init(action: action, set: set, team: team, expectedStart: last?.startedAt ?? 0, at: at)
    }

    public func applying(_ intent: VolleyballTimeoutIntent, game: GameType, state: RallyMatchState) -> Self? {
        let (team, set, at) = (intent.team, intent.set, intent.at)
        guard Self.supports(game), !state.finished, state.currentSet == set, (1...5).contains(set),
              Self.validTimes.contains(at) else { return nil }
        let last = events.lastIndex { $0.team == team && $0.setNumber == set }
        guard (last.map { events[$0].startedAt } ?? 0) == intent.expectedStart else { return nil }
        var next = self
        if let active = active(in: set) {
            guard active.team == team, intent.action == .resume || intent.action == .cancel else { return nil }
            next.events.removeLast()
            if intent.action == .resume {
                next.events.append(.init(setNumber: set, team: team, startedAt: active.startedAt,
                                         endedAt: max(at, active.startedAt)))
            }
        } else {
            switch intent.action {
            case .restore:
                guard let last else { return nil }
                next.events.remove(at: last)
            case .start, .deduct:
                guard remaining(team, in: set) > 0 else { return nil }
                next.events.append(.init(setNumber: set, team: team, startedAt: at,
                                         endedAt: intent.action == .deduct ? at : nil))
            default: return nil
            }
        }
        return next
    }

    public func rest(game: GameType, state: RallyMatchState) -> OfficialBreakState? {
        guard Self.supports(game), !state.finished, let active = active(in: state.currentSet) else { return nil }
        return OfficialBreakState(
            sport: game == .volleyball ? .volleyball : .airVolleyball, kind: .timeout,
            durationSeconds: Self.duration, source: .administrative, subjectName: active.team == .team0 ? state.leftName : state.rightName,
            nowMilliseconds: active.startedAt
        )
    }
}
