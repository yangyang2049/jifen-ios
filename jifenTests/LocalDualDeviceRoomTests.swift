import XCTest
import ScoreCore
@testable import jifen

/// 独立双设备本地房间：不依赖云端、账号或网络。
/// 两台“设备”各自持有检查点副本，通过一个只存在内存里的本地房间提交/广播；
/// 编解码与落子全部复用真实 `CoScoreS1WireCodec` / `CoScoringS1Bridge.apply`。
@MainActor
final class LocalDualDeviceRoomTests: XCTestCase {
    // MARK: - Local room broker

    private enum CommitResult {
        case accepted(snapshot: CoScoreSnapshot)
        case duplicate(snapshot: CoScoreSnapshot)
        case rejected(String)
    }

    @MainActor
    private final class LocalRoomBroker {
        let matchId = "local-room-362"
        let shortCode = "362241"
        private(set) var revision = 0
        private(set) var roomVersion = 0
        private(set) var projectStartRevision: Int?
        private(set) var started = false
        private(set) var ended = false
        private(set) var gameType: String?
        private(set) var projectState: CoScoreProjectState?
        private(set) var writeAllowed = false
        private(set) var guestSeatId: String?
        private var opSnapshots: [String: CoScoreSnapshot] = [:]
        private(set) var history: [CoScoreSnapshot] = []

        func joinGuest(seatId: String) -> Bool {
            guard !ended, guestSeatId == nil else { return false }
            guestSeatId = seatId
            roomVersion += 1
            return true
        }

        @discardableResult
        func start(gameType: String, projectState: CoScoreProjectState) -> CoScoreSnapshot? {
            guard !ended, !started else { return nil }
            started = true
            self.gameType = gameType
            self.projectState = projectState
            revision += 1
            projectStartRevision = revision
            let snapshot = currentSnapshot()
            history.append(snapshot)
            return snapshot
        }

        @discardableResult
        func setWriteAllowed(_ allowed: Bool, seatId: String) -> CoScoreSnapshot? {
            guard started, !ended, guestSeatId == seatId else { return nil }
            writeAllowed = allowed
            roomVersion += 1
            revision += 1
            let snapshot = currentSnapshot()
            history.append(snapshot)
            return snapshot
        }

        func endRoom() -> Bool {
            guard !ended else { return false }
            ended = true
            writeAllowed = false
            roomVersion += 1
            return true
        }

        func snapshot(at revision: Int? = nil) -> CoScoreSnapshot? {
            guard let revision else { return currentSnapshot() }
            return history.last { $0.revision == revision } ?? currentSnapshot()
        }

        func commit(
            opId: String,
            role: CoScoreRole,
            seatId: String?,
            expectedRevision: Int,
            intent: CoScoringS1Bridge.PendingOp.Intent,
            at now: Int64
        ) -> CommitResult {
            if let previous = opSnapshots[opId] {
                return .duplicate(snapshot: previous)
            }
            guard !ended else { return .rejected("room_ended") }
            guard started, let gameType, let storedProjectState = projectState else { return .rejected("not_started") }
            guard role == .host || (writeAllowed && seatId != nil && seatId == guestSeatId) else {
                return .rejected("not_writable")
            }
            guard expectedRevision == revision else {
                return .rejected("stale_revision:\(expectedRevision)!=\(revision)")
            }
            guard let resolvedGameType = CoScoreS1ProjectCatalog.gameType(forWire: gameType),
                  let checkpoint = CoScoreS1WireCodec.decode(storedProjectState, gameType: resolvedGameType),
                  let nextCheckpoint = CoScoringS1Bridge.apply(intent, to: checkpoint, at: now) else {
                return .rejected("reducer_rejected")
            }
            let nextState = CoScoreS1WireCodec.encode(nextCheckpoint)
            guard CoScoreS1WireCodec.decode(nextState, gameType: resolvedGameType) != nil else {
                return .rejected("wire_roundtrip_mismatch")
            }
            projectState = nextState
            revision += 1
            let snapshot = currentSnapshot()
            opSnapshots[opId] = snapshot
            history.append(snapshot)
            return .accepted(snapshot: snapshot)
        }

