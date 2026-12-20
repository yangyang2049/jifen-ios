import Foundation
import Testing
import LinkCore
import LinkSync
@testable import ScoreCore
import SessionCore

@Suite("Nine-ball 14710 transfers")
struct NineBall14710Tests {
    @Test func guardedTransferRejectsAnOldRackAndLegacyIntentsStillDecode() throws {
        let reducer = NineBallChaseReducer()
        let initial = NineBallChaseState.initial(playerCount: 2, ruleVersion: 2)
        let legacy = NineBallChaseIntent.chaseTransfer(player: 0, kind: .normalWin, payer: nil, continuePlayer: nil)
        let intent = legacy.checkingRack(roundNumber: initial.roundNumber, breakerPlayer: initial.breakerPlayer)
        let advanced = reducer.reduce(state: initial, intent: intent, at: 1)
        #expect(advanced.accepted)
        let stale = reducer.reduce(state: advanced.state, intent: intent, at: 2)
        #expect(!stale.accepted)
        #expect(stale.state == advanced.state)

        let data = try JSONEncoder().encode(legacy)
        let decoded = try JSONDecoder().decode(NineBallChaseIntent.self, from: data)
        #expect(decoded == legacy)
        #expect(reducer.reduce(state: initial, intent: decoded, at: 3).accepted)
    }
    @Test func mixedVersionsCannotApplyAnUnguardedOrUnknownRackOperation() throws {
        enum PreviousWireIntent: Codable {
            case chaseTransfer(player: Int, kind: NineBallChaseKind, payer: Int?, continuePlayer: Int?)
            case tournamentEvent(player: Int, kind: NineBallChaseKind)
            case setBreaker(player: Int)
        }

        let adapter = LinkedReducerAdapter()
        let state = NineBallChaseState.initial(playerCount: 2, ruleVersion: 2)
        let seed = try #require(LinkedReducerState(gameType: .nineBall, state: .nineBall(state)))
        let handle = LinkedMatchHandle(sessionId: UUID())
        var host = PhoneHostSequencer(
            checkpoint: PhoneHostCheckpoint(handle: handle, state: seed, initialEpochMilliseconds: 1_000),
            snapshot: adapter.snapshot, isFinished: adapter.isFinished, transition: adapter.transition
        )
        let legacy = NineBallChaseIntent.chaseTransfer(player: 0, kind: .normalWin, payer: nil, continuePlayer: nil)
        let checked = legacy.checkingRack(roundNumber: state.roundNumber, breakerPlayer: state.breakerPlayer)
        let tournament = NineBallChaseIntent.tournamentEvent(player: 0, kind: .normalWin)
            .checkingRack(roundNumber: 1, breakerPlayer: 0)
        let breaker = NineBallChaseIntent.setBreaker(player: 1)
        let checkedBreaker = breaker.checkingRack(roundNumber: state.roundNumber, breakerPlayer: state.breakerPlayer)
        for intent in [checked, tournament, checkedBreaker] {
            let data = try JSONEncoder().encode(intent)
            #expect(throws: DecodingError.self) { try JSONDecoder().decode(PreviousWireIntent.self, from: data) }
        }
        #expect(!LinkProtocol.supportsLinkedSport(.nineBall, peer: LinkProtocol.capabilities.subtracting([.nineBallRackGuards])))

        func op(_ intent: NineBallChaseIntent, seq: UInt64, baseRevision: UInt64) -> LinkOperation {
            LinkOperation(opId: UUID(), handle: handle, origin: .watch, clientSeq: seq, baseRevision: baseRevision,
                          createdAtEpochMilliseconds: 1_000, intent: .nineBall(intent))
        }
        let unguarded = try host.process(op(legacy, seq: 1, baseRevision: 0), from: .watch,
                                         phoneClockReferenceEpochMilliseconds: 1_000, lookup: { _ in nil }, persist: { _, _ in })
        #expect(unguarded.outcome == .rejected)
        #expect(host.checkpoint.state == seed)
        let fresh = try host.process(op(checked, seq: 2, baseRevision: 1), from: .watch,
                                     phoneClockReferenceEpochMilliseconds: 1_000, lookup: { _ in nil }, persist: { _, _ in })
        #expect(fresh.outcome == .accepted)
        let nextRack = host.checkpoint.state
        let oldRack = try host.process(op(checked, seq: 3, baseRevision: 1), from: .watch,
                                       phoneClockReferenceEpochMilliseconds: 1_000, lookup: { _ in nil }, persist: { _, _ in })
        #expect(oldRack.outcome == .rejected)
        #expect(host.checkpoint.state == nextRack)
        for (index, selection) in [breaker, checkedBreaker].enumerated() {
            let result = try host.process(op(selection, seq: UInt64(index + 4), baseRevision: 2), from: .watch,
                                          phoneClockReferenceEpochMilliseconds: 1_000, lookup: { _ in nil }, persist: { _, _ in })
            #expect(result.outcome == .rejected)
            #expect(host.checkpoint.state == nextRack)
        }
    }

