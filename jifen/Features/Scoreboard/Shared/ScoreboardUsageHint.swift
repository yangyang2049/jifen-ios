import Foundation
import Observation
import ScoreCore
import SwiftUI

/// 对齐安卓 ScoreboardUsageHintHelper：双击减分的支持项目清单与提示文案选择。
enum ScoreboardUsageHintHelper {
    nonisolated static func supportsDoubleTapSubtract(_ gameType: ScoreCore.GameType) -> Bool {
        switch gameType {
        case .pingpong, .pingpongDoubles,
             .badminton, .badmintonDoubles,
             .shuttlecock, .squash,
             .volleyball, .beachVolleyball, .airVolleyball,
             .pickleball, .pickleballDoubles,
             .tennis, .tennisDoubles, .softTennis, .padel,
             .football, .football5v5,
             .foosball, .foosballDoubles,
             .billiards, .eightBall,
             .simpleScore, .multiScoreboard:
            return true
        default:
            return false
        }
    }

    nonisolated static func doubleTapHintLocalizationKey(_ gameType: ScoreCore.GameType) -> String {
        switch gameType {
        case .eightBall: "scoreboard_usage_hint_double_tap_rack"
        case .multiScoreboard: "scoreboard_usage_hint_double_tap_player"
        default: "scoreboard_usage_hint_double_tap_point"
        }
    }

    /// 对齐安卓：斗地主/掼蛋/升级/UNO/多分数板屏固定传 touchGuardEnabled=false，
    /// 不启用防误触，使用说明中也不出现防误触行。
    nonisolated static func disablesTouchGuard(_ gameType: ScoreCore.GameType) -> Bool {
        switch gameType {
        case .doudizhu, .guandan, .shengji, .uno, .mahjong, .multiScoreboard:
            return true
        default:
            return false
        }
    }
}

struct ScoreboardUsageHintDescriptor: Equatable, Hashable, Identifiable {
    enum PoolGuide: String, CaseIterable {
        case rotation, suits, five, randomFive = "random_five"
        case classic, shots, tournament

        var game: ScoreCore.GameType {
            switch self {
            case .rotation, .suits, .five, .randomFive: .eightBall
            case .classic, .shots, .tournament: .nineBall
            }
        }

        static func eight(_ mode: ThreePoolMode, rules: ThreeEightRules) -> Self? {
            switch mode {
            case .race: nil
            case .rotation: .rotation
            case .three: rules.five ? (rules.randomGroups ? .randomFive : .five) : .suits
            }
        }

        static func nine(version: Int, config: NineBallChaseConfig, hasTable: Bool) -> Self? {
            if version == 1 { return .classic }
            if version == 3 && config.ruleFamily == .tournament { return .tournament }
            return hasTable ? .shots : nil
        }
    }

    let gameType: ScoreCore.GameType
    let poolGuide: PoolGuide?
    private var archeryTiePoints = 5
    var pingPongTarget = 11
    var pingPongServeEveryFive = false

    init(gameType: ScoreCore.GameType) {
        self.gameType = gameType
        self.poolGuide = nil
    }

    init(poolGuide: PoolGuide) {
        self.gameType = poolGuide.game
        self.poolGuide = poolGuide
    }

    var id: String { scoreboardPersistenceID }

    // Keep existing race / score-only keys and give each different set of controls its own flag.
    var scoreboardPersistenceID: String {
        gameType.rawValue + (poolGuide.map { "_" + $0.rawValue } ?? "")
    }

