import Foundation
import Network

/// Parsed proxy URL representation for mixed/HTTP/HTTPS/SOCKS5 proxies.
public struct ParsedProxy: Equatable {
    public enum Scheme: String, CaseIterable {
        case mixed
        case http
        case https
        case socks5
    }

    public let scheme: Scheme
    public let host: String
    public let port: UInt16
    public let username: String?
    public let password: String?

    private var formattedHost: String {
        host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
    }

    public var normalizedURL: String {
        var auth = ""
        if let username, !username.isEmpty {
            let u = username.addingPercentEncoding(withAllowedCharacters: .urlUserAllowed) ?? username
            if let password {
                let p = password.addingPercentEncoding(withAllowedCharacters: .urlPasswordAllowed) ?? password
                auth = "\(u):\(p)@"
            } else {
                auth = "\(u)@"
            }
        }
        return "\(scheme.rawValue)://\(auth)\(formattedHost):\(port)"
    }

    public var sanitizedURL: String {
        "\(scheme.rawValue)://\(formattedHost):\(port)"
    }

    public func withScheme(_ newScheme: Scheme) -> ParsedProxy {
        ParsedProxy(scheme: newScheme, host: host, port: port, username: username, password: password)
    }
}

/// Proxy parsing, normalization, redaction, and iOS 17 `ProxyConfiguration` builder.
public enum ProxyHelper {

    public static func normalize(_ raw: String) -> String {
        let p = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty else { return "" }
        if ProxyNodeParser.isTunnelProxy(p) {
            return p
        }
        let lower = p.lowercased()
        if lower.hasPrefix("mixed://")
            || lower.hasPrefix("http://") || lower.hasPrefix("https://")
            || lower.hasPrefix("socks5://") || lower.hasPrefix("socks://")
            || lower.hasPrefix("socks4://") {
            return p
        }
        return "mixed://\(p)"
    }

