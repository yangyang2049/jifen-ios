import Foundation
import ScoreCore

/// 羽毛球双打开赛前的站位草稿。
///
/// 只描述弹窗里的三处预览选择，不进入比赛状态：确认之前球员换位与交换场地
/// 既不写入 RallyMatchState，也不落盘为草稿。对齐鸿蒙 BadmintonOpeningCourtDialog
/// 的 @Local redSwapped/blueSwapped/endsSwapped。
nonisolated struct BadmintonOpeningCourt: Codable, Hashable, Sendable {
    var redSwapped: Bool = false
    var blueSwapped: Bool = false
    var endsSwapped: Bool = false

    static let initial = BadmintonOpeningCourt()

    /// 屏幕上左半场是否属于逻辑队 0（红 / team_0）。
    /// 与鸿蒙 isRedHalf(screenLeft) { screenLeft !== endsSwapped } 等价。
    var redIsOnScreenLeft: Bool { !endsSwapped }

    func isRedHalf(screenLeft: Bool) -> Bool {
        screenLeft == redIsOnScreenLeft
    }

    /// 某半场的上下行对应哪一侧服务区。左半场首行是左区，右半场首行是右区，
    /// 保证每名队员在自己面向球网时的左右区不随换场改变。
    static func isRightCourt(screenLeft: Bool, topRow: Bool) -> Bool {
        topRow ? !screenLeft : screenLeft
    }

    /// 该半场此刻是在发球还是在接发（发球方始终占右区）。
    func servesOnHalf(screenLeft: Bool, servingTeam0: Bool) -> Bool {
        isRedHalf(screenLeft: screenLeft) == servingTeam0
    }

    /// 预览里某个半场某一行的球员槽位（0=红 A，1=蓝 A，2=红 B，3=蓝 B）。
    func playerSlot(screenLeft: Bool, topRow: Bool) -> DoublesPlayerSlotIndex {
        badmintonPlayerAtServiceCourt(
            team0: isRedHalf(screenLeft: screenLeft),
            rightCourt: Self.isRightCourt(screenLeft: screenLeft, topRow: topRow),
            team0CourtOrderSwapped: redSwapped,
            team1CourtOrderSwapped: blueSwapped
        )
    }

    /// 某一半场右区（整格高亮的那一格）的球员槽位。
    func highlightedSlot(screenLeft: Bool) -> DoublesPlayerSlotIndex {
        let rightRowIsTop = Self.isRightCourt(screenLeft: screenLeft, topRow: true)
        return playerSlot(screenLeft: screenLeft, topRow: rightRowIsTop)
    }

    func swappedPlayers(screenLeft: Bool) -> BadmintonOpeningCourt {
        var next = self
        if isRedHalf(screenLeft: screenLeft) {
            next.redSwapped.toggle()
        } else {
            next.blueSwapped.toggle()
        }
        return next
    }

    func swappingEnds() -> BadmintonOpeningCourt {
        var next = self
        next.endsSwapped.toggle()
        return next
    }
}

/// 确认后的落库：只改左右站位与两队所在半场，完全不动逻辑队号、成员身份、
/// 队名、分数与赛制。对齐鸿蒙 confirmOpeningCourt 里的
/// swapTeamSlots + team0ScreenSide + setInitialServingTeam。
extension BadmintonOpeningCourt {
    func openingSlot(red: Bool, sport: ScoreCore.GameType) -> Int {
        let alternate = red ? redSwapped : blueSwapped
        let bottom: Bool = switch sport {
        case .pingpongDoubles, .tennisDoubles: alternate
        case .pickleballDoubles: !alternate
        default: red != alternate
        }
        return (red ? 0 : 1) + (bottom ? 2 : 0)
    }

    func applying(to state: RallyMatchState) -> RallyMatchState {
        guard var doubles = state.doubles else { return state }
        let red = state.servingSide == .left
        switch doubles.rotation {
        case .pingPong:
            var rotation = createPingPongDoublesRotation(
                openingServerSlotIndex: openingSlot(red: red, sport: .pingpongDoubles),
                openingReceiverSlotIndex: openingSlot(red: !red, sport: .pingpongDoubles)
            )
            rotation.confirmedOpeningOrder = true
            doubles.rotation = .pingPong(rotation)
        case .pickleball(var rotation):
            rotation.team0PartnersSwapped = redSwapped
            rotation.team1PartnersSwapped = blueSwapped
            rotation.serverSlotIndex = openingSlot(red: red, sport: .pickleballDoubles)
            refreshPickleballDoublesSlots(&rotation, servingTeam0: red)
            doubles.rotation = .pickleball(rotation)
        default:
            return BadmintonOpeningCourtLayout.apply(self, to: state)
        }
        return BadmintonOpeningCourtLayout.rebase(state, doubles: doubles, endsSwapped: endsSwapped)
    }
}

