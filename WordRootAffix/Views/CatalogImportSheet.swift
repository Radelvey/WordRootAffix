import SwiftUI
import SwiftData

/// 浏览内置词库，勾选后一键导入词根词缀（可同时导入示例单词）
struct CatalogImportSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var existingRoots: [RootEntry]
    @Query private var existingWords: [WordEntry]

    var onImported: (RootEntry?) -> Void

    @State private var selected: Set<String> = []
    @State private var includeWords = true
    @State private var search = ""
    @State private var kindFilter: RootKind?
    @State private var resultMessage: String?

    private func isAdded(_ entry: CatalogRoot) -> Bool {
        RootCatalog.match(entry, in: existingRoots) != nil
    }

    private var visibleEntries: [CatalogRoot] {
        let q = search.trimmed.lowercased()
        return RootCatalog.all.filter { entry in
            if let kind = kindFilter, entry.kind != kind { return false }
            if q.isEmpty { return true }
            if entry.text.lowercased().contains(q) { return true }
            if entry.meaning.contains(q) { return true }
            return entry.words.contains { $0.spelling.lowercased().contains(q) || $0.meaning.contains(q) }
        }
    }

    private var selectedEntries: [CatalogRoot] {
        RootCatalog.all.filter { selected.contains($0.id) }
    }

    private var addableVisible: [CatalogRoot] {
        visibleEntries.filter { !isAdded($0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            list
            Divider()
            footer
        }
        .frame(width: 640, height: 640)
    }

    // MARK: 顶部

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("内置词库")
                    .font(.title2.weight(.semibold))
                Text("\(RootCatalog.all.count) 个词根词缀 · \(RootCatalog.allWords.count) 个示例单词")
                    .foregroundStyle(.secondary)
                Spacer()
            }

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("搜索词根、含义或单词", text: $search)
                    .textFieldStyle(.roundedBorder)
                Picker("", selection: $kindFilter) {
                    Text("全部").tag(RootKind?.none)
                    ForEach(RootKind.allCases) { kind in
                        Text(kind.label).tag(RootKind?.some(kind))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 200)
            }

            HStack(spacing: 10) {
                Button("选择当前列表中未添加的（\(addableVisible.count)）") {
                    for entry in addableVisible { selected.insert(entry.id) }
                }
                Button("清空选择") { selected = [] }
                    .disabled(selected.isEmpty)
                Spacer()
            }
            .controlSize(.small)
        }
        .padding(16)
    }

    // MARK: 列表

    private var list: some View {
        List {
            ForEach(RootKind.allCases) { kind in
                let entries = visibleEntries.filter { $0.kind == kind }
                if !entries.isEmpty {
                    Section(kind.label + "（\(entries.count)）") {
                        ForEach(entries) { entry in
                            row(entry)
                        }
                    }
                }
            }
        }
        .listStyle(.inset)
    }

    private func row(_ entry: CatalogRoot) -> some View {
        let added = isAdded(entry)
        let checked = selected.contains(entry.id)
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: added ? "checkmark.circle.fill" : (checked ? "checkmark.square.fill" : "square"))
                .foregroundStyle(added ? Color.green : (checked ? Color.accentColor : Color.secondary))
                .font(.system(size: 17))
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(entry.text)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                    Text(entry.meaning)
                        .foregroundStyle(.secondary)
                    if added {
                        Text("已添加")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
                Text(entry.words.map { $0.spelling }.joined(separator: "  "))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
            Spacer()
            Text("\(entry.words.count) 词")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture {
            if added { return }
            if checked { selected.remove(entry.id) } else { selected.insert(entry.id) }
        }
        .opacity(added ? 0.6 : 1)
    }

    // MARK: 底部

    private var footer: some View {
        HStack(spacing: 12) {
            Toggle("同时导入示例单词", isOn: $includeWords)
            if let message = resultMessage {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("取消") { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button("导入全部未添加的") {
                runImport(RootCatalog.all.filter { !isAdded($0) })
            }
            Button("导入所选（\(selected.count)）") {
                runImport(selectedEntries)
            }
            .keyboardShortcut(.defaultAction)
            .disabled(selected.isEmpty)
        }
        .padding(14)
    }

    private func runImport(_ entries: [CatalogRoot]) {
        if entries.isEmpty {
            resultMessage = "没有需要导入的内容"
            return
        }
        let summary = CatalogImporter.run(
            entries: entries,
            includeWords: includeWords,
            context: context,
            existingRoots: existingRoots,
            existingWords: existingWords
        )
        onImported(summary.firstRoot)
        dismiss()
    }
}
