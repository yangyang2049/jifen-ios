import Foundation
import LinkCore
import ScoreCore

extension Notification.Name {
    static let commonNamesDidChange = Notification.Name("jifen.commonNamesDidChange")
}

enum CommonNamesError: Error {
    case emptyName
    case duplicateName
    case nameNotFound
}

/// Optional avatar fields on a common name. `updatedAt` is Unix milliseconds
/// and is the only LWW clock; a nil kind + non-nil timestamp is an explicit
/// clear and must not be confused with an old client that omitted the fields.
nonisolated struct CommonNameAvatarRecord: Codable, Equatable, Sendable {
    var kind: String?
    var value: String?
    var updatedAt: Int64

    init(kind: String? = nil, value: String? = nil, updatedAt: Int64) {
        self.kind = kind
        self.value = value
        self.updatedAt = updatedAt
    }

    init(ref: AvatarRef, updatedAt: Int64) {
        self.init(kind: ref.kind.rawValue, value: ref.value, updatedAt: updatedAt)
    }

    var ref: AvatarRef? { AvatarRef.fromCloud(kind: kind, value: value) }
    var isExplicitClear: Bool { kind == nil && value == nil && updatedAt > 0 }

    /// A record whose avatar fields were never set is not an explicit clear.
    var hasAvatarFields: Bool { kind != nil || value != nil || updatedAt > 0 }
}

class CommonNamesManager {
    static let shared = CommonNamesManager()

    private let userDefaults: UserDefaults
    private let teamsKey = "commonTeamNames"
    private let playersKey = "commonPlayerNames"
    private let avatarRecordsKey = "commonNameAvatarRecordsV1"
    private static let revisionKey = "commonNamesSyncRevisionV2"
    private static let processedWatchMutationIDsKey = "processedWatchCommonNameMutationIDsV1"
    private static let processedWatchMutationResultsKey = "processedWatchCommonNameMutationResultsV1"

    /// 「清除本地数据」必须跨重置保留的键：手表按 `revision` 单调校验手机
    /// 快照，revision 被清零后手表会静默拒绝后续所有同步（含手动立即同步）；
    /// 去重账本丢失则让在途的旧 mutation 重放复活刚清空的名单。
    static let resetPreservedKeys: [String] = [
        CommonNamesManager.revisionKey,
        CommonNamesManager.processedWatchMutationIDsKey,
        CommonNamesManager.processedWatchMutationResultsKey,
    ]

    /// 清除本地数据后将常用名同步游标递增 1，确保紧接着的「手动立即同步」
    /// 也严格高于手表已保存的旧游标（`snapshot.revision > revision`），立即清空手表缓存。
    static func advanceRevisionAfterReset(in defaults: UserDefaults) {
        let current = (defaults.object(forKey: revisionKey) as? NSNumber)?.uint64Value ?? 0
        let next = current == .max ? UInt64.max : current + 1
        defaults.set(NSNumber(value: next), forKey: revisionKey)
    }

    // Keep the local cache large enough for the server's canonical snapshot.
    // BASIC/VIP trimming remains a server policy and is reflected back after sync.
    private func maxNames(for type: NameType) -> Int {
        type == .team ? 200 : 300
    }

    /// 预制名称统一由 LinkCore.PresetCommonNames 提供（简繁英合并词库）。

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    var currentRevision: UInt64 {
        if let number = userDefaults.object(forKey: Self.revisionKey) as? NSNumber {
            return number.uint64Value
        }
        return 0
    }

    // MARK: - Avatars

    private func avatarStorageKey(_ name: String, type: NameType) -> String {
        (type == .team ? "TEAM::" : "PLAYER::") + normalizedKey(name)
    }

