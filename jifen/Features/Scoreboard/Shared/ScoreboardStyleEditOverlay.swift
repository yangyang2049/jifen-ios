//
//  ScoreboardStyleEditOverlay.swift
//  jifen
//
//  阶段 3：全屏样式编辑悬浮层，1:1 对齐安卓 ScoreboardStyleEditOverlay.kt：
//  常态只绘制顶部确认/退出与右下角收起式工具入口；打开面板时创建阻断触摸的遮罩与锚定面板。
//

import ScoreCore
import SwiftUI
import PhotosUI

// MARK: - 面板类型与共享 UI 状态（对齐 ScoreboardStyleEditorUiState.kt）

enum ScoreboardStyleEditPanel: Equatable {
    case none
    case background
    case server
    case font
    case theme
    case element
}

@MainActor
@Observable
final class ScoreboardStyleEditorUiState {
    private(set) var activePanel: ScoreboardStyleEditPanel = .none
    private(set) var activeElementKey: ScoreboardStyleElementKeyV2 = .teamName
    private(set) var activeElementSlot: ScoreboardStyleSlotKeyV2 = .sideLeft

    var isPanelOpen: Bool { activePanel != .none }

    func openElement(_ key: ScoreboardStyleElementKeyV2, slot: ScoreboardStyleSlotKeyV2) {
        activeElementKey = key
        activeElementSlot = slot
        activePanel = .element
    }

    func openBackground(_ slot: ScoreboardStyleSlotKeyV2 = .sideLeft) {
        activeElementSlot = slot
        activePanel = .background
    }

    func openPanel(_ panel: ScoreboardStyleEditPanel) {
        guard panel != .none else { return }
        activePanel = panel
    }

    func closePanel() {
        activePanel = .none
    }

    func reset() {
        activePanel = .none
        activeElementSlot = .sideLeft
    }
}

private struct ScoreboardStyleEditorUiStateKey: EnvironmentKey {
    static let defaultValue: ScoreboardStyleEditorUiState? = nil
}

private struct ScoreboardStyleEditingActiveKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// 编辑态下注入，供渲染元素点选（styleElementSelectable）使用。
    var scoreboardStyleEditorUiState: ScoreboardStyleEditorUiState? {
        get { self[ScoreboardStyleEditorUiStateKey.self] }
        set { self[ScoreboardStyleEditorUiStateKey.self] = newValue }
    }

    var scoreboardStyleEditingActive: Bool {
        get { self[ScoreboardStyleEditingActiveKey.self] }
        set { self[ScoreboardStyleEditingActiveKey.self] = newValue }
    }
}

/// 编辑态下把计分板元素变成可点选目标：白框高亮 + 点击打开元素面板（对齐安卓 styleElementSelectable）。
struct ScoreboardStyleElementSelectableModifier: ViewModifier {
    let elementKey: ScoreboardStyleElementKeyV2
    var slotKey: ScoreboardStyleSlotKeyV2?
    var borderWidth: CGFloat = 2
    var cornerRadius: CGFloat = 10
    var contentPadding: CGFloat = 0

    @Environment(\.scoreboardStylePreviewSwapped) private var previewSwapped
    @Environment(\.scoreboardStyleEditingActive) private var editing
    @Environment(\.scoreboardStyleEditorUiState) private var uiState

    private var selectedSlot: ScoreboardStyleSlotKeyV2 {
        guard previewSwapped else { return slotKey ?? .sideLeft }
        if slotKey == .sideLeft { return .sideRight }
        if slotKey == .sideRight { return .sideLeft }
        return slotKey ?? .sideLeft
    }

    func body(content: Content) -> some View {
        if editing, let uiState {
            content
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.6), lineWidth: borderWidth)
                )
                .padding(contentPadding)
                .contentShape(RoundedRectangle(cornerRadius: cornerRadius + contentPadding, style: .continuous))
                .highPriorityGesture(TapGesture().onEnded { uiState.openElement(elementKey, slot: selectedSlot) })
                .accessibilityIdentifier("style_element_\(elementKey.rawValue)_\((slotKey ?? .sideLeft).rawValue)")
        } else {
            content
        }
    }
}

extension View {
    func styleElementSelectable(
        _ elementKey: ScoreboardStyleElementKeyV2,
        slotKey: ScoreboardStyleSlotKeyV2? = nil,
        borderWidth: CGFloat = 2,
        cornerRadius: CGFloat = 10,
        contentPadding: CGFloat = 0
    ) -> some View {
        modifier(ScoreboardStyleElementSelectableModifier(
            elementKey: elementKey,
            slotKey: slotKey,
            borderWidth: borderWidth,
            cornerRadius: cornerRadius,
            contentPadding: contentPadding
        ))
    }
}

// MARK: - 常量（对齐安卓面板配色与预设色板）

private enum StyleEditPalette {
    static let accentGreen = Color(hex: "30D158")
    static let accentGreenSoft = Color.white.opacity(0.16)
    static let accentGreenSubtle = Color.white.opacity(0.08)
    /// 工作台整体底色（与安卓 ScoreboardStyleEditOverlay `0xFF0E131A` 一致）。
    static let workbenchCanvas = Color(hex: "0E131A")
    /// 元素面板比普通面板再亮一档，保证选中态与正文可读。
    static let elementPanelBackground = Color(hex: "1F252D")
    /// 面板内控件/胶囊底色（对齐安卓 `0xFF272D35`）。
    static let controlBackground = Color(hex: "272D35")

    /// 常用背景色板（对齐安卓 BACKGROUND_PRESET_COLORS）。
    static let backgroundPresets = [
        "FFFFFF", "FF3B30", "FF9500", "FFCC00", "34C759",
        "00C7BE", "0A84FF", "5856D6", "FF2D55", "111111",
        "F2F2F7", "C7C7CC", "8E8E93", "48484A", "D9C2A3",
        "C2D1C0", "A9C4D8", "C6B8D6", "D6A8B8", "C9C3A5"
    ]

    /// 约束色板：可作为文字颜色候选（对齐安卓 TEXT_COLOR_CANDIDATES）。
    static let textColorCandidates = [
        "111111", "FFFFFF", "DDDDDD", "777777", "E53935",
        "EF6C00", "FDD835", "43A047", "00897B", "039BE5", "6A1B9A"
    ]
}

/// 背景编辑目标：单槽位或双侧同色（对齐安卓 BACKGROUND_TARGET_BOTH）。
private enum StyleBackgroundTarget: Equatable {
    case slot(ScoreboardStyleSlotKeyV2)
    case both
}

private extension String {
    /// 归一化 hex（非法时保留原样用于显示）。
    var styleDisplayHex: String {
        ScoreboardStyleProfileV2.normalizedHex(self) ?? self
    }

    var styleColor: Color {
        guard let normalized = ScoreboardStyleProfileV2.normalizedHex(self) else { return .white }
        return Color(hex: normalized)
    }
}

private func styleColorsEqual(_ lhs: String, _ rhs: String) -> Bool {
    guard let a = ScoreboardStyleProfileV2.normalizedHex(lhs),
          let b = ScoreboardStyleProfileV2.normalizedHex(rhs) else { return false }
    return a == b
}

/// 已有色点保持原位，新自定义色追加到末尾。
private func mergeRecentStyleColor(_ colors: [String], _ color: String, limit: Int = 6) -> [String] {
    var saved: [String] = []
    for raw in colors {
        guard let existing = ScoreboardStyleProfileV2.normalizedHex(raw),
              !saved.contains(where: { styleColorsEqual($0, existing) }) else { continue }
        saved.append(existing)
    }
    saved = Array(saved.prefix(max(0, limit)))
    guard let normalized = ScoreboardStyleProfileV2.normalizedHex(color),
          !saved.contains(where: { styleColorsEqual($0, normalized) }) else { return saved }
    return Array((saved + [normalized]).suffix(max(0, limit)))
}

private extension ScoreboardStyleProfileV2 {
    func textStyle(for elementKey: ScoreboardStyleElementKeyV2, slot: ScoreboardStyleSlotKeyV2) -> ScoreboardStyleTextColorV2? {
        elements?.first(where: { $0.elementKey == elementKey })?
            .textColors.first(where: { $0.slotKey == slot })
    }
}

// MARK: - 主悬浮层

/// 全屏样式编辑悬浮层（对齐安卓 ScoreboardStyleEditOverlay）。
struct ScoreboardStyleEditOverlayView: View {
    @ScaledMetric(relativeTo: .subheadline) private var fontSizeHeaderLabelSize: CGFloat = 14
    /// Clearance for previews whose content begins at the very top edge.
    static var topControlsReservedHeight: CGFloat { Theme.usesPadLayout ? 84 : 64 }

    @Bindable var controller: ScoreboardStyleEditorController
    let typographySession: ScoreboardTypographySession?
    let uiState: ScoreboardStyleEditorUiState
    var onCancel: () -> Void

    private var isLargeLayout: Bool { Theme.usesPadLayout }

