import XCTest
import RecordCore
import PersistenceCore
@testable import jifen

@MainActor final class GroupContractTests: XCTestCase {
    func testGroupRuleFormatNamesAcrossSupportedSports() throws {
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        let values = try LocalizationTestSupport.valuesByKey(
            relativePath: "jifen/Resources/\(language).lproj/Localizable.strings")
        let numbers = NumberFormatter()
        numbers.locale = Locale(identifier: language)
        numbers.numberStyle = language.hasPrefix("zh") ? .spellOut : .decimal
        for sport in GroupSport.racketSports {
            var value = rules(); value.sport = sport
            for sets in [1, 3, 5, 7, 11] {
                value.maxSets = sets
                let title: String
                if sets == 1 {
                    title = try XCTUnwrap(values[sport == .tennis ? "tennis_set_option_best_of_1" : "pingpong_set_option_best_of_1"])
                } else {
                    let template = try XCTUnwrap(values[sport == .tennis ? "group_best_of_tennis_format" : "group_best_of_format"])
                    let total = try XCTUnwrap(numbers.string(from: NSNumber(value: sets)))
                    let wins = language.hasPrefix("zh") && sets == 3
                        ? (language.contains("Hant") ? "兩" : "两")
                        : try XCTUnwrap(numbers.string(from: NSNumber(value: sets / 2 + 1)))
                    title = String(format: template, total, wins)
                }
                XCTAssertEqual(value.formatTitle, title, "\(language), \(sport.rawValue), \(sets)")
            }
            value.maxSets = 4; value.matchCompletionMode = "play_all"
            let template = try XCTUnwrap(values[sport == .tennis ? "record_format_sets_play_all_tennis" : "record_format_sets_play_all"])
            XCTAssertEqual(value.formatTitle, String(format: template, 4), "\(language), \(sport.rawValue)")
        }
    }

    func testChineseGroupRuleFormatResourcesKeepReviewedNames() throws {
        for language in ["zh-Hans", "zh-Hant"] {
            let values = try LocalizationTestSupport.valuesByKey(
                relativePath: "jifen/Resources/\(language).lproj/Localizable.strings")
            let two = language == "zh-Hant" ? "兩" : "两"
            let playAll = language == "zh-Hant" ? "打滿" : "打满"
            for sport in GroupSport.racketSports {
                let unit = sport == .tennis ? "盘" : "局"
                let localizedUnit = language == "zh-Hant" && sport == .tennis ? "盤" : unit
                let singleKey = sport == .tennis ? "tennis_set_option_best_of_1" : "pingpong_set_option_best_of_1"
                XCTAssertEqual(values[singleKey], "一" + localizedUnit + "制", language)
                let bestOf = try XCTUnwrap(values[sport == .tennis ? "group_best_of_tennis_format" : "group_best_of_format"])
                for (total, wins, title) in [("三", two, "三" + localizedUnit + two + "胜"),
                                             ("五", "三", "五" + localizedUnit + "三胜"),
                                             ("七", "四", "七" + localizedUnit + "四胜"),
                                             ("十一", "六", "十一" + localizedUnit + "六胜")] {
                    XCTAssertEqual(String(format: bestOf, total, wins),
                                   language == "zh-Hant" ? title.replacingOccurrences(of: "胜", with: "勝") : title,
                                   "\(language), \(sport.rawValue)")
                }
                let all = try XCTUnwrap(values[sport == .tennis ? "record_format_sets_play_all_tennis" : "record_format_sets_play_all"])
                XCTAssertEqual(String(format: all, 4), playAll + "4" + localizedUnit, language)
            }
        }
    }

    func testTableTennisDefaultsToBestOfFiveAndNeedsThreeWins() {
        let rules = GroupMatchRules(sport: .tableTennis, setup: SportsSetupResult(team1Name: "A", team2Name: "B"))
        XCTAssertEqual(rules.maxSets, 5)
        XCTAssertEqual(rules.matchCompletionMode, "best_of")
        XCTAssertFalse(rules.validResult(.init(a: 2, b: 0), sets: nil))
        XCTAssertTrue(rules.validResult(.init(a: 3, b: 2), sets: nil))
    }

    func testInvitationDomainSelectionUsesRegion() {
        XCTAssertEqual(GroupInvitationLink.joinURL(groupNo: "72856000", regionCode: "CN")?.absoluteString, "https://jifenqi.com/groups/join?groupNo=72856000")
        for region in ["US", "JP", "HK", "TW", "", nil] {
            XCTAssertEqual(GroupInvitationLink.joinURL(groupNo: "72856000", regionCode: region, localization: "en")?.host, "iscoreboard.live")
        }
        XCTAssertNil(GroupInvitationLink.joinURL(groupNo: "123&admin=true", regionCode: "CN"))
    }

    func testInvitationAcceptsBothDomains() throws {
        for base in ["https://jifenqi.com/groups/join", "https://iscoreboard.live/groups/join",
                     "https://www.jifenqi.com/groups/join", "https://api.jifenqi.com/groups/join", "jifenqi://groups/join"] {
            for number in ["123456", "1234567", "72856000"] {
                let link = "\(base)?groupNo=\(number)"
                XCTAssertEqual(GroupInvitationLink.groupNumber(from: try XCTUnwrap(URL(string: link))), number)
                XCTAssertEqual(GroupQRPayload.parse(link), number)
            }
        }
        XCTAssertEqual(GroupInvitationLink.groupNumber(from: try XCTUnwrap(URL(string: "https://jifenqi.com/groups/join/?groupNo=72856000&utm_source=share"))), "72856000")
        XCTAssertNotEqual(GroupInvitation(groupNo: "72856000").id, GroupInvitation(groupNo: "72856000").id)
    }

