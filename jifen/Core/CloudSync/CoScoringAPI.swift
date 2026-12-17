import Foundation

// MARK: - 协作计分 REST（对齐 backend /api/matches/:id/co-scoring/*）

nonisolated struct CoScoringConfigPayload: Encodable, Sendable {
    var gameType: String
    var allowCoScoring: Bool = true
}

/// 建房时随项目检查点提交的初始参与者/显示帧（与 Android 顶层字段一致）。
nonisolated struct CoScoringCreateRequest: Encodable, Sendable {
    var type: String = "SCOREBOARD"
    var name: String
    var config: CoScoringConfigPayload
    var coScoringWaitingRoom: Bool? = nil
    var coScoringInitialParticipants: [CoScoreJSON]? = nil
    var coScoringProjectState: CoScoreProjectState? = nil
}

nonisolated struct CoScoringJoinOptionsRequest: Encodable, Sendable {
    var code: String
}

nonisolated struct CoScoringJoinOptionsResponse: Decodable, Sendable {
    var joinModes: [String]
    var gameType: String?
    var protocolVersion: Int?
    var started: Bool?
    /// 新服务端才返回；旧服务端缺省 false 时仍走单人占座兼容路径。
    var supportsScoringDeviceRoster: Bool?

    var supportsCoScoring: Bool { joinModes.contains("co_scoring") }

    var supportsRosterViewing: Bool {
        guard supportsCoScoring, supportsScoringDeviceRoster == true else { return false }
        if protocolVersion == 1 { return true }
        guard protocolVersion == 2, let gameType else { return false }
        return CoScoringProjectSupport.supportsCollaborativeWrite(gameType)
    }
}

/// 协作设备注册：同一账号可有多台设备，每台设备一个稳定 deviceId。
nonisolated struct CoScoringDeviceRegistration: Encodable, Sendable {
    var deviceId: String
    var name: String
    var deviceType: String?
}

nonisolated struct CoScoringJoinRequest: Encodable, Sendable {
    var code: String
    var joinMode: String
    var scoringDevice: CoScoringDeviceRegistration? = nil
}

nonisolated struct CoScoringJoinResponse: Decodable, Sendable {
    var matchId: String
    var wsToken: String
    var wsUrl: String?
    var guestSeatId: String?
    var role: String?
    var joinMode: String?
    var gameType: String?
    var protocolVersion: Int?
    var started: Bool?

    var resolvedWsUrl: String { WebSocketEndpointResolver.resolve(serverURL: wsUrl) }
}

nonisolated struct CoScoringStartRequest: Encodable, Sendable {
    var gameType: String
    var projectState: CoScoreProjectState
    var participants: [CoScoreJSON]
    var previousProjectRevision: Int? = nil
}

nonisolated struct CoScoringStartResponse: Decodable, Sendable {
    var matchId: String
    var started: Bool
    var gameType: String?
    var revision: Int?
    var guestWriteAllowed: Bool?
    var guestSeatId: String?
    var replayed: Bool?
    var projectStartRevision: Int?

}

nonisolated struct CoScoringPermissionRequest: Encodable, Sendable {
    var writeAllowed: Bool
    /// 请求发起时看到的当前可写协作座位；无协作写入设备时为 nil。
    var guestSeatId: String?
    /// 目标设备座位；新服务端用它把授权落到被选中的那台设备。
    var targetGuestSeatId: String? = nil
}

nonisolated struct CoScoringPermissionResponse: Decodable, Sendable {
    var matchId: String
    var guestWriteAllowed: Bool
    var guestSeatId: String?
    var started: Bool?
}

nonisolated struct CoScoringLeaveRequest: Encodable, Sendable {
    var guestSeatId: String?
}

nonisolated struct CoScoringLeaveResponse: Decodable, Sendable {
    var matchId: String
    var left: Bool
}

nonisolated struct CoScoringEndResponse: Decodable, Sendable {
    var matchId: String
    var ended: Bool
    var alreadyEnded: Bool?
}

/// 协作计分 REST 边界。所有请求都带真实 X-Client-Platform: ios（APIClient 默认头）。
struct CoScoringAPI: Sendable {
    static let shared = CoScoringAPI()

    func createWaitingRoom(name: String) async throws -> CloudMatch {
        try await APIClient.shared.request(
            "/api/matches",
            method: .post,
            body: CoScoringCreateRequest(
                name: name,
                config: CoScoringConfigPayload(gameType: "simple_score"),
                coScoringWaitingRoom: true
            ),
            requiresAuth: true
        )
    }

    /// 从已有记分板邀请：建房时同时提交当前项目检查点与显示帧，保留比分/计时。
    func createBoardRoom(
        name: String,
        gameType: String,
        projectState: CoScoreProjectState,
        participants: [CoScoreJSON]
    ) async throws -> CloudMatch {
        try await APIClient.shared.request(
            "/api/matches",
            method: .post,
            body: CoScoringCreateRequest(
                name: name,
                config: CoScoringConfigPayload(gameType: gameType, allowCoScoring: true),
                coScoringWaitingRoom: nil,
                coScoringInitialParticipants: participants,
                coScoringProjectState: projectState
            ),
            requiresAuth: true
        )
    }

    func joinOptions(code: String) async throws -> CoScoringJoinOptionsResponse {
        try await APIClient.shared.request(
            "/api/matches/join-by-code/options",
            method: .post,
            body: CoScoringJoinOptionsRequest(code: code),
            requiresAuth: true
        )
    }

