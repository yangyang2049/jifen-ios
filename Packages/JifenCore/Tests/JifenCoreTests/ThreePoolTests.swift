import XCTest
@testable import ScoreCore

final class ThreePoolTests: XCTestCase {
    func testRulesNormalizeDefaults() throws {
        let data = Data(#"{"five":true,"randomGroups":true}"#.utf8)
        let rules = try JSONDecoder().decode(ThreeEightRules.self, from: data)
        XCTAssertTrue(rules.five)
        XCTAssertTrue(rules.randomGroups)
        XCTAssertFalse(rules.assignBySeat)
        XCTAssertEqual(rules.firstPoints, 2)
        XCTAssertEqual(rules.runOutPoints, 5)
        XCTAssertEqual(rules.nextRunOutPoints, 3)
        XCTAssertTrue(rules.winnerBreaks)

        let legacy = try JSONDecoder().decode(ThreeEightRules.self, from: Data(#"{"five":false,"firstPoints":9,"runOutPoints":200}"#.utf8))
        XCTAssertFalse(legacy.randomGroups)
        XCTAssertEqual(legacy.firstPoints, 2)
        XCTAssertEqual(legacy.runOutPoints, 5)
        XCTAssertEqual(legacy.nextRunOutPoints, 3)
    }

    func testRotationWinAdvanceUndoFinishAndRestore() throws {
        let start: Int64 = 1_000
        var match = RotationMatch(id: "r1", start: start, names: ["A", "B", "C"])
        XCTAssertEqual(match.lineup, RotationLineup(bench: 2, breaker: 0))
        match = match.win(seat: 0, now: 2_000)
        XCTAssertEqual(match.racks.count, 1)
        XCTAssertTrue(match.between)
        XCTAssertEqual(match.scores, [1, 0, 0])
        XCTAssertEqual(match.lineup, RotationLineup(bench: 2, breaker: 0))
        match = match.advance()
        XCTAssertFalse(match.between)
        XCTAssertEqual(match.number, 2)
        // winnerStays=true, entrantBreaks=true -> loser 1 rests, bench 2 enters, breaker 2
        XCTAssertEqual(match.lineup, RotationLineup(bench: 1, breaker: 2))
        match = match.win(seat: 1, now: 3_000)
        XCTAssertEqual(match.racks.count, 1, "bench seat cannot win")
        match = match.win(seat: 2, now: 3_000)
        XCTAssertEqual(match.scores, [1, 0, 1])
        match = match.advance()
        // last winner 2 stays, loser 0 rests, entrant 1 breaks
        XCTAssertEqual(match.lineup, RotationLineup(bench: 0, breaker: 1))
        match = match.undo()
        XCTAssertEqual(match.racks.count, 1)
        XCTAssertFalse(match.between)
        match = match.finish(now: 4_000)
        XCTAssertEqual(match.end, 4_000)
        XCTAssertEqual(match.winnerSeat, 0)
        XCTAssertEqual(match.stats[0], RotationStats(wins: 1, losses: 0, streak: 1, best: 1))
        XCTAssertEqual(match.stats[1], RotationStats(wins: 0, losses: 1, streak: 0, best: 0))
        XCTAssertEqual(match.stats[2], RotationStats())

        let actions = match.actions()
        let restored = ThreePoolRotation.restore(
            id: "r1", start: start, names: ["A", "B", "C"], endTime: 4_000, finished: true,
            rules: .standard, awaitingNextRack: false, actions: actions
        )
        XCTAssertEqual(restored, match)

        let draft = RotationMatch(id: "r2", start: start, names: ["A", "B", "C"]).win(seat: 1, now: 2_000)
        let restoredDraft = ThreePoolRotation.restore(
            id: "r2", start: start, names: ["A", "B", "C"], endTime: nil, finished: false,
            rules: .standard, awaitingNextRack: true, actions: draft.actions()
        )
        XCTAssertEqual(restoredDraft, draft)
        XCTAssertTrue(restoredDraft?.between == true)
    }

    func testRotationRematchKeepsPairAndLoserBreaksForOneRack() throws {
        for winnerStays in [false, true] {
            for entrantBreaks in [false, true] {
                let rules = BilliardsRotationRules(winnerStays: winnerStays, entrantBreaks: entrantBreaks)
                let match = RotationMatch(id: "r", start: 0, names: ["A", "B", "C"], rules: rules)
                XCTAssertEqual(match.advance(keep: true), match)
                let first = match.win(seat: 0, now: 1)
                let kept = first.advance(keep: true)
                XCTAssertNotEqual(first.advance(), kept)
                XCTAssertEqual(kept.lineup, RotationLineup(bench: 2, breaker: 1))
                XCTAssertEqual(kept.restStreak(2), 1)
                XCTAssertEqual(kept.undo(), match)
                XCTAssertEqual(kept.win(seat: 2, now: 2), kept)
                let second = kept.win(seat: 1, now: 2)
                XCTAssertEqual(second.lineup, kept.lineup)
                XCTAssertEqual(second.number, 2)
                XCTAssertEqual(second.restStreak(2), 2)
                XCTAssertEqual(second.stats[2], RotationStats())
                XCTAssertEqual(second.undo(), kept)
                let rotated = second.advance()
                let expected = RotationLineup(bench: winnerStays ? 0 : 1, breaker: entrantBreaks ? 2 : (winnerStays ? 1 : 0))
                XCTAssertEqual(rotated.lineup, expected)
                XCTAssertEqual(rotated.advance(keep: true), rotated)
                XCTAssertEqual(rotated.restStreak(2), 2)
                XCTAssertEqual(rotated.restStreak(expected.bench), 0)
                XCTAssertEqual(rotated.undo(), kept)
                let third = rotated.win(seat: 2, now: 3)
                XCTAssertEqual(third.restStreak(2), 0)
                XCTAssertEqual(third.restStreak(expected.bench), 1)
                XCTAssertEqual(third.undo(), rotated)
            }
        }
    }

    func testRotationRematchBreakerSurvivesUndoAndBothRestorePaths() throws {
        let first = RotationMatch(id: "r", start: 0, names: ["A", "B", "C"]).win(seat: 0, now: 1)
        XCTAssertEqual(first.advance(keep: true, breaker: 2), first)
        XCTAssertEqual(first.advance(breaker: 0), first)
        for seat in [0, 1] {
            let next = first.advance(keep: true, breaker: seat)
            XCTAssertEqual(next.lineup, RotationLineup(bench: 2, breaker: seat))
            XCTAssertEqual(next.win(seat: 1, now: 2).undo(), next)
            XCTAssertEqual(try JSONDecoder().decode(RotationMatch.self, from: JSONEncoder().encode(next)), next)
            var actions = try JSONDecoder().decode([ThreeAction].self, from: JSONEncoder().encode(next.actions()))
            func restore(_ entries: [ThreeAction]) -> RotationMatch? {
                ThreePoolRotation.restore(id: "r", start: 0, names: next.names, endTime: nil, finished: false,
                                          rules: first.rules, awaitingNextRack: false, actions: entries)
            }
            XCTAssertEqual(restore(actions), next)
            actions[0].rotationRematchBreaker = ThreeSeats.teamType(for: 2)
            XCTAssertEqual(restore(actions)?.lineup.breaker, 1)
        }
    }

    func testRotationRematchSurvivesSnapshotAndActionRestore() throws {
        let match = RotationMatch(id: "r", start: 0, names: ["A", "B", "C"])
        let kept = match.win(seat: 0, now: 1).advance(keep: true).win(seat: 1, now: 2).advance(keep: true)
        XCTAssertEqual(kept.actions().map(\.rotationRematch), [true, true])
        XCTAssertEqual(kept.nextLineup(), RotationLineup(bench: 2, breaker: 0))
        let between = kept.win(seat: 0, now: 3)
        XCTAssertEqual(between.restStreak(2), 3)
        XCTAssertEqual(between.actions().map(\.rotationRematch), [true, true, nil])
        let finished = between.finish(now: 4)
        XCTAssertEqual(finished.advance(keep: true), finished)
        XCTAssertEqual(finished.undo(), finished)
        for state in [kept, between, finished] {
            let encoded = try JSONEncoder().encode(state)
            XCTAssertEqual(try JSONDecoder().decode(RotationMatch.self, from: encoded), state)
            let actions = try JSONDecoder().decode([ThreeAction].self, from: JSONEncoder().encode(state.actions()))
            let restored = ThreePoolRotation.restore(
                id: state.id, start: state.start, names: state.names, endTime: state.end,
                finished: state.end != nil, rules: state.rules, awaitingNextRack: state.between, actions: actions
            )
            XCTAssertEqual(restored, state)
        }
    }

    func testLegacyRotationRackAndActionDefaultToNormalRotation() throws {
        let legacyRack = Data(#"{"number":1,"at":1,"lineup":{"bench":2,"breaker":0},"winner":0,"loser":1,"scores":[1,0,0]}"#.utf8)
        let rack = try JSONDecoder().decode(RotationRack.self, from: legacyRack)
        XCTAssertFalse(rack.rematch)
        XCTAssertEqual(rack.next(rules: .standard), RotationLineup(bench: 1, breaker: 2))
        let legacyAction = Data(#"{"timestamp":1,"actionType":"SCORE_ADD","team":"TEAM1","team1Score":1,"team2Score":0,"team3Score":0}"#.utf8)
        let action = try JSONDecoder().decode(ThreeAction.self, from: legacyAction)
        XCTAssertNil(action.rotationRematch)
        let match = try XCTUnwrap(ThreePoolRotation.restore(
            id: "r", start: 0, names: ["A", "B", "C"], endTime: nil, finished: false,
            rules: .standard, awaitingNextRack: false, actions: [action]
        ))
        XCTAssertEqual(match.racks, [rack])
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(match.actions()), as: UTF8.self).contains("rotationRematch"))
    }

    func testOneStrokeMultiBallAndUndo() throws {
        let m = ThreeEightMatch(id: "batch", start: 0, names: ["A", "B", "C"], rules: .standard, draws: [Array(1...15)])
        for invalid in [[], [1], [1, 1], [1, 6], [0, 2]] {
            XCTAssertEqual(try m.shoot(kind: .pot, now: 1, batch: invalid), m)
        }
        let next = try m.shoot(kind: .pot, now: 1, batch: [1, 3, 5])
        XCTAssertEqual(next.shots.count, 1)
        XCTAssertEqual(try next.currentRack().scores, [3, 0, 0])
        XCTAssertEqual(try next.shoot(kind: .pot, now: 2, batch: [1, 2]), next)
        XCTAssertEqual(try next.undo().currentRack().scores, [0, 0, 0])
        XCTAssertEqual(try next.shoot(kind: .pot, now: 2, batch: [2, 4]).currentRack().scores, [5, 0, 0])
        let data = try JSONEncoder().encode(next.shots)
        XCTAssertEqual(try JSONDecoder().decode([ThreeAction].self, from: data), next.shots)
    }

    func testOneStrokeMultiBallPreservesNonAscendingOrderAcrossCodableAndRestore() throws {
        let draw = Array(1...15)
        let match = ThreeEightMatch(id: "batch-order", start: 0, names: ["A", "B", "C"], rules: .standard, draws: [draw])
        let after = try match.shoot(kind: .pot, now: 10, batch: [5, 2, 1])
        XCTAssertEqual(after.shots.last?.threeBalls, [5, 2, 1])
        XCTAssertEqual(try after.currentRack().scores, [3, 0, 0])

        let encoded = try JSONEncoder().encode(after.shots)
        let decoded = try JSONDecoder().decode([ThreeAction].self, from: encoded)
        XCTAssertEqual(decoded.last?.threeBalls, [5, 2, 1])

        let restored = try XCTUnwrap(ThreeEightMatch.restore(
            id: after.id, start: 0, names: after.names, endTime: nil, finished: false,
            rules: after.rules, shots: decoded, number: 1, breaker: 0, chosenNext: nil,
            draws: after.draws, drawDelayMs: nil
        ))
        XCTAssertEqual(restored.shots.last?.threeBalls, [5, 2, 1])
        XCTAssertEqual(try restored.currentRack().scores, [3, 0, 0])
        XCTAssertEqual(try restored.undo().currentRack().scores, [0, 0, 0])
    }

    func testLegacyFiveBallActionWithoutThreeBallsRestoresCleanly() throws {
        let legacyJSON = Data(#"[{"timestamp":1,"actionType":"SCORE_CHANGE","team":"TEAM1","scoreChange":1,"rotationBreaker":"TEAM1","roundNumber":1,"team1Score":1,"team2Score":0,"team3Score":0,"threeBall":3,"threeShot":"POT"}]"#.utf8)
        let actions = try JSONDecoder().decode([ThreeAction].self, from: legacyJSON)
        XCTAssertNil(actions.first?.threeBalls)
        XCTAssertEqual(actions.first?.threeBall, 3)

        let draw = Array(1...15)
        let restored = try XCTUnwrap(ThreeEightMatch.restore(
            id: "legacy-five", start: 0, names: ["A", "B", "C"], endTime: nil, finished: false,
            rules: .standard, shots: actions, number: 1, breaker: 0, chosenNext: nil,
            draws: [draw], drawDelayMs: nil
        ))
        XCTAssertEqual(try restored.currentRack().scores, [1, 0, 0])
    }

    func testSuitFoulDeductionRange() throws {
        let m = ThreeEightMatch(id: "foul", start: 0, names: ["A", "B", "C"], rules: ThreeEightRules(five: false, randomGroups: false))
        for amount in -1...3 {
            let next = try m.shoot(kind: .foul, now: 1, foul: ThreeFoulOptions(deduct: amount))
            if (0...2).contains(amount) {
                XCTAssertEqual(try next.currentRack().scores, [-amount, 0, 0])
            } else {
                XCTAssertEqual(next, m)
            }
        }
    }

    func testFiveBallRandomRackFlow() throws {
        let draw = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]
        var match = ThreeEightMatch(id: "t1", start: 0, names: ["A", "B", "C"], rules: .standard, draws: [draw])
        for ball in 1...5 {
            match = try match.shoot(kind: .pot, now: Int64(ball), ball: ball)
            let shot = try XCTUnwrap(match.shots.last)
            XCTAssertEqual(shot.team, "TEAM1")
            XCTAssertEqual(shot.scoreChange, 1)
            XCTAssertEqual(shot.team1Score, ball)
            if ball == 1 {
                XCTAssertEqual(shot.threeGroup, nil, "random five-ball does not write threeGroup")
            }
        }
        let current = try match.currentRack()
        XCTAssertTrue(current.done)
        XCTAssertEqual(current.places, [0])
        XCTAssertEqual(current.points, [1, 0, 0])
        XCTAssertTrue(try match.between())
        XCTAssertEqual(try match.totals(), [1, 0, 0])
        XCTAssertEqual(try match.leaders(), [0])
        XCTAssertEqual(try match.nextBreaker(), 0)

        let next = try match.advance()
        XCTAssertEqual(next.number, 2)
        XCTAssertEqual(next.breaker, 0)
        XCTAssertEqual(next.draws?.count, 2)
        XCTAssertTrue(next.draws?.last.map(ThreeRack.validDraw) == true)

        let finished = try match.finish(now: 99)
        XCTAssertEqual(finished.end, 99)
        XCTAssertEqual(finished.winnerSeat, 0)

        let restored = ThreeEightMatch.restore(
            id: finished.id, start: 0, names: finished.names, endTime: 99, finished: true,
            rules: finished.rules, shots: finished.shots, number: 1, breaker: 0, chosenNext: nil,
            draws: finished.draws, drawDelayMs: nil
        )
        XCTAssertEqual(try restored?.totals(), [1, 0, 0])

        let undone = next.undo()
        XCTAssertEqual(undone.number, 1)
        XCTAssertEqual(undone.shots.count, 4)
        XCTAssertEqual(try undone.between(), false)
        XCTAssertEqual(try undone.currentRack().scores, [4, 0, 0])
    }

    func testFiveBallRankedAndReturnBall() throws {
        let draw = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]
        let rules = ThreeEightRules(five: true, randomGroups: true, playForSecond: true, firstPoints: 3, returnBall: true)
        var match = ThreeEightMatch(id: "t2", start: 0, names: ["A", "B", "C"], rules: rules, draws: [draw])
        for ball in 1...5 { match = try match.shoot(kind: .pot, now: 10, ball: ball) }
        XCTAssertEqual(try match.currentRack().active, 1)
        XCTAssertFalse(try match.currentRack().done)
        // seat1 fouls after sinking one ball -> returnBall deducts one
        match = try match.shoot(kind: .pot, seat: 1, now: 11, ball: 6)
        XCTAssertEqual(try match.currentRack().scores, [5, 1, 0])
        match = try match.shoot(kind: .foul, seat: 1, now: 12, ball: 6)
        let afterFoul = try match.currentRack()
        XCTAssertEqual(afterFoul.scores, [5, 0, 0])
        XCTAssertEqual(afterFoul.active, 2)
        for ball in 11...15 { match = try match.shoot(kind: .pot, seat: 2, now: 20, ball: ball) }
        let rack = try match.currentRack()
        XCTAssertTrue(rack.done)
        XCTAssertEqual(rack.places, [0, 2, 1])
        XCTAssertEqual(rack.points, [3, 0, 1])
        XCTAssertEqual(try match.totals(), [3, 0, 1])
    }

    func testSuitScoringSwitchAndClearanceBonus() throws {
        let rules = ThreeEightRules(five: false, randomGroups: false, runOutPoints: 5, nextRunOutPoints: 3, winnerBreaks: true)
        var match = ThreeEightMatch(id: "t3", start: 0, names: ["A", "B", "C"], rules: rules)
        XCTAssertTrue(try match.currentRack().needsSuit)
        match = try match.shoot(kind: .pot, group: 0, now: 1)
        XCTAssertEqual(try match.currentRack().scores, [1, 0, 0])
        XCTAssertEqual(try match.currentRack().groups, [0, nil, nil])
        // miss swaps turn and flips suit to the next active seat
        match = try match.shoot(kind: .miss, now: 2)
        XCTAssertEqual(try match.currentRack().active, 1)
        XCTAssertEqual(try match.currentRack().groups, [nil, 1, nil])
        // foul with freeSuit assigns new suit to next shooter
        match = try match.shoot(kind: .foul, now: 3, foul: ThreeFoulOptions(deduct: false, freeSuit: 0))
        let afterFoul = try match.currentRack()
        XCTAssertEqual(afterFoul.active, 2)
        XCTAssertEqual(afterFoul.groups, [nil, nil, 0])

        // new match: seat0 clears seven suit balls for the run-out bonus
        var clear = ThreeEightMatch(id: "t4", start: 0, names: ["A", "B", "C"], rules: rules)
        for index in 0..<7 { clear = try clear.shoot(kind: .pot, group: index == 0 ? 0 : nil, now: Int64(index)) }
        let rack = try clear.currentRack()
        XCTAssertEqual(rack.remainingSuitBalls, 0)
        XCTAssertEqual(rack.clearanceKind, "first")
        XCTAssertEqual(rack.clearanceBonus, 5)
        XCTAssertEqual(rack.suggestedBlackPoints, 2)
        clear = try clear.shoot(kind: .priorityEight, now: 20, clearance: 5)
        XCTAssertEqual(try clear.currentRack().scores, [14, 0, 0])
        XCTAssertTrue(try clear.currentRack().done)
        let shot = try XCTUnwrap(clear.shots.last)
        XCTAssertEqual(shot.scoreChange, 7)
        XCTAssertEqual(shot.threeClearanceKind, "first")
        XCTAssertTrue(try clear.between())
    }

    func testRestoreRejectsInconsistentShots() {
        let rules = ThreeEightRules(five: true, randomGroups: true)
        let draw = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]
        let shot = ThreeAction(
            timestamp: 1, actionType: "SCORE_CHANGE", team: "TEAM2", scoreChange: 1,
            rotationBreaker: "TEAM1", roundNumber: 1, team1Score: 0, team2Score: 1, team3Score: 0,
            threeBall: 6, threeShot: .pot
        )
        // breaker 0, so TEAM2 cannot shoot first without an intervening event
        let restored = ThreeEightMatch.restore(
            id: "bad", start: 0, names: ["A", "B", "C"], endTime: nil, finished: false,
            rules: rules, shots: [shot], number: 1, breaker: 0, chosenNext: nil, draws: [draw], drawDelayMs: nil
        )
        XCTAssertNil(restored)
    }

    func testUnplayedSuitAndHandoffDoNotCreateARackOrCountProgress() throws {
        let rules = ThreeEightRules(five: false, randomGroups: false)
        let base = ThreeEightMatch(id: "draft", start: 0, names: ["A", "B", "C"], rules: rules)
        let transferred = try base.shoot(kind: .transfer, seat: 1, now: 1)
        XCTAssertEqual(transferred.shots.count, 1)
        XCTAssertTrue(try transferred.racks().isEmpty)
        XCTAssertEqual(try transferred.totals(), [0, 0, 0])
        XCTAssertFalse(try transferred.between())
        XCTAssertNil(try transferred.finish(now: 2).end)
        XCTAssertNil(transferred.winnerSeat)

        let legacyChoice = ThreeAction(timestamp: 1, actionType: "SCORE_CHANGE", team: "TEAM1",
            scoreChange: 0, rotationBreaker: "TEAM1", roundNumber: 1, team1Score: 0, team2Score: 0, team3Score: 0,
            threeShot: .solids)
        let chosen = ThreeEightMatch(id: "legacy", start: 0, names: ["A", "B", "C"], rules: rules, shots: [legacyChoice])
        XCTAssertTrue(try chosen.racks().isEmpty)
        XCTAssertEqual(try chosen.totals(), [0, 0, 0])

        let played = try transferred.shoot(kind: .pot, group: 0, now: 3)
        XCTAssertEqual(try played.racks().count, 1)
        XCTAssertEqual(try played.totals(), [0, 1, 0])
    }
}
