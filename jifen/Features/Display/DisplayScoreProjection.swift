import SwiftUI

// MARK: - 项目分类（对齐安卓 DisplaySurfaceAdapter 的 GameType 集合）

private let displayTennisFamilyTypes: Set<String> = ["tennis", "tennis_doubles", "soft_tennis", "padel"]
private let displayNeedsSetsTypes: Set<String> = [
    "volleyball", "beach_volleyball", "air_volleyball",
    "pingpong", "pingpong_doubles",
    "badminton", "badminton_doubles",
    "shuttlecock", "squash", "padel",
    "pickleball", "pickleball_doubles",
    "foosball", "foosball_doubles", "archery_dual", "boxing"
]
private let displayNeedsTwoSideServerTypes: Set<String> = [
    "pingpong", "badminton", "squash", "shuttlecock",
    "pingpong_doubles", "badminton_doubles", "tennis_doubles", "pickleball_doubles", "padel",
    "volleyball", "beach_volleyball", "air_volleyball",
    "tennis", "soft_tennis", "pickleball",
    "foosball", "foosball_doubles", "archery_dual",
    "snooker", "guandan", "shengji"
]

/// 同一份快照按屏幕左右顺序生成双方面板和双打面板。场地和比分规则在此共享，
/// 两种面板的排版与字号约束各自计算。
@MainActor
struct DisplayPanelProjection {
    let state: ScoreboardDisplayState
    let projection: ScoreboardExternalProjection

    var tennisFamily: Bool { displayTennisFamilyTypes.contains(state.gameType) }
    var needsSets: Bool {
        if state.gameType == "boxing" { return state.teams.contains { ($0.sets ?? 0) > 0 } }
        return displayNeedsSetsTypes.contains(state.gameType)
    }

    func secondaryVisibility(for team: ScoreboardDisplayTeam?) -> (sets: Bool, games: Bool) {
        guard state.sportBoolValue("tennisTiebreakOnly") != true else { return (false, false) }
        guard tennisFamily else { return (needsSets, false) }
        let anySetsVisible = (state.teams.first(where: { $0.id == "team_0" })?.sets ?? 0) > 0
            || (state.teams.first(where: { $0.id == "team_1" })?.sets ?? 0) > 0
        return (anySetsVisible, team?.games != nil)
    }

    func mainScore(isLeft: Bool, isLogicalTeam0: Bool, team: ScoreboardDisplayTeam?) -> String {
        state.formattedTwoSideScore(
            gameType: state.gameType,
            isLeft: isLeft,
            isLogicalTeam0: isLogicalTeam0,
            rawScoreText: state.displayScore(forVisualIndex: isLeft ? 0 : 1),
            rawScore: team?.score ?? 0,
            isLocalProjection: projection.isLocalProjection
        )
    }
}

enum ScoreboardExternalResultScorePresentation {
    static func score(
        forTeamID teamID: String,
        visualIndex: Int,
        state: ScoreboardDisplayState
    ) -> String {
        let team = state.teams.first(where: { $0.id == teamID })
        let finalScore = state.result?.finalScores?[teamID]
        let rankKey: String? = switch state.gameType {
        case "guandan": teamID == "team_0" ? "guandanRedRank" : "guandanBlueRank"
        case "shengji": teamID == "team_0" ? "shengjiRedRank" : "shengjiBlueRank"
        default: nil
        }
        if let rankKey, let rank = state.sportString(rankKey), !rank.isEmpty { return rank }
        let setScoreGames: Set<String> = [
            "pingpong", "pingpong_doubles", "badminton", "badminton_doubles",
            "volleyball", "beach_volleyball", "air_volleyball", "tennis",
            "tennis_doubles", "shuttlecock", "squash", "padel", "pickleball",
            "pickleball_doubles", "foosball", "foosball_doubles", "archery_dual", "snooker"
        ]
        let level = state.sportString("resultScoreLevel") ?? {
            if state.gameType == "soft_tennis" { return "games" }
            if state.sportBoolValue("tennisTiebreakOnly") == true { return "score" }
            return setScoreGames.contains(state.gameType) ? "sets" : "score"
        }()
        switch level {
        case "sets":
            return "\(finalScore?.sets ?? team?.sets ?? 0)"
        case "games":
            return "\(finalScore?.games ?? team?.games ?? 0)"
        default:
            // Preserve display-only tennis values such as Ad when the live
            // score and authoritative final numeric value describe the same
            // level. Older payloads without the explicit level also retain
            // their established points-only rendering.
            if let finalScore, finalScore.score != team?.score {
                return "\(finalScore.score)"
            }
            return state.displayScore(forVisualIndex: visualIndex)
        }
    }
}

