//
//  RandomTeamPairing.swift
//  jifen
//
//  Number pairing for the Random Team tool: the "Grouping | Pairing" tabs, the
//  two pairing modes, the real-grid capacity math and the multi-touch hold round.
//

import CoreGraphics
import Foundation
import SwiftUI

/// Top-bar tabs: grouping keeps the original multi-touch draw, pairing pairs numbers.
enum RandomTeamTab: String, CaseIterable, Identifiable {
    case grouping
    case pairing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .grouping:
            NSLocalizedString("random_team_tab_grouping", value: "Grouping", comment: "")
        case .pairing:
            NSLocalizedString("random_team_tab_pairing", value: "Pairing", comment: "")
        }
    }
}

/// Pairing card strip: shuffle every number, or hold the right column only.
enum RandomTeamPairMode: String, CaseIterable, Identifiable {
    case random
    case fixedLeft = "fixed_left"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .random:
            NSLocalizedString("random_team_pair_mode_random", value: "Random pairs", comment: "")
        case .fixedLeft:
            NSLocalizedString("random_team_pair_mode_fixed", value: "Fixed left column", comment: "")
        }
    }

    var analyticsValue: String { rawValue }
}

/// A–Z, followed by AA, AB, and so on for large pairing grids.
func randomTeamGroupLabel(_ index: Int) -> String {
    guard index >= 0 else { return "A" }
    var group = index
    var scalars: [UnicodeScalar] = []
    repeat {
        guard let scalar = UnicodeScalar(65 + group % 26) else { return "A" }
        scalars.append(scalar)
        group = group / 26 - 1
    } while group >= 0
    return String(String.UnicodeScalarView(scalars.reversed()))
}

/**
 Row height, gap and capacity conversion for numbered pairing, measured in points.

 Capacity = the number of whole rows that fit the grid area's own height × 2, but only
 once two complete rows fit: pairing needs at least one pair on each side of the minimum
 four players. The row height floor is 48pt and the gap is the real layout gap of 12pt,
 so the whole grid, including its real spacing, always fits the measured area. There is
 no fixed player cap and no scrolling: an area shorter than two rows holds no playable
 cells at all.
 */
