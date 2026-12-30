import SwiftUI

/// 台球弹窗主体自适应滚动容器（仅适用于非文本输入的选择面板）：内容放得下时不启滚动，超出时自动切入滚动。
/// 含 `TextField` 的弹窗不要包在 `ViewThatFits` 里，避免键盘改变高度时切换子树导致焦点丢失。
struct BilliardsPanelContent<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            content().fixedSize(horizontal: false, vertical: true)
            AdaptiveSetupDialogScrollView(maxHeight: maxHeight, bottomClearance: 0, content: content)
                .scrollDismissesKeyboard(.interactively)
        }
        .frame(maxHeight: maxHeight)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// 台球弹窗共用卡片底板（三人台球 / 双打黑八共用）。
/// 主体恒定使用单个 `AdaptiveSetupDialogScrollView` 子树，保证键盘弹起/收起时内部 `TextField` 身份稳定不丢焦点，
/// 同时底部操作栏（保存/取消）固定在滚动区之外保持可达。
struct BilliardsPopupBackdrop<Content: View, Actions: View>: View {
    let onTapOutside: () -> Void
    let maxWidth: CGFloat
    let scrollable: Bool
    let surfaceColor: Color
    let content: Content
    let actions: Actions

    init(
        onTapOutside: @escaping () -> Void,
        maxWidth: CGFloat = 340,
        scrollable: Bool = false,
        surfaceColor: Color = Theme.scoreboardDialogSurface,
        @ViewBuilder content: () -> Content,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.onTapOutside = onTapOutside
        self.maxWidth = maxWidth
        self.scrollable = scrollable
        self.surfaceColor = surfaceColor
        self.content = content()
        self.actions = actions()
    }

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 300
            let inset: CGFloat = compact ? 8 : 16
            let hasActions = Actions.self != EmptyView.self
            let footerHeight: CGFloat = hasActions ? 46 + inset : 0
            let verticalMargin: CGFloat = compact ? 4 : 12
            ZStack {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture(perform: onTapOutside)
                VStack(spacing: hasActions ? inset : 0) {
                    AdaptiveSetupDialogScrollView(
                        maxHeight: max(44, proxy.size.height - 2 * inset - footerHeight - verticalMargin),
                        bottomClearance: compact && hasActions ? 8 : 0
                    ) {
                        content
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .scrollBounceBehavior(.basedOnSize)
                    actions
                }
                .fixedSize(horizontal: false, vertical: scrollable ? false : true)
                .padding(.vertical, inset)
                .padding(.horizontal, Theme.padding)
                .frame(maxWidth: maxWidth)
                .background(surfaceColor)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.horizontal, Theme.padding)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// 台球弹窗共用胶囊按钮。实色绿主操作按钮显式固定白色前景，避免对比度漂移。
struct BilliardsPopupButton: View {
    let label: String
    var primary: Bool = false
    var enabled: Bool = true
    var showsSwap: Bool = false
    var primaryBackground: Color = Theme.Billiards.selected
    var secondaryBackground: Color = Theme.scoreboardDialogControl
    var id: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if showsSwap { Image(systemName: "arrow.left.arrow.right") }
                Text(label)
            }
            .font(.system(size: 16, weight: primary ? .bold : .medium))
            .foregroundStyle(primary ? Color.white : Color.white.opacity(0.9))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(primary ? primaryBackground : secondaryBackground)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityIdentifier(id)
    }
}

/// 台球弹窗共用顶部标题 + 关闭按钮栏。
struct BilliardsPopupHeader: View {
    let title: String
    var closeColor: Color = BilliardsScoreboardPalette.secondaryText
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
            Spacer(minLength: 0)
            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(closeColor)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// 台球弹窗共用二次确认框（供三人台球、双打黑八复用，保留各自无障碍 ID）。
struct BilliardsConfirmPopup: View {
    let title: String
    let message: String
    let confirmLabel: String
    let cancelLabel: String
    var cancelID: String
    var confirmID: String
    var maxWidth: CGFloat = 340
    var messageMinHeight: CGFloat = 68
    var messageColor: Color = BilliardsScoreboardPalette.secondaryText
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        BilliardsPopupBackdrop(onTapOutside: onCancel, maxWidth: maxWidth) {
            VStack(spacing: 14) {
                Text(title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)
                Text(message)
                    .font(.system(size: 14))
                    .foregroundStyle(messageColor)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: messageMinHeight, alignment: .center)
                HStack(spacing: 10) {
                    BilliardsPopupButton(label: cancelLabel, id: cancelID, action: onCancel)
                    BilliardsPopupButton(label: confirmLabel, primary: true, id: confirmID, action: onConfirm)
                }
            }
        }
    }
}

