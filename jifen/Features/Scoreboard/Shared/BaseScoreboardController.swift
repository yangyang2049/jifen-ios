//
//  BaseScoreboardController.swift
//  jifen
//
//  Base scoreboard controller - handles infrastructure services
//

import Foundation
import RecordCore
import ScoreCore
import UIKit

enum ScoreboardRecordIdentity {
    static func initial(prefix: String, resuming recordID: String?) -> String {
        recordID ?? next(prefix: prefix)
    }

    static func next(prefix: String) -> String {
        "\(prefix)_\(UUID().uuidString.lowercased())"
    }
}

class BaseScoreboardController: BaseScoreboardControllerProtocol {
    /// Match-scoped participant avatar snapshot. Injected into every record
    /// written through this controller so history is independent of later
    /// common-name avatar edits.
    var participantAvatars: [String: AvatarRef] = [:]
    /// True once this match produced an explicit avatar snapshot (including an
    /// empty one after clearing the last avatar). Legacy records leave it false
    /// so they never overwrite server avatars with an omitted/empty field.
    var participantAvatarsCaptured = false

    func setParticipantAvatars(_ avatars: [String: AvatarRef]) {
        participantAvatars = AvatarRef.sanitizeMap(avatars)
        participantAvatarsCaptured = true
    }
    // MARK: - Properties
    
    let config: ScoreboardControllerConfig
    
    var isTablet: Bool {
        Theme.usesPadLayout
    }
    
    var hideButtons: Bool = false
    var undoEnabled: Bool = true
    var swipeScreenshotEnabled: Bool = true
    
    // MARK: - History Management
    
    private var scoreHistory: [HistoryItem] = []
    
    // MARK: - Double Tap Exit
    
    private var exitClickTime: TimeInterval = 0
    
    // MARK: - Game Recording
    
    var gameStartTime: Date = Date()
    var gameRecordSaved: Bool = false
    var gameActions: [String] = [] // Simplified for now
    
    // MARK: - Initialization
    
    init(config: ScoreboardControllerConfig) {
        self.config = config
        self.undoEnabled = config.enableUndo
        self.swipeScreenshotEnabled = config.enableScreenshot
    }

    static func simpleScore() -> BaseScoreboardController {
        BaseScoreboardController(config: ScoreboardControllerConfig(gameType: .simpleScore))
    }

    static func football(gameType: ScoreCore.GameType = .football) -> BaseScoreboardController {
        BaseScoreboardController(config: ScoreboardControllerConfig(
            gameType: GameType(scoreCoreGameType: gameType) ?? .football
        ))
    }

    static func billiards() -> BaseScoreboardController {
        BaseScoreboardController(config: ScoreboardControllerConfig(
            gameType: .billiards,
            scoringOptions: []
        ))
    }

    static func boxing() -> BaseScoreboardController {
        BaseScoreboardController(config: ScoreboardControllerConfig(
            gameType: .boxing,
            scoringOptions: []
        ))
    }

    static func archery() -> BaseScoreboardController {
        BaseScoreboardController(config: ScoreboardControllerConfig(
            gameType: .archery,
            maxHistorySize: 80,
            scoringOptions: []
        ))
    }
    
    // MARK: - Vibration
    
    func performVibration(type: VibrationType) {
        switch type {
        case .light:
            VibrationManager.shared.vibrateLight()
        case .medium:
            VibrationManager.shared.vibrateMedium()
        case .heavy:
            VibrationManager.shared.vibrateHeavy()
        }
    }
    
    // MARK: - History Management
    
    func pushHistory(left: Int, right: Int, leftSets: Int? = nil, rightSets: Int? = nil, leftGames: Int? = nil, rightGames: Int? = nil) {
        let item = HistoryItem(
            left: left,
            right: right,
            leftSets: leftSets,
            rightSets: rightSets,
            leftGames: leftGames,
            rightGames: rightGames
        )
        scoreHistory.append(item)
        
        // Limit history size
        if scoreHistory.count > config.maxHistorySize {
            scoreHistory.removeFirst()
        }
    }
    
    func popHistory() -> HistoryItem? {
        guard !scoreHistory.isEmpty else { return nil }
        return scoreHistory.removeLast()
    }
    
    func clearHistory() {
        scoreHistory.removeAll()
    }
    
    // MARK: - Scoring Options (Override in subclasses)
    
