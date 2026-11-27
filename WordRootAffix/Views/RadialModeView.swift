import SwiftUI

// MARK: - 布局计算

/// 放射图布局：中心是词根，单词按同心圆环排布，单词多时自动增加外圈。
struct RadialLayout {
    let size: CGSize
    let center: CGPoint
    let centerRadius: CGFloat
    let positions: [CGPoint]
    let nodeSizes: [CGSize]
    /// “滚动到这里”时，词根圆圈上方留一点空隙的 y 坐标
    let anchorY: CGFloat

    init(words: [WordEntry], scale: CGFloat, rootText: String, viewport: CGSize, reservePanel: Bool) {
        let fontSize = 17 * scale
        let nodeH = fontSize * 2.0
        let rootFont = 26 * scale
        let cr = max(70 * scale, (CGFloat(rootText.count) * rootFont * 0.62 + 56) / 2)

        var sizes: [CGSize] = []
        for w in words {
            let chars = CGFloat(max(w.spelling.count, 3))
            sizes.append(CGSize(width: chars * fontSize * 0.6 + 34, height: nodeH))
        }
        let maxW = sizes.map { $0.width }.max() ?? 100

        // 分环
        var ringCounts: [Int] = []
        var ringRadii: [CGFloat] = []
        var remaining = words.count
        var radius = cr + maxW / 2 + 56 * scale
        let slot = maxW * 1.04
        while remaining > 0 {
            let capacity = max(3, Int((2 * CGFloat.pi * radius) / slot))
            let n = min(capacity, remaining)
            ringCounts.append(n)
            ringRadii.append(radius)
            remaining -= n
            radius += nodeH * 1.9
        }

        // 四周留足空间给悬浮气泡（在单词下方）
        let maxR = ringRadii.last ?? (cr + 80)
        let needW = 2 * (maxR + maxW / 2) + 220
        let needH = 2 * (maxR + nodeH / 2) + 170
        let factor = max(1, min(viewport.width / needW, viewport.height / needH, 1.7))
        let scaledRadii = ringRadii.map { $0 * factor }
        let scaledMax = maxR * factor

        let contentW = max(2 * (scaledMax + maxW / 2) + 220, viewport.width)
        let baseH = max(2 * (scaledMax + nodeH / 2) + 170, viewport.height)
        let c = CGPoint(x: contentW / 2, y: baseH / 2)

        var pts: [CGPoint] = []
        for (ringIndex, count) in ringCounts.enumerated() {
            let r = scaledRadii[ringIndex]
            let offset: CGFloat = ringIndex % 2 == 0 ? 0 : CGFloat.pi / CGFloat(count)
            for j in 0..<count {
                let angle = -CGFloat.pi / 2 + 2 * CGFloat.pi * CGFloat(j) / CGFloat(count) + offset
                pts.append(CGPoint(x: c.x + r * cos(angle), y: c.y + r * sin(angle)))
            }
        }

        // 详情卡片弹出时，需要把词根圆圈滚到靠上的位置；内容不够高时补出下方的滚动空间
        let anchor = max(0, c.y - cr - 40)
        let extra: CGFloat = reservePanel ? max(0, anchor + viewport.height - baseH) : 0

        self.size = CGSize(width: contentW, height: baseH + extra)
        self.center = c
        self.centerRadius = cr
        self.positions = pts
        self.nodeSizes = sizes
        self.anchorY = anchor
    }
}

private struct CenterFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

// MARK: - 放射图

struct RadialModeView: View {
    let root: RootEntry
    let words: [WordEntry]
    let rootsByID: [UUID: RootEntry]
    @Binding var selectedID: UUID?
    let actions: WordActions
    var onAddWord: () -> Void

    @AppStorage(SettingsKey.fontScale) private var scale: Double = 1.0
    @State private var hoveredID: UUID?
    @State private var hoverTask: Task<Void, Never>?
    @State private var centerHover = false
    @State private var centerFrame: CGRect = .zero

    private let service = TranslationService.shared

