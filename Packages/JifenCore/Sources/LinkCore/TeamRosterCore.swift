import Foundation

// MARK: - Team Roster Models (aligned with HarmonyOS teamRoster.ts & Android TeamRosterParser.kt)

public enum TeamPlayerRole: String, Codable, Hashable, CaseIterable, Sendable {
    case none = ""
    case captain = "C"
    case goalkeeper = "GK"

    public static func parse(_ raw: String?) -> TeamPlayerRole {
        guard let raw else { return .none }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .none }
        switch trimmed.lowercased() {
        case "c", "队长", "隊長":
            return .captain
        case "gk", "门将", "守门员", "門將", "守門員":
            return .goalkeeper
        default:
            return .none
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .none
            return
        }
        let raw = try container.decode(String.self)
        self = TeamPlayerRole.parse(raw)
    }
}

public struct TeamPlayer: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var number: String
    public var role: TeamPlayerRole

    public init(
        id: String,
        name: String,
        number: String = "",
        role: TeamPlayerRole = .none
    ) {
        self.id = id
        self.name = name
        self.number = number
        self.role = role
    }

    public var displayLabel: String {
        number.isEmpty ? name : "#\(number) \(name)"
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case number
        case role
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.number = try container.decodeIfPresent(String.self, forKey: .number) ?? ""
        if let decodedRole = try? container.decodeIfPresent(TeamPlayerRole.self, forKey: .role) {
            self.role = decodedRole
        } else if let rawRole = try? container.decodeIfPresent(String.self, forKey: .role) {
            self.role = TeamPlayerRole.parse(rawRole)
        } else {
            self.role = .none
        }
    }
}

public struct SavedTeamEntry: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var players: [TeamPlayer]
    public var playersUpdatedAt: Int64
    public var playersOwnerId: String?

    public init(
        id: String,
        name: String,
        players: [TeamPlayer] = [],
        playersUpdatedAt: Int64 = 0,
        playersOwnerId: String? = nil
    ) {
        self.id = id
        self.name = name
        self.players = players
        self.playersUpdatedAt = playersUpdatedAt
        self.playersOwnerId = playersOwnerId
    }
}

public struct RosterParseResult: Equatable, Sendable {
    public var players: [TeamPlayer]
    public var skipped: Int

    public init(players: [TeamPlayer], skipped: Int) {
        self.players = players
        self.skipped = skipped
    }
}

public struct ResolvedRoster: Equatable, Sendable {
    public var players: [TeamPlayer]?
    public var playersUpdatedAt: Int64?

    public init(players: [TeamPlayer]? = nil, playersUpdatedAt: Int64? = nil) {
        self.players = players
        self.playersUpdatedAt = playersUpdatedAt
    }
}

// MARK: - Team Roster Rules

public enum TeamRosterRules {
    public static let maxTeamPlayers = 30
    public static let maxRosterInputLength = 16_384
    public static let maxPlayerNameLength = 16
    public static let maxPlayerNumberLength = 3
    public static let maxPlayerIDLength = 36
    public static let maxCommonNameLength = 24
    public static let defaultCsvHeader = "\u{FEFF}背号,姓名,位置\n"

    private static let whitespaceControlRegex = try! NSRegularExpression(
        pattern: "[\\s\\u0000-\\u001f\\u007f-\\u009f]+",
        options: []
    )
    private static let jielongPrefixRegex = try! NSRegularExpression(
        pattern: "^\\d+[.、)）]\\s*",
        options: []
    )
    private static let headerCol0Regex = try! NSRegularExpression(
        pattern: "^(背号|背號|球衣号|球衣號|号码|號碼|number|no)$",
        options: [.caseInsensitive]
    )
    private static let headerCol1Regex = try! NSRegularExpression(
        pattern: "^(姓名|名字|球员|球員|name)$",
        options: [.caseInsensitive]
    )
    private static let csvNumColRegex = try! NSRegularExpression(
        pattern: "^#?\\d{0,3}$",
        options: []
    )
    private static let leadingNumberRegex = try! NSRegularExpression(
        pattern: "^#?(\\d{1,3})\\s+(.+)$",
        options: []
    )
    private static let trailingRoleRegex = try! NSRegularExpression(
        pattern: "(门将|守门员|門將|守門員|队长|隊長|\\bGK|\\bC)$",
        options: [.caseInsensitive]
    )

    // JavaScript and Android enforce limits in UTF-16 code units. Never split a grapheme.
    private static func limited(_ text: String, to limit: Int) -> String {
        var result = ""
        var remaining = limit
        for character in text {
            remaining -= String(character).utf16.count
            guard remaining >= 0 else { break }
            result.append(character)
        }
        return result
    }

