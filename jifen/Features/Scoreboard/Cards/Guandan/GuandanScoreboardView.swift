import PersistenceCore
import RecordCore
import ScoreCore
import SwiftUI
import UIKit

enum GuandanLocalScoreboardAction: Equatable {
    case settleRound(side: GuandanSide, step: Int)
    case adjustRank(side: GuandanSide, delta: Int)
    case undo
    case none
}

func guandanLogicalSide(onScreen screenSide: MatchSide) -> GuandanSide {
    // Guandan never swaps screen sides; red/team0 is always the left (stable) logical identity.
    TeamScreenLayout(sidesSwapped: false).engineSide(onScreen: screenSide) == .left
        ? .red
        : .blue
}

/// Rank buttons edit a local draft. The live match (including a finished
/// winner), its undo history and its published snapshot change only on Done.
struct GuandanRankEditDraft {
    let originalState: GuandanMatchState
    private(set) var redRank: String
    private(set) var blueRank: String
    private let initialRedRank: String
    private let initialBlueRank: String

    init(state: GuandanMatchState) {
        originalState = state
        func editableRank(for side: GuandanSide) -> String {
            let rank = side == .red ? state.redTeam.currentRank : state.blueTeam.currentRank
            guard state.aStageMode == .tripleA, rank == "A" else { return rank }
            // Editing selects the next A attempt. The main board can show the
            // other team's previous attempt, which must not add a failure here.
            return "A\(min(2, state.aFailCount(for: side)) + 1)"
        }
        redRank = editableRank(for: .red)
        blueRank = editableRank(for: .blue)
        initialRedRank = redRank
        initialBlueRank = blueRank
    }

    func rank(for side: GuandanSide) -> String {
        side == .red ? redRank : blueRank
    }

    private var rankOrder: [String] {
        originalState.aStageMode == .tripleA
            ? Array(guandanRankOrder.dropLast()) + ["A1", "A2", "A3"]
            : guandanRankOrder
    }

    func requiresWrapConfirmation(side: GuandanSide, delta: Int) -> Bool {
        guard delta > 0, let index = rankOrder.firstIndex(of: rank(for: side)) else { return false }
        return index + delta >= rankOrder.count
    }

    mutating func adjust(side: GuandanSide, delta: Int) {
        guard delta != 0, let index = rankOrder.firstIndex(of: rank(for: side)) else { return }
        let nextIndex = requiresWrapConfirmation(side: side, delta: delta)
            ? 0
            : min(max(index + delta, 0), rankOrder.count - 1)
        if side == .red {
            redRank = rankOrder[nextIndex]
        } else {
            blueRank = rankOrder[nextIndex]
        }
    }

    func correctionIntent(currentState: GuandanMatchState, redName: String, blueName: String) -> GuandanSessionIntent? {
        guard currentState == originalState else { return nil }
        let effectiveRedName = redName.isEmpty ? originalState.redTeam.name : redName
        let effectiveBlueName = blueName.isEmpty ? originalState.blueTeam.name : blueName
        guard effectiveRedName != originalState.redTeam.name
            || effectiveBlueName != originalState.blueTeam.name
            || redRank != initialRedRank || blueRank != initialBlueRank else { return nil }
        return .adminCorrect(
            redName: effectiveRedName,
            blueName: effectiveBlueName,
            redRank: redRank,
            blueRank: blueRank
        )
    }
}

func guandanLocalScoreboardAction(
    for intent: LocalScoreboardIntent
) -> GuandanLocalScoreboardAction {
    switch intent {
    case .addLeft:
        .settleRound(side: guandanLogicalSide(onScreen: .left), step: 1)
    case .addRight:
        .settleRound(side: guandanLogicalSide(onScreen: .right), step: 1)
    case .subtractLeft:
        .adjustRank(side: guandanLogicalSide(onScreen: .left), delta: -1)
    case .subtractRight:
        .adjustRank(side: guandanLogicalSide(onScreen: .right), delta: -1)
    case .undo:
        .undo
    case .exchangeSides:
        .none
    case .requestSnapshot:
        .none
    }
}

func guandanLocalDisplayState(
    state: GuandanMatchState,
    typography: ScoreboardTypographyPreference,
    themeID: String,
    seriesWins: CardSeriesWins? = nil,
    roundNumber: Int = 1,
    finished: Bool? = nil
) -> LocalScoreboardDisplayState {
    let leftSide = guandanLogicalSide(onScreen: .left)
    let rightSide = guandanLogicalSide(onScreen: .right)
    var compact = LocalScoreboardDisplayState(
        gameID: GameType.guandan.canonicalScoreboardIdentifier,
        title: "",
        leftName: leftSide == .red ? state.redTeam.name : state.blueTeam.name,
        rightName: rightSide == .red ? state.redTeam.name : state.blueTeam.name,
        leftScore: state.displayRank(for: leftSide),
        rightScore: state.displayRank(for: rightSide),
        leftDetail: seriesWins.flatMap { $0.left + $0.right > 0 ? String(format: NSLocalizedString("card_series_wins_format", value: "%d 胜", comment: ""), $0.left) : nil },
        rightDetail: seriesWins.flatMap { $0.left + $0.right > 0 ? String(format: NSLocalizedString("card_series_wins_format", value: "%d 胜", comment: ""), $0.right) : nil },
        themeID: themeID,
        fontID: typography.font.rawValue,
        scoreMultiplier: typography.scoreMultiplier,
        nameMultiplier: typography.nameMultiplier,
        secondaryMultiplier: typography.secondaryMultiplier,
        finished: finished ?? (state.phase == .finished),
        revision: 0
    )
    compact.leftSets = seriesWins?.left
    compact.rightSets = seriesWins?.right
    var sportState: [String: ScoreboardDisplayValue] = [
        "team0ScreenSide": .string("left"),
        "guandanRedRank": .string(state.displayRank(for: .red)),
        "guandanBlueRank": .string(state.displayRank(for: .blue)),
        "guandanLeftAFailCount": .integer(state.aFailCount(for: .red)),
        "guandanRightAFailCount": .integer(state.aFailCount(for: .blue)),
        "guandanTripleAEnabled": .boolean(state.aStageMode == .tripleA),
        "currentSet": .integer(roundNumber),
        "resultScoreLevel": .string(roundNumber > 1 ? "sets" : "score")
    ]
    if let banker = state.aStageTeam ?? state.lastRoundWinner {
        sportState["guandanBankerTeam"] = .string(banker == .red ? "team_0" : "team_1")
    }
    compact.externalState = ScoreboardDisplayState.enriched(
        compact: compact,
        layoutKind: .boardCard,
        sportState: sportState
    )
    return compact
}

