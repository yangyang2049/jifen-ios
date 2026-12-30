import SwiftUI

// MARK: - New Game Dialog Tab (对齐鸿蒙：计分 / 计时 两个 Tab)

private enum NewGameDialogTab: String, CaseIterable {
    case score = "score"
    case timer = "timer"

    var title: String {
        switch self {
        case .score: return NSLocalizedString("scoreboard_title", comment: "计分")
        case .timer: return NSLocalizedString("tab_timer", comment: "计时")
        }
    }
}

private enum NewGameGridEntry: Hashable {
    case game(GameType)
    case mahjong(MahjongEntry)

    var accessibilityID: String {
        switch self {
        case .game(let gameType):
            return "new_game_option_" + gameType.rawValue
        case .mahjong(let entry):
            return "new_game_option_mahjong_" + entry.id
        }
    }

    func matches(query: String) -> Bool {
        switch self {
        case .game(let gameType):
            return gameType.displayName.localizedCaseInsensitiveContains(query)
        case .mahjong(let entry):
            return entry.title.localizedCaseInsensitiveContains(query)
                || GameType.mahjong.displayName.localizedCaseInsensitiveContains(query)
        }
    }
}

// MARK: - NewGameDialogView

struct NewGameDialogView: View {
    @Environment(\.dismiss) var dismiss

    var onSelect: ((ActivityType, SourcePage, GameType?) -> Void)?
    var onTimerGameSelected: ((GameType) -> Void)?
    var onMahjongSelected: ((MahjongEntry) -> Void)? = nil
    var sourcePage: SourcePage = .home
    /// 计分房间只展示当前平台可协同的项目；nil 表示沿用全量目录。
    var scoreGameTypesOverride: [GameType]? = nil
    /// 计分房间不提供计时项目，隐藏计时 Tab。
    var showsTimerTab: Bool = true
    /// 计分房间在目录顶部展示最近成功开赛的项目。
    var recentGameTypes: [GameType] = []

    @State private var selectedTab: NewGameDialogTab = .score
    @State private var searchText = ""
    @State private var scoreScrollPosition = ScrollPosition(edge: .top)
    @State private var timerScrollPosition = ScrollPosition(edge: .top)

    /// 计分 Tab：全部计分项目
    private var scoreGameTypes: [GameType] { scoreGameTypesOverride ?? GameCatalog.selectableScoreboardGameTypes }
    /// 顶栏已展示最近项目时，宫格中不再重复出现。
    private var gridScoreEntries: [NewGameGridEntry] {
        let base = scoreGameTypes.filter { !recentGameTypes.contains($0) }
        guard scoreGameTypesOverride == nil else {
            return base.map(NewGameGridEntry.game)
        }
        return base.flatMap { gameType -> [NewGameGridEntry] in
            if gameType == .mahjong {
                return MahjongEntry.allCases.map(NewGameGridEntry.mahjong)
            }
            return [.game(gameType)]
        }
    }
    private var timerGameTypes: [GameType] {
        showsTimerTab ? Self.allTimerGameTypes : []
    }
    /// 计时 Tab：可选计时项目（不含秒表）
    private static let allTimerGameTypes: [GameType] = GameCatalog.timerSelectableGameTypes.filter { $0 != .stopwatch }

