import SwiftUI
import Combine
import ScoreCore

// MARK: - 协作计分板（复用原生篮球 / 简单计分板）

@MainActor
final class CoScoringActiveBoard: ObservableObject {
    enum Content {
        case basketball(CoScoringBasketballBridge)
        case s1(CoScoringS1Bridge)
        case native(NativeRoomProjectBridge)
    }

    let content: Content
    let projectStartRevision: Int
    private var cancellable: AnyCancellable?

    init(_ content: Content) {
        self.content = content
        projectStartRevision = CoScoringSession.shared.snapshot?.projectStartRevision ?? 0
        let publisher: ObservableObjectPublisher
        switch content {
        case .basketball(let bridge): publisher = bridge.objectWillChange
        case .s1(let bridge): publisher = bridge.objectWillChange
        case .native(let bridge): publisher = bridge.objectWillChange
        }
        cancellable = publisher.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    var pendingCount: Int {
        switch content {
        case .basketball(let bridge): return bridge.pendingCount
        case .s1(let bridge): return bridge.pendingCount
        case .native(let bridge): return bridge.pendingCount
        }
    }

    var statusText: String {
        switch content {
        case .basketball(let bridge): return bridge.statusText
        case .s1(let bridge): return bridge.statusText
        case .native(let bridge): return bridge.statusText
        }
    }

    /// 待确认的本地计分预览（权限/项目变化后保留，等用户核对）。
    var pendingReview: String? {
        switch content {
        case .basketball(let bridge): return bridge.pendingReview
        case .s1(let bridge): return bridge.pendingReview
        case .native(let bridge): return bridge.pendingReview
        }
    }

    /// 恢复的待确认提交遇到他人改动：无法判断是否已生效，必须先核对。
    var recoveryConflict: Bool {
        switch content {
        case .basketball(let bridge): return bridge.recoveryConflict
        case .s1(let bridge): return bridge.recoveryConflict
        case .native(let bridge): return bridge.recoveryConflict
        }
    }

    var hasPendingReview: Bool { recoveryConflict || pendingReview != nil }

    func resolvePending(discard: Bool) {
        switch content {
        case .basketball(let bridge): bridge.resolvePending(discard: discard)
        case .s1(let bridge): bridge.resolvePending(discard: discard)
        case .native(let bridge): bridge.resolvePending(discard: discard)
        }
    }

    func acknowledgeReview() {
        switch content {
        case .basketball(let bridge): bridge.acknowledgeReview()
        case .s1(let bridge): bridge.acknowledgeReview()
        case .native(let bridge): bridge.acknowledgeReview()
        }
    }

    var readOnlyDisplayState: ScoreboardDisplayState? {
        switch content {
        case .basketball(let bridge): return bridge.readOnlyDisplayState
        case .s1(let bridge): return bridge.projectedDisplayState
        case .native(let bridge): return bridge.adapter.display(bridge.projected)
        }
    }

    var isWritable: Bool {
        switch content {
        case .basketball(let bridge): return !bridge.readOnly
        case .s1(let bridge): return !bridge.readOnly
        case .native(let bridge): return !bridge.readOnly
        }
    }

    var isOfflineScoring: Bool {
        switch content {
        case .basketball(let bridge): return bridge.isOfflineScoring
        case .s1, .native: return false
        }
    }

    func startClock() {
        if case .basketball(let bridge) = content { bridge.store.startClock() }
    }

    func stopClock() {
        if case .basketball(let bridge) = content { bridge.store.stopClock() }
    }

    func detach() {
        switch content {
        case .basketball(let bridge): bridge.detach()
        case .s1(let bridge): bridge.detach()
        case .native(let bridge): bridge.detach()
        }
    }
}

/// 计分板内的自绘弹窗需要盖住房间浮层，关闭时由视图树自动恢复。
struct CoScoringControlsHiddenKey: PreferenceKey {
    static var defaultValue: Bool { false }

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

struct CoScoringBoardView: View {
    @ObservedObject var board: CoScoringActiveBoard
    let onExit: () -> Void

