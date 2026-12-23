import Foundation

public struct FootballShootingTrainingReducer: DomainReducer {
    public init() {}

    public func reduce(
        state: FootballShootingTrainingState,
        intent: FootballShootingTrainingIntent,
        at epochMilliseconds: Int64
    ) -> ReduceResult<FootballShootingTrainingState, FootballShootingTrainingEvent> {
        let session = FootballShootingTrainingSession(
            mode: state.mode,
            startTime: state.startTime,
            shots: state.shots,
            earlierCounts: state.earlierCounts,
            finished: state.finished
        )
        let result = reduce(state: session, intent: intent, at: epochMilliseconds)
        guard result.accepted else {
            return .init(state: state, accepted: false, reason: result.reason)
        }
        let next = result.state
        return .init(
            state: FootballShootingTrainingState(
                mode: next.mode,
                startTime: next.startTime,
                shots: next.shots,
                earlierCounts: next.earlierCounts,
                finished: next.finished
            ),
            events: result.events
        )
    }

    public func reduce(
        state: FootballShootingTrainingSession,
        intent: FootballShootingTrainingIntent,
        at epochMilliseconds: Int64,
        shotID: UUID? = nil
    ) -> ReduceResult<FootballShootingTrainingSession, FootballShootingTrainingEvent> {
        guard !state.finished || intent == .reset else {
            return .rejected(state: state, reason: "Already finished")
        }

        var shots = state.shots
        var finished = state.finished

        func makeSession(
            startTime: Date = state.startTime,
            shots: [FootballShootingShot]
        ) -> FootballShootingTrainingSession {
            FootballShootingTrainingSession(
                mode: state.mode,
                startTime: startTime,
                shots: shots,
                earlierCounts: state.earlierCounts,
                finished: finished
            )
        }

        switch intent {
        case .recordShot(let category, let made):
            if let fixed = state.mode.fixedCategory {
                guard category == fixed else {
                    return .rejected(state: state, reason: "Category does not match mode")
                }
            }
            guard epochMilliseconds >= 0,
                  (Int64.min / 8 ... Int64.max / 8).contains(epochMilliseconds) else {
                return .rejected(state: state, reason: "Invalid shot timestamp")
            }
            let timestamp = Date(timeIntervalSince1970: Double(epochMilliseconds) / 1_000)
            guard Int64(exactly: (timestamp.timeIntervalSince1970 * 1_000).rounded()) == epochMilliseconds else {
                return .rejected(state: state, reason: "Invalid shot timestamp")
            }
            shots.append(
                FootballShootingShot(id: shotID, category: category, made: made, timestamp: timestamp)
            )
            let next = makeSession(shots: shots)
            return .init(
                state: next,
                events: [.shotRecorded(category: category, made: made, counts: next.counts)]
            )

        case .undoLastShot:
            guard !shots.isEmpty else {
                return .rejected(state: state, reason: "No retained shot to undo")
            }
            let removed = shots.removeLast()
            let next = makeSession(shots: shots)
            return .init(
                state: next,
                events: [.shotUndone(category: removed.category, made: removed.made, counts: next.counts)]
            )

        case .undoTargeted(let category, let made):
            guard let index = shots.lastIndex(where: {
                $0.category == category && $0.made == made
            }) else {
                return .rejected(state: state, reason: "No matching shot to undo")
            }
            let removed = shots.remove(at: index)
            let next = makeSession(shots: shots)
            return .init(
                state: next,
                events: [.shotUndone(category: removed.category, made: removed.made, counts: next.counts)]
            )

        case .finish:
            let counts = FootballShootingTrainingCounts.build(from: shots, earlier: state.earlierCounts)
            guard counts.totalShots > 0 else {
                return .rejected(state: state, reason: "No shots recorded")
            }
            finished = true
            let next = makeSession(shots: shots)
            return .init(state: next, events: [.finished(counts: next.counts)])

        case .reset:
            let startTime = Date(timeIntervalSince1970: Double(epochMilliseconds) / 1_000)
            return .init(
                state: FootballShootingTrainingSession(mode: state.mode, startTime: startTime),
                events: [.reset]
            )
        }
    }
}
