import Foundation
import ScoreCore

/// Mutable form values for the phone sports-setup flow.
///
/// Presentation-only state such as alerts, sheets and progress indicators stays
/// in `SportsSetupDialogView`; this value contains only data that contributes to
/// validation or the resulting `SportsSetupResult`.
struct SportsSetupDraft: Equatable {
    static let badmintonClassicSetPresets = [1, 3, 5]
    static let eightBallRacePresets = [1, 3, 5, 7, 9]
    static let pingpongPointPresets = [7, 9, 11, 15, 21]
    static let tennisGamesPerSetPresets = [4, 6]
    static let tennisTieBreakPresets = [7, 10]

    var team1Name = ""
    var team2Name = ""
    var participantSelections: [String: ParticipantSelection] = [:]

    var selectedMaxSets = 0
    var selectedPointsPerSet = 0
    var regularTieBreakPoints = 7
    var matchTieBreakPoints = 7
    var tennisGamesPerSet = 6
    var tennisSetScoringMode = "regular"
    var matchCompletionMode: MatchCompletionMode = .bestOf
    var customMaxSetsText = ""
    var customPointsText = ""

    var autoChangeSides = true
    var pingPongServeEveryFive = false
    var isSingles = true
    var snookerInitialReds = 15
    var snookerByShot = false
    var snookerRandomTeams = false
    var snookerWinnerBreaks = false
    var snookerLeftSecond = false
    var snookerRightSecond = false

    var snookerNames: [String] {
        let raw = [team1Player1Name, team1Player2Name, team2Player1Name, team2Player2Name]
        return raw.enumerated().map { index, value in
            let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? snookerDefaultName(at: index) : name
        }
    }

    func snookerDefaultName(at index: Int) -> String {
        snookerRandomTeams ? Self.numberedPairPlayer(at: index) : DefaultParticipantNames.doublesMembers[index]
    }

    mutating func clearUnassignedSnookerNames() {
        let defaults = DefaultParticipantNames.doublesMembers
        if team1Player1Name == defaults[0], participantSelections["side:0:player:0"] == nil { team1Player1Name = "" }
        if team1Player2Name == defaults[1], participantSelections["side:0:player:1"] == nil { team1Player2Name = "" }
        if team2Player1Name == defaults[2], participantSelections["side:1:player:0"] == nil { team2Player1Name = "" }
        if team2Player2Name == defaults[3], participantSelections["side:1:player:1"] == nil { team2Player2Name = "" }
    }

    var snookerOpeningSeat: Int {
        servingSide == .left ? (snookerLeftSecond ? 1 : 0) : (snookerRightSecond ? 3 : 2)
    }

    mutating func selectSnookerBreaker(seat: Int) {
        guard (0..<4).contains(seat) else { return }
        servingSide = seat < 2 ? .left : .right
        if servingSide == .left { snookerLeftSecond = seat == 1 }
        else { snookerRightSecond = seat == 3 }
    }

    mutating func applySnookerTeams(red: [Int], blue: [Int]) {
        let order = red + blue
        guard red.count == 2, blue.count == 2, order.sorted() == [0, 1, 2, 3] else { return }
        let names = snookerNames
        snookerRandomTeams = false
        servingSide = .left
        snookerLeftSecond = false
        snookerRightSecond = false
        let keys = ["side:0:player:0", "side:0:player:1", "side:1:player:0", "side:1:player:1"]
        let selections = participantSelections
        for seat in order.indices { participantSelections[keys[seat]] = selections[keys[order[seat]]] }
        team1Player1Name = names[order[0]]
        team1Player2Name = names[order[1]]
        team2Player1Name = names[order[2]]
        team2Player2Name = names[order[3]]
    }
    var basketballRuleSet = "fiba"
    var basketballPeriodMinutes = 10
    var basketballOvertimeMinutes = 5
    var basketballPeriodText = ""
    var basketballOvertimeText = ""
    var customFoosballScoreCapText = ""
    var tennisDeuceMode = "advantage"
    var servingSide: MatchSide = .left
    /// 网球双打/板式网球/软式网球双打首接发：false=从上排球员开始，true=从下排球员开始。
    var team0FirstReceiverBottom = false
    var team1FirstReceiverBottom = false
    var voiceAnnouncement = false
    var showMatchTime = false
    var competitionFormat: CompetitionFormat = .singles
    var softTennisMatchGames = 7
    var padelDeuceMode: PadelDeuceMode = .starPoint
    var footballHalfLengthSeconds = 45 * 60
    var matchTitleEnabled = false
    var matchTitle = ""

    var pickleballTargetScore = 11
    /// 目标分自定义输入文本（1–99 任意整数）；为空表示用的是快捷档位。
    var customPickleballTargetText = ""
    var pickleballScoreCap: Int?
    var pickleballUseRallyScoring = false
    var foosballWinByTwo = false
    var foosballScoreCap: Int?
    enum HandicapChoice: String, CaseIterable {
        case none, racks, balls, both

        var includesRacks: Bool { self == .racks || self == .both }
        var includesBalls: Bool { self == .balls || self == .both }
    }

    // Keep the rack direction in the draft while a single rack is selected.
    // The result builder always omits rack credit for that target.
    var handicapChoice: HandicapChoice {
        let racks = selectedMaxSets > 1 && eightBallHandicapMode != "none"
        let balls = eightBallBallHandicapBeneficiary != "none"
        if racks { return balls ? .both : .racks }
        return balls ? .balls : .none
    }

    mutating func selectHandicap(_ choice: HandicapChoice) {
        guard selectedMaxSets > 1 || !choice.includesRacks else { return }
        let direction = eightBallHandicapMode != "none" && selectedMaxSets > 1
            ? eightBallHandicapMode
            : (eightBallBallHandicapBeneficiary == "none" ? "team2" : eightBallBallHandicapBeneficiary)
        if selectedMaxSets > 1 {
            if !choice.includesRacks {
                eightBallHandicapMode = "none"
            } else if eightBallHandicapMode == "none" {
                eightBallHandicapMode = direction
                eightBallHandicapRacks = min(max(1, eightBallHandicapRacks), selectedMaxSets - 1)
            }
        }
        if !choice.includesBalls {
            eightBallBallHandicapBeneficiary = "none"
        } else if eightBallBallHandicapBeneficiary == "none" {
            eightBallBallHandicapBeneficiary = direction
        }
    }

    var eightBallHandicapMode = "none"
    var eightBallHandicapRacks = 0
    // 黑八双人抢局「让球」表单状态（独立于让局）。beneficiary: none/team1/team2；method: front/back/front_back。
    var eightBallBallHandicapBeneficiary = "none"
    var eightBallBallHandicapMethod = "back"
    var eightBallBallHandicapCount = 1
    var eightBallBallHandicapPicker = "beneficiary"
    var team3Name = ""
    var douniuFourthName = ""
    var douniuMode = "duel"
    var douniuWheelPlayerCount = 3
    var douniuTarget = 15
    var douniuCustomTargetText = ""
    var douniuScoringSystem = "1_2"
    var billiardsMode = "race"
    private var namesBeforePair: [String] = []
    var pairByVisit = false
    var pairWinnerBreak = false
    var pairCallBlack = true
    static let defaultPairNormalWinPoints = 1.0
    static let defaultPairBreakRunPoints = 3.0
    static let defaultPairTableRunPoints = 2.0

    var pairClearanceBonusEnabled = false
    var pairBreakRunMultiplier = defaultPairBreakRunPoints
    var pairTableRunMultiplier = defaultPairTableRunPoints
    var pairNormalWinPoints = defaultPairNormalWinPoints

    private mutating func resetRewards() {
        pairClearanceBonusEnabled = false
        pairNormalWinPoints = Self.defaultPairNormalWinPoints
        pairBreakRunMultiplier = Self.defaultPairBreakRunPoints
        pairTableRunMultiplier = Self.defaultPairTableRunPoints
    }