nonisolated enum RandomTeamPairing {
    /// Hard floor for a touch row (two rows fit in 108pt with a 12pt gap).
    static let minRowHeight: CGFloat = 48

    /// Pairing never runs with fewer than four players (two pairs, two rows).
    static let minPlayers = 4

    /// Display ceiling only: a short round does not stretch rows over the whole area.
    static let maxRowHeight: CGFloat = 96

    /// Real gap between adjacent rows, identical to the rendered grid spacing.
    static let rowGap: CGFloat = 12

    /// Default count when pairing opens; clamped down to capacity when the screen is short.
    static let defaultPlayers = 8

    private static let maxShuffleAttempts = 8
    private static let divisionEpsilon: CGFloat = 1e-9

    /// Whole rows that fit the available height, including the real row gaps.
    static func rowsThatFit(availableHeight: CGFloat, rowGap: CGFloat, minRowHeight: CGFloat) -> Int {
        guard availableHeight > 0, minRowHeight > 0 else { return 0 }
        let gap = max(0, rowGap)
        let raw = (availableHeight + gap) / (minRowHeight + gap) + divisionEpsilon
        return max(0, Int(raw.rounded(.down)))
    }

    /// Fully visible paired player ceiling = rows × 2; it is not capped by a fixed count.
    /// Fewer than two whole rows cannot hold the four-player minimum, so the capacity is
    /// zero and no cell is playable until the grid grows again.
    static func capacityPlayers(availableHeight: CGFloat, rowGap: CGFloat, minRowHeight: CGFloat) -> Int {
        let rows = rowsThatFit(availableHeight: availableHeight, rowGap: rowGap, minRowHeight: minRowHeight)
        return rows * 2 >= minPlayers ? rows * 2 : 0
    }

    /// Actual row height, floored to whole points so the whole grid plus gaps stays inside the area.
    static func rowHeight(
        availableHeight: CGFloat,
        rowCount: Int,
        rowGap: CGFloat,
        minRowHeight: CGFloat,
        maxRowHeight: CGFloat = .greatestFiniteMagnitude
    ) -> CGFloat {
        guard rowCount > 0 else { return minRowHeight }
        let gaps = max(0, rowGap) * CGFloat(rowCount - 1)
        let raw = ((availableHeight - gaps) / CGFloat(rowCount)).rounded(.down)
        let upper = max(maxRowHeight, minRowHeight)
        return min(max(raw, minRowHeight), upper)
    }

    /// Players that can be drawn with whole rows at the current capacity.
    static func visiblePlayers(_ playerCount: Int, capacity: Int) -> Int {
        let visible = min(max(playerCount, 0), max(capacity, 0))
        return visible >= minPlayers ? visible / 2 * 2 : 0
    }

    /// Count when pairing opens: 8 players, or the capacity when the screen is shorter.
    /// Zero when the grid cannot seat the four-player minimum.
    static func initialPlayerCount(capacity: Int) -> Int {
        let cap = max(0, capacity) / 2 * 2
        guard cap >= minPlayers else { return 0 }
        return max(minPlayers, min(defaultPlayers, cap) / 2 * 2)
    }

    /// Player count ±2; capacity is a hard ceiling, four players a hard floor, always even.
    static func stepPlayerCount(_ current: Int, delta: Int, capacity: Int) -> Int {
        let cap = max(0, capacity) / 2 * 2
        guard cap >= minPlayers else { return 0 }
        let target = min(max(current + delta, minPlayers), cap)
        return min(max(target / 2 * 2, minPlayers), cap)
    }

    /// Cells are stored by row, but numbers run down the left column first.
    static func initialNumber(at index: Int, rows: Int) -> Int {
        index / 2 + 1 + (index.isMultiple(of: 2) ? 0 : rows)
    }

    static func initialNumbers(_ playerCount: Int) -> [Int] {
        let count = max(0, playerCount)
        let rows = (count + 1) / 2
        return (0..<count).map { initialNumber(at: $0, rows: rows) }
    }

    /// Random pairs: shuffle every number, preferring a different arrangement than last round.
    static func shuffledNumbers(_ previous: [Int]) -> [Int] {
        var generator = SystemRandomNumberGenerator()
        return shuffledNumbers(previous, using: &generator)
    }

    static func shuffledNumbers<R: RandomNumberGenerator>(_ previous: [Int], using generator: inout R) -> [Int] {
        shuffledPositions(previous, positions: Array(previous.indices), using: &generator)
    }

    /// Fixed left column: shuffle the right column (odd positions) only, left numbers stay put.
    static func shuffledRightColumn(_ previous: [Int]) -> [Int] {
        var generator = SystemRandomNumberGenerator()
        return shuffledRightColumn(previous, using: &generator)
    }

    static func shuffledRightColumn<R: RandomNumberGenerator>(_ previous: [Int], using generator: inout R) -> [Int] {
        shuffledPositions(previous, positions: previous.indices.filter { $0 % 2 == 1 }, using: &generator)
    }

    private static func shuffledPositions<R: RandomNumberGenerator>(
        _ values: [Int],
        positions: [Int],
        using generator: inout R
    ) -> [Int] {
        guard positions.count >= 2 else { return values }
        var result = values
        var pool = positions.map { values[$0] }
        for _ in 0..<maxShuffleAttempts {
            pool.shuffle(using: &generator)
            let changed = positions.indices.contains { index in
                pool[index] != values[positions[index]]
            }
            guard changed else { continue }
            for (index, position) in positions.enumerated() {
                result[position] = pool[index]
            }
            return result
        }
        return values
    }
}

nonisolated enum RandomTeamPairPhase: Sendable {
    case waiting
    case drawing
    case complete
}

