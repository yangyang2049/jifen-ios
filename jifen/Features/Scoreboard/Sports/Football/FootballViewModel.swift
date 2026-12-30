//
//  FootballViewModel.swift
//  jifen
//
//  Football scoreboard view model
//

import Foundation
import LinkCore
import LinkSync
import RecordCore
import ScoreCore

struct FootballResumeStateV2: Codable {
    static let currentSchemaVersion = 2
    var schemaVersion = currentSchemaVersion
    let lineScore: LineScoreResumeState
    var timer: FootballTimerStateV2
    var elapsedSubsecondMilliseconds: Int? = nil
}

@Observable
class FootballViewModel: LineScoreViewModel {
    let gameType: ScoreCore.GameType
    struct Entry: Identifiable {
        let id = UUID()
        let left: Bool
        let kind: FootballEvent.Kind
        let period: Int
        let elapsed: Int
        let subsecond: Int
        let players: [[FootballPlayer]]
        let registered: [Bool]
        let revision: Int
        var targetIndex: Int? = nil
        var previous: FootballEvent? = nil
    }

    var pendingEntry: Entry?
    private var guests: [[FootballPlayer]] = [[], []]

    func joinFootballPlayer(_ side: Int, player: FootballPlayer) {
        guard pendingEntry != nil, guests.indices.contains(side),
              !guests[side].contains(where: { $0.id == player.id }) else { return }
        guests[side].insert(player, at: 0)
    }

    @ObservationIgnored private var scoringAnnotation: String?
    override var undoRemovesSnapshot: Bool { true }

    // Clock ticks redraw both badges even when the event log has not changed.
    @ObservationIgnored private var lastReport: (actions: [String], half: Int, five: Bool, report: FootballReport)?

    var footballReport: FootballReport {
        _ = persistenceRevision
        let actions = controller?.gameActions ?? []
        let half = standaloneState.timer.halfLengthSeconds
        let five = gameType == .football5v5
        if let lastReport, lastReport.half == half, lastReport.five == five, lastReport.actions == actions {
            return lastReport.report
        }
        let report = FootballReport(FootballSnapshot.resolved(actions).compactMap(FootballSnapshot.parse), five: five, half: half)
        lastReport = (actions, half, five, report)
        return report
    }

