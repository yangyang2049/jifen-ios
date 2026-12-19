import XCTest
import ScoreCore
import RecordCore
@testable import jifen

@MainActor
final class UnoRoomSettlementTests: XCTestCase {
    private var suite: String?
    private var directory: URL?

    override func tearDown() {
        if let directory { try? FileManager.default.removeItem(at: directory) }
        if let suite { UserDefaults().removePersistentDomain(forName: suite) }
        super.tearDown()
    }

    private func state(seat: Int = 0, points: Int = 0, target: Int = 500) -> CoScoreProjectState {
        let gameState: CoScoreJSON = .object([
            "participants": .array([0, 1].map { i in
                .object(["id": .string("p\(i)"), "name": .string("P\(i)"), "score": .n(i == seat ? points : 0)])
            }),
            "finished": .bool(false),
            "minScore": .n(-9999), "maxScore": .n(9999)
        ])
        return CoScoreProjectState(codec: "s3.multi.v1", payload: .object([
            "uno": .object(["targetScore": .n(target), "roundCount": .n(0), "rounds": .object([:])]),
            "cardSeries": .object(["revision": .n(0), "actionCount": .n(0)]),
            "manualEnd": .bool(false),
            "intentTimeline": .array([]),
            "participants": .array([]),
            "metadataTitle": .null,
            "sessionId": .string("s3.multi.v1"),
            "ruleFamily": .string("S3_MULTI_PARTICIPANT"),
            "reducerType": .string("s3/multi"),
            "schema": .n(20),
            "status": .string("LIVE"),
            "version": .n(0),
            "gameType": .string("uno"),
            "customAdjustEnabled": .bool(false),
            "state": gameState,
            "replaySeedState": gameState
        ]))
    }

    private func session() throws -> (CoScoringSession, CoScorePendingJournal, UserDefaults) {
        let suite = "uno-room-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        self.suite = suite; self.directory = directory
        let journal = CoScorePendingJournal(directory: directory)
        let session = CoScoringSession(defaults: defaults, currentAccount: { "acct" }, requestTicket: { _, _ in
            throw CancellationError()
        }, pendingJournal: journal)
        return (session, journal, defaults)
    }

    private func bind(_ session: CoScoringSession, _ project: CoScoreProjectState, write: Bool = true) {
        let match = CoScoreSnapshot(matchId: "match", revision: 5, red: 0, blue: 0, started: true,
            gameType: "uno", guestWriteAllowed: write, guestSeatId: write ? "seat-1" : nil,
            projectState: project, participants: [], projectStartRevision: 0)
        session.debugBindRoom(.init(matchId: "match", shortCode: "123456", shortCodeExpiry: 0,
            role: write ? .guest : .host, gameType: "uno", started: true, guestWriteAllowed: write,
            guestSeatId: write ? "seat-1" : nil, protocolVersion: 2, redName: "P0", blueName: "P1"), snapshot: match)
    }

    private func envelope(_ type: WsMessageType, _ snapshot: CoScoreSnapshot) throws -> WsEnvelope {
        let data = try JSONEncoder().encode(snapshot.projectState!)
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        guard payload["payload"] != nil, payload["codec"] != nil else { return try XCTUnwrap(nil as WsEnvelope?) }
        payload = ["matchId": "match", "revision": snapshot.revision, "started": true,
            "guestWriteAllowed": true, "guestSeatId": "seat-1", "projectState": payload,
            "projectStartRevision": 0, "scores": ["red": 0, "blue": 0]]
        return WsEnvelope(type: type.rawValue, payload: type == .coScoreProjectConflict ? ["snapshot": payload] : payload, timestamp: 0)
    }

    private func snapshot(_ project: CoScoreProjectState, revision: Int) -> CoScoreSnapshot {
        .init(matchId: "match", revision: revision, red: 0, blue: 0, started: true, gameType: "uno",
            guestWriteAllowed: true, guestSeatId: "seat-1", projectState: project, projectStartRevision: 0)
    }

