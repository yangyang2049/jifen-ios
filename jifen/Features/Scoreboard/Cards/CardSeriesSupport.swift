import Foundation
import RecordCore
import ScoreCore
import SwiftUI

enum CardSeriesRecordCodec {
    static func encodeRounds(_ rounds: [CardRound]) -> [[String: Any]] {
        rounds.compactMap { round in
            guard let data = try? JSONEncoder().encode(round) else { return nil }
            return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        }
    }

    static func decodeRounds(_ value: Any?) -> [CardRound] {
        decodeSeries([CardRound].self, from: value) ?? []
    }

    static func isDraw(_ value: AnyCodable?) -> Bool {
        let rounds = decodeExtra(value)
        guard rounds.count > 1 else { return false }
        let wins = CardSeriesRules.wins(rounds)
        return wins.left > 0 && wins.left == wins.right
    }

    static func decodeSeries<T: Decodable>(_ type: T.Type, from value: Any?) -> T? {
        guard let value else { return nil }
        let data: Data
        if let text = value as? String {
            data = Data(text.utf8)
        } else {
            guard JSONSerialization.isValidJSONObject(value),
                  let encoded = try? JSONSerialization.data(withJSONObject: value) else { return nil }
            data = encoded
        }
        let decoder = JSONDecoder()
        if let result = try? decoder.decode(type, from: data) { return result }
        // Early 3.6 records wrote integer 0/1 as false/true. Neither series schema
        // has Boolean fields. Repair only numeric keys, without rewriting the source.
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let repaired = try? JSONSerialization.data(withJSONObject: repairSeriesNumbers(object)) else { return nil }
        return try? decoder.decode(type, from: repaired)
    }

    private static func repairSeriesNumbers(_ value: Any) -> Any {
        if let items = value as? [Any] { return items.map(repairSeriesNumbers) }
        guard var fields = value as? [String: Any] else { return value }
        for (key, field) in fields {
            switch key {
            case "games", "current", "scores":
                fields[key] = repairSeriesNumbers(field)
            case "from", "to", "left", "right", "hands", "playerId", "finalScore",
                 "winnerId", "id", "score", "completedCount":
                if let number = field as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() {
                    fields[key] = number.intValue
                }
            default: break
            }
        }
        return fields
    }

    static func decodeExtra(_ value: AnyCodable?) -> [CardRound] {
        decodeRounds(value?.value)
    }

    static func decodePendingSide(_ value: AnyCodable?) -> CardSeriesSide? {
        guard let raw = (value?.value as? String)?.uppercased() else { return nil }
        if raw == "RED" || raw == "LEFT" || raw == "TEAM1" || raw == "TEAM_0" { return .team1 }
        if raw == "BLUE" || raw == "RIGHT" || raw == "TEAM2" || raw == "TEAM_1" { return .team2 }
        return nil
    }
}

struct CardSeriesActionMetrics {
    let actionCount: Int
    let lastActionIsGameEnd: Bool
    let hands: Int
    let played: Bool
}

enum CardSeriesActionMetricsReader {
    static func metrics(actions: [DetailedScoreAction], from: Int) -> CardSeriesActionMetrics {
        let start = min(max(0, from), actions.count)
        let slice = Array(actions[start...])
        let lastIsGameEnd = actions.last?.type == .matchFinished
        let effectiveEnd = actions.count - (lastIsGameEnd ? 1 : 0)
        let effectiveSlice = effectiveEnd > start ? Array(actions[start..<effectiveEnd]) : []
        let hands = effectiveSlice.filter { action in
            guard action.type == .roundFinished else { return false }
            let code = action.operationCode?.lowercased() ?? ""
            return !code.contains("pass_a")
        }.count
        let played = effectiveSlice.contains { action in
            guard action.type != .matchStarted, action.type != .undo else { return false }
            let code = action.operationCode?.lowercased() ?? ""
            if code.contains("claimed") || code.contains("dealer_claimed") || code.contains("result_cancelled") {
                return false
            }
            return true
        }
        return .init(actionCount: actions.count, lastActionIsGameEnd: lastIsGameEnd, hands: hands, played: played)
    }
}

