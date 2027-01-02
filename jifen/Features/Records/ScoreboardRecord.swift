//
//  ScoreboardRecord.swift
//  jifen
//
//  Scoreboard record data models
//

import Foundation
import RecordCore
import ScoreCore
import SessionCore

// Local matches and acknowledged room snapshots use the same record schema.
// Only the current rack keeps a pending handoff. A rematch restores the rules alone.
extension NineBallChaseState {
    var nineBallRecordExtras: [String: Any] {
        [
            "chaseRuleVersion": ruleVersion,
            "chaseRoundNumber": roundNumber,
            "chaseBreakerPlayer": breakerPlayer,
            "chaseInitialBreakerPlayer": initialBreakerPlayer,
            "chaseCurrentShooter": currentShooter as Any,
            "chaseHandoffDoubleEnabled": config.handoffDoubleEnabled as Any,
            "chasePendingHandoffFrom": pendingHandoffFrom as Any,
            "chasePendingHandoffTo": pendingHandoffTo as Any,
            "chasePendingHandoffRound": pendingHandoffRound as Any,
            "chasePlayerPoints": playerPoints,
            "chaseSmallGoldAllPay": config.smallGoldAllPay,
            "chaseGoldRetainsBreak": config.goldRetainsBreak,
            "chaseFolkBreakRule": config.effectiveFolkBreakRule.rawValue,
            "chaseRuleFamily": config.ruleFamily.rawValue,
            "chaseRackFouls": rackFouls,
            "chasePenaltyRules": config.penaltyRules?.jsonString as Any,
            "chaseShotBallCount": config.shotBallCount as Any,
            "chaseFolkRules": config.folkRules?.jsonString as Any
        ]
    }

    var nineBallRecordConfiguration: [String: Any] {
        [
            "playerCount": playerCount,
            "nineBallBigGold": config.bigGold,
            "nineBallSmallGold": config.smallGold,
            "nineBallGoldenNine": config.goldenNine,
            "nineBallNormalWin": config.normalWin,
            "nineBallBallInHand": config.ballInHand,
            "nineBallFoul": config.foul,
            "nineBallRuleVersion": ruleVersion,
            "nineBallRoundNumber": roundNumber,
            "nineBallBreakerPlayer": breakerPlayer,
            "nineBallSmallGoldAllPay": config.smallGoldAllPay,
            "nineBallGoldRetainsBreak": config.goldRetainsBreak,
            "nineBallFolkBreakRule": config.effectiveFolkBreakRule.rawValue,
            "nineBallRuleFamily": config.ruleFamily.rawValue,
            "nineBallPointScheme": config.pointScheme.rawValue,
            "nineBallHandoffEnabled": config.handoffEnabled,
            "nineBallHandoffDoubleEnabled": config.handoffDoubleEnabled as Any,
            "nineBallThirdFoul": config.thirdFoul,
            "nineBallBreakRule": config.breakRule.rawValue,
            "nineBallTotalRacks": config.totalRacks,
            "nineBallPenaltyRules": config.penaltyRules?.jsonString as Any,
            "nineBallShotBallCount": config.shotBallCount as Any,
            "nineBallFolkRules": config.folkRules?.jsonString as Any
        ]
    }
}

enum ScoreboardRecordStatus: String, Codable {
    case draft
    case abandoned
    case finished

    var isHistorical: Bool {
        self != .draft
    }
}

/// Stable winner identity for record schema v5.
///
/// `winner` remains in the payload as a legacy compatibility token. New code
/// must read this typed identity (or `resolvedWinnerIdentity`) so participant
/// names, localized labels, and screen placement never become identifiers.
// ScoreboardWinnerIdentity moved to RecordCore (M2): jifen reuses the shared
// definition; JSON encoding stays schema-v5 identical.


// MARK: - Scoreboard Record

struct ScoreboardRecord: Codable, Identifiable {
    static let currentSchemaVersion = 5

    var schemaVersion: Int = Self.currentSchemaVersion
    let id: String
    let gameType: GameType
    let startTime: Date
    var endTime: Date?
    var duration: TimeInterval?
    let team1Name: String
    let team2Name: String
    var team1FinalScore: Int
    var team2FinalScore: Int
    var team1SetScore: Int?
    var team2SetScore: Int?
    /// Legacy compatibility token. Schema v5 uses `winnerIdentity` as the
    /// authoritative value; old names and left/right/red/blue tokens remain
    /// readable through `resolvedWinnerIdentity`.
    var winner: String?
    var winnerIdentity: ScoreboardWinnerIdentity?
    var winnerTeamID: TeamID? {
        get { resolvedWinnerIdentity?.teamID }
        set {
            winnerIdentity = newValue.map(ScoreboardWinnerIdentity.team)
            winner = winnerIdentity?.legacyToken
        }
    }
    var actions: [String] // Simplified action strings
    /// Schema v4 actions. `actions` is retained for old clients and recovery.
    var detailedActions: [DetailedScoreAction]?
    var setResults: [RecordSetResult]?
    var totalScoreChanges: Int
    var extraData: [String: AnyCodable]?
    var projectConfiguration: [String: AnyCodable]?
    var stateSnapshot: Data?
    var syncMetadata: [String: String]?
    /// Optional user-authored local annotation. It is deliberately outside
    /// the score snapshot so editing it never changes replay semantics.
    var note: String?
    /// 本地语音笔记（相对路径 + 时长），与安卓 ScoreboardRecordVoiceNote 对齐。
    var voiceNote: ScoreboardRecordVoiceNote?
    /// 结果纠错留痕：改比分前的原始分值。nil 表示从未纠错。
    var correction: RecordScoreCorrection?
    var status: ScoreboardRecordStatus = .finished
    
    enum CodingKeys: String, CodingKey {
        case id
        case schemaVersion
        case gameType
        case startTime
        case endTime
        case duration
        case team1Name
        case team2Name
        case team1FinalScore
        case team2FinalScore
        case team1SetScore
        case team2SetScore
        case winner
        case winnerIdentity
        case actions
        case detailedActions
        case setResults
        case totalScoreChanges
        case extraData
        case projectConfiguration
        case stateSnapshot
        case syncMetadata
        case note
        case voiceNote
        case correction
        case status
    }

    init(
        id: String,
        gameType: GameType,
        startTime: Date,
        endTime: Date? = nil,
        duration: TimeInterval? = nil,
        team1Name: String,
        team2Name: String,
        team1FinalScore: Int,
        team2FinalScore: Int,
        team1SetScore: Int? = nil,
        team2SetScore: Int? = nil,
        winner: String? = nil,
        winnerIdentity: ScoreboardWinnerIdentity? = nil,
        actions: [String] = [],
        detailedActions: [DetailedScoreAction]? = nil,
        setResults: [RecordSetResult]? = nil,
        totalScoreChanges: Int,
        extraData: [String: AnyCodable]? = nil,
        projectConfiguration: [String: AnyCodable]? = nil,
        stateSnapshot: Data? = nil,
        syncMetadata: [String: String]? = nil,
        note: String? = nil,
        voiceNote: ScoreboardRecordVoiceNote? = nil,
        correction: RecordScoreCorrection? = nil,
        status: ScoreboardRecordStatus = .finished
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.id = id
        self.gameType = gameType
        self.startTime = startTime
        self.endTime = endTime
        self.duration = duration
        self.team1Name = team1Name
        self.team2Name = team2Name
        self.team1FinalScore = team1FinalScore
        self.team2FinalScore = team2FinalScore
        self.team1SetScore = team1SetScore
        self.team2SetScore = team2SetScore
        self.winnerIdentity = winnerIdentity
        self.winner = winner ?? winnerIdentity?.legacyToken
        self.actions = actions
        self.detailedActions = detailedActions
        self.setResults = setResults
        self.totalScoreChanges = totalScoreChanges
        self.extraData = extraData
        self.projectConfiguration = projectConfiguration
        self.stateSnapshot = stateSnapshot
        self.syncMetadata = syncMetadata
        self.note = note
        self.voiceNote = voiceNote
        self.correction = correction
        self.status = status
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        id = try container.decode(String.self, forKey: .id)
        gameType = try container.decode(GameType.self, forKey: .gameType)
        startTime = try container.decode(Date.self, forKey: .startTime)
        endTime = try container.decodeIfPresent(Date.self, forKey: .endTime)
        duration = try container.decodeIfPresent(TimeInterval.self, forKey: .duration)
        team1Name = try container.decode(String.self, forKey: .team1Name)
        team2Name = try container.decode(String.self, forKey: .team2Name)
        team1FinalScore = try container.decode(Int.self, forKey: .team1FinalScore)
        team2FinalScore = try container.decode(Int.self, forKey: .team2FinalScore)
        team1SetScore = try container.decodeIfPresent(Int.self, forKey: .team1SetScore)
        team2SetScore = try container.decodeIfPresent(Int.self, forKey: .team2SetScore)
        let decodedWinner = try container.decodeIfPresent(String.self, forKey: .winner)
        let decodedWinnerIdentity = try container.decodeIfPresent(ScoreboardWinnerIdentity.self, forKey: .winnerIdentity)
        winnerIdentity = decodedWinnerIdentity
        winner = decodedWinner ?? decodedWinnerIdentity?.legacyToken
        actions = try container.decodeIfPresent([String].self, forKey: .actions) ?? []
        detailedActions = try container.decodeIfPresent([DetailedScoreAction].self, forKey: .detailedActions)
        setResults = try container.decodeIfPresent([RecordSetResult].self, forKey: .setResults)
        totalScoreChanges = try container.decode(Int.self, forKey: .totalScoreChanges)
        extraData = try container.decodeIfPresent([String: AnyCodable].self, forKey: .extraData)
        projectConfiguration = try container.decodeIfPresent([String: AnyCodable].self, forKey: .projectConfiguration)
        stateSnapshot = try container.decodeIfPresent(Data.self, forKey: .stateSnapshot)
        syncMetadata = try container.decodeIfPresent([String: String].self, forKey: .syncMetadata)
        note = try container.decodeIfPresent(String.self, forKey: .note)
        voiceNote = try container.decodeIfPresent(ScoreboardRecordVoiceNote.self, forKey: .voiceNote)
        correction = try container.decodeIfPresent(RecordScoreCorrection.self, forKey: .correction)
        status = try container.decodeIfPresent(ScoreboardRecordStatus.self, forKey: .status) ?? .finished
    }
}

