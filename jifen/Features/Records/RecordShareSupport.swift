import Combine
import CoreImage.CIFilterBuiltins
import RecordCore
import ScoreCore
import SwiftUI
import UIKit

// MARK: - Localized strings (graceful until F lands the shared resources)

enum RecordShareStrings {
    private static let missingSentinel = "\u{0}"

    private static func resolved(_ key: String) -> String? {
        let value = NSLocalizedString(key, tableName: nil, bundle: .main, value: missingSentinel, comment: "")
        return value == missingSentinel ? nil : value
    }

    static var localization: String { Bundle.main.preferredLocalizations.first ?? "en" }

    static var isSimplifiedChinese: Bool {
        RecordShareQRCodePolicy.isSimplifiedChinese(localization: localization)
    }

    static var isTraditionalChinese: Bool {
        let locale = Locale(identifier: localization)
        return locale.language.languageCode?.identifier == "zh" && ChineseScript.isTraditional(locale: locale)
    }

    /// 简中结算框记录入口使用「看记录」，其余沿用既有「查看记录 / View Records」。
    static func recordsButtonTitle(highlightedShare: Bool) -> String {
        if highlightedShare, let value = resolved("game_over_records_short") { return value }
        if highlightedShare, isSimplifiedChinese { return "看记录" }
        return NSLocalizedString("game_over_records", value: "查看记录", comment: "")
    }

    static func shareButtonTitle(highlightedShare: Bool) -> String {
        if highlightedShare, let value = resolved("game_over_share") { return value }
        if highlightedShare, isSimplifiedChinese { return "分享战绩" }
        return NSLocalizedString("share", value: "分享", comment: "")
    }

    static var generating: String {
        if let value = resolved("record_share_generating") { return value }
        if isSimplifiedChinese { return "生成中" }
        if isTraditionalChinese { return "產生中" }
        return "Generating"
    }

    static var notReady: String {
        if let value = resolved("record_share_not_ready") { return value }
        if isSimplifiedChinese { return "比赛记录正在生成，请稍后重试" }
        if isTraditionalChinese { return "比賽記錄正在產生，請稍後重試" }
        return "The match record is still being generated. Please try again shortly."
    }

    static var failed: String {
        if let value = resolved("scoreboard_share_failed") { return value }
        if isSimplifiedChinese { return "分享失败" }
        if isTraditionalChinese { return "分享失敗" }
        return "Share failed"
    }

    /// 仅非训练记录分享卡显示扫码说明。
    static var downloadHint: String {
        if let value = resolved("record_share_download_hint") { return value }
        if isSimplifiedChinese { return "扫码下载，下次一起记分" }
        if isTraditionalChinese { return "掃碼下載，下次一起記分" }
        return "Scan to download"
    }
}

// MARK: - Overview content shared by the detail page and the share card

private enum ScoreCenter: AlignmentID {
    static func defaultValue(in context: ViewDimensions) -> CGFloat { context[VerticalAlignment.center] }
}

private struct OverviewCardWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

/// 顶卡比分与头名摘要纯数据模型（B1/B2/B3），供视图渲染与单测共用。
struct RecordOverviewSummaryModel: Equatable {
    struct ScoreItem: Equatable {
        let seatIndex: Int
        let nameLines: [String]
        let scoreText: String
        let isHighlighted: Bool
    }

    struct MultiHero: Equatable {
        let title: String
        let scoreText: String?
        let subtitle: String?
        let subtitleKey: String?
        let isHighlighted: Bool
    }

    enum DisplayStyle: Equatable {
        case empty
        case multiHero(MultiHero)
        case grid(items: [ScoreItem], columns: Int, statusText: String?, statusKey: String?)
        case inlineParticipants(items: [ScoreItem])
        case headToHead(left: ScoreItem, right: ScoreItem)
    }

    let style: DisplayStyle
    let mahjongHandsText: String?