nonisolated enum BadmintonOpeningCourtLayout {
    /// - Parameters:
    ///   - court: 弹窗里已确认的预览选择。
    ///   - state: 尚未开始的草稿状态（0:0、无动作、无记录）。
    static func apply(_ court: BadmintonOpeningCourt, to state: RallyMatchState) -> RallyMatchState {
        guard var doubles = state.doubles,
              case .badminton(var rotation) = doubles.rotation else { return state }

        if court.redSwapped { rotation.team0CourtOrderSwapped.toggle() }
        if court.blueSwapped { rotation.team1CourtOrderSwapped.toggle() }

        // 首发队身份由 servingSide（逻辑边）承载，换场只影响屏幕摆放，
        // 因此槽位按「该队 0 分即右区发球」重算即可。
        let servingTeam0 = state.servingSide == .left
        let servingScore = servingTeam0 ? state.leftPoints : state.rightPoints
        let rightCourt = servingScore.isMultiple(of: 2)
        rotation.serverSlotIndex = badmintonPlayerAtServiceCourt(
            team0: servingTeam0,
            rightCourt: rightCourt,
            team0CourtOrderSwapped: rotation.team0CourtOrderSwapped,
            team1CourtOrderSwapped: rotation.team1CourtOrderSwapped
        )
        rotation.receiverSlotIndex = badmintonPlayerAtServiceCourt(
            team0: !servingTeam0,
            rightCourt: rightCourt,
            team0CourtOrderSwapped: rotation.team0CourtOrderSwapped,
            team1CourtOrderSwapped: rotation.team1CourtOrderSwapped
        )
        doubles.rotation = .badminton(rotation)

        return rebase(state, doubles: doubles, endsSwapped: court.endsSwapped)
    }

    static func rebase(_ state: RallyMatchState, doubles: RallyDoublesState, endsSwapped: Bool) -> RallyMatchState {
        var next = state
        next.doubles = doubles
        next.sidesSwapped = endsSwapped
        // 本局重放基线同步到确认后的摆放，撤销第一分不能退回确认前的站位。
        if let replay = next.currentSetReplay {
            next.currentSetReplay = RallyCurrentSetReplay(
                baselineLeftPoints: replay.baselineLeftPoints,
                baselineRightPoints: replay.baselineRightPoints,
                baselineServingSide: replay.baselineServingSide,
                baselineFirstServerInSet: replay.baselineFirstServerInSet,
                baselineSidesSwapped: endsSwapped,
                baselineDoubles: doubles,
                actions: replay.actions
            )
        }
        return next
    }
}

/// 双打首局开赛站位确认策略（Setup 阶段与计分板回退阶段共用）。
nonisolated enum DoublesOpeningCourtPolicy {
    /// 返回在 Setup 页面需要弹出首局站位确认的双打项目；无需确认的项目返回 nil。
    ///
    /// 覆盖羽毛球双打、乒乓球双打、匹克球双打、网球双打、软式网球双打与板式网球（默认双打）；
    /// 单打、桌上足球双打、毽球、沙滩排球、斯诺克/黑八双打等无需站位确认的项目返回 nil。
    static func setupOpeningCourtSport(
        for gameType: GameType,
        isSingles: Bool,
        inGroup: Bool = false
    ) -> ScoreCore.GameType? {
        if inGroup {
            guard !isSingles else { return nil }
            switch gameType {
            case .badminton: return .badmintonDoubles
            case .pingpong: return .pingpongDoubles
            case .pickleball: return .pickleballDoubles
            case .tennis: return .tennisDoubles
            default: return nil
            }
        }
        switch gameType {
        case .badminton:
            return isSingles ? nil : .badmintonDoubles
        case .pingpong:
            return isSingles ? nil : .pingpongDoubles
        case .pickleball:
            return isSingles ? nil : .pickleballDoubles
        case .padel:
            return .tennisDoubles
        case .tennis, .softTennis:
            return isSingles ? nil : .tennisDoubles
        default:
            return nil
        }
    }

    /// Rally 计分板进入时是否仍需在板内弹出首局站位确认（仅作未经过 Setup 确认入口的回退）。
    /// Setup 已确认 `confirmedOpeningCourt` 时首局不再重复弹窗；第二局及以后的乒乓双打
    /// 仍由 `pendingPingPongOpening` 在横屏计分板内触发。
    static func requiresInBoardSetOneOpeningCourt(
        gameType: ScoreCore.GameType,
        collaborative: Bool,
        resuming: Bool,
        watchLinked: Bool,
        confirmedOpeningCourt: BadmintonOpeningCourt?
    ) -> Bool {
        [.badmintonDoubles, .pingpongDoubles, .pickleballDoubles].contains(gameType)
            && !collaborative
            && !resuming
            && !watchLinked
            && confirmedOpeningCourt == nil
    }
}
