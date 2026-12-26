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
    var id: String { action }
    let title: String
    let action: String
    let group: ScoreboardMenuGroup
    var icon: String? = nil
    var iconAsset: String? = nil
    var customText: String? = nil
    var customTextScale: CGFloat = 1
    var backgroundColor: Color? = nil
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

    static func orderedMatchItems(_ items: [ScoreboardMenuItem]) -> [ScoreboardMenuItem] {
        // Keep common controls ahead of sport-specific actions, even when
        // a screen inserts its edit action before the default items.
        let common = [ScoreboardMenuActionID.exchangeSide.rawValue, "layout", "reset", "restart", "endGame", "finish"]
        let undoItems = items.filter { $0.action == "undo" }
        let trailingItems = items.filter(\.placeAtEnd)
        let settlementItems = items.filter {
            !$0.placeAtEnd && $0.action.lowercased().hasPrefix("settle")
        }
        let middleItems = items.enumerated().filter { _, item in
            item.action != "undo"
                && !item.placeAtEnd
                && !item.action.lowercased().hasPrefix("settle")
        }.sorted { lhs, rhs in
            let lhsCommon = common.contains(lhs.element.action)
            let rhsCommon = common.contains(rhs.element.action)
            if lhsCommon != rhsCommon { return lhsCommon }
            let lhsOrder = lhs.element.action == "frameRecord" && lhs.element.sortOrder == 0
                ? 200
                : lhs.element.sortOrder
            let rhsOrder = rhs.element.action == "frameRecord" && rhs.element.sortOrder == 0
                ? 200
                : rhs.element.sortOrder
            return lhsOrder == rhsOrder ? lhs.offset < rhs.offset : lhsOrder < rhsOrder
        }.map(\.element)
        let sortedTrailingItems = trailingItems.enumerated().sorted { lhs, rhs in
            lhs.element.sortOrder == rhs.element.sortOrder
                ? lhs.offset < rhs.offset
                : lhs.element.sortOrder < rhs.element.sortOrder
        }.map(\.element)
        return undoItems + middleItems + settlementItems + sortedTrailingItems
    }
}

// MARK: - Dialog

