import XCTest
import ScoreCore
@testable import jifen

@MainActor
final class CoScoringProtocolTests: XCTestCase {
    func testCardRoomsKeepRoundsAcrossNextGameAndPublishFinalStandings() throws {
        for game in ["guandan", "shengji", "uno"] {
            let adapter = try XCTUnwrap(NativeSpecialtyRoomCatalog.adapter(for: game))
            var setup = SportsSetupResult(team1Name: "Red", team2Name: "Blue")
            setup.playerCount = 2
            setup.playerNames = ["Red", "Blue"]
            setup.targetScore = 20
            var root = try XCTUnwrap(adapter.rules.seed(setup, at: 100))
            func win() throws {
                let action: SpecialtyAction
                if game == "uno" {
                    action = .uno(seat: 0, numbers: 20, actions: 0, wild40: 0, wild50: 0)
                } else {
                    var body = try XCTUnwrap(root["game"]?.objectValue)
                    var state = try XCTUnwrap(body["state"]?.objectValue)
                    if game == "guandan" {
                        var team = try XCTUnwrap(state["redTeam"]?.objectValue)
                        team["currentRank"] = .string("A")
                        state["redTeam"] = .object(team)
                        state["phase"] = .string("PLAYING")
                        state["lastRoundWinner"] = .string("RED")
                        state["aStageTeam"] = .string("RED")
                        state["isInAStage"] = .bool(true)
                        action = .sport("settle", 0, 3)
                    } else {
                        state["leftIdx"] = .n(12)
                        state["dealerLeft"] = .bool(true)
                        action = .sport("settle", 0, 1)
                    }
                    body["state"] = .object(state)
                    root["game"] = .object(body)
                }
                root = try XCTUnwrap(adapter.rules.apply(action, to: root, at: 200))
                let view = try XCTUnwrap(adapter.rules.project(root))
                XCTAssertFalse(view.finished, game)
                XCTAssertTrue(view.controls.contains { $0.action == .sport("next_game", 0, 0) }, game)
            }
            try win()
            root = try XCTUnwrap(adapter.rules.apply(.sport("next_game", 0, 0), to: root, at: 300))
            XCTAssertNil(adapter.rules.apply(.sport("next_game", 0, 0), to: root, at: 301), game)
            let earlyEnd = try XCTUnwrap(adapter.rules.apply(.sport("finish", 0, 0), to: root, at: 302))
            let single = try XCTUnwrap(adapter.rules.project(earlyEnd))
            XCTAssertTrue(single.finished, game)
            XCTAssertEqual(single.scores[0], game == "uno" ? 20 : game == "guandan" ? 14 : 15, game)
            try win()
            root = try XCTUnwrap(adapter.rules.apply(.sport("finish", 0, 0), to: root, at: 400))
            let frame = try XCTUnwrap(adapter.display(.init(codec: adapter.rules.codec, payload: .object(root))))
            XCTAssertEqual(frame.sportInt("currentSet"), 2, game)
            XCTAssertEqual(frame.result?.ended, true, game)
            XCTAssertEqual(game == "uno" ? frame.players?.first?.score : frame.teams.first?.sets, 2, game)
            let record = try XCTUnwrap(CoScoringRoomRecord.make(id: UUID(), gameType: game,
                project: .init(codec: adapter.rules.codec, payload: .object(root)), end: Date()))
            XCTAssertEqual(record.team1FinalScore, 2, game)
            XCTAssertEqual(ScoreboardRecordPresentation(record: record).recap.count, 2, game)
        }
    }

    private func jsonObject(_ text: String) throws -> [String: Any] {
        let data = Data(text.utf8)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// JSONSerialization 的 0/1 是 NSNumber，true/false 是 CFBoolean；不能互读。
    func testBooleanBridgingDistinguishesZeroOneFromTrueFalse() throws {
        let raw = try jsonObject(#"{"started":true,"one":1,"zero":0,"flagFalse":false}"#)
        XCTAssertEqual(CoScoreJSON(any: raw["started"]!), .bool(true))
        XCTAssertEqual(CoScoreJSON(any: raw["flagFalse"]!), .bool(false))
        XCTAssertEqual(CoScoreJSON(any: raw["one"]!), .number(1))
        XCTAssertEqual(CoScoreJSON(any: raw["zero"]!), .number(0))
        XCTAssertEqual(coScoreJSONBool(raw["started"]), true)
        XCTAssertEqual(coScoreJSONBool(raw["flagFalse"]), false)
        XCTAssertNil(coScoreJSONBool(raw["one"]))
        XCTAssertNil(coScoreJSONBool(raw["zero"]))
    }

    func testRoomOverviewUsesCurrentSnapshotAndLimitsScoresAfterFourPlayers() throws {
        var frame = try XCTUnwrap(CoScoreSnapshot.parse([
            "matchId": "current", "gameType": "multi_score", "started": true
        ]))
        func exports(playerCount: Int) -> [CoScoreJSON] {
            let teams = (0..<playerCount).map { index -> [String: Any] in
                ["id": "player_\(index)", "name": "P\(index)", "score": index, "order": index]
            }
            return [CoScoreJSON(any: ["metadata": ["displayState": [
                "schemaVersion": 1, "gameType": "multi_score", "layoutKind": "multi_grid",
                "updatedAt": 1, "teams": teams
            ]]])]
        }
        frame.participants = exports(playerCount: 4)
        XCTAssertEqual(CoScoringRoomScorePreview(snapshot: frame, matchID: "current", gameType: nil).visible.count, 4)
        frame.participants = exports(playerCount: 5)
        let preview = CoScoringRoomScorePreview(snapshot: frame, matchID: "current", gameType: nil)
        XCTAssertEqual(preview.visible.map(\.name), ["P0", "P1", "P2"])
        XCTAssertEqual(preview.remaining, 2)
        XCTAssertTrue(CoScoringRoomScorePreview(snapshot: frame, matchID: "previous", gameType: nil).entries.isEmpty)
    }

    func testRecoveryKeepsConfirmedPlayerOrderAndClearsScoresOnProjectChange() throws {
        let suite = "room-scores-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func makeSession() -> CoScoringSession {
            CoScoringSession(defaults: defaults, currentAccount: { "preview" }) { _, _ in
                throw URLError(.notConnectedToInternet)
            }
        }
        let room = CoScoringSession.RoomState(matchId: "room", shortCode: "123456", shortCodeExpiry: 0,
            role: .guest, gameType: "nine_ball", started: true, guestWriteAllowed: true,
            guestSeatId: "seat", protocolVersion: 2, redName: "A", blueName: "B")
        let session = makeSession()
        let frame = try XCTUnwrap(CoScoreSnapshot.parse([
            "matchId": "room", "revision": 1, "projectStartRevision": 1, "gameType": "nine_ball", "started": true
        ]))
        session.debugBindRoom(room, snapshot: frame)
        XCTAssertNil(session.recovery?.scoreText)
        let players = [-4, 24, -16, -4].enumerated().map { i, score -> [String: Any] in
            ["id": "player_\(i)", "name": "P\(i)", "score": score, "order": i]
        }
        let display: [String: Any] = ["gameType": "nine_ball", "players": Array(players.reversed()), "teams": []]
        var payload: [String: Any] = [
            "matchId": "room", "revision": 3, "projectStartRevision": 1, "gameType": "nine_ball",
            "started": true, "guestWriteAllowed": true, "guestSeatId": "seat",
            "scores": ["red": 0, "blue": 0], "projectState": ["codec": "s2.nine-ball.v1"],
            "participants": [["metadata": ["displayState": display]]]
        ]
        func deliver() {
            session.debugReceive(WsEnvelope(type: WsMessageType.coScoreState.rawValue, payload: payload, timestamp: 0))
        }
        deliver()
        let restored = makeSession()
        restored.refreshRecovery()
        XCTAssertEqual(restored.recovery?.scoreText, "-4 : 24 : -16 : -4")
        XCTAssertNotNil(restored.recovery?.confirmedAt)
        payload["participants"] = []
        payload["revision"] = 2
        deliver()
        XCTAssertEqual(session.recovery?.scoreText, "-4 : 24 : -16 : -4")
        payload["revision"] = 4
        payload["projectStartRevision"] = 4
        payload["gameType"] = "uno"
        deliver()
        restored.refreshRecovery()
        XCTAssertEqual(restored.recovery?.gameType, "uno")
        XCTAssertNil(restored.recovery?.scoreText)
    }

    func testRecoveryUpdatesLegacyPeerScoreWithoutLocalAcknowledgement() throws {
        let suite = "room-basic-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = CoScoringSession(defaults: defaults, currentAccount: { "basic" }) { _, _ in
            throw URLError(.notConnectedToInternet)
        }
        let room = CoScoringSession.RoomState(matchId: "basic", shortCode: "123456", shortCodeExpiry: 0,
            role: .host, gameType: "simple_score", started: true, guestWriteAllowed: false,
            guestSeatId: nil, protocolVersion: 1, redName: "A", blueName: "B")
        var payload: [String: Any] = ["matchId": "basic", "revision": 1, "started": true,
                                     "gameType": "simple_score", "scores": ["red": 0, "blue": 0]]
        session.debugBindRoom(room, snapshot: try XCTUnwrap(CoScoreSnapshot.parse(payload)))
        XCTAssertEqual(session.recovery?.scoreText, "0 : 0")
        payload["revision"] = 2
        payload["scores"] = ["red": 7, "blue": 4]
        session.debugReceive(WsEnvelope(type: WsMessageType.coScoreState.rawValue, payload: payload, timestamp: 0))
        session.refreshRecovery()
        XCTAssertEqual(session.recovery?.scoreText, "7 : 4")
    }

