import Foundation
import Observation
import SwiftUI
import ScoreCore

enum ScoreboardMatchTimePolicy {
    static func loadsSportsSetupPreference(for gameType: GameType) -> Bool {
        gameType == .pingpong || isVolleyball(gameType)
    }

    static func includesSportsSetupValue(for gameType: GameType, isSingles: Bool) -> Bool {
        (gameType == .pingpong && isSingles) || isVolleyball(gameType)
    }

    static func includesCasualSetupValue(for gameType: GameType) -> Bool {
        [.guandan, .shengji, .simpleScore].contains(gameType)
    }

    static func supportsGenericClock(
        for gameType: GameType,
        setup: SportsSetupResult?,
        exactScoreCoreGameType: ScoreCore.GameType? = nil
    ) -> Bool {
        if includesCasualSetupValue(for: gameType) || isVolleyball(gameType) {
            return true
        }
        guard gameType == .pingpong else { return false }
        if exactScoreCoreGameType == .pingpongDoubles { return false }
        return setup?.isSingles != false
    }

    static func initialVisibility(
        for gameType: GameType,
        setup: SportsSetupResult?,
        exactScoreCoreGameType: ScoreCore.GameType? = nil,
        preferences: PreferencesManager = .shared
    ) -> Bool {
        guard supportsGenericClock(
            for: gameType,
            setup: setup,
            exactScoreCoreGameType: exactScoreCoreGameType
        ) else {
            return false
        }
        return setup?.showMatchTime ?? preferences.scoreboardMatchTimeVisible(for: gameType)
    }

    static func isVolleyball(_ gameType: GameType) -> Bool {
        [.volleyball, .beachVolleyball, .airVolleyball].contains(gameType)
    }
}

@Observable
final class ScoreboardMatchClockSession {
    private(set) var startedAt: Date
    var isVisible: Bool {
        didSet {
            guard isVisible != oldValue else { return }
            visibilityDidChange?(isVisible)
        }
    }
    private var visibilityDidChange: ((Bool) -> Void)?

    init(isVisible: Bool, startedAt: Date = Date()) {
        self.isVisible = isVisible
        self.startedAt = startedAt
    }

    /// Rebinds the presentation clock to the durable match lifecycle. Resume
    /// paths pass the original start time; a new-match action supplies a fresh
    /// start time. Rebinding never fires the user-change callback.
    func bind(
        startedAt: Date,
        isVisible: Bool,
        visibilityDidChange: ((Bool) -> Void)? = nil
    ) {
        self.visibilityDidChange = nil
        self.startedAt = startedAt
        self.isVisible = isVisible
        self.visibilityDidChange = visibilityDidChange
    }

    func reset(startedAt: Date = Date()) {
        self.startedAt = startedAt
    }

    func elapsed(at now: Date = Date()) -> TimeInterval {
        max(0, now.timeIntervalSince(startedAt))
    }

    var externalDisplayClock: ScoreboardDisplayClock {
        ScoreboardDisplayClock(
            elapsedMilliseconds: 0,
            isRunning: true,
            countsDown: false,
            anchorWallClockMilliseconds: Int64(startedAt.timeIntervalSince1970 * 1_000),
            visible: isVisible
        )
    }

