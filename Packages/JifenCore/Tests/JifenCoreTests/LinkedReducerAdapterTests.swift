import Foundation
import LinkCore
import LinkSync
import RecordCore
import ScoreCore
import Testing

struct LinkedReducerAdapterTests {
    private let handle = LinkedMatchHandle(sessionId: UUID(), matchId: UUID())

    @Test func allEightNativeReducersProjectDeterministicActionsAndShareFinish() throws {
        let startTime = Date(timeIntervalSince1970: 1)
        let cases: [(GameType, LinkedReducerSnapshot, LinkedScoreboardIntent)] = [
            (.pingpong, .rally(RallyMatchEngine.initial(leftName: "L", rightName: "R", rules: .pingPong())), .rally(.pointWon(.left))),
            (.tennis, .tennis(TennisMatchState(leftName: "L", rightName: "R")), .tennis(.pointWon(.left))),
            (.archeryDual, .archery(ArcheryMatchState(leftName: "L", rightName: "R")), .archery(.recordArrow(side: .left, value: 8))),
            (.eightBall, .eightBall(.initial()), .eightBall(.addRack(.left))),
            (.nineBall, .nineBall(.initial()), .nineBall(.deltaTotal(player: 0, delta: 1))),
            (.snooker, .snooker(.initial()), .snooker(.potBall(points: 1))),
            (.football, .football(FootballMatchReducer.initial(leftName: "L", rightName: "R", at: 1_000)), .football(.goal(side: .left))),
            (.basketballTraining, .shotTraining(.init(mode: .free, startTime: startTime)), .shotTraining(.recordShot(points: 2, made: true))),
        ]

        let adapter = LinkedReducerAdapter()
        for (gameType, native, intent) in cases {
            let seed = try #require(LinkedReducerState(gameType: gameType, state: native))
            let scoring = operation(intent, sequence: 1)
            let (next, actions) = try accepted(adapter.transition(seed, scoring, 63_000))
            let (replayed, replayedActions) = try accepted(adapter.transition(seed, scoring, 63_000))
            #expect(next == replayed, "Non-deterministic state for \(gameType)")
            #expect(actions == replayedActions && !actions.isEmpty, "Non-deterministic or missing actions for \(gameType)")
            #expect(actions.map(\.epochMilliseconds) == Array(repeating: 63_000, count: actions.count))
            if gameType == .football {
                #expect(actions.first?.operationCode == "goal")
                #expect(actions.first?.footballPeriod == 1)
                #expect(actions.first?.footballElapsedSeconds == 62)
            }
            let finishing = operation(.finish, sequence: 2)
            let (finished, finalActions) = try accepted(adapter.transition(next, finishing, 64_000))
            #expect(adapter.isFinished(finished))
            #expect(finalActions.contains { $0.type == .matchFinished })

            let restartTime: Int64 = 65_000
            #expect(adapter.nextMatchSnapshot(from: seed, at: restartTime) == nil)
            let reset = try #require(adapter.nextMatchSnapshot(from: finished, at: restartTime))
            #expect(adapter.nextMatchSnapshot(from: finished, at: restartTime) == reset)
            let fresh = try #require(adapter.state(gameType: gameType, from: reset))
            #expect(!adapter.isFinished(fresh) && fresh.latestUndoableOperationId == nil)
            switch fresh.current {
            case .football(let football):
                #expect(football.timer.savedWallClockMilliseconds == restartTime)
                #expect(football.timer.elapsedSeconds == 0 && football.timer.isRunning)
                #expect(football.leftScore == 0 && football.rightScore == 0)
            case .shotTraining(let training):
                #expect(training.startTime == Date(timeIntervalSince1970: 65))
                #expect(training.mode == .free && training.shots.isEmpty)
                #expect(training.earlierCounts == .init())
            default:
                #expect(fresh.current == seed.current)
            }
        }
    }

