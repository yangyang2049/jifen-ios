import XCTest
import PersistenceCore
import ScoreCore
import SessionCore
@testable import jifen

/// 羽毛球双打开赛站位：预览座位映射与确认后的落库必须一致，
/// 并且只改摆放，不改逻辑队、成员身份、队名与分数。
final class BadmintonOpeningCourtTests: XCTestCase {
    private let names = ["RedA", "BlueA", "RedB", "BlueB"]

    private func doublesState(servingTeam0: Bool) -> RallyMatchState {
        RallyMatchEngine.initial(
            leftName: "Red",
            rightName: "Blue",
            rules: .badminton(maxSets: 3),
            openingServer: servingTeam0 ? .left : .right,
            doubles: .badminton(playerNames: names, servingTeam0: servingTeam0)
        )
    }

    func testDefaultPreviewPlacesEachTeamInItsOwnLeftAndRightCourt() {
        let court = BadmintonOpeningCourt.initial
        XCTAssertTrue(court.isRedHalf(screenLeft: true))
        XCTAssertFalse(court.isRedHalf(screenLeft: false))
        XCTAssertEqual(court.playerSlot(screenLeft: true, topRow: true), 0)
        XCTAssertEqual(court.playerSlot(screenLeft: true, topRow: false), 2)
        XCTAssertEqual(court.playerSlot(screenLeft: false, topRow: true), 1)
        XCTAssertEqual(court.playerSlot(screenLeft: false, topRow: false), 3)
        XCTAssertEqual(court.highlightedSlot(screenLeft: true), 2)
        XCTAssertEqual(court.highlightedSlot(screenLeft: false), 1)
        XCTAssertTrue(court.servesOnHalf(screenLeft: true, servingTeam0: true))
        XCTAssertFalse(court.servesOnHalf(screenLeft: true, servingTeam0: false))
    }

    func testSwappingPlayersOnlyMovesThatTeam() {
        let base = BadmintonOpeningCourt.initial
        let red = base.swappedPlayers(screenLeft: true)
        XCTAssertEqual(red.playerSlot(screenLeft: true, topRow: false), 0)
        XCTAssertEqual(red.playerSlot(screenLeft: false, topRow: true), 1)
        XCTAssertEqual(red.highlightedSlot(screenLeft: true), 0)
        let blue = base.swappedPlayers(screenLeft: false)
        XCTAssertEqual(blue.playerSlot(screenLeft: false, topRow: true), 3)
        XCTAssertEqual(blue.highlightedSlot(screenLeft: false), 3)
        XCTAssertEqual(blue.playerSlot(screenLeft: true, topRow: true), 0)
    }

    func testSwappingEndsKeepsEveryPlayersLeftAndRightCourt() {
        let ends = BadmintonOpeningCourt.initial.swappingEnds()
        XCTAssertFalse(ends.isRedHalf(screenLeft: true))
        XCTAssertEqual(ends.playerSlot(screenLeft: false, topRow: true), 2)
        XCTAssertEqual(ends.playerSlot(screenLeft: false, topRow: false), 0)
        XCTAssertEqual(ends.playerSlot(screenLeft: true, topRow: true), 3)
        XCTAssertEqual(ends.highlightedSlot(screenLeft: false), 2)
        XCTAssertEqual(ends.swappingEnds(), BadmintonOpeningCourt.initial)
    }

    func testApplyingPreviewOnlyChangesPlacementAndServeOrder() {
        let serving = doublesState(servingTeam0: true)
        let applied = BadmintonOpeningCourtLayout.apply(.initial, to: serving)
        XCTAssertEqual(applied.doubles?.serverSlotIndex, 2)
        XCTAssertEqual(applied.doubles?.receiverSlotIndex, 1)
        XCTAssertEqual(applied.leftName, serving.leftName)
        XCTAssertEqual(applied.rightName, serving.rightName)
        XCTAssertEqual(applied.doubles?.playerNames, names)
        XCTAssertEqual(applied.leftPoints, 0)
        XCTAssertEqual(applied.rightPoints, 0)
        XCTAssertFalse(applied.sidesSwapped)
        XCTAssertEqual(applied.servingSide, .left)
    }