func balancedMenuRows<T>(_ items: [T]) -> [[T]] {
    let count = (items.count + 2) / 3
    guard count > 0 else { return [] }
    var start = 0
    return (0..<count).map { row in
        let end = start + items.count / count + (row < items.count % count ? 1 : 0)
        defer { start = end }
        return Array(items[start..<end])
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
    var fixedThreeColumnGrid: Bool = false
    var analyticsGameType: GameType? = nil
    var voiceAnnouncementEnabled: Bool = false
    @AppStorage("pingpongAnnounceServer") private var announceServer = true
    @AppStorage("voiceAnnouncementLanguage") private var voiceLanguagePref = "auto"
    @State private var showServePopup = false
    @State private var showEndSharingConfirm = false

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

    private var hasVoiceOptions: Bool {
        SportsVoiceOptionsPolicy.canPresent(
            isVoiceControl: resolvedItems.contains { $0.action == "voiceAnnouncement" },
            isVoiceEnabled: voiceAnnouncementEnabled,
            hasServeOption: hasServeOption,
            appLanguage: SportsVoiceSupport.localization
        )
    }

    private var servePopupWidth: CGFloat { min(280, dialogWidth - 32) }
    private var voiceAnchorOffset: CGFloat { voiceCardCenterX > 0 ? voiceCardCenterX - dialogWidth / 2 : 0 }
    private var servePopupOffset: CGFloat {
        let limit = max(0, (dialogWidth - servePopupWidth) / 2 - 16)
        return min(limit, max(-limit, voiceAnchorOffset))
    }

    private func revealServePopup() {
        guard hasVoiceOptions else { return }
        showServePopup = true
    }

    // Keep the operation menu opaque over the saturated score panels. A single
    // surface and subtle dividers read more clearly than three stacked grays.
    private let dialogBackground = Color(hex: "202124")
    private let cardBackground = Theme.scoreboardDialogControl
    private let secondaryText = Color(hex: "C7C7CC")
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
        resolvedItems.filter { $0.group == .sync }
    }

    private var matchItems: [ScoreboardMenuItem] {
        ScoreboardMenuItemBuilder.orderedMatchItems(resolvedItems.filter { $0.group == .match })
    }

    private var toolItems: [ScoreboardMenuItem] {
        resolvedItems.filter { $0.group == .tools }
    }

    private var containerShortSide: CGFloat {
        let shortSide = min(containerSize.width, containerSize.height)
        return shortSide > 0 ? shortSide : 320
    }

    private var dialogWidth: CGFloat {
        Theme.dialogWidth(
            availableWidth: containerSize.width > 0
                ? containerSize.width
                : (Theme.usesPadLayout ? 1_024 : 430),
            role: .scoreboardMenu
        )
    }

    // Let wide iPad cards gain enough vertical breathing room without turning
    // them into squares. Phones stay at the established 72pt height.
    private var syncCardHeight: CGFloat { 56 }
    private var matchCardHeight: CGFloat {
        let cardWidth = (dialogWidth - 32 - 16) / 3
        return min(108, max(72, cardWidth * 0.75))
    }
    private var toolsCardWidth: CGFloat {
        let count = max(toolItems.count, 1)
        let availableWidth = dialogWidth - 32 - CGFloat(count - 1) * toolsRowGap
        return min(64, max(44, availableWidth / CGFloat(count)))
    }
    private var toolsCardHeight: CGFloat { 52 }
    private var topBarPadding: CGFloat { 10 }
    private var gridVerticalPadding: CGFloat { 14 }
    /// 乒乓球双打 5 个工具项（含时间显示）单行紧凑适配；其他项目保持原间距。
    private var toolsRowGap: CGFloat { fixedThreeColumnGrid ? 8 : 16 }
    private var closeHeaderHeight: CGFloat { 60 }
    private var topBarHeight: CGFloat { syncCardHeight + topBarPadding * 2 }
    private var toolsBarHeight: CGFloat { toolsCardHeight + gridVerticalPadding * 2 }

    private var maxMatchSectionHeight: CGFloat {
        let headerHeight = syncItems.isEmpty ? closeHeaderHeight : topBarHeight
        let toolsHeight = toolItems.isEmpty ? 0 : toolsBarHeight
        return max(matchCardHeight + 16, containerShortSide - headerHeight - toolsHeight - 32)
    }

    /// Wrap height of the match grid is determined by its fixed rows, row gap,
    /// and vertical section padding, so runtime measurement is unnecessary.
    private var wrappedMatchSectionHeight: CGFloat {
        let rows = max(1, Int(ceil(Double(matchItems.count) / 3)))
        return CGFloat(rows) * matchCardHeight + CGFloat(rows - 1) * 8 + gridVerticalPadding * 2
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
                revealServePopup()
                var parameters: AnalyticsParameters = [.actionName: .string("menu_open")]
                if let analyticsGameType {
                    parameters[.gameType] = .string(analyticsGameType.analyticsIdentifier)
                }
                AppAnalytics.track(.scoreboardAction, parameters: parameters)
            }
            .onChange(of: voiceAnnouncementEnabled) { _, enabled in
                if enabled { revealServePopup() } else { showServePopup = false }
            }
            .onDisappear { showServePopup = false }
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
        .padding(.horizontal, (closeHeaderHeight - 44) / 2)
        .frame(height: closeHeaderHeight)
    }

    private func topStrip(items: [ScoreboardMenuItem]) -> some View {
        HStack(spacing: 4) {
            Color.clear
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)

            HStack(spacing: 4) {
                // 单卡顶栏(如只有「语音播报」)收束到 160pt 并居中:否则一张卡横跨整行,
                // 展开箭头会被挤到关闭按钮旁边。多卡仍等分。
                if items.count == 1 {
                    Spacer(minLength: 0)
                }
                ForEach(items) { item in
                    menuCard(item: item, size: .medium, stripItem: true)
                        .frame(maxWidth: items.count == 1 ? 160 : .infinity)
                        .frame(height: syncCardHeight)
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.frame(in: .named("scoreboard_menu")).midX
                        } action: { center in
                            if item.action == "voiceAnnouncement" { voiceCardCenterX = center }
                        }
                            .overlay(alignment: .trailing) {
                                if item.action == "voiceAnnouncement", hasVoiceOptions {
                                    Button {
                                        if showServePopup { showServePopup = false } else { revealServePopup() }
                                    } label: {
                                        Image(systemName: "chevron.down")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .frame(width: 24, height: 44)
                                    }
                                    .accessibilityLabel(NSLocalizedString("voice_announcement_language", value: "Announcement language", comment: ""))
                                    .accessibilityIdentifier("scoreboard_voice_options")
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
        .padding(.horizontal, (topBarHeight - 44) / 2)
        .padding(.vertical, topBarPadding)
        .overlay(alignment: .bottom) {
            sectionDivider.frame(height: 1).allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            if showServePopup, hasVoiceOptions {
                VStack(spacing: 0) {
                    Image(systemName: "triangle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(cardBackground)
                        .padding(.bottom, -3)
                        .offset(x: voiceAnchorOffset - servePopupOffset)
                    VStack(spacing: voicePanelGrouped ? 8 : 0) {
                        // UI 测试以独立的零尺寸元素识别分组或平铺，保留子开关的无障碍标识。
                        Color.clear.frame(width: 0, height: 0)
                            .accessibilityElement()
                            .accessibilityIdentifier(voicePanelGrouped ? "scoreboard_voice_panel_grouped" : "scoreboard_voice_panel_flat")
                        if hasServeOption {
                            serveGroup {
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
                        }
                        if showsLanguagePicker {
                            serveGroup {
                                // 节标题 12pt 次级色:与 15pt 选项拉开层级。
                                Text(NSLocalizedString("voice_announcement_language", value: "Announcement language", comment: ""))
                                    .font(.system(size: 12))
                                    .foregroundStyle(secondaryText)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, horizontalInset)
                                    .padding(.top, sectionTitleTop)
                                voiceLanguageRow(code: "zh-CN", identifier: "scoreboard_voice_language_zh")
                                voiceLanguageRow(code: "en-US", identifier: "scoreboard_voice_language_en")
                                // 播报口径注释:每个语音项目都有自己的裁判口令,按项目族取文案;
                                // 未覆盖的项目不显示,避免把乒乓球那句套给排球。
                                if let noteKey = voiceCallNoteKey {
                                    Text(NSLocalizedString(noteKey, comment: "Sport-specific scoring call examples"))
                                        .font(.system(size: 11))
                                        .foregroundStyle(secondaryText)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(10)
                                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                                        .padding(.horizontal, horizontalInset)
                                        .padding(.top, 10)
                                        .padding(.bottom, noteBottom)
                                }
                            }
                        }
                    }
                    // 注意：identifier 挂在容器上会覆盖子 Toggle 的 identifier（Toggle 会变成容器 id），
                    // 所以面板形态只用 testTag 语义外的背景层标记，不参与无障碍合并。
                    .background(cardBackground, in: RoundedRectangle(cornerRadius: 14))
                }
                .frame(width: servePopupWidth)
                .offset(x: servePopupOffset, y: topBarHeight - 4)
                .shadow(color: .black.opacity(0.3), radius: 12, y: 4)
            }
        }
        .zIndex(1)
    }

    /// 当前项目 + 所选语言对应的口径文案 key;未覆盖的项目返回 nil(不显示)。
    private var voiceCallNoteKey: String? {
        guard let family = VoiceCallNoteFamily(gameType: analyticsGameType) else { return nil }
        let useZh = selectedLanguageCode == "zh-CN"
        switch family {
        case .pingPong: return useZh ? "voice_call_note_pingpong_zh" : "voice_call_note_pingpong_en"
        case .badminton: return useZh ? "voice_call_note_badminton_zh" : "voice_call_note_badminton_en"
        case .tennis: return useZh ? "voice_call_note_tennis_zh" : "voice_call_note_tennis_en"
        case .pickleball: return useZh ? "voice_call_note_pickleball_zh" : "voice_call_note_pickleball_en"
        case .volleyball: return useZh ? "voice_call_note_volleyball_zh" : "voice_call_note_volleyball_en"
        case .squash: return useZh ? "voice_call_note_squash_zh" : "voice_call_note_squash_en"
        }
    }

    /// 两段并存才分组套卡;只剩一段时把壳吃掉(与安卓 / 鸿蒙同一规则)。
    private var voicePanelGrouped: Bool { hasServeOption && showsLanguagePicker }
    private var horizontalInset: CGFloat { voicePanelGrouped ? 14 : 18 }
    private var serveRowHeight: CGFloat { voicePanelGrouped ? 50 : 56 }
    private var voiceOptionRowHeight: CGFloat { voicePanelGrouped ? 42 : 46 }
    private var sectionTitleTop: CGFloat { voicePanelGrouped ? 12 : 16 }
    private var noteBottom: CGFloat { voicePanelGrouped ? 10 : 18 }

    /// 分组卡:两段以上每段一张 6% 白底小卡;单段时不画,内容直接铺在面板上。
    @ViewBuilder
    private func serveGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .frame(maxWidth: .infinity)
            .background(
                voicePanelGrouped ? Color.white.opacity(0.06) : Color.clear,
                in: RoundedRectangle(cornerRadius: 12)
            )
    }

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

    private func resolvedMatchRows(_ items: [ScoreboardMenuItem]) -> [[ScoreboardMenuItem]] {
        if fixedThreeColumnGrid {
            return stride(from: 0, to: items.count, by: 3).map { start in
                Array(items[start..<min(start + 3, items.count)])
            }
        }
        return balancedMenuRows(items)
    }

    private func matchGrid(items: [ScoreboardMenuItem]) -> some View {
        let rows = resolvedMatchRows(items)
        return VStack(spacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 8) {
                    ForEach(row) { item in
                        menuCard(item: item, size: .large, stripItem: false)
                            .frame(maxWidth: .infinity)
                            .frame(height: matchCardHeight)
                    }
                    if fixedThreeColumnGrid && row.count < 3 {
                        ForEach(0..<(3 - row.count), id: \.self) { _ in
                            Color.clear
                                .frame(maxWidth: .infinity)
                                .frame(height: matchCardHeight)
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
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
        .padding(.vertical, gridVerticalPadding)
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
                            weight: .bold
                        ))
                        .foregroundColor(.white)
                } else if let icon = item.icon {
                    Group {
                        if icon == "pause" {
                            ScoreboardMenuPauseIcon()
                                .frame(width: iconSize(size), height: iconSize(size))
                        } else {
                            Image(systemName: icon)
                                .font(.system(size: iconSize(size), weight: .semibold))
                        }
                    }
                    .foregroundColor(item.activeColor ?? .white)
                }

                Text(item.title)
                    .font(.system(size: labelSize(size), weight: size == .large ? .medium : .regular))
                    .foregroundColor(size == .large || item.confirming ? .white : secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(2)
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
        // 对齐安卓：extra 菜单项可携带自定义底色（如斯诺克浅绿高亮卡）。
        return item.backgroundColor ?? cardBackground
    }

    private func iconSize(_ size: ScoreboardMenuCardSize) -> CGFloat {
        switch size {
        case .large: return min(34, max(28, matchCardHeight * 0.35))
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
        case .large: return min(34, max(28, matchCardHeight * 0.35))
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