    @Test func rematchRetainsConfiguredHandicapAndFiveAsideKickoffPolicy() throws {
        let adapter = LinkedReducerAdapter()
        let footballStart = FootballMatchReducer.initial(
            leftName: "Home", rightName: "Away", isFiveAside: true, halfLengthSeconds: 420, at: 1_000
        )
        let football = try #require(LinkedReducerState(gameType: .football5v5, state: .football(footballStart)))
        let kickoff = operation(.football(.kickOff), sequence: 1)
        let (running, _) = try accepted(adapter.transition(football, kickoff, 1_100))
        let finish = operation(.finish, sequence: 2)
        let (stopped, _) = try accepted(adapter.transition(running, finish, 1_200))
        let reset = try #require(adapter.nextMatchSnapshot(from: stopped, at: 2_000))
        let restarted = try #require(adapter.state(gameType: .football5v5, from: reset))
        let expected = FootballMatchReducer.initial(
            leftName: "Home", rightName: "Away", isFiveAside: true, halfLengthSeconds: 420, at: 2_000
        )
        #expect(restarted.current == .football(expected))

        let eightBallStart = EightBallState.initial(targetPoints: 7, handicapRacks: 2, handicapBeneficiary: .right)
        let eightBall = try #require(LinkedReducerState(gameType: .eightBall, state: .eightBall(eightBallStart)))
        let rack = operation(.eightBall(.addRack(.left)), sequence: 1)
        let (scored, _) = try accepted(adapter.transition(eightBall, rack, 1_100))
        let (finished, _) = try accepted(adapter.transition(scored, finish, 1_200))
        #expect(adapter.nextMatchSnapshot(from: finished, at: 2_000) == .eightBall(eightBallStart))
    }

    @Test func restoredUndoUsesExactTargetAndPreservesCompetingScores() throws {
        let adapter = LinkedReducerAdapter()
        let initial = RallyMatchEngine.initial(leftName: "L", rightName: "R", rules: .pingPong())
        let seed = try #require(LinkedReducerState(gameType: .pingpong, state: .rally(initial)))
        let first = operation(.rally(.pointWon(.left)), sequence: 1)
        let second = operation(.rally(.pointWon(.right)), sequence: 2)
        let (left, firstActions) = try accepted(adapter.transition(seed, first, 1_100))
        let (both, secondActions) = try accepted(adapter.transition(left, second, 1_200))
        #expect(firstActions.first?.id != secondActions.first?.id)

        let restored = try JSONDecoder().decode(LinkedReducerState.self, from: JSONEncoder().encode(both))
        #expect(restored.latestUndoableOperationId == second.opId)
        let competingUndo = operation(.undo(targetOpId: first.opId), sequence: 3)
        if case .rejected(.undoTargetUnavailable) = adapter.transition(restored, competingUndo, 1_300) {
            // The later, named edit still exists.
        } else {
            Issue.record("A stale undo removed the competing edit")
        }
        let exactUndo = operation(.undo(targetOpId: second.opId), sequence: 4)
        let (undone, actions) = try accepted(adapter.transition(restored, exactUndo, 1_400))
        #expect(undone == left)
        #expect(actions.first?.type == .undo)
        #expect(actions.first?.operationPayload == second.opId.uuidString)
        #expect(actions.first?.scores == [1, 0])
    }

    @Test func footballScoreUndoKeepsLaterClockEditsAndStopsAtAnotherGoal() throws {
        let adapter = LinkedReducerAdapter()
        let initial = FootballMatchReducer.initial(leftName: "L", rightName: "R", at: 1_000)
        let seed = try #require(LinkedReducerState(gameType: .football, state: .football(initial)))
        let goal = operation(.football(.goal(side: .left)), sequence: 1)
        let pause = operation(.football(.pauseClock), sequence: 2)
        let start = operation(.football(.startClock), sequence: 3)
        let (scored, _) = try accepted(adapter.transition(seed, goal, 1_600))
        let (paused, _) = try accepted(adapter.transition(scored, pause, 2_200))
        let (resumed, _) = try accepted(adapter.transition(paused, start, 3_000))
        #expect(resumed.latestFootballScoreUndoTargetId == goal.opId)
        #expect(resumed.latestUndoableOperationId == start.opId)
        #expect(resumed.latestWatchUndoTargetId == goal.opId)

        let undo = operation(.undo(targetOpId: goal.opId), sequence: 4)
        let (restored, actions) = try accepted(adapter.transition(resumed, undo, 3_100))
        let (expectedPaused, _) = try accepted(adapter.transition(seed, pause, 2_200))
        let (expectedRestored, _) = try accepted(adapter.transition(expectedPaused, start, 3_000))
        #expect(restored == expectedRestored)
        #expect(try LinkStateHash.snapshot(adapter.snapshot(restored)) == LinkStateHash.snapshot(adapter.snapshot(expectedRestored)))
        #expect(restored.latestFootballScoreUndoTargetId == nil)
        #expect(restored.latestWatchUndoTargetId == nil)
        #expect(actions.first?.type == .undo && actions.first?.scores == [0, 0])
        #expect(actions.first?.operationPayload == goal.opId.uuidString)

        let competingGoal = operation(.football(.goal(side: .right)), sequence: 4)
        let (competing, _) = try accepted(adapter.transition(resumed, competingGoal, 3_100))
        #expect(competing.latestFootballScoreUndoTargetId == competingGoal.opId)
        guard case .rejected(.undoTargetUnavailable) = adapter.transition(competing, undo, 3_200) else {
            Issue.record("Undo crossed a newer goal")
            return
        }
    }

