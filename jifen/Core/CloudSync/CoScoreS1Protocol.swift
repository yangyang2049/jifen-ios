import Foundation
import ScoreCore
import zlib

// MARK: - S1 project catalog
//
// Android `ScoreboardKernelRegistry` routes two S1 families through the
// collaborative project protocol:
//   * rally: badminton / table tennis / volleyball / shuttlecock / squash
//   * line:  simple score / football / billiards
// Tennis has its own checkpoint family and basketball keeps
// `basketball.clock.v1`.
nonisolated enum CoScoreS1ProjectKind: String, Sendable {
    case rally
    case line

    var codec: String {
        switch self {
        case .rally: "s1-rally-v1"
        case .line: "s1-line-v1"
        }
    }
}

nonisolated enum CoScoreS1ProjectCatalog {
    /// Game types whose native screen is a S1 rally reducer.
    static let rallyGameTypes: Set<ScoreCore.GameType> = [
        .badminton, .badmintonDoubles,
        .pingpong, .pingpongDoubles,
        .volleyball, .airVolleyball, .beachVolleyball,
        .shuttlecock, .squash
    ]

    /// Game types whose native screen is a S1 line reducer.
    /// Football is included for goals/names/sides/finish. The match clock is
    /// synchronized as a display checkpoint only; the full football clock
    /// (stoppage, extra time) is still owned by the local football screen.
    static let lineGameTypes: Set<ScoreCore.GameType> = [
        .simpleScore, .football, .football5v5, .billiards
    ]

    static let allGameTypes: Set<ScoreCore.GameType> = rallyGameTypes.union(lineGameTypes)

    static func kind(for gameType: ScoreCore.GameType) -> CoScoreS1ProjectKind? {
        if rallyGameTypes.contains(gameType) { return .rally }
        if lineGameTypes.contains(gameType) { return .line }
        return nil
    }

    static func gameType(forWire value: String?) -> ScoreCore.GameType? {
        guard let value, !value.isEmpty else { return nil }
        if let exact = ScoreCore.GameType(rawValue: value) { return exact }
        // Android Gson serializes Kotlin enum constants as upper-case names.
        switch value.uppercased() {
        case "FOOTBALL": return .football
        case "FOOTBALL_5V5": return .football5v5
        case "VOLLEYBALL": return .volleyball
        case "AIR_VOLLEYBALL": return .airVolleyball
        case "BEACH_VOLLEYBALL": return .beachVolleyball
        case "PINGPONG": return .pingpong
        case "PINGPONG_DOUBLES": return .pingpongDoubles
        case "BADMINTON": return .badminton
        case "BADMINTON_DOUBLES": return .badmintonDoubles
        case "SHUTTLECOCK": return .shuttlecock
        case "SQUASH": return .squash
        case "SIMPLE_SCORE", "SIMPLESCORE": return .simpleScore
        default: return ScoreCore.GameType(rawValue: value.lowercased())
        }
    }


    static func supports(_ gameType: ScoreCore.GameType) -> Bool {
        allGameTypes.contains(gameType)
    }

    static func supportsWire(_ raw: String?) -> Bool {
        guard let gameType = gameType(forWire: raw) else { return false }
        return supports(gameType)
    }
}

// MARK: - Checkpoint model