/// 结果纠错留痕：记录纠错前的原始比分，供详情页展示「原比分」与后续审计。
struct RecordScoreCorrection: Codable, Equatable {
    var correctedAt: Date
    var previousTeam1FinalScore: Int
    var previousTeam2FinalScore: Int
    var previousTeam1SetScore: Int?
    var previousTeam2SetScore: Int?
}

enum ScoreboardRecordCorrection {
    /// 结果纠错变换：修改最终比分/局分并按展示层级（局分优先，其次当局分，
    /// 平局无胜者）重算胜者。首次纠错把原始分值写入 `correction` 留痕；
    /// `stateSnapshot`、`detailedActions` 等回放语义字段保持原样。
    static func applied(
        to record: ScoreboardRecord,
        correctedAt: Date = Date(),
        team1FinalScore: Int,
        team2FinalScore: Int,
        team1SetScore: Int?,
        team2SetScore: Int?
    ) -> ScoreboardRecord {
        var corrected = record
        if corrected.correction == nil {
            corrected.correction = RecordScoreCorrection(
                correctedAt: correctedAt,
                previousTeam1FinalScore: record.team1FinalScore,
                previousTeam2FinalScore: record.team2FinalScore,
                previousTeam1SetScore: record.team1SetScore,
                previousTeam2SetScore: record.team2SetScore
            )
        }
        corrected.team1FinalScore = team1FinalScore
        corrected.team2FinalScore = team2FinalScore
        corrected.team1SetScore = team1SetScore
        corrected.team2SetScore = team2SetScore

        if let set1 = corrected.team1SetScore, let set2 = corrected.team2SetScore, set1 != set2 {
            corrected.winnerTeamID = set1 > set2 ? .team0 : .team1
        } else if team1FinalScore != team2FinalScore {
            corrected.winnerTeamID = team1FinalScore > team2FinalScore ? .team0 : .team1
        } else {
            corrected.winnerIdentity = nil
            corrected.winner = nil
        }
        return corrected
    }
}

/// 本地语音笔记元数据：只存相对路径与时长，音频文件由 ScoreboardRecordManager 管理。
struct ScoreboardRecordVoiceNote: Codable, Equatable {
    var relativePath: String
    var durationMs: Int
}

enum ScoreboardRecordVoiceNoteLimits {
    static let minimumDurationMs = 2_000
    static let maximumDurationMs = 60_000

    static func isDurationValid(_ durationMs: Int) -> Bool {
        durationMs >= minimumDurationMs && durationMs <= maximumDurationMs
    }
}

enum ScoreboardRecordNote {
    static let maximumUnicodeScalars = 300

    /// Trims whitespace first, then truncates only at Character boundaries.
    /// This preserves extended grapheme clusters such as emoji plus skin-tone
    /// modifiers and flags instead of splitting their scalar sequence.
    static func normalize(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var result = ""
        var scalarCount = 0
        for character in trimmed {
            let nextCount = character.unicodeScalars.count
            guard scalarCount + nextCount <= maximumUnicodeScalars else { break }
            result.append(character)
            scalarCount += nextCount
        }
        return result.isEmpty ? nil : result
    }
}

/// Current-format state for scoreboards that do not yet use a `ScoreSession`
/// reducer. This is deliberately separate from `ScoreboardRecord`: resumable
/// state is not a history record and never enters the finished-record store.
struct ManualScoreboardResumeState: Codable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let recordId: String
    let gameType: GameType
    let scoreCoreGameType: ScoreCore.GameType
    let startTime: Date
    let updatedAt: Date
    let team1Name: String
    let team2Name: String
    var team1FinalScore: Int
    var team2FinalScore: Int
    var team1SetScore: Int?
    var team2SetScore: Int?
    var winner: String?
    var winnerIdentity: ScoreboardWinnerIdentity?
    var actions: [String]
    var detailedActions: [DetailedScoreAction]?
    var setResults: [RecordSetResult]?
    var totalScoreChanges: Int
    var extraData: [String: AnyCodable]?
    var projectConfiguration: [String: AnyCodable]?
    var stateSnapshot: Data?

    var id: String { recordId }

    init(record: ScoreboardRecord, scoreCoreGameType: ScoreCore.GameType) {
        schemaVersion = Self.currentSchemaVersion
        recordId = record.id
        gameType = record.gameType
        self.scoreCoreGameType = scoreCoreGameType
        startTime = record.startTime
        updatedAt = record.endTime ?? Date()
        team1Name = record.team1Name
        team2Name = record.team2Name
        team1FinalScore = record.team1FinalScore
        team2FinalScore = record.team2FinalScore
        team1SetScore = record.team1SetScore
        team2SetScore = record.team2SetScore
        winner = record.winner
        winnerIdentity = record.winnerIdentity
        actions = record.actions
        detailedActions = record.detailedActions
        setResults = record.setResults
        totalScoreChanges = record.totalScoreChanges
        extraData = record.extraData
        projectConfiguration = record.projectConfiguration
        stateSnapshot = record.stateSnapshot
    }
}

// MARK: - Scoreboard Record Summary

struct ScoreboardRecordSummary: Codable, Identifiable, Equatable {
    let id: String
    let gameType: GameType
    let timestamp: TimeInterval
    var duration: TimeInterval?
    let team1Name: String
    let team2Name: String
    let team1FinalScore: Int
    let team2FinalScore: Int
    var team1SetScore: Int?
    var team2SetScore: Int?
    var winner: String?
    var winnerIdentity: ScoreboardWinnerIdentity?
    var extraData: [String: AnyCodable]?
    var projectConfiguration: [String: AnyCodable]?
    /// Carries the snapshot-derived version into list rows without changing the record.
    var nineBallRuleVersion: Int? = nil
    /// Exact ScoreCore type for mode-aware labels and filters. App `GameType`
    /// intentionally keeps its historical family-level raw values.
    var scoreCoreGameTypeRawValue: String?
    /// Account-independent identity metadata; list filtering never opens full records.
    var personalRecordSeatNames: [String: String]?
    var groupGameID: String?
    /// Missing in older indexes and cloud payloads, which were all finished.
    var status: ScoreboardRecordStatus = .finished
    /// Unfinished rows without a recoverable current-format snapshot stay
    /// visible but cannot be resumed, finished or edited.
    var readOnlyDraft: Bool?
    /// Last durable progress time for a live draft (updatedAt of its snapshot).
    var lastProgressAt: TimeInterval?

    var isDraft: Bool { status == .draft }
    var isResumableDraft: Bool { status == .draft && readOnlyDraft != true }
    var isReadOnlyDraft: Bool { status == .draft && readOnlyDraft == true }
    /// 提前结束并保存标记，供列表/详情/分享从摘要直接读取。
    var endedEarly: Bool { ScoreboardRecord.readEndedEarly(extraData) }
    var winnerSuppressed: Bool {
        ScoreboardRecord.readBoolFlag(extraData, key: MatchEndSession.winnerSuppressedKey)
    }

    enum CodingKeys: String, CodingKey {
        case id, gameType, timestamp, duration, team1Name, team2Name
        case team1FinalScore, team2FinalScore, team1SetScore, team2SetScore
        case winner, winnerIdentity, extraData, projectConfiguration
        case nineBallRuleVersion, scoreCoreGameTypeRawValue
        case personalRecordSeatNames, groupGameID
        case status, readOnlyDraft, lastProgressAt
    }

    init(
        id: String,
        gameType: GameType,
        timestamp: TimeInterval,
        duration: TimeInterval? = nil,
        team1Name: String,
        team2Name: String,
        team1FinalScore: Int,
        team2FinalScore: Int,
        team1SetScore: Int? = nil,
        team2SetScore: Int? = nil,
        winner: String? = nil,
        winnerIdentity: ScoreboardWinnerIdentity? = nil,
        extraData: [String: AnyCodable]? = nil,
        projectConfiguration: [String: AnyCodable]? = nil,
        nineBallRuleVersion: Int? = nil,
        scoreCoreGameTypeRawValue: String? = nil,
        personalRecordSeatNames: [String: String]? = nil,
        groupGameID: String? = nil,
        status: ScoreboardRecordStatus = .finished,
        readOnlyDraft: Bool? = nil,
        lastProgressAt: TimeInterval? = nil
    ) {
        self.id = id
        self.gameType = gameType
        self.timestamp = timestamp
        self.duration = duration
        self.team1Name = team1Name
        self.team2Name = team2Name
        self.team1FinalScore = team1FinalScore
        self.team2FinalScore = team2FinalScore
        self.team1SetScore = team1SetScore
        self.team2SetScore = team2SetScore
        self.winner = winner
        self.winnerIdentity = winnerIdentity
        self.extraData = extraData
        self.projectConfiguration = projectConfiguration
        self.nineBallRuleVersion = nineBallRuleVersion
        self.scoreCoreGameTypeRawValue = scoreCoreGameTypeRawValue
        self.personalRecordSeatNames = personalRecordSeatNames
        self.groupGameID = groupGameID
        self.status = status
        self.readOnlyDraft = readOnlyDraft
        self.lastProgressAt = lastProgressAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        gameType = try c.decode(GameType.self, forKey: .gameType)
        timestamp = try c.decode(TimeInterval.self, forKey: .timestamp)
        duration = try c.decodeIfPresent(TimeInterval.self, forKey: .duration)
        team1Name = try c.decode(String.self, forKey: .team1Name)
        team2Name = try c.decode(String.self, forKey: .team2Name)
        team1FinalScore = try c.decode(Int.self, forKey: .team1FinalScore)
        team2FinalScore = try c.decode(Int.self, forKey: .team2FinalScore)
        team1SetScore = try c.decodeIfPresent(Int.self, forKey: .team1SetScore)
        team2SetScore = try c.decodeIfPresent(Int.self, forKey: .team2SetScore)
        winner = try c.decodeIfPresent(String.self, forKey: .winner)
        winnerIdentity = try c.decodeIfPresent(ScoreboardWinnerIdentity.self, forKey: .winnerIdentity)
        extraData = try c.decodeIfPresent([String: AnyCodable].self, forKey: .extraData)
        projectConfiguration = try c.decodeIfPresent([String: AnyCodable].self, forKey: .projectConfiguration)
        nineBallRuleVersion = try c.decodeIfPresent(Int.self, forKey: .nineBallRuleVersion)
        scoreCoreGameTypeRawValue = try c.decodeIfPresent(String.self, forKey: .scoreCoreGameTypeRawValue)
        personalRecordSeatNames = try c.decodeIfPresent([String: String].self, forKey: .personalRecordSeatNames)
        groupGameID = try c.decodeIfPresent(String.self, forKey: .groupGameID)
        status = try c.decodeIfPresent(ScoreboardRecordStatus.self, forKey: .status) ?? .finished
        readOnlyDraft = try c.decodeIfPresent(Bool.self, forKey: .readOnlyDraft)
        lastProgressAt = try c.decodeIfPresent(TimeInterval.self, forKey: .lastProgressAt)
    }
    
