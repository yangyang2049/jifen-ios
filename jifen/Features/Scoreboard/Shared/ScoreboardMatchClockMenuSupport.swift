import SwiftUI

/// 统一简单计分 / 掼蛋 / 升级的「时间显示」菜单项、时钟绑定与提示文案。
@MainActor
enum ScoreboardMatchClockSupport {
    static let toggleActionID = "toggleMatchTime"

    static func menuItem(
        for gameType: GameType,
        session: ScoreboardMatchClockSession?
    ) -> ScoreboardMenuItem {
        let visible = session?.isVisible
            ?? PreferencesManager.shared.scoreboardMatchTimeVisible(for: gameType)
        return ScoreboardMenuItem(
            // 开关类卡片恒定文案，状态交给颜色（对齐安卓 contentColor / 鸿蒙 activeColor）。
            title: NSLocalizedString("scoreboard_match_time_menu", value: "时间显示", comment: ""),
            action: toggleActionID,
            group: .tools,
            icon: "clock",
            keepDialogOpen: true,
            activeColor: visible ? Theme.primary : nil
        )
    }

    static func bind(
        session: ScoreboardMatchClockSession?,
        startedAt: Date,
        initialSetup: SportsSetupResult?,
        initialResumeSessionId: String?,
        visibilityDidChange: ((Bool) -> Void)? = nil
    ) {
        guard let session else { return }
        var visible = initialSetup?.showMatchTime ?? session.isVisible
        if let recordId = initialResumeSessionId,
           let record = ManualResumeSessionStore.load(recordID: recordId),
           let restored = scoreboardBool(
               record.projectConfiguration?["showMatchTime"]
                   ?? record.extraData?["showMatchTime"]
           ) {
            visible = restored
        }
        session.bind(
            startedAt: startedAt,
            isVisible: visible,
            visibilityDidChange: visibilityDidChange
        )
    }

    @discardableResult
    static func toggle(
        session: ScoreboardMatchClockSession?,
        for gameType: GameType
    ) -> Bool? {
        guard let session else { return nil }
        session.isVisible.toggle()
        PreferencesManager.shared.setScoreboardMatchTimeVisible(session.isVisible, for: gameType)
        return session.isVisible
    }

    static func localizedToast(visible: Bool) -> String {
        NSLocalizedString(
            visible ? "scoreboard_match_time_shown_toast" : "scoreboard_match_time_hidden_toast",
            value: visible ? "已显示比赛时间" : "已隐藏比赛时间",
            comment: ""
        )
    }
}
