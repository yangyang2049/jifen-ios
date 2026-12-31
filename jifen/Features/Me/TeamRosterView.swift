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

private struct RosterPlayerRow: View {
    let player: TeamPlayer

    var body: some View {
        HStack {
            Text(player.displayLabel).foregroundStyle(Theme.textPrimary)
            Spacer()
            if player.role != .none {
                Text(player.role.title).font(.subheadline).foregroundStyle(Theme.accentForeground)
            }
        }
        .frame(minHeight: 32)
        .contentShape(Rectangle())
    }
}

struct TeamRosterView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var team: SavedTeamEntry
    @State private var selected = Set<String>()
    @State private var editing: TeamPlayer?
    @State private var adding = false
    @State private var exporting = false
    @State private var deleting = false
    @State private var renaming = false
    @State private var name = ""
    @State private var error = ""
    @State private var editMode: EditMode = .inactive
    private let manager = CommonNamesManager.shared

    init(team: SavedTeamEntry) {
        _team = State(initialValue: team)
    }

    var body: some View {
        List(selection: $selected) {
            Section {
                if team.players.isEmpty {
                    Text("roster_hint").foregroundStyle(Theme.textSecondary)
                }
                ForEach(team.players) { player in
                    if editMode.isEditing {
                        RosterPlayerRow(player: player).tag(player.id)
                    } else {
                        Button { editing = player } label: { RosterPlayerRow(player: player) }
                    }
                }
            } header: {
                HStack {
                    Text("roster_members")
                    Spacer()
                    Text("\(team.players.count)/\(TeamRosterRules.maxTeamPlayers)")
                }
            }
        }
        .navigationTitle(team.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if editMode.isEditing {
                    Button("done") { endEditing() }
                } else {
                    Menu {
                        Button("common_names_edit_title", systemImage: "pencil") {
                            name = team.name
                            renaming = true
                        }
                        Button("roster_sort", systemImage: "arrow.up.arrow.down") {
                            save(TeamRosterRules.sortRoster(team.players))
                        }.disabled(team.players.count < 2)
                        Button("roster_export", systemImage: "square.and.arrow.up") {
                            exporting = true
                        }
                        Button("delete", systemImage: "trash", role: .destructive) {
                            editMode = .active
                        }.disabled(team.players.isEmpty)
                    } label: { Image(systemName: "ellipsis") }
                }
            }
        }
        .overlay(alignment: .bottom) {
            if editMode.isEditing {
                CommonDataBatchEditBar(
                    allSelected: selected.count == team.players.count,
                    selectedCount: selected.count,
                    onToggleSelectAll: {
                        selected = selected.count == team.players.count ? [] : Set(team.players.map(\.id))
                    },
                    onDelete: { deleting = true }
                )
            } else if team.players.count < TeamRosterRules.maxTeamPlayers {
                CommonDataFloatingAddButton(title: NSLocalizedString("roster_add", comment: "")) {
                    adding = true
                }.padding(.bottom, Theme.spacing)
            }
        }
        // 只保留滚动余量，底栏/悬浮按钮本身浮在列表之上且不拦截列表触摸（对齐鸿蒙 hitTest Transparent）。
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 56).allowsHitTesting(false)
        }
        .environment(\.editMode, $editMode)
        .sheet(isPresented: $adding) {
            TeamRosterAddView(team: team) { team = $0 }
        }
        .sheet(item: $editing) { player in
            RosterPlayerEditor(player: player, existing: team.players) { updated in
                save(team.players.map { $0.id == updated.id ? updated : $0 })
            }
        }
        .alert("common_names_edit_title", isPresented: $renaming) {
            TextField("common_names_team_placeholder", text: $name)
            Button("cancel", role: .cancel) {}
            Button("save") {
                do {
                    try manager.updateName(oldName: team.name, newName: name, type: .team)
                    reload()
                } catch CommonNamesError.duplicateName {
                    error = NSLocalizedString("common_names_already_exists", comment: "")
                } catch {
                    self.error = NSLocalizedString("common_names_update_failed", comment: "")
                }
            }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.utf16.count > TeamRosterRules.maxCommonNameLength)
        }
        .alert("delete", isPresented: $deleting) {
            Button("cancel", role: .cancel) {}
            Button("delete", role: .destructive) {
                save(team.players.filter { !selected.contains($0.id) })
                endEditing()
            }
        } message: {
            Text(String.localizedStringWithFormat(NSLocalizedString("roster_remove", comment: ""), selected.count))
        }
        .fileExporter(isPresented: $exporting, document: RosterCSV(team.players), contentType: .commaSeparatedText,
                      defaultFilename: TeamRosterRules.sanitizedCsvFilename(for: team.name)) { result in
            if case .failure = result { error = NSLocalizedString("roster_csv_error", comment: "") }
        }
        .rosterError($error)
        .onAppear {
            reload()
            CommonDataCloudSyncManager.shared.appBecameActive()
        }
        .onReceive(NotificationCenter.default.publisher(for: .commonNamesDidChange).receive(on: RunLoop.main)) { _ in reload() }
    }

    private func endEditing() {
        editMode = .inactive
        selected.removeAll()
    }

    private func reload() {
        guard let next = manager.teamEntries().first(where: { $0.id == team.id && $0.playersOwnerId == team.playersOwnerId }) else {
            adding = false
            editing = nil
            exporting = false
            dismiss()
            return
        }
        guard next != team else { return }
        if editing != nil || adding || deleting || renaming {
            editing = nil
            adding = false
            deleting = false
            renaming = false
            error = NSLocalizedString("roster_changed", comment: "")
        }
        team = next
        endEditing()
    }

    private func save(_ players: [TeamPlayer]) {
        do {
            try manager.saveRoster(players, for: team)
        } catch {
            self.error = NSLocalizedString("roster_changed", comment: "")
        }
        editing = nil
        reload()
    }
}

