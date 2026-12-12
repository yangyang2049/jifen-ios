//
//  ScoreboardTemplate.swift
//  jifen
//
//  Scoreboard template - reusable UI component
//

import SwiftUI
import UIKit
import ScoreCore

/// Shared scoreboard name editor aligned with HarmonyOS `TeamNameField`.
/// It keeps a consistent responsive width and always exposes common names
/// through the trailing chevron while preserving direct text entry.
struct ScoreboardNameEditorField: View {
    let placeholder: String
    @Binding var text: String
    let nameType: NameType
    let scoreboardFont: ScoreboardFont
    var textColor: Color = .white
    var onSubmit: (() -> Void)?
    var onSelection: ((String) -> Void)?
    var accessibilityIdentifier: String?

    @State private var showCommonNameSelector = false

    private var screenWidth: CGFloat {
        max(AppScreen.bounds.width, AppScreen.bounds.height)
    }

    private var preferredWidth: CGFloat {
        ScoreboardLayoutMetrics.scoreboardNameEditorWidth(screenWidth: screenWidth)
    }

    private var fieldHeight: CGFloat {
        ScoreboardLayoutMetrics.scoreboardNameEditorHeight(screenWidth: screenWidth)
    }

    private var fieldFontSize: CGFloat {
        ScoreboardLayoutMetrics.scoreboardNameEditorFontSize(screenWidth: screenWidth)
    }

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 4) {
                TextField(placeholder, text: $text)
                    .font(scoreboardFont.swiftUIFont(size: fieldFontSize, weight: .bold))
                    .foregroundStyle(textColor)
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.plain)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .onSubmit {
                        saveCurrentNameIfNeeded()
                        onSubmit?()
                    }

                Button {
                    showCommonNameSelector = true
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(textColor.opacity(0.9))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .scoreboardMinimumTouchTarget()
                .accessibilityLabel(
                    NSLocalizedString("common_names_title", value: "常用名称", comment: "")
                )
            }
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .frame(width: min(preferredWidth, proxy.size.width), height: fieldHeight)
            .background(
                // 对齐安卓 ScoreboardNameEditField：填充/边框随主题控制色（textColor）派生，
                // 白底主题（wrb）下传入深色控制色，避免白字白底看不见。
                RoundedRectangle(cornerRadius: 8)
                    .fill(textColor.opacity(0.15))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(textColor.opacity(0.6), lineWidth: 2)
            )
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(height: fieldHeight)
        .accessibilityIdentifier(accessibilityIdentifier ?? "")
        .sheet(isPresented: $showCommonNameSelector) {
            CommonNameSelectorDialog(nameType: nameType) { selectedName in
                text = selectedName
                saveNameIfNeeded(selectedName)
                onSelection?(selectedName)
            }
        }
    }

    private func saveCurrentNameIfNeeded() {
        saveNameIfNeeded(text)
    }

    private func saveNameIfNeeded(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Task {
            await CommonNamesManager.shared.saveNameIfNeeded(trimmed, nameType)
        }
    }
}

