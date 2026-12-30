import XCTest
import LinkCore
@testable import jifen

@MainActor
final class TeamRosterSyncTests: XCTestCase {
    private let player = TeamPlayer(id: "p1", name: "Test Keeper", number: "01", role: .goalkeeper)

    private func withNames(_ run: (CommonNamesManager, UserDefaults) throws -> Void) throws {
        let suite = "TeamRosterSyncTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try run(CommonNamesManager(userDefaults: defaults), defaults)
    }

    func testLegacyNamesPersistWithRosterAndRejectStaleEdits() throws {
        try withNames { names, defaults in
            defaults.set(["North Stars"], forKey: "commonTeamNames")
            let legacy = try XCTUnwrap(names.teamEntries().first)
            XCTAssertTrue(legacy.players.isEmpty)
            XCTAssertEqual(legacy.playersUpdatedAt, 0)
            try names.saveRoster([player], for: legacy)
            let restored = CommonNamesManager(userDefaults: defaults)
            let saved = try XCTUnwrap(restored.teamEntries().first)
            XCTAssertEqual(saved.id, legacy.id)
            XCTAssertEqual(saved.players, [player])
            XCTAssertGreaterThan(saved.playersUpdatedAt, 0)
            XCTAssertThrowsError(try names.saveRoster([], for: legacy))
            try restored.saveRoster([], for: saved)
            let cleared = try XCTUnwrap(names.teamEntries().first)
            XCTAssertTrue(cleared.players.isEmpty)
            XCTAssertGreaterThan(cleared.playersUpdatedAt, saved.playersUpdatedAt)
        }
    }

    func testRenameOnPhoneAndWatchKeepsIdentityButRecreationDoesNot() throws {
        try withNames { names, _ in
            let initial = try names.addTeam("North Stars", players: [player])
            try names.updateName(oldName: initial.name, newName: "South Stars", type: .team)
            let result = names.applyWatchMutations([
                .init(kind: .rename, nameType: .team, originalName: "South Stars", newName: "West Stars")
            ])
            XCTAssertEqual(result.snapshot.teams, ["West Stars"])
            XCTAssertTrue(result.snapshot.players.isEmpty)
            let renamed = try XCTUnwrap(names.teamEntries().first)
            XCTAssertEqual(renamed.id, initial.id)
            XCTAssertEqual(renamed.players, [player])
            XCTAssertFalse(String(decoding: try JSONEncoder().encode(result.snapshot), as: UTF8.self).contains(player.name))
            names.removeName(renamed.name, type: .team)
            let replacement = try names.addTeam(renamed.name, players: [])
            XCTAssertNotEqual(replacement.id, initial.id)
            XCTAssertTrue(replacement.players.isEmpty)
            XCTAssertThrowsError(try names.saveRoster([player], for: renamed))
        }
    }

    func testRosterOwnerMigrationAndIsolation() throws {
        try withNames { names, defaults in
            let guest = try names.addTeam("North Stars", players: [player])
            names.selectRosterOwner("owner-a", adoptGuest: true)
            let first = try XCTUnwrap(names.teamEntries().first)
            XCTAssertEqual(first.players, [player])
            XCTAssertThrowsError(try names.saveRoster([], for: guest))
            names.selectRosterOwner(nil)
            XCTAssertEqual(names.teamEntries().first?.players, [])
            let restored = CommonNamesManager(userDefaults: defaults)
            restored.selectRosterOwner("owner-a")
            XCTAssertEqual(restored.teamEntries(), [first])
            restored.selectRosterOwner("owner-b")
            let second = try XCTUnwrap(restored.teamEntries().first)
            XCTAssertNotEqual(first.id, second.id)
            XCTAssertTrue(second.players.isEmpty)
            XCTAssertThrowsError(try restored.saveRoster([], for: first))
        }
    }

