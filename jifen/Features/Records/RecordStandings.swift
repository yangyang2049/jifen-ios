import Foundation
import RecordCore
import ScoreCore
import UIKit

/// 多人记录名次条目；对齐鸿蒙 `recordStandings.ts`。
struct RecordStanding: Equatable {
    let playerId: Int
    let seatIndex: Int
    let name: String
    let finalScore: Int
    /// 同分共享名次（如 1, 1, 3）。
    let rank: Int
    /// 仅当有效胜者记录打破头名并列时为 true。
    let decided: Bool
}

struct RecordStandingPlayer: Equatable {
    let playerId: Int
    let seatIndex: Int
    let name: String
    let finalScore: Int
}

enum RecordStandings {
    static let mahjongMinPlayerCount = 2
    static let mahjongMaxPlayerCount = 4
    static let mahjongDefaultPlayerCount = 4

    /// 同分共享名次，只有有效的胜者记录才可以打破头名并列。
    static func rankRecordPlayers(
        _ players: [RecordStandingPlayer],
        winnerIds: [Int] = []
    ) -> [RecordStanding] {
        guard !players.isEmpty else { return [] }
        var ordered = players.sorted { lhs, rhs in
            if lhs.finalScore != rhs.finalScore {
                return lhs.finalScore > rhs.finalScore
            }
            return lhs.playerId < rhs.playerId
        }
        let topScore = ordered[0].finalScore
        let tied = ordered.filter { $0.finalScore == topScore }
        let winnerSet = Set(winnerIds)
        let chosen = tied.filter { winnerSet.contains($0.playerId) }
        let decided = !chosen.isEmpty && chosen.count < tied.count
        if decided {
            let remaining = tied.filter { !winnerSet.contains($0.playerId) }
            ordered.replaceSubrange(0..<tied.count, with: chosen + remaining)
        }

        var rank = 1
        var result: [RecordStanding] = []
        result.reserveCapacity(ordered.count)
        for (index, player) in ordered.enumerated() {
            if index > 0 {
                let previous = ordered[index - 1]
                if previous.finalScore != player.finalScore || (decided && index == chosen.count) {
                    rank = index + 1
                }
            }
            result.append(RecordStanding(
                playerId: player.playerId,
                seatIndex: player.seatIndex,
                name: player.name,
                finalScore: player.finalScore,
                rank: rank,
                decided: decided && rank == 1
            ))
        }
        return result
    }

    static func standings(for record: ScoreboardRecord) -> [RecordStanding] {
        let isFinishedResult = record.status == .finished && !record.endedEarly && !record.winnerSuppressed
        if record.gameType == .mahjong {
            let players = mahjongPlayers(extraData: record.extraData, fallbackParticipants: record.displayParticipants)
            return rankRecordPlayers(players)
        }
        let players = extractedPlayers(from: record.extraData, fallbackParticipants: record.displayParticipants)
        guard !players.isEmpty else { return [] }
        let winnerIds: [Int]
        if isFinishedResult {
            winnerIds = resolvedWinnerPlayerIds(record: record, players: players)
        } else {
            winnerIds = []
        }
        return rankRecordPlayers(players, winnerIds: winnerIds)
    }

    /// 麻将摘要的两个队伍字段只是头两个座位，不能据此判断胜者；只有完整人数才返回有效名单。
    static func mahjongPlayers(
        extraData: [String: AnyCodable]?,
        fallbackParticipants: [ScoreboardRecordParticipant] = []
    ) -> [RecordStandingPlayer] {
        let count = resolvedMahjongPlayerCount(extraData: extraData)
        guard count >= mahjongMinPlayerCount, count <= mahjongMaxPlayerCount else { return [] }

        let extracted = extractedPlayers(from: extraData, fallbackParticipants: fallbackParticipants)
        if extracted.count == count, isValidMahjongRoster(extracted, expectedCount: count) {
            return extracted
        }

        if let stats = decodeForeignMahjongStatsPlayers(extraData: extraData),
           stats.count == count, isValidMahjongRoster(stats, expectedCount: count) {
            return stats
        }

        return []
    }

