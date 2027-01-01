import SwiftUI
import UIKit

enum RandomTeamAssignment {
    static func teamCountOptions(for playerCount: Int) -> [Int] {
        switch playerCount {
        case 6: return [2, 3]
        case 8: return [2, 4]
        case 9: return [3, 2]
        case 10: return [2, 3]
        default: return [2]
        }
    }

    static func splitLabel(playerCount: Int, teamCount: Int) -> String {
        balancedTeamSizes(playerCount: playerCount, teamCount: teamCount)
            .map(String.init)
            .joined(separator: "+")
    }

    static func balancedTeamSizes(playerCount: Int, teamCount: Int) -> [Int] {
        guard playerCount > 0, teamCount > 0 else { return [] }
        let base = playerCount / teamCount
        let remainder = playerCount % teamCount
        return (0..<teamCount).map { base + ($0 < remainder ? 1 : 0) }
    }

    static func makeAssignments(playerCount: Int, teamCount: Int) -> [Int] {
        var pool: [Int] = []
        for (team, size) in balancedTeamSizes(playerCount: playerCount, teamCount: teamCount).enumerated() {
            pool.append(contentsOf: Array(repeating: team, count: size))
        }
        pool.shuffle()
        return pool
    }
}

struct RandomTeamView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var activeTab: RandomTeamTab = .grouping
    @State private var playerCount = 0
    @State private var teamCount = 2
    @State private var touchedIndices: Set<Int> = []
    @State private var assignments: [Int?] = []
    @State private var flashColors: [Int] = []
    @State private var isAnimating = false
    @State private var showTeamPicker = false
    @State private var pendingPlayerCount = 0
    @State private var animationTask: Task<Void, Never>?

    private let resultColors: [Color] = [
        Color(red: 0.90, green: 0.22, blue: 0.21),
        Color(red: 0.12, green: 0.53, blue: 0.90),
        Color(red: 0.30, green: 0.69, blue: 0.31),
        Color(red: 0.98, green: 0.66, blue: 0.15)
    ]
    private let animationColors: [Color] = [
        Color(hex: "475569"), Color(hex: "4CAF50"), Color(hex: "06B6D4"),
        Color(hex: "10B981"), Color(hex: "8B5CF6"), Color(hex: "EC4899")
    ]

    private var isComplete: Bool {
        !assignments.isEmpty && assignments.allSatisfy { $0 != nil }
    }

    var body: some View {
        GeometryReader { proxy in
            let isPad = Theme.usesPadLayout
            ZStack {
                Theme.backgroundColor.ignoresSafeArea()
                switch activeTab {
                case .grouping:
                    if playerCount == 0 {
                        playerSelection(isPad: isPad)
                    } else {
                        groupingContent(size: proxy.size, isPad: isPad)
                    }
                case .pairing:
                    RandomTeamPairingPanel(isPad: isPad)
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                tabSelector()
            }
        }
        .onDisappear {
            animationTask?.cancel()
            animationTask = nil
        }
    }

    /// 导航栏标题位上的分组 / 配对切换。
    /// 原生分段控件放到 iOS 26 工具栏里会被压成几乎贴字的小玻璃胶囊，中文字没有
    /// 左右留白，长语种标签还会被截断。这里改为自绘的等宽胶囊轨道：先按最宽的标签
    /// 测量总宽，每段至少留 10pt 左右内边距；超过导航栏可容纳宽度（248pt）时收紧
    /// 并允许文字缩小，避免溢出或贴边。
    private func tabSelector() -> some View {
        let tabs = RandomTeamTab.allCases
        let totalWidth = tabSelectorWidth(for: tabs)
        let spacing: CGFloat = 2
        let inset: CGFloat = Theme.Inset.tight
        let segmentWidth = (totalWidth - inset * 2 - spacing * CGFloat(max(tabs.count - 1, 0))) / CGFloat(max(tabs.count, 1))

        return HStack(spacing: spacing) {
            ForEach(tabs) { tab in
                let selected = tab == activeTab
                Button {
                    activeTab = tab
                } label: {
                    Text(tab.title)
                        .font(.system(size: 15, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Theme.textOnPrimary : Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .padding(.horizontal, Theme.Inset.control)
                        .frame(width: segmentWidth, height: 32)
                        .background {
                            if selected {
                                Capsule(style: .continuous).fill(Theme.primary)
                            }
                        }
                        .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("random_team_tab_\(tab.rawValue)")
            }
        }
        .padding(inset)
        .background(Capsule(style: .continuous).fill(Theme.controlBackground))
        .animation(.easeInOut(duration: 0.18), value: activeTab)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("random_team_tab_picker")
    }

    /// 以最宽标签文字测量等宽胶囊的总宽：每段文字 + 左右各 10pt 内边距，
    /// 再加轨道 6pt 与段间距 2pt，限制在 152...248pt 内。
    private func tabSelectorWidth(for tabs: [RandomTeamTab]) -> CGFloat {
        guard !tabs.isEmpty else { return 152 }
        let font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        let widest = tabs
            .map { ($0.title as NSString).size(withAttributes: [.font: font]).width }
            .max() ?? 0
        let count = CGFloat(tabs.count)
        let ideal = ceil(widest + 20) * count + 6 + 2 * (count - 1)
        return min(max(ideal, 152), 248)
    }

    private func playerSelection(isPad: Bool) -> some View {
        VStack(spacing: isPad ? 20 : 14) {
            ForEach(Array([[4, 5], [6, 7], [8, 9], [10]].enumerated()), id: \.offset) { _, row in
                HStack(spacing: isPad ? 20 : 14) {
                    ForEach(row, id: \.self) { count in
                        playerCountButton(count, isPad: isPad)
                    }
                    if row.count == 1 {
                        Color.clear.frame(maxWidth: .infinity).frame(height: isPad ? 64 : 56)
                    }
                }
            }
        }
        .frame(maxWidth: isPad ? 520 : 380)
        .padding(.horizontal, Theme.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func playerCountButton(_ count: Int, isPad: Bool) -> some View {
        Button {
            selectPlayerCount(count)
        } label: {
            Text(String.localizedStringWithFormat(NSLocalizedString("players_count_format", comment: ""), count))
                .font(.system(size: isPad ? 21 : 18, weight: .medium))
                .foregroundStyle(Theme.textOnPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: isPad ? 64 : 56)
                .background(Theme.primary)
                .clipShape(RoundedRectangle(cornerRadius: isPad ? 14 : 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("random_team_players_\(count)")
        .confirmationDialog(
            NSLocalizedString("random_team_select_team_count", value: "选择分组数量", comment: ""),
            isPresented: teamPickerBinding(for: count),
            titleVisibility: .visible
        ) {
            ForEach(RandomTeamAssignment.teamCountOptions(for: count), id: \.self) { option in
                Button(teamOptionLabel(players: count, teams: option)) {
                    beginSetup(players: count, teams: option)
                }
            }
            Button(NSLocalizedString("cancel", comment: ""), role: .cancel) {}
        }
    }

    private func teamPickerBinding(for count: Int) -> Binding<Bool> {
        Binding(
            get: { showTeamPicker && pendingPlayerCount == count },
            set: { presented in
                showTeamPicker = presented
                if presented {
                    pendingPlayerCount = count
                }
            }
        )
    }

    private func groupingContent(size: CGSize, isPad: Bool) -> some View {
        let secondaryTitle = NSLocalizedString("random_team_reselect", value: "重选人数", comment: "")
        let primaryTitle = isComplete
            ? NSLocalizedString("try_again", comment: "")
            : NSLocalizedString("simulate", comment: "")

        return groupingLayout(
            size: size,
            isPad: isPad,
            secondaryTitle: secondaryTitle,
            primaryTitle: primaryTitle
        )
    }

    private func groupingLayout(
        size: CGSize,
        isPad: Bool,
        secondaryTitle: String,
        primaryTitle: String
    ) -> some View {
        VStack(spacing: isPad ? 22 : 14) {
            HStack(spacing: 10) {
                actionButton(
                    secondaryTitle,
                    primary: false,
                    enabled: !isAnimating,
                    action: resetSelection
                )
                actionButton(
                    primaryTitle,
                    primary: isComplete,
                    enabled: !isAnimating,
                    action: performPrimaryAction
                )
            }
            .frame(maxWidth: isPad ? 860 : 560)

            Text(statusText)
                .font(.system(size: isPad ? 20 : 17, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(minHeight: 26)

            randomGrid(size: size, isPad: isPad)
        }
        .padding(.horizontal, isPad ? 48 : 16)
        .padding(.top, isPad ? 18 : 10)
        .padding(.bottom, isPad ? 40 : 20)
        .accessibilityIdentifier("random_team_multitouch_surface")
    }

    private func performPrimaryAction() {
        if isComplete {
            startAnimation()
        } else {
            simulate()
        }
    }

    private func actionButton(_ title: String, primary: Bool, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: primary ? .semibold : .regular))
                .foregroundStyle(primary ? Theme.textOnPrimary : Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(primary ? Theme.primary : Theme.controlBackground)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.55)
    }

    private func randomGrid(size: CGSize, isPad: Bool) -> some View {
        let gap: CGFloat = isPad ? 24 : 16
        let rows = max(1, Int(ceil(Double(playerCount) / 2.0)))
        let maxWidth: CGFloat = isPad ? 900 : 500
        let maxHeight: CGFloat = isPad ? 600 : 520

        return GeometryReader { geometry in
            let availableWidth = min(geometry.size.width, maxWidth)
            let availableHeight = min(geometry.size.height, maxHeight)
            let rowHeight = max(isPad ? 104 : 68, min(isPad ? 180 : 132, (availableHeight - gap * CGFloat(rows - 1)) / CGFloat(rows)))
            let gridHeight = rowHeight * CGFloat(rows) + gap * CGFloat(rows - 1)

            ZStack {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: gap), GridItem(.flexible())], spacing: gap) {
                    ForEach(0..<playerCount, id: \.self) { index in
                        playerCard(index: index, isPad: isPad)
                            .frame(height: rowHeight)
                    }
                }
                .frame(width: availableWidth, height: gridHeight)

                if !isAnimating && !isComplete {
                    RandomTeamMultiTouchLayer(
                        playerCount: playerCount,
                        gap: gap,
                        onActiveIndicesChanged: handleActiveTouches
                    )
                    .frame(width: availableWidth, height: gridHeight)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func playerCard(index: Int, isPad: Bool) -> some View {
        let team = assignments.indices.contains(index) ? assignments[index] : nil
        let background: Color = {
            if let team { return resultColors[team % resultColors.count] }
            if isAnimating, flashColors.indices.contains(index) { return animationColors[flashColors[index] % animationColors.count] }
            if touchedIndices.contains(index) { return Theme.primary }
            return Theme.appCardBackground
        }()

        let isColored = team != nil || (isAnimating && flashColors.indices.contains(index)) || touchedIndices.contains(index)
        let ink = isColored ? Theme.contrastingText(on: background) : Theme.helperText
        return ZStack(alignment: .bottomTrailing) {
            Text("\(index + 1)")
                .font(.system(size: isPad ? 72 : 48, weight: .bold))
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let team {
                Text(teamLetter(team))
                    .font(.system(size: isPad ? 20 : 14, weight: .bold))
                    .foregroundStyle(ink)
                    .padding(10)
            }
        }
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: isPad ? 24 : 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: isPad ? 24 : 16, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: isPad ? 3 : 2)
        }
        .animation(.easeInOut(duration: 0.08), value: background)
    }

    private func teamLetter(_ team: Int) -> String {
        guard let scalar = UnicodeScalar(65 + team) else { return "?" }
        return String(Character(scalar))
    }

    private var statusText: String {
        if isAnimating { return NSLocalizedString("grouping_in_progress", comment: "") }
        if isComplete { return NSLocalizedString("grouping_complete", comment: "") }
        return String(
            format: NSLocalizedString("place_fingers_on_blocks", comment: ""),
            touchedIndices.count,
            playerCount
        )
    }

    private func selectPlayerCount(_ count: Int) {
        let options = RandomTeamAssignment.teamCountOptions(for: count)
        if options.count == 1 {
            beginSetup(players: count, teams: options[0])
        } else {
            pendingPlayerCount = count
            showTeamPicker = true
        }
    }

    private func beginSetup(players: Int, teams: Int) {
        playerCount = players
        teamCount = teams
        touchedIndices = []
        assignments = Array(repeating: nil, count: players)
        flashColors = Array(repeating: 0, count: players)
        isAnimating = false
        AppAnalytics.track(.toolAction, parameters: [
            .itemID: .string("random_team"),
            .actionName: .string("setting_change"),
            .participantCount: .int(players),
            .teamCount: .int(teams)
        ])
    }

    private func teamOptionLabel(players: Int, teams: Int) -> String {
        let teamLabel = String.localizedStringWithFormat(NSLocalizedString("random_team_team_count_format", value: "%d队", comment: ""), teams)
        return "\(teamLabel) · \(RandomTeamAssignment.splitLabel(playerCount: players, teamCount: teams))"
    }

    private func handleActiveTouches(_ indices: Set<Int>) {
        guard !isAnimating, !isComplete else { return }
        touchedIndices = indices
        if indices.count == playerCount {
            startAnimation()
        }
    }

    private func simulate() {
        guard !isAnimating else { return }
        touchedIndices = Set(0..<playerCount)
        startAnimation()
    }

    private func startAnimation() {
        guard playerCount > 0, !isAnimating else { return }
        animationTask?.cancel()
        assignments = Array(repeating: nil, count: playerCount)
        isAnimating = true
        VibrationManager.shared.vibrateMedium()
        animationTask = Task { @MainActor in
            for _ in 0..<16 {
                guard !Task.isCancelled else { return }
                flashColors = (0..<playerCount).map { _ in Int.random(in: 0..<animationColors.count) }
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard !Task.isCancelled else { return }
            let result = RandomTeamAssignment.makeAssignments(playerCount: playerCount, teamCount: teamCount)
            assignments = result.map(Optional.some)
            touchedIndices = []
            isAnimating = false
            VibrationManager.shared.vibrateHeavy()
            AppAnalytics.track(.toolAction, parameters: [
                .itemID: .string("random_team"),
                .actionName: .string("result"),
                .participantCount: .int(playerCount),
                .teamCount: .int(teamCount),
                .result: .string(AnalyticsResult.success.rawValue)
            ])
        }
    }

    private func resetSelection() {
        animationTask?.cancel()
        animationTask = nil
        playerCount = 0
        teamCount = 2
        assignments = []
        touchedIndices = []
        flashColors = []
        isAnimating = false
        AppAnalytics.track(.toolAction, parameters: [
            .itemID: .string("random_team"),
            .actionName: .string("reset")
        ])
    }
}

#Preview {
    NavigationStack { RandomTeamView() }
}