    static func build(record: ScoreboardRecord, forShare: Bool) -> RecordOverviewSummaryModel {
        let isFinishedResult = record.status == .finished && !record.endedEarly && !record.winnerSuppressed
        let competitionFormat = record.mergedProjectConfiguration["competitionFormat"]?.value as? String
        let nameLinesFor: (String) -> [String] = { name in
            RecordDetailLayoutHelper.segmentNameLines(
                gameType: record.gameType,
                scoreCoreGameType: record.resolvedScoreCoreGameType,
                name: name,
                competitionFormat: competitionFormat
            )
        }

        let mahjongHandsText: String? = {
            guard record.gameType == .mahjong,
                  let hands = RecordStandings.mahjongHandsPlayed(extraData: record.extraData),
                  hands > 0 else { return nil }
            return String.localizedStringWithFormat(
                NSLocalizedString("record_mahjong_hands", value: "%1$d 局", comment: ""),
                hands
            )
        }()

        // B3: 麻将按完整有效名单与共享名次渲染；无有效名单时不回落到通用双边比分。
        if record.gameType == .mahjong {
            let players = RecordStandings.mahjongPlayers(
                extraData: record.extraData,
                fallbackParticipants: record.displayParticipants
            )
            guard !players.isEmpty else {
                return RecordOverviewSummaryModel(style: .empty, mahjongHandsText: mahjongHandsText)
            }
            let standings = RecordStandings.rankRecordPlayers(players)
            let leaders = standings.filter { $0.rank == 1 }
            let highlightedSeats: Set<Int>
            let statusText: String?
            let statusKey: String?
            if isFinishedResult {
                if leaders.count == players.count {
                    highlightedSeats = []
                    statusText = NSLocalizedString("game_over_draw", value: "平局", comment: "")
                    statusKey = "game_over_draw"
                } else if leaders.count >= 2 {
                    highlightedSeats = Set(leaders.map(\.seatIndex))
                    statusText = String.localizedStringWithFormat(
                        NSLocalizedString("record_tied_first", value: "%1$d 人并列第一", comment: ""),
                        leaders.count
                    )
                    statusKey = "record_tied_first"
                } else if leaders.count == 1 {
                    highlightedSeats = [leaders[0].seatIndex]
                    statusText = nil
                    statusKey = nil
                } else {
                    highlightedSeats = []
                    statusText = nil
                    statusKey = nil
                }
            } else {
                highlightedSeats = []
                statusText = nil
                statusKey = nil
            }
            let items = players.map { player in
                ScoreItem(
                    seatIndex: player.seatIndex,
                    nameLines: nameLinesFor(player.name),
                    scoreText: "\(player.finalScore)",
                    isHighlighted: highlightedSeats.contains(player.seatIndex)
                )
            }
            return RecordOverviewSummaryModel(
                style: .grid(items: items, columns: players.count <= 4 ? 2 : 3, statusText: statusText, statusKey: statusKey),
                mahjongHandsText: mahjongHandsText
            )
        }

        let players = record.displayParticipants

        // B1 / B2: 多人计分非分享详情渲染全员分数网格；分享卡渲染头名摘要。
        if record.gameType == .multiScoreboard, !players.isEmpty {
            let standings = RecordStandings.standings(for: record)
            let leaders = standings.filter { $0.rank == 1 }
            if forShare {
                if !isFinishedResult {
                    let statusKey = record.status == .draft ? "record_unfinished" : "match_end_early_label"
                    let statusFallback = record.status == .draft ? "未完成" : "提前结束"
                    return RecordOverviewSummaryModel(
                        style: .multiHero(MultiHero(
                            title: NSLocalizedString(statusKey, value: statusFallback, comment: ""),
                            scoreText: nil,
                            subtitle: nil,
                            subtitleKey: statusKey,
                            isHighlighted: false
                        )),
                        mahjongHandsText: nil
                    )
                }
                if leaders.count > 1 {
                    let title = String.localizedStringWithFormat(
                        NSLocalizedString("record_tied_players", value: "并列 %1$d 人", comment: ""),
                        leaders.count
                    )
                    let subtitle = NSLocalizedString("rabbit_tied_first", value: "并列第一", comment: "")
                    return RecordOverviewSummaryModel(
                        style: .multiHero(MultiHero(
                            title: title,
                            scoreText: "\(leaders[0].finalScore)",
                            subtitle: subtitle,
                            subtitleKey: "rabbit_tied_first",
                            isHighlighted: true
                        )),
                        mahjongHandsText: nil
                    )
                }
                if let leader = leaders.first {
                    let subtitleKey: String? = leader.decided ? "record_decided_winner" : nil
                    let subtitle: String? = leader.decided
                        ? NSLocalizedString("record_decided_winner", value: "同分指定胜者", comment: "")
                        : nil
                    return RecordOverviewSummaryModel(
                        style: .multiHero(MultiHero(
                            title: leader.name,
                            scoreText: "\(leader.finalScore)",
                            subtitle: subtitle,
                            subtitleKey: subtitleKey,
                            isHighlighted: true
                        )),
                        mahjongHandsText: nil
                    )
                }
            }

            let highlightedSeats: Set<Int> = isFinishedResult ? Set(leaders.map(\.seatIndex)) : []
            let items = players.enumerated().map { index, participant in
                ScoreItem(
                    seatIndex: index,
                    nameLines: nameLinesFor(participant.name),
                    scoreText: "\(participant.score)",
                    isHighlighted: highlightedSeats.contains(index)
                )
            }
            return RecordOverviewSummaryModel(
                style: .grid(items: items, columns: players.count <= 4 ? 2 : 3, statusText: nil, statusKey: nil),
                mahjongHandsText: nil
            )
        }

        let usesGrid = !players.isEmpty && (
            (forShare && record.gameType == .uno && players.count > 2)
            || (!forShare && players.count >= 4)
        )
        if usesGrid {
            let winner = record.resolvedWinnerIdentity
            let items = players.enumerated().map { index, participant in
                ScoreItem(
                    seatIndex: index,
                    nameLines: nameLinesFor(participant.name),
                    scoreText: "\(participant.score)",
                    isHighlighted: winner == .participant(index: index)
                )
            }
            return RecordOverviewSummaryModel(
                style: .grid(items: items, columns: players.count <= 4 ? 2 : 3, statusText: nil, statusKey: nil),
                mahjongHandsText: nil
            )
        }

        if !players.isEmpty {
            let winner = record.resolvedWinnerIdentity
            let items = Array(players.prefix(4)).enumerated().map { index, participant in
                ScoreItem(
                    seatIndex: index,
                    nameLines: nameLinesFor(participant.name),
                    scoreText: "\(participant.score)",
                    isHighlighted: winner == .participant(index: index)
                )
            }
            return RecordOverviewSummaryModel(style: .inlineParticipants(items: items), mahjongHandsText: nil)
        }

        let score = record.primaryScore
        let cardLabels = CardRecordRankDisplay.summaryLabels(
            gameType: record.gameType,
            extraData: record.extraData,
            status: record.status,
            team1Score: score.left,
            team2Score: score.right
        )
        let leftText = cardLabels?.left ?? "\(score.left)"
        let rightText = cardLabels?.right ?? "\(score.right)"
        let winnerTeam = record.resolvedWinnerRecordTeam
        return RecordOverviewSummaryModel(
            style: .headToHead(
                left: ScoreItem(
                    seatIndex: 0,
                    nameLines: nameLinesFor(record.team1Name),
                    scoreText: leftText,
                    isHighlighted: winnerTeam == .team1
                ),
                right: ScoreItem(
                    seatIndex: 1,
                    nameLines: nameLinesFor(record.team2Name),
                    scoreText: rightText,
                    isHighlighted: winnerTeam == .team2
                )
            ),
            mahjongHandsText: nil
        )
    }
}

