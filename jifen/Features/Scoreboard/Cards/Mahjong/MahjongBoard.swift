import PersistenceCore
import ScoreCore
import SwiftUI

enum MahjongEntry: String, Identifiable, CaseIterable {
    case normal, sichuan
    var id: String { rawValue }
    var title: String {
        switch self {
        case .normal: NSLocalizedString("mahjong_mode_normal", value: "普通麻将", comment: "Standard Mahjong")
        case .sichuan: NSLocalizedString("mahjong_mode_sichuan", value: "血战到底", comment: "Sichuan Blood Battle")
        }
    }

    static var available: Bool {
        Locale.current.region?.identifier == "CN" || RecordShareStrings.isSimplifiedChinese
    }
}

struct MahjongCatalog: View {
    let columns: [GridItem]
    let select: (MahjongEntry) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.sectionContentSpacing) {
            SectionTitleView(title: GameType.mahjong.displayName)
            LazyVGrid(columns: columns, spacing: Theme.gridSpacing) {
                ForEach(MahjongEntry.allCases) { entry in
                    Button {
                        VibrationManager.shared.vibrateLight()
                        select(entry)
                    } label: {
                        VStack(spacing: 10) {
                            AppCatalogIcon(gameType: .mahjong, fallbackEmoji: "", size: 44, artworkSize: 56)
                            Text(entry.title).font(SetupTokens.label)
                                .foregroundColor(Theme.textPrimary).gridCardTitleStyle()
                        }
                        .padding(.horizontal, SetupTokens.small).padding(.vertical, Theme.cardPadding - SetupTokens.tight)
                        .frame(maxWidth: .infinity).frame(minHeight: 92)
                        .background(Theme.appCardBackground).cornerRadius(Theme.cornerRadius)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("scoreboard_catalog_mahjong_" + entry.id)
                }
            }
        }
    }
}

/// 根据 Setup 确认结果启动原生本机牌桌或四人在线房间。
struct MahjongLaunchHost: View {
    let target: MahjongLaunchTarget
    let close: () -> Void

    private var entryTransitionGameType: GameType? {
        switch target {
        case .local, .createRoom, .joinRoom:
            return .mahjong
        case .myRooms:
            return nil
        }
    }

    var body: some View {
        Group {
            switch target {
            case .local(let setup):
                MahjongScoreboardView(initialSetup: setup, onClose: close)
            case .createRoom(let setup, let color):
                MahjongRoomView(initialAction: .create(setup), initialColor: color, onClose: close)
            case .joinRoom(let code, let seat, let color):
                MahjongRoomView(initialAction: .join(code: code, seat: seat), initialColor: color, onClose: close)
            case .myRooms(let color):
                MahjongRoomView(initialAction: .mine, initialColor: color, onClose: close)
            }
        }
        .environment(\.scoreboardEntryGameType, entryTransitionGameType)
    }
}

/// 独立入口容器（供 ScoreboardLaunchView 等非 Tab 路径调用），全程原生 SwiftUI。
struct MahjongBoard: View {
    let entry: MahjongEntry
    let close: () -> Void
    @State private var launchTarget: MahjongLaunchTarget? = nil

    var body: some View {
        if let target = launchTarget {
            MahjongLaunchHost(target: target, close: close)
        } else {
            ZStack {
                Theme.backgroundColor.ignoresSafeArea()
                CenteredSetupDialogContainer(onBackdropTap: close) { maxDialogHeight in
                    MahjongSetupDialogView(
                        entry: entry,
                        maxDialogHeight: maxDialogHeight,
                        onLaunch: { target in launchTarget = target },
                        onCancel: close
                    )
                }
            }
        }
    }
}

struct MahjongLedgerStatEvent: Codable, Equatable, Sendable {
    let kind: String?
    let winners: [Int]?
    let payer: Int?
}

struct MahjongPlayerStats: Codable, Equatable, Sendable {
    let huCount: Int
    let selfDrawCount: Int
    let dealInCount: Int
    let netScore: Int

    /// 按真实结构化流水推导每席胡牌、自摸、点炮与净分；一炮多响只计点炮人 1 次点炮。
    static func derive(from events: [MahjongLedgerStatEvent], scores: [Int], initial: Int = 0) -> [MahjongPlayerStats]? {
        guard scores.count == 4, !events.isEmpty, events.allSatisfy({ $0.kind != nil }) else { return nil }
        var hu = [0, 0, 0, 0]
        var selfDraw = [0, 0, 0, 0]
        var dealIn = [0, 0, 0, 0]
        for event in events {
            let uniqueWinners = Array(Set((event.winners ?? []).filter { (0..<4).contains($0) }))
            switch event.kind {
            case "self":
                for winner in uniqueWinners {
                    hu[winner] += 1
                    selfDraw[winner] += 1
                }
            case "discard":
                guard !uniqueWinners.isEmpty else { continue }
                for winner in uniqueWinners {
                    hu[winner] += 1
                }
                if let payer = event.payer, (0..<4).contains(payer) {
                    dealIn[payer] += 1
                }
            default:
                break
            }
        }
        return (0..<4).map {
            MahjongPlayerStats(
                huCount: hu[$0],
                selfDrawCount: selfDraw[$0],
                dealInCount: dealIn[$0],
                netScore: scores[$0] - initial
            )
        }
    }
}

