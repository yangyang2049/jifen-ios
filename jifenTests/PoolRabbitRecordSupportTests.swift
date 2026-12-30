import RecordCore
import ScoreCore
import XCTest
@testable import jifen

@MainActor
final class PoolRabbitRecordSupportTests: XCTestCase {
    func testRabbitSetupRoundTripAndRaceIsolation() throws {
        for count in 3...5 {
            var draft = SportsSetupDraft()
            draft.setBilliardsMode("rabbit")
            draft.setRabbitPlayerCount(count)
            draft.setRabbitName(" Fifth ", at: count - 1)
            draft.raceTrackBalls = true
            let setup = draft.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: false)
            XCTAssertEqual(setup.rabbitPlayerNames?.count, count)
            XCTAssertEqual(setup.rabbitPlayerNames?.last, "Fifth")
            XCTAssertTrue(PoolRabbitRouting.isRabbit(setupResult: setup, resumeSessionId: nil))
            XCTAssertFalse(PairDoublesRouting.isPair(setupResult: setup, resumeSessionId: nil))
            var restored = SportsSetupDraft()
            restored.applyRules(gameType: .eightBall, setup: setup)
            XCTAssertEqual(restored.rabbitConfig.playerCount, count)
            XCTAssertEqual(restored.rabbitName(at: count - 1), "Fifth")
            restored.setBilliardsMode("race")
            let race = restored.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: false)
            XCTAssertFalse(PoolRabbitRouting.isRabbit(setupResult: race, resumeSessionId: nil))
        }
    }

    func testFifthSeatWinsAndDuplicateNamesRemainDistinct() throws {
        let config = RabbitConfig(playerCount: 5, matchLength: .single, viewMode: .open)
        let initial = PoolRabbit.createMatch(id: "rabbit-5", names: ["A", "B", "C", "D", "A"], config: config)
        let state = PoolRabbit.setOpener(initial, seat: 4)
        let final = try XCTUnwrap(PoolRabbit.pot(state, rawBalls: state.hands[4])).state
        XCTAssertTrue(PoolRabbit.matchFinished(final))
        let record = PoolRabbitRecordSupport.makeRecord(state: final, startedAt: Date(), endedAt: Date(), note: nil)
        XCTAssertEqual(record.resolvedWinnerIdentity, .participant(index: 4))
        XCTAssertEqual(record.displayParticipants.count, 5)
        XCTAssertNotEqual(record.displayParticipants.first?.name, record.displayParticipants.last?.name)
        let model = try XCTUnwrap(PoolRabbitRecordModel(record: record))
        XCTAssertEqual(model.ranking.first?.seat, 4)
        XCTAssertEqual(model.racks.first?.opener, 4)
        XCTAssertEqual(model.racks.first?.events.count, 1)
    }

    func testResetSurvivesBothResumePathsAndStaysOutOfHistory() throws {
        let state = PoolRabbit.createMatch(id: "rabbit-4", names: [], config: RabbitConfig(playerCount: 4))
        let newKey = [state.hands[0][0], state.hands[1][0], state.hands[2][0]]
        let reset = try XCTUnwrap(PoolRabbit.resetKeyWithTwoSeats(
            state, seat: 0, approvers: [1, 2], approverKeys: [state.hands[1], state.hands[2]], newBalls: newKey))
        let draft = PoolRabbitRecordSupport.makeRecord(state: reset, startedAt: Date(), endedAt: nil, note: nil)
        for snapshot in [draft.stateSnapshot, nil] {
            let resumed = try XCTUnwrap(PoolRabbitRecordSupport.restoreFromResume(
                recordID: state.id, extraData: draft.extraData, stateSnapshot: snapshot))
            XCTAssertFalse(PoolRabbit.checkKey(resumed, seat: 0, balls: state.hands[0]))
            XCTAssertTrue(PoolRabbit.checkKey(resumed, seat: 0, balls: newKey.reversed()))
        }
        let final = PoolRabbitRecordSupport.makeRecord(state: reset, startedAt: Date(), endedAt: Date(), note: nil)
        let text = try XCTUnwrap(PoolRabbitRecordSupport.recordExtra(record: final)).snapshot
        XCTAssertFalse(text.contains("resetVerifiers"))
        XCTAssertFalse(PoolRabbit.textHasSecrets(text))
    }
}