    func testSnapshotParsingKeepsScoresAndFlagsIndependent() throws {
        let raw = try jsonObject("""
        {"matchId":"m1","revision":2,"scores":{"red":1,"blue":0},
         "started":true,"guestWriteAllowed":false,"guestSeatId":"seat-a",
         "projectState":{"codec":"basketball.clock.v1","payload":{"gameType":"basketball","state":{}}}}
        """)
        let snapshot = try XCTUnwrap(CoScoreSnapshot.parse(raw))
        XCTAssertEqual(snapshot.revision, 2)
        XCTAssertEqual(snapshot.red, 1)
        XCTAssertEqual(snapshot.blue, 0)
        XCTAssertTrue(snapshot.started)
        XCTAssertFalse(snapshot.guestWriteAllowed)
        XCTAssertEqual(snapshot.guestSeatId, "seat-a")
        XCTAssertEqual(snapshot.projectState?.codec, "basketball.clock.v1")
    }

    func testProjectStartRevisionIsIndependentOfScoreRevision() throws {
        let cases: [(String, Int?)] = [("0", 0), ("4", 4), ("9", nil), ("-1", nil), ("1.5", nil), ("true", nil)]
        for (value, expected) in cases {
            let raw = try jsonObject("""
            {"matchId":"room","revision":8,"started":true,"projectStartRevision":\(value)}
            """)
            let snapshot = try XCTUnwrap(CoScoreSnapshot.parse(raw))
            XCTAssertEqual(snapshot.revision, 8)
            XCTAssertEqual(snapshot.projectStartRevision, expected, "projectStartRevision=\(value)")
        }
    }

    /// 用 Android 原生板真实提交帧（basketball.clock.v1）做解码夹具。
    func testDecodesAndroidBasketballCheckpointFixture() throws {
        let raw = try jsonObject("""
        {"codec":"basketball.clock.v1","payload":{
          "gameType":"basketball","anchorEpochMs":1796400910019,"clockStarted":false,
          "state":{
            "leftName":"主队","rightName":"客队","leftScore":2,"rightScore":0,
            "leftFouls":0,"rightFouls":0,"sidesSwapped":false,"finished":false,
            "ruleSet":"FIBA","currentPeriod":1,"periodEnded":false,"canAdvancePeriod":false,
            "isOT":false,"otStartScore":0,"gameTimeSeconds":600,"shotTimeSeconds":24,
            "gameRunning":false,"shotRunning":false,"leftTimeouts":2,"rightTimeouts":2,
            "timeoutActiveSide":null,"timeoutRemainingSec":0,
            "periodDurationSeconds":600,"overtimeDurationSeconds":300,
            "timeoutPools":{"leftFirstHalf":2,"rightFirstHalf":2,"leftSecondHalf":3,"rightSecondHalf":3,
              "leftReg":7,"rightReg":7,"leftOt":1,"rightOt":1}
          }}}
        """)
        let project = CoScoreProjectState(
            codec: "basketball.clock.v1",
            payload: CoScoreJSON(any: raw["payload"] ?? [:])
        )
        let checkpoint = try XCTUnwrap(CoScoreBasketballCodec.decode(project, gameType: "basketball"))
        XCTAssertEqual(checkpoint.state.leftScore, 2)
        XCTAssertEqual(checkpoint.state.ruleSet, .fiba)
        XCTAssertEqual(checkpoint.state.leftTimeouts, 2)
        XCTAssertEqual(checkpoint.state.timeoutPools.leftOvertime, 1)
        XCTAssertEqual(checkpoint.state.timeoutPools.rightRegular, 7)
        XCTAssertEqual(checkpoint.anchorEpochMs, 1_796_400_910_019)
        XCTAssertFalse(checkpoint.clockStarted)

        let encoded = CoScoreBasketballCodec.encode(
            gameType: "basketball",
            state: checkpoint.state,
            anchorEpochMs: checkpoint.anchorEpochMs,
            clockStarted: checkpoint.clockStarted
        )
        XCTAssertEqual(encoded.payload["state"]?["ruleSet"]?.stringValue, "FIBA")
        XCTAssertEqual(encoded.payload["state"]?["timeoutPools"]?["leftReg"]?.intValue, 7)
        XCTAssertEqual(encoded.payload["state"]?["timeoutPools"]?["rightOt"]?.intValue, 1)
        let roundTrip = try XCTUnwrap(CoScoreBasketballCodec.decode(encoded, gameType: "basketball"))
        XCTAssertEqual(roundTrip.state, checkpoint.state)
        XCTAssertEqual(roundTrip.anchorEpochMs, checkpoint.anchorEpochMs)
    }

    func testSharedDisplayParticipantsMatchServerContract() throws {
        let state = BasketballMatchEngine.initial(leftName: "Red", rightName: "Blue", gameMode: .fiveVFive)
        let participants = CoScoreBasketballDisplay.participants(
            gameType: "basketball",
            state: state,
            updatedAt: 1_000,
            clockStarted: false
        )
        XCTAssertEqual(participants.count, 2)
        let first = try XCTUnwrap(participants[0].objectValue)
        let second = try XCTUnwrap(participants[1].objectValue)
        XCTAssertEqual(first["id"]?.stringValue, "team_0")
        XCTAssertEqual(second["id"]?.stringValue, "team_1")
        XCTAssertNil(second["metadata"]?["displayState"])
        let shared = try XCTUnwrap(first["metadata"]?["displayState"]?.objectValue)
        XCTAssertEqual(shared["schemaVersion"]?.intValue, 1)
        XCTAssertEqual(shared["gameType"]?.stringValue, "basketball")
        XCTAssertEqual(shared["layoutKind"]?.stringValue, "two_side")
        XCTAssertEqual(shared["sportState"]?["basketballGameTime"]?.intValue, 600)
    }

    /// 队列回归：发包只叠加队头；UI 投影叠加全部。两次快速加分不能在一次提交里翻倍。
    func testQueueProjectsHeadForCommitAndAllForDisplay() throws {
        let state = BasketballMatchEngine.initial(leftName: "Red", rightName: "Blue", gameMode: .fiveVFive)
        let checkpoint = BasketballProjectCheckpoint(state: state, anchorEpochMs: 1_000, clockStarted: false)
        let first = CoScoringBasketballBridge.PendingOp(
            id: "op-1",
            intent: .addPoints(side: .left, points: 2), createdAt: 1_001
        )
        let second = CoScoringBasketballBridge.PendingOp(
            id: "op-2",
            intent: .addPoints(side: .left, points: 3), createdAt: 1_002
        )
        let headOnly = try XCTUnwrap(CoScoringBasketballBridge.apply(first.intent, to: checkpoint))
        XCTAssertEqual(headOnly.state.leftScore, 2)

        let bothPending = try XCTUnwrap(
            CoScoringBasketballBridge.projected(base: checkpoint, pending: [first, second])
        )
        XCTAssertEqual(bothPending.state.leftScore, 5)
    }


    // MARK: - R3 roster / roomVersion / 权限动作

    func testRoomRosterParsesOptionalDeviceFieldsAndVersions() throws {
        let raw = try jsonObject("""
        {"matchId":"m1","revision":7,"roomVersion":12,"started":true,
         "guestWriteAllowed":true,"guestSeatId":"seat-writer",
         "devices":[
           {"role":"host","name":"房主手机","connected":true,"writeAllowed":true},
           {"role":"guest","name":"协作平板","connected":true,"writeAllowed":true,
            "seatId":"seat-writer","deviceType":"tablet"},
           {"role":"guest","name":"离线手机","connected":false,"writeAllowed":false,
            "seatId":"seat-offline","deviceType":"phone"},
           {"role":"display","name":"电视","connected":true,"writeAllowed":false}
         ]}
        """)
        let room = try XCTUnwrap(CoScoreSnapshot.parseRoom(raw))
        XCTAssertEqual(room.roomVersion, 12)
        XCTAssertEqual(room.guestSeatId, "seat-writer")
        XCTAssertEqual(room.devices.count, 4)
        XCTAssertEqual(room.devices[1].deviceType, "tablet")
        XCTAssertTrue(room.devices[1].isTablet)
        XCTAssertFalse(room.devices[2].connected)
        XCTAssertEqual(room.devices[2].deviceType, "phone")
        XCTAssertEqual(room.devices[3].role, .display)
    }