struct GuandanResumeState: Codable, Equatable {
    var schemaVersion: Int
    let state: GuandanMatchState
    let undoHistory: [GuandanMatchState]
    let intentTimeline: [String]
    let detailedActions: [DetailedScoreAction]
    let actionCount: Int
    let undoTimeline: [GuandanUndoTimelineCheckpoint]
    let completedRounds: [CardRound]?
    let seriesFinalized: Bool?
    let seriesAwardByRank: Bool?
    let pendingPassWinner: String?

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case state
        case undoHistory
        case intentTimeline
        case detailedActions
        case actionCount
        case undoTimeline
        case completedRounds
        case seriesFinalized
        case seriesAwardByRank
        case pendingPassWinner
    }

    init(
        schemaVersion: Int = 1,
        state: GuandanMatchState,
        undoHistory: [GuandanMatchState],
        intentTimeline: [String],
        detailedActions: [DetailedScoreAction] = [],
        actionCount: Int,
        undoTimeline: [GuandanUndoTimelineCheckpoint] = [],
        completedRounds: [CardRound]? = nil,
        seriesFinalized: Bool? = nil,
        seriesAwardByRank: Bool? = nil,
        pendingPassWinner: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.state = state
        self.undoHistory = undoHistory
        self.intentTimeline = intentTimeline
        self.detailedActions = detailedActions
        self.actionCount = actionCount
        self.undoTimeline = undoTimeline
        self.completedRounds = completedRounds
        self.seriesFinalized = seriesFinalized
        self.seriesAwardByRank = seriesAwardByRank
        self.pendingPassWinner = pendingPassWinner
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        state = try container.decode(GuandanMatchState.self, forKey: .state)
        undoHistory = try container.decodeIfPresent([GuandanMatchState].self, forKey: .undoHistory) ?? []
        intentTimeline = try container.decodeIfPresent([String].self, forKey: .intentTimeline) ?? []
        detailedActions = try container.decodeIfPresent([DetailedScoreAction].self, forKey: .detailedActions) ?? []
        actionCount = try container.decodeIfPresent(Int.self, forKey: .actionCount) ?? undoHistory.count
        undoTimeline = try container.decodeIfPresent([GuandanUndoTimelineCheckpoint].self, forKey: .undoTimeline) ?? []
        completedRounds = try container.decodeIfPresent([CardRound].self, forKey: .completedRounds)
        seriesFinalized = try container.decodeIfPresent(Bool.self, forKey: .seriesFinalized)
        seriesAwardByRank = try container.decodeIfPresent(Bool.self, forKey: .seriesAwardByRank)
        pendingPassWinner = try container.decodeIfPresent(String.self, forKey: .pendingPassWinner)
    }
}

struct GuandanUndoTimelineCheckpoint: Codable, Equatable {
    let actionLogCount: Int
    let detailedActionsCount: Int
    let actionCount: Int
}

func guandanPresentationStartedState(
    _ state: GuandanMatchState,
    at epochMilliseconds: Int64
) -> GuandanMatchState {
    guard state.phase == .notStarted else { return state }
    return GuandanSessionReducer().reduce(
        state: state,
        intent: .startMatch,
        at: epochMilliseconds
    ).state
}

/// One visible +1/+2/+3 operation is one atomic user transition even when a
/// legacy snapshot is still `notStarted`. This prevents an undo-to-notStarted
/// state from trapping the board in reducer no-ops.
func guandanRoundStateAfterTap(
    state: GuandanMatchState,
    winner: GuandanSide,
    step: Int,
    at epochMilliseconds: Int64
) -> GuandanMatchState? {
    let reducer = GuandanSessionReducer()
    var working = guandanPresentationStartedState(state, at: epochMilliseconds)
    guard working.phase != .finished else { return nil }
    if working.phase == .roundResult, working.roundWinner != winner {
        working = reducer.reduce(
            state: working,
            intent: .cancelRoundResult,
            at: epochMilliseconds
        ).state
    }
    if working.phase != .roundResult {
        guard working.phase == .playing else { return nil }
        let begun = reducer.reduce(
            state: working,
            intent: .beginRoundResult(winner: winner),
            at: epochMilliseconds
        )
        guard begun.accepted, begun.state.phase == .roundResult else { return nil }
        working = begun.state
    }
    let settled = reducer.reduce(
        state: working,
        intent: .applyRoundSettlement(step: step),
        at: epochMilliseconds
    )
    guard settled.accepted, settled.state != state else { return nil }
    return settled.state
}

func guandanDetailedActions(
    for intent: GuandanSessionIntent,
    previousState: GuandanMatchState,
    resultingState state: GuandanMatchState,
    epochMilliseconds: Int64,
    roundNumber: Int
) -> [DetailedScoreAction] {
    func recordTeam(_ side: GuandanSide?) -> RecordTeam? {
        guard let side else { return nil }
        return side == .red ? .team1 : .team2
    }
    func rank(for side: GuandanSide, in state: GuandanMatchState) -> String {
        side == .red ? state.redTeam.currentRank : state.blueTeam.currentRank
    }
    func rankIndex(_ rank: String) -> Int {
        max(0, guandanRankOrder.firstIndex(of: rank) ?? 0)
    }
    let scores = [
        GuandanMatchState.rankDisplayScore(state.redTeam.currentRank),
        GuandanMatchState.rankDisplayScore(state.blueTeam.currentRank)
    ]

    switch intent {
    case .startMatch:
        return [.init(type: .matchStarted, epochMilliseconds: epochMilliseconds, scores: scores, operationCode: "guandan_match_started")]
    case .applyRoundSettlement(let step):
        let winnerSide = state.lastRoundWinner ?? previousState.roundWinner
        let winner = recordTeam(winnerSide)
        let actualDelta: Int = winnerSide.map { side in
            let beforeRank = rank(for: side, in: previousState)
            let afterRank = rank(for: side, in: state)
            let rankDelta = rankIndex(afterRank) - rankIndex(beforeRank)
            return rankDelta == 0 ? step : rankDelta
        } ?? step
        var actions = [DetailedScoreAction(
            type: .roundFinished,
            epochMilliseconds: epochMilliseconds,
            team: winner,
            scores: scores,
            roundNumber: roundNumber,
            scoreChange: actualDelta,
            winner: winner,
            operationCode: "guandan_upgrade"
        )]

        if let passSide = previousState.aStageTeam {
            let passTeam = recordTeam(passSide)
            let passSucceeded = passSide == winnerSide && {
                switch previousState.passACondition {
                case .doubleUp: return step == 3
                case .notLast: return step == 2 || step == 3
                }
            }()
            if passSucceeded {
                actions.append(.init(
                    type: .stateChanged,
                    epochMilliseconds: epochMilliseconds,
                    team: passTeam,
                    scores: scores,
                    roundNumber: roundNumber,
                    operationCode: "gd_pass_a_ok"
                ))
            } else if previousState.aStageMode == .singleA {
                actions.append(.init(
                    type: .stateChanged,
                    epochMilliseconds: epochMilliseconds,
                    team: passTeam,
                    scores: scores,
                    roundNumber: roundNumber,
                    operationCode: "gd_pass_a_fail"
                ))
            } else {
                let failAttempt = previousState.aFailCount(for: passSide) + 1
                if failAttempt >= 3 && previousState.tripleAFailAction == .lose {
                    actions.append(.init(
                        type: .stateChanged,
                        epochMilliseconds: epochMilliseconds,
                        team: passTeam,
                        scores: scores,
                        roundNumber: roundNumber,
                        operationCode: "gd_triple_a_lose"
                    ))
                } else {
                    actions.append(.init(
                        type: .stateChanged,
                        epochMilliseconds: epochMilliseconds,
                        team: passTeam,
                        scores: scores,
                        roundNumber: roundNumber,
                        scoreChange: failAttempt,
                        operationCode: "gd_pass_a_fail_triple"
                    ))
                    if failAttempt >= 3 {
                        actions.append(.init(
                            type: .stateChanged,
                            epochMilliseconds: epochMilliseconds,
                            team: passTeam,
                            scores: scores,
                            roundNumber: roundNumber,
                            operationCode: "gd_triple_a_fallback",
                            operationPayload: previousState.tripleAFallbackRank
                        ))
                    }
                }
            }
        }
        return actions
    case .recordPassA(let success):
        guard let passSide = previousState.aStageTeam else {
            return [.init(type: .stateChanged, epochMilliseconds: epochMilliseconds, scores: scores, roundNumber: roundNumber, operationCode: "guandan_pass_a_unavailable")]
        }
        let passTeam = recordTeam(passSide)
        if !success,
           previousState.aStageMode == .tripleA,
           previousState.aFailCount(for: passSide) >= 2,
           previousState.tripleAFailAction == .lose {
            return [
                .init(
                    type: .roundFinished,
                    epochMilliseconds: epochMilliseconds,
                    team: passTeam,
                    scores: scores,
                    roundNumber: roundNumber,
                    operationCode: "gd_triple_a_lose"
                )
            ]
        }
        let operationCode: String
        let scoreChange: Int?
        let operationPayload: String?
        if success {
            operationCode = "gd_pass_a_ok"
            scoreChange = nil
            operationPayload = nil
        } else if previousState.aStageMode == .singleA {
            operationCode = "gd_pass_a_fail"
            scoreChange = nil
            operationPayload = nil
        } else if previousState.aFailCount(for: passSide) < 2 {
            operationCode = "gd_pass_a_fail_triple"
            scoreChange = state.aFailCount(for: passSide)
            operationPayload = nil
        } else {
            operationCode = "gd_triple_a_fallback"
            scoreChange = nil
            operationPayload = rank(for: passSide, in: state)
        }
        return [.init(
            type: .roundFinished,
            epochMilliseconds: epochMilliseconds,
            team: passTeam,
            scores: scores,
            roundNumber: roundNumber,
            scoreChange: scoreChange,
            winner: success ? passTeam : nil,
            operationCode: operationCode,
            operationPayload: operationPayload
        )]
    case .adjustRank(let side, let delta):
        return [.init(type: .scoreChanged, epochMilliseconds: epochMilliseconds, team: recordTeam(side), scores: scores, scoreChange: delta, operationCode: "guandan_rank_adjusted")]
    case .beginRoundResult(let winner):
        return [.init(type: .stateChanged, epochMilliseconds: epochMilliseconds, team: recordTeam(winner), scores: scores, operationCode: "guandan_round_winner_selected")]
    case .cancelRoundResult:
        return [.init(type: .stateChanged, epochMilliseconds: epochMilliseconds, scores: scores, operationCode: "guandan_round_result_cancelled")]
    case .reset:
        return [.init(type: .reset, epochMilliseconds: epochMilliseconds, scores: scores, operationCode: "guandan_reset")]
    case .finish:
        let winner = recordTeam(state.finalWinner)
        return [.init(type: .matchFinished, epochMilliseconds: epochMilliseconds, scores: scores, winner: winner, operationCode: "guandan_match_finished")]
    case .adminCorrect:
        return [.init(type: .stateChanged, epochMilliseconds: epochMilliseconds, scores: scores, operationCode: "guandan_admin_corrected")]
    case .setRedTeamName:
        return [.init(type: .stateChanged, epochMilliseconds: epochMilliseconds, team: .team1, scores: scores, operationCode: "guandan_red_name_changed")]
    case .setBlueTeamName:
        return [.init(type: .stateChanged, epochMilliseconds: epochMilliseconds, team: .team2, scores: scores, operationCode: "guandan_blue_name_changed")]
    }
}