        private func currentSnapshot() -> CoScoreSnapshot {
            CoScoreSnapshot(
                matchId: matchId,
                revision: revision,
                red: 0,
                blue: 0,
                started: started,
                gameType: gameType,
                guestWriteAllowed: writeAllowed,
                guestSeatId: guestSeatId,
                roomVersion: roomVersion,
                projectState: projectState,
                ackOpId: nil,
                opId: nil,
                participants: nil,
                projectStartRevision: projectStartRevision
            )
        }
    }

    /// 一台设备的本地副本；与另一台设备不共享任何可变状态。
    @MainActor
    private final class LocalRoomClient {
        let role: CoScoreRole
        let seatId: String?
        let broker: LocalRoomBroker
        private(set) var checkpoint: CoScoreS1Checkpoint?
        private(set) var revision = -1
        private(set) var projectStartRevision: Int?
        private(set) var gameType: String?
        private(set) var knownWriteAllowed = false
        private(set) var acceptedOps: [String] = []
        var connected = true

        init(role: CoScoreRole, seatId: String?, broker: LocalRoomBroker) {
            self.role = role
            self.seatId = seatId
            self.broker = broker
        }

        var canWrite: Bool {
            role == .host || (knownWriteAllowed && seatId == broker.guestSeatId)
        }

        @discardableResult
        func sync(force: Bool = false) -> Bool {
            guard connected || force, let snapshot = broker.snapshot() else { return false }
            guard CoScoreRoomVersion.accepts(snapshot.revision, current: revision >= 0 ? revision : nil) else {
                return false
            }
            guard let rawGameType = snapshot.gameType,
                  let resolved = CoScoreS1ProjectCatalog.gameType(forWire: rawGameType),
                  let state = snapshot.projectState,
                  let decoded = CoScoreS1WireCodec.decode(state, gameType: resolved) else {
                return false
            }
            checkpoint = decoded
            revision = snapshot.revision
            projectStartRevision = snapshot.projectStartRevision
            gameType = rawGameType
            knownWriteAllowed = snapshot.guestWriteAllowed
            return true
        }

        func submit(
            opId: String,
            intent: CoScoringS1Bridge.PendingOp.Intent,
            at now: Int64,
            dropAcknowledgment: Bool = false
        ) -> CommitResult {
            guard connected else { return .rejected("offline") }
            let result = broker.commit(
                opId: opId,
                role: role,
                seatId: seatId,
                expectedRevision: max(revision, 0),
                intent: intent,
                at: now
            )
            if dropAcknowledgment { return result }
            switch result {
            case .accepted(let snapshot), .duplicate(let snapshot):
                if revision <= snapshot.revision {
                    _ = sync(force: true)
                }
                if case .accepted = result, !acceptedOps.contains(opId) {
                    acceptedOps.append(opId)
                }
            case .rejected:
                break
            }
            return result
        }
    }

    private func makeBadmintonRoom() throws -> (LocalRoomBroker, LocalRoomClient, LocalRoomClient, CoScoreS1Checkpoint) {
        let broker = LocalRoomBroker()
        let host = LocalRoomClient(role: .host, seatId: nil, broker: broker)
        let guest = LocalRoomClient(role: .guest, seatId: "seat-guest-1", broker: broker)
        XCTAssertTrue(broker.joinGuest(seatId: "seat-guest-1"))
        let setup = SportsSetupResult(team1Name: "主队", team2Name: "客队", maxSets: 1, autoChangeSides: false)
        let checkpoint = try XCTUnwrap(CoScoreS1CheckpointFactory.checkpoint(
            gameType: .badminton, setup: setup, now: 1_796_400_000_000
        ))
        let snapshot = try XCTUnwrap(broker.start(
            gameType: "badminton", projectState: CoScoreS1WireCodec.encode(checkpoint)
        ))
        XCTAssertTrue(host.sync(force: true))
        XCTAssertTrue(guest.sync(force: true))
        XCTAssertEqual(host.revision, snapshot.revision)
        XCTAssertEqual(host.checkpoint, guest.checkpoint)
        XCTAssertEqual(score(try XCTUnwrap(host.checkpoint)).left, 0)
        XCTAssertEqual(score(try XCTUnwrap(guest.checkpoint)).right, 0)
        return (broker, host, guest, checkpoint)
    }


