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

/// Compact, centered series dialog shared by Guandan, Shengji and UNO.
struct CardSeriesDialogFrame<Content: View, Actions: View>: View {
    let title: String
    let identifier: String
    let onDismiss: (() -> Void)?
    @ViewBuilder let content: (Bool) -> Content
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        GeometryReader { proxy in
            let landscape = proxy.size.width > proxy.size.height
            let width = max(0, min(landscape ? 600 : 470, proxy.size.width - 48))
            let maxHeight = max(150, proxy.size.height - 24)
            ZStack {
                Theme.scoreboardDialogScrim
                    .ignoresSafeArea()
                    .onTapGesture { onDismiss?() }
                AdaptiveSetupDialogLayout(maxHeight: maxHeight, initialActionsHeight: 62) {
                    Text(title)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 18)
                        .padding(.top, 16)
                        .padding(.bottom, 10)
                } content: { maxContentHeight in
                    AdaptiveSetupDialogScrollView(maxHeight: maxContentHeight, bottomClearance: 0) {
                        content(landscape && width >= 476)
                            .padding(.horizontal, 18)
                    }
                } actions: {
                    actions()
                        .padding(.horizontal, 18)
                        .padding(.top, 10)
                        .padding(.bottom, 16)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: width)
                .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 22))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(identifier)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct CardSeriesDialogActions: View {
    let cancelLabel: String
    let confirmLabel: String
    let cancelID: String
    let confirmID: String
    var confirmEnabled = true
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            action(cancelLabel, id: cancelID, primary: false, perform: onCancel)
            action(confirmLabel, id: confirmID, primary: true, perform: onConfirm)
                .disabled(!confirmEnabled)
                .opacity(confirmEnabled ? 1 : 0.45)
        }
    }

    private func action(_ title: String, id: String, primary: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(title)
                .font(.system(size: primary ? 15 : 14, weight: primary ? .semibold : .regular))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(primary ? Theme.primary : Theme.scoreboardDialogControl, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

struct CardSeriesUndoButton: View {
    let title: String
    let identifier: String
    let onUndo: () -> Void

    var body: some View {
        Button(action: onUndo) {
            HStack(spacing: 4) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 16, weight: .medium))
                Text(title).font(.system(size: 14))
            }
            .foregroundStyle(Theme.scoreboardDialogTextPrimary)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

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
    var passedHeadline: String? = nil
    let onNext: () -> Void
    let onKeep: () -> Void
    let onUndo: () -> Void
    let onFinish: (Bool) -> Void
    var onCancel: (() -> Void)? = nil

    @State private var award = false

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
                    .strokeBorder(award == value ? Theme.primary : Theme.scoreboardDialogTextSecondary, lineWidth: award == value ? 5 : 1)
                    .frame(width: 18, height: 18)
                Text(message(key, fallback))
                    .font(.system(size: 15))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(Theme.scoreboardDialogControl, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(value ? "card_series_option_award" : "card_series_option_retain")
    }

    private var summary: some View {
        VStack(spacing: 10) {
            if empty {
                Text(NSLocalizedString("card_series_empty", value: "本局尚无有效出牌记录。", comment: ""))
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.scoreboardDialogTextSecondary)
                    .multilineTextAlignment(.center)
            } else {
                Text(ranks)
                    .font(.system(size: 17))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            if passed {
                Text(NSLocalizedString("card_series_continue_hint", value: "继续下一局将保留本场系列赛记录。", comment: ""))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.scoreboardDialogTextSecondary)
                    .multilineTextAlignment(.center)
            }
            if showWins {
                HStack(spacing: 12) {
                    Text(NSLocalizedString("card_series_wins", value: "胜局", comment: ""))
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.scoreboardDialogTextSecondary)
                    Text(award ? agreedLine : winLine)
                        .font(.system(size: 23, weight: .bold))
                        .foregroundStyle(.white)
                        .accessibilityIdentifier("card_series_wins")
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var options: some View {
        VStack(spacing: 8) {
            option("card_series_retain", "%@ 不计胜局", value: false)
            if !leader.isEmpty {
                option("card_series_award", "%@ 计一胜局", value: true)
            }
        }
    }

    var body: some View {
        CardSeriesDialogFrame(title: title, identifier: "card_series_round_dialog", onDismiss: passed ? nil : (onCancel ?? onKeep)) { landscape in
            VStack(spacing: 10) {
                if passed {
                    Text(passedHeadline ?? message("card_series_pass_format", "%@ 过A"))
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Theme.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                }
                if !passed && !empty && landscape {
                    HStack(spacing: 16) {
                        summary.frame(maxWidth: .infinity)
                        options.frame(maxWidth: .infinity)
                    }
                } else {
                    summary
                    if !passed && !empty { options }
                }
            }
        } actions: {
            VStack(spacing: 4) {
                if passed && undoable {
                    CardSeriesUndoButton(
                        title: NSLocalizedString("card_series_undo", value: "撤销上一手", comment: ""),
                        identifier: "card_series_undo",
                        onUndo: {
                            VibrationManager.shared.vibrateMedium()
                            onUndo()
                        }
                    )
                }
                CardSeriesDialogActions(
                    cancelLabel: passed
                        ? NSLocalizedString("card_series_end", value: "结束系列赛", comment: "")
                        : NSLocalizedString("card_series_keep", value: "保留", comment: ""),
                    confirmLabel: passed
                        ? NSLocalizedString("card_series_next", value: "下一局", comment: "")
                        : NSLocalizedString("card_series_confirm", value: "确认结束", comment: ""),
                    cancelID: passed ? "card_series_end" : "card_series_keep",
                    confirmID: passed ? "card_series_next" : "card_series_confirm",
                    confirmEnabled: passed || !empty,
                    onCancel: {
                        if passed {
                            VibrationManager.shared.vibrateHeavy()
                            onFinish(false)
                        } else {
                            (onCancel ?? onKeep)()
                        }
                    },
                    onConfirm: {
                        if passed {
                            VibrationManager.shared.vibrateMedium()
                            onNext()
                        } else {
                            VibrationManager.shared.vibrateHeavy()
                            onFinish(award)
                        }
                    }
                )
            }
        }
    }
}