    private struct Fixture: Decodable {
        let id: String
        let count: Int
        let kind: NineBallChaseKind
        let actor: Int
        let payer: Int?
        let continuePlayer: Int?
        let allPay: Bool?
        let retain: Bool?
        let scores: [Int]
        let nextBreaker: Int
        let round: Int
        let shooter: Int?
    }

    @Test func folkBreakOrderAndRestoration() throws {
        for count in 2...4 {
            for scheme in NineBallPointScheme.allCases {
                var config = NineBallChaseConfig.preset(scheme)
                #expect(config.effectiveFolkBreakRule == .winner)
                for rule in NineBallFolkBreakRule.allCases {
                    config.effectiveFolkBreakRule = rule
                    let restored = try JSONDecoder().decode(NineBallChaseConfig.self, from: JSONEncoder().encode(config))
                    #expect(restored.effectiveFolkBreakRule == rule)
                    let seat = count - 1
                    for kind in [NineBallChaseKind.normalWin, .smallGold, .bigGold, .goldenNine] {
                        let gold = kind == .bigGold || kind == .goldenNine
                        let state = NineBallChaseState.initial(config: restored, playerCount: count, ruleVersion: 3, breakerPlayer: gold ? seat : 0)
                        let result = NineBallChaseReducer().reduce(state: state,
                            intent: .chaseTransfer(player: seat, kind: kind, payer: nil, continuePlayer: nil), at: 1)
                        #expect(result.accepted)
                        let expected = rule == .winner || (rule == .goldOnly && gold) ? seat : 0
                        #expect(result.state.breakerPlayer == expected)
                        #expect(result.state.currentShooter == expected)
                        #expect(result.state.roundNumber == 2)
                    }
                }
            }
        }
    }

