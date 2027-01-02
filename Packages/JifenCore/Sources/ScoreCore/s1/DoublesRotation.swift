import Foundation

public typealias DoublesPlayerSlotIndex = Int

public struct PingPongDoublesRotationState: Codable, Equatable, Sendable {
    public var serverSlotIndex: DoublesPlayerSlotIndex
    public var receiverSlotIndex: DoublesPlayerSlotIndex
    public let openingServerSlotIndex: DoublesPlayerSlotIndex
    public let openingReceiverSlotIndex: DoublesPlayerSlotIndex
    public var decidingReceiverOrderChanged: Bool
    /// Only opted-in local matches prompt again. Older snapshots retain automatic rotation.
    public var confirmedOpeningOrder: Bool? = nil
    public var pendingGameOpening: PingPongDoublesGameOpening?

    public init(
        serverSlotIndex: DoublesPlayerSlotIndex,
        receiverSlotIndex: DoublesPlayerSlotIndex,
        openingServerSlotIndex: DoublesPlayerSlotIndex,
        openingReceiverSlotIndex: DoublesPlayerSlotIndex,
        decidingReceiverOrderChanged: Bool = false,
        pendingGameOpening: PingPongDoublesGameOpening? = nil
    ) {
        self.serverSlotIndex = serverSlotIndex
        self.receiverSlotIndex = receiverSlotIndex
        self.openingServerSlotIndex = openingServerSlotIndex
        self.openingReceiverSlotIndex = openingReceiverSlotIndex
        self.decidingReceiverOrderChanged = decidingReceiverOrderChanged
        self.pendingGameOpening = pendingGameOpening
    }
}

/// Retained so snapshots written before the opening-order prompt was retired
/// continue to decode.
public struct PingPongDoublesGameOpening: Codable, Equatable, Sendable {
    public let servingTeam0: Bool
    public let previousOpeningServerSlotIndex: DoublesPlayerSlotIndex?
    public let previousOpeningReceiverSlotIndex: DoublesPlayerSlotIndex?

    public init(
        servingTeam0: Bool,
        previousOpeningServerSlotIndex: DoublesPlayerSlotIndex? = nil,
        previousOpeningReceiverSlotIndex: DoublesPlayerSlotIndex? = nil
    ) {
        self.servingTeam0 = servingTeam0
        self.previousOpeningServerSlotIndex = previousOpeningServerSlotIndex
        self.previousOpeningReceiverSlotIndex = previousOpeningReceiverSlotIndex
    }

    public var isFirstGame: Bool {
        previousOpeningServerSlotIndex == nil || previousOpeningReceiverSlotIndex == nil
    }
}

public struct PingPongDoublesRotationResult: Codable, Equatable, Sendable {
    public let state: PingPongDoublesRotationState
    public let shouldExchangeEnds: Bool

    public init(state: PingPongDoublesRotationState, shouldExchangeEnds: Bool) {
        self.state = state
        self.shouldExchangeEnds = shouldExchangeEnds
    }
}

public struct BadmintonDoublesRotationState: Codable, Equatable, Sendable {
    public var serverSlotIndex: DoublesPlayerSlotIndex
    public var receiverSlotIndex: DoublesPlayerSlotIndex
    public var team0CourtOrderSwapped: Bool
    public var team1CourtOrderSwapped: Bool

    public init(
        serverSlotIndex: DoublesPlayerSlotIndex,
        receiverSlotIndex: DoublesPlayerSlotIndex,
        team0CourtOrderSwapped: Bool = false,
        team1CourtOrderSwapped: Bool = false
    ) {
        self.serverSlotIndex = serverSlotIndex
        self.receiverSlotIndex = receiverSlotIndex
        self.team0CourtOrderSwapped = team0CourtOrderSwapped
        self.team1CourtOrderSwapped = team1CourtOrderSwapped
    }
}