    @ObservedObject private var displayOutputs = ScoreboardDisplayOutputs.shared
    @State private var previewConsumerID = UUID()
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var photoLoadTask: Task<Void, Never>?
    @State private var imageBusy = false
    @State private var imageError = false
    @State private var imageUndo: ScoreboardPhotoImageUndo?
    @State private var fullPreview = false
    @State private var castPreview = false
    @State private var workbenchTab = "theme"
    @State private var pickHintVisible = false
    @State private var customColorOpen = false
    @State private var recentColors: [String] = []
    @State private var backgroundTarget: StyleBackgroundTarget = .slot(.sideLeft)
    /// 当前预览画布尺寸（随“本机 / 投屏”切换），用于判断字号是否还能放大。
    @State private var previewViewportSize: CGSize = .zero
    @State private var lowContrastNames: [String] = []
    @State private var lowContrastPrompt = false

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                if fullPreview {
                    ZStack {
                        // Keep the clock and bottom statistics clear of the switching controls.
                        workbenchPreview(viewport: previewViewport(geometry.size))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.bottom, 68)
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("scoreboard_style_full_match_preview")
                        VStack {
                            Spacer()
                            previewTargetChips(tagPrefix: "full_preview", floating: true)
                                .frame(width: min(220, max(140, geometry.size.width - 160)))
                                .padding(.bottom, 16)
                        }.frame(maxWidth: .infinity)
                        VStack {
                            Spacer()
                            HStack { Spacer()
                                Button { fullPreview = false } label: {
                                    Image(systemName: "xmark").font(.system(size: 22, weight: .semibold))
                                        .frame(width: 48, height: 48).background(.black.opacity(0.6), in: Circle())
                                }.accessibilityLabel(String(localized: "style_preview_exit"))
                                .accessibilityIdentifier("scoreboard_style_back_to_editor").padding(16)
                            }
                        }
                    }
                } else {
                    // 横屏（可用宽 >= 高）即左右分栏；左右各半、顶栏等高 48，竖线贯穿到底。
                    // 不用固定宽度阈值：手机横屏只有 780pt 左右，定 900 会退化成上下布局。
                    // 横屏时 tab 并进右半顶栏；竖屏时退回设置区顶部。
                    if geometry.size.width >= geometry.size.height {
                        HStack(spacing: 0) {
                            VStack(spacing: 0) {
                                workbenchHeader
                                previewPane(viewport: previewViewport(geometry.size))
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }.frame(width: geometry.size.width * 0.5)
                            Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1)
                            VStack(spacing: 0) {
                                workbenchTabBar
                                workbenchControls(showTabs: false)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }.frame(maxWidth: .infinity)
                        }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        workbenchHeader
                        previewPane(viewport: previewViewport(geometry.size)).frame(height: geometry.size.height * 0.43)
                        workbenchControls(showTabs: true)
                    }
                }
            }
            .background(StyleEditPalette.workbenchCanvas).foregroundStyle(.white)
            .disabled(controller.isSaving || imageBusy)
            .overlay { if imageBusy { ProgressView().tint(.white) } }
            .overlay {
                if lowContrastPrompt {
                    ZStack {
                        Color.black.opacity(0.55).ignoresSafeArea()
                            .onTapGesture { lowContrastPrompt = false }
                        VStack(spacing: 12) {
                            Text(NSLocalizedString("scoreboard_style_contrast_confirm_title",
                                value: "部分文字可能看不清", comment: ""))
                                .font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                            Text(NSLocalizedString("scoreboard_style_contrast_confirm_message",
                                value: "这些文字与背景颜色过于接近：", comment: "")
                                + "\n" + lowContrastNames.joined(separator: "、"))
                                .font(.system(size: 14)).foregroundStyle(.white.opacity(0.72))
                                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 10) {
                                Button { lowContrastPrompt = false } label: {
                                    Text(NSLocalizedString("scoreboard_style_back_to_adjust",
                                        value: "返回调整", comment: ""))
                                        .font(.system(size: 14)).frame(maxWidth: .infinity).frame(minHeight: 44)
                                        .background(Color.white.opacity(0.12), in: Capsule())
                                }.accessibilityIdentifier("scoreboard_style_contrast_back")
                                Button { lowContrastPrompt = false; save() } label: {
                                    Text(NSLocalizedString("scoreboard_style_save_anyway",
                                        value: "仍然保存", comment: ""))
                                        .font(.system(size: 14)).frame(maxWidth: .infinity).frame(minHeight: 44)
                                        .background(StyleEditPalette.accentGreen, in: Capsule())
                                }.accessibilityIdentifier("scoreboard_style_contrast_save")
                            }.buttonStyle(.plain).foregroundStyle(.white).padding(.top, 4)
                        }
                        .padding(22)
                        .frame(maxWidth: 420)
                        .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .padding(.horizontal, 24)
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("scoreboard_style_contrast_prompt")
                }
            }
            // 字号面板需要知道预览画布尺寸，才能判断某元素的字号是否还能放大。
            .onChange(of: previewViewport(geometry.size), initial: true) { _, viewport in
                previewViewportSize = viewport
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("scoreboard_style_editor")
        .ignoresSafeArea(.all, edges: fullPreview ? .all : [])
        .preferredColorScheme(.dark)
        .onAppear {
            LocalScoreboardSyncCoordinator.shared.beginLocalPreviewConsumer(id: previewConsumerID)
        }
        .onDisappear {
            LocalScoreboardSyncCoordinator.shared.endLocalPreviewConsumer(id: previewConsumerID)
        }
        .task { recentColors = PreferencesManager.shared.scoreboardRecentStyleColors }
        .task(id: workbenchTab) {
            pickHintVisible = workbenchTab == "free"
            guard pickHintVisible else { return }
            do {
                try await Task.sleep(for: .milliseconds(2500))
                pickHintVisible = false
            } catch { }
        }
        .task(id: imageUndo) {
            guard imageUndo != nil else { return }
            do { try await Task.sleep(for: .seconds(5)); imageUndo = nil } catch { }
        }
        .onChange(of: uiState.activePanel) { _, panel in
            customColorOpen = false
            switch panel {
            // 背景图主题把发球指示单独成一栏：它是叠加在图片上的元素，不是背景设置。
            case .server: workbenchTab = draft.isPhotoTheme ? "server" : "free"
            case .element: workbenchTab = draft.isPhotoTheme ? "background" : "free"
            case .background: workbenchTab = "background"; backgroundTarget = resolvedInitialBackgroundTarget()
            case .font: workbenchTab = (draft.isPhotoTheme || !capabilities.supportsFont) ? "background" : "font"
            default: workbenchTab = "theme"
            }
        }
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }
            // 快速连续选图时取消上一次：旧任务不得清掉 busy 或回写过期图片。
            photoLoadTask?.cancel()
            imageBusy = true
            photoLoadTask = Task {
                defer {
                    if !Task.isCancelled { imageBusy = false; selectedPhoto = nil }
                }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else {
                        if !Task.isCancelled { imageError = true }
                        return
                    }
                    // ImageIO 解码 + 降采样 + JPEG 编码全部在主线程之外完成（与
                    // ScoreboardPhotoBackground 的 .task 同一策略），只把 Sendable 的
                    // data URL 字符串带回主线程，避免大图阻塞转场/拖动。
                    let encoded = await Task.detached(priority: .userInitiated) {
                        ScoreboardBackdrop.downsample(data).flatMap(ScoreboardBackdrop.jpegDataURL)
                    }.value
                    guard !Task.isCancelled, let encoded else {
                        if !Task.isCancelled { imageError = true }
                        return
                    }
                    var next = draft; var backdrop = next.backdrop ?? ScoreboardBackdrop()
                    backdrop.imageData = encoded; next.backdrop = backdrop; imageUndo = nil; controller.updateDraft(next)
                } catch {
                    if !Task.isCancelled { imageError = true }
                }
            }
        }
        .alert(String(localized: "style_workbench_photo_failed"), isPresented: $imageError) {
            // Localizable.strings 无 "ok" 键（仅 ParticipantIdentity / VIPCommunity 有），
            // 用 47 个语言均存在的 got_it，避免缺键时显示原始标识符。
            Button(String(localized: "got_it"), role: .cancel) { }
        }
    }

    private var workbenchHeader: some View {
        HStack(spacing: 4) {
            Button(action: onCancel) { Image(systemName: "xmark").font(.system(size: 20)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "scoreboard_style_exit_edit")).accessibilityIdentifier("scoreboard_style_cancel")
            Text(String(localized: "style_workbench_title")).font(.system(size: 18, weight: .semibold))
                .lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            // 重置改为极简纯文字按钮（无图标/无背景/无边框），由 Spacer 推到顶栏最右侧。
            // 视觉用短文案「重置」/ "Reset"，读屏仍读完整的「恢复默认样式」。
            Button { imageUndo = nil; controller.resetDraft() } label: {
                Text(String(localized: "style_workbench_reset_short"))
                    .font(.system(size: 13))
                    .foregroundStyle(controller.canResetDraft ? Color(hex: "ADB5C2") : Color(hex: "555B65"))
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
            }
                .buttonStyle(.plain).disabled(!controller.canResetDraft)
                .accessibilityLabel(String(localized: "style_workbench_reset"))
                .accessibilityIdentifier("scoreboard_style_reset")
        }.padding(.horizontal, 12).frame(height: 48)
            .accessibilityElement(children: .contain).accessibilityIdentifier("scoreboard_style_header")
    }

    private var workbenchActions: some View {
        HStack(spacing: 10) {
            Button { fullPreview = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 14))
                    Text(String(localized: "style_workbench_full_preview")).font(.system(size: 12))
                        .lineLimit(1).minimumScaleFactor(0.8)
                }.frame(maxWidth: .infinity).frame(minHeight: 44)
                    .background(StyleEditPalette.controlBackground, in: Capsule())
            }.accessibilityIdentifier("scoreboard_style_full_preview")
            Button(action: requestSave) {
                Text(String(localized: "save")).font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity).frame(minHeight: 44)
                    .background(StyleEditPalette.accentGreen, in: Capsule())
            }.accessibilityIdentifier("scoreboard_style_save")
        }
        .buttonStyle(.plain).foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("scoreboard_style_actions")
    }

    private func previewViewport(_ size: CGSize) -> CGSize {
        if castPreview { return CGSize(width: 1280, height: 720) }
        return size
    }

    private func previewPane(viewport: CGSize) -> some View {
        VStack(spacing: 0) {
            workbenchPreview(viewport: viewport)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    if workbenchTab == "free" && pickHintVisible && !fullPreview && !customColorOpen {
                        Text(String(localized: "style_workbench_pick"))
                            .font(.caption).foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12).padding(.vertical, 4)
                            .background(.black.opacity(0.82), in: Capsule())
                            .padding(12)
                            .allowsHitTesting(false)
                            .accessibilityIdentifier("scoreboard_style_pick_hint")
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("scoreboard_style_live_preview")
            // 画布级控件放画布下方：参与布局、不覆盖预览、无独立底栏。
            previewTargetChips()
                .frame(maxWidth: .infinity, alignment: .center)
        }.padding(12)
    }

    private func previewState(_ source: ScoreboardDisplayState) -> ScoreboardDisplayState {
        var state = source
        let font = typographySession?.effectivePreference.font ?? ScoreboardFont(displayCode: source.appearance.fontCode) ?? .default
        let swapped = source.sportString("team0ScreenSide") == "right" || source.teams.first?.id == "team_1"
        var style = ScoreboardDisplayStyle(profile: draft, fontCode: font.wireCode).projected(team0OnRight: swapped)
        style.fontSizeMultipliers = typographySession?.effectivePreference.resolvedElementMultipliers ?? source.appearance.fontSizeMultipliers ?? [:]
        state.appearance.style = style; state.appearance.theme = draft.themeCode
        state.appearance.fontCode = font.rawValue; state.appearance.fontSizeMultipliers = style.fontSizeMultipliers
        state.appearance.backgroundHex = draft.backgroundHex
        state.appearance.leftPanelHex = style.panelColor(slot: "side_left") ?? source.appearance.leftPanelHex
        state.appearance.rightPanelHex = style.panelColor(slot: "side_right") ?? source.appearance.rightPanelHex
        state.appearance.centerPanelHex = style.panelColor(slot: "side_center") ?? source.appearance.centerPanelHex
        state.appearance.leftTextHex = style.renderColor("teamName", slot: "side_left") ?? source.appearance.leftTextHex
        state.appearance.rightTextHex = style.renderColor("teamName", slot: "side_right") ?? source.appearance.rightTextHex
        state.appearance.leftScoreHex = style.renderColor("mainScore", slot: "side_left") ?? source.appearance.leftScoreHex
        state.appearance.rightScoreHex = style.renderColor("mainScore", slot: "side_right") ?? source.appearance.rightScoreHex
        state.appearance.leftSecondaryHex = style.renderColor("setGameScore", slot: "side_left") ?? style.renderColor("setScore", slot: "side_left") ?? source.appearance.leftSecondaryHex
        state.appearance.rightSecondaryHex = style.renderColor("setGameScore", slot: "side_right") ?? style.renderColor("setScore", slot: "side_right") ?? source.appearance.rightSecondaryHex
        return state
    }

    private func workbenchPreview(viewport: CGSize) -> some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width / max(1, viewport.width), geometry.size.height / max(1, viewport.height))
            Group {
                if let source = displayOutputs.displayState {
                    // 本机篮球是三栏（左队 / 中栏 / 右队），投屏模板只有两栏；用投屏模板
                    // 冒充本机预览会让左右队各占一半，与本机实际比例不符，所以本机单独走
                    // 三栏几何。三栏里只模拟队名与主分，中栏留空，也不模拟计分按钮——
                    // 编辑时本机中栏本来就是纯黑，按钮不是样式的一部分。
                    if !castPreview, isBasketball(source.gameType) {
                        basketballLocalPreview(state: previewState(source), viewport: viewport)
                            .environment(\.scoreboardStyleEditingActive, workbenchTab == "free" && !fullPreview)
                            .environment(\.scoreboardStylePreviewSwapped, source.sportString("team0ScreenSide") == "right" || source.teams.first?.id == "team_1")
                    } else {
                        ScoreboardExternalLiveView(
                            state: previewState(source), projection: .synchronizedDisplay, animateIdleClock: false
                        )
                            .environment(\.scoreboardStyleEditingActive, workbenchTab == "free" && !fullPreview)
                            .environment(\.scoreboardStylePreviewSwapped, source.sportString("team0ScreenSide") == "right" || source.teams.first?.id == "team_1")
                    }
                } else { Color.black }
            }
            .frame(width: viewport.width, height: viewport.height)
            .scaleEffect(scale)
            .frame(width: viewport.width * scale, height: viewport.height * scale)
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            .allowsHitTesting(workbenchTab == "free" && !fullPreview)
        }
        // 预览窗在编辑左栏是圆角卡片。原先只用 `.clipped()` 裁内容、再把圆角只画在
        // 背景上，内容四角会露出方形；这里改为先铺黑底、再对整块做圆角裁剪，
        // 让背景与内容一起被切圆。全屏预览保持直角铺满。
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: fullPreview ? 0 : 8, style: .continuous))
    }

    private func isBasketball(_ gameType: String) -> Bool {
        gameType == "basketball" || gameType == "three_basketball"
    }

    /// 篮球三栏预览的侧栏几何：与本机渲染用同一套公式。
    private func basketballPreviewSideGeometry() -> (panel: CGSize, layout: BasketballTeamPanelLayoutMetrics)? {
        let viewport = previewViewportSize
        guard viewport.width > 1, viewport.height > 1 else { return nil }
        let centerW = min(viewport.width, ScoreboardLayoutMetrics.basketballCenterWidth(screenWidth: viewport.width))
        let sideW = max(0, (viewport.width - centerW) / 2)
        let panel = CGSize(width: sideW, height: viewport.height)
        let layout = ScoreboardLayoutMetrics.basketballTeamPanelLayout(
            panelSize: panel,
            outerSafeAreaInset: 0,
            isLargeScreen: isLargeLayout,
            scoreButtonsInRow: ScoreboardLayoutMetrics.basketballUsesScoreButtonRow(viewport: viewport),
            scoreButtonCount: displayOutputs.displayState?.gameType == "three_basketball" ? 2 : 3
        )
        return (panel, layout)
    }

    /// 篮球三栏下的槽位归属：交换左右后，`sideLeft` 可能对应第二支队。
    private func basketballTeam(state: ScoreboardDisplayState, slot: ScoreboardStyleSlotKeyV2) -> ScoreboardDisplayTeam? {
        let swapped = state.sportString("team0ScreenSide") == "right" || state.teams.first?.id == "team_1"
        let index: Int
        switch slot {
        case .sideLeft: index = swapped ? 1 : 0
        case .sideRight: index = swapped ? 0 : 1
        default: index = 0
        }
        return state.teams.indices.contains(index) ? state.teams[index] : nil
    }

    /// 当前几何下该元素字号倍率的「有效上限」。
    ///
    /// 篮球侧栏很窄（SE 上主分可用宽约 180pt），主分基础字号本身就已超过宽度上限，
    /// 于是倍率往上调完全不生效——滑块能拖、数字会变、实际字号不动，用户报告为
    /// “篮球字号调节没用”。这里算出真正还能放大的最大倍率，供字号面板封顶与提示。
    /// 非篮球项目返回 nil，保持原有行为。
    private func elementEffectiveUpperBound(
        _ key: ScoreboardStyleElementKeyV2,
        range: ClosedRange<Double>
    ) -> Double? {
        guard let source = displayOutputs.displayState, isBasketball(source.gameType) else { return nil }
        guard let geometry = basketballPreviewSideGeometry() else { return nil }
        let state = previewState(source)
        let team = basketballTeam(state: state, slot: uiState.activeElementSlot)
        let base = typographySession?.effectivePreference
            ?? .default(font: ScoreboardFont(displayCode: state.appearance.fontCode) ?? .default)
        let metric: ScoreboardFontMetric = key == .mainScore ? .score : .name
        let nameText = team?.name ?? ""
        let scoreText = "\(team?.score ?? 0)"
        return ScoreboardFontSizeSaturation.effectiveUpperBound(
            range: range,
            step: ScoreboardFontSizePolicy.step
        ) { multiplier in
            var preference = base
            preference.setMultiplier(multiplier, for: metric)
            let result = ScoreboardTypographyResolver.resolve(
                ScoreboardTypographyLayoutContext(
                    profile: .basketball,
                    containerSize: geometry.panel,
                    nameText: nameText,
                    scoreText: scoreText,
                    secondaryText: "",
                    preference: preference,
                    horizontalPadding: 0,
                    nameAvailableWidth: geometry.layout.nameContentWidth,
                    scoreAvailableWidth: geometry.layout.scoreContentWidth,
                    reservedHeight: geometry.layout.scoreReservedHeight,
                    isLargeScreen: isLargeLayout
                )
            )
            return key == .mainScore ? result.scoreFontSize : result.nameFontSize
        }
    }

    /// 本机篮球预览：严格复用本机的三栏几何（左右队 = (宽 - 中栏)/2，中栏 =
    /// `basketballCenterWidth`），只渲染队名与主分，中栏留黑，不渲染计分按钮/犯规/时钟。
    /// 避让位置沿用本机同一套 `basketballTeamPanelLayout` 计算，保证预览与本机一致。
    private func basketballLocalPreview(state: ScoreboardDisplayState, viewport: CGSize) -> some View {
        let centerW = min(viewport.width, ScoreboardLayoutMetrics.basketballCenterWidth(screenWidth: viewport.width))
        let sideW = max(0, (viewport.width - centerW) / 2)
        let sideSize = CGSize(width: sideW, height: viewport.height)
        let isPad = Theme.usesPadLayout
        let leftLayout = ScoreboardLayoutMetrics.basketballTeamPanelLayout(
            panelSize: sideSize, outerSafeAreaInset: 0, isLargeScreen: isPad
        )
        let rightLayout = ScoreboardLayoutMetrics.basketballTeamPanelLayout(
            panelSize: sideSize, outerSafeAreaInset: 0, isLargeScreen: isPad
        )
        let scoreContentWidth = min(leftLayout.scoreContentWidth, rightLayout.scoreContentWidth)
        let nameContentWidth = min(leftLayout.nameContentWidth, rightLayout.nameContentWidth)
        let swapped = state.sportString("team0ScreenSide") == "right" || state.teams.first?.id == "team_1"
        let visualTeams: [(ScoreboardStyleSlotKeyV2, ScoreboardDisplayTeam?)] = swapped
            ? [(.sideRight, state.teams.first), (.sideLeft, state.teams.count > 1 ? state.teams[1] : nil)]
            : [(.sideLeft, state.teams.first), (.sideRight, state.teams.count > 1 ? state.teams[1] : nil)]
        return HStack(spacing: 0) {
            basketballLocalPanel(
                team: visualTeams[0].1, slot: visualTeams[0].0, state: state,
                panelSize: sideSize, layout: leftLayout,
                scoreContentWidth: scoreContentWidth, nameContentWidth: nameContentWidth
            )
            .frame(width: sideW)
            // 编辑态本机中栏就是纯黑：不模拟时钟/暂停/节次。
            Color.black.frame(width: centerW)
            basketballLocalPanel(
                team: visualTeams[1].1, slot: visualTeams[1].0, state: state,
                panelSize: sideSize, layout: rightLayout,
                scoreContentWidth: scoreContentWidth, nameContentWidth: nameContentWidth
            )
            .frame(width: sideW)
        }
        .frame(width: viewport.width, height: viewport.height)
        .scoreSizeGroup()
    }

    private func basketballLocalPanel(
        team: ScoreboardDisplayTeam?,
        slot: ScoreboardStyleSlotKeyV2,
        state: ScoreboardDisplayState,
        panelSize: CGSize,
        layout: BasketballTeamPanelLayoutMetrics,
        scoreContentWidth: CGFloat,
        nameContentWidth: CGFloat
    ) -> some View {
        let typography = typographySession?.effectivePreference
            ?? .default(font: ScoreboardFont(displayCode: state.appearance.fontCode) ?? .default)
        let resolved = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .basketball,
                containerSize: panelSize,
                nameText: team?.name ?? "",
                scoreText: "\(team?.score ?? 0)",
                secondaryText: "",
                preference: typography,
                horizontalPadding: 0,
                nameAvailableWidth: nameContentWidth,
                scoreAvailableWidth: scoreContentWidth,
                reservedHeight: layout.scoreReservedHeight,
                isLargeScreen: Theme.usesPadLayout
            )
        )
        let style = ScoreboardDisplayStyle(
            profile: draft,
            fontCode: (ScoreboardFont(displayCode: state.appearance.fontCode) ?? .default).wireCode
        )
        let slotKey = slot.rawValue
        let scoreSize = resolved.scoreFontSize
            * ScoreboardLayoutMetrics.threeDigitMainScoreScale(scoreText: "\(team?.score ?? 0)")
        return ZStack {
            Color(hex: style.panelColor(slot: slotKey) ?? state.appearance.backgroundHex)
            VStack(spacing: 0) {
                Text(team?.name ?? "")
                    .font(ScoreboardNameFont.font(
                        code: style.nameFontCode,
                        inherited: ScoreboardFont(displayCode: state.appearance.fontCode) ?? .default,
                        size: resolved.nameFontSize
                    ))
                    .foregroundStyle(Color(hex: style.renderColor("teamName", slot: slotKey) ?? "#FFFFFF"))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.top, ScoreboardLayoutMetrics.nameTopPadding(panelHeight: panelSize.height))
                    .frame(maxWidth: .infinity)
                    .styleElementSelectable(.teamName, slotKey: slot)
                Spacer(minLength: 0)
                Text("\(team?.score ?? 0)")
                    .font(typography.font.swiftUIFont(size: scoreSize))
                    .monospacedDigit()
                    .foregroundStyle(Color(hex: style.renderColor("mainScore", slot: slotKey) ?? "#FFFFFF"))
                    .lineLimit(1)
                    .sharedScoreSize(scoreSize)
                    .frame(maxWidth: .infinity)
                    .styleElementSelectable(.mainScore, slotKey: slot)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, BasketballTeamPanelLayoutMetrics.contentPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func previewTargetChips(tagPrefix: String = "preview", floating: Bool = false) -> some View {
        HStack(spacing: floating ? 4 : 6) {
            // 非浮动版：黑底上两个紧凑选项居中，不留横贯整栏的容器。
            if !floating { Spacer(minLength: 0) }
            previewTargetChip(String(localized: "style_workbench_phone"), cast: false, tagPrefix: tagPrefix, floating: floating)
            previewTargetChip(String(localized: "style_workbench_cast"), cast: true, tagPrefix: tagPrefix, floating: floating)
            if !floating { Spacer(minLength: 0) }
        }
        .padding(floating ? 4 : 0)
        .frame(maxWidth: floating ? 220 : CGFloat.infinity)
        .frame(height: floating ? 44 : 48)
        .background {
            if floating {
                RoundedRectangle(cornerRadius: 22).fill(.black.opacity(0.6))
            }
        }
    }

    private func previewTargetChip(_ label: String, cast: Bool, tagPrefix: String, floating: Bool) -> some View {
        Button { castPreview = cast } label: {
            Text(label).font(.system(size: floating ? 12 : 14)).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(minWidth: floating ? 0 : 64, maxWidth: floating ? CGFloat.infinity : 132)
                .frame(height: 36)
                .background(castPreview == cast ? StyleEditPalette.accentGreen.opacity(0.22) : .clear,
                            in: RoundedRectangle(cornerRadius: floating ? 18 : 10))
                .frame(minHeight: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(castPreview == cast ? .isSelected : [])
        .accessibilityIdentifier("scoreboard_style_\(tagPrefix)_\(cast ? "cast" : "phone")")
    }

    /// 定稿 A 方案：等宽通栏 tab + 选中项底部 2pt 绿线，高 48。
    /// 横屏并进右半顶栏，竖屏置于设置区顶部；不与内容区 workbenchChoice 复用样式。
    private var workbenchTabBar: some View {
        HStack(spacing: 0) {
            ForEach(draft.isPhotoTheme
                ? (photoServerTabShown ? ["theme", "background", "server"] : ["theme", "background"])
                : workbenchTabs, id: \.self) { tab in
                Button {
                    customColorOpen = false; workbenchTab = tab
                    if tab == "background" { uiState.openBackground() }
                    else if tab == "server" { uiState.openPanel(.server) }
                    else if tab == "font" { uiState.openPanel(.font) }
                    else if tab == "theme" { uiState.openPanel(.theme) }
                    else { uiState.openElement(capabilities.elementKeys.first ?? .mainScore, slot: .sideLeft) }
                } label: {
                    Text(String(localized: String.LocalizationValue("style_workbench_" + tab)))
                        .font(.system(size: 14, weight: workbenchTab == tab ? .semibold : .regular))
                        .foregroundStyle(workbenchTab == tab ? StyleEditPalette.accentGreen : Color(hex: "ADB5C2"))
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .overlay(alignment: .bottom) {
                            if workbenchTab == tab {
                                Rectangle().fill(StyleEditPalette.accentGreen).frame(height: 2)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(workbenchTab == tab ? .isSelected : [])
                .accessibilityIdentifier("scoreboard_style_tab_\(tab)")
            }
        }.frame(height: 48)
    }

    /// 右侧绿色读数胶囊：字号与照片两个百分比共用同一口径。
    /// 用固定高度 + 内层贴合行高，避免 SwiftUI 行盒比字形高把数字压到胶囊偏下。
    private func valuePill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(StyleEditPalette.accentGreen)
            .monospacedDigit()
            .lineLimit(1)
            .frame(height: 18)
            .padding(.horizontal, 9)
            .frame(minHeight: 24)
            .background(StyleEditPalette.accentGreenSubtle, in: RoundedRectangle(cornerRadius: 10))
    }

    private func workbenchChoice(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.system(size: 12, weight: .medium)).padding(.horizontal, 12).frame(minHeight: 40)
                .foregroundStyle(selected ? StyleEditPalette.accentGreen : Color(hex: "ADB5C2"))
                .background(selected ? StyleEditPalette.accentGreen.opacity(0.22) : StyleEditPalette.controlBackground, in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// 背景图主题的发球指示栏：只有确实会画指示器的项目才给这一栏，避免出现空栏。
    private var photoServerTabShown: Bool {
        capabilities.supportsServerIndicator && ScoreboardPhotoProjects.showsServer(controller.styleID.rawValue)
    }

    /// 工作台标签：照片主题只保留主题/背景（+ 发球指示）；字体标签按 `capabilities.supportsFont` 门控
    /// （与改造前工具条的 `if capabilities.supportsFont` 保持一致）。
    private var workbenchTabs: [String] {
        var tabs = ["theme", "background"]
        if capabilities.supportsFont { tabs.append("font") }
        tabs.append("free")
        return tabs
    }

    private func workbenchControls(showTabs: Bool) -> some View {
        VStack(spacing: 0) {
            // 横屏时 tab 已在右半顶栏，这里不重复；竖屏时置于设置区顶部。
            if showTabs {
                workbenchTabBar
                Divider()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if customColorOpen {
                        customColorHeader
                        CircularColorPickerPage(selectedColor: customPickerColor(), isLargeLayout: isLargeLayout,
                            onPreview: { previewActiveColor($0) }, onCommit: { commitRecentColor($0) })
                    } else if workbenchTab == "theme" {
                        workbenchThemes
                    } else if workbenchTab == "background" {
                        if draft.isPhotoTheme { photoBackgroundControls } else { backgroundPanel }
                    } else if workbenchTab == "server" {
                        photoServerPanel
                    } else if workbenchTab == "font" {
                        independentFontPanel
                    } else {
                        freeEditingControls
                    }
                }.padding(12)
            }
            // 不挂 .id(workbenchTab + draft.themeCode)：切 tab/主题只换内容，
            // 不重建 ScrollView（否则硬切并丢失滚动位置）。
            Divider()
            workbenchActions
        }.background(Color(hex: "1A1F26"))
    }

    private var workbenchThemes: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(String(localized: "style_workbench_current"))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(hex: "D7DCE5"))
            HStack {
                if draft.isPhotoTheme { photoThumbnail.frame(width: 48, height: 27) }
                else { themePreviewCard(for: ScoreboardTheme(rawValue: draft.themeCode) ?? .defaultTheme, width: 48, height: 27) }
                Text(draft.isPhotoTheme ? String(localized: "style_workbench_photo") : (ScoreboardTheme(rawValue: draft.themeCode) ?? .defaultTheme).localizedTitle)
                    .font(.system(size: 14)).lineLimit(1)
                Spacer()
                if draft.isPhotoTheme { Button(String(localized: "style_workbench_settings")) { workbenchTab = "background"; uiState.openBackground() } }
                else { Image(systemName: "checkmark.circle.fill").foregroundStyle(StyleEditPalette.accentGreen) }
            }
            .padding(12)
            .background(Color(hex: "253A30"), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color(hex: "30D158").opacity(0.65), lineWidth: 1))
            .accessibilityIdentifier("scoreboard_style_current_theme")
            Text(String(localized: "style_workbench_available"))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(hex: "D7DCE5"))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                ForEach(scoreThemeOptions.filter { $0.rawValue != draft.themeCode }) { theme in
                    Button { selectTheme(theme) } label: {
                        VStack(spacing: 5) {
                            themePreviewCard(for: theme)
                            Text(theme.localizedTitle)
                                .font(.system(size: 11)).foregroundStyle(Color(hex: "D8DCE4"))
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity).frame(height: 68)
                        .background(StyleEditPalette.controlBackground, in: RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain).accessibilityIdentifier("scoreboard_style_theme_\(theme.rawValue)")
                }
                if ScoreboardStyleProfileV2.supportsPhotoTheme(controller.styleID), !draft.isPhotoTheme {
                    Button {
                        var next = ScoreboardStyleProfileV2.photoTheme(for: controller.styleID)
                        next.backdrop = draft.backdrop ?? ScoreboardBackdrop()
                        next.nameFontCode = draft.nameFontCode; next.serverIndicatorHidden = draft.serverIndicatorHidden; next.serverIndicatorStyle = draft.serverIndicatorStyle
                        next.serverIndicatorColorHex = draft.serverIndicatorColorHex
                        next.receiverIndicatorHidden = draft.receiverIndicatorHidden
                        controller.updateDraft(next)
                    } label: {
                        VStack(spacing: 5) {
                            photoThumbnail.frame(width: 40, height: 22.5)
                            Text(String(localized: "style_workbench_photo"))
                                .font(.system(size: 11)).foregroundStyle(Color(hex: "D8DCE4")).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity).frame(height: 68)
                        .background(StyleEditPalette.controlBackground, in: RoundedRectangle(cornerRadius: 10))
                        // 背景图片主题是限时免费入口：右上角斜切「限免」角标。
                        .overlay(alignment: .topTrailing) { ThemeFreeBadge() }
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain).accessibilityIdentifier("scoreboard_style_theme_event_background")
                }
            }
        }
    }

    private var photoThumbnail: some View {
        ScoreboardPhotoBackground(backdrop: draft.backdrop ?? ScoreboardBackdrop(), gameType: controller.styleID.rawValue)
            .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    /// 自选图不是 16:9（容差 9%）时提示会被居中裁切，与 Android 的判据一致。
    private var photoCropNotice: Bool {
        guard draft.backdrop?.imageData != nil, let image = draft.backdrop?.image else { return false }
        let ratio = image.size.width / max(1, image.size.height)
        return abs(ratio - 16.0 / 9.0) > 0.09
    }

    private var photoBackgroundControls: some View {
        // 背景栏提供图片操作和调整。发球指示在独立标签内设置。
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                photoThumbnail.frame(height: 110)
                // 图片来源：默认图片 / 自定义图片，换过图之后一眼能看出当前是哪一种。
                Text(draft.backdrop?.imageData == nil
                     ? String(localized: "style_workbench_photo_source_default")
                     : String(localized: "style_workbench_photo_source_custom"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(hex: "E5E9F0"))
                    .lineLimit(1)
                    .accessibilityIdentifier("scoreboard_style_photo_source")
                // 选择图片与恢复默认并排：两者都是「换图」动作，竖排会把下面的压暗/不透明度挤到折叠线以下。
                HStack(spacing: 8) {
                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        Label(String(localized: "style_workbench_select_photo"), systemImage: "photo")
                            .foregroundStyle(Theme.textOnPrimary)
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }.buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("scoreboard_style_select_photo")
                    Button(String(localized: "style_workbench_restore_photo")) {
                        if let image = draft.backdrop?.imageData { imageUndo = .init(imageData: image) }
                        var next = draft; next.backdrop?.imageData = nil; controller.updateDraft(next)
                    }.disabled(draft.backdrop?.imageData == nil)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("scoreboard_style_restore_photo")
                }
                if let imageUndo {
                    Button(String(localized: "undo")) {
                        if let restored = imageUndo.restoring(draft.backdrop ?? ScoreboardBackdrop()) {
                            var next = draft; next.backdrop = restored; controller.updateDraft(next)
                        }
                        self.imageUndo = nil
                    }.accessibilityIdentifier("scoreboard_style_undo_photo")
                }
            }

            Divider().overlay(Color.white.opacity(0.12))

            VStack(alignment: .leading, spacing: 12) {
                photoAdjustment(
                    title: String(localized: "style_workbench_dim"),
                    value: { draft.backdrop?.dim ?? 0.30 },
                    range: 0...0.8,
                    identifier: "scoreboard_style_photo_dim"
                ) { value in
                    var next = draft
                    var background = next.backdrop ?? ScoreboardBackdrop()
                    background.dim = value
                    next.backdrop = background
                    controller.updateDraft(next)
                }
                photoAdjustment(
                    title: String(localized: "style_workbench_opacity"),
                    value: { draft.backdrop?.panelOpacity ?? 0.84 },
                    range: 0.15...1,
                    identifier: "scoreboard_style_photo_opacity"
                ) { value in
                    var next = draft
                    var background = next.backdrop ?? ScoreboardBackdrop()
                    background.panelOpacity = value
                    next.backdrop = background
                    controller.updateDraft(next)
                }
            }

            if ["pingpong", "pingpong_doubles"].contains(controller.styleID.rawValue),
               draft.backdrop?.imageData == nil,
               let sourceURL = URL(string: "https://commons.wikimedia.org/wiki/File:Table_Tennis_racquet_and_ball_on_table_-_top_view.jpg") {
                Link("Photo by KeepActive.com.au · CC BY-SA 4.0", destination: sourceURL)
                    .font(.caption2)
                    .accessibilityIdentifier("scoreboard_style_photo_credit")
            }

            // 自选图不是 16:9 时提示会被居中裁切（沿用 Android 的 9% 容差口径）。
            Text(photoCropNotice
                 ? String(localized: "style_workbench_photo_crop_notice")
                 : String(localized: "style_workbench_image_advice"))
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier(photoCropNotice
                                         ? "scoreboard_style_photo_crop_hint"
                                         : "scoreboard_style_photo_advice")
        }.tint(StyleEditPalette.accentGreen)
    }

    /// 乒乓球双打接发人球拍开关：样式和颜色跟随发球指示，只给独立显示/隐藏。
    @ViewBuilder
    private func receiverIndicatorToggle(showsHint: Bool) -> some View {
        let previewColor = Color(hex: RallyReceiverIndicator.colorHex(
            serverIndicatorStyle: draft.serverIndicatorStyle,
            serverIndicatorColorHex: draft.serverIndicatorColorHex
        ))
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { !draft.receiverIndicatorHidden }, set: { value in
                var next = draft; next.receiverIndicatorHidden = !value; controller.updateDraft(next)
            })) {
                HStack(spacing: 6) {
                    ReceiverPaddleIndicator(size: 18, color: previewColor, off: draft.receiverIndicatorHidden)
                        .opacity(draft.serverIndicatorHidden ? 0.4 : 1)
                    Text(NSLocalizedString("scoreboard_style_receiver_indicator", value: "接发人标记", comment: ""))
                }
            }
            .tint(StyleEditPalette.accentGreen)
            .trailingSwitchClearance()
            .accessibilityIdentifier("scoreboard_style_receiver_visible")
            if showsHint {
                Text(NSLocalizedString(
                    "scoreboard_style_receiver_hint",
                    value: "以球拍图标标记接发人，样式和颜色跟随发球指示，暂不支持单独调整",
                    comment: ""
                ))
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.58))
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 背景图主题的发球指示栏：箭头/项目图标 + 可见性 + 颜色，与自由编辑里的同一组设置。
    private var photoServerPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(String(localized: "style_workbench_server_visible"), isOn: Binding(get: { !draft.serverIndicatorHidden }, set: { value in
                var next = draft; next.serverIndicatorHidden = !value; controller.updateDraft(next)
            })).tint(StyleEditPalette.accentGreen).trailingSwitchClearance().accessibilityIdentifier("scoreboard_style_server_visible")
            if capabilities.supportsReceiverIndicator {
                receiverIndicatorToggle(showsHint: false)
            }
            // 「样式」「颜色」两段各一个标题，栏名不再重复。
            serverStyleChoices
            Divider().overlay(Color.white.opacity(0.10))
            Text(NSLocalizedString("scoreboard_style_server_shared_hint", value: "左右指示器共用同一种颜色", comment: ""))
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.58))
                .fixedSize(horizontal: false, vertical: true)
            serverIndicatorPanel
        }
    }

    /// 图片主题的单项滑杆：标题与百分比同一行，滑杆在下（对齐安卓 PhotoThemeAdjustment）。
    /// 绑定必须实时读回当前值，不能用传入的快照，否则拖动时滑块会回弹。
    private func photoAdjustment(
        title: String,
        value: @escaping () -> Double,
        range: ClosedRange<Double>,
        identifier: String,
        onChange: @escaping (Double) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.system(size: 14, weight: .medium))
                Spacer()
                valuePill(value().formatted(.percent.precision(.fractionLength(0))))
            }
            Slider(value: Binding(get: value, set: onChange), in: range)
                .accessibilityIdentifier(identifier)
            // 两端范围标签：与 Android PhotoThemeAdjustment 一致，明确可调区间。
            HStack {
                Text("\(Int((range.lowerBound * 100).rounded()))%")
                Spacer()
                Text("\(Int((range.upperBound * 100).rounded()))%")
            }
            .font(.system(size: 10))
            .foregroundStyle(.white.opacity(0.56))
            .accessibilityHidden(true)
        }
    }

    private var independentFontPanel: some View {
        let inheritedFont = typographySession?.effectivePreference.font ?? .default
        let selectedNameFont = draft.nameFontCode ?? inheritedFont.wireCode
        let standardNameFonts = ["default", "rounded", "serif"]
        let nameFonts = standardNameFonts.contains(selectedNameFont) ? standardNameFonts : standardNameFonts + [selectedNameFont]
        return VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "style_workbench_name_font")).font(.system(size: 13, weight: .medium))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 8), count: 3), spacing: 8) {
                ForEach(nameFonts, id: \.self) { code in
                    Button {
                        var next = draft; next.nameFontCode = code; controller.updateDraft(next)
                    } label: {
                        HStack(spacing: 4) {
                            Text(standardNameFonts.contains(code)
                                 ? String(localized: String.LocalizationValue("style_workbench_name_" + code))
                                 : (ScoreboardFont(displayCode: code) ?? inheritedFont).localizedTitle)
                                .font(ScoreboardNameFont.font(code: code, inherited: inheritedFont, size: 12))
                                .lineLimit(1).minimumScaleFactor(0.75)
                            if selectedNameFont == code { Image(systemName: "checkmark").font(.system(size: 12)).foregroundStyle(StyleEditPalette.accentGreen) }
                        }.frame(maxWidth: .infinity).frame(minHeight: 44)
                            .background(selectedNameFont == code ? StyleEditPalette.accentGreen.opacity(0.22) : StyleEditPalette.controlBackground, in: RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain).accessibilityIdentifier("scoreboard_style_name_font_\(code)")
                        .accessibilityAddTraits(selectedNameFont == code ? .isSelected : [])
                }
            }
            Text(String(localized: "style_workbench_score_font")).font(.system(size: 13, weight: .medium))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 8), count: 4), spacing: 8) {
                ForEach(ScoreboardFont.allCases) { font in
                    Button {
                        if draft.nameFontCode == nil {
                            var next = draft; next.nameFontCode = inheritedFont.wireCode; controller.updateDraft(next)
                        }
                        typographySession?.updateFont(font)
                    } label: {
                        VStack(spacing: 6) {
                            Text("123").font(font.swiftUIFont(size: 23)).lineLimit(1).minimumScaleFactor(0.7)
                            Text(font.localizedTitle).font(.system(size: 11)).foregroundStyle(Color(hex: "ADB5C2"))
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }.padding(.horizontal, 4).frame(maxWidth: .infinity).frame(height: 76)
                            .background(inheritedFont == font ? StyleEditPalette.accentGreen.opacity(0.22) : StyleEditPalette.controlBackground, in: RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain).accessibilityIdentifier("scoreboard_style_score_font_\(font.wireCode)")
                        .accessibilityAddTraits(inheritedFont == font ? .isSelected : [])
                }
            }
        }
    }

    /// 两个选项把真实指示器预览放在文字左侧：三角是本项目的三角，项目图标是本项目的项目图标。
    private func serverStyleChoice(_ label: String, style: String, identifier: String,
                                   action: @escaping () -> Void) -> some View {
        let chosen = style == "sport" ? draft.serverIndicatorStyle == "sport" : draft.serverIndicatorStyle != "sport"
        let tint = chosen ? StyleEditPalette.accentGreen : Color(hex: "ADB5C2")
        return Button(action: action) {
            HStack(spacing: 6) {
                ScoreboardServeSymbol(direction: .right, size: style == "sport" ? 14 : 12, color: tint,
                                      styleCode: style, gameType: controller.styleID.rawValue)
                Text(label).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity).frame(minHeight: 40)
            .foregroundStyle(tint)
            .background(chosen ? StyleEditPalette.accentGreen.opacity(0.22) : StyleEditPalette.controlBackground,
                        in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain).accessibilityIdentifier(identifier)
            .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var serverStyleChoices: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "style_server_style"))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(hex: "D7DCE5"))
            HStack(spacing: 8) {
                serverStyleChoice(String(localized: "style_server_arrow"), style: "arrow",
                                  identifier: "scoreboard_style_server_style_arrow") {
                    var next = draft; next.serverIndicatorStyle = "arrow"; controller.updateDraft(next)
                }
                serverStyleChoice(String(localized: "style_server_sport"), style: "sport",
                                  identifier: "scoreboard_style_server_style_sport") {
                    var next = draft; next.serverIndicatorStyle = "sport"; controller.updateDraft(next)
                }
            }
        }
    }

    private var freeEditingControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            centeredChipRow {
                HStack {
                    ForEach(capabilities.elementKeys, id: \.self) { key in
                        workbenchChoice(elementLabel(key), selected: uiState.activePanel != .server && uiState.activeElementKey == key) {
                            uiState.openElement(key, slot: uiState.activeElementSlot)
                        }
                    }
                    if capabilities.supportsServerIndicator {
                        workbenchChoice(String(localized: "style_server_indicator"), selected: uiState.activePanel == .server) { uiState.openPanel(.server) }
                    }
                }
            }
            if uiState.activePanel == .server {
                serverStyleChoices
                Toggle(String(localized: "style_workbench_server_visible"), isOn: Binding(get: { !draft.serverIndicatorHidden }, set: { value in
                    var next = draft; next.serverIndicatorHidden = !value; controller.updateDraft(next)
                })).tint(StyleEditPalette.accentGreen).trailingSwitchClearance().accessibilityIdentifier("scoreboard_style_server_visible")
                if capabilities.supportsReceiverIndicator {
                    receiverIndicatorToggle(showsHint: true)
                }
                serverIndicatorPanel
            } else {
                // 字号是左右通用设置，排在「左侧 / 右侧」之前（与 Android / 鸿蒙一致）；
                // 左右选择在 elementPanel 内部紧跟字号之后。
                elementPanel
            }
        }
    }

    private func centeredChipRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let row = content()
        return ViewThatFits(in: .horizontal) {
            row.fixedSize(horizontal: true, vertical: false)
            ScrollView(.horizontal, showsIndicators: false) { row }
        }
        .frame(maxWidth: .infinity)
    }

    private func elementLabel(_ key: ScoreboardStyleElementKeyV2) -> String {
        switch key {
        case .matchTitle: return String(localized: "style_workbench_match_title")
        case .teamName: return String(localized: "style_workbench_team_name")
        case .playerName: return String(localized: "style_workbench_player_name")
        case .mainScore: return String(localized: "style_workbench_main_score")
        case .setScore: return String(localized: "style_workbench_set_score")
        case .gameScore: return String(localized: "style_workbench_game_score")
        case .setGameScore: return String(localized: "style_workbench_set_game_score")
        }
    }

    private func save() {
        _ = controller.save()
    }

    /// 保存前的对比度复查：与面板里的即时警告同一口径，但覆盖整份草稿
    /// （包括刚把背景改浅、文字没动过的情况）。发现问题交给用户「返回调整 / 仍然保存」。
    private func lowContrastElementNames() -> [String] {
        draft.lowContrastTextTargets(capabilities).map { target in
            "\(slotLabelForPrompt(target.slotKey)) \(elementLabel(target.elementKey))"
        }
    }

    private func slotLabelForPrompt(_ slot: ScoreboardStyleSlotKeyV2) -> String {
        switch slot {
        case .sideRight: return NSLocalizedString("style_slot_right", value: "右侧", comment: "")
        case .sideCenter: return NSLocalizedString("style_slot_center", value: "中间", comment: "")
        default: return NSLocalizedString("style_slot_left", value: "左侧", comment: "")
        }
    }

    private func requestSave() {
        let names = lowContrastElementNames()
        if names.isEmpty {
            save()
        } else {
            lowContrastNames = names
            lowContrastPrompt = true
        }
    }

    /// 当前项目可选主题（斗地主三栏用 ddz_*，其余通用主题）。
    private var scoreThemeOptions: [ScoreboardTheme] {
        capabilities.slotKeys.contains(.sideCenter)
            ? ScoreboardTheme.doudizhuOptions
            : ScoreboardTheme.genericOptions
    }

    /// 主题迷你预览卡片（1:1 对齐安卓 ic_theme_* 图标：
    /// 背景 + 左右侧面板 + 中缝 + 前景数字 "3/5/2"）。
    private func themePreviewCard(for theme: ScoreboardTheme,
                                  width: CGFloat = 40,
                                  height: CGFloat = 22.5) -> some View {
        let descriptor = theme.previewDescriptor
        return ZStack {
            Rectangle().fill(Color(hex: descriptor.backgroundHex))
            HStack(spacing: 0) {
                Rectangle().fill(descriptor.leftHex.map { Color(hex: $0) } ?? .clear)
                Rectangle().fill(descriptor.rightHex.map { Color(hex: $0) } ?? .clear)
            }
            if let seamHex = descriptor.seamHex {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Rectangle()
                        .fill(Color(hex: seamHex))
                        .frame(width: descriptor.leftHex != nil ? 2 : 1)
                    Spacer(minLength: 0)
                }
            }
            HStack(spacing: 0) {
                Text("3")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(Color(hex: descriptor.leftDigitHex))
                    .frame(maxWidth: .infinity)
                if let centerDigitHex = descriptor.centerDigitHex {
                    Text("5")
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(Color(hex: centerDigitHex))
                        .frame(maxWidth: .infinity)
                }
                Text("2")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(Color(hex: descriptor.rightDigitHex))
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
    }

    // MARK: 取色辅助

    private var capabilities: ScoreboardStyleEditCapabilities { controller.capabilities }
    private var draft: ScoreboardStyleProfileV2 { controller.effective }

    private func resolvedInitialBackgroundTarget() -> StyleBackgroundTarget {
        let slot = uiState.activeElementSlot
        if capabilities.canEditBackground(slot) {
            return .slot(slot)
        }
        if capabilities.canEditBackground(.sideLeft) { return .slot(.sideLeft) }
        return .slot(.sideRight)
    }

    private func slotBackground(_ slot: ScoreboardStyleSlotKeyV2) -> String {
        draft.slotBackgroundHex(slot)
    }

    private func activeBackgroundColor() -> String {
        switch backgroundTarget {
        case .slot(let slot):
            return slotBackground(slot)
        case .both:
            return slotBackground(.sideLeft)
        }
    }

    private func effectiveTextColor() -> String {
        if capabilities.globalElementKeys.contains(uiState.activeElementKey) {
            return draft.resolvedMatchTitleTextHex()
        }
        return draft.resolvedElementTextHex(uiState.activeElementKey, slotKey: uiState.activeElementSlot)
    }

    private func isAutoContrastActive() -> Bool {
        draft.textStyle(for: uiState.activeElementKey, slot: uiState.activeElementSlot)?
            .colorMode != .manual
    }

    private func previewBackground(_ color: String) {
        switch backgroundTarget {
        case .both:
            controller.updateDraft(
                draft.withPanelBackground(color, for: .sideLeft)
                    .withPanelBackground(color, for: .sideRight)
            )
        case .slot(let slot):
            controller.updateDraft(draft.withPanelBackground(color, for: slot))
        }
    }

    private func previewServerIndicatorColor(_ color: String) {
        var next = draft
        next.serverIndicatorColorHex = ScoreboardStyleProfileV2.normalizedHex(color)
        controller.updateDraft(next)
    }

    private func previewTextColor(_ color: String) {
        let key = uiState.activeElementKey
        let slot = uiState.activeElementSlot
        var next = draft.withElementTextColor(key, slotKey: slot, mode: .manual, colorHex: color)
        if capabilities.globalElementKeys.contains(key) {
            for other in ScoreboardStyleSlotKeyV2.allCases where other != slot && other.legacySlot != nil {
                next = next.withElementTextColor(key, slotKey: other, mode: .manual, colorHex: color)
            }
        }
        controller.updateDraft(next)
    }

    private func previewActiveColor(_ color: String) {
        switch uiState.activePanel {
        case .background: previewBackground(color)
        case .server: previewServerIndicatorColor(color)
        case .element: previewTextColor(color)
        default: break
        }
    }

    private func customPickerColor() -> String {
        switch uiState.activePanel {
        case .background: return activeBackgroundColor()
        case .server: return draft.serverIndicatorColorHex ?? "30D158"
        case .element: return effectiveTextColor()
        default: return "FFFFFF"
        }
    }

    private func setBackgroundTarget(_ target: StyleBackgroundTarget) {
        if target == .both && backgroundTarget != .both {
            let source = activeBackgroundColor()
            controller.updateDraft(
                draft.withPanelBackground(source, for: .sideLeft)
                    .withPanelBackground(source, for: .sideRight)
            )
        }
        backgroundTarget = target
    }

    private func toggleAutoContrast(_ enabled: Bool) {
        let key = uiState.activeElementKey
        let slot = uiState.activeElementSlot
        var next: ScoreboardStyleProfileV2
        if enabled {
            next = draft.withElementTextColor(key, slotKey: slot, mode: .auto, colorHex: "FFFFFF")
        } else {
            next = draft.withElementTextColor(key, slotKey: slot, mode: .manual, colorHex: effectiveTextColor())
        }
        if capabilities.globalElementKeys.contains(key) {
            let mode: ScoreboardStyleColorModeV2 = enabled ? .auto : .manual
            let color = enabled ? "FFFFFF" : effectiveTextColor()
            for other in ScoreboardStyleSlotKeyV2.allCases where other != slot && other.legacySlot != nil {
                next = next.withElementTextColor(key, slotKey: other, mode: mode, colorHex: color)
            }
        }
        controller.updateDraft(next)
    }

    private func selectTheme(_ theme: ScoreboardTheme) {
        var themed = ScoreboardStyleProfileV2.default(for: controller.styleID, theme: theme)
        themed.serverIndicatorColorHex = draft.serverIndicatorColorHex
        themed.serverIndicatorHidden = draft.serverIndicatorHidden
        themed.serverIndicatorStyle = draft.serverIndicatorStyle
        themed.receiverIndicatorHidden = draft.receiverIndicatorHidden
        themed.nameFontCode = draft.nameFontCode
        themed.backdrop = draft.backdrop
        controller.updateDraft(themed)
    }

    private func commitRecentColor(_ color: String) {
        let next = mergeRecentStyleColor(recentColors, color)
        if next != recentColors {
            recentColors = next
            PreferencesManager.shared.scoreboardRecentStyleColors = next
        }
    }

    private var customColorHeader: some View {
        HStack(spacing: isLargeLayout ? 12 : 10) {
            Button(action: { customColorOpen = false }) {
                Image(systemName: "chevron.backward")
                    .font(.system(size: isLargeLayout ? 20 : 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: isLargeLayout ? 44 : 36, height: isLargeLayout ? 44 : 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(NSLocalizedString("back", value: "返回", comment: "")))
            .accessibilityIdentifier("scoreboard_style_custom_color_back")

            Text(NSLocalizedString("style_custom_color", value: "自定义颜色", comment: ""))
                .font(.system(size: isLargeLayout ? 20 : 16, weight: .medium))
                .foregroundStyle(.white)
            Spacer()
        }
        .frame(height: isLargeLayout ? 64 : 56)
        .padding(.leading, isLargeLayout ? 14 : 10)
        .padding(.trailing, isLargeLayout ? 24 : 18)
    }

    // MARK: 各面板

    /// 背景栏 chip 的侧别文案：左 / 中间 / 右，与色板标题同一套资源。
    private func slotTitle(_ slot: ScoreboardStyleSlotKeyV2) -> String {
        switch slot {
        case .sideLeft: return String(localized: "style_slot_left")
        case .sideCenter: return String(localized: "style_slot_center")
        case .sideRight: return String(localized: "style_slot_right")
        // 多人计分的 player_N 槽位不会出现在背景 chips 里（capabilities.slotKeys 只给三栏侧别）。
        default: return slot.rawValue
        }
    }

    private var backgroundPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 纯色背景：左/中/右三个 chip + 一块色板，不再上图左右背景概览卡。
            HStack(spacing: 8) {
                ForEach(capabilities.slotKeys, id: \.self) { slot in
                    if capabilities.canEditBackground(slot) {
                        workbenchChoice(slotTitle(slot), selected: backgroundTarget == .slot(slot)) {
                            setBackgroundTarget(.slot(slot))
                        }
                    }
                }
            }

            ColorPickerPanel(
                selectedColor: activeBackgroundColor(),
                recentColors: recentColors,
                presetColors: StyleEditPalette.backgroundPresets,
                showCurrentColor: true,
                colorTitle: String(localized: "style_background_color"),
                isLargeLayout: isLargeLayout,
                onPreview: { previewBackground($0) },
                onOpenCustom: { customColorOpen = true }
            )
        }
        .padding(isLargeLayout ? 24 : 18)
    }

    private var serverIndicatorPanel: some View {
        VStack(spacing: 12) {
            Text(NSLocalizedString("scoreboard_style_server_shared_hint", value: "左右指示器共用同一种颜色", comment: ""))
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.58))
                .frame(maxWidth: .infinity, alignment: .leading)

            ColorPickerPanel(
                selectedColor: draft.serverIndicatorColorHex ?? "30D158",
                recentColors: recentColors,
                presetColors: StyleEditPalette.textColorCandidates,
                showCurrentColor: true,
                colorTitle: String(localized: "style_server_color"),
                isLargeLayout: isLargeLayout,
                onPreview: { previewServerIndicatorColor($0) },
                onOpenCustom: { customColorOpen = true }
            )
        }
        .padding(isLargeLayout ? 24 : 18)
    }

    private func fontSizeHeader<Readout: View>(@ViewBuilder readout: () -> Readout) -> some View {
        HStack(spacing: 8) {
            Text(NSLocalizedString("scoreboard_style_font_size", value: "Text size (same on both sides)", comment: ""))
                .font(.system(size: fontSizeHeaderLabelSize, weight: .medium))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            readout()
                .multilineTextAlignment(.trailing)
                .layoutPriority(1)
        }
    }

    private var elementPanel: some View {
        let range = ScoreboardFontSizePolicy.range(isLargeScreen: isLargeLayout)
        let multiplier = typographySession?.effectivePreference.multiplier(for: uiState.activeElementKey) ?? 1
        // 该元素在当前几何下已无法放大（如 SE 篮球侧栏的主分：基础字号已超过宽度上限）。
        // 此时冻结滑块并给出说明，避免“能拖、数字在变、字号不动”的假象。
        let effectiveUpper = elementEffectiveUpperBound(uiState.activeElementKey, range: range)
        let isFontSizeFrozen = effectiveUpper.map { $0 <= 1.0 + 1e-9 } ?? false
        let sliderRange = effectiveUpper.map { range.lowerBound ... max(range.lowerBound, $0) } ?? range
        return VStack(spacing: 12) {
            VStack(spacing: 6) {
                fontSizeHeader {
                    if isFontSizeFrozen {
                        Text(NSLocalizedString(
                            "scoreboard_style_font_size_device_max",
                            value: "已达本机上限",
                            comment: ""
                        ))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.56))
                        .accessibilityIdentifier("scoreboard_style_font_size_capped")
                    } else {
                        valuePill(String(format: "%.2fx", multiplier))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                Slider(
                    value: Binding(
                        get: { multiplier },
                        set: { typographySession?.updateElementMultiplier($0, for: uiState.activeElementKey, isLargeScreen: isLargeLayout) }
                    ),
                    in: sliderRange
                )
                .disabled(isFontSizeFrozen)
                .opacity(isFontSizeFrozen ? 0.4 : 1)
            }

            // 左侧 / 右侧只影响文字颜色，因此紧跟在字号之后、颜色之前（与 Android / 鸿蒙一致）。
            if !capabilities.globalElementKeys.contains(uiState.activeElementKey) {
                centeredChipRow {
                    HStack(spacing: 8) {
                        ForEach(capabilities.slotKeys, id: \.self) { slot in
                            workbenchChoice(slotTitle(slot), selected: uiState.activeElementSlot == slot) {
                                uiState.openElement(uiState.activeElementKey, slot: slot)
                            }
                        }
                    }
                }
            }

            Rectangle()
                .fill(Color.white.opacity(0.16))
                .frame(height: 0.7)

            VStack(spacing: 10) {
                // 「自动」收进色板第一格；标题行只留色板自己的「文字颜色 + 当前生效色值」，
                // 不再有同名开关，也不会出现两行「文字颜色」。
                ColorPickerPanel(
                    selectedColor: effectiveTextColor(),
                    recentColors: recentColors,
                    presetColors: StyleEditPalette.textColorCandidates,
                    showCurrentColor: true,
                    colorTitle: String(localized: "style_text_color"),
                    isLargeLayout: isLargeLayout,
                    autoSelected: isAutoContrastActive(),
                    onSelectAuto: { toggleAutoContrast(true) },
                    onPreview: { previewTextColor($0) },
                    onOpenCustom: { customColorOpen = true }
                )
            }
        }
        .padding(isLargeLayout ? 24 : 18)
    }

}