    /// The full local date is used for grouping. Year elision is a display rule.
    var date: String {
        RecordDateFormatters.string(Date(timeIntervalSince1970: timestamp), format: "yyyy-MM-dd")
    }

    /// Wall-clock label rendered with the current time zone, never stored.
    var time: String {
        RecordDateFormatters.string(Date(timeIntervalSince1970: timestamp), format: "HH:mm")
    }

    // Convert from full record
    init(from record: ScoreboardRecord) {
        self.id = record.id
        self.gameType = record.gameType
        self.timestamp = record.startTime.timeIntervalSince1970
        self.duration = record.duration
        self.team1Name = record.team1Name
        self.team2Name = record.team2Name
        self.team1FinalScore = record.team1FinalScore
        self.team2FinalScore = record.team2FinalScore
        self.team1SetScore = record.team1SetScore
        self.team2SetScore = record.team2SetScore
        self.winner = record.winner
        self.winnerIdentity = record.winnerIdentity
        self.extraData = record.extraData
        self.projectConfiguration = record.projectConfiguration
        self.nineBallRuleVersion = record.gameType == .nineBall ? record.nineBallRuleVersion : nil
        self.scoreCoreGameTypeRawValue = record.resolvedScoreCoreGameType?.rawValue
        self.personalRecordSeatNames = record.groupMatchContext == nil
            ? Dictionary(uniqueKeysWithValues: PersonalRecordAdapter.seatDescriptors(record).map { ($0.id, $0.name) }) : [:]
        self.groupGameID = record.groupMatchContext?.gameID ?? record.billiardsSource?.gameID
        self.status = record.status
        self.readOnlyDraft = nil
        self.lastProgressAt = record.endTime?.timeIntervalSince1970
    }
    
    // Equatable conformance
    //
    // Rows are compared by value, not just by identity: a corrected score, a
    // renamed participant or a changed seat keeps the same record id, and an
    // id-only comparison would let SwiftUI (and `onChange`) keep rendering the
    // stale row. `note` is intentionally absent - written text notes are not
    // part of the list summary.
    static func == (lhs: ScoreboardRecordSummary, rhs: ScoreboardRecordSummary) -> Bool {
        lhs.id == rhs.id
            && lhs.gameType == rhs.gameType
            && lhs.timestamp == rhs.timestamp
            && lhs.duration == rhs.duration
            && lhs.team1Name == rhs.team1Name
            && lhs.team2Name == rhs.team2Name
            && lhs.team1FinalScore == rhs.team1FinalScore
            && lhs.team2FinalScore == rhs.team2FinalScore
            && lhs.team1SetScore == rhs.team1SetScore
            && lhs.team2SetScore == rhs.team2SetScore
            && lhs.winner == rhs.winner
            && lhs.winnerIdentity == rhs.winnerIdentity
            && lhs.extraData == rhs.extraData
            && lhs.projectConfiguration == rhs.projectConfiguration
            && lhs.nineBallRuleVersion == rhs.nineBallRuleVersion
            && lhs.scoreCoreGameTypeRawValue == rhs.scoreCoreGameTypeRawValue
            && lhs.personalRecordSeatNames == rhs.personalRecordSeatNames
            && lhs.groupGameID == rhs.groupGameID
            && lhs.status == rhs.status
            && lhs.readOnlyDraft == rhs.readOnlyDraft
            && lhs.lastProgressAt == rhs.lastProgressAt
    }
}

// MARK: - Scoreboard Record Group

struct ScoreboardRecordGroup: Identifiable {
    let id: String
    let date: String
    let displayDate: String
    var records: [ScoreboardRecordSummary]
}

// MARK: - Multi-participant record display

struct ScoreboardRecordParticipant: Equatable {
    let name: String
    let score: Int
}

extension ScoreboardRecord {
    var nineBallRuleVersion: Int {
        NineBallRecordRuleVersionPolicy.resolve(
            extraData: extraData,
            projectConfiguration: projectConfiguration,
            stateSnapshot: stateSnapshot
        )
    }

    var isLegacyNineBallRecord: Bool {
        gameType == .nineBall && nineBallRuleVersion < 2
    }

    /// Standalone or linked finishes that originated on Apple Watch.
    var isSyncedFromWatch: Bool {
        if let syncFrom = extraData?["syncFrom"]?.value as? String, syncFrom == "watch" {
            return true
        }
        return false
    }

    /// 提前结束并保存的正式记录（extraData.endedEarly = true）。旧记录缺省 false。
    var endedEarly: Bool { Self.readEndedEarly(extraData) }

    /// 草稿正式归档后没有明确胜者时，禁止按分差推断胜者（extraData.winnerSuppressed）。
    var winnerSuppressed: Bool {
        Self.readBoolFlag(extraData, key: MatchEndSession.winnerSuppressedKey)
    }

    static func readEndedEarly(_ extraData: [String: AnyCodable]?) -> Bool {
        if readBoolFlag(extraData, key: MatchEndSession.endedEarlyKey) {
            return true
        }
        return readDouniuEndedEarly(extraData)
    }

    /// 兼容仅写 `douniu.endReason == "early"` 的旧记录或外部导入记录；
    /// 抓兔子（rabbit）的 `endedReason` 只表示单局结算方式，不算整场提前结束。
    private static func readDouniuEndedEarly(_ extraData: [String: AnyCodable]?) -> Bool {
        guard let rawDouniu = extraData?["douniu"]?.value else { return false }
        let reason: String?
        if let dict = rawDouniu as? [String: Any] {
            reason = (dict["endReason"] as? AnyCodable)?.value as? String ?? dict["endReason"] as? String
        } else if let dict = rawDouniu as? [String: AnyCodable] {
            reason = dict["endReason"]?.value as? String
        } else {
            reason = nil
        }
        return reason == "early"
    }

    static func readBoolFlag(_ extraData: [String: AnyCodable]?, key: String) -> Bool {
        guard let raw = extraData?[key]?.value else { return false }
        if let value = raw as? Bool { return value }
        if let number = raw as? NSNumber { return number.boolValue }
        return false
    }

    var displayParticipants: [ScoreboardRecordParticipant] {
        scoreboardRecordParticipants(gameType: gameType, from: extraData)
    }

    /// Schema-v5 winner first, followed by lossless project state and finally
    /// legacy tokens/names. Ambiguous names intentionally resolve to nil.
    var resolvedWinnerIdentity: ScoreboardWinnerIdentity? {
        // 提前结束只保留比分与流水，不判定比赛胜者。
        if endedEarly || winnerSuppressed { return nil }
        // In a drawn series the snapshot (or an older saved winner) describes only the last game.
        if (gameType == .guandan || gameType == .shengji), team1FinalScore == team2FinalScore,
           CardSeriesRecordCodec.isDraw(extraData?["cardRounds"]) { return nil }
        if let winnerIdentity { return winnerIdentity }

        switch gameType {
        case .guandan:
            let state = stateSnapshot.flatMap { data in
                (try? JSONDecoder().decode(GuandanResumeState.self, from: data))?.state
                    ?? ReducerScoreboardRecordPersistence.decodeSnapshot(data, as: GuandanMatchState.self)?.state
            }
            if let state,
               let winner = state.finalWinner {
                return .team(winner == .red ? .team0 : .team1)
            }
            // 跨端回退：安卓记录无 stateSnapshot blob，但 extraData 已摊平 guandanFinalWinner
            // （"red"/"blue"，与安卓 sideToRb 取值一致），据此恢复胜者身份。
            if let finalWinnerRaw = scoreboardString(mergedProjectConfiguration["guandanFinalWinner"]),
               finalWinnerRaw == "red" || finalWinnerRaw == "blue" {
                return .team(finalWinnerRaw == "red" ? .team0 : .team1)
            }
        case .shengji:
            if let stateSnapshot,
               let state = ReducerScoreboardRecordPersistence.decodeSnapshot(
                   stateSnapshot,
                   as: ShengjiTierState.self
               )?.state,
               let winner = state.winnerSide {
                return .team(winner == .left ? .team0 : .team1)
            }
        case .doudizhu:
            break
        default:
            break
        }

        if let stableIdentity = ScoreboardWinnerIdentity.fromStableLegacyToken(winner) {
            return stableIdentity
        }

        let participants = winnerResolutionParticipants
        if !participants.isEmpty {
            if let index = uniqueLeaderIndex(participants.map(\.score)) {
                return .participant(index: index)
            }
            if let rawWinner = normalizedLegacyWinner,
               let index = uniqueIndex(in: participants.map(\.name), matching: rawWinner) {
                return .participant(index: index)
            }
            return nil
        }

        guard let rawWinner = normalizedLegacyWinner else { return nil }
        if rawWinner == team1Name, rawWinner != team2Name { return .team(.team0) }
        if rawWinner == team2Name, rawWinner != team1Name { return .team(.team1) }
        return nil
    }

    var resolvedWinnerName: String? {
        switch resolvedWinnerIdentity {
        case .team(.team0): return team1Name
        case .team(.team1): return team2Name
        case .participant(let index):
            let participants = winnerResolutionParticipants
            return participants.indices.contains(index) ? participants[index].name : nil
        case nil:
            return nil
        }
    }