struct ScoreboardTemplate: View {
    @Environment(\.scoreboardEditAboveMenu) private var editAboveMenu
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isCoScoringBoard) private var isCoScoringBoard
    @Environment(\.scoreboardUsageHintCoordinator) private var usageHintCoordinator
    @State private var config: TemplateConfig
    @State private var typographySession: ScoreboardTypographySession
    // Refresh parent-owned overlay state instead of retaining its initial closure in config.
    private let contentOverlayProvider: ((Bool, Color) -> AnyView)?
    private let showsReset: Bool
    var onBack: (() -> Void)? = nil

    init(
        config: TemplateConfig,
        typographySession: ScoreboardTypographySession? = nil,
        showsReset: Bool = true,
        onBack: (() -> Void)? = nil,
        initialShowMenu: Bool = false
    ) {
        self._config = State(initialValue: config)
        self._typographySession = State(initialValue: typographySession ?? ScoreboardTypographySession(
            styleID: ScoreboardStyleID(gameType: config.gameType)
        ))
        self._appearance = State(initialValue: ScoreboardAppearanceSnapshot.current(
            styleID: ScoreboardStyleID(gameType: config.gameType)
        ))
        self._showMenu = State(initialValue: initialShowMenu)
        self.contentOverlayProvider = config.contentOverlayProvider
        self.showsReset = showsReset
        self.onBack = onBack
    }
    @State private var showMenu: Bool
    @State private var isEditMode: Bool = false
    @State private var showToast: Bool = false
    @State private var toastMessage: String = ""
    @State private var hideButtonsForScreenshot: Bool = false
    @State private var menuConfirm = ScoreboardMenuConfirmState()
    @State private var pendingTapSide: Bool?
    @State private var pendingTapAt: Date = .distantPast
    @State private var tapGeneration = 0
    @State private var appearance = ScoreboardAppearanceSnapshot.current()
    @State private var preferences = PreferencesManager.shared
    @State private var chromeButtonsVisible = true
    @State private var immersiveGeneration = 0
    @State private var showDisplaySettings = false
    @State private var styleEditorUiState = ScoreboardStyleEditorUiState()
    @State private var styleEditorController: ScoreboardStyleEditorController?
    @State private var photoTitle = ""
    @State private var photoTitleDraft = ""
    private let doubleTapWindow: TimeInterval = 0.24
    private var scoringEnabled: Bool { config.scoringEnabledProvider?() ?? true }

    private var doubleTapSubtractEnabled: Bool {
        appearance.doubleTapSubtract
            && scoringEnabled
            && !config.viewModel.gameFinished
            && (exactScoreCoreGameType.map(ScoreboardUsageHintHelper.supportsDoubleTapSubtract) ?? false)
    }

    /// 双击减分 / 防误触清单按 ScoreCore 精确类型判定：`config.gameType` 是粗粒度
    /// 目录类型（不区分单双打），这里结合双打态解析出精确类型。
    private var exactScoreCoreGameType: ScoreCore.GameType? {
        config.gameType.scoreCoreGameType(isSingles: config.isDoublesModeProvider?() != true)
    }

    private var isStyleEditing: Bool { styleEditorController?.isEditing == true }
    private var usesPhotoTheme: Bool {
        appearance.styleProfileV2.isPhotoTheme && ScoreboardStyleProfileV2.supportsPhotoTheme(typographySession.styleID)
    }
    private var photoTitleKey: String { "scoreboard_match_title_" + typographySession.styleID.rawValue }
    private var hasFootballClock: Bool { config.gameType == .football || config.gameType == .football5v5 }

    /// The scoreboard deliberately fills the whole display, so the geometry
    /// safe-area inset may be zero after `ignoresSafeArea()`. On iPad the
    /// status bar remains visible; keep a window fallback so the top edit/done
    /// button sits below it without changing the compact phone layout.
    private var activeWindowSafeAreaInsets: UIEdgeInsets {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first
        return scene?.windows.first(where: \.isKeyWindow)?.safeAreaInsets
            ?? scene?.windows.first?.safeAreaInsets
            ?? .zero
    }

    private func openStyleEditor() {
        let styleID = typographySession.styleID
        if styleEditorController?.styleID != styleID {
            styleEditorController = ScoreboardStyleEditorController(
                styleID: styleID,
                capabilities: ScoreboardStyleV2Registry.capabilities(for: styleID)
            )
        }
        styleEditorController?.updateFromPreferences()
        styleEditorController?.open(typographySession: typographySession)
    }
    
    var body: some View {
        GeometryReader { geometry in
            let isLandscape = geometry.size.width >= geometry.size.height
            let topChromeInset = Theme.usesPadLayout
                ? max(geometry.safeAreaInsets.top, activeWindowSafeAreaInsets.top)
                : 0
            let panelSize = CGSize(
                width: isLandscape ? geometry.size.width / 2 : geometry.size.width,
                height: isLandscape ? geometry.size.height : geometry.size.height / 2
            )
            ZStack {
                // Background
                appearance.palette.background.ignoresSafeArea(.all)
                
                // Main content adapts to landscape and portrait.
                let contentLayout = isLandscape
                    ? AnyLayout(HStackLayout(spacing: 0))
                    : AnyLayout(VStackLayout(spacing: 0))
                if usesPhotoTheme && !isEditMode {
                    photoScene
                } else {
                contentLayout {
                    // Left team
                    if let baseViewModel = config.viewModel as? BaseScoreViewModel {
                        let leftLogicalIsLeft = logicalIsLeft(forScreen: true)
                        let leftTeam = team(onScreen: true, viewModel: baseViewModel)
                        TeamSection(
                            team: leftTeam,
                            isLeft: leftLogicalIsLeft,
                            scoreFontSize: config.scoreFontSize,
                            scoreText: scoreText(for: leftTeam, isLeft: leftLogicalIsLeft),
                            isEditMode: isEditMode,
                            editState: baseViewModel.editState,
                            scoreboardFont: typographyPreference.font,
                            palette: appearance.palette,
                            backgroundColor: panelColor(forScreen: true),
                            foregroundColor: panelForegroundColor(forScreen: true),
                            styleProfile: appearance.styleProfileV2,
                            scoreMultiplier: scoreMultiplier,
                            nameMultiplier: nameMultiplier,
                            secondaryMultiplier: secondaryMultiplier,
                            fontRefreshTrigger: 0,
                            onScoreTap: { points in
                                guard !isStyleEditing else { return }
                                VibrationManager.shared.vibrateLight()
                                config.viewModel.addScore(isLeft: leftLogicalIsLeft, points: points)
                            },
                            onScoreSubtract: { points in
                                guard !isStyleEditing else { return }
                                VibrationManager.shared.vibrateLight()
                                config.viewModel.subtractScore(isLeft: leftLogicalIsLeft, points: points)
                            },
                            onScoreAdjust: { (isLeft, delta) in
                                applyScoreAdjust(viewModel: config.viewModel, isLeft: isLeft, delta: delta)
                            },
                            onSetsAdjust: { (isLeft, delta) in
                                applySetsAdjust(viewModel: config.viewModel, isLeft: isLeft, delta: delta)
                            },
                            onGamesAdjust: nil,
                            onStartEditName: {
                                baseViewModel.startEditName(isLeft: leftLogicalIsLeft)
                            },
                            onUpdateInput: { value in
                                baseViewModel.updateInput(isLeft: leftLogicalIsLeft, value: value)
                            },
                            onConfirmEditName: {
                                baseViewModel.confirmEditName(isLeft: leftLogicalIsLeft)
                            },
                            onAvatarChange: { avatar in
                                applyAvatar(avatar, logicalLeft: leftLogicalIsLeft, viewModel: baseViewModel)
                            },
                            gameType: config.gameType,
                            nameType: config.nameType,
                            isDoublesMode: config.isDoublesModeProvider?() ?? false,
                            scoringOptions: config.controller.getScoringOptions()
                        )
                        .frame(width: panelSize.width, height: panelSize.height, alignment: .leading)
                        .accessibilityIdentifier("scoreboard_left_panel")
                        .contentShape(Rectangle())
                        .allowsHitTesting(!isEditMode || true) // Allow hit testing for buttons in edit mode
                        .gesture(scoreTapGesture(isLeft: leftLogicalIsLeft, panelSize: panelSize))
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 50)
                                .onEnded { value in
                                    // Swipe left to undo
                                    if config.showsUndo, scoringEnabled,
                                       value.translation.width < -50 && abs(value.translation.height) < 50 {
                                        if !isEditMode {
                                            let success = config.viewModel.undo()
                                            if success {
                                                config.controller.performVibration(type: .light)
                                                showToastMessage(NSLocalizedString("undone", value: "已撤销", comment: "Undo done"))
                                            } else {
                                                showToastMessage(NSLocalizedString("no_undo_available", value: "没有可撤销的操作", comment: ""))
                                            }
                                        }
                                    } else if scoringEnabled,
                                              supportsPanelSwipeScoring,
                                              !isEditMode,
                                              abs(value.translation.height) > 50 && abs(value.translation.width) < 50 {
                                        pendingTapSide = nil
                                        tapGeneration += 1
                                        if value.translation.height < 0 {
                                            VibrationManager.shared.vibrateLight()
                                            config.viewModel.addScore(isLeft: leftLogicalIsLeft, points: 1)
                                        } else {
                                            VibrationManager.shared.vibrateLight()
                                            config.viewModel.subtractScore(isLeft: leftLogicalIsLeft, points: 1)
                                        }
                                        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
                                    }
                                }
                        )
                        
                        // Right team
                        let rightLogicalIsLeft = logicalIsLeft(forScreen: false)
                        let rightTeam = team(onScreen: false, viewModel: baseViewModel)
                        TeamSection(
                            team: rightTeam,
                            isLeft: rightLogicalIsLeft,
                            scoreFontSize: config.scoreFontSize,
                            scoreText: scoreText(for: rightTeam, isLeft: rightLogicalIsLeft),
                            isEditMode: isEditMode,
                            editState: baseViewModel.editState,
                            scoreboardFont: typographyPreference.font,
                            palette: appearance.palette,
                            backgroundColor: panelColor(forScreen: false),
                            foregroundColor: panelForegroundColor(forScreen: false),
                            styleProfile: appearance.styleProfileV2,
                            scoreMultiplier: scoreMultiplier,
                            nameMultiplier: nameMultiplier,
                            secondaryMultiplier: secondaryMultiplier,
                            fontRefreshTrigger: 0,
                            onScoreTap: { points in
                                guard !isStyleEditing else { return }
                                VibrationManager.shared.vibrateLight()
                                config.viewModel.addScore(isLeft: rightLogicalIsLeft, points: points)
                            },
                            onScoreSubtract: { points in
                                guard !isStyleEditing else { return }
                                VibrationManager.shared.vibrateLight()
                                config.viewModel.subtractScore(isLeft: rightLogicalIsLeft, points: points)
                            },
                            onScoreAdjust: { (isLeft, delta) in
                                applyScoreAdjust(viewModel: config.viewModel, isLeft: isLeft, delta: delta)
                            },
                            onSetsAdjust: { (isLeft, delta) in
                                applySetsAdjust(viewModel: config.viewModel, isLeft: isLeft, delta: delta)
                            },
                            onGamesAdjust: nil,
                            onStartEditName: {
                                baseViewModel.startEditName(isLeft: rightLogicalIsLeft)
                            },
                            onUpdateInput: { value in
                                baseViewModel.updateInput(isLeft: rightLogicalIsLeft, value: value)
                            },
                            onConfirmEditName: {
                                baseViewModel.confirmEditName(isLeft: rightLogicalIsLeft)
                            },
                            onAvatarChange: { avatar in
                                applyAvatar(avatar, logicalLeft: rightLogicalIsLeft, viewModel: baseViewModel)
                            },
                            gameType: config.gameType,
                            nameType: config.nameType,
                            isDoublesMode: config.isDoublesModeProvider?() ?? false,
                            scoringOptions: config.controller.getScoringOptions()
                        )
                        .frame(width: panelSize.width, height: panelSize.height, alignment: .leading)
                        .accessibilityIdentifier("scoreboard_right_panel")
                        .contentShape(Rectangle())
                        .allowsHitTesting(!isEditMode || true) // Allow hit testing for buttons in edit mode
                        .gesture(scoreTapGesture(isLeft: rightLogicalIsLeft, panelSize: panelSize))
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 50)
                                .onEnded { value in
                                    // Swipe left to undo
                                    if config.showsUndo, scoringEnabled,
                                       value.translation.width < -50 && abs(value.translation.height) < 50 {
                                        if !isEditMode {
                                            let success = config.viewModel.undo()
                                            if success {
                                                config.controller.performVibration(type: .light)
                                                showToastMessage(NSLocalizedString("undone", value: "已撤销", comment: "Undo done"))
                                            } else {
                                                showToastMessage(NSLocalizedString("no_undo_available", value: "没有可撤销的操作", comment: ""))
                                            }
                                        }
                                    } else if scoringEnabled,
                                              supportsPanelSwipeScoring,
                                              !isEditMode,
                                              abs(value.translation.height) > 50 && abs(value.translation.width) < 50 {
                                        pendingTapSide = nil
                                        tapGeneration += 1
                                        if value.translation.height < 0 {
                                            VibrationManager.shared.vibrateLight()
                                            config.viewModel.addScore(isLeft: rightLogicalIsLeft, points: 1)
                                        } else {
                                            VibrationManager.shared.vibrateLight()
                                            config.viewModel.subtractScore(isLeft: rightLogicalIsLeft, points: 1)
                                        }
                                        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
                                    }
                                }
                        )
                    }
                }
                
                }
                if usesPhotoTheme && isEditMode {
                    ScoreboardPhotoTitleField(title: $photoTitleDraft)
                        .padding(.top, topChromeInset + 8)
                        .frame(maxHeight: .infinity, alignment: .top)
                }

                // Edit / done stays immediately above the bottom-right Menu slot.
                if shouldShowChromeButtons && (scoringEnabled || isEditMode) && config.showsLocalMutatingChrome {
                    VStack {
                        if editAboveMenu { Spacer() }
                        HStack {
                            Spacer()
                            Button(action: {
                            if isEditMode {
                                // Exit edit mode - confirm any pending edits
                                if let baseViewModel = config.viewModel as? BaseScoreViewModel {
                                    let pendingName = baseViewModel.editState.currentInput
                                        .trimmingCharacters(in: .whitespacesAndNewlines)
                                    if !pendingName.isEmpty {
                                        Task {
                                            await CommonNamesManager.shared.saveNameIfNeeded(pendingName, config.nameType)
                                        }
                                    }
                                    baseViewModel.confirmEditName(isLeft: true)
                                    baseViewModel.confirmEditName(isLeft: false)
                                }
                            }
                            isEditMode.toggle()
                            if let baseViewModel = config.viewModel as? BaseScoreViewModel {
                                baseViewModel.toggleEditMode()
                            }
                            config.controller.performVibration(type: .medium)
                            }) {
                                Image(systemName: isEditMode ? "checkmark" : "pencil")
                                .font(.system(size: ScoreboardConstants.buttonIconSize))
                                .foregroundColor(.white)
                                .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                                .background(
                                    Circle()
                                        .fill(isEditMode ? Color(hex: "00C853") : appearance.palette.chrome)
                                )
                            }
                            .accessibilityIdentifier("scoreboard_edit_button")
                            .accessibilityLabel(isEditMode ? NSLocalizedString("done", value: "完成", comment: "") : NSLocalizedString("edit", value: "编辑", comment: ""))
                            .padding(.trailing, ScoreboardConstants.buttonPadding)
                            .padding(.bottom, editAboveMenu ? ScoreboardConstants.editButtonBottomPadding : 0)
                            .padding(.top, editAboveMenu ? 0 : ScoreboardConstants.buttonPadding + topChromeInset)
                        }
                        if !editAboveMenu { Spacer() }
                    }
                    .ignoresSafeArea(.all, edges: editAboveMenu ? [.bottom, .trailing] : .top)
                }

                
                // Bottom buttons (back left, menu right) - only show when not in edit mode
                if !isEditMode && shouldShowChromeButtons {
                    VStack {
                        Spacer()
                        HStack {
                            // Back button always exists; immersive mode only toggles chrome visibility.
                            Button(action: {
                                config.controller.performVibration(type: .heavy)

                                if isCoScoringBoard {
                                    onBack?()
                                } else if config.controller.handleExitClick() {
                                    performBack()
                                } else {
                                    toastMessage = NSLocalizedString("press_again_to_exit", comment: "Press again to exit")
                                    showToast = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                        showToast = false
                                    }
                                    revealImmersiveChrome()
                                }
                            }) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: ScoreboardConstants.buttonIconSize))
                                    .foregroundColor(.white)
                                    .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                                    .background(
                                        Circle()
                                            .fill(appearance.palette.chrome)
                                    )
                            }
                            .modifier(ScoreboardBackButtonAccessibility(isBack: true))
                            .padding(.leading, ScoreboardConstants.buttonPadding)
                            .padding(.bottom, ScoreboardConstants.buttonPadding)

                            Spacer()

                            // Menu button (bottom right)
                            Button(action: {
                                showMenu.toggle()
                                config.controller.performVibration(type: .medium)
                            }) {
                                Image(systemName: "line.3.horizontal")
                                    .font(.system(size: ScoreboardConstants.buttonIconSize))
                                    .foregroundColor(.white)
                                    .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                                    .background(
                                        Circle()
                                            .fill(appearance.palette.chrome)
                                    )
                            }
                            .accessibilityIdentifier("scoreboard_menu_button")
                            .padding(.trailing, ScoreboardConstants.buttonPadding)
                            .padding(.bottom, ScoreboardConstants.buttonPadding)

                        }
                }
                .ignoresSafeArea(.all, edges: [.bottom, .leading, .trailing]) // Full screen, not in safe area
                }

                // 中间层：仅比左右半区高一层，在编辑/底部按钮与菜单之下（如射箭的发球箭头+半区点击）；传入 isEditMode 以便编辑时隐藏/禁用，并传入指示器色
                if !isEditMode && !isStyleEditing && !showDisplaySettings,
                   !(usesPhotoTheme && hasFootballClock), let provider = contentOverlayProvider {
                    provider(isEditMode, appearance.serverIndicatorColor)
                        .environment(\.scoreboardServerIndicatorStyle, appearance.styleProfileV2.serverIndicatorStyle ?? "arrow")
                        .environment(\.scoreboardServerIndicatorGame, typographySession.styleID.rawValue)
                        .opacity(!hasFootballClock && appearance.styleProfileV2.serverIndicatorHidden ? 0 : 1)
                        .frame(maxHeight: .infinity, alignment: hasFootballClock ? .top : .center)
                        .allowsHitTesting(!showMenu)
                }

                if shouldShowImmersiveRevealZones {
                    ImmersiveCornerRevealZones(onReveal: revealImmersiveChrome)
                }

                // Menu dialog
                MenuDialog(
                    isVisible: showMenu,
                    onClose: {
                        menuConfirm.clear()
                        showMenu = false
                    },
                    onMenuItemClick: { action in
                        handleMenuItemClick(action)
                    },
                    showEndGame: config.showsLocalMutatingChrome && (config.showEndGame
                        || config.gameType == .football
                        || config.gameType == .basketball
                        || config.gameType == .simpleScore),
                    resetConfirming: menuConfirm.resetConfirming,
                    items: ScoreboardMenuItemBuilder.defaultItems(
                        showEndGame: config.showsLocalMutatingChrome && (config.showEndGame
                            || config.gameType == .football
                            || config.gameType == .basketball
                            || config.gameType == .simpleScore),
                        showExchangeSide: config.showsLocalMutatingChrome && config.showsExchangeSides,
                        showSettleMatch: config.showSettleMatch && config.showsLocalMutatingChrome,
                        resetConfirming: menuConfirm.resetConfirming,
                        exchangeConfirming: menuConfirm.exchangeConfirming,
                        finishConfirming: menuConfirm.finishConfirming,
                        settleConfirming: menuConfirm.settleConfirming,
                        scoringEnabled: scoringEnabled,
                        extraItems: config.extraMenuItemsProvider?() ?? []
                    ).filter { item in
                        if !config.showsLocalMutatingChrome {
                            return !["undo", ScoreboardMenuActionID.exchangeSide.rawValue, "reset", "endGame", "settleMatch"].contains(item.action)
                        }
                        if !config.showsUndo, item.action == "undo" { return false }
                        return showsReset || item.action != "reset"
                    },
                    analyticsGameType: config.gameType
                )
                
                // Toast message
                if showToast {
                    ToastView(message: toastMessage)
                        .allowsHitTesting(false)
                }
                
            }
            .animation(.easeInOut(duration: 0.2), value: showMenu)
            .ignoresSafeArea(.all) // Ignore safe area for entire ZStack
            .background(
                // Two-finger gesture detector
                TwoFingerSwipeDownView(
                    enabled: config.controller.swipeScreenshotEnabled && !isEditMode,
                    onSwipeDown: {
                        handleScreenshotGesture()
                    }
                )
            )
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.55)
                    .onEnded { _ in
                        guard !isStyleEditing, !isEditMode else { return }
                        showMenu = true
                        config.controller.performVibration(type: .medium)
                    }
            )
        }
        // Match the rally scoreboards: let GeometryReader measure the complete
        // display, including the home-indicator area. Ignoring the safe area only
        // on the inner ZStack leaves panelSize based on a shorter viewport, which
        // shifts the score group upward and exposes a strip along the bottom.
        .ignoresSafeArea()
        .onChange(of: isEditMode) { _, newValue in
            if newValue { cancelPendingTap() }
            if usesPhotoTheme {
                if newValue { photoTitleDraft = photoTitle }
                else {
                    photoTitle = ScoreboardMatchTitlePolicy.sanitize(photoTitleDraft) ?? ""
                    UserDefaults.standard.set(photoTitle, forKey: photoTitleKey)
                }
            }
            config.onEditModeChange?(newValue)
            updateImmersiveChromeForBlockingState()
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onChange(of: config.viewModel.gameFinished) { _, finished in
            if finished { cancelPendingTap() }
        }
        .onChange(of: showMenu) { _, isOpen in
            if isOpen { cancelPendingTap() }
            if !isOpen {
                menuConfirm.clear()
            }
            updateImmersiveChromeForBlockingState()
        }
        .onChange(of: showDisplaySettings) { _, isOpen in
            if isOpen { cancelPendingTap() }
            updateImmersiveChromeForBlockingState()
        }
        .onChange(of: typographySession.effectivePreference) { _, _ in
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onChange(of: preferences.scoreboardRevision) { _, _ in
            appearance = .current(styleID: typographySession.styleID)
            if !doubleTapSubtractEnabled { cancelPendingTap() }
            updateImmersiveChromeForBlockingState()
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .keepsScreenAwake(appearance.keepScreenOn)
        .onAppear {
            config.onEditModeChange?(isEditMode)
            typographySession.reload()
            appearance = .current(styleID: typographySession.styleID)
            photoTitle = UserDefaults.standard.string(forKey: photoTitleKey) ?? ""
            revealImmersiveChrome()
            if !isCoScoringBoard { registerScoreboardSync() }
        }
        .onDisappear {
            cancelPendingTap()
            immersiveGeneration += 1
            if !isCoScoringBoard { LocalScoreboardSyncCoordinator.shared.unregisterHost() }
        }
        .scoreboardDisplaySettingsOverlay(
            isPresented: $showDisplaySettings,
            session: typographySession,
            metrics: templateTypographyMetrics
        )
        .scoreboardStyleEditOverlay(
            controller: styleEditorController,
            typographySession: typographySession,
            uiState: styleEditorUiState,
            onCancel: { styleEditorController?.cancel() }
        )
        .onChange(of: isStyleEditing) { _, _ in updateImmersiveChromeForBlockingState() }
        // Screenshot dialog removed - iOS auto-saves after permission is granted
    }
    
    // MARK: - Menu Item Handlers
    
    private func handleMenuItemClick(_ action: String) {
        if !scoringEnabled,
           !ScoreboardMenuActionPolicy.isAllowedWhileScoringLocked(action) {
            showToastMessage(NSLocalizedString("linked_score_phone_follower", value: "当前由手表计分", comment: ""))
            return
        }
        config.controller.performVibration(type: .medium)
        menuConfirm.prepare(forMenuAction: action)

        switch action {
        case "whistle":
            // Sound is played by MenuDialog; this branch clears pending confirm.
            break

        case "screenshot":
            // Capture is handled by MenuDialog; this branch clears pending confirm.
            showMenu = false

        case "displaySettings":
            showMenu = false
            if ScoreboardStyleV2Registry.isEnabled(typographySession.styleID) {
                openStyleEditor()
            } else {
                showDisplaySettings = true
            }

        case "usageHint":
            // Handle this at the template level as well as in MenuDialog so
            // the coordinator is reached through the launch view's
            // environment even when the menu card itself is dismissed first.
            showMenu = false
            usageHintCoordinator?.presentFromMenu()
            
        case ScoreboardMenuActionID.exchangeSide.rawValue:
            if menuConfirm.armOrConfirm(.exchangeSide) {
                config.viewModel.exchangeSides()
                if !config.viewModel.recordsExchangeActionInternally {
                    config.controller.recordScoreAction(action: "exchangeSide")
                }
                LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            } else {
                showToastMessage(ScoreboardMenuConfirmAction.exchangeSide.localizedToast)
            }
            
        case "reset":
            guard showsReset else { return }
            if menuConfirm.armOrConfirm(.reset) {
                config.viewModel.reset()
                if !config.viewModel.recordsResetActionInternally {
                    config.controller.recordScoreAction(action: "reset")
                }
                LocalScoreboardSyncCoordinator.shared.publishSnapshot()
                showToastMessage(NSLocalizedString("has_been_reset", comment: ""))
                showMenu = false
            } else {
                showToastMessage(ScoreboardMenuConfirmAction.reset.localizedToast)
            }
            
        case "undo":
            guard config.showsUndo, config.showsLocalMutatingChrome else { return }
            // Undo (keep dialog open)
            let success = config.viewModel.undo()
            if success {
                if !config.viewModel.recordsUndoActionInternally {
                    config.controller.recordScoreAction(action: "undo")
                }
                LocalScoreboardSyncCoordinator.shared.publishSnapshot()
                showToastMessage(NSLocalizedString("undone", value: "已撤销", comment: "Undo done"))
            } else {
                showToastMessage(NSLocalizedString("no_undo_available", comment: ""))
            }

        case "endGame":
            if menuConfirm.armOrConfirm(.finish) {
                if let onEndGame = config.onEndGame {
                    onEndGame()
                } else {
                    config.viewModel.endGame()
                }
                showMenu = false
            } else {
                showToastMessage(ScoreboardMenuConfirmAction.finish.localizedToast)
            }

        case "settleMatch":
            if menuConfirm.armOrConfirm(.settleMatch) {
                if let onEndGame = config.onEndGame { onEndGame() }
                else { config.viewModel.endGame() }
                showMenu = false
            } else {
                showToastMessage(ScoreboardMenuConfirmAction.settleMatch.localizedToast)
            }
            
        default:
            config.onMenuAction?(action)
        }
    }
    
    // MARK: - Screenshot Handlers
    
    private func handleScreenshotGesture() {
        guard !isEditMode && config.controller.swipeScreenshotEnabled else { return }
        
        config.controller.performVibration(type: .medium)
        ScreenshotSaveCoordinator.shared.prepareForCapture()
        
        // Hide buttons before screenshot
        hideButtonsForScreenshot = true
        
        // Wait for UI to update, then capture
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            captureScreenshot()
        }
    }
    
    private func captureScreenshot() {
        guard let image = ScreenshotSaveCoordinator.shared.captureCurrentWindowImage() else {
            hideButtonsForScreenshot = false
            ScreenshotSaveCoordinator.shared.showCaptureFailure()
            return
        }
        hideButtonsForScreenshot = false
        ScreenshotSaveCoordinator.shared.submitCapturedImage(image)
    }
    
    private func showToastMessage(_ message: String) {
        toastMessage = message
        showToast = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            showToast = false
        }
    }

    // MARK: - Score Display Helper

    private func scoreText(for team: TeamData, isLeft: Bool) -> String {
        if let provider = config.scoreTextProvider {
            return provider(isLeft, team)
        }
        return "\(team.score)"
    }

    private var teamScreenLayout: TeamScreenLayout {
        TeamScreenLayout(sidesSwapped: config.viewModel.sidesSwapped)
    }

    private func applyAvatar(_ avatar: AvatarRef?, logicalLeft: Bool, viewModel: BaseScoreViewModel) {
        let team = logicalLeft ? viewModel.leftTeam : viewModel.rightTeam
        let isDoubles = config.isDoublesModeProvider?() ?? false
        if isDoubles {
            if team.memberAvatars.isEmpty {
                team.memberAvatars = isDoubles ? [team.avatar, nil] : [team.avatar]
            }
            team.memberAvatars[0] = avatar?.normalized()
            team.avatar = team.memberAvatars.compactMap { $0 }.first
        } else {
            team.avatar = avatar?.normalized()
            team.memberAvatars = [team.avatar]
        }
        syncParticipantAvatars(viewModel: viewModel)
    }

    /// Logical seat keys never change on a side swap. Mapping each team's
    /// avatar by identity (not screen position) makes images follow the person.
    private func syncParticipantAvatars(viewModel: BaseScoreViewModel) {
        let isDoubles = config.isDoublesModeProvider?() ?? false
        var avatars: [String: AvatarRef] = [:]
        func add(_ team: TeamData, firstTeam: Bool) {
            if isDoubles {
                let values = team.memberAvatars.isEmpty ? [team.avatar] : team.memberAvatars
                for (index, value) in values.enumerated() {
                    if let value { avatars[AvatarSeatKeys.doubles(firstTeam: firstTeam, index: index)] = value }
                }
            } else if let value = team.avatar {
                avatars[AvatarSeatKeys.side(firstTeam: firstTeam)] = value
            }
        }
        add(viewModel.leftTeam, firstTeam: true)
        add(viewModel.rightTeam, firstTeam: false)
        (config.controller as? BaseScoreboardController)?.setParticipantAvatars(avatars)
    }

    private func logicalIsLeft(forScreen isLeft: Bool) -> Bool {
        teamScreenLayout.engineSide(onScreen: isLeft ? .left : .right) == .left
    }

    private func team(onScreen isLeft: Bool, viewModel: BaseScoreViewModel) -> TeamData {
        logicalIsLeft(forScreen: isLeft) ? viewModel.leftTeam : viewModel.rightTeam
    }

    private func panelColor(forScreen isLeft: Bool) -> Color {
        logicalIsLeft(forScreen: isLeft) ? appearance.palette.left : appearance.palette.right
    }

    private func panelForegroundColor(forScreen isLeft: Bool) -> Color {
        appearance.palette.foreground(for: logicalIsLeft(forScreen: isLeft) ? .team0 : .team1)
    }

    private var shouldShowChromeButtons: Bool {
        !isStyleEditing && !hideButtonsForScreenshot && (!appearance.immersiveMode || isEditMode || chromeButtonsVisible)
    }

    private var shouldShowImmersiveRevealZones: Bool {
        appearance.immersiveMode && !isStyleEditing && !isEditMode && !showMenu && !showDisplaySettings && !chromeButtonsVisible
    }

    private var typographyPreference: ScoreboardTypographyPreference {
        typographySession.effectivePreference
    }

    private var scoreMultiplier: Double { typographyPreference.scoreMultiplier }
    private var nameMultiplier: Double { typographyPreference.nameMultiplier }
    private var secondaryMultiplier: Double { typographyPreference.secondaryMultiplier }

    private var templateTypographyMetrics: [ScoreboardFontMetric] {
        if config.gameType == .boxing {
            return ScoreboardTypographyProfile.standard.adjustableMetrics
        }
        guard let team = (config.viewModel as? BaseScoreViewModel)?.leftTeam else {
            return [.name, .score]
        }
        return team.sets == nil && team.games == nil
            ? [.name, .score]
            : [.name, .score, .secondary]
    }

    private var photoScene: some View {
        let style = appearance.styleProfileV2
        let controls = hasFootballClock && !isStyleEditing && !showDisplaySettings
            ? contentOverlayProvider?(false, appearance.serverIndicatorColor) : nil
        let canSwipe = config.showsLocalMutatingChrome && supportsPanelSwipeScoring && scoringEnabled && !config.viewModel.gameFinished
            && !showMenu && !isStyleEditing && !showDisplaySettings
        return ScoreboardPhotoScene(
            left: photoTeam(screenLeft: true), right: photoTeam(screenLeft: false), title: photoTitle,
            backdrop: style.backdrop ?? ScoreboardBackdrop(), gameType: typographySession.styleID.rawValue,
            clockControls: controls,
            onTap: { handleScorePanelTap(isLeft: logicalIsLeft(forScreen: $0)) },
            onSubtract: canSwipe ? { screenLeft in
                cancelPendingTap()
                config.viewModel.subtractScore(isLeft: logicalIsLeft(forScreen: screenLeft), points: 1)
                LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            } : nil,
            onUndo: canSwipe && config.showsUndo ? {
                cancelPendingTap()
                _ = config.viewModel.undo()
                LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            } : nil,
            touchGuard: appearance.touchGuard, allowsSwipeScoring: canSwipe
        )
        .allowsHitTesting(!showMenu)
    }

    private func photoTeam(screenLeft: Bool) -> ScoreboardPhotoScene.Team {
        let isLeft = logicalIsLeft(forScreen: screenLeft)
        let team = isLeft ? config.viewModel.leftTeam : config.viewModel.rightTeam
        let slot: ScoreboardStyleSlotKeyV2 = isLeft ? .sideLeft : .sideRight
        let style = appearance.styleProfileV2
        return .init(name: team.name, score: scoreText(for: team, isLeft: isLeft), sets: "\(team.sets)",
                     color: isLeft ? appearance.palette.left : appearance.palette.right,
                     nameColor: Color(hex: style.resolvedElementTextHex(.teamName, slotKey: slot)),
                     scoreColor: Color(hex: style.resolvedElementTextHex(.mainScore, slotKey: slot)))
    }

    private func scoreTapGesture(isLeft: Bool, panelSize: CGSize) -> some Gesture {
        SpatialTapGesture(count: 1)
            .onEnded { value in
                guard isScoreTouchAllowed(location: value.location, panelSize: panelSize) else { return }
                handleScorePanelTap(isLeft: isLeft)
            }
    }

    private func handleScorePanelTap(isLeft: Bool) {
        guard !isStyleEditing, scoringEnabled, !isEditMode, config.tapToAddEnabled,
              !showMenu, !showDisplaySettings, !config.viewModel.gameFinished else { return }
        if let onScorePanelTap = config.onScorePanelTap {
            cancelPendingTap()
            VibrationManager.shared.vibrateLight()
            onScorePanelTap(isLeft)
            revealImmersiveChrome()
            return
        }
        guard config.gameType != .boxing else { return }
        guard doubleTapSubtractEnabled else {
            cancelPendingTap()
            VibrationManager.shared.vibrateLight()
            config.viewModel.addScore(isLeft: isLeft, points: 1)
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            revealImmersiveChrome()
            return
        }
        let now = Date()
        if pendingTapSide == isLeft, now.timeIntervalSince(pendingTapAt) <= doubleTapWindow {
            cancelPendingTap()
            VibrationManager.shared.vibrateLight()
            config.viewModel.subtractScore(isLeft: isLeft, points: 1)
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
            revealImmersiveChrome()
            return
        }

        if let previousSide = pendingTapSide, previousSide != isLeft {
            VibrationManager.shared.vibrateLight()
            config.viewModel.addScore(isLeft: previousSide, points: 1)
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }

        pendingTapSide = isLeft
        pendingTapAt = now
        tapGeneration += 1
        let generation = tapGeneration
        revealImmersiveChrome()
        DispatchQueue.main.asyncAfter(deadline: .now() + doubleTapWindow) {
            guard generation == tapGeneration, pendingTapSide == isLeft else { return }
            pendingTapSide = nil
            guard !isStyleEditing, scoringEnabled, !isEditMode,
                  !showMenu, !showDisplaySettings,
                  !config.viewModel.gameFinished, doubleTapSubtractEnabled else { return }
            VibrationManager.shared.vibrateLight()
            config.viewModel.addScore(isLeft: isLeft, points: 1)
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
    }

    private func cancelPendingTap() {
        tapGeneration += 1
        pendingTapSide = nil
    }

    /// 对齐安卓 scoreboardPanelSwipeGestures：仅单次 1 分的面板类运动支持上滑加分/下滑减分。
    /// 简单计分的自定义调分模式（onScorePanelTap 非 nil）不启用手势计分，与安卓一致。
    private var supportsPanelSwipeScoring: Bool {
        switch config.gameType {
        case .football, .football5v5, .billiards, .simpleScore:
            return config.onScorePanelTap == nil
        default:
            return false
        }
    }

    private func registerScoreboardSync() {
        LocalScoreboardSyncCoordinator.shared.registerHost(
            snapshot: { makeSyncDisplayState() },
            handleIntent: { intent in
                guard LocalScoreboardMutationPolicy.allowsMutation(
                    isEditing: isEditMode,
                    finished: config.viewModel.gameFinished,
                    scoringLocked: !scoringEnabled
                ) else { return }
                switch intent {
                case .addLeft: config.viewModel.addScore(isLeft: logicalIsLeft(forScreen: true), points: 1)
                case .addRight: config.viewModel.addScore(isLeft: logicalIsLeft(forScreen: false), points: 1)
                case .subtractLeft: config.viewModel.subtractScore(isLeft: logicalIsLeft(forScreen: true), points: 1)
                case .subtractRight: config.viewModel.subtractScore(isLeft: logicalIsLeft(forScreen: false), points: 1)
                case .undo: _ = config.viewModel.undo()
                case .exchangeSides: config.viewModel.exchangeSides()
                case .requestSnapshot: break
                }
            }
        )
    }

    private func makeSyncDisplayState() -> LocalScoreboardDisplayState {
        let leftIsLogicalLeft = logicalIsLeft(forScreen: true)
        let rightIsLogicalLeft = logicalIsLeft(forScreen: false)
        let left = leftIsLogicalLeft ? config.viewModel.leftTeam : config.viewModel.rightTeam
        let right = rightIsLogicalLeft ? config.viewModel.leftTeam : config.viewModel.rightTeam
        var compact = LocalScoreboardDisplayState(
            gameID: config.gameType.canonicalScoreboardIdentifier,
            title: usesPhotoTheme ? photoTitle : "",
            leftName: left.name,
            rightName: right.name,
            leftScore: scoreText(for: left, isLeft: leftIsLogicalLeft),
            rightScore: scoreText(for: right, isLeft: rightIsLogicalLeft),
            leftDetail: syncDetail(for: left),
            rightDetail: syncDetail(for: right),
            themeID: appearance.theme.rawValue,
            fontID: typographyPreference.font.rawValue,
            scoreMultiplier: typographyPreference.scoreMultiplier,
            nameMultiplier: typographyPreference.nameMultiplier,
            secondaryMultiplier: typographyPreference.secondaryMultiplier,
            finished: config.viewModel.gameFinished,
            keyPoint: LocalScoreboardKeyPoint.syncValue(
                config.syncKeyPointProvider?(),
                finished: config.viewModel.gameFinished,
                isEditing: isEditMode
            ),
            revision: 0,
            leftSets: left.sets,
            rightSets: right.sets,
            leftGames: left.games,
            rightGames: right.games
        )
        compact.externalState = config.externalStateEnricher?(compact)
        if let sportState = config.syncSportStateProvider?(), !sportState.isEmpty {
            if compact.externalState != nil {
                compact.externalState?.sportState?.merge(sportState) { _, next in next }
            } else {
                compact.externalState = ScoreboardDisplayState.enriched(
                    compact: compact,
                    layoutKind: .resolve(gameID: compact.gameID),
                    sportState: sportState
                )
            }
        }
        return compact
    }

    private func syncDetail(for team: TeamData) -> String? {
        let pieces = [
            team.sets.map { String.localizedStringWithFormat(NSLocalizedString("sync_sets_format", value: "%d 局", comment: ""), $0) },
            team.games.map { String.localizedStringWithFormat(NSLocalizedString("sync_games_format", value: "%d 盘", comment: ""), $0) }
        ].compactMap { $0 }
        return pieces.isEmpty ? nil : pieces.joined(separator: " · ")
    }

    private func isScoreTouchAllowed(location: CGPoint, panelSize: CGSize) -> Bool {
        ScoreboardTouchGuard.isAllowed(
            location: location,
            panelSize: panelSize,
            gameType: exactScoreCoreGameType,
            enabled: appearance.touchGuard
        )
    }

    private func updateImmersiveChromeForBlockingState() {
        if isEditMode || showMenu || showDisplaySettings || !appearance.immersiveMode {
            immersiveGeneration += 1
            chromeButtonsVisible = true
        } else {
            revealImmersiveChrome()
        }
    }

    private func revealImmersiveChrome() {
        chromeButtonsVisible = true
        immersiveGeneration += 1
        guard appearance.immersiveMode, !isEditMode, !showMenu, !showDisplaySettings else { return }
        let hideDelay: TimeInterval
        if let remaining = config.controller.exitConfirmRemainingSeconds {
            hideDelay = remaining + 0.05
        } else {
            hideDelay = 1.5
        }
        let generation = immersiveGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + hideDelay) {
            guard generation == immersiveGeneration,
                  appearance.immersiveMode,
                  !isEditMode,
                  !showMenu,
                  !showDisplaySettings,
                  true else { return }
            if config.controller.exitConfirmRemainingSeconds != nil { return }
            chromeButtonsVisible = false
        }
    }

    private func performBack() {
        performScoreboardExit(onNavigationBack: onBack, dismiss: dismiss)
    }

    /// 编辑模式下局分 ±：显式按具体 ViewModel 类型调用 adjustSets，避免协议默认实现被误派发导致局分不改（与射箭修复一致）。
    private func applyScoreAdjust(viewModel: ScoreViewModelProtocol, isLeft: Bool, delta: Int) {
        if delta > 0,
           let guarder = viewModel as? ScoreEditGuarding,
           !guarder.canAdjustMainScore(isLeft: isLeft, delta: delta) {
            showToastMessage(NSLocalizedString("scoreboard_main_score_overflow", value: "大分超限", comment: ""))
            return
        }
        if let archery = viewModel as? ArcheryViewModel {
            archery.adjustScore(isLeft: isLeft, delta: delta)
            return
        }
        if delta > 0 {
            VibrationManager.shared.vibrateLight()
            viewModel.addScore(isLeft: isLeft, points: delta)
        } else {
            VibrationManager.shared.vibrateLight()
            viewModel.subtractScore(isLeft: isLeft, points: -delta)
        }
    }

    private func applySetsAdjust(viewModel: ScoreViewModelProtocol, isLeft: Bool, delta: Int) {
        if delta > 0,
           let guarder = viewModel as? ScoreEditGuarding,
           !guarder.canAdjustSetScore(isLeft: isLeft, delta: delta) {
            showToastMessage(NSLocalizedString("scoreboard_set_score_overflow", value: "局分超限", comment: ""))
            return
        }
        if let vm = viewModel as? ArcheryViewModel {
            vm.adjustSets(isLeft: isLeft, delta: delta)
        } else if let vm = viewModel as? BoxingViewModel {
            vm.adjustSets(isLeft: isLeft, delta: delta)
        } else {
            viewModel.adjustSets(isLeft: isLeft, delta: delta)
        }
    }
}

