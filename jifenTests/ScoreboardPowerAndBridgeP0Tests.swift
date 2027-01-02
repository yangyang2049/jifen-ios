import XCTest
import ScoreCore
@testable import jifen

@MainActor
final class ScoreboardPowerAndBridgeP0Tests: XCTestCase {
    private var tempDirectories: [URL] = []
    private var tempSuites: [String] = []

    override func tearDown() {
        for directory in tempDirectories { try? FileManager.default.removeItem(at: directory) }
        tempDirectories.removeAll()
        for suite in tempSuites { UserDefaults().removePersistentDomain(forName: suite) }
        tempSuites.removeAll()
        MatchWebSocketManager.shared.debugClearOfflineQueue()
        super.tearDown()
    }

    // MARK: - 1. Lazy Display Snapshot Publishing & External Display Lifecycle

    func testLocalSyncCoordinatorSkipsSnapshotAssemblyWithoutConsumerAndPublishesOnAttach() async {
        let coordinator = LocalScoreboardSyncCoordinator.shared
        let outputs = ScoreboardDisplayOutputs.shared
        var buildCount = 0
        var leftScore = 0

        coordinator.registerHost(
            snapshot: {
                buildCount += 1
                return LocalScoreboardDisplayState(
                    gameID: ScoreCore.GameType.badminton.rawValue,
                    title: "",
                    leftName: "A",
                    rightName: "B",
                    leftScore: "\(leftScore)",
                    rightScore: "0",
                    themeID: "default",
                    fontID: "default",
                    finished: false,
                    revision: 0
                )
            },
            handleIntent: { _ in }
        )
        defer { coordinator.unregisterHost() }

        XCTAssertFalse(coordinator.hasActiveDisplayConsumer)
        for score in 1...100 {
            leftScore = score
            coordinator.publishSnapshot()
        }
        XCTAssertEqual(buildCount, 0, "无投屏/共享/样式预览消费者时不得构建显示快照")
        XCTAssertNil(outputs.displayState)

        // 中途接入本地预览（例如打开样式编辑器）：应立即同步补发首帧。
        let previewID = UUID()
        coordinator.beginLocalPreviewConsumer(id: previewID)
        defer { coordinator.endLocalPreviewConsumer(id: previewID) }
        XCTAssertEqual(buildCount, 1)
        XCTAssertEqual(outputs.displayState?.teams.first?.score, 100)

        leftScore = 101
        coordinator.publishSnapshot()
        await Task.yield()
        XCTAssertEqual(buildCount, 2)
        XCTAssertEqual(outputs.displayState?.teams.first?.score, 101)

        // 消费者离开后释放租约，后续计分恢复零开销。
        coordinator.endLocalPreviewConsumer(id: previewID)
        XCTAssertFalse(coordinator.hasActiveDisplayConsumer)
        XCTAssertNil(outputs.displayState)

        leftScore = 102
        coordinator.publishSnapshot()
        XCTAssertEqual(buildCount, 2)
    }

    func testExternalDisplayMidMatchConnectTriggersImmediateFirstFrameAndDisconnectReleasesOutput() async {
        let coordinator = LocalScoreboardSyncCoordinator.shared
        let outputs = ScoreboardDisplayOutputs.shared
        let external = ExternalDisplayCoordinator.shared
        var buildCount = 0
        var leftScore = 7
        let rightScore = 5

        coordinator.registerHost(
            snapshot: {
                buildCount += 1
                return LocalScoreboardDisplayState(
                    gameID: ScoreCore.GameType.pingpong.rawValue,
                    title: "",
                    leftName: "Red",
                    rightName: "Blue",
                    leftScore: "\(leftScore)",
                    rightScore: "\(rightScore)",
                    themeID: "default",
                    fontID: "default",
                    finished: false,
                    revision: 0
                )
            },
            handleIntent: { _ in }
        )
        defer { coordinator.unregisterHost() }
        XCTAssertEqual(buildCount, 0)
        XCTAssertNil(outputs.displayState)

        // 1. 静止计分板中途接入独立外接屏：必须立刻构建首帧并输出 7:5。
        external.externalSceneConnected()
        XCTAssertTrue(coordinator.hasActiveDisplayConsumer)
        XCTAssertEqual(buildCount, 1)
        XCTAssertEqual(outputs.displayState?.teams.first?.score, 7)
        XCTAssertEqual(outputs.displayState?.teams.last?.score, 5)

        // 2. 断开外接屏：必须立即清除旧输出并恢复无消费者零开销。
        external.externalSceneDisconnected()
        external.refreshStatus()
        XCTAssertFalse(coordinator.hasActiveDisplayConsumer)
        XCTAssertNil(outputs.displayState)

        leftScore = 9
        coordinator.publishSnapshot()
        XCTAssertEqual(buildCount, 1)

        // 3. 静止状态下再次重连独立外接屏：立即构建新首帧 9:5。
        external.externalSceneConnected()
        defer {
            external.externalSceneDisconnected()
            external.refreshStatus()
        }
        XCTAssertEqual(buildCount, 2)
        XCTAssertEqual(outputs.displayState?.teams.first?.score, 9)
        XCTAssertEqual(outputs.displayState?.teams.last?.score, 5)
    }

    // MARK: - 2. Basketball Clock Loop Power Gate