    public static func sanitizePlayerName(_ raw: String) -> String {
        let range = NSRange(raw.startIndex..<raw.endIndex, in: raw)
        let collapsed = whitespaceControlRegex.stringByReplacingMatches(
            in: raw,
            options: [],
            range: range,
            withTemplate: " "
        )
        let trimmed = collapsed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return limited(trimmed, to: maxPlayerNameLength).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func sanitizePlayerNumber(_ raw: String) -> String {
        let digits = raw.unicodeScalars.filter { $0.value >= 48 && $0.value <= 57 }
        return String(String.UnicodeScalarView(digits).prefix(maxPlayerNumberLength))
    }

    public static func parseRole(_ raw: String?) -> TeamPlayerRole {
        TeamPlayerRole.parse(raw)
    }

    public static func normalizedPlayerKey(_ raw: String) -> String {
        sanitizePlayerName(raw).lowercased()
    }

    /// Normalizes a roster: sanitizes fields, deduplicates by lowercased name,
    /// repairs missing/duplicate IDs deterministically (`p_1`, `p_2`, ...),
    /// and caps at `maxTeamPlayers` (30).
    public static func normalizePlayers(_ players: [TeamPlayer]) -> [TeamPlayer] {
        var result: [TeamPlayer] = []
        var seenNames = Set<String>()
        var seenIDs = Set<String>()

        for item in players {
            let name = sanitizePlayerName(item.name)
            guard !name.isEmpty else { continue }
            let key = name.lowercased()
            guard seenNames.insert(key).inserted else { continue }

            var suffix = result.count + 1
            var id = limited(item.id.trimmingCharacters(in: .whitespacesAndNewlines), to: maxPlayerIDLength)
            while id.isEmpty || seenIDs.contains(id) {
                id = "p_\(suffix)"
                suffix += 1
            }
            seenIDs.insert(id)

            result.append(
                TeamPlayer(
                    id: id,
                    name: name,
                    number: sanitizePlayerNumber(item.number),
                    role: item.role
                )
            )
            if result.count == maxTeamPlayers {
                break
            }
        }
        return result
    }

    /// Independent-clock roster resolution matching HarmonyOS `resolveRoster`
    /// and backend/Android conflict semantics:
    /// - Omitted fields on older clients preserve existing roster.
    /// - Explicit clear (`players == []`, `playersUpdatedAt > 0`) wins over older
    ///   or same-millisecond non-empty rosters.
    public static func resolveRoster(
        incomingPlayers: [TeamPlayer]?,
        incomingPlayersUpdatedAt: Int64?,
        recordUpdatedAt: Int64,
        previousPlayers: [TeamPlayer]? = nil,
        previousPlayersUpdatedAt: Int64? = nil
    ) -> ResolvedRoster {
        let players = incomingPlayers.map(normalizePlayers) ?? []
        let incomingStamp = incomingPlayersUpdatedAt ?? 0
        let stamp: Int64 = incomingStamp > 0 ? incomingStamp : (!players.isEmpty ? recordUpdatedAt : 0)
        let oldStamp = previousPlayersUpdatedAt ?? 0
        let previousIsEmpty = previousPlayers?.isEmpty ?? true

        if stamp <= 0 || oldStamp > stamp || (oldStamp == stamp && previousIsEmpty) {
            if oldStamp > 0 {
                return ResolvedRoster(
                    players: previousPlayers ?? [],
                    playersUpdatedAt: oldStamp
                )
            }
            return ResolvedRoster(players: nil, playersUpdatedAt: nil)
        }
        return ResolvedRoster(players: players, playersUpdatedAt: stamp)
    }

    public static func matchesTeam(name: String, players: [TeamPlayer], query: String) -> Bool {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return true }
        if name.lowercased().contains(key) {
            return true
        }
        return players.contains { player in
            player.name.lowercased().contains(key) || player.number.contains(key)
        }
    }

    public static func sortRoster(_ players: [TeamPlayer]) -> [TeamPlayer] {
        players.sorted { lhs, rhs in
            let leftNum = Int(lhs.number) ?? 1000
            let rightNum = Int(rhs.number) ?? 1000
            if leftNum != rightNum {
                return leftNum < rightNum
            }
            return lhs.name.lowercased().localizedCompare(rhs.name.lowercased()) == .orderedAscending
        }
    }

