import LinkCore
import ScoreCore
import SwiftUI

enum WatchHomeItem: String, CaseIterable {
    // Regulation 3x3/5v5 basketball is intentionally absent: its retained
    // scoreboard can only be opened by a phone-initiated linked session.
    case badminton
    case pingpong
    case tennis
    case badmintonDoubles
    case pingpongDoubles
    case tennisDoubles
    case pickleball
    case pickleballDoubles
    case football
    case football5v5
    case volleyball
    case beachVolleyball = "beach_volleyball"
    case airVolleyball = "air_volleyball"
    case foosball
    /// Watch-only tool (not synced to phone).
    case basketball_training
    case douniu
    case footballShootingTraining = "football_shooting_training"
    case eightBall
    case nineBall
    case snooker
    case archery
    case shuttlecock
    case squash

    /// Game identity used for the shared phone artwork.
    var gameType: WatchGameType {
        switch self {
        case .badminton, .badmintonDoubles: return .badminton
        case .tennis, .tennisDoubles: return .tennis
        case .pingpong, .pingpongDoubles: return .pingpong
        case .pickleball, .pickleballDoubles: return .pickleball
        case .shuttlecock: return .shuttlecock
        case .volleyball: return .volleyball
        case .beachVolleyball: return .beachVolleyball
        case .airVolleyball: return .airVolleyball
        case .squash: return .squash
        case .foosball: return .foosball
        case .football: return .football
        case .football5v5: return .football5v5
        case .archery: return .archery
        case .eightBall: return .eightBall
        case .nineBall: return .nineBall
        case .snooker: return .snooker
        case .douniu: return .douniu
        case .footballShootingTraining: return .footballShootingTraining
        case .basketball_training: return .basketballTraining
        }
    }
}

enum WatchHomePinning {
    static let maximumPinnedItems = 2

    static func normalizedItems(from itemIDs: [String]) -> [WatchHomeItem] {
        var result: [WatchHomeItem] = []
        for itemID in itemIDs {
            guard let item = WatchHomeItem(rawValue: itemID),
                  !result.contains(item) else {
                continue
            }
            result.append(item)
            if result.count == maximumPinnedItems {
                break
            }
        }
        return result
    }

    static func orderedItems(pinnedItems: [WatchHomeItem]) -> [WatchHomeItem] {
        let normalized = normalizedItems(from: pinnedItems.map(\.rawValue))
        return normalized + WatchHomeItem.allCases.filter { !normalized.contains($0) }
    }

    static func adding(
        _ item: WatchHomeItem,
        to pinnedItems: [WatchHomeItem]
    ) -> [WatchHomeItem]? {
        let normalized = normalizedItems(from: pinnedItems.map(\.rawValue))
        if normalized.contains(item) {
            return normalized
        }
        guard normalized.count < maximumPinnedItems else { return nil }
        return normalized + [item]
    }

    static func removing(
        _ item: WatchHomeItem,
        from pinnedItems: [WatchHomeItem]
    ) -> [WatchHomeItem] {
        normalizedItems(from: pinnedItems.map(\.rawValue)).filter { $0 != item }
    }
}

private enum WatchHomePreflightPicker {
    case nineBallPlayers
    case basketballTraining
}

struct WatchHomeTabView: View {
    private static let scrollTopAnchor = "watch-home-top"

    @Environment(WatchResumeSessionStore.self) private var resumeStore
    @Environment(WatchLinkService.self) private var linkService
    @Binding var scoreboardRoute: WatchScoreboardRoute?
    let onResume: (WatchResumeSession) -> Void
    @State private var pinnedItems: [WatchHomeItem] = WatchHomePinning.normalizedItems(
        from: WatchPreferences.shared.pinnedHomeItemIDs
    )
    @State private var practice: WatchCourtPractice?
    @State private var preflightPicker: WatchHomePreflightPicker?
    @State private var pinDialogItem: WatchHomeItem?
    @State private var showPinLimitAlert = false
    @State private var toastMessage: String?
    @State private var toastToken = UUID()
    @State private var scrollToTopRequest = 0