    func testBasketballClockLoopOnlyRunsWhileClockOrTimeoutActive() {
        let store = BasketballSessionStore(leftName: "Home", rightName: "Away", gameMode: .fiveVFive)
        store.startClock()
        defer { store.stopClock() }

        XCTAssertFalse(store.needsLiveClockTick)
        XCTAssertFalse(store.isClockLoopRunning, "开表前/暂停时不得启动 20Hz 轮询任务")

        store.send(.setClockRunning(true))
        XCTAssertTrue(store.needsLiveClockTick)
        XCTAssertTrue(store.isClockLoopRunning, "走表时应启动 50ms 时钟循环")

        store.send(.setClockRunning(false))
        XCTAssertFalse(store.needsLiveClockTick)
        XCTAssertFalse(store.isClockLoopRunning, "暂停后应立即停掉时钟循环")

        store.send(.useTimeout(side: .left))
        XCTAssertTrue(store.needsLiveClockTick)
        XCTAssertTrue(store.isClockLoopRunning, "暂停倒计时进行中应保持时钟循环")

        // 篮球规则：endTimeout 会恢复比赛走表，因此时钟循环继续运行；显式停表后应立即停止。
        store.send(.endTimeout)
        XCTAssertTrue(store.state.gameRunning)
        XCTAssertTrue(store.needsLiveClockTick)
        XCTAssertTrue(store.isClockLoopRunning)

        store.send(.setClockRunning(false))
        XCTAssertFalse(store.needsLiveClockTick)
        XCTAssertFalse(store.isClockLoopRunning, "显式停表后应立即停掉时钟循环")
    }

    // MARK: - 3. ScreenAwake Reference Counting

    func testScreenAwakeTracksOwnersAndReleasesWhenLastOwnerLeaves() {
        let ownerA = UUID()
        let ownerB = UUID()
        defer {
            ScreenAwake.update(ownerA, active: false)
            ScreenAwake.update(ownerB, active: false)
        }
        let baseline = ScreenAwake.activeOwnerCount

        ScreenAwake.update(ownerA, active: true)
        XCTAssertTrue(ScreenAwake.isIdleTimerDisabled)
        XCTAssertEqual(ScreenAwake.activeOwnerCount, baseline + 1)

        ScreenAwake.update(ownerB, active: true)
        XCTAssertEqual(ScreenAwake.activeOwnerCount, baseline + 2)

        ScreenAwake.update(ownerA, active: false)
        XCTAssertTrue(ScreenAwake.isIdleTimerDisabled)
        XCTAssertEqual(ScreenAwake.activeOwnerCount, baseline + 1)

        ScreenAwake.update(ownerB, active: false)
        XCTAssertEqual(ScreenAwake.activeOwnerCount, baseline)
        if baseline == 0 {
            XCTAssertFalse(ScreenAwake.isIdleTimerDisabled)
        }
    }

    // MARK: - 4. CoScoringBridgeEngine & Delayed ACK / Retry / Drift Regressions

