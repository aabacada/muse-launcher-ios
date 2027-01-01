import SwiftUI
import UIKit

/// Native iOS text selection sheet opened from Muse's long-press menu OR the global
/// WKWebView context menu item "自由选词". Defaults to "分词选择" (word-segmentation chips
/// with tap & drag-sweep selection) and lets users switch to free `UITextView` selection.
public struct SelectableTextSheetView: View {
    public enum SelectMode: String, CaseIterable {
        case segment
        case free
    }

    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    public let text: String

    @State private var mode: SelectMode = .segment
    @State private var granularity: TextSegmentationHelper.Granularity = .word
    @State private var smartSpacing: Bool = true
    @State private var tokens: [TextSegmentationHelper.Token] = []
    @State private var selectedIds: Set<Int> = []
    @State private var chipFrames: [Int: CGRect] = [:]
    @State private var isDragging: Bool = false
    @State private var dragAddsSelection: Bool = true
    @State private var lastDragTokenId: Int?

    public init(text: String) {
        self.text = text
        _tokens = State(initialValue: TextSegmentationHelper.tokenize(text, granularity: .word))
    }

    private var assembledText: String {
        TextSegmentationHelper.assemble(tokens: tokens, selectedIds: selectedIds, smartSpacing: smartSpacing)
    }

    public var body: some View {
        let zh = Strings.isZh(state.languagePref)
        let p = state.palette
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $mode) {
                    Text(zh ? "分词选择" : "Word Select").tag(SelectMode.segment)
                    Text(zh ? "自由选词" : "Free Select").tag(SelectMode.free)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(p.chatBg)

                if mode == .segment {
                    segmentationContent(zh: zh, palette: p)
                } else {
                    freeSelectContent(zh: zh, palette: p)
                }
            }
            .background(p.chatBg)
            .navigationTitle(zh ? "自由选词" : "Select Text")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(zh ? "复制全文" : "Copy All") {
                        UIPasteboard.general.string = text
                        state.showToast(zh ? "已复制全部文字" : "Copied all text")
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(zh ? "完成" : "Done") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onChange(of: granularity) { _, newValue in
            tokens = TextSegmentationHelper.tokenize(text, granularity: newValue)
            selectedIds.removeAll()
            chipFrames.removeAll()
        }
    }

    @ViewBuilder
    private func segmentationContent(zh: Bool, palette p: ThemePalette) -> some View {
        VStack(spacing: 0) {
            segmentationToolbar(zh: zh, palette: p)

            HStack {
                Text(zh ? "点选单个词块，或按住左右扫滑连选多个词块" : "Tap chips or drag across chips to select")
                    .font(.caption2)
                    .foregroundColor(p.textMuted)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 4)

            ScrollView {
                paragraphChipsView(palette: p)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .coordinateSpace(name: "bigbang_grid")
                    .onPreferenceChange(ChipFramePreferenceKey.self) { frames in
                        chipFrames = frames
                    }
                    .simultaneousGesture(dragSweepGesture)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            bottomCopyBar(zh: zh, palette: p)
        }
    }

    @ViewBuilder
    private func segmentationToolbar(zh: Bool, palette p: ThemePalette) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                granularityChip(title: zh ? "智能分词" : "Words", value: .word, palette: p)
                granularityChip(title: zh ? "按字拆分" : "Chars", value: .character, palette: p)
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(p.fillTertiary))

            Spacer()

            Toggle(zh ? "智能空格" : "Spacing", isOn: $smartSpacing)
                .toggleStyle(.button)
                .controlSize(.mini)
                .tint(p.blue)
                .font(.caption2.weight(.medium))

            Button(zh ? "全选" : "All") {
                selectedIds = Set(tokens.map(\.id))
            }
            .font(.caption.weight(.medium))
            .foregroundColor(p.blue)

