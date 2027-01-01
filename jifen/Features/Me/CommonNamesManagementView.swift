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
    @State private var showAddDialog = false
    @State private var showEditDialog = false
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

    private var addDialogTitle: String {
        isCardPlayerMode ? NSLocalizedString("common_names_add_card_player", value: "添加牌友", comment: "") :
            NSLocalizedString("common_players_add", value: "添加选手", comment: "")
    }

    private var floatingAddTitle: String {
        if selectedType == .team { return NSLocalizedString("roster_create", value: "新建队伍", comment: "") }
        return isCardPlayerMode ? NSLocalizedString("common_names_add_card_player", value: "添加牌友", comment: "") :
            NSLocalizedString("common_players_add", value: "添加选手", comment: "")
    }

    private var searchPrompt: String {
        if selectedType == .team {
            return NSLocalizedString("roster_search", value: "搜索队伍、选手或背号", comment: "")
        }
        return isCardPlayerMode ? NSLocalizedString("common_card_players_search", value: "搜索牌友", comment: "") :
            NSLocalizedString("common_players_search", value: "搜索选手", comment: "")
    }

    private var editPlaceholder: String {
        selectedType == .team
            ? NSLocalizedString("common_names_team_placeholder", value: "输入队伍名称", comment: "")
            : (isCardPlayerMode
                ? NSLocalizedString("common_names_card_player_placeholder", value: "输入牌友名称", comment: "")
                : NSLocalizedString("common_names_player_placeholder", value: "输入选手名称", comment: ""))
    }

    private var allFilteredSelected: Bool {
        !filteredNames.isEmpty && selectedNames.isSuperset(of: filteredNames)
    }

    private var showFloatingAdd: Bool {
        !isEditMode && !isSearchActive && !showAddDialog && !showEditDialog && !showCreateTeam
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
                            title: floatingAddTitle
                        ) {
                            if selectedType == .team { showCreateTeam = true } else { openAddDialog() }
                        }
                        .accessibilityIdentifier(selectedType == .team ? "create_team" : "add_player")
                        .padding(.bottom, Theme.spacing)
                    }
                }

                if showsBatchEditBar {
                    if selectedType == .team {
                        CommonDataTwoButtonBatchBar(
                            allSelected: allFilteredSelected,
                            destructiveTitle: NSLocalizedString("delete", comment: ""),
                            isDestructiveEnabled: !selectedNames.isEmpty,
                            onToggleSelectAll: toggleSelectAll,
                            onDestructive: { showBatchDeleteConfirm = true }
                        )
                    } else {
                        CommonDataBatchEditBar(
                            allSelected: allFilteredSelected,
                            selectedCount: selectedNames.count,
                            onToggleSelectAll: toggleSelectAll,
                            onDelete: { showBatchDeleteConfirm = true }
                        )
                    }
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
            prompt: searchPrompt,
            isEnabled: !isEditMode
        )
        .toolbar { toolbarContent }
        .onAppear {
            reload()
            CommonDataCloudSyncManager.shared.refreshOnPageAppear()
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
            NSLocalizedString("confirm_delete", value: "确认删除", comment: ""),
            isPresented: $showBatchDeleteConfirm
        ) {
            Button(NSLocalizedString("cancel", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("delete", value: "删除", comment: ""), role: .destructive) {
                deleteSelected()
            }
        } message: {
            Text(String.localizedStringWithFormat(NSLocalizedString(
                "common_names_batch_delete_confirm",
                value: "确定删除选中的 %d 项常用名称？",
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
        .fullScreenCover(isPresented: $showAddDialog) {
            addDialogCover
        }
        .fullScreenCover(isPresented: $showEditDialog) {
            editDialogCover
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
            } else if !currentNames.isEmpty {
                Button {
                    isEditMode = true
                } label: {
                    Image(systemName: "pencil")
                }
                .foregroundColor(Theme.accentForeground)
                .accessibilityLabel(NSLocalizedString("edit", comment: ""))
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            EmptyStateCourtIcon(size: 52)
            if isSearchActive {
                Text(NSLocalizedString("common_names_no_search_results", value: "没有找到匹配的名称", comment: ""))
                    .font(.system(size: selectedType == .team ? 16 : 14))
                    .foregroundStyle(selectedType == .team ? Theme.textPrimary : Theme.textSecondary)
            } else if selectedType == .team {
                Text(NSLocalizedString("common_teams_empty", value: "暂无队伍", comment: ""))
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.textPrimary)
                Text(NSLocalizedString("roster_empty_hint", value: "先保存队名，或一起录入选手名单。", comment: ""))
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Theme.lg)
            } else {
                Text(isCardPlayerMode
                     ? NSLocalizedString("common_card_players_empty", value: "暂无常用牌友", comment: "")
                     : selectedType.emptySelectionMessage)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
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
            .padding(.top, selectedType == .team && !isEditMode && !isSearchActive ? Theme.md : Theme.sm)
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

            HStack(spacing: 0) {
                Button {
                    if isEditMode {
                        toggleSelection(name)
                    } else if selectedType == .team {
                        showingTeam = teams.first { $0.name == name }
                    } else {
                        openEditDialog(name: name)
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: selectedType == .team ? "person.2" : "person")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundColor(Theme.accentForeground)
                            .frame(width: 24)
                        Text(name)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundColor(Theme.textPrimary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if selectedType == .team, let team = teams.first(where: { $0.name == name }) {
                            Text(team.players.isEmpty
                                 ? NSLocalizedString("roster_name_only", value: "仅队名", comment: "")
                                 : String.localizedStringWithFormat(
                                    NSLocalizedString("roster_count", value: "%d 人", comment: ""),
                                    team.players.count))
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.textSecondary)
                            if !isEditMode {
                                Image(systemName: "chevron.forward")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                    .padding(.leading, Theme.Inset.field)
                    .padding(.trailing, (!isEditMode && selectedType == .player) ? 0 : Theme.spacing)
                    .frame(minHeight: 64)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isEditMode {
                    Button {
                        openEditDialog(name: name)
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(Theme.accentForeground)
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, Theme.xs)
                } else if selectedType == .player {
                    Menu {
                        NavigationLink {
                            HistoricalParticipantNamesView(initialName: name)
                        } label: {
                            Label(identityText("associate_me", "关联为我"), systemImage: "person.crop.circle.badge.checkmark")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 18))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(Text(name + identityText("manage_alias", "，管理关联")))
                }
            }
            .commonDataListCardStyle()
        }
    }

    private var addDialogCover: some View {
        ZStack {
            CenteredSetupDialogContainer(onBackdropTap: closeAddDialog) { _ in
                CommonDataEntryDialog(
                    title: addDialogTitle,
                    text: $addInput,
                    placeholder: NSLocalizedString(
                        "common_names_batch_hint",
                        value: "可输入一个或多个名称：每行一个，或用逗号、空格分隔",
                        comment: ""
                    ),
                    multiline: true,
                    confirmTitle: NSLocalizedString("common_names_add", value: "添加", comment: ""),
                    inputIdentifier: "common_names_add_input",
                    confirmIdentifier: "common_names_add_confirm",
                    onCancel: closeAddDialog,
                    onConfirm: submitAddAndContinue
                )
            }
            if showToast {
                VStack {
                    Spacer()
                    ToastView(message: toastMessage)
                        .padding(.bottom, 64)
                }
                .allowsHitTesting(false)
            }
        }
        .presentationBackground(.clear)
    }

    private var editDialogCover: some View {
        ZStack {
            CenteredSetupDialogContainer(onBackdropTap: closeEditDialog) { _ in
                CommonDataEntryDialog(
                    title: NSLocalizedString("common_names_edit_title", value: "编辑名称", comment: ""),
                    text: $editInput,
                    placeholder: editPlaceholder,
                    multiline: false,
                    confirmTitle: NSLocalizedString("confirm", value: "确认", comment: ""),
                    inputIdentifier: "common_names_edit_input",
                    confirmIdentifier: "common_names_edit_confirm",
                    onCancel: closeEditDialog,
                    onConfirm: submitEdit
                )
            }
            if showToast {
                VStack {
                    Spacer()
                    ToastView(message: toastMessage)
                        .padding(.bottom, 64)
                }
                .allowsHitTesting(false)
            }
        }
        .presentationBackground(.clear)
    }

    private func reload() {
        teams = selectedType == .team ? manager.teamEntries() : []
        playerNames = manager.getNames(type: .player)
        selectedNames = selectedNames.intersection(Set(currentNames))
        if currentNames.isEmpty {
            isEditMode = false
        }
    }

    private func openAddDialog() {
        addInput = ""
        showAddDialog = true
    }

    private func closeAddDialog() {
        showAddDialog = false
        addInput = ""
    }

    private func submitAddAndContinue() {
        let names = CommonNamesBatchParser.parse(addInput)
        guard !names.isEmpty else {
            showMessage(NSLocalizedString("common_names_batch_empty", value: "请输入至少一个名称", comment: ""))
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
            showMessage(NSLocalizedString("common_names_added", value: "添加成功", comment: ""))
        } else {
            showMessage(String(format: NSLocalizedString(
                "common_names_batch_result",
                value: "已添加 %d 条，跳过 %d 条重复",
                comment: ""
            ), result.added, result.skipped))
        }
    }

    private func openEditDialog(name: String) {
        editingOriginalName = name
        editInput = name
        showEditDialog = true
    }

    private func closeEditDialog() {
        showEditDialog = false
        editingOriginalName = nil
        editInput = ""
    }

    private func submitEdit() {
        guard let oldName = editingOriginalName else { return }
        do {
            try manager.updateName(oldName: oldName, newName: editInput, type: selectedType)
            trackNameForm(action: "update", result: .success)
            reload()
            closeEditDialog()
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
        showMessage(NSLocalizedString("common_names_deleted", value: "删除成功", comment: ""))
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