    var resolvedWinnerRecordTeam: RecordTeam? {
        resolvedWinnerIdentity?.recordTeam
    }

    private var normalizedLegacyWinner: String? {
        guard let value = winner?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }

    private var winnerResolutionParticipants: [ScoreboardRecordParticipant] {
        let participants = displayParticipants
        guard participants.isEmpty,
              gameType == .doudizhu,
              let stateSnapshot,
              let state = try? JSONDecoder().decode(DoudizhuResumeState.self, from: stateSnapshot) else {
            return participants
        }
        return state.names.indices.map { index in
            ScoreboardRecordParticipant(
                name: state.names[index],
                score: state.scores.indices.contains(index) ? state.scores[index] : 0
            )
        }
    }

    var mergedProjectConfiguration: [String: AnyCodable] {
        var result = extraData ?? [:]
        for (key, value) in projectConfiguration ?? [:] {
            result[key] = value
        }
        return result
    }

    /// 黑八双人抢局让球配置；旧记录缺失/非法按关闭处理。
    var eightBallBallHandicap: EightBallBallHandicap? {
        guard gameType == .eightBall else { return nil }
        let data = mergedProjectConfiguration
        return EightBallBallHandicapNormalizer.normalize(
            beneficiaryRaw: scoreboardString(data["eightBallBallHandicapBeneficiary"]),
            methodRaw: scoreboardString(data["eightBallBallHandicapMethod"]),
            count: scoreboardInt(data["eightBallBallHandicapCount"]),
            pickerRaw: scoreboardString(data["eightBallBallHandicapPicker"])
        )
    }

    var threeBasketballOvertimeStartScore: Int? {
        guard gameType == .threeBasketball, status == .finished else { return nil }
        let data = mergedProjectConfiguration
        if data["basketballIsOT"]?.value as? Bool == true,
           let score = scoreboardInt(data["basketballOTStartScore"]), score >= 0 {
            return score
        }
        guard let stateSnapshot,
              let state = (try? JSONDecoder().decode(BasketballOvertimeRecordSnapshot.self, from: stateSnapshot))?.state,
              state.isOvertime,
              let score = state.overtimeStartScore, score >= 0 else { return nil }
        return score
    }

    var tennisSnapshotState: TennisMatchState? {
        guard gameType == .tennis, let stateSnapshot else { return nil }
        return Self.inferTennisState(from: stateSnapshot)
    }

    var tennisSetScoringMode: TennisSetScoringMode? {
        guard gameType == .tennis else { return nil }
        if let raw = scoreboardString(mergedProjectConfiguration["setScoringMode"]),
           let mode = TennisSetScoringMode(rawValue: raw) {
            return mode
        }
        return tennisSnapshotState?.rules.setScoringMode
    }

    var tennisTieBreakPoints: Int? {
        guard gameType == .tennis else { return nil }
        return scoreboardInt(mergedProjectConfiguration["tieBreakPoints"])
            ?? tennisSnapshotState?.rules.tieBreakPoints
    }

    var isTennisTiebreakOnly: Bool {
        tennisSetScoringMode == .tiebreakOnly
    }

    /// Tiebreak-only tennis has no games layer. Old records may still contain
    /// zero-valued set-score fields, but they must not be presented as Games.
    var shouldDisplaySecondaryScore: Bool {
        guard gameType != .softTennis, !isTennisTiebreakOnly,
              let left = team1SetScore, let right = team2SetScore else { return false }
        return ScoreboardRecordScoreHierarchy.hasVisibleSetScore(
            gameType: gameType,
            left: left,
            right: right,
            finalLeft: team1FinalScore,
            finalRight: team2FinalScore
        )
    }

    /// 详情页与分享卡片的"大比分"优先展示局分（几局几胜）或盘分（网球几盘几胜）；
    /// 当记录没有局分结构（如台球/篮球/简单计分，或网球仅抢七）时退回小分/总分。
    /// 与 `shouldDisplaySecondaryScore` 共用同一判定，保证大比分与历史副标题语义一致。
    var primaryScore: (left: Int, right: Int, usesSetScore: Bool) {
        if gameType == .softTennis {
            if status == .draft,
               let left = scoreboardInt(mergedProjectConfiguration["leftGames"]),
               let right = scoreboardInt(mergedProjectConfiguration["rightGames"]) {
                return (left, right, false)
            }
            return (team1FinalScore, team2FinalScore, false)
        }
        if shouldDisplaySecondaryScore,
           let leftSets = team1SetScore,
           let rightSets = team2SetScore {
            return (leftSets, rightSets, true)
        }
        return (team1FinalScore, team2FinalScore, false)
    }

    var resolvedScoreCoreGameType: ScoreCore.GameType? {
        let configuration = mergedProjectConfiguration
        if let raw = scoreboardString(configuration[ScoreboardRecordConfiguration.Key.scoreCoreGameType]),
           let type = ScoreCore.GameType(rawValue: raw) {
            return type
        }
        if let singles = scoreboardBool(configuration[ScoreboardRecordConfiguration.Key.isSingles]) {
            return gameType.scoreCoreGameType(isSingles: singles)
        }
        if let doubles = scoreboardBool(configuration["isDoubles"]) {
            return gameType.scoreCoreGameType(isSingles: !doubles)
        }
        if let stateSnapshot, let inferred = Self.inferScoreCoreGameType(from: stateSnapshot, family: gameType) {
            return inferred
        }
        return gameType.supportsSinglesAndDoubles ? nil : gameType.scoreCoreGameType
    }

    var competitionDisplayName: String {
        if gameType == .snooker, scoreboardBool(mergedProjectConfiguration["isSingles"]) == false {
            return gameType.displayName + " · " + NSLocalizedString("pair_title", comment: "")
        }
        if gameType == .eightBall, let name = PoolRabbitRecordSupport.displayName(extraData: extraData) {
            return name
        }
        if gameType == .eightBall, let name = PairDoublesRecordSupport.displayName(extraData: extraData) {
            return name
        }
        if gameType == .eightBall, let name = ThreePoolRecordDecoder.displayName(extraData: extraData) {
            return name
        }
        if gameType == .douniu, let name = DouniuSession.displayName(for: self) {
            return name
        }
        let name = resolvedScoreCoreGameType?.scoreboardDisplayName ?? gameType.displayName
        guard gameType == .nineBall,
              let mode = NineBallRecordReplay.shotMode(extraData: extraData, configuration: projectConfiguration) else {
            return name
        }
        return "\(name) · \(mode)"
    }

    var configuredMatchTitle: String? {
        guard gameType == .snooker else { return nil }
        return ScoreboardMatchTitlePolicy.sanitize(
            scoreboardString(mergedProjectConfiguration["matchTitle"])
        )
    }

    var displayMatchTitle: String {
        if let configuredMatchTitle { return configuredMatchTitle }
        let names = displayParticipants.map(\.name)
        return names.isEmpty ? "\(team1Name) vs \(team2Name)" : names.joined(separator: " vs ")
    }

    func displayScore(separator: String = " : ") -> String {
        if let labels = CardRecordRankDisplay.summaryLabels(
            gameType: gameType,
            extraData: extraData,
            status: status,
            team1Score: team1FinalScore,
            team2Score: team2FinalScore
        ) {
            return "\(labels.left)\(separator)\(labels.right)"
        }
        if let hierarchy = hierarchyScoreLine(separator: separator) {
            return hierarchy
        }
        return finalScoreLine(separator: separator)
    }

    /// Points-only line ("当局分"). Resume payloads keep this level because the
    /// user is resuming the game in progress, not the finished sets.
    func finalScoreLine(separator: String = " : ") -> String {
        let scores = displayParticipants.map { String($0.score) }
        return scores.isEmpty ? "\(team1FinalScore)\(separator)\(team2FinalScore)" : scores.joined(separator: separator)
    }

    /// Result display hierarchy aligned with Android `ScoreboardRecordDisplay`:
    /// 盘分/局分 first, falling back to 当局分 ("依次下降").
    func hierarchyScoreLine(separator: String = " : ") -> String? {
        ScoreboardRecordScoreHierarchy.line(
            gameType: gameType,
            team1SetScore: team1SetScore,
            team2SetScore: team2SetScore,
            team1FinalScore: team1FinalScore,
            team2FinalScore: team2FinalScore,
            isTennisTiebreakOnly: isTennisTiebreakOnly,
            separator: separator
        )
    }
}

extension ScoreboardRecordSummary {
    var isLegacyNineBallRecord: Bool {
        gameType == .nineBall && (nineBallRuleVersion ?? NineBallRecordRuleVersionPolicy.resolve(
            extraData: extraData,
            projectConfiguration: projectConfiguration
        )) < 2
    }

    var isSyncedFromWatch: Bool {
        if let syncFrom = extraData?["syncFrom"]?.value as? String, syncFrom == "watch" {
            return true
        }
        return false
    }

    var displayParticipants: [ScoreboardRecordParticipant] {
        scoreboardRecordParticipants(gameType: gameType, from: extraData)
    }

    var resolvedWinnerIdentity: ScoreboardWinnerIdentity? {
        // 提前结束只保留比分与流水，不判定比赛胜者。
        if endedEarly || winnerSuppressed { return nil }
        // In a drawn series the snapshot (or an older saved winner) describes only the last game.
        if (gameType == .guandan || gameType == .shengji), team1FinalScore == team2FinalScore,
           CardSeriesRecordCodec.isDraw(extraData?["cardRounds"]) { return nil }
        if let winnerIdentity { return winnerIdentity }
        let rawWinner = winner?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let stableIdentity = ScoreboardWinnerIdentity.fromStableLegacyToken(rawWinner) {
            return stableIdentity
        }

        let participants = displayParticipants
        if !participants.isEmpty {
            if let index = uniqueLeaderIndex(participants.map(\.score)) {
                return .participant(index: index)
            }
            if let rawWinner, !rawWinner.isEmpty,
               let index = uniqueIndex(in: participants.map(\.name), matching: rawWinner) {
                return .participant(index: index)
            }
            return nil
        }

        guard let rawWinner, !rawWinner.isEmpty else { return nil }
        if rawWinner == team1Name, rawWinner != team2Name { return .team(.team0) }
        if rawWinner == team2Name, rawWinner != team1Name { return .team(.team1) }
        return nil
    }

