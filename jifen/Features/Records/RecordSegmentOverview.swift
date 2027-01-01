import RecordCore
import ScoreCore
import SwiftUI

enum RecordSegmentUnit {
    case game, set, tennisSet, quarter
    /// 射箭：每列是一个已完成常规局的环数合计，决胜箭另起一列。
    case archerySet
    /// 软式网球：每列是一局的局末实际分。
    case softTennisGame
    /// 斯诺克：每列是已结算一局的真实台面分。
    case snookerFrame
    /// 黑八：每列只有一个实际完成的球局赢家，没有可比分的数字。
    case eightBallRack

    init?(_ gameType: GameType) {
        switch gameType {
        case .pingpong, .badminton, .pickleball, .squash, .shuttlecock, .foosball: self = .game
        case .volleyball, .airVolleyball, .beachVolleyball: self = .set
        case .tennis, .padel: self = .tennisSet
        case .basketball: self = .quarter
        case .archery: self = .archerySet
        case .softTennis: self = .softTennisGame
        case .snooker: self = .snookerFrame
        case .eightBall: self = .eightBallRack
        default: return nil
        }
    }

    /// 黑八的列只有赢家图标，没有比分数字。
    var showsScores: Bool { self != .eightBallRack }

    /// 射箭的决胜箭是独立一列。
    var hasShootOffColumn: Bool { self == .archerySet }

    func title(_ number: Int) -> String {
        switch self {
        case .game, .set: return String(format: NSLocalizedString("record_recap_set_format", comment: ""), number)
        case .tennisSet: return String(format: NSLocalizedString("record_recap_tennis_set_format", comment: ""), number)
        case .quarter: return String(format: NSLocalizedString("record_recap_period_format", comment: ""), number)
        case .archerySet: return String(format: NSLocalizedString("record_recap_archery_set_format", comment: ""), number)
        case .softTennisGame: return String(format: NSLocalizedString("record_recap_soft_tennis_game_format", comment: ""), number)
        case .snookerFrame: return String(format: NSLocalizedString("record_recap_snooker_frame_format", comment: ""), number)
        case .eightBallRack: return String(format: NSLocalizedString("record_recap_eight_ball_rack_format", comment: ""), number)
        }
    }

    /// 窄屏列头文字。
    func columnLabel(_ number: Int) -> String {
        if self == .quarter { return number <= 4 ? "Q\(number)" : "OT\(number - 4)" }
        return "\(number)"
    }

    /// 射箭决胜箭列的窄屏列头。
    var shootOffShortTitle: String { NSLocalizedString("record_recap_shoot_off_short", comment: "") }

    /// 射箭决胜箭列的完整无障碍名称（英文 Shoot-off）。
    var shootOffAccessibilityTitle: String { NSLocalizedString("record_recap_shoot_off_title", comment: "") }

    /// 黑八赢家列的无障碍读法，例如「第 3 局，乙胜」。
    func eightBallRackTitle(_ number: Int, winner: String) -> String {
        String(format: NSLocalizedString("record_recap_eight_ball_rack_won_format", comment: ""), number, winner)
    }
}

struct RecordSegmentScore: Identifiable, Equatable {
    let id: Int
    let left: Int
    let right: Int
    var winner: RecordTeam?
    /// 黑八只有赢家，胜方那一格显示对勾，另一格留空。
    var winnerOnly: Bool

    init(number: Int, left: Int, right: Int, winner: RecordTeam? = nil, winnerOnly: Bool = false) {
        id = number
        self.left = left
        self.right = right
        self.winnerOnly = winnerOnly
        self.winner = winner ?? (winnerOnly || left == right ? nil : left > right ? .team1 : .team2)
    }