struct RecordOverviewContentView: View {
    let record: ScoreboardRecord
    var forShare: Bool = false
    /// 斗牛等已有独立概览卡的项目不再重复展示同一份比分。
    var suppressParticipantScores: Bool = false
    /// 分享卡底部的品牌页脚已带虚线分隔，不再重复一条实线。
    var showTimeDivider: Bool = true
    @State private var measuredWidth: CGFloat = 0

    var overviewTitle: String {
        if forShare, record.gameType == .eightBall,
           let rules = PairDoublesRecordSupport.recordedRules(extraData: record.extraData) {
            if rules.singles { return NSLocalizedString("race_shot_title", comment: "Singles race shot mode label") }
            return record.gameType.displayName + " · " + NSLocalizedString("pair_title", comment: "Doubles mode label")
        }
        return record.competitionDisplayName
    }

    private var summaryModel: RecordOverviewSummaryModel {
        RecordOverviewSummaryModel.build(record: record, forShare: forShare)
    }

    private var effectiveContentWidth: CGFloat {
        if measuredWidth > 0 { return measuredWidth }
        return forShare ? max(220, RecordShareExporter.cardWidth - 64) : 320
    }

    var body: some View {
        let model = summaryModel
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                AppCatalogIcon(gameType: record.gameType, size: 28)
                Text(overviewTitle)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                if record.status == .draft {
                    Text(NSLocalizedString(
                        "record_list_unfinished_label",
                        value: "未完赛",
                        comment: "Unfinished draft row label"
                    ))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, Theme.Inset.chip)
                    .padding(.vertical, Theme.Inset.mini)
                    .background(Theme.textSecondary.opacity(0.10))
                    .clipShape(Capsule())
                }
                if record.endedEarly, record.status != .draft {
                    Text(NSLocalizedString(
                        "match_end_early_label",
                        value: "提前结束",
                        comment: "Ended early badge on record detail and share card"
                    ))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, Theme.Inset.chip)
                    .padding(.vertical, Theme.Inset.mini)
                    .background(Theme.textSecondary.opacity(0.10))
                    .clipShape(Capsule())
                    .accessibilityIdentifier("record_ended_early_badge")
                }
                if record.isLegacyNineBallRecord {
                    Text(NineBallRecordRuleVersionPolicy.legacyLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, Theme.Inset.chip)
                        .padding(.vertical, Theme.Inset.mini)
                        .background(Theme.textSecondary.opacity(0.10))
                        .clipShape(Capsule())
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            if record.isSyncedFromWatch {
                Label(
                    NSLocalizedString(
                        "record_detail_synced_from_watch_badge",
                        value: "手表记录已同步",
                        comment: ""
                    ),
                    systemImage: "applewatch"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.accentForeground)
                .padding(.horizontal, Theme.sm)
                .padding(.vertical, Theme.xs)
                .background(Theme.accentColor.opacity(0.12))
                .clipShape(Capsule())
                .frame(maxWidth: .infinity)
            }
            if let matchTitle = record.configuredMatchTitle {
                Text(matchTitle)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("record_match_title")
            }
            if !suppressParticipantScores {
                scoreBlock(model: model)
            }
            if let start = record.threeBasketballOvertimeStartScore {
                Text("\(NSLocalizedString("basketball_enter_overtime", comment: "Overtime")) \(start):\(start)")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            if let ball = record.eightBallBallHandicap {
                Text(EightBallBallHandicapPresenter.tagText(
                    config: ball,
                    team1Name: record.team1Name,
                    team2Name: record.team2Name
                ))
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("record_eight_ball_ball_handicap")
            }
            if let format = RecordOverviewFormatText.description(record, forShare: forShare) {
                Text(format)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            if let segmentUnit = RecordSegmentUnit(record.gameType) {
                let scores = RecordSegmentScore.completed(in: record, unit: segmentUnit)
                let shootOff = segmentUnit.hasShootOffColumn ? RecordSegmentScore.archeryShootOff(in: record) : nil
                if !scores.isEmpty || shootOff != nil {
                    let competitionFormat = record.mergedProjectConfiguration["competitionFormat"]?.value as? String
                    RecordSegmentOverview(
                        scores: scores,
                        unit: segmentUnit,
                        team1: record.team1Name,
                        team2: record.team2Name,
                        team1Lines: RecordDetailLayoutHelper.segmentNameLines(
                            gameType: record.gameType,
                            scoreCoreGameType: record.resolvedScoreCoreGameType,
                            name: record.team1Name,
                            competitionFormat: competitionFormat
                        ),
                        team2Lines: RecordDetailLayoutHelper.segmentNameLines(
                            gameType: record.gameType,
                            scoreCoreGameType: record.resolvedScoreCoreGameType,
                            name: record.team2Name,
                            competitionFormat: competitionFormat
                        ),
                        isShare: forShare,
                        shootOff: shootOff
                    )
                }
            }
            if showTimeDivider {
                Divider()
            }
            HStack(spacing: 8) {
                Label(RecordOverviewFormatText.formattedDate(record.startTime), systemImage: "calendar")
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                if let handsText = model.mahjongHandsText {
                    Text("·")
                    Text(handsText)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                Spacer(minLength: 0)
                if let duration = PlaySessionTimeline.effectiveDuration(for: record) {
                    Label(formatScoreboardDuration(duration), systemImage: "clock")
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityLabel("\(NSLocalizedString("record_duration", comment: "")) \(formatScoreboardDuration(duration))")
                }
            }
            .font(.caption).foregroundStyle(Theme.textPrimary.opacity(0.7))
        }
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: OverviewCardWidthKey.self, value: proxy.size.width)
            }
        )
        .onPreferenceChange(OverviewCardWidthKey.self) { width in
            if width > 0, abs(width - measuredWidth) > 0.5 {
                measuredWidth = width
            }
        }
    }

    @ViewBuilder
    private func scoreBlock(model: RecordOverviewSummaryModel) -> some View {
        switch model.style {
        case .empty:
            EmptyView()
        case .multiHero(let hero):
            VStack(spacing: 6) {
                Text(hero.title)
                    .font(.headline)
                    .foregroundStyle(hero.scoreText == nil ? Theme.textSecondary : Theme.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                if let scoreText = hero.scoreText {
                    Text(scoreText)
                        .font(.system(size: 48, weight: .bold, design: .rounded))
                        .foregroundStyle(hero.isHighlighted ? Theme.positiveText : Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                if let subtitle = hero.subtitle {
                    Text(subtitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
        case .grid(let items, let columns, let statusText, _):
            let preferred: CGFloat = (items.count >= 4 || (forShare && items.count >= 3)) ? 34 : 42
            let widest = items.map { RecordDetailLayoutHelper.measuredScoreWidth($0.scoreText, fontSize: preferred) }.max() ?? 1
            let columnWidth = max(40, (effectiveContentWidth - CGFloat(max(0, columns - 1)) * 8) / CGFloat(max(1, columns)))
            let fitted = RecordDetailLayoutHelper.fitRecordScores(
                availableWidth: columnWidth * CGFloat(columns),
                count: columns,
                dash: false,
                preferred: preferred,
                widestMeasured: widest
            )
            VStack(spacing: 10) {
                Grid(horizontalSpacing: 8, verticalSpacing: 12) {
                    ForEach(0..<((items.count + columns - 1) / columns), id: \.self) { row in
                        GridRow {
                            ForEach(0..<columns, id: \.self) { column in
                                let index = row * columns + column
                                if items.indices.contains(index) {
                                    scoreSide(items[index], fontSize: fitted.fontSize)
                                } else {
                                    Color.clear.gridCellUnsizedAxes(.vertical)
                                }
                            }
                        }
                    }
                }
                if let statusText {
                    Text(statusText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
        case .inlineParticipants(let items):
            let preferred: CGFloat = (forShare && items.count >= 4) ? 34 : 42
            let widest = items.map { RecordDetailLayoutHelper.measuredScoreWidth($0.scoreText, fontSize: preferred) }.max() ?? 1
            let fitted = RecordDetailLayoutHelper.fitRecordScores(
                availableWidth: effectiveContentWidth,
                count: items.count,
                dash: false,
                preferred: preferred,
                widestMeasured: widest
            )
            HStack(alignment: VerticalAlignment(ScoreCenter.self), spacing: max(8, fitted.gap * 0.4)) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    if index > 0 {
                        Text("/").font(.title.bold()).foregroundStyle(Theme.textSecondary)
                    }
                    scoreSide(item, fontSize: fitted.fontSize)
                }
            }
        case .headToHead(let left, let right):
            let preferred: CGFloat = 42
            let widest = max(
                RecordDetailLayoutHelper.measuredScoreWidth(left.scoreText, fontSize: preferred),
                RecordDetailLayoutHelper.measuredScoreWidth(right.scoreText, fontSize: preferred)
            )
            let fitted = RecordDetailLayoutHelper.fitRecordScores(
                availableWidth: effectiveContentWidth,
                count: 2,
                dash: true,
                preferred: preferred,
                widestMeasured: widest
            )
            if fitted.stacked {
                VStack(spacing: 10) {
                    stackedScoreRow(left)
                    stackedScoreRow(right)
                }
                .frame(maxWidth: .infinity)
            } else {
                HStack(alignment: VerticalAlignment(ScoreCenter.self), spacing: max(12, fitted.gap * 0.45)) {
                    scoreSide(left, fontSize: fitted.fontSize)
                    Text(":").font(.title.bold()).foregroundStyle(Theme.textSecondary)
                    scoreSide(right, fontSize: fitted.fontSize)
                }
            }
        }
    }

    private func scoreSide(_ item: RecordOverviewSummaryModel.ScoreItem, fontSize: CGFloat) -> some View {
        VStack(spacing: 6) {
            Text(item.nameLines.joined(separator: "\n"))
                .font(.subheadline)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.8)
            Text(item.scoreText)
                .lineLimit(1)
                .font(.system(size: fontSize, weight: .bold, design: .rounded))
                .foregroundStyle(item.isHighlighted ? Theme.positiveText : Theme.textPrimary)
                .alignmentGuide(VerticalAlignment(ScoreCenter.self)) { $0[VerticalAlignment.center] }
        }
        .frame(maxWidth: .infinity)
    }

    private func stackedScoreRow(_ item: RecordOverviewSummaryModel.ScoreItem) -> some View {
        HStack(spacing: 12) {
            Text(item.nameLines.joined(separator: "\n"))
                .font(.subheadline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(item.scoreText)
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundStyle(item.isHighlighted ? Theme.positiveText : Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}

enum RecordOverviewFormatText {
    static func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        let sameYear = Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year)
        formatter.setLocalizedDateFormatFromTemplate(sameYear ? "MMMdHm" : "yMMMdHm")
        return formatter.string(from: date)
    }

    static func description(_ record: ScoreboardRecord, forShare: Bool = false) -> String? {
        switch record.gameType {
        case .multiScoreboard:
            guard record.extraData?["multiScoreMode"]?.value as? String == MultiScoreMode.rounds.rawValue else { return nil }
            return NSLocalizedString("multi_mode_round", comment: "") + " · "
                + MultiRoundText.count(record.extraData?["multiScoreRoundCount"]?.value as? Int ?? 0)
        case .basketball:
            let data = record.mergedProjectConfiguration
            let rule = BasketballRuleSet(rawValue: (data["basketballRuleSet"]?.value as? String) ?? "fiba") ?? .fiba
            let period = BasketballMatchEngine.periodSeconds(rule, customSeconds: (data["basketballPeriodSeconds"]?.value as? Int)) / 60
            let overtime = rule == .custom ? BasketballMatchEngine.validDuration((data["basketballOvertimeSeconds"]?.value as? Int), fallback: 300) / 60 : 5
            return BookingBasketballTiming(ruleSet: rule, periodSeconds: period * 60,
                                           overtimeSeconds: overtime * 60).localizedSummary
        case .footballShootingTraining:
            let data = record.mergedProjectConfiguration
            let raw = (data["footballShootingTrainingScoringMode"]?.value as? String) ?? ""
            let mode = FootballShootingMode(rawValue: raw) ?? .penalty
            return FootballShootingModeDisplay.label(for: mode)
        case .tennis:
            return tennisFormatDescription(record)
        case .pingpong, .badminton:
            return rallyFormatDescription(record)
        case .snooker:
            let data = record.mergedProjectConfiguration
            let frames = intValue(data["maxSets"]) ?? 0
            var parts: [String] = []
            if [1, 3, 5, 7].contains(frames) {
                parts.append(GroupMatchRules.bestOfTitle(maxSets: frames, sport: .billiards))
            } else if frames > 0 {
                parts.append(String.localizedStringWithFormat(
                    NSLocalizedString("billiards_group_snooker_rules", comment: ""), frames))
            }
            if let count = intValue(data["snookerInitialReds"]), count == 6 || count == 10 {
                parts.append("\(count) " + NSLocalizedString("snooker_reds", comment: ""))
            }
            if scoreboardBool(data["isSingles"]) == false {
                var doubles = [scoreboardBool(data["snookerByShot"]) == true
                    ? NSLocalizedString("snooker_by_shot", comment: "")
                    : NSLocalizedString("snooker_by_visit", comment: "")]
                if frames > 1 {
                    doubles.append(scoreboardBool(data["snookerWinnerBreaks"]) == true
                        ? NSLocalizedString("nine_ball_winner_breaks", comment: "")
                        : NSLocalizedString("three_pool_alternate_breaks", comment: ""))
                }
                // The narrow share card keeps the two doubles rules on one row.
                if forShare && !parts.isEmpty {
                    return parts.joined(separator: " · ") + "\n" + doubles.joined(separator: " · ")
                }
                parts += doubles
            }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        case .pickleball:
            return pickleballFormatDescription(record)
        case .archery:
            // 射箭顶部大数字是累计局分，说明行只写「局分制」。
            let label = NSLocalizedString("record_format_archery_set_points", comment: "")
            switch record.mergedProjectConfiguration["competitionFormat"]?.value as? String {
            case "mixed_doubles": return "2V2 · " + label
            case "team": return "3V3 · " + label
            default: return label
            }
        case .softTennis:
            return softTennisFormatDescription(record)
        default:
            return nil
        }
    }

    private static func softTennisFormatDescription(_ record: ScoreboardRecord) -> String {
        let games = intValue(record.mergedProjectConfiguration["softTennisMatchGames"]) == 9 ? 9 : 7
        return String(
            format: NSLocalizedString("record_format_soft_tennis_games", comment: ""), games
        )
    }

    private static func tennisFormatDescription(_ record: ScoreboardRecord) -> String {
        let data = record.mergedProjectConfiguration
        let tieBreakPoints = record.tennisTieBreakPoints == 10 ? 10 : 7
        if record.isTennisTiebreakOnly {
            return NSLocalizedString(
                tieBreakPoints == 10 ? "tennis_scoring_mode_tiebreak_10" : "tennis_scoring_mode_tiebreak_7",
                comment: ""
            )
        }
        let games = intValue(data["gamesPerSet"]) == 4 ? 4 : 6
        let gamesLabel = NSLocalizedString(
            games == 4 ? "tennis_games_per_set_4" : "tennis_games_per_set_6",
            comment: ""
        )
        let tieBreakLabel = NSLocalizedString(
            tieBreakPoints == 10 ? "tennis_format_tiebreak_10" : "tennis_format_tiebreak_7",
            comment: ""
        )
        return "\(tennisSetsLabel(record)) · \(gamesLabel) · \(tieBreakLabel)"
    }

    private static func tennisSetsLabel(_ record: ScoreboardRecord) -> String {
        let data = record.mergedProjectConfiguration
        let maxSets = intValue(data["maxSets"]) ?? 3
        if stringValue(data["matchCompletionMode"]) == "play_all" {
            return String.localizedStringWithFormat(NSLocalizedString("record_format_sets_play_all_tennis", comment: ""), maxSets)
        }
        switch maxSets {
        case 1: return NSLocalizedString("tennis_set_option_best_of_1", comment: "")
        case 3: return NSLocalizedString("tennis_set_option_best_of_3", comment: "")
        case 5: return NSLocalizedString("tennis_set_option_best_of_5", comment: "")
        default: return "\(maxSets)"
        }
    }

    private static func rallyFormatDescription(_ record: ScoreboardRecord) -> String? {
        let data = record.mergedProjectConfiguration
        let defaultMaxSets = record.gameType == .pingpong ? 5 : 3
        let maxSets = intValue(data["maxSets"]) ?? defaultMaxSets
        let defaultPoints = record.gameType == .pingpong ? 11 : 21
        let points = intValue(data["pointsPerSet"]) ?? defaultPoints
        let sets = genericSetsLabel(maxSets: maxSets, completionMode: stringValue(data["matchCompletionMode"]))
        let pointsLabel = String.localizedStringWithFormat(
            NSLocalizedString("record_format_points_per_set", comment: ""),
            points
        )
        return "\(sets) · \(pointsLabel)"
    }

    private static func pickleballFormatDescription(_ record: ScoreboardRecord) -> String? {
        let data = record.mergedProjectConfiguration
        let maxSets = intValue(data["maxSets"]) ?? 3
        let targetScore = intValue(data["targetScore"]) ?? 11
        let sets = genericSetsLabel(maxSets: maxSets, completionMode: stringValue(data["matchCompletionMode"]))
        let scoreLabel = String.localizedStringWithFormat(
            NSLocalizedString("record_format_pickleball_score", comment: ""),
            targetScore
        )
        return "\(sets) · \(scoreLabel)"
    }

    private static func genericSetsLabel(maxSets: Int, completionMode: String?) -> String {
        if completionMode == "play_all" {
            return String.localizedStringWithFormat(NSLocalizedString("record_format_sets_play_all", comment: ""), maxSets)
        }
        switch maxSets {
        case 1: return NSLocalizedString("pingpong_set_option_best_of_1", comment: "")
        case 3: return NSLocalizedString("pingpong_set_option_best_of_3", comment: "")
        case 5: return NSLocalizedString("pingpong_set_option_best_of_5", comment: "")
        case 7: return NSLocalizedString("pingpong_set_option_best_of_7", comment: "")
        default: return "\(maxSets)"
        }
    }

    private static func intValue(_ value: AnyCodable?) -> Int? { (value?.value as? Int) ?? (value?.value as? Double).map(Int.init) ?? (value?.value as? String).flatMap(Int.init) }
    private static func stringValue(_ value: AnyCodable?) -> String? { value?.value as? String }
}

enum RecordSharePolicy {
    /// 仅非训练记录分享卡显示本地化扫码说明。
    static func showsDownloadHint(for gameType: GameType) -> Bool {
        gameType != .basketballTraining && gameType != .footballShootingTraining
    }
}

// MARK: - Match card

/// 战绩分享卡：概览内容（+ 项目专属概览）+ 虚线分隔 + 品牌页脚（应用图标、名称、本地化扫码说明、渠道二维码）。
struct RecordShareCardView: View {
    let record: ScoreboardRecord

    private var douniuModel: DouniuRecordModel? {
        record.gameType == .douniu ? DouniuSession.recordModel(from: record) : nil
    }

    private var threePoolModel: ThreePoolRecordModel? {
        ThreePoolRecordModel(record: record)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 16) {
                RecordOverviewContentView(
                    record: record,
                    forShare: true,
                    suppressParticipantScores: douniuModel != nil,
                    showTimeDivider: false
                )
                FootballRecordReport(record: record, share: true)
                if let douniuModel {
                    DouniuRecordOverviewSection(model: douniuModel, forShare: true)
                } else if let threePoolModel {
                    ThreePoolRecordOverviewSection(model: threePoolModel)
                }
            }
            .padding(.horizontal, Theme.Inset.large)
            .padding(.top, Theme.Inset.large)
            dashedDivider
                .padding(.horizontal, Theme.Inset.large)
                .padding(.vertical, Theme.spacing)
            brandFooter
                .padding(.horizontal, Theme.Inset.large)
                .padding(.bottom, Theme.Inset.large)
        }
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(Theme.padding)
        .background(Theme.backgroundColor)
    }

    private var dashedDivider: some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: size.width, y: 0))
            context.stroke(
                path,
                with: .color(Theme.divider),
                style: StrokeStyle(lineWidth: 1, dash: [4, 4])
            )
        }
        .frame(height: 1)
    }

    private var showsDownloadHint: Bool {
        RecordSharePolicy.showsDownloadHint(for: record.gameType)
    }

    private var brandFooter: some View {
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                appIcon
                    .resizable()
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(appDisplayName)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if showsDownloadHint {
                        Text(RecordShareStrings.downloadHint)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .accessibilityIdentifier("record_share_download_hint")
                    }
                }
                Spacer(minLength: 0)
            }
            qrImage
                .resizable()
                .interpolation(.none)
                .frame(width: 52, height: 52)
                .accessibilityHidden(true)
        }
        .frame(height: 60)
    }

    private var appDisplayName: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (Bundle.main.object(forInfoDictionaryKey: kCFBundleNameKey as String) as? String)
            ?? "iScore"
    }

    private var appIcon: Image {
        if let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
           let files = primary["CFBundleIconFiles"] as? [String],
           let last = files.last,
           let image = UIImage(named: last) {
            return Image(uiImage: image)
        }
        if let image = UIImage(named: "AppIcon") ?? UIImage(named: "AppIcon60x60") {
            return Image(uiImage: image)
        }
        return Image(systemName: "square.grid.2x2")
    }

    private var qrImage: Image {
        if let image = ShareQRCodeRenderer.image(
            message: RecordShareQRCodePolicy.matchCardURL(localization: RecordShareStrings.localization),
            pointSize: 52,
            displayScale: AppScreen.scale
        ) {
            return Image(uiImage: image)
        }
        return Image(systemName: "qrcode")
    }
}

