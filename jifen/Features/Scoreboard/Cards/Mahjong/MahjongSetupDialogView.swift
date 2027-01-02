import ScoreCore
import SwiftUI

private struct MahjongSetupFieldScrollTarget: Equatable {
    let fieldID: String?
    let viewportHeight: CGFloat
}

enum MahjongLaunchTarget: Identifiable, Equatable {
    case local(MahjongSetupResult)
    case createRoom(MahjongSetupResult, color: String)
    case joinRoom(code: String, seat: Int, color: String)
    case myRooms(color: String)

    var id: String {
        switch self {
        case .local(let setup): return "local-\(setup.ruleset.rawValue)"
        case .createRoom(let setup, _): return "create-\(setup.ruleset.rawValue)"
        case .joinRoom(let code, let seat, _): return "join-\(code)-\(seat)"
        case .myRooms: return "mine"
        }
    }
}

/// 麻将原生开局设置弹窗：复用应用通用 Setup 对话框（AdaptiveSetupDialogLayout / SetupTokens / MultiScoreboardStylePicker）。
struct MahjongSetupDialogView: View {
    enum PlayMode: String, CaseIterable {
        case local
        case room
    }

    let entry: MahjongEntry
    var maxDialogHeight: CGFloat = SetupTokens.maxHeight
    var onLaunch: (MahjongLaunchTarget) -> Void
    var onCancel: () -> Void

    private struct LocalDraft {
        var setup: MahjongSetupResult
        var playerNames: [String]
        var baseScoreText: String
        var baseCustomSelected: Bool
    }

    @State private var playMode: PlayMode = .local
    @State private var joiningRoom = false
    @State private var localDraft: LocalDraft? = nil
    @State private var setup: MahjongSetupResult
    @State private var playerNames: [String]
    @State private var baseScoreText: String
    @State private var baseCustomSelected: Bool
    @State private var boardStyle: MultiScoreboardStyle
    @State private var joinCode: String = ""
    @State private var joinSeat: Int = 0
    @State private var activeCommonNameIndex: Int? = nil
    @State private var focusedSetupFieldID: String?
    @FocusState private var baseScoreFocused: Bool
    @State private var showRuleEditor = false
    @State private var showStylePicker = false
    @State private var showQRScanner = false

    private let basePresets = [1, 2, 5, 10]
    private let commonNamesManager = CommonNamesManager.shared

    private var ruleset: MahjongRuleset {
        entry == .sichuan ? .sichuanBloodBattle : .generic
    }

    private var isRoomMode: Bool { playMode == .room }

    init(
        entry: MahjongEntry,
        maxDialogHeight: CGFloat = SetupTokens.maxHeight,
        onLaunch: @escaping (MahjongLaunchTarget) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.entry = entry
        self.maxDialogHeight = maxDialogHeight
        self.onLaunch = onLaunch
        self.onCancel = onCancel
        let ruleset: MahjongRuleset = entry == .sichuan ? .sichuanBloodBattle : .generic
        let saved = MahjongSetupMemory.load(ruleset: ruleset)
        _setup = State(initialValue: saved)
        _playerNames = State(initialValue: saved.playerNames)
        _baseScoreText = State(initialValue: String(saved.baseScore))
        _baseCustomSelected = State(initialValue: ![1, 2, 5, 10].contains(saved.baseScore))
        _boardStyle = State(initialValue: MultiScoreboardStyle.fromMahjongColor(saved.tableOptions.color))
    }

