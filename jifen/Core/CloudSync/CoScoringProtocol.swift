import Foundation
import CoreFoundation
import ScoreCore

/// JSONSerialization 会把 true/false 和 0/1 都桥成 NSNumber；"as? Bool" 会
/// 把数字 0/1 误判为布尔。必须用 CFGetTypeID 区分 CFBoolean 与数字。
nonisolated func coScoreJSONBool(_ value: Any?) -> Bool? {
    guard let value else { return nil }
    if let number = value as? NSNumber {
        return CFGetTypeID(number) == CFBooleanGetTypeID() ? number.boolValue : nil
    }
    if let bool = value as? Bool { return bool }
    return nil
}

// MARK: - 宽松 JSON 值（协同计分 v2 项目检查点用）

/// 项目检查点对服务端是不透明 JSON；用统一值类型在 Swift 侧安全编解码。
nonisolated enum CoScoreJSON: Codable, Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([CoScoreJSON])
    case object([String: CoScoreJSON])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([CoScoreJSON].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: CoScoreJSON].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value):
            if value.rounded() == value, abs(value) < 9_007_199_254_740_992 {
                try container.encode(Int64(value))
            } else {
                try container.encode(value)
            }
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    init(any value: Any) {
        switch value {
        case is NSNull:
            self = .null
        case let number as NSNumber:
            // JSONSerialization 的 0/1 是 CFNumber，true/false 是 CFBoolean。
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                self = .bool(number.boolValue)
            } else {
                self = .number(number.doubleValue)
            }
        case let value as String:
            self = .string(value)
        case let value as [Any]:
            self = .array(value.map(CoScoreJSON.init(any:)))
        case let value as [String: Any]:
            self = .object(value.mapValues(CoScoreJSON.init(any:)))
        default:
            self = .null
        }
    }

    var anyValue: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let value): return value
        case .number(let value):
            if let integer = Int(exactly: value) { return integer }
            return value
        case .string(let value): return value
        case .array(let value): return value.map(\.anyValue)
        case .object(let value): return value.mapValues(\.anyValue)
        }
    }

    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var intValue: Int? {
        if case .number(let value) = self { return Int(exactly: value) }
        return nil
    }

    var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    var objectValue: [String: CoScoreJSON]? {
        if case .object(let value) = self { return value }
        return nil
    }

    var arrayValue: [CoScoreJSON]? {
        if case .array(let value) = self { return value }
        return nil
    }

    subscript(key: String) -> CoScoreJSON? {
        objectValue?[key]
    }
}

// MARK: - S1 App/ScoreCore 类型边界

/// App `GameType` 与 `ScoreCore.GameType` 同名但集合不同：App 没有
/// doubles 枚举，而 S1 检查点和 ScoreCore 规则使用 ScoreCore 类型。
/// 这里做显式命名空间转换，未开放类型只用于解码/只读展示。
nonisolated enum CoScoreS1AppGameTypeBridge {
    static func coreGameType(for appGameType: GameType, isSingles: Bool) -> ScoreCore.GameType? {
        switch appGameType {
        case .simpleScore: return .simpleScore
        case .football: return .football
        case .football5v5: return .football5v5
        case .billiards: return .billiards
        case .volleyball: return .volleyball
        case .airVolleyball: return .airVolleyball
        case .beachVolleyball: return .beachVolleyball
        case .pingpong: return isSingles ? .pingpong : .pingpongDoubles
        case .badminton: return isSingles ? .badminton : .badmintonDoubles
        case .shuttlecock: return .shuttlecock
        case .squash: return .squash
        case .pickleball: return isSingles ? .pickleball : .pickleballDoubles
        case .foosball: return isSingles ? .foosball : .foosballDoubles
        case .tennis: return isSingles ? .tennis : .tennisDoubles
        default: return nil
        }
    }

    static func appGameType(for gameType: ScoreCore.GameType) -> GameType? {
        switch gameType {
        case .simpleScore: return .simpleScore
        case .football: return .football
        case .football5v5: return .football5v5
        case .billiards: return .billiards
        case .volleyball: return .volleyball
        case .airVolleyball: return .airVolleyball
        case .beachVolleyball: return .beachVolleyball
        case .pingpong, .pingpongDoubles: return .pingpong
        case .badminton, .badmintonDoubles: return .badminton
        case .shuttlecock: return .shuttlecock
        case .squash: return .squash
        case .pickleball, .pickleballDoubles: return .pickleball
        case .foosball, .foosballDoubles: return .foosball
        case .tennis, .tennisDoubles: return .tennis
        default: return nil
        }
    }

    static func appGameType(forWire raw: String?) -> GameType? {
        guard let raw else { return nil }
        if let appGameType = GameType(rawValue: raw) { return appGameType }
        guard let coreGameType = CoScoreS1ProjectCatalog.gameType(forWire: raw) else { return nil }
        return appGameType(for: coreGameType)
    }
}