/// One pairing round: numbers, currently held cells and the hold/draw phase.
nonisolated struct RandomTeamPairRound: Equatable, Sendable {
    let playerCount: Int
    private(set) var numbers: [Int]
    private(set) var pickedCells: Set<Int>
    private(set) var phase: RandomTeamPairPhase

    /// Two columns and multiple rows: one pair per row, so rows = players / 2.
    var rowCount: Int { playerCount / 2 }

    var isDrawing: Bool { phase == .drawing }
    var isComplete: Bool { phase == .complete }

    init(
        playerCount: Int,
        numbers: [Int]? = nil,
        pickedCells: Set<Int> = [],
        phase: RandomTeamPairPhase = .waiting
    ) {
        let clamped = RandomTeamPairing.visiblePlayers(playerCount, capacity: playerCount)
        self.playerCount = clamped
        self.numbers = numbers ?? RandomTeamPairing.initialNumbers(clamped)
        self.pickedCells = pickedCells
        self.phase = phase
    }

    static func new(playerCount: Int) -> RandomTeamPairRound {
        RandomTeamPairRound(playerCount: playerCount)
    }

    /// A required cell going down starts the draw on the last required cell, before any release.
    func pressCell(_ index: Int, mode: RandomTeamPairMode) -> RandomTeamPairRound {
        guard phase == .waiting, index >= 0, index < playerCount, !pickedCells.contains(index) else {
            return self
        }
        var next = self
        next.pickedCells.insert(index)
        let requiredHeld: Bool
        switch mode {
        case .random:
            requiredHeld = next.pickedCells.count == playerCount && playerCount > 0
        case .fixedLeft:
            requiredHeld = next.pickedCells.filter { $0 % 2 == 1 }.count == playerCount / 2
                && playerCount >= 2
        }
        if requiredHeld {
            next.phase = .drawing
        }
        return next
    }

    /// Releasing before readiness clears the pending selection, exactly like grouping.
    func releaseCell(_ index: Int, mode: RandomTeamPairMode) -> RandomTeamPairRound {
        guard phase == .waiting, pickedCells.contains(index) else { return self }
        var next = self
        if mode == .fixedLeft, index % 2 == 0 {
            // The left column is optional: its release never clears held right pointers.
            next.pickedCells.remove(index)
        } else {
            next.pickedCells.removeAll()
        }
        return next
    }

    /// The shuffle happens at the end of the color animation, keeping a full permutation.
    func finishDraw(_ mode: RandomTeamPairMode) -> RandomTeamPairRound {
        var generator = SystemRandomNumberGenerator()
        return finishDraw(mode, using: &generator)
    }

    func finishDraw<R: RandomNumberGenerator>(
        _ mode: RandomTeamPairMode,
        using generator: inout R
    ) -> RandomTeamPairRound {
        guard isDrawing else { return self }
        var next = self
        switch mode {
        case .random:
            next.numbers = RandomTeamPairing.shuffledNumbers(numbers, using: &generator)
        case .fixedLeft:
            next.numbers = RandomTeamPairing.shuffledRightColumn(numbers, using: &generator)
        }
        next.phase = .complete
        return next
    }
}

/// Hit-testing geometry shared by the rendered grid and the UIKit multi-touch layer.
struct RandomTeamPairGridLayout: Equatable {
    let rows: Int
    let gap: CGFloat
    let rowHeight: CGFloat
    let contentWidth: CGFloat

    var contentHeight: CGFloat {
        guard rows > 0 else { return 0 }
        return rowHeight * CGFloat(rows) + gap * CGFloat(rows - 1)
    }

    /// Cell index under a point, or nil when the point falls in a gap or outside the grid.
    func cellIndex(at point: CGPoint) -> Int? {
        guard rows > 0, contentWidth > 0, rowHeight > 0 else { return nil }
        let cellWidth = (contentWidth - gap) / 2
        guard cellWidth > 0 else { return nil }
        let column = Int((point.x / (cellWidth + gap)).rounded(.down))
        let row = Int((point.y / (rowHeight + gap)).rounded(.down))
        guard column >= 0, column < 2, row >= 0, row < rows else { return nil }
        let localX = point.x - CGFloat(column) * (cellWidth + gap)
        let localY = point.y - CGFloat(row) * (rowHeight + gap)
        guard localX >= 0, localX <= cellWidth, localY >= 0, localY <= rowHeight else { return nil }
        return row * 2 + column
    }
}

/// Shared palette so grouping and pairing keep the same visual language.
enum RandomTeamPalette {
    static let groupColors: [Color] = [
        Color(hex: "C62828"), Color(hex: "007AFF"), Color(hex: "F59E0B"),
        Color(hex: "8B5CF6"), Color(hex: "0F9D58"), Color(hex: "0891B2")
    ]

    static let animationColors: [Color] = [
        Color(hex: "475569"), Color(hex: "4CAF50"), Color(hex: "06B6D4"),
        Color(hex: "10B981"), Color(hex: "8B5CF6"), Color(hex: "EC4899")
    ]

    /// One shared color per pairing row, so matching cards read as one pair.
    static func pairColor(rowIndex: Int) -> Color {
        groupColors[rowIndex % groupColors.count]
    }
}
