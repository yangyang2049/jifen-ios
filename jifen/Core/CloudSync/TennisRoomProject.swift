import Foundation
import ScoreCore

/// Android stores scores in screen order. ScoreCore stores team identity and rotates the screen separately.
nonisolated enum RoomCourtGeometry {
    static func convert(_ state: [String: CoScoreJSON]) -> [String: CoScoreJSON] {
        guard state["sidesSwapped"]?.boolValue == true else { return state }
        var result = state
        for suffix in ["Name", "Score", "Points", "Games", "Sets"] {
            result["left" + suffix] = state["right" + suffix]
            result["right" + suffix] = state["left" + suffix]
        }
        for key in ["servingSide", "firstServerInSet"] {
            if let side = state[key]?.stringValue?.uppercased(), ["LEFT", "RIGHT"].contains(side) {
                result[key] = .string(side == "LEFT" ? "RIGHT" : "LEFT")
            }
        }
        return result
    }
}

@MainActor
final class TennisRoomProject: NativeRoomProjectAdapter {
    static let codec = "s1.tennis.v1"
    nonisolated static let types: Set<ScoreCore.GameType> = [.tennis, .tennisDoubles, .softTennis, .padel]
    let sport: ScoreCore.GameType
    var gameType: String { sport.rawValue }
    init?(_ gameType: String) {
        guard let sport = ScoreCore.GameType(rawValue: gameType), Self.types.contains(sport) else { return nil }
        self.sport = sport
    }

    func initial(setup: SportsSetupResult) -> CoScoreProjectState {
        let rules = sport == .padel ? setup.padelRules : sport == .softTennis ? setup.softTennisRules : setup.tennisRules
        let opening: MatchSide = setup.servingSide == MatchSide.right.rawValue ? .right : .left
        let isDoubles: Bool = sport == .tennisDoubles
            || sport == .padel
            || (sport == .softTennis && setup.isSingles == false)
        let names: [String]? = isDoubles ? [
            setup.team1Player1Name ?? "", setup.team2Player1Name ?? "",
            setup.team1Player2Name ?? "", setup.team2Player2Name ?? ""
        ] : nil
        let defaults = DefaultParticipantNames.resolve(for: GameType(scoreCoreGameType: sport) ?? .tennis, isSingles: names == nil)
        var state = TennisMatchState(leftName: resolvedScoreboardSetupName(setup.team1Name, fallback: defaults.left),
            rightName: resolvedScoreboardSetupName(setup.team2Name, fallback: defaults.right), rules: rules,
            openingServer: opening, doublesPlayerNames: names,
            team0FirstReceiverSlotIndex: setup.team0FirstReceiverSlotIndex,
            team1FirstReceiverSlotIndex: setup.team1FirstReceiverSlotIndex)
        if names != nil {
            state.leftName = state.doublesTeamDisplayName(for: .left)
            state.rightName = state.doublesTeamDisplayName(for: .right)
        }
        return boardSeed(state: state, completedSets: [])
    }

    func boardSeed(state: TennisMatchState, completedSets: [VoiceSetScore]) -> CoScoreProjectState {
        let rules = state.rules
        let names = state.doublesPlayerNames
        let deuce = sport == .padel ? rules.padelDeuceMode.rawValue : rules.usesNoAdScoring ? "no_ad" : "advantage"
        let spec: [String: CoScoreJSON] = [
            "maxSets": number(rules.maxSets), "gamesPerSet": number(rules.gamesPerSet),
            "setScoringMode": .string(rules.setScoringMode.rawValue), "matchCompletionMode": .string(rules.matchCompletionMode.rawValue),
            "tieBreakPoints": number(rules.tieBreakPoints), "tennisDeuceMode": .string(deuce),
            "showServingIndicator": .bool(true), "serveRotationCycle": number(names != nil || sport == .padel ? 4 : 2),
            "team0FirstReceiverSlotIndex": number(state.team0FirstReceiverSlotIndex ?? 0),
            "team1FirstReceiverSlotIndex": number(state.team1FirstReceiverSlotIndex ?? 1),
            "autoChangeSides": .bool(rules.autoChangeSides), "ruleProfile": .string(rules.familyProfile.rawValue),
            "softTennisMatchGames": number(rules.softTennisMatchGames ?? 7)
        ]
        let root: [String: CoScoreJSON] = ["schema": number(1), "reducerType": .string("s1/tennis"),
            "ruleFamily": .string("S1_DUAL_SIDE_SCORE"), "gameType": .string(gameType), "spec": .object(spec),
            "version": number(0), "sessionId": .string(Self.codec), "participants": .array([])]
        return encode(state, sets: completedSets, root: root)
    }

