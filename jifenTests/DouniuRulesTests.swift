import Foundation
import XCTest
@testable import jifen

final class DouniuRulesTests: XCTestCase {
    // MARK: Helpers

    private func duelConfig(target: Int = 15, system: DouniuScoringSystem = .oneTwo) -> DouniuConfig {
        DouniuConfig(mode: .duel, playerCount: 2, target: target, scoringSystem: system)
    }

    private func wheelConfig(count: Int, target: Int = 7, system: DouniuScoringSystem = .oneTwo) -> DouniuConfig {
        DouniuConfig(mode: .wheel, playerCount: count, target: target, scoringSystem: system)
    }

    private func duelState(target: Int = 15, system: DouniuScoringSystem = .oneTwo, now: Int64 = 0, id: String = "") -> DouniuState {
        DouniuRules.createState(config: duelConfig(target: target, system: system), names: ["A", "B"], now: now, id: id)
    }

    private func wheelState(
        count: Int = 3,
        target: Int = 7,
        system: DouniuScoringSystem = .oneTwo,
        now: Int64 = 0,
        id: String = ""
    ) -> DouniuState {
        let names = ["A", "B", "C", "D"].prefix(count).map { String($0) }
        return DouniuRules.createState(
            config: wheelConfig(count: count, target: target, system: system),
            names: Array(names),
            now: now,
            id: id
        )
    }

    func testWheelMotionUsesPreShotSeatsAndSkipsOutgoingPlayer() throws {
        for count in [3, 4] {
            let state = wheelState(count: count)
            let turn = try XCTUnwrap(DouniuRules.miss(state: state, actorId: 1, now: 100))
            let stay = try XCTUnwrap(DouniuRules.score(state: state, actorId: 1, valueIndex: 0, now: 100))
            for next in [turn, stay] {
                let motion = try XCTUnwrap(DouniuWheelMotion(state: next, previousCount: 0))
                XCTAssertNil(DouniuWheelMotion(state: next, previousCount: 1))
                XCTAssertNil(DouniuWheelMotion(state: state, previousCount: 1))
                for wide in [true, false] {
                    let size = wide ? CGSize(width: 800, height: 400) : CGSize(width: 400, height: 800)
                    func tiles(_ time: CGFloat) -> [DouniuWheelMotion.Tile] {
                        motion.tiles(at: time, size: size, bench: 100)
                    }
                    let end = tiles(1)
                    XCTAssertEqual(end.first?.frame, CGRect(x: 0, y: wide ? 0 : 350, width: 400, height: wide ? 300 : 350))
                    XCTAssertEqual(end.first?.id, next.defenderId)
                    XCTAssertFalse(end.contains { $0.id == (motion.turning ? 1 : 2) })
                    if motion.turning {
                        XCTAssertEqual(end.last?.id, next.attackerId)
                        XCTAssertEqual(end.last?.frame.minX, wide ? 400 : 0)
                        XCTAssertEqual(end.last?.frame.minY, 0)
                    }
                    if count == 4 {
                        let reserve = try XCTUnwrap(tiles(0.71).first { $0.id == 4 })
                        XCTAssertGreaterThan(reserve.frame.minX, 0)
                        XCTAssertLessThan(reserve.frame.minX, size.width / 2)
                        XCTAssertEqual(end[1].frame.minX, 0)
                    } else if wide {
                        XCTAssertEqual(tiles(0)[0].frame.width, 800)
                        XCTAssertEqual(tiles(0.34)[0].frame, CGRect(x: 0, y: 300, width: 400, height: 100))
                    }
                }
            }
        }
    }