enum ExternalTennisScoreProjection {
    static func hidesTransientCompletedGameOrdinal(
        rawScore: Int,
        isTieBreak: Bool,
        isDeuce: Bool,
        isLocalProjection: Bool
    ) -> Bool {
        // Both the phone scoreboard and the 1:1 synchronized receiver hide the
        // reducer's one-frame completed-game ordinal. TV projection follows the
        // same display contract; the context flag remains for wire compatibility.
        _ = isLocalProjection
        return rawScore == 4 && !isTieBreak && !isDeuce
    }
}

extension ScoreboardDisplayState {
    func displaysTeamZero(onLeft isLeft: Bool) -> Bool {
        (sportString("team0ScreenSide") == "right") != isLeft
    }

    var supportsTwoSideServer: Bool { displayNeedsTwoSideServerTypes.contains(gameType) }

    /// 旧协议按逻辑队伍发送，iOS 分享端也允许直接传屏幕侧。保留原优先级，
    /// 遇到无法识别的队伍时不再尝试用较低优先级的字段覆盖。
    var projectedServingSide: String? {
        if gameType == "pickleball_doubles" {
            guard let team = projectedServerPlayer?.teamID else { return nil }
            return servingScreenSide(forTeam: team)
        }
        if let team = sportString("servingTeam") ?? sportString("archeryCurrentShooter")
            ?? sportString("guandanBankerTeam") ?? sportString("shengjiBankerTeam") {
            return servingScreenSide(forTeam: team)
        }
        if let side = sportString("servingSide")?.lowercased(), side == "left" || side == "right" {
            return side
        }
        if let team = projectedServerPlayer?.teamID {
            return servingScreenSide(forTeam: team)
        }
        return nil
    }

    /// 匹克球双打的发球序号随伙伴换位变化。旧 isServer、发球队和比分都不能代替真实槽位。
    private var projectedServerPlayer: ScoreboardDisplayPlayer? {
        if gameType != "pickleball_doubles", let server = players?.first(where: { $0.isServer == true }) {
            return server
        }
        guard let raw = sportString("serverSlotIndex"), let slot = Int(raw), (0...3).contains(slot),
              let matches = players?.filter({ $0.order == slot }), matches.count == 1,
              let player = matches.first, player.slot == "top" || player.slot == "bottom" else { return nil }
        return player
    }

    /// 旧版羽毛球双打只发球区和队伍。局内偶数分在右区发球，屏幕左右两队面对面。
    private var badmintonServingCourt: (left: Bool, top: Bool)? {
        guard gameType == "badminton_doubles", let team = sportString("servingTeam"),
              let side = servingScreenSide(forTeam: team) else { return nil }
        let left = side == "left"
        let fromLeftCourt: Bool
        switch sportString("badmintonServerSide") {
        case "L": fromLeftCourt = true
        case "R": fromLeftCourt = false
        default:
            let teamID = displaysTeamZero(onLeft: left) ? "team_0" : "team_1"
            guard let score = teams.first(where: { $0.id == teamID })?.score else { return nil }
            fromLeftCourt = !score.isMultiple(of: 2)
        }
        return (left, left == fromLeftCourt)
    }

    /// 发球槽位是名册下标，不是屏幕座位。缺失名单时不按下标猜测换边后的上下站位。
    var projectedDoublesServer: (left: Bool, top: Bool?)? {
        guard result?.ended != true, appearance.style?.serverIndicatorHidden != true else { return nil }
        let player = projectedServerPlayer
        if gameType == "pickleball_doubles" {
            guard let player, let team = player.teamID, let side = servingScreenSide(forTeam: team) else { return nil }
            return (side == "left", player.isTopOnDisplay(isLeft: side == "left"))
        }
        if player?.isServer != true, let court = badmintonServingCourt {
            return (court.left, court.top)
        }
        if let player, let side = player.teamID.flatMap({ servingScreenSide(forTeam: $0) }) {
            return (side == "left", player.isTopOnDisplay(isLeft: side == "left"))
        }
        switch sportString("serverVisualSlot")?.lowercased() {
        case "left_top": return (true, true)
        case "right_top": return (false, true)
        case "left_bottom": return (true, false)
        case "right_bottom": return (false, false)
        default: break
        }
        guard sportState?["serverSlotIndex"] == nil else { return nil }
        return projectedServingSide.map { ($0 == "left", nil) }
    }

