import ScoreCore
import SwiftUI

struct TableTennisAdministrativeMarkerStatus: Equatable {
    let timeoutUsed: Bool
    let hasYellowCard: Bool
    let redCardCount: Int
}

enum TableTennisAdministrativeMarkerPolicy {
    static func displayedRedCardCount(_ count: Int) -> Int {
        min(2, max(0, count))
    }
}

struct TableTennisAdministrativeCards: View {
    let status: TableTennisAdministrativeMarkerStatus
    var alignment: Alignment = .center
    var scale: CGFloat = 1

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 3 * scale) { symbols }.fixedSize()
            VStack(spacing: 3 * scale) { symbols }.fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: alignment)
    }

    @ViewBuilder private var symbols: some View {
        if status.timeoutUsed { RallyPenaltyCard(scale: scale, color: .white) }
        if status.hasYellowCard { RallyPenaltyCard(scale: scale, color: .yellow) }
        ForEach(0..<TableTennisAdministrativeMarkerPolicy.displayedRedCardCount(status.redCardCount), id: \.self) { _ in
            RallyPenaltyCard(scale: scale, color: .red)
        }
    }
}

/// 羽毛球判罚外侧标记状态：黄牌累计张数 + 红牌张数 + 取消资格（黑卡）。
struct BadmintonMisconductMarkerStatus: Equatable {
    let yellowCount: Int
    let redCount: Int
    let disqualified: Bool
}

struct BadmintonMisconductCards: View {
    let status: BadmintonMisconductMarkerStatus
    var alignment: Alignment = .center
    var scale: CGFloat = 1

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 3 * scale) { symbols }.fixedSize()
            VStack(spacing: 3 * scale) { symbols }.fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: alignment)
    }

    @ViewBuilder private var symbols: some View {
        // 对齐安卓 resolveBadmintonMarkerStates：黄/红各最多展示 2 张，黑卡单张。
        ForEach(0..<min(2, max(0, status.yellowCount)), id: \.self) { _ in
            RallyPenaltyCard(scale: scale, color: .yellow)
        }
        ForEach(0..<min(2, max(0, status.redCount)), id: \.self) { _ in
            RallyPenaltyCard(scale: scale, color: .red)
        }
        if status.disqualified {
            RallyPenaltyCard(scale: scale, color: Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255))
        }
    }
}

private struct RallyPenaltyCard: View {
    let scale: CGFloat
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 2 * scale)
            .fill(color)
            .overlay {
                RoundedRectangle(cornerRadius: 2 * scale)
                    .stroke(.black.opacity(0.22), lineWidth: max(0.75, scale * 0.75))
            }
            .frame(width: 14 * scale, height: 21 * scale)
    }
}

// Measure the rendered score (including inline sets) on each screen side.
// Preference propagation keeps independent boards and previews isolated.
struct CourtScoreFrames: PreferenceKey {
    static let defaultValue: [Bool: CGRect] = [:]
    static func reduce(value: inout [Bool: CGRect], nextValue: () -> [Bool: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}

struct CourtScoreInsets {
    let inner: CGFloat
    let outer: CGFloat

    init(scale: CGFloat = 1, breakInset: CGFloat = 0) {
        inner = max(68 * scale, breakInset) + 6
        outer = 24 * min(1.5, scale) + 6
    }

    func available(_ width: CGFloat) -> CGFloat { max(24, width - inner - outer) }
}

extension EnvironmentValues {
    @Entry var courtScoreInsets: CourtScoreInsets = .init()
}

private struct CourtScoreLayout: Layout {
    let left: Bool
    let insets: CourtScoreInsets

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        guard let width = proposal.width, width.isFinite else { return child.sizeThatFits(proposal) }
        let size = child.sizeThatFits(.init(width: insets.available(width), height: proposal.height))
        return CGSize(width: width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        let target = ProposedViewSize(width: insets.available(bounds.width), height: bounds.height)
        let gap = (bounds.width - child.sizeThatFits(target).width) / 2
        // Keep one card outside, and the service indicator and game point inside.
        let shift = max(0, min(insets.inner - gap, gap - insets.outer))
        child.place(at: CGPoint(x: bounds.midX + (left ? -shift : shift), y: bounds.midY),
                    anchor: .center, proposal: target)
    }
}

extension View {
    @ViewBuilder func courtScore(left: Bool, enabled: Bool, insets: CourtScoreInsets = .init()) -> some View {
        if enabled {
            CourtScoreLayout(left: left, insets: insets) {
                self.background {
                    GeometryReader { frame in
                        Color.clear.preference(key: CourtScoreFrames.self, value: [left: frame.frame(in: .global)])
                    }
                }
            }
        } else {
            self
        }
    }
}

struct RallyAdministrativeMarkers<Cards: View>: View {
    let frames: [Bool: CGRect]
    var scale: CGFloat = 1
    let cards: (MatchSide, Alignment) -> Cards

    var body: some View {
        GeometryReader { proxy in
            let board = proxy.frame(in: .global)
            let inset = 10 * scale
            ForEach([true, false], id: \.self) { left in
                let score = frames[left] ?? .zero
                let gap = left ? score.minX - board.minX : board.maxX - score.maxX
                let room = score.isEmpty ? 0 : max(0, gap - inset - 6)
                let width = max(14 * scale, room)
                cards(left ? .left : .right, left ? .leading : .trailing)
                    .frame(width: width)
                    .position(x: left ? inset + width / 2 : board.width - inset - width / 2,
                              y: score.isEmpty ? board.height / 2 : score.midY - board.minY)
            }
        }
        .allowsHitTesting(false)
    }
}
