import Foundation
import XCTest
import ScoreCore
@testable import jifen

@MainActor final class PersonalRecordAccessPolicyTests: XCTestCase {
    func testCloudDetailUsesItsOwnLibraryEvenWhenLocalRecordHasTheSameID() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let identity = ParticipantIdentityStore(fileURL: root.appendingPathComponent("identity.json"))
        let libraryA = identity.ledger.libraryId
        try identity.registerRecord("same-id")
        try identity.adopt(libraryId: libraryA, accountId: "A", person: .init(id: "person-a", kind: .account))
        try identity.beginAccount("B")
        let libraryB = identity.ledger.libraryId
        try identity.recordReceived(key: "same-id", libraryId: libraryB)
        let cloud = PersonalRecordsCloudSync(fileURL: root.appendingPathComponent("cloud.json"), identity: identity,
            currentAccountID: { "B" }, scoreRecords: { [] }, timerRecords: { [] })
        await cloud.sessionDidAuthenticate(userId: "B")
        var record = PersonalRecordEnvelope(libraryId: libraryB, recordKey: "same-id", kind: "score", project: "pingpong",
            playedAt: 1, participantMode: "individual", participants: [], summary: [:], origin: .init(nativeSchemaVersion: 1),
            nativePayload: [:], assetIds: [])
        XCTAssertFalse(PersonalRecordAccessPolicy.allowsNativeRecord("same-id", identity: identity, cloud: cloud))
        XCTAssertTrue(PersonalRecordAccessPolicy.allowsCloudRecord(record, identity: identity, cloud: cloud))
        record.libraryId = libraryA
        XCTAssertFalse(PersonalRecordAccessPolicy.allowsCloudRecord(record, identity: identity, cloud: cloud))
        record.libraryId = libraryB
        cloud.markDeleted(recordKey: record.recordKey, libraryId: libraryB)
        XCTAssertFalse(PersonalRecordAccessPolicy.allowsCloudRecord(record, identity: identity, cloud: cloud))
        cloud.signedOut(explicit: false)
    }

    func testHomeAndRecordsShareCloudOnlyHistoryAndDeduplicateLocalCopies() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let identity = ParticipantIdentityStore(fileURL: root.appendingPathComponent("identity.json"))
        try identity.registerRecord("local")
        try identity.registerRecord("timer")
        let cloud = PersonalRecordsCloudSync(fileURL: root.appendingPathComponent("cloud.json"), identity: identity,
            currentAccountID: { nil }, scoreRecords: { [] }, timerRecords: { [] })
        let local = ScoreboardRecord(id: "local", gameType: .pingpong, startTime: Date(timeIntervalSince1970: 100),
            team1Name: "A", team2Name: "B", team1FinalScore: 2, team2FinalScore: 1, totalScoreChanges: 1)
        func remote(_ key: String, library: String? = nil, deleted: Bool = false) -> PersonalRecordEnvelope {
            .init(libraryId: library ?? identity.ledger.libraryId, recordKey: key, kind: "score", project: "pingpong",
                playedAt: 300_000, participantMode: "individual", participants: [],
                summary: ["leftName": .string("甲"), "rightName": .string("乙"), "leftScore": .integer(2), "rightScore": .integer(0)],
                origin: .init(platform: "android", nativeSchemaVersion: 1), nativePayload: [:], assetIds: [], deleted: deleted)
        }
        let records = RecordListSource.visibleRecords(scoreboard: [ScoreboardRecordSummary(from: local)],
            timers: [.init(id: "timer", gameType: .chess, timestamp: 200)],
            cloudRecords: [remote("local"), remote("remote-only"), remote("foreign", library: "other-account"), remote("deleted", deleted: true)],
            identity: identity, cloud: cloud)
        XCTAssertEqual(records.map(\.selectionID.recordID), ["remote-only", "timer", "local"])
        XCTAssertEqual(records.first?.presentation.title, "甲 vs 乙")
        let cloudOnly = RecordListSource.visibleRecords(scoreboard: [], timers: [], cloudRecords: [remote("remote-only")], identity: identity, cloud: cloud)
        XCTAssertEqual(cloudOnly.count, 1, "A reinstall must not leave Home empty when readable cloud history exists")
    }

    func testCatalogVisibilityInBothAccountOrdersSurvivesRelaunch() throws {
        for groupFirst in [false, true] {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let url = root.appendingPathComponent("identity.json")
            let bodies = root.appendingPathComponent("records")
            let store = ScoreboardRecordFileStore(rootURL: bodies)
            let identity = ParticipantIdentityStore(fileURL: url)
            if groupFirst {
                try identity.beginAccount("group")
                try identity.beginNewGuest()
            }
            let guest = identity.ledger.libraryId
            let projects = GameCatalog.scoreboardItems.map(\.gameType)
            let ids = Set(projects.map { "ui-fixture-" + $0.canonicalScoreboardIdentifier })
            XCTAssertEqual(ids.count, 31)
            for project in projects {
                let key = "ui-fixture-" + project.canonicalScoreboardIdentifier
                try store.save(ScoreboardRecord(
                    id: key, gameType: project, startTime: Date(), team1Name: "A", team2Name: "B",
                    team1FinalScore: 11, team2FinalScore: 8, totalScoreChanges: 19
                ))
                try identity.registerRecord(key)
            }
            func verifyAfterRestart(readable: Bool) throws -> ParticipantIdentityStore {
                let restored = ParticipantIdentityStore(fileURL: url)
                let disk = ScoreboardRecordFileStore(rootURL: bodies)
                let cloud = PersonalRecordsCloudSync(fileURL: root.appendingPathComponent("cloud.json"),
                    identity: restored, currentAccountID: { nil }, scoreRecords: { [] }, timerRecords: { [] })
                let summaries = disk.loadSummaries()
                XCTAssertEqual(summaries.count, 31)
                XCTAssertEqual(Set(summaries.map(\.id)), ids)
                XCTAssertEqual(restored.state.recordLibraries.count, 31)
                XCTAssertEqual(Set(restored.state.recordLibraries.values), [guest])
                XCTAssertTrue(restored.state.archivedLibraries.isEmpty)
                let rows = RecordListSource.visibleRecords(scoreboard: summaries, timers: [], cloudRecords: [],
                                                           identity: restored, cloud: cloud)
                XCTAssertEqual(rows.count, readable ? 31 : 0)
                XCTAssertEqual(Set(rows.map { $0.selectionID.recordID }), readable ? ids : [])
                for id in ids {
                    XCTAssertEqual(PersonalRecordAccessPolicy.allowsNativeRecord(id, identity: restored, cloud: cloud),
                                   readable, id)
                }
                if readable {
                    let detail = try XCTUnwrap(disk.loadRecord(id: "ui-fixture-basketball"))
                    XCTAssertEqual(detail.gameType, .basketball)
                    XCTAssertEqual(detail.team1FinalScore, 11)
                    XCTAssertEqual(detail.team2FinalScore, 8)
                }
                return restored
            }
            // A signed-out session gets a new guest library. Only explicit adoption
            // makes the original guest library recoverable by a returning account.
            let restoredGuest = try verifyAfterRestart(readable: true)
            try restoredGuest.adopt(libraryId: guest, accountId: "owner", person: .init(id: "owner", kind: .account))
            let owner = try verifyAfterRestart(readable: true)
            try owner.beginAccount("group")
            let other = try verifyAfterRestart(readable: false)
            try other.beginNewGuest()
            let nextGuest = try verifyAfterRestart(readable: false)
            try nextGuest.beginAccount("owner")
            let returning = try verifyAfterRestart(readable: true)
            XCTAssertEqual(returning.ledger.libraryId, guest)
        }
    }

    func testNativeEntryPointsRejectOtherAccountAndRetainedGuestScopes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let identity = ParticipantIdentityStore(fileURL: root.appendingPathComponent("identity.json"))
        let library = identity.ledger.libraryId
        try identity.registerRecord("private-a")
        try identity.adopt(libraryId: library, accountId: "A", person: .init(id: "person-a", kind: .account))
        let cloud = PersonalRecordsCloudSync(fileURL: root.appendingPathComponent("cloud.json"), identity: identity,
            currentAccountID: { nil }, scoreRecords: { [] }, timerRecords: { [] })
        XCTAssertTrue(PersonalRecordAccessPolicy.allowsNativeRecord("private-a", identity: identity, cloud: cloud))
        try identity.beginAccount("B")
        XCTAssertFalse(PersonalRecordAccessPolicy.allowsNativeRecord("private-a", identity: identity, cloud: cloud))
        try identity.beginNewGuest()
        XCTAssertFalse(PersonalRecordAccessPolicy.allowsNativeRecord("private-a", identity: identity, cloud: cloud))
    }

    func testExplicitLogoutHidesPrivateRecordsEvenWhenIdentityPersistenceFails() throws {
        for explicit in [false, true] {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let file = root.appendingPathComponent("identity.json")
            let identity = ParticipantIdentityStore(fileURL: file)
            let oldLibrary = identity.ledger.libraryId
            try identity.registerRecord("private-a")
            try identity.adopt(libraryId: oldLibrary, accountId: "A", person: .init(id: "person-a", kind: .account))
            let cloud = PersonalRecordsCloudSync(fileURL: root.appendingPathComponent("cloud.json"), identity: identity,
                currentAccountID: { nil }, scoreRecords: { [] }, timerRecords: { [] })
            XCTAssertTrue(identity.canRead(recordKey: "not-yet-indexed-legacy-a"))
            // A directory at the JSON file path deterministically rejects atomic
            // writes, without touching any shared or installed-user storage.
            try FileManager.default.removeItem(at: file)
            try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
            cloud.signedOut(explicit: explicit)
            XCTAssertEqual(PersonalRecordAccessPolicy.allowsNativeRecord("private-a", identity: identity, cloud: cloud), !explicit)
            XCTAssertEqual(identity.canRead(recordKey: "not-yet-indexed-legacy-a"), !explicit)
            XCTAssertEqual(identity.isGuest, explicit)
            if explicit {
                XCTAssertNotEqual(identity.ledger.libraryId, oldLibrary)
                XCTAssertNotNil(identity.lastError)
                XCTAssertTrue(cloud.remoteRecords.isEmpty)
            } else { XCTAssertNil(identity.lastError) }
        }
    }

    func testNativeEntryPointsHideTombstoneEvenWhileNativeFileIsRetained() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let identity = ParticipantIdentityStore(fileURL: root.appendingPathComponent("identity.json"))
        try identity.adopt(libraryId: identity.ledger.libraryId, accountId: "A", person: .init(id: "person-a", kind: .account))
        try identity.registerRecord("native-file-still-present")
        let cloud = PersonalRecordsCloudSync(fileURL: root.appendingPathComponent("cloud.json"), identity: identity,
            currentAccountID: { "A" }, scoreRecords: { [] }, timerRecords: { [] })
        await cloud.sessionDidAuthenticate(userId: "A")
        XCTAssertTrue(PersonalRecordAccessPolicy.allowsNativeRecord("native-file-still-present", identity: identity, cloud: cloud))
        cloud.markDeleted(recordKey: "native-file-still-present")
        XCTAssertFalse(PersonalRecordAccessPolicy.allowsNativeRecord("native-file-still-present", identity: identity, cloud: cloud))
        cloud.signedOut(explicit: false)
    }

    func testUnknownLegacyResumeKeepsOriginalLibraryAfterSwitchingAccounts() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let identity = ParticipantIdentityStore(fileURL: root.appendingPathComponent("identity.json"))
        let legacyLibrary = identity.ledger.libraryId
        try identity.registerLegacyResumeIfNeeded(recordKey: "first-legacy-resume", expectedLibraryId: legacyLibrary)
        try identity.adopt(libraryId: legacyLibrary, accountId: "A", person: .init(id: "person-a", kind: .account))
        try identity.beginAccount("B")
        try identity.registerLegacyResumeIfNeeded(recordKey: "another-legacy-resume", expectedLibraryId: identity.ledger.libraryId)
        XCTAssertEqual(identity.libraryId(for: "another-legacy-resume"), legacyLibrary)
        XCTAssertFalse(identity.canRead(recordKey: "another-legacy-resume"))
        XCTAssertEqual(identity.libraryId(for: "first-legacy-resume"), legacyLibrary)
    }
}
