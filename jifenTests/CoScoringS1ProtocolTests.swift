import XCTest
import ScoreCore
@testable import jifen

@MainActor
final class CoScoringS1ProtocolTests: XCTestCase {
    func testOpeningRoomFromScoredBoardRetainsItsIdentityAndLiveState() throws {
        let id = UUID()
        let recordID = "simple_score_" + id.uuidString.lowercased()
        let controller = BaseScoreboardController.simpleScore()
        controller.gameStartTime = Date(timeIntervalSince1970: 1_796_400_000)
        let local = LineScoreState(leftName: "Home", rightName: "Away", rules: .freeCounter,
            leftScore: 17, rightScore: -2, sidesSwapped: true)

        let invitation = try XCTUnwrap(CoScoringBoardInvitation.line(
            game: .simpleScore, state: local, controller: controller, recordID: recordID, showMatchTime: true
        ))
        let checkpoint = try XCTUnwrap(CoScoreS1WireCodec.decode(invitation.project, gameType: .simpleScore))
        XCTAssertEqual(invitation.localRecordID, id)
        XCTAssertEqual(invitation.localBoardRecordID, recordID)
        XCTAssertEqual(checkpoint.payload, .line(state: local))
        XCTAssertEqual(checkpoint.seed, checkpoint.payload)
        XCTAssertEqual(checkpoint.settings.startedAt, 1_796_400_000_000)
        XCTAssertTrue(checkpoint.settings.showMatchTime)
        XCTAssertEqual(invitation.participants.count, 2)
    }

    func testOpeningTrainingRoomRetainsUnloggedAndTimedShots() throws {
        let start = Date(timeIntervalSince1970: 1_796_400_000)
        let local = ShotTrainingSession(mode: .free, startTime: start, shots: [
            .init(points: 2, made: true, timestamp: start.addingTimeInterval(4)),
            .init(points: 3, made: false, timestamp: start.addingTimeInterval(7))
        ], earlierCounts: .init(oneMade: 4))
        let rules = TrainingRoomRules()
        let invitation = try XCTUnwrap(CoScoringBoardInvitation.specialty(
            rules, root: rules.boardSeed(local), recordID: UUID().uuidString
        ))
        let adapter = NativeSpecialtyAdapter(rules)
        let payload = try XCTUnwrap(adapter.data(invitation.project))
        let restored = try XCTUnwrap(rules.trainingSession(payload))
        XCTAssertEqual(restored, local)
    }

    private func projectState(_ json: String) throws -> CoScoreProjectState {
        let data = Data(json.utf8)
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return CoScoreProjectState(
            codec: try XCTUnwrap(raw["codec"] as? String),
            payload: CoScoreJSON(any: raw["payload"] ?? [:])
        )
    }

