import CoreImage
import RecordCore
import ScoreCore
import UIKit
import XCTest
@testable import jifen

@MainActor
final class RecordShareTests: XCTestCase {
    func testSnapshotRetryStopsAtFirstSuccessOrTwoFailures() async throws {
        for succeedsOn in 1...3 {
            var attempts = 0
            let result = try await RecordShareExporter.renderWithRetry {
                attempts += 1
                return attempts == succeedsOn ? Data([42]) : nil
            }
            XCTAssertEqual(attempts, min(succeedsOn, 2))
            XCTAssertEqual(result, succeedsOn <= 2 ? Data([42]) : nil)
        }
    }

    func testCancelledSnapshotNeverRetries() async {
        var attempts = 0
        let work = Task { @MainActor in
            try await RecordShareExporter.renderWithRetry {
                attempts += 1
                withUnsafeCurrentTask { $0?.cancel() }
                return nil
            }
        }
        do {
            _ = try await work.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(attempts, 1)
    }

    private final class RecordingSink: AnalyticsSink {
        private(set) var events: [(name: String, attributes: [String: Any])] = []

        func track(event: String, attributes: [String: Any]) {
            events.append((event, attributes))
        }

        func reset() { events.removeAll() }
    }

    override func tearDown() {
        AppAnalytics.restoreProductionSink()
        super.tearDown()
    }

    // MARK: - QR policy

    func testMatchCardQRCodePolicyUsesDomesticHostOnlyForSimplifiedChinese() {
        XCTAssertEqual(
            RecordShareQRCodePolicy.matchCardURL(localization: "zh-Hans"),
            "https://jifenqi.com/download?utm_source=ios&utm_medium=qr&utm_campaign=match_card"
        )
        for localization in ["zh-Hant", "zh-HK", "zh-TW", "zh-MO", "en", "ja", "fr-CA"] {
            XCTAssertEqual(
                RecordShareQRCodePolicy.matchCardURL(localization: localization),
                "https://iscoreboard.live/download?utm_source=ios&utm_medium=qr&utm_campaign=match_card",
                localization
            )
        }
        XCTAssertEqual(
            RecordShareQRCodePolicy.dailyPosterURL(localization: "en"),
            "https://jifenqi.com/download?utm_source=ios&utm_medium=qr&utm_campaign=vip_daily"
        )
        XCTAssertEqual(
            RecordShareQRCodePolicy.newYearPosterURL(localization: "zh-Hant"),
            "https://jifenqi.com/download?utm_source=ios&utm_medium=qr&utm_campaign=vip_ny2027"
        )
    }

    // MARK: - Funnel contract

    func testShareFunnelDedupesEntryViewAndMapsOutcomes() async {
        let sink = RecordingSink()
        AppAnalytics.installSinkForTesting(sink)

        let impression = RecordShareImpression()
        impression.visible(source: .gameOver, gameType: .basketball)
        impression.visible(source: .gameOver, gameType: .basketball)
        XCTAssertEqual(sink.events.count, 1)
        XCTAssertEqual(sink.events.first?.name, "select_content")
        XCTAssertEqual(sink.events.first?.attributes["source_page"] as? String, "game_over")
        XCTAssertEqual(sink.events.first?.attributes["content_type"] as? String, "record_share")
        XCTAssertEqual(sink.events.first?.attributes["result"] as? String, "entry_view")

        sink.reset()
        let outcomes: [(RecordShareOutcome, String)] = [
            (.shared, "share_panel"),
            (.cancelled, "cancelled"),
            (.recordNotReady, "record_not_ready"),
            (.failed, "failed")
        ]
        for (outcome, expected) in outcomes {
            sink.reset()
            let result = await AppAnalytics.trackRecordShareLaunch(source: .recordDetail, gameType: .pingpong) {
                outcome
            }
            XCTAssertEqual(result, outcome)
            XCTAssertEqual(sink.events.map(\.name), ["select_content", "select_content"])
            XCTAssertEqual(sink.events.map { $0.attributes["result"] as? String }, ["click", expected])
            XCTAssertEqual(sink.events.map { $0.attributes["source_page"] as? String }, ["record_detail", "record_detail"])
        }

        sink.reset()
        do {
            _ = try await AppAnalytics.trackRecordShareLaunch(source: .gameOver, gameType: .basketball) {
                throw CancellationError()
            }
            XCTFail("Cancellation must be rethrown")
        } catch is CancellationError {
            XCTAssertEqual(sink.events.map { $0.attributes["result"] as? String }, ["click", "cancelled"])
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    func testTrainingGamesNeverEmitRecordShareFunnelEvents() async {
        let sink = RecordingSink()
        AppAnalytics.installSinkForTesting(sink)
        let trainingTypes: [jifen.GameType] = [.basketballTraining, .footballShootingTraining]
        for gameType in trainingTypes {
            let impression = RecordShareImpression()
            impression.visible(source: .gameOver, gameType: gameType)
            impression.visible(source: .recordDetail, gameType: gameType)
            var performed = false
            let outcome: RecordShareOutcome = await AppAnalytics.trackRecordShareLaunch(source: .gameOver, gameType: gameType) {
                performed = true
                return .shared
            }
            XCTAssertEqual(outcome, .shared)
            XCTAssertTrue(performed)
            XCTAssertTrue(sink.events.isEmpty, "\(gameType) must not emit record share events")
        }
    }

    // MARK: - QR decoding from real rendered bitmaps

    func testShareQRCodeRendererDecodesTargetURLsAtExportScales() throws {
        for localization in ["zh-Hans", "zh-Hant", "zh-HK", "zh-TW", "en", "ja", "fr-CA"] {
            let expected = RecordShareQRCodePolicy.matchCardURL(localization: localization)
            for scale in [CGFloat(1), 2, 3] {
                let image = try XCTUnwrap(
                    ShareQRCodeRenderer.image(message: expected, pointSize: 52, displayScale: scale),
                    "\(localization) @\(scale)x"
                )
                XCTAssertEqual(image.size, CGSize(width: 52, height: 52))
                let payloads = decodeQRCodePayloads(from: image)
                XCTAssertTrue(payloads.contains(expected), "\(localization) @\(scale)x decoded \(payloads)")
                for payload in payloads {
                    XCTAssertFalse(payload.contains("record"), payload)
                    XCTAssertTrue(payload.hasPrefix("https://"))
                }
            }
        }
    }

    func testExportedShareCardsForRequiredSportsAreNonBlankAndDecodeMatchCard() throws {
        let records = makeSportRecords()
        let exportDirectory = exportDirectoryPath
        if let exportDirectory {
            try FileManager.default.createDirectory(atPath: exportDirectory, withIntermediateDirectories: true)
        }
        let expectedURL = RecordShareQRCodePolicy.matchCardURL(localization: RecordShareStrings.localization)
        for (name, record) in records {
            let image = try XCTUnwrap(RecordShareExporter.makeCardImage(record: record, scale: 3), name)
            XCTAssertEqual(image.size.width, RecordShareExporter.cardWidth, accuracy: 2, name)
            XCTAssertGreaterThan(image.size.height, 280, name)
            XCTAssertFalse(isBlank(image), "\(name) rendered blank")
            let payloads = decodeQRCodePayloads(from: image, cropBottomFraction: 0.35)
            XCTAssertTrue(payloads.contains(expectedURL), "\(name) QR payloads: \(payloads)")
            if let exportDirectory, let data = image.pngData() {
                try data.write(to: URL(fileURLWithPath: exportDirectory).appendingPathComponent("share-card-\(name).png"))
            }
        }
    }

    func testShareCardDownloadHintExcludesTrainingOnly() {
        XCTAssertTrue(RecordSharePolicy.showsDownloadHint(for: .basketball))
        XCTAssertTrue(RecordSharePolicy.showsDownloadHint(for: .pingpong))
        XCTAssertTrue(RecordSharePolicy.showsDownloadHint(for: .douniu))
        XCTAssertTrue(RecordSharePolicy.showsDownloadHint(for: .nineBall))
        XCTAssertTrue(RecordSharePolicy.showsDownloadHint(for: .eightBall))
        XCTAssertFalse(RecordSharePolicy.showsDownloadHint(for: .basketballTraining))
        XCTAssertFalse(RecordSharePolicy.showsDownloadHint(for: .footballShootingTraining))
    }

    // MARK: - Share controller failure / not-ready path

    func testShareControllerReportsRecordNotReadyAndLogsFunnel() async {
        let sink = RecordingSink()
        AppAnalytics.installSinkForTesting(sink)
        let controller = RecordShareController()
        let result = await withCheckedContinuation { continuation in
            controller.share(
                recordID: "missing-record-id",
                record: nil,
                gameType: .basketball,
                source: .gameOver,
                anchorRect: .zero
            ) { outcome, message in
                continuation.resume(returning: (outcome, message))
            }
        }
        XCTAssertEqual(result.0, .recordNotReady)
        XCTAssertEqual(result.1, RecordShareStrings.notReady)
        XCTAssertFalse(controller.isSharing)
        XCTAssertEqual(sink.events.map(\.name), ["select_content", "select_content"])
        XCTAssertEqual(sink.events.map { $0.attributes["result"] as? String }, ["click", "record_not_ready"])
        XCTAssertEqual(sink.events.map { $0.attributes["source_page"] as? String }, ["game_over", "game_over"])
        XCTAssertEqual(sink.events.map { $0.attributes["content_type"] as? String }, ["record_share", "record_share"])
    }

    func testShareControllerTrainingRecordKeepsLegacyPathWithoutFunnelEvents() async {
        let sink = RecordingSink()
        AppAnalytics.installSinkForTesting(sink)
        let controller = RecordShareController()
        let result = await withCheckedContinuation { continuation in
            controller.share(
                recordID: "missing-training-record",
                record: nil,
                gameType: .basketballTraining,
                source: .gameOver,
                anchorRect: .zero
            ) { outcome, message in
                continuation.resume(returning: (outcome, message))
            }
        }
        XCTAssertEqual(result.0, .recordNotReady)
        XCTAssertFalse(controller.isSharing)
        XCTAssertTrue(sink.events.isEmpty, "training share must not emit record share funnel events")
    }

    func testLongShareCardKeepsFooterAndQRCodeWithoutCropping() throws {
        var rotation = RotationMatch(id: "b-longimage", start: 0, names: ["甲", "乙", "丙"])
        for index in 0..<12 {
            let active = rotation.lineup.active
            guard let seat = active.first else { break }
            rotation = rotation.win(seat: seat, now: Int64(index * 10 + 1)).advance(keep: index % 2 == 0)
        }
        rotation = rotation.finish(now: 200)
        XCTAssertEqual(rotation.racks.count, 12)
        let record = threePoolRecord(id: "b-longimage", start: Date(timeIntervalSince1970: 1_788_321_600), rotation: rotation)
        let image = try XCTUnwrap(RecordShareExporter.makeCardImage(record: record, scale: 3))
        XCTAssertEqual(image.size.width, RecordShareExporter.cardWidth, accuracy: 2)
        XCTAssertGreaterThan(image.size.height, 520, "long card should grow instead of clipping racks")
        XCTAssertFalse(isBlank(image))
        let expectedURL = RecordShareQRCodePolicy.matchCardURL(localization: RecordShareStrings.localization)
        let payloads = decodeQRCodePayloads(from: image, cropBottomFraction: 0.25)
        XCTAssertTrue(payloads.contains(expectedURL), "long card QR payloads: \(payloads)")
        if let exportDirectory = exportDirectoryPath {
            try FileManager.default.createDirectory(atPath: exportDirectory, withIntermediateDirectories: true)
            if let data = image.pngData() {
                try data.write(to: URL(fileURLWithPath: exportDirectory).appendingPathComponent("share-card-longimage.png"))
            }
        }
    }

    // MARK: - Fixtures

    private func makeSportRecords() -> [(String, ScoreboardRecord)] {
        let start = Date(timeIntervalSince1970: 1_788_321_600)
        var result: [(String, ScoreboardRecord)] = []

        let names = ["陈一", "林二", "张三", "李四"]
        for rules in [
            PoolDoubles.raceShotRules(red: names[0], blue: names[2], target: 3),
            PairRules(names: names, trackBalls: true, target: 3)
        ] {
            var match = PoolDoubles.start(rules: rules, first: 0)
            match.score = [3, 1]
            match.done = true
            let key = rules.singles ? "eight-ball-race" : "eight-ball-pair"
            result.append((key, PairDoublesRecordSupport.makeRecord(
                match: match, flipped: false, recordID: key, startedAt: start,
                endedAt: start.addingTimeInterval(600), note: nil
            )))
        }

        var snooker = SnookerState.initial(maxFrames: 3, initialReds: 10)
        snooker.doubles = SnookerDoubles(names: names, breaker: .left, byShot: true, winnerBreaks: true)
        result.append(("snooker-pair", ScoreboardRecord(
            id: "snooker-pair", gameType: .snooker, startTime: start,
            endTime: start.addingTimeInterval(900), duration: 900,
            team1Name: "陈一 / 林二", team2Name: "张三 / 李四", team1FinalScore: 75, team2FinalScore: 12,
            team1SetScore: 2, team2SetScore: 1, winner: "left", totalScoreChanges: 21,
            projectConfiguration: ScoreboardRecordConfiguration.snooker(state: snooker).mapValues(AnyCodable.init),
            status: .finished
        )))

        result.append(("basketball", ScoreboardRecord(
            id: "b-basketball", gameType: .basketball, startTime: start,
            endTime: start.addingTimeInterval(1_800), duration: 1_800,
            team1Name: "红队", team2Name: "蓝队", team1FinalScore: 78, team2FinalScore: 72,
            team1SetScore: 2, team2SetScore: 1, winner: "left",
            detailedActions: [
                .init(type: .matchStarted, epochMilliseconds: 1, scores: [0, 0]),
                .init(type: .periodFinished, epochMilliseconds: 2, scores: [24, 20], setNumber: 1, periodNumber: 1, winner: .team1),
                .init(type: .periodFinished, epochMilliseconds: 3, scores: [46, 45], setNumber: 2, periodNumber: 2, winner: .team2),
                .init(type: .periodFinished, epochMilliseconds: 4, scores: [78, 72], setNumber: 3, periodNumber: 3, winner: .team1),
                .init(type: .matchFinished, epochMilliseconds: 5, scores: [78, 72], setScores: [2, 1], winner: .team1)
            ],
            totalScoreChanges: 4, status: .finished
        )))

        result.append(("pingpong", ScoreboardRecord(
            id: "b-pingpong", gameType: .pingpong, startTime: start,
            endTime: start.addingTimeInterval(1_260), duration: 1_260,
            team1Name: "甲", team2Name: "乙", team1FinalScore: 11, team2FinalScore: 9,
            team1SetScore: 2, team2SetScore: 1, winner: "left",
            detailedActions: [
                .init(type: .matchStarted, epochMilliseconds: 1, scores: [0, 0]),
                .init(type: .setFinished, epochMilliseconds: 2, scores: [11, 8], setScores: [1, 0], setNumber: 1, winner: .team1),
                .init(type: .setFinished, epochMilliseconds: 3, scores: [8, 11], setScores: [1, 1], setNumber: 2, winner: .team2),
                .init(type: .setFinished, epochMilliseconds: 4, scores: [11, 9], setScores: [2, 1], setNumber: 3, winner: .team1),
                .init(type: .matchFinished, epochMilliseconds: 5, scores: [11, 9], setScores: [2, 1], winner: .team1)
            ],
            totalScoreChanges: 3, status: .finished
        )))

        var douniuState = DouniuRules.createState(
            config: DouniuConfig(mode: .wheel, playerCount: 4, target: 15, scoringSystem: .oneTwo),
            names: ["甲", "乙", "丙", "丁"],
            now: 1_788_321_600_000,
            id: "b-douniu"
        )
        var douniuClock: Int64 = 1_788_321_600_000
        var douniuSteps = 0
        while !douniuState.finished, douniuSteps < 100 {
            douniuSteps += 1
            douniuClock += 30_000
            let attacker = douniuState.attackerId
            if attacker == 1 {
                douniuState = DouniuRules.score(state: douniuState, actorId: 1, valueIndex: 1, now: douniuClock) ?? douniuState
            } else {
                douniuState = DouniuRules.score(state: douniuState, actorId: attacker, valueIndex: 0, now: douniuClock) ?? douniuState
                douniuClock += 15_000
                if !douniuState.finished {
                    douniuState = DouniuRules.miss(state: douniuState, actorId: douniuState.attackerId, now: douniuClock) ?? douniuState
                }
            }
        }
        XCTAssertTrue(douniuState.finished, "douniu fixture must reach a natural finish")
        XCTAssertEqual(douniuState.endReason, .natural)
        result.append(("douniu", DouniuSession.makeRecord(state: douniuState, showMatchTime: true)))

        result.append(("nineball", ScoreboardRecord(
            id: "b-nineball", gameType: .nineBall, startTime: start,
            endTime: start.addingTimeInterval(900), duration: 900,
            team1Name: "甲", team2Name: "乙", team1FinalScore: 31, team2FinalScore: 24,
            winner: "left",
            actions: ["1|nine_ball_shot_pot:0:+1"],
            totalScoreChanges: 2,
            extraData: [
                "players": AnyCodable([
                    ["name": "甲", "score": 31],
                    ["name": "乙", "score": 24],
                    ["name": "丙", "score": 18]
                ]),
                "chaseRuleVersion": AnyCodable(2),
                "chasePlayerPoints": AnyCodable([31, 24, 18])
            ],
            status: .finished
        )))

        let rotation = RotationMatch(id: "b-threepool", start: 0, names: ["甲", "乙", "丙"])
            .win(seat: 0, now: 1)
            .advance(keep: true)
            .win(seat: 1, now: 2)
        result.append(("threepool", threePoolRecord(id: "b-threepool", start: start, rotation: rotation)))

        let pairRules = PairDoublesRulesCodec.makeRules(
            names: ["甲", "乙", "丙", "丁"],
            target: 3,
            receiving: 0,
            bonus: 1,
            byVisit: true,
            winnerBreak: false,
            randomTeams: false,
            trackBalls: true,
            callBlack: true
        )
        var pairMatch = PoolDoubles.start(rules: pairRules, first: 1)
        PoolDoubles.play(&pairMatch, kind: .miss, time: 1_000)
        PoolDoubles.play(&pairMatch, kind: .win, time: 2_000)
        PoolDoubles.play(&pairMatch, kind: .miss, time: 3_000)
        PoolDoubles.play(&pairMatch, kind: .win, time: 4_000)
        let pairRecord = PairDoublesRecordSupport.makeRecord(
            match: pairMatch, flipped: false, recordID: "b-pooldoubles",
            startedAt: start, endedAt: start.addingTimeInterval(480), note: nil
        )
        result.append(("pooldoubles", pairRecord))

        for game in [jifen.GameType.multiScoreboard, .uno] {
            var multi = ScoreboardRecord(
                id: "share-\(game.rawValue)", gameType: game, startTime: start,
                endTime: start.addingTimeInterval(600), duration: 600,
                team1Name: "A", team2Name: "B", team1FinalScore: 10, team2FinalScore: 20,
                winner: nil, totalScoreChanges: 6, status: .finished
            )
            let players: [[String: Any]] = (1...6).map { ["name": "P\($0)", "finalScore": $0 * 10] }
            multi.extraData = ["players": AnyCodable(players)]
            XCTAssertEqual(multi.displayParticipants.count, 6)
            result.append((game == .uno ? "uno" : "multi", multi))
        }

        result.append(("longnames", ScoreboardRecord(
            id: "b-longnames", gameType: .basketball, startTime: start,
            endTime: start.addingTimeInterval(600), duration: 600,
            team1Name: "这是一个非常非常长的球队名称用于验证长姓名布局不会截断关键信息",
            team2Name: "Another Extremely Long Opponent Team Name For Layout Verification",
            team1FinalScore: 101, team2FinalScore: 99, winner: "left",
            detailedActions: [
                .init(type: .matchStarted, epochMilliseconds: 1, scores: [0, 0]),
                .init(type: .matchFinished, epochMilliseconds: 2, scores: [101, 99], winner: .team1)
            ],
            totalScoreChanges: 1, status: .finished
        )))

        return result
    }

    // MARK: - Fixture helpers

    /// 测试运行在模拟器内，但可写宿主文件系统；导出图写到仓库 B/shots/exports 供报告引用。
    /// 可用 JIFEN_B_SHARE_EXPORT_DIR 覆盖；目录不存在时不创建，避免在别的检出里产生杂项。
    private var exportDirectoryPath: String? {
        if let override = ProcessInfo.processInfo.environment["JIFEN_B_SHARE_EXPORT_DIR"], !override.isEmpty {
            return override
        }
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let candidate = repoRoot.appendingPathComponent("B/shots/exports")
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: candidate.deletingLastPathComponent().path, isDirectory: &isDirectory),
              isDirectory.boolValue else { return nil }
        return candidate.path
    }

    private func threePoolRecord(id: String, start: Date, rotation: RotationMatch) -> ScoreboardRecord {
        let scores = rotation.scores
        var record = ScoreboardRecord(
            id: id, gameType: .eightBall, startTime: start,
            endTime: start.addingTimeInterval(600), duration: 600,
            team1Name: rotation.names[0], team2Name: rotation.names[1],
            team1FinalScore: scores.first ?? 0, team2FinalScore: scores.dropFirst().first ?? 0,
            winner: "left", totalScoreChanges: rotation.racks.count, status: .finished
        )
        record.extraData = [
            "billiardsRotation": ThreePoolRulesCodec.anyCodable(rotation.rules)!,
            "threePoolActions": ThreePoolRulesCodec.anyCodable(rotation.actions())!,
            "players": AnyCodable(rotation.names.enumerated().map { index, name in
                let score = scores.indices.contains(index) ? scores[index] : 0
                return ["name": name, "finalScore": score, "score": score, "playerId": index]
            })
        ]
        return record
    }

    // MARK: - Image helpers

    private func isBlank(_ image: UIImage) -> Bool {
        guard let cgImage = image.cgImage else { return true }
        let width = 32, height = 32
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return true }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        let luminance = stride(from: 0, to: pixels.count, by: 4).map { Int(pixels[$0]) + Int(pixels[$0 + 1]) + Int(pixels[$0 + 2]) }
        let distinct = Set(luminance).count
        return distinct < 4
    }

    private func decodeQRCodePayloads(from image: UIImage, cropBottomFraction: CGFloat? = nil) -> [String] {
        guard let cgImage = image.cgImage else { return [] }
        var target = CIImage(cgImage: cgImage)
        if let fraction = cropBottomFraction {
            let extent = target.extent
            let cropRect = CGRect(x: extent.minX, y: extent.minY, width: extent.width, height: extent.height * fraction)
            target = target.cropped(to: cropRect)
        }
        let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        )
        let features = detector?.features(in: target) ?? []
        return features.compactMap { ($0 as? CIQRCodeFeature)?.messageString }
    }