enum MahjongArchive {
    /// 构造麻将战绩或草稿记录（含逐手复盘、玩家统计、有效时长与完整会话快照）。
    static func makeRecord(
        recordID: String,
        session: MahjongSessionState,
        startTime: Date,
        endTime: Date?,
        finished: Bool
    ) -> ScoreboardRecord? {
        let names = session.setup.playerNames
        guard session.scores.count == 4, names.count == 4, !session.ledger.isEmpty else { return nil }
        let players: [[String: Any]] = names.indices.map {
            ["name": names[$0], "finalScore": session.scores[$0]]
        }
        let initialNames = session.initialPlayerNames.count == 4 ? session.initialPlayerNames : names
        let snapshots = mahjongEntryNamesList(ledger: session.ledger, initialNames: initialNames)
        let lines = session.ledger.enumerated().map { idx, entry in
            let rowNames = snapshots[idx]
            let changes = zip(rowNames, entry.deltas)
                .map { $0 + " " + ($1 > 0 ? "+" : "") + String($1) }
                .joined(separator: "　")
            let handLabel = String(
                format: NSLocalizedString("mahjong_hand_number_format", value: "第 %d 手", comment: ""),
                entry.handNumber
            )
            let desc = mahjongLedgerDescription(entry, names: rowNames)
            return "\(handLabel) · \(desc)　\(changes)"
        }
        let resolvedEnd = endTime ?? Date()
        let startMs = startTime.timeIntervalSince1970 * 1000
        let entryTimestampsMs = session.ledger.map { Double($0.timestamp) }
        let endMs = resolvedEnd.timeIntervalSince1970 * 1000
        let backgroundGaps = PlaySessionTracker.shared.backgroundGaps(forRecordID: recordID)
        let activeSegs = Self.activeSegments(
            startTimestampMs: startMs,
            entryTimestampsMs: entryTimestampsMs,
            endTimestampMs: endMs,
            actionCount: lines.count,
            backgroundGaps: backgroundGaps
        )
        let duration = Double(activeSegs.reduce(Int64(0)) { $0 + $1.activeMs }) / 1_000.0

        var handEntries: [Int: [MahjongLedgerEntry]] = [:]
        var handStartNames: [Int: [String]] = [:]
        var runningNames = initialNames
        for entry in session.ledger {
            if handStartNames[entry.handNumber] == nil {
                handStartNames[entry.handNumber] = runningNames
            }
            handEntries[entry.handNumber, default: []].append(entry)
            if let assignment = entry.seatAssignment,
               assignment.seatIndex >= 0, assignment.seatIndex < runningNames.count {
                runningNames[assignment.seatIndex] = assignment.name
            }
        }
        let chronologicalHands = mahjongLedgerHands(entries: session.ledger, initialNames: initialNames).reversed()
        let recapHands = chronologicalHands.map { hand in
            MahjongRecapHand(
                hand: hand.handNumber,
                net: hand.net,
                scores: hand.total,
                lines: hand.lines,
                names: hand.names,
                entries: handEntries[hand.handNumber],
                initialNames: handStartNames[hand.handNumber]
            )
        }

        var extra: [String: AnyCodable] = [
            "players": AnyCodable(players),
            "playerCount": AnyCodable(names.count),
            "sichuan": AnyCodable(session.setup.ruleset == .sichuanBloodBattle)
        ]
        if !activeSegs.isEmpty {
            let lastProgressMs = max(
                Int64(startMs.rounded()),
                Int64((entryTimestampsMs.last ?? startMs).rounded())
            )
            extra["sessionVersion"] = AnyCodable(1)
            extra["lastProgressAt"] = AnyCodable(Double(lastProgressMs))
            extra["playSegments"] = AnyCodable(activeSegs.map { seg -> [String: Any] in
                [
                    "startedAt": Double(seg.startedAt),
                    "endedAt": Double(seg.endedAt),
                    "activeMs": Double(seg.activeMs),
                    "from": seg.from,
                    "to": seg.to
                ]
            })
        }
        if let handsData = try? JSONEncoder().encode(recapHands), !recapHands.isEmpty {
            extra["mahjongHands"] = AnyCodable(String(decoding: handsData, as: UTF8.self))
            extra["mahjongSeats"] = AnyCodable(names)
        }

        let statEvents: [MahjongLedgerStatEvent] = session.ledger.map { entry in
            let kind: String
            switch entry.actionType {
            case .selfDraw: kind = "self"
            case .discardWin: kind = "discard"
            case .kong: kind = "kong"
            case .draw: kind = "draw"
            case .notenPenalty: kind = "ready"
            case .flowerPigPenalty: kind = "pig"
            case .kongRefund: kind = "refund"
            case .transfer: kind = "transfer"
            case .adjustment: kind = "adjust"
            case .seatChange: kind = "seat_change"
            }
            return MahjongLedgerStatEvent(
                kind: kind,
                winners: entry.winnerIndexes,
                payer: entry.payerIndexes.first
            )
        }
        if let stats = MahjongPlayerStats.derive(
            from: statEvents,
            scores: session.scores,
            initial: session.setup.startScore
        ), let statsData = try? JSONEncoder().encode(stats) {
            extra["mahjongPlayerStats"] = AnyCodable(String(decoding: statsData, as: UTF8.self))
        }

        let stateSnapshot = try? JSONEncoder().encode(session)
        return ScoreboardRecord(
            id: recordID,
            gameType: .mahjong,
            startTime: startTime,
            endTime: finished ? resolvedEnd : nil,
            duration: finished ? duration : nil,
            team1Name: names[0],
            team2Name: names[1],
            team1FinalScore: session.scores[0],
            team2FinalScore: session.scores[1],
            actions: lines,
            totalScoreChanges: lines.count,
            extraData: extra,
            stateSnapshot: stateSnapshot,
            status: finished ? .finished : .draft
        )
    }

    /// 原生麻将计分板结束时归档写入 ScoreboardRecord（含逐手复盘、玩家统计与有效时长）。
    @MainActor
    static func saveNative(
        recordID: String,
        session: MahjongSessionState,
        startTime: Date,
        endTime: Date
    ) throws {
        guard let record = makeRecord(recordID: recordID, session: session, startTime: startTime, endTime: endTime, finished: true) else { return }
        try ScoreboardLifecyclePersistence.save(record, finished: true)
        ScoreboardRecordsViewModel.shared.refreshRecords()
    }