    private func rallyState(_ checkpoint: CoScoreS1Checkpoint) -> RallyMatchState? {
        guard case .rally(let state) = checkpoint.payload else { return nil }
        return state
    }

    private func score(_ checkpoint: CoScoreS1Checkpoint) -> (left: Int, right: Int, sets: String, finished: Bool) {
        guard case .rally(let state) = checkpoint.payload else { fatalError("expected rally checkpoint") }
        return (state.leftPoints, state.rightPoints, "\(state.leftSets):\(state.rightSets)", state.finished)
    }

    // MARK: - Tests

    func testTwoIndependentDevicesJoinScoreAuthorizeRevokeAndFinish() throws {
        let (broker, host, guest, _) = try makeBadmintonRoom()
        XCTAssertEqual(broker.shortCode, "362241")
        XCTAssertEqual(CoScoreRoomCode.sixDigits("362-241"), "362241")

        // 未授权：协作端只读，提交被拒绝且不改变房间。
        XCTAssertFalse(guest.canWrite)
        let readOnlyAttempt = guest.submit(
            opId: "guest-before-auth", intent: .rally(.pointWon(.left)), at: 10
        )
        guard case .rejected(let reason) = readOnlyAttempt else {
            return XCTFail("Guest must be read-only before authorization")
        }
        XCTAssertEqual(reason, "not_writable")
        XCTAssertEqual(broker.revision, 1)

        // 房主授权后，协作端提交 1 分但 ack 丢失；房主已看到 1:0，协作端仍停在旧 revision。
        XCTAssertNotNil(broker.setWriteAllowed(true, seatId: "seat-guest-1"))
        XCTAssertTrue(host.sync(force: true))
        XCTAssertTrue(guest.sync(force: true))
        XCTAssertTrue(guest.canWrite)
        let guestRevisionBeforeCommit = guest.revision
        let guestPoint = guest.submit(
            opId: "guest-1", intent: .rally(.pointWon(.left)), at: 20, dropAcknowledgment: true
        )
        guard case .accepted(let guestSnapshot) = guestPoint else {
            return XCTFail("Authorized guest write should be accepted: \(guestPoint)")
        }
        XCTAssertTrue(host.sync(force: true))
        XCTAssertEqual(guestSnapshot.revision, 3)
        XCTAssertEqual(guest.revision, guestRevisionBeforeCommit, "Lost ack must leave guest on old revision")
        XCTAssertEqual(score(try XCTUnwrap(host.checkpoint)).left, 1)
        XCTAssertEqual(score(try XCTUnwrap(guest.checkpoint)).left, 0)

        // 延迟写入/重复 ack：协作端带着旧 revision 重发同 opId，返回缓存 ack 并幂等补齐，不重复得分。
        let duplicate = guest.submit(
            opId: "guest-1", intent: .rally(.pointWon(.left)), at: 21, dropAcknowledgment: false
        )
        guard case .duplicate(let duplicateSnapshot) = duplicate else {
            return XCTFail("Duplicate op must return cached ack")
        }
        XCTAssertEqual(duplicateSnapshot.revision, guestSnapshot.revision)
        XCTAssertEqual(guest.revision, 3)
        XCTAssertEqual(broker.snapshot()?.revision, 3)
        XCTAssertEqual(score(try XCTUnwrap(guest.checkpoint)).left, 1)
        XCTAssertEqual(score(try XCTUnwrap(host.checkpoint)).left, 1)

        // 房主加分，协作端断线后重连补齐；中间缺帧不会跳回旧版本。
        guest.connected = false
        let hostPoint = host.submit(opId: "host-1", intent: .rally(.pointWon(.right)), at: 30)
        guard case .accepted = hostPoint else { return XCTFail("Host write must be accepted") }
        let staleSync = guest.sync()
        XCTAssertFalse(staleSync, "Disconnected guest must not advance")
        XCTAssertEqual(score(try XCTUnwrap(guest.checkpoint)).right, 0)
        guest.connected = true
        XCTAssertTrue(guest.sync())
        XCTAssertEqual(score(try XCTUnwrap(host.checkpoint)).left, 1)
        XCTAssertEqual(score(try XCTUnwrap(host.checkpoint)).right, 1)
        XCTAssertEqual(guest.revision, broker.revision)

        // 撤销写入权限：旧快照被拒、协作端写入再次被拒，房主仍可继续。
        XCTAssertNotNil(broker.setWriteAllowed(false, seatId: "seat-guest-1"))
        XCTAssertTrue(host.sync(force: true))
        XCTAssertTrue(guest.sync(force: true))
        let revoked = guest.submit(opId: "guest-after-revoke", intent: .rally(.pointWon(.left)), at: 40)
        guard case .rejected(let revokedReason) = revoked else { return XCTFail("Revoked guest must not write") }
        XCTAssertEqual(revokedReason, "not_writable")
        XCTAssertFalse(guest.canWrite)

        // 异常中断：协作端把本地快照序列化后“重启”，再继续到 21 分自然完赛。
        let restartRaw = try JSONEncoder().encode(try XCTUnwrap(broker.snapshot()?.projectState))
        let restartedState = try JSONDecoder().decode(CoScoreProjectState.self, from: restartRaw)
        let decodedAfterRestart = try XCTUnwrap(CoScoreS1WireCodec.decode(restartedState, gameType: .badminton))
        XCTAssertEqual(decodedAfterRestart, host.checkpoint)

        var pointIndex = 0
        while !score(try XCTUnwrap(host.checkpoint)).finished && pointIndex < 60 {
            let op = "host-finish-\(pointIndex)"
            let result = host.submit(opId: op, intent: .rally(.pointWon(.left)), at: Int64(100 + pointIndex))
            guard case .accepted = result else {
                return XCTFail("Host finish point \(pointIndex) rejected: \(result)")
            }
            pointIndex += 1
        }
        let final = score(try XCTUnwrap(host.checkpoint))
        XCTAssertTrue(final.finished)
        XCTAssertEqual(final.sets, "1:0")
        // 线协议约定：终局动作 SET_END 落盘后比分归零，由局分携带胜负。
        XCTAssertEqual(final.left, 0)
        XCTAssertEqual(final.right, 0)
        XCTAssertTrue(guest.sync())
        XCTAssertEqual(guest.checkpoint, host.checkpoint)

        // 结束后保护：任何设备再提交都被拒绝，比分不变。
        let revisionAtFinish = broker.revision
        let lateHost = host.submit(opId: "host-late", intent: .rally(.pointWon(.right)), at: 999)
        guard case .rejected = lateHost else { return XCTFail("Post-finish point must be rejected") }
        let lateGuest = guest.submit(opId: "guest-late", intent: .rally(.pointWon(.left)), at: 999)
        guard case .rejected = lateGuest else { return XCTFail("Post-finish guest point must be rejected") }
        XCTAssertEqual(broker.revision, revisionAtFinish)

        // 房间结束：禁止再写入/加入。
        XCTAssertTrue(broker.endRoom())
        let afterEnd = host.submit(opId: "host-ended", intent: .rally(.pointWon(.left)), at: 1_000)
        guard case .rejected(let endReason) = afterEnd else { return XCTFail("Ended room must reject writes") }
        XCTAssertEqual(endReason, "room_ended")
        XCTAssertFalse(broker.joinGuest(seatId: "seat-guest-2"))
    }

