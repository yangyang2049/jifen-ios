import Foundation
import SwiftUI
import ScoreCore

/// Dedicated Android court snapshots use stable team identities, including after a side exchange.
struct NativeRoomCourtRules: SpecialtyRules {
    let game: String
    var archery: Bool { game == "archery_dual" }
    var pickle: Bool { game.hasPrefix("pickleball") }
    var doubles: Bool { game.hasSuffix("_doubles") }
    var sport: String { archery ? "archery" : pickle ? "pickleball" : "foosball" }
    var codec: String { archery ? "archery-dual-v1" : sport + "-v1" }

    private func session(_ root: RoomFields) -> RoomSessionEnvelope? {
        guard let session = RoomSessionEnvelope(root, game: game, schema: 60, bodyKey: "session", settingsKey: "settings"),
              session.body["reducerType"]?.stringValue == "sports/" + sport else { return nil }
        return session
    }

    func seed(_ setup: SportsSetupResult, at: Int) -> RoomFields? {
        let opening = setup.servingSide == "right" ? "RIGHT" : "LEFT"
        var state: RoomFields = ["leftName": .string(setup.team1Name), "rightName": .string(setup.team2Name),
            "leftScore": .n(0), "rightScore": .n(0), "leftSets": .n(0), "rightSets": .n(0),
            "currentSet": .n(1), "sidesSwapped": .bool(false)]
        var settings: RoomFields = ["startedAt": .n(at)]
        if archery {
            state.merge(["currentShooter": .string(opening), "firstSetStartingShooter": .string(opening),
                "arrowsLeftThisSet": .n(0), "arrowsRightThisSet": .n(0), "arrowsPerSet": .n(3),
                "gameFinished": .bool(false)]) { _, new in new }
            settings.merge(["finishedAt": .n(0), "actions": .array([]), "leftName": .string(setup.team1Name),
                            "rightName": .string(setup.team2Name)]) { _, new in new }
        } else {
            state["gameMode"] = .string(doubles ? "DOUBLES" : "SINGLES")
            state["maxSets"] = .n(min(99, max(1, setup.maxSets ?? 3)))
            state["matchCompletionMode"] = .string(setup.matchCompletionMode == .playAll ? "PLAY_ALL" : "BEST_OF")
            state["openingServingSide"] = .string(opening); state["servingSide"] = .string(opening)
            state["finished"] = .bool(false)
            settings["frozenAt"] = .n(0); settings["baseActions"] = .array([])
            for (key, name) in zip(["redTopName", "redBottomName", "blueTopName", "blueBottomName"],
                                   [setup.team1Player1Name, setup.team1Player2Name, setup.team2Player1Name, setup.team2Player2Name]) {
                if let name { settings[key] = .string(name) }
            }
            if pickle {
                let rally = setup.useRallyScoring ?? false
                state.merge(["targetScore": .n(RallyRuleSet.normalizePickleballTargetScore(setup.targetScore)),
                    "winByTwo": .bool(setup.winByTwo ?? true), "useRallyScoring": .bool(rally),
                    "nextSetServingModel": .string("ALTERNATE_FROM_OPENING"), "autoChangeSides": .bool(setup.autoChangeSides ?? true),
                    "serverNumber": .n(doubles && !rally ? 2 : 1), "isFirstServeOfGame": .bool(true),
                    "leftPartnersSwapped": .bool(false), "rightPartnersSwapped": .bool(false)]) { _, new in new }
                if doubles { state["doublesServerIsTop"] = .bool(false) }
                if let cap = setup.scoreCap { state["scoreCap"] = .n(cap) }
            } else {
                state["pointsPerSet"] = .n(max(1, setup.pointsPerSet ?? 5))
                state["finalSetWinByTwo"] = .bool(setup.winByTwo ?? false)
                if let cap = setup.scoreCap { state["finalSetScoreCap"] = .n(cap) }
            }
        }
        return RoomSessionEnvelope(game: game, codec: "project-score", schema: 60, family: "SPORTS_DEDICATED",
            reducer: "sports/" + sport, bodyKey: "session", settingsKey: "settings", state: state, settings: settings).payload
    }