    func accepts(_ project: CoScoreProjectState) -> Bool { decode(project) != nil }

    func decode(_ project: CoScoreProjectState) -> TennisMatchState? {
        guard project.codec == Self.codec, let root = project.payload.objectValue,
              root["schema"]?.intValue == 1, root["reducerType"]?.stringValue == "s1/tennis",
              root["gameType"]?.stringValue == gameType,
              let raw = root["state"]?.objectValue, let spec = root["spec"]?.objectValue,
              let family = TennisFamilyRuleProfile(rawValue: spec["ruleProfile"]?.stringValue ?? "tennis"),
              family == (sport == .softTennis ? .softTennis : sport == .padel ? .padel : .tennis),
              let maxSets = spec["maxSets"]?.intValue, let tiebreak = spec["tieBreakPoints"]?.intValue,
              let deuce = spec["tennisDeuceMode"]?.stringValue else { return nil }
        let rules = TennisRuleSet(maxSets: maxSets, tieBreakPoints: tiebreak, gamesPerSet: spec["gamesPerSet"]?.intValue ?? 6,
            setScoringMode: TennisSetScoringMode(rawValue: spec["setScoringMode"]?.stringValue ?? "") ?? .regular,
            matchCompletionMode: MatchCompletionMode(rawValue: spec["matchCompletionMode"]?.stringValue ?? "") ?? .bestOf,
            usesNoAdScoring: deuce == "no_ad" || deuce == "golden_point", autoChangeSides: spec["autoChangeSides"]?.boolValue ?? true,
            familyProfile: family, padelDeuceMode: PadelDeuceMode(rawValue: deuce) ?? .advantage,
            softTennisMatchGames: spec["softTennisMatchGames"]?.intValue)
        let logical = RoomCourtGeometry.convert(raw)
        guard let leftName = logical["leftName"]?.stringValue, let rightName = logical["rightName"]?.stringValue,
              let lp = logical["leftScore"]?.intValue, let rp = logical["rightScore"]?.intValue,
              let lg = logical["leftGames"]?.intValue, let rg = logical["rightGames"]?.intValue,
              let ls = logical["leftSets"]?.intValue, let rs = logical["rightSets"]?.intValue else { return nil }
        func side(_ key: String) -> MatchSide? { logical[key]?.stringValue.flatMap { MatchSide(rawValue: $0.lowercased()) } }
        let names = root["doublesNames"]?.objectValue
        let hasDoubles = sport == .tennisDoubles || sport == .padel || names != nil
        let playerNames = hasDoubles ? ["redTop","blueTop","redBottom","blueBottom"].map { names?[$0]?.stringValue ?? "" } : nil
        var state = TennisMatchState(leftName: leftName, rightName: rightName, rules: rules,
            openingServer: side("openingServerSide") ?? .left, doublesPlayerNames: playerNames)
        state.isTieBreak = logical["isTieBreak"]?.boolValue ?? (lg == 6 && rg == 6)
        if state.isTieBreak || family == .softTennis {
            guard (0...100_000).contains(lp), (0...100_000).contains(rp) else { return nil }
            state.leftPoints = lp; state.rightPoints = rp
        } else {
            let values = [0, 15, 30, 40, 45]
            guard let left = values.firstIndex(of: lp), let right = values.firstIndex(of: rp) else { return nil }
            state.leftPoints = left; state.rightPoints = right
        }
        state.leftGames = lg; state.rightGames = rg
        state.leftSets = ls; state.rightSets = rs
        state.servingSide = side("servingSide") ?? state.openingServerSide
        state.firstServerInSet = side("firstServerInSet") ?? state.openingServerSide
        state.doublesFirstServerSlotInSet = logical["firstServerNumberInSet"]?.intValue
        state.starPointReturnedAdvantages = logical["starPointReturnedAdvantages"]?.intValue ?? 0
        state.sidesSwapped = raw["sidesSwapped"]?.boolValue ?? false
        state.finished = raw["finished"]?.boolValue ?? false
        if playerNames != nil {
            let team0First = logical["team0FirstReceiverSlotIndex"]?.intValue ?? spec["team0FirstReceiverSlotIndex"]?.intValue
            let team1First = logical["team1FirstReceiverSlotIndex"]?.intValue ?? spec["team1FirstReceiverSlotIndex"]?.intValue
            state.team0FirstReceiverSlotIndex = TennisDoublesServing.normalizedReceiverSlot(team0First, team: .left)
            state.team1FirstReceiverSlotIndex = TennisDoublesServing.normalizedReceiverSlot(team1First, team: .right)
        }
        return state
    }

