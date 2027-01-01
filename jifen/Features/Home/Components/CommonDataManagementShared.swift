import SwiftUI

/// Shared chrome for common-names / common-places management (aligned with HarmonyOS + RecordsTab menu).
enum CommonDataManagementChrome {
    static let listSpacing: CGFloat = 12
    static let floatingButtonHeight: CGFloat = 48
    static var contentMaxWidth: CGFloat { Theme.meTabContentMaxWidth }
}

private struct ConditionalSystemSearchModifier: ViewModifier {
    @Binding var text: String
    let prompt: String
    let isEnabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            content.searchable(text: $text, prompt: Text(prompt))
        } else {
            content
        }
    }
}

extension View {
    func systemSearchable(
        text: Binding<String>,
        prompt: String,
        isEnabled: Bool = true
    ) -> some View {
        modifier(
            ConditionalSystemSearchModifier(
                text: text,
                prompt: prompt,
                isEnabled: isEnabled
            )
        )
    }

    @ViewBuilder
    func commonDataAccessibilityIdentifier(_ identifier: String?) -> some View {
        if let identifier {
            accessibilityIdentifier(identifier)
        } else {
            self
        }
    }
}

struct CommonDataFloatingAddButton: View {
    let title: String
    var isEnabled: Bool = true
    var showsIcon: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if showsIcon {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 16, weight: .medium))
            }
            .foregroundColor(Theme.textOnPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: CommonDataManagementChrome.floatingButtonHeight)
            .background(Theme.accentColor)
            .clipShape(Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.55)
            .shadow(color: Theme.floatingActionShadow, radius: 18, x: 0, y: 6)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .padding(.horizontal, Theme.md)
    }
}

struct CommonDataBatchEditBar: View {
    let allSelected: Bool
    let selectedCount: Int
    let onToggleSelectAll: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack {
            Button(action: onToggleSelectAll) {
                Text(allSelected
                      ? NSLocalizedString("records_batch_deselect_all", value: "取消全选", comment: "")
                      : NSLocalizedString("records_batch_select_all", value: "全选", comment: ""))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(Theme.accentForeground)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(String.localizedStringWithFormat(NSLocalizedString("records_batch_selected_n", value: "已选 %d 条", comment: ""), selectedCount))
                .font(.system(size: 14))
                .foregroundColor(Theme.textSecondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)

            Button(action: onDelete) {
                Text(NSLocalizedString("delete", value: "删除", comment: ""))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(selectedCount > 0 ? Theme.destructiveText : Theme.textSecondary)
            }
            .buttonStyle(.plain)
            .disabled(selectedCount == 0)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, Theme.md)
        .frame(height: 52)
        .background(
            Theme.appCardBackground
                .ignoresSafeArea(edges: .bottom)
        )
    }
}

/// 队伍列表 / 队伍详情批量模式底栏：对齐鸿蒙 TeamManagementPanel，两个等宽胶囊按钮（全选、移除/删除）。
struct CommonDataTwoButtonBatchBar: View {
    let allSelected: Bool
    let destructiveTitle: String
    let isDestructiveEnabled: Bool
    let onToggleSelectAll: () -> Void
    let onDestructive: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onToggleSelectAll) {
                Text(allSelected
                      ? NSLocalizedString("records_batch_deselect_all", value: "取消全选", comment: "")
                      : NSLocalizedString("records_batch_select_all", value: "全选", comment: ""))
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(Theme.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(Theme.dialogControlBackground, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("common_data_batch_select_all")

            Button(action: onDestructive) {
                Text(destructiveTitle)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(Theme.destructiveText, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!isDestructiveEnabled)
            .opacity(isDestructiveEnabled ? 1 : 0.45)
            .accessibilityIdentifier("common_data_batch_destructive")
        }
        .padding(.horizontal, Theme.md)
        .padding(.top, Theme.sm)
        .padding(.bottom, Theme.sm)
        .background(
            Theme.backgroundColor
                .ignoresSafeArea(edges: .bottom)
        )
    }
}

/// 空态下方的「如何使用」说明卡片（对齐鸿蒙 SavedPlacesPage.EmptyState / 安卓 CommonDataUsageCard）。
struct CommonDataUsageCard: View {
    let title: String
    let lines: [String]

    var body: some View {
        VStack(spacing: Theme.sm) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(Theme.textPrimary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(Theme.md)
        .background(Theme.appCardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .frame(maxWidth: 520)
    }
}

/// 居中输入对话框：对齐鸿蒙 SavedNamesPage / SavedPlacesPage 的 Add / Edit 对话框。
/// 标题 56pt 居中，输入框 112pt（多行）或 48pt（单行），底部取消/确认等宽胶囊按钮。
struct CommonDataEntryDialog: View {
    let title: String
    @Binding var text: String
    let placeholder: String
    let multiline: Bool
    let confirmTitle: String
    var inputIdentifier: String? = nil
    var confirmIdentifier: String? = nil
    let onCancel: () -> Void
    let onConfirm: () -> Void

    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 12) {
            SetupDialogSecondaryTitle(title: title)

            Group {
                if multiline {
                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $text)
                            .font(.system(size: 16))
                            .foregroundColor(Theme.textPrimary)
                            .tint(Theme.accentColor)
                            .focused($focused)
                            .padding(Theme.sm)
                            .frame(height: 112)
                            .scrollContentBackground(.hidden)
                            .background(Theme.dialogControlBackground)
                            .cornerRadius(Theme.cornerRadius)
                            .commonDataAccessibilityIdentifier(inputIdentifier)

                        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(placeholder)
                                .font(.system(size: 14))
                                .foregroundColor(Theme.helperText)
                                .padding(.horizontal, Theme.Inset.field)
                                .padding(.vertical, Theme.padding)
                                .allowsHitTesting(false)
                        }
                    }
                } else {
                    TextField(
                        "",
                        text: $text,
                        prompt: Text(placeholder).foregroundColor(Theme.helperText)
                    )
                    .font(.system(size: 16))
                    .foregroundColor(Theme.textPrimary)
                    .tint(Theme.accentColor)
                    .focused($focused)
                    .padding(.horizontal, Theme.spacing)
                    .frame(height: 48)
                    .background(Theme.dialogControlBackground)
                    .cornerRadius(Theme.cornerRadius)
                    .commonDataAccessibilityIdentifier(inputIdentifier)
                }
            }

            HStack(spacing: 12) {
                Button(action: onCancel) {
                    Text(NSLocalizedString("cancel", comment: ""))
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(Theme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Theme.dialogControlBackground, in: Capsule())
                }
                .buttonStyle(.plain)

                Button(action: onConfirm) {
                    Text(confirmTitle)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(Theme.textOnPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Theme.accentColor, in: Capsule())
                }
                .buttonStyle(.plain)
                .commonDataAccessibilityIdentifier(confirmIdentifier)
            }
        }
        .padding(.horizontal, Theme.padding)
        .padding(.bottom, Theme.padding)
        .frame(maxWidth: .infinity)
    }
}

struct CommonDataListCardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Theme.appCardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

extension View {
    func commonDataListCardStyle() -> some View {
        modifier(CommonDataListCardBackground())
    }
}