/// The only imperative work needed before a scoreboard destination is popped.
/// The TabBar itself remains owned by SwiftUI's navigation hierarchy.
func performScoreboardExit(
    onNavigationBack: (() -> Void)?,
    dismiss: DismissAction
) {
    OrientationLock.shared.unlockBeforeScoreboardExit {
        if let onNavigationBack {
            onNavigationBack()
        } else {
            dismiss()
        }
    }
}

// MARK: - Orientation Lock Extension

private struct ScoreboardOrientationLockModifier: ViewModifier {
    let requestedOrientation: UIInterfaceOrientationMask
    @State private var ownerID = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear {
                OrientationLock.shared.beginScoreboardOrientation(
                    ownerID: ownerID,
                    orientation: resolvedOrientation
                )
            }
            .onChange(of: requestedOrientation.rawValue) { _, _ in
                OrientationLock.shared.updateScoreboardOrientation(
                    ownerID: ownerID,
                    orientation: resolvedOrientation
                )
            }
            .onDisappear {
                OrientationLock.shared.endScoreboardOrientation(ownerID: ownerID)
            }
    }

    private var resolvedOrientation: UIInterfaceOrientationMask? {
        ScoreboardOrientationPolicy.requestedOrientation(
            requestedOrientation,
            usesPadLayout: Theme.usesPadLayout,
            forceIPadLandscape: PreferencesManager.shared.forceIPadLandscape
        )
    }
}

