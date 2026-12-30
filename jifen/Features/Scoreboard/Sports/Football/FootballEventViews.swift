import SwiftUI
import RecordCore
import ScoreCore

extension FootballEvent.Kind {
    var title: String {
        switch self {
        case .goal: NSLocalizedString("football_shooting_made", comment: "")
        case .own: NSLocalizedString("fb_own", comment: "")
        case .yellow: NSLocalizedString("yellow_card", comment: "")
        case .second: NSLocalizedString("fb_second", comment: "")
        case .red: NSLocalizedString("red_card", comment: "")
        }
    }
}

enum FootballText {
    static func line(_ action: DetailedScoreAction, names: [String]) -> String {
        guard let event = action.footballEvent else { return "" }
        let side = action.team == .team1 ? 0 : 1
        var parts = [names[side], event.kind.title]
        if event.kind == .own { parts.append(names[1-side]) }
        if let player = event.player { parts.append(player.label) }
        if let helper = event.assist { parts.append(NSLocalizedString("fb_assist", comment: "") + " " + helper.label) }
        return parts.joined(separator: " · ")
    }
}

private extension FootballPlayer {
    var footballNumber: String { id.hasPrefix("shirt:") ? String(id.dropFirst(6)) : number }
}

private struct FootballPick {
    var player: FootballPlayer?
    var raw: String

    init(_ player: FootballPlayer? = nil, raw: String? = nil) {
        self.player = player
        self.raw = raw ?? (player?.id.hasPrefix("shirt:") == true ? player?.footballNumber ?? "" : "")
    }

    init(digits: String, roster: [FootballPlayer], other: FootballPlayer?) {
        guard let value = Int(digits) else { self.init(); return }
        let exact = roster.filter { $0.footballNumber == digits }
        let matches = exact.count == 1 ? exact : roster.filter { Int($0.footballNumber) == value }
        if matches.count == 1 { self.init(matches[0], raw: digits) }
        else if let other, other.id.hasPrefix("shirt:"), Int(other.footballNumber) == value { self.init(other, raw: digits) }
        else { self.init(FootballPlayer(id: "shirt:\(digits)", name: "#" + digits, number: ""), raw: digits) }
    }
}

struct FootballEventEditor: View {
    let entry: FootballViewModel.Entry
    let names: [String]
    let scores: [Int]
    let report: FootballReport
    let five: Bool
    let first: Int
    let join: (Int, FootballPlayer) -> Void
    let close: () -> Void
    let save: (FootballEvent, Bool) -> Void

    @State private var team: Int
    @State private var kind: FootballEvent.Kind
    @State private var scorer: FootballPick
    @State private var opponent: FootballPick
    @State private var helper: FootballPick
    @State private var assisting = false
    @State private var keypad = false

    @State private var lineups: [[FootballPlayer]]
    @State private var adding = false
    @State private var nickname = ""
    @FocusState private var focused: Bool

    init(entry: FootballViewModel.Entry, names: [String], scores: [Int], report: FootballReport, five: Bool, first: Int,
         join: @escaping (Int, FootballPlayer) -> Void, close: @escaping () -> Void, save: @escaping (FootballEvent, Bool) -> Void) {
        self.entry = entry
        self.names = names
        self.scores = scores
        self.report = report
        self.five = five
        self.first = first
        self.close = close
        self.save = save
        _team = State(initialValue: entry.left ? 0 : 1)
        _kind = State(initialValue: entry.kind)
        self.join = join
        _lineups = State(initialValue: entry.players)
        let side = (entry.kind == .own) != entry.left ? 0 : 1
        _keypad = State(initialValue: Self.startsWithNumbers(entry, side, entry.players[side]))
        _scorer = State(initialValue: FootballPick(entry.kind == .goal ? entry.previous?.player : nil))
        _opponent = State(initialValue: FootballPick(entry.kind == .own ? entry.previous?.player : nil))
        _helper = State(initialValue: FootballPick(entry.previous?.assist))
    }