    /// 与首页「新比赛」共用同一搜索：按当前语言的显示名过滤，空搜索返回全部分类。
    private func filtered(_ types: [GameType]) -> [GameType] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return types }
        return types.filter { $0.displayName.localizedCaseInsensitiveContains(query) }
    }

    private func filteredEntries(_ entries: [NewGameGridEntry]) -> [NewGameGridEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return entries }
        return entries.filter { $0.matches(query: query) }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                if showsTimerTab {
                    Picker("", selection: $selectedTab) {
                        ForEach(NewGameDialogTab.allCases, id: \.self) { tab in
                            Text(tab.title).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, Theme.lg)
                    .padding(.top, Theme.sm)
                    .padding(.bottom, Theme.md)
                }

                GeometryReader { geo in
                    let columns = GameTypeGridLayout.columns(containerWidth: geo.size.width)
                    switch selectedTab {
                    case .score:
                        gameGridScrollView(
                            entries: filteredEntries(gridScoreEntries),
                            recent: filtered(recentGameTypes),
                            columns: columns,
                            scrollPosition: $scoreScrollPosition
                        )
                        .id(NewGameDialogTab.score)
                    case .timer:
                        gameGridScrollView(
                            entries: filtered(timerGameTypes).map(NewGameGridEntry.game),
                            columns: columns,
                            scrollPosition: $timerScrollPosition
                        )
                        .id(NewGameDialogTab.timer)
                    }
                }
                .searchable(
                    text: $searchText,
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: Text(NSLocalizedString("search_projects", value: "搜索项目", comment: ""))
                )
            }
            .background(Theme.dialogSurfaceBackground)
            .navigationTitle(NSLocalizedString("dialog_new_game_title", comment: "New Game"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    ModalCloseButton { dismiss() }
                }
            }
        }
        .accessibilityIdentifier("new_game_dialog")
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func gameGridScrollView(
        entries: [NewGameGridEntry],
        recent: [GameType] = [],
        columns: [GridItem],
        scrollPosition: Binding<ScrollPosition>
    ) -> some View {
        ScrollView {
            VStack(spacing: Theme.sm) {
                ForEach(recent, id: \.self) { game in
                    Button { handleGameItemClick(gameType: game) } label: {
                        HStack(spacing: Theme.spacing) {
                            AppCatalogIcon(gameType: game, size: SetupTokens.accessory)
                            Text(getGameName(type: game))
                                .font(SetupTokens.disclosure)
                                .foregroundStyle(Theme.textPrimary)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.forward")
                                .font(SetupTokens.detailEmphasis)
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .padding(.horizontal, SetupTokens.fieldInset)
                        .frame(minHeight: SetupDialogHeaderMetrics.height)
                        .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: SetupTokens.featureRadius))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(game == recentGameTypes.first ? "recent_project_bar" : "recent_project_" + game.rawValue)
                }
                LazyVGrid(columns: columns, spacing: GameTypeGridLayout.spacing) {
                    ForEach(entries, id: \.self) { entry in
                        gridEntryItem(entry)
                    }
                }
            }
            .padding(.horizontal, Theme.lg)
            .padding(.vertical, Theme.md)
        }
        .scrollPosition(scrollPosition)
    }

    @ViewBuilder
    private func gridEntryItem(_ entry: NewGameGridEntry) -> some View {
        switch entry {
        case .game(let gameType):
            SportOptionView(
                sport: gameType,
                isSelected: false,
                onClickOption: { handleGameItemClick(gameType: gameType) }
            )
            .accessibilityIdentifier(entry.accessibilityID)
        case .mahjong(let mahjongEntry):
            SportOptionView(
                sport: .mahjong,
                isSelected: false,
                titleOverride: mahjongEntry.title,
                onClickOption: { handleMahjongItemClick(mahjongEntry) }
            )
            .accessibilityIdentifier(entry.accessibilityID)
        }
    }

    private func handleMahjongItemClick(_ entry: MahjongEntry) {
        if let onMahjongSelected {
            onMahjongSelected(entry)
        } else {
            onSelect?(.scoreboard, sourcePage, .mahjong)
        }
        dismiss()
    }

    private func handleGameItemClick(gameType: GameType) {
        if Set(GameCatalog.timerSelectableGameTypes).contains(gameType) {
            onTimerGameSelected?(gameType)
        } else if gameType == .mahjong, let onMahjongSelected {
            onMahjongSelected(.normal)
        } else {
            onSelect?(.scoreboard, sourcePage, gameType)
        }
        dismiss()
    }
}
