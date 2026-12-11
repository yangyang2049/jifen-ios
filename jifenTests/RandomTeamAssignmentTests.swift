import XCTest
@testable import jifen

final class RandomTeamAssignmentTests: XCTestCase {
    func testTeamCountOptionsMatchCrossPlatformBehavior() {
        XCTAssertEqual(RandomTeamAssignment.teamCountOptions(for: 4), [2])
        XCTAssertEqual(RandomTeamAssignment.teamCountOptions(for: 6), [2, 3])
        XCTAssertEqual(RandomTeamAssignment.teamCountOptions(for: 8), [2, 4])
        XCTAssertEqual(RandomTeamAssignment.teamCountOptions(for: 9), [3, 2])
        XCTAssertEqual(RandomTeamAssignment.teamCountOptions(for: 10), [2, 3])
    }

    func testAssignmentsAreBalancedAndComplete() {
        for players in 4...10 {
            for teams in RandomTeamAssignment.teamCountOptions(for: players) {
                let result = RandomTeamAssignment.makeAssignments(playerCount: players, teamCount: teams)
                XCTAssertEqual(result.count, players)
                XCTAssertTrue(result.allSatisfy { 0..<(teams) ~= $0 })
                let counts = (0..<teams).map { team in result.filter { $0 == team }.count }
                XCTAssertLessThanOrEqual((counts.max() ?? 0) - (counts.min() ?? 0), 1)
            }
        }
    }
}

/// Focused unit tests for numbered pairing: real-grid capacity, row height, the
/// two shuffle rules and the hold/draw state machine.
final class RandomTeamPairingTests: XCTestCase {
    private let gap = RandomTeamPairing.rowGap
    private let minRow = RandomTeamPairing.minRowHeight

    func testInitialNumbersAreSequentialAndRowsArePairs() {
        XCTAssertEqual(RandomTeamPairing.initialNumbers(8), [1, 2, 3, 4, 5, 6, 7, 8])
        XCTAssertEqual(RandomTeamPairRound.new(playerCount: 4).numbers, [1, 2, 3, 4])
        XCTAssertEqual(RandomTeamPairRound.new(playerCount: 8).rowCount, 4)
    }

    func testGroupLettersMatchGroupingAndContinueAfterZ() {
        XCTAssertEqual((0..<4).map(randomTeamGroupLabel), ["A", "B", "C", "D"])
        XCTAssertEqual(randomTeamGroupLabel(25), "Z")
        XCTAssertEqual(randomTeamGroupLabel(26), "AA")
        XCTAssertEqual(randomTeamGroupLabel(27), "AB")
    }

    func testRowsThatFitFollowsTheRealGridHeight() {
        XCTAssertEqual(RandomTeamPairing.rowsThatFit(availableHeight: 0, rowGap: gap, minRowHeight: minRow), 0)
        XCTAssertEqual(RandomTeamPairing.rowsThatFit(availableHeight: 47, rowGap: gap, minRowHeight: minRow), 0)
        XCTAssertEqual(RandomTeamPairing.rowsThatFit(availableHeight: 48, rowGap: gap, minRowHeight: minRow), 1)
        XCTAssertEqual(RandomTeamPairing.rowsThatFit(availableHeight: 107, rowGap: gap, minRowHeight: minRow), 1)
        XCTAssertEqual(RandomTeamPairing.rowsThatFit(availableHeight: 108, rowGap: gap, minRowHeight: minRow), 2)
        XCTAssertEqual(RandomTeamPairing.rowsThatFit(availableHeight: 500, rowGap: gap, minRowHeight: minRow), 8)
        XCTAssertEqual(RandomTeamPairing.rowsThatFit(availableHeight: 1200, rowGap: gap, minRowHeight: minRow), 20)
    }