extension View {
    func lockOrientation(_ orientation: UIInterfaceOrientationMask) -> some View {
        modifier(ScoreboardOrientationLockModifier(requestedOrientation: orientation))
    }
}

// MARK: - Team Section

struct TeamSection: View {
    var team: TeamData
    let isLeft: Bool
    let scoreFontSize: CGFloat
    let scoreText: String
    let isEditMode: Bool
    var editState: EditState
    let scoreboardFont: ScoreboardFont
    let palette: ScoreboardPalette
    let backgroundColor: Color
    let foregroundColor: Color
    /// V2 样式 profile：nil 时所有元素色回落 foregroundColor（未接入白名单的项目）。
    var styleProfile: ScoreboardStyleProfileV2? = nil
    let scoreMultiplier: Double
    let nameMultiplier: Double
    let secondaryMultiplier: Double
    let fontRefreshTrigger: Int // Used to trigger font refresh
    
    // Helper to get Font from font family name with bold weight
    private func getFont(size: CGFloat, weight: Font.Weight = .bold) -> Font {
        scoreboardFont.swiftUIFont(size: size, weight: weight)
    }
    let onScoreTap: (Int) -> Void
    let onScoreSubtract: (Int) -> Void
    let onScoreAdjust: ((Bool, Int) -> Void)?
    let onSetsAdjust: ((Bool, Int) -> Void)?
    let onGamesAdjust: ((Bool, Int) -> Void)?
    let onStartEditName: () -> Void
    let onUpdateInput: (String) -> Void
    let onConfirmEditName: () -> Void
    var onAvatarChange: ((AvatarRef?) -> Void)? = nil
    let gameType: GameType
    let nameType: NameType
    let isDoublesMode: Bool
    let scoringOptions: [Int]
    
