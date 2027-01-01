import Foundation
import CryptoKit

/// Single parsed node entry inside a subscription.
public struct SubscriptionNode: Identifiable, Codable, Equatable, Hashable {
    public let id: String
    public let name: String
    public let rawProxy: String
    public let protocolLabel: String
    public let server: String
    public let port: Int
    public let securitySummary: String
    public let transportSummary: String

    public var fingerprint: String {
        "\(protocolLabel.lowercased())|\(server.lowercased())|\(port)"
    }

    public var subtitle: String {
        var parts: [String] = [protocolLabel]
        if !securitySummary.isEmpty { parts.append(securitySummary) }
        if !transportSummary.isEmpty && transportSummary != "tcp" { parts.append(transportSummary) }
        if !server.isEmpty && port > 0 { parts.append("\(server):\(port)") }
        return parts.joined(separator: " · ")
    }

    public init(rawProxy: String, node: ParsedTunnelNode, fallbackName: String? = nil) {
        let digest = SHA256.hash(data: Data(rawProxy.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        self.id = digest
        let displayName = node.remark.isEmpty ? (fallbackName?.isEmpty == false ? fallbackName! : "\(node.server):\(node.port)") : node.remark
        self.name = displayName
        self.rawProxy = rawProxy
        self.protocolLabel = node.protocolLabel
        self.server = node.server
        self.port = node.port
        self.securitySummary = node.securitySummary
        self.transportSummary = node.transportSummary
    }
}

/// Persisted subscription record (URL sealed in iOS Keychain when `useKeychain == true`).
public struct ProxySubscription: Identifiable, Codable, Equatable {
    public let id: String
    public var name: String
    public var url: String
    public var forceDirect: Bool
    public var lastUpdatedAtMs: Int64
    public var nodes: [SubscriptionNode]

    public init(
        id: String = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased().description,
        name: String,
        url: String,
        forceDirect: Bool = false,
        lastUpdatedAtMs: Int64 = 0,
        nodes: [SubscriptionNode] = []
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.forceDirect = forceDirect
        self.lastUpdatedAtMs = lastUpdatedAtMs
        self.nodes = nodes
    }
}

/// Parses subscriptions in Base64 URI list, plain multiline URI list,
/// Clash / Mihomo YAML (both block & inline flow syntax), and sing-box JSON formats.
public enum SubscriptionParser {

    public static func parseNodes(from rawText: String) -> [SubscriptionNode] {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var nodes: [SubscriptionNode] = []
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            nodes = parseSingBoxJSON(trimmed)
        }
        if nodes.isEmpty && trimmed.contains("proxies:") {
            nodes = parseClashYAML(trimmed)
        }
        if nodes.isEmpty {
            let directURIs = parseURILines(trimmed)
            if !directURIs.isEmpty {
                nodes = directURIs
            } else if let decoded = decodeBase64Flexible(trimmed) {
                nodes = parseURILines(decoded)
            }
        }

        // Deduplicate preserving order.
        var seen = Set<String>()
        return nodes.filter { seen.insert($0.rawProxy).inserted }
    }

    private static func parseURILines(_ text: String) -> [SubscriptionNode] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var out: [SubscriptionNode] = []
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, ProxyNodeParser.isTunnelProxy(line) else { continue }
            if case .success(let parsed) = ProxyNodeParser.parse(line) {
                out.append(SubscriptionNode(rawProxy: line, node: parsed))
            }
        }
        return out
    }

    private static func parseSingBoxJSON(_ text: String) -> [SubscriptionNode] {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) else {
            return []
        }
        let arr: [[String: Any]]
        if let dict = json as? [String: Any], let outs = dict["outbounds"] as? [[String: Any]] {
            arr = outs
        } else if let list = json as? [[String: Any]] {
            arr = list
        } else {
            return []
        }
        let skipTypes: Set<String> = ["direct", "block", "dns", "selector", "urltest"]
        var out: [SubscriptionNode] = []
        for item in arr {
            guard let type = (item["type"] as? String)?.lowercased(),
                  !skipTypes.contains(type),
                  let rawData = try? JSONSerialization.data(withJSONObject: item, options: []),
                  let rawJSON = String(data: rawData, encoding: .utf8),
                  case .success(let parsed) = ProxyNodeParser.parse(rawJSON) else {
                continue
            }
            out.append(SubscriptionNode(rawProxy: rawJSON, node: parsed, fallbackName: item["tag"] as? String))
        }
        return out
    }

    private static func parseClashYAML(_ text: String) -> [SubscriptionNode] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var inProxies = false
        var entries: [[String: Any]] = []
        var currentBlock: [String: Any]?
        var subSection: String?

        func flushBlock() {
            if let blk = currentBlock, !blk.isEmpty {
                entries.append(blk)
            }
            currentBlock = nil
            subSection = nil
        }

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            let indent = rawLine.prefix { $0 == " " || $0 == "\t" }.count

            if indent == 0 && trimmed.hasSuffix(":") {
                flushBlock()
                inProxies = (trimmed == "proxies:")
                continue
            }
            guard inProxies else { continue }

            // Flow syntax: `- {name: "...", type: trojan, ...}`
            if trimmed.hasPrefix("- {") && trimmed.hasSuffix("}") {
                flushBlock()
                let inner = String(trimmed.dropFirst(3).dropLast(1))
                entries.append(parseFlowMap(inner))
                continue
            }

            // Start of new block item: `- name: ...` or `- type: ...`
            if trimmed.hasPrefix("- ") {
                flushBlock()
                var dict: [String: Any] = [:]
                let kv = String(trimmed.dropFirst(2))
                if let (k, v) = parseKeyValue(kv) { dict[k] = v }
                currentBlock = dict
                continue
            }

            guard currentBlock != nil else { continue }
            if let (k, v) = parseKeyValue(trimmed) {
                if v.isEmpty && (k == "ws-opts" || k == "grpc-opts" || k == "headers" || k == "reality-opts" || k == "tls-opts") {
                    subSection = k
                    if k == "headers" {
                        var ws = (currentBlock?["ws-opts"] as? [String: Any]) ?? [:]
                        ws["headers"] = (ws["headers"] as? [String: String]) ?? [:]
                        currentBlock?["ws-opts"] = ws
                    }
                    continue
                }
                if let sub = subSection {
                    if sub == "headers" {
                        var ws = (currentBlock?["ws-opts"] as? [String: Any]) ?? [:]
                        var hdrs = (ws["headers"] as? [String: String]) ?? [:]
                        hdrs[k] = v
                        ws["headers"] = hdrs
                        currentBlock?["ws-opts"] = ws
                    } else if sub == "ws-opts" {
                        var ws = (currentBlock?["ws-opts"] as? [String: Any]) ?? [:]
                        if k == "path" { ws["path"] = v }
                        else if k == "host" {
                            var hdrs = (ws["headers"] as? [String: String]) ?? [:]
                            hdrs["Host"] = v
                            ws["headers"] = hdrs
                        }
                        currentBlock?["ws-opts"] = ws
                    } else if sub == "grpc-opts" {
                        var grpc = (currentBlock?["grpc-opts"] as? [String: Any]) ?? [:]
                        grpc[k] = v
                        currentBlock?["grpc-opts"] = grpc
                    } else if sub == "reality-opts" {
                        var r = (currentBlock?["reality-opts"] as? [String: Any]) ?? [:]
                        r[k] = v
                        currentBlock?["reality-opts"] = r
                    }
                } else {
                    currentBlock?[k] = v
                }
            }
        }
        flushBlock()

        var out: [SubscriptionNode] = []
        for entry in entries {
            guard let ob = clashProxyToSingBoxOutbound(entry),
                  let data = try? JSONSerialization.data(withJSONObject: ob, options: []),
                  let rawJSON = String(data: data, encoding: .utf8),
                  case .success(let parsed) = ProxyNodeParser.parse(rawJSON) else {
                continue
            }
            out.append(SubscriptionNode(rawProxy: rawJSON, node: parsed, fallbackName: entry["name"] as? String))
        }
        return out
    }

    private static func clashProxyToSingBoxOutbound(_ p: [String: Any]) -> [String: Any]? {
        guard let rawType = (p["type"] as? String)?.lowercased(),
              let server = p["server"] as? String, !server.isEmpty else {
            return nil
        }
        let portInt: Int
        if let n = p["port"] as? Int { portInt = n }
        else if let s = p["port"] as? String, let n = Int(s) { portInt = n }
        else { return nil }

        let name = (p["name"] as? String) ?? "\(server):\(portInt)"
        let sni = (p["servername"] as? String) ?? (p["sni"] as? String) ?? server
        let fp = (p["client-fingerprint"] as? String) ?? "chrome"
        let insecure = boolVal(p["skip-cert-verify"])
        let tlsEnabled = boolVal(p["tls"]) || rawType == "trojan" || rawType == "anytls" || rawType == "hysteria2" || rawType == "tuic"

        var ob: [String: Any] = [
            "tag": name,
            "server": server,
            "server_port": portInt
        ]

        switch rawType {
        case "vless":
            guard let uuid = p["uuid"] as? String else { return nil }
            ob["type"] = "vless"
            ob["uuid"] = uuid
            if let flow = p["flow"] as? String, !flow.isEmpty { ob["flow"] = flow }
        case "anytls":
            guard let pwd = p["password"] as? String else { return nil }
            ob["type"] = "anytls"
            ob["password"] = pwd
        case "trojan":
            guard let pwd = p["password"] as? String else { return nil }
            ob["type"] = "trojan"
            ob["password"] = pwd
        case "ss", "shadowsocks":
            guard let pwd = p["password"] as? String, let cipher = p["cipher"] as? String else { return nil }
            ob["type"] = "shadowsocks"
            ob["method"] = cipher
            ob["password"] = pwd
        case "vmess":
            guard let uuid = p["uuid"] as? String else { return nil }
            ob["type"] = "vmess"
            ob["uuid"] = uuid
            ob["security"] = (p["cipher"] as? String) ?? "auto"
            ob["alter_id"] = Int((p["alterId"] as? String) ?? "0") ?? (p["alterId"] as? Int) ?? 0
        case "hysteria2":
            guard let pwd = p["password"] as? String else { return nil }
            ob["type"] = "hysteria2"
            ob["password"] = pwd
            if let obfs = p["obfs"] as? String, let op = p["obfs-password"] as? String {
                ob["obfs"] = ["type": obfs, "password": op]
            }
        case "tuic":
            guard let uuid = p["uuid"] as? String else { return nil }
            ob["type"] = "tuic"
            ob["uuid"] = uuid
            ob["password"] = (p["password"] as? String) ?? ""
            if let cc = p["congestion-controller"] as? String { ob["congestion_control"] = cc }
            if let mode = p["udp-relay-mode"] as? String { ob["udp_relay_mode"] = mode }
        default:
            return nil
        }

        if tlsEnabled && rawType != "ss" && rawType != "shadowsocks" {
            var tls: [String: Any] = [
                "enabled": true,
                "server_name": sni
            ]
            if insecure { tls["insecure"] = true }
            if rawType != "hysteria2" && rawType != "tuic" {
                tls["utls"] = ["enabled": true, "fingerprint": fp]
            }
            if let realityOpts = p["reality-opts"] as? [String: Any],
               let pbk = realityOpts["public-key"] as? String, !pbk.isEmpty {
                var r: [String: Any] = ["enabled": true, "public_key": pbk]
                if let sid = realityOpts["short-id"] as? String, !sid.isEmpty { r["short_id"] = sid }
                tls["reality"] = r
            }
            ob["tls"] = tls
        }

        let network = ((p["network"] as? String) ?? "").lowercased()
        if network == "ws" {
            let wsOpts = (p["ws-opts"] as? [String: Any]) ?? [:]
            let rawPath = (wsOpts["path"] as? String) ?? "/"
            let (cleanPath, ed) = ProxyNodeParser.extractWebSocketEarlyData(from: rawPath)
            var ws: [String: Any] = ["type": "ws", "path": cleanPath]
            if let ed, ed > 0 {
                ws["max_early_data"] = ed
                ws["early_data_header_name"] = "Sec-WebSocket-Protocol"
            }
            if let hdrs = wsOpts["headers"] as? [String: String], !hdrs.isEmpty {
                ws["headers"] = hdrs
            }
            ob["transport"] = ws
        } else if network == "grpc" {
            let grpcOpts = (p["grpc-opts"] as? [String: Any]) ?? [:]
            var grpc: [String: Any] = ["type": "grpc"]
            if let svc = grpcOpts["grpc-service-name"] as? String, !svc.isEmpty {
                grpc["service_name"] = svc
            }
            ob["transport"] = grpc
        }
        return ob
    }

    private static func parseFlowMap(_ inner: String) -> [String: Any] {
        var dict: [String: Any] = [:]
        var parts: [String] = []
        var cur = ""
        var depth = 0
        var inQuote: Character?
        for ch in inner {
            if let q = inQuote {
                cur.append(ch)
                if ch == q { inQuote = nil }
                continue
            }
            if ch == "\"" || ch == "'" { inQuote = ch; cur.append(ch); continue }
            if ch == "{" || ch == "[" { depth += 1; cur.append(ch); continue }
            if ch == "}" || ch == "]" { depth = max(0, depth - 1); cur.append(ch); continue }
            if ch == "," && depth == 0 {
                parts.append(cur.trimmingCharacters(in: .whitespaces))
                cur = ""
            } else {
                cur.append(ch)
            }
        }
        if !cur.trimmingCharacters(in: .whitespaces).isEmpty {
            parts.append(cur.trimmingCharacters(in: .whitespaces))
        }
        for part in parts {
            if let (k, v) = parseKeyValue(part) {
                if v.hasPrefix("{") && v.hasSuffix("}") {
                    dict[k] = parseFlowMap(String(v.dropFirst().dropLast()))
                } else {
                    dict[k] = v
                }
            }
        }
        return dict
    }

    private static func parseKeyValue(_ line: String) -> (String, String)? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
        var val = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        if (val.hasPrefix("\"") && val.hasSuffix("\"")) || (val.hasPrefix("'") && val.hasSuffix("'")) {
            val = String(val.dropFirst().dropLast())
        }
        return key.isEmpty ? nil : (key, val)
    }

    private static func boolVal(_ any: Any?) -> Bool {
        if let b = any as? Bool { return b }
        if let s = (any as? String)?.lowercased() { return s == "true" || s == "1" || s == "yes" }
        return false
    }

    private static func decodeBase64Flexible(_ raw: String) -> String? {
        var s = raw.replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = s.count % 4
        if rem > 0 { s += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: s) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// Persistent local subscription pool with Keychain-sealed URLs and proxy-first fetch fallback.
public final class SubscriptionStore {
    private let fileURL: URL
    private let useKeychain: Bool
    public private(set) var subscriptions: [ProxySubscription] = []

    public init(baseDir: URL = AccountsStore.appSupportDirectory(), useKeychain: Bool = true) {
        self.fileURL = baseDir.appendingPathComponent("subscriptions.json")
        self.useKeychain = useKeychain
        load()
    }

    @discardableResult
    public func addSubscription(name: String, url: String, forceDirect: Bool = false) -> ProxySubscription {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let sub = ProxySubscription(
            name: trimmedName.isEmpty ? defaultName(for: url) : trimmedName,
            url: url.trimmingCharacters(in: .whitespacesAndNewlines),
            forceDirect: forceDirect
        )
        subscriptions.append(sub)
        save()
        return sub
    }

    public func updateSubscription(_ updated: ProxySubscription) {
        guard let idx = subscriptions.firstIndex(where: { $0.id == updated.id }) else { return }
        subscriptions[idx] = updated
        save()
    }

    public func deleteSubscription(id: String) {
        subscriptions.removeAll { $0.id == id }
        if useKeychain { KeychainProxyCrypto.deleteSubscriptionURL(id: id) }
        save()
    }

    public func replaceAll(_ items: [ProxySubscription]) {
        let keepIds = Set(items.map(\.id))
        if useKeychain {
            for old in subscriptions where !keepIds.contains(old.id) {
                KeychainProxyCrypto.deleteSubscriptionURL(id: old.id)
            }
        }
        subscriptions = items
        save()
    }

    public func merge(_ items: [ProxySubscription]) {
        for sub in items {
            if let idx = subscriptions.firstIndex(where: { $0.id == sub.id || (!sub.url.isEmpty && $0.url == sub.url) }) {
                subscriptions[idx] = sub
            } else {
                subscriptions.append(sub)
            }
        }
        save()
    }

    @discardableResult
    public func refreshSubscription(id: String, proxy: String?, accountId: Int64?) async throws -> Int {
        guard let sub = subscriptions.first(where: { $0.id == id }) else {
            throw NSError(domain: "SubscriptionStore", code: 1, userInfo: [NSLocalizedDescriptionKey: "Subscription not found"])
        }
        guard let url = URL(string: sub.url) else {
            throw NSError(domain: "SubscriptionStore", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid subscription URL"])
        }

        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Shadowrocket/2100 CFNetwork/1496.0.7 Darwin/23.5.0", forHTTPHeaderField: "User-Agent")

        let data: Data
        if !sub.forceDirect, let proxy, !proxy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let proxied = ProxyHelper.makeURLSession(proxy: proxy, accountId: accountId, timeout: 15)
            defer { proxied.invalidateAndCancel() }
            if let (d, resp) = try? await proxied.data(for: req),
               let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                data = d
            } else {
                data = try await fetchDirect(req)
            }
        } else {
            data = try await fetchDirect(req)
        }

        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) else {
            throw NSError(domain: "SubscriptionStore", code: 3, userInfo: [NSLocalizedDescriptionKey: "Unreadable subscription response"])
        }
        let parsed = SubscriptionParser.parseNodes(from: text)
        guard !parsed.isEmpty else {
            throw NSError(domain: "SubscriptionStore", code: 4, userInfo: [NSLocalizedDescriptionKey: "No valid proxy nodes found in subscription"])
        }

        var updated = sub
        updated.nodes = parsed
        updated.lastUpdatedAtMs = Int64(Date().timeIntervalSince1970 * 1000)
        updateSubscription(updated)
        return parsed.count
    }

    private func fetchDirect(_ req: URLRequest) async throws -> Data {
        let direct = ProxyHelper.makeURLSession(proxy: nil, timeout: 15)
        defer { direct.invalidateAndCancel() }
        let (data, resp) = try await direct.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
            throw NSError(domain: "SubscriptionStore", code: 5, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code)"])
        }
        return data
    }

    private func defaultName(for url: String) -> String {
        if let host = URLComponents(string: url)?.host, !host.isEmpty { return host }
        return "Subscription \(subscriptions.count + 1)"
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([ProxySubscription].self, from: data) else {
            return
        }
        subscriptions = decoded.map { sub in
            var copy = sub
            if useKeychain {
                copy.url = KeychainProxyCrypto.unsealSubscriptionURL(id: sub.id, stored: sub.url)
            }
            return copy
        }
    }

    private func save() {
        let sealed = subscriptions.map { sub -> ProxySubscription in
            var copy = sub
            if useKeychain {
                copy.url = KeychainProxyCrypto.sealSubscriptionURL(id: sub.id, url: sub.url)
            }
            return copy
        }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        guard let data = try? enc.encode(sealed) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
