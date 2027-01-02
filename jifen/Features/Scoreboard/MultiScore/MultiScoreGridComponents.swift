import SwiftUI
import UIKit

/// 单格只渲染内容，翻页、滑动、点击与长按由外层计分板协调。
struct MultiScorePlayerCell: View {
    let gameType: GameType
    let player: MultiPlayerItem
    let height: CGFloat
    let seatNumber: Int?
    let scoreBottomInset: CGFloat
    let nameInsets: EdgeInsets
    let typographyPreference: ScoreboardTypographyPreference
    let gridStyle: MultiScoreboardStyle
    let backgroundHex: String
    var roundDelta: Int?
    /// 非 nil 表示分页模式的全量名单比分：按全名单预算公共字号上限，跨页不跳字号。
    var pagedRosterScores: [Int]? = nil

    var body: some View {
        GeometryReader { panelGeo in
            let baseNameTopInset = seatNumber == nil ? 12.0 : 28.0
            let nameTopInset = baseNameTopInset + nameInsets.top
            // The grid already gives the first row extra height for its safe
            // area. Typography uses the same content height for every row.
            let contentSize = CGSize(
                width: panelGeo.size.width,
                height: max(1, panelGeo.size.height - nameInsets.top)
            )
            let minimumNameScoreGap: CGFloat = 8
            let typography = ScoreboardTypographyResolver.resolve(
                ScoreboardTypographyLayoutContext(
                    profile: gameType == .uno ? .uno : .multi,
                    containerSize: MultiScorePaging.scoreContentSize(contentSize, bottomInset: scoreBottomInset),
                    nameText: player.name,
                    scoreText: "\(player.score)",
                    secondaryText: "",
                    preference: typographyPreference,
                    horizontalPadding: 12,
                    reservedHeight: gameType == .uno ? 44 : baseNameTopInset + minimumNameScoreGap,
                    isLargeScreen: Theme.usesPadLayout
                )
            )
            let nameScoreGap = max(minimumNameScoreGap, typography.nameToScoreSpacing)
            let customFont = typographyPreference.font.postScriptName
                .flatMap { UIFont(name: $0, size: 100) }
            let scoreSize: CGFloat = {
                guard let pagedRosterScores = pagedRosterScores else { return typography.linkedScoreSize }
                let measureFont = customFont ?? UIFont.systemFont(ofSize: 100, weight: .bold)
                let slotWidth = max(1, panelGeo.size.width - nameInsets.leading - nameInsets.trailing - 16)
                return MultiScorePaging.pagedCommonScoreCeiling(
                    scores: pagedRosterScores,
                    baseCeiling: typography.linkedScoreSize,
                    slotWidth: slotWidth
                ) { text, size in
                    (text as NSString).size(withAttributes: [.font: measureFont.withSize(size)]).width
                }
            }()
            let nameLineHeight = (customFont?.withSize(typography.nameFontSize)
                ?? UIFont.systemFont(ofSize: typography.nameFontSize, weight: .medium)).lineHeight
            let scoreLineHeight = (customFont?.withSize(scoreSize)
                ?? UIFont.systemFont(ofSize: scoreSize, weight: .bold)).lineHeight
            let scoreAreaHeight = panelGeo.size.height - nameTopInset - nameLineHeight
                - nameScoreGap - scoreBottomInset
            // 下移只使用比分区的剩余留白，不侵占姓名或底部悬浮控件的净空。
            let scoreDownshift = min(18, max(0, (scoreAreaHeight - scoreLineHeight - 2) / 2))
            let nameLabel = HStack(spacing: 6) {
                Text(player.name)
                if let roundDelta {
                    Text(MultiRoundText.signed(roundDelta))
                        .font(.system(size: max(12, min(20, typography.nameFontSize * 0.78)), weight: .semibold))
                        .monospacedDigit()
                        .padding(.horizontal, Theme.Inset.chip).padding(.vertical, Theme.Inset.tight)
                        .background(Color(hex: gridStyle.foregroundHex).opacity(0.16), in: Capsule())
                        .layoutPriority(1)
                        .accessibilityIdentifier("multi_round_delta_\(player.id)")
                }
            }
                .font(typographyPreference.font.swiftUIFont(
                    size: typography.nameFontSize,
                    weight: .medium
                ))
                .foregroundColor(Color(hex: gridStyle.foregroundHex))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, Theme.sm)
            let scoreLabel = Text("\(player.score)")
                .font(typographyPreference.font.swiftUIFont(size: scoreSize))
                .sharedScoreSize(scoreSize)
                .foregroundColor(Color(hex: gridStyle.foregroundHex))
                .lineLimit(1)
                .accessibilityIdentifier("multi_score_value_\(player.id)")
            ZStack {
                if let seatNumber {
                    // 分页时的全局席位编号（末页仍是 46～50 号），不写回比赛数据。
                    Text("\(seatNumber)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color(hex: gridStyle.foregroundHex).opacity(0.62))
                        .padding(.top, Theme.Inset.small + nameInsets.top)
                        .padding(.trailing, Theme.sm + nameInsets.trailing)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }

                if gameType == .multiScoreboard {
                    // 姓名独占顶部一行，分数在其下方的剩余区域略向下对齐。
                    // 固定间隔也参与字号预算，放大字号时不会相互覆盖。
                    VStack(spacing: nameScoreGap) {
                        nameLabel
                            .padding(.leading, nameInsets.leading)
                            .padding(.trailing, nameInsets.trailing)
                            .frame(maxWidth: .infinity)
                            .fixedSize(horizontal: false, vertical: true)
                        scoreLabel
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .offset(y: scoreDownshift)
                    }
                    .padding(.top, nameTopInset)
                    .padding(.bottom, scoreBottomInset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    nameLabel
                        .padding(.top, seatNumber == nil ? Theme.spacing : Theme.Inset.panel)
                        .padding(nameInsets)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    scoreLabel
                        .padding(.bottom, scoreBottomInset)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: height)
        .background(Color(hex: backgroundHex))
        .overlay {
            if gridStyle.mode == .solid {
                Rectangle().strokeBorder(Color(hex: gridStyle.foregroundHex).opacity(0.1), lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
        }
    }
}

struct MultiScorePagingControls: View {
    let layout: MultiScorePageLayout
    var compact = false
    let goToPage: (Int) -> Void

    var body: some View {
        HStack(spacing: compact ? 0 : 14) {
            Button {
                goToPage(layout.page - 1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white.opacity(layout.page > 0 ? 1 : 0.3))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(layout.page == 0)
            .accessibilityLabel(NSLocalizedString("multi_score_previous_page", value: "上一页", comment: ""))
            .accessibilityIdentifier("multi_score_previous_page")

            Group {
                if compact {
                    Text("\(layout.page + 1)/\(layout.pageCount)").font(.caption.monospacedDigit())
                        .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                } else {
                    HStack(spacing: 6) {
                        ForEach(0 ..< layout.pageCount, id: \.self) { index in
                            Circle()
                                .fill(Color.white.opacity(index == layout.page ? 0.95 : 0.32))
                                .frame(width: 6, height: 6)
                        }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(pagingDescription(layout))

            Button {
                goToPage(layout.page + 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white.opacity(layout.page + 1 < layout.pageCount ? 1 : 0.3))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(layout.page + 1 >= layout.pageCount)
            .accessibilityLabel(NSLocalizedString("multi_score_next_page", value: "下一页", comment: ""))
            .accessibilityIdentifier("multi_score_next_page")
        }
        .padding(.horizontal, compact ? 0 : Theme.sm)
        .background(Capsule().fill(Color.black.opacity(0.28)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("multi_score_paging_controls")
    }

    private func pagingDescription(_ layout: MultiScorePageLayout) -> String {
        String(
            format: NSLocalizedString(
                "multi_score_page_description",
                value: "第 %d 页，共 %d 页，玩家 %d 至 %d",
                comment: ""
            ),
            layout.page + 1,
            layout.pageCount,
            layout.start + 1,
            layout.start + layout.count
        )
    }
}

struct MultiScoreRosterSheet: View {
    let players: [MultiPlayerItem]
    let onSelect: (Int) -> Void
    @State private var rosterQuery = ""

    var body: some View {
        let query = rosterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = players.enumerated().filter { pair in
            let seat = String(pair.offset + 1)
            guard !query.isEmpty else { return true }
            if seat == query || seat.hasPrefix(query) { return true }
            return pair.element.name.localizedCaseInsensitiveContains(query)
        }

        return VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(Theme.textSecondary)
                TextField(
                    NSLocalizedString("multi_score_find_player", value: "搜索姓名或输入编号", comment: ""),
                    text: $rosterQuery
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("multi_score_find_player_field")
                if !rosterQuery.isEmpty {
                    Button {
                        rosterQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(Theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.md)
            .padding(.vertical, Theme.sm)
            .background(Theme.dialogControlBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(Theme.md)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(matches), id: \.element.id) { index, player in
                        Button {
                            VibrationManager.shared.vibrateSelection()
                            onSelect(index)
                        } label: {
                            HStack(spacing: Theme.sm) {
                                Text("\(index + 1)")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(Theme.textSecondary)
                                    .frame(width: 28, alignment: .trailing)
                                Text(player.name)
                                    .font(.system(size: 16))
                                    .foregroundColor(Theme.textPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                Spacer(minLength: Theme.sm)
                                Text("\(player.score)")
                                    .font(.system(size: 16, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundColor(Theme.textPrimary)
                            }
                            .padding(.horizontal, Theme.md)
                            .frame(height: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("multi_score_roster_row_\(index)")

                        Divider().padding(.leading, Theme.Inset.leadingIcon)
                    }

                    if matches.isEmpty {
                        Text(NSLocalizedString("multi_score_find_player_no_result", value: "没有匹配结果", comment: ""))
                            .font(.system(size: 14))
                            .foregroundColor(Theme.textSecondary)
                            .padding(Theme.lg)
                    }
                }
            }
        }
        .background(Theme.dialogSurfaceBackground)
    }
}
