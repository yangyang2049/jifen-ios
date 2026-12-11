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

// MARK: - NewGameDialogView

struct NewGameDialogView: View {
    @Environment(\.dismiss) var dismiss

    var onSelect: ((ActivityType, SourcePage, GameType?) -> Void)?
    var onTimerGameSelected: ((GameType) -> Void)?
    var sourcePage: SourcePage = .home
    /// 计分房间只展示当前平台可协同的项目；nil 表示沿用全量目录。
    var scoreGameTypesOverride: [GameType]? = nil
    /// 计分房间不提供计时项目，隐藏计时 Tab。
    var showsTimerTab: Bool = true
    /// 计分房间宫格顶部的「上次成功开赛项目」全宽横条；nil 表示不显示。
    var recentGameType: GameType? = nil
    var onRecentSelected: ((GameType) -> Void)? = nil

    @State private var selectedTab: NewGameDialogTab = .score
    @State private var searchText = ""
    @State private var scoreScrollPosition = ScrollPosition(edge: .top)
    @State private var timerScrollPosition = ScrollPosition(edge: .top)

    /// 计分 Tab：全部计分项目（英文界面隐藏毽球）
    private var scoreGameTypes: [GameType] { scoreGameTypesOverride ?? GameCatalog.selectableScoreboardGameTypes }
    /// 顶栏已展示最近项目时，宫格中不再重复出现。
    private var gridScoreGameTypes: [GameType] {
        guard let recentGameType else { return scoreGameTypes }
        return scoreGameTypes.filter { $0 != recentGameType }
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

                if let recentGameType, let onRecentSelected {
                    Button {
                        dismiss()
                        onRecentSelected(recentGameType)
                    } label: {
                        HStack(spacing: 12) {
                            AppCatalogIcon(gameType: recentGameType, size: 32)
                            Text(getGameName(type: recentGameType))
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.forward")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .padding(.horizontal, 14)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, Theme.lg)
                    .padding(.bottom, Theme.sm)
                    .accessibilityIdentifier("recent_project_bar")
                }

                GeometryReader { geo in
                    let columns = GameTypeGridLayout.columns(containerWidth: geo.size.width)
                    switch selectedTab {
                    case .score:
                        gameGridScrollView(
                            gameTypes: filtered(gridScoreGameTypes),
                            columns: columns,
                            scrollPosition: $scoreScrollPosition
                        )
                        .id(NewGameDialogTab.score)
                    case .timer:
                        gameGridScrollView(
                            gameTypes: filtered(timerGameTypes),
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
        gameTypes: [GameType],
        columns: [GridItem],
        scrollPosition: Binding<ScrollPosition>
    ) -> some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: GameTypeGridLayout.spacing) {
                ForEach(gameTypes, id: \.self) { gameType in
                    gameItem(gameType: gameType)
                }
            }
            .padding(.horizontal, Theme.lg)
            .padding(.vertical, Theme.md)
        }
        .scrollPosition(scrollPosition)
    }

    private func gameItem(gameType: GameType) -> some View {
        SportOptionView(
            sport: gameType,
            isSelected: false,
            onClickOption: { handleGameItemClick(gameType: gameType) }
        )
        .accessibilityIdentifier("new_game_option_" + gameType.rawValue)
    }

    private func handleGameItemClick(gameType: GameType) {
        if Set(GameCatalog.timerSelectableGameTypes).contains(gameType) {
            onTimerGameSelected?(gameType)
        } else {
            onSelect?(.scoreboard, sourcePage, gameType)
        }
        dismiss()
    }
}
