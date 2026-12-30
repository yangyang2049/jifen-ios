import XCTest
@testable import ScoreCore

final class PoolDoublesTests: XCTestCase {
    private let rules = PairRules(
        names: ["A", "B", "C", "D"], byVisit: false, winnerBreak: false,
        target: 3, receiving: -1, bonus: 0
    )
    private let tracked = PairRules(
        names: ["A", "B", "C", "D"], trackBalls: true, callBlack: true,
        target: 3, receiving: -1, bonus: 0
    )

    private func who(_ m: PairMatch) -> Int { m.next[m.side] }

    private func detail(
        white: PairBallEvent = .onTable,
        black: PairBallEvent = .onTable,
        off: [Int] = [],
        foul: Bool = false,
        reasons: [String] = [],
        calledPocket: Bool? = nil,
        breakDecision: PairBreakDecision? = nil
    ) -> PairShotDetail {
        PairShotDetail(
            white: white, black: black, off: off, foul: foul,
            reasons: reasons, calledPocket: calledPocket, breakDecision: breakDecision
        )
    }

    /// Mirrors `verify` from HarmonyOS `scripts/test_pool_doubles_combinations.cjs`.
    private func verify(
        _ before: PairMatch,
        balls: [Int],
        facts: PairShotDetail,
        expected: PairDetailedOutcome,
        choice: Int = -1,
        label: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(PoolDoubles.detailedKind(before, balls: balls, detail: facts), expected, label, file: file, line: line)
        var match = before
        if expected == .pending || expected == .call {
            PoolDoubles.play(&match, kind: .foul, choice: choice, time: 500, balls: balls, detail: facts)
            XCTAssertEqual(match, before, label, file: file, line: line)
            return
        }
        guard case .kind(let expectedKind) = expected else {
            XCTFail("unexpected outcome \(expected)", file: file, line: line)
            return
        }
        PoolDoubles.play(&match, kind: expectedKind, choice: choice, time: 500, balls: balls, detail: facts)
        XCTAssertEqual(match.shots.count, before.shots.count + 1, label, file: file, line: line)
        guard let last = match.shots.last else { return }
        XCTAssertEqual(last.kind, expectedKind, label, file: file, line: line)
        XCTAssertEqual(last.detail?.off ?? [], facts.off, label, file: file, line: line)
        XCTAssertEqual(last.detail?.reasons ?? [], facts.reasons, label, file: file, line: line)
        if expectedKind == .win || expectedKind == .loss {
            let winner = expectedKind == .win ? before.side : 1 - before.side
            var scores = before.score
            scores[winner] += 1
            XCTAssertEqual(match.score, scores, label, file: file, line: line)
            if !match.done {
                XCTAssertEqual(match.rack, before.rack + 1, label, file: file, line: line)
                XCTAssertEqual(match.opening, true, label, file: file, line: line)
                XCTAssertEqual(match.solid, -1, label, file: file, line: line)
                XCTAssertEqual(match.potted, [], label, file: file, line: line)
                let nextSide = before.rules.winnerBreak ? winner : 1 - (before.breaker >> 1)
                XCTAssertEqual(match.side, nextSide, label, file: file, line: line)
            }
        } else if expectedKind == .rerack {
            XCTAssertEqual(match.opening, true, label, file: file, line: line)
            XCTAssertEqual(match.breaker, choice, label, file: file, line: line)
            XCTAssertEqual(match.warned, choice == before.breaker, label, file: file, line: line)
            XCTAssertEqual(match.potted, [], label, file: file, line: line)
        } else {
            let keep = expectedKind == .pot || expectedKind == .spot
            XCTAssertEqual(match.side, keep ? before.side : 1 - before.side, label, file: file, line: line)
            XCTAssertEqual(match.free, expectedKind == .foul || expectedKind == .accept, label, file: file, line: line)
            XCTAssertEqual(match.behind, before.opening && expectedKind == .foul, label, file: file, line: line)
            XCTAssertEqual(match.opening, false, label, file: file, line: line)
            XCTAssertEqual(match.potted, before.potted + balls + facts.off, label, file: file, line: line)
            XCTAssertEqual(match.score, before.score, label, file: file, line: line)
            let seat = before.next[before.side]
            XCTAssertEqual(
                match.next[before.side],
                before.rules.byVisit && keep ? seat : seat ^ 1,
                label, file: file, line: line
            )
        }
        XCTAssertEqual(
            PoolDoubles.replay(rules: match.rules, first: match.first, shots: Array(match.shots.dropLast())),
            before, label, file: file, line: line
        )
    }

    // MARK: - Foul reasons

    func testFoulReasonConstantsAndToggle() {
        XCTAssertEqual(PoolDoubles.foulResultReasons, ["noContact", "wrongFirst", "noRail"])
        XCTAssertEqual(PoolDoubles.foulActionReasons, ["doubleHit", "push", "touch", "moving", "feet", "frozen", "jumpShot"])
        XCTAssertEqual(PoolDoubles.foulMatchReasons, ["ballInHand", "turnOrder", "timeout", "other"])
        XCTAssertEqual(
            PoolDoubles.foulReasons,
            PoolDoubles.foulResultReasons + PoolDoubles.foulActionReasons + PoolDoubles.foulMatchReasons
        )
        XCTAssertEqual(Set(PoolDoubles.foulReasons).count, 14)

        let initial = ["noContact", "touch"]
        let draft = PoolDoubles.toggleFoulReason(initial, id: "wrongFirst")
        XCTAssertEqual(initial, ["noContact", "touch"])
        XCTAssertEqual(draft, ["touch", "wrongFirst"])
        XCTAssertEqual(PoolDoubles.toggleFoulReason(draft, id: "noContact"), ["touch", "noContact"])
        XCTAssertEqual(PoolDoubles.toggleFoulReason(draft, id: "touch"), ["wrongFirst"])
        XCTAssertEqual(PoolDoubles.toggleFoulReason(draft, id: "invalid"), draft)
        XCTAssertEqual(PoolDoubles.toggleFoulReason(["doubleHit", "push"], id: "doubleHit"), ["push"])
    }

    func testFoulReasonAvailability() {
        XCTAssertFalse(PoolDoubles.foulReasonAvailable(id: "noContact", hasObjectEvent: true, hasBallEvent: false))
        XCTAssertTrue(PoolDoubles.foulReasonAvailable(id: "noContact", hasObjectEvent: false, hasBallEvent: true))
        XCTAssertFalse(PoolDoubles.foulReasonAvailable(id: "noRail", hasObjectEvent: false, hasBallEvent: true))
        XCTAssertTrue(PoolDoubles.foulReasonAvailable(id: "noRail", hasObjectEvent: true, hasBallEvent: false))
        for id in ["wrongFirst", "doubleHit", "push", "touch", "moving", "feet", "frozen", "jumpShot",
                   "ballInHand", "turnOrder", "timeout", "other"] {
            XCTAssertTrue(PoolDoubles.foulReasonAvailable(id: id, hasObjectEvent: true, hasBallEvent: true), id)
        }
        XCTAssertFalse(PoolDoubles.foulReasonAvailable(id: "unknown", hasObjectEvent: false, hasBallEvent: false))
    }

    // MARK: - Start and turn order

    func testStartReceivingBonusClampingAndSeats() {
        var bonusRules = rules
        bonusRules.receiving = 1
        bonusRules.bonus = 5
        XCTAssertEqual(PoolDoubles.start(rules: bonusRules, first: 0).score, [0, 2])

        bonusRules.receiving = 0
        bonusRules.bonus = 9
        XCTAssertEqual(PoolDoubles.start(rules: bonusRules, first: 2).score, [2, 0])

        bonusRules.bonus = -3
        XCTAssertEqual(PoolDoubles.start(rules: bonusRules, first: 2).score, [0, 0])

        bonusRules.bonus = 100
        bonusRules.target = 1
        XCTAssertEqual(PoolDoubles.start(rules: bonusRules, first: 2).score, [0, 0])

        bonusRules.target = 7
        bonusRules.bonus = 3
        bonusRules.receiving = 2
        XCTAssertEqual(PoolDoubles.start(rules: bonusRules, first: 2).score, [0, 0])

        bonusRules.receiving = -1
        XCTAssertEqual(PoolDoubles.start(rules: bonusRules, first: 2).score, [0, 0])

        for first in 0...3 {
            let m = PoolDoubles.start(rules: rules, first: first)
            let side = first >> 1
            XCTAssertEqual(m.first, first)
            XCTAssertEqual(m.breaker, first)
            XCTAssertEqual(m.side, side)
            XCTAssertEqual(m.next[side], first)
            XCTAssertEqual(m.next[1 - side], (1 - side) * 2)
            XCTAssertEqual(m.score, [0, 0])
            XCTAssertEqual(m.rack, 1)
            XCTAssertEqual(m.stroke, 0)
            XCTAssertTrue(m.opening)
            XCTAssertFalse(m.warned)
            XCTAssertEqual(m.solid, -1)
            XCTAssertFalse(m.free)
            XCTAssertFalse(m.behind)
            XCTAssertFalse(m.done)
            XCTAssertEqual(m.potted, [])
            XCTAssertEqual(m.shots, [])
        }
    }