            Button(zh ? "清空" : "Clear") {
                selectedIds.removeAll()
            }
            .font(.caption.weight(.medium))
            .foregroundColor(p.textMuted)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(p.fillTertiary.opacity(0.45))
        .overlay(alignment: .top) { Divider().background(p.line) }
        .overlay(alignment: .bottom) { Divider().background(p.line) }
    }

    @ViewBuilder
    private func granularityChip(title: String, value: TextSegmentationHelper.Granularity, palette p: ThemePalette) -> some View {
        let active = granularity == value
        Button {
            granularity = value
        } label: {
            Text(title)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .foregroundColor(active ? p.textPrimary : p.textMuted)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(active ? p.chatBg : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func paragraphChipsView(palette p: ThemePalette) -> some View {
        let grouped = Dictionary(grouping: tokens, by: \.paragraphIndex)
        let paraKeys = grouped.keys.sorted()
        VStack(alignment: .leading, spacing: 10) {
            ForEach(paraKeys, id: \.self) { paraIdx in
                let rowTokens = grouped[paraIdx] ?? []
                ChipFlowLayout(spacing: 6, lineSpacing: 7) {
                    ForEach(rowTokens) { tok in
                        let selected = selectedIds.contains(tok.id)
                        Text(tok.text)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(selected ? p.accentText : p.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(selected ? p.blue : p.fillTertiary)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .stroke(selected ? Color.clear : p.line, lineWidth: 0.7)
                            )
                            .background(
                                GeometryReader { geo in
                                    Color.clear.preference(
                                        key: ChipFramePreferenceKey.self,
                                        value: [tok.id: geo.frame(in: .named("bigbang_grid"))]
                                    )
                                }
                            )
                            .onTapGesture {
                                if selected {
                                    selectedIds.remove(tok.id)
                                } else {
                                    selectedIds.insert(tok.id)
                                }
                            }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var dragSweepGesture: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .named("bigbang_grid"))
            .onChanged { value in
                guard let hitId = hitTokenId(at: value.location) else { return }
                if !isDragging {
                    isDragging = true
                    dragAddsSelection = !selectedIds.contains(hitId)
                    lastDragTokenId = nil
                }
                if lastDragTokenId != hitId {
                    lastDragTokenId = hitId
                    if dragAddsSelection {
                        selectedIds.insert(hitId)
                    } else {
                        selectedIds.remove(hitId)
                    }
                }
            }
            .onEnded { _ in
                isDragging = false
                lastDragTokenId = nil
            }
    }

    private func hitTokenId(at point: CGPoint) -> Int? {
        for (id, rect) in chipFrames where rect.insetBy(dx: -2, dy: -2).contains(point) {
            return id
        }
        return nil
    }

    @ViewBuilder
    private func bottomCopyBar(zh: Bool, palette p: ThemePalette) -> some View {
        let preview = assembledText
        let count = selectedIds.count
        let charCount = preview.count

        VStack(spacing: 8) {
            HStack {
                Text(count == 0
                     ? (zh ? "尚未选中词块" : "No chips selected")
                     : (zh ? "已选 \(count) 个词块 · 共 \(charCount) 字" : "\(count) chips · \(charCount) chars"))
                    .font(.caption.weight(.medium))
                    .foregroundColor(p.textMuted)
                Spacer()
                if count > 0 {
                    Button(zh ? "取消选择" : "Clear") {
                        selectedIds.removeAll()
                    }
                    .font(.caption.weight(.medium))
                    .foregroundColor(.red)
                }
            }

            ScrollView {
                Text(count == 0
                     ? (zh ? "点击上方词块即可实时拼接预览并一键复制…" : "Tap chips above to preview and copy…")
                     : preview)
                    .font(.footnote)
                    .foregroundColor(count == 0 ? p.textDim : p.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
            .frame(minHeight: 38, maxHeight: 74)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.chatBg))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(p.line, lineWidth: 0.7))

            Button {
                guard !preview.isEmpty else { return }
                UIPasteboard.general.string = preview
                state.showToast(zh ? "已复制选中内容（\(charCount) 字）" : "Copied \(charCount) chars")
            } label: {
                Text(count == 0
                     ? (zh ? "复制所选内容" : "Copy Selected")
                     : (zh ? "复制所选内容（\(charCount) 字）" : "Copy Selected (\(charCount))"))
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .tint(p.blue)
            .disabled(count == 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(p.fillTertiary.opacity(0.55))
        .overlay(alignment: .top) { Divider().background(p.line) }
    }

    @ViewBuilder
    private func freeSelectContent(zh: Bool, palette p: ThemePalette) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "text.cursor")
                    .font(.caption)
                    .foregroundColor(p.blue)
                Text(zh
                     ? "长按或双击文字即可自由拖选部分内容，选中后可拷贝、翻译或查询"
                     : "Long-press or double-tap to select part of the message.")
                    .font(.caption)
                    .foregroundColor(p.textMuted)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(p.fillTertiary.opacity(0.65))

            SelectableUITextView(text: text, palette: p)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 8)
        }
    }
}

private struct ChipFramePreferenceKey: PreferenceKey {
    static var defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, rhs in rhs })
    }
}

private struct ChipFlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
            usedWidth = max(usedWidth, x - spacing)
        }
        return CGSize(width: maxWidth.isFinite ? maxWidth : usedWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
    }
}

private struct SelectableUITextView: UIViewRepresentable {
    let text: String
    let palette: ThemePalette

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.isScrollEnabled = true
        tv.dataDetectorTypes = []
        tv.backgroundColor = .clear
        tv.alwaysBounceVertical = true
        tv.textContainerInset = UIEdgeInsets(top: 14, left: 10, bottom: 24, right: 10)
        applyContent(to: tv)
        return tv
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        if uiView.text != text {
            applyContent(to: uiView)
        } else {
            uiView.textColor = UIColor(palette.textPrimary)
            uiView.tintColor = UIColor(palette.blue)
        }
    }

    private func applyContent(to tv: UITextView) {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 5
        tv.attributedText = NSAttributedString(
            string: text,
            attributes: [
                .font: UIFont.systemFont(ofSize: 16),
                .foregroundColor: UIColor(palette.textPrimary),
                .paragraphStyle: style
            ]
        )
        tv.tintColor = UIColor(palette.blue)
    }
}
