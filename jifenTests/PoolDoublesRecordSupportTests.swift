import RecordCore
import PersistenceCore
import ScoreCore
import XCTest
@testable import jifen

@MainActor
final class PoolDoublesRecordSupportTests: XCTestCase {
    func testPlayerActionUsesTheScoreboardLanguageForSpacing() {
        XCTAssertEqual(pairPlayerAction("Alice", "scored", localization: "en"), "Alice scored")
        XCTAssertEqual(pairPlayerAction("李", "shoots", localization: "en-US"), "李 shoots")
        XCTAssertEqual(pairPlayerAction("Jean Paul", "Empochée", localization: "fr-CA"), "Jean Paul Empochée")
        XCTAssertEqual(pairPlayerAction("甲", "进球", localization: "zh-Hans"), "甲进球")
        XCTAssertEqual(pairPlayerAction("Bob", "接桿", localization: "zh-Hant"), "Bob接桿")
        XCTAssertEqual(pairPlayerAction("田中", "続行", localization: "ja"), "田中続行")
        XCTAssertEqual(pairPlayerAction("김", "계속", localization: "ko"), "김 계속")
    }

    func testPlayerActionAvoidsExtraSpacesForMissingNamesAndPaddedFragments() {
        XCTAssertEqual(pairPlayerAction("", " missed", localization: "en"), "missed")
        XCTAssertEqual(pairPlayerAction("Alice", " continues", localization: "en"), "Alice continues")
        XCTAssertEqual(pairPlayerAction("Bob ", "breaks", localization: "en"), "Bob breaks")
        XCTAssertEqual(pairPlayerAction("Alice", "", localization: "en"), "Alice")
    }

    func testTrackedFoulMovesBallAndDropsIncompatibleReasons() {
        var draft = PairFoulDraft(reasons: ["noContact", "noRail", "push"])
        draft.pick(3, offTable: false)
        XCTAssertEqual(draft.reasons, ["push"])
        draft.pick(3, offTable: true)
        XCTAssertTrue(draft.balls.isEmpty)
        XCTAssertEqual(draft.detail.off, [3])
        XCTAssertFalse(draft.canSelectDry)
        draft.pick(3, offTable: true)
        XCTAssertFalse(draft.canSelectDry)
        draft.reasons = ["noRail"]
        XCTAssertTrue(draft.canSelectDry)
    }

    func testFoulReasonCancelAndConfirmDoNotCommitStroke() {
        var match = PoolDoubles.start(rules: rules(), first: 0)
        var draft = PairFoulDraft(reasons: ["wrongFirst"])
        let pending = PoolDoubles.toggleFoulReason(draft.reasons, id: "noContact")
        XCTAssertEqual(draft.reasons, ["wrongFirst"])
        XCTAssertEqual(pending, ["noContact"])
        draft.reasons = pending
        XCTAssertTrue(match.shots.isEmpty)
        PoolDoubles.play(&match, kind: .foul, detail: draft.detail)
        XCTAssertEqual(match.shots.count, 1)
        XCTAssertEqual(match.shots.first?.detail?.reasons, ["noContact"])
        XCTAssertEqual(Set(PoolDoubles.foulReasons).count, 14)
    }

    func testFoulBreakStayClearsOnScratchAndLossUsesChosenBreaker() {
        var draft = PairFoulDraft(black: .pocketed, decision: .stay)
        draft.white = .pocketed
        draft.revise()
        XCTAssertNil(draft.decision)
        var match = PoolDoubles.start(rules: rules(), first: 0)
        PoolDoubles.play(&match, kind: .foul, detail: draft.detail)
        let seat = 2 * PoolDoubles.nextBreakSide(match, won: 1 - match.side) + 1
        PoolDoubles.play(&match, kind: .loss, choice: seat, detail: PairFoulDraft(black: .offTable).detail)
        XCTAssertEqual(match.breaker, seat)
        XCTAssertEqual(match.shots.count, 2)
    }

    func testStalePairSnapshotUsesCompleteShotLogAndRejectsMissingData() throws {
        var match = PoolDoubles.start(rules: rules(), first: 1)
        let stale = PairDoublesResumeState(rules: match.rules, first: 1, flipped: false, match: match)
        PoolDoubles.play(&match, kind: .miss, time: 1234)
        let record = PairDoublesRecordSupport.makeRecord(match: match, flipped: true, recordID: UUID().uuidString,
            startedAt: Date(), endedAt: nil, note: nil)
        var saved = ManualScoreboardResumeState(record: record, scoreCoreGameType: .eightBall)
        saved.stateSnapshot = try JSONEncoder().encode(stale)
        let decoded = try JSONDecoder().decode(ManualScoreboardResumeState.self, from: JSONEncoder().encode(saved))
        guard case let .doubles(_, restored, flipped) = ManualGameRestore.resolve(decoded) else { return XCTFail("missing stroke") }
        XCTAssertEqual(restored, match)
        XCTAssertTrue(flipped)
        saved.extraData = nil
        guard case .failed = ManualGameRestore.resolve(saved) else { return XCTFail("stale draft accepted") }
        saved.stateSnapshot = record.stateSnapshot
        guard case .doubles = ManualGameRestore.resolve(saved) else { return XCTFail("retry failed") }
    }

    func testTrioMissingMatchRejectsAndValidRetryRestores() throws {
        let names = ["A", "B", "C"]
        let id = UUID().uuidString
        let record = PairDoublesRecordSupport.makeRecord(match: PoolDoubles.start(rules: PairRules(names: names + ["D"]), first: 0),
            flipped: false, recordID: id, startedAt: Date(), endedAt: nil, note: nil)
        var saved = ManualScoreboardResumeState(record: record, scoreCoreGameType: .eightBall)
        saved.extraData = nil
        var snapshot = ThreePoolResumeState(mode: "rotation", names: names)
        saved.stateSnapshot = try JSONEncoder().encode(snapshot)
        guard case .failed = ManualGameRestore.resolve(saved) else { return XCTFail("missing rotation") }
        snapshot.rotation = RotationMatch(id: id, start: 1, names: names)
        saved.stateSnapshot = try JSONEncoder().encode(snapshot)
        guard case .trio = ManualGameRestore.resolve(saved) else { return XCTFail("retry failed") }
        saved.team1FinalScore = 2
        guard case .failed = ManualGameRestore.resolve(saved) else { return XCTFail("inconsistent score") }
    }

