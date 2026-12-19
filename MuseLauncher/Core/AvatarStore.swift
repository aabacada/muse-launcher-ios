import Foundation
#if canImport(UIKit)
import UIKit
import WebKit
#endif

/// Manages square avatar images stored under `Application Support/MuseLauncher/avatars/acct_<id>.png`.
/// Supports PNG/JPG/WebP center-crop saving and offscreen SVG rasterization.
public final class AvatarStore {
    public static let shared = AvatarStore()
    private let avatarsDir: URL
    #if canImport(UIKit)
    private let cache = NSCache<NSNumber, UIImage>()
    #endif

    public init(baseDir: URL = AccountsStore.appSupportDirectory()) {
        self.avatarsDir = baseDir.appendingPathComponent("avatars", isDirectory: true)
        try? FileManager.default.createDirectory(at: avatarsDir, withIntermediateDirectories: true)
    }

    public func avatarURL(for accountId: Int64) -> URL {
        avatarsDir.appendingPathComponent("acct_\(accountId).png")
    }

    public func exists(for accountId: Int64) -> Bool {
        FileManager.default.fileExists(atPath: avatarURL(for: accountId).path)
    }

    public func delete(for accountId: Int64) {
        try? FileManager.default.removeItem(at: avatarURL(for: accountId))
        #if canImport(UIKit)
        cache.removeObject(forKey: NSNumber(value: accountId))
        #endif
    }

    public func clearMemoryCache() {
        #if canImport(UIKit)
        cache.removeAllObjects()
        #endif
    }

    #if canImport(UIKit)
    public func loadImage(for accountId: Int64) -> UIImage? {
        let key = NSNumber(value: accountId)
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let url = avatarURL(for: accountId)
        guard let data = try? Data(contentsOf: url), let img = UIImage(data: data) else {
            return nil
        }
        cache.setObject(img, forKey: key)
        return img
    }

    @discardableResult
    public func saveSquareAvatar(_ image: UIImage, for accountId: Int64, size: CGFloat = 256) -> Bool {
        let square = centerCropSquare(image, targetSize: size)
        guard let png = square.pngData() else { return false }
        let url = avatarURL(for: accountId)
        do {
            try png.write(to: url, options: .atomic)
            cache.setObject(square, forKey: NSNumber(value: accountId))
            return true
        } catch {
            return false
        }
    }

    public func rasterizeSVG(data: Data, size: CGFloat = 256) async -> UIImage? {
        guard let svgText = String(data: data, encoding: .utf8) else { return nil }
        return await SVGRasterizer.render(svg: svgText, size: size)
    }

    private func centerCropSquare(_ image: UIImage, targetSize: CGFloat) -> UIImage {
        let w = image.size.width
        let h = image.size.height
        let side = min(w, h)
        let cropRect = CGRect(x: (w - side) / 2, y: (h - side) / 2, width: side, height: side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: targetSize, height: targetSize), format: format)
        return renderer.image { _ in
            let scale = targetSize / max(1, side)
            let drawRect = CGRect(
                x: -cropRect.origin.x * scale,
                y: -cropRect.origin.y * scale,
                width: w * scale,
                height: h * scale
            )
            image.draw(in: drawRect)
        }
    }

    @MainActor
    private final class SVGRasterizer: NSObject, WKNavigationDelegate {
        private var webView: WKWebView?
        private var continuation: CheckedContinuation<UIImage?, Never>?
        private let size: CGFloat

        init(size: CGFloat) {
            self.size = size
        }

        static func render(svg: String, size: CGFloat) async -> UIImage? {
            let helper = SVGRasterizer(size: size)
            return await helper.run(svg: svg)
        }

        private func run(svg: String) async -> UIImage? {
            let cfg = WKWebViewConfiguration()
            cfg.websiteDataStore = .nonPersistent()
            let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: size, height: size), configuration: cfg)
            wv.isOpaque = false
            wv.backgroundColor = .clear
            wv.navigationDelegate = self
            self.webView = wv

            let html = """
            <!doctype html><html><head><meta name="viewport" content="width=\(Int(size)),initial-scale=1">
            <style>html,body{margin:0;padding:0;width:100%;height:100%;background:transparent;display:flex;align-items:center;justify-content:center;overflow:hidden;}
            svg{width:100%;height:100%;object-fit:contain;}</style></head>
            <body>\(svg)</body></html>
            """
            return await withCheckedContinuation { cont in
                self.continuation = cont
                wv.loadHTMLString(html, baseURL: nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                    self?.finish(nil)
                }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let snapCfg = WKSnapshotConfiguration()
            snapCfg.rect = CGRect(x: 0, y: 0, width: size, height: size)
            webView.takeSnapshot(with: snapCfg) { [weak self] img, _ in
                self?.finish(img)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            finish(nil)
        }

        private func finish(_ image: UIImage?) {
            guard let cont = continuation else { return }
            continuation = nil
            webView?.navigationDelegate = nil
            webView = nil
            cont.resume(returning: image)
        }
    }
    #endif
}
