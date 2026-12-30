//
//  GameOverDialog.swift
//  jifen
//
//  Match-end dialog aligned with HarmonyOS / Android GameOverDialog:
//  New game / View records / Share / Exit.
//

import SwiftUI
import UIKit

/// Two participants are rendered as two name/score groups with one centered separator.
struct TwoSideScoreResultRow: View {
    let leftName: String
    let rightName: String
    let leftScore: String
    let rightScore: String
    var leftNameColor: Color = .primary
    var rightNameColor: Color = .primary
    var leftScoreColor: Color = .primary
    var rightScoreColor: Color = .primary
    var separatorColor: Color = .secondary
    var nameFont: Font = .subheadline
    var scoreFont: Font = .system(size: 36, weight: .bold, design: .rounded)
    var separatorFont: Font = .title2.weight(.bold)
    var sideSpacing: CGFloat = 4
    var columnSpacing: CGFloat = 12

    var body: some View {
        HStack(alignment: .center, spacing: columnSpacing) {
            scoreSide(name: leftName, score: leftScore, nameColor: leftNameColor, scoreColor: leftScoreColor)

            Text("-")
                .font(separatorFont)
                .foregroundStyle(separatorColor)

            scoreSide(name: rightName, score: rightScore, nameColor: rightNameColor, scoreColor: rightScoreColor)
        }
    }

    private func scoreSide(name: String, score: String, nameColor: Color, scoreColor: Color) -> some View {
        VStack(spacing: sideSpacing) {
            Text(name)
                .font(nameFont)
                .foregroundStyle(nameColor)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .truncationMode(.tail)
            Text(score)
                .font(scoreFont)
                .foregroundStyle(scoreColor)
        }
        .frame(maxWidth: .infinity)
    }
}

enum ScoreboardShareSupport {
    /// Capture the key window and present the system share sheet.
    static func present(text: String = "") {
        guard let image = captureKeyWindowImage() else {
            if !text.isEmpty {
                presentActivity([text])
            } else {
                AppAnalytics.trackShareFailure(contentType: "score_record", errorCategory: "capture")
            }
            return
        }

        var items: [Any] = [image]
        if !text.isEmpty {
            items.append(text)
        }
        presentActivity(items)
    }

    private static func captureKeyWindowImage() -> UIImage? {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
              let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first else {
            return nil
        }
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        return renderer.image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    private static func presentActivity(_ items: [Any]) {
        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let root = scene.windows.first(where: \.isKeyWindow)?.rootViewController else {
            AppAnalytics.trackShareFailure(contentType: "score_record", errorCategory: "presentation")
            return
        }
        var didComplete = false
        activity.completionWithItemsHandler = { _, completed, _, error in
            guard !didComplete else { return }
            didComplete = true
            if error != nil {
                AppAnalytics.trackShareFailure(contentType: "score_record", errorCategory: "system_share")
            } else if completed {
                AppAnalytics.trackSuccessfulShare(contentType: "score_record", method: "system_share_sheet")
            }
        }
        var presenter = root
        while let presented = presenter.presentedViewController {
            presenter = presented
        }
        if let pop = activity.popoverPresentationController {
            pop.sourceView = presenter.view
            pop.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
        }
        presenter.present(activity, animated: true)
    }
}

enum GameOverWinnerResolver {
    static func indices(
        explicit: Set<Int>?,
        multiScores: [Int],
        leftScore: String?,
        rightScore: String?,
        participantNames: [String?],
        winnerName: String
    ) -> Set<Int> {
        if let explicit { return explicit }
        if multiScores.count > 2, let best = multiScores.max() {
            let indices = Set(multiScores.indices.filter { multiScores[$0] == best })
            return indices.count == multiScores.count ? [] : indices
        }
        if let left = leftScore.flatMap(Int.init),
           let right = rightScore.flatMap(Int.init) {
            if left == right { return [] }
            return [left > right ? 0 : 1]
        }
        let matches = participantNames.enumerated().compactMap { index, name in
            name == winnerName ? index : nil
        }
        return matches.count == 1 ? Set(matches) : []
    }
}

struct GameOverDialog: View {
    let winnerName: String
    var gameType: GameType = .simpleScore
    var resultText: String? = nil
    var leftName: String? = nil
    var rightName: String? = nil
    var leftScore: Int? = nil
    var rightScore: Int? = nil
    var leftScoreText: String? = nil
    var rightScoreText: String? = nil
    var multiNames: [String] = []
    var multiScores: [Int] = []
    /// Stable positional winner identity. When omitted, the dialog derives it
    /// from the displayed scores instead of comparing participant names.
    var winnerIndices: Set<Int>? = nil
    var newGameLabel: String? = nil
    var newGameDisabled: Bool = false
    var resultNote: String? = nil
    var statusTitle: String? = nil
    var gameLabel: String? = nil
    /// 提前结束并保存：标题显示「提前结束」，结果区不标亮任何一方为胜者。
    var endedEarly: Bool = false
    /// 已保存记录标识；非训练项目传入后结算框直接分享战绩卡（与记录详情同图）。
    var shareRecordId: String? = nil

