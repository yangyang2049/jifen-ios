import Foundation
import XCTest

/// Shared plumbing for every localization that has been promoted into the app.
/// (LocalizationIntegrityTests, ScoreboardRecordV4Tests, …).
enum LocalizationTestSupport {
    struct Entry: Equatable {
        let key: String
        let value: String
    }

    static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // Support
            .deletingLastPathComponent()   // jifenTests
            .deletingLastPathComponent()   // repo root
    }

    @discardableResult
    static func requireHostPath(_ url: URL, file: StaticString = #filePath, line: UInt = #line) throws -> URL {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("Host repository path is unavailable on device: \(url.lastPathComponent)", file: file, line: line)
        }
        return url
    }

    @discardableResult
    static func requireRepositoryRoot(file: StaticString = #filePath, line: UInt = #line) throws -> URL {
        _ = try requireHostPath(repositoryRoot.appendingPathComponent("jifen/Resources"), file: file, line: line)
        return repositoryRoot
    }

    static func requirePromotedLocales(file: StaticString = #filePath, line: UInt = #line) throws -> [String] {
        _ = try requireRepositoryRoot(file: file, line: line)
        return promotedLocales
    }

    static var promotedLocales: [String] {
        let resources = repositoryRoot.appendingPathComponent("jifen/Resources")
        let directories = (try? FileManager.default.contentsOfDirectory(
            at: resources,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return directories.compactMap { directory in
            guard directory.pathExtension == "lproj" else { return nil }
            let localizable = directory.appendingPathComponent("Localizable.strings")
            let infoPlist = directory.appendingPathComponent("InfoPlist.strings")
            let stringsdict = directory.appendingPathComponent("Localizable.stringsdict")
            guard FileManager.default.fileExists(atPath: localizable.path),
                  FileManager.default.fileExists(atPath: infoPlist.path),
                  FileManager.default.fileExists(atPath: stringsdict.path)
            else { return nil }
            return directory.deletingPathExtension().lastPathComponent
        }.sorted()
    }

    static var localizablePaths: [String: String] {
        Dictionary(uniqueKeysWithValues: promotedLocales.map {
            ($0, "jifen/Resources/\($0).lproj/Localizable.strings")
        })
    }

    static var infoPlistPaths: [String: String] {
        Dictionary(uniqueKeysWithValues: promotedLocales.map {
            ($0, "jifen/Resources/\($0).lproj/InfoPlist.strings")
        })
    }

    static var stringsdictPaths: [String: String] {
        Dictionary(uniqueKeysWithValues: promotedLocales.map {
            ($0, "jifen/Resources/\($0).lproj/Localizable.stringsdict")
        })
    }

    static func propertyList(relativePath: String) throws -> [String: Any] {
        let url = try requireHostPath(repositoryRoot.appendingPathComponent(relativePath))
        let data = try Data(contentsOf: url)
        return try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] ?? [:]
    }

    /// Simplified-only glyphs observed in the zh-Hans table (opencc cn->tw changes them).
    /// Excludes 台 (measure word stays 台 in Traditional). 占 is included:
    /// the unified term is 佔先 (matches 無佔先 in this table and the voice map).
    static let simplifiedOnlyCharacters: Set<Character> = Set("万与专业丢两个临为举么义买于云仅从仪们优会传伤体余侧储儿兑关内册写农决况净准减凭击刘则刚创删别办务动势区医协单占历参双发变号后吗启员响团围国图场坏块声处备复头实审宽对将尝尽属币帅带干并广庄庆应开异弃张弹强当录态总戏战户执扩扫扰抛抢报择损换据掷掼摄摇数斗断无旧时昵显暂术机权条来标样检横气没浅测游滚满滩点状独环现电疗盖盘码确离种积称稳竖笔筛简篮类纠红约级线练组细终经绑结给络绝统继绩绪续维绿编网罚胜节范荐获蓝补见观规视览触计订认让训议记许论设访证评识试话该详语误说请诺读调谢负责败账购费资赖赛赢趋转轮软轻载辅辑输边达迁过运这进违连迟适选邮采里钟钥钮铅链销锁错键镜长闭问间阅队际随隐静页顶项须预领频颗题颜额风飞馆馈骂验骚骤鸣鸿麦黄")

    static func entries(relativePath: String) throws -> [Entry] {
        let url = try requireHostPath(repositoryRoot.appendingPathComponent(relativePath))
        let content = try String(
            contentsOf: url,
            encoding: .utf8
        )
        let pattern = #"(?m)^\s*\"((?:\\.|[^\"])*)\"\s*=\s*\"((?:\\.|[^\"])*)\"\s*;"#
        let regex = try NSRegularExpression(pattern: pattern)
        let range = NSRange(content.startIndex..., in: content)
        return regex.matches(in: content, range: range).compactMap { match in
            guard
                let keyRange = Range(match.range(at: 1), in: content),
                let valueRange = Range(match.range(at: 2), in: content)
            else { return nil }
            return Entry(key: String(content[keyRange]), value: String(content[valueRange]))
        }
    }

    static func valuesByKey(relativePath: String) throws -> [String: String] {
        Dictionary(uniqueKeysWithValues: try entries(relativePath: relativePath).map { ($0.key, $0.value) })
    }

    struct StaticReference: Equatable {
        let key: String
        let tableName: String
        let line: Int
    }

    /// tableName precedes bundle/value/comment in NSLocalizedString's signature.
    /// Read it with the key so keys from dedicated tables never enter Localizable.
    static func staticReferences(in source: String) throws -> [StaticReference] {
        // `String(localized:)` needs its own pattern: its table defaults to Localizable,
        // it spells the table argument `table:`, and the key may be the only argument.
        let patterns = [
            #"\b(?:NSLocalizedString|localized)\s*\(\s*\"((?:\\.|[^\"\\])*)\"\s*,\s*(?:tableName\s*:\s*\"([^\"\\]*)\"\s*,)?"#,
            #"String\s*\(\s*localized\s*:\s*\"((?:\\.|[^\"\\])*)\"\s*(?:,\s*table\s*:\s*\"([^\"\\]*)\"\s*)?[,)]"#
        ]
        var found: [(line: Int, order: Int, reference: StaticReference)] = []
        var order = 0
        for pattern in patterns {
            let regex = try NSRegularExpression(pattern: pattern)
            let range = NSRange(source.startIndex..., in: source)
            for match in regex.matches(in: source, range: range) {
                guard let keyRange = Range(match.range(at: 1), in: source),
                      let callRange = Range(match.range, in: source) else { continue }
                let key = String(source[keyRange])
                guard !key.contains(#"\("#) else { continue }
                let tableName = Range(match.range(at: 2), in: source).map { String(source[$0]) } ?? "Localizable"
                let line = source[..<callRange.lowerBound].filter { $0 == "\n" }.count + 1
                found.append((line, order, StaticReference(key: key,
                                                           tableName: tableName.isEmpty ? "Localizable" : tableName,
                                                           line: line)))
                order += 1
            }
        }
        return found.sorted { ($0.line, $0.order) < ($1.line, $1.order) }.map(\.reference)
    }

    static func formatTokens(in value: String) -> [String] {
        let pattern = #"%(?:%|(?:\d+\$)?[-+0 #']*(?:\d+|\*)?(?:\.\d+)?(?:hh|h|ll|l|L|z|t|j)?[@dDuUxXoOfFeEgGcCsSpaAi])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(value.startIndex..., in: value)
        return regex.matches(in: value, range: range).map { match in
            String(value[Range(match.range, in: value)!])
                .replacingOccurrences(of: #"%\d+\$"#, with: "%", options: .regularExpression)
        }.sorted()
    }
}
