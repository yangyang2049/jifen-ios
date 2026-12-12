import XCTest
@testable import jifen

final class AppReviewPromptTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "AppReviewPromptTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testRequestBecomesEligibleOnFifthLaunch() {
        for _ in 0..<4 {
            AppReviewPrompt.recordLaunch(defaults: defaults)
            XCTAssertFalse(
                AppReviewPrompt.consumePendingRequest(
                    defaults: defaults,
                    launchThreshold: 5
                )
            )
        }

        AppReviewPrompt.recordLaunch(defaults: defaults)
        XCTAssertTrue(
            AppReviewPrompt.consumePendingRequest(
                defaults: defaults,
                launchThreshold: 5
            )
        )
    }

    func testRequestIsConsumedOnlyOnce() {
        for _ in 0..<5 {
            AppReviewPrompt.recordLaunch(defaults: defaults)
        }

        XCTAssertTrue(
            AppReviewPrompt.consumePendingRequest(
                defaults: defaults,
                launchThreshold: 5
            )
        )
        XCTAssertFalse(
            AppReviewPrompt.consumePendingRequest(
                defaults: defaults,
                launchThreshold: 5
            )
        )
    }

    func testChangingThresholdChangesEligibilityWithoutCodeChanges() {
        for _ in 0..<3 {
            AppReviewPrompt.recordLaunch(defaults: defaults)
        }

        XCTAssertFalse(
            AppReviewPrompt.consumePendingRequest(
                defaults: defaults,
                launchThreshold: 5
            )
        )
        XCTAssertTrue(
            AppReviewPrompt.consumePendingRequest(
                defaults: defaults,
                launchThreshold: 3
            )
        )
    }

    func testZeroThresholdDisablesAutomaticRequest() {
        AppReviewPrompt.recordLaunch(defaults: defaults)
        XCTAssertFalse(
            AppReviewPrompt.consumePendingRequest(
                defaults: defaults,
                launchThreshold: 0
            )
        )
    }
}
@MainActor
final class AppSharePromptTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!
    private let day: Int64 = 86_400_000

    override func setUp() {
        super.setUp()
        suiteName = "AppSharePromptTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    private func seed(days: Int, sessions: Int) {
        var state = AppSharePrompt.state(defaults: defaults)
        state.usageDays = Set(0..<days)
        state.completedRecordIDs = Set((0..<sessions).map { "record-\($0)" })
        defaults.set(try! JSONEncoder().encode(state), forKey: AppSharePrompt.defaultsKey)
    }

    func testFirstInviteNeedsFiveDaysAndEightSessions() {
        seed(days: 4, sessions: 8)
        XCTAssertFalse(AppSharePrompt.isEligible(defaults: defaults))
        seed(days: 5, sessions: 7)
        XCTAssertFalse(AppSharePrompt.isEligible(defaults: defaults))
        seed(days: 5, sessions: 8)
        XCTAssertTrue(AppSharePrompt.isEligible(defaults: defaults))
    }

    func testCompletedSessionRequiresMeaningfulScoring() {
        var record = ScoreboardRecord(id: "score", gameType: .badminton, startTime: Date(), duration: 10,
                                      team1Name: "A", team2Name: "B", team1FinalScore: 1,
                                      team2FinalScore: 0, totalScoreChanges: 1)
        XCTAssertFalse(AppSharePromptPolicy.qualifies(record))
        record.totalScoreChanges = 8
        XCTAssertTrue(AppSharePromptPolicy.qualifies(record))
        record.status = .abandoned
        XCTAssertFalse(AppSharePromptPolicy.qualifies(record))
    }

    func testLaterCooldownGrowsToThirtyDaysAfterTwoDismissals() {
        let base: TimeInterval = 1_700_000_000
        seed(days: 5, sessions: 8)
        AppSharePrompt.recordLater(now: Date(timeIntervalSince1970: base), defaults: defaults)
        seed(days: 5, sessions: 11)
        XCTAssertFalse(AppSharePrompt.isEligible(now: Date(timeIntervalSince1970: base + 13 * 86_400), defaults: defaults))
        XCTAssertTrue(AppSharePrompt.isEligible(now: Date(timeIntervalSince1970: base + 15 * 86_400), defaults: defaults))

        AppSharePrompt.recordLater(now: Date(timeIntervalSince1970: base + 15 * 86_400), defaults: defaults)
        seed(days: 5, sessions: 15)
        XCTAssertFalse(AppSharePrompt.isEligible(now: Date(timeIntervalSince1970: base + 44 * 86_400), defaults: defaults))
        XCTAssertTrue(AppSharePrompt.isEligible(now: Date(timeIntervalSince1970: base + 47 * 86_400), defaults: defaults))
    }

    func testSharingUsesNinetyDayCooldown() {
        let base: TimeInterval = 1_700_000_000
        seed(days: 5, sessions: 8)
        AppSharePrompt.recordShared(now: Date(timeIntervalSince1970: base), defaults: defaults)
        seed(days: 5, sessions: 20)
        XCTAssertFalse(AppSharePrompt.isEligible(now: Date(timeIntervalSince1970: base + 89 * 86_400), defaults: defaults))
        XCTAssertTrue(AppSharePrompt.isEligible(now: Date(timeIntervalSince1970: base + 91 * 86_400), defaults: defaults))
    }

    func testThirdDismissalStopsAutomaticInvites() {
        seed(days: 5, sessions: 8)
        AppSharePrompt.recordLater(now: Date(timeIntervalSince1970: 0), defaults: defaults)
        AppSharePrompt.recordLater(now: Date(timeIntervalSince1970: 31 * 86_400), defaults: defaults)
        AppSharePrompt.recordLater(now: Date(timeIntervalSince1970: 62 * 86_400), defaults: defaults)
        seed(days: 5, sessions: 40)
        XCTAssertFalse(AppSharePrompt.isEligible(now: Date(timeIntervalSince1970: 400 * 86_400), defaults: defaults))
    }

    func testCorruptedStateFallsBackToEmpty() {
        defaults.set(Data("not json".utf8), forKey: AppSharePrompt.defaultsKey)
        XCTAssertEqual(AppSharePrompt.state(defaults: defaults), AppSharePromptState())
        XCTAssertFalse(AppSharePrompt.isEligible(defaults: defaults))
    }

    func testUsageDayIsRecordedOncePerCalendarDay() throws {
        let calendar = Calendar.current
        let now = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_700_000_000))
        let noon = try XCTUnwrap(now)
        AppSharePrompt.recordUsageDay(now: noon, defaults: defaults)
        AppSharePrompt.recordUsageDay(now: noon.addingTimeInterval(3_600), defaults: defaults)
        XCTAssertEqual(AppSharePrompt.state(defaults: defaults).usageDays.count, 1)
        let nextDay = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: noon))
        AppSharePrompt.recordUsageDay(now: nextDay, defaults: defaults)
        XCTAssertEqual(AppSharePrompt.state(defaults: defaults).usageDays.count, 2)
    }
}
