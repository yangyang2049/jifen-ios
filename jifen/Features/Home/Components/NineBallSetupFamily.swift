import ScoreCore

/// Setup-level nine-ball family. `.classic` is the restored legacy cumulative
/// scoring ("叠分", ruleVersion 1): six events where the scorer gains points and
/// the opponent's score stays unchanged. It persists as the folk rule family so
/// records, resumes and older builds keep reading the same point config.
enum NineBallSetupFamily: String, CaseIterable, Identifiable {
    case classic, folk, tournament

    var id: String { rawValue }

    var ruleFamily: NineBallRuleFamily { self == .tournament ? .tournament : .folk }
    var ruleVersion: Int { self == .classic ? 1 : 3 }
    var allowsThreeOrFourPlayers: Bool { self != .tournament }
    var isClassic: Bool { self == .classic }

    var title: String {
        switch self {
        case .classic: nineBallText("nine_ball_legacy_rules", "Classic")
        case .folk: nineBallText("nine_ball_folk", "Casual chase")
        case .tournament: nineBallText("nine_ball_tournament", "Tournament points")
        }
    }

    /// Editable point rows, in the order the setup dialog lists them.
    var pointFields: [NineBallPointField] {
        switch self {
        case .classic: [.bigGold, .smallGold, .goldenNine, .normalWin, .ballInHand, .foul]
        case .folk: [.bigGold, .smallGold, .goldenNine, .normalWin, .foul]
        case .tournament: [.bigGold, .smallGold, .normalWin, .foul, .thirdFoul]
        }
    }

    func restoringPreset(_ current: NineBallChaseConfig) -> NineBallChaseConfig {
        let defaults = preset(scheme: current.pointScheme)
        if self == .tournament {
            var result = current
            for field in pointFields {
                result[keyPath: field.keyPath] = defaults[keyPath: field.keyPath]
            }
            return result
        }
        var result = defaults
        result.shotBallCount = current.shotBallCount
        result.folkRules = current.folkRules
        if self == .folk { result.ballInHand = current.ballInHand }
        return result
    }

    /// Compact summary order used above the point editor and in the guide.
    var summaryFields: [NineBallPointField] {
        switch self {
        case .classic: pointFields
        case .folk: [.foul, .normalWin, .smallGold, .bigGold, .goldenNine]
        case .tournament: [.foul, .normalWin, .smallGold, .bigGold]
        }
    }

    func preset(scheme: NineBallPointScheme = .standard) -> NineBallChaseConfig {
        switch self {
        case .classic:
            return NineBallChaseConfig(goldenNine: 8, penaltyRules: .default)
        case .folk:
            var config = NineBallChaseConfig.preset(scheme, family: .folk)
            config.penaltyRules = .default
            // 新建民间设置默认关闭让杆翻倍；已显式开启的保存配置与旧档历史保持原值。
            config.handoffDoubleEnabled = false
            // 新建默认关闭指定球奖励（保留 3、6 号各 2 分初始分值），需用户手动开启。
            config.folkRules = .disabledDefault
            return config
        case .tournament:
            return .preset(.standard, family: .tournament)
        }
    }

    /// A missing version keeps the pre-classic behaviour: only tournament is a
    /// distinct family, everything else starts as casual chase.
    static func family(forRuleVersion version: Int?, ruleFamily: NineBallRuleFamily) -> NineBallSetupFamily {
        if version == 1 { return .classic }
        return ruleFamily == .tournament ? .tournament : .folk
    }
}
