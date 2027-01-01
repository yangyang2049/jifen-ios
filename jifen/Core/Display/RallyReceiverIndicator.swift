import Foundation

/// 双打接发人标记（对齐鸿蒙 `scoreboard_style_receiver_indicator` / `ReceiverIndicator`）。
/// 覆盖乒乓球双打、网球双打、板式网球及软式网球双打；其余项目不显示接发标记。
enum RallyReceiverIndicator {
    static let gameType = "pingpong_doubles"
    private static let doublesGameTypes: Set<String> = [
        "pingpong_doubles", "tennis_doubles", "padel"
    ]

    static func isSupported(_ gameType: String, competitionFormat: String? = nil) -> Bool {
        if doublesGameTypes.contains(gameType) { return true }
        if gameType == "soft_tennis" { return competitionFormat != "singles" }
        return false
    }

    /// 接发拍与发球指示同色；`sport`（项目图标）样式跟随鸿蒙/安卓使用浅色 `#F2F2F2`。
    static func colorHex(serverIndicatorStyle: String?, serverIndicatorColorHex: String?) -> String {
        if serverIndicatorStyle == "sport" { return "#F2F2F2" }
        let raw = (serverIndicatorColorHex ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? "#30D158" : raw
    }

    /// 是否显示接发拍：发球指示可见是总开关；完赛隐藏；双打项目单独开关控制。
    static func isVisible(
        gameType: String,
        ended: Bool,
        serverIndicatorHidden: Bool?,
        receiverIndicatorHidden: Bool?,
        competitionFormat: String? = nil
    ) -> Bool {
        isSupported(gameType, competitionFormat: competitionFormat)
            && !ended
            && serverIndicatorHidden != true
            && receiverIndicatorHidden != true
    }

    struct ScreenTarget: Equatable, Sendable {
        let isLeft: Bool
        let topRow: Bool
    }

    /// 根据投屏 `sportState.receiverSlotIndex` 与 `players` 定位接发人所在屏幕格。
    /// 槽位沿用鸿蒙/安卓逻辑槽位：0/2 属于 team_0，1/3 属于 team_1；`players.order` 与槽位一致，
    /// 缺失或旧帧时回落到槽位奇偶推断；屏幕左右由 `team0ScreenSide` 决定。
    static func screenTarget(
        gameType: String,
        receiverSlotIndex: Int?,
        team0ScreenSide: String?,
        players: [ScoreboardDisplayPlayer]?,
        competitionFormat: String? = nil
    ) -> ScreenTarget? {
        guard isSupported(gameType, competitionFormat: competitionFormat),
              let slot = receiverSlotIndex, (0...3).contains(slot) else { return nil }
        let normalized = ((slot % 4) + 4) % 4
        let player = players?.first { $0.order == normalized }
        let isTeam0: Bool = {
            if let teamID = player?.teamID {
                if teamID == "team_1" { return false }
                if teamID == "team_0" { return true }
            }
            return normalized == 0 || normalized == 2
        }()
        let topRow: Bool = {
            if let slotName = player?.slot {
                if slotName == "bottom" { return false }
                if slotName == "top" { return true }
            }
            return normalized == 0 || normalized == 1
        }()
        let team0OnRight = team0ScreenSide == "right"
        let isLeft = isTeam0 ? !team0OnRight : team0OnRight
        return ScreenTarget(isLeft: isLeft, topRow: player?.isTopOnDisplay(isLeft: isLeft) ?? topRow)
    }

    /// 从投屏状态直接解析接发人屏幕格；未显示时返回 nil。
    static func screenTarget(from state: ScoreboardDisplayState) -> ScreenTarget? {
        guard isVisible(
            gameType: state.gameType,
            ended: state.result?.ended == true,
            serverIndicatorHidden: state.appearance.style?.serverIndicatorHidden,
            receiverIndicatorHidden: state.appearance.style?.receiverIndicatorHidden,
            competitionFormat: state.sportString("competitionFormat")
        ) else { return nil }
        return screenTarget(
            gameType: state.gameType,
            receiverSlotIndex: state.sportInt("receiverSlotIndex"),
            team0ScreenSide: state.sportString("team0ScreenSide"),
            players: state.players,
            competitionFormat: state.sportString("competitionFormat")
        )
    }
}
extension ScoreboardDisplayPlayer {
    /// left_top/right_top 已经是屏幕格，team_0_top/team_1_top 则以各队自己的视角描述位置。
    func isTopOnDisplay(isLeft: Bool) -> Bool {
        if id == "left_top" || id == "right_top" { return true }
        if id == "left_bottom" || id == "right_bottom" { return false }
        let top = slot == "top" || (slot != "bottom" && order < 2)
        let logical = id.hasPrefix("team_0_") || id.hasPrefix("team_1_")
        return logical && !isLeft ? !top : top
    }
}