    public static func sanitizeForLog(_ proxy: String?) -> String {
        guard let proxy else { return "(direct)" }
        let trimmed = proxy.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "(direct)" }
        return AccountBackup.stripProxyCredentials(trimmed)
    }

    public static func isLocalOrLANHost(_ host: String) -> Bool {
        let h = host.trimmingCharacters(in: CharacterSet(charactersIn: "[] ").union(.whitespacesAndNewlines)).lowercased()
        guard !h.isEmpty else { return false }
        if h == "localhost" || h == "::1" || h.hasSuffix(".local") {
            return true
        }
        let octets = h.split(separator: ".").compactMap { Int($0) }
        guard octets.count == 4, octets.allSatisfy({ (0...255).contains($0) }) else {
            return false
        }
        if octets[0] == 127 || octets[0] == 10 { return true }
        if octets[0] == 192 && octets[1] == 168 { return true }
        if octets[0] == 172 && (16...31).contains(octets[1]) { return true }
        if octets[0] == 169 && octets[1] == 254 { return true }
        return false
    }

    public static func hasExplicitScheme(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.hasPrefix("mixed://")
            || lower.hasPrefix("http://") || lower.hasPrefix("https://")
            || lower.hasPrefix("socks5://") || lower.hasPrefix("socks://")
            || lower.hasPrefix("socks4://")
    }

    public static func replacingScheme(_ raw: String, with scheme: ParsedProxy.Scheme) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if ProxyNodeParser.isTunnelProxy(trimmed) { return trimmed }
        if let parsed = parse(trimmed) {
            return parsed.withScheme(scheme).normalizedURL
        }
        let body: String
        if let range = trimmed.range(of: "://") {
            body = String(trimmed[range.upperBound...])
        } else {
            body = trimmed
        }
        return "\(scheme.rawValue)://\(body)"
    }

    public static func updatingCredentials(_ raw: String, username: String, password: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !ProxyNodeParser.isTunnelProxy(trimmed),
              let parsed = parse(trimmed) else {
            return trimmed
        }
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = password
        return ParsedProxy(
            scheme: parsed.scheme,
            host: parsed.host,
            port: parsed.port,
            username: user.isEmpty ? nil : user,
            password: user.isEmpty ? nil : (pass.isEmpty ? nil : pass)
        ).normalizedURL
    }

    public static func parse(_ raw: String?) -> ParsedProxy? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = normalize(trimmed)
        guard let comps = URLComponents(string: normalized),
              let schemeStr = comps.scheme?.lowercased(),
              let rawHost = comps.host, !rawHost.isEmpty else {
            return nil
        }
        let host = rawHost.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard !host.isEmpty else { return nil }
        let scheme: ParsedProxy.Scheme
        let defaultPort: UInt16
        switch schemeStr {
        case "mixed":
            scheme = .mixed
            defaultPort = 7890
        case "http":
            scheme = .http
            defaultPort = 8080
        case "https":
            scheme = .https
            defaultPort = 443
        case "socks5", "socks":
            scheme = .socks5
            defaultPort = 1080
        default:
            return nil
        }
        let portInt = comps.port ?? Int(defaultPort)
        guard portInt > 0 && portInt <= 65535 else { return nil }
        return ParsedProxy(
            scheme: scheme,
            host: host,
            port: UInt16(portInt),
            username: comps.user?.removingPercentEncoding ?? comps.user,
            password: comps.password?.removingPercentEncoding ?? comps.password
        )
    }

    /// Builds iOS 17 `Network.ProxyConfiguration` list for `WKWebsiteDataStore` and `URLSession`.
    /// For `mixed://` (and bare `IP:port`), returns SOCKS5 primary + HTTP CONNECT fallback.
    /// Tunnel proxies (`vless`, `anytls`, `trojan`, etc. or raw JSON) route through the in-process
    /// sing-box loopback proxy with Fail-Closed leak protection.
    public static func makeProxyConfigurations(forAccountId accountId: Int64? = nil, from raw: String?) -> [ProxyConfiguration] {
        guard let raw else { return [] }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if ProxyNodeParser.isTunnelProxy(trimmed) {
            return [EmbeddedProxyRuntime.shared.localProxyConfiguration(forAccountId: accountId ?? 0)]
        }
        guard let parsed = parse(trimmed),
              let port = NWEndpoint.Port(rawValue: parsed.port) else {
            return []
        }
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(parsed.host), port: port)
        let applyAuth: (inout ProxyConfiguration) -> Void = { cfg in
            if let user = parsed.username, !user.isEmpty {
                cfg.applyCredential(username: user, password: parsed.password ?? "")
            }
        }
        switch parsed.scheme {
        case .socks5:
            var cfg = ProxyConfiguration(socksv5Proxy: endpoint)
            applyAuth(&cfg)
            return [cfg]
        case .http:
            var cfg = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: nil)
            applyAuth(&cfg)
            return [cfg]
        case .https:
            var cfg = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: .init())
            applyAuth(&cfg)
            return [cfg]
        case .mixed:
            var socksCfg = ProxyConfiguration(socksv5Proxy: endpoint)
            var httpCfg = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: nil)
            applyAuth(&socksCfg)
            applyAuth(&httpCfg)
            return [socksCfg, httpCfg]
        }
    }

    /// Convenience accessor returning the primary `ProxyConfiguration` (first entry).
    public static func makeProxyConfiguration(forAccountId accountId: Int64? = nil, from raw: String?) -> ProxyConfiguration? {
        makeProxyConfigurations(forAccountId: accountId, from: raw).first
    }

    /// Creates an ephemeral `URLSession` routed through the specified account proxy (or direct if blank).
    public static func makeURLSession(proxy: String?, accountId: Int64? = nil, timeout: TimeInterval = 15) -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout + 5
        cfg.httpCookieAcceptPolicy = .never
        cfg.httpShouldSetCookies = false
        let proxyConfigs = makeProxyConfigurations(forAccountId: accountId, from: proxy)
        if !proxyConfigs.isEmpty {
            cfg.proxyConfigurations = proxyConfigs
        }
        return URLSession(configuration: cfg)
    }

    public struct HealthCheckResult: Equatable {
        public let success: Bool
        public let latencyMs: Int
        public let protocolLabel: String
        public let exitIp: ExitIpInfo?
        public let errorMessage: String?
        public let resolvedProxyURL: String?

        public init(
            success: Bool,
            latencyMs: Int,
            protocolLabel: String,
            exitIp: ExitIpInfo?,
            errorMessage: String?,
            resolvedProxyURL: String? = nil
        ) {
            self.success = success
            self.latencyMs = latencyMs
            self.protocolLabel = protocolLabel
            self.exitIp = exitIp
            self.errorMessage = errorMessage
            self.resolvedProxyURL = resolvedProxyURL
        }

        public var summary: String {
            if success {
                let ipPart = exitIp?.display ?? ""
                if ipPart.isEmpty {
                    return "\(latencyMs)ms · \(protocolLabel)"
                }
                return "\(latencyMs)ms · \(protocolLabel) · \(ipPart)"
            }
            return errorMessage ?? "Connection failed"
        }
    }

    /// Performs a 10-second proxy health check hitting exit-IP endpoints through the target proxy.
    /// For `mixed://` (or bare `IP:port`), probes HTTP, SOCKS5, and HTTPS in parallel.
    public static func testProxy(_ raw: String, timeout: TimeInterval = 10) async -> HealthCheckResult {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return await probeExitIp(session: makeURLSession(proxy: nil, timeout: timeout), protocolLabel: "SYSTEM", resolvedProxyURL: nil)
        }
        if ProxyNodeParser.isTunnelProxy(trimmed) {
            return await EmbeddedProxyRuntime.shared.testTunnelNode(trimmed, timeout: timeout)
        }
        guard let parsed = parse(trimmed) else {
            return HealthCheckResult(
                success: false,
                latencyMs: 0,
                protocolLabel: ProxyProbe.protocolLabel(trimmed),
                exitIp: nil,
                errorMessage: "Invalid proxy URL"
            )
        }
        if parsed.scheme == .mixed {
            let httpURL = parsed.withScheme(.http).normalizedURL
            let socksURL = parsed.withScheme(.socks5).normalizedURL
            let httpsURL = parsed.withScheme(.https).normalizedURL
            let mixedTimeout = min(timeout, 7.0)

            async let httpProbe = probeSingleProtocol(url: httpURL, label: "HTTP", timeout: mixedTimeout)
            async let socksProbe = probeSingleProtocol(url: socksURL, label: "SOCKS5", timeout: mixedTimeout)
            async let httpsProbe = probeSingleProtocol(url: httpsURL, label: "HTTPS", timeout: mixedTimeout)

            let (httpRes, socksRes, httpsRes) = await (httpProbe, socksProbe, httpsProbe)
            if socksRes.success && httpRes.success {
                return HealthCheckResult(
                    success: true,
                    latencyMs: min(socksRes.latencyMs, httpRes.latencyMs),
                    protocolLabel: "MIXED (HTTP+SOCKS5)",
                    exitIp: socksRes.exitIp ?? httpRes.exitIp,
                    errorMessage: nil,
                    resolvedProxyURL: parsed.normalizedURL
                )
            }
            if socksRes.success && httpsRes.success {
                return HealthCheckResult(
                    success: true,
                    latencyMs: min(socksRes.latencyMs, httpsRes.latencyMs),
                    protocolLabel: "MIXED (HTTPS+SOCKS5)",
                    exitIp: socksRes.exitIp ?? httpsRes.exitIp,
                    errorMessage: nil,
                    resolvedProxyURL: parsed.normalizedURL
                )
            }
            if socksRes.success { return socksRes }
            if httpRes.success { return httpRes }
            if httpsRes.success { return httpsRes }

            let baseErr = httpRes.errorMessage ?? socksRes.errorMessage ?? httpsRes.errorMessage ?? "Connection failed"
            let hint = isLocalOrLANHost(parsed.host)
                ? " (\(baseErr) · 请确认已允许「本地网络」权限且代理软件开启局域网连接/Allow LAN)"
                : " (\(baseErr))"
            return HealthCheckResult(
                success: false,
                latencyMs: max(httpRes.latencyMs, max(socksRes.latencyMs, httpsRes.latencyMs)),
                protocolLabel: "MIXED",
                exitIp: nil,
                errorMessage: "HTTP/HTTPS/SOCKS5 均无法连接\(hint)"
            )
        }
        return await probeSingleProtocol(
            url: parsed.normalizedURL,
            label: ProxyProbe.protocolLabel(parsed.normalizedURL),
            timeout: timeout
        )
    }

    private static func probeSingleProtocol(url: String, label: String, timeout: TimeInterval) async -> HealthCheckResult {
        let session = makeURLSession(proxy: url, timeout: timeout)
        defer { session.invalidateAndCancel() }
        return await probeExitIp(session: session, protocolLabel: label, resolvedProxyURL: url)
    }

    private static func probeExitIp(session: URLSession, protocolLabel: String, resolvedProxyURL: String?) async -> HealthCheckResult {
        let endpoints = [
            "https://ipwho.is/",
            "http://ip-api.com/json/?fields=status,query,country"
        ]
        let start = Date()
        var lastError = "Timeout or unreachable"
        for urlStr in endpoints {
            guard let url = URL(string: urlStr) else { continue }
            do {
                let (data, response) = try await session.data(from: url)
                let latency = Int(Date().timeIntervalSince(start) * 1000)
                guard let http = response as? HTTPURLResponse else {
                    lastError = "Invalid response"
                    continue
                }
                guard (200..<300).contains(http.statusCode) else {
                    lastError = "HTTP \(http.statusCode)"
                    continue
                }
                let text = String(data: data, encoding: .utf8)
                if let info = ExitIpInfo.parse(text) {
                    return HealthCheckResult(
                        success: true,
                        latencyMs: latency,
                        protocolLabel: protocolLabel,
                        exitIp: info,
                        errorMessage: nil,
                        resolvedProxyURL: resolvedProxyURL
                    )
                }
                // Even if JSON format differed, reachable 200 confirms proxy works.
                return HealthCheckResult(
                    success: true,
                    latencyMs: latency,
                    protocolLabel: protocolLabel,
                    exitIp: nil,
                    errorMessage: nil,
                    resolvedProxyURL: resolvedProxyURL
                )
            } catch {
                lastError = error.localizedDescription
            }
        }
        let elapsed = Int(Date().timeIntervalSince(start) * 1000)
        return HealthCheckResult(
            success: false,
            latencyMs: elapsed,
            protocolLabel: protocolLabel,
            exitIp: nil,
            errorMessage: lastError
        )
    }
}
