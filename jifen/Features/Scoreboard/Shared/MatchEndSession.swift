import Foundation
import PersistenceCore
import RecordCore
import ScoreCore
import SessionCore

/// 统一结束比赛弹窗的选项，对齐鸿蒙 `MatchEndSession.ts`。
enum MatchEndChoice: String, CaseIterable, Sendable {
    /// 提前结束并保存 / 结算并保存 / 结束并保存（训练、系列赛）
    case save
    /// 保存进度并退出：保留实时会话草稿，不显示在首页，可从记录页续赛
    case pause
    /// 结束并丢弃：清除实时会话草稿，不生成正式记录
    case discard
    /// 多人轮次：仅保存已完成轮次
    case saveCompleted
}

/// 结束方式分类，决定弹窗文案与是否标记提前结束。
enum MatchEndKind: String, Sendable {
    /// 无固定完赛条件，按累计比分结算
    case free
    /// 有固定完赛条件，提前结束保留比分与流水但不判定胜者
    case target
    /// 系列赛（掼蛋 / 升级 / UNO）
    case series
    /// 多人轮次（当前轮待确认）
    case round
    /// 训练（投篮 / 射门）
    case training
    /// 裁判/联动等仅确认终场
    case referee
}

/// 结束比赛共享层：类型映射、提前结束记录兼容、暂停隐藏首页、丢弃清草稿。
/// 新板接入接口见各函数注释；UI 见 `MatchEndDialog.swift`。
enum MatchEndSession {
    static let endedEarlyKey = "endedEarly"
    /// 草稿正式归档但没有明确胜者时写入，避免按分差推断出“胜者”。
    static let winnerSuppressedKey = "winnerSuppressed"

    // MARK: - Kind 映射

    static func kind(for gameType: GameType) -> MatchEndKind {
        switch gameType {
        case .simpleScore, .doudizhu, .multiScoreboard, .nineBall, .mahjong:
            return .free
        case .guandan, .shengji, .uno:
            return .series
        case .basketballTraining, .footballShootingTraining:
            return .training
        default:
            return .target
        }
    }

    static func kind(for record: ScoreboardRecord) -> MatchEndKind {
        let config = record.mergedProjectConfiguration
        switch record.gameType {
        case .billiards:
            return intValue(config["maxSets"]) > 0 ? .target : .free
        case .eightBall:
            // 三人黑八 / 三人车轮战按名次累计结算，不要求抢局完赛。
            if config["threeEight"] != nil || config["billiardsRotation"] != nil { return .free }
            return .target
        default:
            return kind(for: record.gameType)
        }
    }

    private static func intValue(_ value: AnyCodable?) -> Int {
        if let int = value?.value as? Int { return int }
        if let double = value?.value as? Double { return Int(double) }
        if let string = value?.value as? String { return Int(string) ?? 0 }
        return 0
    }

    // MARK: - 进度判定与草稿生命周期

    /// 是否存在真实、可续赛的比赛进展。损坏的快照按“有进展”处理，避免误删。
    static func hasProgress(
        sessionID: UUID,
        rootURL: URL = ResumeSessionRepository.defaultRootURL()
    ) -> Bool {
        guard let envelope = try? ResumeSessionRepository.loadEnvelope(
            sessionId: sessionID,
            rootURL: rootURL
        ) else { return false }
        do {
            return try AbandonedResumeRecordBuilder.build(
                envelope: envelope,
                abandonedAt: Date()
            ) != nil
        } catch {
            return true
        }
    }

    static func isHiddenFromHome(
        sessionID: UUID,
        rootURL: URL = ResumeSessionRepository.defaultRootURL()
    ) -> Bool {
        (try? ResumeSessionRepository.loadEnvelope(
            sessionId: sessionID,
            rootURL: rootURL
        ))?.hiddenFromHome == true
    }

    /// 保存进度并退出：把实时会话标记为不显示在首页（保留记录页草稿与续赛），
    /// 调用方需先等待本板最新快照落盘，再调用本方法并退出页面。
    @MainActor
    static func pause(
        sessionID: UUID,
        rootURL: URL = ResumeSessionRepository.defaultRootURL()
    ) async throws {
        let marked = try await ResumeSessionRepository(rootURL: rootURL)
            .markHiddenFromHome(sessionId: sessionID)
        guard marked else { throw CocoaError(.fileNoSuchFile) }
    }

    /// 结束并丢弃：清除实时会话草稿（含草稿笔记），不写入正式记录。
    static func discard(
        sessionID: UUID,
        rootURL: URL = ResumeSessionRepository.defaultRootURL()
    ) async throws {
        let recordID = ManualResumeSessionStore.recordID(for: sessionID, rootURL: rootURL)
        try await ResumeSessionRepository(rootURL: rootURL).remove(sessionId: sessionID)
        ScoreboardRecordManager.shared.discardDraftAnnotations(id: sessionID.uuidString)
        if let recordID, recordID != sessionID.uuidString {
            ScoreboardRecordManager.shared.discardDraftAnnotations(id: recordID)
        }
    }