    /// 保存进行中牌桌草稿到统一 ResumeSessionRepository，供首页未完赛栏续局。空流水时自动清理草稿。
    @MainActor
    static func saveDraft(
        recordID: String,
        session: MahjongSessionState,
        startTime: Date
    ) {
        guard !session.finished else { return }
        guard let record = makeRecord(recordID: recordID, session: session, startTime: startTime, endTime: nil, finished: false) else {
            removeDraft(recordID: recordID)
            return
        }
        do {
            try ScoreboardLifecyclePersistence.save(record, finished: false)
        } catch {
            ScoreboardPersistenceFailureReporter.report(error, context: "Failed to save mahjong draft \(recordID)")
        }
    }

    @MainActor
    static func removeDraft(recordID: String) {
        guard let sessionID = ManualResumeSessionStore.sessionID(for: recordID) else { return }
        Task {
            try? await ResumeSessionRepository().remove(sessionId: sessionID)
        }
    }

    static func restoreDraft(from saved: ManualScoreboardResumeState) -> MahjongSessionState? {
        guard saved.gameType == .mahjong,
              let data = saved.stateSnapshot,
              let session = try? JSONDecoder().decode(MahjongSessionState.self, from: data),
              !session.finished,
              session.scores.count == 4,
              session.setup.playerNames.count == 4 else {
            return nil
        }
        return session
    }

    /// 分段累计有效时长（对齐 H187 / bddd7f7f）：
    /// 1. 起点计入 `startTime`（首手直接结束也有耗时）。
    /// 2. 先扣除 `PlaySessionTracker` 显式记录的退后台区间；只有当相邻记录点之间
    ///    「未被退后台区间覆盖的剩余活跃跨度」仍超过 10 分钟（如跨天杀进程后恢复）时，
    ///    才把该段空闲整体剔除，避免打 3 分钟 → 退后台 11 分钟 → 打 3 分钟时误抹掉有效时长。
    static func activeDuration(
        startTimestampMs: Double,
        entryTimestampsMs: [Double],
        endTimestampMs: Double,
        backgroundGaps: [PlayBackgroundGap] = [],
        maxIdleSeconds: TimeInterval = 600
    ) -> TimeInterval {
        let segs = activeSegments(
            startTimestampMs: startTimestampMs,
            entryTimestampsMs: entryTimestampsMs,
            endTimestampMs: endTimestampMs,
            actionCount: entryTimestampsMs.count,
            backgroundGaps: backgroundGaps,
            maxIdleSeconds: maxIdleSeconds
        )
        return Double(segs.reduce(Int64(0)) { $0 + $1.activeMs }) / 1_000.0
    }

    static func activeSegments(
        startTimestampMs: Double,
        entryTimestampsMs: [Double],
        endTimestampMs: Double,
        actionCount: Int,
        backgroundGaps: [PlayBackgroundGap] = [],
        maxIdleSeconds: TimeInterval = 600
    ) -> [PlaySegment] {
        let points = ([startTimestampMs] + entryTimestampsMs + [endTimestampMs])
            .filter { $0.isFinite && $0 > 0 }
            .sorted()
        guard let first = points.first, let last = points.last, last > first else { return [] }
        let maxIdleMs = maxIdleSeconds * 1000

        func merge(_ raw: [(start: Double, end: Double)]) -> [(start: Double, end: Double)] {
            let clipped = raw.compactMap { segment -> (start: Double, end: Double)? in
                let start = max(first, segment.start)
                let end = min(last, segment.end)
                return end > start ? (start, end) : nil
            }.sorted { $0.start < $1.start }
            var merged: [(start: Double, end: Double)] = []
            for segment in clipped {
                if let tail = merged.last, segment.start <= tail.end {
                    merged[merged.count - 1].end = max(tail.end, segment.end)
                } else {
                    merged.append(segment)
                }
            }
            return merged
        }

        let explicitGaps = merge(
            backgroundGaps
                .filter { $0.endedAt > $0.startedAt }
                .map { (Double($0.startedAt), Double($0.endedAt)) }
        )
        var excluded = explicitGaps
        for index in 1..<points.count {
            let previous = points[index - 1]
            let current = points[index]
            let rawSpan = current - previous
            guard rawSpan > maxIdleMs else { continue }
            var covered = 0.0
            for gap in explicitGaps {
                let s = max(previous, gap.start)
                let e = min(current, gap.end)
                if e > s { covered += (e - s) }
            }
            if rawSpan - covered > maxIdleMs {
                excluded.append((previous, current))
            }
        }
        let mergedExcluded = merge(excluded)

        var activeIntervals: [(start: Double, end: Double)] = []
        var cursor = first
        for gap in mergedExcluded {
            if gap.start > cursor {
                activeIntervals.append((cursor, gap.start))
            }
            cursor = max(cursor, gap.end)
        }
        if last > cursor {
            activeIntervals.append((cursor, last))
        }
        guard !activeIntervals.isEmpty else { return [] }
        let totalActions = max(0, actionCount)
        // 分隔位置使用原始流水下标。空闲前最后一笔属于上一段，恢复后的首笔属于下一段。
        var nextAction = 0
        return activeIntervals.enumerated().map { idx, interval in
            let from = nextAction
            if idx == activeIntervals.count - 1 {
                nextAction = totalActions
            } else {
                let resumeAt = activeIntervals[idx + 1].start
                while nextAction < min(totalActions, entryTimestampsMs.count),
                      entryTimestampsMs[nextAction] < resumeAt {
                    nextAction += 1
                }
            }
            let s = Int64(interval.start.rounded())
            let e = Int64(interval.end.rounded())
            return PlaySegment(
                startedAt: s,
                endedAt: e,
                activeMs: max(0, e - s),
                from: from,
                to: nextAction
            )
        }
    }
}

