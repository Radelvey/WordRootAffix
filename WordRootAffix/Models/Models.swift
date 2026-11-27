import Foundation
import SwiftData
import SwiftUI
import AppKit

// MARK: - 基础枚举与工具

enum RootKind: String, CaseIterable, Identifiable, Codable {
    case prefix
    case root
    case suffix

    var id: String { rawValue }

    var label: String {
        switch self {
        case .prefix: return "前缀"
        case .root: return "词根"
        case .suffix: return "后缀"
        }
    }

    var sortOrder: Int {
        switch self {
        case .prefix: return 0
        case .root: return 1
        case .suffix: return 2
        }
    }
}

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum Palette {
    static let hexes: [String] = [
        "#E4572E", "#2E86AB", "#2FA36B", "#9B5DE5", "#F59E0B",
        "#D6336C", "#0EA5A4", "#6D5DFC", "#B5651D", "#4C9F38"
    ]

    /// 前 10 个用精选色，之后按黄金角度轮转色相，保证导入大量词根时颜色也不重复得太明显
    static func hex(at index: Int) -> String {
        if index >= 0 && index < hexes.count { return hexes[index] }
        let hue = (Double(abs(index)) * 0.618033988749895).truncatingRemainder(dividingBy: 1.0)
        let color = NSColor(hue: CGFloat(hue), saturation: 0.6, brightness: 0.78, alpha: 1)
        guard let rgb = color.usingColorSpace(.sRGB) else { return hexes[0] }
        let r = Int((rgb.redComponent * 255).rounded())
        let g = Int((rgb.greenComponent * 255).rounded())
        let b = Int((rgb.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var value: UInt64 = 0
        Scanner(string: s).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }

    func toHex() -> String {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return "#808080" }
        let r = Int((c.redComponent * 255).rounded())
        let g = Int((c.greenComponent * 255).rounded())
        let b = Int((c.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

// MARK: - 拆解片段

/// 单词拆解后的一个片段。rootID 为空表示“未关联任何词根/词缀”。
struct WordSegment: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var text: String
    var rootID: UUID?
}

/// 把 "spect/spec"、"in-"、"-ion" 这样的文本拆成可匹配的小写变体
func rootVariants(_ text: String) -> [String] {
    let separators = CharacterSet(charactersIn: "/,，、;； ")
    let hyphens = CharacterSet(charactersIn: "-–—－ ")
    return text.lowercased()
        .components(separatedBy: separators)
        .map { $0.trimmingCharacters(in: hyphens) }
        .filter { !$0.isEmpty }
}

// MARK: - 词根/词缀

@Model
final class RootEntry {
    var id: UUID = UUID()
    /// 用户输入的原样文本，如 "spect/spec"、"in-"、"-ion"
    var text: String = ""
    var kindRaw: String = RootKind.root.rawValue
    var meaning: String = ""
    var note: String = ""
    var colorHex: String = "#2E86AB"
    var createdAt: Date = Date()

    @Relationship(inverse: \WordEntry.roots) var words: [WordEntry] = []

    init(text: String, kind: RootKind, meaning: String = "", note: String = "", colorHex: String) {
        self.id = UUID()
        self.text = text
        self.kindRaw = kind.rawValue
        self.meaning = meaning
        self.note = note
        self.colorHex = colorHex
        self.createdAt = Date()
    }

    var kind: RootKind {
        get { RootKind(rawValue: kindRaw) ?? .root }
        set { kindRaw = newValue.rawValue }
    }

    var color: Color { Color(hex: colorHex) }

    /// 匹配用的变体：小写、去掉连字符，按 / , ， 、 ; 空格 分隔
    var variants: [String] { rootVariants(text) }

    var sortedWords: [WordEntry] {
        words.sorted { $0.spelling.localizedCaseInsensitiveCompare($1.spelling) == .orderedAscending }
    }
}

// MARK: - 单词

@Model
final class WordEntry {
    var id: UUID = UUID()
    var spelling: String = ""
    /// 用户自己填写的释义（优先显示）
    var meaning: String = ""
    /// 机器翻译缓存（API 或系统翻译）
    var autoTranslation: String = ""
    /// 例句，多条用换行分隔
    var example: String = ""
    var note: String = ""
    var createdAt: Date = Date()
    var segments: [WordSegment] = []

    var roots: [RootEntry] = []

    init(spelling: String, meaning: String = "", example: String = "", note: String = "") {
        self.id = UUID()
        self.spelling = spelling
        self.meaning = meaning
        self.example = example
        self.note = note
        self.createdAt = Date()
    }

    var displayMeaning: String {
        meaning.isEmpty ? autoTranslation : meaning
    }

    /// 按在单词中出现的顺序排列的词根，其余关联词根追加在后面
    func orderedRoots(_ lookup: [UUID: RootEntry]) -> [RootEntry] {
        var seen = Set<UUID>()
        var result: [RootEntry] = []
        for seg in segments {
            if let id = seg.rootID, !seen.contains(id), let r = lookup[id] {
                seen.insert(id)
                result.append(r)
            }
        }
        for r in roots where !seen.contains(r.id) {
            seen.insert(r.id)
            result.append(r)
        }
        return result
    }
}

// MARK: - 自动拆解

enum WordSplitter {
    private struct Piece {
        let chars: [Character]
        let rootID: UUID
        let kind: RootKind
    }

    /// 用已有词根/词缀自动拆解单词。
    /// 规则：前缀只匹配词首，后缀只匹配词尾，词根匹配任意位置；
    /// 优先让未匹配字符最少，其次让片段数最少。
    static func split(_ spelling: String, roots: [RootEntry]) -> [WordSegment] {
        let original = Array(spelling.trimmed)
        guard !original.isEmpty else { return [] }

        let lowered = Array(String(original).lowercased())
        let chars = lowered.count == original.count ? lowered : original
        let n = original.count

        var pieces: [Piece] = []
        for r in roots {
            let kind = r.kind
            for v in r.variants {
                pieces.append(Piece(chars: Array(v), rootID: r.id, kind: kind))
            }
        }
        pieces.sort { $0.chars.count > $1.chars.count }

        let inf = Int.max / 4
        var cost = [Int](repeating: inf, count: n + 1)
        var prev = [Int](repeating: 0, count: n + 1)
        var via = [UUID?](repeating: nil, count: n + 1)
        cost[0] = 0

        for i in 0..<n {
            if cost[i] >= inf { continue }

            // 未匹配的单个字符：代价最高，保证“匹配得越多越好”
            if cost[i] + 1000 < cost[i + 1] {
                cost[i + 1] = cost[i] + 1000
                prev[i + 1] = i
                via[i + 1] = nil
            }

            for p in pieces {
                let len = p.chars.count
                let end = i + len
                if end > n { continue }
                if p.kind == .prefix && i != 0 { continue }
                if p.kind == .suffix && end != n { continue }
                if chars[i..<end].elementsEqual(p.chars) {
                    // 每个片段代价约 100（片段越少越好）；词根越长代价略低，
                    // 这样 inspection 会拆成 in + spect + ion，而不是 in + spec + tion
                    let pieceCost = 100 - (p.kind == .root ? len : 0)
                    if cost[i] + pieceCost < cost[end] {
                        cost[end] = cost[i] + pieceCost
                        prev[end] = i
                        via[end] = p.rootID
                    }
                }
            }
        }

        var parts: [(start: Int, end: Int, rootID: UUID?)] = []
        var index = n
        while index > 0 {
            let p = prev[index]
            parts.append((start: p, end: index, rootID: via[index]))
            index = p
        }
        parts.reverse()

        var segments: [WordSegment] = []
        for part in parts {
            let text = String(original[part.start..<part.end])
            if part.rootID == nil, let last = segments.last, last.rootID == nil {
                segments[segments.count - 1].text += text
            } else {
                segments.append(WordSegment(text: text, rootID: part.rootID))
            }
        }
        return pruneLonelySingles(segments)
    }

    /// 单个字母的词缀（如 a-、e-）如果两边都没有别的词根词缀相伴，多半是巧合，取消关联
    private static func pruneLonelySingles(_ input: [WordSegment]) -> [WordSegment] {
        var segs = input
        for i in segs.indices {
            guard segs[i].rootID != nil, segs[i].text.count == 1 else { continue }
            let leftMatched = i > 0 && segs[i - 1].rootID != nil
            let rightMatched = i + 1 < segs.count && segs[i + 1].rootID != nil
            if !leftMatched && !rightMatched {
                segs[i].rootID = nil
            }
        }
        var merged: [WordSegment] = []
        for s in segs {
            if s.rootID == nil, let last = merged.last, last.rootID == nil {
                merged[merged.count - 1].text += s.text
            } else {
                merged.append(s)
            }
        }
        return merged
    }

    /// 把片段文本按原单词的大小写重新切片（片段长度之和必须等于单词长度）
    static func normalized(_ segments: [WordSegment], spelling: String) -> [WordSegment] {
        let chars = Array(spelling)
        var idx = 0
        var out: [WordSegment] = []
        for s in segments where !s.text.isEmpty {
            let len = s.text.count
            if idx + len > chars.count { break }
            var copy = s
            copy.text = String(chars[idx..<(idx + len)])
            out.append(copy)
            idx += len
        }
        return out
    }
}
