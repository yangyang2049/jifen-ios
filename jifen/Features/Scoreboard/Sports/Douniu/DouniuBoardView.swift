import SwiftUI

enum DouniuSeatStyle {
    static func color(_ slot: Int) -> Color {
        Color(hex: ["C62828", "007AFF", "128653", "4B5563"][slot])
    }

    static func roleSize(_ size: CGSize) -> CGFloat {
        min(28, max(13, (13 * sqrt(size.width * size.height / (360 * 780))).rounded()))
    }
}

/// 斗牛计分板（布局与交互对齐鸿蒙 DouniuBoardView.ets）。
///
/// - 1V1（.duel）：两块等分色块，双方各自两个得分按钮，无未进按钮。
/// - 车轮战（.wheel）：进攻席 / 防守席 + 底部轮休条；只有进攻席可触发得分 / 未进。
struct DouniuBoardView: View {

    // MARK: - Inputs

    private let state: DouniuState
    private let showMatchTime: Bool
    private let canUndo: Bool
    private let hintText: String
    private let onScore: (Int, Int) -> Void
    private let onMiss: (Int) -> Void
    private let onUndo: () -> Void
    private let onRecords: () -> Void
    private let onBack: () -> Void
    private let onMenu: () -> Void

    init(
        state: DouniuState,
        showMatchTime: Bool,
        canUndo: Bool,
        hintText: String = "",
        onScore: @escaping (Int, Int) -> Void,
        onMiss: @escaping (Int) -> Void,
        onUndo: @escaping () -> Void,
        onRecords: @escaping () -> Void,
        onBack: @escaping () -> Void,
        onMenu: @escaping () -> Void
    ) {
        self.state = state
        self.showMatchTime = showMatchTime
        self.canUndo = canUndo
        self.hintText = hintText
        self.onScore = onScore
        self.onMiss = onMiss
        self.onUndo = onUndo
        self.onRecords = onRecords
        self.onBack = onBack
        self.onMenu = onMenu
    }

    // MARK: - Clock

    @Environment(\.scenePhase) private var scenePhase

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motion: DouniuWheelMotion?

    private var mode: DouniuMode { state.config.mode }

    private var values: [Int] {
        let v = DouniuRules.scoringValues(state.config.scoringSystem)
        return v.isEmpty ? [1, 2] : v
    }

    private var seats: [DouniuPlayerView] { DouniuRules.playerViews(state) }

    private var seatById: [Int: DouniuPlayerView] {
        Dictionary(uniqueKeysWithValues: seats.map { ($0.id, $0) })
    }

    private var duelSeatIds: [Int] {
        let ids = seats.map { $0.id }
        return ids.count >= 2 ? Array(ids.prefix(2)) : [1, 2]
    }

    // MARK: - Localization

    private var attackLabel: String { NSLocalizedString("douniu_role_attack", value: "进攻", comment: "") }
    private var defenseLabel: String { NSLocalizedString("douniu_role_defense", value: "防守", comment: "") }
    private var benchLabel: String { NSLocalizedString("douniu_role_bench", value: "轮休", comment: "") }
    private var nextLabel: String { NSLocalizedString("douniu_role_next", value: "下一位", comment: "") }
    private var missLabel: String { NSLocalizedString("douniu_miss", value: "未进", comment: "") }
    private var recordsTitle: String { NSLocalizedString("douniu_records_panel_title", value: "本场记录", comment: "") }
    private var menuLabel: String { NSLocalizedString("douniu_menu", value: "更多", comment: "") }
    private var backLabel: String { NSLocalizedString("back", value: "返回", comment: "") }
    /// 复用已有通用撤销 key；约定 douniu 专属 key 由主会话补齐。
    private var undoLabel: String { NSLocalizedString("menu_undo", value: "撤销", comment: "") }

    private var targetText: String {
        String(format: NSLocalizedString("douniu_target_capsule", value: "目标 %1$d", comment: ""), state.config.target)
    }

    private var ballText: String {
        String(format: NSLocalizedString("douniu_ball_count", value: "球数 %1$d", comment: ""), state.events.count)
    }

