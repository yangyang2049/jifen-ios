import Combine
import LinkCore
import SwiftUI
import UniformTypeIdentifiers

private struct RosterCSV: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    var data: Data

    init(_ players: [TeamPlayer]) {
        data = Data(TeamRosterRules.rosterCsv(players).utf8)
    }

    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private extension TeamPlayerRole {
    var title: String {
        switch self {
        case .none: NSLocalizedString("roster_no_role", comment: "")
        case .captain: NSLocalizedString("roster_captain", comment: "")
        case .goalkeeper: NSLocalizedString("roster_goalkeeper", comment: "")
        }
    }
}

private func rosterNumberText(_ player: TeamPlayer) -> String {
    player.number.isEmpty ? "–" : "#\(player.number)"
}

struct TeamRosterView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var team: SavedTeamEntry
    @State private var selected = Set<String>()
    @State private var isSelecting = false
    @State private var editing: TeamPlayer?
    @State private var adding = false
    @State private var exporting = false
    @State private var showRenameDialog = false
    @State private var nameInput = ""
    @State private var showRemoveConfirm = false
    @State private var removalIds = Set<String>()
    @State private var removalAfterEditorDismiss: String?
    @State private var error = ""
    @State private var toastMessage = ""
    @State private var showToast = false
    private let manager = CommonNamesManager.shared

    init(team: SavedTeamEntry) {
        _team = State(initialValue: team)
    }

    private var players: [TeamPlayer] { team.players }
    private var isFull: Bool { players.count >= TeamRosterRules.maxTeamPlayers }
    private var allSelected: Bool { !players.isEmpty && selected.count == players.count }

    var body: some View {
        ZStack {
            Theme.backgroundColor.ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    if !isSelecting {
                        headerRow
                    }
                    if players.isEmpty {
                        emptyState
                    } else {
                        rosterList
                    }
                }
                .frame(
                    maxWidth: CommonDataManagementChrome.contentMaxWidth,
                    maxHeight: .infinity
                )
                .overlay(alignment: .bottom) {
                    if !isSelecting {
                        CommonDataFloatingAddButton(
                            title: isFull
                                ? NSLocalizedString("roster_full", value: "名单已满（30 人）", comment: "")
                                : NSLocalizedString("roster_add", value: "添加选手", comment: ""),
                            isEnabled: !isFull,
                            showsIcon: !isFull
                        ) {
                            adding = true
                        }
                        .accessibilityIdentifier("roster_add")
                        .padding(.bottom, Theme.spacing)
                    }
                }

                if isSelecting {
                    CommonDataTwoButtonBatchBar(
                        allSelected: allSelected,
                        destructiveTitle: NSLocalizedString("roster_remove_action", value: "移除", comment: ""),
                        isDestructiveEnabled: !selected.isEmpty,
                        onToggleSelectAll: toggleSelectAll,
                        onDestructive: {
                            removalIds = selected
                            showRemoveConfirm = true
                        }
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
                        .padding(.bottom, isSelecting ? 84 : (isFull ? 28 : 96))
                }
            }
        }
        .navigationTitle(team.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isSelecting {
                    Button(NSLocalizedString("done", comment: "")) {
                        endSelection()
                    }
                    .foregroundColor(Theme.accentForeground)
                } else {
                    Menu {
                        Button(NSLocalizedString("roster_edit_team", value: "修改队名", comment: "")) {
                            openRenameDialog()
                        }
                        if !players.isEmpty {
                            Button(NSLocalizedString("roster_export", comment: "")) {
                                exporting = true
                            }
                            Button(NSLocalizedString("roster_batch_manage", value: "批量管理", comment: "")) {
                                startSelection()
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel(NSLocalizedString("more", comment: ""))
                }
            }
        }
        .sheet(isPresented: $adding) {
            TeamRosterAddView(team: team) { team = $0 }
        }
        .fullScreenCover(item: $editing, onDismiss: handleEditorDismiss) { player in
            RosterPlayerEditorDialog(
                player: player,
                existing: players,
                onRemove: { removalAfterEditorDismiss = player.id },
                onSave: { updated in
                    save(players.map { $0.id == updated.id ? updated : $0 })
                }
            )
        }
        .fullScreenCover(isPresented: $showRenameDialog) {
            renameDialogCover
        }
        .alert(
            NSLocalizedString("roster_remove_action", value: "移除", comment: ""),
            isPresented: $showRemoveConfirm
        ) {
            Button(NSLocalizedString("cancel", comment: ""), role: .cancel) {
                removalIds.removeAll()
            }
            Button(NSLocalizedString("roster_remove_action", value: "移除", comment: ""), role: .destructive) {
                removeSelected()
            }
        } message: {
            Text(String.localizedStringWithFormat(
                NSLocalizedString("roster_remove", comment: ""),
                removalIds.count
            ))
        }
        .fileExporter(
            isPresented: $exporting,
            document: RosterCSV(players),
            contentType: .commaSeparatedText,
            defaultFilename: TeamRosterRules.sanitizedCsvFilename(for: team.name)
        ) { result in
            if case .failure = result {
                error = NSLocalizedString("roster_csv_error", comment: "")
            } else {
                showMessage(NSLocalizedString("roster_exported", value: "已导出名单", comment: ""))
            }
        }
        .rosterError($error)
        .onAppear {
            reload()
            CommonDataCloudSyncManager.shared.refreshOnPageAppear()
        }
        .onReceive(NotificationCenter.default.publisher(for: .commonNamesDidChange).receive(on: RunLoop.main)) { _ in reload() }
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            Text(String.localizedStringWithFormat(
                NSLocalizedString("roster_count", value: "%d 人", comment: ""),
                players.count
            ))
                .font(.system(size: 16))
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 0)
            if players.count > 1 {
                Button {
                    save(TeamRosterRules.sortRoster(players))
                } label: {
                    Text(NSLocalizedString("roster_sort", comment: ""))
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, Theme.Inset.field)
                        .frame(height: 36)
                        .background(Theme.dialogControlBackground, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("roster_sort")
            }
        }
        .padding(.horizontal, Theme.md)
        .padding(.top, Theme.md)
        .padding(.bottom, Theme.Inset.control)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            EmptyStateCourtIcon(size: 56)
            Text(NSLocalizedString("roster_none", value: "暂未添加选手，可直接使用队名开赛。", comment: ""))
                .font(.system(size: 16))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Theme.lg)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var rosterList: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(players) { player in
                    playerRow(player)
                }
            }
            .padding(.horizontal, Theme.md)
            .padding(.top, isSelecting ? Theme.md : 0)
            .padding(.bottom, isSelecting ? Theme.md : 88)
        }
    }

    private func playerRow(_ player: TeamPlayer) -> some View {
        HStack(spacing: 0) {
            if isSelecting {
                Button {
                    toggleSelection(player.id)
                } label: {
                    Image(systemName: selected.contains(player.id) ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundColor(selected.contains(player.id) ? Theme.accentForeground : Theme.textSecondary)
                        .frame(width: 44, height: 48)
                }
                .buttonStyle(.plain)
            }

            Button {
                if isSelecting {
                    toggleSelection(player.id)
                } else {
                    editing = player
                }
            } label: {
                HStack(spacing: 10) {
                    Text(rosterNumberText(player))
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 48, alignment: .leading)
                    Text(player.name)
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if player.role != .none {
                        Text(player.role.title)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    if !isSelecting {
                        Image(systemName: "pencil")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Theme.accentForeground)
                    }
                }
                .padding(.horizontal, Theme.Inset.field)
                .frame(minHeight: 58)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playerAccessibilityLabel(player))
        }
        .commonDataListCardStyle()
    }

    private func playerAccessibilityLabel(_ player: TeamPlayer) -> String {
        var parts = [player.displayLabel]
        if player.role != .none { parts.append(player.role.title) }
        return parts.joined(separator: ", ")
    }

    private var renameDialogCover: some View {
        ZStack {
            CenteredSetupDialogContainer(onBackdropTap: closeRenameDialog) { _ in
                CommonDataEntryDialog(
                    title: NSLocalizedString("roster_edit_team", value: "修改队名", comment: ""),
                    text: $nameInput,
                    placeholder: NSLocalizedString("common_names_team_placeholder", comment: ""),
                    multiline: false,
                    confirmTitle: NSLocalizedString("save", comment: ""),
                    inputIdentifier: "roster_rename_input",
                    confirmIdentifier: "roster_rename_save",
                    onCancel: closeRenameDialog,
                    onConfirm: submitRename
                )
            }
        }
        .presentationBackground(.clear)
    }

    private func openRenameDialog() {
        nameInput = team.name
        showRenameDialog = true
    }

    private func closeRenameDialog() {
        showRenameDialog = false
        nameInput = ""
    }

    private func submitRename() {
        let trimmed = nameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showRenameDialog = false
            return
        }
        if trimmed.utf16.count > TeamRosterRules.maxCommonNameLength {
            showRenameDialog = false
            reportRenameFailure(NSLocalizedString("roster_team_limit", comment: ""))
            return
        }
        do {
            try manager.updateName(oldName: team.name, newName: trimmed, type: .team)
            showRenameDialog = false
            nameInput = ""
            reload()
        } catch CommonNamesError.duplicateName {
            showRenameDialog = false
            reportRenameFailure(NSLocalizedString("common_names_already_exists", comment: ""))
        } catch {
            showRenameDialog = false
            reportRenameFailure(NSLocalizedString("common_names_update_failed", comment: ""))
        }
    }

    private func reportRenameFailure(_ message: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            error = message
        }
    }

    private func startSelection() {
        selected.removeAll()
        isSelecting = true
    }

    private func endSelection() {
        isSelecting = false
        selected.removeAll()
    }

    private func toggleSelection(_ id: String) {
        if selected.contains(id) {
            selected.remove(id)
        } else {
            selected.insert(id)
        }
    }

    private func toggleSelectAll() {
        if allSelected {
            selected.removeAll()
        } else {
            selected = Set(players.map(\.id))
        }
    }

    private func handleEditorDismiss() {
        guard let id = removalAfterEditorDismiss else { return }
        removalAfterEditorDismiss = nil
        removalIds = [id]
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            showRemoveConfirm = true
        }
    }

    private func removeSelected() {
        let ids = removalIds
        removalIds.removeAll()
        guard !ids.isEmpty else { return }
        save(players.filter { !ids.contains($0.id) })
        if isSelecting {
            endSelection()
        }
    }

    private func reload() {
        guard let next = manager.teamEntries().first(where: { $0.id == team.id && $0.playersOwnerId == team.playersOwnerId }) else {
            editing = nil
            adding = false
            exporting = false
            showRenameDialog = false
            showRemoveConfirm = false
            dismiss()
            return
        }
        guard next != team else { return }
        if editing != nil || adding || showRenameDialog || showRemoveConfirm {
            editing = nil
            adding = false
            showRenameDialog = false
            showRemoveConfirm = false
            removalAfterEditorDismiss = nil
            error = NSLocalizedString("roster_changed", comment: "")
        }
        team = next
        selected = selected.intersection(Set(next.players.map(\.id)))
        if next.players.isEmpty {
            isSelecting = false
        }
    }

    private func save(_ players: [TeamPlayer]) {
        editing = nil
        showRemoveConfirm = false
        removalAfterEditorDismiss = nil
        do {
            try manager.saveRoster(players, for: team)
        } catch {
            self.error = NSLocalizedString("roster_changed", comment: "")
        }
        reload()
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

private struct RosterPlayerEditorDialog: View {
    @Environment(\.dismiss) private var dismiss
    @State private var player: TeamPlayer
    let existing: [TeamPlayer]
    let onRemove: (() -> Void)?
    let onSave: (TeamPlayer) -> Void

    init(
        player: TeamPlayer,
        existing: [TeamPlayer],
        onRemove: (() -> Void)? = nil,
        onSave: @escaping (TeamPlayer) -> Void
    ) {
        _player = State(initialValue: player)
        self.existing = existing
        self.onRemove = onRemove
        self.onSave = onSave
    }

    private var duplicate: Bool {
        let key = TeamRosterRules.normalizedPlayerKey(player.name)
        return existing.contains { $0.id != player.id && TeamRosterRules.normalizedPlayerKey($0.name) == key }
    }

    private var tooLong: Bool {
        player.name.utf16.count > TeamRosterRules.maxPlayerNameLength
    }

    private var canSave: Bool {
        !duplicate && !tooLong && !TeamRosterRules.sanitizePlayerName(player.name).isEmpty
    }

    var body: some View {
        CenteredSetupDialogContainer(onBackdropTap: { dismiss() }) { _ in
            VStack(spacing: 0) {
                ZStack {
                    SetupDialogSecondaryTitle(
                        title: NSLocalizedString("roster_player_edit", value: "编辑选手", comment: "")
                    )
                    HStack {
                        Spacer()
                        Button(role: .cancel) {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(NSLocalizedString("close", value: "关闭", comment: ""))
                    }
                }
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(NSLocalizedString("roster_number", value: "背号", comment: ""))
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.textPrimary)
                            TextField(
                                "",
                                text: $player.number,
                                prompt: Text("#").foregroundColor(Theme.helperText)
                            )
                            .font(.system(size: 16))
                            .foregroundStyle(Theme.textPrimary)
                            .tint(Theme.accentColor)
                            .keyboardType(.numberPad)
                            .padding(.horizontal, Theme.spacing)
                            .frame(height: 46)
                            .background(
                                Theme.dialogControlBackground,
                                in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                            )
                            .onChange(of: player.number) { _, value in
                                player.number = TeamRosterRules.sanitizePlayerNumber(value)
                            }
                            .accessibilityIdentifier("roster_number")
                        }
                        .frame(width: 84)

                        VStack(alignment: .leading, spacing: 6) {
                            Text(NSLocalizedString("roster_player_name", value: "姓名", comment: ""))
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.textPrimary)
                            TextField(
                                "",
                                text: $player.name,
                                prompt: Text(NSLocalizedString("common_names_player_placeholder", comment: ""))
                                    .foregroundColor(Theme.helperText)
                            )
                            .font(.system(size: 16))
                            .foregroundStyle(Theme.textPrimary)
                            .tint(Theme.accentColor)
                            .padding(.horizontal, Theme.spacing)
                            .frame(height: 46)
                            .background(
                                Theme.dialogControlBackground,
                                in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                            )
                            .accessibilityIdentifier("roster_player_name")
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(NSLocalizedString("roster_role", value: "位置", comment: ""))
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.textPrimary)
                        HStack(spacing: 6) {
                            ForEach(TeamPlayerRole.allCases, id: \.self) { role in
                                roleButton(role)
                            }
                        }
                    }

                    if duplicate {
                        Text(NSLocalizedString("roster_duplicate", value: "队内已存在同名选手", comment: ""))
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.destructiveText)
                    } else if tooLong {
                        Text(NSLocalizedString("roster_name_limit", comment: ""))
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.destructiveText)
                    }

                    HStack(spacing: 12) {
                        if let onRemove {
                            Button {
                                onRemove()
                                dismiss()
                            } label: {
                                Text(NSLocalizedString("roster_remove_action", value: "移除", comment: ""))
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(Theme.destructiveText)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 46)
                                    .background(Theme.dialogControlBackground, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("roster_player_remove")
                        }
                        Button {
                            player.name = TeamRosterRules.sanitizePlayerName(player.name)
                            onSave(player)
                            dismiss()
                        } label: {
                            Text(NSLocalizedString("save", comment: ""))
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(Theme.textOnPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(Theme.accentColor, in: Capsule())
                                .opacity(canSave ? 1 : 0.45)
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSave)
                        .accessibilityIdentifier("roster_player_save")
                    }
                }
                .padding(.horizontal, Theme.padding)
                .padding(.bottom, Theme.padding)
            }
        }
        .presentationBackground(.clear)
    }

    private func roleButton(_ role: TeamPlayerRole) -> some View {
        let selected = player.role == role
        return Button {
            player.role = role
        } label: {
            Text(role.title)
                .font(.system(size: 14, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Theme.textOnPrimary : Theme.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(
                    selected ? Theme.accentColor : Theme.dialogControlBackground,
                    in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                )
        }
        .buttonStyle(.plain)
    }
}

private extension View {
    func rosterError(_ message: Binding<String>) -> some View {
        alert(message.wrappedValue, isPresented: Binding(
            get: { !message.wrappedValue.isEmpty },
            set: { if !$0 { message.wrappedValue = "" } }
        )) { Button("confirm") {} }
    }
}

struct TeamRosterAddView: View {
    @Environment(\.dismiss) private var dismiss
    let team: SavedTeamEntry?
    let onSave: (SavedTeamEntry) -> Void
    @State private var name = ""
    @State private var initialOwner = CommonNamesManager.shared.rosterOwnerID
    @State private var input = ""
    @State private var preview: [TeamPlayer] = []
    @State private var skipped = 0
    @State private var editing: TeamPlayer?
    @State private var importing = false
    @State private var error = ""

    private var existing: [TeamPlayer] { team?.players ?? [] }
    private var remaining: Int { TeamRosterRules.maxTeamPlayers - existing.count }
    private var hasInput: Bool { !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var overLimit: Bool { input.utf16.count > TeamRosterRules.maxRosterInputLength }
    private var canSave: Bool {
        guard !hasInput, !overLimit, preview.count <= remaining else { return false }
        if team != nil { return !preview.isEmpty }
        return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            name.utf16.count <= TeamRosterRules.maxCommonNameLength
    }

    var body: some View {
        NavigationStack {
            Form {
                if team == nil {
                    Section("common_names_team") {
                        TextField(
                            "",
                            text: $name,
                            prompt: Text(NSLocalizedString("common_names_team_placeholder", comment: ""))
                                .foregroundColor(Theme.helperText)
                        )
                            .tint(Theme.accentColor)
                            .accessibilityIdentifier("roster_team_name")
                        if name.utf16.count > TeamRosterRules.maxCommonNameLength {
                            Text("roster_team_limit").foregroundStyle(.red)
                        }
                    }
                }
                Section("roster_members") {
                    Text("roster_hint").font(.footnote).foregroundStyle(Theme.textSecondary)
                    TextEditor(text: $input).frame(minHeight: 76)
                        .accessibilityIdentifier("roster_input")
                    if overLimit { Text("roster_input_limit").foregroundStyle(.red) }
                    Button("roster_preview", systemImage: "list.bullet") { parse() }
                        .disabled(!hasInput || overLimit)
                        .accessibilityIdentifier("roster_preview")
                    Button("roster_import", systemImage: "doc") { importing = true }.disabled(hasInput)
                    savedPlayers
                }
                if !preview.isEmpty || skipped > 0 { previewSection }
            }
            .tint(Theme.accentColor)
            .navigationTitle(team == nil ? NSLocalizedString("roster_create", comment: "") : NSLocalizedString("roster_add", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { ModalCloseButton { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("save", action: save)
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accentColor)
                        .foregroundStyle(.white)
                        .disabled(!canSave)
                        .accessibilityIdentifier("roster_save")
                }
            }
            .fullScreenCover(item: $editing) { player in
                RosterPlayerEditorDialog(player: player, existing: existing + preview) { updated in
                    if let index = preview.firstIndex(where: { $0.id == updated.id }) { preview[index] = updated }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
                do {
                    let url = try result.get()
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let file = try FileHandle(forReadingFrom: url)
                    defer { try? file.close() }
                    let bytes = try file.read(upToCount: TeamRosterRules.maxRosterInputLength * 4 + 1) ?? Data()
                    guard let text = String(data: bytes, encoding: .utf8), !text.isEmpty else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    guard text.utf16.count <= TeamRosterRules.maxRosterInputLength else {
                        error = NSLocalizedString("roster_input_limit", comment: "")
                        return
                    }
                    input = text
                    parse()
                } catch { self.error = NSLocalizedString("roster_csv_error", comment: "") }
            }
            .rosterError($error)
            .onReceive(NotificationCenter.default.publisher(for: .commonNamesDidChange).receive(on: RunLoop.main)) { _ in
                if initialOwner != CommonNamesManager.shared.rosterOwnerID {
                    editing = nil
                    importing = false
                    dismiss()
                }
            }
        }
    }

    private var savedPlayers: some View {
        DisclosureGroup(NSLocalizedString("roster_choose", comment: "")) {
            let names = CommonNamesManager.shared.getNames(type: .player)
            let used = Set((existing + preview).map { TeamRosterRules.normalizedPlayerKey($0.name) })
            if names.isEmpty { Text(NameType.player.emptySelectionMessage).foregroundStyle(Theme.textSecondary) }
            ForEach(names, id: \.self) { value in
                let playerName = TeamRosterRules.sanitizePlayerName(value)
                Button(value) {
                    preview.append(TeamPlayer(id: UUID().uuidString, name: playerName))
                }.disabled(playerName.isEmpty || used.contains(playerName.lowercased()) || preview.count >= remaining)
            }
        }
    }

    private var previewSection: some View {
        Section {
            if skipped > 0 {
                Text(String.localizedStringWithFormat(NSLocalizedString("roster_skipped", comment: ""), skipped))
                    .foregroundStyle(Theme.textSecondary)
            }
            if preview.count > remaining {
                Text(String.localizedStringWithFormat(NSLocalizedString("roster_capacity", comment: ""), remaining))
                    .foregroundStyle(.red)
            }
            ForEach(preview) { player in
                HStack {
                    Button { editing = player } label: {
                        HStack(spacing: 8) {
                            Text(rosterNumberText(player))
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Theme.textPrimary)
                                .frame(width: 44, alignment: .leading)
                            Text(player.name)
                                .font(.system(size: 16))
                                .foregroundStyle(Theme.textPrimary)
                            if player.role != .none {
                                Text(player.role.title)
                                    .font(.system(size: 14))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                    Button(role: .destructive) {
                        preview.removeAll { $0.id == player.id }
                    } label: {
                        Label("delete", systemImage: "minus.circle").labelStyle(.iconOnly)
                    }
                }.buttonStyle(.borderless)
            }
        } header: {
            Text("\(NSLocalizedString("roster_members", comment: "")) · \(preview.count)/\(remaining)")
        }
    }

    private func parse() {
        let parsed = TeamRosterRules.parseRoster(input, existing: existing + preview)
        skipped = parsed.skipped
        if parsed.players.isEmpty && skipped == 0 {
            error = NSLocalizedString("common_names_batch_empty", comment: "")
            return
        }
        for var player in parsed.players {
            player.id = UUID().uuidString
            preview.append(player)
        }
        input = ""
    }

    private func save() {
        let manager = CommonNamesManager.shared
        guard initialOwner == manager.rosterOwnerID else {
            dismiss()
            return
        }
        do {
            if let team {
                try manager.saveRoster(existing + preview, for: team)
                if let updated = manager.teamEntries().first(where: { $0.id == team.id }) {
                    onSave(updated)
                }
            } else {
                onSave(try manager.addTeam(name, players: preview))
            }
            dismiss()
        } catch CommonNamesError.duplicateName {
            error = NSLocalizedString("common_names_already_exists", comment: "")
        } catch {
            self.error = NSLocalizedString("roster_changed", comment: "")
        }
    }
}
