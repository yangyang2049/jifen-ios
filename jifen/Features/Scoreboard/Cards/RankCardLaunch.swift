import SwiftUI

/// One ticket per process. Changing the preference never arms a running app.
@MainActor
final class RankCardLaunch {
    static let key = "rankCardDirectStart"
    static let shared = RankCardLaunch(raw: UserDefaults.standard.string(forKey: key))
    private(set) var target: GameType?

    static func game(_ raw: String?) -> GameType? {
        guard let raw, let game = GameType(rawValue: raw), game == .guandan || game == .shengji else { return nil }
        return game
    }

    init(raw: String?) { target = Self.game(raw) }

    func cancel() { target = nil }

    enum Decision: Equatable {
        case home, start(GameType), preview
    }

    func consume(current: String?, unfinished: GameType?, blocked: Bool) -> Decision {
        defer { cancel() }
        guard !blocked, let target, target == Self.game(current) else { return .home }
        guard let unfinished else { return .start(target) }
        return unfinished == target ? .preview : .home
    }

    static var disableItem: ScoreboardMenuItem {
        ScoreboardMenuItem(title: NSLocalizedString("rank_disable_launch", comment: ""),
                           action: "disableRankStart", group: .match, icon: "house.slash")
    }
}

struct RankCardLaunchToggle: View {
    let game: GameType
    @AppStorage(RankCardLaunch.key) private var selection = ""
    @State private var replacing = false

    var body: some View {
        let title = NSLocalizedString("rank_open_at_launch", comment: "")
        HStack(spacing: SetupTokens.small) {
            Text(title).setupFieldLabel()
            SystemHelpButton(
                title: title,
                message: NSLocalizedString("rank_start_hint", comment: ""),
                iconFontSize: SetupDialogFieldMetrics.labelSize,
                accessibilityIdentifier: "rank_start_help"
            )
            Spacer(minLength: Theme.xs)
            Toggle(title, isOn: Binding(get: { selection == game.rawValue }, set: { enabled in
                if enabled, let old = RankCardLaunch.game(selection), old != game {
                    replacing = true
                } else {
                    selection = enabled ? game.rawValue : ""
                }
            }))
            .labelsHidden()
            .tint(Theme.primary)
            .fixedSize()
            .trailingSwitchClearance()
            .accessibilityIdentifier("rank_direct_start")
        }
        .alert(NSLocalizedString("rank_open_at_launch", comment: ""), isPresented: $replacing) {
            Button(NSLocalizedString("cancel", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("confirm", comment: "")) { selection = game.rawValue }
        } message: {
            Text((RankCardLaunch.game(selection)?.displayName ?? "") + " → " + game.displayName)
        }
    }
}

/// A read-only projection. The actual scoreboard is constructed only after a choice.
struct RankCardPreview: View {
    let summary: UnfinishedGameSummary
    let resume: () -> Void
    let start: () -> Void
    let cancel: () -> Void

    var body: some View {
        let appearance = ScoreboardAppearanceSnapshot.current(styleID: ScoreboardStyleID(gameType: summary.gameType))
        let palette = appearance.palette
        VStack(spacing: 0) {
            GeometryReader { proxy in
                HStack(spacing: 0) {
                    ForEach(summary.rankPanels.indices, id: \.self) { index in
                        let panel = summary.rankPanels[index]
                        VStack(spacing: 4) {
                            Text(panel.name).font(appearance.nameFont(size: min(36, proxy.size.height * 0.12)))
                            Text(panel.rank).font(appearance.font.swiftUIFont(size: proxy.size.height * 0.57))
                        }
                        .lineLimit(1).minimumScaleFactor(0.35).padding(.horizontal, Theme.spacing)
                        // Balance the extra space below the rank font’s baseline.
                        .offset(y: proxy.size.height * 0.055)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .foregroundStyle(index == 0 ? palette.leftForeground : palette.rightForeground)
                        .background(index == 0 ? palette.left : palette.right)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(perform: cancel)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(summary.rankPanels.map { $0.name + " " + $0.rank }.joined(separator: ", "))
                .accessibilityIdentifier("rank_preview_score")
                .accessibilityAction(.escape, cancel)
            }
            HStack(spacing: 12) {
                Button(action: cancel) {
                    Image(systemName: "chevron.backward").frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("cancel"))
                .accessibilityIdentifier("rank_preview_cancel")
                (Text(summary.gameType.displayName) + Text(" · ") + Text("unfinished")).font(.headline)
                Spacer(minLength: 0)
                Button("scoring_room_start_new_scoring", action: start)
                    .frame(minHeight: 44).accessibilityIdentifier("rank_preview_new")
                    .padding(.trailing, Theme.lg)
                Button(action: resume) {
                    Text("continue_game").bold().padding(.horizontal, Theme.Inset.large).frame(minHeight: 44)
                        .background(Theme.primary, in: Capsule())
                }.accessibilityIdentifier("rank_preview_resume")
            }
            .buttonStyle(.plain).foregroundStyle(.white)
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, Theme.spacing)
            .padding(.top, Theme.Inset.large).padding(.bottom, Theme.xs)
        }
        .background(Color.black.ignoresSafeArea())
        .lockOrientation(.landscape)
    }
}
