import Foundation
import ScoreCore
import XCTest

final class PoolRabbitTests: XCTestCase {
    private func fixedRng(_ sequence: [Double]) -> () -> Double {
        var idx = 0
        return {
            let value = sequence[idx % sequence.count]
            idx += 1
            return value
        }
    }

    func testDealingForThreeFourFivePlayersAndNeutralBalls() {
        for count in [3, 4, 5] {
            let cfg = RabbitConfig(playerCount: count, matchLength: .oneRound, viewMode: .dark)
            let names = (1...count).map { "P\($0)" }
            let state = PoolRabbit.createMatch(id: "r-\(count)", now: 1_000, names: names, config: cfg, rng: fixedRng([0.1, 0.5, 0.9]))
            XCTAssertEqual(state.totalRacks, count)
            XCTAssertEqual(state.hands.count, count)
            XCTAssertEqual(state.left.count, count)
            let expectedSize = count == 3 ? 5 : 3
            let allAssigned = state.hands.flatMap { $0 } + state.neutral
            XCTAssertEqual(Set(allAssigned), Set(1...15))
            XCTAssertEqual(allAssigned.count, 15)
            XCTAssertEqual(state.neutral.count, count == 4 ? 3 : 0)
            for seat in 0..<count {
                XCTAssertEqual(state.hands[seat].count, expectedSize)
                XCTAssertEqual(state.hands[seat], state.hands[seat].sorted())
                XCTAssertFalse(state.claimed[seat])
                let expectedKey = Array(state.hands[seat].prefix(3))
                XCTAssertTrue(PoolRabbit.checkKey(state, seat: seat, balls: expectedKey.reversed()))
            }
        }
    }

    func testOwnWinModeAndWrongBallRules() throws {
        let cfg = RabbitConfig(
            playerCount: 3, matchLength: .single, viewMode: .open,
            winMode: .own, ownRule: .any, foulPenalty: .ball, wrongRule: .foul
        )
        var state = PoolRabbit.createMatch(id: "own-any", now: 1_000, names: ["A", "B", "C"], config: cfg, rng: fixedRng([0.0]))
        let shooter = state.turn
        let other = (shooter + 1) % 3
        let otherBall = try XCTUnwrap(state.left[other].first)

        // Shooting only opponent's ball before clearing own -> wrong ball -> foul penalty (free ball to next) + switch, ball flipped under .any.
        let wrongRes = try XCTUnwrap(PoolRabbit.pot(state, rawBalls: [otherBall], now: 1_100))
        XCTAssertTrue(wrongRes.event.wrong)
        XCTAssertEqual(wrongRes.event.turnAfter, other)
        XCTAssertEqual(wrongRes.event.freeBallSeat, other)
        XCTAssertTrue(wrongRes.state.freeBall[other])
        XCTAssertFalse(wrongRes.state.left[other].contains(otherBall))
        XCTAssertEqual(PoolRabbit.revealedCards(wrongRes.state, seat: other), [otherBall])

        // Undo restores everything cleanly.
        let undone = try XCTUnwrap(PoolRabbit.undo(wrongRes.state))
        XCTAssertEqual(undone.turn, shooter)
        XCTAssertFalse(undone.freeBall[other])
        XCTAssertTrue(undone.left[other].contains(otherBall))

        // Shooter clears all own balls -> wins rack immediately (+1).
        state = undone
        let winRes = try XCTUnwrap(PoolRabbit.pot(state, rawBalls: state.left[shooter], now: 1_200))
        XCTAssertTrue(winRes.state.finished)
        XCTAssertEqual(winRes.state.endReason, .ownCleared)
        XCTAssertEqual(winRes.state.winner, shooter)
        XCTAssertEqual(winRes.state.pts[shooter], 1)
    }