    private func loadAvatarRecords() -> [String: CommonNameAvatarRecord] {
        guard let data = userDefaults.data(forKey: avatarRecordsKey),
              let decoded = try? JSONDecoder().decode([String: CommonNameAvatarRecord].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func saveAvatarRecords(_ records: [String: CommonNameAvatarRecord]) {
        if records.isEmpty {
            userDefaults.removeObject(forKey: avatarRecordsKey)
        } else if let data = try? JSONEncoder().encode(records) {
            userDefaults.set(data, forKey: avatarRecordsKey)
        }
    }

    func avatarRecord(name: String, type: NameType) -> CommonNameAvatarRecord? {
        loadAvatarRecords()[avatarStorageKey(name, type: type)]
    }

    func avatar(name: String, type: NameType) -> AvatarRef? {
        avatarRecord(name: name, type: type)?.ref
    }

    /// Records for every local common name, used to upload referenced assets
    /// before synchronising metadata and to merge cloud snapshots.
    func allAvatarRecords() -> [String: CommonNameAvatarRecord] {
        loadAvatarRecords()
    }

    func avatarRecords(for names: [String], type: NameType) -> [String: CommonNameAvatarRecord] {
        let records = loadAvatarRecords()
        var result: [String: CommonNameAvatarRecord] = [:]
        for name in names {
            let key = normalizedKey(name)
            if let record = records[avatarStorageKey(name, type: type)] {
                result[key] = record
            }
        }
        return result
    }

    func allAvatarRefs() -> [AvatarRef] {
        Array(Set(loadAvatarRecords().values.compactMap(\.ref)))
    }

    /// Explicit user edit. Only an existing common name is updated; the caller
    /// decides whether the name itself was edited by the user first.
    @discardableResult
    func setAvatar(name: String, type: NameType, avatar: AvatarRef?, updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1_000)) -> Bool {
        let normalized = normalizeName(name)
        let key = normalizedKey(normalized)
        guard !key.isEmpty, !isPresetName(normalized),
              getNames(type: type).contains(where: { normalizedKey($0) == key }) else { return false }
        var records = loadAvatarRecords()
        let storageKey = avatarStorageKey(normalized, type: type)
        if let avatar, let clean = avatar.normalized() {
            records[storageKey] = CommonNameAvatarRecord(ref: clean, updatedAt: updatedAt)
        } else {
            records[storageKey] = CommonNameAvatarRecord(kind: nil, value: nil, updatedAt: updatedAt)
        }
        saveAvatarRecords(records)
        incrementRevisionAndNotify()
        return true
    }

    func mergeAvatarRecords(_ incoming: [String: CommonNameAvatarRecord], type: NameType) {
        guard !incoming.isEmpty else { return }
        var records = loadAvatarRecords()
        var changed = false
        for (name, record) in incoming {
            let key = avatarStorageKey(name, type: type)
            if let existing = records[key], existing.updatedAt > record.updatedAt { continue }
            if records[key] != record {
                records[key] = record
                changed = true
            }
        }
        if changed {
            saveAvatarRecords(records)
            incrementRevisionAndNotify()
        }
    }

    func currentSyncSnapshot() -> CommonNamesSyncSnapshot {
        CommonNamesSyncSnapshot(
            teams: getNames(type: .team),
            players: getNames(type: .player),
            revision: currentRevision
        )
    }

    private func isPresetName(_ normalized: String) -> Bool {
        PresetCommonNames.isPreset(normalized)
    }

    /// Save a name used in setup or scoring while preserving the local list order.
    func saveNameIfNeeded(_ name: String, _ type: NameType) async {
        let normalized = normalizeName(name)
        guard !normalized.isEmpty else { return }
        if isPresetName(normalized) { return }

        var names = getNames(type: type)
        let key = normalizedKey(normalized)
        if !names.contains(where: { normalizedKey($0) == key }) {
            names.insert(normalized, at: 0)
            saveNames(names, type: type)
        }
        if self === Self.shared {
            CommonDataCloudSyncManager.shared.noteNameUsed(normalized, type: type)
        }
    }

    // Get a list of common names for a given type.
    func getNames(type: NameType) -> [String] {
        let key = (type == .team) ? teamsKey : playersKey
        return userDefaults.stringArray(forKey: key) ?? []
    }

    @discardableResult
    func addName(_ name: String, type: NameType) throws -> String {
        let normalized = normalizeName(name)
        guard !normalized.isEmpty else {
            throw CommonNamesError.emptyName
        }
        if isPresetName(normalized) {
            throw CommonNamesError.duplicateName
        }

        var names = getNames(type: type)
        let key = normalizedKey(normalized)
        guard !names.contains(where: { normalizedKey($0) == key }) else {
            throw CommonNamesError.duplicateName
        }

        names.insert(normalized, at: 0)
        if names.count > maxNames(for: type) {
            names = Array(names.prefix(maxNames(for: type)))
        }

        saveNames(names, type: type)
        return normalized
    }

    func updateName(oldName: String, newName: String, type: NameType) throws {
        let oldKey = normalizedKey(normalizeName(oldName))
        let normalizedNew = normalizeName(newName)

        guard !normalizedNew.isEmpty else {
            throw CommonNamesError.emptyName
        }

        var names = getNames(type: type)
        guard let index = names.firstIndex(where: { normalizedKey($0) == oldKey }) else {
            throw CommonNamesError.nameNotFound
        }

        let newKey = normalizedKey(normalizedNew)
        let hasDuplicate = names.enumerated().contains { idx, value in
            idx != index && normalizedKey(value) == newKey
        }
        guard !hasDuplicate else {
            throw CommonNamesError.duplicateName
        }

        names[index] = normalizedNew
        var records = loadAvatarRecords()
        let oldStorageKey = avatarStorageKey(oldName, type: type)
        if let record = records.removeValue(forKey: oldStorageKey) {
            records[avatarStorageKey(normalizedNew, type: type)] = record
            saveAvatarRecords(records)
        }
        saveNames(names, type: type)
    }

    func addNamesBatch(_ namesInput: [String], type: NameType) -> (added: Int, skipped: Int) {
        var names = getNames(type: type)
        var existingKeys = Set(names.map { normalizedKey($0) })
        var batchKeys = Set<String>()
        var accepted: [String] = []
        var skipped = 0

        for raw in namesInput {
            let normalized = normalizeName(raw)
            if normalized.isEmpty {
                skipped += 1
                continue
            }
            if isPresetName(normalized) {
                skipped += 1
                continue
            }

            let key = normalizedKey(normalized)
            if batchKeys.contains(key) || existingKeys.contains(key) {
                skipped += 1
                continue
            }

            batchKeys.insert(key)
            existingKeys.insert(key)
            accepted.append(normalized)
        }

        if accepted.isEmpty {
            return (0, skipped)
        }

        names = accepted + names
        if names.count > maxNames(for: type) {
            names = Array(names.prefix(maxNames(for: type)))
        }

        saveNames(names, type: type)
        return (accepted.count, skipped)
    }

    func removeName(_ name: String, type: NameType) {
        var names = getNames(type: type)
        let key = normalizedKey(name)
        names.removeAll { normalizedKey($0) == key }
        removeAvatarRecord(name: name, type: type)
        saveNames(names, type: type)
    }

    func clearNames(type: NameType) {
        removeAvatarRecords(type: type)
        saveNames([], type: type)
    }

    private func removeAvatarRecord(name: String, type: NameType) {
        var records = loadAvatarRecords()
        records.removeValue(forKey: avatarStorageKey(name, type: type))
        saveAvatarRecords(records)
    }

    private func removeAvatarRecords(type: NameType) {
        let prefix = type == .team ? "TEAM::" : "PLAYER::"
        var records = loadAvatarRecords()
        records = records.filter { !$0.key.hasPrefix(prefix) }
        saveAvatarRecords(records)
    }

    private func reconcileAvatarNames(_ names: [String], type: NameType) {
        let valid = Set(names.map { avatarStorageKey($0, type: type) })
        let prefix = type == .team ? "TEAM::" : "PLAYER::"
        var records = loadAvatarRecords()
        let filtered = records.filter { key, _ in !key.hasPrefix(prefix) || valid.contains(key) }
        if filtered.count != records.count {
            saveAvatarRecords(filtered)
        }
    }

    func applyWatchMutations(_ mutations: [CommonNameMutation]) -> CommonNameMutationAcknowledgement {
        var teams = getNames(type: .team)
        var players = getNames(type: .player)
        var processed = Set(userDefaults.stringArray(forKey: Self.processedWatchMutationIDsKey) ?? [])
        var processedOrder = userDefaults.stringArray(forKey: Self.processedWatchMutationIDsKey) ?? []
        var processedResults = userDefaults.dictionary(forKey: Self.processedWatchMutationResultsKey) as? [String: String] ?? [:]
        var results: [CommonNameMutationResult] = []
        var didChange = false

        for mutation in mutations {
            let id = mutation.id.uuidString
            if processed.contains(id) {
                let previousStatus = processedResults[id].flatMap(CommonNameMutationResultStatus.init(rawValue:))
                    ?? .noChange
                results.append(.init(mutationId: mutation.id, status: previousStatus))
                continue
            }

            let status: CommonNameMutationResultStatus
            switch mutation.nameType {
            case .team:
                status = apply(mutation, to: &teams)
            case .player:
                status = apply(mutation, to: &players)
            }
            if status == .applied {
                didChange = true
            }
            results.append(.init(mutationId: mutation.id, status: status))
            processed.insert(id)
            processedOrder.append(id)
            processedResults[id] = status.rawValue
        }

        if processedOrder.count > 500 {
            processedOrder = Array(processedOrder.suffix(500))
        }
        let retainedIDs = Set(processedOrder)
        processedResults = processedResults.filter { retainedIDs.contains($0.key) }
        userDefaults.set(processedOrder, forKey: Self.processedWatchMutationIDsKey)
        userDefaults.set(processedResults, forKey: Self.processedWatchMutationResultsKey)

        if didChange {
            let savedTeams = Array(teams.prefix(maxNames(for: .team)))
            let savedPlayers = Array(players.prefix(maxNames(for: .player)))
            userDefaults.set(savedTeams, forKey: teamsKey)
            userDefaults.set(savedPlayers, forKey: playersKey)
            reconcileAvatarNames(savedTeams, type: .team)
            reconcileAvatarNames(savedPlayers, type: .player)
            incrementRevisionAndNotify()
        }

        return CommonNameMutationAcknowledgement(
            snapshot: currentSyncSnapshot(),
            results: results
        )
    }

    private func apply(
        _ mutation: CommonNameMutation,
        to names: inout [String]
    ) -> CommonNameMutationResultStatus {
        switch mutation.kind {
        case .add:
            guard let raw = mutation.newName else { return .invalid }
            let value = normalizeWatchMutationName(raw)
            guard !value.isEmpty, !isPresetName(value) else { return .invalid }
            if names.contains(where: { normalizedKey($0) == normalizedKey(value) }) {
                return .noChange
            }
            names.insert(value, at: 0)
            return .applied

        case .delete:
            guard let raw = mutation.originalName else { return .invalid }
            let key = normalizedKey(raw)
            guard !key.isEmpty else { return .invalid }
            let before = names.count
            names.removeAll { normalizedKey($0) == key }
            return names.count == before ? .noChange : .applied

        case .rename:
            guard let oldRaw = mutation.originalName,
                  let newRaw = mutation.newName else { return .invalid }
            let oldKey = normalizedKey(oldRaw)
            guard !oldKey.isEmpty else { return .invalid }
            let newValue = normalizeWatchMutationName(newRaw)
            guard !newValue.isEmpty, !isPresetName(newValue) else { return .invalid }
            let newKey = normalizedKey(newValue)
            guard let oldIndex = names.firstIndex(where: { normalizedKey($0) == oldKey }) else {
                return names.contains(where: { normalizedKey($0) == newKey }) ? .noChange : .conflict
            }
            if let duplicateIndex = names.firstIndex(where: { normalizedKey($0) == newKey }),
               duplicateIndex != oldIndex {
                return .conflict
            }
            if normalizedKey(names[oldIndex]) == newKey, names[oldIndex] == newValue {
                return .noChange
            }
            names[oldIndex] = newValue
            return .applied
        }
    }

    private func saveNames(_ names: [String], type: NameType) {
        let key = (type == .team) ? teamsKey : playersKey
        userDefaults.set(Array(names.prefix(maxNames(for: type))), forKey: key)
        incrementRevisionAndNotify()
    }

    /// Replaces the canonical list returned by the backend. The same write
    /// path increments the Watch revision so phone, cloud and Watch converge.
    func replaceNamesFromCloud(
        _ names: [String],
        type: NameType,
        avatarRecords incomingAvatars: [String: CommonNameAvatarRecord]? = nil
    ) {
        let normalized = names
            .map(normalizeName)
            .filter { !$0.isEmpty && !isPresetName($0) }
        var seen = Set<String>()
        let deduplicated = normalized.filter {
            seen.insert(normalizedKey($0)).inserted
        }
        if let incomingAvatars {
            var records = loadAvatarRecords()
            let prefix = type == .team ? "TEAM::" : "PLAYER::"
            var byKey: [String: CommonNameAvatarRecord] = [:]
            for (incomingName, record) in incomingAvatars {
                byKey[avatarStorageKey(incomingName, type: type)] = record
            }
            for name in deduplicated {
                let key = avatarStorageKey(name, type: type)
                guard let incoming = byKey[key] else { continue }
                if let existing = records[key], existing.updatedAt > incoming.updatedAt { continue }
                records[key] = incoming
            }
            records = records.filter { key, _ in
                !key.hasPrefix(prefix) || deduplicated.contains(where: { avatarStorageKey($0, type: type) == key })
            }
            saveAvatarRecords(records)
        } else {
            reconcileAvatarNames(deduplicated, type: type)
        }
        saveNames(deduplicated, type: type)
    }

    private func incrementRevisionAndNotify() {
        let nextRevision = currentRevision == .max ? UInt64.max : currentRevision + 1
        userDefaults.set(NSNumber(value: nextRevision), forKey: Self.revisionKey)
        NotificationCenter.default.post(name: .commonNamesDidChange, object: nil)
    }

    private func normalizeWatchMutationName(_ raw: String) -> String {
        String(normalizeName(raw).prefix(24))
    }

    private func normalizeName(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func normalizedKey(_ raw: String) -> String {
        normalizeName(raw).lowercased()
    }
}
