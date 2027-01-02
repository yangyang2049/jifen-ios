import Foundation
import ScoreCore

/// A new match can reuse rules, never the roster, session or match title.
@MainActor
struct SetupChoices {
    let game: GameType
    private let defaults: UserDefaults
    private let key: String

    init(_ game: GameType, scope: String = "local", defaults: UserDefaults = .standard) {
        self.game = game
        self.defaults = defaults
        key = "setupChoices.v1.\(scope).\(game.rawValue)"
    }

    func read(_ mode: String? = nil) -> SportsSetupResult? {
        guard let mode = mode ?? defaults.string(forKey: key),
              let data = defaults.data(forKey: key + "." + mode) else { return nil }
        var rules = try? JSONDecoder().decode(SportsSetupResult.self, from: data)
        // A fresh match always opens with 15 reds, including after upgrading older preferences.
        rules?.snookerInitialReds = nil
        // Align with HOS SetupMemory: a fresh 21-point match remembers the 5-serve toggle,
        // while non-21-point setups never carry it (also scrubs dirty legacy values).
        if rules?.pointsPerSet != 21 {
            rules?.pingPongServeEveryFive = nil
        }
        return rules
    }

    /// Explicit setup (preset, booking, room, group defaults) always wins over local memory.
    static func memoryChoice(
        initialSetup: SportsSetupResult?,
        memory: SetupChoices?,
        mode: String? = nil
    ) -> SportsSetupResult? {
        guard initialSetup == nil else { return nil }
        return memory?.read(mode)
    }

    func save(_ result: SportsSetupResult) {
        var rules = result
        rules.team1Name = ""
        rules.team2Name = ""
        rules.team3Name = nil
        rules.team4Name = nil
        rules.team1Player1Name = nil
        rules.team1Player2Name = nil
        rules.team1Player3Name = nil
        rules.team2Player1Name = nil
        rules.team2Player2Name = nil
        rules.team2Player3Name = nil
        rules.playerNames = nil
        rules.participantSelections = nil
        rules.matchTitle = nil
        rules.snookerInitialReds = nil
        if rules.pointsPerSet != 21 {
            rules.pingPongServeEveryFive = nil
        }
        rules.groupMatchRules = nil
        rules.startOnWatch = nil
        rules.linkedWatchSessionId = nil
        rules.doublesOpeningCourt = nil
        rules.showMatchTime = nil // Uses the existing per-sport switch.
        // Remember an explicit score-only race without changing the live match payload.
        if game == .eightBall, rules.billiardsMode == nil, rules.poolDoubles == nil, rules.rabbitConfig == nil {
            rules.billiardsMode = "race"
        }
        let mode: String
        switch game {
        case .nineBall:
            mode = result.nineBallRuleVersion == 1 ? "classic" : (result.nineBallRuleFamily ?? "folk")
        case .shuttlecock:
            mode = result.competitionFormat?.rawValue ?? CompetitionFormat.team.rawValue
        default:
            mode = result.isSingles.map { $0 ? "singles" : "doubles" } ?? "main"
        }
        guard let data = try? JSONEncoder().encode(rules) else { return }
        defaults.set(data, forKey: key + "." + mode)
        defaults.set(mode, forKey: key)
    }
}