struct MahjongDisplayFrame: Decodable {
    let names: [String], scores: [Int], last: [Int], deltas: [Int], won: [Int]
    let hand: Int, dealer: Int, streak: Int, rotations: Int, base: Int, cap: Int
    let sichuan: Bool, ended: Bool, landscape: Bool
    let event: String, color: String
    var selfDraws: [Int]? = nil

    func snapshot() -> LocalScoreboardDisplayState? {
        guard names.count == 4, scores.count == 4, deltas.count == 4, last.count == 4,
              names.indices.contains(dealer), won.allSatisfy(names.indices.contains), hand > 0, base > 0 else { return nil }
        var compact = LocalScoreboardDisplayState(
            gameID: "mahjong",
            title: sichuan ? MahjongEntry.sichuan.title : MahjongEntry.normal.title,
            leftName: names[0], rightName: names[1], leftScore: String(scores[0]), rightScore: String(scores[1]),
            leftDetail: nil, rightDetail: nil, themeID: "default", fontID: "default",
            scoreMultiplier: 1, nameMultiplier: 1, secondaryMultiplier: 1, finished: ended, revision: 0
        )
        let players = names.indices.map {
            ScoreboardDisplayPlayer(id: "player_\($0)", name: names[$0], score: scores[$0], order: $0)
        }
        let winds = names.indices.map { ["east","south","west","north"][($0 - dealer + 4) % 4] }
        let localizedWinds = [
            NSLocalizedString("mahjong_seat_east", value: "东", comment: ""),
            NSLocalizedString("mahjong_seat_south", value: "南", comment: ""),
            NSLocalizedString("mahjong_seat_west", value: "西", comment: ""),
            NSLocalizedString("mahjong_seat_north", value: "北", comment: "")
        ]
        let ordinal = max(0, rotations)
        let round = ordinal < 16
            ? String(
                format: NSLocalizedString("mahjong_wind_round_format", value: "%1$@%2$d局", comment: ""),
                localizedWinds[ordinal / 4],
                ordinal % 4 + 1
            )
            : String(
                format: NSLocalizedString("mahjong_round_number_format", value: "第%d局", comment: ""),
                ordinal + 1
            )
        let sport: [String:ScoreboardDisplayValue] = [
            "mahjongProtocolVersion": .integer(3),
            "mahjongRuleset": .string(sichuan ? "sichuan_blood_battle" : "generic"),
            "mahjongHandNumber": .integer(hand), "mahjongDealerIndex": .integer(dealer),
            "mahjongDealerStreak": .integer(streak), "mahjongSeatWinds": .strings(winds),
            "mahjongRoundLabel": .string(round),
            "mahjongLastDeltas": .integers(last), "mahjongCurrentHandDeltas": .integers(deltas),
            "mahjongLastEventText": .string(event), "mahjongHandWinnerIndexes": .integers(won),
            "mahjongHandSelfDrawIndexes": .integers(won.filter { selfDraws?.contains($0) == true }),
            "mahjongBaseScore": .integer(base), "mahjongMaxFan": .integer(cap),
            "multiGridColumns": .integer(landscape ? 4 : 2),
            "multiGridTileGap": .integer(0), "multiGridOuterPadding": .integer(0), "multiGridLargeScore": .boolean(true)
        ]
        compact.externalState = ScoreboardDisplayState.enriched(compact: compact, layoutKind: .multiGrid,
            orientation: landscape ? .landscape : .portrait, players: players, sportState: sport)
        compact.externalState?.teams = players.map {
            ScoreboardDisplayTeam(id: $0.id, name: $0.name, score: $0.score ?? 0, order: $0.order)
        }
        if let appearance = compact.externalState?.appearance {
            let selected = MultiScoreboardStyle.SolidColor.allCases.first { "#" + $0.hex == color.uppercased() }
            let style = MultiScoreboardStyle(mode: selected == nil ? .colorful : .solid, solidColor: selected ?? .ink)
            compact.externalState?.appearance.style = style.displayStyle(appearance: appearance, players: players)
        }
        return compact
    }
}

struct MahjongRecapHand: Codable, Identifiable {
    let hand: Int
    let net: [Int], scores: [Int], lines: [String]
    /// 该手当时的席位名快照；中途换人后历史手仍按当时名字展示（旧记录缺省回退最终名单）。
    var names: [String]? = nil
    /// 该手的结构化流水；旧记录缺省，仅能回退到 `lines` 文本。
    var entries: [MahjongLedgerEntry]? = nil
    /// 该手第一笔流水之前的席位名，供逐笔事件还原中途换人的名字。
    var initialNames: [String]? = nil
    var id: Int { hand }
}

struct MahjongRecap {
    let names: [String]
    let hands: [MahjongRecapHand]
    let playerStats: [MahjongPlayerStats]?

    init?(record: ScoreboardRecord) {
        guard record.gameType == .mahjong,
              let raw = record.extraData?["mahjongHands"]?.value as? String,
              let seats = record.extraData?["mahjongSeats"]?.value as? [String], seats.count == 4,
              let rows = try? JSONDecoder().decode([MahjongRecapHand].self, from: Data(raw.utf8)),
              !rows.isEmpty, rows.count <= 1000,
              Set(rows.map(\.hand)).count == rows.count,
              rows.allSatisfy({ $0.hand > 0 && $0.net.count == 4 && $0.scores.count == 4 && !$0.lines.isEmpty })
        else { return nil }
        names = seats
        hands = rows
        if let statsRaw = record.extraData?["mahjongPlayerStats"]?.value as? String,
           let decoded = try? JSONDecoder().decode([MahjongPlayerStats].self, from: Data(statsRaw.utf8)),
           decoded.count == 4,
           decoded.allSatisfy({ $0.huCount >= 0 && $0.selfDrawCount >= 0 && $0.dealInCount >= 0 }) {
            playerStats = decoded
        } else {
            playerStats = nil
        }
    }
}