    private func number(_ value: Int) -> CoScoreJSON { .number(Double(value)) }
    func sets(_ project: CoScoreProjectState) -> [VoiceSetScore] {
        let swapped = project.payload.objectValue?["state"]?.objectValue?["sidesSwapped"]?.boolValue == true
        return (project.payload.objectValue?["completedSets"]?.arrayValue ?? []).compactMap {
            guard let pair = $0.arrayValue, pair.count == 2, let a = pair[0].intValue, let b = pair[1].intValue else { return nil }
            return .init(leftGames: swapped ? b : a, rightGames: swapped ? a : b)
        }
    }

    private func encode(_ s: TennisMatchState, sets: [VoiceSetScore], root: [String: CoScoreJSON]) -> CoScoreProjectState {
        var result = root
        let pointValues = [0, 15, 30, 40, 45]
        func score(_ points: Int) -> CoScoreJSON {
            if s.isTieBreak || s.rules.familyProfile == .softTennis { return number(points) }
            return number(pointValues[min(4, max(0, points))])
        }
        var st: [String: CoScoreJSON] = ["leftName": .string(s.leftName), "rightName": .string(s.rightName),
            "leftGames": number(s.leftGames), "rightGames": number(s.rightGames), "leftScore": score(s.leftPoints),
            "rightScore": score(s.rightPoints), "leftSets": number(s.leftSets), "rightSets": number(s.rightSets),
            "servingSide": .string(s.servingSide.rawValue.uppercased()), "finished": .bool(s.finished),
            "sidesSwapped": .bool(s.sidesSwapped), "isTieBreak": .bool(s.isTieBreak),
            "firstServerInSet": .string(s.firstServerInSet.rawValue.uppercased()),
            "firstServerNumberInSet": number(s.doublesFirstServerSlotInSet ?? (s.firstServerInSet == .left ? 0 : 1)),
            "team0FirstReceiverSlotIndex": number(TennisDoublesServing.normalizedReceiverSlot(s.team0FirstReceiverSlotIndex, team: .left)),
            "team1FirstReceiverSlotIndex": number(TennisDoublesServing.normalizedReceiverSlot(s.team1FirstReceiverSlotIndex, team: .right)),
            "openingServerSide": .string(s.openingServerSide.rawValue.uppercased()),
            "openingServerNumber": number(s.openingServerSide == .left ? 0 : 1),
            "starPointReturnedAdvantages": number(s.starPointReturnedAdvantages ?? 0)]
        let previous = root["state"]?.objectValue
        let tieBreakHadPoints = previous?["tiebreakPlayed"]?.boolValue == true
        st["tiebreakPlayed"] = .bool(s.isTieBreak
            ? (tieBreakHadPoints || s.leftPoints > 0 || s.rightPoints > 0)
            : (s.finished && previous?["isTieBreak"]?.boolValue == true))
        let state = CoScoreJSON.object(RoomCourtGeometry.convert(st))
        result["state"] = state; result["replaySeedState"] = state; result["intentTimeline"] = .array([])
        result["status"] = .string(s.finished ? "FINISHED" : "LIVE")
        result["completedSets"] = .array(sets.map { let pair = s.sidesSwapped ? $0.swapped() : $0
            return .array([number(pair.leftGames), number(pair.rightGames)]) })
        if let n = s.doublesPlayerNames, n.count == 4 {
            result["doublesNames"] = .object(["redTop": .string(n[0]), "blueTop": .string(n[1]),
                "redBottom": .string(n[2]), "blueBottom": .string(n[3])])
        }
        return .init(codec: Self.codec, payload: .object(result))
    }

