import SwiftUI
import SwiftData
import Translation

enum SheetKind: Identifiable {
    case newRoot
    case editRoot(RootEntry)
    case catalog
    /// 搜索并添加单词（有当前词根时）
    case newWord(RootEntry?)
    /// 完整表单手动添加
    case manualWord(RootEntry?)
    case editWord(WordEntry, RootEntry?)

    var id: String {
        switch self {
        case .newRoot:
            return "newRoot"
        case .editRoot(let root):
            return "editRoot-" + root.id.uuidString
        case .catalog:
            return "catalog"
        case .newWord(let root):
            return "newWord-" + (root?.id.uuidString ?? "none")
        case .manualWord(let root):
            return "manualWord-" + (root?.id.uuidString ?? "none")
        case .editWord(let word, _):
            return "editWord-" + word.id.uuidString
        }
    }
}

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \RootEntry.createdAt) private var roots: [RootEntry]

    @State private var selectedRootID: UUID?
    @State private var selectedWordID: UUID?
    @State private var sheet: SheetKind?
    @State private var rootToDelete: RootEntry?

    @AppStorage(SettingsKey.displayMode) private var mode: DisplayMode = .radial
    @AppStorage(SettingsKey.fontScale) private var fontScale: Double = 1.0

    private var selectedRoot: RootEntry? {
        guard let id = selectedRootID else { return nil }
        return roots.first { $0.id == id }
    }

    private var rootsByID: [UUID: RootEntry] {
        Dictionary(roots.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        let bridge = TranslationService.shared.bridge

        NavigationSplitView {
            SidebarView(
                roots: roots,
                selection: $selectedRootID,
                onNew: { sheet = .newRoot },
                onCatalog: { sheet = .catalog },
                onEdit: { root in sheet = .editRoot(root) },
                onDelete: { root in rootToDelete = root }
            )
            .navigationSplitViewColumnWidth(min: 210, ideal: 250, max: 340)
        } detail: {
            detailView
        }
        .frame(minWidth: 900, minHeight: 600)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("显示方式", selection: $mode) {
                    ForEach(DisplayMode.allCases) { m in
                        Label(m.title, systemImage: m.icon).tag(m)
                    }
                }
                .pickerStyle(.segmented)
//                .frame(width: 250)
            }
            ToolbarItemGroup(placement: .automatic) {
                Image(systemName: "textformat.size.smaller")
                    .foregroundStyle(.secondary)
                    .padding(.leading, 12)
                
                Slider(value: $fontScale, in: 0.8...2.0, step: 0.05)
                    .frame(width: 110)
                    .help("调整文字大小")
                
                Image(systemName: "textformat.size.larger")
                    .foregroundStyle(.secondary)

                Button {
                    sheet = .newWord(selectedRoot)
                } label: {
                    Label("添加单词", systemImage: "plus.circle")
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(selectedRoot == nil)
                .help("在当前词根下添加单词（⌘N）")

                Button {
                    if let root = selectedRoot { sheet = .editRoot(root) }
                } label: {
                    Label("编辑词根", systemImage: "pencil")
                }
                .disabled(selectedRoot == nil)
                .help("编辑当前词根/词缀")
            }
        }
        .sheet(item: $sheet) { kind in
            sheetContent(kind)
        }
        .confirmationDialog(
            "删除词根/词缀？",
            isPresented: Binding(
                get: { rootToDelete != nil },
                set: { if !$0 { rootToDelete = nil } }
            ),
            presenting: rootToDelete
        ) { root in
            Button("删除", role: .destructive) { delete(root: root) }
            Button("取消", role: .cancel) {}
        } message: { root in
            Text("将删除“\(root.text)”，以及仅属于它的 \(exclusiveCount(root)) 个单词；同时属于其他词根的单词会保留。")
        }
        .onAppear {
            if selectedRootID == nil {
                selectedRootID = roots.first?.id
            }
        }
        .onChange(of: selectedRootID) { _, _ in
            selectedWordID = nil
        }
        // 系统翻译的宿主：必须一直存在于视图层级中
        .translationTask(bridge.configuration) { session in
            await bridge.run(session: session)
        }
    }

    // MARK: 详情区域

    @ViewBuilder
    private var detailView: some View {
        if let root = selectedRoot {
            RootContentView(
                root: root,
                rootsByID: rootsByID,
                mode: mode,
                selectedWordID: $selectedWordID,
                actions: wordActions,
                onAddWord: { sheet = .newWord(root) }
            )
        } else if roots.isEmpty {
            EmptyLibraryView(
                onCreate: { sheet = .newRoot },
                onCatalog: { sheet = .catalog }
            )
        } else {
            ContentUnavailableView(
                "选择一个词根/词缀",
                systemImage: "sidebar.left",
                description: Text("在左侧选择，或新建一个。")
            )
        }
    }

    @ViewBuilder
    private func sheetContent(_ kind: SheetKind) -> some View {
        switch kind {
        case .newRoot:
            RootEditorView(root: nil) { created in
                selectedRootID = created.id
            }
        case .editRoot(let root):
            RootEditorView(root: root) { _ in }
        case .catalog:
            CatalogImportSheet { first in
                if let first { selectedRootID = first.id }
            }
        case .newWord(let root):
            if let root {
                WordPickerSheet(root: root, onManual: { openManualWord(root) })
            } else {
                WordEditorView(word: nil, contextRoot: nil) { _ in }
            }
        case .manualWord(let root):
            WordEditorView(word: nil, contextRoot: root) { created in
                selectedWordID = created.id
            }
        case .editWord(let word, let root):
            WordEditorView(word: word, contextRoot: root) { _ in }
        }
    }

    // MARK: 操作

    private var wordActions: WordActions {
        WordActions(
            edit: { word in sheet = .editWord(word, selectedRoot) },
            removeFromRoot: { word in removeFromRoot(word) },
            delete: { word in delete(word: word) }
        )
    }

    private func exclusiveCount(_ root: RootEntry) -> Int {
        root.words.filter { $0.roots.count <= 1 }.count
    }

    private func delete(root: RootEntry) {
        let owned = root.words.filter { $0.roots.count <= 1 }
        let id = root.id
        selectedWordID = nil
        if selectedRootID == id { selectedRootID = nil }
        for word in owned {
            context.delete(word)
        }
        context.delete(root)
        try? context.save()
        rootToDelete = nil
    }

    private func delete(word: WordEntry) {
        if selectedWordID == word.id { selectedWordID = nil }
        context.delete(word)
        try? context.save()
    }

    private func removeFromRoot(_ word: WordEntry) {
        guard let root = selectedRoot else { return }
        if selectedWordID == word.id { selectedWordID = nil }
        word.roots.removeAll { $0.id == root.id }
        word.segments = word.segments.map { seg in
            var copy = seg
            if copy.rootID == root.id { copy.rootID = nil }
            return copy
        }
        if word.roots.isEmpty {
            context.delete(word)
        }
        try? context.save()
    }

    /// 从搜索弹窗切换到完整表单：先关掉当前弹窗，稍等再打开新的，避免切换时闪烁
    private func openManualWord(_ root: RootEntry) {
        sheet = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            sheet = .manualWord(root)
        }
    }
}