    var resolvedWinnerName: String? {
        switch resolvedWinnerIdentity {
        case .team(.team0): return team1Name
        case .team(.team1): return team2Name
        case .participant(let index):
            let participants = displayParticipants
            return participants.indices.contains(index) ? participants[index].name : nil
        case nil:
            return nil
        }
    }

    var mergedProjectConfiguration: [String: AnyCodable] {
        var result = extraData ?? [:]
        for (key, value) in projectConfiguration ?? [:] {
            result[key] = value
        }
        return result
    }

    var resolvedScoreCoreGameType: ScoreCore.GameType? {
        let configuration = mergedProjectConfiguration
        if let scoreCoreGameTypeRawValue,
           let type = ScoreCore.GameType(rawValue: scoreCoreGameTypeRawValue) {
            return type
        }
        if let raw = scoreboardString(configuration[ScoreboardRecordConfiguration.Key.scoreCoreGameType]),
           let type = ScoreCore.GameType(rawValue: raw) {
            return type
        }
        if let singles = scoreboardBool(configuration[ScoreboardRecordConfiguration.Key.isSingles]) {
            return gameType.scoreCoreGameType(isSingles: singles)
        }
        if let doubles = scoreboardBool(configuration["isDoubles"]) {
            return gameType.scoreCoreGameType(isSingles: !doubles)
        }
        return gameType.supportsSinglesAndDoubles ? nil : gameType.scoreCoreGameType
    }

    var competitionDisplayName: String {
        if gameType == .snooker, scoreboardBool(mergedProjectConfiguration["isSingles"]) == false {
            return gameType.displayName + " · " + NSLocalizedString("pair_title", comment: "")
        }
        if gameType == .eightBall, let name = PoolRabbitRecordSupport.displayName(extraData: extraData) {
            return name
        }
        if gameType == .eightBall, let name = PairDoublesRecordSupport.displayName(extraData: extraData) {
            return name
        }
        if gameType == .eightBall, let name = ThreePoolRecordDecoder.displayName(extraData: extraData) {
            return name
        }
        if gameType == .douniu {
            let nested = extraData?["douniu"]?.value as? [String: Any]
            let mode = (nested?["mode"] as? String) ?? "duel"
            if mode == "wheel" {
                let count = (nested?["playerCount"] as? Int) ?? 3
                return String(format: NSLocalizedString("douniu_record_title_wheel", value: "斗牛 · %d 人车轮战", comment: "Douniu wheel record title"), count)
            }
            return NSLocalizedString("douniu_record_title_duel", value: "斗牛 · 1V1", comment: "Douniu duel record title")
        }
        let name = resolvedScoreCoreGameType?.scoreboardDisplayName ?? gameType.displayName
        guard gameType == .nineBall,
              let mode = NineBallRecordReplay.shotMode(extraData: extraData, configuration: projectConfiguration) else {
            return name
        }
        return "\(name) · \(mode)"
    }

    var configuredMatchTitle: String? {
        guard gameType == .snooker else { return nil }
        return ScoreboardMatchTitlePolicy.sanitize(
            scoreboardString(mergedProjectConfiguration["matchTitle"])
        )
    }

    var displayMatchTitle: String {
        if let configuredMatchTitle { return configuredMatchTitle }
        let names = displayParticipants.map(\.name)
        return names.isEmpty ? "\(team1Name) vs \(team2Name)" : names.joined(separator: " vs ")
    }

    func displayScore(separator: String = " : ") -> String {
        if let labels = CardRecordRankDisplay.summaryLabels(
            gameType: gameType,
            extraData: extraData,
            status: status,
            team1Score: team1FinalScore,
            team2Score: team2FinalScore
        ) {
            return "\(labels.left)\(separator)\(labels.right)"
        }
        if let left = team1SetScore, let right = team2SetScore,
           let hierarchy = ScoreboardRecordScoreHierarchy.line(
               gameType: gameType,
               team1SetScore: left,
               team2SetScore: right,
               team1FinalScore: team1FinalScore,
               team2FinalScore: team2FinalScore,
               isTennisTiebreakOnly: scoreboardString(mergedProjectConfiguration["setScoringMode"]) == TennisSetScoringMode.tiebreakOnly.rawValue,
               separator: separator
           ) {
            return hierarchy
        }
        let scores = displayParticipants.map { String($0.score) }
        return scores.isEmpty ? "\(team1FinalScore)\(separator)\(team2FinalScore)" : scores.joined(separator: separator)
    }
}

/// Shared result-score hierarchy, mirrored from Android
/// `helpers/ScoreboardRecordDisplay.kt`: racket/volley families show the
/// 盘分/局分 level when it is populated, otherwise fall back to 当局分.
enum ScoreboardRecordScoreHierarchy {
    static func prefersSetScore(_ gameType: GameType) -> Bool {
        switch gameType {
        case .badminton, .shuttlecock, .squash, .padel,
             .pingpong, .volleyball, .airVolleyball, .beachVolleyball,
             .tennis, .pickleball, .foosball, .archery, .snooker:
            return true
        default:
            return false
        }
    }

    /// Mirrors Android `ScoreboardRecordDisplay.hasVisibleSetScore` and
    /// HarmonyOS `ScoreboardRecordShareCard.getMainScoreLabels`: archery and
    /// snooker always show their set/frame score, while other projects hide a
    /// zero-valued set row for an in-progress match and keep showing points.
    static func hasVisibleSetScore(
        gameType: GameType,
        left: Int,
        right: Int,
        finalLeft: Int,
        finalRight: Int
    ) -> Bool {
        guard prefersSetScore(gameType) else { return false }
        if gameType == .archery || gameType == .snooker { return true }
        return left + right > 0 || finalLeft + finalRight == 0
    }

    static func line(
        gameType: GameType,
        team1SetScore: Int?,
        team2SetScore: Int?,
        team1FinalScore: Int,
        team2FinalScore: Int,
        isTennisTiebreakOnly: Bool,
        separator: String
    ) -> String? {
        guard !isTennisTiebreakOnly,
              let left = team1SetScore, let right = team2SetScore else { return nil }
        guard hasVisibleSetScore(
            gameType: gameType,
            left: left,
            right: right,
            finalLeft: team1FinalScore,
            finalRight: team2FinalScore
        ) else { return nil }
        return "\(left)\(separator)\(right)"
    }
}

struct SnookerDoublesRecordStats {
    let names: [String]
    let points: [Int]
    let personalHighBreaks: [Int]?
    let teamHighBreaks: [Int]?

    init?(_ record: ScoreboardRecord) {
        guard record.gameType == .snooker else { return nil }
        let data = record.mergedProjectConfiguration
        guard let names = data["snookerPlayers"]?.value as? [String], names.count == 4,
              let points = data["snookerPoints"]?.value as? [Int], points.count == 4 else { return nil }
        self.names = names
        self.points = points
        // Alternate shots build a joint break. Attributing it to one partner
        // would be misleading, including in old records with four zeroes.
        let personal = data["snookerHighestBreak"]?.value as? [Int]
        personalHighBreaks = scoreboardBool(data["snookerByShot"]) != true && personal?.count == 4 ? personal : nil
        if let team = data["snookerTeamHighBreaks"]?.value as? [Int], team.count == 2 {
            teamHighBreaks = team
        } else if let values = personalHighBreaks {
            teamHighBreaks = [max(values[0], values[1]), max(values[2], values[3])]
        } else {
            teamHighBreaks = nil
        }
    }
}

enum ScoreboardRecordConfiguration {
    /// Seat order is logical red then blue, irrespective of the physical screen side.
    static func archeryRoster(_ data: [String: AnyCodable], format: CompetitionFormat?) -> [String]? {
        let count = format == .team ? 3 : format == .mixedDoubles ? 2 : 0
        guard count > 0 else { return nil }
        let configured = (1...2).flatMap { side in
            (1...count).compactMap { seat in scoreboardString(data["team\(side)Player\(seat)Name"]) }
        }
        if configured.count == count * 2 { return configured }
        if let names = data["teamCourtPlayers"]?.value as? [String], names.count == count * 2 { return names }
        guard let red = data["archeryTeam0Players"]?.value as? [String], red.count == count,
              let blue = data["archeryTeam1Players"]?.value as? [String], blue.count == count else { return nil }
        return red + blue
    }

    enum Key {
        static let scoreCoreGameType = "scoreCoreGameType"
        static let isSingles = "isSingles"
    }