/// The server and receiver slots identify players in the original roster.
public struct PickleballDoublesRotationState: Codable, Equatable, Sendable {
    public var serverNumber: Int
    public var isFirstServeOfGame: Bool
    public var team0PartnersSwapped: Bool
    public var team1PartnersSwapped: Bool
    public var serverSlotIndex: DoublesPlayerSlotIndex
    public var receiverSlotIndex: DoublesPlayerSlotIndex

    public init(
        serverNumber: Int = 2,
        isFirstServeOfGame: Bool = true,
        team0PartnersSwapped: Bool = false,
        team1PartnersSwapped: Bool = false,
        serverSlotIndex: DoublesPlayerSlotIndex = 2,
        receiverSlotIndex: DoublesPlayerSlotIndex = 3
    ) {
        self.serverNumber = serverNumber == 2 ? 2 : 1
        self.isFirstServeOfGame = isFirstServeOfGame
        self.team0PartnersSwapped = team0PartnersSwapped
        self.team1PartnersSwapped = team1PartnersSwapped
        self.serverSlotIndex = serverSlotIndex
        self.receiverSlotIndex = receiverSlotIndex
    }
}

public enum RallyDoublesRotationState: Codable, Equatable, Sendable {
    case pingPong(PingPongDoublesRotationState)
    case badminton(BadmintonDoublesRotationState)
    case pickleball(PickleballDoublesRotationState)
    /// Foosball 2V2 keeps four player identities and has no player-level serving rotation.
    case foosball
}

public struct RallyDoublesState: Codable, Equatable, Sendable {
    public var playerNames: [String]
    public var rotation: RallyDoublesRotationState

    public init(playerNames: [String], rotation: RallyDoublesRotationState) {
        let defaults = ["Player 1", "Player 2", "Player 3", "Player 4"]
        self.playerNames = (0..<4).map { index in
            guard playerNames.indices.contains(index) else { return defaults[index] }
            let name = playerNames[index].trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? defaults[index] : name
        }
        self.rotation = rotation
    }

    public static func pingPong(
        playerNames: [String],
        openingServerSlotIndex: DoublesPlayerSlotIndex = 0,
        openingReceiverSlotIndex: DoublesPlayerSlotIndex = 1,
        requiresOpeningConfirmation: Bool = false
    ) -> Self {
        .init(
            playerNames: playerNames,
            rotation: .pingPong(createPingPongDoublesRotation(
                openingServerSlotIndex: openingServerSlotIndex,
                openingReceiverSlotIndex: openingReceiverSlotIndex,
                pendingGameOpening: requiresOpeningConfirmation
                    ? .init(servingTeam0: isTeam0DoublesSlot(openingServerSlotIndex))
                    : nil
            ))
        )
    }

    public static func badminton(playerNames: [String], servingTeam0: Bool = true) -> Self {
        .init(
            playerNames: playerNames,
            rotation: .badminton(createBadmintonDoublesRotation(servingTeam0: servingTeam0))
        )
    }

    public static func pickleball(playerNames: [String], servingTeam0: Bool = true) -> Self {
        .init(
            playerNames: playerNames,
            rotation: .pickleball(createPickleballDoublesRotation(servingTeam0: servingTeam0))
        )
    }

    public static func foosball(playerNames: [String]) -> Self {
        .init(playerNames: playerNames, rotation: .foosball)
    }

    public var serverSlotIndex: DoublesPlayerSlotIndex {
        switch rotation {
        case .pingPong(let state): state.serverSlotIndex
        case .badminton(let state): state.serverSlotIndex
        case .pickleball(let state): state.serverSlotIndex
        case .foosball: 0
        }
    }

    public var receiverSlotIndex: DoublesPlayerSlotIndex {
        switch rotation {
        case .pingPong(let state): state.receiverSlotIndex
        case .badminton(let state): state.receiverSlotIndex
        case .pickleball(let state): state.receiverSlotIndex
        case .foosball: 1
        }
    }

    public var pickleballServerNumber: Int? {
        if case .pickleball(let state) = rotation { return state.serverNumber }
        return nil
    }

    public var pickleballPartnersSwapped: (team0: Bool, team1: Bool)? {
        if case .pickleball(let state) = rotation {
            return (state.team0PartnersSwapped, state.team1PartnersSwapped)
        }
        return nil
    }

