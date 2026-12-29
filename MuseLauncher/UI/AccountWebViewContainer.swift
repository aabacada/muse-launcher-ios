import ObjectiveC
import SwiftUI
import WebKit

enum WebViewKeyboardHelper {
    private static let nilAccessoryBlock: @convention(block) (AnyObject) -> AnyObject? = { _ in nil }
    private static var transitionStateKey: UInt8 = 0

    private final class TransitionLockState: NSObject {
        var lockedUntil: CFAbsoluteTime = 0
    }

    static func configure(_ webView: WKWebView) {
        if webView.scrollView.contentInsetAdjustmentBehavior != .never {
            webView.scrollView.contentInsetAdjustmentBehavior = .never
        }
        hideInputAccessoryBar(in: webView)
        installScrollGuard(in: webView)
    }

    static func isFixedViewport(_ scrollView: UIScrollView) -> Bool {
        scrollView.bounds.height > 0
            && scrollView.contentSize.height <= scrollView.bounds.height + 24
            && scrollView.contentOffset.y <= 2
    }

    static func lockTransition(for scrollView: UIScrollView, duration: TimeInterval) {
        let state = lockState(for: scrollView)
        state.lockedUntil = max(state.lockedUntil, CFAbsoluteTimeGetCurrent() + duration)
        if scrollView.contentOffset.y != 0 {
            scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: 0), animated: false)
        }
    }

    static func shouldClampVerticalOffset(_ scrollView: UIScrollView, target: CGPoint) -> Bool {
        if target.y == 0 { return false }
        if scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating {
            return false
        }
        if let state = objc_getAssociatedObject(scrollView, &transitionStateKey) as? TransitionLockState,
           CFAbsoluteTimeGetCurrent() < state.lockedUntil {
            return true
        }
        if scrollView.bounds.height > 0
            && scrollView.contentSize.height > 0
            && scrollView.contentSize.height <= scrollView.bounds.height + 24
            && scrollView.contentOffset.y <= 2 {
            return true
        }
        return false
    }

    private static func lockState(for scrollView: UIScrollView) -> TransitionLockState {
        if let existing = objc_getAssociatedObject(scrollView, &transitionStateKey) as? TransitionLockState {
            return existing
        }
        let created = TransitionLockState()
        objc_setAssociatedObject(scrollView, &transitionStateKey, created, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return created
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

    private static func installScrollGuard(in webView: WKWebView) {
        let scrollView = webView.scrollView
        let currentClass: AnyClass = type(of: scrollView)
        let currentName = NSStringFromClass(currentClass)
        let suffix = "_KeyboardGuard"
        if currentName.hasSuffix(suffix) { return }

        let subclassName = currentName + suffix
        let subclass: AnyClass
        if let existing = NSClassFromString(subclassName) {
            subclass = existing
        } else {
            guard let created = objc_allocateClassPair(currentClass, subclassName, 0) else { return }

            let setOffsetSel = #selector(setter: UIScrollView.contentOffset)
            if let method = class_getInstanceMethod(currentClass, setOffsetSel) {
                let origIMP = class_getMethodImplementation(currentClass, setOffsetSel)
                let origFunc = unsafeBitCast(
                    origIMP,
                    to: (@convention(c) (AnyObject, Selector, CGPoint) -> Void).self
                )
                let block: @convention(block) (AnyObject, CGPoint) -> Void = { obj, point in
                    var adjusted = point
                    if let sv = obj as? UIScrollView,
                       WebViewKeyboardHelper.shouldClampVerticalOffset(sv, target: adjusted) {
                        adjusted.y = 0
                    }
                    origFunc(obj, setOffsetSel, adjusted)
                }
                let imp = imp_implementationWithBlock(block)
                class_addMethod(created, setOffsetSel, imp, method_getTypeEncoding(method))
            }

            let setOffsetAnimSel = #selector(UIScrollView.setContentOffset(_:animated:))
            if let method = class_getInstanceMethod(currentClass, setOffsetAnimSel) {
                let origIMP = class_getMethodImplementation(currentClass, setOffsetAnimSel)
                let origFunc = unsafeBitCast(
                    origIMP,
                    to: (@convention(c) (AnyObject, Selector, CGPoint, ObjCBool) -> Void).self
                )
                let block: @convention(block) (AnyObject, CGPoint, ObjCBool) -> Void = { obj, point, animated in
                    var adjusted = point
                    var anim = animated
                    if let sv = obj as? UIScrollView,
                       WebViewKeyboardHelper.shouldClampVerticalOffset(sv, target: adjusted) {
                        adjusted.y = 0
                        anim = ObjCBool(false)
                    }
                    origFunc(obj, setOffsetAnimSel, adjusted, anim)
                }
                let imp = imp_implementationWithBlock(block)
                class_addMethod(created, setOffsetAnimSel, imp, method_getTypeEncoding(method))
            }

            objc_registerClassPair(created)
            subclass = created
        }
        object_setClass(scrollView, subclass)
    }
}

private final class WebViewHostView: UIView {
    private weak var hostedWebView: WKWebView?
    private var webViewBottomConstraint: NSLayoutConstraint?
    private var currentKeyboardOverlap: CGFloat = 0
    private var lastKeyboardEndFrameInScreen: CGRect = .zero
    private var isKeyboardVisible: Bool = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        let nc = NotificationCenter.default
        nc.addObserver(
            self,
            selector: #selector(handleKeyboardWillChangeFrame(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil
        )
        nc.addObserver(
            self,
            selector: #selector(handleKeyboardWillHide(_:)),
            name: UIResponder.keyboardWillHideNotification,
            object: nil
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func attach(_ wv: WKWebView) {
        if hostedWebView === wv && wv.superview === self {
            WebViewKeyboardHelper.configure(wv)
            return
        }
        subviews.forEach { $0.removeFromSuperview() }
        webViewBottomConstraint = nil
        hostedWebView = wv

        wv.removeFromSuperview()
        wv.translatesAutoresizingMaskIntoConstraints = false
        WebViewKeyboardHelper.configure(wv)
        addSubview(wv)

        let bottom = wv.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -currentKeyboardOverlap)
        webViewBottomConstraint = bottom
        NSLayoutConstraint.activate([
            wv.topAnchor.constraint(equalTo: topAnchor),
            bottom,
            wv.leadingAnchor.constraint(equalTo: leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard isKeyboardVisible, !lastKeyboardEndFrameInScreen.isEmpty else { return }
        let overlap = computeOverlap(forScreenKeyboardFrame: lastKeyboardEndFrameInScreen)
        if abs(overlap - currentKeyboardOverlap) > 0.5 {
            currentKeyboardOverlap = overlap
            webViewBottomConstraint?.constant = -overlap
        }
    }

    private func computeOverlap(forScreenKeyboardFrame endFrame: CGRect) -> CGFloat {
        guard let window else { return 0 }
        let endFrameInWindow = window.convert(endFrame, from: nil)
        let hostFrameInWindow = convert(bounds, to: window)
        return max(0, hostFrameInWindow.maxY - endFrameInWindow.minY)
    }

    @objc private func handleKeyboardWillChangeFrame(_ note: Notification) {
        guard let userInfo = note.userInfo,
              let endFrame = (userInfo[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue else {
            return
        }
        let duration = (userInfo[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0.25
        let rawCurve = (userInfo[UIResponder.keyboardAnimationCurveUserInfoKey] as? NSNumber)?.uintValue ?? 7
        let overlap = computeOverlap(forScreenKeyboardFrame: endFrame)
        lastKeyboardEndFrameInScreen = endFrame
        isKeyboardVisible = overlap > 0.5
        applyKeyboardOverlap(overlap, duration: duration, rawCurve: rawCurve)
    }

    @objc private func handleKeyboardWillHide(_ note: Notification) {
        let userInfo = note.userInfo
        let duration = (userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0.25
        let rawCurve = (userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? NSNumber)?.uintValue ?? 7
        isKeyboardVisible = false
        lastKeyboardEndFrameInScreen = .zero
        applyKeyboardOverlap(0, duration: duration, rawCurve: rawCurve)
    }

    private func applyKeyboardOverlap(_ overlap: CGFloat, duration: Double, rawCurve: UInt) {
        guard abs(currentKeyboardOverlap - overlap) > 0.5 else { return }
        if let sv = hostedWebView?.scrollView, WebViewKeyboardHelper.isFixedViewport(sv) {
            WebViewKeyboardHelper.lockTransition(for: sv, duration: max(duration, 0.25) + 0.30)
        }
        currentKeyboardOverlap = overlap
        webViewBottomConstraint?.constant = -overlap
        if duration > 0.01 {
            let options = UIView.AnimationOptions(
                rawValue: (rawCurve << 16)
                    | UIView.AnimationOptions.beginFromCurrentState.rawValue
                    | UIView.AnimationOptions.allowUserInteraction.rawValue
            )
            UIView.animate(withDuration: duration, delay: 0, options: options) {
                self.layoutIfNeeded()
            }
        } else {
            layoutIfNeeded()
        }
    }
}

/// Thin UIViewRepresentable wrapper hosting the pooled `WKWebView` for the active account.
public struct AccountWebViewContainer: UIViewRepresentable {
    public let webView: WKWebView

    public func makeUIView(context: Context) -> UIView {
        let host = WebViewHostView()
        host.attach(webView)
        return host
    }

    public func updateUIView(_ uiView: UIView, context: Context) {
        if let host = uiView as? WebViewHostView {
            host.attach(webView)
        }
    }
}

/// Reusable square/rounded avatar view supporting custom PNG/SVG images or 1–2 char/Emoji text.
public struct AvatarBadgeView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
                        .background(palette.groupedBg)
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .stroke(palette.line, lineWidth: palette.cardStrokeWidth > 0 ? palette.cardStrokeWidth : 0.5)
            )

            if showLoginDot {
                let dotColor = hasNotification ? palette.yellow : (account.logged ? palette.green : palette.dotOff)
                let dotSize = max(8, size * 0.24)
                let shouldPulse = hasNotification && !reduceMotion
                Circle()
                    .fill(dotColor)
                    .frame(width: dotSize, height: dotSize)
                    .overlay(Circle().stroke(palette.railBg, lineWidth: 1.5))
                    .scaleEffect(shouldPulse && pulse ? 1.12 : (shouldPulse ? 0.92 : 1.0))
                    .opacity(shouldPulse && pulse ? 0.55 : 1.0)
                    .animation(
                        shouldPulse
                            ? .easeInOut(duration: 0.95).repeatForever(autoreverses: true)
                            : .default,
                        value: pulse
                    )
                    .offset(x: 2, y: 2)
                    .onAppear {
                        pulse = shouldPulse
                    }
                    .onChange(of: hasNotification) { _, active in
                        pulse = active && !reduceMotion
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