    @ObservedObject private var session = CoScoringSession.shared
    @State private var showPanel = false
    private var canShowEntryHint: Bool { session.joinBanner == nil && !showPanel && roomGuide == nil && !board.isOfflineScoring }
    @State private var roomGuide: ScoreboardUsageHintDescriptor?
    @State private var showEntryHint = false
    @State private var showPendingReview = false
    @AppStorage("scoring_room_entry_hint_shown") private var didShowEntryHint = false
    /// 只读协作板返回键沿用首次出现时读取的安全区。
    @State private var stableInsets: UIEdgeInsets = .zero

    @State private var rosterBottom: CGFloat = 0
    @State private var ballRowInset: CGFloat = 0

    @ViewBuilder
    private func roomControls(hidden: Bool) -> some View {
        if !hidden {
            // Keep the room controls in their own layer, outside the native
            // writable board's tap and long-press gesture hierarchy.
            GeometryReader { proxy in
                VStack(alignment: .leading, spacing: 4) {
                    if session.isActive {
                        VStack(alignment: .leading, spacing: 6) {
                            syncEntry
                            if board.hasPendingReview {
                                Button { showPendingReview = true } label: {
                                    Label(NSLocalizedString("co_score_pending_review_title",
                                                             value: "待确认的计分", comment: ""),
                                          systemImage: "exclamationmark.triangle.fill")
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1).minimumScaleFactor(0.7)
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, Theme.Inset.button).frame(height: 36)
                                        .background(Theme.CoScoring.pendingReview, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("co_score_pending_review_entry")
                            }
                            if showEntryHint && canShowEntryHint {
                                Button { showEntryHint = false } label: {
                                    Label(NSLocalizedString("scoring_room_entry_hint", comment: ""), systemImage: "arrow.up")
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1).minimumScaleFactor(0.7)
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, Theme.Inset.button).frame(height: 36)
                                        .background(Color.black.opacity(0.84), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("scoring_room_entry_hint")
                            }
                        }
                        .padding(.trailing, Theme.spacing)
                        .task(id: canShowEntryHint) {
                            showEntryHint = false
                            guard !didShowEntryHint, canShowEntryHint else { return }
                            do {
                                try await Task.sleep(for: .milliseconds(500))
                                guard !Task.isCancelled, !didShowEntryHint else { return }
                                didShowEntryHint = true
                                showEntryHint = true
                                try await Task.sleep(for: .seconds(7))
                                showEntryHint = false
                            } catch { return }
                        }
                    } else {
                        Button(action: onExit) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(.black.opacity(0.55), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("co_score_board_back")
                    }
                    if board.isOfflineScoring {
                        Text(NSLocalizedString(
                            "co_score_offline_local",
                            value: "已断线 · 本机继续计分",
                            comment: ""
                        ))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, Theme.Inset.control)
                        .padding(.vertical, Theme.Inset.compact)
                        .background(Color.black.opacity(0.75), in: Capsule())
                        .accessibilityIdentifier("co_score_offline_local")
                    }
                }
                .padding(.leading, Theme.Inset.block + proxy.safeAreaInsets.leading)
                .padding(.top, max(Theme.Inset.block + proxy.safeAreaInsets.top, rosterBottom + Theme.Inset.small))
            }
        }
    }