    func testRoomRosterWithoutNewFieldsStillParsesForOldServers() throws {
        let raw = try jsonObject("""
        {"matchId":"m-old","revision":1,"guestWriteAllowed":true,
         "devices":[{"role":"guest","name":"旧协作端","connected":true,"writeAllowed":true}]}
        """)
        let room = try XCTUnwrap(CoScoreSnapshot.parseRoom(raw))
        XCTAssertNil(room.roomVersion)
        XCTAssertNil(room.guestSeatId)
        XCTAssertEqual(room.devices.first?.seatId, nil)
        XCTAssertEqual(room.devices.first?.deviceType, nil)
        // Android 口径：房间帧缺省 started 视为已开始。
        XCTAssertTrue(room.started)
    }

    func testRoomVersionIsMonotonicAndRejectsOutOfOrderFrames() {
        XCTAssertTrue(CoScoreRoomVersion.accepts(3, current: nil))
        XCTAssertTrue(CoScoreRoomVersion.accepts(3, current: 3))
        XCTAssertTrue(CoScoreRoomVersion.accepts(4, current: 3))
        XCTAssertFalse(CoScoreRoomVersion.accepts(2, current: 3))
        XCTAssertFalse(CoScoreRoomVersion.accepts(nil, current: 3))
        XCTAssertTrue(CoScoreRoomVersion.acceptsDeviceList(3, current: 3))
        XCTAssertFalse(CoScoreRoomVersion.acceptsDeviceList(2, current: 3))
        XCTAssertFalse(CoScoreRoomVersion.acceptsDeviceList(nil, current: 3))
    }

    func testPermissionDecisionConfirmsOnlyWhenSwitchingAnExistingWriter() {
        let host = CoScoreDevice(role: .host, name: "Host", connected: true, writeAllowed: true)
        let writer = CoScoreDevice(role: .guest, name: "A", connected: true, writeAllowed: true,
                                   seatId: "seat-a", deviceType: "phone")
        let other = CoScoreDevice(role: .guest, name: "B", connected: true, writeAllowed: false,
                                  seatId: "seat-b", deviceType: "tablet")
        XCTAssertEqual(
            CoScorePermissionDecision.decide(devices: [host, writer, other], targetSeatId: "seat-b", writeAllowed: true),
            .confirm(targetSeatId: "seat-b", currentWriterSeatId: "seat-a", targetName: "B", currentWriterName: "A")
        )
        XCTAssertEqual(
            CoScorePermissionDecision.decide(devices: [host, writer, other], targetSeatId: "seat-b", writeAllowed: false),
            .noRequest
        )
        XCTAssertEqual(
            CoScorePermissionDecision.decide(devices: [host, writer, other], targetSeatId: "seat-a", writeAllowed: false),
            .apply(targetSeatId: "seat-a", currentWriterSeatId: "seat-a")
        )
        XCTAssertEqual(
            CoScorePermissionDecision.decide(devices: [host, other], targetSeatId: "seat-b", writeAllowed: true),
            .apply(targetSeatId: "seat-b", currentWriterSeatId: nil)
        )
        // 纯显示设备没有可授权 seat，不能产生权限请求。
        XCTAssertEqual(
            CoScorePermissionDecision.decide(devices: [host, writer, other], targetSeatId: nil, writeAllowed: true),
            .noRequest
        )
        // 已经是目标状态：取消/重复点击都不发请求。
        XCTAssertEqual(
            CoScorePermissionDecision.decide(devices: [host, writer, other], targetSeatId: "seat-a", writeAllowed: true),
            .noRequest
        )
    }

    func testRoomRoleRequestRoutesOnlyOneActionAndKeepsBothSeatsForConfirmation() throws {
        let writer = CoScoreDevice(role: .guest, name: "A", connected: true, writeAllowed: true, seatId: "a")
        let guest = CoScoreDevice(role: .guest, name: "B", connected: true, writeAllowed: false, seatId: "b")
        var applications: [(String, Bool, String?)] = []
        var confirmations: [CoScoringWriterChange] = []
        func request(_ devices: [CoScoreDevice], seat: String, allow: Bool) {
            CoScoringWriterChange.request(devices: devices, seatId: seat, writeAllowed: allow) {
                applications.append(($0, $1, $2))
            } confirm: {
                confirmations.append($0)
            }
        }

        request([writer, guest], seat: "a", allow: true)
        request([writer, guest], seat: "gone", allow: true)
        XCTAssertTrue(applications.isEmpty)
        XCTAssertTrue(confirmations.isEmpty)
        request([writer, guest], seat: "b", allow: true)
        XCTAssertTrue(applications.isEmpty)
        XCTAssertEqual(confirmations, [
            CoScoringWriterChange(targetSeatId: "b", currentWriterSeatId: "a", targetName: "B", currentWriterName: "A")
        ])

        request([writer, guest], seat: "a", allow: false)
        request([guest], seat: "b", allow: true)
        XCTAssertEqual(confirmations.count, 1)
        XCTAssertEqual(applications.count, 2)
        let revoke = try XCTUnwrap(applications.first)
        let grant = try XCTUnwrap(applications.last)
        XCTAssertEqual(revoke.0, "a")
        XCTAssertFalse(revoke.1)
        XCTAssertEqual(revoke.2, "a")
        XCTAssertEqual(grant.0, "b")
        XCTAssertTrue(grant.1)
        XCTAssertNil(grant.2)
    }

    func testRoomCodeCopyUsesExactlySixDigits() {
        XCTAssertEqual(CoScoreRoomCode.sixDigits("123456"), "123456")
        XCTAssertEqual(CoScoreRoomCode.sixDigits(" 12 34 56 "), "123456")
        XCTAssertEqual(CoScoreRoomCode.sixDigits("1234567"), "123456")
        XCTAssertEqual(CoScoreRoomCode.sixDigits("12a3b4"), "1234")
        XCTAssertEqual(CoScoreRoomCode.sixDigits(nil), "")
    }

    private func seedRecovery(_ defaults: UserDefaults, owner: String, match: String, legacy: Bool = false) throws {
        let saved = CoScoringSession.Recovery(
            matchId: match, shortCode: "123456", role: "host", started: true,
            redName: "Red", blueName: "Blue", protocolVersion: 2, confirmedRed: 11, confirmedBlue: 8,
            accountId: legacy ? nil : owner
        )
        defaults.set(try JSONEncoder().encode(saved), forKey: "coScoring.recovery." + owner)
    }

    func testRecentRoomProjectsMigrateAndFilterInMostRecentOrder() throws {
        let suite = "room-recent-projects-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var owner: String? = "A"
        let session = CoScoringSession(defaults: defaults, currentAccount: { owner }) { _, _ in
            throw CancellationError()
        }
        let catalog: [jifen.GameType] = [.basketball, .badminton, .pingpong, .simpleScore]
        defaults.set("basketball", forKey: "coScoring.lastStartedProject.A")
        XCTAssertEqual(session.recentStartedProjectGameTypes(available: catalog), [.basketball])

        defaults.set(["simple_score", "removed_project", "badminton_doubles", "badminton", "pingpong", "basketball"],
                     forKey: "coScoring.recentStartedProjects.A")
        XCTAssertEqual(session.recentStartedProjectGameTypes(available: catalog), [.badminton, .pingpong])
        XCTAssertEqual(session.recentStartedProjectGameTypes(available: [.basketball, .pingpong]), [.pingpong, .basketball])
        owner = "B"
        XCTAssertTrue(session.recentStartedProjectGameTypes(available: catalog).isEmpty)
    }

    func testWaitingRoomIsSavedBeforeTicketAndCanBeRetriedAfterRestart() async throws {
        let suite = "room-partial-create-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var creations = 0
        var ticketRoomIDs: [String] = []
        let create: (String) async throws -> CloudMatch = { _ in
            creations += 1
            return CloudMatch(id: "waiting-room")
        }
        let ticket: (String, String?) async throws -> CloudRtTokenResponse = { matchID, _ in
            ticketRoomIDs.append(matchID)
            throw URLError(.timedOut)
        }
        let session = CoScoringSession(defaults: defaults, currentAccount: { "A" },
                                       createWaitingRoom: create, requestTicket: ticket)
        let created = await session.createRoom()
        XCTAssertFalse(created)
        XCTAssertNil(session.room)
        XCTAssertEqual(session.recovery?.matchId, "waiting-room")
        XCTAssertEqual(session.recovery?.shortCode, "")

        let relaunched = CoScoringSession(defaults: defaults, currentAccount: { "A" },
                                          createWaitingRoom: create, requestTicket: ticket)
        let duplicate = await relaunched.createRoom()
        XCTAssertFalse(duplicate)
        let resumed = await relaunched.resumeFromRecovery()
        XCTAssertFalse(resumed)
        XCTAssertEqual(creations, 1)
        XCTAssertEqual(ticketRoomIDs, ["waiting-room", "waiting-room"])
        XCTAssertEqual(relaunched.recovery?.matchId, "waiting-room")
    }