    func testCapacityGrowsWithTheGridAndHasNoFixedCeiling() {
        XCTAssertEqual(RandomTeamPairing.capacityPlayers(availableHeight: 47, rowGap: gap, minRowHeight: minRow), 0)
        // One whole row is still below the four-player minimum: no playable cells.
        XCTAssertEqual(RandomTeamPairing.capacityPlayers(availableHeight: 48, rowGap: gap, minRowHeight: minRow), 0)
        XCTAssertEqual(RandomTeamPairing.capacityPlayers(availableHeight: 107, rowGap: gap, minRowHeight: minRow), 0)
        XCTAssertEqual(RandomTeamPairing.capacityPlayers(availableHeight: 108, rowGap: gap, minRowHeight: minRow), 4)
        XCTAssertEqual(RandomTeamPairing.capacityPlayers(availableHeight: 500, rowGap: gap, minRowHeight: minRow), 16)
        XCTAssertEqual(RandomTeamPairing.capacityPlayers(availableHeight: 1200, rowGap: gap, minRowHeight: minRow), 40)

        var previous = 0
        var height: CGFloat = 0
        while height <= 3000 {
            let capacity = RandomTeamPairing.capacityPlayers(availableHeight: height, rowGap: gap, minRowHeight: minRow)
            XCTAssertEqual(capacity % 2, 0)
            XCTAssertGreaterThanOrEqual(capacity, previous)
            previous = capacity
            height += 23
        }
    }

    func testRowHeightNeverDropsBelowTouchMinimumForVisibleRows() {
        var height: CGFloat = 48
        while height <= 3000 {
            let capacity = RandomTeamPairing.capacityPlayers(availableHeight: height, rowGap: gap, minRowHeight: minRow)
            let rows = capacity / 2
            if rows > 0 {
                let rowHeight = RandomTeamPairing.rowHeight(
                    availableHeight: height,
                    rowCount: rows,
                    rowGap: gap,
                    minRowHeight: minRow,
                    maxRowHeight: 96
                )
                XCTAssertGreaterThanOrEqual(rowHeight, minRow, "height=\(height) rows=\(rows)")
                // The whole grid, including real spacing, still fits the measured area.
                let total = rowHeight * CGFloat(rows) + gap * CGFloat(rows - 1)
                XCTAssertLessThanOrEqual(total, height, "height=\(height) rows=\(rows) total=\(total)")
                XCTAssertEqual(capacity, rows * 2)
            }
            height += 17
        }
    }

    func testVisiblePlayersHidesCellsThatDoNotFit() {
        XCTAssertEqual(RandomTeamPairing.visiblePlayers(8, capacity: 8), 8)
        XCTAssertEqual(RandomTeamPairing.visiblePlayers(8, capacity: 4), 4)
        XCTAssertEqual(RandomTeamPairing.visiblePlayers(8, capacity: 0), 0)
        XCTAssertEqual(RandomTeamPairing.visiblePlayers(8, capacity: 2), 0)
        XCTAssertTrue(RandomTeamPairRound.new(playerCount: 2).numbers.isEmpty)
        XCTAssertEqual(RandomTeamPairing.visiblePlayers(7, capacity: 6), 6)
        XCTAssertEqual(RandomTeamPairing.visiblePlayers(8, capacity: 1), 0)
    }

    func testInitialCountFitsCapacityAndStepsByTwo() {
        // Below two whole rows nothing is playable, so there is no opening count.
        XCTAssertEqual(RandomTeamPairing.initialPlayerCount(capacity: 0), 0)
        XCTAssertEqual(RandomTeamPairing.initialPlayerCount(capacity: 2), 0)
        XCTAssertEqual(RandomTeamPairing.initialPlayerCount(capacity: 4), 4)
        XCTAssertEqual(RandomTeamPairing.initialPlayerCount(capacity: 6), 6)
        XCTAssertEqual(RandomTeamPairing.initialPlayerCount(capacity: 8), 8)
        XCTAssertEqual(RandomTeamPairing.initialPlayerCount(capacity: 10), 8)
        XCTAssertEqual(RandomTeamPairing.initialPlayerCount(capacity: 40), 8)

        XCTAssertEqual(RandomTeamPairing.stepPlayerCount(8, delta: 2, capacity: 40), 10)
        XCTAssertEqual(RandomTeamPairing.stepPlayerCount(8, delta: -2, capacity: 40), 6)
        // Four players is the floor: decrementing there changes nothing.
        XCTAssertEqual(RandomTeamPairing.stepPlayerCount(4, delta: -2, capacity: 40), 4)
        XCTAssertEqual(RandomTeamPairing.stepPlayerCount(2, delta: -2, capacity: 40), 4)
        XCTAssertEqual(RandomTeamPairing.stepPlayerCount(0, delta: 2, capacity: 0), 0)
        XCTAssertEqual(RandomTeamPairing.stepPlayerCount(12, delta: 2, capacity: 12), 12)
        XCTAssertEqual(RandomTeamPairing.stepPlayerCount(8, delta: 2, capacity: 8), 8)
    }

