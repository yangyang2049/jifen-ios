import SwiftUI
import ScoreCore

extension EnvironmentValues {
    @Entry var footballProjectionClock: CGSize = .zero
}

extension ScoreboardDisplayState {
    func footballGoals(left: Bool) -> [[String]] {
        let key = displaysTeamZero(onLeft: left) ? "footballTeam0Goals" : "footballTeam1Goals"
        guard isFootballDisplay, case .stringRows(let rows)? = sportState?[key] else { return [] }
        return rows.prefix(3).compactMap { row in
            guard let label = row.first, !label.isEmpty else { return nil }
            return [String(label.prefix(160)), String((row.dropFirst().first ?? "").prefix(160))]
        }
    }
}

struct FootballProjectionGoals: View {
    let rows: [[String]]
    let space: CGFloat
    let unit: CGFloat

    static func capacity(space: CGFloat, unit: CGFloat) -> (line: CGFloat, count: Int) {
        let available = max(0, floor(space - 8))
        let line = min(available, max(17, round(unit * 0.049)))
        return (line, line < 17 ? 0 : min(3, Int(available / line)))
    }

    var body: some View {
        let metrics = Self.capacity(space: space, unit: unit)
        VStack(spacing: 0) {
            ForEach(Array(rows.prefix(metrics.count).enumerated()), id: \.offset) { _, row in
                let assist = row.count > 1 && !row[1].isEmpty ? "  " + row[1] : ""
                Text("\(Text(row[0]).foregroundStyle(.white))\(Text(assist).foregroundStyle(.white.opacity(0.75)))")
                    .font(.system(size: metrics.line * 0.78, weight: .medium))
                    .lineLimit(1).truncationMode(.tail)
                    .frame(height: metrics.line)
            }
        }
        .padding(.top, Theme.xs).padding(.horizontal, Theme.Inset.control)
        .frame(maxWidth: .infinity, alignment: .top)
        .allowsHitTesting(false)
    }
}

struct FootballProjectionPanel: View {
    let state: ScoreboardDisplayState
    let model: DisplayTwoSideRenderModel
    let side: DisplayTwoSideSideModel
    let left: Bool
    let scoreFont: Font
    @Environment(\.footballProjectionClock) private var clock

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let slot: ScoreboardStyleSlotKeyV2 = left ? .sideLeft : .sideRight
            let h = model.nameFontSize * 1.2
            let score = model.scoreFontSize * 1.06
            let free = max(0, (size.height - h - model.nameScoreGap - score) / 2)
            let base = model.nameHorizontalPadding
            let inner = clock.height > 0 && free < clock.height + 4 ? max(base, clock.width / 2 + 6) : base
            let outer = min(inner, max(base, size.width - inner - model.nameFontSize * 2))
            VStack(spacing: 0) {
                Text(side.name)
                    .font(ScoreboardNameFont.font(code: state.appearance.style?.nameFontCode,
                        inherited: ScoreboardFont(displayCode: state.appearance.fontCode) ?? .default,
                        size: model.nameFontSize))
                    .foregroundStyle(Color(hex: side.textHex))
                    .lineLimit(1).minimumScaleFactor(0.58)
                    .styleElementSelectable(.teamName, slotKey: slot)
                    .padding(.leading, left ? outer : inner).padding(.trailing, left ? inner : outer)
                    .frame(maxWidth: .infinity).frame(height: h)
                Spacer().frame(height: model.nameScoreGap)
                Text(side.scoreText).font(scoreFont)
                    .sharedScoreSize(model.scoreFontSize)
                    .foregroundStyle(Color(hex: side.mainHex))
                    .styleElementSelectable(.mainScore, slotKey: slot)
                    .lineLimit(1)
                    .padding(.horizontal, Theme.padding)
                    .padding(.vertical, -model.scoreFontSize * 0.08)
                    .frame(height: score)
            }
            .frame(width: size.width, height: size.height)
            FootballProjectionGoals(rows: state.footballGoals(left: left), space: free, unit: size.height)
                .frame(width: size.width, height: free, alignment: .top)
                .offset(y: size.height - free)
        }
    }
}