    private mutating func restoreRewards(_ pair: PairRules) {
        pairClearanceBonusEnabled = PoolDoubles.hasClearanceBonus(pair)
        let configured = pairClearanceBonusEnabled || pair.normalWinPoints != nil
        pairNormalWinPoints = PoolDoubles.rewardValue(pair.normalWinPoints)
        pairBreakRunMultiplier = configured ? PoolDoubles.rewardValue(pair.breakRunMultiplier) : Self.defaultPairBreakRunPoints
        pairTableRunMultiplier = configured ? PoolDoubles.rewardValue(pair.tableRunMultiplier) : Self.defaultPairTableRunPoints
    }
    var pairRandomTeams = false
    var pairTrackBalls = true
    var raceTrackBalls = true
    var billiardsRotationWinnerStays = true
    var billiardsRotationEntrantBreaks = true
    var threeEightFive = true
    var threeEightRandomGroups = true
    var threeEightAssignBySeat = false
    var threeEightPlayForSecond = false
    var threeEightFirstPoints = 2
    var threeEightReturnBall = false
    var threeEightDeductMiss = false
    var threeEightRunOutPoints = 5
    var threeEightNextRunOutPoints = 3
    var threeEightWinnerBreaks = true
    var rabbitConfig = PoolRabbit.defaultConfig()
    var rabbitNames: [String] = ["", "", "", "", ""]

    var team1Player1Name = ""
    var team1Player2Name = ""
    var team2Player1Name = ""
    var team2Player2Name = ""
    var team1Player3Name = ""
    var team2Player3Name = ""
}

extension SportsSetupDraft {
    /// 四槽发球轮换（网球双打/板式网球/软式网球双打）才启用首接发配置，与引擎 serveRotationCycle=4 对齐。
    static func usesFourPlayerServeRotation(gameType: GameType, isSingles: Bool) -> Bool {
        gameType == .padel || (gameType == .tennis && !isSingles) || (gameType == .softTennis && !isSingles)
    }

    private static func defaultCompetitionFormat(for gameType: GameType, isSingles: Bool) -> CompetitionFormat {
        switch gameType {
        case .shuttlecock:
            return .team
        case .softTennis, .padel:
            return .doubles
        case .squash:
            return .singles
        default:
            return isSingles ? .singles : .doubles
        }
    }

    mutating func initialize(
        gameType: GameType,
        initialSetup: SportsSetupResult?,
        initialMaxSets: Int?,
        initialPointsPerSet: Int?,
        initialTieBreakPoints: Int?,
        preferences: PreferencesManager = .shared
    ) {
        participantSelections = initialSetup?.participantSelections ?? [:]
        let setup = initialSetup
        let defaultSingles = gameType != .foosball && gameType != .shuttlecock && gameType != .softTennis && gameType != .padel
        isSingles = setup?.isSingles
            ?? setup?.competitionFormat.map { $0 == .singles }
            ?? defaultSingles
        competitionFormat = setup?.competitionFormat ?? Self.defaultCompetitionFormat(for: gameType, isSingles: isSingles)
        let modeDefaults = DefaultParticipantNames.resolve(for: gameType, isSingles: isSingles)
        team1Name = setup?.team1Name ?? modeDefaults.left
        team2Name = setup?.team2Name ?? modeDefaults.right
        team3Name = setup?.team3Name ?? ""
        if gameType == .douniu {
            let douniuConfig = DouniuSession.config(from: setup)
            douniuMode = douniuConfig.mode.rawValue
            douniuWheelPlayerCount = douniuConfig.mode == .wheel
                ? DouniuRules.normalizePlayerCount(mode: .wheel, raw: douniuConfig.playerCount)
                : 3
            douniuTarget = douniuConfig.target
            douniuCustomTargetText = DouniuRules.targetPresets(mode: douniuConfig.mode).contains(douniuConfig.target)
                ? ""
                : String(douniuConfig.target)
            douniuScoringSystem = douniuConfig.scoringSystem.rawValue
            func restoredName(_ value: String?, fallback: String) -> String {
                let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return trimmed.isEmpty ? fallback : trimmed
            }
            let douniuDefaults = DouniuSession.defaultNames(count: 4)
            team1Name = restoredName(setup?.team1Name, fallback: douniuDefaults[0])
            team2Name = restoredName(setup?.team2Name, fallback: douniuDefaults[1])
            team3Name = restoredName(setup?.team3Name, fallback: douniuDefaults[2])
            douniuFourthName = restoredName(setup?.team4Name, fallback: douniuDefaults[3])
        }
        if gameType == .beachVolleyball {
            if let setup {
                let players = setup.beachVolleyballPlayerNames
                team1Player1Name = players[0]
                team1Player2Name = players[1]
                team2Player1Name = players[2]
                team2Player2Name = players[3]
            } else {
                applyDefaultDoublesMembers()
            }
        } else if isSingles {
            syncDoublesPlayerNamesFromTeamNames()
        } else if setup == nil {
            applyDefaultDoublesMembers()
        } else {
            syncDoublesPlayerNamesFromTeamNames()
            team1Player1Name = setup?.team1Player1Name ?? team1Player1Name
            team1Player2Name = setup?.team1Player2Name ?? team1Player2Name
            team2Player1Name = setup?.team2Player1Name ?? team2Player1Name
            team2Player2Name = setup?.team2Player2Name ?? team2Player2Name
        }
        if (gameType == .shuttlecock && competitionFormat == .team) || gameType == .archery {
            let defaults = DefaultParticipantNames.shuttlecockTeamMembers
            team1Player1Name = setup?.team1Player1Name ?? defaults[0]
            team1Player2Name = setup?.team1Player2Name ?? defaults[1]
            team1Player3Name = setup?.team1Player3Name ?? defaults[2]
            team2Player1Name = setup?.team2Player1Name ?? defaults[3]
            team2Player2Name = setup?.team2Player2Name ?? defaults[4]
            team2Player3Name = setup?.team2Player3Name ?? defaults[5]
        }

        applyRules(gameType: gameType, setup: setup, initialMaxSets: initialMaxSets,
                   initialPointsPerSet: initialPointsPerSet, initialTieBreakPoints: initialTieBreakPoints,
                   preferences: preferences)
    }