    private var resolvedEntryGameType: GameType? {
        if let wire = session.snapshot?.gameType ?? session.room?.gameType {
            if let core = ScoreCore.GameType(rawValue: wire),
               let appType = GameType(scoreCoreGameType: core) {
                return appType
            }
            if let appType = GameType(rawValue: wire) {
                return appType
            }
        }
        switch board.content {
        case .basketball:
            return .basketball
        case .s1(let bridge):
            return GameType(scoreCoreGameType: bridge.gameType)
        case .native(let bridge):
            if let core = ScoreCore.GameType(rawValue: bridge.adapter.gameType),
               let appType = GameType(scoreCoreGameType: core) {
                return appType
            }
            return GameType(rawValue: bridge.adapter.gameType)
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if board.isWritable {
                writableBoard
                    .scoreSizeGroup()
            } else {
                readOnlyBoard
            }
        }
        .environment(\.scoreboardEntryGameType, resolvedEntryGameType)
        .onPreferenceChange(SnookerRosterBottomKey.self) { rosterBottom = $0 }
        .onPreferenceChange(PoolBallRowInsetKey.self) { ballRowInset = $0 }
        .overlayPreferenceValue(CoScoringControlsHiddenKey.self) { hidden in
            roomControls(hidden: hidden)
        }
        .environment(\.isCoScoringBoard, true)
        .environment(\.scoreboardUsageHintPresenter, {
            guard let wire = session.snapshot?.gameType ?? session.room?.gameType,
                  let game = ScoreCore.GameType(rawValue: wire) else { return }
            if game == .nineBall, case .native(let bridge) = board.content,
               let adapter = bridge.adapter as? NativeSpecialtyAdapter,
               let root = adapter.data(bridge.projected), let match = NineBallRoomRules().match(root),
               let guide = ScoreboardUsageHintDescriptor.PoolGuide.nine(
                   version: match.ruleVersion, config: match.config, hasTable: false
               ) {
                roomGuide = .init(poolGuide: guide)
            } else {
                var descriptor = ScoreboardUsageHintDescriptor(gameType: game)
                if game == .pingpong || game == .pingpongDoubles,
                   case .s1(let bridge) = board.content, let state = bridge.rallyStore?.state {
                    descriptor.pingPongServeEveryFive = state.rules.usesFivePointService
                    descriptor.pingPongTarget = state.rules.target(for: state.currentSet)
                }
                roomGuide = descriptor
            }
        })
        .overlay {
            if let roomGuide, session.isActive {
                ScoreboardUsageHintDialog(descriptor: roomGuide, alreadyShown: true) { self.roomGuide = nil }
            } else if showPanel, session.isActive {
                CoScoringBoardPanel(
                    board: board,
                    onClose: { showPanel = false },
                    onEnded: { showPanel = false }
                )
                .transition(.opacity)
                .zIndex(20)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = session.toast {
                ToastView(message: toast)
                    .allowsHitTesting(false)
                    .zIndex(30)
            }
        }
        .onAppear {
            if stableInsets == .zero { stableInsets = Self.windowSafeInsets }
            // 只读协作板也要保留篮球比赛时钟运行（与完整板共用同一 store）。
            board.startClock()
        }
        .onDisappear { board.stopClock() }
        .onChange(of: session.isActive) { _, active in
            if !active { showPanel = false }
        }
        .alert(NSLocalizedString("co_score_pending_review_title", value: "待确认的计分", comment: ""),
               isPresented: $showPendingReview) {
            if board.recoveryConflict {
                Button(NSLocalizedString("co_score_pending_review_discard",
                                          value: "放弃本地待确认", comment: ""), role: .destructive) {
                    board.resolvePending(discard: true)
                }
                Button(NSLocalizedString("cancel", value: "取消", comment: ""), role: .cancel) {}
            } else {
                Button(NSLocalizedString("co_score_pending_review_done",
                                          value: "已核对", comment: "")) {
                    board.acknowledgeReview()
                }
            }
        } message: {
            Text([NSLocalizedString("co_score_pending_review_message",
                                      value: "本机有未确认的计分。请先核对当前比分，再选择是否放弃本地待确认。",
                                      comment: ""),
                       board.pendingReview].compactMap { $0 }.joined(separator: "\n"))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("co_score_board_surface")
    }

    @ViewBuilder
    private var writableBoard: some View {
        switch board.content {
        case .basketball(let bridge):
            BasketballScoreboardView(
                onNavigationBack: onExit,
                collaborative: bridge
            )
        case .native(let bridge):
            if let adapter = bridge.adapter as? TennisRoomProject {
                TennisRoomBoard(bridge: bridge, adapter: adapter, onExit: onExit)
            } else if let adapter = bridge.adapter as? NativeSpecialtyAdapter,
                      let rules = adapter.rules as? NativeRoomCourtRules, !rules.archery {
                NativeRoomRallyBoard(bridge: bridge, adapter: adapter, rules: rules, onExit: onExit)
            } else {
                switch bridge.adapter.gameType {
                case "archery_dual": ArcheryScoreboardView(onNavigationBack: onExit, room: bridge)
                case "boxing": BoxingScoreboardView(onNavigationBack: onExit, room: bridge)
                case "basketball_training": ShotTrainingScoreboardView(onNavigationBack: onExit, room: bridge)
                case "eight_ball": EightBallScoreboardView(onNavigationBack: onExit, room: bridge)
                case "snooker": SnookerScoreboardView(onNavigationBack: onExit, room: bridge)
                case "nine_ball": NineBallChaseScoreboardView(onNavigationBack: onExit, room: bridge)
                case "doudizhu": DoudizhuScoreboardView(onNavigationBack: onExit, room: bridge)
                case "guandan": GuandanScoreboardView(onNavigationBack: onExit, room: bridge)
                case "shengji": ShengjiScoreboardView(onNavigationBack: onExit, room: bridge)
                case "multi_scoreboard", "uno":
                    MultiScoreboardView(gameType: bridge.adapter.gameType == "uno" ? .uno : .multiScoreboard,
                                        onNavigationBack: onExit, room: bridge)
                default: NativeSpecialtyRoomBoard(bridge: bridge, onExit: onExit)
                }
            }
        case .s1(let bridge) where bridge.gameType == .football || bridge.gameType == .football5v5:
            FootballScoreboardView(onNavigationBack: onExit, isFiveAside: bridge.gameType == .football5v5, collaborative: bridge)
        case .s1(let bridge) where bridge.gameType == .simpleScore:
            SimpleScoreboardView(
                onNavigationBack: onExit,
                collaborative: bridge
            )
        case .s1(let bridge) where bridge.gameType == .billiards:
            BilliardsScoreboardView(
                onNavigationBack: onExit,
                collaborative: bridge
            )
        case .s1(let bridge):
            if let store = bridge.rallyStore {
                RallyScoreboardView(leftName: store.state.leftName, rightName: store.state.rightName,
                    gameType: store.gameType, rules: store.state.rules, collaborativeStore: store,
                    onNavigationBack: onExit)
            } else {
                readOnlyBoard
            }
        }
    }

    /// 未授权的协作端：呈现 Android 同款只读比分板，无加分/犯规/计时控件。
    // The ordinary eight-ball reducer has no doubles seats. Prefer the matching
    // controller frame for a read-only guest when it carries a complete roster.
    private var guestDisplay: ScoreboardDisplayState? {
        if case .native(let bridge) = board.content, bridge.adapter.gameType == "eight_ball",
           let snapshot = session.snapshot, snapshot.matchId == bridge.matchID,
           snapshot.projectState == bridge.projected,
           let frame = snapshot.participants?.compactMap({ participant -> ScoreboardDisplayState? in
               guard let raw = participant["metadata"]?["displayState"]?.objectValue else { return nil }
               return DisplayStateWireCodec.decode(raw.mapValues(\.anyValue))
           }).max(by: { $0.updatedAt < $1.updatedAt }),
           PoolDoublesDisplayProjection.read(from: frame) != nil {
            return frame
        }
        return board.readOnlyDisplayState
    }

    private var readOnlyBoard: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            ZStack {
                Theme.CoScoring.background.ignoresSafeArea()
                if let state = guestDisplay {
                    ScoreboardExternalLiveView(state: state, projection: .synchronizedDisplay)
                }
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .lockOrientation(.landscape)
        .keepsScreenAwake(PreferencesManager.shared.keepScoreboardScreenOn)
        .overlay(alignment: .bottomLeading) {
            if session.isActive {
                Button(action: onExit) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(.black.opacity(0.55), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(ScoreboardConstants.backButtonAccessibilityID)
                .modifier(ScoreboardBackButtonAccessibility(isBack: true))
                .padding(.leading, max(Theme.padding, stableInsets.left))
                .padding(.bottom, max(Theme.padding, stableInsets.bottom, ballRowInset))
            }
        }
        .accessibilityIdentifier("co_score_board_read_only")
    }

    private var syncEntry: some View {
        Button {
            showPanel = true
        } label: {
            RoomSyncRadioIcon()
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .frame(width: 48, height: 48)
                .background(Theme.CoScoring.syncEntry, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("co_score_board_sync_entry")
        .accessibilityLabel(NSLocalizedString("co_score_board_status", value: "房间状态", comment: ""))
        .accessibilityValue(board.statusText)
    }

    static var windowSafeInsets: UIEdgeInsets {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        return scene?.windows.first(where: { $0.isKeyWindow })?.safeAreaInsets ?? .zero
    }
}
