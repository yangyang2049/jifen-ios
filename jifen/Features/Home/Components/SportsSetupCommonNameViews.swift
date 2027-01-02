import Combine
import LinkCore
import ScoreCore
import SwiftUI


// MARK: - CommonNameSelectorDialog
// Sheet to pick a common team/player name (aligned with HarmonyOS common-name picker)

struct CommonNameSelectorDialog: View {
    @Environment(\.dismiss) var dismiss
    var nameType: NameType
    /// 斗地主 / UNO 等牌类选常用名时使用「牌友」文案（与鸿蒙 useCardPlayerLabel、安卓 useCardPlayerLabel 对齐）。
    var useCardPlayerLabel: Bool = false
    var onSelect: (String) -> Void
    var unavailablePeople: Set<ParticipantPersonRef> = []
    var onParticipantSelect: ((ParticipantSelection) -> Void)?

    init(nameType: NameType, useCardPlayerLabel: Bool = false,
         unavailablePeople: Set<ParticipantPersonRef> = [],
         onParticipantSelect: ((ParticipantSelection) -> Void)? = nil,
         onSelect: @escaping (String) -> Void) {
        self.nameType = nameType; self.useCardPlayerLabel = useCardPlayerLabel
        self.unavailablePeople = unavailablePeople
        self.onParticipantSelect = onParticipantSelect; self.onSelect = onSelect
    }

    @State private var identity = ParticipantIdentityStore.shared

    private let commonNamesManager = CommonNamesManager.shared

    @State private var names: [String] = []
    @State private var teams: [SavedTeamEntry] = []
    @State private var search = ""
    @State private var managing = false