    mutating func applyRules(gameType: GameType, setup: SportsSetupResult?, initialMaxSets: Int? = nil,
                             initialPointsPerSet: Int? = nil, initialTieBreakPoints: Int? = nil,
                             preferences: PreferencesManager = .shared) {
        matchCompletionMode = setup?.matchCompletionMode ?? .bestOf
        selectedMaxSets = (gameType == .boxing ? setup?.maxRounds : setup?.maxSets)
            ?? initialMaxSets
            ?? Self.defaultMaxSets(for: gameType)
            ?? 0
        customMaxSetsText = frameCountPresets(for: gameType).contains(selectedMaxSets) ? "" : (
            selectedMaxSets > 0 ? String(selectedMaxSets) : ""
        )
        selectedPointsPerSet = setup?.pointsPerSet
            ?? initialPointsPerSet
            ?? Self.defaultPointsPerSet(for: gameType)
            ?? 0
        customPointsText = pointPresets(for: gameType).contains(selectedPointsPerSet)
            ? ""
            : String(selectedPointsPerSet)
        tennisGamesPerSet = setup?.gamesPerSet == 4 ? 4 : 6
        tennisSetScoringMode = setup?.setScoringMode == "tiebreak_only" ? "tiebreak_only" : "regular"
        let restoredTieBreakPoints = setup?.tieBreakPoints
            ?? initialTieBreakPoints
            ?? Self.defaultTieBreakPoints(for: gameType)
            ?? 7
        if tennisSetScoringMode == "tiebreak_only" {
            matchTieBreakPoints = restoredTieBreakPoints == 10 ? 10 : 7
            regularTieBreakPoints = 7
        } else {
            regularTieBreakPoints = restoredTieBreakPoints == 10 ? 10 : 7
            matchTieBreakPoints = 7
        }
        autoChangeSides = setup?.autoChangeSides ?? true
        pingPongServeEveryFive = gameType == .pingpong && selectedPointsPerSet == 21 && setup?.pingPongServeEveryFive == true
        basketballRuleSet = setup?.basketballRuleSet ?? preferences.basketballRuleSet
        let customPreset = setup?.basketballRuleSet == "custom"
        basketballPeriodMinutes = BasketballMatchEngine.validDuration(customPreset ? setup?.basketballPeriodSeconds : preferences.basketballPeriodSeconds, fallback: 600) / 60
        basketballOvertimeMinutes = BasketballMatchEngine.validDuration(customPreset ? setup?.basketballOvertimeSeconds : preferences.basketballOvertimeSeconds, fallback: 300) / 60
        basketballPeriodText = [10, 12, 15, 20].contains(basketballPeriodMinutes) ? "" : String(basketballPeriodMinutes)
        basketballOvertimeText = [3, 5, 10].contains(basketballOvertimeMinutes) ? "" : String(basketballOvertimeMinutes)
        tennisDeuceMode = setup?.tennisDeuceMode ?? "advantage"
        servingSide = setup?.servingSide == MatchSide.right.rawValue ? .right : .left
        team0FirstReceiverBottom = setup?.team0FirstReceiverSlotIndex == 2
        team1FirstReceiverBottom = setup?.team1FirstReceiverSlotIndex == 3
        voiceAnnouncement = setup?.voiceAnnouncement ?? false
        showMatchTime = setup?.showMatchTime ?? (
            ScoreboardMatchTimePolicy.loadsSportsSetupPreference(for: gameType)
                ? preferences.scoreboardMatchTimeVisible(for: gameType)
                : false
        )
        softTennisMatchGames = [7, 9].contains(setup?.softTennisMatchGames ?? 7) ? (setup?.softTennisMatchGames ?? 7) : 7
        padelDeuceMode = setup?.padelDeuceMode ?? .starPoint
        let defaultFootballLength = gameType == .football5v5 ? 20 * 60 : 45 * 60
        footballHalfLengthSeconds = min(90 * 60, max(60, setup?.footballHalfLengthSeconds ?? defaultFootballLength))
        if gameType == .snooker {
            snookerInitialReds = SnookerState.normalizedInitialReds(setup?.snookerInitialReds)
            snookerByShot = setup?.snookerByShot ?? false
            snookerRandomTeams = setup?.snookerRandomTeams == true
            snookerWinnerBreaks = setup?.snookerWinnerBreaks ?? false
            snookerLeftSecond = setup?.snookerLeftSecond ?? false
            snookerRightSecond = setup?.snookerRightSecond ?? false
        }
        matchTitle = ScoreboardMatchTitlePolicy.limitInput(setup?.matchTitle ?? "")
        matchTitleEnabled = ScoreboardMatchTitlePolicy.sanitize(setup?.matchTitle) != nil
        // 目标分 1–99：恢复时保留任意整数，只有快捷档位才清空自定义文本。
        pickleballTargetScore = Self.pickleballTargetScoreRestoring(setup?.targetScore)
        customPickleballTargetText = Self.pickleballTargetPresets.contains(pickleballTargetScore)
            ? ""
            : String(pickleballTargetScore)
        pickleballScoreCap = setup?.scoreCap
        pickleballUseRallyScoring = setup?.useRallyScoring ?? false
        foosballWinByTwo = setup?.winByTwo ?? false
        foosballScoreCap = setup?.scoreCap
        customFoosballScoreCapText = foosballScoreCap.map { [8, 10].contains($0) ? "" : String($0) } ?? ""
        eightBallHandicapMode = setup?.eightBallHandicapBeneficiary ?? "none"
        eightBallHandicapRacks = setup?.eightBallHandicapRacks ?? 0
        if let ball = setup?.eightBallBallHandicap {
            eightBallBallHandicapBeneficiary = ball.beneficiary.rawValue
            eightBallBallHandicapMethod = ball.method.rawValue
            eightBallBallHandicapCount = ball.count
            eightBallBallHandicapPicker = ball.picker?.rawValue ?? "beneficiary"
        }
        if gameType == .eightBall {
            resetRewards()
            namesBeforePair = []
            pairTrackBalls = preferences.eightBallPairTrackBalls
            raceTrackBalls = setup?.billiardsMode == "race"
                ? (setup?.poolDoubles?.singles == true)
                : preferences.eightBallRaceTrackBalls
            let mode = setup?.billiardsMode ?? (setup?.rabbitConfig != nil ? "rabbit" : "race")
            billiardsMode = ["race", "rotation", "three", "doubles", "rabbit"].contains(mode) ? mode : "race"
            if let savedRabbit = setup?.rabbitConfig {
                rabbitConfig = savedRabbit
            }
            if let savedRabbitNames = setup?.rabbitPlayerNames {
                for i in 0..<min(5, savedRabbitNames.count) {
                    rabbitNames[i] = savedRabbitNames[i]
                }
            }
            if billiardsMode == "doubles" {
                let pair = setup?.poolDoublesRules
                let names = pair?.names.count == 4 ? pair!.names : DefaultParticipantNames.doublesMembers
                team1Player1Name = names[0]
                team1Player2Name = names[1]
                team2Player1Name = names[2]
                team2Player2Name = names[3]
                team1Name = "\(names[0]) / \(names[1])"
                team2Name = "\(names[2]) / \(names[3])"
                if let pair {
                    pairByVisit = pair.byVisit
                    pairWinnerBreak = pair.winnerBreak
                    pairCallBlack = pair.callBlack == true
                    restoreRewards(pair)
                    pairRandomTeams = pair.randomTeams == true
                    pairTrackBalls = pair.trackBalls == true
                    selectedMaxSets = pair.target
                    customMaxSetsText = Self.eightBallRacePresets.contains(pair.target) ? "" : String(pair.target)
                    eightBallHandicapMode = pair.receiving == 0 ? "team1" : (pair.receiving == 1 ? "team2" : "none")
                    eightBallHandicapRacks = pair.bonus
                }
                // 双打不适用让球，清空隐藏值避免串场。
                eightBallBallHandicapBeneficiary = "none"
            } else if billiardsMode == "race" {
                if let pair = setup?.poolDoubles, pair.singles {
                    let pairNames = PoolDoubles.raceShotNames(pair)
                    team1Name = pairNames[0]
                    team2Name = pairNames[1]
                    raceTrackBalls = pair.trackBalls
                    pairCallBlack = pair.callBlack == true
                    restoreRewards(pair)
                    selectedMaxSets = pair.target
                    customMaxSetsText = Self.eightBallRacePresets.contains(pair.target) ? "" : String(pair.target)
                    eightBallHandicapMode = pair.receiving == 0 ? "team1" : (pair.receiving == 1 ? "team2" : "none")
                    eightBallHandicapRacks = pair.bonus
                    if let ball = pair.ballHandicap {
                        eightBallBallHandicapBeneficiary = ball.beneficiary.rawValue
                        eightBallBallHandicapMethod = ball.method.rawValue
                        eightBallBallHandicapCount = ball.count
                        eightBallBallHandicapPicker = ball.picker?.rawValue ?? "beneficiary"
                    }
                }
            } else if billiardsMode != "race" {
                // 三人车轮战/三人黑八不适用让球。
                eightBallBallHandicapBeneficiary = "none"
                let resolved = resolvedThreePoolNames
                team1Name = resolved[0]
                team2Name = resolved[1]
                team3Name = resolved[2]
            }
            if let rules = ThreePoolRulesCodec.decode(BilliardsRotationRules.self, from: setup?.billiardsRotationRulesJSON) {
                billiardsRotationWinnerStays = rules.winnerStays
                billiardsRotationEntrantBreaks = rules.entrantBreaks
            }
            if let rules = ThreePoolRulesCodec.decode(ThreeEightRules.self, from: setup?.threeEightRulesJSON) {
                threeEightFive = rules.five
                threeEightRandomGroups = rules.randomGroups
                threeEightAssignBySeat = rules.assignBySeat
                threeEightPlayForSecond = rules.playForSecond
                threeEightFirstPoints = rules.firstPoints
                threeEightReturnBall = rules.returnBall
                threeEightDeductMiss = rules.deductMiss
                threeEightRunOutPoints = rules.runOutPoints
                threeEightNextRunOutPoints = rules.nextRunOutPoints
                threeEightWinnerBreaks = rules.winnerBreaks
            }
        }
        if gameType == .eightBall, selectedMaxSets > 1, eightBallHandicapMode != "none" {
            eightBallHandicapRacks = min(max(1, eightBallHandicapRacks), selectedMaxSets - 1)
        }
        if setup == nil {
            syncPickleballTargetForSets(gameType: gameType)
        }
    }

