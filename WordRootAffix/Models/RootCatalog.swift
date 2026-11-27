import Foundation

// MARK: - 内置词库的数据结构

struct CatalogWord: Hashable {
    let spelling: String
    let meaning: String
}

struct CatalogRoot: Identifiable, Hashable {
    let text: String
    let kind: RootKind
    let meaning: String
    let note: String
    let words: [CatalogWord]

    var id: String { kind.rawValue + ":" + text }
    var variants: [String] { rootVariants(text) }
}

/// 内置的常见前缀、词根、后缀，每个带若干示例单词。
/// 单词串格式：`单词 释义; 单词 释义`（单词与释义之间一个空格，条目之间用半角分号）。
enum RootCatalog {
    static let all: [CatalogRoot] = prefixesA + prefixesB + rootsA + rootsB + rootsC + suffixes

    /// 词库里所有示例单词（按拼写去重），用于“添加单词”时的搜索
    static let allWords: [CatalogWord] = {
        var seen = Set<String>()
        var result: [CatalogWord] = []
        for entry in all {
            for word in entry.words {
                let key = word.spelling.lowercased()
                if seen.contains(key) { continue }
                seen.insert(key)
                result.append(word)
            }
        }
        return result
    }()

    /// 词库里已有这个单词的释义
    static let meaningByKey: [String: String] = {
        var map: [String: String] = [:]
        for word in allWords where !word.meaning.isEmpty {
            map[word.spelling.lowercased()] = word.meaning
        }
        return map
    }()

    /// 两个词根是否算同一个：类型相同，且变体有交集
    static func sameRoot(kind: RootKind, variants: [String], other: RootEntry) -> Bool {
        if other.kind != kind { return false }
        let otherVariants = Set(other.variants)
        return variants.contains { otherVariants.contains($0) }
    }

    /// 用户已有词根中与词库条目相同的那个
    static func match(_ entry: CatalogRoot, in roots: [RootEntry]) -> RootEntry? {
        roots.first { sameRoot(kind: entry.kind, variants: entry.variants, other: $0) }
    }

    /// 用户的词根在词库中对应的条目
    static func entry(for root: RootEntry) -> CatalogRoot? {
        let variants = root.variants
        return all.first { entry in
            entry.kind == root.kind && entry.variants.contains { variants.contains($0) }
        }
    }

    // MARK: 构造辅助

    static func make(_ text: String, _ kind: RootKind, _ meaning: String, _ words: String, _ note: String) -> CatalogRoot {
        CatalogRoot(text: text, kind: kind, meaning: meaning, note: note, words: parseWords(words))
    }

    static func p(_ text: String, _ meaning: String, _ words: String, note: String = "") -> CatalogRoot {
        make(text, .prefix, meaning, words, note)
    }

    static func r(_ text: String, _ meaning: String, _ words: String, note: String = "") -> CatalogRoot {
        make(text, .root, meaning, words, note)
    }

    static func s(_ text: String, _ meaning: String, _ words: String, note: String = "") -> CatalogRoot {
        make(text, .suffix, meaning, words, note)
    }

    private static func parseWords(_ source: String) -> [CatalogWord] {
        var result: [CatalogWord] = []
        for chunk in source.split(separator: ";") {
            let item = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
            if item.isEmpty { continue }
            if let space = item.firstIndex(of: " ") {
                let spelling = String(item[..<space])
                let meaning = String(item[item.index(after: space)...]).trimmingCharacters(in: .whitespaces)
                result.append(CatalogWord(spelling: spelling, meaning: meaning))
            } else {
                result.append(CatalogWord(spelling: item, meaning: ""))
            }
        }
        return result
    }
}