    var localizationKey: String {
        if let poolGuide { return "hint_pool_" + poolGuide.rawValue }
        return switch gameType {
        case .football: "scoreboard_usage_hint_football"
        case .football5v5: "scoreboard_usage_hint_football_5v5"
        case .basketball: "scoreboard_usage_hint_basketball"
        case .basketballTraining: "scoreboard_usage_hint_basketball_training"
        case .footballShootingTraining: "scoreboard_usage_hint_football_shooting_training"
        case .douniu: "scoreboard_usage_hint_douniu"
        case .threeBasketball: "scoreboard_usage_hint_three_basketball"
        case .volleyball: "scoreboard_usage_hint_volleyball"
        case .airVolleyball: "scoreboard_usage_hint_air_volleyball"
        case .beachVolleyball: "scoreboard_usage_hint_beach_volleyball"
        case .pingpong: "scoreboard_usage_hint_pingpong"
        case .pingpongDoubles: "scoreboard_usage_hint_pingpong_doubles"
        case .tennis: "scoreboard_usage_hint_tennis"
        case .tennisDoubles: "scoreboard_usage_hint_tennis_doubles"
        case .badminton: "scoreboard_usage_hint_badminton"
        case .badmintonDoubles: "scoreboard_usage_hint_badminton_doubles"
        case .shuttlecock: "scoreboard_usage_hint_shuttlecock"
        case .squash: "scoreboard_usage_hint_squash"
        case .softTennis: "scoreboard_usage_hint_soft_tennis"
        case .padel: "scoreboard_usage_hint_padel"
        case .pickleball: "scoreboard_usage_hint_pickleball"
        case .pickleballDoubles: "scoreboard_usage_hint_pickleball_doubles"
        case .archeryDual: "scoreboard_usage_hint_archery"
        case .boxing: "scoreboard_usage_hint_boxing"
        case .billiards: "scoreboard_usage_hint_billiards"
        case .eightBall: "scoreboard_usage_hint_eight_ball"
        case .nineBall: "hint_pool_score"
        case .snooker: "scoreboard_usage_hint_snooker"
        case .guandan: "scoreboard_usage_hint_guandan"
        case .shengji: "scoreboard_usage_hint_shengji"
        case .uno: "scoreboard_usage_hint_uno"
        case .doudizhu: "scoreboard_usage_hint_doudizhu"
        case .mahjong: "mahjong_instructions_body"
        case .foosball: "scoreboard_usage_hint_foosball"
        case .foosballDoubles: "scoreboard_usage_hint_foosball_doubles"
        case .simpleScore: "scoreboard_usage_hint_simple_score"
        case .multiScoreboard: "scoreboard_usage_hint_multi_scoreboard"
        }
    }

    var localizedMessage: String {
        let message = NSLocalizedString(localizationKey, comment: "Scoreboard-specific usage instructions")
        guard gameType == .archeryDual, archeryTiePoints != 5 else { return message }
        // Keep the localized score separator used in the existing singles instructions.
        return ["–", ":", "対"].reduce(message) { text, separator in
            text.replacingOccurrences(of: "5" + separator + "5", with: "\(archeryTiePoints)\(separator)\(archeryTiePoints)")
        }
    }

    /// 对齐安卓 ScoreboardUsageHintHelper.scoreboardUsageHintResIds：
    /// 基础说明 + （双击减分开启且该项目支持时）双击说明 + （防误触开启时）防误触说明。
    var hintLineLocalizationKeys: [String] {
        var keys = [localizationKey]
        // These boards have action panels rather than tap-to-increment score areas.
        if poolGuide != nil || [.nineBall, .snooker, .basketballTraining, .footballShootingTraining, .douniu].contains(gameType) { return keys }
        let preferences = PreferencesManager.shared
        if preferences.scoreboardDoubleTapSubtractEnabled,
           ScoreboardUsageHintHelper.supportsDoubleTapSubtract(gameType) {
            keys.append(ScoreboardUsageHintHelper.doubleTapHintLocalizationKey(gameType))
        }
        if preferences.scoreboardTouchGuardEnabled,
           !ScoreboardUsageHintHelper.disablesTouchGuard(gameType) {
            keys.append("scoreboard_usage_hint_touch_guard")
        }
        return keys
    }

