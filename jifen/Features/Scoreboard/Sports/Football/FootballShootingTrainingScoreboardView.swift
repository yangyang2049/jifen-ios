import LinkCore
import LinkSync
import RecordCore
import ScoreCore
import SwiftUI
import UIKit

/// 持久化草稿：保留模式、全部出手明细与早期折算计数。
nonisolated struct FootballShootingResumeState: Codable, Equatable {
    var schemaVersion = 1
    var mode: FootballShootingMode
    var shots: [FootballShootingShot]
    var finished: Bool
    var earlierCounts: FootballShootingTrainingCounts? = nil
}

/// 足球射门训练配色唯一口径（对齐鸿蒙常量）：页面底色 #0B0B0D，未进红 #B93B3B，进球绿 #2F9E4F。
nonisolated enum FootballShootingZonePalette {
    static let pageHex = "#0B0B0D"
    static let missHex = "#B93B3B"
    static let madeHex = "#2F9E4F"
    static let entryPromptMissHex = "#7E1818"
    static let entryPromptMadeHex = "#18712B"

    static func hex(made: Bool) -> String {
        made ? madeHex : missHex
    }

    static func entryPromptHex(made: Bool) -> String {
        made ? entryPromptMadeHex : entryPromptMissHex
    }
}

/// 手机端足球射门训练记分页，1:1 对齐鸿蒙 `FootballShootingTrainingScoreboard.ets`。
/// 固定模式横屏左右、竖屏上下；自由模式横屏两行四列（上红下绿）、竖屏四行两列（左红右绿）。
/// 分区上滑记一次、下滑分区撤销；左滑全局撤销。重置、结束训练在菜单里二次确认。
struct FootballShootingTrainingScoreboardView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var initialSetup: SportsSetupResult? = nil
    var initialResumeSessionId: String? = nil
    var onSetupConsumed: (() -> Void)? = nil
    var onNavigationBack: (() -> Void)? = nil

    private static let quickFinishHintDuration: TimeInterval = 2.5
    private static let entrySidePromptDuration: TimeInterval = 2

    @State private var training: FootballShootingTrainingSession
    @State private var showEndOptions = false
    @State private var recordID: String
    @State private var registersParticipantOwner: Bool
    @State private var showGameOver: Bool
    @State private var finalizedRecordID: String?
    @State private var preferLandscape = false
    @State private var showMenu: Bool
    @State private var showEntrySidePrompt = false
    @State private var showQuickFinishHint = false
    @State private var showToast: Bool
    @State private var toastMessage: String
    @State private var exitConfirmDeadline: Date?
    @State private var quickFinishConfirmDeadline: Date?
    @State private var showFinishedRecordDetail = false
    @State private var menuConfirm = ScoreboardMenuConfirmState()
    @State private var quickFinishHintWork: DispatchWorkItem?
    @State private var entrySidePromptWork: DispatchWorkItem?

    init(
        initialSetup: SportsSetupResult? = nil,
        initialResumeSessionId: String? = nil,
        onSetupConsumed: (() -> Void)? = nil,
        onNavigationBack: (() -> Void)? = nil
    ) {
        self.initialSetup = initialSetup
        self.initialResumeSessionId = initialResumeSessionId
        self.onSetupConsumed = onSetupConsumed
        self.onNavigationBack = onNavigationBack

        var restoredMode = FootballShootingMode(
            rawValue: initialSetup?.footballShootingTrainingScoringMode ?? ""
        ) ?? .penalty
        var restoredShots: [FootballShootingShot] = []
        var restoredStart = Date()
        var restoredID = ScoreboardRecordIdentity.next(
            prefix: GameType.footballShootingTraining.canonicalScoreboardIdentifier
        )
        var restoredFinished = false
        var restoredEarlierCounts = FootballShootingTrainingCounts()

        if let initialResumeSessionId,
           let record = ManualResumeSessionStore.load(recordID: initialResumeSessionId) {
            restoredStart = record.startTime
            restoredID = record.id
            if let data = record.stateSnapshot,
               let state = try? JSONDecoder().decode(FootballShootingResumeState.self, from: data) {
                restoredMode = state.mode
                restoredShots = state.shots
                restoredFinished = state.finished
                restoredEarlierCounts = state.earlierCounts ?? .init()
            } else if let rawMode = record.extraData?["footballShootingTrainingScoringMode"]?.value as? String {
                restoredMode = FootballShootingMode(rawValue: rawMode) ?? .penalty
            }
        }

        _training = State(initialValue: FootballShootingTrainingSession(
            mode: restoredMode,
            startTime: restoredStart,
            shots: restoredShots,
            earlierCounts: restoredEarlierCounts,
            finished: restoredFinished
        ))
        _recordID = State(initialValue: restoredID)
        _registersParticipantOwner = State(initialValue: initialResumeSessionId == nil)
        _showGameOver = State(initialValue: restoredFinished)
        _finalizedRecordID = State(initialValue: restoredFinished ? restoredID : nil)
        _showMenu = State(initialValue: false)
        _showToast = State(initialValue: false)
        _toastMessage = State(initialValue: "")
        _exitConfirmDeadline = State(initialValue: nil)
    }

    private var mode: FootballShootingMode { training.mode }
    private var shots: [FootballShootingShot] { training.shots }
    private var gameStartTime: Date { training.startTime }
    private var earlierCounts: FootballShootingTrainingCounts { training.earlierCounts }
    private var gameFinished: Bool { training.finished }
    private var counts: FootballShootingTrainingCounts { training.counts }

    private var missLabel: String {
        NSLocalizedString("football_shooting_miss", value: "未进", comment: "")
    }

    private var madeLabel: String {
        NSLocalizedString("football_shooting_made", value: "进球", comment: "")
    }

    private var currentFinishedRecordID: String? { finalizedRecordID }

    private func reduceLocalTraining(
        _ intent: FootballShootingTrainingIntent,
        shotID: UUID? = nil
    ) -> FootballShootingTrainingSession? {
        let result = FootballShootingTrainingReducer().reduce(
            state: training,
            intent: intent,
            at: Int64((Date().timeIntervalSince1970 * 1_000).rounded()),
            shotID: shotID
        )
        return result.accepted ? result.state : nil
    }

    var body: some View {
        board
            .registerParticipantSetupOnAppear(
                recordID: recordID,
                selections: registersParticipantOwner ? [:] : nil
            )
            .keepsScreenAwake(PreferencesManager.shared.keepScoreboardScreenOn)
            .onAppear {
                onSetupConsumed?()
                registerScoreboardSync()
                openEntrySidePrompt()
                showQuickFinishHint = true
                scheduleQuickFinishHintDismiss()
                saveRecord(finished: false)
            }
            .onChange(of: shots.count) { _, _ in
                LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            }
            .onChange(of: gameFinished) { _, _ in
                LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { saveRecord(finished: gameFinished) }
            }
            .matchEndDialog(isPresented: $showEndOptions, kind: .training, hasProgress: counts.totalShots > 0, onChoice: handleEndOptions)
            .onDisappear {
                clearQuickFinishHintTimer()
                clearEntrySidePromptTimer()
                saveRecord(finished: gameFinished)
                LocalScoreboardSyncCoordinator.shared.unregisterHost()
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

    private var board: some View {
        GeometryReader { proxy in
            let isLandscape = proxy.size.width > proxy.size.height
            ZStack {
                Color(hex: FootballShootingZonePalette.pageHex)

                scoringArea(isLandscape: isLandscape)

                if mode.isFree {
                    freeCenterLabelsOverlay(isLandscape: isLandscape)
                        .allowsHitTesting(false)
                }

                if mode.isFree, showEntrySidePrompt, !gameFinished, !showMenu {
                    entrySidePromptOverlay(isLandscape: isLandscape)
                        .allowsHitTesting(false)
                }

                if !gameFinished {
                    floatingChrome(availableWidth: proxy.size.width, compactStats: mode.isFree && isLandscape)
                    quickFinishButton
                    if showQuickFinishHint, !showMenu {
                        quickFinishHint
                    }
                }

                if showGameOver {
                    FootballShootingSummaryView(
                        counts: counts,
                        mode: mode,
                        onRestart: { restartSession() },
                        onRecords: {
                            guard saveRecord(finished: true) else { return }
                            showFinishedRecordDetail = true
                        },
                        onShare: { ScoreboardShareSupport.present(text: shareText) },
                        onExit: {
                            guard saveRecord(finished: true) else { return }
                            performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
                        }
                    )
                    .transition(.opacity)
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
                analyticsGameType: .footballShootingTraining
            )
        }
        .overlay {
            if showToast {
                ToastView(message: toastMessage)
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showGameOver)
    }

    // MARK: - Scoring zones

    @ViewBuilder
    private func scoringArea(isLandscape: Bool) -> some View {
        if mode.isFree {
            freeZones(isLandscape: isLandscape)
        } else {
            let madeOnRightHandSide = isLandscape
            if madeOnRightHandSide {
                HStack(spacing: 0) {
                    fixedZone(made: false, isLandscape: isLandscape)
                    fixedZone(made: true, isLandscape: isLandscape)
                }
            } else {
                VStack(spacing: 0) {
                    fixedZone(made: false, isLandscape: isLandscape)
                    fixedZone(made: true, isLandscape: isLandscape)
                }
            }
        }
    }

    private func fixedZone(made: Bool, isLandscape: Bool) -> some View {
        GeometryReader { proxy in
            let count = counts.count(category: mode.currentCategory, made: made)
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
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(.white)
                Text(made ? madeLabel : missLabel)
                    .font(.system(size: isLandscape ? 20 : 24, weight: .medium))
                    .foregroundStyle(.white.opacity(0.68))
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(Color(hex: FootballShootingZonePalette.hex(made: made)))
        .contentShape(Rectangle())
        .onTapGesture {
            record(category: mode.currentCategory, made: made)
        }
        .simultaneousGesture(zoneSwipeGesture(category: mode.currentCategory, made: made))
    }

    /// 自由模式顶部（右上角“结束训练”）与底部（返回/总射门/菜单）浮层占用的安全带。
    /// 网格数字与类别徽标在安全带之间布局，保证首末两行数字不被控件遮挡。
    private var freeTopSafeInset: CGFloat {
        quickFinishTopPadding + ScoreboardConstants.buttonSize + 8
    }

    private var freeBottomSafeInset: CGFloat {
        ScoreboardConstants.buttonPadding + ScoreboardConstants.buttonSize + 8
    }

    private func freeRowTopInset(rowIndex: Int) -> CGFloat {
        rowIndex == 0 ? freeTopSafeInset : 0
    }

    private func freeRowBottomInset(rowIndex: Int, rowCount: Int) -> CGFloat {
        rowIndex == rowCount - 1 ? freeBottomSafeInset : 0
    }

    @ViewBuilder
    private func freeZones(isLandscape: Bool) -> some View {
        if isLandscape {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(FootballShootingCategory.fixedOrder, id: \.self) { category in
                        freeCell(category: category, made: false, rowIndex: 0, rowCount: 2)
                    }
                }
                HStack(spacing: 0) {
                    ForEach(FootballShootingCategory.fixedOrder, id: \.self) { category in
                        freeCell(category: category, made: true, rowIndex: 1, rowCount: 2)
                    }
                }
            }
        } else {
            let rowCount = FootballShootingCategory.fixedOrder.count
            VStack(spacing: 0) {
                ForEach(Array(FootballShootingCategory.fixedOrder.enumerated()), id: \.element) { index, category in
                    HStack(spacing: 0) {
                        freeCell(category: category, made: false, rowIndex: index, rowCount: rowCount)
                        freeCell(category: category, made: true, rowIndex: index, rowCount: rowCount)
                    }
                }
            }
        }
    }

    private func freeCell(category: FootballShootingCategory, made: Bool, rowIndex: Int, rowCount: Int) -> some View {
        GeometryReader { proxy in
            let count = counts.count(category: category, made: made)
            let topInset = freeRowTopInset(rowIndex: rowIndex)
            let bottomInset = freeRowBottomInset(rowIndex: rowIndex, rowCount: rowCount)
            // 所有行按最窄的安全行高统一算字号，首末行数字不会比其他行小。
            let uniformHeight = max(44, proxy.size.height - max(freeTopSafeInset, freeBottomSafeInset))
            let scoreSize = ScoreboardTypographyResolver.resolve(
                ScoreboardTypographyLayoutContext(
                    profile: .doudizhu,
                    containerSize: CGSize(width: proxy.size.width, height: uniformHeight),
                    nameText: "",
                    scoreText: "\(count)",
                    preference: .default(font: .default),
                    horizontalPadding: 16,
                    reservedHeight: 0,
                    scoreBaseScale: 0.85,
                    isLargeScreen: Theme.usesPadLayout
                )
            ).scoreFontSize
            let contentHeight = max(1, proxy.size.height - topInset - bottomInset)
            // 横屏两行向外移，给上下角的操作按钮保留间距。
            let outwardShift = rowCount == 2 ? min(30, contentHeight * 0.21) : 0
            VStack(spacing: 0) {
                Color.clear.frame(height: topInset)
                Text("\(count)")
                    .font(.system(size: scoreSize, weight: .bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(.white)
                    .frame(width: proxy.size.width, height: contentHeight)
                    .offset(y: made ? outwardShift : -outwardShift)
                Color.clear.frame(height: bottomInset)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(Color(hex: FootballShootingZonePalette.hex(made: made)))
        .contentShape(Rectangle())
        .onTapGesture {
            record(category: category, made: made)
        }
        .simultaneousGesture(zoneSwipeGesture(category: category, made: made))
    }

    @ViewBuilder
    private func freeCenterLabelsOverlay(isLandscape: Bool) -> some View {
        if isLandscape {
            // 横屏自由模式：类别徽标与鸿蒙一致落在上下两行分界线上，不与行内数字重叠。
            HStack(spacing: 0) {
                ForEach(FootballShootingCategory.fixedOrder, id: \.self) { category in
                    freeCategoryBadge(category: category)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .frame(maxHeight: .infinity, alignment: .center)
            .background {
                GeometryReader { proxy in
                    let columns = FootballShootingCategory.fixedOrder.count
                    ForEach(1..<columns, id: \.self) { column in
                        Rectangle()
                            .fill(.white.opacity(0.18))
                            .frame(width: 1)
                            .padding(.vertical, 18)
                            .position(x: proxy.size.width * CGFloat(column) / CGFloat(columns),
                                      y: proxy.size.height / 2)
                    }
                }
            }
        } else {
            let rowCount = FootballShootingCategory.fixedOrder.count
            VStack(spacing: 0) {
                ForEach(Array(FootballShootingCategory.fixedOrder.enumerated()), id: \.element) { index, category in
                    freeCategoryBadge(category: category)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.top, freeRowTopInset(rowIndex: index))
                        .padding(.bottom, freeRowBottomInset(rowIndex: index, rowCount: rowCount))
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
    }

    private func freeCategoryBadge(category: FootballShootingCategory) -> some View {
        Text(FootballShootingModeDisplay.label(for: mode(for: category)))
            .font(.system(size: 15, weight: .bold))
            .lineLimit(1)
            .foregroundStyle(Color(hex: "242428"))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 16))
    }

    private func mode(for category: FootballShootingCategory) -> FootballShootingMode {
        switch category {
        case .penalty: return .penalty
        case .freeKick: return .freeKick
        case .inside: return .inside
        case .outside: return .outside
        }
    }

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
        Text(made ? madeLabel : missLabel)
            .font(.system(size: isLandscape ? 26 : 30, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Color(hex: FootballShootingZonePalette.entryPromptHex(made: made)).opacity(0.70)
            )
    }

    // MARK: - Floating chrome + operation menu

    private func floatingChrome(availableWidth: CGFloat, compactStats: Bool) -> some View {
        VStack {
            Spacer()
            HStack(spacing: 8) {
                chromeButton(systemName: "chevron.left", action: requestBack)
                    .modifier(ScoreboardBackButtonAccessibility(isBack: true))
                statsPill(availableWidth: max(0, availableWidth - ScoreboardConstants.buttonSize * 2 - 24), compact: compactStats)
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

    private func statsPill(availableWidth: CGFloat, compact: Bool) -> some View {
        let useShortLabels = availableWidth < 170
        let shotsLabel = useShortLabels
            ? NSLocalizedString("football_shooting_stat_shots_short", value: "射门", comment: "")
            : NSLocalizedString("football_shooting_stat_shots", value: "总射门", comment: "")
        let rateLabel = useShortLabels
            ? NSLocalizedString("football_shooting_stat_rate_short", value: "进球率", comment: "")
            : NSLocalizedString("football_shooting_stat_rate", value: "总进球率", comment: "")
        return HStack(spacing: 12) {
            HStack(spacing: 6) {
                Text(shotsLabel)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                Text("\(counts.totalShots)")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
            }
            Rectangle()
                .fill(.white.opacity(0.18))
                .frame(width: 1, height: 18)
            HStack(spacing: 6) {
                Text(rateLabel)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                Text("\(counts.percentage)%")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(height: ScoreboardConstants.buttonSize)
        .padding(.horizontal, 14)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: compact ? nil : availableWidth)
        .background(compact ? Color.black.opacity(0.58) : Color.white.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: compact ? ScoreboardConstants.buttonSize / 2 : 18))
        .frame(maxWidth: availableWidth)
    }

    /// `ignoresSafeArea()` 后 proxy 的安全区为 0，用窗口安全区保证竖屏时按钮落在状态栏下方。
    private var windowTopInset: CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        return (scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first)?.safeAreaInsets.top ?? 0
    }

    private var quickFinishTopPadding: CGFloat {
        max(ScoreboardConstants.buttonPadding, windowTopInset + 4)
    }

    private var quickFinishButton: some View {
        VStack {
            HStack {
                Spacer()
                Button {
                    requestQuickFinish()
                } label: {
                    Text(NSLocalizedString("football_shooting_finish", value: "结束训练", comment: ""))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: ScoreboardConstants.buttonSize)
                        .background(Color.black.opacity(0.25), in: Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.trailing, ScoreboardConstants.buttonPadding)
        .padding(.top, quickFinishTopPadding)
    }

    private var quickFinishHint: some View {
        VStack {
            HStack {
                Spacer()
                Text(NSLocalizedString("training_quick_finish_hint", value: "点右上角结束本次训练", comment: ""))
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(.trailing, ScoreboardConstants.buttonPadding)
            .padding(.top, quickFinishTopPadding + ScoreboardConstants.buttonSize + 8)
            Spacer()
        }
    }

    private var menuItems: [ScoreboardMenuItem] {
        [
            ScoreboardMenuItem(
                title: NSLocalizedString("menu_undo", comment: "Undo"),
                action: "undo",
                group: .match,
                icon: "arrow.uturn.backward",
                enabled: !shots.isEmpty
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
                title: NSLocalizedString("football_shooting_finish", value: "结束训练", comment: ""),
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
    }

    private func handleMenuAction(_ action: String) {
        menuConfirm.prepareForMenuTap(action)
        switch action {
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
            showEndOptions = true
        default:
            // 截图与使用说明由 MenuDialog 自身消费。
            break
        }
    }

    /// 鸿蒙端 PanGesture(direction: Left, distance: 50) → 撤销上一次记录。
    private var undoSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 50)
            .onEnded { value in
                guard !showMenu, !gameFinished,
                      value.translation.width < -50,
                      abs(value.translation.width) > abs(value.translation.height) else { return }
                undoLastShot()
            }
    }

    // MARK: - Scoring actions

    /// 分区手势：上滑记一次出手（等同点按），下滑撤销该分区最近一次出手。
    private func zoneSwipeGesture(category: FootballShootingCategory, made: Bool) -> some Gesture {
        DragGesture(minimumDistance: 50)
            .onEnded { value in
                guard abs(value.translation.height) > 50,
                      abs(value.translation.width) < 50 else { return }
                if value.translation.height < 0 {
                    record(category: category, made: made)
                } else {
                    undoTargeted(category: category, made: made)
                }
            }
    }

    private func record(category: FootballShootingCategory, made: Bool) {
        guard !gameFinished else { return }
        hideEntrySidePrompt()
        showQuickFinishHint = false
        clearQuickFinishHintTimer()
        guard let next = reduceLocalTraining(.recordShot(category: category, made: made), shotID: UUID()) else {
            return
        }
        training = next
        saveRecord(finished: false)
        made ? VibrationManager.shared.vibrateLight() : VibrationManager.shared.vibrateMedium()
    }

    private func undoLastShot() {
        guard !gameFinished else { return }
        guard let next = reduceLocalTraining(.undoLastShot) else { return }
        training = next
        saveRecord(finished: false)
        VibrationManager.shared.vibrateLight()
        showToastMessage(NSLocalizedString(
            "shot_training_undo_done",
            value: "已撤销上一次记录",
            comment: "Shot training undo done"
        ))
    }

    private func undoTargeted(category: FootballShootingCategory, made: Bool) {
        guard !gameFinished else { return }
        guard let next = reduceLocalTraining(.undoTargeted(category: category, made: made)) else { return }
        training = next
        saveRecord(finished: false)
        VibrationManager.shared.vibrateLight()
    }

    private func openEntrySidePrompt() {
        guard mode.isFree, shots.isEmpty, !gameFinished else { return }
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

    private func scheduleQuickFinishHintDismiss() {
        clearQuickFinishHintTimer()
        let work = DispatchWorkItem {
            quickFinishHintWork = nil
            showQuickFinishHint = false
        }
        quickFinishHintWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.quickFinishHintDuration, execute: work)
    }

    private func clearQuickFinishHintTimer() {
        quickFinishHintWork?.cancel()
        quickFinishHintWork = nil
    }

    private func togglePreferredOrientation() {
        preferLandscape.toggle()
    }

    @State private var leavingSession = false

    private func handleEndOptions(_ choice: MatchEndChoice) {
        guard !leavingSession else { return }
        if choice == .save {
            finishTraining()
            return
        }
        guard choice == .pause || choice == .discard,
              let id = ManualResumeSessionStore.sessionID(for: recordID) else { return }
        if choice == .pause {
            guard saveRecord(finished: false) else { return }
        }
        leavingSession = true
        Task { @MainActor in
            do {
                if choice == .pause {
                    try await MatchEndSession.pause(sessionID: id)
                } else {
                    try await MatchEndSession.discard(sessionID: id)
                }
                ScoreboardRecordsViewModel.shared.refreshRecords()
                performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
            } catch {
                leavingSession = false
                ScoreboardPersistenceFailureReporter.report(error, context: "Ending scoreboard session")
            }
        }
    }

    private func finishTraining() {
        guard !gameFinished else { return }
        guard counts.totalShots > 0 else {
            showToastMessage(NSLocalizedString(
                "football_shooting_no_shots",
                value: "暂无射门记录",
                comment: ""
            ))
            return
        }
        guard let next = reduceLocalTraining(.finish), saveRecord(finished: true) else { return }
        training = next
        showGameOver = true
    }

    /// 重新开始：先把上一段落库为已结束，再清零。
    private func restartSession() {
        if counts.totalShots > 0, !gameFinished {
            guard saveRecord(finished: true) else { return }
        }
        guard let next = reduceLocalTraining(.reset) else { return }
        recordID = ScoreboardRecordIdentity.next(
            prefix: GameType.footballShootingTraining.canonicalScoreboardIdentifier
        )
        try? ParticipantIdentityStore.shared.registerRecord(recordID)
        training = next
        showGameOver = false
        finalizedRecordID = nil
        quickFinishConfirmDeadline = nil
        menuConfirm.clear()
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        openEntrySidePrompt()
        showQuickFinishHint = true
        scheduleQuickFinishHintDismiss()
    }

    /// 快捷结束需二次确认（对齐鸿蒙快捷结束先确认再结算）：首次点击提示，2 秒内再点才结束。
    private func requestQuickFinish() {
        showQuickFinishHint = false
        clearQuickFinishHintTimer()
        let now = Date()
        if quickFinishConfirmDeadline.map({ now <= $0 }) != true {
            quickFinishConfirmDeadline = now.addingTimeInterval(2)
            showToastMessage(NSLocalizedString(
                "football_shooting_finish_confirm_message",
                value: "确认结束本次训练并查看统计？",
                comment: ""
            ))
            return
        }
        quickFinishConfirmDeadline = nil
        finishTraining()
    }

    private func requestBack() {
        let now = Date()
        if exitConfirmDeadline.map({ now <= $0 }) != true {
            exitConfirmDeadline = now.addingTimeInterval(2)
            showToastMessage(NSLocalizedString("press_again_to_exit", value: "再按一次退出", comment: ""))
            return
        }

        exitConfirmDeadline = nil
        if !saveRecord(finished: gameFinished) { return }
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
                    scoringLocked: false
                ) else { return }
                // 自由模式的类别只能由场上记录者决定，显示端只提供固定模式加减。
                guard !mode.isFree else { return }
                let category = mode.currentCategory
                switch intent {
                case .addLeft: record(category: category, made: false)
                case .addRight: record(category: category, made: true)
                case .subtractLeft: undoTargeted(category: category, made: false)
                case .subtractRight: undoTargeted(category: category, made: true)
                case .undo: undoLastShot()
                case .exchangeSides, .requestSnapshot: break
                }
            }
        )
    }

    private func displaySnapshot() -> LocalScoreboardDisplayState {
        let currentCounts = counts
        let appearance = ScoreboardAppearanceSnapshot.current(
            styleID: ScoreboardStyleID(gameType: .footballShootingTraining)
        )

        let leftScore: Int
        let rightScore: Int
        if mode.isFree {
            leftScore = currentCounts.totalMiss
            rightScore = currentCounts.totalMade
        } else {
            leftScore = currentCounts.count(category: mode.currentCategory, made: false)
            rightScore = currentCounts.count(category: mode.currentCategory, made: true)
        }

        var compact = LocalScoreboardDisplayState(
            gameID: GameType.footballShootingTraining.canonicalScoreboardIdentifier,
            title: "",
            leftName: missLabel,
            rightName: madeLabel,
            leftScore: "\(leftScore)",
            rightScore: "\(rightScore)",
            themeID: appearance.theme.rawValue,
            fontID: appearance.font.rawValue,
            finished: gameFinished,
            revision: 0
        )

        var external = ScoreboardDisplayState.enriched(
            compact: compact,
            layoutKind: .footballShootingGrid,
            sportState: [
                FootballShootingSportState.mode: .string(mode.rawValue),
                FootballShootingSportState.penaltyMade: .integer(currentCounts.penaltyMade),
                FootballShootingSportState.penaltyMiss: .integer(currentCounts.penaltyMiss),
                FootballShootingSportState.freeKickMade: .integer(currentCounts.freeKickMade),
                FootballShootingSportState.freeKickMiss: .integer(currentCounts.freeKickMiss),
                FootballShootingSportState.insideMade: .integer(currentCounts.insideMade),
                FootballShootingSportState.insideMiss: .integer(currentCounts.insideMiss),
                FootballShootingSportState.outsideMade: .integer(currentCounts.outsideMade),
                FootballShootingSportState.outsideMiss: .integer(currentCounts.outsideMiss),
                FootballShootingSportState.resultScoreLevel: .string("score")
            ]
        )
        external.appearance = .init(snapshot: appearance)
        compact.externalState = external
        return compact
    }

    private var shareText: String {
        String(
            format: NSLocalizedString(
                "football_shooting_share",
                value: "射门训练：共 %1$d 次，进球 %2$d 个，进球率 %3$d%%",
                comment: ""
            ),
            counts.totalShots,
            counts.totalMade,
            counts.percentage
        )
    }

    // MARK: - Persistence

    @discardableResult
    private func saveRecord(finished: Bool) -> Bool {
        guard !leavingSession else { return true }
        let end = Date()
        let currentCounts = counts
        let isFinished = finished || gameFinished
        guard currentCounts.totalShots > 0 || !isFinished else { return false }
        if isFinished, finalizedRecordID != nil { return true }

        let snapshot = FootballShootingResumeState(
            mode: mode,
            shots: shots,
            finished: isFinished,
            earlierCounts: earlierCounts
        )
        let snapshotData: Data
        do {
            snapshotData = try JSONEncoder().encode(snapshot)
        } catch {
            ScoreboardPersistenceFailureReporter.report(
                error,
                context: "Failed to encode football shooting \(recordID)"
            )
            return false
        }

        var runningMiss = earlierCounts.totalMiss
        var runningMade = earlierCounts.totalMade
        let detailedActions = shots.map { shot -> DetailedScoreAction in
            if shot.made { runningMade += 1 } else { runningMiss += 1 }
            return DetailedScoreAction(
                type: .scoreChanged,
                epochMilliseconds: Int64(shot.timestamp.timeIntervalSince1970 * 1_000),
                team: shot.made ? .team2 : .team1,
                scores: [runningMiss, runningMade],
                scoreChange: 1,
                operationCode: FootballShootingTokens.shotToken(category: shot.category, made: shot.made)
            )
        } + (isFinished ? [DetailedScoreAction(
            type: .matchFinished,
            epochMilliseconds: Int64(end.timeIntervalSince1970 * 1_000),
            scores: [currentCounts.totalMiss, currentCounts.totalMade],
            operationCode: FootballShootingTokens.rateToken(currentCounts.percentage)
        )] : [])

        let actionLog = ["\(Int64(gameStartTime.timeIntervalSince1970 * 1_000))|\(FootballShootingTokens.startToken)"]
            + shots.map { shot in
                "\(Int64(shot.timestamp.timeIntervalSince1970 * 1_000))|\(FootballShootingTokens.shotToken(category: shot.category, made: shot.made))"
            }
            + (isFinished ? [
                "\(Int64(end.timeIntervalSince1970 * 1_000))|\(FootballShootingTokens.rateToken(currentCounts.percentage))"
            ] : [])

        let countsDictionary: [String: AnyCodable] = [
            "penaltyMade": .init(currentCounts.penaltyMade),
            "penaltyMiss": .init(currentCounts.penaltyMiss),
            "freeKickMade": .init(currentCounts.freeKickMade),
            "freeKickMiss": .init(currentCounts.freeKickMiss),
            "insideMade": .init(currentCounts.insideMade),
            "insideMiss": .init(currentCounts.insideMiss),
            "outsideMade": .init(currentCounts.outsideMade),
            "outsideMiss": .init(currentCounts.outsideMiss)
        ]
        let extraData: [String: AnyCodable] = [
            "type": .init(GameType.footballShootingTraining.rawValue),
            "gameMode": .init(mode.isFree ? "free" : (mode.fixedCategory?.rawValue ?? "penalty")),
            "footballShootingTrainingMode": .init(mode.isFree ? "mixed" : "fixed"),
            "footballShootingTrainingScoringMode": .init(mode.rawValue),
            "footballShootingTrainingCounts": .init(countsDictionary)
        ]

        let record = ScoreboardRecord(
            id: recordID,
            gameType: .footballShootingTraining,
            startTime: gameStartTime,
            endTime: end,
            duration: end.timeIntervalSince(gameStartTime),
            team1Name: missLabel,
            team2Name: madeLabel,
            team1FinalScore: currentCounts.totalMiss,
            team2FinalScore: currentCounts.totalMade,
            actions: actionLog,
            detailedActions: detailedActions,
            totalScoreChanges: currentCounts.totalShots,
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
            ScoreboardPersistenceFailureReporter.report(
                error,
                context: "Failed to save football shooting \(recordID)"
            )
            return false
        }
    }
}