// MARK: - 圆形 HSV 取色器（对齐安卓 CircularColorPickerOverlay）

/// 样式面板内二级页使用的圆形 HSV 取色器。拖动手势实时预览（onPreview），松手提交（onCommit）。
struct CircularColorPickerPage: View {
    let selectedColor: String
    var isLargeLayout: Bool
    let onPreview: (String) -> Void
    let onCommit: (String) -> Void

    @State private var previewColor: String

    private var wheelSize: CGFloat { isLargeLayout ? 210 : 168 }
    private var markerSize: CGFloat { isLargeLayout ? 20 : 18 }

    init(selectedColor: String, isLargeLayout: Bool, onPreview: @escaping (String) -> Void, onCommit: @escaping (String) -> Void) {
        self.selectedColor = selectedColor
        self.isLargeLayout = isLargeLayout
        self.onPreview = onPreview
        self.onCommit = onCommit
        _previewColor = State(initialValue: ScoreboardStyleProfileV2.normalizedHex(selectedColor) ?? "FFFFFF")
    }

    var body: some View {
        VStack(spacing: isLargeLayout ? 14 : 10) {
            currentColorRow
            colorWheel
        }
        .padding(.horizontal, isLargeLayout ? 20 : 16)
        .padding(.vertical, isLargeLayout ? 18 : 14)
    }

