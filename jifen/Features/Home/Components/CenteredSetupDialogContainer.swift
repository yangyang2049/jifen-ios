import SwiftUI

private struct SetupDialogContentHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct SetupDialogHeaderHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct SetupDialogActionsHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// 高度贴内容，不超过 maxHeight；内容较多时封顶并保持滚动。
/// 宿主（CenteredSetupDialogContainer/Presenter）用 fixedSize(vertical: true) 提出空提案，
/// ScrollView 才会收缩到内容高度；若宿主给出具体高度提案，这里仍会占满提案。
struct AdaptiveSetupDialogScrollView<Content: View>: View {
    let maxHeight: CGFloat
    private let content: Content
    private let bottomClearance: CGFloat

    @State private var measuredContentHeight: CGFloat = 0

    init(
        maxHeight: CGFloat,
        bottomClearance: CGFloat = Theme.spacing,
        @ViewBuilder content: () -> Content
    ) {
        self.maxHeight = maxHeight
        self.bottomClearance = bottomClearance
        self.content = content()
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: measuredContentHeight > maxHeight + 1) {
            content
                // Keep the final setting comfortably above the fixed start actions.
                .padding(.bottom, bottomClearance)
                .fixedSize(horizontal: false, vertical: true)
                .background {
                    GeometryReader { proxy in
                        Theme.transparent.preference(
                            key: SetupDialogContentHeightPreferenceKey.self,
                            value: proxy.size.height
                        )
                    }
                }
        }
        .frame(maxHeight: maxHeight)
        .onPreferenceChange(SetupDialogContentHeightPreferenceKey.self) { height in
            let roundedHeight = ceil(height)
            guard abs(measuredContentHeight - roundedHeight) > 0.5 else { return }
            measuredContentHeight = roundedHeight
        }
    }
}

/// 分别测量标题和操作区，剩余高度才交给可滚动内容，避免用固定预留值猜测高度。
struct AdaptiveSetupDialogLayout<Header: View, DialogContent: View, Actions: View>: View {
    let maxHeight: CGFloat
    private let header: Header
    private let dialogContent: (CGFloat) -> DialogContent
    private let actions: Actions

    @State private var measuredHeaderHeight: CGFloat = SetupDialogHeaderMetrics.height
    /// 没有操作区（actions 为 EmptyView）时实测高度是 0，而 0 会被 updateMeasuredHeight 忽略，
    /// 默认预留的 88pt 就会一直占着内容区高度，把弹窗压矮。这类调用方传 initialActionsHeight: 0。
    @State private var measuredActionsHeight: CGFloat

    init(
        maxHeight: CGFloat,
        initialActionsHeight: CGFloat = SetupTokens.actionsEstimate,
        @ViewBuilder header: () -> Header,
        @ViewBuilder content: @escaping (CGFloat) -> DialogContent,
        @ViewBuilder actions: () -> Actions
    ) {
        self.maxHeight = maxHeight
        self.header = header()
        self.dialogContent = content
        self.actions = actions()
        _measuredActionsHeight = State(initialValue: initialActionsHeight)
    }

    private var maxScrollableContentHeight: CGFloat {
        max(80, maxHeight - measuredHeaderHeight - measuredActionsHeight)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .background {
                    GeometryReader { proxy in
                        Theme.transparent.preference(
                            key: SetupDialogHeaderHeightPreferenceKey.self,
                            value: proxy.size.height
                        )
                    }
                }

            dialogContent(maxScrollableContentHeight)

            actions
                .background {
                    GeometryReader { proxy in
                        Theme.transparent.preference(
                            key: SetupDialogActionsHeightPreferenceKey.self,
                            value: proxy.size.height
                        )
                    }
                }
        }
        .onPreferenceChange(SetupDialogHeaderHeightPreferenceKey.self) { height in
            updateMeasuredHeight(height, current: measuredHeaderHeight) {
                measuredHeaderHeight = $0
            }
        }
        .onPreferenceChange(SetupDialogActionsHeightPreferenceKey.self) { height in
            updateMeasuredHeight(height, current: measuredActionsHeight) {
                measuredActionsHeight = $0
            }
        }
    }

    private func updateMeasuredHeight(
        _ height: CGFloat,
        current: CGFloat,
        update: (CGFloat) -> Void
    ) {
        guard height > 0 else { return }
        let roundedHeight = ceil(height)
        guard abs(current - roundedHeight) > 0.5 else { return }
        update(roundedHeight)
    }
}