    func testTurnOrderAcrossByVisitWinnerBreakAndSeats() {
        for byVisit in [false, true] {
            for winnerBreak in [false, true] {
                for first in 0...3 {
                    var r = rules
                    r.byVisit = byVisit
                    r.winnerBreak = winnerBreak
                    var m = PoolDoubles.start(rules: r, first: first)
                    let side = first >> 1
                    XCTAssertEqual(who(m), first)
                    PoolDoubles.play(&m, kind: .pot)
                    XCTAssertEqual(who(m), byVisit ? first : first ^ 1)
                    XCTAssertEqual(m.solid, -1)
                    PoolDoubles.play(&m, kind: .stripe)
                    XCTAssertEqual(m.solid, 1 - side)
                    XCTAssertEqual(who(m), first)
                    PoolDoubles.play(&m, kind: .miss)
                    XCTAssertEqual(who(m), 2 * (1 - side))
                    PoolDoubles.play(&m, kind: .foul)
                    XCTAssertEqual(who(m), first ^ 1)
                    XCTAssertTrue(m.free)
                    let snapshot = m
                    let expected = winnerBreak ? side : 1 - side
                    XCTAssertEqual(PoolDoubles.nextBreakSide(m, won: side), expected)
                    PoolDoubles.play(&m, kind: .win, choice: expected * 2 + 1)
                    XCTAssertEqual(who(m), expected * 2 + 1)
                    XCTAssertFalse(m.free)
                    XCTAssertEqual(m.score[side], 1)
                    XCTAssertEqual(m.rack, 2)
                    XCTAssertEqual(m.solid, -1)
                    XCTAssertEqual(PoolDoubles.replay(rules: m.rules, first: first, shots: Array(m.shots.dropLast())), snapshot)
                }
            }
        }
    }

    func testOpeningKindsAcceptStayFoulSpot() {
        for kind in [PairKind.accept, .stay, .foul, .spot] {
            var m = PoolDoubles.start(rules: rules, first: 3)
            PoolDoubles.play(&m, kind: kind)
            XCTAssertEqual(m.shots.count, 1)
            XCTAssertEqual(who(m), kind == .spot ? 2 : 0, kind.rawValue)
            XCTAssertEqual(m.free, kind == .accept || kind == .foul, kind.rawValue)
            XCTAssertEqual(m.behind, kind == .foul, kind.rawValue)
            XCTAssertEqual(m.shots[0].behind, kind == .foul ? true : nil, kind.rawValue)
            PoolDoubles.play(&m, kind: .miss)
            XCTAssertFalse(m.free)
        }
    }

    func testReceivingRerackWarnLossAndDoneRejection() {
        var r = rules
        r.receiving = 1
        r.bonus = 5
        var m = PoolDoubles.start(rules: r, first: 0)
        XCTAssertEqual(m.score, [0, 2])
        PoolDoubles.play(&m, kind: .correct, choice: 1)
        PoolDoubles.play(&m, kind: .rerack, choice: 1)
        XCTAssertTrue(m.warned)
        XCTAssertEqual(m.breaker, 1)
        PoolDoubles.play(&m, kind: .loss)
        XCTAssertTrue(m.done)
        XCTAssertEqual(m.score, [0, 3])
        XCTAssertEqual(m.shots.count, 3)
        let done = m
        PoolDoubles.play(&m, kind: .miss)
        XCTAssertEqual(m, done)
        XCTAssertEqual(m.shots.count, 3)
        // Replay reproduces the finished match including the rejected tail.
        XCTAssertEqual(PoolDoubles.replay(rules: m.rules, first: m.first, shots: m.shots), m)
    }

    func testFoulKindsAndNextBreakSide() {
        for kind in PairKind.allCases {
            let expected = [PairKind.foul, .stay, .accept, .rerack, .loss].contains(kind)
            XCTAssertEqual(PoolDoubles.foul(kind: kind), expected, kind.rawValue)
        }
        var r = rules
        r.winnerBreak = false
        var m = PoolDoubles.start(rules: r, first: 2)
        XCTAssertEqual(PoolDoubles.nextBreakSide(m, won: 0), 0)
        XCTAssertEqual(PoolDoubles.nextBreakSide(m, won: 1), 0)
        r.winnerBreak = true
        m.rules = r
        XCTAssertEqual(PoolDoubles.nextBreakSide(m, won: 0), 0)
        XCTAssertEqual(PoolDoubles.nextBreakSide(m, won: 1), 1)
    }

    // MARK: - Group assignment and tracked balls

    func testBallKindAssignmentAndNumberedShots() {
        for byVisit in [true, false] {
            var r = rules
            r.byVisit = byVisit
            r.randomTeams = true
            r.trackBalls = true
            var m = PoolDoubles.start(rules: r, first: 0)
            func shot(_ balls: [Int], foul: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
                guard case .kind(let kind) = PoolDoubles.ballKind(m, balls: balls, foul: foul) else {
                    XCTFail("unexpected assign ballKind", file: file, line: line)
                    return
                }
                PoolDoubles.play(&m, kind: kind, time: Int64(m.stroke + 100), balls: balls)
            }
            shot([1, 9])
            XCTAssertEqual(m.solid, -1)
            XCTAssertEqual(who(m), byVisit ? 0 : 1)
            XCTAssertEqual(PoolDoubles.ballKind(m, balls: [2, 10], foul: false), .assign)
            PoolDoubles.play(&m, kind: .solid, choice: -1, time: 102, balls: [2, 10])
            XCTAssertEqual(m.solid, 0)
            let snapshot = m
            shot([3, 11])
            XCTAssertEqual(snapshot.potted, [1, 9, 2, 10])
            XCTAssertEqual(m.side, 0)
            XCTAssertEqual(m.stroke, 3)
            XCTAssertEqual(who(m), byVisit ? 0 : 1)
            for invalid in [[9], [4, 4], [8], [16], [0]] { shot(invalid) }
            XCTAssertEqual(m.stroke, 3)
            shot([12, 13])
            XCTAssertEqual(who(m), 2)
            XCTAssertFalse(m.free)
            XCTAssertEqual(m.shots[3].opponentOnly, true)
            XCTAssertEqual(m.shots[3].kind, .miss)
            let before = m
            shot([14, 4], foul: true)
            XCTAssertTrue(m.free)
            XCTAssertEqual(m.side, 0)
            XCTAssertEqual(m.score, [0, 0])
            XCTAssertEqual(PoolDoubles.replay(rules: m.rules, first: m.first, shots: Array(m.shots.dropLast())), before)
            XCTAssertEqual(PoolDoubles.replay(rules: m.rules, first: m.first, shots: m.shots), m)
            PoolDoubles.play(&m, kind: .win)
            XCTAssertEqual(m.potted, [])
            XCTAssertEqual(m.rack, 2)
            XCTAssertEqual(m.solid, -1)
            XCTAssertEqual(PoolDoubles.replay(rules: m.rules, first: m.first, shots: m.shots), m)
        }
    }

    func testBallKindRulesWithoutTrackedBalls() {
        var m = PoolDoubles.start(rules: rules, first: 0)
        XCTAssertEqual(PoolDoubles.ballKind(m, balls: [2], foul: true), .kind(.foul))
        XCTAssertEqual(PoolDoubles.ballKind(m, balls: [], foul: false), .kind(.pot)) // opening
        PoolDoubles.play(&m, kind: .miss)
        XCTAssertEqual(PoolDoubles.ballKind(m, balls: [2], foul: false), .kind(.solid))
        XCTAssertEqual(PoolDoubles.ballKind(m, balls: [10], foul: false), .kind(.stripe))
        XCTAssertEqual(PoolDoubles.ballKind(m, balls: [2, 10], foul: false), .assign)
        XCTAssertEqual(PoolDoubles.ballKind(m, balls: [], foul: true), .kind(.foul))
        m.solid = 0
        m.side = 0
        XCTAssertEqual(PoolDoubles.ballKind(m, balls: [2], foul: false), .kind(.pot))
        XCTAssertEqual(PoolDoubles.ballKind(m, balls: [10], foul: false), .kind(.miss))
        m.side = 1
        XCTAssertEqual(PoolDoubles.ballKind(m, balls: [2], foul: false), .kind(.miss))
        XCTAssertEqual(PoolDoubles.ballKind(m, balls: [10], foul: false), .kind(.pot))
    }

