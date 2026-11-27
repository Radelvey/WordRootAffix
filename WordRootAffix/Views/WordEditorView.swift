import SwiftUI
import SwiftData

/// 新建 / 编辑单词：自动按已有词根词缀拆解，也可以手动调整每个片段
struct WordEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \RootEntry.text) private var allRoots: [RootEntry]
    @Query private var allWords: [WordEntry]

    let word: WordEntry?
    let contextRoot: RootEntry?
    let onSaved: (WordEntry) -> Void

    @State private var spelling: String
    @State private var meaning: String
    @State private var example: String
    @State private var note: String
    @State private var segments: [WordSegment]
    @State private var manualSegments = false
    @State private var translating = false
    @State private var translateError: String?

    init(word: WordEntry?, contextRoot: RootEntry?, onSaved: @escaping (WordEntry) -> Void) {
        self.word = word
        self.contextRoot = contextRoot
        self.onSaved = onSaved
        _spelling = State(initialValue: word?.spelling ?? "")
        _meaning = State(initialValue: word?.meaning ?? "")
        _example = State(initialValue: word?.example ?? "")
        _note = State(initialValue: word?.note ?? "")
        _segments = State(initialValue: word?.segments ?? [])
    }

    // MARK: 派生状态

    private var rootsByID: [UUID: RootEntry] {
        Dictionary(allRoots.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private var trimmedSpelling: String { spelling.trimmed }

    private var duplicate: WordEntry? {
        let key = trimmedSpelling.lowercased()
        if key.isEmpty { return nil }
        return allWords.first { $0.spelling.lowercased() == key && $0.id != word?.id }
    }

    private var segmentsMismatch: Bool {
        if segments.isEmpty { return false }
        let joined = segments.map { $0.text }.joined().lowercased()
        return joined != trimmedSpelling.lowercased()
    }

    private var canSave: Bool {
        !trimmedSpelling.isEmpty && duplicate == nil && !segmentsMismatch
    }

    // MARK: 界面

    var body: some View {
        VStack(spacing: 0) {
            Form {
                spellingSection
                segmentSection
                meaningSection
                Section("例句（每行一条）") {
                    TextEditor(text: $example)
                        .font(.body)
                        .frame(minHeight: 70)
                }
                Section("备注") {
                    TextField("备注", text: $note, axis: .vertical)
                        .lineLimit(1...4)
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("保存") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
            .padding(14)
        }
        .frame(width: 560, height: 700)
    }

    private var spellingSection: some View {
        Section {
            TextField("单词", text: $spelling, prompt: Text("例如 inspection"))
                .onChange(of: spelling) { _, newValue in
                    if !manualSegments {
                        segments = WordSplitter.split(newValue, roots: allRoots)
                    }
                }

            if !trimmedSpelling.isEmpty {
                Text(coloredText(segments: segments, fallback: trimmedSpelling, roots: rootsByID))
                    .font(.system(size: 26, weight: .bold, design: .rounded))
            }

            if let dup = duplicate {
                HStack {
                    Text("已存在同名单词“\(dup.spelling)”")
                        .foregroundStyle(.red)
                    Spacer()
                    if let ctx = contextRoot, !dup.roots.contains(where: { $0.id == ctx.id }) {
                        Button("加入当前词根，不新建") { linkExisting(dup, to: ctx) }
                    }
                }
            }
        }
    }

    private var segmentSection: some View {
        Section {
            if segments.isEmpty {
                Text("输入单词后会按已有词根词缀自动拆解")
                    .foregroundStyle(.secondary)
            }

            ForEach($segments) { $seg in
                HStack(spacing: 8) {
                    TextField("片段", text: $seg.text)
                        .frame(width: 110)
                    Picker("", selection: $seg.rootID) {
                        Text("未关联").tag(UUID?.none)
                        ForEach(allRoots, id: \.id) { r in
                            Text("\(r.text) · \(r.kind.label)").tag(UUID?.some(r.id))
                        }
                    }
                    .labelsHidden()
                    Button {
                        removeSegment(seg.id)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                }
                .onChange(of: seg.text) { _, _ in manualSegments = true }
                .onChange(of: seg.rootID) { _, _ in manualSegments = true }
            }

            HStack {
                Button("添加片段") {
                    manualSegments = true
                    segments.append(WordSegment(text: "", rootID: nil))
                }
                Button("自动拆解") {
                    manualSegments = false
                    segments = WordSplitter.split(trimmedSpelling, roots: allRoots)
                }
            }

            if segmentsMismatch {
                Text("片段拼起来必须等于单词本身，可以点“自动拆解”重来。")
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("词根词缀拆解")
        } footer: {
            Text("每个片段可以关联一个词根/词缀，颜色就来自它；没有关联的片段显示为普通颜色。")
        }
    }

    private var meaningSection: some View {
        Section {
            HStack {
                TextField("含义", text: $meaning, prompt: Text("留空时会显示机器翻译"))
                Button {
                    Task { await translateMeaning() }
                } label: {
                    if translating {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("翻译填入")
                    }
                }
                .disabled(trimmedSpelling.isEmpty || translating)
            }
            if let message = translateError {
                Text(message)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("含义")
        } footer: {
            if TranslationService.shared.apiConfigured {
                Text("当前翻译来源：已配置的 API；失败时自动回退系统翻译。")
            } else {
                Text("当前翻译来源：系统翻译（未配置 API）。")
            }
        }
    }

    // MARK: 操作

    private func removeSegment(_ id: UUID) {
        manualSegments = true
        segments.removeAll { $0.id == id }
    }

    private func translateMeaning() async {
        translating = true
        translateError = nil
        defer { translating = false }
        do {
            let outcome = try await TranslationService.shared.translate(trimmedSpelling)
            meaning = outcome.text
            if let reason = outcome.fallbackReason {
                translateError = "API 不可用（\(reason)），已使用系统翻译。"
            }
        } catch {
            translateError = error.localizedDescription
        }
    }

    private func linkExisting(_ existing: WordEntry, to root: RootEntry) {
        if !existing.roots.contains(where: { $0.id == root.id }) {
            existing.roots.append(root)
        }
        try? context.save()
        onSaved(existing)
        dismiss()
    }

    private func save() {
        let finalSpelling = trimmedSpelling
        var finalSegments = segments.filter { !$0.text.isEmpty }
        if finalSegments.isEmpty {
            finalSegments = WordSplitter.split(finalSpelling, roots: allRoots)
        }
        finalSegments = WordSplitter.normalized(finalSegments, spelling: finalSpelling)

        let ids = Set(finalSegments.compactMap { $0.rootID })
        var linked = allRoots.filter { ids.contains($0.id) }
        if let ctx = contextRoot, !linked.contains(where: { $0.id == ctx.id }) {
            linked.append(ctx)
        }

        let target: WordEntry
        if let word {
            target = word
        } else {
            target = WordEntry(spelling: finalSpelling)
            context.insert(target)
        }

        if target.spelling.lowercased() != finalSpelling.lowercased() {
            target.autoTranslation = ""
        }
        target.spelling = finalSpelling
        target.meaning = meaning.trimmed
        target.example = example.trimmed
        target.note = note.trimmed
        target.segments = finalSegments
        target.roots = linked

        try? context.save()
        onSaved(target)
        dismiss()
    }
}
