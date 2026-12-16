import SwiftUI

enum HomeToolsLayoutPolicy {
    static let maximumPadToolCount = 10
    static let minimumWideColumns = 4
    static let maximumWideColumns = 10
    static let wideItemMinimumWidth: CGFloat = 92
    static let wideColumnSpacing: CGFloat = 8

    /// 与鸿蒙 `toolCatalog.ts` 的 HOME_TOOL_IDS 对齐：10 项、顺序一致。
    /// 此前缺 random_team / fullscreen_barrage，两端口径不一致。
    private static let compactToolIDs = [
        "whistle", "flip_coin", "points_table", "random_team",
        "dice", "ten_second", "red_yellow_card", "fullscreen_barrage",
        "time", "aa_calculator"
    ]

    static func tools(isPad: Bool) -> [ToolItem] {
        if isPad {
            return Array(ToolItem.allTools.prefix(maximumPadToolCount))
        }

        let toolsByID = Dictionary(uniqueKeysWithValues: ToolItem.allTools.map { ($0.id, $0) })
        return compactToolIDs.compactMap { toolsByID[$0] }
    }

    static func wideColumnCount(forWidth width: CGFloat, toolCount: Int) -> Int {
        guard toolCount > 0 else { return 1 }

        let estimated = Int(
            (max(0, width) + wideColumnSpacing)
                / (wideItemMinimumWidth + wideColumnSpacing)
        )
        let minimum = min(minimumWideColumns, toolCount)
        return min(
            min(maximumWideColumns, toolCount),
            max(minimum, estimated)
        )
    }
}

// MARK: - ToolItemView
struct ToolItemView: View {
    let tool: ToolItem
    let iconColor: Color
    let isWide: Bool
    var onClickCallback: (() -> Void)? = nil

    var body: some View {
        Button(action: {
            onClickCallback?()
        }) {
            VStack(spacing: 4) {
                AppCatalogIcon(tool: tool, size: 48, artworkSize: 64)
                    .frame(width: 64, height: 64)

                // Label（与 Score/Timer/工具列表共用中文一行、外文两行口径）
                Text(tool.title)
                    .font(.system(size: Theme.fontBody2))
                    .foregroundColor(Theme.textPrimary)
                    .gridCardTitleStyle()
            }
            .frame(maxWidth: isWide ? .infinity : nil)
            .frame(width: isWide ? nil : 84)
        }
        .buttonStyle(CardButtonStyle()) // Using the custom button style for animations
        .accessibilityIdentifier("home_tool_\(tool.id)")
        .accessibilityLabel(tool.title)
        .onAppear {
            // Preload the dice webview while the tile is on screen so pushing
            // the dice page doesn't stall the transition. The delay keeps the
            // webview creation out of the grid's own push animation.
            if tool.id == "dice" {
                DiceWebEngine.shared.warmUp(after: 0.5)
            }
        }
    }
}

/// 只在工具目标页真正出现时记一次打开，跳转失败不计数。
struct ToolOpenRecorderState {
    private var recorded = false

    mutating func destinationAppeared(tool: ToolItem, usage: HomeToolUsage) {
        guard !recorded else { return }
        recorded = true
        usage.recordOpen(tool)
    }
}

private struct ToolOpenRecorder: ViewModifier {
    let tool: ToolItem
    @State private var state = ToolOpenRecorderState()

    func body(content: Content) -> some View {
        content.onAppear {
            state.destinationAppeared(tool: tool, usage: .shared)
        }
    }
}

extension View {
    func recordsToolOpen(_ tool: ToolItem) -> some View {
        modifier(ToolOpenRecorder(tool: tool))
    }
}

// MARK: - ProToolsSectionView
struct ProToolsSectionView: View {
    var isPad: Bool = false
    var isWide: Bool = false
    var availableWidth: CGFloat = 0
    var onToolClick: ((ToolItem) -> Void)? = nil
    var onEnterToolsPage: (() -> Void)? = nil

    private let homeToolsText = NSLocalizedString("home_tools", comment: "Tools section title")

    init(
        isPad: Bool = false,
        isWide: Bool = false,
        availableWidth: CGFloat = 0,
        onToolClick: ((ToolItem) -> Void)? = nil,
        onEnterToolsPage: (() -> Void)? = nil
    ) {
        self.isPad = isPad
        self.isWide = isWide
        self.availableWidth = availableWidth
        self.onToolClick = onToolClick
        self.onEnterToolsPage = onEnterToolsPage
    }

    private var tools: [ToolItem] {
        HomeToolUsage.shared.ordered(HomeToolsLayoutPolicy.tools(isPad: isPad))
    }

    private func iconColor(for tool: ToolItem) -> Color {
        tool.id == "whistle" ? Theme.toolWhistleRed : Theme.toolGray
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header: 标题 + 右侧 > 进入工具页
            HStack {
                SectionTitleView(title: homeToolsText)
                Spacer()
                if !isWide, let onEnterToolsPage = onEnterToolsPage {
                    Button(action: onEnterToolsPage) {
                        Image(systemName: "chevron.forward")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(Theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home_all_tools_button")
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, Theme.sectionContentSpacing)

            if isWide {
                let columnCount = HomeToolsLayoutPolicy.wideColumnCount(
                    forWidth: availableWidth,
                    toolCount: tools.count
                )
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: HomeToolsLayoutPolicy.wideColumnSpacing),
                        count: columnCount
                    ),
                    spacing: 20
                ) {
                    ForEach(tools) { tool in
                        ToolItemView(
                            tool: tool,
                            iconColor: iconColor(for: tool),
                            isWide: true,
                            onClickCallback: {
                                onToolClick?(tool)
                            }
                        )
                    }
                }
            } else {
                // Mobile: Horizontal Scroll List
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 0) { // List({ space: 0 }), listDirection(Axis.Horizontal)
                        ForEach(tools) { tool in
                            ToolItemView(
                                tool: tool,
                                iconColor: iconColor(for: tool),
                                isWide: false,
                                onClickCallback: {
                                    onToolClick?(tool)
                                }
                            )
                        }
                    }
                    .padding(.leading, 0) // padding({ left: 0 })
                }
                .frame(height: 120)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading) // alignItems(HorizontalAlign.Start)
    }
}
