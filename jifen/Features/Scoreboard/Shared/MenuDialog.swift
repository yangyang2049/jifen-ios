//
//  MenuDialog.swift
//  jifen
//
//  Scoreboard operation menu. Layout follows HarmonyOS MenuDialog
//  (top sync area / middle match cards / bottom tools), with iOS-specific contrast.
//

import SwiftUI

extension ScoreboardMenuConfirmState {
    /// Only local taps give feedback. Undo reports its result in the completion handler.
    func prepareForMenuTap(_ action: String) {
        prepare(forMenuAction: action)
        guard action != "undo" else { return }
        if finishConfirming || settleConfirming {
            VibrationManager.shared.vibrateHeavy()
        } else {
            VibrationManager.shared.vibrateMedium()
        }
    }
}

// MARK: - Model

enum ScoreboardMenuGroup: String, Equatable {
    case sync
    case match
    case tools
}

enum ScoreboardMenuCardSize {
    case large
    case medium
    case small
}

struct ScoreboardMenuItem: Identifiable, Equatable {
    static var editScore: Self {
        Self(title: NSLocalizedString("edit", comment: ""), action: "edit", group: .match, icon: "pencil")
    }

    var id: String { action }
    let title: String
    let action: String
    let group: ScoreboardMenuGroup
    var icon: String? = nil
    var iconAsset: String? = nil
    var customText: String? = nil
    var customTextScale: CGFloat = 1
    var keepDialogOpen: Bool = false
    var confirming: Bool = false
    var enabled: Bool = true
    var sortOrder: Int = 0
    var placeAtEnd: Bool = false
    /// 开启态着色：只把图标改用该颜色（如主色绿），标题保持菜单默认白/灰。
    /// 与安卓 ScoreboardOperationMenuItem.iconColor / 鸿蒙 activeColor 同义，
    /// 只表达「这一项现在是开的」，不改变文案层级。
    var activeColor: Color? = nil
}

enum ScoreboardMenuActionPolicy {
    private static let actionsAllowedWhileScoringLocked: Set<String> = [
        "resync",
        "takeover",
        "endLink",
        "usageHint",
        "displaySettings",
        "screenshot",
        "exit"
    ]

    static func isAllowedWhileScoringLocked(_ action: String) -> Bool {
        actionsAllowedWhileScoringLocked.contains(action)
    }
}

enum ScoreboardMenuActionID: String {
    case exchangeSide
    case coScoreInvite
}

// MARK: - Default items (aligned with HarmonyOS groups)

