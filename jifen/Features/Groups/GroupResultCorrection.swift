import Foundation

/// 已生效赛果原地更正（PATCH /api/groups/:groupId/results/:resultId）的请求体。
/// 服务端用 strict schema：球类只接受 `setScore` / `sets`，台球 v2 只接受 `result`；
/// 可选字段为 nil 时由 Codable 自动省略，不会把 null 写进请求。
nonisolated struct GroupResultCorrectionBody: Codable, Sendable, Equatable {
    var setScore: GroupScore? = nil
    var sets: [GroupScore]? = nil
    var result: GroupBilliardsResult? = nil
}

/// 更正入口的纯逻辑：入口判定、请求体构造、缓存替换。
/// 权限以服务端 `canEditScore` 为唯一依据；训练组不在这里推断教练身份。
nonisolated enum GroupResultCorrection {
    static func isAvailable(groupActive: Bool, writable: Bool, authenticated: Bool, status: String, canEditScore: Bool?) -> Bool {
        groupActive && writable && authenticated && status == "confirmed" && canEditScore == true
    }

    /// 球类 v1：只有已生效赛果可更正；旧数据缺少 rules 时本机无法复核比分，入口收起。
    static func isAvailable(_ result: GroupResult, groupActive: Bool, writable: Bool, authenticated: Bool) -> Bool {
        isAvailable(groupActive: groupActive, writable: writable, authenticated: authenticated,
                    status: result.status, canEditScore: result.canEditScore)
            && result.billiards == nil && result.rules != nil
    }

    /// 台球 v2：只改已有计分结果，规则、场次、时间、阵容沿用服务端快照。
    static func isAvailable(_ row: GroupBilliardsRow, groupActive: Bool, writable: Bool, authenticated: Bool) -> Bool {
        isAvailable(groupActive: groupActive, writable: writable, authenticated: authenticated,
                    status: row.status, canEditScore: row.canEditScore)
    }

    static func body(score: GroupScore, sets: [GroupScore]?) -> GroupResultCorrectionBody {
        .init(setScore: score, sets: sets?.isEmpty == true ? nil : sets)
    }

    static func body(billiards result: GroupBilliardsResult) -> GroupResultCorrectionBody {
        .init(result: result)
    }

    /// 同一赛果在详情 / 记录缓存中原地替换；找不到时原样返回。
    static func replacing(_ updated: GroupResult, in rows: [GroupResult]) -> [GroupResult] {
        guard let index = rows.firstIndex(where: { $0.id == updated.id }) else { return rows }
        var next = rows
        next[index] = updated
        return next
    }

    /// 台球 v2 逐局明细：比分没变就保留原 frames；比分变了旧 frames 必然对不上，交给服务端按无明细处理。
    static func frames(keeping existing: [GroupScore]?, score: GroupScore) -> [GroupScore]? {
        guard let existing, !existing.isEmpty else { return nil }
        var a = 0, b = 0
        for frame in existing { if frame.a > frame.b { a += 1 } else if frame.b > frame.a { b += 1 } }
        return a == score.a && b == score.b ? existing : nil
    }
}
