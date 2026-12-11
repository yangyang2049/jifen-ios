import SwiftUI

/// 羽毛球双打开赛前的站位确认弹窗（对齐鸿蒙 BadmintonOpeningCourtDialog）。
///
/// 预览状态由调用方持有（`court` 绑定），弹窗本身无状态：后台切回、旋转或
/// 折叠尺寸变化时不会重建默认预览，也不会重复弹出。
struct BadmintonOpeningCourtDialog: View {
    private enum CourtPalette {
        static let panel = Color.white
        static let secondaryAction = Color(hex: "F2F4F7")
        static let line = Color(hex: "A0B8A8")
        static let neutral = Color(hex: "E6F1E9")
        static let serve = Color(hex: "C9E7CE")
        static let receive = Color(hex: "CFE3F7")
        static let nameInk = Color(hex: "182821")
        static let zoneInk = Color(hex: "43584B")
        static let serveSummary = Color(hex: "216839")
        static let receiveSummary = Color(hex: "C5DDF5")
        static let receiveSummaryInk = Color(hex: "1B4671")
        static let swapInk = Color(hex: "245E38")
        static let swapBorder = Color(hex: "A0BCAB")
        static let confirmGreen = Color(hex: "287637")
    }

    /// 槽位顺序的四个姓名：红 A、蓝 A、红 B、蓝 B。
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
            let courtHeight: CGFloat = compact ? 108 : 138
            let contentMaxHeight = max(80, proxy.size.height - 128)
            ZStack {
                Color.black.opacity(0.40)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { }

                VStack(spacing: 9) {
                    Text(NSLocalizedString("badminton_opening_title", value: "Confirm court positions", comment: ""))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(CourtPalette.nameInk)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("badminton_opening_dialog")

                    ViewThatFits(in: .vertical) {
                        courtContent(height: courtHeight)
                            .fixedSize(horizontal: false, vertical: true)
                        ScrollView {
                            courtContent(height: courtHeight)
                        }
                    }
                    .frame(maxHeight: contentMaxHeight)

                    footerRow
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
                .frame(maxWidth: 410)
                .background(CourtPalette.panel)
                .environment(\.colorScheme, .light)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.28), radius: 28, y: 12)
                .padding(.horizontal, 16)
            }
        }
    }

    private func courtContent(height: CGFloat) -> some View {
        VStack(spacing: 6) {
            headerRow
            courtBoard(height: height)
            roleSummaryRow
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Header

    private var headerRow: some View {
        HStack(spacing: 8) {
            Text(NSLocalizedString(
                "badminton_opening_orientation",
                value: "Left and right as you face the net",
                comment: ""
            ))
            .font(.system(size: 12))
            .foregroundStyle(CourtPalette.zoneInk)
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                court = court.swappingEnds()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 13, weight: .semibold))
                    Text(NSLocalizedString("badminton_opening_swap_ends", value: "Swap ends", comment: ""))
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .foregroundStyle(CourtPalette.swapInk)
                .padding(.horizontal, 5)
                .frame(minHeight: 36)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: 200, alignment: .trailing)
            .accessibilityIdentifier("badminton_opening_swap_ends")
        }
    }

    // MARK: - Court

    private func courtBoard(height: CGFloat) -> some View {
        HStack(spacing: 0) {
            halfCourt(screenLeft: true)
            Image("ic_badminton_opening_net")
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 13)
                .accessibilityLabel(Text(NSLocalizedString("badminton_opening_net", value: "Net", comment: "")))
            halfCourt(screenLeft: false)
        }
        .frame(height: height)
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(CourtPalette.line, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        // 球场左右是物理方向：RTL 语言下也不镜像，左右区标签仍贴各自外缘。
        .environment(\.layoutDirection, .leftToRight)
    }

    private func halfCourt(screenLeft: Bool) -> some View {
        GeometryReader { proxy in
            let inset = proxy.size.width * 0.30
            ZStack {
                VStack(spacing: 0) {
                    seatRow(screenLeft: screenLeft, topRow: true)
                    seatRow(screenLeft: screenLeft, topRow: false)
                }

                Rectangle()
                    .fill(CourtPalette.line)
                    .frame(height: 1)

                swapPlayersButton(screenLeft: screenLeft)
                    .frame(maxWidth: .infinity)
                    .padding(.leading, screenLeft ? inset : 0)
                    .padding(.trailing, screenLeft ? 0 : inset)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(maxWidth: .infinity)
    }

    private func seatRow(screenLeft: Bool, topRow: Bool) -> some View {
        let isRightCourt = BadmintonOpeningCourt.isRightCourt(screenLeft: screenLeft, topRow: topRow)
        let slot = court.playerSlot(screenLeft: screenLeft, topRow: topRow)
        let serving = court.servesOnHalf(screenLeft: screenLeft, servingTeam0: servingTeam0)
        let fill: Color = isRightCourt
            ? (serving ? CourtPalette.serve : CourtPalette.receive)
            : CourtPalette.neutral

        return HStack(spacing: 0) {
            if screenLeft { zoneLabel(isRightCourt: isRightCourt) }
            Text(playerName(at: slot))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(CourtPalette.nameInk)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity)
            if !screenLeft { zoneLabel(isRightCourt: isRightCourt) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(fill)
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
            .frame(width: 44)
            .padding(.horizontal, 2)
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
        let teamName = court.isRedHalf(screenLeft: screenLeft) ? redTeamName : blueTeamName
        return Button {
            court = court.swappedPlayers(screenLeft: screenLeft)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 12, weight: .semibold))
                Text(NSLocalizedString("badminton_opening_swap_players", value: "Swap", comment: ""))
                    .font(.system(size: 12))
                    .lineLimit(1)
            }
            .foregroundStyle(CourtPalette.swapInk)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                Capsule().fill(CourtPalette.panel)
            )
            .overlay(
                Capsule().stroke(CourtPalette.swapBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(
            court.isRedHalf(screenLeft: screenLeft)
                ? "badminton_opening_swap_team_a"
                : "badminton_opening_swap_team_b"
        )
        .accessibilityLabel(Text(NSLocalizedString("badminton_opening_swap_players", value: "Swap", comment: "")))
        .accessibilityValue(Text(teamName))
    }

    // MARK: - Serve / receive summary

    private var roleSummaryRow: some View {
        HStack(spacing: 13) {
            roleSummary(screenLeft: true)
            roleSummary(screenLeft: false)
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private func roleSummary(screenLeft: Bool) -> some View {
        let serving = court.servesOnHalf(screenLeft: screenLeft, servingTeam0: servingTeam0)
        let name = playerName(at: court.highlightedSlot(screenLeft: screenLeft))
        let roleLabel = serving
            ? NSLocalizedString("badminton_opening_serve", value: "Serve", comment: "")
            : NSLocalizedString("badminton_opening_receive", value: "Receive", comment: "")
        let role = Text(roleLabel).font(.system(size: 12, weight: .bold))
        let player = Text(name).font(.system(size: 12))
        return HStack(alignment: .top, spacing: 4) {
            roleIcon(serving: serving)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    role
                    player
                }
                .fixedSize()
                VStack(alignment: .leading, spacing: 2) {
                    role
                    player
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(serving ? Color.white : CourtPalette.receiveSummaryInk)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(serving ? CourtPalette.serveSummary : CourtPalette.receiveSummary)
        )
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(roleLabel))
        .accessibilityValue(Text(name))
        .accessibilityIdentifier(serving ? "badminton_opening_server" : "badminton_opening_receiver")
    }

    @ViewBuilder
    private func roleIcon(serving: Bool) -> some View {
        if serving {
            Image("ic_badminton_serve")
                .renderingMode(.template)
                .resizable()
                .frame(width: 18, height: 18)
                .foregroundStyle(Color.white)
                .accessibilityHidden(true)
        } else {
            // 镂空球拍：模板着色只染描边，保留内部透明。
            Image("ic_badminton_receive_racket")
                .renderingMode(.template)
                .resizable()
                .frame(width: 18, height: 18)
                .foregroundStyle(CourtPalette.receiveSummaryInk)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Footer

    private var footerRow: some View {
        GeometryReader { proxy in
            let backWidth = max(90, (proxy.size.width - 9) * 0.42)
            HStack(spacing: 9) {
                Button(action: onBack) {
                    Text(NSLocalizedString("back", value: "Back", comment: ""))
                        .font(.system(size: 14))
                        .foregroundStyle(CourtPalette.nameInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(CourtPalette.secondaryAction)
                        )
                }
                .buttonStyle(.plain)
                .frame(width: backWidth)
                .accessibilityIdentifier("badminton_opening_back")

                Button(action: onConfirm) {
                    Text(NSLocalizedString("badminton_opening_start", value: "Start match", comment: ""))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(CourtPalette.confirmGreen)
                        )
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("badminton_opening_confirm")
            }
        }
        .frame(height: 42)
    }

    private func playerName(at slot: Int) -> String {
        guard playerNames.indices.contains(slot) else { return "" }
        return playerNames[slot]
    }
}