    var hintLines: [String] {
        // 对齐安卓：每条资源按 \n 拆分为独立行，空行过滤。
        hintLineLocalizationKeys
            .map { $0 == localizationKey ? localizedMessage : NSLocalizedString($0, comment: "Scoreboard-specific usage instructions") }
            .flatMap { $0.components(separatedBy: "\n") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    static func resolve(
        gameType: GameType,
        setup: SportsSetupResult?,
        exactGameType: ScoreCore.GameType? = nil
    ) -> ScoreboardUsageHintDescriptor? {
        guard let resolved = exactGameType ?? gameType.scoreCoreGameType(
            isSingles: setup?.isSingles != false
        ) else { return nil }
        if let setup {
            if resolved == .eightBall,
               let guide = PoolGuide.eight(setup.threePoolMode, rules: setup.threePoolThreeEightRules) {
                return .init(poolGuide: guide)
            }
            if resolved == .nineBall,
               case let .nineBall(_, config)? = setup.billiardsConfiguration(for: .nineBall),
               let guide = PoolGuide.nine(version: setup.nineBallRuleVersion ?? 3, config: config,
                                          hasTable: config.shotBallCount != nil && setup.linkedWatchSessionId == nil) {
                return .init(poolGuide: guide)
            }
        }
        var descriptor = ScoreboardUsageHintDescriptor(gameType: resolved)
        if resolved == .pingpong || resolved == .pingpongDoubles {
            descriptor.pingPongServeEveryFive = setup?.pingPongRules.usesFivePointService == true
            descriptor.pingPongTarget = setup?.pingPongRules.pointsToWinSet ?? 11
        }
        if resolved == .archeryDual {
            descriptor.archeryTiePoints = ArcheryMatchRules.forFormat(setup?.competitionFormat).setPointsToWin - 1
        }
        return descriptor
    }
}

struct ScoreboardUsageHintStore {
    /// This namespace is permanent: app updates must never change it or clear
    /// its values. Only uninstalling/clearing app data may reset the flags.
    static let keyPrefix = "scoreboard_usage_hint_shown_once_"
    private static let legacyKeyPrefix = "scoreboard_usage_hint_shown_v1_"

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func hasShown(_ descriptor: ScoreboardUsageHintDescriptor) -> Bool {
        if defaults.bool(forKey: key(for: descriptor)) {
            return true
        }

        // Preserve the exact singles/doubles flag written by earlier builds.
        return defaults.bool(forKey: Self.legacyKeyPrefix + descriptor.scoreboardPersistenceID)
    }

    func markShown(_ descriptor: ScoreboardUsageHintDescriptor) {
        defaults.set(true, forKey: key(for: descriptor))
    }

    func key(for descriptor: ScoreboardUsageHintDescriptor) -> String {
        Self.keyPrefix + descriptor.scoreboardPersistenceID
    }

    func removeAllShownFlags() {
        for key in defaults.dictionaryRepresentation().keys where
            key.hasPrefix(Self.keyPrefix) || key.hasPrefix(Self.legacyKeyPrefix) {
            defaults.removeObject(forKey: key)
        }
    }
}

enum ScoreboardUsageHintAutomaticPresentationPolicy {
    static func allows(
        requested: Bool,
        setup: SportsSetupResult?
    ) -> Bool {
        guard requested else { return false }
        return setup?.startOnWatch != true && setup?.linkedWatchSessionId == nil
    }

    /// 羽毛球双打等开局弹窗不在使用说明之前弹出：入口统一先展示使用说明，
    /// 关闭后再放行计分板内部的开局弹窗（见 ScoreboardEntryPresentation）。
}

@MainActor
@Observable
final class ScoreboardUsageHintCoordinator {
    private(set) var descriptor: ScoreboardUsageHintDescriptor
    private let store: ScoreboardUsageHintStore
    private(set) var isPresented = false
    private static var didPrepareUITestState = false

    init(
        descriptor: ScoreboardUsageHintDescriptor,
        store: ScoreboardUsageHintStore? = nil
    ) {
        self.descriptor = descriptor
        self.store = store ?? ScoreboardUsageHintStore()
        Self.prepareUITestStateIfRequested(store: self.store)
    }

    /// 弹窗据此区分「首次打开」（须滑到末页才能关）与「菜单回看」（常驻知道了）。
    /// 展示时现读，避免 init 到展示之间被 UI 测试复位等操作弄脏。
    var alreadyShown: Bool {
        store.hasShown(descriptor)
    }

    // Resumed games can lack setup data. Use the restored board before showing its guide.
    func usePingPongTarget(_ target: Int, everyFive: Bool = false) {
        guard descriptor.gameType == .pingpong || descriptor.gameType == .pingpongDoubles,
              descriptor.pingPongTarget != target || descriptor.pingPongServeEveryFive != everyFive else { return }
        descriptor.pingPongServeEveryFive = everyFive
        descriptor.pingPongTarget = target
    }

    func usePoolGuide(_ guide: ScoreboardUsageHintDescriptor.PoolGuide?) {
        guard guide != descriptor.poolGuide else { return }
        descriptor = guide.map { .init(poolGuide: $0) } ?? .init(gameType: descriptor.gameType)
    }

    @discardableResult
    func presentAutomaticallyIfNeeded() -> Bool {
        guard !Self.skipsAutomaticPresentationForUITests,
              !store.hasShown(descriptor) else { return false }
        isPresented = true
        return true
    }

    func presentFromMenu() {
        isPresented = true
    }

    func dismissAndMarkShown() {
        store.markShown(descriptor)
        isPresented = false
    }

    private static var skipsAutomaticPresentationForUITests: Bool {
#if DEBUG
        ProcessInfo.processInfo.arguments.contains("-UITestSkipScoreboardUsageHints")
#else
        false
#endif
    }

    private static func prepareUITestStateIfRequested(store: ScoreboardUsageHintStore) {
#if DEBUG
        guard !didPrepareUITestState,
              ProcessInfo.processInfo.arguments.contains("-UITestResetScoreboardUsageHints") else { return }
        didPrepareUITestState = true
        store.removeAllShownFlags()
#endif
    }
}

private struct ScoreboardUsageHintCoordinatorEnvironmentKey: EnvironmentKey {
    static let defaultValue: ScoreboardUsageHintCoordinator? = nil
}

private struct ScoreboardUsageHintPresenterEnvironmentKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    var scoreboardUsageHintCoordinator: ScoreboardUsageHintCoordinator? {
        get { self[ScoreboardUsageHintCoordinatorEnvironmentKey.self] }
        set { self[ScoreboardUsageHintCoordinatorEnvironmentKey.self] = newValue }
    }


    var scoreboardUsageHintPresenter: (() -> Void)? {
        get { self[ScoreboardUsageHintPresenterEnvironmentKey.self] }
        set { self[ScoreboardUsageHintPresenterEnvironmentKey.self] = newValue }
    }
}

struct ScoreboardUsageHintDialogMetrics: Equatable {
    let titleFontSize: CGFloat
    let bodyFontSize: CGFloat
    let bodyLineSpacing: CGFloat
    let buttonFontSize: CGFloat
    let buttonHeight: CGFloat
    let contentSpacing: CGFloat
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat

