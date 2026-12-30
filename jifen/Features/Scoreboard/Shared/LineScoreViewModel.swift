import Foundation
import Observation
import ScoreCore

struct LineScoreResumeState: Codable {
    var schemaVersion = 3
    let state: LineScoreState
    let undoHistory: [LineScoreViewModel.HistoryEntry]
    let intentTimeline: [String]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, state, undoHistory, intentTimeline
    }

    init(
        schemaVersion: Int = 3,
        state: LineScoreState,
        undoHistory: [LineScoreViewModel.HistoryEntry],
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
        state = try container.decode(LineScoreState.self, forKey: .state)
        undoHistory = try container.decodeIfPresent(
            [LineScoreViewModel.HistoryEntry].self,
            forKey: .undoHistory
        ) ?? []
        intentTimeline = try container.decodeIfPresent([String].self, forKey: .intentTimeline) ?? []
    }
}

/// UI adapter for S1 line-score boards. All score transitions are delegated to
/// `LineScoreReducer`; the inherited team model only mirrors reducer state for
/// the legacy template while those screens are migrated.
@Observable
class LineScoreViewModel: BaseScoreViewModel {
    struct HistoryEntry: Codable {
        let state: LineScoreState
        let restoresNames: Bool
        /// `nil` identifies a v1/v2 snapshot whose action boundary was not
        /// persisted. New snapshots always carry the exact prefix length.
        let recordedActionCount: Int?

        init(
            state: LineScoreState,
            restoresNames: Bool,
            recordedActionCount: Int? = nil
        ) {
            self.state = state
            self.restoresNames = restoresNames
            self.recordedActionCount = recordedActionCount
        }
    }

    /// Collaborative project mode: intents go to the room bridge; the local
    /// reducer, record and resume snapshot are not written twice.
    @ObservationIgnored var collaborativeMode = false
    @ObservationIgnored var collaborativeWritable = true
    @ObservationIgnored var collaborativeObserver: ((LineScoreIntent) -> Void)?

    private let reducer = LineScoreReducer()
    private var rules: LineScoreRuleSet
    private let defaultNames: ParticipantNamePair
    private var stateHistory: [HistoryEntry] = []
    var sessionState: LineScoreState { state }
    var resumeHistory: [HistoryEntry] { stateHistory }
    private(set) var persistenceRevision = 0
    override var recordsUndoActionInternally: Bool { true }
    override var recordsExchangeActionInternally: Bool { true }
    override var recordsResetActionInternally: Bool { true }

    func makeFreshMatchState() -> LineScoreState {
        reducer.reduce(
            state: state,
            intent: .reset,
            at: Int64(Date().timeIntervalSince1970 * 1_000)
        ).state
    }

    func restoreSession(state: LineScoreState, history: [HistoryEntry]) {
        stateHistory = Array(history.suffix(50))
        apply(state)
        controller?.clearHistory()
        for entry in stateHistory {
            controller?.pushHistory(left: entry.state.leftScore, right: entry.state.rightScore)
        }
    }

    func restoreSession(_ resumeState: LineScoreResumeState) {
        let requiresMigration = resumeState.schemaVersion < 2
        let state = requiresMigration
            ? resumeState.state.normalizedFromLegacyPhysicalSideSwap()
            : resumeState.state
        let history = requiresMigration
            ? resumeState.undoHistory.map {
                HistoryEntry(
                    state: $0.state.normalizedFromLegacyPhysicalSideSwap(),
                    restoresNames: $0.restoresNames
                )
            }
            : resumeState.undoHistory
        restoreSession(state: state, history: history)
    }

    init(
        controller: BaseScoreboardController?,
        rules: LineScoreRuleSet,
        defaultNames: ParticipantNamePair = DefaultParticipantNames.resolve(for: .simpleScore)
    ) {
        self.rules = rules
        self.defaultNames = defaultNames
        super.init(controller: controller, scoreRange: rules.minimum ... rules.maximum)
        leftTeam.name = defaultNames.left
        rightTeam.name = defaultNames.right
    }

    override func addScore(isLeft: Bool, points: Int) {
        dispatch(.adjust(side: isLeft ? .left : .right, delta: points))
    }

    override func subtractScore(isLeft: Bool, points: Int) {
        dispatch(.adjust(side: isLeft ? .left : .right, delta: -points))
    }

    override func adjustScore(isLeft: Bool, delta: Int) {
        dispatch(.adjust(side: isLeft ? .left : .right, delta: delta))
    }

    override func exchangeSides() { dispatch(.exchangeSides) }
    override func endGame() { dispatch(.finish) }
    override func reset() { dispatch(.reset) }

    override func confirmEditName(isLeft: Bool) {
        guard editState.editingSide == (isLeft ? .left : .right) else { return }
        let input = editState.currentInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = isLeft ? defaultNames.left : defaultNames.right
        let resolved = input.isEmpty ? fallback : input
        dispatch(.setNames(
            left: isLeft ? resolved : leftTeam.name,
            right: isLeft ? rightTeam.name : resolved
        ))
        editState.editingSide = nil
        editState.currentInput = ""
    }