    private func mutateJSON(_ json: String, _ transform: (inout [String: Any]) -> Void) -> String {
        guard let data = json.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data),
              var object = raw as? [String: Any] else {
            XCTFail("Invalid JSON")
            return ""
        }
        transform(&object)
        guard let out = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: out, encoding: .utf8) else {
            XCTFail("Failed to re-encode JSON")
            return ""
        }
        return text
    }

    // MARK: Constants & configuration

    func testConstantsAndScoringValues() {
        XCTAssertEqual(DouniuRules.rulesVersion, 1)
        XCTAssertEqual(DouniuRules.maxPlayers, 4)
        XCTAssertEqual(DouniuRules.colors, ["#C62828", "#007AFF", "#128653", "#D97706"])
        XCTAssertEqual(DouniuRules.duelTargets, [5, 7, 11, 15, 21])
        XCTAssertEqual(DouniuRules.wheelTargets, [5, 7, 11])
        XCTAssertEqual(DouniuRules.duelDefaultTarget, 15)
        XCTAssertEqual(DouniuRules.wheelDefaultTarget, 7)
        XCTAssertEqual(DouniuRules.scoringValues(.oneTwo), [1, 2])
        XCTAssertEqual(DouniuRules.scoringValues(.twoThree), [2, 3])
        XCTAssertEqual(DouniuRules.targetPresets(mode: .duel), [5, 7, 11, 15, 21])
        XCTAssertEqual(DouniuRules.targetPresets(mode: .wheel), [5, 7, 11])
        XCTAssertEqual(DouniuRules.defaultTarget(mode: .duel), 15)
        XCTAssertEqual(DouniuRules.defaultTarget(mode: .wheel), 7)
    }

    func testColorHexClampsByPlayerId() {
        XCTAssertEqual(DouniuRules.colorHex(for: 1), "#C62828")
        XCTAssertEqual(DouniuRules.colorHex(for: 2), "#007AFF")
        XCTAssertEqual(DouniuRules.colorHex(for: 3), "#128653")
        XCTAssertEqual(DouniuRules.colorHex(for: 4), "#D97706")
        XCTAssertEqual(DouniuRules.colorHex(for: 0), "#C62828")
        XCTAssertEqual(DouniuRules.colorHex(for: -3), "#C62828")
        XCTAssertEqual(DouniuRules.colorHex(for: 99), "#D97706")
    }

    func testNormalizeModeScoringCountTargetAndConfig() {
        XCTAssertEqual(DouniuRules.normalizeMode(nil), .duel)
        XCTAssertEqual(DouniuRules.normalizeMode("duel"), .duel)
        XCTAssertEqual(DouniuRules.normalizeMode("wheel"), .wheel)
        XCTAssertEqual(DouniuRules.normalizeMode("bogus"), .duel)

        XCTAssertEqual(DouniuRules.normalizeScoringSystem(nil), .oneTwo)
        XCTAssertEqual(DouniuRules.normalizeScoringSystem("1_2"), .oneTwo)
        XCTAssertEqual(DouniuRules.normalizeScoringSystem("2_3"), .twoThree)
        XCTAssertEqual(DouniuRules.normalizeScoringSystem("bogus"), .oneTwo)

        XCTAssertEqual(DouniuRules.normalizePlayerCount(mode: .duel, raw: 4), 2)
        XCTAssertEqual(DouniuRules.normalizePlayerCount(mode: .duel, raw: nil), 2)
        XCTAssertEqual(DouniuRules.normalizePlayerCount(mode: .wheel, raw: nil), 3)
        XCTAssertEqual(DouniuRules.normalizePlayerCount(mode: .wheel, raw: 0), 3)
        XCTAssertEqual(DouniuRules.normalizePlayerCount(mode: .wheel, raw: 3), 3)
        XCTAssertEqual(DouniuRules.normalizePlayerCount(mode: .wheel, raw: 4), 4)
        XCTAssertEqual(DouniuRules.normalizePlayerCount(mode: .wheel, raw: 5), 3)

        XCTAssertEqual(DouniuRules.normalizeTarget(mode: .duel, raw: nil), 15)
        XCTAssertEqual(DouniuRules.normalizeTarget(mode: .wheel, raw: nil), 7)
        XCTAssertEqual(DouniuRules.normalizeTarget(mode: .duel, raw: 0), 15)
        XCTAssertEqual(DouniuRules.normalizeTarget(mode: .wheel, raw: -3), 7)
        XCTAssertEqual(DouniuRules.normalizeTarget(mode: .duel, raw: 1), 1)
        XCTAssertEqual(DouniuRules.normalizeTarget(mode: .duel, raw: 21), 21)
        XCTAssertEqual(DouniuRules.normalizeTarget(mode: .duel, raw: 999), 999)
        XCTAssertEqual(DouniuRules.normalizeTarget(mode: .wheel, raw: 500), 500)
        XCTAssertEqual(DouniuRules.normalizeTarget(mode: .wheel, raw: 1500), 999)

        XCTAssertEqual(
            DouniuRules.normalizeConfig(DouniuConfig(mode: .duel, playerCount: 4, target: 0, scoringSystem: .twoThree)),
            DouniuConfig(mode: .duel, playerCount: 2, target: 15, scoringSystem: .twoThree)
        )
        XCTAssertEqual(
            DouniuRules.normalizeConfig(DouniuConfig(mode: .wheel, playerCount: 4, target: 0, scoringSystem: .oneTwo)),
            DouniuConfig(mode: .wheel, playerCount: 4, target: 7, scoringSystem: .oneTwo)
        )
        XCTAssertEqual(
            DouniuRules.playerCount(config: DouniuConfig(mode: .duel, playerCount: 4, target: 15, scoringSystem: .oneTwo)),
            2
        )
        XCTAssertEqual(
            DouniuRules.playerCount(config: DouniuConfig(mode: .wheel, playerCount: 4, target: 7, scoringSystem: .oneTwo)),
            4
        )
    }

    // MARK: State creation

    func testCreateStateDuelAndWheel() {
        let duel = DouniuRules.createState(config: duelConfig(), names: ["  A ", "", "C"], now: 1000, id: "m1")
        XCTAssertEqual(duel.version, 1)
        XCTAssertEqual(duel.id, "m1")
        XCTAssertEqual(duel.config, duelConfig())
        XCTAssertEqual(duel.players.map(\.id), [1, 2])
        XCTAssertEqual(duel.players.map(\.name), ["A", "#2"])
        XCTAssertEqual(duel.attackerId, 1)
        XCTAssertEqual(duel.defenderId, 2)
        XCTAssertEqual(duel.queue, [])
        XCTAssertFalse(duel.finished)
        XCTAssertEqual(duel.winnerId, 0)
        XCTAssertEqual(duel.endReason, .none)
        XCTAssertEqual(duel.events, [])
        XCTAssertEqual(duel.startedAt, 1000)
        XCTAssertEqual(duel.endedAt, 0)
        XCTAssertEqual(duel.lastActionAt, 1000)
        XCTAssertEqual(duel.players[0].pointsByValue, [0, 0])

        let wheel3 = DouniuRules.createState(config: wheelConfig(count: 3), names: ["A", "B", "C"], now: 10)
        XCTAssertEqual(wheel3.players.count, 3)
        XCTAssertEqual(wheel3.queue, [3])
        XCTAssertEqual(wheel3.id, "")
        XCTAssertEqual(wheel3.attackerId, 1)
        XCTAssertEqual(wheel3.defenderId, 2)

        let wheel4 = DouniuRules.createState(config: wheelConfig(count: 4), names: ["A", "B", "C", "D"], now: 10)
        XCTAssertEqual(wheel4.players.count, 4)
        XCTAssertEqual(wheel4.queue, [3, 4])
    }

    // MARK: 1V1

    func testDuelBothSidesCanScoreAndMissIsIllegal() {
        let state = duelState()
        XCTAssertTrue(DouniuRules.canScore(state: state, actorId: 1, valueIndex: 0))
        XCTAssertTrue(DouniuRules.canScore(state: state, actorId: 2, valueIndex: 0))
        XCTAssertTrue(DouniuRules.canScore(state: state, actorId: 2, valueIndex: 1))
        XCTAssertFalse(DouniuRules.canScore(state: state, actorId: 1, valueIndex: 2))
        XCTAssertFalse(DouniuRules.canScore(state: state, actorId: 1, valueIndex: -1))
        XCTAssertFalse(DouniuRules.canScore(state: state, actorId: 0, valueIndex: 0))
        XCTAssertFalse(DouniuRules.canScore(state: state, actorId: 3, valueIndex: 0))
        XCTAssertFalse(DouniuRules.canMiss(state: state, actorId: 1))
        XCTAssertNil(DouniuRules.miss(state: state, actorId: 1, now: 2000))
        XCTAssertNil(DouniuRules.score(state: state, actorId: 3, valueIndex: 0, now: 2000))
        XCTAssertNil(DouniuRules.score(state: state, actorId: 1, valueIndex: 2, now: 2000))

        guard let s1 = DouniuRules.score(state: state, actorId: 1, valueIndex: 0, now: 2000) else {
            return XCTFail("Expected valid duel score")
        }
        XCTAssertEqual(s1.players[0].score, 1)
        XCTAssertEqual(s1.players[0].makes, 1)
        XCTAssertEqual(s1.players[0].pointsByValue, [1, 0])
        XCTAssertEqual(s1.players[1].score, 0)
        XCTAssertEqual(s1.attackerId, 1)
        XCTAssertEqual(s1.defenderId, 2)
        XCTAssertEqual(s1.queue, [])
        XCTAssertEqual(s1.lastActionAt, 2000)
        XCTAssertEqual(s1.events.count, 1)
        let event = s1.events[0]
        XCTAssertEqual(event.seq, 0)
        XCTAssertEqual(event.at, 2000)
        XCTAssertEqual(event.kind, .score)
        XCTAssertEqual(event.actorId, 1)
        XCTAssertEqual(event.defenderId, 2)
        XCTAssertEqual(event.points, 1)
        XCTAssertEqual(event.valueIndex, 0)
        XCTAssertEqual(event.attackerBefore, 1)
        XCTAssertEqual(event.defenderBefore, 2)
        XCTAssertEqual(event.queueBefore, [])
        XCTAssertEqual(event.attackerAfter, 1)
        XCTAssertEqual(event.defenderAfter, 2)
        XCTAssertEqual(event.queueAfter, [])
        XCTAssertEqual(event.scoresAfter, [1, 0])
        XCTAssertEqual(event.rotation, .none)
        XCTAssertFalse(event.finished)
        XCTAssertEqual(event.winnerId, 0)
        XCTAssertEqual(event.endReason, .none)
        XCTAssertEqual(state.players[0].score, 0, "Rule engine must not mutate its input state")

        guard let s2 = DouniuRules.score(state: s1, actorId: 2, valueIndex: 1, now: 3000) else {
            return XCTFail("Expected second player score")
        }
        XCTAssertEqual(s2.players.map(\.score), [1, 2])
        XCTAssertEqual(s2.players[1].makes, 1)
        XCTAssertEqual(s2.players[1].pointsByValue, [0, 1])
        XCTAssertEqual(s2.events[1].points, 2)
        XCTAssertEqual(s2.events[1].valueIndex, 1)
        XCTAssertEqual(s2.events[1].scoresAfter, [1, 2])
        XCTAssertEqual(s2.events[1].rotation, .none)
        XCTAssertEqual(s2.attackerId, 1)
        XCTAssertEqual(s2.defenderId, 2)
    }

    func testDuelTwoThreeScoringAccumulatesByValue() {
        var state = duelState(target: 21, system: .twoThree)
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 0, now: 1)!
        XCTAssertEqual(state.players[0].score, 2)
        XCTAssertEqual(state.players[0].pointsByValue, [1, 0])
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 1, now: 2)!
        XCTAssertEqual(state.players[0].score, 5)
        XCTAssertEqual(state.players[0].pointsByValue, [1, 1])
        XCTAssertEqual(state.players[0].makes, 2)
    }

    func testDuelReachingTargetFinishesWithoutRotationPreview() {
        var state = duelState(target: 5, system: .twoThree)
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 0, now: 10)!
        XCTAssertFalse(state.finished)
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 1, now: 20)!
        XCTAssertTrue(state.finished)
        XCTAssertEqual(state.winnerId, 1)
        XCTAssertEqual(state.endReason, .natural)
        XCTAssertEqual(state.endedAt, 20)
        XCTAssertEqual(state.lastActionAt, 20)
        XCTAssertEqual(state.players[0].score, 5)
        XCTAssertEqual(state.attackerId, 1)
        XCTAssertEqual(state.defenderId, 2)
        let last = state.events.last!
        XCTAssertTrue(last.finished)
        XCTAssertEqual(last.winnerId, 1)
        XCTAssertEqual(last.endReason, .natural)
        XCTAssertEqual(last.rotation, .none)
        XCTAssertEqual(last.attackerAfter, 1)
        XCTAssertEqual(last.defenderAfter, 2)
        XCTAssertEqual(last.scoresAfter, [5, 0])
        XCTAssertFalse(DouniuRules.canScore(state: state, actorId: 2, valueIndex: 0))
        XCTAssertNil(DouniuRules.score(state: state, actorId: 2, valueIndex: 0, now: 30))
        XCTAssertNil(DouniuRules.miss(state: state, actorId: 1, now: 30))
        XCTAssertNil(DouniuRules.finishEarly(state: state, now: 30))
    }

    func testDuelOvershootKeepsRealScore() {
        var state = duelState(target: 5, system: .twoThree)
        state = DouniuRules.score(state: state, actorId: 2, valueIndex: 1, now: 1)!
        state = DouniuRules.score(state: state, actorId: 2, valueIndex: 1, now: 2)!
        XCTAssertTrue(state.finished)
        XCTAssertEqual(state.players[1].score, 6)
        XCTAssertEqual(state.winnerId, 2)
        XCTAssertEqual(state.endReason, .natural)
        XCTAssertEqual(state.events.last?.scoresAfter, [0, 6])
        XCTAssertEqual(state.events.last?.rotation, DouniuRotationKind.none)
    }

    // MARK: Wheel 3 / 4 players

    func testWheelOnlyAttackerCanScoreOrMiss() {
        let state = wheelState()
        XCTAssertTrue(DouniuRules.canScore(state: state, actorId: 1, valueIndex: 0))
        XCTAssertFalse(DouniuRules.canScore(state: state, actorId: 2, valueIndex: 0))
        XCTAssertFalse(DouniuRules.canScore(state: state, actorId: 3, valueIndex: 0))
        XCTAssertTrue(DouniuRules.canMiss(state: state, actorId: 1))
        XCTAssertFalse(DouniuRules.canMiss(state: state, actorId: 2))
        XCTAssertFalse(DouniuRules.canMiss(state: state, actorId: 3))
        XCTAssertNil(DouniuRules.score(state: state, actorId: 2, valueIndex: 0, now: 1))
        XCTAssertNil(DouniuRules.score(state: state, actorId: 4, valueIndex: 0, now: 1))
        XCTAssertNil(DouniuRules.miss(state: state, actorId: 2, now: 1))
        XCTAssertNil(DouniuRules.score(state: state, actorId: 1, valueIndex: 2, now: 1))
    }

    func testWheelThreePlayerScoreStaysAndRotatesDefenderQueue() {
        let start = wheelState(count: 3)
        let first = DouniuRules.score(state: start, actorId: 1, valueIndex: 0, now: 10)!
        XCTAssertEqual(first.players.map(\.score), [1, 0, 0])
        XCTAssertEqual(first.attackerId, 1)
        XCTAssertEqual(first.defenderId, 3)
        XCTAssertEqual(first.queue, [2])
        let e1 = first.events[0]
        XCTAssertEqual(e1.rotation, .stay)
        XCTAssertEqual(e1.attackerBefore, 1)
        XCTAssertEqual(e1.defenderBefore, 2)
        XCTAssertEqual(e1.queueBefore, [3])
        XCTAssertEqual(e1.attackerAfter, 1)
        XCTAssertEqual(e1.defenderAfter, 3)
        XCTAssertEqual(e1.queueAfter, [2])
        XCTAssertEqual(e1.defenderId, 2)

        let second = DouniuRules.score(state: first, actorId: 1, valueIndex: 1, now: 20)!
        XCTAssertEqual(second.players.map(\.score), [3, 0, 0])
        XCTAssertEqual(second.attackerId, 1)
        XCTAssertEqual(second.defenderId, 2)
        XCTAssertEqual(second.queue, [3])
        let e2 = second.events[1]
        XCTAssertEqual(e2.points, 2)
        XCTAssertEqual(e2.defenderBefore, 3)
        XCTAssertEqual(e2.attackerBefore, 1)
        XCTAssertEqual(e2.queueBefore, [2])
        XCTAssertEqual(e2.attackerAfter, 1)
        XCTAssertEqual(e2.defenderAfter, 2)
        XCTAssertEqual(e2.queueAfter, [3])
        XCTAssertEqual(e2.rotation, .stay)
    }

    func testWheelFourPlayerScoreStaysAndRotatesDefenderQueue() {
        var state = wheelState(count: 4)
        XCTAssertEqual(state.queue, [3, 4])
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 0, now: 1)!
        XCTAssertEqual(state.attackerId, 1)
        XCTAssertEqual(state.defenderId, 3)
        XCTAssertEqual(state.queue, [4, 2])
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 1, now: 2)!
        XCTAssertEqual(state.players.map(\.score), [3, 0, 0, 0])
        XCTAssertEqual(state.attackerId, 1)
        XCTAssertEqual(state.defenderId, 4)
        XCTAssertEqual(state.queue, [2, 3])
        let event = state.events.last!
        XCTAssertEqual(event.queueBefore, [4, 2])
        XCTAssertEqual(event.queueAfter, [2, 3])
        XCTAssertEqual(event.defenderBefore, 3)
        XCTAssertEqual(event.defenderAfter, 4)
        XCTAssertEqual(event.rotation, .stay)
    }

    func testWheelMissTurnsPossessionAndCountsStop() {
        let first = DouniuRules.score(state: wheelState(count: 3), actorId: 1, valueIndex: 0, now: 10)!
        // attacker 1, defender 3, queue [2]
        let missed = DouniuRules.miss(state: first, actorId: 1, now: 30)!
        XCTAssertEqual(missed.players.map(\.score), [1, 0, 0])
        XCTAssertEqual(missed.players.map(\.makes), [1, 0, 0])
        XCTAssertEqual(missed.players.map(\.misses), [1, 0, 0])
        XCTAssertEqual(missed.players.map(\.stops), [0, 0, 1])
        XCTAssertEqual(missed.attackerId, 3)
        XCTAssertEqual(missed.defenderId, 2)
        XCTAssertEqual(missed.queue, [1])
        XCTAssertEqual(missed.lastActionAt, 30)
        let event = missed.events.last!
        XCTAssertEqual(event.kind, .miss)
        XCTAssertEqual(event.actorId, 1)
        XCTAssertEqual(event.defenderId, 3)
        XCTAssertEqual(event.points, 0)
        XCTAssertEqual(event.valueIndex, -1)
        XCTAssertEqual(event.attackerBefore, 1)
        XCTAssertEqual(event.defenderBefore, 3)
        XCTAssertEqual(event.queueBefore, [2])
        XCTAssertEqual(event.attackerAfter, 3)
        XCTAssertEqual(event.defenderAfter, 2)
        XCTAssertEqual(event.queueAfter, [1])
        XCTAssertEqual(event.scoresAfter, [1, 0, 0])
        XCTAssertEqual(event.rotation, .turn)
        XCTAssertFalse(event.finished)
        XCTAssertEqual(event.winnerId, 0)
        XCTAssertEqual(event.endReason, .none)

        // 4-player miss: attacker 1, defender 3, queue [4,2] -> attacker 3, defender 4, queue [2,1]
        var four = DouniuRules.score(state: wheelState(count: 4), actorId: 1, valueIndex: 0, now: 1)!
        four = DouniuRules.miss(state: four, actorId: 1, now: 2)!
        XCTAssertEqual(four.players.map(\.score), [1, 0, 0, 0])
        XCTAssertEqual(four.players.map(\.misses), [1, 0, 0, 0])
        XCTAssertEqual(four.players.map(\.stops), [0, 0, 1, 0])
        XCTAssertEqual(four.attackerId, 3)
        XCTAssertEqual(four.defenderId, 4)
        XCTAssertEqual(four.queue, [2, 1])
        let fourEvent = four.events.last!
        XCTAssertEqual(fourEvent.queueBefore, [4, 2])
        XCTAssertEqual(fourEvent.queueAfter, [2, 1])
        XCTAssertEqual(fourEvent.rotation, .turn)
    }

    func testWheelMissWithEmptyQueueFallsBackDefenderToAttacker() {
        var state = wheelState(count: 3)
        state.queue = []
        guard let missed = DouniuRules.miss(state: state, actorId: 1, now: 5) else {
            return XCTFail("Expected miss with empty queue")
        }
        XCTAssertEqual(missed.attackerId, 2)
        XCTAssertEqual(missed.defenderId, 1)
        XCTAssertEqual(missed.queue, [])
        XCTAssertEqual(missed.players.map(\.score), [0, 0, 0])
        XCTAssertEqual(missed.players.map(\.misses), [1, 0, 0])
        XCTAssertEqual(missed.players.map(\.stops), [0, 1, 0])
        let event = missed.events.last!
        XCTAssertEqual(event.queueBefore, [])
        XCTAssertEqual(event.queueAfter, [])
        XCTAssertEqual(event.attackerAfter, 2)
        XCTAssertEqual(event.defenderAfter, 1)
        XCTAssertEqual(event.rotation, .turn)
    }

    func testWheelReachingTargetFinishesWithoutRotationPreview() {
        var state = wheelState(count: 3, target: 5, system: .twoThree)
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 0, now: 1)!
        // score 2 -> defender 3, queue [2]
        XCTAssertEqual(state.defenderId, 3)
        XCTAssertEqual(state.queue, [2])
        XCTAssertEqual(state.playerViewsRole(1), .attack)
        state = DouniuRules.score(state: state, actorId: 1, valueIndex: 1, now: 2)!
        // score 5 -> finished, no preview rotation
        XCTAssertTrue(state.finished)
        XCTAssertEqual(state.winnerId, 1)
        XCTAssertEqual(state.endReason, .natural)
        XCTAssertEqual(state.players[0].score, 5)
        XCTAssertEqual(state.attackerId, 1)
        XCTAssertEqual(state.defenderId, 3)
        XCTAssertEqual(state.queue, [2])
        let event = state.events.last!
        XCTAssertEqual(event.rotation, .none)
        XCTAssertTrue(event.finished)
        XCTAssertEqual(event.winnerId, 1)
        XCTAssertEqual(event.endReason, .natural)
        XCTAssertEqual(event.attackerAfter, 1)
        XCTAssertEqual(event.defenderAfter, 3)
        XCTAssertEqual(event.queueAfter, [2])
        XCTAssertEqual(event.scoresAfter, [5, 0, 0])
        XCTAssertNil(DouniuRules.score(state: state, actorId: 1, valueIndex: 0, now: 3))
        XCTAssertNil(DouniuRules.miss(state: state, actorId: 1, now: 3))
        XCTAssertFalse(DouniuRules.canScore(state: state, actorId: 1, valueIndex: 0))
        XCTAssertFalse(DouniuRules.canMiss(state: state, actorId: 1))

        // Overshoot keeps real score and pre-shot seating.
        var over = wheelState(count: 3, target: 5, system: .twoThree)
        over = DouniuRules.score(state: over, actorId: 1, valueIndex: 1, now: 1)! // 3 -> defender 3, queue [2]
        over = DouniuRules.score(state: over, actorId: 1, valueIndex: 1, now: 2)! // 6 -> finished
        XCTAssertEqual(over.players[0].score, 6)
        XCTAssertEqual(over.winnerId, 1)
        XCTAssertEqual(over.defenderId, 3)
        XCTAssertEqual(over.queue, [2])
        XCTAssertEqual(over.events.last?.rotation, DouniuRotationKind.none)
        XCTAssertEqual(over.events.last?.scoresAfter, [6, 0, 0])
    }

    // MARK: Undo / early finish / progress

    func testUndoReplaysEventsAndClearsOutcome() {
        let start = wheelState(count: 3)
        XCTAssertNil(DouniuRules.undo(state: start))
        XCTAssertFalse(DouniuRules.canUndo(start))
        XCTAssertFalse(DouniuRules.hasProgress(start))

        let first = DouniuRules.score(state: start, actorId: 1, valueIndex: 0, now: 10)!
        XCTAssertTrue(DouniuRules.hasProgress(first))
        XCTAssertTrue(DouniuRules.canUndo(first))
        let missed = DouniuRules.miss(state: first, actorId: 1, now: 20)!
        // attacker 1, defender 3, queue [2] -> miss: attacker 3, defender 2, queue [1]
        XCTAssertEqual(missed.attackerId, 3)
        XCTAssertEqual(missed.defenderId, 2)
        XCTAssertEqual(missed.queue, [1])

        let undone = DouniuRules.undo(state: missed)!
        XCTAssertEqual(undone.players.map(\.score), [1, 0, 0])
        XCTAssertEqual(undone.players.map(\.misses), [0, 0, 0])
        XCTAssertEqual(undone.players.map(\.stops), [0, 0, 0])
        XCTAssertEqual(undone.attackerId, 1)
        XCTAssertEqual(undone.defenderId, 3)
        XCTAssertEqual(undone.queue, [2])
        XCTAssertEqual(undone.events.count, 1)
        XCTAssertFalse(undone.finished)
        XCTAssertEqual(undone.lastActionAt, 10)

        // Undo from a natural finish returns to the same draft.
        var reached = duelState(target: 5, system: .twoThree)
        reached = DouniuRules.score(state: reached, actorId: 1, valueIndex: 0, now: 10)!
        reached = DouniuRules.score(state: reached, actorId: 1, valueIndex: 1, now: 20)!
        XCTAssertTrue(reached.finished)
        let fromFinish = DouniuRules.undo(state: reached)!
        XCTAssertFalse(fromFinish.finished)
        XCTAssertEqual(fromFinish.endReason, .none)
        XCTAssertEqual(fromFinish.winnerId, 0)
        XCTAssertEqual(fromFinish.endedAt, 0)
        XCTAssertEqual(fromFinish.players[0].score, 2)
        XCTAssertEqual(fromFinish.events.count, 1)
        XCTAssertEqual(fromFinish.attackerId, 1)
        XCTAssertEqual(fromFinish.defenderId, 2)

        // Undo everything back to the initial state.
        var back = missed
        while let previous = DouniuRules.undo(state: back) { back = previous }
        XCTAssertEqual(back.events.count, 0)
        XCTAssertEqual(back.players.map(\.score), [0, 0, 0])
        XCTAssertEqual(back.attackerId, 1)
        XCTAssertEqual(back.defenderId, 2)
        XCTAssertEqual(back.queue, [3])
    }

    func testFinishEarlyHasNoWinnerAndBlocksUndo() {
        let start = wheelState(count: 3)
        XCTAssertNil(DouniuRules.finishEarly(state: start, now: 50), "Early finish needs at least one event")
        let scored = DouniuRules.score(state: start, actorId: 1, valueIndex: 0, now: 10)!
        guard let early = DouniuRules.finishEarly(state: scored, now: 900) else {
            return XCTFail("Expected early finish")
        }
        XCTAssertTrue(early.finished)
        XCTAssertEqual(early.winnerId, 0)
        XCTAssertEqual(early.endReason, .early)
        XCTAssertEqual(early.endedAt, 900)
        XCTAssertEqual(early.lastActionAt, 900)
        XCTAssertEqual(early.players.map(\.score), [1, 0, 0])
        XCTAssertEqual(early.attackerId, scored.attackerId)
        XCTAssertEqual(early.defenderId, scored.defenderId)
        XCTAssertEqual(early.queue, scored.queue)
        XCTAssertTrue(DouniuRules.hasProgress(early))
        XCTAssertFalse(DouniuRules.canUndo(early))
        XCTAssertNil(DouniuRules.undo(state: early))
        XCTAssertNil(DouniuRules.finishEarly(state: early, now: 1000))
        XCTAssertNil(DouniuRules.score(state: early, actorId: 1, valueIndex: 0, now: 1000))
        XCTAssertNil(DouniuRules.miss(state: early, actorId: 1, now: 1000))

        var finishedOnly = start
        finishedOnly.finished = true
        XCTAssertTrue(DouniuRules.hasProgress(finishedOnly))
    }

    // MARK: Ranking & views

    func testRankingTiesAndWinnerFlags() {
        var state = wheelState(count: 4, target: 21)
        state.players[0].score = 5
        state.players[1].score = 3
        state.players[2].score = 3
        state.players[3].score = 1
        let ranks = DouniuRules.ranking(state)
        XCTAssertEqual(ranks.map(\.playerId), [1, 2, 3, 4])
        XCTAssertEqual(ranks.map(\.score), [5, 3, 3, 1])
        XCTAssertEqual(ranks.map(\.rank), [1, 2, 2, 4])
        XCTAssertTrue(ranks.allSatisfy { !$0.isWinner })

        // All tied at zero: id ascending, same rank.
        let zero = DouniuRules.ranking(wheelState(count: 3))
        XCTAssertEqual(zero.map(\.playerId), [1, 2, 3])
        XCTAssertEqual(zero.map(\.rank), [1, 1, 1])

        // Tie between two players sorts by id ascending.
        var tie = duelState()
        tie.players[0].score = 4
        tie.players[1].score = 4
        let tieRanks = DouniuRules.ranking(tie)
        XCTAssertEqual(tieRanks.map(\.playerId), [1, 2])
        XCTAssertEqual(tieRanks.map(\.rank), [1, 1])

        // Natural finish marks only the winner.
        var reached = duelState(target: 5, system: .twoThree)
        reached = DouniuRules.score(state: reached, actorId: 1, valueIndex: 0, now: 10)!
        reached = DouniuRules.score(state: reached, actorId: 1, valueIndex: 1, now: 20)!
        let winRank = DouniuRules.ranking(reached)
        XCTAssertEqual(winRank.map(\.playerId), [1, 2])
        XCTAssertTrue(winRank[0].isWinner)
        XCTAssertFalse(winRank[1].isWinner)

        // Early finish never marks a winner.
        let early = DouniuRules.finishEarly(state: DouniuRules.score(state: wheelState(), actorId: 1, valueIndex: 0, now: 1)!, now: 2)!
        XCTAssertTrue(DouniuRules.ranking(early).allSatisfy { !$0.isWinner })
        XCTAssertTrue(DouniuRules.playerViews(early).allSatisfy { !$0.isWinner })
    }

    func testPlayerViewsRolesColorsAndRanks() {
        let start = duelState()
        let s1 = DouniuRules.score(state: start, actorId: 1, valueIndex: 0, now: 1)!
        let s2 = DouniuRules.score(state: s1, actorId: 2, valueIndex: 1, now: 2)!
        // scores: 1 vs 2 -> rank 2 for player 1, rank 1 for player 2
        let duelViews = DouniuRules.playerViews(s2)
        XCTAssertEqual(duelViews.map(\.role), [.attack, .defense])
        XCTAssertEqual(duelViews.map(\.color), ["#C62828", "#007AFF"])
        XCTAssertEqual(duelViews.map(\.rank), [2, 1])
        XCTAssertEqual(duelViews[0].pointsByValue, [1, 0])
        XCTAssertEqual(duelViews[1].pointsByValue, [0, 1])
        XCTAssertEqual(duelViews.map(\.id), [1, 2])
        XCTAssertEqual(duelViews.map(\.name), ["A", "B"])

        // Duel roles follow attackerId only.
        var swapped = start
        swapped.attackerId = 2
        XCTAssertEqual(DouniuRules.playerViews(swapped).map(\.role), [.defense, .attack])

        // Wheel: attacker / defender / bench.
        var wheel = wheelState(count: 4)
        wheel.attackerId = 2
        wheel.defenderId = 3
        wheel.queue = [1]
        let wheelViews = DouniuRules.playerViews(wheel)
        XCTAssertEqual(wheelViews.map(\.role), [.bench, .attack, .defense, .bench])
        XCTAssertEqual(wheelViews.map(\.color), ["#C62828", "#007AFF", "#128653", "#D97706"])

        // Natural winner flag and tied ranks in views.
        var won = wheelState(count: 3, target: 5, system: .twoThree)
        won = DouniuRules.score(state: won, actorId: 1, valueIndex: 0, now: 1)!
        won = DouniuRules.score(state: won, actorId: 1, valueIndex: 1, now: 2)!
        let wonViews = DouniuRules.playerViews(won)
        XCTAssertTrue(wonViews[0].isWinner)
        XCTAssertFalse(wonViews[1].isWinner)
        XCTAssertEqual(wonViews.map(\.rank), [1, 2, 2])
    }

    // MARK: Serialization

    func testSerializeStateFieldsAndRoundTrip() {
        let start = wheelState(count: 3)
        let scored = DouniuRules.score(state: start, actorId: 1, valueIndex: 0, now: 10)!
        let missed = DouniuRules.miss(state: scored, actorId: 1, now: 20)!
        let json = DouniuRules.serializeState(missed)
        XCTAssertFalse(json.isEmpty)
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return XCTFail("Expected JSON object")
        }
        XCTAssertEqual(
            Set(object.keys),
            Set(["version", "id", "config", "players", "attackerId", "defenderId", "queue",
                 "finished", "winnerId", "endReason", "events", "startedAt", "endedAt", "lastActionAt"])
        )
        XCTAssertTrue(object["startedAt"] is NSNumber, "Int64 timestamps must encode as JSON numbers")
        guard let events = object["events"] as? [[String: Any]], let event = events.first else {
            return XCTFail("Expected events")
        }
        XCTAssertEqual(
            Set(event.keys),
            Set(["seq", "at", "kind", "actorId", "defenderId", "points", "valueIndex",
                 "attackerBefore", "defenderBefore", "queueBefore", "attackerAfter", "defenderAfter",
                 "queueAfter", "scoresAfter", "rotation", "finished", "winnerId", "endReason"])
        )
        XCTAssertEqual((event["at"] as? NSNumber)?.int64Value, 10)
        XCTAssertEqual(event["kind"] as? String, "score")
        XCTAssertEqual(event["rotation"] as? String, "stay")
        guard let players = object["players"] as? [[String: Any]], let player = players.first else {
            return XCTFail("Expected players")
        }
        XCTAssertEqual(
            Set(player.keys),
            Set(["id", "name", "score", "makes", "misses", "stops", "pointsByValue"])
        )
        // Snapshots are byte-stable across calls.
        XCTAssertEqual(DouniuRules.serializeState(missed), json)

        XCTAssertEqual(DouniuRules.parseState(json), missed)
        XCTAssertEqual(DouniuRules.parseState(DouniuRules.serializeState(start)), start)

        var reached = duelState(target: 5, system: .twoThree, now: 1000, id: "m1")
        reached = DouniuRules.score(state: reached, actorId: 1, valueIndex: 0, now: 1010)!
        reached = DouniuRules.score(state: reached, actorId: 1, valueIndex: 1, now: 1020)!
        XCTAssertEqual(DouniuRules.parseState(DouniuRules.serializeState(reached)), reached)
        XCTAssertEqual(
            DouniuRules.parseState(data: DouniuRules.serializeState(missed).data(using: .utf8)),
            missed
        )

        let early = DouniuRules.finishEarly(state: scored, now: 900)!
        XCTAssertEqual(DouniuRules.parseState(DouniuRules.serializeState(early)), early)
    }

    func testParseStateRejectsCorruptInputs() {
        XCTAssertNil(DouniuRules.parseState(nil))
        XCTAssertNil(DouniuRules.parseState(""))
        XCTAssertNil(DouniuRules.parseState("not json"))
        XCTAssertNil(DouniuRules.parseState("[]"))
        XCTAssertNil(DouniuRules.parseState("null"))
        XCTAssertNil(DouniuRules.parseState("{}"))
        XCTAssertNil(DouniuRules.parseState(data: nil))
        XCTAssertNil(DouniuRules.parseState(data: Data()))
        XCTAssertNil(DouniuRules.parseState(data: Data("garbage".utf8)))
    }

    func testParseStateValidatesVersionPlayersEventsAndOutcome() {
        var reached = duelState(target: 5, system: .twoThree, now: 1000)
        reached = DouniuRules.score(state: reached, actorId: 1, valueIndex: 0, now: 1010)!
        reached = DouniuRules.score(state: reached, actorId: 1, valueIndex: 1, now: 1020)!
        let reachedJSON = DouniuRules.serializeState(reached)
        XCTAssertNotNil(DouniuRules.parseState(reachedJSON))

        // Version mismatch
        XCTAssertNil(DouniuRules.parseState(mutateJSON(reachedJSON) { $0["version"] = 2 }))
        XCTAssertNil(DouniuRules.parseState(mutateJSON(reachedJSON) { $0["version"] = 0 }))
        // Players count / id mismatch
        let wheelJSON = DouniuRules.serializeState(wheelState(count: 3))
        XCTAssertNil(DouniuRules.parseState(mutateJSON(wheelJSON) { object in
            var players = object["players"] as? [[String: Any]] ?? []
            players.removeLast()
            object["players"] = players
        }))
        XCTAssertNil(DouniuRules.parseState(mutateJSON(wheelJSON) { object in
            var players = object["players"] as? [[String: Any]] ?? []
            players[1]["id"] = 5
            object["players"] = players
        }))
        XCTAssertNil(DouniuRules.parseState(mutateJSON(wheelJSON) { object in
            object["config"] = ["mode": "duel", "playerCount": 3, "target": 7, "scoringSystem": "1_2"]
        }), "duel config requires exactly 2 players")

        // Event that cannot be replayed (non-attacker scored, duplicate from wrong state)
        let scoredJSON = DouniuRules.serializeState(DouniuRules.score(state: wheelState(count: 3), actorId: 1, valueIndex: 0, now: 10)!)
        XCTAssertNil(DouniuRules.parseState(mutateJSON(scoredJSON) { object in
            var events = object["events"] as? [[String: Any]] ?? []
            events[0]["actorId"] = 2
            object["events"] = events
        }))
        XCTAssertNil(DouniuRules.parseState(mutateJSON(scoredJSON) { object in
            var events = object["events"] as? [[String: Any]] ?? []
            var second = events[0]
            second["seq"] = 1
            second["actorId"] = 2
            events.append(second)
            object["events"] = events
        }), "Defender cannot score while the attacker keeps possession")
        XCTAssertNil(DouniuRules.parseState(mutateJSON(scoredJSON) { object in
            object["events"] = [["bogus": true]]
        }))

        // Natural outcome must match replay
        XCTAssertNil(DouniuRules.parseState(mutateJSON(reachedJSON) { $0["winnerId"] = 2 }))
        XCTAssertNil(DouniuRules.parseState(mutateJSON(reachedJSON) { $0["finished"] = false }))
        XCTAssertNil(DouniuRules.parseState(mutateJSON(reachedJSON) { $0["endReason"] = "none" }))
        XCTAssertNil(DouniuRules.parseState(mutateJSON(reachedJSON) { object in
            var events = object["events"] as? [[String: Any]] ?? []
            events.removeLast()
            object["events"] = events
        }), "Events no longer reach the target but snapshot claims a natural finish")
        // Extra event after natural finish is invalid (game already over)
        XCTAssertNil(DouniuRules.parseState(mutateJSON(reachedJSON) { object in
            var events = object["events"] as? [[String: Any]] ?? []
            events.append(events[1])
            object["events"] = events
        }))
    }

    func testParseStateValidatesEarlyFinish() {
        let scored = DouniuRules.score(state: wheelState(count: 3), actorId: 1, valueIndex: 0, now: 10)!
        let early = DouniuRules.finishEarly(state: scored, now: 900)!
        let earlyJSON = DouniuRules.serializeState(early)
        XCTAssertEqual(DouniuRules.parseState(earlyJSON), early)
        XCTAssertNil(DouniuRules.parseState(mutateJSON(earlyJSON) { $0["events"] = [] }))
        XCTAssertNil(DouniuRules.parseState(mutateJSON(earlyJSON) { object in
            object["players"] = []
        }))
        // Early finish without a stored endedAt falls back to lastActionAt.
        XCTAssertEqual(DouniuRules.parseState(mutateJSON(earlyJSON) { $0["endedAt"] = 0 })?.endedAt, 900)
        XCTAssertEqual(DouniuRules.parseState(mutateJSON(earlyJSON) { $0["endedAt"] = 0 })?.endReason, .early)
    }

    func testParseStateNormalizesConfigAndRejectsBadEnums() {
        let wheelJSON = DouniuRules.serializeState(wheelState(count: 3))
        let normalized = DouniuRules.parseState(mutateJSON(wheelJSON) {
            $0["config"] = ["mode": "wheel", "playerCount": 5, "target": 0, "scoringSystem": "2_3"]
        })
        XCTAssertEqual(
            normalized?.config,
            DouniuConfig(mode: .wheel, playerCount: 3, target: 7, scoringSystem: .twoThree)
        )
        XCTAssertEqual(normalized?.players.count, 3)
        XCTAssertNil(DouniuRules.parseState(mutateJSON(wheelJSON) {
            $0["config"] = ["mode": "wheel", "playerCount": 3, "target": 7, "scoringSystem": "bogus"]
        }))
    }

    func testReplayValidatesEachEvent() {
        let config = wheelConfig(count: 3)
        let invalid = DouniuEvent(
            seq: 0, at: 1, kind: .score, actorId: 2, defenderId: 1, points: 1, valueIndex: 0,
            attackerBefore: 1, defenderBefore: 2, queueBefore: [3],
            attackerAfter: 2, defenderAfter: 1, queueAfter: [3], scoresAfter: [0, 1, 0],
            rotation: .stay, finished: false, winnerId: 0, endReason: .none
        )
        XCTAssertNil(DouniuRules.replay(config: config, names: ["A", "B", "C"], startedAt: 0, events: [invalid]))
        XCTAssertEqual(
            DouniuRules.replay(config: config, names: ["A", "B", "C"], startedAt: 7, events: [], id: "x"),
            DouniuRules.createState(config: config, names: ["A", "B", "C"], now: 7, id: "x")
        )
        let validEvent = DouniuRules.score(
            state: DouniuRules.createState(config: config, names: ["A", "B", "C"], now: 0),
            actorId: 1, valueIndex: 1, now: 5
        )!.events[0]
        let replayed = DouniuRules.replay(config: config, names: ["A", "B", "C"], startedAt: 0, events: [validEvent], id: "r")
        XCTAssertEqual(replayed?.players[0].score, 2)
        XCTAssertEqual(replayed?.attackerId, 1)
        XCTAssertEqual(replayed?.defenderId, 3)
        XCTAssertEqual(replayed?.queue, [2])
        XCTAssertEqual(replayed?.id, "r")
        XCTAssertEqual(replayed?.lastActionAt, 5)
    }

    func testRenamePlayersKeepsScoresAndEvents() {
        let first = DouniuRules.score(state: wheelState(count: 3), actorId: 1, valueIndex: 0, now: 10)!
        let renamed = DouniuRules.renamePlayers(state: first, names: ["  X ", "", "Z"])
        XCTAssertEqual(renamed.players.map(\.name), ["X", "#2", "Z"])
        XCTAssertEqual(renamed.players.map(\.score), first.players.map(\.score))
        XCTAssertEqual(renamed.players.map(\.makes), first.players.map(\.makes))
        XCTAssertEqual(renamed.events, first.events)
        XCTAssertEqual(renamed.attackerId, first.attackerId)
        XCTAssertEqual(renamed.defenderId, first.defenderId)
        XCTAssertEqual(renamed.queue, first.queue)
        XCTAssertEqual(first.players.map(\.name), ["A", "B", "C"], "Rename must not mutate its input")
        XCTAssertEqual(DouniuRules.renamePlayers(state: first, names: ["Only"]).players.map(\.name), ["Only", "#2", "#3"])
    }
}

private extension DouniuState {
    func playerViewsRole(_ playerId: Int) -> DouniuRole? {
        DouniuRules.playerViews(self).first { $0.id == playerId }?.role
    }
}