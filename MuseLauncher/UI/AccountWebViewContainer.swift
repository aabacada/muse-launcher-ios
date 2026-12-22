import ObjectiveC
import SwiftUI
import WebKit

private enum WebViewKeyboardHelper {
    private static let nilAccessoryBlock: @convention(block) (AnyObject) -> AnyObject? = { _ in nil }

    static func configure(_ webView: WKWebView) {
        if webView.scrollView.contentInsetAdjustmentBehavior != .never {
            webView.scrollView.contentInsetAdjustmentBehavior = .never
        }
        hideInputAccessoryBar(in: webView)
    }

    private static func hideInputAccessoryBar(in webView: WKWebView) {
        guard let target = webView.scrollView.subviews.first(where: {
            String(describing: type(of: $0)).hasPrefix("WKContent")
        }) else { return }

        let currentClass: AnyClass = type(of: target)
        let currentName = NSStringFromClass(currentClass)
        let suffix = "_NoInputAccessory"
        if currentName.hasSuffix(suffix) { return }

        let subclassName = currentName + suffix
        let subclass: AnyClass
        if let existing = NSClassFromString(subclassName) {
            subclass = existing
        } else {
            guard let created = objc_allocateClassPair(currentClass, subclassName, 0) else { return }
            let selector = #selector(getter: UIResponder.inputAccessoryView)
            if let method = class_getInstanceMethod(UIView.self, selector) {
                let imp = imp_implementationWithBlock(nilAccessoryBlock)
                class_addMethod(created, selector, imp, method_getTypeEncoding(method))
            }
            objc_registerClassPair(created)
            subclass = created
        }
        object_setClass(target, subclass)
    }
}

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
        } else {
            WebViewKeyboardHelper.configure(webView)
        }
    }

    private func attach(_ wv: WKWebView, to host: UIView) {
        wv.removeFromSuperview()
        wv.translatesAutoresizingMaskIntoConstraints = false
        WebViewKeyboardHelper.configure(wv)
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
    public var hasNotification: Bool = false
    @State private var pulse: Bool = false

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
                let dotColor = hasNotification ? palette.yellow : (account.logged ? palette.green : palette.dotOff)
                let dotSize = max(8, size * 0.24)
                Circle()
                    .fill(dotColor)
                    .frame(width: dotSize, height: dotSize)
                    .overlay(Circle().stroke(palette.railBg, lineWidth: 1.5))
                    .scaleEffect(hasNotification && pulse ? 1.12 : (hasNotification ? 0.92 : 1.0))
                    .opacity(hasNotification && pulse ? 0.55 : 1.0)
                    .animation(
                        hasNotification
                            ? .easeInOut(duration: 0.95).repeatForever(autoreverses: true)
                            : .default,
                        value: pulse
                    )
                    .offset(x: 2, y: 2)
                    .onAppear {
                        pulse = hasNotification
                    }
                    .onChange(of: hasNotification) { _, active in
                        pulse = active
                    }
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
