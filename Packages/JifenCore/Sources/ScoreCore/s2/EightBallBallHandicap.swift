import Foundation

// MARK: - Eight-ball ball handicap (independent of rack handicap)

/// 黑八双人抢局「让球」——独立于让局的规则配置（对齐鸿蒙 `eightBallBallHandicap.ts`）。
///
/// 语义：
/// - `front` 前让：定色后从被让方花色中拿走 `count` 颗（1–3），挑选者可为被让方或让球方；
/// - `back` 后让：被让方花色剩 `count` 颗（1–3）时拿走余球；
/// - `frontBack` 前一后一：固定前 1 后 1，不显示数量；保留挑球角色（默认被让方），不覆盖普通模式的数量/挑球人。
///
/// 让球只影响现场展示与判定提示，不改初始比分、让局起始分或完赛判定；8 号球永远不能免打。
public enum EightBallBallHandicapMethod: String, Codable, CaseIterable, Hashable, Sendable {
    case front
    case back
    case frontBack = "front_back"
}

public enum EightBallBallHandicapPicker: String, Codable, CaseIterable, Hashable, Sendable {
    case beneficiary
    case giver
}

/// 被让方（少打球方）的稳定队伍身份。team1 ↔ 逻辑 team0 / 左，team2 ↔ 逻辑 team1 / 右。
public enum EightBallBallHandicapSide: String, Codable, CaseIterable, Hashable, Sendable {
    case team1
    case team2

    public var matchSide: MatchSide {
        self == .team1 ? .left : .right
    }
}

public struct EightBallBallHandicap: Codable, Hashable, Equatable, Sendable {
    public var beneficiary: EightBallBallHandicapSide
    public var method: EightBallBallHandicapMethod
    /// 普通方式 1–3；前一后一固定为 1。
    public var count: Int
    /// 前让/前一后一保存挑球角色；后让不保存。
    public var picker: EightBallBallHandicapPicker?

    public init(
        beneficiary: EightBallBallHandicapSide,
        method: EightBallBallHandicapMethod,
        count: Int,
        picker: EightBallBallHandicapPicker?
    ) {
        self.beneficiary = beneficiary
        self.method = method
        self.count = count
        self.picker = picker
    }
}

/// 归一化：方向（被让方）、方式、数量任一非法/缺失即视为未开启（返回 nil）。
/// 前一后一固定 1 颗；挑球角色旧数据缺失/非法时默认被让方；后让丢弃挑球人。
public enum EightBallBallHandicapNormalizer {
    public static func normalize(
        beneficiaryRaw: String?,
        methodRaw: String?,
        count: Int?,
        pickerRaw: String?
    ) -> EightBallBallHandicap? {
        guard let beneficiary = EightBallBallHandicapSide(rawValue: beneficiaryRaw ?? ""),
              let method = EightBallBallHandicapMethod(rawValue: methodRaw ?? ""),
              let count,
              (1...3).contains(count) else {
            return nil
        }
        switch method {
        case .frontBack:
            guard count == 1 else { return nil }
            let picker = pickerRaw == "giver" ? EightBallBallHandicapPicker.giver : .beneficiary
            return EightBallBallHandicap(beneficiary: beneficiary, method: .frontBack, count: 1, picker: picker)
        case .front:
            let picker = pickerRaw == "giver" ? EightBallBallHandicapPicker.giver : .beneficiary
            return EightBallBallHandicap(beneficiary: beneficiary, method: .front, count: count, picker: picker)
        case .back:
            return EightBallBallHandicap(beneficiary: beneficiary, method: .back, count: count, picker: nil)
        }
    }

    /// 从记录 extraData / 投影字典还原；缺失、非法字段一律按关闭处理。
    public static func normalize(_ dictionary: [String: Any]?) -> EightBallBallHandicap? {
        guard let dictionary else { return nil }
        let count = dictionary["count"] as? Int ?? (dictionary["count"] as? NSNumber)?.intValue
        return normalize(
            beneficiaryRaw: dictionary["beneficiary"] as? String,
            methodRaw: dictionary["method"] as? String,
            count: count,
            pickerRaw: dictionary["picker"] as? String
        )
    }
}
