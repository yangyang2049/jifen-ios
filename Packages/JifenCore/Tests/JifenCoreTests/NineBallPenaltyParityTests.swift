import Testing
import ScoreCore

@Test func nineBallPenaltyAllChargesEveryOpponentAndKeepsNextShooter() {
    let reducer = NineBallChaseReducer()
    let initial = NineBallChaseState.initial(playerCount: 4, ruleVersion: 2)
    let result = reducer.reduce(state: initial, intent: .penaltyFoul(player: 0, amount: 4, receiver: .all, blackNine: false), at: 1)
    #expect(result.accepted)
    #expect(result.state.playerPoints == [-12, 4, 4, 4])
    #expect(result.state.currentShooter == 1)
    #expect(result.state.roundNumber == 1)
    #expect(result.state.breakerPlayer == 0)
    #expect(result.state.playerCounts[0][5] == 1)
    guard case .chaseTransferred(let player, let kind, let deltas, let payer, let continuePlayer, _, _, _, _) = result.events.first else {
        Issue.record("expected a transfer event")
        return
    }
    #expect(player == 0)
    #expect(kind == .foul)
    #expect(deltas == [-12, 4, 4, 4])
    #expect(payer == 0)
    #expect(continuePlayer == 1)
}

@Test func nineBallPenaltyReceiversMatchHarmonyOS() {
    let reducer = NineBallChaseReducer()
    let initial = NineBallChaseState.initial(playerCount: 4, ruleVersion: 2)

    let next = reducer.reduce(state: initial, intent: .penaltyFoul(player: 0, amount: 3, receiver: .next, blackNine: false), at: 1)
    #expect(next.state.playerPoints == [-3, 3, 0, 0])
    #expect(next.state.currentShooter == 1)

    let prev = reducer.reduce(state: initial, intent: .penaltyFoul(player: 0, amount: 3, receiver: .prev, blackNine: false), at: 2)
    #expect(prev.state.playerPoints == [-3, 0, 0, 3])
    #expect(prev.state.currentShooter == 1)

    let opposite = reducer.reduce(state: initial, intent: .penaltyFoul(player: 0, amount: 5, receiver: .opposite, blackNine: false), at: 3)
    #expect(opposite.state.playerPoints == [-5, 0, 5, 0])
    #expect(opposite.state.currentShooter == 1)

    let three = NineBallChaseState.initial(playerCount: 3, ruleVersion: 2)
    #expect(!reducer.reduce(state: three, intent: .penaltyFoul(player: 0, amount: 4, receiver: .opposite, blackNine: false), at: 4).accepted)
    #expect(!reducer.reduce(state: initial, intent: .penaltyFoul(player: 0, amount: 0, receiver: .all, blackNine: false), at: 5).accepted)
    #expect(!reducer.reduce(state: initial, intent: .penaltyFoul(player: 0, amount: 100, receiver: .all, blackNine: false), at: 6).accepted)
}

@Test func nineBallBlackNineOnlyAllowedForTheBreaker() {
    let reducer = NineBallChaseReducer()
    var initial = NineBallChaseState.initial(playerCount: 4, ruleVersion: 2)
    initial.breakerPlayer = 2
    let wrongSeat = reducer.reduce(state: initial, intent: .penaltyFoul(player: 0, amount: 4, receiver: .all, blackNine: true), at: 1)
    #expect(!wrongSeat.accepted)
    let breaker = reducer.reduce(state: initial, intent: .penaltyFoul(player: 2, amount: 4, receiver: .all, blackNine: true), at: 2)
    #expect(breaker.accepted)
    #expect(breaker.state.playerPoints == [4, 4, -12, 4])
    let tournament = NineBallChaseState.initial(config: NineBallChaseConfig(ruleFamily: .tournament), playerCount: 2, ruleVersion: 3)
    #expect(!reducer.reduce(state: tournament, intent: .penaltyFoul(player: 0, amount: 4, receiver: .next, blackNine: false), at: 3).accepted)
}

@Test func nineBallLegacyPenaltyUsesActorScoringForm() {
    let reducer = NineBallChaseReducer()
    let two = NineBallChaseState.initial(playerCount: 2, ruleVersion: 1)
    let twoResult = reducer.reduce(state: two, intent: .penaltyFoul(player: 0, amount: 4, receiver: .next, blackNine: false), at: 1)
    #expect(twoResult.accepted)
    #expect(twoResult.state.playerPoints == [0, 4, 0, 0])

    let four = NineBallChaseState.initial(playerCount: 4, ruleVersion: 1)
    let fourResult = reducer.reduce(state: four, intent: .penaltyFoul(player: 1, amount: 6, receiver: .all, blackNine: false), at: 2)
    #expect(fourResult.accepted)
    #expect(fourResult.state.playerPoints == [0, -6, 0, 0])
}

@Test func snookerExtraRedAndFreeBallSequencesStayValid() {
    let reducer = SnookerReducer()
    var extraRed = SnookerState.initial()
    extraRed = reducer.reduce(state: extraRed, intent: .potBall(points: 1), at: 1).state
    #expect(extraRed.nextBallStage == .color && extraRed.redBallsRemaining == 14)
    let secondRed = reducer.reduce(state: extraRed, intent: .potBallAsSide(side: .left, points: 1, special: "extraRed"), at: 2)
    #expect(secondRed.accepted)
    #expect(secondRed.state.redBallsRemaining == 13)
    #expect(secondRed.state.leftBreak == 2)
    #expect(secondRed.state.nextBallStage == .color)
    let color = reducer.reduce(state: secondRed.state, intent: .potBall(points: 7), at: 3)
    #expect(color.accepted)
    #expect(color.state.leftScore == 9)
    #expect(color.state.nextBallStage == .red)

    var free = SnookerState.initial()
    let freeResult = reducer.reduce(state: free, intent: .potBallAsSide(side: .left, points: 1, special: "free"), at: 4)
    #expect(freeResult.accepted)
    #expect(freeResult.state.redBallsRemaining == 15)
    #expect(freeResult.state.nextBallStage == .color)
    free = freeResult.state
    let following = reducer.reduce(state: free, intent: .potBall(points: 7), at: 5)
    #expect(following.accepted)
    #expect(following.state.redBallsRemaining == 15)
    #expect(following.state.nextBallStage == .red)
}