/// 开赛表单按内容高度展示。超出标题和操作区之间的空间时只滚动表单。
struct SetupDialogForm<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder var content: () -> Content

    var body: some View {
        AdaptiveSetupDialogScrollView(maxHeight: maxHeight, bottomClearance: 0) {
            content().padding(.vertical, SetupDialogHeaderMetrics.contentVerticalPadding)
        }
    }
}

enum SetupDialogHeaderMetrics {
    /// 与 AdaptiveSetupDialogLayout 的默认标题高度保持一致，放大图标时不抬高整个弹窗。
    static let height: CGFloat = 56
    static let titleFontSize: CGFloat = Theme.fontH4
    /// 3D 图标自带约 20%~31% 透明留白：布局占位 24pt、实际绘制 30pt，
    /// 把透明边距吃进标题栏原有留白里，让视觉大小与 20pt 标题协调。
    static let iconSize: CGFloat = Theme.lg
    static let iconArtworkSize: CGFloat = 30
    static let iconTitleSpacing: CGFloat = 7
    static let contentVerticalPadding: CGFloat = Theme.md
}

/// Setup 标题下的设置标签与选项。提示文字、校验信息和选手姓名有独立的层级。
enum SetupDialogFieldMetrics {
    static let labelSize: CGFloat = Theme.fontBody2
    static let labelFont = Font.system(size: labelSize, weight: SetupTextWeight.regular.fontWeight)
    static let labelColor = Theme.textSecondary
    static let labelGap: CGFloat = Theme.sm
    static let choiceHeight: CGFloat = 40
    static let numberSize: CGFloat = 44
    static func choiceFont(selected: Bool) -> Font {
        .system(size: labelSize, weight: (selected ? SetupTextWeight.medium : .regular).fontWeight)
    }
}

extension View {
    /// 开关与字段标题只共享文字样式。行内帮助、选项值与输入框保留各自的颜色。
    func setupFieldLabel() -> some View {
        font(SetupDialogFieldMetrics.labelFont)
            .foregroundStyle(SetupDialogFieldMetrics.labelColor)
    }

    func setupChoiceText(selected: Bool, idle: Color = Theme.textPrimary) -> some View {
        font(SetupDialogFieldMetrics.choiceFont(selected: selected))
            .foregroundStyle(selected ? Theme.textOnPrimary : idle)
    }
}

struct SetupMembershipBadge: View {
    var body: some View {
        Text(NSLocalizedString("nshot_member", value: "VIP", comment: ""))
            .font(SetupTokens.chevron)
            .foregroundStyle(SetupTokens.premiumText)
            .lineLimit(1)
            .padding(.horizontal, SetupTokens.small)
            .padding(.vertical, SetupTokens.tight)
            .background(SetupTokens.premiumFill, in: Capsule())
    }
}

/// Setup 弹窗底部取消/确认按钮统一规格：与第一层弹窗保持一致（高 44pt、16pt；取消常规字重、确认半粗）。
enum SetupDialogActionMetrics {
    static let height: CGFloat = 44
    static let spacing: CGFloat = Theme.spacing
    static let cancelFont: Font = .system(size: Theme.fontBody1, weight: SetupTextWeight.regular.fontWeight)
    static let confirmFont: Font = .system(size: Theme.fontBody1, weight: SetupTextWeight.semibold.fontWeight)
}

/// 居中 Setup Dialog 共享标题组件，统一图标占位、真实绘制尺寸与标题字号。
struct SetupDialogHeaderTitle: View {
    let gameType: GameType
    var fallbackEmoji: String? = nil
    let title: String
    var horizontalPadding: CGFloat = Theme.md
    var titleAccessibilityIdentifier: String? = nil

    var body: some View {
        HStack(spacing: SetupDialogHeaderMetrics.iconTitleSpacing) {
            AppCatalogIcon(
                gameType: gameType,
                fallbackEmoji: fallbackEmoji,
                size: SetupDialogHeaderMetrics.iconSize,
                artworkSize: SetupDialogHeaderMetrics.iconArtworkSize
            )
            titleText
        }
        .padding(.horizontal, horizontalPadding)
        .frame(maxWidth: .infinity)
        .frame(height: SetupDialogHeaderMetrics.height)
    }

    @ViewBuilder
    private var titleText: some View {
        let label = Text(title)
            .font(SetupTokens.title)
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(SetupTokens.titleFit)
        if let titleAccessibilityIdentifier {
            label.accessibilityIdentifier(titleAccessibilityIdentifier)
        } else {
            label
        }
    }
}