    @Test func commonPayoutAndRotationFixtures() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let path = root.appendingPathComponent("docs/contracts/nine-ball-14710-v2-fixtures.json")
        let fixtures = try JSONDecoder().decode([Fixture].self, from: Data(contentsOf: path))
        #expect(fixtures.count == 20)
        for fixture in fixtures {
            let state = NineBallChaseState.initial(
                config: .init(smallGoldAllPay: fixture.allPay ?? false, goldRetainsBreak: fixture.retain ?? true),
                playerCount: fixture.count
            )
            let result = NineBallChaseReducer().reduce(
                state: state,
                intent: .chaseTransfer(player: fixture.actor, kind: fixture.kind, payer: fixture.payer, continuePlayer: fixture.continuePlayer),
                at: 1
            )
            #expect(result.accepted, "\(fixture.id)")
            #expect(result.state.playerPoints == fixture.scores, "\(fixture.id)")
            #expect(result.state.playerPoints.reduce(0, +) == 0, "\(fixture.id)")
            #expect(result.state.breakerPlayer == fixture.nextBreaker, "\(fixture.id)")
            #expect(result.state.roundNumber == fixture.round, "\(fixture.id)")
            #expect(result.state.currentShooter == (fixture.kind.endsRack ? fixture.nextBreaker : fixture.shooter), "\(fixture.id)")
            #expect(result.events.count == 1, "\(fixture.id)")
            #expect(result.state.playerCounts[fixture.actor].reduce(0, +) == 1, "\(fixture.id)")
            #expect(result.state.playerCounts[fixture.actor][4] == 0, "Legacy free-ball points must not be counted in v2")
        }
    }

    @Test func oldSnapshotWithoutRuleVersionKeepsOldScoresAndRules() throws {
        var state = NineBallChaseState.initial(config: .init(goldenNine: 8), playerCount: 2, ruleVersion: 1)
        state.playerPoints = [21, -2, 0, 0]
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        for key in ["ruleVersion", "roundNumber", "breakerPlayer", "currentShooter"] { json.removeValue(forKey: key) }
        var config = try #require(json["config"] as? [String: Any])
        config.removeValue(forKey: "smallGoldAllPay")
        config.removeValue(forKey: "goldRetainsBreak")
        json["config"] = config
        let restored = try JSONDecoder().decode(NineBallChaseState.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(restored.ruleVersion == 1)
        #expect(restored.playerPoints == [21, -2, 0, 0])
        #expect(restored.playerCounts.allSatisfy { $0.count == 6 })
        #expect(restored.config.goldenNine == 8)
        let foul = NineBallChaseReducer().reduce(state: restored, intent: .chaseEvent(player: 0, kind: .foul), at: 1)
        #expect(foul.accepted)
        #expect(foul.state.playerPoints == [21, -1, 0, 0])
        let gold = NineBallChaseReducer().reduce(state: restored, intent: .chaseEvent(player: 0, kind: .goldenNine), at: 2)
        #expect(gold.state.playerPoints == [29, -2, 0, 0])
    }

    @Test func newAndLegacyIntentsCannotCrossRuleVersions() {
        let reducer = NineBallChaseReducer()
        let fresh = NineBallChaseState.initial()
        let old = NineBallChaseState.initial(ruleVersion: 1)
        #expect(fresh.ruleVersion == 2)
        #expect(fresh.config.goldenNine == 4)
        #expect(fresh.playerCounts.allSatisfy { $0.count == 7 })
        #expect(!reducer.reduce(state: fresh, intent: .chaseEvent(player: 0, kind: .normalWin), at: 1).accepted)
        #expect(!reducer.reduce(state: old, intent: .chaseTransfer(player: 0, kind: .normalWin, payer: nil, continuePlayer: nil), at: 1).accepted)
        #expect(!reducer.reduce(state: old, intent: .setBreaker(player: 1), at: 1).accepted)
        #expect(!reducer.reduce(state: fresh, intent: .chaseTransfer(player: 0, kind: .ballInHand, payer: nil, continuePlayer: nil), at: 1).accepted)
        var future = fresh
        future.ruleVersion = 4
        #expect(!reducer.reduce(state: future, intent: .finishMatch, at: 1).accepted)
    }

    @Test func openingBreakerIntentUpdatesConfiguredBreakerUntilFirstScore() throws {
        let reducer = NineBallChaseReducer()
        let initial = NineBallChaseState.initial(playerCount: 3, ruleVersion: 3, breakerPlayer: 0)
        #expect(initial.canChooseOpeningBreaker)
        let selected = reducer.reduce(state: initial, intent: .setOpeningBreaker(player: 2), at: 1)
        #expect(selected.accepted)
        #expect(selected.state.breakerPlayer == 2 && selected.state.initialBreakerPlayer == 2)
        #expect(selected.state.canChooseOpeningBreaker)

        let scored = reducer.reduce(state: selected.state, intent: .deltaTotal(player: 0, delta: 1), at: 2).state
        #expect(!scored.canChooseOpeningBreaker)
        #expect(!reducer.reduce(state: scored, intent: .setOpeningBreaker(player: 1), at: 3).accepted)
        let reset = reducer.reduce(state: scored, intent: .resetScores, at: 4).state
        #expect(reset.breakerPlayer == 2 && reset.initialBreakerPlayer == 2)
        #expect(reset.canChooseOpeningBreaker)

        #expect(!reducer.reduce(state: initial, intent: .setOpeningBreaker(player: 3), at: 5).accepted)
        #expect(!reducer.reduce(state: NineBallChaseState.initial(ruleVersion: 1), intent: .setOpeningBreaker(player: 1), at: 6).accepted)
        let encoded = try JSONEncoder().encode(NineBallChaseIntent.setOpeningBreaker(player: 1))
        #expect(try JSONDecoder().decode(NineBallChaseIntent.self, from: encoded) == .setOpeningBreaker(player: 1))
    }

    @Test func invalidTransfersLeaveStateUnchanged() {
        let state = NineBallChaseState.initial(playerCount: 3)
        let intents: [NineBallChaseIntent] = [
            .chaseTransfer(player: 1, kind: .bigGold, payer: nil, continuePlayer: nil),
            .chaseTransfer(player: 0, kind: .smallGold, payer: nil, continuePlayer: nil),
            .chaseTransfer(player: 1, kind: .normalWin, payer: 1, continuePlayer: nil),
            .chaseTransfer(player: 1, kind: .normalWin, payer: 8, continuePlayer: nil),
            .chaseTransfer(player: 1, kind: .handoff, payer: nil, continuePlayer: nil),
            .chaseTransfer(player: 1, kind: .handoff, payer: nil, continuePlayer: 1),
            .chaseTransfer(player: -1, kind: .goldenNine, payer: nil, continuePlayer: nil)
        ]
        for intent in intents {
            let result = NineBallChaseReducer().reduce(state: state, intent: intent, at: 1)
            #expect(!result.accepted)
            #expect(result.state == state)
            #expect(result.events.isEmpty)
        }
    }

    @Test func correctedSmallGoldPersistsPayerAndRackContext() throws {
        let result = NineBallChaseReducer().reduce(
            state: .initial(playerCount: 4),
            intent: .chaseTransfer(player: 2, kind: .smallGold, payer: 3, continuePlayer: nil), at: 1
        )
        guard case let .chaseTransferred(player, kind, deltas, payer, continuing, round, breaker, next, _) = try #require(result.events.first) else {
            Issue.record("Missing transfer event")
            return
        }
        #expect(player == 2 && kind == .smallGold && payer == 3 && continuing == nil)
        #expect(deltas == [0, 0, 7, -7] && round == 1 && breaker == 3 && next == 3)
    }

    @Test func sessionUndoRestoresEveryoneAndWholeRackContext() async {
        let state = NineBallChaseState.initial(playerCount: 4, playerNames: ["A", "B", "C", "D"])
        let seed = ScoreSession<NineBallChaseState, NineBallChaseEvent>(
            gameType: .nineBall, ruleFamily: .s2, reducerType: "nine_ball/v1", state: state
        )
        let core = ScoreSessionCore(seedSession: seed, reducer: NineBallChaseReducer())
        _ = await core.dispatch(actorId: "phone", intent: .chaseTransfer(player: 0, kind: .bigGold, payer: nil, continuePlayer: nil), at: 1)
        let scored = await core.snapshot().state
        #expect(scored.playerPoints == [30, -10, -10, -10])
        #expect(scored.roundNumber == 2)
        #expect(await core.undo(actorId: "phone"))
        #expect(await core.snapshot().state == state)
        #expect(!(await core.undo(actorId: "phone")))
    }
}
