import Foundation
import ScoreCore

/// Doubles use alternating team slots (0/2, 1/3). Beach volleyball stores teammates together.
struct RallyNameDraft {
    var left = ""
    var right = ""
    var players = Array(repeating: "", count: 4)

    init() {}

    init(state: RallyMatchState, gameType: ScoreCore.GameType) {
        left = state.leftName
        right = state.rightName
        if gameType == .beachVolleyball {
            if let names = state.competitionPlayerNames, names.count == 4 {
                players = names
            } else {
                players = BeachVolleyballNames.split(left) + BeachVolleyballNames.split(right)
            }
        } else if let doubles = state.doubles {
            players = (0..<4).map { doubles.playerName(at: $0) ?? "" }
        }
    }

    func commitIntent(state: RallyMatchState, gameType: ScoreCore.GameType) -> RallyMatchIntent? {
        if gameType == .beachVolleyball {
            let names = players.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard names != state.competitionPlayerNames,
                  names.prefix(2).contains(where: { !$0.isEmpty }),
                  names.suffix(2).contains(where: { !$0.isEmpty }) else { return nil }
            return .setBeachVolleyballPlayers(names)
        }

        // A doubles field already sent its own slot change. Never restore stale team names on exit.
        guard state.doubles == nil else { return nil }
        let a = left.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = right.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !a.isEmpty, !b.isEmpty, a != state.leftName || b != state.rightName else { return nil }
        return .setNames(left: a, right: b)
    }
}