    func testPingPongDeuceWinnerAndOutOfOrderCommitAreCorrectAcrossTwoDevices() throws {
        let broker = LocalRoomBroker()
        let host = LocalRoomClient(role: .host, seatId: nil, broker: broker)
        let guest = LocalRoomClient(role: .guest, seatId: "seat-guest-1", broker: broker)
        XCTAssertTrue(broker.joinGuest(seatId: "seat-guest-1"))
        let setup = SportsSetupResult(team1Name: "左", team2Name: "右", maxSets: 1, autoChangeSides: false)
        let checkpoint = try XCTUnwrap(CoScoreS1CheckpointFactory.checkpoint(
            gameType: .pingpong, setup: setup, now: 1_796_400_000_000
        ))
        _ = broker.start(gameType: "pingpong", projectState: CoScoreS1WireCodec.encode(checkpoint))
        XCTAssertTrue(host.sync(force: true))
        XCTAssertTrue(guest.sync(force: true))
        XCTAssertNotNil(broker.setWriteAllowed(true, seatId: "seat-guest-1"))
        XCTAssertTrue(host.sync(force: true))
        XCTAssertTrue(guest.sync(force: true))

        // 10:10 后交替到 11:11，再由右方连得 2 分：必须判右方胜（fixture 暴露的 setWinner 回归）。
        var index = 0
        func point(_ side: MatchSide) {
            let actor = index.isMultiple(of: 2) ? host : guest
            let result = actor.submit(
                opId: "pp-\(index)", intent: .rally(.pointWon(side)), at: Int64(1_000 + index)
            )
            if case .rejected(let reason) = result {
                XCTFail("Point \(index) rejected: \(reason)")
            }
            XCTAssertTrue(host.sync(force: true))
            XCTAssertTrue(guest.sync(force: true))
            index += 1
        }
        for pointIndex in 0..<20 {
            point(pointIndex.isMultiple(of: 2) ? .left : .right)
        }
        XCTAssertEqual(score(try XCTUnwrap(host.checkpoint)).left, 10)
        XCTAssertEqual(score(try XCTUnwrap(host.checkpoint)).right, 10)
        XCTAssertFalse(score(try XCTUnwrap(host.checkpoint)).finished)
        point(.left)   // 11:10
        point(.right)  // 11:11
        point(.right)  // 11:12
        point(.right)  // 11:13
        let finished = score(try XCTUnwrap(host.checkpoint))
        XCTAssertTrue(finished.finished)
        XCTAssertEqual(finished.sets, "0:1", "Right side must win the deuce set")
        XCTAssertEqual(guest.checkpoint, host.checkpoint)

        // 旧 revision 的并发提交（out-of-order）被拒绝，不产生重复计分。
        let stale = broker.commit(
            opId: "stale-device", role: .host, seatId: nil, expectedRevision: 2,
            intent: .rally(.pointWon(.left)), at: 9_999
        )
        guard case .rejected(let staleReason) = stale else {
            return XCTFail("Stale revision commit must be rejected")
        }
        XCTAssertTrue(staleReason.hasPrefix("stale_revision"))
    }