// MARK: - 项目支持范围（iOS 本轮可写协作的项目）

nonisolated enum CoScoringProjectSupport {
    static var collaborativeGameTypes: Set<String> {
        Set(CoScoreS1ProjectCatalog.rallyGameTypes.map(\.rawValue))
            .union(TennisRoomProject.types.map(\.rawValue))
            .union(NativeSpecialtyRoomCatalog.gameTypes)
            .union(["basketball", "three_basketball", "simple_score", "football", "football_5v5", "billiards"])
    }

    static func supportsCollaborativeWrite(_ gameType: String?) -> Bool {
        guard let gameType, !gameType.isEmpty else { return false }
        return collaborativeGameTypes.contains(gameType)
    }

    @MainActor static func displayName(_ gameType: String?) -> String {
        switch gameType {
        case "basketball": return NSLocalizedString("game_basketball", value: "篮球", comment: "")
        case "three_basketball": return NSLocalizedString("game_three_basketball", value: "三人篮球", comment: "")
        case "simple_score": return NSLocalizedString("game_simple_score", value: "简单计分", comment: "")
        case "billiards": return NSLocalizedString("game_billiards", value: "台球", comment: "")
        case "badminton": return NSLocalizedString("game_badminton", value: "羽毛球", comment: "")
        case "badminton_doubles": return NSLocalizedString("game_badminton_doubles", value: "羽毛球双打", comment: "")
        case "pingpong": return NSLocalizedString("game_pingpong", value: "乒乓球", comment: "")
        case "pingpong_doubles": return NSLocalizedString("game_pingpong_doubles", value: "乒乓球双打", comment: "")
        case "volleyball": return NSLocalizedString("game_volleyball", value: "排球", comment: "")
        case "air_volleyball": return NSLocalizedString("game_air_volleyball", value: "气排球", comment: "")
        case "beach_volleyball": return NSLocalizedString("game_beach_volleyball", value: "沙滩排球", comment: "")
        case "shuttlecock": return NSLocalizedString("game_shuttlecock", value: "毽球", comment: "")
        case "squash": return NSLocalizedString("game_squash", value: "壁球", comment: "")
        case "football": return NSLocalizedString("game_football", value: "足球", comment: "")
        case "football_5v5": return NSLocalizedString("game_football_5v5", value: "五人制足球", comment: "")
        case let other?:
            return ScoreCore.GameType(rawValue: other).flatMap(GameType.init(scoreCoreGameType:))?.displayName ?? other
        case nil: return ""
        }
    }
}

// MARK: - 项目检查点

nonisolated struct CoScoreProjectState: Codable, Equatable, Sendable {
    var codec: String
    var payload: CoScoreJSON
}

// MARK: - 房间 / 设备 / 快照

nonisolated enum CoScoreRole: String, Sendable {
    case host
    case guest
    case display

    var localizedName: String {
        switch self {
        case .host: NSLocalizedString("co_score_role_host", value: "房主", comment: "")
        case .guest: NSLocalizedString("co_score_role_guest", value: "协作计分", comment: "")
        case .display: NSLocalizedString("co_score_role_display", value: "只读显示", comment: "")
        }
    }
}

nonisolated struct CoScoreDevice: Sendable, Equatable, Identifiable {
    var role: CoScoreRole
    var name: String
    var connected: Bool
    var writeAllowed: Bool
    var seatId: String?
    /// 服务端 roster 的 `deviceType`（`phone` / `tablet`）；旧服务端缺省。
    var deviceType: String? = nil

    var id: String {
        "\(role.rawValue)-\(seatId ?? "none")-\(name)"
    }

    var isHost: Bool { role == .host }
    var isGuest: Bool { role == .guest }
    var isDisplay: Bool { role == .display }
    var isTablet: Bool { deviceType?.lowercased() == "tablet" }

    /// 设备名空值显示中性文案「显示设备」（Android 口径）。
    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? NSLocalizedString("co_score_device_unnamed", value: "显示设备", comment: "") : trimmed
    }
}

