import Combine
import Foundation
import ScoreCore

struct LocalScoreboardKeyPoint: Codable, Equatable {
    enum Kind: String, Codable {
        case game
        case set
        case match
        case unknown

        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer().decode(String.self)
            self = Self(rawValue: value) ?? .unknown
        }
    }

    enum Side: String, Codable {
        case left
        case right
        case unknown

        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer().decode(String.self)
            self = Self(rawValue: value) ?? .unknown
        }
    }

    var kind: Kind
    var side: Side

    var isRenderable: Bool { kind != .unknown && side != .unknown }

    init?(status: KeyPointStatus?, sidesSwapped: Bool) {
        guard let status else { return nil }
        switch status.kind {
        case .game: kind = .game
        case .set: kind = .set
        case .match: kind = .match
        }
        let screenSide = TeamScreenLayout(sidesSwapped: sidesSwapped)
            .screenSide(of: TeamScreenLayout.teamID(forEngine: status.side))
        side = screenSide == .left ? .left : .right
    }

    static func syncValue(
        _ keyPoint: LocalScoreboardKeyPoint?,
        finished: Bool,
        isEditing: Bool
    ) -> LocalScoreboardKeyPoint? {
        guard !finished, !isEditing else { return nil }
        return keyPoint
    }
}

struct LocalScoreboardDisplayState: Codable, Equatable {
    var gameID: String
    var title: String
    var leftName: String
    var rightName: String
    var leftScore: String
    var rightScore: String
    var leftDetail: String?
    var rightDetail: String?
    var themeID: String
    var fontID: String
    var scoreMultiplier: Double? = nil
    var nameMultiplier: Double? = nil
    var secondaryMultiplier: Double? = nil
    var finished: Bool
    var keyPoint: LocalScoreboardKeyPoint? = nil
    var revision: UInt64
    /// Optional full-fidelity state for the process-local dedicated display.
    /// The compact fields remain the common in-process scoreboard snapshot.
    var externalState: ScoreboardDisplayState? = nil
    /// 局分/盘分（对齐安卓 DisplayTeamState.sets：乒乓球/排球/羽毛球等为局数，网球等为盘数）。
    var leftSets: Int? = nil
    var rightSets: Int? = nil
    /// 网球家族的局数/Game（对齐安卓 DisplayTeamState.games）。
    var leftGames: Int? = nil
    var rightGames: Int? = nil
    /// 斯诺克比赛抬头限免试用态（显示端据此在抬头旁渲染「限免」角标）。
    var matchTitleTrial: Bool? = nil
}

enum LocalScoreboardIntent: String, Codable, CaseIterable {
    case addLeft = "add_left"
    case addRight = "add_right"
    case subtractLeft = "subtract_left"
    case subtractRight = "subtract_right"
    case undo
    case exchangeSides = "exchange_sides"
    case requestSnapshot = "request_snapshot"
}

enum LocalScoreboardMutationPolicy {
    static func allowsMutation(
        isEditing: Bool,
        finished: Bool,
        scoringLocked: Bool
    ) -> Bool {
        !isEditing && !finished && !scoringLocked
    }
}

/// Publishes the currently visible scoreboard to a system-managed external
/// display. The source-compatible intent callback is intentionally dormant in
/// the offline release; phone-to-phone LAN control is not initialized.
@MainActor
final class LocalScoreboardSyncCoordinator: ObservableObject {
    static let shared = LocalScoreboardSyncCoordinator()

    @Published private(set) var displayState: LocalScoreboardDisplayState?

    private struct CloudAttachAttemptKey: Equatable {
        let controllerID: ObjectIdentifier
        let ownerID: String
        let gameType: String
    }