    func apply(_ intent: TennisMatchIntent, at time: Int64, to project: CoScoreProjectState) -> CoScoreProjectState? {
        guard let state = decode(project), var root = project.payload.objectValue else { return nil }
        if case .setOfficialBreakState = intent { return nil }
        let result = TennisMatchReducer().reduce(state: state, intent: intent, at: time)
        guard result.accepted, result.state != state else { return nil }
        var completed = sets(project)
        for event in result.events {
            switch event {
            case .setCompleted(_, _, let left, let right, _, _): completed.append(.init(leftGames: left, rightGames: right))
            case .matchReset: completed.removeAll(); root["state"] = nil
            default: break
            }
        }
        root["version"] = number((root["version"]?.intValue ?? 0) + 1)
        return encode(result.state, sets: completed, root: root)
    }

    func display(_ project: CoScoreProjectState) -> ScoreboardDisplayState? {
        guard let s = decode(project) else { return nil }
        let left: MatchSide = s.sidesSwapped ? .right : .left
        let names = s.doublesPlayerNames
        let serverSlot = TennisDoublesServing.currentServerSlot(in: s)
        let players = names?.enumerated().map { index, name in
            let slot = index < 2 ? "top" : "bottom"
            let team = index.isMultiple(of: 2) ? "team_0" : "team_1"
            return ScoreboardDisplayPlayer(id: "\(team)_\(slot)", name: name, teamID: team,
                slot: slot, order: index, isServer: serverSlot == index)
        }
        var sportState: [String: ScoreboardDisplayValue] = [
            "leftDisplayScore": .string(s.scoreDisplay(for: left)),
            "rightDisplayScore": .string(s.scoreDisplay(for: left.opposite)),
            "team0ScreenSide": .string(s.sidesSwapped ? "right" : "left"),
            "servingTeam": .string(s.servingSide == .left ? "team_0" : "team_1"),
            "competitionFormat": .string(names == nil ? "singles" : "doubles")
        ]
        if names != nil, let serverSlot, let receiverSlot = TennisDoublesServing.currentReceiverSlot(in: s) {
            sportState["serverSlotIndex"] = .integer(serverSlot)
            sportState["receiverSlotIndex"] = .integer(receiverSlot)
            sportState["doublesRotationVersion"] = .integer(2)
        }
        return ScoreboardDisplayState(gameType: gameType, orientation: .landscape, layoutKind: .resolve(gameID: gameType), teams: [
            .init(id: "team_0", name: s.leftName, score: s.leftPoints, sets: s.leftSets, games: s.leftGames, color: CoScoreS1Display.team0Color, order: 0),
            .init(id: "team_1", name: s.rightName, score: s.rightPoints, sets: s.rightSets, games: s.rightGames, color: CoScoreS1Display.team1Color, order: 1)
        ], players: players, sportState: sportState,
            appearance: .init(snapshot: ScoreboardAppearanceSnapshot.current()), updatedAt: UInt64(Date().timeIntervalSince1970 * 1000))
    }
}

import SwiftUI

struct TennisRoomBoard: View {
    @ObservedObject var bridge: NativeRoomProjectBridge
    let adapter: TennisRoomProject
    let onExit: () -> Void
    @State private var store: TennisSessionStore?

    var body: some View {
        ZStack {
            if let store {
                TennisScoreboardView(onNavigationBack: onExit, forcedGameType: adapter.sport, collaborativeStore: store)
            } else {
                Color.black.ignoresSafeArea()
            }
        }
        .onAppear {
            guard store == nil, let state = adapter.decode(bridge.confirmed) else { return }
            let recordID = bridge.isHost ? CoScoringSession.shared.recovery?.localRecordID : nil
            let sessionStore = recordID.flatMap(TennisSessionStore.init(restoring:))
                ?? TennisSessionStore(gameType: adapter.sport, state: state, sessionID: recordID ?? UUID())
            sessionStore.roomHost = bridge.isHost
            sessionStore.roomSend = { [weak roomBridge = bridge, adapter] intent in
                let now = Int64(Date().timeIntervalSince1970 * 1000)
                return roomBridge?.enqueue { adapter.apply(intent, at: now, to: $0) } ?? false
            }
            store = sessionStore
            sessionStore.applyRoomState(state, sets: adapter.sets(bridge.confirmed), confirmed: true)
        }
        .onChange(of: bridge.confirmed) { _, project in
            if let state = adapter.decode(project) { store?.applyRoomState(state, sets: adapter.sets(project), confirmed: true) }
        }
        .onChange(of: bridge.projected) { _, project in
            if let state = adapter.decode(project) { store?.applyRoomState(state, sets: adapter.sets(project), confirmed: false) }
        }
    }
}
