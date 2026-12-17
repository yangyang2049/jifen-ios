import XCTest
@testable import jifen

final class AppStoreRatingServiceTests: XCTestCase {
    private func makeData(_ result: [String: Any]) -> Data {
        let payload: [String: Any] = ["resultCount": 1, "results": [result]]
        return try! JSONSerialization.data(withJSONObject: payload)
    }

    func testParsesUsLookupRating() throws {
        let data = makeData(["averageUserRating": 5, "userRatingCount": 3])
        let rating = try XCTUnwrap(AppStoreRatingPolicy.parse(data: data))
        XCTAssertEqual(rating.averageRating, 5.0, accuracy: 0.0001)
        XCTAssertEqual(rating.ratingCount, 3)
    }

    func testParsesDecimalLookupRating() throws {
        let data = makeData(["averageUserRating": 4.92307, "userRatingCount": 13])
        let rating = try XCTUnwrap(AppStoreRatingPolicy.parse(data: data))
        XCTAssertEqual(rating.averageRating, 4.92307, accuracy: 0.0001)
        XCTAssertEqual(rating.ratingCount, 13)
    }

    func testNilWhenResultsAreEmpty() {
        let payload: [String: Any] = ["resultCount": 0, "results": []]
        let data = try! JSONSerialization.data(withJSONObject: payload)
        XCTAssertNil(AppStoreRatingPolicy.parse(data: data))
    }

    func testNilWhenRatingCountIsZero() {
        let data = makeData(["averageUserRating": 4.9, "userRatingCount": 0])
        XCTAssertNil(AppStoreRatingPolicy.parse(data: data))
    }

    func testNilWhenAverageRatingMissing() {
        let data = makeData(["userRatingCount": 13])
        XCTAssertNil(AppStoreRatingPolicy.parse(data: data))
    }

    func testNilWhenPayloadIsNotJSON() {
        XCTAssertNil(AppStoreRatingPolicy.parse(data: Data("not json".utf8)))
    }

    func testOneDecimalScoreFormatting() {
        XCTAssertEqual(AppStoreRatingPolicy.formattedScore(5.0), "5.0")
        XCTAssertEqual(AppStoreRatingPolicy.formattedScore(4.92307), "4.9")
        XCTAssertEqual(AppStoreRatingPolicy.formattedScore(4.96), "5.0")
        XCTAssertEqual(AppStoreRatingPolicy.formattedScore(-1), "0.0")
        XCTAssertEqual(AppStoreRatingPolicy.formattedScore(6), "5.0")
    }

    func testFilledStarCountRoundsToWholeStars() {
        XCTAssertEqual(AppStoreRatingPolicy.filledStarCount(for: 5.0), 5)
        XCTAssertEqual(AppStoreRatingPolicy.filledStarCount(for: 4.6), 5)
        XCTAssertEqual(AppStoreRatingPolicy.filledStarCount(for: 4.4), 4)
        XCTAssertEqual(AppStoreRatingPolicy.filledStarCount(for: 0), 0)
        XCTAssertEqual(AppStoreRatingPolicy.filledStarCount(for: 5.9), 5)
    }

    func testCountryCodeFallsBackToUsAndLowercasesRegion() {
        XCTAssertEqual(AppStoreRatingPolicy.countryCode(for: nil), "us")
        XCTAssertEqual(AppStoreRatingPolicy.countryCode(for: "CN"), "cn")
        XCTAssertEqual(AppStoreRatingPolicy.countryCode(for: "HK"), "hk")
    }
}