    func project(_ root: RoomFields) -> SpecialtyProjection? {
        guard let env = session(root), let left = env.state["leftName"]?.stringValue,
              let right = env.state["rightName"]?.stringValue,
              let l = env.state["leftScore"]?.roomInt, let r = env.state["rightScore"]?.roomInt,
              let ls = env.state["leftSets"]?.roomInt, let rs = env.state["rightSets"]?.roomInt,
              [l,r,ls,rs].allSatisfy({ (0...1_000_000).contains($0) }) else { return nil }
        let s = env.state
        let version = env.body["version"]?.roomInt ?? 0
        let side = s[archery ? "currentShooter" : "servingSide"]?.stringValue == "RIGHT" ? 1 : 0
        var controls: [SpecialtyControl] = []
        var metadata: [String: ScoreboardDisplayValue] = ["currentSet": .integer(s["currentSet"]?.roomInt ?? 1),
            "team0ScreenSide": .string(s["sidesSwapped"]?.boolValue == true ? "right" : "left")]
        if archery {
            metadata["archeryCurrentShooter"] = .string(side == 0 ? "left" : "right")
            if let a = archeryState(s), a.needsClosestToCenter {
                if !bothMissed(env) {
                    for (i,name) in [left,right].enumerated() {
                        controls.append(.init(label: name, action: .sport("closest", i, version)))
                    }
                }
                controls.append(.init(label: NSLocalizedString("archery_repeat_shoot_off", comment: ""), action: .sport("repeat", 0, version)))
            } else {
                for ring in -1...10 {
                    controls.append(.init(label: ring < 0 ? "M" : String(ring), action: .sport("arrow_\(ring)", side, version)))
                }
            }
        } else {
            metadata["servingTeam"] = .string(side == 0 ? "team_0" : "team_1")
            if pickle { metadata["serverNumber"] = .integer(s["serverNumber"]?.roomInt ?? 1) }
            for (i,name) in [left,right].enumerated() {
                controls.append(.init(label: name + " +1", action: .sport("rally", i, 1)))
            }
        }
        return .init(names: [left,right], scores: [l,r], sets: [ls,rs], sport: metadata,
                     finished: s[archery ? "gameFinished" : "finished"]?.boolValue == true, controls: controls)
    }

    func apply(_ action: SpecialtyAction, to root: RoomFields, at: Int) -> RoomFields? {
        guard let env = session(root) else { return nil }
        if case .rename(let seat, let name) = action, archery, (0...1).contains(seat) {
            return advanceArchery("rename", seat: seat, version: nil, name: name, env: env, at: at)
        }
        guard case let .sport(key, seat, value) = action, (0...1).contains(seat) else { return nil }
        if archery {
            switch key {
            case "adjust_score", "adjust_sets", "exchange_sides", "reset", "finish":
                return advanceArchery(key, seat: seat, version: nil, delta: value, env: env, at: at)
            default:
                return advanceArchery(key, seat: seat, version: value, env: env, at: at)
            }
        }
        let side: MatchSide = seat == 0 ? .left : .right
        guard key == "rally" else { return nil }
        return applyCourt(.pointWon(side), env: env, at: at)
    }

    func rallyState(_ root: RoomFields) -> RallyMatchState? {
        session(root).flatMap(courtState)
    }

    func displayPlayers(_ root: RoomFields) -> [ScoreboardDisplayPlayer]? {
        guard doubles, let state = rallyState(root), let lineup = state.doubles else { return nil }
        var server: Int?
        var leftPartnersSwapped = false
        var rightPartnersSwapped = false
        if case .pickleball(let rotation) = lineup.rotation {
            server = rotation.serverSlotIndex
            leftPartnersSwapped = rotation.team0PartnersSwapped
            rightPartnersSwapped = rotation.team1PartnersSwapped
        }
        return lineup.playerNames.enumerated().map { slot, name in
            let left = slot.isMultiple(of: 2)
            let swapped = left ? leftPartnersSwapped : rightPartnersSwapped
            let top = (slot < 2) != swapped
            return ScoreboardDisplayPlayer(id: "player_\(slot)", name: name, teamID: left ? "team_0" : "team_1",
                                          slot: top ? "top" : "bottom", order: slot, isServer: server == slot)
        }
    }

