import LinkCore
import LinkSync
import RecordCore
import ScoreCore
import SwiftUI
import UIKit

/// Persisted iPhone draft. Keep the released keys and full shot UUIDs and dates.
nonisolated struct ShotTrainingResumeState: Codable, Equatable {
    var schemaVersion = 1
    var mode: ShotTrainingMode
    var shots: [ShotTrainingShot]
    var finished: Bool
    var earlierCounts: ShotTrainingCounts? = nil
}

/// 投篮训练配色唯一口径（对齐鸿蒙端 ShotTrainingScoreboard 常量）：页面底色 + 未中红、命中绿。
/// 手机端与投屏/跨设备显示端共用，只暴露十六进制，避免调用方受主线程隔离的 Color 初始化影响。
nonisolated enum ShotTrainingZonePalette {
    static let pageHex = "#0B0B0D"
    static let missHex = "#B93B3B"
    static let madeHex = "#2F9E4F"
    /// 自由模式入场提示层用半透明叠在分区上，色值与分区实色区分开。
    static let entryPromptMissHex = "#7E1818"
    static let entryPromptMadeHex = "#18712B"

    static func hex(made: Bool) -> String {
        made ? madeHex : missHex
    }

    static func entryPromptHex(made: Bool) -> String {
        made ? entryPromptMadeHex : entryPromptMissHex
    }
}

