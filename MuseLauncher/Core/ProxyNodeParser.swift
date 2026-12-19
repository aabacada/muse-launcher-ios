import Foundation

/// Supported tunnel proxy protocols powered by embedded `sing-box >= 1.12`.
public enum ProxyNodeKind: String, Equatable {
    case direct
    case vless
    case anytls
    case trojan
    case shadowsocks
    case vmess
    case hysteria2
    case tuic
    case rawJSON

    public var label: String {
        switch self {
        case .direct: return "HTTP"
        case .vless: return "VLESS"
        case .anytls: return "ANYTLS"
        case .trojan: return "TROJAN"
        case .shadowsocks: return "SS"
        case .vmess: return "VMESS"
        case .hysteria2: return "HYSTERIA2"
        case .tuic: return "TUIC"
        case .rawJSON: return "JSON"
        }
    }
}

/// Parsed tunnel node metadata plus a ready-to-run sing-box 1.12 outbound dictionary.
public struct ParsedTunnelNode {
    public let kind: ProxyNodeKind
    public let server: String
    public let port: Int
    public let securitySummary: String
    public let transportSummary: String
    public let remark: String
    public let outboundDict: [String: Any]

    public var protocolLabel: String {
        if kind == .rawJSON, let t = outboundDict["type"] as? String, !t.isEmpty {
            return t.uppercased()
        }
        return kind.label
    }

    public var displaySummary: String {
        var parts: [String] = [protocolLabel]
        if !securitySummary.isEmpty { parts.append(securitySummary) }
        if !transportSummary.isEmpty && transportSummary != "tcp" { parts.append(transportSummary) }
        if !server.isEmpty && port > 0 {
            parts.append("\(server):\(port)")
        } else if !server.isEmpty {
            parts.append(server)
        }
        if !remark.isEmpty {
            parts.append("(\(remark))")
        }
        return parts.joined(separator: " · ")
    }

    public func outboundJSON(tag: String? = nil) -> String? {
        var copy = outboundDict
        if let tag, !tag.isEmpty { copy["tag"] = tag }
        guard JSONSerialization.isValidJSONObject(copy),
              let data = try? JSONSerialization.data(withJSONObject: copy, options: []) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}

public enum ProxyNodeParseError: LocalizedError, Equatable {
    case empty
    case unsupportedScheme
    case invalidURI(String)
    case invalidJSON(String)
    case missingField(String)

    public var errorDescription: String? {
        switch self {
        case .empty: return "Empty proxy configuration"
        case .unsupportedScheme: return "Unsupported proxy protocol"
        case .invalidURI(let msg): return "Invalid proxy URI: \(msg)"
        case .invalidJSON(let msg): return "Invalid sing-box JSON: \(msg)"
        case .missingField(let field): return "Missing required field: \(field)"
        }
    }
}

/// Parses `vless://`, `anytls://`, `trojan://`, `ss://`, `vmess://`, `hysteria2://`,
/// `hy2://`, `tuic://`, and raw sing-box outbound JSON into sing-box 1.12 configurations.
public enum ProxyNodeParser {
    private static let tunnelSchemes = [
        "vless://", "anytls://", "trojan://",
        "ss://", "vmess://",
        "hysteria2://", "hy2://", "tuic://"
    ]

    public static func isTunnelProxy(_ raw: String?) -> Bool {
        guard let raw else { return false }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.hasPrefix("{") { return true }
        let lower = trimmed.lowercased()
        return tunnelSchemes.contains { lower.hasPrefix($0) }
    }

    public static func detectKind(_ raw: String?) -> ProxyNodeKind {
        guard let raw else { return .direct }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") { return .rawJSON }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("vless://") { return .vless }
        if lower.hasPrefix("anytls://") { return .anytls }
        if lower.hasPrefix("trojan://") { return .trojan }
        if lower.hasPrefix("ss://") { return .shadowsocks }
        if lower.hasPrefix("vmess://") { return .vmess }
        if lower.hasPrefix("hysteria2://") || lower.hasPrefix("hy2://") { return .hysteria2 }
        if lower.hasPrefix("tuic://") { return .tuic }
        return .direct
    }