    public var serverName: String? {
        playerName(at: serverSlotIndex)
    }

    public var receiverName: String? {
        playerName(at: receiverSlotIndex)
    }

    public func playerName(at slotIndex: DoublesPlayerSlotIndex) -> String? {
        guard playerNames.indices.contains(slotIndex) else { return nil }
        return playerNames[slotIndex]
    }
}

public func doublesPartnerSlot(_ slot: DoublesPlayerSlotIndex) -> DoublesPlayerSlotIndex {
    switch ((slot % 4) + 4) % 4 {
    case 0: 2
    case 2: 0
    case 1: 3
    default: 1
    }
}

public func isTeam0DoublesSlot(_ slot: DoublesPlayerSlotIndex) -> Bool {
    let normalized = ((slot % 4) + 4) % 4
    return normalized == 0 || normalized == 2
}

public func createPingPongDoublesRotation(
    openingServerSlotIndex: DoublesPlayerSlotIndex,
    openingReceiverSlotIndex: DoublesPlayerSlotIndex,
    pendingGameOpening: PingPongDoublesGameOpening? = nil
) -> PingPongDoublesRotationState {
    PingPongDoublesRotationState(
        serverSlotIndex: openingServerSlotIndex,
        receiverSlotIndex: openingReceiverSlotIndex,
        openingServerSlotIndex: openingServerSlotIndex,
        openingReceiverSlotIndex: openingReceiverSlotIndex,
        pendingGameOpening: pendingGameOpening
    )
}

public func pingPongDoublesReceiverForNextGame(
    chosenServerSlotIndex: DoublesPlayerSlotIndex,
    previousOpeningServerSlotIndex: DoublesPlayerSlotIndex,
    previousOpeningReceiverSlotIndex: DoublesPlayerSlotIndex
) -> DoublesPlayerSlotIndex? {
    if chosenServerSlotIndex == previousOpeningReceiverSlotIndex {
        return previousOpeningServerSlotIndex
    }
    if chosenServerSlotIndex == doublesPartnerSlot(previousOpeningReceiverSlotIndex) {
        return doublesPartnerSlot(previousOpeningServerSlotIndex)
    }
    return nil
}

public struct RallyDoublesDisplayState: Equatable, Sendable {
    public let topPlayerIndex: Int
    public let bottomPlayerIndex: Int
    public let serverIsTop: Bool?
    public let receiverIsTop: Bool?

    public init(
        topPlayerIndex: Int,
        bottomPlayerIndex: Int,
        serverIsTop: Bool?,
        receiverIsTop: Bool?
    ) {
        self.topPlayerIndex = topPlayerIndex
        self.bottomPlayerIndex = bottomPlayerIndex
        self.serverIsTop = serverIsTop
        self.receiverIsTop = receiverIsTop
    }

    public static func resolve(
        doubles: RallyDoublesState,
        logicalSide: MatchSide,
        screenSide: MatchSide,
        appliesCourtOrder: Bool = true,
        mirrorsPickleballRightCourt: Bool = true
    ) -> Self {
        let team0 = logicalSide == .left
        var topIndex = team0 ? 0 : 1
        var bottomIndex = team0 ? 2 : 3

        switch doubles.rotation {
        case .badminton(let rotation):
            let swapped = team0 ? rotation.team0CourtOrderSwapped : rotation.team1CourtOrderSwapped
            if appliesCourtOrder, swapped { swap(&topIndex, &bottomIndex) }
        case .pickleball(let rotation):
            let swapped = team0 ? rotation.team0PartnersSwapped : rotation.team1PartnersSwapped
            if appliesCourtOrder, swapped { swap(&topIndex, &bottomIndex) }
            if mirrorsPickleballRightCourt, screenSide == .right { swap(&topIndex, &bottomIndex) }
        case .pingPong:
            // 与鸿蒙 logicalSlotToScreenRow / 安卓 resolveScreenDoublesNames 对齐：
            // 屏幕右侧队伍上下镜像（靠中网为下排），保证开局发球人/接发人斜对角。
            // 协同房间与编辑场景通过 mirrorsPickleballRightCourt=false 保持名册顺序。
            if mirrorsPickleballRightCourt, screenSide == .right {
                swap(&topIndex, &bottomIndex)
            }
        case .foosball:
            break
        }

        let server = doubles.serverSlotIndex
        let receiver = doubles.receiverSlotIndex
        return .init(
            topPlayerIndex: topIndex,
            bottomPlayerIndex: bottomIndex,
            serverIsTop: isTeam0DoublesSlot(server) == team0 ? server == topIndex : nil,
            receiverIsTop: isTeam0DoublesSlot(receiver) == team0 ? receiver == topIndex : nil
        )
    }
}

