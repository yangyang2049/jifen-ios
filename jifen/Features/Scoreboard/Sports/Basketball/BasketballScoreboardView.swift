import SwiftUI
import ScoreCore
import UIKit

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
    @State private var chromeVisible = true
    @State private var immersiveGeneration = 0
    @State private var exitConfirmDeadline: Date?
    @State private var showToast: Bool
    @State private var toastMessage: String
    @State private var showGameOverDialog = false
    @State private var showMatchEndDialog = false
    @State private var suppressExitSnapshot = false
    @State private var showFinishedRecordDetail = false
    @State private var isEditMode = false
    @State private var timeoutPlayPulseGeneration = 0
    @State private var editLeftName = ""
    @State private var editRightName = ""
    @State private var editLeftScore = 0
    @State private var editRightScore = 0
    @State private var editLeftFouls = 0
    @State private var editRightFouls = 0
    @State private var editLeftTimeouts = 0
    @State private var editRightTimeouts = 0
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
        _showToast = State(initialValue: initialToastMessage != nil)
        _toastMessage = State(initialValue: initialToastMessage ?? "")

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
            initialStyleID = ScoreboardStyleID(gameType: restoredStore.state.gameMode == .threeXThree ? .threeBasketball : .basketball)
        } else {
            let gameMode: BasketballGameMode = initialSetup?.basketballMode == "three_x_three" ? .threeXThree : .fiveVFive
            let defaults = DefaultParticipantNames.resolve(
                for: gameMode == .threeXThree ? .threeBasketball : .basketball
            )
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
            initialStyleID = ScoreboardStyleID(gameType: gameMode == .threeXThree ? .threeBasketball : .basketball)
        }
        _typographySession = State(initialValue: ScoreboardTypographySession(styleID: initialStyleID))
    }

    /// The scoreboard fills the physical display with `ignoresSafeArea()`, so
    /// `GeometryProxy.safeAreaInsets` can transiently report zero in landscape.
    /// Keep a key-window fallback for the Dynamic Island / sensor-housing edge.
    private var activeWindowSafeAreaInsets: UIEdgeInsets {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first
        return scene?.windows.first(where: \.isKeyWindow)?.safeAreaInsets
            ?? scene?.windows.first?.safeAreaInsets
            ?? .zero
    }

    var body: some View {
        ZStack {
            GeometryReader { proxy in
                // During rotation SwiftUI may briefly report a width below the
                // fixed center-column target. Clamp every child width so that
                // the transitional layout never receives a negative frame.
                let availableW = max(0, proxy.size.width)
                let centerW = min(
                    availableW,
                    ScoreboardLayoutMetrics.basketballCenterWidth(screenWidth: availableW)
                )
                let sideW = max(0, (availableW - centerW) / 2)
                let sideSize = CGSize(width: sideW, height: proxy.size.height)
                let scoreButtonsInRow = ScoreboardLayoutMetrics.basketballUsesScoreButtonRow(viewport: proxy.size)
                let scoreButtonCount = BasketballMatchEngine.scoringButtons(store.state).count
                let windowInsets = activeWindowSafeAreaInsets
                let leadingSafeInset = max(proxy.safeAreaInsets.leading, windowInsets.left)
                let trailingSafeInset = max(proxy.safeAreaInsets.trailing, windowInsets.right)
                let horizontalSafeInset = max(leadingSafeInset, trailingSafeInset)
                let bottomSafeInset = max(proxy.safeAreaInsets.bottom, windowInsets.bottom)
                let leftLayout = ScoreboardLayoutMetrics.basketballTeamPanelLayout(
                    panelSize: sideSize,
                    outerSafeAreaInset: horizontalSafeInset,
                    isLargeScreen: Theme.usesPadLayout,
                    scoreButtonsInRow: scoreButtonsInRow,
                    scoreButtonCount: scoreButtonCount
                )
                let rightLayout = ScoreboardLayoutMetrics.basketballTeamPanelLayout(
                    panelSize: sideSize,
                    outerSafeAreaInset: horizontalSafeInset,
                    isLargeScreen: Theme.usesPadLayout,
                    scoreButtonsInRow: scoreButtonsInRow,
                    scoreButtonCount: scoreButtonCount
                )
                // Share the text widths so the name's one-sided camera inset
                // cannot give the two teams different font sizes.
                let scoreContentWidth = min(leftLayout.scoreContentWidth, rightLayout.scoreContentWidth)
                let nameContentWidth = min(leftLayout.nameContentWidth, rightLayout.nameContentWidth)
                HStack(spacing: 0) {
                    basketballSidePanel(
                        screenSide: .left,
                        panelSize: sideSize,
                        layout: leftLayout,
                        scoreContentWidth: scoreContentWidth,
                        nameContentWidth: nameContentWidth,
                        horizontalSafeInset: horizontalSafeInset,
                        bottomSafeInset: bottomSafeInset
                    )
                    .frame(width: sideW)

                    Group {
                        if isEditMode || showDisplaySettings {
                            Color.black
                        } else {
                            BasketballCenterPanel(
                                state: store.state,
                                clockStarted: store.basketballClockStarted,
                                typography: typographyPreference,
                                timeoutPlayPulseGeneration: timeoutPlayPulseGeneration,
                                onToggleClock: {
                                    VibrationManager.shared.vibrateMedium()
                                    if store.state.timeoutActiveSide != nil {
                                        store.send(.endTimeout, recordsUndo: false)
                                    } else {
                                        store.send(.setClockRunning(!store.state.gameRunning))
                                    }
                                },
                                onResetGameClock: {
                                    VibrationManager.shared.vibrateMedium()
                                    store.send(.resetGameClock)
                                },
                                onResetShotClock: {
                                    VibrationManager.shared.vibrateLight()
                                    store.send(.resetShotClock(seconds: $0))
                                },
                                onAdvancePeriod: {
                                    VibrationManager.shared.vibrateMedium()
                                    store.send(.advanceToNextPeriod)
                                },
                                onEnterOvertime: {
                                    VibrationManager.shared.vibrateMedium()
                                    store.send(.enterOvertime)
                                },
                                onSelectPeriod: {
                                    VibrationManager.shared.vibrateSelection()
                                    store.send(.selectPeriod($0))
                                }
                            )
                        }
                    }
                    .frame(width: centerW)

                    basketballSidePanel(
                        screenSide: .right,
                        panelSize: sideSize,
                        layout: rightLayout,
                        scoreContentWidth: scoreContentWidth,
                        nameContentWidth: nameContentWidth,
                        horizontalSafeInset: horizontalSafeInset,
                        bottomSafeInset: bottomSafeInset
                    )
                    .frame(width: sideW)
                }
                .background(Color.black)
            }

            if shouldShowChrome {
                chromeOverlay
            }

            if appearance.immersiveMode && !chromeVisible && !isEditMode {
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
                    store.undo { success in
                        if success { VibrationManager.shared.vibrateMedium() }
                        showToastMessage(
                            success
                                ? NSLocalizedString("undone", value: "已撤销", comment: "Undo done")
                                : NSLocalizedString("no_undo_available", value: "没有可撤销的操作", comment: "")
                        )
                    }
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
        .fullScreenCover(isPresented: $showFinishedRecordDetail) {
            NavigationStack {
                ScoreboardRecordDetailPage(recordId: store.sessionId.uuidString)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            ModalCloseButton { showFinishedRecordDetail = false }
                        }
                    }
            }
        }
        .onChange(of: store.mainClockExpirationCount) { previous, current in
            guard current > previous, autoBuzzerEnabled else { return }
            if soundManager.playSound("buzzer") == .started {
                VibrationManager.shared.vibrateHeavy()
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
            showToastMessage(NSLocalizedString(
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
        .onDisappear {
            soundManager.stopIfPlaying(["whistle", "buzzer"])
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
                analyticsGameType: store.state.gameMode == .threeXThree ? .threeBasketball : .basketball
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
            if showToast {
                ToastView(message: toastMessage)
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

    private var chromeOverlay: some View {
        VStack(spacing: editAboveMenu ? 0 : nil) {
            if editAboveMenu { Spacer() }
            HStack {
                Spacer()
                chromeButton(systemName: isEditMode ? "checkmark" : "pencil") {
                    VibrationManager.shared.vibrateLight()
                    if isEditMode {
                        commitBasketballEdits()
                    } else {
                        beginBasketballEdit()
                    }
                }
                .accessibilityLabel(isEditMode ? NSLocalizedString("done", value: "完成", comment: "") : NSLocalizedString("edit", value: "编辑", comment: ""))
                .disabled(store.state.finished || store.state.timeoutActiveSide != nil || collaborative != nil)
                .opacity(store.state.finished || store.state.timeoutActiveSide != nil ? 0.45 : 1)
                .opacity(collaborative != nil ? 0 : 1)
                .padding(.trailing, ScoreboardConstants.buttonPadding)
                .padding(.bottom, editAboveMenu ? ScoreboardConstants.buttonSpacing : 0)
                .padding(.top, editAboveMenu ? 0 : ScoreboardConstants.buttonPadding)
            }
            if !editAboveMenu { Spacer() }
            if !isEditMode {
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
            } else if editAboveMenu {
                Color.clear
                    .frame(height: ScoreboardConstants.buttonSize + ScoreboardConstants.buttonPadding)
                    .allowsHitTesting(false)
            }
        }
        .allowsHitTesting(true)
    }

    private func chromeButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: {
            action()
            revealImmersiveChrome()
        }) {
            Image(systemName: systemName)
                .font(.system(size: ScoreboardConstants.buttonIconSize))
                .foregroundColor((systemName == "checkmark" ? Theme.textOnPrimary : Color.white))
                .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                .background(Circle().fill(systemName == "checkmark" ? Theme.primary : appearance.palette.chrome))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(basketballChromeAccessibilityIdentifier(systemName))
        .modifier(ScoreboardBackButtonAccessibility(isBack: systemName == "chevron.left"))
    }

    private func basketballChromeAccessibilityIdentifier(_ systemName: String) -> String {
        switch systemName {
        case "line.3.horizontal": "scoreboard_menu_button"
        case "pencil", "checkmark": "scoreboard_edit_button"
        default: ScoreboardConstants.backButtonAccessibilityID
        }
    }

    @ViewBuilder
    private func basketballSidePanel(
        screenSide: MatchSide,
        panelSize: CGSize,
        layout: BasketballTeamPanelLayoutMetrics,
        scoreContentWidth: CGFloat,
        nameContentWidth: CGFloat,
        horizontalSafeInset: CGFloat,
        bottomSafeInset: CGFloat
    ) -> some View {
        let isScreenLeft = screenSide == .left
        let slot: ScoreboardStyleSlotKeyV2 = logicalSide(forScreen: screenSide) == .left ? .sideLeft : .sideRight
        let color = Color(hex: appearance.styleProfileV2.slotBackgroundHex(slot))
        // 面板底色跟随用户样式后，编辑态控件不能写死白字：浅色面板上白字不可读。
        // 复用面板文字色策略（== 安卓 resolvedAutoTextColor），默认主题仍是固定白字。
        let controlColor = Color(hex: appearance.styleProfileV2.resolvedAutoTextHex(forSlot: slot))

        if isEditMode {
            BasketballEditTeamPanel(
                name: isScreenLeft ? $editLeftName : $editRightName,
                score: isScreenLeft ? $editLeftScore : $editRightScore,
                fouls: isScreenLeft ? $editLeftFouls : $editRightFouls,
                timeouts: isScreenLeft ? $editLeftTimeouts : $editRightTimeouts,
                color: color,
                controlColor: controlColor,
                typography: typographyPreference,
                panelSize: panelSize,
                isLeftSide: isScreenLeft,
                outerSafeAreaInset: horizontalSafeInset,
                bottomSafeAreaInset: bottomSafeInset
            )
        } else {
            let logicalSide = logicalSide(forScreen: screenSide)
            let signalSoundName = isScreenLeft ? "buzzer" : "whistle"
            BasketballTeamPanel(
                name: displayName(for: screenSide),
                score: displayScore(for: screenSide),
                fouls: displayFouls(for: screenSide),
                timeouts: displayTimeouts(for: screenSide),
                foulDisplayLimit: BasketballMatchEngine.foulDisplayLimit(store.state),
                bonusThreshold: BasketballMatchEngine.bonusThreshold(store.state),
                doubleBonusThreshold: BasketballMatchEngine.doubleBonusThreshold(store.state),
                color: color,
                appearance: appearance,
                styleSlot: slot,
                isLeftSide: isScreenLeft,
                typography: typographyPreference,
                panelSize: panelSize,
                layout: layout,
                scoreContentWidth: scoreContentWidth,
                nameContentWidth: nameContentWidth,
                points: BasketballMatchEngine.scoringButtons(store.state),
                periodEnded: store.state.periodEnded || store.state.finished,
                timeoutActiveSide: store.state.timeoutActiveSide,
                timeoutRemainingSeconds: store.state.timeoutRemainingSeconds,
                timeoutDurationSeconds: BasketballMatchEngine.timeoutDurationSeconds(store.state),
                logicalSide: logicalSide,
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
                    guard displayFouls(for: screenSide) > 0 else { return }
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
                    showToastMessage(NSLocalizedString(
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
        editLeftName = displayName(for: .left)
        editRightName = displayName(for: .right)
        editLeftScore = displayScore(for: .left)
        editRightScore = displayScore(for: .right)
        editLeftFouls = displayFouls(for: .left)
        editRightFouls = displayFouls(for: .right)
        editLeftTimeouts = displayTimeouts(for: .left)
        editRightTimeouts = displayTimeouts(for: .right)
        if store.state.gameRunning {
            store.send(.setClockRunning(false), recordsUndo: false)
        }
        showMenu = false
        isEditMode = true
        revealImmersiveChrome()
    }

    private func commitBasketballEdits() {
        guard isEditMode else { return }
        let edits: [(MatchSide, String, Int, Int, Int)] = [
            (.left, editLeftName, editLeftScore, editLeftFouls, editLeftTimeouts),
            (.right, editRightName, editRightScore, editRightFouls, editRightTimeouts),
        ]
        for (screenSide, proposedName, proposedScore, proposedFouls, proposedTimeouts) in edits {
            let logical = logicalSide(forScreen: screenSide)
            let trimmed = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, trimmed != displayName(for: screenSide) {
                store.send(.rename(side: logical, name: trimmed))
            }
            let delta = max(0, proposedScore) - displayScore(for: screenSide)
            if delta != 0 {
                store.send(.adjustScore(side: logical, delta: delta))
            }
            // 对齐安卓编辑模式：犯规/暂停为原始意图修正，不扰动比赛时钟。
            let foulDelta = max(0, proposedFouls) - displayFouls(for: screenSide)
            if foulDelta != 0 {
                if foulDelta > 0 {
                    for _ in 0..<foulDelta {
                        store.addFoul(logical, stopClocks: false)
                    }
                } else {
                    for _ in 0..<(-foulDelta) {
                        store.send(.removeFoul(side: logical))
                    }
                }
            }
            let timeoutDelta = max(0, proposedTimeouts) - displayTimeouts(for: screenSide)
            if timeoutDelta != 0 {
                store.send(.adjustTimeout(side: logical, delta: timeoutDelta))
            }
        }
        isEditMode = false
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        revealImmersiveChrome()
    }

    private func displayName(for side: MatchSide) -> String {
        logicalSide(forScreen: side) == .left ? store.state.leftName : store.state.rightName
    }

    private func displayScore(for side: MatchSide) -> Int {
        logicalSide(forScreen: side) == .left ? store.state.leftScore : store.state.rightScore
    }

    private func displayFouls(for side: MatchSide) -> Int {
        logicalSide(forScreen: side) == .left ? store.state.leftFouls : store.state.rightFouls
    }

    private func displayTimeouts(for side: MatchSide) -> Int {
        logicalSide(forScreen: side) == .left ? store.state.leftTimeouts : store.state.rightTimeouts
    }

    private func logicalSide(forScreen side: MatchSide) -> MatchSide {
        store.teamScreenLayout.engineSide(onScreen: side)
    }

    private var appGameType: GameType {
        store.state.gameMode == .threeXThree ? .threeBasketball : .basketball
    }

    private var typographyPreference: ScoreboardTypographyPreference {
        typographySession.effectivePreference
    }

    private var shouldShowChrome: Bool {
        !styleEditorEntry.isEditing && (!appearance.immersiveMode || chromeVisible || isEditMode || showDisplaySettings || showMenu)
    }

    private func revealImmersiveChrome() {
        chromeVisible = true
        immersiveGeneration += 1
        guard appearance.immersiveMode, !isEditMode, !showDisplaySettings, !showMenu, !styleEditorEntry.isEditing else { return }
        let hideDelay: TimeInterval
        if let exitConfirmDeadline, Date() <= exitConfirmDeadline {
            hideDelay = max(exitConfirmDeadline.timeIntervalSinceNow, 0) + 0.05
        } else {
            hideDelay = 1.5
        }
        let generation = immersiveGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + hideDelay) {
            guard generation == immersiveGeneration,
                  appearance.immersiveMode,
                  !isEditMode,
                  !showDisplaySettings,
                  !styleEditorEntry.isEditing,
                  !showMenu else { return }
            if let exitConfirmDeadline, Date() <= exitConfirmDeadline { return }
            chromeVisible = false
        }
    }

    private func handleMenuAction(_ action: String) {
        menuConfirm.prepareForMenuTap(action)
        switch action {
        case "undo":
            store.undo { success in
                if success { VibrationManager.shared.vibrateMedium() }
                showToastMessage(
                    success
                        ? NSLocalizedString("undone", value: "已撤销", comment: "Undo done")
                        : NSLocalizedString("no_undo_available", value: "没有可撤销的操作", comment: "")
                )
            }
        case ScoreboardMenuActionID.exchangeSide.rawValue:
            if menuConfirm.armOrConfirm(.exchangeSide) {
                store.send(.exchangeSides)
            } else {
                showConfirmToast(.exchangeSide)
            }
        case "reset":
            if menuConfirm.armOrConfirm(.reset) {
                showGameOverDialog = false
                store.send(.reset)
                showToastMessage(NSLocalizedString("has_been_reset", value: "已重置", comment: ""))
                showMenu = false
            } else {
                showConfirmToast(.reset)
            }
        case "endGame":
            showMenu = false
            showMatchEndDialog = true
        case "displaySettings":
            showMenu = false
            if isEditMode { commitBasketballEdits() }
            if !styleEditorEntry.handleDisplaySettings(styleID: typographySession.styleID, typographySession: typographySession) {
                showDisplaySettings = true
            }
        case BasketballMenuItemPolicy.autoBuzzerActionID:
            autoBuzzerEnabled.toggle()
            preferences.basketballAutoBuzzerEnabled = autoBuzzerEnabled
            showToastMessage(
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
        switch soundManager.toggleSound(soundName) {
        case .started:
            if soundName == "buzzer" {
                VibrationManager.shared.vibrateHeavy()
            } else {
                VibrationManager.shared.vibrateLight()
            }
        case .stopped:
            VibrationManager.shared.vibrateLight()
        case .disabledBySettings:
            VibrationManager.shared.vibrateLight()
            showToastMessage(NSLocalizedString(
                "scoreboard_sound_disabled_hint",
                value: "音效已关闭，请在设置中开启",
                comment: "Sound effects disabled hint"
            ))
        case .unavailable:
            VibrationManager.shared.vibrateLight()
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

    private func showConfirmToast(_ action: ScoreboardMenuConfirmAction) {
        showToastMessage(action.localizedToast)
    }

    private func showToastMessage(_ message: String) {
        toastMessage = message
        showToast = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            showToast = false
        }
    }

    private func registerScoreboardSync() {
        LocalScoreboardSyncCoordinator.shared.registerHost(
            snapshot: {
                var compact = LocalScoreboardDisplayState(
                    gameID: appGameType.canonicalScoreboardIdentifier,
                    title: "",
                    leftName: displayName(for: .left),
                    rightName: displayName(for: .right),
                    leftScore: "\(displayScore(for: .left))",
                    rightScore: "\(displayScore(for: .right))",
                    leftDetail: basketballDetail(for: .left),
                    rightDetail: basketballDetail(for: .right),
                    themeID: appearance.theme.rawValue,
                    fontID: typographyPreference.font.rawValue,
                    scoreMultiplier: typographyPreference.scoreMultiplier,
                    nameMultiplier: typographyPreference.nameMultiplier,
                    secondaryMultiplier: typographyPreference.secondaryMultiplier,
                    finished: store.state.finished,
                    revision: 0
                )
                let leftSide = logicalSide(forScreen: .left)
                let rightSide = logicalSide(forScreen: .right)
                let screenLeftFouls = leftSide == .left ? store.state.leftFouls : store.state.rightFouls
                let screenRightFouls = rightSide == .left ? store.state.leftFouls : store.state.rightFouls
                let team0OnLeft = leftSide == .left
                let logicalLeftFouls = team0OnLeft ? screenLeftFouls : screenRightFouls
                let logicalRightFouls = team0OnLeft ? screenRightFouls : screenLeftFouls
                // 对齐安卓：篮球不发送通用 clock，节次/时间由显示端 BasketballClockPill 承载。
                compact.externalState = ScoreboardDisplayState.enriched(
                    compact: compact,
                    layoutKind: .twoSide,
                    sportState: [
                        "team0ScreenSide": .string(team0OnLeft ? "left" : "right"),
                        "basketballLeftFouls": .integer(logicalLeftFouls),
                        "basketballRightFouls": .integer(logicalRightFouls),
                        "basketballRuleSet": .string(store.state.ruleSet.rawValue),
                        "basketballPeriodSeconds": .integer(store.state.periodDurationSeconds),
                        "basketballOvertimeSeconds": .integer(store.state.overtimeDurationSeconds),
                        "basketballCurrentPeriod": .integer(store.state.currentPeriod),
                        "basketballIsOT": .boolean(store.state.isOvertime),
                        "basketballGameTime": .integer(store.state.gameTimeSeconds),
                        "basketballShotTime": .integer(store.state.displayedShotClockSeconds),
                        "basketballGameTimeMs": .integer(store.state.gameTimeMs),
                        "basketballShotTimeMs": .integer(store.state.displayedShotClockMs),
                        "basketballClockRevision": .integer(Int(Date().timeIntervalSince1970 * 1_000)),
                        "basketballGameRunning": .boolean(store.state.gameRunning),
                        "basketballShotRunning": .boolean(store.state.shotRunning),
                        "basketballClockStarted": .boolean(store.basketballClockStarted),
                        "basketballTimeoutActive": .boolean(store.state.timeoutActiveSide != nil)
                    ]
                )
                let multipliers = compact.externalState?.appearance.fontSizeMultipliers
                compact.externalState?.appearance = .init(
                    snapshot: appearance,
                    fontCode: typographyPreference.font.rawValue
                )
                compact.externalState?.appearance.fontSizeMultipliers = multipliers
                return compact
            },
            handleIntent: { intent in
                guard LocalScoreboardMutationPolicy.allowsMutation(
                    isEditing: isEditMode || styleEditorEntry.isEditing,
                    finished: store.state.finished,
                    scoringLocked: false
                ) else { return }
                switch intent {
                case .addLeft: store.send(.addPoints(side: logicalSide(forScreen: .left), points: 1))
                case .addRight: store.send(.addPoints(side: logicalSide(forScreen: .right), points: 1))
                case .subtractLeft, .subtractRight, .undo: store.undo()
                case .exchangeSides: store.send(.exchangeSides)
                case .requestSnapshot: break
                }
            }
        )
    }

    private func basketballDetail(for side: MatchSide) -> String {
        let fouls = String.localizedStringWithFormat(
            NSLocalizedString("basketball_fouls_count", value: "Fouls %d", comment: ""),
            displayFouls(for: side)
        )
        let timeouts = String.localizedStringWithFormat(
            NSLocalizedString("basketball_timeout_remaining", value: "Timeout (%d)", comment: ""),
            displayTimeouts(for: side)
        )
        return "\(fouls) · \(timeouts)"
    }

    private func requestBack() {
        if collaborative != nil {
            onNavigationBack?()
            return
        }
        let now = Date()
        if exitConfirmDeadline.map({ now <= $0 }) != true {
            exitConfirmDeadline = now.addingTimeInterval(2)
            showToastMessage(NSLocalizedString("press_again_to_exit", value: "再按一次退出", comment: ""))
            VibrationManager.shared.vibrateHeavy()
            revealImmersiveChrome()
            return
        }
        exitConfirmDeadline = nil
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
                    showToastMessage(UserFacingError.message(for: error))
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
                showToastMessage(UserFacingError.message(for: error))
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
                isEditMode = false
                showMenu = false
                menuConfirm.clear()
                showGameOverDialog = false
                editLeftName = displayName(for: .left)
                editRightName = displayName(for: .right)
                editLeftScore = displayScore(for: .left)
                editRightScore = displayScore(for: .right)
                store.startClock()
                presentSignalButtonHints()
                LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            }
        }
    }
}

private struct BasketballEditTeamPanel: View {
    @Binding var name: String
    @Binding var score: Int
    @Binding var fouls: Int
    @Binding var timeouts: Int
    let color: Color
    let controlColor: Color
    let typography: ScoreboardTypographyPreference
    let panelSize: CGSize
    let isLeftSide: Bool
    let outerSafeAreaInset: CGFloat
    let bottomSafeAreaInset: CGFloat

    private var resolvedTypography: ScoreboardTypographyResult {
        let safeWidth = max(1, panelSize.width - outerSafeAreaInset - 16)
        return ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .basketball,
                containerSize: panelSize,
                nameText: name,
                scoreText: "\(score)",
                secondaryText: "",
                preference: typography,
                horizontalPadding: 0,
                nameAvailableWidth: safeWidth,
                scoreAvailableWidth: safeWidth,
                reservedHeight: 48,
                isLargeScreen: Theme.usesPadLayout
            )
        )
    }

    var body: some View {
        ZStack {
            color

            VStack(spacing: 18) {
                ScoreboardNameEditorField(
                    placeholder: NSLocalizedString("setup_team_name", value: "队伍名称", comment: ""),
                    text: $name,
                    nameType: ScoreboardCommonNamePolicy.nameType(for: .basketball),
                    scoreboardFont: typography.font,
                    textColor: controlColor
                )
                .padding(.horizontal, 16)

                HStack(spacing: 16) {
                    adjustButton(systemName: "minus") {
                        score = max(0, score - 1)
                    }
                    Text("\(score)")
                        .font(typography.font.swiftUIFont(
                            size: ScoreboardLayoutMetrics.editMainScoreFontSize(
                                regularSize: resolvedTypography.scoreFontSize
                            )
                        ))
                        .monospacedDigit()
                        .minimumScaleFactor(0.45)
                        .lineLimit(1)
                    adjustButton(systemName: "plus") {
                        score = min(999, score + 1)
                    }
                }

                // 对齐安卓 BasketballScoreRouteScreen 编辑模式：底部「犯规/暂停」±调整行。
                let compactMetrics = panelSize.width - outerSafeAreaInset - 16 < 248
                HStack(spacing: compactMetrics ? 6 : 12) {
                    metricAdjust(
                        label: NSLocalizedString("basketball_fouls", value: "犯规", comment: ""),
                        value: fouls,
                        minusEnabled: fouls > 0,
                        compact: compactMetrics
                    ) { fouls = max(0, fouls - 1) } plus: { fouls = min(99, fouls + 1) }
                        .frame(maxWidth: .infinity)
                    metricAdjust(
                        label: NSLocalizedString("basketball_timeout", value: "暂停", comment: ""),
                        value: timeouts,
                        minusEnabled: timeouts > 0,
                        compact: compactMetrics
                    ) { timeouts = max(0, timeouts - 1) } plus: { timeouts = min(99, timeouts + 1) }
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 4)
                .padding(.bottom, max(10, bottomSafeAreaInset))
            }
            .padding(isLeftSide ? .leading : .trailing, outerSafeAreaInset)
            .padding(isLeftSide ? .trailing : .leading, 8)
            .foregroundStyle(controlColor)
            .offset(y: bottomSafeAreaInset > 0
                ? max(0, ScoreboardLayoutMetrics.editContentVerticalOffset(panelHeight: panelSize.height) - bottomSafeAreaInset)
                : ScoreboardLayoutMetrics.editContentVerticalOffset(panelHeight: panelSize.height))
        }
    }

    /// 对齐安卓 BasketballEditMetricAdjust：标签 + 小号 ±调整行（值 22pt）。
    private func metricAdjust(
        label: String,
        value: Int,
        minusEnabled: Bool,
        compact: Bool,
        minus: @escaping () -> Void,
        plus: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(controlColor.opacity(0.9))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(spacing: 4) {
                Button {
                    VibrationManager.shared.vibrateLight()
                    minus()
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(controlColor.opacity(minusEnabled ? 0.8 : 0.3))
                        .frame(width: compact ? 34 : 38, height: 38)
                        .background(Circle().fill(controlColor.opacity(0.1)))
                }
                .buttonStyle(.plain)
                .disabled(!minusEnabled)
                Text("\(value)")
                    .font(.system(size: 22, weight: .semibold))
                    .monospacedDigit()
                    .frame(minWidth: compact ? 30 : 34)
                Button {
                    VibrationManager.shared.vibrateLight()
                    plus()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(controlColor.opacity(0.8))
                        .frame(width: compact ? 34 : 38, height: 38)
                        .background(Circle().fill(controlColor.opacity(0.1)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func adjustButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: {
            // 对齐安卓 ScoreEditAdjustRows：编辑面板比分 ± 按钮轻震反馈。
            VibrationManager.shared.vibrateLight()
            action()
        }) {
            Image(systemName: systemName)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(controlColor.opacity(0.8))
                .frame(width: 50, height: 50)
                .background(Circle().fill(controlColor.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }
}

enum BasketballTeamPanelStatsLayout {
    static let maxDisplayedFoulDots = 10
    static let foulDotsPerRow = 5
    static let foulDotSize: CGFloat = 8
    static let foulDotHorizontalSpacing: CGFloat = 6
    static let foulDotRowSpacing: CGFloat = 4

    /// Aligns the timeout chip bottom edge with the 20pt bottom floating buttons
    /// (`back`, `buzzer`, `whistle`, `menu`) while preserving landscape home-indicator clearance.
    static let timeoutBottomPadding: CGFloat = ScoreboardConstants.buttonPadding

    /// Keeps the foul row cleanly above the 48pt bottom floating buttons (`20 + 48 = 68pt`)
    /// so 3x3's `"犯规 10"` + 2x5 dots + `"BONUS"/"DBL"` never collides on compact SE (`667x375`).
    static func foulBottomPadding(usesPadLayout: Bool) -> CGFloat {
        usesPadLayout ? 80 : 74
    }

    static func scoreButtonRowBottomPadding(usesPadLayout: Bool) -> CGFloat {
        foulBottomPadding(usesPadLayout: usesPadLayout) + (usesPadLayout ? 40 : 34)
    }

    static func foulDotRows(limit: Int, perRow: Int = foulDotsPerRow) -> [[Int]] {
        let clamped = max(0, min(limit, maxDisplayedFoulDots))
        let strideSize = max(1, perRow)
        return stride(from: 0, to: clamped, by: strideSize).map { start in
            Array(start ..< min(start + strideSize, clamped))
        }
    }
}

private struct BasketballTeamPanel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var coScoringSession = CoScoringSession.shared

    let name: String
    let score: Int
    let fouls: Int
    let timeouts: Int
    let foulDisplayLimit: Int
    let bonusThreshold: Int
    let doubleBonusThreshold: Int
    let color: Color
    let appearance: ScoreboardAppearanceSnapshot
    let styleSlot: ScoreboardStyleSlotKeyV2
    let isLeftSide: Bool
    let typography: ScoreboardTypographyPreference
    let panelSize: CGSize
    let layout: BasketballTeamPanelLayoutMetrics
    let scoreContentWidth: CGFloat
    let nameContentWidth: CGFloat
    let points: [Int]
    let periodEnded: Bool
    let timeoutActiveSide: MatchSide?
    let timeoutRemainingSeconds: Int
    let timeoutDurationSeconds: Int
    let logicalSide: MatchSide
    let showSignalButton: Bool
    let isSignalPlaying: Bool
    let showSignalHint: Bool
    let onScore: (Int) -> Void
    let onFoul: () -> Void
    let onRemoveFoul: () -> Void
    let onTimeout: () -> Void
    let onRestoreTimeout: () -> Void
    let onTimeoutResumeHint: () -> Void
    let onSignalTap: () -> Void

    @State private var timeoutPendingConfirmation = false

    private let bonusYellow = Color(hex: "FACC15")

    private var controlColor: Color {
        .white
    }

    private var resolvedTypography: ScoreboardTypographyResult {
        ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .basketball,
                containerSize: panelSize,
                nameText: name,
                scoreText: "\(score)",
                secondaryText: "\(fouls) \(timeouts)",
                preference: typography,
                horizontalPadding: 0,
                nameAvailableWidth: nameContentWidth,
                scoreAvailableWidth: scoreContentWidth,
                reservedHeight: layout.scoreReservedHeight,
                isLargeScreen: Theme.usesPadLayout
            )
        )
    }

    private var foulBonusLabel: String? {
        if doubleBonusThreshold > 0, fouls >= doubleBonusThreshold { return "DBL" }
        if fouls >= bonusThreshold { return "BONUS" }
        return nil
    }

    private var timeoutLocked: Bool { timeoutActiveSide != nil }
    private var isActiveTimeoutSide: Bool { timeoutActiveSide == logicalSide }

    private var timeoutTone: Color {
        guard isActiveTimeoutSide else { return controlColor.opacity(timeouts > 0 ? 0.9 : 0.5) }
        if timeoutRemainingSeconds == 0 { return Color(hex: "EF4444") }
        if timeoutRemainingSeconds <= Int(Double(timeoutDurationSeconds) * 0.2) {
            return Color(hex: "F0883E")
        }
        return controlColor.opacity(0.9)
    }

    var body: some View {
        ZStack {
            color

            if layout.scoreButtonsInRow {
                VStack(spacing: 0) {
                    mainScore.frame(maxHeight: .infinity)
                    scoreButtons
                }
                .padding(.top, ScoreboardLayoutMetrics.nameTopPadding(panelHeight: panelSize.height) + 44)
                .padding(.bottom, BasketballTeamPanelStatsLayout.scoreButtonRowBottomPadding(usesPadLayout: Theme.usesPadLayout))
            } else {
                HStack(spacing: 0) {
                    if isLeftSide {
                        scoreButtons.padding(.leading, layout.outerPadding)
                    }
                    mainScore
                    if !isLeftSide {
                        scoreButtons.padding(.trailing, layout.outerPadding)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            VStack {
                Text(name)
                    .font(appearance.nameFont(
                        size: resolvedTypography.nameFontSize,
                        weight: .bold
                    ))
                    .foregroundStyle(appearance.elementForeground(.teamName, slotKey: styleSlot))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.top, ScoreboardLayoutMetrics.nameTopPadding(panelHeight: panelSize.height))
                    .frame(maxWidth: .infinity)
                    .padding(isLeftSide ? .leading : .trailing, layout.nameOuterPadding)
                    .padding(isLeftSide ? .trailing : .leading, BasketballTeamPanelLayoutMetrics.contentPadding)
                Spacer()
            }

            VStack {
                Spacer()
                foulRow
                    .padding(.horizontal, 8)
                    .padding(.bottom, BasketballTeamPanelStatsLayout.foulBottomPadding(usesPadLayout: Theme.usesPadLayout))
            }

            VStack {
                Spacer()
                timeoutChip
                    .padding(.leading, isLeftSide ? 72 : 66)
                    .padding(.trailing, isLeftSide ? 66 : 72)
                    .padding(.bottom, BasketballTeamPanelStatsLayout.timeoutBottomPadding)
            }

            if showSignalButton {
                VStack {
                    Spacer()
                    HStack {
                        if isLeftSide { Spacer() }
                        signalControl
                            .padding(isLeftSide ? .trailing : .leading, 14)
                            .padding(.bottom, ScoreboardConstants.buttonPadding)
                        if !isLeftSide { Spacer() }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: timeoutActiveSide) { _, _ in
            timeoutPendingConfirmation = false
        }
        .onChange(of: periodEnded) { _, ended in
            if ended { timeoutPendingConfirmation = false }
        }
        .task(id: timeoutPendingConfirmation) {
            guard timeoutPendingConfirmation else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            timeoutPendingConfirmation = false
        }
    }

    private var mainScore: some View {
        Text("\(score)")
            .font(typography.font.swiftUIFont(
                size: resolvedTypography.scoreFontSize
                    * ScoreboardLayoutMetrics.threeDigitMainScoreScale(scoreText: "\(score)")
            ))
            .monospacedDigit()
            .foregroundStyle(appearance.elementForeground(.mainScore, slotKey: styleSlot))
            .accessibilityIdentifier(isLeftSide ? "basketball_score_left" : "basketball_score_right")
            .minimumScaleFactor(0.4)
            .lineLimit(1)
            .padding(.horizontal, BasketballTeamPanelLayoutMetrics.contentPadding)
            .frame(maxWidth: .infinity)
    }

    private var scoreButtons: some View {
        let stack = layout.scoreButtonsInRow
            ? AnyLayout(HStackLayout(spacing: layout.scoreButtonSpacing))
            : AnyLayout(VStackLayout(spacing: layout.scoreButtonSpacing))
        return stack {
            ForEach(points, id: \.self) { point in
                Button(action: { onScore(point) }) {
                    AddValueLabel(value: "\(point)", numberFontSize: layout.scoreButtonFontSize)
                        .font(.system(size: layout.scoreButtonFontSize, weight: .bold))
                        .foregroundStyle(controlColor)
                        .frame(width: layout.scoreButtonSize, height: layout.scoreButtonSize)
                        .background(Circle().fill(controlColor.opacity(0.14)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("basketball_add_\(isLeftSide ? "left" : "right")_\(point)")
            }
        }
        .disabled(timeoutLocked)
        .opacity(timeoutLocked ? 0.45 : 1)
    }

    private var foulRow: some View {
        HStack(spacing: 8) {
            Text(String.localizedStringWithFormat(
                NSLocalizedString("basketball_fouls_count", value: "Fouls %d", comment: ""),
                fouls
            ))
                .font(typography.font.swiftUIFont(
                    size: min(18, max(12, resolvedTypography.secondaryFontSize * 0.35)),
                    weight: .semibold
                ))
                .foregroundStyle(controlColor)

            VStack(alignment: .leading, spacing: BasketballTeamPanelStatsLayout.foulDotRowSpacing) {
                ForEach(
                    Array(BasketballTeamPanelStatsLayout.foulDotRows(limit: foulDisplayLimit).enumerated()),
                    id: \.offset
                ) { _, row in
                    HStack(spacing: BasketballTeamPanelStatsLayout.foulDotHorizontalSpacing) {
                        ForEach(row, id: \.self) { index in
                            Circle()
                                .fill(index < fouls ? controlColor : controlColor.opacity(0.25))
                                .frame(
                                    width: BasketballTeamPanelStatsLayout.foulDotSize,
                                    height: BasketballTeamPanelStatsLayout.foulDotSize
                                )
                        }
                    }
                }
            }

            if let label = foulBonusLabel {
                Text(label)
                    .font(typography.font.swiftUIFont(
                        size: min(16, max(11, resolvedTypography.secondaryFontSize * 0.34)),
                        weight: .bold
                    ))
                    .foregroundStyle(bonusYellow)
            }
        }
        .contentShape(Rectangle())
        .accessibilityIdentifier(isLeftSide ? "basketball_left_foul_row" : "basketball_right_foul_row")
        .accessibilityValue("\(fouls)")
        .gesture(
            LongPressGesture(minimumDuration: 0.35)
                .onEnded { _ in onRemoveFoul() }
                .exclusively(
                    before: TapGesture()
                        .onEnded { onFoul() }
                )
        )
        .allowsHitTesting(!timeoutLocked)
        .opacity(timeoutLocked ? 0.45 : 1)
    }

    private var timeoutChip: some View {
        Group {
            if isActiveTimeoutSide {
                HStack(spacing: 6) {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 12, weight: .bold))
                    Text(String(format: "%d:%02d", timeoutRemainingSeconds / 60, timeoutRemainingSeconds % 60))
                        .font(typography.font.swiftUIFont(size: 19, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                }
            } else {
                Text(timeoutPendingConfirmation
                    ? NSLocalizedString("basketball_timeout_confirm", value: "确认暂停", comment: "Basketball timeout confirmation")
                    : String.localizedStringWithFormat(
                        NSLocalizedString("basketball_timeout_remaining", value: "Timeout (%d)", comment: ""),
                        timeouts
                    )
                )
                .font(typography.font.swiftUIFont(
                    size: min(16, max(12, resolvedTypography.secondaryFontSize * 0.3)),
                    weight: .semibold
                ))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }
        }
        .foregroundStyle(timeoutTone)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule().fill(
                isActiveTimeoutSide || timeoutPendingConfirmation
                    ? timeoutTone.opacity(0.16)
                    : controlColor.opacity(0.14)
            )
        )
        .contentShape(Capsule())
        .accessibilityIdentifier(isLeftSide ? "basketball_timeout_left" : "basketball_timeout_right")
        .gesture(
            LongPressGesture(minimumDuration: 0.5)
                .onEnded { _ in
                    guard timeoutActiveSide == nil else {
                        onTimeoutResumeHint()
                        return
                    }
                    timeoutPendingConfirmation = false
                    VibrationManager.shared.vibrateLight()
                    onRestoreTimeout()
                }
                .exclusively(
                    before: TapGesture().onEnded {
                        if timeoutActiveSide != nil {
                            onTimeoutResumeHint()
                        } else if timeoutPendingConfirmation {
                            timeoutPendingConfirmation = false
                            onTimeout()
                        } else if timeouts > 0 {
                            VibrationManager.shared.vibrateLight()
                            timeoutPendingConfirmation = true
                        }
                    }
                )
        )
        .allowsHitTesting(!periodEnded)
        .disabled(periodEnded)
        .opacity(periodEnded ? 0.45 : 1)
    }

    private var signalControl: some View {
        let soundAsset = isLeftSide ? "icon_3d_buzzer" : "icon_3d_whistle"
        let iconSize: CGFloat = isLeftSide ? 26 : 28
        let label = isLeftSide
            ? NSLocalizedString("long_whistle", comment: "Buzzer")
            : NSLocalizedString("menu_whistle", comment: "Whistle")
        let accessibilityID = isLeftSide ? "basketball_buzzer_button" : "basketball_whistle_button"

        return Button(action: onSignalTap) {
            Image(soundAsset)
                .renderingMode(.original)
                .resizable()
                .scaledToFit()
                .frame(width: iconSize, height: iconSize)
                .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                .background(
                    Circle()
                        .fill(isSignalPlaying ? Color(hex: "245D45") : Color.black.opacity(0.25))
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            isSignalPlaying ? Color(hex: "76D5AB") : Color.white.opacity(0.18),
                            lineWidth: isSignalPlaying ? 1.5 : 1
                        )
                )
                .scaleEffect(isSignalPlaying && !reduceMotion ? 1.06 : 1.0)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isSignalPlaying)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(accessibilityID)
        .accessibilityAddTraits(isSignalPlaying ? .isSelected : [])
        .overlay(alignment: isLeftSide ? .topTrailing : .topLeading) {
            signalHintBubble(label: label)
                .alignmentGuide(.top) { dimensions in dimensions[.bottom] + 6 }
                .opacity(showSignalHint ? 1 : 0)
                .offset(y: showSignalHint ? 0 : 4)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func signalHintBubble(label: String) -> some View {
        let bubbleSurface = Color(hex: "111827").opacity(0.86)
        return VStack(alignment: isLeftSide ? .trailing : .leading, spacing: 0) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .frame(minWidth: ScoreboardConstants.buttonSize)
                .background(
                    Capsule()
                        .fill(bubbleSurface)
                )
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                )

            SignalHintPointer()
                .fill(bubbleSurface)
                .frame(width: 8, height: 4)
                .padding(isLeftSide ? .trailing : .leading, ScoreboardConstants.buttonSize / 2 - 4)
        }
        .fixedSize()
        .shadow(color: .black.opacity(0.32), radius: 6, y: 2)
    }
}

private struct SignalHintPointer: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct BasketballCenterPanel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var coScoringSession = CoScoringSession.shared

    let state: BasketballMatchState
    let clockStarted: Bool
    let typography: ScoreboardTypographyPreference
    let timeoutPlayPulseGeneration: Int
    let onToggleClock: () -> Void
    let onResetGameClock: () -> Void
    let onResetShotClock: (Int) -> Void
    let onAdvancePeriod: () -> Void
    let onEnterOvertime: () -> Void
    let onSelectPeriod: (Int) -> Void

    @State private var showPeriodPicker = false
    @State private var shotClockBlinkPhase = true
    @State private var shotClockExpiredLabelHeight: CGFloat = 20.5
    @State private var clockControlPulseScale: CGFloat = 1

    private let centerBG = Color(hex: "111827")
    private let actionAccent = Theme.primary
    private let overtimePurple = Color(hex: "7C3AED")
    private let shotYellow = Color(hex: "FACC15")
    private let shotExpired = Color(hex: "EF4444")

    var body: some View {
        ZStack(alignment: .top) {
            GeometryReader { proxy in
                let upperHeight = proxy.size.height * 2 / 3
                let resolvedTypography = ScoreboardTypographyResolver.resolve(
                    ScoreboardTypographyLayoutContext(
                        profile: .basketball,
                        containerSize: proxy.size,
                        nameText: periodTitle,
                        scoreText: BasketballClockDisplay.game(state.gameTimeMs),
                        secondaryText: BasketballClockDisplay.shot(state.displayedShotClockMs),
                        preference: typography,
                        horizontalPadding: 12,
                        reservedHeight: proxy.size.height * 0.42,
                        scoreBaseScale: 0.72,
                        nameBaseScale: 0.72,
                        secondaryBaseScale: 0.72,
                        isLargeScreen: Theme.usesPadLayout
                    )
                )
                VStack(spacing: 0) {
                    upperZone(
                        typography: resolvedTypography,
                        controlSize: min(88, max(44, upperHeight - 154))
                    )
                        .frame(maxWidth: .infinity)
                        .frame(height: upperHeight, alignment: .top)

                    lowerZone(typography: resolvedTypography)
                        .frame(maxWidth: .infinity)
                        .frame(height: max(0, proxy.size.height - upperHeight))
                }
            }
            .background(centerBG)

            if showPeriodPicker {
                periodPickerOverlay
            }
        }
        .onChange(of: state.timeoutActiveSide) { _, activeSide in
            if activeSide != nil { showPeriodPicker = false }
        }
    }

    private func upperZone(typography: ScoreboardTypographyResult, controlSize: CGFloat) -> some View {
        VStack(spacing: 14) {
            if state.gameMode == .fiveVFive {
                Button {
                    VibrationManager.shared.vibrateLight()
                    showPeriodPicker.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Text(periodTitle)
                            .font(self.typography.font.swiftUIFont(
                                size: max(16, typography.nameFontSize * 0.62),
                                weight: .bold
                            ))
                            .foregroundStyle(.white)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .rotationEffect(.degrees(showPeriodPicker ? 180 : 0))
                    }
                    .frame(height: ScoreboardConstants.minimumTouchTarget)
                    .padding(.horizontal, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.white.opacity(0.08))
                    )
                }
                .buttonStyle(.plain)
                .disabled(state.timeoutActiveSide != nil)
                .opacity(state.timeoutActiveSide == nil ? 1 : 0.45)
            } else {
                Text(periodTitle)
                    .font(self.typography.font.swiftUIFont(
                        size: max(16, typography.nameFontSize * 0.62),
                        weight: .bold
                    ))
                    .foregroundStyle(.white)
                    .frame(height: 40)
            }

            if showsGameClock {
                Text(BasketballClockDisplay.game(state.gameTimeMs))
                    .font(typographyPreferenceFont(size: typography.scoreFontSize))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .layoutPriority(1)
                    .contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 0.5, perform: onResetGameClock)
                    .accessibilityIdentifier("basketball_game_clock")
            }

            Group {
                if let title = periodActionTitle {
                    periodActionButton(title: title, color: actionAccent, action: onAdvancePeriod)
                } else if !state.finished {
                    Button(action: onToggleClock) {
                        Image(systemName: state.gameRunning ? "pause.fill" : "play.fill")
                            .font(.system(size: controlSize * 0.45, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: controlSize, height: controlSize)
                            .background(Circle().fill(Color.white.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                    .scaleEffect(clockControlPulseScale)
                    .accessibilityIdentifier("basketball_clock_toggle")
                    .accessibilityLabel(NSLocalizedString(
                        state.gameRunning ? "pause" : "resume",
                        comment: "Basketball clock control"
                    ))
                    .onAppear { updateClockControlPulse() }
                    .onChange(of: state.gameRunning) { _, _ in updateClockControlPulse() }
                    .onChange(of: timeoutPlayPulseGeneration) { _, _ in pulseClockControlOnce() }
                    .onChange(of: reduceMotion) { _, _ in updateClockControlPulse() }
                }
            }
            .frame(height: controlSize)
        }
        .padding(.top, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func lowerZone(typography: ScoreboardTypographyResult) -> some View {
        VStack(spacing: Theme.usesPadLayout ? 14 : 10) {
            Text("\(BasketballClockDisplay.shot(state.displayedShotClockMs))″")
                .font(typographyPreferenceFont(size: max(18, typography.secondaryFontSize * 0.56)))
                .monospacedDigit()
                .foregroundStyle(shotClockLocked ? Color.white.opacity(0.45) : shotClockExpired ? shotExpired : shotYellow)
                .opacity(shotClockExpired && !shotClockBlinkPhase ? 0.25 : 1)
                .accessibilityIdentifier("basketball_shot_clock")
                // 对齐鸿蒙 buildShotClockExpirationLabel：过期徽标以 overlay + 向上位移悬浮在
                // 进攻秒数上方，不参与 VStack 布局、不改变进攻秒数尺寸与位置，且不会被裁剪。
                .overlay(alignment: .top) {
                    if shotClockExpired {
                        shotClockExpiredLabel
                            .fixedSize(horizontal: true, vertical: true)
                            .onGeometryChange(for: CGFloat.self) { geometry in
                                ceil(geometry.size.height)
                            } action: { height in
                                shotClockExpiredLabelHeight = height
                            }
                            .offset(y: -(shotClockExpiredLabelHeight + 4))
                    }
                }
                .task(id: shotClockExpired && !reduceMotion) {
                    shotClockBlinkPhase = true
                    guard shotClockExpired, !reduceMotion else { return }
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .milliseconds(400))
                        guard !Task.isCancelled else { return }
                        shotClockBlinkPhase.toggle()
                    }
                }

            HStack(spacing: Theme.usesPadLayout ? 12 : 10) {
                ForEach(shotOptions, id: \.self) { seconds in
                    Button {
                        onResetShotClock(seconds)
                    } label: {
                        Text("\(seconds)")
                            .font(.system(size: Theme.usesPadLayout ? 18 : 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(
                                width: shotButtonWidth,
                                height: Theme.usesPadLayout ? 56 : ScoreboardConstants.minimumTouchTarget
                            )
                            .background(Capsule().fill(Color.white.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .disabled(shotClockLocked)
                    .opacity(shotClockLocked ? 0.45 : 1)
                    .accessibilityIdentifier("basketball_shot_reset_\(seconds)")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private var periodPickerOverlay: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Theme.scoreboardDialogScrim
                    .ignoresSafeArea()
                    .onTapGesture { showPeriodPicker = false }

                VStack(spacing: 10) {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(1...4, id: \.self) { period in
                            Button {
                                onSelectPeriod(period)
                                showPeriodPicker = false
                            } label: {
                                Text("Q\(period)")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(state.currentPeriod == period && !state.isOvertime ? .white : .white.opacity(0.85))
                                    .frame(
                                        maxWidth: .infinity,
                                        minHeight: ScoreboardConstants.minimumTouchTarget
                                    )
                                    .background(
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(state.currentPeriod == period && !state.isOvertime ? actionAccent : Color.white.opacity(0.12))
                                    )
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(state.timeoutActiveSide != nil)
                        }
                    }

                    Button {
                        onEnterOvertime()
                        showPeriodPicker = false
                    } label: {
                        Text("OT")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(state.isOvertime ? .white : .white.opacity(0.85))
                            .frame(
                                maxWidth: .infinity,
                                minHeight: ScoreboardConstants.minimumTouchTarget
                            )
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(state.isOvertime ? overtimePurple : Color.white.opacity(0.12))
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(state.timeoutActiveSide != nil)
                }
                .padding(12)
                .frame(width: max(0, proxy.size.width - 16))
                .background(RoundedRectangle(cornerRadius: 12).fill(centerBG))
                .padding(.top, periodPickerTopPadding)
            }
        }
    }

    private func typographyPreferenceFont(size: CGFloat) -> Font {
        typography.font.swiftUIFont(size: size, weight: .bold)
    }

    /// The period chip is the visual anchor: top padding + 40pt chip + 8pt gap.
    private var periodPickerTopPadding: CGFloat {
        18 + 40 + 8
    }

    private func periodActionButton(title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(width: 92, height: ScoreboardConstants.minimumTouchTarget)
                .background(Capsule().fill(color))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("basketball_period_advance")
        .disabled(state.timeoutActiveSide != nil)
        .opacity(state.timeoutActiveSide == nil ? 1 : 0.45)
    }

    private var periodActionTitle: String? {
        guard state.canAdvancePeriod, !state.finished else { return nil }
        if state.gameMode == .fiveVFive && !state.isOvertime && state.currentPeriod < 4 {
            return NSLocalizedString("basketball_next_period", value: "Next Period", comment: "")
        }
        if state.leftScore != state.rightScore {
            return NSLocalizedString("menu_end_game", value: "End Game", comment: "")
        }
        return state.isOvertime
            ? NSLocalizedString("basketball_extra_overtime", value: "Extra OT", comment: "")
            : NSLocalizedString("basketball_enter_overtime", value: "Overtime", comment: "")
    }

    private var shotClockLocked: Bool { state.periodEnded || state.finished }
    /// 对齐安卓 `shouldShowBasketballShotClockExpiration`：开钟前进攻钟为 0 不显示「进攻时间到」。
    private var shotClockExpired: Bool {
        !shotClockLocked && clockStarted && state.shotTimeSeconds == 0
    }

    private var shotClockExpiredLabel: some View {
        Text(NSLocalizedString(
            "basketball_shot_clock_expired",
            value: "进攻时间到",
            comment: "Basketball shot clock expired"
        ))
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(Color(hex: "FECACA"))
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color(hex: "641F26"), in: Capsule())
        .accessibilityIdentifier("basketball_shot_clock_expired")
    }

    /// 三人篮球加时只显示 12 秒进攻钟。
    private var showsGameClock: Bool {
        !(state.gameMode == .threeXThree && state.isOvertime)
    }

    private var periodTitle: String {
        if state.isOvertime { return "OT" }
        return state.gameMode == .threeXThree ? "3x3" : "Q\(state.currentPeriod)"
    }

    private var shotOptions: [Int] {
        state.gameMode == .threeXThree ? [12] : [14, 24]
    }

    private var shotButtonWidth: CGFloat {
        if Theme.usesPadLayout {
            return shotOptions.count == 1 ? 96 : 68
        }
        return shotOptions.count == 1 ? 72 : 52
    }

    /// Matches Android and HarmonyOS: when the game clock is stopped, the play
    /// control gently breathes from 1.0x to 1.12x over 900ms to invite a tap.
    private func updateClockControlPulse() {
        guard !state.gameRunning, !reduceMotion else {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                clockControlPulseScale = 1
            }
            return
        }

        clockControlPulseScale = 1
        withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
            clockControlPulseScale = 1.12
        }
    }

    private func pulseClockControlOnce() {
        withAnimation(.easeOut(duration: 0.12)) {
            clockControlPulseScale = 1.15
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            updateClockControlPulse()
        }
    }

}

struct BasketballScoreboardView_Previews: PreviewProvider {
    static var previews: some View {
        BasketballScoreboardView()
            .previewInterfaceOrientation(.landscapeLeft)
    }
}
