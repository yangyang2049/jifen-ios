import SwiftUI
import ScoreCore
import RecordCore

/// A standalone board's checkpoint and the room's initial display projection, captured together.
struct CoScoringBoardInvitation {
    let gameType: String
    let project: CoScoreProjectState
    let participants: [CoScoreJSON]
    let redName: String
    let blueName: String
    let redScore: Int
    let blueScore: Int
    let localRecordID: UUID?
    let localBoardRecordID: String?

    init(gameType: String, project: CoScoreProjectState, participants: [CoScoreJSON],
         redName: String, blueName: String, redScore: Int, blueScore: Int, localRecordID: UUID?, localBoardRecordID: String? = nil) {
        self.gameType = gameType
        self.project = project
        self.participants = participants
        self.redName = redName
        self.blueName = blueName
        self.redScore = redScore
        self.blueScore = blueScore
        self.localRecordID = localRecordID
        self.localBoardRecordID = localBoardRecordID
    }

    init(project: CoScoreProjectState, display: ScoreboardDisplayState, localRecordID: String) {
        let teams = display.teams.sorted { $0.order < $1.order }
        let players = (display.players ?? []).sorted { $0.order < $1.order }
        self.init(gameType: display.gameType, project: project,
                  participants: CoScoringRoomParticipants.encode(display, at: Int64(display.updatedAt)),
                  redName: teams.first?.name ?? players.first?.name ?? "",
                  blueName: teams.dropFirst().first?.name ?? players.dropFirst().first?.name ?? "",
                  redScore: teams.first?.score ?? players.first?.score ?? 0,
                  blueScore: teams.dropFirst().first?.score ?? players.dropFirst().first?.score ?? 0,
                  localRecordID: ManualResumeSessionStore.sessionID(for: localRecordID),
                  localBoardRecordID: localRecordID)
    }
}

/// The source view remains mounted under the room cover. Its disappearance
/// callbacks must not overwrite a checkpoint written by the host.
@MainActor
final class CoScoringDraftHandoff {
    private static var reservations: [UUID: Int] = [:]
    private let id: UUID

    init(_ id: UUID) {
        self.id = id
        Self.reservations[id, default: 0] += 1
    }

    deinit {
        Task { @MainActor [id] in
            if let count = Self.reservations[id], count > 1 {
                Self.reservations[id] = count - 1
            } else {
                Self.reservations.removeValue(forKey: id)
            }
        }
    }

    static func blocksLocalWrites(_ id: UUID) -> Bool {
        reservations[id] != nil
    }
}

@MainActor
extension CoScoringActiveBoard {
    static func make(snapshot: CoScoreSnapshot, gameType: String) -> CoScoringActiveBoard? {
        guard let project = snapshot.projectState else { return nil }
        if let checkpoint = CoScoreBasketballCodec.decode(project, gameType: gameType),
           let bridge = CoScoringBasketballBridge(gameType: gameType, checkpoint: checkpoint, revision: snapshot.revision) {
            return CoScoringActiveBoard(.basketball(bridge))
        }
        if let adapter = (TennisRoomProject(gameType) as (any NativeRoomProjectAdapter)?)
            ?? NativeSpecialtyRoomCatalog.adapter(for: gameType),
           let bridge = NativeRoomProjectBridge(adapter: adapter, snapshot: snapshot) {
            return CoScoringActiveBoard(.native(bridge))
        }
        guard let sport = CoScoreS1ProjectCatalog.gameType(forWire: gameType),
              let checkpoint = CoScoreS1WireCodec.decode(project, gameType: sport),
              let bridge = CoScoringS1Bridge(gameType: sport, checkpoint: checkpoint, revision: snapshot.revision) else {
            return nil
        }
        return CoScoringActiveBoard(.s1(bridge))
    }
}

extension EnvironmentValues {
    @Entry var scoreboardInvitationRequested: Binding<Bool>? = nil
    @Entry var isCoScoringBoard = false
}

extension View {
    func scoreboardRoomInvitation(
        enabled: Bool = true,
        capture: @escaping () -> CoScoringBoardInvitation?,
        onLeaveBoard: (() -> Void)? = nil
    ) -> some View {
        modifier(ScoreboardRoomInvitationModifier(enabled: enabled, capture: capture, onLeaveBoard: onLeaveBoard))
    }
}