    // MARK: - Layout metrics

    private func boardScale(width: CGFloat, height: CGFloat) -> CGFloat {
        let landscape = width > height
        let raw = landscape ? min(width / 720, height / 380) : min(width / 360, height / 720)
        return max(0.72, min(2.2, raw))
    }

    private func controlScale(_ scale: CGFloat) -> CGFloat { max(1, min(1.5, scale)) }

    private func actionBarHeight(_ control: CGFloat, landscape: Bool) -> CGFloat {
        if mode == .duel && landscape { return max(72, min(90, 60 * control)) }
        let base = max(48, min(64, 54 * control))
        return mode == .duel ? min(76, base + 12) : base
    }

    private func benchHeight(landscape: Bool, scale: CGFloat) -> CGFloat {
        landscape ? max(74, 88 * scale) : max(84, 104 * scale)
    }

    private func scoreFontSize(landscape: Bool, height: CGFloat, scale: CGFloat) -> CGFloat {
        let base = landscape ? min(height * 0.42, 150 * scale) : min(height * 0.40, 150 * scale)
        return max(52, base)
    }

    // MARK: - Body

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let landscape = width > height
            let scale = boardScale(width: width, height: height)
            let control = controlScale(scale)
            let gap = round(12 * control)
            let blackBar = mode == .duel && !landscape && width > 0 && width < 560 && height >= 72
            let touch: CGFloat = blackBar ? 48 : round(46 * control)
            let bottomRow = blackBar ? 72 : (mode == .wheel ? benchHeight(landscape: landscape, scale: scale) :
                actionBarHeight(control, landscape: landscape))
            let horizontalInset = max(proxy.safeAreaInsets.leading, proxy.safeAreaInsets.trailing)

            ZStack(alignment: .top) {
                seatsLayout(landscape: landscape, width: width, height: height - (blackBar ? 72 : 0),
                            scale: scale, control: control)

                if let motion {
                    DouniuMotionLayer(motion: motion, players: seatById, size: proxy.size, bench: bottomRow,
                                      scale: scale, control: control,
                                      scoreSize: scoreFontSize(landscape: landscape, height: height, scale: scale),
                                      actionHeight: actionBarHeight(control, landscape: landscape))
                }

                topCapsule(control: control, gap: gap)
                    .padding(.horizontal, gap + touch)

                if motion == nil && !hintText.isEmpty {
                    hintOverlay(control: control)
                }

                cornerControls(gap: gap, touch: touch, control: control, horizontalInset: horizontalInset,
                               blackBar: blackBar, bottomRow: bottomRow)
                    .scoreboardEntryControls()
            }
            .frame(width: width, height: height)
            .background {
                Color.black.ignoresSafeArea()
                if !landscape {
                    // Extend only the first seat's color behind the cutout, leaving the controls inset.
                    DouniuSeatStyle.color(0).ignoresSafeArea(.container, edges: .top)
                        .padding(.bottom, height / 2)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("douniu_board")
            .onChange(of: proxy.size) { motion = nil }
        }
        .onChange(of: state.events.count) { previous, _ in
            motion = reduceMotion || scenePhase != .active ? nil :
                DouniuWheelMotion(state: state, previousCount: previous)
        }
        .onChange(of: state.id) { motion = nil }
        .onChange(of: state.startedAt) { motion = nil }
        .onChange(of: state.finished) { motion = nil }
        .onChange(of: scenePhase) { motion = nil }
        .onDisappear { motion = nil }
        .task(id: motion?.started) {
            guard let start = motion?.started else { return }
            do {
                try await Task.sleep(for: .seconds(DouniuWheelMotion.duration))
                if motion?.started == start { motion = nil }
            } catch { return }
        }
        .ignoresSafeArea(.container, edges: [.horizontal, .bottom])
        .background(Color.black.ignoresSafeArea())
    }

    // MARK: - Seats

    private func isActing(playerId: Int) -> Bool {
        guard !state.finished else { return false }
        if mode == .duel { return true }
        return playerId == state.attackerId
    }