    /// An administrative event changes history and persistence without changing the score.
    func recordAdministrativeSnapshot(code: String, annotation: String) {
        guard !collaborativeMode, !gameFinished else { return }
        pushUndoBoundary(state, restoresNames: false)
        recordSnapshot(code: code, annotation: annotation)
        persistenceRevision &+= 1
    }

    var undoRemovesSnapshot: Bool { false }

    override func undo() -> Bool {
        guard !collaborativeMode else { return false }
        guard controller?.undoEnabled ?? false,
              let entry = stateHistory.popLast() else { return false }
        let wasFinished = gameFinished
        _ = controller?.popHistory()
        var previous = entry.state
        if !entry.restoresNames {
            previous.leftName = leftTeam.name
            previous.rightName = rightTeam.name
        }
        // A normal score undo remains visible as score + undo in the audit
        // timeline. A finish-only transition is different: leaving its stale
        // terminal snapshot would produce duplicate match-finished sections
        // after resume and re-finish, so roll that boundary back exactly.
        if (wasFinished && !previous.finished) || undoRemovesSnapshot,
           let recordedActionCount = entry.recordedActionCount {
            controller?.restoreRecordedActions(to: recordedActionCount)
        }
        apply(previous)
        if !undoRemovesSnapshot || entry.recordedActionCount == nil { recordSnapshot(code: "undo") }
        persistenceRevision &+= 1
        return true
    }

    /// Applies the room projection without a local record/history write.
    func applyCollaborativeState(_ next: LineScoreState) {
        apply(next)
        persistenceRevision &+= 1
    }

    private func pushUndoBoundary(_ before: LineScoreState, restoresNames: Bool) {
        stateHistory.append(.init(
            state: before,
            restoresNames: restoresNames,
            recordedActionCount: controller?.recordedActionCount
        ))
        if stateHistory.count > 50 { stateHistory.removeFirst() }
        controller?.pushHistory(left: before.leftScore, right: before.rightScore)
    }

    private func dispatch(_ intent: LineScoreIntent) {
        if collaborativeMode {
            guard collaborativeWritable else { return }
            collaborativeObserver?(intent)
            return
        }
        let before = state
        guard let next = stateAfterApplying(intent, to: before) else { return }
        let restoresNames: Bool
        switch intent {
        case .exchangeSides, .setNames, .reset:
            restoresNames = true
        default:
            restoresNames = false
        }
        pushUndoBoundary(before, restoresNames: restoresNames)
        apply(next)
        recordSnapshot(
            code: operationCode(for: intent),
            annotation: snapshotAnnotation(for: intent)
        )
        persistenceRevision &+= 1
    }

    /// Subclasses can share a sport reducer while keeping the line-score
    /// presentation, undo boundaries, and persisted action format.
    func stateAfterApplying(_ intent: LineScoreIntent, to state: LineScoreState) -> LineScoreState? {
        let result = reducer.reduce(
            state: state, intent: intent, at: Int64(Date().timeIntervalSince1970 * 1_000)
        )
        return result.accepted ? result.state : nil
    }

    private func operationCode(for intent: LineScoreIntent) -> String {
        switch intent {
        case .pointWon, .adjust:
            return "score_adjust"
        case .setNames:
            return "edit_names"
        case .exchangeSides:
            return "exchange_side"
        case .finish:
            return "finish"
        case .reset:
            return "reset"
        }
    }

    /// Optional extra segment appended after the set scores, e.g. the football
    /// match-clock snapshot. Subclasses override to enrich their action log.
    func snapshotAnnotation(for intent: LineScoreIntent) -> String? { nil }

    private func recordSnapshot(code: String, annotation: String? = nil) {
        var action = "snapshot|\(code)|\(leftTeam.score),\(rightTeam.score)"
        if let annotation {
            // Keep the set-score segment present so the parser reads the
            // annotation from the sixth field.
            action += "||\(annotation)"
        }
        controller?.recordScoreAction(action: action)
    }

    private var state: LineScoreState {
        .init(
            leftName: leftTeam.name,
            rightName: rightTeam.name,
            rules: rules,
            leftScore: leftTeam.score,
            rightScore: rightTeam.score,
            sidesSwapped: sidesSwapped,
            finished: gameFinished
        )
    }

    private func apply(_ state: LineScoreState) {
        rules = state.rules
        leftTeam.name = state.leftName
        rightTeam.name = state.rightName
        leftTeam.score = state.leftScore
        rightTeam.score = state.rightScore
        sidesSwapped = state.sidesSwapped
        gameFinished = state.finished
    }
}

private extension LineScoreState {
    func normalizedFromLegacyPhysicalSideSwap() -> Self {
        guard sidesSwapped else { return self }
        var next = self
        swap(&next.leftName, &next.rightName)
        swap(&next.leftScore, &next.rightScore)
        return next
    }
}
