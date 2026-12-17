import Foundation
import ScoreCore
import SwiftUI

enum UnoSeriesRecordCodec {
    static func encode(_ series: UnoSeriesState) -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(series) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    static func decode(_ value: Any?) -> UnoSeriesState? {
        guard let value else { return nil }
        if let series = value as? UnoSeriesState { return series }
        if let text = value as? String, let data = text.data(using: .utf8) {
            return try? JSONDecoder().decode(UnoSeriesState.self, from: data)
        }
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value) else { return nil }
        return try? JSONDecoder().decode(UnoSeriesState.self, from: data)
    }

    static func decodeExtra(_ value: AnyCodable?) -> UnoSeriesState? {
        decode(value?.value)
    }
}

/// Shared UNO series dialog mirroring HarmonyOS `UnoGameDialog`: target reached
/// offers next game / end match, manual end asks whether the open game should
/// be awarded to the points leader, and undo stays available on a reached game.
struct UnoSeriesDialog: View {
    let completed: [UnoSeriesGame]
    let players: [UnoSeriesPlayer]
    let leader: UnoSeriesPlayer?
    let target: Int
    let reached: Bool
    let empty: Bool
    let undoable: Bool
    let onNext: () -> Void
    let onKeep: () -> Void
    let onUndo: () -> Void
    let onFinish: (Bool) -> Void

    @State private var award: Bool

    private let surface = Color(hex: "1C1C1E")
    private let control = Color(hex: "2C2C2E")
    private let secondaryText = Color(hex: "98989D")

    init(
        completed: [UnoSeriesGame],
        players: [UnoSeriesPlayer],
        leader: UnoSeriesPlayer?,
        target: Int,
        reached: Bool,
        empty: Bool,
        undoable: Bool,
        initialAward: Bool = false,
        onNext: @escaping () -> Void,
        onKeep: @escaping () -> Void,
        onUndo: @escaping () -> Void,
        onFinish: @escaping (Bool) -> Void
    ) {
        self.completed = completed
        self.players = players
        self.leader = leader
        self.target = target
        self.reached = reached
        self.empty = empty
        self.undoable = undoable
        self.onNext = onNext
        self.onKeep = onKeep
        self.onUndo = onUndo
        self.onFinish = onFinish
        _award = State(initialValue: initialAward)
    }

    private func label(_ key: String, _ fallback: String, _ name: String) -> String {
        String(format: NSLocalizedString(key, value: fallback, comment: ""), name)
    }

    private var showWins: Bool {
        completed.count + (empty ? 0 : 1) > 1
    }

    private func points(_ player: UnoSeriesPlayer) -> Int {
        if empty, completed.count == 1 {
            return completed[0].scores.first { $0.playerId == player.id }?.finalScore ?? 0
        }
        return player.score
    }

    private func wins(_ player: UnoSeriesPlayer) -> Int {
        let finished = UnoSeriesRules.wins(completed, id: player.id)
        let current = (award || reached) && player.id == leader?.id ? 1 : 0
        return finished + current
    }

    private var title: String {
        if reached {
            return String(
                format: NSLocalizedString("uno_series_ended_format", value: "第 %d 局结束", comment: ""),
                completed.count + 1
            )
        }
        return NSLocalizedString("card_series_end", value: "结束系列赛", comment: "")
    }

    private func choice(_ title: String, value: Bool) -> some View {
        Button {
            award = value
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .strokeBorder(award == value ? Theme.primary : secondaryText, lineWidth: award == value ? 5 : 1)
                    .frame(width: 18, height: 18)
                Text(title)
                    .font(.system(size: 15))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(control, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(value ? "uno_series_option_award" : "uno_series_option_retain")
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture { if !reached { onKeep() } }
            ScrollView {
                VStack(spacing: 12) {
                    Text(title)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if reached {
                        Text(label("uno_series_win_format", "%@ 获胜", leader?.name ?? ""))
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
                    }
                    HStack {
                        Text(String(
                            format: NSLocalizedString("uno_target_badge", value: "目标 %d", comment: ""),
                            target
                        ))
                        .font(.system(size: 13))
                        .foregroundStyle(secondaryText)
                        Spacer()
                        if !empty || !showWins {
                            Text(NSLocalizedString("uno_series_points", value: "本局积分", comment: ""))
                                .font(.system(size: 13))
                                .foregroundStyle(secondaryText)
                                .frame(width: 64, alignment: .trailing)
                        }
                        if showWins {
                            Text(NSLocalizedString("card_series_wins", value: "胜局", comment: ""))
                                .font(.system(size: 13))
                                .foregroundStyle(secondaryText)
                                .frame(width: 64, alignment: .trailing)
                        }
                    }
                    VStack(spacing: 6) {
                        ForEach(players, id: \.id) { player in
                            HStack {
                                Text(player.name)
                                    .font(.system(size: 15))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                Spacer()
                                if !empty || !showWins {
                                    Text("\(points(player))")
                                        .font(.system(size: 16).monospacedDigit())
                                        .foregroundStyle(.white)
                                        .frame(width: 64, alignment: .trailing)
                                }
                                if showWins {
                                    Text("\(wins(player))")
                                        .font(.system(size: 17, weight: .bold).monospacedDigit())
                                        .foregroundStyle(
                                            (reached || award) && player.id == leader?.id
                                                ? Theme.primary
                                                : Color.white
                                        )
                                        .frame(width: 64, alignment: .trailing)
                                }
                            }
                            .accessibilityIdentifier("uno_series_row_\(player.id)")
                        }
                    }
                    .padding(.vertical, 4)

                    if reached {
                        Text(NSLocalizedString(
                            "uno_series_next",
                            value: "下一局积分清零，保留目标分和胜局数。",
                            comment: ""
                        ))
                        .font(.system(size: 13))
                        .foregroundStyle(secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else if !empty {
                        choice(
                            label("card_series_retain", "%@ 不计胜局", leader?.name ?? ""),
                            value: false
                        )
                        if let leader {
                            choice(
                                label("uno_series_award_format", "%@ 按积分计胜局", leader.name),
                                value: true
                            )
                        }
                    }

                    if reached, undoable {
                        Button {
                            onUndo()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.system(size: 14, weight: .semibold))
                                Text(NSLocalizedString("uno_series_undo", value: "撤销本局", comment: ""))
                                    .font(.system(size: 14))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(control, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("uno_series_undo")
                    }

                    HStack(spacing: 8) {
                        Button {
                            if reached { onFinish(false) } else { onKeep() }
                        } label: {
                            Text(reached
                                 ? NSLocalizedString("card_series_end", value: "结束系列赛", comment: "")
                                 : NSLocalizedString("card_series_keep", value: "保留", comment: ""))
                                .font(.system(size: 14))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(control, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(reached ? "uno_series_end" : "uno_series_keep")

                        Button {
                            if reached { onNext() } else { onFinish(award) }
                        } label: {
                            Text(reached
                                 ? NSLocalizedString("card_series_next", value: "下一局", comment: "")
                                 : NSLocalizedString("card_series_confirm", value: "确认结束", comment: ""))
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Theme.primary, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(reached ? "uno_series_next" : "uno_series_confirm")
                    }
                }
                .padding(18)
            }
            .frame(maxWidth: 470, maxHeight: 560)
            .background(surface, in: RoundedRectangle(cornerRadius: 22))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("uno_series_dialog")
        }
    }
}