    static func rally(
        gameType: ScoreCore.GameType,
        state: RallyMatchState,
        voiceAnnouncement: Bool,
        showMatchTime: Bool = false,
        competitionFormat: CompetitionFormat? = nil,
        competitionPlayerNames: [String]? = nil
    ) -> [String: AnyCodable] {
        let rules = state.rules
        var result: [String: AnyCodable] = [
            Key.scoreCoreGameType: AnyCodable(gameType.rawValue),
            Key.isSingles: AnyCodable(!gameType.isDoublesScoreboard && gameType != .beachVolleyball),
            "maxSets": AnyCodable(rules.maxSets),
            "matchCompletionMode": AnyCodable(rules.matchCompletionMode.rawValue),
            "pointsPerSet": AnyCodable(rules.pointsToWinSet),
            "autoChangeSides": AnyCodable(rules.autoChangeSides),
            "servingSide": AnyCodable(state.openingServerSide.rawValue),
            "voiceAnnouncementEnabled": AnyCodable(voiceAnnouncement),
            "showMatchTime": AnyCodable(showMatchTime),
            "targetScore": AnyCodable(rules.pointsToWinSet),
            "winByTwo": AnyCodable(rules.finalSetWinByTwo ?? rules.winByTwo),
            "useRallyScoring": AnyCodable(rules.useRallyScoring)
        ]
        if rules.usesFivePointService {
            result["pingpongServeEvery5"] = AnyCodable(true)
        }
        result["ruleProfileVersion"] = AnyCodable(1)
        let resolvedFormat = competitionFormat ?? {
            if gameType == .shuttlecock {
                return state.doubles == nil ? CompetitionFormat.team : .doubles
            }
            return gameType.isDoublesScoreboard || gameType == .beachVolleyball ? .doubles : .singles
        }()
        result["competitionFormat"] = AnyCodable(resolvedFormat.rawValue)
        if let cap = rules.finalSetPointCap ?? rules.pointCap {
            result["scoreCap"] = AnyCodable(cap)
        }
        if let names = state.doubles?.playerNames, names.count >= 4 {
            result["team1Player1Name"] = AnyCodable(names[0])
            result["team2Player1Name"] = AnyCodable(names[1])
            result["team1Player2Name"] = AnyCodable(names[2])
            result["team2Player2Name"] = AnyCodable(names[3])
        }
        if gameType == .beachVolleyball, let names = state.competitionPlayerNames, names.count == 4 {
            result["team1Player1Name"] = AnyCodable(names[0])
            result["team1Player2Name"] = AnyCodable(names[1])
            result["team2Player1Name"] = AnyCodable(names[2])
            result["team2Player2Name"] = AnyCodable(names[3])
        }
        if let names = competitionPlayerNames, names.count >= 6 {
            result["team1Player1Name"] = AnyCodable(names[0])
            result["team1Player2Name"] = AnyCodable(names[1])
            result["team1Player3Name"] = AnyCodable(names[2])
            result["team2Player1Name"] = AnyCodable(names[3])
            result["team2Player2Name"] = AnyCodable(names[4])
            result["team2Player3Name"] = AnyCodable(names[5])
        }
        return result
    }

    static func tennis(
        gameType: ScoreCore.GameType,
        state: TennisMatchState,
        voiceAnnouncement: Bool
    ) -> [String: AnyCodable] {
        let rules = state.rules
        var result: [String: AnyCodable] = [
            Key.scoreCoreGameType: AnyCodable(gameType.rawValue),
            Key.isSingles: AnyCodable(state.doublesPlayerNames == nil),
            "maxSets": AnyCodable(rules.maxSets),
            "matchCompletionMode": AnyCodable(rules.matchCompletionMode.rawValue),
            "tieBreakPoints": AnyCodable(rules.tieBreakPoints),
            "setScoringMode": AnyCodable(rules.setScoringMode.rawValue),
            "autoChangeSides": AnyCodable(rules.autoChangeSides),
            "tennisDeuceMode": AnyCodable(
                rules.familyProfile == .padel
                    ? rules.padelDeuceMode.rawValue
                    : (rules.usesNoAdScoring ? "no_ad" : "advantage")
            ),
            "ruleProfileVersion": AnyCodable(1),
            "servingSide": AnyCodable(state.openingServerSide.rawValue),
            "voiceAnnouncementEnabled": AnyCodable(voiceAnnouncement)
        ]
        if rules.setScoringMode != .tiebreakOnly {
            result["gamesPerSet"] = AnyCodable(rules.gamesPerSet)
        }
        if rules.familyProfile == .softTennis {
            result["softTennisMatchGames"] = AnyCodable(rules.softTennisMatchGames ?? 7)
        }
        result["competitionFormat"] = AnyCodable(
            state.doublesPlayerNames == nil ? CompetitionFormat.singles.rawValue : CompetitionFormat.doubles.rawValue
        )
        if let names = state.doublesPlayerNames, names.count >= 4 {
            result["team1Player1Name"] = AnyCodable(names[0])
            result["team2Player1Name"] = AnyCodable(names[1])
            result["team1Player2Name"] = AnyCodable(names[2])
            result["team2Player2Name"] = AnyCodable(names[3])
            result["team0FirstReceiverSlotIndex"] = AnyCodable(
                TennisDoublesServing.normalizedReceiverSlot(state.team0FirstReceiverSlotIndex, team: .left)
            )
            result["team1FirstReceiverSlotIndex"] = AnyCodable(
                TennisDoublesServing.normalizedReceiverSlot(state.team1FirstReceiverSlotIndex, team: .right)
            )
        }
        return result
    }

    static func snooker(state: SnookerState) -> [String: Any] {
        var projectConfiguration: [String: Any] = [
            "maxSets": state.maxFrames,
            "servingSide": state.firstBreaker.rawValue
        ]
        if state.initialReds != 15 {
            projectConfiguration["snookerInitialReds"] = state.initialReds
        }
        if let pair = state.doubles {
            projectConfiguration["isSingles"] = false
            projectConfiguration["snookerByShot"] = pair.byShot
            projectConfiguration["snookerWinnerBreaks"] = pair.winnerBreaks
            projectConfiguration["snookerLeftSecond"] = pair.initialSeats[0] == 1
            projectConfiguration["snookerRightSecond"] = pair.initialSeats[1] == 3
            for (seat, name) in pair.names.enumerated() {
                projectConfiguration["team\(seat / 2 + 1)Player\(seat % 2 + 1)Name"] = name
            }
            projectConfiguration["snookerPlayers"] = pair.names
            projectConfiguration["snookerPoints"] = pair.personalPoints
            projectConfiguration["snookerHighestBreak"] = pair.highestBreak
            projectConfiguration["snookerTeamHighBreaks"] = pair.teamHighBreaks
        }
        return projectConfiguration
    }

