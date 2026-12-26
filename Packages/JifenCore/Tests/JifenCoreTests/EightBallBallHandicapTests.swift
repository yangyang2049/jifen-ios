import Foundation
import Testing
@testable import ScoreCore

@Suite("Eight-ball ball handicap normalization")
struct EightBallBallHandicapTests {
    @Test func invalidOrMissingReturnsNil() {
        #expect(EightBallBallHandicapNormalizer.normalize(beneficiaryRaw: nil, methodRaw: "front", count: 2, pickerRaw: "beneficiary") == nil)
        #expect(EightBallBallHandicapNormalizer.normalize(beneficiaryRaw: "team1", methodRaw: "side", count: 2, pickerRaw: "beneficiary") == nil)
        #expect(EightBallBallHandicapNormalizer.normalize(beneficiaryRaw: "team1", methodRaw: "front", count: nil, pickerRaw: "beneficiary") == nil)
        #expect(EightBallBallHandicapNormalizer.normalize(beneficiaryRaw: "team1", methodRaw: "front", count: 0, pickerRaw: "beneficiary") == nil)
        #expect(EightBallBallHandicapNormalizer.normalize(beneficiaryRaw: "team1", methodRaw: "front", count: 4, pickerRaw: "beneficiary") == nil)
        #expect(EightBallBallHandicapNormalizer.normalize(beneficiaryRaw: "none", methodRaw: "front", count: 2, pickerRaw: "beneficiary") == nil)
    }

    @Test func frontKeepsPickerAndDefaultsBeneficiaryWhenPickerMissing() throws {
        let config = try #require(EightBallBallHandicapNormalizer.normalize(
            beneficiaryRaw: "team2", methodRaw: "front", count: 2, pickerRaw: nil))
        #expect(config.beneficiary == .team2)
        #expect(config.method == .front)
        #expect(config.count == 2)
        #expect(config.picker == .beneficiary)

        let giver = try #require(EightBallBallHandicapNormalizer.normalize(
            beneficiaryRaw: "team1", methodRaw: "front", count: 3, pickerRaw: "giver"))
        #expect(giver.picker == .giver)
    }

    @Test func backDiscardsPicker() throws {
        let config = try #require(EightBallBallHandicapNormalizer.normalize(
            beneficiaryRaw: "team1", methodRaw: "back", count: 1, pickerRaw: "giver"))
        #expect(config.method == .back)
        #expect(config.count == 1)
        #expect(config.picker == nil)
    }

    @Test func frontBackForcesOneBallAndKeepsPicker() throws {
        let valid = try #require(EightBallBallHandicapNormalizer.normalize(
            beneficiaryRaw: "team2", methodRaw: "front_back", count: 1, pickerRaw: "giver"))
        #expect(valid.count == 1)
        #expect(valid.picker == .giver)
        #expect(EightBallBallHandicapNormalizer.normalize(
            beneficiaryRaw: "team2", methodRaw: "front_back", count: 2, pickerRaw: nil) == nil)
    }

    @Test func codableRoundTripPreservesConfig() throws {
        let source = try #require(EightBallBallHandicapNormalizer.normalize(
            beneficiaryRaw: "team1", methodRaw: "front", count: 2, pickerRaw: "giver"))
        let data = try JSONEncoder().encode(source)
        let decoded = try JSONDecoder().decode(EightBallBallHandicap.self, from: data)
        #expect(decoded == source)
    }

    @Test func stateResetPreservesBallHandicapWithoutChangingScore() throws {
        let ball = try #require(EightBallBallHandicapNormalizer.normalize(
            beneficiaryRaw: "team1", methodRaw: "back", count: 2, pickerRaw: nil))
        let initial = EightBallState.initial(targetPoints: 3, ballHandicap: ball)
        #expect(initial.ballHandicap == ball)
        #expect(initial.leftPoints == 0 && initial.rightPoints == 0)

        let reduced = EightBallReducer().reduce(state: initial, intent: .reset, at: 0)
        #expect(reduced.state.ballHandicap == ball)
    }
}
