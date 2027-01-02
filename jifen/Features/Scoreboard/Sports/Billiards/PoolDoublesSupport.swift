import Foundation
import RecordCore
import ScoreCore
import SwiftUI

// MARK: - Localization

/// Shared doubles (2V2) scoreboard translations. Keys mirror the HarmonyOS
/// `pool_doubles.json` catalog; English strings double as the fallback value.
func pairText(_ key: String, _ fallback: String) -> String {
    NSLocalizedString(key, value: fallback, comment: "")
}

/// The same actions are standalone labels in the match record.
func pairPlayerAction(_ name: String, _ action: String,
                      localization: String = Bundle.main.preferredLocalizations.first ?? "en") -> String {
    let action = action.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let last = name.last, !last.isWhitespace, !action.isEmpty else { return name + action }
    switch Locale(identifier: localization).language.languageCode?.identifier {
    case "zh", "ja", "th": return name + action
    default: return name + " " + action
    }
}

private let usesEnglishPairLabels = Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true

/// Apply only to standalone labels, never to player names or play-by-play text.
var pairBoardLabelCase: Text.Case? {
    usesEnglishPairLabels ? .uppercase : nil
}

func pairGroupVisible(solid: Int, opening: Bool, shooter: Int, side: Int) -> Bool {
    solid >= 0 || !opening || (shooter >= 0 && shooter / 2 == side)
}

func pairBoardFreeBallLabel(behind: Bool, status: String) -> String {
    guard behind && usesEnglishPairLabels else { return status }
    return pairText("pair_behind_status", "Behind the head string")
}