/// Setup 二级弹窗共享标题：复用第一层标题的 56pt 高度与 20pt Medium 字号。
struct SetupDialogSecondaryTitle: View {
    let title: String
    var color: Color = Theme.textPrimary
    var accessibilityIdentifier: String? = nil

    var body: some View {
        let label = Text(title)
            .font(SetupTokens.title)
            .foregroundStyle(color)
            .multilineTextAlignment(.center)
            .lineLimit(1)
            .minimumScaleFactor(SetupTokens.titleFit)
            .frame(maxWidth: .infinity)
            .frame(height: SetupDialogHeaderMetrics.height)
        if let accessibilityIdentifier {
            label.accessibilityIdentifier(accessibilityIdentifier)
        } else {
            label
        }
    }
}

/// 居中 Setup Dialog 壳：与计分板操作菜单一致，遮罩和卡片直接出现、直接消失。
struct CenteredSetupDialogContainer<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    var allowsBackdropDismiss: Bool = true
    var onBackdropTap: () -> Void
    @ViewBuilder var content: (_ maxDialogHeight: CGFloat) -> Content

    var body: some View {
        GeometryReader { proxy in
            let cardMaxHeight = max(280, proxy.size.height - 48)
            let cardWidth = Theme.dialogWidth(
                availableWidth: proxy.size.width,
                role: .setup,
                usesExpandedLayout: horizontalSizeClass == .regular
            )

            ZStack {
                SetupTokens.scrim
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard allowsBackdropDismiss else { return }
                        onBackdropTap()
                    }

                content(cardMaxHeight)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: cardWidth)
                    .background(Theme.homeDialogBackground)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.dialogCornerRadius, style: .continuous))
                    .shadow(color: SetupTokens.shadow, radius: SetupTokens.shadowBlur, y: Theme.spacing)
                    .contentShape(Rectangle())
                    .onTapGesture { }
                    .padding(.vertical, Theme.lg)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// 托管 binding：直接根据 item 插入或移除整块遮罩与 Dialog。
struct CenteredSetupDialogPresenter<Item: Identifiable, Content: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Binding var item: Item?
    var allowsBackdropDismiss: Bool = true
    var alignment: Alignment = .center
    @ViewBuilder var content: (_ item: Item, _ dismiss: @escaping () -> Void, _ maxDialogHeight: CGFloat) -> Content

    var body: some View {
        GeometryReader { proxy in
            let topInset: CGFloat = alignment == .bottom ? 16 : 24
            let bottomInset: CGFloat = alignment == .bottom ? 16 : 24
            let cardMaxHeight = max(280, proxy.size.height - topInset - bottomInset)
            let cardWidth = Theme.dialogWidth(
                availableWidth: proxy.size.width,
                role: .setup,
                usesExpandedLayout: horizontalSizeClass == .regular
            )

            ZStack(alignment: alignment) {
                if let item {
                    SetupTokens.scrim
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .transition(.opacity)
                        .onTapGesture {
                            guard allowsBackdropDismiss else { return }
                            requestDismiss()
                        }

                    content(item, requestDismiss, cardMaxHeight)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: cardWidth)
                        .background(Theme.homeDialogBackground)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.dialogCornerRadius, style: .continuous))
                        .shadow(color: SetupTokens.shadow, radius: SetupTokens.shadowBlur, y: Theme.spacing)
                        .contentShape(Rectangle())
                        .onTapGesture { }
                        .padding(.top, topInset)
                        .padding(.bottom, bottomInset)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeInOut(duration: 0.2), value: item?.id)
        }
        .allowsHitTesting(item != nil)
    }

    private func requestDismiss() {
        item = nil
    }
}

/// Setup 二级系统 sheet 的紧凑高度：只占内容所需高度，不再默认顶到全屏或半屏以上。
struct CompactSetupSheetModifier: ViewModifier {
    let height: CGFloat

    func body(content: Content) -> some View {
        content
            .presentationDetents([.height(height)])
            .presentationDragIndicator(.hidden)
            .presentationCornerRadius(24)
    }
}

extension View {
    func compactSetupSheet(height: CGFloat) -> some View {
        modifier(CompactSetupSheetModifier(height: height))
    }
}

extension View {
    /// iOS 26/27 的原生玻璃开关绘制宽度略大于布局宽度；在自定义 ScrollView、卡片行内
    /// 紧贴右侧边界时圆角会被裁切。所有自定义开关行统一保留 4pt 绘制余量。
    func trailingSwitchClearance() -> some View {
        padding(.trailing, Theme.xs)
    }
}
