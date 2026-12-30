import Combine
import ScoreCore
import SwiftUI

// MARK: - Pot ball picker panel (mirrors RabbitShotPanel.ets)

struct PoolRabbitShotPanel: View {
    let state: RabbitState
    @Binding var selected: [Int]
    let onCancel: () -> Void
    let onConfirm: () -> Void

    private func playable(_ ball: Int) -> Bool {
        !state.finished && PoolRabbit.ownerOf(state, ball: ball) >= 0
    }

    private func toggle(_ ball: Int) {
        guard playable(ball) else { return }
        VibrationManager.shared.vibrateLight()
        if let idx = selected.firstIndex(of: ball) {
            selected.remove(at: idx)
        } else {
            selected.append(ball)
            selected.sort()
        }
    }

    var body: some View {
        BilliardsPopupBackdrop(onTapOutside: onCancel, maxWidth: 440, scrollable: true, surfaceColor: PoolRabbitPalette.surface) {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    Text("\(PoolRabbitEventFormatter.seatName(state.names, seat: state.turn)) · \(rabbitText("rabbit_pot", "Pot"))")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(rabbitText("rabbit_pot_multi", "Multi-select"))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.72))
                    Spacer()
                    if !selected.isEmpty {
                        Button(rabbitText("rabbit_pot_clear", "Clear")) {
                            selected = []
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(PoolRabbitPalette.accent)
                        .accessibilityIdentifier("rabbit_pot_clear")
                    }
                }

                VStack(spacing: 8) {
                    ForEach(PoolRabbitPalette.keyRows, id: \.first) { row in
                        HStack(spacing: 8) {
                            ForEach(row, id: \.self) { ball in
                                let isPlayable = playable(ball)
                                let isSelected = selected.contains(ball)
                                Button { toggle(ball) } label: {
                                    ThreePoolNumberBall(value: ball, diameter: 38, prefix: "rabbit_pot_ball")
                                        .allowsHitTesting(false)
                                        .frame(width: 48, height: 48)
                                        .contentShape(Rectangle())
                                        .overlay(
                                            Circle().stroke(isSelected ? PoolRabbitPalette.accent : Color.clear, lineWidth: 3)
                                        )
                                }
                                .buttonStyle(.plain)
                                .opacity(isPlayable ? 1 : 0.2)
                                .disabled(!isPlayable)
                                .accessibilityIdentifier("rabbit_shot_ball_\(ball)")
                            }
                        }
                    }
                }
                .padding(.vertical, Theme.xs)

