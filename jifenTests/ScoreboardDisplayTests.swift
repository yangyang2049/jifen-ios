import XCTest
import SwiftUI
import ScoreCore
@testable import jifen

@MainActor
final class ScoreboardDisplayTests: XCTestCase {
    func testDoublesWireMirrorsOnlyLogicalRows() {
        let logical = ScoreboardDisplayPlayer(id: "team_0_top", name: "A", teamID: "team_0", slot: "top", order: 0)
        XCTAssertTrue(logical.isTopOnDisplay(isLeft: true))
        XCTAssertFalse(logical.isTopOnDisplay(isLeft: false))
        let visual = ScoreboardDisplayPlayer(id: "right_top", name: "B", teamID: "team_1", slot: "bottom", order: 1)
        XCTAssertTrue(visual.isTopOnDisplay(isLeft: false))
        let received = RallyReceiverIndicator.screenTarget(gameType: "pingpong_doubles",
            receiverSlotIndex: 0, team0ScreenSide: "right", players: [logical])
        XCTAssertEqual(received?.isLeft, false)
        XCTAssertEqual(received?.topRow, false)
    }

    func testLiveGridWire() throws {
        let people: [[String: Any]] = [26, -6, -8, -12].enumerated().map { index, score in
            ["id": "player_\(index)", "order": index, "name": "P\(index)", "score": score]
        }
        var wire: [String: Any] = ["schemaVersion": 1, "gameType": "mahjong", "layoutKind": "multi_grid",
            "orientation": "landscape", "updatedAt": 1_788_508_800_000, "teams": [], "players": people]
        let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
        XCTAssertEqual(decoded.players?.compactMap(\.score), [26, -6, -8, -12])
        let encoded = try XCTUnwrap(DisplayStateWireCodec.encode(decoded))
        XCTAssertEqual(DisplayStateWireCodec.decode(encoded)?.players?.map(\.id), people.compactMap { $0["id"] as? String })
        wire["layoutKind"] = "two_side"
        XCTAssertNil(DisplayStateWireCodec.decode(wire))
        wire["layoutKind"] = "multi_grid"
        wire["players"] = []
        XCTAssertNil(DisplayStateWireCodec.decode(wire))
    }

    func testSnookerBreaksOnWireUseScreenPositions() throws {
        for side in ["left", "right"] {
            let wire: [String: Any] = ["schemaVersion": 1, "gameType": "snooker", "layoutKind": "two_side",
                "updatedAt": 1, "teams": [["id": "team_0", "score": 42], ["id": "team_1", "score": 36]],
                "sportState": ["team0ScreenSide": side, "snookerLeftBreak": 12, "snookerRightBreak": 0]]
            let state = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
            XCTAssertEqual(state.sportInt("snookerLeftBreak"), side == "right" ? 0 : 12)
            XCTAssertEqual(state.sportInt("snookerRightBreak"), side == "right" ? 12 : 0)
            let encoded = try XCTUnwrap(DisplayStateWireCodec.encode(state)?["sportState"] as? [String: Any])
            XCTAssertEqual(encoded["snookerLeftBreak"] as? Int, 12)
            XCTAssertEqual(encoded["snookerRightBreak"] as? Int, 0)
        }
    }

    func testSwappedWireKeepsScoresWithTeamsAndRespectsVisualOverrides() throws {
        for sport in ["archery_dual", "snooker", "boxing", "volleyball"] {
            let wire: [String: Any] = ["schemaVersion": 1, "gameType": sport, "layoutKind": "two_side",
                "updatedAt": 1, "teams": [["id": "team_0", "score": 27], ["id": "team_1", "score": 25]],
                "sportState": ["team0ScreenSide": "right"]]
            var state = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
            XCTAssertEqual(state.displayScore(forVisualIndex: 0), "25", sport)
            XCTAssertEqual(state.displayScore(forVisualIndex: 1), "27", sport)
            state.sportState?["leftDisplayScore"] = .string("10+")
            XCTAssertEqual(state.displayScore(forVisualIndex: 0), "10+", sport)
        }
    }


    /// Native SwiftUI captures; the export keeps the requested size and the green set-score
    /// digits render as a thin band inside both cards' score rows (export pixel scan).
    func testPhotoScoreHeightNativeSnapshots() throws {
        let scenarios: [(String, CGSize, Bool, DynamicTypeSize)] = [
            ("landscape_title", CGSize(width: 780, height: 360), true, .large),
            ("receiving_display", CGSize(width: 974, height: 440), true, .large),
            ("portrait_title", CGSize(width: 360, height: 780), true, .large),
            ("square", CGSize(width: 600, height: 600), false, .large),
            ("short_preview", CGSize(width: 780, height: 120), true, .large),
            ("very_short_preview", CGSize(width: 640, height: 80), false, .large),
            ("accessibility", CGSize(width: 780, height: 360), true, .accessibility5)
        ]
        for (name, size, hasTitle, dynamicType) in scenarios {
            let content = ScoreboardPhotoScene(
                left: .init(name: "繁體中文 XYZ", score: "10", sets: "8", color: .black, setsColor: .green, badgeKind: "game"),
                right: .init(name: "简体中文 ABC", score: "1", sets: "1", color: .black, setsColor: .green),
                title: hasTitle ? "样式同步 Style 繁體" : nil,
                backdrop: .init(dim: 0.8, panelOpacity: 1),
                servingLeft: name != "receiving_display", servingColor: .purple,
                indicatorStyle: name == "receiving_display" ? "sport" : "arrow"
            ).frame(width: size.width, height: size.height).environment(\.dynamicTypeSize, dynamicType)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 1
            let image = try XCTUnwrap(renderer.uiImage)
            XCTAssertEqual(image.size, size)
            let green = try greenSetScorePixels(in: image)
            XCTAssertGreaterThan(green.count, 0, "\(name): 局分绿字没有渲染")
            XCTAssertGreaterThan(green.left, 0, "\(name): 左侧卡片缺少局分绿字")
            XCTAssertGreaterThan(green.right, 0, "\(name): 右侧卡片缺少局分绿字")
            XCTAssertFalse(green.rowRuns.isEmpty, "\(name): 局分绿字没有形成连续行带")
            XCTAssertTrue(green.rowRuns.allSatisfy { $0 < Int(size.height * 0.3) },
                "\(name): 绿色像素散布高度 \(green.rowRuns) 超出局分栏（卡片几何异常）")
            let attachment = XCTAttachment(image: image)
            attachment.name = "photo_height_\(name)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    /// 局分绿字的像素分布：总数、左右半区计数与绿色行的连续行带厚度。
    /// 背景照片被 dim(0.8) 压暗后单通道最大 51，绿字判定阈值 100 留出两倍余量。
    private func greenSetScorePixels(in image: UIImage)
        throws -> (count: Int, left: Int, right: Int, rowRuns: [Int]) {
        let cgImage = try XCTUnwrap(image.cgImage)
        let width = cgImage.width
        let height = cgImage.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        var count = 0
        var left = 0
        var right = 0
        var greenRows = [Bool](repeating: false, count: height)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                let red = Int(pixels[offset])
                let green = Int(pixels[offset + 1])
                let blue = Int(pixels[offset + 2])
                guard green > 100, green - red > 80, green - blue > 80 else { continue }
                count += 1
                if x < width / 2 { left += 1 } else { right += 1 }
                greenRows[y] = true
            }
        }
        var rowRuns: [Int] = []
        var current = 0
        for hasGreen in greenRows {
            if hasGreen { current += 1 } else if current > 0 { rowRuns.append(current); current = 0 }
        }
        if current > 0 { rowRuns.append(current) }
        return (count, left, right, rowRuns)
    }