    func testBelowTwoRowsHasNoPlayableCellsButKeepsAValidCount() {
        // 107pt fits one 48pt row plus the 12pt gap, which cannot seat four players.
        XCTAssertEqual(RandomTeamPairing.capacityPlayers(availableHeight: 107, rowGap: gap, minRowHeight: minRow), 0)
        XCTAssertEqual(RandomTeamPairing.visiblePlayers(4, capacity: 0), 0)
        XCTAssertEqual(RandomTeamPairing.initialPlayerCount(capacity: 0), 0)
        // Growing back to two whole rows restores the four-player floor.
        XCTAssertEqual(RandomTeamPairing.capacityPlayers(availableHeight: 108, rowGap: gap, minRowHeight: minRow), 4)
        XCTAssertEqual(RandomTeamPairing.initialPlayerCount(capacity: 4), 4)
        XCTAssertEqual(RandomTeamPairing.stepPlayerCount(4, delta: 2, capacity: 4), 4)
    }

    func testSixthPressStartsDrawBeforeAnyReleaseAndNumbersChangeOnlyAtTheEnd() {
        let mode = RandomTeamPairMode.random
        var round = RandomTeamPairRound.new(playerCount: 6)
        for index in 0..<5 {
            round = round.pressCell(index, mode: mode)
        }
        XCTAssertFalse(round.isDrawing)
        XCTAssertEqual(round.finishDraw(mode), round)

        let drawing = round.pressCell(5, mode: mode)
        XCTAssertTrue(drawing.isDrawing)
        XCTAssertFalse(drawing.isComplete)
        XCTAssertEqual(drawing.numbers, [1, 2, 3, 4, 5, 6])
        // Once drawing starts, releases neither cancel nor retrigger.
        XCTAssertEqual(drawing.releaseCell(5, mode: mode), drawing)

        let finished = drawing.finishDraw(mode)
        XCTAssertTrue(finished.isComplete)
        XCTAssertEqual(Set(finished.numbers), Set([1, 2, 3, 4, 5, 6]))
    }

    func testReleasingARequiredCellEarlyClearsPendingTouches() {
        let mode = RandomTeamPairMode.random
        var round = RandomTeamPairRound.new(playerCount: 6).pressCell(0, mode: mode).pressCell(1, mode: mode)
        round = round.releaseCell(0, mode: mode)
        XCTAssertTrue(round.pickedCells.isEmpty)
        for index in 2..<6 {
            round = round.pressCell(index, mode: mode)
        }
        XCTAssertFalse(round.isDrawing)
    }

    func testFixedLeftModeStartsWhenTheRightColumnIsHeld() {
        let mode = RandomTeamPairMode.fixedLeft
        var round = RandomTeamPairRound.new(playerCount: 6)
        round = round.pressCell(1, mode: mode).pressCell(3, mode: mode)
        XCTAssertFalse(round.isDrawing)
        // The left column is optional: touching and releasing it keeps ready right pointers.
        round = round.pressCell(0, mode: mode).releaseCell(0, mode: mode)
        XCTAssertEqual(round.pickedCells, Set([1, 3]))
        XCTAssertFalse(round.isDrawing)

        round = round.pressCell(5, mode: mode)
        XCTAssertTrue(round.isDrawing)
        round = round.finishDraw(mode)
        XCTAssertTrue(round.isComplete)
        XCTAssertEqual([round.numbers[0], round.numbers[2], round.numbers[4]], [1, 3, 5])
        XCTAssertEqual(Set([round.numbers[1], round.numbers[3], round.numbers[5]]), Set([2, 4, 6]))
    }

