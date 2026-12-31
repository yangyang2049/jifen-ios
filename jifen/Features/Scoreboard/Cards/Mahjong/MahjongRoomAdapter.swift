import Foundation
import ScoreCore

struct MahjongRoomRules: Codable, Equatable, Sendable {
    var names: [String]
    var sichuan: Bool
    var base: Int
    var initial: Int
    var cap: Int
    var linear: Bool
    var first: Int
    var stay: Bool
    var rounds: Int
    var kongs: [Int]
}

struct MahjongRoomEvent: Codable, Equatable, Sendable {
    var kind: String
    var winners: [Int]?
    var fans: [Int]?
    var payer: Int?
    var amount: Int?
    var deltas: [Int]?
    var refs: [String]?
    var note: String?
}

struct MahjongRoomTurn: Codable, Equatable, Sendable {
    var hand: Int
    var rotations: Int
    var dealer: Int
    var streak: Int
    var won: [Int]
}

struct MahjongRoomEntry: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var by: Int
    var turn: MahjongRoomTurn
    var event: MahjongRoomEvent
    var delta: [Int]
    var at: Int64
}

struct MahjongRoomSummary: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var code: String
    var ended: Bool
    var sichuan: Bool
    var hand: Int
}

struct MahjongRoomTable: Codable, Equatable, Sendable {
    var rules: MahjongRoomRules
    var scores: [Int]
    var turn: MahjongRoomTurn
    var ledger: [MahjongRoomEntry]
    var ended: Bool
}

struct MahjongRoomDTO: Codable, Equatable, Sendable {
    var id: String
    var code: String
    var scope: String
    var revision: Int
    var seat: Int
    var host: Bool
    var occupied: [Bool]
    var table: MahjongRoomTable
}

struct MahjongRoomCommand: Codable, Equatable, Sendable {
    var op: String
    var id: String?
    var revision: Int?
    var key: String?
    var code: String?
    var event: MahjongRoomEvent?
    var rules: MahjongRoomRules?
    var seat: Int?
}

struct MahjongRoomResponse: Codable, Sendable {
    var scope: String?
    var unchanged: Bool?
    var rooms: [MahjongRoomSummary]?
    var left: Bool?
    var room: MahjongRoomDTO?
    var message: String?
    var code: String?
    // Direct MahjongRoomDTO fields when server returns the room at root
    var id: String?
    var revision: Int?
    var seat: Int?
    var host: Bool?
    var occupied: [Bool]?
    var table: MahjongRoomTable?

    var asRoomView: MahjongRoomDTO? {
        if let room { return room }
        guard let id, let code, let scope, let revision, let seat, let host, let occupied, let table else {
            return nil
        }
        return MahjongRoomDTO(
            id: id, code: code, scope: scope, revision: revision,
            seat: seat, host: host, occupied: occupied, table: table
        )
    }
}

func mahjongJoinCommand(code: String, seat: Int = 0) -> MahjongRoomCommand? {
    let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.count == 6, trimmed.allSatisfy(\.isNumber), (0...3).contains(seat) else {
        return nil
    }
    return seat == 0
        ? MahjongRoomCommand(op: "join", code: trimmed)
        : MahjongRoomCommand(op: "join", code: trimmed, seat: seat)
}

func mahjongRoomSeatLabel(view: MahjongRoomDTO, index: Int) -> String {
    if index == view.seat {
        return view.host
            ? NSLocalizedString("mahjong_room_host_me", value: "房主(我)", comment: "")
            : NSLocalizedString("mahjong_room_me", value: "我", comment: "")
    }
    if index == 0 {
        return NSLocalizedString("mahjong_room_host", value: "房主", comment: "")
    }
    let occupied = index < view.occupied.count && view.occupied[index]
    if view.table.ended {
        return occupied
            ? NSLocalizedString("mahjong_room_seated", value: "已入座", comment: "")
            : NSLocalizedString("mahjong_room_vacant", value: "空位", comment: "")
    }
    return occupied
        ? NSLocalizedString("mahjong_room_seated", value: "已入座", comment: "")
        : NSLocalizedString("mahjong_room_waiting", value: "待加入", comment: "")
}

func mahjongRoomRules(from setup: MahjongSetupResult) -> MahjongRoomRules {
    let roundLimit = mahjongRoundLimit(setup) ?? 0
    return MahjongRoomRules(
        names: setup.playerNames,
        sichuan: setup.ruleset == .sichuanBloodBattle,
        base: setup.baseScore,
        initial: setup.startScore,
        cap: setup.cap.mode == .none ? -1 : setup.cap.value,
        linear: setup.fanModel == .additive,
        first: setup.initialDealerIndex,
        stay: setup.dealerRule != .rotateEachHand,
        rounds: roundLimit / max(1, setup.playerCount),
        kongs: setup.tableOptions.kongs
    )
}