    @FocusState private var isNameFocused: Bool
    @State private var showCommonNameSelector = false
    private let commonNamesManager = CommonNamesManager.shared

    private var isTablet: Bool {
        Theme.usesPadLayout
    }

    private var styleSlotKey: ScoreboardStyleSlotKeyV2 {
        isLeft ? .sideLeft : .sideRight
    }

    /// 元素级文字色：V2 配置优先；未配置时回落面板默认色（可选透明度语义）。
    private func elementColor(
        _ element: ScoreboardStyleElementKeyV2,
        fallback: Color? = nil,
        fallbackOpacity: Double? = nil
    ) -> Color {
        guard let styleProfile else {
            if let fallback { return fallback }
            return fallbackOpacity.map { foregroundColor.opacity($0) } ?? foregroundColor
        }
        if hasElementColor(element) {
            return Color(hex: styleProfile.resolvedElementTextHex(element, slotKey: styleSlotKey))
        }
        if let fallback { return fallback }
        return fallbackOpacity.map { foregroundColor.opacity($0) } ?? foregroundColor
    }

    private func hasElementColor(_ element: ScoreboardStyleElementKeyV2) -> Bool {
        guard let styleProfile else { return false }
        return styleProfile.elements?.first(where: { $0.elementKey == element })?
            .textColors.first(where: { $0.slotKey == styleSlotKey }) != nil
    }