nonisolated struct CoScoreS1DoublesNames: Codable, Equatable, Sendable {
    var redTopName: String?
    var redBottomName: String?
    var blueTopName: String?
    var blueBottomName: String?
    var redThirdName: String?
    var blueThirdName: String?

    init(
        redTopName: String? = nil,
        redBottomName: String? = nil,
        blueTopName: String? = nil,
        blueBottomName: String? = nil,
        redThirdName: String? = nil,
        blueThirdName: String? = nil
    ) {
        self.redTopName = redTopName
        self.redBottomName = redBottomName
        self.blueTopName = blueTopName
        self.blueBottomName = blueBottomName
        self.redThirdName = redThirdName
        self.blueThirdName = blueThirdName
    }

    var isEmpty: Bool {
        [redTopName, redBottomName, blueTopName, blueBottomName]
            .allSatisfy { ($0 ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

nonisolated struct CoScoreS1Settings: Codable, Equatable, Sendable {
    var doublesNames: CoScoreS1DoublesNames
    var badmintonMode: String?
    var competitionFormat: String?
    var startedAt: Int64
    var frozenAt: Int64
    var showMatchTime: Bool
    var footballClock: CoScoreJSON?
    var footballInjuryHistory: [Int]
    var volleyballTimeouts: [VolleyballTimeout]?
    var openingTeam0CourtOrderSwapped: Bool? = nil
    var openingTeam1CourtOrderSwapped: Bool? = nil

    init(
        doublesNames: CoScoreS1DoublesNames = .init(),
        badmintonMode: String? = nil,
        competitionFormat: String? = nil,
        startedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1_000),
        frozenAt: Int64 = 0,
        showMatchTime: Bool = false,
        footballClock: CoScoreJSON? = nil,
        footballInjuryHistory: [Int] = []
    ) {
        self.doublesNames = doublesNames
        self.badmintonMode = badmintonMode
        self.competitionFormat = competitionFormat
        self.startedAt = startedAt
        self.frozenAt = frozenAt
        self.showMatchTime = showMatchTime
        self.footballClock = footballClock
        self.footballInjuryHistory = footballInjuryHistory
    }
}

nonisolated enum CoScoreS1Payload: Equatable, Sendable {
    case rally(state: RallyMatchState)
    case line(state: LineScoreState)

    var names: (left: String, right: String) {
        switch self {
        case .rally(let state): (state.leftName, state.rightName)
        case .line(let state): (state.leftName, state.rightName)
        }
    }

    var finished: Bool {
        switch self {
        case .rally(let state): state.finished
        case .line(let state): state.finished
        }
    }

    var sidesSwapped: Bool {
        switch self {
        case .rally(let state): state.sidesSwapped
        case .line(let state): state.sidesSwapped
        }
    }
}

nonisolated struct CoScoreS1Checkpoint: Equatable, Sendable {
    var gameType: ScoreCore.GameType
    var kind: CoScoreS1ProjectKind
    var payload: CoScoreS1Payload
    var settings: CoScoreS1Settings
    var actions: [CoScoreJSON]
    var version: Int
    /// Android dual-track replay seed. It stays fixed for the match and is
    /// only reset when the match is reset.
    var seed: CoScoreS1Payload
    var intentTimeline: [CoScoreJSON]

    init(
        gameType: ScoreCore.GameType,
        kind: CoScoreS1ProjectKind,
        payload: CoScoreS1Payload,
        settings: CoScoreS1Settings = .init(),
        actions: [CoScoreJSON] = [],
        version: Int = 0,
        seed: CoScoreS1Payload? = nil,
        intentTimeline: [CoScoreJSON] = []
    ) {
        self.gameType = gameType
        self.kind = kind
        self.payload = payload
        self.settings = settings
        self.actions = actions
        self.version = version
        self.seed = seed ?? payload
        self.intentTimeline = intentTimeline
    }

    var names: (left: String, right: String) {
        switch payload {
        case .rally(let state): (state.leftName, state.rightName)
        case .line(let state): (state.leftName, state.rightName)
        }
    }
}

// MARK: - Wire codec
//
// The server treats `projectState` as opaque `{ codec, payload }`. Android
// `S1CollaborativeScoring.encode` stores:
//   payload.session  = <dual-track snapshot JSON>
//   payload.settings = S1ProjectScoreSettings (Gson names)
//   payload.actions  = [ScoreAction]
// The snapshot is a single ScoreSession under `payload.session` plus `spec`,
// `replaySeedState` and `intentTimeline` alongside it. `intentTimeline` is
// empty and `replaySeedState` mirrors the current state so every reader can
// restore from the authoritative `session.state`; Android's `restoreCore`
// accepts an empty timeline and keeps the checkpoint state unchanged.
nonisolated enum CoScoreS1WireCodec {
    static let maxPointCap = 2_147_483_647

    // MARK: Encode

    static func encode(_ checkpoint: CoScoreS1Checkpoint) -> CoScoreProjectState {
        let state = stateObject(for: checkpoint)
        let seed = stateObject(for: checkpoint, payload: checkpoint.seed)
        let spec = specObject(for: checkpoint)
        let session: [String: CoScoreJSON] = [
            "schema": .number(checkpoint.kind == .line ? 3 : 2),
            "sessionId": .string("project-score"),
            "reducerType": .string(checkpoint.kind == .line ? "s1/line" : "s1/rally"),
            "version": .number(Double(checkpoint.version)),
            "status": .string(checkpoint.payload.finished ? "FINISHED" : "LIVE"),
            "gameType": .string(checkpoint.gameType.rawValue),
            "ruleFamily": .string("S1_DUAL_SIDE_SCORE"),
            "metadataTitle": .null,
            "state": .object(state),
            "replaySeedState": .object(seed),
            "spec": .object(spec),
            "participants": .array([]),
            "intentTimeline": .array(checkpoint.intentTimeline)
        ]
        var settings = settingsObject(checkpoint.settings, doublesNames: checkpoint.settings.doublesNames)
        if case .rally(let initialState) = checkpoint.seed,
           let doubles = initialState.doubles,
           case .badminton(let rotation) = doubles.rotation {
            settings["openingTeam0CourtOrderSwapped"] = .bool(rotation.team0CourtOrderSwapped)
            settings["openingTeam1CourtOrderSwapped"] = .bool(rotation.team1CourtOrderSwapped)
            settings["confirmedBadmintonOpeningCourt"] = .bool(true)
        }
        let payload: [String: CoScoreJSON] = [
            "session": .object(session),
            "settings": .object(settings),
            "actions": .array(checkpoint.actions)
        ]
        return CoScoreProjectState(codec: checkpoint.kind.codec, payload: RoomWirePacking.pack(payload) ?? .object(payload))
    }

    private static func stateObject(
        for checkpoint: CoScoreS1Checkpoint,
        payload: CoScoreS1Payload? = nil
    ) -> [String: CoScoreJSON] {
        var object: [String: CoScoreJSON]
        switch payload ?? checkpoint.payload {
        case .rally(let state):
            object = [
                "leftName": .string(state.leftName),
                "rightName": .string(state.rightName),
                "leftScore": .number(Double(state.leftPoints)),
                "rightScore": .number(Double(state.rightPoints)),
                "leftGames": .number(0),
                "rightGames": .number(0),
                "leftSets": .number(Double(state.leftSets)),
                "rightSets": .number(Double(state.rightSets)),
                "servingSide": .string(state.servingSide.rawValue.uppercased()),
                "firstServerInSet": .string(state.firstServerInSet.rawValue.uppercased()),
                "openingServerSide": .string(state.openingServerSide.rawValue.uppercased()),
                "finished": .bool(state.finished),
                "sidesSwapped": .bool(state.sidesSwapped),
                "isTieBreak": .bool(false),
                "tiebreakPlayed": .bool(false),
                "starPointReturnedAdvantages": .number(0)
            ]
            if payload == nil, state.finished,
               checkpoint.actions.last?["actionType"]?.stringValue == "SET_END" {
                object["leftScore"] = .n(0); object["rightScore"] = .n(0)
            }
            if let doubles = state.doubles, let json = jsonValue(doubles) {
                // iOS-only extension: Harmony/Android ignore unknown keys and
                // derive doubles rotation from their own actions.
                object["doubles"] = json
            }
        case .line(let state):
            object = [
                "leftName": .string(state.leftName),
                "rightName": .string(state.rightName),
                "leftScore": .number(Double(state.leftScore)),
                "rightScore": .number(Double(state.rightScore)),
                "leftGames": .number(0),
                "rightGames": .number(0),
                "leftSets": .number(0),
                "rightSets": .number(0),
                "servingSide": .null,
                "finished": .bool(state.finished),
                "sidesSwapped": .bool(state.sidesSwapped)
            ]
        }
        return RoomCourtGeometry.convert(object)
    }

    private static func specObject(for checkpoint: CoScoreS1Checkpoint) -> [String: CoScoreJSON] {
        switch checkpoint.payload {
        case .rally(let state):
            let rules = state.rules
            var object: [String: CoScoreJSON] = [
                "maxSets": .number(Double(rules.maxSets)),
                "pointsToWinSet": .number(Double(rules.pointsToWinSet)),
                "pointCap": .number(Double(rules.pointCap ?? maxPointCap)),
                "winByTwo": .bool(rules.winByTwo),
                "autoChangeSides": .bool(rules.autoChangeSides),
                "servingModel": .string(wireServingModel(rules.servingModel)),
                "nextSetServerModel": .string(wireNextSetServerModel(rules.nextSetServerModel)),
                "matchCompletionMode": .string(rules.matchCompletionMode == .playAll ? "play_all" : "best_of")
            ]
            if let value = rules.finalSetPointsToWin {
                object["finalSetPointsToWin"] = .number(Double(value))
            }
            if let value = rules.decidingSetSideSwitchPoint {
                object["decidingSetSideSwitchPoint"] = .number(Double(value))
            }
            if rules.usesFivePointService { object["pingpongServeEvery5"] = .bool(true) }
            if let value = rules.sideSwitchEveryTotalPoints {
                object["totalPointsSideSwitchInterval"] = .number(Double(value))
            }
            if let value = rules.finalSetSideSwitchEveryTotalPoints {
                object["finalSetTotalPointsSideSwitchInterval"] = .number(Double(value))
            }
            // iOS-only extensions for round-trip fidelity. Unknown keys are
            // ignored by Android/Harmony.
            if let value = rules.finalSetPointCap {
                object["finalSetPointCap"] = .number(Double(value))
            }
            if let value = rules.finalSetWinByTwo {
                object["finalSetWinByTwo"] = .bool(value)
            }
            if rules.useRallyScoring == false {
                object["useRallyScoring"] = .bool(false)
            }
            if rules.sportProfile != .generic {
                object["sportProfile"] = .string(rules.sportProfile.rawValue)
            }
            return object
        case .line(let state):
            var object: [String: CoScoreJSON] = [
                "line": .bool(true),
                "minScore": .number(Double(state.rules.minimum)),
                "maxScore": .number(Double(state.rules.maximum))
            ]
            if let target = state.rules.winningScore {
                object["winningScore"] = .number(Double(target))
            }
            return object
        }
    }

    private static func settingsObject(
        _ settings: CoScoreS1Settings,
        doublesNames: CoScoreS1DoublesNames
    ) -> [String: CoScoreJSON] {
        var object: [String: CoScoreJSON] = [
            "doublesNames": .object([
                "redTopName": .string(doublesNames.redTopName ?? ""),
                "redBottomName": .string(doublesNames.redBottomName ?? ""),
                "blueTopName": .string(doublesNames.blueTopName ?? ""),
                "blueBottomName": .string(doublesNames.blueBottomName ?? ""),
                "redThirdName": .string(doublesNames.redThirdName ?? ""),
                "blueThirdName": .string(doublesNames.blueThirdName ?? "")
            ]),
            "startedAt": .number(Double(settings.startedAt)),
            "frozenAt": .number(Double(settings.frozenAt)),
            "showMatchTime": .bool(settings.showMatchTime),
            "footballInjuryHistory": .array(settings.footballInjuryHistory.map { .number(Double($0)) })
        ]
        if let value = settings.badmintonMode, !value.isEmpty {
            object["badmintonMode"] = .string(value)
        }
        if let value = settings.competitionFormat, !value.isEmpty {
            object["competitionFormat"] = .string(value)
        }
        if let events = settings.volleyballTimeouts, !events.isEmpty {
            object["volleyballTimeouts"] = jsonValue(events)
        }
        if let value = settings.footballClock {
            object["footballClock"] = value
        }
        return object
    }

    // MARK: Decode

    static func decode(_ projectState: CoScoreProjectState, gameType: ScoreCore.GameType) -> CoScoreS1Checkpoint? {
        guard let kind = CoScoreS1ProjectCatalog.kind(for: gameType),
              projectState.codec == kind.codec,
              let payload = unpackProjectScorePayload(projectState.payload),
              let snapshot = payload["session"]?.objectValue else {
            return nil
        }
        let sessionRoot: [String: CoScoreJSON]
        if let nested = snapshot["session"]?.objectValue {
            sessionRoot = nested
        } else if snapshot["state"] != nil {
            sessionRoot = snapshot
        } else {
            return nil
        }
        let wireGameType = CoScoreS1ProjectCatalog.gameType(
            forWire: sessionRoot["gameType"]?.stringValue ?? payload["gameType"]?.stringValue
        )
        guard WireGameTypeMatcher.matches(wireGameType, expected: gameType) else { return nil }
        guard let stateObject = sessionRoot["state"]?.objectValue
            ?? snapshot["replaySeedState"]?.objectValue
            ?? payload["state"]?.objectValue,
              let spec = sessionRoot["spec"]?.objectValue ?? snapshot["spec"]?.objectValue ?? payload["spec"]?.objectValue
        else { return nil }
        let settings = decodeSettings(payload["settings"]?.objectValue)
        let actions = payload["actions"]?.arrayValue ?? []
        let version = sessionRoot["version"]?.intValue ?? 0
        let timeline = sessionRoot["intentTimeline"]?.arrayValue ?? []
        let seedObject = RoomCourtGeometry.convert(sessionRoot["replaySeedState"]?.objectValue ?? stateObject)
        let logicalState = RoomCourtGeometry.convert(stateObject)
        switch kind {
        case .rally:
            guard var state = decodeRallyState(logicalState, spec: spec, gameType: gameType, settings: settings),
                  let seed = decodeRallyState(seedObject, spec: spec, gameType: gameType, settings: settings) else {
                return nil
            }
            hydrateCourtActions(actions, state: &state)
            if logicalState["doubles"] == nil, state.doubles != nil,
               let replayed = replayDoubles(timeline, from: seed, matching: state) {
                state.doubles = replayed.doubles
                state.currentSetReplay = replayed.currentSetReplay
            }
            return CoScoreS1Checkpoint(
                gameType: gameType, kind: .rally, payload: .rally(state: state),
                settings: settings, actions: actions, version: version,
                seed: .rally(state: seed), intentTimeline: timeline
            )
        case .line:
            guard let state = decodeLineState(logicalState, spec: spec, gameType: gameType),
                  let seed = decodeLineState(seedObject, spec: spec, gameType: gameType) else { return nil }
            return CoScoreS1Checkpoint(
                gameType: gameType, kind: .line, payload: .line(state: state),
                settings: settings, actions: actions, version: version,
                seed: .line(state: seed), intentTimeline: timeline
            )
        }
    }


    private static let maxPackedBytes = 96 * 1024
    private static let maxInflatedBytes = 4 * 1024 * 1024

    /// Android `ProjectScorePayloadPacking` wraps large snapshots as
    /// `{ "gzipBase64": "<gzip>" }`. Accept only the single-key form, enforce
    /// the same 96 KiB encoded / 4 MiB inflated caps and require valid UTF-8
    /// JSON before decoding further.
    static func unpackProjectScorePayload(_ value: CoScoreJSON) -> [String: CoScoreJSON]? {
        guard let object = value.objectValue else { return nil }
        guard let encoded = object["gzipBase64"]?.stringValue else { return object }
        guard object.count == 1,
              encoded.utf8.count <= maxPackedBytes,
              let compressed = Data(base64Encoded: encoded),
              !compressed.isEmpty,
              compressed.count <= maxPackedBytes,
              let inflated = gunzip(compressed),
              inflated.count <= maxInflatedBytes,
              let json = try? JSONSerialization.jsonObject(with: inflated),
              let result = CoScoreJSON(any: json).objectValue else {
            return nil
        }
        return result
    }

    private static func gunzip(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        var stream = z_stream()
        let initialization = inflateInit2_(
            &stream,
            15 + 32,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initialization == Z_OK else { return nil }
        defer { inflateEnd(&stream) }
        var output = Data()
        var buffer = [UInt8](repeating: 0, count: 8 * 1024)
        return data.withUnsafeBytes { rawBuffer -> Data? in
            guard let input = rawBuffer.bindMemory(to: Bytef.self).baseAddress else { return nil }
            stream.next_in = UnsafeMutablePointer(mutating: input)
            stream.avail_in = uInt(rawBuffer.count)
            var status = Z_OK
            var produced = 0
            repeat {
                produced = buffer.withUnsafeMutableBytes { outputBuffer in
                    stream.next_out = outputBuffer.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(outputBuffer.count)
                    status = inflate(&stream, Z_NO_FLUSH)
                    return outputBuffer.count - Int(stream.avail_out)
                }
                if produced > 0 {
                    output.append(buffer, count: produced)
                    if output.count > maxInflatedBytes { return nil }
                }
                if status == Z_STREAM_END { break }
                if status != Z_OK { return nil }
            } while stream.avail_in > 0 || produced > 0
            return status == Z_STREAM_END ? output : nil
        }
    }

    private static func decodeSettings(_ object: [String: CoScoreJSON]?) -> CoScoreS1Settings {
        guard let object else { return .init() }
        let names = object["doublesNames"]?.objectValue
        var settings = CoScoreS1Settings(
            doublesNames: CoScoreS1DoublesNames(
                redTopName: names?["redTopName"]?.stringValue,
                redBottomName: names?["redBottomName"]?.stringValue,
                blueTopName: names?["blueTopName"]?.stringValue,
                blueBottomName: names?["blueBottomName"]?.stringValue,
                redThirdName: names?["redThirdName"]?.stringValue,
                blueThirdName: names?["blueThirdName"]?.stringValue
            ),
            badmintonMode: object["badmintonMode"]?.stringValue,
            competitionFormat: object["competitionFormat"]?.stringValue,
            startedAt: Int64(object["startedAt"]?.intValue ?? 0),
            frozenAt: Int64(object["frozenAt"]?.intValue ?? 0),
            showMatchTime: object["showMatchTime"]?.boolValue ?? false,
            footballClock: object["footballClock"],
            footballInjuryHistory: (object["footballInjuryHistory"]?.arrayValue ?? []).compactMap(\.intValue)
        )
        if let raw = object["volleyballTimeouts"], let data = try? JSONEncoder().encode(raw),
           let events = try? JSONDecoder().decode([VolleyballTimeout].self, from: data) {
            let checked = VolleyballTimeouts(events).events
            settings.volleyballTimeouts = checked.isEmpty ? nil : checked
        }
        settings.openingTeam0CourtOrderSwapped = object["openingTeam0CourtOrderSwapped"]?.boolValue
        settings.openingTeam1CourtOrderSwapped = object["openingTeam1CourtOrderSwapped"]?.boolValue
        return settings
    }

    private static func decodeRallyState(
        _ object: [String: CoScoreJSON],
        spec: [String: CoScoreJSON],
        gameType: ScoreCore.GameType,
        settings: CoScoreS1Settings
    ) -> RallyMatchState? {
        let rules = decodeRallyRules(spec, gameType: gameType)
        let leftName = object["leftName"]?.stringValue ?? "Red"
        let rightName = object["rightName"]?.stringValue ?? "Blue"
        let opening = side(from: object["openingServerSide"]?.stringValue
            ?? object["openingServerSideRaw"]?.stringValue) ?? .left
        var state = RallyMatchEngine.initial(
            leftName: leftName,
            rightName: rightName,
            rules: rules,
            openingServer: opening,
            doubles: decodeDoubles(object["doubles"], gameType: gameType, settings: settings, openingServer: opening)
        )
        state.leftPoints = object["leftPoints"]?.intValue
            ?? object["leftScore"]?.intValue ?? 0
        state.rightPoints = object["rightPoints"]?.intValue
            ?? object["rightScore"]?.intValue ?? 0
        state.leftSets = object["leftSets"]?.intValue ?? 0
        state.rightSets = object["rightSets"]?.intValue ?? 0
        state.finished = object["finished"]?.boolValue ?? false
        state.sidesSwapped = object["sidesSwapped"]?.boolValue ?? false
        state.servingSide = side(from: object["servingSide"]?.stringValue) ?? state.openingServerSide
        state.firstServerInSet = side(from: object["firstServerInSet"]?.stringValue
            ?? object["firstServerInSetRaw"]?.stringValue) ?? state.openingServerSide
        state.openingServerSide = opening
        state.currentSetReplay = RallyCurrentSetReplay(
            baselineLeftPoints: state.leftPoints,
            baselineRightPoints: state.rightPoints,
            baselineServingSide: state.servingSide,
            baselineFirstServerInSet: state.firstServerInSet,
            baselineSidesSwapped: state.sidesSwapped,
            baselineDoubles: state.doubles
        )
        return state
    }

    private static func hydrateCourtActions(_ actions: [CoScoreJSON], state: inout RallyMatchState) {
        for action in actions where action["actionType"]?.stringValue == "TABLE_TENNIS_EVENT" {
            guard let time = action["timestamp"]?.intValue, let team = action["team"]?.stringValue,
                  let opcode = action["cardRecordOpCode"]?.stringValue ?? action["description"]?.stringValue else { continue }
            let side: MatchSide = team == "TEAM2" ? .right : .left
            let kind: PingPongAdministrativeActionType? = switch opcode {
            case "tt_timeout": .timeout
            case "tt_medical": .medicalTimeout
            case "tt_yellow": .yellowCard
            case "tt_red": .redCard
            case "tt_forfeit": .forfeit
            default: nil
            }
            if let kind {
                state.pingPongAdministrativeActions = (state.pingPongAdministrativeActions ?? []) +
                    [.init(type: kind, side: side, epochMilliseconds: Int64(time))]
                if kind == .forfeit { state.pingPongForfeitSide = side }
            } else if let kind = BadmintonMisconductKind(rawValue: opcode) {
                state.badmintonMisconductActions = (state.badmintonMisconductActions ?? []) +
                    [.init(kind: kind, side: side, epochMilliseconds: Int64(time))]
                if kind == .disqualify { state.pingPongForfeitSide = side }
            }
        }
    }

    private static func replayDoubles(_ timeline: [CoScoreJSON], from seed: RallyMatchState,
                                      matching expected: RallyMatchState) -> RallyMatchState? {
        guard !timeline.isEmpty, timeline.count <= 512 else { return nil }
        var state = seed
        for row in timeline {
            guard let raw = row["intent"], let kind = raw["kind"]?.stringValue, let timestamp = row["at"]?.intValue else { return nil }
            let wireSide = side(from: raw["side"]?.stringValue)
            let side = state.sidesSwapped ? wireSide?.opposite : wireSide
            let intent: RallyMatchIntent
            switch (kind, side) {
            case ("PointWon", .some(let side)) where (raw["points"]?.intValue ?? 1) == 1: intent = .pointWon(side)
            case ("AdjustPoints", .some(let side)):
                guard let delta = raw["delta"]?.intValue, (-100_000...100_000).contains(delta) else { return nil }
                intent = .adjustPoints(side: side, delta: delta)
            case ("ExchangeSides", _): intent = .exchangeSides
            case ("Finish", _): intent = .finish
            default: return nil
            }
            let step = RallyMatchReducer().reduce(state: state, intent: intent, at: Int64(timestamp))
            guard step.accepted else { return nil }
            state = step.state
        }
        guard state.leftSets == expected.leftSets, state.rightSets == expected.rightSets,
              state.leftPoints == expected.leftPoints, state.rightPoints == expected.rightPoints,
              state.sidesSwapped == expected.sidesSwapped, state.servingSide == expected.servingSide else { return nil }
        return state
    }

    private static func decodeLineState(
        _ object: [String: CoScoreJSON],
        spec: [String: CoScoreJSON],
        gameType: ScoreCore.GameType
    ) -> LineScoreState? {
        let rules: LineScoreRuleSet
        if gameType == .billiards {
            // HarmonyOS legacy billiards rooms store race-to target in
            // `winningScore` (number or decimal string). A new game omits it
            // and only clamps free counting.
            let rawTarget = spec["winningScore"]?.intValue
                ?? spec["winningScore"]?.stringValue.flatMap { Int($0) }
            if let target = rawTarget, (1...99).contains(target) {
                rules = LineScoreRuleSet(minimum: 0, maximum: target, winningScore: target)
            } else {
                rules = LineScoreRuleSet(minimum: 0, maximum: spec["maxScore"]?.intValue ?? 9_999)
            }
        } else {
            rules = LineScoreRuleSet(
                minimum: spec["minScore"]?.intValue ?? 0,
                maximum: spec["maxScore"]?.intValue ?? 9_999
            )
        }
        return LineScoreState(
            leftName: object["leftName"]?.stringValue ?? "Red",
            rightName: object["rightName"]?.stringValue ?? "Blue",
            rules: rules,
            leftScore: object["leftScore"]?.intValue ?? 0,
            rightScore: object["rightScore"]?.intValue ?? 0,
            sidesSwapped: object["sidesSwapped"]?.boolValue ?? false,
            finished: object["finished"]?.boolValue ?? false
        )
    }

    private static func decodeRallyRules(
        _ spec: [String: CoScoreJSON],
        gameType: ScoreCore.GameType
    ) -> RallyRuleSet {
        var rules = ScoreboardKernelRegistry.defaultRallyRules(for: gameType) ?? .badminton()
        rules.maxSets = spec["maxSets"]?.intValue ?? rules.maxSets
        rules.pointsToWinSet = spec["pointsToWinSet"]?.intValue ?? rules.pointsToWinSet
        if let cap = spec["pointCap"]?.intValue, cap < maxPointCap {
            rules.pointCap = cap
        } else if spec["pointCap"] != nil {
            rules.pointCap = nil
        }
        rules.winByTwo = spec["winByTwo"]?.boolValue ?? rules.winByTwo
        rules.finalSetPointsToWin = spec["finalSetPointsToWin"]?.intValue ?? rules.finalSetPointsToWin
        rules.decidingSetSideSwitchPoint = spec["decidingSetSideSwitchPoint"]?.intValue
            ?? rules.decidingSetSideSwitchPoint
        rules.pingPongServeEveryFive = spec["pingpongServeEvery5"]?.boolValue
        rules.sideSwitchEveryTotalPoints = spec["totalPointsSideSwitchInterval"]?.intValue
            ?? rules.sideSwitchEveryTotalPoints
        rules.finalSetSideSwitchEveryTotalPoints = spec["finalSetTotalPointsSideSwitchInterval"]?.intValue
            ?? rules.finalSetSideSwitchEveryTotalPoints
        rules.autoChangeSides = spec["autoChangeSides"]?.boolValue ?? rules.autoChangeSides
        if let raw = spec["servingModel"]?.stringValue {
            switch raw.uppercased() {
            case "PINGPONG_TWO_SERVES": rules.servingModel = .pingPongTwoServes
            case "CONCEDING_SIDE_SERVES": rules.servingModel = .concedingSideServes
            default: rules.servingModel = .scorerServes
            }
        }
        if let raw = spec["nextSetServerModel"]?.stringValue {
            rules.nextSetServerModel = raw.uppercased() == "ALTERNATE_FROM_OPENING" ? .alternateFromOpening : .scorerContinues
        }
        if let raw = spec["matchCompletionMode"]?.stringValue {
            rules.matchCompletionMode = raw.lowercased() == "play_all" ? .playAll : .bestOf
        }
        rules.finalSetPointCap = spec["finalSetPointCap"]?.intValue
        rules.finalSetWinByTwo = spec["finalSetWinByTwo"]?.boolValue
        if let raw = spec["useRallyScoring"]?.boolValue { rules.useRallyScoring = raw }
        if let raw = spec["sportProfile"]?.stringValue,
           let profile = RallySportProfile(rawValue: raw) {
            rules.sportProfile = profile
        }
        return rules
    }

    private static func decodeDoubles(
        _ value: CoScoreJSON?,
        gameType: ScoreCore.GameType,
        settings: CoScoreS1Settings,
        openingServer: MatchSide
    ) -> RallyDoublesState? {
        if let value, let data = try? JSONEncoder().encode(value),
           let decoded = try? JSONDecoder().decode(RallyDoublesState.self, from: data) {
            return decoded
        }
        guard gameType == .pingpongDoubles || gameType == .badmintonDoubles
            || gameType == .shuttlecock || gameType == .pickleballDoubles
            || gameType == .foosballDoubles else {
            return nil
        }
        let defaults = DefaultDoublesNames.placeholder
        let names = settings.doublesNames
        let slots = [
            resolved(names.redTopName, defaults[0]),
            resolved(names.blueTopName, defaults[2]),
            resolved(names.redBottomName, defaults[1]),
            resolved(names.blueBottomName, defaults[3])
        ]
        switch gameType {
        case .pingpongDoubles:
            return .pingPong(
                playerNames: slots,
                openingServerSlotIndex: openingServer == .left ? 0 : 1,
                openingReceiverSlotIndex: openingServer == .left ? 1 : 0
            )
        case .badmintonDoubles, .shuttlecock:
            let servingTeam0 = openingServer == .left
            let redSwapped = settings.openingTeam0CourtOrderSwapped ?? false
            let blueSwapped = settings.openingTeam1CourtOrderSwapped ?? false
            var doubles = RallyDoublesState.badminton(playerNames: slots, servingTeam0: servingTeam0)
            doubles.rotation = .badminton(.init(
                serverSlotIndex: badmintonPlayerAtServiceCourt(team0: servingTeam0, rightCourt: true,
                    team0CourtOrderSwapped: redSwapped, team1CourtOrderSwapped: blueSwapped),
                receiverSlotIndex: badmintonPlayerAtServiceCourt(team0: !servingTeam0, rightCourt: true,
                    team0CourtOrderSwapped: redSwapped, team1CourtOrderSwapped: blueSwapped),
                team0CourtOrderSwapped: redSwapped,
                team1CourtOrderSwapped: blueSwapped
            ))
            return doubles
        case .pickleballDoubles:
            return .pickleball(playerNames: slots, servingTeam0: openingServer == .left)
        case .foosballDoubles:
            return .foosball(playerNames: slots)
        default:
            return nil
        }
    }

    // MARK: Helpers

    private static func side(from raw: String?) -> MatchSide? {
        switch raw?.uppercased() {
        case "LEFT", "L": return .left
        case "RIGHT", "R": return .right
        default: return nil
        }
    }

    private static func wireServingModel(_ model: RallyServingModel) -> String {
        switch model {
        case .pingPongTwoServes: "PINGPONG_TWO_SERVES"
        case .concedingSideServes: "CONCEDING_SIDE_SERVES"
        case .scorerServes: "SCORER_SERVES"
        }
    }

    private static func wireNextSetServerModel(_ model: RallyNextSetServerModel) -> String {
        model == .alternateFromOpening ? "ALTERNATE_FROM_OPENING" : "WINNER_SERVES"
    }


    private static func resolved(_ value: String?, _ fallback: String) -> String {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? fallback : trimmed
    }


    private static func jsonValue<T: Encodable>(_ value: T) -> CoScoreJSON? {
        guard let data = try? JSONEncoder().encode(value),
              let object = try? JSONSerialization.jsonObject(with: data) else { return nil }
        return CoScoreJSON(any: object)
    }

    private enum WireGameTypeMatcher {
        static func matches(_ decoded: ScoreCore.GameType?, expected: ScoreCore.GameType) -> Bool {
            guard let decoded else { return false }
            return decoded == expected
        }
    }

    private enum DefaultDoublesNames {
        static let placeholder = ["Red A", "Red B", "Blue A", "Blue B"]
    }
}

// MARK: - Display projection
//
// Mirrors Android `S1ProjectDisplay.kt` / `ProjectDualSideDisplay.kt`: logical
// team_0/team_1 stay stable, `team0ScreenSide` carries the swap, `sportState`
// carries current set / server / marker counts, and the same display frame is
// used for the local board and read-only screens.
@MainActor enum CoScoreS1Display {
    static let team0Color = "#EF4444"
    static let team1Color = "#3B82F6"

    static func participants(
        checkpoint: CoScoreS1Checkpoint,
        updatedAt: Int64
    ) -> [CoScoreJSON] {
        let display = displayState(checkpoint: checkpoint, updatedAt: updatedAt)
        let result = CoScoringRoomParticipants.encode(display, at: updatedAt)
        return result.isEmpty ? fallbackParticipants(checkpoint: checkpoint) : result
    }

    static func displayState(
        checkpoint: CoScoreS1Checkpoint,
        updatedAt: Int64
    ) -> ScoreboardDisplayState {
        let swapped = checkpoint.payload.sidesSwapped
        let names = checkpoint.names
        let snapshot = ScoreboardAppearanceSnapshot.current(
            styleID: ScoreboardStyleID(scoreCoreGameType: checkpoint.gameType)
        )
        var sport: [String: ScoreboardDisplayValue] = [
            "team0ScreenSide": .string(swapped ? "right" : "left")
        ]
        var leftScore = 0
        var rightScore = 0
        var leftSets: Int? = nil
        var rightSets: Int? = nil
        var players: [ScoreboardDisplayPlayer]? = nil
        var keyPoint: ScoreboardDisplayKeyPoint? = nil
        var rest: ScoreboardDisplayRest?

        switch checkpoint.payload {
        case .rally(let state):
            rest = VolleyballTimeouts(checkpoint.settings.volleyballTimeouts ?? [])
                .rest(game: checkpoint.gameType, state: state).map(ScoreboardDisplayRest.init)
            leftScore = state.leftPoints
            rightScore = state.rightPoints
            leftSets = state.leftSets
            rightSets = state.rightSets
            sport["currentSet"] = .integer(max(1, state.leftSets + state.rightSets + (state.finished ? 0 : 1)))
            sport["matchCompletionMode"] = .string(state.rules.matchCompletionMode.rawValue)
            sport["maxSets"] = .integer(state.rules.maxSets)
            sport["pointsToSet"] = .integer(state.rules.pointsToWinSet)
            sport["pointCap"] = .integer(state.rules.pointCap ?? 0)
            sport["winByTwo"] = .boolean(state.rules.winByTwo)
            sport["autoChangeSides"] = .boolean(state.rules.autoChangeSides)
            if let value = state.rules.decidingSetSideSwitchPoint {
                sport["decidingSetSideSwitchPoint"] = .integer(value)
            }
            if let value = state.rules.finalSetPointsToWin {
                sport["finalSetPointsToWin"] = .integer(value)
            }
            if let mode = checkpoint.settings.badmintonMode, !mode.isEmpty {
                sport["badmintonMode"] = .string(mode)
            }
            if let format = checkpoint.settings.competitionFormat, !format.isEmpty {
                sport["competitionFormat"] = .string(format)
            }
            let servingID: String? = {
                guard !state.finished else { return nil }
                // team ids are logical: team_0 = engine left, team_1 = engine right.
                switch state.servingSide {
                case .left: return "team_0"
                case .right: return "team_1"
                }
            }()
            if let servingID { sport["servingTeam"] = .string(servingID) }
            if let doubles = state.doubles {
                let court = doublesPlayers(doubles: doubles, sidesSwapped: swapped)
                players = court
                addDoublesSportKeys(&sport, doubles: doubles, players: court, swapped: swapped)
            }
            if let point = KeyPointResolver.rally(state: state) {
                let screenSide = swapped ? point.side.opposite : point.side
                keyPoint = .init(kind: keyKind(point.kind), side: screenSide.rawValue)
            }
            addPingPongMarkers(&sport, state: state)
            addBadmintonMarkers(&sport, state: state)
            if state.finished, let forfeit = state.pingPongForfeitSide {
                sport["forfeitWinnerId"] = .string(forfeit == .left ? "team_1" : "team_0")
            }
        case .line(let state):
            leftScore = state.leftScore
            rightScore = state.rightScore
            sport["currentSet"] = .integer(1)
            sport["matchCompletionMode"] = .string("best_of")
            sport["maxSets"] = .integer(1)
            sport["pointsToSet"] = .integer(0)
            sport["pointCap"] = .integer(0)
            sport["winByTwo"] = .boolean(false)
            sport["autoChangeSides"] = .boolean(false)
            if state.finished {
                sport["resultScoreLevel"] = .string("score")
            }
        }

        // Logical identity is stable: team_0 always carries the left side's
        // names/score. Visual placement is carried only by team0ScreenSide.
        let team0 = ScoreboardDisplayTeam(
            id: "team_0",
            name: names.left,
            score: leftScore,
            sets: leftSets,
            games: nil,
            color: team0Color,
            order: 0
        )
        let team1 = ScoreboardDisplayTeam(
            id: "team_1",
            name: names.right,
            score: rightScore,
            sets: rightSets,
            games: nil,
            color: team1Color,
            order: 1
        )
        let teams = [team0, team1]
        let layout = ScoreboardDisplayLayoutKind.resolve(
            gameID: checkpoint.gameType.rawValue,
            requested: checkpoint.gameType.rawValue.contains("doubles") ? .doublesCourt : nil
        )
        let winnerID: String? = {
            guard checkpoint.payload.finished else { return nil }
            if case .rally(let state) = checkpoint.payload, let forfeit = state.pingPongForfeitSide {
                return forfeit == .left ? "team_1" : "team_0"
            }
            let leftResult = leftSets ?? leftScore
            let rightResult = rightSets ?? rightScore
            guard leftResult != rightResult else { return "draw" }
            return leftResult > rightResult ? "team_0" : "team_1"
        }()
        var result: ScoreboardDisplayResult? = nil
        if checkpoint.payload.finished {
            result = .init(
                ended: true,
                winnerID: winnerID,
                finalScores: [
                    "team_0": .init(score: leftScore, sets: leftSets ?? 0, games: 0),
                    "team_1": .init(score: rightScore, sets: rightSets ?? 0, games: 0)
                ]
            )
        }
        var appearance = ScoreboardDisplayAppearance(snapshot: snapshot)
        if VolleyballTimeouts.supports(checkpoint.gameType), let style = appearance.style {
            // Room snapshots bypass LocalScoreboardSyncCoordinator's visual panel mapping.
            let projected = style.projected(team0OnRight: swapped)
            appearance.style = projected
            appearance.leftPanelHex = projected.panelColor(slot: "side_left") ?? appearance.leftPanelHex
            appearance.rightPanelHex = projected.panelColor(slot: "side_right") ?? appearance.rightPanelHex
            appearance.leftScoreHex = projected.renderColor("mainScore", slot: "side_left") ?? appearance.leftScoreHex
            appearance.rightScoreHex = projected.renderColor("mainScore", slot: "side_right") ?? appearance.rightScoreHex
        }
        let clock = footballDisplayClock(checkpoint.settings.footballClock, isFiveAside: checkpoint.gameType == .football5v5)
        if let clock, let half = clock.footballHalf {
            sport["clockStage"] = .integer(half)
        }
        return ScoreboardDisplayState(
            gameType: checkpoint.gameType.rawValue,
            orientation: .landscape,
            layoutKind: layout,
            teams: teams,
            matchTitle: nil,
            players: players,
            sportState: sport,
            appearance: appearance,
            result: result,
            updatedAt: UInt64(max(0, updatedAt)),
            keyPoint: keyPoint,
            clock: clock,
            rest: rest
        )
    }

    /// Android `S1ProjectDisplay` reads `settings.footballClock` into the
    /// display match clock. Keep the same wire shape so a read-only phone or
    /// Android TV shows the half/stoppage state without a second protocol.
    private static func footballDisplayClock(_ value: CoScoreJSON?, isFiveAside: Bool) -> ScoreboardDisplayClock? {
        guard let object = value?.objectValue else { return nil }
        let half = object["currentHalf"]?.intValue ?? 1
        guard (1...4).contains(half) else { return nil }
        let halfLength = half > 2
            ? object["extraTimeHalfLengthSeconds"]?.intValue ?? 15 * 60
            : object["halfLengthSeconds"]?.intValue ?? (isFiveAside ? 20 : 45) * 60
        guard (1...86400).contains(halfLength) else { return nil }
        let elapsed = min(172800, max(0, object["elapsedSeconds"]?.intValue ?? 0))
        let fraction = isFiveAside ? min(999, max(0, object["elapsedSubsecondMilliseconds"]?.intValue ?? 0)) : 0
        let running = object["running"]?.boolValue ?? false
        let anchor = object["snapshotAtEpochMs"]?.intValue ?? 0
        let injurySeconds: Int = {
            switch half {
            case 1: object["firstHalfInjurySeconds"]?.intValue ?? 0
            case 2: object["secondHalfInjurySeconds"]?.intValue ?? 0
            case 3: object["extraTimeFirstHalfInjurySeconds"]?.intValue ?? 0
            case 4: object["extraTimeSecondHalfInjurySeconds"]?.intValue ?? 0
            default: 0
            }
        }()
        return ScoreboardDisplayClock(
            elapsedMilliseconds: Int64(elapsed) * 1_000 + Int64(fraction),
            isRunning: running,
            anchorWallClockMilliseconds: Int64(anchor),
            footballHalf: half,
            footballHalfLengthMs: Int64(halfLength) * 1_000,
            footballInjuryTargetMs: Int64(min(86400, max(0, injurySeconds))) * 1_000
        )
    }

    /// Keep participant IDs in roster order. The slot describes the visible row on the current end.
    static func doublesPlayers(
        doubles: RallyDoublesState, sidesSwapped: Bool, includeTeamColors: Bool = true,
        mirrorsPickleballRightCourt: Bool = true
    ) -> [ScoreboardDisplayPlayer] {
        let left = RallyDoublesDisplayState.resolve(
            doubles: doubles, logicalSide: .left, screenSide: sidesSwapped ? .right : .left,
            mirrorsPickleballRightCourt: mirrorsPickleballRightCourt
        )
        let right = RallyDoublesDisplayState.resolve(
            doubles: doubles, logicalSide: .right, screenSide: sidesSwapped ? .left : .right,
            mirrorsPickleballRightCourt: mirrorsPickleballRightCourt
        )
        let hasServer: Bool
        if case .foosball = doubles.rotation { hasServer = false } else { hasServer = true }
        return doubles.playerNames.prefix(4).enumerated().map { index, name in
            let team0 = index.isMultiple(of: 2)
            let display = team0 ? left : right
            return ScoreboardDisplayPlayer(
                id: "player_\(index)",
                name: name,
                teamID: team0 ? "team_0" : "team_1",
                slot: index == display.topPlayerIndex ? "top" : "bottom",
                order: index,
                color: includeTeamColors ? (team0 ? team0Color : team1Color) : nil,
                isServer: hasServer && index == doubles.serverSlotIndex
            )
        }
    }

    private static func addDoublesSportKeys(
        _ sport: inout [String: ScoreboardDisplayValue],
        doubles: RallyDoublesState,
        players: [ScoreboardDisplayPlayer],
        swapped: Bool
    ) {
        switch doubles.rotation {
        case .badminton(let rotation):
            sport["serverSlotIndex"] = .integer(rotation.serverSlotIndex)
            sport["receiverSlotIndex"] = .integer(rotation.receiverSlotIndex)
            sport["team0CourtOrderSwapped"] = .boolean(rotation.team0CourtOrderSwapped)
            sport["team1CourtOrderSwapped"] = .boolean(rotation.team1CourtOrderSwapped)
            // Older displays use the four visual labels instead of the players array.
            let leftID = swapped ? "team_1" : "team_0"
            for player in players {
                let side = player.teamID == leftID ? "Left" : "Right"
                let row = player.slot == "top" ? "Top" : "Bottom"
                sport["doubles\(side)\(row)Name"] = .string(player.name)
                if player.isServer == true {
                    sport["serverVisualSlot"] = .string("\(side)_\(row)".lowercased())
                }
            }
        case .pingPong(let rotation):
            sport["serverSlotIndex"] = .integer(rotation.serverSlotIndex)
            sport["receiverSlotIndex"] = .integer(rotation.receiverSlotIndex)
        case .pickleball(let rotation):
            sport["serverSlotIndex"] = .integer(rotation.serverSlotIndex)
            sport["receiverSlotIndex"] = .integer(rotation.receiverSlotIndex)
        case .foosball:
            break
        }
    }

    private static func addPingPongMarkers(
        _ sport: inout [String: ScoreboardDisplayValue],
        state: RallyMatchState
    ) {
        guard state.rules.sportProfile != .badminton else { return }
        for (index, side) in [MatchSide.left, .right].enumerated() {
            let status = state.pingPongAdministrativeStatus(for: side)
            sport["tableTennisTeam\(index)TimeoutUsed"] = .boolean(status.timeoutUsed)
            sport["tableTennisTeam\(index)Yellow"] = .boolean(status.hasYellowCard)
            sport["tableTennisTeam\(index)RedCount"] = .integer(status.redCardCount)
        }
    }

    private static func addBadmintonMarkers(
        _ sport: inout [String: ScoreboardDisplayValue],
        state: RallyMatchState
    ) {
        guard state.rules.sportProfile == .badminton else { return }
        for (index, side) in [MatchSide.left, .right].enumerated() {
            let status = state.badmintonMisconductStatus(for: side)
            sport["badmintonTeam\(index)YellowCount"] = .integer(status.yellowCount)
            sport["badmintonTeam\(index)RedCount"] = .integer(status.redCount)
            sport["badmintonTeam\(index)Disqualified"] = .boolean(status.disqualified)
        }
    }


    private static func keyKind(_ kind: KeyPointKind) -> String {
        switch kind {
        case .game: "game"
        case .set: "set"
        case .match: "match"
        }
    }

    private static func fallbackParticipants(checkpoint: CoScoreS1Checkpoint) -> [CoScoreJSON] {
        let names = checkpoint.names
        return [
            .object([
                "id": .string("team_0"), "type": .string("team"), "name": .string(names.left),
                "color": .string(team0Color), "score": .number(0), "order": .number(0),
                "metadata": .object([:])
            ]),
            .object([
                "id": .string("team_1"), "type": .string("team"), "name": .string(names.right),
                "color": .string(team1Color), "score": .number(0), "order": .number(1),
                "metadata": .object([:])
            ])
        ]
    }
}

// MARK: - Native checkpoint builders
//
// These helpers are shared by the host "start project" path and the tests so
// the initial snapshot always carries the original setup (names, rules,
// serving side, doubles lineup and football half length), never a blank 0:0
// board.

@MainActor enum CoScoreS1CheckpointFactory {
    static func checkpoint(
        gameType: ScoreCore.GameType,
        setup: SportsSetupResult,
        now: Int64 = Int64(Date().timeIntervalSince1970 * 1_000)
    ) -> CoScoreS1Checkpoint? {
        let resolved = effectiveGameType(gameType, setup: setup)
        switch CoScoreS1ProjectCatalog.kind(for: resolved) {
        case .rally: return rally(from: setup, gameType: resolved, now: now)
        case .line: return line(from: setup, gameType: resolved, now: now)
        case nil: return nil
        }
    }

    /// The sport picker presents one badminton/table-tennis card; the setup
    /// dialog owns the singles/doubles choice (`isSingles == false`). Persist
    /// the concrete doubles game type so the native reducer/doubles rotation
    /// and the cross-device checkpoint agree.
    static func effectiveGameType(
        _ gameType: ScoreCore.GameType,
        setup: SportsSetupResult
    ) -> ScoreCore.GameType {
        guard setup.isSingles == false else { return gameType }
        switch gameType {
        case .badminton: return .badmintonDoubles
        case .pingpong: return .pingpongDoubles
        default: return gameType
        }
    }

    static func rally(
        from setup: SportsSetupResult,
        gameType: ScoreCore.GameType,
        now: Int64 = Int64(Date().timeIntervalSince1970 * 1_000)
    ) -> CoScoreS1Checkpoint? {
        guard CoScoreS1ProjectCatalog.rallyGameTypes.contains(gameType) else { return nil }
        let opening = setup.servingSide == MatchSide.right.rawValue ? MatchSide.right : .left
        let names = resolvedNames(from: setup, gameType: gameType)
        let rules = rallyRules(from: setup, gameType: gameType)
        let doubles = doublesState(from: setup, gameType: gameType, openingServer: opening)
        let players = doublesParticipants(setup)
        let competitionPlayers: [String]? = {
            if gameType == .beachVolleyball { return setup.beachVolleyballPlayerNames }
            if gameType == .shuttlecock, setup.competitionFormat == .team { return setup.playerNames }
            return nil
        }()
        let initial = RallyMatchEngine.initial(
            leftName: names.left,
            rightName: names.right,
            rules: rules,
            openingServer: opening,
            doubles: doubles,
            competitionFormat: setup.competitionFormat,
            competitionPlayerNames: competitionPlayers
        )
        let state = setup.doublesOpeningCourt.map { $0.applying(to: initial) } ?? initial
        let settings = CoScoreS1Settings(
            doublesNames: doublesNames(from: players),
            badmintonMode: gameType == .badmintonDoubles ? "doubles" : nil,
            competitionFormat: setup.competitionFormat?.rawValue,
            startedAt: now,
            showMatchTime: setup.showMatchTime ?? false
        )
        return CoScoreS1Checkpoint(
            gameType: gameType,
            kind: .rally,
            payload: .rally(state: state),
            settings: settings
        )
    }

    static func line(
        from setup: SportsSetupResult,
        gameType: ScoreCore.GameType,
        now: Int64 = Int64(Date().timeIntervalSince1970 * 1_000)
    ) -> CoScoreS1Checkpoint? {
        guard CoScoreS1ProjectCatalog.lineGameTypes.contains(gameType) else { return nil }
        let names = resolvedNames(from: setup, gameType: gameType)
        let rules = gameType == .simpleScore ? LineScoreRuleSet.freeCounter : LineScoreRuleSet.nonNegative
        let state = LineScoreState(leftName: names.left, rightName: names.right, rules: rules)
        var settings = CoScoreS1Settings(
            startedAt: now,
            showMatchTime: setup.showMatchTime ?? false
        )
        if gameType == .football || gameType == .football5v5 {
            let halfLength = setup.footballHalfLengthSeconds ?? (gameType == .football5v5 ? 20 * 60 : 45 * 60)
            settings.footballClock = footballClockCheckpoint(
                halfLengthSeconds: halfLength,
                isFiveAside: gameType == .football5v5,
                now: now
            )
        }
        return CoScoreS1Checkpoint(
            gameType: gameType,
            kind: .line,
            payload: .line(state: state),
            settings: settings
        )
    }

    static func footballClockCheckpoint(
        halfLengthSeconds: Int,
        isFiveAside: Bool,
        now: Int64
    ) -> CoScoreJSON {
        .object([
            "version": .number(2),
            "currentHalf": .number(1),
            "halfLengthSeconds": .number(Double(halfLengthSeconds)),
            "extraTimeHalfLengthSeconds": .number(Double(isFiveAside ? 0 : 15 * 60)),
            "elapsedSeconds": .number(0),
            "running": .bool(!isFiveAside),
            "snapshotAtEpochMs": .number(Double(now)),
            "firstHalfInjurySeconds": .number(0),
            "secondHalfInjurySeconds": .number(0),
            "extraTimeFirstHalfInjurySeconds": .number(0),
            "extraTimeSecondHalfInjurySeconds": .number(0)
        ])
    }

    static func doublesNames(from participants: [SessionParticipant]) -> CoScoreS1DoublesNames {
        let map = Dictionary(uniqueKeysWithValues: participants.map { ($0.id, $0.name) })
        return CoScoreS1DoublesNames(
            redTopName: map["left-top"],
            redBottomName: map["left-bottom"],
            blueTopName: map["right-top"],
            blueBottomName: map["right-bottom"]
        )
    }

    static func doublesState(
        from setup: SportsSetupResult,
        gameType: ScoreCore.GameType,
        openingServer: MatchSide
    ) -> RallyDoublesState? {
        guard gameType == .badmintonDoubles || gameType == .pingpongDoubles
            || gameType == .pickleballDoubles || gameType == .shuttlecock else {
            return nil
        }
        let players = doublesParticipants(setup)
        let names = [
            players.first(where: { $0.id == "left-top" })?.name ?? "Red A",
            players.first(where: { $0.id == "right-top" })?.name ?? "Blue A",
            players.first(where: { $0.id == "left-bottom" })?.name ?? "Red B",
            players.first(where: { $0.id == "right-bottom" })?.name ?? "Blue B"
        ]
        switch gameType {
        case .pingpongDoubles:
            return .pingPong(
                playerNames: names,
                openingServerSlotIndex: openingServer == .left ? 0 : 1,
                openingReceiverSlotIndex: openingServer == .left ? 1 : 0
            )
        case .badmintonDoubles, .shuttlecock:
            return .badminton(playerNames: names, servingTeam0: openingServer == .left)
        case .pickleballDoubles:
            return .pickleball(playerNames: names, servingTeam0: openingServer == .left)
        default:
            return nil
        }
    }

    static func doublesParticipants(_ setup: SportsSetupResult?) -> [SessionParticipant] {
        let defaults = [
            NSLocalizedString("doubles_red_a", value: "Red A", comment: ""),
            NSLocalizedString("doubles_red_b", value: "Red B", comment: ""),
            NSLocalizedString("doubles_blue_a", value: "Blue A", comment: ""),
            NSLocalizedString("doubles_blue_b", value: "Blue B", comment: "")
        ]
        let names = [
            setup?.team1Player1Name,
            setup?.team1Player2Name,
            setup?.team2Player1Name,
            setup?.team2Player2Name
        ].enumerated().map { index, name in
            let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? defaults[index] : trimmed
        }
        return [
            .init(id: "left-top", name: names[0], role: "player"),
            .init(id: "left-bottom", name: names[1], role: "player"),
            .init(id: "right-top", name: names[2], role: "player"),
            .init(id: "right-bottom", name: names[3], role: "player")
        ]
    }

    private static func resolvedNames(
        from setup: SportsSetupResult,
        gameType: ScoreCore.GameType
    ) -> (left: String, right: String) {
        let appGameType = CoScoreS1AppGameTypeBridge.appGameType(for: gameType) ?? .simpleScore
        let defaults = DefaultParticipantNames.resolve(for: appGameType)
        let left = setup.team1Name.trimmingCharacters(in: .whitespacesAndNewlines)
        let right = setup.team2Name.trimmingCharacters(in: .whitespacesAndNewlines)
        return (
            left.isEmpty ? defaults.left : left,
            right.isEmpty ? defaults.right : right
        )
    }

    private static func rallyRules(from setup: SportsSetupResult, gameType: ScoreCore.GameType) -> RallyRuleSet {
        switch gameType {
        case .badminton, .badmintonDoubles:
            return setup.badmintonRules
        case .pingpong, .pingpongDoubles:
            return setup.pingPongRules
        case .volleyball:
            var rules = RallyRuleSet.volleyball(maxSets: setup.maxSets ?? 5)
            rules.autoChangeSides = setup.autoChangeSides ?? true
            return rules
        case .airVolleyball:
            var rules = RallyRuleSet.airVolleyball(maxSets: setup.maxSets ?? 3)
            rules.autoChangeSides = setup.autoChangeSides ?? true
            return rules
        case .beachVolleyball:
            return setup.beachVolleyballRules
        case .shuttlecock:
            return setup.shuttlecockRules
        case .squash:
            return setup.squashRules
        default:
            return ScoreboardKernelRegistry.defaultRallyRules(for: gameType) ?? .badminton()
        }
    }
}
