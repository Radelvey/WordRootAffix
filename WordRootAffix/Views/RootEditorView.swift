import SwiftUI
import SwiftData

/// 新建 / 编辑词根或词缀
struct RootEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allRoots: [RootEntry]

    let root: RootEntry?
    let onSaved: (RootEntry) -> Void

    @State private var text: String
    @State private var kind: RootKind
    @State private var meaning: String
    @State private var note: String
    @State private var color: Color

    init(root: RootEntry?, onSaved: @escaping (RootEntry) -> Void) {
        self.root = root
        self.onSaved = onSaved
        _text = State(initialValue: root?.text ?? "")
        _kind = State(initialValue: root?.kind ?? .root)
        _meaning = State(initialValue: root?.meaning ?? "")
        _note = State(initialValue: root?.note ?? "")
        _color = State(initialValue: root?.color ?? Color(hex: Palette.hex(at: 0)))
    }

    private var validationMessage: String? {
        let key = text.trimmed.lowercased()
        if key.isEmpty { return nil }
        let duplicate = allRoots.contains { other in
            other.id != root?.id && other.kind == kind && other.text.trimmed.lowercased() == key
        }
        return duplicate ? "已经存在相同的\(kind.label)了" : nil
    }

    private var canSave: Bool {
        !text.trimmed.isEmpty && validationMessage == nil
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField(
                        "词根/词缀",
                        text: $text,
                        prompt: Text("例如 spect；多个变体用 / 分隔：spect/spec")
                    )
                    Picker("类型", selection: $kind) {
                        ForEach(RootKind.allCases) { k in
                            Text(k.label).tag(k)
                        }
                    }
                    .pickerStyle(.segmented)
                    TextField("含义", text: $meaning, prompt: Text("例如：看"))
                    ColorPicker("标记颜色", selection: $color, supportsOpacity: false)
                } footer: {
                    Text("前缀只匹配词首，后缀只匹配词尾，词根匹配任意位置；连字符会被忽略，写 in- 或 -ion 都可以。")
                }

                Section("备注") {
                    TextField("备注", text: $note, axis: .vertical)
                        .lineLimit(2...5)
                }

                if let message = validationMessage {
                    Text(message)
                        .foregroundStyle(.red)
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
        .frame(width: 500, height: 460)
        .onAppear {
            if root == nil {
                color = Color(hex: Palette.hex(at: allRoots.count))
            }
        }
    }

    private func save() {
        let hex = color.toHex()
        if let root {
            root.text = text.trimmed
            root.kind = kind
            root.meaning = meaning.trimmed
            root.note = note.trimmed
            root.colorHex = hex
            try? context.save()
            onSaved(root)
        } else {
            let created = RootEntry(
                text: text.trimmed,
                kind: kind,
                meaning: meaning.trimmed,
                note: note.trimmed,
                colorHex: hex
            )
            context.insert(created)
            try? context.save()
            onSaved(created)
        }
        dismiss()
    }
}
