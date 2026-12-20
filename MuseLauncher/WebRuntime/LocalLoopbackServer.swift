import Foundation
import Network

/// Lightweight HTTP/1.1 server bound strictly to `127.0.0.1` on an ephemeral port.
/// Serves:
/// - `/plugin/<pluginId>/<path>` — sandboxed plugin assets with path-traversal protection
/// - `/ephemeral/<token>/<index>` — temporary cross-account handoff media (<=120MB)
/// - `/webclip/<accountId>` — Safari WebClip installation page (optional shortcut helper)
public final class LocalLoopbackServer {
    public static let shared = LocalLoopbackServer()

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.aabacada.muselauncher.loopback")
    private let lock = NSLock()
    private var pluginRoots: [String: URL] = [:]
    private var ephemeralMedia: [String: [URL]] = [:]
    private var webClipData: [Int64: (name: String, url: String, pngData: Data?)] = [:]

    public private(set) var port: UInt16 = 0

    public var baseURLString: String {
        "http://127.0.0.1:\(port)"
    }

    public func startIfNeeded() {
        lock.lock()
        if listener != nil {
            lock.unlock()
            return
        }
        lock.unlock()

        do {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
            let nwListener = try NWListener(using: params)
            nwListener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    if let actualPort = nwListener.port?.rawValue {
                        self?.lock.lock()
                        self?.port = actualPort
                        self?.lock.unlock()
                    }
                case .failed, .cancelled:
                    self?.lock.lock()
                    if self?.listener === nwListener {
                        self?.listener = nil
                        self?.port = 0
                    }
                    self?.lock.unlock()
                default:
                    break
                }
            }
            nwListener.newConnectionHandler = { [weak self] conn in
                self?.handleConnection(conn)
            }
            nwListener.start(queue: queue)
            lock.lock()
            self.listener = nwListener
            lock.unlock()
        } catch {
            // Listener creation failed; loopback features fall back gracefully.
        }
    }

    public func registerPlugin(id: String, rootDir: URL) {
        startIfNeeded()
        lock.lock()
        pluginRoots[id] = rootDir.standardizedFileURL
        lock.unlock()
    }

    public func pluginEntryURL(id: String, entry: String) -> URL? {
        guard port > 0 else { return nil }
        return URL(string: "\(baseURLString)/plugin/\(id)/\(entry)")
    }

    public func registerEphemeralMedia(token: String, files: [URL]) {
        startIfNeeded()
        lock.lock()
        ephemeralMedia[token] = files
        lock.unlock()
    }

    public func removeEphemeralMedia(token: String) -> [URL]? {
        lock.lock()
        defer { lock.unlock() }
        return ephemeralMedia.removeValue(forKey: token)
    }

    public func registerWebClip(accountId: Int64, name: String, launchURL: String, pngData: Data?) {
        startIfNeeded()
        lock.lock()
        webClipData[accountId] = (name, launchURL, pngData)
        lock.unlock()
    }

    public func webClipURL(accountId: Int64) -> URL? {
        guard port > 0 else { return nil }
        return URL(string: "\(baseURLString)/webclip/\(accountId)")
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            guard let self, let data, let requestText = String(data: data, encoding: .utf8) else {
                conn.cancel()
                return
            }
            let firstLine = requestText.components(separatedBy: "\r\n").first ?? ""
            let parts = firstLine.split(separator: " ")
            guard parts.count >= 2 else {
                self.sendResponse(conn, status: "400 Bad Request", contentType: "text/plain", body: Data("Bad Request".utf8))
                return
            }
            let method = String(parts[0])
            let rawPath = String(parts[1]).components(separatedBy: "?").first ?? "/"
            if method == "OPTIONS" {
                self.sendCORS(conn)
                return
            }
            self.route(path: rawPath, conn: conn)
        }
    }

    private func route(path: String, conn: NWConnection) {
        let decoded = path.removingPercentEncoding ?? path
        if decoded.hasPrefix("/plugin/") {
            let rest = String(decoded.dropFirst("/plugin/".count))
            let comps = rest.split(separator: "/", maxSplits: 1)
            guard comps.count == 2 else {
                sendResponse(conn, status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
                return
            }
            let pluginId = String(comps[0])
            let relPath = String(comps[1])
            guard !relPath.contains(".."), !relPath.hasPrefix("/") else {
                sendResponse(conn, status: "403 Forbidden", contentType: "text/plain", body: Data("Forbidden".utf8))
                return
            }
            lock.lock()
            let root = pluginRoots[pluginId]
            lock.unlock()
            guard let root else {
                sendResponse(conn, status: "404 Not Found", contentType: "text/plain", body: Data("Plugin not registered".utf8))
                return
            }
            let target = root.appendingPathComponent(relPath).standardizedFileURL
            guard target.path.hasPrefix(root.path), let data = try? Data(contentsOf: target) else {
                sendResponse(conn, status: "404 Not Found", contentType: "text/plain", body: Data("File not found".utf8))
                return
            }
            sendResponse(conn, status: "200 OK", contentType: mimeType(for: target), body: data)
            return
        }

        if decoded.hasPrefix("/ephemeral/") {
            let rest = String(decoded.dropFirst("/ephemeral/".count))
            let comps = rest.split(separator: "/")
            guard comps.count == 2, let idx = Int(comps[1]) else {
                sendResponse(conn, status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
                return
            }
            let token = String(comps[0])
            lock.lock()
            let files = ephemeralMedia[token]
            lock.unlock()
            guard let files, idx >= 0, idx < files.count, let data = try? Data(contentsOf: files[idx]) else {
                sendResponse(conn, status: "404 Not Found", contentType: "text/plain", body: Data("Expired".utf8))
                return
            }
            let mime = MergedPoolBridgeHelper.guessMime(fromName: files[idx].lastPathComponent)
            sendResponse(conn, status: "200 OK", contentType: mime, body: data, extraHeaders: [
                "Access-Control-Allow-Origin": "https://muse.ai",
                "Cache-Control": "no-store"
            ])
            return
        }

        if decoded.hasPrefix("/webclip/") {
            let idStr = String(decoded.dropFirst("/webclip/".count))
            guard let id = Int64(idStr) else {
                sendResponse(conn, status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
                return
            }
            lock.lock()
            let info = webClipData[id]
            lock.unlock()
            guard let info else {
                sendResponse(conn, status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
                return
            }
            let iconMeta = info.pngData.map { "data:image/png;base64,\($0.base64EncodedString())" } ?? ""
            let html = """
            <!doctype html><html><head><meta charset="utf-8">
            <meta name="viewport" content="width=device-width,initial-scale=1">
            <meta name="apple-mobile-web-app-capable" content="yes">
            <meta name="apple-mobile-web-app-title" content="\(escapeHTML(info.name))">
            \(iconMeta.isEmpty ? "" : "<link rel=\"apple-touch-icon\" href=\"\(iconMeta)\">")
            <title>\(escapeHTML(info.name))</title>
            <style>body{font-family:-apple-system,sans-serif;text-align:center;padding:48px 24px;background:#F2F4F7;color:#17191E;}
            .card{background:#fff;border-radius:16px;padding:24px;max-width:340px;margin:0 auto;box-shadow:0 4px 20px rgba(0,0,0,.06);}
            .btn{display:inline-block;margin-top:16px;padding:12px 20px;background:#2F7CF6;color:#fff;text-decoration:none;border-radius:12px;font-weight:600;}</style>
            </head><body><div class="card">
            <h2>\(escapeHTML(info.name))</h2>
            <p>Tap Safari Share → Add to Home Screen to pin this account shortcut.</p>
            <a class="btn" href="\(escapeHTML(info.url))">在网页多开中打开</a>
            </div></body></html>
            """
            sendResponse(conn, status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8))
            return
        }

        sendResponse(conn, status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
    }

    private func sendCORS(_ conn: NWConnection) {
        let header = "HTTP/1.1 204 No Content\r\nAccess-Control-Allow-Origin: https://muse.ai\r\nAccess-Control-Allow-Methods: GET, OPTIONS\r\nAccess-Control-Allow-Headers: *\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(header.utf8), completion: .contentProcessed { _ in conn.cancel() })
    }

    private func sendResponse(_ conn: NWConnection, status: String, contentType: String, body: Data, extraHeaders: [String: String] = [:]) {
        var header = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n"
        for (k, v) in extraHeaders {
            header += "\(k): \(v)\r\n"
        }
        header += "\r\n"
        var full = Data(header.utf8)
        full.append(body)
        conn.send(content: full, completion: .contentProcessed { _ in conn.cancel() })
    }

    private func mimeType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs": return "application/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "gif": return "image/gif"
        case "mp3": return "audio/mpeg"
        case "wav": return "audio/wav"
        case "ogg": return "audio/ogg"
        case "mp4": return "video/mp4"
        case "wasm": return "application/wasm"
        default: return "application/octet-stream"
        }
    }

    private func escapeHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