enum ScoreboardMenuItemBuilder {
    @MainActor
    static func defaultItems(
        showEndGame: Bool = false,
        showExchangeSide: Bool = true,
        showWhistle: Bool = true,
        showScreenshot: Bool = true,
        showDisplaySettings: Bool = true,
        showSettleMatch: Bool = false,
        resetTitle: String? = nil,
        settleTitle: String? = nil,
        endGameTitle: String? = nil,
        resetConfirming: Bool = false,
        exchangeConfirming: Bool = false,
        finishConfirming: Bool = false,
        settleConfirming: Bool = false,
        scoringEnabled: Bool = true,
        extraItems: [ScoreboardMenuItem] = [],
        /// 当前是否正在投屏/共享。分享中才给出「结束同步」入口（对齐鸿蒙
        /// `MenuDialog.ets` 的 `if (this.isSharing) { … sync_end_sharing … }`）。
        /// 传 nil 表示由本函数读取当前会话状态（默认参数不能直接调用
        /// MainActor 隔离的 `isSharingActive()`）。
        sharingActive: Bool? = nil
    ) -> [ScoreboardMenuItem] {
        let sharingActive = sharingActive ?? CloudSyncSession.shared.isSharingActive()
        var items: [ScoreboardMenuItem] = []

        items.append(
            ScoreboardMenuItem(
                title: NSLocalizedString("menu_undo", comment: "Undo"),
                action: "undo",
                group: .match,
                icon: "arrow.uturn.backward",
                keepDialogOpen: true,
                enabled: scoringEnabled
            )
        )

        if showExchangeSide {
            items.append(
                ScoreboardMenuItem(
                    title: NSLocalizedString("menu_swap_sides", comment: "Exchange sides"),
                    action: ScoreboardMenuActionID.exchangeSide.rawValue,
                    group: .match,
                    icon: "arrow.left.arrow.right",
                    keepDialogOpen: true,
                    confirming: exchangeConfirming,
                    enabled: scoringEnabled
                )
            )
        }

        let matchExtras = extraItems.filter { $0.group == .match }.map { item in
            var copy = item
            if item.action != "frameRecord" {
                copy.enabled = item.enabled && scoringEnabled
            }
            return copy
        }
        items.append(contentsOf: matchExtras)

        items.append(
            ScoreboardMenuItem(
                title: resetTitle ?? NSLocalizedString("menu_reset", comment: "Reset"),
                action: "reset",
                group: .match,
                icon: "arrow.counterclockwise",
                keepDialogOpen: true,
                confirming: resetConfirming,
                enabled: scoringEnabled,
                sortOrder: 10
            )
        )

        if showSettleMatch {
            items.append(
                ScoreboardMenuItem(
                    title: settleTitle ?? NSLocalizedString("settle_match", value: "结算", comment: ""),
                    action: "settleMatch",
                    group: .match,
                    icon: "checkmark.seal",
                    keepDialogOpen: true,
                    confirming: settleConfirming,
                    enabled: scoringEnabled
                )
            )
        }

        if showEndGame {
            items.append(
                ScoreboardMenuItem(
                    title: endGameTitle ?? NSLocalizedString("menu_end_game", value: "结束比赛", comment: "End game"),
                    action: "endGame",
                    group: .match,
                    icon: "flag.checkered",
                    keepDialogOpen: true,
                    confirming: finishConfirming,
                    enabled: scoringEnabled,
                    sortOrder: 100
                )
            )
        }

        if showWhistle {
            items.append(
                ScoreboardMenuItem(
                    title: NSLocalizedString("menu_whistle", comment: "Whistle"),
                    action: "whistle",
                    group: .tools,
                    icon: "bell.fill",
                    keepDialogOpen: true
                )
            )
        }

        if showDisplaySettings {
            items.append(
                ScoreboardMenuItem(
                    // 对齐安卓：所有计分板菜单项统一为“样式”（registry 项目进全屏样式
                    // 编辑器，非 registry 项目进旧版字号面板，标签相同）。
                    title: NSLocalizedString("scoreboard_style_edit", value: "样式", comment: ""),
                    action: "displaySettings",
                    group: .tools,
                    icon: "paintpalette"
                )
            )
        }

        if showScreenshot {
            items.append(
                ScoreboardMenuItem(
                    title: NSLocalizedString("menu_screenshot", comment: "Screenshot"),
                    action: "screenshot",
                    group: .tools,
                    icon: "camera.fill"
                )
            )
        }

        items.append(
            ScoreboardMenuItem(
                title: NSLocalizedString("scoreboard_usage_hint_menu", value: "使用说明", comment: ""),
                action: "usageHint",
                group: .tools,
                icon: "info.circle",
                keepDialogOpen: true
            )
        )

        if sharingActive {
            items.append(
                ScoreboardMenuItem(
                    title: NSLocalizedString("sync_end_sharing", value: "结束同步", comment: ""),
                    action: "endSharing",
                    group: .sync,
                    icon: "xmark.circle"
                )
            )
        }
        items.append(contentsOf: extraItems.filter { $0.group == .sync })
        items.append(contentsOf: extraItems.filter { $0.group == .tools })

        return items
    }

    static func orderedMatchItems(_ items: [ScoreboardMenuItem], wide: Bool = false) -> [ScoreboardMenuItem] {
        let fourAcross = wide && items.count == 8
        func rank(_ item: ScoreboardMenuItem) -> Int {
            switch item.action {
            case "undo": return 0
            case "edit", "scoreboardEdit": return 1
            case ScoreboardMenuActionID.exchangeSide.rawValue, "frameRecord": return 2
            case "toggleReceiverIndicator", "settleFrame": return fourAcross ? 3 : 5
            case "reset", "restart": return 7
            case "endGame", "finish": return 8
            default:
                if item.placeAtEnd { return 6 }
                return item.action.lowercased().hasPrefix("settle") ? 5 : 4
            }
        }
        return items.sorted { (rank($0), $0.sortOrder) < (rank($1), $1.sortOrder) }
    }

    static func orderedTop(_ items: [ScoreboardMenuItem]) -> [ScoreboardMenuItem] {
        func rank(_ action: String) -> Int {
            switch action {
            case "voiceAnnouncement": return 0
            case "toggleMatchTime": return 1
            default: return 2
            }
        }
        return items.filter { $0.group == .sync }.sorted { rank($0.action) < rank($1.action) }
    }

    static func orderedTools(_ items: [ScoreboardMenuItem]) -> [ScoreboardMenuItem] {
        items.filter { $0.group == .tools || $0.action == "layout" }.sorted {
            func rank(_ action: String) -> Int { action == "whistle" ? 0 : action == "layout" ? 1 : 2 }
            return rank($0.action) < rank($1.action)
        }
    }
}

// MARK: - Dialog

func balancedMenuRows<T>(_ items: [T], wide: Bool = false) -> [[T]] {
    guard !items.isEmpty else { return [] }
    let sizes: [Int]
    switch (wide, items.count) {
    case (true, 7): sizes = [3, 4]
    case (true, 8): sizes = [4, 4]
    case (true, 10): sizes = [4, 4, 2]
    default:
        let count = (items.count + 2) / 3
        sizes = (0..<count).map { items.count / count + ($0 < items.count % count ? 1 : 0) }
    }
    var start = 0
    return sizes.map { length in
        defer { start += length }
        return Array(items[start..<(start + length)])
    }
}