    let onNewGame: () -> Void
    let onRecords: () -> Void
    let onShare: () -> Void
    let onExit: () -> Void

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @StateObject private var shareController = RecordShareController()
    @State private var shareImpression = RecordShareImpression()
    @State private var shareErrorMessage: String?
    @State private var shareAnchorRect: CGRect = .zero

    /// 投篮与足球射门训练保留原分享入口，不突出、不引导、不计入新漏斗。
    private var highlightsShare: Bool {
        gameType != .basketballTraining && gameType != .footballShootingTraining
    }

    private let dialogBackground = Theme.scoreboardDialogSurface
    private let cardBackground = Theme.scoreboardDialogControl
    private let disabledBackground = Theme.Chrome.disabled
    private let primaryText = Color.white
    private let secondaryText = Theme.scoreboardDialogTextSecondary
    private let winnerScoreColor = Theme.Chrome.winner

    private var usesTabletSpacing: Bool {
        Theme.usesPadLayout
    }

    private var isPhoneLandscape: Bool {
        !usesTabletSpacing && verticalSizeClass == .compact
    }

    private var resolvedLeftScore: String? {
        leftScoreText ?? leftScore.map(String.init)
    }

    private var resolvedRightScore: String? {
        rightScoreText ?? rightScore.map(String.init)
    }

    private var isDraw: Bool {
        !endedEarly && resolvedWinnerIndices.isEmpty && hasComparableResult
    }

    private var hasComparableResult: Bool {
        if winnerIndices != nil { return true }
        if multiNames.count > 2, multiNames.count == multiScores.count { return !multiScores.isEmpty }
        return resolvedLeftScore != nil && resolvedRightScore != nil
    }

    private var resolvedWinnerIndices: Set<Int> {
        if endedEarly { return [] }
        return GameOverWinnerResolver.indices(
            explicit: winnerIndices,
            multiScores: multiNames.count == multiScores.count ? multiScores : [],
            leftScore: resolvedLeftScore,
            rightScore: resolvedRightScore,
            participantNames: [leftName, rightName],
            winnerName: winnerName
        )
    }

    /// 多人结果区上限：超过即内部滚动（50 人时整块结果不再撑高弹窗）。
    private var multiParticipantVisibleCap: CGFloat {
        isPhoneLandscape ? 136 : (usesTabletSpacing ? 420 : 320)
    }

    private var resultAreaHeight: CGFloat {
        let base: CGFloat = usesTabletSpacing ? 154 : (isPhoneLandscape ? 96 : 124)
        guard multiNames.count > 3, multiNames.count == multiScores.count else { return base }
        let rows = CGFloat((multiNames.count + 1) / 2)
        let rowHeight = multiParticipantRowHeight
        let gridHeight = rows * rowHeight + max(0, rows - 1) * 8
        let visibleGridHeight = min(gridHeight, multiParticipantVisibleCap)
        return max(base, visibleGridHeight + (usesTabletSpacing ? 24 : 8))
    }

