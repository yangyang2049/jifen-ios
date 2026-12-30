import PersistenceCore
import RecordCore
import ScoreCore
import SessionCore
import SwiftUI
import XCTest
@testable import jifen

@MainActor
final class MultiRoundScoringTests: XCTestCase {
    private func board(_ count: Int = 4) -> MultiScoreLedger {
        MultiScoreLedger(players: (0..<count).map { .init(id: $0, name: "P\($0 + 1)", score: 0) }, rounds: [])
    }

    private func set(_ deltas: [Int], in ledger: inout MultiScoreLedger) throws {
        for (seat, delta) in deltas.enumerated() {
            let total = try XCTUnwrap(ledger.total(at: seat, replacingDelta: delta))
            ledger.edit(seat: seat, total: total)
        }
    }

    private func settle(_ ledger: inout MultiScoreLedger) {
        let before = ledger.players
        let number = ledger.roundNumber
        XCTAssertTrue(ledger.commit(.settle(number: number)) { _ in true })
        XCTAssertEqual(ledger.players, before)
        XCTAssertFalse(ledger.hasPendingRound)
        XCTAssertEqual(ledger.roundNumber, number + 1)
        XCTAssertTrue(ledger.players.indices.allSatisfy { ledger.delta(at: $0) == 0 })
    }

    private func partialThirdRound() throws -> MultiScoreLedger {
        var game = board()
        try set([5, -2, 0, 1], in: &game)
        settle(&game)
        try set([-1, 4, 2, 0], in: &game)
        settle(&game)
        XCTAssertEqual(game.players.map(\.score), [4, 2, 2, 1])
        try set([3, -1], in: &game)
        XCTAssertEqual(game.players.map(\.score), [7, 1, 2, 1])
        return game
    }

    private func record(_ ledger: MultiScoreLedger, id: UUID = UUID(), finished: Bool = false) throws -> ScoreboardRecord {
        try ledger.roundSnapshot(customAdjust: true, landscape: false, style: .default).record(
            id: id.uuidString, gameType: .multiScoreboard, startTime: Date(timeIntervalSinceNow: -60),
            end: Date(), finished: finished
        )
    }

    func testPartialRoundSurvivesRepositoryReloadThenEditSettleAndUndo() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("rounds-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID()
        let game = try partialThirdRound()
        let draft = ManualScoreboardResumeState(record: try record(game, id: id), scoreCoreGameType: .multiScoreboard)
        let participants = game.players.map { SessionParticipant(id: "\($0.id)", name: $0.name, role: "player") }
        try ResumeSessionRepository.saveManualPayload(
            sessionId: id, gameType: .multiScoreboard, startedAtEpochMilliseconds: 100_000,
            participants: participants, scoreSummary: "7 1 2 1", payload: try JSONEncoder().encode(draft),
            rootURL: root, updatedAtEpochMilliseconds: 101_000
        )
        let bytes = try XCTUnwrap(ResumeSessionRepository.loadManualPayload(sessionId: id, rootURL: root))
        let loaded = try JSONDecoder().decode(ManualScoreboardResumeState.self, from: bytes)
        let entry = try XCTUnwrap(ResumeDraftRecordLoader.load(recordID: id.uuidString, rootURL: root))
        XCTAssertEqual(MultiScoreRecordDetailBuilder.roundLedger(record: entry.record), game)
        var next = try XCTUnwrap(MultiScoreRecordDetailBuilder.roundLedger(record: loaded.draftRecord))
        XCTAssertEqual(next, game)
        try set([1], in: &next)
        let edited = next
        XCTAssertEqual(next.players.map(\.score), [5, 1, 2, 1])
        settle(&next)
        XCTAssertEqual(next.roundNumber, 4)
        XCTAssertEqual(next.rounds?.last?.deltas, [1, -1, 0, 0])
        XCTAssertTrue(next.undoRoundOperation())
        XCTAssertEqual(next, edited)
        XCTAssertTrue(next.undoRoundOperation())
        XCTAssertEqual(next, game)
    }

    func testUndoFirstEditLeavesNoScoredDraftButZeroSettlementCounts() throws {
        var game = board()
        func hasProgress(_ ledger: MultiScoreLedger) throws -> Bool {
            ManualScoreboardResumeState(record: try record(ledger), scoreCoreGameType: .multiScoreboard)
                .hasMeaningfulScoreOrTimerProgress
        }
        game.edit(seat: 2, total: 1)
        XCTAssertTrue(try hasProgress(game))
        XCTAssertTrue(game.undoRoundOperation())
        XCTAssertFalse(try hasProgress(game))
        settle(&game)
        XCTAssertTrue(try hasProgress(game))
        XCTAssertTrue(game.undoRoundOperation())
        XCTAssertFalse(try hasProgress(game))
    }