    func testScannedInvitationKeepsTheJoinPreviewInsteadOfTheDirectEntry() {
        XCTAssertTrue(GroupInvitationLink.usesInvitationLinkEntry(number: "72856000", fromScan: false))
        XCTAssertFalse(GroupInvitationLink.usesInvitationLinkEntry(number: "72856000", fromScan: true))
        XCTAssertFalse(GroupInvitationLink.usesInvitationLinkEntry(number: "72856", fromScan: false))
    }

    func testInvitationRejectsUntrustedAndAmbiguousLinks() throws {
        let links = [
            "jifen://groups/join?groupNo=72856000",
            "https://jifenqi.com.evil.test/groups/join?groupNo=72856000",
            "https://jifenqi.com@evil.test/groups/join?groupNo=72856000",
            "https://user@jifenqi.com/groups/join?groupNo=72856000",
            "https://jifenqi.com:8443/groups/join?groupNo=72856000",
            "http://jifenqi.com/groups/join?groupNo=72856000",
            "https://iscoreboard.life/groups/join?groupNo=72856000",
            "https://jifenqi.com/groups/join/other?groupNo=72856000",
            "https://jifenqi.com/groups/join?groupNo=72856000&groupNo=123456",
            "https://jifenqi.com/groups/join?groupNo=",
            "https://jifenqi.com/groups/join?groupNo=012345",
            "jifen://groups/join?groupNo=12345",
            "jifen://groups/join?groupNo=123456789",
            "jifen://groups/join?groupNo=%E4%B8%80%E4%BA%8C%E4%B8%89%E5%9B%9B%E4%BA%94%E5%85%AD",
        ]
        for link in links {
            XCTAssertNil(GroupInvitationLink.groupNumber(from: try XCTUnwrap(URL(string: link))), link)
        }
    }