    @Test func trainingUndoTargetsMatchingShotAndLeavesLaterShotsAtTheirOriginalTime() throws {
        let adapter = LinkedReducerAdapter()
        let training = ShotTrainingState(mode: .free, startTime: Date(timeIntervalSince1970: 1))
        let seed = try #require(LinkedReducerState(gameType: .basketballTraining, state: .shotTraining(training)))
        let missedTwo = operation(.shotTraining(.recordShot(points: 2, made: false)), sequence: 1)
        let madeTwo = operation(.shotTraining(.recordShot(points: 2, made: true)), sequence: 2)
        let madeThree = operation(.shotTraining(.recordShot(points: 3, made: true)), sequence: 3)
        let (one, _) = try accepted(adapter.transition(seed, missedTwo, 1_100))
        let (two, _) = try accepted(adapter.transition(one, madeTwo, 1_200))
        let (three, _) = try accepted(adapter.transition(two, madeThree, 1_300))
        #expect(three.latestShotTrainingUndoTargetId() == madeThree.opId)
        #expect(three.latestShotTrainingUndoTargetId(points: 2) == madeTwo.opId)
        #expect(three.latestShotTrainingUndoTargetId(made: true, points: 2) == madeTwo.opId)
        #expect(three.latestShotTrainingUndoTargetId(made: false) == missedTwo.opId)
        #expect(three.latestShotTrainingUndoTargetId(made: false, points: 3) == nil)

        let undo = operation(.undo(targetOpId: madeTwo.opId), sequence: 4)
        let (restored, actions) = try accepted(adapter.transition(three, undo, 1_400))
        let (expected, _) = try accepted(adapter.transition(one, madeThree, 1_300))
        #expect(restored == expected)
        #expect(actions.first?.type == .undo && actions.first?.scores == [1, 1])
        #expect(actions.first?.operationPayload == madeTwo.opId.uuidString)
        #expect(restored.latestShotTrainingUndoTargetId(points: 2) == missedTwo.opId)

        let finish = operation(.finish, sequence: 5)
        let (finished, _) = try accepted(adapter.transition(restored, finish, 1_500))
        #expect(finished.latestShotTrainingUndoTargetId() == nil)
        guard case .rejected(.matchFinished) = adapter.transition(finished, undo, 1_600) else {
            Issue.record("Undo crossed confirmed training finish")
            return
        }
    }

    @Test func ordinaryScoreOperationAndCommitFitCorePayloadBudgets() throws {
        let time: Int64 = 1_795_000_000_000
        let side = MatchSide.left
        let adapter = LinkedReducerAdapter()
        let rally = RallyMatchEngine.initial(leftName: "L", rightName: "R", rules: .pingPong())
        let seed = try #require(LinkedReducerState(gameType: .pingpong, state: .rally(rally)))
        var phone = PhoneHostSequencer(
            checkpoint: PhoneHostCheckpoint(handle: handle, state: seed, initialEpochMilliseconds: time),
            snapshot: adapter.snapshot, isFinished: adapter.isFinished, transition: adapter.transition
        )
        let op = LinkOperation(
            opId: UUID(), handle: handle, origin: .watch, clientSeq: 1, baseRevision: 0,
            createdAtEpochMilliseconds: time, intent: .rally(.pointWon(side))
        )
        let commit = try phone.process(
            op, from: .watch, phoneClockReferenceEpochMilliseconds: time, lookup: { _ in nil }, persist: { _, _ in }
        )
        #expect(commit.authoritativeSnapshot == nil)
        #expect(commit.deltaActions.count == 1)
        let opData = try JSONEncoder().encode(op)
        let commitData = try JSONEncoder().encode(commit)
        #expect(opData.count < 300)
        #expect(commitData.count < 500)
        #expect(try JSONDecoder().decode(LinkOperation.self, from: opData) == op)
        #expect(try JSONDecoder().decode(LinkOperationCommitPayload.self, from: commitData) == commit)
    }

