import Foundation
import Testing
import ScoreCore

@Suite("Ping-pong doubles receiver indicator")
struct PingPongDoublesReceiverIndicatorTests {
    private let opener = RallyDoublesState.pingPong(
        playerNames: ["Red A", "Blue A", "Red B", "Blue B"]
    )

    @Test(arguments: [2, 5]) func twentyOneServiceAlternatesAfterDeuce(interval: Int) throws {
        var rules = RallyRuleSet.pingPong()
        rules.pointsToWinSet = 21
        if interval == 5 { rules.pingPongServeEveryFive = true }
        let reducer = RallyMatchReducer()
        for doubles in [nil, opener] {
            var state = RallyMatchEngine.initial(leftName: "A", rightName: "B", rules: rules, doubles: doubles)
            for n in 1...44 {
                state = reducer.reduce(state: state, intent: .pointWon(n % 2 == 1 ? .left : .right), at: 1).state
                if [4, 39, 41].contains(n) {
                    state = try JSONDecoder().decode(RallyMatchState.self, from: JSONEncoder().encode(state))
                }
                let turns = n < 40 ? n / interval : 40 / interval + n - 40
                #expect(!state.sidesSwapped)
                #expect(state.servingSide == (turns.isMultiple(of: 2) ? MatchSide.left : .right))
                if doubles != nil {
                    #expect(state.doubles?.serverSlotIndex == turns % 4)
                    #expect(state.doubles?.receiverSlotIndex == (turns + 1) % 4)
                }
            }
        }
    }

    @Test func serveChangeMovesReceiverSlotAndDisplayRow() throws {
        let reducer = RallyMatchReducer()
        var state = RallyMatchEngine.initial(
            leftName: "Red",
            rightName: "Blue",
            rules: .pingPong(),
            doubles: opener
        )
        #expect(state.doubles?.serverSlotIndex == 0)
        #expect(state.doubles?.receiverSlotIndex == 1)
        let opening = try #require(state.doubles)
        // 开局红A发球(槽0左上)、蓝A接发(槽1)：右队镜像后蓝B左上/蓝A右下，发球人与接发人斜对角。
        let openingRight = RallyDoublesDisplayState.resolve(doubles: opening, logicalSide: .right, screenSide: .right)
        let openingLeft = RallyDoublesDisplayState.resolve(doubles: opening, logicalSide: .left, screenSide: .left)
        #expect(openingRight.topPlayerIndex == 3)
        #expect(openingRight.bottomPlayerIndex == 1)
        #expect(openingRight.receiverIsTop == false)
        #expect(openingLeft.serverIsTop == true)
        #expect(openingLeft.receiverIsTop == nil)

        state = reducer.reduce(state: state, intent: .pointWon(.left), at: 1).state
        #expect(state.doubles?.receiverSlotIndex == 1)
        state = reducer.reduce(state: state, intent: .pointWon(.left), at: 2).state
        let afterServeChange = try #require(state.doubles)
        #expect(afterServeChange.serverSlotIndex == 1)
        #expect(afterServeChange.receiverSlotIndex == 2)
        #expect(RallyDoublesDisplayState.resolve(doubles: afterServeChange, logicalSide: .left, screenSide: .left).receiverIsTop == false)
        #expect(RallyDoublesDisplayState.resolve(doubles: afterServeChange, logicalSide: .right, screenSide: .right).receiverIsTop == nil)
    }

    @Test func sideSwapKeepsReceiverOnTheLogicalTeamCell() throws {
        let reducer = RallyMatchReducer()
        var state = RallyMatchEngine.initial(
            leftName: "Red",
            rightName: "Blue",
            rules: .pingPong(),
            doubles: opener
        )
        state = reducer.reduce(state: state, intent: .pointWon(.left), at: 1).state
        state = reducer.reduce(state: state, intent: .pointWon(.left), at: 2).state
        state = reducer.reduce(state: state, intent: .exchangeSides, at: 3).state
        let doubles = try #require(state.doubles)
        #expect(doubles.receiverSlotIndex == 2)
        // 换边后 team_0（Red）在屏幕右侧：接收槽位 2 仍属于 team_0 且位于该队下行。
        let screenLeft = RallyDoublesDisplayState.resolve(doubles: doubles, logicalSide: .right, screenSide: .left)
        let screenRight = RallyDoublesDisplayState.resolve(doubles: doubles, logicalSide: .left, screenSide: .right)
        #expect(screenLeft.receiverIsTop == nil)
        #expect(screenRight.receiverIsTop == true)
        #expect(screenRight.topPlayerIndex == 2)
        #expect(screenRight.bottomPlayerIndex == 0)
    }

    @Test func decidingSetSwitchPointSwapsReceiverPartner() throws {
        let current = createPingPongDoublesRotation(openingServerSlotIndex: 0, openingReceiverSlotIndex: 1)
        let result = advancePingPongDoublesRotation(
            current: current,
            previousTeam0Score: 4,
            previousTeam1Score: 0,
            nextTeam0Score: 5,
            nextTeam1Score: 0,
            pointsToWin: 11,
            isDecidingSet: true
        )
        #expect(result.shouldExchangeEnds)
        #expect(result.state.serverSlotIndex == 0)
        #expect(result.state.receiverSlotIndex == 3)
        #expect(result.state.decidingReceiverOrderChanged)
        let doubles = RallyDoublesState(playerNames: ["Red A", "Blue A", "Red B", "Blue B"], rotation: .pingPong(result.state))
        // 槽3(蓝B)在右队镜像后显示于上排。
        #expect(RallyDoublesDisplayState.resolve(doubles: doubles, logicalSide: .right, screenSide: .right).receiverIsTop == true)
        #expect(RallyDoublesDisplayState.resolve(doubles: doubles, logicalSide: .left, screenSide: .left).receiverIsTop == nil)
    }

    @Test func deuceRotationAlternatesServerAndReceiverEveryPoint() {
        var current = createPingPongDoublesRotation(openingServerSlotIndex: 0, openingReceiverSlotIndex: 1)
        var team0 = 10
        var team1 = 10
        for point in 0..<4 {
            let winnerIsTeam0 = point.isMultiple(of: 2)
            let next0 = team0 + (winnerIsTeam0 ? 1 : 0)
            let next1 = team1 + (winnerIsTeam0 ? 0 : 1)
            let result = advancePingPongDoublesRotation(
                current: current,
                previousTeam0Score: team0,
                previousTeam1Score: team1,
                nextTeam0Score: next0,
                nextTeam1Score: next1,
                pointsToWin: 11,
                isDecidingSet: false
            )
            #expect(result.state.serverSlotIndex != current.serverSlotIndex)
            #expect(result.state.receiverSlotIndex == doublesPartnerSlot(current.serverSlotIndex))
            current = result.state
            team0 = next0
            team1 = next1
        }
    }

    @Test func resumePreservesReceiverSlotForNextPoint() throws {
        let reducer = RallyMatchReducer()
        var state = RallyMatchEngine.initial(
            leftName: "Red",
            rightName: "Blue",
            rules: .pingPong(),
            doubles: opener
        )
        state = reducer.reduce(state: state, intent: .pointWon(.left), at: 1).state
        state = reducer.reduce(state: state, intent: .pointWon(.left), at: 2).state
        let resumed = try JSONDecoder().decode(RallyMatchState.self, from: JSONEncoder().encode(state))
        #expect(resumed.doubles?.receiverSlotIndex == 2)
        let doubles = try #require(resumed.doubles)
        #expect(RallyDoublesDisplayState.resolve(doubles: doubles, logicalSide: .left, screenSide: .left).receiverIsTop == false)
    }
}