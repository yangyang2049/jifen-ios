import SwiftUI

struct ToolsTab: View {
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ToolsListPageView(onToolTap: { path.append($0) })
            .navigationDestination(for: ToolItem.self) { tool in
                tool.view
                    .recordsToolOpen(tool)
                    .appAnalyticsScreen(AnalyticsScreen.tool(id: tool.id) ?? .toolsPage)
                    .navigationTitle(tool.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar(.hidden, for: .tabBar)
            }
        }
    }
}

/// 工具列表内容页，无内层 NavigationStack，用于从首页 push 时避免嵌套导致自动退出。
/// 布局对齐计分 Tab：宽窗口内容居中、分区标题带绿竖条、网格近正方形卡片。
struct ToolsListPageView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.usesExpandedPhoneLayout) private var expandedPhone
    var onToolTap: ((ToolItem) -> Void)? = nil

    var body: some View {
        GeometryReader { proxy in
            let usesExpandedLayout = horizontalSizeClass == .regular
            let horizontalInset = expandedPhone ? Theme.expandedPhonePageInset : Theme.pageHorizontalInset(for: horizontalSizeClass)
            let availableWidth = max(
                0,
                min(proxy.size.width - horizontalInset * 2, expandedPhone ? Theme.expandedPhoneContentMaxWidth : (usesExpandedLayout ? 1080 : .infinity))
            )

            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                    ToolSectionView(
                        title: NSLocalizedString("match_tools", comment: "Match Tools"),
                        tools: ToolItem.competitionTools,
                        availableWidth: availableWidth,
                        usesExpandedLayout: usesExpandedLayout
                    ) { tool in
                        onToolTap?(tool)
                    }
                    ToolSectionView(
                        title: NSLocalizedString("other_tools", comment: "Other Tools"),
                        tools: ToolItem.otherTools,
                        availableWidth: availableWidth,
                        usesExpandedLayout: usesExpandedLayout
                    ) { tool in
                        onToolTap?(tool)
                    }
                }
                .frame(maxWidth: expandedPhone ? Theme.expandedPhoneContentMaxWidth : (usesExpandedLayout ? 1080 : .infinity))
                .frame(maxWidth: .infinity)
                .padding(.horizontal, horizontalInset)
                .padding(.top, usesExpandedLayout ? Theme.lg : Theme.md)
                .padding(.bottom, Theme.tabContentBottomPadding)
            }
            .background(Theme.backgroundColor)
        }
        .navigationTitle(NSLocalizedString("tools_title", comment: "Tools"))
        .navigationBarTitleDisplayMode(.inline)
        .appAnalyticsScreen(.toolsPage)
    }
}

// Remove duplicate ToolItem struct, it's now in ToolDefinitions.swift
// struct ToolItem: Identifiable, Hashable { ... }

struct ToolSectionView: View {
    let title: String
    let tools: [ToolItem]
    let availableWidth: CGFloat
    let usesExpandedLayout: Bool
    let onToolClick: (ToolItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.sectionContentSpacing) {
            SectionTitleView(title: title)

            LazyVGrid(columns: gridColumns, spacing: Theme.gridSpacing) {
                ForEach(tools, id: \.self) { tool in
                    ToolCardView(tool: tool) {
                        onToolClick(tool)
                    }
                }
            }
        }
    }

    private var gridColumns: [GridItem] {
        let count = Theme.catalogColumnCount(availableWidth: availableWidth, usesExpandedLayout: usesExpandedLayout)
        return Array(
            repeating: GridItem(.flexible(), spacing: Theme.gridSpacing),
            count: count
        )
    }
}

struct ToolCardView: View {
    let tool: ToolItem
    let action: () -> Void

    var body: some View {
        Button(action: {
            VibrationManager.shared.vibrateLight()
            AppAnalytics.trackContentSelection(
                contentType: "tool",
                itemID: tool.id,
                entryPoint: .toolsPage
            )
            action()
        }) {
            VStack(spacing: 10) {
                // 仅放大图案，保留原有占位，避免改变格子尺寸和标题位置。
                AppCatalogIcon(tool: tool, size: 44, artworkSize: 56)

                Text(tool.title)
                    .font(.system(size: Theme.fontBody2))
                    .foregroundColor(Theme.textPrimary)
                    .gridCardTitleStyle()
            }
            // 图标加高 4pt 后纵向 padding 各收 2pt，卡片总高与网格节奏保持不变
            .padding(.vertical, Theme.cardPadding - 2)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 92)
            .background(Theme.appCardBackground)
            .cornerRadius(Theme.cornerRadius)
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityIdentifier("tool_card_\(tool.id)")
        .accessibilityLabel(tool.title)
        .onAppear {
            // Preload the dice webview while the tile is on screen so pushing
            // the dice page doesn't stall the transition. The delay keeps the
            // webview creation out of the tools grid's own push animation.
            if tool.id == "dice" {
                DiceWebEngine.shared.warmUp(after: 0.5)
            }
        }
    }
}

#Preview {
    NavigationStack {
        ToolsTab()
    }
}