    func testGroupClearedTracksPottedNumbers() {
        var tracked = rules
        tracked.trackBalls = true
        var m = PoolDoubles.start(rules: tracked, first: 0)
        XCTAssertFalse(PoolDoubles.groupCleared(m))
        m.solid = 0
        m.potted = [1, 2, 3, 4, 5, 6]
        XCTAssertFalse(PoolDoubles.groupCleared(m))
        m.potted.append(7)
        XCTAssertTrue(PoolDoubles.groupCleared(m))
        m.side = 1
        m.potted = [9, 10, 11, 12, 13, 14]
        XCTAssertFalse(PoolDoubles.groupCleared(m))
        m.potted.append(15)
        XCTAssertTrue(PoolDoubles.groupCleared(m))
        // Side 1 owns solids.
        m.solid = 1
        m.side = 1
        m.potted = [1, 2, 3, 4, 5, 6, 8, 9]
        XCTAssertFalse(PoolDoubles.groupCleared(m))
        m.potted = [1, 2, 3, 4, 5, 6, 7]
        XCTAssertTrue(PoolDoubles.groupCleared(m))
        // Side 1 still owns solids, so shooter side 0 owns stripes instead.
        m.side = 0
        m.potted = [1, 2, 3, 4, 5, 6, 7]
        XCTAssertFalse(PoolDoubles.groupCleared(m))
        m.potted = [9, 10, 11, 12, 13, 14, 15]
        XCTAssertTrue(PoolDoubles.groupCleared(m))
    }

    // MARK: - Detailed kinds

    func testDetailedKindOpeningMatrix() {
        let table: [([Int], PairShotDetail, PairKind, [Int], Bool)] = [
            ([3, 10], detail(), .pot, [3, 10], false),
            ([3, 10], detail(white: .pocketed), .foul, [3, 10], true),
            ([3], detail(white: .offTable, off: [10]), .foul, [3, 10], true),
            ([3], detail(black: .pocketed), .spot, [3], false),
            ([3], detail(white: .pocketed, black: .pocketed), .foul, [3], true),
            ([3], detail(black: .pocketed, foul: true, breakDecision: .stay), .stay, [3], false),
            ([3], detail(black: .offTable), .foul, [3], true),
            ([], detail(foul: true, breakDecision: .accept), .accept, [], true)
        ]
        for (balls, facts, kind, down, free) in table {
            var m = PoolDoubles.start(rules: tracked, first: 0)
            XCTAssertEqual(PoolDoubles.detailedKind(m, balls: balls, detail: facts), .kind(kind))
            PoolDoubles.play(&m, kind: kind, choice: -1, time: 101, balls: balls, detail: facts)
            XCTAssertEqual(m.stroke, 1)
            XCTAssertFalse(m.opening)
            XCTAssertEqual(m.solid, -1)
            XCTAssertEqual(m.potted, down)
            XCTAssertEqual(m.free, free)
            XCTAssertEqual(m.shots.count, 1)
            XCTAssertEqual(
                PoolDoubles.replay(rules: m.rules, first: m.first, shots: Array(m.shots.dropLast())),
                PoolDoubles.start(rules: tracked, first: 0)
            )
            XCTAssertEqual(PoolDoubles.replay(rules: m.rules, first: m.first, shots: m.shots), m)
        }
        XCTAssertEqual(PoolDoubles.detailedKind(PoolDoubles.start(rules: tracked, first: 0), balls: [], detail: detail()), .pending)
    }

    func testDetailedKindBreakDecisionsAndWarn() {
        let opening = PoolDoubles.start(rules: tracked, first: 0)
        XCTAssertEqual(PoolDoubles.detailedKind(opening, balls: [], detail: detail(foul: true, breakDecision: .accept)), .kind(.accept))
        XCTAssertEqual(PoolDoubles.detailedKind(opening, balls: [], detail: detail(foul: true, breakDecision: .rerack)), .kind(.rerack))
        XCTAssertEqual(PoolDoubles.detailedKind(opening, balls: [], detail: detail(foul: true, breakDecision: .loss)), .pending)
        XCTAssertEqual(PoolDoubles.detailedKind(opening, balls: [1], detail: detail(foul: true, breakDecision: .accept)), .pending)
        XCTAssertEqual(PoolDoubles.detailedKind(opening, balls: [], detail: detail(white: .pocketed, breakDecision: .accept)), .pending)
        XCTAssertEqual(PoolDoubles.detailedKind(opening, balls: [], detail: detail(black: .pocketed, breakDecision: .rerack)), .pending)
        XCTAssertEqual(PoolDoubles.detailedKind(opening, balls: [], detail: detail(off: [2], breakDecision: .accept)), .pending)
        XCTAssertEqual(PoolDoubles.detailedKind(opening, balls: [], detail: detail(black: .pocketed, breakDecision: .stay)), .kind(.spot))
        XCTAssertEqual(
            PoolDoubles.detailedKind(opening, balls: [], detail: detail(white: .pocketed, black: .pocketed, foul: true, breakDecision: .stay)),
            .kind(.foul)
        )

        var dry = PoolDoubles.start(rules: tracked, first: 0)
        PoolDoubles.play(&dry, kind: .rerack, choice: 0, time: 101, balls: [], detail: detail(foul: true, breakDecision: .rerack))
        XCTAssertTrue(dry.warned)
        XCTAssertEqual(dry.breaker, 0)
        XCTAssertTrue(dry.opening)
        XCTAssertEqual(dry.potted, [])
        XCTAssertEqual(dry.stroke, 1)
        XCTAssertEqual(PoolDoubles.detailedKind(dry, balls: [], detail: detail(foul: true, breakDecision: .rerack)), .pending)
        XCTAssertEqual(PoolDoubles.detailedKind(dry, balls: [], detail: detail(foul: true, breakDecision: .accept)), .pending)
        XCTAssertEqual(PoolDoubles.detailedKind(dry, balls: [], detail: detail(foul: true, breakDecision: .loss)), .kind(.loss))
        XCTAssertEqual(PoolDoubles.detailedKind(dry, balls: [1], detail: detail(foul: true, breakDecision: .loss)), .pending)

        let before = dry
        PoolDoubles.play(&dry, kind: .foul, choice: 0, time: 200, balls: [], detail: detail(foul: true, breakDecision: .loss))
        XCTAssertEqual(dry, before)
        PoolDoubles.play(&dry, kind: .loss, choice: 2, time: 102, balls: [], detail: detail(foul: true, breakDecision: .loss))
        XCTAssertEqual(dry.score, [0, 1])
        XCTAssertEqual(dry.rack, 2)
        XCTAssertFalse(dry.warned)
        XCTAssertEqual(dry.breaker, 2)
        XCTAssertEqual(who(dry), 2)
        XCTAssertEqual(PoolDoubles.replay(rules: dry.rules, first: dry.first, shots: dry.shots), dry)

        // Re-rack handed to the other pair does not warn.
        var handed = PoolDoubles.start(rules: tracked, first: 1)
        PoolDoubles.play(&handed, kind: .rerack, choice: 2, time: 101, balls: [], detail: detail(foul: true, breakDecision: .rerack))
        XCTAssertFalse(handed.warned)
        XCTAssertEqual(handed.breaker, 2)
        XCTAssertEqual(handed.side, 1)
        XCTAssertEqual(who(handed), 2)
        XCTAssertEqual(PoolDoubles.replay(rules: handed.rules, first: handed.first, shots: handed.shots), handed)
    }

    func testCalledBlackEightOutcomes() {
        var casual = tracked
        casual.callBlack = false
        var m = PoolDoubles.start(rules: casual, first: 0)
        PoolDoubles.play(&m, kind: .pot, choice: -1, time: 101, balls: [1])
        PoolDoubles.play(&m, kind: .solid, choice: -1, time: 102, balls: [2, 3, 4, 5, 6, 7])
        XCTAssertEqual(m.solid, 0)
        XCTAssertEqual(PoolDoubles.detailedKind(m, balls: [], detail: detail(black: .pocketed)), .kind(.win))
        XCTAssertEqual(PoolDoubles.detailedKind(m, balls: [], detail: detail(black: .pocketed, calledPocket: false)), .kind(.win))

        var manualRules = rules
        manualRules.callBlack = true
        var manual = PoolDoubles.start(rules: manualRules, first: 0)
        PoolDoubles.play(&manual, kind: .miss)
        PoolDoubles.play(&manual, kind: .loss, choice: 2, time: 103, balls: [], detail: detail(black: .pocketed, calledPocket: false))
        XCTAssertEqual(manual.score, [1, 0])
        XCTAssertEqual(PoolDoubles.replay(rules: manual.rules, first: manual.first, shots: manual.shots), manual)

        let deciders: [(PairShotDetail, PairDetailedOutcome)] = [
            (detail(black: .pocketed), .call),
            (detail(black: .pocketed, calledPocket: true), .kind(.win)),
            (detail(black: .pocketed, calledPocket: false), .kind(.loss)),
            (detail(black: .offTable), .kind(.loss)),
            (detail(white: .pocketed, black: .pocketed), .kind(.loss))
        ]
        for (facts, expected) in deciders {
            var d = PoolDoubles.start(rules: tracked, first: 0)
            PoolDoubles.play(&d, kind: .pot, choice: -1, time: 101, balls: [1])
            PoolDoubles.play(&d, kind: .solid, choice: -1, time: 102, balls: [2, 3, 4, 5, 6, 7])
            XCTAssertEqual(PoolDoubles.detailedKind(d, balls: [], detail: facts), expected)
            if case .kind(let k) = expected {
                PoolDoubles.play(&d, kind: k, choice: -1, time: 103, balls: [], detail: facts)
                XCTAssertEqual(d.score, k == .win ? [1, 0] : [0, 1])
                XCTAssertEqual(PoolDoubles.replay(rules: d.rules, first: d.first, shots: d.shots), d)
            } else {
                let before = d
                PoolDoubles.play(&d, kind: .foul, choice: -1, time: 103, balls: [], detail: facts)
                XCTAssertEqual(d, before)
            }
        }
    }