    static func resolve(isPad: Bool, compactHeight: Bool) -> Self {
        if isPad {
            return ScoreboardUsageHintDialogMetrics(
                titleFontSize: compactHeight ? 20 : 24,
                bodyFontSize: compactHeight ? 17 : 19,
                bodyLineSpacing: compactHeight ? 4 : 7,
                buttonFontSize: compactHeight ? 17 : 18,
                buttonHeight: compactHeight ? 44 : 50,
                contentSpacing: compactHeight ? 10 : 20,
                horizontalPadding: compactHeight ? 16 : 28,
                verticalPadding: compactHeight ? 12 : 22
            )
        }

        return ScoreboardUsageHintDialogMetrics(
            titleFontSize: compactHeight ? 18 : 20,
            bodyFontSize: 17,
            bodyLineSpacing: 4,
            buttonFontSize: 16,
            buttonHeight: 44,
            contentSpacing: compactHeight ? 10 : 16,
            horizontalPadding: compactHeight ? 16 : 22,
            verticalPadding: compactHeight ? 12 : 18
        )
    }
}

private struct ScoreboardUsageHintBodyHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct ScoreboardUsageHintDialog: View {
    let descriptor: ScoreboardUsageHintDescriptor
    var alreadyShown = false
    let onDismiss: () -> Void

