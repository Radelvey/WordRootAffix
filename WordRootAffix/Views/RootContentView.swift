import SwiftUI

/// 选中某个词根后的主区域：三种显示模式之一。
/// 单词详情不再常驻，而是在点击单词时由各模式自己弹出。
struct RootContentView: View {
    let root: RootEntry
    let rootsByID: [UUID: RootEntry]
    let mode: DisplayMode
    @Binding var selectedWordID: UUID?
    let actions: WordActions
    var onAddWord: () -> Void

    var body: some View {
        let words = root.sortedWords
        if words.isEmpty {
            ContentUnavailableView {
                Label("“\(root.text)”下还没有单词", systemImage: "text.book.closed")
            } description: {
                Text("点击下方按钮，搜索并添加单词，会按已有词根词缀自动拆解并着色。")
            } actions: {
                Button("添加单词", action: onAddWord)
                    .buttonStyle(.borderedProminent)
            }
        } else {
            modeView(words)
        }
    }

    @ViewBuilder
    private func modeView(_ words: [WordEntry]) -> some View {
        switch mode {
        case .radial:
            RadialModeView(
                root: root,
                words: words,
                rootsByID: rootsByID,
                selectedID: $selectedWordID,
                actions: actions,
                onAddWord: onAddWord
            )
        case .list:
            ListModeView(
                root: root,
                words: words,
                rootsByID: rootsByID,
                selectedID: $selectedWordID,
                actions: actions,
                onAddWord: onAddWord
            )
        case .scroll:
            ScrollModeView(
                root: root,
                words: words,
                rootsByID: rootsByID,
                selectedID: $selectedWordID,
                actions: actions,
                onAddWord: onAddWord
            )
        }
    }
}
