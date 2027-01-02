import XCTest
import PersistenceCore
import ScoreCore
import SessionCore
@testable import jifen

@MainActor
final class RallySessionStoreTests: XCTestCase {
    private let participants: [SessionParticipant] = [
        .init(id: "left-top", name: "Red A", role: "player"),
        .init(id: "left-bottom", name: "Red B", role: "player"),
        .init(id: "right-top", name: "Blue A", role: "player"),
        .init(id: "right-bottom", name: "Blue B", role: "player")
    ]

    func testPingPongServiceChangeMatrixDoesNotRepeatDecidingSetChange() {
        for automatic in [false, true] {
            for periodic in [false, true] {
                for doubles in [false, true] {
                    var setup = SportsSetupResult(team1Name: "A", team2Name: "B")
                    setup.isSingles = !doubles
                    setup.pointsPerSet = 21
                    setup.maxSets = 1
                    setup.autoChangeSides = automatic
                    setup.pingPongServeEveryFive = periodic
                    let store = RallySessionStore(leftName: "A", rightName: "B",
                                                  gameType: doubles ? .pingpongDoubles : .pingpong,
                                                  rules: setup.pingPongRules, participants: doubles ? participants : [])
                    for total in 1...15 {
                        // Reach 3–2, 5–5 and then 10–5 (only the decider changes ends).
                        let side: MatchSide = total <= 10 && total.isMultiple(of: 2) ? .right : .left
                        var events: [RallyMatchEvent] = []
                        store.send(.pointWon(side), onEvents: { events = $0 })
                        let due = total == 15
                        let changes = events.filter { $0 == .sidesExchanged || $0 == .sidesExchangeReminder }
                        XCTAssertEqual(changes, due ? [automatic ? .sidesExchanged : .sidesExchangeReminder] : [])
                        XCTAssertEqual(store.state.sidesSwapped, automatic && total == 15)
                        XCTAssertEqual(store.state.servingSide, (total / (periodic ? 5 : 2)).isMultiple(of: 2) ? .left : .right)
                    }
                }
            }
        }
    }

    func testOptionalFivePointServicePreservesEndsUndoAndMatchBoundary() throws {
        for doubles in [false, true] {
            for enabled in [false, true] {
                for target in [11, 21] {
                    var setup = SportsSetupResult(team1Name: "A", team2Name: "B")
                    setup.isSingles = !doubles
                    setup.pointsPerSet = target
                    setup.maxSets = 3
                    setup.autoChangeSides = true
                    setup.pingPongServeEveryFive = enabled
                    let store = RallySessionStore(leftName: "A", rightName: "B",
                                                  gameType: doubles ? .pingpongDoubles : .pingpong,
                                                  rules: setup.pingPongRules, participants: doubles ? participants : [])
                    let active = enabled && target == 21
                    for total in 1...10 {
                        let before = store.state
                        let scorer: MatchSide = total.isMultiple(of: 2) ? .right : .left
                        store.send(.pointWon(scorer))
                        let after = store.state
                        XCTAssertFalse(after.sidesSwapped)
                        let turns = total / (active ? 5 : 2)
                        XCTAssertEqual(after.servingSide, turns.isMultiple(of: 2) ? .left : .right)
                        if doubles {
                            XCTAssertEqual(after.doubles?.serverSlotIndex, turns % 4)
                            XCTAssertEqual(after.doubles?.receiverSlotIndex, (turns + 1) % 4)
                        }
                        if total.isMultiple(of: 5) {
                            store.undo()
                            XCTAssertEqual(store.state, before)
                            store.send(.pointWon(scorer))
                            XCTAssertEqual(store.state, after)
                            let saved = try JSONEncoder().encode(after)
                            XCTAssertEqual(try JSONDecoder().decode(RallyMatchState.self, from: saved), after)
                        }
                    }
                }
            }
        }

        var setup = SportsSetupResult(team1Name: "A", team2Name: "B")
        setup.maxSets = 1
        setup.pointsPerSet = 21
        setup.pingPongServeEveryFive = true
        let match = RallySessionStore(leftName: "A", rightName: "B", gameType: .pingpong, rules: setup.pingPongRules)
        for _ in 1...9 { match.send(.pointWon(.left)) }
        XCTAssertFalse(match.state.sidesSwapped)
        match.send(.pointWon(.left)) // Deciding-set threshold.
        XCTAssertTrue(match.state.sidesSwapped)
        for _ in 1...4 { match.send(.pointWon(.right)) }
        for _ in 11...20 { match.send(.pointWon(.left)) }
        let endsBeforeMatchPoint = match.state.sidesSwapped
        match.send(.pointWon(.left)) // 21–4 ends the match on total 25.
        XCTAssertTrue(match.state.finished)
        XCTAssertEqual(match.state.sidesSwapped, endsBeforeMatchPoint)
    }

    func testPingPongServiceAtRegularAndDeuceBoundariesWithUndo() throws {
        for (target, interval) in [(11, 2), (21, 2), (21, 5)] {
            for doubles in [false, true] {
                let game: ScoreCore.GameType = doubles ? .pingpongDoubles : .pingpong
                var setup = SportsSetupResult(team1Name: "A", team2Name: "B")
                setup.isSingles = !doubles
                setup.pointsPerSet = target
                setup.pingPongServeEveryFive = interval == 5
                setup.maxSets = 3
                let store = RallySessionStore(leftName: "A", rightName: "B", gameType: game,
                                              rules: setup.pingPongRules, participants: doubles ? participants : [])
                let tieTotal = (target - 1) * 2
                for total in 1...(tieTotal + 2) {
                    let before = store.state
                    let side: MatchSide = total.isMultiple(of: 2) ? .right : .left
                    store.send(.pointWon(side))
                    let turns = min(total, tieTotal) / interval + max(0, total - tieTotal)
                    XCTAssertEqual(store.state.leftPoints + store.state.rightPoints, total)
                    XCTAssertEqual(store.state.servingSide, turns.isMultiple(of: 2) ? .left : .right)
                    if doubles {
                        XCTAssertEqual(store.state.doubles?.serverSlotIndex, turns % 4)
                        XCTAssertEqual(store.state.doubles?.receiverSlotIndex, (turns + 1) % 4)
                    }
                    if total == interval || total >= tieTotal {
                        let after = store.state
                        store.undo()
                        XCTAssertEqual(store.state, before)
                        store.send(.pointWon(side))
                        XCTAssertEqual(store.state, after)
                    }
                }
                XCTAssertEqual(store.state.leftPoints, target)
                XCTAssertEqual(store.state.rightPoints, target)
                store.send(.pointWon(.left))
                XCTAssertEqual(store.state.leftSets, 0)
                store.send(.pointWon(.left))
                XCTAssertEqual(store.state.leftSets, 1)
            }
        }
    }

    func testPingPongDoublesUsesCrossPlatformSlotOrder() {
        let store = RallySessionStore(
            leftName: "Red",
            rightName: "Blue",
            gameType: .pingpongDoubles,
            rules: .pingPong(),
            participants: participants
        )

        XCTAssertEqual(store.state.doubles?.playerNames, ["Red A", "Blue A", "Red B", "Blue B"])
        XCTAssertEqual(store.state.doubles?.serverSlotIndex, 0)
        XCTAssertEqual(store.state.doubles?.receiverSlotIndex, 1)
        XCTAssertEqual(store.state.doubles?.serverName, "Red A")
        XCTAssertEqual(store.state.doubles?.receiverName, "Blue A")
        guard case .pingPong(let rotation) = store.state.doubles?.rotation else {
            return XCTFail("Expected ping-pong doubles rotation")
        }
        XCTAssertNil(rotation.pendingGameOpening)
    }

    func testBadmintonDoublesUsesCrossPlatformSlotOrder() {
        let store = RallySessionStore(
            leftName: "Red",
            rightName: "Blue",
            gameType: .badmintonDoubles,
            rules: .badminton(),
            participants: participants
        )

        XCTAssertEqual(store.state.doubles?.playerNames, ["Red A", "Blue A", "Red B", "Blue B"])
        XCTAssertEqual(store.state.doubles?.serverSlotIndex, 2)
        XCTAssertEqual(store.state.doubles?.receiverSlotIndex, 1)
    }

    func testPingPongSwappedCourtKeepsReceiverIdentityAndServerOnTheDisplay() throws {
        let doubles = try XCTUnwrap(RallySessionStore.doublesState(
            for: .pingpongDoubles, participants: participants.reversed(), openingServer: .right
        ))
        let court = RallyDoublesCourt(
            doubles: doubles, layout: .init(sidesSwapped: true), servingSide: .right, collaborative: false
        )
        let players = court.displayPlayers(gameType: .pingpongDoubles, editing: false)
        XCTAssertEqual(players.map(\.id), ["left_top", "right_top", "left_bottom", "right_bottom"])
        XCTAssertEqual(players.map(\.name), ["Blue A", "Red B", "Blue B", "Red A"])
        XCTAssertEqual(players.map(\.order), [1, 2, 3, 0])
        XCTAssertEqual(players.filter { $0.isServer == true }.map(\.name), ["Blue A"])
        let receiver = try XCTUnwrap(players.first { $0.order == doubles.receiverSlotIndex })
        XCTAssertEqual(receiver.id, "right_bottom")
        XCTAssertEqual(court.slots(on: .right, editing: true).bottomPlayerIndex, doubles.receiverSlotIndex)
    }

    func testBadmintonServeRotationChangesTheCourtButNotTheEditingRoster() throws {
        let state = RallyMatchEngine.initial(
            leftName: "Red", rightName: "Blue", rules: .badminton(),
            doubles: .badminton(playerNames: ["A", "B", "C", "D"])
        )
        let scored = RallyMatchReducer().reduce(state: state, intent: .pointWon(.left), at: 1)
        let court = RallyDoublesCourt(
            doubles: try XCTUnwrap(scored.state.doubles), layout: .default,
            servingSide: scored.state.servingSide, collaborative: false
        )
        XCTAssertEqual(court.slots(on: .left).topPlayerIndex, 2)
        XCTAssertEqual(court.slots(on: .left, editing: true).topPlayerIndex, 0)
        XCTAssertTrue(court.serverIsTop)
        let live = court.displayPlayers(gameType: .badmintonDoubles, editing: false)
        XCTAssertEqual(live.map(\.name), ["C", "B", "A", "D"])
        XCTAssertEqual(live.map(\.order), [0, 1, 2, 3])
        XCTAssertEqual(live.filter { $0.isServer == true }.map(\.name), ["C"])
    }

    func testPickleballRoomAndLocalCourtUseDifferentRightRowMirroring() {
        let doubles = RallyDoublesState.pickleball(playerNames: ["A", "B", "C", "D"])
        for swapped in [false, true] {
            for collaborative in [false, true] {
                let court = RallyDoublesCourt(
                    doubles: doubles, layout: .init(sidesSwapped: swapped),
                    servingSide: .left, collaborative: collaborative
                )
                let top = swapped ? 0 : 1
                let expected = collaborative ? top : top + 2
                XCTAssertEqual(court.slots(on: .right).topPlayerIndex, expected)
                XCTAssertEqual(court.slots(on: .right, editing: true).topPlayerIndex, expected)
                let projected = court.displayPlayers(gameType: .pickleballDoubles, editing: false)
                XCTAssertEqual(projected[1].name, doubles.playerName(at: expected))
                XCTAssertEqual(projected.filter { $0.isServer == true }.map(\.name), ["C"])
            }
        }
    }