    func testViewingPrefersTheRosterWhenTheRoomSupportsIt() {
        var room = CoScoringJoinOptionsResponse(joinModes: ["co_scoring", "display"], gameType: "billiards",
                                               protocolVersion: 2, supportsScoringDeviceRoster: true)
        XCTAssertTrue(room.supportsRosterViewing)
        room.supportsScoringDeviceRoster = nil
        XCTAssertFalse(room.supportsRosterViewing)
        room.supportsScoringDeviceRoster = true
        room.gameType = "unrecognized-project"
        XCTAssertFalse(room.supportsRosterViewing)
        room.protocolVersion = 1
        XCTAssertTrue(room.supportsRosterViewing)
        room.joinModes = ["display"]
        XCTAssertFalse(room.supportsRosterViewing)
        for code in ["CO_SCORING_HOST_ACCOUNT", "CO_SCORING_SLOT_FULL"] {
            XCTAssertTrue(CoScoringErrorMapper.shouldFallbackToDisplay(
                APIClientError.server(status: 409, code: code, message: nil, nextAvailableAt: nil)
            ))
        }
        XCTAssertFalse(CoScoringErrorMapper.shouldFallbackToDisplay(URLError(.timedOut)))
    }

    func testLateRoomErrorCannotForgetTheNextAccountsRecovery() async throws {
        let suite = "room-accounts-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try seedRecovery(defaults, owner: "A", match: "old", legacy: true)
        try seedRecovery(defaults, owner: "B", match: "current")
        var owner: String? = "A"
        let session = CoScoringSession(defaults: defaults, currentAccount: { owner }) { _, _ in
            owner = "B"
            throw APIClientError.server(status: 410, code: "SESSION_ENDED", message: nil, nextAvailableAt: nil)
        }
        session.accountDidChange()
        XCTAssertEqual(session.recovery?.matchId, "old")
        let resumed = await session.resumeFromRecovery()
        XCTAssertFalse(resumed)
        session.accountDidChange()
        XCTAssertEqual(session.recovery?.matchId, "current")
        owner = nil
        session.accountDidChange()
        XCTAssertNil(session.recovery)
        owner = "B"
        session.accountDidChange()
        XCTAssertEqual(session.recovery?.confirmedRed, 11)
    }

    func testLateTicketCannotReopenAForgottenRoom() async throws {
        let suite = "room-forgotten-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try seedRecovery(defaults, owner: "A", match: "old")
        var forget: (() -> Void)?
        let session = CoScoringSession(defaults: defaults, currentAccount: { "A" }) { match, _ in
            forget?()
            return CloudRtTokenResponse(rtToken: "unused", matchId: match)
        }
        forget = { [weak session] in session?.forgetRecovery() }
        let resumed = await session.resumeFromRecovery()
        XCTAssertFalse(resumed)
        XCTAssertNil(session.room)
        session.refreshRecovery()
        XCTAssertNil(session.recovery)
    }

    func testStaleRoomErrorDoesNotDeleteNewerSavedRoomForSameAccount() async throws {
        let suite = "room-replacement-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try seedRecovery(defaults, owner: "A", match: "old")
        let session = CoScoringSession(defaults: defaults, currentAccount: { "A" }) { _, _ in
            try self.seedRecovery(defaults, owner: "A", match: "new")
            throw APIClientError.server(status: 410, code: "SESSION_ENDED", message: nil, nextAvailableAt: nil)
        }
        let resumed = await session.resumeFromRecovery()
        XCTAssertFalse(resumed)
        XCTAssertEqual(session.recovery?.matchId, "new")
        session.refreshRecovery()
        XCTAssertEqual(session.recovery?.matchId, "new")
    }

    func testLateTicketCannotOverwriteAnotherSavedRoomForSameAccount() async throws {
        let suite = "room-replaced-before-ticket-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try seedRecovery(defaults, owner: "A", match: "old")
        let session = CoScoringSession(defaults: defaults, currentAccount: { "A" }) { match, _ in
            try self.seedRecovery(defaults, owner: "A", match: "new")
            return CloudRtTokenResponse(rtToken: "unused", matchId: match)
        }
        let resumed = await session.resumeFromRecovery()
        XCTAssertFalse(resumed)
        XCTAssertNil(session.room)
        XCTAssertEqual(session.recovery?.matchId, "new")
        session.refreshRecovery()
        XCTAssertEqual(session.recovery?.confirmedBlue, 8)
    }

    func testRoomErrorsUseLocalizedKeysInsteadOfServerDiagnostics() throws {
        for (code, key) in [
            "ALREADY_STARTED": "scoring_room_already_started",
            "CO_SCORING_START_IN_PROGRESS": "scoring_room_already_started",
            "LEAVE_NOT_CONFIRMED": "scoring_room_leave_failed",
            "END_NOT_CONFIRMED": "co_score_end_failed",
            "CO_SCORING_RESUME_OFFLINE": "network_request_failed"
        ] {
            XCTAssertEqual(CoScoringErrorMapper.messageKey(for: code), key)
        }
        XCTAssertEqual(CoScoringErrorMapper.messageKey(for: "Unauthorized"), "group_need_login")
        XCTAssertEqual(CoScoringErrorMapper.messageKey(for: "CODE_EXPIRED"), "sync_code_expired")
        XCTAssertEqual(CoScoringErrorMapper.messageKey(for: "CO_SCORING_SLOT_FULL"), "co_score_join_slot_full")
        XCTAssertEqual(CoScoringErrorMapper.genericMessage(
            APIClientError.server(status: 500, code: "UNKNOWN", message: "内部诊断", nextAvailableAt: nil)),
            NSLocalizedString("co_score_request_failed", comment: ""))
        let payload = try JSONDecoder().decode(APIErrorPayload.self, from:
            Data(#"{"error":[{"message":"detail"}],"code":"INVALID_REQUEST"}"#.utf8))
        XCTAssertEqual(payload.error, "INVALID_REQUEST")
    }

    func testRecoveryClearsOnlyOnTerminalServerErrors() {
        XCTAssertTrue(CoScoringErrorMapper.shouldClearRecovery(
            APIClientError.server(status: 410, code: "SESSION_ENDED", message: nil, nextAvailableAt: nil)
        ))
        XCTAssertTrue(CoScoringErrorMapper.shouldClearRecovery(
            APIClientError.server(status: 409, code: "STALE_GUEST_SEAT", message: nil, nextAvailableAt: nil)
        ))
        XCTAssertFalse(CoScoringErrorMapper.shouldClearRecovery(
            APIClientError.server(status: 503, code: nil, message: nil, nextAvailableAt: nil)
        ))
        XCTAssertFalse(CoScoringErrorMapper.shouldClearRecovery(URLError(.timedOut)))
    }

    func testRoomRecordDetailedActionRecognizesEditScoreAndNegatesPositiveSubtract() throws {
        let rows: [[String: Any]] = [
            ["actionType": "SCORE_SUBTRACT", "team": "team1", "scoreChange": 3, "team1Score": 5, "team2Score": 4],
            ["actionType": "SCORE_ADD", "team": "team2", "scoreChange": 2, "team1Score": 5, "team2Score": 6],
            ["actionType": "EDIT_SCORE", "team": "team1", "scoreChange": -4, "team1Score": 1, "team2Score": 6],
            ["actionType": "EDIT_SCORE", "team": "team2", "scoreChange": 5, "team1Score": 1, "team2Score": 11],
            ["actionType": "SCORE_SUBTRACT", "team": "team1", "scoreChange": -2, "team1Score": 0, "team2Score": 11]
        ]
        let decoded = rows.compactMap { CoScoringRoomRecord.detailedAction(CoScoreJSON(any: $0)) }
        XCTAssertEqual(decoded.count, 5)
        XCTAssertEqual(decoded.map(\.type), [.scoreChanged, .scoreChanged, .scoreChanged, .scoreChanged, .scoreChanged])
        XCTAssertEqual(decoded.map(\.scoreChange), [-3, 2, -4, 5, -2])
    }
}

// MARK: - B02 待确认操作持久化与幂等恢复

@MainActor
final class CoScoringPendingJournalTests: XCTestCase {
    private var directories: [URL] = []
    private var suites: [String] = []

    override func tearDown() {
        for directory in directories { try? FileManager.default.removeItem(at: directory) }
        for suite in suites { UserDefaults().removePersistentDomain(forName: suite) }
        MatchWebSocketManager.shared.debugClearOfflineQueue()
        super.tearDown()
    }

    private func newStore() throws -> (CoScorePendingJournal, UserDefaults) {
        let suite = "b02-journal-" + UUID().uuidString
        suites.append(suite)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("b02-journal-" + UUID().uuidString, isDirectory: true)
        directories.append(directory)
        return (CoScorePendingJournal(directory: directory), defaults)
    }

    private func makeSession(defaults: UserDefaults, journal: CoScorePendingJournal,
                             account: @escaping () -> String?) -> CoScoringSession {
        CoScoringSession(defaults: defaults, currentAccount: account,
                         requestTicket: { _, _ in throw CancellationError() },
                         pendingJournal: journal)
    }

    private func basketballState(score: Int = 0)
        -> (checkpoint: BasketballProjectCheckpoint, project: CoScoreProjectState) {
        var state = BasketballMatchEngine.initial(leftName: "Red", rightName: "Blue", gameMode: .fiveVFive)
        state.leftScore = score
        let checkpoint = BasketballProjectCheckpoint(state: state, anchorEpochMs: 1_000, clockStarted: false)
        return (checkpoint, CoScoreBasketballCodec.encode(gameType: "basketball", state: state,
            anchorEpochMs: 1_000, clockStarted: false))
    }

    private func room(gameType: String = "basketball", role: CoScoreRole = .host,
                      writeAllowed: Bool = false, seat: String? = nil) -> CoScoringSession.RoomState {
        .init(matchId: "m1", shortCode: "123456", shortCodeExpiry: 0, role: role, gameType: gameType,
              started: true, guestWriteAllowed: writeAllowed, guestSeatId: seat, protocolVersion: 2,
              redName: "Red", blueName: "Blue")
    }

    private func snapshot(revision: Int, project: CoScoreProjectState, ack: String? = nil,
                          startRevision: Int = 0, writeAllowed: Bool = false, seat: String? = nil,
                          gameType: String = "basketball") -> CoScoreSnapshot {
        CoScoreSnapshot(matchId: "m1", revision: revision, red: 0, blue: 0, started: true,
                        gameType: gameType, guestWriteAllowed: writeAllowed, guestSeatId: seat,
                        roomVersion: nil, projectState: project, ackOpId: ack, opId: nil,
                        participants: [], projectStartRevision: startRevision)
    }

    private func snapshotPayload(_ value: CoScoreSnapshot) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value.projectState!)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        var payload: [String: Any] = [
            "matchId": value.matchId, "revision": value.revision,
            "scores": ["red": value.red, "blue": value.blue],
            "started": value.started, "guestWriteAllowed": value.guestWriteAllowed,
            "projectState": object, "projectStartRevision": value.projectStartRevision ?? 0
        ]
        if let gameType = value.gameType { payload["gameType"] = gameType }
        if let seat = value.guestSeatId { payload["guestSeatId"] = seat }
        if let ack = value.ackOpId { payload["ackOpId"] = ack }
        if let version = value.roomVersion { payload["roomVersion"] = version }
        return payload
    }

