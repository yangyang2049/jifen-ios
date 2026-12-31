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

    var body: some View {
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
        let entryTimestampsMs = session.ledger.map { Double($0.timestamp) }
        let endMs = resolvedEnd.timeIntervalSince1970 * 1000
        let duration = Self.activeDuration(entryTimestampsMs: entryTimestampsMs, endTimestampMs: endMs)

        let chronologicalHands = mahjongLedgerHands(entries: session.ledger, initialNames: initialNames).reversed()
        let recapHands = chronologicalHands.map { hand in
            MahjongRecapHand(hand: hand.handNumber, net: hand.net, scores: hand.total, lines: hand.lines)
        }

        var extra: [String: AnyCodable] = [
            "players": AnyCodable(players),
            "sichuan": AnyCodable(session.setup.ruleset == .sichuanBloodBattle)
        ]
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

    /// 分段累计有效时长：相邻操作间隔超过 10 分钟（600 秒）视为切后台或跨天空闲时段并予以扣除（对齐 H187 / bddd7f7f）。
    static func activeDuration(
        entryTimestampsMs: [Double],
        endTimestampMs: Double,
        maxIdleSeconds: TimeInterval = 600
    ) -> TimeInterval {
        let points = (entryTimestampsMs + [endTimestampMs]).filter { $0.isFinite && $0 > 0 }
        guard points.count >= 2 else { return 0 }
        var total: TimeInterval = 0
        for index in 1..<points.count {
            let gap = (points[index] - points[index - 1]) / 1000
            if gap > 0, gap <= maxIdleSeconds {
                total += gap
            }
        }
        return max(0, total)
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

struct MahjongRecapSection: View {
    let model: MahjongRecap
    let recap: Bool
    @State private var cumulative = false

    var body: some View {
        LazyVStack(spacing: 12) {
            if recap, let stats = model.playerStats {
                playerStatsCard(stats)
            }
            if recap {
                Picker(NSLocalizedString("mahjong_recap_score_mode", value: "分数", comment: ""), selection: $cumulative) {
                    Text(NSLocalizedString("mahjong_recap_hand_net", value: "本手净分", comment: "")).tag(false)
                    Text(NSLocalizedString("mahjong_recap_cumulative", value: "手后累计", comment: "")).tag(true)
                }.pickerStyle(.segmented)
            }
            ForEach(model.hands) { row in
                VStack(alignment: .leading, spacing: 10) {
                    Text(String(
                        format: NSLocalizedString("mahjong_hand_number_format", value: "第 %d 手", comment: ""),
                        row.hand
                    )).font(.headline)
                    if recap {
                        HStack(alignment: .top, spacing: 4) {
                            ForEach(0..<4, id: \.self) { index in
                                let value = cumulative ? row.scores[index] : row.net[index]
                                VStack(spacing: 6) {
                                    Text(model.names[index]).font(.caption).lineLimit(1)
                                    Text((value > 0 && !cumulative ? "+" : "") + String(value))
                                        .font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.5)
                                }.frame(maxWidth: .infinity)
                            }
                        }
                    } else {
                        ForEach(row.lines.indices, id: \.self) { index in
                            if index > 0 { Divider() }
                            Text(row.lines[index]).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.padding).background(Theme.appCardBackground).cornerRadius(Theme.cornerRadius)
            }
        }
    }

    private func playerStatsCard(_ stats: [MahjongPlayerStats]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(NSLocalizedString("mahjong_stats_title", value: "玩家统计", comment: ""))
                .font(.headline)
            HStack(spacing: 4) {
                Text(NSLocalizedString("mahjong_stats_player", value: "玩家", comment: ""))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(NSLocalizedString("mahjong_stats_hu", value: "胡牌", comment: ""))
                    .frame(width: 44, alignment: .trailing)
                Text(NSLocalizedString("mahjong_stats_self_draw", value: "自摸", comment: ""))
                    .frame(width: 44, alignment: .trailing)
                Text(NSLocalizedString("mahjong_stats_deal_in", value: "点炮", comment: ""))
                    .frame(width: 44, alignment: .trailing)
                Text(NSLocalizedString("mahjong_stats_net", value: "净分", comment: ""))
                    .frame(width: 56, alignment: .trailing)
            }
            .font(.caption)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .foregroundStyle(Theme.textSecondary)
            ForEach(stats.indices.sorted { stats[$0].netScore > stats[$1].netScore }, id: \.self) { index in
                let item = stats[index]
                Divider()
                HStack(spacing: 4) {
                    Text(model.names[index])
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(String(item.huCount))
                        .font(.subheadline.monospacedDigit())
                        .frame(width: 44, alignment: .trailing)
                    Text(String(item.selfDrawCount))
                        .font(.subheadline.monospacedDigit())
                        .frame(width: 44, alignment: .trailing)
                    Text(String(item.dealInCount))
                        .font(.subheadline.monospacedDigit())
                        .frame(width: 44, alignment: .trailing)
                    Text((item.netScore > 0 ? "+" : "") + String(item.netScore))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .foregroundStyle(item.netScore > 0 ? Theme.primary : (item.netScore < 0 ? Theme.destructiveText : Theme.textPrimary))
                        .frame(width: 56, alignment: .trailing)
                }
            }
            Text(NSLocalizedString("mahjong_win_stats_help", value: "胡牌次数含自摸，一炮多响只计一次点炮。", comment: ""))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.padding)
        .background(Theme.appCardBackground)
        .cornerRadius(Theme.cornerRadius)
        .accessibilityIdentifier("mahjong_player_stats_card")
    }
}
