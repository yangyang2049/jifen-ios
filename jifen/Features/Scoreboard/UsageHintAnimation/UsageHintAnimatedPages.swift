import ScoreCore
import SwiftUI

/// Only the miniature board consumes these beats. Replaying never mutates a game.
enum UsageHintAnimatedPages {
    @MainActor
    static func pages(for descriptor: ScoreboardUsageHintDescriptor) -> [HintPage]? {
        guard descriptor.poolGuide == nil else { return nil }
        let preferences = PreferencesManager.shared
        return pages(game: descriptor.gameType, doubleTap: preferences.scoreboardDoubleTapSubtractEnabled,
                     guardEnabled: preferences.scoreboardTouchGuardEnabled, pingPongTarget: descriptor.pingPongTarget, everyFive: descriptor.pingPongServeEveryFive)
    }

    static func pages(game: ScoreCore.GameType, doubleTap: Bool, guardEnabled: Bool, pingPongTarget: Int = 11, everyFive: Bool = false) -> [HintPage]? {
        if game == .basketball || game == .threeBasketball { return basketball(game) }
        guard [.badminton, .badmintonDoubles, .pingpong, .pingpongDoubles,
               .football, .football5v5, .billiards, .eightBall].contains(game) else { return nil }
        let rack = game == .eightBall
        let football = game == .football || game == .football5v5
        let ping = game == .pingpong || game == .pingpongDoubles
        let badminton = game == .badminton || game == .badmintonDoubles
        let low = rack || football
        let tapCaption: String = switch game {
        case .badminton: "hint_score_badminton"
        case .pingpong: "hint_score_pingpong"
        case .badmintonDoubles, .pingpongDoubles: "hint_score_doubles"
        case .football, .football5v5: "hint_score_goal"
        case .eightBall: "hint_score_rack"
        default: "hint_score_billiards"
        }
        func page(_ title: String, _ body: String, _ left: Int, _ right: Int, _ beats: [HintBeat],
                  sets: Int = 0, point: Bool = false, duration: Double) -> HintPage {
            HintPage(titleKey: title, captionKey: body, animation: HintAnimation(
                initialLeft: left, initialRight: right, initialSetsLeft: sets,
                initialServing: game == .badminton ? .right : .left, initialMatchPoint: point,
                beats: beats, duration: duration, game: game, scene: title, pingPongTarget: pingPongTarget, pingPongServeEveryFive: everyFive))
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
                tap(0.65, 0.555, 0.29), tap(1.8, 0.75, 0.5, .setScoreRight(2)), HintBeat(action: .setServeRight, at: 1.8)
            ], duration: 3.15))
        }
        let deuce = pingPongTarget - 1
        if game == .pingpongDoubles {
            // Show the last two points of the first service turn at either interval.
            let before = pingPongServeInterval(pingPongTarget, everyFive: everyFive) - 2
            let left = (before + 1) / 2, right = before / 2
            list.append(page("hint_doubles_serve", "hint_doubles_serve_body", left, right, [
                tap(1.55, 0.25, 0.5, .setScoreLeft(left + 1)),
                tap(4.45, 0.75, 0.5, .setScoreRight(right + 1))
            ], duration: 6.9))
        }
        if game == .badmintonDoubles {
            list.append(page("hint_badminton_flash", "hint_badminton_flash_body", 0, 0, [
                tap(1.55, 0.25, 0.5, .setScoreLeft(1)),
                tap(4.45, 0.75, 0.5, .setScoreRight(1))
            ], duration: 7.5))
        }
        if ping {
            list.append(page("hint_deuce", "hint_deuce_body", deuce, deuce, [
                tap(0.95, 0.25, 0.5, .setScoreLeft(pingPongTarget)), HintBeat(action: .setServeRight, at: 0.95),
                tap(2.45, 0.75, 0.5, .setScoreRight(pingPongTarget)), HintBeat(action: .setServeLeft, at: 2.45),
                tap(4, 0.25, 0.5, .setScoreLeft(pingPongTarget + 1)), HintBeat(action: .setServeRight, at: 4)
            ], duration: 5.6))
        }
        if ping || badminton {
            let finalTime = ping ? 3.2 : 2.5
            var beats: [HintBeat] = ping ? [
                tap(1.3, 0.25, 0.5, .setScoreLeft(pingPongTarget)), HintBeat(action: .matchPoint(true), at: 1.3),
                HintBeat(action: .setServeRight, at: 1.3)
            ] : [HintBeat(action: .setServeLeft)]
            beats += [
                tap(finalTime, 0.25, 0.5, .setScoreLeft(ping ? pingPongTarget + 1 : 21)),
                HintBeat(action: .matchPoint(false), at: finalTime),
                HintBeat(action: .setWonLeft(win(ping ? 3 : 2, 0)), at: finalTime + 0.85),
                HintBeat(action: .setScoreLeft(0), at: finalTime + 0.85),
                HintBeat(action: .setScoreRight(0), at: finalTime + 0.85)
            ]
            list.append(page("hint_match_point", ping ? "hint_pingpong_win" : "hint_badminton_win",
                             ping ? deuce : 20, ping ? deuce : 18, beats,
                             sets: ping ? 2 : 1, point: !ping, duration: finalTime + 2.4))
        }
        if game == .football {
            list.append(page("hint_football_clock", "hint_football_clock_body", 1, 1, [
                tap(1.2, 0.5, 0.105), tap(2.5, 0.5, 0.105), tap(3.7, 0.94, 0.87),
                tap(4.9, 0.5, 0.5), tap(6.1, 0.56, 0.6), tap(7.2, 0.74, 0.28)
            ], duration: 10))
        } else if game == .football5v5 {
            list.append(page("hint_futsal_clock", "hint_futsal_clock_body", 0, 0, [
                tap(1.5, 0.5, 0.105), tap(4.75, 0.5, 0.105), tap(7.1, 0.5, 0.105)
            ], duration: 9))
            list.append(page("hint_signals", "hint_signals_body", 1, 1, [
                tap(1.5, 0.325, 0.105), tap(4.1, 0.675, 0.105)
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

    private static func basketball(_ game: ScoreCore.GameType) -> [HintPage] {
        let three = game == .threeBasketball
        let left = three ? 12 : 40
        let right = three ? 10 : 38
        let play = BasketballHintLayout.play(three)
        func cue(_ t: Double, _ point: HintNormalizedPoint, _ action: HintAction? = nil) -> HintBeat {
            tap(t, point.x, point.y, action)
        }
        func score(_ t: Double, _ isLeft: Bool, _ points: Int, _ action: HintAction) -> HintBeat {
            cue(t, BasketballHintLayout.score(isLeft, points, three), action)
        }
        func page(_ title: String, _ beats: [HintBeat], caption: String? = nil) -> HintPage {
            HintPage(titleKey: title, captionKey: caption ?? title + "_body", animation: HintAnimation(
                initialLeft: left, initialRight: right, beats: beats,
                duration: (beats.last?.rippleAt ?? beats.last?.time ?? 0) + 2, game: game, scene: title))
        }
        var points = [score(0.9, true, 1, .setScoreLeft(left + 1)),
                      score(2.35, false, 2, .setScoreRight(right + 2))]
        if !three { points.append(score(3.8, true, 3, .setScoreLeft(left + 4))) }
        points.append(swipe(5.55, 0.36, 0.45, 0.08, 0.45, three ? .undoScoreRight(right) : .undoScoreLeft(left + 1)))
        let foul = BasketballHintLayout.foul
        let timeout = BasketballHintLayout.timeout
        var resets = [cue(1.2, BasketballHintLayout.reset(three ? 12 : 14))]
        if !three { resets.append(cue(3, BasketballHintLayout.reset(24))) }
        return [
            page("hint_basket_clock", [cue(0.9, play), cue(3.5, play)]),
            page("hint_basket_score", points, caption: three ? "hint_basket_three_score_body" : nil),
            page("hint_basket_foul", [cue(1.6, foul), HintBeat(at: 2.8, gesture: .tap(at: foul), rippleAt: 3.65)],
                 caption: three ? "hint_basket_three_foul_body" : nil),
            page("hint_basket_timeout", [cue(0.9, timeout), cue(2.2, timeout), cue(4.65, play)]),
            page("hint_signals", [cue(0.9, BasketballHintLayout.buzzer), cue(2.45, BasketballHintLayout.whistle), cue(4.65, play)]),
            page("hint_basket_shot", resets, caption: three ? "hint_basket_shot_12_body" : "hint_basket_shot_14_24_body")
        ]
    }
}

// The controls and their gesture cues share the same normalized locations.
nonisolated enum BasketballHintLayout {
    static let centerFraction = 0.22
    static let buzzer = HintNormalizedPoint(0.341, 0.878)
    static let whistle = HintNormalizedPoint(0.659, 0.878)
    static let timeout = HintNormalizedPoint(0.198, 0.878)
    static let foul = HintNormalizedPoint(0.194, 0.757)
    static func play(_ three: Bool) -> HintNormalizedPoint { .init(0.5, three ? 0.39 : 0.40) }
    static func score(_ left: Bool, _ points: Int, _ three: Bool) -> HintNormalizedPoint {
        .init(left ? 0.071 : 0.929, 0.5 + (Double(points) - (three ? 1.5 : 2)) * 0.161)
    }
    static func reset(_ seconds: Int) -> HintNormalizedPoint {
        .init(seconds == 12 ? 0.5 : 0.5 + (seconds == 14 ? -1 : 1) * centerFraction / 4, 0.88)
    }
}