    private func stateEnvelope(_ value: CoScoreSnapshot) throws -> WsEnvelope {
        WsEnvelope(type: WsMessageType.coScoreState.rawValue,
                   payload: try snapshotPayload(value), timestamp: 0)
    }

    func testJournalScopesByIdentityAndRejectsMalformedRecords() throws {
        let (journal, _) = try newStore()
        let identity = CoScorePendingIdentity(accountId: "acct", matchId: "m1", role: .guest,
                                              guestSeatId: "seat-a", protocolVersion: 2)
        let project = CoScoreProjectState(codec: "test.v1", payload: .object(["points": .number(1)]))
        let participants: [CoScoreJSON] = [.object(["id": .string("team_0")])]
        let command = CoScorePendingCommit(opId: "op-1", expectedRevision: 3, project: project,
                                           participants: participants)
        let record = CoScorePendingRoomRecord(identity: identity, projectStartRevision: 0,
                                              commands: [command])
        XCTAssertTrue(journal.save(record))
        XCTAssertEqual(journal.load(for: identity), record)
        XCTAssertNil(journal.load(for: CoScorePendingIdentity(accountId: "acct", matchId: "m1",
            role: .guest, guestSeatId: "seat-b", protocolVersion: 2)))
        XCTAssertNil(journal.load(for: CoScorePendingIdentity(accountId: "other", matchId: "m1",
            role: .guest, guestSeatId: "seat-a", protocolVersion: 2)))
        XCTAssertNil(journal.load(for: CoScorePendingIdentity(accountId: "acct", matchId: "m1",
            role: .guest, guestSeatId: "seat-a", protocolVersion: 1)))
        let review = CoScorePendingRoomRecord(identity: identity, projectStartRevision: 0,
                                              commands: [], review: "12 : 9")
        XCTAssertTrue(journal.save(review))
        XCTAssertEqual(journal.load(for: identity)?.review, "12 : 9")
        XCTAssertFalse(journal.clear(for: identity, matchId: "other"))
        XCTAssertNotNil(journal.load(for: identity))
        XCTAssertTrue(journal.clear(for: identity, matchId: "m1"))
        XCTAssertNil(journal.load(for: identity))
        XCTAssertNil(CoScorePendingRoomRecord(identity: identity, projectStartRevision: 0,
            commands: [command, command]).validated())
        let later = CoScorePendingCommit(opId: "op-2", expectedRevision: 7, project: project,
                                         participants: participants)
        XCTAssertNil(CoScorePendingRoomRecord(identity: identity, projectStartRevision: 0,
            commands: [command, later]).validated())
        let blank = CoScorePendingCommit(opId: " ", expectedRevision: 3, project: project,
                                         participants: participants)
        XCTAssertNil(CoScorePendingRoomRecord(identity: identity, projectStartRevision: 0,
            commands: [blank]).validated())
    }

    func testBasketballRestartResendsTheSameCommitAfterServerMiss() throws {
        let (journal, defaults) = try newStore()
        var account: String? = "acct"
        let first = makeSession(defaults: defaults, journal: journal, account: { account })
        let initial = basketballState()
        first.debugBindRoom(room(), snapshot: snapshot(revision: 5, project: initial.project))
        let bridge = try XCTUnwrap(CoScoringBasketballBridge(gameType: "basketball",
            checkpoint: initial.checkpoint, revision: 5, session: first))
        bridge.store.send(.addPoints(side: .left, points: 2))
        XCTAssertEqual(bridge.pendingCount, 1)
        let sent = try XCTUnwrap(first.debugSentCommits.first)
        XCTAssertEqual(sent.expectedRevision, 5)
        let identity = try XCTUnwrap(first.currentPendingIdentity())
        let stored = try XCTUnwrap(journal.load(for: identity))
        XCTAssertEqual(stored.commands.map(\.opId), [sent.opId])
        XCTAssertEqual(stored.commands.first?.project, sent.projectState)
        bridge.detach()
        // 杀进程：全新会话读取同一份日志。
        let second = makeSession(defaults: defaults, journal: journal, account: { account })
        second.debugBindRoom(room(), snapshot: snapshot(revision: 5, project: initial.project))
        let restored = try XCTUnwrap(CoScoringBasketballBridge(gameType: "basketball",
            checkpoint: initial.checkpoint, revision: 5, session: second))
        XCTAssertEqual(restored.pendingCount, 1)
        XCTAssertEqual(second.debugSentCommits.count, 1)
        XCTAssertEqual(second.debugSentCommits.first?.opId, sent.opId)
        XCTAssertEqual(second.debugSentCommits.first?.expectedRevision, 5)
        XCTAssertEqual(second.debugSentCommits.first?.projectState, sent.projectState)
        second.debugReceive(try stateEnvelope(snapshot(revision: 6, project: sent.projectState, ack: sent.opId)))
        XCTAssertEqual(restored.pendingCount, 0)
        XCTAssertNil(journal.load(for: identity))
        XCTAssertEqual(restored.store.state.leftScore, 2)
        restored.detach()
    }

    func testBasketballRestartPreservesHeadAndCumulativeTail() throws {
        let (journal, defaults) = try newStore()
        let initial = basketballState()
        let first = makeSession(defaults: defaults, journal: journal, account: { "acct" })
        let initialFrame = snapshot(revision: 5, project: initial.project)
        first.debugBindRoom(room(), snapshot: initialFrame, subscribed: false)
        let bridge = try XCTUnwrap(CoScoringBasketballBridge(gameType: "basketball",
            checkpoint: initial.checkpoint, revision: 5, session: first))
        bridge.store.send(.addPoints(side: .left, points: 2))
        bridge.store.send(.addPoints(side: .right, points: 1))
        bridge.store.send(.addPoints(side: .left, points: 3))
        XCTAssertTrue(first.debugSentCommits.isEmpty)
        let identity = try XCTUnwrap(first.currentPendingIdentity())
        let commands = try XCTUnwrap(journal.load(for: identity)).commands
        XCTAssertEqual(commands.map(\.expectedRevision), [5, 6])
        bridge.detach()

        let second = makeSession(defaults: defaults, journal: journal, account: { "acct" })
        second.debugBindRoom(room(), snapshot: initialFrame)
        let restored = try XCTUnwrap(CoScoringBasketballBridge(gameType: "basketball",
            checkpoint: initial.checkpoint, revision: 5, session: second))
        defer { restored.detach() }
        XCTAssertEqual(restored.pendingCount, 2)
        XCTAssertEqual(restored.store.state.leftScore, 5)
        XCTAssertEqual(restored.store.state.rightScore, 1)
        for (index, command) in commands.enumerated() {
            XCTAssertEqual(second.debugSentCommits.last?.opId, command.opId)
            XCTAssertEqual(second.debugSentCommits.last?.projectState, command.project)
            second.debugReceive(try stateEnvelope(snapshot(revision: 6 + index, project: command.project,
                ack: command.opId)))
        }
        XCTAssertNil(journal.load(for: identity))
        XCTAssertEqual(restored.pendingCount, 0)
        XCTAssertEqual(restored.store.state.leftScore, 5)
        XCTAssertEqual(restored.store.state.rightScore, 1)
    }