// MARK: - Mahjong Recapped Events

private struct MahjongRecapEventDisplay: Identifiable {
    let id: String
    let title: String
    let details: [String]
    let deltas: [Int]
    let names: [String]
    let timeLabel: String
}

private struct MahjongRecapHandDisplay: Identifiable {
    let hand: Int
    let story: String
    let settlementCount: Int?
    let names: [String]
    let net: [Int]
    let scores: [Int]
    let events: [MahjongRecapEventDisplay]
    let legacyLines: [String]
    var id: Int { hand }
}

private func mahjongRecapKongKindLabel(_ kind: MahjongKongKind?) -> String {
    switch kind {
    case .added: return NSLocalizedString("mahjong_kong_added", value: "补杠", comment: "")
    case .concealed: return NSLocalizedString("mahjong_kong_concealed", value: "暗杠", comment: "")
    case .exposed, .none: return NSLocalizedString("mahjong_kong_exposed", value: "明杠", comment: "")
    }
}

private func mahjongRecapWinKindLabel(_ entry: MahjongLedgerEntry, includeNormal: Bool = false) -> String? {
    let linked = !(entry.linkedKongIds?.isEmpty ?? true)
    switch entry.winKind {
    case .flower:
        return NSLocalizedString("mahjong_win_after_kong", value: "杠上花", comment: "")
    case .rob:
        return linked
            ? NSLocalizedString("mahjong_rob_kong_reversed", value: "抢杠胡(退补杠)", comment: "")
            : NSLocalizedString("mahjong_rob_kong", value: "抢杠胡", comment: "")
    case .after:
        return linked
            ? NSLocalizedString("mahjong_after_kong_transfer", value: "杠上炮(转移)", comment: "")
            : NSLocalizedString("mahjong_after_kong", value: "杠上炮", comment: "")
    case .normal, .none:
        return includeNormal ? NSLocalizedString("mahjong_seal_hu", value: "胡", comment: "") : nil
    }
}

private let mahjongRecapTimeFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm"
    return formatter
}()

private func mahjongRecapOutcome(_ entry: MahjongLedgerEntry, names: [String]) -> String? {
    guard entry.actionType == .selfDraw || entry.actionType == .discardWin else { return nil }
    let winners = entry.winnerIndexes.compactMap { names.indices.contains($0) ? names[$0] : nil }
    guard !winners.isEmpty else { return nil }
    let kind: String
    if entry.actionType == .selfDraw {
        kind = mahjongRecapWinKindLabel(entry) ?? NSLocalizedString("mahjong_stats_self_draw", value: "自摸", comment: "")
    } else {
        kind = mahjongRecapWinKindLabel(entry, includeNormal: true) ?? NSLocalizedString("mahjong_seal_hu", value: "胡", comment: "")
    }
    return "\(winners.joined(separator: "、")) \(kind)"
}

private func mahjongRecapSigned(_ value: Int) -> String {
    value > 0 ? "+\(value)" : String(value)
}

private func mahjongRecapScoreColor(_ value: Int) -> Color {
    if value > 0 { return Theme.primary }
    if value < 0 { return Theme.destructiveText }
    return Theme.textSecondary
}

private func mahjongRecapEventTitle(_ entry: MahjongLedgerEntry, names: [String]) -> String {
    switch entry.actionType {
    case .selfDraw:
        let label = mahjongRecapWinKindLabel(entry) ?? NSLocalizedString("mahjong_stats_self_draw", value: "自摸", comment: "")
        let winners = entry.winnerIndexes.compactMap { names.indices.contains($0) ? names[$0] : nil }
        return winners.isEmpty ? label : "\(label) · \(winners.joined(separator: "、"))"
    case .discardWin:
        let label = mahjongRecapWinKindLabel(entry, includeNormal: true) ?? NSLocalizedString("mahjong_discard_win", value: "点炮胡", comment: "")
        let payers = entry.payerIndexes.compactMap { names.indices.contains($0) ? names[$0] : nil }
        let winners = entry.winnerIndexes.compactMap { names.indices.contains($0) ? names[$0] : nil }
        guard !payers.isEmpty, !winners.isEmpty else { return label }
        return "\(label) · \(payers.joined(separator: "、")) → \(winners.joined(separator: "、"))"
    default:
        return mahjongLedgerDescription(entry, names: names)
    }
}