    @Test func intentAndReducerFamilyMustMatch() throws {
        let adapter = LinkedReducerAdapter()
        let initial = RallyMatchEngine.initial(leftName: "L", rightName: "R", rules: .pingPong())
        #expect(LinkedReducerState(gameType: .tennis, state: .rally(initial)) == nil)
        let state = try #require(LinkedReducerState(gameType: .pingpong, state: .rally(initial)))
        let unrelated = operation(.football(.goal(side: .left)), sequence: 1)
        guard case .rejected(.intentFamilyMismatch) = adapter.transition(state, unrelated, 1_000) else {
            Issue.record("A football intent was accepted by the rally reducer")
            return
        }
    }

    /// P0 回归（判罚随机 id）：乒乓球/羽毛球判罚动作 id 参与权威 LinkStateHash，
    /// 两端必须对同一判罚意图派生出一致的 id；旧持久化中的随机 UUID 仍按原值解码。
    @Test func rallyPenaltyActionsDeriveIdenticalIdsOnBothEndsAndKeepLegacyUUIDs() throws {
        let adapter = LinkedReducerAdapter()
        func penaltyIds(_ state: LinkedReducerState) -> [UUID] {
            if case .rally(let rally) = adapter.snapshot(state) {
                return (rally.pingPongAdministrativeActions ?? []).map(\.id)
            }
            return []
        }

        let seed = try #require(
            LinkedReducerState(
                gameType: .pingpong,
                state: .rally(RallyMatchEngine.initial(leftName: "L", rightName: "R", rules: .pingPong()))
            )
        )
        let yellow = operation(.rally(.pingPongAdministrativeAction(type: .yellowCard, side: .left)), sequence: 1)
        let (phone, phoneActions) = try accepted(adapter.transition(seed, yellow, 63_000))
        let (watch, watchActions) = try accepted(adapter.transition(seed, yellow, 63_000))
        // 同一判罚意图在两端独立 reduce：状态、动作投影与权威 hash 全部一致。
        #expect(phone == watch)
        #expect(phoneActions == watchActions)
        let phoneHash = try LinkStateHash.snapshot(adapter.snapshot(phone))
        let watchHash = try LinkStateHash.snapshot(adapter.snapshot(watch))
        #expect(phoneHash == watchHash)

        // 演算确定性：时间戳不同则派生 id 不同（同一输入必得同一 id 的反面校验）。
        let (shifted, _) = try accepted(adapter.transition(seed, yellow, 63_500))
        #expect(penaltyIds(shifted) != penaltyIds(phone))

        let red = operation(.rally(.pingPongAdministrativeAction(type: .redCard, side: .left)), sequence: 2)
        let (afterRed, _) = try accepted(adapter.transition(phone, red, 64_000))
        let undoRed = operation(.undo(targetOpId: red.opId), sequence: 3)
        let (afterUndo, _) = try accepted(adapter.transition(afterRed, undoRed, 65_000))
        // 撤销重放确定性：从种子重放黄牌后，判罚 id 与首次演算完全一致。
        #expect(afterUndo == phone)