    func testFootballRoomOnlyHostCanChangeTheClock() {
        for intent: FootballMatchIntent in [.kickOff, .toggleClock, .startClock, .pauseClock,
                                             .advanceStage, .addStoppage(seconds: 30), .undoLastStoppage, .finish] {
            XCTAssertTrue(CoScoringS1Bridge.allowsFootballIntent(intent, isHost: true))
            XCTAssertFalse(CoScoringS1Bridge.allowsFootballIntent(intent, isHost: false))
        }
        XCTAssertTrue(CoScoringS1Bridge.allowsFootballIntent(.goal(side: .left), isHost: false))
        XCTAssertTrue(CoScoringS1Bridge.allowsFootballIntent(.subtractGoal(side: .right), isHost: false))
    }

    func testRoomRoleEditingAllowsPreStartHostAndRequiresLiveConnection() {
        let host = CoScoreDevice(role: .host, name: "Host", connected: true, writeAllowed: true)
        let guest = CoScoreDevice(role: .guest, name: "Guest", connected: true, writeAllowed: false, seatId: "seat-1")
        let display = CoScoreDevice(role: .display, name: "TV", connected: true, writeAllowed: false, seatId: "seat-2")
        XCTAssertTrue(CoScoringRoomContent.canEditRoomDeviceRole(isHost: true, device: guest, connected: true, ending: false))
        XCTAssertFalse(CoScoringRoomContent.canEditRoomDeviceRole(isHost: true, device: host, connected: true, ending: false))
        XCTAssertFalse(CoScoringRoomContent.canEditRoomDeviceRole(isHost: true, device: display, connected: true, ending: false))
        XCTAssertFalse(CoScoringRoomContent.canEditRoomDeviceRole(isHost: false, device: guest, connected: true, ending: false))
        XCTAssertFalse(CoScoringRoomContent.canEditRoomDeviceRole(isHost: true, device: guest, connected: false, ending: false))
        XCTAssertFalse(CoScoringRoomContent.canEditRoomDeviceRole(isHost: true, device: guest, connected: true, ending: true))
    }

    func testBasketballRestartAfterLostAckDoesNotCountTwice() throws {
        let (journal, defaults) = try newStore()
        var account: String? = "acct"
        let first = makeSession(defaults: defaults, journal: journal, account: { account })
        let initial = basketballState()
        first.debugBindRoom(room(), snapshot: snapshot(revision: 5, project: initial.project))
        let bridge = try XCTUnwrap(CoScoringBasketballBridge(gameType: "basketball",
            checkpoint: initial.checkpoint, revision: 5, session: first))
        bridge.store.send(.addPoints(side: .left, points: 2))
        let sent = try XCTUnwrap(first.debugSentCommits.first)
        let identity = try XCTUnwrap(first.currentPendingIdentity())
        bridge.detach()
        // 服务端已应用，但确认帧丢失；重启后快照已包含这次得分。
        let applied = snapshot(revision: 6, project: sent.projectState)
        let second = makeSession(defaults: defaults, journal: journal, account: { account })
        second.debugBindRoom(room(), snapshot: applied)
        let restored = try XCTUnwrap(CoScoringBasketballBridge(gameType: "basketball",
            checkpoint: initial.checkpoint, revision: 6, session: second))
        XCTAssertEqual(restored.pendingCount, 1)
        XCTAssertEqual(second.debugSentCommits.last?.opId, sent.opId)
        XCTAssertEqual(second.debugSentCommits.last?.expectedRevision, 5)
        XCTAssertEqual(second.debugSentCommits.last?.projectState, sent.projectState)
        second.debugReceive(try stateEnvelope(snapshot(revision: 6, project: sent.projectState, ack: sent.opId)))
        XCTAssertEqual(restored.pendingCount, 0)
        XCTAssertNil(journal.load(for: identity))
        XCTAssertEqual(restored.store.state.leftScore, 2)
        restored.detach()
    }

    func testRestoredConflictBlocksEditingUntilUserDecides() throws {
        let (journal, defaults) = try newStore()
        var account: String? = "acct"
        let first = makeSession(defaults: defaults, journal: journal, account: { account })
        let initial = basketballState()
        first.debugBindRoom(room(), snapshot: snapshot(revision: 5, project: initial.project))
        let bridge = try XCTUnwrap(CoScoringBasketballBridge(gameType: "basketball",
            checkpoint: initial.checkpoint, revision: 5, session: first))
        bridge.store.send(.addPoints(side: .left, points: 2))
        let sent = try XCTUnwrap(first.debugSentCommits.first)
        let identity = try XCTUnwrap(first.currentPendingIdentity())
        bridge.detach()
        let second = makeSession(defaults: defaults, journal: journal, account: { account })
        second.debugBindRoom(room(), snapshot: snapshot(revision: 6, project: sent.projectState))
        let restored = try XCTUnwrap(CoScoringBasketballBridge(gameType: "basketball",
            checkpoint: initial.checkpoint, revision: 6, session: second))
        XCTAssertEqual(restored.pendingCount, 1)
        let other = basketballState(score: 1).project
        let conflict = try snapshotPayload(snapshot(revision: 7, project: other))
        second.debugReceive(WsEnvelope(type: WsMessageType.coScoreProjectConflict.rawValue,
            payload: ["opId": sent.opId, "snapshot": conflict], timestamp: 0))
        XCTAssertTrue(restored.recoveryConflict)
        XCTAssertEqual(restored.pendingCount, 1)
        let before = second.debugSentCommits.count
        restored.store.send(.addPoints(side: .left, points: 3))
        XCTAssertEqual(restored.pendingCount, 1)
        XCTAssertEqual(second.debugSentCommits.count, before)
        restored.resolvePending(discard: true)
        XCTAssertFalse(restored.recoveryConflict)
        XCTAssertEqual(restored.pendingCount, 0)
        XCTAssertNil(journal.load(for: identity))
        restored.detach()
    }

    func testAccountSwitchDropsThePendingJournal() throws {
        let (journal, defaults) = try newStore()
        var account: String? = "acct"
        let session = makeSession(defaults: defaults, journal: journal, account: { account })
        let initial = basketballState()
        session.debugBindRoom(room(), snapshot: snapshot(revision: 5, project: initial.project))
        let bridge = try XCTUnwrap(CoScoringBasketballBridge(gameType: "basketball",
            checkpoint: initial.checkpoint, revision: 5, session: session))
        bridge.store.send(.addPoints(side: .left, points: 2))
        let identity = try XCTUnwrap(session.currentPendingIdentity())
        XCTAssertNotNil(journal.load(for: identity))
        account = "other"
        session.accountDidChange()
        XCTAssertNil(journal.load(for: identity))
        XCTAssertEqual(session.debugSentCommits.count, 1)
        bridge.detach()
    }

    func testNewProjectDropsThePendingJournal() throws {
        let (journal, defaults) = try newStore()
        var account: String? = "acct"
        let session = makeSession(defaults: defaults, journal: journal, account: { account })
        let initial = basketballState()
        session.debugBindRoom(room(), snapshot: snapshot(revision: 5, project: initial.project))
        let bridge = try XCTUnwrap(CoScoringBasketballBridge(gameType: "basketball",
            checkpoint: initial.checkpoint, revision: 5, session: session))
        bridge.store.send(.addPoints(side: .left, points: 2))
        let identity = try XCTUnwrap(session.currentPendingIdentity())
        session.debugReceive(try stateEnvelope(snapshot(revision: 6, project: initial.project, startRevision: 1)))
        XCTAssertNil(journal.load(for: identity))
        bridge.detach()
    }

