import Foundation
import RecordCore
import ScoreCore

/// Shared Android/iOS translations use Java's positional string placeholder.
/// Foundation expects an Objective-C object placeholder for Swift strings.
func threePoolLocalizedFormat(_ key: String, _ fallback: String, arguments: [CVarArg]) -> String {
    let format = NSLocalizedString(key, value: fallback, comment: "")
        .replacingOccurrences(of: #"%([0-9]+\$)?s"#, with: "%$1@", options: .regularExpression)
    return String(format: format, arguments: arguments)
}

func threePoolRackEndTitle(_ number: Int) -> String {
    threePoolLocalizedFormat("rotation_over", "第 %1$d 局结束", arguments: [number])
}

extension RotationMatch {
    var isPlayingRematch: Bool {
        !between && end == nil && racks.last?.rematch == true
    }

    var rotationDisplayFields: [String: ScoreboardDisplayValue] {
        var fields: [String: ScoreboardDisplayValue] = [
            "rotationRack": .integer(number),
            "rotationBench": .integer(lineup.bench),
            "rotationBreaker": .integer(lineup.breaker),
            "rotationStart": .integer(Int(start)),
            "rotationRematch": .boolean(isPlayingRematch)
        ]
        if let end { fields["rotationEnd"] = .integer(Int(end)) }
        if between, let winner = racks.last?.winner { fields["rotationWinner"] = .integer(winner) }
        return fields
    }
}

enum ThreePoolMode: String, Codable {
    case race
    case rotation
    case three

    init(raw: String?) {
        switch raw {
        case "rotation": self = .rotation
        case "three": self = .three
        default: self = .race
        }
    }
}

enum ThreePoolRulesCodec {
    static func encode<T: Encodable>(_ value: T) -> String? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func decode<T: Decodable>(_ type: T.Type, from json: String?) -> T? {
        guard let json, let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func jsonValue<T: Encodable>(_ value: T) -> Any? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return (try? JSONDecoder().decode(AnyCodable.self, from: data))?.value
    }

    static func anyCodable<T: Encodable>(_ value: T) -> AnyCodable? {
        jsonValue(value).map { AnyCodable($0) }
    }

    static func fromExtraData<T: Decodable>(_ type: T.Type, extra: [String: AnyCodable]?, key: String) -> T? {
        guard let stored = extra?[key] else { return nil }
        if let json = stored.value as? String {
            return decode(type, from: json)
        }
        let raw: Any
        switch key {
        case "threePoolActions":
            let fields = ["timestamp", "scoreChange", "roundNumber", "team1Score", "team2Score", "team3Score",
                          "threeBall", "threeGroup", "threeSuit", "threeFreeSuit"]
            raw = (stored.value as? [[String: Any]])?.map { repairNumericFields($0, fields: fields) } ?? stored.value
        case "threeEight":
            raw = (stored.value as? [String: Any]).map {
                repairNumericFields($0, fields: ["firstPoints", "runOutPoints", "nextRunOutPoints"])
            } ?? stored.value
        default:
            raw = stored.value
        }
        let data = JSONSerialization.isValidJSONObject(raw)
            ? try? JSONSerialization.data(withJSONObject: raw)
            : try? JSONEncoder().encode(AnyCodable(raw))
        guard let data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// Some earlier builds re-encoded Foundation's boxed zero/one as booleans.
    private static func repairNumericFields(_ fields: [String: Any], fields numericKeys: [String]) -> [String: Any] {
        var result = fields
        if let batch = fields["threeBalls"] as? [Any] {
            result["threeBalls"] = batch.map { value -> Any in
                if let flag = value as? Bool { return flag ? 1 : 0 }
                return value
            }
        }
        for key in numericKeys {
            if let value = result[key] as? Bool { result[key] = value ? 1 : 0 }
        }
        return result
    }
}

enum ThreePoolDraftPolicy {
    /// A suit choice or handoff has no played rack. Do not count it as progress.
    static func hasProgress(mode: ThreePoolMode, rotation: RotationMatch?, three: ThreeEightMatch?) -> Bool {
        switch mode {
        case .rotation: return !(rotation?.racks.isEmpty ?? true)
        case .three:
            guard let three else { return false }
            return (try? three.racks().isEmpty) == false
        case .race: return false
        }
    }
}

struct ThreePoolResumeState: Codable {
    var mode: String
    var names: [String]
    var rotation: RotationMatch?
    var three: ThreeEightMatch?
}

extension ThreePoolResumeState {
    // Rebuild from independently stored actions when the snapshot is missing
    // or belongs to an earlier rack. Never synthesize an empty match.
    static func validated(_ saved: ManualScoreboardResumeState) -> ThreePoolResumeState? {
        let extra = saved.extraData
        let scores = [saved.team1FinalScore, saved.team2FinalScore]
        let actions = ThreePoolRulesCodec.fromExtraData([ThreeAction].self, extra: extra, key: "threePoolActions")
        let snapshot = saved.stateSnapshot.flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
        let mode = ThreePoolRecordDecoder.mode(extraData: extra) ?? ThreePoolMode(raw: snapshot?.mode)
        let storedNames = ThreePoolRecordDecoder.names(extraData: extra)
        let names = storedNames.count == 3 ? storedNames : snapshot?.names ?? []
        guard names.count == 3 else { return nil }
        let start = Int64(saved.startTime.timeIntervalSince1970 * 1000)
        switch mode {
        case .rotation:
            let current = snapshot?.rotation
            if let current, current.id == saved.recordId, current.end == nil, current.names == names,
               current.racks.count == saved.totalScoreChanges, current.racks.allSatisfy({
                   $0.scores.count == 3 && (0..<3).contains($0.winner) && (0..<3).contains($0.loser)
               }), Array(current.scores.prefix(2)) == scores,
               actions == nil || actions == current.actions() {
                return Self(mode: mode.rawValue, names: names, rotation: current)
            }
            guard let actions, actions.count == saved.totalScoreChanges,
                  let match = ThreePoolRotation.restore(id: saved.recordId, start: start, names: names,
                    endTime: nil, finished: false, rules: ThreePoolRecordDecoder.rotationRules(extraData: extra),
                    awaitingNextRack: extra?["rotationAwaitingNextRack"]?.value as? Bool ?? false, actions: actions),
                  match.racks.count == actions.count, Array(match.scores.prefix(2)) == scores else { return nil }
            return Self(mode: mode.rawValue, names: names, rotation: match)
        case .three:
            let current = snapshot?.three
            let useCurrent = current?.id == saved.recordId && current?.end == nil &&
                current?.names == names && current?.shots.count == saved.totalScoreChanges &&
                (actions == nil || actions == current?.shots)
            let shots = useCurrent ? current?.shots : actions
            guard let shots, shots.count == saved.totalScoreChanges,
                  let match = ThreeEightMatch.restore(id: saved.recordId, start: start, names: names,
                    endTime: nil, finished: false,
                    rules: useCurrent ? current?.rules : ThreePoolRecordDecoder.threeEightRules(extraData: extra),
                    shots: shots, number: useCurrent ? current?.number : extra?["threeRack"]?.value as? Int,
                    breaker: useCurrent ? current?.breaker : extra?["threeBreaker"]?.value as? Int,
                    chosenNext: useCurrent ? current?.chosenNext : extra?["threeNextBreaker"]?.value as? Int,
                    draws: useCurrent ? current?.draws : ThreePoolRulesCodec.fromExtraData([[Int]].self, extra: extra, key: "threeDraws"),
                    drawDelayMs: useCurrent ? current?.drawDelayMs : extra?["threeDrawDelayMs"]?.value as? Int64),
                  match.shots.count == shots.count,
                  let totals = try? match.totals(), Array(totals.prefix(2)) == scores else { return nil }
            return Self(mode: mode.rawValue, names: names, three: match)
        case .race: return nil
        }
    }
}

extension SportsSetupResult {
    var threePoolMode: ThreePoolMode {
        ThreePoolMode(raw: billiardsMode)
    }

    /// 三个座位名称：空名回退到默认玩家名，保证统计/记录始终有三席身份。
    var threePoolNames: [String] {
        let raw = [team1Name, team2Name, team3Name ?? ""]
        let fallbacks = DefaultParticipantNames.threePoolPlayerNames
        return raw.enumerated().map { index, value in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? fallbacks[index] : trimmed
        }
    }

    var threePoolRotationRules: BilliardsRotationRules {
        ThreePoolRulesCodec.decode(BilliardsRotationRules.self, from: billiardsRotationRulesJSON) ?? .standard
    }

    var threePoolThreeEightRules: ThreeEightRules {
        ThreePoolRulesCodec.decode(ThreeEightRules.self, from: threeEightRulesJSON) ?? .standard
    }
}

enum ThreePoolRouting {
    static func isThreePool(setupResult: SportsSetupResult?, resumeSessionId: String?) -> Bool {
        if let setupResult {
            return setupResult.threePoolMode != .race
        }
        guard let resumeSessionId, let state = ManualResumeSessionStore.load(recordID: resumeSessionId) else {
            return false
        }
        if ThreePoolRecordDecoder.mode(extraData: state.extraData) != nil { return true }
        if let snapshot = state.stateSnapshot,
           (try? JSONDecoder().decode(ThreePoolResumeState.self, from: snapshot)) != nil {
            return true
        }
        return false
    }
}

/// 从已存记录恢复三人台球设置（供“续赛/再来一场/记录复盘”使用）。
enum ThreePoolRecordDecoder {
    static func displayName(extraData: [String: AnyCodable]?) -> String? {
        switch mode(extraData: extraData) {
        case .rotation:
            return NSLocalizedString("rotation_title", value: "三人车轮战", comment: "")
        case .three:
            let title = NSLocalizedString("trio_title", value: "三人黑八", comment: "")
            guard let rules = threeEightRules(extraData: extraData) else { return title }
            let family = rules.five
                ? NSLocalizedString("trio_five", value: "分组五球", comment: "")
                : NSLocalizedString("trio_suits", value: "花色计分", comment: "")
            return "\(title) · \(family)"
        case .race, nil:
            return nil
        }
    }

    static func mode(extraData: [String: AnyCodable]?) -> ThreePoolMode? {
        guard let extraData else { return nil }
        // 黑八 2V2 双打不是三人玩法，避免被降级成 race 抢占路由/回放。
        if extraData["poolDoubles"] != nil { return nil }
        if extraData["threeEight"] != nil { return .three }
        if extraData["billiardsRotation"] != nil { return .rotation }
        if let raw = extraData["billiardsMode"]?.value as? String, raw != "race", raw != "doubles" {
            return ThreePoolMode(raw: raw)
        }
        return nil
    }

    static func names(extraData: [String: AnyCodable]?) -> [String] {
        guard let raw = extraData?["players"]?.value else { return [] }
        let values = (raw as? [Any]) ?? ((raw as? [AnyCodable])?.map(\.value) ?? [])
        return values.compactMap { value in
            let payload = (value as? AnyCodable)?.value ?? value
            if let dict = payload as? [String: Any] {
                return dict["name"] as? String
            }
            if let dict = payload as? [String: AnyCodable] {
                return dict["name"]?.value as? String
            }
            return nil
        }
    }

    static func rotationRules(extraData: [String: AnyCodable]?) -> BilliardsRotationRules? {
        ThreePoolRulesCodec.fromExtraData(BilliardsRotationRules.self, extra: extraData, key: "billiardsRotation")
    }

    static func threeEightRules(extraData: [String: AnyCodable]?) -> ThreeEightRules? {
        ThreePoolRulesCodec.fromExtraData(ThreeEightRules.self, extra: extraData, key: "threeEight")
    }
}
