import SwiftUI

/// UIKit multi-touch wrapper for the random team tool. Grouping uses the active-index
/// callback; pairing uses the per-cell press/release callbacks with its measured grid.
struct RandomTeamMultiTouchLayer: UIViewRepresentable {
    let playerCount: Int
    let gap: CGFloat
    var cellLayout: RandomTeamPairGridLayout?
    var onActiveIndicesChanged: ((Set<Int>) -> Void)?
    var onCellPressed: ((Int) -> Void)?
    var onCellReleased: ((Int) -> Void)?

    init(
        playerCount: Int,
        gap: CGFloat,
        onActiveIndicesChanged: @escaping (Set<Int>) -> Void
    ) {
        self.playerCount = playerCount
        self.gap = gap
        self.onActiveIndicesChanged = onActiveIndicesChanged
    }

    init(
        playerCount: Int,
        gap: CGFloat,
        cellLayout: RandomTeamPairGridLayout,
        onCellPressed: @escaping (Int) -> Void,
        onCellReleased: @escaping (Int) -> Void
    ) {
        self.playerCount = playerCount
        self.gap = gap
        self.cellLayout = cellLayout
        self.onCellPressed = onCellPressed
        self.onCellReleased = onCellReleased
    }

    func makeUIView(context: Context) -> MultiTouchCaptureUIView {
        let view = MultiTouchCaptureUIView()
        view.isMultipleTouchEnabled = true
        view.backgroundColor = .clear
        apply(to: view)
        return view
    }

    func updateUIView(_ uiView: MultiTouchCaptureUIView, context: Context) {
        apply(to: uiView)
    }

    private func apply(to view: MultiTouchCaptureUIView) {
        view.playerCount = playerCount
        view.gap = gap
        view.cellLayout = cellLayout
        view.onActiveIndicesChanged = onActiveIndicesChanged
        view.onCellPressed = onCellPressed
        view.onCellReleased = onCellReleased
    }
}

final class MultiTouchCaptureUIView: UIView {
    var playerCount = 0
    var gap: CGFloat = 16
    var cellLayout: RandomTeamPairGridLayout?
    var onActiveIndicesChanged: ((Set<Int>) -> Void)?
    var onCellPressed: ((Int) -> Void)?
    var onCellReleased: ((Int) -> Void)?

    private var touchIndices: [ObjectIdentifier: Int] = [:]
    private var pressReported: Set<Int> = []

    /// Pairing press bookkeeping: a touch records the cell it went down on, so
    /// sliding across cells neither presses nor releases anything.
    private var pressOrigins: [ObjectIdentifier: Int] = [:]

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if cellLayout != nil {
            beginPairingTouches(touches)
        } else {
            update(touches: touches)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if cellLayout != nil {
            trackPairingTouches(touches)
        } else {
            update(touches: touches)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if cellLayout != nil {
            endPairingTouches(touches)
        } else {
            remove(touches: touches)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if cellLayout != nil {
            endPairingTouches(touches)
        } else {
            remove(touches: touches)
        }
    }

    /// Pairing: a press is only registered when a finger goes down on the cell.
    private func beginPairingTouches(_ touches: Set<UITouch>) {
        for touch in touches {
            let key = ObjectIdentifier(touch)
            guard let index = index(at: touch.location(in: self)) else {
                pressOrigins.removeValue(forKey: key)
                continue
            }
            let alreadyReported = pressReported.contains(index)
            pressOrigins[key] = index
            touchIndices[key] = index
            if !alreadyReported {
                // One press per cell: a second finger on the same cell is ignored,
                // matching the grouping surface that counts distinct cards.
                pressReported.insert(index)
                onCellPressed?(index)
            }
        }
        publish()
    }

    /// Pairing: moving fingers keeps the original cell mapping; nothing new presses.
    private func trackPairingTouches(_ touches: Set<UITouch>) {
        // Movement never presses a new cell and never releases the cell the finger
        // went down on, so a pairing hold survives small finger drift.
        for touch in touches {
            guard pressOrigins[ObjectIdentifier(touch)] != nil,
                  let index = index(at: touch.location(in: self)) else { continue }
            touchIndices[ObjectIdentifier(touch)] = index
        }
        publish()
    }

    /// Pairing: lifting a finger releases the cell it was pressed on, once nothing holds it.
    private func endPairingTouches(_ touches: Set<UITouch>) {
        for touch in touches {
            let key = ObjectIdentifier(touch)
            touchIndices.removeValue(forKey: key)
            guard let origin = pressOrigins.removeValue(forKey: key) else { continue }
            guard !pressOrigins.values.contains(origin),
                  pressReported.contains(origin) else { continue }
            pressReported.remove(origin)
            onCellReleased?(origin)
        }
        publish()
    }

    private func update(touches: Set<UITouch>) {
        for touch in touches {
            let key = ObjectIdentifier(touch)
            if let index = index(at: touch.location(in: self)) {
                touchIndices[key] = index
            } else {
                touchIndices.removeValue(forKey: key)
            }
        }
        publish()
    }

    private func remove(touches: Set<UITouch>) {
        for touch in touches {
            touchIndices.removeValue(forKey: ObjectIdentifier(touch))
        }
        publish()
    }

    private func publish() {
        onActiveIndicesChanged?(Set(touchIndices.values))
    }

    private func index(at point: CGPoint) -> Int? {
        if let cellLayout {
            guard let index = cellLayout.cellIndex(at: point), index < playerCount else { return nil }
            return index
        }
        guard playerCount > 0, bounds.width > 0, bounds.height > 0 else { return nil }
        let columns = 2
        let rows = Int(ceil(Double(playerCount) / Double(columns)))
        let cellWidth = (bounds.width - gap) / 2
        let cellHeight = (bounds.height - gap * CGFloat(max(0, rows - 1))) / CGFloat(rows)
        guard cellWidth > 0, cellHeight > 0 else { return nil }
        let column = Int(point.x / (cellWidth + gap))
        let row = Int(point.y / (cellHeight + gap))
        guard column >= 0, column < columns, row >= 0, row < rows else { return nil }
        let localX = point.x - CGFloat(column) * (cellWidth + gap)
        let localY = point.y - CGFloat(row) * (cellHeight + gap)
        guard localX >= 0, localX <= cellWidth, localY >= 0, localY <= cellHeight else { return nil }
        let index = row * columns + column
        return index < playerCount ? index : nil
    }
}
