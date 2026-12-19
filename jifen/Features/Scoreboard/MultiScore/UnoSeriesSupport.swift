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
        return CardSeriesRecordCodec.decodeSeries(UnoSeriesState.self, from: value)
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

    private let secondaryText = Theme.scoreboardDialogTextSecondary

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
            VibrationManager.shared.vibrateSelection()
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
            .background(Theme.scoreboardDialogControl, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(value ? "uno_series_option_award" : "uno_series_option_retain")
    }

    private var pointsVisible: Bool { !empty || !showWins }

    private var options: some View {
        VStack(spacing: 8) {
            choice(label("card_series_retain", "%@ 不计胜局", leader?.name ?? ""), value: false)
            if let leader {
                choice(label("uno_series_award_format", "%@ 按积分计胜局", leader.name), value: true)
            }
        }
    }

    private func playerRow(_ player: UnoSeriesPlayer, compact: Bool) -> some View {
        HStack(spacing: 10) {
            Text(player.name)
                .font(.system(size: 15))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if pointsVisible {
                Text("\(points(player))")
                    .font(.system(size: 16).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(width: compact ? 56 : 64, alignment: .trailing)
            }
            if showWins {
                Text("\(wins(player))")
                    .font(.system(size: 17, weight: .bold).monospacedDigit())
                    .foregroundStyle((reached || award) && player.id == leader?.id ? Theme.primary : Color.white)
                    .frame(width: compact ? 44 : 64, alignment: .trailing)
            }
        }
        .accessibilityIdentifier("uno_series_row_\(player.id)")
    }

    private func playerHeader(compact: Bool) -> some View {
        HStack(spacing: 10) {
            Spacer(minLength: 0)
            if pointsVisible {
                Text(NSLocalizedString("uno_series_points", value: "本局积分", comment: ""))
                    .frame(width: compact ? 56 : 64, alignment: .trailing)
            }
            if showWins {
                Text(NSLocalizedString("card_series_wins", value: "胜局", comment: ""))
                    .frame(width: compact ? 44 : 64, alignment: .trailing)
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(secondaryText)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func summary(twoColumns: Bool) -> some View {
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 24), count: twoColumns ? 2 : 1)
        return VStack(spacing: 6) {
            Text(String(format: NSLocalizedString("uno_target_badge", value: "目标 %d", comment: ""), target))
                .font(.system(size: 13))
                .foregroundStyle(secondaryText)
                .frame(maxWidth: .infinity, alignment: reached ? .center : .leading)
            LazyVGrid(columns: columns, spacing: 5) {
                ForEach(0..<columns.count, id: \.self) { _ in
                    playerHeader(compact: twoColumns)
                }
                ForEach(players, id: \.id) { player in
                    playerRow(player, compact: twoColumns)
                }
            }
        }
    }

    var body: some View {
        CardSeriesDialogFrame(title: title, identifier: "uno_series_dialog", onDismiss: reached ? nil : onKeep) { landscape in
            VStack(spacing: 8) {
                if reached {
                    Text(label("uno_series_win_format", "%@ 获胜", leader?.name ?? ""))
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Theme.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                    Text(NSLocalizedString("uno_series_next", value: "下一局积分清零，保留目标分和胜局数。", comment: ""))
                        .font(.system(size: 13))
                        .foregroundStyle(secondaryText)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
                if empty {
                    Text(NSLocalizedString("card_series_empty", value: "本局尚无有效出牌记录。", comment: ""))
                        .font(.system(size: 15))
                        .foregroundStyle(secondaryText)
                        .multilineTextAlignment(.center)
                }
                if !reached && !empty && landscape {
                    HStack(alignment: .top, spacing: 16) {
                        summary(twoColumns: false).frame(maxWidth: .infinity)
                        options.frame(maxWidth: .infinity)
                    }
                } else {
                    summary(twoColumns: reached && landscape && players.count >= 4)
                    if !reached && !empty { options }
                }
            }
        } actions: {
            VStack(spacing: 4) {
                if reached && undoable {
                    CardSeriesUndoButton(
                        title: NSLocalizedString("uno_series_undo", value: "撤销本局", comment: ""),
                        identifier: "uno_series_undo", onUndo: onUndo
                    )
                }
                CardSeriesDialogActions(
                    cancelLabel: reached
                        ? NSLocalizedString("card_series_end", value: "结束系列赛", comment: "")
                        : NSLocalizedString("card_series_keep", value: "保留", comment: ""),
                    confirmLabel: reached
                        ? NSLocalizedString("card_series_next", value: "下一局", comment: "")
                        : NSLocalizedString("card_series_confirm", value: "确认结束", comment: ""),
                    cancelID: reached ? "uno_series_end" : "uno_series_keep",
                    confirmID: reached ? "uno_series_next" : "uno_series_confirm",
                    onCancel: { if reached { onFinish(false) } else { onKeep() } },
                    onConfirm: { if reached { onNext() } else { onFinish(award) } }
                )
            }
        }
    }
}