    // MARK: - B1 / B2 / B3 overview summary model

    func testMultiScoreboardDetailOverviewShowsFullPlayerGridWithTiedLeaders() {
        let start = Date(timeIntervalSince1970: 1_788_321_600)
        var record = ScoreboardRecord(
            id: "b1-multi-detail",
            gameType: .multiScoreboard,
            startTime: start,
            endTime: start.addingTimeInterval(300),
            duration: 300,
            team1Name: "甲",
            team2Name: "乙",
            team1FinalScore: 20,
            team2FinalScore: 20,
            totalScoreChanges: 4,
            status: .finished
        )
        record.extraData = [
            "players": AnyCodable([
                ["playerId": 0, "name": "甲", "finalScore": 20] as [String: Any],
                ["playerId": 1, "name": "乙", "finalScore": 20] as [String: Any],
                ["playerId": 2, "name": "丙", "finalScore": 12] as [String: Any]
            ])
        ]

        let model = RecordOverviewSummaryModel.build(record: record, forShare: false)
        guard case .grid(let items, let columns, _, _) = model.style else {
            return XCTFail("Non-share multiScoreboard must render full-player grid")
        }
        XCTAssertEqual(columns, 2)
        XCTAssertEqual(items.map(\.scoreText), ["20", "20", "12"])
        XCTAssertEqual(items.map(\.isHighlighted), [true, true, false])
    }