    /// Render the real local board with the Duo portrait safe area, including
    /// an in-place window resize. Attachments require visual acceptance.
    func testAuditMultiScoreDuoSafeAreaSnapshots() throws {
        let preferences = PreferencesManager.shared
        let previousStyle = preferences.multiScoreboardStyle
        let layoutKey = "multi_scoreboard_use_landscape_layout"
        let previousLayout = UserDefaults.standard.object(forKey: layoutKey)
        UserDefaults.standard.set(false, forKey: layoutKey)
        preferences.multiScoreboardStyle = .init(mode: .solid, solidColor: .paper)
        defer {
            preferences.multiScoreboardStyle = previousStyle
            if let previousLayout { UserDefaults.standard.set(previousLayout, forKey: layoutKey) }
            else { UserDefaults.standard.removeObject(forKey: layoutKey) }
        }
        let names = (1...50).map { "Player \($0)" }
        let board = MultiScoreboardView(defaultPlayerCount: 50, initialSetup: .init(
            team1Name: "A", team2Name: "B", playerCount: 50, playerNames: names
        ))
        let window = UIWindow()
        let hosting = UIHostingController(rootView: board.environment(\.colorScheme, .light))
        window.rootViewController = hosting
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        // additionalSafeAreaInsets 叠加在窗口自身安全区之上。清理基准只在首个场景可靠：
        // 一旦施加过非零 inset，UIKit 在后续场景仍会报出上一次的值（本机实测把
        // additionalSafeAreaInsets 归零后 top 仍是 86），所以首个场景断言精确值，
        // 其余场景只断言「请求的 inset 确实生效」——真正的回归（inset 未应用）会让 top 掉回窗口基准值。
        var baseTop: CGFloat = 0
        for (index, scenario) in [
            ("duo_portrait_top86", CGSize(width: 669, height: 951), CGFloat(86)),
            ("duo_landscape_top86", CGSize(width: 951, height: 669), CGFloat(86)),
            ("duo_portrait_return_top86", CGSize(width: 669, height: 951), CGFloat(86))
        ].enumerated() {
            let (name, size, top) = scenario
            window.frame = CGRect(origin: .zero, size: size)
            hosting.view.frame = window.bounds
            // 基准只在首个场景（尚未施加过 inset）量取，见上方说明。
            hosting.additionalSafeAreaInsets = .zero
            hosting.view.setNeedsLayout()
            hosting.view.layoutIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            if index == 0 { baseTop = hosting.view.safeAreaInsets.top }
            hosting.additionalSafeAreaInsets = UIEdgeInsets(top: top, left: 0, bottom: 0, right: 0)
            hosting.view.setNeedsLayout()
            hosting.view.layoutIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            let appliedTop = hosting.view.safeAreaInsets.top
            if index == 0 {
                // 首个场景：窗口基准 2pt + 请求 86pt = 88pt。
                XCTAssertEqual(appliedTop, baseTop + top, accuracy: 1,
                    "\(name): Duo 安全区未按 基准+请求 应用（基准 \(baseTop)，实测 \(appliedTop)）")
            } else {
                XCTAssertGreaterThanOrEqual(appliedTop, top - 1,
                    "\(name): 请求的 Duo 安全区 \(top) 没有生效（基准 \(baseTop)，实测 \(appliedTop)）")
            }
            print("MULTI_SAFEAREA_NATIVE \(name) window=\(window.bounds) base=\(baseTop) safe=\(hosting.view.safeAreaInsets)")
            let image = UIGraphicsImageRenderer(size: size).image { _ in
                hosting.view.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let attachment = XCTAttachment(image: image)
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    /// Production SwiftUI views rendered for the nine-ball visual acceptance matrix.
    func testAuditNineBallNativeLayoutSnapshots() throws {
        let watchLink = PhoneWatchLinkService(
            transport: FakeWatchLinkTransport(),
            contextStore: InMemoryLinkDataStore(),
            outboxStore: InMemoryLinkDataStore()
        )
        let longNames = ["玩家一 ABCDEFG", "玩家二 ABCDEFG", "玩家三 ABCDEFG", "玩家四 ABCDEFG"]
        let setups: [(String, CGFloat, ColorScheme, SportsSetupResult)] = [
            ("folk_four", 375, .light, .init(team1Name: longNames[0], team2Name: longNames[1], playerCount: 4, playerNames: longNames)),
            ("tournament", 375, .light, .init(team1Name: longNames[0], team2Name: longNames[1], nineBallRuleFamily: "tournament", nineBallTotalRacks: 3)),
            ("folk_dark", 320, .dark, .init(team1Name: "A", team2Name: "B"))
        ]
        for (name, width, scheme, setup) in setups {
            let size = CGSize(width: width, height: 667)
            let content = CenteredSetupDialogContainer(onBackdropTap: {}) { maximum in
                NineBallSetupDialogView(initialSetup: setup, maxDialogHeight: maximum, onConfirm: { _ in }, onCancel: {})
            }
            .environment(watchLink)
            .environment(\.colorScheme, scheme)
            .frame(width: size.width, height: size.height)
            try attachNineBallNativeView(content, size: size, name: "nine_ball_setup_\(name)")
        }
        for width in [CGFloat(375), 768] {
            let size = CGSize(width: width, height: width == 375 ? 3500 : 2600)
            try attachNineBallNativeView(NavigationStack { NineBallRulesView() },
                size: size, name: "nine_ball_rules_\(Int(width))")
        }
    }

    private func attachNineBallNativeView<Content: View>(_ content: Content, size: CGSize, name: String) throws {
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        let controller = UIHostingController(rootView: content)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.frame = window.bounds
        controller.view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            controller.view.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let data = try XCTUnwrap(image.pngData())
        XCTAssertGreaterThan(data.count, 10_000)
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        window.isHidden = true
    }

    func testSharedScoresShrinkAndRecoverTogetherOnScreen() throws {
        let size = CGSize(width: 360, height: 100)
        func row(_ text: String) -> some View {
            HStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { index in
                    Text(index == 3 ? text : "8")
                        .font(.system(size: 58, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .sharedScoreSize(58)
                        .frame(width: 90, height: 100)
                }
            }.background(.black).scoreSizeGroup()
        }
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        let controller = UIHostingController(rootView: row("8"))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        func heights(_ text: String) throws -> [Int] {
            controller.rootView = row(text)
            controller.view.layoutIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                controller.view.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: true)
            }
            let context = try XCTUnwrap(CGContext(data: nil, width: 360, height: 100, bitsPerComponent: 8,
                bytesPerRow: 360, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.draw(try XCTUnwrap(image.cgImage), in: CGRect(origin: .zero, size: size))
            let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            var result = [Int](repeating: 0, count: 4)
            for cell in 0..<4 {
                for y in 0..<100 {
                    let offset = y * 360 + cell * 90
                    if (0..<90).contains(where: { pixels[offset + $0] > 128 }) { result[cell] += 1 }
                }
            }
            print("Shared score ink heights for \(text) = \(result)")
            XCTAssertGreaterThan(result.min() ?? 0, 10)
            XCTAssertLessThanOrEqual((result.max() ?? 0) - (result.min() ?? 0), 1)
            return result
        }
        let normal = try heights("8")
        let fitted = try heights("8888")
        XCTAssertLessThan(fitted[0], normal[0] - 10)
        XCTAssertEqual(try heights("8"), normal)
    }

    func testUnoSeriesProgressSurvivesTheDisplayWire() throws {
        var state = fixture(gameID: "uno", score: 42)
        state.sportState = [
            "currentSet": .integer(2),
            "unoRoundCount": .integer(7),
            "unoGameWins": .integers([0, 1])
        ]
        let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state))
        let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
        XCTAssertEqual(decoded.sportState, state.sportState)
    }

    func testArcheryProgressFloatsBetweenSetScoresOnSwap() throws {
        for projection in [ScoreboardExternalProjection.localProjection, .synchronizedDisplay] {
            func model(_ progress: [String: ScoreboardDisplayValue]) throws -> DisplayTwoSideRenderModel {
                var state = fixture(gameID: "archery_dual", score: 27)
                state.sportState = ["team0ScreenSide": .string("right"), "archeryCurrentShooter": .string("team_0")]
                    .merging(progress) { _, value in value }
                return try XCTUnwrap(DisplayPanelProjection(state: state, projection: projection)
                    .twoSideModel(for: .twoSide, viewport: CGSize(width: 1280, height: 720)))
            }
            let legacy = try model([:])
            let live = try model(["currentSet": .integer(3), "archeryArrowsPerSet": .integer(6),
                                  "archeryArrowsLeftThisSet": .integer(3), "archeryArrowsRightThisSet": .integer(3)])
            XCTAssertNil(legacy.bottomSportInfoMaxWidth)
            XCTAssertNotNil(live.bottomSportInfoMaxWidth)
            XCTAssertTrue(live.sportInfoText.contains("6/12"))
            XCTAssertTrue(live.serverShowRight)
            XCTAssertEqual(live.contentTopInset, legacy.contentTopInset)
            XCTAssertEqual(live.contentBottomInset, legacy.contentBottomInset)
        }
    }

    func testNineBallRackIsFloatingForLocalAndSyncedBoards() throws {
        for projection in [ScoreboardExternalProjection.localProjection, .synchronizedDisplay] {
            func model(_ rack: Int, version: Int = 3, family: String = "folk") throws -> DisplayTwoSideRenderModel {
                var state = fixture(gameID: "nine_ball", score: 7)
                state.sportState = [
                    "chaseRuleVersion": .integer(version), "chaseRuleFamily": .string(family),
                    "chaseTotalRacks": .integer(10), "chaseRoundNumber": .integer(rack),
                    "chaseLeftCounts": .integers([0, 1, 0, 0, 0, 0, 0])
                ]
                return try XCTUnwrap(DisplayPanelProjection(state: state, projection: projection)
                    .twoSideModel(for: .twoSide, viewport: CGSize(width: 667, height: 375)))
            }
            let classic = try model(1, version: 1)
            XCTAssertEqual(classic.sportInfoText, "")
            let folk = try model(2)
            XCTAssertEqual(folk.sportInfoText, NineBallChaseText.rackLabel(2))
            XCTAssertEqual(folk.contentTopInset, classic.contentTopInset)
            XCTAssertGreaterThan(folk.chaseStatsBandHeight, 0)
            XCTAssertEqual(folk.contentBottomInset, folk.chaseStatsBandHeight)
            XCTAssertEqual(try model(2, family: "tournament").sportInfoText, "2/10")
            XCTAssertEqual(try model(11, family: "tournament").sportInfoText, NineBallChaseText.rackLabel(11))
        }
    }

    func testNineBallLocalTableKeepsShortRackOwnersOffTheWire() throws {
        var state = fixture(gameID: "nine_ball", score: 7)
        let viewport = CGSize(width: 667, height: 375)
        state.sportState = ["chaseRoundNumber": .integer(2), "chaseRuleVersion": .integer(3)]
        for size in [4, 6, 9] {
            var rack = try XCTUnwrap(NineBallShotTable.start(size))
            rack.owners[8] = 1
            state.sportState?["chaseTableBalls"] = .integers(rack.signedBalls)
            state.sportState?["chaseTableOwners"] = .integers(rack.owners)
            let model = try XCTUnwrap(DisplayPanelProjection(state: state, projection: .localProjection)
                .twoSideModel(for: .twoSide, viewport: viewport))
            let table = try XCTUnwrap(model.chaseTable)
            XCTAssertEqual(table.balls, rack.signedBalls)
            XCTAssertEqual(table.owner(of: -9), 1)
            XCTAssertNil(table.owner(of: 1))
            XCTAssertEqual(model.contentBottomInset, model.chaseStatsBandHeight + table.height)
            XCTAssertNil(DisplayChaseTable(state: state, projection: .synchronizedDisplay, viewport: viewport))
            let remote = try XCTUnwrap(DisplayStateWireCodec.decode(try XCTUnwrap(DisplayStateWireCodec.encode(state))))
            XCTAssertNil(remote.sportState?["chaseTableBalls"])
            XCTAssertNil(remote.sportState?["chaseTableOwners"])
        }
        state.sportState?["chaseTableBalls"] = .integers([1, 2, 3, Int.min])
        XCTAssertNil(DisplayChaseTable(state: state, projection: .localProjection, viewport: viewport))
    }

    func testTournamentDisplayMetadataAndCategoriesRoundTrip() throws {
        var state = fixture(gameID: "nine_ball", score: 2)
        let context: [String: ScoreboardDisplayValue] = [
            "chaseRuleVersion": .integer(3), "chaseRuleFamily": .string("tournament"),
            "chasePointScheme": .string("14710"), "chaseBreakRule": .string("alternate"),
            "chasePoints": .integerMap(["big_gold": 10, "small_gold": 9, "normal_win": 4, "foul": 1, "third_foul": 5]),
            "chaseTotalRacks": .integer(10), "chaseRoundNumber": .integer(3),
            "chaseRackFouls": .integers([2, 1, 0, 0]), "chaseBreakerPlayer": .integer(1),
            "chaseHandoffEnabled": .boolean(false), "chaseLeftCounts": .integers([1, 2, 0, 3, 0, 5, 0])
        ]
        state.sportState = context
        let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(try XCTUnwrap(DisplayStateWireCodec.encode(state))))
        XCTAssertEqual(decoded.sportState, context)
        XCTAssertEqual(decoded.displayChaseCounts(playerIndex: 0), [1, 2, 3, 5])
        XCTAssertEqual(decoded.displayChaseBreakerIndex(), 1)
        XCTAssertEqual(ScoreboardExternalLiveView.displayChaseChalkLabel(forIndex: 2, categoryCount: 4),
                       ScoreboardExternalLiveView.displayChaseChalkLabel(forIndex: 3))
        state.sportState?["chaseRuleFamily"] = .string("folk")
        XCTAssertEqual(state.displayChaseCounts(playerIndex: 0), [1, 2, 0, 3, 5])
    }

    func testMatchClockRebindPreservesElapsedOriginAndOnlyPublishesUserChanges() {
        let originalStart = Date(timeIntervalSince1970: 1_000)
        let resumedStart = Date(timeIntervalSince1970: 900)
        let clock = ScoreboardMatchClockSession(isVisible: false, startedAt: originalStart)
        var visibilityChanges: [Bool] = []

        clock.bind(startedAt: resumedStart, isVisible: true) { visibilityChanges.append($0) }

        XCTAssertEqual(clock.startedAt, resumedStart)
        XCTAssertTrue(clock.isVisible)
        XCTAssertEqual(clock.elapsed(at: Date(timeIntervalSince1970: 960)), 60)
        XCTAssertTrue(visibilityChanges.isEmpty, "Binding restored state is not a user toggle")

        clock.isVisible = false
        XCTAssertEqual(visibilityChanges, [false])
        clock.reset(startedAt: originalStart)
        XCTAssertEqual(clock.elapsed(at: Date(timeIntervalSince1970: 1_015)), 15)
    }

    func testCompactSnapshotBuildsVersionedTwoSideDisplay() throws {
        let compact = LocalScoreboardDisplayState(
            gameID: "badminton",
            title: "Badminton",
            leftName: "A",
            rightName: "B",
            leftScore: "20",
            rightScore: "18",
            leftDetail: "1 set",
            rightDetail: "0 sets",
            themeID: "default",
            fontID: "sports",
            finished: false,
            revision: 9
        )

        let state = ScoreboardDisplayState(compactState: compact)
        XCTAssertEqual(state.schemaVersion, 1)
        XCTAssertEqual(state.layoutKind, .twoSide)
        XCTAssertEqual(state.teams.map(\.score), [20, 18])
        XCTAssertEqual(state.displayScore(forVisualIndex: 0), "20")
        XCTAssertEqual(state.detail(forVisualIndex: 0), "1 set")

        let decoded = try JSONDecoder().decode(
            ScoreboardDisplayState.self,
            from: JSONEncoder().encode(state)
        )
        XCTAssertEqual(decoded, state)
    }

    func testSharedProjectionPanels() throws {
        for projection in [ScoreboardExternalProjection.localProjection, .synchronizedDisplay] {
            func panel(_ state: ScoreboardDisplayState) throws -> DisplayTwoSideRenderModel {
                try XCTUnwrap(DisplayPanelProjection(state: state, projection: projection)
                    .twoSideModel(for: ScoreboardExternalTemplate.resolve(state: state),
                                  viewport: CGSize(width: 1280, height: 720)))
            }
            var team = fixture(gameID: "shuttlecock", score: 7)
            team.layoutKind = .teamCourt
            team.sportState = ["teamCourtPlayers": .strings(["A", "B", "C", "D", "E", "F"]),
                               "team0ScreenSide": .string("right")]
            let swapped = try panel(team)
            XCTAssertEqual(swapped.left.name, "D / E / F")
            XCTAssertEqual(swapped.right.name, "A / B / C")
            var pair = fixture(gameID: "foosball_doubles", score: 7)
            pair.layoutKind = .doublesCourt
            XCTAssertEqual(ScoreboardExternalTemplate.resolve(state: pair), .twoSide)
            for game in ["xiangqi", "go", "chess", "checkers"] {
                var board = fixture(gameID: game, score: 7)
                board.layoutKind = .twoSide
                XCTAssertEqual(ScoreboardExternalTemplate.resolve(state: board), .cardTwoSeat)
                let clock = try panel(board)
                XCTAssertEqual(clock.left.scoreText, "—")
                XCTAssertEqual(clock.right.scoreText, "—")
            }
        }
    }

    func testLayoutResolverCoversAllExternalTemplates() {
        XCTAssertEqual(ScoreboardDisplayLayoutKind.resolve(gameID: "football"), .twoSide)
        XCTAssertEqual(ScoreboardDisplayLayoutKind.resolve(gameID: "tennis_doubles"), .doublesCourt)
        XCTAssertEqual(ScoreboardDisplayLayoutKind.resolve(gameID: "uno"), .multiGrid)
        XCTAssertEqual(ScoreboardDisplayLayoutKind.resolve(gameID: "doudizhu"), .boardCard)
        XCTAssertEqual(ScoreboardDisplayLayoutKind.resolve(gameID: "xiangqi"), .boardCard)
        XCTAssertEqual(ScoreboardDisplayLayoutKind.resolve(gameID: "counter"), .trainingCounter)
        XCTAssertEqual(ScoreboardDisplayLayoutKind.resolve(gameID: "nine_ball", playerCount: 4), .multiGrid)
        XCTAssertEqual(ScoreboardDisplayLayoutKind.resolve(gameID: "football_shooting_training"), .footballShootingGrid)
    }

    func testAllExactScoreboardTypesBuildRoundTripAndPublish() throws {
        let exactTypes = ScoreCore.GameType.allCases
        XCTAssertEqual(exactTypes.count, 37)
        XCTAssertEqual(Set(exactTypes.map(\.rawValue)), expectedExactGameIDs)

        let outputs = ScoreboardDisplayOutputs.shared
        for (index, gameType) in exactTypes.enumerated() {
            let initial = fixture(gameID: gameType.rawValue, score: index)
            XCTAssertEqual(initial.gameType, gameType.rawValue)
            XCTAssertEqual(initial.layoutKind, expectedLayout(for: gameType))

            let decoded = try JSONDecoder().decode(
                ScoreboardDisplayState.self,
                from: JSONEncoder().encode(initial)
            )
            XCTAssertEqual(decoded, initial, "Display snapshot did not round-trip for \(gameType.rawValue)")

            let ownerID = "coverage-\(gameType.rawValue)"
            let leaseID = outputs.bind(ownerID: ownerID, initial: initial)
            var updated = initial
            updated.teams[0].score += 1
            updated.updatedAt += 1
            outputs.publish(ownerID: ownerID, leaseID: leaseID, state: updated, priority: .urgent)

            XCTAssertEqual(outputs.displayState, updated, "Display output did not publish \(gameType.rawValue)")
            XCTAssertEqual(outputs.presentationMode, .live)
            outputs.release(ownerID: ownerID, leaseID: leaseID)
        }
        XCTAssertNil(outputs.displayState)
        XCTAssertEqual(outputs.presentationMode, .waiting)
    }

    func testRendererDispatchesAllEightTemplates() {
        XCTAssertEqual(ScoreboardExternalTemplate.resolve(state: fixture(gameID: "football", score: 1)), .twoSide)

        var doubles = fixture(gameID: "tennis_doubles", score: 1)
        doubles.layoutKind = .doublesCourt
        XCTAssertEqual(ScoreboardExternalTemplate.resolve(state: doubles), .doublesCourt)

        var grid = fixture(gameID: "uno", score: 1)
        grid.layoutKind = .multiGrid
        XCTAssertEqual(ScoreboardExternalTemplate.resolve(state: grid), .multiGrid)

        var twoTeamCard = fixture(gameID: "guandan", score: 1)
        twoTeamCard.layoutKind = .boardCard
        XCTAssertEqual(ScoreboardExternalTemplate.resolve(state: twoTeamCard), .cardTwoTeam)

        var threePlayerCard = fixture(gameID: "doudizhu", score: 1)
        threePlayerCard.layoutKind = .boardCard
        XCTAssertEqual(ScoreboardExternalTemplate.resolve(state: threePlayerCard), .cardThreePlayer)

        var twoSeatClock = fixture(gameID: "chess", score: 1)
        twoSeatClock.layoutKind = .boardCard
        XCTAssertEqual(ScoreboardExternalTemplate.resolve(state: twoSeatClock), .cardTwoSeat)

        var training = fixture(gameID: "counter", score: 1)
        training.layoutKind = .trainingCounter
        XCTAssertEqual(ScoreboardExternalTemplate.resolve(state: training), .trainingCounter)

        // 投篮训练由 gameID 直接落到复刻分区版式，显示端不提供第二套 Layout。
        let shotTraining = fixture(gameID: "basketball_training", score: 1)
        XCTAssertEqual(shotTraining.layoutKind, .shotTrainingGrid)
        XCTAssertEqual(shotTraining.orientation, .landscape)
        XCTAssertEqual(ScoreboardExternalTemplate.resolve(state: shotTraining), .shotTrainingGrid)

        // 足球射门训练同理由 gameID 直接落到专属八格/分区版式。
        let footballShooting = fixture(gameID: "football_shooting_training", score: 1)
        XCTAssertEqual(footballShooting.layoutKind, .footballShootingGrid)
        XCTAssertEqual(ScoreboardExternalTemplate.resolve(state: footballShooting), .footballShootingGrid)
    }

    func testClockAndOfficialBreakProjectLocally() {
        let countingUp = ScoreboardDisplayClock(
            elapsedMilliseconds: 15_000,
            isRunning: true,
            anchorWallClockMilliseconds: 100_000
        )
        XCTAssertEqual(countingUp.projectedMilliseconds(atWallClockMilliseconds: 104_500), 19_500)

        let countingDown = ScoreboardDisplayClock(
            elapsedMilliseconds: 8_000,
            isRunning: true,
            countsDown: true,
            anchorWallClockMilliseconds: 100_000
        )
        XCTAssertEqual(countingDown.projectedMilliseconds(atWallClockMilliseconds: 103_000), 5_000)
        XCTAssertEqual(countingDown.projectedMilliseconds(atWallClockMilliseconds: 120_000), 0)

        let rest = ScoreboardDisplayRest(
            kind: "technical",
            phase: "active",
            remainingSeconds: 60,
            isRunning: true,
            updatedWallClockMilliseconds: 100_000
        )
        XCTAssertEqual(rest.projectedRemainingSeconds(atWallClockMilliseconds: 112_900), 48)
        XCTAssertEqual(rest.projectedRemainingSeconds(atWallClockMilliseconds: 170_000), 0)
    }

    func testProjectionTypographyStaysStableAcrossRacketScoreDigits() {
        let viewport = CGSize(width: 1920, height: 1080)
        XCTAssertEqual(DisplayTypographyResolver.tennisMainScoreWidth(fontSize: 180), 320.4, accuracy: 0.01)
        let sharedSecondaryScale = DisplayTypographyResolver.secondaryScoreScale(for: viewport)
        for gameType in [
            "pingpong", "pingpong_doubles", "badminton", "badminton_doubles",
            "tennis", "tennis_doubles", "pickleball", "pickleball_doubles"
        ] {
            XCTAssertEqual(
                DisplayTypographyResolver.secondaryScoreScale(for: viewport, gameType: gameType),
                sharedSecondaryScale,
                "\(gameType) should share volleyball's projection set-score scale"
            )
        }
        XCTAssertGreaterThan(sharedSecondaryScale, 1)
        XCTAssertEqual(
            DisplayTypographyResolver.secondaryScoreScale(for: viewport, gameType: "volleyball"),
            sharedSecondaryScale
        )
        let singlesNameSize = 40
            * DisplayTypographyResolver.chromeScale(for: viewport)
            * DisplayTypographyResolver.singlesNameScale(for: viewport)
        let doublesTokens = DisplayTypographyResolver.doublesTokens(
            width: viewport.width,
            height: viewport.height,
            tennisDoubles: false
        )
        let doublesNameSize = min(
            80,
            doublesTokens.name * DisplayTypographyResolver.doublesNameScale(for: viewport)
        )
        XCTAssertEqual(singlesNameSize, doublesNameSize, accuracy: 0.5)
    }

    func testTableTennisAdministrativeCardsStayAboveServeAndKeyPointIndicators() {
        let ordinary = ScoreboardServeGeometry.tableTennisCardsCenterY(
            height: 800,
            keyPointVisible: false
        )
        let keyPoint = ScoreboardServeGeometry.tableTennisCardsCenterY(
            height: 800,
            keyPointVisible: true
        )
        XCTAssertLessThan(ordinary, 400)
        XCTAssertLessThan(keyPoint, ordinary)
    }

    func testProjectionFontScaleAppliesToCastNamesAndSecondaryOnly() {
        // 主分按屏幕高度自适应已接近上限，只有名称与次级文字使用投影基线放大。
        XCTAssertEqual(DisplayTypographyResolver.projectionBaseFontScale(isLocalProjection: true), 1.08, accuracy: 0.0001)
        XCTAssertEqual(DisplayTypographyResolver.projectionBaseFontScale(isLocalProjection: false), 1, accuracy: 0.0001)
        XCTAssertEqual(DisplayTypographyResolver.projectionCeiling(160, isLocalProjection: true), 160 * 1.18, accuracy: 0.0001)
        XCTAssertEqual(DisplayTypographyResolver.projectionCeiling(160, isLocalProjection: false), 160, accuracy: 0.0001)
    }

    func testProjectionServeIndicatorTracksCanvasAndServingSide() throws {
        for projection in [ScoreboardExternalProjection.localProjection, .synchronizedDisplay] {
            for viewport in [CGSize(width: 640, height: 360), CGSize(width: 1920, height: 1080)] {
                for type in ["pingpong", "badminton", "beach_volleyball", "volleyball", "air_volleyball",
                             "shuttlecock", "squash", "tennis", "soft_tennis", "pickleball", "foosball", "foosball_doubles"] {
                    var state = fixture(gameID: type, score: 7)
                    state.sportState = ["team0ScreenSide": .string("right"), "servingTeam": .string("team_0")]
                    let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state))
                    let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
                    let panel = DisplayPanelProjection(state: decoded, projection: projection)
                    let model = try XCTUnwrap(panel.twoSideModel(for: .twoSide, viewport: viewport))
                    XCTAssertTrue(model.serverShowRight, type)
                    XCTAssertFalse(model.serverShowLeft, type)
                    XCTAssertEqual(model.arrowSize, viewport.height * 0.09, accuracy: 0.001)
                }
                var doubles = fixture(gameID: "pingpong_doubles", score: 5)
                doubles.sportState = ["team0ScreenSide": .string("right"), "serverSlotIndex": .integer(2)]
                XCTAssertNil(doubles.projectedDoublesServer)
                doubles.players = [.init(id: "team_0_bottom", name: "A", teamID: "team_0", slot: "bottom", order: 2)]
                let pair = DisplayPanelProjection(state: doubles, projection: projection).buildDoublesModel(viewport: viewport)
                XCTAssertEqual(pair.arrowSize, viewport.height * 0.09, accuracy: 0.001)
                XCTAssertTrue(pair.serverVisible && pair.serverHasRow && !pair.serverPointLeft && pair.serverTopRow)
                doubles.players = nil
                doubles.sportState = ["serverVisualSlot": .string("left_top")]
                XCTAssertEqual(doubles.projectedDoublesServer?.top, true)
                XCTAssertEqual(doubles.projectedDoublesServer?.left, true)
                doubles.sportState = ["servingSide": .string("right")]
                XCTAssertNil(doubles.projectedDoublesServer?.top)
                doubles.sportState = nil
                XCTAssertNil(doubles.projectedDoublesServer)
                XCTAssertNil(doubles.projectedServingSide)
            }
        }
    }

    func testDoublesServerNeedsTrustedSlotAndMirrorsBadmintonCourts() throws {
        var state = fixture(gameID: "pickleball_doubles", score: 5)
        state.sportState = ["team0ScreenSide": .string("right"), "servingTeam": .string("team_0")]
        state.players = [
            .init(id: "left_top", name: "A", teamID: "team_1", slot: "top", order: 0, isServer: true),
            .init(id: "right_bottom", name: "B", teamID: "team_0", slot: "bottom", order: 3)
        ]
        XCTAssertNil(state.projectedDoublesServer)
        XCTAssertNil(state.projectedServingSide)
        for invalid in [-1, 1, 4] {
            state.sportState?["serverSlotIndex"] = .integer(invalid)
            XCTAssertNil(state.projectedDoublesServer)
        }
        state.sportState?["serverSlotIndex"] = .integer(3)
        let server = try XCTUnwrap(state.projectedDoublesServer)
        XCTAssertFalse(server.left)
        XCTAssertEqual(server.top, false)
        state.players = nil
        XCTAssertNil(state.projectedDoublesServer)
        var badminton = fixture(gameID: "badminton_doubles", score: 5)
        badminton.sportState = ["servingTeam": .string("team_0"), "team0ScreenSide": .string("left")]
        XCTAssertEqual(badminton.projectedDoublesServer?.top, true)
        badminton.sportState?["team0ScreenSide"] = .string("right")
        XCTAssertEqual(badminton.projectedDoublesServer?.top, false)
        badminton.sportState?["badmintonServerSide"] = .string("R")
        XCTAssertEqual(badminton.projectedDoublesServer?.top, true)
        badminton.sportState?["servingTeam"] = nil
        XCTAssertNil(badminton.projectedDoublesServer)
    }

    func testProjectionFootballClockShowsPeriodExtraTimeAndCountdown() throws {
        for (half, stage) in [(1, "1H"), (2, "2H"), (3, "ET1"), (4, "ET2")] {
            var state = fixture(gameID: "football", score: 2)
            let length: Int64 = half > 2 ? 900_000 : 2_700_000
            state.clock = .init(elapsedMilliseconds: length + 120_000, isRunning: false,
                                anchorWallClockMilliseconds: 1, footballHalf: half,
                                footballHalfLengthMs: length, footballInjuryTargetMs: 180_000)
            let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state))
            let clock = try XCTUnwrap(DisplayStateWireCodec.decode(wire)?.clock)
            let display = try XCTUnwrap(clock.footballPresentation(projectedMs: clock.elapsedMilliseconds, countsDown: false))
            XCTAssertEqual(display.stage, stage)
            XCTAssertEqual(display.main, half > 2 ? "15:00" : "45:00")
            XCTAssertEqual(display.injury, "+02:00")
            XCTAssertEqual(clock.footballPresentation(projectedMs: length - 754_000, countsDown: true)?.main, "12:34.0")
        }
    }

    func testEveryDisplayProjectionHidesOnlyTransientCompletedGameOrdinal() {
        XCTAssertTrue(ExternalTennisScoreProjection.hidesTransientCompletedGameOrdinal(
            rawScore: 4, isTieBreak: false, isDeuce: false, isLocalProjection: true
        ))
        XCTAssertFalse(ExternalTennisScoreProjection.hidesTransientCompletedGameOrdinal(
            rawScore: 4, isTieBreak: true, isDeuce: false, isLocalProjection: true
        ))
        XCTAssertFalse(ExternalTennisScoreProjection.hidesTransientCompletedGameOrdinal(
            rawScore: 4, isTieBreak: false, isDeuce: true, isLocalProjection: true
        ))
        XCTAssertTrue(ExternalTennisScoreProjection.hidesTransientCompletedGameOrdinal(
            rawScore: 4, isTieBreak: false, isDeuce: false, isLocalProjection: false
        ))
    }

    func testEnrichedStatePreservesExplicitSourceOrientation() {
        let compact = compactFixture(
            gameID: ScoreCore.GameType.uno.rawValue,
            leftName: "A",
            rightName: "B",
            leftScore: "0",
            rightScore: "0",
            revision: 1
        )
        let portrait = ScoreboardDisplayState.enriched(
            compact: compact,
            layoutKind: .multiGrid,
            orientation: .portrait
        )
        XCTAssertEqual(portrait.orientation, .portrait)
    }

    func testBasketballTimeoutFlagSurvivesDisplayWireRoundTrip() throws {
        for project in ["basketball", "three_basketball"] {
            var state = fixture(gameID: project, score: 0)
            state.sportState = ["basketballGameRunning": .boolean(false), "basketballTimeoutActive": .boolean(true)]
            let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(try XCTUnwrap(DisplayStateWireCodec.encode(state))))
            XCTAssertEqual(decoded.sportBoolValue("basketballTimeoutActive"), true)
            XCTAssertEqual(decoded.sportBoolValue("basketballGameRunning"), false)
            state.sportState?["basketballTimeoutActive"] = nil
            let legacy = try XCTUnwrap(DisplayStateWireCodec.decode(try XCTUnwrap(DisplayStateWireCodec.encode(state))))
            XCTAssertNil(legacy.sportBoolValue("basketballTimeoutActive"))
        }
    }

    func testBasketballAndFootballClocksKeepTheirDistinctSemantics() {
        let basketball = ScoreboardDisplayClock(
            elapsedMilliseconds: 90_000,
            isRunning: true,
            countsDown: true,
            durationMilliseconds: 10 * 60 * 1_000,
            anchorWallClockMilliseconds: 100_000,
            label: "Q4"
        )
        XCTAssertEqual(basketball.projectedMilliseconds(atWallClockMilliseconds: 112_000), 78_000)
        XCTAssertEqual(basketball.label, "Q4")
        XCTAssertTrue(basketball.visible)
        var basketballState = fixture(gameID: ScoreCore.GameType.basketball.rawValue, score: 88)
        basketballState.clock = basketball
        basketballState.sportState?["shotClock"] = .integer(12)
        XCTAssertTrue(basketballState.clock?.countsDown == true)
        XCTAssertEqual(basketballState.sportInt("shotClock"), 12)

        let football = ScoreboardDisplayClock(
            elapsedMilliseconds: 45 * 60 * 1_000,
            isRunning: true,
            countsDown: false,
            anchorWallClockMilliseconds: 100_000,
            label: "加时赛"
        )
        XCTAssertEqual(
            football.projectedMilliseconds(atWallClockMilliseconds: 112_000),
            45 * 60 * 1_000 + 12_000
        )
        XCTAssertEqual(football.label, "加时赛")
        var footballState = fixture(gameID: ScoreCore.GameType.football.rawValue, score: 1)
        footballState.clock = football
        footballState.sportState?["clockStage"] = .integer(3)
        XCTAssertFalse(footballState.clock?.countsDown ?? true)
        XCTAssertEqual(footballState.sportInt("clockStage"), 3)

        var hiddenMatchTime = football
        hiddenMatchTime.visible = false
        XCTAssertFalse(hiddenMatchTime.visible)
        XCTAssertEqual(hiddenMatchTime.projectedMilliseconds(atWallClockMilliseconds: 112_000), 45 * 60 * 1_000 + 12_000)
    }

    func testCoordinatorPublishesGenericMatchClockAndVisibilityWithoutReplacingSportClock() async {
        let coordinator = LocalScoreboardSyncCoordinator.shared
        let outputs = ScoreboardDisplayOutputs.shared
        let ownerID = "generic-match-clock-test"
        let consumerID = UUID()
        let startedAt = Date(timeIntervalSince1970: 123_456)
        let session = ScoreboardMatchClockSession(isVisible: false, startedAt: startedAt)

        coordinator.beginLocalPreviewConsumer(id: consumerID)
        coordinator.registerGenericMatchClock(ownerID: ownerID) {
            session.externalDisplayClock
        }
        coordinator.registerHost(
            snapshot: {
                self.compactFixture(
                    gameID: ScoreCore.GameType.volleyball.rawValue,
                    leftName: "A",
                    rightName: "B",
                    leftScore: "1",
                    rightScore: "0",
                    revision: 0
                )
            },
            handleIntent: { _ in }
        )
        defer {
            coordinator.unregisterHost()
            coordinator.unregisterGenericMatchClock(ownerID: ownerID)
            coordinator.endLocalPreviewConsumer(id: consumerID)
        }

        XCTAssertEqual(outputs.displayState?.clock?.elapsedMilliseconds, 0)
        XCTAssertEqual(outputs.displayState?.clock?.isRunning, true)
        XCTAssertEqual(outputs.displayState?.clock?.countsDown, false)
        XCTAssertEqual(outputs.displayState?.clock?.visible, false)
        XCTAssertEqual(outputs.displayState?.clock?.anchorWallClockMilliseconds, 123_456_000)

        session.isVisible = true
        coordinator.publishSnapshot()
        await Task.yield()
        XCTAssertEqual(outputs.displayState?.clock?.visible, true)

        let sportClock = ScoreboardDisplayClock(
            elapsedMilliseconds: 30_000,
            isRunning: true,
            countsDown: true,
            anchorWallClockMilliseconds: 200_000,
            label: "Q1"
        )
        coordinator.registerHost(
            snapshot: {
                var compact = self.compactFixture(
                    gameID: ScoreCore.GameType.basketball.rawValue,
                    leftName: "A",
                    rightName: "B",
                    leftScore: "8",
                    rightScore: "6",
                    revision: 0
                )
                var external = ScoreboardDisplayState(compactState: compact)
                external.clock = sportClock
                compact.externalState = external
                return compact
            },
            handleIntent: { _ in }
        )
        XCTAssertEqual(outputs.displayState?.clock, sportClock)
    }

    func testSideExchangePublishesStableLogicalTeamsAndVisualOverrides() {
        let outputs = ScoreboardDisplayOutputs.shared
        let initial = fixture(
            gameID: ScoreCore.GameType.badminton.rawValue,
            leftName: "Red",
            rightName: "Blue",
            leftScore: "11",
            rightScore: "8",
            revision: 1
        )
        let leaseID = outputs.bind(ownerID: "side-exchange", initial: initial)

        let swappedCompact = compactFixture(
            gameID: ScoreCore.GameType.badminton.rawValue,
            leftName: "Blue",
            rightName: "Red",
            leftScore: "8",
            rightScore: "11",
            revision: 2
        )
        let swapped = ScoreboardDisplayState.enriched(
            compact: swappedCompact,
            layoutKind: .twoSide,
            sportState: ["team0ScreenSide": .string("right")]
        )
        outputs.publish(
            ownerID: "side-exchange",
            leaseID: leaseID,
            state: swapped,
            priority: .urgent
        )

        XCTAssertEqual(outputs.displayState?.teams.map(\.id), ["team_0", "team_1"])
        XCTAssertEqual(outputs.displayState?.teams.map(\.name), ["Red", "Blue"])
        XCTAssertEqual(outputs.displayState?.teams.map(\.score), [11, 8])
        XCTAssertEqual(outputs.displayState?.displayScore(forVisualIndex: 0), "8")
        XCTAssertEqual(outputs.displayState?.displayScore(forVisualIndex: 1), "11")
        XCTAssertEqual(outputs.displayState?.sportString("team0ScreenSide"), "right")
        outputs.release(ownerID: "side-exchange", leaseID: leaseID)
    }

    func testSwappedEnrichedStateNormalizesPlayersResultAndWireIdentity() throws {
        let compact = LocalScoreboardDisplayState(
            gameID: ScoreCore.GameType.badmintonDoubles.rawValue,
            title: "Badminton Doubles",
            leftName: "Blue",
            rightName: "Red",
            leftScore: "8",
            rightScore: "11",
            leftDetail: nil,
            rightDetail: nil,
            themeID: "default",
            fontID: "default",
            finished: true,
            keyPoint: LocalScoreboardKeyPoint(
                status: KeyPointStatus(kind: .match, side: .left),
                sidesSwapped: false
            ),
            revision: 3,
            leftSets: 0,
            rightSets: 2
        )
        let state = ScoreboardDisplayState.enriched(
            compact: compact,
            layoutKind: .doublesCourt,
            players: [
                .init(id: "left_top", name: "Blue A", teamID: "team_0", slot: "top", order: 0),
                .init(id: "right_top", name: "Red A", teamID: "team_1", slot: "top", order: 1)
            ],
            sportState: ["team0ScreenSide": .string("right")]
        )

        XCTAssertEqual(state.teams.map(\.name), ["Red", "Blue"])
        XCTAssertEqual(state.teams.map(\.sets), [2, 0])
        XCTAssertEqual(state.players?.map(\.teamID), ["team_1", "team_0"])
        XCTAssertEqual(state.result?.winnerID, "team_0")
        XCTAssertEqual(state.result?.finalScores?["team_0"]?.score, 11)
        XCTAssertEqual(state.result?.finalScores?["team_1"]?.score, 8)
        XCTAssertEqual(state.result?.finalScores?["team_0"]?.sets, 2)
        XCTAssertEqual(state.result?.finalScores?["team_1"]?.sets, 0)
        XCTAssertEqual(state.keyPoint?.side, "left", "Key-point side is already a visual side")

        let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state))
        let wireTeams = try XCTUnwrap(wire["teams"] as? [[String: Any]])
        XCTAssertEqual(wireTeams.map { $0["id"] as? String }, ["team_0", "team_1"])
        XCTAssertEqual(wireTeams.map { $0["name"] as? String }, ["Red", "Blue"])
    }

    func testFinishedCompactSnapshotUsesMatchHierarchyForWinnerAndResultCard() throws {
        let compact = LocalScoreboardDisplayState(
            gameID: ScoreCore.GameType.badminton.rawValue,
            title: "",
            leftName: "A",
            rightName: "B",
            leftScore: "0",
            rightScore: "0",
            themeID: "default",
            fontID: "default",
            finished: true,
            revision: 1,
            leftSets: 3,
            rightSets: 1
        )

        let state = ScoreboardDisplayState(compactState: compact)

        XCTAssertEqual(state.result?.winnerID, "team_0")
        XCTAssertEqual(state.result?.finalScores?["team_0"]?.sets, 3)
        XCTAssertEqual(state.result?.finalScores?["team_1"]?.sets, 1)
        XCTAssertEqual(
            ScoreboardExternalResultScorePresentation.score(
                forTeamID: "team_0",
                visualIndex: 0,
                state: state
            ),
            "3"
        )
        XCTAssertEqual(
            ScoreboardExternalResultScorePresentation.score(
                forTeamID: "team_1",
                visualIndex: 1,
                state: state
            ),
            "1"
        )
        let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state))
        let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
        XCTAssertEqual(decoded.sportString("resultScoreLevel"), "sets")
        XCTAssertEqual(decoded.result?.finalScores?["team_0"]?.sets, 3)
    }

    func testFinishedResultScoreLevelCanKeepOneSetMatchPointScore() throws {
        var compact = LocalScoreboardDisplayState(
            gameID: ScoreCore.GameType.pingpong.rawValue,
            title: "",
            leftName: "A",
            rightName: "B",
            leftScore: "11",
            rightScore: "7",
            themeID: "default",
            fontID: "default",
            finished: true,
            revision: 1,
            leftSets: 1,
            rightSets: 0
        )
        compact.externalState = ScoreboardDisplayState.enriched(
            compact: compact,
            layoutKind: .twoSide,
            sportState: ["resultScoreLevel": .string("score")]
        )
        let state = try XCTUnwrap(compact.externalState)

        XCTAssertEqual(
            ScoreboardExternalResultScorePresentation.score(
                forTeamID: "team_0",
                visualIndex: 0,
                state: state
            ),
            "11"
        )
        XCTAssertEqual(
            ScoreboardExternalResultScorePresentation.score(
                forTeamID: "team_1",
                visualIndex: 1,
                state: state
            ),
            "7"
        )
    }

    func testLegacyAndroidResultAndCardRanksUseMatchScore() throws {
        var badminton = ScoreboardDisplayState(compactState: compactFixture(
            gameID: "badminton", leftName: "A", rightName: "B",
            leftScore: "0", rightScore: "0", revision: 1
        ))
        badminton.teams[0].sets = 2
        badminton.teams[1].sets = 1
        badminton.result = .init(ended: true, winnerID: "team_0", finalScores: [
            "team_0": .init(score: 0, sets: 2), "team_1": .init(score: 0, sets: 1)
        ])
        badminton.sportState?["resultScoreLevel"] = nil
        XCTAssertEqual(ScoreboardExternalResultScorePresentation.score(forTeamID: "team_0", visualIndex: 0, state: badminton), "2")

        var softTennis = badminton
        softTennis.gameType = "soft_tennis"
        softTennis.teams[0].games = 4
        softTennis.teams[1].games = 3
        softTennis.result?.finalScores?["team_0"] = .init(score: 0, sets: 1, games: 4)
        softTennis.result?.finalScores?["team_1"] = .init(score: 0, sets: 0, games: 3)
        XCTAssertEqual(ScoreboardExternalResultScorePresentation.score(forTeamID: "team_0", visualIndex: 0, state: softTennis), "4")

        var guandan = badminton
        guandan.gameType = "guandan"
        guandan.sportState = ["guandanRedRank": .string("A"), "guandanBlueRank": .string("K")]
        XCTAssertEqual(ScoreboardExternalResultScorePresentation.score(forTeamID: "team_0", visualIndex: 0, state: guandan), "A")
    }

    func testFourPlayerDoudizhuWireKeepsEveryPlayerAndWinner() throws {
        var state = fixture(gameID: "doudizhu", score: 0)
        state.layoutKind = .boardCard
        state.players = (0..<4).map { index in
            ScoreboardDisplayPlayer(id: "player_\(index)", name: "玩家\(index)", score: index * 10, order: index)
        }
        state.teams = state.players!.map { player in
            ScoreboardDisplayTeam(id: player.id, name: player.name, score: player.score ?? 0, order: player.order)
        }
        state.sportState = ["multiGridColumns": .integer(4)]
        state.result = .init(ended: true, winnerID: "player_3", finalScores: [
            "player_0": .init(score: 0), "player_1": .init(score: 10),
            "player_2": .init(score: 20), "player_3": .init(score: 30)
        ])
        let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state))
        let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
        XCTAssertEqual(decoded.players?.count, 4)
        XCTAssertEqual(decoded.result?.winnerID, "player_3")
        XCTAssertEqual(decoded.sportInt("multiGridColumns"), 4)
        XCTAssertEqual(ScoreboardExternalTemplate.resolve(state: decoded), .cardThreePlayer)
        state.layoutKind = .multiGrid // Android/鸿蒙发起的四人局
        let androidWire = try XCTUnwrap(DisplayStateWireCodec.encode(state))
        XCTAssertEqual(DisplayStateWireCodec.decode(androidWire)?.players?.count, 4)
    }

    func testFootballLayoutAndScorersSurviveSwapAndWire() throws {
        for game in ["football", "football_5v5"] {
            var match = fixture(gameID: game, score: 3)
            let goals = [["78′ 张三", ""], ["52′ 李四", "助攻 王五"], ["16′ 赵六", ""]]
            match.sportState = ["footballTeam0Goals": .stringRows(goals),
                                "team0ScreenSide": .string("right")]
            let wire = try XCTUnwrap(DisplayStateWireCodec.encode(match))
            let restored = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
            XCTAssertEqual(restored.footballGoals(left: false), goals)
            XCTAssertTrue(restored.footballGoals(left: true).isEmpty)
            match.sportState?["footballTeam0Goals"] = .stringRows([])
            XCTAssertTrue(match.footballGoals(left: false).isEmpty)
        }
        for count in 0...3 {
            let capacity = FootballProjectionGoals.capacity(space: CGFloat(8 + count * 17), unit: 320)
            XCTAssertEqual(capacity.count, count)
        }
        for height: CGFloat in [460, 820, 1050] {
            let band = FootballGoalBand(width: 408, height: height, stacked: false)
            XCTAssertEqual(band.rows, 3)
            XCTAssertLessThanOrEqual(band.top + 3 * band.line, height - 84)
        }
    }

    func testNineBallConfigurationAndFootballInjuryTextRoundTrip() throws {
        var nineBall = fixture(gameID: "nine_ball", score: 2)
        nineBall.sportState = ["chasePoints": .integerMap(["big_gold": 10, "foul": 1])]
        let wire = try XCTUnwrap(DisplayStateWireCodec.encode(nineBall))
        XCTAssertEqual(DisplayStateWireCodec.decode(wire)?.sportState?["chasePoints"],
            .integerMap(["big_gold": 10, "foul": 1]))

        var football = fixture(gameID: "football", score: 2)
        football.clock = .init(elapsedMilliseconds: 47_000, isRunning: false,
            anchorWallClockMilliseconds: 1_000, injuryTimeText: "+00:47")
        let footballWire = try XCTUnwrap(DisplayStateWireCodec.encode(football))
        XCTAssertEqual(DisplayStateWireCodec.decode(footballWire)?.clock?.injuryTimeText, "+00:47")
    }

    func testNineBallTransferVersionAndRackContextSurviveDisplayWireRoundTrip() throws {
        var state = fixture(gameID: "nine_ball", score: 2)
        let context: [String: ScoreboardDisplayValue] = [
            "chaseRuleVersion": .integer(2),
            "chaseRoundNumber": .integer(9),
            "chaseBreakerPlayer": .integer(2),
            "chaseCurrentShooter": .integer(1),
            "chasePlayerPoints": .integers([-17, 7, 10, 0]),
            "chaseSmallGoldAllPay": .boolean(false),
            "chaseGoldRetainsBreak": .boolean(true)
        ]
        state.sportState = context
        let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state))
        let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
        XCTAssertEqual(decoded.sportState, context)
    }

    func testNineBallCastBreakerMarkAndStatsOrderFollowRuleVersion() throws {
        // v2：开球标记返回逻辑玩家索引，统计带第 5 格展示让杆（存储第 7 格）。
        var v2 = fixture(gameID: "nine_ball", score: 2)
        v2.sportState = [
            "chaseRuleVersion": .integer(2),
            "chaseBreakerPlayer": .integer(1),
            "chaseLeftCounts": .integers([1, 2, 3, 4, 5, 6, 7]),
            "chaseRightCounts": .integers([7, 6, 5, 4, 3, 2, 1])
        ]
        XCTAssertEqual(v2.displayChaseBreakerIndex(), 1)
        XCTAssertEqual(v2.displayChaseCounts(playerIndex: 0), [1, 2, 3, 4, 7, 6])
        XCTAssertEqual(v2.displayChaseCounts(playerIndex: 1), [7, 6, 5, 4, 1, 2])

        // 旧版对局：无开球标记，统计带保持存储顺序（旧自由球位）。
        var legacy = fixture(gameID: "nine_ball", score: 2)
        legacy.sportState = ["chaseLeftCounts": .integers([1, 2, 3, 4, 5, 6])]
        XCTAssertNil(legacy.displayChaseBreakerIndex())
        XCTAssertEqual(legacy.displayChaseCounts(playerIndex: 0), [1, 2, 3, 4, 5, 6])
    }

    func testTableTennisAdministrativeMarkerCountIsBoundedForRemotePayloads() {
        XCTAssertEqual(TableTennisAdministrativeMarkerPolicy.displayedRedCardCount(-1), 0)
        XCTAssertEqual(TableTennisAdministrativeMarkerPolicy.displayedRedCardCount(1), 1)
        XCTAssertEqual(TableTennisAdministrativeMarkerPolicy.displayedRedCardCount(200), 2)
    }

    func testConcurrentPurchaseCallersAwaitOneAuthoritativeTransactionTask() async throws {
        let gate = PurchaseTransactionGate()
        let counter = PurchaseGateInvocationCounter()

        let first = Task { @MainActor in
            try await gate.perform(transactionID: 42) {
                counter.value += 1
                try await Task.sleep(for: .milliseconds(80))
            }
        }
        try await Task.sleep(for: .milliseconds(10))
        let second = Task { @MainActor in
            try await gate.perform(transactionID: 42) {
                counter.value += 1
            }
        }

        try await first.value
        try await second.value
        XCTAssertEqual(counter.value, 1)
    }

    func testLocalStoreEntitlementPolicyRejectsExpiredCachedEntitlement() {
        let now = Date(timeIntervalSince1970: 1_000)

        XCTAssertFalse(LocalStoreEntitlementPolicy.isActive(
            hasEntitlementSnapshot: false,
            expirationDate: nil,
            now: now
        ))
        XCTAssertFalse(LocalStoreEntitlementPolicy.isActive(
            hasEntitlementSnapshot: true,
            expirationDate: now,
            now: now
        ))
        XCTAssertFalse(LocalStoreEntitlementPolicy.isActive(
            hasEntitlementSnapshot: true,
            expirationDate: now.addingTimeInterval(-1),
            now: now
        ))
        XCTAssertTrue(LocalStoreEntitlementPolicy.isActive(
            hasEntitlementSnapshot: true,
            expirationDate: now.addingTimeInterval(1),
            now: now
        ))
        XCTAssertTrue(LocalStoreEntitlementPolicy.isActive(
            hasEntitlementSnapshot: true,
            expirationDate: nil,
            now: now
        ))

        let graceExpiration = now.addingTimeInterval(300)
        XCTAssertEqual(
            LocalStoreEntitlementPolicy.effectiveAccessExpiration(
                transactionExpiration: now.addingTimeInterval(-1),
                isInGracePeriod: true,
                gracePeriodExpiration: graceExpiration
            ),
            graceExpiration
        )
        XCTAssertEqual(
            LocalStoreEntitlementPolicy.effectiveAccessExpiration(
                transactionExpiration: now.addingTimeInterval(-1),
                isInGracePeriod: false,
                gracePeriodExpiration: graceExpiration
            ),
            now.addingTimeInterval(-1)
        )
    }

    func testMembershipSummarySourcePrefersOnlyActiveServerMembership() {
        XCTAssertEqual(
            MembershipSummarySourcePolicy.resolve(
                hasActiveServerMembership: true,
                hasLocalEntitlement: true
            ),
            .server
        )
        XCTAssertEqual(
            MembershipSummarySourcePolicy.resolve(
                hasActiveServerMembership: false,
                hasLocalEntitlement: true
            ),
            .localStore
        )
        XCTAssertEqual(
            MembershipSummarySourcePolicy.resolve(
                hasActiveServerMembership: false,
                hasLocalEntitlement: false
            ),
            .legacyServer
        )
    }

    func testFinishedSnapshotPublishesUrgentlyWithFinalScores() {
        let outputs = ScoreboardDisplayOutputs.shared
        let live = fixture(gameID: ScoreCore.GameType.football.rawValue, score: 2)
        let leaseID = outputs.bind(ownerID: "finished", initial: live)
        var finished = live
        finished.result = ScoreboardDisplayResult(
            ended: true,
            manualEnd: false,
            winnerID: "team_0",
            finalScores: [
                "team_0": .init(score: 2),
                "team_1": .init(score: 1)
            ]
        )
        finished.updatedAt += 1

        outputs.finish(ownerID: "finished", leaseID: leaseID, state: finished)

        XCTAssertEqual(outputs.presentationMode, .finished)
        XCTAssertEqual(outputs.displayState?.result?.winnerID, "team_0")
        XCTAssertEqual(outputs.displayState?.result?.finalScores?["team_0"]?.score, 2)
        outputs.release(ownerID: "finished", leaseID: leaseID)
    }

    func testCompleteDisplayStateRoundTripPreservesSpecializedData() throws {
        var state = fixture(gameID: "basketball", score: 88)
        state.matchTitle = "Final"
        state.players = [
            .init(id: "p1", name: "A1", teamID: "team_0", slot: "top", order: 0, isServer: true)
        ]
        state.sportState = [
            "period": .string("Q4"),
            "leftFouls": .integer(4),
            "shotClockRunning": .boolean(true),
            "roundScores": .integers([22, 19, 25, 22])
        ]
        state.keyPoint = .init(kind: "match", side: "left")
        state.clock = .init(
            elapsedMilliseconds: 95_000,
            isRunning: true,
            countsDown: true,
            anchorWallClockMilliseconds: 123_000,
            label: "Q4"
        )
        state.rest = .init(
            kind: "timeout",
            phase: "active",
            remainingSeconds: 30,
            isRunning: true,
            updatedWallClockMilliseconds: 123_000
        )
        state.result = .init(
            ended: true,
            winnerID: "team_0",
            finalScores: ["team_0": .init(score: 88), "team_1": .init(score: 81)]
        )

        let decoded = try JSONDecoder().decode(
            ScoreboardDisplayState.self,
            from: JSONEncoder().encode(state)
        )
        XCTAssertEqual(decoded, state)
    }

    func testShengjiWireKeepsRankAndExplicitFinish() throws {
        for (index, label, ended) in [(12, "A", true), (12, "A", false), (13, "Pass A", true)] {
            // The winning logical team is on the right. The localized rank cannot be parsed as a score.
            let compact = LocalScoreboardDisplayState(
                gameID: "shengji", title: "", leftName: "Blue", rightName: "Red",
                leftScore: "6", rightScore: label, leftDetail: nil, rightDetail: nil,
                themeID: "default", fontID: "default", finished: ended, revision: 2
            )
            let state = ScoreboardDisplayState.enriched(
                compact: compact,
                layoutKind: .boardCard,
                sportState: [
                    "team0ScreenSide": .string("right"),
                    "shengjiRedRank": .string(label),
                    "shengjiBlueRank": .string("6")
                ],
                visualScores: (left: 4, right: index)
            )
            let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state))
            let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
            XCTAssertEqual(decoded.teams.map(\.score), [index, 4])
            XCTAssertEqual(decoded.teams.first?.name, "Red")
            XCTAssertEqual(decoded.sportString("shengjiRedRank"), label)
            XCTAssertEqual(decoded.result?.ended == true, ended)
            XCTAssertEqual(decoded.result?.winnerID, ended ? "team_0" : nil)
            XCTAssertEqual(decoded.result?.finalScores?["team_0"]?.score, ended ? index : nil)
        }
    }

    func testOldCompactPayloadDecodesWithoutExternalState() throws {
        let json = #"{"gameID":"football","title":"Football","leftName":"A","rightName":"B","leftScore":"1","rightScore":"0","themeID":"default","fontID":"default","finished":false,"revision":2}"#
        let compact = try JSONDecoder().decode(LocalScoreboardDisplayState.self, from: Data(json.utf8))
        XCTAssertNil(compact.externalState)
    }

    /// 对齐安卓 toProtocolTennisPointScore：网球家族常规局显示串转协议序数，
    /// 抢七整数字符串透传，非网球项目不受影响。
    func testTennisFamilyCompactScoreUsesProtocolOrdinals() {
        func teamScore(_ gameID: String, _ display: String) -> Int {
            ScoreboardDisplayState(compactState: compactFixture(
                gameID: gameID,
                leftName: "A",
                rightName: "B",
                leftScore: display,
                rightScore: "0",
                revision: 1
            )).teams[0].score
        }
        XCTAssertEqual(teamScore("tennis", "0"), 0)
        XCTAssertEqual(teamScore("tennis", "15"), 1)
        XCTAssertEqual(teamScore("tennis", "30"), 2)
        XCTAssertEqual(teamScore("tennis", "40"), 3)
        XCTAssertEqual(teamScore("tennis", "Ad"), 4)
        XCTAssertEqual(teamScore("tennis", "7"), 7, "抢七实际分数应原样透传")
        XCTAssertEqual(teamScore("tennis_doubles", "30"), 2)
        XCTAssertEqual(teamScore("soft_tennis", "15"), 1, "软式网球 wire 用原始步进值")
        XCTAssertEqual(teamScore("padel", "Ad"), 4)
        XCTAssertEqual(teamScore("football", "15"), 15, "非网球家族不转换")
    }

    func testTennisTiebreakScoresPreserveFifteenThirtyAndFortyThroughWireAndResults() throws {
        for gameID in ["tennis", "tennis_doubles", "padel"] {
            for score in [15, 30, 40] {
                for finished in [false, true] {
                    var compact = compactFixture(
                        gameID: gameID, leftName: "A", rightName: "B",
                        leftScore: String(score), rightScore: String(score - 2), revision: 1
                    )
                    compact.finished = finished
                    let state = ScoreboardDisplayState.enriched(
                        compact: compact, layoutKind: .twoSide,
                        sportState: ["tennisIsTieBreak": .boolean(true), "resultScoreLevel": .string("score")]
                    )
                    XCTAssertEqual(state.teams.map(\.score), [score, score - 2], gameID)
                    if finished {
                        XCTAssertEqual(state.result?.winnerID, "team_0")
                        XCTAssertEqual(state.result?.finalScores?["team_0"]?.score, score)
                    }
                    let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(try XCTUnwrap(DisplayStateWireCodec.encode(state))))
                    XCTAssertEqual(decoded.teams.map(\.score), [score, score - 2], gameID)
                    if finished { XCTAssertEqual(decoded.result?.finalScores?["team_0"]?.score, score) }
                }
            }
        }
    }

    func testTennisTiebreakScoreAndWinnerNormalizeAfterSideSwap() throws {
        var compact = compactFixture(
            gameID: "tennis_doubles", leftName: "B", rightName: "A",
            leftScore: "30", rightScore: "28", revision: 1
        )
        compact.finished = true
        let state = ScoreboardDisplayState.enriched(
            compact: compact, layoutKind: .doublesCourt,
            sportState: ["tennisIsTieBreak": .boolean(true), "team0ScreenSide": .string("right")]
        )
        XCTAssertEqual(state.teams.map(\.name), ["A", "B"])
        XCTAssertEqual(state.teams.map(\.score), [28, 30])
        XCTAssertEqual(state.result?.winnerID, "team_1")
        XCTAssertEqual(state.result?.finalScores?["team_1"]?.score, 30)
    }

    /// 未设置比赛抬头时 wire 不携带 matchTitle（对齐安卓），设置了才透传。
    func testWireEncodeOmitsMatchTitleWhenUserTitleUnset() {
        func encodedTitle(_ compact: LocalScoreboardDisplayState) -> String? {
            DisplayStateWireCodec.encode(ScoreboardDisplayState(compactState: compact))?["matchTitle"] as? String
        }
        XCTAssertNil(encodedTitle(compactFixture(
            gameID: "snooker",
            leftName: "A",
            rightName: "B",
            leftScore: "0",
            rightScore: "0",
            revision: 1
        )), "未设置抬头不应传出 matchTitle")
        XCTAssertEqual(encodedTitle(compactFixture(
            gameID: "snooker",
            leftName: "A",
            rightName: "B",
            leftScore: "0",
            rightScore: "0",
            revision: 1,
            title: "决赛"
        )), "决赛")
    }

    func testOutputLeaseRejectsStalePageUpdatesAndRelease() {
        let first = fixture(gameID: "football", score: 1)
        let second = fixture(gameID: "basketball", score: 2)
        let stale = fixture(gameID: "football", score: 99)
        let outputs = ScoreboardDisplayOutputs.shared

        let firstLease = outputs.bind(ownerID: "first", initial: first)
        let secondLease = outputs.bind(ownerID: "second", initial: second)
        outputs.publish(ownerID: "first", leaseID: firstLease, state: stale, priority: .urgent)
        outputs.release(ownerID: "first", leaseID: firstLease)

        XCTAssertEqual(outputs.displayState?.gameType, "basketball")
        XCTAssertEqual(outputs.displayState?.teams.first?.score, 2)
        outputs.release(ownerID: "second", leaseID: secondLease)
        XCTAssertNil(outputs.displayState)
        XCTAssertEqual(outputs.presentationMode, .waiting)
    }

    /// Panel layout inspection only: direct UI state bypasses the currently disconnected element taps.
    /// Keep each panel in a separate test process budget so a cold simulator does not have to retain
    /// 112 full-screen screenshot attachments in a single XCTest method.
    func testAuditStyleBackgroundPanelSnapshots() throws {
        try auditStylePanelSnapshots(panelName: "background", panel: .background)
    }

    func testAuditStyleThemePanelSnapshots() throws {
        try auditStylePanelSnapshots(panelName: "theme", panel: .theme)
    }

    func testAuditStyleFontPanelSnapshots() throws {
        try auditStylePanelSnapshots(panelName: "font", panel: .font)
    }

    func testAuditStyleElementPanelSnapshots() throws {
        try auditStylePanelSnapshots(panelName: "element", panel: .element)
    }

    private func auditStylePanelSnapshots(
        panelName: String,
        panel: ScoreboardStyleEditPanel
    ) throws {
        executionTimeAllowance = 60
        for styleID in ScoreboardStyleV2Registry.enabledStyleIDs.sorted(by: { $0.rawValue < $1.rawValue }) {
            let typography = ScoreboardTypographySession(styleID: styleID)
            let controller = ScoreboardStyleEditorController(styleID: styleID,
                capabilities: ScoreboardStyleV2Registry.capabilities(for: styleID))
            controller.open(typographySession: typography)
            let attachment: XCTAttachment = autoreleasepool {
                let ui = ScoreboardStyleEditorUiState()
                if panel == .element { ui.openElement(.mainScore, slot: .sideLeft) }
                else { ui.openPanel(panel) }
                let size = CGSize(width: 852, height: 393)
                let content = ZStack {
                    Color.gray
                    ScoreboardStyleEditOverlayView(controller: controller, typographySession: typography,
                        uiState: ui, onCancel: {})
                }.frame(width: size.width, height: size.height)
                // ScrollView content needs a hosted UIKit hierarchy; ImageRenderer omits it.
                let window = UIWindow(frame: CGRect(origin: .zero, size: size))
                let hosting = UIHostingController(rootView: content)
                hosting.view.frame = window.bounds
                window.addSubview(hosting.view)
                hosting.view.layoutIfNeeded()
                RunLoop.current.run(until: Date().addingTimeInterval(0.02))
                let image = UIGraphicsImageRenderer(size: size).image { _ in
                    hosting.view.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                }
                hosting.view.removeFromSuperview()
                return XCTAttachment(
                    data: image.pngData() ?? Data(),
                    uniformTypeIdentifier: "public.png"
                )
            }
            attachment.name = "panel_\(styleID.rawValue)_\(panelName)"
            attachment.lifetime = .keepAlways
            add(attachment)
            controller.cancel()
        }
    }

    /// Records actual wire output for independent Android/HarmonyOS contract validation.
    func testAuditWireProtocolEvidence() throws {
        var state = fixture(gameID: "badminton_doubles", score: 8)
        state.appearance.fontSizeMultipliers = ["mainScore": 1.5, "playerName": 1.5]
        state.appearance.leftScoreHex = "#FF0000"
        state.appearance.rightScoreHex = "#00FF00"
        state.rest = ScoreboardDisplayRest(kind: "game_break", phase: "countdown",
            remainingSeconds: 60, isRunning: true, updatedWallClockMilliseconds: 100_000)
        let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state, atWallClockMilliseconds: 100_000))
        let attachment = XCTAttachment(data: try JSONSerialization.data(withJSONObject: wire, options: [.prettyPrinted, .sortedKeys]),
            uniformTypeIdentifier: "public.json")
        attachment.name = "audit-ios-outgoing-wire"
        attachment.lifetime = .keepAlways
        add(attachment)
        var incoming = wire
        incoming["appearance"] = ["style": [
            "version": 2, "themeCode": "electronic", "fontCode": "sports",
            "fontSizeMultipliers": ["mainScore": 1.5],
            "panels": [["slotKey": "side_left", "backgroundColor": "#112233"],
                       ["slotKey": "side_right", "backgroundColor": "#223344"]],
            "elements": [["elementKey": "mainScore", "textColors": [
                ["slotKey": "side_left", "color": "#FF0000"],
                ["slotKey": "side_right", "color": "#00FF00"]]]],
            "serverIndicatorColor": "#FF00FF", "styleRevision": 1
        ]]
        let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(incoming))
        let result: [String: Any] = [
            "incoming": incoming,
            "decoded": ["theme": decoded.appearance.theme, "font": decoded.appearance.fontCode,
                        "leftPanel": decoded.appearance.leftPanelHex,
                        "leftMainText": decoded.appearance.leftMainTextHex,
                        "rightMainText": decoded.appearance.rightMainTextHex]
        ]
        let decodeAttachment = XCTAttachment(data: try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]),
            uniformTypeIdentifier: "public.json")
        decodeAttachment.name = "audit-ios-incoming-wire"
        decodeAttachment.lifetime = .keepAlways
        add(decodeAttachment)
    }

    func testV2StyleAndOfficialBreakInteroperability() throws {
        var state = fixture(gameID: "badminton_doubles", score: 8)
        state.appearance.style = nil
        state.appearance.fontSizeMultipliers = ["mainScore": 1.5, "playerName": 0.8, "_local": 2]
        state.appearance.leftScoreHex = "#FF0000"
        state.appearance.rightScoreHex = "#00FF00"
        state.appearance.rightSecondaryHex = "#123456"
        state.rest = ScoreboardDisplayRest(kind: "game_break", phase: "countdown", remainingSeconds: 60,
            isRunning: true, updatedWallClockMilliseconds: 100_000, afterAction: "exchange_sides",
            subjectName: "张三",
            title: "张三 · 暂停")
        let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state, atWallClockMilliseconds: 102_000))
        let appearance = try XCTUnwrap(wire["appearance"] as? [String: Any])
        let style = try XCTUnwrap(appearance["style"] as? [String: Any])
        XCTAssertEqual(style["version"] as? Int, 2)
        XCTAssertNotNil(style["panels"] as? [[String: Any]])
        XCTAssertNotNil(style["elements"] as? [[String: Any]])
        XCTAssertNotNil(style["serverIndicatorColor"] as? String)
        XCTAssertEqual(style["styleRevision"] as? Int, 0)
        XCTAssertNil((style["fontSizeMultipliers"] as? [String: Double])?["_local"])
        let rest = try XCTUnwrap(wire["rest"] as? [String: Any])
        XCTAssertEqual(rest["sport"] as? String, "badminton")
        XCTAssertEqual(rest["remainingMs"] as? Int, 58_000)
        XCTAssertEqual(rest["afterAction"] as? String, "exchange_sides")
        XCTAssertEqual(rest["subjectName"] as? String, "张三")
        XCTAssertEqual(rest["title"] as? String, "张三 · 暂停")
        let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
        XCTAssertEqual(decoded.appearance.rightMainTextHex, "#00FF00")
        XCTAssertEqual(decoded.appearance.style?.color("setScore", slot: "side_right"), "#123456")
        XCTAssertEqual(decoded.appearance.fontSizeMultipliers?["mainScore"], 1.5)
        XCTAssertEqual(decoded.rest?.remainingSeconds, 58)
        XCTAssertEqual(decoded.rest?.subjectName, "张三")
        XCTAssertEqual(decoded.rest?.title, "张三 · 暂停")
        state.rest?.phase = "preparation"
        state.rest?.remainingSeconds = 5
        let prepareWire = try XCTUnwrap(DisplayStateWireCodec.encode(state, atWallClockMilliseconds: 100_000))
        let prepare = try XCTUnwrap(prepareWire["rest"] as? [String: Any])
        XCTAssertEqual(prepare["phase"] as? String, "prepare")
        XCTAssertEqual(prepare["remainingMs"] as? Int, 0)
        XCTAssertEqual(prepare["prepareRemaining"] as? Int, 5)
        XCTAssertEqual(DisplayStateWireCodec.decode(prepareWire)?.rest?.phase, "preparation")
    }

    /// 休息帧的总时长必须跨帧稳定：安卓/鸿蒙接收端用 endsAt-startedAt 当总时长画进度条，
    /// iOS 若每帧把 startedAt 重锚成 now，进度条会在每次发布后回满。
    func testOfficialBreakWireKeepsDurationStableAcrossFrames() throws {
        func restFrame(duration: Int?, remaining: Int, now: Int64, phase: String = "countdown") throws -> [String: Any] {
            var state = fixture(gameID: "badminton", score: 8)
            state.rest = ScoreboardDisplayRest(
                kind: "game_break",
                phase: phase,
                remainingSeconds: remaining,
                isRunning: true,
                updatedWallClockMilliseconds: now,
                sport: "badminton",
                afterAction: "advance_and_exchange",
                durationSeconds: duration
            )
            let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state, atWallClockMilliseconds: now))
            return try XCTUnwrap(wire["rest"] as? [String: Any])
        }

        let t0: Int64 = 1_000_000
        let first = try restFrame(duration: 60, remaining: 58, now: t0)
        let firstStarted = try XCTUnwrap(first["startedAt"] as? Int64)
        let firstEnds = try XCTUnwrap(first["endsAt"] as? Int64)
        XCTAssertEqual(firstEnds, t0 + 58_000)
        XCTAssertEqual(firstEnds - firstStarted, 60_000)

        // 5 秒后再发布一帧：结束时刻与总时长都保持不变，不把本帧剩余当成总时长。
        let later = try restFrame(duration: 60, remaining: 53, now: t0 + 5_000)
        let laterStarted = try XCTUnwrap(later["startedAt"] as? Int64)
        let laterEnds = try XCTUnwrap(later["endsAt"] as? Int64)
        XCTAssertEqual(laterEnds, firstEnds)
        XCTAssertEqual(laterStarted, firstStarted)
        XCTAssertEqual(laterEnds - laterStarted, 60_000)

        let legacy = try restFrame(duration: nil, remaining: 58, now: t0)
        XCTAssertEqual(legacy["startedAt"] as? Int64, t0)
        let roundedDuration = try restFrame(duration: 57, remaining: 58, now: t0)
        XCTAssertEqual(roundedDuration["startedAt"] as? Int64, t0)
        let oversizedDuration = try restFrame(duration: Int.max, remaining: 58, now: t0)
        XCTAssertEqual(oversizedDuration["startedAt"] as? Int64, 0)

        // 解码回填 durationSeconds 后可再次稳定编码（本地编码 → 解码 → 再编码幂等）。
        var state = fixture(gameID: "badminton", score: 8)
        state.rest = ScoreboardDisplayRest(
            kind: "game_break",
            phase: "countdown",
            remainingSeconds: 58,
            isRunning: true,
            updatedWallClockMilliseconds: t0,
            sport: "badminton",
            durationSeconds: 60
        )
        let decoded = try XCTUnwrap(
            DisplayStateWireCodec.decode(try XCTUnwrap(DisplayStateWireCodec.encode(state, atWallClockMilliseconds: t0)))
        )
        XCTAssertEqual(decoded.rest?.durationSeconds, 60)
        let reencodedWire = try XCTUnwrap(DisplayStateWireCodec.encode(decoded, atWallClockMilliseconds: t0))
        let reencoded = try XCTUnwrap(reencodedWire["rest"] as? [String: Any])
        XCTAssertEqual(
            (try XCTUnwrap(reencoded["endsAt"] as? Int64)) - (try XCTUnwrap(reencoded["startedAt"] as? Int64)),
            60_000
        )

        // 准备阶段同样按已知总时长回推起点：进度条按 prepareRemaining/total 递减而非回满。
        let prepare = try restFrame(duration: 5, remaining: 3, now: t0, phase: "preparation")
        let prepareStarted = try XCTUnwrap(prepare["startedAt"] as? Int64)
        let prepareEnds = try XCTUnwrap(prepare["endsAt"] as? Int64)
        XCTAssertEqual(prepare["phase"] as? String, "prepare")
        XCTAssertEqual(prepare["remainingMs"] as? Int, 0)
        XCTAssertEqual(prepare["prepareRemaining"] as? Int, 3)
        XCTAssertEqual(prepareEnds - prepareStarted, 5_000)
    }

    func testTableTennisAdministrativeFieldsSurviveWhitelistAndSideMapping() throws {
        var state = fixture(gameID: "pingpong", score: 7)
        state.sportState = [
            "team0ScreenSide": .string("right"),
            "servingSide": .string("left"),
            "tableTennisTeam0TimeoutUsed": .boolean(true),
            "tableTennisTeam0Yellow": .boolean(true),
            "tableTennisTeam0RedCount": .integer(2),
            "tableTennisTeam1TimeoutUsed": .boolean(false),
            "tableTennisTeam1Yellow": .boolean(false),
            "tableTennisTeam1RedCount": .integer(0),
            "shouldBeFiltered": .string("no")
        ]
        let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state))
        let sport = try XCTUnwrap(wire["sportState"] as? [String: Any])
        XCTAssertEqual(sport["team0ScreenSide"] as? String, "right")
        XCTAssertEqual(sport["servingSide"] as? String, "left")
        XCTAssertEqual(sport["tableTennisTeam0RedCount"] as? Int, 2)
        XCTAssertNil(sport["shouldBeFiltered"])
        let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
        XCTAssertEqual(decoded.sportState?["tableTennisTeam0TimeoutUsed"], .boolean(true))
        XCTAssertEqual(decoded.sportInt("tableTennisTeam0RedCount"), 2)
    }

    func testV2ColorsFollowTeamsAfterSideExchange() throws {
        let state = fixture(gameID: "badminton", score: 8)
        let source = try XCTUnwrap(state.appearance.style)
        let projected = source.projected(team0OnRight: true)
        XCTAssertEqual(projected.panelColor(slot: "side_left"), source.panelColor(slot: "side_right"))
        XCTAssertEqual(projected.panelColor(slot: "side_right"), source.panelColor(slot: "side_left"))
        XCTAssertEqual(projected.slot(for: "team_0", fallback: "side_left"), "side_right")
        XCTAssertEqual(projected.renderColor("mainScore", slot: "side_left"), source.renderColor("mainScore", slot: "side_right"))
    }

    func testEightBallHandicapReservesSecondaryRowForBothSides() {
        XCTAssertTrue(ScoreboardExternalSecondaryRowPolicy.shouldShow(
            secondaryText: "+2",
            gameType: "eight_ball",
            eightBallHandicapRacks: 2,
            eightBallHandicapBeneficiary: "team1"
        ))
        XCTAssertTrue(ScoreboardExternalSecondaryRowPolicy.shouldShow(
            secondaryText: "",
            gameType: "eight_ball",
            eightBallHandicapRacks: 2,
            eightBallHandicapBeneficiary: "team1"
        ))
        XCTAssertFalse(ScoreboardExternalSecondaryRowPolicy.shouldShow(
            secondaryText: "",
            gameType: "eight_ball",
            eightBallHandicapRacks: 0,
            eightBallHandicapBeneficiary: "team1"
        ))
        XCTAssertFalse(ScoreboardExternalSecondaryRowPolicy.shouldShow(
            secondaryText: "",
            gameType: "nine_ball",
            eightBallHandicapRacks: 2,
            eightBallHandicapBeneficiary: "team1"
        ))
    }

    func testV2AlphaColorsRetainRGBAOrderAcrossLegacyRendering() throws {
        var state = fixture(gameID: "badminton", score: 8)
        state.appearance.style = nil
        state.appearance.leftScoreHex = "#80112233"
        state.appearance.rightScoreHex = "#CC445566"
        let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state))
        let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
        XCTAssertEqual(decoded.appearance.style?.color("mainScore", slot: "side_left"), "#11223380")
        XCTAssertEqual(decoded.appearance.leftMainTextHex, "#80112233")
        XCTAssertEqual(decoded.appearance.rightMainTextHex, "#CC445566")
        XCTAssertEqual(ScoreboardDisplayStyle.renderHex("#11223380"), "#80112233")
        XCTAssertEqual(ScoreboardDisplayStyle.wireHex("#80112233"), "#11223380")
    }

    func testFontWireCodesMatchAndroidAndHarmony() throws {
        for (local, wireCode) in [(ScoreboardFont.monospaced, "digital"), (.sports, "teko"), (.sevenSegment, "seven_segment")] {
            var state = fixture(gameID: "tennis", score: 3)
            state.appearance.fontCode = local.rawValue
            let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state))
            let appearance = try XCTUnwrap(wire["appearance"] as? [String: Any])
            let style = try XCTUnwrap(appearance["style"] as? [String: Any])
            XCTAssertEqual(appearance["fontCode"] as? String, wireCode)
            XCTAssertEqual(style["fontCode"] as? String, wireCode)
            XCTAssertEqual(DisplayStateWireCodec.decode(wire)?.appearance.fontCode, local.rawValue)
        }
        XCTAssertEqual(ScoreboardFont(displayCode: "harmony_digit"), .monospaced)
    }

    func testDoublesSecondaryStyleUsesTheSportElementAndMultiplier() throws {
        for game in ["badminton_doubles", "tennis_doubles", "padel"] {
            var state = fixture(gameID: game, score: 3)
            state.teams[0].sets = 2; state.teams[1].sets = 1
            state.teams[0].games = 5; state.teams[1].games = 4
            let key = "setGameScore"
            var style = try XCTUnwrap(state.appearance.style)
            for index in style.elements.indices where style.elements[index].elementKey == key {
                style.elements[index].textColors = [
                    .init(slotKey: "side_left", color: "#FF00FF"),
                    .init(slotKey: "side_right", color: "#FF00FF")
                ]
            }
            state.appearance.style = style
            var counts: [Int] = []
            for multiplier in [0.8, 1.5] {
                // Include every role, as real V2 snapshots do. Unused default roles must
                // not override the active sport's combined or set-score settings.
                state.appearance.fontSizeMultipliers = Dictionary(uniqueKeysWithValues:
                    ScoreboardStyleElementKeyV2.allCases.map { ($0.rawValue, $0.rawValue == key ? multiplier : 1) })
                let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state))
                let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
                let renderer = ImageRenderer(content: ScoreboardExternalLiveView(state: decoded,
                    projection: .synchronizedDisplay).frame(width: 1194, height: 834))
                renderer.scale = 1
                let image = try XCTUnwrap(renderer.uiImage)
                let cgImage = try XCTUnwrap(image.cgImage)
                var pixels = [UInt8](repeating: 0, count: cgImage.width * cgImage.height * 4)
                pixels.withUnsafeMutableBytes { buffer in
                    let context = CGContext(data: buffer.baseAddress, width: cgImage.width,
                        height: cgImage.height, bitsPerComponent: 8, bytesPerRow: cgImage.width * 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))
                }
                counts.append(stride(from: 0, to: pixels.count, by: 4).filter {
                    pixels[$0] > 200 && pixels[$0 + 1] < 70 && pixels[$0 + 2] > 200
                }.count)
                let attachment = XCTAttachment(image: image)
                attachment.name = "remediation_\(game)_secondary_\(multiplier)x"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
            XCTAssertGreaterThan(counts[0], 100, "\(game): selected secondary color was ignored")
            XCTAssertGreaterThan(Double(counts[1]), Double(counts[0]) * 1.2,
                "\(game): selected secondary multiplier was ignored")
        }
    }

    func testTeamCourtPreservesSixPlayersAndLayout() throws {
        var state = fixture(gameID: "shuttlecock", score: 12)
        state.layoutKind = .teamCourt
        let names = ["红 A", "红 B", "红 C", "蓝 A", "蓝 B", "蓝 C"]
        state.sportState = [
            "teamCourtPlayers": .strings(names),
            "team0ScreenSide": .string("right"),
            "servingSide": .string("left")
        ]
        let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state))
        let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
        XCTAssertEqual(decoded.layoutKind, .teamCourt)
        XCTAssertEqual(ScoreboardExternalTemplate.resolve(state: decoded), .teamCourt)
        XCTAssertEqual(decoded.sportState?["teamCourtPlayers"], .strings(names))
        XCTAssertEqual(decoded.sportString("team0ScreenSide"), "right")
        XCTAssertEqual(decoded.sportString("servingSide"), "left")
        let renderer = ImageRenderer(content: ScoreboardExternalLiveView(state: decoded,
            projection: .synchronizedDisplay).frame(width: 1194, height: 834))
        let attachment = XCTAttachment(image: try XCTUnwrap(renderer.uiImage))
        attachment.name = "remediation_team_court_landscape"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 投篮训练显示端：wire 保留模式与 1/2/3 分项计数，横屏单版式确实画出未中红/命中绿两块分区。
    func testFixedTrainingDisplaysCenterBothScores() throws {
        for game in ["basketball_training", "football_shooting_training"] {
            let basketball = game == "basketball_training"
            var state = fixture(gameID: game, leftName: basketball ? "未中" : "未进",
                                rightName: basketball ? "命中" : "进球", leftScore: "8", rightScore: "12", revision: 1)
            state.sportState = basketball
                ? ["trainingMode": .string("fixed_2"), "trainingPoints": .integer(2)]
                : [FootballShootingSportState.mode: .string(FootballShootingMode.penalty.rawValue),
                   FootballShootingSportState.penaltyMiss: .integer(8), FootballShootingSportState.penaltyMade: .integer(12)]
            for size in [CGSize(width: 780, height: 360), CGSize(width: 1280, height: 720)] {
                let renderer = ImageRenderer(content: ScoreboardExternalLiveView(state: state,
                    projection: .synchronizedDisplay).frame(width: size.width, height: size.height))
                renderer.scale = 1
                let image = try XCTUnwrap(renderer.uiImage)
                let cg = try XCTUnwrap(image.cgImage)
                let w = cg.width, h = cg.height
                let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                    bytesPerRow: 4 * w, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                ctx.draw(cg, in: CGRect(origin: .zero, size: size))
                let pixels = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
                // 只取两侧主分的实白像素，排除半透明标签和中线的标题、统计条。
                for center in [w / 4, w * 3 / 4] {
                    let rows = (0..<h).filter { y in
                        ((center - w / 9)..<(center + w / 9)).contains { x in
                            let i = (y * w + x) * 4
                            return pixels[i] > 245 && pixels[i + 1] > 245 && pixels[i + 2] > 245
                        }
                    }
                    let first = try XCTUnwrap(rows.first)
                    let last = try XCTUnwrap(rows.last)
                    XCTAssertGreaterThan(last - first, h / 10)
                    XCTAssertEqual(Double(first + last + 1) / 2, Double(h) / 2, accuracy: Double(h) * 0.035,
                                   "\(game) \(size) x=\(center)")
                }
                let attachment = XCTAttachment(image: image)
                attachment.name = "\(game)_center_\(cg.width)"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }

    func testShotTrainingDisplayProjectsZonePaletteAndCounts() throws {
        for (mode, isFree) in [("fixed_2", false), ("free", true)] {
            var state = fixture(
                gameID: "basketball_training",
                leftName: "未中",
                rightName: "命中",
                leftScore: "3",
                rightScore: "5",
                revision: 2
            )
            state.sportState = [
                "trainingMode": .string(mode),
                "trainingPoints": .integer(isFree ? 0 : 2),
                "trainingOneMade": .integer(isFree ? 4 : 0),
                "trainingOneMiss": .integer(isFree ? 3 : 0),
                "trainingTwoMade": .integer(isFree ? 2 : 0),
                "trainingTwoMiss": .integer(isFree ? 1 : 0),
                "trainingThreeMade": .integer(isFree ? 6 : 0),
                "trainingThreeMiss": .integer(isFree ? 5 : 0)
            ]

            let wire = try XCTUnwrap(DisplayStateWireCodec.encode(state))
            let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(wire))
            XCTAssertEqual(decoded.layoutKind, .shotTrainingGrid)
            XCTAssertEqual(decoded.orientation, .landscape)
            XCTAssertEqual(decoded.sportString("trainingMode"), mode)
            XCTAssertEqual(decoded.sportInt("trainingThreeMade"), isFree ? 6 : 0)
            XCTAssertEqual(decoded.sportInt("trainingTwoMiss"), isFree ? 1 : 0)

            let renderer = ImageRenderer(content: ScoreboardExternalLiveView(state: decoded,
                projection: .synchronizedDisplay).frame(width: 1194, height: 834))
            renderer.scale = 1
            let image = try XCTUnwrap(renderer.uiImage)
            let zones = try shotTrainingZonePixelCounts(in: image)
            XCTAssertGreaterThan(zones.miss, 20_000, "\(mode): 未中红色分区没有渲染")
            XCTAssertGreaterThan(zones.made, 20_000, "\(mode): 命中绿色分区没有渲染")
            let attachment = XCTAttachment(image: image)
            attachment.name = "shot_training_display_\(mode)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    /// 按手机端 `ShotTrainingZonePalette` 的十六进制取样，配色漂移直接判失败。
    private func shotTrainingZonePixelCounts(in image: UIImage) throws -> (miss: Int, made: Int) {
        let cgImage = try XCTUnwrap(image.cgImage)
        let width = cgImage.width
        let height = cgImage.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        func near(_ offset: Int, _ red: Int, _ green: Int, _ blue: Int) -> Bool {
            abs(Int(pixels[offset]) - red) < 16 && abs(Int(pixels[offset + 1]) - green) < 16 && abs(Int(pixels[offset + 2]) - blue) < 16
        }
        var miss = 0
        var made = 0
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            if near(offset, 186, 59, 59) { miss += 1 }
            else if near(offset, 46, 158, 79) { made += 1 }
        }
        return (miss, made)
    }

    func testProjectionRegressionMatrixAt720p1080pAndPhoneLandscape() throws {
        var pingPong = fixture(gameID: "pingpong", score: 10)
        pingPong.keyPoint = .init(kind: "game", side: "left")
        pingPong.sportState = [
            "team0ScreenSide": .string("left"),
            "servingSide": .string("left"),
            "tableTennisTeam0TimeoutUsed": .boolean(true),
            "tableTennisTeam0Yellow": .boolean(true),
            "tableTennisTeam0RedCount": .integer(1),
            "tableTennisTeam1TimeoutUsed": .boolean(false),
            "tableTennisTeam1Yellow": .boolean(true),
            "tableTennisTeam1RedCount": .integer(2)
        ]
        pingPong.rest = .init(
            kind: "timeout",
            phase: "countdown",
            remainingSeconds: 42,
            isRunning: false,
            updatedWallClockMilliseconds: 0,
            sport: "pingpong",
            title: "超长选手姓名甲 · 暂停"
        )

        var doubles = fixture(gameID: "pingpong_doubles", score: 9)
        doubles.layoutKind = .doublesCourt
        doubles.teams[0].name = "红队超长姓名甲 / 红队乙"
        doubles.teams[1].name = "蓝队超长姓名甲 / 蓝队乙"
        doubles.players = [
            .init(id: "r1", name: "红队超长姓名甲", teamID: "team_0", slot: "top", order: 0, isServer: true),
            .init(id: "b1", name: "蓝队超长姓名甲", teamID: "team_1", slot: "top", order: 1),
            .init(id: "r2", name: "红队乙", teamID: "team_0", slot: "bottom", order: 2),
            .init(id: "b2", name: "蓝队乙", teamID: "team_1", slot: "bottom", order: 3)
        ]
        doubles.keyPoint = .init(kind: "match", side: "left")
        doubles.sportState = ["team0ScreenSide": .string("left"), "servingSide": .string("left")]

        var tennis = fixture(gameID: "tennis", score: 0)
        tennis.teams[0].name = "超长网球选手姓名甲"
        tennis.teams[1].name = "超长网球选手姓名乙"
        tennis.teams[0].games = 5
        tennis.teams[1].games = 4
        tennis.teams[0].sets = 1
        tennis.teams[1].sets = 0
        tennis.keyPoint = .init(kind: "set", side: "right")
        tennis.sportState = ["team0ScreenSide": .string("left"), "servingSide": .string("right")]

        var multi = fixture(gameID: "multi_scoreboard", score: 0)
        multi.layoutKind = .multiGrid
        multi.players = [
            .init(id: "p0", name: "第一位长姓名", score: -120, order: 0),
            .init(id: "p1", name: "第二位长姓名", score: 999, order: 1),
            .init(id: "p2", name: "第三位长姓名", score: 100, order: 2),
            .init(id: "p3", name: "第四位长姓名", score: -99, order: 3)
        ]

        let variants = [("pingpong", pingPong), ("pingpong_doubles", doubles), ("tennis", tennis), ("multi", multi)]
        let surfaces: [(String, CGSize, ScoreboardExternalProjection)] = [
            ("720p", CGSize(width: 1280, height: 720), .localProjection),
            ("1080p", CGSize(width: 1920, height: 1080), .localProjection),
            ("phone", CGSize(width: 852, height: 393), .synchronizedDisplay)
        ]
        for (variantName, state) in variants {
            for (surfaceName, size, projection) in surfaces {
                let renderer = ImageRenderer(content: ScoreboardExternalLiveView(
                    state: state,
                    projection: projection
                ).frame(width: size.width, height: size.height))
                let image = try XCTUnwrap(renderer.uiImage, "\(variantName) \(surfaceName) failed to render")
                XCTAssertEqual(image.size.width, size.width, accuracy: 1)
                XCTAssertEqual(image.size.height, size.height, accuracy: 1)
                let attachment = XCTAttachment(image: image)
                attachment.name = "projection_matrix_\(variantName)_\(surfaceName)"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }

    /// Synthetic states rendered through the production display surfaces, without a network room.
    func testAuditDisplaySurfaceSnapshots() throws {
        FontRegistrar.registerFonts()
        let sizes: [(String, CGSize)] = [
            ("phone", CGSize(width: 852, height: 393)),
            ("tablet", CGSize(width: 1194, height: 834))
        ]
        for type in ScoreCore.GameType.allCases {
            for (sizeName, size) in sizes {
                for local in [true, false] {
                    for multiplier in [1.0, 1.5, 2.0] {
                        var state = fixture(gameID: type.rawValue, score: 18)
                        state.teams[0].name = "红方长名称 ABC Team"
                        state.teams[1].name = "蓝方长名称 XYZ Team"
                        state.teams[1].score = 12
                        state.teams[0].sets = 2; state.teams[1].sets = 1
                        state.teams[0].games = 5; state.teams[1].games = 4
                        state.appearance.fontSizeMultipliers = [
                            "mainScore": multiplier, "teamName": multiplier,
                            "playerName": multiplier, "setScore": multiplier,
                            "gameScore": multiplier, "setGameScore": multiplier,
                            "matchTitle": multiplier
                        ]
                        state.sportState?["leftDisplayScore"] = nil
                        state.sportState?["rightDisplayScore"] = nil
                        let playerCount = type.rawValue == "doudizhu" ? 3 : 4
                        state.players = (0..<playerCount).map { i in
                            ScoreboardDisplayPlayer(id: "p\(i)", name: "球员\(i + 1) Long Name",
                                score: i * 11, teamID: state.teams[i / 2].id,
                                slot: i % 2 == 0 ? "top" : "bottom", order: i, isServer: i == 0)
                        }
                        state.sportState = (state.sportState ?? [:]).merging(["servingTeam": .string("team_0"), "archeryCurrentShooter": .string("team_0")]) { _, new in new }
                        if type.rawValue.contains("tennis") || type.rawValue == "padel" {
                            state.teams[0].score = 3; state.teams[1].score = 2
                        }
                        let content = ScoreboardExternalLiveView(state: state,
                            projection: local ? .localProjection : .synchronizedDisplay)
                            .frame(width: size.width, height: size.height)
                            .environment(\.locale, Locale(identifier: "zh_CN"))
                        let renderer = ImageRenderer(content: content)
                        renderer.scale = 1
                        let image = try XCTUnwrap(renderer.uiImage)
                        let attachment = XCTAttachment(image: image)
                        attachment.name = "display_\(type.rawValue)_\(sizeName)_\(local ? "cast" : "sync")_\(String(format: "%g", multiplier))x"
                        attachment.lifetime = .keepAlways
                        add(attachment)
                    }
                }
            }
        }
    }

    func testFollowupMultiplayerHorizontalVariants() throws {
        for gameID in ["nine_ball", "multi_scoreboard", "uno"] {
            for count in [3, 4] {
                for local in [true, false] {
                    var state = fixture(gameID: gameID, score: 0)
                    state.layoutKind = .multiGrid
                    state.players = (0..<count).map { index in
                        ScoreboardDisplayPlayer(id: "player_\(index)", name: "Player \(index + 1) Long Name",
                            score: [0, 8, 128, -999][index], order: index)
                    }
                    state.sportState = ["multiGridColumns": .integer(count)]
                    if gameID == "nine_ball" {
                        state.sportState?["chasePlayerCount"] = .integer(count)
                        state.sportState?["chasePlayerCounts"] = .integersArrays(Array(repeating: [1, 2, 3, 4, 5, 6], count: count))
                    }
                    let renderer = ImageRenderer(content: ScoreboardExternalLiveView(state: state,
                        projection: local ? .localProjection : .synchronizedDisplay)
                        .frame(width: 852, height: 393))
                    let image = try XCTUnwrap(renderer.uiImage)
                    if gameID == "nine_ball" {
                        let cg = try XCTUnwrap(image.cgImage)
                        var pixels = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
                        pixels.withUnsafeMutableBytes { buffer in
                            let context = CGContext(data: buffer.baseAddress, width: cg.width,
                                height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                            context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
                        }
                        let blackPixels = stride(from: 0, to: pixels.count, by: 4).filter {
                            pixels[$0] < 15 && pixels[$0 + 1] < 15 && pixels[$0 + 2] < 15
                        }.count
                        XCTAssertEqual(blackPixels, 0, "Default chase scores must remain white on colored panels")
                    }
                    let attachment = XCTAttachment(image: image)
                    attachment.name = "remediation_\(gameID)_\(count)_players_\(local ? "cast" : "sync")"
                    attachment.lifetime = .keepAlways
                    add(attachment)
                }
            }
        }
    }

    private func fixture(gameID: String, score: Int) -> ScoreboardDisplayState {
        let compact = compactFixture(
            gameID: gameID,
            leftName: "A",
            rightName: "B",
            leftScore: "\(score)",
            rightScore: "0",
            revision: UInt64(score)
        )
        return ScoreboardDisplayState(compactState: compact)
    }

    private func fixture(
        gameID: String,
        leftName: String,
        rightName: String,
        leftScore: String,
        rightScore: String,
        revision: UInt64
    ) -> ScoreboardDisplayState {
        ScoreboardDisplayState(compactState: compactFixture(
            gameID: gameID,
            leftName: leftName,
            rightName: rightName,
            leftScore: leftScore,
            rightScore: rightScore,
            revision: revision
        ))
    }

    private func compactFixture(
        gameID: String,
        leftName: String,
        rightName: String,
        leftScore: String,
        rightScore: String,
        revision: UInt64,
        title: String = ""
    ) -> LocalScoreboardDisplayState {
        LocalScoreboardDisplayState(
            gameID: gameID,
            title: title,
            leftName: leftName,
            rightName: rightName,
            leftScore: leftScore,
            rightScore: rightScore,
            themeID: "default",
            fontID: "default",
            finished: false,
            revision: revision
        )
    }

    private var expectedExactGameIDs: Set<String> {
        [
            "football", "football_5v5", "football_shooting_training", "basketball", "basketball_training", "three_basketball",
            "volleyball", "air_volleyball", "beach_volleyball",
            "pingpong", "pingpong_doubles", "tennis", "tennis_doubles",
            "badminton", "badminton_doubles", "shuttlecock", "squash",
            "soft_tennis", "padel", "pickleball", "pickleball_doubles",
            "archery_dual", "boxing", "billiards", "eight_ball", "nine_ball",
            "snooker", "guandan", "shengji", "uno", "doudizhu", "mahjong", "foosball",
            "foosball_doubles", "simple_score", "multi_scoreboard", "douniu"
        ]
    }

    private func expectedLayout(for gameType: ScoreCore.GameType) -> ScoreboardDisplayLayoutKind {
        switch gameType {
        case .pingpongDoubles, .tennisDoubles, .badmintonDoubles,
             .pickleballDoubles, .foosballDoubles, .padel:
            .doublesCourt
        case .uno, .multiScoreboard, .mahjong, .douniu:
            .multiGrid
        case .guandan, .shengji, .doudizhu:
            .boardCard
        case .basketballTraining:
            .shotTrainingGrid
        case .footballShootingTraining:
            .footballShootingGrid
        default:
            .twoSide
        }
    }

    func testSetupDialogLayoutParityAndBottomClearanceOnCompactSE() throws {
        final class MeasureBox {
            var maxDialogHeight: CGFloat = 0
            var cardFrame: CGRect = .zero
        }
        struct ProbeItem: Identifiable { let id = UUID() }
        final class ItemBox { var value: ProbeItem? = ProbeItem() }
        let watchLink = PhoneWatchLinkService(
            transport: FakeWatchLinkTransport(),
            contextStore: InMemoryLinkDataStore(),
            outboxStore: InMemoryLinkDataStore()
        )
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first

        func measure(
            @ViewBuilder build: (_ item: Binding<ProbeItem?>, _ box: MeasureBox) -> some View
        ) -> MeasureBox {
            let box = MeasureBox()
            let window: UIWindow
            if let scene {
                window = UIWindow(windowScene: scene)
                window.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
            } else {
                window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 667))
            }
            let itemBox = ItemBox()
            let binding = Binding<ProbeItem?>(get: { itemBox.value }, set: { itemBox.value = $0 })
            let root = build(binding, box).environment(watchLink)
            let controller = UIHostingController(rootView: root)
            window.rootViewController = controller
            window.makeKeyAndVisible()
            controller.view.frame = window.bounds
            controller.view.layoutIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.35))
            controller.view.layoutIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            window.rootViewController = nil
            window.isHidden = true
            return box
        }

        func probedPresenter(item: Binding<ProbeItem?>, alignment: Alignment, box: MeasureBox, game: jifen.GameType) -> some View {
            CenteredSetupDialogPresenter(item: item, alignment: alignment) { _, dismiss, maxH in
                Group {
                    if game == .multiScoreboard {
                        MultiScoreSetupDialogView(gameType: .multiScoreboard, maxDialogHeight: maxH, onConfirm: { _ in }, onCancel: dismiss)
                    } else {
                        SportsSetupDialogView(gameType: game, defaultTeam1Name: "A", defaultTeam2Name: "B", maxDialogHeight: maxH, onConfirm: { _ in }, onCancel: dismiss)
                    }
                }
                .background {
                    GeometryReader { g in
                        Color.clear.onAppear {
                            box.maxDialogHeight = maxH
                            box.cardFrame = g.frame(in: .global)
                        }
                        .onChange(of: g.frame(in: .global)) { _, f in
                            box.maxDialogHeight = maxH
                            box.cardFrame = f
                        }
                    }
                }
            }
        }

        let homePingpong = measure { item, box in
            TabView {
                NavigationStack {
                    Color.clear.navigationBarHidden(true)
                        .overlay { probedPresenter(item: item, alignment: .center, box: box, game: .pingpong) }
                }
                .tabItem { Label("Home", systemImage: "house.fill") }
            }
        }

        let insideNavPingpong = measure { item, box in
            TabView {
                NavigationStack {
                    Color.clear
                        .navigationTitle("计分")
                        .navigationBarTitleDisplayMode(.inline)
                        .overlay { probedPresenter(item: item, alignment: .center, box: box, game: .pingpong) }
                }
                .tabItem { Label("Score", systemImage: "sportscourt.fill") }
            }
        }

        let outsideNavPingpong = measure { item, box in
            TabView {
                NavigationStack {
                    Color.clear
                        .navigationTitle("计分")
                        .navigationBarTitleDisplayMode(.inline)
                }
                .overlay { probedPresenter(item: item, alignment: .center, box: box, game: .pingpong) }
                .tabItem { Label("Score", systemImage: "sportscourt.fill") }
            }
        }

        XCTAssertEqual(outsideNavPingpong.maxDialogHeight, homePingpong.maxDialogHeight, accuracy: 1.0)
        XCTAssertGreaterThan(outsideNavPingpong.maxDialogHeight, insideNavPingpong.maxDialogHeight + 20)

        let recordCenterPingpong = measure { item, box in
            TabView {
                NavigationStack {
                    ZStack { Color.clear }
                        .background(Theme.backgroundColor)
                        .navigationTitle("乒乓球")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar(.hidden, for: .tabBar)
                        .overlay { probedPresenter(item: item, alignment: .center, box: box, game: .pingpong) }
                }
                .tabItem { Label("Records", systemImage: "list.bullet") }
            }
        }

        let recordBottomMultiscore = measure { item, box in
            TabView {
                NavigationStack {
                    ZStack { Color.clear }
                        .background(Theme.backgroundColor)
                        .navigationTitle("多人计分")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar(.hidden, for: .tabBar)
                        .overlay { probedPresenter(item: item, alignment: .bottom, box: box, game: .multiScoreboard) }
                }
                .tabItem { Label("Records", systemImage: "list.bullet") }
            }
        }

        for (name, measured) in [("center_pingpong", recordCenterPingpong), ("bottom_multiscore", recordBottomMultiscore)] {
            XCTAssertGreaterThanOrEqual(measured.cardFrame.minY, 16, "\(name) top clipped")
            XCTAssertGreaterThanOrEqual(667 - measured.cardFrame.maxY, 16, "\(name) touches bottom edge")
        }
    }

    func testNewGameDialogUsesIndependentScrollOffsetPerTab() throws {
        func findView<T: UIView>(_ type: T.Type, in root: UIView) -> T? {
            if let match = root as? T, match.window != nil, !match.isHidden, match.bounds.height > 0 {
                return match
            }
            for child in root.subviews {
                if let found = findView(type, in: child) {
                    return found
                }
            }
            return nil
        }

        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window: UIWindow
        if let scene {
            window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
        } else {
            window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 667))
        }
        defer { window.isHidden = true }

        let controller = UIHostingController(rootView: NewGameDialogView())
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.frame = window.bounds
        controller.view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))

        let segmented = try XCTUnwrap(findView(UISegmentedControl.self, in: controller.view))
        XCTAssertEqual(segmented.numberOfSegments, 2)
        XCTAssertEqual(segmented.selectedSegmentIndex, 0)

        let scoreScrollView = try XCTUnwrap(findView(UIScrollView.self, in: controller.view))
        XCTAssertGreaterThan(scoreScrollView.contentSize.height, scoreScrollView.bounds.height)
        let maxScoreOffsetY = scoreScrollView.contentSize.height - scoreScrollView.bounds.height + scoreScrollView.adjustedContentInset.bottom
        scoreScrollView.setContentOffset(CGPoint(x: 0, y: maxScoreOffsetY), animated: false)
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        XCTAssertGreaterThan(scoreScrollView.contentOffset.y, 100)

        segmented.selectedSegmentIndex = 1
        segmented.sendActions(for: .valueChanged)
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        controller.view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))

        let timerScrollView = try XCTUnwrap(findView(UIScrollView.self, in: controller.view))
        let topOffsetFromTop = timerScrollView.contentOffset.y + timerScrollView.adjustedContentInset.top
        XCTAssertLessThanOrEqual(abs(topOffsetFromTop), 1.0, "Timer tab should stay scrolled at top, not inherit score offset \(scoreScrollView.contentOffset.y)")

        segmented.selectedSegmentIndex = 0
        segmented.sendActions(for: .valueChanged)
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        let restoredScoreScrollView = try XCTUnwrap(findView(UIScrollView.self, in: controller.view))
        XCTAssertGreaterThan(restoredScoreScrollView.contentSize.height, restoredScoreScrollView.bounds.height)
    }

    func testScoreboardTemplateKeepsOverlaysAndPhotoClockStableWhenMenuOpens() throws {
        final class OverlayFrameBox {
            var frame: CGRect = .zero
            var renderCount = 0
        }

        func measureTemplateOverlay(
            gameType: jifen.GameType,
            controller: BaseScoreboardController,
            viewModel: BaseScoreViewModel,
            initialShowMenu: Bool
        ) throws -> OverlayFrameBox {
            let box = OverlayFrameBox()
            let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 667, height: 375)
            let view = ScoreboardTemplate(
                config: TemplateConfig(
                    gameType: gameType,
                    controller: controller,
                    viewModel: viewModel,
                    scoreFontSize: 120,
                    contentOverlayProvider: { _, _ in
                        AnyView(
                            Color.clear
                                .frame(height: 44)
                                .background {
                                    GeometryReader { g in
                                        Color.clear
                                            .onAppear {
                                                box.renderCount += 1
                                                box.frame = g.frame(in: .global)
                                            }
                                            .onChange(of: g.frame(in: .global)) { _, f in
                                                box.frame = f
                                            }
                                    }
                                }
                        )
                    }
                ),
                initialShowMenu: initialShowMenu
            )
            let hosting = UIHostingController(rootView: view)
            window.rootViewController = hosting
            window.makeKeyAndVisible()
            hosting.view.frame = window.bounds
            hosting.view.layoutIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            hosting.view.layoutIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            window.rootViewController = nil
            window.isHidden = true
            return box
        }

        let football5v5StyleID = ScoreboardStyleID(gameType: .football5v5)
        let prefs = PreferencesManager.shared
        prefs.setScoreboardStyleProfilePreview(.photoTheme(for: football5v5StyleID), for: football5v5StyleID)
        defer { prefs.setScoreboardStyleProfilePreview(nil, for: football5v5StyleID) }

        let photoClosed = try measureTemplateOverlay(
            gameType: .football5v5,
            controller: .football(gameType: .football5v5),
            viewModel: FootballViewModel(gameType: .football5v5),
            initialShowMenu: false
        )
        let photoOpen = try measureTemplateOverlay(
            gameType: .football5v5,
            controller: .football(gameType: .football5v5),
            viewModel: FootballViewModel(gameType: .football5v5),
            initialShowMenu: true
        )
        XCTAssertGreaterThan(photoClosed.renderCount, 0)
        XCTAssertGreaterThan(photoOpen.renderCount, 0, "Photo-theme football clockControls should stay mounted when menu opens")
        XCTAssertGreaterThan(photoOpen.frame.height, 40)
        XCTAssertEqual(photoOpen.frame.minY, photoClosed.frame.minY, accuracy: 0.5)
        XCTAssertEqual(photoOpen.frame.height, photoClosed.frame.height, accuracy: 0.5)

        prefs.setScoreboardStyleProfilePreview(.default(for: football5v5StyleID, theme: .defaultTheme), for: football5v5StyleID)
        let nonPhotoConfigs: [(jifen.GameType, BaseScoreboardController, BaseScoreViewModel)] = [
            (.football5v5, .football(gameType: .football5v5), FootballViewModel(gameType: .football5v5)),
            (.boxing, .boxing(), BoxingViewModel(controller: .boxing())),
            (.archery, .archery(), ArcheryViewModel(controller: .archery()))
        ]
        for (gameType, controller, viewModel) in nonPhotoConfigs {
            let closed = try measureTemplateOverlay(
                gameType: gameType,
                controller: controller,
                viewModel: viewModel,
                initialShowMenu: false
            )
            let open = try measureTemplateOverlay(
                gameType: gameType,
                controller: controller,
                viewModel: viewModel,
                initialShowMenu: true
            )
            XCTAssertGreaterThan(closed.renderCount, 0, "\(gameType) overlay missing when menu closed")
            XCTAssertGreaterThan(open.renderCount, 0, "\(gameType) overlay unmounted when menu opens")
            XCTAssertGreaterThan(open.frame.height, 40, "\(gameType) overlay frame collapsed")
            XCTAssertEqual(open.frame.minY, closed.frame.minY, accuracy: 0.5, "\(gameType) overlay minY shifted on menu open")
            XCTAssertEqual(open.frame.height, closed.frame.height, accuracy: 0.5, "\(gameType) overlay height changed on menu open")
        }
    }

    func testTennisScoreboardMenuLayerOrderAndChromeStability() throws {
        XCTAssertLessThan(TennisScoreboardLayerZIndex.chrome, TennisScoreboardLayerZIndex.menu)
        XCTAssertLessThan(TennisScoreboardLayerZIndex.tieBreak, TennisScoreboardLayerZIndex.gameOver)
        XCTAssertLessThan(TennisScoreboardLayerZIndex.gameOver, TennisScoreboardLayerZIndex.menu)
        XCTAssertLessThan(TennisScoreboardLayerZIndex.menu, TennisScoreboardLayerZIndex.officialBreak)
        XCTAssertLessThan(TennisScoreboardLayerZIndex.officialBreak, TennisScoreboardLayerZIndex.toast)

        let watchLink = PhoneWatchLinkService()
        for horizontalSizeClass: UserInterfaceSizeClass in [.compact, .regular] {
            for initialShowMenu in [false, true] {
                let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
                let window = UIWindow(windowScene: scene)
                window.frame = CGRect(x: 0, y: 0, width: 667, height: 375)
                let view = TennisScoreboardView(initialShowMenu: initialShowMenu)
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
                    .environment(watchLink)
                let hosting = UIHostingController(rootView: view)
                window.rootViewController = hosting
                window.makeKeyAndVisible()
                hosting.view.frame = window.bounds
                hosting.view.layoutIfNeeded()
                RunLoop.current.run(until: Date().addingTimeInterval(0.3))
                XCTAssertEqual(hosting.view.bounds.size, CGSize(width: 667, height: 375))
                window.rootViewController = nil
                window.isHidden = true
            }
        }
    }

    func testBasketballThreeXThreeLayoutRendersCleanlyOnCompactSE() throws {
        let state = BasketballMatchEngine.initial(leftName: "主队", rightName: "客队", gameMode: .threeXThree)
        let limit = BasketballMatchEngine.foulDisplayLimit(state)
        XCTAssertEqual(limit, 10)
        XCTAssertEqual(
            BasketballTeamPanelStatsLayout.foulDotRows(limit: limit),
            [[0, 1, 2, 3, 4], [5, 6, 7, 8, 9]]
        )

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 667, height: 375)
        let view = BasketballScoreboardView(
            initialSetup: SportsSetupResult(
                team1Name: "主队",
                team2Name: "客队",
                basketballMode: "three_x_three"
            )
        )
        let hosting = UIHostingController(rootView: view)
        window.rootViewController = hosting
        window.makeKeyAndVisible()
        hosting.view.frame = window.bounds
        hosting.view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(hosting.view.bounds.size, CGSize(width: 667, height: 375))
        window.rootViewController = nil
        window.isHidden = true
    }

    func testEightBallLocalizedName() throws {
        let zhHansPath = try XCTUnwrap(Bundle.main.path(forResource: "zh-Hans", ofType: "lproj"))
        let zhHantPath = try XCTUnwrap(Bundle.main.path(forResource: "zh-Hant", ofType: "lproj"))
        let zhHansBundle = try XCTUnwrap(Bundle(path: zhHansPath))
        let zhHantBundle = try XCTUnwrap(Bundle(path: zhHantPath))
        XCTAssertEqual(NSLocalizedString("scoreboard_billiards", bundle: zhHansBundle, comment: ""), "台球")
        XCTAssertEqual(NSLocalizedString("game_billiards", bundle: zhHansBundle, comment: ""), "普通台球")
        XCTAssertEqual(NSLocalizedString("game_billiards", bundle: zhHantBundle, comment: ""), "普通撞球")
        XCTAssertEqual(
            NSLocalizedString("game_eight_ball", bundle: zhHansBundle, comment: ""),
            "黑八"
        )
        XCTAssertEqual(
            NSLocalizedString("game_eight_ball", bundle: zhHantBundle, comment: ""),
            "黑八"
        )

    }

    func testScoreboardHostsRenderToastAboveMenuDialog() throws {
        XCTAssertLessThan(NineBallScoreboardLayerZIndex.chaseDialog, NineBallScoreboardLayerZIndex.transferDialog)
        XCTAssertLessThan(NineBallScoreboardLayerZIndex.transferDialog, NineBallScoreboardLayerZIndex.breakerPicker)
        XCTAssertLessThan(NineBallScoreboardLayerZIndex.breakerPicker, NineBallScoreboardLayerZIndex.breakerIntro)
        XCTAssertLessThan(NineBallScoreboardLayerZIndex.breakerIntro, NineBallScoreboardLayerZIndex.toast)

        func renderPNGImage(for rootView: AnyView) throws -> CGImage {
            let size = CGSize(width: 667, height: 375)
            let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: size)
            let hosting = UIHostingController(rootView: rootView)
            window.rootViewController = hosting
            window.makeKeyAndVisible()
            hosting.view.frame = window.bounds
            hosting.view.layoutIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.35))
            XCTAssertEqual(hosting.view.bounds.size, size)
            let format = UIGraphicsImageRendererFormat.default()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                hosting.view.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            window.rootViewController = nil
            window.isHidden = true
            return try XCTUnwrap(image.cgImage)
        }

        func rgbaBytes(from cgImage: CGImage) throws -> [UInt8] {
            let width = cgImage.width
            let height = cgImage.height
            let bytesPerRow = width * 4
            var buffer = [UInt8](repeating: 0, count: height * bytesPerRow)
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            let context = try XCTUnwrap(CGContext(
                data: &buffer,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ))
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return buffer
        }

        func countUnoccludedWhiteToastPixels(menuOnly: CGImage, menuAndToast: CGImage) throws -> Int {
            XCTAssertEqual(menuOnly.width, menuAndToast.width)
            XCTAssertEqual(menuOnly.height, menuAndToast.height)
            let width = menuAndToast.width
            let base = try rgbaBytes(from: menuOnly)
            let withToast = try rgbaBytes(from: menuAndToast)
            var count = 0
            // ToastView sits centered near the bottom edge (56pt from bottom on 667x375).
            // Any white toast text occluded by MenuDialog (#202124) yields zero diff, and any
            // white text dimmed behind menuScrim (black 0.54) stays below channel intensity ~118.
            // Only a ToastView layered above MenuDialog produces newly painted near-white pixels.
            for y in 240..<min(345, menuAndToast.height) {
                for x in 180..<min(487, width) {
                    let i = (y * width + x) * 4
                    let r1 = Int(withToast[i])
                    let g1 = Int(withToast[i + 1])
                    let b1 = Int(withToast[i + 2])
                    let r0 = Int(base[i])
                    let g0 = Int(base[i + 1])
                    let b0 = Int(base[i + 2])
                    let isNearWhite = r1 >= 210 && g1 >= 210 && b1 >= 210
                    let delta = max(abs(r1 - r0), max(abs(g1 - g0), abs(b1 - b0)))
                    if isNearWhite && delta >= 60 {
                        count += 1
                    }
                }
            }
            return count
        }

        let watchLink = PhoneWatchLinkService()
        let hosts: [(String, (String?) -> AnyView)] = [
            (
                "BasketballScoreboardView",
                { toast in
                    AnyView(
                        BasketballScoreboardView(
                            initialShowMenu: true,
                            initialToastMessage: toast
                        )
                        .environment(watchLink)
                    )
                }
            ),
            (
                "TwoSideScoreboardScaffold",
                { toast in
                    AnyView(
                        TwoSideScoreboardScaffold(
                            gameType: .eightBall,
                            leftName: "玩家1",
                            rightName: "玩家2",
                            leftScore: "0",
                            rightScore: "0",
                            leftDetail: nil,
                            rightDetail: nil,
                            finished: false,
                            onLeftTap: {},
                            onRightTap: {},
                            onUndo: { false },
                            onReset: {},
                            onExchange: {},
                            onBack: {},
                            initialShowMenu: true,
                            initialToastMessage: toast
                        ) { _, _ in
                            EmptyView()
                        }
                        .environment(watchLink)
                    )
                }
            ),
            (
                "ShotTrainingScoreboardView",
                { toast in
                    AnyView(
                        ShotTrainingScoreboardView(
                            initialShowMenu: true,
                            initialToastMessage: toast
                        )
                        .environment(watchLink)
                    )
                }
            ),
            (
                "NineBallChaseScoreboardView",
                { toast in
                    AnyView(
                        NineBallChaseScoreboardView(
                            initialShowMenu: true,
                            initialToastMessage: toast
                        )
                        .environment(watchLink)
                    )
                }
            )
        ]

        for (label, makeHost) in hosts {
            let menuOnly = try renderPNGImage(for: makeHost(nil))
            let menuAndToast = try renderPNGImage(for: makeHost("再按一次换边"))
            let whiteToastPixels = try countUnoccludedWhiteToastPixels(menuOnly: menuOnly, menuAndToast: menuAndToast)
            XCTAssertGreaterThan(
                whiteToastPixels,
                40,
                "\(label) rendered ToastView behind MenuDialog (whiteToastPixels=\(whiteToastPixels))"
            )
        }
    }

    func testFootballGoalBandScoreSlotComputesActualSlotWithoutDigitHeuristic() {
        let widePanel = CGSize(width: 420, height: 390)
        let wideBand = FootballGoalBand(width: widePanel.width, height: widePanel.height, stacked: false)
        let regularNoKickoff = wideBand.scoreSlot(panel: widePanel, five: false, kickoff: false)
        let regularKickoff = wideBand.scoreSlot(panel: widePanel, five: false, kickoff: true)
        let fiveNoKickoff = wideBand.scoreSlot(panel: widePanel, five: true, kickoff: false)
        let fiveKickoff = wideBand.scoreSlot(panel: widePanel, five: true, kickoff: true)

        XCTAssertEqual(regularNoKickoff.width, 420 - 2 * 14, accuracy: 0.01)
        XCTAssertEqual(regularKickoff.width, 420 - 2 * 130, accuracy: 0.01)
        XCTAssertEqual(fiveNoKickoff.width, 420 - 2 * 80, accuracy: 0.01)
        XCTAssertEqual(fiveKickoff.width, 420 - 2 * 130, accuracy: 0.01)
        XCTAssertEqual(regularNoKickoff.heightLimit, fiveNoKickoff.heightLimit, accuracy: 0.01)
        XCTAssertEqual(regularNoKickoff.heightLimit, max(18, (wideBand.top - widePanel.height / 2 - 5) / 0.45), accuracy: 0.01)

        let narrowPanel = CGSize(width: 240, height: 360)
        let narrowBand = FootballGoalBand(width: narrowPanel.width, height: narrowPanel.height, stacked: true)
        let narrowFive = narrowBand.scoreSlot(panel: narrowPanel, five: true, kickoff: false)
        let narrowKickoff = narrowBand.scoreSlot(panel: narrowPanel, five: true, kickoff: true)
        XCTAssertEqual(narrowFive.width, 240 - 2 * 62, accuracy: 0.01)
        XCTAssertEqual(narrowKickoff.width, 240 - 2 * 110, accuracy: 0.01)
    }

    func testTwoSideProjectionMainScoreDoesNotShrinkNamesOrSetsAcrossDigitCounts() throws {
        let viewports = [
            CGSize(width: 1280, height: 720),
            CGSize(width: 852, height: 393),
            CGSize(width: 393, height: 852)
        ]
        for projection in [ScoreboardExternalProjection.localProjection, .synchronizedDisplay] {
            for viewport in viewports {
                for gameID in ["football", "football_5v5", "pingpong", "snooker"] {
                    func model(leftScore: String, rightScore: String) throws -> DisplayTwoSideRenderModel {
                        var state = fixture(
                            gameID: gameID,
                            leftName: "主队",
                            rightName: "客队",
                            leftScore: leftScore,
                            rightScore: rightScore,
                            revision: 1
                        )
                        if gameID == "pingpong" {
                            state.teams[0].sets = 2
                            state.teams[1].sets = 1
                        }
                        return try XCTUnwrap(
                            DisplayPanelProjection(state: state, projection: projection)
                                .twoSideModel(for: .twoSide, viewport: viewport)
                        )
                    }

                    let baseline = try model(leftScore: "8", rightScore: "0")
                    for candidate in [("1111", "8"), ("8888", "8"), ("-9999", "8")] {
                        let wide = try model(leftScore: candidate.0, rightScore: candidate.1)
                        XCTAssertEqual(
                            wide.scoreFontSize,
                            baseline.scoreFontSize,
                            accuracy: 0.01,
                            "\(gameID) \(projection) \(viewport) \(candidate.0): main score ceiling should not use digit heuristic"
                        )
                        XCTAssertEqual(
                            wide.nameFontSize,
                            baseline.nameFontSize,
                            accuracy: 0.01,
                            "\(gameID) \(projection) \(viewport) \(candidate.0): team name should not shrink with score digits"
                        )
                        XCTAssertEqual(
                            wide.setsFontSize,
                            baseline.setsFontSize,
                            accuracy: 0.01,
                            "\(gameID) \(projection) \(viewport) \(candidate.0): set score should not shrink with score digits"
                        )
                    }
                }
            }
        }
    }

    func testMultiGridTileScoreCeilingIgnoresDigitCountHeuristic() {
        let cellSize = CGSize(width: 200, height: 320)
        let pref = ScoreboardTypographyPreference.default(font: .default)
        func resolve(_ text: String) -> ScoreboardTypographyResult {
            ScoreboardTypographyResolver.resolve(
                ScoreboardTypographyLayoutContext(
                    profile: .multi,
                    containerSize: cellSize,
                    nameText: "Player 1",
                    scoreText: text,
                    preference: pref,
                    horizontalPadding: 12,
                    reservedHeight: 20,
                    isLargeScreen: false
                )
            )
        }

        let singleBaseline = resolve("8")
        let singleCeiling = DisplayMultiGridSurface.tileScoreCeiling(
            singleRow: true,
            cellHeight: cellSize.height,
            scoreScale: 1,
            typography: singleBaseline
        )
        let multiCeilingBaseline = DisplayMultiGridSurface.tileScoreCeiling(
            singleRow: false,
            cellHeight: cellSize.height,
            scoreScale: 1,
            typography: singleBaseline
        )

        XCTAssertEqual(singleCeiling, cellSize.height * 0.28, accuracy: 0.01)
        for text in ["1111", "8888", "-9999"] {
            let resolved = resolve(text)
            XCTAssertEqual(
                DisplayMultiGridSurface.tileScoreCeiling(
                    singleRow: true,
                    cellHeight: cellSize.height,
                    scoreScale: 1,
                    typography: resolved
                ),
                singleCeiling,
                accuracy: 0.01,
                "singleRow score ceiling should not compress by digit count for \(text)"
            )
            XCTAssertEqual(
                DisplayMultiGridSurface.tileScoreCeiling(
                    singleRow: false,
                    cellHeight: cellSize.height,
                    scoreScale: 1,
                    typography: resolved
                ),
                multiCeilingBaseline,
                accuracy: 0.01,
                "multiRow score ceiling should use linkedScoreSize without heuristic cap for \(text)"
            )
            XCTAssertGreaterThan(
                resolved.linkedScoreSize,
                resolved.scoreFontSize,
                "\(text) in 200pt cell should not inherit heuristic width cap from scoreFontSize"
            )
        }
    }

    func testSharedScoreFitHandlesProportional1111Vs8888NegativeUndoAndTierIsolation() throws {
        let font = UIFont.systemFont(ofSize: 100, weight: .bold)
        let available = CGSize(width: 140, height: 120)
        func measure(_ text: String) -> CGSize {
            (text as NSString).size(withAttributes: [.font: font])
        }

        let onesLimit = try XCTUnwrap(ScoreGroupFit.limit(points: 100, natural: measure("1111"), available: available))
        let eightsLimit = try XCTUnwrap(ScoreGroupFit.limit(points: 100, natural: measure("8888"), available: available))
        let negativeLimit = try XCTUnwrap(ScoreGroupFit.limit(points: 100, natural: measure("-9999"), available: available))
        let singleLimit = try XCTUnwrap(ScoreGroupFit.limit(points: 100, natural: measure("8"), available: available))

        XCTAssertGreaterThan(onesLimit, eightsLimit, "Proportional 1111 should fit larger than 8888")
        XCTAssertLessThan(negativeLimit, eightsLimit, "Negative -9999 should fit tighter than 8888")
        XCTAssertEqual(singleLimit, 100, accuracy: 0.01)

        // Same-tier peers shrink together; bench tier stays isolated.
        var group: [ScoreTier: CGFloat] = [:]
        ScoreGroupFit.merge(&group, [.main: singleLimit])
        ScoreGroupFit.merge(&group, [.main: negativeLimit])
        ScoreGroupFit.merge(&group, [.bench: 42])
        XCTAssertEqual(group[.main] ?? 0, negativeLimit, accuracy: 0.01)
        XCTAssertEqual(group[.bench] ?? 0, 42, accuracy: 0.01)

        // Undo back to single digit recovers full main tier size without affecting bench.
        var undone: [ScoreTier: CGFloat] = [:]
        ScoreGroupFit.merge(&undone, [.main: singleLimit])
        ScoreGroupFit.merge(&undone, [.main: singleLimit])
        ScoreGroupFit.merge(&undone, [.bench: 42])
        XCTAssertEqual(undone[.main] ?? 0, singleLimit, accuracy: 0.01)
        XCTAssertEqual(undone[.bench] ?? 0, 42, accuracy: 0.01)
    }

    func testSharedScoresRender1111Vs8888NegativeUndoAndSeparateBenchTierOnScreen() throws {
        let size = CGSize(width: 360, height: 150)
        func board(_ text: String, probeOnly: Bool) -> some View {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { index in
                        Text(index == 2 ? text : "8")
                            .font(.system(size: 58, weight: .bold))
                            .foregroundStyle(probeOnly ? .clear : .white)
                            .overlay {
                                // Same-glyph probe inside sharedScoreSize content:
                                // does not affect layout/measurement of the real score,
                                // and inherits the exact scaleEffect computed for each cell.
                                Text("8")
                                    .font(.system(size: 58, weight: .bold))
                                    .fixedSize()
                                    .foregroundStyle(probeOnly ? .white : .clear)
                            }
                            .sharedScoreSize(58, tier: .main)
                            .frame(width: 120, height: 100)
                    }
                }
                Text("8")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                    .sharedScoreSize(30, tier: .bench)
                    .frame(width: 120, height: 50)
            }
            .background(.black)
            .scoreSizeGroup()
        }

        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        let controller = UIHostingController(rootView: board("8", probeOnly: false))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        func renderHeights(_ text: String, probeOnly: Bool) throws -> (main: [Int], bench: Int) {
            controller.rootView = board(text, probeOnly: probeOnly)
            controller.view.layoutIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                controller.view.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: true)
            }
            let context = try XCTUnwrap(CGContext(
                data: nil,
                width: 360,
                height: 150,
                bitsPerComponent: 8,
                bytesPerRow: 360,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ))
            context.draw(try XCTUnwrap(image.cgImage), in: CGRect(origin: .zero, size: size))
            let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            var mainHeights = [Int](repeating: 0, count: 3)
            for cell in 0..<3 {
                for y in 0..<100 {
                    let offset = y * 360 + cell * 120
                    if (0..<120).contains(where: { pixels[offset + $0] > 128 }) { mainHeights[cell] += 1 }
                }
            }
            var benchHeight = 0
            for y in 100..<150 {
                let offset = y * 360
                if (0..<360).contains(where: { pixels[offset + $0] > 128 }) { benchHeight += 1 }
            }
            return (mainHeights, benchHeight)
        }

        func measureGroup(_ label: String, text: String) throws -> (realMain: [Int], probeMain: [Int], bench: Int) {
            let real = try renderHeights(text, probeOnly: false)
            let probe = try renderHeights(text, probeOnly: true)
            let realDiff = (real.main.max() ?? 0) - (real.main.min() ?? 0)
            let probeDiff = (probe.main.max() ?? 0) - (probe.main.min() ?? 0)
            print("Shared score fit [\(label)] text=\(text) realMain=\(real.main) realDiff=\(realDiff) probeMain=\(probe.main) probeDiff=\(probeDiff) bench=\(real.bench) probeBench=\(probe.bench)")
            XCTAssertGreaterThan(real.main.min() ?? 0, 10, "\(label): real score ink missing realMain=\(real.main)")
            XCTAssertGreaterThan(probe.main.min() ?? 0, 10, "\(label): same-glyph probe ink missing probeMain=\(probe.main)")
            XCTAssertLessThanOrEqual(
                abs(real.main[0] - real.main[1]),
                1,
                "\(label): same-glyph real peers diverged realMain=\(real.main)"
            )
            XCTAssertLessThanOrEqual(
                abs(probe.main[0] - real.main[0]),
                1,
                "\(label): probe diverged from real cell 0 realMain=\(real.main) probeMain=\(probe.main)"
            )
            XCTAssertLessThanOrEqual(
                abs(probe.main[1] - real.main[1]),
                1,
                "\(label): probe diverged from real cell 1 realMain=\(real.main) probeMain=\(probe.main)"
            )
            XCTAssertLessThanOrEqual(
                probeDiff,
                1,
                "\(label): same-glyph probe ink heights diverged realMain=\(real.main) probeMain=\(probe.main)"
            )
            XCTAssertLessThanOrEqual(
                abs(probe.bench - real.bench),
                1,
                "\(label): bench probe diverged bench=\(real.bench) probeBench=\(probe.bench)"
            )
            return (real.main, probe.main, real.bench)
        }

        let normal = try measureGroup("normal", text: "8")
        let ones = try measureGroup("ones", text: "1111")
        let eights = try measureGroup("eights", text: "8888")
        let negative = try measureGroup("negative", text: "-9999")
        let undone = try measureGroup("undone", text: "8")

        XCTAssertGreaterThan(ones.realMain[0], eights.realMain[0], "Proportional 1111 should render taller than 8888")
        XCTAssertGreaterThan(ones.probeMain[2], eights.probeMain[2], "Proportional 1111 probe should render taller than 8888")
        XCTAssertLessThan(negative.realMain[0], eights.realMain[0], "Negative -9999 should shrink peers further than 8888")
        XCTAssertLessThan(negative.probeMain[2], eights.probeMain[2], "Negative -9999 probe should shrink further than 8888")
        XCTAssertEqual(undone.realMain, normal.realMain, "Undo should recover all main-tier peers to original height")
        XCTAssertEqual(undone.probeMain, normal.probeMain, "Undo should recover all main-tier probes to original height")
        XCTAssertEqual(ones.bench, normal.bench, "Bench tier should stay isolated from main-tier shrinking")
        XCTAssertEqual(negative.bench, normal.bench, "Bench tier should stay isolated from negative main score")
    }

    func testFootballKickoffVisibilityMatchesOverlayChromeAndSE2Slot() {
        XCTAssertTrue(
            ScoreboardTemplate.isFootballKickoffVisible(
                hasKickoffOverlay: true,
                hasContentOverlay: true,
                isEditMode: false,
                isStyleEditing: false,
                showDisplaySettings: false,
                usesPhotoTheme: false,
                hasFootballClock: true
            ),
            "Non-edit pre-kickoff football board should keep kickoff card reservation"
        )
        XCTAssertFalse(
            ScoreboardTemplate.isFootballKickoffVisible(
                hasKickoffOverlay: true,
                hasContentOverlay: true,
                isEditMode: true,
                isStyleEditing: false,
                showDisplaySettings: false,
                usesPhotoTheme: false,
                hasFootballClock: true
            ),
            "Score edit mode hides kickoff overlay and must not report it visible"
        )
        XCTAssertFalse(
            ScoreboardTemplate.isFootballKickoffVisible(
                hasKickoffOverlay: true,
                hasContentOverlay: true,
                isEditMode: false,
                isStyleEditing: true,
                showDisplaySettings: false,
                usesPhotoTheme: false,
                hasFootballClock: true
            ),
            "Style edit mode hides kickoff overlay and must not reserve 220pt for it"
        )
        XCTAssertFalse(
            ScoreboardTemplate.isFootballKickoffVisible(
                hasKickoffOverlay: true,
                hasContentOverlay: true,
                isEditMode: false,
                isStyleEditing: false,
                showDisplaySettings: true,
                usesPhotoTheme: false,
                hasFootballClock: true
            ),
            "Display settings hides kickoff overlay and must not reserve 220pt for it"
        )
        XCTAssertFalse(
            ScoreboardTemplate.isFootballKickoffVisible(
                hasKickoffOverlay: true,
                hasContentOverlay: true,
                isEditMode: false,
                isStyleEditing: false,
                showDisplaySettings: false,
                usesPhotoTheme: true,
                hasFootballClock: true
            ),
            "Photo theme suppresses contentOverlayProvider kickoff card on football boards"
        )

        // SE2 landscape (667 x 375) -> half panel 333.5 x 375.
        let se2Panel = CGSize(width: 667.0 / 2.0, height: 375.0)
        let band = FootballGoalBand(width: se2Panel.width, height: se2Panel.height, stacked: false)
        let footballKickoffSlot = band.scoreSlot(panel: se2Panel, five: false, kickoff: true)
        let footballHiddenKickoffSlot = band.scoreSlot(panel: se2Panel, five: false, kickoff: false)
        let futsalHiddenKickoffSlot = band.scoreSlot(panel: se2Panel, five: true, kickoff: false)

        XCTAssertEqual(footballKickoffSlot.width, 113.5, accuracy: 0.01)
        XCTAssertEqual(footballHiddenKickoffSlot.width, 305.5, accuracy: 0.01)
        XCTAssertEqual(futsalHiddenKickoffSlot.width, 173.5, accuracy: 0.01)

        // In score edit mode (TeamSection else branch), +/- buttons (50*2) + spacing (16*2) = 132pt
        // leave 201.5pt for the shared-size score text rather than 113.5pt.
        let editControlsAndSpacing: CGFloat = 50 * 2 + 16 * 2
        let editScoreSlotWidth = se2Panel.width - editControlsAndSpacing
        XCTAssertEqual(editScoreSlotWidth, 201.5, accuracy: 0.01)

        let editCeiling = ScoreboardLayoutMetrics.editMainScoreFontSize(
            regularSize: ScoreboardLayoutMetrics.mainScoreFontSize(halfViewportHeight: se2Panel.height)
        )
        let regularScoreLimit = ScoreGroupFit.limit(
            points: editCeiling,
            natural: CGSize(width: 120, height: editCeiling),
            available: CGSize(width: editScoreSlotWidth, height: se2Panel.height)
        )
        let wideScoreLimit = ScoreGroupFit.limit(
            points: editCeiling,
            natural: CGSize(width: 260, height: editCeiling),
            available: CGSize(width: editScoreSlotWidth, height: se2Panel.height)
        )
        XCTAssertEqual(regularScoreLimit ?? 0, editCeiling, accuracy: 0.01)
        XCTAssertGreaterThan(wideScoreLimit ?? 0, 0)
        XCTAssertLessThan(wideScoreLimit ?? .greatestFiniteMagnitude, editCeiling)

        var merged: [ScoreTier: CGFloat] = [:]
        if let regularScoreLimit { ScoreGroupFit.merge(&merged, [.main: regularScoreLimit]) }
        if let wideScoreLimit { ScoreGroupFit.merge(&merged, [.main: wideScoreLimit]) }
        XCTAssertEqual(merged[.main] ?? 0, wideScoreLimit ?? -1, accuracy: 0.01)
    }
}

@MainActor
private final class PurchaseGateInvocationCounter {
    var value = 0
}
