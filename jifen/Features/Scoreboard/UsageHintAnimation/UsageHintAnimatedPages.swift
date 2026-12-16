import ScoreCore
import SwiftUI

/// Only the miniature board consumes these beats. Replaying never mutates a game.
enum UsageHintAnimatedPages {
    @MainActor
    static func pages(for descriptor: ScoreboardUsageHintDescriptor) -> [HintPage]? {
        let preferences = PreferencesManager.shared
        return pages(game: descriptor.gameType, doubleTap: preferences.scoreboardDoubleTapSubtractEnabled,
                     guardEnabled: preferences.scoreboardTouchGuardEnabled)
    }

    static func pages(game: ScoreCore.GameType, doubleTap: Bool, guardEnabled: Bool) -> [HintPage]? {
        if game == .basketball { return basketball }
        guard [.badminton, .badmintonDoubles, .pingpong, .pingpongDoubles,
               .football, .billiards, .eightBall].contains(game) else { return nil }
        let rack = game == .eightBall
        let football = game == .football
        let ping = game == .pingpong || game == .pingpongDoubles
        let badminton = game == .badminton || game == .badmintonDoubles
        let low = rack || football
        let tapCaption: String = switch game {
        case .badminton: "hint_score_badminton"
        case .pingpong: "hint_score_pingpong"
        case .badmintonDoubles, .pingpongDoubles: "hint_score_doubles"
        case .football: "hint_score_goal"
        case .eightBall: "hint_score_rack"
        default: "hint_score_billiards"
        }
        func page(_ title: String, _ body: String, _ left: Int, _ right: Int, _ beats: [HintBeat],
                  sets: Int = 0, point: Bool = false, duration: Double) -> HintPage {
            HintPage(titleKey: title, captionKey: body, animation: HintAnimation(
                initialLeft: left, initialRight: right, initialSetsLeft: sets,
                initialServing: game == .badminton ? .right : .left, initialMatchPoint: point,
                beats: beats, duration: duration, game: game, scene: title))
        }
        let start = ping ? 2 : 0
        let base = low ? 1 : 5
        var list = [
            page(rack ? "hint_rack" : football ? "hint_goal" : "hint_score", tapCaption, start, start, [
                tap(0.9, 0.25, 0.5, .setScoreLeft(start + 1)), HintBeat(action: .setServeLeft, at: 0.9),
                tap(2.55, 0.75, 0.5, .setScoreRight(start + 1)), HintBeat(action: .setServeRight, at: 2.55)
            ], duration: 4.15),
            page(rack ? "hint_adjust_racks" : "hint_adjust", rack ? "hint_swipe_racks" : "hint_swipe",
                 base, low ? 1 : 3, [
                swipe(1.5, 0.25, 0.68, 0.25, 0.28, .setScoreLeft(base + 1)),
                swipe(3.25, 0.25, 0.28, 0.25, 0.68, .undoScoreLeft(base)),
                swipe(5, 0.42, 0.5, 0.12, 0.5, .setScoreLeft(base + 1))
            ], duration: 6.6)
        ]
        if doubleTap {
            list.append(page(rack ? "hint_double_rack" : "hint_double",
                             ScoreboardUsageHintHelper.doubleTapHintLocalizationKey(game), 2, 1, [
                HintBeat(at: 1.1, gesture: .doubleTap(at: .init(0.25, 0.5))),
                HintBeat(action: .undoScoreLeft(1), at: 1.3)
            ], duration: 2.9))
        }
        if guardEnabled {
            list.append(page("hint_guard", "scoreboard_usage_hint_touch_guard", 1, 1, [
                tap(1.55, 0.75, 0.5, .setScoreRight(2)), HintBeat(action: .setServeRight, at: 1.55)
            ], duration: 3.15))
        }
        if game == .pingpongDoubles {
            list.append(page("hint_doubles_serve", "hint_doubles_serve_body", 0, 0, [
                tap(1.55, 0.25, 0.5, .setScoreLeft(1)),
                tap(4.45, 0.75, 0.5, .setScoreRight(1))
            ], duration: 6.9))
        }
        if game == .badmintonDoubles {
            list.append(page("hint_badminton_flash", "hint_badminton_flash_body", 0, 0, [
                tap(1.55, 0.25, 0.5, .setScoreLeft(1)),
                tap(4.45, 0.75, 0.5, .setScoreRight(1))
            ], duration: 7.5))
        }
        if ping {
            list.append(page("hint_deuce", "hint_deuce_body", 10, 10, [
                tap(0.95, 0.25, 0.5, .setScoreLeft(11)), HintBeat(action: .setServeRight, at: 0.95),
                tap(2.45, 0.75, 0.5, .setScoreRight(11)), HintBeat(action: .setServeLeft, at: 2.45),
                tap(4, 0.25, 0.5, .setScoreLeft(12)), HintBeat(action: .setServeRight, at: 4)
            ], duration: 5.6))
        }
        if ping || badminton {
            let finalTime = ping ? 3.2 : 2.5
            var beats: [HintBeat] = ping ? [
                tap(1.3, 0.25, 0.5, .setScoreLeft(11)), HintBeat(action: .matchPoint(true), at: 1.3),
                HintBeat(action: .setServeRight, at: 1.3)
            ] : [HintBeat(action: .setServeLeft)]
            beats += [
                tap(finalTime, 0.25, 0.5, .setScoreLeft(ping ? 12 : 21)),
                HintBeat(action: .matchPoint(false), at: finalTime),
                HintBeat(action: .setWonLeft(win(ping ? 3 : 2, 0)), at: finalTime + 0.85),
                HintBeat(action: .setScoreLeft(0), at: finalTime + 0.85),
                HintBeat(action: .setScoreRight(0), at: finalTime + 0.85)
            ]
            list.append(page("hint_match_point", ping ? "hint_pingpong_win" : "hint_badminton_win",
                             ping ? 10 : 20, ping ? 10 : 18, beats,
                             sets: ping ? 2 : 1, point: !ping, duration: finalTime + 2.4))
        }
        if football {
            list.append(page("hint_football_clock", "hint_football_clock_body", 1, 1, [
                tap(1.2, 0.5, 0.18), tap(2.6, 0.5, 0.18)
            ], duration: 6.5))
        }
        if rack {
            list.append(page("hint_race", "hint_race_body", 2, 1, [
                tap(1.75, 0.25, 0.5, .setScoreLeft(3)), HintBeat(action: .setWonLeft(win(3, 1)), at: 2.6)
            ], duration: 4.15))
        }
        return list
    }

