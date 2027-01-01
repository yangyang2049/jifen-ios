import ScoreCore
import SwiftUI

/// 原生 SwiftUI 麻将四席牌桌网格：竖屏 2×2，横屏 4×1，复用 MultiScoreboardStyle 配色方案。
struct MahjongBoardGridView: View {
    let setup: MahjongSetupResult
    let session: MahjongSessionState
    let style: MultiScoreboardStyle
    var mySeat: Int? = nil
    var occupied: [Bool]? = nil
    var hideActions: Bool = false
    var blockActions: Bool = false
    var onQuick: (MahjongActionType, Int) -> Void
    var onTileTap: (Int) -> Void
    var onSeatRename: ((Int) -> Void)? = nil

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            let bottomInset: CGFloat = (!isLandscape && geo.size.width < 600) ? 72 : 0
            let gridHeight = max(1, geo.size.height - bottomInset)

            VStack(spacing: 0) {
                if isLandscape {
                    HStack(spacing: 0) {
                        ForEach(0..<setup.playerCount, id: \.self) { index in
                            seatTile(
                                index: index,
                                size: CGSize(width: geo.size.width / CGFloat(max(1, setup.playerCount)), height: gridHeight),
                                isLandscape: true,
                                topSafeInset: geo.safeAreaInsets.top
                            )
                        }
                    }
                    .frame(width: geo.size.width, height: gridHeight)
                } else {
                    let rowHeight = gridHeight / 2
                    let colWidth = geo.size.width / 2
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            seatTile(index: 0, size: CGSize(width: colWidth, height: rowHeight), isLandscape: false, topSafeInset: geo.safeAreaInsets.top)
                            seatTile(index: 1, size: CGSize(width: colWidth, height: rowHeight), isLandscape: false, topSafeInset: geo.safeAreaInsets.top)
                        }
                        HStack(spacing: 0) {
                            seatTile(index: 2, size: CGSize(width: colWidth, height: rowHeight), isLandscape: false, topSafeInset: 0)
                            seatTile(index: 3, size: CGSize(width: colWidth, height: rowHeight), isLandscape: false, topSafeInset: 0)
                        }
                    }
                    .frame(width: geo.size.width, height: gridHeight)
                }

                if bottomInset > 0 {
                    Color.black
                        .frame(height: bottomInset)
                }
            }
        }
        .ignoresSafeArea()
    }

    private func seatTile(
        index: Int,
        size: CGSize,
        isLandscape: Bool,
        topSafeInset: CGFloat
    ) -> some View {
        let name = setup.playerNames.indices.contains(index) ? setup.playerNames[index] : ""
        let score = session.scores.indices.contains(index) ? session.scores[index] : 0
        let isDealer = session.dealerIndex == index
        let isMe = mySeat == index
        let isWon = session.currentHandWinnerIndexes.contains(index)
        let isSelfDraw = isWon && mahjongSelfDrawn(session, seatIndex: index)
        let isVacant = occupied.map { index < $0.count && !$0[index] } ?? false
        let handDelta = currentHandDelta(for: index)

        let bg = Color(hex: style.backgroundHex(index: index))
        let fg = Color(hex: style.foregroundHex)
        let quickSize: CGFloat = isLandscape
            ? min(max(34, size.width * 0.24), max(34, size.height * 0.14), 48)
            : min(max(38, size.width * 0.24), 50)
        let scoreFontSize = resolvedScoreFontSize(score: score, size: size, isLandscape: isLandscape)
        let nameFontSize = min(max(18, min(size.width, size.height) * 0.11), 28)

        return ZStack {
            bg

            if isWon {
                Color.black.opacity(0.28)
            } else if isVacant {
                Color.black.opacity(0.14)
            }

            VStack(spacing: 4) {
                // Header: Name + Dealer / Me badges
                VStack(spacing: 4) {
                    Text(name)
                        .font(.system(size: nameFontSize, weight: .bold))
                        .foregroundStyle(fg)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)

                    HStack(spacing: 5) {
                        if isDealer {
                            seatBadge(
                                NSLocalizedString("mahjong_seat_dealer", value: "庄", comment: ""),
                                foreground: fg
                            )
                        }
                        if isMe {
                            seatBadge(
                                NSLocalizedString("mahjong_room_me", value: "我", comment: ""),
                                foreground: fg
                            )
                        }
                    }
                    .frame(minHeight: 22)
                }
                .padding(.top, max(10, topSafeInset + 8))

                Spacer(minLength: 4)

                // Main Score
                Text("\(score)")
                    .font(.system(size: scoreFontSize, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(fg)
                    .lineLimit(1)
                    .minimumScaleFactor(0.35)
                    .padding(.horizontal, Theme.Inset.small)
                    .accessibilityIdentifier("mahjong_seat_score_\(index)")

                if handDelta != 0 {
                    Text("\(handDelta > 0 ? "+" : "")\(handDelta)")
                        .font(.system(size: max(13, nameFontSize * 0.65), weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(fg.opacity(0.82))
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                // Bottom quick actions or won seal
                if isWon {
                    HStack {
                        Spacer()
                        Image(isSelfDraw ? "mahjong_self_draw_seal" : "mahjong_hu_seal")
                            .resizable()
                            .scaledToFit()
                            .frame(height: min(40, quickSize * 0.9))
                            .rotationEffect(.degrees(-12))
                            .padding(.trailing, Theme.Inset.control)
                    }
                    .frame(height: quickSize)
                    .padding(.bottom, isLandscape ? 58 : 14)
                } else if !hideActions && !session.finished {
                    HStack(spacing: isLandscape ? 8 : 12) {
                        quickActionButton(
                            title: NSLocalizedString("mahjong_seal_hu", value: "胡", comment: ""),
                            size: quickSize,
                            foreground: fg,
                            id: "mahjong_quick_hu_\(index)"
                        ) { onQuick(.discardWin, index) }

                        quickActionButton(
                            title: NSLocalizedString("mahjong_quick_self", value: "自", comment: ""),
                            size: quickSize,
                            foreground: fg,
                            id: "mahjong_quick_self_\(index)"
                        ) { onQuick(.selfDraw, index) }

                        quickActionButton(
                            title: NSLocalizedString("mahjong_kong_short", value: "杠", comment: ""),
                            size: quickSize,
                            foreground: fg,
                            id: "mahjong_quick_kong_\(index)"
                        ) { onQuick(.kong, index) }
                    }
                    .disabled(blockActions)
                    .opacity(blockActions ? 0.45 : 1)
                    .padding(.bottom, isLandscape ? 58 : 14)
                } else {
                    Spacer().frame(height: isLandscape ? 58 : 14)
                }
            }
            .padding(.horizontal, Theme.sm)
            .frame(width: size.width, height: size.height)
        }
        .frame(width: size.width, height: size.height)
        .overlay(Rectangle().strokeBorder(Color.black.opacity(0.14), lineWidth: 0.5))
        .contentShape(Rectangle())
        .onTapGesture {
            guard !blockActions, !session.finished, !isWon else { return }
            VibrationManager.shared.vibrateLight()
            onTileTap(index)
        }
        .onLongPressGesture(minimumDuration: 0.5) {
            guard !blockActions, !session.finished, let onSeatRename else { return }
            VibrationManager.shared.vibrateMedium()
            onSeatRename(index)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mahjong_seat_tile_\(index)")
    }

    private func seatBadge(_ text: String, foreground: Color) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, Theme.xs)
            .frame(minWidth: 22, minHeight: 22)
            .background(foreground.opacity(0.22), in: Capsule())
    }

    private func quickActionButton(
        title: String,
        size: CGFloat,
        foreground: Color,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            VibrationManager.shared.vibrateLight()
            action()
        } label: {
            Text(title)
                .font(.system(size: max(14, size * 0.38), weight: .semibold))
                .foregroundStyle(foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .padding(.horizontal, Theme.xs)
                .frame(width: size, height: size)
                .background(foreground.opacity(0.18), in: Circle())
                .overlay(Circle().strokeBorder(foreground.opacity(0.32), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func currentHandDelta(for index: Int) -> Int {
        session.ledger.reduce(0) { sum, entry in
            guard entry.handNumber == session.handNumber, index < entry.deltas.count else { return sum }
            return sum + entry.deltas[index]
        }
    }

    private func resolvedScoreFontSize(score: Int, size: CGSize, isLandscape: Bool) -> CGFloat {
        let digits = max(2, String(score).count)
        let byWidth = (size.width * 0.72) / CGFloat(digits) * 1.45
        let byHeight = size.height * (isLandscape ? 0.32 : 0.28)
        return min(max(28, min(byWidth, byHeight)), isLandscape ? 88 : 96)
    }
}
