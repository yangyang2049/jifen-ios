//
//  BoxingViewModel.swift
//  jifen
//
//  拳击计分：总分 + 胜回合数，addRoundScore(leftPoints, rightPoints) 与鸿蒙对齐。
//

import Foundation
import ScoreCore

struct BoxingHistoryEntry: Codable, Equatable {
    let state: BoxingMatchState
    let restoresNames: Bool
    let recordedActionCount: Int?

    init(
        state: BoxingMatchState,
        restoresNames: Bool,
        recordedActionCount: Int? = nil
    ) {
        self.state = state
        self.restoresNames = restoresNames
        self.recordedActionCount = recordedActionCount
    }
}

struct BoxingResumeState: Codable, Equatable {
    /// 老存档可能只保留了停赛流水。只采信最后一次操作，避免重置后复活旧判定。
    static func legacyOutcome(metadata: [String: Any]?, actions: [String]) -> BoxingOutcome? {
        func parse(_ winner: String?, _ method: String?, _ round: Int?) -> BoxingOutcome? {
            guard let winner, let side = MatchSide(rawValue: winner.lowercased()),
                  let method, let result = BoxingMethod(rawValue: method.lowercased()),
                  let round, round > 0 else { return nil }
            return BoxingOutcome(winner: side, method: result, round: round)
        }
        let winner = metadata?["winner"] as? String
        let method = metadata?["method"] as? String
        let round = metadata?["round"] as? Int
        if let complete = parse(winner, method, round) { return complete }
        guard let last = actions.last else { return nil }
        var fields = last.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        if fields.count == 5, Int64(fields[0]) != nil { fields.removeFirst() }
        guard fields.count == 4, fields[0] == "boxing_stop",
              let outcome = parse(fields[1], fields[2], Int(fields[3])),
              winner == nil || winner?.lowercased() == outcome.winner.rawValue,
              method == nil || method?.lowercased() == outcome.method.rawValue,
              round == nil || round == outcome.round else { return nil }
        return outcome
    }

    var schemaVersion = 3
    let state: BoxingMatchState
    let undoHistory: [BoxingHistoryEntry]
    let intentTimeline: [String]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, state, undoHistory, intentTimeline
    }

    init(
        schemaVersion: Int = 3,
        state: BoxingMatchState,
        undoHistory: [BoxingHistoryEntry],
        intentTimeline: [String]
    ) {
        self.schemaVersion = schemaVersion
        self.state = state
        self.undoHistory = undoHistory
        self.intentTimeline = intentTimeline
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        state = try container.decode(BoxingMatchState.self, forKey: .state)
        undoHistory = try container.decodeIfPresent([BoxingHistoryEntry].self, forKey: .undoHistory) ?? []
        intentTimeline = try container.decodeIfPresent([String].self, forKey: .intentTimeline) ?? []
    }
}

@Observable
class BoxingViewModel: BaseScoreViewModel, ScoreEditGuarding {
    @ObservationIgnored var roomAction: ((SpecialtyAction) -> Bool)?
    private let reducer = BoxingMatchReducer()
    var currentRound: Int = 1
    var maxRounds: Int = 3
    private var fullStateHistory: [BoxingHistoryEntry] = []
    var resumeHistory: [BoxingHistoryEntry] { fullStateHistory }
    private(set) var persistenceRevision = 0
    override var recordsUndoActionInternally: Bool { true }
    override var recordsExchangeActionInternally: Bool { true }
    override var recordsResetActionInternally: Bool { true }
    override init(controller: BaseScoreboardController? = nil) {
        super.init(controller: controller)
        leftTeam.sets = 0
        rightTeam.sets = 0
    }

    var matchState: BoxingMatchState { coreState }

    override func confirmEditName(isLeft: Bool) {
        guard !gameFinished,
              editState.editingSide == (isLeft ? .left : .right) else { return }
        let defaults = DefaultParticipantNames.resolve(for: .boxing)
        let input = editState.currentInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = input.isEmpty ? (isLeft ? defaults.left : defaults.right) : input
        if let roomAction {
            _ = roomAction(.rename(seat: isLeft ? 0 : 1, name: resolved))
            editState.editingSide = nil
            editState.currentInput = ""
            return
        }
        saveFullStateToHistory(restoresNames: true)
        let result = reduce(.setNames(
            left: isLeft ? resolved : leftTeam.name,
            right: isLeft ? rightTeam.name : resolved
        ))
        guard result.accepted else {
            _ = fullStateHistory.popLast()
            _ = controller?.popHistory()
            return
        }
        apply(result.state)
        recordSnapshot(code: "edit_names")
        persistenceRevision &+= 1
        editState.editingSide = nil
        editState.currentInput = ""
    }