public func advancePingPongDoublesRotation(
    current: PingPongDoublesRotationState,
    previousTeam0Score: Int,
    previousTeam1Score: Int,
    nextTeam0Score: Int,
    nextTeam1Score: Int,
    pointsToWin: Int,
    isDecidingSet: Bool,
    everyFive: Bool = false
) -> PingPongDoublesRotationResult {
    var next = current
    let switchPoint = max(1, max(1, pointsToWin) / 2)
    let crossedSwitchPoint = isDecidingSet && !current.decidingReceiverOrderChanged && (
        (previousTeam0Score < switchPoint && nextTeam0Score >= switchPoint) ||
        (previousTeam1Score < switchPoint && nextTeam1Score >= switchPoint)
    )

    if crossedSwitchPoint {
        next.receiverSlotIndex = doublesPartnerSlot(next.receiverSlotIndex)
        next.decidingReceiverOrderChanged = true
    }

    let deucePoint = max(1, pointsToWin - 1)
    let nextTotal = nextTeam0Score + nextTeam1Score
    let serviceChanges = nextTeam0Score >= deucePoint && nextTeam1Score >= deucePoint
        ? true
        : nextTotal.isMultiple(of: pingPongServeInterval(pointsToWin, everyFive: everyFive))
    if serviceChanges {
        let previousServer = next.serverSlotIndex
        next.serverSlotIndex = next.receiverSlotIndex
        next.receiverSlotIndex = doublesPartnerSlot(previousServer)
    }

    return PingPongDoublesRotationResult(state: next, shouldExchangeEnds: crossedSwitchPoint)
}

public func createBadmintonDoublesRotation(servingTeam0: Bool) -> BadmintonDoublesRotationState {
    BadmintonDoublesRotationState(
        serverSlotIndex: badmintonPlayerAtServiceCourt(
            team0: servingTeam0,
            rightCourt: true,
            team0CourtOrderSwapped: false,
            team1CourtOrderSwapped: false
        ),
        receiverSlotIndex: badmintonPlayerAtServiceCourt(
            team0: !servingTeam0,
            rightCourt: true,
            team0CourtOrderSwapped: false,
            team1CourtOrderSwapped: false
        )
    )
}

public func advanceBadmintonDoublesRotation(
    current: BadmintonDoublesRotationState,
    scoringTeam0: Bool,
    nextTeam0Score: Int,
    nextTeam1Score: Int
) -> BadmintonDoublesRotationState {
    let servingTeam0 = isTeam0DoublesSlot(current.serverSlotIndex)
    var next = current

    if scoringTeam0 == servingTeam0 {
        if servingTeam0 {
            next.team0CourtOrderSwapped.toggle()
        } else {
            next.team1CourtOrderSwapped.toggle()
        }
    } else {
        let servingScore = scoringTeam0 ? nextTeam0Score : nextTeam1Score
        next.serverSlotIndex = badmintonPlayerAtServiceCourt(
            team0: scoringTeam0,
            rightCourt: servingScore.isMultiple(of: 2),
            team0CourtOrderSwapped: next.team0CourtOrderSwapped,
            team1CourtOrderSwapped: next.team1CourtOrderSwapped
        )
    }

    let servingScore = isTeam0DoublesSlot(next.serverSlotIndex) ? nextTeam0Score : nextTeam1Score
    next.receiverSlotIndex = badmintonPlayerAtServiceCourt(
        team0: !isTeam0DoublesSlot(next.serverSlotIndex),
        rightCourt: servingScore.isMultiple(of: 2),
        team0CourtOrderSwapped: next.team0CourtOrderSwapped,
        team1CourtOrderSwapped: next.team1CourtOrderSwapped
    )
    return next
}