/// 手机端投篮训练记分页，1:1 对齐鸿蒙端 `ShotTrainingScoreboard.ets`。
/// 分区满屏铺满，没有标题栏和统计条：固定分值横屏「未中在左 / 命中在右」、竖屏上下；
/// 自由模式正好镜像（横屏上下、竖屏左右），每侧再切成 1/2/3 三格，
/// 每格数字下方带「N 分命中 / N 分未中」小标签，整格铺满、任意位置可点。
/// 页面操作集中在底部两颗浮动圆钮（左返回 / 右菜单）与左滑撤销手势；重置、结束训练在菜单里二次确认。
/// iOS 无法像鸿蒙那样直接转动窗口，「旋转方向」切换的是方向锁偏好，布局仍跟随实际窗口尺寸。
struct ShotTrainingScoreboardView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(PhoneWatchLinkService.self) private var watchLinkService

    var initialSetup: SportsSetupResult? = nil
    var initialResumeSessionId: String? = nil
    var onSetupConsumed: (() -> Void)? = nil
    var onNavigationBack: (() -> Void)? = nil

    /// 鸿蒙端 FREE_ENTRY_SIDE_PROMPT_DURATION_MS
    private static let entrySidePromptDuration: TimeInterval = 2

    private let room: NativeRoomProjectBridge?
    @State private var training: ShotTrainingSession
    @State private var watchSessionId: UUID?
    @State private var appliedWatchMatchGeneration: UInt64?
    @State private var recordID: String
    @State private var registersParticipantOwner: Bool
    @State private var showGameOver: Bool
    @State private var showMatchEndDialog = false
    @State private var suppressExitSnapshot = false
    @State private var finalizedRecordID: String?
    @State private var preferLandscape = false
    @State private var showMenu: Bool
    @State private var showEntrySidePrompt = false
    @State private var showToast: Bool
    @State private var toastMessage: String
    @State private var exitConfirmDeadline: Date?
    @State private var showFinishedRecordDetail = false
    @State private var menuConfirm = ScoreboardMenuConfirmState()
    @State private var entrySidePromptWork: DispatchWorkItem?

    init(
        initialSetup: SportsSetupResult? = nil,
        initialResumeSessionId: String? = nil,
        onSetupConsumed: (() -> Void)? = nil,
        onNavigationBack: (() -> Void)? = nil,
        initialShowMenu: Bool = false,
        initialToastMessage: String? = nil,
        room: NativeRoomProjectBridge? = nil
    ) {
        self.initialSetup = initialSetup
        self.initialResumeSessionId = initialResumeSessionId
        self.onSetupConsumed = onSetupConsumed
        self.onNavigationBack = onNavigationBack
        self.room = room
        _showMenu = State(initialValue: initialShowMenu)
        _showToast = State(initialValue: initialToastMessage != nil)
        _toastMessage = State(initialValue: initialToastMessage ?? "")

        var restoredMode = ShotTrainingMode(rawValue: initialSetup?.basketballTrainingScoringMode ?? "") ?? .fixed1
        var restoredShots: [ShotTrainingShot] = []
        var restoredStart = Date()
        var restoredID = ScoreboardRecordIdentity.next(prefix: GameType.basketballTraining.canonicalScoreboardIdentifier)
        var restoredFinished = false
        var restoredEarlierCounts = ShotTrainingCounts()

        if let initialResumeSessionId,
           let record = ManualResumeSessionStore.load(recordID: initialResumeSessionId) {
            restoredStart = record.startTime
            restoredID = record.id
            if let data = record.stateSnapshot,
               let state = try? JSONDecoder().decode(ShotTrainingResumeState.self, from: data) {
                restoredMode = state.mode
                restoredShots = state.shots
                restoredFinished = state.finished
                restoredEarlierCounts = state.earlierCounts ?? .init()
            } else if let rawMode = record.extraData?["basketballTrainingScoringMode"]?.value as? String {
                restoredMode = ShotTrainingMode(rawValue: rawMode) ?? .fixed1
            }
        }

        _training = State(initialValue: ShotTrainingSession(
            mode: restoredMode, startTime: restoredStart, shots: restoredShots,
            earlierCounts: restoredEarlierCounts, finished: restoredFinished
        ))
        _watchSessionId = State(initialValue: initialSetup?.linkedWatchSessionId)
        _recordID = State(initialValue: restoredID)
        _showGameOver = State(initialValue: restoredFinished)
        _finalizedRecordID = State(initialValue: restoredFinished ? restoredID : nil)
        _registersParticipantOwner = State(initialValue: initialResumeSessionId == nil)
    }

    private var mode: ShotTrainingMode { training.mode }
    private var shots: [ShotTrainingShot] { training.shots }
    private var gameStartTime: Date { training.startTime }
    private var earlierCounts: ShotTrainingCounts { training.earlierCounts }
    private var gameFinished: Bool { training.finished }
    private var counts: ShotTrainingCounts { training.counts }

    private func reduceLocalTraining(
        _ intent: ShotTrainingIntent,
        shotID: UUID? = nil,
        undoMade: Bool? = nil,
        undoPoints: Int? = nil
    ) -> ShotTrainingSession? {
        let result = ShotTrainingReducer().reduce(
            state: training, intent: intent,
            at: Int64((Date().timeIntervalSince1970 * 1_000).rounded()),
            shotID: shotID, undoMade: undoMade, undoPoints: undoPoints
        )
        return result.accepted ? result.state : nil
    }

    private var scoringLocked: Bool {
        room?.readOnly == true || (watchSessionId != nil && !watchLinkService.canEditLinkedMatch)
    }

    private var currentFinishedRecordID: String? {
        if let finalizedRecordID { return finalizedRecordID }
        guard let watchSessionId, watchSessionId == watchLinkService.activeSessionId else { return nil }
        return watchLinkService.finishedRecordId
    }

    var body: some View {
        board
            .observeSpecialtyRoom(room) { state in
                if let session = TrainingRoomRules().trainingSession(state) { training = session }
            }
            .onChange(of: watchLinkService.incomingSnapshot) { _, update in
                guard let watchSessionId, let update, update.sessionId == watchSessionId,
                      let state = update.snapshot.basketballTrainingState else { return }
                applyLinkedState(state, matchGeneration: update.matchGeneration)
            }
            .onChange(of: watchLinkService.finishedRecordId) { _, id in
                guard let watchSessionId, watchLinkService.activeSessionId == watchSessionId,
                      let id else { return }
                finalizedRecordID = id
            }
            .onChange(of: watchLinkService.activeSessionId, initial: true) { _, sessionId in
                guard let watchSessionId, sessionId != watchSessionId else { return }
                if sessionId == nil, gameFinished, let linkedId = watchLinkService.finishedRecordId {
                    finalizedRecordID = finalizedRecordID ?? linkedId
                }
                self.watchSessionId = nil
            }
        .scoreboardRoomInvitation(
            enabled: room == nil && watchSessionId == nil && !gameFinished,
            capture: {
                let rules = TrainingRoomRules()
                return .specialty(rules, root: rules.boardSeed(training), recordID: recordID)
            },
            onLeaveBoard: onNavigationBack
        )
    }

    private var board: some View {
        GeometryReader { proxy in
            let isLandscape = proxy.size.width > proxy.size.height
            ZStack {
                Color(hex: ShotTrainingZonePalette.pageHex)

                scoringArea(isLandscape: isLandscape)

                if mode == .free {
                    freeCenterLabels(isLandscape: isLandscape)
                        .allowsHitTesting(false)
                }

                if mode == .free, showEntrySidePrompt, !gameFinished, !showMenu {
                    entrySidePromptOverlay(isLandscape: isLandscape)
                        .allowsHitTesting(false)
                }

                if !gameFinished {
                    floatingChrome
                }

                if showGameOver {
                    gameOverDialog
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .simultaneousGesture(undoSwipeGesture)
        }
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .lockOrientation(preferLandscape ? .landscape : .portrait)
        .overlay {
            MenuDialog(
                isVisible: showMenu,
                onClose: {
                    menuConfirm.clear()
                    showMenu = false
                },
                onMenuItemClick: handleMenuAction,
                showEndGame: false,
                items: menuItems,
                analyticsGameType: .basketballTraining
            )
        }
        .overlay {
            if showToast {
                ToastView(message: toastMessage)
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showGameOver)
        .matchEndDialog(
            isPresented: $showMatchEndDialog,
            kind: matchEndLinkedLocked ? .referee : MatchEndSession.kind(for: .basketballTraining),
            hasProgress: counts.attempts > 0,
            canPause: !matchEndLinkedLocked,
            canDiscard: !matchEndLinkedLocked,
            message: matchEndLinkedLocked ? NSLocalizedString("match_end_linked", comment: "") : nil,
            onChoice: handleMatchEndChoice
        )
        .registerParticipantSetupOnAppear(recordID: recordID, selections: registersParticipantOwner ? [:] : nil)
        .keepsScreenAwake(PreferencesManager.shared.keepScoreboardScreenOn)
        .onAppear {
            if let watchSessionId,
               let state = watchLinkService.attachPage(sessionId: watchSessionId)?.snapshot.basketballTrainingState {
                applyLinkedState(state)
            }
            onSetupConsumed?()
            if room == nil {
                registerScoreboardSync()
                openEntrySidePrompt()
            }
            saveRecord(finished: false)
        }
        .onChange(of: shots.count) { _, _ in
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onChange(of: gameFinished) { _, _ in
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active, !suppressExitSnapshot { saveRecord(finished: gameFinished) }
        }
        .onDisappear {
            clearEntrySidePromptTimer()
            if let watchSessionId { watchLinkService.detachPage(sessionId: watchSessionId) }
            if !suppressExitSnapshot {
                saveRecord(finished: gameFinished)
            }
            if room == nil { LocalScoreboardSyncCoordinator.shared.unregisterHost() }
        }
        .fullScreenCover(isPresented: $showFinishedRecordDetail) {
            NavigationStack {
                ScoreboardRecordDetailPage(recordId: currentFinishedRecordID ?? recordID)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            ModalCloseButton { showFinishedRecordDetail = false }
                        }
                    }
            }
        }
    }

    // MARK: - Scoring zones

    /// 鸿蒙端 build()：固定模式横屏左右、竖屏上下；自由模式镜像。未中永远在前（左 / 上）。
    @ViewBuilder
    private func scoringArea(isLandscape: Bool) -> some View {
        let madeOnRightHandSide = (mode == .free && !isLandscape) || (mode != .free && isLandscape)
        if madeOnRightHandSide {
            HStack(spacing: 0) {
                half(made: false, isLandscape: isLandscape)
                half(made: true, isLandscape: isLandscape)
            }
        } else {
            VStack(spacing: 0) {
                half(made: false, isLandscape: isLandscape)
                half(made: true, isLandscape: isLandscape)
            }
        }
    }

    @ViewBuilder
    private func half(made: Bool, isLandscape: Bool) -> some View {
        if mode == .free {
            freeZone(made: made, isLandscape: isLandscape)
        } else {
            fixedZone(made: made, isLandscape: isLandscape)
        }
    }

    /// 固定模式：数字与命中状态整体居中，不叠加分值徽标或说明。
    /// 大分数走普通记分板同一套 `ScoreboardTypographyResolver`（羽毛球等两端面板的 .twoSide 曲线），
    /// 随分区实测高度放大、按宽度收口；「未中/命中」小标签维持固定字号。
    private func fixedZone(made: Bool, isLandscape: Bool) -> some View {
        GeometryReader { proxy in
            let count = counts.count(points: mode.fixedPoints ?? 1, made: made)
            let labelHeight = (isLandscape ? 20 : 24) * 1.3 + 10
            let scoreSize = ScoreboardTypographyResolver.resolve(
                ScoreboardTypographyLayoutContext(
                    profile: .twoSide,
                    containerSize: proxy.size,
                    nameText: "",
                    scoreText: "\(count)",
                    preference: .default(font: .default),
                    horizontalPadding: 20,
                    reservedHeight: labelHeight,
                    isLargeScreen: Theme.usesPadLayout
                )
            ).scoreFontSize
            VStack(spacing: 10) {
                Text("\(count)")
                    .font(.system(size: scoreSize, weight: .heavy))
                    .monospacedDigit()
                    .accessibilityIdentifier(made ? "shot_training_made_count" : "shot_training_miss_count")
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(.white)
                Text(zoneLabel(made: made))
                    .font(.system(size: isLandscape ? 20 : 24, weight: .medium))
                    .foregroundStyle(.white.opacity(0.68))
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(Color(hex: ShotTrainingZonePalette.hex(made: made)))
        .contentShape(Rectangle())
        .onTapGesture {
            record(points: mode.fixedPoints ?? 1, made: made)
        }
        .simultaneousGesture(zoneSwipeGesture(points: mode.fixedPoints ?? 1, made: made))
    }

    /// 自由模式一侧：横屏 1/2/3 三列、竖屏 1/2/3 三行，整侧共用红/绿底色，格间 1vp 分隔线。
    private func freeZone(made: Bool, isLandscape: Bool) -> some View {
        Group {
            if isLandscape {
                HStack(spacing: 0) {
                    freeCell(points: 1, made: made, isLandscape: true)
                    freeDivider(vertical: true)
                    freeCell(points: 2, made: made, isLandscape: true)
                    freeDivider(vertical: true)
                    freeCell(points: 3, made: made, isLandscape: true)
                }
            } else {
                VStack(spacing: 0) {
                    freeCell(points: 1, made: made, isLandscape: false)
                    freeDivider(vertical: false)
                    freeCell(points: 2, made: made, isLandscape: false)
                    freeDivider(vertical: false)
                    freeCell(points: 3, made: made, isLandscape: false)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: ShotTrainingZonePalette.hex(made: made)))
    }

    private func freeDivider(vertical: Bool) -> some View {
        Rectangle()
            .fill(Color.white.opacity(0.18))
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }

    /// 自由模式单格：与斗地主格子同一条 `playerGrid` 曲线，随格子实测尺寸放大，
    /// 并对齐普通记分板的「大分数不超过半屏主分」收口。整格铺满（竖屏补宽、横屏补高），
    /// 数字在整格正中、整格任意位置可点；1/2/3 分徽标压在红绿分区中心线上。
    private func freeCell(points: Int, made: Bool, isLandscape: Bool) -> some View {
        GeometryReader { proxy in
            let count = counts.count(points: points, made: made)
            let scoreSize = ScoreboardTypographyResolver.resolve(
                ScoreboardTypographyLayoutContext(
                    profile: .doudizhu,
                    containerSize: proxy.size,
                    nameText: "",
                    scoreText: "\(count)",
                    preference: .default(font: .default),
                    horizontalPadding: 16,
                    reservedHeight: 0,
                    scoreBaseScale: 0.85,
                    isLargeScreen: Theme.usesPadLayout
                )
            ).scoreFontSize
            Text("\(count)")
                .font(.system(size: scoreSize, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(.white)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            record(points: points, made: made)
        }
        .simultaneousGesture(zoneSwipeGesture(points: points, made: made))
    }

    /// 自由模式 1/2/3 分徽标压在两块色区的中心线上；纯展示层不拦截整格点击。
    @ViewBuilder
    private func freeCenterLabels(isLandscape: Bool) -> some View {
        if isLandscape {
            HStack(spacing: 0) {
                ForEach(1...3, id: \.self) { points in
                    freePointBadge(points: points, isLandscape: true)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .frame(maxHeight: .infinity, alignment: .center)
        } else {
            VStack(spacing: 0) {
                ForEach(1...3, id: \.self) { points in
                    freePointBadge(points: points, isLandscape: false)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: 72)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    private func freePointBadge(points: Int, isLandscape: Bool) -> some View {
        Text(Self.freePointTitle(points: points))
            .font(.system(size: isLandscape ? 15 : 17, weight: .bold))
            .lineLimit(1)
            .foregroundStyle(Color(hex: "242428"))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 16))
    }

    /// 与鸿蒙/手表端一致：自由模式入场 2 秒内半透明覆盖两侧分区含义，提示层不拦截整格点击。
    @ViewBuilder
    private func entrySidePromptOverlay(isLandscape: Bool) -> some View {
        if isLandscape {
            VStack(spacing: 0) {
                entrySidePromptPanel(made: false, isLandscape: true)
                entrySidePromptPanel(made: true, isLandscape: true)
            }
        } else {
            HStack(spacing: 0) {
                entrySidePromptPanel(made: false, isLandscape: false)
                entrySidePromptPanel(made: true, isLandscape: false)
            }
        }
    }

    private func entrySidePromptPanel(made: Bool, isLandscape: Bool) -> some View {
        Text(zoneLabel(made: made))
            .font(.system(size: isLandscape ? 26 : 30, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: ShotTrainingZonePalette.entryPromptHex(made: made)).opacity(0.70))
    }

    private static func freePointTitle(points: Int) -> String {
        switch points {
        case 1:
            return NSLocalizedString("shot_training_1pt", value: "1 分", comment: "")
        case 2:
            return NSLocalizedString("shot_training_2pt", value: "2 分", comment: "")
        default:
            return NSLocalizedString("shot_training_3pt", value: "3 分", comment: "")
        }
    }

    private func zoneLabel(made: Bool) -> String {
        made
            ? NSLocalizedString("shot_training_made", value: "命中", comment: "")
            : NSLocalizedString("shot_training_miss", value: "未中", comment: "")
    }

    // MARK: - Floating chrome + operation menu

    /// 页面上只有底部两颗浮动圆钮：左返回、右打开操作菜单。
    private var floatingChrome: some View {
        VStack {
            Spacer()
            HStack {
                chromeButton(systemName: "chevron.left", action: requestBack)
                    .modifier(ScoreboardBackButtonAccessibility(isBack: true))
                Spacer()
                chromeButton(systemName: "line.3.horizontal") {
                    VibrationManager.shared.vibrateMedium()
                    showMenu = true
                }
                .accessibilityIdentifier("scoreboard_menu_button")
            }
        }
        .padding(ScoreboardConstants.buttonPadding)
    }

    private func chromeButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: ScoreboardConstants.buttonIconSize))
                .foregroundStyle(.white)
                .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                .background(Circle().fill(ScoreboardTheme.defaultTheme.palette.chrome))
        }
        .buttonStyle(.plain)
    }

    private var menuItems: [ScoreboardMenuItem] {
        let items = [
            ScoreboardMenuItem(
                title: NSLocalizedString("menu_undo", comment: "Undo"),
                action: "undo",
                group: .match,
                icon: "arrow.uturn.backward"
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("scoreboard_rotate_orientation", value: "旋转方向", comment: ""),
                action: "layout",
                group: .match,
                icon: "rotate.left"
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("menu_reset", comment: "Reset"),
                action: "reset",
                group: .match,
                icon: "arrow.counterclockwise",
                keepDialogOpen: true,
                confirming: menuConfirm.resetConfirming
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("shot_training_finish", value: "结束训练", comment: ""),
                action: "finish",
                group: .match,
                icon: "flag.checkered",
                keepDialogOpen: true,
                confirming: menuConfirm.finishConfirming
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("menu_screenshot", comment: "Screenshot"),
                action: "screenshot",
                group: .tools,
                icon: "camera.fill"
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("scoreboard_usage_hint_menu", value: "使用说明", comment: ""),
                action: "usageHint",
                group: .tools,
                icon: "info.circle",
                keepDialogOpen: true
            )
        ]
        let availableItems = scoringLocked || room != nil
            ? items.filter { !["undo", "reset"].contains($0.action) }
            : items
        guard room == nil else { return availableItems }
        return availableItems + WatchLinkMenuSupport.extraItems(
            entryEnabled: AppFeatureFlags.watchLinkEntryEnabled,
            sessionId: watchSessionId
        )
    }

    private func handleMenuAction(_ action: String) {
        menuConfirm.prepareForMenuTap(action)
        switch action {
        case "resync":
            watchLinkService.requestScoreResync()
        case "endLink":
            guard let watchSessionId else { return }
            if gameFinished, let linkedId = watchLinkService.finishedRecordId {
                finalizedRecordID = finalizedRecordID ?? linkedId
            }
            watchLinkService.leaveSession(watchSessionId)
            self.watchSessionId = nil
        case "undo":
            undoLastShot()
        case "layout":
            togglePreferredOrientation()
        case "reset":
            if menuConfirm.armOrConfirm(.reset) {
                showMenu = false
                restartSession()
            } else {
                showToastMessage(ScoreboardMenuConfirmAction.reset.localizedToast)
            }
        case "finish":
            showMenu = false
            showMatchEndDialog = true
        default:
            // 截图与使用说明由 MenuDialog 自身消费。
            break
        }
    }

    /// 鸿蒙端 PanGesture(direction: Left, distance: 50) → 撤销上一次记录。
    private var undoSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 50)
            .onEnded { value in
                guard room == nil, !showMenu, !gameFinished,
                      value.translation.width < -50,
                      abs(value.translation.width) > abs(value.translation.height) else { return }
                undoLastShot()
            }
    }

    // MARK: - Training summary

    private var gameOverDialog: some View {
        GameOverDialog(
            winnerName: zoneLabel(made: true),
            gameType: .basketballTraining,
            leftName: zoneLabel(made: false),
            rightName: zoneLabel(made: true),
            leftScore: counts.missed,
            rightScore: counts.made,
            winnerIndices: [1],
            newGameLabel: NSLocalizedString("restart", value: "重新开始", comment: ""),
            newGameDisabled: scoringLocked,
            onNewGame: { restartSession() },
            onRecords: {
                if scoringLocked, currentFinishedRecordID == nil { return }
                guard saveRecord(finished: true) else { return }
                // 不收起结束弹窗：查看记录是 fullScreenCover 盖在上面，关闭后仍停在弹窗上，
                // 否则页面已锁定为已结束态、底部圆钮也隐藏，用户回来就无从下手。
                showFinishedRecordDetail = true
            },
            onShare: { ScoreboardShareSupport.present(text: shareText) },
            onExit: {
                guard saveRecord(finished: true) else { return }
                if let watchSessionId { watchLinkService.leaveSessionIfMatchFinished(watchSessionId) }
                performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
            }
        )
    }

    private var shareText: String {
        let currentCounts = counts
        return String(
            format: NSLocalizedString("shot_training_share", value: "投篮训练：命中 %d / %d，命中率 %d%%，得分 %d", comment: ""),
            currentCounts.made,
            currentCounts.attempts,
            currentCounts.rate,
            currentCounts.points
        )
    }

    // MARK: - Scoring actions

    /// 分区手势，对齐其他记分板的上滑加分/下滑减分（scoreboardPanelSwipeGestures）：
    /// 上滑记一次出手（等同点按），下滑撤销该分区最近一次出手。
    private func zoneSwipeGesture(points: @autoclosure @escaping () -> Int, made: Bool) -> some Gesture {
        DragGesture(minimumDistance: 50)
            .onEnded { value in
                guard abs(value.translation.height) > 50,
                      abs(value.translation.width) < 50 else { return }
                if value.translation.height < 0 {
                    record(points: points(), made: made)
                } else {
                    undoLastShot(made: made, points: points())
                }
            }
    }

    private func record(points: Int, made: Bool) {
        guard !gameFinished, !scoringLocked else { return }
        hideEntrySidePrompt()
        if let room {
            guard room.submitSpecialty(.shot(points: points, made: made)) else { return }
        } else if let watchSessionId {
            guard applyLinkedTrainingIntent(.shotTraining(.recordShot(points: points, made: made)), sessionId: watchSessionId) else {
                return
            }
        } else {
            guard let next = reduceLocalTraining(.recordShot(points: points, made: made), shotID: UUID()) else {
                return
            }
            training = next
            saveRecord(finished: false)
        }
        // 鸿蒙端 vibrate(made)：命中 40ms、未中 90ms，未中比命中更重。
        made ? VibrationManager.shared.vibrateLight() : VibrationManager.shared.vibrateMedium()
    }

    /// - Parameter made: 显示端只撤销指定一侧的最近一次出手；页面自身（菜单 / 左滑）撤销全局最后一次。
    /// - Parameter points: 分区下滑撤销用：指定分值时只撤销该侧该分值的最近一次出手。
    private func undoLastShot(made: Bool? = nil, points: Int? = nil) {
        guard room == nil, !gameFinished, !scoringLocked else { return }
        if let watchSessionId {
            guard let target = watchLinkService.intentCoordinator.activeCheckpoint?.state
                .latestShotTrainingUndoTargetId(made: made, points: points),
                  applyLinkedTrainingIntent(.undo(targetOpId: target), sessionId: watchSessionId) else { return }
        } else {
            guard let next = reduceLocalTraining(.undoLastShot, undoMade: made, undoPoints: points) else { return }
            training = next
            saveRecord(finished: false)
        }
        VibrationManager.shared.vibrateLight()
        if made == nil {
            showToastMessage(NSLocalizedString(
                "shot_training_undo_done",
                value: "已撤销上一次记录",
                comment: "Shot training undo done"
            ))
        }
    }

    private func openEntrySidePrompt() {
        guard mode == .free, shots.isEmpty, !gameFinished else { return }
        clearEntrySidePromptTimer()
        showEntrySidePrompt = true
        let work = DispatchWorkItem {
            entrySidePromptWork = nil
            showEntrySidePrompt = false
        }
        entrySidePromptWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.entrySidePromptDuration, execute: work)
    }

    private func clearEntrySidePromptTimer() {
        entrySidePromptWork?.cancel()
        entrySidePromptWork = nil
    }

    private func hideEntrySidePrompt() {
        clearEntrySidePromptTimer()
        showEntrySidePrompt = false
    }

    private func togglePreferredOrientation() {
        preferLandscape.toggle()
    }

    // MARK: - 统一结束比赛弹窗

    private var matchEndLinkedLocked: Bool {
        scoringLocked || room != nil
    }

    private func handleMatchEndChoice(_ choice: MatchEndChoice) {
        switch choice {
        case .save:
            finishTraining()
        case .pause:
            pauseTrainingAndExit()
        case .discard:
            discardTrainingAndExit()
        case .saveCompleted:
            break
        }
    }

    /// 保存进度并退出：先落盘草稿并隐藏首页入口，再退出页面。
    private func pauseTrainingAndExit() {
        guard watchSessionId == nil, room == nil,
              let sessionID = ManualResumeSessionStore.sessionID(for: recordID) else { return }
        guard saveRecord(finished: false) else { return }
        Task { @MainActor in
            do {
                try await MatchEndSession.pause(sessionID: sessionID)
                suppressExitSnapshot = true
                performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
            } catch {
                showToastMessage(UserFacingError.message(for: error))
            }
        }
    }

    /// 结束并丢弃：阻止退出时写回快照并清除草稿，不生成正式记录。
    private func discardTrainingAndExit() {
        guard watchSessionId == nil, room == nil,
              let sessionID = ManualResumeSessionStore.sessionID(for: recordID) else { return }
        suppressExitSnapshot = true
        Task { @MainActor in
            do {
                try await MatchEndSession.discard(sessionID: sessionID)
            } catch {
                suppressExitSnapshot = false
                showToastMessage(UserFacingError.message(for: error))
                return
            }
            performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
        }
    }

    private func finishTraining() {
        guard !gameFinished, !scoringLocked, counts.attempts > 0 else { return }
        if let watchSessionId {
            guard applyLinkedTrainingIntent(.finish, sessionId: watchSessionId) else { return }
        } else {
            guard let next = reduceLocalTraining(.finish), saveRecord(finished: true) else { return }
            training = next
            showGameOver = true
        }
    }

    /// 重新开始：先把上一段落库为已结束，再清零。
    private func restartSession() {
        guard !scoringLocked else { return }
        if let watchSessionId {
            guard counts.attempts > 0 else { return }
            if !gameFinished {
                guard applyLinkedTrainingIntent(.finish, sessionId: watchSessionId) else { return }
            }
            do {
                try watchLinkService.startNextIntentMatch(sessionId: watchSessionId)
                applyCurrentLinkedTraining(sessionId: watchSessionId)
                menuConfirm.clear()
                openEntrySidePrompt()
            } catch {
                ScoreboardPersistenceFailureReporter.report(error, context: "Restart linked shot training")
            }
            return
        }
        if counts.attempts > 0, !saveRecord(finished: true) { return }
        guard let next = reduceLocalTraining(.reset) else { return }
        recordID = ScoreboardRecordIdentity.next(prefix: GameType.basketballTraining.canonicalScoreboardIdentifier)
        try? ParticipantIdentityStore.shared.registerRecord(recordID)
        training = next
        showGameOver = false
        finalizedRecordID = nil
        menuConfirm.clear()
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        openEntrySidePrompt()
    }

    private func requestBack() {
        if room != nil {
            performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
            return
        }
        let now = Date()
        if exitConfirmDeadline.map({ now <= $0 }) != true {
            exitConfirmDeadline = now.addingTimeInterval(2)
            showToastMessage(NSLocalizedString(
                "press_again_to_exit",
                value: "再按一次退出",
                comment: ""
            ))
            return
        }

        exitConfirmDeadline = nil
        if !saveRecord(finished: gameFinished) { return }
        if gameFinished, let watchSessionId {
            watchLinkService.leaveSessionIfMatchFinished(watchSessionId)
        }
        performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
    }

    private func showToastMessage(_ message: String) {
        toastMessage = message
        showToast = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            showToast = false
        }
    }

    // MARK: - Projection / cross-device display

    private func registerScoreboardSync() {
        LocalScoreboardSyncCoordinator.shared.registerHost(
            snapshot: { displaySnapshot() },
            handleIntent: { intent in
                guard LocalScoreboardMutationPolicy.allowsMutation(
                    isEditing: false,
                    finished: gameFinished,
                    scoringLocked: scoringLocked
                ) else { return }
                // 自由模式的分值只能由场上记录者决定，显示端只提供固定模式的加减。
                guard mode != .free else { return }
                let points = mode.fixedPoints ?? 1
                switch intent {
                case .addLeft: record(points: points, made: false)
                case .addRight: record(points: points, made: true)
                case .subtractLeft: undoLastShot(made: false)
                case .subtractRight: undoLastShot(made: true)
                case .undo: undoLastShot()
                case .exchangeSides, .requestSnapshot: break
                }
            }
        )
    }

    /// 显示端只有一个版式：横屏复刻记分分区（`shotTrainingGrid`）。固定模式左右两块为未中/命中总数，
    /// 自由模式上下分区、每侧 1/2/3 列，分项计数走 sportState。
    private func displaySnapshot() -> LocalScoreboardDisplayState {
        let currentCounts = counts
        let appearance = ScoreboardAppearanceSnapshot.current(
            styleID: ScoreboardStyleID(gameType: .basketballTraining)
        )
        var compact = LocalScoreboardDisplayState(
            gameID: GameType.basketballTraining.canonicalScoreboardIdentifier,
            title: "",
            leftName: zoneLabel(made: false),
            rightName: zoneLabel(made: true),
            leftScore: "\(currentCounts.missed)",
            rightScore: "\(currentCounts.made)",
            themeID: appearance.theme.rawValue,
            fontID: appearance.font.rawValue,
            finished: gameFinished,
            revision: 0
        )
        var external = ScoreboardDisplayState.enriched(
            compact: compact,
            layoutKind: .shotTrainingGrid,
            sportState: [
                "trainingMode": .string(mode.rawValue),
                "trainingPoints": .integer(mode.fixedPoints ?? 0),
                "trainingOneMade": .integer(currentCounts.oneMade),
                "trainingOneMiss": .integer(currentCounts.oneMiss),
                "trainingTwoMade": .integer(currentCounts.twoMade),
                "trainingTwoMiss": .integer(currentCounts.twoMiss),
                "trainingThreeMade": .integer(currentCounts.threeMade),
                "trainingThreeMiss": .integer(currentCounts.threeMiss)
            ]
        )
        external.appearance = .init(snapshot: appearance)
        compact.externalState = external
        return compact
    }

    private func applyLinkedState(_ state: ShotTrainingState, matchGeneration: UInt64? = nil) {
        let isNewMatch = matchGeneration.map { $0 != appliedWatchMatchGeneration } ?? (gameStartTime != state.startTime)
        if let matchGeneration { appliedWatchMatchGeneration = matchGeneration }
        if isNewMatch {
            if let handle = watchLinkService.activeSession?.handle {
                recordID = "w_\(handle.matchId.uuidString)"
            }
            finalizedRecordID = nil
            showFinishedRecordDetail = false
        }
        if state.finished, let id = watchLinkService.finishedRecordId {
            finalizedRecordID = id
        }
        training = ShotTrainingSession(
            mode: state.mode, startTime: state.startTime,
            shots: state.shots.map {
                .init(id: UUID(), points: $0.points, made: $0.made, timestamp: $0.timestamp)
            },
            earlierCounts: state.earlierCounts, finished: state.finished
        )
        showGameOver = state.finished
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    private func applyLinkedTrainingIntent(_ intent: LinkedScoreboardIntent, sessionId: UUID) -> Bool {
        do {
            let result = try watchLinkService.submitLocalIntent(intent, sessionId: sessionId)
            applyCurrentLinkedTraining(sessionId: sessionId)
            return result.outcome == .accepted
        } catch {
            ScoreboardPersistenceFailureReporter.report(error, context: "Save linked shot training operation")
            return false
        }
    }

    private func applyCurrentLinkedTraining(sessionId: UUID) {
        guard let update = watchLinkService.latestRemoteSnapshot,
              update.sessionId == sessionId, let training = update.snapshot.basketballTrainingState else { return }
        applyLinkedState(training, matchGeneration: update.matchGeneration)
    }

    @discardableResult
    private func saveRecord(finished: Bool) -> Bool {
        if room != nil || scoringLocked || watchSessionId != nil {
            return true
        }
        let end = Date()
        let currentCounts = counts
        let isFinished = finished || gameFinished
        // 和羽毛球等计分页保持一致：刚进入后即使还是 0:0，也要留下 live
        // resume，用户退出后可以从首页的未完成比赛继续。空训练若被放弃，
        // ResumeSessionLifecycle 会直接清理，不会生成一条 0 次出手的历史记录。
        guard currentCounts.attempts > 0 || !isFinished else { return false }
        if isFinished, currentFinishedRecordID != nil { return true }
        let snapshot = ShotTrainingResumeState(mode: mode, shots: shots, finished: isFinished, earlierCounts: earlierCounts)
        let snapshotData: Data
        do {
            snapshotData = try JSONEncoder().encode(snapshot)
        } catch {
            ScoreboardPersistenceFailureReporter.report(error, context: "Failed to encode shot training \(recordID)")
            return false
        }

        var runningMiss = earlierCounts.missed
        var runningMade = earlierCounts.made
        let detailedActions = shots.map { shot -> DetailedScoreAction in
            if shot.made { runningMade += 1 } else { runningMiss += 1 }
            return DetailedScoreAction(
                type: .scoreChanged,
                epochMilliseconds: Int64(shot.timestamp.timeIntervalSince1970 * 1_000),
                team: shot.made ? .team2 : .team1,
                scores: [runningMiss, runningMade],
                scoreChange: 1,
                operationCode: "training_\(shot.points)pt_\(shot.made ? "made" : "miss")"
            )
        } + (isFinished ? [DetailedScoreAction(
            type: .matchFinished,
            epochMilliseconds: Int64(end.timeIntervalSince1970 * 1_000),
            scores: [currentCounts.missed, currentCounts.made],
            operationCode: "training_rate_\(currentCounts.rate)"
        )] : [])

        let extraData = ShotTrainingRecordMetadata.extraData(mode: mode, counts: currentCounts)

        let actionLog = ["\(Int64(gameStartTime.timeIntervalSince1970 * 1_000))|training_start"]
            + shots.map { shot in
                "\(Int64(shot.timestamp.timeIntervalSince1970 * 1_000))|training_\(shot.points)pt_\(shot.made ? "made" : "miss")"
            }
            + (isFinished ? ["\(Int64(end.timeIntervalSince1970 * 1_000))|training_rate_\(currentCounts.rate)"] : [])
        let record = ScoreboardRecord(
            id: recordID,
            gameType: .basketballTraining,
            startTime: gameStartTime,
            endTime: end,
            duration: end.timeIntervalSince(gameStartTime),
            team1Name: NSLocalizedString("shot_training_miss", value: "未中", comment: ""),
            team2Name: NSLocalizedString("shot_training_made", value: "命中", comment: ""),
            team1FinalScore: currentCounts.missed,
            team2FinalScore: currentCounts.made,
            actions: actionLog,
            detailedActions: detailedActions,
            totalScoreChanges: currentCounts.attempts,
            extraData: extraData,
            stateSnapshot: snapshotData,
            status: isFinished ? .finished : .draft
        )
        do {
            try ScoreboardLifecyclePersistence.save(record, finished: isFinished)
            if isFinished {
                finalizedRecordID = recordID
                ScoreboardRecordsViewModel.shared.refreshRecords()
            }
            return true
        } catch {
            ScoreboardPersistenceFailureReporter.report(error, context: "Failed to save shot training \(recordID)")
            return false
        }
    }
}

enum ShotTrainingRecordMetadata {
    static func extraData(mode: ShotTrainingMode, counts: ShotTrainingCounts) -> [String: AnyCodable] {
        let breakdown = [
            "onePointMade": counts.oneMade,
            "onePointMiss": counts.oneMiss,
            "twoPointMade": counts.twoMade,
            "twoPointMiss": counts.twoMiss,
            "threePointMade": counts.threeMade,
            "threePointMiss": counts.threeMiss
        ]
        var data = breakdown.mapValues(AnyCodable.init)
        data["type"] = AnyCodable(GameType.basketballTraining.rawValue)
        data["gameMode"] = AnyCodable(mode.fixedPoints.map { "\($0)pt" } ?? "free")
        data["basketballTrainingMode"] = AnyCodable(mode.fixedPoints == nil ? "mixed" : "fixed")
        data["basketballTrainingScoringMode"] = AnyCodable(mode.rawValue)
        data["basketballTrainingMixed"] = AnyCodable(breakdown)
        if let fixedPoints = mode.fixedPoints { data["targetScore"] = AnyCodable(fixedPoints) }
        return data
    }
}