    func testCompletedOnlyDropsPendingPointsAndActionsButKeepsSettledHistory() throws {
        var game = try partialThirdRound()
        XCTAssertFalse(game.commit(.finish) { _ in true })
        XCTAssertTrue(game.commit(.completedOnly) { _ in true })
        XCTAssertEqual(game.players.map(\.score), [4, 2, 2, 1])
        XCTAssertEqual(game.rounds?.count, 2)
        XCTAssertEqual(game.actions.count, game.rounds?.last?.actionCount)
        XCTAssertFalse(game.hasPendingRound)
        XCTAssertFalse(game.commit(.completedOnly) { _ in true })
        XCTAssertTrue(game.commit(.finish) { _ in true })
        let result = try record(game, finished: true)
        XCTAssertEqual(result.displayParticipants.map(\.score), [4, 2, 2, 1])
        XCTAssertEqual(MultiScoreRecordDetailBuilder.roundLedger(record: result), game)
    }

    func testDraftFinishBothChoicesPreserveMetadataAndWinner() throws {
        var draft = try record(partialThirdRound())
        draft.note = "test"
        for completedOnly in [true, false] {
            let selection = try MultiScoreLedger.draftForSaving(draft, completedOnly: completedOnly)
            let result = MatchEndSession.formalizedDraftRecord(selection)
            XCTAssertEqual(result.id, draft.id)
            XCTAssertEqual(result.status, .finished)
            XCTAssertEqual(result.note, draft.note)
            XCTAssertEqual(result.displayParticipants.map(\.score), completedOnly ? [4, 2, 2, 1] : [7, 1, 2, 1])
            XCTAssertEqual(result.resolvedWinnerIdentity, .participant(index: 0))
            let rounds = try XCTUnwrap(MultiScoreRecordDetailBuilder.roundLedger(record: result))
            XCTAssertFalse(rounds.hasPendingRound)
            XCTAssertEqual(rounds.rounds?.count, completedOnly ? 2 : 3)
            XCTAssertEqual(result.detailedActions?.filter { $0.type == .roundFinished }.count, rounds.rounds?.count)
        }
        XCTAssertTrue(try XCTUnwrap(MultiScoreRecordDetailBuilder.roundLedger(record: draft)).hasPendingRound)
    }

    func testWriteFailureAndStaleConfirmationAreAtomic() throws {
        var game = try partialThirdRound()
        let original = game
        for operation in [MultiScoreLedger.Commit.settle(number: 3), .completedOnly] {
            XCTAssertFalse(game.commit(operation) { _ in false })
            XCTAssertEqual(game, original)
        }
        settle(&game)
        XCTAssertFalse(game.commit(.settle(number: 3)) { _ in XCTFail("duplicate write"); return true })
        XCTAssertEqual(game.rounds?.count, 3)
    }

    func testZeroRoundAndRepeatedEditsReplaceInsteadOfAccumulate() throws {
        var game = board()
        XCTAssertFalse(game.commit(.completedOnly) { _ in true })
        settle(&game)
        XCTAssertEqual(game.rounds?.last?.deltas, [0, 0, 0, 0])
        try set([5], in: &game)
        try set([3], in: &game)
        try set([3], in: &game)
        XCTAssertEqual(game.players[0].score, 3)
        XCTAssertEqual(game.history.count, 3)
        XCTAssertTrue(game.undoRoundOperation())
        XCTAssertEqual(game.players[0].score, 5)
    }

    func testSignedBoundsIncludingFullRangeAndLargestRoster() throws {
        var game = board(50)
        XCTAssertTrue(game.edit(seat: 49, total: -9999))
        XCTAssertFalse(game.edit(seat: 50, total: 1))
        XCTAssertFalse(game.edit(seat: 49, total: -10000))
        settle(&game)
        XCTAssertNil(game.total(at: 49, replacingDelta: Int.max))
        XCTAssertNil(game.total(at: 49, replacingDelta: -1))
        XCTAssertEqual(game.total(at: 49, replacingDelta: 19998), 9999)
        game.edit(seat: 49, total: 9999)
        settle(&game)
        XCTAssertEqual(game.total(at: 49, replacingDelta: -19998), -9999)
        XCTAssertNil(game.total(at: 49, replacingDelta: 1))
        XCTAssertEqual(MultiScoreRecordDetailBuilder.roundLedger(record: try record(game)), game)
        for count in [2, 3, 9, 10, 50, 51] {
            let state = board(count).roundSnapshot(customAdjust: false, landscape: true, style: nil)
            XCTAssertEqual(MultiScoreLedger.restoredRounds(state) != nil, (3...50).contains(count))
        }
    }

