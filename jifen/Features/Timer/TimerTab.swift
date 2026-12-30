//
//  TimerTab.swift
//  jifen
//
//  计时 Tab：围棋/象棋/国际象棋/魔方/秒表/超时等入口。
//

import SwiftUI

struct TimerTab: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.usesExpandedPhoneLayout) private var expandedPhone
    @Environment(\.scenePhase) private var scenePhase
    @Binding var pendingTimerGameType: GameType?
    @State private var selectedDestination: TimerDestination?
    @State private var pendingDualTimerDest: TimerDestination?
    @State private var queuedDualTimerDest: TimerDestination?
    @State private var goTimerConfig = BoardTimerConfig.default(for: .go)
    @State private var xiangqiTimerConfig = BoardTimerConfig.default(for: .xiangqi)
    @State private var chessTimerConfig = BoardTimerConfig.default(for: .chess)
    @State private var checkersTimerConfig = BoardTimerConfig.default(for: .checkers)
    @State private var stopwatchState = TimerToolStateStore.loadStopwatch()

    init(pendingTimerGameType: Binding<GameType?> = .constant(nil)) {
        _pendingTimerGameType = pendingTimerGameType
    }

    private static let dualTimerDestinations: Set<TimerDestination> = Set(GameCatalog.timerAllItems.filter { $0.requiresDualSetup })

    var body: some View {
        NavigationStack {
            let usesExpandedLayout = horizontalSizeClass == .regular
            let horizontalInset = expandedPhone ? Theme.expandedPhonePageInset : Theme.pageHorizontalInset(for: horizontalSizeClass)

            GeometryReader { proxy in
                let availableWidth = max(
                    0,
                    min(proxy.size.width - horizontalInset * 2, expandedPhone ? Theme.expandedPhoneContentMaxWidth : (usesExpandedLayout ? 1080 : .infinity))
                )

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                        timerSectionGroup(
                            title: NSLocalizedString("timer_section_board_games", value: "棋类", comment: ""),
                            items: GameCatalog.timerBoardGameItems,
                            availableWidth: availableWidth,
                            usesExpandedLayout: usesExpandedLayout
                        )
                        timerSectionGroup(
                            title: NSLocalizedString("timer_section_other", value: "其他", comment: ""),
                            items: GameCatalog.timerOtherItems,
                            availableWidth: availableWidth,
                            usesExpandedLayout: usesExpandedLayout
                        )
                    }
                    .frame(maxWidth: expandedPhone ? Theme.expandedPhoneContentMaxWidth : (usesExpandedLayout ? 1080 : .infinity))
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, horizontalInset)
                    .padding(.top, usesExpandedLayout ? Theme.lg : Theme.md)
                    .padding(.bottom, Theme.tabContentBottomPadding)
                }
                .background(Theme.backgroundColor)
            }
            .navigationTitle(NSLocalizedString("tab_timer", value: "计时", comment: "Timer tab"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $selectedDestination) { dest in
                timerDestinationView(dest)
                    .appAnalyticsScreen(AnalyticsScreen.timer(for: dest))
                    .toolbar(.hidden, for: .tabBar)
            }
            .onChange(of: CountdownReminderRoute.shared.openTimer, initial: true) { _, open in
                guard open else { return }
                CountdownReminderRoute.shared.openTimer = false
                selectedDestination = .timeout
            }
            .onChange(of: pendingTimerGameType) { _, newValue in
                guard let g = newValue else { return }
                if let d = GameCatalog.timerDestination(for: g) {
                    AppAnalytics.trackContentSelection(
                        contentType: "timer",
                        itemID: g.analyticsIdentifier,
                        entryPoint: .homeNewGame
                    )
                    if Self.dualTimerDestinations.contains(d) {
                        pendingDualTimerDest = d
                    } else {
                        selectedDestination = d
                    }
                    pendingTimerGameType = nil
                }
            }
            .onAppear(perform: refreshStopwatchState)
            .onChange(of: scenePhase) { _, newValue in
                guard newValue == .active else { return }
                refreshStopwatchState()
            }
            .onChange(of: selectedDestination) { oldValue, newValue in
                guard oldValue == .stopwatch, newValue == nil else { return }
                refreshStopwatchState()
            }
            .onChange(of: pendingDualTimerDest) { _, newValue in
                guard newValue == nil, let queued = queuedDualTimerDest else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    guard pendingDualTimerDest == nil else { return }
                    selectedDestination = queued
                    queuedDualTimerDest = nil
                }
            }
            .sheet(item: $pendingDualTimerDest) { dest in
                DualTimerSetupView(
                    gameType: gameType(for: dest),
                    emoji: dest.emoji,
                    initialConfig: config(for: dest),
                    onConfirm: { updatedConfig in
                        AppAnalytics.trackTimerAction("setup_confirm", gameType: updatedConfig.gameType.analyticsIdentifier, parameters: [
                            .presetType: .string(updatedConfig.timeMode.rawValue),
                            .durationMS: .int(Int(updatedConfig.totalMainSeconds * 1_000)),
                        ])
                        saveConfig(updatedConfig, for: dest)
                        queuedDualTimerDest = dest
                        pendingDualTimerDest = nil
                    },
                    onCancel: {
                        queuedDualTimerDest = nil
                        pendingDualTimerDest = nil
                    }
                )
                .presentationDetents([.height(560), .large])
                .presentationDragIndicator(.visible)
            }
        }
        .tint(Theme.accentColor)
    }

    private func timerSectionGroup(
        title: String,
        items: [TimerDestination],
        availableWidth: CGFloat,
        usesExpandedLayout: Bool
    ) -> some View {
        let columnCount = Theme.catalogColumnCount(availableWidth: availableWidth, usesExpandedLayout: usesExpandedLayout)
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: Theme.gridSpacing),
            count: columnCount
        )

        return VStack(alignment: .leading, spacing: Theme.sectionContentSpacing) {
            SectionTitleView(title: title)

            LazyVGrid(columns: columns, spacing: Theme.gridSpacing) {
                ForEach(items, id: \.self) { dest in
                    Button {
                        VibrationManager.shared.vibrateLight()
                        AppAnalytics.trackContentSelection(
                            contentType: "timer",
                            itemID: dest.rawValue,
                            entryPoint: .timerTab
                        )
                        if Self.dualTimerDestinations.contains(dest) {
                            pendingDualTimerDest = dest
                        } else {
                            selectedDestination = dest
                        }
                    } label: {
                        VStack(spacing: 10) {
                            // 仅放大图案，保留原有占位，避免改变格子尺寸和标题位置。
                            AppCatalogIcon(timer: dest, size: 44, artworkSize: 56)
                            Text(dest.title)
                                .font(.system(size: Theme.fontBody2))
                                .foregroundColor(Theme.textPrimary)
                                .gridCardTitleStyle()
                            if dest == .stopwatch, stopwatchState.phase != .idle {
                                stopwatchSummary
                            }
                        }
                        .padding(.horizontal, 6)
                        // 图标加高 4pt 后纵向 padding 各收 2pt，卡片总高与网格节奏保持不变
                        .padding(.vertical, Theme.cardPadding - 2)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 92)
                        .background(Theme.appCardBackground)
                        .cornerRadius(Theme.cornerRadius)
                    }
                    .buttonStyle(PlainButtonStyle())
                    .accessibilityIdentifier("timer_dest_\(dest.rawValue)")
                    .accessibilityLabel(dest.title)
                }
            }
        }
    }

    private var stopwatchSummary: some View {
        TimelineView(.animation(minimumInterval: 1.0, paused: stopwatchState.phase != .running)) { context in
            HStack(spacing: 5) {
                Circle()
                    .fill(stopwatchState.phase == .running ? Theme.accentColor : Theme.textSecondary)
                    .frame(width: 6, height: 6)
                Text(StopwatchSummaryFormatter.elapsed(stopwatchState.elapsedMilliseconds(at: context.date)))
                    .font(.system(size: Theme.fontCaption, weight: .medium, design: .monospaced))
                Text(NSLocalizedString(
                    stopwatchState.phase == .running ? "timer_status_running" : "timer_status_paused",
                    value: stopwatchState.phase == .running ? "运行中" : "已暂停",
                    comment: "Stopwatch status on timer tab"
                ))
                    .font(.system(size: Theme.fontCaption))
            }
            .foregroundStyle(Theme.textSecondary)
        }
    }

    private func refreshStopwatchState() {
        stopwatchState = TimerToolStateStore.loadStopwatch()
    }

    @ViewBuilder
    private func timerDestinationView(_ dest: TimerDestination) -> some View {
        switch dest {
        case .stopwatch:
            StopwatchView()
        case .go:
            DualPlayerTimerView(gameType: .go, config: goTimerConfig)
        case .xiangqi:
            DualPlayerTimerView(gameType: .xiangqi, config: xiangqiTimerConfig)
        case .chess:
            DualPlayerTimerView(gameType: .chess, config: chessTimerConfig)
        case .checkers:
            DualPlayerTimerView(gameType: .checkers, config: checkersTimerConfig)
        case .cube:
            CubeTimerView()
        case .timeout:
            TimeoutCountdownView()
        }
    }

    private func gameType(for dest: TimerDestination) -> GameType {
        switch dest {
        case .go:
            return .go
        case .xiangqi:
            return .xiangqi
        case .chess:
            return .chess
        case .checkers:
            return .checkers
        default:
            return .stopwatch
        }
    }

    private func config(for dest: TimerDestination) -> BoardTimerConfig {
        switch dest {
        case .go:
            return goTimerConfig
        case .xiangqi:
            return xiangqiTimerConfig
        case .chess:
            return chessTimerConfig
        case .checkers:
            return checkersTimerConfig
        default:
            return BoardTimerConfig.default(for: .go)
        }
    }

    private func saveConfig(_ config: BoardTimerConfig, for dest: TimerDestination) {
        switch dest {
        case .go:
            goTimerConfig = config
        case .xiangqi:
            xiangqiTimerConfig = config
        case .chess:
            chessTimerConfig = config
        case .checkers:
            checkersTimerConfig = config
        default:
            break
        }
    }
}

#Preview {
    TimerTab()
}