        // 旧持久化兼容：快照里的随机 UUID 判罚照常编解码，且两端基于该旧快照
        // 继续追加判罚仍派生出一致的 id。
        guard case .rally(var legacyRally) = adapter.snapshot(phone) else { throw TestError.rejected }
        var legacyActions = legacyRally.pingPongAdministrativeActions ?? []
        #expect(legacyActions.count == 1)
        let legacyId = UUID(uuidString: "7F3B9C2A-1111-4222-8333-444455556666")!
        legacyActions[0] = PingPongAdministrativeAction(
            id: legacyId, type: legacyActions[0].type, side: legacyActions[0].side,
            epochMilliseconds: legacyActions[0].epochMilliseconds
        )
        legacyRally.pingPongAdministrativeActions = legacyActions
        let wire = LinkedScoreboardSnapshot.rally(legacyRally)
        let roundTripped = try JSONDecoder().decode(
            LinkedScoreboardSnapshot.self, from: JSONEncoder().encode(wire)
        )
        guard case .rally(let decodedRally) = roundTripped else { throw TestError.rejected }
        #expect(decodedRally.pingPongAdministrativeActions?.first?.id == legacyId)
        let legacyState = try #require(LinkedReducerState(gameType: .pingpong, state: .rally(decodedRally)))
        let legacyA = try accepted(adapter.transition(legacyState, red, 64_000)).0
        let legacyB = try accepted(adapter.transition(legacyState, red, 64_000)).0
        #expect(legacyA == legacyB)
        let legacyHashA = try LinkStateHash.snapshot(adapter.snapshot(legacyA))
        let legacyHashB = try LinkStateHash.snapshot(adapter.snapshot(legacyB))
        #expect(legacyHashA == legacyHashB)