    private var own: Bool { kind == .own }
    private var cards: Bool { !entry.kind.scores }
    private var actor: Int { own ? 1-team : team }
    private var selection: FootballPick { assisting ? helper : own ? opponent : scorer }
    private var play: FootballEvent { FootballEvent(kind: kind, player: own ? opponent.player : scorer.player,
                                                   assist: own ? nil : helper.player) }
    private var validated: FootballEvent? { report.validate(play, team: team == 0 ? .team1 : .team2) }
    private var danger: Bool { kind == .red || validated?.kind == .second }
    // Keep the selected role and its picker on a single, opaque surface.
    private let soft = Theme.scoreboardDialogControl
    private let input = Theme.Football.input
    private let tint = Theme.Football.selected
    private let yellowCard = Theme.Football.yellowCard
    private let redCard = Theme.Football.redCard
    private var radius: RoundedRectangle { RoundedRectangle(cornerRadius: 12) }
    private func sideInk(_ side: Int) -> Color { side == 0 ? Theme.Football.leftText : Theme.Football.rightText }
    private func tr(_ key: String) -> String { NSLocalizedString(key, comment: "") }
    private var goalTitle: String { names[team] + (chinese ? "" : " · ") + FootballEvent.Kind.goal.title }
    private var chinese: Bool { Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true }
    private var ownTitle: String { names[1-team] + (chinese ? "" : " · ") + tr("fb_own") }

    private func choose(_ next: FootballPick, advance: Bool = false) {
        if assisting { helper = next }
        else if own { opponent = next }
        else {
            scorer = next
            if next.player == nil || helper.player?.id == next.player?.id { helper = FootballPick() }
            if advance && !cards { assisting = true }
        }
    }

    private var choices: [FootballPlayer] { lineups[actor] }
    private var other: FootballPlayer? { cards || own ? nil : assisting ? scorer.player : helper.player }
    private static func startsWithNumbers(_ entry: FootballViewModel.Entry, _ side: Int, _ players: [FootballPlayer]) -> Bool {
        !entry.registered[side] && (players.count < 3 || players.contains { !$0.footballNumber.isEmpty })
    }
    private func resetMode(_ side: Int) {
        keypad = Self.startsWithNumbers(entry, side, lineups[side])
    }
    private var summary: String {
        guard let valid = validated else {
            return helper.player != nil && scorer.player?.id == helper.player?.id ? tr("fb_different") : tr("fb_out")
        }
        if cards {
            let extra = danger && five ? "\n" + tr("fb_short") : ""
            if scorer.player == nil { return tr("fb_team") + " · " + valid.kind.title + extra }
            return tr("confirm") + (chinese ? "" : " · ") + valid.kind.title + extra
        }
        if entry.targetIndex != nil { return tr("save") }
        let target = names[team] + " +1"
        if own { return target + " · " + ownTitle }
        return (scorer.player == nil ? tr("fb_only") : tr("confirm") + (chinese ? FootballEvent.Kind.goal.title : "")) + " · " + target
    }