    private func rules(_ mode: String = "best_of", sets: Int = 3) -> GroupMatchRules {
        .init(sport: .badminton, maxSets: sets, matchCompletionMode: mode, pointsToWinSet: 21, pointCap: 30, winByTwo: true, useRallyScoring: false, gamesPerSet: 6, tieBreakPoints: 7, setScoringMode: "regular", usesNoAdScoring: false)
    }
    func testForfeitsUploadAwardedScoreWithoutInventingSets() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = GroupLocalPersistence(root: root)
        for (game, code, mode, sets, expected) in [
            (jifen.GameType.badminton, "bd_disqualify", "best_of", 3, 2),
            (.pingpong, "forfeit", "play_all", 4, 3),
            (.pingpong, "tt_forfeit", "best_of", 5, 3)
        ] {
            var rule = rules(mode, sets: sets)
            if game == .pingpong {
                rule.sport = .tableTennis
                rule.pointCap = nil
                rule.pointsToWinSet = 11
            }
            let context = GroupMatchContext(accountID: "qa", groupID: "group", groupName: "team",
                clientSessionID: code, format: .doubles, rules: rule, participants: [])
            try persistence.saveContext(context, sessionID: code)
            let original = ScoreboardRecord(id: code, gameType: game, startTime: Date(), endTime: Date(),
                team1Name: "A", team2Name: "B", team1FinalScore: 8, team2FinalScore: 5,
                team1SetScore: 1, team2SetScore: game == .badminton ? expected : 0, winner: "right",
                detailedActions: [.init(type: .foul, team: .team1, operationCode: code), .init(type: .matchFinished)],
                setResults: [.init(number: 1, scores: [rule.pointsToWinSet, 6], winner: .team1)], totalScoreChanges: 2)
            let record = persistence.annotate(original)
            try persistence.enqueue(record)
            let upload = try XCTUnwrap(persistence.uploads(accountID: "qa").first { $0.id == code })
            XCTAssertNil(upload.failure)
            XCTAssertEqual(upload.body.setScore.a, 1)
            XCTAssertEqual(upload.body.setScore.b, expected)
            XCTAssertNil(upload.body.sets)
            XCTAssertTrue(rule.validResult(upload.body.setScore, sets: upload.body.sets))
            XCTAssertEqual(record.setResults?.count, 1)
        }
    }

    func testActivityCancelOnlyBeforeLaunch() {
        var activity = GroupActivity(id: "a", groupId: "g", title: "match", startsAt: 1, place: "", capacity: 4, note: "", format: .doubles, status: "recruiting", creatorMemberId: "owner", registeredMemberIds: [], gameId: "", createdAt: 1, revision: 1)
        XCTAssertTrue(activity.canCancel)
        activity.gameId = "game"; XCTAssertFalse(activity.canCancel)
        activity.gameId = ""
        for status in ["in_progress", "completed", "cancelled"] { activity.status = status; XCTAssertFalse(activity.canCancel) }
    }
    func testLineupClosesAtSignupDeadlineOrDirectStart() {
        var activity = GroupActivity(id: "a", groupId: "g", title: "match", startsAt: 2000, place: "", capacity: 4, note: "", format: .doubles, status: "recruiting", creatorMemberId: "owner", registeredMemberIds: [], gameId: "", createdAt: 1, revision: 1)
        activity.matchMode = "multi"
        activity.registrationClosesAt = 1500
        XCTAssertTrue(activity.canArrange(at: 1499))
        XCTAssertFalse(activity.canArrange(at: 1500))
        XCTAssertFalse(activity.isHistorical(at: 1500))
        activity.activityType = "direct"
        XCTAssertTrue(activity.canArrange(at: 1999))
        XCTAssertFalse(activity.canArrange(at: 2000))
        XCTAssertTrue(activity.isHistorical(at: 2000))
        activity.status = "in_progress"
        XCTAssertFalse(activity.isHistorical(at: 2000))

        var lineup = GroupActivityLineup(activityId: "a", matchMode: "multi", sessionMinutes: 30,
                                         revision: 1, canManage: true, sessions: [])
        XCTAssertTrue(activity.canArrange(at: 2000, lineup: lineup))
        lineup.sessions = [GroupActivitySession(id: "s", activityId: "a", groupId: "g", orderNo: 1,
                                               court: "", startsAt: 2000, endsAt: 3000, format: .doubles,
                                               status: "scheduled", seats: [], needsLineup: true)]
        XCTAssertTrue(activity.canArrange(at: 2000, lineup: lineup))
        lineup.sessions[0].isFrozen = true
        XCTAssertFalse(activity.canArrange(at: 2000, lineup: lineup))
        lineup.sessions[0].isFrozen = false
        lineup.sessions[0].needsLineup = false
        XCTAssertFalse(activity.canArrange(at: 2000, lineup: lineup))
        XCTAssertTrue(activity.canArrange(at: 2000, lineup: lineup, sessionID: "s"))
        XCTAssertFalse(activity.canArrange(at: 2000, lineup: lineup, sessionID: "missing"))
        lineup.sessions[0].frozenGameId = "old-game"
        XCTAssertFalse(activity.canArrange(at: 2000, lineup: lineup, sessionID: "s"))
        lineup.sessions[0].frozenGameId = nil
        for status in ["completed", "cancelled"] {
            activity.status = status
            XCTAssertFalse(activity.canArrange(at: 1499, lineup: lineup, sessionID: "s"))
        }
    }

    func testSharedRulesFixtures() throws {
        struct Fixture: Decodable { var name: String; var rules: GroupMatchRules; var setScore: GroupScore; var sets: [GroupScore]?; var valid: Bool }
        // fixture 放在 jifenTests/Fixtures 下：它是测试数据，不再随 app target 打进正式包。
        let url = try LocalizationTestSupport.requireHostPath(
            URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("Fixtures/rules-v1.json")
        )
        let fixtures = try JSONDecoder().decode([Fixture].self, from: Data(contentsOf: url))
        XCTAssertEqual(fixtures.count, 17)
        for fixture in fixtures { XCTAssertEqual(fixture.rules.validResult(fixture.setScore, sets: fixture.sets), fixture.valid, fixture.name) }
    }
    func testNoCapEncodesExplicitNullAndQRCompatibility() throws {
        var r = rules(); r.pointCap = nil
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(r)) as? [String: Any])
        XCTAssertTrue(json["pointCap"] is NSNull)
        XCTAssertEqual(GroupQRPayload.parse(GroupQRPayload.encode("12345678")), "12345678")
        XCTAssertEqual(GroupQRPayload.parse(" 12345678 "), "12345678")
        for raw in ["02345678", "123", "{\"type\":\"JIFEN_GROUP\",\"v\":2,\"groupNo\":\"12345678\"}", "{\"type\":\"AUTH_QR_LOGIN\",\"v\":1,\"groupNo\":\"12345678\"}"] { XCTAssertNil(GroupQRPayload.parse(raw)) }
    }
    func testDurableAssociationQueueIsolationAndWhitelist() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = GroupLocalPersistence(root: root)
        let context = GroupMatchContext(accountID: "account-a", groupID: "g", groupName: "friends", gameID: nil, clientSessionID: "client-stable", format: .singles, rules: rules("play_all", sets: 2), participants: [.init(memberId: "a", side: "A", seat: 0, displayName: "A"), .init(memberId: "b", side: "B", seat: 0, displayName: "B")])
        try persistence.saveContext(context, sessionID: "stable-session")
        var record = ScoreboardRecord(id: "stable-session", gameType: .badminton, startTime: Date(), endTime: Date(), duration: 10, team1Name: "A", team2Name: "B", team1FinalScore: 1, team2FinalScore: 1, team1SetScore: 1, team2SetScore: 1, winner: nil, totalScoreChanges: 42, extraData: ["privateValue": AnyCodable("secret")], stateSnapshot: Data("secret-snapshot".utf8), note: "private-note", status: .draft)
        record = persistence.annotate(record)
        try persistence.enqueue(record)
        XCTAssertTrue(persistence.uploads(accountID: "account-a").isEmpty)
        record.status = .finished
        try persistence.enqueue(record); try persistence.enqueue(record)
        let restarted = GroupLocalPersistence(root: root)
        XCTAssertEqual(restarted.context(sessionID: "stable-session")?.participants, context.participants)
        XCTAssertEqual(restarted.uploads(accountID: "account-a").count, 1)
        XCTAssertTrue(restarted.uploads(accountID: "account-b").isEmpty)
        let upload = try XCTUnwrap(restarted.uploads(accountID: "account-a").first)
        XCTAssertNil(upload.failure); XCTAssertNil(upload.body.gameId)
        let body = String(decoding: try JSONEncoder().encode(upload.body), as: UTF8.self)
        XCTAssertFalse(body.contains("secret")); XCTAssertFalse(body.contains("private-note")); XCTAssertFalse(body.contains("stateSnapshot"))
        try restarted.markUploaded(upload.id, accountID: "account-a")
        restarted.repairOutbox(from: [record])
        XCTAssertTrue(restarted.uploads(accountID: "account-a").isEmpty)
        let old = ScoreboardRecord(id: "old-personal", gameType: .badminton, startTime: Date(), team1Name: "A", team2Name: "B", team1FinalScore: 2, team2FinalScore: 0, totalScoreChanges: 1)
        XCTAssertNil(try JSONDecoder().decode(ScoreboardRecord.self, from: JSONEncoder().encode(old)).groupMatchContext)
    }
    func testTennisTiebreakOnlyUsesPointDetailsAndSetWinner() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let p = GroupLocalPersistence(root: root)
        var r = rules(); r.sport = .tennis; r.maxSets = 1; r.pointCap = nil; r.setScoringMode = "tiebreak_only"; r.tieBreakPoints = 10
        let c = GroupMatchContext(accountID: "a",groupID: "g",groupName: "g",gameID: nil,clientSessionID: "s",format: .singles,rules: r,participants: [.init(memberId: "a",side: "A",seat: 0),.init(memberId: "b",side: "B",seat: 0)])
        try p.saveContext(c, sessionID: "t")
        let record = p.annotate(ScoreboardRecord(id: "t",gameType: .tennis,startTime: Date(),endTime: Date(),team1Name: "A",team2Name: "B",team1FinalScore: 10,team2FinalScore: 8,totalScoreChanges: 30))
        try p.enqueue(record)
        let upload = try XCTUnwrap(p.uploads(accountID: "a").first)
        XCTAssertEqual(upload.body.setScore,.init(a: 1,b: 0)); XCTAssertEqual(upload.body.sets,[.init(a: 10,b: 8)]); XCTAssertNil(upload.failure)
        p.deleteAccountData(accountID: "a"); p.repairOutbox(from: [record]); XCTAssertTrue(p.uploads(accountID: "a").isEmpty)
    }
    func testInitialResumePersistsFrozenSeatsBeforeFirstScore() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("group-booking-identity-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let identity = ParticipantIdentityStore(fileURL: root.appendingPathComponent("identity.json"), currentAccountID: { "group-unit" })
        try identity.beginAccount("group-unit")
        try identity.migrateLegacyIfNeeded(scoreIDs: [], timerIDs: [])
        let context = GroupMatchContext(accountID: "group-unit", groupID: "g", groupName: "group", gameID: nil, clientSessionID: UUID().uuidString, format: .doubles, rules: rules(), participants: [.init(memberId: "a", side: "A", seat: 0), .init(memberId: "b", side: "A", seat: 1), .init(memberId: "c", side: "B", seat: 0), .init(memberId: "d", side: "B", seat: 1)])
        var setup = SportsSetupResult(team1Name: "A / B", team2Name: "C / D"); setup.isSingles = false; setup.maxSets = 3
        let result = await BookingStartPersistence.persist(.init(bookingId: "", gameType: .badminton, setup: setup),
            groupContext: context, identity: identity, currentSessionAccountID: { "group-unit" })
        let id = try XCTUnwrap(result)
        XCTAssertTrue(identity.canRead(recordKey: id))
        XCTAssertTrue(identity.selections(for: id).isEmpty)
        XCTAssertEqual(GroupLocalPersistence.shared.context(sessionID: id)?.participants, context.participants)
        let uuid = try XCTUnwrap(UUID(uuidString: id))
        let restored = try XCTUnwrap(RallySessionStore(restoring: uuid))
        restored.send(.exchangeSides)
        XCTAssertEqual(GroupLocalPersistence.shared.context(sessionID: id)?.participants, context.participants)
        _ = try await AbandonedResumeSessionCoordinator().abandon(sessionID: uuid)
    }
    func testTrainingLineupAllowsAdjacentMatchesAndSeparateParallelCourts() {
        let date = Date(timeIntervalSince1970: 1_000_000)
        var a = GroupTrainingDraftSession(startsAt: date, court: "1", format: .singles, memberIDs: ["a", "", "b", ""])
        var b = GroupTrainingDraftSession(startsAt: date.addingTimeInterval(30 * 60), court: "1", format: .singles, memberIDs: ["a", "", "b", ""])
        XCTAssertNil(GroupTrainingValidation.lineupIssue([a, b], minutes: 0))
        b.startsAt = date; b.court = "2"; b.memberIDs = ["c", "", "d", ""]
        XCTAssertNil(GroupTrainingValidation.lineupIssue([a, b], minutes: 30))
        b.memberIDs[0] = "a"
        XCTAssertNotNil(GroupTrainingValidation.lineupIssue([a, b], minutes: 30))
        b.memberIDs[0] = "c"; b.court = "  "
        XCTAssertNotNil(GroupTrainingValidation.lineupIssue([a, b], minutes: 30))
        a.startsAt = date.addingTimeInterval(1)
        XCTAssertNotNil(GroupTrainingValidation.lineupIssue([a, b], minutes: 30))
    }
    func testTrainingPlanWithResultsOmitsImmutableLineupFromPatch() throws {
        let patch = GroupTrainingPlanPatch(place: "Court", note: "Update", minutes: 90, sessions: [], hasResults: true)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(patch)) as? [String: Any])
        XCTAssertNil(json["sessions"]); XCTAssertNil(json["sessionMinutes"])
        XCTAssertEqual(json["place"] as? String, "Court")
        let editable = GroupTrainingPlanPatch(place: "Court", note: "Update", minutes: 90, sessions: [], hasResults: false)
        let editJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(editable)) as? [String: Any])
        XCTAssertNotNil(editJSON["sessions"]); XCTAssertEqual(editJSON["sessionMinutes"] as? Int, 90)
    }
    func testTrainingPreviewDecodesGroupType() throws {
        let preview = try JSONDecoder().decode(GroupPreview.self, from: Data("""
        {"groupNo":"123456","name":"Training","sport":"badminton","availability":"available","groupType":"coaching"}
        """.utf8))
        XCTAssertEqual(preview.groupType, "coaching")
        XCTAssertEqual(preview.sport, .badminton)
    }

}