    func applyRally(_ intent: RallyMatchIntent, to root: RoomFields, at: Int) -> RoomFields? {
        guard let env = session(root) else { return nil }
        switch intent {
        case .pointWon, .adjustPoints, .exchangeSides: break
        default: return nil
        }
        return applyCourt(intent, env: env, at: at)
    }

    private func applyCourt(_ intent: RallyMatchIntent, env initial: RoomSessionEnvelope, at: Int) -> RoomFields? {
        var env = initial
        guard let state = courtState(env) else { return nil }
        let wires: [RoomFields]
        switch intent {
        case .pointWon(let side):
            wires = [["type": .string(pickle ? "record_rally" : "record_goal"),
                      pickle ? "winner" : "scorer": .string(side.rawValue.uppercased())]]
        case .adjustPoints(let side, let delta), .adjustSets(let side, let delta):
            let type = if case .adjustPoints = intent { "adjust_score" } else { "adjust_sets" }
            wires = [["type": .string(type), "side": .string(side.rawValue.uppercased()), "delta": .n(delta)]]
        case .exchangeSides: wires = [["type": .string("exchange_sides")]]
        case .finish: wires = [["type": .string("finish")]]
        case .reset: wires = [["type": .string("reset")]]
        case .setNames(let left, let right):
            let names = [(MatchSide.left, state.leftName, left), (.right, state.rightName, right)]
            wires = names.compactMap { side, old, value in
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, old != trimmed else { return nil }
                return ["type": .string("rename"), "side": .string(side.rawValue.uppercased()), "name": .string(trimmed)]
            }
        default: return nil
        }
        guard !wires.isEmpty else { return nil }
        let step = RallyMatchReducer().reduce(state: state, intent: intent, at: Int64(at))
        guard step.accepted, step.state != state else { return nil }
        let next = step.state
        env.state["leftScore"] = .n(next.leftPoints); env.state["rightScore"] = .n(next.rightPoints)
        env.state["leftName"] = .string(next.leftName); env.state["rightName"] = .string(next.rightName)
        env.state["leftSets"] = .n(next.leftSets); env.state["rightSets"] = .n(next.rightSets)
        env.state["currentSet"] = .n(max(1, next.leftSets + next.rightSets + (next.finished ? 0 : 1)))
        env.state["servingSide"] = .string(next.servingSide.rawValue.uppercased())
        env.state["sidesSwapped"] = .bool(next.sidesSwapped); env.state["finished"] = .bool(next.finished)
        if pickle {
            if case let .pickleball(rotation) = next.doubles?.rotation {
                env.state["serverNumber"] = .n(rotation.serverNumber); env.state["isFirstServeOfGame"] = .bool(rotation.isFirstServeOfGame)
                env.state["doublesServerIsTop"] = .bool(rotation.serverSlotIndex < 2)
                env.state["leftPartnersSwapped"] = .bool(rotation.team0PartnersSwapped)
                env.state["rightPartnersSwapped"] = .bool(rotation.team1PartnersSwapped)
            } else {
                if case .pointWon = intent {
                    let changedSet = state.leftSets + state.rightSets != next.leftSets + next.rightSets && !next.finished
                    env.state["isFirstServeOfGame"] = .bool(changedSet)
                }
            }
        }
        if next.finished && !state.finished { env.settings["frozenAt"] = .n(at) }
        if !next.finished { env.settings["frozenAt"] = .n(0) }
        if case .reset = intent {
            env.settings["startedAt"] = .n(at)
            env.settings["baseActions"] = .array([])
            env.advance(wires, at: at, finished: next.finished, resetWindow: true)
        } else {
            env.advance(wires, at: at, finished: next.finished)
        }
        return env.payload
    }

