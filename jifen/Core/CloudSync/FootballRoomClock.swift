import Foundation
import ScoreCore

@MainActor
enum FootballRoomClock {
    private static let injuryKeys = ["firstHalfInjurySeconds", "secondHalfInjurySeconds",
                                     "extraTimeFirstHalfInjurySeconds", "extraTimeSecondHalfInjurySeconds"]

    static func invitation(_ state: FootballMatchState) -> CoScoreJSON {
        let clock = state.timer
        let fraction = state.elapsedSubsecondMilliseconds
        let anchor = clock.savedWallClockMilliseconds - (clock.isRunning && !state.isFiveAside ? Int64(fraction) : 0)
        var data: RoomFields = [
            "version": .n(2), "currentHalf": .n(clock.stage), "halfLengthSeconds": .n(clock.halfLengthSeconds),
            "extraTimeHalfLengthSeconds": .n(clock.extraHalfLengthSeconds), "elapsedSeconds": .n(clock.elapsedSeconds),
            "running": .bool(clock.isRunning),
            "periodStartedAtEpochMs": .n(state.kickedOff ? Int(max(1, anchor - Int64(clock.elapsedSeconds) * 1000)) : 0),
            "snapshotAtEpochMs": .n(Int(anchor))
        ]
        if state.isFiveAside, fraction != 0 {
            data["elapsedSubsecondMilliseconds"] = .n(fraction)
        }
        for (key, value) in zip(injuryKeys, clock.stoppageSeconds) { data[key] = .n(value) }
        return .object(data)
    }

    static func state(_ checkpoint: CoScoreS1Checkpoint) -> FootballMatchState? {
        guard [.football, .football5v5].contains(checkpoint.gameType),
              case .line(let line) = checkpoint.payload,
              let clock = checkpoint.settings.footballClock?.objectValue,
              let half = clock["currentHalf"]?.intValue, (1...4).contains(half),
              let duration = clock["halfLengthSeconds"]?.intValue, (1...86400).contains(duration) else { return nil }
        let timer = FootballTimerStateV2(stage: half, halfLengthSeconds: duration,
            extraHalfLengthSeconds: min(86400, max(0, clock["extraTimeHalfLengthSeconds"]?.intValue ?? 900)),
            elapsedSeconds: min(172800, max(0, clock["elapsedSeconds"]?.intValue ?? 0)),
            isRunning: clock["running"]?.boolValue == true,
            savedWallClockMilliseconds: Int64(clock["snapshotAtEpochMs"]?.intValue ?? 0),
            stoppageSeconds: injuryKeys.map { min(86400, max(0, clock[$0]?.intValue ?? 0)) })
        let isFiveAside = checkpoint.gameType == .football5v5
        let fraction = isFiveAside ? min(999, max(0, clock["elapsedSubsecondMilliseconds"]?.intValue ?? 0)) : 0
        return .init(leftName: line.leftName, rightName: line.rightName, leftScore: line.leftScore,
                     rightScore: line.rightScore, timer: timer, stoppageHistory: checkpoint.settings.footballInjuryHistory,
                     isFiveAside: isFiveAside,
                     kickedOff: timer.isRunning || timer.elapsedSeconds > 0 || fraction > 0
                        || (clock["periodStartedAtEpochMs"]?.intValue ?? 0) > 0,
                     sidesSwapped: line.sidesSwapped, finished: line.finished,
                     elapsedSubsecondMilliseconds: fraction)
    }

    static func apply(_ intent: FootballMatchIntent, to checkpoint: CoScoreS1Checkpoint, at time: Int64) -> CoScoreS1Checkpoint? {
        guard let state = state(checkpoint), let raw = checkpoint.settings.footballClock?.objectValue else { return nil }
        let result = FootballMatchReducer().reduce(state: state, intent: intent, at: time)
        guard result.accepted else { return nil }
        let next = result.state
        let clockRunning: Bool
        if case .addStoppage = intent {
            clockRunning = FootballMatchReducer.settleClock(state: state, at: time).timer.isRunning
        } else {
            clockRunning = next.timer.isRunning
        }
        var value = checkpoint
        let lineIntent: LineScoreIntent?
        switch intent {
        case .goal(let side): lineIntent = .pointWon(side)
        case .subtractGoal(let side): lineIntent = .adjust(side: side, delta: -1)
        case .exchangeSides: lineIntent = .exchangeSides
        case .setNames(let left, let right): lineIntent = .setNames(left: left, right: right)
        case .reset: lineIntent = .reset
        case .finish: lineIntent = .finish
        default: lineIntent = nil
        }
        if let lineIntent {
            guard let scored = CoScoringS1Bridge.apply(.line(lineIntent), to: checkpoint, at: time) else { return nil }
            value = scored
            if case .goal = intent, let last = value.actions.last?.objectValue {
                var action = last
                action["footballPeriod"] = .number(Double(next.timer.stage))
                action["footballElapsedSeconds"] = .number(Double(next.timer.elapsedSeconds))
                value.actions[value.actions.count - 1] = .object(action)
            }
        }
        var clock = raw
        clock["currentHalf"] = .number(Double(next.timer.stage))
        clock["elapsedSeconds"] = .number(Double(next.timer.elapsedSeconds))
        clock["running"] = .bool(clockRunning)
        if !next.kickedOff || (next.timer.stage != state.timer.stage && !clockRunning) {
            clock["periodStartedAtEpochMs"] = .n(0)
        } else if next.timer.stage != state.timer.stage || (raw["periodStartedAtEpochMs"]?.intValue ?? 0) == 0 {
            clock["periodStartedAtEpochMs"] = .n(Int(max(1, next.timer.savedWallClockMilliseconds)))
        }
        let fraction = next.elapsedSubsecondMilliseconds
        let anchor = next.timer.savedWallClockMilliseconds - (clockRunning && !next.isFiveAside ? Int64(fraction) : 0)
        clock["snapshotAtEpochMs"] = .number(Double(anchor))
        if next.isFiveAside {
            clock["elapsedSubsecondMilliseconds"] = fraction == 0 ? nil : .n(fraction)
        }
        for (index, key) in injuryKeys.enumerated() { clock[key] = .number(Double(next.timer.stoppageSeconds[index])) }
        value.settings.footballClock = .object(clock)
        value.settings.footballInjuryHistory = next.stoppageHistory
        return value
    }
}