    private var scoreboardScreenWidth: CGFloat {
        max(AppScreen.bounds.width, AppScreen.bounds.height)
    }
    private var nameEditMaxWidth: CGFloat {
        ScoreboardLayoutMetrics.scoreboardNameEditorWidth(screenWidth: scoreboardScreenWidth)
    }
    private var nameEditHeight: CGFloat {
        ScoreboardLayoutMetrics.scoreboardNameEditorHeight(screenWidth: scoreboardScreenWidth)
    }
    private var nameEditFontSize: CGFloat {
        ScoreboardLayoutMetrics.scoreboardNameEditorFontSize(screenWidth: scoreboardScreenWidth)
    }
    private var nameEditSideInset: CGFloat { 16 }

    var body: some View {
        GeometryReader { geo in
            let halfH = geo.size.height
            let secondaryText = [team.games, team.sets]
                .compactMap { $0.map(String.init) }
                .joined(separator: " ")
            let typography = ScoreboardTypographyResolver.resolve(
                ScoreboardTypographyLayoutContext(
                    profile: .standard,
                    containerSize: geo.size,
                    nameText: team.name,
                    scoreText: scoreText,
                    secondaryText: secondaryText,
                    preference: ScoreboardTypographyPreference(
                        font: scoreboardFont,
                        scoreMultiplier: scoreMultiplier,
                        nameMultiplier: nameMultiplier,
                        secondaryMultiplier: secondaryMultiplier
                    ),
                    horizontalPadding: 20,
                    reservedHeight: scoringOptions.count > 1 ? 64 : 0,
                    isLargeScreen: isTablet
                )
            )
            let nameSize = typography.nameFontSize
            let doublesNameSize = min(nameSize, typography.nameFontSize * 0.82)
            let effectiveScoreSize = typography.scoreFontSize
            let setSize = typography.secondaryFontSize
            let nameToMain = typography.nameToScoreSpacing
            let mainToSet = ScoreboardLayoutMetrics.mainToSetSpacing(halfViewportHeight: halfH)
            let editOffset = isEditMode
                ? ScoreboardLayoutMetrics.editContentVerticalOffset(panelHeight: halfH)
                : 0

            ZStack {
                backgroundColor
                    .ignoresSafeArea()

                // Keep the complete name/score/secondary group centered, matching
                // the rally scoreboards. With the name pinned to the top, the main
                // score sits visibly above the panel's horizontal center line.
                VStack(spacing: 0) {
                    nameBlock(nameSize: nameSize, doublesNameSize: doublesNameSize)
                    Spacer().frame(height: nameToMain)
                    scoreBlock(fontSize: effectiveScoreSize)
                    Spacer().frame(height: mainToSet)
                    secondaryScoresBlock(fontSize: setSize)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .offset(y: editOffset)

                // Side controls pinned near bottom (HOS translateY: -72).
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    if !isEditMode && scoringOptions.count > 1 {
                        HStack(spacing: 12) {
                            ForEach(scoringOptions, id: \.self) { points in
                                Button(action: { onScoreTap(points) }) {
                                    AddValueLabel(value: "\(points)", numberFontSize: 18)
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundColor(foregroundColor)
                                        .frame(
                                            width: 60,
                                            height: ScoreboardConstants.minimumTouchTarget
                                        )
                                        .background(
                                            RoundedRectangle(cornerRadius: 8)
                                                .fill(ScoreboardTheme.auxiliaryButtonBackground)
                                        )
                                }
                            }
                        }
                        .padding(.bottom, ScoreboardConstants.sideControlsBottomOffset)
                    }
                }
            }
            .foregroundStyle(foregroundColor)
        }
        .sheet(isPresented: $showCommonNameSelector) {
            CommonNameSelectorDialog(nameType: nameType) { selectedName in
                applyCommonName(selectedName)
            }
        }
    }