    func testPermissionRevokeAndSeatReplacementDropThePendingJournal() throws {
        let (journal, defaults) = try newStore()
        var account: String? = "acct"
        let session = makeSession(defaults: defaults, journal: journal, account: { account })
        let initial = basketballState()
        session.debugBindRoom(room(role: .guest, writeAllowed: true, seat: "seat-a"),
            snapshot: snapshot(revision: 5, project: initial.project, writeAllowed: true, seat: "seat-a"))
        let bridge = try XCTUnwrap(CoScoringBasketballBridge(gameType: "basketball",
            checkpoint: initial.checkpoint, revision: 5, session: session))
        bridge.store.send(.addPoints(side: .left, points: 2))
        let identity = try XCTUnwrap(session.currentPendingIdentity())
        XCTAssertEqual(identity.guestSeatId, "seat-a")
        XCTAssertNotNil(journal.load(for: identity))
        // 换席：旧席位日志立即作废。
        session.debugReceive(try stateEnvelope(snapshot(revision: 5, project: initial.project,
            writeAllowed: true, seat: "seat-b")))
        XCTAssertNil(journal.load(for: identity))
        bridge.detach()

        let second = makeSession(defaults: defaults, journal: journal, account: { account })
        second.debugBindRoom(room(role: .guest, writeAllowed: true, seat: "seat-b"),
            snapshot: snapshot(revision: 5, project: initial.project, writeAllowed: true, seat: "seat-b"))
        let secondBridge = try XCTUnwrap(CoScoringBasketballBridge(gameType: "basketball",
            checkpoint: initial.checkpoint, revision: 5, session: second))
        secondBridge.store.send(.addPoints(side: .left, points: 2))
        let secondIdentity = try XCTUnwrap(second.currentPendingIdentity())
        XCTAssertNotNil(journal.load(for: secondIdentity))
        second.debugReceive(try stateEnvelope(snapshot(revision: 5, project: initial.project,
            writeAllowed: false, seat: "seat-b")))
        XCTAssertNil(journal.load(for: secondIdentity))
        XCTAssertNotNil(secondBridge.pendingReview)
        secondBridge.detach()
    }

    func testEndingTheRoomDropsThePendingJournal() throws {
        let (journal, defaults) = try newStore()
        var account: String? = "acct"
        let session = makeSession(defaults: defaults, journal: journal, account: { account })
        let initial = basketballState()
        session.debugBindRoom(room(), snapshot: snapshot(revision: 5, project: initial.project))
        let bridge = try XCTUnwrap(CoScoringBasketballBridge(gameType: "basketball",
            checkpoint: initial.checkpoint, revision: 5, session: session))
        bridge.store.send(.addPoints(side: .left, points: 2))
        let identity = try XCTUnwrap(session.currentPendingIdentity())
        session.endFromServer(confirmedEnded: false)
        XCTAssertNil(journal.load(for: identity))
        bridge.detach()
    }

    func testS1RestartRestoresTheFrozenCommit() throws {
        let (journal, defaults) = try newStore()
        var account: String? = "acct"
        let url = try LocalizationTestSupport.requireHostPath(
            URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("Fixtures/android-s1-rally-v1.json")
        )
        let decoded = try JSONDecoder().decode(CoScoreJSON.self, from: Data(contentsOf: url))
        let raw = try XCTUnwrap(decoded.objectValue)
        let project = CoScoreProjectState(codec: try XCTUnwrap(raw["codec"]?.stringValue),
                                          payload: raw["payload"] ?? .object([:]))
        let checkpoint = try XCTUnwrap(CoScoreS1WireCodec.decode(project, gameType: .badminton))
        let session = makeSession(defaults: defaults, journal: journal, account: { account })
        session.debugBindRoom(room(gameType: "badminton"),
            snapshot: snapshot(revision: 5, project: project, gameType: "badminton"))
        let bridge = try XCTUnwrap(CoScoringS1Bridge(gameType: .badminton, checkpoint: checkpoint,
            revision: 5, session: session))
        bridge.rallyStore?.send(.pointWon(.left))
        XCTAssertEqual(bridge.pendingCount, 1)
        let sent = try XCTUnwrap(session.debugSentCommits.first)
        let identity = try XCTUnwrap(session.currentPendingIdentity())
        bridge.rallyStore?.send(.pointWon(.right))
        let waiting = try XCTUnwrap(journal.load(for: identity))
        let tail = try XCTUnwrap(waiting.tail)
        XCTAssertEqual(waiting.head?.project, sent.projectState)
        XCTAssertEqual(session.debugSentCommits.count, 1)
        bridge.detach()
        let second = makeSession(defaults: defaults, journal: journal, account: { account })
        second.debugBindRoom(room(gameType: "badminton"),
            snapshot: snapshot(revision: 5, project: project, gameType: "badminton"))
        let restored = try XCTUnwrap(CoScoringS1Bridge(gameType: .badminton, checkpoint: checkpoint,
            revision: 5, session: second))
        XCTAssertEqual(restored.pendingCount, 2)
        XCTAssertEqual(second.debugSentCommits.count, 1)
        XCTAssertEqual(second.debugSentCommits.first?.opId, sent.opId)
        XCTAssertEqual(second.debugSentCommits.first?.expectedRevision, 5)
        XCTAssertEqual(second.debugSentCommits.first?.projectState, sent.projectState)
        second.debugReceive(try stateEnvelope(snapshot(revision: 6, project: sent.projectState,
            ack: sent.opId, gameType: "badminton")))
        XCTAssertEqual(second.debugSentCommits.last?.opId, tail.opId)
        second.debugReceive(try stateEnvelope(snapshot(revision: 7, project: tail.project,
            ack: tail.opId, gameType: "badminton")))
        XCTAssertEqual(restored.pendingCount, 0)
        XCTAssertNil(journal.load(for: identity))
        restored.detach()
    }

    func testNativeBridgeRestartRestoresTheSameCommit() throws {
        let (journal, defaults) = try newStore()
        var account: String? = "acct"
        let session = makeSession(defaults: defaults, journal: journal, account: { account })
        let adapter = PendingJournalFakeAdapter()
        let state = CoScoreProjectState(codec: "journal.test.v1",
                                        payload: .object(["points": .number(1)]))
        let initial = snapshot(revision: 5, project: state, gameType: "journal_test")
        session.debugBindRoom(room(gameType: "journal_test"), snapshot: initial, subscribed: false)
        let bridge = try XCTUnwrap(NativeRoomProjectBridge(adapter: adapter, snapshot: initial,
            session: session))
        let addOne: NativeRoomProjectBridge.Transform = { project in
            guard let points = project.payload["points"]?.intValue else { return nil }
            return CoScoreProjectState(codec: project.codec,
                payload: .object(["points": .number(Double(points + 1))]))
        }
        XCTAssertTrue(bridge.enqueue(addOne))
        XCTAssertTrue(bridge.enqueue(addOne))
        XCTAssertEqual(bridge.pendingCount, 2)
        XCTAssertTrue(session.debugSentCommits.isEmpty)
        let identity = try XCTUnwrap(session.currentPendingIdentity())
        let waiting = try XCTUnwrap(journal.load(for: identity))
        let sent = try XCTUnwrap(waiting.head)
        let tail = try XCTUnwrap(waiting.tail)
        bridge.detach()
        let second = makeSession(defaults: defaults, journal: journal, account: { account })
        second.debugBindRoom(room(gameType: "journal_test"), snapshot: initial)
        let restored = try XCTUnwrap(NativeRoomProjectBridge(adapter: adapter, snapshot: initial,
            session: second))
        XCTAssertEqual(restored.pendingCount, 2)
        XCTAssertEqual(second.debugSentCommits.count, 1)
        XCTAssertEqual(second.debugSentCommits.first?.opId, sent.opId)
        XCTAssertEqual(second.debugSentCommits.first?.expectedRevision, 5)
        XCTAssertEqual(second.debugSentCommits.first?.projectState, sent.project)
        second.debugReceive(try stateEnvelope(snapshot(revision: 6, project: sent.project,
            ack: sent.opId, gameType: "journal_test")))
        XCTAssertEqual(second.debugSentCommits.last?.opId, tail.opId)
        second.debugReceive(try stateEnvelope(snapshot(revision: 7, project: tail.project,
            ack: tail.opId, gameType: "journal_test")))
        XCTAssertEqual(restored.pendingCount, 0)
        XCTAssertNil(journal.load(for: identity))
        restored.detach()
    }

    func testReopeningNativeBridgeKeepsPendingCommitAndReplacementCallbacks() throws {
        let (journal, defaults) = try newStore()
        let session = makeSession(defaults: defaults, journal: journal, account: { "acct" })
        let adapter = PendingJournalFakeAdapter()
        func project(_ points: Int) -> CoScoreProjectState {
            .init(codec: "journal.test.v1", payload: .object(["points": .n(points)]))
        }
        let initial = snapshot(revision: 5, project: project(1), gameType: adapter.gameType)
        session.debugBindRoom(room(gameType: adapter.gameType), snapshot: initial)
        let old = try XCTUnwrap(NativeRoomProjectBridge(adapter: adapter, snapshot: initial, session: session))
        XCTAssertTrue(old.enqueue { _ in project(2) })
        let identity = try XCTUnwrap(session.currentPendingIdentity())
        let commit = try XCTUnwrap(journal.load(for: identity)?.head)
        let replacement = try XCTUnwrap(NativeRoomProjectBridge(adapter: adapter, snapshot: initial, session: session))
        defer { replacement.detach() }
        XCTAssertTrue(old.readOnly)
        XCTAssertEqual(replacement.projected, project(2))
        XCTAssertEqual(session.debugSentCommits.last?.opId, commit.opId)
        XCTAssertFalse(old.enqueue { _ in project(99) })
        old.resolvePending(discard: true)
        old.detach()
        XCTAssertEqual(journal.load(for: identity)?.head, commit)

        session.debugReceive(try stateEnvelope(snapshot(revision: 6, project: commit.project,
            ack: commit.opId, gameType: adapter.gameType)))
        XCTAssertEqual(replacement.pendingCount, 0)
        session.debugReceive(try stateEnvelope(snapshot(revision: 7, project: project(3), gameType: adapter.gameType)))
        XCTAssertEqual(replacement.projected, project(3))
    }