/// Produces a scan-safe QR bitmap at the exact output scale used by the share card.
/// Integer-sized modules and a four-module quiet zone avoid interpolation artifacts.
enum ShareQRCodeRenderer {
    private static let context = CIContext()
    private static let quietZoneModules = 4

    @MainActor
    static func image(message: String, pointSize: CGFloat, displayScale: CGFloat) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(message.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }

        let scale = max(1, displayScale)
        let moduleCount = Int(output.extent.width.rounded())
        let targetPixels = Int((pointSize * scale).rounded(.down))
        let totalModules = moduleCount + quietZoneModules * 2
        let pixelsPerModule = max(1, targetPixels / totalModules)
        let transformed = output.transformed(
            by: CGAffineTransform(scaleX: CGFloat(pixelsPerModule), y: CGFloat(pixelsPerModule))
        )
        guard let codeImage = context.createCGImage(transformed, from: transformed.extent) else {
            return nil
        }

        let codePointSize = CGFloat(moduleCount * pixelsPerModule) / scale
        let codeOrigin = (pointSize - codePointSize) / 2
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        return UIGraphicsImageRenderer(
            size: CGSize(width: pointSize, height: pointSize),
            format: format
        ).image { rendererContext in
            UIColor.white.setFill()
            rendererContext.fill(CGRect(x: 0, y: 0, width: pointSize, height: pointSize))
            rendererContext.cgContext.interpolationQuality = .none
            UIImage(cgImage: codeImage, scale: scale, orientation: .up).draw(
                in: CGRect(
                    x: codeOrigin,
                    y: codeOrigin,
                    width: codePointSize,
                    height: codePointSize
                )
            )
        }
    }
}

