import XCTest
@testable import jifen

@MainActor
final class PingPongDoublesReceiverIndicatorTests: XCTestCase {
    private func makeState(
        gameType: String = "pingpong_doubles",
        swapped: Bool = false,
        receiverSlotIndex: Int? = 1,
        receiverHidden: Bool? = nil,
        serverHidden: Bool? = nil,
        ended: Bool = false
    ) -> ScoreboardDisplayState {
        var profile = ScoreboardStyleProfileV2.default(for: ScoreboardStyleID(rawValue: "pingpong_doubles"))
        profile.receiverIndicatorHidden = receiverHidden == true
        profile.serverIndicatorHidden = serverHidden == true
        let snapshot = ScoreboardAppearanceSnapshot(
            theme: .defaultTheme,
            styleProfileV2: profile,
            font: .default,
            keepScreenOn: false,
            immersiveMode: false,
            touchGuard: false,
            doubleTapSubtract: false
        )
        var appearance = ScoreboardDisplayAppearance(snapshot: snapshot)
        appearance.style?.receiverIndicatorHidden = receiverHidden
        appearance.style?.serverIndicatorHidden = serverHidden
        var sportState: [String: ScoreboardDisplayValue] = [
            "team0ScreenSide": .string(swapped ? "right" : "left")
        ]
        if let receiverSlotIndex { sportState["receiverSlotIndex"] = .integer(receiverSlotIndex) }
        let players: [ScoreboardDisplayPlayer] = swapped ? [
            .init(id: "left_top", name: "B1", teamID: "team_1", slot: "top", order: 1),
            .init(id: "right_top", name: "A1", teamID: "team_0", slot: "top", order: 0),
            .init(id: "left_bottom", name: "B2", teamID: "team_1", slot: "bottom", order: 3),
            .init(id: "right_bottom", name: "A2", teamID: "team_0", slot: "bottom", order: 2)
        ] : [
            .init(id: "left_top", name: "A1", teamID: "team_0", slot: "top", order: 0),
            .init(id: "right_top", name: "B1", teamID: "team_1", slot: "top", order: 1),
            .init(id: "left_bottom", name: "A2", teamID: "team_0", slot: "bottom", order: 2),
            .init(id: "right_bottom", name: "B2", teamID: "team_1", slot: "bottom", order: 3)
        ]
        return ScoreboardDisplayState(
            gameType: gameType,
            orientation: .landscape,
            layoutKind: .doublesCourt,
            teams: [.init(id: "team_0", name: "A", score: 3, sets: 0, order: 0),
                    .init(id: "team_1", name: "B", score: 2, sets: 0, order: 1)],
            matchTitle: "",
            players: players,
            sportState: sportState,
            appearance: appearance,
            result: ended ? ScoreboardDisplayResult(ended: true, winnerID: "team_0", finalScores: [:]) : nil,
            updatedAt: 1
        )
    }

    func testCapabilityOnlyDeclaredForPingPongDoubles() throws {
        let pingPong = try XCTUnwrap(ScoreboardStyleV2Registry.capabilities(for: ScoreboardStyleID(rawValue: "pingpong_doubles")))
        XCTAssertTrue(pingPong.supportsReceiverIndicator)
        XCTAssertTrue(pingPong.supportsServerIndicator)
        for other in ["pingpong", "badminton_doubles", "tennis_doubles", "pickleball_doubles", "foosball_doubles"] {
            let caps = try XCTUnwrap(ScoreboardStyleV2Registry.capabilities(for: ScoreboardStyleID(rawValue: other)))
            XCTAssertFalse(caps.supportsReceiverIndicator, "\(other) 不应显示接发人开关")
        }
    }

