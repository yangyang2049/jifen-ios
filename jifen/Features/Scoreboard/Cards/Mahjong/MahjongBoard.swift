import SwiftUI
import WebKit

enum MahjongEntry: String, Identifiable, CaseIterable {
    case normal, sichuan
    var id: String { rawValue }
    var title: String {
        switch self {
        case .normal: NSLocalizedString("mahjong_mode_normal", value: "普通麻将", comment: "Standard Mahjong")
        case .sichuan: NSLocalizedString("mahjong_mode_sichuan", value: "血战到底", comment: "Sichuan Blood Battle")
        }
    }
    static func roomResource(for language: String) -> String {
        switch language {
        case "zh-Hans", "zh-CN": return "mahjong-room"
        case "zh-Hant", "zh-HK", "zh-TW", "zh-MO": return "mahjong-room-zh-Hant"
        default: return "mahjong-room-en"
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

struct MahjongBoard: View {
    let entry: MahjongEntry
    let close: () -> Void
    @State private var casting = false
    @State private var scanning = false
    @State private var scanned: String?
    @State private var saveFailed = false
    @State private var copyToast: String?
    @State private var copyToastTask: Task<Void, Never>?

    var body: some View {
        MahjongPage(
            entry: entry,
            close: close,
            casting: $casting,
            scanning: $scanning,
            scanned: $scanned,
            saveFailed: $saveFailed,
            onCopy: showCopyToast
        )
            .ignoresSafeArea(.container)
            .background(Theme.backgroundColor.ignoresSafeArea())
            .statusBarHidden()
            .cloudSyncSharingEntryOverlay(respectsSafeArea: true)
            .overlay(alignment: .bottom) {
                if let copyToast {
                    Text(copyToast)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.black.opacity(0.82)))
                        .padding(.bottom, 32)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                        .allowsHitTesting(false)
                }
            }
            .onDisappear { copyToastTask?.cancel() }
            .sheet(isPresented: $casting) { CastConnectionView() }
            .sheet(isPresented: $scanning) {
                QRScanSheet(
                    hint: NSLocalizedString("mahjong_scan_room_qr_hint", value: "扫描麻将房间二维码", comment: ""),
                    prefersPhotoValue: { $0.hasPrefix("JIFEN-MJ:") }
                ) { raw in
                    scanned = raw
                    scanning = false
                }
            }
            .alert(
                NSLocalizedString("mahjong_save_record_failed_title", value: "写入记录失败", comment: ""),
                isPresented: $saveFailed
            ) {
                Button(NSLocalizedString("got_it", value: "知道了", comment: ""), role: .cancel) {}
            } message: {
                Text(NSLocalizedString("mahjong_save_record_failed_message", value: "仍可在麻将的本机战绩中查看本桌流水。", comment: ""))
            }
    }

    private func showCopyToast(_ message: String) {
        copyToastTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            copyToast = message
        }
        copyToastTask = Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.2)) {
                    copyToast = nil
                }
            }
        }
    }
}

private struct MahjongPage: UIViewRepresentable {
    let entry: MahjongEntry
    let close: () -> Void
    @Binding var casting: Bool
    @Binding var scanning: Bool
    @Binding var scanned: String?
    @Binding var saveFailed: Bool
    let onCopy: (String) -> Void

