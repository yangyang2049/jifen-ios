//
//  CustomDialogs.swift
//  jifen
//
//  对齐安卓 ui/dialog/CustomConfirmDialog.kt：
//  - CustomConfirmDialog：圆角 20 卡片、标题/正文居中、胶囊双按钮（取消在左、确认在右）
//  手机卡片宽 280，regular 布局 400（安卓 confirmDialogMaxWidthDp）。
//

import SwiftUI

/// 与触发按钮保持空间关系的系统帮助 Popover。
/// 不指定呈现背景，让 iOS 26 使用 Liquid Glass，旧系统自动回退到原生材质。
/// 小屏（如 iPhone SE）上靠下的按钮下方空间不足，会自动改为向锚点上方展开。
struct SystemHelpButton: View {
    let title: String
    let message: String
    var iconFontSize: CGFloat = 15
    var iconColor: Color = Theme.textSecondary
    var accessibilityIdentifier: String? = nil
    /// 手动指定箭头边（.top = 气泡在锚点下方展开、.bottom = 在上方展开）；nil 时自动判断。
    var preferredArrowEdge: Edge? = nil
    /// 较长的说明使用可滚动页面，避免紧凑屏幕上的 popover 裁切正文。
    var showsDetailSheet = false
    /// 图文说明可复用同一套系统 Sheet、标题和关闭按钮。
    var detailSheetContent: AnyView? = nil
    var detailSheetDetents: Set<PresentationDetent> = [.medium, .large]
    var onOpen: (() -> Void)? = nil

    @State private var isPopoverPresented = false
    @State private var isSheetPresented = false
    @State private var fitsBelowAnchor = true
    @State private var popoverContentHeight: CGFloat = 260
    @State private var popoverAvailableHeight: CGFloat = 260

    var body: some View {
        Button {
            onOpen?()
            if showsDetailSheet {
                isSheetPresented = true
            } else {
                isPopoverPresented = true
            }
        } label: {
            Image(systemName: "questionmark.circle")
                .font(.system(size: iconFontSize, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: 28, height: 28)
                // 可见图标仍是 28，热区扩到 44（与安卓 48dp / 鸿蒙 44vp 的「?」同口径），不改布局占位。
                .contentShape(Rectangle().inset(by: -8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .modifier(OptionalAccessibilityIdentifier(identifier: accessibilityIdentifier))
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { updatePopoverSpace(anchorFrame: geo.frame(in: .global)) }
                    .onChange(of: isPopoverPresented) { _, presented in
                        guard presented else { return }
                        updatePopoverSpace(anchorFrame: geo.frame(in: .global))
                    }
            }
        )
        .popover(
            isPresented: $isPopoverPresented,
            attachmentAnchor: .rect(.bounds),
            arrowEdge: preferredArrowEdge ?? (fitsBelowAnchor ? .top : .bottom)
        ) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)

                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    ceil(geometry.size.height)
                } action: { height in
                    popoverContentHeight = height
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(idealWidth: 280, maxWidth: 320, alignment: .leading)
            .frame(height: min(popoverContentHeight, popoverAvailableHeight))
            .presentationCompactAdaptation(.popover)
        }
        .sheet(isPresented: $isSheetPresented) {
            NavigationStack {
                ScrollView {
                    Group {
                        if let detailSheetContent {
                            detailSheetContent
                        } else {
                            Text(message)
                                .font(.body)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        ModalCloseButton {
                            isSheetPresented = false
                        }
                    }
                }
            }
            .presentationDetents(detailSheetDetents)
        }
    }

    /// 根据锚点上下的可用空间选择展开方向，并限制可滚动气泡的高度。
    private func updatePopoverSpace(anchorFrame: CGRect) {
        let windowHeight = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.bounds.height }
            .first ?? AppScreen.bounds.height
        let below = windowHeight - anchorFrame.maxY
        let above = anchorFrame.minY
        fitsBelowAnchor = below >= min(260, above)
        let arrowEdge = preferredArrowEdge ?? (fitsBelowAnchor ? .top : .bottom)
        let availableHeight = arrowEdge == .top ? below : above
        // Leave room for the popover arrow and the screen edges; long text scrolls inside.
        popoverAvailableHeight = max(80, min(480, availableHeight - 44))
    }
}