    @ViewBuilder
    private func nameBlock(nameSize: CGFloat, doublesNameSize: CGFloat) -> some View {
        if isEditMode {
            let isEditing = editState.editingSide == (isLeft ? .left : .right)
            HStack(spacing: 6) {
                ParticipantAvatarSlot(
                    avatar: Binding(
                        get: { team.avatar },
                        set: { onAvatarChange?($0) }
                    ),
                    name: team.name,
                    isTeam: nameType == .team,
                    size: 30
                )
                .accessibilityIdentifier("scoreboard_avatar_\(isLeft ? "left" : "right")")
                TextField("", text: Binding(
                    get: {
                        if isEditing { return editState.currentInput }
                        return team.name
                    },
                    set: { newValue in
                        if isEditing {
                            onUpdateInput(newValue)
                        } else {
                            onStartEditName()
                            onUpdateInput(newValue)
                        }
                    }
                ))
                .font(getFont(size: nameEditFontSize, weight: .bold))
                .foregroundColor(foregroundColor)
                .multilineTextAlignment(.center)
                .textFieldStyle(.plain)
                .focused($isNameFocused)
                .onTapGesture {
                    onStartEditName()
                    isNameFocused = true
                }
                .onSubmit { confirmAndPersistName() }

                Button {
                    onStartEditName()
                    isNameFocused = false
                    showCommonNameSelector = true
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: isTablet ? 20 : 16, weight: .semibold))
                        .foregroundColor(foregroundColor.opacity(0.9))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .scoreboardMinimumTouchTarget()
            }
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .frame(maxWidth: nameEditMaxWidth, minHeight: nameEditHeight, maxHeight: nameEditHeight)
            // 对齐安卓 ScoreboardNameEditField：填充/边框用主题控制色，
            // 白底主题（wrb）下避免白框白底看不见。
            .background(RoundedRectangle(cornerRadius: 8).fill(palette.control.opacity(0.15)))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(palette.control.opacity(0.6), lineWidth: 2)
            )
            .frame(maxWidth: .infinity)
            .padding(.horizontal, nameEditSideInset)
            .onChange(of: isEditMode) { _, newValue in
                if !newValue { confirmAndPersistName() }
            }
            .onChange(of: editState.editingSide) { _, newValue in
                isNameFocused = newValue == (isLeft ? .left : .right)
            }
        } else if let doublesNames = doublesDisplayNames {
            let font = ScoreboardNameFont.font(code: styleProfile?.nameFontCode, inherited: scoreboardFont, size: doublesNameSize, weight: .bold)
            let avatars = resolvedAvatars(count: 2)
            ParticipantAvatarNameRow(
                names: [doublesNames.0, doublesNames.1],
                avatars: avatars,
                anyAvatar: team.hasAnyAvatar,
                isTeam: false,
                font: font,
                color: elementColor(.playerName, fallback: foregroundColor),
                diameter: avatarDiameter(for: doublesNameSize),
                lineLimit: 1,
                minimumScaleFactor: 0.7
            )
            .padding(.horizontal, 8)
        } else {
            ParticipantAvatarNameRow(
                names: [team.name],
                avatars: resolvedAvatars(count: 1),
                anyAvatar: team.hasAnyAvatar,
                isTeam: nameType == .team,
                font: ScoreboardNameFont.font(code: styleProfile?.nameFontCode, inherited: scoreboardFont, size: nameSize, weight: .bold),
                color: elementColor(.teamName, fallback: foregroundColor),
                diameter: avatarDiameter(for: nameSize),
                lineLimit: 1,
                minimumScaleFactor: 0.7
            )
            .padding(.horizontal, 8)
        }
    }

    private func avatarDiameter(for nameSize: CGFloat) -> CGFloat {
        min(36, max(20, nameSize * 0.72))
    }

    private func resolvedAvatars(count: Int) -> [AvatarRef?] {
        var values = Array(team.memberAvatars.prefix(count))
        if values.isEmpty { values = [team.avatar] }
        while values.count < count { values.append(nil) }
        return values
    }

    @ViewBuilder
    private func scoreBlock(fontSize: CGFloat) -> some View {
        if isEditMode, let onScoreAdjust {
            let canDecrement = gameType == .simpleScore || team.score > 0
            let editFontSize = ScoreboardLayoutMetrics.editMainScoreFontSize(regularSize: fontSize)
            HStack(spacing: 16) {
                adjustCircleButton(enabled: canDecrement, systemName: "minus") {
                    if canDecrement { onScoreAdjust(isLeft, -1) }
                }
                Text(scoreText)
                    .font(getFont(size: editFontSize))
                    .monospacedDigit()
                    .foregroundColor(foregroundColor)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                adjustCircleButton(enabled: true, systemName: "plus") {
                    onScoreAdjust(isLeft, 1)
                }
            }
        } else {
            let displayFontSize = fontSize * ScoreboardLayoutMetrics.threeDigitMainScoreScale(
                scoreText: scoreText
            )
            Text(scoreText)
                .font(getFont(size: displayFontSize))
                .monospacedDigit()
                .foregroundColor(elementColor(.mainScore, fallback: foregroundColor))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func secondaryScoresBlock(fontSize: CGFloat) -> some View {
        VStack(spacing: 4) {
            if let sets = team.sets {
                secondaryValueRow(
                    value: sets,
                    fontSize: fontSize,
                    element: .setScore,
                    onAdjust: onSetsAdjust.map { adjust in { delta in adjust(isLeft, delta) } }
                )
            }
            if let games = team.games {
                secondaryValueRow(
                    value: games,
                    fontSize: fontSize,
                    element: .setGameScore,
                    onAdjust: onGamesAdjust.map { adjust in { delta in adjust(isLeft, delta) } }
                )
            }
        }
    }

    @ViewBuilder
    private func secondaryValueRow(
        value: Int,
        fontSize: CGFloat,
        element: ScoreboardStyleElementKeyV2,
        onAdjust: ((Int) -> Void)?
    ) -> some View {
        if isEditMode, let onAdjust {
            HStack(spacing: 16) {
                adjustCircleButton(enabled: value > 0, systemName: "minus") {
                    if value > 0 { onAdjust(-1) }
                }
                Text("\(value)")
                    .font(getFont(size: fontSize))
                    .monospacedDigit()
                    .foregroundColor(foregroundColor.opacity(0.7))
                adjustCircleButton(enabled: true, systemName: "plus") {
                    onAdjust(1)
                }
            }
        } else {
            Text("\(value)")
                .font(getFont(size: fontSize))
                .monospacedDigit()
                .foregroundColor(elementColor(element, fallbackOpacity: 0.7))
        }
    }

    private func adjustCircleButton(enabled: Bool, systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(enabled ? foregroundColor.opacity(0.75) : foregroundColor.opacity(0.3))
                .frame(width: 50, height: 50)
                .background(Circle().fill(ScoreboardTheme.auxiliaryButtonBackgroundSubtle))
                .contentShape(Circle())
        }
        .disabled(!enabled)
        .buttonStyle(.plain)
    }

    private func confirmAndPersistName() {
        let side: EditingSide = isLeft ? .left : .right
        guard editState.editingSide == side else {
            isNameFocused = false
            return
        }
        let trimmed = editState.currentInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            Task {
                await commonNamesManager.saveNameIfNeeded(trimmed, nameType)
            }
        }
        onConfirmEditName()
        isNameFocused = false
    }

    private func applyCommonName(_ selectedName: String) {
        onStartEditName()
        onUpdateInput(selectedName)
        Task {
            await commonNamesManager.saveNameIfNeeded(selectedName, nameType)
        }
        onConfirmEditName()
        isNameFocused = false
    }

    private var doublesDisplayNames: (String, String)? {
        guard isDoublesMode else { return nil }
        guard gameType == .pingpong || gameType == .badminton || gameType == .tennis else { return nil }

        let separators = ["/", "／"]
        let raw = team.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }

        for separator in separators {
            let parts = raw
                .components(separatedBy: separator)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if parts.count >= 2 {
                return (parts[0], parts[1])
            }
        }
        return nil
    }
}

