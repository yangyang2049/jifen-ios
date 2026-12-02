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

    @State private var selectedTab: NewGameDialogTab = .score
    @State private var scoreScrollPosition = ScrollPosition(edge: .top)
    @State private var timerScrollPosition = ScrollPosition(edge: .top)

    /// 计分 Tab：全部计分项目（英文界面隐藏毽球/气排球）
    private static var scoreGameTypes: [GameType] { GameCatalog.selectableScoreboardGameTypes }
    /// 计时 Tab：可选计时项目（不含秒表）
    private static let timerGameTypes: [GameType] = GameCatalog.timerSelectableGameTypes.filter { $0 != .stopwatch }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Picker("", selection: $selectedTab) {
                    ForEach(NewGameDialogTab.allCases, id: \.self) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, Theme.lg)
                .padding(.top, Theme.sm)
                .padding(.bottom, Theme.md)

                GeometryReader { geo in
                    let columns = GameTypeGridLayout.columns(containerWidth: geo.size.width)
                    switch selectedTab {
                    case .score:
                        gameGridScrollView(
                            gameTypes: Self.scoreGameTypes,
                            columns: columns,
                            scrollPosition: $scoreScrollPosition
                        )
                        .id(NewGameDialogTab.score)
                    case .timer:
                        gameGridScrollView(
                            gameTypes: Self.timerGameTypes,
                            columns: columns,
                            scrollPosition: $timerScrollPosition
                        )
                        .id(NewGameDialogTab.timer)
                    }
                }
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