func mahjongRecapTransferExplanation(_ entry: MahjongLedgerEntry, names: [String]) -> [String] {
    var lines: [String] = []
    let linked = !(entry.linkedKongIds?.isEmpty ?? true)
    let receivers = entry.winnerIndexes
    let payers = entry.payerIndexes
    if !payers.isEmpty, !receivers.isEmpty, linked || receivers.count > 1 {
        for (index, delta) in entry.deltas.enumerated()
        where delta != 0 && !receivers.contains(index) && !payers.contains(index) {
            let name = names.indices.contains(index) ? names[index] : ""
            lines.append(
                NSLocalizedString("mahjong_action_kong_refund", value: "退杠分", comment: "")
                    + " · \(name) \(mahjongRecapSigned(delta))"
            )
        }
    }
    if entry.baseScore > 0,
       entry.actionType == .discardWin || entry.actionType == .selfDraw,
       !linked,
       let fanModel = entry.fanModelUsed,
       (entry.refundEntryIds?.isEmpty ?? true),
       !payers.isEmpty,
       receivers.count == 1 {
        let winner = receivers[0]
        guard entry.deltas.indices.contains(winner) else { return lines }
        let paid = entry.deltas[winner]
        if paid > 0 {
            let unit = paid / payers.count
            let totalFactor: Int = {
                if let breakdown = entry.winFanBreakdowns?.first(where: { $0.winnerIndex == winner }) {
                    return breakdown.baseFactor + breakdown.kongFactor
                }
                if let winnerFactors = entry.winnerFactors, winner < winnerFactors.count {
                    return winnerFactors[winner]
                }
                return entry.factor
            }()
            let cap = entry.capUsed ?? MahjongCapConfig(mode: .none, value: 0)
            guard let current = mahjongFanWeight(fanModel, factor: totalFactor, cap: cap),
                  unit % entry.baseScore == 0 else { return lines }
            let expectedWeight = unit / entry.baseScore
            if expectedWeight != current {
                // 旧累加番先按番数封顶，再加一，最后按倍数封顶。只解释实际支付完全吻合的旧流水。
                guard fanModel == .additive, entry.winFanBreakdowns == nil else { return lines }
                let tier = cap.mode == .fan ? min(totalFactor, max(0, cap.value)) : totalFactor
                let legacy = cap.mode == .multiplier && cap.value > 0 ? min(tier + 1, cap.value) : tier + 1
                guard expectedWeight == legacy else { return lines }
            }
            // 仅当每家支付严格等于 底分 × 番型倍率（无自摸加底/庄家翻倍附加项）时输出简明乘式，避免误导。
            if unit > 0,
               unit * payers.count == paid,
               payers.allSatisfy({ entry.deltas.indices.contains($0) && entry.deltas[$0] == -unit }) {
                let baseLabel = NSLocalizedString("mahjong_base_score", value: "底分", comment: "")
                var formula = "\(baseLabel) \(entry.baseScore) × \(expectedWeight)"
                if payers.count > 1 { formula += " × \(payers.count)" }
                formula += " = \(paid)"
                lines.append(formula)
            }
        }
    }
    return lines
}

private func mahjongRecapEventDetails(_ entry: MahjongLedgerEntry, names: [String]) -> [String] {
    var details: [String] = []
    if entry.actionType == .kong {
        let kindLabel = mahjongRecapKongKindLabel(entry.kongKind)
        if let source = entry.sourceIndex, names.indices.contains(source) {
            details.append(String(
                format: NSLocalizedString("mahjong_ledger_source_kong", value: "%1$@点杠 · %2$@", comment: ""),
                names[source],
                kindLabel
            ))
        } else {
            details.append(kindLabel)
        }
        if !entry.deltas.contains(where: { $0 != 0 }) {
            details.append(NSLocalizedString("mahjong_no_points", value: "不计分", comment: ""))
        }
        if let fan = entry.kongFanAwarded, fan > 0 {
            details.append(String(
                format: NSLocalizedString("mahjong_record_kong_fan", value: "记杠番 +%1$d", comment: ""),
                fan
            ))
        }
    }
    if entry.actionType == .selfDraw || entry.actionType == .discardWin {
        if let breakdowns = entry.winFanBreakdowns, !breakdowns.isEmpty {
            for item in breakdowns {
                let name = names.indices.contains(item.winnerIndex) ? names[item.winnerIndex] : ""
                if item.kongFactor > 0 {
                    details.append(String(
                        format: NSLocalizedString("mahjong_record_win_fan", value: "%1$@：基础 %2$d 番 + 杠 %3$d 番 = %4$d 番", comment: ""),
                        name,
                        item.baseFactor,
                        item.kongFactor,
                        item.baseFactor + item.kongFactor
                    ))
                } else {
                    details.append(String(
                        format: NSLocalizedString("mahjong_record_total_fan", value: "%1$@：%2$d 番", comment: ""),
                        name,
                        item.baseFactor
                    ))
                }
            }
        } else {
            for index in entry.winnerIndexes where names.indices.contains(index) {
                let factor: Int
                if let winnerFactors = entry.winnerFactors, index < winnerFactors.count {
                    factor = winnerFactors[index]
                } else {
                    factor = entry.factor
                }
                details.append(String(
                    format: NSLocalizedString("mahjong_record_total_fan", value: "%1$@：%2$d 番", comment: ""),
                    names[index],
                    factor
                ))
            }
        }
        if let cap = entry.capUsed, cap.mode == .fan {
            let capped: Bool
            if let breakdowns = entry.winFanBreakdowns, !breakdowns.isEmpty {
                capped = breakdowns.contains { $0.baseFactor + $0.kongFactor > cap.value }
            } else {
                capped = entry.winnerIndexes.contains { index in
                    let factor = (entry.winnerFactors != nil && index < entry.winnerFactors!.count)
                        ? entry.winnerFactors![index]
                        : entry.factor
                    return factor > cap.value
                }
            }
            if capped {
                details.append(NSLocalizedString("mahjong_capped_suffix", value: "已封顶", comment: ""))
            }
        }
    }
    details.append(contentsOf: mahjongRecapTransferExplanation(entry, names: names))
    if !entry.note.isEmpty { details.append(entry.note) }
    return details
}

