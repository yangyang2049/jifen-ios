import Foundation
import Testing
import ScoreCore

@Suite struct NineBallShotTests {
    @Test func shotNumbersAndConfigCompatibility() throws {
        #expect(NineBallShotRules.numbers(size: 4) == [1, 2, 3, 9])
        #expect(NineBallShotRules.numbers(size: 6) == [1, 2, 3, 4, 5, 9])
        #expect(NineBallShotRules.numbers(size: 9) == [1, 2, 3, 4, 5, 6, 7, 8, 9])
        #expect(NineBallShotRules.numbers(size: 5).isEmpty)
        #expect(NineBallChaseConfig(shotBallCount: 5).shotBallCount == nil)
        #expect(NineBallChaseConfig(shotBallCount: 6).shotBallCount == 6)

        let modern = NineBallChaseConfig(shotBallCount: 4)
        let data = try JSONEncoder().encode(modern)
        #expect(try JSONDecoder().decode(NineBallChaseConfig.self, from: data).shotBallCount == 4)
        var legacy = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "shotBallCount")
        let legacyData = try JSONSerialization.data(withJSONObject: legacy)
        #expect(try JSONDecoder().decode(NineBallChaseConfig.self, from: legacyData).shotBallCount == nil)
    }

    @Test func tableReplaysPotsMissesAndCorrection() {
        let pot = NineBallShot(rack: 1, index: 1, player: 0, kind: .pot, balls: [1])
        let tableAfterPot = NineBallShotRules.table(
            shots: [pot], size: 4, rack: 1, breaker: 0, omitLast: false
        )
        #expect(tableAfterPot.shots == 1)
        #expect(tableAfterPot.pocketed == [1])
        #expect(tableAfterPot.turn == 0)
        #expect(tableAfterPot.opening)
        #expect(NineBallShotRules.canJoin(tableAfterPot))
        #expect(NineBallShotRules.firstTarget(tableAfterPot) == 2)

        let miss = NineBallShot(rack: 1, index: 2, player: 0, kind: .miss, balls: [], to: 1)
        let tableAfterMiss = NineBallShotRules.table(
            shots: [pot, miss], size: 4, rack: 1, breaker: 0, omitLast: false
        )
        #expect(tableAfterMiss.shots == 2)
        #expect(tableAfterMiss.turn == 1)
        #expect(!tableAfterMiss.opening)
        #expect(!tableAfterMiss.small)
        #expect(tableAfterMiss.last == miss)
        #expect(!NineBallShotRules.canJoin(tableAfterMiss))

        let beforeLast = NineBallShotRules.table(
            shots: [pot, miss], size: 4, rack: 1, breaker: 0, omitLast: true
        )
        #expect(beforeLast.turn == 0)
        #expect(beforeLast.last == pot)

        let correct = NineBallShot(rack: 1, index: 0, player: 0, kind: .correct, balls: [], to: 1)
        let corrected = NineBallShotRules.table(
            shots: [correct], size: 4, rack: 1, breaker: 0, omitLast: false
        )
        #expect(corrected.breaker == 1)
        #expect(corrected.turn == 1)
        #expect(corrected.shots == 0)
    }

    @Test func winKindsFollowOpeningRackAndRemainingBalls() {
        let empty = NineBallShotRules.table(shots: [], size: 4, rack: 1, breaker: 0)
        #expect(NineBallShotRules.win(empty, balls: [9]) == .goldenNine)
        #expect(NineBallShotRules.win(empty, balls: [3, 9]) == .goldenNine)

        let breakPot = NineBallShot(rack: 1, index: 1, player: 0, kind: .pot, balls: [1, 2, 3])
        let opening = NineBallShotRules.table(shots: [breakPot], size: 4, rack: 1, breaker: 0)
        #expect(opening.opening)
        #expect(NineBallShotRules.win(opening, balls: [9]) == .bigGold)

        let miss = NineBallShot(rack: 1, index: 1, player: 0, kind: .miss, balls: [], to: 1)
        let afterMiss = NineBallShotRules.table(shots: [miss], size: 4, rack: 1, breaker: 0)
        #expect(afterMiss.small)
        #expect(NineBallShotRules.win(afterMiss, balls: [1, 2, 3, 9]) == .smallGold)
        #expect(NineBallShotRules.win(afterMiss, balls: [9]) == .normalWin)
    }

    @Test func undoRemovesLastShotAndRecomputesTable() {
        let pot = NineBallShot(rack: 1, index: 1, player: 0, kind: .pot, balls: [1, 2])
        let miss = NineBallShot(rack: 1, index: 2, player: 0, kind: .miss, balls: [], to: 1)
        let win = NineBallShot(rack: 1, index: 3, player: 1, kind: .bigGold, balls: [3, 9], origin: 3)
        let shots = [pot, miss, win]
        let beforeUndo = NineBallShotRules.table(shots: shots, size: 6, rack: 1, breaker: 0)
        #expect(beforeUndo.turn == 1)
        #expect(beforeUndo.pocketed == [1, 2, 3, 9])
        #expect(beforeUndo.shots == 3)
        let afterUndo = NineBallShotRules.table(shots: Array(shots.dropLast()), size: 6, rack: 1, breaker: 0)
        #expect(afterUndo.turn == 1)
        #expect(afterUndo.pocketed == [1, 2])
        #expect(afterUndo.shots == 2)
        #expect(afterUndo.last == miss)
        let afterSecondUndo = NineBallShotRules.table(shots: [pot], size: 6, rack: 1, breaker: 0)
        #expect(afterSecondUndo.turn == 0)
        #expect(afterSecondUndo.shots == 1)
        #expect(afterSecondUndo.pocketed == [1, 2])
        let nextRack = NineBallShotRules.table(shots: shots, size: 6, rack: 2, breaker: 1)
        #expect(nextRack.shots == 0)
        #expect(nextRack.pocketed.isEmpty)
        #expect(nextRack.turn == 1)
        #expect(nextRack.opening)
    }

    @Test func completedRackWaitsForAdvanceAfterNineSettlement() {
        let pot = NineBallShot(rack: 1, index: 1, player: 0, kind: .pot, balls: [1])
        let miss = NineBallShot(rack: 1, index: 2, player: 0, kind: .miss, balls: [], to: 1)
        let win = NineBallShot(rack: 1, index: 3, player: 1, kind: .normalWin, balls: [9], origin: 2)
        #expect(NineBallShotRules.completedRack(shots: [], roundNumber: 1) == nil)
        #expect(NineBallShotRules.completedRack(shots: [pot, miss], roundNumber: 1) == nil)
        #expect(NineBallShotRules.completedRack(shots: [pot, miss], roundNumber: 2) == nil)
        #expect(NineBallShotRules.completedRack(shots: [pot, miss, win], roundNumber: 2) == 1)
        // A manual settlement without potted balls still completes the rack.
        let manual = NineBallShot(rack: 1, index: 0, player: 1, kind: .normalWin, balls: [])
        #expect(NineBallShotRules.completedRack(shots: [pot, manual], roundNumber: 2) == 1)
        // Once the next rack has shots, the completed rack is no longer awaiting.
        let nextRack = NineBallShot(rack: 2, index: 1, player: 1, kind: .pot, balls: [2])
        #expect(NineBallShotRules.completedRack(shots: [pot, miss, win, nextRack], roundNumber: 2) == nil)
        // Undo removes the settlement, so the rack is active again.
        #expect(NineBallShotRules.completedRack(shots: [pot, miss], roundNumber: 2) == nil)
    }

    @Test func shotValidationAndPayloadDecode() throws {
        let table = NineBallShotRules.table(shots: [], size: 4, rack: 1, breaker: 0)
        #expect(NineBallShotRules.shot(table, kind: .pot, balls: []) == nil)
        #expect(NineBallShotRules.shot(table, kind: .pot, balls: [9]) == nil)
        #expect(NineBallShotRules.shot(table, kind: .pot, balls: [1, 1]) == nil)
        #expect(NineBallShotRules.shot(table, kind: .pot, balls: [5]) == nil)
        let pot = try? #require(NineBallShotRules.shot(table, kind: .pot, balls: [2, 1]))
        #expect(pot?.balls == [1, 2])
        #expect(pot?.index == 1)

        var next = NineBallShotRules.table(shots: [pot!], size: 4, rack: 1, breaker: 0)
        #expect(NineBallShotRules.shot(next, kind: .pot, balls: [1]) == nil)
        let foul = try? #require(NineBallShotRules.shot(next, kind: .foul, balls: [9, 3]))
        #expect(foul?.balls == [3])
        #expect(foul?.origin == nil)
        next.opening = false
        next.shots = 1
        let nine = try? #require(NineBallShotRules.shot(next, kind: .bigGold, balls: [3, 9]))
        #expect(nine?.origin == 3)
        let miss = try? #require(NineBallShotRules.shot(next, kind: .miss, balls: [], to: 1))
        #expect(miss?.index == 2)
        #expect(miss?.to == 1)
        let correct = try? #require(NineBallShotRules.shot(table, kind: .correct, balls: [], to: 1))
        #expect(correct?.index == 0)

        let encoded = try JSONEncoder().encode(nine!)
        let payload = try #require(
            JSONSerialization.data(withJSONObject: ["chaseShot": try JSONSerialization.jsonObject(with: encoded)], options: [.sortedKeys])
        )
        let payloadString = String(data: payload, encoding: .utf8)
        #expect(NineBallShot.decode(fromPayload: payloadString) == nine)
        #expect(NineBallShot.decode(fromPayload: "{\"penaltyName\":\"x\"}") == nil)
    }
}
