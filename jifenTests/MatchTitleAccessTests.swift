import XCTest
@testable import jifen

final class MatchTitleAccessTests: XCTestCase {
    private func makeStore() throws -> (MatchTitleStore, UserDefaults, String) {
        let suite = "match-title-access-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        return (MatchTitleStore(defaults: defaults), defaults, suite)
    }

    func testAuthorizeConsumesOncePerMatchAndStopsAtZero() throws {
        let (store, defaults, suite) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(store.remaining(), 3)
        XCTAssertEqual(store.authorize(title: "  ", currentAccess: "none", isVip: false), "none")
        XCTAssertEqual(store.remaining(), 3, "空抬头不扣次")

        XCTAssertEqual(store.authorize(title: "决赛", currentAccess: "none", isVip: false), "trial")
        XCTAssertEqual(store.remaining(), 2)
        XCTAssertEqual(store.authorize(title: "改名", currentAccess: "trial", isVip: false), "trial")
        XCTAssertEqual(store.remaining(), 2, "同场改名不重复扣次")
        XCTAssertEqual(store.authorize(title: nil, currentAccess: "trial", isVip: false), "trial")

        XCTAssertEqual(store.authorize(title: "第二场", currentAccess: "none", isVip: false), "trial")
        XCTAssertEqual(store.remaining(), 1)
        XCTAssertEqual(store.authorize(title: "第三场", currentAccess: "none", isVip: false), "trial")
        XCTAssertEqual(store.remaining(), 0)
        XCTAssertEqual(store.authorize(title: "第四场", currentAccess: "none", isVip: false), "none")
        XCTAssertEqual(store.remaining(), 0)
    }

    func testVipDoesNotConsumeTrialQuota() throws {
        let (store, defaults, suite) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(store.authorize(title: "会员抬头", currentAccess: "none", isVip: true), "vip")
        XCTAssertEqual(store.remaining(), 3)
    }

    func testInvalidStoredQuotaFallsBackToZero() throws {
        let (store, defaults, suite) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set(9, forKey: MatchTitleStore.remainingKey)
        XCTAssertEqual(store.remaining(), 0)
    }

    func testConfirmRoomTitleChargesOncePerRoomProject() throws {
        let (store, defaults, suite) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(
            store.confirmRoomTitle(matchId: "room-1", revision: 10, title: "房主抬头", existing: false, isVip: false),
            "trial"
        )
        XCTAssertEqual(store.remaining(), 2)
        XCTAssertTrue(store.roomTitleGranted(matchId: "room-1", revision: 10))

        XCTAssertEqual(
            store.confirmRoomTitle(matchId: "room-1", revision: 10, title: "房主抬头", existing: false, isVip: false),
            "restored"
        )
        XCTAssertEqual(store.remaining(), 2, "同一房间场次不重复扣减")

        XCTAssertEqual(
            store.confirmRoomTitle(matchId: "room-1", revision: 11, title: "续局抬头", existing: true, isVip: false),
            "restored"
        )
        XCTAssertEqual(store.remaining(), 2, "已有抬头续局不扣减")

        XCTAssertEqual(
            store.confirmRoomTitle(matchId: "room-2", revision: 1, title: "新房间", existing: false, isVip: false),
            "trial"
        )
        XCTAssertEqual(store.remaining(), 1)

        XCTAssertEqual(
            store.confirmRoomTitle(matchId: "room-3", revision: 1, title: "会员房间", existing: false, isVip: true),
            "vip"
        )
        XCTAssertEqual(store.remaining(), 1)

        XCTAssertEqual(
            store.confirmRoomTitle(matchId: "room-4", revision: 1, title: "  ", existing: false, isVip: false),
            "none"
        )
        XCTAssertEqual(store.remaining(), 1)
    }

    func testConfirmRoomTitleReturnsNoneWhenQuotaExhausted() throws {
        let (store, defaults, suite) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set(0, forKey: MatchTitleStore.remainingKey)
        XCTAssertEqual(
            store.confirmRoomTitle(matchId: "room-1", revision: 1, title: "抬头", existing: false, isVip: false),
            "none"
        )
        XCTAssertFalse(store.roomTitleGranted(matchId: "room-1", revision: 1))
    }

    func testWireCodecRoundTripsMatchTitleTrialFlag() throws {
        var compact = LocalScoreboardDisplayState(
            gameID: "snooker",
            title: "城市公开赛",
            leftName: "A",
            rightName: "B",
            leftScore: "0",
            rightScore: "0",
            themeID: "classic",
            fontID: "system",
            finished: false,
            revision: 1
        )
        compact.matchTitleTrial = true
        let state = ScoreboardDisplayState(compactState: compact)
        let encoded = try XCTUnwrap(DisplayStateWireCodec.encode(state))
        XCTAssertEqual(encoded["matchTitleTrial"] as? Bool, true)
        let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(encoded))
        XCTAssertEqual(decoded.matchTitle, "城市公开赛")
        XCTAssertEqual(decoded.matchTitleTrial, true)

        compact.matchTitleTrial = nil
        let plain = ScoreboardDisplayState(compactState: compact)
        let plainEncoded = try XCTUnwrap(DisplayStateWireCodec.encode(plain))
        XCTAssertNil(plainEncoded["matchTitleTrial"])
        XCTAssertNil(try XCTUnwrap(DisplayStateWireCodec.decode(plainEncoded)).matchTitleTrial)
    }

    func testWireDecodeIgnoresTrialFlagWithoutMatchTitle() throws {
        let compact = LocalScoreboardDisplayState(
            gameID: "snooker",
            title: "",
            leftName: "A",
            rightName: "B",
            leftScore: "0",
            rightScore: "0",
            themeID: "classic",
            fontID: "system",
            finished: false,
            revision: 1
        )
        var encoded = try XCTUnwrap(DisplayStateWireCodec.encode(ScoreboardDisplayState(compactState: compact)))
        XCTAssertNil(encoded["matchTitle"])
        encoded["matchTitleTrial"] = true
        let decoded = try XCTUnwrap(DisplayStateWireCodec.decode(encoded))
        XCTAssertNil(decoded.matchTitle)
        XCTAssertNil(decoded.matchTitleTrial)
    }
}
