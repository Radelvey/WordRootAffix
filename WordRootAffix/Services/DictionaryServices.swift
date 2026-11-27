import Foundation
import AppKit
import CoreServices

// MARK: - 系统词典释义

struct SystemDefinition {
    let phonetic: String?
    let text: String
}

/// 读取 macOS 自带词典（如 New Oxford American Dictionary）里的英文释义与音标
enum SystemDictionary {
    private static var cache: [String: SystemDefinition?] = [:]

    static func lookup(_ word: String) -> SystemDefinition? {
        let key = word.trimmed.lowercased()
        if key.isEmpty { return nil }
        if let cached = cache[key] { return cached }

        let value = rawLookup(word.trimmed)
        cache[key] = .some(value)
        return value
    }

    private static func rawLookup(_ word: String) -> SystemDefinition? {
        let range = CFRangeMake(0, (word as NSString).length)
        guard let unmanaged = DCSCopyTextDefinition(nil, word as CFString, range) else { return nil }
        let full = unmanaged.takeRetainedValue() as String
        let trimmed = full.trimmed
        if trimmed.isEmpty { return nil }

        // 形如 "inspect | inˈspekt | verb ..." —— 第二段竖线之间是音标
        var phonetic: String?
        if let regex = try? NSRegularExpression(pattern: "\\|\\s*([^|]{1,60}?)\\s*\\|", options: []) {
            let ns = trimmed as NSString
            if let match = regex.firstMatch(in: trimmed, options: [], range: NSRange(location: 0, length: ns.length)),
               match.numberOfRanges > 1 {
                let value = ns.substring(with: match.range(at: 1)).trimmed
                if !value.isEmpty { phonetic = "/" + value + "/" }
            }
        }

        var text = trimmed
        if text.count > 900 {
            text = String(text.prefix(900)) + "…"
        }
        return SystemDefinition(phonetic: phonetic, text: text)
    }
}

// MARK: - 系统词表（用于“添加单词”的候选）

/// 读取 /usr/share/dict/words。沙盒里读不到时返回空数组，界面会改用内置词库和拼写补全。
enum DictionaryIndex {
    @MainActor private static var cache: [String]?

    @MainActor
    static func words() async -> [String] {
        if let cached = cache { return cached }
        let loaded = await Task.detached(priority: .userInitiated) { () -> [String] in
            let paths = ["/usr/share/dict/words", "/usr/share/dict/web2"]
            for path in paths {
                guard let data = FileManager.default.contents(atPath: path),
                      let text = String(data: data, encoding: .utf8) else { continue }
                var result: [String] = []
                result.reserveCapacity(120_000)
                for line in text.split(separator: "\n") {
                    // 只要全小写的普通单词，去掉专有名词和带符号的条目
                    guard let first = line.first, first.isLowercase else { continue }
                    if line.count < 3 || line.count > 18 { continue }
                    if line.allSatisfy({ $0.isASCII && $0.isLetter }) {
                        result.append(String(line))
                    }
                }
                if !result.isEmpty { return result }
            }
            return []
        }.value
        cache = loaded
        return loaded
    }

    /// 系统拼写检查器给出的补全（词表读不到时的备用方案）
    static func completions(for prefix: String) -> [String] {
        let q = prefix.trimmed.lowercased()
        if q.isEmpty { return [] }
        let range = NSRange(location: 0, length: (q as NSString).length)
        let list = NSSpellChecker.shared.completions(
            forPartialWordRange: range,
            in: q,
            language: "en",
            inSpellDocumentWithTag: 0
        ) ?? []
        return list.filter { $0.allSatisfy { $0.isASCII && $0.isLetter } }
    }

    /// 拼写是否正确
    static func isValidWord(_ word: String) -> Bool {
        let w = word.trimmed
        if w.isEmpty { return false }
        let range = NSSpellChecker.shared.checkSpelling(of: w, startingAt: 0)
        return range.location == NSNotFound
    }
}