    func testWritableRoomPreservesPingPongServiceAndDisplayAcrossClients() throws {
        for doubles in [false, true] {
            for five in [false, true] {
                let broker = LocalRoomBroker()
                let seat = "seat-guest-1"
                let host = LocalRoomClient(role: .host, seatId: nil, broker: broker)
                let guest = LocalRoomClient(role: .guest, seatId: seat, broker: broker)
                XCTAssertTrue(broker.joinGuest(seatId: seat))
                var setup = SportsSetupResult(team1Name: "A", team2Name: "B")
                setup.isSingles = !doubles
                setup.maxSets = 3
                setup.pointsPerSet = 21
                setup.pingPongServeEveryFive = five
                setup.team1Player1Name = "A1"
                setup.team1Player2Name = "A2"
                setup.team2Player1Name = "B1"
                setup.team2Player2Name = "B2"
                let game = CoScoreS1CheckpointFactory.effectiveGameType(.pingpong, setup: setup)
                let seed = try XCTUnwrap(CoScoreS1CheckpointFactory.checkpoint(
                    gameType: .pingpong, setup: setup, now: 1_796_400_000_000
                ))
                XCTAssertNotNil(broker.start(gameType: game.rawValue, projectState: CoScoreS1WireCodec.encode(seed)))
                XCTAssertNotNil(broker.setWriteAllowed(true, seatId: seat))
                XCTAssertTrue(host.sync(force: true))
                XCTAssertTrue(guest.sync(force: true))
                let initial = try XCTUnwrap(rallyState(try XCTUnwrap(host.checkpoint)))
                XCTAssertEqual(initial.rules.usesFivePointService, five)
                for n in 1...6 {
                    let writer = n.isMultiple(of: 2) ? host : guest
                    guard case .accepted = writer.submit(opId: "point-\(n)", intent: .rally(.pointWon(.left)), at: 20) else {
                        return XCTFail("Writable room rejected point \(n)")
                    }
                    XCTAssertTrue(host.sync(force: true))
                    XCTAssertTrue(guest.sync(force: true))
                    XCTAssertEqual(host.checkpoint, guest.checkpoint)
                    let state = try XCTUnwrap(rallyState(try XCTUnwrap(guest.checkpoint)))
                    XCTAssertEqual(state.leftPoints, n)
                    XCTAssertFalse(state.sidesSwapped)
                    XCTAssertEqual(state.servingSide == initial.servingSide, (n / (five ? 5 : 2)).isMultiple(of: 2))
                }
            }
        }
    }