    static func completed(in record: ScoreboardRecord, unit: RecordSegmentUnit) -> [Self] {
        guard unit != .tennisSet || !record.isTennisTiebreakOnly else { return [] }
        switch unit {
        case .archerySet: return archeryResults(in: record).sets
        case .softTennisGame: return softTennisGames(in: record)
        case .snookerFrame: return snookerFrames(in: record)
        case .eightBallRack: return eightBallRacks(in: record)
        default: break
        }

        let allActions = record.detailedActions ?? ScoreboardRecordActionAdapter.actions(for: record)
        let reset = allActions.lastIndex { $0.type == .reset }
        let actions = allActions.dropFirst(reset.map { $0 + 1 } ?? 0)
        if unit == .quarter {
            return quarters(from: actions)
        }

        var completed: [Int: Self] = [:]
        if reset == nil {
            for result in record.setResults ?? [] where result.number > 0 && result.scores.count >= 2 {
                completed[result.number] = Self(number: result.number, left: result.scores[0],
                                                right: result.scores[1], winner: result.winner)
            }
        }
        var nextNumber = 1
        for action in actions where action.type == .setFinished && action.scores.count >= 2 {
            let number = action.setNumber ?? action.gameNumber ?? nextNumber
            guard number > 0 else { continue }
            nextNumber = number + 1
            guard action.scores[0] != 0 || action.scores[1] != 0 else { continue }
            completed[number] = Self(number: number, left: action.scores[0], right: action.scores[1],
                                     winner: action.winner ?? action.team)
        }
        if unit == .game || unit == .set {
            // Some older records clear the scores on the winning point and only increase the set count.
            for (before, after) in zip(actions, actions.dropFirst()) {
                guard after.type == .scoreChanged, after.scores.count >= 2, before.scores.count >= 2,
                      after.scores[0] == 0, after.scores[1] == 0, after.setScores.count >= 2,
                      let team = after.team else { continue }

                let leftSets = after.setScores[0]
                let rightSets = after.setScores[1]
                let number = leftSets + rightSets
                guard number > 0, completed[number] == nil else { continue }
                let leftChange = leftSets - (before.setScores.first ?? 0)
                let rightChange = rightSets - (before.setScores.dropFirst().first ?? 0)
                let delta = after.scoreChange ?? 1
                guard delta > 0 else { continue }

                if leftChange == 1, rightChange == 0, team == .team1 {
                    completed[number] = Self(number: number, left: before.scores[0] + delta,
                                             right: before.scores[1], winner: team)
                } else if leftChange == 0, rightChange == 1, team == .team2 {
                    completed[number] = Self(number: number, left: before.scores[0],
                                             right: before.scores[1] + delta, winner: team)
                }
            }
        }
        return completed.values.sorted { $0.id < $1.id }
    }

    // MARK: - 射箭

    /// 常规局取 `.setFinished` 记录的该局环数合计。
    /// 公共投影可能在状态清零后才取值，因此用同一局的 `.setReady` 结算前环数补齐；
    /// 真实 0:0 的常规局合法，只有存在非零结算前环数时才替换。
    private static func archeryResults(in record: ScoreboardRecord) -> (sets: [Self], shootOff: Self?) {
        let allActions = record.detailedActions ?? ScoreboardRecordActionAdapter.actions(for: record)
        let reset = allActions.lastIndex { $0.type == .reset }
        let actions = Array(allActions.dropFirst(reset.map { $0 + 1 } ?? 0))

        let raw = (record.projectConfiguration?["competitionFormat"] ?? record.extraData?["competitionFormat"])?.value as? String
        let rules = ArcheryMatchRules.forFormat(raw.flatMap(CompetitionFormat.init(rawValue:)))
        let tie = rules.setPointsToWin - 1
        var readySums: [Int: (Int, Int)] = [:]
        var completed: [Int: Self] = [:]
        var shootOff: Self?
        var previousSets = [0, 0]
        for action in actions {
            let before = previousSets
            if action.setScores.count >= 2 { previousSets = Array(action.setScores.prefix(2)) }
            guard let number = action.setNumber, number > 0, action.scores.count >= 2 else { continue }
            if action.operationCode == "archery_set_ready" || action.operationCode == "archery_closest_to_center" {
                readySums[number] = (action.scores[0], action.scores[1])
                continue
            }
            guard action.type == .setFinished, action.operationCode == "archery_set_completed" else { continue }
            var left = action.scores[0]
            var right = action.scores[1]
            if left == 0, right == 0, let ready = readySums.removeValue(forKey: number) {
                left = ready.0
                right = ready.1
            }
            let winner = action.winner ?? action.team
            let decisiveTotal = previousSets == [tie + 1, tie] || previousSets == [tie, tie + 1]
            if before == [tie, tie], decisiveTotal, (0...10).contains(left), (0...10).contains(right), left + right > 0 {
                shootOff = Self(number: number, left: left, right: right, winner: winner)
            } else if number <= tie {
                completed[number] = Self(number: number, left: left, right: right, winner: left == right ? nil : winner)
            }
        }
        // 缺失局兜底：只采用身份明确（带 winner）的 `setResults` 段。
        if reset == nil {
            for result in record.setResults ?? [] where (1...tie).contains(result.number) && result.scores.count >= 2 {
                guard completed[result.number] == nil, shootOff?.id != result.number, let winner = result.winner else { continue }
                completed[result.number] = Self(number: result.number, left: result.scores[0],
                                                right: result.scores[1], winner: winner)
            }
        }
        return (completed.values.sorted { $0.id < $1.id }, shootOff)
    }