func mahjongRoomEvent(from form: MahjongFormDraft) -> MahjongRoomEvent? {
    let winners = form.winners
    let payer = form.payer
    switch form.action {
    case .discardWin:
        let fans = winners.map { idx -> Int in
            idx < form.winnerFans.count ? (Int(form.winnerFans[idx]) ?? 0) : 0
        }
        return MahjongRoomEvent(kind: "discard", winners: winners, fans: fans, payer: payer)
    case .selfDraw:
        return MahjongRoomEvent(kind: "self", winners: winners, fans: [Int(form.fan) ?? 0])
    case .kong:
        switch form.kongKind {
        case .exposed: return MahjongRoomEvent(kind: "open", winners: winners, payer: payer)
        case .added: return MahjongRoomEvent(kind: "added", winners: winners)
        case .concealed: return MahjongRoomEvent(kind: "hidden", winners: winners)
        }
    case .draw:
        return MahjongRoomEvent(kind: "draw")
    case .adjustment:
        let deltas = form.deltas.map { mahjongParseInteger($0.isEmpty ? "0" : $0, signed: true) ?? 0 }
        return MahjongRoomEvent(kind: "adjust", deltas: deltas, note: form.note)
    case .notenPenalty:
        return MahjongRoomEvent(kind: "ready", winners: winners, payer: payer, amount: Int(form.penaltyAmount ?? "0") ?? 0)
    case .flowerPigPenalty:
        return MahjongRoomEvent(kind: "pig", winners: winners, payer: payer, amount: Int(form.penaltyAmount ?? "0") ?? 0)
    case .kongRefund:
        return MahjongRoomEvent(kind: "refund", refs: form.refunds)
    default:
        return nil
    }
}

private func mahjongActionType(fromRoomKind kind: String) -> MahjongActionType {
    switch kind {
    case "self": return .selfDraw
    case "discard": return .discardWin
    case "open", "added", "hidden": return .kong
    case "ready": return .notenPenalty
    case "pig": return .flowerPigPenalty
    case "refund": return .kongRefund
    case "draw": return .draw
    case "transfer": return .transfer
    default: return .adjustment
    }
}

func mahjongRoomSession(from view: MahjongRoomDTO) -> MahjongSessionState {
    let r = view.table.rules
    let setup = normalizeMahjongSetup(
        MahjongSetupResult(
            ruleset: r.sichuan ? .sichuanBloodBattle : .generic,
            playerCount: 4,
            playerNames: r.names,
            fanModel: r.linear ? .additive : .exponential,
            cap: MahjongCapConfig(mode: r.cap < 0 ? .none : .fan, value: max(0, r.cap)),
            startScore: r.initial,
            baseScore: r.base,
            initialDealerIndex: r.first,
            dealerRule: r.stay ? .dealerWinOrDrawStays : .rotateEachHand,
            matchLength: r.rounds > 0 ? .custom : .free,
            customRounds: r.rounds > 0 ? r.rounds : nil,
            tableOptions: MahjongTableOptions(
                stayOnDraw: r.stay,
                selfMode: .plain,
                kongMode: .fixed,
                kongs: r.kongs,
                color: ""
            )
        ),
        defaultSeatNames: MahjongSetupMemory.localizedDefaultSeats()
    )
    var state = createMahjongSession(setup)
    var running = state.scores
    let ledger = view.table.ledger
    let turn = view.table.turn

    state.ledger = ledger.enumerated().map { index, row in
        for i in 0..<min(running.count, row.delta.count) {
            running[i] += row.delta[i]
        }
        let ev = row.event
        let winners = ev.winners ?? []
        var factors = Array(repeating: 0, count: r.names.count)
        for (pos, seat) in winners.enumerated() where seat < factors.count {
            factors[seat] = (ev.fans != nil && pos < ev.fans!.count) ? ev.fans![pos] : 0
        }
        let isAllOpp = ev.kind == "self" || ev.kind == "added" || ev.kind == "hidden"
        let payerIndexes: [Int] = {
            if let payer = ev.payer { return [payer] }
            if isAllOpp {
                return row.delta.enumerated().compactMap { $0.element < 0 ? $0.offset : nil }
            }
            return []
        }()
        let paymentMode: MahjongPaymentMode? = ev.kind == "open" ? .onePayer
            : ((ev.kind == "added" || ev.kind == "hidden") ? .allOpponents : nil)
        let resolvedAmount: Int = {
            if isAllOpp {
                return row.delta.filter { $0 < 0 }.map { -$0 }.max() ?? 0
            }
            if ev.kind == "discard" || ev.kind == "open" || ev.kind == "transfer" {
                return row.delta.max() ?? 0
            }
            return 0
        }()
        var noteParts: [String] = []
        if let note = ev.note, !note.isEmpty { noteParts.append(note) }
        if row.by >= 0, row.by < r.names.count {
            noteParts.append("\(r.names[row.by])\(NSLocalizedString("mahjong_recorded_suffix", value: "记", comment: ""))")
        }
        let nextHand = (index + 1 < ledger.count ? ledger[index + 1].turn.hand : turn.hand)
        let kongKind: MahjongKongKind? = ev.kind == "open" ? .exposed
            : (ev.kind == "added" ? .added : (ev.kind == "hidden" ? .concealed : nil))

        return MahjongLedgerEntry(
            id: row.id,
            timestamp: row.at,
            actionType: mahjongActionType(fromRoomKind: ev.kind),
            handNumber: row.turn.hand,
            roundOrdinal: row.turn.rotations,
            dealerIndex: row.turn.dealer,
            dealerStreak: row.turn.streak,
            winnerIndexes: winners,
            payerIndexes: payerIndexes,
            kongKind: kongKind,
            paymentMode: paymentMode,
            baseScore: r.base,
            factor: ev.fans?.first ?? 0,
            winnerFactors: ev.kind == "discard" ? factors : nil,
            capUsed: setup.cap,
            fanModelUsed: setup.fanModel,
            resolvedAmount: resolvedAmount,
            deltas: row.delta,
            scoresAfter: running,
            zeroSum: true,
            completesHand: nextHand > row.turn.hand,
            sourceIndex: ev.kind == "open" ? ev.payer : nil,
            refundEntryIds: ev.refs,
            note: noteParts.joined(separator: " · ")
        )
    }

    state.scores = view.table.scores
    state.handNumber = turn.hand
    state.roundOrdinal = turn.rotations
    state.dealerIndex = turn.dealer
    state.dealerStreak = turn.streak
    state.currentHandWinnerIndexes = turn.won
    state.lastDeltas = ledger.last?.delta ?? state.lastDeltas
    state.roundLimitReached = r.rounds > 0 && turn.rotations >= r.rounds * 4
    state.finished = view.table.ended
    state.setup.seatWinds = mahjongSeatWinds(dealerIndex: turn.dealer, playerCount: 4)
    return state
}

