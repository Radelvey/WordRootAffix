import SwiftUI

struct SidebarView: View {
    let roots: [RootEntry]
    @Binding var selection: UUID?
    var onNew: () -> Void
    var onCatalog: () -> Void
    var onEdit: (RootEntry) -> Void
    var onDelete: (RootEntry) -> Void

    @State private var search = ""

    private var filtered: [RootEntry] {
        let q = search.trimmed.lowercased()
        if q.isEmpty { return roots }
        return roots.filter { root in
            if root.text.lowercased().contains(q) { return true }
            if root.meaning.lowercased().contains(q) { return true }
            return root.words.contains { word in
                word.spelling.lowercased().contains(q) || word.meaning.lowercased().contains(q)
            }
        }
    }

    var body: some View {
        VStack {
            HStack(spacing: 8) {
                Button {
                    onNew()
                } label: {
                    Label("新建", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .help("新建词根/词缀（⇧⌘N）")

                Button {
                    onCatalog()
                } label: {
                    Label("内置词库", systemImage: "books.vertical")
                        .frame(maxWidth: .infinity)
                }
                .help("浏览并导入内置的常见词根、前缀、后缀")
            }
            .buttonStyle(.bordered)
            .padding(10)
            
//            List(selection: $selection) {
//                LazyVStack(pinnedViews: ) {
//                    
//                }
//            }
            
            List(selection: $selection) {
                ForEach(RootKind.allCases) { kind in
                    let entries = items(for: kind)
                    if !entries.isEmpty {
                        Section(kind.label) {
                            ForEach(entries, id: \.id) { root in
                                row(root)
                                    .tag(root.id)
                            }
                        }
                    }
                }
            }
            .searchable(text: $search, placement: .sidebar, prompt: "搜索词根或单词")
        }
    }

    private func items(for kind: RootKind) -> [RootEntry] {
        filtered
            .filter { $0.kind == kind }
            .sorted { $0.text.localizedCaseInsensitiveCompare($1.text) == .orderedAscending }
    }

    private func row(_ root: RootEntry) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(root.color)
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 1) {
                Text(root.text)
                    .scaledFont(15, weight: .semibold, design: .rounded)
                if !root.meaning.isEmpty {
                    Text(root.meaning)
                        .scaledFont(12)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            
            Spacer()
            
            Text("\(root.words.count)")
                .scaledFont(12)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .contextMenu {
            Button("编辑词根/词缀") { onEdit(root) }
            Divider()
            Button("删除", role: .destructive) { onDelete(root) }
        }
    }
}

struct EmptyLibraryView: View {
    var onCreate: () -> Void
    var onCatalog: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("还没有词根/词缀", systemImage: "character.book.closed")
        } description: {
            Text("可以从内置词库一键导入常见的前缀、词根、后缀，也可以自己创建（如 spect、in-、-ion），再往里添加单词。")
        } actions: {
            Button("浏览内置词库", action: onCatalog)
                .buttonStyle(.borderedProminent)
            Button("自己创建词根/词缀", action: onCreate)
        }
    }
}
