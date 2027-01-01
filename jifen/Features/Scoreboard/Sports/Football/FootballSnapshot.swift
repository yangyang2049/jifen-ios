import Foundation
import RecordCore
import ScoreCore

/// Keep the existing clock token readable by older versions. The additional
/// component is encoded so arbitrary player names cannot split snapshot fields.
enum FootballSnapshot {
    static func annotation(team: RecordTeam, period: Int, elapsed: Int, event: FootballEvent?) -> String? {
        guard let clock = FootballClockAnnotation.encode(period: period, elapsedSeconds: elapsed) else { return nil }
        let payload = event.flatMap { try? JSONEncoder().encode($0).base64EncodedString() } ?? "-"
        return "\(clock)|\(team.rawValue)|\(payload)"
    }

    /// Keep edits in the local undo timeline, but export only the corrected goal
    /// at its original time. Never replay a correction as another scoring action.
    static func resolved(_ actions: [String]) -> [String] {
        var result: [String] = []
        for raw in actions {
            guard raw.contains("|snapshot|football_edit|") else { result.append(raw); continue }
            let edit = raw.components(separatedBy: "|")
            guard edit.count == 7, let index = Int(edit[5]), result.indices.contains(index),
                  let original = parse(result[index]), original.footballEvent?.kind.scores == true,
                  let data = Data(base64Encoded: edit[6]),
                  let event = try? JSONDecoder().decode(FootballEvent.self, from: data),
                  event.kind.scores else { continue }
            var fields = result[index].components(separatedBy: "|")
            fields[7] = edit[6]
            result[index] = fields.joined(separator: "|")
        }
        return result
    }

    static func parse(_ raw: String) -> DetailedScoreAction? {
        let fields = raw.components(separatedBy: "|")
        // 重置动作由 LineScoreViewModel 以 4 段格式写入（无时钟/事件注解），
        // 必须解析为 .reset，FootballReport 才能在重置后清空战报、红牌禁赛与两分钟罚下。
        if fields.count == 4, fields[1] == "snapshot", fields[2] == "reset", let at = Int64(fields[0]) {
            let scores = fields[3].split(separator: ",").compactMap { Int($0) }
            guard scores.count == 2 else { return nil }
            return .init(type: .reset, epochMilliseconds: at, scores: scores, operationCode: "reset")
        }
        guard fields.count == 8, fields[1] == "snapshot", let at = Int64(fields[0]),
              let clock = FootballClockAnnotation.decode(fields[5]), let team = RecordTeam(rawValue: fields[6]) else { return nil }
        let scores = fields[3].split(separator: ",").compactMap { Int($0) }
        guard scores.count == 2 else { return nil }
        let play = Data(base64Encoded: fields[7]).flatMap { try? JSONDecoder().decode(FootballEvent.self, from: $0) }
        let card = fields[2] == "football_card"
        return .init(type: card ? .foul : .scoreChanged, epochMilliseconds: at,
                     team: team, scores: scores, scoreChange: play?.kind.scores == true ? 1 : nil,
                     operationCode: play == nil ? "football_adjust" : fields[2],
                     footballPeriod: clock.period, footballElapsedSeconds: clock.elapsedSeconds, footballEvent: play)
    }
}
