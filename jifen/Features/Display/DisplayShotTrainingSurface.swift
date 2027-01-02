import ScoreCore
import SwiftUI

/// 固定训练的上下标签等高，数字中心始终与整个色块中心重合。
struct FixedTrainingDisplayPanel: View {
    let score: String
    let label: String
    let color: Color
    let scoreFontSize: CGFloat
    let labelFontSize: CGFloat
    let chrome: CGFloat

    private var caption: some View {
        Text(label)
            .font(.system(size: labelFontSize, weight: .semibold))
            .foregroundStyle(.white.opacity(0.85))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    var body: some View {
        VStack(spacing: 8 * chrome) {
            caption.hidden().accessibilityHidden(true)
            Text(score)
                .font(.system(size: scoreFontSize, weight: .black, design: .rounded))
                .monospacedDigit()
                .sharedScoreSize(scoreFontSize)
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 12 * chrome)
            caption
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(color)
    }
}

/// 投篮训练显示端版式：复刻手机端分区，且显示端只有横屏一套版式。
/// 固定分值 = 未中在左 / 命中在右；自由模式 = 未中在上 / 命中在下，每侧从左到右 1/2/3 列，
/// 分值徽标骑在中心线上只显示数字。team_0 恒为未中、team_1 恒为命中（发布端不做屏幕侧翻转）。
struct DisplayShotTrainingSurface: View {
    let state: ScoreboardDisplayState
    let viewport: CGSize

    private var isFreeMode: Bool {
        state.sportString("trainingMode") == ShotTrainingMode.free.rawValue
    }

    /// 展示窗口可能是扩展屏（1080p）或手机横屏，统一按短边缩放浮层尺寸。
    private var chrome: CGFloat {
        DisplayTypographyResolver.chromeScale(for: viewport)
    }

    private var labelFontSize: CGFloat { (viewport.height * 0.05).displayClamped(16, 46) }
    private var badgeFontSize: CGFloat { (viewport.height * 0.045).displayClamped(16, 44) }
    private var cellFontSize: CGFloat {
        min(viewport.height * 0.24, viewport.width * 0.11).displayClamped(40, 220)
    }

    var body: some View {
        ZStack {
            if isFreeMode {
                VStack(spacing: 0) {
                    freeZone(made: false)
                    freeZone(made: true)
                }
                HStack(spacing: 0) {
                    ForEach(1...3, id: \.self) { points in
                        pointBadge(points)
                    }
                }
                .allowsHitTesting(false)
            } else {
                HStack(spacing: 0) {
                    fixedPanel(made: false)
                    fixedPanel(made: true)
                }
            }

            topBadge
        }
    }

    private func fixedPanel(made: Bool) -> some View {
        FixedTrainingDisplayPanel(
            score: state.displayScore(forVisualIndex: made ? 1 : 0),
            label: zoneName(made: made),
            color: Color(hex: ShotTrainingZonePalette.hex(made: made)),
            scoreFontSize: scoreFontSize, labelFontSize: labelFontSize, chrome: chrome
        )
    }

    private func freeZone(made: Bool) -> some View {
        ZStack {
            Color(hex: ShotTrainingZonePalette.hex(made: made))
            HStack(spacing: 0) {
                ForEach(1...3, id: \.self) { points in
                    if points > 1 {
                        Rectangle()
                            .fill(Color.white.opacity(0.18))
                            .frame(width: 1)
                    }
                    Text("\(cellCount(points: points, made: made))")
                        .font(.system(size: cellFontSize, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .sharedScoreSize(cellFontSize)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func pointBadge(_ points: Int) -> some View {
        Text("\(points)")
            .font(.system(size: badgeFontSize, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(Color(red: 0.1, green: 0.1, blue: 0.12))
            .frame(width: badgeFontSize * 2, height: badgeFontSize * 2)
            .background(Color.white.opacity(0.92), in: Circle())
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 顶部标注当前模式（分值口径），结束后追加结束标记；投篮训练没有对手方，不套胜负卡。
    @ViewBuilder
    private var topBadge: some View {
        let text: String = {
            var segments: [String] = []
            if !isFreeMode, let mode = ShotTrainingMode(rawValue: state.sportString("trainingMode") ?? "") {
                segments.append(mode.title)
            }
            if state.result?.ended == true {
                segments.append(NSLocalizedString("display_training_finished", value: "训练结束", comment: ""))
            }
            return segments.joined(separator: " · ")
        }()
        if !text.isEmpty {
            Text(text)
                .font(.system(size: labelFontSize * 0.9, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14 * chrome)
                .padding(.vertical, 7 * chrome)
                .background(.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 14 * chrome))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, 14 * chrome)
                .allowsHitTesting(false)
        }
    }

    /// 固定模式总数复用双边版主分档位（半屏宽 × 整屏高），与其它版式字号一致。
    private var scoreFontSize: CGFloat {
        DisplayTypographyResolver.twoSideTokens(
            width: viewport.width,
            height: viewport.height,
            isPhone: min(viewport.width, viewport.height) < 600
        ).score
    }

    private func zoneName(made: Bool) -> String {
        let teamID = made ? "team_1" : "team_0"
        return state.teams.first(where: { $0.id == teamID })?.name ?? ""
    }

    private func cellCount(points: Int, made: Bool) -> Int {
        let suffix = made ? "Made" : "Miss"
        let key: String
        switch points {
        case 1: key = "trainingOne\(suffix)"
        case 2: key = "trainingTwo\(suffix)"
        default: key = "trainingThree\(suffix)"
        }
        return state.sportInt(key) ?? 0
    }
}
