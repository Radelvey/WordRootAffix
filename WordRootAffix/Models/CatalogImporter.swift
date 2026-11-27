import Foundation
import SwiftData

/// 把内置词库里选中的词根词缀（以及示例单词）写入用户的数据库
enum CatalogImporter {
    struct Summary {
        var newRoots = 0
        var skippedRoots = 0
        var newWords = 0
        var firstRoot: RootEntry?
    }

    @discardableResult
    static func run(
        entries: [CatalogRoot],
        includeWords: Bool,
        context: ModelContext,
        existingRoots: [RootEntry],
        existingWords: [WordEntry]
    ) -> Summary {
        var summary = Summary()
        var allRoots = existingRoots
        var ownerByCatalogID: [String: RootEntry] = [:]
        var colorIndex = existingRoots.count

        // 1. 先建词根，已有的（类型相同且变体有交集）直接复用
        for entry in entries {
            if let match = RootCatalog.match(entry, in: allRoots) {
                ownerByCatalogID[entry.id] = match
                summary.skippedRoots += 1
                if summary.firstRoot == nil { summary.firstRoot = match }
                continue
            }
            let created = RootEntry(
                text: entry.text,
                kind: entry.kind,
                meaning: entry.meaning,
                note: entry.note,
                colorHex: Palette.hex(at: colorIndex)
            )
            colorIndex += 1
            context.insert(created)
            allRoots.append(created)
            ownerByCatalogID[entry.id] = created
            summary.newRoots += 1
            if summary.firstRoot == nil { summary.firstRoot = created }
        }

        // 2. 再建单词：拆解时用到全部词根，所以必须在所有词根建好之后
        if includeWords {
            var wordByKey: [String: WordEntry] = [:]
            for word in existingWords {
                wordByKey[word.spelling.lowercased()] = word
            }

            for entry in entries {
                guard let owner = ownerByCatalogID[entry.id] else { continue }
                for item in entry.words {
                    let key = item.spelling.lowercased()
                    let word: WordEntry
                    if let found = wordByKey[key] {
                        word = found
                        if word.meaning.isEmpty && !item.meaning.isEmpty {
                            word.meaning = item.meaning
                        }
                    } else {
                        word = WordEntry(spelling: item.spelling, meaning: item.meaning)
                        context.insert(word)
                        wordByKey[key] = word
                        summary.newWords += 1
                    }

                    if word.segments.isEmpty {
                        word.segments = WordSplitter.split(item.spelling, roots: allRoots)
                    }
                    let ids = Set(word.segments.compactMap { $0.rootID })
                    var linked = word.roots
                    for root in allRoots where ids.contains(root.id) {
                        if !linked.contains(where: { $0.id == root.id }) { linked.append(root) }
                    }
                    if !linked.contains(where: { $0.id == owner.id }) { linked.append(owner) }
                    word.roots = linked
                }
            }
        }

        try? context.save()
        return summary
    }
}