private struct OptionalAccessibilityIdentifier: ViewModifier {
    let identifier: String?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let identifier {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}

/// 安卓 ToolWhistleRed
private let customDialogConfirmRed = Color(hex: "FF3B30")

private var customDialogMaxWidth: CGFloat {
    Theme.usesPadLayout ? 400 : 280
}

/// 居中确认卡片，共用弹窗圆角、内边距和标题字体。
private struct CustomDialogCard<Content: View>: View {
    let title: String
    var titleFont: Font = Theme.dialogTitleFont
    var titleBarHeight: CGFloat? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(titleFont)
                .foregroundColor(Theme.textPrimary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .frame(height: titleBarHeight)
                .padding(.bottom, titleBarHeight == nil ? Theme.md : 0)

            content()
        }
        .padding(.horizontal, Theme.lg)
        .padding(.top, titleBarHeight == nil ? Theme.lg : 0)
        .padding(.bottom, Theme.lg)
        .frame(maxWidth: customDialogMaxWidth)
        .background(
            RoundedRectangle(cornerRadius: Theme.dialogCornerRadius)
                .fill(Theme.dialogSurfaceBackground)
                .shadow(color: .black.opacity(0.25), radius: 8)
        )
    }
}

/// 胶囊按钮（默认最小高 48，文字 16 SemiBold）；字号与高度随动态字体缩放，长文案可自然换行增高。
private struct CustomDialogPillButton: View {
    let title: String
    let background: Color
    let foreground: Color
    /// 可选的固定字体与高度；Setup 二级弹窗传入第一层按钮规格，未传时沿用通用弹窗规格。
    var font: Font? = nil
    var minimumHeightOverride: CGFloat? = nil
    let action: () -> Void

    @ScaledMetric(relativeTo: .body) private var fontSize: CGFloat = 16
    @ScaledMetric(relativeTo: .body) private var minimumHeight: CGFloat = 48

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(font ?? .system(size: fontSize, weight: .semibold))
                .foregroundColor(foreground)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Theme.padding)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: minimumHeightOverride ?? minimumHeight)
                .background(Capsule().fill(background))
        }
        .buttonStyle(.plain)
    }
}

/// 全屏遮罩 + 居中卡片；点遮罩取消（安卓 dismissOnClickOutside）。
private struct CustomDialogScrim<Content: View>: View {
    let onDismiss: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            Theme.scoreboardDialogScrim
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)
                .transition(.opacity)

            content()
                .padding(.horizontal, Theme.lg)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
        }
    }
}

struct CustomConfirmDialog: View {
    let title: String
    let message: String
    let confirmText: String
    var cancelText: String? = nil
    var confirmColor: Color = customDialogConfirmRed
    var confirmForeground: Color? = nil
    /// 标题字体与标题栏高度；默认沿用通用确认弹窗样式，Setup 二级弹窗可传第一层规格。
    var titleFont: Font = Theme.dialogTitleFont
    var titleBarHeight: CGFloat? = nil
    /// 操作按钮字体与高度覆盖；Setup 二级弹窗可传第一层按钮规格。
    var cancelFont: Font? = nil
    var confirmFont: Font? = nil
    var actionHeight: CGFloat? = nil
    /// 操作按钮改为纵向堆叠；用于窄屏上文案较长的双按钮确认弹窗，避免横向挤压折行。
    var stacksActionsVertically: Bool = false
    /// 纵向堆叠时把确认按钮放在上方（对齐安卓/鸿蒙主操作在上的弹窗）。
    var primaryActionFirst: Bool = false
    let onConfirm: () -> Void
    /// 取消按钮独立回调；未提供时与点遮罩一样走 onDismiss（安卓 dismissOnClickOutside 语义）。
    var onCancel: (() -> Void)? = nil
    let onDismiss: () -> Void

    var body: some View {
        CustomDialogScrim(onDismiss: onDismiss) {
            CustomDialogCard(title: title, titleFont: titleFont, titleBarHeight: titleBarHeight) {
                Text(message)
                    .font(.system(size: Theme.fontBody1))
                    .foregroundColor(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, Theme.lg)

                Group {
                    if stacksActionsVertically {
                        VStack(spacing: 12) {
                            if primaryActionFirst {
                                confirmAction
                                if let cancelText {
                                    cancelAction(cancelText)
                                }
                            } else {
                                actions
                            }
                        }
                    } else {
                        HStack(spacing: 16) {
                            actions
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        if let cancelText {
            cancelAction(cancelText)
        }
        confirmAction
    }

    private func cancelAction(_ title: String) -> some View {
        CustomDialogPillButton(
            title: title,
            background: Theme.controlBackground,
            foreground: Theme.textPrimary,
            font: cancelFont,
            minimumHeightOverride: actionHeight,
            action: onCancel ?? onDismiss
        )
    }

    private var confirmAction: some View {
        CustomDialogPillButton(
            title: confirmText,
            background: confirmColor,
            foreground: confirmForeground ?? Theme.actionForeground(on: confirmColor),
            font: confirmFont,
            minimumHeightOverride: actionHeight,
            action: onConfirm
        )
    }
}
