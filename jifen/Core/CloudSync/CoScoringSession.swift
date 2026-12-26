import Foundation
import Combine
import UIKit
import ScoreCore

/// 协作计分房间会话：房主（host）或协作计分端（guest）常驻。
/// 显示端仍走 RemoteDisplaySession（joinMode=display），不占协作名额。
@MainActor
final class CoScoringSession: ObservableObject {
    struct RoomState: Equatable {
        var matchId: String
        var shortCode: String
        var shortCodeExpiry: Int64
        var role: CoScoreRole
        var gameType: String?
        var started: Bool
        var guestWriteAllowed: Bool
        var guestSeatId: String?
        var protocolVersion: Int
        var redName: String
        var blueName: String
    }

    static func initialProjectSetup(gameType: GameType, redName: String, blueName: String) -> SportsSetupResult {
        guard gameType == .beachVolleyball || gameType == .padel else {
            return SportsSetupResult(team1Name: redName, team2Name: blueName)
        }
        let defaults = DefaultParticipantNames.doublesSideNames(for: gameType)
        let roomRed = NSLocalizedString("co_score_default_red", value: "主队", comment: "")
        let roomBlue = NSLocalizedString("co_score_default_blue", value: "客队", comment: "")
        return SportsSetupResult(
            team1Name: redName.isEmpty || redName == roomRed ? defaults.left : redName,
            team2Name: blueName.isEmpty || blueName == roomBlue ? defaults.right : blueName
        )
    }

    struct Recovery: Codable, Equatable {
        var matchId: String
        var shortCode: String
        var role: String
        var gameType: String?
        var started: Bool
        var guestSeatId: String?
        var redName: String
        var blueName: String
        var protocolVersion: Int
        // 旧记录没有以下字段：全部可选以兼容。
        var shortCodeExpiry: Int64?
        var localRecordID: UUID? = nil
        var localBoardRecordID: String? = nil
        var confirmedRed: Int?
        var confirmedBlue: Int?
        var accountId: String?
        var projectStartRevision: Int? = nil
        var confirmedScoreText: String? = nil
        var confirmedAt: Date? = nil

        var scoreText: String? {
            guard started else { return nil }
            if let confirmedScoreText { return confirmedScoreText }
            // Older project records contain placeholder red/blue values, except basketball.
            guard protocolVersion == 1 || gameType == "basketball" || gameType == "three_basketball",
                  let confirmedRed, let confirmedBlue else { return nil }
            return "\(confirmedRed) : \(confirmedBlue)"
        }
    }

    static let shared = CoScoringSession(
        defaults: .standard,
        currentAccount: { SessionStore.shared.user?.id },
        requestTicket: { try await CoScoringAPI.shared.rtToken(matchId: $0, guestSeatId: $1) }
    )
    static let bannerDurationSeconds: TimeInterval = 6

    @Published private(set) var room: RoomState?
    private var roomClock: ScoreboardServerClock?

    var basketballNow: Int64 {
        roomClock?.milliseconds ?? ScoreboardClientConfigStore.shared.serverMilliseconds
            ?? Int64(Date().timeIntervalSince1970 * 1_000)
    }

    private func sampleClock(_ envelope: WsEnvelope, for incoming: CoScoreSnapshot) {
        guard incoming.matchId == room?.matchId,
              incoming.revision >= (snapshot?.revision ?? 0),
              (incoming.projectStartRevision ?? Int.max) >= (snapshot?.projectStartRevision ?? 0),
              let sample = ScoreboardServerClock(envelope.timestamp) else { return }
        roomClock = sample
    }

    @Published private(set) var snapshot: CoScoreSnapshot?
    @Published private(set) var devices: [CoScoreDevice] = []
    @Published private(set) var connectionState: WsConnectionState = .disconnected
    @Published private(set) var errorMessage: String?
    @Published private(set) var joinBanner: CoScoreGuestJoined?
    @Published private(set) var isBusy = false
    @Published private(set) var isEnding = false
    @Published private(set) var endFailed = false
    @Published private(set) var recovery: Recovery?
    @Published private(set) var toast: String?
    @Published private(set) var lastServerEndedRoomID: String?
    @Published private(set) var roomVersion: Int?
    @Published private(set) var joined = false

    struct ProjectBridgeCallbacks {
        let onSnapshotUpdated: (CoScoreSnapshot) -> Void
        let onSnapshotConflict: (CoScoreSnapshot) -> Void
        let onWriteRejected: (String?) -> Void
        var onPermissionChanged: ((Bool) -> Void)? = nil
        var pendingPreview: (() -> String?)? = nil
        let drainPending: (TimeInterval) async -> Bool
        let detach: () -> Void
    }

    private struct PendingReviewHandoff {
        let accountId: String?
        let matchId: String
        let preview: String
    }

    private struct ProjectBridgeBinding {
        let id: UUID
        let identity: CoScorePendingIdentity?
        let projectStartRevision: Int
        let matchId: String?
        let callbacks: ProjectBridgeCallbacks
    }

    private var onSnapshotUpdated: ((CoScoreSnapshot) -> Void)? { projectBridge?.callbacks.onSnapshotUpdated }
    private var onSnapshotConflict: ((CoScoreSnapshot) -> Void)? { projectBridge?.callbacks.onSnapshotConflict }
    private var onWriteRejected: ((String?) -> Void)? { projectBridge?.callbacks.onWriteRejected }
    private var onPermissionChanged: ((Bool) -> Void)? { projectBridge?.callbacks.onPermissionChanged }
    private var drainPending: ((TimeInterval) async -> Bool)? { projectBridge?.callbacks.drainPending }

    private var wsHandlerIDs: [(WsMessageType, UUID)] = []
    private var connectionCancellable: AnyCancellable?
    private var bannerTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var inviteRefreshTask: Task<String?, Never>?
    private var permissionGeneration = 0
    private var permissionVersion: Int?
    private var deviceListVersion: Int?
    private var roomRevision = 0
    private var attached = false
    private var boundAccountId: String?
    #if DEBUG
    private var clearedUITestLastProjectAccounts: Set<String> = []
    #endif
    private let defaults: UserDefaults
    private let currentAccount: () -> String?
    private let createWaitingRoom: (String) async throws -> CloudMatch
    private let requestTicket: (String, String?) async throws -> CloudRtTokenResponse
    let pendingJournal: CoScorePendingJournal

    /// A project snapshot is shared with the active bridge only after the room
    /// identity, write permission and project generation have been checked.
    struct AcceptedProjectFrame {
        let snapshot: CoScoreSnapshot
        let identity: CoScorePendingIdentity
        let projectStartRevision: Int
    }

    /// Bridges share one restoration contract: the journal belongs to the exact
    /// account, room, role, seat, protocol and game generation of this session.
    private var projectBridge: ProjectBridgeBinding?
    private var lastProjectFrame: AcceptedProjectFrame?
    /// 同房间、同账号换项目时把旧桥未确认计分预览交接给新计分板，核对后或离房/切号时清除。
    private var carriedPendingReview: PendingReviewHandoff?

    init(defaults: UserDefaults, currentAccount: @escaping () -> String?,
         createWaitingRoom: @escaping (String) async throws -> CloudMatch = {
             try await CoScoringAPI.shared.createWaitingRoom(name: $0)
         },
         requestTicket: @escaping (String, String?) async throws -> CloudRtTokenResponse,
         pendingJournal: CoScorePendingJournal? = nil) {
        self.defaults = defaults
        self.currentAccount = currentAccount
        self.requestTicket = requestTicket
        self.createWaitingRoom = createWaitingRoom
        self.pendingJournal = pendingJournal ?? CoScorePendingJournal(directory:
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("jifen-v3/co-scoring-pending", isDirectory: true))
    }

    var isActive: Bool { room != nil }
    var isHost: Bool { room?.role == .host }
    var isGuest: Bool { room?.role == .guest }

    var canRestartProject: Bool {
        isHost && room?.started == true && snapshot?.projectState != nil && snapshot?.projectStartRevision != nil
    }

    var canWrite: Bool {
        guard let room, room.started else { return false }
        return room.role == .host || room.guestWriteAllowed
    }

    var guestDevice: CoScoreDevice? {
        devices.first { $0.role == .guest }
    }

    /// 稳定设备标识：同一安装重复加入使用同一 deviceId，服务端据此幂等占座。
    static var deviceId: String {
        let key = "coScoring.deviceId"
        if let value = UserDefaults.standard.string(forKey: key), !value.isEmpty { return value }
        let value = UUID().uuidString
        UserDefaults.standard.set(value, forKey: key)
        return value
    }

    static var deviceName: String {
        let trimmed = UIDevice.current.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return String((trimmed.isEmpty ? "iPhone" : trimmed).prefix(32))
    }

    static var deviceType: String {
        UIDevice.current.userInterfaceIdiom == .pad ? "tablet" : "phone"
    }

    private var shortCodeExpired: Bool {
        guard let room else { return true }
        return room.shortCode.isEmpty || room.shortCodeExpiry <= Int64(Date().timeIntervalSince1970 * 1_000)
    }

    // MARK: - 创建 / 加入