    /// 匹克球目标分快捷档位；其余 1–99 的整数由自定义输入承接。
    static let pickleballTargetPresets = [11, 15, 21]

    /// 输入/表单侧夹取：目标分只允许 1–99，其它值夹到区间边界。
    static func pickleballTargetScore(_ value: Int) -> Int {
        min(RallyRuleSet.pickleballTargetScoreRange.upperBound,
            max(RallyRuleSet.pickleballTargetScoreRange.lowerBound, value))
    }

    /// 回填已有设置：合法整数原样恢复，缺失或越界按引擎归一化回退 11。
    static func pickleballTargetScoreRestoring(_ value: Int?) -> Int {
        RallyRuleSet.normalizePickleballTargetScore(value)
    }

    mutating func syncPickleballTargetForSets(gameType: GameType) {
        guard gameType == .pickleball else { return }
        let next = selectedMaxSets == 1 ? 15 : 11
        pickleballTargetScore = next
        // 局数联动只会落到 11/15 快捷档位，自定义输入文本随之清空，避免出现
        // 「自定义框里还是旧值、但已选中快捷档位」的错位显示。
        customPickleballTargetText = ""
        if next != 11 {
            pickleballScoreCap = nil
        }
    }

    mutating func selectMatchCompletionPreset(_ sets: Int, gameType: GameType) {
        selectedMaxSets = sets
        customMaxSetsText = ""
        syncPickleballTargetForSets(gameType: gameType)
    }

    mutating func selectDouniuMode(_ mode: DouniuMode) {
        guard douniuMode != mode.rawValue else { return }
        douniuMode = mode.rawValue
        if douniuCustomTargetText.isEmpty {
            douniuTarget = DouniuRules.defaultTarget(mode: mode)
        }
    }

    /// 切换黑八玩法模式：进入车轮战/三人特色时把未修改的抢局默认名换成三人默认名，
    /// 回到抢局时把未修改的三人默认名换回两人默认名；用户已填姓名始终保留。
    mutating func setBilliardsMode(_ mode: String) {
        let normalized = ["race", "rotation", "three", "doubles", "rabbit"].contains(mode) ? mode : "race"
        guard normalized != billiardsMode else { return }
        let previous = billiardsMode
        if normalized == "doubles" {
            namesBeforePair = [team1Name, team2Name, team3Name]
        } else if previous == "doubles" {
            // Joined doubles names must never become the names of individual players.
            let names = namesBeforePair.count == 3 ? namesBeforePair : DefaultParticipantNames.threePoolPlayerNames
            team1Name = names[0]
            team2Name = names[1]
            team3Name = names[2]
        }
        billiardsMode = normalized
        if normalized == "rabbit" {
            return
        }
        if normalized == "race" {
            let resolved = Self.resolvedRaceNames([team1Name, team2Name])
            team1Name = resolved[0]
            team2Name = resolved[1]
            if previous == "doubles" {
                let raceDefaults = DefaultParticipantNames.resolve(for: .eightBall)
                let four = Self.resolvedPairNames([team1Player1Name, team1Player2Name, team2Player1Name, team2Player2Name])
                if four == DefaultParticipantNames.doublesMembers {
                    team1Player1Name = raceDefaults.left
                    team1Player2Name = ""
                    team2Player1Name = raceDefaults.right
                    team2Player2Name = ""
                }
            }
        } else if normalized == "doubles" {
            let names = Self.resolvedPairNames([team1Player1Name, team1Player2Name, team2Player1Name, team2Player2Name])
            let raceDefaults = DefaultParticipantNames.resolve(for: .eightBall)
            let threeDefaults = DefaultParticipantNames.threePoolPlayerNames
            let untouched = names == DefaultParticipantNames.doublesMembers
                || [names[0], names[2]] == [raceDefaults.left, raceDefaults.right]
                || names == [threeDefaults[0], threeDefaults[1], threeDefaults[2], DefaultParticipantNames.numberedPlayer(3)]
            if untouched {
                let fresh = (0..<4).map { pairDefaultName(at: $0) }
                team1Player1Name = fresh[0]
                team1Player2Name = fresh[1]
                team2Player1Name = fresh[2]
                team2Player2Name = fresh[3]
            }
            let resolved = resolvedPairNames
            team1Player1Name = resolved[0]
            team1Player2Name = resolved[1]
            team2Player1Name = resolved[2]
            team2Player2Name = resolved[3]
            team1Name = "\(resolved[0]) / \(resolved[1])"
            team2Name = "\(resolved[2]) / \(resolved[3])"
        } else if previous == "race" || previous == "doubles" {
            let resolved = Self.resolvedThreePoolNames([team1Name, team2Name, team3Name], replacingRaceDefaults: true)
            team1Name = resolved[0]
            team2Name = resolved[1]
            team3Name = resolved[2]
        }
    }

    mutating func setRabbitPlayerCount(_ count: Int) {
        rabbitConfig.playerCount = PoolRabbit.normalizePlayerCount(count)
    }

    func rabbitName(at index: Int) -> String {
        rabbitNames.indices.contains(index) ? rabbitNames[index] : ""
    }

    mutating func setRabbitName(_ value: String, at index: Int) {
        guard rabbitNames.indices.contains(index) else { return }
        rabbitNames[index] = value
    }

    func pairDefaultName(at index: Int) -> String {
        guard pairRandomTeams else { return DefaultParticipantNames.doublesMembers[index] }
        return Self.numberedPairPlayer(at: index)
    }

    private static func numberedPairPlayer(at index: Int) -> String {
        // Team order is red A, red B, blue A, blue B. The form uses row-major numbers.
        return threePoolLocalizedFormat("pair_player_no", "选手 %1$d", arguments: [index % 2 * 2 + index / 2 + 1])
    }

    var resolvedPairNames: [String] {
        let raw = [team1Player1Name, team1Player2Name, team2Player1Name, team2Player2Name]
        return raw.enumerated().map { index, name in
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? pairDefaultName(at: index) : trimmed
        }
    }

    private static func resolvedPairNames(_ raw: [String]) -> [String] {
        let fallbacks = DefaultParticipantNames.doublesMembers
        return (0..<4).map { index in
            let trimmed = index < raw.count ? raw[index].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            return trimmed.isEmpty ? fallbacks[index] : trimmed
        }
    }

    var resolvedThreePoolNames: [String] {
        Self.resolvedThreePoolNames([team1Name, team2Name, team3Name], replacingRaceDefaults: false)
    }

