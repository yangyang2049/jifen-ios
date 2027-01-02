import Combine
import PersistenceCore
import RecordCore
import ScoreCore
import SwiftUI

/// 黑八「抓兔子」计分板（3/4/5 人本机独立玩法，对齐鸿蒙 `PoolRabbitScoreboard.ets`）。
struct PoolRabbitScoreboardView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isSceneCaptured) private var captured
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.scoreboardEntryPresentation) private var entryPresentation

    let initialSetup: SportsSetupResult?
    var initialResumeSessionId: String? = nil
    var onSetupConsumed: (() -> Void)?
    var onNavigationBack: (() -> Void)?

    private enum Panel: Equatable {
        case none, draw, pot, foul, log, menu, result, endMatch, edit, help
    }

    @State private var state: RabbitState
    @State private var startedAt: Date
    @State private var panel: Panel = .none
    @State private var logReturnsToResult = false
    @State private var needsOpenerPick: Bool
    @State private var selectedBalls: [Int] = []
    @State private var foulReason: RabbitFoulReason = .none
    @State private var foulBalls: [Int] = []
    @State private var foulBallsExpanded = false

    // Claim flow (dark mode)
    @State private var claimStep: String = "handoff" // "handoff" | "hand"
    @State private var claimInput: [Int] = []
    @State private var claimError = false

    // Private hand viewer
    @State private var viewerSeat: Int = -1
    @State private var viewerStage: String = "key"
    @State private var keyWrongCount = 0
    @State private var keyCooldownSec = 0
    @State private var cooldownTask: Task<Void, Never>?

    // Privacy cover on background
    @State private var privacyCovered = false
    @State private var savedEarly = false

    // Callout banner & error alert
    @State private var calloutTitle = ""
    @State private var calloutDetail = ""
    @State private var calloutVisible = false
    @State private var calloutTask: Task<Void, Never>?
    @State private var showPersistenceError = false
    @State private var leavingSession = false

    init(
        initialSetup: SportsSetupResult? = nil,
        initialResumeSessionId: String? = nil,
        restore: ManualGameRestore? = nil,
        onSetupConsumed: (() -> Void)? = nil,
        onNavigationBack: (() -> Void)? = nil
    ) {
        self.initialSetup = initialSetup
        self.initialResumeSessionId = initialResumeSessionId
        self.onSetupConsumed = onSetupConsumed
        self.onNavigationBack = onNavigationBack

        if case let .rabbit(saved, restoredState) = restore ?? ManualGameRestore.load(.eightBall, id: initialResumeSessionId) {
            _state = State(initialValue: restoredState)
            _startedAt = State(initialValue: saved.startTime)
            _needsOpenerPick = State(initialValue: false)
            _panel = State(initialValue: restoredState.finished ? .result : .none)
        } else {
            let config = initialSetup?.rabbitConfig ?? PoolRabbit.defaultConfig()
            let rawNames = initialSetup?.rabbitPlayerNames ?? []
            let resolvedNames = PoolRabbitRecordSupport.resolveNames(rawNames, count: config.playerCount)
            let now = Date()
            let id = ScoreboardRecordIdentity.next(prefix: "rabbit")
            let initial = PoolRabbit.createMatch(
                id: id,
                now: Int64(now.timeIntervalSince1970 * 1000),
                names: resolvedNames,
                config: config
            )
            _state = State(initialValue: initial)
            _startedAt = State(initialValue: now)
            _needsOpenerPick = State(initialValue: true)
            _panel = State(initialValue: .none)
        }
    }

    // MARK: - Derived state

    private var isDark: Bool { state.config.viewMode == .dark }
    private var claimSeat: Int? {
        guard isDark, !state.finished else { return nil }
        return state.claimed.firstIndex(of: false)
    }
    private var isClaiming: Bool { claimSeat != nil && panel != .result }
    private var privatePanelOpen: Bool {
        isDark && ((isClaiming && claimStep == "hand") || viewerSeat >= 0)
    }

    /// 入口统一先展示首次使用说明，关闭后才放行开局抽签弹窗。
    private var entryOpeningPopupsAllowed: Bool { entryPresentation?.openingPopupsAllowed ?? true }

    private func coverPrivatePanel() {
        guard privatePanelOpen else { return }
        privacyCovered = true
        viewerSeat = -1
        viewerStage = "key"
        claimStep = "handoff"
        claimInput = []
        claimError = false
    }

    // MARK: - Body

    var body: some View {
        ZStack {
            PoolRabbitPalette.boardBackground.ignoresSafeArea()

            if isClaiming, let seat = claimSeat {
                claimOverlay(seat: seat)
            } else {
                scoreboardSurface
            }

            if entryOpeningPopupsAllowed, panel == .draw {
                NineBallOpeningBreakerDialog(
                    names: (0..<state.config.playerCount).map { PoolRabbitEventFormatter.seatName(state.names, seat: $0) },
                    breaker: state.opener,
                    showTeams: false,
                    onCancel: {
                        needsOpenerPick = false
                        panel = .none
                    },
                    choose: { seat in
                        applyOpener(seat)
                    }
                )
            }

            if panel == .pot {
                PoolRabbitShotPanel(
                    state: state,
                    selected: $selectedBalls,
                    onCancel: { selectedBalls = []; panel = .none },
                    onConfirm: confirmPot
                )
            }

            if panel == .foul {
                PoolRabbitFoulPanel(
                    state: state,
                    foulReason: $foulReason,
                    foulBalls: $foulBalls,
                    foulBallsExpanded: $foulBallsExpanded,
                    onCancel: { closeFoulPanel() },
                    onConfirm: confirmFoul
                )
            }

            if panel == .log {
                BilliardsDimmedOverlay(opacity: 0.48) {
                    PoolRabbitLogPanel(state: state) {
                        panel = logReturnsToResult ? .result : .none
                        logReturnsToResult = false
                    }
                }
            }

            if panel == .result {
                PoolRabbitResultPanel(
                    state: state,
                    savedEarly: savedEarly,
                    onLog: {
                        logReturnsToResult = true
                        panel = .log
                    },
                    onWithdraw: doUndo,
                    onNextRack: doNextRack,
                    onRematch: doRematch,
                    onExit: exitScoreboard
                )
            }

            if panel == .menu {
                MenuDialog(
                    isVisible: true,
                    onClose: { if panel == .menu { panel = .none } },
                    onMenuItemClick: handleMenu(action:),
                    items: menuItems()
                )
            }

            if panel == .endMatch {
                MatchEndDialog(
                    kind: .target,
                    hasProgress: PoolRabbit.hasProgress(state),
                    onChoice: handleEndOptions,
                    onClose: { panel = .none }
                )
            }

            if panel == .edit {
                PoolRabbitEditNamesPopup(
                    names: state.names,
                    onCancel: { panel = .none },
                    onSave: { updated in
                        applyNames(updated)
                        panel = .none
                    }
                )
            }

            if panel == .help {
                BilliardsPopupBackdrop(onTapOutside: { panel = .none }, maxWidth: 420, scrollable: true, surfaceColor: PoolRabbitPalette.surface) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(rabbitText("rotation_help", "Help"))
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                        Text(rabbitText("rabbit_help_extra", "Pot your own target balls first. In private mode, tap your card row and enter your smallest 3 balls in any order to view your remaining balls."))
                            .font(.system(size: 13))
                            .foregroundStyle(PoolRabbitPalette.light)
                    }
                } actions: {
                    BilliardsPopupButton(label: rabbitText("back", "Back"), id: "rabbit_help_back") {
                        panel = .none
                    }
                }
            }

            if viewerSeat >= 0 {
                PoolRabbitHandViewer(
                    state: $state,
                    seat: viewerSeat,
                    stage: $viewerStage,
                    keyWrongCount: $keyWrongCount,
                    keyCooldownSec: $keyCooldownSec,
                    onStartCooldown: startKeyCooldown,
                    onApplyReset: { updated in
                        state = updated
                        persistRecord()
                    },
                    onClose: {
                        viewerSeat = -1
                        viewerStage = "key"
                    }
                )
            }

            if calloutVisible && !calloutTitle.isEmpty {
                VStack(spacing: 3) {
                    Text(calloutTitle)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                    if !calloutDetail.isEmpty {
                        Text(calloutDetail)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.85))
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, Theme.padding).padding(.vertical, Theme.Inset.control)
                .background(Color.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.top, Theme.spacing)
                .frame(maxHeight: .infinity, alignment: .top)
                .allowsHitTesting(false)
            }

            if privacyCovered || (captured && privatePanelOpen) {
                ZStack {
                    PoolRabbitPalette.boardBackground.ignoresSafeArea()
                    VStack(spacing: 14) {
                        Image(systemName: "eye.slash.fill")
                            .font(.system(size: 36))
                            .foregroundStyle(.white.opacity(0.75))
                        Text(rabbitText("rabbit_privacy_cover_title", "Cards hidden for privacy"))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(rabbitText("rabbit_privacy_cover_tap", "Tap anywhere to continue"))
                            .font(.system(size: 13))
                            .foregroundStyle(PoolRabbitPalette.light)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if captured { coverPrivatePanel() }
                    privacyCovered = false
                    VibrationManager.shared.vibrateLight()
                }
            }
        }
        .modifier(ScoreboardEntrySurface(orientation: nil))
        .statusBarHidden()
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { _ in
            coverPrivatePanel()
        }
        .onChange(of: captured) { _, active in
            if active { coverPrivatePanel() }
        }
        .preferredColorScheme(.dark)
        .keepsScreenAwake(PreferencesManager.shared.keepScoreboardScreenOn)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .alert(
            rabbitText("common_places_save_failed", "Save failed"),
            isPresented: $showPersistenceError
        ) {
            Button(rabbitText("common_ok", "OK"), role: .cancel) {}
        }
        .onAppear {
            onSetupConsumed?()
            if !isClaiming && needsOpenerPick && panel == .none && state.events.isEmpty && !state.finished {
                panel = .draw
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { coverPrivatePanel() }
        }
        .onDisappear {
            calloutTask?.cancel()
            cooldownTask?.cancel()
        }
    }

    // MARK: - Main Scoreboard Surface

    private var scoreboardSurface: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > proxy.size.height
            let stacked = !wide && proxy.size.width < 620
            let count = state.config.playerCount
            ZStack(alignment: .bottom) {
                Group {
                    if wide {
                        HStack(spacing: 0) {
                            ForEach(0..<count, id: \.self) { seat in
                                seatBlock(seat: seat, count: count, columnWidth: proxy.size.width / CGFloat(count))
                            }
                        }
                    } else {
                        VStack(spacing: 0) {
                            ForEach(0..<count, id: \.self) { seat in
                                seatBlock(seat: seat, count: count, stacked: stacked)
                            }
                        }
                    }
                }
                .padding(.bottom, stacked ? 120 : 0)
                .gesture(
                    DragGesture(minimumDistance: 50).onEnded { value in
                        if value.translation.width < -50 && abs(value.translation.width) > abs(value.translation.height) * 1.4 {
                            if panel == .none && viewerSeat < 0 && PoolRabbit.canUndo(state) {
                                doUndo()
                            }
                        }
                    }
                )

                if !state.neutral.isEmpty {
                    neutralBallsBar
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, Theme.Inset.small)
                }

                floatingToolbar(stacked: stacked)
                    .scoreboardEntryControls(opening: needsOpenerPick || panel == .draw, reservesSpace: true)
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
    }

    private func seatBlock(seat: Int, count: Int, columnWidth: CGFloat? = nil, stacked: Bool = false) -> some View {
        let wide = columnWidth != nil
        let isTurn = !state.finished && state.turn == seat
        let score = state.pts.indices.contains(seat) ? state.pts[seat] : 0
        let hasFree = state.freeBall.indices.contains(seat) && state.freeBall[seat]
        let hasSkip = state.skipNext.indices.contains(seat) && state.skipNext[seat] > 0

        return Group {
            if wide || count == 3 {
                VStack(spacing: wide ? 10 : 6) {
                    seatHeader(seat: seat, isTurn: isTurn, hasFree: hasFree, hasSkip: hasSkip)
                    Text("\(score)")
                        .font(.system(size: wide ? 68 : 60, weight: .bold))
                        .sharedScoreSize(wide ? 68 : 60)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .accessibilityIdentifier("rabbit_score_\(seat)")
                    handRow(seat: seat, columnWidth: columnWidth)
                }
                .padding(.horizontal, Theme.Inset.control)
                .padding(.vertical, Theme.spacing)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        seatHeader(seat: seat, isTurn: isTurn, hasFree: hasFree, hasSkip: hasSkip)
                        handRow(seat: seat)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(score)")
                        .font(.system(size: 54, weight: .bold))
                        .sharedScoreSize(54)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .frame(minWidth: 68, alignment: .trailing)
                        .accessibilityIdentifier("rabbit_score_\(seat)")
                }
                .padding(.horizontal, Theme.Inset.large)
                .padding(.vertical, Theme.sm)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.bottom, !stacked && (wide || seat == count - 1) ? Theme.Inset.rabbitControls : 0)
        .padding(.top, !state.neutral.isEmpty && (wide || seat == 0) ? Theme.Inset.neutralBalls : 0)
        .background(PoolRabbitPalette.seat(seat))
        .contentShape(Rectangle())
        .onTapGesture {
            if isTurn && panel == .none && viewerSeat < 0 && !state.finished {
                openPot()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rabbit_seat_\(seat)")
    }

    private func seatHeader(seat: Int, isTurn: Bool, hasFree: Bool, hasSkip: Bool) -> some View {
        HStack(spacing: 6) {
            if isTurn {
                Image("ic_snooker_cue")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .accessibilityIdentifier("rabbit_cue_\(seat)")
            }
            Text(PoolRabbitEventFormatter.seatName(state.names, seat: seat))
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if hasFree {
                Text(rabbitText("rabbit_status_free_ball", "Ball in hand"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, Theme.Inset.small).padding(.vertical, Theme.Inset.tight)
                    .background(PoolRabbitPalette.accent, in: Capsule())
            }
            if hasSkip {
                Text(rabbitText("rabbit_status_skip", "Skip"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, Theme.Inset.small).padding(.vertical, Theme.Inset.tight)
                    .background(Color.black.opacity(0.32), in: Capsule())
            }
        }
    }

    @ViewBuilder
    private func handRow(seat: Int, columnWidth: CGFloat? = nil) -> some View {
        let hand = state.hands.indices.contains(seat) ? state.hands[seat] : []
        let remaining = state.left.indices.contains(seat) ? state.left[seat] : []
        let ballCount = CGFloat(max(1, hand.count))
        let gap = (columnWidth ?? .infinity) < 120 ? Theme.Inset.mini : Theme.Inset.compact
        // 横屏每人一列，暗牌还要给查看按钮留出空间。
        let diameter = columnWidth.map { width in
            let available = width - 2 * Theme.Inset.control - (isDark ? 18 + gap : 0)
            return min(34, max(1, (available - (ballCount - 1) * gap) / ballCount))
        } ?? 34

        if isDark {
            let revealed = PoolRabbit.revealedCards(state, seat: seat)
            let canView = !remaining.isEmpty && !state.finished
            Button {
                if canView && panel == .none {
                    viewerSeat = seat
                    viewerStage = "key"
                }
            } label: {
                HStack(spacing: gap) {
                    ForEach(revealed, id: \.self) { ball in
                        ThreePoolNumberBall(value: -ball, diameter: diameter, prefix: "rabbit_hand_ball")
                            .allowsHitTesting(false)
                    }
                    ForEach(0..<remaining.count, id: \.self) { _ in
                        Text("?")
                            .font(.system(size: diameter * 0.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: diameter, height: diameter)
                            .background(.white.opacity(0.24), in: Circle())
                    }
                    if canView {
                        Image(systemName: "eye.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(width: 18)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canView)
            .accessibilityIdentifier("rabbit_hand_\(seat)")
        } else {
            HStack(spacing: gap) {
                ForEach(hand, id: \.self) { ball in
                    ThreePoolNumberBall(
                        value: remaining.contains(ball) ? ball : -ball,
                        diameter: diameter,
                        prefix: "rabbit_hand_ball"
                    )
                    .allowsHitTesting(false)
                }
            }
            .accessibilityIdentifier("rabbit_hand_\(seat)")
        }
    }

    private var neutralBallsBar: some View {
        HStack(spacing: 6) {
            Text(rabbitText("rabbit_neutral_badge", "Neutral"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
            ForEach(state.neutral, id: \.self) { ball in
                ThreePoolNumberBall(value: ball, diameter: 20, prefix: "rabbit_neutral")
            }
        }
        .padding(.horizontal, Theme.Inset.control).padding(.vertical, Theme.Inset.compact)
        .background(Color.black.opacity(0.62), in: Capsule())
        .allowsHitTesting(false)
    }

    private func floatingToolbar(stacked: Bool) -> some View {
        VStack(spacing: 0) {
            if stacked {
                railActions.frame(height: 48)
            }
            HStack(spacing: 10) {
                circleButton(systemImage: "arrow.left", label: rabbitText("back", "Back"), id: "rabbit_back_button") {
                    handleBack()
                }
                if stacked {
                    Spacer()
                } else {
                    railActions.padding(Theme.xs)
                        .frame(maxWidth: 420)
                        .background(Theme.Billiards.status.opacity(0.92), in: Capsule())
                }
                circleButton(systemImage: "ellipsis", label: rabbitText("pair_menu", "More actions"), id: "scoreboard_menu_button") {
                    VibrationManager.shared.vibrateMedium()
                    panel = .menu
                }
            }
            .padding(.horizontal, Theme.Inset.field)
            .frame(height: stacked ? 72 : nil)
            .padding(.bottom, stacked ? 0 : Theme.sm)
        }
        .background(stacked ? Color.black : Color.clear)
    }

    private var railActions: some View {
        HStack(spacing: 2) {
            railButton(title: rabbitText("rabbit_pot", "Pot"), id: "rabbit_pot_btn") { openPot() }
            railSeparator
            railButton(title: rabbitText("trio_miss", "Miss"), id: "rabbit_miss_btn") { doMiss() }
            railSeparator
            railButton(title: rabbitText("trio_foul", "Foul"), id: "rabbit_foul_btn") { openFoul() }
        }
    }

    private var railSeparator: some View {
        Rectangle().fill(Color.white.opacity(0.32)).frame(width: 1, height: 18)
    }

    private func railButton(title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, minHeight: 42)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(state.finished)
        .opacity(state.finished ? 0.45 : 1)
        .accessibilityIdentifier(id)
    }

    private func circleButton(systemImage: String, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .rotationEffect(.degrees(systemImage == "ellipsis" ? 90 : 0))
                .frame(width: 44, height: 44)
                .background(Color.black.opacity(0.45), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    // MARK: - Dark-mode Claim Overlay

    private func claimOverlay(seat: Int) -> some View {
        let name = PoolRabbitEventFormatter.seatName(state.names, seat: seat)
        let hand = state.hands.indices.contains(seat) ? state.hands[seat] : []
        let keyBalls = Set(hand.prefix(3))
        let totalPlayers = state.config.playerCount

        return ZStack {
            PoolRabbitPalette.panel.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    HStack {
                        Button(action: exitScoreboard) {
                            Image(systemName: "arrow.left")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(Color.white.opacity(0.12), in: Circle())
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        Text(rabbitTextFormat("rabbit_claim_step", "%1$d/%2$d", seat + 1, totalPlayers))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(PoolRabbitPalette.light)
                    }

                    if !state.neutral.isEmpty && seat == 0 && claimStep == "handoff" {
                        VStack(spacing: 8) {
                            Text(rabbitText("rabbit_neutral_title", "3 neutral balls removed this rack"))
                                .font(.system(size: 13))
                                .foregroundStyle(PoolRabbitPalette.light)
                            HStack(spacing: 10) {
                                ForEach(state.neutral, id: \.self) { ball in
                                    ThreePoolNumberBall(value: ball, diameter: 34, prefix: "rabbit_claim_neutral")
                                }
                            }
                        }
                        .padding(Theme.spacing)
                        .frame(maxWidth: .infinity)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    }

                    if claimStep == "handoff" {
                        Spacer(minLength: 40)
                        Circle()
                            .fill(PoolRabbitPalette.seat(seat))
                            .frame(width: 56, height: 56)
                            .overlay(Text("\(seat + 1)").font(.system(size: 24, weight: .bold)).foregroundStyle(.white))
                        Text(rabbitTextFormat("rabbit_claim_title", "Hand device to %1$@", name))
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                        Text(rabbitText("rabbit_claim_handoff_hint", "Make sure others are not looking before viewing your target balls."))
                            .font(.system(size: 14))
                            .foregroundStyle(PoolRabbitPalette.light)
                            .multilineTextAlignment(.center)
                        Button {
                            claimStep = "hand"
                            claimInput = []
                            claimError = false
                            VibrationManager.shared.vibrateLight()
                        } label: {
                            Text(rabbitTextFormat("rabbit_claim_confirm_self", "I am %1$@, view balls", name))
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(PoolRabbitPalette.confirmGreen, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.top, Theme.spacing)
                        .accessibilityIdentifier("rabbit_claim_reveal_btn")
                    } else {
                        Text(rabbitTextFormat("rabbit_claim_hand_title", "%1$@'s target balls", name))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)

                        HStack(spacing: 10) {
                            ForEach(hand, id: \.self) { ball in
                                let isKey = keyBalls.contains(ball)
                                VStack(spacing: 4) {
                                    ThreePoolNumberBall(value: ball, diameter: 44, prefix: "rabbit_claim_ball")
                                        .overlay(Circle().stroke(isKey ? PoolRabbitPalette.accent : .clear, lineWidth: 2.5))
                                    if isKey {
                                        Text(rabbitText("rabbit_claim_key_tag", "Key"))
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(PoolRabbitPalette.accent)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, Theme.Inset.small)

                        Text(rabbitText("rabbit_claim_key_hint", "Tap the 3 highlighted balls below to confirm your secret key (any order)."))
                            .font(.system(size: 13))
                            .foregroundStyle(PoolRabbitPalette.light)
                            .multilineTextAlignment(.center)

                        if claimError {
                            Text(rabbitText("rabbit_key_wrong", "Incorrect key. Tap a selected ball to undo."))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(PoolRabbitPalette.danger)
                        }

                        VStack(spacing: 8) {
                            ForEach(PoolRabbitPalette.keyRows, id: \.first) { row in
                                HStack(spacing: 8) {
                                    ForEach(row, id: \.self) { ball in
                                        let selected = claimInput.contains(ball)
                                        Button { tapClaimKey(ball, seat: seat) } label: {
                                            ThreePoolNumberBall(value: ball, diameter: 38, prefix: "rabbit_claim_pad")
                                                .allowsHitTesting(false)
                                                .frame(width: 48, height: 48)
                                                .contentShape(Rectangle())
                                                .overlay(Circle().stroke(selected ? PoolRabbitPalette.accent : .clear, lineWidth: 3))
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityIdentifier("rabbit_claim_key_\(ball)")
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(Theme.Inset.block)
                .frame(maxWidth: 460)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func tapClaimKey(_ ball: Int, seat: Int) {
        if let idx = claimInput.firstIndex(of: ball) {
            claimInput.remove(at: idx)
            claimError = false
            return
        }
        guard claimInput.count < 3 else { return }
        claimInput.append(ball)
        claimError = false
        guard claimInput.count == 3 else {
            VibrationManager.shared.vibrateLight()
            return
        }
        if PoolRabbit.checkKey(state, seat: seat, balls: claimInput) {
            let next = PoolRabbit.markClaimed(state, seat: seat)
            state = next
            claimStep = "handoff"
            claimInput = []
            claimError = false
            VibrationManager.shared.vibrateMedium()
            persistRecord()
            if claimSeat == nil && needsOpenerPick && state.events.isEmpty && !state.finished {
                panel = .draw
            }
        } else {
            claimError = true
            VibrationManager.shared.vibrateMedium()
        }
    }

    // MARK: - Actions

    private func openPot() {
        guard !state.finished else { return }
        selectedBalls = []
        panel = .pot
    }

    private func openFoul() {
        guard !state.finished else { return }
        foulReason = .none
        foulBalls = []
        foulBallsExpanded = false
        panel = .foul
    }

    private func closeFoulPanel() {
        foulReason = .none
        foulBalls = []
        foulBallsExpanded = false
        panel = .none
    }

    private func confirmPot() {
        guard !selectedBalls.isEmpty,
              let res = PoolRabbit.pot(state, rawBalls: selectedBalls) else { return }
        needsOpenerPick = false
        selectedBalls = []
        state = res.state
        panel = res.state.finished ? .result : .none
        if res.event.wrong {
            VibrationManager.shared.vibrateHeavy()
        } else {
            VibrationManager.shared.vibrateMedium()
        }
        persistRecord()
        if !res.state.finished {
            showCallout(for: res.event)
        }
    }

    private func confirmFoul() {
        guard let res = PoolRabbit.foul(state, reason: foulReason, rawBalls: foulBalls) else { return }
        needsOpenerPick = false
        closeFoulPanel()
        state = res.state
        panel = res.state.finished ? .result : .none
        VibrationManager.shared.vibrateHeavy()
        persistRecord()
        if !res.state.finished {
            showCallout(for: res.event)
        }
    }

    private func doMiss() {
        guard let res = PoolRabbit.miss(state) else { return }
        needsOpenerPick = false
        state = res.state
        panel = res.state.finished ? .result : .none
        VibrationManager.shared.vibrateLight()
        persistRecord()
    }

    private func doUndo() {
        guard !leavingSession, let prev = PoolRabbit.undo(state) else { return }
        let previousState = state
        let previousSavedEarly = savedEarly
        let previousPanel = panel
        let reopensFinishedMatch = previousState.finished && !prev.finished
        state = prev
        if reopensFinishedMatch {
            savedEarly = false
        }
        if !prev.finished && panel == .result { panel = .none }
        if reopensFinishedMatch {
            // 终局撤销必须原子重开；若重开落盘失败则回滚内存状态，避免界面与已完赛记录脱节。
            if !reopenFinishedMatchAsDraft() {
                state = previousState
                savedEarly = previousSavedEarly
                panel = previousPanel
                return
            }
        } else {
            persistRecord()
        }
        VibrationManager.shared.vibrateLight()
    }

    @discardableResult
    private func reopenFinishedMatchAsDraft() -> Bool {
        let draft = PoolRabbitRecordSupport.makeRecord(
            state: state,
            startedAt: startedAt,
            endedAt: nil,
            note: nil
        )
        guard let finished = ScoreboardRecordManager.shared.getRecordById(state.id),
              finished.status == .finished else {
            persistRecord()
            return true
        }
        do {
            try ScoreboardLifecyclePersistence.reopen(draft, replacing: finished)
            ScoreboardRecordsViewModel.shared.refreshRecords()
            return true
        } catch {
            ScoreboardPersistenceFailureReporter.report(error, context: "Failed to reopen rabbit record \(state.id)")
            showPersistenceError = true
            return false
        }
    }

    private func doNextRack() {
        guard let next = PoolRabbit.nextRack(state) else { return }
        state = next
        panel = .none
        claimStep = "handoff"
        claimInput = []
        claimError = false
        needsOpenerPick = false
        VibrationManager.shared.vibrateMedium()
        persistRecord()
    }

    private func doRematch() {
        let now = Date()
        let id = ScoreboardRecordIdentity.next(prefix: "rabbit")
        state = PoolRabbit.rematch(state, id: id, now: Int64(now.timeIntervalSince1970 * 1000))
        savedEarly = false
        startedAt = now
        PlaySessionTracker.shared.rebindForRematch(recordID: id)
        panel = .none
        claimStep = "handoff"
        claimInput = []
        claimError = false
        needsOpenerPick = true
        VibrationManager.shared.vibrateMedium()
        if !isClaiming {
            panel = .draw
        }
    }

    private func applyOpener(_ seat: Int) {
        state = PoolRabbit.setOpener(state, seat: seat)
        needsOpenerPick = false
        panel = .none
        VibrationManager.shared.vibrateMedium()
        persistRecord()
    }

    private func applyNames(_ updated: [String]) {
        let resolved = PoolRabbitRecordSupport.resolveNames(updated, count: state.config.playerCount)
        state.names = resolved
        persistRecord()
    }

    private func showCallout(for event: RabbitEvent) {
        let lines = PoolRabbitEventFormatter.eventLines(event, names: state.names)
        calloutTask?.cancel()
        calloutTitle = lines.first ?? ""
        calloutDetail = lines.count > 1 ? lines[1] : ""
        calloutVisible = true
        calloutTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2600))
            if !Task.isCancelled { calloutVisible = false }
        }
    }

    private func startKeyCooldown() {
        cooldownTask?.cancel()
        keyCooldownSec = 15
        cooldownTask = Task { @MainActor in
            while keyCooldownSec > 0 && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { keyCooldownSec -= 1 }
            }
            if !Task.isCancelled { keyWrongCount = 0 }
        }
    }

    // MARK: - Menu & Lifecycle

    private func menuItems() -> [ScoreboardMenuItem] {
        [
            ScoreboardMenuItem(
                title: rabbitText("trio_undo", "Undo"),
                action: "undo",
                group: .match,
                icon: "arrow.uturn.backward",
                keepDialogOpen: true,
                enabled: PoolRabbit.canUndo(state)
            ),
            ScoreboardMenuItem(
                title: rabbitText("rotation_records", "Match records"),
                action: "records",
                group: .match,
                icon: "list.bullet.rectangle"
            ),
            ScoreboardMenuItem(
                title: rabbitText("rabbit_menu_settle_rack", "Settle rack early"),
                action: "settle_rack",
                group: .match,
                icon: "checkmark.circle",
                enabled: !state.finished
            ),
            ScoreboardMenuItem(
                title: rabbitText("finish_game", "End match"),
                action: "finish",
                group: .match,
                icon: "xmark.circle"
            ),
            ScoreboardMenuItem(
                title: rabbitText("rotation_edit", "Edit names"),
                action: "edit",
                group: .tools,
                icon: "square.and.pencil"
            ),
            ScoreboardMenuItem(
                title: rabbitText("rotation_help", "Help"),
                action: "help",
                group: .tools,
                icon: "info.circle"
            )
        ]
    }

    private func handleMenu(action: String) {
        switch action {
        case "undo":
            doUndo()
        case "records":
            logReturnsToResult = false
            panel = .log
        case "settle_rack":
            if let settled = PoolRabbit.finishEarly(state) {
                state = settled
                panel = .result
                persistRecord()
            }
        case "finish":
            panel = .endMatch
        case "edit":
            panel = .edit
        case "help":
            panel = .help
        default:
            break
        }
    }

    private func handleBack() {
        if viewerSeat >= 0 {
            viewerSeat = -1
            viewerStage = "key"
            return
        }
        if panel != .none {
            panel = .none
            return
        }
        if PoolRabbit.hasProgress(state) { panel = .endMatch } else { exitScoreboard() }
    }

    private func handleEndOptions(_ choice: MatchEndChoice) {
        guard !leavingSession else { return }
        if choice == .save {
            let now = Date()
            if !state.finished, let settled = PoolRabbit.finishEarly(state, now: Int64(now.timeIntervalSince1970 * 1000)) {
                state = settled
            }
            guard saveRecord(forceFinished: true) else {
                if let previous = PoolRabbit.undo(state) { state = previous }
                panel = .none
                return
            }
            savedEarly = true
            panel = .result
            return
        }
        guard choice == .pause || choice == .discard,
              let id = ManualResumeSessionStore.sessionID(for: state.id) else {
            exitScoreboard()
            return
        }
        if choice == .pause {
            guard saveRecord(forceFinished: false) else { return }
        }
        leavingSession = true
        Task { @MainActor in
            do {
                if choice == .pause {
                    try await MatchEndSession.pause(sessionID: id)
                } else {
                    try await MatchEndSession.discard(sessionID: id)
                }
                ScoreboardRecordsViewModel.shared.refreshRecords()
                performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
            } catch {
                leavingSession = false
                ScoreboardPersistenceFailureReporter.report(error, context: "Ending rabbit scoreboard session")
            }
        }
    }

    private func exitScoreboard() {
        if !savedEarly { persistRecord() }
        if !PoolRabbit.matchFinished(state),
           PoolRabbitRecordSupport.emptyDraftCleanupNeeded(state: state),
           let sessionID = ManualResumeSessionStore.sessionID(for: state.id) {
            Task { try? await ResumeSessionRepository().remove(sessionId: sessionID) }
        }
        performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
    }

    private func persistRecord() {
        saveRecord(forceFinished: PoolRabbit.matchFinished(state))
    }

    @discardableResult
    private func saveRecord(forceFinished: Bool) -> Bool {
        guard !leavingSession else { return false }
        guard !PoolRabbitRecordSupport.emptyDraftCleanupNeeded(state: state) || forceFinished else { return false }
        let record = PoolRabbitRecordSupport.makeRecord(
            state: state,
            startedAt: startedAt,
            endedAt: forceFinished ? Date() : nil,
            note: nil
        )
        do {
            try ScoreboardLifecyclePersistence.save(record, finished: forceFinished)
            if forceFinished {
                ScoreboardRecordsViewModel.shared.refreshRecords()
            }
            return true
        } catch {
            ScoreboardPersistenceFailureReporter.report(error, context: "Failed to save rabbit record \(state.id)")
            showPersistenceError = true
            return false
        }
    }
}