// MARK: - Export and system share adaptation

struct RecordShareAnchorKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if !next.isEmpty { value = next }
    }
}

enum RecordSharePresentationError: Error {
    case renderFailed
    case writeFailed
    case presenterUnavailable
    case cancelled
}

@MainActor
enum RecordShareExporter {
    static let cardWidth: CGFloat = 328

    /// Only retry the snapshot. Writing, presenting and analytics run once.
    static func renderWithRetry(_ render: () -> Data?) async throws -> Data? {
        try Task.checkCancellation()
        if let data = render() { return data }
        try await Task.sleep(nanoseconds: 500_000_000)
        try Task.checkCancellation()
        return render()
    }

    /// Shared export interface reused by the record detail page, the game-over dialog
    /// and membership/other surfaces that need the same match card.
    static func makeCardImage(record: ScoreboardRecord, scale: CGFloat? = nil) -> UIImage? {
        let resolvedScale = scale ?? AppScreen.scale
        let renderer = ImageRenderer(
            content: RecordShareCardView(record: record)
                .frame(width: cardWidth)
                .fixedSize(horizontal: false, vertical: true)
        )
        renderer.scale = resolvedScale
        return renderer.uiImage
    }

    static func makeCardPNGData(record: ScoreboardRecord, scale: CGFloat? = nil) -> Data? {
        makeCardImage(record: record, scale: scale)?.pngData()
    }
}

