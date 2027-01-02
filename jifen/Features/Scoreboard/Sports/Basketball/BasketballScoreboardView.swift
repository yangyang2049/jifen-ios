import SwiftUI
import ScoreCore

enum BasketballMenuItemPolicy {
    static let autoBuzzerActionID = "basketballAutoBuzzer"

    @MainActor
    static func items(
        resetConfirming: Bool,
        exchangeConfirming: Bool,
        finishConfirming: Bool,
        autoBuzzerEnabled: Bool,
        finished: Bool,
        sharingActive: Bool? = nil
    ) -> [ScoreboardMenuItem] {
        ScoreboardMenuItemBuilder.defaultItems(
            showEndGame: true,
            showExchangeSide: false,
            showWhistle: false,
            resetConfirming: resetConfirming,
            finishConfirming: finishConfirming,
            scoringEnabled: true,
            extraItems: [
                ScoreboardMenuItem(
                    title: NSLocalizedString("menu_swap_sides", comment: "Exchange sides"),
                    action: ScoreboardMenuActionID.exchangeSide.rawValue,
                    group: .match,
                    icon: "arrow.left.arrow.right",
                    keepDialogOpen: true,
                    confirming: exchangeConfirming,
                    enabled: !finished
                ),
                ScoreboardMenuItem(
                    title: NSLocalizedString("basketball_auto_buzzer", value: "自动蜂鸣", comment: "Basketball auto buzzer toggle"),
                    action: autoBuzzerActionID,
                    group: .tools,
                    icon: autoBuzzerEnabled ? "bell.fill" : "bell.slash",
                    keepDialogOpen: true,
                    activeColor: autoBuzzerEnabled ? Theme.primary : nil
                )
            ],
            sharingActive: sharingActive
        )
    }
}