private struct ScoreboardRoomInvitationModifier: ViewModifier {
    let enabled: Bool
    let capture: () -> CoScoringBoardInvitation?
    let onLeaveBoard: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isCoScoringBoard) private var isCoScoringBoard
    @State private var invitationRequested = false
    @State private var working = false
    @State private var login = false
    @State private var showingRoom = false
    @State private var board: CoScoringActiveBoard?
    @State private var draftHandoff: CoScoringDraftHandoff?
    @State private var error: String?

    func body(content: Content) -> some View {
        content
            // Keep the menu's environment stable as the underlying board lays out.
            .environment(\.scoreboardInvitationRequested, enabled && !working && !isCoScoringBoard ? $invitationRequested : nil)
            .onChange(of: invitationRequested) { _, requested in
                guard requested else { return }
                invitationRequested = false
                invite()
            }
            .allowsHitTesting(!working && !showingRoom)
            .accessibilityHidden(showingRoom)
            .sheet(isPresented: $login, onDismiss: loginDismissed) {
                RoomLoginPrompt()
            }
            // 计分房间是整页导航：活跃房间与计分板内禁用左缘右滑，避免绕过房间退出/结束确认。
            .pushCover(
                isPresented: $showingRoom,
                allowsEdgeSwipe: !CoScoringSession.shared.isActive,
                onDismiss: roomDismissed
            ) {
                CoScoringRoomHomeView(initialBoard: board, onExit: closeRoom)
            }
            .alert(error ?? "", isPresented: showsError, actions: {
                Button(NSLocalizedString("confirm", comment: ""), action: clearError)
            })
    }

    private var showsError: Binding<Bool> {
        Binding(get: { error != nil }, set: { if !$0 { clearError() } })
    }

    private func clearError() { error = nil }
    private func closeRoom() { showingRoom = false }

    private func loginDismissed() {
        if SessionStore.shared.isAuthenticated { invite() }
    }

    private func roomDismissed() {
        board = nil
        if let onLeaveBoard { onLeaveBoard() } else { dismiss() }
    }

    private func invite() {
        guard enabled, !working, !isCoScoringBoard else { return }
        guard SessionStore.shared.isAuthenticated else {
            login = true
            return
        }
        guard let seed = capture(), !seed.participants.isEmpty else {
            error = NSLocalizedString("sync_start_failed", value: "开启同步失败，请稍后重试", comment: "")
            return
        }
        working = true
        Task { @MainActor in
            defer { working = false }
            let session = CoScoringSession.shared
            guard await session.createBoardRoom(seed) else {
                error = session.errorMessage ?? NSLocalizedString("sync_start_failed", value: "开启同步失败，请稍后重试", comment: "")
                return
            }
            if let id = seed.localRecordID {
                draftHandoff = CoScoringDraftHandoff(id)
            }
            if let snapshot = session.snapshot {
                board = CoScoringActiveBoard.make(snapshot: snapshot, gameType: seed.gameType)
            }
            showingRoom = true
            try? await Task.sleep(for: .milliseconds(600))
            guard showingRoom else { return }
            let rawCode = await session.hostInviteCode()
            guard showingRoom else { return }
            guard let rawCode else {
                session.showToast(session.errorMessage ?? NSLocalizedString(
                    "scoring_room_code_refresh_failed", value: "房间码刷新失败，请稍后重试", comment: ""
                ))
                return
            }
            let code = CoScoreRoomCode.sixDigits(rawCode)
            guard code.count == 6 else { return }
            let title = NSLocalizedString(
                "scoring_room_share_text",
                value: "邀请你查看实时比分\n\n房间码：%@\n在「全能计分器」App 或网页输入房间码即可查看。\n\n下载「全能计分器」\nhttps://jifenqi.com/download",
                comment: ""
            )
            if !CoScoringShareSupport.present(text: String.localizedStringWithFormat(title, code)) {
                session.showToast(NSLocalizedString(
                    "scoring_room_share_unavailable",
                    value: "系统分享不可用，请改为复制房间码",
                    comment: ""
                ))
            }
        }
    }
}

extension CoScoringBoardInvitation {
    static func line(
        game: ScoreCore.GameType, state: LineScoreState, controller: BaseScoreboardController, recordID: String,
        showMatchTime: Bool = false, footballClock: CoScoreJSON? = nil, stoppage: [Int] = []
    ) -> Self? {
        guard !state.finished else { return nil }
        let settings = CoScoreS1Settings(startedAt: milliseconds(controller.gameStartTime), showMatchTime: showMatchTime,
                                        footballClock: footballClock, footballInjuryHistory: stoppage)
        return s1(.init(gameType: game, kind: .line, payload: .line(state: state), settings: settings,
                        actions: controllerActions(controller, game: GameType(scoreCoreGameType: game) ?? .simpleScore)), recordID: recordID)
    }

