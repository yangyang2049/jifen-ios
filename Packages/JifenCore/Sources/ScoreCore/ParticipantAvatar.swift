import Foundation

/// Avatar source kinds shared with the Android/HarmonyOS clients and the
/// common-data backend. Wire values are lower-case (`asset`, `preset`, `url`).
public enum AvatarKind: String, Codable, CaseIterable, Sendable {
    case asset
    case preset
    case url

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "asset": self = .asset
        case "preset": self = .preset
        case "url": self = .url
        default:
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unknown avatar kind"
            )
        }
    }
}

/// A content reference, never the image bytes themselves.
///
/// `asset` values are lower-case SHA-256 digests of the original JPEG/PNG
/// bytes, matching `common-data/avatars/:sha256` and the private record
/// `nativePayload.extraData.participantAvatars` protocol.
public struct AvatarRef: Codable, Hashable, Sendable {
    public static let maximumValueLength = 512
    private static let sha256Pattern = try! NSRegularExpression(pattern: "^[a-f0-9]{64}$")

    public var kind: AvatarKind
    public var value: String

    public init(kind: AvatarKind, value: String) {
        self.kind = kind
        self.value = value
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decode(AvatarKind.self, forKey: .kind)
        value = try container.decode(String.self, forKey: .value)
    }

    public static func asset(_ sha256: String) -> AvatarRef {
        AvatarRef(kind: .asset, value: sha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    public static func preset(_ id: String) -> AvatarRef {
        AvatarRef(kind: .preset, value: id.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func url(_ url: String) -> AvatarRef {
        AvatarRef(kind: .url, value: url.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public var assetSha256: String? {
        normalized(kind: .asset)?.value
    }

    public var remoteURL: String? {
        guard let value = normalized(kind: .url)?.value,
              value.hasPrefix("/") || value.hasPrefix("https://") else { return nil }
        return value
    }

    public var presetID: String? {
        normalized(kind: .preset)?.value
    }

    public var isValid: Bool { normalized() != nil }

    /// Returns a canonical reference or nil when the value is malformed.
    public func normalized() -> AvatarRef? {
        normalized(kind: kind)
    }

    private func normalized(kind: AvatarKind) -> AvatarRef? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= Self.maximumValueLength else { return nil }
        switch kind {
        case .asset:
            let lower = trimmed.lowercased()
            let range = NSRange(lower.startIndex..<lower.endIndex, in: lower)
            guard Self.sha256Pattern.firstMatch(in: lower, range: range) != nil else { return nil }
            return AvatarRef(kind: .asset, value: lower)
        case .preset:
            guard trimmed.count <= 64 else { return nil }
            return AvatarRef(kind: .preset, value: trimmed)
        case .url:
            guard trimmed.hasPrefix("/") || trimmed.hasPrefix("https://") else { return nil }
            return AvatarRef(kind: .url, value: trimmed)
        }
    }

    /// Cloud fields use `avatarKind`/`avatarValue`; nil means the reference is
    /// not representable and must be omitted rather than persisted as garbage.
    public var cloudFields: (kind: String, value: String)? {
        guard let normalized = normalized() else { return nil }
        return (normalized.kind.rawValue, normalized.value)
    }

    public static func fromCloud(kind: String?, value: String?) -> AvatarRef? {
        guard let kind, let value else { return nil }
        switch kind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "asset": return asset(value).normalized()
        case "preset": return preset(value).normalized()
        case "url": return url(value).normalized()
        default: return nil
        }
    }

    /// Drops blank keys and malformed refs, preserving a deterministic order.
    public static func sanitizeMap(_ raw: [String: AvatarRef]?) -> [String: AvatarRef] {
        guard let raw, !raw.isEmpty else { return [:] }
        var result: [String: AvatarRef] = [:]
        for (key, value) in raw {
            let cleanKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanKey.isEmpty, let cleanValue = value.normalized() else { continue }
            result[cleanKey] = cleanValue
        }
        return result
    }
}

/// Logical seat keys shared by match bindings, record snapshots and the
/// Android private-record protocol. They never identify a screen side.
public enum AvatarSeatKeys {
    public static let left = "left"
    public static let right = "right"
    public static let team1 = "team1"
    public static let team2 = "team2"
    public static let team3 = "team3"
    public static let team4 = "team4"
    public static let redTop = "redTop"
    public static let redBottom = "redBottom"
    public static let redThird = "redThird"
    public static let blueTop = "blueTop"
    public static let blueBottom = "blueBottom"
    public static let blueThird = "blueThird"

    public static func side(firstTeam: Bool) -> String { firstTeam ? left : right }

    public static func doubles(firstTeam: Bool, index: Int) -> String {
        let keys = firstTeam
            ? [redTop, redBottom, redThird]
            : [blueTop, blueBottom, blueThird]
        return keys[min(max(index, 0), keys.count - 1)]
    }

    public static func teamSeat(_ number: Int) -> String { "team\(number)" }
    public static func player(_ index: Int) -> String { "player:\(index)" }
}