struct BasketballScoreboardView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scoreboardEditAboveMenu) private var editAboveMenu
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var onNavigationBack: (() -> Void)? = nil
    var initialSetup: SportsSetupResult? = nil
    var initialResumeSessionId: String? = nil
    var onSetupConsumed: (() -> Void)? = nil
    /// 协作计分房间：使用房间检查点驱动的 store，并收起会改共享状态的入口。
    var collaborative: CoScoringBasketballBridge? = nil

    @State private var store: BasketballSessionStore
    @State private var registersParticipantOwner: Bool
    @State private var appearance = ScoreboardAppearanceSnapshot.current()
    @State private var typographySession: ScoreboardTypographySession
    @State private var preferences = PreferencesManager.shared
    @State private var soundManager = SoundManager.shared
    @State private var autoBuzzerEnabled = PreferencesManager.shared.basketballAutoBuzzerEnabled
    @State private var showSignalButtonHints = false
    @State private var signalHintGeneration = 0
    @State private var showDisplaySettings = false
    @State private var styleEditorEntry = ScoreboardStyleEditorEntry()
    @State private var showMenu: Bool
    @State private var menuConfirm = ScoreboardMenuConfirmState()
    @State private var immersiveChrome = ScoreboardImmersiveChromeController()
    @State private var exitGuard = ScoreboardDoubleBackExitGuard()
    @State private var toastPresenter: ScoreboardToastPresenter
    @State private var showGameOverDialog = false
    @State private var showMatchEndDialog = false
    @State private var suppressExitSnapshot = false
    @State private var showFinishedRecordDetail = false
    @State private var editDraft: BasketballEditDraft?
    @State private var timeoutPlayPulseGeneration = 0
    @State private var isStartingNewMatch = false

    init(
        onNavigationBack: (() -> Void)? = nil,
        initialSetup: SportsSetupResult? = nil,
        initialResumeSessionId: String? = nil,
        onSetupConsumed: (() -> Void)? = nil,
        initialShowMenu: Bool = false,
        initialToastMessage: String? = nil,
        collaborative: CoScoringBasketballBridge? = nil
    ) {
        self.onNavigationBack = onNavigationBack
        self.initialSetup = initialSetup
        self.initialResumeSessionId = initialResumeSessionId
        self.onSetupConsumed = onSetupConsumed
        self.collaborative = collaborative
        _showMenu = State(initialValue: initialShowMenu)
        _toastPresenter = State(initialValue: ScoreboardToastPresenter(initialMessage: initialToastMessage))

        let initialStyleID: ScoreboardStyleID
        if let collaborative {
            _store = State(initialValue: collaborative.store)
            _registersParticipantOwner = State(initialValue: false)
            _showGameOverDialog = State(initialValue: false)
            initialStyleID = ScoreboardStyleID(gameType: collaborative.gameType == "three_basketball" ? .threeBasketball : .basketball)
        } else if let initialResumeSessionId,
           let sessionId = UUID(uuidString: initialResumeSessionId),
           let restoredStore = BasketballSessionStore(restoring: sessionId) {
            _store = State(initialValue: restoredStore)
            _registersParticipantOwner = State(initialValue: false)
            _showGameOverDialog = State(initialValue: restoredStore.state.finished)
            initialStyleID = ScoreboardStyleID(gameType: restoredStore.state.gameMode.appGameType)
        } else {
            let gameMode: BasketballGameMode = initialSetup?.basketballMode == "three_x_three" ? .threeXThree : .fiveVFive
            let defaults = DefaultParticipantNames.resolve(for: gameMode.appGameType)
            let leftName = resolvedScoreboardSetupName(
                initialSetup?.team1Name,
                fallback: defaults.left
            )
            let rightName = resolvedScoreboardSetupName(
                initialSetup?.team2Name,
                fallback: defaults.right
            )
            let ruleSet: BasketballRuleSet = BasketballRuleSet(rawValue: initialSetup?.basketballRuleSet ?? "fiba") ?? .fiba
            _store = State(initialValue: BasketballSessionStore(
                leftName: leftName,
                rightName: rightName,
                gameMode: gameMode,
                ruleSet: ruleSet,
                periodDurationSeconds: initialSetup?.basketballPeriodSeconds,
                overtimeDurationSeconds: initialSetup?.basketballOvertimeSeconds
            ))
            _registersParticipantOwner = State(initialValue: true)
            initialStyleID = ScoreboardStyleID(gameType: gameMode.appGameType)
        }
        _typographySession = State(initialValue: ScoreboardTypographySession(styleID: initialStyleID))
    }

    private var isEditMode: Bool { editDraft != nil }

    var body: some View {
        ZStack {
            GeometryReader { proxy in
                let status = BasketballPanelStatus(store.state)
                let layout = BasketballBoardLayout(
                    viewport: proxy.size,
                    safeArea: proxy.safeAreaInsets,
                    windowInsets: ScoreboardLayoutMetrics.activeWindowSafeAreaInsets,
                    scoreButtonCount: status.points.count,
                    isLargeScreen: Theme.usesPadLayout
                )
                HStack(spacing: 0) {
                    basketballSidePanel(.left, status: status, layout: layout)
                        .frame(width: layout.panelSize.width)
                    Group {
                        if isEditMode || showDisplaySettings {
                            Color.black
                        } else {
                            BasketballCenterPanel(
                                store: store,
                                typography: typographyPreference,
                                timeoutPlayPulseGeneration: timeoutPlayPulseGeneration
                            )
                        }
                    }
                    .frame(width: layout.centerWidth)
                    basketballSidePanel(.right, status: status, layout: layout)
                        .frame(width: layout.panelSize.width)
                }
                .background(Color.black)
            }

            if shouldShowChrome {
                chromeOverlay
                    .scoreboardEntryControls()
            }

            if appearance.immersiveMode && !immersiveChrome.chromeVisible && !isEditMode {
                ImmersiveCornerRevealZones(onReveal: revealImmersiveChrome)
            }

            if showGameOverDialog {
                GameOverDialog(
                    winnerName: finishedWinnerName,
                    gameType: appGameType,
                    leftName: store.state.leftName,
                    rightName: store.state.rightName,
                    leftScore: store.state.leftScore,
                    rightScore: store.state.rightScore,
                    newGameDisabled: isStartingNewMatch,
                    endedEarly: store.earlyFinishRequested,
                    shareRecordId: store.sessionId.uuidString,
                    onNewGame: {
                        startNewMatch()
                    },
                    onRecords: {
                        store.persistSnapshot { success in
                            guard success else { return }
                            showFinishedRecordDetail = true
                        }
                    },
                    onShare: {
                        shareFinishedMatch()
                    },
                    onExit: {
                        store.persistSnapshot { success in
                            guard success else { return }
                            back()
                        }
                    }
                )
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showGameOverDialog)
        .matchEndDialog(
            isPresented: $showMatchEndDialog,
            kind: matchEndLinkedLocked ? .referee : MatchEndSession.kind(for: appGameType),
            hasProgress: store.hasMatchProgress,
            canPause: !matchEndLinkedLocked,
            canDiscard: !matchEndLinkedLocked,
            message: matchEndLinkedLocked ? NSLocalizedString("match_end_linked", comment: "") : nil,
            onChoice: handleMatchEndChoice
        )
        .ignoresSafeArea()
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .lockOrientation(.landscape)
        .simultaneousGesture(TapGesture().onEnded { revealImmersiveChrome() })
        .onLongPressGesture(minimumDuration: 0.55) {
            guard !isEditMode, !styleEditorEntry.isEditing else { return }
            dismissSignalButtonHints()
            VibrationManager.shared.vibrateMedium()
            showMenu = true
            revealImmersiveChrome()
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 50)
                .onEnded { value in
                    guard !isEditMode, !styleEditorEntry.isEditing,
                          !store.state.finished,
                          value.translation.width < -50,
                          abs(value.translation.width) > abs(value.translation.height) else { return }
                    undo()
                }
        )
        .registerParticipantSetupOnAppear(recordID: store.sessionId.uuidString, selections: registersParticipantOwner ? [:] : nil)
        .keepsScreenAwake(appearance.keepScreenOn)
        .onAppear {
            onSetupConsumed?()
            typographySession.switchStyleID(ScoreboardStyleID(gameType: appGameType))
            store.startClock()
            appearance = .current(styleID: typographySession.styleID)
            autoBuzzerEnabled = preferences.basketballAutoBuzzerEnabled
            registerScoreboardSync()
            revealImmersiveChrome()
            presentSignalButtonHints()
            if store.state.finished {
                showGameOverDialog = true
            }
        }
        .task(id: signalHintGeneration) {
            guard showSignalButtonHints else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.35)) {
                showSignalButtonHints = false
            }
        }
        .scoreboardRecordDetailCover(
            isPresented: $showFinishedRecordDetail,
            recordID: store.sessionId.uuidString
        )
        .onChange(of: store.mainClockExpirationCount) { previous, current in
            guard current > previous, autoBuzzerEnabled else { return }
            soundManager.playSound("buzzer") { result in
                if result == .started { VibrationManager.shared.vibrateHeavy() }
            }
        }
        .onChange(of: store.state) { previous, state in
            var priorSnapshot = previous
            priorSnapshot.gameTimeElapsedMs = state.gameTimeElapsedMs
            priorSnapshot.shotTimeElapsedMs = state.shotTimeElapsedMs
            if priorSnapshot != state {
                LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            }
            // 进攻时限到点：对齐安卓/鸿蒙——上一拍仍在走、剩余秒数从 >0 落到 0 且未进入节次/完赛，
            // 触发重震动并播放进攻时限专属音效；提示徽标由 shotClockExpired 驱动。
            let shotReachedZero = store.basketballClockStarted
                && previous.shotRunning && previous.shotTimeSeconds > 0
                && state.shotTimeSeconds == 0 && !state.periodEnded && !state.finished
            if shotReachedZero {
                VibrationManager.shared.vibrateHeavy()
                soundManager.playSound("basketball_shot_clock")
            }
            if state.finished {
                showGameOverDialog = true
            }
        }
        .onChange(of: showMenu) { _, visible in
            if visible { dismissSignalButtonHints() }
        }
        .onChange(of: styleEditorEntry.isEditing) { _, editing in
            if editing { dismissSignalButtonHints() }
        }
        .onChange(of: store.state.timeoutRemainingSeconds) { previous, remaining in
            guard store.state.timeoutActiveSide != nil, previous > 0, remaining == 0 else { return }
            VibrationManager.shared.vibrateHeavy()
            toastPresenter.show(NSLocalizedString(
                "basketball_timeout_timeup",
                value: "暂停时间到，点中央播放键恢复比赛",
                comment: "Basketball timeout finished"
            ))
        }
        .onChange(of: preferences.scoreboardRevision) { _, _ in
            appearance = .current(styleID: typographySession.styleID)
            autoBuzzerEnabled = preferences.basketballAutoBuzzerEnabled
            revealImmersiveChrome()
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onChange(of: typographySession.effectivePreference) { _, _ in
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.startClock()
            } else {
                store.stopClock()
                if !suppressExitSnapshot {
                    store.persistSnapshot()
                }
            }
        }
        .onDisappear {
            soundManager.stopIfPlaying(["whistle", "buzzer", "basketball_shot_clock"])
            LocalScoreboardSyncCoordinator.shared.unregisterHost()
            store.stopClock()
            if !suppressExitSnapshot {
                store.persistSnapshot()
            }
        }
        .overlay {
            MenuDialog(
                isVisible: showMenu,
                onClose: {
                    menuConfirm.clear()
                    showMenu = false
                },
                onMenuItemClick: handleMenuAction,
                showEndGame: true,
                resetConfirming: menuConfirm.resetConfirming,
                items: basketballMenuItems,
                analyticsGameType: appGameType
            )
        }
        // Keep above MenuDialog so the side panel is not covered.
        .scoreboardDisplaySettingsOverlay(
            isPresented: $showDisplaySettings,
            session: typographySession,
            metrics: ScoreboardTypographyProfile.basketball.adjustableMetrics
        )
        .scoreboardStyleEditorEntry(
            styleEditorEntry,
            typographySession: typographySession,
            onEditingChange: { _ in revealImmersiveChrome() }
        )
        .overlay {
            if let message = toastPresenter.message {
                ToastView(message: message)
                    .allowsHitTesting(false)
            }
        }
        .scoreboardRoomInvitation(
            enabled: collaborative == nil && !store.state.finished,
            capture: { .basketball(store) },
            onLeaveBoard: onNavigationBack
        )
    }

    private var basketballMenuItems: [ScoreboardMenuItem] {
        let items = BasketballMenuItemPolicy.items(
            resetConfirming: menuConfirm.resetConfirming,
            exchangeConfirming: menuConfirm.exchangeConfirming,
            finishConfirming: menuConfirm.finishConfirming,
            autoBuzzerEnabled: autoBuzzerEnabled,
            finished: store.state.finished
        )
        guard collaborative != nil else { return items }
        // 协同期间收起撤销、清零、换边、改名、结算等会改共享状态的入口。
        let blocked: Set<String> = [
            "undo", "reset", "endGame",
            ScoreboardMenuActionID.exchangeSide.rawValue
        ]
        return items.filter { !blocked.contains($0.action) }
    }

    @ViewBuilder
    private var chromeOverlay: some View {
        if isEditMode {
            ScoreboardEditDoneButton {
                VibrationManager.shared.vibrateLight()
                commitBasketballEdits()
                revealImmersiveChrome()
            }
            .disabled(store.state.finished || store.state.timeoutActiveSide != nil || collaborative != nil)
            .opacity(store.state.finished || store.state.timeoutActiveSide != nil ? 0.45 : 1)
            .opacity(collaborative != nil ? 0 : 1)
        } else {
            VStack(spacing: editAboveMenu ? 0 : nil) {
                if editAboveMenu { Spacer() }
                HStack {
                    Spacer()
                    chromeButton(systemName: "pencil") {
                        VibrationManager.shared.vibrateLight()
                        beginBasketballEdit()
                    }
                    .accessibilityLabel(NSLocalizedString("edit", value: "编辑", comment: ""))
                    .disabled(store.state.finished || store.state.timeoutActiveSide != nil || collaborative != nil)
                    .opacity(store.state.finished || store.state.timeoutActiveSide != nil ? 0.45 : 1)
                    .opacity(collaborative != nil ? 0 : 1)
                    .padding(.trailing, ScoreboardConstants.buttonPadding)
                    .padding(.bottom, editAboveMenu ? ScoreboardConstants.buttonSpacing : 0)
                    .padding(.top, editAboveMenu ? 0 : ScoreboardConstants.buttonPadding)
                }
                if !editAboveMenu { Spacer() }
                HStack {
                    chromeButton(systemName: "chevron.left", action: requestBack)
                        .padding(.leading, ScoreboardConstants.buttonPadding)
                        .padding(.bottom, ScoreboardConstants.buttonPadding)
                    Spacer()
                    chromeButton(systemName: "line.3.horizontal") {
                        VibrationManager.shared.vibrateMedium()
                        showMenu = true
                    }
                    .padding(.trailing, ScoreboardConstants.buttonPadding)
                    .padding(.bottom, ScoreboardConstants.buttonPadding)
                }
            }
        }
    }

    private func chromeButton(systemName: String, action: @escaping () -> Void) -> some View {
        ScoreboardChromeButton(systemName: systemName, chrome: appearance.palette.chrome) {
            action()
            revealImmersiveChrome()
        }
    }

    @ViewBuilder
    private func basketballSidePanel(
        _ screenSide: MatchSide,
        status: BasketballPanelStatus,
        layout: BasketballBoardLayout
    ) -> some View {
        let isScreenLeft = screenSide == .left
        let team = store.state.team(onScreen: screenSide)
        let profile = appearance.styleProfileV2
        let color = Color(hex: profile.slotBackgroundHex(team.styleSlot))
        let controlColor = Color(hex: profile.resolvedAutoTextHex(forSlot: team.styleSlot))

        if let editDraft {
            @Bindable var draft = editDraft
            BasketballEditTeamPanel(
                team: isScreenLeft ? $draft.left : $draft.right,
                color: color,
                controlColor: controlColor,
                typography: typographyPreference,
                layout: layout,
                screenSide: screenSide,
                timeoutLimit: BasketballMatchEngine.maximumTimeouts(store.state)
            )
        } else {
            let logicalSide = team.logicalSide
            let signalSoundName = isScreenLeft ? "buzzer" : "whistle"
            BasketballTeamPanel(
                team: team,
                status: status,
                color: color,
                controlColor: controlColor,
                appearance: appearance,
                isLeftSide: isScreenLeft,
                typography: typographyPreference,
                panelSize: layout.panelSize,
                layout: layout.teamPanel,
                showSignalButton: !styleEditorEntry.isEditing,
                isSignalPlaying: soundManager.activeSoundName == signalSoundName,
                showSignalHint: showSignalButtonHints && !styleEditorEntry.isEditing && !showMenu && !store.state.finished,
                onScore: { points in
                    if points >= 3 {
                        VibrationManager.shared.vibrateMedium()
                    } else {
                        VibrationManager.shared.vibrateLight()
                    }
                    store.send(.addPoints(side: logicalSide, points: points))
                },
                onFoul: {
                    VibrationManager.shared.vibrateMedium()
                    store.addFoul(logicalSide)
                },
                onRemoveFoul: {
                    guard team.fouls > 0 else { return }
                    VibrationManager.shared.vibrateLight()
                    store.send(.removeFoul(side: logicalSide))
                },
                onTimeout: {
                    VibrationManager.shared.vibrateMedium()
                    store.send(.useTimeout(side: logicalSide))
                },
                onRestoreTimeout: { store.send(.adjustTimeout(side: logicalSide, delta: 1)) },
                onTimeoutResumeHint: {
                    timeoutPlayPulseGeneration += 1
                    VibrationManager.shared.vibrateLight()
                    toastPresenter.show(NSLocalizedString(
                        "basketball_timeout_resume_hint",
                        value: "点中央播放键恢复比赛",
                        comment: "Basketball timeout resume hint"
                    ))
                },
                onSignalTap: {
                    triggerSignalSound(signalSoundName)
                }
            )
        }
    }

    private func beginBasketballEdit() {
        guard !store.state.finished, store.state.timeoutActiveSide == nil else { return }
        dismissSignalButtonHints()
        if store.state.gameRunning {
            store.send(.setClockRunning(false), recordsUndo: false)
        }
        guard !store.state.finished else { return }
        showMenu = false
        editDraft = BasketballEditDraft(store.state)
        revealImmersiveChrome()
    }

    private func commitBasketballEdits() {
        guard let editDraft else { return }
        do {
            let corrections = try editDraft.corrections(to: store.state)
            for intent in corrections { store.send(intent) }
        } catch {
            toastPresenter.show(NSLocalizedString(
                "basketball_edit_two_winners", value: "双方不能同时达到胜分，请修改比分", comment: ""
            ))
            return
        }
        self.editDraft = nil
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        revealImmersiveChrome()
    }

    private var appGameType: GameType { store.state.gameMode.appGameType }

    private var typographyPreference: ScoreboardTypographyPreference {
        typographySession.effectivePreference
    }

    private var isImmersiveBlocked: Bool {
        isEditMode || showDisplaySettings || showMenu || styleEditorEntry.isEditing
    }

    private var shouldShowChrome: Bool {
        immersiveChrome.shouldShowChrome(
            immersiveMode: appearance.immersiveMode,
            blocked: isEditMode || showDisplaySettings || showMenu,
            hiddenByStyleEditor: styleEditorEntry.isEditing
        )
    }

    private func revealImmersiveChrome() {
        immersiveChrome.reveal(
            immersiveMode: appearance.immersiveMode,
            blocked: isImmersiveBlocked,
            exitDeadline: exitGuard.deadline
        ) {
            !appearance.immersiveMode || isImmersiveBlocked || exitGuard.isArmed()
        }
    }

    private func undo() {
        store.undo { success in
            if success { VibrationManager.shared.vibrateMedium() }
            toastPresenter.show(
                success
                    ? NSLocalizedString("undone", value: "已撤销", comment: "Undo done")
                    : NSLocalizedString("no_undo_available", value: "没有可撤销的操作", comment: "")
            )
        }
    }

    private func handleMenuAction(_ action: String) {
        menuConfirm.prepareForMenuTap(action)
        switch action {
        case "undo":
            undo()
        case ScoreboardMenuActionID.exchangeSide.rawValue:
            if menuConfirm.armOrConfirm(.exchangeSide) {
                store.send(.exchangeSides)
            } else {
                toastPresenter.show(ScoreboardMenuConfirmAction.exchangeSide.localizedToast)
            }
        case "reset":
            if menuConfirm.armOrConfirm(.reset) {
                showGameOverDialog = false
                store.send(.reset)
                toastPresenter.show(NSLocalizedString("has_been_reset", value: "已重置", comment: ""))
                showMenu = false
            } else {
                toastPresenter.show(ScoreboardMenuConfirmAction.reset.localizedToast)
            }
        case "endGame":
            showMenu = false
            showMatchEndDialog = true
        case "displaySettings":
            showMenu = false
            if isEditMode {
                commitBasketballEdits()
                guard !isEditMode else { return }
            }
            if !styleEditorEntry.handleDisplaySettings(styleID: typographySession.styleID, typographySession: typographySession) {
                showDisplaySettings = true
            }
        case BasketballMenuItemPolicy.autoBuzzerActionID:
            autoBuzzerEnabled.toggle()
            preferences.basketballAutoBuzzerEnabled = autoBuzzerEnabled
            toastPresenter.show(
                autoBuzzerEnabled
                    ? NSLocalizedString("basketball_auto_buzzer_on", value: "自动蜂鸣已开启（主计时到 00:00 响一次）", comment: "Basketball auto buzzer enabled")
                    : NSLocalizedString("basketball_auto_buzzer_off", value: "自动蜂鸣已关闭", comment: "Basketball auto buzzer disabled")
            )
        default:
            break
        }
    }

    private func triggerSignalSound(_ soundName: String) {
        dismissSignalButtonHints()
        if soundName == "whistle",
           store.state.gameRunning || store.state.shotRunning {
            store.send(.setClockRunning(false), recordsUndo: false)
        }
        soundManager.toggleSound(soundName) { result in
            if result == .started && soundName == "buzzer" {
                VibrationManager.shared.vibrateHeavy()
            } else {
                VibrationManager.shared.vibrateLight()
            }
            if result == .disabledBySettings {
                toastPresenter.show(NSLocalizedString(
                    "scoreboard_sound_disabled_hint",
                    value: "音效已关闭，请在设置中开启",
                    comment: "Sound effects disabled hint"
                ))
            }
        }
    }

    private func presentSignalButtonHints() {
        guard !isEditMode, !styleEditorEntry.isEditing, !store.state.finished else { return }
        showSignalButtonHints = true
        signalHintGeneration &+= 1
    }

    private func dismissSignalButtonHints() {
        guard showSignalButtonHints else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
            showSignalButtonHints = false
        }
    }

    private func registerScoreboardSync() {
        LocalScoreboardSyncCoordinator.shared.registerHost(
            snapshot: {
                store.state.basketballDisplaySnapshot(
                    clockStarted: store.basketballClockStarted,
                    appearance: appearance,
                    typography: typographyPreference
                )
            },
            handleIntent: { intent in
                guard LocalScoreboardMutationPolicy.allowsMutation(
                    isEditing: isEditMode || styleEditorEntry.isEditing,
                    finished: store.state.finished,
                    scoringLocked: false
                ) else { return }
                switch intent {
                case .addLeft: store.send(.addPoints(side: store.teamScreenLayout.engineSide(onScreen: .left), points: 1))
                case .addRight: store.send(.addPoints(side: store.teamScreenLayout.engineSide(onScreen: .right), points: 1))
                case .subtractLeft, .subtractRight, .undo: store.undo()
                case .exchangeSides: store.send(.exchangeSides)
                case .requestSnapshot: break
                }
            }
        )
    }

    private func requestBack() {
        if collaborative != nil {
            onNavigationBack?()
            return
        }
        if !exitGuard.armOrConfirm() {
            toastPresenter.show(ScoreboardDoubleBackExitGuard.localizedPrompt)
            VibrationManager.shared.vibrateHeavy()
            revealImmersiveChrome()
            return
        }
        back()
    }

    // MARK: - 统一结束比赛弹窗

    private var matchEndLinkedLocked: Bool {
        collaborative != nil || store.collaborativeMode
    }

    private func handleMatchEndChoice(_ choice: MatchEndChoice) {
        switch choice {
        case .save:
            if matchEndLinkedLocked {
                store.clearEarlyFinishRequest()
            } else {
                store.requestEarlyFinish()
            }
            store.send(.finish)
            showGameOverDialog = true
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
        showMenu = false
        store.persistSnapshot { success in
            guard success else { return }
            Task { @MainActor in
                do {
                    try await MatchEndSession.pause(sessionID: store.sessionId)
                    suppressExitSnapshot = true
                    back()
                } catch {
                    toastPresenter.show(UserFacingError.message(for: error))
                }
            }
        }
    }

    /// 结束并丢弃：停止快照写回并清除草稿，不生成正式记录。
    private func discardMatchAndExit() {
        showMenu = false
        suppressExitSnapshot = true
        Task { @MainActor in
            await store.prepareForDiscard()
            do {
                try await MatchEndSession.discard(sessionID: store.sessionId)
            } catch {
                suppressExitSnapshot = false
                store.cancelDiscardPreparation()
                toastPresenter.show(UserFacingError.message(for: error))
                return
            }
            performScoreboardExit(
                onNavigationBack: onNavigationBack,
                dismiss: dismiss
            )
        }
    }

    private func back() {
        store.flush {
            performScoreboardExit(
                onNavigationBack: onNavigationBack,
                dismiss: dismiss
            )
        }
    }

    private var finishedWinnerName: String {
        guard store.state.finished else { return "" }
        if store.state.leftScore == store.state.rightScore { return "" }
        return store.state.leftScore > store.state.rightScore ? store.state.leftName : store.state.rightName
    }

    private func shareFinishedMatch() {
        let text = "\(store.state.leftName) \(store.state.leftScore) - \(store.state.rightScore) \(store.state.rightName)"
        ScoreboardShareSupport.present(text: text)
    }

    private func startNewMatch() {
        guard !isStartingNewMatch else { return }
        isStartingNewMatch = true
        let finishedStore = store
        finishedStore.stopClock()
        finishedStore.persistSnapshot { success in
            guard success else {
                isStartingNewMatch = false
                store.startClock()
                return
            }
            let freshStore = finishedStore.makeFreshMatchStore()
            freshStore.persistSnapshot { freshSaved in
                isStartingNewMatch = false
                guard freshSaved else {
                    store.startClock()
                    return
                }
                try? ParticipantIdentityStore.shared.registerRecord(freshStore.sessionId.uuidString)
                store = freshStore
                editDraft = nil
                showMenu = false
                menuConfirm.clear()
                showGameOverDialog = false
                store.startClock()
                presentSignalButtonHints()
                LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            }
        }
    }
}

struct BasketballScoreboardView_Previews: PreviewProvider {
    static var previews: some View {
        BasketballScoreboardView()
            .previewInterfaceOrientation(.landscapeLeft)
    }
}