    func testMultiScoreboardShareHeroCoversNormalTiedDecidedAndUnfinished() {
        let start = Date(timeIntervalSince1970: 1_788_321_600)
        func makeMulti(
            players: [[String: Any]],
            winnerIds: [Int]? = nil,
            status: ScoreboardRecordStatus = .finished,
            endedEarly: Bool = false
        ) -> ScoreboardRecord {
            var extra: [String: AnyCodable] = ["players": AnyCodable(players)]
            if let winnerIds { extra["winnerPlayerIds"] = AnyCodable(winnerIds) }
            if endedEarly { extra[MatchEndSession.endedEarlyKey] = AnyCodable(true) }
            return ScoreboardRecord(
                id: "b2-multi",
                gameType: .multiScoreboard,
                startTime: start,
                endTime: status == .finished ? start.addingTimeInterval(300) : nil,
                duration: 300,
                team1Name: "甲",
                team2Name: "乙",
                team1FinalScore: 20,
                team2FinalScore: 15,
                totalScoreChanges: 3,
                extraData: extra,
                status: status
            )
        }

        // Single normal winner: no extra subtitle
        let normal = RecordOverviewSummaryModel.build(
            record: makeMulti(players: [
                ["playerId": 0, "name": "甲", "finalScore": 25],
                ["playerId": 1, "name": "乙", "finalScore": 15]
            ]),
            forShare: true
        )
        guard case .multiHero(let normalHero) = normal.style else { return XCTFail("Expected multiHero") }
        XCTAssertEqual(normalHero.title, "甲")
        XCTAssertEqual(normalHero.scoreText, "25")
        XCTAssertNil(normalHero.subtitle)
        XCTAssertNil(normalHero.subtitleKey)

        // Tied leaders: record_tied_players + rabbit_tied_first
        let tied = RecordOverviewSummaryModel.build(
            record: makeMulti(players: [
                ["playerId": 0, "name": "甲", "finalScore": 20],
                ["playerId": 1, "name": "乙", "finalScore": 20],
                ["playerId": 2, "name": "丙", "finalScore": 10]
            ]),
            forShare: true
        )
        guard case .multiHero(let tiedHero) = tied.style else { return XCTFail("Expected multiHero") }
        XCTAssertEqual(tiedHero.scoreText, "20")
        XCTAssertEqual(tiedHero.subtitleKey, "rabbit_tied_first")

        // Tiebreak decided winner: record_decided_winner
        let decided = RecordOverviewSummaryModel.build(
            record: makeMulti(
                players: [
                    ["playerId": 0, "name": "甲", "finalScore": 20],
                    ["playerId": 1, "name": "乙", "finalScore": 20]
                ],
                winnerIds: [1]
            ),
            forShare: true
        )
        guard case .multiHero(let decidedHero) = decided.style else { return XCTFail("Expected multiHero") }
        XCTAssertEqual(decidedHero.title, "乙")
        XCTAssertEqual(decidedHero.scoreText, "20")
        XCTAssertEqual(decidedHero.subtitleKey, "record_decided_winner")

        // Unfinished / ended early: no winner score
        let early = RecordOverviewSummaryModel.build(
            record: makeMulti(
                players: [
                    ["playerId": 0, "name": "甲", "finalScore": 20],
                    ["playerId": 1, "name": "乙", "finalScore": 10]
                ],
                endedEarly: true
            ),
            forShare: true
        )
        guard case .multiHero(let earlyHero) = early.style else { return XCTFail("Expected multiHero") }
        XCTAssertNil(earlyHero.scoreText)
        XCTAssertEqual(earlyHero.subtitleKey, "match_end_early_label")
    }

