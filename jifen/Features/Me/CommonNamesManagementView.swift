import Combine
import LinkCore
import ScoreCore
import SwiftUI
import UIKit

extension NameType {
    func pickerTitle(useCardPlayerLabel: Bool = false) -> String {
        if self == .team { return NSLocalizedString("common_names_select_team", comment: "") }
        return useCardPlayerLabel ? NSLocalizedString("common_names_select_card_player", comment: "") :
            NSLocalizedString("select_player", comment: "")
    }

    var emptySelectionMessage: String {
        self == .team ? NSLocalizedString("common_teams_empty", comment: "") :
            NSLocalizedString("common_players_empty", comment: "")
    }

    var managementTitle: String {
        self == .team ? NSLocalizedString("roster_teams", comment: "") : NSLocalizedString("roster_players", comment: "")
    }
}

struct CommonNamesManagementView: View {
    @FocusState private var isEditorFocused: Bool

    let selectedType: NameType
    /// 斗地主 / UNO 等牌类从常用名选择器进入时使用「牌友」文案。
    var useCardPlayerLabel: Bool = false
    @State private var teams: [SavedTeamEntry] = []
    @State private var showingTeam: SavedTeamEntry?
    @State private var playerNames: [String] = []
    @State private var searchText = ""
    @State private var isEditMode = false
    @State private var selectedNames: Set<String> = []

    @State private var showCreateTeam = false
    @State private var createdTeam: SavedTeamEntry?
    @State private var showAddSheet = false
    @State private var showEditSheet = false
    @State private var showClearConfirm = false
    @State private var showBatchDeleteConfirm = false

    @State private var addInput = ""
    @State private var editingOriginalName: String?
    @State private var editInput = ""

    @State private var toastMessage = ""
    @State private var showToast = false

    private let manager = CommonNamesManager.shared

    private var currentNames: [String] {
        if selectedType == .team { return teams.map(\.name) }
        let identity = ParticipantIdentityStore.shared
        let mine = Set(identity.aliases.map(\.normalizedName) + [ParticipantIdentityRules.normalizedName(identity.currentName)])
        return playerNames.filter { !mine.contains(ParticipantIdentityRules.normalizedName($0)) }
    }

