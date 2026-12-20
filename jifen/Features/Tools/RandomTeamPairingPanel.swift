//
//  RandomTeamPairingPanel.swift
//  jifen
//
//  Number pairing panel: two equal columns, one pair per row, capacity from the
//  measured grid area, and the hold-to-draw multi-touch behavior.
//

import SwiftUI

struct RandomTeamPairingPanel: View {
    let isPad: Bool

    @State private var mode: RandomTeamPairMode = .random
    @State private var round = RandomTeamPairRound(playerCount: RandomTeamPairing.defaultPlayers)
    @State private var capacity = 0
    @State private var hasMeasuredGrid = false
    @State private var flashColors: [Int] = []
    @State private var showResultActions = false
    @State private var drawTask: Task<Void, Never>?
    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>?

    private var contentMaxWidth: CGFloat { isPad ? 760 : 500 }

    var body: some View {
        VStack(spacing: 0) {
            modePicker
            countRow
            gridArea
        }
        .padding(.horizontal, isPad ? 24 : 16)
        .padding(.top, isPad ? 12 : 8)
        .padding(.bottom, isPad ? 16 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            if let toastMessage {
                ToastView(message: toastMessage)
                    .padding(.bottom, isPad ? 24 : 12)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: toastMessage)
        .onAppear {
            if !hasMeasuredGrid { showToast(modeHint(mode)) }
        }
        .onDisappear { cancelDraw() }
    }

    // MARK: - Mode

    private var modePicker: some View {
        Picker("", selection: $mode) {
            ForEach(RandomTeamPairMode.allCases) { item in
                Text(item.title).tag(item)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: contentMaxWidth)
        .frame(height: isPad ? 36 : 32)
        .accessibilityIdentifier("random_team_pair_mode")
        .padding(.bottom, isPad ? 12 : 8)
        .onChange(of: mode) { _, newMode in
            selectMode(newMode)
        }
    }

    // MARK: - Count / result row

    private var countRow: some View {
        ZStack {
            if round.isComplete, showResultActions {
                resultActions
            } else {
                countControls
            }
        }
        .frame(maxWidth: contentMaxWidth)
        .frame(height: 56)
    }

    private var countControls: some View {
        HStack(spacing: isPad ? 14 : 10) {
            stepButton(
                systemImage: "minus",
                label: NSLocalizedString("random_team_pairing_decrease", value: "Fewer players", comment: ""),
                identifier: "random_team_pair_count_minus",
                enabled: round.playerCount > RandomTeamPairing.minPlayers
            ) {
                changePlayerCount(-2)
            }

            Text(String.localizedStringWithFormat(
                NSLocalizedString("players_count_format", comment: ""),
                round.playerCount
            ))
            .font(.system(size: isPad ? 22 : 20, weight: .medium))
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .accessibilityIdentifier("random_team_pair_count_label")

            stepButton(
                systemImage: "plus",
                label: NSLocalizedString("random_team_pairing_increase", value: "More players", comment: ""),
                identifier: "random_team_pair_count_plus",
                enabled: true
            ) {
                changePlayerCount(2)
            }
        }
        .disabled(round.isDrawing)
        .opacity(round.isDrawing ? 0.55 : 1)
    }

    private var resultActions: some View {
        HStack(spacing: 8) {
            Button {
                reselect()
            } label: {
                Text(NSLocalizedString("random_team_reselect", value: "重选人数", comment: ""))
                    .font(.system(size: isPad ? 16 : 15, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity)
                    .frame(height: isPad ? 44 : 40)
                    .background(Theme.controlBackground)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("random_team_pair_reselect")

            Button {
                retry()
            } label: {
                Text(NSLocalizedString("try_again", comment: ""))
                    .font(.system(size: isPad ? 16 : 15, weight: .medium))
                    .foregroundStyle(Theme.textOnPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity)
                    .frame(height: isPad ? 44 : 40)
                    .background(Theme.primary)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("random_team_pair_again")
        }
    }

    private func stepButton(
        systemImage: String,
        label: String,
        identifier: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(enabled ? Theme.accentForeground : Theme.textTertiary)
                .frame(width: 44, height: 44)
                .background(Theme.controlBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Theme.divider, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Grid

    private var gridArea: some View {
        GeometryReader { geometry in
            // Rendering capacity always comes from the current measured height, so a
            // shrink never draws one extra row from a stale cached capacity.
            let frameCapacity = RandomTeamPairing.capacityPlayers(
                availableHeight: geometry.size.height,
                rowGap: RandomTeamPairing.rowGap,
                minRowHeight: RandomTeamPairing.minRowHeight
            )
            let layout = gridLayout(in: geometry.size, frameCapacity: frameCapacity)
            ZStack(alignment: .top) {
                if layout.rows > 0 {
                    gridContent(layout: layout)
                        // Match the physical left/right columns used by the touch layer in every locale.
                        .environment(\.layoutDirection, .leftToRight)
                        .overlay {
                            if !round.isDrawing, !round.isComplete {
                                RandomTeamMultiTouchLayer(
                                    playerCount: layout.rows * 2,
                                    gap: layout.gap,
                                    cellLayout: layout,
                                    onCellPressed: { index in pressCell(index, mode: mode) },
                                    onCellReleased: { index in releaseCell(index, mode: mode) }
                                )
                                .frame(width: layout.contentWidth, height: layout.contentHeight)
                            }
                        }
                        .frame(width: layout.contentWidth, height: layout.contentHeight)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            updateCapacity(forGridHeight: height)
        }
    }

    private func gridLayout(in size: CGSize, frameCapacity: Int) -> RandomTeamPairGridLayout {
        let contentWidth = min(size.width, contentMaxWidth)
        let visibleRows = max(0, min(round.rowCount, frameCapacity / 2))
        let rowHeight = RandomTeamPairing.rowHeight(
            availableHeight: size.height,
            rowCount: visibleRows,
            rowGap: RandomTeamPairing.rowGap,
            minRowHeight: RandomTeamPairing.minRowHeight,
            maxRowHeight: RandomTeamPairing.maxRowHeight
        )
        return RandomTeamPairGridLayout(
            rows: visibleRows,
            gap: RandomTeamPairing.rowGap,
            rowHeight: rowHeight,
            contentWidth: contentWidth
        )
    }

    private func gridContent(layout: RandomTeamPairGridLayout) -> some View {
        let cellWidth = max(0, (layout.contentWidth - layout.gap) / 2)
        let numberFontSize = min(52, max(18, layout.rowHeight * (isPad ? 0.44 : 0.40)))

        return VStack(spacing: layout.gap) {
            ForEach(0..<layout.rows, id: \.self) { rowIndex in
                HStack(spacing: layout.gap) {
                    pairingCell(
                        index: rowIndex * 2,
                        rowIndex: rowIndex,
                        cellWidth: cellWidth,
                        cellHeight: layout.rowHeight,
                        numberFontSize: numberFontSize
                    )
                    pairingCell(
                        index: rowIndex * 2 + 1,
                        rowIndex: rowIndex,
                        cellWidth: cellWidth,
                        cellHeight: layout.rowHeight,
                        numberFontSize: numberFontSize
                    )
                }
            }
        }
    }

    private func pairingCell(
        index: Int,
        rowIndex: Int,
        cellWidth: CGFloat,
        cellHeight: CGFloat,
        numberFontSize: CGFloat
    ) -> some View {
        let number = round.numbers.indices.contains(index) ? round.numbers[index]
            : RandomTeamPairing.initialNumber(at: index, rows: round.rowCount)
        let background = cellBackground(index: index, rowIndex: rowIndex)
        let isColored = round.isComplete || (round.isDrawing && flashColors.indices.contains(index)) || round.pickedCells.contains(index)
        let ink = isColored ? Theme.contrastingText(on: background) : Theme.helperText
        let cornerRadius: CGFloat = isPad ? 20 : 14

        return ZStack(alignment: .bottomTrailing) {
            Text("\(number)")
                .font(.system(size: numberFontSize, weight: .bold))
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if round.isComplete {
                Text(randomTeamGroupLabel(rowIndex))
                    .font(.system(size: isPad ? 20 : 14, weight: .bold))
                    .foregroundStyle(ink)
                    .padding(.trailing, Theme.sm)
                    .padding(.bottom, Theme.xs)
            }
        }
        .frame(width: cellWidth, height: cellHeight)
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(isColored ? Color.clear : Theme.divider, lineWidth: 1)
        }
        .animation(.easeInOut(duration: 0.08), value: background)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(number)")
        .accessibilityIdentifier("random_team_pair_cell_\(index)")
    }

    private func cellBackground(index: Int, rowIndex: Int) -> Color {
        if round.isComplete {
            return RandomTeamPalette.pairColor(rowIndex: rowIndex)
        }
        if round.isDrawing, flashColors.indices.contains(index) {
            return RandomTeamPalette.animationColors[flashColors[index] % RandomTeamPalette.animationColors.count]
        }
        if round.pickedCells.contains(index) {
            return Theme.primary
        }
        return Theme.appCardBackground
    }

    // MARK: - State changes

    private func updateCapacity(forGridHeight height: CGFloat) {
        // Before the first real measurement a zero-height transition frame must not
        // decide anything; afterwards a genuine zero (a fully collapsed window) is
        // authoritative, so capacity and the drawn rows drop to zero with it.
        guard height > 0 || hasMeasuredGrid else { return }
        let measured = RandomTeamPairing.capacityPlayers(
            availableHeight: height,
            rowGap: RandomTeamPairing.rowGap,
            minRowHeight: RandomTeamPairing.minRowHeight
        )
        guard measured != capacity || !hasMeasuredGrid else { return }
        capacity = measured

        guard hasMeasuredGrid else {
            // First non-zero measurement decides the opening count without a limit toast.
            hasMeasuredGrid = true
            round = RandomTeamPairRound.new(playerCount: RandomTeamPairing.initialPlayerCount(capacity: measured))
            return
        }
        // A shrink/fold/resize recalculates and never renders more rows than fit; an
        // obsolete drawing or result is discarded either way.
        cancelDraw()
        flashColors = []
        showResultActions = false
        guard measured > 0 else {
            // Two whole rows no longer fit: no playable cells and no drawing, but keep
            // the chosen count so restoring the window brings the same round back.
            round = RandomTeamPairRound.new(playerCount: round.playerCount)
            return
        }
        guard round.playerCount >= RandomTeamPairing.minPlayers else {
            // Growing back past two whole rows restores a valid, playable count.
            round = RandomTeamPairRound.new(playerCount: RandomTeamPairing.initialPlayerCount(capacity: measured))
            return
        }
        let target = RandomTeamPairing.visiblePlayers(round.playerCount, capacity: measured)
        guard target != round.playerCount else {
            round = RandomTeamPairRound.new(playerCount: round.playerCount)
            return
        }
        round = RandomTeamPairRound.new(playerCount: target)
        showToast(String.localizedStringWithFormat(
            NSLocalizedString("random_team_pairing_limit", value: "This screen fits %d players", comment: ""),
            measured
        ))
    }

    private func selectMode(_ newMode: RandomTeamPairMode) {
        cancelDraw()
        round = RandomTeamPairRound.new(playerCount: round.playerCount)
        flashColors = []
        showResultActions = false
        showToast(modeHint(newMode))
    }

    /// Native transient prompt that replaces Android's instructional entry toast.
    private func modeHint(_ target: RandomTeamPairMode) -> String {
        switch target {
        case .random:
            NSLocalizedString("random_team_pairing_hint_random", value: "Hold all numbers at the same time to draw pairs", comment: "")
        case .fixedLeft:
            NSLocalizedString("random_team_pairing_hint_fixed", value: "Hold every number on the right. The left side is optional.", comment: "")
        }
    }

    private func changePlayerCount(_ delta: Int) {
        guard !round.isDrawing else { return }
        let target = RandomTeamPairing.stepPlayerCount(round.playerCount, delta: delta, capacity: capacity)
        guard target != round.playerCount else {
            if delta > 0 {
                // At capacity the plus button still responds, but the round is untouched.
                showToast(String.localizedStringWithFormat(
                    NSLocalizedString("random_team_pairing_limit", value: "This screen fits %d players", comment: ""),
                    capacity
                ))
            }
            return
        }
        cancelDraw()
        round = RandomTeamPairRound.new(playerCount: target)
        flashColors = []
        showResultActions = false
        AppAnalytics.track(.toolAction, parameters: [
            .itemID: .string("random_team"),
            .actionName: .string("pairing_select_players"),
            .participantCount: .int(target),
            .teamCount: .int(0),
            .settingName: .string("player_count"),
            .settingValue: .int(target)
        ])
    }

    private func pressCell(_ index: Int, mode: RandomTeamPairMode) {
        let next = round.pressCell(index, mode: mode)
        guard next != round else { return }
        round = next
        if next.isDrawing {
            VibrationManager.shared.vibrateMedium()
            startDraw()
        } else {
            VibrationManager.shared.vibrateLight()
        }
    }

    private func releaseCell(_ index: Int, mode: RandomTeamPairMode) {
        let next = round.releaseCell(index, mode: mode)
        guard next != round else { return }
        round = next
    }

    private func startDraw() {
        drawTask?.cancel()
        let drawing = round
        guard drawing.isDrawing else { return }
        let drawingMode = mode
        showResultActions = false
        drawTask = Task { @MainActor in
            for _ in 0..<16 {
                guard !Task.isCancelled else { return }
                flashColors = (0..<drawing.playerCount).map { _ in Int.random(in: 0..<RandomTeamPalette.animationColors.count) }
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard !Task.isCancelled else { return }
            // A resize or mode switch during the animation cancels this obsolete draw.
            guard round.isDrawing, round.playerCount == drawing.playerCount, mode == drawingMode else { return }
            round = round.finishDraw(drawingMode)
            flashColors = []
            VibrationManager.shared.vibrateHeavy()
            showResultActions = true
            showToast(NSLocalizedString("random_team_pairing_complete", value: "Pairs drawn", comment: ""))
            AppAnalytics.track(.toolAction, parameters: [
                .itemID: .string("random_team"),
                .actionName: .string("pairing_complete"),
                .participantCount: .int(drawing.playerCount),
                .settingValue: .string(drawingMode.analyticsValue),
                .result: .string(AnalyticsResult.success.rawValue)
            ])
        }
    }

    private func cancelDraw() {
        drawTask?.cancel()
        drawTask = nil
    }

    private func retry() {
        // Retry keeps mode and count and starts the same animation and haptics immediately.
        guard round.isComplete else { return }
        round = RandomTeamPairRound(playerCount: round.playerCount, phase: .drawing)
        flashColors = []
        showResultActions = false
        VibrationManager.shared.vibrateMedium()
        startDraw()
    }

    private func reselect() {
        // Reselect clears the result, keeps count and mode, and allows +/- again.
        cancelDraw()
        flashColors = []
        showResultActions = false
        round = RandomTeamPairRound.new(playerCount: round.playerCount)
        AppAnalytics.track(.toolAction, parameters: [
            .itemID: .string("random_team"),
            .actionName: .string("pairing_reselect"),
            .participantCount: .int(round.playerCount),
            .settingValue: .string(mode.analyticsValue)
        ])
    }

    private func showToast(_ message: String) {
        toastMessage = message
        toastTask?.cancel()
        toastTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2000))
            guard !Task.isCancelled else { return }
            toastMessage = nil
        }
    }
}

#Preview {
    NavigationStack { RandomTeamPairingPanel(isPad: false) }
}
