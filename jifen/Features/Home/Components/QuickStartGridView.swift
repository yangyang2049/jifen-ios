import SwiftUI

struct QuickStartGridView: View {
    let primarySport: GameType
    let secondarySport: GameType
    let tertiarySport: GameType
    let showsTertiarySlot: Bool
    /// 横屏两栏时由 HomeTab 绘制统一标题行，此处仅显示网格
    var showSectionTitle: Bool = true

    var onPrimaryClick: ((GameType) -> Void)? = nil
    var onSecondaryClick: ((GameType) -> Void)? = nil
    var onTertiaryClick: ((GameType) -> Void)? = nil
    var onNewGameClick: (() -> Void)? = nil
    var onEditClick: (() -> Void)? = nil

    @State private var newGameShortText: String = NSLocalizedString("home_new_game_short", comment: "New Game short text for QuickStartGrid")
    @State private var quickStartText: String = NSLocalizedString("home_quick_start", comment: "Quick Start section title")


    var body: some View {
        VStack(alignment: .leading, spacing: 0) { // Column()
            if showSectionTitle {
                // Header
                HStack { // Row()
                    SectionTitleView(title: quickStartText)

                    Spacer() // For justifyContent(FlexAlign.SpaceBetween)

                    Button(action: {
                        onEditClick?()
                    }) {
                        Image(systemName: "pencil")
                            .foregroundColor(Theme.textPrimary)
                            .frame(width: 20, height: 20)
                    }
                    .frame(width: 44, height: 44)
                    .background(Color.clear) // backgroundColor(Color.Transparent)
                    .cornerRadius(22) // borderRadius(22)
                    .accessibilityIdentifier("home_quick_start_edit")
                }
                .frame(maxWidth: .infinity) // width('100%')
                .padding(.bottom, Theme.sectionContentSpacing)
            }

            // 对齐安卓 CompactQuickStartCard：主项目、副项目、新比赛三张紧凑卡片一行。
            HStack(alignment: .top, spacing: Theme.sm) {
                compactSportButton(
                    primarySport,
                    identifier: "home_quick_start_primary",
                    artworkSize: 34,
                    action: onPrimaryClick
                )

                compactSportButton(
                    secondarySport,
                    identifier: "home_quick_start_secondary",
                    artworkSize: 32,
                    action: onSecondaryClick
                )

                Button(action: { onNewGameClick?() }) {
                    compactCardContent(
                        title: newGameShortText,
                        titleColor: Theme.textPrimary,
                        background: AnyShapeStyle(Theme.controlBackground)
                    ) {
                        Circle()
                            .fill(Theme.adaptive(Color(hex: "E3F4E8"), Color(hex: "263D31")))
                            .frame(width: 32, height: 32)
                            .overlay {
                                Image(systemName: "plus")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(Theme.adaptive(Color(hex: "245A3C"), Color(hex: "BDEBD0")))
                            }
                    }
                }
                .buttonStyle(CardButtonStyle())
                .accessibilityIdentifier("home_quick_start_new_game")
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func compactSportButton(
        _ sport: GameType,
        identifier: String,
        artworkSize: CGFloat,
        action: ((GameType) -> Void)?
    ) -> some View {
        Button {
            action?(sport)
        } label: {
            compactCardContent(
                title: getGameName(type: sport),
                titleColor: Theme.homeCardTextPrimary,
                background: AnyShapeStyle(LinearGradient(
                    gradient: Gradient(colors: getQuickStartGameGradient(type: sport)),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
            ) {
                AppCatalogIcon(gameType: sport, size: 26, artworkSize: artworkSize)
            }
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityIdentifier(identifier)
    }

    private func compactCardContent<Icon: View>(
        title: String,
        titleColor: Color,
        background: AnyShapeStyle,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            icon()

            Spacer(minLength: 6)

            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(titleColor)
                .lineLimit(3)
                .minimumScaleFactor(0.85)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Theme.spacing)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: 88, maxHeight: .infinity, alignment: .topLeading)
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