    func getScoringOptions() -> [Int] {
        return config.scoringOptions
    }
    
    // MARK: - Game Recording
    
    func recordScoreAction(action: String) {
        if config.enableRecording {
            let timestamp = Int64(Date().timeIntervalSince1970 * 1_000)
            gameActions.append("\(timestamp)|\(action)")
        }
    }

    /// Stable checkpoint used by reducer-backed view models to keep the
    /// persisted action timeline on the same undo boundary as reducer state.
    /// The timestamped strings remain a compatibility format; only their
    /// count is needed to restore an exact prefix.
    var recordedActionCount: Int {
        gameActions.count
    }

    func restoreRecordedActions(to count: Int) {
        gameActions = Array(gameActions.prefix(max(0, min(count, gameActions.count))))
    }

    /// Starts a distinct match lifecycle without carrying record or undo state
    /// from the previous match into a "play again" flow.
    func beginNewMatch(at startTime: Date = Date()) {
        gameStartTime = startTime
        gameActions.removeAll()
        gameRecordSaved = false
        clearHistory()
    }
    
    func saveScoreboardRecord(
        id: String,
        endTime: Date,
        duration: TimeInterval,
        team1Name: String,
        team2Name: String,
        team1FinalScore: Int,
        team2FinalScore: Int,
        winner: String?,
        totalScoreChanges: Int,
        extraData: [String: Any],
        detailedActions: [DetailedScoreAction]? = nil,
        projectConfiguration: [String: Any]? = nil,
        stateSnapshot: Data? = nil,
        isFinished: Bool = true
    ) {
        // Allow saving with set scores if provided
        saveScoreboardRecord(
            id: id,
            endTime: endTime,
            duration: duration,
            team1Name: team1Name,
            team2Name: team2Name,
            team1FinalScore: team1FinalScore,
            team2FinalScore: team2FinalScore,
            team1SetScore: nil,
            team2SetScore: nil,
            winner: winner,
            totalScoreChanges: totalScoreChanges,
            extraData: extraData,
            detailedActions: detailedActions,
            projectConfiguration: projectConfiguration,
            stateSnapshot: stateSnapshot,
            isFinished: isFinished
        )
    }
    
    func saveRealtimeRecord<Snapshot: Encodable>(
        id: String,
        hasProgress: Bool,
        isFinished: Bool,
        team1Name: String,
        team2Name: String,
        team1FinalScore: Int,
        team2FinalScore: Int,
        team1SetScore: Int? = nil,
        team2SetScore: Int? = nil,
        winnerComparison: (left: Int, right: Int)? = nil,
        extraData: [String: Any] = [:],
        detailedActions: [DetailedScoreAction]? = nil,
        projectConfiguration: [String: Any]? = nil,
        snapshot: Snapshot,
        snapshotErrorLabel: String
    ) {
        guard hasProgress else { return }

        let endTime = (isFinished ? detailedActions?.matchFinishedAt : nil) ?? Date()
        let duration = endTime.timeIntervalSince(gameStartTime)

        var winnerIdentity: ScoreboardWinnerIdentity?
        if isFinished {
            let comparison = winnerComparison ?? (left: team1FinalScore, right: team2FinalScore)
            if comparison.left > comparison.right {
                winnerIdentity = .team(.team0)
            } else if comparison.right > comparison.left {
                winnerIdentity = .team(.team1)
            }
        }

        let snapshotData: Data
        do {
            snapshotData = try JSONEncoder().encode(snapshot)
        } catch {
            ScoreboardPersistenceFailureReporter.report(
                error,
                context: "Failed to encode \(snapshotErrorLabel) record \(id)"
            )
            return
        }

        saveScoreboardRecord(
            id: id,
            endTime: endTime,
            duration: duration,
            team1Name: team1Name,
            team2Name: team2Name,
            team1FinalScore: team1FinalScore,
            team2FinalScore: team2FinalScore,
            team1SetScore: team1SetScore,
            team2SetScore: team2SetScore,
            winner: winnerIdentity?.legacyToken,
            winnerIdentity: winnerIdentity,
            totalScoreChanges: gameActions.count,
            extraData: extraData,
            detailedActions: detailedActions,
            projectConfiguration: projectConfiguration,
            stateSnapshot: snapshotData,
            isFinished: isFinished
        )
    }

