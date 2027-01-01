import SwiftUI
import UIKit

struct CommonPlacesManagementView: View {
    @State private var places: [CommonPlace] = []
    @State private var searchText = ""
    @State private var isEditMode = false
    @State private var selectedIds: Set<UUID> = []

    @State private var showAddDialog = false
    @State private var showEditDialog = false
    @State private var showBatchDeleteConfirm = false

    @State private var addInput = ""
    @State private var editingPlace: CommonPlace?
    @State private var editInput = ""

    @State private var toastMessage = ""
    @State private var showToast = false

    private let manager = CommonPlacesManager.shared

    private var filteredPlaces: [CommonPlace] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return places }
        return places.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    private var isSearchActive: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var allFilteredSelected: Bool {
        let ids = Set(filteredPlaces.map(\.id))
        return !ids.isEmpty && selectedIds.isSuperset(of: ids)
    }

    private var showFloatingAdd: Bool {
        !isEditMode && !isSearchActive && !showAddDialog && !showEditDialog
    }

    private var showsBatchEditBar: Bool {
        isEditMode && !filteredPlaces.isEmpty && !isSearchActive
    }

    var body: some View {
        ZStack {
            Theme.backgroundColor.ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    if filteredPlaces.isEmpty {
                        emptyState
                    } else {
                        placesList
                    }
                }
                .frame(
                    maxWidth: CommonDataManagementChrome.contentMaxWidth,
                    maxHeight: .infinity
                )
                .overlay(alignment: .bottom) {
                    if showFloatingAdd {
                        CommonDataFloatingAddButton(
                            title: NSLocalizedString("common_places_add", value: "添加地点", comment: "")
                        ) {
                            openAddDialog()
                        }
                        .padding(.bottom, Theme.spacing)
                    }
                }

                if showsBatchEditBar {
                    CommonDataBatchEditBar(
                        allSelected: allFilteredSelected,
                        selectedCount: selectedIds.count,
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
        .navigationTitle(NSLocalizedString("common_places_title", value: "常用地点", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .appAnalyticsScreen(.commonPlacesPage)
        .systemSearchable(
            text: $searchText,
            prompt: NSLocalizedString("common_places_search_placeholder", value: "搜索地点", comment: ""),
            isEnabled: !isEditMode
        )
        .toolbar { toolbarContent }
        .onAppear {
            reload()
            CommonDataCloudSyncManager.shared.refreshOnPageAppear()
        }
        .onReceive(NotificationCenter.default.publisher(for: .commonPlacesDidChange)) { _ in
            reload()
        }
        .onChange(of: isEditMode) { _, editing in
            if !editing {
                selectedIds.removeAll()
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
                "common_places_batch_delete_confirm",
                value: "确定删除选中的 %d 项常用地点？",
                comment: ""
            ), selectedIds.count))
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
            } else if !places.isEmpty {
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
            Text(places.isEmpty
                 ? NSLocalizedString("common_places_no_records", value: "暂无常用地点", comment: "")
                 : NSLocalizedString("common_places_no_search_results", value: "无搜索结果", comment: ""))
                .font(.system(size: 14))
                .foregroundStyle(Theme.textSecondary)
            if places.isEmpty && !isEditMode {
                CommonDataUsageCard(
                    title: NSLocalizedString("common_places_usage_title", value: "如何使用", comment: ""),
                    lines: [
                        NSLocalizedString(
                            "common_places_usage_desc1",
                            value: "• 预约球局中输入的地点会自动保存",
                            comment: ""
                        ),
                        NSLocalizedString(
                            "common_places_usage_desc2",
                            value: "• 点击活动地点旁的 > 按钮可快速选择",
                            comment: ""
                        ),
                        NSLocalizedString(
                            "common_places_usage_desc3",
                            value: "• 使用次数越多的地点会排在越前面",
                            comment: ""
                        )
                    ]
                )
                .padding(.horizontal, Theme.lg)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var placesList: some View {
        ScrollView {
            LazyVStack(spacing: CommonDataManagementChrome.listSpacing) {
                ForEach(filteredPlaces) { place in
                    placeRow(place)
                }
            }
            .padding(.horizontal, Theme.md)
            .padding(.top, Theme.md)
            // 悬浮按钮会盖住列表底部，留出可滚动穿透的余量
            .padding(.bottom, showFloatingAdd ? 88 : Theme.md)
        }
    }

    private func placeRow(_ place: CommonPlace) -> some View {
        HStack(spacing: 0) {
            if isEditMode {
                Button {
                    toggleSelection(place.id)
                } label: {
                    Image(systemName: selectedIds.contains(place.id) ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundColor(selectedIds.contains(place.id) ? Theme.accentForeground : Theme.textSecondary)
                        .frame(width: 44, height: 48)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 0) {
                Button {
                    if isEditMode {
                        toggleSelection(place.id)
                    } else {
                        openEditDialog(place)
                    }
                } label: {
                    Text(place.name)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(Theme.textPrimary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, Theme.padding)
                        .padding(.trailing, isEditMode ? Theme.sm : Theme.padding)
                        .padding(.vertical, Theme.padding)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isEditMode {
                    Button {
                        openEditDialog(place)
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundColor(Theme.accentForeground)
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, Theme.xs)
                }
            }
            .commonDataListCardStyle()
        }
    }

    private var addDialogCover: some View {
        ZStack {
            CenteredSetupDialogContainer(onBackdropTap: closeAddDialog) { _ in
                CommonDataEntryDialog(
                    title: NSLocalizedString("common_places_add", value: "添加地点", comment: ""),
                    text: $addInput,
                    placeholder: NSLocalizedString(
                        "common_places_batch_hint",
                        value: "可输入一个或多个地点：每行一个，或用逗号分隔",
                        comment: ""
                    ),
                    multiline: true,
                    confirmTitle: NSLocalizedString("common_places_add", value: "添加地点", comment: ""),
                    inputIdentifier: "common_places_add_input",
                    confirmIdentifier: "common_places_add_confirm",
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
                    title: NSLocalizedString("common_places_edit_title", value: "编辑地点", comment: ""),
                    text: $editInput,
                    placeholder: NSLocalizedString("common_places_placeholder", value: "请输入地点", comment: ""),
                    multiline: false,
                    confirmTitle: NSLocalizedString("confirm", value: "确认", comment: ""),
                    inputIdentifier: "common_places_edit_input",
                    confirmIdentifier: "common_places_edit_confirm",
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
        places = manager.getAllPlaces()
        selectedIds = selectedIds.intersection(Set(places.map(\.id)))
        if places.isEmpty {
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
        let values = CommonNamesBatchParser.parse(addInput)
        guard !values.isEmpty else {
            showMessage(NSLocalizedString("common_places_batch_empty", value: "请输入至少一个地点", comment: ""))
            return
        }
        let result = manager.addPlacesBatch(values)
        AppAnalytics.track(.commonDataAction, parameters: [
            .contentType: .string("common_place"),
            .actionName: .string("create"),
            .participantCount: .int(result.added),
            .result: .string(AnalyticsResult.success.rawValue)
        ])
        reload()
        addInput = ""
        if result.added == 1 && result.skipped == 0 {
            showMessage(NSLocalizedString("common_places_added", value: "添加成功", comment: ""))
        } else {
            showMessage(String(format: NSLocalizedString(
                "common_places_batch_result",
                value: "已添加 %d 条，跳过 %d 条重复",
                comment: ""
            ), result.added, result.skipped))
        }
    }

    private func openEditDialog(_ place: CommonPlace) {
        editingPlace = place
        editInput = place.name
        showEditDialog = true
    }

    private func closeEditDialog() {
        showEditDialog = false
        editingPlace = nil
        editInput = ""
    }

    private func submitEdit() {
        guard let editingPlace else { return }
        do {
            try manager.updatePlace(id: editingPlace.id, name: editInput)
            trackPlaceForm(action: "update", result: .success)
            reload()
            closeEditDialog()
            showMessage(NSLocalizedString("common_places_updated", value: "已更新", comment: ""))
        } catch CommonPlacesError.emptyName {
            trackPlaceForm(action: "update", result: .failed)
            showMessage(NSLocalizedString("common_places_empty_name", value: "地点不能为空", comment: ""))
        } catch CommonPlacesError.duplicateName {
            trackPlaceForm(action: "update", result: .failed)
            showMessage(NSLocalizedString("common_places_already_exists", value: "该地点已存在", comment: ""))
        } catch {
            trackPlaceForm(action: "update", result: .failed)
            showMessage(NSLocalizedString("common_places_update_failed", value: "更新失败", comment: ""))
        }
    }

    private func toggleSelection(_ id: UUID) {
        if selectedIds.contains(id) {
            selectedIds.remove(id)
        } else {
            selectedIds.insert(id)
        }
    }

    private func toggleSelectAll() {
        let ids = Set(filteredPlaces.map(\.id))
        if allFilteredSelected {
            selectedIds.subtract(ids)
        } else {
            selectedIds.formUnion(ids)
        }
    }

    private func deleteSelected() {
        let toDelete = selectedIds
        guard !toDelete.isEmpty else { return }
        let wasSelectAll = allFilteredSelected
        for id in toDelete {
            manager.deletePlace(id: id)
        }
        AppAnalytics.track(.commonDataAction, parameters: [
            .contentType: .string("common_place"),
            .actionName: .string("delete"),
            .participantCount: .int(toDelete.count),
            .result: .string(AnalyticsResult.success.rawValue)
        ])
        selectedIds.removeAll()
        reload()
        if wasSelectAll {
            isEditMode = false
        }
        showMessage(NSLocalizedString("common_places_deleted", value: "删除成功", comment: ""))
    }

    private func trackPlaceForm(action: String, result: AnalyticsResult) {
        AppAnalytics.track(.commonDataAction, parameters: [
            .contentType: .string("common_place"),
            .actionName: .string(action),
            .result: .string(result.rawValue)
        ])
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

struct CommonPlacePickerView: View {
    @Environment(\.dismiss) private var dismiss
    var providedPlaces: [CommonPlace]? = nil
    let onSelect: (CommonPlace) -> Void

    private var places: [CommonPlace] { providedPlaces ?? CommonPlacesManager.shared.getAllPlaces() }

    var body: some View {
        NavigationStack {
            Group {
                if places.isEmpty {
                    ContentUnavailableView(
                        NSLocalizedString("common_places_no_records", value: "暂无常用地点", comment: ""),
                        systemImage: "mappin.and.ellipse",
                        description: Text(NSLocalizedString("common_places_empty_hint", value: "可在首页的“常用地点”中添加", comment: ""))
                    )
                } else {
                    List(places) { place in
                        Button {
                            onSelect(place)
                        } label: {
                            Label(place.name, systemImage: "mappin.circle")
                                .foregroundColor(Theme.textPrimary)
                        }
                    }
                }
            }
            .navigationTitle(NSLocalizedString("common_places_select", value: "选择地点", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ModalCloseButton { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