    private var filteredNames: [String] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return currentNames }
        if selectedType == .team {
            return teams.filter { TeamRosterRules.matchesTeam(name: $0.name, players: $0.players, query: query) }.map(\.name)
        }
        return currentNames.filter { $0.localizedCaseInsensitiveContains(query) }
    }

    private var isSearchActive: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isCardPlayerMode: Bool { useCardPlayerLabel && selectedType == .player }

    private var pageTitle: String {
        isCardPlayerMode ? NSLocalizedString("common_card_players_title", value: "牌友", comment: "") :
            selectedType.managementTitle
    }

    private var addTitle: String {
        isCardPlayerMode ? NSLocalizedString("common_names_add_card_player", value: "添加牌友", comment: "") :
            NSLocalizedString("common_names_add", value: "添加", comment: "")
    }

    private var currentTypeTitle: String {
        if isCardPlayerMode { return NSLocalizedString("common_card_players_title", value: "牌友", comment: "") }
        return selectedType == .team
            ? NSLocalizedString("common_names_team", value: "队伍名称", comment: "")
            : NSLocalizedString("common_names_player", value: "选手名称", comment: "")
    }

    private var allFilteredSelected: Bool {
        !filteredNames.isEmpty && selectedNames.isSuperset(of: filteredNames)
    }

    private var showFloatingAdd: Bool {
        !isEditMode && !isSearchActive && !showAddSheet && !showEditSheet
    }

    private var showsBatchEditBar: Bool {
        isEditMode && !filteredNames.isEmpty && !isSearchActive
    }

    var body: some View {
        ZStack {
            Theme.backgroundColor.ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    if filteredNames.isEmpty && (selectedType == .team || isEditMode || isSearchActive) {
                        emptyState
                    } else {
                        namesList
                    }
                }
                .frame(
                    maxWidth: CommonDataManagementChrome.contentMaxWidth,
                    maxHeight: .infinity
                )
                .overlay(alignment: .bottom) {
                    if showFloatingAdd {
                        CommonDataFloatingAddButton(
                            title: addTitle
                        ) {
                            if selectedType == .team { showCreateTeam = true } else { openAddSheet() }
                        }
                        .accessibilityIdentifier(selectedType == .team ? "create_team" : "add_player")
                        .padding(.bottom, Theme.spacing)
                    }
                }

                if showsBatchEditBar {
                    CommonDataBatchEditBar(
                        allSelected: allFilteredSelected,
                        selectedCount: selectedNames.count,
                        onToggleSelectAll: toggleSelectAll,
                        onDelete: { showBatchDeleteConfirm = true }
                    )
                }
            }
            .expandedPhonePageContent(existingHorizontalInset: Theme.md)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if showToast {
                VStack {
                    Spacer()
                    ToastView(message: toastMessage)
                        .transition(.opacity)
                        .padding(.bottom, showFloatingAdd || showsBatchEditBar ? 96 : 28)
                }
            }
        }
        .navigationTitle(pageTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .appAnalyticsScreen(.commonNamesPage)
        .systemSearchable(
            text: $searchText,
            prompt: selectedType == .team ? NSLocalizedString("roster_search", comment: "") :
                (isCardPlayerMode ? NSLocalizedString("common_card_players_search", value: "搜索牌友", comment: "") :
                    NSLocalizedString("common_names_search_placeholder", comment: "")),
            isEnabled: !isEditMode
        )
        .toolbar { toolbarContent }
        .onAppear {
            reload()
            CommonDataCloudSyncManager.shared.appBecameActive()
        }
        .onReceive(NotificationCenter.default.publisher(for: .commonNamesDidChange).receive(on: RunLoop.main)) { _ in reload() }
        .navigationDestination(item: $showingTeam) { team in
            TeamRosterView(team: team)
        }
        .onChange(of: isEditMode) { _, editing in
            if !editing {
                selectedNames.removeAll()
            } else {
                searchText = ""
            }
        }
        .alert(
            NSLocalizedString("common_names_clear_current", value: "清空当前分类", comment: ""),
            isPresented: $showClearConfirm
        ) {
            Button(NSLocalizedString("cancel", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("clear", value: "清空", comment: ""), role: .destructive) {
                manager.clearNames(type: selectedType)
                trackNameForm(action: "clear", result: .success)
                reload()
                selectedNames.removeAll()
                isEditMode = false
            }
        } message: {
            Text(String(format: NSLocalizedString(
                "common_names_clear_current_message",
                value: "将清空%@的所有常用名称，此操作无法撤销。",
                comment: ""
            ), currentTypeTitle))
        }
        .alert(
            NSLocalizedString("delete", value: "删除", comment: ""),
            isPresented: $showBatchDeleteConfirm
        ) {
            Button(NSLocalizedString("cancel", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("delete", value: "删除", comment: ""), role: .destructive) {
                deleteSelected()
            }
        } message: {
            Text(String.localizedStringWithFormat(NSLocalizedString(
                "common_names_batch_delete_confirm",
                value: "确认删除选中的 %d 个名称？",
                comment: ""
            ), selectedNames.count))
        }
        .sheet(isPresented: $showCreateTeam, onDismiss: {
            if let createdTeam {
                reload()
                showingTeam = createdTeam
                self.createdTeam = nil
            }
        }) {
            TeamRosterAddView(team: nil) { createdTeam = $0 }
        }
        .sheet(isPresented: $showAddSheet) {
            addSheet
        }
        .sheet(isPresented: $showEditSheet) {
            editSheet
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if isEditMode {
                Button(NSLocalizedString("done", comment: "")) {
                    isEditMode = false
                }
                .foregroundColor(Theme.accentForeground)
            } else if !currentNames.isEmpty || selectedType == .team {
                Menu {
                    if selectedType == .team {
                        Button("common_names_batch_add", systemImage: "plus") { openAddSheet() }
                    }
                    Button {
                        isEditMode = true
                    } label: {
                        Label(NSLocalizedString("edit", comment: ""), systemImage: "pencil")
                    }
                    .disabled(filteredNames.isEmpty)
                    Button(role: .destructive) {
                        showClearConfirm = true
                    } label: {
                        Label {
                            Text(NSLocalizedString("common_names_clear_current", value: "清空当前分类", comment: ""))
                        } icon: {
                            Image(uiImage: Theme.redTrashIcon)
                        }
                    }.disabled(currentNames.isEmpty)
                } label: {
                    Image(systemName: "ellipsis")
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: Theme.md) {
            Spacer()
            EmptyStateCourtIcon(size: 44)
            Text(!isSearchActive
                 ? (isCardPlayerMode
                    ? NSLocalizedString("common_card_players_empty", value: "暂无常用牌友", comment: "")
                    : selectedType.emptySelectionMessage)
                 : NSLocalizedString("common_names_no_search_results", value: "无搜索结果", comment: ""))
                .font(.system(size: 15))
                .foregroundColor(Theme.textSecondary)
            if !isSearchActive && !isEditMode {
                Text(isCardPlayerMode
                    ? NSLocalizedString("common_names_card_empty_hint",
                                        value: "添加常用牌友后，下次即可快速选择。", comment: "")
                    : NSLocalizedString(
                        "common_names_management_empty_hint",
                        value: "在首页的「选手」或「队伍」中添加后，下次计分时就能快速选择。",
                        comment: ""
                    ))
                .font(.system(size: 13))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Theme.lg)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var namesList: some View {
        ScrollView {
            LazyVStack(spacing: CommonDataManagementChrome.listSpacing) {
                if selectedType == .player && !isEditMode && !isSearchActive {
                    ParticipantAssociatedNamesSection()
                }
                ForEach(filteredNames, id: \.self) { name in
                    nameRow(name)
                }
            }
            .padding(.horizontal, Theme.md)
            .padding(.top, Theme.sm)
            // 悬浮按钮会盖住列表底部，留出可滚动穿透的余量
            .padding(.bottom, showFloatingAdd ? 88 : Theme.md)
        }
    }

    private func nameRow(_ name: String) -> some View {
        HStack(spacing: 0) {
            if isEditMode {
                Button {
                    toggleSelection(name)
                } label: {
                    Image(systemName: selectedNames.contains(name) ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundColor(selectedNames.contains(name) ? Theme.accentForeground : Theme.textSecondary)
                        .frame(width: 44, height: 48)
                }
                .buttonStyle(.plain)
            }

            Button {
                if isEditMode {
                    toggleSelection(name)
                } else if selectedType == .team {
                    showingTeam = teams.first { $0.name == name }
                } else {
                    openEditSheet(name: name)
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: selectedType == .team ? "person.2" : "person")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(Theme.textSecondary)
                        .frame(width: 24)
                    Text(name)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(Theme.textPrimary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if selectedType == .team, let team = teams.first(where: { $0.name == name }) {
                        Text("\(team.players.count)/\(TeamRosterRules.maxTeamPlayers)")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(Theme.textSecondary)
                        if !isEditMode {
                            Image(systemName: "chevron.forward").foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
                .padding(.leading, isEditMode ? 8 : 16)
                .padding(.trailing, Theme.sm)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isEditMode {
                Button {
                    openEditSheet(name: name)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(Theme.accentForeground)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .padding(.trailing, Theme.xs)
            }
        }
        .commonDataListCardStyle()
        .contextMenu {
            if selectedType == .team && !isEditMode {
                Button { openEditSheet(name: name) } label: {
                    Label(NSLocalizedString("common_names_edit_title", comment: ""), systemImage: "pencil")
                }
            }
            if selectedType == .player && !isEditMode {
                NavigationLink {
                    HistoricalParticipantNamesView(initialName: name)
                } label: {
                    Label(identityText("associate_me", "关联为我"), systemImage: "person.crop.circle.badge.checkmark")
                }
            }
        }
    }

    private var addSheet: some View {
        NavigationStack {
            ZStack {
                Theme.dialogSurfaceBackground.ignoresSafeArea()
                VStack(spacing: 16) {
                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $addInput)
                            .font(.system(size: 16))
                            .foregroundColor(Theme.textPrimary)
                            .tint(Theme.accentColor)
                            .focused($isEditorFocused)
                            .padding(Theme.sm)
                            .frame(minHeight: 160)
                            .scrollContentBackground(.hidden)
                            .background(Theme.dialogControlBackground)
                            .cornerRadius(Theme.cornerRadius)

                        if addInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(NSLocalizedString(
                                "common_names_batch_hint",
                                value: "每行一个名称，或用逗号分隔",
                                comment: ""
                            ))
                            .font(.system(size: 14))
                            .foregroundColor(Theme.helperText)
                            .padding(.horizontal, 14)
                            .padding(.vertical, Theme.padding)
                            .allowsHitTesting(false)
                        }
                    }

                    Spacer()
                }
                .padding(Theme.padding)

                // 添加后 sheet 保持打开，Toast 需渲染在 sheet 内才可见
                // （对齐安卓：系统 Toast 覆盖在弹窗之上）
                if showToast {
                    VStack {
                        Spacer()
                        ToastView(message: toastMessage)
                            .transition(.opacity)
                            .padding(.bottom, Theme.padding)
                    }
                    .allowsHitTesting(false)
                }
            }
            .navigationTitle(addTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    ModalCloseButton {
                        closeAddSheet()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    let canAdd = !addInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    Button(NSLocalizedString("common_names_add", value: "添加", comment: "")) {
                        submitAddAndContinue()
                    }
                    .disabled(!canAdd)
                    .foregroundStyle(canAdd ? Theme.accentForeground : Theme.textSecondary)
                }
            }
            .onAppear {
                // 等 sheet 呈现动画（约 0.5s）完成后再聚焦，过早赋值会被动画吞掉
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                    isEditorFocused = true
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var editSheet: some View {
        NavigationStack {
            ZStack {
                Theme.dialogSurfaceBackground.ignoresSafeArea()
                VStack(spacing: 16) {
                    let editPlaceholder = selectedType == .team
                        ? NSLocalizedString("common_names_team_placeholder", value: "输入队伍名称", comment: "")
                        : (isCardPlayerMode
                            ? NSLocalizedString("common_names_card_player_placeholder", value: "输入牌友名称", comment: "")
                            : NSLocalizedString("common_names_player_placeholder", value: "输入选手名称", comment: ""))
                    TextField(
                        "",
                        text: $editInput,
                        prompt: Text(editPlaceholder).foregroundColor(Theme.helperText)
                    )
                    .font(.system(size: 16))
                    .foregroundColor(Theme.textPrimary)
                    .tint(Theme.accentColor)
                    .focused($isEditorFocused)
                    .padding(.horizontal, Theme.spacing)
                    .padding(.vertical, Theme.spacing)
                    .background(Theme.dialogControlBackground)
                    .cornerRadius(Theme.cornerRadius)
                    Spacer()
                }
                .padding(Theme.padding)
            }
            .navigationTitle(NSLocalizedString("common_names_edit_title", value: "编辑名称", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    ModalCloseButton {
                        closeEditSheet()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(NSLocalizedString("save", value: "保存", comment: "")) {
                        submitEdit()
                    }
                }
            }
            .onAppear {
                // 等 sheet 呈现动画（约 0.5s）完成后再聚焦，过早赋值会被动画吞掉
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                    isEditorFocused = true
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private func reload() {
        teams = selectedType == .team ? manager.teamEntries() : []
        playerNames = manager.getNames(type: .player)
        selectedNames = selectedNames.intersection(Set(currentNames))
        if currentNames.isEmpty {
            isEditMode = false
        }
    }

    private func openAddSheet() {
        addInput = ""
        showAddSheet = true
    }

    private func closeAddSheet() {
        isEditorFocused = false
        showAddSheet = false
        addInput = ""
    }

    private func submitAddAndContinue() {
        let names = CommonNamesBatchParser.parse(addInput)
        guard !names.isEmpty else {
            showMessage(NSLocalizedString("common_names_batch_empty", value: "请输入至少一个有效名称", comment: ""))
            return
        }
        let result = manager.addNamesBatch(names, type: selectedType)
        AppAnalytics.track(.commonDataAction, parameters: [
            .contentType: .string("common_name"),
            .actionName: .string("create"),
            .settingValue: .string(selectedType == .team ? "team" : "player"),
            .participantCount: .int(result.added),
            .result: .string(AnalyticsResult.success.rawValue)
        ])
        reload()
        addInput = ""
        if result.added == 1 && result.skipped == 0 {
            showMessage(NSLocalizedString("common_names_added", value: "已添加", comment: ""))
        } else {
            showMessage(String(format: NSLocalizedString(
                "common_names_batch_result",
                value: "已添加 %d 个，跳过 %d 个",
                comment: ""
            ), result.added, result.skipped))
        }
    }

    private func openEditSheet(name: String) {
        editingOriginalName = name
        editInput = name
        showEditSheet = true
    }

    private func closeEditSheet() {
        isEditorFocused = false
        showEditSheet = false
        editingOriginalName = nil
        editInput = ""
    }

    private func submitEdit() {
        guard let oldName = editingOriginalName else { return }
        do {
            try manager.updateName(oldName: oldName, newName: editInput, type: selectedType)
            trackNameForm(action: "update", result: .success)
            reload()
            closeEditSheet()
            showMessage(NSLocalizedString("common_names_updated", value: "已更新", comment: ""))
        } catch {
            trackNameForm(action: "update", result: .failed)
            handleError(error, fallback: NSLocalizedString("common_names_update_failed", value: "更新失败", comment: ""))
        }
    }

    private func toggleSelection(_ name: String) {
        if selectedNames.contains(name) {
            selectedNames.remove(name)
        } else {
            selectedNames.insert(name)
        }
    }

    private func toggleSelectAll() {
        if allFilteredSelected {
            selectedNames.subtract(filteredNames)
        } else {
            selectedNames.formUnion(filteredNames)
        }
    }

    private func deleteSelected() {
        let toDelete = selectedNames
        guard !toDelete.isEmpty else { return }
        let wasSelectAll = allFilteredSelected
        for name in toDelete {
            manager.removeName(name, type: selectedType)
        }
        AppAnalytics.track(.commonDataAction, parameters: [
            .contentType: .string("common_name"),
            .actionName: .string("delete"),
            .settingValue: .string(selectedType == .team ? "team" : "player"),
            .participantCount: .int(toDelete.count),
            .result: .string(AnalyticsResult.success.rawValue)
        ])
        selectedNames.removeAll()
        reload()
        if wasSelectAll {
            isEditMode = false
        }
        showMessage(NSLocalizedString("common_names_deleted", value: "已删除", comment: ""))
    }

    private func trackNameForm(action: String, result: AnalyticsResult) {
        AppAnalytics.track(.commonDataAction, parameters: [
            .contentType: .string("common_name"),
            .actionName: .string(action),
            .settingValue: .string(selectedType == .team ? "team" : "player"),
            .result: .string(result.rawValue)
        ])
    }

    private func handleError(_ error: Error, fallback: String) {
        if let commonError = error as? CommonNamesError {
            switch commonError {
            case .emptyName:
                showMessage(NSLocalizedString("common_names_empty_name", value: "名称不能为空", comment: ""))
            case .duplicateName:
                showMessage(NSLocalizedString("common_names_already_exists", value: "该名称已存在", comment: ""))
            case .nameNotFound:
                showMessage(fallback)
            }
            return
        }
        showMessage(fallback)
    }

    private func showMessage(_ message: String) {
        toastMessage = message
        withAnimation(.easeInOut(duration: 0.2)) {
            showToast = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation(.easeInOut(duration: 0.2)) {
                showToast = false
            }
        }
    }
}
