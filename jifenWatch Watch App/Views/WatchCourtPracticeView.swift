import ScoreCore
import SwiftUI

struct WatchCourtPracticeView: View {
    let sport: WatchCourtPractice
    @Environment(\.dismiss) private var dismiss
    @Environment(WatchResumeSessionStore.self) private var store
    @State private var config = DouniuConfig()
    @State private var mode: FootballShootingMode = .penalty
    @State private var names = ["#1", "#2", "#3", "#4"]
    @State private var draft: WatchPracticeDraft?
    @State private var saved = false
    @State private var saveError = false
    @State private var confirmReset = false
    @State private var confirmFinish = false
    @State private var showDuelMenu = false
    @State private var suppressTapAfterLongPress = false

    init(sport: WatchCourtPractice) {
        self.sport = sport
        if !Self.ephemeral, let data = UserDefaults.standard.data(forKey: sport.draftKey),
           let value = try? JSONDecoder().decode(WatchPracticeDraft.self, from: data) {
            _draft = State(initialValue: value)
        }
    }

    private static var ephemeral: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-UITestWatchPracticeEphemeral")
        #else
        false
        #endif
    }

    private var now: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    var body: some View {
        Group {
            if case .court(let state) = draft, state.config.mode == .duel, !state.finished {
                duelBoard(state)
                    .watchScoreboardAlwaysOn()
                    .ignoresSafeArea()
                    .navigationBarBackButtonHidden(true)
                    .toolbar(.hidden, for: .navigationBar)
                    .interactiveDismissDisabled()
            } else if draft?.finished == false {
                practicePage
                    .watchScoreboardAlwaysOn()
                    .navigationTitle(sport.gameType.displayName)
            } else {
                practicePage
                    .navigationTitle(sport.gameType.displayName)
            }
        }
        .alert("watch_common_names_error_generic", isPresented: $saveError) {
            Button("watch_phone_link_test_retry", action: save)
            Button("cancel", role: .cancel) {}
        }
        .confirmationDialog("watch_reset_confirm_title", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("watch_menu_restart", role: .destructive) {
                confirmReset = false
                reset()
            }
        }
        .confirmationDialog(sport == .douniu ? "watch_finish_confirm_title" : "watch_training_finish_confirm_title",
                            isPresented: $confirmFinish, titleVisibility: .visible) {
            Button("watch_end_match") {
                confirmFinish = false
                switch draft {
                case .court(let state): play(DouniuRules.finishEarly(state: state, now: now))
                case .shooting: shoot(.finish)
                case nil: break
                }
            }
        }
    }

    private var practicePage: some View {
        ScrollView {
            VStack(spacing: 7) {
                switch draft {
                case .court(let state): court(state)
                case .shooting(_, let state, _): shooting(state)
                case nil: setup
                }
                if draft?.finished == true {
                    if saved {
                        Button("watch_exit") { dismiss() }
                        Button("watch_menu_restart") { reset() }
                    } else {
                        Button("save", action: save).tint(WatchTheme.accent).foregroundStyle(.white)
                    }
                } else if draft != nil {
                    Button("watch_menu_restart") { confirmReset = true }
                }
            }
            .padding(.horizontal, 3)
        }
        .id(draft == nil ? 0 : (draft?.finished == true ? 2 : 1))
    }

    private func option(_ name: String, selected: Bool, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(name).font(.system(size: 14, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, minHeight: 34)
                .background(selected ? WatchTheme.accent : .white.opacity(0.13), in: Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var setup: some View {
        if sport == .douniu {
            Text("douniu_player_count").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 3) {
                ForEach(2...4, id: \.self) { count in
                    let key = count == 2 ? "douniu_mode_duel" : "douniu_players_\(count)"
                    option(NSLocalizedString(key, comment: ""), selected: config.playerCount == count) {
                        let newMode: DouniuMode = count == 2 ? .duel : .wheel
                        config.playerCount = count
                        if config.mode != newMode {
                            config.mode = newMode
                            config.target = DouniuRules.defaultTarget(mode: newMode)
                        }
                    }
                }
            }
            if config.mode == .wheel { Text("douniu_mode_wheel").font(.caption) }
            Text("douniu_target_label").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 2) {
                ForEach(DouniuRules.targetPresets(mode: config.mode), id: \.self) { value in
                    option(String(value), selected: config.target == value) { config.target = value }
                }
            }
            Text("douniu_scoring_label").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 3) {
                ForEach(DouniuScoringSystem.allCases, id: \.self) { system in
                    option(NSLocalizedString("douniu_scoring_" + system.rawValue, comment: ""),
                           selected: config.scoringSystem == system) { config.scoringSystem = system }
                }
            }
            ForEach(0..<config.playerCount, id: \.self) { i in
                TextField("#\(i+1)", text: $names[i])
            }
        } else {
            Text("football_shooting_mode_label").font(.caption).foregroundStyle(.secondary)
            ForEach(FootballShootingMode.allCases) { value in
                option(modeLabel(value.rawValue), selected: mode == value) { mode = value }
            }
        }
        Button("watch_setup_start") {
            let id = "w_" + UUID().uuidString
            if sport == .douniu {
                play(DouniuRules.createState(config: config, names: names, now: now, id: id))
            } else {
                update(.shooting(id: id, state: .init(mode: mode)))
            }
        }.tint(WatchTheme.accent).foregroundStyle(.white)
    }

    private func duelBoard(_ state: DouniuState) -> some View {
        ZStack {
            WatchFullScreenOverlay(scrim: WatchTheme.panelRed) { size, _ in
                let targetTop = (size.height * 0.14).rounded()
                let targetHeight: CGFloat = 24
                ZStack(alignment: .top) {
                    WatchTheme.panelBlue
                        .frame(width: size.width / 2)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    HStack(spacing: 0) {
                        ForEach(DouniuRules.playerViews(state)) { player in
                            duelSide(player, state: state, size: size)
                        }
                    }
                    .padding(.top, targetTop + targetHeight + 3)
                    .opacity(showDuelMenu ? 0 : 1)
                    Button {
                        showDuelMenu = true
                    } label: {
                        Text(String(format: NSLocalizedString("douniu_target_capsule", comment: ""), state.config.target))
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .padding(.horizontal, 11).frame(height: targetHeight)
                            .background(.black.opacity(0.38), in: Capsule())
                            .frame(minHeight: 34).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("watch_duel_target")
                    .padding(.top, targetTop - (34 - targetHeight) / 2)
                    .opacity(showDuelMenu ? 0 : 1)
                }
                .foregroundStyle(.white)
            }
            .watchScoreGroup()
            .watchScoreboardGestures(
                suppressTapAfterLongPress: $suppressTapAfterLongPress,
                enabled: !showDuelMenu && !confirmFinish && !confirmReset,
                dragSuppressionThreshold: WatchScoreboardGestureGuard.basketballTrainingDragSuppressionThreshold,
                onMenu: { showDuelMenu = true },
                onUndo: { play(DouniuRules.undo(state: state)) },
                onExit: { dismiss() }
            )
            .allowsHitTesting(!showDuelMenu)
            .accessibilityHidden(showDuelMenu)
            if showDuelMenu { duelMenu(state) }
        }
    }

    private func duelSide(_ player: DouniuPlayerView, state: DouniuState, size: CGSize) -> some View {
        let values = DouniuRules.scoringValues(state.config.scoringSystem)
        let rowHeight = (size.height * 0.205).rounded()
        let bottomInset = (size.height * 0.035).rounded()
        return VStack(spacing: 0) {
            VStack(spacing: 0) {
                Text(player.name)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.65)
                Text(String(player.score))
                    .font(.system(size: size.height * 0.18, weight: .bold, design: .rounded).monospacedDigit())
                    .watchMainScore(size.height * 0.18)
                    .frame(maxHeight: .infinity)
                    .accessibilityIdentifier("watch_duel_score_\(player.id)")
            }
            .padding(.horizontal, 6)

            ForEach(values.indices, id: \.self) { index in
                // 最下一格延伸到屏幕底边，文字避开圆角，整格都能记分。
                let inset = index == values.count - 1 ? bottomInset : 0
                Button {
                    guard !suppressTapAfterLongPress && !showDuelMenu else { return }
                    play(DouniuRules.score(state: state, actorId: player.id, valueIndex: index, now: now))
                } label: {
                    Text("+\(values[index])")
                        .font(.system(size: 23, weight: .semibold, design: .rounded).monospacedDigit())
                        .frame(maxWidth: .infinity)
                        .frame(height: rowHeight)
                        .padding(.bottom, inset)
                        .contentShape(Rectangle())
                        .overlay(alignment: .top) {
                            Rectangle().fill(.white.opacity(0.20)).frame(height: 1)
                                .allowsHitTesting(false)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(player.name) +\(values[index])")
            }
        }
        .frame(width: size.width / 2)
    }

    private func duelMenu(_ state: DouniuState) -> some View {
        WatchFullScreenOverlay(scrim: WatchTheme.fullScreenOverlayScrim, onBackgroundTap: { showDuelMenu = false }) { _, safeArea in
            VStack(spacing: 6) {
                Spacer(minLength: max(safeArea.top, 28))
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    WatchMenuGridButton(title: NSLocalizedString("menu_undo", comment: ""), systemImage: "arrow.uturn.backward") {
                        showDuelMenu = false
                        play(DouniuRules.undo(state: state))
                    }
                    .disabled(state.events.isEmpty)
                    WatchMenuGridButton(title: NSLocalizedString("watch_menu_restart", comment: ""), systemImage: "arrow.counterclockwise") {
                        showDuelMenu = false
                        confirmReset = true
                    }
                    WatchMenuGridButton(title: NSLocalizedString("watch_exit", comment: ""), systemImage: "rectangle.portrait.and.arrow.right") {
                        dismiss()
                    }
                    WatchMenuGridButton(title: NSLocalizedString("douniu_finish_action", comment: ""), systemImage: "flag.checkered",
                                        background: WatchTheme.dangerRed) {
                        showDuelMenu = false
                        confirmFinish = true
                    }
                    .disabled(state.events.isEmpty)
                }
                WatchMenuCloseButton { showDuelMenu = false }
            }
            .padding(.horizontal, WatchLayout.isCompactScreen ? 14 : 20)
            .padding(.bottom, max(safeArea.bottom, 6))
        }
    }

    @ViewBuilder private func court(_ state: DouniuState) -> some View {
        if state.finished {
            if let winner = state.players.first(where: { $0.id == state.winnerId }) {
                Text(String(format: NSLocalizedString("douniu_result_win", comment: ""), winner.name))
                    .foregroundStyle(WatchTheme.accent).bold()
            } else { Text("douniu_result_early") }
            ForEach(DouniuRules.ranking(state), id: \.playerId) { item in
                HStack { Text("\(item.rank)"); Text(item.name); Spacer(); Text("\(item.score)").bold() }
            }
        } else {
            Text(String(format: NSLocalizedString("douniu_target_capsule", comment: ""), state.config.target))
                .font(.caption).foregroundStyle(.secondary)
            let players = DouniuRules.playerViews(state)
            let order = [state.attackerId, state.defenderId] + state.queue
            ForEach(order, id: \.self) { id in
                if let p = players.first(where: { $0.id == id }) {
                    VStack(spacing: 2) {
                        HStack {
                            Text(p.name).lineLimit(1)
                            if state.config.mode == .wheel {
                                Text(NSLocalizedString("douniu_role_" + p.role.rawValue, comment: ""))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(p.score)").font(.title2.bold()).monospacedDigit()
                        }
                        if DouniuRules.canScore(state: state, actorId: id, valueIndex: 0) {
                            let values = DouniuRules.scoringValues(state.config.scoringSystem)
                            HStack(spacing: 4) {
                                ForEach(values.indices, id: \.self) { index in
                                    Button("+\(values[index])") {
                                        play(DouniuRules.score(state: state, actorId: id, valueIndex: index, now: now))
                                    }.tint(id == 1 ? .red : .blue)
                                }
                                if DouniuRules.canMiss(state: state, actorId: id) {
                                    Button("football_shooting_miss") {
                                        play(DouniuRules.miss(state: state, actorId: id, now: now))
                                    }.font(.caption).minimumScaleFactor(0.6)
                                }
                            }
                        }
                    }
                }
            }
            actions(enabled: !state.events.isEmpty) { play(DouniuRules.undo(state: state)) }
        }
    }

    private func modeLabel(_ raw: String) -> String {
        NSLocalizedString("football_shooting_mode_" + raw, comment: "")
    }

    @ViewBuilder private func shooting(_ state: FootballShootingTrainingState) -> some View {
        let counts = state.counts
        if state.finished { Text("football_shooting_summary_title").foregroundStyle(WatchTheme.accent) }
        HStack {
            Text("\(counts.totalMade) / \(counts.totalShots)")
            Spacer()
            Text(verbatim: "\(counts.percentage)%").foregroundStyle(WatchTheme.accent)
        }.font(.headline.monospacedDigit())
        ForEach(state.mode.fixedCategory.map { [$0] } ?? FootballShootingCategory.fixedOrder) { category in
            if state.finished {
                HStack {
                    Text(modeLabel(category.rawValue))
                    Spacer()
                    Text("\(counts.categoryMade(category)) / \(counts.categoryShots(category))").bold()
                }.font(.caption)
            } else {
                Text(modeLabel(category.rawValue)).font(.caption)
                HStack(spacing: 4) {
                    ForEach([false, true], id: \.self) { made in
                        Button {
                            shoot(.recordShot(category: category, made: made))
                        } label: {
                            VStack {
                                Text("\(counts.count(category: category, made: made))").font(.title2.bold())
                                Text(made ? "football_shooting_made" : "football_shooting_miss").font(.caption2)
                            }
                        }.tint(made ? WatchTheme.accent : .red).foregroundStyle(.white)
                    }
                }
            }
        }
        if !state.finished { actions(enabled: counts.totalShots > 0) { shoot(.undoLastShot) } }
    }

    private func actions(enabled: Bool, undo: @escaping () -> Void) -> some View {
        Group {
            Button("menu_undo", action: undo)
            Button(sport == .douniu ? "douniu_finish_action" : "football_shooting_finish") { confirmFinish = true }
        }.disabled(!enabled)
    }

    private func play(_ state: DouniuState?) {
        if let state { update(.court(state)) }
    }

    private func shoot(_ intent: FootballShootingTrainingIntent) {
        guard case let .shooting(id, state, existingEndedAt) = draft else { return }
        let timestamp = now
        let result = FootballShootingTrainingReducer().reduce(state: state, intent: intent, at: timestamp)
        if result.accepted {
            let endedAt = result.state.finished ? (existingEndedAt ?? timestamp) : nil
            update(.shooting(id: id, state: result.state, endedAt: endedAt))
        }
    }

    private func update(_ value: WatchPracticeDraft) {
        draft = value
        WatchHaptics.shared.play(.strong)
        if !Self.ephemeral, let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: sport.draftKey) }
        if value.finished { save() }
    }

    private func save() {
        if Self.ephemeral { saved = true; return }
        guard !saved, let record = draft?.record(at: now), store.saveFinishedRecord(record) else {
            saveError = true
            return
        }
        UserDefaults.standard.removeObject(forKey: sport.draftKey)
        saved = true
    }

    private func reset() {
        if case .court(let state) = draft {
            config = state.config
            for p in state.players where names.indices.contains(p.id - 1) { names[p.id - 1] = p.name }
        } else if case .shooting(_, let state, _) = draft { mode = state.mode }
        saved = false
        draft = nil
        if !Self.ephemeral { UserDefaults.standard.removeObject(forKey: sport.draftKey) }
    }
}