    // MARK: - 记录兼容（提前结束 / 累计结算）

    /// 写入 `extraData.endedEarly = true` 并清除胜者：提前结束只保留比分与流水。
    static func applyingEarlyFinish(_ record: ScoreboardRecord) -> ScoreboardRecord {
        var result = record
        var extra = result.extraData ?? [:]
        extra[endedEarlyKey] = AnyCodable(true)
        if extra["winnerPlayerIds"] != nil {
            extra["winnerPlayerIds"] = AnyCodable([Int]())
        }
        if var rabbit = extra["rabbit"]?.value as? [String: Any] {
            rabbit["winnerPlayerIds"] = [Int]()
            if (rabbit["endedReason"] as? String) == nil || (rabbit["endedReason"] as? String) == "none" {
                rabbit["endedReason"] = "early"
            }
            extra["rabbit"] = AnyCodable(rabbit)
        }
        if var douniu = extra["douniu"]?.value as? [String: Any] {
            douniu["winnerPlayerIds"] = [Int]()
            douniu["endReason"] = "early"
            extra["douniu"] = AnyCodable(douniu)
        }
        result.extraData = extra
        result.winner = nil
        result.winnerIdentity = nil
        return result
    }

    /// 统一收尾：目标型项目提前结束时标记 endedEarly 且不判定胜者；
    /// 累计型项目按当前比分结算唯一领先者。其余类型沿用既有规则。
    static func finalizedRecordForSave(
        _ record: ScoreboardRecord,
        early: Bool
    ) -> ScoreboardRecord {
        switch kind(for: record) {
        case .target:
            return early ? applyingEarlyFinish(record) : record
        case .free:
            return settledFreeWinner(record)
        case .series, .round, .training, .referee:
            return record
        }
    }

    /// 把记录页里的草稿正式归档：补齐结束时间/时长与终场动作，再按类型收尾。
    static func formalizedDraftRecord(
        _ record: ScoreboardRecord,
        endTime: Date = Date()
    ) -> ScoreboardRecord {
        var result = record
        result.endTime = endTime
        result.duration = max(0, endTime.timeIntervalSince(record.startTime))
        result.status = .finished
        let kind = kind(for: result)
        result = finalizedRecordForSave(result, early: true)
        if kind != .free,
           result.winnerIdentity == nil,
           (result.winner ?? "").isEmpty {
            var extra = result.extraData ?? [:]
            extra[winnerSuppressedKey] = AnyCodable(true)
            result.extraData = extra
        }
        if var detailed = result.detailedActions,
           !detailed.isEmpty,
           detailed.last?.type != .matchFinished {
            var setScores: [Int] = []
            if let leftSets = result.team1SetScore { setScores.append(leftSets) }
            if let rightSets = result.team2SetScore { setScores.append(rightSets) }
            detailed.append(DetailedScoreAction(
                type: .matchFinished,
                epochMilliseconds: Int64(endTime.timeIntervalSince1970 * 1_000),
                scores: [result.team1FinalScore, result.team2FinalScore],
                setScores: setScores,
                winner: result.winnerIdentity?.recordTeam
            ))
            result.detailedActions = detailed
        }
        return result
    }

    private static func settledFreeWinner(_ record: ScoreboardRecord) -> ScoreboardRecord {
        var result = record
        // 麻将摘要的 team1/team2 仅表示头两个座位，不能据此判定胜者；排名统一由 RecordStandings 计算。
        if result.gameType == .mahjong {
            result.winnerIdentity = nil
            result.winner = nil
            return result
        }
        let participants = result.displayParticipants
        if !participants.isEmpty {
            let scores = participants.map(\.score)
            guard let top = scores.max() else { return result }
            let leaders = scores.indices.filter { scores[$0] == top }
            if leaders.count == 1 {
                let identity = ScoreboardWinnerIdentity.participant(index: leaders[0])
                result.winnerIdentity = identity
                result.winner = identity.legacyToken
            } else if leaders.count == scores.count {
                result.winnerIdentity = nil
                result.winner = nil
            }
            return result
        }
        if result.team1FinalScore != result.team2FinalScore {
            let identity: ScoreboardWinnerIdentity =
                result.team1FinalScore > result.team2FinalScore ? .team(.team0) : .team(.team1)
            result.winnerIdentity = identity
            result.winner = identity.legacyToken
        } else {
            result.winnerIdentity = nil
            result.winner = nil
        }
        return result
    }
}