    func testBlackEightLossWhenGroupUnclearedAndFoulPottedDedup() {
        var m = PoolDoubles.start(rules: tracked, first: 0)
        PoolDoubles.play(&m, kind: .pot, choice: -1, time: 101, balls: [1])
        PoolDoubles.play(&m, kind: .solid, choice: -1, time: 102, balls: [2])
        XCTAssertEqual(PoolDoubles.detailedKind(m, balls: [], detail: detail(black: .pocketed, calledPocket: true)), .kind(.loss))
        XCTAssertEqual(PoolDoubles.detailedKind(m, balls: [], detail: detail(black: .pocketed, calledPocket: true)), .kind(.loss))
        // Same ball listed both as potted and off-table is rejected (no duplicate accumulation).
        PoolDoubles.play(&m, kind: .foul, choice: -1, time: 103, balls: [3], detail: detail(off: [3]))
        XCTAssertEqual(m.stroke, 2)
        XCTAssertEqual(m.potted, [1, 2])
        PoolDoubles.play(&m, kind: .foul, choice: -1, time: 104, balls: [3], detail: detail(off: [4], reasons: ["wrongFirst"]))
        XCTAssertEqual(m.potted, [1, 2, 3, 4])
        XCTAssertTrue(m.free)
        XCTAssertEqual(m.shots.count, 3)
        XCTAssertEqual(PoolDoubles.replay(rules: m.rules, first: m.first, shots: m.shots), m)
    }

    func testInvalidDetailAndKindInputsAreRejected() {
        let opening = PoolDoubles.start(rules: tracked, first: 0)
        XCTAssertEqual(PoolDoubles.detailedKind(opening, balls: [], detail: detail(foul: true, reasons: ["bogus"])), .kind(.foul))

        var m = opening
        PoolDoubles.play(&m, kind: .foul, time: 1, balls: [], detail: detail(foul: true, reasons: ["bogus"]))
        XCTAssertEqual(m, opening)
        PoolDoubles.play(&m, kind: .foul, time: 1, balls: [], detail: detail(off: [8], foul: true))
        XCTAssertEqual(m, opening)
        PoolDoubles.play(&m, kind: .foul, time: 1, balls: [5], detail: detail(off: [5], foul: true))
        XCTAssertEqual(m, opening)
        PoolDoubles.play(&m, kind: .solid, time: 1)
        XCTAssertEqual(m, opening)
        PoolDoubles.play(&m, kind: .stripe, time: 1)
        XCTAssertEqual(m, opening)
        PoolDoubles.play(&m, kind: .win, time: 1)
        XCTAssertEqual(m, opening)
        PoolDoubles.play(&m, kind: .rerack, choice: 4, time: 1)
        XCTAssertEqual(m, opening)
        PoolDoubles.play(&m, kind: .correct, choice: -1, time: 1)
        XCTAssertEqual(m, opening)
        PoolDoubles.play(&m, kind: .correct, choice: 0, time: 1)
        XCTAssertEqual(m, opening)
        PoolDoubles.play(&m, kind: .miss, time: 1, balls: [3], detail: detail())
        XCTAssertEqual(m, opening)

        var untracked = PoolDoubles.start(rules: rules, first: 0)
        PoolDoubles.play(&untracked, kind: .foul, time: 1, balls: [3], detail: detail(foul: true))
        XCTAssertEqual(untracked, PoolDoubles.start(rules: rules, first: 0))

        var mid = PoolDoubles.start(rules: tracked, first: 0)
        PoolDoubles.play(&mid, kind: .miss)
        let midBefore = mid
        PoolDoubles.play(&mid, kind: .spot, time: 2)
        XCTAssertEqual(mid, midBefore)
        PoolDoubles.play(&mid, kind: .accept, time: 2)
        XCTAssertEqual(mid, midBefore)
        PoolDoubles.play(&mid, kind: .stay, time: 2)
        XCTAssertEqual(mid, midBefore)
        PoolDoubles.play(&mid, kind: .rerack, choice: 0, time: 2)
        XCTAssertEqual(mid, midBefore)
        // Once a group is resolved it can no longer be re-assigned.
        PoolDoubles.play(&mid, kind: .solid, time: 3, balls: [2])
        XCTAssertEqual(mid.solid, 1)
        let grouped = mid
        PoolDoubles.play(&mid, kind: .solid, time: 4, balls: [3])
        XCTAssertEqual(mid, grouped)
        PoolDoubles.play(&mid, kind: .stripe, time: 4, balls: [10])
        XCTAssertEqual(mid, grouped)
    }

    func testCorrectChangesShooterAndRerackValidation() {
        var m = PoolDoubles.start(rules: rules, first: 0)
        PoolDoubles.play(&m, kind: .correct, choice: 0)
        PoolDoubles.play(&m, kind: .correct, choice: 4)
        PoolDoubles.play(&m, kind: .correct, choice: -1)
        XCTAssertEqual(m.shots.count, 0)
        PoolDoubles.play(&m, kind: .correct, choice: 3)
        XCTAssertEqual(m.breaker, 3)
        XCTAssertEqual(m.side, 1)
        XCTAssertEqual(m.next, [0, 3])
        XCTAssertEqual(who(m), 3)
        XCTAssertEqual(m.stroke, 0)
        XCTAssertTrue(m.opening)
        XCTAssertEqual(m.shots.last?.choice, 3)

        var warned = PoolDoubles.start(rules: rules, first: 0)
        PoolDoubles.play(&warned, kind: .rerack, choice: 0)
        XCTAssertTrue(warned.warned)
        PoolDoubles.play(&warned, kind: .correct, choice: 1)
        XCTAssertFalse(warned.warned)
        XCTAssertEqual(warned.breaker, 1)
        XCTAssertEqual(who(warned), 1)

        PoolDoubles.play(&m, kind: .miss)
        XCTAssertEqual(m.stroke, 1)
        XCTAssertEqual(who(m), 0)
        let beforeCorrect = m
        PoolDoubles.play(&m, kind: .correct, choice: 0)
        XCTAssertEqual(m, beforeCorrect)
        PoolDoubles.play(&m, kind: .correct, choice: 3)
        XCTAssertEqual(m.stroke, 1)
        XCTAssertEqual(m.side, 1)
        XCTAssertEqual(who(m), 3)
        XCTAssertEqual(m.breaker, 3)
        XCTAssertEqual(PoolDoubles.replay(rules: m.rules, first: m.first, shots: m.shots), m)
    }

    func testReplayUndoAcrossRerackCorrectAndRacks() {
        for byVisit in [false, true] {
            var r = rules
            r.target = 9
            r.byVisit = byVisit
            var game = PoolDoubles.start(rules: r, first: 1)
            PoolDoubles.play(&game, kind: .rerack, choice: 2)
            PoolDoubles.play(&game, kind: .foul)
            PoolDoubles.play(&game, kind: .correct, choice: 1)
            PoolDoubles.play(&game, kind: .solid)
            PoolDoubles.play(&game, kind: .blackMiss)
            XCTAssertEqual(who(game), 3)
            XCTAssertEqual(game.solid, 0)
            PoolDoubles.play(&game, kind: .loss, choice: 1)
            XCTAssertEqual(game.breaker, 1)
            XCTAssertEqual(game.rack, 2)
            XCTAssertEqual(game.score, [1, 0])
            XCTAssertEqual(PoolDoubles.replay(rules: game.rules, first: game.first, shots: game.shots), game)
            let beforeLoss = PoolDoubles.replay(rules: game.rules, first: game.first, shots: Array(game.shots.dropLast()))
            XCTAssertEqual(beforeLoss.rack, 1)
            XCTAssertEqual(who(beforeLoss), 3)
            XCTAssertEqual(beforeLoss.score, [0, 0])
            XCTAssertEqual(beforeLoss.shots.count, game.shots.count - 1)
            let kinds: [PairKind] = [.pot, .miss, .safe, .foul, .blackMiss]
            for i in 0..<160 {
                let beforeShot = game
                PoolDoubles.play(&game, kind: kinds[i % 5])
                XCTAssertEqual(
                    PoolDoubles.replay(rules: game.rules, first: game.first, shots: Array(game.shots.dropLast())),
                    beforeShot
                )
                if i % 20 == 0 {
                    XCTAssertEqual(PoolDoubles.replay(rules: game.rules, first: game.first, shots: game.shots), game)
                }
            }
        }
    }