    func sportBoolValue(_ key: String) -> Bool? {
        guard let value = sportState?[key] else { return nil }
        switch value {
        case .boolean(let value): return value
        case .string(let value): return value == "true"
        case .integer(let value): return value != 0
        default: return nil
        }
    }

    /// 主分文案（对齐安卓 formatTwoSideScoreText：网球系按原始分转换，其他项目透传）。
    func formattedTwoSideScore(
        gameType: String,
        isLeft: Bool,
        isLogicalTeam0: Bool,
        rawScoreText: String,
        rawScore: Int,
        isLocalProjection: Bool = false
    ) -> String {
        let isTennisFamily = displayTennisFamilyTypes.contains(gameType)
        guard isTennisFamily else {
            if gameType == "guandan" {
                let rank = sportString(isLogicalTeam0 ? "guandanRedRank" : "guandanBlueRank")
                if let rank, !rank.isEmpty { return rank }
            }
            if gameType == "shengji" {
                let rank = sportString(isLogicalTeam0 ? "shengjiRedRank" : "shengjiBlueRank")
                if let rank, !rank.isEmpty { return rank }
            }
            return rawScoreText
        }
        // 有显示层覆盖（iOS 分享端已格式化）时直接使用。
        if sportString(isLeft ? "leftDisplayScore" : "rightDisplayScore") != nil {
            return rawScoreText
        }
        let isTieBreak = sportBoolValue("tennisIsTieBreak") == true
        let isDeuce = sportBoolValue("tennisIsDeuce") == true
        if isTieBreak { return "\(rawScore)" }
        if gameType == "soft_tennis" {
            let opponent = opponentScore(isLeft: isLeft)
            return formatSoftTennisPoint(rawScore, opponentScore: opponent)
        }
        if isDeuce {
            if sportString("tennisDeuceMode") == "no_ad" { return "40" }
            let advantage = sportString("tennisAdvantage")
            guard let advantage, !advantage.isEmpty, advantage != "none" else { return "40" }
            let advantageScreenSide = servingScreenSide(forTeam: advantage)
            let hasAdvantage = isLeft ? advantageScreenSide == "left" : advantageScreenSide == "right"
            return hasAdvantage ? "Ad" : "40"
        }
        if ExternalTennisScoreProjection.hidesTransientCompletedGameOrdinal(
            rawScore: rawScore,
            isTieBreak: isTieBreak,
            isDeuce: isDeuce,
            isLocalProjection: isLocalProjection
        ) {
            // Completed games can briefly publish ordinal 4 before games/sets
            // catch up. Do not flash a false Ad during that transition.
            return "0"
        }
        return formatTennisPointScore(rawScore)
    }

    private func formatTennisPointScore(_ score: Int) -> String {
        switch score {
        case 0: "0"
        case 1: "15"
        case 2: "30"
        case 3: "40"
        case 4: "Ad"
        default: "--"
        }
    }

    private func formatSoftTennisPoint(_ score: Int, opponentScore: Int) -> String {
        if score <= 3 { return "\(score)" }
        if score - opponentScore == 1 { return "Ad" }
        return "3"
    }

    private func opponentScore(isLeft: Bool) -> Int {
        let isOpponentTeam0 = !displaysTeamZero(onLeft: isLeft)
        let team = teams.first(where: { $0.id == (isOpponentTeam0 ? "team_0" : "team_1") })
        return team?.score ?? 0
    }

    private func servingScreenSide(forTeam teamID: String) -> String? {
        let team0Side = sportString("team0ScreenSide") == "right" ? "right" : "left"
        switch teamID.lowercased() {
        case "team_0", "team0", "0", "red": return team0Side
        case "team_1", "team1", "1", "blue": return team0Side == "left" ? "right" : "left"
        default: return nil
        }
    }
}
