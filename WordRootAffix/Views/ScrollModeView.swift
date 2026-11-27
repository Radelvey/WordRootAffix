import SwiftUI

/// 上下滑动模式：上方固定显示词根词缀，下方上下滑动浏览单词卡片
struct ScrollModeView: View {
    let root: RootEntry
    let words: [WordEntry]
    let rootsByID: [UUID: RootEntry]
    @Binding var selectedID: UUID?
    let actions: WordActions
    var onAddWord: () -> Void

    var body: some View {
        GeometryReader { geo in
            let selected = words.first { $0.id == selectedID }
            VStack(spacing: 0) {
                header
                Divider()
                ScrollView {
                    LazyVStack(spacing: 14) {
                        ForEach(words, id: \.id) { word in
                            card(word)
                                .scrollTransition { content, phase in
                                    content
                                        .opacity(phase.isIdentity ? 1 : 0.35)
                                        .scaleEffect(phase.isIdentity ? 1 : 0.9)
                                }
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.vertical, 30)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { selectedID = nil }
                }
                .scrollTargetBehavior(.viewAligned)
                .background(Color(nsColor: .textBackgroundColor))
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
    }

    // MARK: 固定的词根卡片

    private var header: some View {
        VStack(spacing: 8) {
            Text(root.text)
                .scaledFont(46, weight: .bold, design: .rounded)
                .foregroundStyle(root.color)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            HStack(spacing: 8) {
                Text(root.kind.label)
                    .scaledFont(12, weight: .semibold)
                    .foregroundStyle(root.color)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(root.color.opacity(0.14), in: Capsule())
                if !root.meaning.isEmpty {
                    Text(root.meaning)
                        .scaledFont(18)
                }
                Button {
                    onAddWord()
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(root.color)
                }
                .buttonStyle(.plain)
                .help("添加单词")
            }
            if !root.note.isEmpty {
                Text(root.note)
                    .scaledFont(13)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        .background(root.color.opacity(0.08))
    }

    // MARK: 单词卡片

    private func card(_ word: WordEntry) -> some View {
        let isSelected = selectedID == word.id
        let formula = word.segments.count > 1
            ? word.segments.map { $0.text }.joined(separator: " + ")
            : ""
        let shape = RoundedRectangle(cornerRadius: 16)

        return VStack(spacing: 6) {
            Text(coloredSpelling(word, rootsByID))
                .scaledFont(32, weight: .semibold, design: .rounded)
            if !formula.isEmpty {
                Text(formula)
                    .scaledFont(13)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 20)
        .frame(maxWidth: 520)
        .background(shape.fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(
            shape.strokeBorder(
                isSelected ? root.color : Color.secondary.opacity(0.25),
                lineWidth: isSelected ? 2.5 : 1
            )
        )
        .contentShape(shape)
        .onTapGesture { selectedID = word.id }
        .wordMenu(word, actions)
        .padding(.horizontal, 20)
    }
}