    func join(
        code: String,
        mode: String,
        scoringDevice: CoScoringDeviceRegistration? = nil
    ) async throws -> CoScoringJoinResponse {
        try await APIClient.shared.request(
            "/api/matches/join-by-code",
            method: .post,
            body: CoScoringJoinRequest(code: code, joinMode: mode, scoringDevice: scoringDevice),
            requiresAuth: true
        )
    }

    func rtToken(matchId: String, guestSeatId: String? = nil) async throws -> CloudRtTokenResponse {
        let query = guestSeatId.map { [URLQueryItem(name: "guestSeatId", value: $0)] } ?? []
        return try await APIClient.shared.request(
            "/api/matches/" + matchId + "/rt-token",
            query: query,
            requiresAuth: true
        )
    }

    func shortCode(matchId: String) async throws -> CloudShortCodeResponse {
        try await APIClient.shared.request(
            "/api/matches/" + matchId + "/short-code",
            method: .post,
            body: CloudCreateShortCodeRequest(),
            requiresAuth: true
        )
    }

    func start(matchId: String, request: CoScoringStartRequest) async throws -> CoScoringStartResponse {
        try await APIClient.shared.request(
            "/api/matches/" + matchId + "/co-scoring/start",
            method: .post,
            body: request,
            requiresAuth: true
        )
    }

    func setPermission(
        matchId: String,
        writeAllowed: Bool,
        guestSeatId: String?,
        targetGuestSeatId: String? = nil
    ) async throws -> CoScoringPermissionResponse {
        try await APIClient.shared.request(
            "/api/matches/" + matchId + "/co-scoring/permission",
            method: .post,
            body: CoScoringPermissionRequest(
                writeAllowed: writeAllowed,
                guestSeatId: guestSeatId,
                targetGuestSeatId: targetGuestSeatId
            ),
            requiresAuth: true
        )
    }

    func leave(matchId: String, guestSeatId: String?) async throws -> CoScoringLeaveResponse {
        try await APIClient.shared.request(
            "/api/matches/" + matchId + "/co-scoring/leave",
            method: .post,
            body: CoScoringLeaveRequest(guestSeatId: guestSeatId),
            requiresAuth: true
        )
    }

    func end(matchId: String) async throws -> CoScoringEndResponse {
        try await APIClient.shared.request(
            "/api/matches/" + matchId + "/co-scoring/end",
            method: .post,
            body: EmptyRequest(),
            requiresAuth: true
        )
    }
}

// MARK: - 文案与恢复策略

enum CoScoringErrorMapper {
    static func shouldFallbackToDisplay(_ error: Error) -> Bool {
        let code = serverCode(error)
        return code == "CO_SCORING_HOST_ACCOUNT" || code == "CO_SCORING_SLOT_FULL"
    }

    static func serverCode(_ error: Error) -> String? {
        if let apiError = error as? APIClientError, case .server(_, let code, _, _) = apiError {
            return code
        }
        return nil
    }

    static func statusCode(_ error: Error) -> Int? {
        if let apiError = error as? APIClientError, case .server(let status, _, _, _) = apiError {
            return status
        }
        return nil
    }

    static func joinMessage(_ error: Error) -> String {
        switch serverCode(error) {
        case "CO_SCORING_SLOT_FULL":
            return NSLocalizedString("co_score_join_slot_full", value: "该房间的协作计分名额已满", comment: "")
        case "CO_SCORING_NOT_AVAILABLE":
            return NSLocalizedString("co_score_join_not_available", value: "该房间未开放协同计分", comment: "")
        case "DISPLAY_SLOTS_EXHAUSTED", "CONNECTION_LIMIT_REACHED":
            return NSLocalizedString("sync_join_display_slots_full", value: "该比赛的显示端名额已满", comment: "")
        case "CODE_EXPIRED":
            return NSLocalizedString("sync_code_expired", value: "短码已过期，请让分享端重新生成短码", comment: "")
        case "CODE_EXHAUSTED":
            return NSLocalizedString("sync_code_exhausted", value: "短码已被使用，请让分享端重新生成短码", comment: "")
        case "INVALID_CODE":
            return NSLocalizedString("sync_code_invalid", value: "短码无效", comment: "")
        default:
            if let apiError = error as? APIClientError, let message = apiError.errorDescription, !message.isEmpty {
                return message
            }
            return NSLocalizedString("co_score_join_failed", value: "加入房间失败，请检查短码和网络后重试", comment: "")
        }
    }

    static func genericMessage(_ error: Error) -> String {
        if let apiError = error as? APIClientError, let message = apiError.errorDescription, !message.isEmpty {
            return message
        }
        return NSLocalizedString("co_score_request_failed", value: "操作失败，请稍后重试", comment: "")
    }

    /// 仅 403/404/410 或明确终态码清除恢复记录；断网、超时、5xx 保留可重试。
    static func shouldClearRecovery(_ error: Error) -> Bool {
        if let code = serverCode(error) {
            switch code {
            case "SESSION_ENDED", "NOT_ALLOWED", "NOT_FOUND", "STALE_GUEST_SEAT", "HOST_MUST_END":
                return true
            default:
                break
            }
        }
        switch statusCode(error) {
        case 403, 404, 410: return true
        default: return false
        }
    }
}