    func testEarlierFinishCleanupCannotRemoveReopenedManualDraft() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID()
        let repo = ResumeSessionRepository(rootURL: root)
        for game in [ScoreCore.GameType.douniu, .eightBall] {
            func save(_ value: String) throws {
                try ResumeSessionRepository.saveManualPayload(sessionId: id, gameType: game,
                    startedAtEpochMilliseconds: 1, participants: [], scoreSummary: value,
                    payload: Data(value.utf8), rootURL: root)
            }
            try save("first")
            let token = try XCTUnwrap(ResumeSessionRepository.cleanupToken(sessionId: id, rootURL: root))
            try save("undo")
            let removed = try await repo.remove(sessionId: id, ifUnchanged: token)
            XCTAssertFalse(removed)
            XCTAssertEqual(try ResumeSessionRepository.loadManualPayload(sessionId: id, rootURL: root), Data("undo".utf8))
        }
    }

    func testTerminalUndoReopensBothManualGamesWithoutStaleCleanup() async throws {
        XCTAssertEqual(AppTestRuntime.mode, .hostedUnitTests)
        guard AppTestRuntime.mode == .hostedUnitTests else { return }
        let manager = ScoreboardRecordManager.shared
        let repo = ResumeSessionRepository()
        let pairID = UUID()
        var rule = rules()
        rule.target = 1
        rule.bonus = 0
        var pair = PoolDoubles.start(rules: rule, first: 0)
        let start = Date()
        func pairRecord(_ ended: Date?) -> ScoreboardRecord {
            PairDoublesRecordSupport.makeRecord(match: pair, flipped: false, recordID: pairID.uuidString,
                startedAt: start, endedAt: ended, note: nil)
        }
        PoolDoubles.play(&pair, kind: .miss, time: 1)
        let earlier = pair
        try ScoreboardLifecyclePersistence.save(pairRecord(nil), finished: false)
        PoolDoubles.play(&pair, kind: .win, time: 2)
        XCTAssertTrue(pair.done)
        let end = Date()
        try ScoreboardLifecyclePersistence.save(pairRecord(end), finished: true)
        XCTAssertEqual(PairDoublesRecordSupport.reopenFinished(recordID: pairID.uuidString, startedAt: start, endedAt: end), earlier)
        XCTAssertNil(manager.loadRecord(id: pairID.uuidString))

        let wheelID = UUID()
        let now = Int64(start.timeIntervalSince1970 * 1000)
        let opening = DouniuRules.createState(config: DouniuConfig(target: 2), names: ["A", "B"], now: now, id: wheelID.uuidString)
        let point = try XCTUnwrap(DouniuRules.score(state: opening, actorId: 1, valueIndex: 0, now: now + 1))
        let live = DouniuSession.makeRecord(state: point, showMatchTime: true)
        try ScoreboardLifecyclePersistence.save(live, finished: false)
        let terminal = try XCTUnwrap(DouniuRules.score(state: point, actorId: 1, valueIndex: 0, now: now + 2))
        XCTAssertTrue(terminal.finished)
        let finished = DouniuSession.makeRecord(state: terminal, showMatchTime: true)
        try ScoreboardLifecyclePersistence.save(finished, finished: true)
        let undone = try XCTUnwrap(DouniuRules.undo(state: terminal))
        try ScoreboardLifecyclePersistence.reopen(DouniuSession.makeRecord(state: undone, showMatchTime: true), replacing: finished)
        XCTAssertNil(manager.loadRecord(id: wheelID.uuidString))
        try await Task.sleep(for: .milliseconds(200))
        if case let .doubles(_, restored, _) = ManualGameRestore.load(.eightBall, id: pairID.uuidString) {
            XCTAssertEqual(restored, earlier)
        } else { XCTFail("lost reopened pair") }
        if case let .douniu(_, restored) = ManualGameRestore.load(.douniu, id: wheelID.uuidString) {
            XCTAssertEqual(restored.events, point.events)
        } else { XCTFail("lost reopened duel") }
        try await repo.remove(sessionId: pairID)
        try await repo.remove(sessionId: wheelID)
    }

    func testRotationCorruptSnapshotRecoversFromIndependentLog() throws {
        let id = UUID().uuidString
        let names = ["A", "B", "C"]
        let rotation = RotationMatch(id: id, start: 1, names: names).win(seat: 0, now: 100)
        let record = ScoreboardRecord(id: id, gameType: .eightBall, startTime: Date(), endTime: nil,
            team1Name: "A", team2Name: "B", team1FinalScore: 1, team2FinalScore: 0, actions: [],
            totalScoreChanges: 1, extraData: [
                "billiardsRotation": try XCTUnwrap(ThreePoolRulesCodec.anyCodable(rotation.rules)),
                "threePoolActions": try XCTUnwrap(ThreePoolRulesCodec.anyCodable(rotation.actions())),
                "players": AnyCodable(names.map { ["name": $0] }),
                "rotationAwaitingNextRack": AnyCodable(true)
            ], stateSnapshot: Data([0]), status: .draft)
        let saved = ManualScoreboardResumeState(record: record, scoreCoreGameType: .eightBall)
        let decoded = try JSONDecoder().decode(ManualScoreboardResumeState.self, from: JSONEncoder().encode(saved))
        guard case let .trio(_, restored) = ManualGameRestore.resolve(decoded) else { return XCTFail("recovery failed") }
        XCTAssertEqual(restored.rotation?.racks, rotation.racks)
    }

    func testShotActionRowReservesFullButtonWidthsAndGaps() {
        XCTAssertEqual(BilliardsShotActionRow.idealWidth(weights: [1, 2, 1], spacing: 10), 500)
        XCTAssertEqual(BilliardsShotActionRow.idealWidth(weights: [1, 2], spacing: 6), 366)
    }

    func testRandomDrawPreservesNeutralNamesAndCustomEntries() {
        var draft = SportsSetupDraft()
        draft.setBilliardsMode("doubles")
        draft.pairRandomTeams = true
        draft.team2Player1Name = " Alex "
        let names = draft.resolvedPairNames
        XCTAssertEqual(Set(names).count, 4)
        XCTAssertEqual(names[2], "Alex")
        let result = draft.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: true)
        XCTAssertEqual(result.poolDoublesRules?.names, names)
    }

    func testPairSetupKeepsIndividualNamesAcrossModeChanges() {
        var draft = SportsSetupDraft()
        draft.setBilliardsMode("three")
        draft.team1Name = "甲"
        draft.team2Name = "乙"
        draft.team3Name = "丙"
        draft.setBilliardsMode("doubles")
        draft.team1Player1Name = "Alex"
        draft.team1Player2Name = "Ben"
        draft.team2Player1Name = "Chris"
        draft.team2Player2Name = "Derek"
        draft.setBilliardsMode("three")
        XCTAssertEqual(draft.resolvedThreePoolNames, ["甲", "乙", "丙"])
        draft.setBilliardsMode("doubles")
        XCTAssertEqual(draft.resolvedPairNames, ["Alex", "Ben", "Chris", "Derek"])
    }

    func testSinglesHandicapSelectionAndSingleRackRoundTrip() {
        var draft = SportsSetupDraft()
        draft.selectedMaxSets = 5
        XCTAssertEqual(draft.handicapChoice, .none)
        draft.selectHandicap(.racks)
        draft.eightBallHandicapRacks = 2
        draft.selectHandicap(.both)
        XCTAssertEqual(draft.eightBallBallHandicapBeneficiary, "team2")
        draft.eightBallBallHandicapBeneficiary = "team1"
        draft.selectedMaxSets = 1
        draft.selectHandicap(.both)
        XCTAssertEqual(draft.handicapChoice, .balls)
        let one = draft.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: false)
        XCTAssertEqual(one.eightBallHandicapRacks, 0)
        XCTAssertNotNil(one.eightBallBallHandicap)
        draft.selectedMaxSets = 5
        XCTAssertEqual(draft.handicapChoice, .both)
        XCTAssertEqual(draft.eightBallHandicapRacks, 2)
        XCTAssertEqual(draft.eightBallHandicapMode, "team2")
        XCTAssertEqual(draft.eightBallBallHandicapBeneficiary, "team1")
        draft.selectHandicap(.balls)
        XCTAssertEqual(draft.handicapChoice, .balls)
        draft.selectHandicap(.none)
        XCTAssertEqual(draft.handicapChoice, .none)
        draft.selectHandicap(.racks)
        draft.selectedMaxSets = 1
        XCTAssertEqual(draft.handicapChoice, .none)
    }

    func testPairSetupCapsHandicapBelowTargetAndClearsForSingleRack() {
        var draft = SportsSetupDraft()
        draft.setBilliardsMode("doubles")
        draft.eightBallHandicapMode = "team2"
        draft.eightBallHandicapRacks = 5
        draft.selectedMaxSets = 3
        let race = draft.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: true)
        XCTAssertEqual(race.poolDoublesRules?.bonus, 2)
        XCTAssertEqual(race.poolDoublesRules?.receiving, 1)
        draft.selectedMaxSets = 1
        let single = draft.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: true)
        XCTAssertEqual(single.poolDoublesRules?.bonus, 0)
        XCTAssertEqual(single.poolDoublesRules?.receiving, -1)
    }

    private func rules() -> PairRules {
        PairDoublesRulesCodec.makeRules(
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
    }

    private func recordedMatch() -> PairMatch {
        var match = PoolDoubles.start(rules: rules(), first: 1)
        PoolDoubles.play(&match, kind: .miss, time: 1_000)
        PoolDoubles.play(&match, kind: .win, time: 2_000)
        PoolDoubles.play(&match, kind: .miss, time: 3_000)
        PoolDoubles.play(&match, kind: .win, time: 4_000)
        return match
    }

    func testMakeRecordRestoreAndReplaySetupKeepRulesShotsAndFlipped() throws {
        let match = recordedMatch()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let record = PairDoublesRecordSupport.makeRecord(
            match: match,
            flipped: true,
            recordID: "pair-test",
            startedAt: start,
            endedAt: start.addingTimeInterval(120),
            note: "note"
        )
        XCTAssertEqual(record.gameType, .eightBall)
        XCTAssertEqual(record.status, .finished)
        XCTAssertEqual(record.note, "note")
        XCTAssertEqual(record.extraData?["billiardsMode"]?.value as? String, "doubles")
        XCTAssertEqual(record.extraData?["playerCount"]?.value as? Int, 4)
        XCTAssertEqual(record.syncMetadata, nil)

        let restored = try XCTUnwrap(PairDoublesRecordSupport.restoreMatch(record: record))
        XCTAssertEqual(restored.flipped, true)
        XCTAssertEqual(restored.match.rules, match.rules)
        XCTAssertEqual(restored.match.score, match.score)
        XCTAssertEqual(restored.match.shots.count, match.shots.count)

        let setup = ScoreboardRecordConfiguration.setup(from: record)
        XCTAssertEqual(setup.billiardsMode, "doubles")
        XCTAssertEqual(setup.poolDoubles, match.rules)
        XCTAssertEqual(setup.maxSets, 3)
        XCTAssertEqual(setup.team1Player1Name, "甲")
        XCTAssertEqual(setup.team2Player2Name, "丁")
        XCTAssertEqual(setup.eightBallHandicapRacks, 1)
        XCTAssertEqual(setup.eightBallHandicapBeneficiary, "team1")
    }

    func testResumeSnapshotDecodeAndRoutingPreserveLegacyRoutes() throws {
        let match = recordedMatch()
        let snapshot = try XCTUnwrap(PairDoublesRulesCodec.encode(
            PairDoublesResumeState(rules: match.rules, first: match.first, flipped: true, match: match)
        ))
        let restored = try XCTUnwrap(PairDoublesRecordSupport.restoreFromResume(extraData: nil, stateSnapshot: snapshot))
        XCTAssertTrue(restored.flipped)
        XCTAssertEqual(restored.match.shots.count, match.shots.count)
        XCTAssertEqual(restored.match.score, match.score)

        let pairSetup = SportsSetupResult(team1Name: "甲 / 乙", team2Name: "丙 / 丁", billiardsMode: "doubles")
        XCTAssertTrue(PairDoublesRouting.isPair(setupResult: pairSetup, resumeSessionId: nil))
        let raceSetup = SportsSetupResult(team1Name: "甲", team2Name: "乙", billiardsMode: "race")
        XCTAssertFalse(PairDoublesRouting.isPair(setupResult: raceSetup, resumeSessionId: nil))
        XCTAssertFalse(PairDoublesRouting.isPair(setupResult: nil, resumeSessionId: nil))

        let legacy = ScoreboardRecord(
            id: "three-legacy",
            gameType: .eightBall,
            startTime: Date(),
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: 1,
            team2FinalScore: 0,
            totalScoreChanges: 1,
            extraData: ["billiardsMode": AnyCodable("rotation"), "playerCount": AnyCodable(3)]
        )
        XCTAssertNil(PairDoublesRecordSupport.restoreMatch(record: legacy))
        XCTAssertEqual(ThreePoolRecordDecoder.mode(extraData: legacy.extraData), .rotation)
        let pairRecord = PairDoublesRecordSupport.makeRecord(
            match: match,
            flipped: false,
            recordID: "pair-route",
            startedAt: Date(),
            endedAt: nil,
            note: nil
        )
        XCTAssertNil(ThreePoolRecordDecoder.mode(extraData: pairRecord.extraData))
        XCTAssertEqual(RecordOverviewContentView(record: pairRecord, forShare: true).overviewTitle,
                       pairRecord.gameType.displayName + " · " + NSLocalizedString("pair_title", comment: ""))
        XCTAssertEqual(RecordOverviewContentView(record: legacy, forShare: true).overviewTitle, legacy.competitionDisplayName)
    }

    func testSyncSnapshotProjectsPairFieldsAndResult() throws {
        let match = recordedMatch()
        let live = PairDoublesRecordSupport.syncSnapshot(
            match: match,
            flipped: true,
            startMs: 1_000,
            endMs: nil,
            finished: false,
            themeID: "classic",
            fontID: "system",
            scoreMultiplier: 1,
            nameMultiplier: 1,
            secondaryMultiplier: 1,
            revision: 2
        )
        XCTAssertEqual(live.externalState?.layoutKind, .poolDoubles)
        XCTAssertEqual(live.externalState?.sportState?["pairNames"], .strings(["甲", "乙", "丙", "丁"]))
        XCTAssertEqual(live.externalState?.sportState?["pairFlipped"], .boolean(true))
        XCTAssertEqual(live.externalState?.sportState?["pairStart"], .integer(1_000))
        XCTAssertEqual(live.externalState?.sportState?["pairEnd"], .integer(-1))

        let projection = try XCTUnwrap(PoolDoublesDisplayProjection.read(from: XCTUnwrap(live.externalState)))
        XCTAssertEqual(projection.names, ["甲", "乙", "丙", "丁"])
        XCTAssertEqual(projection.scores, match.score)
        XCTAssertTrue(projection.flipped)
        XCTAssertEqual(projection.target, 3)

        let done = PairDoublesRecordSupport.syncSnapshot(
            match: match,
            flipped: false,
            startMs: 1_000,
            endMs: 5_000,
            finished: true,
            themeID: "classic",
            fontID: "system",
            scoreMultiplier: 1,
            nameMultiplier: 1,
            secondaryMultiplier: 1,
            revision: 4
        )
        XCTAssertEqual(done.externalState?.sportState?["pairEnd"], .integer(5_000))
        XCTAssertNotNil(done.externalState?.result)
    }

    func testRackSummariesCarryCumulativeTeamScoresIncludingHandicap() {
        let match = recordedMatch()
        let record = PairDoublesRecordSupport.makeRecord(
            match: match,
            flipped: false,
            recordID: "pair-racks",
            startedAt: Date(),
            endedAt: Date(),
            note: nil
        )
        let model = PoolDoublesRecordModel(record: record)
        XCTAssertNotNil(model)
        XCTAssertEqual(model?.racks.count, 2)
        // 初始让局 1 分 + 每局 1 胜，各局展示累计比分。
        XCTAssertEqual(model?.racks.first?.teamScores.reduce(0, +), 2)
        XCTAssertEqual(model?.racks.last?.teamScores, match.score)
        XCTAssertEqual(match.score.reduce(0, +), 3)
    }

    func testThreePoolLocalizedFormatHandlesAndroidPositionalStringSpecifier() {
        let tied = threePoolLocalizedFormat("rotation_leaders", "%1$s 并列第一", arguments: ["选手 A、玩家三"])
        XCTAssertTrue(tied.contains("选手 A、玩家三"), "应正确替换 %1$s 而非输出乱码: \(tied)")
        XCTAssertFalse(tied.contains("%1$s"))

        let winner = threePoolLocalizedFormat("rotation_wins", "%1$s 获胜", arguments: ["选手 A"])
        XCTAssertTrue(winner.contains("选手 A"), "应正确替换 %1$s 而非输出乱码: \(winner)")
        XCTAssertFalse(winner.contains("%1$s"))
    }

    func testThreePoolRecordShotLabelPreservesBatchOrderAndSuitFoulDeduct() {
        let batchShot = ThreeAction(
            timestamp: 1_000, actionType: "SCORE_CHANGE", team: "TEAM1",
            scoreChange: 3, rotationBreaker: "TEAM1", roundNumber: 1,
            team1Score: 3, team2Score: 0, team3Score: 0,
            threeBalls: [11, 2, 7], threeShot: .pot
        )
        let batchLabel = ThreePoolRecordShotLabel.label(shot: batchShot, atBlack: false)
        XCTAssertTrue(batchLabel.hasPrefix("11→2→7\n"), "同杆多选应保留非升序点选顺序: \(batchLabel)")

        let zeroFoul = ThreeAction(
            timestamp: 2_000, actionType: "SCORE_CHANGE", team: "TEAM1",
            scoreChange: 0, rotationBreaker: "TEAM1", roundNumber: 1,
            team1Score: 0, team2Score: 0, team3Score: 0,
            threeShot: .foul, threeFreeSuit: 1
        )
        let zeroLabel = ThreePoolRecordShotLabel.label(shot: zeroFoul, atBlack: false)
        XCTAssertFalse(zeroLabel.contains("-0"), "犯规扣 0 分不应显示 -0: \(zeroLabel)")

        let twoFoul = ThreeAction(
            timestamp: 3_000, actionType: "SCORE_CHANGE", team: "TEAM2",
            scoreChange: -2, rotationBreaker: "TEAM1", roundNumber: 1,
            team1Score: 0, team2Score: -2, team3Score: 0,
            threeShot: .foul, threeFreeSuit: 0
        )
        let twoLabel = ThreePoolRecordShotLabel.label(shot: twoFoul, atBlack: false)
        XCTAssertTrue(twoLabel.contains("-2"), "犯规扣 2 分应显示 -2: \(twoLabel)")
    }

    /// 目标型 2V2：提前结束不判胜者并标记 endedEarly；自然完赛仍按达靶方写入胜者。
    func testMakeRecordEarlyFinishSuppressesWinnerWhileNaturalFinishKeepsWinner() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let live = recordedMatch()
        XCTAssertFalse(live.done)

        let early = PairDoublesRecordSupport.makeRecord(
            match: live,
            flipped: false,
            recordID: "pair-early",
            startedAt: start,
            endedAt: start.addingTimeInterval(30),
            note: nil
        )
        XCTAssertEqual(early.status, .finished)
        XCTAssertEqual(early.extraData?["endedEarly"]?.value as? Bool, true)
        XCTAssertNil(early.winner)
        XCTAssertNil(early.winnerIdentity)
        XCTAssertNil(early.resolvedWinnerIdentity)

        var natural = live
        natural.score = [3, 1]
        natural.done = true
        let finished = PairDoublesRecordSupport.makeRecord(
            match: natural,
            flipped: false,
            recordID: "pair-natural",
            startedAt: start,
            endedAt: start.addingTimeInterval(60),
            note: nil
        )
        XCTAssertEqual(finished.status, .finished)
        XCTAssertEqual(finished.extraData?["endedEarly"]?.value as? Bool, false)
        XCTAssertEqual(finished.winnerIdentity, .team(.team0))
        XCTAssertEqual(finished.winner, "team_0")
        XCTAssertEqual(finished.resolvedWinnerIdentity, .team(.team0))
    }

    func testSimpleModeRemainingBallsPersistRestoreAndRecordLabels() throws {
        var r = rules()
        r.trackBalls = false
        var match = PoolDoubles.start(rules: r, first: 0)
        PoolDoubles.play(&match, kind: .pot, time: 100)
        PoolDoubles.play(&match, kind: .solid, time: 110)
        PoolDoubles.setRemaining(&match, side: 0, count: 2, time: 120)
        XCTAssertEqual(match.remaining, [2, 7])
        XCTAssertFalse(PairDoublesRecordSupport.emptyDraftCleanupNeeded(match: match))

        let record = PairDoublesRecordSupport.makeRecord(
            match: match,
            flipped: false,
            recordID: "pair-remaining-test",
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            endedAt: nil,
            note: nil
        )
        let restored = try XCTUnwrap(PairDoublesRecordSupport.restoreMatch(record: record))
        XCTAssertEqual(restored.match, match)
        XCTAssertEqual(restored.match.remaining, [2, 7])

        let remainingShot = try XCTUnwrap(match.shots.last)
        XCTAssertEqual(remainingShot.kind, .remaining)
        let label = PoolDoublesRecordText.label(shot: remainingShot, rules: r)
        XCTAssertTrue(label.contains("2"), "Unexpected remaining label: \(label)")
    }

    func testLegacyWeightedDraftResumesWithRackWinsAndSeparateRewards() throws {
        var oldRules = rules()
        oldRules.target = 5
        oldRules.receiving = -1
        oldRules.bonus = 0
        oldRules.breakRunMultiplier = 3
        var match = PoolDoubles.start(rules: oldRules, first: 0)
        PoolDoubles.play(&match, kind: .pot, time: 100)
        PoolDoubles.play(&match, kind: .solid, time: 110)
        PoolDoubles.play(&match, kind: .win, choice: 2, time: 120)
        match.score = [3, 0]
        let record = PairDoublesRecordSupport.makeRecord(match: match, flipped: false, recordID: UUID().uuidString,
            startedAt: Date(), endedAt: nil, note: nil)
        let saved = ManualScoreboardResumeState(record: record, scoreCoreGameType: .eightBall)
        guard case let .doubles(_, restored, _) = ManualGameRestore.resolve(saved) else { return XCTFail("legacy draft") }
        XCTAssertEqual(restored.score, [1, 0])
        XCTAssertEqual(PoolDoubles.Settlement(rules: restored.rules, shots: restored.shots).points, [3, 0])
        XCTAssertFalse(PairDoublesRecordSupport.matchesSavedScore([4, 0], match: restored))
        var archived = record
        archived.status = .finished
        archived.endTime = Date()
        XCTAssertEqual(PairDoublesRecordSupport.restoreMatch(record: archived)?.match.score, [3, 0])
    }

    func testZeroRewardsSetupAndRecordRestore() throws {
        for doubles in [true, false] {
            var draft = SportsSetupDraft()
            draft.initialize(gameType: .eightBall, initialSetup: nil, initialMaxSets: 3, initialPointsPerSet: nil, initialTieBreakPoints: nil)
            draft.setBilliardsMode(doubles ? "doubles" : "race")
            draft.raceTrackBalls = true
            draft.pairClearanceBonusEnabled = true
            draft.pairNormalWinPoints = 0
            draft.pairBreakRunMultiplier = 0
            draft.pairTableRunMultiplier = 0
            let built = draft.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: doubles)
            let rules = try XCTUnwrap(built.poolDoubles)
            var restored = SportsSetupDraft()
            restored.applyRules(gameType: .eightBall, setup: built)
            XCTAssertTrue(restored.pairClearanceBonusEnabled)
            XCTAssertFalse(PoolDoubles.showsRewardPoints(rules))
            XCTAssertEqual([restored.pairNormalWinPoints, restored.pairBreakRunMultiplier, restored.pairTableRunMultiplier], [0, 0, 0])
            var match = PoolDoubles.start(rules: rules, first: 0)
            PoolDoubles.play(&match, kind: .pot, time: 100)
            PoolDoubles.play(&match, kind: .solid, time: 110)
            PoolDoubles.play(&match, kind: .win, choice: 2, time: 120)
            let record = PairDoublesRecordSupport.makeRecord(match: match, flipped: false, recordID: "pair-zero",
                startedAt: Date(), endedAt: nil, note: nil)
            let resumed = try XCTUnwrap(PairDoublesRecordSupport.restoreMatch(record: record)?.match)
            XCTAssertEqual(resumed.score, [1, 0])
            XCTAssertEqual(resumed.rules, rules)
            XCTAssertFalse(PoolDoubles.showsRewardPoints(resumed.rules))
            let name = PairDoublesDerive.clearanceName(.breakRun)
            XCTAssertEqual(PairDoublesDerive.clearanceWinHint(match: resumed, clearance: .breakRun),
                           pairTextFormat("pair_clearance_win_hint", "Rack win · %1$@", name))
            XCTAssertEqual(PairDoublesDerive.shotLabel(match: resumed, shot: try XCTUnwrap(resumed.shots.last)),
                           pairTextFormat("pair_clearance_shot_label", "8-ball · %1$@", name))
            XCTAssertEqual(PoolDoubles.Settlement(rules: resumed.rules, shots: resumed.shots).points, [0, 0])
        }
    }

    func testDefaultRewardsResetAndPreserveSavedValues() throws {
        // 1. Fresh draft / initialize without saved setup: 普胜 1, 炸清 3, 接清 2, 默认关闭
        var fresh = SportsSetupDraft()
        XCTAssertFalse(fresh.pairClearanceBonusEnabled)
        XCTAssertEqual([fresh.pairNormalWinPoints, fresh.pairBreakRunMultiplier, fresh.pairTableRunMultiplier], [1, 3, 2])
        fresh.initialize(gameType: .eightBall, initialSetup: nil, initialMaxSets: 5, initialPointsPerSet: nil, initialTieBreakPoints: nil)
        XCTAssertFalse(fresh.pairClearanceBonusEnabled)
        XCTAssertEqual([fresh.pairNormalWinPoints, fresh.pairBreakRunMultiplier, fresh.pairTableRunMultiplier], [1, 3, 2])

        // 2. Dirty draft reset via applyRules(setup: nil) and score-only race setup without poolDoubles
        fresh.pairClearanceBonusEnabled = true
        fresh.pairNormalWinPoints = 0
        fresh.pairBreakRunMultiplier = 4.5
        fresh.pairTableRunMultiplier = 2.5
        fresh.applyRules(gameType: .eightBall, setup: nil)
        XCTAssertFalse(fresh.pairClearanceBonusEnabled)
        XCTAssertEqual([fresh.pairNormalWinPoints, fresh.pairBreakRunMultiplier, fresh.pairTableRunMultiplier], [1, 3, 2])

        fresh.pairClearanceBonusEnabled = true
        fresh.pairBreakRunMultiplier = 5
        let plainRace = SportsSetupResult(team1Name: "A", team2Name: "B", billiardsMode: "race")
        fresh.applyRules(gameType: .eightBall, setup: plainRace)
        XCTAssertFalse(fresh.pairClearanceBonusEnabled)
        XCTAssertEqual([fresh.pairNormalWinPoints, fresh.pairBreakRunMultiplier, fresh.pairTableRunMultiplier], [1, 3, 2])

        // 3. Unconfigured legacy PairRules (nil reward fields) restores defaults 1/3/2 with bonus off
        for singles in [true, false] {
            var legacySetup = SportsSetupResult(team1Name: "A", team2Name: "B", billiardsMode: singles ? "race" : "doubles")
            legacySetup.poolDoubles = PairRules(names: ["A", "A", "B", "B"], trackBalls: true, target: 5, singles: singles)
            var restored = SportsSetupDraft()
            restored.pairClearanceBonusEnabled = true
            restored.pairBreakRunMultiplier = 9
            restored.applyRules(gameType: .eightBall, setup: legacySetup)
            XCTAssertFalse(restored.pairClearanceBonusEnabled)
            XCTAssertEqual([restored.pairNormalWinPoints, restored.pairBreakRunMultiplier, restored.pairTableRunMultiplier], [1, 3, 2])
        }

        // 4. Preserve previously saved 2 / 1.5 (both disabled and enabled) as well as 0 and decimals
        for enabled in [false, true] {
            var oldSaved = SportsSetupResult(team1Name: "A", team2Name: "B", billiardsMode: "race")
            var oldRules = PoolDoubles.raceShotRules(red: "A", blue: "B", target: 5, breakRunMultiplier: 2, tableRunMultiplier: 1.5)
            oldRules.normalWinPoints = 1
            oldRules.clearanceBonusEnabled = enabled
            oldSaved.poolDoubles = oldRules

            var restored = SportsSetupDraft()
            restored.applyRules(gameType: .eightBall, setup: oldSaved)
            XCTAssertEqual(restored.pairClearanceBonusEnabled, enabled)
            XCTAssertEqual([restored.pairNormalWinPoints, restored.pairBreakRunMultiplier, restored.pairTableRunMultiplier], [1, 2, 1.5])
        }

        var legacyEnabled = SportsSetupResult(team1Name: "A", team2Name: "B", billiardsMode: "doubles")
        legacyEnabled.poolDoubles = PairRules(names: ["A", "B", "C", "D"], trackBalls: true, target: 5, breakRunMultiplier: 2, tableRunMultiplier: 1.5)
        var restoredLegacy = SportsSetupDraft()
        restoredLegacy.applyRules(gameType: .eightBall, setup: legacyEnabled)
        XCTAssertTrue(restoredLegacy.pairClearanceBonusEnabled)
        XCTAssertEqual([restoredLegacy.pairNormalWinPoints, restoredLegacy.pairBreakRunMultiplier, restoredLegacy.pairTableRunMultiplier], [1, 2, 1.5])
    }

    func testCustomRewardsSetupDraftAndRecordModelRacks() throws {
        var draft = SportsSetupDraft()
        draft.initialize(gameType: .eightBall, initialSetup: nil, initialMaxSets: 5, initialPointsPerSet: nil, initialTieBreakPoints: nil)
        draft.setBilliardsMode("doubles")
        draft.pairClearanceBonusEnabled = true
        draft.pairNormalWinPoints = 1.2
        draft.pairBreakRunMultiplier = 2.5
        draft.pairTableRunMultiplier = 1.7

        let built = draft.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: true)
        let builtRules = try XCTUnwrap(built.poolDoubles)
        XCTAssertEqual(builtRules.breakRunMultiplier, 2.5)
        XCTAssertEqual(builtRules.tableRunMultiplier, 1.7)

        var restoredDraft = SportsSetupDraft()
        restoredDraft.applyRules(gameType: .eightBall, setup: built)
        XCTAssertTrue(restoredDraft.pairClearanceBonusEnabled)
        XCTAssertEqual(restoredDraft.pairNormalWinPoints, 1.2)
        XCTAssertEqual(restoredDraft.pairBreakRunMultiplier, 2.5)
        XCTAssertEqual(restoredDraft.pairTableRunMultiplier, 1.7)

        var match = PoolDoubles.start(rules: builtRules, first: 0)
        PoolDoubles.play(&match, kind: .pot, time: 100)
        PoolDoubles.play(&match, kind: .solid, time: 110)
        PoolDoubles.play(&match, kind: .win, choice: 2, time: 120)
        PoolDoubles.play(&match, kind: .miss, time: 200)
        PoolDoubles.play(&match, kind: .stripe, time: 210)
        PoolDoubles.play(&match, kind: .win, choice: -1, time: 220)
        XCTAssertFalse(match.done)
        XCTAssertEqual(match.score, [2, 0])
        XCTAssertEqual(PoolDoubles.Settlement(rules: builtRules, shots: match.shots).points, [4.2, 0])

        let record = PairDoublesRecordSupport.makeRecord(
            match: match,
            flipped: false,
            recordID: "pair-clearance-test",
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            endedAt: Date(timeIntervalSince1970: 1_700_000_100),
            note: nil
        )
        let model = try XCTUnwrap(PoolDoublesRecordModel(record: record))
        XCTAssertEqual(model.racks.count, 2)
        XCTAssertEqual(model.racks[0].clearance, PairClearance.breakRun)
        XCTAssertEqual(model.racks[0].points, 2.5)
        XCTAssertEqual(model.racks[0].teamScores, [1, 0])
        XCTAssertEqual(model.racks[1].clearance, PairClearance.tableRun)
        XCTAssertEqual(model.racks[1].points, 1.7)
        XCTAssertEqual(model.racks[1].teamScores, [2, 0])
    }

    func testSinglesRaceShotSetupRoutingPersistenceAndProjection() throws {
        let suite = "eight-race-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = PreferencesManager(defaults: defaults)
        var draft = SportsSetupDraft()
        draft.initialize(gameType: .eightBall, initialSetup: nil, initialMaxSets: 5, initialPointsPerSet: nil, initialTieBreakPoints: nil, preferences: preferences)
        draft.setBilliardsMode("race")
        draft.team1Name = "Alice"
        draft.team2Name = "Bob"
        XCTAssertTrue(draft.raceTrackBalls)
        XCTAssertTrue(draft.pairTrackBalls)
        XCTAssertEqual(draft.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: false).poolDoubles?.trackBalls, true)
        draft.raceTrackBalls = false
        let plain = draft.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: false)
        XCTAssertNil(plain.poolDoubles)
        XCTAssertFalse(PairDoublesRouting.isPair(setupResult: plain, resumeSessionId: nil))

        draft.raceTrackBalls = true
        draft.pairCallBlack = true
        draft.pairClearanceBonusEnabled = true
        draft.pairBreakRunMultiplier = 2
        draft.pairTableRunMultiplier = 3
        draft.eightBallBallHandicapBeneficiary = "team1"
        draft.eightBallBallHandicapMethod = "front_back"
        draft.eightBallBallHandicapCount = 1
        draft.eightBallBallHandicapPicker = "giver"

        let tracked = draft.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: false)
        XCTAssertTrue(PairDoublesRouting.isPair(setupResult: tracked, resumeSessionId: nil))
        let rules = try XCTUnwrap(tracked.poolDoubles)
        XCTAssertTrue(rules.singles)
        XCTAssertTrue(rules.trackBalls)
        XCTAssertTrue(rules.callBlack)
        XCTAssertEqual(rules.breakRunMultiplier, 2)
        XCTAssertEqual(rules.tableRunMultiplier, 3)
        XCTAssertEqual(rules.ballHandicap?.method, .frontBack)
        XCTAssertEqual(rules.ballHandicap?.picker, .giver)

        var match = PoolDoubles.start(rules: rules, first: 0)
        PoolDoubles.play(&match, kind: .pot, time: 100, balls: [1])
        PoolDoubles.play(&match, kind: .solid, time: 110, balls: [2])
        XCTAssertEqual(PoolDoubles.frontHandicapPending(match), 1)
        PoolDoubles.play(&match, kind: .handicap, time: 120, balls: [3])
        XCTAssertEqual(match.handicapRemoved, [3])

        let record = PairDoublesRecordSupport.makeRecord(
            match: match,
            flipped: false,
            recordID: "race-shot-test",
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            endedAt: nil,
            note: nil
        )
        XCTAssertEqual(record.team1Name, "Alice")
        XCTAssertEqual(record.team2Name, "Bob")
        XCTAssertEqual(record.extraData?["billiardsMode"]?.value as? String, "race")
        XCTAssertEqual(record.extraData?["playerCount"]?.value as? Int, 2)
        let saved = try JSONDecoder().decode(ScoreboardRecord.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(RecordOverviewContentView(record: saved, forShare: true).overviewTitle,
                       NSLocalizedString("race_shot_title", comment: ""))
        XCTAssertTrue(RecordOverviewContentView(record: saved).overviewTitle.contains("Alice"))
        XCTAssertTrue(RecordOverviewContentView(record: saved).overviewTitle.contains("Bob"))

        let restored = try XCTUnwrap(PairDoublesRecordSupport.restoreMatch(record: record))
        XCTAssertEqual(restored.match, match)

        let sync = PairDoublesRecordSupport.syncSnapshot(
            match: match,
            flipped: false,
            startMs: 1_700_000_000_000,
            endMs: nil,
            finished: false,
            themeID: "default",
            fontID: "default",
            scoreMultiplier: nil,
            nameMultiplier: nil,
            secondaryMultiplier: nil,
            revision: 3
        )
        let ext = try XCTUnwrap(sync.externalState)
        let projection = try XCTUnwrap(PoolDoublesDisplayProjection.read(from: ext))
        XCTAssertTrue(projection.singles)
        XCTAssertTrue(projection.potted.contains(3))
    }

    func testPoolRabbitSetupRoutingRecordAndDetailModel() throws {
        var draft = SportsSetupDraft()
        draft.initialize(gameType: .eightBall, initialSetup: nil, initialMaxSets: 5, initialPointsPerSet: nil, initialTieBreakPoints: nil)
        draft.setBilliardsMode("rabbit")
        draft.setRabbitPlayerCount(4)
        draft.setRabbitName("A", at: 0)
        draft.setRabbitName("B", at: 1)
        draft.setRabbitName("C", at: 2)
        draft.setRabbitName("D", at: 3)
        draft.rabbitConfig.winMode = .chase
        draft.rabbitConfig.viewMode = .dark
        draft.rabbitConfig.netZero = true

        let built = draft.makeResult(gameType: .eightBall, usesDoublesPlayerInputs: false)
        XCTAssertTrue(PoolRabbitRouting.isRabbit(setupResult: built, resumeSessionId: nil))
        XCTAssertFalse(PairDoublesRouting.isPair(setupResult: built, resumeSessionId: nil))
        let cfg = try XCTUnwrap(built.rabbitConfig)
        XCTAssertEqual(cfg.playerCount, 4)
        XCTAssertEqual(cfg.winMode, .chase)
        XCTAssertTrue(cfg.netZero)

        var state = PoolRabbit.createMatch(
            id: "rabbit-ios-test",
            now: 1_700_000_000_000,
            names: ["A", "B", "C", "D"],
            config: cfg,
            rng: { 0.0 }
        )
        XCTAssertEqual(state.neutral.count, 3)
        let s0 = state.turn
        let s1 = (s0 + 1) % 4
        let combo = state.left[s0] + [state.left[s1][0]]
        state = try XCTUnwrap(PoolRabbit.pot(state, rawBalls: combo, now: 1_700_000_010_000)).state
        XCTAssertEqual(state.pts[s0], 1)
        XCTAssertEqual(state.pts[s1], -1)

        let record = PoolRabbitRecordSupport.makeRecord(
            state: state,
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            endedAt: nil,
            note: nil
        )
        XCTAssertTrue(PoolRabbitRecordSupport.isRabbit(record: record))
        let restored = try XCTUnwrap(PoolRabbitRecordSupport.restoreState(record: record))
        XCTAssertEqual(restored.pts, state.pts)
        XCTAssertEqual(restored.neutral, state.neutral)

        let detail = try XCTUnwrap(PoolRabbitRecordModel(record: record))
        XCTAssertTrue(detail.available)
        XCTAssertEqual(detail.playerCount, 4)
        XCTAssertEqual(detail.racks.count, 1)
        XCTAssertEqual(detail.racks[0].events.count, 1)
        XCTAssertEqual(detail.ranking.first?.seat, s0)
    }
}