private struct RosterPlayerEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var player: TeamPlayer
    let existing: [TeamPlayer]
    let onSave: (TeamPlayer) -> Void

    private var duplicate: Bool {
        let key = TeamRosterRules.normalizedPlayerKey(player.name)
        return existing.contains { $0.id != player.id && TeamRosterRules.normalizedPlayerKey($0.name) == key }
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField(
                    "",
                    text: $player.name,
                    prompt: Text(NSLocalizedString("common_names_player_placeholder", comment: ""))
                        .foregroundColor(Theme.helperText)
                )
                    .tint(Theme.accentColor)
                TextField(
                    "",
                    text: $player.number,
                    prompt: Text("#").foregroundColor(Theme.helperText)
                )
                    .keyboardType(.numberPad)
                    .tint(Theme.accentColor)
                    .onChange(of: player.number) { _, value in player.number = TeamRosterRules.sanitizePlayerNumber(value) }
                Picker("roster_role", selection: $player.role) {
                    ForEach(TeamPlayerRole.allCases, id: \.self) { role in
                        Text(role.title).tag(role)
                    }
                }
                if duplicate { Text("common_names_already_exists").foregroundStyle(.red) }
                if player.name.utf16.count > TeamRosterRules.maxPlayerNameLength {
                    Text("roster_name_limit").foregroundStyle(.red)
                }
            }
            .navigationTitle("edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { ModalCloseButton { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("save") {
                        player.name = TeamRosterRules.sanitizePlayerName(player.name)
                        onSave(player)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accentColor)
                    .foregroundStyle(.white)
                    .disabled(duplicate || TeamRosterRules.sanitizePlayerName(player.name).isEmpty ||
                               player.name.utf16.count > TeamRosterRules.maxPlayerNameLength)
                }
            }
        }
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
            .sheet(item: $editing) { player in
                RosterPlayerEditor(player: player, existing: existing + preview) { updated in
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
                    Button { editing = player } label: { RosterPlayerRow(player: player) }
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