@MainActor final class GroupRegistrationDraftTests: XCTestCase {
    private enum FixtureFailure: Error { case injected }

    func testReplacementAtCapacityCancelsBeforeRegistering() async throws {
        var confirmed: Set<String> = ["account", "old"]
        let plan = GroupRegistrationPlan(baseline: confirmed, desired: ["account", "new"], managedIDs: ["old", "new"], capacity: 2)
        var calls: [GroupRegistrationPlan.Change] = []
        try await plan.apply(authorize: { }, write: { change in
            calls.append(change)
            if change.registered { confirmed.insert(change.memberID) } else { confirmed.remove(change.memberID) }
            XCTAssertLessThanOrEqual(confirmed.count, 2)
        }, confirmed: { _ in })
        XCTAssertEqual(calls, [.init(memberID: "old", registered: false), .init(memberID: "new", registered: true)])
        XCTAssertEqual(confirmed, ["account", "new"])
    }

    func testFirstFailureRetainsSuccessesAndOnlyRetriesOutstandingChanges() async throws {
        var baseline: Set<String> = ["account", "old"]
        let desired: Set<String> = ["account", "a", "b"]
        let managed: Set<String> = ["old", "a", "b"]
        let plan = GroupRegistrationPlan(baseline: baseline, desired: desired, managedIDs: managed, capacity: 3)
        var calls: [String] = []
        do {
            try await plan.apply(authorize: { }, write: { change in
                calls.append(change.memberID)
                if change.memberID == "b" { throw FixtureFailure.injected }
            }, confirmed: { change in
                if change.registered { baseline.insert(change.memberID) } else { baseline.remove(change.memberID) }
            })
            XCTFail("Expected the last registration to fail")
        } catch { XCTAssertTrue(error is FixtureFailure) }
        XCTAssertEqual(calls, ["old", "a", "b"])
        XCTAssertEqual(baseline, ["account", "a"])
        let retry = GroupRegistrationPlan(baseline: baseline, desired: desired, managedIDs: managed, capacity: 3)
        XCTAssertEqual(retry.changes, [.init(memberID: "b", registered: true)])
        try await retry.apply(authorize: { }, write: { change in
            XCTAssertEqual(change.memberID, "b")
        }, confirmed: { change in baseline.insert(change.memberID) })
        XCTAssertEqual(baseline, desired)
    }