    private var resource: String {
        MahjongEntry.roomResource(for: Bundle.main.preferredLocalizations.first ?? "en")
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.addUserScript(MahjongSetupTheme.script)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-UITestMahjongEphemeral") {
            config.websiteDataStore = .nonPersistent()
        }
        #endif
        config.userContentController.add(context.coordinator, name: "mahjong")
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.scrollView.isScrollEnabled = false
        view.scrollView.contentInsetAdjustmentBehavior = .never
        if let file = Bundle.main.url(forResource: resource, withExtension: "html") {
            var url = URLComponents(url: file, resolvingAgainstBaseURL: false)
            var flags = entry == .sichuan ? "local&sichuan" : "local"
            if PreferencesManager.shared.scoreboardImmersiveEnabled { flags += "&immersive" }
            url?.fragment = flags
            view.loadFileURL(url?.url ?? file, allowingReadAccessTo: file)
        }
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        if let scanned {
            context.coordinator.deliver(["type":"scan", "value":scanned], to:view)
            DispatchQueue.main.async { self.scanned = nil }
        }
    }
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "mahjong")
        coordinator.stopDisplay()
        OrientationLock.shared.unlock()
        view.stopLoading()
    }

    @MainActor final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let owner: MahjongPage
        init(_ owner: MahjongPage) { self.owner = owner }

        private var current: LocalScoreboardDisplayState?
        private var roomAccountRevision: UInt64?
        func stopDisplay() {
            guard current != nil else { return }
            LocalScoreboardSyncCoordinator.shared.unregisterHost()
            current = nil
        }
        private func display(_ payload: Any?) {
            guard let payload, !(payload is NSNull) else { stopDisplay(); return }
            guard JSONSerialization.isValidJSONObject(payload),
                  let data = try? JSONSerialization.data(withJSONObject: payload),
                  let frame = try? JSONDecoder().decode(MahjongDisplayFrame.self, from: data),
                  let snapshot = frame.snapshot() else { return }
            let first = current == nil
            current = snapshot
            if first {
                LocalScoreboardSyncCoordinator.shared.registerHost(
                    snapshot: { [weak self] in self?.current ?? snapshot }, handleIntent: { _ in })
            }
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        private func accountChangedReply(id: Int) -> [String: Any] {
            [
                "id": id,
                "status": 403,
                "data": [
                    "code": "UNAUTHORIZED",
                    "message": NSLocalizedString(
                        "mahjong_account_changed_reopen_the_room",
                        value: "账号已变更，请重新打开房间",
                        comment: ""
                    )
                ]
            ]
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            decisionHandler(action.request.url?.isFileURL == true && action.request.url?.lastPathComponent == owner.resource + ".html" ? .allow : .cancel)
        }
        func deliver(_ reply: [String: Any], to view: WKWebView) {
            guard let data = try? JSONSerialization.data(withJSONObject: reply) else { return }
            let json = String(decoding: data, as: UTF8.self)
            view.evaluateJavaScript("window.mahjongReceive(\(json))", completionHandler: nil)
        }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let web = message.webView, let raw = message.body as? String,
                  let msg = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String:Any] else { return }
            switch msg["type"] as? String {
            case "display": display(msg["snapshot"])
            case "rotate":
                let portrait = web.window?.windowScene?.interfaceOrientation.isPortrait ?? true
                OrientationLock.shared.rotate(to: portrait ? .landscapeRight : .portrait)
            case "capture":
                ScreenshotSaveCoordinator.shared.prepareForCapture()
                ScreenshotSaveCoordinator.shared.captureCurrentWindowAndSubmit()
            case "cast": if current != nil { owner.casting = true }
            case "close": stopDisplay(); owner.close()
            case "scan": owner.scanning = true
            case "copy":
                guard let rawCode = msg["code"] as? String else { return }
                let code = rawCode.trimmingCharacters(in: .whitespacesAndNewlines)
                guard code.count == 6, code.allSatisfy(\.isNumber) else { return }
                UIPasteboard.general.string = code
                VibrationManager.shared.vibrateLight()
                owner.onCopy(NSLocalizedString("scoring_room_copied", value: "已复制房间码", comment: ""))
            case "record":
                do { try MahjongArchive.save(raw) } catch { owner.saveFailed = true }
            case "request":
                guard let id = msg["id"] as? Int, let body = msg["body"] as? [String:Any],
                      let bytes = try? JSONSerialization.data(withJSONObject: body) else { return }
                let op = body["op"] as? String ?? ""
                let inRoomOps: Set<String> = ["poll", "play", "undo", "end", "leave"]
                Task { [weak self, weak web] in
                    guard let self else { return }
                    let currentRevision = await APIClient.shared.authSessionRevision()
                    if inRoomOps.contains(op) {
                        if let expected = self.roomAccountRevision, expected != currentRevision {
                            self.roomAccountRevision = nil
                            if let web { self.deliver(self.accountChangedReply(id: id), to: web) }
                            return
                        }
                        if self.roomAccountRevision == nil {
                            self.roomAccountRevision = currentRevision
                        }
                    } else if ["create", "join", "mine"].contains(op) {
                        self.roomAccountRevision = currentRevision
                    }
                    var reply: [String:Any] = ["id": id]
                    do {
                        let data = try await APIClient.shared.mahjongRoom(bytes)
                        if await APIClient.shared.authSessionRevision() != currentRevision {
                            self.roomAccountRevision = nil
                            if let web { self.deliver(self.accountChangedReply(id: id), to: web) }
                            return
                        }
                        let decoded = try JSONSerialization.jsonObject(with: data)
                        reply["data"] = decoded
                        reply["status"] = 200
                        if op == "leave" || op == "end" || ((decoded as? [String: Any])?["left"] as? Bool == true) {
                            self.roomAccountRevision = nil
                        }
                    } catch APIClientError.server(let status, let code, let text, _) {
                        if await APIClient.shared.authSessionRevision() != currentRevision {
                            self.roomAccountRevision = nil
                            if let web { self.deliver(self.accountChangedReply(id: id), to: web) }
                            return
                        }
                        reply["status"] = status
                        reply["data"] = ["code": code ?? "", "message": text ?? ""]
                        if ["UNAUTHORIZED", "NOT_SEATED", "INVALID_ROOM"].contains(code ?? "") {
                            self.roomAccountRevision = nil
                        }
                    } catch APIClientError.unauthorized, APIClientError.sessionExpired {
                        self.roomAccountRevision = nil
                        if await APIClient.shared.authSessionRevision() != currentRevision {
                            if let web { self.deliver(self.accountChangedReply(id: id), to: web) }
                            return
                        }
                        reply["status"] = 401
                    } catch {
                        if await APIClient.shared.authSessionRevision() != currentRevision {
                            self.roomAccountRevision = nil
                            if let web { self.deliver(self.accountChangedReply(id: id), to: web) }
                            return
                        }
                        reply["status"] = 0
                    }
                    if let web { self.deliver(reply, to: web) }
                }
            default: break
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

private enum MahjongArchive {
    struct Message: Decodable {
        struct Item: Decodable {
            struct Table: Decodable {
                struct Rules: Decodable { let names: [String]; let sichuan: Bool; let initial: Int? }
                struct Entry: Decodable {
                    struct Turn: Decodable { let hand: Int }
                    struct Event: Decodable {
                        let kind: String?
                        let winners: [Int]?
                        let payer: Int?
                        let note: String?
                    }
                    let turn: Turn
                    let text: String
                    let delta: [Int]
                    let at: Double
                    let event: Event
                }
                let rules: Rules
                let scores: [Int]
                let ledger: [Entry]
            }
            let table: Table
            let id: String
            let at: Double
        }
        let item: Item
        let hands: [MahjongRecapHand]?
    }
    static func save(_ raw: String) throws {
        let message = try JSONDecoder().decode(Message.self, from: Data(raw.utf8))
        let item = message.item
        let table = item.table
        guard table.scores.count == 4, table.rules.names.count == 4, !table.ledger.isEmpty else { return }
        let names = table.rules.names
        let players: [[String:Any]] = names.indices.map { ["name":names[$0], "finalScore":table.scores[$0]] }
        let lines = table.ledger.map { e in
            let changes = zip(names, e.delta).map { $0 + " " + ($1 > 0 ? "+" : "") + String($1) }.joined(separator: "　")
            let handLabel = String(
                format: NSLocalizedString("mahjong_hand_number_format", value: "第 %d 手", comment: ""),
                e.turn.hand
            )
            return "\(handLabel) · \(e.text)　" + changes + (e.event.note.map { " · " + $0 } ?? "")
        }
        let end = Date(timeIntervalSince1970: item.at / 1000)
        let start = Date(timeIntervalSince1970: (table.ledger.first?.at ?? item.at) / 1000)
        let activeDuration = Self.activeDuration(
            entryTimestampsMs: table.ledger.map(\.at),
            endTimestampMs: item.at
        )
        var extra: [String:AnyCodable] = ["players": AnyCodable(players), "sichuan": AnyCodable(table.rules.sichuan)]
        if let hands = message.hands, let data = try? JSONEncoder().encode(hands), !hands.isEmpty {
            extra["mahjongHands"] = AnyCodable(String(decoding: data, as: UTF8.self))
            extra["mahjongSeats"] = AnyCodable(names)
        }
        let statEvents = table.ledger.map {
            MahjongLedgerStatEvent(kind: $0.event.kind, winners: $0.event.winners, payer: $0.event.payer)
        }
        if let stats = MahjongPlayerStats.derive(from: statEvents, scores: table.scores, initial: table.rules.initial ?? 0),
           let statsData = try? JSONEncoder().encode(stats) {
            extra["mahjongPlayerStats"] = AnyCodable(String(decoding: statsData, as: UTF8.self))
        }
        let record = ScoreboardRecord(id: "mahjong-" + item.id, gameType: .mahjong,
            startTime: start, endTime: end, duration: activeDuration,
            team1Name:names[0],team2Name:names[1],team1FinalScore:table.scores[0],team2FinalScore:table.scores[1],
            actions:lines,totalScoreChanges:lines.count,
            extraData:extra)
        try ScoreboardRecordManager.shared.saveScoreboardRecord(record)
        ScoreboardRecordsViewModel.shared.refreshRecords()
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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.padding)
        .background(Theme.appCardBackground)
        .cornerRadius(Theme.cornerRadius)
        .accessibilityIdentifier("mahjong_player_stats_card")
    }
}