    /// 首页「创建房间」：先建房发码，房主稍后通过 startProject 选项目。
    @discardableResult
    func createRoom() async -> Bool {
        guard !isBusy, let account = recoveryAccountId else { return false }
        refreshRecovery()
        guard recovery == nil, room == nil else {
            errorMessage = NSLocalizedString(
                "scoring_room_finish_current_first",
                value: "请先继续或结束当前房间",
                comment: ""
            )
            return false
        }
        errorMessage = nil
        isBusy = true
        defer { isBusy = false }
        do {
            let match = try await createWaitingRoom(
                "scoring_room_" + String(Int(Date().timeIntervalSince1970 * 1_000))
            )
            guard account == recoveryAccountId else { return false }
            // The server has already created this room. Recover the same room if
            // the ticket or invite code request fails or the app is closed here.
            let saved = Recovery(
                matchId: match.id, shortCode: "", role: CoScoreRole.host.rawValue, started: false,
                redName: NSLocalizedString("co_score_default_red", value: "主队", comment: ""),
                blueName: NSLocalizedString("co_score_default_blue", value: "客队", comment: ""),
                protocolVersion: 2,
                localRecordID: UUID(), accountId: account
            )
            persistRecovery(saved, accountId: account)
            return await connectSavedRoom(saved, owner: account)
        } catch {
            if account == recoveryAccountId { errorMessage = CoScoringErrorMapper.genericMessage(error) }
            return false
        }
    }

    /// Create an already-started room from the current standalone board.
    @discardableResult
    func createBoardRoom(_ invitation: CoScoringBoardInvitation) async -> Bool {
        guard !isBusy, CoScoringProjectSupport.supportsCollaborativeWrite(invitation.gameType) else { return false }
        refreshRecovery()
        if room != nil || recovery != nil {
            guard let record = recovery, record.role == CoScoreRole.host.rawValue,
                  record.gameType == invitation.gameType,
                  let sourceID = invitation.localRecordID, record.localRecordID == sourceID else {
                errorMessage = NSLocalizedString(
                    "scoring_room_finish_current_first",
                    value: "请先继续或结束当前房间",
                    comment: ""
                )
                return false
            }
            if room == nil { return await resumeFromRecovery() }
            return room?.role == .host && room?.matchId == record.matchId
        }
        guard let account = recoveryAccountId else { return false }
        errorMessage = nil
        isBusy = true
        defer { isBusy = false }
        let gameType = invitation.gameType
        do {
            let now = Int64(Date().timeIntervalSince1970 * 1_000)
            let match = try await CoScoringAPI.shared.createBoardRoom(
                name: gameType + "_co_" + String(now),
                gameType: gameType,
                projectState: invitation.project,
                participants: invitation.participants
            )
            guard recoveryAccountId == account else { return false }
            // Persist the created room before acquiring a short code or websocket
            // ticket. A transient failure must not leave a second room on retry.
            setRoom(RoomState(
                matchId: match.id, shortCode: "", shortCodeExpiry: 0, role: .host,
                gameType: gameType, started: true, guestWriteAllowed: false, guestSeatId: nil,
                protocolVersion: 2, redName: invitation.redName, blueName: invitation.blueName
            ), hostRecordID: invitation.localRecordID, hostBoardRecordID: invitation.localBoardRecordID)
            snapshot = CoScoreSnapshot(
                matchId: match.id, revision: 0, red: invitation.redScore, blue: invitation.blueScore,
                started: true, gameType: gameType, guestWriteAllowed: false, guestSeatId: nil,
                roomVersion: nil, projectState: invitation.project, ackOpId: nil, opId: nil,
                participants: invitation.participants
            )
            saveLastStartedProject(gameType)
            saveRecovery()
            await reconnectIfNeeded()
            return room?.matchId == match.id
        } catch {
            errorMessage = CoScoringErrorMapper.genericMessage(error)
            return false
        }
    }

    private func createShortCode(matchId: String, account: String) async throws -> CloudShortCodeResponse {
        var lastError: Error?
        for attempt in 0..<3 {
            guard recoveryAccountId == account, !Task.isCancelled else { throw CancellationError() }
            do {
                let response = try await CoScoringAPI.shared.shortCode(matchId: matchId)
                if !response.code.isEmpty { return response }
            } catch {
                lastError = error
            }
            if attempt < 2 { try? await Task.sleep(nanoseconds: 800_000_000) }
        }
        throw lastError ?? APIClientError.invalidResponse
    }

    /// 复制/分享前向服务端刷新房间短码（Android hostInviteCode 同口径）。
    /// 仍在有效期内直接复用；过期/缺失时串行刷新一次，失败返回 nil。
    func hostInviteCode() async -> String? {
        guard let room, room.role == .host else { return nil }
        if !shortCodeExpired { return room.shortCode }
        if let task = inviteRefreshTask { return await task.value }
        let matchId = room.matchId
        let task = Task<String?, Never> { @MainActor [weak self] in
            guard let self else { return nil }
            do {
                let response = try await CoScoringAPI.shared.shortCode(matchId: matchId)
                guard !response.code.isEmpty, self.room?.matchId == matchId else { return nil }
                self.room?.shortCode = response.code
                self.room?.shortCodeExpiry = response.expiresAt
                self.saveRecovery()
                return response.code
            } catch {
                self.errorMessage = CoScoringErrorMapper.genericMessage(error)
                self.showToast(NSLocalizedString(
                    "scoring_room_code_refresh_failed",
                    value: "房间码刷新失败，请稍后重试",
                    comment: ""
                ))
                return nil
            }
        }
        inviteRefreshTask = task
        let code = await task.value
        inviteRefreshTask = nil
        return code
    }

    /// 复制/分享成功后由 UI 调用，让恢复记录保存最新短码。
    func rememberInviteCode(_ code: String) {
        guard let room, room.role == .host, !code.isEmpty else { return }
        self.room?.shortCode = code
        saveRecovery()
    }

    /// 用六位码加入协作计分（joinMode=co_scoring），默认只读，等待房主授权。
    @discardableResult
    func joinCoScoring(code: String) async -> Bool {
        await joinRoom(code: code, viewing: false) == .joined
    }

    enum ViewingJoinResult {
        case joined
        case displayOnly
        case failed
    }

    /// Prefer the room's device roster so the host can see and grant access to
    /// an app viewer. Legacy rooms and full rosters still support casting.
    func joinRoomForViewing(code: String) async -> ViewingJoinResult {
        await joinRoom(code: code, viewing: true)
    }

    private func joinRoom(code: String, viewing: Bool) async -> ViewingJoinResult {
        guard !isBusy, let account = recoveryAccountId else { return .failed }
        refreshRecovery()
        guard recovery == nil, room == nil else {
            errorMessage = NSLocalizedString("scoring_room_finish_current_first", value: "请先继续或结束当前房间", comment: "")
            return .failed
        }
        let normalized = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.count == 6, normalized.allSatisfy(\.isNumber) else {
            errorMessage = NSLocalizedString("sync_code_invalid", value: "短码无效", comment: "")
            return .failed
        }
        errorMessage = nil
        isBusy = true
        defer { isBusy = false }
        do {
            // 老服务端可能把请求当观看端并消耗短码：先查 join options 再决定用哪种模式。
            let options: CoScoringJoinOptionsResponse
            do {
                options = try await CoScoringAPI.shared.joinOptions(code: normalized)
            } catch {
                if viewing, account == recoveryAccountId { return .displayOnly }
                throw error
            }
            guard account == recoveryAccountId else { return .failed }
            if viewing, !options.supportsRosterViewing { return .displayOnly }
            guard options.supportsCoScoring else {
                errorMessage = NSLocalizedString("co_score_join_not_available", value: "该房间未开放协同计分", comment: "")
                return .failed
            }
            let registration = options.supportsScoringDeviceRoster == true
                ? CoScoringDeviceRegistration(
                    deviceId: Self.deviceId,
                    name: Self.deviceName,
                    deviceType: Self.deviceType
                )
                : nil
            let response = try await CoScoringAPI.shared.join(
                code: normalized,
                mode: "co_scoring",
                scoringDevice: registration
            )
            guard account == recoveryAccountId else { return .failed }
            if viewing, response.role == CoScoreRole.host.rawValue { return .displayOnly }
            guard response.joinMode == nil || response.joinMode == "co_scoring",
                  response.role != CoScoreRole.host.rawValue else {
                errorMessage = NSLocalizedString("co_score_join_not_available", value: "该房间未开放协同计分", comment: "")
                return .failed
            }
            let version = response.protocolVersion ?? options.protocolVersion ?? 2
            if let gameType = response.gameType ?? options.gameType, response.started == true,
               !CoScoringProjectSupport.supportsCollaborativeWrite(gameType) {
                // 已开始但项目不在 iOS 可写范围：立即释放协作名额，避免占座后无法计分。
                _ = try? await CoScoringAPI.shared.leave(
                    matchId: response.matchId,
                    guestSeatId: response.guestSeatId
                )
                guard account == recoveryAccountId else { return .failed }
                if viewing { return .displayOnly }
                errorMessage = NSLocalizedString(
                    "co_score_project_unsupported_join",
                    value: "该项目的房间暂不支持在 iPhone 上一起计分，可选择「仅观看」。",
                    comment: ""
                )
                return .failed
            }
            connect(matchId: response.matchId, token: response.wsToken, wsUrl: response.resolvedWsUrl)
            setRoom(RoomState(
                matchId: response.matchId,
                shortCode: normalized,
                shortCodeExpiry: 0,
                role: .guest,
                gameType: response.gameType ?? options.gameType,
                started: response.started ?? options.started ?? false,
                guestWriteAllowed: false,
                guestSeatId: response.guestSeatId,
                protocolVersion: version,
                redName: NSLocalizedString("co_score_default_red", value: "主队", comment: ""),
                blueName: NSLocalizedString("co_score_default_blue", value: "客队", comment: "")
            ))
            return .joined
        } catch {
            guard account == recoveryAccountId else { return .failed }
            if viewing, CoScoringErrorMapper.shouldFallbackToDisplay(error) { return .displayOnly }
            errorMessage = CoScoringErrorMapper.joinMessage(error)
            return .failed
        }
    }