    private func fallbackSeat(_ id: Int) -> DouniuPlayerView {
        DouniuPlayerView(id: id, name: "", score: 0, makes: 0, misses: 0, stops: 0,
                         pointsByValue: [], color: "", role: .bench, rank: 0, isWinner: false)
    }

    @ViewBuilder
    private func seatsLayout(landscape: Bool, width: CGFloat, height: CGFloat, scale: CGFloat, control: CGFloat) -> some View {
        let roleSize = DouniuSeatStyle.roleSize(CGSize(width: width, height: height))
        if mode == .duel {
            let ids = duelSeatIds
            Group {
                if landscape {
                    HStack(spacing: 0) {
                        seat(playerId: ids[0], landscape: landscape, height: height, scale: scale, control: control, roleSize: roleSize)
                        seat(playerId: ids[1], landscape: landscape, height: height, scale: scale, control: control, roleSize: roleSize)
                    }
                } else {
                    VStack(spacing: 0) {
                        seat(playerId: ids[0], landscape: landscape, height: height, scale: scale, control: control, roleSize: roleSize)
                        seat(playerId: ids[1], landscape: landscape, height: height, scale: scale, control: control, roleSize: roleSize)
                    }
                }
            }
            .frame(width: width, height: height)
        } else {
            Group {
                if landscape {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            seat(playerId: state.defenderId, landscape: landscape, height: height, scale: scale, control: control, roleSize: roleSize)
                            seat(playerId: state.attackerId, landscape: landscape, height: height, scale: scale, control: control, roleSize: roleSize)
                        }
                        benchBar(landscape: landscape, scale: scale, control: control)
                    }
                } else {
                    VStack(spacing: 0) {
                        seat(playerId: state.attackerId, landscape: landscape, height: height, scale: scale, control: control, roleSize: roleSize)
                        seat(playerId: state.defenderId, landscape: landscape, height: height, scale: scale, control: control, roleSize: roleSize)
                        benchBar(landscape: landscape, scale: scale, control: control)
                    }
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            .frame(width: width, height: height)
        }
    }