    private func makeTestEnvironment() throws -> (CoScorePendingJournal, UserDefaults, CoScoringSession) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("coscore-p0-tests-\(UUID().uuidString)", isDirectory: true)
        tempDirectories.append(dir)
        let journal = CoScorePendingJournal(directory: dir)
        let suite = "coscore.p0.\(UUID().uuidString)"
        tempSuites.append(suite)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let session = CoScoringSession(
            defaults: defaults,
            currentAccount: { "acct-p0" },
            requestTicket: { _, _ in throw CancellationError() },
            pendingJournal: journal
        )
        return (journal, defaults, session)
    }

    private func makeRoom(
        matchId: String = "m-p0",
        gameType: String,
        role: CoScoreRole = .host,
        writeAllowed: Bool = true,
        seat: String? = nil
    ) -> CoScoringSession.RoomState {
        .init(
            matchId: matchId,
            shortCode: "123456",
            shortCodeExpiry: 0,
            role: role,
            gameType: gameType,
            started: true,
            guestWriteAllowed: writeAllowed,
            guestSeatId: seat,
            protocolVersion: 2,
            redName: "Red",
            blueName: "Blue"
        )
    }

    private func makeSnapshot(
        matchId: String = "m-p0",
        revision: Int,
        project: CoScoreProjectState,
        gameType: String,
        startRevision: Int = 0,
        ack: String? = nil,
        writeAllowed: Bool = true,
        seat: String? = nil
    ) -> CoScoreSnapshot {
        CoScoreSnapshot(
            matchId: matchId,
            revision: revision,
            red: 0,
            blue: 0,
            started: true,
            gameType: gameType,
            guestWriteAllowed: writeAllowed,
            guestSeatId: seat,
            roomVersion: nil,
            projectState: project,
            ackOpId: ack,
            opId: nil,
            participants: [],
            projectStartRevision: startRevision
        )
    }

    private func encodeSnapshotPayload(_ value: CoScoreSnapshot) throws -> [String: Any] {
        let data = try JSONEncoder().encode(try XCTUnwrap(value.projectState))
        let projectObj = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        var payload: [String: Any] = [
            "matchId": value.matchId,
            "revision": value.revision,
            "scores": ["red": value.red, "blue": value.blue],
            "started": value.started,
            "guestWriteAllowed": value.guestWriteAllowed,
            "projectState": projectObj,
            "projectStartRevision": value.projectStartRevision ?? 0
        ]
        if let gameType = value.gameType { payload["gameType"] = gameType }
        if let seat = value.guestSeatId { payload["guestSeatId"] = seat }
        if let ack = value.ackOpId { payload["ackOpId"] = ack }
        if let version = value.roomVersion { payload["roomVersion"] = version }
        return payload
    }

    private func stateEnvelope(_ snapshot: CoScoreSnapshot) throws -> WsEnvelope {
        WsEnvelope(
            type: WsMessageType.coScoreState.rawValue,
            payload: try encodeSnapshotPayload(snapshot),
            timestamp: 0
        )
    }

    private func makeBadmintonCheckpoint(additionalLeftPoints: Int = 0) throws -> (CoScoreS1Checkpoint, CoScoreProjectState) {
        let url = try LocalizationTestSupport.requireHostPath(
            URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("Fixtures/android-s1-rally-v1.json")
        )
        let decoded = try JSONDecoder().decode(CoScoreJSON.self, from: Data(contentsOf: url))
        let raw = try XCTUnwrap(decoded.objectValue)
        let project = CoScoreProjectState(
            codec: try XCTUnwrap(raw["codec"]?.stringValue),
            payload: raw["payload"] ?? .object([:])
        )
        var checkpoint = try XCTUnwrap(CoScoreS1WireCodec.decode(project, gameType: .badminton))
        for _ in 0..<additionalLeftPoints {
            checkpoint = try XCTUnwrap(CoScoringS1Bridge.apply(.rally(.pointWon(.left)), to: checkpoint))
        }
        return (checkpoint, CoScoreS1WireCodec.encode(checkpoint))
    }

    private func makeBasketballCheckpoint(leftScore: Int = 0) -> (BasketballProjectCheckpoint, CoScoreProjectState) {
        var state = BasketballMatchEngine.initial(leftName: "Red", rightName: "Blue", gameMode: .fiveVFive)
        state.leftScore = leftScore
        let cp = BasketballProjectCheckpoint(state: state, anchorEpochMs: 1_000, clockStarted: false)
        let project = CoScoreBasketballCodec.encode(
            gameType: "basketball",
            state: state,
            anchorEpochMs: 1_000,
            clockStarted: false
        )
        return (cp, project)
    }

    func testBasketballDelayedAckAfterHigherRevisionDoesNotDoubleCountScore() throws {
        let (journal, _, session) = try makeTestEnvironment()
        let (cp0, proj0) = makeBasketballCheckpoint(leftScore: 0)
        let (_, proj2) = makeBasketballCheckpoint(leftScore: 2)
        let (_, proj3) = makeBasketballCheckpoint(leftScore: 3)

        session.debugBindRoom(
            makeRoom(gameType: "basketball"),
            snapshot: makeSnapshot(revision: 5, project: proj0, gameType: "basketball")
        )
        let bridge = try XCTUnwrap(CoScoringBasketballBridge(
            gameType: "basketball",
            checkpoint: cp0,
            revision: 5,
            session: session
        ))
        defer { bridge.detach() }

        // rev 5（左方 0 分）本机加 2 分 -> expectedRevision = 5。
        bridge.store.send(.addPoints(side: .left, points: 2))
        let sent = try XCTUnwrap(session.debugSentCommits.first)
        let identity = try XCTUnwrap(session.currentPendingIdentity())
        XCTAssertEqual(bridge.pendingCount, 1)

        // 1. 先收到不含本方 ACK 的高版本 rev 7（左方已含我方 +2 与对端 +1 = 3 分）。
        session.debugReceive(try stateEnvelope(
            makeSnapshot(revision: 7, project: proj3, gameType: "basketball")
        ))

        // 2. 边界检验：异常帧 revision == expectedRevision (5) 带着同一 ackOpId 时不得错误结清。
        session.debugReceive(try stateEnvelope(
            makeSnapshot(revision: 5, project: proj0, gameType: "basketball", ack: sent.opId)
        ))
        XCTAssertEqual(bridge.pendingCount, 1)
        XCTAssertNotNil(journal.load(for: identity))

        // 3. 随后延迟送达 rev 6（含本方 ackOpId）：必须结清队头且保持最高版本 rev 7 的 3 分，绝不显示 5 分。
        session.debugReceive(try stateEnvelope(
            makeSnapshot(revision: 6, project: proj2, gameType: "basketball", ack: sent.opId)
        ))
        XCTAssertEqual(bridge.pendingCount, 0)
        XCTAssertNil(journal.load(for: identity))
        XCTAssertEqual(bridge.store.state.leftScore, 3)
    }

    func testBridgeEngineBoundsRetriesToExactLimitAndRecoversOnManualRetry() async throws {
        let (journal, _, session) = try makeTestEnvironment()
        let (cp0, proj0) = makeBasketballCheckpoint(leftScore: 0)
        session.debugBindRoom(
            makeRoom(gameType: "basketball"),
            snapshot: makeSnapshot(revision: 5, project: proj0, gameType: "basketball")
        )

        var latestProjected = cp0
        let engine = CoScoringBridgeEngine<BasketballProjectCheckpoint, BasketballMatchIntent>(
            session: session,
            initialBase: cp0,
            initialRevision: 5,
            maxRetryCount: 4,
            retryIntervalNanoseconds: 25_000_000,
            hooks: .init(
                decode: { CoScoreBasketballCodec.decode($0, gameType: "basketball") },
                encode: {
                    CoScoreBasketballCodec.encode(
                        gameType: "basketball",
                        state: $0.state,
                        anchorEpochMs: $0.anchorEpochMs,
                        clockStarted: $0.clockStarted
                    )
                },
                participants: {
                    CoScoreBasketballDisplay.participants(
                        gameType: "basketball",
                        state: $0.state,
                        updatedAt: 2_000,
                        clockStarted: $0.clockStarted
                    )
                },
                apply: { CoScoringBasketballBridge.apply($0, to: $1, at: 2_000) },
                canWrite: { session.canWrite },
                preview: { "\($0.state.leftScore) : \($0.state.rightScore)" },
                onProjectionChanged: { latestProjected = $0 },
                onWritabilityChanged: { _ in },
                onStateChanged: {}
            )
        )
        engine.start()
        defer { engine.detach() }

        // 让初始订阅微任务跑完，确认无虚假首次重发。
        await Task.yield()

        XCTAssertTrue(engine.enqueue(.addPoints(side: .left, points: 2)))
        let identity = try XCTUnwrap(session.currentPendingIdentity())
        XCTAssertNotNil(journal.load(for: identity))

        // 等待 4 次发送全部完成并经过末次超时窗口。
        try await Task.sleep(nanoseconds: 260_000_000)
        XCTAssertEqual(session.debugSentCommits.count, 4, "单次连接周期内应严格封顶发送 4 次，不可多发第 5 次")
        XCTAssertEqual(engine.debugRetryCount, 4)
        let originalOp = try XCTUnwrap(session.debugSentCommits.first)
        XCTAssertTrue(session.debugSentCommits.allSatisfy { $0.opId == originalOp.opId })
        if case .failed = engine.phase {
            // Expected recoverable timeout failure phase
        } else {
            XCTFail("达到重试上限后应进入可恢复失败态，实际为 \(engine.phase)")
        }

        // 达到上限后再追加第 2 笔：保持在可恢复失败态不偷发；主动调用 retryPending() 才按原 opId/载荷重发队头。
        XCTAssertTrue(engine.enqueue(.addPoints(side: .right, points: 1)))
        XCTAssertEqual(engine.pendingCount, 2)
        XCTAssertEqual(session.debugSentCommits.count, 4, "重试耗尽态下追加新操作不应偷发，应等待重试或重连")
        engine.retryPending()
        XCTAssertEqual(session.debugSentCommits.count, 5, "主动调用 retryPending() 应重新发送冻结队头")
        XCTAssertEqual(session.debugSentCommits.last?.opId, originalOp.opId)
        XCTAssertEqual(session.debugSentCommits.last?.expectedRevision, 5)
        XCTAssertEqual(session.debugSentCommits.last?.projectState, originalOp.projectState)

        // 队头确认后，队尾应立即发出；队尾确认后队列与日志完全清空。
        session.debugReceive(try stateEnvelope(
            makeSnapshot(revision: 6, project: originalOp.projectState, gameType: "basketball", ack: originalOp.opId)
        ))
        XCTAssertEqual(engine.pendingCount, 1)
        let tailCommit = try XCTUnwrap(session.debugSentCommits.last)
        XCTAssertNotEqual(tailCommit.opId, originalOp.opId)

        session.debugReceive(try stateEnvelope(
            makeSnapshot(revision: 7, project: tailCommit.projectState, gameType: "basketball", ack: tailCommit.opId)
        ))
        XCTAssertEqual(engine.pendingCount, 0)
        XCTAssertNil(journal.load(for: identity))
        XCTAssertEqual(latestProjected.state.leftScore, 2)
        XCTAssertEqual(latestProjected.state.rightScore, 1)
    }

    func testS1BridgeIgnoresWrongMatchIDAndStaleConflictRevision() throws {
        let (_, _, session) = try makeTestEnvironment()
        let (cpBase, projBase) = try makeBadmintonCheckpoint(additionalLeftPoints: 0)
        let (cpPlus1, projPlus1) = try makeBadmintonCheckpoint(additionalLeftPoints: 1)

        guard case .rally(let baseRally) = cpBase.payload,
              case .rally(let plus1Rally) = cpPlus1.payload else {
            return XCTFail("Expected rally payload in badminton fixture")
        }
        XCTAssertNotEqual(baseRally.leftPoints, plus1Rally.leftPoints)

        session.debugBindRoom(
            makeRoom(matchId: "m-p0", gameType: "badminton"),
            snapshot: makeSnapshot(matchId: "m-p0", revision: 5, project: projBase, gameType: "badminton")
        )
        let bridge = try XCTUnwrap(CoScoringS1Bridge(
            gameType: .badminton,
            checkpoint: cpBase,
            revision: 5,
            session: session
        ))
        defer { bridge.detach() }

        // 先推进到 revision 6 (cpPlus1: 19 -> 20，未跨局界)
        session.debugReceive(try stateEnvelope(
            makeSnapshot(matchId: "m-p0", revision: 6, project: projPlus1, gameType: "badminton")
        ))
        XCTAssertEqual(bridge.rallyStore?.state.leftPoints, plus1Rally.leftPoints)
        XCTAssertEqual(bridge.rallyStore?.state.leftSets, plus1Rally.leftSets)

        // 1. 收到其他 matchId 的快照：必须忽略，不得被旧分数覆盖。
        session.debugReceive(try stateEnvelope(
            makeSnapshot(matchId: "other-match", revision: 9, project: projBase, gameType: "badminton")
        ))
        XCTAssertEqual(bridge.rallyStore?.state.leftPoints, plus1Rally.leftPoints)
        XCTAssertEqual(bridge.rallyStore?.state.leftSets, plus1Rally.leftSets)

        // 2. 收到更旧 revision 的冲突帧：必须忽略，不得回退到 baseRally。
        let staleConflict = try encodeSnapshotPayload(
            makeSnapshot(matchId: "m-p0", revision: 4, project: projBase, gameType: "badminton")
        )
        session.debugReceive(WsEnvelope(
            type: WsMessageType.coScoreProjectConflict.rawValue,
            payload: ["snapshot": staleConflict],
            timestamp: 0
        ))
        XCTAssertEqual(bridge.rallyStore?.state.leftPoints, plus1Rally.leftPoints)
        XCTAssertEqual(bridge.rallyStore?.state.leftSets, plus1Rally.leftSets)
    }

    func testS1BridgeDropsPendingQueueAndRetainsReviewOnProjectGenerationChange() throws {
        let (journal, _, session) = try makeTestEnvironment()
        let (cp0, proj0) = try makeBadmintonCheckpoint(additionalLeftPoints: 0)
        session.debugBindRoom(
            makeRoom(gameType: "badminton"),
            snapshot: makeSnapshot(revision: 5, project: proj0, gameType: "badminton", startRevision: 1)
        )
        let bridge = try XCTUnwrap(CoScoringS1Bridge(
            gameType: .badminton,
            checkpoint: cp0,
            revision: 5,
            session: session
        ))
        defer { bridge.detach() }

        bridge.rallyStore?.send(.pointWon(.left))
        XCTAssertEqual(bridge.pendingCount, 1)
        let identity = try XCTUnwrap(session.currentPendingIdentity())
        XCTAssertNotNil(journal.load(for: identity))

        // 切到新项目代次（projectStartRevision = 2）：旧队列与日志均需清空，且保留待核对预览。
        session.debugReceive(try stateEnvelope(
            makeSnapshot(revision: 6, project: proj0, gameType: "badminton", startRevision: 2)
        ))
        XCTAssertEqual(bridge.pendingCount, 0)
        XCTAssertNotNil(bridge.pendingReview)
        XCTAssertNil(journal.load(for: identity))
    }

    func testBasketballBridgeHandlesProjectStateMismatchRejection() throws {
        let (journal, _, session) = try makeTestEnvironment()
        let (cp0, proj0) = makeBasketballCheckpoint(leftScore: 0)
        session.debugBindRoom(
            makeRoom(gameType: "basketball"),
            snapshot: makeSnapshot(revision: 5, project: proj0, gameType: "basketball")
        )
        let bridge = try XCTUnwrap(CoScoringBasketballBridge(
            gameType: "basketball",
            checkpoint: cp0,
            revision: 5,
            session: session
        ))
        defer { bridge.detach() }

        bridge.store.send(.addPoints(side: .left, points: 2))
        XCTAssertEqual(bridge.pendingCount, 1)
        let identity = try XCTUnwrap(session.currentPendingIdentity())
        XCTAssertNotNil(journal.load(for: identity))

        // 统一修复：Basketball 桥现在与 S1 / Native 一致处理 PROJECT_STATE_MISMATCH。
        session.debugReceive(WsEnvelope(
            type: WsMessageType.coScoreRejected.rawValue,
            payload: ["code": "PROJECT_STATE_MISMATCH"],
            timestamp: 0
        ))
        XCTAssertEqual(bridge.pendingCount, 0)
        XCTAssertNotNil(bridge.pendingReview)
        XCTAssertNil(journal.load(for: identity))
        if case .failed = bridge.phase {
            // Expected resync failure state
        } else {
            XCTFail("Expected failed phase on PROJECT_STATE_MISMATCH, got \(bridge.phase)")
        }
    }

    func testRestoredCommitSendsExactlyFourTimesAndRecoversThroughDrain() async throws {
        let (journal, defaults, firstSession) = try makeTestEnvironment()
        let (cp0, proj0) = makeBasketballCheckpoint(leftScore: 0)
        firstSession.debugBindRoom(
            makeRoom(gameType: "basketball"),
            snapshot: makeSnapshot(revision: 5, project: proj0, gameType: "basketball")
        )
        let firstBridge = try XCTUnwrap(CoScoringBasketballBridge(
            gameType: "basketball",
            checkpoint: cp0,
            revision: 5,
            session: firstSession
        ))
        firstBridge.store.send(.addPoints(side: .left, points: 2))
        let persisted = try XCTUnwrap(firstSession.debugSentCommits.first)
        firstBridge.detach()

        // 模拟杀进程重启后从日志恢复：初始 $connectionState 订阅不得触发第 5 次虚假发送。
        let secondSession = CoScoringSession(
            defaults: defaults,
            currentAccount: { "acct-p0" },
            requestTicket: { _, _ in throw CancellationError() },
            pendingJournal: journal
        )
        secondSession.debugBindRoom(
            makeRoom(gameType: "basketball"),
            snapshot: makeSnapshot(revision: 5, project: proj0, gameType: "basketball")
        )
        let engine = CoScoringBridgeEngine<BasketballProjectCheckpoint, BasketballMatchIntent>(
            session: secondSession,
            initialBase: cp0,
            initialRevision: 5,
            maxRetryCount: 4,
            retryIntervalNanoseconds: 60_000_000,
            hooks: .init(
                decode: { CoScoreBasketballCodec.decode($0, gameType: "basketball") },
                encode: {
                    CoScoreBasketballCodec.encode(
                        gameType: "basketball",
                        state: $0.state,
                        anchorEpochMs: $0.anchorEpochMs,
                        clockStarted: $0.clockStarted
                    )
                },
                participants: {
                    CoScoreBasketballDisplay.participants(
                        gameType: "basketball",
                        state: $0.state,
                        updatedAt: 2_000,
                        clockStarted: $0.clockStarted
                    )
                },
                apply: { CoScoringBasketballBridge.apply($0, to: $1, at: 2_000) },
                canWrite: { secondSession.canWrite },
                preview: { "\($0.state.leftScore) : \($0.state.rightScore)" },
                onProjectionChanged: { _ in },
                onWritabilityChanged: { _ in },
                onStateChanged: {}
            )
        )
        engine.start()
        defer { engine.detach() }

        try await Task.sleep(nanoseconds: 420_000_000)
        XCTAssertEqual(secondSession.debugSentCommits.count, 4, "恢复落盘提交在单次连接周期内必须严格只发 4 次")
        XCTAssertEqual(engine.debugRetryCount, 4)
        XCTAssertTrue(secondSession.debugSentCommits.allSatisfy { $0.opId == persisted.opId })

        // 触发 awaitPendingDrain 时应自动重发冻结提交，并在收到 ACK 后成功结清。
        let ackTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 15_000_000)
            if let env = try? self.stateEnvelope(
                self.makeSnapshot(revision: 6, project: persisted.projectState, gameType: "basketball", ack: persisted.opId)
            ) {
                secondSession.debugReceive(env)
            }
        }
        let drained = await engine.awaitPendingDrain(timeout: 1.0)
        await ackTask.value
        XCTAssertTrue(drained, "重试耗尽后经 drain 重新发起并收到 ACK 应能正常结清，不可阻塞结束房间")
        XCTAssertEqual(secondSession.debugSentCommits.count, 5)
        XCTAssertEqual(engine.pendingCount, 0)
    }

    func testFinalWindowPeerUpdateLiveBranchTimesOutAndDrainsWithoutDeadlock() async throws {
        let (_, _, session) = try makeTestEnvironment()
        let (cp0, proj0) = makeBasketballCheckpoint(leftScore: 0)
        session.debugBindRoom(
            makeRoom(gameType: "basketball"),
            snapshot: makeSnapshot(revision: 5, project: proj0, gameType: "basketball")
        )
        let engine = CoScoringBridgeEngine<BasketballProjectCheckpoint, BasketballMatchIntent>(
            session: session,
            initialBase: cp0,
            initialRevision: 5,
            maxRetryCount: 4,
            retryIntervalNanoseconds: 25_000_000,
            hooks: .init(
                decode: { CoScoreBasketballCodec.decode($0, gameType: "basketball") },
                encode: {
                    CoScoreBasketballCodec.encode(
                        gameType: "basketball",
                        state: $0.state,
                        anchorEpochMs: $0.anchorEpochMs,
                        clockStarted: $0.clockStarted
                    )
                },
                participants: {
                    CoScoreBasketballDisplay.participants(
                        gameType: "basketball",
                        state: $0.state,
                        updatedAt: 2_000,
                        clockStarted: $0.clockStarted
                    )
                },
                apply: { CoScoringBasketballBridge.apply($0, to: $1, at: 2_000) },
                canWrite: { session.canWrite },
                preview: { "\($0.state.leftScore) : \($0.state.rightScore)" },
                onProjectionChanged: { _ in },
                onWritabilityChanged: { _ in },
                onStateChanged: {}
            )
        )
        engine.start()
        defer { engine.detach() }

        XCTAssertTrue(engine.enqueue(.addPoints(side: .left, points: 2)))
        let sent = try XCTUnwrap(session.debugSentCommits.first)
        // rev 6..8 触发第 2/3/4 次发送，rev 9 在第 4 次末次超时窗口内到达，不得 cancelRetry 导致永久 syncing。
        for rev in 6...9 {
            let (_, newer) = makeBasketballCheckpoint(leftScore: rev)
            session.debugReceive(try stateEnvelope(makeSnapshot(revision: rev, project: newer, gameType: "basketball")))
        }
        XCTAssertEqual(session.debugSentCommits.count, 4)

        try await Task.sleep(nanoseconds: 140_000_000)
        if case .failed = engine.phase {} else {
            XCTFail("第 4 次末次窗口超时后应进入可恢复失败态，实际为 \(engine.phase)")
        }

        // 耗尽后再收到不含 ACK 的更高版本快照：不得误报 .synced，也不得超额发送。
        let (_, rev10Proj) = makeBasketballCheckpoint(leftScore: 10)
        session.debugReceive(try stateEnvelope(makeSnapshot(revision: 10, project: rev10Proj, gameType: "basketball")))
        XCTAssertEqual(session.debugSentCommits.count, 4)
        if case .failed = engine.phase {} else {
            XCTFail("重试耗尽后收到无 ACK 新快照不得误报 synced，实际为 \(engine.phase)")
        }

        // drain 应按原 opId 与原载荷重发，并在收到 ACK 后结清。
        let beforeDrain = session.debugSentCommits.count
        let receipt = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 10_000_000)
            if session.debugSentCommits.count > beforeDrain {
                let (_, ackProj) = makeBasketballCheckpoint(leftScore: 12)
                if let env = try? self.stateEnvelope(
                    self.makeSnapshot(revision: 11, project: ackProj, gameType: "basketball", ack: sent.opId)
                ) {
                    session.debugReceive(env)
                }
            }
        }
        let drained = await engine.awaitPendingDrain(timeout: 0.4)
        await receipt.value
        XCTAssertTrue(drained)
        XCTAssertGreaterThan(session.debugSentCommits.count, beforeDrain)
        XCTAssertEqual(session.debugSentCommits.last?.opId, sent.opId)
        XCTAssertEqual(session.debugSentCommits.last?.projectState, sent.projectState)
        XCTAssertEqual(engine.pendingCount, 0)
    }

    func testFinalWindowPeerUpdateRestoredBranchTimesOutAndDrainsWithoutDeadlock() async throws {
        let (journal, defaults, firstSession) = try makeTestEnvironment()
        let (cp0, proj0) = makeBasketballCheckpoint(leftScore: 0)
        firstSession.debugBindRoom(
            makeRoom(gameType: "basketball"),
            snapshot: makeSnapshot(revision: 5, project: proj0, gameType: "basketball")
        )
        let firstBridge = try XCTUnwrap(CoScoringBasketballBridge(
            gameType: "basketball",
            checkpoint: cp0,
            revision: 5,
            session: firstSession
        ))
        firstBridge.store.send(.addPoints(side: .left, points: 2))
        let persisted = try XCTUnwrap(firstSession.debugSentCommits.first)
        firstBridge.detach()

        let session = CoScoringSession(
            defaults: defaults,
            currentAccount: { "acct-p0" },
            requestTicket: { _, _ in throw CancellationError() },
            pendingJournal: journal
        )
        session.debugBindRoom(
            makeRoom(gameType: "basketball"),
            snapshot: makeSnapshot(revision: 5, project: proj0, gameType: "basketball")
        )
        let engine = CoScoringBridgeEngine<BasketballProjectCheckpoint, BasketballMatchIntent>(
            session: session,
            initialBase: cp0,
            initialRevision: 5,
            maxRetryCount: 4,
            retryIntervalNanoseconds: 25_000_000,
            hooks: .init(
                decode: { CoScoreBasketballCodec.decode($0, gameType: "basketball") },
                encode: {
                    CoScoreBasketballCodec.encode(
                        gameType: "basketball",
                        state: $0.state,
                        anchorEpochMs: $0.anchorEpochMs,
                        clockStarted: $0.clockStarted
                    )
                },
                participants: {
                    CoScoreBasketballDisplay.participants(
                        gameType: "basketball",
                        state: $0.state,
                        updatedAt: 2_000,
                        clockStarted: $0.clockStarted
                    )
                },
                apply: { CoScoringBasketballBridge.apply($0, to: $1, at: 2_000) },
                canWrite: { session.canWrite },
                preview: { "\($0.state.leftScore) : \($0.state.rightScore)" },
                onProjectionChanged: { _ in },
                onWritabilityChanged: { _ in },
                onStateChanged: {}
            )
        )
        engine.start()
        defer { engine.detach() }

        for rev in 6...9 {
            let (_, newer) = makeBasketballCheckpoint(leftScore: rev)
            session.debugReceive(try stateEnvelope(makeSnapshot(revision: rev, project: newer, gameType: "basketball")))
        }
        XCTAssertEqual(session.debugSentCommits.count, 4)

        try await Task.sleep(nanoseconds: 140_000_000)
        if case .failed = engine.phase {} else {
            XCTFail("restored 分支第 4 次末次窗口超时后应进入可恢复失败态，实际为 \(engine.phase)")
        }

        // 耗尽后收到不含 ACK 的更高版本快照：保持失败态、不超发。
        let (_, rev10Proj) = makeBasketballCheckpoint(leftScore: 10)
        session.debugReceive(try stateEnvelope(makeSnapshot(revision: 10, project: rev10Proj, gameType: "basketball")))
        XCTAssertEqual(session.debugSentCommits.count, 4)
        if case .failed = engine.phase {} else {
            XCTFail("restored 分支耗尽后收到新快照不得误报 synced，实际为 \(engine.phase)")
        }

        let beforeDrain = session.debugSentCommits.count
        let receipt = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 10_000_000)
            if session.debugSentCommits.count > beforeDrain {
                let (_, ackProj) = makeBasketballCheckpoint(leftScore: 12)
                if let env = try? self.stateEnvelope(
                    self.makeSnapshot(revision: 11, project: ackProj, gameType: "basketball", ack: persisted.opId)
                ) {
                    session.debugReceive(env)
                }
            }
        }
        let drained = await engine.awaitPendingDrain(timeout: 0.4)
        await receipt.value
        XCTAssertTrue(drained)
        XCTAssertGreaterThan(session.debugSentCommits.count, beforeDrain)
        XCTAssertEqual(session.debugSentCommits.last?.opId, persisted.opId)
        XCTAssertEqual(session.debugSentCommits.last?.expectedRevision, persisted.expectedRevision)
        XCTAssertEqual(session.debugSentCommits.last?.projectState, persisted.projectState)
        XCTAssertEqual(engine.pendingCount, 0)
    }

    func testProjectSwitchHandsOffPendingReviewToReplacementBoardAndIsolatesRoomAndAccount() throws {
        let (journal, defaults, _) = try makeTestEnvironment()
        var currentAccount: String? = "acct-p0"
        let session = CoScoringSession(
            defaults: defaults,
            currentAccount: { currentAccount },
            requestTicket: { _, _ in throw CancellationError() },
            pendingJournal: journal
        )
        let rally = RallyMatchEngine.initial(leftName: "Home", rightName: "Away", rules: .badminton())
        let cp = CoScoreS1Checkpoint(gameType: .badminton, kind: .rally, payload: .rally(state: rally))
        let proj = CoScoreS1WireCodec.encode(cp)

        session.debugBindRoom(
            makeRoom(matchId: "m-p0", gameType: "badminton"),
            snapshot: makeSnapshot(matchId: "m-p0", revision: 5, project: proj, gameType: "badminton", startRevision: 1)
        )
        let old = try XCTUnwrap(CoScoringS1Bridge(gameType: .badminton, checkpoint: cp, revision: 5, session: session))
        old.rallyStore?.send(.pointWon(.left))
        let sendsBeforeSwitch = session.debugSentCommits.count
        XCTAssertEqual(sendsBeforeSwitch, 1)

        // 同房间切换项目（startRevision 1 -> 2）：旧桥失活，待核对预览必须交接到实际替换的新板。
        session.debugReceive(try stateEnvelope(
            makeSnapshot(matchId: "m-p0", revision: 6, project: proj, gameType: "badminton", startRevision: 2)
        ))
        old.detach()

        let replacement = try XCTUnwrap(CoScoringS1Bridge(gameType: .badminton, checkpoint: cp, revision: 6, session: session))
        let replacementBoard = CoScoringActiveBoard(.s1(replacement))
        XCTAssertEqual(replacement.pendingCount, 0)
        XCTAssertEqual(replacement.pendingReview, "1 : 0")
        XCTAssertTrue(replacementBoard.hasPendingReview)
        XCTAssertEqual(session.debugSentCommits.count, sendsBeforeSwitch, "替换新板绝不得重发旧项目操作")

        // 用户点击「已核对」后必须彻底清掉，再次重开新板不再残留。
        replacementBoard.acknowledgeReview()
        XCTAssertFalse(replacementBoard.hasPendingReview)
        XCTAssertNil(replacement.pendingReview)
        replacement.detach()

        let afterAck = try XCTUnwrap(CoScoringS1Bridge(gameType: .badminton, checkpoint: cp, revision: 6, session: session))
        defer { afterAck.detach() }
        XCTAssertFalse(CoScoringActiveBoard(.s1(afterAck)).hasPendingReview)

        // 跨房间隔离：新产生一次换项目待核对后切换到另一房间，不得跨房间残留。
        afterAck.rallyStore?.send(.pointWon(.left))
        session.debugReceive(try stateEnvelope(
            makeSnapshot(matchId: "m-p0", revision: 7, project: proj, gameType: "badminton", startRevision: 3)
        ))
        XCTAssertEqual(session.currentCarriedPendingReview(for: "m-p0"), "1 : 0")
        session.debugBindRoom(
            makeRoom(matchId: "m-other", gameType: "badminton"),
            snapshot: makeSnapshot(matchId: "m-other", revision: 1, project: proj, gameType: "badminton", startRevision: 1)
        )
        XCTAssertNil(session.currentCarriedPendingReview(for: "m-other"))
        let otherRoomBridge = try XCTUnwrap(CoScoringS1Bridge(gameType: .badminton, checkpoint: cp, revision: 1, session: session))
        defer { otherRoomBridge.detach() }
        XCTAssertFalse(CoScoringActiveBoard(.s1(otherRoomBridge)).hasPendingReview)

        // 跨账号隔离：切号后不得残留旧账号的待核对提示。
        otherRoomBridge.rallyStore?.send(.pointWon(.left))
        session.debugReceive(try stateEnvelope(
            makeSnapshot(matchId: "m-other", revision: 2, project: proj, gameType: "badminton", startRevision: 2)
        ))
        XCTAssertEqual(session.currentCarriedPendingReview(for: "m-other"), "1 : 0")
        currentAccount = "acct-other"
        session.accountDidChange()
        XCTAssertNil(session.currentCarriedPendingReview(for: "m-other"))
    }

    func testForceSyncCloudDisplayReturnsFalseWhenSharingNotActiveWithRegisteredHost() async {
        let coordinator = LocalScoreboardSyncCoordinator.shared
        // 未注册计分板时返回 true（保持首页等无计分板场景既有语义）。
        let withoutHost = await coordinator.forceSyncCloudDisplay()
        XCTAssertTrue(withoutHost)

        var buildCount = 0
        coordinator.registerHost(
            snapshot: {
                buildCount += 1
                return LocalScoreboardDisplayState(
                    gameID: ScoreCore.GameType.badminton.rawValue,
                    title: "",
                    leftName: "A",
                    rightName: "B",
                    leftScore: "3",
                    rightScore: "2",
                    themeID: "default",
                    fontID: "default",
                    finished: false,
                    revision: 0
                )
            },
            handleIntent: { _ in }
        )
        defer { coordinator.unregisterHost() }

        // 云分享未激活时不得误报强制同步成功，也不得额外构建快照。
        let notSharing = await coordinator.forceSyncCloudDisplay()
        XCTAssertFalse(notSharing)
        XCTAssertEqual(buildCount, 0)
    }
}