    /// 结束一回合：累加双方本回合分数，胜方回合数 +1
    func addRoundScore(leftPoints: Int, rightPoints: Int) {
        guard !gameFinished, currentRound <= maxRounds else { return }
        saveFullStateToHistory()
        let result = reduce(.submitRound(left: leftPoints, right: rightPoints))
        guard result.accepted else {
            _ = fullStateHistory.popLast()
            _ = controller?.popHistory()
            return
        }
        apply(result.state)

        controller?.recordScoreAction(action: "round \(max(0, leftPoints))-\(max(0, rightPoints))")
        persistenceRevision &+= 1
    }

    func setMaxRounds(_ rounds: Int) {
        maxRounds = max(1, min(rounds, 99))
    }

    private(set) var outcome: BoxingOutcome?

    func stop(winnerOnScreen: MatchSide, method: BoxingMethod) {
        guard roomAction == nil, !gameFinished else { return }
        let winner = TeamScreenLayout(sidesSwapped: sidesSwapped).engineSide(onScreen: winnerOnScreen)
        let result = reduce(.stop(winner: winner, method: method))
        guard result.accepted else { return }
        saveFullStateToHistory()
        earlyFinishRequested = false
        apply(result.state)
        controller?.recordScoreAction(action: "boxing_stop|\(winner.rawValue)|\(method.rawValue)|\(currentRound)")
        persistenceRevision &+= 1
    }

    var decisionNote: String? {
        guard let outcome else { return nil }
        return String(
            format: NSLocalizedString("record_boxing_ko_win", value: "第%1$d回合 %2$@ %3$@ 获胜", comment: ""),
            outcome.round,
            getWinnerName(),
            outcome.method.rawValue.uppercased()
        )
    }

    func getWinnerName() -> String {
        guard gameFinished else { return "" }
        if let outcome { return outcome.winner == .left ? leftTeam.name : rightTeam.name }
        if leftTeam.score > rightTeam.score { return leftTeam.name }
        if rightTeam.score > leftTeam.score { return rightTeam.name }
        return ""
    }

    /// 统一结束弹窗选择「提前结束并保存」时为 true：终场记录标 endedEarly 且不判胜者。
    private(set) var earlyFinishRequested = false
    var hasMatchProgress: Bool {
        !(controller?.getGameActions().isEmpty ?? true)
            || leftTeam.score != 0 || rightTeam.score != 0
            || (leftTeam.sets ?? 0) != 0 || (rightTeam.sets ?? 0) != 0
            || gameFinished
    }
    func requestEarlyFinish() { earlyFinishRequested = true }
    func clearEarlyFinishRequest() { earlyFinishRequested = false }