    var body: some View {
        GeometryReader { geo in
            let layout = RadialLayout(
                words: words,
                scale: CGFloat(scale),
                rootText: root.text,
                viewport: geo.size,
                reservePanel: selectedID != nil
            )
            let selected = words.first { $0.id == selectedID }
            // 卡片最高只能到词根圆圈下方一点，不能盖住圆圈
            let panelTop = max(centerFrame.maxY + 28, 12)
            let panelMax = max(160, geo.size.height - panelTop - 12)

            ScrollViewReader { proxy in
                ScrollView([.horizontal, .vertical]) {
                    canvasContent(layout)
                }
                .onChange(of: selectedID) { old, new in
                    handleSelectionChange(old, new, proxy)
                }
            }
            .coordinateSpace(.named("radialViewport"))
            .onPreferenceChange(CenterFrameKey.self) { centerFrame = $0 }
            .overlay(alignment: .bottom) {
                DetailOverlay(
                    word: selected,
                    contextRoot: root,
                    rootsByID: rootsByID,
                    actions: actions,
                    maxHeight: panelMax,
                    selectedID: $selectedID
                )
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    // MARK: 内容

    private func canvasContent(_ layout: RadialLayout) -> some View {
        ZStack(alignment: .topLeading) {
            // 点空白处：取消选中，详情卡片消失
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { selectedID = nil }

            arrows(layout)
            centerCircle(layout)

            ForEach(Array(words.enumerated()), id: \.element.id) { index, word in
                node(word, layout, index)
            }

            Color.clear
                .frame(width: 1, height: 1)
                .id("contentTop")
            Color.clear
                .frame(width: 1, height: 1)
                .id("rootAnchor")
                .padding(.leading, layout.center.x)
                .padding(.top, layout.anchorY)
        }
        .frame(width: layout.size.width, height: layout.size.height)
    }

    private func handleSelectionChange(_ old: UUID?, _ new: UUID?, _ proxy: ScrollViewProxy) {
        if old == nil && new != nil {
            // 刚弹出卡片：把词根圆圈滚到靠上，给卡片腾出最大空间
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo("rootAnchor", anchor: .top)
                }
            }
        } else if new == nil {
            withAnimation(.easeInOut(duration: 0.3)) {
                proxy.scrollTo("contentTop", anchor: .top)
            }
        }
    }

    // 箭头：从中心圆指向每个单词
    private func arrows(_ layout: RadialLayout) -> some View {
        let color = root.color
        let ids = words.map { $0.id }
        let selected = selectedID
        return Canvas { ctx, _ in
            for (i, p) in layout.positions.enumerated() {
                let dx = p.x - layout.center.x
                let dy = p.y - layout.center.y
                let dist = hypot(dx, dy)
                if dist < 1 { continue }
                let ux = dx / dist
                let uy = dy / dist

                let start = CGPoint(
                    x: layout.center.x + ux * (layout.centerRadius + 4),
                    y: layout.center.y + uy * (layout.centerRadius + 4)
                )

                let halfW = layout.nodeSizes[i].width / 2 + 4
                let halfH = layout.nodeSizes[i].height / 2 + 4
                let tx = abs(ux) > 0.0001 ? halfW / abs(ux) : CGFloat.infinity
                let ty = abs(uy) > 0.0001 ? halfH / abs(uy) : CGFloat.infinity
                let t = min(tx, ty)
                let end = CGPoint(x: p.x - ux * t, y: p.y - uy * t)

                let isSelected = ids[i] == selected
                let lineColor = color.opacity(isSelected ? 0.95 : 0.5)

                var line = Path()
                line.move(to: start)
                line.addLine(to: end)
                ctx.stroke(
                    line,
                    with: .color(lineColor),
                    style: StrokeStyle(lineWidth: isSelected ? 2.6 : 1.4, lineCap: .round)
                )

                // 箭头头部
                let headLength: CGFloat = isSelected ? 13 : 10
                let headWidth: CGFloat = isSelected ? 6 : 5
                let base = CGPoint(x: end.x - ux * headLength, y: end.y - uy * headLength)
                let left = CGPoint(x: base.x - uy * headWidth, y: base.y + ux * headWidth)
                let right = CGPoint(x: base.x + uy * headWidth, y: base.y - ux * headWidth)
                var head = Path()
                head.move(to: end)
                head.addLine(to: left)
                head.addLine(to: right)
                head.closeSubpath()
                ctx.fill(head, with: .color(lineColor))
            }
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .allowsHitTesting(false)
    }

    // 中心圆：悬停时整个圆变成大加号，点击添加单词
    private func centerCircle(_ layout: RadialLayout) -> some View {
        let diameter = layout.centerRadius * 2
        let subtitle = root.meaning.isEmpty ? root.kind.label : root.kind.label + " · " + root.meaning
        return ZStack {
            Circle().fill(root.color.opacity(0.16))
            Circle().strokeBorder(root.color, lineWidth: 3)
            VStack(spacing: 4) {
                Text(root.text)
                    .scaledFont(26, weight: .bold, design: .rounded)
                    .foregroundStyle(root.color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(subtitle)
                    .scaledFont(12)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            }
            .padding(14)
            .opacity(centerHover ? 0 : 1)

            if centerHover {
                Circle().fill(root.color)
                Image(systemName: "plus")
                    .font(.system(size: diameter * 0.5, weight: .bold))
                    .foregroundStyle(Color.white)
            }
        }
        .frame(width: diameter, height: diameter)
        .contentShape(Circle())
        .animation(.easeInOut(duration: 0.12), value: centerHover)
        .onHover { inside in centerHover = inside }
        .onTapGesture { onAddWord() }
        .help("添加单词到 “\(root.text)”")
        .background(
            GeometryReader { g in
                Color.clear.preference(
                    key: CenterFrameKey.self,
                    value: g.frame(in: .named("radialViewport"))
                )
            }
        )
        .position(layout.center)
    }

    private func node(_ word: WordEntry, _ layout: RadialLayout, _ index: Int) -> some View {
        let isSelected = selectedID == word.id
        let isHovered = hoveredID == word.id
        let size = layout.nodeSizes[index]
        let fill = isSelected ? root.color.opacity(0.2) : Color(nsColor: .controlBackgroundColor)
        let stroke = isSelected ? root.color : Color.secondary.opacity(0.35)

        return Text(coloredSpelling(word, rootsByID))
            .scaledFont(17, weight: .medium, design: .rounded)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: size.width, height: size.height)
            .background(Capsule().fill(fill))
            .overlay(Capsule().strokeBorder(stroke, lineWidth: isSelected ? 2 : 1))
            .overlay(alignment: .bottom) {
                // 悬浮气泡显示在单词下方，可以盖住别的单词
                if isHovered {
                    HoverBubble(word: word)
                        .alignmentGuide(.bottom) { d in d[.top] - 8 }
                }
            }
            .contentShape(Capsule())
            .onTapGesture { selectedID = word.id }
            .onHover { inside in handleHover(inside, word) }
            .wordMenu(word, actions)
            .position(layout.positions[index])
            .zIndex(isHovered ? 100 : (isSelected ? 10 : 0))
    }

    private func handleHover(_ inside: Bool, _ word: WordEntry) {
        if inside {
            hoveredID = word.id
            hoverTask?.cancel()
            let id = word.id
            hoverTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, hoveredID == id else { return }
                await service.fill(word)
            }
        } else if hoveredID == word.id {
            hoveredID = nil
        }
    }
}

// MARK: - 悬浮气泡

struct HoverBubble: View {
    let word: WordEntry
    private let service = TranslationService.shared

    var body: some View {
        Group {
            if !word.displayMeaning.isEmpty {
                Text(word.displayMeaning)
            } else if let message = service.failures[word.id] {
                Text(message).foregroundStyle(.red)
            } else {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("翻译中…")
                }
            }
        }
        .scaledFont(14)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: 260)
        .fixedSize(horizontal: false, vertical: true)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.3)))
        .shadow(radius: 4, y: 2)
        .allowsHitTesting(false)
    }
}