public func badmintonPlayerAtServiceCourt(
    team0: Bool,
    rightCourt: Bool,
    team0CourtOrderSwapped: Bool,
    team1CourtOrderSwapped: Bool
) -> DoublesPlayerSlotIndex {
    if team0 {
        let top = team0CourtOrderSwapped ? 2 : 0
        let bottom = team0CourtOrderSwapped ? 0 : 2
        return rightCourt ? bottom : top
    }
    let top = team1CourtOrderSwapped ? 3 : 1
    let bottom = team1CourtOrderSwapped ? 1 : 3
    return rightCourt ? top : bottom
}

public func resolveTennisDoublesReceiverSlot(
    serverSlotIndex: DoublesPlayerSlotIndex,
    pointIndexInGame: Int,
    team0FirstReceiverSlotIndex: DoublesPlayerSlotIndex,
    team1FirstReceiverSlotIndex: DoublesPlayerSlotIndex
) -> DoublesPlayerSlotIndex {
    let firstReceiver = isTeam0DoublesSlot(serverSlotIndex)
        ? team1FirstReceiverSlotIndex
        : team0FirstReceiverSlotIndex
    return max(0, pointIndexInGame).isMultiple(of: 2)
        ? firstReceiver
        : doublesPartnerSlot(firstReceiver)
}

public func createPickleballDoublesRotation(servingTeam0: Bool = true) -> PickleballDoublesRotationState {
    var state = PickleballDoublesRotationState()
    startPickleballDoublesService(&state, servingTeam0: servingTeam0)
    state.serverNumber = 2
    return state
}

func startPickleballDoublesService(
    _ state: inout PickleballDoublesRotationState,
    servingTeam0: Bool
) {
    // Each team's right court is the bottom logical row before screen mirroring.
    state.serverNumber = 1
    state.serverSlotIndex = pickleballDisplayedSlot(
        team0: servingTeam0,
        displayedLogicalTop: false,
        rotation: state
    )
    refreshPickleballDoublesSlots(&state, servingTeam0: servingTeam0)
}

public func refreshPickleballDoublesSlots(
    _ state: inout PickleballDoublesRotationState,
    servingTeam0: Bool
) {
    let logicalServerOnTop = state.serverSlotIndex < 2
    let servingTeamSwapped = servingTeam0
        ? state.team0PartnersSwapped
        : state.team1PartnersSwapped
    let serverDisplayedLogicalTop = logicalServerOnTop != servingTeamSwapped

    // Opponents face each other, so the same logical court is diagonal onscreen.
    state.receiverSlotIndex = pickleballDisplayedSlot(
        team0: !servingTeam0,
        displayedLogicalTop: serverDisplayedLogicalTop,
        rotation: state
    )
}

private func pickleballDisplayedSlot(
    team0: Bool,
    displayedLogicalTop: Bool,
    rotation: PickleballDoublesRotationState
) -> DoublesPlayerSlotIndex {
    let topSlot = team0 ? 0 : 1
    let bottomSlot = team0 ? 2 : 3
    let swapped = team0 ? rotation.team0PartnersSwapped : rotation.team1PartnersSwapped
    let displayedTopSlot = swapped ? bottomSlot : topSlot
    let displayedBottomSlot = swapped ? topSlot : bottomSlot
    return displayedLogicalTop ? displayedTopSlot : displayedBottomSlot
}

public func togglePickleballPartnerSwap(
    _ state: inout PickleballDoublesRotationState,
    servingTeam0: Bool
) {
    if servingTeam0 {
        state.team0PartnersSwapped.toggle()
    } else {
        state.team1PartnersSwapped.toggle()
    }
}
