import SwiftUI
import WebKit

/// Thin UIViewRepresentable wrapper hosting the pooled `WKWebView` for the active account.
public struct AccountWebViewContainer: UIViewRepresentable {
    public let webView: WKWebView

    public func makeUIView(context: Context) -> UIView {
        let host = UIView()
        host.backgroundColor = .clear
        attach(webView, to: host)
        return host
    }

    public func updateUIView(_ uiView: UIView, context: Context) {
        if uiView.subviews.first !== webView {
            uiView.subviews.forEach { $0.removeFromSuperview() }
            attach(webView, to: uiView)
        }
    }

    private func attach(_ wv: WKWebView, to host: UIView) {
        wv.removeFromSuperview()
        wv.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(wv)
        NSLayoutConstraint.activate([
            wv.topAnchor.constraint(equalTo: host.topAnchor),
            wv.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            wv.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: host.trailingAnchor)
        ])
    }
}

/// Reusable square/rounded avatar view supporting custom PNG/SVG images or 1–2 char/Emoji text.
public struct AvatarBadgeView: View {
    public let account: Account
    public let size: CGFloat
    public let palette: ThemePalette
    public var showLoginDot: Bool = true

    public var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if account.hasImage, let uiImg = AvatarStore.shared.loadImage(for: account.id) {
                    Image(uiImage: uiImg)
                        .resizable()
                        .scaledToFill()
                } else {
                    Text(displayGlyph)
                        .font(.system(size: glyphFontSize, weight: .semibold))
                        .foregroundColor(palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(palette.cardBg)
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .stroke(palette.line, lineWidth: 1)
            )

            if showLoginDot {
                Circle()
                    .fill(account.logged ? palette.green : palette.dotOff)
                    .frame(width: max(8, size * 0.24), height: max(8, size * 0.24))
                    .overlay(Circle().stroke(palette.railBg, lineWidth: 1.5))
                    .offset(x: 2, y: 2)
            }
        }
        .frame(width: size, height: size)
    }

    private var displayGlyph: String {
        let trimmed = account.avatar.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "m" : String(trimmed.prefix(2))
    }

    private var glyphFontSize: CGFloat {
        displayGlyph.count >= 2 ? size * 0.38 : size * 0.48
    }
}