/// Shared round-end dialog for Guandan/Shengji series. Mirrors HarmonyOS
/// `CardRoundDialog`: pass-A offers next round / finish, manual finish asks
/// whether the current open round should be awarded to the rank leader.
struct CardSeriesRoundDialog: View {
    let title: String
    let passed: Bool
    let empty: Bool
    let undoable: Bool
    let ranks: String
    let leader: String
    let showWins: Bool
    let winLine: String
    let agreedLine: String
    let onNext: () -> Void
    let onKeep: () -> Void
    let onUndo: () -> Void
    let onFinish: (Bool) -> Void
    var onCancel: (() -> Void)? = nil

    @State private var award = false

    private let surface = Color(hex: "1C1C1E")
    private let control = Color(hex: "2C2C2E")
    private let secondaryText = Color(hex: "98989D")

    private func message(_ key: String, _ fallback: String) -> String {
        String(format: NSLocalizedString(key, value: fallback, comment: ""), leader)
    }

    private func option(_ key: String, _ fallback: String, value: Bool) -> some View {
        Button {
            VibrationManager.shared.vibrateSelection()
            award = value
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .strokeBorder(award == value ? Theme.primary : secondaryText, lineWidth: award == value ? 5 : 1)
                    .frame(width: 18, height: 18)
                Text(message(key, fallback))
                    .font(.system(size: 15))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(control, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(value ? "card_series_option_award" : "card_series_option_retain")
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
                .onTapGesture { if !passed { if let onCancel { onCancel() } else { onKeep() } } }
            ScrollView {
                VStack(spacing: 12) {
                    Text(title)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if passed {
                        Text(message("card_series_pass_format", "%@ 过A"))
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Theme.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if empty {
                        Text(NSLocalizedString("card_series_empty", value: "本局尚无有效出牌记录。", comment: ""))
                            .font(.system(size: 15))
                            .foregroundStyle(secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(ranks)
                            .font(.system(size: 17))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if passed {
                        Text(NSLocalizedString("card_series_continue_hint", value: "继续下一局将保留本场系列赛记录。", comment: ""))
                            .font(.system(size: 13))
                            .foregroundStyle(secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else if !empty {
                        option("card_series_retain", "%@ 不计胜局", value: false)
                        if !leader.isEmpty {
                            option("card_series_award", "%@ 计一胜局", value: true)
                        }
                    }
                    if showWins {
                        HStack(spacing: 12) {
                            Text(NSLocalizedString("card_series_wins", value: "胜局", comment: ""))
                                .font(.system(size: 15))
                                .foregroundStyle(secondaryText)
                            Text(award ? agreedLine : winLine)
                                .font(.system(size: 23, weight: .bold))
                                .foregroundStyle(.white)
                                .accessibilityIdentifier("card_series_wins")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if passed && undoable {
                        Button {
                            VibrationManager.shared.vibrateMedium()
                            onUndo()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.system(size: 14, weight: .semibold))
                                Text(NSLocalizedString("card_series_undo", value: "撤销上一手", comment: ""))
                                    .font(.system(size: 14))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(control, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("card_series_undo")
                    }
                    HStack(spacing: 8) {
                        Button {
                            if passed {
                                VibrationManager.shared.vibrateHeavy()
                                onFinish(false)
                            } else {
                                (onCancel ?? onKeep)()
                            }
                        } label: {
                            Text(passed
                                 ? NSLocalizedString("card_series_end", value: "结束系列赛", comment: "")
                                 : NSLocalizedString("card_series_keep", value: "保留", comment: ""))
                                .font(.system(size: 14))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(control, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(passed ? "card_series_end" : "card_series_keep")
                        Button {
                            if passed {
                                VibrationManager.shared.vibrateMedium()
                                onNext()
                            } else {
                                VibrationManager.shared.vibrateHeavy()
                                onFinish(award)
                            }
                        } label: {
                            Text(passed
                                 ? NSLocalizedString("card_series_next", value: "下一局", comment: "")
                                 : NSLocalizedString("card_series_confirm", value: "确认结束", comment: ""))
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Theme.primary, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .disabled(empty && !passed)
                        .opacity(empty && !passed ? 0.45 : 1)
                        .accessibilityIdentifier(passed ? "card_series_next" : "card_series_confirm")
                    }
                }
                .padding(18)
            }
            .frame(maxWidth: 470, maxHeight: 540)
            .background(surface, in: RoundedRectangle(cornerRadius: 22))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("card_series_round_dialog")
        }
    }
}