    private func fixtureText(_ name: String) throws -> String {
        let url = try LocalizationTestSupport.requireHostPath(
            URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .appendingPathComponent("Fixtures/\(name).json")
        )
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func fixture(
        _ name: String,
        replacing: (String, String)? = nil
    ) throws -> CoScoreProjectState {
        var text = try fixtureText(name)
        if let replacing {
            text = text.replacingOccurrences(of: replacing.0, with: replacing.1)
        }
        return try projectState(text)
    }

    /// Compact Android/Harmony S1 rally checkpoint. The envelope matches
    /// `S1CoScoringProject.ts` `buildS1ProjectState` exactly: a single
    /// ScoreSession under `payload.session`, plus `settings`, `actions`,
    /// `spec`, `replaySeedState` and `intentTimeline`.


    func testDecodesAndroidRallyCheckpointAndAppliesBadmintonSetRule() throws {
        let project = try fixture("android-s1-rally-v1")
        let checkpoint = try XCTUnwrap(
            CoScoreS1WireCodec.decode(project, gameType: .badminton)
        )
        XCTAssertEqual(checkpoint.kind.codec, "s1-rally-v1")
        XCTAssertEqual(checkpoint.version, 7)
        guard case .rally(let state) = checkpoint.payload else {
            return XCTFail("expected rally payload")
        }
        XCTAssertEqual(state.leftPoints, 19)
        XCTAssertEqual(state.leftSets, 1)
        XCTAssertEqual(state.rules.pointsToWinSet, 21)
        XCTAssertEqual(state.rules.pointCap, 30)
        XCTAssertEqual(state.rules.decidingSetSideSwitchPoint, 11)

        // +1 stays inside the set; the next point reaches 21 with a 3-point
        // lead and must complete the set under badminton's win-by-two rule.
        let first = try XCTUnwrap(
            CoScoringS1Bridge.apply(.rally(.pointWon(.left)), to: checkpoint)
        )
        guard case .rally(let firstState) = first.payload else { return XCTFail() }
        XCTAssertEqual(firstState.leftPoints, 20)
        XCTAssertEqual(firstState.leftSets, 1)
        XCTAssertEqual(first.version, 8)

        let second = try XCTUnwrap(
            CoScoringS1Bridge.apply(.rally(.pointWon(.left)), to: first)
        )
        guard case .rally(let secondState) = second.payload else { return XCTFail() }
        // The native S1 reducer keeps the terminal set score visible on the
        // finished frame (same presentation as the local board).
        XCTAssertEqual(secondState.leftPoints, 21)
        XCTAssertEqual(secondState.leftSets, 2)
        XCTAssertTrue(secondState.finished)
        XCTAssertEqual(second.version, 9)

        let display = CoScoreS1Display.displayState(checkpoint: second, updatedAt: 1_796_400_920_000)
        XCTAssertEqual(display.teams.first?.score, 21)
        XCTAssertEqual(display.teams.first?.sets, 2)
        XCTAssertEqual(display.sportState?["currentSet"]?.intValue, 2)
        XCTAssertEqual(display.result?.winnerID, "team_0")

        // Re-encode in the Android/Harmony envelope and decode it again.
        let encoded = CoScoreS1WireCodec.encode(second)
        XCTAssertEqual(encoded.codec, "s1-rally-v1")
        XCTAssertEqual(encoded.payload["session"]?["gameType"]?.stringValue, "badminton")
        XCTAssertEqual(encoded.payload["session"]?["ruleFamily"]?.stringValue, "S1_DUAL_SIDE_SCORE")
        XCTAssertEqual(encoded.payload["session"]?["reducerType"]?.stringValue, "s1/rally")
        XCTAssertEqual(encoded.payload["session"]?["spec"]?["servingModel"]?.stringValue, "SCORER_SERVES")
        XCTAssertEqual(encoded.payload["session"]?["spec"]?["matchCompletionMode"]?.stringValue, "best_of")
        let roundTrip = try XCTUnwrap(CoScoreS1WireCodec.decode(encoded, gameType: .badminton))
        guard case .rally(let roundTripState) = roundTrip.payload else { return XCTFail() }
        XCTAssertEqual(roundTripState.leftSets, 2)
        XCTAssertTrue(roundTripState.finished)
    }

    func testVolleyballDisplayKeepsScoresAndPanelColorsWithTeamsAfterSideChange() throws {
        for game in [ScoreCore.GameType.volleyball, .airVolleyball] {
            let store = RallySessionStore(leftName: "Red", rightName: "Blue", gameType: game,
                                          rules: game == .volleyball ? .volleyball() : .airVolleyball())
            store.send(.pointWon(.left))
            store.send(.pointWon(.right))
            store.send(.pointWon(.left))
            func snapshot() throws -> ScoreboardDisplayState {
                let invite = try XCTUnwrap(CoScoringBoardInvitation.rally(store, showMatchTime: false))
                let checkpoint = try XCTUnwrap(CoScoreS1WireCodec.decode(invite.project, gameType: game))
                return CoScoreS1Display.displayState(checkpoint: checkpoint, updatedAt: 2_000)
            }
            let before = try snapshot()
            XCTAssertEqual(before.displayScore(forVisualIndex: 0), "2")
            XCTAssertEqual(before.displayScore(forVisualIndex: 1), "1")
            store.send(.exchangeSides)
            store.changeTimeout(.start, team: .team1, at: 1_000)
            let paused = try snapshot()
            XCTAssertEqual(paused.rest?.subjectName, "Blue")
            XCTAssertEqual(paused.appearance.leftPanelHex, before.appearance.rightPanelHex)
            XCTAssertEqual(paused.appearance.rightPanelHex, before.appearance.leftPanelHex)
            let wire = try XCTUnwrap(DisplayStateWireCodec.encode(paused, atWallClockMilliseconds: 32_000))
            let expired = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
            store.changeTimeout(.resume, team: .team1)
            let resumed = try snapshot()
            XCTAssertNil(resumed.rest)
            for frame in [paused, expired, resumed] {
                XCTAssertEqual(frame.sportString("team0ScreenSide"), "right")
                XCTAssertEqual(frame.displayScore(forVisualIndex: 0), "1")
                XCTAssertEqual(frame.displayScore(forVisualIndex: 1), "2")
            }
            var compact = resumed
            compact.sportState?["leftDisplayScore"] = .string("01")
            compact.sportState?["rightDisplayScore"] = .string("02")
            XCTAssertEqual(compact.displayScore(forVisualIndex: 0), "01")
            XCTAssertEqual(compact.displayScore(forVisualIndex: 1), "02")
        }
    }

    func testVolleyballRoomTimeoutRoundTripBlocksScoringAndKeepsZeroOnDisplays() throws {
        for game in [ScoreCore.GameType.volleyball, .airVolleyball] {
            let store = RallySessionStore(leftName: "A", rightName: "B", gameType: game,
                                          rules: game == .volleyball ? .volleyball() : .airVolleyball())
            store.send(.exchangeSides)
            store.changeTimeout(.deduct, team: .team1, at: 500)
            let invitation = try XCTUnwrap(CoScoringBoardInvitation.rally(store, showMatchTime: false))
            let base = try XCTUnwrap(CoScoreS1WireCodec.decode(invitation.project, gameType: game))
            let request = store.volleyballTimeouts.intent(.start, team: .team1, set: 1, at: 1_000)
            let next = try XCTUnwrap(CoScoringS1Bridge.apply(.volleyballTimeout(request), to: base))
            let encoded = CoScoreS1WireCodec.encode(next)
            let restored = try XCTUnwrap(CoScoreS1WireCodec.decode(encoded, gameType: game))
            let ledger = VolleyballTimeouts(restored.settings.volleyballTimeouts ?? [])
            XCTAssertEqual(ledger.remaining(.team1, in: 1), 0)
            XCTAssertEqual(restored.intentTimeline, base.intentTimeline)
            XCTAssertNil(CoScoringS1Bridge.apply(.rally(.pointWon(.left)), to: restored))
            XCTAssertNil(CoScoringS1Bridge.apply(.volleyballTimeout(request), to: restored))
            let display = CoScoreS1Display.displayState(checkpoint: restored, updatedAt: 4_000)
            XCTAssertEqual(display.rest?.subjectName, "B")
            let wire = try XCTUnwrap(DisplayStateWireCodec.encode(display, atWallClockMilliseconds: 7_245))
            let rest = try XCTUnwrap(wire["rest"] as? [String: Any])
            XCTAssertEqual(rest["remainingMs"] as? Int64, 23_755)
            XCTAssertEqual(rest["endsAt"] as? Int64, 31_000)
            XCTAssertEqual(rest["sport"] as? String, game.rawValue)
            let expired = try XCTUnwrap(DisplayStateWireCodec.encode(display, atWallClockMilliseconds: 32_000))
            let projection = try XCTUnwrap(DisplayStateWireCodec.decode(expired)?.rest)
            XCTAssertEqual(projection.projectedRemainingSeconds(atWallClockMilliseconds: 32_000), 0)
            XCTAssertEqual(projection.subjectName, "B")
            let resume = ledger.intent(.resume, team: .team1, set: 1, at: 33_000)
            let ended = try XCTUnwrap(CoScoringS1Bridge.apply(.volleyballTimeout(resume), to: restored))
            XCTAssertNil(CoScoreS1Display.displayState(checkpoint: ended, updatedAt: 33_000).rest)
            XCTAssertNotNil(CoScoringS1Bridge.apply(.rally(.pointWon(.left)), to: ended))
        }
    }

    func testSwappedSidesStillScoreTheLogicalLeftTeam() throws {
        let project = try fixture(
            "android-s1-rally-v1",
            replacing: ("\"sidesSwapped\": false", "\"sidesSwapped\": true")
        )
        let checkpoint = try XCTUnwrap(CoScoreS1WireCodec.decode(project, gameType: .badminton))
        let next = try XCTUnwrap(CoScoringS1Bridge.apply(.rally(.pointWon(.left)), to: checkpoint))
        guard case .rally(let state) = next.payload else { return XCTFail() }
        XCTAssertTrue(state.sidesSwapped)
        XCTAssertEqual(state.leftPoints, 19)
        XCTAssertEqual(state.rightPoints, 19)
        let display = CoScoreS1Display.displayState(checkpoint: next, updatedAt: 1)
        XCTAssertEqual(display.sportState?["team0ScreenSide"]?.stringValue, "right")
        XCTAssertEqual(display.teams.first?.id, "team_0")
        XCTAssertEqual(display.teams.first?.name, "蓝方")
        XCTAssertEqual(display.teams.first?.score, 19)
    }

    func testDecodesAndroidLineCheckpointAndAppliesPoint() throws {
        let project = try fixture("android-s1-line-v1")
        let checkpoint = try XCTUnwrap(
            CoScoreS1WireCodec.decode(project, gameType: .simpleScore)
        )
        guard case .line(let state) = checkpoint.payload else { return XCTFail() }
        XCTAssertEqual(state.leftScore, 4)
        XCTAssertEqual(state.rules.minimum, -9999)
        XCTAssertEqual(state.rules.maximum, 9999)

        let next = try XCTUnwrap(CoScoringS1Bridge.apply(.line(.pointWon(.right)), to: checkpoint))
        guard case .line(let nextState) = next.payload else { return XCTFail() }
        XCTAssertEqual(nextState.rightScore, 3)
        guard case .line(let seedState) = next.seed else { return XCTFail() }
        XCTAssertEqual(seedState.rightScore, 2, "seed must stay at the match start")
        XCTAssertEqual(next.intentTimeline.count, 1)
        let encoded = CoScoreS1WireCodec.encode(next)
        XCTAssertEqual(encoded.codec, "s1-line-v1")
        XCTAssertEqual(encoded.payload["session"]?["state"]?["rightScore"]?.intValue, 3)
        XCTAssertEqual(encoded.payload["session"]?["gameType"]?.stringValue, "simple_score")
        XCTAssertEqual(encoded.payload["session"]?["schema"]?.intValue, 3)
        XCTAssertEqual(encoded.payload["session"]?["reducerType"]?.stringValue, "s1/line")
        XCTAssertEqual(encoded.payload["session"]?["spec"]?["line"]?.boolValue, true)
        XCTAssertEqual(encoded.payload["session"]?["replaySeedState"]?["rightScore"]?.intValue, 2)
        XCTAssertEqual(encoded.payload["session"]?["intentTimeline"]?.arrayValue?.count, 1)
        XCTAssertNil(encoded.payload["spec"])
        XCTAssertNil(encoded.payload["replaySeedState"])
    }

    func testDecodesAndroidGzipBase64Payload() throws {
        let project = try fixture("android-s1-line-v1-gzip")
        let checkpoint = try XCTUnwrap(
            CoScoreS1WireCodec.decode(project, gameType: .simpleScore)
        )
        guard case .line(let state) = checkpoint.payload else { return XCTFail() }
        XCTAssertEqual(state.leftScore, 4)
        XCTAssertEqual(state.rules.maximum, 9999)
    }

    func testDoublesSetupResolvesToConcreteDoublesGameType() {
        var setup = SportsSetupResult(team1Name: "红方", team2Name: "蓝方")
        setup.isSingles = false
        XCTAssertEqual(
            CoScoreS1CheckpointFactory.effectiveGameType(.badminton, setup: setup),
            .badmintonDoubles
        )
        XCTAssertEqual(
            CoScoreS1CheckpointFactory.effectiveGameType(.pingpong, setup: setup),
            .pingpongDoubles
        )
        let checkpoint = try? XCTUnwrap(
            CoScoreS1CheckpointFactory.checkpoint(gameType: .badminton, setup: setup)
        )
        guard case .rally(let state)? = checkpoint?.payload else { return XCTFail() }
        XCTAssertNotNil(state.doubles)
        XCTAssertEqual(checkpoint?.gameType, .badmintonDoubles)
    }

    func testProjectPickerOnlyOpensProvenWritableProjects() {
        XCTAssertTrue(CoScoringProjectSupport.supportsCollaborativeWrite("simple_score"))
        XCTAssertTrue(CoScoringProjectSupport.supportsCollaborativeWrite("basketball"))
        XCTAssertTrue(CoScoringProjectSupport.supportsCollaborativeWrite("badminton"))
        XCTAssertTrue(CoScoringProjectSupport.supportsCollaborativeWrite("pingpong_doubles"))
        XCTAssertTrue(CoScoringProjectSupport.supportsCollaborativeWrite("volleyball"))
        XCTAssertTrue(CoScoringProjectSupport.supportsCollaborativeWrite("football"))
        XCTAssertTrue(CoScoringProjectSupport.supportsCollaborativeWrite("tennis"))
        XCTAssertTrue(CoScoringProjectSupport.supportsCollaborativeWrite("billiards"))
    }

    func testBilliardsRoomProjectUsesS1LineAndLegacyWinningScore() throws {
        let setup = SportsSetupResult(team1Name: "红方", team2Name: "蓝方")
        let checkpoint = try XCTUnwrap(
            CoScoreS1CheckpointFactory.checkpoint(gameType: .billiards, setup: setup)
        )
        guard case .line(let initial) = checkpoint.payload else { return XCTFail() }
        XCTAssertEqual(initial.rules, .nonNegative)
        XCTAssertNil(initial.rules.winningScore)
        let encoded = CoScoreS1WireCodec.encode(checkpoint)
        XCTAssertEqual(encoded.codec, "s1-line-v1")
        XCTAssertEqual(encoded.payload["session"]?["gameType"]?.stringValue, "billiards")
        XCTAssertNil(encoded.payload["session"]?["spec"]?["winningScore"])
        XCTAssertEqual(
            CoScoreS1AppGameTypeBridge.coreGameType(for: .billiards, isSingles: true),
            .billiards
        )
        XCTAssertEqual(CoScoringProjectSupport.displayName("billiards"), GameType.billiards.displayName)

        // HarmonyOS legacy billiards room: race-to target in lineSpec.winningScore.
        var payload = try XCTUnwrap(encoded.payload.objectValue)
        var session = try XCTUnwrap(payload["session"]?.objectValue)
        var spec = try XCTUnwrap(session["spec"]?.objectValue)
        spec["maxScore"] = .n(7)
        spec["winningScore"] = .string("7")
        var state = try XCTUnwrap(session["state"]?.objectValue)
        state["leftScore"] = .n(6)
        state["rightScore"] = .n(5)
        session["spec"] = .object(spec)
        session["state"] = .object(state)
        payload["session"] = .object(session)

        let legacy = CoScoreProjectState(codec: "s1-line-v1", payload: .object(payload))
        let restored = try XCTUnwrap(CoScoreS1WireCodec.decode(legacy, gameType: .billiards))
        guard case .line(let legacyState) = restored.payload else { return XCTFail() }
        XCTAssertEqual(legacyState.rules.maximum, 7)
        XCTAssertEqual(legacyState.rules.winningScore, 7)
        XCTAssertFalse(legacyState.finished)

        let finished = try XCTUnwrap(CoScoringS1Bridge.apply(.line(.pointWon(.left)), to: restored))
        guard case .line(let finishedState) = finished.payload else { return XCTFail() }
        XCTAssertEqual(finishedState.leftScore, 7)
        XCTAssertTrue(finishedState.finished)
        XCTAssertEqual(finished.actions.last?["actionType"]?.stringValue, "GAME_END")
        XCTAssertEqual(
            CoScoreS1WireCodec.encode(finished).payload["session"]?["spec"]?["winningScore"]?.intValue,
            7
        )
        XCTAssertNil(CoScoringS1Bridge.apply(.line(.setNames(left: "A", right: "B")), to: restored))
        XCTAssertNil(CoScoringS1Bridge.apply(.line(.exchangeSides), to: restored))
        XCTAssertNil(CoScoringS1Bridge.apply(.line(.finish), to: restored))
        XCTAssertNil(CoScoringS1Bridge.apply(.line(.reset), to: restored))
        XCTAssertNotNil(CoScoringS1Bridge.apply(.line(.adjust(side: .right, delta: -1)), to: restored))
    }

    // Captured from the Android 3.6 project reducers after each accepted operation.
    func testDedicatedCourtTransitionsMatchAndroidWire() throws {
        let data = Data(try fixtureText("android-project-room-transitions").utf8)
        let fixtures = try JSONDecoder().decode(CoScoreJSON.self, from: data)
        for sample in try XCTUnwrap(fixtures["courts"]?.arrayValue) {
            var root = try XCTUnwrap(sample["seed"]?["payload"]?.objectValue)
            let game = try XCTUnwrap(root["session"]?["gameType"]?.stringValue)
            let rules = NativeRoomCourtRules(game: game)
            for row in try XCTUnwrap(sample["transitions"]?.arrayValue) {
                let intent = try XCTUnwrap(row["intent"])
                let type = try XCTUnwrap(intent["type"]?.stringValue)
                let version = try XCTUnwrap(root["session"]?["version"]?.roomInt)
                let seat = root["session"]?["state"]?["currentShooter"]?.stringValue == "RIGHT" ? 1 : 0
                let action: SpecialtyAction
                switch type {
                case "add_arrow":
                    let ring = intent["isMiss"]?.boolValue == true ? -1 : try XCTUnwrap(intent["points"]?.roomInt)
                    action = .sport("arrow_\(ring)", seat, version)
                case "repeat_shoot_off": action = .sport("repeat", 0, version)
                case "resolve_closest": action = .sport("closest", intent["closestSide"]?.stringValue == "RIGHT" ? 1 : 0, version)
                case "record_rally", "record_goal":
                    action = .sport("rally", (intent["winner"] ?? intent["scorer"])?.stringValue == "RIGHT" ? 1 : 0, 1)
                default: return XCTFail("Unexpected Android intent \(type)")
                }
                root = try XCTUnwrap(rules.apply(action, to: root, at: try XCTUnwrap(row["at"]?.roomInt)), "\(game) v\(version)")
                let state = try XCTUnwrap(root["session"]?["state"]?.objectValue)
                for (key, expected) in try XCTUnwrap(row["state"]?.objectValue) {
                    XCTAssertEqual(state[key], expected, "\(game) v\(version) \(key)")
                }
            }
        }
    }

    func testArcheryRoomProgressSurvivesTwoArrowsAndDisplayWire() throws {
        let rules = NativeRoomCourtRules(game: "archery_dual")
        let adapter = NativeSpecialtyAdapter(rules)
        let setup = SportsSetupResult(team1Name: "Red", team2Name: "Blue")
        var root = try XCTUnwrap(rules.seed(setup, at: 1_000))
        for (seat, points) in [(0, 9), (1, 10)] {
            let version = try XCTUnwrap(rules.archeryVersion(root))
            root = try XCTUnwrap(rules.apply(.sport("arrow_\(points)", seat, version), to: root, at: 2_000 + seat))
        }
        let match = try XCTUnwrap(rules.archeryMatch(root))
        XCTAssertEqual(match.leftArrowSum, 9)
        XCTAssertEqual(match.rightArrowSum, 10)
        XCTAssertEqual(match.arrowsLeftThisSet, 1)
        XCTAssertEqual(match.arrowsRightThisSet, 1)

        let display = try XCTUnwrap(adapter.display(.init(codec: rules.codec, payload: .object(root))))
        let wire = try XCTUnwrap(DisplayStateWireCodec.encode(display)?["sportState"] as? [String: Any])
        XCTAssertEqual(wire["archeryArrowsLeftThisSet"] as? Int, 1)
        XCTAssertEqual(wire["archeryArrowsRightThisSet"] as? Int, 1)
        XCTAssertEqual(wire["archeryArrowsPerSet"] as? Int, 3)
        XCTAssertEqual(wire["currentSet"] as? Int, 1)
        XCTAssertEqual(wire["archeryCurrentShooter"] as? String, "team_0")
    }

    /// 只读 / 默认权限下由房主投影下发的多人计分（及 UNO）配色，必须与房主端、Android MULTI_PLAYER_GRID_COLORS 同一顺序：
    /// 红、蓝、绿、橙……（第 3 位玩家=绿 #22C55E，第 4 位=橙 #F59E0B）。
    func testMultiAndUnoRoomProjectionUsesSharedColorOrder() throws {
        let shared = MultiScoreboardStyle.colorfulPalette.map { "#" + $0 }
        for game in ["multi_scoreboard", "uno"] {
            let adapter = try XCTUnwrap(NativeSpecialtyRoomCatalog.adapter(for: game)) as NativeSpecialtyAdapter
            var setup = SportsSetupResult(team1Name: "Red", team2Name: "Blue")
            setup.playerCount = 4
            setup.playerNames = ["A", "B", "C", "D"]
            let seed = try XCTUnwrap(adapter.rules.seed(setup, at: 100))
            let display = try XCTUnwrap(adapter.display(.init(codec: adapter.rules.codec, payload: .object(seed))))
            let players = try XCTUnwrap(display.players)
            XCTAssertEqual(players.count, 4, game)
            XCTAssertEqual(Array(players.prefix(4).compactMap(\.color)), Array(shared.prefix(4)), game)
            XCTAssertEqual(players[2].color, "#22C55E", game)
            XCTAssertEqual(players[3].color, "#F59E0B", game)
        }
    }

    func testFootballProjectionUsesExtraHalfDurationAndInjuryTarget() throws {
        let setup = SportsSetupResult(team1Name: "Red", team2Name: "Blue")
        var checkpoint = try XCTUnwrap(CoScoreS1CheckpointFactory.line(from: setup, gameType: .football, now: 1_000))
        var fields = try XCTUnwrap(checkpoint.settings.footballClock?.objectValue)
        fields["currentHalf"] = .number(4)
        fields["elapsedSeconds"] = .number(540)
        fields["extraTimeHalfLengthSeconds"] = .number(480)
        fields["extraTimeSecondHalfInjurySeconds"] = .number(90)
        checkpoint.settings.footballClock = .object(fields)
        let projected = CoScoreS1Display.displayState(checkpoint: checkpoint, updatedAt: 2_000)
        let clock = try XCTUnwrap(projected.clock)
        XCTAssertEqual(clock.footballHalfLengthMs, 480_000)
        XCTAssertEqual(clock.footballInjuryTargetMs, 90_000)
        let values = try XCTUnwrap(clock.footballPresentation(projectedMs: clock.elapsedMilliseconds, countsDown: false))
        XCTAssertEqual(values.stage, "ET2")
        XCTAssertEqual(values.main, "08:00")
        XCTAssertEqual(values.injury, "+01:00")
    }

    func testFootballClockTransitionsMatchAndroidWire() throws {
        let data = Data(try fixtureText("android-project-room-transitions").utf8)
        let rows = try XCTUnwrap(JSONDecoder().decode(CoScoreJSON.self, from: data)["football"]?.arrayValue)
        var cp = try XCTUnwrap(CoScoreS1WireCodec.decode(.init(codec: "s1-line-v1", payload: rows[0]), gameType: .football))
        let intents: [FootballMatchIntent] = [.pauseClock, .addStoppage(seconds: 60), .undoLastStoppage]
        for (i, intent) in intents.enumerated() {
            let clock = try XCTUnwrap(rows[i + 1]["settings"]?["footballClock"])
            let at = try XCTUnwrap(clock["snapshotAtEpochMs"]?.roomInt)
            cp = try XCTUnwrap(FootballRoomClock.apply(intent, to: cp, at: Int64(at)))
            for (key, value) in try XCTUnwrap(clock.objectValue) {
                XCTAssertEqual(cp.settings.footballClock?[key], value, key)
            }
        }
    }

    func testTennisRoomDisplayCarriesStableSlotsAndDecodesLegacyPlayerIDs() throws {
        let rules = try XCTUnwrap(TennisRoomProject("tennis_doubles"))
        let state = TennisMatchState(leftName: "A", rightName: "B",
            doublesPlayerNames: ["A1", "B1", "A2", "B2"], team1FirstReceiverSlotIndex: 3)
        let project = rules.boardSeed(state: state, completedSets: [])
        let display = try XCTUnwrap(rules.display(project))
        var wire = try XCTUnwrap(DisplayStateWireCodec.encode(display))
        let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
        XCTAssertEqual(decoded.players?.map(\.id), ["team_0_top", "team_1_top", "team_0_bottom", "team_1_bottom"])
        XCTAssertEqual(decoded.sportString("competitionFormat"), "doubles")
        XCTAssertEqual(decoded.sportInt("serverSlotIndex"), 0)
        XCTAssertEqual(decoded.sportInt("receiverSlotIndex"), 3)
        XCTAssertEqual(decoded.sportInt("doublesRotationVersion"), 2)
        var players = try XCTUnwrap(wire["players"] as? [[String: Any]])
        for index in players.indices { players[index]["id"] = "player_\(index)" }
        wire["players"] = players
        var sport = try XCTUnwrap(wire["sportState"] as? [String: Any])
        for key in ["receiverSlotIndex", "doublesRotationVersion", "competitionFormat"] { sport[key] = nil }
        wire["sportState"] = sport
        let legacy = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
        XCTAssertEqual(legacy.players?.map(\.order), [0, 1, 2, 3])
        XCTAssertNil(legacy.sportInt("receiverSlotIndex"))
    }

    func testTennisDoubleKeepsLogicalScoreThroughAndroidSideExchange() throws {
        let data = Data(try fixtureText("android-project-room-transitions").utf8)
        let frames = try XCTUnwrap(JSONDecoder().decode(CoScoreJSON.self, from: data)["tennis"]?.arrayValue)
        let rules = try XCTUnwrap(TennisRoomProject("tennis_doubles"))
        var project = CoScoreProjectState(codec: TennisRoomProject.codec, payload: frames[0])
        for frame in frames.dropFirst() {
            project = try XCTUnwrap(rules.apply(.pointWon(.left), at: 1_800_000_000_000, to: project))
            for key in ["leftName", "rightName", "leftScore", "rightScore", "leftGames", "rightGames",
                        "servingSide", "sidesSwapped", "firstServerNumberInSet", "tiebreakPlayed"] {
                XCTAssertEqual(project.payload["state"]?[key], frame["state"]?[key], key)
            }
        }
    }

    func testBadmintonSetBoundaryAndScoreActionsMatchAndroidWire() throws {
        let data = Data(try fixtureText("android-project-room-transitions").utf8)
        let cases = try XCTUnwrap(JSONDecoder().decode(CoScoreJSON.self, from: data)["badminton"]?.arrayValue)
        for (index, sample) in cases.enumerated() {
            let seed = try XCTUnwrap(sample["seed"])
            var cp = try XCTUnwrap(CoScoreS1WireCodec.decode(.init(codec: "s1-rally-v1", payload: seed), gameType: .badminton))
            let frames = try XCTUnwrap(sample["frames"]?.arrayValue)
            for (step, row) in frames.enumerated() {
                let action = try XCTUnwrap(row["action"])
                let side: MatchSide = action["team"]?.stringValue == "TEAM2" ? .right : .left
                let at = Int64(try XCTUnwrap(action["timestamp"]?.intValue))
                cp = try XCTUnwrap(CoScoringS1Bridge.apply(.rally(.pointWon(side)), to: cp, at: at))
                let encoded = CoScoreS1WireCodec.encode(cp)
                let payload = CoScoreS1WireCodec.unpackProjectScorePayload(encoded.payload)
                let state = try XCTUnwrap(payload?["session"]?["state"])
                for key in ["leftName", "rightName", "leftScore", "rightScore", "leftSets", "rightSets",
                            "servingSide", "firstServerInSet", "sidesSwapped", "finished"] {
                    XCTAssertEqual(state[key], row["state"]?[key], "\(index) / \(step) / \(key)")
                }
                XCTAssertEqual(cp.actions.last, action)
            }
        }
    }

    func testHostRoomRecordUsesConfirmedScoresAndStableID() throws {
        let data = Data(try fixtureText("android-project-room-transitions").utf8)
        let rows = try XCTUnwrap(JSONDecoder().decode(CoScoreJSON.self, from: data)["football"]?.arrayValue)
        let start = try XCTUnwrap(CoScoreS1WireCodec.decode(.init(codec: "s1-line-v1", payload: rows[0]), gameType: .football))
        let point = try XCTUnwrap(FootballRoomClock.apply(.goal(side: .right), to: start, at: 109_000))
        let id = UUID()
        let record = try XCTUnwrap(CoScoringRoomRecord.make(id: id, gameType: "football",
            project: CoScoreS1WireCodec.encode(point), end: Date(timeIntervalSince1970: 110)))
        XCTAssertEqual(record.id, id.uuidString)
        XCTAssertEqual(record.team1FinalScore, 0)
        XCTAssertEqual(record.team2FinalScore, 1)
        XCTAssertEqual(record.detailedActions?.last?.footballPeriod, 1)
        XCTAssertEqual(record.detailedActions?.last?.footballElapsedSeconds, 9)
    }

    func testDoublesParticipantEnvelopeMatchesDisplayedSeats() throws {
        let at: Int64 = 1_800_000_000_000
        var setup = SportsSetupResult(team1Name: "Red", team2Name: "Blue")
        setup.isSingles = false
        setup.team1Player1Name = "A"; setup.team1Player2Name = "B"
        setup.team2Player1Name = "C"; setup.team2Player2Name = "D"
        let checkpoint = try XCTUnwrap(CoScoreS1CheckpointFactory.checkpoint(gameType: .badmintonDoubles, setup: setup))
        let tennis = try XCTUnwrap(TennisRoomProject("tennis_doubles"))
        let pickleball = NativeSpecialtyAdapter(NativeRoomCourtRules(game: "pickleball_doubles"))
        let seed = try XCTUnwrap(pickleball.rules.seed(setup, at: Int(at)))
        let cases = [
            CoScoreS1Display.participants(checkpoint: checkpoint, updatedAt: at),
            tennis.participants(tennis.initial(setup: setup)),
            pickleball.participants(.init(codec: pickleball.rules.codec, payload: .object(seed)))
        ]
        for participants in cases {
            let shared = try XCTUnwrap(participants.first?["metadata"]?["displayState"])
            let players = try XCTUnwrap(shared["players"]?.arrayValue)
            XCTAssertEqual(players.count, 4)
            XCTAssertEqual(Set(players.compactMap { $0["id"]?.stringValue }), Set(participants.compactMap { $0["id"]?.stringValue }))
        }
    }

    func testPickleballRoomProjectionKeepsBothTeamsRowsAfterChangingEnds() throws {
        var setup = SportsSetupResult(team1Name: "Red", team2Name: "Blue")
        setup.isSingles = false
        setup.servingSide = "right"
        setup.team1Player1Name = "A"; setup.team1Player2Name = "B"
        setup.team2Player1Name = "C"; setup.team2Player2Name = "D"
        let rules = NativeRoomCourtRules(game: "pickleball_doubles")
        let initial = try XCTUnwrap(rules.seed(setup, at: 1_000))
        let changed = try XCTUnwrap(rules.applyRally(.exchangeSides, to: initial, at: 2_000))
        for root in [initial, changed] {
            let players = try XCTUnwrap(rules.displayPlayers(root))
            let server = try XCTUnwrap(players.first { $0.isServer == true })
            let frame = try XCTUnwrap(rules.project(root))
            XCTAssertEqual(frame.sport["serverSlotIndex"]?.intValue, server.order)
            XCTAssertEqual(server.id, "player_3")
            XCTAssertEqual(server.name, "D")
            XCTAssertEqual(server.teamID, "team_1")
            XCTAssertEqual(server.slot, "bottom")
            XCTAssertEqual(players.first { $0.id == "player_0" }?.name, "A")
            XCTAssertEqual(players.first { $0.id == "player_0" }?.slot, "top")
            XCTAssertEqual(players.first { $0.id == "player_1" }?.name, "C")
            XCTAssertEqual(players.first { $0.id == "player_1" }?.slot, "top")
            XCTAssertEqual(players.first { $0.id == "player_2" }?.name, "B")
            XCTAssertEqual(players.first { $0.id == "player_2" }?.slot, "bottom")
            XCTAssertEqual(players.first { $0.id == "player_3" }?.name, "D")
            XCTAssertEqual(players.first { $0.id == "player_3" }?.slot, "bottom")
            XCTAssertEqual(Set(players.filter { $0.teamID == "team_1" }.compactMap(\.slot)), ["top", "bottom"])
        }
    }

    func testBadmintonRoomProjectionMovesPartnersWithoutRenamingSeats() throws {
        var doubles = RallyDoublesState.badminton(playerNames: ["A", "C", "B", "D"])
        guard case .badminton(var rotation) = doubles.rotation else { return XCTFail("Missing rotation") }
        rotation.team0CourtOrderSwapped = true
        rotation.serverSlotIndex = 2
        doubles.rotation = .badminton(rotation)
        var setup = SportsSetupResult(team1Name: "Red", team2Name: "Blue")
        setup.isSingles = false
        var checkpoint = try XCTUnwrap(CoScoreS1CheckpointFactory.checkpoint(gameType: .badmintonDoubles, setup: setup))
        guard case .rally(var state) = checkpoint.payload else { return XCTFail("Missing rally") }
        state.doubles = doubles
        for (swapped, side) in [(false, "Left"), (true, "Right")] {
            state.sidesSwapped = swapped
            checkpoint.payload = .rally(state: state)
            let display = CoScoreS1Display.displayState(checkpoint: checkpoint, updatedAt: 1000)
            let players = try XCTUnwrap(display.players)
            let server = try XCTUnwrap(players.first { $0.isServer == true })
            XCTAssertEqual(server.id, "player_2")
            XCTAssertEqual(server.name, "B")
            XCTAssertEqual(server.slot, "top")
            XCTAssertEqual(players.first { $0.id == "player_0" }?.slot, "bottom")
            let wire = try XCTUnwrap(DisplayStateWireCodec.encode(display)?["sportState"] as? [String: Any])
            XCTAssertEqual(wire["doubles\(side)TopName"] as? String, "B")
            XCTAssertEqual(wire["doubles\(side)BottomName"] as? String, "A")
            XCTAssertEqual(wire["serverVisualSlot"] as? String, side.lowercased() + "_top")
        }
    }

    func testBadmintonRoomWirePreservesConfirmedOpeningCourtForAndroid() throws {
        var setup = SportsSetupResult(team1Name: "Red", team2Name: "Blue")
        setup.isSingles = false
        var checkpoint = try XCTUnwrap(CoScoreS1CheckpointFactory.checkpoint(gameType: .badmintonDoubles, setup: setup))
        guard case .rally(let state) = checkpoint.seed else { return XCTFail("Missing rally") }
        let confirmed = BadmintonOpeningCourt(blueSwapped: true).applying(to: state)
        checkpoint.seed = .rally(state: confirmed)
        checkpoint.payload = checkpoint.seed
        let wire = CoScoreS1WireCodec.encode(checkpoint)
        let payload = CoScoreS1WireCodec.unpackProjectScorePayload(wire.payload)
        XCTAssertEqual(payload?["settings"]?["openingTeam0CourtOrderSwapped"]?.boolValue, false)
        XCTAssertEqual(payload?["settings"]?["openingTeam1CourtOrderSwapped"]?.boolValue, true)
        XCTAssertEqual(payload?["settings"]?["confirmedBadmintonOpeningCourt"]?.boolValue, true)
    }

    private func rallyDoubles(of checkpoint: CoScoreS1Checkpoint) throws -> RallyDoublesState {
        guard case .rally(let state) = checkpoint.payload, let doubles = state.doubles else {
            throw XCTSkip("Missing doubles lineup")
        }
        return doubles
    }

    /// 加入端解码发起端 wire 后，羽毛球 / 乒乓球双打保持默认站位：
    /// 红 A 上 / 红 B 下、蓝 A 上 / 蓝 B 下，不出现蓝队上下相反。
    func testDoublesWireRoundTripKeepsHostDefaultOrderOnJoiner() throws {
        for gameType: ScoreCore.GameType in [.badmintonDoubles, .pingpongDoubles] {
            var setup = SportsSetupResult(team1Name: "Red", team2Name: "Blue")
            setup.isSingles = false
            setup.team1Player1Name = "Red A"
            setup.team1Player2Name = "Red B"
            setup.team2Player1Name = "Blue A"
            setup.team2Player2Name = "Blue B"
            let checkpoint = try XCTUnwrap(CoScoreS1CheckpointFactory.checkpoint(gameType: gameType, setup: setup))
            let decoded = try XCTUnwrap(CoScoreS1WireCodec.decode(
                CoScoreS1WireCodec.encode(checkpoint), gameType: gameType))
            let doubles = try rallyDoubles(of: decoded)
            let left = RallyDoublesDisplayState.resolve(doubles: doubles, logicalSide: .left, screenSide: .left, mirrorsPickleballRightCourt: false)
            let right = RallyDoublesDisplayState.resolve(doubles: doubles, logicalSide: .right, screenSide: .right, mirrorsPickleballRightCourt: false)
            XCTAssertEqual(doubles.playerNames[left.topPlayerIndex], "Red A")
            XCTAssertEqual(doubles.playerNames[left.bottomPlayerIndex], "Red B")
            XCTAssertEqual(doubles.playerNames[right.topPlayerIndex], "Blue A")
            XCTAssertEqual(doubles.playerNames[right.bottomPlayerIndex], "Blue B")
        }
    }

    /// 发起端确认过的羽毛球开场站位（蓝队上下互换）必须随 wire 到达加入端，
    /// 加入端按同一基线镜像显示：蓝 B 上 / 蓝 A 下。
    func testBadmintonJoinerMirrorsConfirmedOpeningCourtOrder() throws {
        var setup = SportsSetupResult(team1Name: "Red", team2Name: "Blue")
        setup.isSingles = false
        setup.team1Player1Name = "Red A"
        setup.team1Player2Name = "Red B"
        setup.team2Player1Name = "Blue A"
        setup.team2Player2Name = "Blue B"
        var checkpoint = try XCTUnwrap(CoScoreS1CheckpointFactory.checkpoint(gameType: .badmintonDoubles, setup: setup))
        guard case .rally(let seed) = checkpoint.seed else { return XCTFail("Missing rally seed") }
        let confirmed = BadmintonOpeningCourt(blueSwapped: true).applying(to: seed)
        checkpoint.seed = .rally(state: confirmed)
        checkpoint.payload = checkpoint.seed
        let decoded = try XCTUnwrap(CoScoreS1WireCodec.decode(
            CoScoreS1WireCodec.encode(checkpoint), gameType: .badmintonDoubles))
        let doubles = try rallyDoubles(of: decoded)
        let right = RallyDoublesDisplayState.resolve(doubles: doubles, logicalSide: .right, screenSide: .right)
        XCTAssertEqual(doubles.playerNames[right.topPlayerIndex], "Blue B")
        XCTAssertEqual(doubles.playerNames[right.bottomPlayerIndex], "Blue A")
    }

    func testSimpleScoreRejectsNonAtomicLocalMutations() throws {
        let checkpoint = try XCTUnwrap(
            CoScoreS1WireCodec.decode(try fixture("android-s1-line-v1"), gameType: .simpleScore)
        )
        XCTAssertNil(CoScoringS1Bridge.apply(.line(.setNames(left: "A", right: "B")), to: checkpoint))
        XCTAssertNil(CoScoringS1Bridge.apply(.line(.exchangeSides), to: checkpoint))
        XCTAssertNil(CoScoringS1Bridge.apply(.line(.finish), to: checkpoint))
        XCTAssertNil(CoScoringS1Bridge.apply(.line(.reset), to: checkpoint))
        XCTAssertNotNil(CoScoringS1Bridge.apply(.line(.pointWon(.left)), to: checkpoint))
        XCTAssertNotNil(CoScoringS1Bridge.apply(.line(.adjust(side: .right, delta: -1)), to: checkpoint))
    }
}
