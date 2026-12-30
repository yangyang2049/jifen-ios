import Combine
import ScoreCore
import SwiftUI

enum OfficialBreakOverlayPresentation {
    static func title(for state: OfficialBreakState) -> String {
        if state.phase == .preparation {
            return NSLocalizedString("official_break_prepare", value: "准备", comment: "")
        }
        let localizedKind: String = switch state.kind {
        case .midGame:
            NSLocalizedString("official_break_mid_game", value: "局中休息", comment: "")
        case .gameBreak:
            NSLocalizedString("official_break_game", value: "局间休息", comment: "")
        case .setBreak:
            NSLocalizedString("official_break_set", value: "盘间休息", comment: "")
        case .changeover:
            NSLocalizedString("official_break_changeover", value: "换边休息", comment: "")
        case .timeout:
            NSLocalizedString("timeout", value: "暂停", comment: "")
        case .medical:
            NSLocalizedString("medical_timeout", value: "医疗暂停", comment: "")
        }
        if let subjectName = state.subjectName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !subjectName.isEmpty {
            return "\(localizedKind) · \(subjectName)"
        }
        if let title = state.title, !title.isEmpty {
            return title
        }
        return localizedKind
    }

    static func showsUndo(for state: OfficialBreakState) -> Bool {
        // 对齐安卓：医疗中断（正计时）期间工具栏撤销不可用，胶囊上也不提供撤销。
        !state.countUp
    }

    /// 计时文案（对齐安卓 OfficialBreakCard.clockText）：准备阶段显示准备秒数，
    /// 正计时显示已用时长，其余为 mm:ss 剩余时间。
    static func clockText(for state: OfficialBreakState) -> String {
        if state.countUp {
            return String(format: "%02d:%02d", state.elapsedSeconds / 60, state.elapsedSeconds % 60)
        }
        if state.phase == .preparation {
            return "\(state.remainingSeconds)"
        }
        return String(format: "%02d:%02d", state.remainingSeconds / 60, state.remainingSeconds % 60)
    }

    /// 进度条比例（对齐安卓 OfficialBreakProgress）：只有“有时限”的休息返回 0...1，
    /// 正计时（羽毛球医疗中断）/ 时长为 0 时返回 nil，不绘制进度条。
    static func progressFraction(for state: OfficialBreakState) -> Double? {
        guard !state.countUp, state.durationSeconds > 0 else { return nil }
        let remaining = min(max(0, state.remainingSeconds), state.durationSeconds)
        return Double(remaining) / Double(state.durationSeconds)
    }
}

/// Only the thin line redraws at animation frequency. The clock and room stream stay independent.
struct VolleyballTimeoutProgress<Line: View>: View {
    let start: Int64
    let line: (Double) -> Line

    var body: some View {
        let duration = Double(VolleyballTimeouts.duration)
        let end = Double(start) / 1_000 + duration
        TimelineView(.animation(paused: Date.now.timeIntervalSince1970 >= end)) { context in
            line(min(1, max(0, (end - context.date.timeIntervalSince1970) / duration)))
        }
    }
}

struct OfficialBreakOverlay: View {
    @Binding var session: OfficialBreakSession
    var isReadOnly: Bool = false
    var volleyballTimeoutsLeft: Int? = nil
    var onComplete: (OfficialBreakAfterAction) -> Void
    var onCancel: () -> Void = {}
    var onVoiceCue: (OfficialBreakCue) -> Void = { _ in }
    @State private var tick = Date()
    @State private var completionDelivered = false
    @State private var emittedVoiceCues: Set<OfficialBreakCue> = []