                Text(PoolRabbit.isRabbitStage(state)
                     ? rabbitText("rabbit_pot_note_rabbit", "Hand cleared. Potted opponent balls count as captures.")
                     : rabbitText("rabbit_pot_note_shoot", "Select all balls pocketed on this shot."))
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.66))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } actions: {
            HStack(spacing: 10) {
                Button(action: onCancel) {
                    Text(rabbitText("rabbit_cancel", "Cancel"))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Color.white.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("rabbit_pot_cancel")

                Button(action: onConfirm) {
                    Text(selected.isEmpty
                         ? rabbitText("rabbit_pot_confirm_empty", "Select balls")
                         : rabbitTextFormat("rabbit_pot_confirm", "Confirm (%d)", selected.count))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(PoolRabbitPalette.confirmGreen, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(selected.isEmpty)
                .opacity(selected.isEmpty ? 0.45 : 1)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("rabbit_confirm_pot")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rabbit_pot_panel")
    }
}

// MARK: - Foul panel (mirrors RabbitShotPanel.ets foulPanel)

struct PoolRabbitFoulPanel: View {
    let state: RabbitState
    @Binding var foulReason: RabbitFoulReason
    @Binding var foulBalls: [Int]
    @Binding var foulBallsExpanded: Bool
    let onCancel: () -> Void
    let onConfirm: () -> Void

    private let reasons: [RabbitFoulReason] = [.scratch, .noHit, .offTable, .touch]

    private func playable(_ ball: Int) -> Bool {
        !state.finished && PoolRabbit.ownerOf(state, ball: ball) >= 0
    }

    private func toggleBall(_ ball: Int) {
        guard playable(ball) else { return }
        VibrationManager.shared.vibrateLight()
        if let idx = foulBalls.firstIndex(of: ball) {
            foulBalls.remove(at: idx)
        } else {
            foulBalls.append(ball)
            foulBalls.sort()
        }
    }

    private var previewSummary: String {
        let preview = PoolRabbit.previewFoul(state)
        let shooter = PoolRabbitEventFormatter.seatName(state.names, seat: preview.shooter)
        let nextName = PoolRabbitEventFormatter.seatName(state.names, seat: preview.nextSeat)
        var parts: [String] = []
        if preview.freeBallSeat >= 0 {
            parts.append(rabbitTextFormat("rabbit_log_free_ball", "%1$@ gets ball in hand", PoolRabbitEventFormatter.seatName(state.names, seat: preview.freeBallSeat)))
        } else if preview.penaltyPoints > 0 {
            parts.append(rabbitTextFormat("rabbit_log_penalty_card", "%1$@ penalty card (-1)", shooter))
        } else if preview.penalty == .skip {
            parts.append(rabbitTextFormat("rabbit_log_penalty_skip", "%1$@ skips next turn", shooter))
        }
        if !preview.skipped.isEmpty {
            let skippedNames = preview.skipped.map { PoolRabbitEventFormatter.seatName(state.names, seat: $0) }
                .joined(separator: rabbitText("trio_name_sep", ", "))
            parts.append(rabbitTextFormat("rabbit_log_skipped", "Skipped %1$@", skippedNames))
        }
        parts.append(rabbitTextFormat("rabbit_log_switch", "%1$@ up", nextName))
        return parts.joined(separator: " · ")
    }

    var body: some View {
        BilliardsPopupBackdrop(onTapOutside: onCancel, maxWidth: 460, scrollable: true, surfaceColor: PoolRabbitPalette.surface) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(rabbitTextFormat("rabbit_foul_title", "%1$@ Foul", PoolRabbitEventFormatter.seatName(state.names, seat: state.turn)))
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                    Text(rabbitText("rabbit_foul_reason_label", "Optional reason"))
                        .font(.system(size: 12))
                        .foregroundStyle(PoolRabbitPalette.light)
                    Spacer()
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(reasons, id: \.self) { reason in
                        let selected = foulReason == reason
                        Button {
                            foulReason = selected ? .none : reason
                            VibrationManager.shared.vibrateLight()
                        } label: {
                            Text(PoolRabbitEventFormatter.foulReasonText(reason))
                                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .padding(.horizontal, Theme.sm)
                                .background(selected ? PoolRabbitPalette.selectedFoul : PoolRabbitPalette.card, in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? PoolRabbitPalette.danger : .clear, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("rabbit_foul_reason_\(reason.rawValue)")
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        foulBallsExpanded.toggle()
                        VibrationManager.shared.vibrateLight()
                    } label: {
                        HStack(spacing: 6) {
                            Text(rabbitText("rabbit_foul_balls_toggle", "Balls pocketed on foul"))
                                .font(.system(size: 13))
                                .foregroundStyle(.white)
                            if !foulBalls.isEmpty {
                                Text(rabbitTextFormat("rabbit_foul_balls_selected", "%d selected", foulBalls.count))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(PoolRabbitPalette.danger)
                            }
                            Spacer()
                            Image(systemName: foulBallsExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 11))
                                .foregroundStyle(PoolRabbitPalette.light)
                        }
                        .padding(.horizontal, Theme.spacing)
                        .frame(height: 38)
                        .background(PoolRabbitPalette.card, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("rabbit_foul_balls_toggle")

                    if !foulBalls.isEmpty {
                        Button(rabbitText("rabbit_pot_clear", "Clear")) {
                            foulBalls = []
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PoolRabbitPalette.danger)
                        .padding(.horizontal, Theme.Inset.control)
                        .frame(height: 38)
                        .background(PoolRabbitPalette.card, in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityIdentifier("rabbit_foul_balls_clear")
                    }
                }

                if foulBallsExpanded {
                    VStack(spacing: 6) {
                        ForEach(PoolRabbitPalette.keyRows, id: \.first) { row in
                            HStack(spacing: 6) {
                                ForEach(row, id: \.self) { ball in
                                    let isPlayable = playable(ball)
                                    let isSelected = foulBalls.contains(ball)
                                    Button { toggleBall(ball) } label: {
                                        ThreePoolNumberBall(value: ball, diameter: 34, prefix: "rabbit_foul_ball")
                                            .allowsHitTesting(false)
                                            .frame(width: 42, height: 42)
                                            .contentShape(Rectangle())
                                            .overlay(Circle().stroke(isSelected ? PoolRabbitPalette.danger : .clear, lineWidth: 2.5))
                                    }
                                    .buttonStyle(.plain)
                                    .opacity(isPlayable ? 1 : 0.2)
                                    .disabled(!isPlayable)
                                    .accessibilityIdentifier("rabbit_foul_ball_\(ball)")
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    Text(state.config.ownRule == .any
                         ? rabbitText("rabbit_foul_balls_hint_any", "Shooter's own balls are spotted back; opponent balls remain pocketed.")
                         : rabbitText("rabbit_foul_balls_hint_self", "All balls pocketed on a foul are spotted back."))
                        .font(.system(size: 12))
                        .foregroundStyle(PoolRabbitPalette.light)
                }

                Text(rabbitTextFormat("rabbit_foul_preview_prefix", "Effect: %1$@", previewSummary))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(PoolRabbitPalette.foulPreviewText)
                    .padding(.horizontal, Theme.spacing).padding(.vertical, Theme.Inset.control)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PoolRabbitPalette.foulPreviewBg, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityIdentifier("rabbit_foul_preview")
            }
        } actions: {
            HStack(spacing: 10) {
                Button(action: onCancel) {
                    Text(rabbitText("rabbit_cancel", "Cancel"))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color.white.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("rabbit_foul_cancel")

                Button(action: onConfirm) {
                    Text(rabbitText("rabbit_foul_confirm", "Confirm Foul"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(PoolRabbitPalette.foul, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("rabbit_confirm_foul")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rabbit_foul_panel")
    }
}

// MARK: - Private hand viewer & two-seat key reset (mirrors RabbitHandViewer.ets)

struct PoolRabbitHandViewer: View {
    @Binding var state: RabbitState
    let seat: Int
    @Binding var stage: String // "key" | "hand" | "reset"
    @Binding var keyWrongCount: Int
    @Binding var keyCooldownSec: Int
    let onStartCooldown: () -> Void
    let onApplyReset: (RabbitState) -> Void
    let onClose: () -> Void

    @State private var keyInput: [Int] = []
    @State private var keyError = false
    @State private var notice = ""
    @State private var viewSeconds = 30
    @State private var timerCancellable: AnyCancellable?

    // Two-seat reset state
    @State private var resetStep = 0 // 0 pickA, 1 keyA, 2 pickB, 3 keyB, 4 newFirst, 5 newConfirm
    @State private var resetSeatA = -1
    @State private var resetSeatB = -1
    @State private var resetKeysA: [Int] = []
    @State private var resetKeysB: [Int] = []
    @State private var resetInput: [Int] = []
    @State private var resetNewFirst: [Int] = []
    @State private var resetError = ""

    private var activeSelection: [Int] {
        stage == "reset" ? resetInput : keyInput
    }

    private var remainingCards: [Int] {
        guard state.left.indices.contains(seat) else { return [] }
        return state.left[seat].sorted()
    }

    private func approverCandidates(excluding: Int) -> [Int] {
        (0..<state.config.playerCount).filter { $0 != seat && $0 != excluding }
    }

    var body: some View {
        ZStack {
            PoolRabbitPalette.panel.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    header
                    if stage == "hand" {
                        handContent
                    } else if stage == "reset" {
                        resetContent
                    } else {
                        keyContent
                    }
                }
                .padding(Theme.Inset.block)
                .frame(maxWidth: 460)
                .frame(maxWidth: .infinity)
            }
        }
        .onDisappear { stopViewTimer() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rabbit_hand_viewer")
    }

    private var header: some View {
        HStack {
            HStack(spacing: 8) {
                Circle().fill(PoolRabbitPalette.seat(seat)).frame(width: 10, height: 10)
                Text(PoolRabbitEventFormatter.seatName(state.names, seat: seat))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
            }
            Spacer()
            Button(action: onClose) {
                Text(stage == "hand" ? rabbitText("rabbit_cover_now", "Cover") : rabbitText("close", "Close"))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, Theme.Inset.field).frame(height: 34)
                    .background(Color.white.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("rabbit_viewer_close")
        }
    }

    private var keyContent: some View {
        VStack(spacing: 14) {
            Text(rabbitText("rabbit_view_key_prompt", "Tap your 3-ball secret key in any order"))
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.76))
                .multilineTextAlignment(.center)

            if keyCooldownSec > 0 {
                Text(rabbitTextFormat("rabbit_key_cooldown", "Too many wrong attempts. Try again in %ds.", keyCooldownSec))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(PoolRabbitPalette.danger)
            } else if keyError {
                Text(rabbitText("rabbit_key_wrong", "Incorrect key. Tap a selected ball to undo."))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(PoolRabbitPalette.danger)
            } else if notice == "timeout" {
                Text(rabbitText("rabbit_view_timeout_hidden", "Cards covered after timeout. Re-enter key to view."))
                    .font(.system(size: 13))
                    .foregroundStyle(PoolRabbitPalette.notice)
            }

            keyPad(disabled: keyCooldownSec > 0) { ball in
                tapViewerKey(ball)
            }

            Button {
                stage = "reset"
                resetStep = 0
                resetSeatA = -1
                resetSeatB = -1
                resetKeysA = []
                resetKeysB = []
                resetInput = []
                resetNewFirst = []
                resetError = ""
            } label: {
                Text(rabbitText("rabbit_forgot_key", "Forgot key? Reset with 2 other players"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(PoolRabbitPalette.accent)
                    .padding(.top, Theme.xs)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("rabbit_forgot_key_btn")
        }
    }

    private var handContent: some View {
        VStack(spacing: 18) {
            Text(rabbitTextFormat("rabbit_view_countdown", "Auto-covers in %ds", viewSeconds))
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.66))

            if remainingCards.isEmpty {
                Text(rabbitText("rabbit_hand_cleared", "Your hand is cleared"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(PoolRabbitPalette.accent)
                    .padding(.vertical, Theme.lg)
            } else {
                HStack(spacing: 12) {
                    ForEach(remainingCards, id: \.self) { ball in
                        ThreePoolNumberBall(value: ball, diameter: 52, prefix: "rabbit_viewer_ball")
                    }
                }
                .padding(.vertical, Theme.padding)
            }

            Button(action: onClose) {
                Text(rabbitText("rabbit_cover_now", "Cover cards"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(PoolRabbitPalette.confirmGreen, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("rabbit_viewer_cover_btn")
        }
    }

    private var resetContent: some View {
        VStack(spacing: 14) {
            Text(resetPrompt)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)

            if !resetError.isEmpty {
                Text(resetError)
                    .font(.system(size: 13))
                    .foregroundStyle(PoolRabbitPalette.danger)
            }

            if resetStep == 0 || resetStep == 2 {
                let candidates = approverCandidates(excluding: resetStep == 2 ? resetSeatA : -1)
                VStack(spacing: 8) {
                    ForEach(candidates, id: \.self) { cand in
                        Button {
                            if resetStep == 0 {
                                resetSeatA = cand
                                resetStep = 1
                            } else {
                                resetSeatB = cand
                                resetStep = 3
                            }
                            resetInput = []
                            resetError = ""
                        } label: {
                            HStack(spacing: 8) {
                                Circle().fill(PoolRabbitPalette.seat(cand)).frame(width: 10, height: 10)
                                Text(PoolRabbitEventFormatter.seatName(state.names, seat: cand))
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(.white)
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.5))
                            }
                            .padding(.horizontal, Theme.Inset.field).frame(height: 46)
                            .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                keyPad(disabled: false) { ball in
                    tapResetBall(ball)
                }
            }

            Button(rabbitText("rabbit_cancel", "Cancel")) {
                stage = "key"
                resetInput = []
                resetError = ""
            }
            .font(.system(size: 14))
            .foregroundStyle(.white.opacity(0.7))
        }
    }

    private var resetPrompt: String {
        switch resetStep {
        case 0: return rabbitText("rabbit_reset_pick_first", "Choose the 1st player to verify")
        case 1: return rabbitTextFormat("rabbit_reset_enter_approver", "%1$@, enter your 3-ball key", PoolRabbitEventFormatter.seatName(state.names, seat: resetSeatA))
        case 2: return rabbitText("rabbit_reset_pick_second", "Choose the 2nd player to verify")
        case 3: return rabbitTextFormat("rabbit_reset_enter_approver", "%1$@, enter your 3-ball key", PoolRabbitEventFormatter.seatName(state.names, seat: resetSeatB))
        case 4: return rabbitText("rabbit_reset_enter_new", "Pick 3 balls as your new secret key")
        default: return rabbitText("rabbit_reset_confirm_new", "Re-enter the same 3 balls to confirm")
        }
    }

    private func keyPad(disabled: Bool, onTap: @escaping (Int) -> Void) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                ForEach(0..<3, id: \.self) { idx in
                    let filled = activeSelection.count > idx
                    Text(filled ? "*" : "")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 42)
                        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(filled ? PoolRabbitPalette.accent : Color.white.opacity(0.18), lineWidth: filled ? 1.5 : 1)
                        )
                }
            }
            VStack(spacing: 8) {
                ForEach(PoolRabbitPalette.keyRows, id: \.first) { row in
                    HStack(spacing: 8) {
                        ForEach(row, id: \.self) { ball in
                            let selected = activeSelection.contains(ball)
                            Button { onTap(ball) } label: {
                                ThreePoolNumberBall(value: ball, diameter: 38, prefix: "rabbit_key_ball")
                                    .allowsHitTesting(false)
                                    .frame(width: 48, height: 48)
                                    .contentShape(Rectangle())
                                    .overlay(Circle().stroke(selected ? PoolRabbitPalette.accent : .clear, lineWidth: 3))
                            }
                            .buttonStyle(.plain)
                            .disabled(disabled)
                            .opacity(disabled ? 0.45 : 1)
                            .accessibilityIdentifier("rabbit_key_ball_\(ball)")
                        }
                    }
                }
            }
        }
    }

    private func tapViewerKey(_ ball: Int) {
        guard keyCooldownSec == 0 else { return }
        if let idx = keyInput.firstIndex(of: ball) {
            keyInput.remove(at: idx)
            keyError = false
            return
        }
        guard keyInput.count < 3 else { return }
        keyInput.append(ball)
        keyError = false
        notice = ""
        guard keyInput.count == 3 else {
            VibrationManager.shared.vibrateLight()
            return
        }
        if PoolRabbit.checkKey(state, seat: seat, balls: keyInput) {
            keyWrongCount = 0
            stage = "hand"
            VibrationManager.shared.vibrateLight()
            startViewTimer()
        } else {
            keyWrongCount += 1
            if keyWrongCount >= 3 {
                keyInput = []
                keyError = false
                onStartCooldown()
            } else {
                keyError = true
            }
            VibrationManager.shared.vibrateMedium()
        }
    }

    private func tapResetBall(_ ball: Int) {
        if let idx = resetInput.firstIndex(of: ball) {
            resetInput.remove(at: idx)
            resetError = ""
            return
        }
        guard resetInput.count < 3 else { return }
        resetInput.append(ball)
        resetError = ""
        guard resetInput.count == 3 else {
            VibrationManager.shared.vibrateLight()
            return
        }
        if resetStep == 1 || resetStep == 3 {
            let approver = resetStep == 1 ? resetSeatA : resetSeatB
            guard PoolRabbit.checkKey(state, seat: approver, balls: resetInput) else {
                resetError = rabbitText("rabbit_reset_approver_wrong", "Wrong key for verifier.")
                VibrationManager.shared.vibrateMedium()
                return
            }
            if resetStep == 1 {
                resetKeysA = resetInput
                resetInput = []
                resetStep = 2
            } else {
                resetKeysB = resetInput
                resetInput = []
                resetStep = 4
            }
            VibrationManager.shared.vibrateLight()
        } else if resetStep == 4 {
            resetNewFirst = resetInput
            resetInput = []
            resetStep = 5
            VibrationManager.shared.vibrateLight()
        } else {
            guard PoolRabbit.keyCanonical(resetInput) == PoolRabbit.keyCanonical(resetNewFirst) else {
                resetNewFirst = []
                resetInput = []
                resetStep = 4
                resetError = rabbitText("rabbit_reset_new_mismatch", "Keys did not match. Try again.")
                VibrationManager.shared.vibrateMedium()
                return
            }
            if let updated = PoolRabbit.resetKeyWithTwoSeats(
                state, seat: seat, approvers: [resetSeatA, resetSeatB],
                approverKeys: [resetKeysA, resetKeysB], newBalls: resetInput
            ) {
                onApplyReset(updated)
                stage = "hand"
                resetInput = []
                resetError = ""
                VibrationManager.shared.vibrateLight()
                startViewTimer()
            } else {
                resetError = rabbitText("rabbit_reset_new_invalid", "Invalid key.")
                resetInput = []
                resetStep = 4
            }
        }
    }

    private func startViewTimer() {
        stopViewTimer()
        viewSeconds = 30
        let deadline = Date().addingTimeInterval(30)
        timerCancellable = Timer.publish(every: 0.5, on: .main, in: .common)
            .autoconnect()
            .sink { _ in
                let left = Int(ceil(deadline.timeIntervalSinceNow))
                if left <= 0 {
                    stopViewTimer()
                    if stage == "hand" {
                        stage = "key"
                        keyInput = []
                        notice = "timeout"
                    }
                } else {
                    viewSeconds = left
                }
            }
    }

    private func stopViewTimer() {
        timerCancellable?.cancel()
        timerCancellable = nil
    }
}

// MARK: - Result panel (mirrors RabbitResultPanel.ets)

struct PoolRabbitResultPanel: View {
    let state: RabbitState
    let savedEarly: Bool
    let onLog: () -> Void
    let onWithdraw: () -> Void
    let onNextRack: () -> Void
    let onRematch: () -> Void
    let onExit: () -> Void

    private var isFinal: Bool { savedEarly || PoolRabbit.matchFinished(state) }
    private var entries: [RabbitRankEntry] {
        isFinal ? PoolRabbit.cumulativeRanking(state) : PoolRabbit.currentRanking(state)
    }
    private var cumulative: [Int] { PoolRabbit.cumulativeScores(state) }
    private var nextOpenerName: String {
        PoolRabbitEventFormatter.seatName(state.names, seat: (state.opener + 1) % state.config.playerCount)
    }

    private func isTied(_ seat: Int) -> Bool {
        guard let myRank = entries.first(where: { $0.seat == seat })?.rank else { return false }
        return entries.filter { $0.rank == myRank }.count > 1
    }

    var body: some View {
        BilliardsPopupBackdrop(onTapOutside: {}, maxWidth: 520, scrollable: true, surfaceColor: PoolRabbitPalette.surface) {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    Text(isFinal
                         ? rabbitText("rabbit_result_final_title", "Match Complete")
                         : rabbitText("rabbit_result_rack_title", "Rack Complete"))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                    if state.endReason == .early {
                        Text(rabbitText("rabbit_result_early_tag", "Early"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(PoolRabbitPalette.notice)
                            .padding(.horizontal, Theme.Inset.small).padding(.vertical, Theme.Inset.tight)
                            .background(PoolRabbitPalette.notice.opacity(0.18), in: RoundedRectangle(cornerRadius: 5))
                    }
                    Spacer()
                    Text(rabbitTextFormat("rabbit_result_rack_label", "Rack %1$d/%2$d", state.rack, state.totalRacks))
                        .font(.system(size: 12))
                        .foregroundStyle(PoolRabbitPalette.light)
                }

                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Spacer()
                        if !isFinal {
                            Text(rabbitText("rabbit_result_live_score", "Rack"))
                                .font(.system(size: 12)).foregroundStyle(PoolRabbitPalette.light)
                                .frame(width: 52, alignment: .trailing)
                        }
                        Text(rabbitText("rabbit_result_total", "Total"))
                            .font(.system(size: 12)).foregroundStyle(PoolRabbitPalette.light)
                            .frame(width: 56, alignment: .trailing)
                    }
                    .padding(.horizontal, Theme.spacing).padding(.vertical, Theme.sm)
                    Divider().overlay(Color.white.opacity(0.08))

                    ForEach(Array(entries.enumerated()), id: \.element.seat) { idx, entry in
                        if idx > 0 { Divider().overlay(Color.white.opacity(0.08)) }
                        HStack(spacing: 8) {
                            Text("\(entry.rank)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 22, height: 22)
                                .background(PoolRabbitPalette.seat(entry.seat), in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(PoolRabbitEventFormatter.seatName(state.names, seat: entry.seat))
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    if isTied(entry.seat) {
                                        Text(rabbitText("rabbit_result_tied", "Tied"))
                                            .font(.system(size: 10))
                                            .foregroundStyle(PoolRabbitPalette.light)
                                            .padding(.horizontal, Theme.Inset.compact).padding(.vertical, Theme.Inset.fine)
                                            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                                    }
                                }
                                if state.config.winMode == .chase {
                                    Text(rabbitTextFormat("rabbit_result_stats", "Caught %1$d · Caught by %2$d", entry.got, entry.lost))
                                        .font(.system(size: 11))
                                        .foregroundStyle(PoolRabbitPalette.light)
                                }
                            }
                            Spacer()
                            if isFinal {
                                Text("\(entry.score)")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(entry.rank == 1 ? PoolRabbitPalette.accent : .white)
                                    .frame(width: 56, alignment: .trailing)
                            } else {
                                Text("\(entry.score)")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(entry.rank == 1 ? PoolRabbitPalette.accent : .white)
                                    .frame(width: 52, alignment: .trailing)
                                Text("\(cumulative.indices.contains(entry.seat) ? cumulative[entry.seat] : 0)")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(PoolRabbitPalette.light)
                                    .frame(width: 56, alignment: .trailing)
                            }
                        }
                        .padding(.horizontal, Theme.spacing).padding(.vertical, Theme.Inset.row)
                        .accessibilityIdentifier("rabbit_result_row_\(entry.seat)")
                    }
                }
                .background(PoolRabbitPalette.card, in: RoundedRectangle(cornerRadius: 12))
            }
        } actions: {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Button(action: onLog) {
                        Text(rabbitText("rabbit_result_record", "Shot log"))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(PoolRabbitPalette.card, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("rabbit_result_log_btn")

                    if !savedEarly {
                    Button(action: onWithdraw) {
                        Text(rabbitText("rabbit_result_withdraw", "Undo settle"))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(PoolRabbitPalette.card, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!PoolRabbit.canUndo(state))
                    .opacity(PoolRabbit.canUndo(state) ? 1 : 0.4)
                    .accessibilityIdentifier("rabbit_result_withdraw_btn")
                    }
                }

                if isFinal {
                    HStack(spacing: 8) {
                        Button(action: onRematch) {
                            Text(rabbitText("rabbit_result_rematch", "Rematch"))
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(PoolRabbitPalette.confirmGreen, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("rabbit_rematch_btn")

                        Button(action: onExit) {
                            Text(rabbitText("rabbit_result_back", "Exit"))
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(Color.white.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("rabbit_result_back_btn")
                    }
                } else {
                    Button(action: onNextRack) {
                        Text(rabbitTextFormat("rabbit_result_next", "Next rack · %1$@ breaks", nextOpenerName))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(PoolRabbitPalette.confirmGreen, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("rabbit_next_rack_btn")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rabbit_result_panel")
    }
}

// MARK: - In-game shot log panel

struct PoolRabbitLogPanel: View {
    let state: RabbitState
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(rabbitText("rotation_records", "Match records"))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(PoolRabbitPalette.card, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("rabbit_log_close")
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if state.config.winMode == .chase {
                        VStack(spacing: 6) {
                            ForEach(0..<state.config.playerCount, id: \.self) { seat in
                                HStack(spacing: 8) {
                                    Circle().fill(PoolRabbitPalette.seat(seat)).frame(width: 8, height: 8)
                                    Text(PoolRabbitEventFormatter.seatName(state.names, seat: seat))
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(.white)
                                    Spacer()
                                    Text(rabbitTextFormat("rabbit_result_stats", "Caught %1$d · Caught by %2$d", state.got[seat], state.lost[seat]))
                                        .font(.system(size: 12))
                                        .foregroundStyle(PoolRabbitPalette.light)
                                    Text("\(state.pts[seat])")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(minWidth: 30, alignment: .trailing)
                                }
                            }
                        }
                        .padding(Theme.Inset.control)
                        .background(PoolRabbitPalette.card, in: RoundedRectangle(cornerRadius: 10))
                    }

                    if state.events.isEmpty {
                        Text(rabbitText("rabbit_history_empty", "No shots recorded"))
                            .font(.system(size: 13))
                            .foregroundStyle(PoolRabbitPalette.light)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, Theme.padding)
                    } else {
                        ForEach(Array(state.events.reversed().enumerated()), id: \.element.seq) { idx, event in
                            if idx > 0 { Divider().overlay(Color.white.opacity(0.12)) }
                            let lines = PoolRabbitEventFormatter.eventLines(event, names: state.names)
                            VStack(alignment: .leading, spacing: 3) {
                                ForEach(Array(lines.enumerated()), id: \.offset) { lineIdx, line in
                                    Text(line)
                                        .font(.system(size: lineIdx == 0 ? 14 : 12, weight: lineIdx == 0 ? .medium : .regular))
                                        .foregroundStyle(lineIdx == 0 ? .white : PoolRabbitPalette.light)
                                }
                            }
                            .padding(.vertical, Theme.xs)
                        }
                    }
                }
            }
        }
        .padding(Theme.padding)
        .frame(maxWidth: 520, maxHeight: 360)
        .background(PoolRabbitPalette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, Theme.padding)
    }
}

// MARK: - Edit names popup

struct PoolRabbitEditNamesPopup: View {
    let names: [String]
    let onCancel: () -> Void
    let onSave: ([String]) -> Void

    var body: some View {
        BilliardsEditNamesPopup(
            seatCount: names.count,
            names: names,
            title: rabbitText("rotation_edit", "Edit names"),
            cancelLabel: rabbitText("cancel", "Cancel"),
            saveLabel: rabbitText("save", "Save"),
            fieldIDPrefix: "rabbit_name_field",
            cancelID: "rabbit_names_cancel",
            saveID: "rabbit_names_save",
            maxWidth: 360,
            placeholderColor: PoolRabbitPalette.light,
            seatDotColor: { PoolRabbitPalette.seat($0) },
            placeholderForSeat: { rabbitTextFormat("rabbit_player_placeholder", "Player %d", $0 + 1) },
            onCancel: onCancel,
            onSave: onSave
        )
    }
}
