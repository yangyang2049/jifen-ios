import SwiftUI
import ScoreCore

enum DisplayFootballMetrics {
    static let clockHeightFraction: CGFloat = 0.11
    static let topInsetFraction: CGFloat = clockHeightFraction + 0.01
}

extension ScoreboardDisplayState {
    var isFootballDisplay: Bool { gameType == "football" || gameType == "football_5v5" }
}

extension ScoreboardDisplayClock {
    /// 本场单段计时。足球正计时、五人制倒计时，补时独立于常规时间递增。
    func footballPresentation(projectedMs: Int64, countsDown: Bool) -> (stage: String, main: String, injury: String?)? {
        guard let half = footballHalf, (1...4).contains(half),
              let length = footballHalfLengthMs, length > 0 else { return nil }
        let elapsed = min(max(0, projectedMs), length)
        let extra = min(max(0, projectedMs - elapsed), max(0, footballInjuryTargetMs ?? 0))
        let stage = ["1H", "2H", "ET1", "ET2"][half - 1]
        let main = countsDown ? formatFootballCountdownTenths(remainingMilliseconds: length - elapsed)
            : Self.mmss(elapsed)
        let injury = extra > 0 ? "+" + Self.mmss(extra) : nil
        return (stage, main, injury)
    }

    fileprivate static func mmss(_ milliseconds: Int64) -> String {
        let total = max(0, milliseconds / 1_000)
        return String(format: "%02lld:%02lld", total / 60, total % 60)
    }
}

/// 足球时间条贴顶，其他项目保留浮动的累计时间。
struct ScoreboardExternalClockView: View {
    let clock: ScoreboardDisplayClock
    let fontCode: String
    let timeScale: CGFloat
    let animateIdleClock: Bool
    let footballCountsDown: Bool
    let footballUnit: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: footballCountsDown && clock.isRunning ? 0.1 : 1)) { context in
            let projectedMs = clock.projectedMilliseconds(
                atWallClockMilliseconds: Int64(context.date.timeIntervalSince1970 * 1_000)
            )
            if let unit = footballUnit {
                let football = clock.footballPresentation(projectedMs: projectedMs, countsDown: footballCountsDown)
                HStack(spacing: unit * 0.024) {
                    if let stage = football?.stage {
                        Text(stage).font(font(size: unit * 0.04))
                    }
                    Text(football?.main ?? ScoreboardDisplayClock.mmss(projectedMs))
                        .font(font(size: unit * 0.065))
                    if let injury = football?.injury {
                        Text(injury).font(font(size: unit * 0.048))
                            .foregroundStyle(Color(red: 1, green: 0xD1 / 255, blue: 0x66 / 255))
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(.white)
                .monospacedDigit()
                .padding(.horizontal, unit * 0.036)
                .frame(height: unit * DisplayFootballMetrics.clockHeightFraction)
                .background(.black.opacity(0.65), in: UnevenRoundedRectangle(
                    bottomLeadingRadius: unit * 0.028, bottomTrailingRadius: unit * 0.028
                ))
            } else {
                let shouldPulse = animateIdleClock && !reduceMotion && !clock.isRunning && projectedMs == 0
                Text(ScoreboardDisplayClock.mmss(projectedMs))
                    .font(font(size: 18 * timeScale))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .padding(.horizontal, 14 * timeScale)
                    .padding(.vertical, 6 * timeScale)
                    .background(.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 8 * timeScale))
                    .phaseAnimator(shouldPulse ? [false, true] : [false]) { content, emphasized in
                        content
                            .scaleEffect(shouldPulse ? (emphasized ? 1.03 : 0.97) : 1)
                            .opacity(shouldPulse ? (emphasized ? 1 : 0.78) : 1)
                    } animation: { _ in
                        .easeInOut(duration: 0.7)
                    }
            }
        }
    }

    private func font(size: CGFloat, weight: Font.Weight = .bold) -> Font {
        (ScoreboardFont(displayCode: fontCode) ?? .default).swiftUIFont(size: size, weight: weight)
    }
}