@MainActor
final class RecordShareController: ObservableObject {
    @Published private(set) var isSharing = false

    private var temporaryFileURL: URL?

    /// Presents the system share panel for a record's match card.
    /// - Parameter anchorRect: optional screen-space rect of the triggering button for iPad popover positioning.
    func share(
        recordID: String?,
        record providedRecord: ScoreboardRecord? = nil,
        gameType: GameType,
        source: RecordShareSource,
        anchorRect: CGRect? = nil,
        completion: @escaping (_ outcome: RecordShareOutcome, _ message: String?) -> Void
    ) {
        guard !isSharing else { return }
        isSharing = true
        Task { @MainActor in
            var result: (RecordShareOutcome, String?)
            do {
                let outcome = try await AppAnalytics.trackRecordShareLaunch(source: source, gameType: gameType) {
                    try await self.performShare(
                        recordID: recordID,
                        record: providedRecord,
                        gameType: gameType,
                        anchorRect: anchorRect
                    )
                }
                switch outcome {
                case .shared: result = (.shared, nil)
                case .cancelled: result = (.cancelled, nil)
                case .recordNotReady: result = (.recordNotReady, RecordShareStrings.notReady)
                case .failed: result = (.failed, RecordShareStrings.failed)
                }
            } catch is CancellationError {
                result = (.cancelled, nil)
            } catch {
                result = (.failed, RecordShareStrings.failed)
            }
            self.isSharing = false
            completion(result.0, result.1)
        }
    }