    /// 决胜箭列：只有常规局打平 之后真正完成的那一次决胜箭才出现。
    /// 多轮重射只在原复盘保留事件，这里只取最终判胜的一次。
    static func archeryShootOff(in record: ScoreboardRecord) -> RecordSegmentScore? {
        archeryResults(in: record).shootOff
    }

    // MARK: - 软式网球

    /// 每列是一局的局末实际分（5:3、决胜局 7:5）。`game_completed` 在清零前记录了
    /// 局内终值；旧记录只有累计赢局时无法还原，直接留空。
    private static func softTennisGames(in record: ScoreboardRecord) -> [Self] {
        guard record.gameType == .softTennis else { return [] }
        let allActions = record.detailedActions ?? ScoreboardRecordActionAdapter.actions(for: record)
        let reset = allActions.lastIndex { $0.type == .reset }
        let actions = Array(allActions.dropFirst(reset.map { $0 + 1 } ?? 0))
        var result: [Int: Self] = [:]
        for action in actions {
            guard action.operationCode == "soft_tennis_game_end", action.scores.count >= 2,
                  let number = action.gameNumber, number > 0 else { continue }
            let left = action.scores[0]
            let right = action.scores[1]
            // 清零后写入的 0:0 不是局末快照，不能当成分数。
            guard left + right > 0 else { continue }
            result[number] = Self(number: number, left: left, right: right, winner: action.winner ?? action.team)
        }
        return result.values.sorted { $0.id < $1.id }
    }

    // MARK: - 斯诺克

    /// 每列是已结算一局的真实台面分。手动认输/判胜时以明确结算赢家为准。
    private static func snookerFrames(in record: ScoreboardRecord) -> [Self] {
        guard record.gameType == .snooker else { return [] }
        let allActions = record.detailedActions ?? ScoreboardRecordActionAdapter.actions(for: record)
        let reset = allActions.lastIndex { $0.type == .reset }
        let actions = Array(allActions.dropFirst(reset.map { $0 + 1 } ?? 0))
        var result: [Int: Self] = [:]
        for action in actions where action.type == .setFinished && action.scores.count >= 2 {
            guard let number = action.roundNumber ?? action.setNumber, number > 0 else { continue }
            let left = action.scores[0]
            let right = action.scores[1]
            let winner = action.winner ?? action.team ?? (left == right ? nil : left > right ? .team1 : .team2)
            result[number] = Self(number: number, left: left, right: right, winner: winner)
        }
        return result.values.sorted { $0.id < $1.id }
    }

    // MARK: - 黑八

    /// 每个实际完成的球局只展示赢家。让局、手改比分、进球事件和未打完的一局都不生成列。
    private static func eightBallRacks(in record: ScoreboardRecord) -> [Self] {
        guard record.gameType == .eightBall else { return [] }
        let allActions = record.detailedActions ?? ScoreboardRecordActionAdapter.actions(for: record)
        let reset = allActions.lastIndex { $0.type == .reset }
        let actions = Array(allActions.dropFirst(reset.map { $0 + 1 } ?? 0))
        var result: [Self] = []
        var number = 0
        for action in actions where action.operationCode == "eight_ball_rack" {
            guard let winner = action.team ?? action.winner else { continue }
            number += 1
            result.append(Self(number: number, left: 0, right: 0, winner: winner, winnerOnly: true))
        }
        return result
    }

    private static func quarters(from actions: ArraySlice<DetailedScoreAction>) -> [Self] {
        let firstClockBoundary = actions.firstIndex { $0.operationCode == "basketball_period_end" }
        let boundaries: [Self] = actions.enumerated().compactMap { offset, action in
            if action.operationCode != "basketball_period_end" {
                guard action.type == .periodFinished,
                      actions.startIndex + offset < (firstClockBoundary ?? actions.endIndex) else { return nil }
            }
            guard let number = action.periodNumber, number > 0, action.scores.count >= 2 else { return nil }
            return .init(number: number, left: action.scores[0], right: action.scores[1])
        }
        var previous = Self(number: 0, left: 0, right: 0)
        var result: [Self] = []
        for (index, recorded) in boundaries.enumerated() {
            if recorded.id < 5, index + 1 < boundaries.count, boundaries[index + 1].id == recorded.id { continue }
            let number = recorded.id == 5 && previous.id >= 5 ? previous.id + 1 : recorded.id
            guard number > previous.id else { break }
            if number == previous.id + 1, recorded.left >= previous.left, recorded.right >= previous.right {
                result.append(.init(number: number, left: recorded.left - previous.left, right: recorded.right - previous.right))
            }
            previous = .init(number: number, left: recorded.left, right: recorded.right)
        }
        return result
    }
}