        // 羽毛球判罚同样双端一致。
        let badmintonSeed = try #require(
            LinkedReducerState(
                gameType: .badminton,
                state: .rally(RallyMatchEngine.initial(leftName: "L", rightName: "R", rules: .badminton()))
            )
        )
        let misconduct = operation(.rally(.badmintonMisconduct(side: .right, kind: .yellow)), sequence: 1)
        let (badmintonA, _) = try accepted(adapter.transition(badmintonSeed, misconduct, 63_000))
        let (badmintonB, _) = try accepted(adapter.transition(badmintonSeed, misconduct, 63_000))
        #expect(badmintonA == badmintonB)
        let badmintonHashA = try LinkStateHash.snapshot(adapter.snapshot(badmintonA))
        let badmintonHashB = try LinkStateHash.snapshot(adapter.snapshot(badmintonB))
        #expect(badmintonHashA == badmintonHashB)
    }

    @Test func snookerFinishClearsFrameCompletePendingAndKeepsFrameScores() throws {
        let reducer = SnookerReducer()
        let pending = SnookerState(
            leftScore: 70, rightScore: 20, striker: .left, leftBreak: 0, rightBreak: 0,
            finished: false, leftFrames: 1, rightFrames: 0, currentFrame: 1, maxFrames: 3,
            firstBreaker: .left, redBallsRemaining: 0, nextBallStage: .complete,
            frameCompletePending: true, pendingFrameWinner: .left
        )
        let result = reducer.reduce(state: pending, intent: .finishMatch, at: 2_000)
        #expect(result.accepted)
        #expect(result.state.finished)
        #expect(!result.state.frameCompletePending)
        #expect(result.state.pendingFrameWinner == nil)
        #expect(result.state.leftFrames == 1)
        #expect(result.state.rightFrames == 0)
    }

    @Test func finishedNonFootballMatchesAdvertiseNoUndoTarget() throws {
        let adapter = LinkedReducerAdapter()
        let seed = try #require(
            LinkedReducerState(
                gameType: .pingpong,
                state: .rally(RallyMatchEngine.initial(leftName: "L", rightName: "R", rules: .pingPong()))
            )
        )
        let (scored, _) = try accepted(adapter.transition(seed, operation(.rally(.pointWon(.left)), sequence: 1), 1_000))
        #expect(scored.latestUndoableOperationId != nil)
        let (finished, _) = try accepted(adapter.transition(scored, operation(.finish, sequence: 2), 2_000))
        #expect(adapter.isFinished(finished))
        #expect(finished.latestUndoableOperationId == nil)
        #expect(finished.latestWatchUndoTargetId == nil)
    }

    @Test func footballScoreUndoSkipsExchangeSidesAndSetNames() throws {
        let adapter = LinkedReducerAdapter()
        let seed = try #require(
            LinkedReducerState(
                gameType: .football,
                state: .football(FootballMatchReducer.initial(leftName: "Home", rightName: "Away", at: 1_000))
            )
        )
        let goal = operation(.football(.goal(side: .left)), sequence: 1)
        let swap = operation(.football(.exchangeSides), sequence: 2)
        let rename = operation(.football(.setNames(left: "H2", right: "A2")), sequence: 3)
        let (s1, _) = try accepted(adapter.transition(seed, goal, 1_100))
        let (s2, _) = try accepted(adapter.transition(s1, swap, 1_200))
        let (s3, _) = try accepted(adapter.transition(s2, rename, 1_300))
        #expect(s3.latestWatchUndoTargetId == goal.opId)

        let (undone, _) = try accepted(adapter.transition(s3, operation(.undo(targetOpId: goal.opId), sequence: 4), 1_400))
        guard case .football(let football) = adapter.snapshot(undone) else { throw TestError.rejected }
        #expect(football.leftScore == 0)
        #expect(football.sidesSwapped)
        #expect(football.leftName == "H2")
        #expect(football.rightName == "A2")
        #expect(undone.latestWatchUndoTargetId == nil)
    }

    @Test func linkedScoreboardIntentIsScoringClassifiesPenaltiesAndNineBallHandoff() {
        #expect(LinkedScoreboardIntent.rally(.pingPongAdministrativeAction(type: .redCard, side: .left)).isScoring)
        #expect(!LinkedScoreboardIntent.rally(.pingPongAdministrativeAction(type: .yellowCard, side: .left)).isScoring)
        #expect(!LinkedScoreboardIntent.rally(.pingPongAdministrativeAction(type: .timeout, side: .left)).isScoring)
        #expect(LinkedScoreboardIntent.rally(.badmintonMisconduct(side: .left, kind: .red)).isScoring)
        #expect(!LinkedScoreboardIntent.rally(.badmintonMisconduct(side: .left, kind: .yellow)).isScoring)
        #expect(!LinkedScoreboardIntent.nineBall(.chaseEvent(player: 0, kind: .handoff)).isScoring)
        #expect(!LinkedScoreboardIntent.nineBall(.chaseTransfer(player: 0, kind: .handoff, payer: nil, continuePlayer: 1)).isScoring)
        #expect(!LinkedScoreboardIntent.nineBall(.tournamentEvent(player: 0, kind: .handoff)).isScoring)
        #expect(LinkedScoreboardIntent.nineBall(.chaseEvent(player: 0, kind: .bigGold)).isScoring)
    }

    @Test func matchRecordProjectorForfeitWinnerOverridesSetLeader() {
        var pingPong = RallyMatchEngine.initial(leftName: "L", rightName: "R", rules: .pingPong())
        pingPong.leftSets = 2
        pingPong.rightSets = 0
        pingPong.pingPongForfeitSide = .left
        pingPong.finished = true
        let pingPongProjection = MatchRecordProjector.project(
            snapshot: .rally(pingPong),
            gameType: .pingpong,
            winnerSide: .left,
            participantNames: ["L", "R"]
        )
        #expect(pingPongProjection.winnerIdentity == .team(.team1))

        var badminton = RallyMatchEngine.initial(leftName: "L", rightName: "R", rules: .badminton())
        badminton.leftSets = 0
        badminton.rightSets = 2
        badminton.pingPongForfeitSide = .right
        badminton.finished = true
        let badmintonProjection = MatchRecordProjector.project(
            snapshot: .rally(badminton),
            gameType: .badminton,
            winnerSide: nil,
            participantNames: ["L", "R"]
        )
        #expect(badmintonProjection.winnerIdentity == .team(.team0))
    }

    private func operation(_ intent: LinkedScoreboardIntent, sequence: UInt64) -> LinkOperation {
        LinkOperation(
            opId: UUID(), handle: handle, origin: .watch, clientSeq: sequence,
            baseRevision: 0, createdAtEpochMilliseconds: 1_100, intent: intent
        )
    }

    private func accepted(
        _ transition: LinkIntentTransition<LinkedReducerState>
    ) throws -> (LinkedReducerState, [DetailedScoreAction]) {
        guard case .accepted(let state, let actions) = transition else {
            throw TestError.rejected
        }
        return (state, actions)
    }

    private enum TestError: Error { case rejected }
}
