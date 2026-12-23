import Foundation
import PersistenceCore
import RecordCore
import ScoreCore
import SessionCore
import XCTest
@testable import jifen

/// 台球组（线分 / 黑八 / 斯诺克 / 九球追分 / 三人台球）结束比赛回归：
/// 校验目标型提前结束标记 endedEarly 且抑制胜者、自由型按唯一领先结算，
/// 以及三人台球规则记录的 kind 归属。
@MainActor
final class MatchEndBilliardsTests: XCTestCase {
    private func record(
        _ gameType: jifen.GameType,
        left: Int,
        right: Int,
        winner: ScoreboardWinnerIdentity? = .team(.team0),
        extraData: [String: AnyCodable]? = nil,
        projectConfiguration: [String: AnyCodable]? = nil
    ) -> ScoreboardRecord {
        ScoreboardRecord(
            id: UUID().uuidString,
            gameType: gameType,
            startTime: Date(timeIntervalSince1970: 100),
            endTime: Date(timeIntervalSince1970: 500),
            duration: 400,
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: left,
            team2FinalScore: right,
            winner: winner?.legacyToken,
            winnerIdentity: winner,
            actions: ["+1", "+1"],
            totalScoreChanges: 2,
            extraData: extraData,
            projectConfiguration: projectConfiguration,
            status: .finished
        )
    }

    func testBilliardsBoardKindMapping() {
        XCTAssertEqual(MatchEndSession.kind(for: .billiards), .target)
        XCTAssertEqual(MatchEndSession.kind(for: .eightBall), .target)
        XCTAssertEqual(MatchEndSession.kind(for: .snooker), .target)
        XCTAssertEqual(MatchEndSession.kind(for: .nineBall), .free)

        // 三人黑八 / 车轮战规则记录按自由型结算；普通黑八无规则附加项时按目标型。
        let threeEight = record(.eightBall, left: 2, right: 0, extraData: ["threeEight": AnyCodable(Data())])
        XCTAssertEqual(MatchEndSession.kind(for: threeEight), .free)
        let rotation = record(.eightBall, left: 2, right: 0, extraData: ["billiardsRotation": AnyCodable(Data())])
        XCTAssertEqual(MatchEndSession.kind(for: rotation), .free)
        let plainEight = record(.eightBall, left: 2, right: 0)
        XCTAssertEqual(MatchEndSession.kind(for: plainEight), .target)
    }

    func testTargetBilliardsEarlyFinishSuppressesWinnerAndKeepsScores() {
        let targetTypes: [jifen.GameType] = [.billiards, .eightBall, .snooker]
        for gameType in targetTypes {
            let base = record(gameType, left: 6, right: 2, projectConfiguration: ["maxSets": AnyCodable(7)])
            let early = MatchEndSession.finalizedRecordForSave(base, early: true)
            XCTAssertTrue(early.endedEarly, "\(gameType)")
            XCTAssertTrue(early.extraData?[MatchEndSession.endedEarlyKey]?.value as? Bool == true, "\(gameType)")
            XCTAssertNil(early.winner, "\(gameType)")
            XCTAssertNil(early.winnerIdentity, "\(gameType)")
            XCTAssertNil(early.resolvedWinnerIdentity, "\(gameType)")
            XCTAssertNil(early.resolvedWinnerName, "\(gameType)")
            XCTAssertEqual(early.team1FinalScore, 6, "\(gameType)")
            XCTAssertEqual(early.team2FinalScore, 2, "\(gameType)")
            XCTAssertEqual(early.actions, base.actions, "\(gameType)")

            // 自然完赛回归：保留胜者。
            let natural = MatchEndSession.finalizedRecordForSave(base, early: false)
            XCTAssertFalse(natural.endedEarly, "\(gameType)")
            XCTAssertEqual(natural.resolvedWinnerIdentity, .team(.team0), "\(gameType)")
            XCTAssertEqual(natural.resolvedWinnerName, "A", "\(gameType)")
        }
    }

    func testNineBallFreeEarlyFinishSettlesUniqueLeader() {
        let ahead = record(.nineBall, left: 7, right: 2, winner: nil)
        let settled = MatchEndSession.finalizedRecordForSave(ahead, early: true)
        XCTAssertFalse(settled.endedEarly)
        XCTAssertEqual(settled.winnerIdentity, .team(.team0))

        let trailing = record(.nineBall, left: 2, right: 7, winner: nil)
        XCTAssertEqual(MatchEndSession.finalizedRecordForSave(trailing, early: true).winnerIdentity, .team(.team1))

        let tied = record(.nineBall, left: 4, right: 4, winner: nil)
        XCTAssertNil(MatchEndSession.finalizedRecordForSave(tied, early: true).winnerIdentity)
    }

    func testThreePoolDraftProgressPolicyIsFreeProgress() {
        // 三人台球的进展判定由 ThreePoolDraftPolicy 提供：车轮战/三人黑八有 rack 即有进展。
        let rotation = record(.eightBall, left: 3, right: 1, extraData: ["billiardsRotation": AnyCodable(Data())])
        XCTAssertEqual(MatchEndSession.kind(for: rotation), .free)
        let three = record(.eightBall, left: 3, right: 1, extraData: ["threeEight": AnyCodable(Data())])
        XCTAssertEqual(MatchEndSession.kind(for: three), .free)
    }
}
