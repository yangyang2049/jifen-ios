import LinkCore
import LinkSync
import ScoreCore
import SessionCore
import SwiftUI

func decodeRallyStateSnapshot(_ data: Data) -> RallyMatchState? {
    let decoder = JSONDecoder()
    return (try? decoder.decode(RallyMatchState.self, from: data))
        ?? (try? decoder.decode(ScoreSession<RallyMatchState, RallyMatchEvent>.self, from: data))?.state
        ?? (try? decoder.decode(
            ScoreSessionResumeBundle<RallyMatchState, RallyMatchEvent, RallyMatchIntent>.self,
            from: data
        ))?.currentSession.state
}

enum RallyFinishedScorePresentation {
    static func scores(for state: RallyMatchState) -> (left: Int, right: Int) {
        if state.rules.maxSets == 1 {
            return (state.leftPoints, state.rightPoints)
        }
        if state.leftSets > 0 || state.rightSets > 0 {
            return (state.leftSets, state.rightSets)
        }
        return (state.leftPoints, state.rightPoints)
    }

    static func winnerSide(for state: RallyMatchState) -> MatchSide? {
        if let forfeitingSide = state.pingPongForfeitSide {
            return forfeitingSide.opposite
        }
        guard state.leftSets != state.rightSets else { return nil }
        return state.leftSets > state.rightSets ? .left : .right
    }
}

/// Resolves a controller-side subtract action through the current screen layout,
/// then validates the score that belongs to that logical team.
func rallyLocalSubtractSide(
    onScreen screenSide: MatchSide,
    state: RallyMatchState,
    presentedSidesSwapped: Bool? = nil
) -> MatchSide? {
    guard !state.finished else { return nil }
    let logicalSide = TeamScreenLayout(
        sidesSwapped: presentedSidesSwapped ?? state.sidesSwapped
    ).engineSide(onScreen: screenSide)
    guard RallyMatchEngine.score(for: logicalSide, in: state) > 0 else { return nil }
    return logicalSide
}

private struct RallyTerminalSetPresentation: Equatable {
    let leftPoints: Int
    let rightPoints: Int
    let leftSets: Int
    let rightSets: Int
    let sidesSwapped: Bool
}

enum RallyDoublesFlashResolver {
    static func slots(
        previous: RallyDoublesState?,
        current: RallyDoublesState?
    ) -> Set<Int> {
        guard let previous, let current else { return [] }

        var rotatedSlots: Set<Int> = []
        switch (previous.rotation, current.rotation) {
        case let (.badminton(before), .badminton(after)):
            if before.team0CourtOrderSwapped != after.team0CourtOrderSwapped {
                rotatedSlots.formUnion([0, 2])
            }
            if before.team1CourtOrderSwapped != after.team1CourtOrderSwapped {
                rotatedSlots.formUnion([1, 3])
            }
        case let (.pickleball(before), .pickleball(after)):
            if before.team0PartnersSwapped != after.team0PartnersSwapped {
                rotatedSlots.formUnion([0, 2])
            }
            if before.team1PartnersSwapped != after.team1PartnersSwapped {
                rotatedSlots.formUnion([1, 3])
            }
        default:
            return []
        }

        if !rotatedSlots.isEmpty { return rotatedSlots }
        guard previous.serverSlotIndex != current.serverSlotIndex else { return [] }
        return [current.serverSlotIndex]
    }
}
import UIKit

struct TableTennisAdministrativeMarkerStatus: Equatable {
    let timeoutUsed: Bool
    let hasYellowCard: Bool
    let redCardCount: Int
}

enum TableTennisAdministrativeMarkerPolicy {
    static func displayedRedCardCount(_ count: Int) -> Int {
        min(2, max(0, count))
    }
}

struct TableTennisAdministrativeCards: View {
    let status: TableTennisAdministrativeMarkerStatus
    var alignment: Alignment = .center
    var scale: CGFloat = 1

    var body: some View {
        HStack(spacing: 3 * scale) {
            if status.timeoutUsed { card(color: .white) }
            if status.hasYellowCard { card(color: .yellow) }
            ForEach(0..<TableTennisAdministrativeMarkerPolicy.displayedRedCardCount(status.redCardCount), id: \.self) { _ in
                card(color: .red)
            }
        }
        .frame(maxWidth: .infinity, alignment: alignment)
    }

    private func card(color: Color) -> some View {
        RoundedRectangle(cornerRadius: 2 * scale)
            .fill(color)
            .overlay {
                RoundedRectangle(cornerRadius: 2 * scale)
                    .stroke(.black.opacity(0.22), lineWidth: max(0.75, scale * 0.75))
            }
            .frame(width: 14 * scale, height: 21 * scale)
    }
}

/// 羽毛球判罚中央标记状态：黄牌累计张数 + 红牌张数 + 取消资格（黑卡）。
struct BadmintonMisconductMarkerStatus: Equatable {
    let yellowCount: Int
    let redCount: Int
    let disqualified: Bool
}

struct BadmintonMisconductCards: View {
    let status: BadmintonMisconductMarkerStatus
    var alignment: Alignment = .center
    var scale: CGFloat = 1

    var body: some View {
        // 对齐安卓 resolveBadmintonMarkerStates：黄/红各最多展示 2 张，黑卡单张。
        HStack(spacing: 3 * scale) {
            ForEach(0..<min(2, max(0, status.yellowCount)), id: \.self) { _ in
                card(color: .yellow)
            }
            ForEach(0..<min(2, max(0, status.redCount)), id: \.self) { _ in
                card(color: .red)
            }
            if status.disqualified {
                card(color: Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255))
            }
        }
        .frame(maxWidth: .infinity, alignment: alignment)
    }

    private func card(color: Color) -> some View {
        RoundedRectangle(cornerRadius: 2 * scale)
            .fill(color)
            .overlay {
                RoundedRectangle(cornerRadius: 2 * scale)
                    .stroke(.black.opacity(0.22), lineWidth: max(0.75, scale * 0.75))
            }
            .frame(width: 14 * scale, height: 21 * scale)
    }
}

enum RallyDisplayProjectionResolver {
    static func teamCourtRoster(gameType: ScoreCore.GameType, state: RallyMatchState) -> [String]? {
        guard gameType == .shuttlecock,
              state.competitionFormat == .team,
              let names = state.competitionPlayerNames,
              names.count >= 6 else { return nil }
        return Array(names.prefix(6))
    }
}

/// Pure six-player team presentation shared by the phone scoreboard and the
/// synchronized receiver. Interaction remains owned by the phone panel.
struct TeamCourtScoreboardPanel: View {
    let names: [String]
    let fallbackName: String
    let scoreText: String
    let setsText: String
    let panelSize: CGSize
    let preference: ScoreboardTypographyPreference
    let panelColor: Color
    let nameColor: Color
    let scoreColor: Color
    let setsColor: Color
    var nameFontCode: String? = nil
    var styleSlotKey: ScoreboardStyleSlotKeyV2? = nil
    var topContentInset: CGFloat = 0

