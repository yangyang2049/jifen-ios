import SwiftUI
import UIKit

/// Aligns with Android `ScoreCustomAdjustDialog` / HOS `CustomAdjustPanel`.
struct ScoreCustomAdjustPanel: View {
    let targetName: String
    let currentScore: Int
    let onDismiss: () -> Void
    let onAdjust: (Int) -> Void

    @State private var sign: Int = 1
    @State private var customValue: String = ""
    @State private var showCustomInput = false
    @State private var showInvalidToast = false
    @State private var keyboardMinY: CGFloat?
    @State private var measuredHeaderHeight: CGFloat = 0
    @State private var scrollableContentHeight: CGFloat = 0

    @FocusState private var isCustomFieldFocused: Bool

    private let firstPresetRow = Array(1...5)
    private let secondPresetRow = Array(6...9)
    private let customInputAnchorID = "score_custom_adjust_input_anchor"

    var body: some View {
        GeometryReader { geometry in
            let containerGlobalMaxY = geometry.frame(in: .global).maxY
            let residualKeyboardOverlap: CGFloat = {
                guard !Theme.usesPadLayout, let keyboardMinY else { return 0 }
                return max(0, containerGlobalMaxY - keyboardMinY)
            }()
            let availableHeight = max(120, geometry.size.height - residualKeyboardOverlap)
            let compactHeight = availableHeight < 400
            let tightHeight = availableHeight < 260
            let verticalMargin: CGFloat = tightHeight ? 6 : (compactHeight ? 10 : 20)
            let horizontalPadding: CGFloat = tightHeight ? 20 : 24
            let sectionSpacing: CGFloat = tightHeight ? 12 : (compactHeight ? 16 : 22)
            let bodyTopPadding: CGFloat = tightHeight ? 6 : (compactHeight ? 14 : 16)
            let bodyBottomPadding: CGFloat = tightHeight ? 14 : (compactHeight ? 16 : 22)
            let buttonHeight: CGFloat = tightHeight ? 46 : (compactHeight ? 54 : 62)
            let inputControlHeight: CGFloat = tightHeight ? 46 : 50
            let panelWidth = Theme.dialogWidth(
                availableWidth: geometry.size.width,
                role: .scoreAdjustment
            )
            let maxPanelHeight = max(120, availableHeight - verticalMargin * 2)
            let fallbackHeaderHeight: CGFloat = tightHeight ? 48 : (compactHeight ? 84 : 100)
            let effectiveHeaderHeight = measuredHeaderHeight > 0 ? measuredHeaderHeight : fallbackHeaderHeight
            let maxScrollHeight = max(64, maxPanelHeight - effectiveHeaderHeight)
            let customInputEstimatedHeight: CGFloat = showCustomInput
                ? sectionSpacing + inputControlHeight + (showInvalidToast ? (tightHeight ? 8 : 10) + 18 : 0)
                : 0
            let estimatedBodyHeight = bodyTopPadding
                + buttonHeight
                + sectionSpacing
                + (buttonHeight * 2 + 12)
                + customInputEstimatedHeight
                + bodyBottomPadding
                + 1
            let resolvedBodyHeight = scrollableContentHeight > 0 ? scrollableContentHeight : estimatedBodyHeight
            let needsScrolling = resolvedBodyHeight > maxScrollHeight + 1
            let scrollViewportHeight = min(resolvedBodyHeight, maxScrollHeight)
            let opticalOffsetY: CGFloat = (tightHeight || needsScrolling || isCustomFieldFocused)
                ? 0
                : (compactHeight ? 4 : 10)

            ZStack {
                Theme.scoreboardDialogScrim
                    .ignoresSafeArea()
                    .onTapGesture(perform: dismissPanel)

                VStack(spacing: 0) {
                    panelHeader(
                        compactHeight: compactHeight,
                        tightHeight: tightHeight,
                        horizontalPadding: horizontalPadding
                    )
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        ceil(proxy.size.height)
                    } action: { newHeight in
                        if abs(measuredHeaderHeight - newHeight) > 0.5 {
                            measuredHeaderHeight = newHeight
                        }
                    }

                    ScrollViewReader { scrollProxy in
                        ScrollView(.vertical, showsIndicators: needsScrolling) {
                            VStack(spacing: 0) {
                                VStack(spacing: sectionSpacing) {
                                    HStack(spacing: 14) {
                                        signButton(
                                            selected: sign > 0,
                                            selectedColor: Theme.primary,
                                            systemName: "plus",
                                            labelKey: "score_custom_adjust_increment",
                                            labelFallback: "加分",
                                            height: buttonHeight
                                        ) {
                                            sign = 1
                                            isCustomFieldFocused = false
                                            showCustomInput = false
                                            customValue = ""
                                            showInvalidToast = false
                                        }
                                        signButton(
                                            selected: sign < 0,
                                            selectedColor: Color(hex: "E5484D"),
                                            systemName: "minus",
                                            labelKey: "score_custom_adjust_decrement",
                                            labelFallback: "减分",
                                            height: buttonHeight
                                        ) {
                                            sign = -1
                                            isCustomFieldFocused = false
                                            showCustomInput = false
                                            customValue = ""
                                            showInvalidToast = false
                                        }
                                    }

                                    VStack(spacing: 12) {
                                        HStack(spacing: 12) {
                                            ForEach(firstPresetRow, id: \.self) { value in
                                                presetButton(value: value, height: buttonHeight)
                                            }
                                        }
                                        HStack(spacing: 12) {
                                            ForEach(secondPresetRow, id: \.self) { value in
                                                presetButton(value: value, height: buttonHeight)
                                            }
                                            Button {
                                                if showCustomInput {
                                                    isCustomFieldFocused = true
                                                } else {
                                                    showCustomInput = true
                                                }
                                            } label: {
                                                Image(systemName: "ellipsis")
                                                    .font(.system(size: 24, weight: .bold))
                                                    .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                                                    .frame(maxWidth: .infinity)
                                                    .frame(height: buttonHeight)
                                                    .background(Theme.scoreboardDialogControl)
                                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                            }
                                            .buttonStyle(.plain)
                                            .accessibilityLabel(Text(NSLocalizedString("score_custom_adjust_custom_value_placeholder", value: "自定义分值", comment: "")))
                                        }
                                    }

                                    if showCustomInput {
                                        VStack(spacing: tightHeight ? 8 : 10) {
                                            HStack(spacing: 10) {
                                                TextField(
                                                    NSLocalizedString(
                                                        "score_custom_adjust_custom_value_placeholder",
                                                        value: "自定义分值",
                                                        comment: ""
                                                    ),
                                                    text: $customValue
                                                )
                                                .keyboardType(.numberPad)
                                                .submitLabel(.done)
                                                .textFieldStyle(.plain)
                                                .focused($isCustomFieldFocused)
                                                .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                                                .padding(.horizontal, 14)
                                                .frame(minWidth: 0, maxWidth: .infinity)
                                                .frame(height: inputControlHeight)
                                                .background(Theme.scoreboardDialogControl)
                                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                                .onSubmit(applyCustomInput)
                                                .onChange(of: customValue) { _, _ in
                                                    if showInvalidToast { showInvalidToast = false }
                                                }
                                                .toolbar {
                                                    ToolbarItemGroup(placement: .keyboard) {
                                                        Spacer()
                                                        Button(NSLocalizedString("done", value: "完成", comment: "")) {
                                                            isCustomFieldFocused = false
                                                        }
                                                    }
                                                }

                                                if isCustomFieldFocused {
                                                    Button {
                                                        isCustomFieldFocused = false
                                                    } label: {
                                                        Image(systemName: "keyboard.chevron.compact.down")
                                                            .font(.system(size: 17, weight: .medium))
                                                            .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                                                            .frame(width: inputControlHeight, height: inputControlHeight)
                                                            .background(Theme.scoreboardDialogControl)
                                                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                                            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                                    }
                                                    .buttonStyle(.plain)
                                                    .accessibilityLabel(NSLocalizedString("done", value: "完成", comment: ""))
                                                }

                                                Button(action: applyCustomInput) {
                                                    Text(NSLocalizedString("score_custom_adjust_apply", value: "应用", comment: ""))
                                                        .font(.system(size: 16, weight: .semibold))
                                                        .foregroundStyle(.white)
                                                        .lineLimit(1)
                                                        .fixedSize(horizontal: true, vertical: false)
                                                        .padding(.horizontal, 20)
                                                        .frame(height: inputControlHeight)
                                                        .background(Theme.primary)
                                                        .clipShape(Capsule())
                                                }
                                                .buttonStyle(.plain)
                                            }

                                            if showInvalidToast {
                                                Text(NSLocalizedString("score_custom_adjust_invalid_value", value: "请输入有效分值", comment: ""))
                                                    .font(.system(size: 13))
                                                    .foregroundStyle(Color(hex: "E5484D"))
                                            }
                                        }
                                    }
                                }
                                .padding(.horizontal, horizontalPadding)
                                .padding(.top, bodyTopPadding)
                                .padding(.bottom, bodyBottomPadding)

                                Color.clear
                                    .frame(height: 1)
                                    .id(customInputAnchorID)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .onGeometryChange(for: CGFloat.self) { proxy in
                                ceil(proxy.size.height)
                            } action: { newHeight in
                                if abs(scrollableContentHeight - newHeight) > 0.5 {
                                    scrollableContentHeight = newHeight
                                }
                            }
                        }
                        .scrollDisabled(!needsScrolling)
                        .scrollBounceBehavior(.basedOnSize)
                        .scrollDismissesKeyboard(.interactively)
                        .onChange(of: showCustomInput) { _, shown in
                            guard shown else { return }
                            scrollToCustomInput(scrollProxy, delay: 0.05)
                        }
                        .onChange(of: isCustomFieldFocused) { _, focused in
                            guard focused, showCustomInput else { return }
                            scrollToCustomInput(scrollProxy, delay: 0.05)
                            scrollToCustomInput(scrollProxy, delay: 0.25)
                        }
                        .onChange(of: availableHeight) { _, _ in
                            guard showCustomInput else { return }
                            scrollToCustomInput(scrollProxy, delay: 0.05)
                        }
                        .onChange(of: showInvalidToast) { _, shown in
                            guard shown, showCustomInput else { return }
                            scrollToCustomInput(scrollProxy, delay: 0.05)
                        }
                    }
                    .frame(height: scrollViewportHeight)
                }
                .frame(width: panelWidth)
                .frame(maxHeight: needsScrolling ? maxPanelHeight : nil)
                .background(Theme.scoreboardDialogSurface)
                .clipShape(RoundedRectangle(cornerRadius: tightHeight ? 22 : 28, style: .continuous))
                .offset(y: opticalOffsetY)
                .padding(.vertical, verticalMargin)
                .padding(.bottom, residualKeyboardOverlap)
            }
        }
        .environment(\.colorScheme, .dark)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { notification in
            guard let endFrame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else {
                return
            }
            keyboardMinY = endFrame.height > 1 ? endFrame.minY : nil
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardMinY = nil
        }
        .onChange(of: showCustomInput) { _, shown in
            // 点击"…"出现自定义输入框后自动聚焦打开键盘，稍等视图插入完成
            guard shown else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                if showCustomInput {
                    isCustomFieldFocused = true
                }
            }
        }
    }

    @ViewBuilder
    private func panelHeader(
        compactHeight: Bool,
        tightHeight: Bool,
        horizontalPadding: CGFloat
    ) -> some View {
        if tightHeight {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: sign > 0 ? "plus" : "minus")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(sign > 0 ? Theme.primary : Color(hex: "E5484D"))
                    .clipShape(Circle())
                    .layoutPriority(3)
                Text(targetName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(minWidth: 64, alignment: .leading)
                    .layoutPriority(0)
                Spacer(minLength: 0)
                Text("\(currentScore)")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                    .allowsTightening(true)
                    .layoutPriority(2)
                closeButton
                    .layoutPriority(3)
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.top, 10)
            .padding(.bottom, 6)
        } else {
            VStack(spacing: compactHeight ? 12 : 16) {
                Capsule()
                    .fill(Color.white.opacity(0.34))
                    .frame(width: 52, height: 5)
                    .padding(.top, 2)
                    .onTapGesture(perform: dismissPanel)

                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(targetName)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text(NSLocalizedString("score_custom_adjust_label", value: "自定义加减分", comment: ""))
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.scoreboardDialogTextSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .frame(minWidth: 72, alignment: .leading)
                    .layoutPriority(0)

                    Spacer(minLength: 0)

                    Text("\(currentScore)")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.45)
                        .allowsTightening(true)
                        .layoutPriority(2)

                    closeButton
                        .layoutPriority(3)
                }
                .padding(.bottom, compactHeight ? 2 : 6)
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.top, compactHeight ? 14 : 18)
        }
    }

    private func presetButton(value: Int, height: CGFloat) -> some View {
        Button {
            apply(value)
        } label: {
            Text("\(value)")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(Theme.scoreboardDialogControl)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var closeButton: some View {
        Button(action: dismissPanel) {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.scoreboardDialogTextSecondary)
                .frame(width: 30, height: 30)
                .background(Theme.scoreboardDialogControl)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .frame(width: 32, height: 32)
        .contentShape(Rectangle().inset(by: -6))
        .accessibilityLabel(NSLocalizedString("cancel", value: "取消", comment: ""))
    }

    private func scrollToCustomInput(_ proxy: ScrollViewProxy, delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard showCustomInput else { return }
            withAnimation(.easeOut(duration: 0.18)) {
                proxy.scrollTo(customInputAnchorID, anchor: .bottom)
            }
        }
    }

    private func signButton(
        selected: Bool,
        selectedColor: Color,
        systemName: String,
        labelKey: String,
        labelFallback: String,
        height: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            if !selected { VibrationManager.shared.vibrateSelection() }
            action()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: systemName)
                    .font(.system(size: 18, weight: .bold))
                Text(NSLocalizedString(labelKey, value: labelFallback, comment: ""))
                    .font(.system(size: 17, weight: .semibold))
            }
            .foregroundStyle(selected ? Color.white : Theme.scoreboardDialogTextPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(selected ? selectedColor : Theme.scoreboardDialogControl)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(NSLocalizedString(labelKey, value: labelFallback, comment: ""))
    }

    private func dismissPanel() {
        isCustomFieldFocused = false
        onDismiss()
    }

    private func apply(_ value: Int) {
        isCustomFieldFocused = false
        onAdjust(sign * value)
        onDismiss()
    }

    private func applyCustomInput() {
        let trimmed = customValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed), value >= 1 else {
            showInvalidToast = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                showInvalidToast = false
            }
            return
        }
        apply(value)
    }
}
