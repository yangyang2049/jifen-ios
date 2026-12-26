import SwiftUI

/// 台球共用权重行容器（支持权重 `0` 按子视图固有宽度排布，正权重按比例分配剩余宽度）。
struct BilliardsWeightedRow<Content: View>: View {
    let weights: [CGFloat]
    var spacing: CGFloat = 0
    @ViewBuilder let content: () -> Content

    var body: some View {
        BilliardsWeightedRowLayout(weights: weights, spacing: spacing) {
            content()
        }
    }
}

struct BilliardsWeightedRowLayout: Layout {
    let weights: [CGFloat]
    var spacing: CGFloat = 0

    /// 纯计算列宽（供测试和共用 Layout 复用）。`fixedWidths[i]` 在权重 `<= 0` 时作为固有列宽。
    nonisolated static func columnWidths(
        total: CGFloat,
        weights: [CGFloat],
        fixedWidths: [CGFloat],
        spacing: CGFloat
    ) -> [CGFloat] {
        let count = fixedWidths.count
        guard count > 0 else { return [] }
        let gaps = spacing * CGFloat(max(0, count - 1))
        var widths = [CGFloat](repeating: 0, count: count)
        var fixedTotal: CGFloat = 0
        var weightTotal: CGFloat = 0
        for index in 0..<count {
            let weight = index < weights.count ? weights[index] : 1
            if weight > 0 {
                weightTotal += weight
            } else {
                widths[index] = fixedWidths[index]
                fixedTotal += widths[index]
            }
        }
        let available = max(0, total - gaps - fixedTotal)
        guard weightTotal > 0 else { return widths }
        for index in 0..<count {
            let weight = index < weights.count ? weights[index] : 1
            if weight > 0 {
                widths[index] = available * weight / weightTotal
            }
        }
        return widths
    }

    private func columnWidths(total: CGFloat, subviews: Subviews) -> [CGFloat] {
        let fixedWidths = subviews.indices.map { index -> CGFloat in
            let weight = index < weights.count ? weights[index] : 1
            return weight > 0 ? 0 : subviews[index].sizeThatFits(.unspecified).width
        }
        return Self.columnWidths(total: total, weights: weights, fixedWidths: fixedWidths, spacing: spacing)
    }

    private func columnHeights(widths: [CGFloat], subviews: Subviews) -> [CGFloat] {
        subviews.indices.map { index in
            subviews[index].sizeThatFits(ProposedViewSize(width: widths[index], height: nil)).height
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let idealWidth = subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width }
            + spacing * CGFloat(max(0, subviews.count - 1))
        let total = proposal.width ?? idealWidth
        let widths = columnWidths(total: total, subviews: subviews)
        let height = columnHeights(widths: widths, subviews: subviews).max() ?? 0
        return CGSize(width: total, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = columnWidths(total: bounds.width, subviews: subviews)
        let heights = columnHeights(widths: widths, subviews: subviews)
        var x = bounds.minX
        for index in subviews.indices {
            subviews[index].place(
                at: CGPoint(x: x, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(width: widths[index], height: heights[index])
            )
            x += widths[index] + spacing
        }
    }
}

/// 台球底部操作栏等比按钮行（对齐 Compose `Row(weight)`，保留 `idealWidth` 供测试与九球/双打面板复用）。
struct BilliardsShotActionRow: Layout {
    let weights: [CGFloat]
    var spacing: CGFloat = 6

    nonisolated static func idealWidth(weights: [CGFloat], spacing: CGFloat) -> CGFloat {
        120 * weights.reduce(0, +) + CGFloat(max(0, weights.count - 1)) * spacing
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let idealWidth = Self.idealWidth(weights: weights, spacing: spacing)
        let width = min(proposal.width ?? idealWidth, idealWidth)
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 44
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = BilliardsWeightedRowLayout.columnWidths(
            total: bounds.width,
            weights: weights,
            fixedWidths: [CGFloat](repeating: 0, count: subviews.count),
            spacing: spacing
        )
        var x = bounds.minX
        for (index, view) in subviews.enumerated() {
            let width = index < widths.count ? widths[index] : 0
            view.place(
                at: CGPoint(x: x, y: bounds.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: width, height: bounds.height)
            )
            x += width + spacing
        }
    }
}

typealias ThreePoolWeightedRow = BilliardsWeightedRow