extension MahjongRecapHand {
    fileprivate func display(defaultNames: [String]) -> MahjongRecapHandDisplay {
        let fallbackNames = names?.count == 4 ? names! : defaultNames
        guard let entries, !entries.isEmpty else {
            return MahjongRecapHandDisplay(
                hand: hand,
                story: "",
                settlementCount: nil,
                names: fallbackNames,
                net: net,
                scores: scores,
                events: [],
                legacyLines: lines
            )
        }
        let startNames = initialNames?.count == 4 ? initialNames! : fallbackNames
        let snapshots = mahjongEntryNamesList(ledger: entries, initialNames: startNames)
        var settlementCount = 0
        var outcomes: [String] = []
        let events = entries.enumerated().map { index, entry -> MahjongRecapEventDisplay in
            let eventNames = index < snapshots.count ? snapshots[index] : startNames
            if entry.deltas.contains(where: { $0 != 0 }) { settlementCount += 1 }
            if let outcome = mahjongRecapOutcome(entry, names: eventNames) {
                outcomes.append(outcome)
            }
            let timestamp = Double(entry.timestamp) / 1000
            return MahjongRecapEventDisplay(
                id: entry.id.isEmpty ? "\(hand)-\(index)-\(entry.timestamp)" : entry.id,
                title: mahjongRecapEventTitle(entry, names: eventNames),
                details: mahjongRecapEventDetails(entry, names: eventNames),
                deltas: entry.deltas,
                names: eventNames,
                timeLabel: mahjongRecapTimeFormatter.string(from: Date(timeIntervalSince1970: timestamp))
            )
        }
        return MahjongRecapHandDisplay(
            hand: hand,
            story: outcomes.joined(separator: " · "),
            settlementCount: settlementCount,
            names: fallbackNames,
            net: net,
            scores: scores,
            events: events,
            legacyLines: lines
        )
    }
}

private struct MahjongRecapFlowLayout: Layout {
    var spacing: CGFloat = 12
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth.isFinite ? maxWidth : max(0, x - spacing), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// Header and player rows share the same widths even when a name or number grows.
private struct MahjongStatsRow: Layout {
    private let fractions: [CGFloat] = [0.32, 0.15, 0.15, 0.15, 0.23]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 320
        let heights = zip(subviews, fractions).map { cell, fraction in
            cell.sizeThatFits(ProposedViewSize(width: width * fraction, height: nil)).height
        }
        return CGSize(width: width, height: heights.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (cell, fraction) in zip(subviews, fractions) {
            let width = bounds.width * fraction
            cell.place(at: CGPoint(x: x + width / 2, y: bounds.midY), anchor: .center,
                       proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width
        }
    }
}

struct MahjongRecapSection: View {
    let model: MahjongRecap
    let recap: Bool
    var onOpenTimeline: ((Int) -> Void)? = nil
    @State private var selectedStatsSeat: Int?
    @State private var cumulative = false
    @State private var openedHand: Int? = nil
    @State private var expandedEventKey: String? = nil

    private var hands: [MahjongRecapHandDisplay] {
        model.hands.map { $0.display(defaultNames: model.names) }
    }

    var body: some View {
        LazyVStack(spacing: Theme.spacing) {
            if recap {
                if let stats = model.playerStats {
                    playerStatsCard(stats)
                }
                handHistoryCard
            } else {
                ForEach(hands) { hand in
                    timelineHandCard(hand)
                        .id("mahjong_timeline_hand_\(hand.hand)")
                }
            }
        }
    }

    private func handTitle(_ hand: Int) -> String {
        String(
            format: NSLocalizedString("mahjong_hand_number_format", value: "第 %d 手", comment: ""),
            hand
        )
    }

