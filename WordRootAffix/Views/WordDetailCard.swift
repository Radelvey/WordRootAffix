import SwiftUI

// MARK: - 弹出的详情卡片

/// 点击单词后从下方弹出的详情卡片：内容多少就多高，放不下时卡片内部才滚动。
struct WordDetailCard: View {
    let word: WordEntry
    let contextRoot: RootEntry
    let rootsByID: [UUID: RootEntry]
    let actions: WordActions
    let maxHeight: CGFloat
    var onClose: () -> Void
    var onSelect: (WordEntry) -> Void

    @State private var definition: SystemDefinition?
    private let service = TranslationService.shared

    var body: some View {
        ViewThatFits(in: .vertical) {
//            content
            ScrollView { content }
                .padding(.top, 15)
        }
//        .frame(maxHeight: maxHeight)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.25)))
        .overlay(alignment: .topTrailing) { closeButton }
        .shadow(color: Color.black.opacity(0.25), radius: 16, y: 6)
        .task(id: word.id) {
            definition = SystemDictionary.lookup(word.spelling)
            await service.fill(word)
        }
    }

    private var closeButton: some View {
        Button {
            onClose()
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .help("关闭（Esc）")
        .padding(10)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            titleRow
            breakdown
            meaningSection
            exampleSection
            dictionarySection
            relatedSection
            if !word.note.isEmpty {
                noteSection
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: 标题

    private var titleRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(coloredSpelling(word, rootsByID))
                .scaledFont(34, weight: .bold, design: .rounded)
                .textSelection(.enabled)

            if let phonetic = definition?.phonetic {
                Text(phonetic)
                    .scaledFont(16)
                    .foregroundStyle(.secondary)
            }

            Button {
                Speaker.speak(word.spelling)
            } label: {
                Image(systemName: "speaker.wave.2.fill")
            }
            .buttonStyle(.borderless)
            .help("朗读")

            Spacer()

            Button("编辑") { actions.edit(word) }

            Menu {
                Button("从当前词根中移除") { actions.removeFromRoot(word) }
                Divider()
                Button("删除单词", role: .destructive) { actions.delete(word) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.trailing, 30)
    }

    // MARK: 拆解

    private var breakdown: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("词根词缀拆解")
            if word.segments.isEmpty {
                Text("尚未拆解，点击“编辑”可自动拆解或手动调整。")
                    .scaledFont(14)
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 8) {
                    ForEach(Array(word.segments.enumerated()), id: \.element.id) { index, seg in
                        if index > 0 {
                            Text("+").foregroundStyle(.secondary)
                        }
                        segmentChip(seg)
                    }
                }
                .scaledFont(20, weight: .semibold, design: .rounded)

                VStack(alignment: .leading, spacing: 5) {
                    ForEach(legend, id: \.id) { seg in
                        legendRow(seg)
                    }
                }
            }
        }
    }

    private func segmentColor(_ seg: WordSegment) -> Color {
        if let id = seg.rootID, let root = rootsByID[id] {
            return root.color
        }
        return Color.secondary
    }

    private func segmentChip(_ seg: WordSegment) -> some View {
        let color = segmentColor(seg)
        return Text(seg.text)
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
    }

    /// 去重后的图例：同一个词根只出现一次
    private var legend: [WordSegment] {
        var seen = Set<String>()
        var result: [WordSegment] = []
        for seg in word.segments {
            let key = seg.rootID?.uuidString ?? ("gap-" + seg.text)
            if seen.contains(key) { continue }
            seen.insert(key)
            result.append(seg)
        }
        return result
    }

