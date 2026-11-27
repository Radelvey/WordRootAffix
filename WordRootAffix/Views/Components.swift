import SwiftUI
import AVFoundation

// MARK: - 显示模式

enum DisplayMode: String, CaseIterable, Identifiable {
    case radial
    case list
    case scroll

    var id: String { rawValue }

    var title: String {
        switch self {
        case .radial: return "放射图"
        case .list: return "列表"
        case .scroll: return "滑动"
        }
    }

    var icon: String {
        switch self {
        case .radial: return "circle.hexagongrid"
        case .list: return "list.bullet"
        case .scroll: return "rectangle.stack"
        }
    }
}

// MARK: - 字号缩放

/// 所有正文字体都经过这个修饰器，统一受“字号”滑块控制
struct ScaledFont: ViewModifier {
    @AppStorage(SettingsKey.fontScale) private var scale: Double = 1.0
    let size: CGFloat
    let weight: Font.Weight
    let design: Font.Design

    func body(content: Content) -> some View {
        content.font(.system(size: size * CGFloat(scale), weight: weight, design: design))
    }
}

extension View {
    func scaledFont(_ size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> some View {
        modifier(ScaledFont(size: size, weight: weight, design: design))
    }
}

// MARK: - 着色文本

/// 按拆解片段给单词着色
func coloredText(segments: [WordSegment], fallback: String, roots: [UUID: RootEntry]) -> AttributedString {
    var result = AttributedString()
    if segments.isEmpty {
        var plain = AttributedString(fallback)
        plain.foregroundColor = Color.primary
        return plain
    }
    for seg in segments {
        var part = AttributedString(seg.text)
        if let id = seg.rootID, let root = roots[id] {
            part.foregroundColor = root.color
        } else {
            part.foregroundColor = Color.primary
        }
        result += part
    }
    return result
}

func coloredSpelling(_ word: WordEntry, _ roots: [UUID: RootEntry]) -> AttributedString {
    coloredText(segments: word.segments, fallback: word.spelling, roots: roots)
}

// MARK: - 小组件

struct RootChip: View {
    let root: RootEntry

    var body: some View {
        Text(root.text)
            .scaledFont(13, weight: .semibold, design: .rounded)
            .foregroundStyle(root.color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(root.color.opacity(0.14), in: Capsule())
            .lineLimit(1)
    }
}

struct SectionTitle: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .scaledFont(12, weight: .semibold)
            .foregroundStyle(.secondary)
    }
}

// MARK: - 朗读

enum Speaker {
    static let synthesizer = AVSpeechSynthesizer()

    static func speak(_ text: String) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        synthesizer.speak(utterance)
    }
}

// MARK: - 单词操作

struct WordActions {
    var edit: (WordEntry) -> Void
    var removeFromRoot: (WordEntry) -> Void
    var delete: (WordEntry) -> Void
}

extension View {
    func wordMenu(_ word: WordEntry, _ actions: WordActions) -> some View {
        contextMenu {
            Button("编辑单词") { actions.edit(word) }
            Button("从当前词根中移除") { actions.removeFromRoot(word) }
            Divider()
            Button("删除单词", role: .destructive) { actions.delete(word) }
        }
    }
}
