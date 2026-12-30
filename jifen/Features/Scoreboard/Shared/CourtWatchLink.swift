import Foundation
import LinkCore
import LinkSync

extension CourtMatchStore {
    /// Install the new session first, then commit the journal even when only its revision changed.
    /// Only remote state changes refresh the presentation. Local intents replay their own events.
    @discardableResult
    func applyCourtUpdate(
        _ update: PhoneWatchLinkService.LinkedSnapshotUpdate,
        state incoming: MatchState,
        startsNewMatch: Bool = false,
        installFreshStore: (Self) -> Void,
        onStateChange: () -> Void = {}
    ) -> Bool {
        let target: Self
        if let replacement = replacementForLinkedMatch(
            generation: update.matchGeneration, state: incoming, startsNewMatch: startsNewMatch
        ) {
            installFreshStore(replacement)
            target = replacement
        } else {
            target = self
        }
        let changed = target.linkedMatchGeneration == nil || target.state != incoming
        guard target.applyLinkedProjection(
            incoming,
            detailedActions: update.detailedActions,
            revision: update.revision,
            matchGeneration: update.matchGeneration
        ) else { return false }
        if changed { onStateChange() }
        return true
    }
}

@MainActor
extension PhoneWatchLinkService {
    /// Pair the reducer input with exactly the authoritative revision produced by this intent.
    /// Callers replay only their sport-specific transition effects after installing the snapshot.
    func submitCourtIntent<State>(
        _ intent: LinkedScoreboardIntent,
        sessionId: UUID,
        checkpointState: (LinkedReducerSnapshot) -> State?,
        projection: KeyPath<LinkedScoreboardSnapshot, State?>,
        onRejected: (State) -> Void
    ) throws -> (before: State, after: State, update: LinkedSnapshotUpdate, timestamp: Int64)? {
        let checkpoint = try prepareIntentMatch()
        guard checkpoint.handle.sessionId == sessionId,
              let before = checkpointState(checkpoint.state.current) else { return nil }
        let result = try submitLocalIntent(intent, sessionId: sessionId)
        guard result.outcome == .accepted,
              let update = latestRemoteSnapshot,
              update.sessionId == sessionId,
              update.matchGeneration == result.op.handle.matchGeneration,
              update.revision == result.committedRevision,
              let after = update.snapshot[keyPath: projection] else {
            onRejected(before)
            return nil
        }
        return (before, after, update, result.effectiveEpochMilliseconds)
    }

    func startNextCourtMatch(
        sessionId: UUID,
        onFailure: () -> Void,
        apply: (LinkedSnapshotUpdate) -> Void
    ) {
        do {
            let current = try prepareIntentMatch()
            try startNextIntentMatch(sessionId: sessionId)
            guard let update = latestRemoteSnapshot,
                  update.sessionId == sessionId,
                  update.matchGeneration > current.handle.matchGeneration else {
                onFailure()
                return
            }
            apply(update)
        } catch {
            onFailure()
        }
    }
}