    private var multiParticipantRowHeight: CGFloat {
        if isPhoneLandscape {
            if multiNames.count >= 9 { return 40 }
            if multiNames.count >= 7 { return 42 }
            return 46
        }
        if multiNames.count >= 9 { return usesTabletSpacing ? 52 : 46 }
        if multiNames.count >= 7 { return usesTabletSpacing ? 56 : 50 }
        return usesTabletSpacing ? 62 : 56
    }

    var body: some View {
        ZStack {
            Theme.scoreboardDialogScrim
                .ignoresSafeArea()
                .onTapGesture { /* block dismiss by background tap */ }

            ZStack(alignment: .topTrailing) {
                VStack(spacing: 0) {
                    Text(statusTitle ?? (endedEarly
                         ? NSLocalizedString("match_end_early_label", value: "提前结束", comment: "")
                         : (isDraw
                            ? NSLocalizedString("game_over_draw", value: "比赛平局", comment: "")
                            : NSLocalizedString("game_over_title", value: "比赛结束", comment: ""))))
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(primaryText)
                        .padding(.top, usesTabletSpacing ? Theme.Inset.panel : Theme.padding)
                        .padding(.bottom, usesTabletSpacing ? Theme.spacing : Theme.xs)

                    HStack(spacing: 8) {
                        AppCatalogIcon(gameType: gameType, size: 18)
                        Text(gameLabel ?? gameType.displayName)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(secondaryText)
                    }
                    .padding(.bottom, usesTabletSpacing ? Theme.padding : Theme.sm)

                    VStack(spacing: 6) { resultBlock }
                        .padding(.horizontal, usesTabletSpacing ? Theme.Inset.panel : Theme.Inset.block)
                        .padding(.vertical, usesTabletSpacing ? Theme.spacing : Theme.xs)
                        .frame(height: resultAreaHeight)
                        .padding(.horizontal, usesTabletSpacing ? Theme.Inset.panel : Theme.Inset.block)
                        .padding(.bottom, usesTabletSpacing ? Theme.Inset.block : Theme.Inset.control)

                    VStack(spacing: usesTabletSpacing ? 18 : 10) {
                        Button(action: trackNewGame) {
                            Text(newGameLabel ?? NSLocalizedString("play_again", value: "再来一场", comment: ""))
                                .font(.system(size: newGameDisabled ? (usesTabletSpacing ? 14 : 13) : 16, weight: .medium))
                                .foregroundStyle(newGameDisabled ? secondaryText : Theme.textOnPrimary)
                                .multilineTextAlignment(.center)
                                .lineLimit(newGameDisabled ? 2 : 1)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .frame(height: usesTabletSpacing ? 52 : 44)
                        .background(newGameDisabled ? disabledBackground : Theme.primary)
                        .clipShape(Capsule())
                        .disabled(newGameDisabled)
                        .accessibilityIdentifier("game_over_action_new_game")

                        HStack(spacing: usesTabletSpacing ? 12 : 8) {
                            secondaryButton(
                                title: RecordShareStrings.recordsButtonTitle(highlightedShare: highlightsShare),
                                identifier: "game_over_action_records",
                                action: trackRecords
                            )
                            shareButton
                            secondaryButton(
                                title: NSLocalizedString("exit", value: "退出", comment: ""),
                                identifier: "game_over_action_exit",
                                action: trackExit
                            )
                        }
                        if let shareErrorMessage {
                            Text(shareErrorMessage)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Theme.Chrome.resultWarning)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .accessibilityIdentifier("game_over_share_error")
                        }
                    }
                    .padding(.horizontal, usesTabletSpacing ? Theme.Inset.panel : Theme.Inset.block)
                    .padding(.bottom, usesTabletSpacing ? Theme.Inset.panel : Theme.padding)
                }
                .frame(maxWidth: Theme.dialogPreferredWidth(role: .gameOver))
                .background(dialogBackground)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("game_over_dialog")
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.Inset.block)
        }
        .environment(\.colorScheme, .dark)
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    private func trackNewGame() {
        shareErrorMessage = nil
        AppAnalytics.track(.scoreboardAction, parameters: [
            .gameType: .string(gameType.analyticsIdentifier),
            .actionName: .string("play_again"),
            .result: .string(AnalyticsResult.requested.rawValue)
        ])
        VibrationManager.shared.vibrateMedium()
        onNewGame()
    }

    private func trackRecords() {
        AppAnalytics.track(.scoreboardAction, parameters: [
            .gameType: .string(gameType.analyticsIdentifier),
            .actionName: .string("view_records"),
            .result: .string(AnalyticsResult.requested.rawValue)
        ])
        onRecords()
    }

    private func trackShare() {
        AppAnalytics.track(.scoreboardAction, parameters: [
            .gameType: .string(gameType.analyticsIdentifier),
            .actionName: .string("share"),
            .result: .string(AnalyticsResult.requested.rawValue)
        ])
        handleShare()
    }

    private func handleShare() {
        guard !shareController.isSharing else { return }
        shareErrorMessage = nil
        guard highlightsShare else {
            // 投篮训练、足球射门训练保留原分享入口，不突出、不计入新漏斗。
            onShare()
            return
        }
        // 记录 ID 为空或记录尚未落盘时由 controller 返回 record_not_ready 并提示重试。
        shareController.share(
            recordID: shareRecordId,
            gameType: gameType,
            source: .gameOver,
            anchorRect: shareAnchorRect
        ) { outcome, message in
            if outcome == .failed || outcome == .recordNotReady {
                shareErrorMessage = message
            }
        }
    }

    private var shareButton: some View {
        Button(action: trackShare) {
            Group {
                if shareController.isSharing {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(highlightsShare ? Theme.Chrome.shareText : primaryText)
                        Text(RecordShareStrings.generating)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                } else {
                    // 窄屏优先保留文字：宽度不足时自动退回纯文字。
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 4) {
                            if highlightsShare {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 15, weight: .semibold))
                            }
                            Text(RecordShareStrings.shareButtonTitle(highlightedShare: highlightsShare))
                                .lineLimit(1)
                        }
                        Text(RecordShareStrings.shareButtonTitle(highlightedShare: highlightsShare))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
            }
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(highlightsShare ? Theme.Chrome.shareText : primaryText)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(height: usesTabletSpacing ? 46 : ScoreboardConstants.minimumTouchTarget)
        .background(highlightsShare ? Theme.Chrome.shareSurface : cardBackground)
        .clipShape(Capsule())
        .disabled(shareController.isSharing)
        .accessibilityIdentifier("game_over_action_share")
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: RecordShareAnchorKey.self, value: proxy.frame(in: .global))
            }
        )
        .onPreferenceChange(RecordShareAnchorKey.self) { shareAnchorRect = $0 }
        .onAppear {
            guard highlightsShare else { return }
            shareImpression.visible(source: .gameOver, gameType: gameType)
        }
    }

    private func trackExit() {
        AppAnalytics.track(.scoreboardAction, parameters: [
            .gameType: .string(gameType.analyticsIdentifier),
            .actionName: .string("exit"),
            .result: .string(AnalyticsResult.requested.rawValue)
        ])
        onExit()
    }

    @ViewBuilder
    private var resultBlock: some View {
        if multiNames.count > 2, multiNames.count == multiScores.count {
            if gameType == .doudizhu, multiNames.count == 3 {
                tripleResultRow
            } else {
                multiParticipantGrid
            }
        } else if let leftName, let rightName,
                  let leftScore = resolvedLeftScore,
                  let rightScore = resolvedRightScore {
            twoTeamResultRow(
                leftName: leftName,
                rightName: rightName,
                leftScore: leftScore,
                rightScore: rightScore
            )
            if let resultNote {
                Text(resultNote).font(.system(size: 13)).foregroundStyle(secondaryText)
                    .lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
            }
        } else {
            VStack(spacing: usesTabletSpacing ? 10 : 4) {
                if let leftName, let rightName {
                    Text("\(leftName) vs \(rightName)")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(primaryText)
                        .lineLimit(3)
                        .multilineTextAlignment(.center)
                } else if !winnerName.isEmpty {
                    Text(winnerName)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(primaryText)
                }
                if let resultText, !resultText.isEmpty {
                    Text(resultText)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(primaryText)
                        .lineLimit(3)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }

    private func twoTeamResultRow(
        leftName: String,
        rightName: String,
        leftScore: String,
        rightScore: String
    ) -> some View {
        HStack(spacing: 6) {
            resultColumn(name: leftName, score: leftScore, isWinner: resolvedWinnerIndices.contains(0),
                         nameFontSize: usesTabletSpacing ? 14 : 12,
                         scoreFontSize: usesTabletSpacing ? 38 : 30)
            Text("-")
                .font(.system(size: 20))
                .foregroundStyle(secondaryText)
                .padding(.horizontal, Theme.xs)
            resultColumn(name: rightName, score: rightScore, isWinner: resolvedWinnerIndices.contains(1),
                         nameFontSize: usesTabletSpacing ? 14 : 12,
                         scoreFontSize: usesTabletSpacing ? 38 : 30)
        }
        .padding(.vertical, usesTabletSpacing ? Theme.spacing : Theme.xs)
    }

    private var tripleResultRow: some View {
        HStack(spacing: 4) {
            ForEach(Array(multiNames.indices), id: \.self) { index in
                if index > 0 {
                    Text("-")
                        .font(.system(size: usesTabletSpacing ? 20 : 18))
                        .foregroundStyle(secondaryText)
                }
                resultColumn(
                    name: multiNames[index],
                    score: "\(multiScores[index])",
                    isWinner: resolvedWinnerIndices.contains(index),
                    nameFontSize: usesTabletSpacing ? 13 : 12,
                    scoreFontSize: usesTabletSpacing ? 30 : (isPhoneLandscape ? 28 : 29)
                )
            }
        }
        .padding(.vertical, usesTabletSpacing ? Theme.spacing : Theme.xs)
    }

    @ViewBuilder
    private var multiParticipantGrid: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 8),
            count: multiNames.count >= 4 ? 2 : 3
        )
        let rows = CGFloat((multiNames.count + (multiNames.count >= 4 ? 1 : 2)) / (multiNames.count >= 4 ? 2 : 3))
        let fullHeight = rows * multiParticipantRowHeight + max(0, rows - 1) * 8
        if fullHeight > multiParticipantVisibleCap {
            ScrollView(.vertical) {
                multiParticipantGridContent(columns: columns)
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: multiParticipantVisibleCap)
        } else {
            multiParticipantGridContent(columns: columns)
                .frame(height: fullHeight)
        }
    }

    private func multiParticipantGridContent(columns: [GridItem]) -> some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(Array(multiNames.indices), id: \.self) { index in
                resultColumn(
                    name: multiNames[index],
                    score: "\(multiScores[index])",
                    isWinner: resolvedWinnerIndices.contains(index),
                    nameFontSize: usesTabletSpacing ? 13 : 12,
                    scoreFontSize: multiParticipantScoreFontSize
                )
                .frame(height: multiParticipantRowHeight)
            }
        }
    }

    private var multiParticipantScoreFontSize: CGFloat {
        if usesTabletSpacing { return multiNames.count >= 7 ? 26 : 30 }
        if multiNames.count >= 9 { return 22 }
        if multiNames.count >= 7 { return 24 }
        return multiNames.count >= 4 ? 26 : 29
    }

    private func resultColumn(
        name: String,
        score: String,
        isWinner: Bool,
        nameFontSize: CGFloat = 12,
        scoreFontSize: CGFloat = 30
    ) -> some View {
        VStack(spacing: 2) {
            Text(name)
                .font(.system(size: nameFontSize))
                .foregroundStyle(primaryText)
                .lineLimit(gameType == .doudizhu ? 1 : 2)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            Text(score)
                .font(.system(size: scoreFontSize, weight: .bold))
                .foregroundStyle(isWinner ? winnerScoreColor : primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
    }

    private func secondaryButton(
        title: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(height: usesTabletSpacing ? 46 : ScoreboardConstants.minimumTouchTarget)
        .background(cardBackground)
        .clipShape(Capsule())
        .accessibilityIdentifier(identifier)
    }
}

#Preview {
    GameOverDialog(
        winnerName: "红队",
        gameType: .pingpong,
        leftName: "红队",
        rightName: "蓝队",
        leftScore: 21,
        rightScore: 18,
        onNewGame: {},
        onRecords: {},
        onShare: {},
        onExit: {}
    )
}