    static func controllerActions(_ controller: BaseScoreboardController, game: GameType) -> [CoScoreJSON] {
        let actions = controller.getGameActions()
        let record = ScoreboardRecord(id: "", gameType: game, startTime: controller.gameStartTime,
            team1Name: "", team2Name: "", team1FinalScore: 0, team2FinalScore: 0,
            actions: actions, totalScoreChanges: actions.count)
        return CoScoringBoardActionRows.encode(ScoreboardRecordActionAdapter.actions(for: record))
    }

    static func basketball(_ store: BasketballSessionStore) -> Self? {
        let now = CoScoringSession.shared.basketballNow
        let checkpoint = store.roomInvitationCheckpoint(at: now)
        let state = checkpoint.state
        guard !state.finished else { return nil }
        let game = state.gameMode == .threeXThree ? "three_basketball" : "basketball"
        return .init(
            gameType: game,
            project: CoScoreBasketballCodec.encode(gameType: game, state: state,
                                                  anchorEpochMs: checkpoint.anchorEpochMs, clockStarted: checkpoint.clockStarted),
            participants: CoScoreBasketballDisplay.participants(gameType: game, state: state, updatedAt: now,
                                                                 clockStarted: checkpoint.clockStarted),
            redName: state.leftName, blueName: state.rightName, redScore: state.leftScore, blueScore: state.rightScore,
            localRecordID: store.sessionId, localBoardRecordID: store.sessionId.uuidString
        )
    }

    static func rally(_ store: RallySessionStore, showMatchTime: Bool) -> Self? {
        let state = store.state
        guard !state.finished else { return nil }
        let game = store.gameType
        let recordID = store.sessionId.uuidString
        let actions = CoScoringBoardActionRows.encode(store.roomInvitationActions)
        let at = milliseconds(store.startedAt)
        if CoScoreS1ProjectCatalog.supports(game) {
            let names = state.doubles?.playerNames ?? []
            let formats = state.competitionPlayerNames ?? []
            var settings = CoScoreS1Settings(
                doublesNames: .init(redTopName: names.first, redBottomName: names.dropFirst(2).first,
                                    blueTopName: names.dropFirst().first, blueBottomName: names.dropFirst(3).first,
                                    redThirdName: formats.dropFirst(2).first, blueThirdName: formats.dropFirst(5).first),
                badmintonMode: game == .badmintonDoubles ? "doubles" : game == .badminton ? "singles" : nil,
                competitionFormat: state.competitionFormat?.rawValue, startedAt: at, showMatchTime: showMatchTime
            )
            if !store.volleyballTimeouts.events.isEmpty { settings.volleyballTimeouts = store.volleyballTimeouts.events }
            return s1(.init(gameType: game, kind: .rally, payload: .rally(state: state), settings: settings,
                            actions: actions), recordID: recordID)
        }
        guard ["pickleball", "pickleball_doubles", "foosball", "foosball_doubles"].contains(game.rawValue) else { return nil }
        let rules = NativeRoomCourtRules(game: game.rawValue)
        return specialty(rules, root: rules.boardSeed(state, startedAt: Int(at), actions: actions), recordID: recordID)
    }

    static func specialty(_ rules: any SpecialtyRules, root: RoomFields?, recordID: String) -> Self? {
        guard let root else { return nil }
        let rawCodecs = ["s3.multi.v1", "s2.eight-ball.v1", "s2.nine-ball.v1", "s2.snooker.v1"]
        guard let payload = rawCodecs.contains(rules.codec) ? CoScoreJSON.object(root) : RoomWirePacking.pack(root) else {
            return nil
        }
        let project = CoScoreProjectState(codec: rules.codec, payload: payload)
        let adapter = NativeSpecialtyAdapter(rules)
        guard let display = adapter.display(project) else { return nil }
        return .init(project: project, display: display, localRecordID: recordID)
    }

    static func tennis(_ store: TennisSessionStore) -> Self? {
        guard !store.state.finished, let adapter = TennisRoomProject(store.gameType.rawValue) else { return nil }
        let project = adapter.boardSeed(state: store.state, completedSets: store.completedSetScores)
        guard let display = adapter.display(project) else { return nil }
        return .init(project: project, display: display, localRecordID: store.sessionId.uuidString)
    }

    static func milliseconds(_ date: Date) -> Int64 {
        Int64(date.timeIntervalSince1970 * 1_000)
    }

    private static func s1(_ checkpoint: CoScoreS1Checkpoint, recordID: String) -> Self {
        let time = milliseconds(Date())
        return .init(project: CoScoreS1WireCodec.encode(checkpoint),
                     display: CoScoreS1Display.displayState(checkpoint: checkpoint, updatedAt: time),
                     localRecordID: recordID)
    }
}
