import XCTest
import ScoreCore
@testable import jifen

@MainActor
final class CoScoringProtocolTests: XCTestCase {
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
            intent: .addPoints(side: .left, points: 2)
        )
        let second = CoScoringBasketballBridge.PendingOp(
            id: "op-2",
            intent: .addPoints(side: .left, points: 3)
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
            .apply(targetSeatId: "seat-a", currentWriterSeatId: nil)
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
}