    func testChaseModeSimultaneousClearAndCaptureWithNetZero() throws {
        let cfg = RabbitConfig(
            playerCount: 3, matchLength: .oneRound, viewMode: .open,
            winMode: .chase, ownRule: .self, foulPenalty: .none, wrongRule: .pay, netZero: true
        )
        var state = PoolRabbit.createMatch(id: "chase", now: 1_000, names: ["A", "B", "C"], config: cfg, rng: fixedRng([0.2]))
        let s0 = state.turn
        let s1 = (s0 + 1) % 3
        let s2 = (s0 + 2) % 3

        // Pot one own ball first so pay-back has a ball to restore.
        let firstOwn = state.left[s0][0]
        state = try XCTUnwrap(PoolRabbit.pot(state, rawBalls: [firstOwn], now: 1_100)).state
        XCTAssertEqual(state.turn, s0)

        // Pot opponent ball only under ownRule: .self + wrongRule: .pay -> opponent ball spotted back + firstOwn restored!
        let oppBall = state.left[s1][0]
        let payRes = try XCTUnwrap(PoolRabbit.pot(state, rawBalls: [oppBall], now: 1_200))
        XCTAssertTrue(payRes.event.wrong)
        XCTAssertEqual(payRes.event.penalty, "pay")
        XCTAssertTrue(payRes.state.left[s1].contains(oppBall))
        XCTAssertTrue(payRes.state.left[s0].contains(firstOwn))
        XCTAssertEqual(payRes.state.turn, s1)

        // Undo and instead clear all of s0's balls AND capture one from s1 & one from s2 in the same stroke!
        state = try XCTUnwrap(PoolRabbit.undo(payRes.state))
        let cap1 = state.left[s1][0]
        let cap2 = state.left[s2][0]
        let combo = state.left[s0] + [cap1, cap2]
        let capRes = try XCTUnwrap(PoolRabbit.pot(state, rawBalls: combo.reversed(), now: 1_300))
        XCTAssertFalse(capRes.event.wrong)
        XCTAssertTrue(capRes.event.clearedOwn)
        XCTAssertEqual(capRes.event.captures.count, 2)
        XCTAssertEqual(capRes.state.pts[s0], 2)
        XCTAssertEqual(capRes.state.pts[s1], -1)
        XCTAssertEqual(capRes.state.pts[s2], -1)
        XCTAssertEqual(capRes.state.got[s0], 2)
        XCTAssertEqual(capRes.state.lost[s1], 1)
        XCTAssertEqual(capRes.state.lost[s2], 1)
        XCTAssertEqual(capRes.state.turn, s0)

        // Finish early, bank to next rack, verify cumulative scores and rotated opener.
        let early = try XCTUnwrap(PoolRabbit.finishEarly(capRes.state, now: 1_400))
        XCTAssertTrue(early.finished)
        XCTAssertFalse(PoolRabbit.matchFinished(early))
        let rack2 = try XCTUnwrap(PoolRabbit.nextRack(early, now: 1_500, rng: fixedRng([0.3])))
        XCTAssertEqual(rack2.rack, 2)
        XCTAssertEqual(rack2.opener, (early.opener + 1) % 3)
        XCTAssertEqual(rack2.totals[s0], 2)
        XCTAssertEqual(rack2.totals[s1], -1)
        XCTAssertEqual(PoolRabbit.cumulativeScores(rack2), [rack2.totals[0], rack2.totals[1], rack2.totals[2]])
    }