    func testAccountRoundTripRecoversOnlyPendingChanges() throws {
        try withNames { names, defaults in
            names.selectRosterOwner("owner-a")
            let pending = try names.addTeam("West", players: [player])
            let synced = try names.addTeam("North", players: [player])
            let cleared = try names.addTeam("East", players: [player])
            names.acknowledgeRosters(["north": synced.playersUpdatedAt, "east": cleared.playersUpdatedAt])
            try names.saveRoster([], for: cleared)
            names.replaceTeamsForAccount("owner-b", restoringPending: true)
            XCTAssertTrue(names.teamEntries().isEmpty)
            let other = try names.addTeam("West", players: [TeamPlayer(id: "2", name: "Other")])
            let restored = CommonNamesManager(userDefaults: defaults)
            restored.replaceTeamsForAccount("owner-a", restoringPending: true)
            XCTAssertEqual(restored.teamEntries().map(\.name), ["East", "West"])
            XCTAssertEqual(restored.teamEntries().last, pending)
            XCTAssertEqual(restored.teamEntries().first?.players, [])
            restored.replaceTeamsForAccount("owner-b", restoringPending: true)
            XCTAssertEqual(restored.teamEntries(), [other])
            restored.replaceTeamsForAccount("owner-a", restoringPending: false)
            XCTAssertTrue(restored.teamEntries().isEmpty)
        }
    }

    func testWatchDeleteAndRecreateInOneBatchClearsRoster() throws {
        try withNames { names, _ in
            let team = try names.addTeam("West", players: [player])
            _ = names.applyWatchMutations([
                .init(kind: .delete, nameType: .team, originalName: "West"),
                .init(kind: .add, nameType: .team, newName: "West")
            ])
            let replacement = try XCTUnwrap(names.teamEntries().first)
            XCTAssertNotEqual(replacement.id, team.id)
            XCTAssertTrue(replacement.players.isEmpty)
            XCTAssertGreaterThan(replacement.playersUpdatedAt, team.playersUpdatedAt)
        }
    }

    func testCloudWireOmitsUnownedFieldsAndEncodesExplicitClear() throws {
        let team = SavedTeamEntry(id: "t", name: "West", players: [player], playersUpdatedAt: 40, playersOwnerId: "A")
        var record = CloudNameRecord(type: "TEAM", name: "West", useCount: 1, lastUsed: 80, createTime: 1, updatedAt: 80)
        record.captureRoster(team, owner: "A")
        XCTAssertEqual(record.playersUpdatedAt, 40)
        XCTAssertEqual(record.updatedAt, 80)
        let wire = try JSONEncoder().encode(record)
        XCTAssertEqual(try JSONDecoder().decode(CloudNameRecord.self, from: wire).players, [player])
        record.captureRoster(team, owner: "B")
        let isolated = String(decoding: try JSONEncoder().encode(record), as: UTF8.self)
        XCTAssertFalse(isolated.contains("players"))
        let empty = SavedTeamEntry(id: "new", name: "West", playersOwnerId: "B")
        record.captureRoster(empty, owner: "B", deletedAt: 60)
        record.captureRoster(empty, owner: "B")
        XCTAssertEqual(record.players, [])
        XCTAssertEqual(record.playersUpdatedAt, 60)
        XCTAssertEqual(record.resolvedRoster(previous: team).players, [])
        record.type = "PLAYER"
        record.captureRoster(team, owner: "A")
        XCTAssertNil(record.players)
        XCTAssertNil(record.playersUpdatedAt)
    }

    func testLegacyResponsePreservesRosterAndClearWinsTie() throws {
        let raw = #"{"type":"TEAM","name":"West","useCount":1,"lastUsed":80,"createTime":1,"updatedAt":80}"#
        var record = try JSONDecoder().decode(CloudNameRecord.self, from: Data(raw.utf8))
        let team = SavedTeamEntry(id: "t", name: "West", players: [player], playersUpdatedAt: 40)
        XCTAssertEqual(record.resolvedRoster(previous: team).players, [player])
        record.players = []
        record.playersUpdatedAt = 39
        XCTAssertEqual(record.resolvedRoster(previous: team).players, [player])
        record.playersUpdatedAt = 40
        XCTAssertEqual(record.resolvedRoster(previous: team).players, [])
    }
}