    @ViewBuilder
    private func legendRow(_ seg: WordSegment) -> some View {
        if let id = seg.rootID, let root = rootsByID[id] {
            HStack(spacing: 8) {
                Circle().fill(root.color).frame(width: 9, height: 9)
                Text(root.text)
                    .scaledFont(15, weight: .bold, design: .rounded)
                    .foregroundStyle(root.color)
                Text(root.kind.label)
                    .scaledFont(12)
                    .foregroundStyle(.secondary)
                if !root.meaning.isEmpty {
                    Text(root.meaning)
                        .scaledFont(14)
                }
            }
        } else {
            HStack(spacing: 8) {
                Circle().fill(Color.secondary.opacity(0.6)).frame(width: 9, height: 9)
                Text(seg.text)
                    .scaledFont(15, weight: .bold, design: .rounded)
                    .foregroundStyle(.secondary)
                Text("未关联词根/词缀")
                    .scaledFont(12)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 含义

    private var meaningSection: some View {
        let loading = service.loadingIDs.contains(word.id)
        return VStack(alignment: .leading, spacing: 8) {
            SectionTitle("含义")

            if !word.meaning.isEmpty {
                Text(word.meaning)
                    .scaledFont(19)
                    .textSelection(.enabled)
            }

            if !word.autoTranslation.isEmpty {
                HStack(spacing: 8) {
                    Text(word.autoTranslation)
                        .scaledFont(word.meaning.isEmpty ? 19 : 14)
                        .foregroundStyle(word.meaning.isEmpty ? Color.primary : Color.secondary)
                        .textSelection(.enabled)
                    Text("机器翻译")
                        .scaledFont(11)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.15), in: Capsule())
                }
            }

            if let message = service.failures[word.id] {
                Text(message)
                    .scaledFont(13)
                    .foregroundStyle(.red)
            }
            if let notice = service.notices[word.id] {
                Text(notice)
                    .scaledFont(12)
                    .foregroundStyle(.orange)
            }

            HStack(spacing: 10) {
                Button {
                    Task { await service.fill(word, force: true) }
                } label: {
                    if loading {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("翻译中…")
                        }
                    } else {
                        Text(word.autoTranslation.isEmpty ? "获取翻译" : "重新翻译")
                    }
                }
                .disabled(loading)

                if word.meaning.isEmpty && !word.autoTranslation.isEmpty {
                    Button("设为我的释义") {
                        word.meaning = word.autoTranslation
                    }
                }
            }
            .scaledFont(13)
        }
    }

    // MARK: 例句

    private var exampleSection: some View {
        let lines = exampleLines
        let tint = word.orderedRoots(rootsByID).first?.color ?? Color.accentColor
        return VStack(alignment: .leading, spacing: 6) {
            SectionTitle("例句")
            if lines.isEmpty {
                Text("暂无例句，点击“编辑”添加。")
                    .scaledFont(14)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(lines, id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(.secondary)
                        Text(highlighted(line, word: word.spelling, color: tint))
                            .scaledFont(16)
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }

    private var exampleLines: [String] {
        word.example
            .split(whereSeparator: { $0.isNewline })
            .map { String($0).trimmed }
            .filter { !$0.isEmpty }
    }

    private func highlighted(_ sentence: String, word: String, color: Color) -> AttributedString {
        var result = AttributedString(sentence)
        if let range = result.range(of: word, options: .caseInsensitive) {
            result[range].foregroundColor = color
            result[range].inlinePresentationIntent = .stronglyEmphasized
        }
        return result
    }

    // MARK: 系统词典

    @ViewBuilder
    private var dictionarySection: some View {
        if let definition {
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle("词典释义（系统词典）")
                Text(definition.text)
                    .scaledFont(13)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    // MARK: 同词根单词

    @ViewBuilder
    private var relatedSection: some View {
        let others = contextRoot.sortedWords.filter { $0.id != word.id }
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    SectionTitle("同词根单词")
                    RootChip(root: contextRoot)
                }
                
//                ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: .init(repeating: .init(.flexible()), count: 7), alignment: .leading, spacing: 8) {
//                        HStack(spacing: 8) {
                            ForEach(others.prefix(40), id: \.id) { other in
                                Button {
                                    onSelect(other)
                                } label: {
                                    Text(coloredSpelling(other, rootsByID))
                                        .scaledFont(14, weight: .medium, design: .rounded)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(Color.secondary.opacity(0.12), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
//                        }
                    }
//                }
                
                
//                ScrollView(.horizontal, showsIndicators: false) {
//                    HStack(spacing: 8) {
//                        ForEach(others.prefix(40), id: \.id) { other in
//                            Button {
//                                onSelect(other)
//                            } label: {
//                                Text(coloredSpelling(other, rootsByID))
//                                    .scaledFont(14, weight: .medium, design: .rounded)
//                                    .padding(.horizontal, 10)
//                                    .padding(.vertical, 4)
//                                    .background(Color.secondary.opacity(0.12), in: Capsule())
//                            }
//                            .buttonStyle(.plain)
//                        }
//                    }
//                }
            }
        }
    }

    // MARK: 备注

    private var noteSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle("备注")
            Text(word.note)
                .scaledFont(14)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }
}

// MARK: - 贴在底部的弹出容器

struct DetailOverlay: View {
    let word: WordEntry?
    let contextRoot: RootEntry
    let rootsByID: [UUID: RootEntry]
    let actions: WordActions
    let maxHeight: CGFloat
    @Binding var selectedID: UUID?

    var body: some View {
        Group {
            if let word {
                WordDetailCard(
                    word: word,
                    contextRoot: contextRoot,
                    rootsByID: rootsByID,
                    actions: actions,
                    maxHeight: maxHeight,
                    onClose: { selectedID = nil },
                    onSelect: { selectedID = $0.id }
                )
                .frame(maxWidth: 840)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: word?.id)
    }
}