    func testFoulPenaltiesSkipCardAndFoulWithPottedBalls() throws {
        let cfg = RabbitConfig(
            playerCount: 3, matchLength: .single, viewMode: .open,
            winMode: .own, ownRule: .any, foulPenalty: .skip, wrongRule: .foul
        )
        var state = PoolRabbit.createMatch(id: "foul-skip", now: 1_000, names: ["A", "B", "C"], config: cfg, rng: fixedRng([0.0]))
        let s0 = state.turn
        let s1 = (s0 + 1) % 3
        let s2 = (s0 + 2) % 3

        let ownBall = state.left[s0][0]
        let oppBall = state.left[s1][0]
        // Foul potting both own and opponent ball under .any: own ball spotted back, opponent ball stays potted.
        let fRes = try XCTUnwrap(PoolRabbit.foul(state, now: 1_100, reason: .scratch, rawBalls: [ownBall, oppBall]))
        XCTAssertTrue(fRes.state.left[s0].contains(ownBall))
        XCTAssertFalse(fRes.state.left[s1].contains(oppBall))
        XCTAssertEqual(fRes.event.spotBack, [ownBall])
        XCTAssertEqual(fRes.state.skipNext[s0], 1)
        XCTAssertEqual(fRes.state.turn, s1)

        // s1 misses -> s2; s2 misses -> s0 is skipped automatically -> s1!
        state = try XCTUnwrap(PoolRabbit.miss(fRes.state, now: 1_200)).state
        XCTAssertEqual(state.turn, s2)
        let skipRes = try XCTUnwrap(PoolRabbit.miss(state, now: 1_300))
        XCTAssertEqual(skipRes.event.skipped, [s0])
        XCTAssertEqual(skipRes.state.turn, s1)
        XCTAssertEqual(skipRes.state.skipNext[s0], 0)
    }

    func testSecretKeyResetAndSerializationStripsSecrets() throws {
        let cfg = RabbitConfig(playerCount: 3, matchLength: .single, viewMode: .dark)
        let state = PoolRabbit.createMatch(id: "secret-1", now: 1_000, names: ["A", "B", "C"], config: cfg, rng: fixedRng([0.4]))
        let key0 = Array(state.hands[0].prefix(3))
        let key1 = Array(state.hands[1].prefix(3))
        let key2 = Array(state.hands[2].prefix(3))

        // Self-approval or duplicate approvers must fail.
        XCTAssertNil(PoolRabbit.resetKeyWithTwoSeats(state, seat: 0, approvers: [0, 1], approverKeys: [key0, key1], newBalls: [1, 2, 3]))
        XCTAssertNil(PoolRabbit.resetKeyWithTwoSeats(state, seat: 0, approvers: [1, 1], approverKeys: [key1, key1], newBalls: [1, 2, 3]))

        // Two distinct other seats succeed; old key invalidated, new key works in any order.
        let reset = try XCTUnwrap(PoolRabbit.resetKeyWithTwoSeats(
            state, seat: 0, approvers: [1, 2], approverKeys: [key1.reversed(), key2], newBalls: [15, 8, 3]
        ))
        XCTAssertTrue(PoolRabbit.checkKey(reset, seat: 0, balls: [3, 8, 15]))
        XCTAssertTrue(PoolRabbit.checkKey(reset, seat: 0, balls: [8, 15, 3]))
        if Set(key0) != Set([3, 8, 15]) {
            XCTAssertFalse(PoolRabbit.checkKey(reset, seat: 0, balls: key0))
        }

        // Serialized snapshot never contains keys or keySeals; only local resume stores reset verifiers.
        let json = try XCTUnwrap(PoolRabbit.serializeState(reset))
        XCTAssertFalse(PoolRabbit.textHasSecrets(json))
        let parsed = try XCTUnwrap(PoolRabbit.parseState(json))
        XCTAssertEqual(parsed.hands, reset.hands)
        XCTAssertEqual(parsed.left, reset.left)
        XCTAssertTrue(PoolRabbit.checkKey(parsed, seat: 0, balls: [15, 3, 8]))
        XCTAssertFalse(PoolRabbit.checkKey(parsed, seat: 0, balls: key0))
        XCTAssertTrue(PoolRabbit.checkKey(parsed, seat: 1, balls: key1))
        XCTAssertFalse(try XCTUnwrap(PoolRabbit.serializeState(reset, forResume: false)).contains("resetVerifiers"))
    }
}
