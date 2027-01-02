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
    private func watchConfig(
        sport: ScoreCore.GameType,
        servingSide: String,
        court: BadmintonOpeningCourt?
    ) -> SportsSetupResult {
        SportsSetupResult(
            team1Name: "Red",
            team2Name: "Blue",
            isSingles: sport == .badminton || sport == .pingpong || sport == .pickleball,
            team1Player1Name: names[0],
            team1Player2Name: names[2],
            team2Player1Name: names[1],
            team2Player2Name: names[3],
            servingSide: servingSide,
            doublesOpeningCourt: court
        )
    }

    @MainActor
    func testWatchStartStateMatchesConfirmedCourtForAllDoublesSportsAndServingSides() {
        let cases: [(ScoreCore.GameType, RallyRuleSet)] = [
            (.badmintonDoubles, .badminton(maxSets: 3)),
            (.pingpongDoubles, .pingPong(maxSets: 5)),
            (.pickleballDoubles, .pickleball(maxSets: 3))
        ]
        for (sport, rules) in cases {
            for servingTeam0 in [true, false] {
                for redSwapped in [false, true] {
                    for blueSwapped in [false, true] {
                        for endsSwapped in [false, true] {
                            let court = BadmintonOpeningCourt(
                                redSwapped: redSwapped,
                                blueSwapped: blueSwapped,
                                endsSwapped: endsSwapped
                            )
                            let config = watchConfig(
                                sport: sport,
                                servingSide: servingTeam0 ? "left" : "right",
                                court: court
                            )
                            let state = SportsSetupWatchSessionLauncher.rallyInitialState(
                                config: config,
                                coreGameType: sport,
                                rules: rules,
                                openingServer: servingTeam0 ? .left : .right
                            )
                            let label = "\(sport.rawValue)/\(servingTeam0)/\(redSwapped)/\(blueSwapped)/\(endsSwapped)"
                            XCTAssertEqual(state.doubles?.playerNames, names, label)
                            XCTAssertEqual(state.leftName, "Red", label)
                            XCTAssertEqual(state.rightName, "Blue", label)
                            XCTAssertEqual(state.servingSide, servingTeam0 ? .left : .right, label)
                            XCTAssertEqual(state.sidesSwapped, endsSwapped, label)
                            XCTAssertEqual(state.leftPoints, 0, label)
                            XCTAssertEqual(state.rightPoints, 0, label)
                            XCTAssertEqual(state.leftSets, 0, label)
                            XCTAssertEqual(state.rightSets, 0, label)
                            XCTAssertFalse(state.finished, label)
                            XCTAssertEqual(state.currentSetReplay?.actions.count ?? 0, 0, label)
                            XCTAssertEqual(
                                state.doubles?.serverSlotIndex,
                                court.openingSlot(red: servingTeam0, sport: sport),
                                label
                            )
                            XCTAssertEqual(
                                state.doubles?.receiverSlotIndex,
                                court.openingSlot(red: !servingTeam0, sport: sport),
                                label
                            )
                            switch state.doubles?.rotation {
                            case .pingPong(let rotation):
                                XCTAssertEqual(rotation.confirmedOpeningOrder, true, label)
                            case .pickleball(let rotation):
                                XCTAssertEqual(rotation.team0PartnersSwapped, redSwapped, label)
                                XCTAssertEqual(rotation.team1PartnersSwapped, blueSwapped, label)
                            case .badminton(let rotation):
                                XCTAssertEqual(rotation.team0CourtOrderSwapped, redSwapped, label)
                                XCTAssertEqual(rotation.team1CourtOrderSwapped, blueSwapped, label)
                            default:
                                XCTFail("Missing doubles rotation for \(label)")
                            }
                            XCTAssertEqual(
                                state.currentSetReplay?.baselineSidesSwapped,
                                endsSwapped,
                                label
                            )
                            XCTAssertEqual(
                                state.currentSetReplay?.baselineDoubles,
                                state.doubles,
                                label
                            )
                        }
                    }
                }
            }
        }
    }

    @MainActor
    func testWatchStartRightTeamFirstWithSwapsAndEndSwapKeepsOriginalRoster() {
        let court = BadmintonOpeningCourt(redSwapped: true, blueSwapped: false, endsSwapped: true)
        let config = watchConfig(sport: .badmintonDoubles, servingSide: "right", court: court)
        let state = SportsSetupWatchSessionLauncher.rallyInitialState(
            config: config,
            coreGameType: .badmintonDoubles,
            rules: .badminton(maxSets: 3),
            openingServer: .right
        )
        XCTAssertEqual(state.doubles?.playerNames, names)
        XCTAssertEqual(state.servingSide, .right)
        XCTAssertTrue(state.sidesSwapped)
        XCTAssertEqual(state.doubles?.serverSlotIndex, 1)
        XCTAssertEqual(state.doubles?.receiverSlotIndex, 0)
        XCTAssertEqual(state.currentSetReplay?.actions.count ?? 0, 0)
        XCTAssertEqual(state.currentSetReplay?.baselineDoubles, state.doubles)
        XCTAssertEqual(state.currentSetReplay?.baselineSidesSwapped, true)
        XCTAssertEqual(state.leftPoints, 0)
        XCTAssertEqual(state.rightPoints, 0)
    }

    @MainActor
    func testWatchStartWithoutConfirmedCourtKeepsDefaultInitialState() {
        for (sport, rules) in [
            (ScoreCore.GameType.badmintonDoubles, RallyRuleSet.badminton(maxSets: 3)),
            (.pingpongDoubles, .pingPong(maxSets: 5)),
            (.pickleballDoubles, .pickleball(maxSets: 3))
        ] {
            let config = watchConfig(sport: sport, servingSide: "left", court: nil)
            let state = SportsSetupWatchSessionLauncher.rallyInitialState(
                config: config,
                coreGameType: sport,
                rules: rules,
                openingServer: .left
            )
            XCTAssertEqual(state.sidesSwapped, false, sport.rawValue)
            XCTAssertEqual(state.doubles?.playerNames, names, sport.rawValue)
            if case .pingPong(let rotation) = state.doubles?.rotation {
                XCTAssertNotEqual(rotation.confirmedOpeningOrder, true, sport.rawValue)
            }
        }
    }

    @MainActor
    func testWatchStartIgnoresConfirmedCourtForSinglesAndOtherSports() {
        let court = BadmintonOpeningCourt(redSwapped: true, blueSwapped: true, endsSwapped: true)
        let singlesConfig = SportsSetupResult(
            team1Name: "Red",
            team2Name: "Blue",
            isSingles: true,
            servingSide: "left",
            doublesOpeningCourt: court
        )
        let singles = SportsSetupWatchSessionLauncher.rallyInitialState(
            config: singlesConfig,
            coreGameType: .badminton,
            rules: .badminton(maxSets: 3),
            openingServer: .left
        )
        XCTAssertNil(singles.doubles)
        XCTAssertFalse(singles.sidesSwapped)

        let foosballConfig = watchConfig(sport: .foosballDoubles, servingSide: "left", court: court)
        let foosball = SportsSetupWatchSessionLauncher.rallyInitialState(
            config: foosballConfig,
            coreGameType: .foosballDoubles,
            rules: .foosball(maxSets: 3),
            openingServer: .left
        )
        XCTAssertEqual(foosball.doubles?.playerNames, names)
        XCTAssertFalse(foosball.sidesSwapped)
        XCTAssertEqual(foosball.doubles?.serverSlotIndex, 0)
        XCTAssertEqual(foosball.doubles?.receiverSlotIndex, 1)
    }

    @MainActor
    func testDoublesOpeningCourtRoundTripsThroughSetupResult() throws {
        let court = BadmintonOpeningCourt(redSwapped: true, blueSwapped: false, endsSwapped: true)
        let config = watchConfig(sport: .pingpongDoubles, servingSide: "right", court: court)
        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(SportsSetupResult.self, from: data)
        XCTAssertEqual(decoded.doublesOpeningCourt, court)
    }

    @MainActor
    func testWatchLinkedStoreStartsWithTheConfirmedCourtState() {
        let court = BadmintonOpeningCourt(redSwapped: true, blueSwapped: false, endsSwapped: true)
        let store = RallySessionStore(
            leftName: "Red",
            rightName: "Blue",
            gameType: .badmintonDoubles,
            rules: .badminton(maxSets: 3),
            participants: [
                .init(id: "left-top", name: names[0], role: "player"),
                .init(id: "left-bottom", name: names[2], role: "player"),
                .init(id: "right-top", name: names[1], role: "player"),
                .init(id: "right-bottom", name: names[3], role: "player")
            ],
            openingServer: .right,
            openingCourt: court,
            resumeRepository: temporaryRepository()
        )
        XCTAssertEqual(store.state.doubles?.playerNames, names)
        XCTAssertEqual(store.state.servingSide, .right)
        XCTAssertTrue(store.state.sidesSwapped)
        XCTAssertEqual(store.state.doubles?.serverSlotIndex, 1)
        XCTAssertEqual(store.state.doubles?.receiverSlotIndex, 0)
        XCTAssertEqual(store.state.leftPoints, 0)
        XCTAssertEqual(store.state.rightPoints, 0)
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

    func testGroupDoublesOpeningOnlyAppliesToGroupDoublesRacketSports() {
        XCTAssertEqual(GroupDoublesOpening.sport(for: .badminton, isSingles: false, inGroup: true), .badmintonDoubles)
        XCTAssertEqual(GroupDoublesOpening.sport(for: .pingpong, isSingles: false, inGroup: true), .pingpongDoubles)
        XCTAssertEqual(GroupDoublesOpening.sport(for: .pickleball, isSingles: false, inGroup: true), .pickleballDoubles)
        XCTAssertNil(GroupDoublesOpening.sport(for: .badminton, isSingles: true, inGroup: true))
        XCTAssertNil(GroupDoublesOpening.sport(for: .badminton, isSingles: false, inGroup: false))
        XCTAssertEqual(GroupDoublesOpening.sport(for: .tennis, isSingles: false, inGroup: true), .tennisDoubles)
        XCTAssertNil(GroupDoublesOpening.sport(for: .tennis, isSingles: true, inGroup: true))
        XCTAssertNil(GroupDoublesOpening.sport(for: .shuttlecock, isSingles: false, inGroup: true))
    }

    func testGroupDoublesOpeningSlotsFollowDialogOrderWithDefaultFallback() {
        // 小组席位为 A1、A2、B1、B2，弹窗槽位顺序为红 A、蓝 A、红 B、蓝 B。
        let defaults = ["Red A", "Red B", "Blue A", "Blue B"]
        XCTAssertEqual(
            GroupDoublesOpening.slotNames(seats: ["甲", "乙", "丙", "丁"], defaults: defaults),
            ["甲", "丙", "乙", "丁"]
        )
        XCTAssertEqual(
            GroupDoublesOpening.slotNames(seats: ["", "乙", "  ", "丁"], defaults: defaults),
            ["Red A", "Blue A", "乙", "丁"]
        )
        XCTAssertEqual(
            GroupDoublesOpening.slotNames(seats: ["甲"], defaults: defaults),
            ["甲", "Blue A", "Red B", "Blue B"]
        )
    }

    func testSetupOpeningCourtPolicyCoversAllQualifyingDoublesAndExcludesSinglesAndOtherSports() {
        // 需要首局在 Setup 确认站位的双打项目
        XCTAssertEqual(DoublesOpeningCourtPolicy.setupOpeningCourtSport(for: .badminton, isSingles: false), .badmintonDoubles)
        XCTAssertEqual(DoublesOpeningCourtPolicy.setupOpeningCourtSport(for: .pingpong, isSingles: false), .pingpongDoubles)
        XCTAssertEqual(DoublesOpeningCourtPolicy.setupOpeningCourtSport(for: .pickleball, isSingles: false), .pickleballDoubles)
        XCTAssertEqual(DoublesOpeningCourtPolicy.setupOpeningCourtSport(for: .tennis, isSingles: false), .tennisDoubles)
        XCTAssertEqual(DoublesOpeningCourtPolicy.setupOpeningCourtSport(for: .softTennis, isSingles: false), .tennisDoubles)
        XCTAssertEqual(DoublesOpeningCourtPolicy.setupOpeningCourtSport(for: .padel, isSingles: false), .tennisDoubles)
        XCTAssertEqual(DoublesOpeningCourtPolicy.setupOpeningCourtSport(for: .padel, isSingles: true), .tennisDoubles)

        // 单打路径一律不弹
        for sport: jifen.GameType in [.badminton, .pingpong, .pickleball, .tennis, .softTennis] {
            XCTAssertNil(DoublesOpeningCourtPolicy.setupOpeningCourtSport(for: sport, isSingles: true), sport.rawValue)
        }

        // 无需站位确认的其余双打/团体项目保持原样
        for sport: jifen.GameType in [.foosball, .shuttlecock, .beachVolleyball, .snooker, .eightBall, .archery, .basketball, .volleyball] {
            XCTAssertNil(DoublesOpeningCourtPolicy.setupOpeningCourtSport(for: sport, isSingles: false), sport.rawValue)
        }

        // 小组双打路径
        XCTAssertEqual(DoublesOpeningCourtPolicy.setupOpeningCourtSport(for: .badminton, isSingles: false, inGroup: true), .badmintonDoubles)
        XCTAssertEqual(DoublesOpeningCourtPolicy.setupOpeningCourtSport(for: .pingpong, isSingles: false, inGroup: true), .pingpongDoubles)
        XCTAssertEqual(DoublesOpeningCourtPolicy.setupOpeningCourtSport(for: .pickleball, isSingles: false, inGroup: true), .pickleballDoubles)
        XCTAssertEqual(DoublesOpeningCourtPolicy.setupOpeningCourtSport(for: .tennis, isSingles: false, inGroup: true), .tennisDoubles)
        XCTAssertNil(DoublesOpeningCourtPolicy.setupOpeningCourtSport(for: .badminton, isSingles: true, inGroup: true))
        XCTAssertNil(DoublesOpeningCourtPolicy.setupOpeningCourtSport(for: .shuttlecock, isSingles: false, inGroup: true))
    }

    func testInBoardSetOneOpeningCourtSkipsWhenConfirmedInSetupAndKeepsFallback() {
        let confirmed = BadmintonOpeningCourt(redSwapped: true, blueSwapped: false, endsSwapped: true)
        for sport: ScoreCore.GameType in [.badmintonDoubles, .pingpongDoubles, .pickleballDoubles] {
            // Setup 已确认首局站位 → 进计分板不再重复弹窗
            XCTAssertFalse(
                DoublesOpeningCourtPolicy.requiresInBoardSetOneOpeningCourt(
                    gameType: sport,
                    collaborative: false,
                    resuming: false,
                    watchLinked: false,
                    confirmedOpeningCourt: confirmed
                ),
                sport.rawValue
            )
            // 未经 Setup 确认的本机新赛仍保留板内回退
            XCTAssertTrue(
                DoublesOpeningCourtPolicy.requiresInBoardSetOneOpeningCourt(
                    gameType: sport,
                    collaborative: false,
                    resuming: false,
                    watchLinked: false,
                    confirmedOpeningCourt: nil
                ),
                sport.rawValue
            )
            // 协同、续局、手表联动都不在板内弹首局确认
            XCTAssertFalse(DoublesOpeningCourtPolicy.requiresInBoardSetOneOpeningCourt(gameType: sport, collaborative: true, resuming: false, watchLinked: false, confirmedOpeningCourt: nil))
            XCTAssertFalse(DoublesOpeningCourtPolicy.requiresInBoardSetOneOpeningCourt(gameType: sport, collaborative: false, resuming: true, watchLinked: false, confirmedOpeningCourt: nil))
            XCTAssertFalse(DoublesOpeningCourtPolicy.requiresInBoardSetOneOpeningCourt(gameType: sport, collaborative: false, resuming: false, watchLinked: true, confirmedOpeningCourt: nil))
        }
        // 单打与其他双打项目不弹
        for sport: ScoreCore.GameType in [.badminton, .pingpong, .pickleball, .foosballDoubles] {
            XCTAssertFalse(DoublesOpeningCourtPolicy.requiresInBoardSetOneOpeningCourt(gameType: sport, collaborative: false, resuming: false, watchLinked: false, confirmedOpeningCourt: nil))
        }
    }

    @MainActor
    func testSetupConfirmedPingPongDoublesPreservesUndoAndTriggersSetTwoConfirmation() {
        let confirmed = BadmintonOpeningCourt(redSwapped: true, blueSwapped: false, endsSwapped: true)
        let store = RallySessionStore(
            leftName: "Red",
            rightName: "Blue",
            gameType: .pingpongDoubles,
            rules: .pingPong(maxSets: 5),
            participants: [
                .init(id: "left-top", name: names[0], role: "player"),
                .init(id: "left-bottom", name: names[2], role: "player"),
                .init(id: "right-top", name: names[1], role: "player"),
                .init(id: "right-bottom", name: names[3], role: "player")
            ],
            openingServer: .left,
            openingCourt: confirmed,
            resumeRepository: temporaryRepository()
        )
        XCTAssertTrue(store.state.sidesSwapped)
        XCTAssertEqual(store.state.doubles?.serverSlotIndex, 2)
        XCTAssertEqual(store.state.doubles?.receiverSlotIndex, 1)
        if case .pingPong(let rotation) = store.state.doubles?.rotation {
            XCTAssertEqual(rotation.confirmedOpeningOrder, true)
            XCTAssertNil(rotation.pendingGameOpening)
        } else {
            XCTFail("Missing pingpong doubles rotation")
        }

        // 首分后撤销仍保留已确认的首局站位基线
        store.send(.pointWon(.left))
        XCTAssertEqual(store.state.leftPoints, 1)
        let undoExpectation = expectation(description: "undo first point")
        store.undo { success in
            XCTAssertTrue(success)
            undoExpectation.fulfill()
        }
        wait(for: [undoExpectation], timeout: 2.0)
        XCTAssertEqual(store.state.leftPoints, 0)
        XCTAssertTrue(store.state.sidesSwapped)
        XCTAssertEqual(store.state.doubles?.serverSlotIndex, 2)
        XCTAssertEqual(store.state.doubles?.receiverSlotIndex, 1)

        // 打完第一局后，第二局进入 0:0 仍触发计分板横屏局间站位确认
        for _ in 0..<11 {
            store.send(.pointWon(.left))
        }
        XCTAssertEqual(store.state.currentSet, 2)
        if case .pingPong(let nextRotation) = store.state.doubles?.rotation {
            XCTAssertEqual(nextRotation.confirmedOpeningOrder, true)
            XCTAssertNotNil(nextRotation.pendingGameOpening)
        } else {
            XCTFail("Missing set 2 pingpong doubles rotation")
        }
    }

    @MainActor
    func testCoScoreS1CheckpointFactoryAppliesConfirmedOpeningCourtForDoubles() {
        let confirmed = BadmintonOpeningCourt(redSwapped: true, blueSwapped: false, endsSwapped: true)
        let setup = SportsSetupResult(
            team1Name: "Red",
            team2Name: "Blue",
            isSingles: false,
            team1Player1Name: names[0],
            team1Player2Name: names[2],
            team2Player1Name: names[1],
            team2Player2Name: names[3],
            servingSide: "left",
            doublesOpeningCourt: confirmed
        )
        let checkpoint = CoScoreS1CheckpointFactory.rally(from: setup, gameType: .badmintonDoubles, now: 1_000)
        guard case .rally(let state) = checkpoint?.payload else {
            return XCTFail("Expected rally checkpoint")
        }
        XCTAssertTrue(state.sidesSwapped)
        XCTAssertEqual(state.doubles?.serverSlotIndex, 0)
        XCTAssertEqual(state.doubles?.receiverSlotIndex, 1)
        XCTAssertEqual(state.doubles?.playerNames, names)
    }

    func testLongNameLeftServeSwapTeamAMovesLongNameToServerSlot() {
        let playerNames = ["Alexandra Tournament Partner", "蓝A", "红B", "蓝B"]
        let initial = BadmintonOpeningCourt.initial
        XCTAssertEqual(playerNames[initial.openingSlot(red: true, sport: .badmintonDoubles)], "红B")
        let swapped = initial.swappedPlayers(screenLeft: true)
        XCTAssertEqual(
            playerNames[swapped.openingSlot(red: true, sport: .badmintonDoubles)],
            "Alexandra Tournament Partner"
        )
    }
}