    func testBasketballUsesRoomTimeForRemoteClockAndLocalPause() throws {
        let (journal, defaults) = try newStore()
        let session = makeSession(defaults: defaults, journal: journal, account: { "acct" })
        let initial = basketballState()
        session.debugBindRoom(room(), snapshot: snapshot(revision: 5, project: initial.project))
        let bridge = try XCTUnwrap(CoScoringBasketballBridge(gameType: "basketball", checkpoint: initial.checkpoint,
                                                           revision: 5, session: session))
        defer { bridge.detach() }
        let serverNow = Int64(Date().timeIntervalSince1970 * 1_000) - 242_000
        var running = initial.checkpoint.state
        running.gameRunning = true
        running.shotRunning = true
        let project = CoScoreBasketballCodec.encode(gameType: "basketball", state: running,
                                                     anchorEpochMs: serverNow - 6_000, clockStarted: true)
        var envelope = try stateEnvelope(snapshot(revision: 6, project: project))
        envelope.timestamp = serverNow
        session.debugReceive(envelope)
        XCTAssertEqual(bridge.store.state.gameTimeSeconds, 594)
        XCTAssertEqual(bridge.store.state.shotTimeSeconds, 18)
        var stale = try stateEnvelope(snapshot(revision: 5, project: initial.project))
        stale.timestamp = serverNow + 242_000
        session.debugReceive(stale)
        bridge.store.send(.setClockRunning(false))
        let sent = try XCTUnwrap(session.debugSentCommits.first)
        let paused = try XCTUnwrap(CoScoreBasketballCodec.decode(sent.projectState, gameType: "basketball"))
        XCTAssertFalse(paused.state.gameRunning)
        XCTAssertEqual(paused.state.gameTimeSeconds, 594)
        XCTAssertEqual(paused.state.shotTimeSeconds, 18)
        XCTAssertTrue((serverNow..<(serverNow + 1_000)).contains(paused.anchorEpochMs))
    }

    func testReopeningBasketballBridgeKeepsReplacementCallbacks() throws {
        let (journal, defaults) = try newStore()
        let session = makeSession(defaults: defaults, journal: journal, account: { "acct" })
        let initial = basketballState()
        session.debugBindRoom(room(), snapshot: snapshot(revision: 5, project: initial.project))
        let old = try XCTUnwrap(CoScoringBasketballBridge(gameType: "basketball", checkpoint: initial.checkpoint,
                                                        revision: 5, session: session))
        let replacement = try XCTUnwrap(CoScoringBasketballBridge(gameType: "basketball", checkpoint: initial.checkpoint,
                                                                revision: 5, session: session))
        defer { replacement.detach() }
        XCTAssertTrue(old.readOnly)
        old.detach()
        session.debugReceive(try stateEnvelope(snapshot(revision: 6, project: basketballState(score: 2).project)))
        XCTAssertEqual(replacement.store.state.leftScore, 2)
        replacement.store.send(.addPoints(side: .left, points: 1))
        XCTAssertEqual(replacement.pendingCount, 1)
        XCTAssertEqual(session.debugSentCommits.count, 1)
    }

    func testReopeningS1BridgeKeepsReplacementCallbacks() throws {
        let (journal, defaults) = try newStore()
        let session = makeSession(defaults: defaults, journal: journal, account: { "acct" })
        let url = try LocalizationTestSupport.requireHostPath(
            URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("Fixtures/android-s1-rally-v1.json")
        )
        let raw = try XCTUnwrap(JSONDecoder().decode(CoScoreJSON.self, from: Data(contentsOf: url)).objectValue)
        let project = CoScoreProjectState(codec: try XCTUnwrap(raw["codec"]?.stringValue),
                                          payload: raw["payload"] ?? .object([:]))
        let checkpoint = try XCTUnwrap(CoScoreS1WireCodec.decode(project, gameType: .badminton))
        session.debugBindRoom(room(gameType: "badminton"),
            snapshot: snapshot(revision: 5, project: project, gameType: "badminton"))
        let old = try XCTUnwrap(CoScoringS1Bridge(gameType: .badminton, checkpoint: checkpoint, revision: 5, session: session))
        let replacement = try XCTUnwrap(CoScoringS1Bridge(gameType: .badminton, checkpoint: checkpoint, revision: 5, session: session))
        defer { replacement.detach() }
        XCTAssertTrue(old.readOnly)
        old.detach()
        replacement.rallyStore?.send(.pointWon(.left))
        let sent = try XCTUnwrap(session.debugSentCommits.first)
        XCTAssertEqual(replacement.pendingCount, 1)
        session.debugReceive(try stateEnvelope(snapshot(revision: 6, project: sent.projectState,
            ack: sent.opId, gameType: "badminton")))
        XCTAssertEqual(replacement.pendingCount, 0)
    }

    func testNativeBridgeAppliesPeerSnapshotsWithoutLocalEdits() throws {
        for role in [CoScoreRole.host, .guest] {
            let (journal, defaults) = try newStore()
            let session = makeSession(defaults: defaults, journal: journal, account: { "acct" })
            let adapter = PendingJournalFakeAdapter()
            func project(_ points: Int) -> CoScoreProjectState {
                CoScoreProjectState(codec: "journal.test.v1", payload: .object(["points": .n(points)]))
            }
            let initial = snapshot(revision: 5, project: project(1), writeAllowed: true,
                                   seat: "guest", gameType: adapter.gameType)
            session.debugBindRoom(room(gameType: adapter.gameType, role: role,
                                       writeAllowed: true, seat: "guest"), snapshot: initial)
            let bridge = try XCTUnwrap(NativeRoomProjectBridge(adapter: adapter, snapshot: initial,
                                                              session: session))
            defer { bridge.detach() }

            let peer = snapshot(revision: 6, project: project(2), writeAllowed: true,
                                seat: "guest", gameType: adapter.gameType)
            session.debugReceive(try stateEnvelope(peer))
            XCTAssertEqual(bridge.confirmed, project(2))
            XCTAssertEqual(bridge.projected, project(2))
            XCTAssertEqual(bridge.pendingCount, 0)
            XCTAssertTrue(session.debugSentCommits.isEmpty)

            // An out-of-order frame must not undo the newly displayed score.
            session.debugReceive(try stateEnvelope(initial))
            XCTAssertEqual(bridge.projected, project(2))
        }
    }

    func testNativeBridgeConflictAppliesPeerSnapshotWithoutLocalEdits() throws {
        for role in [CoScoreRole.host, .guest] {
            let (journal, defaults) = try newStore()
            let session = makeSession(defaults: defaults, journal: journal, account: { "acct" })
            let adapter = PendingJournalFakeAdapter()
            func project(_ points: Int) -> CoScoreProjectState {
                CoScoreProjectState(codec: "journal.test.v1", payload: .object(["points": .n(points)]))
            }
            let initial = snapshot(revision: 5, project: project(1), writeAllowed: true,
                                   seat: "guest", gameType: adapter.gameType)
            session.debugBindRoom(room(gameType: adapter.gameType, role: role,
                                       writeAllowed: true, seat: "guest"), snapshot: initial)
            let bridge = try XCTUnwrap(NativeRoomProjectBridge(adapter: adapter, snapshot: initial,
                                                              session: session))
            defer { bridge.detach() }

            let peer = snapshot(revision: 6, project: project(2), writeAllowed: true,
                                seat: "guest", gameType: adapter.gameType)
            session.debugReceive(WsEnvelope(
                type: WsMessageType.coScoreProjectConflict.rawValue,
                payload: ["snapshot": try snapshotPayload(peer)],
                timestamp: 0
            ))
            XCTAssertEqual(bridge.confirmed, project(2))
            XCTAssertEqual(bridge.projected, project(2))
            XCTAssertEqual(bridge.pendingCount, 0)
            XCTAssertTrue(session.debugSentCommits.isEmpty)
        }
    }
}

@MainActor
private final class PendingJournalFakeAdapter: NativeRoomProjectAdapter {
    let gameType = "journal_test"
    func accepts(_ project: CoScoreProjectState) -> Bool { project.codec == "journal.test.v1" }
    func display(_ project: CoScoreProjectState) -> ScoreboardDisplayState? { nil }
    func participants(_ project: CoScoreProjectState) -> [CoScoreJSON] {
        [.object(["id": .string("team_0"), "name": .string("Red"),
                  "score": .n(project.payload["points"]?.intValue ?? 0)])]
    }
}