/// The local HTML is shared with other clients. Supply the iOS palette before
/// painting the first sheet, including both appearances for live OS changes.
@MainActor
enum MahjongSetupTheme {
    static var styleSheet: String {
        let lengths: [(String, CGFloat)] = [
            ("inset", Theme.padding), ("gap", Theme.sm), ("space", Theme.spacing),
            ("tiny", Theme.xs), ("tight", SetupTokens.tight), ("small", SetupTokens.small),
            ("radius", Theme.sm), ("card-radius", Theme.dialogCornerRadius),
            ("title", SetupDialogHeaderMetrics.titleFontSize), ("header", SetupDialogHeaderMetrics.height),
            ("art", SetupDialogHeaderMetrics.iconArtworkSize), ("icon", SetupDialogHeaderMetrics.iconSize),
            ("icon-gap", SetupDialogHeaderMetrics.iconTitleSpacing), ("pencil", Theme.fontH5),
            ("choice", SetupDialogFieldMetrics.choiceHeight), ("label", SetupDialogFieldMetrics.labelSize),
            ("field", SetupDialogFieldMetrics.numberSize), ("detail", SetupTokens.detailSize),
            ("caption", Theme.fontCaption),
            ("body", Theme.fontBody1), ("action", SetupDialogActionMetrics.height),
            ("actions-gap", SetupDialogActionMetrics.spacing), ("cancel", SetupTokens.cancelWidth),
            ("width", Theme.dialogPreferredWidth(role: .setup)),
            ("shadow-blur", SetupTokens.shadowBlur)
        ]
        let metrics = lengths.map { "--setup-\($0.0):\($0.1)px" }.joined(separator: ";")
        let weights = SetupTextWeight.allCases.map { "--setup-\($0):\($0.rawValue)" }.joined(separator: ";")
        let light = palette(.light)
        let dark = palette(.dark)
        return ":root{\(metrics);\(weights);--setup-disabled:\(SetupTokens.disabled);\(light)}@media(prefers-color-scheme:dark){:root{\(dark)}}"
    }