    /// 只读观看：返回可用于全屏渲染的显示会话（不复用协作名额）。
    func makeDisplaySession(code: String) -> RemoteDisplaySession {
        RemoteDisplaySession(code: code)
    }

    // MARK: - 房主：开始首个项目

    /// 首版一个房间只允许开始一次；成功后写入房间项目并广播首帧。
    /// 用原生 Setup 的确认结果开赛（队名、规则、节时、加时都进入开场检查点）。
    @discardableResult
    func startBasketballProject(setup: SportsSetupResult, previousProjectRevision: Int? = nil) async -> Bool {
        let mode: BasketballGameMode = setup.basketballMode == "three_x_three" ? .threeXThree : .fiveVFive
        let ruleSet = BasketballRuleSet(rawValue: setup.basketballRuleSet ?? "fiba") ?? .fiba
        return await startBasketballProject(
            gameMode: mode,
            leftName: setup.team1Name,
            rightName: setup.team2Name,
            ruleSet: ruleSet,
            periodSeconds: setup.basketballPeriodSeconds,
            overtimeSeconds: setup.basketballOvertimeSeconds,
            previousProjectRevision: previousProjectRevision
        )
    }

    /// Generic host start used by the room project picker. Basketball keeps
    /// its existing `basketball.clock.v1` checkpoint; S1 rally/line projects
    /// use the native reducer checkpoint from `CoScoreS1CheckpointFactory`.
    @discardableResult
    func startProject(gameType: GameType, setup: SportsSetupResult, previousProjectRevision: Int? = nil) async -> Bool {
        if gameType == .basketball || gameType == .threeBasketball {
            var basketballSetup = setup
            basketballSetup.basketballMode = gameType == .threeBasketball ? "three_x_three" : "five_v_five"
            return await startBasketballProject(setup: basketballSetup, previousProjectRevision: previousProjectRevision)
        }
        let wire: CoScoreProjectState
        let projectType: String
        let participants: [CoScoreJSON]
        let names: (left: String, right: String)
        if let adapter = TennisRoomProject(gameType.scoreCoreGameType(isSingles: setup.isSingles ?? true)?.rawValue ?? "") {
            wire = adapter.initial(setup: setup)
            projectType = adapter.gameType
            participants = adapter.participants(wire)
            guard let state = adapter.decode(wire) else { return false }
            names = (state.leftName, state.rightName)
        } else if let (adapter, initial) = NativeSpecialtyRoomCatalog.initial(gameType: gameType, setup: setup) {
            wire = initial
            projectType = adapter.gameType
            participants = adapter.participants(wire)
            names = (setup.team1Name, setup.team2Name)
        } else {
            guard let core = CoScoreS1AppGameTypeBridge.coreGameType(for: gameType, isSingles: setup.isSingles ?? true),
                  CoScoringProjectSupport.supportsCollaborativeWrite(core.rawValue),
                  let checkpoint = CoScoreS1CheckpointFactory.checkpoint(gameType: core, setup: setup) else { return false }
            wire = CoScoreS1WireCodec.encode(checkpoint)
            projectType = checkpoint.gameType.rawValue
            participants = CoScoreS1Display.participants(checkpoint: checkpoint, updatedAt: Int64(Date().timeIntervalSince1970 * 1000))
            names = checkpoint.names
        }
        return await submitProjectStart(gameType: projectType, project: wire, participants: participants,
                                        names: names, previousProjectRevision: previousProjectRevision)
    }

    @discardableResult
    func startBasketballProject(
        gameMode: BasketballGameMode = .fiveVFive,
        leftName: String? = nil,
        rightName: String? = nil,
        ruleSet: BasketballRuleSet = .fiba,
        periodSeconds: Int? = nil,
        overtimeSeconds: Int? = nil,
        previousProjectRevision: Int? = nil
    ) async -> Bool {
        guard let room else { return false }
        let gameType = gameMode == .threeXThree ? "three_basketball" : "basketball"
        let left = (leftName?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? room.redName
        let right = (rightName?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? room.blueName
        let state = BasketballMatchEngine.initial(
            leftName: left,
            rightName: right,
            gameMode: gameMode,
            ruleSet: ruleSet,
            periodDurationSeconds: periodSeconds,
            overtimeDurationSeconds: overtimeSeconds
        )
        let now = basketballNow
        let checkpoint = CoScoreBasketballCodec.encode(
            gameType: gameType,
            state: state,
            anchorEpochMs: now,
            clockStarted: false
        )
        let participants = CoScoreBasketballDisplay.participants(
            gameType: gameType,
            state: state,
            updatedAt: now,
            clockStarted: false
        )
        return await submitProjectStart(gameType: gameType, project: checkpoint, participants: participants,
                                        names: (left, right), previousProjectRevision: previousProjectRevision)
    }

    private func submitProjectStart(gameType: String, project: CoScoreProjectState, participants: [CoScoreJSON],
                                    names: (String, String), previousProjectRevision: Int?) async -> Bool {
        guard let room, room.role == .host, !isBusy, !isEnding, !participants.isEmpty else { return false }
        if room.started {
            guard let previousProjectRevision, canRestartProject,
                  snapshot?.projectStartRevision == previousProjectRevision else {
                errorMessage = NSLocalizedString("scoring_room_project_not_ready", comment: "")
                return false
            }
        } else if previousProjectRevision != nil {
            return false
        }
        let account = recoveryAccountId
        errorMessage = nil
        isBusy = true
        defer { isBusy = false }
        if let previousProjectRevision {
            if let drainPending, !(await drainPending(5)) {
                errorMessage = NSLocalizedString("co_score_end_pending_network", comment: "")
                return false
            }
            guard self.room?.matchId == room.matchId, recoveryAccountId == account,
                  snapshot?.projectStartRevision == previousProjectRevision else { return false }
        }
        let request = CoScoringStartRequest(gameType: gameType, projectState: project, participants: participants,
                                            previousProjectRevision: previousProjectRevision)
        do {
            let response: CoScoringStartResponse
            do {
                response = try await CoScoringAPI.shared.start(matchId: room.matchId, request: request)
            } catch where (error as? URLError) != nil || (CoScoringErrorMapper.statusCode(error) ?? 0) >= 500 {
                guard self.room?.matchId == room.matchId, recoveryAccountId == account else { return false }
                response = try await CoScoringAPI.shared.start(matchId: room.matchId, request: request)
            }
            guard self.room?.matchId == room.matchId, recoveryAccountId == account,
                  response.matchId == room.matchId, response.started else { return false }
            let generation = response.projectStartRevision
            let revision = response.revision ?? generation ?? 0
            if previousProjectRevision != nil, generation == nil {
                errorMessage = NSLocalizedString("scoring_room_project_not_ready", comment: "")
                return false
            }
            // A replay can acknowledge a start after players have already scored.
            if response.replayed != true || generation == revision {
                let seed = CoScoreSnapshot(
                    matchId: room.matchId, revision: revision, red: 0, blue: 0, started: true, gameType: gameType,
                    guestWriteAllowed: response.guestWriteAllowed ?? self.room?.guestWriteAllowed ?? false,
                    guestSeatId: response.guestSeatId ?? self.room?.guestSeatId,
                    projectState: project, ackOpId: nil, opId: nil, participants: participants,
                    projectStartRevision: generation
                )
                if snapshot == nil || (snapshot?.revision ?? -1) < revision { _ = apply(snapshot: seed) }
            }

            if snapshot?.projectStartRevision != generation || snapshot?.gameType != gameType || snapshot?.projectState == nil {
                await reconnectIfNeeded(force: true)
                for _ in 0..<40 {
                    guard self.room?.matchId == room.matchId, recoveryAccountId == account, !Task.isCancelled else { return false }
                    if snapshot?.projectStartRevision == generation, snapshot?.gameType == gameType, snapshot?.projectState != nil { break }
                    if let current = snapshot?.projectStartRevision, let generation, current > generation { return false }
                    try await Task.sleep(for: .milliseconds(100))
                }
            }
            guard self.room?.matchId == room.matchId, recoveryAccountId == account,
                  snapshot?.projectStartRevision == generation,
                  snapshot?.gameType == gameType, snapshot?.projectState != nil else {
                errorMessage = NSLocalizedString("scoring_room_project_not_ready", comment: "")
                return false
            }
            self.room?.redName = names.0
            self.room?.blueName = names.1
            saveLastStartedProject(gameType)
            saveRecovery()
            return true
        } catch {
            guard self.room?.matchId == room.matchId, recoveryAccountId == account else { return false }
            if CoScoringErrorMapper.serverCode(error) == "PROJECT_CHANGED" {
                await reconnectIfNeeded(force: true)
            }
            errorMessage = CoScoringErrorMapper.genericMessage(error)
            return false
        }
    }

    // MARK: - 房主：权限

    /// 摘要列表、完整设备列表和全局加入通知统一走这一个动作。
    /// 请求携带「当前可写设备」与目标设备座位；服务端用 roomVersion 拒绝过期授权。
    func setDeviceWriteAllowed(
        targetSeatId: String,
        writeAllowed: Bool,
        currentWriterSeatId: String?,
        completion: ((Bool) -> Void)? = nil
    ) {
        guard let room, room.role == .host, !isEnding else {
            completion?(false)
            return
        }
        let generation = permissionGeneration
        let expectedWriter = currentWriterSeatId
        let versionAtRequest = permissionVersion
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let response: CoScoringPermissionResponse
                if self.roomVersion == nil {
                    // 旧服务端没有 roster 版本：沿用旧字段，避免多发未知字段。
                    response = try await CoScoringAPI.shared.setPermission(
                        matchId: room.matchId,
                        writeAllowed: writeAllowed,
                        guestSeatId: targetSeatId
                    )
                } else {
                    response = try await CoScoringAPI.shared.setPermission(
                        matchId: room.matchId,
                        writeAllowed: writeAllowed,
                        guestSeatId: expectedWriter,
                        targetGuestSeatId: targetSeatId
                    )
                }
                // 异步回来时房间、座位或版本已变化：结果不得作用于过期设备。
                guard generation == self.permissionGeneration,
                      self.room?.matchId == room.matchId else {
                    completion?(false)
                    return
                }
                if self.permissionVersion != versionAtRequest {
                    // The authoritative roster may arrive over the socket before the HTTP response.
                    // Acknowledge the requested state without overwriting that newer roster.
                    completion?(self.devices.contains {
                        $0.seatId == targetSeatId && $0.isGuest && $0.writeAllowed == writeAllowed
                    })
                    return
                }
                if writeAllowed {
                    guard response.guestSeatId == targetSeatId else {
                        completion?(false)
                        return
                    }
                } else if let seat = response.guestSeatId, seat == targetSeatId {
                    // 降权必须确实落在目标座位上；否则视为过期，不改本地。
                    completion?(false)
                    return
                }
                self.applyLocalPermission(
                    writeAllowed: writeAllowed,
                    seatId: response.guestSeatId,
                    targetSeatId: targetSeatId
                )
                self.showToast(writeAllowed
                    ? NSLocalizedString("scoring_room_permission_granted", value: "已允许协作设备计分", comment: "")
                    : NSLocalizedString("scoring_room_permission_revoked", value: "已改为只读", comment: ""))
                completion?(true)
            } catch {
                guard generation == self.permissionGeneration else {
                    completion?(false)
                    return
                }
                if CoScoringErrorMapper.serverCode(error) == "STALE_GUEST_SEAT" {
                    self.showToast(NSLocalizedString(
                        "scoring_room_permission_stale",
                        value: "协作设备已更换，请刷新房间设备后再调整权限",
                        comment: ""
                    ))
                    // 只刷新名单，不自动重试授权。
                    await self.reconnectIfNeeded(force: true)
                } else {
                    self.errorMessage = CoScoringErrorMapper.genericMessage(error)
                    self.showToast(NSLocalizedString(
                        "scoring_room_permission_failed",
                        value: "权限修改失败，请稍后重试",
                        comment: ""
                    ))
                }
                completion?(false)
            }
        }
    }