    func testFailedCancellationStopsBeforeAllAdditions() async {
        let plan = GroupRegistrationPlan(baseline: ["account", "old"], desired: ["account", "a", "b"], managedIDs: ["old", "a", "b"], capacity: 3)
        var calls: [String] = []
        var confirmations = 0
        do {
            try await plan.apply(authorize: { }, write: { change in calls.append(change.memberID); throw FixtureFailure.injected }, confirmed: { _ in confirmations += 1 })
            XCTFail("Expected cancellation failure")
        } catch { XCTAssertTrue(error is FixtureFailure) }
        XCTAssertEqual(calls, ["old"])
        XCTAssertEqual(confirmations, 0)
    }

    func testScopeAndCapacityRejectUnsafeWrites() async {
        let normal = GroupRegistrationPlan(baseline: ["account", "old"], desired: ["new"], managedIDs: ["old", "new"], capacity: 2)
        XCTAssertEqual(normal.projectedCount, 2)
        XCTAssertFalse(normal.changes.contains { $0.memberID == "account" })
        let full = GroupRegistrationPlan(baseline: ["account"], desired: ["account", "a", "b"], managedIDs: ["a", "b"], capacity: 2)
        var writes = 0
        do {
            try await full.apply(authorize: { }, write: { _ in writes += 1 }, confirmed: { _ in })
            XCTFail("Expected capacity failure")
        } catch { XCTAssertTrue(error is GroupRegistrationFailure) }
        XCTAssertEqual(writes, 0)
        do {
            try await normal.apply(authorize: { throw FixtureFailure.injected }, write: { _ in writes += 1 }, confirmed: { _ in })
            XCTFail("Expected identity/role boundary failure")
        } catch { XCTAssertTrue(error is FixtureFailure) }
        XCTAssertEqual(writes, 0)
    }
}

extension GroupContractTests {
    func testUTF16TextLimitsRejectSupplementaryCharactersAtServerBoundary() {
        for maximum in [16, 80, 100, 200, 300, 500] {
            for unit in ["😀", "𠀀", "e\u{301}", "👨‍👩‍👧‍👦"] {
                let value = String(repeating: unit, count: maximum / unit.utf16.count)
                XCTAssertTrue(GroupInputValidation.validText(value, maximum: maximum))
                XCTAssertFalse(GroupInputValidation.validText(value + unit, maximum: maximum))
            }
        }
        XCTAssertTrue(GroupInputValidation.validName(String(repeating: "😀", count: 24)))
        XCTAssertTrue(GroupActivityPolicy.validText(title: String(repeating: "😀", count: 40), place: ""))
        XCTAssertTrue(GroupActivityPolicy.validCancellationReason(String(repeating: "😀", count: 150)))
        XCTAssertFalse(GroupActivityPolicy.validCancellationReason(String(repeating: "😀", count: 151)))
    }

    func testUTF16TruncationPreservesGraphemesAtAndBeyondLimit() {
        for unit in ["😀", "𠀀", "e\u{301}", "👨‍👩‍👧‍👦"] {
            for maximum in [0, 1, 2, 100, 200, 300, 500] {
                let input = String(repeating: "a", count: maximum) + unit
                XCTAssertEqual(GroupInputValidation.limitedText(input, maximum: maximum), String(repeating: "a", count: maximum))
                XCTAssertEqual(GroupInputValidation.limitedText(unit, maximum: unit.utf16.count), unit)
                XCTAssertEqual(GroupInputValidation.limitedText(unit, maximum: unit.utf16.count - 1), "")
            }
        }
    }