    private var orderedItems: [WatchHomeItem] {
        WatchHomePinning.orderedItems(pinnedItems: pinnedItems)
    }

    var body: some View {
        ZStack(alignment: .top) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 8) {
                        Color.clear
                            .frame(height: 0)
                            .id(Self.scrollTopAnchor)

                        ForEach(orderedItems, id: \.rawValue) { item in
                            WatchHomePillControl(
                                icon: icon(for: item),
                                iconAsset: WatchCatalogIconAssets.homeItem(item),
                                title: title(for: item),
                                isPinned: pinnedItems.contains(item),
                                longPressActionTitle: pinActionTitle(for: item),
                                onTap: { handleTap(item) },
                                onLongPress: { handleLongPress(item) }
                            )
                        }

                        Text(NSLocalizedString(
                            "watch_home_pin_hint",
                            value: "长按可置顶项目",
                            comment: "Long press to pin projects"
                        ))
                        .font(.system(size: 11))
                        .foregroundStyle(WatchTheme.secondaryText)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                    }
                    .padding(.horizontal, WatchLayout.pageHorizontalPadding)
                    .padding(.top, resumeStore.session == nil ? 0 : WatchMetrics.pillHeight + 8)
                    .padding(.bottom, 12)
                }
                .onChange(of: scrollToTopRequest) { _, _ in
                    withAnimation {
                        proxy.scrollTo(Self.scrollTopAnchor, anchor: .top)
                    }
                }
            }

            if let session = resumeStore.session {
                WatchResumeGameBar(
                    session: session,
                    onResume: { onResume(session) },
                    onDiscard: { discardResume(session) }
                )
                .id(session.startedAt)
                .padding(.horizontal, WatchLayout.pageHorizontalPadding)
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(1)
            }

            if let preflightPicker {
                // 人数/模式弹窗必须压过 zIndex(1) 的续玩条，否则弹窗标题与
                // 关闭键被绿条遮挡且无法点击。
                preflightOverlay(preflightPicker)
                    .zIndex(2)
            }

            if let toastMessage {
                VStack {
                    Spacer()
                    WatchToastView(message: toastMessage)
                        .padding(.bottom, 14)
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .background(WatchTheme.background)
        .navigationTitle(preflightPicker == nil ? NSLocalizedString("tab_score", comment: "Score") : "")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $practice) { WatchCourtPracticeView(sport: $0) }
        .onAppear {
            loadPinnedItems()
        }
        .confirmationDialog(
            pinDialogTitle,
            isPresented: pinDialogPresented,
            titleVisibility: .visible
        ) {
            if let item = pinDialogItem {
                if pinnedItems.contains(item) {
                    Button(
                        NSLocalizedString(
                            "watch_home_unpin_confirm",
                            value: "取消置顶",
                            comment: "Unpin project"
                        ),
                        role: .destructive
                    ) {
                        unpin(item)
                    }
                } else {
                    Button(NSLocalizedString(
                        "watch_home_pin_confirm",
                        value: "置顶",
                        comment: "Pin project"
                    )) {
                        pin(item)
                    }
                }
            }
            Button(NSLocalizedString("cancel", comment: "Cancel"), role: .cancel) { }
        }
        .alert(
            NSLocalizedString(
                "watch_home_pin_full_title",
                value: "置顶已满",
                comment: "Pinned projects full"
            ),
            isPresented: $showPinLimitAlert
        ) {
            Button(NSLocalizedString("confirm", comment: "Confirm"), role: .cancel) { }
        } message: {
            Text(NSLocalizedString(
                "watch_home_pin_full_message",
                value: "最多置顶 2 个项目，请先取消一个。",
                comment: "Up to two projects can be pinned"
            ))
        }
    }

    private func discardResume(_ session: WatchResumeSession) {
        guard let current = resumeStore.session,
              current.startedAt == session.startedAt,
              current.linkHandle == session.linkHandle else { return }
        if current.linkHandle != nil,
           let context = resumeStore.linkContextForResume(linkService.storedLinkContext) {
            if linkService.resumeContext == nil {
                linkService.restoreSuspendedSession(context)
            }
            linkService.discardResumableSession()
        }
        resumeStore.clear()
    }

    private var pinDialogPresented: Binding<Bool> {
        Binding(
            get: { pinDialogItem != nil },
            set: { isPresented in
                if !isPresented {
                    pinDialogItem = nil
                }
            }
        )
    }

    private var pinDialogTitle: String {
        guard let item = pinDialogItem else { return "" }
        return pinnedItems.contains(item)
            ? NSLocalizedString(
                "watch_home_unpin_title",
                value: "取消置顶？",
                comment: "Unpin project confirmation title"
            )
            : NSLocalizedString(
                "watch_home_pin_title",
                value: "置顶项目？",
                comment: "Pin project confirmation title"
            )
    }

    private func icon(for item: WatchHomeItem) -> String {
        switch item {
        case .badminton, .badmintonDoubles: return "🏸"
        case .tennis, .tennisDoubles: return "🎾"
        case .pingpong, .pingpongDoubles: return "🏓"
        case .pickleball, .pickleballDoubles: return "🏓"
        case .volleyball, .beachVolleyball, .airVolleyball: return "🏐"
        case .shuttlecock: return "🏸"
        case .squash: return "🎾"
        case .foosball: return "⚽"
        case .football, .football5v5: return "⚽"
        case .archery: return "🏹"
        case .eightBall, .nineBall, .snooker: return "🎱"
        case .douniu, .footballShootingTraining: return item.gameType.icon
        case .basketball_training: return "🏀"
        }
    }

    private func title(for item: WatchHomeItem) -> String {
        switch item {
        case .badminton: return NSLocalizedString("game_badminton", comment: "")
        case .badmintonDoubles: return NSLocalizedString("game_badminton_doubles", value: "羽毛球双打", comment: "")
        case .tennis: return NSLocalizedString("game_tennis", comment: "")
        case .tennisDoubles: return NSLocalizedString("game_tennis_doubles", value: "网球双打", comment: "")
        case .pingpong: return NSLocalizedString("game_pingpong", comment: "")
        case .pingpongDoubles: return NSLocalizedString("game_pingpong_doubles", value: "乒乓球双打", comment: "")
        case .pickleball: return NSLocalizedString("game_pickleball", comment: "")
        case .pickleballDoubles: return NSLocalizedString("game_pickleball_doubles", value: "匹克球双打", comment: "")
        case .volleyball, .beachVolleyball, .airVolleyball: return item.gameType.displayName
        case .shuttlecock: return NSLocalizedString("game_shuttlecock", value: "毽子", comment: "")
        case .squash: return NSLocalizedString("game_squash", value: "壁球", comment: "")
        case .foosball: return NSLocalizedString("game_foosball", value: "桌上足球", comment: "")
        case .football: return NSLocalizedString("game_football", value: "足球", comment: "")
        case .football5v5: return NSLocalizedString("game_football_5v5", value: "五人制足球", comment: "")
        case .archery: return NSLocalizedString("game_archery", comment: "")
        case .eightBall: return NSLocalizedString("game_eight_ball", value: "黑八", comment: "")
        case .nineBall: return NSLocalizedString("game_nine_ball", value: "Chase", comment: "")
        case .snooker: return NSLocalizedString("game_snooker", value: "斯诺克", comment: "")
        case .douniu, .footballShootingTraining: return item.gameType.displayName
        case .basketball_training: return NSLocalizedString("tool_basketball_training", comment: "")
        }
    }

    private func handleTap(_ item: WatchHomeItem) {
        switch item {
        case .douniu: practice = .douniu
        case .footballShootingTraining: practice = .shooting
        case .nineBall:
            preflightPicker = .nineBallPlayers
        case .basketball_training:
            preflightPicker = .basketballTraining
        default:
            guard let sport = setupSport(for: item) else { return }
            scoreboardRoute = .setup(sport: sport, playerCount: sport.defaultPlayerCount)
        }
    }

    private func handleLongPress(_ item: WatchHomeItem) {
        WatchHaptics.shared.play(.strong)
        if !pinnedItems.contains(item),
           pinnedItems.count >= WatchHomePinning.maximumPinnedItems {
            showPinLimitAlert = true
            return
        }
        pinDialogItem = item
    }

    private func setupSport(for item: WatchHomeItem) -> WatchSetupSport? {
        switch item {
        case .badminton: .badminton
        case .badmintonDoubles: .badmintonDoubles
        case .tennis: .tennis
        case .tennisDoubles: .tennisDoubles
        case .pingpong: .pingpong
        case .pingpongDoubles: .pingpongDoubles
        case .pickleball: .pickleball
        case .pickleballDoubles: .pickleballDoubles
        case .volleyball: .volleyball
        case .beachVolleyball: .beachVolleyball
        case .airVolleyball: .airVolleyball
        case .shuttlecock: .shuttlecock
        case .squash: .squash
        case .foosball: .foosball
        case .football: .football
        case .football5v5: .football5v5
        case .archery: .archery
        case .eightBall: .eightBall
        case .nineBall: .nineBall
        case .snooker: .snooker
        case .basketball_training, .douniu, .footballShootingTraining: nil
        }
    }

    @ViewBuilder
    private func preflightOverlay(_ picker: WatchHomePreflightPicker) -> some View {
        let compact = WatchLayout.isCompactScreen
        ZStack {
            Button {
                preflightPicker = nil
            } label: {
                WatchTheme.fullScreenOverlayScrim
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("cancel", value: "取消", comment: ""))

            VStack(spacing: 0) {
                WatchDialogHeader(
                    title: picker == .nineBallPlayers
                        ? NSLocalizedString("watch_setup_select_players", value: "选择人数", comment: "")
                        : NSLocalizedString("watch_bb_select_mode", value: "选择计分方式", comment: ""),
                    onClose: { preflightPicker = nil }
                )
                .padding(
                    .bottom,
                    picker == .basketballTraining
                        ? (compact ? 12 : 14)
                        : (compact ? 8 : 12)
                )

                if picker == .nineBallPlayers {
                    VStack(spacing: compact ? 6 : 7) {
                        ForEach(2...4, id: \.self) { count in
                            preflightButton(
                                String.localizedStringWithFormat(
                                    NSLocalizedString("watch_setup_player_count", value: "%d 人", comment: ""),
                                    count
                                )
                            ) {
                                preflightPicker = nil
                                scoreboardRoute = .setup(sport: .nineBall, playerCount: count)
                            }
                        }
                    }
                } else {
                    VStack(spacing: compact ? 8 : 10) {
                        HStack(spacing: 6) {
                            trainingModeButton(.fixed1, title: NSLocalizedString("watch_bb_1pt", value: "1分", comment: ""))
                            trainingModeButton(.fixed2, title: NSLocalizedString("watch_bb_2pt", value: "2分", comment: ""))
                            trainingModeButton(.fixed3, title: NSLocalizedString("watch_bb_3pt", value: "3分", comment: ""))
                        }
                        trainingModeButton(
                            .free,
                            title: NSLocalizedString("watch_bb_free", value: "自由", comment: ""),
                            fillsWidth: true
                        )
                    }
                }
            }
            .padding(.horizontal, compact ? 10 : 12)
            .padding(.top, compact ? 10 : 12)
            .padding(.bottom, compact ? 10 : 14)
            .frame(maxWidth: .infinity)
            .background(WatchTheme.listItemBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, WatchLayout.pageHorizontalPadding)
            .padding(.top, compact ? 22 : 26)
            .padding(.bottom, compact ? 4 : 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }

    private func trainingModeButton(
        _ mode: ShotTrainingMode,
        title: String,
        fillsWidth: Bool = false
    ) -> some View {
        Button {
            preflightPicker = nil
            scoreboardRoute = .basketballTraining(mode: mode)
        } label: {
            Text(title)
                .font(.system(size: fillsWidth ? 15 : 13, weight: .medium))
                .foregroundStyle(WatchTheme.primaryText)
                .frame(maxWidth: .infinity)
                .frame(height: WatchLayout.isCompactScreen ? 38 : 42)
                .background(WatchTheme.subtleFill)
                .clipShape(RoundedRectangle(cornerRadius: WatchMetrics.nestedRowRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: fillsWidth ? .infinity : nil)
    }

    private func preflightButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: WatchLayout.isCompactScreen ? 14 : 15, weight: .medium))
                .foregroundStyle(WatchTheme.primaryText)
                .frame(maxWidth: .infinity)
                .frame(height: WatchLayout.isCompactScreen ? 32 : 36)
                .background(WatchTheme.subtleFill)
                .clipShape(RoundedRectangle(cornerRadius: WatchMetrics.nestedRowRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    private func pinActionTitle(for item: WatchHomeItem) -> String {
        pinnedItems.contains(item)
            ? NSLocalizedString(
                "watch_home_unpin_confirm",
                value: "取消置顶",
                comment: "Unpin project"
            )
            : NSLocalizedString(
                "watch_home_pin_confirm",
                value: "置顶",
                comment: "Pin project"
            )
    }

    private func loadPinnedItems() {
        let storedIDs = WatchPreferences.shared.pinnedHomeItemIDs
        let normalized = WatchHomePinning.normalizedItems(from: storedIDs)
        pinnedItems = normalized
        let normalizedIDs = normalized.map(\.rawValue)
        if normalizedIDs != storedIDs {
            WatchPreferences.shared.pinnedHomeItemIDs = normalizedIDs
        }
    }

    private func pin(_ item: WatchHomeItem) {
        pinDialogItem = nil
        guard let updated = WatchHomePinning.adding(item, to: pinnedItems) else {
            showPinLimitAlert = true
            return
        }
        persistPinnedItems(updated)
        scrollToTopRequest += 1
        showToast(NSLocalizedString(
            "watch_home_pin_success",
            value: "已置顶",
            comment: "Pinned to top"
        ))
    }

    private func unpin(_ item: WatchHomeItem) {
        pinDialogItem = nil
        persistPinnedItems(WatchHomePinning.removing(item, from: pinnedItems))
        showToast(NSLocalizedString(
            "watch_home_unpin_success",
            value: "已取消置顶",
            comment: "Removed from pinned"
        ))
    }

    private func persistPinnedItems(_ items: [WatchHomeItem]) {
        let normalized = WatchHomePinning.normalizedItems(from: items.map(\.rawValue))
        pinnedItems = normalized
        WatchPreferences.shared.pinnedHomeItemIDs = normalized.map(\.rawValue)
    }

    private func showToast(_ message: String) {
        let token = UUID()
        toastToken = token
        withAnimation {
            toastMessage = message
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard toastToken == token else { return }
            withAnimation {
                toastMessage = nil
            }
        }
    }
}

private struct WatchHomePillControl: View {
    let icon: String
    var iconAsset: String? = nil
    let title: String
    let isPinned: Bool
    let longPressActionTitle: String
    let onTap: () -> Void
    let onLongPress: () -> Void

    var body: some View {
        WatchPillRow(
            icon: icon,
            iconAsset: iconAsset,
            title: title,
            trailingSystemImage: isPinned ? "pin.fill" : nil,
            compactSpacing: WatchLayout.isCompactScreen
        )
        .contentShape(Rectangle())
        .gesture(
            LongPressGesture(minimumDuration: WatchTiming.longPressThreshold)
                .exclusively(before: TapGesture())
                .onEnded { value in
                    switch value {
                    case .first:
                        onLongPress()
                    case .second:
                        onTap()
                    }
                }
        )
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            onTap()
        }
        .accessibilityAction(named: Text(longPressActionTitle)) {
            onLongPress()
        }
    }
}
