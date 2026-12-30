import Foundation
import PersistenceCore
import RecordCore
import ScoreCore
import SessionCore
import XCTest
@testable import jifen

@MainActor
final class Parity37ClockTests: XCTestCase {
    private let start: Int64 = 1_766_000_000_000
    private let clock = PlaySessionTracker.shared

    private func save(at ms: Int64, scores: [Int64], previous: ScoreboardRecord? = nil) -> ScoreboardRecord {
        let now = Date(timeIntervalSince1970: Double(start + ms) / 1_000)
        let actions = [DetailedScoreAction(type: .matchStarted, epochMilliseconds: start, scores: [0, 0])] +
            scores.map { DetailedScoreAction(type: .scoreChanged, epochMilliseconds: start + $0,
                                             scores: [2, 3], operationCode: "point") }
        let record = ScoreboardRecord(
            id: "clock-37", gameType: .simpleScore,
            startTime: Date(timeIntervalSince1970: Double(start) / 1_000),
            endTime: now, duration: Double(ms) / 1_000,
            team1Name: "A", team2Name: "B", team1FinalScore: 2, team2FinalScore: 3,
            detailedActions: actions, totalScoreChanges: scores.count, status: .draft
        )
        return PlaySessionRecordPreparer.prepare(record, previous: previous, now: now)
    }

    func testExactCutoffAndOneMillisecondOver() {
        defer { clock.resetAll() }
        for gap: Int64 in [600_000, 600_001] {
            clock.resetAll()
            clock.bindResumedBoard(recordID: "clock-37", atMs: start)
            let first = save(at: 60_000, scores: [60_000])
            clock.pauseBoardClock(atMs: start + 90_000)
            clock.resumeBoardClock(atMs: start + 90_000 + gap)
            let end = 120_000 + gap
            let next = save(at: end, scores: [60_000, end], previous: first)
            XCTAssertEqual(next.duration ?? -1, gap == 600_000 ? 720 : 120, accuracy: 0.001)
        }
    }

    func testTwoLongGapsBetweenScoresAlsoApplyOnFirstSave() {
        clock.resetAll()
        defer { clock.resetAll() }
        clock.bindResumedBoard(recordID: "clock-37", atMs: start)
        let first = save(at: 60_000, scores: [60_000])
        clock.pauseBoardClock(atMs: start + 90_000)
        clock.resumeBoardClock(atMs: start + 790_000)
        let idle = save(at: 800_000, scores: [60_000], previous: first)
        XCTAssertEqual(idle.duration, first.duration)
        clock.pauseBoardClock(atMs: start + 810_000)
        clock.resumeBoardClock(atMs: start + 1_610_000)
        for prior in [idle, nil] {
            let next = save(at: 1_620_000, scores: [60_000, 1_620_000], previous: prior)
            XCTAssertEqual(next.duration ?? -1, 120, accuracy: 0.001)
        }
    }

    func testExplicitReopenEvenAfterShortAbsence() {
        clock.resetAll()
        defer { clock.resetAll() }
        let first = save(at: 60_000, scores: [60_000])
        clock.bindResumedBoard(recordID: "clock-37", atMs: start + 90_000)
        let next = save(at: 120_000, scores: [60_000, 120_000], previous: first)
        XCTAssertEqual(next.duration ?? -1, 90, accuracy: 0.001)
    }

    func testFreshBoardBeforeFirstProgress() {
        clock.resetAll()
        defer { clock.resetAll() }
        clock.beginBoardSession(resumedRecordID: nil, atMs: start)
        clock.pauseBoardClock(atMs: start + 10_000)
        clock.resumeBoardClock(atMs: start + 710_000)
        XCTAssertEqual(save(at: 720_000, scores: [720_000]).duration ?? -1, 20, accuracy: 0.001)
    }

    func testFolkClockPersistsFractionalSecondAndNeverAdvancesWhilePaused() throws {
        var timer = NineBallFolkTimeClock()
        timer.resume(at: start)
        timer.resume(at: start + 10_000)
        let context = ScoreSessionRecordContext(folkTimeElapsedMs: timer.pause(at: start + 60_125))
        let encoded = try JSONEncoder().encode(context)
        let restored = try JSONDecoder().decode(ScoreSessionRecordContext.self, from: encoded)
        let saved = try XCTUnwrap(restored.folkTimeElapsedMs)
        XCTAssertEqual(saved, 60_125)
        var reopened = NineBallFolkTimeClock(accumulatedMs: saved)
        let back = start + 660_125
        reopened.resume(at: back)
        XCTAssertEqual(1800 - reopened.elapsedSeconds(at: back), 1740)
        XCTAssertEqual(reopened.elapsedSeconds(at: back + 1_739_874), 1799)
        XCTAssertEqual(reopened.elapsedSeconds(at: back + 1_739_875), 1800)
    }
}
