import SwiftUI
import ScoreCore

/// 羽毛球、匹克球和乒乓球双打的开场确认弹窗。
///
/// 预览状态由调用方持有（`court` 绑定），弹窗本身无状态：后台切回、旋转或
/// 折叠尺寸变化时不会重建默认预览，也不会重复弹出。
struct BadmintonOpeningCourtDialog: View {
    private enum CourtPalette {
        static let panel = Color.white
        static let secondaryAction = Color(hex: "F2F4F7")
        static let nameInk = Color(hex: "182821")
        static let hintInk = Color(hex: "43584B")
        static let zoneInk = Color(hex: "D4ECE5")
        static let seatInk = Color(hex: "F4FFFB")
        static let serveInk = Color(hex: "D9FF74")
        static let serveSummary = Color(hex: "E6F9AE")
        static let receiveSummary = Color(hex: "E9F1EF")
        static let serveSummaryInk = Color(hex: "165746")
        static let receiveSummaryInk = Color(hex: "275247")
        static let swapInk = Color(hex: "245E38")
        static let swapSurface = Color(hex: "104F44")
        static let swapBorder = Color(hex: "94C4B4")
        static let confirmGreen = Color(hex: "287637")
    }

    let sport: ScoreCore.GameType
    let rallyScoring: Bool
    let nextGame: Bool
    @State private var showNames = false
    private var ping: Bool { sport == .pingpongDoubles }
    private var pickle: Bool { sport == .pickleballDoubles }
    /// 网球家族（网球双打/板式网球/软式网球双打）共用网球场地确认面板，统一以 .tennisDoubles 表示。
    private var tennis: Bool { sport == .tennisDoubles }
    private var order: [Int] {
        if tennis {
            let server = servingTeam0 ? 0 : 1
            let receiver = court.openingSlot(red: !servingTeam0, sport: sport)
            return [server, receiver, doublesPartnerSlot(server), doublesPartnerSlot(receiver)]
        }
        let s = court.openingSlot(red: servingTeam0, sport: sport)
        let r = court.openingSlot(red: !servingTeam0, sport: sport)
        return [s, r, doublesPartnerSlot(s), doublesPartnerSlot(r)]
    }
    private func short(_ name: String) -> String {
        let words = name.split(whereSeparator: { $0.isWhitespace })
        guard name.count > 10, words.count > 1, let initial = words.first?.first, let last = words.last else { return name }
        return "\(initial). \(last)"
    }
    /// 槽位顺序为红 A、蓝 A、红 B、蓝 B。
    let playerNames: [String]
    /// 首发队是逻辑队 0（红）时发球。
    let servingTeam0: Bool
    let redTeamName: String
    let blueTeamName: String
    @Binding var court: BadmintonOpeningCourt
    let onBack: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 380
            let courtHeight: CGFloat = compact ? 108 : 140
            let contentMaxHeight = max(80, proxy.size.height - 164)
            ZStack {
                Color.black.opacity(0.40)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { }

                VStack(spacing: 9) {
                    SetupDialogSecondaryTitle(
                        title: ping ? NSLocalizedString("court_order_title", comment: "") : NSLocalizedString("badminton_opening_title", value: "Confirm court positions", comment: ""),
                        color: CourtPalette.nameInk,
                        accessibilityIdentifier: "badminton_opening_dialog"
                    )

                    ViewThatFits(in: .vertical) {
                        courtContent(height: courtHeight)
                            .fixedSize(horizontal: false, vertical: true)
                        ScrollView {
                            courtContent(height: courtHeight)
                        }
                        .frame(maxHeight: contentMaxHeight)
                    }

                    footerRow
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 13)
                .frame(maxWidth: 410)
                .background(CourtPalette.panel)
                .environment(\.colorScheme, .light)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.28), radius: 28, y: 12)
                .padding(.horizontal, 16)
                .sheet(isPresented: $showNames) {
                    NavigationStack {
                        List(Array(order.enumerated()), id: \.offset) { i, slot in
                            HStack(alignment: .top) {
                                Text(String(i + 1)).foregroundStyle(.secondary)
                                Text(playerName(at: slot)).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .navigationTitle(ping ? NSLocalizedString("court_order", comment: "") : NSLocalizedString("badminton_opening_title", comment: ""))
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { Button(NSLocalizedString("court_close", comment: "")) { showNames = false }.fontWeight(.semibold) }
                    }
                    .presentationDetents([.medium, .large])
                }
            }
        }
    }

    private func courtContent(height: CGFloat) -> some View {
        VStack(spacing: 6) {
            headerRow
            courtBoard(height: height)
            roleSummaryRow.contentShape(Rectangle()).onTapGesture { showNames = true }
            if ping {
                HStack(spacing: 6) {
                    Text(NSLocalizedString("court_order", comment: ""))
                        .font(.system(size: 12)).foregroundStyle(CourtPalette.hintInk)
                        .lineLimit(2).fixedSize(horizontal: true, vertical: false)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            ForEach(0..<4, id: \.self) { orderItem($0) }
                        }.fixedSize()
                        VStack(spacing: 3) {
                            HStack { orderItem(0); orderItem(1) }
                            HStack { orderItem(2); orderItem(3) }
                        }
                    }
                }
                .padding(7).frame(maxWidth: .infinity)
                .background(Color(hex: "F1F5FA"), in: RoundedRectangle(cornerRadius: 9))
                .environment(\.layoutDirection, .leftToRight)
                .contentShape(Rectangle()).onTapGesture { showNames = true }
            } else if pickle {
                Text(NSLocalizedString("court_score", comment: "") + (rallyScoring ? "   0–0" : "   0–0–2"))
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(CourtPalette.serveSummaryInk)
                    .padding(.vertical, 5).frame(maxWidth: .infinity)
                    .background(Color(hex: "EEF6F3"), in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityIdentifier("pickleball_opening_score")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func orderItem(_ index: Int) -> some View {
        HStack(spacing: 4) {
            Text(String(index + 1)).font(.system(size: 11)).foregroundStyle(Color(hex: "1762AE"))
            Text(short(playerName(at: order[index]))).font(.system(size: 13, weight: .semibold))
                .lineLimit(1).foregroundStyle(CourtPalette.nameInk)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Header

    private var headerRow: some View {
        HStack(spacing: 8) {
            Text(ping ? (nextGame ? NSLocalizedString("court_locked", comment: "") : NSLocalizedString("court_choose", comment: "")) : tennis ? NSLocalizedString(
                "tennis_opening_hint",
                value: "Tap “Swap” on the receiving side to change the first receiver.",
                comment: ""
            ) : NSLocalizedString(
                "badminton_opening_orientation",
                value: "Left and right as you face the net",
                comment: ""
            ))
            .font(.system(size: 12))
            .foregroundStyle(CourtPalette.hintInk)
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)

            if !tennis && !nextGame {
                Button {
                    court = court.swappingEnds()
                    VibrationManager.shared.vibrateLight()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 13, weight: .semibold))
                        Text(NSLocalizedString("badminton_opening_swap_ends", value: "Swap ends", comment: ""))
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    .foregroundStyle(CourtPalette.swapInk)
                    .padding(.horizontal, 5)
                    .frame(minHeight: 36)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("badminton_opening_swap_ends")
            }
        }
    }

    // MARK: - Court

    private func courtBoard(height: CGFloat) -> some View {
        HStack(spacing: 0) {
            halfCourt(screenLeft: true)
            halfCourt(screenLeft: false)
        }
        .frame(height: height)
        .background {
            Image(ping ? "ic_opening_ping" : pickle ? "ic_opening_pickle" : tennis ? "ic_opening_tennis" : "ic_badminton_opening_net")
                .resizable()
                .accessibilityLabel(Text(NSLocalizedString("badminton_opening_net", value: "Net", comment: "")))
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        // 球场左右是物理方向：RTL 语言下也不镜像，左右区标签仍贴各自外缘。
        .environment(\.layoutDirection, .leftToRight)
    }

    private func halfCourt(screenLeft: Bool) -> some View {
        GeometryReader { proxy in
            ZStack {
                VStack(spacing: 0) {
                    seatRow(screenLeft: screenLeft, topRow: true, width: proxy.size.width)
                    seatRow(screenLeft: screenLeft, topRow: false, width: proxy.size.width)
                }

                swapPlayersButton(screenLeft: screenLeft)
                    .frame(maxWidth: .infinity, alignment: screenLeft ? .leading : .trailing)
                    .padding(.horizontal, 12)
                    .zIndex(1)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(maxWidth: .infinity)
    }

    private func seatRow(screenLeft: Bool, topRow: Bool, width: CGFloat) -> some View {
        let redHalf = court.isRedHalf(screenLeft: screenLeft)
        let swapped = redHalf ? court.redSwapped : court.blueSwapped
        let serving = court.servesOnHalf(screenLeft: screenLeft, servingTeam0: servingTeam0)
        // 网球家族：发球半场固定高亮上格（该队首发球者），接发半场高亮首接发者。
        let tennisHighlightTop = serving || !swapped
        let isRightCourt = tennis
            ? (topRow == tennisHighlightTop)
            : BadmintonOpeningCourt.isRightCourt(screenLeft: screenLeft, topRow: topRow)
        let active = court.openingSlot(red: redHalf, sport: sport)
        let slot = tennis ? (redHalf ? 0 : 1) + (topRow ? 0 : 2) : (isRightCourt ? active : doublesPartnerSlot(active))
        let serveInk = ping ? Color(hex: "FFF19A") : CourtPalette.serveInk
        let ink = isRightCourt ? (serving ? serveInk : Color.white) : CourtPalette.seatInk
        let zone = zoneLabel(isRightCourt: isRightCourt)
            .padding(screenLeft ? .leading : .trailing, 8)
            .frame(width: width * 0.31)
        let marker = Color.clear
            .frame(width: width * (pickle ? 0.32 : 0.20))
            .overlay {
                if isRightCourt {
                    roleIcon(serving: serving, size: 17).foregroundStyle(ink)
                }
            }

        return HStack(spacing: 0) {
            if !screenLeft { marker } else if !pickle && !ping && !tennis { zone }
            Text(short(playerName(at: slot)))
                .font(.system(size: 15, weight: isRightCourt ? .bold : .medium))
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 3)
                .frame(maxWidth: .infinity)
            if screenLeft { marker } else if !pickle && !ping && !tennis { zone }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: topRow ? (screenLeft ? .topLeading : .topTrailing) : (screenLeft ? .bottomLeading : .bottomTrailing)) {
            if pickle { zone.padding(.vertical, 5) }
        }
        .contentShape(Rectangle()).onTapGesture { showNames = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(zoneAccessibilityLabel(isRightCourt: isRightCourt)))
        .accessibilityValue(Text(playerName(at: slot)))
        .accessibilityIdentifier("badminton_opening_player_\(slot)")
    }

    private func zoneLabel(isRightCourt: Bool) -> some View {
        Text(zoneText(isRightCourt: isRightCourt))
            .font(.system(size: 11))
            .foregroundStyle(CourtPalette.zoneInk)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .multilineTextAlignment(.center)
    }

    private func zoneText(isRightCourt: Bool) -> String {
        isRightCourt
            ? NSLocalizedString("badminton_opening_right_court", value: "Right", comment: "")
            : NSLocalizedString("badminton_opening_left_court", value: "Left", comment: "")
    }

    private func zoneAccessibilityLabel(isRightCourt: Bool) -> String {
        zoneText(isRightCourt: isRightCourt)
    }

    private func swapPlayersButton(screenLeft: Bool) -> some View {
        let serves = court.servesOnHalf(screenLeft: screenLeft, servingTeam0: servingTeam0)
        let locked = nextGame && !serves
        let label = locked ? NSLocalizedString("court_auto", comment: "") :
            (serves ? NSLocalizedString("court_server", comment: "") : NSLocalizedString("court_receiver", comment: ""))
        let teamName = court.isRedHalf(screenLeft: screenLeft) ? redTeamName : blueTeamName
        return Button {
            court = court.swappedPlayers(screenLeft: screenLeft)
            VibrationManager.shared.vibrateLight()
        } label: {
            HStack(spacing: 3) {
                if !locked { Image(systemName: "arrow.up.arrow.down").font(.system(size: 12, weight: .semibold)) }
                Text(ping ? label : NSLocalizedString("badminton_opening_swap_players", value: "Swap", comment: ""))
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                Capsule().fill(ping || pickle ? Color(hex: "103865") : CourtPalette.swapSurface)
            )
            .overlay(
                Capsule().stroke(ping || pickle ? Color(hex: "A6CEF4") : CourtPalette.swapBorder, lineWidth: 1)
            )
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .accessibilityIdentifier(
            court.isRedHalf(screenLeft: screenLeft)
                ? "badminton_opening_swap_team_a"
                : "badminton_opening_swap_team_b"
        )
        .accessibilityLabel(Text(ping ? label : NSLocalizedString("badminton_opening_swap_players", value: "Swap", comment: "")))
        .accessibilityValue(Text(teamName))
    }

    // MARK: - Serve / receive summary

    private var roleSummaryRow: some View {
        HStack(alignment: .top, spacing: 4) {
            roleSummary(screenLeft: true)
            roleSummary(screenLeft: false)
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .environment(\.layoutDirection, .leftToRight)
    }

    private func roleSummary(screenLeft: Bool) -> some View {
        let redHalf = court.isRedHalf(screenLeft: screenLeft)
        let serving = court.servesOnHalf(screenLeft: screenLeft, servingTeam0: servingTeam0)
        // 网球家族：发球方高亮的是该队首发球者（上格），接发方高亮的是首接发者。
        let nameSlot = tennis
            ? (serving ? (redHalf ? 0 : 1) : court.openingSlot(red: redHalf, sport: sport))
            : court.openingSlot(red: redHalf, sport: sport)
        let name = playerName(at: nameSlot)
        let roleLabel = serving
            ? NSLocalizedString("badminton_opening_serve", value: "Serve", comment: "")
            : NSLocalizedString("badminton_opening_receive", value: "Receive", comment: "")
        let role = HStack(spacing: 3) {
            roleIcon(serving: serving, size: 18)
            Text(roleLabel).font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(serving ? CourtPalette.serveSummaryInk : CourtPalette.receiveSummaryInk)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(
            serving ? CourtPalette.serveSummary : CourtPalette.receiveSummary,
            in: RoundedRectangle(cornerRadius: 5)
        )
        return HStack(spacing: 5) {
            role.lineLimit(1).fixedSize()
            Text(short(name)).lineLimit(1)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(CourtPalette.nameInk)
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(roleLabel))
        .accessibilityValue(Text(name))
        .accessibilityIdentifier(serving ? "badminton_opening_server" : "badminton_opening_receiver")
    }

    private func roleIcon(serving: Bool, size: CGFloat) -> some View {
        let original = tennis
            ? (serving ? "ic_tennis_serve" : "ic_tennis_receive_racket")
            : (serving ? "ic_badminton_serve" : "ic_badminton_receive_racket")
        let prefix = ping ? "ic_opening_ping" : "ic_opening_pickle"
        return Image(ping || pickle ? prefix + (serving ? "_ball" : "_paddle") : original)
            .renderingMode(.template)
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    // MARK: - Footer

    private var footerRow: some View {
        GeometryReader { proxy in
            let backWidth = max(90, (proxy.size.width - 9) * 0.42)
            HStack(spacing: 9) {
                if !nextGame {
                Button(action: onBack) {
                    Text(NSLocalizedString("back", value: "Back", comment: ""))
                        .font(SetupDialogActionMetrics.cancelFont)
                        .foregroundStyle(CourtPalette.nameInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: SetupDialogActionMetrics.height)
                        .background(
                            Capsule().fill(CourtPalette.secondaryAction)
                        )
                }
                .buttonStyle(.plain)
                .frame(width: backWidth)
                .accessibilityIdentifier("badminton_opening_back")
                }

                Button {
                    VibrationManager.shared.vibrateMedium()
                    onConfirm()
                } label: {
                    Text(nextGame ? NSLocalizedString("court_next", comment: "") : NSLocalizedString("badminton_opening_start", value: "Start match", comment: ""))
                        .font(SetupDialogActionMetrics.confirmFont)
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: SetupDialogActionMetrics.height)
                        .background(
                            Capsule().fill(CourtPalette.confirmGreen)
                        )
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("badminton_opening_confirm")
            }
        }
        .frame(height: SetupDialogActionMetrics.height)
    }

    private func playerName(at slot: Int) -> String {
        guard playerNames.indices.contains(slot) else { return "" }
        return playerNames[slot]
    }
}