    func openEntry(left: Bool, kind: FootballEvent.Kind, target: DetailedScoreAction? = nil) {
        guard !gameFinished, submitLinkedIntent == nil, !collaborativeMode, pendingEntry == nil else { return }
        let now = Int(clockDisplayElapsedMilliseconds)
        let teams = CommonNamesManager.shared.teamEntries()
        var rosters: [[FootballPlayer]] = [leftTeam.name, rightTeam.name].map { name in
            let team = teams.first { $0.name.caseInsensitiveCompare(name.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame }
            return (team?.players ?? []).map { FootballPlayer(id: $0.id, name: $0.name, number: $0.number) }
        }
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-UITestFootballRoster"), args.indices.contains(index + 1),
           let size = Int(args[index + 1]), (0...14).contains(size) {
            let numbers = ["7", "", "3", "5", "9", "8", "10", "1", "11", "6", "", "2", "12", "16"]
            let squads = [
                ["徐洋", "林浩", "王磊", "周凯", "何川", "孙晨", "张扬", "高飞", "李锐", "黄杰", "陈宇", "赵航", "肖峰", "吴桐"],
                ["陆远", "江帆", "吴迪", "马俊", "李明", "赵雷", "林风", "周正", "彭博", "方诚", "胡威", "郑平", "许川", "陈安"]
            ]
            rosters = squads.enumerated().map { side, names in
                let away = args.indices.contains(index + 2) ? Int(args[index + 2]) ?? size : size
                return names.prefix(side == 0 ? size : max(0, away)).enumerated().map { i, name in
                    FootballPlayer(id: "fixture-\(side)-\(i)", name: name, number: numbers[i])
                }
            }
        }
        #endif
        let registered = rosters.map { !$0.isEmpty }
        let rows = footballReport.rows
        for side in 0...1 {
            let team: RecordTeam = side == 0 ? .team1 : .team2
            let recorded = rows.filter { $0.team == team }.map { $0.player }
            var seen = Set(rosters[side].map { $0.id })
            let extras = (guests[side] + recorded).filter { seen.insert($0.id).inserted }
            rosters[side].insert(contentsOf: extras, at: 0)
        }
        var entry = Entry(left: left, kind: kind, period: clockStage, elapsed: now / 1000, subsecond: now % 1000,
                          players: rosters, registered: registered, revision: persistenceRevision)
        if let target {
            let actions = FootballSnapshot.resolved(controller?.gameActions ?? [])
            guard target.footballEvent?.kind.scores == true,
                  let index = actions.lastIndex(where: { raw in
                      guard let item = FootballSnapshot.parse(raw) else { return false }
                      return item.epochMilliseconds == target.epochMilliseconds && item.team == target.team &&
                             item.scores == target.scores && item.footballEvent == target.footballEvent
                  }) else { return }
            entry.targetIndex = index
            entry.previous = target.footballEvent
        }
        pendingEntry = entry
    }

    func reportForEntry(_ entry: Entry) -> FootballReport {
        guard let index = entry.targetIndex else { return footballReport }
        let actions = FootballSnapshot.resolved(controller?.gameActions ?? [])
        return FootballReport(actions.prefix(index).compactMap(FootballSnapshot.parse),
                              five: gameType == .football5v5, half: standaloneState.timer.halfLengthSeconds)
    }

    func submit(_ entry: Entry, event: FootballEvent, left: Bool? = nil) {
        defer { pendingEntry = nil }
        let team: RecordTeam = (event.kind.scores ? entry.left : left ?? entry.left) ? .team1 : .team2
        guard !gameFinished, submitLinkedIntent == nil, !collaborativeMode, persistenceRevision == entry.revision,
              entry.kind.scores == event.kind.scores,
              var play = reportForEntry(entry).validate(event, team: team) else { return }
        if let index = entry.targetIndex {
            play.elapsedSubsecondMs = entry.previous?.elapsedSubsecondMs
            guard play.kind.scores, play != entry.previous, let data = try? JSONEncoder().encode(play) else { return }
            recordAdministrativeSnapshot(code: "football_edit", annotation: "\(index)|\(data.base64EncodedString())")
            return
        }
        play.elapsedSubsecondMs = entry.subsecond
        guard let annotation = FootballSnapshot.annotation(team: team, period: entry.period, elapsed: entry.elapsed, event: play) else { return }
        if play.kind.scores {
            scoringAnnotation = annotation
            defer { scoringAnnotation = nil }
            super.addScore(isLeft: entry.left, points: 1)
        } else {
            recordAdministrativeSnapshot(code: "football_card", annotation: annotation)
        }
    }

    private var standaloneState: FootballMatchState
    private let clockAnchorWall: Int64
    private let clockAnchorUptime: UInt64
    private(set) var clockRevision = 0
    /// 足球到点触觉计数：只在实时走表路径递增，界面据此每事件只响一次。
    private(set) var clockFeedback = FootballClockFeedback()
    @ObservationIgnored var submitLinkedIntent: (@MainActor (LinkedScoreboardIntent) -> Bool)?
    private var confirmedLinkedState: FootballMatchState?
    private var linkedDisplayEpochMilliseconds: Int64 = 0
    private var finishedViaLink = false
    /// 统一结束弹窗选择「提前结束并保存」时为 true：终场记录标 endedEarly 且不判胜者。
    private(set) var earlyFinishRequested = false
    var hasMatchProgress: Bool {
        !(controller?.getGameActions().isEmpty ?? true)
            || leftTeam.score != 0
            || rightTeam.score != 0
            || standaloneState.timer.stage != 1
            || clockDisplayElapsedMilliseconds > 0
            || standaloneState.timer.stoppageSeconds.contains(where: { $0 > 0 })
    }
    func requestEarlyFinish() { earlyFinishRequested = true }
    func clearEarlyFinishRequest() { earlyFinishRequested = false }

    init(
        controller: BaseScoreboardController? = nil,
        gameType: ScoreCore.GameType = .football,
        halfLengthSeconds: Int = 45 * 60
    ) {
        self.gameType = gameType
        let now = Self.wallClockMilliseconds()
        clockAnchorWall = now
        clockAnchorUptime = DispatchTime.now().uptimeNanoseconds
        let left = NSLocalizedString("team_home", comment: "Home Team")
        let right = NSLocalizedString("team_away", comment: "Away Team")
        standaloneState = FootballMatchReducer.initial(
            leftName: left, rightName: right, isFiveAside: gameType == .football5v5,
            halfLengthSeconds: halfLengthSeconds, startsImmediately: false, at: now
        )
        super.init(controller: controller, rules: .nonNegative)
        leftTeam = TeamData(name: left, score: 0)
        rightTeam = TeamData(name: right, score: 0)
    }

    func getScoringOptions() -> [Int] {
        return [1] // Football: typically just +1 for goals
    }

    func getWinnerName() -> String {
        guard gameFinished else { return "" }
        if leftTeam.score > rightTeam.score { return leftTeam.name }
        if rightTeam.score > leftTeam.score { return rightTeam.name }
        return ""
    }

    private static func wallClockMilliseconds() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1_000)
    }

    private var localClockMilliseconds: Int64 {
        clockAnchorWall + Int64((DispatchTime.now().uptimeNanoseconds - clockAnchorUptime) / 1_000_000)
    }

    private var activeFootballState: FootballMatchState { confirmedLinkedState ?? standaloneState }
    func roomInvitationClock(at time: Int64) -> FootballMatchState {
        FootballMatchReducer.settleClock(state: activeFootballState, at: time)
    }

    var clockStage: Int { activeFootballState.timer.stage }
    var clockPeriodLengthSeconds: Int { activeFootballState.currentPeriodLengthSeconds }
    var clockStoppageSeconds: Int { activeFootballState.currentStoppageSeconds }
    var clockIsRunning: Bool {
        activeFootballState.timer.isRunning && (confirmedLinkedState == nil || !clockPeriodCompleted)
    }
    var clockIsTimeUp: Bool { clockElapsedSeconds >= activeFootballState.targetSeconds }
    var clockElapsedSeconds: Int {
        activeFootballState.displayElapsedSeconds(
            at: confirmedLinkedState == nil ? localClockMilliseconds : linkedDisplayEpochMilliseconds
        )
    }
    var clockDisplayElapsedMilliseconds: Int64 {
        guard gameType == .football5v5 else { return Int64(clockElapsedSeconds) * 1_000 }
        let sample = confirmedLinkedState == nil ? localClockMilliseconds : Self.wallClockMilliseconds()
        return activeFootballState.displayElapsedMilliseconds(at: sample)
    }

    var clockMainDisplaySeconds: Int {
        let elapsed = min(clockElapsedSeconds, clockPeriodLengthSeconds)
        return gameType == .football5v5 ? clockPeriodLengthSeconds - elapsed : elapsed
    }
    var clockStoppageElapsedSeconds: Int { max(0, clockElapsedSeconds - clockPeriodLengthSeconds) }
    var clockPeriodCompleted: Bool { clockIsTimeUp }
    var awaitsKickoff: Bool {
        !clockIsRunning && (!activeFootballState.kickedOff
            || (gameType == .football5v5 && clockStage == 2 && clockDisplayElapsedMilliseconds == 0))
    }
    var allowsStoppageTime: Bool { activeFootballState.allowsStoppageTime }

    func formattedClock() -> String {
        if gameType == .football5v5 {
            let remaining = Int64(clockPeriodLengthSeconds) * 1_000 - clockDisplayElapsedMilliseconds
            return formatFootballCountdownTenths(remainingMilliseconds: remaining)
        }
        let seconds = max(0, clockMainDisplaySeconds)
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    func formattedStoppageClock() -> String {
        let seconds = max(0, clockStoppageElapsedSeconds)
        return String(format: "+%02d:%02d", seconds / 60, seconds % 60)
    }

    @discardableResult
    func toggleClock() -> Bool {
        sendClockIntent(clockIsRunning ? .pauseClock : .startClock)
    }

    func addStoppage(_ seconds: Int) {
        sendClockIntent(.addStoppage(seconds: seconds))
    }

    var canUndoLastStoppage: Bool { !activeFootballState.stoppageHistory.isEmpty }

    func undoLastStoppage() {
        sendClockIntent(.undoLastStoppage)
    }

    @discardableResult
    func advanceClockStage() -> Bool {
        sendClockIntent(.advanceStage)
    }

    @discardableResult
    private func sendClockIntent(_ intent: FootballMatchIntent) -> Bool {
        if let submitLinkedIntent { return submitLinkedIntent(.football(intent)) }
        let result = FootballMatchReducer().reduce(
            state: localState(with: sessionState), intent: intent, at: localClockMilliseconds
        )
        guard result.accepted else { return false }
        standaloneState = result.state
        clockRevision &+= 1
        return true
    }

    /// 每秒实时刷新：先结算到点，再记录一次性触觉事件（进入补时 / 阶段到点）。
    /// 计数只在走表推进时递增；恢复、重置、换半场只对齐，界面据此只响一次。
    func tickClock() {
        let wasRunning = clockIsRunning
        _ = checkClockExpiry()
        clockFeedback.recordLiveAdvance(
            state: activeFootballState,
            elapsedSeconds: clockElapsedSeconds,
            wasRunning: wasRunning,
            at: Self.wallClockMilliseconds()
        )
    }

    func checkClockExpiry() -> Bool {
        let wasRunning = clockIsRunning
        if confirmedLinkedState != nil {
            linkedDisplayEpochMilliseconds = Self.wallClockMilliseconds()
            return wasRunning && clockPeriodCompleted
        }
        guard wasRunning, clockIsTimeUp else { return false }
        standaloneState = FootballMatchReducer.settleClock(state: standaloneState, at: localClockMilliseconds)
        clockRevision &+= 1
        return true
    }

    func restoreFootballSession(_ resumeState: FootballResumeStateV2) {
        restoreSession(resumeState.lineScore)
        if gameType == .football5v5 {
            var restored = makeStandaloneState(
                timer: resumeState.timer, elapsedSubsecondMilliseconds: resumeState.elapsedSubsecondMilliseconds ?? 0
            )
            if restored.timer.savedWallClockMilliseconds > 0 {
                restored = FootballMatchReducer.settleClock(state: restored, at: Self.wallClockMilliseconds())
            }
            restored.timer.savedWallClockMilliseconds = localClockMilliseconds
            standaloneState = restored
        } else {
            var restored = FootballMatchClockSession(state: resumeState.timer, gameType: gameType)
            restored.reconcileAfterRestore()
            var timer = restored.state
            timer.savedWallClockMilliseconds = localClockMilliseconds
            standaloneState = makeStandaloneState(timer: timer)
        }
        clockFeedback.align(
            state: standaloneState,
            elapsedSeconds: clockElapsedSeconds,
            at: Self.wallClockMilliseconds()
        )
        clockRevision &+= 1
    }

    /// Earlier sessions had no clock. Keep their score at a paused first period.
    func restoreLegacyFootballSession(_ resumeState: LineScoreResumeState? = nil) {
        if let resumeState { restoreSession(resumeState) }
        standaloneState = makeStandaloneState(timer: .init(
            halfLengthSeconds: standaloneState.timer.halfLengthSeconds,
            savedWallClockMilliseconds: localClockMilliseconds
        ))
        clockFeedback.align(
            state: standaloneState,
            elapsedSeconds: clockElapsedSeconds,
            at: Self.wallClockMilliseconds()
        )
        clockRevision &+= 1
    }

    func resetClock(halfLengthSeconds: Int? = nil) {
        finishedViaLink = false
        standaloneState = FootballMatchReducer.initial(
            leftName: leftTeam.name, rightName: rightTeam.name, isFiveAside: gameType == .football5v5,
            halfLengthSeconds: halfLengthSeconds ?? standaloneState.timer.halfLengthSeconds,
            startsImmediately: false, at: localClockMilliseconds
        )
        clockFeedback.align(
            state: standaloneState,
            elapsedSeconds: clockElapsedSeconds,
            at: Self.wallClockMilliseconds()
        )
        clockRevision &+= 1
    }

    private func makeStandaloneState(
        timer: FootballTimerStateV2, elapsedSubsecondMilliseconds: Int = 0
    ) -> FootballMatchState {
        FootballMatchState(
            leftName: leftTeam.name, rightName: rightTeam.name, leftScore: leftTeam.score,
            rightScore: rightTeam.score, timer: timer, isFiveAside: gameType == .football5v5,
            sidesSwapped: sidesSwapped, finished: gameFinished,
            elapsedSubsecondMilliseconds: elapsedSubsecondMilliseconds
        )
    }

    private func localState(with score: LineScoreState) -> FootballMatchState {
        var state = standaloneState
        state.leftName = score.leftName
        state.rightName = score.rightName
        state.leftScore = score.leftScore
        state.rightScore = score.rightScore
        state.sidesSwapped = score.sidesSwapped
        state.finished = score.finished
        return state
    }

    override func stateAfterApplying(_ intent: LineScoreIntent, to score: LineScoreState) -> LineScoreState? {
        let current = localState(with: score)
        let footballIntent: FootballMatchIntent
        var repetitions = 1
        switch intent {
        case .pointWon(let side):
            footballIntent = .goal(side: side)
        case .adjust(let side, let delta):
            let previous = side == .left ? score.leftScore : score.rightScore
            let (sum, overflow) = previous.addingReportingOverflow(delta)
            let target = score.rules.clamp(overflow ? (delta > 0 ? Int.max : Int.min) : sum)
            guard target != previous else { return nil }
            footballIntent = target > previous ? .goal(side: side) : .subtractGoal(side: side)
            repetitions = abs(target - previous)
        case .exchangeSides:
            footballIntent = .exchangeSides
        case .setNames(let left, let right):
            footballIntent = .setNames(left: left, right: right)
        case .finish:
            footballIntent = .finish
        case .reset:
            footballIntent = .reset()
        }
        var next = current
        let now = localClockMilliseconds
        for _ in 0..<repetitions {
            let result = FootballMatchReducer().reduce(state: next, intent: footballIntent, at: now)
            guard result.accepted else { return nil }
            next = result.state
        }
        standaloneState = next
        return LineScoreState(
            leftName: next.leftName, rightName: next.rightName, rules: score.rules,
            leftScore: next.leftScore, rightScore: next.rightScore,
            sidesSwapped: next.sidesSwapped, finished: next.finished
        )
    }

    override func snapshotAnnotation(for intent: LineScoreIntent) -> String? {
        if let scoringAnnotation { return scoringAnnotation }
        if case .adjust(let side, _) = intent {
            return FootballSnapshot.annotation(team: side == .left ? .team1 : .team2,
                period: clockStage, elapsed: clockElapsedSeconds, event: nil)
        }
        switch intent {
        case .pointWon, .adjust(_, delta: 1...):
            return FootballClockAnnotation.encode(
                period: standaloneState.timer.stage, elapsedSeconds: standaloneState.timer.elapsedSeconds
            )
        default:
            return nil
        }
    }

    // MARK: - Linked session

    func applyLinkedState(_ state: FootballMatchState) {
        // Retain the exact anchor and fractional carry from the sequencer. Ticks update display time only.
        confirmedLinkedState = state
        linkedDisplayEpochMilliseconds = Int64(Date().timeIntervalSince1970 * 1_000)
        leftTeam.name = state.leftName
        rightTeam.name = state.rightName
        leftTeam.score = state.leftScore
        rightTeam.score = state.rightScore
        sidesSwapped = state.sidesSwapped
        finishedViaLink = state.finished
        gameFinished = state.finished
        clockRevision &+= 1
    }

    func continueStandaloneFromLink(actions: [DetailedScoreAction]) {
        submitLinkedIntent = nil
        guard let state = confirmedLinkedState else { return }
        standaloneState = FootballMatchReducer.settleClock(state: state, at: Self.wallClockMilliseconds())
        standaloneState.timer.savedWallClockMilliseconds = localClockMilliseconds
        confirmedLinkedState = nil
        // 联动转独立是恢复语义：只对齐计数，不在切换瞬间补震。
        clockFeedback.align(
            state: standaloneState,
            elapsedSeconds: clockElapsedSeconds,
            at: Self.wallClockMilliseconds()
        )
        if !state.finished {
            controller?.gameActions = actions.compactMap(Self.standaloneAction)
        }
        restoreSession(state: sessionState, history: [])
        clockRevision &+= 1
    }

    /// Only score and administrative actions belonged to the published line-score timeline.
    private static func standaloneAction(_ action: DetailedScoreAction) -> String? {
        guard let timestamp = action.epochMilliseconds, let operationCode = action.operationCode,
              action.scores.count == 2 else { return nil }
        let code: String
        switch operationCode {
        case "goal", "goal_subtracted", "score_adjust": code = "score_adjust"
        case "undo": code = "undo"
        case "edit_name", "edit_names": code = "edit_names"
        case "exchange_sides", "exchange_side": code = "exchange_side"
        default: return nil
        }
        let snapshot = "\(timestamp)|snapshot|\(code)|\(action.scores[0]),\(action.scores[1])"
        guard let period = action.footballPeriod,
              let elapsed = action.footballElapsedSeconds,
              let annotation = FootballClockAnnotation.encode(period: period, elapsedSeconds: elapsed) else { return snapshot }
        return "\(snapshot)||\(annotation)"
    }

    override func addScore(isLeft: Bool, points: Int) {
        guard submitLinkedIntent != nil else {
            if points == 1 && !collaborativeMode { openEntry(left: isLeft, kind: .goal) }
            else { super.addScore(isLeft: isLeft, points: points) }
            return
        }
        adjustScore(isLeft: isLeft, delta: points)
    }

    override func subtractScore(isLeft: Bool, points: Int) {
        guard submitLinkedIntent != nil else {
            super.subtractScore(isLeft: isLeft, points: points)
            return
        }
        if points == 1 { adjustScore(isLeft: isLeft, delta: -1) }
    }

    override func adjustScore(isLeft: Bool, delta: Int) {
        guard let submitLinkedIntent else {
            super.adjustScore(isLeft: isLeft, delta: delta)
            return
        }
        let side: MatchSide = isLeft ? .left : .right
        switch delta {
        case 1: _ = submitLinkedIntent(.football(.goal(side: side)))
        case -1: _ = submitLinkedIntent(.football(.subtractGoal(side: side)))
        default: break
        }
    }

    override func exchangeSides() {
        guard let submitLinkedIntent else {
            super.exchangeSides()
            return
        }
        _ = submitLinkedIntent(.football(.exchangeSides))
    }

    override func confirmEditName(isLeft: Bool) {
        guard let submitLinkedIntent else {
            super.confirmEditName(isLeft: isLeft)
            return
        }
        guard editState.editingSide == (isLeft ? .left : .right) else { return }
        let input = editState.currentInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let defaults = DefaultParticipantNames.resolve(for: .simpleScore)
        let name = input.isEmpty ? (isLeft ? defaults.left : defaults.right) : input
        let accepted = submitLinkedIntent(.football(.setNames(
            left: isLeft ? name : leftTeam.name,
            right: isLeft ? rightTeam.name : name
        )))
        if accepted {
            editState.editingSide = nil
            editState.currentInput = ""
        }
    }

    override func reset() {
        earlyFinishRequested = false
        guard submitLinkedIntent == nil else { return }
        guests = [[], []]
        super.reset()
    }

    override func endGame() {
        if let submitLinkedIntent {
            _ = submitLinkedIntent(.finish)
            return
        }
        super.endGame()
        clockRevision &+= 1
    }

    override func undo() -> Bool {
        if let submitLinkedIntent { return submitLinkedIntent(.undo(targetOpId: nil)) }
        // Android 3.1 keeps score undo and injury-time undo as separate
        // commands. The scoreboard's generic Undo must therefore only consume
        // the line-score reducer history; `undoLastStoppage()` owns stoppage
        // rollback and clock/stage operations never enter the score undo stack.
        guard super.undo() else { return false }
        standaloneState = localState(with: sessionState)
        return true
    }

    // MARK: - Real-time Record Saving

    func saveGameRecordInRealTime(recordID: String, isGameFinished: Bool = false) {
        guard submitLinkedIntent == nil, !finishedViaLink else { return }
        #if DEBUG
        print("[FootballViewModel] 💾 Saving football record in real-time (isGameFinished: \(isGameFinished))")
        #endif
        let finished = isGameFinished || gameFinished
        let hasProgress = !(controller?.getGameActions().isEmpty ?? true)
            || leftTeam.score != 0
            || rightTeam.score != 0
            || standaloneState.timer.stage != 1
            || clockDisplayElapsedMilliseconds > 0
            || standaloneState.timer.stoppageSeconds.contains(where: { $0 > 0 })
            || finished
        guard hasProgress else { return }

        let resumeState = LineScoreResumeState(
            state: sessionState,
            undoHistory: resumeHistory,
            intentTimeline: controller?.getGameActions() ?? []
        )
        let savedWallClock = Self.wallClockMilliseconds()
        let settled = FootballMatchReducer.settleClock(state: standaloneState, at: localClockMilliseconds)
        var persistedTimer = settled.timer
        persistedTimer.savedWallClockMilliseconds = savedWallClock
        if finished {
            persistedTimer.isRunning = false
        }
        let footballResume = FootballResumeStateV2(
            lineScore: resumeState, timer: persistedTimer,
            elapsedSubsecondMilliseconds: gameType == .football5v5 ? settled.elapsedSubsecondMilliseconds : nil
        )

        let early = earlyFinishRequested && finished && submitLinkedIntent == nil && !finishedViaLink
        controller?.saveRealtimeRecord(
            id: recordID,
            hasProgress: true,
            isFinished: finished,
            team1Name: leftTeam.name,
            team2Name: rightTeam.name,
            team1FinalScore: leftTeam.score,
            team2FinalScore: rightTeam.score,
            // Football has periods but no independent set score. Persisting a
            // synthetic 1:1 made a genuine 2:0 result render and share as 1:1.
            team1SetScore: nil,
            team2SetScore: nil,
            // 提前结束：不判定胜者，并写入 endedEarly 标记（对齐 applyingEarlyFinish）。
            winnerComparison: early ? (left: 0, right: 0) : nil,
            extraData: early ? [MatchEndSession.endedEarlyKey: true] : [:],
            projectConfiguration: [
                ScoreboardRecordConfiguration.Key.scoreCoreGameType: gameType.rawValue,
                "minimumScore": LineScoreRuleSet.nonNegative.minimum,
                "maximumScore": LineScoreRuleSet.nonNegative.maximum,
                "ruleProfileVersion": 1,
                "footballHalfLengthSeconds": standaloneState.timer.halfLengthSeconds,
                "showMatchTime": true
            ],
            snapshot: footballResume,
            snapshotErrorLabel: "football"
        )
        #if DEBUG
        print("[FootballViewModel] ✅ Football record saved successfully")
        #endif
    }
}