    private func courtState(_ env: RoomSessionEnvelope) -> RallyMatchState? {
        let s = env.state
        guard let left = s["leftName"]?.stringValue, let right = s["rightName"]?.stringValue,
              let ls = s["leftScore"]?.roomInt, let rs = s["rightScore"]?.roomInt,
              let sets = s["maxSets"]?.roomInt, (1...99).contains(sets), ![ls,rs].contains(where: { !(0...1_000_000).contains($0) }) else { return nil }
        var rules = pickle ? RallyRuleSet.pickleball(maxSets: sets, targetScore: s["targetScore"]?.roomInt) : .foosball(maxSets: sets)
        rules.matchCompletionMode = s["matchCompletionMode"]?.stringValue == "PLAY_ALL" ? .playAll : .bestOf
        if pickle {
            rules.winByTwo = s["winByTwo"]?.boolValue ?? true; rules.pointCap = s["scoreCap"]?.roomInt
            rules.useRallyScoring = s["useRallyScoring"]?.boolValue ?? false; rules.autoChangeSides = s["autoChangeSides"]?.boolValue ?? true
            rules.nextSetServerModel = s["nextSetServingModel"]?.stringValue == "ALTERNATE_FROM_OPENING" ? .alternateFromOpening : .opening
        } else {
            rules.pointsToWinSet = s["pointsPerSet"]?.roomInt ?? 5
            rules.finalSetWinByTwo = s["finalSetWinByTwo"]?.boolValue; rules.finalSetPointCap = s["finalSetScoreCap"]?.roomInt
        }
        let server: MatchSide = s["servingSide"]?.stringValue == "RIGHT" ? .right : .left
        let opening: MatchSide = s["openingServingSide"]?.stringValue == "RIGHT" ? .right : .left
        var st = RallyMatchEngine.initial(leftName: left, rightName: right, rules: rules, openingServer: opening)
        st.leftPoints = ls; st.rightPoints = rs; st.servingSide = server
        st.leftSets = s["leftSets"]?.roomInt ?? 0; st.rightSets = s["rightSets"]?.roomInt ?? 0
        st.sidesSwapped = s["sidesSwapped"]?.boolValue == true; st.finished = s["finished"]?.boolValue == true
        st.currentSetReplay = nil
        if doubles {
            let names = ["redTopName","blueTopName","redBottomName","blueBottomName"].map { env.settings[$0]?.stringValue ?? "" }
            if pickle {
                let top = s["doublesServerIsTop"]?.boolValue ?? false
                let slot = (top ? 0 : 2) + (server == .left ? 0 : 1)
                var rotation = PickleballDoublesRotationState(serverNumber: s["serverNumber"]?.roomInt ?? 1,
                    isFirstServeOfGame: s["isFirstServeOfGame"]?.boolValue == true, team0PartnersSwapped: s["leftPartnersSwapped"]?.boolValue == true,
                    team1PartnersSwapped: s["rightPartnersSwapped"]?.boolValue == true, serverSlotIndex: slot)
                refreshPickleballDoublesSlots(&rotation, servingTeam0: server == .left)
                st.doubles = .init(playerNames: names, rotation: .pickleball(rotation))
            } else { st.doubles = .foosball(playerNames: names) }
        }
        return st
    }

    func archeryMatch(_ root: RoomFields) -> ArcheryMatchState? {
        session(root).flatMap { archeryState($0.state) }
    }

    func archeryVersion(_ root: RoomFields) -> Int? {
        session(root)?.body["version"]?.roomInt
    }

    func archeryBothMissed(_ root: RoomFields) -> Bool {
        session(root).map(bothMissed) ?? false
    }