    static func setup(from record: ScoreboardRecord, identity: ParticipantIdentityStore? = nil) -> SportsSetupResult {
        let identity = identity ?? .shared
        let data = record.mergedProjectConfiguration
        var setup = SportsSetupResult(team1Name: record.team1Name, team2Name: record.team2Name)
        if record.gameType == .douniu, let douniuSetup = DouniuSession.setup(from: record) {
            return douniuSetup
        }
        if record.groupMatchContext == nil, identity.canRead(recordKey: record.id) {
            let seats = PersonalRecordAdapter.seats(record, identity: identity)
            let personalSeats = identity.personalSeats(for: record.id, matchingSeatNames: Dictionary(uniqueKeysWithValues: seats.map { ($0.id, $0.name) }))
            var selections: [String: ParticipantSelection] = [:]
            for seat in seats {
                // Names are snapshots; only a saved selection or a unique
                // historical claim can carry identity into a new match.
                let person = seat.personRef ?? (personalSeats.count == 1 && personalSeats.contains(seat.id) ? identity.person : nil)
                if let person { selections[seat.id] = .init(name: seat.name, personRef: person) }
            }
            setup.participantSelections = selections.isEmpty ? nil : selections
        }
        let tennisState = record.tennisSnapshotState
        setup.maxSets = scoreboardInt(data["maxSets"]) ?? tennisState?.rules.maxSets
        if record.gameType == .snooker {
            setup.snookerInitialReds = scoreboardInt(data["snookerInitialReds"])
            if scoreboardBool(data[Key.isSingles]) == false {
                setup.snookerByShot = scoreboardBool(data["snookerByShot"])
                setup.snookerWinnerBreaks = scoreboardBool(data["snookerWinnerBreaks"])
                setup.snookerLeftSecond = scoreboardBool(data["snookerLeftSecond"])
                setup.snookerRightSecond = scoreboardBool(data["snookerRightSecond"])
            }
        }
        setup.pointsPerSet = scoreboardInt(data["pointsPerSet"] ?? data["targetScore"])
        if record.gameType == .pingpong, setup.pointsPerSet == 21 {
            setup.pingPongServeEveryFive = scoreboardBool(data["pingpongServeEvery5"])
        }
        setup.tieBreakPoints = scoreboardInt(data["tieBreakPoints"])
            ?? tennisState?.rules.tieBreakPoints
        setup.gamesPerSet = scoreboardInt(data["gamesPerSet"])
            ?? (tennisState?.rules.setScoringMode == .regular ? tennisState?.rules.gamesPerSet : nil)
        setup.setScoringMode = scoreboardString(data["setScoringMode"])
            ?? tennisState?.rules.setScoringMode.rawValue
        if let completion = scoreboardString(data["matchCompletionMode"]) {
            setup.matchCompletionMode = MatchCompletionMode(rawValue: completion)
        } else if let completion = tennisState?.rules.matchCompletionMode {
            setup.matchCompletionMode = completion
        }
        setup.autoChangeSides = scoreboardBool(data["autoChangeSides"])
            ?? tennisState?.rules.autoChangeSides
        setup.isSingles = scoreboardBool(data[Key.isSingles])
        if setup.isSingles == nil, let doubles = scoreboardBool(data["isDoubles"]) {
            setup.isSingles = !doubles
        }
        if setup.isSingles == nil, let type = record.resolvedScoreCoreGameType {
            setup.isSingles = !type.isDoublesScoreboard
        }
        setup.team1Player1Name = scoreboardString(data["team1Player1Name"])
        setup.team1Player2Name = scoreboardString(data["team1Player2Name"])
        setup.team2Player1Name = scoreboardString(data["team2Player1Name"])
        setup.team2Player2Name = scoreboardString(data["team2Player2Name"])
        setup.team1Player3Name = scoreboardString(data["team1Player3Name"])
        setup.team2Player3Name = scoreboardString(data["team2Player3Name"])
        setup.basketballMode = scoreboardString(data["basketballMode"])
        setup.basketballTrainingScoringMode = scoreboardString(data["basketballTrainingScoringMode"])
        setup.footballShootingTrainingScoringMode = scoreboardString(data["footballShootingTrainingScoringMode"])
            ?? scoreboardString(data["shootingMode"])
        setup.basketballRuleSet = scoreboardString(data["basketballRuleSet"])
        setup.basketballPeriodSeconds = scoreboardInt(data["basketballPeriodSeconds"])
        setup.basketballOvertimeSeconds = scoreboardInt(data["basketballOvertimeSeconds"])
        setup.tennisDeuceMode = scoreboardString(data["tennisDeuceMode"])
            ?? tennisState.map { $0.rules.usesNoAdScoring ? "no_ad" : "advantage" }
        setup.servingSide = scoreboardString(data["servingSide"])
            ?? tennisState?.openingServerSide.rawValue
        setup.team0FirstReceiverSlotIndex = scoreboardInt(data["team0FirstReceiverSlotIndex"])
            ?? tennisState?.team0FirstReceiverSlotIndex
        setup.team1FirstReceiverSlotIndex = scoreboardInt(data["team1FirstReceiverSlotIndex"])
            ?? tennisState?.team1FirstReceiverSlotIndex
        setup.voiceAnnouncement = scoreboardBool(data["voiceAnnouncementEnabled"]) ?? scoreboardBool(data["voiceAnnouncement"])
        setup.targetScore = scoreboardInt(data["targetScore"] ?? data["unoTargetScore"])
        setup.winByTwo = scoreboardBool(data["winByTwo"])
        setup.scoreCap = scoreboardInt(data["scoreCap"])
        setup.useRallyScoring = scoreboardBool(data["useRallyScoring"])
        if let raw = scoreboardString(data["competitionFormat"]) {
            setup.competitionFormat = CompetitionFormat(rawValue: raw)
        }
        if record.gameType == .archery {
            setup.servingSide = setup.servingSide ?? scoreboardString(data["archeryFirstSetStartingShooter"])
                ?? scoreboardString(data["firstSetStartingShooter"])
            if let roster = archeryRoster(data, format: setup.competitionFormat) {
                let count = roster.count / 2
                setup.team1Player1Name = roster[0]
                setup.team1Player2Name = roster[1]
                setup.team1Player3Name = count == 3 ? roster[2] : nil
                setup.team2Player1Name = roster[count]
                setup.team2Player2Name = roster[count + 1]
                setup.team2Player3Name = count == 3 ? roster[5] : nil
            }
        }
        setup.softTennisMatchGames = scoreboardInt(data["softTennisMatchGames"])
        if let raw = scoreboardString(data["padelDeuceMode"] ?? data["tennisDeuceMode"]) {
            setup.padelDeuceMode = PadelDeuceMode(rawValue: raw)
        }
        setup.ruleProfileVersion = scoreboardInt(data["ruleProfileVersion"])
        setup.footballHalfLengthSeconds = scoreboardInt(data["footballHalfLengthSeconds"])
        setup.showMatchTime = scoreboardBool(data["showMatchTime"])
        setup.matchTitle = ScoreboardMatchTitlePolicy.sanitize(scoreboardString(data["matchTitle"]))
        setup.maxRounds = scoreboardInt(data["maxRounds"])
        setup.eightBallHandicapRacks = scoreboardInt(data["eightBallHandicapRacks"])
        setup.eightBallHandicapBeneficiary = scoreboardString(data["eightBallHandicapBeneficiary"])
        setup.eightBallBallHandicap = EightBallBallHandicapNormalizer.normalize(
            beneficiaryRaw: scoreboardString(data["eightBallBallHandicapBeneficiary"]),
            methodRaw: scoreboardString(data["eightBallBallHandicapMethod"]),
            count: scoreboardInt(data["eightBallBallHandicapCount"]),
            pickerRaw: scoreboardString(data["eightBallBallHandicapPicker"])
        )
        if record.gameType == .eightBall, PoolRabbitRecordSupport.isRabbit(record: record) {
            setup.billiardsMode = "rabbit"
            setup.eightBallBallHandicap = nil
            if let restored = PoolRabbitRecordSupport.restoreState(record: record) {
                setup.rabbitConfig = restored.config
                setup.rabbitPlayerNames = restored.names
            } else if let extra = PoolRabbitRecordSupport.recordExtra(record: record) {
                setup.rabbitConfig = extra.config
            }
        } else if record.gameType == .eightBall, let rules = PairDoublesRecordSupport.restoreMatch(record: record) {
            let match = rules.match
            let pairRules = match.rules
            setup.billiardsMode = pairRules.singles ? "race" : "doubles"
            setup.poolDoubles = pairRules
            setup.maxSets = pairRules.target
            if pairRules.singles {
                let pairNames = PoolDoubles.raceShotNames(pairRules)
                setup.team1Name = pairNames[0]
                setup.team2Name = pairNames[1]
                setup.eightBallBallHandicap = pairRules.ballHandicap
            } else {
                setup.team1Player1Name = pairRules.names[0]
                setup.team1Player2Name = pairRules.names[1]
                setup.team2Player1Name = pairRules.names[2]
                setup.team2Player2Name = pairRules.names[3]
                setup.team1Name = "\(pairRules.names[0]) / \(pairRules.names[1])"
                setup.team2Name = "\(pairRules.names[2]) / \(pairRules.names[3])"
                setup.eightBallBallHandicap = nil
            }
            setup.eightBallHandicapRacks = pairRules.bonus
            setup.eightBallHandicapBeneficiary = pairRules.receiving == 0 ? "team1" : (pairRules.receiving == 1 ? "team2" : "none")
        } else if record.gameType == .eightBall, let mode = ThreePoolRecordDecoder.mode(extraData: record.extraData) {
            setup.billiardsMode = mode.rawValue
            setup.eightBallBallHandicap = nil
            let threeNames = ThreePoolRecordDecoder.names(extraData: record.extraData)
            if threeNames.count >= 3 {
                setup.team3Name = threeNames[2]
            }
            if let rules = ThreePoolRecordDecoder.rotationRules(extraData: record.extraData) {
                setup.billiardsRotationRulesJSON = ThreePoolRulesCodec.encode(rules)
            }
            if let rules = ThreePoolRecordDecoder.threeEightRules(extraData: record.extraData) {
                setup.threeEightRulesJSON = ThreePoolRulesCodec.encode(rules)
            }
        }
        setup.multiScoreCustomAdjustEnabled = scoreboardBool(data["multiScoreCustomAdjustEnabled"])
        if record.gameType == .multiScoreboard {
            setup.multiScoreMode = MultiScoreMode(rawValue: scoreboardString(data["multiScoreMode"]) ?? "") ?? .continuous
        }
        setup.guandanTripleA = scoreboardBool(data["guandanTripleAEnabled"]) ?? scoreboardBool(data["guandanTripleA"])
        setup.guandanPassACondition = scoreboardString(data["guandanPassACondition"])
        setup.guandanTripleAFallbackRank = scoreboardString(data["guandanTripleAFallbackRank"])
        setup.guandanTripleAFailAction = scoreboardString(data["guandanTripleAFailAction"])
        setup.playerNames = record.displayParticipants.map(\.name)
        setup.playerCount = setup.playerNames?.isEmpty == false ? setup.playerNames?.count : scoreboardInt(data["playerCount"])
        setup.nineBallBigGold = scoreboardInt(data["nineBallBigGold"])
        setup.nineBallSmallGold = scoreboardInt(data["nineBallSmallGold"])
        setup.nineBallGoldenNine = scoreboardInt(data["nineBallGoldenNine"])
        setup.nineBallNormalWin = scoreboardInt(data["nineBallNormalWin"])
        setup.nineBallBallInHand = scoreboardInt(data["nineBallBallInHand"])
        setup.nineBallFoul = scoreboardInt(data["nineBallFoul"])
        setup.nineBallBreakerPlayer = scoreboardInt(data["nineBallBreakerPlayer"] ?? data["chaseBreakerPlayer"])
        setup.nineBallSmallGoldAllPay = scoreboardBool(data["nineBallSmallGoldAllPay"] ?? data["chaseSmallGoldAllPay"])
        setup.nineBallFolkBreakRule = scoreboardString(data["nineBallFolkBreakRule"] ?? data["chaseFolkBreakRule"])
        setup.nineBallGoldRetainsBreak = scoreboardBool(data["nineBallGoldRetainsBreak"] ?? data["chaseGoldRetainsBreak"])
        setup.nineBallRuleFamily = scoreboardString(data["nineBallRuleFamily"] ?? data["chaseRuleFamily"])
        setup.nineBallPointScheme = scoreboardString(data["nineBallPointScheme"])
        setup.nineBallHandoffEnabled = scoreboardBool(data["nineBallHandoffEnabled"] ?? data["chaseHandoffEnabled"])
        setup.nineBallHandoffDoubleEnabled = scoreboardBool(data["nineBallHandoffDoubleEnabled"] ?? data["chaseHandoffDoubleEnabled"])
        setup.nineBallThirdFoul = scoreboardInt(data["nineBallThirdFoul"])
        setup.nineBallBreakRule = scoreboardString(data["nineBallBreakRule"])
        setup.nineBallTotalRacks = scoreboardInt(data["nineBallTotalRacks"])
        setup.nineBallPenaltyRules = NineBallPenaltyRules.decode(jsonString: scoreboardString(data["nineBallPenaltyRules"]))
        setup.nineBallShotBallCount = scoreboardInt(data["nineBallShotBallCount"])
        setup.nineBallFolkRules = NineBallFolkRules.decode(
            jsonString: scoreboardString(data["nineBallFolkRules"] ?? data["chaseFolkRules"])
        )
        if record.gameType == .nineBall {
            let version = record.nineBallRuleVersion
            setup.nineBallRuleVersion = version == 1 && setup.nineBallRuleFamily == NineBallRuleFamily.tournament.rawValue
                ? 3 : version
        }
        return setup
    }
}

extension ScoreCore.GameType {
    var isDoublesScoreboard: Bool {
        switch self {
        case .pingpongDoubles, .badmintonDoubles, .tennisDoubles, .pickleballDoubles, .foosballDoubles:
            return true
        default:
            return false
        }
    }