    func saveScoreboardRecord(
        id: String,
        endTime: Date,
        duration: TimeInterval,
        team1Name: String,
        team2Name: String,
        team1FinalScore: Int,
        team2FinalScore: Int,
        team1SetScore: Int?,
        team2SetScore: Int?,
        winner: String?,
        winnerIdentity: ScoreboardWinnerIdentity? = nil,
        totalScoreChanges: Int,
        extraData: [String: Any],
        detailedActions: [DetailedScoreAction]? = nil,
        projectConfiguration: [String: Any]? = nil,
        stateSnapshot: Data? = nil,
        isFinished: Bool = true
    ) {
        // Allow saving/updating records multiple times (e.g., for multi-set games)
        // ScoreboardRecordManager will handle updating records with the same ID
        
        // Create record
        var record = ScoreboardRecord(
            id: id,
            gameType: config.gameType,
            startTime: gameStartTime,
            endTime: endTime,
            duration: duration,
            team1Name: team1Name,
            team2Name: team2Name,
            team1FinalScore: team1FinalScore,
            team2FinalScore: team2FinalScore,
            team1SetScore: team1SetScore,
            team2SetScore: team2SetScore,
            winner: winner ?? winnerIdentity?.legacyToken,
            winnerIdentity: winnerIdentity,
            actions: gameActions,
            detailedActions: detailedActions,
            setResults: detailedActions.map { ScoreboardRecordActionAdapter.setResults(from: $0) },
            totalScoreChanges: totalScoreChanges,
            extraData: nil,
            projectConfiguration: projectConfiguration?.mapValues { AnyCodable($0) },
            stateSnapshot: stateSnapshot,
            status: .finished
        )
        
        // Convert extraData to AnyCodable and freeze the match avatar snapshot.
        var resolvedExtraData = extraData
        if participantAvatarsCaptured {
            resolvedExtraData["participantAvatars"] = Dictionary(uniqueKeysWithValues: participantAvatars.map { seat, ref in
                (seat, ["kind": ref.kind.rawValue, "value": ref.value] as [String: String])
            })
        }
        if !resolvedExtraData.isEmpty {
            record.extraData = resolvedExtraData.mapValues { AnyCodable($0) }
        }
        
        // Save to manager (will update if same ID exists)
        #if DEBUG
        print("[BaseScoreboardController] 💾 Attempting to save record: \(id) for game: \(config.gameType.rawValue)")
        #endif
        do {
            try ScoreboardLifecyclePersistence.save(record, finished: isFinished)
            
            // A finished record may be persisted repeatedly while the result UI
            // remains visible. Publish the expensive refresh only on the first
            // successful finished write for this match.
            if isFinished, !gameRecordSaved {
                gameRecordSaved = true
                DispatchQueue.main.async {
                    ScoreboardRecordsViewModel.shared.refreshRecords()
                    #if DEBUG
                    print("[BaseScoreboardController] 🔄 ViewModel refreshed after saving record")
                    #endif
                }
            }

            #if DEBUG
            print("[BaseScoreboardController] ✅ Record saved successfully: \(id)")
            #endif
        } catch {
            ScoreboardPersistenceFailureReporter.report(
                error,
                context: "Failed to save \(config.gameType.rawValue) record \(id)"
            )
            #if DEBUG
            print("[BaseScoreboardController] ❌ Failed to save record \(id): \(error)")
            #endif
        }
    }
    
    func getGameActions() -> [String] {
        return gameActions
    }
    
    func getGameStartTime() -> Date {
        return gameStartTime
    }
    
    // MARK: - Double Tap Exit
    
    /// Handle exit click (double tap to exit)
    /// - Returns: true if can exit, false if need to tap again
    func handleExitClick() -> Bool {
        let currentTime = Date().timeIntervalSince1970 * 1000 // milliseconds
        if currentTime - exitClickTime < 2000 && exitClickTime > 0 {
            exitClickTime = 0
            return true // Can exit
        }
        exitClickTime = currentTime
        return false // Need to tap again
    }

    var exitConfirmRemainingSeconds: TimeInterval? {
        guard exitClickTime > 0 else { return nil }
        let remainingMs = 2000 - (Date().timeIntervalSince1970 * 1000 - exitClickTime)
        return remainingMs > 0 ? remainingMs / 1000 : nil
    }
    
}