    public static func parse(_ raw: String) -> Result<ParsedTunnelNode, ProxyNodeParseError> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.empty) }
        if trimmed.hasPrefix("{") {
            return parseRawJSON(trimmed)
        }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("vless://") { return parseVLESS(trimmed) }
        if lower.hasPrefix("anytls://") { return parseAnyTLS(trimmed) }
        if lower.hasPrefix("trojan://") { return parseTrojan(trimmed) }
        if lower.hasPrefix("ss://") { return parseShadowsocks(trimmed) }
        if lower.hasPrefix("vmess://") { return parseVMess(trimmed) }
        if lower.hasPrefix("hysteria2://") || lower.hasPrefix("hy2://") { return parseHysteria2(trimmed) }
        if lower.hasPrefix("tuic://") { return parseTUIC(trimmed) }
        return .failure(.unsupportedScheme)
    }

    /// Generates a Fail-Closed multi-account sing-box 1.12 configuration.
    /// There is NO `direct` outbound; unmatched traffic is strictly rejected.
    public static func buildMultiAccountSingBoxConfig(
        listenPort: UInt16,
        sessionSecret: String,
        accountOutbounds: [(accountId: Int64, outbound: [String: Any])]
    ) -> String? {
        guard !accountOutbounds.isEmpty else { return nil }
        var users: [[String: String]] = []
        var outbounds: [[String: Any]] = []
        var rules: [[String: Any]] = []

        for entry in accountOutbounds {
            let user = "acct_\(entry.accountId)"
            let outTag = "out_\(entry.accountId)"
            users.append(["username": user, "password": sessionSecret])
            var ob = entry.outbound
            ob["tag"] = outTag
            outbounds.append(ob)
            rules.append([
                "inbound": ["mixed-in"],
                "auth_user": [user],
                "action": "route",
                "outbound": outTag
            ])
        }

        // Strict Fail-Closed catch-all rule (no direct fallback).
        rules.append([
            "inbound": ["mixed-in"],
            "action": "reject"
        ])

        let config: [String: Any] = [
            "log": ["level": "warn"],
            "dns": [
                "servers": [
                    ["type": "local", "tag": "dns-local"]
                ]
            ],
            "inbounds": [
                [
                    "type": "mixed",
                    "tag": "mixed-in",
                    "listen": "127.0.0.1",
                    "listen_port": Int(listenPort),
                    "users": users
                ]
            ],
            "outbounds": outbounds,
            "route": [
                "default_domain_resolver": "dns-local",
                "rules": rules
            ]
        ]

        guard JSONSerialization.isValidJSONObject(config),
              let data = try? JSONSerialization.data(withJSONObject: config, options: []) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    /// Redacts secrets from tunnel URIs / raw JSON for safe logging & credential-free backups.
    public static func redact(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isTunnelProxy(trimmed) else { return AccountBackup.stripProxyCredentials(trimmed) }
        if trimmed.hasPrefix("{") {
            if case .success(let node) = parseRawJSON(trimmed) {
                return "[\(node.protocolLabel) JSON \(node.server):\(node.port)]"
            }
            return "[sing-box JSON redacted]"
        }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("vmess://") {
            if case .success(let node) = parseVMess(trimmed) {
                return "vmess://redacted@\(node.server):\(node.port)"
            }
            return "vmess://redacted"
        }
        guard var comps = URLComponents(string: trimmed) else {
            let kind = detectKind(trimmed)
            return "\(kind.rawValue)://redacted"
        }
        if comps.user != nil { comps.user = "redacted" }
        comps.password = nil
        let sensitiveKeys: Set<String> = ["pbk", "sid", "spx", "obfs-password", "password", "auth", "uuid", "id"]
        if let items = comps.queryItems {
            comps.queryItems = items.filter { !sensitiveKeys.contains($0.name.lowercased()) }
            if comps.queryItems?.isEmpty == true { comps.queryItems = nil }
        }
        return comps.string ?? "\(detectKind(trimmed).rawValue)://redacted"
    }

    // MARK: - Protocol Parsers

    private static func parseVLESS(_ uri: String) -> Result<ParsedTunnelNode, ProxyNodeParseError> {
        guard let comps = URLComponents(string: uri),
              let host = comps.host, !host.isEmpty else {
            return .failure(.invalidURI("missing server host"))
        }
        let uuid = (comps.user ?? "").removingPercentEncoding ?? (comps.user ?? "")
        guard !uuid.isEmpty else { return .failure(.missingField("uuid")) }
        let port = comps.port ?? 443
        let q = queryMap(comps)
        let remark = (comps.fragment ?? "").removingPercentEncoding ?? ""

        var ob: [String: Any] = [
            "type": "vless",
            "server": host,
            "server_port": port,
            "uuid": uuid
        ]

        let flow = q["flow"] ?? ""
        if !flow.isEmpty { ob["flow"] = flow }

        let security = (q["security"] ?? "none").lowercased()
        var secSummary = ""
        if security == "reality" || security == "tls" {
            let sni = nonEmpty(q["sni"], q["servername"], q["peer"]) ?? host
            let fp = nonEmpty(q["fp"]) ?? "chrome"
            var tls: [String: Any] = [
                "enabled": true,
                "server_name": sni,
                "utls": [
                    "enabled": true,
                    "fingerprint": fp
                ]
            ]
            if isTruthy(q["insecure"]) || isTruthy(q["allowinsecure"]) {
                tls["insecure"] = true
            }
            if let alpn = splitList(q["alpn"]), !alpn.isEmpty {
                tls["alpn"] = alpn
            }
            if security == "reality" {
                guard let pbk = nonEmpty(q["pbk"]) else {
                    return .failure(.missingField("pbk (Reality public key)"))
                }
                var reality: [String: Any] = [
                    "enabled": true,
                    "public_key": pbk
                ]
                if let sid = nonEmpty(q["sid"]) {
                    reality["short_id"] = sid
                }
                tls["reality"] = reality
                secSummary = flow.isEmpty ? "Reality" : "Reality · \(flow == "xtls-rprx-vision" ? "Vision" : flow)"
            } else {
                secSummary = flow.isEmpty ? "TLS(\(fp))" : "TLS · \(flow == "xtls-rprx-vision" ? "Vision" : flow)"
            }
            ob["tls"] = tls
        }

        let (transport, transportLabel) = buildTransport(query: q, defaultHost: host)
        if let transport { ob["transport"] = transport }

        return .success(ParsedTunnelNode(
            kind: .vless,
            server: host,
            port: port,
            securitySummary: secSummary,
            transportSummary: transportLabel,
            remark: remark,
            outboundDict: ob
        ))
    }

    private static func parseAnyTLS(_ uri: String) -> Result<ParsedTunnelNode, ProxyNodeParseError> {
        guard let comps = URLComponents(string: uri),
              let host = comps.host, !host.isEmpty else {
            return .failure(.invalidURI("missing server host"))
        }
        let password = combineUserPass(comps)
        guard !password.isEmpty else { return .failure(.missingField("password")) }
        let port = comps.port ?? 443
        let q = queryMap(comps)
        let remark = (comps.fragment ?? "").removingPercentEncoding ?? ""

        let sni = nonEmpty(q["sni"], q["peer"]) ?? host
        let fp = nonEmpty(q["fp"]) ?? "chrome"
        var tls: [String: Any] = [
            "enabled": true,
            "server_name": sni,
            "utls": [
                "enabled": true,
                "fingerprint": fp
            ]
        ]
        if isTruthy(q["insecure"]) || isTruthy(q["allowinsecure"]) {
            tls["insecure"] = true
        }
        if let alpn = splitList(q["alpn"]), !alpn.isEmpty {
            tls["alpn"] = alpn
        }

        var ob: [String: Any] = [
            "type": "anytls",
            "server": host,
            "server_port": port,
            "password": password,
            "tls": tls
        ]
        if let checkInt = nonEmpty(q["idle_session_check_interval"]) {
            ob["idle_session_check_interval"] = checkInt
        }
        if let timeout = nonEmpty(q["idle_session_timeout"]) {
            ob["idle_session_timeout"] = timeout
        }
        if let minIdleStr = nonEmpty(q["min_idle_session"]), let minIdle = Int(minIdleStr) {
            ob["min_idle_session"] = minIdle
        }

        return .success(ParsedTunnelNode(
            kind: .anytls,
            server: host,
            port: port,
            securitySummary: "TLS(\(fp))",
            transportSummary: "anytls",
            remark: remark,
            outboundDict: ob
        ))
    }

    private static func parseTrojan(_ uri: String) -> Result<ParsedTunnelNode, ProxyNodeParseError> {
        guard let comps = URLComponents(string: uri),
              let host = comps.host, !host.isEmpty else {
            return .failure(.invalidURI("missing server host"))
        }
        let password = combineUserPass(comps)
        guard !password.isEmpty else { return .failure(.missingField("password")) }
        let port = comps.port ?? 443
        let q = queryMap(comps)
        let remark = (comps.fragment ?? "").removingPercentEncoding ?? ""

        let sni = nonEmpty(q["sni"], q["peer"]) ?? host
        let fp = nonEmpty(q["fp"]) ?? "chrome"
        var tls: [String: Any] = [
            "enabled": true,
            "server_name": sni,
            "utls": [
                "enabled": true,
                "fingerprint": fp
            ]
        ]
        if isTruthy(q["insecure"]) || isTruthy(q["allowinsecure"]) {
            tls["insecure"] = true
        }
        if let alpn = splitList(q["alpn"]), !alpn.isEmpty {
            tls["alpn"] = alpn
        }

        var ob: [String: Any] = [
            "type": "trojan",
            "server": host,
            "server_port": port,
            "password": password,
            "tls": tls
        ]
        let (transport, transportLabel) = buildTransport(query: q, defaultHost: host)
        if let transport { ob["transport"] = transport }

        return .success(ParsedTunnelNode(
            kind: .trojan,
            server: host,
            port: port,
            securitySummary: "TLS(\(fp))",
            transportSummary: transportLabel,
            remark: remark,
            outboundDict: ob
        ))
    }

    private static func parseShadowsocks(_ uri: String) -> Result<ParsedTunnelNode, ProxyNodeParseError> {
        let withoutScheme = String(uri.dropFirst("ss://".count))
        let hashSplit = withoutScheme.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let mainPart = String(hashSplit[0]).split(separator: "?", maxSplits: 1)[0]
        let remark = hashSplit.count > 1 ? (String(hashSplit[1]).removingPercentEncoding ?? "") : ""

        let method: String
        let password: String
        let host: String
        let port: Int

        if let atIdx = mainPart.lastIndex(of: "@") {
            let userInfoRaw = String(mainPart[..<atIdx])
            let hostPortRaw = String(mainPart[mainPart.index(after: atIdx)...])
            let userInfo = decodeBase64Flexible(userInfoRaw) ?? (userInfoRaw.removingPercentEncoding ?? userInfoRaw)
            guard let colon = userInfo.firstIndex(of: ":") else {
                return .failure(.invalidURI("missing method:password"))
            }
            method = String(userInfo[..<colon])
            password = String(userInfo[userInfo.index(after: colon)...])
            guard let (h, p) = splitHostPort(hostPortRaw) else {
                return .failure(.invalidURI("invalid host:port"))
            }
            host = h; port = p
        } else {
            guard let decoded = decodeBase64Flexible(String(mainPart)),
                  let atIdx = decoded.lastIndex(of: "@") else {
                return .failure(.invalidURI("invalid base64 ss URI"))
            }
            let cred = String(decoded[..<atIdx])
            let hostPortRaw = String(decoded[decoded.index(after: atIdx)...])
            guard let colon = cred.firstIndex(of: ":"),
                  let (h, p) = splitHostPort(hostPortRaw) else {
                return .failure(.invalidURI("invalid ss credentials or host"))
            }
            method = String(cred[..<colon])
            password = String(cred[cred.index(after: colon)...])
            host = h; port = p
        }

        let ob: [String: Any] = [
            "type": "shadowsocks",
            "server": host,
            "server_port": port,
            "method": method,
            "password": password
        ]
        return .success(ParsedTunnelNode(
            kind: .shadowsocks,
            server: host,
            port: port,
            securitySummary: method,
            transportSummary: "tcp",
            remark: remark,
            outboundDict: ob
        ))
    }

    private static func parseVMess(_ uri: String) -> Result<ParsedTunnelNode, ProxyNodeParseError> {
        let payload = String(uri.dropFirst("vmess://".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let decoded = decodeBase64Flexible(payload),
              let data = decoded.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .failure(.invalidURI("invalid vmess base64 JSON"))
        }
        guard let host = o["add"] as? String, !host.isEmpty else {
            return .failure(.missingField("add"))
        }
        guard let uuid = o["id"] as? String, !uuid.isEmpty else {
            return .failure(.missingField("id"))
        }
        let port: Int
        if let pInt = o["port"] as? Int { port = pInt }
        else if let pStr = o["port"] as? String, let pInt = Int(pStr) { port = pInt }
        else { return .failure(.missingField("port")) }

        let aid = (o["aid"] as? Int) ?? Int((o["aid"] as? String) ?? "0") ?? 0
        let scy = nonEmpty(o["scy"] as? String) ?? "auto"
        let remark = (o["ps"] as? String) ?? ""

        var ob: [String: Any] = [
            "type": "vmess",
            "server": host,
            "server_port": port,
            "uuid": uuid,
            "security": scy,
            "alter_id": aid
        ]

        var secSummary = scy
        let tlsFlag = ((o["tls"] as? String) ?? "").lowercased()
        if tlsFlag == "tls" {
            let sni = nonEmpty(o["sni"] as? String, o["host"] as? String) ?? host
            let fp = nonEmpty(o["fp"] as? String) ?? "chrome"
            var tls: [String: Any] = [
                "enabled": true,
                "server_name": sni,
                "utls": ["enabled": true, "fingerprint": fp]
            ]
            if let alpn = splitList(o["alpn"] as? String), !alpn.isEmpty {
                tls["alpn"] = alpn
            }
            ob["tls"] = tls
            secSummary = "TLS(\(fp))"
        }

        let net = ((o["net"] as? String) ?? "tcp").lowercased()
        let q: [String: String] = [
            "type": net,
            "path": (o["path"] as? String) ?? "",
            "host": (o["host"] as? String) ?? "",
            "servicename": (o["path"] as? String) ?? ""
        ]
        let (transport, transportLabel) = buildTransport(query: q, defaultHost: host)
        if let transport { ob["transport"] = transport }

        return .success(ParsedTunnelNode(
            kind: .vmess,
            server: host,
            port: port,
            securitySummary: secSummary,
            transportSummary: transportLabel,
            remark: remark,
            outboundDict: ob
        ))
    }

    private static func parseHysteria2(_ uri: String) -> Result<ParsedTunnelNode, ProxyNodeParseError> {
        let normalized = uri.lowercased().hasPrefix("hy2://")
            ? "hysteria2://" + uri.dropFirst("hy2://".count)
            : uri
        guard let comps = URLComponents(string: normalized),
              let host = comps.host, !host.isEmpty else {
            return .failure(.invalidURI("missing server host"))
        }
        let password = combineUserPass(comps)
        guard !password.isEmpty else { return .failure(.missingField("password")) }
        let port = comps.port ?? 443
        let q = queryMap(comps)
        let remark = (comps.fragment ?? "").removingPercentEncoding ?? ""

        let sni = nonEmpty(q["sni"]) ?? host
        var tls: [String: Any] = [
            "enabled": true,
            "server_name": sni
        ]
        if isTruthy(q["insecure"]) { tls["insecure"] = true }
        if let alpn = splitList(q["alpn"]), !alpn.isEmpty { tls["alpn"] = alpn }

        var ob: [String: Any] = [
            "type": "hysteria2",
            "server": host,
            "server_port": port,
            "password": password,
            "tls": tls
        ]
        if let obfsType = nonEmpty(q["obfs"]), let obfsPwd = nonEmpty(q["obfs-password"]) {
            ob["obfs"] = ["type": obfsType, "password": obfsPwd]
        }

        return .success(ParsedTunnelNode(
            kind: .hysteria2,
            server: host,
            port: port,
            securitySummary: "TLS/QUIC",
            transportSummary: "quic",
            remark: remark,
            outboundDict: ob
        ))
    }

    private static func parseTUIC(_ uri: String) -> Result<ParsedTunnelNode, ProxyNodeParseError> {
        guard let comps = URLComponents(string: uri),
              let host = comps.host, !host.isEmpty else {
            return .failure(.invalidURI("missing server host"))
        }
        let uuid = (comps.user ?? "").removingPercentEncoding ?? ""
        let password = (comps.password ?? "").removingPercentEncoding ?? ""
        guard !uuid.isEmpty else { return .failure(.missingField("uuid")) }
        let port = comps.port ?? 443
        let q = queryMap(comps)
        let remark = (comps.fragment ?? "").removingPercentEncoding ?? ""

        let sni = nonEmpty(q["sni"]) ?? host
        var tls: [String: Any] = [
            "enabled": true,
            "server_name": sni
        ]
        if isTruthy(q["insecure"]) || isTruthy(q["allow_insecure"]) { tls["insecure"] = true }
        if let alpn = splitList(q["alpn"]), !alpn.isEmpty { tls["alpn"] = alpn }

        var ob: [String: Any] = [
            "type": "tuic",
            "server": host,
            "server_port": port,
            "uuid": uuid,
            "password": password,
            "tls": tls
        ]
        if let cc = nonEmpty(q["congestion_control"]) { ob["congestion_control"] = cc }
        if let udpMode = nonEmpty(q["udp_relay_mode"]) { ob["udp_relay_mode"] = udpMode }

        return .success(ParsedTunnelNode(
            kind: .tuic,
            server: host,
            port: port,
            securitySummary: "TLS/QUIC",
            transportSummary: "tuic",
            remark: remark,
            outboundDict: ob
        ))
    }

    private static func parseRawJSON(_ raw: String) -> Result<ParsedTunnelNode, ProxyNodeParseError> {
        guard let data = raw.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .failure(.invalidJSON("cannot parse JSON object"))
        }
        guard let type = obj["type"] as? String, !type.isEmpty else {
            return .failure(.invalidJSON("missing \"type\" field"))
        }
        let server = (obj["server"] as? String) ?? ""
        let port = (obj["server_port"] as? Int) ?? 0
        let remark = (obj["tag"] as? String) ?? ""
        return .success(ParsedTunnelNode(
            kind: .rawJSON,
            server: server,
            port: port,
            securitySummary: (obj["tls"] != nil ? "TLS" : ""),
            transportSummary: type,
            remark: remark,
            outboundDict: obj
        ))
    }

    // MARK: - Helpers

    private static func buildTransport(query q: [String: String], defaultHost: String) -> ([String: Any]?, String) {
        let type = (q["type"] ?? "tcp").lowercased()
        switch type {
        case "ws", "websocket":
            var ws: [String: Any] = [
                "type": "ws",
                "path": nonEmpty(q["path"]) ?? "/"
            ]
            let hostHdr = nonEmpty(q["host"]) ?? defaultHost
            if !hostHdr.isEmpty { ws["headers"] = ["Host": hostHdr] }
            return (ws, "ws")
        case "grpc":
            var grpc: [String: Any] = ["type": "grpc"]
            if let svc = nonEmpty(q["servicename"], q["service_name"]) {
                grpc["service_name"] = svc
            }
            return (grpc, "grpc")
        case "httpupgrade":
            var hu: [String: Any] = [
                "type": "httpupgrade",
                "path": nonEmpty(q["path"]) ?? "/"
            ]
            if let h = nonEmpty(q["host"]) { hu["host"] = h }
            return (hu, "httpupgrade")
        case "http", "h2":
            var http: [String: Any] = ["type": "http"]
            if let p = nonEmpty(q["path"]) { http["path"] = p }
            if let h = nonEmpty(q["host"]) { http["host"] = [h] }
            return (http, "h2")
        default:
            return (nil, "tcp")
        }
    }

    private static func queryMap(_ comps: URLComponents) -> [String: String] {
        var map: [String: String] = [:]
        for item in comps.queryItems ?? [] {
            map[item.name.lowercased()] = (item.value ?? "").removingPercentEncoding ?? (item.value ?? "")
        }
        return map
    }

    private static func combineUserPass(_ comps: URLComponents) -> String {
        let u = (comps.user ?? "").removingPercentEncoding ?? (comps.user ?? "")
        if let p = comps.password {
            let dp = p.removingPercentEncoding ?? p
            return "\(u):\(dp)"
        }
        return u
    }

    private static func nonEmpty(_ values: String?...) -> String? {
        for v in values {
            if let t = v?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                return t
            }
        }
        return nil
    }

    private static func splitList(_ raw: String?) -> [String]? {
        guard let raw, !raw.isEmpty else { return nil }
        return raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func isTruthy(_ raw: String?) -> Bool {
        guard let raw = raw?.lowercased() else { return false }
        return raw == "1" || raw == "true" || raw == "yes"
    }

    private static func decodeBase64Flexible(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = s.count % 4
        if rem > 0 { s += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: s) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func splitHostPort(_ raw: String) -> (String, Int)? {
        if raw.hasPrefix("["), let close = raw.firstIndex(of: "]") {
            let host = String(raw[raw.index(after: raw.startIndex)..<close])
            let rest = String(raw[raw.index(after: close)...])
            guard rest.hasPrefix(":"), let port = Int(rest.dropFirst()), port > 0 && port <= 65535 else {
                return nil
            }
            return (host, port)
        }
        guard let colon = raw.lastIndex(of: ":") else { return nil }
        let host = String(raw[..<colon])
        let portStr = String(raw[raw.index(after: colon)...])
        guard !host.isEmpty, let port = Int(portStr), port > 0 && port <= 65535 else {
            return nil
        }
        return (host, port)
    }
}
