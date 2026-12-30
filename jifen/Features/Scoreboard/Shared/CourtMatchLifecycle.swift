import Foundation
import RecordCore
import ScoreCore

/// An unchanged linked break must not rewind the local timer or discard its undo history.
enum CourtBreakRestoration {
    static func restore(
        _ saved: OfficialBreakState,
        nowMilliseconds: Int64 = Int64(Date().timeIntervalSince1970 * 1_000)
    ) -> OfficialBreakSession {
        var session = OfficialBreakSession(state: saved)
        session.reconcileAfterRestore(nowMilliseconds: nowMilliseconds)
        return session
    }

    /// nil keeps the existing session. An empty session clears a stopped or missing break.
    static func replacement(
        for current: OfficialBreakState?,
        from remote: OfficialBreakState?,
        nowMilliseconds: Int64 = Int64(Date().timeIntervalSince1970 * 1_000)
    ) -> OfficialBreakSession? {
        guard let remote, remote.isRunning else { return OfficialBreakSession() }
        if let current,
           current.kind == remote.kind,
           current.startedWallClockMilliseconds == remote.startedWallClockMilliseconds,
           current.durationSeconds == remote.durationSeconds,
           current.isRunning == remote.isRunning {
            return nil
        }
        return restore(remote, nowMilliseconds: nowMilliseconds)
    }
}

/// Both courts keep a distinct session for every match, including rematches on one watch link.
@MainActor
protocol CourtMatchStore: AnyObject {
    associatedtype MatchState: Equatable
    var state: MatchState { get }
    var sessionId: UUID { get }
    func prepareForDiscard() async
    func cancelDiscardPreparation()
    var isManagedByLink: Bool { get set }
    var linkedMatchGeneration: UInt64? { get }
    func makeFreshMatchStore(initialState: MatchState?) -> Self
    func persistSnapshot(completion: ((Bool) -> Void)?)
    func applyLinkedProjection(
        _ state: MatchState,
        detailedActions: [DetailedScoreAction],
        revision: UInt64,
        matchGeneration: UInt64
    ) -> Bool
}

extension RallySessionStore: CourtMatchStore {}
extension TennisSessionStore: CourtMatchStore {}

extension CourtMatchStore {
    /// 先保存最新快照，再隐藏首页入口。退场动画和手表解绑由各页面负责。
    func pauseForExit(onPaused: @escaping () -> Void, onError: @escaping (String) -> Void) {
        persistSnapshot { [self] saved in
            guard saved else { return }
            Task { @MainActor in
                do {
                    try await MatchEndSession.pause(sessionID: sessionId)
                    onPaused()
                } catch {
                    onError(UserFacingError.message(for: error))
                }
            }
        }
    }

    func discardForExit(onDiscarded: @escaping () -> Void, onError: @escaping (String) -> Void) {
        Task { @MainActor in
            await prepareForDiscard()
            do {
                try await MatchEndSession.discard(sessionID: sessionId)
                onDiscarded()
            } catch {
                cancelDiscardPreparation()
                onError(UserFacingError.message(for: error))
            }
        }
    }

    /// Only install the local rematch if both the finished and the new snapshots were saved.
    func persistRematch(completion: @escaping (Self?) -> Void) {
        persistSnapshot { [self] saved in
            guard saved else {
                completion(nil)
                return
            }
            let next = makeFreshMatchStore(initialState: nil)
            next.persistSnapshot { completion($0 ? next : nil) }
        }
    }

    func replacementForLinkedMatch(
        generation: UInt64,
        state: MatchState,
        startsNewMatch: Bool = false
    ) -> Self? {
        if let linkedMatchGeneration {
            guard generation > linkedMatchGeneration else { return nil }
        } else if !startsNewMatch {
            return nil
        }
        let next = makeFreshMatchStore(initialState: state)
        next.isManagedByLink = true
        return next
    }
}