    private var snapshotProvider: (() -> LocalScoreboardDisplayState)?
    private var revision: UInt64 = 0
    private var externalOwnerID: String?
    private var externalLeaseID: UInt64?
    private var genericMatchClockOwnerID: String?
    private var genericMatchClockProvider: (() -> ScoreboardDisplayClock?)?
    private var cloudAttachTask: Task<Bool, Never>?
    /// 记录最近一次自动云绑定的 (controller, ownerID, gameType)，防止失败写 errorMessage 后
    /// 经由 objectWillChange 形成无界重发循环；显式重试、新会话或切页时重置。
    private var attemptedCloudAttachKey: CloudAttachAttemptKey?
    private var localPreviewConsumers: Set<UUID> = []
    /// 独立跟踪外接屏 `.dedicated` 状态，避免在 `@Published` 的 willSet 回调里读到旧值。
    private var externalDisplayDedicated = false
    private var wasDisplayConsumerActive = false
    private var consumerObservers = Set<AnyCancellable>()

    private static let genericMatchClockGameIDs: Set<String> = [
        "pingpong",
        "volleyball",
        "air_volleyball",
        "beach_volleyball",
        "guandan",
        "shengji",
        "simple_score"
    ]

    /// 仅在存在外接屏、云端分享或本地样式预览消费者时才构建并派发投屏快照。
    var hasActiveDisplayConsumer: Bool {
        externalDisplayDedicated
            || CloudSyncSession.shared.isSharingActive()
            || !localPreviewConsumers.isEmpty
    }