    func testFoosballFirstGameChoiceAndUndo() throws {
        for game in [ScoreCore.GameType.foosball, .foosballDoubles] {
            var singleRules = RallyRuleSet.foosball(maxSets: 1)
            singleRules.pointsToWinSet = 1
            let single = RallySessionStore(leftName: "A", rightName: "B", gameType: game, rules: singleRules)
            single.send(.pointWon(.left))
            XCTAssertTrue(single.state.finished)
            XCTAssertNotEqual(single.state.foosballEnds, .pending)
            for alternate in [true, false] {
                var rules = RallyRuleSet.foosball(maxSets: 3)
                rules.pointsToWinSet = 1
                let store = RallySessionStore(leftName: "A", rightName: "B", gameType: game, rules: rules)
                store.send(.pointWon(.left))
                XCTAssertEqual(store.state.foosballEnds, .pending)
                store.send(.chooseFoosballEnds(alternate: alternate))
                XCTAssertEqual(store.state.sidesSwapped, alternate)
                let saved = try JSONEncoder().encode(store.state)
                let restored = try JSONDecoder().decode(RallyMatchState.self, from: saved)
                XCTAssertEqual(restored.foosballEnds, alternate ? .alternate : .stay)
                XCTAssertEqual(restored.sidesSwapped, alternate)
                XCTAssertEqual(store.state.servingSide, .right)
                store.send(.pointWon(.right))
                XCTAssertFalse(store.state.sidesSwapped)
                store.send(.pointWon(.left))
                XCTAssertTrue(store.state.finished)
                XCTAssertFalse(store.state.sidesSwapped)
                store.undo()
                store.undo()
                XCTAssertEqual(store.state.sidesSwapped, alternate)
                store.undo()
                XCTAssertEqual(store.state.foosballEnds, .firstGame)
                XCTAssertFalse(store.state.sidesSwapped)
                XCTAssertEqual(store.state.leftSets, 0)
            }
        }
    }

    func testFoosballLiveRenameDoesNotGetOverwrittenWhenEditingEnds() throws {
        let state = RallyMatchEngine.initial(
            leftName: "A/C", rightName: "B/D", rules: .foosball(),
            doubles: .foosball(playerNames: ["A", "B", "C", "D"])
        )
        let draft = RallyNameDraft(state: state, gameType: .foosballDoubles)
        let changed = RallyMatchReducer().reduce(
            state: state, intent: .setDoublesPlayerName(slot: 3, name: " New "), at: 1
        ).state
        XCTAssertEqual(changed.rightName, "B/New")
        XCTAssertEqual(changed.leftName, "A/C")
        XCTAssertNil(draft.commitIntent(state: changed, gameType: .foosballDoubles))
        XCTAssertEqual(RallyNameDraft(state: changed, gameType: .foosballDoubles).players, ["A", "B", "C", "New"])
    }

    func testBeachRosterRestoresLegacyPairNamesAndRequiresOnePlayerPerSide() {
        let state = RallyMatchEngine.initial(leftName: "A / C", rightName: "B", rules: .beachVolleyball())
        var draft = RallyNameDraft(state: state, gameType: .beachVolleyball)
        XCTAssertEqual(draft.players, ["A", "C", "B", ""])
        draft.players[2] = " "
        XCTAssertNil(draft.commitIntent(state: state, gameType: .beachVolleyball))
        draft.players[3] = " D "
        XCTAssertEqual(draft.commitIntent(state: state, gameType: .beachVolleyball),
                       .setBeachVolleyballPlayers(["A", "C", "", "D"]))
        var restored = state
        restored.competitionPlayerNames = ["A", "C", "", "D"]
        let saved = RallyNameDraft(state: restored, gameType: .beachVolleyball)
        XCTAssertEqual(saved.players, ["A", "C", "", "D"])
        XCTAssertNil(saved.commitIntent(state: restored, gameType: .beachVolleyball))
    }

    func testSinglesCommitSkipsEmptyOrUnchangedNamesAndTrimsValidInput() {
        let state = RallyMatchEngine.initial(leftName: "A", rightName: "B", rules: .pingPong())
        var draft = RallyNameDraft(state: state, gameType: .pingpong)
        draft.left = " A  "
        XCTAssertNil(draft.commitIntent(state: state, gameType: .pingpong))
        draft.left = "\n"
        XCTAssertNil(draft.commitIntent(state: state, gameType: .pingpong))
        draft.left = " C "
        XCTAssertEqual(draft.commitIntent(state: state, gameType: .pingpong), .setNames(left: "C", right: "B"))
    }

    func testSinglesDoesNotCreateDoublesState() {
        let store = RallySessionStore(
            leftName: "Red",
            rightName: "Blue",
            gameType: .pingpong,
            rules: .pingPong()
        )

        XCTAssertNil(store.state.doubles)
    }

    func testPingPongTerminalPointEventKeepsElevenWhileReducerAdvancesNextSet() {
        var state = RallyMatchEngine.initial(leftName: "A", rightName: "B", rules: .pingPong(maxSets: 3))
        state.leftPoints = 10
        state.rightPoints = 4

        let result = RallyMatchReducer().reduce(state: state, intent: .pointWon(.left), at: 1)

        XCTAssertTrue(result.events.contains(.setCompleted(
            winner: .left,
            setNumber: 1,
            leftPoints: 11,
            rightPoints: 4,
            leftSets: 1,
            rightSets: 0
        )))
        XCTAssertEqual(result.state.leftPoints, 0)
        XCTAssertEqual(result.state.rightPoints, 0)
        XCTAssertEqual(result.state.leftSets, 1)
    }

    func testPingPongDeuceRequiresTwoPointLeadBeforeTerminalEvent() {
        var state = RallyMatchEngine.initial(leftName: "A", rightName: "B", rules: .pingPong(maxSets: 3))
        state.leftPoints = 10
        state.rightPoints = 10

        let advantage = RallyMatchReducer().reduce(state: state, intent: .pointWon(.left), at: 1)
        XCTAssertEqual(advantage.state.leftPoints, 11)
        XCTAssertFalse(advantage.events.contains { if case .setCompleted = $0 { true } else { false } })

        let completed = RallyMatchReducer().reduce(state: advantage.state, intent: .pointWon(.left), at: 2)
        XCTAssertTrue(completed.events.contains { event in
            if case .setCompleted(_, _, 12, 10, _, _) = event { return true }
            return false
        })
    }

    func testPingPongDecidingSetChangesSidesAtConfiguredSwitchPoint() {
        var rules = RallyRuleSet.pingPong(maxSets: 5)
        rules.autoChangeSides = true
        rules.decidingSetSideSwitchPoint = 5
        var state = RallyMatchEngine.initial(leftName: "A", rightName: "B", rules: rules)
        state.leftSets = 2
        state.rightSets = 2
        state.leftPoints = 4

        let result = RallyMatchReducer().reduce(state: state, intent: .pointWon(.left), at: 1)

        XCTAssertEqual(result.state.leftPoints, 5)
        XCTAssertTrue(result.events.contains(.sidesExchanged))
        XCTAssertTrue(result.state.sidesSwapped)
    }