    private static func win(_ left: Int, _ right: Int) -> String {
        String(format: NSLocalizedString("hint_won", comment: ""), left, right)
    }

    private static func tap(_ t: Double, _ x: Double, _ y: Double, _ action: HintAction? = nil) -> HintBeat {
        HintBeat(action: action, at: t, gesture: .tap(at: .init(x, y)))
    }

    private static func swipe(_ end: Double, _ x: Double, _ y: Double, _ toX: Double, _ toY: Double, _ action: HintAction) -> HintBeat {
        HintBeat(at: end - 0.55, gesture: .swipe(from: .init(x, y), to: .init(toX, toY), end: end),
                 rippleAt: end, then: [HintBeat(action: action, at: end)])
    }

    private static var basketball: [HintPage] {
        func page(_ key: String, _ beats: [HintBeat]) -> HintPage {
            let title = "hint_basket_" + key
            return HintPage(titleKey: title, captionKey: title + "_body", animation: HintAnimation(
                initialLeft: 40, initialRight: 38, beats: beats, duration: (beats.last?.rippleAt ?? beats.last?.time ?? 0) + 2,
                game: .basketball, scene: title))
        }
        return [
            page("clock", [tap(0.9, 0.5, 0.54), tap(3.5, 0.5, 0.54)]),
            page("score", [tap(0.9, 0.08, 0.65, .setScoreLeft(41)), tap(2.35, 0.81, 0.65, .setScoreRight(40)),
                           tap(3.8, 0.32, 0.65, .setScoreLeft(44)), swipe(5.55, 0.36, 0.35, 0.08, 0.35, .undoScoreLeft(41))]),
            page("foul", [tap(1.6, 0.19, 0.12), HintBeat(at: 2.85, gesture: .tap(at: .init(0.19, 0.12)), rippleAt: 3.65)]),
            page("timeout", [tap(0.9, 0.19, 0.87), tap(2.2, 0.5, 0.5), tap(4.65, 0.5, 0.54)]),
            page("whistle", [tap(2.25, 0.93, 0.88)])
        ]
    }
}