struct RecordSegmentOverview: View {
    let scores: [RecordSegmentScore]
    let unit: RecordSegmentUnit
    let team1: String
    let team2: String
    var team1Lines: [String] = []
    var team2Lines: [String] = []
    var isShare: Bool
    /// 射箭决胜箭列；nil 表示没有独立的决胜箭结果。
    var shootOff: RecordSegmentScore?
    @State private var expanded = false

    private var columnCount: Int {
        let digits = scores.reduce(2) { max($0, String($1.left).count, String($1.right).count) }
        return max(1, min(7, scores.count + (shootOff == nil ? 0 : 1), 18 / digits))
    }

    var body: some View {
        let canExpand = !isShare && scores.count > 14
        let shown = canExpand && !expanded ? Array(scores.prefix(columnCount)) : scores
        VStack(spacing: 6) {
            if shown.isEmpty, shootOff != nil { group([], withShootOff: true) }
            ForEach(Array(stride(from: 0, to: shown.count, by: columnCount)), id: \.self) { start in
                group(Array(shown[start..<min(start + columnCount, shown.count)]),
                      withShootOff: shootOff != nil && start + columnCount >= shown.count)
            }
            if canExpand {
                Button(expanded ? NSLocalizedString("sync_intro_collapse", comment: "") :
                       NSLocalizedString("sync_intro_expand", comment: "")) { expanded.toggle() }
                    .font(.caption)
                    .frame(minHeight: 36)
            }
        }
        .padding(.horizontal, Theme.sm)
        .padding(.vertical, 5)
        .background(Theme.backgroundColor, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityIdentifier("record_segment_scores")
    }

    private func group(_ scores: [RecordSegmentScore], withShootOff: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: 62, height: 1).accessibilityHidden(true)
                ForEach(scores) { score in
                    Text(unit.columnLabel(score.id))
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(Theme.helperText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(unit.title(score.id))
                }
                if withShootOff, shootOff != nil {
                    Text(unit.shootOffShortTitle)
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(Theme.helperText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(unit.shootOffAccessibilityTitle)
                        .accessibilityIdentifier("record_segment_shoot_off_header")
                }
                emptyColumns(after: scores, withShootOff: withShootOff)
            }
            .padding(.vertical, Theme.xs)
            Divider()
            scoreRow(team1, lines: team1Lines, team: .team1, scores: scores, shootOff: withShootOff ? shootOff : nil)
            Divider()
            scoreRow(team2, lines: team2Lines, team: .team2, scores: scores, shootOff: withShootOff ? shootOff : nil)
        }
    }

    private func scoreRow(_ name: String, lines: [String], team: RecordTeam, scores: [RecordSegmentScore],
                          shootOff: RecordSegmentScore?) -> some View {
        let resolvedLines = lines.isEmpty ? [name] : lines
        return HStack(spacing: 0) {
            Group {
                if resolvedLines.count == 2 {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(resolvedLines[0]).lineLimit(1).minimumScaleFactor(0.8)
                        Text(resolvedLines[1]).lineLimit(1).minimumScaleFactor(0.8)
                    }
                } else {
                    Text(name).lineLimit(2)
                }
            }
            .font(.caption)
            .padding(.trailing, Theme.xs)
            .frame(width: 62, alignment: .leading)
            ForEach(scores) { score in
                cell(score, team: team)
            }
            if let shootOff {
                cell(shootOff, team: team)
            }
            emptyColumns(after: scores, withShootOff: shootOff != nil)
        }
        .padding(.vertical, Theme.xs)
    }

    @ViewBuilder
    private func cell(_ score: RecordSegmentScore, team: RecordTeam) -> some View {
        if score.winnerOnly {
            Group {
                if score.winner == team {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.positiveText)
                } else {
                    Color.clear.frame(height: 1)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityHidden(score.winner != team)
            .accessibilityLabel(unit.eightBallRackTitle(score.id, winner: team == .team1 ? team1 : team2))
        } else {
            Text(String(team == .team1 ? score.left : score.right))
                .font(.system(size: 13, weight: score.winner == team ? .bold : .regular).monospacedDigit())
                .foregroundStyle(score.winner == team ? Theme.positiveText : Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.70)
                .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func emptyColumns(after scores: [RecordSegmentScore], withShootOff: Bool) -> some View {
        let used = scores.count + (withShootOff ? 1 : 0)
        ForEach(used..<max(used, columnCount), id: \.self) { _ in
            Color.clear.frame(height: 1).frame(maxWidth: .infinity).accessibilityHidden(true)
        }
    }
}