/// 台球弹窗共用多席位选手改名弹窗（三人 3 席 / 双打 4 席共用）。
struct BilliardsEditNamesPopup: View {
    let seatCount: Int
    let title: String
    let cancelLabel: String
    let saveLabel: String
    let fieldIDPrefix: String
    let cancelID: String
    let saveID: String
    var maxWidth: CGFloat = 340
    var placeholderColor: Color = BilliardsScoreboardPalette.secondaryText
    let seatDotColor: (Int) -> Color
    let placeholderForSeat: (Int) -> String
    let onCancel: () -> Void
    let onSave: ([String]) -> Void

    @State private var drafts: [String]

    init(
        seatCount: Int,
        names: [String],
        title: String,
        cancelLabel: String,
        saveLabel: String,
        fieldIDPrefix: String,
        cancelID: String,
        saveID: String,
        maxWidth: CGFloat = 340,
        placeholderColor: Color = BilliardsScoreboardPalette.secondaryText,
        seatDotColor: @escaping (Int) -> Color,
        placeholderForSeat: @escaping (Int) -> String,
        onCancel: @escaping () -> Void,
        onSave: @escaping ([String]) -> Void
    ) {
        self.seatCount = seatCount
        self.title = title
        self.cancelLabel = cancelLabel
        self.saveLabel = saveLabel
        self.fieldIDPrefix = fieldIDPrefix
        self.cancelID = cancelID
        self.saveID = saveID
        self.maxWidth = maxWidth
        self.placeholderColor = placeholderColor
        self.seatDotColor = seatDotColor
        self.placeholderForSeat = placeholderForSeat
        self.onCancel = onCancel
        self.onSave = onSave
        _drafts = State(initialValue: Array(names.prefix(seatCount)))
    }

    var body: some View {
        BilliardsPopupBackdrop(onTapOutside: onCancel, maxWidth: maxWidth) {
            VStack(spacing: 10) {
                BilliardsPopupHeader(title: title, closeColor: placeholderColor, onCancel: onCancel)
                ForEach(0..<seatCount, id: \.self) { seat in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(seatDotColor(seat))
                            .frame(width: 9, height: 9)
                        TextField(
                            "",
                            text: bindingForSeat(seat),
                            prompt: Text(placeholderForSeat(seat))
                                .foregroundStyle(placeholderColor.opacity(0.6))
                        )
                        .font(.system(size: 15))
                        .foregroundStyle(Color.white)
                        .submitLabel(.done)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, Theme.spacing)
                        .frame(height: 42)
                        .background(Theme.scoreboardDialogControl)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityIdentifier("\(fieldIDPrefix)_\(seat)")
                    }
                }
            }
        } actions: {
            HStack(spacing: 10) {
                BilliardsPopupButton(label: cancelLabel, id: cancelID, action: onCancel)
                BilliardsPopupButton(label: saveLabel, primary: true, id: saveID) {
                    onSave(drafts)
                }
            }
        }
    }

    private func bindingForSeat(_ seat: Int) -> Binding<String> {
        Binding(
            get: { drafts.indices.contains(seat) ? drafts[seat] : "" },
            set: { value in
                while drafts.count < seatCount { drafts.append("") }
                drafts[seat] = value
            }
        )
    }
}

/// 台球全屏投屏连接浮层（三人台球 / 双打黑八共用）。
struct BilliardsCastOverlay: View {
    let title: String
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Text(title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color.white)
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("cast_close")
                }
                .padding(.horizontal, Theme.padding)
                CastConnectionView()
            }
        }
    }
}

/// 台球半透明遮罩浮层（三人台球 / 双打黑八共用）。
struct BilliardsDimmedOverlay<Content: View>: View {
    let opacity: Double
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat
    let content: Content

    init(
        opacity: Double = 0.58,
        horizontalPadding: CGFloat = 0,
        verticalPadding: CGFloat = 0,
        @ViewBuilder content: () -> Content
    ) {
        self.opacity = opacity
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
        self.content = content()
    }

    var body: some View {
        ZStack {
            Color.black.opacity(opacity).ignoresSafeArea()
            content
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, verticalPadding)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
