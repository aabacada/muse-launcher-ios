import SwiftUI
import UIKit

/// Native iOS selectable text sheet opened from Muse's injected "自由选词" menu item.
/// Uses `UITextView` so users can drag selection handles, double-tap words, copy, look up,
/// translate, or share any partial span without being blocked by web CSS/gesture handlers.
public struct SelectableTextSheetView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    public let text: String

    public init(text: String) {
        self.text = text
    }

    public var body: some View {
        let zh = Strings.isZh(state.languagePref)
        let p = state.palette
        NavigationStack {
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