    func testRoomFinishShowsTwoGamesAndWinsWhileRetainingLastGamePoints() throws {
        let rules = MultiRoomRules(game: "uno")
        var root = try XCTUnwrap(state(target: 10).payload.objectValue)
        for seat in 0...1 {
            root = try XCTUnwrap(rules.apply(.uno(seat: seat, numbers: 0, actions: 1, wild40: 0, wild50: 0),
                                             to: root, at: 100 + 10 * seat))
            root = try XCTUnwrap(rules.apply(.sport(seat == 0 ? "next_game" : "finish", 0, 0),
                                             to: root, at: 101 + 10 * seat))
        }
        let projection = try XCTUnwrap(rules.project(root))
        XCTAssertTrue(projection.finished)
        XCTAssertEqual(projection.scores, [1, 1])
        XCTAssertEqual(projection.sport["currentSet"], .integer(2))
        XCTAssertEqual(rules.roomSeries(root)?.current.map(\.score), [0, 20])
    }

    func testStaleRoundDropsQueuedFollowUpAndLocksOldDecision() throws {
        let (session, _, _) = try session()
        let state = state(target: 20)
        bind(session, state)
        let adapter = try XCTUnwrap(NativeSpecialtyRoomCatalog.adapter(for: "uno")) as NativeSpecialtyAdapter
        let bridge = try XCTUnwrap(NativeRoomProjectBridge(adapter: adapter, snapshot: snapshot(state, revision: 5), session: session))
        defer { bridge.detach() }
        let action = SpecialtyAction.uno(seat: 0, numbers: 10, actions: 0, wild40: 0, wild50: 0)
        XCTAssertNotNil(adapter.rules.revisionKey(adapter.data(state)!, action: action))
        let opening = bridge.projected
        XCTAssertTrue(bridge.submitSpecialty(action, from: opening))
        XCTAssertTrue(bridge.submitSpecialty(.playerEdit(seat: 0, name: "Edited", score: nil), from: opening))
        XCTAssertEqual(bridge.pendingCount, 2)
        let sent = try XCTUnwrap(session.debugSentCommits.first)
        let round = try XCTUnwrap(adapter.data(sent.projectState))
        XCTAssertEqual(adapter.rules.project(round)?.scores, [10, 0])
        // Another device settled and opened a new game, whose score is again [0, 0].
        let initialRoom = try XCTUnwrap(adapter.data(state))
        let winning = SpecialtyAction.uno(seat: 0, numbers: 20, actions: 0, wild40: 0, wild50: 0)
        let next = try XCTUnwrap(adapter.rules.apply(.sport("next_game", 0, 0), to: try XCTUnwrap(adapter.rules.apply(winning, to: initialRoom, at: 100)), at: 101))
        XCTAssertNotNil(adapter.rules.revisionKey(next, action: action))
        let nextProject = CoScoreProjectState(codec: adapter.rules.codec, payload: .object(next))
        session.debugReceive(try envelope(.coScoreProjectConflict, snapshot(nextProject, revision: 7)))
        XCTAssertEqual(adapter.rules.project(adapter.data(bridge.projected)!)?.scores, [0, 0])
        XCTAssertEqual(bridge.pendingCount, 0)
        XCTAssertNotNil(bridge.rejectedRoundAction)
        XCTAssertNil(journalAt(session)?.head)
        XCTAssertEqual(session.debugSentCommits.count, 1)
        XCTAssertFalse(bridge.submitSpecialty(action, from: opening))
        XCTAssertEqual(bridge.pendingCount, 0)
        // A new visible decision is allowed only after acknowledging the rejection.
        bridge.acknowledgeRoundRejection(try XCTUnwrap(bridge.rejectedRoundAction))
        XCTAssertTrue(bridge.submitSpecialty(action, from: bridge.projected))
        XCTAssertEqual(adapter.rules.project(adapter.data(bridge.projected)!)?.scores, [10, 0])
        XCTAssertEqual(bridge.pendingCount, 1)
    }