    public static func splitCsvColumns(_ line: String) -> [String] {
        var columns: [String] = []
        var cell = ""
        var quoted = false
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if quoted && ch == "\"" && i + 1 < chars.count && chars[i + 1] == "\"" {
                cell.append("\"")
                i += 2
                continue
            } else if ch == "\"" && (quoted || cell.trimmingCharacters(in: .whitespaces).isEmpty) {
                quoted.toggle()
            } else if !quoted && (ch == "," || ch == "，" || ch == "\t") {
                columns.append(cell.trimmingCharacters(in: .whitespaces))
                cell = ""
            } else {
                cell.append(ch)
            }
            i += 1
        }
        columns.append(cell.trimmingCharacters(in: .whitespaces))
        return columns
    }

    /// Parses free-form, jielong, or CSV roster text. Each preview item gets a
    /// stable unique ID (the lowercased player name) so edits and removals in
    /// preview do not shift identity.
    public static func parseRoster(_ text: String, existing: [TeamPlayer] = []) -> RosterParseResult {
        var seen = Set(existing.map { normalizedPlayerKey($0.name) }.filter { !$0.isEmpty })
        var players: [TeamPlayer] = []
        var skipped = 0

        func push(nameText: String, numberText: String, roleText: String) {
            let name = sanitizePlayerName(nameText)
            guard !name.isEmpty else { return }
            let key = name.lowercased()
            if seen.contains(key) {
                skipped += 1
                return
            }
            seen.insert(key)
            players.append(
                TeamPlayer(
                    id: key,
                    name: name,
                    number: sanitizePlayerNumber(numberText),
                    role: parseRole(roleText)
                )
            )
        }

        let normalizedNewlines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        for rawLine in normalizedNewlines.components(separatedBy: "\n") {
            let withoutBom = rawLine.hasPrefix("\u{FEFF}") ? String(rawLine.dropFirst()) : rawLine
            let trimmedSpaces = withoutBom.trimmingCharacters(in: CharacterSet(charactersIn: " "))
            let line = stripJielongPrefix(trimmedSpaces)
            guard !line.isEmpty else { continue }

            let cols = splitCsvColumns(line)
            if cols.count >= 2 &&
                matchesEntire(headerCol0Regex, cols[0]) &&
                matchesEntire(headerCol1Regex, cols[1]) {
                continue
            }

            if (cols.count == 2 || cols.count == 3) &&
                matchesEntire(csvNumColRegex, cols[0]) &&
                !cols[1].isEmpty &&
                (cols.count < 3 || cols[2].isEmpty || parseRole(cols[2]) != .none) &&
                (!cols[0].isEmpty || cols.count == 3) {
                push(
                    nameText: cols[1],
                    numberText: cols[0],
                    roleText: cols.count == 3 ? cols[2] : ""
                )
                continue
            }

            for col in cols {
                let parts = col.components(separatedBy: CharacterSet(charactersIn: "、;；"))
                for part in parts {
                    let seg = stripJielongPrefix(part.trimmingCharacters(in: .whitespacesAndNewlines))
                    guard !seg.isEmpty else { continue }

                    let numberText: String
                    let value: String
                    if let lead = firstMatch(leadingNumberRegex, in: seg),
                       let numRange = Range(lead.range(at: 1), in: seg),
                       let nameRange = Range(lead.range(at: 2), in: seg) {
                        numberText = String(seg[numRange])
                        value = String(seg[nameRange])
                    } else {
                        numberText = ""
                        value = seg
                    }

                    if let roleMatch = firstMatch(trailingRoleRegex, in: value),
                       let roleRange = Range(roleMatch.range(at: 0), in: value) {
                        let matchedRole = String(value[roleRange])
                        if value != matchedRole {
                            let namePart = String(value[..<roleRange.lowerBound])
                            push(nameText: namePart, numberText: numberText, roleText: matchedRole)
                            continue
                        }
                    }

                    push(nameText: value, numberText: numberText, roleText: "")
                }
            }
        }

        return RosterParseResult(players: players, skipped: skipped)
    }

    public static func rosterCsvRow(_ player: TeamPlayer) -> String {
        let escapedName = player.name.replacingOccurrences(of: "\"", with: "\"\"")
        return "\(player.number),\"\(escapedName)\",\(player.role.rawValue)"
    }

    public static func rosterCsv(_ players: [TeamPlayer]) -> String {
        if players.isEmpty {
            return defaultCsvHeader
        }
        return defaultCsvHeader + players.map(rosterCsvRow).joined(separator: "\n") + "\n"
    }

    public static func sanitizedCsvFilename(for teamName: String) -> String {
        let invalid = CharacterSet(charactersIn: "\\/:*?\"<>|")
        let cleaned = teamName.unicodeScalars.map { invalid.contains($0) ? "_" : String($0) }.joined()
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "team_roster" : trimmed
    }

    private static func stripJielongPrefix(_ value: String) -> String {
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return jielongPrefixRegex.stringByReplacingMatches(
            in: value,
            options: [],
            range: range,
            withTemplate: ""
        )
    }

    private static func matchesEntire(_ regex: NSRegularExpression, _ value: String) -> Bool {
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        guard let match = regex.firstMatch(in: value, options: [], range: range) else {
            return false
        }
        return match.range == range
    }

    private static func firstMatch(_ regex: NSRegularExpression, in value: String) -> NSTextCheckingResult? {
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return regex.firstMatch(in: value, options: [], range: range)
    }
}