    private static func resolvedThreePoolNames(_ names: [String], replacingRaceDefaults: Bool) -> [String] {
        let threeDefaults = DefaultParticipantNames.threePoolPlayerNames
        let raceDefaults = DefaultParticipantNames.resolve(for: .eightBall)
        let fallback = [raceDefaults.left, raceDefaults.right, DefaultParticipantNames.numberedPlayer(3)]
        return names.enumerated().map { index, raw in
            guard index < threeDefaults.count else { return raw }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || (replacingRaceDefaults && trimmed == fallback[index]) {
                return threeDefaults[index]
            }
            return trimmed
        }
    }

    private static func resolvedRaceNames(_ names: [String]) -> [String] {
        let threeDefaults = DefaultParticipantNames.threePoolPlayerNames
        let raceDefaults = DefaultParticipantNames.resolve(for: .eightBall)
        let fallback = [raceDefaults.left, raceDefaults.right]
        return names.enumerated().map { index, raw in
            guard index < fallback.count else { return raw }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || (index < threeDefaults.count && trimmed == threeDefaults[index]) {
                return fallback[index]
            }
            return trimmed
        }
    }

    mutating func applyDefaultsWhenSwitchingToDoubles(
        gameType: GameType,
        configuredLeftName: String,
        configuredRightName: String
    ) {
        let currentLeft = team1Name.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentRight = team2Name.trimmingCharacters(in: .whitespacesAndNewlines)
        let singlesDefaults = DefaultParticipantNames.resolve(for: gameType)
        let defaults = DefaultParticipantNames.doublesMembers

        let left = DefaultParticipantNames.doublesMembersAfterModeSwitch(
            currentSideName: currentLeft,
            existingFirst: team1Player1Name,
            existingSecond: team1Player2Name,
            singlesDefaultName: singlesDefaults.left,
            configuredDefaultName: configuredLeftName,
            defaultFirst: defaults[0],
            defaultSecond: defaults[1]
        )
        let right = DefaultParticipantNames.doublesMembersAfterModeSwitch(
            currentSideName: currentRight,
            existingFirst: team2Player1Name,
            existingSecond: team2Player2Name,
            singlesDefaultName: singlesDefaults.right,
            configuredDefaultName: configuredRightName,
            defaultFirst: defaults[2],
            defaultSecond: defaults[3]
        )
        team1Player1Name = left.first
        team1Player2Name = left.second
        team2Player1Name = right.first
        team2Player2Name = right.second
        team1Name = buildDoublesTeamName(left.first, left.second, gameType: gameType)
        team2Name = buildDoublesTeamName(right.first, right.second, gameType: gameType)
    }

    mutating func applyDefaultsWhenSwitchingToSingles(gameType: GameType) {
        let currentMembers = [
            team1Player1Name,
            team1Player2Name,
            team2Player1Name,
            team2Player2Name
        ].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let singlesDefaults = DefaultParticipantNames.resolve(for: gameType)
        if DefaultParticipantNames.areDefaultDoublesMembers(currentMembers) {
            team1Name = singlesDefaults.left
            team2Name = singlesDefaults.right
            return
        }

        team1Name = currentMembers[0].isEmpty ? singlesDefaults.left : currentMembers[0]
        team2Name = currentMembers[2].isEmpty ? singlesDefaults.right : currentMembers[2]
    }

    mutating func applyDefaultDoublesMembers() {
        let defaults = DefaultParticipantNames.doublesMembers
        team1Player1Name = defaults[0]
        team1Player2Name = defaults[1]
        team2Player1Name = defaults[2]
        team2Player2Name = defaults[3]
    }

    mutating func syncDoublesPlayerNamesFromTeamNames() {
        let left = Self.splitDoublesTeamName(team1Name)
        let right = Self.splitDoublesTeamName(team2Name)
        team1Player1Name = left.first
        team1Player2Name = left.second
        team2Player1Name = right.first
        team2Player2Name = right.second
    }

    func buildDoublesTeamName(_ player1: String, _ player2: String, gameType: GameType) -> String {
        if gameType == .beachVolleyball { return BeachVolleyballNames.join(player1, player2) }
        let first = player1.trimmingCharacters(in: .whitespacesAndNewlines)
        let second = player2.trimmingCharacters(in: .whitespacesAndNewlines)
        if !first.isEmpty && !second.isEmpty {
            return "\(first)/\(second)"
        }
        return first.isEmpty ? second : first
    }

    func pointPresets(for gameType: GameType) -> [Int] {
        if gameType == .pingpong { return Self.pingpongPointPresets }
        if gameType == .foosball { return [5, 7, 8] }
        return [11, 15, 21]
    }

    /// 数字预设与自定义铅笔尽量同排，羽毛球经典只显示 1、3、5 局。
    /// 打满模式原先的第 5 个预设（5 局）改由自定义输入承接，1~99 的可选范围不变。
    func matchCompletionPresets(for gameType: GameType) -> [Int] {
        if gameType == .foosball { return [1, 3, 5, 7] }
        if matchCompletionMode == .bestOf && gameType == .badminton {
            return Self.badmintonClassicSetPresets
        }
        return matchCompletionMode == .playAll ? [1, 2, 3, 4] : [1, 3, 5, 7]
    }

    func frameCountPresets(for gameType: GameType) -> [Int] {
        switch gameType {
        case .eightBall:
            // 「抢局」档位：数字即先赢几局（引擎 targetPoints 语义）；2V2 双打对齐鸿蒙 1/3/5/7/9。
            return Self.eightBallRacePresets
        case .billiards:
            return [1, 3, 5, 7, 9, 11]
        case .snooker:
            return [1, 3, 5, 7, 9, 11, 15, 17, 19, 25, 33, 35]
        default:
            return matchCompletionPresets(for: gameType)
        }
    }

    func hasValidPointsPerSet(for gameType: GameType) -> Bool {
        guard gameType == .pingpong || gameType == .badminton || gameType == .shuttlecock || gameType == .foosball else {
            return true
        }
        let maximum = gameType == .foosball ? 99 : 999
        return (1...maximum).contains(selectedPointsPerSet)
    }

    func hasValidFoosballScoreCap(for gameType: GameType) -> Bool {
        guard gameType == .foosball, foosballWinByTwo, let foosballScoreCap else {
            return true
        }
        return (selectedPointsPerSet...99).contains(foosballScoreCap)
    }

    var hasValidMatchCompletionSets: Bool {
        guard (1...99).contains(selectedMaxSets) else { return false }
        return matchCompletionMode == .playAll || !selectedMaxSets.isMultiple(of: 2)
    }

    /// 数值类约束在开赛时静默纠正（对齐安卓 `SetupInputCorrection`），不再红字拦截。
    /// 不静默改名：个人项目的同名提示、重复身份拦截由调用方处理。

    /// 奇数局是否为硬约束（经典模式「五局三胜」、斯诺克帧数）。
    func requiresOddSets(for gameType: GameType) -> Bool {
        // 网球抢七制只用 1 盘，不读局数，纠正与提示都无意义。
        if gameType == .tennis, tennisSetScoringMode == "tiebreak_only" { return false }
        let supportsBestOf = [.pingpong, .badminton, .tennis, .squash, .pickleball, .foosball].contains(gameType)
        return (supportsBestOf && matchCompletionMode == .bestOf) || gameType == .snooker
    }

    /// 「开赛时会被纠正」的局数原始值；用于判断是否要给一次提示。
    func oddSetsCorrectionApplied(for gameType: GameType) -> (raw: Int, corrected: Int)? {
        guard requiresOddSets(for: gameType) else { return nil }
        let raw = selectedMaxSets
        guard (1...99).contains(raw), raw.isMultiple(of: 2) else { return nil }
        return (raw, min(99, raw + 1))
    }

