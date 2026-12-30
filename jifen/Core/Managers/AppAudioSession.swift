import AVFoundation
import Combine

/// One ordered stream of session changes. A later category switch must wait until the
/// previous player, recorder or speech batch has started, even when activation suspends.
@MainActor
final class AppAudioPlaybackSession {
    nonisolated enum Route: Sendable {
        case mixedPlayback
        case notePlayback
        case recording
    }

    static let shared = AppAudioPlaybackSession(
        configure: { try await activate($0) },
        restore: { await restoreMixedPlayback() }
    )

    private let configure: @Sendable (Route) async throws -> Void
    private let restore: @Sendable () async -> Void
    private let notifications: NotificationCenter
    private let hasRecorder: @MainActor () -> Bool
    private var exclusiveRoute: Route?
    private var tail: Task<Void, Never>?

    init(
        configure: @escaping @Sendable (Route) async throws -> Void,
        restore: @escaping @Sendable () async -> Void = {},
        hasRecorder: @escaping @MainActor () -> Bool = { RecordNoteAudioManager.shared.hasRecorder },
        notifications: NotificationCenter = .default
    ) {
        self.configure = configure
        self.restore = restore
        self.hasRecorder = hasRecorder
        self.notifications = notifications
    }

    /// A category change made by this queue also generates a route notification.
    /// Only a lost device or the beginning of a system interruption stops clients.
    func onInterruption(_ stop: @escaping @MainActor () -> Void) -> AnyCancellable {
        notifications.publisher(for: AVAudioSession.interruptionNotification)
            .merge(with: notifications.publisher(for: AVAudioSession.routeChangeNotification))
            .receive(on: DispatchQueue.main)
            .sink { notification in
                let info = notification.userInfo
                if notification.name == AVAudioSession.interruptionNotification {
                    guard info?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
                } else {
                    guard info?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
                }
                stop()
            }
    }

    /// Cancellation suppresses both the start and the error callback. It never lets
    /// another request race an activation that is already in progress.
    @discardableResult
    func enqueue(
        _ route: Route = .mixedPlayback,
        isCurrent: @escaping () -> Bool = { true },
        start: @escaping @MainActor () async throws -> Void,
        onFailure: @escaping @MainActor (Error) -> Void
    ) -> Task<Void, Never> {
        let previous = tail
        let task = Task { @MainActor in
            await previous?.value
            guard !Task.isCancelled, isCurrent() else { return }
            let canConfigure = exclusiveRoute == nil && !hasRecorder()
            let takesExclusiveRoute = canConfigure && route != .mixedPlayback
            do {
                // Effects and speech can share the current player/recorder category.
                if canConfigure {
                    try await configure(route)
                } else if route != .mixedPlayback {
                    throw AudioError.recordingInProgress
                }
                guard !Task.isCancelled, isCurrent() else { throw CancellationError() }
                if takesExclusiveRoute { exclusiveRoute = route }
                try await start()
            } catch {
                // setCategory may already have succeeded even if activation failed.
                if takesExclusiveRoute {
                    exclusiveRoute = nil
                    await restore()
                }
                if !Task.isCancelled, isCurrent() { onFailure(error) }
            }
        }
        tail = task
        return task
    }

    /// Serialize teardown with activation so a late stop cannot deactivate the next owner.
    func endExclusive(_ route: Route) {
        guard exclusiveRoute == route else { return }
        let previous = tail
        tail = Task { @MainActor in
            await previous?.value
            guard exclusiveRoute == route else { return }
            exclusiveRoute = nil
            await restore()
        }
    }

    func waitUntilIdle() async {
        await tail?.value
    }

    nonisolated enum AudioError: Error {
        case activationFailed
        case recordingInProgress
        case playbackFailed
    }

    @concurrent
    private nonisolated static func restoreMixedPlayback() async {
        let session = AVAudioSession.sharedInstance()
        // An interruption may already have made the session inactive. Always drop HFP.
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        do {
            try session.setCategory(.playback, mode: .default, options: .mixWithOthers)
        } catch {
            #if DEBUG
            print("Error restoring mixed audio: \(error)")
            #endif
        }
    }

    @concurrent
    nonisolated static func activate(_ route: Route = .mixedPlayback) async throws {
        dispatchPrecondition(condition: .notOnQueue(.main))
        let session = AVAudioSession.sharedInstance()
        switch route {
        case .mixedPlayback:
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        case .notePlayback:
            try session.setCategory(.playback, mode: .default)
        case .recording:
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
        }
        try Task.checkCancellation()
        if #available(iOS 27.0, *) {
            guard try await session.activate(options: []) else { throw AudioError.activationFailed }
        } else {
            try session.setActive(true)
        }
    }
}