// MARK: - Two Finger Swipe Down View

struct TwoFingerSwipeDownView: UIViewRepresentable {
    let enabled: Bool
    let onSwipeDown: () -> Void
    
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        return view
    }
    
    func updateUIView(_ uiView: UIView, context: Context) {
        // Remove existing gesture recognizers
        uiView.gestureRecognizers?.forEach { uiView.removeGestureRecognizer($0) }
        
        guard enabled else { return }
        
        // Add two-finger pan gesture recognizer
        let panGesture = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        panGesture.minimumNumberOfTouches = 2
        panGesture.maximumNumberOfTouches = 2
        panGesture.delegate = context.coordinator
        uiView.addGestureRecognizer(panGesture)
        
        context.coordinator.onSwipeDown = onSwipeDown
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }
    
    class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onSwipeDown: (() -> Void)?
        private var hasTriggered = false
        
        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard gesture.numberOfTouches == 2 else { return }
            
            let translation = gesture.translation(in: gesture.view)
            
            switch gesture.state {
            case .began:
                hasTriggered = false
            case .changed:
                // Check if it's a downward swipe
                if translation.y > 50 && abs(translation.x) < 50 && !hasTriggered {
                    hasTriggered = true
                    onSwipeDown?()
                }
            case .ended, .cancelled:
                hasTriggered = false
            default:
                break
            }
        }
        
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            return true
        }
    }
}

// MARK: - Toast View

struct ToastView: View {
    let message: String
    /// Bottom offset so toast sits lower on scoreboards (above tab/safe area)
    private static let bottomPadding: CGFloat = 56

    var body: some View {
        VStack {
            Spacer()

            Text(message)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.white)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.black.opacity(0.7))
                )
                .padding(.bottom, Self.bottomPadding)
                .accessibilityIdentifier("scoreboard_toast")
        }
        .transition(.identity)
        .transaction { $0.disablesAnimations = true }
    }
}
