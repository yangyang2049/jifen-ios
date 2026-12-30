import Foundation
import Testing
@testable import LinkCore

struct TeamRosterTests {
    @Test func respectsUTF16LimitsWithoutSplittingACharacter() {
        let value = "a" + String(repeating: "🏀", count: 20)
        let player = TeamRosterRules.normalizePlayers([TeamPlayer(id: value, name: value)]).first
        #expect(player?.name == "a" + String(repeating: "🏀", count: 7))
        #expect(player?.id == "a" + String(repeating: "🏀", count: 17))
    }

    @Test func parsesFreeFormJielongTraditionalAndEnglishNames() {
        let input = """
        1. 10 林宇 队长
        2、1 周凱 門將
        3) Mary Jane GK
        4）Alex C
        #7 张锐
        """
        let result = TeamRosterRules.parseRoster(input)
        #expect(result.skipped == 0)
        #expect(result.players.count == 5)

        #expect(result.players[0].name == "林宇")
        #expect(result.players[0].number == "10")
        #expect(result.players[0].role == .captain)

        #expect(result.players[1].name == "周凱")
        #expect(result.players[1].number == "1")
        #expect(result.players[1].role == .goalkeeper)

        #expect(result.players[2].name == "Mary Jane")
        #expect(result.players[2].number == "")
        #expect(result.players[2].role == .goalkeeper)

        #expect(result.players[3].name == "Alex")
        #expect(result.players[3].number == "")
        #expect(result.players[3].role == .captain)

        #expect(result.players[4].name == "张锐")
        #expect(result.players[4].number == "7")
        #expect(result.players[4].role == .none)
    }

    @Test func parsesJielongWithoutJerseyNumberDoesNotEmitNumberAsPlayer() {
        let result = TeamRosterRules.parseRoster("2、周凯 门将")
        #expect(result.players.count == 1)
        #expect(result.players[0].name == "周凯")
        #expect(result.players[0].number == "")
        #expect(result.players[0].role == .goalkeeper)
    }

    @Test func csvRoundTripPreservesCommasAndQuotes() {
        let original = [
            TeamPlayer(id: "1", name: "Smith, Jr.", number: "10", role: .captain),
            TeamPlayer(id: "2", name: "O\"Neil", number: "1", role: .goalkeeper),
            TeamPlayer(id: "3", name: "张锐", number: "", role: .none),
        ]
        let csv = TeamRosterRules.rosterCsv(original)
        #expect(csv.hasPrefix("\u{FEFF}背号,姓名,位置\n"))

        let parsed = TeamRosterRules.parseRoster(csv)
        #expect(parsed.skipped == 0)
        #expect(parsed.players.count == 3)
        #expect(parsed.players[0].name == "Smith, Jr.")
        #expect(parsed.players[0].number == "10")
        #expect(parsed.players[0].role == .captain)
        #expect(parsed.players[1].name == "O\"Neil")
        #expect(parsed.players[1].number == "1")
        #expect(parsed.players[1].role == .goalkeeper)
        #expect(parsed.players[2].name == "张锐")
        #expect(parsed.players[2].number == "")
        #expect(parsed.players[2].role == .none)
    }

    @Test func deduplicatesAgainstExistingAndInputAndCountsSkipped() {
        let existing = [TeamPlayer(id: "e1", name: "林宇", number: "10", role: .captain)]
        let result = TeamRosterRules.parseRoster("10 林宇\n周凯\n周凯\nLIN", existing: existing)
        #expect(result.players.map(\.name) == ["周凯", "LIN"])
        #expect(result.skipped == 2)
    }