    func testCapabilitiesNumberRangeDecodesAndFlowsThroughEveryInvitationFormat() throws {
        let json = Data("""
        {"groupNoLength":9,"groupNoMinLength":6,"groupNoMaxLength":9,"nameMin":2,"nameMax":24,
         "descriptionMax":200,"memberLimitDefault":30,"memberLimitMax":50}
        """.utf8)
        var capabilities = try JSONDecoder().decode(GroupCapabilities.self, from: json)
        XCTAssertEqual(capabilities.groupNumberLengths, 6...9)
        for number in ["123456", "1234567", "12345678", "123456789"] {
            XCTAssertTrue(GroupInvitationLink.validNumber(number, capabilities: capabilities))
            let link = try XCTUnwrap(GroupInvitationLink.joinURL(groupNo: number, capabilities: capabilities))
            XCTAssertEqual(GroupInvitationLink.groupNumber(from: link, capabilities: capabilities), number)
            XCTAssertEqual(GroupQRPayload.parse(number, capabilities: capabilities), number)
            XCTAssertEqual(GroupQRPayload.parse(link.absoluteString, capabilities: capabilities), number)
            XCTAssertEqual(GroupQRPayload.parse("{\"type\":\"JIFEN_GROUP\",\"v\":1,\"groupNo\":\"\(number)\"}", capabilities: capabilities), number)
            XCTAssertEqual(GroupQRPayload.parse(GroupQRPayload.encode(number, capabilities: capabilities), capabilities: capabilities), number)
        }
        for number in ["012345678", "1234567890", "１２３４５６", "12345", ""] {
            XCTAssertFalse(GroupInvitationLink.validNumber(number, capabilities: capabilities))
        }
        capabilities.groupNoMinLength = 9; capabilities.groupNoMaxLength = 6
        XCTAssertEqual(capabilities.groupNumberLengths, 6...8)
        let legacy = try JSONDecoder().decode(GroupCapabilities.self, from: Data("""
        {"groupNoLength":8,"nameMin":2,"nameMax":24,"descriptionMax":200,"memberLimitDefault":30,"memberLimitMax":50}
        """.utf8))
        XCTAssertEqual(legacy.groupNumberLengths, 6...8)
        XCTAssertTrue(GroupInvitationLink.validNumber("123456", capabilities: legacy))
        XCTAssertFalse(GroupInvitationLink.validNumber("123456789", capabilities: legacy))
    }

    func testOnlySixAndEightDigitGroupNumbersAreSplitForDisplay() {
        XCTAssertEqual(GroupQRPayload.formatted("123456"), "123 456")
        XCTAssertEqual(GroupQRPayload.formatted("12345678"), "1234 5678")
        for number in ["", "123", "1234567", "123456789"] { XCTAssertEqual(GroupQRPayload.formatted(number), number) }
    }

    func testStatusMappingsNeverExposeUnknownWireValues() {
        XCTAssertEqual(GroupStatusText.report("pending"), groupText("report_status_pending", "Pending"))
        XCTAssertEqual(GroupStatusText.report("reviewing"), GroupStatusText.report("processing"))
        XCTAssertEqual(GroupStatusText.report("resolved"), groupText("report_status_resolved", "Resolved"))
        XCTAssertEqual(GroupStatusText.report("dismissed"), groupText("report_status_dismissed", "Dismissed"))
        XCTAssertEqual(GroupStatusText.group("dissolved"), groupText("dissolved", "Dissolved"))
        XCTAssertEqual(GroupStatusText.joinRequest("pending"), groupText("pending_approval", "Waiting for approval"))
        XCTAssertEqual(GroupStatusText.joinRequest("rejected"), groupText("reject", "Reject"))
        for label in [GroupStatusText.group("new_status"), GroupStatusText.activity("new_status"),
                      GroupStatusText.result("new_status"), GroupStatusText.report("new_status"),
                      GroupStatusText.trainingSession("new_status"), GroupStatusText.leaveNotice("new_status"),
                      GroupStatusText.joinRequest("new_status")] {
            XCTAssertEqual(label, NSLocalizedString("unknown", value: "Unknown", comment: ""))
        }
    }

    func testStatusLocalizationKeysExistInEveryShippedLocale() throws {
        let resources = try LocalizationTestSupport.requireHostPath(
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("jifen/Resources")
        )
        let locales = try FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil).filter { $0.pathExtension == "lproj" }
        XCTAssertEqual(locales.count, 47)
        let keys = ["unknown", "group_status_active", "group_dissolved", "group_report_status_pending", "group_report_status_reviewing", "group_report_status_resolved", "group_report_status_dismissed", "group_pending_approval", "group_reject"]
        for locale in locales {
            let data = try Data(contentsOf: locale.appendingPathComponent("Localizable.strings"))
            let values = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
            let bundle = try XCTUnwrap(Bundle(path: locale.path))
            for key in keys {
                let value = try XCTUnwrap(values[key], "\(locale.lastPathComponent): \(key)")
                XCTAssertFalse(value.isEmpty)
                XCTAssertEqual(bundle.localizedString(forKey: key, value: "MISSING", table: "Localizable"), value)
            }
        }
    }

    func testTrainingVenueAndNoteUseUTF16Limits() {
        XCTAssertTrue(GroupTrainingValidation.validText(place: String(repeating: "😀", count: 40), note: String(repeating: "😀", count: 100)))
        XCTAssertFalse(GroupTrainingValidation.validText(place: String(repeating: "😀", count: 41), note: ""))
        XCTAssertFalse(GroupTrainingValidation.validText(place: "", note: String(repeating: "😀", count: 101)))
        var session = GroupTrainingDraftSession(court: String(repeating: "😀", count: 8), memberIDs: ["a", "", "b", ""])
        XCTAssertNil(GroupTrainingValidation.lineupProblem([session], minutes: 30))
        session.court += "😀"
        XCTAssertEqual(GroupTrainingValidation.lineupProblem([session], minutes: 30), .invalid)
    }
}