    func testDrawingAndCompletedRoundsIgnoreFurtherTouches() {
        let mode = RandomTeamPairMode.random
        var round = RandomTeamPairRound.new(playerCount: 4)
        for index in 0..<4 {
            round = round.pressCell(index, mode: mode)
        }
        XCTAssertEqual(round.pressCell(0, mode: mode), round)
        XCTAssertEqual(round.releaseCell(3, mode: mode), round)
        let settled = round.finishDraw(mode)
        XCTAssertTrue(settled.isComplete)
        XCTAssertEqual(settled.pressCell(0, mode: mode), settled)
        XCTAssertEqual(settled.releaseCell(3, mode: mode), settled)
    }

    func testShuffleNeverChangesTheNumberSet() {
        for _ in 0..<20 {
            let numbers = RandomTeamPairing.initialNumbers(20)
            let shuffled = RandomTeamPairing.shuffledNumbers(numbers)
            XCTAssertEqual(Set(shuffled), Set(numbers))
            XCTAssertEqual(shuffled.count, numbers.count)
        }
    }

    func testRightColumnShuffleKeepsLeftColumnAndIsAPermutation() {
        var numbers = RandomTeamPairing.initialNumbers(8)
        for _ in 0..<6 {
            let shuffled = RandomTeamPairing.shuffledRightColumn(numbers)
            XCTAssertEqual(shuffled[0], numbers[0])
            XCTAssertEqual(shuffled[2], numbers[2])
            XCTAssertEqual(shuffled[4], numbers[4])
            XCTAssertEqual(shuffled[6], numbers[6])
            XCTAssertEqual(Set([shuffled[1], shuffled[3], shuffled[5], shuffled[7]]), Set([2, 4, 6, 8]))
            numbers = shuffled
        }
    }

    func testShuffleUsesTheInjectedGenerator() {
        var generator = SeededGenerator(seed: 7)
        let numbers = RandomTeamPairing.initialNumbers(8)
        let first = RandomTeamPairing.shuffledNumbers(numbers, using: &generator)
        var repeatGenerator = SeededGenerator(seed: 7)
        let second = RandomTeamPairing.shuffledNumbers(numbers, using: &repeatGenerator)
        XCTAssertEqual(first, second)
        XCTAssertEqual(Set(first), Set(numbers))
    }

    func testGridLayoutHitTestingMatchesRenderedCells() {
        let layout = RandomTeamPairGridLayout(rows: 3, gap: 12, rowHeight: 60, contentWidth: 340)
        XCTAssertEqual(layout.contentHeight, 204)
        let cellWidth = (340.0 - 12) / 2
        XCTAssertEqual(layout.cellIndex(at: CGPoint(x: 10, y: 10)), 0)
        XCTAssertEqual(layout.cellIndex(at: CGPoint(x: cellWidth + 12 + 10, y: 10)), 1)
        XCTAssertEqual(layout.cellIndex(at: CGPoint(x: 10, y: 60 + 12 + 10)), 2)
        XCTAssertEqual(layout.cellIndex(at: CGPoint(x: 10, y: 60 + 12 + 10 + 60 + 12)), 4)
        // Gap and outside points are not a cell.
        XCTAssertNil(layout.cellIndex(at: CGPoint(x: cellWidth + 6, y: 10)))
        XCTAssertNil(layout.cellIndex(at: CGPoint(x: 10, y: 204 + 10)))
    }
}

private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed &* 6364136223846793005 &+ 1442695040888963407
    }

    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
