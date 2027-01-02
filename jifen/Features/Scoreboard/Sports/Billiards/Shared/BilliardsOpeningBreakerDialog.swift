import SwiftUI

/// 台球首局开球选人 / 随机抽签弹窗（供追分九球、双打黑八及开赛设置弹窗共用）。
struct NineBallOpeningBreakerDialog: View {
    let names: [String]
    let breaker: Int
    let showTeams: Bool
    let onCancel: (() -> Void)?
    let choose: (Int) -> Void
    @State private var selected: Int
    @State private var result: Int?
    @State private var highlighted: Int?
    @State private var task: Task<Void, Never>?

    private let breakerGreen = Theme.Billiards.breaker

    init(
        names: [String],
        breaker: Int,
        showTeams: Bool = false,
        onCancel: (() -> Void)? = nil,
        choose: @escaping (Int) -> Void
    ) {
        self.names = names
        self.breaker = breaker
        self.showTeams = showTeams
        self.onCancel = onCancel
        self.choose = choose
        _selected = State(initialValue: min(max(0, breaker), max(0, names.count - 1)))
    }

    var body: some View {
        GeometryReader { proxy in
            let maxCardHeight = min(520, proxy.size.height * 0.85)
            ZStack {
                Color.black.opacity(0.55)
                    .ignoresSafeArea()
                ZStack {
                    if showTeams || result == nil {
                        choicesContent(maxListHeight: max(88, maxCardHeight - 136))
                            .opacity(result == nil ? 1 : 0)
                            .disabled(result != nil || highlighted != nil)
                            .accessibilityHidden(result != nil)
                    }
                    if let result {
                        resultContent(result).transition(.opacity)
                    }
                }
                .animation(showTeams ? .easeOut(duration: 0.12) : nil, value: result)
                .padding(names.count == 3 ? Theme.padding : Theme.Inset.block)
                .frame(maxWidth: showTeams ? 380 : 340, maxHeight: maxCardHeight)
                .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if let onCancel, result == nil, highlighted == nil {
                        ScoreboardDialogCloseButton(action: onCancel, accessibilityIdentifier: "nine_opening_breaker_close")
                            .padding(Theme.xs)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("nine_opening_breaker_dialog")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .transition(showTeams ? .opacity.combined(with: .offset(y: 16)).animation(.easeOut(duration: 0.26)) : .identity)
        .onDisappear {
            task?.cancel()
            task = nil
        }
    }

    private func choicesContent(maxListHeight: CGFloat) -> some View {
        VStack(spacing: 14) {
            Text(NSLocalizedString("nine_ball_opening_breaker_title", value: "首局谁开球？", comment: ""))
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            ViewThatFits(in: .vertical) {
                breakerChoicesList
                    .fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    breakerChoicesList
                }
                .frame(maxHeight: maxListHeight)
            }
            HStack(spacing: 8) {
                Button(action: drawBreaker) {
                    Text(NSLocalizedString("nine_ball_opening_breaker_random", value: "随机", comment: ""))
                        .font(.system(size: 15))
                        .foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color.white.opacity(0.1), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(highlighted != nil)
                .accessibilityIdentifier(showTeams ? "pair_breaker_random" : "nine_opening_breaker_random")

                Button(action: confirm) {
                    Text(NSLocalizedString("ok", value: "确定", comment: ""))
                        .font(.system(size: 15))
                        .foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(breakerGreen, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(highlighted != nil)
                .accessibilityIdentifier(showTeams ? "pair_breaker_confirm" : "nine_opening_breaker_confirm")
            }
        }
    }

    private var breakerChoicesList: some View {
        VStack(spacing: 10) {
            if showTeams {
                HStack(spacing: 8) {
                    ForEach(0..<2, id: \.self) { side in
                        Text(PairDoublesDerive.teamName(side))
                            .foregroundStyle(Color(hex: side == 0 ? "FF8989" : "79BBFF"))
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: names.count == 3 ? 1 : 2),
                spacing: 8
            ) {
                ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                    Button {
                        guard highlighted == nil else { return }
                        VibrationManager.shared.vibrateSelection()
                        selected = index
                    } label: {
                        Text(name)
                            .font(.system(size: 15))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(.horizontal, Theme.Inset.control)
                            .background(
                                highlighted == index ? breakerGreen : Color.white.opacity(0.1),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(
                                        highlighted == nil && index == selected
                                            ? Theme.Billiards.positive : Color.clear,
                                        lineWidth: 1
                                    )
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(name)
                    .accessibilityAddTraits(index == (highlighted ?? selected) ? .isSelected : [])
                    .accessibilityIdentifier(
                        showTeams
                            ? "pair_breaker_seat_\(pairOpeningBreakerSeats[index])"
                            : "nine_opening_breaker_\(index)"
                    )
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func resultContent(_ player: Int) -> some View {
        VStack(spacing: 14) {
            Text(names.indices.contains(player) ? names[player] : "")
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                Image("ic_snooker_cue")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 26, height: 26)
                Text(NSLocalizedString("nine_ball_opening_breaker_break", value: "开球", comment: ""))
                    .font(.system(size: 20, weight: .medium))
            }
            .foregroundStyle(Theme.Billiards.positive)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(showTeams ? "pair_breaker_result" : "nine_opening_breaker_result")
    }

    private func drawBreaker() {
        guard result == nil, highlighted == nil, names.count >= 2 else { return }
        VibrationManager.shared.vibrateMedium()
        let order = names.count == 4 ? [0, 1, 3, 2] : Array(names.indices)
        let winnerIndex = Int.random(in: 0..<order.count)
        let winner = order[winnerIndex]
        task?.cancel()
        task = Task { @MainActor in
            for step in 0...10 {
                guard !Task.isCancelled else { return }
                let remaining = 10 - step
                highlighted = order[(winnerIndex + order.count - remaining % order.count) % order.count]
                if remaining == 0 {
                    try? await Task.sleep(nanoseconds: 160_000_000)
                    break
                }
                try? await Task.sleep(nanoseconds: UInt64(65 + step * 10) * 1_000_000)
            }
            guard !Task.isCancelled else { return }
            result = winner
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled else { return }
            choose(winner)
        }
    }

    private func confirm() {
        guard result == nil, highlighted == nil else { return }
        VibrationManager.shared.vibrateMedium()
        let player = selected
        result = player
        task?.cancel()
        task = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled else { return }
            choose(player)
        }
    }
}

typealias BilliardsOpeningBreakerDialog = NineBallOpeningBreakerDialog