    private func archeryState(_ s: RoomFields) -> ArcheryMatchState? {
        guard let l = s["leftName"]?.stringValue, let r = s["rightName"]?.stringValue,
              let limit = s["arrowsPerSet"]?.roomInt, [1,3].contains(limit) else { return nil }
        let count = s["currentSet"]?.roomInt ?? 1
        let unresolved = s["gameFinished"]?.boolValue != true && limit == 1 && s["arrowsLeftThisSet"]?.roomInt == 1 && s["arrowsRightThisSet"]?.roomInt == 1
        return ArcheryMatchState(leftName: l, rightName: r, leftArrowSum: s["leftScore"]?.roomInt ?? 0,
            rightArrowSum: s["rightScore"]?.roomInt ?? 0, leftSetPoints: s["leftSets"]?.roomInt ?? 0,
            rightSetPoints: s["rightSets"]?.roomInt ?? 0, currentSet: count, currentShooterIsLeft: s["currentShooter"]?.stringValue == "LEFT",
            openingShooterIsLeft: s["firstSetStartingShooter"]?.stringValue == "LEFT", arrowsLeftThisSet: s["arrowsLeftThisSet"]?.roomInt ?? 0,
            arrowsRightThisSet: s["arrowsRightThisSet"]?.roomInt ?? 0, arrowsPerSet: limit, pendingSetNumber: unresolved ? count : 0,
            closestToCenterPending: unresolved, finished: s["gameFinished"]?.boolValue == true, sidesSwapped: s["sidesSwapped"]?.boolValue == true)
    }

    private func bothMissed(_ env: RoomSessionEnvelope) -> Bool {
        let latest = (env.body["intentTimeline"]?.arrayValue ?? []).reversed().compactMap { row -> Bool? in
            let intent = row["intent"]
            return intent?["type"]?.stringValue == "add_arrow" ? intent?["isMiss"]?.boolValue : nil
        }
        let history = (env.settings["actions"]?.arrayValue ?? []).reversed().compactMap { row -> Bool? in
            row["actionType"]?.stringValue == "SCORE_ADD" ? row["description"]?.stringValue == "archery_score_miss" : nil
        }
        return Array((latest + history).prefix(2)) == [true, true]
    }