    func testGroupClearedHandoverBlackStageLoop() {
        for byVisit in [false, true] {
            for first in 0...3 {
                for low in [1, 9] {
                    let team = first >> 1
                    let own = (0..<7).map { low + $0 }
                    let other = own.map { low == 1 ? $0 + 8 : $0 - 8 }
                    var r = rules
                    r.trackBalls = true
                    r.byVisit = byVisit
                    var m = PoolDoubles.start(rules: r, first: first)
                    func play(_ kind: PairKind, _ balls: [Int] = [], _ choice: Int = -1, line: UInt = #line) {
                        let before = m
                        PoolDoubles.play(&m, kind: kind, choice: choice, time: Int64(101 + before.shots.count), balls: balls)
                        XCTAssertEqual(m.shots.count, before.shots.count + 1, "\(kind)", line: line)
                        XCTAssertEqual(PoolDoubles.replay(rules: m.rules, first: first, shots: Array(m.shots.dropLast())), before, line: line)
                    }
                    func check(_ side: Int, _ ready: Bool, line: UInt = #line) {
                        XCTAssertEqual(m.side, side, line: line)
                        XCTAssertEqual(who(m) >> 1, side, line: line)
                        XCTAssertEqual(
                            PoolDoubles.detailedKind(m, balls: [], detail: detail(black: .pocketed)),
                            ready ? .kind(.win) : .kind(.loss), line: line
                        )
                    }
                    play(.pot, Array(own.prefix(1)))
                    play(low == 1 ? .solid : .stripe, Array(own.dropFirst()))
                    check(team, true)
                    for kind in [PairKind.miss, .miss, .blackMiss, .safe, .foul, .miss] {
                        let next = 1 - m.side
                        play(kind)
                        check(next, next == team)
                        XCTAssertEqual(m.potted, own)
                    }
                    play(.correct, [], (1 - team) * 2)
                    check(1 - team, false)
                    play(.pot, Array(other.prefix(6)))
                    check(1 - team, false)
                    play(.miss)
                    check(team, true)
                    play(.miss)
                    check(1 - team, false)
                    play(.pot, Array(other.suffix(1)))
                    check(1 - team, true)
                    play(.miss)
                    check(team, true)
                    play(.win)
                    XCTAssertEqual(m.potted, [])
                    XCTAssertEqual(m.solid, -1)
                }
            }
        }
    }

    // MARK: - Codable / archive compatibility

    func testCodableUsesHarmonyOSKeysAndLegacyDecoding() throws {
        let r = PairRules(
            names: ["A", "B", "C", "D"], randomTeams: true, trackBalls: true, callBlack: true,
            byVisit: true, winnerBreak: true, target: 7, receiving: 1, bonus: 6
        )
        var m = PoolDoubles.start(rules: r, first: 3)
        PoolDoubles.play(&m, kind: .pot, choice: -1, time: 1_766_300_000_123, balls: [1])
        PoolDoubles.play(&m, kind: .miss, choice: -1, time: 1_766_300_001_456)
        PoolDoubles.play(
            &m, kind: .foul, choice: -1, time: 1_766_300_002_000, balls: [2],
            detail: detail(white: .pocketed, off: [10], reasons: ["wrongFirst"], calledPocket: false, breakDecision: nil)
        )
        let data = try JSONEncoder().encode(m)
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(obj.keys), [
            "rules", "first", "breaker", "side", "next", "score", "rack", "stroke", "opening", "warned",
            "solid", "free", "behind", "done", "sideChanges", "potted",
            "handicapRemoved", "frontHandicapDone", "backHandicapDone", "lastBackHandicapBalls", "shots"
        ])
        let rulesObj = try XCTUnwrap(obj["rules"] as? [String: Any])
        XCTAssertEqual(Set(rulesObj.keys), [
            "names", "randomTeams", "trackBalls", "callBlack", "byVisit", "winnerBreak", "target", "receiving", "bonus"
        ])
        let shots = try XCTUnwrap(obj["shots"] as? [[String: Any]])
        XCTAssertEqual(shots.count, 3)
        XCTAssertEqual(shots[0]["kind"] as? String, "pot")
        XCTAssertEqual((shots[0]["time"] as? NSNumber)?.int64Value, 1_766_300_000_123)
        XCTAssertEqual(shots[0]["balls"] as? [Int], [1])
        XCTAssertEqual(Set(shots[1].keys), ["kind", "seat", "rack", "stroke", "time", "choice"])
        XCTAssertEqual(Set(shots[2].keys), ["kind", "seat", "rack", "stroke", "time", "choice", "balls", "detail"])
        let detailObj = try XCTUnwrap(shots[2]["detail"] as? [String: Any])
        XCTAssertEqual(Set(detailObj.keys), ["white", "black", "off", "foul", "reasons", "calledPocket"])
        XCTAssertEqual(detailObj["white"] as? Int, 1)
        XCTAssertEqual(detailObj["off"] as? [Int], [10])
        XCTAssertEqual(detailObj["calledPocket"] as? Bool, false)
        XCTAssertEqual(try JSONDecoder().decode(PairMatch.self, from: data), m)

        // Every PairKind raw value matches the TS union.
        XCTAssertEqual(PairKind.allCases.map(\.rawValue), [
            "pot", "solid", "stripe", "miss", "safe", "foul", "spot", "stay",
            "accept", "rerack", "win", "loss", "correct", "blackMiss", "handicap", "remaining"
        ])
        XCTAssertEqual(PairBallEvent.onTable.rawValue, 0)
        XCTAssertEqual(PairBallEvent.pocketed.rawValue, 1)
        XCTAssertEqual(PairBallEvent.offTable.rawValue, 2)
        XCTAssertEqual(PairBreakDecision.allCases.map(\.rawValue), ["stay", "accept", "rerack", "loss"])