    /// 开赛时最终使用的局数：偶数局向上取奇数，其余情况保持原值。
    func correctedMaxSets(for gameType: GameType) -> Int {
        let fallback = Self.defaultMaxSets(for: gameType) ?? 3
        let raw = selectedMaxSets > 0 ? String(selectedMaxSets) : nil
        return SetupInputCorrection.sets(raw, oddOnly: requiresOddSets(for: gameType), fallback: fallback)
    }

    func makeResult(gameType: GameType, usesDoublesPlayerInputs: Bool, voiceSupported: Bool = SportsVoiceSupport.isSupported) -> SportsSetupResult {
        let usesTeamPlayerInputs = (gameType == .shuttlecock || gameType == .archery) && competitionFormat == .team
        let usesNamedPlayerInputs = usesDoublesPlayerInputs || usesTeamPlayerInputs
        let resolvedTeam1Name = usesTeamPlayerInputs
            ? buildCompetitionTeamName([team1Player1Name, team1Player2Name, team1Player3Name])
            : (usesDoublesPlayerInputs
                ? buildDoublesTeamName(team1Player1Name, team1Player2Name, gameType: gameType)
                : team1Name.trimmingCharacters(in: .whitespacesAndNewlines))
        let resolvedTeam2Name = usesTeamPlayerInputs
            ? buildCompetitionTeamName([team2Player1Name, team2Player2Name, team2Player3Name])
            : (usesDoublesPlayerInputs
                ? buildDoublesTeamName(team2Player1Name, team2Player2Name, gameType: gameType)
                : team2Name.trimmingCharacters(in: .whitespacesAndNewlines))

        // 数值输入在下发引擎前统一夹到合法区间（对齐安卓 SetupInputCorrection）。
        let resolvedMaxSets = correctedMaxSets(for: gameType)
        let pointsMaximum = gameType == .foosball ? 99 : 999
        let resolvedPointsPerSet = SetupInputCorrection.pointsPerSet(
            selectedPointsPerSet > 0 ? String(selectedPointsPerSet) : nil,
            max: pointsMaximum,
            fallback: Self.defaultPointsPerSet(for: gameType) ?? 11
        )
        let resolvedFoosballScoreCap = SetupInputCorrection.scoreCap(
            foosballScoreCap.map(String.init),
            pointsPerSet: resolvedPointsPerSet,
            enabled: foosballWinByTwo
        )

        var result = SportsSetupResult(
            team1Name: resolvedTeam1Name,
            team2Name: resolvedTeam2Name,
            team1Player1Name: usesNamedPlayerInputs
                ? team1Player1Name.trimmingCharacters(in: .whitespacesAndNewlines)
                : nil,
            team1Player2Name: usesNamedPlayerInputs
                ? team1Player2Name.trimmingCharacters(in: .whitespacesAndNewlines)
                : nil,
            team2Player1Name: usesNamedPlayerInputs
                ? team2Player1Name.trimmingCharacters(in: .whitespacesAndNewlines)
                : nil,
            team2Player2Name: usesNamedPlayerInputs
                ? team2Player2Name.trimmingCharacters(in: .whitespacesAndNewlines)
                : nil,
            team1Player3Name: usesTeamPlayerInputs
                ? team1Player3Name.trimmingCharacters(in: .whitespacesAndNewlines)
                : nil,
            team2Player3Name: usesTeamPlayerInputs
                ? team2Player3Name.trimmingCharacters(in: .whitespacesAndNewlines)
                : nil
        )

        switch gameType {
        case .douniu:
            let mode = DouniuRules.normalizeMode(douniuMode)
            let config = DouniuRules.normalizeConfig(DouniuConfig(
                mode: mode,
                playerCount: mode == .wheel ? douniuWheelPlayerCount : 2,
                target: Int(douniuCustomTargetText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? douniuTarget,
                scoringSystem: DouniuRules.normalizeScoringSystem(douniuScoringSystem)
            ))
            result.douniuMode = config.mode.rawValue
            result.douniuPlayerCount = config.playerCount
            result.douniuTarget = config.target
            result.douniuScoringSystem = config.scoringSystem.rawValue
            let names = [result.team1Name, result.team2Name, team3Name, douniuFourthName]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            let fallback = DouniuSession.defaultNames(count: 4)
            result.team1Name = names[0].isEmpty ? fallback[0] : names[0]
            result.team2Name = names[1].isEmpty ? fallback[1] : names[1]
            result.team3Name = names[2].isEmpty ? fallback[2] : names[2]
            result.team4Name = names[3].isEmpty ? fallback[3] : names[3]
            result.showMatchTime = showMatchTime
        case .basketball:
            result.basketballMode = "five_v_five"
            result.basketballRuleSet = basketballRuleSet
            result.basketballPeriodSeconds = BasketballMatchEngine.periodSeconds(BasketballRuleSet(rawValue: basketballRuleSet) ?? .fiba,
                customSeconds: max(1, min(99, basketballPeriodMinutes)) * 60)
            result.basketballOvertimeSeconds = basketballRuleSet == "custom" ? max(1, min(99, basketballOvertimeMinutes)) * 60 : 300
        case .threeBasketball:
            result.basketballMode = "three_x_three"
        case .boxing:
            result.maxRounds = SetupInputCorrection.boxingRounds(selectedMaxSets > 0 ? String(selectedMaxSets) : nil, fallback: 3)
        case .pingpong:
            result.maxSets = resolvedMaxSets
            result.matchCompletionMode = matchCompletionMode
            result.pointsPerSet = resolvedPointsPerSet
            result.pingPongServeEveryFive = resolvedPointsPerSet == 21 ? pingPongServeEveryFive : nil
            result.autoChangeSides = autoChangeSides
            result.isSingles = isSingles
            result.servingSide = servingSide.rawValue
            result.voiceAnnouncement = voiceAnnouncement
            if ScoreboardMatchTimePolicy.includesSportsSetupValue(
                for: gameType,
                isSingles: isSingles
            ) {
                result.showMatchTime = showMatchTime
            }
        case .tennis:
            result.maxSets = tennisSetScoringMode == "tiebreak_only" ? 1 : resolvedMaxSets
            result.matchCompletionMode = tennisSetScoringMode == "tiebreak_only" ? .bestOf : matchCompletionMode
            result.tieBreakPoints = tennisSetScoringMode == "tiebreak_only"
                ? matchTieBreakPoints
                : regularTieBreakPoints
            result.gamesPerSet = tennisGamesPerSet
            result.setScoringMode = tennisSetScoringMode
            result.autoChangeSides = autoChangeSides
            result.isSingles = isSingles
            result.tennisDeuceMode = tennisDeuceMode
            result.servingSide = servingSide.rawValue
            if Self.usesFourPlayerServeRotation(gameType: gameType, isSingles: isSingles) {
                result.team0FirstReceiverSlotIndex = team0FirstReceiverBottom ? 2 : 0
                result.team1FirstReceiverSlotIndex = team1FirstReceiverBottom ? 3 : 1
            }
            result.voiceAnnouncement = voiceAnnouncement
        case .softTennis:
            result.maxSets = 1
            result.matchCompletionMode = .bestOf
            result.gamesPerSet = 4
            result.tieBreakPoints = 7
            result.tennisDeuceMode = "advantage"
            result.softTennisMatchGames = [7, 9].contains(softTennisMatchGames) ? softTennisMatchGames : 7
            result.competitionFormat = isSingles ? .singles : .doubles
            result.isSingles = isSingles
            result.autoChangeSides = autoChangeSides
            result.servingSide = servingSide.rawValue
            if Self.usesFourPlayerServeRotation(gameType: gameType, isSingles: isSingles) {
                result.team0FirstReceiverSlotIndex = team0FirstReceiverBottom ? 2 : 0
                result.team1FirstReceiverSlotIndex = team1FirstReceiverBottom ? 3 : 1
            }
            result.voiceAnnouncement = voiceAnnouncement
            result.ruleProfileVersion = 1
        case .padel:
            result.maxSets = resolvedMaxSets
            result.matchCompletionMode = .bestOf
            result.gamesPerSet = 6
            result.tieBreakPoints = 7
            result.tennisDeuceMode = padelDeuceMode.rawValue
            result.competitionFormat = .doubles
            result.isSingles = false
            result.padelDeuceMode = padelDeuceMode
            result.autoChangeSides = autoChangeSides
            result.servingSide = servingSide.rawValue
            result.team0FirstReceiverSlotIndex = team0FirstReceiverBottom ? 2 : 0
            result.team1FirstReceiverSlotIndex = team1FirstReceiverBottom ? 3 : 1
            result.voiceAnnouncement = voiceAnnouncement
            result.ruleProfileVersion = 1
        case .badminton:
            result.maxSets = resolvedMaxSets
            result.matchCompletionMode = matchCompletionMode
            result.autoChangeSides = autoChangeSides
            result.isSingles = isSingles
            result.pointsPerSet = resolvedPointsPerSet
            result.servingSide = servingSide.rawValue
            result.voiceAnnouncement = voiceAnnouncement
        case .shuttlecock:
            result.maxSets = 3
            result.matchCompletionMode = .bestOf
            result.pointsPerSet = resolvedPointsPerSet
            result.competitionFormat = competitionFormat
            result.isSingles = competitionFormat == .singles
            result.autoChangeSides = autoChangeSides
            result.servingSide = servingSide.rawValue
            result.voiceAnnouncement = voiceAnnouncement
            result.ruleProfileVersion = 1
        case .squash:
            result.maxSets = resolvedMaxSets
            result.matchCompletionMode = matchCompletionMode
            result.competitionFormat = .singles
            result.isSingles = true
            result.autoChangeSides = autoChangeSides
            result.servingSide = servingSide.rawValue
            result.voiceAnnouncement = voiceAnnouncement
            result.ruleProfileVersion = 1
        case .football, .football5v5:
            result.footballHalfLengthSeconds = footballHalfLengthSeconds
            result.showMatchTime = true
            result.ruleProfileVersion = 1
        case .pickleball:
            // 目标分放开到 1–99：越界值在这里夹取，封顶分仍只对目标分 11 生效。
            let target = Self.pickleballTargetScore(pickleballTargetScore)
            result.maxSets = resolvedMaxSets
            result.matchCompletionMode = matchCompletionMode
            result.isSingles = isSingles
            result.targetScore = target
            result.winByTwo = true
            result.scoreCap = target == 11 ? pickleballScoreCap : nil
            result.useRallyScoring = pickleballUseRallyScoring
            result.autoChangeSides = autoChangeSides
            result.servingSide = servingSide.rawValue
            result.voiceAnnouncement = voiceAnnouncement
        case .foosball:
            result.isSingles = isSingles
            result.maxSets = resolvedMaxSets
            result.matchCompletionMode = matchCompletionMode
            result.pointsPerSet = resolvedPointsPerSet
            result.targetScore = result.pointsPerSet
            result.winByTwo = foosballWinByTwo
            result.scoreCap = resolvedFoosballScoreCap
            result.servingSide = servingSide.rawValue
        case .volleyball, .beachVolleyball, .airVolleyball:
            if gameType == .beachVolleyball {
                result.isSingles = false
                result.competitionFormat = .doubles
            }
            result.autoChangeSides = autoChangeSides
            result.servingSide = servingSide.rawValue
            result.showMatchTime = showMatchTime
        case .snooker:
            result.isSingles = !usesDoublesPlayerInputs
            result.snookerInitialReds = snookerInitialReds == 15 ? nil : snookerInitialReds
            if usesDoublesPlayerInputs {
                let names = snookerNames
                result.team1Player1Name = names[0]
                result.team1Player2Name = names[1]
                result.team2Player1Name = names[2]
                result.team2Player2Name = names[3]
                result.team1Name = names.prefix(2).joined(separator: " / ")
                result.team2Name = names.suffix(2).joined(separator: " / ")
                result.snookerByShot = snookerByShot
                result.snookerRandomTeams = snookerRandomTeams ? true : nil
                result.snookerWinnerBreaks = resolvedMaxSets > 1 && snookerWinnerBreaks
                result.snookerLeftSecond = snookerLeftSecond
                result.snookerRightSecond = snookerRightSecond
            }
            result.maxSets = resolvedMaxSets
            result.servingSide = servingSide.rawValue
            result.matchTitle = matchTitleEnabled ? ScoreboardMatchTitlePolicy.sanitize(matchTitle) : nil
        case .eightBall:
            if billiardsMode == "rabbit" {
                let count = PoolRabbit.normalizePlayerCount(rabbitConfig.playerCount)
                var normalizedConfig = rabbitConfig
                normalizedConfig.playerCount = count
                let names = PoolRabbitRecordSupport.resolveNames(Array(rabbitNames.prefix(count)), count: count)
                result.billiardsMode = "rabbit"
                result.rabbitConfig = normalizedConfig
                result.rabbitPlayerNames = names
                result.playerCount = count
                result.playerNames = names
                result.team1Name = names[0]
                result.team2Name = names[1]
                result.team3Name = count > 2 ? names[2] : nil
                result.eightBallBallHandicap = nil
                result.poolDoubles = nil
            } else if billiardsMode == "doubles" {
                let target = SetupInputCorrection.billiardsTarget(
                    selectedMaxSets > 0 ? String(selectedMaxSets) : nil,
                    fallback: Self.defaultMaxSets(for: .eightBall) ?? 5
                )
                let names = resolvedPairNames
                let beneficiaryValid = eightBallHandicapMode == "team1" || eightBallHandicapMode == "team2"
                let handicap = (!beneficiaryValid || target <= 1)
                    ? 0
                    : min(max(eightBallHandicapRacks, 1), target - 1)
                let beneficiary = handicap > 0 ? eightBallHandicapMode : "none"
                result.billiardsMode = "doubles"
                result.isSingles = false
                result.maxSets = target
                result.team1Name = "\(names[0]) / \(names[1])"
                result.team2Name = "\(names[2]) / \(names[3])"
                result.team1Player1Name = names[0]
                result.team1Player2Name = names[1]
                result.team2Player1Name = names[2]
                result.team2Player2Name = names[3]
                result.eightBallHandicapRacks = handicap
                result.eightBallHandicapBeneficiary = beneficiary
                result.poolDoubles = PairDoublesRulesCodec.makeRules(
                    names: names,
                    target: target,
                    receiving: handicap > 0 ? (eightBallHandicapMode == "team1" ? 0 : 1) : -1,
                    bonus: handicap,
                    byVisit: pairByVisit,
                    winnerBreak: pairWinnerBreak,
                    randomTeams: pairRandomTeams,
                    trackBalls: pairTrackBalls,
                    callBlack: pairCallBlack,
                    breakRunMultiplier: pairBreakRunMultiplier,
                    tableRunMultiplier: pairTableRunMultiplier
                )
            } else if billiardsMode == "rotation" || billiardsMode == "three" {
                result.billiardsMode = billiardsMode
                let names = resolvedThreePoolNames
                result.team1Name = names[0]
                result.team2Name = names[1]
                result.team3Name = names[2]
                if billiardsMode == "rotation" {
                    result.billiardsRotationRulesJSON = ThreePoolRulesCodec.encode(
                        BilliardsRotationRules(
                            winnerStays: billiardsRotationWinnerStays,
                            entrantBreaks: billiardsRotationEntrantBreaks
                        )
                    )
                } else {
                    result.threeEightRulesJSON = ThreePoolRulesCodec.encode(
                        ThreeEightRules(
                            five: threeEightFive,
                            randomGroups: threeEightRandomGroups,
                            assignBySeat: threeEightAssignBySeat,
                            playForSecond: threeEightPlayForSecond,
                            firstPoints: (threeEightFirstPoints == 3 ? 3 : 2),
                            returnBall: threeEightReturnBall,
                            deductMiss: threeEightDeductMiss,
                            runOutPoints: min(99, max(0, threeEightRunOutPoints)),
                            nextRunOutPoints: min(99, max(0, threeEightNextRunOutPoints)),
                            winnerBreaks: threeEightWinnerBreaks
                        )
                    )
                }
            } else {
                // 目标局与让局都静默纠正（对齐安卓 normalizeEightBallHandicapRacks）。
                let target = SetupInputCorrection.billiardsTarget(
                    selectedMaxSets > 0 ? String(selectedMaxSets) : nil,
                    fallback: Self.defaultMaxSets(for: .eightBall) ?? 5
                )
                result.maxSets = target
                let beneficiaryValid = eightBallHandicapMode == "team1" || eightBallHandicapMode == "team2"
                let handicap = (!beneficiaryValid || target <= 1)
                    ? 0
                    : min(max(eightBallHandicapRacks, 1), target - 1)
                let beneficiary = handicap > 0 ? eightBallHandicapMode : "none"
                result.eightBallHandicapRacks = handicap
                result.eightBallHandicapBeneficiary = beneficiary
                // 让球：独立于让局，仅本机普通黑八抢局；归一化非法/缺失即按关闭处理。
                let normalizedBallHandicap = EightBallBallHandicapNormalizer.normalize(
                    beneficiaryRaw: eightBallBallHandicapBeneficiary,
                    methodRaw: eightBallBallHandicapMethod,
                    count: eightBallBallHandicapCount,
                    pickerRaw: eightBallBallHandicapPicker
                )
                result.eightBallBallHandicap = normalizedBallHandicap
                if raceTrackBalls {
                    let defaults = DefaultParticipantNames.resolve(for: .eightBall)
                    let redName = result.team1Name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? defaults.left : result.team1Name
                    let blueName = result.team2Name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? defaults.right : result.team2Name
                    result.billiardsMode = "race"
                    result.poolDoubles = PoolDoubles.raceShotRules(
                        red: redName,
                        blue: blueName,
                        target: target,
                        callBlack: pairCallBlack,
                        bonus: handicap,
                        beneficiary: beneficiary,
                        ballHandicap: normalizedBallHandicap,
                        breakRunMultiplier: pairBreakRunMultiplier,
                        tableRunMultiplier: pairTableRunMultiplier
                    )
                }
            }
        case .archery:
            result.competitionFormat = competitionFormat
            result.isSingles = competitionFormat == .singles
            result.servingSide = servingSide.rawValue
        default:
            break
        }

        // 语音播报开关统一写入：矩阵包含该功能的项目才输出（对齐安卓）。
        if SportsSetupMatchFeature.features(for: gameType, isSingles: isSingles)
            .contains(.voiceAnnouncement) {
            result.voiceAnnouncement = voiceSupported && voiceAnnouncement
        }

        let identity = validParticipantSelections(gameType: gameType)
        result.participantSelections = identity.isEmpty ? nil : identity
        if gameType == .eightBall, result.poolDoubles != nil {
            result.poolDoubles?.normalWinPoints = pairNormalWinPoints
            result.poolDoubles?.clearanceBonusEnabled = pairClearanceBonusEnabled
        }
        return result
    }

    private static func splitDoublesTeamName(_ value: String) -> (first: String, second: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return ("", "") }
        let parts = trimmed
            .split(separator: "/")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.count >= 2 ? (parts[0], parts[1]) : (trimmed, "")
    }