    private var currentColorRow: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(previewColor.styleColor)
                .frame(width: isLargeLayout ? 34 : 30, height: isLargeLayout ? 34 : 30)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.48), lineWidth: 1))
            VStack(alignment: .leading, spacing: 2) {
                Text(NSLocalizedString("style_current_color", value: "当前颜色", comment: ""))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.52))
                Text(previewColor)
                    .font(.system(size: isLargeLayout ? 16 : 14, weight: .medium))
                    .foregroundStyle(.white)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.055))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
    }

    private var colorWheel: some View {
        let radius = wheelSize / 2
        let hsv = ScoreboardStyleColorMath.colorToHsv(previewColor)
        let angle = (hsv?.hue ?? 0) * .pi / 180
        let saturation = hsv?.saturation ?? 1
        let markerX = radius + cos(angle) * saturation * radius - markerSize / 2
        let markerY = radius + sin(angle) * saturation * radius - markerSize / 2

        return ZStack {
            Circle()
                .fill(
                    AngularGradient(
                        colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                        center: .center
                    )
                )
            Circle()
                .fill(
                    RadialGradient(
                        colors: [.white, .white.opacity(0)],
                        center: .center,
                        startRadius: 0,
                        endRadius: radius * 0.58
                    )
                )
            Circle()
                .fill(previewColor.styleColor)
                .frame(width: markerSize, height: markerSize)
                .overlay(Circle().strokeBorder(Color.white, lineWidth: 3))
                .shadow(color: .black.opacity(0.3), radius: 2)
                .offset(x: markerX - radius + markerSize / 2, y: markerY - radius + markerSize / 2)
        }
        .frame(width: wheelSize, height: wheelSize)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let point = value.location
                    let dx = (point.x - radius) / radius
                    let dy = (point.y - radius) / radius
                    let next = ScoreboardStyleColorMath.colorWheelPointToHex(pointX: dx, pointY: dy)
                    previewColor = next
                    onPreview(next)
                }
                .onEnded { _ in
                    onCommit(previewColor)
                }
        )
    }
}