    private init() {
        externalDisplayDedicated = ExternalDisplayCoordinator.shared.status == .dedicated
        wasDisplayConsumerActive = hasActiveDisplayConsumer
        ExternalDisplayCoordinator.shared.$status
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] newStatus in
                self?.handleExternalDisplayStatusChanged(newStatus)
            }
            .store(in: &consumerObservers)
        CloudSyncSession.shared.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.reconcileDisplayConsumerState()
            }
            .store(in: &consumerObservers)
    }

    func beginLocalPreviewConsumer(id: UUID) {
        let inserted = localPreviewConsumers.insert(id).inserted
        if inserted || externalLeaseID == nil {
            reconcileDisplayConsumerState()
        }
    }

    func endLocalPreviewConsumer(id: UUID) {
        guard localPreviewConsumers.remove(id) != nil else { return }
        reconcileDisplayConsumerState()
    }

    private func handleExternalDisplayStatusChanged(_ newStatus: ExternalDisplayStatus) {
        externalDisplayDedicated = (newStatus == .dedicated)
        reconcileDisplayConsumerState()
    }

    /// 强制同步入口：
    /// - 已处于 `.inGame`：沿用原逻辑直接推送一帧最新快照；
    /// - 仍停留在 `.sharing`（例如中途开分享或此前绑定失败）：复用在途绑定或显式重试绑定，
    ///   等绑定确认后再返回结果；绑定成功后由 `markInGame` 发唯一首帧，避免重复绑定或重复发首帧。
    func forceSyncCloudDisplay() async -> Bool {
        guard snapshotProvider != nil, let ownerID = externalOwnerID else { return true }
        guard CloudSyncSession.shared.isSharingActive() else { return false }
        if CloudSyncSession.shared.state?.phase == .inGame {
            publishSnapshot()
            return true
        }
        guard CloudSyncSession.shared.state?.phase == .sharing else { return false }
        if let existingTask = cloudAttachTask {
            return await existingTask.value
        }
        attemptedCloudAttachKey = nil
        let gameType: String? = {
            if let existing = displayState?.externalState?.gameType
                ?? ScoreboardDisplayOutputs.shared.displayState?.gameType {
                return existing
            }
            guard let compact = snapshotProvider?() else { return nil }
            return decoratedExternalState(for: compact).gameType
        }()
        guard let gameType,
              let task = attachCloudSyncIfSharing(gameType: gameType, ownerID: ownerID) else {
            return false
        }
        return await task.value
    }

    private func reconcileDisplayConsumerState() {
        let active = hasActiveDisplayConsumer
        let becameActive = active && !wasDisplayConsumerActive
        wasDisplayConsumerActive = active
        if !CloudSyncSession.shared.isSharingActive() {
            attemptedCloudAttachKey = nil
        }
        guard snapshotProvider != nil else { return }
        if active {
            if becameActive || externalLeaseID == nil {
                publishSnapshot(syncInitialImmediately: externalLeaseID == nil)
            }
            // 中途开启云分享（或本地预览已开时再开启云分享）：若仍在 sharing 阶段则自动绑定一次。
            if CloudSyncSession.shared.isSharingActive(),
               CloudSyncSession.shared.state?.phase == .sharing,
               cloudAttachTask == nil,
               let ownerID = externalOwnerID,
               let controller = CloudSyncSession.shared.controller {
                let gameType = displayState?.externalState?.gameType
                    ?? ScoreboardDisplayOutputs.shared.displayState?.gameType
                if let gameType {
                    let key = CloudAttachAttemptKey(
                        controllerID: ObjectIdentifier(controller),
                        ownerID: ownerID,
                        gameType: gameType
                    )
                    if attemptedCloudAttachKey != key {
                        attachCloudSyncIfSharing(gameType: gameType, ownerID: ownerID)
                    }
                }
            }
        } else {
            cloudAttachTask?.cancel()
            cloudAttachTask = nil
            attemptedCloudAttachKey = nil
            releaseExternalLease()
            displayState = nil
        }
    }

    private func releaseExternalLease() {
        if let externalOwnerID, let externalLeaseID {
            ScoreboardDisplayOutputs.shared.release(ownerID: externalOwnerID, leaseID: externalLeaseID)
        }
        externalLeaseID = nil
    }

    func registerHost(
        snapshot: @escaping () -> LocalScoreboardDisplayState,
        handleIntent: @escaping (LocalScoreboardIntent) -> Void
    ) {
        cloudAttachTask?.cancel()
        cloudAttachTask = nil
        attemptedCloudAttachKey = nil
        releaseExternalLease()
        snapshotProvider = snapshot
        // The callback stays in the source-compatible API because every
        // scoreboard already provides one. The offline release has no remote
        // controller transport, so intents are never delivered here.
        _ = handleIntent
        let ownerID = "local-scoreboard-\(UUID().uuidString)"
        externalOwnerID = ownerID
        wasDisplayConsumerActive = hasActiveDisplayConsumer
        guard hasActiveDisplayConsumer else {
            displayState = nil
            return
        }
        var initial = snapshot()
        initial.revision = revision
        let initialExternalState = decoratedExternalState(for: initial)
        initial.externalState = initialExternalState
        externalLeaseID = ScoreboardDisplayOutputs.shared.bind(
            ownerID: ownerID,
            initial: initialExternalState
        )
        displayState = initial
        attachCloudSyncIfSharing(gameType: initialExternalState.gameType, ownerID: ownerID)
    }

    /// 云同步分享中进入记分页：绑定项目并进入 IN_GAME（对齐安卓 ScoreboardDisplayEffects）。
    @discardableResult
    private func attachCloudSyncIfSharing(gameType: String, ownerID: String) -> Task<Bool, Never>? {
        guard CloudSyncSession.shared.isSharingActive() else { return nil }
        guard CloudSyncSession.shared.canAttach(gameType: gameType) else { return nil }
        guard let controller = CloudSyncSession.shared.controller else { return nil }
        attemptedCloudAttachKey = CloudAttachAttemptKey(
            controllerID: ObjectIdentifier(controller),
            ownerID: ownerID,
            gameType: gameType
        )
        let task = Task<Bool, Never> { @MainActor [weak self, weak controller] in
            guard let self, let controller else { return false }
            defer {
                if self.externalOwnerID == ownerID {
                    self.cloudAttachTask = nil
                }
            }
            guard await controller.updateMatchGameType(gameType, requestSnapshot: false) else { return false }
            guard !Task.isCancelled,
                  self.externalOwnerID == ownerID,
                  self.snapshotProvider != nil,
                  CloudSyncSession.shared.isSessionController(controller),
                  CloudSyncSession.shared.canAttach(gameType: gameType) else { return false }
            // markInGame requests exactly one fresh, fully decorated snapshot.
            CloudSyncSession.shared.markInGame(gameType: gameType)
            return true
        }
        cloudAttachTask = task
        return task
    }

    /// Adds the launch-scoped, count-up match clock to supported generic
    /// scoreboards. The owner token prevents a departing page from clearing a
    /// newer page's provider during a navigation transition.
    func registerGenericMatchClock(
        ownerID: String,
        provider: @escaping () -> ScoreboardDisplayClock?
    ) {
        genericMatchClockOwnerID = ownerID
        genericMatchClockProvider = provider
        publishSnapshot()
    }

    func unregisterGenericMatchClock(ownerID: String) {
        guard genericMatchClockOwnerID == ownerID else { return }
        genericMatchClockOwnerID = nil
        genericMatchClockProvider = nil
        publishSnapshot()
    }

    func unregisterHost() {
        cloudAttachTask?.cancel()
        cloudAttachTask = nil
        attemptedCloudAttachKey = nil
        if CloudSyncSession.shared.state?.phase == .inGame {
            CloudSyncSession.shared.markSharing()
        }
        releaseExternalLease()
        externalOwnerID = nil
        snapshotProvider = nil
        displayState = nil
    }

    func publishSnapshot() {
        publishSnapshot(syncInitialImmediately: false)
    }

    private func publishSnapshot(syncInitialImmediately: Bool) {
        guard hasActiveDisplayConsumer, var state = snapshotProvider?() else { return }
        revision += 1
        state.revision = revision
        let externalState = decoratedExternalState(for: state)
        state.externalState = externalState
        displayState = state
        if let externalOwnerID {
            if let externalLeaseID, !syncInitialImmediately {
                ScoreboardDisplayOutputs.shared.publish(
                    ownerID: externalOwnerID,
                    leaseID: externalLeaseID,
                    state: externalState,
                    priority: state.finished ? .urgent : .normal
                )
            } else {
                releaseExternalLease()
                externalLeaseID = ScoreboardDisplayOutputs.shared.bind(
                    ownerID: externalOwnerID,
                    initial: externalState
                )
            }
        }
        // 云同步第二路分发（本地投屏与云端共用同一 DisplayState 组装）。
        CloudSyncSession.shared.publish(externalState)
    }

    private func decoratedExternalState(
        for state: LocalScoreboardDisplayState
    ) -> ScoreboardDisplayState {
        var externalState = state.externalState ?? ScoreboardDisplayState(compactState: state)
        if externalState.teams.count == 2, externalState.gameType != "doudizhu",
           externalState.layoutKind != .multiGrid, let style = externalState.appearance.style {
            let projected = style.projected(team0OnRight: externalState.sportString("team0ScreenSide") == "right")
            externalState.appearance.style = projected
            externalState.appearance.leftPanelHex = projected.panelColor(slot: "side_left") ?? externalState.appearance.leftPanelHex
            externalState.appearance.rightPanelHex = projected.panelColor(slot: "side_right") ?? externalState.appearance.rightPanelHex
            externalState.appearance.leftScoreHex = projected.renderColor("mainScore", slot: "side_left") ?? externalState.appearance.leftScoreHex
            externalState.appearance.rightScoreHex = projected.renderColor("mainScore", slot: "side_right") ?? externalState.appearance.rightScoreHex
        }
        let typography = PreferencesManager.shared.scoreboardTypography(for: ScoreboardStyleID(rawValue: state.gameID))
        if let elements = typography.elementMultipliers {
            externalState.appearance.fontSizeMultipliers = (externalState.appearance.fontSizeMultipliers ?? [:])
                .merging(elements) { _, element in element }
        }
        if externalState.clock == nil,
           Self.genericMatchClockGameIDs.contains(externalState.gameType),
           let clock = genericMatchClockProvider?() {
            externalState.clock = clock
        }
        return externalState
    }
}