/// 显示端/只读端休息时间条（1:1 对齐安卓 OfficialBreakDisplayBar）：
/// 比分下方、底部居中的被动信息条，无按钮、不吃点击、不遮比分。
struct ScoreboardExternalRestBar: View {
    let rest: ScoreboardDisplayRest
    let viewport: CGSize
    let projection: ScoreboardExternalProjection
    /// 本机投屏底部浮层预留（对齐安卓 bottomOverlayInset：篮球时钟/九球追分带占位）。
    var bottomReserve: CGFloat = 0

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = Int64(context.date.timeIntervalSince1970 * 1_000)
            let clockText = restClockText(now: now)
            let scale = projection.isLocalProjection
                ? DisplayTypographyResolver.chromeScale(for: viewport).displayClamped(1, 1.5)
                : 1
            VStack(spacing: 6 * scale) {
                HStack(spacing: 10 * scale) {
                    Text(officialBreakTitle)
                        .font(.system(size: 14 * scale, weight: .medium))
                        .foregroundColor(.white.opacity(0.86))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(clockText)
                        .font(.system(size: 20 * scale, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                if let start = rest.volleyballTimeoutStart {
                    VolleyballTimeoutProgress(start: start) { fraction in
                        progressBar(fraction: fraction, scale: scale)
                    }
                    .frame(height: 2)
                } else if let fraction = progressFraction(now: now) {
                    progressBar(fraction: fraction, scale: scale)
                }
            }
            .padding(.horizontal, 12 * scale)
            .padding(.top, 6 * scale)
            .padding(.bottom, 8 * scale)
            .background(
                RoundedRectangle(cornerRadius: 12 * scale, style: .continuous)
                    .fill(Color(red: 0x0D / 255, green: 0x14 / 255, blue: 0x10 / 255).opacity(0.74))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12 * scale, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.13), lineWidth: max(1, scale))
            )
            // 按内容自适应宽度（不撑满），上限 252*scale。
            .frame(maxWidth: 252 * scale)
            .fixedSize(horizontal: true, vertical: false)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, bottomReserve + 12 * scale)
        }
        .allowsHitTesting(false)
    }

    /// 进度条（对齐安卓 OfficialBreakProgress）：2pt 高，绿色 58%，无时限不显示。
    private func progressBar(fraction: Double, scale: CGFloat) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Color.white.opacity(0.13))
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255).opacity(0.58))
                    .frame(width: max(0, proxy.size.width * CGFloat(min(max(fraction, 0), 1))))
            }
        }
        .frame(height: 2)
    }

    /// 只在“有时限”的休息显示进度条：正计时（羽毛球医疗中断）/ 时长未知返回 nil。
    private func progressFraction(now: Int64) -> Double? {
        guard rest.countUp != true, let duration = rest.durationSeconds, duration > 0 else { return nil }
        let remaining = rest.projectedRemainingSeconds(atWallClockMilliseconds: now)
        return Double(min(max(0, remaining), duration)) / Double(duration)
    }

    private var officialBreakTitle: String {
        let localizedKind: String = switch rest.kind {
        case "mid_game": NSLocalizedString("official_break_mid_game", value: "局中休息", comment: "")
        case "set_break": NSLocalizedString("official_break_set", value: "盘间休息", comment: "")
        case "changeover": NSLocalizedString("official_break_changeover", value: "换边休息", comment: "")
        case "timeout": NSLocalizedString("timeout", value: "暂停", comment: "")
        case "medical": NSLocalizedString("medical_timeout", value: "医疗暂停", comment: "")
        default: NSLocalizedString("official_break_game", value: "局间休息", comment: "")
        }
        if let subjectName = rest.subjectName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !subjectName.isEmpty {
            return "\(localizedKind) · \(subjectName)"
        }
        if let title = rest.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            return title
        }
        return localizedKind
    }

    /// 对齐安卓 formatOfficialBreakClock：向上取整的 mm:ss。
    private func officialBreakClock(_ totalSeconds: Int) -> String {
        String(format: "%02d:%02d", totalSeconds / 60, totalSeconds % 60)
    }

    /// 正计时（羽毛球医疗中断）显示已用时长；倒计时保持原 mm:ss / 准备秒数展示。
    private func restClockText(now: Int64) -> String {
        if rest.countUp == true {
            return officialBreakClock(rest.projectedElapsedSeconds(atWallClockMilliseconds: now))
        }
        let remaining = rest.projectedRemainingSeconds(atWallClockMilliseconds: now)
        return rest.phase == "preparation" ? "\(remaining)" : officialBreakClock(remaining)
    }
}