    /// 兼容 iOS 原生 `mahjongHands` 与鸿蒙/云端 `mahjongDraft` / `mahjongLedger` 局数读取。
    static func mahjongHandsPlayed(extraData: [String: AnyCodable]?) -> Int? {
        if let rawHands = extraData?["mahjongHands"]?.value as? String,
           let data = rawHands.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([MahjongRecapHand].self, from: data),
           !decoded.isEmpty {
            return decoded.count
        }
        if let draft = extraData?["mahjongDraft"]?.value as? [String: Any],
           let session = draft["session"] as? [String: Any],
           let handNumber = intValue(session["handNumber"]),
           handNumber > 0 {
            return handNumber - 1
        }
        if let ledger = extraData?["mahjongLedger"]?.value as? [[String: Any]], !ledger.isEmpty {
            return ledger.filter { ($0["completesHand"] as? Bool) == true }.count
        }
        return nil
    }

    /// 从 `extraData["players"]` 提取带 `playerId` 的选手列表，缺失时回退到索引顺序。
    static func extractedPlayers(
        from extraData: [String: AnyCodable]?,
        fallbackParticipants: [ScoreboardRecordParticipant] = []
    ) -> [RecordStandingPlayer] {
        if let rawPlayers = extraData?["players"]?.value {
            let entries: [Any]
            if let array = rawPlayers as? [Any] {
                entries = array
            } else if let array = rawPlayers as? [AnyCodable] {
                entries = array.map(\.value)
            } else {
                entries = []
            }

            var parsed: [RecordStandingPlayer] = []
            for (index, raw) in entries.enumerated() {
                let unwrapped = (raw as? AnyCodable)?.value ?? raw
                let dict: [String: Any]
                if let map = unwrapped as? [String: Any] {
                    dict = map
                } else if let map = unwrapped as? [String: AnyCodable] {
                    dict = map.mapValues(\.value)
                } else {
                    continue
                }
                guard let name = (dict["name"] as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                    !name.isEmpty else { continue }
                let rawScore = dict["finalScore"] ?? dict["score"] ?? 0
                let score = intValue(rawScore) ?? 0
                let playerId = intValue(dict["playerId"]) ?? index
                parsed.append(RecordStandingPlayer(
                    playerId: playerId,
                    seatIndex: index,
                    name: name,
                    finalScore: score
                ))
            }
            if !parsed.isEmpty {
                return parsed
            }
        }

        return fallbackParticipants.enumerated().map { index, participant in
            RecordStandingPlayer(
                playerId: index,
                seatIndex: index,
                name: participant.name,
                finalScore: participant.score
            )
        }
    }

    private static func resolvedWinnerPlayerIds(
        record: ScoreboardRecord,
        players: [RecordStandingPlayer]
    ) -> [Int] {
        let explicit = intArray(record.extraData?["winnerPlayerIds"]?.value)
        if !explicit.isEmpty {
            return explicit
        }
        if let identity = record.resolvedWinnerIdentity,
           case .participant(let index) = identity,
           players.indices.contains(index) {
            return [players[index].playerId]
        }
        return []
    }

    private static func resolvedMahjongPlayerCount(extraData: [String: AnyCodable]?) -> Int {
        if let setup = extraData?["mahjongSetup"]?.value as? [String: Any],
           let count = intValue(setup["playerCount"]) {
            return count
        }
        if let count = intValue(extraData?["playerCount"]?.value) {
            return count
        }
        if let seats = extraData?["mahjongSeats"]?.value as? [String], !seats.isEmpty {
            return seats.count
        }
        if let stats = decodeForeignMahjongStatsPlayers(extraData: extraData), !stats.isEmpty {
            return stats.count
        }
        return mahjongDefaultPlayerCount
    }

    private static func decodeForeignMahjongStatsPlayers(extraData: [String: AnyCodable]?) -> [RecordStandingPlayer]? {
        guard let rawStats = extraData?["mahjongPlayerStats"]?.value as? [Any], !rawStats.isEmpty else {
            return nil
        }
        var players: [RecordStandingPlayer] = []
        for (index, item) in rawStats.enumerated() {
            guard let dict = item as? [String: Any],
                  let name = (dict["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty,
                  let score = intValue(dict["finalScore"]) else {
                return nil
            }
            let playerId = intValue(dict["playerIndex"]) ?? index
            players.append(RecordStandingPlayer(
                playerId: playerId,
                seatIndex: index,
                name: name,
                finalScore: score
            ))
        }
        return players
    }

    private static func isValidMahjongRoster(_ players: [RecordStandingPlayer], expectedCount: Int) -> Bool {
        guard players.count == expectedCount else { return false }
        guard players.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            return false
        }
        return Set(players.map(\.playerId)).count == expectedCount
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let unwrapped = (raw as? AnyCodable)?.value {
            return intValue(unwrapped)
        }
        if let value = raw as? Int { return value }
        if let value = raw as? Int64 { return Int(value) }
        if let value = raw as? Double, value.isFinite { return Int(value) }
        if let value = raw as? String { return Int(value) }
        return nil
    }

    private static func intArray(_ raw: Any?) -> [Int] {
        if let ints = raw as? [Int] { return ints }
        if let array = raw as? [Any] { return array.compactMap(intValue) }
        if let array = raw as? [AnyCodable] { return array.compactMap { intValue($0.value) } }
        return []
    }
}

/// 记录详情的排版辅助逻辑；对齐鸿蒙 `RecordDetailLayout.ts`。
enum RecordDetailLayoutHelper {
    /// 双打记录用斜线连接队员时拆成两行展示；普通队名和不完整旧记录保留原文。
    static func segmentNameLines(
        gameType: GameType,
        scoreCoreGameType: ScoreCore.GameType? = nil,
        name: String,
        competitionFormat: String? = nil
    ) -> [String] {
        let isPaired: Bool = {
            if let scoreCoreGameType {
                switch scoreCoreGameType {
                case .badmintonDoubles, .pingpongDoubles, .pickleballDoubles,
                     .tennisDoubles, .foosballDoubles:
                    return true
                case .badminton, .pingpong, .pickleball, .tennis, .foosball:
                    return false
                default:
                    break
                }
            }
            switch gameType {
            case .archery:
                return competitionFormat == "mixed_doubles"
            case .padel, .softTennis:
                return competitionFormat != "singles"
            case .badminton, .pingpong, .pickleball, .tennis, .foosball:
                return competitionFormat == "doubles"
            default:
                return false
            }
        }()
        guard isPaired else { return [name] }
        let parts = name
            .replacingOccurrences(of: "／", with: "/")
            .split(separator: "/", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty {
            return parts
        }
        return [name]
    }

    /// 分段比分表名称列宽度占比；对齐鸿蒙 `RecordDetailLayout.segmentNameWidth`。
    static func segmentNameWidth(columns: Int) -> CGFloat {
        switch columns {
        case ...3: return 0.44
        case 4: return 0.40
        case 5: return 0.35
        case 6: return 0.30
        default: return 0.27
        }
    }

    struct FittedRecordScoreLayout: Equatable {
        let fontSize: CGFloat
        let gap: CGFloat
        let stacked: Bool
    }

    /// 顶卡比分统一字号缩放与超窄上下堆叠计算；对齐鸿蒙 `RecordDetailLayout.fitRecordScores`。
    static func fitRecordScores(
        availableWidth: CGFloat,
        count: Int,
        dash: Bool,
        preferred: CGFloat,
        widestMeasured: CGFloat
    ) -> FittedRecordScoreLayout {
        guard count > 1 else {
            return FittedRecordScoreLayout(fontSize: preferred, gap: 0, stacked: false)
        }
        let initialGap: CGFloat = (dash && count == 2) ? 40 : 20
        let minGap: CGFloat = 14
        let safeWidth = max(0, availableWidth)
        let safeWidest = max(1, widestMeasured)
        let rawGap = (safeWidth - (safeWidest + 3) * CGFloat(count)) / CGFloat(count - 1)
        let gap = max(minGap, min(initialGap, rawGap))
        let availablePerScore = max(0, (safeWidth - gap * CGFloat(count - 1)) / CGFloat(count))
        let scale = min(1, availablePerScore / safeWidest)
        let fitted = max(12, floor(preferred * scale))
        let stacked = dash && count == 2 && fitted < 20
        return FittedRecordScoreLayout(fontSize: fitted, gap: gap, stacked: stacked)
    }

    /// 实测顶卡比分文本宽度（与 `.system(size:weight:.bold,design:.rounded)` 一致）。
    static func measuredScoreWidth(_ text: String, fontSize: CGFloat) -> CGFloat {
        let base = UIFont.systemFont(ofSize: fontSize, weight: .bold)
        let font: UIFont
        if let descriptor = base.fontDescriptor.withDesign(.rounded) {
            font = UIFont(descriptor: descriptor, size: fontSize)
        } else {
            font = base
        }
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
}