    @ViewBuilder
    private func seat(playerId: Int, landscape: Bool, height: CGFloat, scale: CGFloat, control: CGFloat, roleSize: CGFloat) -> some View {
        let view = seatById[playerId] ?? fallbackSeat(playerId)
        let acting = isActing(playerId: playerId)
        let hidden = motion != nil && (playerId == state.defenderId || motion?.turning == true)

        VStack(spacing: 0) {
            Text(view.name)
                .font(.system(size: max(15, min(30, 22 * scale)), weight: .bold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, Theme.sm)
                .frame(height: 64 * scale)
                .padding(.top, Theme.Inset.title * control)

            ZStack(alignment: .center) {
                Text("\(view.score)")
                    .font(.system(size: scoreFontSize(landscape: landscape, height: height, scale: scale),
                                  weight: .bold, design: .rounded))
                    .sharedScoreSize(scoreFontSize(landscape: landscape, height: height, scale: scale))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .padding(.horizontal, Theme.Inset.control)

                if mode == .wheel {
                    roleBadge(playerId: playerId, size: roleSize)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.trailing, Theme.Inset.control * control)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            actionBar(playerId: playerId, acting: acting, control: control, landscape: landscape)
                .scoreboardEntryControls(reservesSpace: true)
                .padding(.horizontal, mode == .duel && !landscape && Theme.usesPadLayout
                         ? Theme.Inset.rabbitControls * control : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(hidden ? 0 : 1)
        .allowsHitTesting(!hidden)
        .background(DouniuSeatStyle.color(mode == .wheel ? (playerId == state.attackerId ? 0 : 1) : (playerId == duelSeatIds[0] ? 0 : 1)))
    }

    private func roleBadge(playerId: Int, size: CGFloat) -> some View {
        let label: String
        if playerId == state.attackerId {
            label = attackLabel
        } else if playerId == state.defenderId {
            label = defenseLabel
        } else {
            label = benchLabel
        }
        return Text(label.uppercased())
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, Theme.sm)
            .padding(.vertical, Theme.Inset.mini)
            .background(Color.black.opacity(0.22))
            .clipShape(Capsule())
    }

    // MARK: - Actions

    @ViewBuilder
    private func actionBar(playerId: Int, acting: Bool, control: CGFloat, landscape: Bool) -> some View {
        // 对齐鸿蒙：只有当前可出手的座位才显示计分区；防守席/已结束只保留等高占位，
        // 不渲染灰色不可用按钮，姓名与比分保持正常亮度可读。
        if acting {
            HStack(spacing: 0) {
                ForEach(values.indices, id: \.self) { index in
                    scoreButton(playerId: playerId, valueIndex: index, value: values[index], acting: acting, control: control)
                }
                if mode == .wheel && playerId == state.attackerId {
                    missButton(playerId: playerId, acting: acting, control: control)
                }
            }
            .frame(height: actionBarHeight(control, landscape: landscape))
        } else {
            Color.clear
                .frame(height: actionBarHeight(control, landscape: landscape))
                .accessibilityHidden(true)
        }
    }

    private func scoreButton(playerId: Int, valueIndex: Int, value: Int, acting: Bool, control: CGFloat) -> some View {
        Button {
            if acting { onScore(playerId, valueIndex) }
        } label: {
            Text("+\(value)")
                .font(.system(size: 22 * control, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.30))
                .overlay(alignment: .leading) {
                    if valueIndex > 0 {
                        Color.white.opacity(0.30).frame(width: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .disabled(!acting)
        .opacity(acting ? 1 : 0.45)
        .accessibilityIdentifier("douniu_score_\(playerId)_\(valueIndex)")
        .accessibilityLabel("+\(value)")
    }

    private func missButton(playerId: Int, acting: Bool, control: CGFloat) -> some View {
        Button {
            if acting { onMiss(playerId) }
        } label: {
            Text(missLabel)
                .font(.system(size: 18 * control, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.30))
                .overlay(alignment: .leading) {
                    Color.white.opacity(0.30).frame(width: 1)
                }
        }
        .buttonStyle(.plain)
        .disabled(!acting)
        .opacity(acting ? 1 : 0.45)
        .accessibilityIdentifier("douniu_miss_\(playerId)")
        .accessibilityLabel(missLabel)
    }

    // MARK: - Bench bar

    private func benchBar(landscape: Bool, scale: CGFloat, control: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(state.queue.prefix(2).enumerated()), id: \.offset) { _, playerId in
                benchSeat(playerId: playerId, control: control)
            }
        }
        .frame(height: benchHeight(landscape: landscape, scale: scale))
        .opacity(motion == nil ? 1 : 0)
    }

    private func benchSeat(playerId: Int, control: CGFloat) -> some View {
        let view = seatById[playerId] ?? fallbackSeat(playerId)
        let isNext = state.queue.first == playerId
        let label = isNext ? nextLabel : benchLabel

        return ZStack(alignment: .topTrailing) {
            DouniuSeatStyle.color(isNext ? 2 : 3)

            VStack(spacing: 1) {
                Text(view.name)
                    .font(.system(size: max(13, 16 * control), weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text("\(view.score)")
                    .font(.system(size: max(24, min(46, 30 * control)), weight: .bold, design: .rounded))
                    .sharedScoreSize(max(24, min(46, 30 * control)), tier: .bench)
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
            }
            .padding(.horizontal, Theme.sm)
            .padding(.top, Theme.Inset.small * control)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Text(label.uppercased())
                .font(.system(size: max(10, 10 * control), weight: .bold))
                .foregroundStyle(Color.white.opacity(0.84))
                .lineLimit(1)
                .padding(.top, Theme.xs * control)
                .padding(.trailing, Theme.Inset.small * control)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Top capsule

    private func topCapsule(control: CGFloat, gap: CGFloat) -> some View {
        HStack(spacing: gap * 0.5) {
            Image(systemName: "list.bullet.rectangle")
                .font(.system(size: 14 * control, weight: .semibold))
                .foregroundStyle(Color.white)
            Color.white.opacity(0.35).frame(width: 1, height: 14 * control)
            Text(targetText)
                .font(.system(size: 15 * control, weight: .medium))
                .foregroundStyle(Color.white)
                .lineLimit(1)
            if mode == .wheel {
                Text(ballText)
                    .font(.system(size: 15 * control))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
            }
            if showMatchTime {
                if state.endedAt > 0 || state.finished || scenePhase != .active {
                    Text(clockText(at: Int64(Date().timeIntervalSince1970 * 1_000)))
                        .font(.system(size: 15 * control, weight: .medium).monospacedDigit())
                        .foregroundStyle(Color.white)
                        .fixedSize()
                } else {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(clockText(at: Int64(context.date.timeIntervalSince1970 * 1_000)))
                            .font(.system(size: 15 * control, weight: .medium).monospacedDigit())
                            .foregroundStyle(Color.white)
                            .fixedSize()
                    }
                }
            }
        }
        .minimumScaleFactor(0.75)
        .padding(.horizontal, gap * 0.8)
        .padding(.vertical, gap * 0.5)
        .background(Color.black.opacity(0.30))
        .clipShape(Capsule())
        .padding(.top, gap * 0.7)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("douniu_records")
        .accessibilityLabel(recordsTitle)
        .onTapGesture { onRecords() }
    }

    private func hintOverlay(control: CGFloat) -> some View {
        Text(hintText)
            .font(.system(size: 13 * control, weight: .medium))
            .foregroundStyle(Color.white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .truncationMode(.tail)
            .padding(.horizontal, Theme.Inset.field)
            .padding(.vertical, Theme.Inset.small)
            .background(Color.black.opacity(0.45))
            .clipShape(Capsule())
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
    }

    // MARK: - Corner controls

    private var undoEnabled: Bool { canUndo && !state.finished }

    private func cornerControls(gap: CGFloat, touch: CGFloat, control: CGFloat, horizontalInset: CGFloat, blackBar: Bool, bottomRow: CGFloat) -> some View {
        VStack {
            HStack {
                Spacer()
                undoButton(control: control, touch: touch)
            }
            Spacer()
            HStack {
                backButton(control: control, touch: touch, blackBar: blackBar)
                Spacer()
                menuButton(control: control, touch: touch, blackBar: blackBar)
            }
        }
        .padding(.top, gap)
        .padding(.bottom, max(0, (bottomRow - touch) / 2))
        .padding(.horizontal, max(gap, horizontalInset + gap * 0.4))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func undoButton(control: CGFloat, touch: CGFloat) -> some View {
        Button {
            if undoEnabled { onUndo() }
        } label: {
            Image(systemName: "arrow.uturn.backward")
                .font(.system(size: 18 * control, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: 42 * control, height: 42 * control)
                .background(Color.black.opacity(0.30))
                .clipShape(Circle())
                .frame(width: touch, height: touch)
                .contentShape(Rectangle())
                .opacity(undoEnabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("douniu_undo")
        .accessibilityLabel(undoLabel)
    }

    private func backButton(control: CGFloat, touch: CGFloat, blackBar: Bool) -> some View {
        Button {
            onBack()
        } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 18 * control, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: 42 * control, height: 42 * control)
                .background(Color.black.opacity(blackBar ? 0 : 0.30))
                .clipShape(Circle())
                .frame(width: touch, height: touch)
                .contentShape(Rectangle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("douniu_back")
        .accessibilityLabel(backLabel)
    }

    private func menuButton(control: CGFloat, touch: CGFloat, blackBar: Bool) -> some View {
        Button {
            onMenu()
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 18 * control, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: 42 * control, height: 42 * control)
                .background(Color.black.opacity(blackBar ? 0 : 0.30))
                .clipShape(Circle())
                .frame(width: touch, height: touch)
                .contentShape(Rectangle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("douniu_menu")
        .accessibilityLabel(menuLabel)
    }

    // MARK: - Match time

    private func clockText(at currentMs: Int64) -> String {
        guard state.startedAt > 0 else { return "00:00" }
        let anchor = state.endedAt > 0 ? state.endedAt : currentMs
        let elapsed = max(0, anchor - state.startedAt) / 1000
        let hours = elapsed / 3600
        let minutes = (elapsed % 3600) / 60
        let seconds = elapsed % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
