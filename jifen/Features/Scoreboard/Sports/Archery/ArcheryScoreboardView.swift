//
//  ArcheryScoreboardView.swift
//  jifen
//
//  射箭计分板：使用标准 PVP 模板布局，按个人、混双或团体赛制计算局分和决胜箭。
//

import LinkCore
import RecordCore
import ScoreCore
import SwiftUI

private extension ArcheryMatchState {
    var rosterPlayers: [String]? {
        guard let archers, archers.count == rules.normalArrowsPerSet,
              archers.count == 4 || archers.count == 6 else { return nil }
        return archers
    }
}

@MainActor
private enum ArcheryRosterLayout {
    static let height: CGFloat = 48
    static let badgeGap: CGFloat = 6
    static var topInset: CGFloat {
        Theme.usesPadLayout ? ScoreboardLayoutMetrics.activeWindowSafeAreaInsets.top : 0
    }
}

private let archerySetEndOverlayDelay: TimeInterval = 1.2

private let archeryScoreGrid: [[Int?]] = [
    [10, 9, 8, 7],
    [6, 5, 4, 3],
    [2, 1, 0, -1]
]

struct ArcheryScoreboardView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PhoneWatchLinkService.self) private var watchLinkService
    var initialSetup: SportsSetupResult? = nil
    var initialResumeSessionId: String? = nil
    var onSetupConsumed: (() -> Void)? = nil
    var onNavigationBack: (() -> Void)? = nil

    @State private var controller = BaseScoreboardController.archery()
    @State private var viewModel = ArcheryViewModel()
    @State private var responsiveScoreFontSize: CGFloat = 120
    @State private var showGameOverDialog = false
    @State private var showMatchEndDialog = false
    @State private var suppressExitSnapshot = false
    @State private var showFinishedRecordDetail = false
    @State private var recordID: String
    @State private var initialParticipantSelections: [String: ParticipantSelection]?
    @State private var watchSessionId: UUID?
    @State private var confirmedLinkedRecordID: String?
    @State private var toastMessage: String?

    private let room: NativeRoomProjectBridge?
    private let roomRules = NativeRoomCourtRules(game: "archery_dual")
    @State private var arrowFrame: CoScoreProjectState?
    @State private var arrowVersion: Int?
    @State private var shotOffVersion: Int?
    @State private var showArrowPicker = false
    @State private var showSetEndOverlay = false
    @State private var showClosestToCenter = false
    @State private var pendingSetNumber = 0
    @State private var pendingSetLeftScore = 0
    @State private var pendingSetRightScore = 0
    @State private var pendingContinueUpdate: (() -> Void)? = nil
    @State private var pendingClosestContinue: ((Bool) -> Void)? = nil
    /// 双方都脱靶：只提示继续加赛，不提供选边。
    @State private var closestBothMissed = false
    @State private var setEndPresentationID: UUID?

    private var scoringLocked: Bool {
        room?.readOnly == true || (watchSessionId != nil && !watchLinkService.canEditLinkedMatch)
    }

    init(
        initialSetup: SportsSetupResult? = nil,
        initialResumeSessionId: String? = nil,
        onSetupConsumed: (() -> Void)? = nil,
        onNavigationBack: (() -> Void)? = nil,
        room: NativeRoomProjectBridge? = nil
    ) {
        self.initialSetup = initialSetup
        self.initialResumeSessionId = initialResumeSessionId
        self.onSetupConsumed = onSetupConsumed
        self.onNavigationBack = onNavigationBack
        self.room = room
        _watchSessionId = State(initialValue: initialSetup?.linkedWatchSessionId)
        _recordID = State(initialValue: ScoreboardRecordIdentity.initial(
            prefix: GameType.archery.canonicalScoreboardIdentifier,
            resuming: initialResumeSessionId
        ))
        _initialParticipantSelections = State(initialValue: initialResumeSessionId == nil
            ? (initialSetup?.participantSelections ?? [:]) : nil)
    }

    var body: some View {
        ZStack {
            ScoreboardTemplate(
                config: TemplateConfig(
                    gameType: .archery,
                    controller: controller,
                    viewModel: viewModel,
                    scoreFontSize: responsiveScoreFontSize,
                    nameType: ScoreboardCommonNamePolicy.nameType(for: .archery),
                    nameContentProvider: { left in archeryRoster(left: left) },
                    scoreTextProvider: { _, team in "\(team.score)" },
                    tapToAddEnabled: room != nil,
                    contentOverlayProvider: { isEditMode, indicatorColor in
                        AnyView(ArcheryMiddleLayer(
                            viewModel: viewModel,
                            showArrowPicker: Binding(get: { showArrowPicker }, set: setArrowPicker),
                            controller: controller,
                            isEditMode: isEditMode,
                            scoringLocked: scoringLocked,
                            indicatorColor: indicatorColor
                        ))
                    },
                    onEditModeChange: { editing in
                        if editing {
                            showArrowPicker = false
                            showSetEndOverlay = false
                            showClosestToCenter = false
                        }
                    },
                    showEndGame: true,
                    showsUndo: room == nil,
                    onEndGame: {
                        showMatchEndDialog = true
                    },
                    extraMenuItemsProvider: {
                        if room != nil { return [] }
                        return WatchLinkMenuSupport.extraItems(
                            entryEnabled: AppFeatureFlags.watchLinkEntryEnabled,
                            sessionId: watchSessionId
                        )
                    },
                    onMenuAction: { action in
                        if room != nil { return }
                        switch action {
                        case "resync":
                            watchLinkService.requestScoreResync()
                        case "endLink":
                            if let id = watchSessionId {
                                if let linkedRecordId = watchLinkService.finishedRecordId {
                                    recordID = linkedRecordId
                                    confirmedLinkedRecordID = linkedRecordId
                                }
                                viewModel.detachLink()
                                watchLinkService.leaveSession(id)
                                watchSessionId = nil
                                viewModel.mutationLocked = false
                            }
                        default:
                            break
                        }
                    },
                    scoringEnabledProvider: { !viewModel.mutationLocked && room?.readOnly != true },
                    syncSportStateProvider: {
                        ArcheryDisplayProgress.sportState(viewModel.match)
                    },
                    onScorePanelTap: room == nil ? nil : { left in
                        guard left == viewModel.currentShooterIsLeft else {
                            showToast(NSLocalizedString("archery_wait_turn", value: "轮到对方射箭", comment: ""))
                            return
                        }
                        setArrowPicker(true)
                    }
                ),
                onBack: {
                    if let id = watchSessionId {
                        watchLinkService.leaveSessionIfMatchFinished(id)
                    }
                    saveGameRecordInRealTime(isGameFinished: viewModel.gameFinished)
                    if let onNavigationBack {
                        onNavigationBack()
                    } else {
                        dismiss()
                    }
                }
            )

            if showArrowPicker {
                archeryScorePicker
            }

            if showSetEndOverlay {
                setEndOverlay
            }

            if showClosestToCenter {
                closestToCenterOverlay
            }

            if showGameOverDialog, room == nil {
                GameOverDialog(
                    winnerName: viewModel.getWinnerName(),
                    gameType: .archery,
                    leftName: viewModel.leftTeam.name,
                    rightName: viewModel.rightTeam.name,
                    leftScore: viewModel.leftTeam.sets ?? 0,
                    rightScore: viewModel.rightTeam.sets ?? 0,
                    newGameLabel: scoringLocked ? NSLocalizedString(
                        "game_over_new_game_on_watch",
                        value: "再来一场\n（请在手表端操作）",
                        comment: ""
                    ) : nil,
                    newGameDisabled: scoringLocked,
                    endedEarly: viewModel.earlyFinishRequested,
                    shareRecordId: (watchSessionId == nil ? nil : watchLinkService.finishedRecordId) ?? recordID,
                    onNewGame: {
                        guard !scoringLocked else { return }
                        startNewMatch()
                    },
                    onRecords: {
                        saveGameRecordInRealTime(isGameFinished: viewModel.gameFinished)
                        showFinishedRecordDetail = true
                    },
                    onShare: {
                        shareFinishedMatch()
                    },
                    onExit: {
                        if let id = watchSessionId {
                            watchLinkService.leaveSessionIfMatchFinished(id)
                        }
                        saveGameRecordInRealTime(isGameFinished: viewModel.gameFinished)
                        performScoreboardExit(
                            onNavigationBack: onNavigationBack,
                            dismiss: dismiss
                        )
                    }
                )
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showGameOverDialog)
        .matchEndDialog(
            isPresented: $showMatchEndDialog,
            kind: matchEndLinkedLocked ? .referee : MatchEndSession.kind(for: .archery),
            hasProgress: viewModel.hasMatchProgress,
            canPause: !matchEndLinkedLocked,
            canDiscard: !matchEndLinkedLocked,
            message: matchEndLinkedLocked ? NSLocalizedString("match_end_linked", comment: "") : nil,
            onChoice: handleMatchEndChoice
        )
        .animation(.easeInOut(duration: 0.2), value: showArrowPicker)
        .animation(.easeInOut(duration: 0.2), value: showSetEndOverlay)
        .animation(.easeInOut(duration: 0.2), value: showClosestToCenter)
        .overlay(alignment: .bottom) {
            if let toastMessage {
                ToastView(message: toastMessage)
                    .padding(.bottom, Theme.Inset.controls)
                    .allowsHitTesting(false)
            }
        }
        .scoreboardRecordDetailCover(
            isPresented: $showFinishedRecordDetail,
            recordID: (watchSessionId == nil ? nil : watchLinkService.finishedRecordId) ?? recordID
        )
        .navigationTitle(NSLocalizedString("project_archery", value: "Archery", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .navigationBarHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .lockOrientation(.landscape)
        .registerParticipantSetupOnAppear(recordID: recordID, selections: initialParticipantSelections)
        .onAppear {
            if let room { viewModel.roomAction = { room.submitSpecialty($0) } }
            viewModel.controller = controller
            viewModel.mutationLocked = scoringLocked
            guard room == nil else { return }
            viewModel.setOnSetEndCallback { data in
                handleSetEnd(data: data)
            }
            if let setup = initialSetup, !viewModel.isLinked {
                let defaults = DefaultParticipantNames.resolve(for: .archery)
                let left = resolvedScoreboardSetupName(setup.team1Name, fallback: defaults.left)
                let right = resolvedScoreboardSetupName(setup.team2Name, fallback: defaults.right)
                let openingIsLeft = setup.servingSide != MatchSide.right.rawValue
                viewModel.configureOpening(leftName: left, rightName: right, openingIsLeft: openingIsLeft, setup: setup)
                onSetupConsumed?()
            }
            if let watchSessionId {
                viewModel.attachLink(sessionId: watchSessionId, service: watchLinkService)
                if let update = watchLinkService.attachPage(sessionId: watchSessionId) {
                    applyRemoteArchery(update)
                    if setEndPresentationID == nil { viewModel.presentPendingSet() }
                }
            } else {
                restoreResumeIfNeeded()
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            responsiveScoreFontSize = calculateResponsiveScoreFontSize(containerWidth: width)
        }
        .observeSpecialtyRoom(room) { root in
            guard let state = roomRules.archeryMatch(root) else { return }
            let version = roomRules.archeryVersion(root)
            if showArrowPicker, arrowVersion != version { showArrowPicker = false }
            viewModel.installRoomMatch(state)
            showClosestToCenter = state.needsClosestToCenter
            if showClosestToCenter, let version {
                shotOffVersion = version
                closestBothMissed = roomRules.archeryBothMissed(root)
                pendingSetLeftScore = state.leftArrowSum
                pendingSetRightScore = state.rightArrowSum
                pendingClosestContinue = { left in
                    room?.submitSpecialty(.sport("closest", left ? 0 : 1, version))
                }
            }
        }
        .onChange(of: viewModel.gameFinished) { _, finished in
            if finished, room == nil {
                showGameOverDialog = true
                // 独立模式才在本页实时落盘；联动模式的权威数据在手表端。
                if watchSessionId == nil {
                    saveGameRecordInRealTime(isGameFinished: true)
                }
            }
        }
        .onChange(of: viewModel.persistenceRevision) { _, _ in
            if !viewModel.match.finished, watchSessionId == nil {
                saveGameRecordInRealTime()
            }
        }
        .onChange(of: viewModel.match.setCompletionPending) { _, pending in
            if watchSessionId != nil, !pending { clearSetEndPresentation() }
        }
        .onChange(of: viewModel.linkedActionNotice) { _, notice in
            guard let notice else { return }
            showToast(notice)
            viewModel.clearLinkedActionNotice()
        }
        .onChange(of: watchLinkService.latestRemoteSnapshot) { previous, update in
            guard let watchSessionId, let update, update.sessionId == watchSessionId,
                  case .archery = update.snapshot else { return }
            if update.beginsMatch(after: previous) {
                resetMatchPresentation()
            }
            applyRemoteArchery(update)
        }
        .onChange(of: watchLinkService.canEditLinkedMatch) { _, _ in
            viewModel.mutationLocked = scoringLocked
        }
        .onChange(of: watchLinkService.activeSessionId, initial: true) { _, sessionId in
            // 手表主动结束联动后手机收到 .sessionLeft，service 已 clearSession；
            // 本页必须同步解除联动，否则永久锁定只读且退出跳过本地保存。
            guard let watchSessionId, sessionId != watchSessionId else { return }
            // 仅在会话已整体清空（sessionId == nil）且本场已完赛时才收养终局记录 ID，
            // 避免误读可能已经开局的下一场会话。
            if sessionId == nil, viewModel.gameFinished, let linkedRecordId = watchLinkService.finishedRecordId {
                recordID = linkedRecordId
                confirmedLinkedRecordID = linkedRecordId
            }
            viewModel.detachLink()
            self.watchSessionId = nil
            viewModel.mutationLocked = false
        }
        .onDisappear {
            if let watchSessionId {
                clearSetEndPresentation()
                watchLinkService.detachPage(sessionId: watchSessionId)
            }
            if !suppressExitSnapshot {
                saveGameRecordInRealTime(isGameFinished: viewModel.gameFinished)
            }
        }
        .scoreboardRoomInvitation(
            enabled: room == nil && watchSessionId == nil && !viewModel.match.finished,
            capture: {
                let startedAt = Int(CoScoringBoardInvitation.milliseconds(controller.gameStartTime))
                let checkpoint = roomRules.boardSeed(viewModel.match, startedAt: startedAt,
                                                    actions: CoScoringBoardActionRows.encode(viewModel.detailedActions))
                return .specialty(roomRules, root: checkpoint, recordID: recordID)
            },
            onLeaveBoard: onNavigationBack
        )
    }

    private func showToast(_ message: String) {
        toastMessage = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if toastMessage == message {
                toastMessage = nil
            }
        }
    }

    private var archeryScorePicker: some View {
        GeometryReader { proxy in
            let dialogWidth = Theme.dialogWidth(
                availableWidth: proxy.size.width,
                phonePreferredWidth: 380,
                padPreferredWidth: 420
            )
            let scoreButtonSize = ScoreboardLayoutMetrics.fittedGridItemSize(
                containerWidth: dialogWidth,
                columns: 4,
                spacing: 10,
                horizontalPadding: 16,
                preferredSize: Theme.usesPadLayout ? 80 : 60,
                minimumSize: ScoreboardConstants.minimumTouchTarget
            )

            ZStack {
            Theme.scoreboardDialogScrim
                .ignoresSafeArea()
                .onTapGesture { showArrowPicker = false }

            VStack(spacing: 0) {
                // 标题栏与 X 按钮对齐羽毛球菜单（MenuDialog）：标题整体居中，X 在右侧圆底
                ZStack {
                    Text(currentShooterName)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundColor(.white)
                    HStack {
                        Spacer()
                        ScoreboardDialogCloseButton(
                            action: { showArrowPicker = false },
                            accessibilityIdentifier: "archery_arrow_picker_close"
                        )
                    }
                }
                .padding(.horizontal, Theme.xs)
                .frame(height: 52)

                VStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { row in
                        HStack(spacing: 10) {
                            ForEach(archeryScoreGrid[row].indices, id: \.self) { col in
                                let value = archeryScoreGrid[row][col]
                                Button {
                                    guard !scoringLocked else {
                                        showToast(NSLocalizedString("linked_score_watch_control_readonly_toast", value: "手表计分中，手机暂不能计分", comment: ""))
                                        return
                                    }
                                    VibrationManager.shared.vibrateLight()
                                    if let room {
                                        guard let version = arrowVersion else { return }
                                        room.submitSpecialty(.sport("arrow_\(value ?? 0)", viewModel.currentShooterIsLeft ? 0 : 1, version),
                                                             from: arrowFrame)
                                    } else {
                                        viewModel.recordArrow(value: value == -1 ? nil : value)
                                    }
                                    showArrowPicker = false
                                } label: {
                                    Text(value == -1 ? "M" : "\(value ?? 0)")
                                        .font(.system(size: 24, weight: .bold))
                                        .foregroundColor(value == -1 ? .white : .black)
                                        .frame(width: scoreButtonSize, height: scoreButtonSize)
                                        .background(value == -1 ? Color.orange : Color.white.opacity(0.9))
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.padding)
                .padding(.bottom, Theme.padding)
            }
            .frame(width: dialogWidth)
            .background(Theme.scoreboardDialogSurface)
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .stroke(Color.white.opacity(0.05), lineWidth: 1)
            )
            .cornerRadius(20)
            .shadow(color: Color.black.opacity(0.3), radius: 32, x: 0, y: 12)
            .onTapGesture { }
        }
        }
    }

    private var setEndOverlay: some View {
        GeometryReader { proxy in
            let dialogWidth = Theme.dialogWidth(
                availableWidth: proxy.size.width,
                phonePreferredWidth: 328,
                padPreferredWidth: 420
            )

            ZStack {
            Theme.scoreboardDialogScrim
                .ignoresSafeArea()
            VStack(spacing: 12) {
                Text(String(format: NSLocalizedString("watch_set_end_format", value: "第 %d 局结束", comment: ""), pendingSetNumber))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                TwoSideScoreResultRow(
                    leftName: viewModel.leftTeam.name,
                    rightName: viewModel.rightTeam.name,
                    leftScore: "\(pendingSetLeftScore)",
                    rightScore: "\(pendingSetRightScore)",
                    leftNameColor: Theme.Archery.left,
                    rightNameColor: Theme.Archery.right,
                    leftScoreColor: .white,
                    rightScoreColor: .white,
                    separatorColor: .white.opacity(0.7),
                    nameFont: .system(size: 14),
                    scoreFont: .system(size: 26, weight: .bold),
                    separatorFont: .system(size: 20, weight: .bold),
                    sideSpacing: 3,
                    columnSpacing: 12
                )
                .frame(width: max(0, dialogWidth - 48))
            }
            .padding(Theme.lg)
            .background(Theme.scoreboardDialogSurface)
            .cornerRadius(16)
        }
        }
    }

    private var closestToCenterOverlay: some View {
        GeometryReader { proxy in
            let dialogWidth = Theme.dialogWidth(
                availableWidth: proxy.size.width,
                phonePreferredWidth: max(0, proxy.size.width - 80),
                padPreferredWidth: 480
            )

            ZStack {
            Theme.scoreboardDialogScrim
                .ignoresSafeArea()
            VStack(spacing: 16) {
                Text(closestBothMissed
                     ? NSLocalizedString("archery_shoot_off_both_missed", value: "Both arrows missed", comment: "")
                     : NSLocalizedString("archery_closest_title", value: "一箭决胜 · 近心", comment: ""))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                if !closestBothMissed {
                    Text(String(
                        format: NSLocalizedString("archery_closest_message", value: "双方同环 %d，请选择更近心的一方", comment: ""),
                        pendingSetLeftScore
                    ))
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.9))
                    .multilineTextAlignment(.center)
                    HStack(spacing: 12) {
                        Button {
                            showClosestToCenter = false
                            VibrationManager.shared.vibrateMedium()
                            pendingClosestContinue?(true)
                            pendingClosestContinue = nil
                        } label: {
                            Text(viewModel.leftTeam.name)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(Theme.Archery.left)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        Button {
                            showClosestToCenter = false
                            VibrationManager.shared.vibrateMedium()
                            pendingClosestContinue?(false)
                            pendingClosestContinue = nil
                        } label: {
                            Text(viewModel.rightTeam.name)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(Theme.Archery.right)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button {
                    VibrationManager.shared.vibrateMedium()
                    showClosestToCenter = false
                    closestBothMissed = false
                    pendingClosestContinue = nil
                    if let room {
                        guard let version = shotOffVersion else { return }
                        room.submitSpecialty(.sport("repeat", 0, version))
                    } else {
                        viewModel.repeatShootOff()
                    }
                } label: {
                    Text(closestBothMissed
                         ? NSLocalizedString("archery_shoot_off_another_arrow", value: "Shoot another arrow", comment: "")
                         : NSLocalizedString("archery_repeat_shoot_off", value: "距离相同，继续加赛", comment: ""))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color.white.opacity(0.14))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("archery_shoot_off_repeat")
            }
            .padding(Theme.lg)
            .frame(width: dialogWidth)
            .background(Theme.scoreboardDialogSurface)
            .cornerRadius(16)
        }
        }
    }

    private func setArrowPicker(_ visible: Bool) {
        if let room, visible {
            guard !room.readOnly, let adapter = room.adapter as? NativeSpecialtyAdapter,
                  let root = adapter.data(room.projected), let version = roomRules.archeryVersion(root),
                  !viewModel.match.setCompletionPending else { return }
            arrowFrame = room.projected
            arrowVersion = version
        }
        showArrowPicker = visible
    }

    private func archeryRoster(left: Bool) -> AnyView? {
        let match = viewModel.match
        guard let players = match.rosterPlayers else { return nil }
        let count = players.count / 2
        let used = left ? match.arrowsLeftThisSet : match.arrowsRightThisSet
        let next = !match.finished && (0..<match.arrowsPerSet).contains(used) ? used % count : -1
        let accent = Theme.Archery.nextArrow
        return AnyView(HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { seat in
                let active = next == seat && left == match.currentShooterIsLeft
                let label = Text(players[(left ? 0 : count) + seat])
                Group {
                    if active { label.foregroundColor(.black) } else { label }
                }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, Theme.xs)
                    .frame(maxWidth: .infinity)
                    .frame(height: ArcheryRosterLayout.height)
                    .padding(.top, ArcheryRosterLayout.topInset)
                    .background(active ? accent : Color.clear)
                    .overlay(alignment: .bottom) {
                        if next == seat && !active {
                            Capsule().fill(accent).frame(width: 20, height: 3).padding(.bottom, Theme.Inset.compact)
                        }
                    }
                    .accessibilityAddTraits(active ? .isSelected : [])
            }
        }.background(.black.opacity(0.19)))
    }

    private var currentShooterName: String {
        viewModel.match.activeArcher.flatMap { $0.isEmpty ? nil : $0 } ?? (viewModel.currentShooterIsLeft ? viewModel.leftTeam.name : viewModel.rightTeam.name)
    }

    private func handleSetEnd(data: SetEndCallbackData) {
        clearSetEndPresentation()
        let presentationID = UUID()
        setEndPresentationID = presentationID
        pendingSetNumber = data.setNumber
        pendingSetLeftScore = data.finalLeftScore
        pendingSetRightScore = data.finalRightScore

        if viewModel.needsClosestToCenterDecision(
            leftArrowScore: data.finalLeftScore,
            rightArrowScore: data.finalRightScore
        ) {
            if data.finalLeftScore == 0 && data.finalRightScore == 0 {
                // 双方都脱靶无法判近心：弹窗只保留“继续加赛”，不再自动重赛。
                pendingClosestContinue = nil
                closestBothMissed = true
                showClosestToCenter = true
                return
            }
            closestBothMissed = false
            pendingClosestContinue = { leftWins in
                self.viewModel.applyClosestToCenter(leftWins: leftWins)
            }
            showClosestToCenter = true
            return
        }

        showSetEndOverlay = true
        pendingContinueUpdate = data.continueUpdate
        DispatchQueue.main.asyncAfter(deadline: .now() + archerySetEndOverlayDelay) {
            guard setEndPresentationID == presentationID else { return }
            let continueUpdate = pendingContinueUpdate
            clearSetEndPresentation()
            continueUpdate?()
        }
    }

    private func clearSetEndPresentation() {
        setEndPresentationID = nil
        showSetEndOverlay = false
        showClosestToCenter = false
        pendingContinueUpdate = nil
        pendingClosestContinue = nil
        closestBothMissed = false
    }

    private func calculateResponsiveScoreFontSize(containerWidth: CGFloat) -> CGFloat {
        let base: CGFloat = 120
        guard containerWidth > 0 else { return base }
        return min(240, max(base, base + (containerWidth - 400) * 0.15))
    }

    // MARK: - 统一结束比赛弹窗

    private var matchEndLinkedLocked: Bool {
        scoringLocked || room != nil
    }

    private func handleMatchEndChoice(_ choice: MatchEndChoice) {
        switch choice {
        case .save:
            if matchEndLinkedLocked {
                viewModel.clearEarlyFinishRequest()
            } else {
                viewModel.requestEarlyFinish()
            }
            viewModel.endGame()
        case .pause:
            pauseMatchAndExit()
        case .discard:
            discardMatchAndExit()
        case .saveCompleted:
            break
        }
    }

    /// 保存进度并退出：先落盘草稿并隐藏首页入口，再退出页面。
    private func pauseMatchAndExit() {
        guard room == nil, watchSessionId == nil,
              let sessionID = ManualResumeSessionStore.sessionID(for: recordID) else { return }
        viewModel.clearEarlyFinishRequest()
        saveGameRecordInRealTime(isGameFinished: false)
        Task { @MainActor in
            do {
                try await MatchEndSession.pause(sessionID: sessionID)
                suppressExitSnapshot = true
                performScoreboardExit(
                    onNavigationBack: onNavigationBack,
                    dismiss: dismiss
                )
            } catch {
                showToast(UserFacingError.message(for: error))
            }
        }
    }

    /// 结束并丢弃：阻止退出时写回快照并清除草稿，不生成正式记录。
    private func discardMatchAndExit() {
        guard room == nil, watchSessionId == nil,
              let sessionID = ManualResumeSessionStore.sessionID(for: recordID) else { return }
        suppressExitSnapshot = true
        Task { @MainActor in
            do {
                try await MatchEndSession.discard(sessionID: sessionID)
            } catch {
                suppressExitSnapshot = false
                showToast(UserFacingError.message(for: error))
                return
            }
            performScoreboardExit(
                onNavigationBack: onNavigationBack,
                dismiss: dismiss
            )
        }
    }

    private func startNewMatch() {
        if let watchSessionId {
            do {
                try watchLinkService.startNextIntentMatch(sessionId: watchSessionId)
            } catch {
                showToast(error.localizedDescription)
            }
            return
        }
        saveGameRecordInRealTime(isGameFinished: true)
        resetMatchPresentation()
        viewModel.startNewMatch()
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    private func resetMatchPresentation() {
        let previousIdentityRecord = recordID
        controller.beginNewMatch()
        recordID = ScoreboardRecordIdentity.next(prefix: GameType.archery.canonicalScoreboardIdentifier)
        ParticipantIdentityStore.shared.copySelections(from: previousIdentityRecord, to: recordID)
        showArrowPicker = false
        clearSetEndPresentation()
        showGameOverDialog = false
        viewModel.clearEarlyFinishRequest()
    }

    private func restoreResumeIfNeeded() {
        guard let recordId = initialResumeSessionId,
              let record = ManualResumeSessionStore.load(recordID: recordId) else {
            return
        }

        recordID = record.id
        controller.gameStartTime = record.startTime
        controller.gameActions = record.actions
        controller.gameRecordSaved = false

        if let data = record.stateSnapshot,
           let resumeState = try? JSONDecoder().decode(ArcheryResumeState.self, from: data) {
            controller.gameActions = resumeState.intentTimeline
            viewModel.restoreSession(resumeState)
            return
        }

        viewModel.restoreMatchFields(from: record)
    }

    private func applyRemoteArchery(_ update: PhoneWatchLinkService.LinkedSnapshotUpdate) {
        guard viewModel.applyRemote(update) else { return }
        if !viewModel.match.setCompletionPending { clearSetEndPresentation() }
        showGameOverDialog = viewModel.match.finished
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    private func saveGameRecordInRealTime(isGameFinished: Bool = false) {
        guard room == nil, watchSessionId == nil, confirmedLinkedRecordID != recordID else { return }
        let finished = isGameFinished || viewModel.gameFinished
        let hasProgress = !controller.getGameActions().isEmpty
            || viewModel.leftTeam.score != 0
            || viewModel.rightTeam.score != 0
            || (viewModel.leftTeam.sets ?? 0) != 0
            || (viewModel.rightTeam.sets ?? 0) != 0
            || finished
        let resumeState = ArcheryResumeState(
            state: viewModel.match,
            undoHistory: viewModel.resumeHistory,
            intentTimeline: controller.getGameActions(),
            detailedActions: viewModel.detailedActions,
            recordUndoCheckpoints: viewModel.recordUndoCheckpoints
        )
        let early = viewModel.earlyFinishRequested && finished && room == nil && watchSessionId == nil
        var extraData: [String: Any] = [
            "competitionFormat": viewModel.match.rules.competitionFormat.rawValue,
            "currentSet": viewModel.currentSet,
            "arrowsPerSet": viewModel.arrowsPerSet,
            "arrowsLeftThisSet": viewModel.arrowsLeftThisSet,
            "arrowsRightThisSet": viewModel.arrowsRightThisSet,
            "currentShooterIsLeft": viewModel.currentShooterIsLeft,
            "openingShooterIsLeft": viewModel.openingShooterIsLeft,
            "archeryFirstSetStartingShooter": viewModel.openingShooterIsLeft ? "left" : "right",
            "firstSetStartingShooter": viewModel.openingShooterIsLeft ? "left" : "right",
            "currentShooter": viewModel.currentShooterIsLeft ? "left" : "right",
            "team0ScreenSide": viewModel.match.sidesSwapped ? "right" : "left",
            "sidesSwapped": viewModel.match.sidesSwapped,
            "leftRingScore": viewModel.leftTeam.score,
            "rightRingScore": viewModel.rightTeam.score,
            "leftSets": viewModel.leftTeam.sets ?? 0,
            "rightSets": viewModel.rightTeam.sets ?? 0
        ]
        if early {
            // 提前结束：不判定胜者，并写入 endedEarly 标记（对齐 applyingEarlyFinish）。
            extraData[MatchEndSession.endedEarlyKey] = true
        }
        var configuration: [String: Any] = [
            ScoreboardRecordConfiguration.Key.scoreCoreGameType: ScoreCore.GameType.archeryDual.rawValue,
            "competitionFormat": viewModel.match.rules.competitionFormat.rawValue,
            "isSingles": viewModel.match.rules.competitionFormat == .singles,
            "servingSide": viewModel.openingShooterIsLeft ? MatchSide.left.rawValue : MatchSide.right.rawValue
        ]
        if let players = viewModel.match.archers, players.count == 4 || players.count == 6 {
            let count = players.count / 2
            extraData["teamCourtPlayers"] = players
            extraData["archeryTeam0Players"] = Array(players.prefix(count))
            extraData["archeryTeam1Players"] = Array(players.suffix(count))
            for (index, name) in players.enumerated() {
                configuration["team\(index / count + 1)Player\(index % count + 1)Name"] = name
            }
        }
        controller.saveRealtimeRecord(
            id: recordID,
            hasProgress: hasProgress,
            isFinished: finished,
            team1Name: viewModel.leftTeam.name,
            team2Name: viewModel.rightTeam.name,
            team1FinalScore: viewModel.leftTeam.sets ?? 0,
            team2FinalScore: viewModel.rightTeam.sets ?? 0,
            team1SetScore: viewModel.leftTeam.sets,
            team2SetScore: viewModel.rightTeam.sets,
            winnerComparison: early ? (left: 0, right: 0) : nil,
            extraData: extraData,
            detailedActions: viewModel.detailedActions,
            projectConfiguration: configuration,
            snapshot: resumeState,
            snapshotErrorLabel: "archery"
        )
    }

    private func shareFinishedMatch() {
        let text = "\(viewModel.leftTeam.name) \(viewModel.leftTeam.sets ?? 0) - \(viewModel.rightTeam.sets ?? 0) \(viewModel.rightTeam.name)"
        ScoreboardShareSupport.present(text: text)
    }
}

/// 需为 internal 以便 ScoreboardTemplate 通过 ScoreViewModelProtocol 派发调用 adjustSets（private 时协议走默认空实现，局分 +/- 不生效）
@Observable
class ArcheryViewModel: BaseScoreViewModel, ScoreEditGuarding {
    @ObservationIgnored var roomAction: ((SpecialtyAction) -> Bool)?
    private var sessionStore: ArcherySessionStore
    private var onSetEndCallback: ((SetEndCallbackData) -> Void)? = nil
    private var lastEvents: [ArcheryMatchEvent] = []
    private(set) var detailedActions: [DetailedScoreAction] = []
    private(set) var recordUndoCheckpoints: [ArcheryRecordUndoCheckpoint] = []
    private(set) var persistenceRevision = 0
    var mutationLocked = false
    /// 统一结束弹窗选择「提前结束并保存」时为 true：终场记录标 endedEarly 且不判胜者。
    private(set) var earlyFinishRequested = false
    var hasMatchProgress: Bool {
        !detailedActions.isEmpty
            || leftTeam.score != 0 || rightTeam.score != 0
            || (leftTeam.sets ?? 0) != 0 || (rightTeam.sets ?? 0) != 0
            || match.finished
    }
    func requestEarlyFinish() { earlyFinishRequested = true }
    func clearEarlyFinishRequest() { earlyFinishRequested = false }
    override var recordsUndoActionInternally: Bool { true }
    override var recordsExchangeActionInternally: Bool { true }
    override var recordsResetActionInternally: Bool { true }

    var match: ArcheryMatchState { sessionStore.state }
    var teamScreenLayout: TeamScreenLayout { sessionStore.teamScreenLayout }
    var sessionId: UUID { sessionStore.sessionId }
    var isLinked: Bool { sessionStore.isLinked }
    var linkedActionNotice: String? { sessionStore.linkedActionNotice }
    var resumeHistory: [ArcheryMatchState] { sessionStore.resumeHistory }

    var currentSet: Int { match.currentSet }
    var currentShooterIsLeft: Bool {
        get { match.currentShooterIsLeft }
        set { _ = apply(.selectShooter(isLeft: newValue), recordHistory: false) }
    }
    var openingShooterIsLeft: Bool { match.openingShooterIsLeft }
    var arrowsLeftThisSet: Int { match.arrowsLeftThisSet }
    var arrowsRightThisSet: Int { match.arrowsRightThisSet }
    var arrowsPerSet: Int { match.arrowsPerSet }

    override init(controller: BaseScoreboardController? = nil) {
        let defaults = DefaultParticipantNames.resolve(for: .archery)
        sessionStore = ArcherySessionStore(
            leftName: defaults.left,
            rightName: defaults.right
        )
        super.init(controller: controller)
        syncTeamsFromMatch()
    }

    func setOnSetEndCallback(_ callback: @escaping (SetEndCallbackData) -> Void) {
        onSetEndCallback = callback
    }

    func configureOpening(leftName: String, rightName: String, openingIsLeft: Bool, setup: SportsSetupResult? = nil) {
        sessionStore.configureOpening(leftName: leftName, rightName: rightName, openingIsLeft: openingIsLeft, setup: setup)
        recordUndoCheckpoints.removeAll()
        syncTeamsFromMatch()
    }

    override func confirmEditName(isLeft: Bool) {
        guard !mutationLocked,
              editState.editingSide == (isLeft ? .left : .right) else { return }
        let defaults = DefaultParticipantNames.resolve(for: .archery)
        let input = editState.currentInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = input.isEmpty ? (isLeft ? defaults.left : defaults.right) : input
        if let roomAction {
            _ = roomAction(.rename(seat: isLeft ? 0 : 1, name: resolved))
            editState.editingSide = nil
            editState.currentInput = ""
            return
        }
        let left = isLeft ? resolved : match.leftName
        let right = isLeft ? match.rightName : resolved
        guard apply(.setNames(left: left, right: right)) else { return }
        recordLocalScoreAction("snapshot|archery_edit_names|\(match.leftArrowSum),\(match.rightArrowSum)|\(match.leftSetPoints),\(match.rightSetPoints)"
        )
        editState.editingSide = nil
        editState.currentInput = ""
    }

    func restoreSession(_ resumeState: ArcheryResumeState) {
        let requiresMigration = resumeState.schemaVersion < 2
        sessionStore.restoreRecordState(
            requiresMigration ? resumeState.state.normalizedFromLegacyPhysicalSideSwap() : resumeState.state,
            undoHistory: requiresMigration
                ? resumeState.undoHistory.map { $0.normalizedFromLegacyPhysicalSideSwap() }
                : resumeState.undoHistory
        )
        detailedActions = resumeState.detailedActions
        let restoredCheckpoints = Array(resumeState.recordUndoCheckpoints.suffix(resumeHistory.count))
        recordUndoCheckpoints = Array(
            repeating: .legacy,
            count: max(0, resumeHistory.count - restoredCheckpoints.count)
        ) + restoredCheckpoints
        syncTeamsFromMatch()
    }

    func startNewMatch() {
        let reset = ArcheryMatchReducer().reduce(
            state: match,
            intent: .reset,
            at: Int64(Date().timeIntervalSince1970 * 1_000)
        ).state
        sessionStore = ArcherySessionStore(state: reset)
        earlyFinishRequested = false
        lastEvents.removeAll()
        detailedActions.removeAll()
        recordUndoCheckpoints.removeAll()
        syncTeamsFromMatch()
    }

    func attachLink(sessionId: UUID, service: PhoneWatchLinkService) {
        sessionStore.attachLink(sessionId: sessionId, service: service)
    }

    func detachLink() {
        sessionStore.detachLink()
    }

    func installRoomMatch(_ state: ArcheryMatchState) {
        sessionStore.replaceDisplayedState(state)
        syncTeamsFromMatch()
    }

    func clearLinkedActionNotice() { sessionStore.clearLinkedActionNotice() }

    @discardableResult
    func applyRemote(_ update: PhoneWatchLinkService.LinkedSnapshotUpdate) -> Bool {
        let previous = match
        guard sessionStore.installLinkedUpdate(update) else { return false }
        syncLinkedProjection()
        if match.setCompletionPending,
           (!previous.setCompletionPending
            || previous.pendingSetNumber != match.pendingSetNumber
            || previous.closestToCenterPending != match.closestToCenterPending) {
            presentPendingSet()
        }
        return true
    }

    func presentPendingSet() {
        guard match.setCompletionPending else { return }
        if match.closestToCenterPending {
            lastEvents = [.closestToCenterRequired(setNumber: match.pendingSetNumber, tiedArrowSum: match.leftArrowSum)]
        } else {
            lastEvents = [.setReady(
                setNumber: match.pendingSetNumber,
                leftArrowSum: match.leftArrowSum,
                rightArrowSum: match.rightArrowSum,
                pendingLeftSetPoints: match.pendingLeftSetPoints,
                pendingRightSetPoints: match.pendingRightSetPoints
            )]
        }
        handlePostReduceUI()
    }

    private func syncLinkedProjection() {
        detailedActions = sessionStore.linkedActions
        recordUndoCheckpoints.removeAll()
        controller?.gameActions = detailedActions.map { action in
            let code = ReducerScoreboardRecordPersistence.normalizedOperationCode(action.operationCode ?? action.type.rawValue)
            let scores = action.scores.map(String.init).joined(separator: ",")
            let sets = action.setScores.map(String.init).joined(separator: ",")
            return "\(action.epochMilliseconds ?? 0)|snapshot|\(code)|\(scores)|\(sets)"
        }
        syncTeamsFromMatch()
    }

    private func recordLocalScoreAction(_ action: @autoclosure () -> String) {
        if !isLinked { controller?.recordScoreAction(action: action()) }
    }

    func recordArrow(value: Int?) {
        guard !mutationLocked else { return }
        let shooter = match.currentShooter
        guard apply(.recordArrow(side: nil, value: value)) else { return }
        let label = value.map(String.init) ?? "M"
        recordLocalScoreAction("archery_arrow_\(shooter.rawValue)_\(label)")
        handlePostReduceUI()
    }

    func repeatShootOff() {
        guard !mutationLocked, apply(.repeatShootOff, recordHistory: false) else { return }
        recordLocalScoreAction("archery_repeat_shoot_off")
        syncTeamsFromMatch()
    }

    override func adjustScore(isLeft: Bool, delta: Int) {
        guard !mutationLocked else { return }
        if let roomAction {
            _ = roomAction(.sport("adjust_score", isLeft ? 0 : 1, delta))
            return
        }
        _ = apply(.adjustArrowSum(side: isLeft ? .left : .right, delta: delta))
    }

    func canAdjustMainScore(isLeft: Bool, delta: Int) -> Bool {
        match.canAdjustArrowSum(side: isLeft ? .left : .right, delta: delta)
    }

    func canAdjustSetScore(isLeft: Bool, delta: Int) -> Bool {
        match.canAdjustSetPoints(side: isLeft ? .left : .right, delta: delta)
    }

    func adjustSetPoints(isLeft: Bool, delta: Int) {
        guard !mutationLocked else { return }
        if let roomAction {
            _ = roomAction(.sport("adjust_sets", isLeft ? 0 : 1, delta))
            return
        }
        _ = apply(.adjustSetPoints(side: isLeft ? .left : .right, delta: delta))
    }

    func adjustSets(isLeft: Bool, delta: Int) {
        adjustSetPoints(isLeft: isLeft, delta: delta)
    }

    func getWinnerDisplayText() -> String {
        let name = getWinnerName()
        if name.isEmpty {
            return NSLocalizedString("draw_result", value: "平局", comment: "")
        }
        return String(format: NSLocalizedString("winner_named_format", value: "%@ 获胜", comment: ""), name)
    }

    func getWinnerName() -> String {
        guard match.finished, let side = match.winnerSide else { return "" }
        return side == .left ? match.leftName : match.rightName
    }

    override func addScore(isLeft: Bool, points: Int) {
        guard !mutationLocked, !match.finished else { return }
        let side: MatchSide? = editState.isEditMode ? (isLeft ? .left : .right) : nil
        if !editState.isEditMode {
            guard isLeft == match.currentShooterIsLeft else { return }
        }
        let accepted = apply(.recordArrow(side: side, value: points))
        guard accepted || !isLinked else { return }
        recordLocalScoreAction("\(isLeft ? "left" : "right") +\(max(0, points))")
        handlePostReduceUI()
    }

    override func subtractScore(isLeft: Bool, points: Int) {
        guard !mutationLocked, !match.finished else { return }
        let accepted = apply(.adjustArrowSum(side: isLeft ? .left : .right, delta: -max(0, points)))
        guard accepted || !isLinked else { return }
        recordLocalScoreAction("\(isLeft ? "left" : "right") -\(max(0, points))")
    }

    override func undo() -> Bool {
        guard roomAction == nil, !mutationLocked else { return false }
        let success = sessionStore.undo()
        if isLinked {
            syncLinkedProjection()
            return success
        }
        guard success else { return false }
        let checkpoint = recordUndoCheckpoints.popLast()
        if let recordedActionCount = checkpoint?.recordedActionCount {
            controller?.restoreRecordedActions(to: recordedActionCount)
        }
        if let detailedActionCount = checkpoint?.detailedActionCount {
            detailedActions = Array(detailedActions.prefix(
                max(0, min(detailedActionCount, detailedActions.count))
            ))
        }
        syncTeamsFromMatch()
        detailedActions.append(DetailedScoreAction(
            type: .undo,
            epochMilliseconds: Self.nowMilliseconds(),
            scores: [match.leftArrowSum, match.rightArrowSum],
            setScores: [match.leftSetPoints, match.rightSetPoints],
            setNumber: match.currentSet,
            operationCode: "archery_undo"
        ))
        recordLocalScoreAction("snapshot|archery_undo|\(match.leftArrowSum),\(match.rightArrowSum)|\(match.leftSetPoints),\(match.rightSetPoints)"
        )
        persistenceRevision &+= 1
        return true
    }

    override func exchangeSides() {
        if let roomAction {
            _ = roomAction(.sport("exchange_sides", 0, 0))
            return
        }
        guard !mutationLocked, !match.finished else { return }
        guard apply(.exchangeSides) else { return }
        recordLocalScoreAction("snapshot|exchange_sides|\(match.leftArrowSum),\(match.rightArrowSum)|\(match.leftSetPoints),\(match.rightSetPoints)"
        )
    }

    override func reset() {
        if let roomAction {
            _ = roomAction(.sport("reset", 0, 0))
            return
        }
        guard !mutationLocked else { return }
        if isLinked {
            _ = apply(.reset, recordHistory: false)
            return
        }
        super.reset()
        _ = apply(.reset, recordHistory: false)
        sessionStore.clearHistory()
        recordUndoCheckpoints.removeAll()
        recordLocalScoreAction("snapshot|reset|0,0|0,0")
    }

    func needsClosestToCenterDecision(leftArrowScore: Int, rightArrowScore: Int) -> Bool {
        match.needsClosestToCenter
            && match.leftArrowSum == leftArrowScore
            && match.rightArrowSum == rightArrowScore
    }

    func applyClosestToCenter(leftWins: Bool) {
        guard !mutationLocked else { return }
        _ = apply(.completeSet(closestToCenterWinner: leftWins ? .left : .right), recordHistory: false)
        if match.finished {
            gameFinished = true
        }
        syncTeamsFromMatch()
    }

    func continuePendingSetEnd() {
        guard !mutationLocked else { return }
        guard match.setCompletionPending, !match.closestToCenterPending else { return }
        _ = apply(.completeSet(closestToCenterWinner: nil), recordHistory: false)
        if match.finished {
            gameFinished = true
        }
        syncTeamsFromMatch()
    }

    override func endGame() {
        if let roomAction {
            _ = roomAction(.sport("finish", 0, 0))
            return
        }
        guard !mutationLocked else { return }
        guard apply(.finish) else { return }
        recordLocalScoreAction("snapshot|finish|\(match.leftArrowSum),\(match.rightArrowSum)|\(match.leftSetPoints),\(match.rightSetPoints)"
        )
        syncTeamsFromMatch()
    }

    @discardableResult
    private func apply(_ intent: ArcheryMatchIntent, recordHistory: Bool = true) -> Bool {
        if isLinked {
            let result = sessionStore.apply(intent, recordHistory: recordHistory)
            lastEvents = result.events
            syncLinkedProjection()
            return result.accepted
        }
        let before = match
        let checkpoint = ArcheryRecordUndoCheckpoint(
            recordedActionCount: controller?.recordedActionCount,
            detailedActionCount: detailedActions.count
        )
        let result = sessionStore.apply(intent, recordHistory: recordHistory)
        guard result.accepted else { return false }
        if recordHistory {
            recordUndoCheckpoints.append(checkpoint)
            if recordUndoCheckpoints.count > 100 {
                recordUndoCheckpoints.removeFirst()
            }
        }
        lastEvents = result.events
        appendDetailedActions(
            events: result.events,
            before: before,
            after: result.state,
            at: Self.nowMilliseconds()
        )
        syncTeamsFromMatch()
        persistenceRevision &+= 1
        return true
    }

    private static func nowMilliseconds() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1_000)
    }

    /// Records engine-owned boundaries so recap grouping never has to infer
    /// the current end/set for records written by this version of the app.
    private func appendDetailedActions(
        events: [ArcheryMatchEvent],
        before: ArcheryMatchState,
        after: ArcheryMatchState,
        at milliseconds: Int64
    ) {
        for event in events {
            let action: DetailedScoreAction
            switch event {
            case .arrowScored(let side, let points, let left, let right):
                action = .init(
                    type: .scoreChanged,
                    epochMilliseconds: milliseconds,
                    team: side == .left ? .team1 : .team2,
                    scores: [left, right],
                    setScores: [after.leftSetPoints, after.rightSetPoints],
                    setNumber: before.currentSet,
                    scoreChange: points,
                    operationCode: "archery_arrow"
                )
            case .arrowMissed(let side, let left, let right):
                action = .init(
                    type: .scoreChanged,
                    epochMilliseconds: milliseconds,
                    team: side == .left ? .team1 : .team2,
                    scores: [left, right],
                    setScores: [after.leftSetPoints, after.rightSetPoints],
                    setNumber: before.currentSet,
                    scoreChange: 0,
                    operationCode: "archery_miss"
                )
            case .setReady(let number, let left, let right, let pendingLeft, let pendingRight):
                action = .init(
                    type: .stateChanged,
                    epochMilliseconds: milliseconds,
                    scores: [left, right],
                    setScores: [pendingLeft, pendingRight],
                    setNumber: number,
                    operationCode: "archery_set_ready"
                )
            case .closestToCenterRequired(let number, let tiedScore):
                action = .init(
                    type: .stateChanged,
                    epochMilliseconds: milliseconds,
                    scores: [tiedScore, tiedScore],
                    setScores: [before.leftSetPoints, before.rightSetPoints],
                    setNumber: number,
                    operationCode: "archery_closest_to_center"
                )
            case .shootOffRepeated(let number):
                action = .init(
                    type: .stateChanged,
                    epochMilliseconds: milliseconds,
                    scores: [after.leftArrowSum, after.rightArrowSum],
                    setScores: [after.leftSetPoints, after.rightSetPoints],
                    setNumber: number,
                    operationCode: "archery_shoot_off_repeated"
                )
            case .setCompleted(let number, let winner, let leftSets, let rightSets):
                action = .init(
                    type: .setFinished,
                    epochMilliseconds: milliseconds,
                    team: winner.map { $0 == .left ? .team1 : .team2 },
                    scores: [before.leftArrowSum, before.rightArrowSum],
                    setScores: [leftSets, rightSets],
                    setNumber: number,
                    winner: winner.map { $0 == .left ? .team1 : .team2 },
                    operationCode: "archery_set_completed"
                )
            case .matchFinished(let winner):
                action = .init(
                    type: .matchFinished,
                    epochMilliseconds: milliseconds,
                    scores: [after.leftArrowSum, after.rightArrowSum],
                    setScores: [after.leftSetPoints, after.rightSetPoints],
                    setNumber: max(1, max(before.pendingSetNumber, before.currentSet)),
                    winner: winner.map { $0 == .left ? .team1 : .team2 },
                    operationCode: "finish"
                )
            case .arrowSumAdjusted(let side, let delta):
                action = .init(
                    type: .scoreChanged,
                    epochMilliseconds: milliseconds,
                    team: side == .left ? .team1 : .team2,
                    scores: [after.leftArrowSum, after.rightArrowSum],
                    setScores: [after.leftSetPoints, after.rightSetPoints],
                    setNumber: after.currentSet,
                    scoreChange: delta,
                    operationCode: "archery_adjust_arrow_sum"
                )
            case .setPointsAdjusted(let side, let delta):
                action = .init(
                    type: .stateChanged,
                    epochMilliseconds: milliseconds,
                    team: side == .left ? .team1 : .team2,
                    scores: [after.leftArrowSum, after.rightArrowSum],
                    setScores: [after.leftSetPoints, after.rightSetPoints],
                    setNumber: after.currentSet,
                    scoreChange: delta,
                    operationCode: "archery_adjust_set_points"
                )
            case .namesChanged:
                action = .init(
                    type: .stateChanged,
                    epochMilliseconds: milliseconds,
                    scores: [after.leftArrowSum, after.rightArrowSum],
                    setScores: [after.leftSetPoints, after.rightSetPoints],
                    setNumber: after.currentSet,
                    operationCode: "archery_edit_names"
                )
            case .openingShooterChanged, .shooterSelected:
                action = .init(
                    type: .stateChanged,
                    epochMilliseconds: milliseconds,
                    scores: [after.leftArrowSum, after.rightArrowSum],
                    setScores: [after.leftSetPoints, after.rightSetPoints],
                    setNumber: after.currentSet,
                    operationCode: "archery_shooter_changed"
                )
            case .sidesExchanged:
                action = .init(
                    type: .sideChanged,
                    epochMilliseconds: milliseconds,
                    scores: [after.leftArrowSum, after.rightArrowSum],
                    setScores: [after.leftSetPoints, after.rightSetPoints],
                    setNumber: after.currentSet,
                    operationCode: "exchange_sides"
                )
            case .matchReset:
                action = .init(
                    type: .reset,
                    epochMilliseconds: milliseconds,
                    scores: [0, 0],
                    setScores: [0, 0],
                    operationCode: "reset"
                )
            }
            detailedActions.append(action)
        }
    }

    private func handlePostReduceUI() {
        for event in lastEvents {
            switch event {
            case .closestToCenterRequired(let setNumber, _):
                let data = SetEndCallbackData(
                    finalLeftScore: match.leftArrowSum,
                    finalRightScore: match.rightArrowSum,
                    winnerName: NSLocalizedString("draw_result", value: "平局", comment: ""),
                    setNumber: setNumber,
                    leftSets: match.leftSetPoints,
                    rightSets: match.rightSetPoints,
                    leftGames: nil,
                    rightGames: nil,
                    shouldChangeSides: false,
                    isGameFinished: false,
                    continueUpdate: { [weak self] in
                        self?.applyClosestToCenter(leftWins: true)
                    }
                )
                onSetEndCallback?(data)
            case .setReady(let setNumber, let leftArrow, let rightArrow, let pendingLeft, let pendingRight):
                let winnerName: String
                if leftArrow > rightArrow {
                    winnerName = match.leftName
                } else if rightArrow > leftArrow {
                    winnerName = match.rightName
                } else {
                    winnerName = NSLocalizedString("draw_result", value: "平局", comment: "")
                }
                let isMatchFinished = pendingLeft >= match.rules.setPointsToWin || pendingRight >= match.rules.setPointsToWin
                let data = SetEndCallbackData(
                    finalLeftScore: leftArrow,
                    finalRightScore: rightArrow,
                    winnerName: winnerName,
                    setNumber: setNumber,
                    leftSets: pendingLeft,
                    rightSets: pendingRight,
                    leftGames: nil,
                    rightGames: nil,
                    shouldChangeSides: false,
                    isGameFinished: isMatchFinished,
                    continueUpdate: { [weak self] in
                        self?.continuePendingSetEnd()
                    }
                )
                onSetEndCallback?(data)
            case .matchFinished:
                gameFinished = true
                controller?.performVibration(type: .heavy)
            case .shootOffRepeated:
                break
            default:
                break
            }
        }
    }

    private func syncTeamsFromMatch() {
        leftTeam.name = match.leftName
        rightTeam.name = match.rightName
        leftTeam.score = match.leftArrowSum
        rightTeam.score = match.rightArrowSum
        leftTeam.sets = match.leftSetPoints
        rightTeam.sets = match.rightSetPoints
        sidesSwapped = match.sidesSwapped
        gameFinished = match.finished
    }

    func restoreMatchFields(from record: ManualScoreboardResumeState) {
        let config = record.projectConfiguration
        let extra = record.extraData
        let raw = (config?["competitionFormat"]?.value ?? extra?["competitionFormat"]?.value) as? String
        let rules = ArcheryMatchRules.forFormat(raw.flatMap(CompetitionFormat.init(rawValue:)))
        let data = (extra ?? [:]).merging(config ?? [:]) { _, configured in configured }
        let names = ScoreboardRecordConfiguration.archeryRoster(data, format: rules.competitionFormat)
        let first = (data["archeryFirstSetStartingShooter"]?.value ?? data["firstSetStartingShooter"]?.value
            ?? data["servingSide"]?.value) as? String
        let left = extra?["leftSets"]?.value as? Int ?? record.team1SetScore ?? 0
        let right = extra?["rightSets"]?.value as? Int ?? record.team2SetScore ?? 0
        let shootOff = left == rules.setPointsToWin - 1 && left == right
        var next = ArcheryMatchState(
            leftName: record.team1Name, rightName: record.team2Name,
            currentShooterIsLeft: extra?["currentShooterIsLeft"]?.value as? Bool ?? (data["currentShooter"]?.value as? String != "right"),
            openingShooterIsLeft: extra?["openingShooterIsLeft"]?.value as? Bool ?? (first != "right"),
            archers: names, rules: rules
        )
        next.leftArrowSum = extra?["leftRingScore"]?.value as? Int ?? 0
        next.rightArrowSum = extra?["rightRingScore"]?.value as? Int ?? 0
        next.leftSetPoints = left
        next.rightSetPoints = right
        next.currentSet = max(1, extra?["currentSet"]?.value as? Int ?? 1)
        next.arrowsPerSet = shootOff ? rules.shootOffArrowsPerSet : rules.normalArrowsPerSet
        next.arrowsLeftThisSet = max(0, extra?["arrowsLeftThisSet"]?.value as? Int ?? 0)
        next.arrowsRightThisSet = max(0, extra?["arrowsRightThisSet"]?.value as? Int ?? 0)
        next.sidesSwapped = extra?["sidesSwapped"]?.value as? Bool ?? (data["team0ScreenSide"]?.value as? String == "right")
        sessionStore.replaceDisplayedState(next)
        syncTeamsFromMatch()
    }
}

/// 射箭中间层：发球箭头 + 左右半区点击，仅比左右半区高一层，由 Template 插在按钮与菜单之下；编辑模式下不显示、不响应，与羽毛球等共用模板行为一致
private struct ArcheryMiddleLayer: View {
    var viewModel: ArcheryViewModel
    @Binding var showArrowPicker: Bool
    var controller: BaseScoreboardController
    var isEditMode: Bool
    var scoringLocked: Bool = false
    var indicatorColor: Color = Theme.Chrome.serving

    var body: some View {
        Group {
            if !isEditMode && !viewModel.gameFinished {
                let match = viewModel.match
                let hasRoster = match.rosterPlayers != nil
                Text(ArcheryDisplayProgress.text(set: match.currentSet, leftArrows: match.arrowsLeftThisSet,
                    rightArrows: match.arrowsRightThisSet, arrowsPerSet: match.arrowsPerSet,
                    shootOff: match.isShootOffSet, regulationSets: match.rules.setPointsToWin - 1))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, Theme.Inset.field)
                    .padding(.vertical, hasRoster ? Theme.xs : Theme.Inset.chip)
                    .background(.black.opacity(0.38), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, hasRoster ? ArcheryRosterLayout.topInset + ArcheryRosterLayout.height + ArcheryRosterLayout.badgeGap : Theme.Inset.block)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("archery_progress_badge")
            }
            if !isEditMode && !viewModel.gameFinished && !scoringLocked {
                GeometryReader { geo in
                    let indicatorSize = ScoreboardLayoutMetrics.serveIndicatorSize(
                        halfViewportSize: CGSize(width: geo.size.width / 2, height: geo.size.height)
                    )
                    CenterLineServeIndicator(
                        isLeftServing: viewModel.teamScreenLayout.screenSide(
                            of: viewModel.currentShooterIsLeft ? .team0 : .team1
                        ) == .left,
                        triangleSize: indicatorSize,
                        color: indicatorColor
                    )
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
                .allowsHitTesting(false)

                GeometryReader { geo in
                    HStack(spacing: 0) {
                        Color.clear
                            .frame(width: geo.size.width / 2)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                viewModel.currentShooterIsLeft = viewModel.teamScreenLayout.engineSide(onScreen: .left) == .left
                                showArrowPicker = true
                                controller.performVibration(type: .light)
                            }
                        Color.clear
                            .frame(width: geo.size.width / 2)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                viewModel.currentShooterIsLeft = viewModel.teamScreenLayout.engineSide(onScreen: .right) == .left
                                showArrowPicker = true
                                controller.performVibration(type: .light)
                            }
                    }
                }
                .padding(.top, Theme.Inset.archeryHeader)
                .padding(.bottom, Theme.Inset.bottomActions)
            }
        }
    }
}

#Preview {
    NavigationStack {
        ArcheryScoreboardView()
    }
}