    @State private var bodyTextHeight: CGFloat = 0

    @ViewBuilder private func hintRow(_ line: String) -> some View {
        if let icon = line.first, icon.unicodeScalars.first?.properties.isEmoji == true,
           !icon.isNumber, line.dropFirst().first?.isWhitespace == true {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Group {
                    if icon == "➕" { Image(systemName: "plus.circle.fill") }
                    else if icon == "⚫" { Image(systemName: "8.circle.fill") }
                    else { Text(String(icon)) }
                }
                .frame(width: 20)
                .accessibilityHidden(true)
                Text(String(line.dropFirst().drop(while: { $0.isWhitespace })))
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text(line).fixedSize(horizontal: false, vertical: true)
        }
    }

    var body: some View {
        if let pages = UsageHintAnimatedPages.pages(for: descriptor) {
            ScoreboardUsageHintAnimatedDialog(
                pages: pages,
                alreadyShown: alreadyShown,
                onDismiss: onDismiss
            )
        } else {
        GeometryReader { proxy in
            let compactHeight = proxy.size.height < 420
            let metrics = ScoreboardUsageHintDialogMetrics.resolve(
                isPad: Theme.usesPadLayout,
                compactHeight: compactHeight
            )
            let dialogWidth = Theme.dialogWidth(
                availableWidth: proxy.size.width,
                phonePreferredWidth: proxy.size.width > proxy.size.height ? 460 : 360,
                padPreferredWidth: 480
            )
            let maximumBodyHeight = max(
                88,
                min(480, proxy.size.height * 0.94 - (compactHeight ? 116 : 168))
            )

            ZStack {
                Theme.scoreboardDialogScrim
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { }

                VStack(spacing: metrics.contentSpacing) {
                    Text(NSLocalizedString(
                        "scoreboard_usage_hint_title",
                        value: "使用说明",
                        comment: ""
                    ))
                    .font(.system(size: metrics.titleFontSize, weight: .bold))
                    .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                    .frame(maxWidth: .infinity)

                    // 对齐安卓 ScoreboardUsageHintDialog：每条说明独立成行（含动态追加的
                    // 双击减分/防误触说明），短说明按内容收缩高度，只有长说明才撑到
                    // maximumBodyHeight 出现滚动。
                    ScrollView {
                        VStack(alignment: .leading, spacing: compactHeight ? 5 : 8) {
                            ForEach(Array(descriptor.hintLines.enumerated()), id: \.offset) { _, line in
                                hintRow(line)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .font(.system(size: metrics.bodyFontSize))
                        .lineSpacing(metrics.bodyLineSpacing)
                        .foregroundStyle(Theme.scoreboardDialogTextPrimary.opacity(0.86))
                        .background(
                            GeometryReader { textGeometry in
                                Color.clear.preference(
                                    key: ScoreboardUsageHintBodyHeightKey.self,
                                    value: textGeometry.size.height
                                )
                            }
                        )
                        .accessibilityIdentifier("scoreboard_usage_hint_body")
                    }
                    .scrollIndicators(.automatic)
                    .frame(height: bodyTextHeight > 0 ? min(bodyTextHeight, maximumBodyHeight) : maximumBodyHeight)
                    .onPreferenceChange(ScoreboardUsageHintBodyHeightKey.self) { bodyTextHeight = $0 }

                    Button(action: onDismiss) {
                        Text(NSLocalizedString(
                            "scoreboard_usage_hint_got_it",
                            value: "知道了",
                            comment: ""
                        ))
                        .font(.system(size: metrics.buttonFontSize, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: metrics.buttonHeight)
                        .background(Theme.accentColor)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("scoreboard_usage_hint_confirm")
                }
                .padding(.horizontal, metrics.horizontalPadding)
                .padding(.vertical, metrics.verticalPadding)
                .frame(width: dialogWidth)
                .background(Theme.scoreboardDialogSurface)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.2), radius: 24, x: 0, y: 10)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("scoreboard_usage_hint_dialog")
            }
        }
        .ignoresSafeArea()
        }
    }
}