func pairTextFormat(_ key: String, _ fallback: String, _ args: CVarArg...) -> String {
    let format = NSLocalizedString(key, value: fallback, comment: "")
        .replacingOccurrences(of: #"%([0-9]+\$)?s"#, with: "%$1@", options: .regularExpression)
    return String(format: format, arguments: args)
}

// MARK: - Palette

extension PairDoublesPalette {
    static func team(_ side: Int) -> Color { side == 0 ? red : blue }
}

// MARK: - Derived helpers

enum PairDoublesDerive {
    /// Seats belonging to a side: red 0/1, blue 2/3; in singles mode only 0 and 2.
    static func memberSeats(side: Int, singles: Bool = false) -> [Int] {
        singles ? [side * 2] : [side * 2, side * 2 + 1]
    }

    /// Current shooter seat; -1 once the match is finished.
    static func shooter(_ match: PairMatch) -> Int {
        guard !match.done, match.next.indices.contains(match.side) else { return -1 }
        return match.next[match.side]
    }

    /// The opposing team's queued player (waiting mark).
    static func waitSeat(_ match: PairMatch) -> Int {
        guard !match.done, !match.rules.singles, match.next.indices.contains(1 - match.side) else { return -1 }
        return match.next[1 - match.side]
    }

    /// Seat taking over from a teammate's pot in one-shot-per-visit doubles; -1 otherwise.
    static func batonSeat(_ match: PairMatch) -> Int {
        guard !match.done, !match.rules.singles, !match.rules.byVisit else { return -1 }
        guard let last = match.shots.last(where: { $0.kind != .correct && $0.kind != .remaining && $0.kind != .handicap }) else { return -1 }
        let keepsTurn = last.kind == .pot || last.kind == .solid || last.kind == .stripe || last.kind == .spot
        guard keepsTurn, (last.seat >> 1) == match.side else { return -1 }
        let next = shooter(match)
        guard next >= 0, next != last.seat, (next >> 1) == match.side else { return -1 }
        return next
    }

    static func teamName(_ side: Int) -> String {
        side == 0
            ? pairText("red_team", "Red team")
            : pairText("blue_team", "Blue team")
    }

    static func displaySideName(_ match: PairMatch, side: Int) -> String {
        if match.rules.singles {
            let names = PoolDoubles.raceShotNames(match.rules)
            if names.indices.contains(side), !names[side].isEmpty {
                return names[side]
            }
        }
        return teamName(side)
    }

    static func ballIsSolid(_ number: Int) -> Bool { number < 8 }
    static func ballIsStripe(_ number: Int) -> Bool { number > 8 }

    /// Suit / open-table label shown on the rail panel.
    static func groupLabel(_ match: PairMatch) -> String {
        if match.solid >= 0 {
            return match.solid == match.side
                ? pairText("trio_solid", "Solids")
                : pairText("trio_stripe", "Stripes")
        }
        if match.opening {
            return pairText("rotation_break", "Break")
        }
        return pairText("pair_open", "Open table")
    }

    /// Whether the shooter's group has been cleared (8-ball stage).
    static func blackStage(_ match: PairMatch) -> Bool {
        PoolDoubles.groupCleared(match)
    }

    static func clearanceName(_ clearance: PairClearance) -> String {
        clearance == .breakRun
            ? pairText("pair_break_run", "Break & Run")
            : pairText("pair_table_run", "Run Out")
    }

    static func clearanceWinHint(match: PairMatch, clearance: PairClearance) -> String {
        let name = clearanceName(clearance)
        let gain = PoolDoubles.clearancePoints(match.rules, clearance: clearance)
        if PoolDoubles.showsRewardPoints(match.rules), gain != 1 {
            return pairTextFormat("pair_clearance_win_mul_hint", "Rack win · %1$@ +%2$@", name, PoolDoubles.pointText(gain))
        }
        return pairTextFormat("pair_clearance_win_hint", "Rack win · %1$@", name)
    }

    /// Scoreboard result label for one recorded shot, mirroring PairLog.
    static func shotLabel(match: PairMatch, shot: PairShot) -> String {
        if shot.opponentOnly == true {
            return pairText("pair_opponent", "Opponent balls only")
        }
        switch shot.kind {
        case .win:
            if let clearance = shot.clearance {
                let name = clearanceName(clearance)
                let pts = shot.points ?? PoolDoubles.clearancePoints(match.rules, clearance: clearance)
                if PoolDoubles.showsRewardPoints(match.rules), pts != 1 {
                    return pairTextFormat("pair_clearance_shot_mul_label", "8-ball · %1$@ +%2$@", name, PoolDoubles.pointText(pts))
                }
                return pairTextFormat("pair_clearance_shot_label", "8-ball · %1$@", name)
            }
            return pairText("trio_black", "8-ball")
        case .loss: return pairText("pair_loss", "Loss of rack")
        case .miss: return pairText("trio_switch", "Switch")
        case .blackMiss: return pairText("pair_black_miss", "Missed 8, pass play")
        case .safe: return pairText("pair_safe", "Safety")
        case .correct:
            let name = match.rules.names.indices.contains(shot.choice) ? match.rules.names[shot.choice] : ""
            return name
        case .spot: return pairText("pair_spot", "Spot the 8 and continue")
        case .foul:
            return shot.behind == true
                ? pairText("pair_behind", "Ball in hand behind the head string")
                : pairText("pair_free", "Opponent has ball in hand")
        case .accept: return pairText("pair_accept", "Accept table with ball in hand")
        case .stay: return pairText("pair_stay", "Play the cue ball from where it lies")
        case .rerack:
            if shot.choice == shot.seat {
                return pairText("pair_repeat", "Original breaker retries with a warning")
            }
            let name = match.rules.names.indices.contains(shot.choice) ? match.rules.names[shot.choice] : ""
            return pairTextFormat("pair_retry", "Opponent breaks · %1$@", name)
        case .solid: return pairText("trio_solid", "Solids")
        case .stripe: return pairText("trio_stripe", "Stripes")
        case .pot: return pairText("trio_pot_number", "Potted")
        case .handicap: return pairText("race_handicap_log", "Handicap removed")
        case .remaining: return pairTextFormat("pair_remaining_count", "%d left", shot.choice)
        }
    }

    /// Foul-reason id → localized title (mirrors pairFoulReasonResource).
    static func reasonText(_ id: String) -> String {
        switch id {
        case "noContact": return pairText("pair_no_contact", "No object ball hit")
        case "wrongFirst": return pairText("pair_wrong_first", "Wrong ball first")
        case "noRail": return pairText("pair_no_rail", "No pot or rail")
        case "doubleHit": return pairText("pair_double_hit", "Double hit")
        case "push": return pairText("pair_push", "Push shot")
        case "touch": return pairText("pair_touch", "Touched ball")
        case "moving": return pairText("pair_moving", "Balls still moving")
        case "feet": return pairText("pair_feet", "Both feet off floor")
        case "frozen": return pairText("pair_frozen", "Frozen ball foul")
        case "jumpShot": return pairText("pair_jump_shot", "Illegal jump")
        case "ballInHand": return pairText("pair_ball_in_hand", "Ball-in-hand foul")
        case "turnOrder": return pairText("pair_turn_order", "Wrong shooting order")
        case "timeout": return pairText("pair_timeout", "Shot timeout")
        default: return pairText("pair_other_reason", "Other foul")
        }
    }

    static func reasonGroupResult() -> [String] { PoolDoubles.foulResultReasons }
    static func reasonGroupAction() -> [String] { PoolDoubles.foulActionReasons }
    static func reasonGroupMatch() -> [String] { PoolDoubles.foulMatchReasons }
}

// MARK: - Rules factory

enum PairDoublesRulesFactory {
    static func fallbackNames() -> [String] {
        DefaultParticipantNames.doublesMembers
    }

    static func resolveNames(_ raw: [String]) -> [String] {
        let fallback = fallbackNames()
        return (0..<4).map { index in
            let trimmed = raw.indices.contains(index)
                ? raw[index].trimmingCharacters(in: .whitespacesAndNewlines)
                : ""
            return trimmed.isEmpty ? fallback[index] : trimmed
        }
    }

    static func make(
        names: [String],
        randomTeams: Bool,
        trackBalls: Bool,
        callBlack: Bool,
        byVisit: Bool,
        winnerBreak: Bool,
        target: Int,
        receiving: Int,
        bonus: Int,
        breakRunMultiplier: Double? = nil,
        tableRunMultiplier: Double? = nil
    ) -> PairRules {
        PairRules(
            names: resolveNames(names),
            randomTeams: randomTeams,
            trackBalls: trackBalls,
            callBlack: callBlack,
            byVisit: byVisit,
            winnerBreak: winnerBreak,
            target: target,
            receiving: receiving,
            bonus: bonus,
            breakRunMultiplier: breakRunMultiplier,
            tableRunMultiplier: tableRunMultiplier
        )
    }

    /// Copy rules with a new four-seat name list, keeping every other field.
    static func rules(named names: [String], from rules: PairRules) -> PairRules {
        var renamed = rules
        renamed.names = resolveNames(names)
        return renamed
    }
}

// MARK: - Record-support wrapper (MainAgent contract: PairDoublesRecordSupport)

/// Thin indirection over the MainAgent-provided persistence / snapshot helper so
/// the view layer references one stable name regardless of where the support
/// enum lands. Method signatures match the delivery contract exactly.
enum PairDoublesRecordCalls {
    static func makeRecord(
        match: PairMatch,
        flipped: Bool,
        recordID: String,
        startedAt: Date,
        endedAt: Date?,
        note: String?
    ) -> ScoreboardRecord {
        PairDoublesRecordSupport.makeRecord(
            match: match,
            flipped: flipped,
            recordID: recordID,
            startedAt: startedAt,
            endedAt: endedAt,
            note: note
        )
    }

    static func restore(
        extraData: [String: AnyCodable]?,
        stateSnapshot: Data?
    ) -> (match: PairMatch, flipped: Bool)? {
        PairDoublesRecordSupport.restoreFromResume(extraData: extraData, stateSnapshot: stateSnapshot)
    }

    static func syncSnapshot(
        match: PairMatch,
        flipped: Bool,
        startMs: Int64,
        endMs: Int64?,
        finished: Bool,
        themeID: String,
        fontID: String,
        scoreMultiplier: Double?,
        nameMultiplier: Double?,
        secondaryMultiplier: Double?,
        revision: UInt64
    ) -> LocalScoreboardDisplayState {
        PairDoublesRecordSupport.syncSnapshot(
            match: match,
            flipped: flipped,
            startMs: startMs,
            endMs: endMs,
            finished: finished,
            themeID: themeID,
            fontID: fontID,
            scoreMultiplier: scoreMultiplier,
            nameMultiplier: nameMultiplier,
            secondaryMultiplier: secondaryMultiplier,
            revision: revision
        )
    }

    @MainActor
    static func reopenFinished(recordID: String, startedAt: Date, endedAt: Date) -> PairMatch? {
        PairDoublesRecordSupport.reopenFinished(
            recordID: recordID,
            startedAt: startedAt,
            endedAt: endedAt
        )
    }

    static func emptyDraftCleanupNeeded(match: PairMatch) -> Bool {
        PairDoublesRecordSupport.emptyDraftCleanupNeeded(match: match)
    }
}

// MARK: - Shared drawing bits

/// Solid / stripe / black number chip used on the board and in log rows.
struct PairDoublesBallChip: View {
    let number: Int
    var diameter: CGFloat = 26
    var dimmed: Bool = false

    var body: some View {
        BilliardsNumberBall(value: dimmed ? -number : number, diameter: diameter, prefix: "pair_ball")
            .allowsHitTesting(false)
    }
}