// MARK: - 色板（常用色 + 最近色 + 自定义入口，对齐安卓 ColorPickerPanel）

struct ColorPickerPanel: View {
    @Environment(\.locale) private var locale
    let selectedColor: String
    let recentColors: [String]
    let presetColors: [String]
    var showCurrentColor: Bool
    /// 颜色区标题；不传则沿用「常用颜色」。
    var colorTitle: String? = nil
    var isLargeLayout: Bool
    /// 文字色板顶部的「自动」格子：自动对比不再是标题行里的独立开关。
    var autoSelected: Bool = false
    var onSelectAuto: (() -> Void)? = nil
    let onPreview: (String) -> Void
    let onOpenCustom: () -> Void

    @State private var containerWidth: CGFloat = 0

    var body: some View {
        let displayColors: [String] = {
            var result: [String] = []
            func add(_ color: String) {
                guard let normalized = ScoreboardStyleProfileV2.normalizedHex(color),
                      !result.contains(where: { styleColorsEqual($0, normalized) }) else { return }
                result.append(normalized)
            }
            presetColors.forEach(add)
            recentColors.forEach(add)
            return result
        }()

        return VStack(alignment: .leading, spacing: isLargeLayout ? 14 : 12) {
            // 标题行右侧带当前色值：取代过去那张独立的「当前颜色」卡片，信息保留但不再独占一层。
            HStack(spacing: 10) {
                Text(colorTitle ?? NSLocalizedString("style_common_colors", value: "常用颜色", comment: ""))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color(hex: "D7DCE5"))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if showCurrentColor {
                    Circle()
                        .fill(ScoreboardStyleProfileV2.normalizedHex(selectedColor).map { Color(hex: $0) } ?? .white)
                        .frame(width: 16, height: 16)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                    Text(selectedColor.styleDisplayHex)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.64))
                        .lineLimit(1)
                }
            }

            // 列数随容器宽度自适应（宽面板一行多放、窄面板少放避免溢出），圆点尺寸不变、格子等宽撑满整行；
            // 与安卓 WorkbenchColors / 鸿蒙 columnsTemplate 同一换算：columns = floor((宽 + 间距) / (圆点 + 间距))，
            // 首帧未量到宽度时退回原来的 6 列。
            // 与 Android WorkbenchColors 同径：色点 34、间距 9，不随大屏放大。
            let dotSize: CGFloat = 34
            let swatchGap: CGFloat = 9
            let columns = containerWidth > 0 ? max(3, Int((containerWidth + swatchGap) / (dotSize + swatchGap))) : 6
            let autoCell = onSelectAuto == nil ? [] : ["auto"]
            let rows = (autoCell + displayColors + ["custom"]).chunked(into: columns)
            ForEach(rows.indices, id: \.self) { rowIndex in
                let row = rows[rowIndex]
                HStack(spacing: swatchGap) {
                    ForEach(0..<columns, id: \.self) { index in
                        ZStack {
                            if index < row.count {
                                let value = row[index]
                                if value == "custom" {
                                    customColorDot
                                } else if value == "auto" {
                                    autoColorDot(size: dotSize)
                                } else {
                                    let isSelected = !autoSelected && styleColorsEqual(selectedColor, value)
                                    Button {
                                        onPreview(value)
                                    } label: {
                                        Circle()
                                            .fill(value.styleColor)
                                            .frame(width: dotSize, height: dotSize)
                                            .overlay(Circle().strokeBorder(
                                                isSelected ? StyleEditPalette.accentGreen : Color.white.opacity(0.32),
                                                lineWidth: isSelected ? 3 : 1
                                            ))
                                            // 选中色点内加勾，勾色按底色可见性取黑/白（与 Android 同一口径）。
                                            .overlay {
                                                if isSelected {
                                                    Image(systemName: "checkmark")
                                                        .font(.system(size: dotSize * 0.5, weight: .bold))
                                                        .foregroundStyle(ScoreboardStyleColorMath.isReadableTextColor("FFFFFF", on: value)
                                                            ? Color.white : Color.black)
                                                }
                                            }
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(value.styleDisplayHex)
                                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { containerWidth = $0 }
    }

    /// 「自动」圆点：左白右黑，表示按背景自动选黑/白文字；选中时绿色描边 + 勾。
    private func autoColorDot(size: CGFloat) -> some View {
        Button(action: { onSelectAuto?() }) {
            ZStack {
                LinearGradient(
                    colors: [Color(hex: "F2F2F7"), Color(hex: "F2F2F7"), Color(hex: "111111"), Color(hex: "111111")],
                    startPoint: .leading, endPoint: .trailing
                )
                .clipShape(Circle())
                .frame(width: size, height: size)
                .overlay(Circle().strokeBorder(
                    autoSelected ? StyleEditPalette.accentGreen : Color.white.opacity(0.32),
                    lineWidth: autoSelected ? 3 : 1
                ))
                Text(verbatim: locale.language.languageCode?.identifier == "zh" ? "自" : "A")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 2)
                    .padding(.vertical, 1)
                    .background(StyleEditPalette.controlBackground, in: Capsule())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(NSLocalizedString("style_color_automatic", value: "自动", comment: "")))
        .accessibilityAddTraits(autoSelected ? [.isSelected] : [])
        .accessibilityIdentifier("scoreboard_style_text_auto")
    }

    private var customColorDot: some View {
        let size: CGFloat = isLargeLayout ? 38 : 32
        return Button(action: onOpenCustom) {
            ZStack {
                Circle()
                    .fill(
                        AngularGradient(
                            colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                            center: .center
                        )
                    )
                    .frame(width: size, height: size)
                Circle()
                    .fill(Color(hex: "0C0C0C").opacity(0.96))
                    .frame(width: size - (isLargeLayout ? 14 : 12), height: size - (isLargeLayout ? 14 : 12))
            }
        }
        .buttonStyle(.plain)
    }
}

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}

// MARK: - 挂载入口

extension View {
    /// 样式编辑悬浮层：编辑会话开启时叠加全屏编辑器（对齐安卓 ScoreboardStyleEditorLayer）。
    /// controller 为 nil（尚未开启过编辑会话）时不挂载。
    func scoreboardStyleEditOverlay(
        controller: ScoreboardStyleEditorController?,
        typographySession: ScoreboardTypographySession?,
        uiState: ScoreboardStyleEditorUiState,
        onCancel: @escaping () -> Void
    ) -> some View {
        overlay {
            if let controller, controller.isEditing {
                ScoreboardStyleEditOverlayView(
                    controller: controller,
                    typographySession: typographySession,
                    uiState: uiState,
                    onCancel: onCancel
                )
                .environment(\.scoreboardStyleEditorUiState, uiState)
                .environment(\.scoreboardStyleEditingActive, true)
                .zIndex(400)
                .transition(.opacity)
            }
        }
        .environment(\.scoreboardStyleEditorUiState, uiState)
        .environment(\.scoreboardStyleEditingActive, controller?.isEditing == true)
        .animation(.easeInOut(duration: 0.2), value: controller?.isEditing == true)
    }
}

private struct ScoreboardStylePreviewSwappedKey: EnvironmentKey {
    static let defaultValue = false
}
extension EnvironmentValues {
    var scoreboardStylePreviewSwapped: Bool {
        get { self[ScoreboardStylePreviewSwappedKey.self] }
        set { self[ScoreboardStylePreviewSwappedKey.self] = newValue }
    }
}
private struct ScoreboardServerSelectableModifier: ViewModifier {
    var hidden: Bool
    @Environment(\.scoreboardStyleEditingActive) private var editing
    @Environment(\.scoreboardStyleEditorUiState) private var uiState
    func body(content: Content) -> some View {
        if editing, let uiState {
            content.opacity(hidden ? 0.25 : 1).padding(8).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.6), lineWidth: 2))
                .contentShape(Rectangle()).onTapGesture { uiState.openPanel(.server) }
                .accessibilityIdentifier("scoreboard_style_element_server")
        } else { content.opacity(hidden ? 0 : 1) }
    }
}
extension View {
    func styleServerSelectable(hidden: Bool = false) -> some View { modifier(ScoreboardServerSelectableModifier(hidden: hidden)) }
}