    private func performShare(
        recordID: String?,
        record providedRecord: ScoreboardRecord?,
        gameType: GameType,
        anchorRect: CGRect?
    ) async throws -> RecordShareOutcome {
        let record: ScoreboardRecord?
        if let providedRecord {
            record = providedRecord
        } else if let recordID, !recordID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            record = ScoreboardRecordManager.shared.getRecordById(recordID)
        } else {
            record = nil
        }
        guard let record else { return .recordNotReady }
        if Task.isCancelled { throw CancellationError() }
        let rendered = try await RecordShareExporter.renderWithRetry {
            RecordShareExporter.makeCardImage(record: record)?.pngData()
        }
        guard let data = rendered else { return .failed }
        if Task.isCancelled { throw CancellationError() }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("share_record_\(UUID().uuidString).png")
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            return .failed
        }
        temporaryFileURL = url
        guard let presenter = Self.topPresenter() else {
            cleanupTemporaryFile()
            return .failed
        }
        let presented = await Self.presentActivity(
            items: [url],
            from: presenter,
            anchorRect: anchorRect,
            contentType: "score_record"
        )
        if !presented {
            cleanupTemporaryFile()
            return .failed
        }
        return .shared
    }

    private func cleanupTemporaryFile() {
        if let temporaryFileURL { try? FileManager.default.removeItem(at: temporaryFileURL) }
        temporaryFileURL = nil
    }

    private static func topPresenter() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        guard let window = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first,
              var controller = window.rootViewController else { return nil }
        while let presented = controller.presentedViewController, !presented.isBeingDismissed {
            controller = presented
        }
        return controller
    }

    private static func presentActivity(
        items: [Any],
        from presenter: UIViewController,
        anchorRect: CGRect?,
        contentType: String
    ) async -> Bool {
        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        var didComplete = false
        activity.completionWithItemsHandler = { _, completed, _, error in
            guard !didComplete else { return }
            didComplete = true
            if error != nil {
                AppAnalytics.trackShareFailure(contentType: contentType, errorCategory: "system_share")
            } else if completed {
                AppAnalytics.trackSuccessfulShare(contentType: contentType, method: "system_share_sheet")
            }
        }
        if let pop = activity.popoverPresentationController {
            pop.sourceView = presenter.view
            if let anchorRect, !anchorRect.isEmpty {
                let converted = presenter.view.convert(anchorRect, from: nil)
                pop.sourceRect = converted.isEmpty
                    ? CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
                    : converted
            } else {
                pop.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
            }
            pop.permittedArrowDirections = []
        }
        presenter.present(activity, animated: true)
        return true
    }
}