    func testRenamePreservesSeatAndSettledNameAndCanUndo() throws {
        var game = board(3)
        settle(&game)
        XCTAssertTrue(game.edit(seat: 1, total: 0, name: " New "))
        XCTAssertFalse(game.hasPendingRound)
        XCTAssertEqual(game.players[1].name, "New")
        XCTAssertEqual(game.rounds?.first?.players[1].name, "P2")
        XCTAssertFalse(game.edit(seat: 1, total: 0, name: " "))
        XCTAssertTrue(game.undoRoundOperation())
        XCTAssertEqual(game.players[1].name, "P2")
        XCTAssertTrue(game.undoRoundOperation())
        XCTAssertEqual(game, board(3))
    }

    func testFiftyStepUndoWindowDoesNotTruncateTheRecord() throws {
        var game = board()
        for i in 1...60 { game.edit(seat: 0, total: i) }
        XCTAssertEqual(game.history.count, 50)
        XCTAssertEqual(game.actions.count, 60)
        var loaded = try XCTUnwrap(MultiScoreRecordDetailBuilder.roundLedger(record: record(game)))
        for _ in 0..<50 { XCTAssertTrue(loaded.undoRoundOperation()) }
        XCTAssertEqual(loaded.players[0].score, 10)
        XCTAssertFalse(loaded.undoRoundOperation())
        XCTAssertEqual(loaded.actions.count, 10)
    }

    func testCorruptSnapshotsAreRejectedAndOriginalBytesRemain() throws {
        let game = try partialThirdRound()
        var state = game.roundSnapshot(customAdjust: false, landscape: true, style: nil)
        state.rounds?[0] = .init(players: game.players, deltas: [5], actionCount: 1)
        XCTAssertNil(MultiScoreLedger.restoredRounds(state))
        state.rounds = game.rounds
        state.undoEntries?[0].actionIndex = 99999
        XCTAssertNil(MultiScoreLedger.restoredRounds(state))
        var inconsistent = game
        inconsistent.players[0].score += 1
        XCTAssertNil(MultiScoreLedger.restoredRounds(inconsistent.roundSnapshot(customAdjust: true, landscape: true, style: nil)))
        inconsistent = game
        inconsistent.actions.append("123|round:3")
        XCTAssertNil(MultiScoreLedger.restoredRounds(inconsistent.roundSnapshot(customAdjust: true, landscape: true, style: nil)))
        var corrupt = try record(game)
        corrupt.stateSnapshot = Data([1, 2, 3])
        XCTAssertThrowsError(try MultiScoreLedger.draftForSaving(corrupt, completedOnly: false))
        XCTAssertEqual(corrupt.stateSnapshot, Data([1, 2, 3]))
    }

    func testModeAndIndependentOptionsSurvivePreferencesReload() throws {
        let suite = "round-scoring-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let original = PreferencesManager(defaults: defaults)
        XCTAssertEqual(original.multiScoreMode, .continuous)
        original.multiScoreboardPlayerCount = 6
        original.multiScoreboardStyle = .init(mode: .solid, solidColor: .mist)
        original.multiScoreboardCustomAdjustEnabled = true
        let custom = MultiRoundOptions(count: 50, style: .init(mode: .solid, solidColor: .forest), customAdjust: false)
        original.multiRoundOptions = custom
        original.multiScoreMode = .rounds
        let restored = PreferencesManager(defaults: defaults)
        XCTAssertEqual(restored.multiScoreMode, .rounds)
        XCTAssertEqual(restored.multiRoundOptions, custom)
        XCTAssertEqual(restored.multiScoreboardPlayerCount, 6)
        XCTAssertEqual(restored.multiScoreboardStyle, .init(mode: .solid, solidColor: .mist))
        XCTAssertTrue(restored.multiScoreboardCustomAdjustEnabled)
        restored.multiScoreMode = .continuous
        restored.multiScoreboardPlayerCount = 9
        XCTAssertEqual(original.multiRoundOptions, custom)
        XCTAssertEqual(original.multiScoreMode, .continuous)
    }