    func testConfirmedSwapEndsMirrorsHalvesWithoutChangingServeIdentity() {
        let serving = doublesState(servingTeam0: true)
        let applied = BadmintonOpeningCourtLayout.apply(.initial.swappingEnds(), to: serving)
        XCTAssertTrue(applied.sidesSwapped)
        XCTAssertEqual(applied.servingSide, .left)
        XCTAssertEqual(applied.doubles?.serverSlotIndex, 2)
        XCTAssertEqual(applied.currentSetReplay?.baselineSidesSwapped, true)
        XCTAssertEqual(applied.currentSetReplay?.baselineDoubles, applied.doubles)
        XCTAssertEqual(BadmintonOpeningCourtLayout.apply(.initial, to: applied), serving)
    }

    /// 弹窗预览里的右区姓名，必须和确认之后真正发球、接发的槽位一致。
    func testPreviewSeatsMatchTheConfirmedServeAndReceiveSlots() {
        for redSwapped in [false, true] {
            for blueSwapped in [false, true] {
                for endsSwapped in [false, true] {
                    for servingTeam0 in [false, true] {
                        var court = BadmintonOpeningCourt.initial
                        if redSwapped { court = court.swappedPlayers(screenLeft: true) }
                        if blueSwapped { court = court.swappedPlayers(screenLeft: false) }
                        if endsSwapped { court = court.swappingEnds() }
                        let state = doublesState(servingTeam0: servingTeam0)
                        let applied = BadmintonOpeningCourtLayout.apply(court, to: state)
                        let servingLeft = court.servesOnHalf(screenLeft: true, servingTeam0: servingTeam0)
                        XCTAssertEqual(
                            applied.doubles?.serverSlotIndex,
                            court.highlightedSlot(screenLeft: servingLeft),
                            "serve mismatch for \(redSwapped)/\(blueSwapped)/\(endsSwapped)/\(servingTeam0)"
                        )
                        XCTAssertEqual(
                            applied.doubles?.receiverSlotIndex,
                            court.highlightedSlot(screenLeft: !servingLeft),
                            "receive mismatch for \(redSwapped)/\(blueSwapped)/\(endsSwapped)/\(servingTeam0)"
                        )
                        XCTAssertEqual(applied.sidesSwapped, endsSwapped)
                        XCTAssertEqual(applied.servingSide, state.servingSide)
                    }
                }
            }
        }
    }

    func testNewDoublesChoicesKeepRosterAndOpeningBaseline() {
        for red in [true, false] {
            for blue in [true, false] {
                let choice = BadmintonOpeningCourt(redSwapped: red, blueSwapped: blue, endsSwapped: true)
                for ping in [true, false] {
                    let state = RallyMatchEngine.initial(
                        leftName: "A", rightName: "B", rules: ping ? .pingPong() : .pickleball(maxSets: 3),
                        openingServer: .right, doubles: ping ? .pingPong(playerNames: names) : .pickleball(playerNames: names)
                    )
                    let result = choice.applying(to: state)
                    XCTAssertTrue(result.sidesSwapped)
                    XCTAssertEqual(result.doubles?.playerNames, names)
                    XCTAssertEqual(result.doubles?.serverSlotIndex, blue == ping ? 3 : 1)
                    XCTAssertEqual(result.doubles?.receiverSlotIndex, red == ping ? 2 : 0)
                }
            }
        }
    }

    func testConfirmedTableTennisPairingSurvivesGameBoundaryAndReceiverCannotBeOverridden() throws {
        let reducer = RallyMatchReducer()
        let start = RallyMatchEngine.initial(leftName: "A", rightName: "B", rules: .pingPong(),
            openingServer: .left, doubles: .pingPong(playerNames: names))
        var game = BadmintonOpeningCourt(redSwapped: false, blueSwapped: true).applying(to: start)
        for i in 1...11 {
            game = reducer.reduce(state: game, intent: .pointWon(.left), at: Int64(i)).state
        }
        XCTAssertEqual(game.currentSet, 2)
        guard case .pingPong(let rotation) = game.doubles?.rotation else { return XCTFail("Missing rotation") }
        XCTAssertNotNil(rotation.pendingGameOpening)
        XCTAssertEqual(rotation.serverSlotIndex, 3)
        let saved = try JSONDecoder().decode(RallyMatchState.self, from: JSONEncoder().encode(game))
        let result = reducer.reduce(state: saved, intent: .confirmPingPongDoublesOpening(serverSlot: 1, receiverSlot: 0), at: 12).state
        XCTAssertEqual(result.doubles?.serverSlotIndex, 1)
        XCTAssertEqual(result.doubles?.receiverSlotIndex, 2)
        XCTAssertEqual(result.doubles?.playerNames, names)
    }