    func saveGameRecordInRealTime(recordID: String, isGameFinished: Bool = false) {
        let finished = isGameFinished || gameFinished
        let hasProgress = !(controller?.getGameActions().isEmpty ?? true)
            || leftTeam.score != 0
            || rightTeam.score != 0
            || (leftTeam.sets ?? 0) != 0
            || (rightTeam.sets ?? 0) != 0
            || finished
        let resumeState = BoxingResumeState(
            state: matchState,
            undoHistory: fullStateHistory,
            intentTimeline: controller?.getGameActions() ?? []
        )
        let early = earlyFinishRequested && finished && roomAction == nil
        var extraData: [String: Any] = [
            "currentRound": currentRound,
            "maxRounds": maxRounds,
            "leftSets": leftTeam.sets ?? 0,
            "rightSets": rightTeam.sets ?? 0
        ]
        extraData["rounds"] = matchState.completedRounds
        if let outcome {
            extraData["boxingOutcome"] = ["winner": outcome.winner.rawValue,
                "method": outcome.method.rawValue, "round": outcome.round] as [String: Any]
        }
        if early {
            // 提前结束：不判定胜者，并写入 endedEarly 标记（对齐 applyingEarlyFinish）。
            extraData[MatchEndSession.endedEarlyKey] = true
        }
        controller?.saveRealtimeRecord(
            id: recordID,
            hasProgress: hasProgress,
            isFinished: finished,
            team1Name: leftTeam.name,
            team2Name: rightTeam.name,
            team1FinalScore: leftTeam.score,
            team2FinalScore: rightTeam.score,
            team1SetScore: leftTeam.sets,
            team2SetScore: rightTeam.sets,
            winnerComparison: early ? (left: 0, right: 0) : outcome.map {
                $0.winner == .left ? (left: 1, right: 0) : (left: 0, right: 1)
            },
            extraData: extraData,
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: ScoreCore.GameType.boxing.rawValue,
                "maxRounds": maxRounds
            ],
            snapshot: resumeState,
            snapshotErrorLabel: "boxing"
        )
    }

    func restoreSession(_ resumeState: BoxingResumeState) {
        let requiresMigration = resumeState.schemaVersion < 2
        let restoredState = requiresMigration
            ? resumeState.state.normalizedFromLegacyPhysicalSideSwap()
            : resumeState.state
        let restoredHistory = requiresMigration
            ? resumeState.undoHistory.map {
                BoxingHistoryEntry(
                    state: $0.state.normalizedFromLegacyPhysicalSideSwap(),
                    restoresNames: $0.restoresNames
                )
            }
            : resumeState.undoHistory
        fullStateHistory = Array(restoredHistory.suffix(50))
        apply(restoredState)
        controller?.clearHistory()
        for entry in fullStateHistory {
            controller?.pushHistory(
                left: entry.state.leftTotal,
                right: entry.state.rightTotal,
                leftSets: entry.state.leftRoundsWon,
                rightSets: entry.state.rightRoundsWon
            )
        }
    }

    func restoreLegacyMatch(
        leftName: String,
        rightName: String,
        leftScore: Int,
        rightScore: Int,
        leftSets: Int,
        rightSets: Int,
        currentRound: Int,
        maxRounds: Int,
        sidesSwapped: Bool = false,
        finished: Bool = false,
        outcome: BoxingOutcome? = nil
    ) {
        fullStateHistory.removeAll()
        apply(BoxingMatchState(
            leftName: leftName,
            rightName: rightName,
            maxRounds: maxRounds,
            leftTotal: leftScore,
            rightTotal: rightScore,
            leftRoundsWon: leftSets,
            rightRoundsWon: rightSets,
            currentRound: currentRound,
            sidesSwapped: sidesSwapped,
            finished: finished,
            outcome: outcome
        ))
        controller?.clearHistory()
    }

    func startNewMatch() {
        earlyFinishRequested = false
        let result = reduce(.reset)
        apply(result.state)
        fullStateHistory.removeAll()
        controller?.clearHistory()
    }

    func adjustSets(isLeft: Bool, delta: Int) {
        if let roomAction {
            _ = roomAction(.sport("boxing_adjust_rounds", isLeft ? 0 : 1, delta))
            return
        }
        let result = reduce(.adjust(
            leftTotal: leftTeam.score,
            rightTotal: rightTeam.score,
            currentRound: currentRound,
            leftRoundsWon: max(0, (leftTeam.sets ?? 0) + (isLeft ? delta : 0)),
            rightRoundsWon: max(0, (rightTeam.sets ?? 0) + (isLeft ? 0 : delta))
        ))
        guard result.accepted else { return }
        saveFullStateToHistory()
        apply(result.state)
        controller?.recordScoreAction(action: (isLeft ? "left" : "right") + " sets \(delta > 0 ? "+" : "")\(delta)")
        persistenceRevision &+= 1
    }

    func canAdjustSetScore(isLeft: Bool, delta: Int) -> Bool {
        let state = coreState
        let left = state.leftRoundsWon + (isLeft ? delta : 0)
        let right = state.rightRoundsWon + (isLeft ? 0 : delta)
        return state.allowsRoundsWon(left: left, right: right)
    }

    override func addScore(isLeft: Bool, points: Int) {
        if let roomAction {
            _ = roomAction(.score(seat: isLeft ? 0 : 1, delta: points))
            return
        }
        guard !gameFinished else { return }
        saveFullStateToHistory()
        let result = reduce(.addPoints(side: isLeft ? .left : .right, points: points))
        guard result.accepted else {
            _ = fullStateHistory.popLast()
            _ = controller?.popHistory()
            return
        }
        apply(result.state)
        controller?.recordScoreAction(action: "\(isLeft ? "left" : "right") +\(points)")
        persistenceRevision &+= 1
    }

    override func subtractScore(isLeft: Bool, points: Int) {
        if let roomAction {
            _ = roomAction(.score(seat: isLeft ? 0 : 1, delta: -points))
            return
        }
        guard !gameFinished else { return }
        saveFullStateToHistory()
        let result = reduce(.adjust(
            leftTotal: max(0, leftTeam.score - (isLeft ? points : 0)),
            rightTotal: max(0, rightTeam.score - (isLeft ? 0 : points)),
            currentRound: currentRound,
            leftRoundsWon: leftTeam.sets ?? 0,
            rightRoundsWon: rightTeam.sets ?? 0
        ))
        guard result.accepted else {
            _ = fullStateHistory.popLast()
            _ = controller?.popHistory()
            return
        }
        apply(result.state)
        controller?.recordScoreAction(action: "\(isLeft ? "left" : "right") -\(points)")
        persistenceRevision &+= 1
    }

    override func exchangeSides() {
        saveFullStateToHistory(restoresNames: true)
        let result = reduce(.exchangeSides)
        guard result.accepted else {
            _ = fullStateHistory.popLast()
            _ = controller?.popHistory()
            return
        }
        apply(result.state)
        recordSnapshot(code: "exchange_side")
        persistenceRevision &+= 1
    }

    override func undo() -> Bool {
        guard controller?.undoEnabled ?? true else { return false }
        guard let entry = fullStateHistory.popLast() else { return false }
        let state = entry.state

        _ = controller?.popHistory()
        if let recordedActionCount = entry.recordedActionCount {
            controller?.restoreRecordedActions(to: recordedActionCount)
        }
        if entry.restoresNames {
            leftTeam.name = state.leftName
            rightTeam.name = state.rightName
        }
        leftTeam.score = state.leftTotal
        rightTeam.score = state.rightTotal
        leftTeam.sets = state.leftRoundsWon
        rightTeam.sets = state.rightRoundsWon
        currentRound = state.currentRound
        maxRounds = state.maxRounds
        sidesSwapped = state.sidesSwapped
        outcome = state.outcome
        gameFinished = state.finished

        recordSnapshot(code: "undo")
        persistenceRevision &+= 1
        return true
    }

    override func reset() {
        if let roomAction {
            _ = roomAction(.sport("reset", 0, 0))
            return
        }
        saveFullStateToHistory()
        apply(reduce(.reset).state)
        controller?.clearHistory()
        fullStateHistory.removeAll()
        recordSnapshot(code: "reset")
        persistenceRevision &+= 1
    }

    override func endGame() {
        if let roomAction {
            _ = roomAction(.sport("finish", 0, 0))
            return
        }
        guard !gameFinished else { return }
        saveFullStateToHistory()
        let result = reduce(.finish)
        guard result.accepted else {
            _ = fullStateHistory.popLast()
            _ = controller?.popHistory()
            return
        }
        apply(result.state)
        recordSnapshot(code: "finish")
        persistenceRevision &+= 1
    }

    private func saveFullStateToHistory(restoresNames: Bool = false) {
        fullStateHistory.append(
            BoxingHistoryEntry(
                state: coreState,
                restoresNames: restoresNames,
                recordedActionCount: controller?.recordedActionCount
            )
        )
        if fullStateHistory.count > 50 {
            fullStateHistory.removeFirst()
        }

        controller?.pushHistory(
            left: leftTeam.score,
            right: rightTeam.score,
            leftSets: leftTeam.sets,
            rightSets: rightTeam.sets
        )
    }

    private func reduce(_ intent: BoxingMatchIntent) -> ReduceResult<BoxingMatchState, BoxingMatchEvent> {
        reducer.reduce(state: coreState, intent: intent, at: Int64(Date().timeIntervalSince1970 * 1_000))
    }

    private func recordSnapshot(code: String) {
        controller?.recordScoreAction(
            action: "snapshot|\(code)|\(leftTeam.score),\(rightTeam.score)|\(leftTeam.sets ?? 0),\(rightTeam.sets ?? 0)"
        )
    }

    private var coreState: BoxingMatchState {
        .init(
            leftName: leftTeam.name,
            rightName: rightTeam.name,
            maxRounds: maxRounds,
            leftTotal: leftTeam.score,
            rightTotal: rightTeam.score,
            leftRoundsWon: leftTeam.sets ?? 0,
            rightRoundsWon: rightTeam.sets ?? 0,
            currentRound: currentRound,
            sidesSwapped: sidesSwapped,
            finished: gameFinished,
            outcome: outcome
        )
    }

    func apply(_ state: BoxingMatchState) {
        leftTeam.name = state.leftName
        rightTeam.name = state.rightName
        leftTeam.score = state.leftTotal
        rightTeam.score = state.rightTotal
        leftTeam.sets = state.leftRoundsWon
        rightTeam.sets = state.rightRoundsWon
        currentRound = state.currentRound
        maxRounds = state.maxRounds
        sidesSwapped = state.sidesSwapped
        outcome = state.outcome
        gameFinished = state.finished
    }
}

private extension BoxingMatchState {
    func normalizedFromLegacyPhysicalSideSwap() -> Self {
        guard sidesSwapped else { return self }
        var next = self
        swap(&next.leftName, &next.rightName)
        swap(&next.leftTotal, &next.rightTotal)
        swap(&next.leftRoundsWon, &next.rightRoundsWon)
        return next
    }
}
