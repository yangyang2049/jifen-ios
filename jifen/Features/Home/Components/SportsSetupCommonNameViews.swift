import ScoreCore
import SwiftUI


// MARK: - CommonNameSelectorDialog
// Sheet to pick a common team/player name (aligned with HarmonyOS common-name picker)

struct CommonNameSelectorDialog: View {
    @Environment(\.dismiss) var dismiss
    var nameType: NameType
    var onSelect: (String) -> Void
    var unavailablePeople: Set<ParticipantPersonRef> = []
    var onParticipantSelect: ((ParticipantSelection) -> Void)?
    var onAvatarSelect: ((AvatarRef?) -> Void)?

    init(nameType: NameType, unavailablePeople: Set<ParticipantPersonRef> = [],
         onParticipantSelect: ((ParticipantSelection) -> Void)? = nil,
         onAvatarSelect: ((AvatarRef?) -> Void)? = nil,
         onSelect: @escaping (String) -> Void) {
        self.nameType = nameType; self.unavailablePeople = unavailablePeople
        self.onParticipantSelect = onParticipantSelect
        self.onAvatarSelect = onAvatarSelect
        self.onSelect = onSelect
    }

    @State private var identity = ParticipantIdentityStore.shared

    private let commonNamesManager = CommonNamesManager.shared

    private var names: [String] {
        commonNamesManager.getNames(type: nameType)
    }
    private var providesIdentity: Bool { nameType == .player && onParticipantSelect != nil }

    var body: some View {
        NavigationView {
            Group {
                if names.isEmpty && !providesIdentity {
                    VStack(spacing: Theme.sm) {
                        EmptyStateCourtIcon(size: 44)
                        Text(NSLocalizedString("common_names_empty", value: "暂无常用名称", comment: ""))
                            .font(.system(size: 16))
                            .foregroundColor(Theme.textSecondary)
                        Text(NSLocalizedString("common_names_empty_hint", value: "在「设置」-「数据」-「常用名称管理」中添加队伍或选手名称，下次即可在此快速选择。", comment: "Hint when no common names"))
                            .font(.system(size: 14))
                            .foregroundColor(Theme.textSecondary.opacity(0.9))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, Theme.md)
                            .padding(.top, Theme.xs)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        if providesIdentity {
                            Section {
                                ForEach(identity.pickerSelections, id: \.name) { selection in
                                    Button {
                                        onSelect(selection.name); onParticipantSelect?(selection); dismiss()
                                    } label: {
                                        HStack(spacing: 10) {
                                            IdentitySelfAvatar(size: 32)
                                            Text(selection.name); Text(identityText("self", "我")).font(.caption).foregroundStyle(Theme.accentColor)
                                            Spacer()
                                        }.frame(minHeight: 44)
                                    }.disabled(selection.personRef.map { unavailablePeople.contains($0) } ?? false)
                                }
                            } footer: {
                                if unavailablePeople.contains(identity.person) {
                                    Text(identityText("already_playing", "你已在其他位置参赛"))
                                }
                            }
                        }
                        ForEach(names.filter { name in !providesIdentity || !identity.pickerSelections.contains(where: { ParticipantIdentityRules.normalizedName($0.name) == ParticipantIdentityRules.normalizedName(name) }) }, id: \.self) { name in
                        Button(action: {
                            onSelect(name)
                            onParticipantSelect?(.init(name: name))
                            onAvatarSelect?(commonNamesManager.avatar(name: name, type: nameType))
                            dismiss()
                        }) {
                            HStack(spacing: 10) {
                                ParticipantAvatarCircle(
                                    avatar: commonNamesManager.avatar(name: name, type: nameType),
                                    name: name,
                                    isTeam: nameType == .team,
                                    size: 32
                                )
                                Text(name)
                                    .font(.system(size: 16))
                                    .foregroundColor(Theme.textPrimary)
                                Spacer()
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        }
                        NavigationLink(identityText("manage_common_names", "管理常用名称")) {
                            CommonNamesManagementView()
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .background(Theme.dialogSurfaceBackground)
            .navigationTitle(NSLocalizedString("common_names_title", value: "常用名称", comment: ""))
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
    /// Setup 对话框区块小标题：14pt、常规字重、次要色，包含换行文字的居中对齐。
    func settingsLabelStyle() -> some View {
        font(.system(size: 14, weight: .regular))
            .foregroundStyle(Theme.textSecondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, alignment: .center)
    }
}

/// Setup 名称行序号块底色：浅色品牌绿 #4CAF50，深色深一档的 #2E7D32（与安卓 PrimaryDark 同值）。
private let InlineCommonNameIndexBadgeBackground = Color(uiColor: UIColor { traits in
    traits.userInterfaceStyle == .dark
        ? UIColor(red: 46 / 255, green: 125 / 255, blue: 50 / 255, alpha: 1)
        : UIColor(red: 76 / 255, green: 175 / 255, blue: 80 / 255, alpha: 1)
})

struct InlineCommonNameTextField: View {
    let placeholder: String
    @Binding var text: String
    var onChevronTap: () -> Void
    var font: Font = .system(size: 16)
    var textColor: Color = Theme.textPrimary
    var iconColor: Color = Theme.textSecondary
    var backgroundColor: Color = Theme.dialogControlBackground
    var height: CGFloat = 44
    var cornerRadius: CGFloat = Theme.sm
    var leadingLabel: String? = nil
    var avatar: AvatarRef? = nil
    var isTeamAvatar: Bool = false
    var isAvatarReadOnly: Bool = false
    var onAvatarChange: ((AvatarRef?) -> Void)? = nil
    var onNameEdited: ((String) -> Void)? = nil

    var body: some View {
        HStack(spacing: 0) {
            if let leadingLabel {
                // 与安卓 / 鸿蒙同一口径：序号块是实心绿 + 白字，深浅色都用白字。
                // 底色不能再用 50% 透明绿：白字压在上面只有约 1.6:1；深色也不能用 #30D158
                // （白字约 1.9:1），因此深色取深一档的 #2E7D32（白字约 4.9:1）。
                Text(leadingLabel)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 40, height: height)
                    .background(InlineCommonNameIndexBadgeBackground)
            }

            if onAvatarChange != nil || isAvatarReadOnly {
                ParticipantAvatarSlot(
                    avatar: Binding(
                        get: { avatar },
                        set: { onAvatarChange?($0) }
                    ),
                    name: text,
                    isTeam: isTeamAvatar,
                    isReadOnly: isAvatarReadOnly || onAvatarChange == nil,
                    size: 30,
                    onChange: onAvatarChange
                )
                .padding(.leading, 4)
                .accessibilityIdentifier("setup_participant_avatar")
            }

            HStack(spacing: Theme.xs) {
                TextField(placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .font(font)
                    .foregroundColor(textColor)
                    .onChange(of: text) { _, value in onNameEdited?(value) }

                // 对齐安卓 NameInput：尾部箭头是铺满字段高度的 44pt 热区，而不是只包住 24pt 图标。
                // 图标向右偏移 8.4pt，补偿原图右侧透明区，让可见右距约为 12pt。
                Button(action: onChevronTap) {
                    Image(systemName: "chevron.forward")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(iconColor)
                        .offset(x: 8.4)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(NSLocalizedString("common_names_title", value: "Saved Names", comment: ""))
            }
            .padding(.leading, Theme.sm)
        }
        // 有尾部操作时由它的热区覆盖到右边缘，不再额外留白（对齐安卓 SetupNameField）。
        .padding(.trailing, 0)
        .frame(height: height)
        .background(backgroundColor)
        .cornerRadius(cornerRadius)
    }
}