/// 计分板菜单内语音选项浮层的状态机：
/// - 打开菜单或偏好/联动恢复 `voiceAnnouncementEnabled = true` 时不自动弹出，保证撤销等主菜单项首点即达。
/// - 仅用户主动在菜单中将语音从关切到开，或点击下拉箭头时打开；再次点击箭头、关闭语音、点其他菜单项或离开菜单时收起。
struct ScoreboardMenuVoicePopupState: Equatable {
    private(set) var isVisible = false
    private(set) var pendingUserEnable = false
    private(set) var pendingEnableToken: UInt64 = 0

    mutating func reset() {
        isVisible = false
        pendingUserEnable = false
    }

    /// 用户点击主语音开关卡片；从关切开时返回本次挂起令牌供超时清理使用。
    @discardableResult
    mutating func handleVoiceActionTap(currentlyEnabled: Bool) -> UInt64? {
        if currentlyEnabled {
            pendingUserEnable = false
            isVisible = false
            return nil
        }
        pendingUserEnable = true
        pendingEnableToken &+= 1
        return pendingEnableToken
    }

    /// 用户点击非语音菜单项时取消未兑现的开启挂起并收起浮层。
    mutating func handleNonVoiceActionTap() {
        pendingUserEnable = false
        isVisible = false
    }

    /// 挂起开启请求超时（例如 `prepareToEnable()` 未放行），防止后续偏好/联动恢复误弹。
    mutating func expirePendingUserEnable(token: UInt64) {
        guard pendingUserEnable, pendingEnableToken == token else { return }
        pendingUserEnable = false
    }

    /// `voiceAnnouncementEnabled` 变更回调：仅响应用户主动开启，忽略偏好恢复与联动同步。
    mutating func handleVoiceEnabledChange(_ enabled: Bool, hasVoiceOptions: Bool) {
        if !enabled {
            pendingUserEnable = false
            isVisible = false
            return
        }
        let shouldReveal = pendingUserEnable && hasVoiceOptions
        pendingUserEnable = false
        if shouldReveal {
            isVisible = true
        }
    }

    /// 用户主动点击语音卡下拉箭头：打开 / 重开 / 关闭。
    mutating func toggleManual(hasVoiceOptions: Bool) {
        pendingUserEnable = false
        if isVisible {
            isVisible = false
        } else if hasVoiceOptions {
            isVisible = true
        }
    }

    mutating func dismiss() {
        pendingUserEnable = false
        isVisible = false
    }
}

struct MenuDialog: View {
    @Environment(\.scoreboardInvitationRequested) private var invitationRequested

    @Environment(\.scoreboardUsageHintCoordinator) private var usageHintCoordinator
    @Environment(\.scoreboardUsageHintPresenter) private var usageHintPresenter
    let isVisible: Bool
    let onClose: () -> Void
    let onMenuItemClick: (String) -> Void
    var onUsageHint: (() -> Void)? = nil
    var showEndGame: Bool = false
    var showExchangeSide: Bool = true
    var resetConfirming: Bool = false
    var items: [ScoreboardMenuItem]? = nil
    var analyticsGameType: GameType? = nil
    var voiceAnnouncementEnabled: Bool = false
    @AppStorage("pingpongAnnounceServer") private var announceServer = true
    @AppStorage("voiceAnnouncementLanguage") private var voiceLanguagePref = "auto"
    @State private var voicePopupState = ScoreboardMenuVoicePopupState()
    @State private var voiceEnableTimeoutTask: Task<Void, Never>?
    @State private var showEndSharingConfirm = false

    private static let pendingVoiceEnableTimeoutNanoseconds: UInt64 = 500_000_000

    /// "zh-CN"/"en-US" 当前生效值:显式偏好优先,未手动选择时跟随 App 语言。
    private var selectedLanguageCode: String {
        if voiceLanguagePref == "zh-CN" || voiceLanguagePref == "en-US" { return voiceLanguagePref }
        return SportsVoiceSupport.localization.hasPrefix("zh") ? "zh-CN" : "en-US"
    }

    /// 语言选择器仅面向中文 App 用户(其他语言暂不提供入口,偏好仍生效)。
    private var showsLanguagePicker: Bool {
        SportsVoiceSupport.localization.hasPrefix("zh")
    }
    @State private var voiceCardCenterX: CGFloat = 0
    @State private var containerSize: CGSize = .zero

    private var hasServeOption: Bool {
        analyticsGameType == .pingpong && resolvedItems.contains { $0.action == "voiceAnnouncement" }
    }