    var body: some View {
        ZStack {
            if let state = session.state {
                // 1:1 对齐安卓 OfficialBreakCard：黑色 12% 遮罩继续吞掉下方计分点击，
                // 内容严格居中；深色圆角卡 + 绿色倒计时。
                ZStack {
                    Color.black.opacity(0.12).ignoresSafeArea()
                        .transition(.opacity)
                    officialBreakCard(state)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
                .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { now in
                tick = now
                let previousRemaining = Int64((session.state?.remainingSeconds ?? 0) * 1_000)
                let completed = session.tick(nowMilliseconds: Int64(now.timeIntervalSince1970 * 1_000))
                if let current = session.state {
                    let currentRemaining = Int64(current.remainingSeconds * 1_000)
                    officialBreakCuesCrossed(
                        sport: current.sport,
                        previousRemainingMilliseconds: previousRemaining,
                        currentRemainingMilliseconds: currentRemaining
                    ).forEach(deliverVoiceCue)
                }
                if completed, !isReadOnly {
                    deliverVoiceCue(.complete)
                    completeOnce(state.afterAction)
                }
            }
            .onChange(of: state.startedWallClockMilliseconds) { _, _ in
                completionDelivered = false
                emittedVoiceCues = []
            }
        }
        }
        .animation(.easeInOut(duration: 0.2), value: session.state != nil)
    }

    private func officialBreakCard(_ state: OfficialBreakState) -> some View {
        // 1:1 对齐安卓 OfficialBreakCard：宽 ≤280 的深色圆角卡，标题/申请方两级、
        // 大号计时 + 时限进度条，继续（实心绿）/撤销（描边）按钮。
        let title = OfficialBreakOverlayPresentation.title(for: state)
        let titleLines: [String]
        if let remaining = volleyballTimeoutsLeft, state.isVolleyballTimeout {
            titleLines = [
                String.localizedStringWithFormat(NSLocalizedString("record_tt_timeout", comment: ""), state.subjectName ?? ""),
                String.localizedStringWithFormat(NSLocalizedString("volleyball_timeout_remaining", comment: ""), remaining)
            ]
        } else {
            titleLines = title.components(separatedBy: " · ")
        }
        let isPreparing = state.phase == .preparation
        let timerColor = isPreparing
            ? Color.white
            : Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255)
        return VStack(spacing: 8) {
            VStack(spacing: 2) {
                Text(titleLines[0])
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                if titleLines.count > 1 {
                    Text(titleLines.dropFirst().joined(separator: " · "))
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.76))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
            }
            // 准备阶段显示准备秒数（白色）；正计时（医疗中断）从 00:00 起显示已用时长；
            // 其余倒计时显示剩余 mm:ss。超宽时按卡片宽度等比缩放。
            Text(OfficialBreakOverlayPresentation.clockText(for: state))
                .font(.system(size: 50, weight: .bold))
                .monospacedDigit()
                .foregroundColor(timerColor)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity)
            if state.isVolleyballTimeout {
                VolleyballTimeoutProgress(start: state.startedWallClockMilliseconds) { fraction in
                    officialBreakProgressBar(fraction: fraction, color: timerColor.opacity(0.85))
                }
                .frame(height: 2)
                .padding(.bottom, isReadOnly ? 0 : Theme.xs)
            } else if let fraction = OfficialBreakOverlayPresentation.progressFraction(for: state) {
                officialBreakProgressBar(fraction: fraction, color: timerColor.opacity(0.85))
                    .padding(.bottom, isReadOnly ? 0 : Theme.xs)
            }
            if !isReadOnly {
                officialBreakActions(state)
            }
        }
        .padding(.horizontal, Theme.padding)
        .padding(.vertical, Theme.spacing)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(red: 0x15 / 255, green: 0x1D / 255, blue: 0x18 / 255).opacity(0.95))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.35), radius: 5, x: 0, y: 2)
        .frame(maxWidth: 280)
        .padding(.horizontal, Theme.padding)
        .accessibilityIdentifier("official_break_card")
    }

    /// 进度条（对齐安卓 OfficialBreakProgress）：2pt 轨道白 13%，按剩余比例填充。
    private func officialBreakProgressBar(fraction: Double, color: Color) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Color.white.opacity(0.13))
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(color)
                    .frame(width: max(0, proxy.size.width * CGFloat(min(max(fraction, 0), 1))))
            }
        }
        .frame(height: 2)
    }

    /// 按钮行（对齐安卓 weight 1.6 : 1）：继续实心绿 #2E7D32，撤销描边透明底。
    private func officialBreakActions(_ state: OfficialBreakState) -> some View {
        let showsUndo = OfficialBreakOverlayPresentation.showsUndo(for: state)
        let gap: CGFloat = 8
        let undoWeight: CGFloat = 1
        let continueWeight: CGFloat = 1.6
        let totalWeight = showsUndo ? undoWeight + continueWeight : continueWeight
        return GeometryReader { proxy in
            let available = max(0, proxy.size.width - (showsUndo ? gap : 0))
            HStack(spacing: gap) {
                if showsUndo {
                    Button {
                        if state.isVolleyballTimeout {
                            onCancel()
                        } else if session.undo(), session.state == nil {
                            onCancel()
                        }
                    } label: {
                        Text(NSLocalizedString("undo", value: "撤销", comment: ""))
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(.white)
                            .frame(width: available * undoWeight / totalWeight, height: 44)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.23), lineWidth: 1)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("official_break_undo")
                }
                Button {
                    let action = state.afterAction
                    VibrationManager.shared.vibrateMedium()
                    if state.isVolleyballTimeout {
                        onComplete(action)
                        return
                    }
                    deliverVoiceCue(.earlyResume)
                    session.skip()
                    completeOnce(action)
                } label: {
                    Text(NSLocalizedString("official_break_continue", value: "继续", comment: ""))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: available * continueWeight / totalWeight, height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color(red: 0x2E / 255, green: 0x7D / 255, blue: 0x32 / 255))
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("official_break_continue")
            }
        }
        .frame(height: 44)
    }

    private func completeOnce(_ action: OfficialBreakAfterAction) {
        guard !completionDelivered else { return }
        completionDelivered = true
        onComplete(action)
    }

    private func deliverVoiceCue(_ cue: OfficialBreakCue) {
        guard emittedVoiceCues.insert(cue).inserted else { return }
        onVoiceCue(cue)
    }
}