    private var filteredNames: [String] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if nameType == .team {
            return teams.filter { TeamRosterRules.matchesTeam(name: $0.name, players: $0.players, query: query) }.map(\.name)
        }
        let ownNames = Set(identity.pickerSelections.map { ParticipantIdentityRules.normalizedName($0.name) })
        return names.filter {
            (query.isEmpty || $0.localizedCaseInsensitiveContains(query)) &&
                (!providesIdentity || !ownNames.contains(ParticipantIdentityRules.normalizedName($0)))
        }
    }

    private func reload() {
        teams = nameType == .team ? commonNamesManager.teamEntries() : []
        names = nameType == .team ? teams.map(\.name) : commonNamesManager.getNames(type: .player)
    }

    private var isCardPlayerMode: Bool { useCardPlayerLabel && nameType == .player }

    private var titleText: String {
        nameType.pickerTitle(useCardPlayerLabel: useCardPlayerLabel)
    }

    private var manageLink: some View {
        Button { managing = true } label: {
            Label(nameType == .team ? NSLocalizedString("roster_manage_teams", comment: "") :
                    (isCardPlayerMode ? NSLocalizedString("common_card_players_manage", value: "管理牌友", comment: "") :
                        NSLocalizedString("roster_manage_players", comment: "")),
                  systemImage: "person.crop.circle.badge.plus")
                .font(SetupTokens.input)
                .foregroundStyle(Theme.accentForeground)
        }
    }
    private var providesIdentity: Bool { nameType == .player && onParticipantSelect != nil }

    var body: some View {
        NavigationStack {
            Group {
                if names.isEmpty && !providesIdentity {
                    VStack(spacing: Theme.sm) {
                        EmptyStateCourtIcon(size: SetupDialogFieldMetrics.numberSize)
                        Text(isCardPlayerMode ?
                             NSLocalizedString("common_card_players_empty", value: "暂无常用牌友", comment: "") :
                             nameType.emptySelectionMessage)
                            .font(SetupTokens.input)
                            .foregroundColor(Theme.textSecondary)
                        if isCardPlayerMode {
                            Text(NSLocalizedString("common_names_card_empty_hint",
                                                   value: "添加常用牌友后，下次即可快速选择。", comment: ""))
                                .font(SetupTokens.detail)
                                .foregroundColor(Theme.textSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, Theme.lg)
                        }
                        manageLink
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        if providesIdentity {
                            let selections = identity.pickerSelections
                            Section {
                                ForEach(Array(selections.enumerated()), id: \.element.name) { index, selection in
                                    Button {
                                        onSelect(selection.name); onParticipantSelect?(selection); dismiss()
                                    } label: {
                                        HStack(spacing: SetupTokens.controlInset) {
                                            IdentitySelfAvatar(size: SetupTokens.accessory)
                                            Text(selection.name).font(SetupTokens.input).foregroundStyle(Theme.textPrimary)
                                            // 对齐鸿蒙：中性浅灰胶囊 + 次要文字色，无描边。
                                            PersonalIdentityTag(text: identityText("self", "我"))
                                            Spacer()
                                        }.frame(minHeight: SetupDialogFieldMetrics.numberSize)
                                    }
                                    .disabled(selection.personRef.map { unavailablePeople.contains($0) } ?? false)
                                    // 个人行底部补分割线（后续还有个人行或常用名时）。
                                    .listRowSeparator(
                                        index < selections.count - 1 || !filteredNames.isEmpty ? .visible : .hidden,
                                        edges: .bottom
                                    )
                                }
                            } footer: {
                                if unavailablePeople.contains(identity.person) {
                                    Text(identityText("already_playing", "你已在其他位置参赛"))
                                }
                            }
                        }
                        ForEach(filteredNames, id: \.self) { name in
                            Button {
                                onSelect(name)
                                onParticipantSelect?(.init(name: name))
                                dismiss()
                            } label: {
                                HStack {
                                    Text(name).font(SetupTokens.input).foregroundStyle(Theme.textPrimary)
                                    Spacer()
                                    if let team = teams.first(where: { $0.name == name }) {
                                        Text("\(team.players.count)/\(TeamRosterRules.maxTeamPlayers)")
                                            .font(SetupTokens.systemRow.monospacedDigit()).foregroundStyle(Theme.textSecondary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                        }
                        manageLink
                    }
                    .listStyle(.plain)
                }
            }
            .background(Theme.dialogSurfaceBackground)
            .navigationTitle(titleText)
            .onAppear(perform: reload)
            .onReceive(NotificationCenter.default.publisher(for: .commonNamesDidChange).receive(on: RunLoop.main)) { _ in reload() }
            .systemSearchable(text: $search, prompt: nameType == .team ? NSLocalizedString("roster_search", comment: "") :
                              (isCardPlayerMode ? NSLocalizedString("common_card_players_search", value: "搜索牌友", comment: "") :
                                NSLocalizedString("common_names_search_placeholder", comment: "")), isEnabled: !names.isEmpty)
            .navigationDestination(isPresented: $managing) {
                CommonNamesManagementView(selectedType: nameType, useCardPlayerLabel: useCardPlayerLabel)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    ModalCloseButton { dismiss() }
                }
            }
        }
        // Scoreboards use very large display fonts. A presented sheet inherits
        // the environment from its presenter, so reset it at the sheet root to
        // keep all system-provided navigation text at a normal dialog size.
        .environment(\.font, .body)
    }
}

extension View {
    func playerNamePicker(index: Binding<Int?>, field: @escaping (Int) -> Binding<String>) -> some View {
        sheet(isPresented: Binding(
            get: { index.wrappedValue != nil },
            set: { if !$0 { index.wrappedValue = nil } }
        )) {
            if let seat = index.wrappedValue {
                CommonNameSelectorDialog(nameType: .player) { name in
                    field(seat).wrappedValue = name
                    index.wrappedValue = nil
                }
            }
        }
    }

    /// Setup 对话框区块小标题：14pt、常规字重、次要色，包含换行文字的居中对齐。
    func settingsLabelStyle() -> some View {
        setupFieldLabel()
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, alignment: .center)
    }
}

struct InlineCommonNameTextField: View {
    let placeholder: String
    @Binding var text: String
    var onChevronTap: () -> Void
    var pickerTitle: String = NameType.player.pickerTitle()
    var font: Font = SetupTokens.input
    var textColor: Color = Theme.textPrimary
    var iconColor: Color = Theme.textSecondary
    var backgroundColor: Color = Theme.dialogControlBackground
    var height: CGFloat = SetupDialogFieldMetrics.numberSize
    var cornerRadius: CGFloat = Theme.sm
    var leadingLabel: String? = nil
    var onFocusChange: ((Bool) -> Void)? = nil

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            if let leadingLabel {
                // 与安卓 / 鸿蒙同一口径：序号块是实心绿 + 白字，深浅色都用白字。
                // 底色不能再用 50% 透明绿：白字压在上面只有约 1.6:1；深色也不能用 #30D158
                // （白字约 1.9:1），因此深色取深一档的 #2E7D32（白字约 4.9:1）。
                Text(leadingLabel)
                    .font(SetupTokens.index)
                    .foregroundStyle(Theme.textOnPrimary)
                    .frame(width: SetupDialogFieldMetrics.choiceHeight, height: height)
                    .background(SetupTokens.indexBackground)
            }

            HStack(spacing: Theme.xs) {
                TextField(placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .font(font)
                    .foregroundColor(textColor)
                    .focused($isFocused)
                    .onChange(of: isFocused) { _, focused in onFocusChange?(focused) }

                // 对齐安卓 NameInput：尾部箭头是铺满字段高度的 44pt 热区，而不是只包住 24pt 图标。
                // 图标向右偏移 8.4pt，补偿原图右侧透明区，让可见右距约为 12pt。
                Button(action: onChevronTap) {
                    Image(systemName: "chevron.forward")
                        .font(SetupTokens.disclosure)
                        .foregroundColor(iconColor)
                        .offset(x: SetupTokens.disclosureOffset)
                        .frame(width: SetupDialogFieldMetrics.numberSize, height: SetupDialogFieldMetrics.numberSize)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(pickerTitle)
            }
            .padding(.leading, Theme.sm)
        }
        .frame(height: height)
        .background(backgroundColor)
        .cornerRadius(cornerRadius)
    }
}
