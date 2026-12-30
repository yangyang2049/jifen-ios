import ScoreCore

/// Keep the current screen ends separate from player identity and service rotation.
struct RallyDoublesCourt {
    let doubles: RallyDoublesState
    let layout: TeamScreenLayout
    let servingSide: MatchSide
    let collaborative: Bool

    func slots(on screen: MatchSide, editing: Bool = false) -> RallyDoublesDisplayState {
        RallyDoublesDisplayState.resolve(
            doubles: doubles,
            logicalSide: layout.engineSide(onScreen: screen),
            screenSide: screen,
            appliesCourtOrder: !editing,
            mirrorsPickleballRightCourt: !collaborative
        )
    }

    var servingScreen: MatchSide {
        layout.screenSide(of: TeamScreenLayout.teamID(forEngine: servingSide))
    }

    var serverIsTop: Bool {
        slots(on: servingScreen).serverIsTop ?? (0...1).contains(doubles.serverSlotIndex)
    }

    /// Table tennis receivers are located by logical order. Other sports send visual order.
    /// Editing freezes the roster, while the serve indicator continues to follow the actual court.
    func displayPlayers(gameType: ScoreCore.GameType, editing: Bool) -> [ScoreboardDisplayPlayer] {
        let left = slots(on: .left, editing: editing)
        let right = slots(on: .right, editing: editing)
        let servesLeft = servingScreen == .left
        let servesTop = serverIsTop
        func player(_ slot: Int, order: Int) -> ScoreboardDisplayPlayer {
            let isLeft = order.isMultiple(of: 2)
            let isTop = order < 2
            let row = isTop ? "top" : "bottom"
            return ScoreboardDisplayPlayer(
                id: (isLeft ? "left_" : "right_") + row,
                name: doubles.playerName(at: slot) ?? "",
                teamID: isLeft ? "team_0" : "team_1",
                slot: row,
                order: gameType == .pingpongDoubles ? slot : order,
                isServer: (isLeft == servesLeft) && (isTop == servesTop)
            )
        }
        return [
            player(left.topPlayerIndex, order: 0), player(right.topPlayerIndex, order: 1),
            player(left.bottomPlayerIndex, order: 2), player(right.bottomPlayerIndex, order: 3)
        ]
    }
}