    func testLocalRoomPingPongDoublesRotatesServerAndSurvivesRestart() throws {
        let broker = LocalRoomBroker()
        let host = LocalRoomClient(role: .host, seatId: nil, broker: broker)
        let guest = LocalRoomClient(role: .guest, seatId: "seat-guest-1", broker: broker)
        XCTAssertTrue(broker.joinGuest(seatId: "seat-guest-1"))
        let setup = SportsSetupResult(
            team1Name: "主队",
            team2Name: "客队",
            maxSets: 1,
            autoChangeSides: false,
            isSingles: false,
            team1Player1Name: "甲一",
            team1Player2Name: "甲二",
            team2Player1Name: "乙一",
            team2Player2Name: "乙二"
        )
        let resolved = CoScoreS1CheckpointFactory.effectiveGameType(.pingpong, setup: setup)
        XCTAssertEqual(resolved, .pingpongDoubles)
        let checkpoint = try XCTUnwrap(CoScoreS1CheckpointFactory.checkpoint(
            gameType: .pingpong, setup: setup, now: 1_796_400_000_000
        ))
        let snapshot = try XCTUnwrap(broker.start(
            gameType: resolved.rawValue, projectState: CoScoreS1WireCodec.encode(checkpoint)
        ))
        XCTAssertTrue(host.sync(force: true))
        XCTAssertTrue(guest.sync(force: true))
        XCTAssertEqual(host.revision, snapshot.revision)
        XCTAssertEqual(host.checkpoint, guest.checkpoint)
        XCTAssertNotNil(broker.setWriteAllowed(true, seatId: "seat-guest-1"))
        XCTAssertTrue(host.sync(force: true))
        XCTAssertTrue(guest.sync(force: true))

        let opening = try XCTUnwrap(rallyState(try XCTUnwrap(host.checkpoint)))
        let doubles = try XCTUnwrap(opening.doubles)
        XCTAssertEqual(doubles.playerNames, ["甲一", "乙一", "甲二", "乙二"], "槽位按左右队交替排列")
        let openingServerSlot = doubles.serverSlotIndex
        let openingServerName = try XCTUnwrap(doubles.serverName)
        XCTAssertNotNil(openingServerName)

        // 协作端与房主各得 1 分（0:0 → 1:0 → 2:0），双打每两分轮转发球，接发与发球轮转必须同步到两端。
        let guestPoint = guest.submit(opId: "doubles-guest-1", intent: .rally(.pointWon(.left)), at: 20)
        guard case .accepted = guestPoint else { return XCTFail("Guest doubles point rejected") }
        XCTAssertTrue(host.sync(force: true))
        XCTAssertTrue(guest.sync(force: true))
        let hostPoint = host.submit(opId: "doubles-host-2", intent: .rally(.pointWon(.left)), at: 30)
        guard case .accepted = hostPoint else { return XCTFail("Host doubles point rejected") }
        XCTAssertTrue(guest.sync(force: true))

        let afterTwo = try XCTUnwrap(rallyState(try XCTUnwrap(host.checkpoint)))
        XCTAssertEqual(afterTwo.leftPoints, 2)
        XCTAssertEqual(afterTwo.rightPoints, 0)
        let rotated = try XCTUnwrap(afterTwo.doubles)
        XCTAssertNotEqual(rotated.serverSlotIndex, openingServerSlot)
        XCTAssertNotEqual(rotated.serverName, openingServerName)
        XCTAssertEqual(rotated.serverSlotIndex, try XCTUnwrap(rallyState(try XCTUnwrap(guest.checkpoint))).doubles?.serverSlotIndex)
        XCTAssertEqual(rotated.receiverSlotIndex, try XCTUnwrap(rallyState(try XCTUnwrap(guest.checkpoint))).doubles?.receiverSlotIndex)

        // 异常中断：房主快照 JSON 序列化后重启解码，双打轮转状态不丢失。
        let raw = try JSONEncoder().encode(try XCTUnwrap(broker.snapshot()?.projectState))
        let restoredProject = try JSONDecoder().decode(CoScoreProjectState.self, from: raw)
        let restoredCheckpoint = try XCTUnwrap(CoScoreS1WireCodec.decode(restoredProject, gameType: resolved))
        XCTAssertEqual(restoredCheckpoint, host.checkpoint)
        let restoredState = try XCTUnwrap(rallyState(restoredCheckpoint))
        XCTAssertEqual(restoredState.doubles?.serverSlotIndex, rotated.serverSlotIndex)
        XCTAssertEqual(restoredState.doubles?.receiverSlotIndex, rotated.receiverSlotIndex)

        // 继续打完这一局；终局后两端状态一致且拒绝后续得分。
        var index = 3
        while !score(try XCTUnwrap(host.checkpoint)).finished && index < 40 {
            let actor = index.isMultiple(of: 2) ? host : guest
            let result = actor.submit(
                opId: "doubles-finish-\(index)", intent: .rally(.pointWon(.left)), at: Int64(100 + index)
            )
            guard case .accepted = result else { return XCTFail("Doubles finish point \(index) rejected") }
            XCTAssertTrue(host.sync(force: true))
            XCTAssertTrue(guest.sync(force: true))
            index += 1
        }
        let finished = score(try XCTUnwrap(host.checkpoint))
        XCTAssertTrue(finished.finished)
        XCTAssertEqual(finished.sets, "1:0")
        XCTAssertEqual(guest.checkpoint, host.checkpoint)
        let revisionAtFinish = broker.revision
        let late = guest.submit(opId: "doubles-late", intent: .rally(.pointWon(.right)), at: 9_999)
        guard case .rejected = late else { return XCTFail("Post-finish doubles point must be rejected") }
        XCTAssertEqual(broker.revision, revisionAtFinish)
    }
}
