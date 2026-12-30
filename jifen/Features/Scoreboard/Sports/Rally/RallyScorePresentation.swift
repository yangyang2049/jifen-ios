import Foundation
import ScoreCore
import SessionCore

func decodeRallyStateSnapshot(_ data: Data) -> RallyMatchState? {
    let decoder = JSONDecoder()
    return (try? decoder.decode(RallyMatchState.self, from: data))
        ?? (try? decoder.decode(ScoreSession<RallyMatchState, RallyMatchEvent>.self, from: data))?.state
        ?? (try? decoder.decode(
            ScoreSessionResumeBundle<RallyMatchState, RallyMatchEvent, RallyMatchIntent>.self,
            from: data
        ))?.currentSession.state
}

enum RallyFinishedScorePresentation {
    static func scores(for state: RallyMatchState) -> (left: Int, right: Int) {
        if let loser = state.pingPongForfeitSide {
            return state.rules.matchCompletionMode.forfeitSetScore(
                maxSets: state.rules.maxSets, left: state.leftSets, right: state.rightSets, loser: loser)
        }
        if state.rules.maxSets == 1 {
            return (state.leftPoints, state.rightPoints)
        }
        if state.leftSets > 0 || state.rightSets > 0 {
            return (state.leftSets, state.rightSets)
        }
        return (state.leftPoints, state.rightPoints)
    }

    static func winnerSide(for state: RallyMatchState) -> MatchSide? {
        if let forfeitingSide = state.pingPongForfeitSide {
            return forfeitingSide.opposite
        }
        guard state.leftSets != state.rightSets else { return nil }
        return state.leftSets > state.rightSets ? .left : .right
    }
}

/// Resolves a controller-side subtract action through the current screen layout,
/// then validates the score that belongs to that logical team.
func rallyLocalSubtractSide(
    onScreen screenSide: MatchSide,
    state: RallyMatchState,
    presentedSidesSwapped: Bool? = nil
) -> MatchSide? {
    guard !state.finished else { return nil }
    let logicalSide = TeamScreenLayout(
        sidesSwapped: presentedSidesSwapped ?? state.sidesSwapped
    ).engineSide(onScreen: screenSide)
    guard RallyMatchEngine.score(for: logicalSide, in: state) > 0 else { return nil }
    return logicalSide
}

enum RallyDoublesFlashResolver {
    static func slots(
        previous: RallyDoublesState?,
        current: RallyDoublesState?
    ) -> Set<Int> {
        guard let previous, let current else { return [] }

        var rotatedSlots: Set<Int> = []
        switch (previous.rotation, current.rotation) {
        case let (.badminton(before), .badminton(after)):
            if before.team0CourtOrderSwapped != after.team0CourtOrderSwapped {
                rotatedSlots.formUnion([0, 2])
            }
            if before.team1CourtOrderSwapped != after.team1CourtOrderSwapped {
                rotatedSlots.formUnion([1, 3])
            }
        case let (.pickleball(before), .pickleball(after)):
            if before.team0PartnersSwapped != after.team0PartnersSwapped {
                rotatedSlots.formUnion([0, 2])
            }
            if before.team1PartnersSwapped != after.team1PartnersSwapped {
                rotatedSlots.formUnion([1, 3])
            }
        default:
            return []
        }

        if !rotatedSlots.isEmpty { return rotatedSlots }
        guard previous.serverSlotIndex != current.serverSlotIndex else { return [] }
        return [current.serverSlotIndex]
    }
}
enum RallyDisplayProjectionResolver {
    static func teamCourtRoster(gameType: ScoreCore.GameType, state: RallyMatchState) -> [String]? {
        guard gameType == .shuttlecock,
              state.competitionFormat == .team,
              let names = state.competitionPlayerNames,
              names.count >= 6 else { return nil }
        return Array(names.prefix(6))
    }
}