    func testOtherSportsAreLeftUntouched() {
        let pickleball = RallyMatchEngine.initial(
            leftName: "Red",
            rightName: "Blue",
            rules: .pickleball(maxSets: 3),
            openingServer: .left,
            doubles: .pickleball(playerNames: names, servingTeam0: true)
        )
        XCTAssertEqual(
            BadmintonOpeningCourtLayout.apply(.initial.swappingEnds(), to: pickleball),
            pickleball
        )
        let singles = RallyMatchEngine.initial(leftName: "A", rightName: "B", rules: .badminton(maxSets: 3))
        XCTAssertEqual(
            BadmintonOpeningCourtLayout.apply(.initial.swappingEnds(), to: singles),
            singles
        )
    }

    /// 返回设置只替换尚未开始的草稿内容：会话 ID 与开始时间必须保持不变，
    /// 否则组赛记录 ID 与参与者身份会丢。
    private func temporaryRepository() -> ResumeSessionRepository {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("badminton-opening-court-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: root)
        }
        return ResumeSessionRepository(rootURL: root)
    }

    @MainActor
    func testReplacingTheOpeningDraftKeepsTheSessionIdentity() {
        let store = RallySessionStore(
            leftName: "Red",
            rightName: "Blue",
            gameType: .badmintonDoubles,
            rules: .badminton(maxSets: 3),
            participants: [
                .init(id: "left-top", name: "RedA", role: "player"),
                .init(id: "left-bottom", name: "RedB", role: "player"),
                .init(id: "right-top", name: "BlueA", role: "player"),
                .init(id: "right-bottom", name: "BlueB", role: "player")
            ],
            openingServer: .left,
            resumeRepository: temporaryRepository()
        )
        let sessionId = store.sessionId
        let startedAt = store.startedAt
        let replacement = RallyMatchEngine.initial(
            leftName: "Red",
            rightName: "Blue",
            rules: .badminton(maxSets: 5),
            openingServer: .right,
            doubles: .badminton(playerNames: ["R1", "B1", "R2", "B2"], servingTeam0: false)
        )
        XCTAssertTrue(store.replaceOpeningDraft(state: replacement, voiceAnnouncementEnabled: true))
        XCTAssertEqual(store.sessionId, sessionId)
        XCTAssertEqual(store.startedAt, startedAt)
        XCTAssertEqual(store.state.rules.maxSets, 5)
        XCTAssertEqual(store.state.doubles?.playerNames, ["R1", "B1", "R2", "B2"])
        XCTAssertTrue(store.voiceAnnouncementEnabled)
    }

    @MainActor
    func testConfirmingTheOpeningCourtStartsTheDraftOnce() {
        let store = RallySessionStore(
            leftName: "Red",
            rightName: "Blue",
            gameType: .badmintonDoubles,
            rules: .badminton(maxSets: 3),
            participants: [
                .init(id: "left-top", name: "RedA", role: "player"),
                .init(id: "left-bottom", name: "RedB", role: "player"),
                .init(id: "right-top", name: "BlueA", role: "player"),
                .init(id: "right-bottom", name: "BlueB", role: "player")
            ],
            openingServer: .left,
            resumeRepository: temporaryRepository()
        )
        let sessionId = store.sessionId
        XCTAssertTrue(store.beginOpeningPlay(with: .initial.swappingEnds()))
        XCTAssertEqual(store.sessionId, sessionId)
        XCTAssertTrue(store.state.sidesSwapped)
        // 已经计分的比赛不能再确认一次。
        store.send(.pointWon(.left))
        XCTAssertFalse(store.beginOpeningPlay(with: .initial))
    }
}
