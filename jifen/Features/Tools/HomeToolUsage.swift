import Foundation

/// 首页只读本次进程启动时的排名。打开工具只更新下次启动要用的记录。
@MainActor
final class HomeToolUsage {
    static let shared = HomeToolUsage(defaults: .standard)

    private struct Entry: Codable {
        let id: String
        let count: Int
    }

    private static let key = "home_tool_usage_v1"
    private let defaults: UserDefaults
    private let launchRank: [String: Int]
    private var recent: [Entry]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        let data = defaults.data(forKey: Self.key) ?? Data()
        let saved = (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
        var seen = Set<String>()
        let entries = saved.filter { $0.count > 0 && seen.insert($0.id).inserted }
        recent = entries
        // 同次数沿用最近打开顺序。
        let ranked = entries.sorted { $0.count > $1.count }
        launchRank = Dictionary(uniqueKeysWithValues: ranked.enumerated().map { ($1.id, $0) })
    }

    func ordered(_ tools: [ToolItem]) -> [ToolItem] {
        tools.sorted { launchRank[$0.id, default: Int.max] < launchRank[$1.id, default: Int.max] }
    }

    func openCount(for id: String) -> Int {
        recent.first { $0.id == id }?.count ?? 0
    }

    func recordOpen(_ tool: ToolItem) {
        let count = recent.first { $0.id == tool.id }?.count ?? 0
        recent.removeAll { $0.id == tool.id }
        recent.insert(Entry(id: tool.id, count: min(count, Int.max - 1) + 1), at: 0)
        if let data = try? JSONEncoder().encode(recent) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