nonisolated struct CoScoreRoomInfo: Sendable, Equatable {
    var matchId: String
    var started: Bool
    var gameType: String?
    var guestWriteAllowed: Bool
    var guestSeatId: String?
    /// 服务端房间设备列表版本；权限与名单必须按版本单调应用。
    var roomVersion: Int? = nil
    var revision: Int
    var devices: [CoScoreDevice]
}

/// `CO_SCORE_DEVICE_JOINED` 的房主一次性通知。
nonisolated struct CoScoreGuestJoined: Sendable, Equatable {
    var name: String
    var writeAllowed: Bool
    var role: CoScoreRole
    var seatId: String?
    var deviceType: String?

    static func parse(_ payload: [String: Any]?) -> CoScoreGuestJoined? {
        guard let device = payload?["device"] as? [String: Any],
              let name = (device["name"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else { return nil }
        return CoScoreGuestJoined(
            name: name,
            writeAllowed: coScoreJSONBool(device["writeAllowed"]) ?? false,
            role: (device["role"] as? String).flatMap(CoScoreRole.init(rawValue:)) ?? .guest,
            seatId: (device["seatId"] as? String)?.nilIfBlank,
            deviceType: device["deviceType"] as? String
        )
    }
}

nonisolated struct CoScoreSnapshot: Sendable, Equatable {
    var matchId: String
    var revision: Int
    var red: Int
    var blue: Int
    var started: Bool
    var gameType: String?
    var guestWriteAllowed: Bool
    var guestSeatId: String?
    /// 权限/设备名单版本；比分 revision 与它独立。
    var roomVersion: Int? = nil
    var projectState: CoScoreProjectState?
    var ackOpId: String?
    var opId: String?
    var participants: [CoScoreJSON]?

    var projectStartRevision: Int? = nil

    static func parse(_ payload: [String: Any]?) -> CoScoreSnapshot? {
        guard let payload, let matchId = payload["matchId"] as? String else { return nil }
        let revision = max(0, (payload["revision"] as? NSNumber)?.intValue ?? 0)
        let scores = payload["scores"] as? [String: Any]
        let red = min(9_999, max(-9_999, (scores?["red"] as? NSNumber)?.intValue ?? 0))
        let blue = min(9_999, max(-9_999, (scores?["blue"] as? NSNumber)?.intValue ?? 0))
        let projectState: CoScoreProjectState? = {
            guard let raw = payload["projectState"] as? [String: Any],
                  let codec = raw["codec"] as? String else { return nil }
            return CoScoreProjectState(codec: codec, payload: CoScoreJSON(any: raw["payload"] ?? [:]))
        }()
        let participants = (payload["participants"] as? [Any])?.map(CoScoreJSON.init(any:))
        let projectStartRevision = payload["projectStartRevision"].map(CoScoreJSON.init(any:))?.intValue
        return CoScoreSnapshot(
            matchId: matchId,
            revision: revision,
            red: red,
            blue: blue,
            started: coScoreJSONBool(payload["started"]) ?? (projectState != nil),
            gameType: (payload["gameType"] as? String)?.nilIfBlank,
            guestWriteAllowed: coScoreJSONBool(payload["guestWriteAllowed"]) ?? false,
            guestSeatId: (payload["guestSeatId"] as? String)?.nilIfBlank,
            roomVersion: (payload["roomVersion"] as? NSNumber)?.intValue,
            projectState: projectState,
            ackOpId: (payload["ackOpId"] as? String)?.nilIfBlank,
            opId: (payload["opId"] as? String)?.nilIfBlank,
            participants: participants,
            projectStartRevision: projectStartRevision.flatMap { (0...revision).contains($0) ? $0 : nil }
        )
    }

    static func parseRoom(_ payload: [String: Any]?) -> CoScoreRoomInfo? {
        guard let payload else { return nil }
        let rawDevices = payload["devices"] as? [[String: Any]] ?? []
        let devices = rawDevices.compactMap { raw -> CoScoreDevice? in
            guard let roleRaw = raw["role"] as? String,
                  let role = CoScoreRole(rawValue: roleRaw) else { return nil }
            return CoScoreDevice(
                role: role,
                name: raw["name"] as? String ?? "",
                connected: coScoreJSONBool(raw["connected"]) ?? false,
                writeAllowed: coScoreJSONBool(raw["writeAllowed"]) ?? false,
                seatId: (raw["seatId"] as? String)?.nilIfBlank,
                deviceType: raw["deviceType"] as? String
            )
        }
        return CoScoreRoomInfo(
            matchId: payload["matchId"] as? String ?? "",
            // Android：房间帧缺省视为已开始；等待房由 started=false 显式覆盖。
            started: coScoreJSONBool(payload["started"]) ?? true,
            gameType: (payload["gameType"] as? String)?.nilIfBlank,
            guestWriteAllowed: coScoreJSONBool(payload["guestWriteAllowed"]) ?? false,
            guestSeatId: (payload["guestSeatId"] as? String)?.nilIfBlank,
            roomVersion: (payload["roomVersion"] as? NSNumber)?.intValue,
            revision: (payload["revision"] as? NSNumber)?.intValue ?? 0,
            devices: devices
        )
    }
}

private extension String {
    nonisolated var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// 房间 roster 版本守卫：仅接受有序单调的服务端版本；缺省版本按旧服务兼容。
nonisolated enum CoScoreRoomVersion {
    /// 快照/权限帧是否应覆盖已应用版本。缺省 version 不推进，但仍可更新权限。
    static func accepts(_ incoming: Int?, current: Int?) -> Bool {
        guard let incoming else { return current == nil }
        guard let current else { return true }
        return incoming >= current
    }

    /// 设备名单只接受不早于当前 roomVersion 的帧；重复的等版本帧可幂等重放。
    static func acceptsDeviceList(_ incoming: Int?, current: Int?) -> Bool {
        guard let incoming else { return current == nil }
        guard let current else { return true }
        return incoming >= current
    }
}

/// 房间码只保留六位数字；复制、分享和显示都走同一口径。
nonisolated enum CoScoreRoomCode {
    static func sixDigits(_ raw: String?) -> String {
        String((raw ?? "").filter(\.isNumber).prefix(6))
    }
}

/// 房主把某台设备切成「一起计分」时是否需要双设备名确认。
/// 仅当房间已有另一台可写的协作设备时确认；降权永远直接生效。
nonisolated enum CoScorePermissionDecision: Equatable {
    case noRequest
    case apply(targetSeatId: String, currentWriterSeatId: String?)
    case confirm(targetSeatId: String, currentWriterSeatId: String, targetName: String, currentWriterName: String)

    static func decide(
        devices: [CoScoreDevice],
        targetSeatId: String?,
        writeAllowed: Bool
    ) -> CoScorePermissionDecision {
        guard let targetSeatId, !targetSeatId.isEmpty,
              let target = devices.first(where: { $0.isGuest && $0.seatId == targetSeatId }),
              target.writeAllowed != writeAllowed else {
            return .noRequest
        }
        if !writeAllowed {
            return .apply(targetSeatId: targetSeatId, currentWriterSeatId: targetSeatId)
        }
        if let currentWriter = devices.first(where: { $0.isGuest && $0.writeAllowed }),
           let writerSeat = currentWriter.seatId {
            return .confirm(
                targetSeatId: targetSeatId,
                currentWriterSeatId: writerSeat,
                targetName: target.displayName,
                currentWriterName: currentWriter.displayName
            )
        }
        return .apply(targetSeatId: targetSeatId, currentWriterSeatId: nil)
    }
}

// MARK: - 篮球项目检查点编解码（与 Android basketball.clock.v1 互通）

nonisolated struct BasketballProjectCheckpoint: Sendable, Equatable {
    var state: BasketballMatchState
    var anchorEpochMs: Int64
    var clockStarted: Bool

    func advanced(to now: Int64) -> Self {
        guard anchorEpochMs > 0, now >= anchorEpochMs else { return self }
        let elapsedMs = Int(now - anchorEpochMs)
        guard elapsedMs > 0 else { return self }
        var next = self
        if state.timeoutActiveSide != nil {
            let ticks = min(elapsedMs / 1_000, max(0, state.timeoutRemainingSeconds))
            next.state.timeoutRemainingSeconds -= ticks
            next.anchorEpochMs += Int64(ticks) * 1_000
        } else if state.gameRunning && !state.finished && !state.periodEnded {
            next.state = BasketballMatchEngine.advanceClock(state, milliseconds: elapsedMs)
            next.anchorEpochMs = now
        }
        return next
    }
}

nonisolated enum CoScoreBasketballCodec {
    static let codec = "basketball.clock.v1"

    static func encode(
        gameType: String,
        state: BasketballMatchState,
        anchorEpochMs: Int64,
        clockStarted: Bool
    ) -> CoScoreProjectState {
        let stateObject: [String: CoScoreJSON] = [
            "leftName": .string(state.leftName),
            "rightName": .string(state.rightName),
            "leftScore": .number(Double(state.leftScore)),
            "rightScore": .number(Double(state.rightScore)),
            "leftFouls": .number(Double(state.leftFouls)),
            "rightFouls": .number(Double(state.rightFouls)),
            "sidesSwapped": .bool(state.sidesSwapped),
            "finished": .bool(state.finished),
            "ruleSet": .string(Self.ruleSetWireValue(state.ruleSet)),
            "currentPeriod": .number(Double(state.currentPeriod)),
            "periodEnded": .bool(state.periodEnded),
            "canAdvancePeriod": .bool(state.canAdvancePeriod),
            "isOT": .bool(state.isOvertime),
            "otStartScore": .number(Double(state.overtimeStartScore)),
            "gameTimeSeconds": .number(Double(state.gameTimeSeconds)),
            "shotTimeSeconds": .number(Double(state.shotTimeSeconds)),
            "gameTimeElapsedMs": .number(Double(state.gameTimeElapsedMs)),
            "shotTimeElapsedMs": .number(Double(state.shotTimeElapsedMs)),
            "gameRunning": .bool(state.gameRunning),
            "shotRunning": .bool(state.shotRunning),
            "leftTimeouts": .number(Double(state.leftTimeouts)),
            "rightTimeouts": .number(Double(state.rightTimeouts)),
            "timeoutActiveSide": state.timeoutActiveSide.map { .string($0 == .left ? "LEFT" : "RIGHT") } ?? .null,
            "timeoutRemainingSec": .number(Double(state.timeoutRemainingSeconds)),
            "periodDurationSeconds": .number(Double(state.periodDurationSeconds)),
            "overtimeDurationSeconds": .number(Double(state.overtimeDurationSeconds)),
            // 键名与 Android BasketballCollaborativeScoring.encode 完全一致（leftOt/leftReg）。
            "timeoutPools": .object([
                "leftFirstHalf": .number(Double(state.timeoutPools.leftFirstHalf)),
                "rightFirstHalf": .number(Double(state.timeoutPools.rightFirstHalf)),
                "leftSecondHalf": .number(Double(state.timeoutPools.leftSecondHalf)),
                "rightSecondHalf": .number(Double(state.timeoutPools.rightSecondHalf)),
                "leftReg": .number(Double(state.timeoutPools.leftRegular)),
                "rightReg": .number(Double(state.timeoutPools.rightRegular)),
                "leftOt": .number(Double(state.timeoutPools.leftOvertime)),
                "rightOt": .number(Double(state.timeoutPools.rightOvertime))
            ])
        ]
        let payload: [String: CoScoreJSON] = [
            "gameType": .string(gameType),
            "anchorEpochMs": .number(Double(anchorEpochMs)),
            "clockStarted": .bool(clockStarted),
            "state": .object(stateObject)
        ]
        return CoScoreProjectState(codec: codec, payload: .object(payload))
    }

    static func decode(_ projectState: CoScoreProjectState, gameType: String) -> BasketballProjectCheckpoint? {
        guard projectState.codec == codec,
              let payload = projectState.payload.objectValue,
              payload["gameType"]?.stringValue == gameType,
              let anchor = payload["anchorEpochMs"]?.intValue, anchor >= 0,
              let object = payload["state"]?.objectValue,
              let clockStarted = payload["clockStarted"]?.boolValue else {
            return nil
        }
        func string(_ key: String) -> String? { object[key]?.stringValue }
        func int(_ key: String) -> Int? { object[key]?.intValue }
        func bool(_ key: String) -> Bool? { object[key]?.boolValue }
        guard let leftName = string("leftName"), let rightName = string("rightName"),
              let leftScore = int("leftScore"), let rightScore = int("rightScore"),
              let leftFouls = int("leftFouls"), let rightFouls = int("rightFouls"),
              let sidesSwapped = bool("sidesSwapped"), let finished = bool("finished"),
              let ruleSetRaw = string("ruleSet"), let ruleSet = Self.ruleSet(fromWire: ruleSetRaw),
              let currentPeriod = int("currentPeriod"), let periodEnded = bool("periodEnded"),
              let canAdvancePeriod = bool("canAdvancePeriod"), let isOT = bool("isOT"),
              let otStartScore = int("otStartScore"), let gameTime = int("gameTimeSeconds"),
              let shotTime = int("shotTimeSeconds"), let gameRunning = bool("gameRunning"),
              let shotRunning = bool("shotRunning"), let leftTimeouts = int("leftTimeouts"),
              let rightTimeouts = int("rightTimeouts"), let timeoutRemaining = int("timeoutRemainingSec"),
              let periodDuration = int("periodDurationSeconds"),
              let overtimeDuration = int("overtimeDurationSeconds"),
              let pools = object["timeoutPools"]?.objectValue else {
            return nil
        }
        func pool(_ key: String, _ fallback: Int) -> Int { pools[key]?.intValue ?? fallback }
        let mode: BasketballGameMode = gameType == "three_basketball" ? .threeXThree : .fiveVFive
        let timeoutSide: MatchSide? = {
            switch object["timeoutActiveSide"]?.stringValue {
            case "LEFT": return .left
            case "RIGHT": return .right
            default: return nil
            }
        }()
        var state = BasketballMatchState(
            leftName: leftName,
            rightName: rightName,
            gameMode: mode,
            ruleSet: ruleSet,
            leftScore: leftScore,
            rightScore: rightScore,
            leftFouls: leftFouls,
            rightFouls: rightFouls,
            sidesSwapped: sidesSwapped,
            finished: finished,
            currentPeriod: currentPeriod,
            periodEnded: periodEnded,
            canAdvancePeriod: canAdvancePeriod,
            isOvertime: isOT,
            overtimeStartScore: otStartScore,
            gameTimeSeconds: gameTime,
            shotTimeSeconds: shotTime,
            gameRunning: gameRunning,
            shotRunning: shotRunning,
            timeoutPools: BasketballTimeoutPools(
                leftFirstHalf: pool("leftFirstHalf", 2),
                rightFirstHalf: pool("rightFirstHalf", 2),
                leftSecondHalf: pool("leftSecondHalf", 3),
                rightSecondHalf: pool("rightSecondHalf", 3),
                leftRegular: pool("leftReg", 7),
                rightRegular: pool("rightReg", 7),
                leftOvertime: pool("leftOt", 1),
                rightOvertime: pool("rightOt", 1)
            ),
            leftTimeouts: leftTimeouts,
            rightTimeouts: rightTimeouts,
            timeoutActiveSide: timeoutSide,
            timeoutRemainingSeconds: timeoutRemaining,
            periodDurationSeconds: periodDuration,
            overtimeDurationSeconds: overtimeDuration
        )
        state.gameTimeElapsedMs = min(999, max(0, int("gameTimeElapsedMs") ?? 0))
        state.shotTimeElapsedMs = min(999, max(0, int("shotTimeElapsedMs") ?? 0))
        return BasketballProjectCheckpoint(state: state, anchorEpochMs: Int64(anchor), clockStarted: clockStarted)
    }

    /// Android 用 Kotlin enum 名（FIBA/NBA/CUSTOM）；iOS rawValue 是小写。
    static func ruleSetWireValue(_ ruleSet: BasketballRuleSet) -> String {
        ruleSet.rawValue.uppercased()
    }

    static func ruleSet(fromWire value: String) -> BasketballRuleSet? {
        BasketballRuleSet(rawValue: value.lowercased())
    }
}

// MARK: - 篮球共享显示快照

nonisolated enum CoScoreBasketballDisplay {
    static let team0Color = "#FFC62828"
    static let team1Color = "#FF007AFF"

    /// 服务端校验：两个参与者、恰好一份 metadata.displayState、team_0/team_1 与参与者 id 对齐。
    /// 字段对齐 Android 真实提交帧（sportState 供大屏篮球时钟组件使用）。
    static func participants(
        gameType: String,
        state: BasketballMatchState,
        updatedAt: Int64,
        clockStarted: Bool
    ) -> [CoScoreJSON] {
        let sportState: [String: CoScoreJSON] = [
            "basketballIsOT": .bool(state.isOvertime),
            "team0ScreenSide": .string(state.sidesSwapped ? "right" : "left"),
            "basketballRuleSet": .string(state.ruleSet.rawValue),
            "basketballGameTime": .number(Double(state.gameTimeSeconds)),
            "basketballShotTime": .number(Double(state.displayedShotClockSeconds)),
            "basketballGameTimeMs": .number(Double(state.gameTimeMs)),
            "basketballShotTimeMs": .number(Double(state.displayedShotClockMs)),
            "basketballLeftFouls": .number(Double(state.leftFouls)),
            "basketballRightFouls": .number(Double(state.rightFouls)),
            "basketballGameRunning": .bool(state.gameRunning),
            "basketballShotRunning": .bool(state.shotRunning),
            "basketballClockStarted": .bool(clockStarted),
            "basketballTimeoutActive": .bool(state.timeoutActiveSide != nil),
            "basketballClockRevision": .number(Double(updatedAt)),
            "basketballCurrentPeriod": .number(Double(state.currentPeriod)),
            "basketballPeriodSeconds": .number(Double(state.periodDurationSeconds)),
            "basketballOvertimeSeconds": .number(Double(state.overtimeDurationSeconds))
        ]
        let appearance: [String: CoScoreJSON] = [
            "theme": .string("default"),
            "fontCode": .string("default"),
            "scoreColor": .string("#FFFFFFFF"),
            "leftTeamColor": .string(team0Color),
            "rightTeamColor": .string(team1Color),
            "centerTeamColor": .string("#FF1B5E20"),
            "secondaryScoreColor": .string("#B3FFFFFF"),
            "style": .object([
                "panels": .array([]),
                "version": .number(2),
                "elements": .array([]),
                "fontCode": .string("default"),
                "themeCode": .string("default"),
                "styleRevision": .number(1),
                "fontSizeMultipliers": .object([
                    "setScore": .number(1),
                    "teamName": .number(1),
                    "gameScore": .number(1),
                    "mainScore": .number(1),
                    "playerName": .number(1),
                    "setGameScore": .number(1)
                ]),
                "serverIndicatorColor": .string("#30D158"),
                "serverIndicatorHidden": .bool(false)
            ])
        ]
        let shared: [String: CoScoreJSON] = [
            "schemaVersion": .number(1),
            "gameType": .string(gameType),
            "orientation": .string("landscape"),
            "layoutKind": .string("two_side"),
            "updatedAt": .number(Double(updatedAt)),
            "teams": .array([
                .object([
                    "id": .string("team_0"),
                    "name": .string(state.leftName),
                    "color": .string(team0Color),
                    "score": .number(Double(state.leftScore)),
                    "order": .number(0)
                ]),
                .object([
                    "id": .string("team_1"),
                    "name": .string(state.rightName),
                    "color": .string(team1Color),
                    "score": .number(Double(state.rightScore)),
                    "order": .number(1)
                ])
            ]),
            "sportState": .object(sportState),
            "appearance": .object(appearance)
        ]
        let left: [String: CoScoreJSON] = [
            "id": .string("team_0"),
            "type": .string("team"),
            "name": .string(state.leftName),
            "color": .string(team0Color),
            "score": .number(Double(state.leftScore)),
            "order": .number(0),
            "metadata": .object(["displayState": .object(shared)])
        ]
        let right: [String: CoScoreJSON] = [
            "id": .string("team_1"),
            "type": .string("team"),
            "name": .string(state.rightName),
            "color": .string(team1Color),
            "score": .number(Double(state.rightScore)),
            "order": .number(1),
            "metadata": .object([:])
        ]
        return [.object(left), .object(right)]
    }
}
