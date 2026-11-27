import SwiftUI
import SwiftData

/// 添加单词：输入即搜索，点击候选就加入当前词根
struct WordPickerSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \RootEntry.text) private var allRoots: [RootEntry]
    @Query private var allWords: [WordEntry]

    let root: RootEntry
    var onManual: () -> Void

    @State private var query = ""
    @State private var dictionary: [String] = []
    @State private var dictionaryLoaded = false
    @State private var sections: [ResultSection] = []
    @State private var addedCount = 0
    @FocusState private var searchFocused: Bool

    // MARK: 数据结构

    struct Candidate: Identifiable {
        enum Origin {
            case typed
            case catalog
            case dictionary
        }

        let spelling: String
        let meaning: String
        let origin: Origin
        let segments: [WordSegment]
        let misspelled: Bool
        var id: String { spelling.lowercased() }
    }

    struct ResultSection: Identifiable {
        let title: String
        let items: [Candidate]
        var id: String { title }
    }

    // MARK: 派生状态

    private var rootsByID: [UUID: RootEntry] {
        Dictionary(allRoots.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private var wordsInRoot: Set<String> {
        Set(root.words.map { $0.spelling.lowercased() })
    }

    private var allWordKeys: Set<String> {
        Set(allWords.map { $0.spelling.lowercased() })
    }

    // MARK: 界面

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            resultList
            Divider()
            footer
        }
        .frame(width: 560, height: 640)
        .task {
            searchFocused = true
            let words = await DictionaryIndex.words()
            dictionary = words
            dictionaryLoaded = true
            refresh()
        }
        .onChange(of: query) { _, _ in refresh() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("为")
                    .foregroundStyle(.secondary)
                RootChip(root: root)
                Text("添加单词")
                    .font(.title3.weight(.semibold))
                Spacer()
                if addedCount > 0 {
                    Text("本次已添加 \(addedCount) 个")
                        .font(.callout)
                        .foregroundStyle(.green)
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("输入单词，点击候选即可添加（回车添加第一项）", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .focused($searchFocused)
                    .onSubmit { addFirst() }
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
    }

    private var resultList: some View {
        List {
            if sections.isEmpty {
                Text(query.isEmpty ? "正在加载候选单词…" : "没有找到匹配的单词，可以直接回车添加你输入的单词。")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            }
            ForEach(sections) { section in
                Section(section.title) {
                    ForEach(section.items) { candidate in
                        row(candidate)
                    }
                }
            }
        }
        .listStyle(.inset)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button("手动填写完整表单…") { onManual() }
            if dictionaryLoaded && dictionary.isEmpty {
                Text("未能读取系统词表，仍可使用内置词库和手动输入")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Spacer()
            Button("完成") { dismiss() }
                .keyboardShortcut(.defaultAction)
        }
        .padding(14)
    }

    private func row(_ candidate: Candidate) -> some View {
        let key = candidate.spelling.lowercased()
        let inRoot = wordsInRoot.contains(key)
        let exists = allWordKeys.contains(key)

        return HStack(spacing: 10) {
            Text(coloredText(segments: candidate.segments, fallback: candidate.spelling, roots: rootsByID))
                .font(.system(size: 17, weight: .medium, design: .rounded))
            if !candidate.meaning.isEmpty {
                Text(candidate.meaning)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if candidate.origin == .typed && candidate.misspelled {
                Text("拼写可能有误")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Spacer()
            if inRoot {
                Label("已添加", systemImage: "checkmark")
                    .font(.callout)
                    .foregroundStyle(.green)
            } else if exists {
                Text("加入此词根")
                    .font(.callout)
                    .foregroundStyle(Color.accentColor)
            } else {
                Image(systemName: "plus.circle.fill")
                    .foregroundStyle(Color.accentColor)
                    .font(.system(size: 18))
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture {
            if !inRoot { add(candidate) }
        }
    }

    // MARK: 候选计算

    private func makeCandidate(_ spelling: String, meaning: String, origin: Candidate.Origin) -> Candidate {
        let segments = WordSplitter.split(spelling, roots: allRoots)
        let misspelled = origin == .typed ? !DictionaryIndex.isValidWord(spelling) : false
        return Candidate(
            spelling: spelling,
            meaning: meaning,
            origin: origin,
            segments: segments,
            misspelled: misspelled
        )
    }

    private func refresh() {
        let q = query.trimmed.lowercased()
        var seen = Set<String>()
        var result: [ResultSection] = []

        func unique(_ list: [Candidate]) -> [Candidate] {
            var out: [Candidate] = []
            for item in list where !seen.contains(item.id) {
                seen.insert(item.id)
                out.append(item)
            }
            return out
        }

        if q.isEmpty {
            // 1. 内置词库里属于这个词根的推荐单词
            if let entry = RootCatalog.entry(for: root) {
                let items = entry.words.map { makeCandidate($0.spelling, meaning: $0.meaning, origin: .catalog) }
                let list = unique(items)
                if !list.isEmpty {
                    result.append(ResultSection(title: "推荐单词（内置词库）", items: list))
                }
            }

            // 2. 系统词表里符合该词根位置规则的单词
            let variants = root.variants
            if !variants.isEmpty && !dictionary.isEmpty {
                var matches: [String] = []
                for word in dictionary {
                    if variants.contains(where: { matchesRoot(word, variant: $0) }) {
                        matches.append(word)
                    }
                }
                matches.sort { ($0.count, $0) < ($1.count, $1) }
                let items = matches.prefix(160).map { makeCandidate($0, meaning: "", origin: .dictionary) }
                let list = unique(Array(items))
                if !list.isEmpty {
                    result.append(ResultSection(title: "系统词表中含 “\(root.text)” 的单词（更多）", items: list))
                }
            }
        } else {
            // 1. 你输入的单词本身
            let typed = makeCandidate(
                query.trimmed,
                meaning: RootCatalog.meaningByKey[q] ?? "",
                origin: .typed
            )
            let typedList = unique([typed])
            result.append(ResultSection(title: "你输入的单词", items: typedList))

            // 2. 内置词库
            var catalogMatches = RootCatalog.allWords.filter { $0.spelling.lowercased().hasPrefix(q) }
            catalogMatches += RootCatalog.allWords.filter {
                let s = $0.spelling.lowercased()
                return !s.hasPrefix(q) && s.contains(q)
            }
            let catalogItems = catalogMatches.prefix(40).map {
                makeCandidate($0.spelling, meaning: $0.meaning, origin: .catalog)
            }
            let catalogList = unique(Array(catalogItems))
            if !catalogList.isEmpty {
                result.append(ResultSection(title: "内置词库", items: catalogList))
            }

            // 3. 系统词表（前缀优先，其次包含）
            if !dictionary.isEmpty {
                var prefixMatches = dictionary.filter { $0.hasPrefix(q) }
                prefixMatches.sort { ($0.count, $0) < ($1.count, $1) }
                var containMatches = dictionary.filter { !$0.hasPrefix(q) && $0.contains(q) }
                containMatches.sort { ($0.count, $0) < ($1.count, $1) }
                let merged = Array(prefixMatches.prefix(40)) + Array(containMatches.prefix(30))
                let items = merged.map { makeCandidate($0, meaning: "", origin: .dictionary) }
                let list = unique(items)
                if !list.isEmpty {
                    result.append(ResultSection(title: "系统词表", items: list))
                }
            } else {
                // 读不到词表时，用拼写检查器的补全
                let completions = DictionaryIndex.completions(for: q).prefix(30)
                let items = completions.map { makeCandidate($0, meaning: "", origin: .dictionary) }
                let list = unique(Array(items))
                if !list.isEmpty {
                    result.append(ResultSection(title: "拼写补全", items: list))
                }
            }
        }

        sections = result.filter { !$0.items.isEmpty }
    }

    private func matchesRoot(_ word: String, variant: String) -> Bool {
        switch root.kind {
        case .prefix:
            return word.hasPrefix(variant) && word.count > variant.count + 1
        case .suffix:
            return word.hasSuffix(variant) && word.count > variant.count + 1
        case .root:
            return word.contains(variant) && word.count > variant.count
        }
    }

    // MARK: 添加

    private func addFirst() {
        for section in sections {
            for item in section.items where !wordsInRoot.contains(item.spelling.lowercased()) {
                add(item)
                return
            }
        }
    }

    private func add(_ candidate: Candidate) {
        let spelling = candidate.spelling.trimmed
        if spelling.isEmpty { return }
        let key = spelling.lowercased()

        if let existing = allWords.first(where: { $0.spelling.lowercased() == key }) {
            if !existing.roots.contains(where: { $0.id == root.id }) {
                existing.roots.append(root)
            }
        } else {
            let word = WordEntry(spelling: spelling, meaning: candidate.meaning)
            context.insert(word)
            let segments = WordSplitter.split(spelling, roots: allRoots)
            let ids = Set(segments.compactMap { $0.rootID })
            var linked = allRoots.filter { ids.contains($0.id) }
            if !linked.contains(where: { $0.id == root.id }) { linked.append(root) }
            word.segments = segments
            word.roots = linked

            if candidate.meaning.isEmpty {
                Task { await TranslationService.shared.fill(word) }
            }
        }

        try? context.save()
        addedCount += 1
        if !query.isEmpty { query = "" }
        refresh()
        searchFocused = true
    }
}