    private var handHistoryCard: some View {
        let rows = hands
        return VStack(alignment: .leading, spacing: 10) {
            Text(NSLocalizedString("mahjong_fix_hand_history", value: "逐手复盘", comment: ""))
                .font(.headline)
            Text(NSLocalizedString("mahjong_fix_tap_hint", value: "点击手卡查看逐笔明细", comment: ""))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            Picker(NSLocalizedString("mahjong_recap_score_mode", value: "分数", comment: ""), selection: $cumulative) {
                Text(NSLocalizedString("mahjong_recap_hand_net", value: "本手净分", comment: "")).tag(false)
                Text(NSLocalizedString("mahjong_recap_cumulative", value: "手后累计", comment: "")).tag(true)
            }
            .pickerStyle(.segmented)
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, hand in
                if index > 0 { Divider() }
                Button {
                    openedHand = hand.hand
                    expandedEventKey = nil
                    onOpenTimeline?(hand.hand)
                } label: {
                    handSummaryRow(hand)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("mahjong_record_hand_\(hand.hand)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.padding)
        .background(Theme.appCardBackground)
        .cornerRadius(Theme.cornerRadius)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mahjong_hand_history_card")
    }

    private func handSummaryRow(_ hand: MahjongRecapHandDisplay) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(handTitle(hand.hand))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                if !hand.story.isEmpty {
                    Text(hand.story)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if let count = hand.settlementCount {
                    Text(count > 0
                         ? String(format: NSLocalizedString("mahjong_ledger_count_fmt", value: "%d 笔", comment: ""), count)
                         : NSLocalizedString("mahjong_fix_no_transfers", value: "无收付", comment: ""))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            if cumulative || (hand.settlementCount ?? 1) > 0 {
                HStack(alignment: .top, spacing: 4) {
                    ForEach(0..<4, id: \.self) { index in
                        let value = cumulative ? hand.scores[index] : hand.net[index]
                        VStack(spacing: 2) {
                            Text(hand.names[index])
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)
                            Text((value > 0 && !cumulative ? "+" : "") + String(value))
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(mahjongRecapScoreColor(value))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func timelineHandCard(_ hand: MahjongRecapHandDisplay) -> some View {
        let opened = openedHand == hand.hand
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                openedHand = opened ? nil : hand.hand
                expandedEventKey = nil
            } label: {
                HStack(spacing: 6) {
                    Text(handTitle(hand.hand))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    if !hand.story.isEmpty {
                        Text(hand.story)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .rotationEffect(.degrees(opened ? 180 : 0))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .padding(.vertical, Theme.padding)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("mahjong_record_timeline_hand_\(hand.hand)")
            if opened {
                if hand.events.isEmpty {
                    ForEach(hand.legacyLines.indices, id: \.self) { index in
                        Divider()
                        Text(hand.legacyLines[index])
                            .font(.subheadline)
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, Theme.spacing)
                    }
                } else {
                    ForEach(Array(hand.events.enumerated()), id: \.element.id) { eventIndex, event in
                        Divider()
                        eventRow(event, eventIndex: eventIndex)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.padding)
        .background(Theme.appCardBackground)
        .cornerRadius(Theme.cornerRadius)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mahjong_record_timeline_hand_card_\(hand.hand)")
    }

    private func eventRow(_ event: MahjongRecapEventDisplay, eventIndex: Int) -> some View {
        let expanded = expandedEventKey == event.id
        return Button {
            guard !event.details.isEmpty else { return }
            expandedEventKey = expanded ? nil : event.id
        } label: {
            HStack(alignment: .top, spacing: 0) {
                Text(event.timeLabel)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 42, alignment: .leading)
                    .padding(.top, Theme.Inset.tight)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top, spacing: 6) {
                        Text(event.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.textPrimary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !event.details.isEmpty {
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Theme.textSecondary)
                                .rotationEffect(.degrees(expanded ? 180 : 0))
                                .padding(.top, Theme.Inset.tight)
                        }
                    }
                    if event.deltas.contains(where: { $0 != 0 }) {
                        MahjongRecapFlowLayout(spacing: 12, lineSpacing: 4) {
                            ForEach(event.deltas.indices, id: \.self) { player in
                                if event.deltas[player] != 0 {
                                    HStack(spacing: 4) {
                                        Text(event.names.indices.contains(player) ? event.names[player] : "")
                                            .font(.footnote)
                                            .foregroundStyle(Theme.textPrimary)
                                            .lineLimit(1)
                                        Text(mahjongRecapSigned(event.deltas[player]))
                                            .font(.footnote.weight(.semibold))
                                            .foregroundStyle(mahjongRecapScoreColor(event.deltas[player]))
                                    }
                                }
                            }
                        }
                    }
                    if expanded && !event.details.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(event.details.indices, id: \.self) { index in
                                Text(event.details[index])
                                    .font(.footnote)
                                    .foregroundStyle(Theme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(.horizontal, Theme.spacing)
                        .padding(.vertical, Theme.sm)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.backgroundColor)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
            .contentShape(Rectangle())
            .padding(.vertical, Theme.spacing)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mahjong_record_event_\(eventIndex)_\(event.id)")
    }

    private func playerStatsCard(_ stats: [MahjongPlayerStats]) -> some View {
        let net = NSLocalizedString("mahjong_stats_net", value: "净分", comment: "")
        let seats = stats.indices.sorted { stats[$0].netScore > stats[$1].netScore }
        return VStack(alignment: .leading, spacing: 0) {
            Text(NSLocalizedString("mahjong_stats_title", value: "本场统计", comment: ""))
                .font(.headline).padding(.bottom, Theme.Inset.field)
            MahjongStatsRow {
                Text(NSLocalizedString("mahjong_stats_player", value: "玩家", comment: ""))
                    .padding(.leading, Theme.Inset.control).frame(maxWidth: .infinity, alignment: .leading)
                Text(NSLocalizedString("mahjong_stats_hu", value: "胡牌", comment: ""))
                Text(NSLocalizedString("mahjong_stats_self_draw", value: "自摸", comment: ""))
                Text(NSLocalizedString("mahjong_stats_deal_in", value: "点炮", comment: ""))
                Text(net)
            }
            .font(.footnote.weight(.medium)).lineLimit(2).minimumScaleFactor(0.75)
            .multilineTextAlignment(.center).foregroundStyle(Theme.textSecondary)
            .padding(.vertical, Theme.xs).frame(minHeight: 34)
            .background(Theme.inputFieldBackground, in: RoundedRectangle(cornerRadius: 8))
            ForEach(seats, id: \.self) { index in
                playerStatsRow(stats[index], seat: index, netLabel: net,
                               rank: 1 + stats.filter { $0.netScore > stats[index].netScore }.count)
                Divider()
            }
            Text(NSLocalizedString("mahjong_win_stats_help", value: "胡牌次数含自摸，一炮多响只计一次点炮。", comment: ""))
                .font(.caption).foregroundStyle(Theme.textSecondary).padding(.top, Theme.Inset.control)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.padding)
        .background(Theme.appCardBackground)
        .cornerRadius(Theme.cornerRadius)
        .accessibilityIdentifier("mahjong_player_stats_card")
    }

    @ViewBuilder
    private func playerStatsRow(_ item: MahjongPlayerStats, seat: Int, netLabel: String, rank: Int) -> some View {
        let name = model.names[seat]
        let score = mahjongRecapSigned(item.netScore)
        let rankText = String(format: NSLocalizedString("mahjong_stats_rank", value: "第 %d 名", comment: ""), rank)
        MahjongStatsRow {
            Button {
                selectedStatsSeat = selectedStatsSeat == seat ? nil : seat
            } label: {
                HStack(spacing: 7) {
                    Circle().fill(Color(hex: ["F59E0B", "3B82F6", "22C55E", "A855F7"][seat]))
                        .frame(width: 7, height: 7)
                    Text(verbatim: name).font(.subheadline.weight(.medium)).minimumScaleFactor(1)
                }
                .padding(.leading, Theme.Inset.control).padding(.trailing, Theme.Inset.tight)
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(Text(verbatim: name + " " + rankText))
            Text(String(item.huCount))
            Text(String(item.selfDrawCount))
            Text(String(item.dealInCount))
            Text(score).font(.callout.weight(.semibold).monospacedDigit())
                .foregroundStyle(mahjongRecapScoreColor(item.netScore))
        }
        .font(.subheadline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.5)
        if selectedStatsSeat == seat {
            Text(verbatim: "\(rankText)　\(name)　\(netLabel) \(score)")
                .font(.footnote).foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, Theme.Inset.control).padding(.bottom, Theme.Inset.control)
        }
    }
}