// MARK: - Local 20-Table Room Archive (Parity with HarmonyOS MahjongRoomArchive)

actor MahjongRoomArchiveStore {
    static let shared = MahjongRoomArchiveStore()
    private static let maxTables = 20

    private struct ArchiveSlot: Codable {
        var slot: Int
        var id: String
        var code: String
        var ended: Bool
        var sichuan: Bool
        var hand: Int

        var summary: MahjongRoomSummary {
            MahjongRoomSummary(id: id, code: code, ended: ended, sichuan: sichuan, hand: hand)
        }
    }

    private var directoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("MahjongRooms", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func isValidScope(_ scope: String) -> Bool {
        scope.count == 32 && scope.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) }
    }

    private func indexKey(scope: String) -> String {
        "mahjong_room_archive_index_\(scope)"
    }

    private func loadIndex(scope: String) -> [ArchiveSlot] {
        guard isValidScope(scope),
              let data = UserDefaults.standard.data(forKey: indexKey(scope: scope)),
              let slots = try? JSONDecoder().decode([ArchiveSlot].self, from: data) else {
            return []
        }
        return slots.filter { $0.slot >= 0 && $0.slot < Self.maxTables }
    }

    private func fileURL(scope: String, slot: Int) -> URL {
        directoryURL.appendingPathComponent("mahjong_\(scope)_\(slot).json")
    }

    func list(scope: String) -> [MahjongRoomSummary] {
        loadIndex(scope: scope).map(\.summary)
    }

    func load(scope: String, id: String) -> MahjongRoomDTO? {
        guard let item = loadIndex(scope: scope).first(where: { $0.id == id }),
              let data = try? Data(contentsOf: fileURL(scope: scope, slot: item.slot)),
              let view = try? JSONDecoder().decode(MahjongRoomDTO.self, from: data),
              view.id == id, view.scope == scope, view.table.ended else {
            return nil
        }
        return view
    }

    func save(_ view: MahjongRoomDTO) throws {
        guard view.table.ended, !view.table.ledger.isEmpty, isValidScope(view.scope) else { return }
        var entries = loadIndex(scope: view.scope)
        if entries.contains(where: { $0.id == view.id }) { return }
        let slot = entries.count < Self.maxTables ? entries.count : entries[entries.count - 1].slot
        let data = try JSONEncoder().encode(view)
        try data.write(to: fileURL(scope: view.scope, slot: slot), options: .atomic)
        let newSlot = ArchiveSlot(
            slot: slot,
            id: view.id,
            code: view.code,
            ended: true,
            sichuan: view.table.rules.sichuan,
            hand: view.table.turn.hand
        )
        entries.insert(newSlot, at: 0)
        let trimmed = Array(entries.prefix(Self.maxTables))
        let indexData = try JSONEncoder().encode(trimmed)
        UserDefaults.standard.set(indexData, forKey: indexKey(scope: view.scope))
    }
}