    func testMahjongOverviewHandlesMissingRosterAllDrawTiedLeadersAndHandsFallback() throws {
        let start = Date(timeIntervalSince1970: 1_788_321_600)
        let handsData = try JSONEncoder().encode([
            MahjongRecapHand(hand: 1, net: [2, -2, 0, 0], scores: [2, -2, 0, 0], lines: []),
            MahjongRecapHand(hand: 2, net: [0, 2, -2, 0], scores: [2, 0, -2, 0], lines: [])
        ])
        let handsJSON = String(decoding: handsData, as: UTF8.self)

        // Missing roster must stay empty instead of falling back to head-to-head primaryScore
        let missing = ScoreboardRecord(
            id: "b3-mj-missing",
            gameType: .mahjong,
            startTime: start,
            endTime: start.addingTimeInterval(300),
            duration: 300,
            team1Name: "东",
            team2Name: "南",
            team1FinalScore: 10,
            team2FinalScore: -10,
            totalScoreChanges: 2,
            extraData: ["mahjongHands": AnyCodable(handsJSON)],
            status: .finished
        )
        let missingModel = RecordOverviewSummaryModel.build(record: missing, forShare: true)
        XCTAssertEqual(missingModel.style, .empty)
        XCTAssertNotNil(missingModel.mahjongHandsText)

        // All-draw: no highlighted seats + game_over_draw
        let allDraw = ScoreboardRecord(
            id: "b3-mj-draw",
            gameType: .mahjong,
            startTime: start,
            endTime: start.addingTimeInterval(300),
            duration: 300,
            team1Name: "东",
            team2Name: "南",
            team1FinalScore: 0,
            team2FinalScore: 0,
            totalScoreChanges: 2,
            extraData: [
                "players": AnyCodable([
                    ["playerId": 0, "name": "东", "finalScore": 0] as [String: Any],
                    ["playerId": 1, "name": "南", "finalScore": 0] as [String: Any],
                    ["playerId": 2, "name": "西", "finalScore": 0] as [String: Any],
                    ["playerId": 3, "name": "北", "finalScore": 0] as [String: Any]
                ])
            ],
            status: .finished
        )
        let drawModel = RecordOverviewSummaryModel.build(record: allDraw, forShare: false)
        guard case .grid(let drawItems, _, _, let drawKey) = drawModel.style else { return XCTFail("Expected grid") }
        XCTAssertTrue(drawItems.allSatisfy { !$0.isHighlighted })
        XCTAssertEqual(drawKey, "game_over_draw")

        // Two-way tie for first (not all tied): both highlighted + record_tied_first
        let twoTied = ScoreboardRecord(
            id: "b3-mj-tied",
            gameType: .mahjong,
            startTime: start,
            endTime: start.addingTimeInterval(300),
            duration: 300,
            team1Name: "东",
            team2Name: "南",
            team1FinalScore: 12,
            team2FinalScore: 12,
            totalScoreChanges: 2,
            extraData: [
                "players": AnyCodable([
                    ["playerId": 0, "name": "东", "finalScore": 12] as [String: Any],
                    ["playerId": 1, "name": "南", "finalScore": 12] as [String: Any],
                    ["playerId": 2, "name": "西", "finalScore": -10] as [String: Any],
                    ["playerId": 3, "name": "北", "finalScore": -14] as [String: Any]
                ])
            ],
            status: .finished
        )
        let tiedModel = RecordOverviewSummaryModel.build(record: twoTied, forShare: true)
        guard case .grid(let tiedItems, _, _, let tiedKey) = tiedModel.style else { return XCTFail("Expected grid") }
        XCTAssertEqual(tiedItems.map(\.isHighlighted), [true, true, false, false])
        XCTAssertEqual(tiedKey, "record_tied_first")
    }
}