    private func advanceArchery(_ key: String, seat: Int, version: Int?, delta: Int = 0, name: String? = nil,
                                env base: RoomSessionEnvelope, at: Int) -> RoomFields? {
        guard version == nil || version == base.body["version"]?.roomInt,
              let current = archeryState(base.state) else { return nil }
        var env = base
        let side: MatchSide = seat == 0 ? .left : .right
        let intent: ArcheryMatchIntent
        let wire: RoomFields
        if key.hasPrefix("arrow_"), let points = Int(key.dropFirst(6)), (-1...10).contains(points), current.currentShooter == side {
            intent = .recordArrow(side: side, value: points < 0 ? nil : points)
            wire = ["type": .string("add_arrow"), "points": .n(max(0, points)), "isMiss": .bool(points < 0)]
        } else if key == "repeat", bothMissed(env) || current.needsClosestToCenter {
            intent = .repeatShootOff; wire = ["type": .string("repeat_shoot_off")]
        } else if key == "closest", current.needsClosestToCenter, !bothMissed(env) {
            intent = .completeSet(closestToCenterWinner: side)
            wire = ["type": .string("resolve_closest"), "closestSide": .string(side.rawValue.uppercased()),
                "tiedOutcome": .object(["setNumber": .n(current.currentSet), "leftScore": .n(current.leftArrowSum), "rightScore": .n(current.rightArrowSum),
                    "leftSets": .n(current.leftSetPoints), "rightSets": .n(current.rightSetPoints), "repeatedShootOff": .bool(true), "gameFinished": .bool(false)])]
        } else {
            switch key {
            case "adjust_score", "adjust_sets":
                guard (-30...30).contains(delta), delta != 0 else { return nil }
                intent = key == "adjust_score" ? .adjustArrowSum(side: side, delta: delta) : .adjustSetPoints(side: side, delta: delta)
                wire = ["type": .string(key), "side": .string(side.rawValue.uppercased()), "delta": .n(delta)]
            case "rename":
                guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty, name.count <= 128 else { return nil }
                intent = .setNames(left: seat == 0 ? name : current.leftName, right: seat == 1 ? name : current.rightName)
                wire = ["type": .string(key), "side": .string(side.rawValue.uppercased()), "name": .string(name)]
            case "exchange_sides": intent = .exchangeSides; wire = ["type": .string(key)]
            case "reset": intent = .reset; wire = ["type": .string(key)]
            case "finish": intent = .finish; wire = ["type": .string(key)]
            default: return nil
            }
        }
        let reducer = ArcheryMatchReducer()
        let step = reducer.reduce(state: current, intent: intent, at: Int64(at))
        guard step.accepted else { return nil }
        var next = step.state
        if next.setCompletionPending && !next.needsClosestToCenter && !next.finished {
            next = reducer.reduce(state: next, intent: .completeSet(closestToCenterWinner: nil), at: Int64(at)).state
        }
        env.state["leftScore"] = .n(next.leftArrowSum); env.state["rightScore"] = .n(next.rightArrowSum)
        env.state["leftName"] = .string(next.leftName); env.state["rightName"] = .string(next.rightName)
        env.state["leftSets"] = .n(next.leftSetPoints); env.state["rightSets"] = .n(next.rightSetPoints)
        env.state["arrowsLeftThisSet"] = .n(next.arrowsLeftThisSet); env.state["arrowsRightThisSet"] = .n(next.arrowsRightThisSet)
        env.state["arrowsPerSet"] = .n(next.arrowsPerSet)
        env.state["currentSet"] = .n(next.currentSet + (key == "repeat" ? 1 : 0))
        env.state["currentShooter"] = .string(next.currentShooter.rawValue.uppercased())
        env.state["gameFinished"] = .bool(next.finished)
        env.state["sidesSwapped"] = .bool(next.sidesSwapped)
        if next.finished { env.settings["finishedAt"] = .n(at) }
        if key == "reset" {
            env.settings["startedAt"] = .n(at)
            env.settings["finishedAt"] = .n(0)
            env.settings["actions"] = .array([])
        }
        env.advance([wire], at: at, finished: next.finished, resetWindow: key == "reset")
        return env.payload
    }
}


struct NativeRoomRallyBoard: View {
    @ObservedObject var bridge: NativeRoomProjectBridge
    let adapter: NativeSpecialtyAdapter
    let rules: NativeRoomCourtRules
    let onExit: () -> Void
    @State private var store: RallySessionStore?

    var body: some View {
        ZStack {
            if let store {
                RallyScoreboardView(leftName: store.state.leftName, rightName: store.state.rightName,
                    gameType: store.gameType, rules: store.state.rules, collaborativeStore: store,
                    onNavigationBack: onExit)
            } else {
                Color.black.ignoresSafeArea()
            }
        }
        .onAppear {
            guard store == nil, let sport = ScoreCore.GameType(rawValue: rules.game),
                  let root = adapter.data(bridge.projected), let state = rules.rallyState(root) else { return }
            let board = RallySessionStore(gameType: sport, state: state)
            board.collaborativeMode = true
            board.collaborativeWritable = !bridge.readOnly
            board.collaborativeObserver = { [weak bridge] intent in
                let now = Int(Date().timeIntervalSince1970 * 1_000)
                _ = bridge?.enqueue { project in
                    guard let root = adapter.data(project), let next = rules.applyRally(intent, to: root, at: now),
                          let payload = RoomWirePacking.pack(next) else { return nil }
                    return .init(codec: rules.codec, payload: payload)
                }
            }
            store = board
        }
        .onReceive(bridge.$projected) { project in
            if let root = adapter.data(project), let state = rules.rallyState(root) {
                store?.applyCollaborativeState(state)
            }
        }
        .onReceive(bridge.$readOnly) { store?.collaborativeWritable = !$0 }
    }
}