    var body: some View {
        GeometryReader { frame in
            let compact = frame.size.width < 530
            let tight = frame.size.height < 365
            let gap: CGFloat = tight ? 5 : 8
            let height: CGFloat = tight ? 44 : 48
            ZStack {
                Theme.scoreboardDialogScrim.ignoresSafeArea().onTapGesture(perform: close)
                VStack(spacing: gap) {
                    header(compact: compact)
                    VStack(spacing: 0) {
                        HStack(spacing: gap) {
                            if cards {
                                teamTab(first)
                                teamTab(1-first)
                            } else {
                                role(false)
                                if !own { role(true) }
                            }
                        }.frame(height: height + gap)
                        picker(compact: compact, tight: tight)
                    }
                    HStack(spacing: 8) {
                        if cards {
                            HStack(spacing: 6) { card(.yellow); card(.red) }
                                .frame(width: min(265, frame.size.width * 0.39))
                        } else {
                            ownButton.frame(width: min(215, frame.size.width * (compact ? 0.39 : 0.31)))
                        }
                        Spacer(minLength: 0)
                        confirm.frame(width: min(cards ? 340 : 262, frame.size.width * (compact || cards ? 0.46 : 0.36)))
                    }.frame(height: height)
                }
                .lineLimit(1).minimumScaleFactor(0.72).buttonStyle(.plain)
                .padding(.horizontal, compact || tight ? Theme.Inset.control : Theme.Inset.button).padding(.vertical, tight ? Theme.Inset.small : Theme.Inset.row)
                .frame(width: min(frame.size.width - 20, 754), height: min(frame.size.height - 16, compact ? 436 : 404))
                .background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 22))
                .accessibilityAddTraits(adding ? [] : .isModal)
            }
        }
        .allowsHitTesting(!adding)
        .accessibilityHidden(adding)
        .ignoresSafeArea(.keyboard)
        .ignoresSafeArea(.container, edges: .vertical)
        .overlay { if adding { namePanel } }
        .environment(\.colorScheme, .dark)
    }

    private func dot(_ side: Int) -> some View {
        Circle().fill(sideInk(side)).frame(width: 10, height: 10)
    }

    private func header(compact: Bool) -> some View {
        HStack(spacing: 9) {
            if !cards { dot(team) }
            Text(cards ? tr("tool_red_yellow_card") : goalTitle).font(.system(size: compact ? 17 : 20, weight: .bold))
            if !cards {
                HStack(spacing: 5) {
                    if entry.targetIndex != nil { Text("fb_counted") }
                    else {
                        Text("\(scores[team])")
                        Image(systemName: "arrow.right")
                        Text("\(scores[team]+1)")
                    }
                }.font(.subheadline.weight(.semibold)).padding(.horizontal, Theme.sm).padding(.vertical, Theme.xs)
                    .background(soft, in: RoundedRectangle(cornerRadius: 7))
            }
            if cards, let p = scorer.player { dot(team); playerText(p) }
            Spacer(minLength: 0)
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 15)).foregroundStyle(.secondary)
                    .frame(width: 44, height: 44).background(soft, in: Circle())
            }.accessibilityIdentifier("football_close").accessibilityLabel(Text("close"))
        }.frame(height: 44)
    }

    private var confirm: some View {
        Button { save(play, team == 0) } label: {
            Text(summary).font(.system(size: 16, weight: .bold)).lineLimit(2).multilineTextAlignment(.center)
                .foregroundStyle(validated == nil ? Color.secondary : .white).padding(.horizontal, Theme.Inset.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(validated == nil ? soft : danger ? Theme.Football.destructive : Theme.primaryDark, in: radius)
        }.disabled(validated == nil).accessibilityIdentifier("football_event_confirm")
    }

    private var ownButton: some View {
        Button {
            kind = own ? .goal : .own
            assisting = false
            resetMode(own ? 1-team : team)
        } label: {
            HStack(spacing: 4) {
                if own { Image(systemName: "checkmark") }
                Text("fb_opponent").font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 0)
                if !own { dot(1-team) }
                Text(own ? tr("cancel") : names[1-team]).font(.subheadline).foregroundStyle(sideInk(1-team))
            }.foregroundStyle(own ? sideInk(actor) : Color.primary).padding(.horizontal, Theme.Inset.control)
                .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(radius)
                .background(own ? sideInk(actor).opacity(0.12) : .clear, in: radius)
                .overlay(radius.strokeBorder(own ? sideInk(actor) : Color.secondary.opacity(0.36), lineWidth: 1))
        }.accessibilityIdentifier("football_kind_OWN_GOAL")
    }

    private func role(_ help: Bool) -> some View {
        let chosen = assisting == help
        let who = help ? helper.player : own ? opponent.player : scorer.player
        let label = own ? names[actor] + " · " + tr("fb_own_player") : tr(help ? "fb_assist" : "fb_scorer")
        return Button { assisting = help } label: {
            HStack(spacing: 8) {
                Text(label).font(.system(size: 15, weight: .semibold)).foregroundStyle(chosen ? Theme.primary : .secondary)
                if let who { playerText(who) }
                else if !own {
                    Text(help ? tr("fb_hint_optional") : keypad ? tr("fb_hint_input") : tr("fb_pick"))
                        .font(.system(size: 15)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, Theme.Inset.badge).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(chosen ? tint : soft, in: UnevenRoundedRectangle(topLeadingRadius: 12,
                    bottomLeadingRadius: chosen ? 0 : 12, bottomTrailingRadius: chosen ? 0 : 12, topTrailingRadius: 12))
                .padding(.bottom, chosen ? 0 : Theme.Inset.small).contentShape(Rectangle())
        }.disabled(help && scorer.player == nil).accessibilityIdentifier(help ? "football_assist" : "football_player")
    }

    private func playerText(_ p: FootballPlayer) -> some View {
        HStack(spacing: 4) {
            if !p.footballNumber.isEmpty { Text("#" + p.footballNumber).foregroundStyle(sideInk(actor)) }
            if !p.id.hasPrefix("shirt:") { Text(p.name) }
        }.font(.system(size: 16, weight: .semibold))
    }

    private func cardMark(_ color: Color, small: Bool = false) -> some View {
        RoundedRectangle(cornerRadius: 2).fill(color).frame(width: small ? 9 : 13, height: small ? 13 : 19)
    }

    private func card(_ value: FootballEvent.Kind) -> some View {
        let color = value == .yellow ? yellowCard : redCard
        let selected = kind == value
        return Button { kind = value } label: {
            HStack {
                cardMark(color)
                Text(value.title).font(.system(size: 16, weight: .semibold))
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(selected ? color.opacity(0.15) : soft, in: radius)
                .overlay(radius.strokeBorder(selected ? color : .clear, lineWidth: 1.5))
        }.accessibilityIdentifier("football_kind_" + value.rawValue).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func teamTab(_ side: Int) -> some View {
        let active = team == side
        return Button {
            if !active { team = side; scorer = FootballPick(); resetMode(side) }
        } label: {
            HStack(spacing: 8) {
                dot(side)
                Text(names[side]).font(.system(size: 17, weight: .bold))
                cardMark(yellowCard, small: true)
                Text("\(report.yellow[side])")
                cardMark(redCard, small: true)
                Text("\(report.red[side])")
                if active { Image(systemName: "checkmark").foregroundStyle(Theme.primary) }
            }.font(.subheadline).padding(.horizontal, Theme.Inset.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(active ? tint : soft, in: UnevenRoundedRectangle(topLeadingRadius: 12,
                    bottomLeadingRadius: active ? 0 : 12, bottomTrailingRadius: active ? 0 : 12, topTrailingRadius: 12))
        }.accessibilityIdentifier("football_team_\(side)").accessibilityAddTraits(active ? .isSelected : [])
            .accessibilityValue("\(report.yellow[side])/\(report.red[side])")
    }

    private func picker(compact: Bool, tight: Bool) -> some View {
        let right = cards ? team != first : assisting
        return VStack(spacing: tight ? 4 : 6) {
            tools
                .frame(height: tight ? 40 : 44)
            if keypad {
                HStack(spacing: 6) {
                    VStack(spacing: 6) {
                        ForEach(0..<2, id: \.self) { row in
                            HStack(spacing: 6) {
                                ForEach(1...5, id: \.self) { col in
                                    digitKey((row * 5 + col) % 10)
                                }
                            }
                        }
                    }
                    erase.frame(width: compact ? 46 : 78)
                }
            } else {
                roster(compact: compact)
            }
        }.padding(tight ? Theme.Inset.small : Theme.sm).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(tint, in: UnevenRoundedRectangle(topLeadingRadius: right ? 12 : 0,
                bottomLeadingRadius: 12, bottomTrailingRadius: 12, topTrailingRadius: right || own ? 0 : 12))
    }

    private var tools: some View {
        HStack(spacing: 7) {
            Button { nickname = ""; adding = true } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                    Text(tr(entry.registered[actor] ? "fb_guest" : "fb_input_name"))
                }.font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.Football.activeText)
                    .padding(.horizontal, Theme.Inset.control).frame(maxHeight: .infinity)
                    .background(Theme.Football.keyAction, in: radius)
                    .overlay(radius.strokeBorder(Theme.Football.keyBorder, lineWidth: 1))
            }.accessibilityIdentifier("football_add_name")
            if keypad && !choices.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(choices) { p in person(p, quick: true) }
                    }
                }.id(choices.first?.id)
            } else {
                Text(keypad ? tr("fb_name_hint") : names[actor] + " · " + String(format: tr("group_member_count_short"), choices.count))
                    .font(.system(size: 14)).foregroundStyle(Theme.Football.hint)
                Spacer(minLength: 0)
            }
            if !keypad || entry.registered[actor] || choices.count > 2 {
                Button { keypad.toggle() } label: {
                    Text(tr(keypad ? "fb_roster" : "fb_number")).font(.system(size: 15, weight: .medium))
                        .padding(.horizontal, Theme.Inset.control).frame(maxHeight: .infinity).background(Theme.Football.activeEntry, in: radius)
                }.accessibilityIdentifier(keypad ? "football_roster" : "football_number")
            }
            if !keypad && selection.player != nil { erase.frame(width: 44) }
        }
    }

    private func digitKey(_ digit: Int) -> some View {
        Button {
            choose(FootballPick(digits: selection.raw + String(digit), roster: choices, other: other))
        } label: {
            Text(String(digit)).font(.system(size: 21, weight: .semibold))
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(soft, in: radius)
        }.disabled(selection.raw.count >= 3).accessibilityIdentifier("football_digit_\(digit)")
    }

    private var erase: some View {
        Button {
            choose(FootballPick(digits: String(selection.raw.dropLast()), roster: choices, other: other))
        } label: {
            Image(systemName: "delete.left.fill").font(.system(size: keypad ? 21 : 17))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(keypad ? Theme.Football.keypad : Theme.Football.keyAction, in: radius)
        }.disabled(selection.player == nil).accessibilityLabel(Text("delete")).accessibilityIdentifier("football_backspace")
    }

    private func roster(compact: Bool) -> some View {
        GeometryReader { geo in
            let capacity = compact ? 4 : 6
            let count = max(choices.count, 1)
            let overflow = count > 12
            let rows = overflow ? 2 : (count + capacity - 1) / capacity
            let columns = overflow ? capacity : (count + rows - 1) / rows
            let gap: CGFloat = compact ? 4 : 6
            let width = max(1, (geo.size.width - (overflow ? 22 : 0) - CGFloat(columns - 1) * gap) / CGFloat(columns))
            let height = max(1, (geo.size.height - CGFloat(rows - 1) * gap) / CGFloat(rows))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: gap) {
                    ForEach(Array(stride(from: 0, to: choices.count, by: columns * rows)), id: \.self) { start in
                        let page = Array(choices.dropFirst(start).prefix(columns * rows))
                        let perRow = (page.count + rows - 1) / rows
                        VStack(alignment: .leading, spacing: gap) {
                            ForEach(0..<rows, id: \.self) { row in
                                HStack(spacing: gap) {
                                    ForEach(Array(page.dropFirst(row * perRow).prefix(perRow))) { p in
                                        person(p).frame(width: width, height: height)
                                    }
                                }.frame(height: height)
                            }
                        }
                    }
                }
            }.scrollDisabled(!overflow).id(choices.first?.id).accessibilityIdentifier("football_roster_grid")
        }
    }

    private func person(_ player: FootballPlayer, quick: Bool = false) -> some View {
        let side: RecordTeam = actor == 0 ? .team1 : .team2
        let row = report.rows.first { $0.team == side && $0.player.id == player.id }
        let disabled = other?.id == player.id || (row?.red ?? 0) > 0
        let picked = selection.player?.id == player.id
        return Button { choose(picked ? FootballPick() : FootballPick(player), advance: !picked) } label: {
            HStack(spacing: 4) {
                playerText(player)
                if let row, row.red > 0 || row.yellow > 0 { cardMark(row.red > 0 ? redCard : yellowCard, small: true) }
            }.padding(.horizontal, quick ? Theme.Inset.control : Theme.Inset.mini)
                .frame(maxWidth: quick ? nil : .infinity, maxHeight: .infinity)
                .background(picked ? Theme.Football.picked : soft, in: radius)
                .overlay(radius.strokeBorder(picked ? Theme.Football.pickedBorder : .clear, lineWidth: 1.5))
        }.disabled(disabled).opacity(disabled ? 0.62 : 1).accessibilityIdentifier("football_roster_\(player.id)")
    }

    private var cleanName: String {
        nickname.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
    }
    private var matched: FootballPlayer? { choices.first { $0.name.lowercased() == cleanName.lowercased() } }
    private var nameError: String? {
        if cleanName.range(of: "^[#＃]?[0-9０-９]+$", options: .regularExpression) != nil { return tr("fb_number") }
        guard let p = matched else { return nil }
        if p.id == other?.id { return tr("fb_different") }
        if report.rows.contains(where: { $0.team == (actor == 0 ? .team1 : .team2) && $0.player.id == p.id && $0.red > 0 }) {
            return tr("fb_out")
        }
        return nil
    }
    private func acceptName() {
        guard adding, !cleanName.isEmpty, nameError == nil else { return }
        let p = matched ?? FootballPlayer(id: "temp:" + cleanName.lowercased(), name: cleanName, number: "")
        if matched == nil {
            lineups[actor].insert(p, at: 0)
            join(actor, p)
        }
        choose(FootballPick(p), advance: true)
        adding = false
    }
    private var namePanel: some View {
        GeometryReader { frame in
            let wide = frame.size.width > 490
            // The immersive scoreboard can keep its full height when the keyboard opens.
            let topAligned = wide && frame.size.height < 540
            ZStack(alignment: topAligned ? .top : .center) {
                Theme.scoreboardDialogScrim.ignoresSafeArea().onTapGesture { adding = false }
                VStack(spacing: 7) {
                    HStack {
                        dot(actor)
                        Text(names[actor] + " · " + tr("fb_guest")).bold()
                        Text(nameError ?? tr("fb_name_note")).font(.footnote).foregroundStyle(nameError == nil ? Color.secondary : Color.red)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if !wide { nameInput }
                    HStack(spacing: 9) {
                        if wide { nameInput }
                        Button { adding = false } label: {
                            Text("cancel").frame(width: 72, height: 44).background(soft, in: radius)
                        }
                        Button(action: acceptName) {
                            Text(tr(matched == nil ? "fb_join" : "confirm")).bold().foregroundStyle(.white)
                                .frame(width: 134, height: 44).background(Theme.primaryDark, in: radius)
                        }.disabled(cleanName.isEmpty || nameError != nil)
                            .opacity(cleanName.isEmpty || nameError != nil ? 0.48 : 1).accessibilityIdentifier("football_name_confirm")
                    }
                }.lineLimit(1).minimumScaleFactor(0.7).buttonStyle(.plain).padding(Theme.Inset.control)
                    .frame(maxWidth: wide ? 582 : 390).background(Theme.scoreboardDialogSurface, in: RoundedRectangle(cornerRadius: 18))
                    .padding(.horizontal, Theme.sm)
                    .padding(.top, topAligned ? min(Theme.Inset.field, max(0, frame.size.height - 96)) : 0)
                    .accessibilityAddTraits(.isModal)
            }.frame(width: frame.size.width, height: frame.size.height)
        }
    }
    private var nameInput: some View {
        TextField(tr("me_profile_display_name_label"), text: $nickname)
            .focused($focused).submitLabel(.done).onSubmit(acceptName)
            .onChange(of: nickname) { _, v in if v.count > 16 { nickname = String(v.prefix(16)) } }
            .padding(.horizontal, Theme.Inset.control).frame(height: 44).background(input, in: radius)
            .overlay(radius.strokeBorder(Theme.primary, lineWidth: 1))
            .accessibilityIdentifier("football_nickname").onAppear { focused = true }
    }
}