    /// 兼容旧调用点：按当前设备列表推断当前写入者并走同一权限动作。
    func setGuestWriteAllowed(_ allowed: Bool, seatId: String?) async {
        guard let seatId, !seatId.isEmpty else { return }
        let currentWriter = allowed
            ? devices.first { $0.isGuest && $0.writeAllowed && $0.seatId != seatId }?.seatId
            : seatId
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            setDeviceWriteAllowed(
                targetSeatId: seatId,
                writeAllowed: allowed,
                currentWriterSeatId: currentWriter
            ) { _ in
                continuation.resume()
            }
        }
    }

    private func applyLocalPermission(writeAllowed: Bool, seatId: String?, targetSeatId: String) {
        let lostWrite = isGuest && room?.guestWriteAllowed == true && !writeAllowed
        room?.guestWriteAllowed = writeAllowed
        room?.guestSeatId = seatId
        devices = devices.map { device in
            var updated = device
            if device.role == .guest {
                if device.seatId == targetSeatId {
                    updated.writeAllowed = writeAllowed
                } else if writeAllowed {
                    updated.writeAllowed = false
                }
            }
            return updated
        }
        if lostWrite {
            onPermissionChanged?(false)
        } else if isGuest {
            onPermissionChanged?(canWrite)
        }
        saveRecovery()
    }

    // MARK: - 退出 / 结束

    /// 协作端主动退出：服务端按座位代次释放名额；离线保留恢复记录。
    @discardableResult
    func leaveRoom() async -> Bool {
        guard let room else { return true }
        if room.role == .host {
            return await endRoom()
        }
        permissionGeneration += 1
        guard let seatId = room.guestSeatId, !seatId.isEmpty else {
            errorMessage = NSLocalizedString(
                "co_score_leave_pending_seat",
                value: "正在等待服务端确认座位，请稍后重试",
                comment: ""
            )
            return false
        }
        guard !isEnding else { return false }
        isEnding = true
        defer { isEnding = false }
        if let drainPending, !(await drainPending(5)) {
            errorMessage = NSLocalizedString("co_score_end_pending_network", comment: "")
            return false
        }
        guard self.room?.matchId == room.matchId, self.room?.guestSeatId == seatId else { return false }
        do {
            let response = try await CoScoringAPI.shared.leave(matchId: room.matchId, guestSeatId: seatId)
            guard response.matchId == room.matchId, response.left else {
                errorMessage = NSLocalizedString("co_score_leave_failed", value: "退出未被服务端确认，请稍后重试", comment: "")
                return false
            }
            // The device-roster event can remove this seat before the REST response arrives.
            guard let current = self.room else { return true }
            guard current.matchId == room.matchId,
                  current.guestSeatId == nil || current.guestSeatId == seatId else { return false }
            teardown()
            return true
        } catch {
            guard self.room?.matchId == room.matchId, self.room?.guestSeatId == seatId else { return false }
            if CoScoringErrorMapper.shouldClearRecovery(error) {
                teardown()
                return true
            }
            errorMessage = CoScoringErrorMapper.genericMessage(error)
            return false
        }
    }

    /// 房主结束房间：先结清本机未确认计分，再等服务端确认 end。
    /// 任一步失败都保留房间、恢复记录和原生板，允许原会话重试。
    @discardableResult
    func endRoom() async -> Bool {
        guard let room else { return true }
        guard room.role == .host, !isEnding else { return false }
        isEnding = true
        endFailed = false
        defer { isEnding = false }
        if let drainPending {
            let drained = await drainPending(5)
            guard drained else {
                endFailed = true
                errorMessage = NSLocalizedString(
                    "co_score_end_pending_network",
                    value: "仍有计分未同步，房间保留；联网后可重试结束。",
                    comment: ""
                )
                return false
            }
            guard self.room?.matchId == room.matchId else { return false }
        }
        do {
            let response = try await CoScoringAPI.shared.end(matchId: room.matchId)
            guard self.room?.matchId == room.matchId else { return self.room == nil }
            guard response.ended || response.alreadyEnded == true else {
                endFailed = true
                errorMessage = NSLocalizedString("co_score_end_failed", value: "结束未被服务端确认，请稍后重试", comment: "")
                return false
            }
            endFromServer(confirmedEnded: true)
            return true
        } catch {
            guard self.room?.matchId == room.matchId else { return self.room == nil }
            if CoScoringErrorMapper.shouldClearRecovery(error) {
                endFromServer(confirmedEnded: true)
                return true
            }
            endFailed = true
            errorMessage = CoScoringErrorMapper.genericMessage(error)
            return false
        }
    }

    private func saveEndedHostRecord() {
        retainHostProject(snapshot, finishRoom: true)
    }

    private func retainHostProject(_ frame: CoScoreSnapshot?, finishRoom: Bool) {
        guard let room, boundAccountId == recoveryAccountId,
              room.role == .host, let frame, frame.started, frame.matchId == room.matchId,
              let gameType = frame.gameType ?? room.gameType, let project = frame.projectState,
              let recordID = recovery?.localRecordID,
              let record = CoScoringRoomRecord.make(id: recordID, gameType: gameType, project: project, end: Date(),
                                                   recordID: recovery?.localBoardRecordID) else { return }
        if ScoreboardRecordManager.shared.getRecordById(record.id)?.status == .finished { return }
        let display = frame.participants?.first?["metadata"]?["displayState"]
        let finished = finishRoom || display?["result"]?["ended"]?.boolValue == true
        do {
            try ScoreboardLifecyclePersistence.save(record, finished: finished, fromCoScoringRoom: true)
        } catch {
            let message = NSLocalizedString("scoreboard_save_failed", comment: "")
            Task { @MainActor [weak self] in self?.showToast(message) }
        }
    }

    /// Keep the connection in place as the host returns to room details.
    func returnToRoomDetails() async -> Bool {
        guard let room else { return true }
        guard !isEnding, !isBusy else { return false }
        isEnding = true
        defer { isEnding = false }
        if let drainPending, !(await drainPending(5)) {
            showToast(NSLocalizedString("co_score_end_pending_network", comment: ""))
            return false
        }
        guard self.room?.matchId == room.matchId else { return self.room == nil }
        retainHostProject(snapshot, finishRoom: false)
        return true
    }

    private func setRoom(_ value: RoomState?, hostRecordID: UUID? = nil, hostBoardRecordID: String? = nil) {
        if value == nil || room?.matchId != value?.matchId {
            carriedPendingReview = nil
        }
        boundAccountId = value == nil ? nil : recoveryAccountId
        // A changed room, role, seat or protocol is a fresh write authorization.
        invalidateProjectBridge()
        lastProjectFrame = nil
        if room?.matchId != value?.matchId { roomClock = nil }
        room = value
        if value != nil { endFailed = false }
        if value == nil {
            snapshot = nil
            devices = []
            roomVersion = nil
            permissionVersion = nil
            deviceListVersion = nil
            roomRevision = 0
            joined = false
        }
        saveRecovery(hostRecordID: hostRecordID, hostBoardRecordID: hostBoardRecordID)
    }

    private func teardown() {
        carriedPendingReview = nil
        permissionGeneration += 1
        inviteRefreshTask?.cancel()
        inviteRefreshTask = nil
        if let matchId = room?.matchId ?? recovery?.matchId {
            if let journal = room.flatMap({ pendingIdentity(for: $0) }) {
                pendingJournal.clear(for: journal, matchId: matchId)
            } else if let owner = recoveryAccountId ?? recovery?.accountId {
                pendingJournal.reset(accountId: owner)
            }
            clearRecovery(matchId: matchId)
        }
        detach()
        MatchWebSocketManager.shared.disableAutoReconnect()
        MatchWebSocketManager.shared.disconnect(sendLeave: false)
        setRoom(nil)
        recovery = nil
        joinBanner = nil
        endFailed = false
        clearBanner()
    }

    func clearLocalData(defaults: UserDefaults = .standard) {
        if room != nil { teardown() }
        if let account = recoveryAccountId ?? recovery?.accountId { pendingJournal.reset(accountId: account) }
        for key in defaults.dictionaryRepresentation().keys
        where key.hasPrefix("coScoring.recovery.") || key.hasPrefix("coScoring.lastStartedProject.") {
            defaults.removeObject(forKey: key)
        }
        recovery = nil
    }

    /// 服务端通知房间结束/连接被替换：不发送 LEAVE，仅清理。
    func endFromServer(confirmedEnded: Bool = false) {
        let endedRoomID = confirmedEnded ? room?.matchId : nil
        if confirmedEnded { saveEndedHostRecord() }
        teardown()
        if let endedRoomID { lastServerEndedRoomID = endedRoomID }
        showToast(NSLocalizedString("co_score_session_ended", value: "房间已结束", comment: ""))
    }

    // MARK: - 计分提交

    /// The bridge's durable scope. A guest never inherits a host's or an old
    /// seat's pending writes, and an unconfirmed guest seat has no scope yet.
    func pendingIdentity(for roomState: RoomState, accountId: String? = nil) -> CoScorePendingIdentity? {
        let owner = accountId ?? recoveryAccountId
        guard let owner, !owner.isEmpty else { return nil }
        if let boundAccountId, boundAccountId != owner { return nil }
        let identity = CoScorePendingIdentity(accountId: owner, matchId: roomState.matchId,
            role: roomState.role, guestSeatId: roomState.guestSeatId, protocolVersion: roomState.protocolVersion)
        return identity.isValid ? identity : nil
    }

    func currentPendingIdentity() -> CoScorePendingIdentity? {
        room.flatMap { pendingIdentity(for: $0) }
    }

    /// Registers the sole live receiver for project frames. The previous bridge
    /// is invalidated: its queued tasks and late callbacks cannot write anymore.
    func registerProjectBridge(_ bridge: UUID, identity: CoScorePendingIdentity?,
                               projectStartRevision: Int, callbacks: ProjectBridgeCallbacks) {
        if projectBridge?.id == bridge { return }
        invalidateProjectBridge()
        projectBridge = .init(id: bridge, identity: identity, projectStartRevision: projectStartRevision,
                              matchId: room?.matchId, callbacks: callbacks)
    }

    func unregisterProjectBridge(_ bridge: UUID) {
        guard projectBridge?.id == bridge else { return }
        projectBridge = nil
    }

    func isActiveProjectBridge(_ bridge: UUID) -> Bool {
        projectBridge?.id == bridge
    }

    func currentCarriedPendingReview(for matchId: String) -> String? {
        guard let carriedPendingReview,
              carriedPendingReview.matchId == matchId,
              carriedPendingReview.accountId == (boundAccountId ?? recoveryAccountId) else {
            return nil
        }
        return carriedPendingReview.preview
    }

    func clearCarriedPendingReview(for matchId: String? = nil) {
        if let matchId, carriedPendingReview?.matchId != matchId { return }
        carriedPendingReview = nil
    }

    private func invalidateProjectBridge() {
        let previous = projectBridge
        projectBridge = nil
        previous?.callbacks.detach()
    }

    /// True only while the live, same-account room still allows this identity
    /// to write this exact game generation. Revoked seats and ended rooms fail.
    func pendingWritesAllowed(_ identity: CoScorePendingIdentity, projectStartRevision: Int) -> Bool {
        guard let room, canWrite, let current = pendingIdentity(for: room), current == identity,
              let snapshot, snapshot.matchId == room.matchId, snapshot.started,
              snapshot.projectState != nil else { return false }
        let generation = snapshot.projectStartRevision ?? recovery?.projectStartRevision ?? 0
        return generation == projectStartRevision
    }

    /// Loads only the matching record for an authorized room. A different role,
    /// seat, protocol, room or project generation can never project its values.
    func loadPending(_ identity: CoScorePendingIdentity, projectStartRevision: Int) -> CoScorePendingRoomRecord? {
        guard pendingWritesAllowed(identity, projectStartRevision: projectStartRevision),
              let record = pendingJournal.load(for: identity),
              record.projectStartRevision == projectStartRevision else { return nil }
        return record
    }

    /// Writes before sending. The session checks the identity again so a task
    /// resuming after a switch/revoke cannot commit stale points.
    @discardableResult
    func savePending(_ record: CoScorePendingRoomRecord) -> Bool {
        guard pendingWritesAllowed(record.identity, projectStartRevision: record.projectStartRevision) else { return false }
        return pendingJournal.save(record)
    }

    func savePendingQueue(_ identity: CoScorePendingIdentity?, generation: Int,
                          head: CoScorePendingCommit, tail: CoScorePendingCommit?, review: String?, bridge: UUID) -> Bool {
        guard let binding = projectBridge, binding.id == bridge, binding.identity == identity,
              binding.projectStartRevision == generation else { return false }
        guard let identity else { return true }
        var commands = [head]
        if var tail {
            let (next, overflow) = head.expectedRevision.addingReportingOverflow(1)
            guard !overflow else { return false }
            tail.expectedRevision = next
            commands.append(tail)
        }
        return savePending(.init(identity: identity, projectStartRevision: generation, commands: commands, review: review))
    }

    /// Only a still-live bridge bound to this identity and game can send a
    /// persisted command. The original opId, expectedRevision and payload stay
    /// byte-for-byte unchanged across retries and process restarts.
    @discardableResult
    func sendPending(_ command: CoScorePendingCommit, identity: CoScorePendingIdentity,
                     projectStartRevision: Int, bridge: UUID) -> Bool {
        guard projectBridge?.id == bridge, projectBridge?.identity == identity,
              projectBridge?.projectStartRevision == projectStartRevision,
              pendingWritesAllowed(identity, projectStartRevision: projectStartRevision) else { return false }
        if let snapshot, snapshot.revision < command.expectedRevision { return false }
        sendProjectCommit(opId: command.opId, expectedRevision: command.expectedRevision,
                          projectState: command.project, participants: command.participants, bridge: bridge)
        return true
    }

    /// Clears pending data for an explicitly ended/left room or a switched
    /// account. It must never be called for a merely outdated frame.
    func clearPendingForRoom(identity: CoScorePendingIdentity?, matchId: String) {
        if let identity { pendingJournal.clear(for: identity, matchId: matchId) }
    }

    func sendProjectCommit(
        opId: String,
        expectedRevision: Int,
        projectState: CoScoreProjectState,
        participants: [CoScoreJSON],
        bridge: UUID
    ) {
        guard let room, canWrite, let binding = projectBridge, binding.id == bridge,
              binding.matchId == room.matchId,
              binding.identity == currentPendingIdentity(),
              binding.projectStartRevision == (snapshot?.projectStartRevision ?? recovery?.projectStartRevision ?? 0),
              expectedRevision >= binding.projectStartRevision else { return }
        #if DEBUG
        debugSentCommits.append(DebugCommitFrame(opId: opId, expectedRevision: expectedRevision,
            projectState: projectState, participants: participants))
        #endif
        MatchWebSocketManager.shared.sendCoScoring(type: WsMessageType.coScoreProjectCommit.rawValue, payload: [
            "matchId": room.matchId,
            "opId": opId,
            "expectedRevision": expectedRevision,
            "projectState": [
                "codec": projectState.codec,
                "payload": projectState.payload.anyValue
            ],
            "participants": participants.map { $0.anyValue }
        ])
    }

    /// 断线/重连后主动补票：先取 rt-token 再 JOIN，服务端会补发权威快照。
    func reconnectIfNeeded(force: Bool = false) async {
        guard let room, let owner = boundAccountId, recoveryAccountId == owner else { return }
        let ws = MatchWebSocketManager.shared
        if !force, ws.isConnected && ws.currentMatchId == room.matchId { return }
        do {
            let token = try await requestTicket(room.matchId, room.role == .guest ? room.guestSeatId : nil)
            guard recoveryAccountId == owner, self.room?.matchId == room.matchId,
                  token.matchId == room.matchId else { return }
            if attached {
                ws.enableAutoReconnect()
                ws.connect(matchId: room.matchId, token: token.rtToken, wsUrl: token.resolvedWsUrl, displayMode: false)
            } else {
                connect(matchId: room.matchId, token: token.rtToken, wsUrl: token.resolvedWsUrl)
            }
            self.room?.started = token.started ?? self.room?.started ?? false
            if let gameType = token.gameType { self.room?.gameType = gameType }
            if let seat = token.guestSeatId { self.room?.guestSeatId = seat }
            saveRecovery()
        } catch {
            guard recoveryAccountId == owner, self.room?.matchId == room.matchId else { return }
            if CoScoringErrorMapper.shouldClearRecovery(error) {
                teardown()
            } else {
                errorMessage = CoScoringErrorMapper.genericMessage(error)
            }
        }
    }

    // MARK: - 恢复记录

    var recoveryAccountId: String? { currentAccount() }

    func refreshRecovery() {
        guard let accountId = recoveryAccountId else {
            recovery = nil
            return
        }
        #if DEBUG
        if room == nil, ProcessInfo.processInfo.arguments.contains("-UITestClearCoScoringRecovery") {
            defaults.removeObject(forKey: Self.recoveryKey(accountId: accountId))
            pendingJournal.reset(accountId: accountId)
        }
        if room == nil, ProcessInfo.processInfo.arguments.contains("-UITestClearCoScoringLastProject"),
           clearedUITestLastProjectAccounts.insert(accountId).inserted {
            defaults.removeObject(forKey: Self.lastProjectKey(accountId: accountId))
            defaults.removeObject(forKey: Self.recentProjectsKey(accountId: accountId))
        }
        #endif
        recovery = storedRecovery(accountId: accountId)
    }

    private func storedRecovery(accountId: String) -> Recovery? {
        guard let data = defaults.data(forKey: Self.recoveryKey(accountId: accountId)),
              let decoded = try? JSONDecoder().decode(Recovery.self, from: data),
              decoded.accountId == nil || decoded.accountId == accountId else {
            return nil
        }
        // A pending edit may have reached the server just before the app stopped.
        // Until the next snapshot, neither the cached score nor the local preview is reliable.
        if let role = CoScoreRole(rawValue: decoded.role) {
            let identity = CoScorePendingIdentity(accountId: accountId, matchId: decoded.matchId, role: role,
                guestSeatId: decoded.guestSeatId, protocolVersion: decoded.protocolVersion)
            if let pending = pendingJournal.load(for: identity),
               pending.projectStartRevision == (decoded.projectStartRevision ?? 0) {
                var masked = decoded
                masked.confirmedScoreText = nil
                masked.confirmedRed = nil
                masked.confirmedBlue = nil
                masked.confirmedAt = nil
                return masked
            }
        }
        return decoded
    }

    /// 从恢复记录重连房间（首页/房间页进入时调用）。
    func resumeFromRecovery() async -> Bool {
        guard !isBusy else { return false }
        refreshRecovery()
        guard let owner = recoveryAccountId, let saved = recovery, room == nil else { return room != nil }
        errorMessage = nil
        isBusy = true
        defer { isBusy = false }
        return await connectSavedRoom(saved, owner: owner)
    }

    private func connectSavedRoom(_ saved: Recovery, owner: String) async -> Bool {
        // A ticket can return after switching accounts, forgetting a room, or starting another one.
        // Old recovery records do not contain accountId, so bind to the owner of the defaults key.
        func stillPending() -> Bool {
            guard recoveryAccountId == owner, room == nil, recovery == saved, !Task.isCancelled else { return false }
            // Local reset or a different scene may have replaced the persisted room during the request.
            recovery = storedRecovery(accountId: owner)
            return recovery == saved
        }
        do {
            let token = try await requestTicket(saved.matchId, saved.role == CoScoreRole.guest.rawValue ? saved.guestSeatId : nil)
            guard stillPending(), token.matchId == saved.matchId else { return false }
            if let savedSeat = saved.guestSeatId, let serverSeat = token.guestSeatId,
               saved.role == CoScoreRole.guest.rawValue, savedSeat != serverSeat {
                // 旧座位已被替换：不得复用旧占位。
                clearRecovery(matchId: saved.matchId)
                recovery = nil
                return false
            }
            var shortCode = saved.shortCode
            var shortCodeExpiry = saved.shortCodeExpiry ?? 0
            if saved.role == CoScoreRole.host.rawValue, shortCode.isEmpty {
                let code = try await createShortCode(matchId: saved.matchId, account: owner)
                guard stillPending() else { return false }
                shortCode = code.code
                shortCodeExpiry = code.expiresAt
            }
            connect(matchId: saved.matchId, token: token.rtToken, wsUrl: token.resolvedWsUrl)
            setRoom(RoomState(
                matchId: saved.matchId,
                shortCode: shortCode,
                shortCodeExpiry: shortCodeExpiry,
                role: CoScoreRole(rawValue: saved.role) ?? .guest,
                gameType: token.gameType ?? saved.gameType,
                started: token.started ?? saved.started,
                guestWriteAllowed: token.guestWriteAllowed ?? false,
                guestSeatId: token.guestSeatId ?? saved.guestSeatId,
                protocolVersion: saved.protocolVersion,
                redName: saved.redName,
                blueName: saved.blueName
            ))
            return true
        } catch {
            guard stillPending() else { return false }
            if CoScoringErrorMapper.shouldClearRecovery(error) { clearRecovery(matchId: saved.matchId) }
            errorMessage = CoScoringErrorMapper.genericMessage(error)
            return false
        }
    }

    /// 忘记恢复记录（不影响服务端房间）。
    func forgetRecovery() {
        if let matchId = room?.matchId ?? recovery?.matchId {
            clearRecovery(matchId: matchId)
        }
        recovery = nil
    }

    private static func recoveryKey(accountId: String) -> String { "coScoring.recovery." + accountId }
    private static func lastProjectKey(accountId: String) -> String { "coScoring.lastStartedProject." + accountId }

    private static func recentProjectsKey(accountId: String) -> String { "coScoring.recentStartedProjects." + accountId }

    /// 用目录项目去重。单双打共用开局设置，只显示当前目录能开的项目。
    func recentStartedProjectGameTypes(available: [GameType]) -> [GameType] {
        guard let accountId = recoveryAccountId else { return [] }
        let supported = Set(available)
        var recent: [GameType] = []
        for wire in recentStartedProjectWires(accountId: accountId) {
            if let game = Self.roomPickerGameType(wire), supported.contains(game), !recent.contains(game) {
                recent.append(game)
            }
        }
        return Array(recent.prefix(2))
    }

    private func recentStartedProjectWires(accountId: String) -> [String] {
        if let recent = defaults.stringArray(forKey: Self.recentProjectsKey(accountId: accountId)) {
            return recent
        }
        return defaults.string(forKey: Self.lastProjectKey(accountId: accountId)).map { [$0] } ?? []
    }

    private static func roomPickerGameType(_ wire: String) -> GameType? {
        guard wire != "simple_score", CoScoringProjectSupport.supportsCollaborativeWrite(wire) else { return nil }
        if let core = CoScoreS1ProjectCatalog.gameType(forWire: wire),
           let game = CoScoreS1AppGameTypeBridge.appGameType(for: core) {
            return game
        }
        return CoScoreS1AppGameTypeBridge.appGameType(forWire: wire)
    }

    private func saveLastStartedProject(_ gameType: String) {
        guard let project = Self.roomPickerGameType(gameType), let accountId = recoveryAccountId else { return }
        let others = recentStartedProjectWires(accountId: accountId).filter {
            Self.roomPickerGameType($0).map { $0 != project } ?? false
        }
        defaults.set(Array(([gameType] + others).prefix(8)), forKey: Self.recentProjectsKey(accountId: accountId))
    }

    private func saveRecovery(hostRecordID: UUID? = nil, hostBoardRecordID: String? = nil) {
        guard let room, let accountId = recoveryAccountId, boundAccountId == accountId else { return }
        let frame = snapshot.flatMap { $0.matchId == room.matchId ? $0 : nil }
        let generation = frame?.projectStartRevision
        let previous = recovery.flatMap { (saved: Recovery) -> Recovery? in
            guard saved.matchId == room.matchId,
                  !saved.started || generation == nil || (saved.projectStartRevision ?? 0) == generation else { return nil }
            return saved
        }
        let previousScore = previous.flatMap { saved -> Recovery? in
            guard room.started, saved.started, saved.role == room.role.rawValue,
                  saved.gameType == room.gameType, saved.protocolVersion == room.protocolVersion,
                  room.role != .guest || saved.guestSeatId == room.guestSeatId else { return nil }
            return saved
        }
        let confirmed = recoveryScores(room: room, frame: frame, previous: previousScore)
        let value = Recovery(
            matchId: room.matchId,
            shortCode: room.shortCode,
            role: room.role.rawValue,
            gameType: room.gameType,
            started: room.started,
            guestSeatId: room.guestSeatId,
            redName: room.redName,
            blueName: room.blueName,
            protocolVersion: room.protocolVersion,
            shortCodeExpiry: room.shortCodeExpiry,
            localRecordID: room.role == .host ? (hostRecordID ?? previous?.localRecordID ?? UUID()) : nil,
            localBoardRecordID: room.role == .host ? (hostBoardRecordID ?? previous?.localBoardRecordID) : nil,
            confirmedRed: confirmed.red,
            confirmedBlue: confirmed.blue,
            accountId: accountId,
            projectStartRevision: generation ?? previous?.projectStartRevision,
            confirmedScoreText: confirmed.text,
            confirmedAt: confirmed.time
        )
        persistRecovery(value, accountId: accountId)
    }

    private func recoveryScores(room: RoomState, frame: CoScoreSnapshot?, previous: Recovery?)
        -> (text: String?, red: Int?, blue: Int?, time: Date?) {
        // A ticket or roster may arrive before the first snapshot after reconnecting.
        guard let frame else {
            return (previous?.scoreText, previous?.confirmedRed, previous?.confirmedBlue, previous?.confirmedAt)
        }
        guard room.started, frame.started, frame.gameType == nil || frame.gameType == room.gameType else {
            return (nil, nil, nil, nil)
        }
        let preview = CoScoringRoomScorePreview(snapshot: frame, matchID: room.matchId,
            gameType: room.gameType, allowLegacyScores: room.protocolVersion == 1)
        var red: Int?
        var blue: Int?
        if let project = frame.projectState, let gameType = room.gameType,
           let checkpoint = CoScoreBasketballCodec.decode(project, gameType: gameType) {
            red = checkpoint.state.leftScore
            blue = checkpoint.state.rightScore
        } else if room.protocolVersion == 1 && frame.projectState == nil {
            red = frame.red
            blue = frame.blue
        }
        var text = preview.summary
        if text == nil, let red, let blue { text = "\(red) : \(blue)" }
        let time = text.map { $0 == previous?.scoreText ? previous?.confirmedAt ?? Date() : Date() }
        return (text, red, blue, time)
    }

    private func persistRecovery(_ value: Recovery, accountId: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: Self.recoveryKey(accountId: accountId))
            recovery = value
        }
    }

    private func clearRecovery(matchId: String) {
        guard let accountId = recoveryAccountId else { return }
        let key = Self.recoveryKey(accountId: accountId)
        if let data = defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode(Recovery.self, from: data),
           saved.matchId == matchId, saved.accountId == nil || saved.accountId == accountId {
            defaults.removeObject(forKey: key)
        }
        if recovery?.matchId == matchId { recovery = nil }
    }

    // MARK: - 账号隔离

    func accountDidChange() {
        if room != nil, boundAccountId != recoveryAccountId {
            abandonForAccountChange()
        }
        // A read-only bridge holds no journal of its own; revoke frame routing
        // immediately if the account changed without an active room.
        if let frame = lastProjectFrame, let account = recoveryAccountId, frame.identity.accountId != account {
            lastProjectFrame = nil
            invalidateProjectBridge()
        }
        if room == nil { refreshRecovery() }
    }

    private func abandonForAccountChange() {
        carriedPendingReview = nil
        permissionGeneration += 1
        inviteRefreshTask?.cancel()
        inviteRefreshTask = nil
        let priorOwner = boundAccountId ?? recovery?.accountId
        invalidateProjectBridge()
        lastProjectFrame = nil
        detach()
        MatchWebSocketManager.shared.disableAutoReconnect()
        MatchWebSocketManager.shared.disconnect(sendLeave: false)
        setRoom(nil)
        // The previous account forfeits its unsent local edits after switching.
        if let priorOwner { pendingJournal.reset(accountId: priorOwner) }
        dismissJoinBanner()
        errorMessage = nil
        toastTask?.cancel()
        toast = nil
        recovery = nil
        endFailed = false
    }

    // MARK: - 连接与事件

    private func connect(matchId: String, token: String, wsUrl: String) {
        let ws = MatchWebSocketManager.shared
        ws.enableAutoReconnect()
        ws.connect(matchId: matchId, token: token, wsUrl: wsUrl, displayMode: false)
        attach()
        connectionState = ws.connectionState
        connectionCancellable = ws.$connectionState
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                guard let self else { return }
                self.connectionState = state
                if state != .connected { self.joined = false }
            }
    }

    private func attach() {
        guard !attached else { return }
        attached = true
        let ws = MatchWebSocketManager.shared
        wsHandlerIDs.append((.joinSuccess, ws.on(.joinSuccess) { [weak self] _ in
            guard let self else { return }
            self.joined = true
            self.errorMessage = nil
        }))
        wsHandlerIDs.append((.coScoreState, ws.on(.coScoreState) { [weak self] envelope in
            self?.handleState(envelope)
        }))
        wsHandlerIDs.append((.coScoreRoom, ws.on(.coScoreRoom) { [weak self] envelope in
            guard let self, let info = CoScoreSnapshot.parseRoom(envelope.payload) else { return }
            if info.matchId == self.room?.matchId, info.revision >= self.roomRevision,
               let sample = ScoreboardServerClock(envelope.timestamp) { self.roomClock = sample }
            self.handleRoom(info)
        }))
        wsHandlerIDs.append((.coScoreDeviceJoined, ws.on(.coScoreDeviceJoined) { [weak self] envelope in
            guard let self, let notice = CoScoreGuestJoined.parse(envelope.payload) else { return }
            self.handleGuestJoined(notice)
        }))
        wsHandlerIDs.append((.coScoreRejected, ws.on(.coScoreRejected) { [weak self] envelope in
            guard let self else { return }
            let code = envelope.payload?["code"] as? String
            if code == "SESSION_ENDED" {
                self.endFromServer(confirmedEnded: true)
                return
            }
            if code == "PROJECT_CHANGED" {
                Task { await self.reconnectIfNeeded(force: true) }
                return
            }
            if code == "STALE_GUEST_SEAT" {
                self.showToast(NSLocalizedString(
                    "scoring_room_permission_stale",
                    value: "协作设备已更换，请刷新房间设备后再调整权限",
                    comment: ""
                ))
            }
            self.onWriteRejected?(code)
        }))
        wsHandlerIDs.append((.coScoreProjectConflict, ws.on(.coScoreProjectConflict) { [weak self] envelope in
            guard let self,
                  let raw = envelope.payload?["snapshot"] as? [String: Any],
                  let incoming = CoScoreSnapshot.parse(raw),
                  incoming.matchId == self.room?.matchId else { return }
            self.sampleClock(envelope, for: incoming)
            if self.apply(snapshot: incoming) { self.onSnapshotConflict?(incoming) }
        }))
        wsHandlerIDs.append((.sessionEnded, ws.on(.sessionEnded) { [weak self] _ in
            self?.endFromServer(confirmedEnded: true)
        }))
        wsHandlerIDs.append((.connectionReplaced, ws.on(.connectionReplaced) { [weak self] _ in
            self?.endFromServer()
        }))
        wsHandlerIDs.append((.error, ws.on(.error) { [weak self] envelope in
            self?.errorMessage = CoScoringErrorMapper.realtimeMessage(envelope)
        }))
    }

    private func detach() {
        invalidateProjectBridge()
        guard attached else { return }
        attached = false
        wsHandlerIDs.forEach { type, id in MatchWebSocketManager.shared.off(type, id: id) }
        wsHandlerIDs.removeAll()
        connectionCancellable?.cancel()
        connectionCancellable = nil
    }

    private func handleState(_ envelope: WsEnvelope) {
        guard let incoming = CoScoreSnapshot.parse(envelope.payload),
              incoming.matchId == room?.matchId else { return }
        sampleClock(envelope, for: incoming)
        guard apply(snapshot: incoming) else { return }
        // The active bridge settles confirmations first, then sees the same
        // authoritative snapshot through this single guarded callback.
        rememberProjectFrame()
        guard let frame = lastProjectFrame else { return }
        // 延迟到达的旧版本确认帧不会回退 session.snapshot，但必须把原始 ackOpId 与 revision
        // 透传给桥接器以结清队头，避免高版本比分被本机队列重复叠加。
        if incoming.revision < frame.snapshot.revision, incoming.ackOpId != nil {
            var delayedAck = incoming
            delayedAck.projectStartRevision = incoming.projectStartRevision ?? frame.projectStartRevision
            onSnapshotUpdated?(delayedAck)
        } else {
            onSnapshotUpdated?(frame.snapshot)
        }
    }

    #if DEBUG
    struct DebugCommitFrame {
        let opId: String
        let expectedRevision: Int
        let projectState: CoScoreProjectState
        let participants: [CoScoreJSON]
    }
    private(set) var debugSentCommits: [DebugCommitFrame] = []

    /// Deterministic unit-test transport: drives the same state/conflict/reject
    /// handlers as the websocket without touching the network singleton.
    func debugReceive(_ envelope: WsEnvelope) {
        switch WsMessageType(rawValue: envelope.type) {
        case .coScoreState: handleState(envelope)
        case .coScoreRoom:
            if let info = CoScoreSnapshot.parseRoom(envelope.payload) { handleRoom(info) }
        case .coScoreProjectConflict:
            if let raw = envelope.payload?["snapshot"] as? [String: Any],
               let incoming = CoScoreSnapshot.parse(raw), incoming.matchId == room?.matchId {
                sampleClock(envelope, for: incoming)
                if apply(snapshot: incoming) { onSnapshotConflict?(incoming) }
            }
        case .coScoreRejected:
            let code = envelope.payload?["code"] as? String
            if code == "SESSION_ENDED" { endFromServer(confirmedEnded: true); return }
            onWriteRejected?(code)
        default: break
        }
    }

    func debugBindRoom(_ roomState: RoomState, snapshot incoming: CoScoreSnapshot, subscribed: Bool = true) {
        if room?.matchId != roomState.matchId {
            carriedPendingReview = nil
        }
        room = roomState
        boundAccountId = recoveryAccountId
        snapshot = incoming
        room?.started = incoming.started
        room?.gameType = incoming.gameType ?? room?.gameType
        roomRevision = incoming.revision
        joined = subscribed
        connectionState = subscribed ? .connected : .disconnected
        permissionVersion = incoming.roomVersion
        saveRecovery()
        rememberProjectFrame()
    }

    func debugSetSnapshot(_ incoming: CoScoreSnapshot) {
        room?.started = incoming.started
        if let gameType = incoming.gameType, !gameType.isEmpty { room?.gameType = gameType }
        snapshot = incoming
        rememberProjectFrame()
    }
    #endif

    private func handleRoom(_ info: CoScoreRoomInfo) {
        guard room?.matchId == nil || room?.matchId == info.matchId else { return }
        guard info.revision >= roomRevision else { return }
        roomRevision = info.revision
        room?.started = info.started
        if let gameType = info.gameType { room?.gameType = gameType }
        if CoScoreRoomVersion.acceptsDeviceList(info.roomVersion, current: deviceListVersion) {
            if let version = info.roomVersion { deviceListVersion = version; roomVersion = version }
            if !info.devices.isEmpty || info.roomVersion != nil {
                devices = info.devices
                if let seat = joinBanner?.seatId, !seat.isEmpty,
                   !devices.contains(where: { $0.seatId == seat && $0.connected }) {
                    dismissJoinBanner()
                }
            }
        }
        applyPermissionFrame(
            allowed: info.guestWriteAllowed,
            seatId: info.guestSeatId,
            version: info.roomVersion,
            fromRoom: true
        )
        if !canWrite { lastProjectFrame = nil }
        saveRecovery()
    }

    /// A project replacement must not rebase a prior game's queued operations.
    @discardableResult
    private func apply(snapshot incoming: CoScoreSnapshot) -> Bool {
        applyPermissionFrame(allowed: incoming.guestWriteAllowed, seatId: incoming.guestSeatId,
                             version: incoming.roomVersion, fromRoom: false)
        let current = snapshot
        let oldProject = current?.projectStartRevision ?? recovery?.projectStartRevision ?? 0
        let newProject = incoming.projectStartRevision ?? oldProject
        if newProject < oldProject { return false }
        if let current, incoming.revision < current.revision {
            guard newProject == oldProject, incoming.ackOpId != nil else { return false }
            reconcilePendingWithAcknowledgement(incoming)
            return true
        }
        let changedProject = newProject > oldProject
        if changedProject {
            let carried = projectBridge?.callbacks.pendingPreview?()
            if let identity = currentPendingIdentity() {
                pendingJournal.clear(for: identity, matchId: incoming.matchId)
            }
            if current?.started == true { retainHostProject(current, finishRoom: false) }
            invalidateProjectBridge()
            lastProjectFrame = nil
            if let carried, !carried.isEmpty {
                carriedPendingReview = PendingReviewHandoff(
                    accountId: boundAccountId ?? recoveryAccountId,
                    matchId: incoming.matchId,
                    preview: carried
                )
            } else {
                carriedPendingReview = nil
            }
        }
        var confirmed = incoming
        confirmed.projectStartRevision = incoming.projectStartRevision ?? current?.projectStartRevision
        snapshot = confirmed
        if let gameType = incoming.gameType, !gameType.isEmpty { room?.gameType = gameType }
        room?.started = incoming.started
        if let gameType = confirmed.gameType ?? room?.gameType,
           ["guandan", "shengji", "uno"].contains(gameType),
           confirmed.participants?.first?["metadata"]?["displayState"]?["result"]?["ended"]?.boolValue == true {
            retainHostProject(confirmed, finishRoom: false)
        }
        // An acknowledgement for another seat/account must not clear our pending
        // command. The permission frame above has already updated the live room.
        if incoming.ackOpId != nil { reconcilePendingWithAcknowledgement(incoming) }
        saveRecovery()
        return !changedProject
    }

    /// Only an acknowledgement naming our durable head settles it. A newer
    /// snapshot proves the server moved on, not that our own edit was applied.
    func reconcilePendingWithAcknowledgement(_ incoming: CoScoreSnapshot, operationID: String? = nil) {
        guard let room, let identity = pendingIdentity(for: room),
              incoming.matchId == room.matchId,
              let record = pendingJournal.load(for: identity), let ack = incoming.ackOpId ?? operationID,
              pendingWritesAllowed(identity, projectStartRevision: record.projectStartRevision),
              let head = record.head else { return }
        guard ack == head.opId, incoming.revision > head.expectedRevision else { return }
        if let tail = record.tail {
            // A later revision may include somebody else's points. Keep the
            // tail's exact base so such a recovery conflicts instead of replacing them.
            pendingJournal.save(.init(identity: identity, projectStartRevision: record.projectStartRevision,
                                      commands: [tail], review: record.review))
        } else {
            pendingJournal.clear(for: identity, matchId: identity.matchId)
        }
    }

    /// Captures the live room's accepted snapshot together with its full scope.
    @discardableResult
    func rememberProjectFrame() -> AcceptedProjectFrame? {
        guard let room, let snapshot, snapshot.matchId == room.matchId,
              snapshot.started, snapshot.projectState != nil,
              let identity = pendingIdentity(for: room) else {
            lastProjectFrame = nil
            return nil
        }
        let generation = snapshot.projectStartRevision ?? recovery?.projectStartRevision ?? 0
        let frame = AcceptedProjectFrame(snapshot: snapshot, identity: identity, projectStartRevision: generation)
        lastProjectFrame = frame
        return frame
    }

    /// roomVersion 单调应用：低于已应用版本的权限/座位帧直接丢弃，旧服务端缺省版本兼容。
    private func applyPermissionFrame(
        allowed: Bool?,
        seatId: String?,
        version: Int?,
        fromRoom: Bool
    ) {
        guard CoScoreRoomVersion.accepts(version, current: permissionVersion) else { return }
        if let version { permissionVersion = version }
        let wasWritable = canWrite
        let previousSeat = room?.guestSeatId
        if let seatId, let previousSeat, seatId != previousSeat, room?.role == .guest,
           let account = recoveryAccountId, let room {
            // A new guest seat cannot claim the previous seat's pending edits.
            let old = CoScorePendingIdentity(accountId: account, matchId: room.matchId,
                role: .guest, guestSeatId: previousSeat, protocolVersion: room.protocolVersion)
            pendingJournal.clear(for: old, matchId: room.matchId)
        }
        if let allowed { room?.guestWriteAllowed = allowed }
        if seatId != nil || fromRoom || version != nil {
            room?.guestSeatId = seatId
        }
        if wasWritable != canWrite {
            onPermissionChanged?(canWrite)
        }
        if !canWrite {
            // Revocation or seat replacement invalidates the accepted frame so
            // a later regrant cannot revive old writes via a stale callback.
            lastProjectFrame = nil
        }
    }

    private func handleGuestJoined(_ notice: CoScoreGuestJoined) {
        guard isHost else { return }
        if let seat = notice.seatId, !seat.isEmpty {
            room?.guestSeatId = seat
            if !devices.contains(where: { $0.role == .guest && $0.seatId == seat }) {
                devices.append(CoScoreDevice(
                    role: .guest,
                    name: notice.name,
                    connected: true,
                    writeAllowed: notice.writeAllowed,
                    seatId: seat,
                    deviceType: notice.deviceType
                ))
            }
        }
        showJoinBanner(notice)
    }

    // MARK: - 加入横幅 / Toast

    private func showJoinBanner(_ notice: CoScoreGuestJoined) {
        joinBanner = notice
        clearBanner()
        bannerTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.bannerDurationSeconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.joinBanner = nil
        }
    }

    func dismissJoinBanner() {
        joinBanner = nil
        clearBanner()
    }

    private func clearBanner() {
        bannerTask?.cancel()
        bannerTask = nil
    }

    func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }
}