func guandanDetailedAction(
    for intent: GuandanSessionIntent,
    previousState: GuandanMatchState,
    resultingState state: GuandanMatchState,
    epochMilliseconds: Int64,
    roundNumber: Int
) -> DetailedScoreAction {
    guandanDetailedActions(
        for: intent,
        previousState: previousState,
        resultingState: state,
        epochMilliseconds: epochMilliseconds,
        roundNumber: roundNumber
    )[0]
}

struct GuandanScoreboardView: View {
    @AppStorage(RankCardLaunch.key) private var directStart = ""
    var initialSetup: SportsSetupResult? = nil
    var initialResumeSessionId: String? = nil
    var onSetupConsumed: (() -> Void)? = nil
    var room: NativeRoomProjectBridge?
    var onNavigationBack: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scoreboardMatchClockSession) private var matchClockSession
    @State private var state: GuandanMatchState
    @State private var history: [GuandanMatchState] = []
    @State private var historyTimeline: [GuandanUndoTimelineCheckpoint] = []
    @State private var actionLog: [String] = []
    @State private var detailedActions: [DetailedScoreAction] = []
    @State private var actionCount = 0
    @State private var gameStartAt: Date
    @State private var recordID: String
    @State private var registersParticipantOwner: Bool
    @State private var showGameOverDialog = false
    @State private var showFinishedRecordDetail = false
    @State private var completedRounds: [CardRound] = []
    @State private var pendingPassWinner: GuandanSide?
    @State private var showSeriesRoundDialog = false
    @State private var seriesDialogPassed = false
    @State private var seriesFinalized = false
    @State private var seriesAwardByRank = false
    /// 菜单开关类操作（时间显示）不收起菜单，用一次性 toast 反馈当前状态。
    @State private var matchTimeToast: String?
    @State private var pendingEditWrapSide: GuandanSide?
    @State private var scoreboardEditing = false
    @State private var editDraft: GuandanRankEditDraft?
    @State private var showMatchEndDialog = false
    @State private var suppressExitSnapshot = false
    @State private var typographyPreference = PreferencesManager.shared.scoreboardTypography(
        for: ScoreboardStyleID(gameType: .guandan)
    )

    private let reducer = GuandanSessionReducer()

    init(
        initialSetup: SportsSetupResult? = nil,
        initialResumeSessionId: String? = nil,
        onSetupConsumed: (() -> Void)? = nil,
        onNavigationBack: (() -> Void)? = nil,
        room: NativeRoomProjectBridge? = nil
    ) {
        self.initialSetup = initialSetup
        self.initialResumeSessionId = initialResumeSessionId
        self.onSetupConsumed = onSetupConsumed
        self.onNavigationBack = onNavigationBack
        self.room = room

        let defaults = DefaultParticipantNames.resolve(for: .guandan)
        let red = initialSetup?.team1Name.nonEmpty ?? defaults.left
        let blue = initialSetup?.team2Name.nonEmpty ?? defaults.right
        let tripleA = initialSetup?.guandanTripleA ?? PreferencesManager.shared.guandanSetupTripleA
        let passRaw = initialSetup?.guandanPassACondition ?? PreferencesManager.shared.guandanSetupPassACondition
        let pass: GuandanPassACondition = passRaw == "double_up" ? .doubleUp : .notLast
        let fallback = initialSetup?.guandanTripleAFallbackRank
            ?? PreferencesManager.shared.guandanSetupTripleAFallbackRank
        let failActionRaw = initialSetup?.guandanTripleAFailAction
            ?? PreferencesManager.shared.guandanSetupTripleAFailAction

        var initial = GuandanMatchState.initial(
            redName: red,
            blueName: blue,
            aStageMode: tripleA ? .tripleA : .singleA,
            passACondition: pass,
            tripleAFallbackRank: fallback,
            tripleAFailAction: GuandanTripleAFailAction.fromWire(failActionRaw)
        )
        var start = Date()
        var id = ScoreboardRecordIdentity.next(prefix: GameType.guandan.canonicalScoreboardIdentifier)
        var actions = 0
        var showFinished = false
        var restoredRounds: [CardRound] = []
        var restoredSeriesFinalized = false
        var restoredAwardByRank = false
        var restoredPendingPass: GuandanSide?
        var showSeriesDialog = false
        var restoredActions: [String] = []
        var restoredDetailedActions: [DetailedScoreAction] = []
        var restoredHistory: [GuandanMatchState] = []
        var restoredHistoryTimeline: [GuandanUndoTimelineCheckpoint] = []

        if let initialResumeSessionId,
           let record = ManualResumeSessionStore.load(recordID: initialResumeSessionId),
           let data = record.stateSnapshot {
            if let resume = try? JSONDecoder().decode(GuandanResumeState.self, from: data) {
                initial = resume.state
                restoredHistory = Array(resume.undoHistory.suffix(80))
                restoredHistoryTimeline = Array(resume.undoTimeline.suffix(80))
                restoredActions = resume.intentTimeline.isEmpty ? record.actions : resume.intentTimeline
                restoredDetailedActions = resume.detailedActions.isEmpty
                    ? (record.detailedActions ?? [])
                    : resume.detailedActions
                actions = max(max(record.totalScoreChanges, resume.actionCount), restoredHistory.count)
                start = record.startTime
                id = record.id
                restoredRounds = resume.completedRounds
                    ?? CardSeriesRules.completedRounds(
                        CardSeriesRecordCodec.decodeExtra(record.extraData?["cardRounds"]),
                        pending: CardSeriesRecordCodec.decodePendingSide(record.extraData?["cardPendingPass"])
                    )
                restoredSeriesFinalized = resume.seriesFinalized
                    ?? (record.extraData?["cardSeriesFinalized"]?.value as? Bool)
                    ?? (initial.phase == .finished)
                restoredAwardByRank = resume.seriesAwardByRank ?? false
                restoredPendingPass = resume.pendingPassWinner.flatMap(GuandanSide.init(rawValue:))
                    ?? CardSeriesRecordCodec.decodePendingSide(record.extraData?["cardPendingPass"]).map {
                        $0 == .team1 ? .red : .blue
                    }
                showFinished = initial.phase == .finished && restoredSeriesFinalized
                if initial.phase == .finished, !restoredSeriesFinalized, restoredPendingPass != nil {
                    showSeriesDialog = true
                }
            } else if let restored = try? JSONDecoder().decode(GuandanMatchState.self, from: data) {
                initial = restored
                restoredActions = record.actions
                restoredDetailedActions = record.detailedActions ?? []
                actions = max(record.totalScoreChanges, 1)
                start = record.startTime
                id = record.id
                restoredRounds = CardSeriesRules.completedRounds(
                    CardSeriesRecordCodec.decodeExtra(record.extraData?["cardRounds"]),
                    pending: CardSeriesRecordCodec.decodePendingSide(record.extraData?["cardPendingPass"])
                )
                restoredSeriesFinalized = (record.extraData?["cardSeriesFinalized"]?.value as? Bool) ?? (initial.phase == .finished)
                restoredPendingPass = CardSeriesRecordCodec.decodePendingSide(record.extraData?["cardPendingPass"]).map {
                    $0 == .team1 ? .red : .blue
                }
                showFinished = initial.phase == .finished && restoredSeriesFinalized
                if initial.phase == .finished, !restoredSeriesFinalized, restoredPendingPass != nil {
                    showSeriesDialog = true
                }
            }
        }

        if restoredHistoryTimeline.count != restoredHistory.count {
            let historyCount = restoredHistory.count
            restoredHistoryTimeline = restoredHistory.indices.map { index in
                let distance = historyCount - index
                return GuandanUndoTimelineCheckpoint(
                    actionLogCount: max(0, restoredActions.count - distance),
                    detailedActionsCount: max(0, restoredDetailedActions.count - distance),
                    actionCount: max(0, actions - distance)
                )
            }
        }

        _state = State(initialValue: initial)
        _history = State(initialValue: restoredHistory)
        _historyTimeline = State(initialValue: restoredHistoryTimeline)
        _gameStartAt = State(initialValue: start)
        _recordID = State(initialValue: id)
        _actionCount = State(initialValue: actions)
        _showGameOverDialog = State(initialValue: showFinished)
        _completedRounds = State(initialValue: restoredRounds)
        _pendingPassWinner = State(initialValue: restoredPendingPass)
        _showSeriesRoundDialog = State(initialValue: showSeriesDialog)
        _seriesDialogPassed = State(initialValue: showSeriesDialog)
        _seriesFinalized = State(initialValue: restoredSeriesFinalized)
        _seriesAwardByRank = State(initialValue: restoredAwardByRank)
        _actionLog = State(initialValue: restoredActions)
        _detailedActions = State(initialValue: restoredDetailedActions)
        _pendingEditWrapSide = State(initialValue: nil)
        _registersParticipantOwner = State(initialValue: initialResumeSessionId == nil)
    }

    private var guandanBoard: some View {
        let undoAction: (() -> Bool)? = room == nil ? { undo() } : nil
        let roomScores = room != nil && seriesFinalized ? CardSeriesRules.seriesScore(completedRounds) : nil
        return TwoSideScoreboardScaffold(
        gameType: .guandan,
        leftName: guandanName(onScreen: .left),
        rightName: guandanName(onScreen: .right),
        leftScore: roomScores?[0] ?? editDraft?.rank(for: guandanSide(onScreen: .left))
            ?? state.displayRank(for: guandanSide(onScreen: .left)),
        rightScore: roomScores?[1] ?? editDraft?.rank(for: guandanSide(onScreen: .right))
            ?? state.displayRank(for: guandanSide(onScreen: .right)),
        leftDetail: nil,
        rightDetail: nil,
        finished: state.phase == .finished || seriesFinalized,
        onLeftTap: {},
        onRightTap: {},
        onUndo: undoAction,
        onReset: resetMatch,
        // Android 3.0/3.1 does not expose a local exchange-side action
        // for Guandan. Logical red/blue identity therefore stays fixed.
        onExchange: nil,
        onBack: {
            saveRecord()
            if let onNavigationBack {
                onNavigationBack()
            } else {
                dismiss()
            }
        },
        showEndGame: room == nil || !seriesFinalized,
        onEndGame: finishMatch,
        onEditCommit: applyEdit,
        onEditAdjust: { isLeft, delta in
            adjustRankInEditMode(side: guandanSide(onScreen: isLeft ? .left : .right), delta: delta)
        },
        onPanelSwipe: { isLeft, delta in
            let side = guandanSide(onScreen: isLeft ? .left : .right)
            if delta > 0 {
                applyGuandanRound(side: side, step: 1)
            } else {
                send(.adjustRank(side: side, delta: -1))
            }
        },
        extraMenuItems: guandanMatchClockMenuItems,
        onMenuAction: { action in
            if action == "disableRankStart", directStart == GameType.guandan.rawValue {
                directStart = ""
                return
            }
            guard action == "toggleMatchTime" else { return }
            toggleMatchClockVisibility()
        },
        seamOverlay: state.lastRoundWinner == nil ? nil : { indicatorColor in
            AnyView(
                GeometryReader { geo in
                    let indicatorSize = ScoreboardLayoutMetrics.serveIndicatorSize(
                        halfViewportSize: CGSize(width: geo.size.width / 2, height: geo.size.height)
                    )
                    CenterLineServeIndicator(
                        isLeftServing: state.lastRoundWinner == guandanSide(onScreen: .left),
                        triangleSize: indicatorSize,
                        color: indicatorColor
                    )
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
                .allowsHitTesting(false)
            )
        },
        panelAccessory: { isLeft in
            AnyView(guandanPanelActions(side: guandanSide(onScreen: isLeft ? .left : .right), isLeftScreen: isLeft))
        },
        onEditModeChange: { editing in
            scoreboardEditing = editing
            pendingEditWrapSide = nil
            editDraft = editing ? GuandanRankEditDraft(state: state) : nil
        },
        onTypographyChange: { preference in
            typographyPreference = preference
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        },
        sidesSwapped: false,
        center: { _, _ in
            EmptyView()
        }
    )
    }

    var body: some View {
        ZStack {
            guandanBoard

            // 过 A 只结束当前局，系列赛结算由局末面板单独确认。
            if room == nil && showSeriesRoundDialog {
                guandanSeriesRoundDialog
            } else if showGameOverDialog {
                let finalRounds = seriesRounds(award: seriesAwardByRank)
                let finalWins = CardSeriesRules.wins(finalRounds)
                let hasSeriesScore = finalRounds.count > 1 && finalWins.left + finalWins.right > 0
                let finalSide: GuandanSide? = hasSeriesScore
                    ? finalWins.winner.map { $0 == .team1 ? .red : .blue }
                    : state.finalWinner
                let winnerName: String = switch finalSide {
                case .red: state.redTeam.name
                case .blue: state.blueTeam.name
                case nil: ""
                }
                let winnerIndices: Set<Int> = switch finalSide {
                case .red: [0]
                case .blue: [1]
                case nil: []
                }
                GameOverDialog(
                    winnerName: winnerName,
                    gameType: .guandan,
                    leftName: state.redTeam.name,
                    rightName: state.blueTeam.name,
                    leftScoreText: hasSeriesScore ? String(finalWins.left) : state.displayRank(for: .red),
                    rightScoreText: hasSeriesScore ? String(finalWins.right) : state.displayRank(for: .blue),
                    winnerIndices: winnerIndices,
                    shareRecordId: recordID,
                    onNewGame: {
                        startNewMatch()
                    },
                    onRecords: {
                        saveRecord()
                        showFinishedRecordDetail = true
                    },
                    onShare: {
                        let left = hasSeriesScore ? String(finalWins.left) : state.displayRank(for: .red)
                        let right = hasSeriesScore ? String(finalWins.right) : state.displayRank(for: .blue)
                        ScoreboardShareSupport.present(
                            text: "\(state.redTeam.name) \(left) - \(right) \(state.blueTeam.name)"
                        )
                    },
                    onExit: {
                        saveRecord()
                        performScoreboardExit(
                            onNavigationBack: onNavigationBack,
                            dismiss: dismiss
                        )
                    }
                )
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showGameOverDialog)
        .cloudSyncSharingEntryOverlay()
        .scoreboardRecordDetailCover(isPresented: $showFinishedRecordDetail, recordID: recordID)
        .matchEndDialog(
            isPresented: $showMatchEndDialog,
            kind: matchEndKind,
            hasProgress: matchEndHasProgress,
            canPause: !matchEndLinkedLocked,
            canDiscard: !matchEndLinkedLocked,
            message: matchEndLinkedLocked ? NSLocalizedString("match_end_linked", comment: "") : nil,
            onChoice: handleMatchEndChoice
        )
        .registerParticipantSetupOnAppear(recordID: recordID, selections: registersParticipantOwner ? [:] : nil)
        .onAppear {
            if room == nil, state.phase == .notStarted {
                // Opening the page is lifecycle setup, not an undoable scoring
                // action. Android starts the state machine on the first round
                // settlement and never enables Undo on an untouched board.
                state = guandanPresentationStartedState(
                    state,
                    at: Int64(Date().timeIntervalSince1970 * 1_000)
                )
            }
            onSetupConsumed?()
            if room == nil { registerSync() }
            bindMatchClock()
        }
        .overlay {
            if let room { RoomSeriesChoiceView(room: room, manualEnd: $showSeriesRoundDialog) }
        }
        .observeSpecialtyRoom(room) { root in
            guard let match = CardRoomRules(game: "guandan").guandanMatch(root) else { return }
            state = match
            completedRounds = RoomCardProgress.read(root)?.cardRounds ?? []
            seriesFinalized = root["game"]?["status"]?.stringValue == "FINISHED"
            if let timestamp = root["settings"]?["startedAt"]?.roomInt {
                let started = Date(timeIntervalSince1970: Double(timestamp) / 1_000)
                if started != gameStartAt {
                    gameStartAt = started
                    matchClockSession?.reset(startedAt: started)
                }
            }
        }
        .onChange(of: state) { _, _ in
            if scoreboardEditing, editDraft?.originalState != state {
                // A replacement snapshot invalidates the old draft. Never
                // apply edits captured before a synchronized state change.
                editDraft = nil
                pendingEditWrapSide = nil
            }
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onChange(of: matchClockSession?.isVisible) { _, _ in saveRecord() }
        .overlay(alignment: .bottom) {
            if let matchTimeToast {
                ToastView(message: matchTimeToast)
                    .padding(.bottom, 96)
                    .allowsHitTesting(false)
            }
        }
        .onDisappear {
            editDraft = nil
            scoreboardEditing = false
            pendingEditWrapSide = nil
            if room == nil { LocalScoreboardSyncCoordinator.shared.unregisterHost() }
            if !suppressExitSnapshot { saveRecord() }
        }
        .alert(
            NSLocalizedString("guandan_edit_level_wrap_confirm_title", value: "级牌回到 2？", comment: ""),
            isPresented: Binding(
                get: { pendingEditWrapSide != nil },
                set: { if !$0 { pendingEditWrapSide = nil } }
            )
        ) {
            Button(NSLocalizedString("cancel", value: "取消", comment: ""), role: .cancel) {
                pendingEditWrapSide = nil
            }
            Button(NSLocalizedString("confirm", value: "确认", comment: ""), role: .destructive) {
                guard let side = pendingEditWrapSide else { return }
                pendingEditWrapSide = nil
                VibrationManager.shared.vibrateMedium()
                editDraft?.adjust(side: side, delta: 1)
            }
        } message: {
            Text(NSLocalizedString(
                "guandan_edit_level_wrap_confirm_message",
                value: "继续增加会将该队级牌重置为 2。",
                comment: ""
            ))
        }
        .scoreboardRoomInvitation(
            enabled: state.phase != .finished,
            capture: {
                let rules = CardRoomRules(game: "guandan")
                let checkpoint = rules.boardSeed(state, startedAt: Int(CoScoringBoardInvitation.milliseconds(gameStartAt)),
                                                 actions: CoScoringBoardActionRows.encode(detailedActions),
                                                 showMatchTime: matchClockSession?.isVisible ?? false)
                let progress = RoomCardProgress(revision: 0, cardRounds: completedRounds)
                return .specialty(rules, root: checkpoint.map { progress.writing(to: $0, revision: 0) }, recordID: recordID)
            },
            onLeaveBoard: onNavigationBack
        )
    }

    private func guandanSide(onScreen screen: MatchSide) -> GuandanSide {
        guandanLogicalSide(onScreen: screen)
    }

    private func guandanName(onScreen screen: MatchSide) -> String {
        guandanSide(onScreen: screen) == .red ? state.redTeam.name : state.blueTeam.name
    }

    @ViewBuilder
    private func guandanPanelActions(side: GuandanSide, isLeftScreen: Bool) -> some View {
        if state.phase != .finished && !seriesFinalized {
            HStack(spacing: Theme.usesPadLayout ? 24 : 20) {
                ForEach([1, 2, 3], id: \.self) { step in
                    scoreboardCardActionButton("\(step)", isAddition: true) {
                        applyGuandanRound(side: side, step: step)
                    }
                    .accessibilityIdentifier("guandan_round_\(side.rawValue)_plus_\(step)")
                }
            }
            // 用户反馈：按钮贴近底部两角的返回/菜单按钮易误触。
            // 整排向屏幕中心平移（offset 不影响上下布局，仅水平移动含点击区域）。
            .offset(x: isLeftScreen
                ? (Theme.usesPadLayout ? 40 : 32)
                : (Theme.usesPadLayout ? -40 : -32)
            )
        }
    }

    private func applyGuandanRound(side: GuandanSide, step: Int) {
        guard state.phase != .finished else { return }
        if let room {
            if room.submitSpecialty(.sport("settle", side == .red ? 0 : 1, step)) {
                VibrationManager.shared.vibrateMedium()
            }
            return
        }
        let timestamp = Int64(Date().timeIntervalSince1970 * 1_000)
        let before = state
        guard let settled = guandanRoundStateAfterTap(
            state: state,
            winner: side,
            step: step,
            at: timestamp
        ) else { return }
        pushUndoSnapshot(before)
        state = settled
        actionCount += 1
        appendSnapshot("round_\(side.rawValue)_plus_\(step)")
        appendDetailedAction(
            for: .applyRoundSettlement(step: step),
            previousState: before,
            epochMilliseconds: timestamp
        )
        VibrationManager.shared.vibrateMedium()
        if state.phase == .finished {
            if let final = state.finalWinner,
               state.finishReason == .tripleALose || final == before.aStageTeam {
                pendingPassWinner = final
                seriesDialogPassed = true
                seriesFinalized = false
                showSeriesRoundDialog = true
                showGameOverDialog = false
                if state.finishReason == .tripleALose {
                    let loserName = final == .red ? state.blueTeam.name : state.redTeam.name
                    showBoardToast(String(
                        format: NSLocalizedString("guandan_triple_a_lose_toast", value: "%@ 三 A 三次未过，判负", comment: ""),
                        loserName
                    ))
                }
            } else {
                seriesFinalized = true
                showGameOverDialog = true
            }
        }
        saveRecord()
    }

    private func adjustRankInEditMode(side: GuandanSide, delta: Int) {
        guard delta != 0, let editDraft else { return }
        if editDraft.requiresWrapConfirmation(side: side, delta: delta) {
            pendingEditWrapSide = side
            return
        }
        self.editDraft?.adjust(side: side, delta: delta)
    }

    private func send(_ intent: GuandanSessionIntent) {
        if let room {
            let action: SpecialtyAction
            switch intent {
            case .finish: action = .sport("finish", 0, 0)
            case .adjustRank(let side, let delta): action = .score(seat: side == .red ? 0 : 1, delta: delta)
            case .adminCorrect(let red, let blue, let redRank, let blueRank):
                action = .guandanCorrection(red: red, blue: blue, redRank: redRank, blueRank: blueRank)
            default: return
            }
            if room.submitSpecialty(action), case .adjustRank = intent {
                VibrationManager.shared.vibrateLight()
            }
            return
        }
        let timestamp = Int64(Date().timeIntervalSince1970 * 1_000)
        let previous = state
        let result = reducer.reduce(state: state, intent: intent, at: timestamp)
        guard result.accepted else { return }
        pushUndoSnapshot(state)
        state = result.state
        actionCount += 1
        appendSnapshot(String(describing: intent))
        appendDetailedAction(for: intent, previousState: previous, epochMilliseconds: timestamp)
        if case .adjustRank = intent { VibrationManager.shared.vibrateLight() }
        if state.phase == .finished {
            seriesFinalized = true
            showGameOverDialog = true
        }
        saveRecord()
    }

    private func undo() -> Bool {
        guard let previous = history.popLast() else { return false }
        let timeline = historyTimeline.popLast()
        state = previous
        actionLog = Array(actionLog.prefix(timeline?.actionLogCount ?? max(0, actionLog.count - 1)))
        detailedActions = Array(detailedActions.prefix(timeline?.detailedActionsCount ?? max(0, detailedActions.count - 1)))
        actionCount = timeline?.actionCount ?? max(0, actionCount - 1)
        showSeriesRoundDialog = false
        seriesDialogPassed = false
        pendingPassWinner = nil
        seriesFinalized = false
        seriesAwardByRank = false
        showGameOverDialog = false
        saveRecord()
        return true
    }

    private func resetMatch() {
        if let room {
            room.submitSpecialty(.sport("reset", 0, 0))
            return
        }
        let previousRecordID = recordID
        let reset = reducer.reduce(
            state: state,
            intent: .reset,
            at: Int64(Date().timeIntervalSince1970 * 1_000)
        )
        guard reset.accepted else { return }
        state = reset.state
        history.removeAll()
        historyTimeline.removeAll()
        actionLog.removeAll()
        detailedActions.removeAll()
        actionCount = 0
        gameStartAt = Date()
        recordID = ScoreboardRecordIdentity.next(prefix: GameType.guandan.canonicalScoreboardIdentifier)
        try? ParticipantIdentityStore.shared.registerRecord(recordID)
        pendingEditWrapSide = nil
        editDraft = nil
        showGameOverDialog = false
        completedRounds = []
        pendingPassWinner = nil
        showSeriesRoundDialog = false
        seriesDialogPassed = false
        seriesFinalized = false
        seriesAwardByRank = false
        matchClockSession?.reset(startedAt: gameStartAt)
        saveRecord()

        if let oldSessionID = ManualResumeSessionStore.sessionID(for: previousRecordID) {
            Task {
                try? await ResumeSessionRepository().remove(sessionId: oldSessionID)
            }
        }
    }

    private func startNewMatch() {
        saveRecord()
        let reset = reducer.reduce(
            state: state,
            intent: .reset,
            at: Int64(Date().timeIntervalSince1970 * 1_000)
        )
        guard reset.accepted else { return }
        state = reset.state
        history.removeAll()
        historyTimeline.removeAll()
        actionLog.removeAll()
        detailedActions.removeAll()
        actionCount = 0
        gameStartAt = Date()
        recordID = ScoreboardRecordIdentity.next(prefix: GameType.guandan.canonicalScoreboardIdentifier)
        try? ParticipantIdentityStore.shared.registerRecord(recordID)
        matchClockSession?.reset(startedAt: gameStartAt)
        pendingEditWrapSide = nil
        editDraft = nil
        showGameOverDialog = false
        completedRounds = []
        pendingPassWinner = nil
        showSeriesRoundDialog = false
        seriesDialogPassed = false
        seriesFinalized = false
        seriesAwardByRank = false
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    private func bindMatchClock() {
        ScoreboardMatchClockSupport.bind(
            session: matchClockSession,
            startedAt: gameStartAt,
            initialSetup: initialSetup,
            initialResumeSessionId: initialResumeSessionId
        )
    }

    /// 对齐安卓 GuandanScoreboardScreen 的 toggleMatchTime 菜单项。
    private var guandanMatchClockMenuItems: [ScoreboardMenuItem] {
        [ScoreboardMatchClockSupport.menuItem(for: .guandan, session: matchClockSession)]
            + (directStart == GameType.guandan.rawValue ? [RankCardLaunch.disableItem] : [])
    }

    private func toggleMatchClockVisibility() {
        guard let visible = ScoreboardMatchClockSupport.toggle(
            session: matchClockSession,
            for: .guandan
        ) else { return }
        showMatchTimeToast(visible)
    }

    /// 菜单保持打开，用 toast 说明时间显示已被切换。
    private func showMatchTimeToast(_ visible: Bool) {
        showBoardToast(ScoreboardMatchClockSupport.localizedToast(visible: visible))
    }

    private func showBoardToast(_ message: String) {
        matchTimeToast = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            if matchTimeToast == message { matchTimeToast = nil }
        }
    }

    private var seriesPassSide: GuandanSide? {
        if let pendingPassWinner { return pendingPassWinner }
        guard state.phase == .finished, let final = state.finalWinner else { return nil }
        if state.finishReason == .tripleALose { return final }
        guard let aStage = state.aStageTeam, final == aStage, state.lastRoundWinner == final else { return nil }
        return final
    }

    private var seriesPassCardSide: CardSeriesSide? {
        seriesPassSide.map { $0 == .red ? .team1 : .team2 }
    }

    private func seriesRounds(award: Bool) -> [CardRound] {
        let from = CardSeriesRules.roundStart(completedRounds)
        let metrics = CardSeriesActionMetricsReader.metrics(actions: detailedActions, from: from)
        return CardSeriesRules.rounds(
            completed: completedRounds,
            from: from,
            actionCount: metrics.actionCount,
            lastActionIsGameEnd: metrics.lastActionIsGameEnd,
            hands: metrics.hands,
            played: metrics.played,
            left: GuandanMatchState.rankDisplayScore(state.redTeam.currentRank),
            right: GuandanMatchState.rankDisplayScore(state.blueTeam.currentRank),
            passed: seriesPassCardSide,
            award: award,
            endReason: state.finishReason?.rawValue
        )
    }

    private var guandanSeriesRoundDialog: some View {
        let passed = seriesDialogPassed
        let rounds = seriesRounds(award: false)
        let awardRounds = seriesRounds(award: true)
        let wins = CardSeriesRules.wins(rounds)
        let awardWins = CardSeriesRules.wins(awardRounds)
        let leaderSide: GuandanSide? = {
            let red = GuandanMatchState.rankDisplayScore(state.redTeam.currentRank)
            let blue = GuandanMatchState.rankDisplayScore(state.blueTeam.currentRank)
            if passed { return seriesPassSide }
            if red == blue { return nil }
            return red > blue ? .red : .blue
        }()
        let leaderName: String = switch leaderSide {
        case .red: state.redTeam.name
        case .blue: state.blueTeam.name
        case nil: ""
        }
        let title = passed
            ? String(format: NSLocalizedString("card_series_ended_format", value: "第 %d 局结束", comment: ""), completedRounds.count + 1)
            : NSLocalizedString("card_series_end", value: "结束系列赛", comment: "")
        let passedHeadline: String? = (passed && state.finishReason == .tripleALose)
            ? String(
                format: NSLocalizedString("guandan_triple_a_lose_headline", value: "三 A 不过判负 · %@ 获胜", comment: ""),
                leaderName
            )
            : nil
        return CardSeriesRoundDialog(
            title: title,
            passed: passed,
            empty: rounds.isEmpty,
            undoable: !history.isEmpty,
            ranks: "\(state.redTeam.name) \(state.displayRank(for: .red)) · \(state.blueTeam.name) \(state.displayRank(for: .blue))",
            leader: leaderName,
            showWins: passed ? rounds.count > 1 : awardRounds.count > 1,
            winLine: "\(wins.left) - \(wins.right)",
            agreedLine: "\(awardWins.left) - \(awardWins.right)",
            passedHeadline: passedHeadline,
            onNext: { nextSeriesRound() },
            onKeep: { showSeriesRoundDialog = false },
            onUndo: {
                showSeriesRoundDialog = false
                seriesDialogPassed = false
                pendingPassWinner = nil
                seriesFinalized = false
                _ = undo()
            },
            onFinish: { award in completeGuandanSeriesFinish(award: passed ? false : award) },
            onCancel: { showSeriesRoundDialog = false }
        )
    }

    private func nextSeriesRound() {
        guard seriesPassSide != nil else { return }
        completedRounds = seriesRounds(award: false)
        showSeriesRoundDialog = false
        seriesDialogPassed = false
        pendingPassWinner = nil
        seriesFinalized = false
        seriesAwardByRank = false
        let timestamp = Int64(Date().timeIntervalSince1970 * 1_000)
        let reset = reducer.reduce(state: state, intent: .reset, at: timestamp)
        guard reset.accepted else { return }
        // The A-pass ended this game, but continuing keeps the series alive.
        // Its range already excludes the provisional match-end marker.
        if detailedActions.last?.type == .matchFinished,
           completedRounds.last?.to == detailedActions.count - 1 {
            detailedActions.removeLast()
        }
        state = guandanPresentationStartedState(reset.state, at: timestamp)
        history.removeAll()
        historyTimeline.removeAll()
        pendingEditWrapSide = nil
        editDraft = nil
        showGameOverDialog = false
        matchClockSession?.reset(startedAt: gameStartAt)
        saveRecord()
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    private func completeGuandanSeriesFinish(award: Bool) {
        showSeriesRoundDialog = false
        if state.phase != .finished {
            let timestamp = Int64(Date().timeIntervalSince1970 * 1_000)
            let before = state
            let result = reducer.reduce(state: state, intent: .finish, at: timestamp)
            guard result.accepted else { return }
            pushUndoSnapshot(before)
            state = result.state
            actionCount += 1
            appendSnapshot("finish")
            appendDetailedAction(for: .finish, previousState: before, epochMilliseconds: timestamp)
        }
        seriesFinalized = true
        seriesAwardByRank = seriesDialogPassed ? false : award
        seriesDialogPassed = false
        showGameOverDialog = true
        saveRecord()
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    private func finishMatch() {
        guard !seriesFinalized else { return }
        guard state.phase != .finished else { return }
        showMatchEndDialog = true
    }

    // MARK: - 统一结束比赛弹窗

    private var matchEndLinkedLocked: Bool { room != nil }

    private var matchEndKind: MatchEndKind {
        matchEndLinkedLocked ? .referee : MatchEndSession.kind(for: .guandan)
    }

    private var matchEndHasProgress: Bool {
        actionCount > 0 || !completedRounds.isEmpty
    }

    private func handleMatchEndChoice(_ choice: MatchEndChoice) {
        switch choice {
        case .save:
            // 既有系列赛结算：沿用局末确认弹窗，自然完赛路径不变。
            pendingPassWinner = nil
            seriesDialogPassed = false
            showSeriesRoundDialog = true
        case .pause:
            pauseMatchAndExit()
        case .discard:
            discardMatchAndExit()
        case .saveCompleted:
            break
        }
    }

    /// 保存进度并退出：先等待本板最新快照落盘并隐藏首页入口，再退出页面。
    private func pauseMatchAndExit() {
        saveRecord()
        Task { @MainActor in
            do {
                guard let sessionID = ManualResumeSessionStore.sessionID(for: recordID) else { return }
                try await MatchEndSession.pause(sessionID: sessionID)
                suppressExitSnapshot = true
                exitBoard()
            } catch {
                showPersistenceFailure(error)
            }
        }
    }

    /// 结束并丢弃：停止快照写回并清除草稿，不生成正式记录。
    private func discardMatchAndExit() {
        suppressExitSnapshot = true
        Task { @MainActor in
            do {
                guard let sessionID = ManualResumeSessionStore.sessionID(for: recordID) else { return }
                try await MatchEndSession.discard(sessionID: sessionID)
                exitBoard()
            } catch {
                suppressExitSnapshot = false
                showPersistenceFailure(error)
            }
        }
    }

    private func exitBoard() {
        performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
    }

    private func showPersistenceFailure(_ error: Error) {
        ScoreboardPersistenceFailureReporter.report(error, context: "Failed to save guandan record \(recordID)")
    }

    private func applyEdit(left: String, right: String, leftScore: String, rightScore: String) {
        let previous = state
        let leftIsRed = guandanSide(onScreen: .left) == .red
        guard let editDraft, editDraft.originalState == state,
              let intent = editDraft.correctionIntent(
                  currentState: state,
                  redName: leftIsRed ? left : right,
                  blueName: leftIsRed ? right : left
              ) else { return }
        if room != nil { send(intent); return }
        let timestamp = Int64(Date().timeIntervalSince1970 * 1_000)
        let result = reducer.reduce(
            state: state,
            intent: intent,
            at: timestamp
        )
        guard result.accepted, result.state != previous else { return }
        pushUndoSnapshot(previous)
        state = result.state
        actionCount += 1
        appendSnapshot("adminCorrect")
        appendDetailedAction(
            for: intent,
            previousState: previous,
            epochMilliseconds: timestamp
        )
        showGameOverDialog = false
        saveRecord()
    }

    private func registerSync() {
        LocalScoreboardSyncCoordinator.shared.registerHost(snapshot: syncSnapshot) { intent in
            guard LocalScoreboardMutationPolicy.allowsMutation(
                isEditing: scoreboardEditing,
                finished: state.phase == .finished,
                scoringLocked: false
            ) else { return }

            switch guandanLocalScoreboardAction(for: intent) {
            case .settleRound(let side, let step):
                applyGuandanRound(side: side, step: step)
            case .adjustRank(let side, let delta):
                send(.adjustRank(side: side, delta: delta))
            case .undo:
                _ = undo()
            case .none:
                break
            }
        }
    }

    private func syncSnapshot() -> LocalScoreboardDisplayState {
        let rounds = completedRounds.isEmpty && !seriesFinalized
            ? [] : seriesRounds(award: seriesFinalized && seriesAwardByRank)
        let wins = CardSeriesRules.wins(rounds)
        return guandanLocalDisplayState(
            state: state,
            typography: typographyPreference,
            themeID: ScoreboardAppearanceSnapshot.current().theme.rawValue,
            seriesWins: rounds.isEmpty ? nil : wins,
            roundNumber: seriesFinalized ? max(1, rounds.count) : completedRounds.count + 1,
            finished: room == nil ? seriesFinalized : nil
        )
    }

    private func saveRecord() {
        guard room == nil else { return }
        guard actionCount > 0 || !completedRounds.isEmpty else { return }
        let finished = state.phase == .finished && seriesFinalized
        let end = (finished ? detailedActions.matchFinishedAt : nil) ?? Date()
        let savedRounds = seriesRounds(award: seriesFinalized ? seriesAwardByRank : false)
        let savedWins = CardSeriesRules.wins(savedRounds)
        let hasSeriesScore = savedRounds.count > 1 && savedWins.left + savedWins.right > 0
        let finalSide: GuandanSide? = hasSeriesScore
            ? savedWins.winner.map { $0 == .team1 ? .red : .blue }
            : state.finalWinner
        let winnerIdentity: ScoreboardWinnerIdentity? = finalSide.map {
            .team($0 == .red ? .team0 : .team1)
        }
        let snapshotData: Data
        do {
            snapshotData = try JSONEncoder().encode(GuandanResumeState(
                state: state,
                undoHistory: Array(history.suffix(80)),
                intentTimeline: actionLog,
                detailedActions: detailedActions,
                actionCount: actionCount,
                undoTimeline: historyTimeline,
                completedRounds: completedRounds,
                seriesFinalized: seriesFinalized,
                seriesAwardByRank: seriesAwardByRank,
                pendingPassWinner: pendingPassWinner?.rawValue
            ))
        } catch {
            ScoreboardPersistenceFailureReporter.report(error, context: "Failed to encode guandan record \(recordID)")
            return
        }
        let record = ScoreboardRecord(
            id: recordID,
            gameType: .guandan,
            startTime: gameStartAt,
            endTime: end,
            duration: end.timeIntervalSince(gameStartAt),
            team1Name: state.redTeam.name,
            team2Name: state.blueTeam.name,
            team1FinalScore: hasSeriesScore ? savedWins.left : GuandanMatchState.rankDisplayScore(state.redTeam.currentRank),
            team2FinalScore: hasSeriesScore ? savedWins.right : GuandanMatchState.rankDisplayScore(state.blueTeam.currentRank),
            winner: winnerIdentity?.legacyToken,
            winnerIdentity: winnerIdentity,
            actions: actionLog,
            detailedActions: detailedActions,
            setResults: ScoreboardRecordActionAdapter.setResults(from: detailedActions),
            totalScoreChanges: max(actionCount, history.count),
            extraData: [
                "schemaVersion": AnyCodable(3),
                "guandanTripleAEnabled": AnyCodable(state.aStageMode == .tripleA),
                "guandanPassACondition": AnyCodable(state.passACondition.rawValue),
                "guandanTripleAFallbackRank": AnyCodable(state.tripleAFallbackRank),
                "guandanTripleAFailAction": AnyCodable(state.tripleAFailAction.rawValue),
                "guandanFinishReason": AnyCodable(state.finishReason?.rawValue),
                "guandanPhase": AnyCodable(state.projectedPhaseName),
                "guandanRedRank": AnyCodable(state.redTeam.currentRank),
                "guandanBlueRank": AnyCodable(state.blueTeam.currentRank),
                "guandanIsInAStage": AnyCodable(state.isInAStage),
                "guandanRoundWinner": AnyCodable(state.lastRoundWinner?.rawValue),
                "guandanAStageTeam": AnyCodable(state.aStageTeam?.rawValue),
                "guandanFinalWinner": AnyCodable(state.finalWinner?.rawValue),
                "guandanRedAFailCount": AnyCodable(state.aFailCount(for: .red)),
                "guandanBlueAFailCount": AnyCodable(state.aFailCount(for: .blue)),
                "cardRounds": AnyCodable(CardSeriesRecordCodec.encodeRounds(savedRounds)),
                "cardPendingPass": AnyCodable(seriesFinalized ? nil : pendingPassWinner.map { $0 == .red ? "RED" : "BLUE" }),
                "cardSeriesFinalized": AnyCodable(seriesFinalized),
                "showMatchTime": AnyCodable(matchClockSession?.isVisible ?? false)
            ],
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: AnyCodable(ScoreCore.GameType.guandan.rawValue),
                "showMatchTime": AnyCodable(matchClockSession?.isVisible ?? false)
            ],
            stateSnapshot: snapshotData,
            status: .finished
        )
        do {
            try ScoreboardLifecyclePersistence.save(record, finished: finished)
        } catch {
            ScoreboardPersistenceFailureReporter.report(error, context: "Failed to save guandan record \(recordID)")
        }
    }

    private func appendSnapshot(_ code: String) {
        let timestamp = Int64(Date().timeIntervalSince1970 * 1_000)
        let scores = guandanDetailedScores
        let safeCode = ReducerScoreboardRecordPersistence.normalizedOperationCode(code)
        actionLog.append("\(timestamp)|snapshot|\(safeCode)|\(scores.map(String.init).joined(separator: ","))|")
    }

    private func pushUndoSnapshot(_ snapshot: GuandanMatchState) {
        history.append(snapshot)
        historyTimeline.append(.init(
            actionLogCount: actionLog.count,
            detailedActionsCount: detailedActions.count,
            actionCount: actionCount
        ))
        if history.count > 80 {
            history.removeFirst(history.count - 80)
            historyTimeline.removeFirst(max(0, historyTimeline.count - 80))
        }
    }

    private var guandanDetailedScores: [Int] {
        [
            GuandanMatchState.rankDisplayScore(state.redTeam.currentRank),
            GuandanMatchState.rankDisplayScore(state.blueTeam.currentRank)
        ]
    }

    private var nextDetailedRoundNumber: Int {
        (detailedActions.compactMap(\.roundNumber).max() ?? 0) + 1
    }

    private func appendDetailedAction(
        for intent: GuandanSessionIntent,
        previousState: GuandanMatchState,
        epochMilliseconds: Int64
    ) {
        let roundNumber = nextDetailedRoundNumber
        let actions = guandanDetailedActions(
            for: intent,
            previousState: previousState,
            resultingState: state,
            epochMilliseconds: epochMilliseconds,
            roundNumber: roundNumber
        )
        for action in actions {
            appendDetailedAction(action)
        }
        if state.phase == .finished, previousState.phase != .finished,
           !actions.contains(where: { $0.type == .matchFinished }) {
            for action in guandanDetailedActions(
                for: .finish,
                previousState: previousState,
                resultingState: state,
                epochMilliseconds: epochMilliseconds,
                roundNumber: roundNumber
            ) {
                appendDetailedAction(action)
            }
        }
    }

    private func appendDetailedAction(_ action: DetailedScoreAction) {
        if detailedActions.isEmpty {
            switch action.type {
            case .matchStarted:
                break
            default:
                detailedActions.append(DetailedScoreAction(
                    type: .matchStarted,
                    epochMilliseconds: Int64(gameStartAt.timeIntervalSince1970 * 1_000),
                    scores: guandanDetailedScores,
                    operationCode: "guandan_match_started"
                ))
            }
        }
        detailedActions.append(action)
    }
}

private extension String {
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

#Preview {
    GuandanScoreboardView()
}