    private func canPresentVoiceOptions(voiceEnabled: Bool) -> Bool {
        SportsVoiceOptionsPolicy.canPresent(
            isVoiceControl: resolvedItems.contains { $0.action == "voiceAnnouncement" },
            isVoiceEnabled: voiceEnabled,
            hasServeOption: hasServeOption,
            appLanguage: SportsVoiceSupport.localization
        )
    }

    private var hasVoiceOptions: Bool {
        canPresentVoiceOptions(voiceEnabled: voiceAnnouncementEnabled)
    }

    private var servePopupWidth: CGFloat { min(280, dialogWidth - 32) }
    private var voiceAnchorOffset: CGFloat { voiceCardCenterX > 0 ? voiceCardCenterX - dialogWidth / 2 : 0 }
    private var servePopupOffset: CGFloat {
        let limit = max(0, (dialogWidth - servePopupWidth) / 2 - 16)
        return min(limit, max(-limit, voiceAnchorOffset))
    }

    private func cancelPendingVoiceEnableTimeout() {
        voiceEnableTimeoutTask?.cancel()
        voiceEnableTimeoutTask = nil
    }

    private func schedulePendingVoiceEnableTimeout(token: UInt64) {
        cancelPendingVoiceEnableTimeout()
        voiceEnableTimeoutTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: Self.pendingVoiceEnableTimeoutNanoseconds)
            guard !Task.isCancelled else { return }
            voicePopupState.expirePendingUserEnable(token: token)
            voiceEnableTimeoutTask = nil
        }
    }

    // Keep the operation menu opaque over the saturated score panels. A single
    // surface and subtle dividers read more clearly than three stacked grays.
    private let dialogBackground = Theme.Chrome.menuSurface
    private let cardBackground = Theme.scoreboardDialogControl
    private let secondaryText = Theme.Chrome.secondary
    private let sectionDivider = Color.white.opacity(0.12)
    private let menuScrim = Color.black.opacity(0.54)
    /// 与 .tint(Theme.primary) 同源，避免确认态写死浅色 #4CAF50、
    /// 与强制 dark 环境下的 accent #30D158 形成同一弹层里的两种绿。
    private let confirmBackground = Theme.accentColor.opacity(0.55)

    private var resolvedItems: [ScoreboardMenuItem] {
        var resolved = items ?? ScoreboardMenuItemBuilder.defaultItems(
            showEndGame: showEndGame,
            showExchangeSide: showExchangeSide,
            resetConfirming: resetConfirming
        )
        if invitationRequested != nil, !resolved.contains(where: { $0.action == ScoreboardMenuActionID.coScoreInvite.rawValue }) {
            resolved.append(ScoreboardMenuItem(
                title: NSLocalizedString("co_score_entry", value: "邀请一起计分", comment: ""),
                action: ScoreboardMenuActionID.coScoreInvite.rawValue,
                group: .sync,
                icon: "person.badge.plus"
            ))
        }
        return resolved
    }

    private var syncItems: [ScoreboardMenuItem] {
        ScoreboardMenuItemBuilder.orderedTop(resolvedItems)
    }

    private var matchItems: [ScoreboardMenuItem] {
        ScoreboardMenuItemBuilder.orderedMatchItems(
            resolvedItems.filter { $0.group == .match && $0.action != "layout" },
            wide: wide
        )
    }

    private var toolItems: [ScoreboardMenuItem] {
        ScoreboardMenuItemBuilder.orderedTools(resolvedItems)
    }

    // 横屏、平板和分屏都以当前窗口能否容纳 420pt 面板和左右安全边距为准。
    private var wide: Bool { containerSize.width >= 452 }
    private var dialogWidth: CGFloat {
        Theme.dialogWidth(
            availableWidth: containerSize.width > 0 ? containerSize.width : 390,
            phonePreferredWidth: wide && matchItems.count >= 7 ? 420 : 320,
            padPreferredWidth: 480
        )
    }

    private var syncCardHeight: CGFloat { 48 }
    private var matchCardHeight: CGFloat { 72 }
    private var toolsCardWidth: CGFloat {
        let count = max(toolItems.count, 1)
        let inset: CGFloat = count >= 5 ? 12 : 32
        let availableWidth = dialogWidth - inset - CGFloat(count - 1) * toolsRowGap
        return min(64, max(0, availableWidth / CGFloat(count)))
    }
    private var toolsCardHeight: CGFloat { 46 }
    private var topBarPadding: CGFloat { 6 }
    private var gridVerticalPadding: CGFloat { 8 }
    private var toolsRowGap: CGFloat { toolItems.count >= 5 ? 4 : 12 }
    private var closeHeaderHeight: CGFloat { 60 }
    private var topBarHeight: CGFloat { syncCardHeight + topBarPadding * 2 }
    private var toolsBarHeight: CGFloat { toolsCardHeight + 8 }

    private var maxMatchSectionHeight: CGFloat {
        let headerHeight = syncItems.isEmpty ? closeHeaderHeight : topBarHeight
        let toolsHeight = toolItems.isEmpty ? 0 : toolsBarHeight
        let height = containerSize.height > 0 ? containerSize.height : 390
        return max(matchCardHeight + 16, height - headerHeight - toolsHeight - 24)
    }

    private var wrappedMatchSectionHeight: CGFloat {
        let rows = max(1, balancedMenuRows(matchItems, wide: wide).count)
        return CGFloat(rows) * matchCardHeight + CGFloat(rows - 1) * 6 + gridVerticalPadding * 2
    }

    private var resolvedMatchSectionHeight: CGFloat {
        min(wrappedMatchSectionHeight, maxMatchSectionHeight)
    }

    var body: some View {
        if isVisible {
            // Only the scrim measures the available area. The panel uses that
            // measurement to cap its grid and must not resize its own container.
            menuScrim
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)
                .transition(.opacity)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                    containerSize = size
                }
            .overlay {
                VStack(spacing: 0) {
                    if syncItems.isEmpty {
                        closeOnlyHeader
                    } else {
                        topStrip(items: syncItems)
                    }

                    if !matchItems.isEmpty {
                        ScrollView(
                            .vertical,
                            showsIndicators: wrappedMatchSectionHeight > maxMatchSectionHeight + 1
                        ) {
                            matchGrid(items: matchItems)
                        }
                        .frame(height: resolvedMatchSectionHeight)
                    }

                    if !toolItems.isEmpty {
                        toolsBar(items: toolItems)
                    }
                }
                .frame(width: dialogWidth)
                .coordinateSpace(name: "scoreboard_menu")
                // 高度完全 wrap_content：头部/底栏固定，中部网格由
                // resolvedMatchSectionHeight 按行数撑开（上限 maxMatchSectionHeight
                // 保证总高不超出屏幕）。不要用 frame(maxHeight:)——flexible frame
                // 会把钳制后的提议高度当成自身尺寸，把卡片撑到接近全屏
                // （f14d2491 曾把该修饰符带回，菜单项少的板面上下出现大段空白）。
                .background(dialogBackground)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 32, x: 0, y: 12)
                .contentShape(Rectangle())
                .onTapGesture { }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .overlay(alignment: .topTrailing) {
                    Text(" ")
                        .font(.system(size: 1))
                        .frame(width: 1, height: 1)
                        .opacity(0.001)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(NSLocalizedString("menu", value: "Menu", comment: "Scoreboard menu"))
                        .accessibilityIdentifier("scoreboard_menu_dialog")
                }
            }
            // 弹层表面固定深色（dialogBackground #202124），但内部仍引用 Theme.primary 等
            // 动态色；不强制 dark 会让同一个绿色随系统外观在 #4CAF50/#30D158 之间跳。
            // 与 GameOverDialog 对齐：固定深色面板一律锁定 dark 环境。
            .environment(\.colorScheme, .dark)
            .onAppear {
                cancelPendingVoiceEnableTimeout()
                voicePopupState.reset()
                var parameters: AnalyticsParameters = [.actionName: .string("menu_open")]
                if let analyticsGameType {
                    parameters[.gameType] = .string(analyticsGameType.analyticsIdentifier)
                }
                AppAnalytics.track(.scoreboardAction, parameters: parameters)
            }
            .onChange(of: voiceAnnouncementEnabled) { _, enabled in
                cancelPendingVoiceEnableTimeout()
                voicePopupState.handleVoiceEnabledChange(
                    enabled,
                    hasVoiceOptions: canPresentVoiceOptions(voiceEnabled: enabled)
                )
            }
            .onDisappear {
                cancelPendingVoiceEnableTimeout()
                voicePopupState.reset()
            }
            .alert(
                NSLocalizedString("sync_end_confirm_title", value: "结束同步？", comment: ""),
                isPresented: $showEndSharingConfirm
            ) {
                Button(NSLocalizedString("sync_end_sharing", value: "结束同步", comment: ""), role: .destructive) {
                    CloudSyncSession.shared.end()
                }
                Button(NSLocalizedString("cancel", value: "取消", comment: ""), role: .cancel) { }
            } message: {
                Text(NSLocalizedString(
                    "sync_end_confirm_message",
                    value: "结束同步后将断开与当前显示端的连接。",
                    comment: ""
                ))
            }
        }
    }

    // MARK: - Sections

    private var closeOnlyHeader: some View {
        HStack {
            Spacer()
            closeButton
        }
        .padding(.horizontal, (closeHeaderHeight - Theme.Inset.leadingIcon) / 2)
        .frame(height: closeHeaderHeight)
    }

    private func topStrip(items: [ScoreboardMenuItem]) -> some View {
        HStack(spacing: 4) {
            Color.clear
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)

            HStack(spacing: 4) {
                // 顶栏均分，箭头相对喇叭定位，避免靠近关闭键。
                if items.count == 1 {
                    Spacer(minLength: 0)
                }
                ForEach(items) { item in
                    menuCard(item: item, size: .medium, stripItem: true)
                        .frame(maxWidth: items.count == 1 ? (item.action == "voiceAnnouncement" ? 112 : 160) : .infinity)
                        .frame(height: syncCardHeight)
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.frame(in: .named("scoreboard_menu")).midX
                        } action: { center in
                            if item.action == "voiceAnnouncement" { voiceCardCenterX = center }
                        }
                        .overlay {
                            if item.action == "voiceAnnouncement", hasVoiceOptions {
                                Button {
                                    cancelPendingVoiceEnableTimeout()
                                    voicePopupState.toggleManual(hasVoiceOptions: hasVoiceOptions)
                                } label: {
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: items.count >= 3 ? 18 : 26, height: 26)
                                        .contentShape(Rectangle())
                                }
                                .accessibilityLabel(NSLocalizedString("voice_announcement_language", value: "Announcement language", comment: ""))
                                .accessibilityIdentifier("scoreboard_voice_options")
                                .offset(x: items.count >= 3 ? 19 : 24, y: -10)
                            }
                        }
                }
                if items.count == 1 {
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity)

            closeButton
        }
        .padding(.horizontal, (topBarHeight - Theme.Inset.leadingIcon) / 2)
        .padding(.vertical, topBarPadding)
        .overlay(alignment: .bottom) {
            sectionDivider.frame(height: 1).allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            if voicePopupState.isVisible, hasVoiceOptions {
                VStack(spacing: 0) {
                    Image(systemName: "triangle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(cardBackground)
                        .padding(.bottom, -Theme.Inset.mini)
                        .offset(x: voiceAnchorOffset - servePopupOffset)
                    VStack(spacing: 0) {
                        // UI 测试以独立的零尺寸元素识别分组或平铺，保留子开关的无障碍标识。
                        Color.clear.frame(width: 0, height: 0)
                            .accessibilityElement()
                            .accessibilityIdentifier(voicePanelGrouped ? "scoreboard_voice_panel_grouped" : "scoreboard_voice_panel_flat")
                        if hasServeOption {
                            VStack(spacing: 0) {
                                // 开关行用容器定高并垂直居中：直接给 Toggle 固定高度会裁切它，
                                // 连无障碍树里的 switch 都会消失。
                                Toggle(NSLocalizedString("voice_announce_server", value: "Announce server", comment: ""), isOn: $announceServer)
                                    .font(.system(size: 15))
                                    .foregroundStyle(.white)
                                    .tint(Theme.primary)
                                    .padding(.horizontal, horizontalInset)
                                    .accessibilityIdentifier("scoreboard_announce_server_toggle")
                                    .onChange(of: announceServer) { _, _ in
                                        ScoreVoiceAnnouncer.shared.stop()
                                    }
                            }
                            .frame(minHeight: serveRowHeight)
                            if showsLanguagePicker {
                                sectionDivider.frame(height: 1)
                            }
                        }
                        if showsLanguagePicker {
                            VStack(spacing: 0) {
                                VoiceOptionsHeader(languageCode: selectedLanguageCode, color: secondaryText)
                                    .padding(.horizontal, horizontalInset)
                                    .padding(.top, Theme.Inset.control)
                                voiceLanguageRow(code: "zh-CN", identifier: "scoreboard_voice_language_zh")
                                voiceLanguageRow(code: "en-US", identifier: "scoreboard_voice_language_en")
                                // 播报口径注释:每个语音项目都有自己的裁判口令,按项目族取文案;
                                // 未覆盖的项目不显示,避免把乒乓球那句套给排球。
                                if let noteKey = VoiceCallNoteFamily(gameType: analyticsGameType)?.noteKey(languageCode: selectedLanguageCode) {
                                    Text(NSLocalizedString(noteKey, comment: "Sport-specific scoring call examples"))
                                        .font(.system(size: 11))
                                        .foregroundStyle(secondaryText)
                                        .lineLimit(nil)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, horizontalInset)
                                        .padding(.vertical, Theme.sm)
                                        .background { Rectangle().fill(Color.white.opacity(0.08)) }
                                        .padding(.top, Theme.sm)
                                }
                            }
                        }
                    }
                    // 仅外框裁圆角，内部分区用直线分隔，说明底色贴合面板下沿。
                    // 在背景层吸收空白与说明区点击，既防穿透到底层菜单卡片（如撤销/重置），又不与前景 Toggle/Button 争手势。
                    .background {
                        RoundedRectangle(cornerRadius: 14)
                            .fill(cardBackground)
                            .contentShape(RoundedRectangle(cornerRadius: 14))
                            .onTapGesture { }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .frame(width: servePopupWidth)
                .fixedSize(horizontal: false, vertical: true)
                .offset(x: servePopupOffset, y: topBarHeight - 4)
                .shadow(color: .black.opacity(0.3), radius: 12, y: 4)
            }
        }
        .zIndex(1)
    }

    private var voicePanelGrouped: Bool { hasServeOption && showsLanguagePicker }
    private var horizontalInset: CGFloat { voicePanelGrouped ? 14 : 18 }
    private var serveRowHeight: CGFloat { voicePanelGrouped ? 50 : 56 }
    private var voiceOptionRowHeight: CGFloat { voicePanelGrouped ? 42 : 46 }

    /// 气泡内的语言勾选行:点选即写偏好,下一次播报生效。
    private func voiceLanguageRow(code: String, identifier: String) -> some View {
        Button {
            voiceLanguagePref = code
        } label: {
            HStack {
                Text(code == "zh-CN"
                     ? NSLocalizedString("voice_language_zh_cn", value: "Simplified Chinese", comment: "")
                     : NSLocalizedString("voice_language_en_us", value: "English", comment: ""))
                    .font(.system(size: 15))
                    .foregroundStyle(.white)
                Spacer()
                if selectedLanguageCode == code {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.primary)
                }
            }
            .padding(.horizontal, horizontalInset)
            .frame(minHeight: voiceOptionRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private func matchGrid(items: [ScoreboardMenuItem]) -> some View {
        let rows = balancedMenuRows(items, wide: wide)
        return VStack(spacing: 6) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 8) {
                    ForEach(row) { item in
                        menuCard(item: item, size: .large, stripItem: false)
                            .frame(maxWidth: .infinity)
                            .frame(height: matchCardHeight)
                    }
                }
            }
        }
        .padding(.horizontal, Theme.padding)
        .padding(.vertical, gridVerticalPadding)
    }

    private func toolsBar(items: [ScoreboardMenuItem]) -> some View {
        HStack(spacing: toolsRowGap) {
            ForEach(items) { item in
                menuCard(item: item, size: .small, stripItem: true)
                    .frame(width: toolsCardWidth, height: toolsCardHeight)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.xs)
        .overlay(alignment: .top) {
            sectionDivider.frame(height: 1).allowsHitTesting(false)
        }
    }

    private var closeButton: some View {
        ScoreboardDialogCloseButton(
            action: onClose,
            accessibilityIdentifier: "scoreboard_menu_close_button"
        )
    }

    // MARK: - Card

    private func menuCard(item: ScoreboardMenuItem, size: ScoreboardMenuCardSize, stripItem: Bool) -> some View {
        Button {
            guard item.enabled else { return }
            if item.action == "voiceAnnouncement" {
                if let token = voicePopupState.handleVoiceActionTap(currentlyEnabled: voiceAnnouncementEnabled) {
                    schedulePendingVoiceEnableTimeout(token: token)
                } else {
                    cancelPendingVoiceEnableTimeout()
                }
            } else {
                cancelPendingVoiceEnableTimeout()
                voicePopupState.handleNonVoiceActionTap()
            }
            trackMenuAction(item)
            if item.action == ScoreboardMenuActionID.coScoreInvite.rawValue, let invitationRequested {
                onClose()
                DispatchQueue.main.async { invitationRequested.wrappedValue = true }
                return
            }
            if item.action == "usageHint" {
                onClose()
                // Let the menu leave the hierarchy before presenting the
                // blocking usage overlay. Presenting both in one transaction
                // can leave the second-open card unhittable in landscape.
                DispatchQueue.main.async {
                    if let usageHintPresenter {
                        usageHintPresenter()
                    } else if let onUsageHint {
                        onUsageHint()
                    } else {
                        usageHintCoordinator?.presentFromMenu()
                    }
                }
                return
            }
            // Always notify parent first so pending green-confirm state can clear
            // when tapping non-confirm actions handled inside the dialog.
            onMenuItemClick(item.action)
            if item.action == "endSharing" {
                // 与投屏页「结束同步」同口径：二次确认后再断开，避免误触中断共享。
                onClose()
                DispatchQueue.main.async { showEndSharingConfirm = true }
                return
            }
            if item.action == "whistle" {
                SoundManager.shared.playSound("whistle")
                return
            }
            if item.action == "screenshot" {
                ScreenshotSaveCoordinator.shared.prepareForCapture()
                onClose()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    captureScoreboardScreenshot()
                }
                return
            }
            if !item.keepDialogOpen {
                onClose()
            }
        } label: {
            VStack(spacing: size == .large ? 7 : 4) {
                if let iconAsset = item.iconAsset {
                    Image(iconAsset)
                        .renderingMode(.original)
                        .resizable()
                        .scaledToFit()
                        .frame(width: iconSize(size), height: iconSize(size))
                        .accessibilityHidden(true)
                } else if let customText = item.customText {
                    Text(customText)
                        .font(.system(
                            size: customTextSize(size) * min(2, max(0.5, item.customTextScale)),
                            weight: .regular
                        ))
                        .foregroundColor(.white)
                } else if let icon = item.icon {
                    Group {
                        if icon == "pause" {
                            ScoreboardMenuPauseIcon()
                                .frame(width: iconSize(size), height: iconSize(size))
                        } else {
                            Image(systemName: icon)
                                .font(.system(size: iconSize(size), weight: .regular))
                        }
                    }
                    .foregroundColor(item.activeColor ?? .white)
                }

                Text(item.title)
                    .font(.system(size: labelSize(size), weight: size == .large ? .medium : .regular))
                    .foregroundColor(size == .large || item.confirming ? .white : secondaryText)
                    .lineLimit(size == .medium ? 1 : 2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(Theme.Inset.tight)
            .background(
                RoundedRectangle(cornerRadius: stripItem ? 8 : (size == .large ? 12 : 10), style: .continuous)
                    .fill(cardFill(item: item, stripItem: stripItem))
            )
            .opacity(item.enabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        // Preserve SwiftUI's native Button accessibility role. The compact
        // tool cards must remain queryable as Buttons in landscape UI tests.
        .accessibilityLabel(item.title)
        .accessibilityIdentifier("scoreboard_menu_action_\(item.action)")
        .disabled(!item.enabled)
    }

    private func trackMenuAction(_ item: ScoreboardMenuItem) {
        var parameters: AnalyticsParameters = [
            .actionName: .string(analyticsActionName(item.action))
        ]
        if let analyticsGameType {
            parameters[.gameType] = .string(analyticsGameType.analyticsIdentifier)
            if item.confirming,
               ["endGame", "finish", "settleMatch"].contains(item.action) {
                AppAnalytics.markNextMatchEndReason(.manualFinish, gameType: analyticsGameType)
            }
        }

        switch item.action {
        case "undo":
            AppAnalytics.track(.scoreboardAction, parameters: parameters)
        case "reset" where item.confirming:
            parameters[.result] = .string(AnalyticsResult.success.rawValue)
            AppAnalytics.track(.scoreboardAction, parameters: parameters)
        case "reset":
            parameters[.result] = .string(AnalyticsResult.requested.rawValue)
            AppAnalytics.track(.scoreboardAction, parameters: parameters)
        default:
            parameters[.result] = .string(AnalyticsResult.requested.rawValue)
            AppAnalytics.track(.scoreboardAction, parameters: parameters)
        }
    }

    private func analyticsActionName(_ action: String) -> String {
        var value = ""
        for character in action {
            if character.isUppercase {
                if !value.isEmpty { value.append("_") }
                value.append(character.lowercased())
            } else {
                value.append(character)
            }
        }
        return value
    }

    private func cardFill(item: ScoreboardMenuItem, stripItem: Bool) -> Color {
        if item.confirming { return confirmBackground }
        if stripItem { return .clear }
        return cardBackground
    }

    private func iconSize(_ size: ScoreboardMenuCardSize) -> CGFloat {
        switch size {
        case .large: return 24
        case .medium: return 20
        case .small: return 18
        }
    }

    private func labelSize(_ size: ScoreboardMenuCardSize) -> CGFloat {
        switch size {
        case .large: return min(15, max(13, matchCardHeight * 0.15))
        case .medium: return 12
        case .small: return 11
        }
    }

    private func customTextSize(_ size: ScoreboardMenuCardSize) -> CGFloat {
        switch size {
        case .large: return iconSize(size)
        case .medium: return 18
        case .small: return 14
        }
    }
}

private struct ScoreboardMenuPauseIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let size = min(rect.width, rect.height)
        let barWidth = size * 0.2
        let barHeight = size * 0.62
        let gap = size * 0.24
        let cornerSize = CGSize(width: barWidth * 0.36, height: barWidth * 0.36)
        let y = rect.midY - barHeight / 2
        var path = Path()
        for x in [rect.midX - gap / 2 - barWidth, rect.midX + gap / 2] {
            path.addRoundedRect(
                in: CGRect(x: x, y: y, width: barWidth, height: barHeight),
                cornerSize: cornerSize,
                style: .continuous
            )
        }
        return path
    }
}

private func captureScoreboardScreenshot() {
    ScreenshotSaveCoordinator.shared.captureCurrentWindowAndSubmit()
}

#Preview {
    ZStack {
        Color.red.opacity(0.8)
        MenuDialog(
            isVisible: true,
            onClose: {},
            onMenuItemClick: { _ in },
            showEndGame: true,
            resetConfirming: true
        )
    }
}