    private func buildCompetitionTeamName(_ names: [String]) -> String {
        names
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "/")
    }

    static func defaultMaxSets(for gameType: GameType) -> Int? {
        switch gameType {
        case .pingpong: return 5
        case .badminton, .shuttlecock, .pickleball, .boxing, .foosball, .tennis, .padel: return 3
        case .squash: return 5
        case .snooker: return 1
        // 抢 5：与手表端默认一致。
        case .eightBall: return 5
        default: return nil
        }
    }

    private static func defaultPointsPerSet(for gameType: GameType) -> Int? {
        switch gameType {
        case .pingpong: return 11
        case .badminton, .shuttlecock: return 21
        case .foosball: return 5
        default: return nil
        }
    }

    private static func defaultTieBreakPoints(for gameType: GameType) -> Int? {
        gameType == .tennis ? 7 : nil
    }
}

/// 对齐安卓 `SetupInputCorrection`：自定义输入不再红字报错 + 禁用「开始」，
/// 而是在开赛时把输入夹到合法区间，让「开始」始终可用。
///
/// 每条规则都返回**最终会传给引擎的值**，调用方不需要再二次判断合法性。
nonisolated enum SetupInputCorrection {
    /// 通用数字区间：空 / 非数字 / 0 都回落到 `fallback`。
    /// 0 视为「还没填」而不是「最小值 1」，否则用户清空后点开始会静默变成 1 局/1 分。
    static func numberInRange(_ raw: String?, _ range: ClosedRange<Int>, fallback: Int) -> Int {
        guard let parsed = Int(raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""),
              parsed > 0 else { return fallback }
        return min(max(parsed, range.lowerBound), range.upperBound)
    }

    /// 局数（1...99）。`oddOnly` 为 true 时向上取奇数（经典模式「五局三胜」这类赛制要求奇数局），
    /// 99 已是上限时回落到 99，避免夹到 100 越界。
    static func sets(_ raw: String?, oddOnly: Bool, fallback: Int) -> Int {
        let bounded = numberInRange(raw, 1...99, fallback: fallback)
        guard oddOnly, bounded.isMultiple(of: 2) else { return bounded }
        return bounded >= 99 ? 99 : bounded + 1
    }

    /// 每局分数：羽毛球/乒乓球 1...999，桌上足球 1...99。
    static func pointsPerSet(_ raw: String?, max: Int, fallback: Int) -> Int {
        numberInRange(raw, 1...max, fallback: fallback)
    }

    /// 桌上足球分差上限：必须不小于目标分、且不超过 99。
    /// 未开启「末局净胜两分」时没有上限，返回 nil。
    static func scoreCap(_ raw: String?, pointsPerSet: Int, enabled: Bool) -> Int? {
        guard enabled else { return nil }
        let lower = min(max(pointsPerSet, 1), 99)
        return numberInRange(raw, lower...99, fallback: lower)
    }

    /// 台球目标局/分：1...99。
    static func billiardsTarget(_ raw: String?, fallback: Int) -> Int {
        numberInRange(raw, 1...99, fallback: fallback)
    }

    /// 九球追分各项分值：1...99。
    static func nineBallPoint(_ raw: String?, fallback: Int) -> Int {
        numberInRange(raw, 1...99, fallback: fallback)
    }

    /// 拳击回合数：1...99（非预设时使用）。
    static func boxingRounds(_ raw: String?, fallback: Int) -> Int {
        numberInRange(raw, 1...99, fallback: fallback)
    }
}

extension SportsSetupResult {
    var archeryPlayers: [String]? {
        let names: [String?]
        switch competitionFormat {
        case .mixedDoubles:
            names = [team1Player1Name, team1Player2Name, team2Player1Name, team2Player2Name]
        case .team:
            names = [team1Player1Name, team1Player2Name, team1Player3Name,
                     team2Player1Name, team2Player2Name, team2Player3Name]
        default: return nil
        }
        return names.map { $0 ?? "" }
    }
}