@MainActor
extension GroupContractTests {
    func testPushClickRequiresVersionAndAnonymousUUIDs() {
        let message = UUID().uuidString, binding = UUID().uuidString
        let valid: [AnyHashable: Any] = ["push": ["v": 1, "messageId": message, "bindingId": binding]]
        XCTAssertEqual(GroupPushDestination.parse(valid)?.messageID, message)
        XCTAssertNil(GroupPushDestination.parse(["push": ["v": 2, "messageId": message, "bindingId": binding]]))
        XCTAssertNil(GroupPushDestination.parse(["push": ["v": 1, "messageId": "https://example.com", "bindingId": binding]]))
        XCTAssertNil(GroupPushDestination.parse(["groupActivityID": message]))
    }
    func testPushTrainingAndAbsenceTargetsReuseTrainingTab() {
        XCTAssertEqual(GroupNoticeTarget.resolve(kind: "training_changed", resourceID: "plan"), .group(tab: 1))
        XCTAssertEqual(GroupNoticeTarget.resolve(kind: "leave_changed", resourceID: "plan"), .group(tab: 1))
        XCTAssertEqual(GroupNoticeTarget.resolve(kind: "member_removed", resourceID: "member"), .message)
    }
}

extension GroupContractTests {
    func testReportEvidenceReadModelsRemainCompatible() throws {
        let legacy = try JSONDecoder().decode(GroupReportStatus.self, from: Data(#"{"reason":"SPAM","detail":null,"status":"pending"}"#.utf8))
        XCTAssertNil(legacy.attachments)
        XCTAssertNil(legacy.version)
        let current = try JSONDecoder().decode(GroupReportStatus.self, from: Data(#"{"reason":"FRAUD","detail":"Evidence","status":"resolved","version":3,"publicResolution":"Reviewed","attachments":[{"uploadId":"image-a","url":"/private/image-a","purged":false}]}"#.utf8))
        XCTAssertEqual(current.version, 3)
        XCTAssertEqual(current.publicResolution, "Reviewed")
        XCTAssertEqual(current.attachments?.first?.uploadId, "image-a")
    }
}

// MARK: - 已生效赛果更正（PATCH /results/:id）

extension GroupContractTests {
    private func ballResult(canEditScore: Bool?, status: String = "confirmed", rules: Bool = true) throws -> GroupResult {
        let flag = canEditScore.map { ",\"canEditScore\":\($0)" } ?? ""
        let rulesJSON = rules ? #","rules":{"version":1,"sport":"badminton","maxSets":3,"matchCompletionMode":"best_of","pointsToWinSet":21,"winByTwo":true,"useRallyScoring":true,"gamesPerSet":0,"tieBreakPoints":30,"setScoringMode":"points","usesNoAdScoring":false}"# : ""
        let json = """
        {"id":"r1","groupId":"g1","activityId":"","gameId":"game-1","format":"singles","sport":"badminton","bestOf":3,
         "setScore":{"a":2,"b":1},"sets":[{"a":21,"b":19},{"a":18,"b":21},{"a":21,"b":15}],"winnerSide":"A","outcome":"win",
         "participants":[{"memberId":"m1","side":"A","seat":0},{"memberId":"m2","side":"B","seat":0}],
         "playedAt":1700000000000,"submitterMemberId":"m1","confirmedByMemberId":"m2","status":"\(status)",
         "source":"manual","reason":"","createdAt":1700000000000,"revision":4\(rulesJSON)\(flag)}
        """
        return try JSONDecoder().decode(GroupResult.self, from: Data(json.utf8))
    }

    private func billiardsResult(canEditScore: Bool?) throws -> GroupResult {
        let flag = canEditScore.map { ",\"canEditScore\":\($0)" } ?? ""
        let json = """
        {"id":"b1","groupId":"g1","activityId":"","activitySessionId":"","gameId":"game-2","sport":"billiards",
         "resultVersion":2,"result":{"resultKind":"rack_duel","completion":"completed","scores":[{"participantId":"p0","points":9},{"participantId":"p1","points":4}]},
         "completion":"completed","bestOf":9,"setScore":{"a":0,"b":0},"sets":null,
         "rules":{"version":2,"sport":"billiards","variant":"eight_ball","participantMode":"two_sides","playerCount":2,
                  "config":{"targetRacks":9,"handicapRacks":0}},
         "participants":[{"participantId":"p0","memberId":"m1","position":0,"displayName":"甲"},
                         {"participantId":"p1","memberId":"m2","position":1,"displayName":"乙"}],
         "playedAt":1700000000000,"submitterMemberId":"m1","confirmedByMemberId":"m2","status":"confirmed",
         "source":"manual","reason":"","createdAt":1700000000000,"revision":2\(flag)}
        """
        return try JSONDecoder().decode(GroupResult.self, from: Data(json.utf8))
    }

    func testResultCanEditScoreDecodesAndDefaultsToHidden() throws {
        let editable = try ballResult(canEditScore: true)
        XCTAssertEqual(editable.canEditScore, true)
        XCTAssertTrue(GroupResultCorrection.isAvailable(editable, groupActive: true, writable: true, authenticated: true))

        // 旧服务端缺失 canEditScore：按 false 处理，不报错也不显示入口。
        let legacy = try ballResult(canEditScore: nil)
        XCTAssertNil(legacy.canEditScore)
        XCTAssertFalse(GroupResultCorrection.isAvailable(legacy, groupActive: true, writable: true, authenticated: true))

        let revoked = try ballResult(canEditScore: false)
        XCTAssertFalse(GroupResultCorrection.isAvailable(revoked, groupActive: true, writable: true, authenticated: true))
    }

    func testResultCorrectionEntryRequiresConfirmedWritableActiveGroup() throws {
        let pending = try ballResult(canEditScore: true, status: "pending_confirmation")
        XCTAssertFalse(GroupResultCorrection.isAvailable(pending, groupActive: true, writable: true, authenticated: true))
        let confirmed = try ballResult(canEditScore: true)
        XCTAssertFalse(GroupResultCorrection.isAvailable(confirmed, groupActive: false, writable: true, authenticated: true))
        XCTAssertFalse(GroupResultCorrection.isAvailable(confirmed, groupActive: true, writable: false, authenticated: true))
        XCTAssertFalse(GroupResultCorrection.isAvailable(confirmed, groupActive: true, writable: true, authenticated: false))
        // 旧结果没有规则快照时本机无法复核，入口收起。
        let noRules = try ballResult(canEditScore: true, rules: false)
        XCTAssertFalse(GroupResultCorrection.isAvailable(noRules, groupActive: true, writable: true, authenticated: true))
    }

    func testBilliardsRowCarriesCanEditScore() throws {
        let editable = try billiardsResult(canEditScore: true)
        XCTAssertEqual(editable.billiards?.canEditScore, true)
        XCTAssertEqual(editable.canEditScore, true)
        XCTAssertEqual(editable.billiards?.result.scores.map(\.points), [9, 4])
        XCTAssertTrue(GroupResultCorrection.isAvailable(try XCTUnwrap(editable.billiards), groupActive: true, writable: true, authenticated: true))
        let legacy = try billiardsResult(canEditScore: nil)
        XCTAssertNil(legacy.canEditScore)
        XCTAssertFalse(GroupResultCorrection.isAvailable(try XCTUnwrap(legacy.billiards), groupActive: true, writable: true, authenticated: true))
    }

    func testCorrectionBodyUsesVersionSpecificShape() throws {
        let ball = GroupResultCorrection.body(score: .init(a: 2, b: 0), sets: [.init(a: 21, b: 19)])
        let ballObject = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(ball)) as? [String: Any])
        XCTAssertEqual(Set(ballObject.keys), ["setScore", "sets"])
        XCTAssertEqual((ballObject["setScore"] as? [String: Any])?["a"] as? Int, 2)
        // 没有逐局明细时不发送空数组，服务端按 summary_only 处理。
        let summary = GroupResultCorrection.body(score: .init(a: 2, b: 0), sets: [])
        let summaryObject = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(summary)) as? [String: Any])
        XCTAssertEqual(Set(summaryObject.keys), ["setScore"])

        let billiardsResult = GroupBilliardsResult(resultKind: "rack_duel", completion: "completed",
                                                   scores: [.init(participantId: "p0", points: 9), .init(participantId: "p1", points: 4)])
        let billiards = GroupResultCorrection.body(billiards: billiardsResult)
        let billiardsObject = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(billiards)) as? [String: Any])
        XCTAssertEqual(Set(billiardsObject.keys), ["result"])
        XCTAssertNil(billiardsObject["setScore"])
        XCTAssertEqual((billiardsObject["result"] as? [String: Any])?["resultKind"] as? String, "rack_duel")
    }

    func testCorrectedResultReplacesCachedRowsOnly() throws {
        let first = try ballResult(canEditScore: true)
        var updated = first
        updated.setScore = .init(a: 2, b: 0)
        updated.sets = [.init(a: 21, b: 19), .init(a: 21, b: 15)]
        updated.revision += 1
        let rows = GroupResultCorrection.replacing(updated, in: [first])
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].setScore, .init(a: 2, b: 0))
        XCTAssertEqual(rows[0].revision, 5)
        let unchanged = GroupResultCorrection.replacing(updated, in: [])
        XCTAssertTrue(unchanged.isEmpty)
    }

    func testSnookerFramesSurviveOnlyUnchangedScores() {
        let frames = [GroupScore(a: 60, b: 40), GroupScore(a: 30, b: 70), GroupScore(a: 80, b: 20)]
        XCTAssertEqual(GroupResultCorrection.frames(keeping: frames, score: .init(a: 2, b: 1)), frames)
        XCTAssertNil(GroupResultCorrection.frames(keeping: frames, score: .init(a: 2, b: 0)))
        XCTAssertNil(GroupResultCorrection.frames(keeping: nil, score: .init(a: 2, b: 1)))
    }

    func testHasActiveContextClearsAfterAbandonOrFinishedUpload() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = GroupLocalPersistence(root: root)
        let participants: [GroupSeat] = [
            .init(memberId: "a", side: "A", seat: 0, displayName: "A"),
            .init(memberId: "b", side: "B", seat: 0, displayName: "B")
        ]
        let contextA = GroupMatchContext(
            accountID: "account-a",
            groupID: "g",
            groupName: "friends",
            gameID: "game-a",
            clientSessionID: "client-a",
            format: .singles,
            rules: rules("best_of", sets: 3),
            participants: participants
        )
        let contextB = GroupMatchContext(
            accountID: "account-a",
            groupID: "g",
            groupName: "friends",
            gameID: "game-b",
            clientSessionID: "client-b",
            format: .singles,
            rules: rules("best_of", sets: 3),
            participants: participants
        )
        try persistence.saveContext(contextA, sessionID: "session-a")
        try persistence.saveContext(contextB, sessionID: "session-b")

        XCTAssertTrue(persistence.hasActiveContext(sessionID: "session-a"))
        XCTAssertTrue(persistence.hasActiveContext(sessionID: "session-b"))
        XCTAssertFalse(persistence.hasActiveContext(sessionID: "missing"))

        try persistence.abandonGame(groupID: "g", gameID: "game-a", accountID: "account-a")
        XCTAssertFalse(persistence.hasActiveContext(sessionID: "session-a"))
        XCTAssertTrue(persistence.hasActiveContext(sessionID: "session-b"))

        let finished = persistence.annotate(ScoreboardRecord(
            id: "session-b",
            gameType: .badminton,
            startTime: Date(),
            endTime: Date(),
            duration: 120,
            team1Name: "A",
            team2Name: "B",
            team1FinalScore: 2,
            team2FinalScore: 0,
            team1SetScore: 2,
            team2SetScore: 0,
            winner: nil,
            totalScoreChanges: 30,
            status: .finished
        ))
        try persistence.enqueue(finished)
        try persistence.markUploaded("session-b", accountID: "account-a")
        XCTAssertFalse(persistence.hasActiveContext(sessionID: "session-b"))
    }
}