        // First-version rules JSON omits randomTeams/trackBalls/callBlack.
        let legacyRules = #"{"names":["A","B","C","D"],"byVisit":false,"winnerBreak":false,"target":3,"receiving":-1,"bonus":0}"#
        let decodedRules = try JSONDecoder().decode(PairRules.self, from: Data(legacyRules.utf8))
        XCTAssertEqual(decodedRules, rules)
        let legacyMatch = """
        {"rules":{"names":["A","B","C","D"],"byVisit":false,"winnerBreak":false,"target":3,"receiving":-1,"bonus":0},\
        "first":1,"breaker":1,"side":0,"next":[1,2],"score":[0,0],"rack":1,"stroke":1,"opening":true,"warned":false,\
        "solid":-1,"free":true,"behind":true,"done":false,"potted":[],\
        "shots":[{"kind":"foul","seat":1,"rack":1,"stroke":1,"time":1000,"choice":-1}]}
        """
        let legacy = try JSONDecoder().decode(PairMatch.self, from: Data(legacyMatch.utf8))
        XCTAssertEqual(legacy.shots.count, 1)
        XCTAssertNil(legacy.shots[0].behind)
        let replayed = PoolDoubles.replay(rules: legacy.rules, first: legacy.first, shots: legacy.shots)
        XCTAssertEqual(replayed.behind, true)
        XCTAssertTrue(replayed.free)
        XCTAssertEqual(replayed.side, 1)
        XCTAssertEqual(replayed.next, [0, 2])
        XCTAssertEqual(replayed.shots[0].behind, true)
    }

    func testDefaultInitMatchesHarmonyOSDefaultRules() throws {
        let r = PairRules()
        XCTAssertEqual(r.names, ["", "", "", ""])
        XCTAssertFalse(r.randomTeams)
        XCTAssertFalse(r.trackBalls)
        XCTAssertFalse(r.callBlack)
        XCTAssertFalse(r.byVisit)
        XCTAssertFalse(r.winnerBreak)
        XCTAssertEqual(r.target, 1)
        XCTAssertEqual(r.receiving, -1)
        XCTAssertEqual(r.bonus, 0)
        let m = PoolDoubles.start(rules: r, first: 2)
        XCTAssertEqual(m.score, [0, 0])
        XCTAssertEqual(m.side, 1)
        XCTAssertEqual(m.next, [0, 2])
        let decoded = try JSONDecoder().decode(PairMatch.self, from: JSONEncoder().encode(m))
        XCTAssertEqual(decoded, m)
        XCTAssertEqual(PoolDoubles.copy(m), m)
    }

    // MARK: - Exhaustive combination matrix (mirrors test_pool_doubles_combinations.cjs)

    func testCombinationMatrixMatchesHarmonyOS() {
        let base = PairRules(
            names: ["A", "B", "C", "D"], trackBalls: true, target: 3, receiving: -1, bonus: 0
        )
        let events: [PairBallEvent] = [.onTable, .pocketed, .offTable]
        for byVisit in [false, true] {
            for winnerBreak in [false, true] {
                for first in 0...3 {
                    for callBlack in [false, true] {
                        var r = base
                        r.byVisit = byVisit
                        r.winnerBreak = winnerBreak
                        r.callBlack = callBlack
                        let opening = PoolDoubles.start(rules: r, first: first)
                        let tag = "byVisit=\(byVisit) winnerBreak=\(winnerBreak) first=\(first) callBlack=\(callBlack)"

                        // Opening break combinations.
                        for balls in [[], [1], [9], [1, 9]] {
                            for off in [[], [2], [10], [2, 10]] {
                                for white in events {
                                    for black in events {
                                        for foul in [false, true] {
                                            let isFoul = foul || white != .onTable || black == .offTable || !off.isEmpty
                                            let expected: PairDetailedOutcome = isFoul
                                                ? .kind(.foul)
                                                : black == .pocketed ? .kind(.spot) : balls.isEmpty ? .pending : .kind(.pot)
                                            let facts = detail(white: white, black: black, off: off, foul: foul)
                                            verify(opening, balls: balls, facts: facts, expected: expected, label: tag)
                                            if black == .pocketed && isFoul {
                                                let stayFacts = detail(
                                                    white: white, black: black, off: off, foul: foul, breakDecision: .stay
                                                )
                                                verify(
                                                    opening, balls: balls, facts: stayFacts,
                                                    expected: white == .onTable ? .kind(.stay) : .kind(.foul), label: tag
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        for reason in ["noContact", "wrongFirst", "noRail", "doubleHit", "push", "touch"] {
                            verify(opening, balls: [], facts: detail(foul: true, reasons: [reason]), expected: .kind(.foul), label: tag)
                        }
                        verify(opening, balls: [], facts: detail(foul: true, breakDecision: .accept), expected: .kind(.accept), label: tag)
                        for seat in [first, (1 - (first >> 1)) * 2, (1 - (first >> 1)) * 2 + 1] {
                            verify(
                                opening, balls: [], facts: detail(foul: true, breakDecision: .rerack),
                                expected: .kind(.rerack), choice: seat, label: tag
                            )
                        }
                        var warned = opening
                        PoolDoubles.play(
                            &warned, kind: .rerack, choice: first, time: 100, balls: [],
                            detail: detail(foul: true, breakDecision: .rerack)
                        )
                        verify(warned, balls: [], facts: detail(foul: true, breakDecision: .loss), expected: .kind(.loss), label: tag)
                        verify(warned, balls: [1], facts: detail(foul: true, breakDecision: .loss), expected: .pending, label: tag)

                        // Grouped and black-eight combinations.
                        for solid in [true, false] {
                            let own = solid ? [1, 2, 3, 4, 5, 6, 7] : [9, 10, 11, 12, 13, 14, 15]
                            let theirs = solid ? [9, 10, 11, 12, 13, 14, 15] : [1, 2, 3, 4, 5, 6, 7]
                            var grouped = opening
                            PoolDoubles.play(&grouped, kind: .pot, choice: -1, time: 100, balls: [own[0]])
                            PoolDoubles.play(&grouped, kind: solid ? .solid : .stripe, choice: -1, time: 200, balls: [own[1]])
                            for balls in [[], [own[2]], [theirs[0]], [own[2], theirs[0]], [own[2], own[3], theirs[0]]] {
                                for off in [[], [own[4]], [theirs[1]], [own[4], theirs[1]]] {
                                    for white in events {
                                        for reasons in [[], ["wrongFirst"], ["doubleHit", "push"]] {
                                            let foul = white != .onTable || !off.isEmpty || !reasons.isEmpty
                                            let expected: PairDetailedOutcome = foul
                                                ? .kind(.foul)
                                                : balls.isEmpty ? .pending
                                                    : balls.contains(where: { own.contains($0) }) ? .kind(.pot) : .kind(.miss)
                                            verify(
                                                grouped, balls: balls,
                                                facts: detail(white: white, off: off, reasons: reasons),
                                                expected: expected, label: tag
                                            )
                                        }
                                    }
                                }
                            }
                            var cleared = grouped
                            PoolDoubles.play(&cleared, kind: .pot, choice: -1, time: 300, balls: Array(own.dropFirst(2)))
                            let cases: [(PairMatch, Bool, [Int])] = [
                                (grouped, false, []), (grouped, false, Array(own.dropFirst(2))), (cleared, true, [])
                            ]
                            for (match, isCleared, balls) in cases {
                                for black in [PairBallEvent.pocketed, .offTable] {
                                    for white in events {
                                        for off in [[], [theirs[0]]] {
                                            for foul in [false, true] {
                                                for calledPocket in [nil, false, true] as [Bool?] {
                                                    let loses = !isCleared || black == .offTable || white != .onTable
                                                        || !off.isEmpty || foul || (callBlack && calledPocket == false)
                                                    let expected: PairDetailedOutcome = loses
                                                        ? .kind(.loss)
                                                        : (callBlack && calledPocket == nil ? .call : .kind(.win))
                                                    verify(
                                                        match, balls: balls,
                                                        facts: detail(
                                                            white: white, black: black, off: off, foul: foul,
                                                            calledPocket: calledPocket
                                                        ),
                                                        expected: expected, label: tag
                                                    )
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            verify(cleared, balls: [], facts: detail(white: .pocketed), expected: .kind(.foul), label: tag)
                            verify(cleared, balls: [], facts: detail(white: .offTable), expected: .kind(.foul), label: tag)
                            verify(cleared, balls: [], facts: detail(foul: true), expected: .kind(.foul), label: tag)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Simple mode remaining balls auto-estimation & manual adjustment

    func testSimpleModeRemainingBallsEstimateAdjustAndReplay() {
        var m = PoolDoubles.start(rules: rules, first: 0)
        XCTAssertNil(m.remaining)
        XCTAssertFalse(PoolDoubles.groupCleared(m))

        // Manual adjustment before group assignment is ignored.
        PoolDoubles.setRemaining(&m, side: 0, count: 5, time: 100)
        XCTAssertEqual(m.shots.count, 0)
        XCTAssertNil(m.remaining)

        // Direct play(.remaining) is also ignored.
        PoolDoubles.play(&m, kind: .remaining, choice: 5, time: 101)
        XCTAssertEqual(m.shots.count, 0)

        // Break pot does not initialize remaining yet.
        PoolDoubles.play(&m, kind: .pot, time: 110)
        XCTAssertNil(m.remaining)

        // Group assignment initializes [7, 7] and counts the assigning shot (-1 for shooter's side).
        PoolDoubles.play(&m, kind: .solid, time: 120)
        XCTAssertEqual(m.remaining, [6, 7])
        XCTAssertFalse(PoolDoubles.groupCleared(m))

        // Further pots decrement and floor at 0.
        for i in 0..<8 {
            PoolDoubles.play(&m, kind: .pot, time: Int64(130 + i))
        }
        XCTAssertEqual(m.remaining, [0, 7])
        XCTAssertTrue(PoolDoubles.groupCleared(m))
        XCTAssertFalse(PoolDoubles.groupCleared(m, side: 1))

        // Manual correction records a non-stroke team entry without changing turn or stroke count.
        let strokeBefore = m.stroke
        let sideBefore = m.side
        let nextBefore = m.next
        PoolDoubles.setRemaining(&m, side: 0, count: 2, time: 200)
        XCTAssertEqual(m.remaining, [2, 7])
        XCTAssertEqual(m.stroke, strokeBefore)
        XCTAssertEqual(m.side, sideBefore)
        XCTAssertEqual(m.next, nextBefore)
        XCTAssertFalse(PoolDoubles.groupCleared(m))
        XCTAssertEqual(m.shots.last?.kind, .remaining)
        XCTAssertEqual(m.shots.last?.seat, 0)
        XCTAssertEqual(m.shots.last?.choice, 2)

        // Redundant or out-of-range manual adjustments are ignored.
        let countBefore = m.shots.count
        PoolDoubles.setRemaining(&m, side: 0, count: 2, time: 201)
        PoolDoubles.setRemaining(&m, side: 0, count: -1, time: 202)
        PoolDoubles.setRemaining(&m, side: 0, count: 8, time: 203)
        PoolDoubles.setRemaining(&m, side: 2, count: 3, time: 204)
        XCTAssertEqual(m.shots.count, countBefore)

        // Adjust blue side to 0 and verify replay & undo fidelity.
        PoolDoubles.setRemaining(&m, side: 1, count: 0, time: 210)
        XCTAssertEqual(m.remaining, [2, 0])
        XCTAssertTrue(PoolDoubles.groupCleared(m, side: 1))
        XCTAssertEqual(PoolDoubles.replay(rules: rules, first: 0, shots: m.shots), m)

        let undone = PoolDoubles.replay(rules: rules, first: 0, shots: Array(m.shots.dropLast()))
        XCTAssertEqual(undone.remaining, [2, 7])

        // Winning the rack resets remaining to nil for the next rack.
        PoolDoubles.play(&m, kind: .win, choice: 2, time: 220)
        XCTAssertEqual(m.rack, 2)
        XCTAssertNil(m.remaining)
        XCTAssertFalse(PoolDoubles.groupCleared(m))
        XCTAssertEqual(PoolDoubles.replay(rules: rules, first: 0, shots: m.shots), m)
    }

    func testTrackBallsModeNeverInitializesRemaining() {
        var tracked = rules
        tracked.trackBalls = true
        var m = PoolDoubles.start(rules: tracked, first: 0)
        PoolDoubles.play(&m, kind: .pot, time: 100, balls: [1])
        PoolDoubles.play(&m, kind: .solid, time: 110, balls: [2])
        XCTAssertNil(m.remaining)
        PoolDoubles.setRemaining(&m, side: 0, count: 3, time: 120)
        XCTAssertNil(m.remaining)
    }

    // MARK: - Break & Run / Table Run independent multipliers

    func testRewardVisibilityUsesSettingsAndPreservesZeroValues() {
        var r = rules
        XCTAssertFalse(PoolDoubles.showsRewardPoints(r))
        r.breakRunMultiplier = 2
        XCTAssertTrue(PoolDoubles.showsRewardPoints(r)) // Legacy rules without a switch.
        r.clearanceBonusEnabled = false
        r.normalWinPoints = 1
        XCTAssertFalse(PoolDoubles.showsRewardPoints(r))
        r.clearanceBonusEnabled = true
        r.normalWinPoints = 0
        r.breakRunMultiplier = 0
        r.tableRunMultiplier = 0
        XCTAssertTrue(PoolDoubles.hasClearanceBonus(r))
        XCTAssertFalse(PoolDoubles.showsRewardPoints(r))
        r.tableRunMultiplier = 1.5
        XCTAssertTrue(PoolDoubles.showsRewardPoints(r))
        r.tableRunMultiplier = 0
        r.breakRunMultiplier = 0.1
        XCTAssertTrue(PoolDoubles.showsRewardPoints(r))
        r.breakRunMultiplier = 0
        r.normalWinPoints = 1
        XCTAssertTrue(PoolDoubles.showsRewardPoints(r))
    }

    func testZeroRewardsSurviveResumeAndStillWinRacks() throws {
        XCTAssertEqual(PoolDoubles.pointInput("0"), "0")
        for singles in [false, true] {
            for br in [2.0, 0.0] {
                var r = rules
                r.singles = singles
                r.target = 3
                r.winnerBreak = true
                r.normalWinPoints = 0
                r.breakRunMultiplier = br
                r.tableRunMultiplier = br / 2
                r.clearanceBonusEnabled = true
                var m = PoolDoubles.start(rules: r, first: 0)
                func shoot(_ kinds: PairKind...) {
                    for kind in kinds { PoolDoubles.play(&m, kind: kind, time: 100) }
                }
                shoot(.pot, .solid, .win)
                shoot(.miss, .miss, .miss, .solid, .win)
                shoot(.miss, .stripe, .win)
                XCTAssertFalse(m.done)
                XCTAssertEqual(m.score, [2, 1])
                m = try JSONDecoder().decode(PairMatch.self, from: JSONEncoder().encode(m))
                XCTAssertEqual(m.rules, r)
                XCTAssertEqual(PoolDoubles.Settlement(rules: m.rules, shots: m.shots).points, [br + br / 2, 0])
                shoot(.miss, .miss, .solid, .win)
                XCTAssertTrue(m.done)
                XCTAssertEqual(m.score, [3, 1])
                XCTAssertEqual(m.shots.last?.points, 0)
                let totals = PoolDoubles.Settlement(rules: m.rules, shots: m.shots)
                XCTAssertEqual(totals.points, [br + br / 2, 0])
                XCTAssertEqual(totals.breakRuns, [1, 0])
                XCTAssertEqual(totals.tableRuns, [1, 0])
            }
        }
    }

    func testCustomPointsNeverDecideTheRace() throws {
        XCTAssertEqual(PoolDoubles.pointInput("1,7"), "1.7")
        XCTAssertEqual(PoolDoubles.pointInput("١٫٧"), "1.7")
        XCTAssertNil(PoolDoubles.pointInput("-3"))
        XCTAssertNil(PoolDoubles.pointInput("1.25"))
        for singles in [false, true] {
            var r = rules
            r.singles = singles
            r.target = 3
            r.winnerBreak = true
            r.normalWinPoints = 1.2
            r.breakRunMultiplier = 2.5
            r.tableRunMultiplier = 1.7
            r.clearanceBonusEnabled = true
            var m = PoolDoubles.start(rules: r, first: 0)
            func shoot(_ kinds: PairKind...) {
                for kind in kinds { PoolDoubles.play(&m, kind: kind, time: 100) }
            }
            shoot(.pot, .solid, .win)
            shoot(.miss, .miss, .miss, .solid, .win)
            shoot(.miss, .stripe, .win)
            XCTAssertEqual(m.score, [2, 1])
            XCTAssertFalse(m.done)
            XCTAssertEqual(PoolDoubles.Settlement(rules: r, shots: m.shots).points, [4.2, 1.2])
            let saved = try JSONEncoder().encode(m)
            XCTAssertEqual(try JSONDecoder().decode(PairMatch.self, from: saved), m)
            shoot(.miss, .miss, .solid, .win)
            XCTAssertTrue(m.done)
            XCTAssertEqual(m.score, [3, 1])
            let totals = PoolDoubles.Settlement(rules: r, shots: m.shots)
            XCTAssertEqual(totals.points, [5.4, 1.2])
            XCTAssertEqual(totals.breakRuns, [1, 0])
            XCTAssertEqual(totals.tableRuns, [1, 0])
            let undone = PoolDoubles.replay(rules: r, first: 0, shots: Array(m.shots.dropLast()))
            XCTAssertEqual(undone.score, [2, 1])
            XCTAssertEqual(PoolDoubles.Settlement(rules: r, shots: undone.shots).points, [4.2, 1.2])
            r.clearanceBonusEnabled = false
            XCTAssertEqual(PoolDoubles.Settlement(rules: r, shots: m.shots).points, [3, 1])
        }
    }

    func testClearanceMultipliersBreakRunTableRunAndRegularWin() throws {
        var r = rules
        r.target = 4
        r.breakRunMultiplier = 3
        r.tableRunMultiplier = 2
        XCTAssertTrue(PoolDoubles.hasClearanceBonus(r))
        XCTAssertEqual(PoolDoubles.clearancePoints(r, clearance: .breakRun), 3)
        XCTAssertEqual(PoolDoubles.clearancePoints(r, clearance: .tableRun), 2)
        XCTAssertEqual(PoolDoubles.clearancePoints(r, clearance: nil), 1)
        XCTAssertEqual(PoolDoubles.rewardValue(nil), 1)
        XCTAssertEqual(PoolDoubles.rewardValue(1), 1)
        XCTAssertEqual(PoolDoubles.rewardValue(2), 2)
        XCTAssertEqual(PoolDoubles.rewardValue(3), 3)
        XCTAssertEqual(PoolDoubles.rewardValue(2.55), 1)

        // Rack 1: Break & Run (+3), unaffected by manual remaining adjustment.
        var m = PoolDoubles.start(rules: r, first: 0)
        XCTAssertNil(PoolDoubles.winClearance(m))
        PoolDoubles.play(&m, kind: .pot, time: 100)
        XCTAssertNil(PoolDoubles.winClearance(m))
        PoolDoubles.play(&m, kind: .solid, time: 110)
        XCTAssertEqual(PoolDoubles.winClearance(m), .breakRun)
        PoolDoubles.setRemaining(&m, side: 0, count: 0, time: 120)
        XCTAssertEqual(PoolDoubles.winClearance(m), .breakRun)
        PoolDoubles.play(&m, kind: .win, choice: 2, time: 130)
        XCTAssertEqual(m.score, [1, 0])
        XCTAssertEqual(m.shots.last?.clearance, .breakRun)
        XCTAssertEqual(m.shots.last?.points, 3)
        XCTAssertEqual(m.sideChanges, 0)
        XCTAssertEqual(m.rack, 2)

        // Rack 2: Breaker (blue, seat 2) misses; red runs out -> Table Run (+2).
        PoolDoubles.play(&m, kind: .miss, time: 200)
        XCTAssertEqual(m.sideChanges, 1)
        PoolDoubles.play(&m, kind: .stripe, time: 210)
        XCTAssertEqual(PoolDoubles.winClearance(m), .tableRun)
        PoolDoubles.play(&m, kind: .win, choice: 0, time: 220)
        XCTAssertEqual(m.score, [2, 0])
        XCTAssertEqual(m.shots.last?.clearance, .tableRun)
        XCTAssertEqual(m.shots.last?.points, 2)

        // Rack 3: Two side changes -> regular win (+1, clearance nil).
        PoolDoubles.play(&m, kind: .miss, time: 300)
        PoolDoubles.play(&m, kind: .miss, time: 310)
        XCTAssertEqual(m.sideChanges, 2)
        PoolDoubles.play(&m, kind: .solid, time: 320)
        XCTAssertNil(PoolDoubles.winClearance(m))
        PoolDoubles.play(&m, kind: .win, choice: 2, time: 330)
        XCTAssertEqual(m.score, [3, 0])
        XCTAssertNil(m.shots.last?.clearance)
        XCTAssertNil(m.shots.last?.points)

        // Rack 4: Blue (breaker, seat 2) clears for Break & Run (+3 -> score [3, 1], match continues).
        PoolDoubles.play(&m, kind: .pot, time: 400)
        PoolDoubles.play(&m, kind: .solid, time: 410)
        PoolDoubles.play(&m, kind: .win, choice: 0, time: 420)
        XCTAssertFalse(m.done)
        XCTAssertEqual(m.score, [3, 1])
        XCTAssertEqual(m.shots.last?.clearance, .breakRun)
        XCTAssertEqual(m.shots.last?.points, 3)

        // Rack 5: Red breaks and clears for Break & Run (+3 -> score [4, 1] done).
        PoolDoubles.play(&m, kind: .pot, time: 500)
        PoolDoubles.play(&m, kind: .solid, time: 510)
        PoolDoubles.play(&m, kind: .win, choice: -1, time: 520)
        XCTAssertTrue(m.done)
        XCTAssertEqual(m.score, [4, 1])
        XCTAssertEqual(PoolDoubles.replay(rules: r, first: 0, shots: m.shots), m)
    }

    func testClearanceReplayCodableAndCrossSideCorrection() throws {
        var r = rules
        r.target = 3
        r.breakRunMultiplier = 2
        r.tableRunMultiplier = 3
        var m = PoolDoubles.start(rules: r, first: 0)
        PoolDoubles.play(&m, kind: .pot, time: 100)
        PoolDoubles.play(&m, kind: .solid, time: 110)
        // Cross-side correction increments sideChanges (0 -> 1), turning opponent into tableRun candidate.
        PoolDoubles.play(&m, kind: .correct, choice: 2, time: 120)
        XCTAssertEqual(m.sideChanges, 1)
        XCTAssertEqual(PoolDoubles.winClearance(m), .tableRun)
        // Three reward points are still only one rack.
        PoolDoubles.play(&m, kind: .win, choice: -1, time: 130)
        XCTAssertFalse(m.done)
        XCTAssertEqual(m.score, [0, 1])
        XCTAssertEqual(m.shots.last?.clearance, .tableRun)
        XCTAssertEqual(m.shots.last?.points, 3)

        let replayed = PoolDoubles.replay(rules: r, first: 0, shots: m.shots)
        XCTAssertEqual(replayed, m)

        let data = try JSONEncoder().encode(m)
        let decoded = try JSONDecoder().decode(PairMatch.self, from: data)
        XCTAssertEqual(decoded, m)
    }

    // MARK: - Singles race shot-by-shot & ball handicap

    func testSinglesRaceShotTurnOrderAndFrontBackBallHandicap() throws {
        let handicap = EightBallBallHandicap(beneficiary: .team1, method: .frontBack, count: 1, picker: .beneficiary)
        let r = PoolDoubles.raceShotRules(
            red: "Alice",
            blue: "Bob",
            target: 3,
            callBlack: true,
            bonus: 1,
            beneficiary: "team2",
            ballHandicap: handicap,
            breakRunMultiplier: 2,
            tableRunMultiplier: 2
        )
        XCTAssertTrue(r.singles)
        XCTAssertTrue(r.trackBalls)
        XCTAssertEqual(PoolDoubles.raceShotNames(r), ["Alice", "Bob"])
        XCTAssertEqual(PoolDoubles.beneficiarySide(r), 0)
        XCTAssertEqual(PoolDoubles.backHandicapThreshold(r), 1)

        // Passing seat 3 normalizes to seat 2 in singles mode.
        var m = PoolDoubles.start(rules: r, first: 3)
        XCTAssertEqual(m.first, 2)
        XCTAssertEqual(m.breaker, 2)
        XCTAssertEqual(m.side, 1)
        XCTAssertEqual(m.next, [0, 2])
        XCTAssertEqual(m.score, [0, 1])

        // Bob breaks dry -> Alice's turn (seat 0).
        PoolDoubles.play(&m, kind: .miss, time: 100)
        XCTAssertEqual(m.side, 0)
        XCTAssertEqual(m.next, [0, 2])

        // Alice pots ball 1 and takes solids -> front handicap pending (1 ball from 2...7).
        PoolDoubles.play(&m, kind: .solid, time: 110, balls: [1])
        XCTAssertNil(m.remaining)
        XCTAssertEqual(m.next, [0, 2])
        XCTAssertEqual(PoolDoubles.frontHandicapPending(m), 1)
        XCTAssertEqual(PoolDoubles.tableBalls(m, side: 0), [2, 3, 4, 5, 6, 7])

        // Invalid handicap pick (ball 1 already potted, or wrong count, or opponent ball) is rejected.
        let countBefore = m.shots.count
        PoolDoubles.play(&m, kind: .handicap, time: 115, balls: [1])
        PoolDoubles.play(&m, kind: .handicap, time: 116, balls: [9])
        PoolDoubles.play(&m, kind: .handicap, time: 117, balls: [2, 3])
        XCTAssertEqual(m.shots.count, countBefore)

        // Valid front handicap removes ball 2 without incrementing stroke or changing side.
        let strokeBefore = m.stroke
        PoolDoubles.play(&m, kind: .handicap, time: 120, balls: [2])
        XCTAssertEqual(m.stroke, strokeBefore)
        XCTAssertEqual(m.handicapRemoved, [2])
        XCTAssertTrue(m.frontHandicapDone)
        XCTAssertEqual(PoolDoubles.frontHandicapPending(m), 0)
        XCTAssertTrue(PoolDoubles.ballRemoved(m, 2))
        XCTAssertFalse(PoolDoubles.groupCleared(m, side: 0))

        // Alice pots 3, 4, 5, 6 -> only ball 7 remains (<= threshold 1) -> auto back handicap removes 7!
        PoolDoubles.play(&m, kind: .pot, time: 130, balls: [3, 4, 5, 6])
        XCTAssertTrue(m.backHandicapDone)
        XCTAssertEqual(m.lastBackHandicapBalls, [7])
        XCTAssertEqual(m.handicapRemoved, [2, 7])
        XCTAssertTrue(PoolDoubles.groupCleared(m, side: 0))

        // Attempting to pot already handicap-removed ball 7 is rejected.
        let shotCount = m.shots.count
        PoolDoubles.play(&m, kind: .pot, time: 135, balls: [7])
        XCTAssertEqual(m.shots.count, shotCount)

        // Alice clears black-8 -> Table Run (+2) -> score [1, 1], rack 2 resets handicap flags.
        PoolDoubles.play(
            &m, kind: .win, choice: 0, time: 140,
            detail: PairShotDetail(black: .pocketed, calledPocket: true)
        )
        XCTAssertEqual(m.score, [1, 1])
        XCTAssertEqual(m.rack, 2)
        XCTAssertTrue(m.handicapRemoved.isEmpty)
        XCTAssertFalse(m.frontHandicapDone)
        XCTAssertFalse(m.backHandicapDone)
        XCTAssertEqual(PoolDoubles.replay(rules: r, first: 3, shots: m.shots), m)

        let encoded = try JSONEncoder().encode(m)
        XCTAssertEqual(try JSONDecoder().decode(PairMatch.self, from: encoded), m)
    }
}