    private static func palette(_ appearance: UIUserInterfaceStyle) -> String {
        let traits = UITraitCollection(userInterfaceStyle: appearance)
        let colors: [(String, Color)] = [
            ("surface", Theme.dialogSurfaceBackground), ("control", Theme.dialogControlBackground),
            ("text", Theme.textPrimary), ("secondary", SetupDialogFieldMetrics.labelColor),
            ("muted", Theme.helperText), ("accent", Theme.primary), ("on-accent", Theme.textOnPrimary),
            ("badge", SetupTokens.indexBackground), ("divider", Theme.divider), ("error", Theme.destructiveText),
            ("scrim", SetupTokens.scrim), ("shadow", SetupTokens.shadow)
        ]
        return colors.map { name, color in
            let ui = UIColor(color).resolvedColor(with: traits)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            ui.getRed(&r, green: &g, blue: &b, alpha: &a)
            let rgb = [r, g, b].map { String(Int(($0 * 255).rounded())) }.joined(separator: ",")
            return "--setup-\(name):rgba(\(rgb),\(a))"
        }.joined(separator: ";")
    }

    // Keep phone layout with the native bridge so a regenerated rules bundle retains it.
    // Use the same width-based button inset for both phone rows, including the row with the cutout.
    static let boardLayout = """
    .board.native .place .face,
    .board.native .place:has(.change:not(:empty)) .face {
      --quick-gap:max(18%,calc(56px + env(safe-area-inset-bottom)),59px);
      --quick-size:min(6.5vw,14vh);
      --name-line:clamp(20px,7vmin,36px);
      --badge-size:clamp(20px,3vh,24px);
      display:grid;grid-template-columns:minmax(0,1fr);grid-template-rows:calc(var(--name-line) + var(--badge-size) + 4px) minmax(0,1fr) auto;
      justify-items:center;align-items:center;row-gap:4px;
      padding:clamp(6px,2vh,20px) 4px calc(var(--quick-gap) + var(--quick-size) + 6px);
      container-type:size
    }
    .board.native .face .name {
      position:static;grid-area:1/1;display:grid;width:100%;grid-template-columns:repeat(2,auto);justify-content:center;
      justify-items:center;gap:4px;align-self:start;line-height:var(--name-line);overflow:visible
    }
    .board.native .face .name span {grid-column:1/-1;min-width:0;max-width:100%}
    .board.native .name small:only-of-type {grid-column:1/-1}
    .board.native .name small {
      width:var(--badge-size);height:var(--badge-size);font-size:calc(var(--badge-size) / 2);line-height:1
    }
    .board.native .score {
      grid-area:2/1;display:grid;place-items:center;align-self:stretch;max-width:100%;
      font-size:min(18vw,calc(36vw / var(--digits)),max(20px,calc(100cqh - var(--name-line) - var(--badge-size) - 18px)));
      line-height:1
    }
    .board.native .face:has(.change:not(:empty)) .score {
      font-size:min(18vw,calc(36vw / var(--digits)),max(20px,calc(100cqh - var(--name-line) - var(--badge-size) - 38px)))
    }
    .board.native .face .change {grid-area:3/1;position:static;transform:none;line-height:1.2}
    .board.native .face .change:empty {display:none}
    .board.native .place:has(.seal) .quick {display:none}
    .board.native .place .seal {
      top:auto;bottom:calc(max(18%,calc(56px + env(safe-area-inset-bottom)),59px) + 5px);
      height:min(34px,10vh,40%);right:10px
    }
    .paper.mj-style .sample-name {flex-direction:column;gap:2px;line-height:1.15;min-height:34px}
    .paper.mj-style .sample-name small {width:18px;height:18px;line-height:1}
    .paper.mj-style .sample div {gap:2px}
    .paper.mj-style .sample strong {font-size:22px;line-height:1.05}
    @media (orientation:portrait) {
      .board.native {--portrait-action-inset:12%}
      .board.native .place .face,.board.native .place:has(.change:not(:empty)) .face {
        --quick-gap:var(--portrait-action-inset);--quick-size:min(12.5vw,56px)
      }
      .board.native .place:nth-child(n) .quick {bottom:var(--portrait-action-inset)}
      .board.native .place:nth-child(-n+2) .face,
      .board.native .place:nth-child(-n+2):has(.change:not(:empty)) .face {padding-top:max(2vh,env(safe-area-inset-top))}
      .board.native .place .seal {bottom:calc(var(--portrait-action-inset) + 5px);height:min(34px,10vw)}
      .board.native .place .score {font-size:min(40vw,calc(70vw / var(--digits)),max(24px,calc(100cqh - var(--name-line) - var(--badge-size) - 22px)))}
      .board.native .place .face:has(.change:not(:empty)) .score {font-size:min(40vw,calc(70vw / var(--digits)),max(24px,calc(100cqh - var(--name-line) - var(--badge-size) - 44px)))}
    }
    @media (orientation:portrait) and (max-width:599px) {
      .board.native {--portrait-action-inset:min(6vw,26px);padding-bottom:72px;box-shadow:inset 0 -72px black}
      .board.native .corner,.board.native .badge {background:transparent}
      .board.native .corner {bottom:11px}
      .board.native .badge {height:44px;bottom:14px}
      .board.native .tiles {grid-template-rows:calc(50% + env(safe-area-inset-top) / 2) minmax(0,1fr)}
      .board.native .place:nth-child(-n+2) .face,
      .board.native .place:nth-child(-n+2):has(.change:not(:empty)) .face {padding-top:calc(2vh + env(safe-area-inset-top))}
    }
    @media (orientation:landscape) and (min-width:540px) and (max-height:619px) {
      .paper.mj-style {width:min(100%,700px)}
      .paper.mj-style h1 {min-height:var(--setup-choice)}
      .paper.mj-style .content {
        display:grid;grid-template-columns:repeat(2,minmax(0,1fr));grid-template-rows:auto minmax(0,1fr);
        column-gap:var(--setup-inset);height:min(54vh,220px);min-height:0;overflow:hidden
      }
      .paper.mj-style .modes {grid-column:1;grid-row:1;margin:var(--setup-tiny) 0}
      .paper.mj-style .content:not(:has(.swatches)) .modes {grid-row:1/3;align-self:center}
      .paper.mj-style .sample {
        grid-column:2;grid-row:1/3;align-self:center;width:100%;height:100%;aspect-ratio:auto;
        min-height:0;margin:0
      }
      .paper.mj-style .swatches {
        grid-column:1;grid-row:2;grid-template-columns:repeat(6,minmax(0,1fr));margin:0;
        overflow-y:auto;padding:var(--setup-small);gap:var(--setup-small);align-content:safe center
      }
      .paper.mj-style .swatch button {width:min(var(--setup-choice),100%,9vh)}
    }
    .code {cursor:pointer;-webkit-tap-highlight-color:transparent}
    .code:active {opacity:.65}
    """

    static var script: WKUserScript {
        let source = """
        (() => {
            const install = () => {
                const node = document.createElement('style')
                node.textContent = '\(styleSheet)\(boardLayout.replacingOccurrences(of: "\n", with: " "))'
                document.documentElement.appendChild(node)
            }
            if (document.documentElement) install()
            else document.addEventListener('DOMContentLoaded', install, {once:true})
            document.addEventListener('click', (event) => {
                const target = event.target && event.target.closest ? event.target.closest('.code') : null
                if (!target) return
                const code = (target.textContent || '').trim()
                if (!/^\\d{6}$/.test(code)) return
                window.webkit?.messageHandlers?.mahjong?.postMessage(JSON.stringify({type:'copy',code}))
            }, true)
        })()
        """
        return WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }
}