extension NativeRoomCourtRules {
    func boardSeed(_ state: RallyMatchState, startedAt: Int, actions: [CoScoreJSON]) -> RoomFields? {
        var setup = SportsSetupResult(team1Name: state.leftName, team2Name: state.rightName)
        let rules = state.rules
        setup.maxSets = rules.maxSets
        setup.targetScore = rules.pointsToWinSet
        setup.pointsPerSet = rules.pointsToWinSet
        setup.matchCompletionMode = rules.matchCompletionMode
        setup.servingSide = state.openingServerSide.rawValue
        setup.autoChangeSides = rules.autoChangeSides
        setup.useRallyScoring = rules.useRallyScoring
        setup.winByTwo = pickle ? rules.winByTwo : rules.finalSetWinByTwo
        setup.scoreCap = pickle ? rules.pointCap : rules.finalSetPointCap
        let names = state.doubles?.playerNames ?? []
        setup.team1Player1Name = names.first
        setup.team2Player1Name = names.dropFirst().first
        setup.team1Player2Name = names.dropFirst(2).first
        setup.team2Player2Name = names.dropFirst(3).first
        guard let seed = seed(setup, at: startedAt), var env = session(seed) else { return nil }
        env.state["leftScore"] = .n(state.leftPoints)
        env.state["rightScore"] = .n(state.rightPoints)
        env.state["leftSets"] = .n(state.leftSets)
        env.state["rightSets"] = .n(state.rightSets)
        env.state["currentSet"] = .n(max(1, state.leftSets + state.rightSets + (state.finished ? 0 : 1)))
        env.state["servingSide"] = .string(state.servingSide.rawValue.uppercased())
        env.state["sidesSwapped"] = .bool(state.sidesSwapped)
        env.state["finished"] = .bool(state.finished)
        if pickle {
            let models: [RallyNextSetServerModel: String] = [.opening: "OPENING", .alternateFromOpening: "ALTERNATE_FROM_OPENING"]
            env.state["nextSetServingModel"] = .string(models[rules.nextSetServerModel] ?? "OPENING")
            if case let .pickleball(rotation) = state.doubles?.rotation {
                env.state["serverNumber"] = .n(rotation.serverNumber)
                env.state["isFirstServeOfGame"] = .bool(rotation.isFirstServeOfGame)
                env.state["doublesServerIsTop"] = .bool(rotation.serverSlotIndex < 2)
                env.state["leftPartnersSwapped"] = .bool(rotation.team0PartnersSwapped)
                env.state["rightPartnersSwapped"] = .bool(rotation.team1PartnersSwapped)
            } else {
                env.state["isFirstServeOfGame"] = .bool(state.leftPoints == 0 && state.rightPoints == 0)
            }
        }
        env.settings["baseActions"] = .array(actions)
        env.advance([], at: startedAt, finished: state.finished, resetWindow: true)
        return env.payload
    }

    func boardSeed(_ state: ArcheryMatchState, startedAt: Int, actions: [CoScoreJSON]) -> RoomFields? {
        var setup = SportsSetupResult(team1Name: state.leftName, team2Name: state.rightName)
        setup.servingSide = state.openingShooterIsLeft ? "left" : "right"
        guard let seed = seed(setup, at: startedAt), var env = session(seed) else { return nil }
        env.state["leftScore"] = .n(state.leftArrowSum)
        env.state["rightScore"] = .n(state.rightArrowSum)
        env.state["leftSets"] = .n(state.leftSetPoints)
        env.state["rightSets"] = .n(state.rightSetPoints)
        env.state["currentSet"] = .n(state.currentSet)
        env.state["currentShooter"] = .string(state.currentShooterIsLeft ? "LEFT" : "RIGHT")
        env.state["arrowsLeftThisSet"] = .n(state.arrowsLeftThisSet)
        env.state["arrowsRightThisSet"] = .n(state.arrowsRightThisSet)
        env.state["arrowsPerSet"] = .n(state.arrowsPerSet)
        env.state["sidesSwapped"] = .bool(state.sidesSwapped)
        env.state["gameFinished"] = .bool(state.finished)
        env.settings["actions"] = .array(actions)
        env.advance([], at: startedAt, finished: state.finished, resetWindow: true)
        return env.payload
    }
}