    func testVolleyballTimeoutRestoresBeforeFirstPointAndSurvivesRallyUndo() async throws {
        let store = RallySessionStore(leftName: "A", rightName: "B", gameType: .volleyball, rules: .volleyball())
        store.changeTimeout(.start, team: .team0, at: 1_000)
        XCTAssertTrue(store.hasMatchProgress)
        store.send(.pointWon(.left))
        XCTAssertEqual(store.state.leftPoints, 0)
        let flushed = expectation(description: "timeout-only draft saved")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 5)
        let resumed = try XCTUnwrap(RallySessionStore(restoring: store.sessionId))
        XCTAssertEqual(resumed.volleyballRest?.subjectName, "A")
        XCTAssertTrue(CourtBreakRestoration.restore(try XCTUnwrap(resumed.volleyballRest)).inputFrozen)
        resumed.changeTimeout(.resume, team: .team0, at: 35_000)
        resumed.send(.pointWon(.left))
        resumed.changeTimeout(.deduct, team: .team0, at: 36_000)
        resumed.undo()
        XCTAssertEqual(resumed.state.leftPoints, 0)
        XCTAssertEqual(resumed.volleyballTimeouts.remaining(.team0, in: 1), 0)
        resumed.send(.exchangeSides)
        XCTAssertEqual(resumed.teamID(onScreen: .right), .team0)
        resumed.changeTimeout(.restore, team: .team0)
        XCTAssertEqual(resumed.volleyballTimeouts.remaining(.team0, in: 1), 1)
        XCTAssertTrue(resumed.makeFreshMatchStore().volleyballTimeouts.events.isEmpty)
    }

    func testRallyRapidOperationsPersistUndoBundleAcrossRestore() async throws {
        let store = RallySessionStore(
            leftName: "A",
            rightName: "B",
            gameType: .pingpong,
            rules: .pingPong()
        )
        let scored = expectation(description: "serialized score operations")
        scored.expectedFulfillmentCount = 3
        for _ in 0..<3 {
            store.send(.pointWon(.left)) { _ in scored.fulfill() }
        }
        await fulfillment(of: [scored], timeout: 2)

        let flushed = expectation(description: "resume bundle flushed")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 2)

        let restored = try XCTUnwrap(RallySessionStore(restoring: store.sessionId))
        XCTAssertEqual(restored.state.leftPoints, 3)
        let undone = expectation(description: "restored undo frame")
        restored.undo { success in
            XCTAssertTrue(success)
            undone.fulfill()
        }
        await fulfillment(of: [undone], timeout: 2)
        XCTAssertEqual(restored.state.leftPoints, 2)
    }



    func testTennisTerminalGameEventsPreserveFinalPointAndSetScoresForPresentation() {
        var state = TennisMatchState(
            leftName: "A",
            rightName: "B",
            rules: .init(maxSets: 3, gamesPerSet: 6, autoChangeSides: true)
        )
        state.leftPoints = 3
        state.rightPoints = 0
        state.leftGames = 5
        state.rightGames = 4

        let result = TennisMatchReducer().reduce(state: state, intent: .pointWon(.left), at: 1)

        XCTAssertTrue(result.events.contains(.pointScored(side: .left, left: 4, right: 0)))
        XCTAssertTrue(result.events.contains(.gameCompleted(winner: .left, leftGames: 6, rightGames: 4, tieBreak: false)))
        XCTAssertTrue(result.events.contains(.setCompleted(
            winner: .left,
            setNumber: 1,
            leftGames: 6,
            rightGames: 4,
            leftSets: 1,
            rightSets: 0
        )))
        XCTAssertEqual(result.state.leftPoints, 0)
        XCTAssertEqual(result.state.leftGames, 0)
        XCTAssertEqual(result.state.leftSets, 1)
    }

    func testTennisDoublesResumeKeepsAllFourPlayerIdentities() async throws {
        let resumeRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("tennis-doubles-resume-\(UUID().uuidString)", isDirectory: true)
        let resumeRepository = ResumeSessionRepository(rootURL: resumeRoot)
        defer { try? FileManager.default.removeItem(at: resumeRoot) }

        let state = TennisMatchState(
            leftName: "红队",
            rightName: "蓝队",
            doublesPlayerNames: ["红A", "蓝A", "红B", "蓝B"]
        )
        let store = TennisSessionStore(
            gameType: .tennisDoubles,
            state: state,
            resumeRepository: resumeRepository
        )
        store.persistSnapshot()
        let flushed = expectation(description: "tennis doubles resume flushed")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 2)

        let bundle = try await resumeRepository.loadResumeBundle(
            sessionId: store.sessionId,
            as: ScoreSessionResumeBundle<TennisMatchState, TennisMatchEvent, TennisMatchIntent>.self
        )
        XCTAssertEqual(bundle?.currentSession.participants.map(\.name), ["红A", "蓝A", "红B", "蓝B"])
    }

    func testCourtBreakRestorationIgnoresRepeatedCountdownAndClearsStoppedBreak() throws {
        let saved = OfficialBreakState(
            sport: .tennis, kind: .changeover, durationSeconds: 90, nowMilliseconds: 1_000
        )
        var local = CourtBreakRestoration.restore(saved, nowMilliseconds: 6_500)
        XCTAssertEqual(local.state?.remainingSeconds, 85)
        XCTAssertTrue(local.inputFrozen)
        XCTAssertNil(CourtBreakRestoration.replacement(for: local.state, from: saved, nowMilliseconds: 9_000))

        var stopped = saved
        stopped.isRunning = false
        let cleared = try XCTUnwrap(CourtBreakRestoration.replacement(for: local.state, from: stopped))
        XCTAssertNil(cleared.state)
        XCTAssertFalse(cleared.inputFrozen)
        XCTAssertTrue(local.undo())
        XCTAssertNil(local.state)
    }

    func testCourtBreakRestorationReplacesExpiredCountdownWithMedicalCountUp() throws {
        let saved = OfficialBreakState(
            sport: .badminton, kind: .gameBreak, durationSeconds: 10, nowMilliseconds: 1_000
        )
        let expired = CourtBreakRestoration.restore(saved, nowMilliseconds: 11_000)
        XCTAssertFalse(expired.inputFrozen)
        let medical = OfficialBreakState(
            sport: .badminton, kind: .medical, durationSeconds: 0, source: .administrative,
            nowMilliseconds: 12_000, countUp: true
        )
        let resumed = try XCTUnwrap(CourtBreakRestoration.replacement(
            for: expired.state, from: medical, nowMilliseconds: 25_100
        ))
        XCTAssertEqual(resumed.state?.elapsedSeconds, 13)
        XCTAssertTrue(resumed.inputFrozen)
    }

    func testCourtLinkedMatchReplacementOnlyAdvancesGeneration() throws {
        let store = RallySessionStore(
            leftName: "A", rightName: "B", gameType: .foosball, rules: .foosball(maxSets: 3)
        )
        let state = store.state
        XCTAssertNil(store.replacementForLinkedMatch(generation: 2, state: state))
        XCTAssertNotNil(store.replacementForLinkedMatch(generation: 2, state: state, startsNewMatch: true))
        XCTAssertTrue(store.applyLinkedProjection(state, detailedActions: [], revision: 7, matchGeneration: 2))
        XCTAssertNil(store.replacementForLinkedMatch(generation: 1, state: state, startsNewMatch: true))
        XCTAssertNil(store.replacementForLinkedMatch(generation: 2, state: state))
        let next = try XCTUnwrap(store.replacementForLinkedMatch(generation: 3, state: state))
        XCTAssertNotEqual(next.sessionId, store.sessionId)
        XCTAssertTrue(next.isManagedByLink)
        XCTAssertEqual(next.state, state)
    }

    func testCourtProjectionInstallsBeforeRefreshAndCommitsIdenticalStateRevisions() {
        var store = TennisSessionStore(
            gameType: .tennis,
            state: TennisMatchState(leftName: "A", rightName: "B", rules: .init(maxSets: 3))
        )
        let state = store.state
        let sessionID = UUID()
        var callbacks: [String] = []
        func receive(_ revision: UInt64) -> Bool {
            let update = PhoneWatchLinkService.LinkedSnapshotUpdate(
                sessionId: sessionID, revision: revision, matchGeneration: 2,
                snapshot: .tennis(state), detailedActions: []
            )
            return store.applyCourtUpdate(update, state: state, startsNewMatch: true, installFreshStore: { fresh in
                callbacks.append("install")
                store = fresh
            }) {
                XCTAssertEqual(store.linkedMatchGeneration, 2)
                callbacks.append("refresh")
            }
        }
        XCTAssertTrue(receive(1))
        XCTAssertTrue(receive(3))
        XCTAssertFalse(receive(2))
        XCTAssertEqual(callbacks, ["install", "refresh"])
    }

    func testFreshMatchStoresUseNewSessionIDsAndPreserveConfiguration() {
        let rally = RallySessionStore(
            leftName: "Red A/Red B",
            rightName: "Blue A/Blue B",
            gameType: .foosballDoubles,
            rules: .foosball(maxSets: 5),
            participants: participants,
            openingServer: .right,
            voiceAnnouncementEnabled: true,
            showMatchTimeEnabled: true
        )
        let freshRally = rally.makeFreshMatchStore()
        XCTAssertNotEqual(freshRally.sessionId, rally.sessionId)
        XCTAssertEqual(freshRally.state.rules, rally.state.rules)
        XCTAssertEqual(freshRally.state.doubles?.playerNames, rally.state.doubles?.playerNames)
        XCTAssertEqual(freshRally.state.openingServerSide, .right)
        XCTAssertTrue(freshRally.voiceAnnouncementEnabled)
        XCTAssertTrue(freshRally.showMatchTimeEnabled)

        let tennisState = TennisMatchState(
            leftName: "Red A/Red B",
            rightName: "Blue A/Blue B",
            rules: .init(maxSets: 5, tieBreakPoints: 10),
            openingServer: .right,
            doublesPlayerNames: ["Red A", "Blue A", "Red B", "Blue B"]
        )
        let tennis = TennisSessionStore(
            gameType: .tennisDoubles,
            state: tennisState,
            voiceAnnouncementEnabled: true
        )
        let freshTennis = tennis.makeFreshMatchStore()
        XCTAssertNotEqual(freshTennis.sessionId, tennis.sessionId)
        XCTAssertEqual(freshTennis.state.rules, tennis.state.rules)
        XCTAssertEqual(freshTennis.state.doublesPlayerNames, tennis.state.doublesPlayerNames)
        XCTAssertEqual(freshTennis.state.openingServerSide, .right)
        XCTAssertTrue(freshTennis.voiceAnnouncementEnabled)

        let basketball = BasketballSessionStore(
            leftName: "Home",
            rightName: "Away",
            gameMode: .threeXThree,
            ruleSet: .nba
        )
        let freshBasketball = basketball.makeFreshMatchStore()
        XCTAssertNotEqual(freshBasketball.sessionId, basketball.sessionId)
        XCTAssertEqual(freshBasketball.state.leftName, "Home")
        XCTAssertEqual(freshBasketball.state.rightName, "Away")
        XCTAssertEqual(freshBasketball.state.gameMode, .threeXThree)
        XCTAssertEqual(freshBasketball.state.ruleSet, .nba)
    }

    func testRallyAndTennisPresentationMetadataSurvivesLiveResume() async throws {
        let rally = RallySessionStore(
            leftName: "A",
            rightName: "B",
            gameType: .pingpong,
            rules: .pingPong(),
            voiceAnnouncementEnabled: true,
            showMatchTimeEnabled: true
        )
        let tennis = TennisSessionStore(
            leftName: "A",
            rightName: "B",
            voiceAnnouncementEnabled: true
        )
        defer {
            Task {
                try? await ResumeSessionRepository().remove(sessionId: rally.sessionId)
                try? await ResumeSessionRepository().remove(sessionId: tennis.sessionId)
            }
        }

        let rallySaved = expectation(description: "rally presentation metadata saved")
        rally.persistSnapshot { success in
            XCTAssertTrue(success)
            rallySaved.fulfill()
        }
        let tennisSaved = expectation(description: "tennis presentation metadata saved")
        tennis.persistSnapshot { success in
            XCTAssertTrue(success)
            tennisSaved.fulfill()
        }
        await fulfillment(of: [rallySaved, tennisSaved], timeout: 2)

        let restoredRally = try XCTUnwrap(RallySessionStore(restoring: rally.sessionId))
        XCTAssertTrue(restoredRally.voiceAnnouncementEnabled)
        XCTAssertTrue(restoredRally.showMatchTimeEnabled)
        let restoredTennis = try XCTUnwrap(TennisSessionStore(restoring: tennis.sessionId))
        XCTAssertTrue(restoredTennis.voiceAnnouncementEnabled)

        restoredRally.setVoiceAnnouncementEnabled(false)
        restoredRally.setShowMatchTimeEnabled(false)
        restoredTennis.setVoiceAnnouncementEnabled(false)
        let rallyFlushed = expectation(description: "rally presentation metadata updated")
        restoredRally.flush { rallyFlushed.fulfill() }
        let tennisFlushed = expectation(description: "tennis presentation metadata updated")
        restoredTennis.flush { tennisFlushed.fulfill() }
        await fulfillment(of: [rallyFlushed, tennisFlushed], timeout: 2)

        XCTAssertFalse(try XCTUnwrap(RallySessionStore(restoring: rally.sessionId)).voiceAnnouncementEnabled)
        XCTAssertFalse(try XCTUnwrap(RallySessionStore(restoring: rally.sessionId)).showMatchTimeEnabled)
        XCTAssertFalse(try XCTUnwrap(TennisSessionStore(restoring: tennis.sessionId)).voiceAnnouncementEnabled)
    }

    func testThreeXThreeRapidScoringStopsAtTargetAndFinalSaveIsReusable() async {
        let resumeRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("three-basketball-rapid-score-\(UUID().uuidString)", isDirectory: true)
        let resumeRepository = ResumeSessionRepository(rootURL: resumeRoot)
        let store = BasketballSessionStore(
            leftName: "Home",
            rightName: "Away",
            gameMode: .threeXThree,
            resumeRepository: resumeRepository
        )
        defer {
            _ = ScoreboardRecordManager.shared.deleteRecord(store.sessionId.uuidString)
            try? FileManager.default.removeItem(at: resumeRoot)
        }

        for _ in 0..<30 {
            store.send(.addPoints(side: .left, points: 1))
        }

        let flushed = expectation(description: "rapid 3x3 scores persisted")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 5)

        XCTAssertTrue(store.state.finished)
        XCTAssertEqual(store.state.leftScore, 21)
        XCTAssertEqual(store.state.rightScore, 0)
        XCTAssertEqual(store.actionTimeline.count, 21)
        XCTAssertEqual(
            ScoreboardRecordManager.shared.getRecordById(store.sessionId.uuidString)?.team1FinalScore,
            21
        )

        let firstReuse = expectation(description: "first final snapshot reused")
        let secondReuse = expectation(description: "second final snapshot reused")
        store.persistSnapshot { success in
            XCTAssertTrue(success)
            firstReuse.fulfill()
        }
        store.persistSnapshot { success in
            XCTAssertTrue(success)
            secondReuse.fulfill()
        }
        await fulfillment(of: [firstReuse, secondReuse], timeout: 2)
    }

    func testFiveVFiveRapidScoringAfterFinishDoesNotCreateDuplicateActions() async {
        let resumeRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("basketball-rapid-score-\(UUID().uuidString)", isDirectory: true)
        let resumeRepository = ResumeSessionRepository(rootURL: resumeRoot)
        let store = BasketballSessionStore(
            leftName: "Home",
            rightName: "Away",
            gameMode: .fiveVFive,
            resumeRepository: resumeRepository
        )
        defer {
            _ = ScoreboardRecordManager.shared.deleteRecord(store.sessionId.uuidString)
            try? FileManager.default.removeItem(at: resumeRoot)
        }

        store.send(.addPoints(side: .left, points: 3))
        store.send(.finish)
        for _ in 0..<12 {
            store.send(.addPoints(side: .left, points: 3))
        }

        let flushed = expectation(description: "rapid basketball finish persisted")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 5)

        XCTAssertTrue(store.state.finished)
        XCTAssertEqual(store.state.leftScore, 3)
        XCTAssertEqual(store.actionTimeline.count, 2)
        XCTAssertEqual(store.actionTimeline.last?.type, .matchFinished)
        XCTAssertEqual(
            ScoreboardRecordManager.shared.getRecordById(store.sessionId.uuidString)?.team1FinalScore,
            3
        )

        let finalSave = expectation(description: "final basketball snapshot reused")
        store.persistSnapshot { success in
            XCTAssertTrue(success)
            finalSave.fulfill()
        }
        await fulfillment(of: [finalSave], timeout: 2)
    }

    func testBasketballUndoRestoresPersistedRecordCheckpointWithoutGhostPeriod() async throws {
        let repository = ResumeSessionRepository()
        let store = BasketballSessionStore(
            leftName: "Home",
            rightName: "Away",
            gameMode: .fiveVFive
        )
        defer {
            _ = ScoreboardRecordManager.shared.deleteRecord(store.sessionId.uuidString)
            Task { try? await repository.remove(sessionId: store.sessionId) }
        }

        store.send(.addPoints(side: .left, points: 2))
        store.send(.enterOvertime)
        let initiallySaved = expectation(description: "basketball undo checkpoints persisted")
        store.flush { initiallySaved.fulfill() }
        await fulfillment(of: [initiallySaved], timeout: 2)

        XCTAssertEqual(store.actionTimeline.map(\.type), [.scoreChanged, .periodFinished])
        let savedBundle = try await repository.loadResumeBundle(
            sessionId: store.sessionId,
            as: ScoreSessionResumeBundle<
                BasketballMatchState,
                BasketballMatchEvent,
                BasketballMatchIntent
            >.self
        )
        let savedContext = try XCTUnwrap(ScoreSessionRecordContext.decode(savedBundle?.auxiliaryPayload))
        XCTAssertEqual(savedContext.undoCheckpoints.count, 2)

        let restored = try XCTUnwrap(BasketballSessionStore(restoring: store.sessionId))
        XCTAssertTrue(restored.state.isOvertime)
        let undone = expectation(description: "restored basketball period undone")
        restored.undo { success in
            XCTAssertTrue(success)
            undone.fulfill()
        }
        await fulfillment(of: [undone], timeout: 2)

        XCTAssertFalse(restored.state.isOvertime)
        XCTAssertEqual(restored.state.leftScore, 2)
        XCTAssertEqual(restored.actionTimeline.map(\.type), [.scoreChanged])

        restored.send(.finish)
        let finished = expectation(description: "basketball record committed after undo")
        restored.flush { finished.fulfill() }
        await fulfillment(of: [finished], timeout: 2)

        let record = try XCTUnwrap(
            ScoreboardRecordManager.shared.getRecordById(store.sessionId.uuidString)
        )
        let recordedActions = try XCTUnwrap(record.detailedActions)
        XCTAssertEqual(recordedActions.map(\.type), [.scoreChanged, .matchFinished])
        XCTAssertFalse(recordedActions.contains(where: { $0.type == .periodFinished }))
        XCTAssertTrue(
            record.setResults?.isEmpty == true,
            "An undone overtime/period must not survive in set results"
        )
    }

    func testBasketballRematchKeepsCustomDurationsAndStartsClockAgain() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("basketball-rematch-" + UUID().uuidString)
        let repository = ResumeSessionRepository(rootURL: root)
        let finished = BasketballSessionStore(leftName: "H", rightName: "A",
            ruleSet: .custom, periodDurationSeconds: 900, overtimeDurationSeconds: 180, resumeRepository: repository)
        let records = ScoreboardRecordManager.shared
        var freshID: UUID?
        defer {
            _ = records.deleteRecord(finished.sessionId.uuidString)
            if let freshID { _ = records.deleteRecord(freshID.uuidString) }
            try? FileManager.default.removeItem(at: root)
        }
        finished.send(.selectPeriod(2))
        finished.send(.addPoints(side: .left, points: 2))
        finished.send(.finish)
        let fresh = finished.makeFreshMatchStore()
        freshID = fresh.sessionId
        defer { fresh.stopClock() }
        XCTAssertNotEqual(fresh.sessionId, finished.sessionId)
        XCTAssertEqual(fresh.state.currentPeriod, 1)
        XCTAssertEqual(fresh.state.leftScore, 0)
        XCTAssertEqual(fresh.state.rightScore, 0)
        XCTAssertEqual(fresh.state.ruleSet, .custom)
        XCTAssertEqual(fresh.state.gameTimeSeconds, 900)
        XCTAssertEqual(fresh.state.overtimeDurationSeconds, 180)
        XCTAssertFalse(fresh.state.gameRunning)
        fresh.startClock()
        fresh.send(.setClockRunning(true))
        for _ in 0..<30 where fresh.state.gameTimeSeconds == 900 {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertLessThan(fresh.state.gameTimeSeconds, 900)
        XCTAssertLessThan(fresh.state.shotTimeSeconds, 24)
        let saved = expectation(description: "both matches persisted")
        fresh.flush { finished.flush { saved.fulfill() } }
        await fulfillment(of: [saved], timeout: 4)
    }

    func testThreeOnThreeRematchStartsBothClocksAfterWinningAtTwentyOne() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("three-on-three-rematch-" + UUID().uuidString)
        let repository = ResumeSessionRepository(rootURL: root)
        let finished = BasketballSessionStore(leftName: "H", rightName: "A",
            gameMode: .threeXThree, resumeRepository: repository)
        finished.send(.adjustScore(side: .left, delta: 20))
        finished.send(.addPoints(side: .left, points: 1))
        let fresh = finished.makeFreshMatchStore()
        defer {
            fresh.stopClock()
            _ = ScoreboardRecordManager.shared.deleteRecord(finished.sessionId.uuidString)
            _ = ScoreboardRecordManager.shared.deleteRecord(fresh.sessionId.uuidString)
            try? FileManager.default.removeItem(at: root)
        }
        XCTAssertTrue(finished.state.finished)
        XCTAssertEqual(finished.state.leftScore, 21)
        XCTAssertEqual(fresh.state.gameMode, .threeXThree)
        XCTAssertEqual(fresh.state.leftScore, 0)
        XCTAssertEqual(fresh.state.rightScore, 0)
        XCTAssertEqual(fresh.state.gameTimeSeconds, 600)
        XCTAssertEqual(fresh.state.shotTimeSeconds, 12)
        XCTAssertFalse(fresh.state.gameRunning)
        fresh.startClock()
        fresh.send(.setClockRunning(true))
        for _ in 0..<30 where fresh.state.gameTimeSeconds == 600 {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertLessThan(fresh.state.gameTimeSeconds, 600)
        XCTAssertLessThan(fresh.state.shotTimeSeconds, 12)
        let saved = expectation(description: "both 3x3 matches persisted")
        fresh.flush { finished.flush { saved.fulfill() } }
        await fulfillment(of: [saved], timeout: 4)
    }

    func testBasketballSecondOvertimeClockAndUndoKeepSixthPeriodBoundary() {
        let store = BasketballSessionStore(leftName: "H", rightName: "A")
        store.send(.selectPeriod(4))
        for _ in 0..<2 {
            store.send(.setClockRunning(true), recordsUndo: false)
            store.send(.advanceClock(milliseconds: store.state.gameTimeMs), recordsUndo: false)
            store.send(.advanceToNextPeriod)
        }
        XCTAssertTrue(store.state.isOvertime)
        store.send(.addPoints(side: .left, points: 2))
        XCTAssertEqual(store.actionTimeline.last?.periodNumber, 6)
        store.send(.setClockRunning(true), recordsUndo: false)
        store.send(.advanceClock(milliseconds: store.state.gameTimeMs), recordsUndo: false)
        func boundaries() -> [Int] {
            store.actionTimeline.filter { $0.operationCode == "basketball_period_end" }.compactMap(\.periodNumber)
        }
        XCTAssertEqual(boundaries(), [4, 5, 6])
        store.undo()
        XCTAssertEqual(store.state.leftScore, 0)
        XCTAssertEqual(boundaries(), [4, 5, 6])
        XCTAssertEqual(store.actionTimeline.last?.scores, [0, 0])
    }

    func testBasketballScoreUndoKeepsStartedClockAfterCustomTimingEdit() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("basketball-timing-undo-" + UUID().uuidString)
        let repository = ResumeSessionRepository(rootURL: root)
        let store = BasketballSessionStore(leftName: "H", rightName: "A", gameMode: .fiveVFive,
            ruleSet: .custom, periodDurationSeconds: 900, overtimeDurationSeconds: 420, resumeRepository: repository)
        let prefs = PreferencesManager.shared
        let savedPrefs = (prefs.basketballRuleSet, prefs.basketballPeriodSeconds, prefs.basketballOvertimeSeconds)
        defer {
            try? FileManager.default.removeItem(at: root)
            prefs.basketballRuleSet = savedPrefs.0
            prefs.basketballPeriodSeconds = savedPrefs.1
            prefs.basketballOvertimeSeconds = savedPrefs.2
        }
        store.send(.addPoints(side: .left, points: 2))
        store.send(.setClockRunning(true), recordsUndo: false)
        store.send(.setClockRunning(false), recordsUndo: false)
        store.send(.setTiming(periodSeconds: 1200, overtimeSeconds: 180, resetCurrentClock: false), recordsUndo: false)
        let ready = expectation(description: "timing edit persisted")
        store.flush { ready.fulfill() }
        await fulfillment(of: [ready], timeout: 3)
        XCTAssertTrue(store.basketballClockStarted)
        let undone = expectation(description: "score undone")
        store.undo { success in
            XCTAssertTrue(success)
            // undo 回调只表示内存状态已恢复，等待异步写入后再清理临时目录。
            store.flush { undone.fulfill() }
        }
        await fulfillment(of: [undone], timeout: 3)
        XCTAssertEqual(store.state.leftScore, 0)
        XCTAssertEqual(store.state.ruleSet, .custom)
        XCTAssertEqual(store.state.periodDurationSeconds, 1200)
        XCTAssertEqual(store.state.overtimeDurationSeconds, 180)
        XCTAssertTrue(store.basketballClockStarted, "Undo must not turn an already-started game into the pregame display")
    }

    func testBasketballClockUndoKeepsPreMatchTimingConfiguration() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("basketball-clock-undo-" + UUID().uuidString)
        let repository = ResumeSessionRepository(rootURL: root)
        let store = BasketballSessionStore(leftName: "H", rightName: "A", ruleSet: .custom,
            periodDurationSeconds: 1200, overtimeDurationSeconds: 180, resumeRepository: repository)
        let prefs = PreferencesManager.shared
        let savedPrefs = (prefs.basketballRuleSet, prefs.basketballPeriodSeconds, prefs.basketballOvertimeSeconds)
        defer {
            try? FileManager.default.removeItem(at: root)
            prefs.basketballRuleSet = savedPrefs.0; prefs.basketballPeriodSeconds = savedPrefs.1; prefs.basketballOvertimeSeconds = savedPrefs.2
        }
        store.send(.setClockRunning(true))
        store.send(.setClockRunning(false), recordsUndo: false)
        let saved = expectation(description: "pre-match configuration preserved")
        store.flush { saved.fulfill() }
        await fulfillment(of: [saved], timeout: 3)
        let undone = expectation(description: "clock action undone")
        store.undo { success in
            XCTAssertTrue(success)
            // undo 回调只表示内存状态已恢复，等待异步写入后再清理临时目录。
            store.flush { undone.fulfill() }
        }
        await fulfillment(of: [undone], timeout: 3)
        XCTAssertEqual(store.state.ruleSet, .custom)
        XCTAssertEqual(store.state.periodDurationSeconds, 1200)
        XCTAssertEqual(store.state.overtimeDurationSeconds, 180)
        XCTAssertEqual(store.state.leftTimeouts, 2)
        XCTAssertFalse(store.basketballClockStarted)
    }

    func testBasketballCatchUpBackdatesAutomaticFinish() async throws {
        let store = BasketballSessionStore(leftName: "H", rightName: "A", gameMode: .threeXThree)
        defer { _ = ScoreboardRecordManager.shared.deleteRecord(store.sessionId.uuidString) }
        store.send(.addPoints(side: .left, points: 1))
        store.send(.setClockRunning(true))
        let duration = store.state.gameTimeSeconds
        let wallNow = Int64(Date().timeIntervalSince1970 * 1_000) + Int64(duration + 12) * 1_000
        store.refreshClockFromAnchor(at: ContinuousClock.now.advanced(by: .seconds(duration + 12)),
                                     wallClockMilliseconds: wallNow)

        let saved = expectation(description: "Automatically finished record was saved")
        store.flush { saved.fulfill() }
        await fulfillment(of: [saved], timeout: 3)
        XCTAssertTrue(store.state.finished)
        let record = try XCTUnwrap(ScoreboardRecordManager.shared.getRecordById(store.sessionId.uuidString))
        let endTime = try XCTUnwrap(record.endTime)
        let snapshot = try XCTUnwrap(record.stateSnapshot)
        let session = try JSONDecoder().decode(ScoreSession<BasketballMatchState, BasketballMatchEvent>.self, from: snapshot)
        guard case .stateChanged(let finishTime, .advanceClock(let elapsed), _, let final)? = session.events.last,
              elapsed >= duration * 1_000, final.finished else {
            return XCTFail("The final tick must record the finish")
        }
        XCTAssertEqual(Double(wallNow - finishTime), 12_000, accuracy: 500)
        // Record dates are encoded at second precision.
        XCTAssertLessThan(abs(endTime.timeIntervalSince1970 - Double(finishTime) / 1_000), 1)
    }

    func testBasketballClockUndoKeepsOnlyTheTicksAtItsRestoredBoundary() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("basketball-clock-ticks-" + UUID().uuidString)
        let repository = ResumeSessionRepository(rootURL: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = BasketballSessionStore(leftName: "H", rightName: "A", resumeRepository: repository)
        store.send(.setClockRunning(true))
        store.send(.tickClock, recordsUndo: false)
        store.send(.addPoints(side: .left, points: 2))
        store.send(.tickClock, recordsUndo: false)
        store.undo()
        XCTAssertEqual(store.state.gameTimeSeconds, 598)
        store.undo()
        XCTAssertEqual(store.state.gameTimeSeconds, 600)

        let saved = expectation(description: "Restored clock and tick count were saved")
        store.flush { saved.fulfill() }
        await fulfillment(of: [saved], timeout: 3)
        let bundle = try await repository.loadResumeBundle(
            sessionId: store.sessionId,
            as: ScoreSessionResumeBundle<BasketballMatchState, BasketballMatchEvent, BasketballMatchIntent>.self
        )
        XCTAssertEqual(ScoreSessionRecordContext.decode(bundle?.auxiliaryPayload)?.basketballClockTicks, 0)
    }

    func testBasketballLegacyTimingIntentAfterFinishDoesNotChangePreferences() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("basketball-rejected-timing-" + UUID().uuidString)
        let repository = ResumeSessionRepository(rootURL: root)
        let store = BasketballSessionStore(leftName: "H", rightName: "A", ruleSet: .fiba, resumeRepository: repository)
        let prefs = PreferencesManager.shared
        let savedPrefs = (prefs.basketballRuleSet, prefs.basketballPeriodSeconds, prefs.basketballOvertimeSeconds)
        prefs.basketballRuleSet = "fiba"; prefs.basketballPeriodSeconds = 600; prefs.basketballOvertimeSeconds = 300
        defer {
            _ = ScoreboardRecordManager.shared.deleteRecord(store.sessionId.uuidString)
            try? FileManager.default.removeItem(at: root)
            prefs.basketballRuleSet = savedPrefs.0; prefs.basketballPeriodSeconds = savedPrefs.1; prefs.basketballOvertimeSeconds = savedPrefs.2
        }
        store.send(.finish)
        let finished = expectation(description: "game finished")
        store.flush { finished.fulfill() }
        await fulfillment(of: [finished], timeout: 3)
        store.send(.setTiming(periodSeconds: 1200, overtimeSeconds: 180, resetCurrentClock: true), recordsUndo: false)
        let rejected = expectation(description: "rejected edit processed")
        store.flush { rejected.fulfill() }
        await fulfillment(of: [rejected], timeout: 3)
        XCTAssertTrue(store.state.finished)
        XCTAssertEqual(prefs.basketballRuleSet, "fiba")
        XCTAssertEqual(prefs.basketballPeriodSeconds, 600)
        XCTAssertEqual(prefs.basketballOvertimeSeconds, 300)
    }

    func testBasketballClockStartedPersistsAndFollowsResetUndo() async throws {
        let repository = ResumeSessionRepository()
        let store = BasketballSessionStore(
            leftName: "Home",
            rightName: "Away",
            gameMode: .fiveVFive
        )
        defer {
            Task { try? await repository.remove(sessionId: store.sessionId) }
        }

        XCTAssertFalse(store.basketballClockStarted)

        store.send(.addPoints(side: .left, points: 2))
        let scored = expectation(description: "basketball score before clock persisted")
        store.flush { scored.fulfill() }
        await fulfillment(of: [scored], timeout: 2)
        XCTAssertFalse(store.basketballClockStarted, "Scoring alone must not mark the clock as started")

        store.send(.setClockRunning(true))
        store.send(.setClockRunning(false))
        let paused = expectation(description: "basketball first clock start persisted")
        store.flush { paused.fulfill() }
        await fulfillment(of: [paused], timeout: 2)
        XCTAssertTrue(store.basketballClockStarted)

        let restored = try XCTUnwrap(BasketballSessionStore(restoring: store.sessionId))
        XCTAssertTrue(restored.basketballClockStarted)

        restored.send(.reset)
        let reset = expectation(description: "basketball clock reset persisted")
        restored.flush { reset.fulfill() }
        await fulfillment(of: [reset], timeout: 2)
        XCTAssertFalse(restored.basketballClockStarted)

        let undone = expectation(description: "basketball clock reset undone")
        restored.undo { success in
            XCTAssertTrue(success)
            restored.flush { undone.fulfill() }
        }
        await fulfillment(of: [undone], timeout: 2)
        XCTAssertTrue(restored.basketballClockStarted)
    }

    func testRallyUndoRestoresTerminalPointRecordGroupAtomicallyAcrossResume() async throws {
        let repository = ResumeSessionRepository()
        var state = RallyMatchEngine.initial(
            leftName: "A",
            rightName: "B",
            rules: .pingPong(maxSets: 3)
        )
        state.leftPoints = 10
        state.rightPoints = 4
        let store = RallySessionStore(gameType: .pingpong, state: state)
        defer {
            _ = ScoreboardRecordManager.shared.deleteRecord(store.sessionId.uuidString)
            Task { try? await repository.remove(sessionId: store.sessionId) }
        }

        let scored = expectation(description: "rally terminal point recorded")
        store.send(.pointWon(.left)) { _ in scored.fulfill() }
        await fulfillment(of: [scored], timeout: 2)
        let saved = expectation(description: "rally record checkpoint saved")
        store.flush { saved.fulfill() }
        await fulfillment(of: [saved], timeout: 2)

        XCTAssertEqual(store.state.leftSets, 1)
        XCTAssertTrue(store.actionTimeline.contains { $0.operationCode == "point" })
        XCTAssertTrue(store.actionTimeline.contains { $0.operationCode == "set_completed" })
        XCTAssertEqual(store.completedSetScores, [.init(leftGames: 11, rightGames: 4)])

        let restored = try XCTUnwrap(RallySessionStore(restoring: store.sessionId))
        let undone = expectation(description: "restored rally terminal group undone")
        restored.undo { success in
            XCTAssertTrue(success)
            undone.fulfill()
        }
        await fulfillment(of: [undone], timeout: 2)

        XCTAssertEqual(restored.state.leftPoints, 10)
        XCTAssertEqual(restored.state.rightPoints, 4)
        XCTAssertEqual(restored.state.leftSets, 0)
        XCTAssertTrue(restored.actionTimeline.isEmpty)
        XCTAssertTrue(restored.completedSetScores.isEmpty)
    }

    func testTennisUndoRestoresPointGameAndSetRecordGroupAtomicallyAcrossResume() async throws {
        let repository = ResumeSessionRepository()
        var state = TennisMatchState(
            leftName: "A",
            rightName: "B",
            rules: .init(maxSets: 3, gamesPerSet: 6, autoChangeSides: false)
        )
        state.leftPoints = 3
        state.rightPoints = 0
        state.leftGames = 5
        state.rightGames = 4
        let store = TennisSessionStore(gameType: .tennis, state: state)
        defer {
            _ = ScoreboardRecordManager.shared.deleteRecord(store.sessionId.uuidString)
            Task { try? await repository.remove(sessionId: store.sessionId) }
        }

        let scored = expectation(description: "tennis terminal point recorded")
        store.send(.pointWon(.left)) { _ in scored.fulfill() }
        await fulfillment(of: [scored], timeout: 2)
        let saved = expectation(description: "tennis record checkpoint saved")
        store.flush { saved.fulfill() }
        await fulfillment(of: [saved], timeout: 2)

        XCTAssertEqual(
            store.actionTimeline.map(\.operationCode),
            ["point", "game_completed", "set_completed"]
        )
        XCTAssertEqual(store.completedSetScores, [.init(leftGames: 6, rightGames: 4)])

        let restored = try XCTUnwrap(TennisSessionStore(restoring: store.sessionId))
        let undone = expectation(description: "restored tennis terminal group undone")
        restored.undo { success in
            XCTAssertTrue(success)
            undone.fulfill()
        }
        await fulfillment(of: [undone], timeout: 2)

        XCTAssertEqual(restored.state.leftPoints, 3)
        XCTAssertEqual(restored.state.rightPoints, 0)
        XCTAssertEqual(restored.state.leftGames, 5)
        XCTAssertEqual(restored.state.rightGames, 4)
        XCTAssertEqual(restored.state.leftSets, 0)
        XCTAssertTrue(restored.actionTimeline.isEmpty)
        XCTAssertTrue(restored.completedSetScores.isEmpty)
    }

    func testRallyUndoRemovesOnlyTheLatestTableTennisAdministrativeRecord() async {
        let repository = ResumeSessionRepository()
        let store = RallySessionStore(
            leftName: "A",
            rightName: "B",
            gameType: .pingpong,
            rules: .pingPong()
        )
        defer {
            _ = ScoreboardRecordManager.shared.deleteRecord(store.sessionId.uuidString)
            Task { try? await repository.remove(sessionId: store.sessionId) }
        }

        let point = expectation(description: "point recorded before card")
        store.send(.pointWon(.left)) { _ in point.fulfill() }
        await fulfillment(of: [point], timeout: 2)
        let yellow = expectation(description: "yellow card recorded")
        store.send(.pingPongAdministrativeAction(type: .yellowCard, side: .right)) { _ in yellow.fulfill() }
        await fulfillment(of: [yellow], timeout: 2)
        let card = expectation(description: "red card and penalty point recorded")
        store.send(.pingPongAdministrativeAction(type: .redCard, side: .right)) { _ in card.fulfill() }
        await fulfillment(of: [card], timeout: 2)

        XCTAssertEqual(store.state.leftPoints, 2)
        XCTAssertEqual(store.actionTimeline.map(\.operationCode), ["point", "yellow_card", "red_card", "point"])
        XCTAssertTrue(store.state.pingPongAdministrativeStatus(for: .right).hasYellowCard)
        let undone = expectation(description: "red card undone")
        store.undo { success in
            XCTAssertTrue(success)
            undone.fulfill()
        }
        await fulfillment(of: [undone], timeout: 2)

        XCTAssertEqual(store.state.leftPoints, 1)
        XCTAssertEqual(store.state.pingPongAdministrativeStatus(for: .right).redCardCount, 0)
        XCTAssertTrue(store.state.pingPongAdministrativeStatus(for: .right).hasYellowCard)
        XCTAssertEqual(store.actionTimeline.map(\.operationCode), ["point", "yellow_card"])
    }

    func testShuttlecockTeamProjectionUsesAllSixConfiguredPlayers() {
        let names = ["红 A", "红 B", "红 C", "蓝 A", "蓝 B", "蓝 C"]
        let state = RallyMatchEngine.initial(
            leftName: "红队",
            rightName: "蓝队",
            rules: .shuttlecock(),
            competitionFormat: .team,
            competitionPlayerNames: names
        )
        XCTAssertEqual(
            RallyDisplayProjectionResolver.teamCourtRoster(gameType: .shuttlecock, state: state),
            names
        )
        XCTAssertNil(RallyDisplayProjectionResolver.teamCourtRoster(gameType: .badminton, state: state))
    }

    func testTableTennisForfeitPersistsWinnerAndUndoRestoresLivePenaltyState() async {
        let repository = ResumeSessionRepository()
        let store = RallySessionStore(leftName: "A", rightName: "B", gameType: .pingpong, rules: .pingPong())
        defer {
            _ = ScoreboardRecordManager.shared.deleteRecord(store.sessionId.uuidString)
            Task { try? await repository.remove(sessionId: store.sessionId) }
        }

        for (index, intent) in [
            RallyMatchIntent.pingPongAdministrativeAction(type: .yellowCard, side: .left),
            .pingPongAdministrativeAction(type: .redCard, side: .left),
            .pingPongAdministrativeAction(type: .redCard, side: .left),
            .pingPongForfeit(side: .left)
        ].enumerated() {
            let applied = expectation(description: "penalty step \(index)")
            store.send(intent) { _ in applied.fulfill() }
            await fulfillment(of: [applied], timeout: 2)
        }
        let flushed = expectation(description: "forfeit persisted")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 2)

        XCTAssertTrue(store.state.finished)
        XCTAssertEqual(store.state.pingPongForfeitSide, .left)
        let record = ScoreboardRecordManager.shared.getRecordById(store.sessionId.uuidString)
        XCTAssertEqual(record?.winner, "right")
        XCTAssertEqual(record?.detailedActions?.suffix(2).map(\.operationCode), ["forfeit", "finish"])
        XCTAssertEqual(record?.team1SetScore, 0)
        XCTAssertEqual(record?.team2SetScore, 3)
        XCTAssertEqual(record?.detailedActions?.last?.setScores, [0, 3])
        XCTAssertTrue(record?.setResults?.isEmpty ?? true)

        let undone = expectation(description: "forfeit undone")
        store.undo { success in
            XCTAssertTrue(success)
            undone.fulfill()
        }
        await fulfillment(of: [undone], timeout: 2)
        XCTAssertFalse(store.state.finished)
        XCTAssertNil(store.state.pingPongForfeitSide)
        XCTAssertEqual(store.state.rightSets, 0)
        XCTAssertEqual(store.state.leftSets, 0)
        XCTAssertEqual(store.state.pingPongAdministrativeStatus(for: .left).redCardCount, 2)
        XCTAssertEqual(store.state.rightPoints, 3)
        XCTAssertEqual(store.actionTimeline.suffix(3).map(\.operationCode), ["red_card", "point", "point"])
    }

    func testBadmintonDoublesDisqualificationPersistsAwardAndUndoRestoresSwappedCourt() async throws {
        let doubles = RallySessionStore.doublesState(for: .badmintonDoubles, participants: nil, openingServer: .left)
        var state = RallyMatchEngine.initial(leftName: "A", rightName: "B", rules: .badminton(), doubles: doubles)
        state.leftSets = 1
        state.leftPoints = 8
        state.rightPoints = 5
        state.sidesSwapped = true
        let store = RallySessionStore(gameType: .badmintonDoubles, state: state)
        defer {
            _ = ScoreboardRecordManager.shared.deleteRecord(store.sessionId.uuidString)
            Task { try? await ResumeSessionRepository().remove(sessionId: store.sessionId) }
        }
        let applied = expectation(description: "disqualify")
        store.send(.badmintonMisconduct(side: .left, kind: .disqualify)) { _ in applied.fulfill() }
        await fulfillment(of: [applied], timeout: 3)
        let flushed = expectation(description: "saved")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 3)
        let record = try XCTUnwrap(ScoreboardRecordManager.shared.getRecordById(store.sessionId.uuidString))
        XCTAssertEqual(record.team1SetScore, 1)
        XCTAssertEqual(record.team2SetScore, 2)
        XCTAssertEqual(record.team1FinalScore, 8)
        XCTAssertEqual(record.team2FinalScore, 5)
        XCTAssertEqual(record.winner, "right")
        XCTAssertTrue(record.primaryScore.usesSetScore)
        XCTAssertEqual(record.primaryScore.left, 1)
        XCTAssertEqual(record.primaryScore.right, 2)
        XCTAssertEqual(record.detailedActions?.last?.setScores, [1, 2])
        XCTAssertEqual(record.detailedActions?.dropLast().last?.operationCode, "bd_disqualify")
        let undone = expectation(description: "undo")
        store.undo { ok in XCTAssertTrue(ok); undone.fulfill() }
        await fulfillment(of: [undone], timeout: 3)
        XCTAssertEqual(store.state, state)
    }

    func testTableTennisForfeitPresentationOverridesALeadingScore() {
        var state = RallyMatchEngine.initial(leftName: "A", rightName: "B", rules: .pingPong())
        state.leftPoints = 10
        state.rightPoints = 3
        state.leftSets = 2
        state.rightSets = 0
        state.pingPongForfeitSide = .left
        state.finished = true

        XCTAssertEqual(RallyFinishedScorePresentation.winnerSide(for: state), .right)
        let score = RallyFinishedScorePresentation.scores(for: state)
        XCTAssertEqual(score.left, 2)
        XCTAssertEqual(score.right, 3)
    }

    func testLegacyPickleballResumeWithoutSportProfileUsesAndroid31SinglesRules() async throws {
        typealias Bundle = ScoreSessionResumeBundle<RallyMatchState, RallyMatchEvent, RallyMatchIntent>
        let repository = ResumeSessionRepository()
        var rules = RallyRuleSet.pickleball(maxSets: 3)
        rules.useRallyScoring = true
        rules.nextSetServerModel = .opening
        let state = RallyMatchEngine.initial(
            leftName: "A",
            rightName: "B",
            rules: rules,
            openingServer: .left
        )
        let session = ScoreSession<RallyMatchState, RallyMatchEvent>(
            gameType: .pickleball,
            ruleFamily: .s1,
            reducerType: "rally/v1",
            state: state
        )
        let bundle = Bundle(
            replaySeed: session,
            currentSession: session,
            undoFrames: [],
            timeline: []
        )
        defer { Task { try? await repository.remove(sessionId: session.sessionId) } }

        func removingSportProfile(from object: Any) -> Any {
            if var dictionary = object as? [String: Any] {
                dictionary.removeValue(forKey: "sportProfile")
                return dictionary.mapValues { removingSportProfile(from: $0) }
            }
            if let array = object as? [Any] {
                return array.map { removingSportProfile(from: $0) }
            }
            return object
        }

        let encoded = try JSONEncoder().encode(bundle)
        let json = try JSONSerialization.jsonObject(with: encoded)
        let legacyData = try JSONSerialization.data(
            withJSONObject: removingSportProfile(from: json)
        )
        let legacyBundle = try JSONDecoder().decode(Bundle.self, from: legacyData)
        XCTAssertEqual(legacyBundle.currentSession.state.rules.sportProfile, .generic)
        try await repository.saveResumeBundle(legacyBundle)

        let restored = try XCTUnwrap(RallySessionStore(restoring: session.sessionId))
        XCTAssertEqual(restored.state.rules.sportProfile, .pickleball)
        XCTAssertEqual(restored.state.rules.nextSetServerModel, .opening)
        let scored = expectation(description: "migrated pickleball alternates prior server")
        restored.send(.pointWon(.left)) { _ in scored.fulfill() }
        await fulfillment(of: [scored], timeout: 2)
        XCTAssertEqual(restored.state.servingSide, .right)
    }

    func testLegacyPingPongDoublesResumeMigratesReceiverSlotsThroughNextSet() async throws {
        typealias Bundle = ScoreSessionResumeBundle<RallyMatchState, RallyMatchEvent, RallyMatchIntent>
        let repository = ResumeSessionRepository()
        var state = RallyMatchEngine.initial(
            leftName: "Red",
            rightName: "Blue",
            rules: .pingPong(maxSets: 3),
            doubles: .pingPong(
                playerNames: ["Red A", "Blue A", "Red B", "Blue B"],
                openingServerSlotIndex: 0,
                openingReceiverSlotIndex: 3
            )
        )
        state = RallyMatchReducer().reduce(state: state, intent: .pointWon(.left), at: 1).state
        state = RallyMatchReducer().reduce(state: state, intent: .pointWon(.left), at: 2).state
        XCTAssertEqual(state.doubles?.serverSlotIndex, 3)
        XCTAssertEqual(state.doubles?.receiverSlotIndex, 2)
        let session = ScoreSession<RallyMatchState, RallyMatchEvent>(
            gameType: .pingpongDoubles,
            ruleFamily: .s1,
            reducerType: "rally/v1",
            state: state,
            participants: participants
        )
        let bundle = Bundle(
            replaySeed: session,
            currentSession: session,
            undoFrames: [],
            timeline: []
        )
        defer { Task { try? await repository.remove(sessionId: session.sessionId) } }
        try await repository.saveResumeBundle(bundle)

        let restored = try XCTUnwrap(RallySessionStore(restoring: session.sessionId))
        XCTAssertEqual(restored.state.doubles?.serverSlotIndex, 1)
        XCTAssertEqual(restored.state.doubles?.receiverSlotIndex, 2)
        XCTAssertEqual(restored.state.currentSetReplay?.baselineDoubles?.receiverSlotIndex, 1)

        for _ in 0..<9 {
            restored.send(.pointWon(.left))
        }
        let completed = expectation(description: "migrated ping-pong next set ready")
        restored.flush { completed.fulfill() }
        await fulfillment(of: [completed], timeout: 3)
        XCTAssertEqual(restored.state.leftSets, 1)
        XCTAssertEqual(restored.state.doubles?.serverSlotIndex, 1)
        XCTAssertEqual(restored.state.doubles?.receiverSlotIndex, 0)
    }

    func testRallyRapidQueuedSendsDeliverAtomicBeforeAndAfterTransitions() async {
        let store = RallySessionStore(
            leftName: "A",
            rightName: "B",
            gameType: .pingpong,
            rules: .pingPong()
        )
        var beforeScores: [Int] = []
        var afterScores: [Int] = []
        let transitioned = expectation(description: "two serialized rally transitions")
        transitioned.expectedFulfillmentCount = 2

        for _ in 0..<2 {
            store.send(.pointWon(.left), onTransition: { before, after, events in
                XCTAssertTrue(events.contains { if case .pointScored = $0 { return true }; return false })
                beforeScores.append(before.leftPoints)
                afterScores.append(after.leftPoints)
                transitioned.fulfill()
            })
        }

        await fulfillment(of: [transitioned], timeout: 3)
        XCTAssertEqual(beforeScores, [0, 1])
        XCTAssertEqual(afterScores, [1, 2])
    }

    func testTennisRestoresAndUndoesDraftWrittenByActor() async throws {
        let repository = ResumeSessionRepository()
        let seed = ScoreSession<TennisMatchState, TennisMatchEvent>(
            gameType: .tennis,
            ruleFamily: .s1,
            reducerType: ScoreboardKernelRegistry.descriptor(for: .tennis).reducerType,
            state: TennisMatchState(leftName: "A", rightName: "B", rules: .init())
        )
        defer { Task { try? await repository.remove(sessionId: seed.sessionId) } }
        let actorStore = ScoreSessionCore(seedSession: seed, reducer: TennisMatchReducer())
        _ = await actorStore.dispatch(actorId: "phone", intent: .pointWon(.left), at: 1)
        let oldBundle = await actorStore.resumeBundle()
        XCTAssertNil(oldBundle.auxiliaryPayload)
        try await repository.saveResumeBundle(oldBundle)

        let restored = try XCTUnwrap(TennisSessionStore(restoring: seed.sessionId))
        XCTAssertEqual(restored.state.leftPoints, 1)
        var didUndo = false
        restored.undo { didUndo = $0 }
        XCTAssertTrue(didUndo)
        XCTAssertEqual(restored.state.leftPoints, 0)

        let saved = expectation(description: "restored tennis draft updated")
        restored.flush { saved.fulfill() }
        await fulfillment(of: [saved], timeout: 3)
        XCTAssertEqual(TennisSessionStore(restoring: seed.sessionId)?.state.leftPoints, 0)
    }

    func testTennisReentrantSendPersistsSnapshotsInTransitionOrder() async throws {
        let repository = ResumeSessionRepository()
        let store = TennisSessionStore(leftName: "A", rightName: "B", resumeRepository: repository)
        defer { Task { try? await repository.remove(sessionId: store.sessionId) } }
        var beforeScores: [Int] = []
        var afterScores: [Int] = []

        store.send(.pointWon(.left), onTransition: { before, after, events in
            XCTAssertTrue(events.contains { if case .pointScored = $0 { return true }; return false })
            beforeScores.append(before.leftPoints)
            afterScores.append(after.leftPoints)
            store.send(.pointWon(.left), onTransition: { before, after, events in
                XCTAssertTrue(events.contains { if case .pointScored = $0 { return true }; return false })
                beforeScores.append(before.leftPoints)
                afterScores.append(after.leftPoints)
            })
        })

        XCTAssertEqual(beforeScores, [0, 1])
        XCTAssertEqual(afterScores, [1, 2])
        XCTAssertEqual(store.state.leftPoints, 2)

        let saved = expectation(description: "nested tennis transitions persisted")
        store.flush { saved.fulfill() }
        await fulfillment(of: [saved], timeout: 3)
        let restored = try XCTUnwrap(TennisSessionStore(restoring: store.sessionId))
        XCTAssertEqual(restored.state.leftPoints, 2)
        XCTAssertEqual(restored.actionTimeline.count, 2)
    }

    func testRallyRapidTerminalScoringReusesFinishedPersistence() async {
        let resumeRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("rally-rapid-finish-\(UUID().uuidString)", isDirectory: true)
        let resumeRepository = ResumeSessionRepository(rootURL: resumeRoot)
        let store = RallySessionStore(
            leftName: "A",
            rightName: "B",
            gameType: .pingpong,
            rules: .pingPong(maxSets: 1),
            resumeRepository: resumeRepository
        )
        defer {
            _ = ScoreboardRecordManager.shared.deleteRecord(store.sessionId.uuidString)
            try? FileManager.default.removeItem(at: resumeRoot)
        }

        for _ in 0..<18 {
            store.send(.pointWon(.left))
        }
        let flushed = expectation(description: "rapid rally finish persisted")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 5)

        XCTAssertTrue(store.state.finished)
        XCTAssertEqual(store.state.leftPoints, 11)
        XCTAssertEqual(
            ScoreboardRecordManager.shared.getRecordById(store.sessionId.uuidString)?.team1FinalScore,
            11
        )
        XCTAssertEqual(
            store.actionTimeline.last(where: { $0.operationCode == "point" })?.setNumber,
            1,
            "The terminal point belongs to the completed set, not the reducer's next currentSet"
        )

        let firstReuse = expectation(description: "first rally final snapshot reused")
        let secondReuse = expectation(description: "second rally final snapshot reused")
        store.persistSnapshot { success in
            XCTAssertTrue(success)
            firstReuse.fulfill()
        }
        store.persistSnapshot { success in
            XCTAssertTrue(success)
            secondReuse.fulfill()
        }
        await fulfillment(of: [firstReuse, secondReuse], timeout: 2)
    }

    func testTennisRapidTiebreakFinishReusesFinishedPersistence() async {
        let resumeRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("tennis-rapid-finish-\(UUID().uuidString)", isDirectory: true)
        let resumeRepository = ResumeSessionRepository(rootURL: resumeRoot)
        let store = TennisSessionStore(
            leftName: "A",
            rightName: "B",
            rules: .init(tieBreakPoints: 7, setScoringMode: .tiebreakOnly),
            resumeRepository: resumeRepository
        )
        defer {
            _ = ScoreboardRecordManager.shared.deleteRecord(store.sessionId.uuidString)
            try? FileManager.default.removeItem(at: resumeRoot)
        }

        for _ in 0..<12 {
            store.send(.pointWon(.left))
        }
        let flushed = expectation(description: "rapid tennis finish persisted")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 5)

        XCTAssertTrue(store.state.finished)
        XCTAssertEqual(store.state.leftPoints, 7)
        XCTAssertEqual(
            ScoreboardRecordManager.shared.getRecordById(store.sessionId.uuidString)?.team1FinalScore,
            7
        )
        XCTAssertTrue(
            store.actionTimeline
                .filter { $0.operationCode == "point" || $0.operationCode == "finish" }
                .allSatisfy { $0.setNumber == 1 }
        )

        let firstReuse = expectation(description: "first tennis final snapshot reused")
        let secondReuse = expectation(description: "second tennis final snapshot reused")
        store.persistSnapshot { success in
            XCTAssertTrue(success)
            firstReuse.fulfill()
        }
        store.persistSnapshot { success in
            XCTAssertTrue(success)
            secondReuse.fulfill()
        }
        await fulfillment(of: [firstReuse, secondReuse], timeout: 2)
    }



    func testTennisReopenedDraftSurvivesHomeReconciliationUntilRefinish() async throws {
        typealias Bundle = ScoreSessionResumeBundle<TennisMatchState, TennisMatchEvent, TennisMatchIntent>
        let repository = ResumeSessionRepository()
        let store = TennisSessionStore(
            leftName: "A", rightName: "B", rules: .init(tieBreakPoints: 7, setScoringMode: .tiebreakOnly),
            resumeRepository: repository
        )
        let id = store.sessionId.uuidString
        defer {
            _ = ScoreboardRecordManager.shared.deleteRecord(id)
            Task { try? await repository.remove(sessionId: store.sessionId) }
        }

        store.send(.pointWon(.left))
        store.send(.finish)
        await withCheckedContinuation { continuation in
            store.flush { continuation.resume() }
        }
        XCTAssertEqual(ScoreboardRecordManager.shared.getRecordById(id)?.team1FinalScore, 1)

        store.undo()
        await withCheckedContinuation { continuation in
            store.flush { continuation.resume() }
        }
        let coordinator = FinishedSessionCommitCoordinator()
        let whileReopened = await coordinator.reconcileCommittedRecord(
            recordID: id, sessionId: store.sessionId, repository: repository
        )
        XCTAssertNil(whileReopened, "Home must preserve the new live draft")
        let liveBundle = try await repository.loadResumeBundle(sessionId: store.sessionId, as: Bundle.self)
        let reopened = try XCTUnwrap(liveBundle)
        let restored = try XCTUnwrap(TennisSessionStore(restoring: store.sessionId))

        restored.send(.pointWon(.left))
        restored.send(.finish)
        await withCheckedContinuation { continuation in
            restored.flush { continuation.resume() }
        }
        XCTAssertEqual(ScoreboardRecordManager.shared.getRecordById(id)?.team1FinalScore, 2)
        let afterRefinish = try await repository.loadResumeBundle(sessionId: store.sessionId, as: Bundle.self)
        XCTAssertNil(afterRefinish)

        // Simulate a cleanup interrupted after the replacement record became durable.
        try await repository.saveResumeBundle(reopened)
        let afterInterruptedCleanup = await coordinator.reconcileCommittedRecord(
            recordID: id, sessionId: store.sessionId, repository: repository
        )
        XCTAssertNotNil(afterInterruptedCleanup)
        let remaining = try await repository.loadResumeBundle(sessionId: store.sessionId, as: Bundle.self)
        XCTAssertNil(remaining)
    }

    func testFinishedBilliardsStoreDoesNotDeleteResumeBeforeFormalRecordCommit() async throws {
        let resumeRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("finished-billiards-resume-\(UUID().uuidString)", isDirectory: true)
        let resumeRepository = ResumeSessionRepository(rootURL: resumeRoot)
        defer { try? FileManager.default.removeItem(at: resumeRoot) }
        let recordID = UUID().uuidString
        let store = BilliardsSessionStore(
            gameType: .eightBall,
            state: EightBallState.initial(targetPoints: 5),
            reducer: EightBallReducer(),
            participants: [
                .init(id: TeamID.team0.rawValue, name: "A", role: "team"),
                .init(id: TeamID.team1.rawValue, name: "B", role: "team")
            ],
            startedAt: Date(),
            recordID: recordID,
            resumeRepository: resumeRepository
        )
        let liveSaved = expectation(description: "live billiards resume saved")
        store.persistSnapshot { success in
            XCTAssertTrue(success)
            liveSaved.fulfill()
        }
        await fulfillment(of: [liveSaved], timeout: 2)

        let finished = expectation(description: "billiards state finished")
        store.send(.finishMatch) { _, next, _ in
            XCTAssertTrue(next.finished)
            finished.fulfill()
        }
        await fulfillment(of: [finished], timeout: 2)
        let flushed = expectation(description: "finished billiards operation flushed")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 2)

        let retained = try await resumeRepository.loadResumeBundle(
            sessionId: store.sessionId,
            as: ScoreSessionResumeBundle<EightBallState, EightBallEvent, EightBallIntent>.self
        )
        XCTAssertTrue(store.state.finished)
        XCTAssertEqual(retained?.currentSession.status, .live)
        XCTAssertFalse(retained?.currentSession.state.finished ?? true)
    }

    func testBilliardsFinishedCleanupWaitsForDraftAndDoesNotRemoveTheUndoneMatch() async throws {
        let resumeRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("billiards-cleanup-\(UUID().uuidString)", isDirectory: true)
        let repository = ResumeSessionRepository(rootURL: resumeRoot)
        defer { try? FileManager.default.removeItem(at: resumeRoot) }

        let store = BilliardsSessionStore(
            gameType: .eightBall, state: EightBallState.initial(targetPoints: 5),
            reducer: EightBallReducer(), participants: [], startedAt: Date(),
            recordID: UUID().uuidString, resumeRepository: repository
        )
        store.persistSnapshot()
        store.send(.finishMatch)
        XCTAssertTrue(store.state.finished)
        let coordinator = store.finishedCommitCoordinator
        let commit = FinishedSessionRecordCommit(sessionId: store.sessionId, recordWritten: false)
        let cleaned = await coordinator.cleanupResume(after: commit)
        XCTAssertNil(cleaned.cleanupError)
        let afterFinish = try await repository.liveEntries()
        XCTAssertTrue(afterFinish.isEmpty)

        XCTAssertTrue(store.undo())
        let flushed = expectation(description: "undone billiards match is persisted")
        store.flush { flushed.fulfill() }
        await fulfillment(of: [flushed], timeout: 2)
        _ = await coordinator.cleanupResume(after: commit)
        let afterUndo = try await repository.liveEntries()
        XCTAssertEqual(afterUndo.map(\.sessionId), [store.sessionId])
    }

    func testFreshRallyMatchKeepsFinishedRecordAndPersistsLiveResume() async {
        let finishedStore = RallySessionStore(
            leftName: "Old Left",
            rightName: "Old Right",
            gameType: .pingpong,
            rules: .pingPong()
        )
        let finished = expectation(description: "old match finished")
        finishedStore.send(.finish) { _ in finished.fulfill() }
        await fulfillment(of: [finished], timeout: 2)
        let oldFlushed = expectation(description: "old match persisted")
        finishedStore.flush { oldFlushed.fulfill() }
        await fulfillment(of: [oldFlushed], timeout: 2)

        let freshStore = finishedStore.makeFreshMatchStore()
        let freshSaved = expectation(description: "fresh match persisted")
        freshStore.persistSnapshot { success in
            XCTAssertTrue(success)
            freshSaved.fulfill()
        }
        await fulfillment(of: [freshSaved], timeout: 2)

        XCTAssertNotEqual(freshStore.sessionId, finishedStore.sessionId)
        XCTAssertEqual(
            ScoreboardRecordManager.shared.getRecordById(finishedStore.sessionId.uuidString)?.status,
            .finished
        )
        XCTAssertNil(
            ScoreboardRecordManager.shared.getRecordById(freshStore.sessionId.uuidString),
            "Live matches belong in ResumeSessionRepository, not the finished-record store"
        )
        XCTAssertNotNil(RallySessionStore(restoring: freshStore.sessionId))
        XCTAssertTrue(freshStore.actionTimeline.isEmpty)

        _ = ScoreboardRecordManager.shared.deleteRecord(finishedStore.sessionId.uuidString)
        _ = ScoreboardRecordManager.shared.deleteRecord(freshStore.sessionId.uuidString)
        try? await ResumeSessionRepository().remove(sessionId: finishedStore.sessionId)
        try? await ResumeSessionRepository().remove(sessionId: freshStore.sessionId)
    }

    func testUndoAfterRenameKeepsParticipantsAlignedWithRestoredState() async throws {
        let resumeRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("rally-participant-undo-\(UUID().uuidString)", isDirectory: true)
        let resumeRepository = ResumeSessionRepository(rootURL: resumeRoot)
        defer { try? FileManager.default.removeItem(at: resumeRoot) }

        let rally = RallySessionStore(
            leftName: "Before Left",
            rightName: "Before Right",
            gameType: .pingpong,
            rules: .pingPong(),
            resumeRepository: resumeRepository
        )
        defer { _ = ScoreboardRecordManager.shared.deleteRecord(rally.sessionId.uuidString) }
        let renamed = expectation(description: "rally renamed")
        rally.send(.setNames(left: "After Left", right: "After Right")) { _ in renamed.fulfill() }
        await fulfillment(of: [renamed], timeout: 2)
        let rallyUndone = expectation(description: "rally rename undone")
        rally.undo { success in XCTAssertTrue(success); rallyUndone.fulfill() }
        await fulfillment(of: [rallyUndone], timeout: 2)
        let rallyFlushed = expectation(description: "rally undo persisted")
        rally.flush { rallyFlushed.fulfill() }
        await fulfillment(of: [rallyFlushed], timeout: 2)
        let rallyBundle = try await resumeRepository.loadResumeBundle(
            sessionId: rally.sessionId,
            as: ScoreSessionResumeBundle<RallyMatchState, RallyMatchEvent, RallyMatchIntent>.self
        )
        XCTAssertEqual(rally.state.leftName, "Before Left")
        XCTAssertEqual(rallyBundle?.currentSession.participants.map(\.name), ["Before Left", "Before Right"])

        let tennis = TennisSessionStore(
            leftName: "Before Left",
            rightName: "Before Right",
            resumeRepository: resumeRepository
        )
        defer { _ = ScoreboardRecordManager.shared.deleteRecord(tennis.sessionId.uuidString) }
        let tennisRenamed = expectation(description: "tennis renamed")
        tennis.send(.setNames(left: "After Left", right: "After Right")) { _ in tennisRenamed.fulfill() }
        await fulfillment(of: [tennisRenamed], timeout: 2)
        let tennisUndone = expectation(description: "tennis rename undone")
        tennis.undo { success in XCTAssertTrue(success); tennisUndone.fulfill() }
        await fulfillment(of: [tennisUndone], timeout: 2)
        let tennisFlushed = expectation(description: "tennis undo persisted")
        tennis.flush { tennisFlushed.fulfill() }
        await fulfillment(of: [tennisFlushed], timeout: 2)
        let tennisBundle = try await resumeRepository.loadResumeBundle(
            sessionId: tennis.sessionId,
            as: ScoreSessionResumeBundle<TennisMatchState, TennisMatchEvent, TennisMatchIntent>.self
        )
        XCTAssertEqual(tennis.state.leftName, "Before Left")
        XCTAssertEqual(tennisBundle?.currentSession.participants.map(\.name), ["Before Left", "Before Right"])

        let basketball = BasketballSessionStore(
            leftName: "Before Left",
            rightName: "Before Right",
            resumeRepository: resumeRepository
        )
        defer { _ = ScoreboardRecordManager.shared.deleteRecord(basketball.sessionId.uuidString) }
        basketball.send(.rename(side: .left, name: "After Left"))
        let basketballFlushed = expectation(description: "basketball renamed")
        basketball.flush { basketballFlushed.fulfill() }
        await fulfillment(of: [basketballFlushed], timeout: 2)
        let basketballUndone = expectation(description: "basketball rename undone")
        basketball.undo { success in XCTAssertTrue(success); basketballUndone.fulfill() }
        await fulfillment(of: [basketballUndone], timeout: 2)
        let basketballUndoFlushed = expectation(description: "basketball undo persisted")
        basketball.flush { basketballUndoFlushed.fulfill() }
        await fulfillment(of: [basketballUndoFlushed], timeout: 2)
        let basketballBundle = try await resumeRepository.loadResumeBundle(
            sessionId: basketball.sessionId,
            as: ScoreSessionResumeBundle<BasketballMatchState, BasketballMatchEvent, BasketballMatchIntent>.self
        )
        XCTAssertEqual(basketball.state.leftName, "Before Left")
        XCTAssertEqual(basketballBundle?.currentSession.participants.map(\.name), ["Before Left", "Before Right"])
    }

    func testPingPongDecidingSwitchPointIsHalfTarget() {
        var rules = RallyRuleSet.pingPong()
        let target = 11
        rules.pointsToWinSet = target
        rules.decidingSetSideSwitchPoint = RallyRuleSet.decidingSetSideSwitchPoint(for: .pingpong, pointsPerSet: target)
        XCTAssertEqual(rules.decidingSetSideSwitchPoint, 5)
    }

    func testRallyMatchStateRoundTripsThroughJSONSnapshot() throws {
        var rules = RallyRuleSet.pingPong(maxSets: 5)
        rules.autoChangeSides = true
        rules.decidingSetSideSwitchPoint = 5
        var state = RallyMatchEngine.initial(leftName: "红方", rightName: "蓝方", rules: rules)
        state.leftPoints = 7
        state.rightPoints = 5
        state.leftSets = 1
        state.sidesSwapped = true

        let data = try JSONEncoder().encode(state)
        let restored = try JSONDecoder().decode(RallyMatchState.self, from: data)

        XCTAssertEqual(restored.leftPoints, 7)
        XCTAssertEqual(restored.rightPoints, 5)
        XCTAssertEqual(restored.leftSets, 1)
        XCTAssertTrue(restored.sidesSwapped)
        XCTAssertEqual(restored.rules.decidingSetSideSwitchPoint, 5)
    }

    func testRallyCompletedRecordSnapshotDecoderAcceptsHistoricalShapes() throws {
        var state = RallyMatchEngine.initial(leftName: "A", rightName: "B", rules: .badminton())
        state.leftPoints = 9
        state.rightPoints = 7
        let session = ScoreSession<RallyMatchState, RallyMatchEvent>(
            gameType: .badminton,
            ruleFamily: .s1,
            reducerType: ScoreboardKernelRegistry.descriptor(for: .badminton).reducerType,
            state: state
        )
        let bundle = ScoreSessionResumeBundle<RallyMatchState, RallyMatchEvent, RallyMatchIntent>(
            replaySeed: session,
            currentSession: session,
            undoFrames: [],
            timeline: []
        )

        XCTAssertEqual(
            decodeRallyStateSnapshot(try JSONEncoder().encode(state))?.leftPoints,
            9
        )
        XCTAssertEqual(
            decodeRallyStateSnapshot(try JSONEncoder().encode(session))?.rightPoints,
            7
        )
        XCTAssertEqual(
            decodeRallyStateSnapshot(try JSONEncoder().encode(bundle))?.leftName,
            "A"
        )
    }

    func testTennisPlayAllAcceptsEvenSetsAndFinishesInDraw() {
        let reducer = TennisMatchReducer()
        var state = TennisMatchState(
            leftName: "A",
            rightName: "B",
            rules: .init(maxSets: 4, matchCompletionMode: .playAll, autoChangeSides: false)
        )

        state = reducer.reduce(state: state, intent: .adjustSets(side: .left, delta: 1), at: 1).state
        state = reducer.reduce(state: state, intent: .adjustSets(side: .left, delta: 1), at: 2).state
        state = reducer.reduce(state: state, intent: .adjustSets(side: .right, delta: 1), at: 3).state
        XCTAssertFalse(state.rules.isMatchFinished(leftSets: state.leftSets, rightSets: state.rightSets))
        state = reducer.reduce(state: state, intent: .adjustSets(side: .right, delta: 1), at: 4).state

        XCTAssertTrue(state.rules.isMatchFinished(leftSets: state.leftSets, rightSets: state.rightSets))
        XCTAssertEqual(state.leftSets, 2)
        XCTAssertEqual(state.rightSets, 2)
    }

    func testTennisClassicStillFinishesEarly() {
        let reducer = TennisMatchReducer()
        var state = TennisMatchState(
            leftName: "A",
            rightName: "B",
            rules: .init(maxSets: 5, matchCompletionMode: .bestOf, autoChangeSides: false)
        )

        state = reducer.reduce(state: state, intent: .adjustSets(side: .left, delta: 1), at: 1).state
        state = reducer.reduce(state: state, intent: .adjustSets(side: .left, delta: 1), at: 2).state
        state = reducer.reduce(state: state, intent: .adjustSets(side: .left, delta: 1), at: 3).state

        XCTAssertTrue(state.rules.isMatchFinished(leftSets: state.leftSets, rightSets: state.rightSets))
        XCTAssertEqual(state.leftSets, 3)
    }

    func testTennisTieBreakServeUsesOneThenTwoPointBlocks() {
        let reducer = TennisMatchReducer()
        var state = TennisMatchState(
            leftName: "A",
            rightName: "B",
            rules: .init(maxSets: 3, autoChangeSides: false),
            openingServer: .left
        )
        state.leftGames = 6
        state.rightGames = 6
        state.isTieBreak = true
        state.firstServerInSet = .left
        state.servingSide = .left
        state.leftPoints = 0
        state.rightPoints = 0

        XCTAssertEqual(state.servingSide, .left)
        state = reducer.reduce(state: state, intent: .pointWon(.left), at: 1).state
        XCTAssertEqual(state.servingSide, .right)
        state = reducer.reduce(state: state, intent: .pointWon(.right), at: 2).state
        XCTAssertEqual(state.servingSide, .right)
        state = reducer.reduce(state: state, intent: .pointWon(.left), at: 3).state
        XCTAssertEqual(state.servingSide, .left)
    }

    func testSportsSetupResultDefaultsMissingCompletionMode() throws {
        let oldJSON = Data(#"{"team1Name":"A","team2Name":"B","maxSets":5}"#.utf8)
        let restored = try JSONDecoder().decode(SportsSetupResult.self, from: oldJSON)

        XCTAssertNil(restored.matchCompletionMode)
        XCTAssertEqual(restored.maxSets, 5)
    }

    func testSnookerFrameSettlementPreservesTerminalScoresInEventBeforeNextFrameReset() {
        let reducer = SnookerReducer()
        let initial = SnookerState.initial(striker: .left, maxFrames: 3)
        let scored = reducer.reduce(
            state: initial,
            intent: .adminCorrect(left: 57, right: 42, striker: .left),
            at: 1
        ).state
        let result = reducer.reduce(
            state: scored,
            intent: .settleFrame(winner: .left),
            at: 2
        )

        XCTAssertEqual(result.events, [.frameSettled(winner: .left, frame: 1)])
        XCTAssertEqual(scored.leftScore, 57)
        XCTAssertEqual(scored.rightScore, 42)
        XCTAssertEqual(result.state.leftScore, 0)
        XCTAssertEqual(result.state.rightScore, 0)
        XCTAssertEqual(result.state.leftFrames, 1)
        XCTAssertEqual(result.state.currentFrame, 2)
    }
}