    func testReceiverIndicatorSurvivesNormalizeProfileAndWire() throws {
        var profile = ScoreboardStyleProfileV2.default(for: ScoreboardStyleID(rawValue: "pingpong_doubles"))
        XCTAssertFalse(profile.receiverIndicatorHidden)
        profile.receiverIndicatorHidden = true
        XCTAssertTrue(profile.normalized().receiverIndicatorHidden)

        let restored = try JSONDecoder().decode(ScoreboardStyleProfileV2.self, from: JSONEncoder().encode(profile))
        XCTAssertTrue(restored.receiverIndicatorHidden)

        let style = ScoreboardDisplayStyle(profile: restored, fontCode: "digital")
        XCTAssertEqual(style.receiverIndicatorHidden, true)
        XCTAssertEqual(style.projected(team0OnRight: true).receiverIndicatorHidden, true)

        var state = makeState()
        state.appearance.style?.receiverIndicatorHidden = true
        let codec = try XCTUnwrap(DisplayStateWireCodec.encode(state))
        let transport = try JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: codec)) as! [String: Any]
        let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(transport))
        XCTAssertEqual(decoded.appearance.style?.receiverIndicatorHidden, true)
        XCTAssertEqual(decoded.sportInt("receiverSlotIndex"), 1)
    }

    func testReceiverIndicatorNilWireFieldStaysOmitted() throws {
        var state = makeState()
        state.appearance.style?.receiverIndicatorHidden = nil
        let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state))
        let style = try XCTUnwrap((wire["appearance"] as? [String: Any])?["style"] as? [String: Any])
        XCTAssertNil(style["receiverIndicatorHidden"])
        XCTAssertNil(state.appearance.style?.receiverIndicatorHidden)
    }

    func testPhotoThemeAndThemeSwitchKeepReceiverSwitch() {
        var draft = ScoreboardStyleProfileV2.default(for: ScoreboardStyleID(rawValue: "pingpong_doubles"))
        draft.receiverIndicatorHidden = true
        var photo = ScoreboardStyleProfileV2.photoTheme(for: ScoreboardStyleID(rawValue: "pingpong_doubles"))
        photo.receiverIndicatorHidden = draft.receiverIndicatorHidden
        XCTAssertTrue(photo.receiverIndicatorHidden)
        XCTAssertTrue(photo.isPhotoTheme)
    }

    func testScreenTargetFollowsLogicalSlotSwapAndTopRow() {
        let unswappedPlayers: [ScoreboardDisplayPlayer] = [
            .init(id: "lt", name: "A1", teamID: "team_0", slot: "top", order: 0),
            .init(id: "rt", name: "B1", teamID: "team_1", slot: "top", order: 1),
            .init(id: "lb", name: "A2", teamID: "team_0", slot: "bottom", order: 2),
            .init(id: "rb", name: "B2", teamID: "team_1", slot: "bottom", order: 3)
        ]
        XCTAssertEqual(RallyReceiverIndicator.screenTarget(gameType: "pingpong_doubles", receiverSlotIndex: 1,
            team0ScreenSide: "left", players: unswappedPlayers), RallyReceiverIndicator.ScreenTarget(isLeft: false, topRow: true))
        XCTAssertEqual(RallyReceiverIndicator.screenTarget(gameType: "pingpong_doubles", receiverSlotIndex: 2,
            team0ScreenSide: "left", players: unswappedPlayers), RallyReceiverIndicator.ScreenTarget(isLeft: true, topRow: false))
        // 换边后 team_0 在右：槽位 1（team_1 上行）落到屏幕左上行，槽位 2（team_0 下行）落到屏幕右下行。
        XCTAssertEqual(RallyReceiverIndicator.screenTarget(gameType: "pingpong_doubles", receiverSlotIndex: 1,
            team0ScreenSide: "right", players: unswappedPlayers), RallyReceiverIndicator.ScreenTarget(isLeft: true, topRow: true))
        XCTAssertEqual(RallyReceiverIndicator.screenTarget(gameType: "pingpong_doubles", receiverSlotIndex: 2,
            team0ScreenSide: "right", players: unswappedPlayers), RallyReceiverIndicator.ScreenTarget(isLeft: false, topRow: false))
        // 缺失 players 时回落到槽位奇偶。
        XCTAssertEqual(RallyReceiverIndicator.screenTarget(gameType: "pingpong_doubles", receiverSlotIndex: 3,
            team0ScreenSide: "right", players: nil), RallyReceiverIndicator.ScreenTarget(isLeft: true, topRow: false))
        XCTAssertNil(RallyReceiverIndicator.screenTarget(gameType: "badminton_doubles", receiverSlotIndex: 1,
            team0ScreenSide: "left", players: unswappedPlayers))
        XCTAssertNil(RallyReceiverIndicator.screenTarget(gameType: "pingpong_doubles", receiverSlotIndex: nil,
            team0ScreenSide: "left", players: unswappedPlayers))
    }

    func testVisibilityGatesUseServerMasterSwitchAndEnded() {
        XCTAssertTrue(RallyReceiverIndicator.isVisible(gameType: "pingpong_doubles", ended: false,
            serverIndicatorHidden: false, receiverIndicatorHidden: false))
        XCTAssertFalse(RallyReceiverIndicator.isVisible(gameType: "pingpong_doubles", ended: true,
            serverIndicatorHidden: false, receiverIndicatorHidden: false))
        XCTAssertFalse(RallyReceiverIndicator.isVisible(gameType: "pingpong_doubles", ended: false,
            serverIndicatorHidden: true, receiverIndicatorHidden: false))
        XCTAssertFalse(RallyReceiverIndicator.isVisible(gameType: "pingpong_doubles", ended: false,
            serverIndicatorHidden: false, receiverIndicatorHidden: true))
        XCTAssertFalse(RallyReceiverIndicator.isVisible(gameType: "pingpong", ended: false,
            serverIndicatorHidden: false, receiverIndicatorHidden: false))
        // 旧帧缺失字段按默认显示处理。
        XCTAssertTrue(RallyReceiverIndicator.isVisible(gameType: "pingpong_doubles", ended: false,
            serverIndicatorHidden: nil, receiverIndicatorHidden: nil))
    }

    func testCastAndPhotoProjectionRespectSwapHiddenAndFinish() {
        // 槽位 1（team_1 上行），未换边 → 屏幕右上行。
        let normal = makeState(swapped: false, receiverSlotIndex: 1)
        XCTAssertEqual(RallyReceiverIndicator.screenTarget(from: normal), RallyReceiverIndicator.ScreenTarget(isLeft: false, topRow: true))
        XCTAssertEqual(ScoreboardPhotoProjection.receiverLeft(normal), false)
        // 换边后 → 屏幕左上行。
        let swapped = makeState(swapped: true, receiverSlotIndex: 1)
        XCTAssertEqual(RallyReceiverIndicator.screenTarget(from: swapped), RallyReceiverIndicator.ScreenTarget(isLeft: true, topRow: true))
        XCTAssertEqual(ScoreboardPhotoProjection.receiverLeft(swapped), true)
        // 完赛、发球指示总开关关闭或接发开关关闭都隐藏。
        XCTAssertNil(RallyReceiverIndicator.screenTarget(from: makeState(ended: true)))
        XCTAssertNil(RallyReceiverIndicator.screenTarget(from: makeState(serverHidden: true)))
        XCTAssertNil(RallyReceiverIndicator.screenTarget(from: makeState(receiverHidden: true)))
        // 其他项目不出现接发标记。
        XCTAssertNil(RallyReceiverIndicator.screenTarget(from: makeState(gameType: "badminton_doubles")))
    }

    func testReceiverMarkerColorFollowsServerIndicatorStyle() {
        XCTAssertEqual(RallyReceiverIndicator.colorHex(serverIndicatorStyle: "sport", serverIndicatorColorHex: "FF9500"), "#F2F2F2")
        XCTAssertEqual(RallyReceiverIndicator.colorHex(serverIndicatorStyle: "arrow", serverIndicatorColorHex: "FF9500"), "FF9500")
        XCTAssertEqual(RallyReceiverIndicator.colorHex(serverIndicatorStyle: "arrow", serverIndicatorColorHex: nil), "#30D158")
    }

    func testReceiverPreferencePersistsPerStyle() {
        let preferences = PreferencesManager.shared
        let first = ScoreboardStyleID(rawValue: "style_receiver_test_\(UUID().uuidString)")
        let second = ScoreboardStyleID(rawValue: "style_receiver_test_\(UUID().uuidString)")
        defer {
            preferences.resetScoreboardStyleProfileV2(for: first)
            preferences.resetScoreboardStyleProfileV2(for: second)
        }
        var profile = ScoreboardStyleProfileV2.default(for: first)
        profile.receiverIndicatorHidden = true
        preferences.setScoreboardStyleProfileV2(profile, for: first)
        XCTAssertTrue(preferences.scoreboardStyleProfileV2(for: first).receiverIndicatorHidden)
        XCTAssertFalse(preferences.scoreboardStyleProfileV2(for: second).receiverIndicatorHidden)
    }
}