    func testStaleSettlementDoesNotTurnIntoAnotherWinnerOrReplayIntoNextGame() throws {
        let state = state(target: 20)
        let adapter = try XCTUnwrap(NativeSpecialtyRoomCatalog.adapter(for: "uno")) as NativeSpecialtyAdapter
        let original = try XCTUnwrap(adapter.rules.apply(.uno(seat: 0, numbers: 20, actions: 0, wild40: 0, wild50: 0), to: adapter.data(state)!, at: 100))
        let next = try XCTUnwrap(adapter.rules.apply(.sport("next_game", 0, 0), to: original, at: 101))
        XCTAssertEqual(RoomCardProgress.read(next)?.unoGames?.count, 1)
        XCTAssertEqual(adapter.rules.project(next)?.sport["currentSet"], .integer(2))
        let seatTwo = SpecialtyAction.uno(seat: 1, numbers: 20, actions: 0, wild40: 0, wild50: 0)
        XCTAssertNotEqual(adapter.rules.revisionKey(adapter.data(state)!, action: seatTwo),
                          adapter.rules.revisionKey(next, action: seatTwo))
        // Resets return to hand zero, but the reset version still distinguishes the two.
        let rules = try XCTUnwrap(adapter.rules as? MultiRoomRules)
        var board = try XCTUnwrap(rules.seed(SportsSetupResult(team1Name: "A", team2Name: "B"), at: 100))
        let beforeReset = rules.revisionKey(board, action: seatTwo)
        board["resetAtVersion"] = .n(99)
        XCTAssertNotEqual(beforeReset, rules.revisionKey(board, action: seatTwo))
    }

    private func journalAt(_ session: CoScoringSession) -> CoScorePendingRoomRecord? {
        guard let identity = session.currentPendingIdentity() else { return nil }
        return session.pendingJournal.load(for: identity)
    }

    func testMultiRoomScoreEditAndCompactionPreserveCoreBounds() throws {
        let rules = MultiRoomRules(game: "multi_scoreboard")
        var setup = SportsSetupResult(team1Name: "Red", team2Name: "Blue")
        setup.playerCount = 3; setup.playerNames = ["A", "B", "C"]
        var root = try XCTUnwrap(rules.seed(setup, at: 100))
        root = try XCTUnwrap(rules.apply(.playerEdit(seat: 0, name: "Edited", score: 20_000), to: root, at: 101))
        XCTAssertEqual(rules.project(root)?.scores, [9999, 0, 0])
        XCTAssertEqual(rules.project(root)?.names.first, "Edited")
        for n in 0..<256 {
            root = try XCTUnwrap(rules.apply(.score(seat: 1, delta: 1), to: root, at: 102 + n))
        }
        XCTAssertEqual(rules.project(root)?.scores, [9999, 256, 0])
        XCTAssertEqual(root["intentTimeline"]?.arrayValue?.count, 256)
        XCTAssertEqual(root["replaySeedState"]?["participants"]?.arrayValue?.first?["score"]?.roomInt, 9999)
        XCTAssertEqual(root["replaySeedState"]?["participants"]?.arrayValue?.first?["name"]?.stringValue, "Edited")
    }

    func testScoreConflictsRetainEveryScoreAndDoNotOpenAnotherRound() throws {
        let (session, _, _) = try session()
        let adapter = try XCTUnwrap(NativeSpecialtyRoomCatalog.adapter(for: "multi_scoreboard")) as NativeSpecialtyAdapter
        var setup = SportsSetupResult(team1Name: "Red", team2Name: "Blue")
        setup.playerCount = 3; setup.playerNames = ["A", "B", "C"]
        let seed = try XCTUnwrap(adapter.rules.seed(setup, at: 100))
        let state = CoScoreProjectState(codec: adapter.rules.codec, payload: .object(seed))
        bind(session, state)
        let bridge = try XCTUnwrap(NativeRoomProjectBridge(adapter: adapter, snapshot: snapshot(state, revision: 5), session: session))
        defer { bridge.detach() }
        let opening = bridge.projected
        XCTAssertTrue(bridge.submitSpecialty(.score(seat: 0, delta: 2), from: opening))
        XCTAssertTrue(bridge.submitSpecialty(.score(seat: 1, delta: 3), from: opening))
        let other = try XCTUnwrap(adapter.rules.apply(.score(seat: 2, delta: 4), to: seed, at: 104))
        let incoming = CoScoreProjectState(codec: adapter.rules.codec, payload: .object(other))
        session.debugReceive(try envelope(.coScoreProjectConflict, snapshot(incoming, revision: 7)))
        XCTAssertEqual(adapter.rules.project(adapter.data(bridge.projected)!)?.scores, [2, 3, 4])
        XCTAssertEqual(bridge.pendingCount, 2)
        XCTAssertNil(bridge.rejectedRoundAction)
        XCTAssertNil(adapter.rules.project(adapter.data(bridge.projected)!)?.sport["unoRoundCount"])
    }
}