    var scoreboardDisplayName: String {
        switch self {
        case .pingpong: return NSLocalizedString("game_pingpong_singles", value: "乒乓球单打", comment: "")
        case .pingpongDoubles: return NSLocalizedString("game_pingpong_doubles", value: "乒乓球双打", comment: "")
        case .badminton: return NSLocalizedString("game_badminton_singles", value: "羽毛球单打", comment: "")
        case .badmintonDoubles: return NSLocalizedString("game_badminton_doubles", value: "羽毛球双打", comment: "")
        case .tennis: return NSLocalizedString("game_tennis_singles", value: "网球单打", comment: "")
        case .tennisDoubles: return NSLocalizedString("game_tennis_doubles", value: "网球双打", comment: "")
        case .pickleball: return NSLocalizedString("game_pickleball_singles", value: "匹克球单打", comment: "")
        case .pickleballDoubles: return NSLocalizedString("game_pickleball_doubles", value: "匹克球双打", comment: "")
        case .foosball: return NSLocalizedString("game_foosball_singles", value: "桌上足球单打", comment: "")
        case .foosballDoubles: return NSLocalizedString("game_foosball_doubles", value: "桌上足球双打", comment: "")
        case .shuttlecock: return NSLocalizedString("game_shuttlecock", value: "毽球", comment: "")
        case .squash: return NSLocalizedString("game_squash", value: "壁球", comment: "")
        case .softTennis: return NSLocalizedString("game_soft_tennis", value: "软式网球", comment: "")
        case .padel: return NSLocalizedString("game_padel", value: "板式网球", comment: "")
        case .basketballTraining: return NSLocalizedString("game_basketball_training", value: "投篮训练", comment: "")
        case .football5v5: return NSLocalizedString("game_football_5v5", value: "五人制足球", comment: "")
        default: return scoreboardAppGameType(for: self)?.displayName ?? rawValue
        }
    }
}

private extension ScoreboardRecord {
    static func inferTennisState(from data: Data) -> TennisMatchState? {
        if let bundle = try? JSONDecoder().decode(
            ScoreSessionResumeBundle<TennisMatchState, TennisMatchEvent, TennisMatchIntent>.self,
            from: data
        ) {
            return bundle.currentSession.state
        }
        if let session = try? JSONDecoder().decode(
            ScoreSession<TennisMatchState, TennisMatchEvent>.self,
            from: data
        ) {
            return session.state
        }
        return nil
    }

    static func inferScoreCoreGameType(from data: Data, family: GameType) -> ScoreCore.GameType? {
        if family == .tennis {
            if let bundle = try? JSONDecoder().decode(
                ScoreSessionResumeBundle<TennisMatchState, TennisMatchEvent, TennisMatchIntent>.self,
                from: data
            ) {
                return bundle.currentSession.gameType
            }
            if let session = try? JSONDecoder().decode(ScoreSession<TennisMatchState, TennisMatchEvent>.self, from: data) {
                return session.gameType
            }
        }
        if [.pingpong, .badminton, .pickleball, .foosball].contains(family) {
            if let bundle = try? JSONDecoder().decode(
                ScoreSessionResumeBundle<RallyMatchState, RallyMatchEvent, RallyMatchIntent>.self,
                from: data
            ) {
                return bundle.currentSession.gameType
            }
            if let session = try? JSONDecoder().decode(ScoreSession<RallyMatchState, RallyMatchEvent>.self, from: data) {
                return session.gameType
            }
        }
        return nil
    }
}

private func scoreboardString(_ value: AnyCodable?) -> String? {
    value?.value as? String
}

func scoreboardBool(_ value: AnyCodable?) -> Bool? {
    if let bool = value?.value as? Bool { return bool }
    if let int = value?.value as? Int { return int != 0 }
    if let string = value?.value as? String { return (string as NSString).boolValue }
    return nil
}

private func uniqueIndex(in values: [String], matching target: String) -> Int? {
    let matches = values.indices.filter { values[$0] == target }
    return matches.count == 1 ? matches[0] : nil
}

private func uniqueLeaderIndex(_ scores: [Int]) -> Int? {
    guard let best = scores.max() else { return nil }
    let leaders = scores.indices.filter { scores[$0] == best }
    return leaders.count == 1 ? leaders[0] : nil
}

private struct BasketballOvertimeRecordSnapshot: Decodable {
    struct State: Decodable {
        let isOvertime: Bool
        let overtimeStartScore: Int?
    }

    let state: State
}

private func scoreboardInt(_ value: AnyCodable?) -> Int? {
    if let int = value?.value as? Int { return int }
    if let double = value?.value as? Double { return Int(double) }
    if let string = value?.value as? String { return Int(string) }
    return nil
}

private func scoreboardAppGameType(for type: ScoreCore.GameType) -> GameType? {
    GameType(scoreCoreGameType: type)
}

private func scoreboardRecordParticipants(gameType: GameType, from extraData: [String: AnyCodable]?) -> [ScoreboardRecordParticipant] {
    guard gameType == .mahjong || gameType == .multiScoreboard || gameType == .uno || gameType == .doudizhu
        || gameType == .nineBall || gameType == .eightBall || gameType == .douniu else {
        return []
    }
    guard let rawPlayers = extraData?["players"]?.value else { return [] }
    let values: [Any]
    if let array = rawPlayers as? [Any] {
        values = array
    } else if let array = rawPlayers as? [AnyCodable] {
        values = array.map(\.value)
    } else {
        return []
    }

    return values.compactMap { raw in
        let value = (raw as? AnyCodable)?.value ?? raw
        let dictionary: [String: Any]
        if let decoded = value as? [String: Any] {
            dictionary = decoded
        } else if let wrapped = value as? [String: AnyCodable] {
            dictionary = wrapped.mapValues(\.value)
        } else {
            return nil
        }
        guard let name = dictionary["name"] as? String,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let rawScore = dictionary["finalScore"] ?? dictionary["score"] ?? 0
        let score: Int
        if let int = rawScore as? Int { score = int }
        else if let double = rawScore as? Double { score = Int(double) }
        else if let string = rawScore as? String { score = Int(string) ?? 0 }
        else if let wrapped = rawScore as? AnyCodable, let int = wrapped.value as? Int { score = int }
        else { score = 0 }
        return ScoreboardRecordParticipant(name: name, score: score)
    }
}

// MARK: - AnyCodable Helper

nonisolated struct AnyCodable: Codable {
    let value: Any

    init(_ value: Any) {
        self.value = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if container.decodeNil() {
            value = NSNull()
        } else if let bool = try? container.decode(Bool.self) {
            value = bool
        } else if let int = try? container.decode(Int.self) {
            value = int
        } else if let double = try? container.decode(Double.self) {
            value = double
        } else if let string = try? container.decode(String.self) {
            value = string
        } else if let array = try? container.decode([AnyCodable].self) {
            value = array.map { $0.value }
        } else if let dictionary = try? container.decode([String: AnyCodable].self) {
            value = dictionary.mapValues { $0.value }
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "AnyCodable value cannot be decoded")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()

        switch value {
        case is NSNull:
            try container.encodeNil()
        // JSONSerialization bridges numeric 0/1 to NSNumber, which also casts to Bool.
        case let number as NSNumber where CFGetTypeID(number) == CFBooleanGetTypeID():
            try container.encode(number.boolValue)
        case let int as Int:
            try container.encode(int)
        case let int64 as Int64:
            try container.encode(int64)
        case let int32 as Int32:
            try container.encode(int32)
        case let int16 as Int16:
            try container.encode(int16)
        case let int8 as Int8:
            try container.encode(int8)
        case let uint as UInt:
            try container.encode(uint)
        case let uint64 as UInt64:
            try container.encode(uint64)
        case let uint32 as UInt32:
            try container.encode(uint32)
        case let float as Float:
            try container.encode(float)
        case let double as Double:
            try container.encode(double)
        case let string as String:
            try container.encode(string)
        case let wrapped as AnyCodable:
            try container.encode(wrapped)
        case let array as [AnyCodable]:
            try container.encode(array)
        case let dictionary as [String: AnyCodable]:
            try container.encode(dictionary)
        case let array as [Any]:
            try container.encode(array.map { AnyCodable($0) })
        case let dictionary as [String: Any]:
            try container.encode(dictionary.mapValues { AnyCodable($0) })
        default:
            // 任意 Optional（如 `String?.none`）编码为 JSON null；非 nil 的
            // Optional 已在上面按实际类型匹配，不会走到这里。
            if Self.isNilValue(value) {
                try container.encodeNil()
            } else {
                throw EncodingError.invalidValue(value, EncodingError.Context(codingPath: container.codingPath, debugDescription: "AnyCodable value cannot be encoded"))
            }
        }
    }

    /// 通过 Mirror 识别任意 `Optional.none`（含 `Optional<String>.none` 等泛型包装）。
    private static func isNilValue(_ value: Any) -> Bool {
        let mirror = Mirror(reflecting: value)
        return mirror.displayStyle == .optional && mirror.children.first == nil
    }
}

extension AnyCodable: Equatable {
    /// JSON 形状的结构比较：记录落盘再读回后只会是数字/布尔/字符串/数组/字典，
    /// 因此摘要比较（同 ID 内容是否变化）不需要桥接成 NSObject。
    static func == (lhs: AnyCodable, rhs: AnyCodable) -> Bool {
        anyCodableEqual(lhs.value, rhs.value)
    }
}

nonisolated private func anyCodableEqual(_ lhs: Any, _ rhs: Any) -> Bool {
    if lhs is NSNull || rhs is NSNull { return lhs is NSNull && rhs is NSNull }
    switch (lhs, rhs) {
    case let (lhs as Bool, rhs as Bool): return lhs == rhs
    case let (lhs as String, rhs as String): return lhs == rhs
    case let (lhs as Int, rhs as Int): return lhs == rhs
    case let (lhs as Int, rhs as Double): return Double(lhs) == rhs
    case let (lhs as Double, rhs as Int): return lhs == Double(rhs)
    case let (lhs as Double, rhs as Double): return lhs == rhs
    case let (lhs as [AnyCodable], rhs as [AnyCodable]):
        return lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { anyCodableEqual($0.0.value, $0.1.value) }
    case let (lhs as [String: AnyCodable], rhs as [String: AnyCodable]):
        guard lhs.count == rhs.count else { return false }
        return lhs.allSatisfy { element in
            guard let other = rhs[element.key] else { return false }
            return anyCodableEqual(element.value.value, other.value)
        }
    case let (lhs as [Any], rhs as [Any]):
        return lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { anyCodableEqual($0.0, $0.1) }
    case let (lhs as [String: Any], rhs as [String: Any]):
        guard lhs.count == rhs.count else { return false }
        return lhs.allSatisfy { element in
            guard let other = rhs[element.key] else { return false }
            return anyCodableEqual(element.value, other)
        }
    default:
        // 非 JSON 形状（例如手写 AnyCodable 包了自定义类型）按不相等处理：
        // 宁可多刷一次列表，也不能把真实变更判成未变。
        return false
    }
}