    static func formatElapsed(_ elapsed: TimeInterval) -> String {
        let totalSeconds = max(0, Int(elapsed))
        let seconds = totalSeconds % 60
        let totalMinutes = totalSeconds / 60
        let minutes = totalMinutes % 60
        let hours = totalMinutes / 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

private struct ScoreboardMatchClockSessionEnvironmentKey: EnvironmentKey {
    static let defaultValue: ScoreboardMatchClockSession? = nil
}

extension EnvironmentValues {
    var scoreboardMatchClockSession: ScoreboardMatchClockSession? {
        get { self[ScoreboardMatchClockSessionEnvironmentKey.self] }
        set { self[ScoreboardMatchClockSessionEnvironmentKey.self] = newValue }
    }
}

private struct ScoreboardMatchTimeDisplay: View {
    let session: ScoreboardMatchClockSession

    var body: some View {
        TimelineView(.periodic(from: session.startedAt, by: 1)) { context in
            Text(ScoreboardMatchClockSession.formatElapsed(session.elapsed(at: context.date)))
                .font(.system(size: 18, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                // 胶囊悬浮在任意主题面板上；black 0.32 压 wrb 白面板只剩 ≈2.2:1，
                // 加深到 0.55 后白字在各主题下都 ≥4.5:1。
                .background(Color.black.opacity(0.55), in: Capsule())
        }
        .accessibilityIdentifier("scoreboard_match_time")
        .allowsHitTesting(false)
    }
}

/// Single scoreboard launch route shared by Home, Scoreboard and record replay.
private struct IPadForcedLandscapeSurface: ViewModifier {
    let isEnabled: Bool
    let forcePortrait: Bool

    func body(content: Content) -> some View {
        GeometryReader { proxy in
            let rotatesContent = (isEnabled && proxy.size.height > proxy.size.width)
                || (forcePortrait && proxy.size.width > proxy.size.height)
            let contentSize = rotatesContent
                ? CGSize(width: proxy.size.height, height: proxy.size.width)
                : proxy.size

            content
                .frame(width: contentSize.width, height: contentSize.height)
                .rotationEffect(.degrees(rotatesContent ? (forcePortrait ? -90 : 90) : 0))
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("scoreboard_orientation_surface")
                .accessibilityValue(rotatesContent ? (forcePortrait ? "content_rotated_portrait" : "content_rotated_landscape") : "window_orientation")
        }
    }
}

/// Validate the complete draft before mounting a writable board. A failed
/// load must never create an empty board that can overwrite the same ID.
enum ManualGameRestore {
    case fresh, failed, singles
    case douniu(ManualScoreboardResumeState, DouniuState)
    case doubles(ManualScoreboardResumeState, PairMatch, Bool)
    case trio(ManualScoreboardResumeState, ThreePoolResumeState)
    case rabbit(ManualScoreboardResumeState, RabbitState)
    case mahjong(ManualScoreboardResumeState, MahjongSessionState)

    static func load(_ game: GameType, id: String?) -> Self {
        guard let id, game == .eightBall || game == .douniu || game == .mahjong else { return .fresh }
        guard let key = ManualResumeSessionStore.sessionID(for: id) else { return .failed }
        if let saved = ManualResumeSessionStore.load(recordID: id) {
            guard saved.gameType == game, ManualResumeSessionStore.sessionID(for: saved.recordId) == key else { return .failed }
            return resolve(saved)
        }
        if game == .eightBall, BilliardsSessionStore<EightBallReducer>.decodeResumeBundle(sessionId: key) != nil {
            return .singles
        }
        return .failed
    }

    static func resolve(_ saved: ManualScoreboardResumeState) -> Self {
        if saved.gameType == .mahjong {
            if let restored = MahjongArchive.restoreDraft(from: saved) {
                return .mahjong(saved, restored)
            }
            return .failed
        }
        let scores = [saved.team1FinalScore, saved.team2FinalScore]
        if saved.gameType == .douniu {
            let nested = saved.extraData?["douniu"]?.value as? [String: Any]
            let candidates = [DouniuRules.parseState(data: saved.stateSnapshot),
                              DouniuRules.parseState(nested?["snapshot"] as? String)]
            for var state in candidates.compactMap({ $0 }) {
                guard !state.finished, state.id.isEmpty || state.id == saved.recordId,
                      state.players.prefix(2).map(\.score) == scores,
                      state.players.reduce(0, { $0 + $1.makes }) == saved.totalScoreChanges,
                      (nested?["totalBalls"] as? Int ?? state.events.count) == state.events.count else { continue }
                state.id = saved.recordId
                return .douniu(saved, state)
            }
            return .failed
        }
        guard saved.gameType == .eightBall else { return .failed }
        if saved.extraData?["rabbit"] != nil,
           let rabbit = PoolRabbitRecordSupport.restoreFromResume(
               recordID: saved.recordId,
               extraData: saved.extraData,
               stateSnapshot: saved.stateSnapshot
           ),
           !PoolRabbit.matchFinished(rabbit) {
            return .rabbit(saved, rabbit)
        }
        if let trio = ThreePoolResumeState.validated(saved) {
            return .trio(saved, trio)
        }
        // The independent shot log can recover a stale serialized match.
        for snapshot in [saved.stateSnapshot, nil] {
            if let pair = PairDoublesRecordSupport.restoreFromResume(extraData: saved.extraData, stateSnapshot: snapshot),
               !pair.match.done, PairDoublesRecordSupport.matchesSavedScore(scores, match: pair.match),
               pair.match.shots.count == saved.totalScoreChanges {
                return .doubles(saved, pair.match, pair.flipped)
            }
        }
        return .failed
    }
}

struct ScoreboardLaunchView: View {
    @Environment(PhoneWatchLinkService.self) private var watchLinkService: PhoneWatchLinkService?
    @Environment(\.scenePhase) private var scenePhase
    let gameType: GameType
    var setupResult: SportsSetupResult?
    var initialResumeSessionId: String? = nil
    var exactScoreCoreGameType: ScoreCore.GameType? = nil
    var automaticallyShowsUsageHint = true
    var analyticsEntryPoint: AnalyticsEntryPoint = .scoreTab
    var onSetupConsumed: () -> Void = {}
    var onBack: () -> Void = {}

    @State private var analyticsContext: MatchAnalyticsContext
    @State private var linkedWatchSessionId: UUID?
    @State private var usageHintCoordinator: ScoreboardUsageHintCoordinator?
    @State private var manuallyPresentedUsageHint = false
    @State private var iPadLandscapeHintIsPresented = false
    @AppStorage("douniu.preferLandscape") private var douniuLandscape = false
    @State private var forceIPadLandscape: Bool
    @State private var iPadOrientationOwnerID = UUID()
    @State private var matchClockSession: ScoreboardMatchClockSession?
    @State private var matchClockOutputOwnerID = "scoreboard-match-clock-\(UUID().uuidString)"
    /// 入口展示协调：转场遮罩 → 首次使用说明（若需）→ 计分板开局弹窗，串行展示。
    @State private var entryPresentation = ScoreboardEntryPresentation(openingPopupsAllowed: false)
    @State private var entryPresentationSettled = false
    @State private var checkingEntryHints = true
    /// 入口会在 onSetupConsumed 后清空表单。保留这局的单双打选项，避免重绘时退回单打。
    @State private var rallySetup: SportsSetupResult?
    /// 三人台球路由在首次进入时锁定：Setup 确认后 onSetupConsumed 会清空父级 setupResult，
    /// 若每次重绘都重新判定，会退回到双人抢局计分板。
    @State private var restore: ManualGameRestore
    @State private var threePoolRouteEnabled: Bool
    /// 黑八 2V2 路由同样在首次进入时锁定，避免 onSetupConsumed 后回落到普通黑八。
    @State private var pairDoublesRouteEnabled: Bool
    /// 黑八抓兔子路由在首次进入时锁定。
    @State private var rabbitRouteEnabled: Bool
    @State private var scoreboardSurfaceGeneration = 0

    init(
        gameType: GameType,
        setupResult: SportsSetupResult? = nil,
        initialResumeSessionId: String? = nil,
        exactScoreCoreGameType: ScoreCore.GameType? = nil,
        automaticallyShowsUsageHint: Bool = true,
        analyticsEntryPoint: AnalyticsEntryPoint = .scoreTab,
        onSetupConsumed: @escaping () -> Void = {},
        onBack: @escaping () -> Void = {}
    ) {
        self.gameType = gameType
        self.setupResult = setupResult
        _rallySetup = State(initialValue: [.pingpong, .pickleball, .badminton].contains(gameType) ? setupResult : nil)
        _restore = State(initialValue: ManualGameRestore.load(gameType, id: initialResumeSessionId))
        _threePoolRouteEnabled = State(initialValue: gameType == .eightBall && ThreePoolRouting.isThreePool(setupResult: setupResult, resumeSessionId: nil))
        _pairDoublesRouteEnabled = State(initialValue: gameType == .eightBall && PairDoublesRouting.isPair(setupResult: setupResult, resumeSessionId: nil))
        _rabbitRouteEnabled = State(initialValue: gameType == .eightBall && PoolRabbitRouting.isRabbit(setupResult: setupResult, resumeSessionId: nil))
        self.initialResumeSessionId = initialResumeSessionId
        self.exactScoreCoreGameType = exactScoreCoreGameType
        self.automaticallyShowsUsageHint = automaticallyShowsUsageHint
        self.analyticsEntryPoint = analyticsEntryPoint
        self.onSetupConsumed = onSetupConsumed
        self.onBack = onBack
        _linkedWatchSessionId = State(initialValue: setupResult?.linkedWatchSessionId)
        _analyticsContext = State(initialValue: MatchAnalyticsContext(
            gameType: gameType,
            setup: setupResult,
            entryPoint: analyticsEntryPoint
        ))
        let usageDescriptor = ScoreboardUsageHintDescriptor.resolve(
            gameType: gameType,
            setup: setupResult,
            exactGameType: exactScoreCoreGameType
        )
        _usageHintCoordinator = State(initialValue: usageDescriptor.map {
            ScoreboardUsageHintCoordinator(descriptor: $0)
        })
        _forceIPadLandscape = State(initialValue: PreferencesManager.shared.forceIPadLandscape)
        if ScoreboardMatchTimePolicy.supportsGenericClock(
            for: gameType,
            setup: setupResult,
            exactScoreCoreGameType: exactScoreCoreGameType
        ) {
            _matchClockSession = State(initialValue: ScoreboardMatchClockSession(
                isVisible: ScoreboardMatchTimePolicy.initialVisibility(
                    for: gameType,
                    setup: setupResult,
                    exactScoreCoreGameType: exactScoreCoreGameType
                )
            ))
        } else {
            _matchClockSession = State(initialValue: nil)
        }
    }

    @ViewBuilder
    var body: some View {
        Group {
            switch gameType {
            case .badminton, .pingpong, .pickleball:
                RallyScoreboardLaunch(
                    sport: gameType == .pingpong ? .pingPong : gameType == .pickleball ? .pickleball : .badminton,
                    onNavigationBack: onBack,
                    initialSetup: rallySetup ?? setupResult,
                    initialResumeSessionId: initialResumeSessionId,
                    onSetupConsumed: onSetupConsumed,
                    usageHintCoordinatorOverride: usageHintCoordinator,
                    onSetupReplaced: replaceScoreboardSetup
                )
                .environment(\.scoreboardEntryTransitionSuppressed, scoreboardSurfaceGeneration > 0)
                .id(scoreboardSurfaceGeneration)
            case .shuttlecock:
                RallyScoreboardView(
                    leftName: setupResult?.team1Name ?? DefaultParticipantNames.resolve(for: .shuttlecock).left,
                    rightName: setupResult?.team2Name ?? DefaultParticipantNames.resolve(for: .shuttlecock).right,
                    gameType: .shuttlecock,
                    rules: setupResult?.shuttlecockRules ?? .shuttlecock(),
                    participants: rallyParticipants(
                        from: setupResult,
                        includeDoubles: setupResult?.competitionFormat.map {
                            [CompetitionFormat.doubles, .mixedDoubles].contains($0)
                        } ?? false
                    ),
                    competitionFormat: setupResult?.competitionFormat,
                    competitionPlayerNames: shuttlecockCompetitionPlayerNames(from: setupResult),
                    participantSelections: setupResult?.participantSelections ?? [:],
                    openingServer: setupResult?.servingSide == MatchSide.right.rawValue ? .right : .left,
                    voiceAnnouncementEnabled: setupResult?.voiceAnnouncement == true,
                    initialWatchSessionId: setupResult?.linkedWatchSessionId,
                    initialResumeSessionId: initialResumeSessionId,
                    onNavigationBack: onBack,
                    onPresented: { onSetupConsumed() },
                    usageHintCoordinatorOverride: usageHintCoordinator
                )
            case .squash:
                RallyScoreboardView(
                    leftName: setupResult?.team1Name ?? DefaultParticipantNames.resolve(for: .squash).left,
                    rightName: setupResult?.team2Name ?? DefaultParticipantNames.resolve(for: .squash).right,
                    gameType: .squash,
                    rules: setupResult?.squashRules ?? .squash(),
                    participants: nil,
                    participantSelections: setupResult?.participantSelections ?? [:],
                    openingServer: setupResult?.servingSide == MatchSide.right.rawValue ? .right : .left,
                    voiceAnnouncementEnabled: setupResult?.voiceAnnouncement == true,
                    initialWatchSessionId: setupResult?.linkedWatchSessionId,
                    initialResumeSessionId: initialResumeSessionId,
                    onNavigationBack: onBack,
                    onPresented: { onSetupConsumed() },
                    usageHintCoordinatorOverride: usageHintCoordinator
                )
            case .tennis:
                TennisScoreboardView(onNavigationBack: onBack, initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed, usageHintCoordinatorOverride: usageHintCoordinator)
            case .softTennis:
                TennisScoreboardView(
                    onNavigationBack: onBack,
                    initialSetup: setupResult,
                    initialResumeSessionId: initialResumeSessionId,
                    onSetupConsumed: onSetupConsumed,
                    forcedGameType: .softTennis,
                    usageHintCoordinatorOverride: usageHintCoordinator
                )
            case .padel:
                TennisScoreboardView(
                    onNavigationBack: onBack,
                    initialSetup: setupResult,
                    initialResumeSessionId: initialResumeSessionId,
                    onSetupConsumed: onSetupConsumed,
                    forcedGameType: .padel,
                    usageHintCoordinatorOverride: usageHintCoordinator
                )
            case .basketball:
                BasketballScoreboardView(onNavigationBack: onBack, initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed)
            case .basketballTraining:
                ShotTrainingScoreboardView(initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed, onNavigationBack: onBack)
            case .threeBasketball:
                BasketballScoreboardView(onNavigationBack: onBack, initialSetup: threeBasketballSetup, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed)
            case .douniu, .eightBall:
                manualGameBoard
            case .football:
                FootballScoreboardView(onNavigationBack: onBack, initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed)
            case .football5v5:
                FootballScoreboardView(onNavigationBack: onBack, initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed, isFiveAside: true)
            case .footballShootingTraining:
                FootballShootingTrainingScoreboardView(
                    initialSetup: setupResult,
                    initialResumeSessionId: initialResumeSessionId,
                    onSetupConsumed: onSetupConsumed,
                    onNavigationBack: onBack
                )
            case .volleyball:
                RallyScoreboardLaunch(sport: .volleyball, onNavigationBack: onBack, initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed)
            case .beachVolleyball:
                RallyScoreboardLaunch(sport: .beachVolleyball, onNavigationBack: onBack, initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed)
            case .airVolleyball:
                RallyScoreboardLaunch(sport: .airVolleyball, onNavigationBack: onBack, initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed)
            case .archery:
                ArcheryScoreboardView(initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed, onNavigationBack: onBack)
            case .boxing:
                BoxingScoreboardView(initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed, onNavigationBack: onBack)
            case .billiards:
                BilliardsScoreboardView(initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed, onNavigationBack: onBack)
            case .nineBall:
                NineBallChaseScoreboardView(
                    initialSetup: setupResult,
                    initialResumeSessionId: initialResumeSessionId,
                    onSetupConsumed: onSetupConsumed,
                    onNavigationBack: onBack
                )
            case .snooker:
                SnookerScoreboardView(initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed, onNavigationBack: onBack)
            case .guandan:
                GuandanScoreboardView(initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed, onNavigationBack: onBack)
            case .doudizhu:
                DoudizhuScoreboardView(initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed, onNavigationBack: onBack)
            case .shengji:
                ShengjiScoreboardView(initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed, onNavigationBack: onBack)
            case .mahjong:
                switch restore {
                case let .mahjong(saved, restoredSession):
                    MahjongScoreboardView(
                        restoredRecordID: saved.recordId,
                        restoredStartTime: saved.startTime,
                        restoredSession: restoredSession,
                        onClose: onBack
                    )
                case .failed:
                    VStack(spacing: 18) {
                        Text(String(format: NSLocalizedString("resume_load_failed_format", comment: ""), gameType.displayName))
                            .multilineTextAlignment(.center)
                        Button(NSLocalizedString("retry", comment: "")) {
                            restore = ManualGameRestore.load(gameType, id: initialResumeSessionId)
                        }.accessibilityIdentifier("manual_resume_retry")
                        Button(NSLocalizedString("back", comment: ""), action: onBack)
                    }.padding()
                default:
                    MahjongBoard(entry: .normal, close: onBack)
                }
            case .uno:
                MultiScoreboardView(gameType: .uno, defaultPlayerCount: setupResult?.playerCount ?? PreferencesManager.shared.unoPlayerCount, targetScore: setupResult?.targetScore ?? PreferencesManager.shared.unoTargetScore, initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed, onNavigationBack: onBack)
            case .foosball:
                RallyScoreboardLaunch(sport: .foosball, onNavigationBack: onBack, initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed)
            case .simpleScore, .counter:
                SimpleScoreboardView(initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed, onNavigationBack: onBack)
            case .multiScoreboard:
                MultiScoreboardView(gameType: .multiScoreboard, defaultPlayerCount: setupResult?.playerCount ?? PreferencesManager.shared.multiScoreboardPlayerCount, initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed, onNavigationBack: onBack)
            default:
                Text(NSLocalizedString("not_implemented", comment: ""))
                    .foregroundStyle(Theme.textPrimary)
            }
        }
        .scoreSizeGroup()
        .environment(\.scoreboardEntryGameType, gameType)
        .environment(\.scoreboardEntryPresentation, entryPresentation)
        .environment(\.scoreboardEntryHintPending, checkingEntryHints || blockingHintIsPresented)
        .environment(\.scoreboardUsageHintCoordinator, usageHintCoordinator)
        .environment(\.scoreboardUsageHintPresenter, {
            manuallyPresentedUsageHint = true
        })
        .environment(\.scoreboardMatchClockSession, matchClockSession)
        .overlay(alignment: .top) {
            if let matchClockSession, matchClockSession.isVisible {
                ScoreboardMatchTimeDisplay(session: matchClockSession)
                    .padding(.top, 12)
                    .zIndex(5_000)
            }
        }
        .allowsHitTesting(!blockingHintIsPresented)
        .accessibilityHidden(blockingHintIsPresented)
        .overlay {
            if iPadLandscapeHintIsPresented {
                CustomConfirmDialog(
                    title: NSLocalizedString(
                        "scoreboard_landscape_hint_title",
                        value: "横屏体验更佳",
                        comment: ""
                    ),
                    message: NSLocalizedString(
                        "scoreboard_landscape_hint_message",
                        value: "横屏可让比分显示得更大、更清晰。你可以开启计分板自动横屏，之后也可以在计分设置中关闭。",
                        comment: ""
                    ),
                    confirmText: NSLocalizedString(
                        "scoreboard_landscape_hint_confirm",
                        value: "始终横屏",
                        comment: ""
                    ),
                    cancelText: NSLocalizedString("scoreboard_landscape_hint_cancel", value: "保持当前方向", comment: ""),
                    confirmColor: Theme.accentColor,
                    confirmForeground: Theme.textOnPrimary,
                    onConfirm: enableForcedIPadLandscape,
                    onCancel: dismissIPadLandscapeHint,
                    onDismiss: dismissIPadLandscapeHint
                )
                .accessibilityIdentifier("scoreboard_ipad_landscape_hint")
                .zIndex(20_000)
            } else if let usageHintCoordinator, usageHintIsPresented {
                ScoreboardUsageHintDialog(
                    descriptor: usageHintCoordinator.descriptor,
                    alreadyShown: usageHintCoordinator.alreadyShown,
                    onDismiss: dismissUsageHint
                )
                .zIndex(10_000)
            }
        }
        .task {
            await Task.yield()
            // 先等入口转场遮罩退场，再展示首次使用说明；
            // 使用说明关闭后才放行计分板内部的开局弹窗（随机分组等）。
            await waitForEntryTransitionToFinish()
            guard !Task.isCancelled else { return }
            presentIPadLandscapeHintIfNeeded()
            guard !iPadLandscapeHintIsPresented else { return }
            settleEntryPresentation()
        }
        .onAppear {
            if Theme.usesPadLayout && gameType != .douniu {
                OrientationLock.shared.beginScoreboardOrientation(
                    ownerID: iPadOrientationOwnerID,
                    orientation: forceIPadLandscape ? .landscape : nil
                )
            }
            analyticsContext.trackLaunch(isResume: initialResumeSessionId != nil)
            PlaySessionTracker.shared.beginBoardSession(
                resumedRecordID: initialResumeSessionId,
                at: Date()
            )
            registerMatchClockOutput()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background, .inactive:
                PlaySessionTracker.shared.pauseBoardClock()
            case .active:
                PlaySessionTracker.shared.resumeBoardClock()
            @unknown default:
                break
            }
        }
        .onDisappear {
            PlaySessionTracker.shared.endBoardSession()
            // Central fallback for scoreboards with custom chrome or game-over exits.
            if Theme.usesPadLayout && gameType != .douniu {
                OrientationLock.shared.endScoreboardOrientation(ownerID: iPadOrientationOwnerID)
            }
            LocalScoreboardSyncCoordinator.shared.unregisterGenericMatchClock(
                ownerID: matchClockOutputOwnerID
            )
        }
        // iPadOS 26 resizable windows can reject interface-orientation geometry
        // requests. Rotate and swap the scoreboard surface in a portrait window
        // so the user's explicit landscape preference remains effective there.
        .modifier(IPadForcedLandscapeSurface(
            isEnabled: Theme.usesPadLayout && (gameType == .douniu ? douniuLandscape : forceIPadLandscape),
            forcePortrait: Theme.usesPadLayout && gameType == .douniu && !douniuLandscape
        ))
        .keepsScreenAwake(PreferencesManager.shared.keepScoreboardScreenOn)
        .appAnalyticsScreen(analyticsContext.screen)
    }

    private var usageHintIsPresented: Bool {
        manuallyPresentedUsageHint || usageHintCoordinator?.isPresented == true
    }

    private var blockingHintIsPresented: Bool {
        iPadLandscapeHintIsPresented || usageHintIsPresented
    }

    @ViewBuilder private var manualGameBoard: some View {
        switch restore {
        case .failed:
            VStack(spacing: 18) {
                Text(String(format: NSLocalizedString("resume_load_failed_format", comment: ""), gameType.displayName))
                    .multilineTextAlignment(.center)
                Button(NSLocalizedString("retry", comment: "")) {
                    restore = ManualGameRestore.load(gameType, id: initialResumeSessionId)
                }.accessibilityIdentifier("manual_resume_retry")
                Button(NSLocalizedString("back", comment: ""), action: onBack)
            }.padding()
        case .douniu,
             .fresh where gameType == .douniu:
            DouniuScoreboardView(initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, restore: restore, onSetupConsumed: onSetupConsumed, onNavigationBack: onBack)
        case .rabbit,
             .fresh where rabbitRouteEnabled:
            PoolRabbitScoreboardView(initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, restore: restore, onSetupConsumed: onSetupConsumed, onNavigationBack: onBack)
        case .doubles,
             .fresh where pairDoublesRouteEnabled:
            PoolDoublesScoreboardView(initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, restore: restore, onSetupConsumed: onSetupConsumed, onNavigationBack: onBack)
        case .trio,
             .fresh where threePoolRouteEnabled:
            ThreePoolScoreboardView(initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, restore: restore, onSetupConsumed: onSetupConsumed, onNavigationBack: onBack)
        default:
            EightBallScoreboardView(initialSetup: setupResult, initialResumeSessionId: initialResumeSessionId, onSetupConsumed: onSetupConsumed, onNavigationBack: onBack)
        }
    }

    private func dismissUsageHint() {
        usageHintCoordinator?.dismissAndMarkShown()
        manuallyPresentedUsageHint = false
        // 首次使用说明关闭后才放行计分板内部的开局弹窗（随机分组、站位确认等）。
        if entryPresentationSettled, !entryPresentation.openingPopupsAllowed {
            entryPresentation.openingPopupsAllowed = true
            checkingEntryHints = false
        }
    }

    private func presentIPadLandscapeHintIfNeeded() {
        guard gameType != .douniu else { return }
        let preferences = PreferencesManager.shared
        iPadLandscapeHintIsPresented = ScoreboardOrientationPolicy.shouldShowIPadLandscapeHint(
            usesPadLayout: Theme.usesPadLayout,
            forceIPadLandscape: preferences.forceIPadLandscape,
            hasShownHint: preferences.hasShownIPadLandscapeHint,
            interfaceOrientation: OrientationLock.shared.currentInterfaceOrientation
        )
    }

    private func dismissIPadLandscapeHint() {
        PreferencesManager.shared.hasShownIPadLandscapeHint = true
        iPadLandscapeHintIsPresented = false
        settleEntryPresentation()
    }

    private func enableForcedIPadLandscape() {
        let preferences = PreferencesManager.shared
        preferences.hasShownIPadLandscapeHint = true
        preferences.forceIPadLandscape = true
        forceIPadLandscape = true
        // Keep controls hidden across the rotation and the next guide decision.
        checkingEntryHints = true
        iPadLandscapeHintIsPresented = false
        OrientationLock.shared.updateScoreboardOrientation(
            ownerID: iPadOrientationOwnerID,
            orientation: .landscape
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            settleEntryPresentation()
            checkingEntryHints = false
        }
    }

    /// 等待入口转场遮罩退场后再展示首次使用说明。没有入口表面的页面
    /// （例如无方向锁的棋盘）最多短暂等待后直接继续。
    private func waitForEntryTransitionToFinish() async {
        var waited = 0
        while !entryPresentation.transitionResolved, waited < 200 {
            try? await Task.sleep(for: .milliseconds(16))
            waited += 16
        }
        guard entryPresentation.transitionResolved else { return }
        let deadline = Date().addingTimeInterval(2.0)
        while entryPresentation.transitionActive, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(24))
        }
    }

    /// 入口串行门：首次使用说明优先展示，用户关闭后再放行计分板开局弹窗。
    private func settleEntryPresentation() {
        guard !entryPresentationSettled else { return }
        entryPresentationSettled = true
        if !presentAutomaticUsageHintIfNeeded() {
            entryPresentation.openingPopupsAllowed = true
            checkingEntryHints = false
        }
    }

    @discardableResult
    private func presentAutomaticUsageHintIfNeeded() -> Bool {
        guard ScoreboardUsageHintAutomaticPresentationPolicy.allows(
            requested: automaticallyShowsUsageHint,
            setup: rallySetup ?? setupResult
        ) else { return false }
        let presented = usageHintCoordinator?.presentAutomaticallyIfNeeded() ?? false
        if presented {
            entryPresentation.openingPopupsAllowed = false
        }
        return presented
    }

    /// 站位确认前把双打改成单打：用同一启动入口重开一局，保留刚确认的设置。
    /// 旧的一局尚未落盘，因此直接换掉页面即可，不产生草稿。
    private func replaceScoreboardSetup(_ setup: SportsSetupResult) {
        rallySetup = setup
        scoreboardSurfaceGeneration += 1
        settleEntryPresentation()
    }

    private func registerMatchClockOutput() {
        guard let matchClockSession else { return }
        LocalScoreboardSyncCoordinator.shared.registerGenericMatchClock(
            ownerID: matchClockOutputOwnerID
        ) { [weak matchClockSession] in
            matchClockSession?.externalDisplayClock
        }
    }

    private var threeBasketballSetup: SportsSetupResult {
        var result = setupResult ?? SportsSetupResult(team1Name: "", team2Name: "")
        result.basketballMode = "three_x_three"
        return result
    }

    private func rallyParticipants(from setup: SportsSetupResult?, includeDoubles: Bool) -> [SessionParticipant]? {
        guard includeDoubles, let setup else { return nil }
        return [
            .init(id: "left-top", name: setup.team1Player1Name ?? setup.team1Name, role: "player"),
            .init(id: "right-top", name: setup.team2Player1Name ?? setup.team2Name, role: "player"),
            .init(id: "left-bottom", name: setup.team1Player2Name ?? setup.team1Name, role: "player"),
            .init(id: "right-bottom", name: setup.team2Player2Name ?? setup.team2Name, role: "player")
        ]
    }

    private func shuttlecockCompetitionPlayerNames(from setup: SportsSetupResult?) -> [String]? {
        guard let setup, setup.competitionFormat == .team else { return nil }
        return [
            setup.team1Player1Name,
            setup.team1Player2Name,
            setup.team1Player3Name,
            setup.team2Player1Name,
            setup.team2Player2Name,
            setup.team2Player3Name
        ].map { $0?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
    }
}