    var body: some View {
        AdaptiveSetupDialogLayout(maxHeight: maxDialogHeight) {
            SetupDialogHeaderTitle(
                gameType: .mahjong,
                fallbackEmoji: "🀄",
                title: entry.title,
                titleAccessibilityIdentifier: "mahjong_setup_title"
            )
        } content: { maxContentHeight in
            ScrollViewReader { scrollProxy in
                SetupDialogForm(maxHeight: maxContentHeight) {
                    VStack(alignment: .leading, spacing: Theme.md) {
                        modeSegment

                        if isRoomMode && joiningRoom {
                            MahjongJoinFieldsView(
                                code: $joinCode,
                                seat: $joinSeat,
                                dark: false,
                                onScanTap: { showQRScanner = true },
                                onSubmitJoin: confirmPrimaryAction
                            )
                            roomQuickLinks
                        } else {
                            if isRoomMode {
                                roomQuickLinks
                            }
                            if !isRoomMode {
                                seatNameFields
                            }
                            baseScoreSection
                            moreRulesRow
                        }
                    }
                    .padding(.horizontal, Theme.lg)
                }
                .scrollDismissesKeyboard(.interactively)
                .task(id: MahjongSetupFieldScrollTarget(fieldID: focusedSetupFieldID, viewportHeight: maxContentHeight)) {
                    guard let fieldID = focusedSetupFieldID else { return }
                    // A keyboard resize can finish after the initial focus request.
                    // Restart when the viewport changes so the editor stays fully visible.
                    do {
                        try await Task.sleep(for: .milliseconds(350))
                    } catch {
                        return
                    }
                    guard focusedSetupFieldID == fieldID else { return }
                    withAnimation(.easeOut(duration: 0.2)) {
                        scrollProxy.scrollTo(fieldID, anchor: .center)
                    }
                }
            }
        } actions: {
            VStack(spacing: Theme.sm) {
                if !(isRoomMode && joiningRoom) {
                    boardStyleRow
                }
                actionButtons
            }
            .padding(.horizontal, Theme.lg)
            .padding(.top, Theme.sm)
            .padding(.bottom, Theme.md)
            .background(Theme.dialogSurfaceBackground)
        }
        .sheet(isPresented: $showStylePicker) {
            MultiScoreboardStylePicker(
                style: $boardStyle,
                previewLayout: .mahjongFourSeat
            )
        }
        .sheet(isPresented: $showRuleEditor) {
            MahjongRuleEditorSheet(
                initial: currentResolvedSetup(),
                isRoom: isRoomMode,
                onSave: { updated in
                    setup = updated
                    showRuleEditor = false
                }
            )
        }
        .sheet(isPresented: Binding(
            get: { activeCommonNameIndex != nil },
            set: { if !$0 { activeCommonNameIndex = nil } }
        )) {
            if let index = activeCommonNameIndex {
                CommonNameSelectorDialog(
                    nameType: .player,
                    useCardPlayerLabel: true
                ) { name in
                    if playerNames.indices.contains(index) {
                        playerNames[index] = name
                    }
                    activeCommonNameIndex = nil
                }
            }
        }
        .sheet(isPresented: $showQRScanner) {
            QRScanSheet(
                hint: NSLocalizedString("mahjong_scan_room_qr_hint", value: "扫描麻将房间二维码", comment: ""),
                prefersPhotoValue: { parseMahjongRoomQRCode($0) != nil }
            ) { raw in
                showQRScanner = false
                if let code = parseMahjongRoomQRCode(raw) {
                    joinCode = code
                    confirmPrimaryAction()
                }
            }
        }
    }

    /// 本机与房间各自维护独立草稿：切到房间时回到房间默认规则（不继承单机配置），
    /// 切回本机时恢复原单机草稿，避免把血战/普通单机记忆写进房间或反向污染单机偏好。
    private func switchDraft(to mode: PlayMode) {
        switch mode {
        case .room:
            if localDraft == nil {
                localDraft = LocalDraft(
                    setup: setup,
                    playerNames: playerNames,
                    baseScoreText: baseScoreText,
                    baseCustomSelected: baseCustomSelected
                )
            }
            let room = createMahjongTableSetup(
                ruleset: ruleset,
                room: true,
                seatNames: MahjongSetupMemory.localizedDefaultSeats()
            )
            setup = room
            playerNames = room.playerNames
            baseScoreText = String(room.baseScore)
            baseCustomSelected = ![1, 2, 5, 10].contains(room.baseScore)
        case .local:
            guard let draft = localDraft else { return }
            setup = draft.setup
            playerNames = draft.playerNames
            baseScoreText = draft.baseScoreText
            baseCustomSelected = draft.baseCustomSelected
            localDraft = nil
        }
    }

