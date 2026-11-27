import SwiftUI

/// 列表模式：词根词缀 | 英语单词 | 翻译（默认隐藏，单击单独显示）
struct ListModeView: View {
    let root: RootEntry
    let words: [WordEntry]
    let rootsByID: [UUID: RootEntry]
    @Binding var selectedID: UUID?
    let actions: WordActions
    var onAddWord: () -> Void

    @AppStorage(SettingsKey.fontScale) private var scale: Double = 1.0
    @State private var revealed: Set<UUID> = []
    @State private var showAll = false

    private let service = TranslationService.shared

    var body: some View {
        GeometryReader { geo in
            let selected = words.first { $0.id == selectedID }
            VStack(spacing: 0) {
                headerBar
                Divider()
                columnHeader
                Divider()
                List(selection: $selectedID) {
                    ForEach(words, id: \.id) { word in
                        row(word)
                            .tag(word.id)
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .overlay(alignment: .bottom) {
                DetailOverlay(
                    word: selected,
                    contextRoot: root,
                    rootsByID: rootsByID,
                    actions: actions,
                    maxHeight: max(180, geo.size.height * 0.62),
                    selectedID: $selectedID
                )
            }
        }
        .onChange(of: showAll) { _, newValue in
            if newValue {
                for word in words where word.displayMeaning.isEmpty {
                    Task { await service.fill(word) }
                }
            }
        }
        .onChange(of: root.id) { _, _ in
            revealed = []
            showAll = false
        }
    }

    // MARK: 顶部信息条

    private var headerBar: some View {
        HStack(spacing: 10) {
            RootChip(root: root)
            Text(root.kind.label)
                .scaledFont(12)
                .foregroundStyle(.secondary)
            if !root.meaning.isEmpty {
                Text(root.meaning)
                    .scaledFont(14)
            }
            Spacer()
            Button {
                onAddWord()
            } label: {
                Label("添加单词", systemImage: "plus")
            }
            .buttonStyle(.borderless)
            .scaledFont(13)

            Button(showAll ? "全部隐藏翻译" : "全部显示翻译") {
                showAll.toggle()
                if !showAll { revealed = [] }
            }
            .buttonStyle(.borderless)
            .scaledFont(13)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var columnHeader: some View {
        HStack(spacing: 14) {
            Text("词根 / 词缀")
                .frame(width: CGFloat(210 * scale), alignment: .leading)
            Text("英语单词")
                .frame(width: CGFloat(190 * scale), alignment: .leading)
            Text("翻译")
            Spacer(minLength: 0)
        }
        .scaledFont(12, weight: .semibold)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
    }

    // MARK: 行

    private func row(_ word: WordEntry) -> some View {
        let isShown = showAll || revealed.contains(word.id)
        return HStack(spacing: 14) {
            HStack(spacing: 6) {
                ForEach(word.orderedRoots(rootsByID), id: \.id) { r in
                    RootChip(root: r)
                }
            }
            .frame(width: CGFloat(210 * scale), alignment: .leading)

            Text(coloredSpelling(word, rootsByID))
                .scaledFont(18, weight: .medium, design: .rounded)
                .frame(width: CGFloat(190 * scale), alignment: .leading)

            translationCell(word, shown: isShown)

            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .wordMenu(word, actions)
    }

    private func translationCell(_ word: WordEntry, shown: Bool) -> some View {
        Button {
            toggle(word)
        } label: {
            cellContent(word, shown: shown)
                .scaledFont(16)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    shown ? Color.clear : Color.secondary.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 6)
                )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func cellContent(_ word: WordEntry, shown: Bool) -> some View {
        if shown {
            if !word.displayMeaning.isEmpty {
                Text(word.displayMeaning)
            } else if service.loadingIDs.contains(word.id) {
                ProgressView().controlSize(.small)
            } else if let message = service.failures[word.id] {
                Text(message).foregroundStyle(.red)
            } else {
                Text("…").foregroundStyle(.secondary)
            }
        } else {
            Text("点击显示").foregroundStyle(.tertiary)
        }
    }

    private func toggle(_ word: WordEntry) {
        if revealed.contains(word.id) {
            revealed.remove(word.id)
        } else {
            revealed.insert(word.id)
            if word.displayMeaning.isEmpty {
                Task { await service.fill(word) }
            }
        }
    }
}
