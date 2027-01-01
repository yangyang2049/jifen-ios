import ScoreCore
import SwiftUI

struct VolleyballTimeoutControls: View {
    let store: RallySessionStore
    let editing: Bool
    let onInteraction: () -> Void
    @Binding var pending: TeamID?

    var body: some View {
        GeometryReader { proxy in
            let half = proxy.size.width / 2
            let edge = editing ? ScoreboardConstants.buttonPadding + ScoreboardConstants.buttonSize :
                ScoreboardConstants.buttonPadding + 2 * ScoreboardConstants.buttonSize + ScoreboardConstants.buttonSpacing
            let width = max(44, min(editing ? 172 : 98, half - edge - 4))
            let center = min(half - width / 2, max(half / 2, edge + width / 2))
            let y = proxy.size.height - (editing ? 32 : ScoreboardConstants.buttonPadding + ScoreboardConstants.buttonSize / 2)
            entry(.left, compact: half < 300)
                .frame(width: width, height: 44)
                .position(x: center, y: y)
            entry(.right, compact: half < 300)
                .frame(width: width, height: 44)
                .position(x: proxy.size.width - center, y: y)
        }
        .task(id: pending) {
            guard let requested = pending else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled, pending == requested { pending = nil }
        }
        .onDisappear { pending = nil }
    }

    private func entry(_ side: MatchSide, compact: Bool) -> some View {
        let team = store.teamID(onScreen: side)
        let remaining = store.volleyballTimeouts.remaining(team, in: store.state.currentSet)
        let tag = side == .left ? "volleyball_left_timeout" : "volleyball_right_timeout"
        let label = String.localizedStringWithFormat(NSLocalizedString("basketball_timeout_remaining", comment: ""), remaining)
        return HStack(spacing: 0) {
            if editing {
                adjustment("minus", id: tag + "_minus", enabled: remaining > 0) {
                    store.changeTimeout(.deduct, team: team)
                }
            }
            Text(pending == team ? NSLocalizedString("basketball_timeout_confirm", comment: "") : label)
                .font(.system(size: compact ? 12 : 14, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .foregroundStyle(.white.opacity(remaining > 0 ? 0.9 : 0.5))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(.white.opacity(pending == team ? 0.22 : 0), in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
                .accessibilityIdentifier(tag)
                .accessibilityAddTraits(editing ? [] : .isButton)
                .gesture(LongPressGesture().exclusively(before: TapGesture()).onEnded { result in
                    guard !editing else { return }
                    onInteraction()
                    switch result {
                    case .first:
                        pending = nil
                        store.changeTimeout(.restore, team: team)
                    case .second:
                        guard remaining > 0 else { pending = nil; return }
                        if pending == team {
                            pending = nil
                            store.changeTimeout(.start, team: team)
                        } else {
                            pending = team
                            VibrationManager.shared.vibrateLight()
                        }
                    }
                })
            if editing {
                adjustment("plus", id: tag + "_plus", enabled: remaining < VolleyballTimeouts.limit) {
                    store.changeTimeout(.restore, team: team)
                }
            }
        }
    }

    private func adjustment(_ icon: String, id: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(enabled ? 1 : 0.4))
        .disabled(!enabled)
        .accessibilityIdentifier(id)
    }
}

struct VolleyballTimeoutCard: View {
    private static let timeoutSoundGraceMilliseconds: Int64 = 2_000
    /// 前台每秒 tick 一次，到期判定最多滞后约 1 秒；超过该窗口仍未震动说明应用当时不在前台。
    private static let timeoutHapticGraceMilliseconds: Int64 = 3_000

    let store: RallySessionStore
    let event: VolleyballTimeout
    let writable: Bool
    let onTimeUp: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: OfficialBreakSession
    @State private var notifiedExpiration = false

    init(store: RallySessionStore, event: VolleyballTimeout, rest: OfficialBreakState,
         writable: Bool, onTimeUp: @escaping () -> Void) {
        self.store = store
        self.event = event
        self.writable = writable
        self.onTimeUp = onTimeUp
        _session = State(initialValue: CourtBreakRestoration.restore(rest))
    }

    var body: some View {
        OfficialBreakOverlay(
            session: $session,
            isReadOnly: !writable,
            volleyballTimeoutsLeft: store.volleyballTimeouts.remaining(event.team, in: event.setNumber),
            onComplete: { _ in store.changeTimeout(.resume, team: event.team) },
            onCancel: { store.changeTimeout(.cancel, team: event.team) }
        )
        .onChange(of: session.state?.remainingSeconds, initial: true) { _, seconds in
            guard seconds == 0, writable, !notifiedExpiration else { return }
            notifiedExpiration = true
            if let state = session.state {
                let endMilliseconds = state.startedWallClockMilliseconds + Int64(state.durationSeconds) * 1_000
                let nowMilliseconds = Int64(Date.now.timeIntervalSince1970 * 1_000)
                let elapsedMilliseconds = nowMilliseconds - endMilliseconds
                // 退后台期间计时器不刷新，回前台首次 tick 才把剩余时间归零；此时不再补强震动或提示音。
                if scenePhase == .active, elapsedMilliseconds <= Self.timeoutHapticGraceMilliseconds {
                    VibrationManager.shared.vibrateHeavy()
                }
                if scenePhase == .active, elapsedMilliseconds <= Self.timeoutSoundGraceMilliseconds {
                    SoundManager.shared.playSound("timeout")
                }
            } else if scenePhase == .active {
                VibrationManager.shared.vibrateHeavy()
            }
            onTimeUp()
        }
    }
}