    func testOldDataFallsBackToFreeAndRoomNeverStartsInRounds() throws {
        var game = board()
        game.rounds = nil
        let legacy = try record(game)
        XCTAssertNil(legacy.extraData?["multiScoreMode"])
        XCTAssertNil(MultiScoreRecordDetailBuilder.roundLedger(record: legacy))
        let setup = ScoreboardRecordConfiguration.setup(from: legacy)
        XCTAssertEqual(setup.multiScoreMode, .continuous)
        XCTAssertEqual(MultiScoreMode.initial(setup: setup, isRoom: false, preferred: .rounds), .continuous)
        XCTAssertEqual(MultiScoreMode.initial(setup: nil, isRoom: false, preferred: .rounds), .rounds)
        XCTAssertEqual(MultiScoreMode.initial(setup: nil, isRoom: true, preferred: .rounds), .continuous)
        XCTAssertEqual(game.roundDisplayFields(finished: false), [:])
        XCTAssertFalse(game.edit(seat: 0, total: 4))
        XCTAssertFalse(game.commit(.settle(number: 1)) { _ in true })
        XCTAssertNil(RecordOverviewFormatText.description(legacy, forShare: true))
    }

    func testHistoryReplayShareAndDetailedActions() throws {
        var game = try partialThirdRound()
        settle(&game)
        let result = try record(game, finished: true)
        let setup = ScoreboardRecordConfiguration.setup(from: result)
        XCTAssertEqual(setup.multiScoreMode, .rounds)
        XCTAssertEqual(setup.playerNames, game.players.map(\.name))
        XCTAssertEqual(setup.playerCount, 4)
        XCTAssertEqual(setup.multiScoreCustomAdjustEnabled, true)
        XCTAssertEqual(MultiScoreMode.initial(setup: setup, isRoom: true, preferred: .rounds), .continuous)
        let detail = MultiScoreRecordDetailBuilder.build(record: result)
        XCTAssertEqual(detail.count, 8)
        XCTAssertTrue(detail.contains { $0.event == .scoreAdjustment(participantName: "P2", delta: -2) })
        let actions = ScoreboardRecordActionAdapter.actions(for: result).filter { $0.type == .roundFinished }
        XCTAssertEqual(actions.map(\.roundNumber), [1, 2, 3])
        XCTAssertEqual(actions.last?.scores, [7, 1, 2, 1])
        let text = try XCTUnwrap(RecordOverviewFormatText.description(result, forShare: true))
        XCTAssertTrue(text.contains(MultiRoundText.count(3)))
        let image = try XCTUnwrap(RecordShareExporter.makeCardImage(record: result, scale: 2))
        XCTAssertGreaterThan(image.size.height, 280)
        let file = XCTAttachment(image: image)
        file.name = "multi-round-share"
        file.lifetime = .keepAlways
        add(file)
    }

    func testDisplayKeepsTotalsAndAddsRoundFieldsAndRendersGrid() throws {
        let game = try partialThirdRound()
        let compact = LocalScoreboardDisplayState(
            gameID: "multi_scoreboard", title: "", leftName: "P1", rightName: "P2",
            leftScore: "7", rightScore: "1", themeID: "default", fontID: "system", finished: false, revision: 1
        )
        let players = game.players.map {
            ScoreboardDisplayPlayer(id: "player_\($0.id)", name: $0.name, score: $0.score, order: $0.id)
        }
        let state = ScoreboardDisplayState.enriched(
            compact: compact, layoutKind: .multiGrid, orientation: .landscape, players: players,
            sportState: game.roundDisplayFields(finished: false)
        )
        let decoded = try JSONDecoder().decode(ScoreboardDisplayState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(decoded.sportInt("multiScoreCurrentRound"), 3)
        XCTAssertEqual(decoded.sportState?["multiScoreRoundDeltas"], .integers([3, -1, 0, 0]))
        XCTAssertEqual(decoded.players?.compactMap(\.score), [7, 1, 2, 1])
        XCTAssertEqual(game.roundDisplayFields(finished: true)["multiScoreRoundDeltas"], .integers([-1, 4, 2, 0]))
        let size = CGSize(width: 1024, height: 520)
        let grid = DisplayMultiGridSurface(state: decoded, viewport: size, cardStyle: false)
        let image = try XCTUnwrap(ImageRenderer(content: grid.frame(width: size.width, height: size.height)).uiImage)
        let file = XCTAttachment(image: image)
        file.name = "multi-round-display"
        file.lifetime = .keepAlways
        add(file)
    }
}