    var body: some View {
        let contentSize = CGSize(width: panelSize.width, height: max(1, panelSize.height - topContentInset))
        let visibleNames = names.isEmpty ? [fallbackName] : names
        let longestName = visibleNames.max(by: { $0.count < $1.count }) ?? ""
        let firstPass = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .rally,
                containerSize: contentSize,
                nameText: longestName,
                scoreText: scoreText,
                secondaryText: setsText,
                preference: preference,
                horizontalPadding: 16,
                isLargeScreen: min(panelSize.width, panelSize.height) >= 600
            )
        )
        let extraNameHeight = CGFloat(max(0, visibleNames.count - 1)) * (firstPass.nameFontSize * 1.2 + 6)
        let typography = ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .rally,
                containerSize: contentSize,
                nameText: longestName,
                scoreText: scoreText,
                secondaryText: setsText,
                preference: preference,
                horizontalPadding: 16,
                reservedHeight: extraNameHeight,
                isLargeScreen: min(panelSize.width, panelSize.height) >= 600
            )
        )
        return VStack(spacing: 0) {
            VStack(spacing: 6) {
                ForEach(Array(visibleNames.enumerated()), id: \.offset) { _, name in
                    Text(name)
                        .font(ScoreboardNameFont.font(code: nameFontCode, inherited: preference.font, size: typography.nameFontSize, weight: .bold))
                        .foregroundStyle(nameColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .styleElementSelectable(.playerName, slotKey: styleSlotKey)
            Spacer().frame(height: typography.nameToScoreSpacing)
            Text(scoreText)
                .font(preference.font.swiftUIFont(size: typography.scoreFontSize))
                .foregroundStyle(scoreColor)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .styleElementSelectable(.mainScore, slotKey: styleSlotKey)
            Spacer().frame(height: ScoreboardLayoutMetrics.mainToSetSpacing(halfViewportHeight: panelSize.height))
            Text(setsText)
                .font(preference.font.swiftUIFont(size: typography.secondaryFontSize))
                .foregroundStyle(setsColor)
                .monospacedDigit()
                .styleElementSelectable(.setScore, slotKey: styleSlotKey)
        }
        .padding(.horizontal, 16)
        .padding(.top, topContentInset)
        .frame(width: panelSize.width, height: panelSize.height)
        .background(panelColor)
    }
}

/// Matches Android and HarmonyOS: one pause entry, with both kinds and both sides.
private struct TableTennisPauseDialog: View {
    let leftName: String
    let rightName: String
    let regularUsedLeft: Bool
    let regularUsedRight: Bool
    let onClose: () -> Void
    let onSelect: (MatchSide, PingPongAdministrativeActionType) -> Void

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Theme.scoreboardDialogScrim.ignoresSafeArea()
                    .onTapGesture(perform: onClose)

                VStack(spacing: 12) {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: 44, height: 44)
                        Text(NSLocalizedString("timeout", value: "暂停", comment: ""))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Theme.scoreboardDialogTextPrimary)
                            .frame(maxWidth: .infinity)
                        ScoreboardDialogCloseButton(
                            action: onClose,
                            accessibilityIdentifier: "pingpong_pause_close"
                        )
                    }
                    HStack(spacing: 12) {
                        choice(.timeout, side: .left, name: leftName, used: regularUsedLeft)
                        choice(.timeout, side: .right, name: rightName, used: regularUsedRight)
                    }
                    Divider().overlay(Color.white.opacity(0.13))
                    HStack(spacing: 12) {
                        choice(.medicalTimeout, side: .left, name: leftName, used: false)
                        choice(.medicalTimeout, side: .right, name: rightName, used: false)
                    }
                }
                .padding(16)
                .frame(width: Theme.dialogWidth(
                    availableWidth: proxy.size.width,
                    phonePreferredWidth: 360,
                    padPreferredWidth: 360
                ))
                .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 20))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("pingpong_pause_dialog")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func choice(
        _ type: PingPongAdministrativeActionType,
        side: MatchSide,
        name: String,
        used: Bool
    ) -> some View {
        let regular = type == .timeout
        let title = regular
            ? NSLocalizedString("timeout", value: "暂停", comment: "")
            : NSLocalizedString("medical_timeout", value: "医疗暂停", comment: "")
        let color = regular ? Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255) : .white
        return Button { onSelect(side, type) } label: {
            VStack(spacing: 0) {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .frame(height: 26)
                    .background(color.opacity(regular ? 0.75 : 0.42))
                Text(name)
                    .font(.system(size: 16, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .background(color.opacity(regular ? 0.45 : 0.26))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(used)
        .opacity(used ? 0.38 : 1)
        .accessibilityLabel("\(name) · \(title)")
        .accessibilityIdentifier("pingpong_pause_\(regular ? "regular" : "medical")_\(side == .left ? "left" : "right")")
    }
}

/// 只观测投屏输出的薄壳：照片主题场景用它取 matchTitle / clock，
/// 这样投屏状态变化只重算这一层，不牵动整个记分板。
private struct RallyPhotoDisplayObserver<Content: View>: View {
    @ObservedObject private var outputs = ScoreboardDisplayOutputs.shared
    @ViewBuilder var content: (ScoreboardDisplayState?) -> Content
    var body: some View { content(outputs.displayState) }
}

struct RallyScoreboardView: View {
    @Environment(\.scoreboardEditAboveMenu) private var editAboveMenu
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isCoScoringBoard) private var isCoScoringBoard
    @Environment(\.scoreboardUsageHintCoordinator) private var usageHintCoordinator
    @Environment(\.scoreboardMatchClockSession) private var matchClockSession
    @Environment(PhoneWatchLinkService.self) private var watchLinkService

    let gameType: ScoreCore.GameType
    /// 本页是否需要在 0:0 计分板上先做一次开赛站位确认。
    /// 只有本机新建的羽毛球、匹克球和乒乓球双打成立：续赛、手表联动、小组已有比赛与单打都不弹。
    let openingCourtEligible: Bool
    let onNavigationBack: (() -> Void)?
    let onPresented: () -> Void
    let usageHintCoordinatorOverride: ScoreboardUsageHintCoordinator?
    /// 开赛站位确认完成（或本来不需要确认）。
    let onOpeningCourtConfirmed: (() -> Void)?
    /// 确认前「返回设置」改成单打：交回启动入口用同一链路开一局单打。
    let onSetupReplaced: ((SportsSetupResult) -> Void)?
    @State private var voiceAnnouncementEnabled: Bool
    @State private var store: RallySessionStore
    @State private var initialParticipantSelections: [String: ParticipantSelection]?
    @State private var watchSessionId: UUID?
    @State private var detachedLinkedFinishedRecordID: String?
    @State private var menuConfirm = ScoreboardMenuConfirmState()
    @State private var toastMessage: String?
    @State private var appearance = ScoreboardAppearanceSnapshot.current()
    @State private var typographySession: ScoreboardTypographySession
    @State private var preferences = PreferencesManager.shared
    @State private var showDisplaySettings = false
    @State private var styleEditorEntry = ScoreboardStyleEditorEntry()
    @State private var photoTitle = ""
    @State private var photoTitleDraft = ""
    @State private var showMenu = false
    @State private var chromeVisible = true
    @State private var immersiveGeneration = 0
    @State private var exitConfirmDeadline: Date?
    @State private var isEditMode = false
    @State private var editLeftName = ""
    @State private var editRightName = ""
    @State private var editBeachNames = Array(repeating: "", count: 4)
    @State private var editDoublesNames: [String] = Array(repeating: "", count: 4)
    @State private var pendingDoublesFlash: PendingDoublesFlash?
    @State private var flashSlots: Set<Int> = []
    @State private var flashActive = false
    @State private var flashTask: Task<Void, Never>?
    @State private var showGameOverDialog = false
    @State private var showMatchEndDialog = false
    @State private var suppressExitSnapshot = false
    @State private var showFinishedRecordDetail = false
    @State private var didSpeakOpeningAnnouncement = false
    @State private var openingAnnouncementTask: Task<Void, Never>?
    @State private var isStartingNewMatch = false
    @State private var terminalHold = ScoreboardTerminalHold<RallyTerminalSetPresentation>()
    @State private var officialBreakSession = OfficialBreakSession()
    @State private var showPingPongPauseDialog = false
    @State private var showPingPongCardsDialog = false
    @State private var pingPongPenaltySelectedSide: MatchSide?
    @State private var showPingPongPenaltyConfirmation = false
    @State private var showBadmintonMisconductDialog = false
    @State private var badmintonMisconductSide: MatchSide?
    @State private var badmintonMisconductKind: BadmintonMisconductKind?
    @State private var showBadmintonDisqualifyConfirmation = false
    @State private var pendingTapSide: MatchSide?
    @State private var pendingTapAt: Date = .distantPast
    @State private var tapGeneration = 0
    /// 非 nil 表示站位确认弹窗正在显示；值就是尚未确认的预览。
    @State private var openingCourt: BadmintonOpeningCourt?
    @State private var nextGameAlternate = false

    private var openingSetupSport: GameType {
        GameType(scoreCoreGameType: store.gameType) ?? .badminton
    }

    private var pendingPingPongOpening: PingPongDoublesRotationState? {
        guard store.gameType == .pingpongDoubles, !store.collaborativeMode, watchSessionId == nil,
              !store.state.finished, store.state.leftPoints == 0, store.state.rightPoints == 0,
              case .pingPong(let rotation) = store.state.doubles?.rotation,
              rotation.confirmedOpeningOrder == true, rotation.pendingGameOpening != nil else { return nil }
        return rotation
    }
    /// 「返回」到设置时用于预填的表单值（四名队员、首发队、赛制、语音）。
    @State private var openingSetupResult: SportsSetupResult?
    @State private var openingSetupItem: ScoreboardSetupItem?

    init(
        leftName: String,
        rightName: String,
        gameType: ScoreCore.GameType,
        rules: RallyRuleSet,
        participants: [SessionParticipant]? = nil,
        competitionFormat: CompetitionFormat? = nil,
        competitionPlayerNames: [String]? = nil,
        participantSelections: [String: ParticipantSelection] = [:],
        openingServer: MatchSide = .left,
        voiceAnnouncementEnabled: Bool = false,
        showMatchTimeEnabled: Bool = false,
        collaborativeStore: RallySessionStore? = nil,
        initialWatchSessionId: UUID? = nil,
        initialResumeSessionId: String? = nil,
        initialSetup: SportsSetupResult? = nil,
        onNavigationBack: (() -> Void)? = nil,
        onPresented: @escaping () -> Void = {},
        usageHintCoordinatorOverride: ScoreboardUsageHintCoordinator? = nil,
        onOpeningCourtConfirmed: (() -> Void)? = nil,
        onSetupReplaced: ((SportsSetupResult) -> Void)? = nil
    ) {
        self.onNavigationBack = onNavigationBack
        self.onPresented = onPresented
        self.usageHintCoordinatorOverride = usageHintCoordinatorOverride
        self.onOpeningCourtConfirmed = onOpeningCourtConfirmed
        self.onSetupReplaced = onSetupReplaced
        _watchSessionId = State(initialValue: initialWatchSessionId)
        // 只有本机新建的羽毛球、匹克球和乒乓球双打要确认站位：恢复草稿、小组房、手表接管都不弹。
        let openingEligible = [.badmintonDoubles, .pingpongDoubles, .pickleballDoubles].contains(gameType)
            && collaborativeStore == nil
            && initialResumeSessionId == nil
            && initialWatchSessionId == nil
        self.openingCourtEligible = openingEligible
        _openingCourt = State(initialValue: openingEligible ? .initial : nil)
        _openingSetupResult = State(initialValue: initialSetup)

        if let collaborativeStore {
            self.gameType = collaborativeStore.gameType
            _store = State(initialValue: collaborativeStore)
            _initialParticipantSelections = State(initialValue: nil)
            _voiceAnnouncementEnabled = State(initialValue: collaborativeStore.voiceAnnouncementEnabled)
            _showGameOverDialog = State(initialValue: false)
            _officialBreakSession = State(initialValue: OfficialBreakSession(state: collaborativeStore.state.officialBreakState))
            _didSpeakOpeningAnnouncement = State(initialValue: true)
        } else if let initialResumeSessionId,
           let sessionId = UUID(uuidString: initialResumeSessionId),
           let restoredStore = RallySessionStore(restoring: sessionId) {
            self.gameType = restoredStore.gameType
            _store = State(initialValue: restoredStore)
            _initialParticipantSelections = State(initialValue: nil)
            _voiceAnnouncementEnabled = State(initialValue: restoredStore.voiceAnnouncementEnabled)
            _showGameOverDialog = State(initialValue: restoredStore.state.finished)
            _officialBreakSession = State(initialValue: OfficialBreakSession(state: restoredStore.state.officialBreakState))
            _didSpeakOpeningAnnouncement = State(initialValue: true)
        } else {
            self.gameType = gameType
            let newStore = RallySessionStore(
                leftName: leftName,
                rightName: rightName,
                gameType: gameType,
                rules: rules,
                participants: participants,
                competitionFormat: competitionFormat,
                competitionPlayerNames: competitionPlayerNames,
                openingServer: openingServer,
                voiceAnnouncementEnabled: voiceAnnouncementEnabled,
                showMatchTimeEnabled: showMatchTimeEnabled,
                openingCourt: initialWatchSessionId == nil ? nil : initialSetup?.doublesOpeningCourt
            )
            _store = State(initialValue: newStore)
            _initialParticipantSelections = State(initialValue: participantSelections)
            _voiceAnnouncementEnabled = State(initialValue: voiceAnnouncementEnabled)
            _officialBreakSession = State(initialValue: OfficialBreakSession())
        }
        _typographySession = State(initialValue: ScoreboardTypographySession(
            styleID: ScoreboardStyleID(scoreCoreGameType: self.gameType)
        ))
    }

    private let doubleTapWindow: TimeInterval = 0.24

    /// 对齐安卓 S1DualSideScoreRouteScreen：只有「单击 = 1 分」的 Rally 项目才把双击映射成减 1 分，
    /// 其余项目双击等价于两次加分。判定复用使用说明的双击减分清单（两者在 Rally 承载的项目上一致）。
    private var onePointDoubleTapEnabled: Bool {
        appearance.doubleTapSubtract
            && !scoringLocked
            && !showMenu
            && !showDisplaySettings
            && ScoreboardUsageHintHelper.supportsDoubleTapSubtract(gameType)
    }

    private func commitPointWon(_ side: MatchSide) {
        guard !isStyleEditing, !isEditMode, !store.state.finished else { return }
        handlePointWon(side)
    }

    /// 对齐安卓 ScoreboardDoubleTapSubtractHandler：挂起窗口内同侧第二次点击 = 减 1 分，
    /// 异侧点击则先把挂起的这一次结算掉，再为新的半区重新挂起。
    private func handlePanelTap(_ side: MatchSide) {
        guard !isStyleEditing, !isEditMode, !openingCourtLocked, !store.state.finished else { return }
        guard onePointDoubleTapEnabled else {
            cancelPendingTap()
            handlePointWon(side)
            return
        }
        let now = Date()
        if let pendingSide = pendingTapSide {
            if pendingSide == side, now.timeIntervalSince(pendingTapAt) <= doubleTapWindow {
                cancelPendingTap()
                VibrationManager.shared.vibrateLight()
                dispatch(.adjustPoints(side: side, delta: -1))
                return
            }
            cancelPendingTap()
            handlePointWon(pendingSide)
        }
        pendingTapSide = side
        pendingTapAt = now
        tapGeneration += 1
        let generation = tapGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + doubleTapWindow) {
            guard generation == tapGeneration, pendingTapSide == side else { return }
            pendingTapSide = nil
            commitPointWon(side)
        }
    }

    private func cancelPendingTap() {
        tapGeneration += 1
        pendingTapSide = nil
    }

    private func isScoreTouchAllowed(location: CGPoint, panelSize: CGSize) -> Bool {
        ScoreboardTouchGuard.isAllowed(
            location: location,
            panelSize: panelSize,
            gameType: gameType,
            enabled: appearance.touchGuard
        )
    }

    private var isDoubles: Bool { store.state.doubles != nil }
    private var teamCourtRoster: [String]? {
        RallyDisplayProjectionResolver.teamCourtRoster(gameType: gameType, state: store.state)
    }
    private var primaryNameType: NameType {
        ScoreboardCommonNamePolicy.rallyNameType(for: gameType)
    }
    private var isFoosballDoubles: Bool {
        guard let doubles = store.state.doubles else { return false }
        if case .foosball = doubles.rotation { return true }
        return gameType == .foosballDoubles
    }
    private var terminalSetPresentation: RallyTerminalSetPresentation? { terminalHold.value }
    private var linkScoringLocked: Bool {
        watchSessionId != nil
            && !watchLinkService.canEditLinkedMatch
    }
    /// 站位确认弹窗期间锁定一切计分、手势、快捷键与辅助功能计分动作。
    private var openingCourtLocked: Bool { openingCourt != nil }
    private var scoringLocked: Bool {
        openingCourtLocked || pendingPingPongOpening != nil || terminalSetPresentation != nil || linkScoringLocked || officialBreakSession.inputFrozen
            || (store.collaborativeMode && !store.collaborativeWritable)
    }
    private var openingCourtNames: [String] { store.state.doubles?.playerNames ?? [] }
    private var palette: ScoreboardPalette { appearance.palette }

    /// 乒乓球双打接发人球拍标记：发球指示可见是总开关，完赛/终局过渡隐藏，自身开关再控制。
    private var receiverIndicatorVisible: Bool {
        RallyReceiverIndicator.isVisible(
            gameType: ScoreboardStyleID(scoreCoreGameType: gameType).rawValue,
            ended: store.state.finished || terminalSetPresentation != nil,
            serverIndicatorHidden: appearance.styleProfileV2.serverIndicatorHidden,
            receiverIndicatorHidden: appearance.styleProfileV2.receiverIndicatorHidden
        )
    }

    private var receiverIndicatorColor: Color {
        if appearance.styleProfileV2.serverIndicatorStyle == "sport" {
            return Color(hex: RallyReceiverIndicator.colorHex(serverIndicatorStyle: "sport", serverIndicatorColorHex: nil))
        }
        return appearance.serverIndicatorColor
    }
    private var activeUsageHintCoordinator: ScoreboardUsageHintCoordinator? {
        usageHintCoordinator ?? usageHintCoordinatorOverride
    }
    private var linkedNewGameLabel: String {
        NSLocalizedString(
            "game_over_new_game_on_watch",
            value: "再来一场\n（请在手表端操作）",
            comment: ""
        )
    }

    /// Legacy foosball sessions keep their previous no-indicator behavior.
    private var showsServeIndicator: Bool {
        switch gameType {
        case .foosball, .foosballDoubles:
            return store.state.rules.servingModel == .concedingSideServes
        default: return true
        }
    }

    private var photoTitleKey: String { "scoreboard_match_title_" + typographySession.styleID.rawValue }
    private var canEditPhotoTitle: Bool {
        gameType == .pingpong || gameType == .pingpongDoubles || appearance.styleProfileV2.isPhotoTheme
    }

    var body: some View {
        GeometryReader { proxy in
            let halfH = proxy.size.height
            let serveIndicatorSize = ScoreboardLayoutMetrics.serveIndicatorSize(
                halfViewportSize: CGSize(width: proxy.size.width / 2, height: halfH)
            )
            ZStack {
                palette.background.ignoresSafeArea()

                if appearance.styleProfileV2.isPhotoTheme, !isEditMode,
                   RallyDisplayProjectionResolver.teamCourtRoster(gameType: gameType, state: store.state) == nil {
                    RallyPhotoDisplayObserver { photoScene($0) }
                        .allowsHitTesting(!openingCourtLocked)
                        .accessibilityHidden(openingCourtLocked)
                } else {
                HStack(spacing: 0) {
                    if teamCourtRoster != nil, !isEditMode {
                        teamCourtHalf(screenSide: .left, size: CGSize(width: proxy.size.width / 2, height: halfH))
                        teamCourtHalf(screenSide: .right, size: CGSize(width: proxy.size.width / 2, height: halfH))
                    } else if isFoosballDoubles {
                        foosballDoublesHalf(screenSide: .left, size: CGSize(width: proxy.size.width / 2, height: halfH))
                        foosballDoublesHalf(screenSide: .right, size: CGSize(width: proxy.size.width / 2, height: halfH))
                    } else if isDoubles {
                        doublesHalf(screenSide: .left, size: CGSize(width: proxy.size.width / 2, height: halfH))
                        doublesHalf(screenSide: .right, size: CGSize(width: proxy.size.width / 2, height: halfH))
                    } else {
                        singlesHalf(screenSide: .left, size: CGSize(width: proxy.size.width / 2, height: halfH))
                        singlesHalf(screenSide: .right, size: CGSize(width: proxy.size.width / 2, height: halfH))
                    }
                }
                // 弹窗期间比分板对辅助功能隐藏（对齐鸿蒙 no-hide-descendants）。
                .allowsHitTesting(!openingCourtLocked)
                .accessibilityHidden(openingCourtLocked)

                }

                if isEditMode && canEditPhotoTitle {
                    ScoreboardPhotoTitleField(title: $photoTitleDraft).padding(.top, 8)
                        .frame(maxHeight: .infinity, alignment: .top)
                }

                if !appearance.styleProfileV2.isPhotoTheme && !appearance.styleProfileV2.serverIndicatorHidden && !isEditMode && !store.state.finished && showsServeIndicator && terminalSetPresentation == nil {
                    serveIndicatorOverlay(size: proxy.size, triangleSize: serveIndicatorSize)
                }

                if !appearance.styleProfileV2.isPhotoTheme && !isEditMode && !isStyleEditing && !showDisplaySettings && !store.state.finished && terminalSetPresentation == nil {
                    ScoreboardKeyPointBadgeLayer(
                        status: KeyPointResolver.rally(state: store.state),
                        gameType: gameType,
                        sidesSwapped: store.state.sidesSwapped,
                        doublesTopRow: keyPointDoublesTopRow,
                        serveIndicatorSize: serveIndicatorSize
                    )
                }

                if !appearance.styleProfileV2.isPhotoTheme && !isEditMode && !isStyleEditing && !showDisplaySettings && [.pingpong, .pingpongDoubles].contains(gameType) {
                    pingPongAdministrativeMarkerOverlay
                }

                if !isEditMode && !isStyleEditing && !showDisplaySettings && isBadmintonGame {
                    badmintonMisconductMarkerOverlay
                }

                if shouldShowChrome {
                    chromeOverlay
                }

                if appearance.immersiveMode && !chromeVisible && !isEditMode {
                    ImmersiveCornerRevealZones(onReveal: revealImmersiveChrome)
                }

                MenuDialog(
                    isVisible: showMenu,
                    onClose: {
                        menuConfirm.clear()
                        showMenu = false
                    },
                    onMenuItemClick: handleMenuAction,
                    onUsageHint: { activeUsageHintCoordinator?.presentFromMenu() },
                    showEndGame: !isSpecialtyRallyRoom,
                    items: menuItems,
                    fixedThreeColumnGrid: gameType == .pingpongDoubles,
                    analyticsGameType: GameType(scoreCoreGameType: store.gameType) ?? .simpleScore,
                    voiceAnnouncementEnabled: voiceAnnouncementEnabled
                )

                if officialBreakSupported, officialBreakSession.state != nil {
                    OfficialBreakOverlay(
                        session: $officialBreakSession,
                        isReadOnly: linkScoringLocked,
                        onComplete: completeOfficialBreak,
                        onCancel: cancelOfficialBreak,
                        onVoiceCue: speakOfficialBreakCue
                    )
                    .zIndex(100)
                }

                if isBadmintonGame, showBadmintonMisconductDialog {
                    badmintonMisconductDialogOverlay
                }

                if showPingPongCardsDialog {
                    TableTennisCardsDialog(
                        leftName: store.state.leftName,
                        rightName: store.state.rightName,
                        leftColor: appearance.palette.left,
                        rightColor: appearance.palette.right,
                        leftStatus: store.state.pingPongAdministrativeStatus(for: .left),
                        rightStatus: store.state.pingPongAdministrativeStatus(for: .right),
                        leftStage: store.state.pingPongPenaltyStage(for: .left),
                        rightStage: store.state.pingPongPenaltyStage(for: .right),
                        actionDescription: pingPongPenaltyActionDescription,
                        onClose: { showPingPongCardsDialog = false },
                        onConfirm: selectPingPongPenaltySide
                    )
                    .zIndex(90)
                }

                if showPingPongPauseDialog {
                    TableTennisPauseDialog(
                        leftName: store.state.leftName,
                        rightName: store.state.rightName,
                        regularUsedLeft: !pingPongTimeoutAvailable(side: .left),
                        regularUsedRight: !pingPongTimeoutAvailable(side: .right),
                        onClose: { showPingPongPauseDialog = false },
                        onSelect: { side, type in
                            showPingPongPauseDialog = false
                            VibrationManager.shared.vibrateMedium()
                            dispatch(.pingPongAdministrativeAction(type: type, side: side))
                        }
                    )
                    .zIndex(90)
                }

                if showGameOverDialog {
                    let displayScores = RallyFinishedScorePresentation.scores(for: store.state)
                    GameOverDialog(
                        winnerName: finishedWinnerName,
                        gameType: GameType(scoreCoreGameType: store.gameType) ?? .simpleScore,
                        leftName: store.state.leftName,
                        rightName: store.state.rightName,
                        leftScore: displayScores.left,
                        rightScore: displayScores.right,
                        newGameLabel: GroupLocalPersistence.shared.context(sessionID: store.sessionId.uuidString) == nil ? nil : (scoringLocked ? linkedNewGameLabel : groupText("return_group", "Return to group")),
                        newGameDisabled: scoringLocked || isStartingNewMatch,
                        endedEarly: store.earlyFinishRequested,
                        shareRecordId: store.sessionId.uuidString,
                        onNewGame: {
                            startNewMatch()
                        },
                        onRecords: {
                            store.persistSnapshot { success in
                                guard success else { return }
                                showFinishedRecordDetail = true
                            }
                        },
                        onShare: {
                            shareFinishedMatch()
                        },
                        onExit: {
                            store.persistSnapshot { success in
                                guard success else { return }
                                if let id = watchSessionId {
                                    watchLinkService.leaveSessionIfMatchFinished(id)
                                }
                                performScoreboardExit(
                                    onNavigationBack: onNavigationBack,
                                    dismiss: dismiss
                                )
                            }
                        }
                    )
                }

                if let court = openingCourt {
                    BadmintonOpeningCourtDialog(
                        sport: store.gameType, rallyScoring: store.state.rules.useRallyScoring, nextGame: false,
                        playerNames: openingCourtNames,
                        servingTeam0: store.state.servingSide == .left,
                        redTeamName: store.state.leftName,
                        blueTeamName: store.state.rightName,
                        court: Binding(
                            get: { openingCourt ?? court },
                            set: { openingCourt = $0 }
                        ),
                        onBack: { returnToOpeningSetup() },
                        onConfirm: { confirmOpeningCourt() }
                    )
                    .zIndex(120)
                } else if let rotation = pendingPingPongOpening, officialBreakSession.state == nil,
                          terminalSetPresentation == nil {
                    nextGameOrder(rotation)
                        .zIndex(120)
                }

                if let toastMessage {
                    VStack {
                        Spacer()
                        ToastView(message: toastMessage)
                            .padding(.bottom, 40)
                    }
                    .allowsHitTesting(false)
                    .zIndex(110)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: showGameOverDialog)
            .matchEndDialog(
                isPresented: $showMatchEndDialog,
                kind: matchEndKind,
                hasProgress: matchEndHasProgress,
                canPause: !matchEndLinkedLocked,
                canDiscard: !matchEndLinkedLocked,
                message: matchEndLinkedLocked ? NSLocalizedString("match_end_linked", comment: "") : nil,
                setScoreLeft: matchEndScreenSetScores?.left,
                setScoreRight: matchEndScreenSetScores?.right,
                onChoice: handleMatchEndChoice
            )
        }
        .ignoresSafeArea()
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .lockOrientation(.landscape)
        .modifier(VoiceMediaVolumeHint(
            isEnabled: voiceAnnouncementEnabled && SportsVoiceSupport.isSupported && !store.state.finished
        ))
        .fullScreenCover(isPresented: $showFinishedRecordDetail) {
            NavigationStack {
                ScoreboardRecordDetailPage(
                    recordId: (watchSessionId == nil ? nil : watchLinkService.finishedRecordId)
                        ?? detachedLinkedFinishedRecordID ?? store.sessionId.uuidString
                )
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            ModalCloseButton { showFinishedRecordDetail = false }
                        }
                    }
            }
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.55)
                .onEnded { _ in
                    guard !isStyleEditing, !isEditMode, !openingCourtLocked else { return }
                    VibrationManager.shared.vibrateMedium()
                    showMenu = true
                    revealImmersiveChrome()
                }
        )
        .registerParticipantSetupOnAppear(recordID: store.sessionId.uuidString, selections: initialParticipantSelections)
        .keepsScreenAwake(appearance.keepScreenOn)
        .onAppear {
            onPresented()
            ScoreVoiceAnnouncer.shared.beginSession(store.sessionId)
            if voiceAnnouncementEnabled && !store.state.finished { ScoreVoiceAnnouncer.shared.checkSessionVoice() }
            typographySession.switchStyleID(ScoreboardStyleID(scoreCoreGameType: gameType))
            appearance = .current(styleID: ScoreboardStyleID(scoreCoreGameType: gameType))
            photoTitle = UserDefaults.standard.string(forKey: photoTitleKey) ?? ""
            // 未确认站位前不注册投屏/联动宿主：确认后才把 0:0 板对外发布。
            if !openingCourtLocked && !store.collaborativeMode { registerScoreboardSync() }
            if let watchSessionId {
                store.isManagedByLink = true
                if let update = watchLinkService.attachPage(sessionId: watchSessionId) {
                    applyLinkedUpdate(update)
                }
            }
            revealImmersiveChrome()
            if store.state.finished {
                showGameOverDialog = true
            }
            if let savedBreak = store.state.officialBreakState {
                officialBreakSession = OfficialBreakSession(state: savedBreak)
                officialBreakSession.reconcileAfterRestore(
                    nowMilliseconds: Int64(Date().timeIntervalSince1970 * 1_000)
                )
            }
            // 开场语音与比赛计时都要等用户确认站位后才启动。
            if !openingCourtLocked {
                speakOpeningAnnouncementIfNeeded()
                bindMatchClock()
            }
        }
        .onChange(of: preferences.scoreboardRevision) { _, _ in
            appearance = .current(styleID: ScoreboardStyleID(scoreCoreGameType: gameType))
            // 对齐安卓 LaunchedEffect(onePointDoubleTapEnabled)：开关关掉时立刻丢掉挂起的单击。
            if !onePointDoubleTapEnabled { cancelPendingTap() }
            revealImmersiveChrome()
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onChange(of: onePointDoubleTapEnabled) { _, _ in cancelPendingTap() }
        .onChange(of: store.state) { _, _ in
            if terminalSetPresentation == nil {
                publishCurrentRallyState()
            }
        }
        .onChange(of: watchLinkService.latestRemoteSnapshot) { previous, update in
            guard let update else { return }
            applyLinkedUpdate(update, startsNewMatch: update.beginsMatch(after: previous))
        }
        .onChange(of: watchLinkService.activeSessionId, initial: true) { _, sessionId in
            // 手表主动结束联动后手机收到 .sessionLeft，service 已 clearSession（连带
            // latestRemoteSnapshot/mergedDetailedActions）；store 已保留最后权威投影，
            // 直接转独立模式，否则永久只读且退出跳过本地保存。
            guard let watchSessionId, sessionId != watchSessionId else { return }
            if let update = watchLinkService.latestRemoteSnapshot { applyLinkedUpdate(update) }
            // 仅在会话已整体清空（sessionId == nil）时才收养终局记录 ID，
            // 避免误读可能已经开局的下一场会话。
            detachedLinkedFinishedRecordID = sessionId == nil && store.state.finished
                ? watchLinkService.finishedRecordId : nil
            self.watchSessionId = nil
            store.continueStandaloneFromLink()
        }
        .onChange(of: showMenu) { _, isOpen in
            if !isOpen { menuConfirm.clear() }
            updateImmersiveForBlocking()
        }
        .onChange(of: store.persistenceFailureSignal) { _, signal in
            guard signal > 0 else { return }
            showToast(NSLocalizedString(
                "scoreboard_save_failed",
                value: "保存失败，请稍后重试",
                comment: "Scoreboard persistence failed"
            ))
        }
        .onChange(of: showDisplaySettings) { _, _ in updateImmersiveForBlocking() }
        .onChange(of: showPingPongPauseDialog) { _, _ in updateImmersiveForBlocking() }
        .onChange(of: showPingPongCardsDialog) { _, _ in updateImmersiveForBlocking() }
        .onChange(of: showPingPongPenaltyConfirmation) { _, _ in updateImmersiveForBlocking() }
        .scoreboardStyleEditorEntry(
            styleEditorEntry,
            typographySession: typographySession,
            onEditingChange: { _ in updateImmersiveForBlocking() }
        )
        .onChange(of: typographySession.effectivePreference) { _, _ in
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onChange(of: isEditMode) { _, editing in
            if editing { cancelPendingTap() }
            if canEditPhotoTitle {
                if editing { photoTitleDraft = photoTitle }
                else {
                    photoTitle = ScoreboardMatchTitlePolicy.sanitize(photoTitleDraft) ?? ""
                    UserDefaults.standard.set(photoTitle, forKey: photoTitleKey)
                }
            }
            if editing {
                syncEditNamesFromState()
            } else if !isFoosballDoubles {
                commitSinglesNamesIfNeeded()
            }
            updateImmersiveForBlocking()
            LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        }
        .onDisappear {
            ScoreVoiceAnnouncer.shared.stop()
            cancelPendingTap()
            cancelPendingOpeningAnnouncement()
            flashTask?.cancel()
            cancelTerminalSetPresentation()
            if !store.collaborativeMode { LocalScoreboardSyncCoordinator.shared.unregisterHost() }
            if let watchSessionId {
                watchLinkService.detachPage(sessionId: watchSessionId)
            } else if !openingCourtLocked, !suppressExitSnapshot {
                // 未确认的站位不写草稿：不留 0:0 空记录。
                store.persistSnapshot()
            }
        }
        .scoreboardDisplaySettingsOverlay(
            isPresented: $showDisplaySettings,
            session: typographySession,
            metrics: ScoreboardTypographyProfile.rally.adjustableMetrics
        )
        // 站位确认前「返回」：原地重新打开本机运动设置，预填当前输入。
        .overlay {
            CenteredSetupDialogPresenter(
                item: $openingSetupItem,
                allowsBackdropDismiss: false
            ) { _, _, maxDialogHeight in
                scoreboardSetupDialog(
                    for: openingSetupSport,
                    initialSetup: openingSetupResult,
                    maxDialogHeight: maxDialogHeight,
                    onConfirm: { setup in
                        openingSetupItem = nil
                        applyOpeningCourtSetup(setup)
                    },
                    onCancel: {
                        openingSetupItem = nil
                        exitAfterOpeningCourtReturn()
                    }
                )
            }
        }
        .confirmationDialog(
            pingPongPenaltyConfirmationTitle,
            isPresented: $showPingPongPenaltyConfirmation,
            titleVisibility: .visible
        ) {
            Button(pingPongPenaltyConfirmButtonTitle, role: pingPongPenaltyConfirmationRole) {
                confirmPingPongPenalty()
            }
            Button(NSLocalizedString("cancel", comment: ""), role: .cancel) {
                pingPongPenaltySelectedSide = nil
            }
        }
        .confirmationDialog(
            badmintonDisqualifyConfirmTitle,
            isPresented: $showBadmintonDisqualifyConfirmation,
            titleVisibility: .visible
        ) {
            // 取消资格二次确认（对齐安卓 tt_forfeit_confirm_*）。
            Button(NSLocalizedString("tt_forfeit_confirm_button", value: "确认判负", comment: ""), role: .destructive) {
                confirmBadmintonDisqualify()
            }
            Button(NSLocalizedString("cancel", comment: ""), role: .cancel) {}
        } message: {
            Text(badmintonDisqualifyConfirmMessage)
        }
        .scoreboardRoomInvitation(
            enabled: !store.collaborativeMode && watchSessionId == nil && !store.state.finished,
            capture: {
                .rally(store, showMatchTime: matchClockSession?.isVisible ?? false)
            },
            onLeaveBoard: onNavigationBack
        )
    }

    // MARK: - Opening court

    /// 站位确认前「返回」：回到现有比赛设置，预填四名队员、首发队、赛制与语音。
    private func returnToOpeningSetup() {
        guard openingCourtLocked else { return }
        openingSetupResult = openingCourtPrefillSetup
        openingSetupItem = ScoreboardSetupItem(gameType: openingSetupSport)
    }

    /// 返回设置期间取消：不写任何比赛，直接回到入口。
    private func exitAfterOpeningCourtReturn() {
        openingCourt = nil
        performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
    }

    /// 把当前草稿还原成设置表单值（四名队员按槽位 0/2/1/3 拆回两队）。
    private var openingCourtPrefillSetup: SportsSetupResult {
        let names = openingCourtNames
        var setup = openingSetupResult
            ?? SportsSetupResult(team1Name: store.state.leftName, team2Name: store.state.rightName)
        setup.isSingles = false
        setup.competitionFormat = .doubles
        setup.team1Name = store.state.leftName
        setup.team2Name = store.state.rightName
        setup.team1Player1Name = names.indices.contains(0) ? names[0] : nil
        setup.team1Player2Name = names.indices.contains(2) ? names[2] : nil
        setup.team2Player1Name = names.indices.contains(1) ? names[1] : nil
        setup.team2Player2Name = names.indices.contains(3) ? names[3] : nil
        setup.maxSets = store.state.rules.maxSets
        setup.pointsPerSet = store.state.rules.pointsToWinSet
        setup.autoChangeSides = store.state.rules.autoChangeSides
        setup.servingSide = store.state.servingSide == .left
            ? MatchSide.left.rawValue
            : MatchSide.right.rawValue
        setup.voiceAnnouncement = voiceAnnouncementEnabled
        return setup
    }

    /// 返回设置后重新确认：用新输入替换尚未落盘的草稿，再回到站位确认。
    ///
    /// 会话 ID 不变：组赛的记录 ID、参与者身份与赛后统计归属都挂在这个 ID 上。
    private func applyOpeningCourtSetup(_ setup: SportsSetupResult) {
        guard openingCourtLocked else { return }
        if setup.isSingles == true {
            // 双打页不能就地切成单打：交回启动入口，用同一开赛链路开一局单打并保留设置。
            guard let onSetupReplaced else {
                // 没有可用的替换入口（记录回放等只读场景）：不写任何比赛，退回入口。
                exitAfterOpeningCourtReturn()
                return
            }
            onSetupReplaced(setup)
            return
        }
        let fallback = DefaultParticipantNames.resolve(for: openingSetupSport, isSingles: false)
        let openingServer: MatchSide = setup.servingSide == MatchSide.right.rawValue ? .right : .left
        let nextState = RallyMatchEngine.initial(
            leftName: resolvedScoreboardSetupName(setup.team1Name, fallback: fallback.left),
            rightName: resolvedScoreboardSetupName(setup.team2Name, fallback: fallback.right),
            rules: gameType == .pingpongDoubles ? setup.pingPongRules :
                (gameType == .pickleballDoubles ? setup.pickleballRules : setup.badmintonRules),
            openingServer: openingServer,
            doubles: {
                let names = doublesSlotNames(doublesParticipants(setup))
                if gameType == .pingpongDoubles {
                    return .pingPong(playerNames: names, openingServerSlotIndex: openingServer == .left ? 0 : 1,
                                     openingReceiverSlotIndex: openingServer == .left ? 1 : 0)
                }
                if gameType == .pickleballDoubles { return .pickleball(playerNames: names, servingTeam0: openingServer == .left) }
                return .badminton(playerNames: names, servingTeam0: openingServer == .left)
            }()
        )
        guard store.replaceOpeningDraft(
            state: nextState,
            voiceAnnouncementEnabled: setup.voiceAnnouncement == true
        ) else { return }
        voiceAnnouncementEnabled = store.voiceAnnouncementEnabled
        openingSetupResult = setup
        initialParticipantSelections = setup.participantSelections
        openingCourt = .initial
        openingSetupItem = nil
        // 改人之后身份台账仍挂在同一会话 ID 下，按新选择覆盖登记。
        if let selections = setup.participantSelections, !selections.isEmpty {
            do {
                try ParticipantIdentityStore.shared.registerRecord(
                    store.sessionId.uuidString,
                    selections: selections
                )
            } catch {
                ScoreboardPersistenceFailureReporter.report(error, context: "Opening court setup identity")
            }
        }
        syncEditNamesFromState()
    }

    /// 设置里的四名队员映射到双打槽位（0=左上，1=右上，2=左下，3=右下）。
    private func doublesSlotNames(_ participants: [SessionParticipant]) -> [String] {
        let byID = participants.reduce(into: [String: String]()) { names, participant in
            names[participant.id] = participant.name
        }
        let defaults = DefaultParticipantNames.doublesMembers
        return [
            byID["left-top"] ?? defaults[0],
            byID["right-top"] ?? defaults[2],
            byID["left-bottom"] ?? defaults[1],
            byID["right-bottom"] ?? defaults[3]
        ]
    }

    /// 下一局只改发球人，接发人跟随上一局的配对。
    private func nextGameOrder(_ rotation: PingPongDoublesRotationState) -> some View {
        let s = rotation.openingServerSlotIndex
        let r = rotation.openingReceiverSlotIndex
        let preview = BadmintonOpeningCourt(
            redSwapped: (s == 2 || r == 2) != nextGameAlternate,
            blueSwapped: (s == 3 || r == 3) != nextGameAlternate,
            endsSwapped: store.state.sidesSwapped
        )
        return BadmintonOpeningCourtDialog(
            sport: store.gameType, rallyScoring: false, nextGame: true,
            playerNames: openingCourtNames, servingTeam0: s.isMultiple(of: 2),
            redTeamName: store.state.leftName, blueTeamName: store.state.rightName,
            court: Binding(get: { preview }, set: { _ in nextGameAlternate.toggle() }),
            onBack: {},
            onConfirm: {
                sendScoreboardIntent(.confirmPingPongDoublesOpening(
                    serverSlot: nextGameAlternate ? doublesPartnerSlot(s) : s, receiverSlot: nil
                ))
                nextGameAlternate = false
            }
        )
    }

    private func confirmOpeningCourt() {
        guard let court = openingCourt else { return }
        // 先落闸再落库：双击确认只能开一场。
        openingCourt = nil
        openingSetupItem = nil
        guard store.beginOpeningPlay(with: court) else { return }
        registerScoreboardSync()
        bindMatchClock()
        speakOpeningAnnouncementIfNeeded()
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        revealImmersiveChrome()
        // 首次使用说明由启动入口按原策略在确认之后再判断，避免两个遮罩同时出现。
        onOpeningCourtConfirmed?()
    }

    // MARK: - Singles

    private func teamCourtHalf(screenSide: MatchSide, size: CGSize) -> some View {
        let side = logicalSide(forScreen: screenSide)
        let logicalIndex = side == .left ? 0 : 1
        let names = Array((teamCourtRoster ?? []).dropFirst(logicalIndex * 3).prefix(3))
        let slotKey: ScoreboardStyleSlotKeyV2 = side == .left ? .sideLeft : .sideRight
        let panel = side == .left ? palette.left : palette.right
        let fallback = side == .left ? store.state.leftName : store.state.rightName
        let score = side == .left ? store.state.leftPoints : store.state.rightPoints
        let sets = side == .left ? store.state.leftSets : store.state.rightSets

        return TeamCourtScoreboardPanel(
            names: names,
            fallbackName: fallback,
            scoreText: "\(score)",
            setsText: "\(sets)",
            panelSize: size,
            preference: typographyPreference,
            panelColor: panel,
            nameColor: appearance.elementForeground(.playerName, slotKey: slotKey),
            scoreColor: appearance.elementForeground(.mainScore, slotKey: slotKey),
            setsColor: setsColor(slotKey: slotKey),
            nameFontCode: appearance.styleProfileV2.nameFontCode,
            styleSlotKey: slotKey,
            topContentInset: isStyleEditing ? ScoreboardStyleEditOverlayView.topControlsReservedHeight : 0
        )
        .contentShape(Rectangle())
        .gesture(
            SpatialTapGesture(count: 1)
                .onEnded { value in
                    guard isScoreTouchAllowed(location: value.location, panelSize: size) else { return }
                    handlePanelTap(side)
                }
        )
        .simultaneousGesture(
            DragGesture(minimumDistance: 50)
                .onEnded { value in
                    guard !isStyleEditing, !isEditMode, !openingCourtLocked else { return }
                    cancelPendingTap()
                    if value.translation.width < -50 && abs(value.translation.height) < 50 {
                        performUndo()
                    } else if value.translation.height < -50 && abs(value.translation.width) < 50 {
                        guard !store.state.finished else { return }
                        handlePointWon(side)
                    } else if value.translation.height > 50 && abs(value.translation.width) < 50 {
                        guard !store.state.finished else { return }
                        let points = side == .left ? store.state.leftPoints : store.state.rightPoints
                        guard points > 0 else { return }
                        VibrationManager.shared.vibrateLight()
                        dispatch(.adjustPoints(side: side, delta: -1))
                    }
                }
        )
    }

    /// 照片主题场景需要的投屏输出（抬头/时钟）单独观测：
    /// 之前由记分板本体 `@ObservedObject` 持全局单例，任何投屏状态变化都会重算整页。
    private func photoScene(_ displayState: ScoreboardDisplayState?) -> some View {
        func team(_ screenSide: MatchSide) -> ScoreboardPhotoScene.Team {
            let side = logicalSide(forScreen: screenSide)
            let left = side == .left
            let name: String
            if let doubles = store.state.doubles {
                let slots = left ? [0, 2] : [1, 3]
                name = slots.compactMap { doubles.playerName(at: $0) }.joined(separator: " / ")
            } else { name = scoreboardDisplayName(for: side) }
            let keyPoint = KeyPointResolver.rally(state: store.state)
            let badge: String? = keyPoint?.side == side ? (keyPoint?.kind == .match ? "match" : keyPoint?.kind == .set ? "set" : "game") : nil
            let slot: ScoreboardStyleSlotKeyV2 = left ? .sideLeft : .sideRight
            let doubles = store.state.doubles != nil
            return .init(name: name, score: "\(displayedPoints(for: side))", sets: "\(displayedSets(for: side))", color: left ? palette.left : palette.right,
                nameColor: Color(hex: appearance.styleProfileV2.resolvedElementTextHex(doubles ? .playerName : .teamName, slotKey: slot)),
                scoreColor: Color(hex: appearance.styleProfileV2.resolvedElementTextHex(.mainScore, slotKey: slot)),
                setsColor: Color(hex: appearance.styleProfileV2.resolvedElementTextHex(doubles ? .setGameScore : .setScore, slotKey: slot)),
                markers: pingPongMarkerStatus(forScreen: screenSide), badgeKind: store.state.finished ? nil : badge)
        }
        let receiverLeft: Bool? = {
            guard receiverIndicatorVisible, gameType == .pingpongDoubles,
                  let doubles = store.state.doubles else { return nil }
            let receiverSide: MatchSide = isTeam0DoublesSlot(doubles.receiverSlotIndex) ? .left : .right
            return logicalSide(forScreen: .left) == receiverSide
        }()
        return ScoreboardPhotoScene(left: team(.left), right: team(.right), title: photoTitle,
            backdrop: appearance.styleProfileV2.backdrop ?? ScoreboardBackdrop(),
            servingLeft: appearance.styleProfileV2.serverIndicatorHidden || store.state.finished ? nil : logicalSide(forScreen: .left) == store.state.servingSide,
            servingColor: appearance.serverIndicatorColor,
            receiverLeft: receiverLeft,
            receiverColor: receiverIndicatorColor,
            indicatorStyle: appearance.styleProfileV2.serverIndicatorStyle ?? "arrow", gameType: ScoreboardStyleID(scoreCoreGameType: gameType).rawValue, clock: displayState?.clock.flatMap { $0.visible ? $0 : nil },
            onTap: { screenLeft in handlePanelTap(logicalSide(forScreen: screenLeft ? .left : .right)) },
            onSubtract: { screenLeft in
                guard !scoringLocked, !store.state.finished else { return }
                let side = logicalSide(forScreen: screenLeft ? .left : .right)
                guard (side == .left ? store.state.leftPoints : store.state.rightPoints) > 0 else { return }
                VibrationManager.shared.vibrateLight()
                dispatch(.adjustPoints(side: side, delta: -1))
            }, onUndo: { guard !scoringLocked else { return }; performUndo() }, touchGuard: appearance.touchGuard)
    }

    private func singlesHalf(screenSide: MatchSide, size: CGSize) -> some View {
        let side = logicalSide(forScreen: screenSide)
        let isLeft = side == .left
        let color = isLeft ? palette.left : palette.right
        let textColor = palette.foreground(for: isLeft ? .team0 : .team1)

        return ZStack {
            color
            if isEditMode {
                singlesEditContent(side: side, size: size)
            } else {
                singlesPlayContent(side: side, size: size)
            }
        }
        .foregroundStyle(textColor)
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(
            SpatialTapGesture(count: 1)
                .onEnded { value in
                    guard isScoreTouchAllowed(location: value.location, panelSize: size) else { return }
                    handlePanelTap(side)
                }
        )
        .simultaneousGesture(
            DragGesture(minimumDistance: 50)
                .onEnded { value in
                    guard !isStyleEditing, !isEditMode, !openingCourtLocked else { return }
                    cancelPendingTap()
                    if value.translation.width < -50 && abs(value.translation.height) < 50 {
                        performUndo()
                    } else if value.translation.height < -50 && abs(value.translation.width) < 50 {
                        // 对齐安卓上滑加分（scoreboardPanelSwipeGestures onAdd）；
                        // 滑动与点击互斥，先清掉挂起的单击再立即结算。
                        guard !store.state.finished else { return }
                        handlePointWon(side)
                    } else if value.translation.height > 50 && abs(value.translation.width) < 50 {
                        guard !store.state.finished else { return }
                        let points = side == .left ? store.state.leftPoints : store.state.rightPoints
                        guard points > 0 else { return }
                        VibrationManager.shared.vibrateLight()
                        dispatch(.adjustPoints(side: side, delta: -1))
                    }
                }
        )
    }

    private func singlesPlayContent(side: MatchSide, size: CGSize) -> some View {
        let name = scoreboardDisplayName(for: side)
        let score = displayedPoints(for: side)
        let sets = displayedSets(for: side)
        let typography = resolvedTypography(
            name: name,
            score: "\(score)",
            secondary: "\(sets)",
            size: size
        )
        let mainSize = typography.scoreFontSize
        let setSize = typography.secondaryFontSize
        let nameSize = typography.nameFontSize
        let nameToMain = typography.nameToScoreSpacing
        let mainToSet = ScoreboardLayoutMetrics.mainToSetSpacing(halfViewportHeight: size.height)
        // 元素级取色（V2 槽位配置优先；未配置时回落面板级解析色）。
        let slotKey: ScoreboardStyleSlotKeyV2 = side == .left ? .sideLeft : .sideRight
        let nameElement: ScoreboardStyleElementKeyV2 = isFoosballDoubles ? .playerName : .teamName
        let secondaryElement: ScoreboardStyleElementKeyV2 = isFoosballDoubles ? .setGameScore : .setScore

        return VStack(spacing: 0) {
            Text(name)
                .font(appearance.nameFont(size: nameSize, weight: .bold))
                .foregroundStyle(appearance.elementForeground(nameElement, slotKey: slotKey))
                .styleElementSelectable(nameElement, slotKey: slotKey)
                .lineLimit(isFoosballDoubles ? 2 : 1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 8)
            Spacer().frame(height: nameToMain)
            Text("\(score)")
                .font(typographyPreference.font.swiftUIFont(size: mainSize))
                .foregroundStyle(appearance.elementForeground(.mainScore, slotKey: slotKey))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .accessibilityIdentifier("rally_score_\(side == .left ? "left" : "right")")
            Spacer().frame(height: mainToSet)
            Text("\(sets)")
                .font(typographyPreference.font.swiftUIFont(size: setSize))
                .foregroundStyle(setsColor(slotKey: slotKey))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 局分色：V2 配置优先；未配置保持旧默认（面板解析色 70% 透明）。
    private func setsColor(slotKey: ScoreboardStyleSlotKeyV2, element: ScoreboardStyleElementKeyV2 = .setScore) -> Color {
        if appearance.hasElementColor(element, slotKey: slotKey) {
            return appearance.elementForeground(element, slotKey: slotKey)
        }
        return palette.foreground(for: slotKey.legacySlot == .team0 ? .team0 : .team1).opacity(0.7)
    }

    private func singlesEditContent(side: MatchSide, size: CGSize) -> some View {
        let isLeft = side == .left
        let name = isLeft ? editLeftName : editRightName
        let score = isLeft ? store.state.leftPoints : store.state.rightPoints
        let sets = isLeft ? store.state.leftSets : store.state.rightSets
        let typography = resolvedTypography(
            name: name,
            score: "\(score)",
            secondary: "\(sets)",
            size: size,
            reservedHeight: 32
        )
        let mainSize = ScoreboardLayoutMetrics.editMainScoreFontSize(
            regularSize: typography.scoreFontSize
        )
        let setSize = typography.secondaryFontSize
        let nameToMain = typography.nameToScoreSpacing
        let mainToSet = ScoreboardLayoutMetrics.mainToSetSpacing(halfViewportHeight: size.height)

        return VStack(spacing: 0) {
            if gameType == .beachVolleyball {
                beachNamesEditor(isLeft: isLeft)
            } else {
                ScoreboardNameEditorField(
                    placeholder: primaryNameType == .player
                        ? NSLocalizedString("setup_player_name", value: "选手名称", comment: "")
                        : NSLocalizedString("team_name", value: "队名", comment: ""),
                    text: isLeft ? $editLeftName : $editRightName,
                    nameType: primaryNameType,
                    scoreboardFont: typographyPreference.font,
                    textColor: palette.control,
                    onSubmit: commitSinglesNamesIfNeeded,
                    onSelection: { _ in commitSinglesNamesIfNeeded() },
                    accessibilityIdentifier: isLeft
                        ? "rally_left_name_editor"
                        : "rally_right_name_editor"
                )
                .padding(.horizontal, 16)
            }

            Spacer().frame(height: nameToMain)

            editAdjustRow(
                value: score,
                fontSize: mainSize,
                useSecondaryColor: false,
                canDecrement: score > 0,
                onDecrement: { dispatch(.adjustPoints(side: side, delta: -1)) },
                onIncrement: { adjustPointsInEdit(side: side, delta: 1) }
            )

            Spacer().frame(height: mainToSet)

            editAdjustRow(
                value: sets,
                fontSize: setSize,
                useSecondaryColor: true,
                canDecrement: sets > 0,
                onDecrement: { dispatch(.adjustSets(side: side, delta: -1)) },
                onIncrement: { adjustSetsInEdit(side: side, delta: 1) }
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .offset(y: ScoreboardLayoutMetrics.editContentVerticalOffset(panelHeight: size.height))
    }

    // MARK: - Foosball doubles

    /// Foosball 2V2 keeps the normal two-panel scoreboard in play mode. Only
    /// edit mode expands each joined team name into its two player fields.
    private func foosballDoublesHalf(screenSide: MatchSide, size: CGSize) -> some View {
        let side = logicalSide(forScreen: screenSide)
        let color = side == .left ? palette.left : palette.right
        let textColor = palette.foreground(for: side == .left ? .team0 : .team1)

        return ZStack {
            color
            if isEditMode {
                foosballDoublesEditContent(side: side, size: size)
            } else {
                singlesPlayContent(side: side, size: size)
            }
        }
        .foregroundStyle(textColor)
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(
            SpatialTapGesture(count: 1)
                .onEnded { value in
                    guard isScoreTouchAllowed(location: value.location, panelSize: size) else { return }
                    handlePanelTap(side)
                }
        )
        .simultaneousGesture(
            DragGesture(minimumDistance: 50)
                .onEnded { value in
                    guard !isStyleEditing, !isEditMode, !openingCourtLocked else { return }
                    cancelPendingTap()
                    if value.translation.width < -50 && abs(value.translation.height) < 50 {
                        performUndo()
                    } else if value.translation.height < -50 && abs(value.translation.width) < 50 {
                        // 对齐安卓上滑加分（scoreboardPanelSwipeGestures onAdd）；
                        // 滑动与点击互斥，先清掉挂起的单击再立即结算。
                        guard !store.state.finished else { return }
                        handlePointWon(side)
                    } else if value.translation.height > 50 && abs(value.translation.width) < 50 {
                        guard !store.state.finished else { return }
                        let points = side == .left ? store.state.leftPoints : store.state.rightPoints
                        guard points > 0 else { return }
                        VibrationManager.shared.vibrateLight()
                        dispatch(.adjustPoints(side: side, delta: -1))
                    }
                }
        )
    }

    private func foosballDoublesEditContent(side: MatchSide, size: CGSize) -> some View {
        let isLeft = side == .left
        let score = isLeft ? store.state.leftPoints : store.state.rightPoints
        let sets = isLeft ? store.state.leftSets : store.state.rightSets
        let slots = isLeft ? (0, 2) : (1, 3)
        let joinedName = [editDoublesNames[slots.0], editDoublesNames[slots.1]].max(by: { $0.count < $1.count }) ?? ""
        let typography = resolvedTypography(
            name: joinedName,
            score: "\(score)",
            secondary: "\(sets)",
            size: size,
            reservedHeight: 48
        )
        let mainSize = ScoreboardLayoutMetrics.editMainScoreFontSize(
            regularSize: typography.scoreFontSize
        )
        let setSize = typography.secondaryFontSize
        let nameToMain = typography.nameToScoreSpacing
        let mainToSet = ScoreboardLayoutMetrics.mainToSetSpacing(halfViewportHeight: size.height)

        return VStack(spacing: 0) {
            VStack(spacing: 6) {
                foosballDoublesEditNameField(slot: slots.0)
                foosballDoublesEditNameField(slot: slots.1)
            }
            .padding(.horizontal, 16)

            Spacer().frame(height: nameToMain)

            editAdjustRow(
                value: score,
                fontSize: mainSize,
                useSecondaryColor: false,
                canDecrement: score > 0,
                onDecrement: { dispatch(.adjustPoints(side: side, delta: -1)) },
                onIncrement: { adjustPointsInEdit(side: side, delta: 1) }
            )

            Spacer().frame(height: mainToSet)

            editAdjustRow(
                value: sets,
                fontSize: setSize,
                useSecondaryColor: true,
                canDecrement: sets > 0,
                onDecrement: { dispatch(.adjustSets(side: side, delta: -1)) },
                onIncrement: { adjustSetsInEdit(side: side, delta: 1) }
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .offset(y: ScoreboardLayoutMetrics.editContentVerticalOffset(panelHeight: size.height))
    }

    private func foosballDoublesEditNameField(slot: Int) -> some View {
        let fallback = store.state.doubles?.playerName(at: slot) ?? ""
        return ScoreboardNameEditorField(
            placeholder: NSLocalizedString("multi_score_player_default", value: "玩家", comment: ""),
            text: Binding(
                get: {
                    guard editDoublesNames.indices.contains(slot) else { return fallback }
                    return editDoublesNames[slot]
                },
                set: { newValue in
                    guard editDoublesNames.indices.contains(slot) else { return }
                    editDoublesNames[slot] = newValue
                    let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty, !scoringLocked else { return }
                    dispatch(.setDoublesPlayerName(slot: slot, name: trimmed))
                }
            ),
            nameType: .player,
            scoreboardFont: typographyPreference.font,
            textColor: palette.control,
            accessibilityIdentifier: "foosball_doubles_player_\(slot)_editor"
        )
    }

    private func scoreboardDisplayName(for side: MatchSide) -> String {
        guard isFoosballDoubles, let doubles = store.state.doubles else {
            return side == .left ? store.state.leftName : store.state.rightName
        }
        let slots = side == .left ? (0, 2) : (1, 3)
        return joinFoosballNames(
            doubles.playerName(at: slots.0) ?? "",
            doubles.playerName(at: slots.1) ?? ""
        )
    }

    private func joinFoosballNames(_ first: String, _ second: String) -> String {
        let a = first.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = second.trimmingCharacters(in: .whitespacesAndNewlines)
        if !a.isEmpty && !b.isEmpty { return "\(a)/\(b)" }
        return a.isEmpty ? b : a
    }

    // MARK: - Doubles

    private func doublesHalf(screenSide: MatchSide, size: CGSize) -> some View {
        let side = logicalSide(forScreen: screenSide)
        let isLeft = side == .left
        let color = isLeft ? palette.left : palette.right
        let textColor = palette.foreground(for: isLeft ? .team0 : .team1)
        let editTopInset = isEditMode
            ? ScoreboardLayoutMetrics.nameTopPadding(panelHeight: size.height, isEditMode: true)
            : 0
        let scoreboardScreenWidth = size.width * 2
        let editNamesHeight = ScoreboardLayoutMetrics.doublesEditNamesRegionHeight(
            isLargeScreen: Theme.usesPadLayout && scoreboardScreenWidth >= 720,
            screenWidth: scoreboardScreenWidth
        )
        let editFieldHeight = ScoreboardLayoutMetrics.scoreboardNameEditorHeight(
            screenWidth: scoreboardScreenWidth
        )
        let scoreRowHeight = isEditMode
            ? max(1, size.height - editTopInset - editNamesHeight)
            : size.height / 3
        let (topName, bottomName) = doublesCornerNames(screenSide: screenSide)
        let topSlot = doublesTopSlot(screenSide: screenSide)
        let bottomSlot = doublesBottomSlot(screenSide: screenSide)
        let receiverMarkerSize = max(
            18,
            (ScoreboardLayoutMetrics.serveIndicatorSize(halfViewportSize: size) * 0.62).rounded()
        )

        return ZStack {
            color
            if isEditMode {
                VStack(spacing: 0) {
                    VStack(spacing: Theme.usesPadLayout ? 10 : 4) {
                        doublesNameCell(
                            name: topName,
                            slot: topSlot,
                            fontSize: doublesNameFontSize(panelSize: size),
                            height: editFieldHeight,
                            screenSide: screenSide,
                            receiverMarkerSize: receiverMarkerSize
                        )
                        doublesNameCell(
                            name: bottomName,
                            slot: bottomSlot,
                            fontSize: doublesNameFontSize(panelSize: size),
                            height: editFieldHeight,
                            screenSide: screenSide,
                            receiverMarkerSize: receiverMarkerSize
                        )
                    }
                    .padding(.horizontal, Theme.usesPadLayout ? 12 : 8)
                    .padding(.top, Theme.usesPadLayout ? 12 : 6)
                    .frame(height: editNamesHeight, alignment: .top)

                    doublesEditScoreRow(
                        screenSide: screenSide,
                        side: side,
                        height: scoreRowHeight,
                        panelSize: size
                    )
                }
                .padding(.top, editTopInset)
                .frame(height: size.height, alignment: .top)
            } else {
                VStack(spacing: 0) {
                    doublesNameCell(
                        name: topName,
                        slot: topSlot,
                        fontSize: doublesNameFontSize(panelSize: size),
                        height: size.height / 3,
                        screenSide: screenSide,
                        receiverMarkerSize: receiverMarkerSize
                    )
                    Spacer(minLength: 0)
                    doublesNameCell(
                        name: bottomName,
                        slot: bottomSlot,
                        fontSize: doublesNameFontSize(panelSize: size),
                        height: size.height / 3,
                        screenSide: screenSide,
                        receiverMarkerSize: receiverMarkerSize
                    )
                }
                doublesPlayScoreRow(
                    screenSide: screenSide,
                    side: side,
                    height: ScoreboardLayoutMetrics.doublesScoreRegionHeight(panelHeight: size.height),
                    panelSize: size
                )
            }
        }
        .foregroundStyle(textColor)
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(
            SpatialTapGesture(count: 1)
                .onEnded { value in
                    guard isScoreTouchAllowed(location: value.location, panelSize: size) else { return }
                    handlePanelTap(side)
                }
        )
        .simultaneousGesture(
            DragGesture(minimumDistance: 50)
                .onEnded { value in
                    guard !isStyleEditing, !isEditMode, !openingCourtLocked else { return }
                    cancelPendingTap()
                    if value.translation.width < -50 && abs(value.translation.height) < 50 {
                        performUndo()
                    } else if value.translation.height < -50 && abs(value.translation.width) < 50 {
                        // 对齐安卓上滑加分（scoreboardPanelSwipeGestures onAdd）；
                        // 滑动与点击互斥，先清掉挂起的单击再立即结算。
                        guard !store.state.finished else { return }
                        handlePointWon(side)
                    } else if value.translation.height > 50 && abs(value.translation.width) < 50 {
                        guard !store.state.finished else { return }
                        let points = side == .left ? store.state.leftPoints : store.state.rightPoints
                        guard points > 0 else { return }
                        VibrationManager.shared.vibrateLight()
                        dispatch(.adjustPoints(side: side, delta: -1))
                    }
                }
        )
    }

    private func doublesPlayScoreRow(screenSide: MatchSide, side: MatchSide, height: CGFloat, panelSize: CGSize) -> some View {
        let score = displayedPoints(for: side)
        let sets = displayedSets(for: side)
        let typography = resolvedTypography(
            name: "",
            score: "\(score)",
            secondary: "\(sets)",
            size: CGSize(width: panelSize.width, height: height),
            secondaryIsInline: true,
            referenceHeight: panelSize.height
        )
        let mainSize = typography.scoreFontSize
        let setSize = ScoreboardLayoutMetrics.doublesSecondaryScoreFontSize(
            regularSize: typography.secondaryFontSize
        )
        let secondaryColumnWidth = ScoreboardLayoutMetrics.doublesSecondaryColumnWidth(
            halfViewportWidth: panelSize.width
        )
        // 元素级取色（V2 槽位配置优先；未配置时回落旧默认）。
        let slotKey: ScoreboardStyleSlotKeyV2 = side == .left ? .sideLeft : .sideRight
        let scoreColor = appearance.elementForeground(.mainScore, slotKey: slotKey)
        let setsColor: Color = appearance.hasElementColor(.setGameScore, slotKey: slotKey)
            ? appearance.elementForeground(.setGameScore, slotKey: slotKey)
            : palette.secondary

        return HStack(spacing: 0) {
            if screenSide == .left {
                Text("\(score)")
                    .font(typographyPreference.font.swiftUIFont(size: mainSize))
                    .foregroundStyle(scoreColor)
                    .styleElementSelectable(.mainScore, slotKey: slotKey)
                    .accessibilityIdentifier("rally_doubles_score_\(side == .left ? "left" : "right")")
                    .accessibilityHidden(openingCourtLocked)
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                Text("\(sets)")
                    .font(typographyPreference.font.swiftUIFont(size: setSize))
                    .monospacedDigit()
                    .foregroundStyle(setsColor)
                    .styleElementSelectable(.setGameScore, slotKey: slotKey)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .frame(width: secondaryColumnWidth)
            } else {
                Text("\(sets)")
                    .font(typographyPreference.font.swiftUIFont(size: setSize))
                    .monospacedDigit()
                    .foregroundStyle(setsColor)
                    .styleElementSelectable(.setGameScore, slotKey: slotKey)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .frame(width: secondaryColumnWidth)
                Text("\(score)")
                    .font(typographyPreference.font.swiftUIFont(size: mainSize))
                    .foregroundStyle(scoreColor)
                    .styleElementSelectable(.mainScore, slotKey: slotKey)
                    .accessibilityIdentifier("rally_doubles_score_\(side == .left ? "left" : "right")")
                    .accessibilityHidden(openingCourtLocked)
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
    }

    private func doublesEditScoreRow(
        screenSide: MatchSide,
        side: MatchSide,
        height: CGFloat,
        panelSize: CGSize
    ) -> some View {
        let isLeft = side == .left
        let score = isLeft ? store.state.leftPoints : store.state.rightPoints
        let sets = isLeft ? store.state.leftSets : store.state.rightSets
        let typography = resolvedTypography(
            name: "",
            score: "\(score)",
            secondary: "\(sets)",
            size: panelSize
        )
        let mainSize = ScoreboardLayoutMetrics.doublesEditMainScoreFontSize(
            regularSize: typography.scoreFontSize,
            isLargeScreen: Theme.usesPadLayout
        )
        let setSize = ScoreboardLayoutMetrics.doublesEditSecondaryScoreFontSize(
            regularSize: typography.secondaryFontSize,
            isLargeScreen: Theme.usesPadLayout
        )
        let controlSize = ScoreboardLayoutMetrics.doublesEditControlSize(
            isLargeScreen: Theme.usesPadLayout
        )

        return VStack(spacing: Theme.usesPadLayout ? 10 : 5) {
            editAdjustRow(
                value: score,
                fontSize: mainSize,
                useSecondaryColor: false,
                canDecrement: score > 0,
                controlSize: controlSize,
                spacing: Theme.usesPadLayout ? 20 : 10,
                valueMinWidth: Theme.usesPadLayout ? 72 : 48,
                onDecrement: { dispatch(.adjustPoints(side: side, delta: -1)) },
                onIncrement: { adjustPointsInEdit(side: side, delta: 1) }
            )
            editAdjustRow(
                value: sets,
                fontSize: setSize,
                useSecondaryColor: true,
                canDecrement: sets > 0,
                controlSize: controlSize,
                spacing: Theme.usesPadLayout ? 18 : 8,
                valueMinWidth: Theme.usesPadLayout ? 40 : 28,
                onDecrement: { dispatch(.adjustSets(side: side, delta: -1)) },
                onIncrement: { adjustSetsInEdit(side: side, delta: 1) }
            )
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
    }

    private func doublesNameCell(
        name: String,
        slot: Int,
        fontSize: CGFloat,
        height: CGFloat,
        screenSide: MatchSide,
        receiverMarkerSize: CGFloat
    ) -> some View {
        let doubles = store.state.doubles
        let isServer = doubles?.serverSlotIndex == slot
        let isReceiver = doubles?.receiverSlotIndex == slot
        let showsReceiverMarker = isReceiver && !isEditMode && receiverIndicatorVisible
        let receiverMarkerTopOffset = max(0, (height * 0.5 - fontSize * 0.43).rounded())
        let nameColor: Color = {
            if isServer { return palette.foreground }
            if isReceiver { return palette.secondary }
            return palette.foreground.opacity(0.85)
        }()
        let showFlash = flashSlots.contains(slot) && flashActive
        let flashColor = Color(red: 1, green: 215 / 255, blue: 0).opacity(0.45)

        return ZStack {
            if showFlash {
                flashColor
            }
            if isEditMode {
                ScoreboardNameEditorField(
                    placeholder: NSLocalizedString("multi_score_player_default", value: "玩家", comment: ""),
                    text: Binding(
                        get: {
                            guard editDoublesNames.indices.contains(slot) else { return name }
                            return editDoublesNames[slot]
                        },
                        set: { newValue in
                            guard editDoublesNames.indices.contains(slot) else { return }
                            editDoublesNames[slot] = newValue
                            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty {
                                guard !scoringLocked else { return }
                                dispatch(.setDoublesPlayerName(slot: slot, name: trimmed))
                            }
                        }
                    ),
                    nameType: .player,
                    scoreboardFont: typographyPreference.font,
                    textColor: palette.control,
                    accessibilityIdentifier: "rally_doubles_player_\(slot)_editor"
                )
            } else {
                Text(name)
                    .font(appearance.nameFont(size: fontSize, weight: .bold))
                    .foregroundStyle(nameColor)
                    .truncationMode(.tail)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, showsReceiverMarker ? 8 + receiverMarkerSize : 8)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .overlay(alignment: screenSide == .left ? Alignment.topTrailing : Alignment.topLeading) {
            if showsReceiverMarker {
                ReceiverPaddleIndicator(size: receiverMarkerSize, color: receiverIndicatorColor)
                    .offset(x: screenSide == .left ? -6 : 6, y: receiverMarkerTopOffset)
                    .accessibilityIdentifier("rally_doubles_receiver_marker_\(slot)")
            }
        }
    }

    private func doublesNameFontSize(panelSize: CGSize) -> CGFloat {
        let longestName = store.state.doubles?.playerNames.max(by: { $0.count < $1.count }) ?? ""
        let measured = resolvedTypography(
            name: longestName,
            score: "",
            secondary: "",
            size: panelSize
        ).nameFontSize
        return panelSize.width < 360 ? min(measured, max(14, panelSize.width * 0.12)) : measured
    }

    private func doublesTopSlot(screenSide: MatchSide) -> Int {
        doublesDisplaySlots(screenSide: screenSide).top
    }

    private func doublesBottomSlot(screenSide: MatchSide) -> Int {
        doublesDisplaySlots(screenSide: screenSide).bottom
    }

    private func doublesCornerNames(screenSide: MatchSide) -> (String, String) {
        guard let doubles = store.state.doubles else { return ("", "") }
        let slots = doublesDisplaySlots(screenSide: screenSide)
        return (
            doubles.playerName(at: slots.top) ?? "",
            doubles.playerName(at: slots.bottom) ?? ""
        )
    }

    private func doublesDisplaySlots(screenSide: MatchSide) -> (top: Int, bottom: Int) {
        let logical = logicalSide(forScreen: screenSide)
        guard let doubles = store.state.doubles else {
            return logical == .left ? (0, 2) : (1, 3)
        }
        let display = RallyDoublesDisplayState.resolve(
            doubles: doubles,
            logicalSide: logical,
            screenSide: screenSide,
            appliesCourtOrder: !isEditMode,
            mirrorsPickleballRightCourt: !store.collaborativeMode
        )
        return (display.topPlayerIndex, display.bottomPlayerIndex)
    }

    // MARK: - Edit helpers

    private func editAdjustRow(
        value: Int,
        fontSize: CGFloat,
        useSecondaryColor: Bool,
        canDecrement: Bool,
        controlSize: CGFloat = 50,
        spacing: CGFloat = 16,
        valueMinWidth: CGFloat = 0,
        onDecrement: @escaping () -> Void,
        onIncrement: @escaping () -> Void
    ) -> some View {
        HStack(spacing: spacing) {
            editCircleButton(
                systemName: "minus",
                enabled: canDecrement,
                size: controlSize,
                action: onDecrement
            )
            Text("\(value)")
                .font(typographyPreference.font.swiftUIFont(size: fontSize))
                .monospacedDigit()
                .foregroundStyle(useSecondaryColor ? palette.secondary : palette.foreground)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .frame(minWidth: valueMinWidth)
            editCircleButton(
                systemName: "plus",
                enabled: true,
                size: controlSize,
                action: onIncrement
            )
        }
    }

    private func editCircleButton(
        systemName: String,
        enabled: Bool,
        size: CGFloat = 50,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: {
            // 对齐安卓 ScoreEditAdjustRows：编辑面板 ± 按钮轻震反馈。
            VibrationManager.shared.vibrateLight()
            action()
        }) {
            Image(systemName: systemName)
                .font(.system(size: Swift.min(20, size * 0.4), weight: .bold))
                .foregroundStyle(enabled ? palette.foreground.opacity(0.75) : palette.foreground.opacity(0.3))
                .frame(width: size, height: size)
                // 对齐安卓 ScoreEditAdjustRows：按钮底色用主题控制色（白底主题为深色）。
                .background(Circle().fill(palette.control.opacity(0.12)))
        }
        .disabled(!enabled)
        .buttonStyle(.plain)
    }

    private func beachNamesEditor(isLeft: Bool) -> some View {
        let start = isLeft ? 0 : 2
        return VStack(spacing: 4) {
            ForEach(start..<(start + 2), id: \.self) { index in
                ScoreboardNameEditorField(
                    placeholder: DefaultParticipantNames.doublesMembers[index],
                    text: $editBeachNames[index],
                    nameType: .player,
                    scoreboardFont: typographyPreference.font,
                    textColor: palette.control,
                    onSubmit: commitSinglesNamesIfNeeded,
                    onSelection: { _ in commitSinglesNamesIfNeeded() },
                    accessibilityIdentifier: "beach_volleyball_player_\(index)_editor"
                )
            }
        }
        .padding(.horizontal, 16)
    }

    private func syncEditNamesFromState() {
        editLeftName = store.state.leftName
        editRightName = store.state.rightName
        if gameType == .beachVolleyball {
            if let names = store.state.competitionPlayerNames, names.count == 4 {
                editBeachNames = names
            } else {
                editBeachNames = BeachVolleyballNames.split(editLeftName) + BeachVolleyballNames.split(editRightName)
            }
        }
        if let doubles = store.state.doubles {
            editDoublesNames = (0..<4).map { doubles.playerName(at: $0) ?? "" }
        }
    }

    private func commitSinglesNamesIfNeeded() {
        if gameType == .beachVolleyball {
            let names = editBeachNames.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard !scoringLocked,
                  names != store.state.competitionPlayerNames,
                  names.prefix(2).contains(where: { !$0.isEmpty }),
                  names.suffix(2).contains(where: { !$0.isEmpty }) else { return }
            dispatch(.setBeachVolleyballPlayers(names))
            return
        }
        let left = editLeftName.trimmingCharacters(in: .whitespacesAndNewlines)
        let right = editRightName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !left.isEmpty, !right.isEmpty else { return }
        if left != store.state.leftName || right != store.state.rightName {
            guard !scoringLocked else { return }
            dispatch(.setNames(left: left, right: right))
        }
    }

    // MARK: - Doubles flash

    private struct PendingDoublesFlash {
        let previousDoubles: RallyDoublesState
    }

    private func handlePointWon(_ side: MatchSide) {
        guard !openingCourtLocked else { return }
        guard !scoringLocked else {
            if linkScoringLocked {
                showToast(NSLocalizedString("linked_score_watch_control_readonly_toast", value: "手表计分中，手机暂不能计分", comment: ""))
            }
            return
        }
        // 仅羽毛球/匹克球双打有位置轮转，发球方得分时高亮该队两人以提示换位；
        // 乒乓球、桌上足球双打无轮转，不闪烁。
        if let doubles = store.state.doubles,
           gameType == .badmintonDoubles || gameType == .pickleballDoubles {
            pendingDoublesFlash = PendingDoublesFlash(previousDoubles: doubles)
        }
        VibrationManager.shared.vibrateLight()
        dispatch(.pointWon(side), onApplied: processPendingDoublesFlash)
        revealImmersiveChrome()
    }

    private func processPendingDoublesFlash() {
        guard let pending = pendingDoublesFlash else { return }
        pendingDoublesFlash = nil
        let slots = RallyDoublesFlashResolver.slots(
            previous: pending.previousDoubles,
            current: store.state.doubles
        )
        guard !slots.isEmpty else { return }
        runDoublesFlash(slots: slots)
    }

    private func runDoublesFlash(slots: Set<Int>) {
        flashTask?.cancel()
        flashTask = Task { @MainActor in
            flashSlots = slots
            flashActive = false
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            for step in 0..<4 {
                flashActive = step.isMultiple(of: 2)
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
            }
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            flashActive = false
            flashSlots = []
        }
    }

    // MARK: - Serve indicator

    private var keyPointDoublesTopRow: Bool? {
        guard showsServeIndicator,
              !isFoosballDoubles,
              let doubles = store.state.doubles else { return nil }
        return doublesServerIsTopRow(doubles)
    }

    private func doublesServerIsTopRow(_ doubles: RallyDoublesState) -> Bool {
        let servingScreenSide: MatchSide = logicalSide(forScreen: .left) == store.state.servingSide
            ? .left
            : .right
        let servingLogicalSide = logicalSide(forScreen: servingScreenSide)
        let display = RallyDoublesDisplayState.resolve(
            doubles: doubles,
            logicalSide: servingLogicalSide,
            screenSide: servingScreenSide,
            mirrorsPickleballRightCourt: !store.collaborativeMode
        )
        return display.serverIsTop ?? (doubles.serverSlotIndex == 0 || doubles.serverSlotIndex == 1)
    }

    @ViewBuilder
    private func serveIndicatorOverlay(size: CGSize, triangleSize: CGFloat) -> some View {
        let servingIsLeftScreen: Bool = {
            let serving = store.state.servingSide
            let leftLogical = logicalSide(forScreen: .left)
            return serving == leftLogical
        }()

        if isDoubles, !isFoosballDoubles, let doubles = store.state.doubles {
            let isTopRow = doublesServerIsTopRow(doubles)
            CenterLineServeIndicator(
                isLeftServing: servingIsLeftScreen,
                triangleSize: triangleSize,
                color: appearance.serverIndicatorColor, styleCode: appearance.styleProfileV2.serverIndicatorStyle ?? "arrow", gameType: ScoreboardStyleID(scoreCoreGameType: gameType).rawValue
            )
            .position(
                x: size.width / 2,
                y: ScoreboardServeGeometry.doublesAnchorY(height: size.height, topRow: isTopRow)
            )
            .allowsHitTesting(false)
        } else {
            CenterLineServeIndicator(
                isLeftServing: servingIsLeftScreen,
                triangleSize: triangleSize,
                color: appearance.serverIndicatorColor, styleCode: appearance.styleProfileV2.serverIndicatorStyle ?? "arrow", gameType: ScoreboardStyleID(scoreCoreGameType: gameType).rawValue
            )
                .position(x: size.width / 2, y: size.height / 2)
                .allowsHitTesting(false)
        }
    }

    // MARK: - Chrome

    private var isSpecialtyRallyRoom: Bool {
        store.collaborativeMode && [.pickleball, .pickleballDoubles, .foosball, .foosballDoubles].contains(gameType)
    }

    private var chromeOverlay: some View {
        ZStack {
            VStack {
                if editAboveMenu { Spacer() }
                HStack(spacing: 8) {
                    Spacer()
                    if !store.collaborativeMode {
                        chromeButton(
                            systemName: isEditMode ? "checkmark" : "pencil",
                            background: isEditMode ? Color(hex: "00C853") : palette.chrome
                        ) {
                            if isEditMode && !isFoosballDoubles {
                                commitSinglesNamesIfNeeded()
                            }
                            isEditMode.toggle()
                            VibrationManager.shared.vibrateMedium()
                        }
                        .accessibilityLabel(isEditMode ? NSLocalizedString("done", value: "完成", comment: "") : NSLocalizedString("edit", value: "编辑", comment: ""))
                    }
                }
                if !editAboveMenu { Spacer() }
            }
            .padding(.trailing, ScoreboardConstants.buttonPadding)
            .padding(.bottom, editAboveMenu ? ScoreboardConstants.editButtonBottomPadding : 0)
            .padding(.top, editAboveMenu ? 0 : ScoreboardConstants.buttonPadding)

            if !isEditMode {
                VStack {
                    Spacer()
                    HStack {
                        chromeButton(systemName: "chevron.left", action: requestBack)
                            .padding(.leading, ScoreboardConstants.buttonPadding)
                            .padding(.bottom, ScoreboardConstants.buttonPadding)
                        Spacer()
                        if showsVolleyballWhistle {
                            Button {
                                VibrationManager.shared.vibrateMedium()
                                SoundManager.shared.playSound("whistle")
                                revealImmersiveChrome()
                            } label: {
                                Image("icon_3d_whistle")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 24, height: 24)
                                    .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                                    .background(Circle().fill(palette.chrome))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(NSLocalizedString("menu_whistle", comment: "Whistle")))
                            .accessibilityIdentifier("volleyball_whistle_button")
                            .padding(.bottom, ScoreboardConstants.buttonPadding)
                        }
                        chromeButton(systemName: "line.3.horizontal") {
                            VibrationManager.shared.vibrateMedium()
                            showMenu = true
                        }
                        .modifier(ScoreboardMenuVoiceStatus(
                            isEnabled: voiceAnnouncementEnabled
                                && VoiceAnnouncementSupport.isSupported(gameType)
                                && SportsVoiceSupport.isSupported
                        ))
                        .padding(.trailing, ScoreboardConstants.buttonPadding)
                        .padding(.bottom, ScoreboardConstants.buttonPadding)
                    }
                }
            }
        }
        .allowsHitTesting(true)
    }

    private var showsVolleyballWhistle: Bool {
        !store.state.finished && !linkScoringLocked && !isEditMode
            && [.volleyball, .beachVolleyball, .airVolleyball].contains(gameType)
    }

    private func chromeButton(
        systemName: String,
        background: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: {
            action()
            revealImmersiveChrome()
        }) {
            Image(systemName: systemName)
                .font(.system(size: ScoreboardConstants.buttonIconSize))
                .foregroundColor(.white)
                .frame(width: ScoreboardConstants.buttonSize, height: ScoreboardConstants.buttonSize)
                .background(Circle().fill(background ?? palette.chrome))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(scoreboardChromeAccessibilityID(systemName))
        .modifier(ScoreboardBackButtonAccessibility(isBack: systemName == "chevron.left"))
    }

    private func scoreboardChromeAccessibilityID(_ systemName: String) -> String {
        switch systemName {
        case "chevron.left": ScoreboardConstants.backButtonAccessibilityID
        case "line.3.horizontal": "scoreboard_menu_button"
        case "pencil", "checkmark": "scoreboard_edit_button"
        default: "scoreboard_chrome_\(systemName.replacingOccurrences(of: ".", with: "_"))"
        }
    }

    /// 对齐安卓 S1DualSideScoreRouteScreen.supportsMatchTime：Rally 类项目中仅
    /// 乒乓球单打/毽球/壁球/排球/沙滩排球/气排球提供"显示/隐藏比赛时间"菜单项。
    private static func supportsMatchClockToggle(_ gameType: GameType) -> Bool {
        [.pingpong, .shuttlecock, .squash, .volleyball, .beachVolleyball, .airVolleyball]
            .contains(gameType)
    }

    private var menuItems: [ScoreboardMenuItem] {
        var extras: [ScoreboardMenuItem] = []
        extras.append(contentsOf: WatchLinkMenuSupport.extraItems(
            entryEnabled: AppFeatureFlags.watchLinkEntryEnabled,
            sessionId: watchSessionId
        ))
        if VoiceAnnouncementSupport.isSupported(gameType) {
            extras.append(
                ScoreboardMenuItem(
                    title: voiceAnnouncementEnabled
                        ? NSLocalizedString("voice_announcement_on", value: "语音：开", comment: "")
                        : NSLocalizedString("voice_announcement_off", value: "语音：关", comment: ""),
                    action: "voiceAnnouncement",
                    group: .sync,
                    icon: voiceAnnouncementEnabled ? "speaker.wave.2" : "speaker.slash",
                    keepDialogOpen: true
                )
            )
        }
        // 对齐安卓 S1DualSideScoreRouteScreen supportsMatchTime：乒乓球(单打)/毽球/壁球/三种排球
        // 的"显示/隐藏比赛时间"菜单项（双打不支持，与安卓一致）。
        if Self.supportsMatchClockToggle(appGameType) {
            let visible = matchClockSession?.isVisible ?? store.showMatchTimeEnabled
            extras.append(
                ScoreboardMenuItem(
                    // 开关类卡片恒定文案，状态交给颜色（对齐安卓 contentColor / 鸿蒙 activeColor）。
                    title: NSLocalizedString("scoreboard_match_time_menu", value: "时间显示", comment: ""),
                    action: "toggleMatchTime",
                    group: .tools,
                    icon: "clock",
                    keepDialogOpen: true,
                    activeColor: visible ? Theme.primary : nil
                )
            )
        }
        if gameType == .pingpongDoubles {
            let receiverShown = !appearance.styleProfileV2.serverIndicatorHidden
                && !appearance.styleProfileV2.receiverIndicatorHidden
            extras.append(
                ScoreboardMenuItem(
                    title: NSLocalizedString("scoreboard_style_receiver_indicator", value: "接发人标记", comment: ""),
                    action: "toggleReceiverIndicator",
                    group: .match,
                    iconAsset: receiverShown ? "ic_pingpong_paddle_menu_active" : "ic_pingpong_paddle_menu",
                    keepDialogOpen: true,
                    sortOrder: 40,
                    placeAtEnd: true
                )
            )
        }
        if [.pingpong, .pingpongDoubles].contains(gameType) {
            extras.append(contentsOf: pingPongAdministrativeMenuItems)
        }
        if isBadmintonGame {
            extras.append(contentsOf: badmintonAdministrativeMenuItems)
        }
        return ScoreboardMenuItemBuilder.defaultItems(
            showEndGame: !isSpecialtyRallyRoom,
            showExchangeSide: true,
            showWhistle: !showsVolleyballWhistle,
            showScreenshot: true,
            showDisplaySettings: true,
            showSettleMatch: !store.collaborativeMode && (gameType == .foosball || gameType == .foosballDoubles),
            resetConfirming: menuConfirm.resetConfirming,
            exchangeConfirming: menuConfirm.exchangeConfirming,
            finishConfirming: menuConfirm.finishConfirming,
            settleConfirming: menuConfirm.settleConfirming,
            scoringEnabled: !linkScoringLocked,
            extraItems: extras
        ).filter { item in
            if store.collaborativeMode, ["undo", "reset"].contains(item.action) { return false }
            return watchSessionId == nil || item.action != "reset"
        }
    }

    private func handleMenuAction(_ action: String) {
        if linkScoringLocked,
           !ScoreboardMenuActionPolicy.isAllowedWhileScoringLocked(action) {
            showToast(NSLocalizedString("linked_score_phone_follower", value: "当前由手表计分", comment: ""))
            return
        }
        menuConfirm.prepareForMenuTap(action)
        switch action {
        case "undo":
            performUndo()
        case ScoreboardMenuActionID.exchangeSide.rawValue:
            if menuConfirm.armOrConfirm(.exchangeSide) {
                dispatch(.exchangeSides)
            } else {
                showToast(ScoreboardMenuConfirmAction.exchangeSide.localizedToast)
            }
        case "reset":
            guard watchSessionId == nil else { return }
            if menuConfirm.armOrConfirm(.reset) {
                cancelTerminalSetPresentation()
                showGameOverDialog = false
                dispatch(.reset)
                showToast(NSLocalizedString("has_been_reset", value: "已重置", comment: ""))
                showMenu = false
            } else {
                showToast(ScoreboardMenuConfirmAction.reset.localizedToast)
            }
        case "endGame":
            showMenu = false
            showMatchEndDialog = true
        case "settleMatch":
            if menuConfirm.armOrConfirm(.settleMatch) {
                finishMatch()
                showMenu = false
            } else {
                showToast(ScoreboardMenuConfirmAction.settleMatch.localizedToast)
            }
        case "displaySettings":
            showMenu = false
            // 白名单项目打开新样式编辑器（对齐安卓 useStyleEditLabel 分叉）。
            if !styleEditorEntry.handleDisplaySettings(
                styleID: typographySession.styleID,
                typographySession: typographySession
            ) {
                showDisplaySettings = true
            }
        case "usageHint":
            showMenu = false
            activeUsageHintCoordinator?.presentFromMenu()
        case "voiceAnnouncement":
            guard SportsVoiceSupport.isSupported else { return }
            if !voiceAnnouncementEnabled, !ScoreVoiceAnnouncer.shared.prepareToEnable() { return }
            voiceAnnouncementEnabled.toggle()
            store.setVoiceAnnouncementEnabled(voiceAnnouncementEnabled)
            if voiceAnnouncementEnabled {
                speakOpeningAnnouncementIfNeeded()
            } else {
                cancelPendingOpeningAnnouncement()
                ScoreVoiceAnnouncer.shared.stop()
            }
        case "pingpongPause":
            showPingPongPauseDialog = true
        case "pingpongCards":
            showPingPongCardsDialog = true
        case "bd_cards":
            // 对齐安卓：休息/医疗中断期间不弹出判罚面板。
            guard officialBreakSession.state == nil else { break }
            badmintonMisconductSide = nil
            badmintonMisconductKind = nil
            showBadmintonMisconductDialog = true
        case "bd_medical":
            // 医疗中断 = 无时限正计时（从 00:00 起、不自动结束），只能手动「继续」恢复。
            guard officialBreakSession.state == nil else { break }
            startOfficialBreak(
                sport: .badminton,
                kind: .medical,
                durationSeconds: 0,
                afterAction: .none,
                title: NSLocalizedString("medical_break", value: "医疗中断", comment: ""),
                requiresPreference: false,
                countUp: true
            )
        case "toggleMatchTime":
            guard let session = matchClockSession else { break }
            // 菜单保持打开（keepDialogOpen）：就地切换 + toast 提示当前状态。
            session.isVisible.toggle()
            PreferencesManager.shared.setScoreboardMatchTimeVisible(session.isVisible, for: appGameType)
            showToast(NSLocalizedString(
                session.isVisible ? "scoreboard_match_time_shown_toast" : "scoreboard_match_time_hidden_toast",
                value: session.isVisible ? "已显示比赛时间" : "已隐藏比赛时间",
                comment: ""
            ))
        case "toggleReceiverIndicator":
            guard gameType == .pingpongDoubles else { break }
            var profile = appearance.styleProfileV2
            profile.receiverIndicatorHidden.toggle()
            preferences.setScoreboardStyleProfileV2(profile, for: ScoreboardStyleID(scoreCoreGameType: gameType))
            showToast(NSLocalizedString(
                profile.receiverIndicatorHidden ? "receiver_indicator_hidden_toast" : "receiver_indicator_shown_toast",
                value: profile.receiverIndicatorHidden ? "已隐藏接发人标记" : "已显示接发人标记",
                comment: ""
            ))
        case "resync":
            watchLinkService.requestScoreResync()
            showMenu = false
        case "endLink":
            if let id = watchSessionId {
                if let update = watchLinkService.latestRemoteSnapshot { applyLinkedUpdate(update) }
                detachedLinkedFinishedRecordID = store.state.finished ? watchLinkService.finishedRecordId : nil
                watchLinkService.leaveSession(id)
                watchSessionId = nil
                store.continueStandaloneFromLink()
            }
            showMenu = false
        default:
            break
        }
    }

    private var officialBreakSupported: Bool {
        [
            .badminton, .badmintonDoubles,
            .pingpong, .pingpongDoubles,
            .pickleball, .pickleballDoubles,
            .squash, .shuttlecock
        ].contains(gameType)
    }

    private func startOfficialBreak(
        sport: OfficialBreakSport,
        kind: OfficialBreakKind,
        durationSeconds: Int,
        afterAction: OfficialBreakAfterAction,
        source: OfficialBreakSource = .official,
        subjectName: String? = nil,
        title: String? = nil,
        requiresPreference: Bool = true,
        countUp: Bool = false
    ) {
        guard (!requiresPreference || preferences.officialBreaksEnabled),
              officialBreakSession.state == nil else { return }
        officialBreakSession.begin(
            sport: sport,
            kind: kind,
            durationSeconds: durationSeconds,
            source: source,
            afterAction: afterAction,
            subjectName: subjectName,
            title: title,
            nowMilliseconds: Int64(Date().timeIntervalSince1970 * 1_000),
            countUp: countUp
        )
        store.setScoreInputFrozen(true)
        if sendScoreboardIntent(.setOfficialBreakState(officialBreakSession.state)) {
            speakOfficialBreakCue(.start)
        }
    }

    private func completeOfficialBreak(_ action: OfficialBreakAfterAction) {
        // Scoring reducers emit completion after advancing the period/court;
        // consume the deferred action without applying the transition twice.
        _ = action
        officialBreakSession = OfficialBreakSession()
        store.setScoreInputFrozen(false)
        if terminalSetPresentation != nil {
            cancelTerminalSetPresentation()
            publishCurrentRallyState()
        }
        sendScoreboardIntent(.setOfficialBreakState(nil))
    }

    private func syncOfficialBreakFromState(_ remoteBreak: OfficialBreakState?) {
        guard officialBreakSupported else { return }
        guard let remoteBreak, remoteBreak.isRunning else {
            officialBreakSession = OfficialBreakSession()
            store.setScoreInputFrozen(false)
            return
        }
        if let current = officialBreakSession.state,
           current.kind == remoteBreak.kind,
           current.startedWallClockMilliseconds == remoteBreak.startedWallClockMilliseconds,
           current.durationSeconds == remoteBreak.durationSeconds,
           current.isRunning == remoteBreak.isRunning {
            return
        }
        var restored = OfficialBreakSession(state: remoteBreak)
        restored.reconcileAfterRestore(
            nowMilliseconds: Int64(Date().timeIntervalSince1970 * 1_000)
        )
        officialBreakSession = restored
        store.setScoreInputFrozen(restored.inputFrozen)
    }

    private func cancelOfficialBreak() {
        officialBreakSession = OfficialBreakSession()
        store.setScoreInputFrozen(false)
        sendScoreboardIntent(.setOfficialBreakState(nil))
        performUndo()
    }

    private func speakOfficialBreakCue(_ cue: OfficialBreakCue) {
        guard voiceAnnouncementEnabled,
              let breakState = officialBreakSession.state,
              OfficialBreakVoicePolicy.shouldSpeak(
                gameType: gameType,
                cue: cue,
                state: breakState,
                officialBreaksEnabled: preferences.officialBreaksEnabled
              ),
              let payload = OfficialBreakVoiceMapper.payload(
                gameType: gameType,
                cue: cue,
                state: breakState,
                leftName: store.state.leftName,
                rightName: store.state.rightName,
                leftScore: store.state.leftPoints,
                rightScore: store.state.rightPoints,
                servingSide: store.state.servingSide,
                serverName: store.state.doubles?.serverName,
                serverNumber: store.state.rules.useRallyScoring ? nil : store.state.doubles?.pickleballServerNumber,
                currentSet: store.state.currentSet
              ) else { return }
        ScoreVoiceAnnouncer.shared.speak(payload)
    }

    private var pingPongAdministrativeMenuItems: [ScoreboardMenuItem] {
        [
            ScoreboardMenuItem(
                title: NSLocalizedString("timeout", value: "暂停", comment: ""),
                action: "pingpongPause",
                group: .match,
                icon: "pause",
                sortOrder: 20
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("tool_red_yellow_card", value: "红黄牌", comment: ""),
                action: "pingpongCards",
                group: .match,
                iconAsset: AppCatalogIconAssets.tool("red_yellow_card"),
                sortOrder: 30
            )
        ]
    }

    private func pingPongTimeoutAvailable(side: MatchSide) -> Bool {
        !store.state.pingPongAdministrativeStatus(for: side).timeoutUsed
    }

    private func pingPongAdministrativeChoiceTitle(
        _ type: PingPongAdministrativeActionType,
        side: MatchSide
    ) -> String {
        let action: String = switch type {
        case .timeout: NSLocalizedString("timeout", value: "暂停", comment: "")
        case .medicalTimeout: NSLocalizedString("medical_timeout", value: "医疗暂停", comment: "")
        case .yellowCard: NSLocalizedString("yellow_card", value: "黄牌", comment: "")
        case .redCard: NSLocalizedString("red_card", value: "红牌", comment: "")
        case .forfeit: NSLocalizedString("confirm_forfeit", value: "确认判负", comment: "")
        }
        let name = side == .left ? store.state.leftName : store.state.rightName
        return "\(name) · \(action)"
    }

    private var pingPongAdministrativeMarkerOverlay: some View {
        GeometryReader { proxy in
            let keyPointVisible = KeyPointResolver.rally(state: store.state) != nil
            HStack(spacing: 34) {
                TableTennisAdministrativeCards(
                    status: pingPongMarkerStatus(forScreen: .left),
                    alignment: .trailing
                )
                TableTennisAdministrativeCards(
                    status: pingPongMarkerStatus(forScreen: .right),
                    alignment: .leading
                )
            }
            .frame(width: proxy.size.width, height: 24)
            .position(
                x: proxy.size.width / 2,
                y: ScoreboardServeGeometry.tableTennisCardsCenterY(
                    height: proxy.size.height,
                    keyPointVisible: keyPointVisible
                )
            )
        }
        .allowsHitTesting(false)
    }

    private func pingPongMarkerStatus(forScreen screenSide: MatchSide) -> TableTennisAdministrativeMarkerStatus {
        let logicalSide = TeamScreenLayout(sidesSwapped: store.state.sidesSwapped).engineSide(onScreen: screenSide)
        let status = store.state.pingPongAdministrativeStatus(for: logicalSide)
        return .init(
            timeoutUsed: status.timeoutUsed,
            hasYellowCard: status.hasYellowCard,
            redCardCount: status.redCardCount
        )
    }

    private func selectPingPongPenaltySide(_ side: MatchSide) {
        pingPongPenaltySelectedSide = side
        showPingPongCardsDialog = false
        if store.state.pingPongPenaltyStage(for: side) == .report {
            VibrationManager.shared.vibrateLight()
            DispatchQueue.main.async { showPingPongPenaltyConfirmation = true }
        } else {
            confirmPingPongPenalty()
        }
    }

    private var pingPongPenaltyConfirmationTitle: String {
        guard let side = pingPongPenaltySelectedSide else { return "" }
        let name = side == .left ? store.state.leftName : store.state.rightName
        return "\(name) · \(pingPongPenaltyActionDescription(for: side))"
    }

    private var pingPongPenaltyConfirmButtonTitle: String {
        guard let side = pingPongPenaltySelectedSide else {
            return NSLocalizedString("confirm", value: "确认", comment: "")
        }
        return store.state.pingPongPenaltyStage(for: side) == .report
            ? NSLocalizedString("confirm_forfeit", value: "确认判负", comment: "")
            : NSLocalizedString("confirm", value: "确认", comment: "")
    }

    private var pingPongPenaltyConfirmationRole: ButtonRole? {
        guard let side = pingPongPenaltySelectedSide,
              store.state.pingPongPenaltyStage(for: side) == .report else { return nil }
        return .destructive
    }

    private func pingPongPenaltyActionDescription(for side: MatchSide) -> String {
        switch store.state.pingPongPenaltyStage(for: side) {
        case .yellow:
            return NSLocalizedString("yellow_card", value: "黄牌", comment: "")
        case .firstRed:
            return NSLocalizedString("first_red_penalty", value: "黄红牌，对手 +1", comment: "")
        case .secondRed:
            return NSLocalizedString("second_red_penalty", value: "第二张红牌，对手 +2", comment: "")
        case .report:
            return NSLocalizedString("report_referee_forfeit", value: "报告裁判并确认判负", comment: "")
        }
    }

    private func confirmPingPongPenalty() {
        guard let side = pingPongPenaltySelectedSide else { return }
        let stage = store.state.pingPongPenaltyStage(for: side)
        pingPongPenaltySelectedSide = nil
        if let actionType = stage.administrativeActionType {
            VibrationManager.shared.vibrateMedium()
            dispatch(.pingPongAdministrativeAction(type: actionType, side: side))
        } else {
            VibrationManager.shared.vibrateHeavy()
            dispatch(.pingPongForfeit(side: side))
        }
    }

    // MARK: - 羽毛球判罚（红黄牌/取消资格）+ 医疗中断

    private var isBadmintonGame: Bool {
        [.badminton, .badmintonDoubles].contains(gameType)
    }

    private var badmintonAdministrativeMenuItems: [ScoreboardMenuItem] {
        [
            ScoreboardMenuItem(
                title: NSLocalizedString("medical_break", value: "医疗中断", comment: ""),
                action: "bd_medical",
                group: .match,
                icon: "plus",
                sortOrder: 25
            ),
            ScoreboardMenuItem(
                title: NSLocalizedString("tool_red_yellow_card", value: "红黄牌", comment: ""),
                action: "bd_cards",
                group: .match,
                iconAsset: AppCatalogIconAssets.tool("red_yellow_card"),
                sortOrder: 30
            )
        ]
    }

    /// 中央小卡标记：黄牌累计张数 + 红牌 + 取消资格（黑卡），对齐安卓 resolveBadmintonMarkerStates。
    private var badmintonMisconductMarkerOverlay: some View {
        GeometryReader { proxy in
            let keyPointVisible = KeyPointResolver.rally(state: store.state) != nil
            HStack(spacing: 34) {
                BadmintonMisconductCards(
                    status: badmintonMarkerStatus(forScreen: .left),
                    alignment: .trailing
                )
                BadmintonMisconductCards(
                    status: badmintonMarkerStatus(forScreen: .right),
                    alignment: .leading
                )
            }
            .frame(width: proxy.size.width, height: 24)
            .position(
                x: proxy.size.width / 2,
                y: ScoreboardServeGeometry.tableTennisCardsCenterY(
                    height: proxy.size.height,
                    keyPointVisible: keyPointVisible
                )
            )
        }
        .allowsHitTesting(false)
    }

    private func badmintonMarkerStatus(forScreen screenSide: MatchSide) -> BadmintonMisconductMarkerStatus {
        let logicalSide = TeamScreenLayout(sidesSwapped: store.state.sidesSwapped).engineSide(onScreen: screenSide)
        let status = store.state.badmintonMisconductStatus(for: logicalSide)
        return .init(
            yellowCount: status.yellowCount,
            redCount: status.redCount,
            disqualified: status.disqualified
        )
    }

    private func badmintonMisconductToastLabel(for kind: BadmintonMisconductKind) -> String {
        switch kind {
        case .yellow: NSLocalizedString("badminton_card_yellow", value: "黄牌", comment: "")
        case .red: NSLocalizedString("badminton_card_red", value: "红牌", comment: "")
        case .disqualify: NSLocalizedString("badminton_card_disqualify", value: "取消资格", comment: "")
        }
    }

    private func closeBadmintonMisconduct() {
        showBadmintonMisconductDialog = false
        badmintonMisconductSide = nil
        badmintonMisconductKind = nil
        showBadmintonDisqualifyConfirmation = false
    }

    /// 确认判罚：取消资格需二次确认，其余直接落牌。
    private func confirmBadmintonMisconduct() {
        guard let side = badmintonMisconductSide, let kind = badmintonMisconductKind else { return }
        if kind == .disqualify {
            VibrationManager.shared.vibrateLight()
            showBadmintonDisqualifyConfirmation = true
            return
        }
        VibrationManager.shared.vibrateMedium()
        dispatch(.badmintonMisconduct(side: side, kind: kind))
        closeBadmintonMisconduct()
    }

    private func confirmBadmintonDisqualify() {
        guard let side = badmintonMisconductSide else { return }
        showBadmintonDisqualifyConfirmation = false
        VibrationManager.shared.vibrateHeavy()
        dispatch(.badmintonMisconduct(side: side, kind: .disqualify))
        closeBadmintonMisconduct()
    }

    private var badmintonDisqualifyConfirmName: String? {
        guard let side = badmintonMisconductSide else { return nil }
        return side == .left ? store.state.leftName : store.state.rightName
    }

    private var badmintonDisqualifyConfirmTitle: String {
        badmintonDisqualifyConfirmName ?? ""
    }

    private var badmintonDisqualifyConfirmMessage: String {
        String(
            format: NSLocalizedString(
                "tt_forfeit_confirm_message",
                value: "确认判 %@ 负？对方将直接赢得整场比赛。",
                comment: ""
            ),
            badmintonDisqualifyConfirmName ?? ""
        )
    }

    /// 羽毛球判罚弹窗：对齐安卓 BadmintonMisconductDialog 横屏三列布局
    /// （选手列 → 判罚列 → 预览+确认列），先选选手再出牌。
    private var badmintonMisconductDialogOverlay: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
                .onTapGesture { closeBadmintonMisconduct() }
            VStack(spacing: 16) {
                Text(NSLocalizedString("tool_red_yellow_card", value: "红黄牌", comment: ""))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
                HStack(alignment: .top, spacing: 24) {
                    // 选手列：先选选手，再出牌。
                    VStack(spacing: 10) {
                        badmintonSideButton(.left)
                        badmintonSideButton(.right)
                    }
                    // 判罚列：未选选手时只显示提示。
                    VStack(spacing: 10) {
                        if badmintonMisconductSide != nil {
                            badmintonKindChip(.yellow)
                            badmintonKindChip(.red)
                            badmintonKindChip(.disqualify)
                        } else {
                            Text(NSLocalizedString("tt_select_side_hint", value: "请先选择选手", comment: ""))
                                .font(.system(size: 14))
                                .foregroundColor(.white.opacity(0.7))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                    }
                    .frame(width: 152)
                    // 预览 + 确认列。
                    VStack(spacing: 10) {
                        badmintonPreviewCard
                        Text(badmintonActionTitle)
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.85))
                            .multilineTextAlignment(.center)
                        Button {
                            confirmBadmintonMisconduct()
                        } label: {
                            Text(badmintonConfirmButtonTitle)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.black)
                                .frame(width: 148, height: 40)
                                .background(Color.white, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .opacity(badmintonMisconductSide != nil && badmintonMisconductKind != nil ? 1 : 0.4)
                        .disabled(badmintonMisconductSide == nil || badmintonMisconductKind == nil)
                        Button {
                            closeBadmintonMisconduct()
                        } label: {
                            Text(NSLocalizedString("cancel", comment: ""))
                                .font(.system(size: 14))
                                .foregroundColor(.white)
                                .frame(width: 148, height: 36)
                                .background(Color.white.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .background(
                Color(red: 0x0C / 255, green: 0x0C / 255, blue: 0x0E / 255).opacity(0.92),
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
            .padding(.horizontal, 40)
        }
        .zIndex(90)
    }

    private func badmintonSideButton(_ side: MatchSide) -> some View {
        let name = side == .left ? store.state.leftName : store.state.rightName
        let selected = badmintonMisconductSide == side
        return Button {
            VibrationManager.shared.vibrateSelection()
            badmintonMisconductSide = side
            badmintonMisconductKind = nil
        } label: {
            Text(name)
                .font(.system(size: 15, weight: selected ? .semibold : .regular))
                .foregroundColor(selected ? .black : .white)
                .lineLimit(1)
                .frame(width: 132, height: 42)
                .background(
                    selected ? Color.white : Color.white.opacity(0.14),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
        }
        .buttonStyle(.plain)
    }

    private func badmintonKindChip(_ kind: BadmintonMisconductKind) -> some View {
        let selected = badmintonMisconductKind == kind
        return Button {
            VibrationManager.shared.vibrateSelection()
            badmintonMisconductKind = kind
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(badmintonPenaltyColor(kind))
                    .frame(width: 14, height: 14)
                Text(badmintonMisconductToastLabel(for: kind))
                    .font(.system(size: 14, weight: selected ? .semibold : .regular))
                    .foregroundColor(.white)
            }
            .frame(width: 132, height: 40)
            .background(
                Color.white.opacity(selected ? 0.28 : 0.14),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }

    private func badmintonPenaltyColor(_ kind: BadmintonMisconductKind) -> Color {
        // 对齐安卓 badmintonPenaltyColor：黄 0xFFF3C94F / 红 0xFFEB575D / 取消资格 0xFF1C1C1E。
        switch kind {
        case .yellow: Color(red: 0xF3 / 255, green: 0xC9 / 255, blue: 0x4F / 255)
        case .red: Color(red: 0xEB / 255, green: 0x57 / 255, blue: 0x5D / 255)
        case .disqualify: Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)
        }
    }

    private var badmintonPreviewCard: some View {
        ZStack {
            if let kind = badmintonMisconductKind {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(badmintonPenaltyColor(kind))
            } else {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.08))
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(.black.opacity(0.22), lineWidth: 0.75)
        }
        .frame(width: 62, height: 94)
    }

    private var badmintonActionTitle: String {
        switch badmintonMisconductKind {
        case .yellow:
            NSLocalizedString("tt_action_yellow", value: "出示黄牌", comment: "")
        case .red:
            NSLocalizedString("badminton_action_red", value: "出示红牌", comment: "")
                + " · " + NSLocalizedString("tt_penalty_opponent_plus_one", value: "对手 +1 分", comment: "")
        case .disqualify:
            NSLocalizedString("badminton_action_disqualify", value: "取消比赛资格", comment: "")
        case nil:
            NSLocalizedString("bd_select_kind_hint", value: "请选择判罚", comment: "")
        }
    }

    private var badmintonConfirmButtonTitle: String {
        if badmintonMisconductSide == nil {
            return NSLocalizedString("tt_select_side_hint", value: "请先选择选手", comment: "")
        }
        if badmintonMisconductKind == nil {
            return NSLocalizedString("bd_select_kind_hint", value: "请选择判罚", comment: "")
        }
        return NSLocalizedString("confirm", value: "确认", comment: "")
    }

    // MARK: - Multipliers / chrome state

    private var scoreMultiplier: CGFloat {
        CGFloat(typographyPreference.scoreMultiplier)
    }

    private var nameMultiplier: CGFloat {
        CGFloat(typographyPreference.nameMultiplier)
    }

    private var secondaryMultiplier: CGFloat {
        CGFloat(typographyPreference.secondaryMultiplier)
    }

    private var typographyPreference: ScoreboardTypographyPreference {
        typographySession.effectivePreference
    }

    private var usesThreeDigitMainScoreCompaction: Bool {
        switch gameType {
        case .pingpong, .pingpongDoubles,
             .badminton, .badmintonDoubles,
             .pickleball, .pickleballDoubles,
             .volleyball, .beachVolleyball, .airVolleyball,
             .foosball, .foosballDoubles:
            true
        default:
            false
        }
    }

    private func resolvedTypography(
        name: String,
        score: String,
        secondary: String,
        size: CGSize,
        scoreBaseScale: CGFloat = 1,
        secondaryBaseScale: CGFloat = 1,
        reservedHeight: CGFloat = 0,
        secondaryIsInline: Bool = false,
        referenceHeight: CGFloat? = nil
    ) -> ScoreboardTypographyResult {
        let contentScale = usesThreeDigitMainScoreCompaction
            ? ScoreboardLayoutMetrics.threeDigitMainScoreScale(scoreText: score)
            : 1
        return ScoreboardTypographyResolver.resolve(
            ScoreboardTypographyLayoutContext(
                profile: .rally,
                containerSize: size,
                nameText: name,
                scoreText: score,
                secondaryText: secondary,
                preference: typographyPreference,
                horizontalPadding: 16,
                reservedHeight: reservedHeight,
                scoreBaseScale: scoreBaseScale * contentScale,
                secondaryBaseScale: secondaryBaseScale,
                secondaryIsInline: secondaryIsInline,
                referenceHeight: referenceHeight,
                isLargeScreen: Theme.usesPadLayout
            )
        )
    }

    private var isStyleEditing: Bool { styleEditorEntry.isEditing }

    private var shouldShowChrome: Bool {
        !openingCourtLocked
            && !isStyleEditing
            && (!appearance.immersiveMode || chromeVisible || isEditMode || showDisplaySettings || showMenu)
    }

    private func revealImmersiveChrome() {
        chromeVisible = true
        immersiveGeneration += 1
        guard appearance.immersiveMode, !isEditMode, !showDisplaySettings, !showMenu,
              !showPingPongPauseDialog, !showPingPongCardsDialog, !showPingPongPenaltyConfirmation,
              !isStyleEditing else { return }
        let hideDelay: TimeInterval
        if let exitConfirmDeadline, Date() <= exitConfirmDeadline {
            hideDelay = max(exitConfirmDeadline.timeIntervalSinceNow, 0) + 0.05
        } else {
            hideDelay = 1.5
        }
        let generation = immersiveGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + hideDelay) {
            guard generation == immersiveGeneration,
                  appearance.immersiveMode,
                  !isEditMode,
                  !showDisplaySettings,
                  !showMenu,
                  !isStyleEditing else { return }
            if let exitConfirmDeadline, Date() <= exitConfirmDeadline { return }
            chromeVisible = false
        }
    }

    private func updateImmersiveForBlocking() {
        if showMenu || showDisplaySettings || showPingPongPauseDialog || showPingPongCardsDialog ||
            showPingPongPenaltyConfirmation || isEditMode || isStyleEditing || !appearance.immersiveMode {
            immersiveGeneration += 1
            chromeVisible = true
        } else {
            revealImmersiveChrome()
        }
    }

    private var appGameType: GameType {
        switch gameType {
        case .pingpong, .pingpongDoubles: .pingpong
        case .badminton, .badmintonDoubles: .badminton
        case .tennis, .tennisDoubles: .tennis
        case .pickleball, .pickleballDoubles: .pickleball
        case .volleyball: .volleyball
        case .airVolleyball: .airVolleyball
        case .beachVolleyball: .beachVolleyball
        case .foosball, .foosballDoubles: .foosball
        case .shuttlecock: .shuttlecock
        case .squash: .squash
        default: .simpleScore
        }
    }

    private func registerScoreboardSync() {
        LocalScoreboardSyncCoordinator.shared.registerHost(
            snapshot: {
                let leftSide = logicalSide(forScreen: .left)
                let rightSide = logicalSide(forScreen: .right)
                var compact = LocalScoreboardDisplayState(
                    gameID: store.gameType.rawValue,
                    title: photoTitle,
                    leftName: leftSide == .left ? store.state.leftName : store.state.rightName,
                    rightName: rightSide == .left ? store.state.leftName : store.state.rightName,
                    leftScore: "\(leftSide == .left ? store.state.leftPoints : store.state.rightPoints)",
                    rightScore: "\(rightSide == .left ? store.state.leftPoints : store.state.rightPoints)",
                    leftDetail: String.localizedStringWithFormat(NSLocalizedString("sync_sets_format", value: "%d 局", comment: ""), leftSide == .left ? store.state.leftSets : store.state.rightSets),
                    rightDetail: String.localizedStringWithFormat(NSLocalizedString("sync_sets_format", value: "%d 局", comment: ""), rightSide == .left ? store.state.leftSets : store.state.rightSets),
                    themeID: appearance.theme.rawValue,
                    fontID: typographyPreference.font.rawValue,
                    scoreMultiplier: typographyPreference.scoreMultiplier,
                    nameMultiplier: typographyPreference.nameMultiplier,
                    secondaryMultiplier: typographyPreference.secondaryMultiplier,
                    finished: store.state.finished,
                    keyPoint: LocalScoreboardKeyPoint.syncValue(
                        LocalScoreboardKeyPoint(
                            status: KeyPointResolver.rally(state: store.state),
                            sidesSwapped: store.state.sidesSwapped
                        ),
                        finished: store.state.finished,
                        isEditing: isEditMode
                    ),
                    revision: 0,
                    leftSets: leftSide == .left ? store.state.leftSets : store.state.rightSets,
                    rightSets: rightSide == .left ? store.state.leftSets : store.state.rightSets
                )
                let teamCourtNames = RallyDisplayProjectionResolver.teamCourtRoster(
                    gameType: gameType,
                    state: store.state
                )
                let layout: ScoreboardDisplayLayoutKind = teamCourtNames != nil
                    ? .teamCourt
                    : (isDoubles ? .doublesCourt : .twoSide)
                var displayPlayers: [ScoreboardDisplayPlayer]?
                if layout == .doublesCourt, let doubles = store.state.doubles {
                    let leftNames = doublesCornerNames(screenSide: .left)
                    let rightNames = doublesCornerNames(screenSide: .right)
                    let servingIsLeft = store.state.servingSide == leftSide
                    let serverIsTop = doublesServerIsTopRow(doubles)
                    // 乒乓球双打：order 与逻辑槽位一致（0/2=team_0，1/3=team_1），
                    // 鸿蒙/安卓投屏端按 players.order == receiverSlotIndex 定位接发人；
                    // 其余项目保持既有视觉顺序，避免影响发球/换边表现。
                    let leftSlots = doublesDisplaySlots(screenSide: .left)
                    let rightSlots = doublesDisplaySlots(screenSide: .right)
                    let topLeftOrder = gameType == .pingpongDoubles ? leftSlots.top : 0
                    let topRightOrder = gameType == .pingpongDoubles ? rightSlots.top : 1
                    let bottomLeftOrder = gameType == .pingpongDoubles ? leftSlots.bottom : 2
                    let bottomRightOrder = gameType == .pingpongDoubles ? rightSlots.bottom : 3
                    displayPlayers = [
                        .init(id: "left_top", name: leftNames.0, teamID: "team_0", slot: "top", order: topLeftOrder, isServer: servingIsLeft && serverIsTop),
                        .init(id: "right_top", name: rightNames.0, teamID: "team_1", slot: "top", order: topRightOrder, isServer: !servingIsLeft && serverIsTop),
                        .init(id: "left_bottom", name: leftNames.1, teamID: "team_0", slot: "bottom", order: bottomLeftOrder, isServer: servingIsLeft && !serverIsTop),
                        .init(id: "right_bottom", name: rightNames.1, teamID: "team_1", slot: "bottom", order: bottomRightOrder, isServer: !servingIsLeft && !serverIsTop)
                    ]
                }
                var sportState: [String: ScoreboardDisplayValue] = [
                    "team0ScreenSide": .string(store.state.sidesSwapped ? "right" : "left"),
                    "servingSide": .string(store.state.servingSide == leftSide ? "left" : "right"),
                    "servingTeam": .string(store.state.servingSide == .left ? "team_0" : "team_1"),
                    "resultScoreLevel": .string(store.state.rules.maxSets == 1 ? "score" : "sets")
                ]
                if gameType == .pingpongDoubles, let doubles = store.state.doubles {
                    sportState["receiverSlotIndex"] = .integer(doubles.receiverSlotIndex)
                }
                if [.pingpong, .pingpongDoubles].contains(gameType) {
                    let team0Status = store.state.pingPongAdministrativeStatus(for: .left)
                    let team1Status = store.state.pingPongAdministrativeStatus(for: .right)
                    sportState.merge([
                        "tableTennisTeam0TimeoutUsed": .boolean(team0Status.timeoutUsed),
                        "tableTennisTeam0Yellow": .boolean(team0Status.hasYellowCard),
                        "tableTennisTeam0RedCount": .integer(team0Status.redCardCount),
                        "tableTennisTeam1TimeoutUsed": .boolean(team1Status.timeoutUsed),
                        "tableTennisTeam1Yellow": .boolean(team1Status.hasYellowCard),
                        "tableTennisTeam1RedCount": .integer(team1Status.redCardCount)
                    ]) { _, new in new }
                }
                if isBadmintonGame {
                    // 对齐安卓 BadmintonDisplayKeys：逻辑队 0=红/1=蓝，键名逐字一致。
                    let team0Misconduct = store.state.badmintonMisconductStatus(for: .left)
                    let team1Misconduct = store.state.badmintonMisconductStatus(for: .right)
                    sportState.merge([
                        "badmintonTeam0YellowCount": .integer(team0Misconduct.yellowCount),
                        "badmintonTeam0RedCount": .integer(team0Misconduct.redCount),
                        "badmintonTeam0Disqualified": .boolean(team0Misconduct.disqualified),
                        "badmintonTeam1YellowCount": .integer(team1Misconduct.yellowCount),
                        "badmintonTeam1RedCount": .integer(team1Misconduct.redCount),
                        "badmintonTeam1Disqualified": .boolean(team1Misconduct.disqualified)
                    ]) { _, new in new }
                }
                if let teamCourtNames {
                    sportState["competitionFormat"] = .string("team")
                    sportState["teamCourtPlayers"] = .strings(teamCourtNames)
                }
                compact.externalState = ScoreboardDisplayState.enriched(
                    compact: compact,
                    layoutKind: layout,
                    players: displayPlayers,
                    sportState: sportState,
                    rest: officialBreakSession.state.map(ScoreboardDisplayRest.init)
                )
                if store.state.finished,
                   store.state.pingPongForfeitSide != nil,
                   let winnerSide = RallyFinishedScorePresentation.winnerSide(for: store.state),
                   var result = compact.externalState?.result {
                    result.winnerID = winnerSide == .left ? "team_0" : "team_1"
                    compact.externalState?.result = result
                }
                compact.externalState?.appearance = .init(
                    snapshot: appearance,
                    fontCode: typographyPreference.font.rawValue
                )
                compact.externalState?.appearance.fontSizeMultipliers = typographyPreference.resolvedElementMultipliers
                return compact
            },
            handleIntent: { intent in
                guard LocalScoreboardMutationPolicy.allowsMutation(
                    isEditing: isEditMode,
                    finished: store.state.finished,
                    scoringLocked: scoringLocked
                ) else { return }
                switch intent {
                case .addLeft: dispatch(.pointWon(logicalSide(forScreen: .left)))
                case .addRight: dispatch(.pointWon(logicalSide(forScreen: .right)))
                case .subtractLeft:
                    guard let side = rallyLocalSubtractSide(
                        onScreen: .left,
                        state: store.state,
                        presentedSidesSwapped: terminalSetPresentation?.sidesSwapped
                    ) else { return }
                    dispatch(.adjustPoints(side: side, delta: -1))
                case .subtractRight:
                    guard let side = rallyLocalSubtractSide(
                        onScreen: .right,
                        state: store.state,
                        presentedSidesSwapped: terminalSetPresentation?.sidesSwapped
                    ) else { return }
                    dispatch(.adjustPoints(side: side, delta: -1))
                case .undo:
                    performUndo()
                case .exchangeSides: dispatch(.exchangeSides)
                case .requestSnapshot: break
                }
            }
        )
    }

    private func logicalSide(forScreen side: MatchSide) -> MatchSide {
        TeamScreenLayout(
            sidesSwapped: terminalSetPresentation?.sidesSwapped ?? store.state.sidesSwapped
        ).engineSide(onScreen: side)
    }

    private func requestBack() {
        if isCoScoringBoard {
            onNavigationBack?()
            return
        }
        let now = Date()
        if exitConfirmDeadline.map({ now <= $0 }) != true {
            exitConfirmDeadline = now.addingTimeInterval(2)
            showToast(NSLocalizedString("press_again_to_exit", value: "再按一次退出", comment: ""))
            VibrationManager.shared.vibrateHeavy()
            revealImmersiveChrome()
            return
        }
        back()
    }

    private func back() {
        cancelTerminalSetPresentation()
        store.flush {
            if let id = watchSessionId {
                watchLinkService.leaveSessionIfMatchFinished(id)
            }
            performScoreboardExit(
                onNavigationBack: onNavigationBack,
                dismiss: dismiss
            )
        }
    }

    private func finishMatch(early: Bool = false) {
        if early {
            store.requestEarlyFinish()
        } else {
            store.clearEarlyFinishRequest()
        }
        dispatch(.finish)
    }

    // MARK: - 统一结束比赛弹窗

    private var matchEndLinkedLocked: Bool {
        store.collaborativeMode || watchSessionId != nil || linkScoringLocked
    }

    private var matchEndKind: MatchEndKind {
        matchEndLinkedLocked ? .referee : MatchEndSession.kind(for: appGameType)
    }

    private var matchEndHasProgress: Bool {
        store.hasMatchProgress
    }

    /// 目标制带局分项目（羽毛球/乒乓球/匹克球/排球等）的当前局分，按屏幕左–右顺序传入，换边后随之适配。
    private var matchEndScreenSetScores: (left: Int, right: Int)? {
        guard matchEndKind == .target, store.state.rules.maxSets > 0 else { return nil }
        let leftSide = logicalSide(forScreen: .left)
        return (displayedSets(for: leftSide), displayedSets(for: leftSide.opposite))
    }

    private func handleMatchEndChoice(_ choice: MatchEndChoice) {
        switch choice {
        case .save:
            finishMatch(early: !matchEndLinkedLocked)
        case .pause:
            pauseMatchAndExit()
        case .discard:
            discardMatchAndExit()
        case .saveCompleted:
            break
        }
    }

    /// 保存进度并退出：先等待本板最新快照落盘并隐藏首页入口，再退出页面。
    private func pauseMatchAndExit() {
        showMenu = false
        store.persistSnapshot { success in
            guard success else { return }
            Task { @MainActor in
                do {
                    try await MatchEndSession.pause(sessionID: store.sessionId)
                    suppressExitSnapshot = true
                    if let id = watchSessionId {
                        watchLinkService.leaveSessionIfMatchFinished(id)
                    }
                    performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
                } catch {
                    showToast(UserFacingError.message(for: error))
                }
            }
        }
    }

    /// 结束并丢弃：停止快照写回并清除草稿，不生成正式记录。
    private func discardMatchAndExit() {
        showMenu = false
        suppressExitSnapshot = true
        Task { @MainActor in
            await store.prepareForDiscard()
            do {
                try await MatchEndSession.discard(sessionID: store.sessionId)
            } catch {
                suppressExitSnapshot = false
                store.cancelDiscardPreparation()
                showToast(UserFacingError.message(for: error))
                return
            }
            if let id = watchSessionId {
                watchLinkService.leaveSessionIfMatchFinished(id)
            }
            performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss)
        }
    }

    private func adjustPointsInEdit(side: MatchSide, delta: Int) {
        let current = side == .left ? store.state.leftPoints : store.state.rightPoints
        let opponent = side == .left ? store.state.rightPoints : store.state.leftPoints
        guard store.state.rules.allowsPointAdjustment(
            currentScore: current,
            opponentScore: opponent,
            setNumber: store.state.currentSet,
            delta: delta
        ) else {
            showToast(NSLocalizedString("scoreboard_main_score_overflow", value: "大分超限", comment: ""))
            return
        }
        dispatch(.adjustPoints(side: side, delta: delta))
    }

    private func adjustSetsInEdit(side: MatchSide, delta: Int) {
        let left = store.state.leftSets + (side == .left ? delta : 0)
        let right = store.state.rightSets + (side == .right ? delta : 0)
        guard store.state.rules.matchCompletionMode.allowsSetScore(
            maxSets: store.state.rules.maxSets,
            leftSets: left,
            rightSets: right
        ) else {
            showToast(NSLocalizedString("scoreboard_set_score_overflow", value: "局分超限", comment: ""))
            return
        }
        dispatch(.adjustSets(side: side, delta: delta))
    }

    private func dispatch(
        _ intent: RallyMatchIntent,
        onApplied: (() -> Void)? = nil
    ) {
        guard !openingCourtLocked else { return }
        guard !scoringLocked else { return }
        switch intent {
        case .pointWon:
            cancelPendingOpeningAnnouncement()
        case .adjustPoints, .adjustSets, .exchangeSides, .reset:
            cancelPendingOpeningAnnouncement()
            ScoreVoiceAnnouncer.shared.cancelPendingScore()
        default:
            break
        }
        sendScoreboardIntent(intent, onTransition: { before, after, events in
            handleVoiceAnnouncement(before: before, after: after, events: events)
            handleEvents(events, before: before, after: after)
            onApplied?()
        })
    }

    @discardableResult
    private func sendScoreboardIntent(
        _ intent: RallyMatchIntent,
        onTransition: ((RallyMatchState, RallyMatchState, [RallyMatchEvent]) -> Void)? = nil
    ) -> Bool {
        guard let watchSessionId else {
            store.send(intent, onTransition: { before, after, events in
                onTransition?(before, after, events)
            })
            return true
        }
        let linkedIntent: LinkedScoreboardIntent = switch intent {
        case .finish: .finish
        default: .rally(intent)
        }
        do {
            let checkpoint = try watchLinkService.prepareIntentMatch()
            guard checkpoint.handle.sessionId == watchSessionId,
                  case .rally(let before) = checkpoint.state.current else { return false }
            let result = try watchLinkService.submitLocalIntent(linkedIntent, sessionId: watchSessionId)
            guard result.outcome == .accepted,
                  let update = watchLinkService.latestRemoteSnapshot,
                  update.sessionId == watchSessionId,
                  update.matchGeneration == result.op.handle.matchGeneration,
                  update.revision == result.committedRevision,
                  let after = update.snapshot.rallyState else {
                if case .setOfficialBreakState = intent { syncOfficialBreakFromState(before.officialBreakState) }
                return false
            }
            prepareLinkedMatchStore(for: update, state: after)
            guard store.applyLinkedProjection(
                after,
                detailedActions: update.detailedActions,
                revision: update.revision,
                matchGeneration: update.matchGeneration
            ) else { return false }
            // The sequencer owns the state. Replay just the transition effects needed by this view.
            let transition = RallyMatchReducer().reduce(state: before, intent: intent, at: result.effectiveEpochMilliseconds)
            onTransition?(before, after, transition.events)
            return true
        } catch {
            if case .setOfficialBreakState = intent { syncOfficialBreakFromState(store.state.officialBreakState) }
            showLinkedScoreSubmissionFailure()
            return false
        }
    }

    private func applyLinkedUpdate(_ update: PhoneWatchLinkService.LinkedSnapshotUpdate, startsNewMatch: Bool = false) {
        guard update.sessionId == watchSessionId, let state = update.snapshot.rallyState else { return }
        prepareLinkedMatchStore(for: update, state: state, startsNewMatch: startsNewMatch)
        let shouldUpdatePresentation = store.linkedMatchGeneration == nil || store.state != state
        guard store.applyLinkedProjection(
            state,
            detailedActions: update.detailedActions,
            revision: update.revision,
            matchGeneration: update.matchGeneration
        ), shouldUpdatePresentation else { return }
        cancelTerminalSetPresentation()
        showGameOverDialog = state.finished
        syncOfficialBreakFromState(state.finished ? nil : state.officialBreakState)
    }

    private func prepareLinkedMatchStore(
        for update: PhoneWatchLinkService.LinkedSnapshotUpdate,
        state: RallyMatchState,
        startsNewMatch: Bool = false
    ) {
        if let generation = store.linkedMatchGeneration {
            guard update.matchGeneration > generation else { return }
        } else if !startsNewMatch {
            return
        }
        let freshStore = store.makeFreshMatchStore(initialState: state)
        freshStore.isManagedByLink = true
        installFreshMatchStore(freshStore)
    }

    private func showLinkedScoreSubmissionFailure() {
        showToast(NSLocalizedString(
            "scoreboard_save_failed",
            value: "保存失败，请稍后重试",
            comment: "Scoreboard persistence failed"
        ))
    }

    private func handleEvents(
        _ events: [RallyMatchEvent],
        before: RallyMatchState,
        after: RallyMatchState
    ) {
        var setToast: String?
        var sideToast: String?
        var matchFinished = false
        var terminalScore: (left: Int, right: Int)?

        for event in events {
            switch event {
            case .setCompleted(let winner, let setNumber, let leftPoints, let rightPoints, _, _):
                terminalScore = (leftPoints, rightPoints)
                let winnerName = winner == .left ? after.leftName : after.rightName
                setToast = String(
                    format: NSLocalizedString("set_ended_winner", value: "第%d局结束，%@获胜，比分 %d-%d", comment: ""),
                    setNumber,
                    winnerName,
                    leftPoints,
                    rightPoints
                )
            case .sidesExchanged:
                sideToast = NSLocalizedString("change_sides", value: "换边", comment: "")
            case .sidesExchangeReminder:
                sideToast = NSLocalizedString("please_change_sides_manually", value: "请手动换边", comment: "")
            case .matchFinished:
                matchFinished = true
            case .pointScored, .pointsAdjusted, .sideOut, .pickleballSecondServer:
                break
            case .pingPongAdministrativeAction(let action):
                let label: String
                switch action.type {
                case .timeout: label = NSLocalizedString("timeout", value: "暂停", comment: "")
                case .medicalTimeout: label = NSLocalizedString("medical_timeout", value: "医疗暂停", comment: "")
                case .yellowCard: label = NSLocalizedString("yellow_card", value: "黄牌", comment: "")
                case .redCard: label = NSLocalizedString("red_card", value: "红牌", comment: "")
                case .forfeit: label = NSLocalizedString("confirm_forfeit", value: "确认判负", comment: "")
                }
                sideToast = label
                if action.type == .timeout || action.type == .medicalTimeout {
                    let subjectName = action.side == .left ? store.state.leftName : store.state.rightName
                    startOfficialBreak(
                        sport: .pingpong,
                        kind: action.type == .timeout ? .timeout : .medical,
                        durationSeconds: action.type == .timeout ? 60 : 600,
                        afterAction: .none,
                        source: .administrative,
                        subjectName: subjectName,
                        title: pingPongAdministrativeChoiceTitle(action.type, side: action.side),
                        requiresPreference: false
                    )
                }
            case .badmintonMisconduct(let action):
                // 对齐安卓：判罚出示后以卡种作即时提示（取消资格随后走判负完赛弹窗）。
                sideToast = badmintonMisconductToastLabel(for: action.kind)
            case .officialBreakChanged:
                break
            case .matchReset:
                didSpeakOpeningAnnouncement = false
                speakOpeningAnnouncementIfNeeded()
            }
        }

        if preferences.officialBreaksEnabled, officialBreakSession.state == nil {
            let completedSet = events.contains { event in
                if case .setCompleted = event { return true }
                return false
            }
            if completedSet, !matchFinished {
                switch gameType {
                case .badminton, .badmintonDoubles:
                    startOfficialBreak(sport: .badminton, kind: .gameBreak, durationSeconds: 120, afterAction: .advanceAndExchange)
                case .pingpong, .pingpongDoubles:
                    startOfficialBreak(sport: .pingpong, kind: .gameBreak, durationSeconds: 60, afterAction: .advanceAndExchange)
                case .pickleball, .pickleballDoubles:
                    startOfficialBreak(sport: .pickleball, kind: .gameBreak, durationSeconds: 120, afterAction: .advanceAndExchange)
                case .squash:
                    startOfficialBreak(sport: .squash, kind: .gameBreak, durationSeconds: 90, afterAction: .advancePeriod)
                case .shuttlecock:
                    startOfficialBreak(sport: .shuttlecock, kind: .gameBreak, durationSeconds: 60, afterAction: .advanceAndExchange)
                default: break
                }
            } else if events.contains(where: { event in
                if case .pointScored = event { return true }
                return false
            }) {
                let midpoint = max(1, (after.rules.target(for: after.currentSet) + 1) / 2)
                let reachedMidpoint = max(after.leftPoints, after.rightPoints) == midpoint
                    && max(before.leftPoints, before.rightPoints) < midpoint
                if reachedMidpoint, [.badminton, .badmintonDoubles].contains(gameType) {
                    let action: OfficialBreakAfterAction = after.currentSet == after.rules.maxSets
                        ? .exchangeSides
                        : .none
                    startOfficialBreak(sport: .badminton, kind: .midGame, durationSeconds: 60, afterAction: action)
                } else if reachedMidpoint,
                          [.pickleball, .pickleballDoubles].contains(gameType),
                          after.currentSet == after.rules.maxSets {
                    startOfficialBreak(sport: .pickleball, kind: .midGame, durationSeconds: 60, afterAction: .exchangeSides)
                }
            }
        }

        if let terminalScore {
            beginTerminalSetPresentation(
                score: terminalScore,
                previousState: before,
                setToast: setToast,
                sideToast: sideToast,
                matchFinished: matchFinished
            )
        } else if let sideToast {
            showToast(sideToast)
            if matchFinished {
                showGameOverDialog = true
            }
        } else if matchFinished {
            showGameOverDialog = true
        }
    }

    private func beginTerminalSetPresentation(
        score: (left: Int, right: Int),
        previousState: RallyMatchState,
        setToast: String?,
        sideToast: String?,
        matchFinished: Bool
    ) {
        let presentation = RallyTerminalSetPresentation(
            leftPoints: score.left,
            rightPoints: score.right,
            leftSets: previousState.leftSets,
            rightSets: previousState.rightSets,
            sidesSwapped: previousState.sidesSwapped
        )
        terminalHold.begin(presentation) {
            publishCurrentRallyState()
            // 决胜局直接交给比赛结果面板，避免“本局结束” toast 与结果重复。
            if !matchFinished {
                if let setToast {
                    showToast(setToast)
                }
                if let sideToast {
                    showToast(sideToast)
                }
            }
            if matchFinished {
                showGameOverDialog = true
            }
        }
    }

    private func displayedPoints(for side: MatchSide) -> Int {
        if let terminalSetPresentation {
            return side == .left ? terminalSetPresentation.leftPoints : terminalSetPresentation.rightPoints
        }
        return side == .left ? store.state.leftPoints : store.state.rightPoints
    }

    private func displayedSets(for side: MatchSide) -> Int {
        if let terminalSetPresentation {
            return side == .left ? terminalSetPresentation.leftSets : terminalSetPresentation.rightSets
        }
        return side == .left ? store.state.leftSets : store.state.rightSets
    }

    private func cancelTerminalSetPresentation() {
        terminalHold.cancel()
    }

    private func publishCurrentRallyState() {
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
    }

    private func handleVoiceAnnouncement(
        before: RallyMatchState,
        after: RallyMatchState,
        events: [RallyMatchEvent]
    ) {
        guard voiceAnnouncementEnabled,
              VoiceAnnouncementSupport.isSupported(gameType) else { return }

        let payloads = RallyVoiceAnnouncementMapper.payloads(
            gameType: gameType,
            before: before,
            after: after,
            events: events,
            completedSetScores: store.completedSetScores
        )
        ScoreVoiceAnnouncer.shared.speak(payloads)
    }

    private func speakOpeningAnnouncementIfNeeded() {
        guard voiceAnnouncementEnabled,
              !didSpeakOpeningAnnouncement,
              openingAnnouncementTask == nil,
              RallyVoiceAnnouncementMapper.openingPayload(gameType: gameType, state: store.state) != nil
        else { return }
        openingAnnouncementTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2_500))
            guard !Task.isCancelled,
                  voiceAnnouncementEnabled,
                  !didSpeakOpeningAnnouncement,
                  let payload = RallyVoiceAnnouncementMapper.openingPayload(gameType: gameType, state: store.state)
            else {
                openingAnnouncementTask = nil
                return
            }
            didSpeakOpeningAnnouncement = true
            openingAnnouncementTask = nil
            ScoreVoiceAnnouncer.shared.speak(payload)
        }
    }

    private func cancelPendingOpeningAnnouncement() {
        openingAnnouncementTask?.cancel()
        openingAnnouncementTask = nil
    }

    private var finishedWinnerName: String {
        switch RallyFinishedScorePresentation.winnerSide(for: store.state) {
        case .left: store.state.leftName
        case .right: store.state.rightName
        case nil: ""
        }
    }

    private func shareFinishedMatch() {
        let displayScores = RallyFinishedScorePresentation.scores(for: store.state)
        ScoreboardShareSupport.present(
            text: "\(store.state.leftName) \(displayScores.left) - \(displayScores.right) \(store.state.rightName)"
        )
    }

    private func startNewMatch() {
        if GroupLocalPersistence.shared.context(sessionID: store.sessionId.uuidString) != nil {
            store.persistSnapshot { success in
                if success { performScoreboardExit(onNavigationBack: onNavigationBack, dismiss: dismiss) }
            }
            return
        }
        guard !scoringLocked, !isStartingNewMatch else { return }
        cancelTerminalSetPresentation()
        isStartingNewMatch = true
        if let watchSessionId {
            defer { isStartingNewMatch = false }
            do {
                let current = try watchLinkService.prepareIntentMatch()
                try watchLinkService.startNextIntentMatch(sessionId: watchSessionId)
                guard let update = watchLinkService.latestRemoteSnapshot,
                      update.sessionId == watchSessionId,
                      update.matchGeneration > current.handle.matchGeneration else {
                    showLinkedScoreSubmissionFailure()
                    return
                }
                applyLinkedUpdate(update, startsNewMatch: true)
            } catch {
                showLinkedScoreSubmissionFailure()
            }
            return
        }
        let finishedStore = store
        finishedStore.persistSnapshot { success in
            guard success else {
                isStartingNewMatch = false
                return
            }
            let freshStore = finishedStore.makeFreshMatchStore()
            freshStore.persistSnapshot { freshSaved in
                isStartingNewMatch = false
                guard freshSaved else { return }
                installFreshMatchStore(freshStore)
            }
        }
    }

    private func installFreshMatchStore(_ freshStore: RallySessionStore) {
        let finishedStore = store
        ParticipantIdentityStore.shared.copySelections(from: finishedStore.sessionId.uuidString, to: freshStore.sessionId.uuidString)
        detachedLinkedFinishedRecordID = nil
        store = freshStore
        bindMatchClock()
        didSpeakOpeningAnnouncement = false
        pendingDoublesFlash = nil
        flashSlots.removeAll()
        showGameOverDialog = false
        syncEditNamesFromState()
        LocalScoreboardSyncCoordinator.shared.publishSnapshot()
        speakOpeningAnnouncementIfNeeded()
    }

    private func bindMatchClock() {
        guard let matchClockSession else { return }
        let boundStore = store
        matchClockSession.bind(
            startedAt: boundStore.startedAt,
            isVisible: boundStore.showMatchTimeEnabled
        ) { [weak boundStore] visible in
            boundStore?.setShowMatchTimeEnabled(visible)
        }
    }

    private func showToast(_ message: String) {
        toastMessage = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if toastMessage == message {
                toastMessage = nil
            }
        }
    }

    private func performUndo() {
        guard !store.collaborativeMode, !isStyleEditing, !isEditMode, !openingCourtLocked,
              officialBreakSession.state == nil,
              !linkScoringLocked,
              (!store.state.finished || terminalSetPresentation != nil) else { return }
        cancelTerminalSetPresentation()
        ScoreVoiceAnnouncer.shared.cancelPendingScore()
        if let watchSessionId {
            do {
                let result = try watchLinkService.submitLocalIntent(.undo(targetOpId: nil), sessionId: watchSessionId)
                if let update = watchLinkService.latestRemoteSnapshot { applyLinkedUpdate(update) }
                if store.state.finished { showGameOverDialog = true }
                showUndoResult(result.outcome == .accepted)
            } catch {
                if store.state.finished { showGameOverDialog = true }
                showLinkedScoreSubmissionFailure()
            }
            return
        }
        store.undo(completion: showUndoResult)
    }

    private func showUndoResult(_ success: Bool) {
        if success { VibrationManager.shared.vibrateMedium() }
        if success {
            showToast(NSLocalizedString("undone", value: "已撤销", comment: ""))
        } else {
            showToast(NSLocalizedString("no_undo_available", value: "没有可撤销的操作", comment: ""))
        }
    }
}
