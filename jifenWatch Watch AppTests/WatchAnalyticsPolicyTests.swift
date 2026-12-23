import XCTest
@testable import jifenWatch_Watch_App

final class WatchAnalyticsPolicyTests: XCTestCase {
    func testOnlyProductionAppStoreOrExplicitDebugTestOverrideEnablesTelemetry() {
        XCTAssertNil(WatchAnalyticsPolicy.enabledAppID(
            isDebugBuild: true,
            isSimulator: false,
            receiptFileName: "receipt",
            isDebugTestOverride: false
        ))
        XCTAssertEqual(WatchAnalyticsPolicy.enabledAppID(
            isDebugBuild: true,
            isSimulator: true,
            receiptFileName: "sandboxReceipt",
            isDebugTestOverride: true
        ), WatchAnalyticsPolicy.telemetryAppID)
        XCTAssertNil(WatchAnalyticsPolicy.enabledAppID(
            isDebugBuild: false,
            isSimulator: true,
            receiptFileName: "receipt",
            isDebugTestOverride: false
        ))
        XCTAssertNil(WatchAnalyticsPolicy.enabledAppID(
            isDebugBuild: false,
            isSimulator: false,
            receiptFileName: "sandboxReceipt",
            isDebugTestOverride: false
        ))
        XCTAssertNil(WatchAnalyticsPolicy.enabledAppID(
            isDebugBuild: false,
            isSimulator: false,
            receiptFileName: nil,
            isDebugTestOverride: false
        ))
        XCTAssertNil(WatchAnalyticsPolicy.enabledAppID(
            isDebugBuild: false,
            isSimulator: false,
            receiptFileName: "sandboxReceipt",
            isDebugTestOverride: false,
            internalAppID: WatchAnalyticsPolicy.telemetryAppID
        ))
        XCTAssertEqual(WatchAnalyticsPolicy.enabledAppID(
            isDebugBuild: false,
            isSimulator: false,
            receiptFileName: "sandboxReceipt",
            isDebugTestOverride: false,
            internalAppID: "internal-telemetry-id"
        ), "internal-telemetry-id")
        XCTAssertEqual(WatchAnalyticsPolicy.enabledAppID(
            isDebugBuild: false,
            isSimulator: false,
            receiptFileName: "receipt",
            isDebugTestOverride: false
        ), WatchAnalyticsPolicy.telemetryAppID)
    }

    func testWatchAnalyticsPolicyRejectsBlankKeysAndUnknownReceipts() {
        XCTAssertFalse(WatchAnalyticsPolicy.shouldEnableTelemetry(
            isDebugBuild: false,
            isSimulator: false,
            receiptFileName: "receipt",
            isDebugTestOverride: false,
            productionAppID: "   "
        ))
        XCTAssertFalse(WatchAnalyticsPolicy.shouldEnableTelemetry(
            isDebugBuild: true,
            isSimulator: false,
            receiptFileName: "receipt",
            isDebugTestOverride: true,
            productionAppID: " \n "
        ))
        XCTAssertFalse(WatchAnalyticsPolicy.shouldEnableTelemetry(
            isDebugBuild: false,
            isSimulator: false,
            receiptFileName: "sandboxReceipt",
            isDebugTestOverride: false,
            internalAppID: "  ",
            productionAppID: WatchAnalyticsPolicy.telemetryAppID
        ))
        XCTAssertFalse(WatchAnalyticsPolicy.shouldEnableTelemetry(
            isDebugBuild: false,
            isSimulator: false,
            receiptFileName: "sandboxReceipt",
            isDebugTestOverride: false,
            internalAppID: " \(WatchAnalyticsPolicy.telemetryAppID) ",
            productionAppID: WatchAnalyticsPolicy.telemetryAppID
        ))
        XCTAssertFalse(WatchAnalyticsPolicy.shouldEnableTelemetry(
            isDebugBuild: false,
            isSimulator: false,
            receiptFileName: "otherReceipt",
            isDebugTestOverride: false,
            internalAppID: "internal-telemetry-id",
            productionAppID: WatchAnalyticsPolicy.telemetryAppID
        ))
        XCTAssertTrue(WatchAnalyticsPolicy.shouldEnableTelemetry(
            isDebugBuild: false,
            isSimulator: false,
            receiptFileName: "receipt",
            isDebugTestOverride: false
        ))
    }
}