struct FootballReportSheet: View {
    let names: [String]
    let scores: [Int]
    let report: FootballReport
    let five: Bool
    let half: Int
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let content = FootballMatchReportView(names: names, scores: scores, report: report, five: five, half: half, latestFirst: true)
        GeometryReader { geo in
            VStack(spacing: 4) {
                HStack {
                    Text("fb_report").font(.headline)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                    }.accessibilityIdentifier("football_report_close").accessibilityLabel(Text("close"))
                }
                if geo.size.width >= 580 && !report.events.isEmpty {
                    HStack(alignment: .top, spacing: 14) {
                        ScrollView { content.table }.frame(width: (geo.size.width - 52) * 0.57)
                        Divider()
                        ScrollView { content.timeline }
                    }
                } else {
                    ScrollView { content.table; content.timeline }
                }
            }.padding(.horizontal, Theme.padding).padding(.vertical, Theme.sm)
        }
        .background(Theme.scoreboardDialogSurface.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
    }
}

struct FootballMatchReportView: View {
    let names: [String]
    let scores: [Int]
    let report: FootballReport
    let five: Bool
    let half: Int
    var showTimeline = true
    var latestFirst = false
    // The export card is 328 pt wide before the outer and inner margins.
    private var statWidth: CGFloat { latestFirst ? 47 : 38 }
    private var cardWidth: CGFloat { latestFirst ? 30 : 22 }
    private let columns = [FootballEvent.Kind.goal.title, NSLocalizedString("fb_assist", comment: ""), FootballEvent.Kind.own.title]
    var table: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(0..<2, id: \.self) { side in
                    let color: Color = side == 0 ? .red : .blue
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(names[side]).font(.subheadline.bold()).lineLimit(1)
                            FootballCards(yellow: report.yellow[side], red: report.red[side])
                        }
                        Spacer(minLength: 2)
                        Text(String(scores[side])).font(.title.bold()).monospacedDigit()
                    }.padding(Theme.Inset.control).background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                }
            }.padding(.bottom, Theme.Inset.small)
            if !report.rows.isEmpty {
                HStack(spacing: 0) {
                    Text("nrec_player").frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(columns, id: \.self) { title in
                        Text(title).minimumScaleFactor(0.72).lineLimit(2).multilineTextAlignment(.center).frame(width: statWidth)
                    }
                    ForEach([false, true], id: \.self) { red in
                        RoundedRectangle(cornerRadius: 2).fill(red ? Color.red : .yellow).frame(width: 9, height: 14)
                            .frame(width: cardWidth).accessibilityLabel(Text(red ? "red_card" : "yellow_card"))
                    }
                }.font(.caption.bold()).foregroundStyle(.secondary).frame(minHeight: 32)
                ForEach(report.rows.indices, id: \.self) { i in
                    let row = report.rows[i]
                    Divider()
                    HStack(spacing: 0) {
                        Capsule().fill(row.team == .team1 ? Color.red : .blue).frame(width: 4, height: 16).padding(.trailing, Theme.Inset.small)
                        Text(row.player.label).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        let values = [row.goals, row.assists, row.own, row.yellow, row.red]
                        ForEach(values.indices, id: \.self) { j in
                            Text(values[j] == 0 ? "–" : String(values[j])).monospacedDigit()
                                .foregroundStyle(values[j] == 0 ? Color.secondary.opacity(0.6) : Color.primary)
                                .frame(width: j < 3 ? statWidth : cardWidth)
                        }
                    }.font(.subheadline.weight(.semibold)).frame(minHeight: 36)
                }
            }
        }
    }

    var timeline: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !report.events.isEmpty {
                Text("nrec_events").font(.subheadline.bold()).padding(.top, Theme.Inset.small)
                ForEach(latestFirst ? Array(report.events.reversed()) : report.events) { action in
                    let time = FootballGoalMinute.label(isFiveAside: five, halfLengthSeconds: half,
                                                        period: action.footballPeriod, elapsedSeconds: action.footballElapsedSeconds)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(time ?? "").font(.caption.bold()).padding(Theme.Inset.compact).frame(minWidth: 38)
                            .background((action.team == .team1 ? Color.red : .blue).opacity(0.12), in: Capsule())
                        Text(FootballText.line(action, names: names)).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("fb_report").font(.headline)
            table
            if showTimeline { timeline }
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("football_report")
    }
}

struct FootballRecordReport: View {
    let record: ScoreboardRecord
    let share: Bool
    var body: some View {
        if record.gameType == .football || record.gameType == .football5v5,
           let actions = record.detailedActions, actions.contains(where: { $0.footballEvent != nil }) {
            let five = record.gameType == .football5v5
            let half = (record.mergedProjectConfiguration["footballHalfLengthSeconds"]?.value as? NSNumber)?.intValue ?? (five ? 1200 : 2700)
            FootballMatchReportView(names: [record.team1Name, record.team2Name],
                scores: [record.team1FinalScore, record.team2FinalScore], report: FootballReport(actions, five: five, half: half), five: five, half: half, showTimeline: share)
                .padding(share ? 0 : Theme.padding)
        }
    }
}

struct FootballCards: View {
    let yellow: Int
    let red: Int
    var body: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1).fill(Color.yellow).frame(width: 9, height: 14)
            Text(String(yellow))
            RoundedRectangle(cornerRadius: 1).fill(Color.red).frame(width: 9, height: 14)
            Text(String(red))
        }.font(.subheadline.bold()).monospacedDigit()
    }
}