    private var modeSegment: some View {
        Picker("", selection: $playMode) {
            Text(NSLocalizedString("mahjong_mode_local", value: "本机记分", comment: "")).tag(PlayMode.local)
            Text(NSLocalizedString("mahjong_mode_room", value: "四人房间", comment: "")).tag(PlayMode.room)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier("mahjong_setup_mode_picker")
        .onChange(of: playMode) { _, mode in
            if mode == .local {
                joiningRoom = false
            }
            switchDraft(to: mode)
        }
    }

    private var roomQuickLinks: some View {
        HStack(spacing: Theme.sm) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    joiningRoom.toggle()
                }
            } label: {
                Text(joiningRoom
                     ? NSLocalizedString("mahjong_create_room_instead", value: "返回创建房间", comment: "")
                     : NSLocalizedString("mahjong_have_room_join", value: "已有房间？立即加入", comment: ""))
                    .font(SetupTokens.detailSelected)
                    .foregroundStyle(Theme.accentForeground)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: Theme.sm, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("mahjong_setup_toggle_join")

            Button {
                let color = boardStyle.mahjongColorString
                MahjongSetupMemory.updateColor(color, for: ruleset)
                onLaunch(.myRooms(color: color))
            } label: {
                Text(NSLocalizedString("mahjong_my_rooms", value: "我的房间", comment: ""))
                    .font(SetupTokens.detailSelected)
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, Theme.md)
                    .frame(height: 36)
                    .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: Theme.sm, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("mahjong_setup_my_rooms")
        }
    }

    private var seatNameFields: some View {
        let winds = MahjongSetupMemory.localizedDefaultSeats()
        return VStack(spacing: Theme.sm) {
            ForEach(0..<4, id: \.self) { index in
                let fieldID = "mahjong_setup_seat_\(index)"
                InlineCommonNameTextField(
                    placeholder: winds[index],
                    text: Binding(
                        get: { playerNames.indices.contains(index) ? playerNames[index] : winds[index] },
                        set: { value in
                            if playerNames.indices.contains(index) {
                                playerNames[index] = value
                            }
                        }
                    ),
                    onChevronTap: { activeCommonNameIndex = index },
                    pickerTitle: NameType.player.pickerTitle(useCardPlayerLabel: true),
                    leadingLabel: winds[index],
                    onFocusChange: { focused in
                        if focused {
                            focusedSetupFieldID = fieldID
                        } else if focusedSetupFieldID == fieldID {
                            focusedSetupFieldID = nil
                        }
                    }
                )
                .accessibilityIdentifier("mahjong_setup_seat_\(index)")
                .id(fieldID)
            }
        }
    }

    private var baseScoreSection: some View {
        VStack(alignment: .leading, spacing: SetupDialogFieldMetrics.labelGap) {
            Text(NSLocalizedString("mahjong_base_score", value: "底分", comment: ""))
                .setupFieldLabel()
            HStack(spacing: Theme.sm) {
                ForEach(basePresets, id: \.self) { value in
                    let selected = !baseCustomSelected && Int(baseScoreText) == value
                    Button {
                        baseCustomSelected = false
                        baseScoreText = String(value)
                        if focusedSetupFieldID == "mahjong_base_score" {
                            focusedSetupFieldID = nil
                        }
                    } label: {
                        Text("\(value)")
                            .setupChoiceText(selected: selected)
                            .frame(maxWidth: .infinity)
                            .frame(height: SetupDialogFieldMetrics.choiceHeight)
                            .background(selected ? Theme.primary : Theme.dialogControlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("mahjong_setup_base_\(value)")
                }

                if baseCustomSelected {
                    TextField(NSLocalizedString("custom", value: "自定义", comment: ""), text: $baseScoreText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.center)
                        .font(SetupTokens.label)
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 72, height: SetupDialogFieldMetrics.choiceHeight)
                        .background(Theme.dialogControlBackground)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                        .focused($baseScoreFocused)
                        .onChange(of: baseScoreFocused) { _, focused in
                            if focused {
                                focusedSetupFieldID = "mahjong_base_score"
                            } else if focusedSetupFieldID == "mahjong_base_score" {
                                focusedSetupFieldID = nil
                            }
                        }
                        .onChange(of: baseScoreText) { _, newValue in
                            let filtered = String(newValue.filter(\.isNumber).prefix(6))
                            if filtered != newValue { baseScoreText = filtered }
                        }
                        .accessibilityIdentifier("mahjong_setup_base_custom_field")
                } else {
                    Button {
                        baseCustomSelected = true
                        baseScoreText = ""
                        focusedSetupFieldID = "mahjong_base_score"
                    } label: {
                        Image(systemName: "pencil")
                            .font(SetupTokens.rowTitle)
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: SetupDialogFieldMetrics.choiceHeight, height: SetupDialogFieldMetrics.choiceHeight)
                            .background(Theme.dialogControlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(NSLocalizedString("custom", value: "自定义", comment: ""))
                    .accessibilityIdentifier("mahjong_setup_base_custom")
                }
            }
        }
        .id("mahjong_base_score")
    }

    private var moreRulesRow: some View {
        Button { showRuleEditor = true } label: {
            HStack(spacing: Theme.sm) {
                Text(NSLocalizedString("mahjong_more_rules", value: "更多规则", comment: ""))
                    .setupFieldLabel()
                Spacer(minLength: Theme.sm)
                Text(ruleSummaryText)
                    .font(SetupTokens.detail)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                Image(systemName: "chevron.forward")
                    .font(SetupTokens.captionSelected)
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(minHeight: SetupDialogFieldMetrics.choiceHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mahjong_setup_more_rules")
    }

    private var ruleSummaryText: String {
        let capText: String
        if setup.cap.mode == .none {
            capText = NSLocalizedString("mahjong_no_cap", value: "不封顶", comment: "")
        } else {
            capText = "\(setup.cap.value)\(mahjongTierUnit(setup.fanModel))"
        }
        let dealerText = setup.dealerRule == .rotateEachHand
            ? NSLocalizedString("mahjong_dealer_rotate", value: "每手轮庄", comment: "")
            : (ruleset == .sichuanBloodBattle && !isRoomMode
               ? NSLocalizedString("mahjong_dealer_first_win", value: "首胡坐庄", comment: "")
               : NSLocalizedString("mahjong_dealer_win_stay", value: "庄胡连庄", comment: ""))
        return "\(capText) · \(dealerText)"
    }

    private var boardStyleRow: some View {
        Button { showStylePicker = true } label: {
            HStack(spacing: Theme.sm) {
                Text(NSLocalizedString("multi_score_style", comment: "Scoreboard style"))
                    .setupFieldLabel()
                Spacer(minLength: Theme.sm)
                if boardStyle.mode == .solid {
                    Circle()
                        .fill(Color(hex: boardStyle.solidColor.hex))
                        .frame(width: SetupTokens.accessoryIcon, height: SetupTokens.accessoryIcon)
                        .overlay(Circle().strokeBorder(SetupTokens.subtleBorder, lineWidth: SetupTokens.hairline))
                        .accessibilityHidden(true)
                }
                Text(boardStyle.mode.title)
                    .foregroundStyle(Theme.textSecondary)
                Image(systemName: "chevron.forward")
                    .font(SetupTokens.captionSelected)
                    .foregroundStyle(Theme.textSecondary)
            }
            .font(SetupTokens.label)
            .frame(minHeight: SetupDialogFieldMetrics.numberSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mahjong_setup_style")
    }

    private var actionButtons: some View {
        HStack(spacing: Theme.md) {
            Button(action: onCancel) {
                Text(NSLocalizedString("cancel", comment: "Cancel"))
                    .font(SetupDialogActionMetrics.cancelFont)
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: SetupTokens.cancelWidth, height: SetupDialogActionMetrics.height)
                    .background(Theme.dialogControlBackground)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)

            Button(action: confirmPrimaryAction) {
                Text(primaryButtonTitle)
                    .font(SetupDialogActionMetrics.confirmFont)
                    .foregroundStyle(canConfirm ? Theme.textOnPrimary : Theme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: SetupDialogActionMetrics.height)
                    .background(canConfirm ? Theme.primary : Theme.dialogControlBackground)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!canConfirm)
            .accessibilityIdentifier("mahjong_setup_confirm")
        }
    }

    private var primaryButtonTitle: String {
        if !isRoomMode {
            return NSLocalizedString("start_game", comment: "Start Game")
        }
        if joiningRoom {
            return NSLocalizedString("mahjong_join_room", value: "加入房间", comment: "")
        }
        return NSLocalizedString("mahjong_create_room", value: "创建房间", comment: "")
    }

    private var canConfirm: Bool {
        if isRoomMode && joiningRoom {
            return mahjongJoinCommand(code: joinCode, seat: joinSeat) != nil
        }
        guard let base = Int(baseScoreText), base >= 1, base <= 999_999 else { return false }
        return true
    }

    private func currentResolvedSetup() -> MahjongSetupResult {
        let winds = MahjongSetupMemory.localizedDefaultSeats()
        let finalNames = (0..<4).map { idx -> String in
            let raw = playerNames.indices.contains(idx) ? playerNames[idx].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            return raw.isEmpty ? winds[idx] : raw
        }
        var next = setup
        next.ruleset = ruleset
        next.playerNames = finalNames
        next.baseScore = max(1, Int(baseScoreText) ?? 1)
        next.tableOptions.color = boardStyle.mahjongColorString
        return normalizeMahjongSetup(next, defaultSeatNames: winds)
    }

    private func confirmPrimaryAction() {
        guard canConfirm else { return }
        let color = boardStyle.mahjongColorString
        if isRoomMode && joiningRoom {
            MahjongSetupMemory.updateColor(color, for: ruleset)
            onLaunch(.joinRoom(code: joinCode.trimmingCharacters(in: .whitespacesAndNewlines), seat: joinSeat, color: color))
            return
        }
        let resolved = currentResolvedSetup()
        if isRoomMode {
            // 建房使用独立房间规则，仅同步牌桌配色，不覆盖本机单机的持久化规则。
            MahjongSetupMemory.updateColor(color, for: ruleset)
            onLaunch(.createRoom(resolved, color: color))
        } else {
            MahjongSetupMemory.save(resolved)
            Task {
                for name in resolved.playerNames {
                    await commonNamesManager.saveNameIfNeeded(name, .player)
                }
            }
            onLaunch(.local(resolved))
        }
    }
}

// MARK: - Join Fields (Reusable in Setup & Room Retry)

struct MahjongJoinFieldsView: View {
    @Binding var code: String
    @Binding var seat: Int
    var dark: Bool = false
    var onScanTap: () -> Void
    var onSubmitJoin: () -> Void

    private var seatLabels: [String] {
        [
            NSLocalizedString("mahjong_seat_auto", value: "自动", comment: ""),
            NSLocalizedString("mahjong_seat_2", value: "2 号", comment: ""),
            NSLocalizedString("mahjong_seat_3", value: "3 号", comment: ""),
            NSLocalizedString("mahjong_seat_4", value: "4 号", comment: "")
        ]
    }

    var body: some View {
        VStack(spacing: Theme.md) {
            TextField(
                NSLocalizedString("mahjong_room_code_placeholder", value: "输入 6 位房间码", comment: ""),
                text: $code
            )
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .font(.system(size: 20, weight: .semibold, design: .monospaced))
            .foregroundStyle(dark ? Color.white : Theme.textPrimary)
            .frame(height: 48)
            .background(dark ? Color.white.opacity(0.12) : Theme.dialogControlBackground)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .onChange(of: code) { _, newValue in
                let filtered = String(newValue.filter(\.isNumber).prefix(6))
                if filtered != newValue { code = filtered }
            }
            .onSubmit {
                if code.count == 6 { onSubmitJoin() }
            }
            .accessibilityIdentifier("mahjong_room_code_input")

            Button(action: onScanTap) {
                Label(
                    NSLocalizedString("mahjong_scan_to_join", value: "扫码加入", comment: ""),
                    systemImage: "qrcode.viewfinder"
                )
                .font(SetupTokens.label)
                .foregroundStyle(dark ? Color.white : Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(dark ? Color.white.opacity(0.12) : Theme.dialogControlBackground, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("mahjong_room_scan_button")

            VStack(alignment: .leading, spacing: Theme.sm) {
                Text(NSLocalizedString("mahjong_my_seat", value: "我的座位", comment: ""))
                    .font(SetupDialogFieldMetrics.labelFont)
                    .foregroundStyle(dark ? Color.white.opacity(0.7) : SetupDialogFieldMetrics.labelColor)
                HStack(spacing: 6) {
                    ForEach(0..<4, id: \.self) { index in
                        let selected = seat == index
                        Button { seat = index } label: {
                            Text(seatLabels[index])
                                .font(SetupDialogFieldMetrics.choiceFont(selected: selected))
                                .foregroundStyle(selected ? Theme.textOnPrimary : (dark ? Color.white : Theme.textPrimary))
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(selected ? Theme.primary : (dark ? Color.white.opacity(0.12) : Theme.dialogControlBackground))
                                .clipShape(RoundedRectangle(cornerRadius: Theme.sm, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("mahjong_room_seat_\(index)")
                    }
                }
            }
        }
    }
}

// MARK: - More Rules Sub-Sheet

struct MahjongRuleEditorSheet: View {
    let initial: MahjongSetupResult
    let isRoom: Bool
    let onSave: (MahjongSetupResult) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var dealerRule: MahjongDealerRule
    @State private var firstDealer: Int
    @State private var stayOnDraw: Bool
    @State private var capValue: Int // -1 = unlimited
    @State private var additiveFan: Bool
    @State private var selfMode: MahjongSelfMode
    @State private var rounds: Int
    @State private var kongMode: MahjongKongMode
    @State private var kongs: [Int]
    @State private var startScoreText: String
    @State private var startCustom: Bool

    private var isBlood: Bool { initial.ruleset == .sichuanBloodBattle }
    private let startPresets = [0, 100, 500, 1000]

    init(initial: MahjongSetupResult, isRoom: Bool, onSave: @escaping (MahjongSetupResult) -> Void) {
        self.initial = initial
        self.isRoom = isRoom
        self.onSave = onSave
        let blood = initial.ruleset == .sichuanBloodBattle
        let options = mahjongTableOptions(sichuan: blood, raw: initial.tableOptions)
        _dealerRule = State(initialValue: initial.dealerRule)
        _firstDealer = State(initialValue: initial.initialDealerIndex)
        _stayOnDraw = State(initialValue: options.stayOnDraw)
        _capValue = State(initialValue: initial.cap.mode == .none ? -1 : initial.cap.value)
        _additiveFan = State(initialValue: initial.fanModel == .additive)
        _selfMode = State(initialValue: options.selfMode)
        _kongMode = State(initialValue: isRoom ? .fixed : options.kongMode)
        _kongs = State(initialValue: options.kongs)
        let r: Int = {
            switch initial.matchLength {
            case .free: return 0
            case .eastOnly: return 1
            case .hanchan: return 2
            case .custom: return initial.customRounds ?? 4
            }
        }()
        _rounds = State(initialValue: r)
        _startScoreText = State(initialValue: String(initial.startScore))
        _startCustom = State(initialValue: ![0, 100, 500, 1000].contains(initial.startScore))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ruleChoiceRow(
                        title: NSLocalizedString("mahjong_dealer_rule", value: "坐庄方式", comment: ""),
                        options: [
                            (isBlood && !isRoom)
                                ? NSLocalizedString("mahjong_dealer_first_win", value: "首胡坐庄", comment: "")
                                : NSLocalizedString("mahjong_dealer_win_stay", value: "庄胡连庄", comment: ""),
                            NSLocalizedString("mahjong_dealer_rotate", value: "每手轮庄", comment: "")
                        ],
                        selectedIndex: dealerRule == .rotateEachHand ? 1 : 0
                    ) { idx in
                        if idx == 1 {
                            dealerRule = .rotateEachHand
                            if isRoom { stayOnDraw = false }
                        } else {
                            dealerRule = (isBlood && !isRoom) ? .firstWin : .dealerWinOrDrawStays
                            if isRoom { stayOnDraw = true }
                        }
                    }

                    ruleChoiceRow(
                        title: NSLocalizedString("mahjong_first_dealer", value: "首局庄家", comment: ""),
                        options: initial.playerNames,
                        selectedIndex: firstDealer
                    ) { firstDealer = $0 }

                    if !isRoom {
                        ruleChoiceRow(
                            title: NSLocalizedString("mahjong_after_draw", value: "流局后", comment: ""),
                            options: [
                                NSLocalizedString("mahjong_keep_dealer", value: "连庄", comment: ""),
                                NSLocalizedString("mahjong_next_dealer", value: "下家坐庄", comment: "")
                            ],
                            selectedIndex: stayOnDraw ? 0 : 1
                        ) { stayOnDraw = ($0 == 0) }
                    }

                    let capOptions = isBlood ? [2, 3, 4, 5, 6] : [-1, 2, 3, 4, 5, 6]
                    ruleChoiceRow(
                        title: NSLocalizedString("mahjong_fan_cap", value: "封顶番数", comment: ""),
                        options: capOptions.map { $0 < 0 ? NSLocalizedString("mahjong_no_cap", value: "不封顶", comment: "") : "\($0)" },
                        selectedIndex: capOptions.firstIndex(of: capValue) ?? 0
                    ) { capValue = capOptions[$0] }

                    if !isBlood {
                        ruleChoiceRow(
                            title: NSLocalizedString("mahjong_fan_scoring", value: "计番方式", comment: ""),
                            options: [
                                NSLocalizedString("mahjong_fan_exponential", value: "翻倍 (底×2ⁿ)", comment: ""),
                                NSLocalizedString("mahjong_fan_additive", value: "累加 (底×n)", comment: "")
                            ],
                            selectedIndex: additiveFan ? 1 : 0
                        ) { additiveFan = ($0 == 1) }
                    }

                    if !isRoom {
                        let selfOptions: [MahjongSelfMode] = isBlood ? [.base, .fan, .plain] : [.plain, .base, .fan]
                        ruleChoiceRow(
                            title: NSLocalizedString("mahjong_self_draw_rule", value: "自摸加分", comment: ""),
                            options: selfOptions.map { mode in
                                switch mode {
                                case .plain: return NSLocalizedString("mahjong_self_plain", value: "不加", comment: "")
                                case .base: return NSLocalizedString("mahjong_self_bonus_base", value: "加底", comment: "")
                                case .fan: return NSLocalizedString("mahjong_self_bonus_fan", value: "加番", comment: "")
                                }
                            },
                            selectedIndex: selfOptions.firstIndex(of: selfMode) ?? 0
                        ) { selfMode = selfOptions[$0] }
                    }

                    if !isBlood {
                        let roundOptions = [0, 1, 2, 4]
                        ruleChoiceRow(
                            title: NSLocalizedString("mahjong_rounds", value: "圈数", comment: ""),
                            options: [
                                NSLocalizedString("mahjong_unlimited", value: "不限", comment: ""),
                                NSLocalizedString("mahjong_1_round", value: "一圈", comment: ""),
                                NSLocalizedString("mahjong_2_rounds", value: "两圈", comment: ""),
                                NSLocalizedString("mahjong_4_rounds", value: "四圈", comment: "")
                            ],
                            selectedIndex: roundOptions.firstIndex(of: rounds) ?? 0
                        ) { rounds = roundOptions[$0] }
                    }

                    if !isRoom {
                        let kongModes: [MahjongKongMode] = [.none, .fixed, .fan]
                        ruleChoiceRow(
                            title: NSLocalizedString("mahjong_kong_scoring", value: "杠分方式", comment: ""),
                            options: [
                                NSLocalizedString("mahjong_no_points", value: "不计分", comment: ""),
                                NSLocalizedString("mahjong_kong_mode_fixed", value: "固定倍数", comment: ""),
                                NSLocalizedString("mahjong_kong_mode_fan", value: "杠加番", comment: "")
                            ],
                            selectedIndex: kongModes.firstIndex(of: kongMode) ?? 1
                        ) { idx in
                            let nextMode = kongModes[idx]
                            if nextMode != kongMode {
                                kongMode = nextMode
                                kongs = defaultMahjongKongs(sichuan: isBlood, mode: nextMode)
                            }
                        }
                    }

                    if isRoom || kongMode != .none {
                        kongRatesSection
                    }

                    startScoreSection
                }
                .padding(Theme.lg)
            }
            .background(Theme.dialogSurfaceBackground)
            .navigationTitle(NSLocalizedString("mahjong_more_rules", value: "更多规则", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("cancel", comment: "")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(NSLocalizedString("save", value: "保存", comment: "")) { commitSave() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func ruleChoiceRow(
        title: String,
        options: [String],
        selectedIndex: Int,
        onSelect: @escaping (Int) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: SetupDialogFieldMetrics.labelGap) {
            Text(title).setupFieldLabel()
            HStack(spacing: options.count >= 5 ? 5 : 8) {
                ForEach(options.indices, id: \.self) { index in
                    let selected = index == selectedIndex
                    Button { onSelect(index) } label: {
                        Text(options[index])
                            .setupChoiceText(selected: selected)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity)
                            .frame(height: SetupDialogFieldMetrics.choiceHeight)
                            .background(selected ? Theme.primary : Theme.dialogControlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var kongRatesSection: some View {
        let labels = [
            isBlood
                ? NSLocalizedString("mahjong_kong_direct", value: "直杠", comment: "")
                : NSLocalizedString("mahjong_kong_exposed", value: "明杠", comment: ""),
            NSLocalizedString("mahjong_kong_added", value: "补杠", comment: ""),
            NSLocalizedString("mahjong_kong_concealed", value: "暗杠", comment: "")
        ]
        let unit = (!isRoom && kongMode == .fan)
            ? NSLocalizedString("mahjong_unit_fan", value: "番", comment: "")
            : NSLocalizedString("mahjong_unit_times", value: "倍", comment: "")

        return VStack(alignment: .leading, spacing: Theme.sm) {
            Text((!isRoom && kongMode == .fan)
                 ? NSLocalizedString("mahjong_kong_fan_title", value: "杠加番数", comment: "")
                 : NSLocalizedString("mahjong_kong_multipliers", value: "杠分倍数", comment: ""))
                .setupFieldLabel()
            ForEach(0..<3, id: \.self) { idx in
                HStack {
                    Text(labels[idx])
                        .font(SetupTokens.label)
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    HStack(spacing: 10) {
                        Button {
                            if kongs[idx] > 0 { kongs[idx] -= 1 }
                        } label: {
                            Image(systemName: "minus")
                                .frame(width: 34, height: 34)
                                .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: Theme.sm))
                        }
                        .buttonStyle(.plain)
                        .disabled(kongs[idx] <= 0)

                        Text("\(kongs[idx])\(unit)")
                            .font(.subheadline.weight(.medium).monospacedDigit())
                            .frame(minWidth: 48)

                        Button {
                            if kongs[idx] < 1000 { kongs[idx] += 1 }
                        } label: {
                            Image(systemName: "plus")
                                .frame(width: 34, height: 34)
                                .background(Theme.dialogControlBackground, in: RoundedRectangle(cornerRadius: Theme.sm))
                        }
                        .buttonStyle(.plain)
                        .disabled(kongs[idx] >= 1000)
                    }
                }
                .padding(.vertical, Theme.xs)
            }
        }
    }

    private var startScoreSection: some View {
        VStack(alignment: .leading, spacing: SetupDialogFieldMetrics.labelGap) {
            Text(NSLocalizedString("mahjong_starting_score", value: "起始分", comment: ""))
                .setupFieldLabel()
            HStack(spacing: 8) {
                ForEach(startPresets, id: \.self) { value in
                    let selected = !startCustom && Int(startScoreText) == value
                    Button {
                        startCustom = false
                        startScoreText = String(value)
                    } label: {
                        Text("\(value)")
                            .setupChoiceText(selected: selected)
                            .frame(maxWidth: .infinity)
                            .frame(height: SetupDialogFieldMetrics.choiceHeight)
                            .background(selected ? Theme.primary : Theme.dialogControlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                if startCustom {
                    TextField("0", text: $startScoreText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.center)
                        .font(SetupTokens.label)
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 72, height: SetupDialogFieldMetrics.choiceHeight)
                        .background(Theme.dialogControlBackground)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                        .onChange(of: startScoreText) { _, newValue in
                            let filtered = String(newValue.filter(\.isNumber).prefix(7))
                            if filtered != newValue { startScoreText = filtered }
                        }
                } else {
                    Button {
                        startCustom = true
                        startScoreText = ""
                    } label: {
                        Image(systemName: "pencil")
                            .frame(width: SetupDialogFieldMetrics.choiceHeight, height: SetupDialogFieldMetrics.choiceHeight)
                            .background(Theme.dialogControlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func commitSave() {
        let startScore = max(0, min(MahjongContract.maxScore, Int(startScoreText) ?? 0))
        let matchLength: MahjongMatchLength = {
            switch rounds {
            case 0: return .free
            case 1: return .eastOnly
            case 2: return .hanchan
            default: return .custom
            }
        }()
        let options = MahjongTableOptions(
            stayOnDraw: stayOnDraw,
            selfMode: selfMode,
            kongMode: isRoom ? .fixed : kongMode,
            kongs: kongs,
            color: initial.tableOptions.color
        )
        var next = initial
        next.initialDealerIndex = firstDealer
        next.dealerRule = dealerRule
        next.startScore = startScore
        next.cap = MahjongCapConfig(mode: capValue < 0 ? .none : .fan, value: max(0, capValue))
        next.fanModel = additiveFan ? .additive : .exponential
        next.matchLength = matchLength
        next.customRounds = rounds > 2 ? rounds : nil
        next.tableOptions = options
        onSave(normalizeMahjongSetup(next, defaultSeatNames: MahjongSetupMemory.localizedDefaultSeats()))
    }
}