    @Test func normalizePlayersRepairsDuplicateIDsAndCapsAt30() {
        let duplicates = [
            TeamPlayer(id: "dup", name: "甲", number: "1", role: .none),
            TeamPlayer(id: "dup", name: "乙", number: "2", role: .none),
            TeamPlayer(id: "", name: "丙", number: "0999", role: .captain),
        ]
        let normalized = TeamRosterRules.normalizePlayers(duplicates)
        #expect(normalized.count == 3)
        #expect(Set(normalized.map(\.id)).count == 3)
        #expect(normalized[0].id == "dup")
        #expect(normalized[1].id == "p_2")
        #expect(normalized[2].id == "p_3")
        #expect(normalized[2].number == "099")

        let overLimit = (1...35).map { TeamPlayer(id: "id_\($0)", name: "Player \($0)") }
        #expect(TeamRosterRules.normalizePlayers(overLimit).count == TeamRosterRules.maxTeamPlayers)
    }

    @Test func resolveRosterHandlesIndependentClockAndSameMillisecondClear() {
        let playerA = [TeamPlayer(id: "1", name: "甲")]
        let playerB = [TeamPlayer(id: "2", name: "乙")]

        // Omitted incoming roster preserves previous roster
        let preserved = TeamRosterRules.resolveRoster(
            incomingPlayers: nil,
            incomingPlayersUpdatedAt: nil,
            recordUpdatedAt: 2000,
            previousPlayers: playerA,
            previousPlayersUpdatedAt: 1000
        )
        #expect(preserved.players == playerA)
        #expect(preserved.playersUpdatedAt == 1000)

        // Newer explicit clear wins over older roster
        let cleared = TeamRosterRules.resolveRoster(
            incomingPlayers: [],
            incomingPlayersUpdatedAt: 2000,
            recordUpdatedAt: 2000,
            previousPlayers: playerA,
            previousPlayersUpdatedAt: 1000
        )
        #expect(cleared.players == [])
        #expect(cleared.playersUpdatedAt == 2000)

        // Same millisecond tie: existing explicit clear beats non-empty incoming
        let tieKeepClear = TeamRosterRules.resolveRoster(
            incomingPlayers: playerB,
            incomingPlayersUpdatedAt: 2000,
            recordUpdatedAt: 2000,
            previousPlayers: [],
            previousPlayersUpdatedAt: 2000
        )
        #expect(tieKeepClear.players == [])
        #expect(tieKeepClear.playersUpdatedAt == 2000)

        // Same millisecond tie: incoming explicit clear beats non-empty previous
        let tieApplyClear = TeamRosterRules.resolveRoster(
            incomingPlayers: [],
            incomingPlayersUpdatedAt: 2000,
            recordUpdatedAt: 2000,
            previousPlayers: playerA,
            previousPlayersUpdatedAt: 2000
        )
        #expect(tieApplyClear.players == [])
        #expect(tieApplyClear.playersUpdatedAt == 2000)

        // Strictly newer non-empty roster beats older explicit clear
        let rebuilt = TeamRosterRules.resolveRoster(
            incomingPlayers: playerB,
            incomingPlayersUpdatedAt: 2001,
            recordUpdatedAt: 2001,
            previousPlayers: [],
            previousPlayersUpdatedAt: 2000
        )
        #expect(rebuilt.players == playerB)
        #expect(rebuilt.playersUpdatedAt == 2001)
    }

    @Test func sortRosterAndMatchesTeam() {
        let roster = [
            TeamPlayer(id: "1", name: "Charlie", number: ""),
            TeamPlayer(id: "2", name: "Bob", number: "10"),
            TeamPlayer(id: "3", name: "Alice", number: "2"),
            TeamPlayer(id: "4", name: "Aaron", number: ""),
        ]
        let sorted = TeamRosterRules.sortRoster(roster)
        #expect(sorted.map(\.name) == ["Alice", "Bob", "Aaron", "Charlie"])

        #expect(TeamRosterRules.matchesTeam(name: "星火", players: roster, query: "星"))
        #expect(TeamRosterRules.matchesTeam(name: "星火", players: roster, query: "bob"))
        #expect(TeamRosterRules.matchesTeam(name: "星火", players: roster, query: "10"))
        #expect(!TeamRosterRules.matchesTeam(name: "星火", players: roster, query: "99"))
    }
}
