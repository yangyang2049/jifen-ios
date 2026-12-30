import XCTest
import PersistenceCore
import ScoreCore
@testable import jifen

@MainActor
final class ScoreboardReuseTests: XCTestCase {
    func testPanelScalePreservesDeviceThresholdAndProjectionLimits() {
        let phone = DisplayPanelScale(viewport: CGSize(width: 900, height: 599),
                                      projection: .synchronizedDisplay, gameType: "tennis")
        let tablet = DisplayPanelScale(viewport: CGSize(width: 600, height: 900),
                                       projection: .localProjection, gameType: "tennis")
        XCTAssertEqual(phone.multiplier(nil), 1)
        XCTAssertEqual(phone.multiplier(0.5), 0.8)
        XCTAssertEqual(tablet.multiplier(0.5), 0.7)
        XCTAssertEqual(tablet.multiplier(2), 1.5)
        XCTAssertEqual(phone.secondarySize(1, multiplier: 1), 18)
        XCTAssertEqual(phone.secondarySize(60, multiplier: 1.2), 72, accuracy: 0.001)
        XCTAssertEqual(phone.secondarySize(400, multiplier: 1), 160)
        XCTAssertEqual(tablet.secondarySize(400, multiplier: 1), 188.8, accuracy: 0.001)
    }

    func testDeviceRowsUseEachScreensFallbackOnlyForAnEmptyRoster() {
        for name in ["Host", "This device"] {
            let rows = CoScoreDevice.displayRows([], fallbackHostName: name)
            XCTAssertEqual(rows, [CoScoreDevice(role: .host, name: name, connected: true,
                                               writeAllowed: true, seatId: nil)])
        }
        let guest = CoScoreDevice(role: .guest, name: "B", connected: false,
                                  writeAllowed: false, seatId: "seat-2")
        XCTAssertEqual(CoScoreDevice.displayRows([guest], fallbackHostName: "Host"), [guest])
    }

    func testDisplayRoleNeverShowsGuestWriteAccessEvenWithAStaleFlag() {
        let display = CoScoreDevice(role: .display, name: "TV", connected: true, writeAllowed: true, seatId: nil)
        let guest = CoScoreDevice(role: .guest, name: "B", connected: true, writeAllowed: true, seatId: "B")
        XCTAssertEqual(display.roomRoleLabel, NSLocalizedString("scoring_room_role_display", comment: ""))
        XCTAssertNotEqual(display.roomRoleLabel, guest.roomRoleLabel)
    }

    func testRoomUnoCanExtendOnlyTheScoreCeiling() {
        XCTAssertEqual(MultiScoreRules.clampedScore(12_000), 9_999)
        XCTAssertEqual(MultiScoreRules.clampedScore(12_000, roomUnoTarget: 500), 9_999)
        XCTAssertEqual(MultiScoreRules.clampedScore(12_000, roomUnoTarget: 11_000), 11_000)
        XCTAssertEqual(MultiScoreRules.clampedScore(-12_000, roomUnoTarget: 11_000), -9_999)
    }

    func testRallyPauseKeepsDraftAndDiscardRemovesIt() async throws {
        let store = RallySessionStore(leftName: "A", rightName: "B", gameType: .pingpong, rules: .pingPong())
        try await checkPauseAndDiscard(store)
    }

    func testTennisPauseKeepsDraftAndDiscardRemovesIt() async throws {
        try await checkPauseAndDiscard(TennisSessionStore(leftName: "A", rightName: "B"))
    }

    private func checkPauseAndDiscard(_ store: some CourtMatchStore) async throws {
        let id = store.sessionId
        addTeardownBlock {
            try await ResumeSessionRepository().remove(sessionId: id)
        }
        let paused = expectation(description: "Snapshot saved and hidden from home")
        store.pauseForExit(onPaused: { paused.fulfill() }, onError: { XCTFail($0) })
        await fulfillment(of: [paused], timeout: 3)
        XCTAssertTrue(MatchEndSession.isHiddenFromHome(sessionID: id))
        XCTAssertNotNil(try ResumeSessionRepository.loadEnvelope(sessionId: id))

        let discarded = expectation(description: "Draft removed")
        store.discardForExit(onDiscarded: { discarded.fulfill() }, onError: { XCTFail($0) })
        await fulfillment(of: [discarded], timeout: 3)
        XCTAssertNil(try ResumeSessionRepository.loadEnvelope(sessionId: id))
    }
}
