import Foundation
import Network

/// Parsed proxy URL representation for HTTP/HTTPS/SOCKS5 proxies.
public struct ParsedProxy: Equatable {
    public enum Scheme: String {
        case http
        case https
        case socks5
    }

    public let scheme: Scheme
    public let host: String
    public let port: UInt16
    public let username: String?
    public let password: String?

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
        return "\(scheme.rawValue)://\(auth)\(host):\(port)"
    }

    public var sanitizedURL: String {
        "\(scheme.rawValue)://\(host):\(port)"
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
        if lower.hasPrefix("http://") || lower.hasPrefix("https://")
            || lower.hasPrefix("socks5://") || lower.hasPrefix("socks://")
            || lower.hasPrefix("socks4://") {
            return p
        }
        return "http://\(p)"
    }

    public static func sanitizeForLog(_ proxy: String?) -> String {
        guard let proxy else { return "(direct)" }
        let trimmed = proxy.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "(direct)" }
        return AccountBackup.stripProxyCredentials(trimmed)
    }

    public static func parse(_ raw: String?) -> ParsedProxy? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = normalize(trimmed)
        guard let comps = URLComponents(string: normalized),
              let schemeStr = comps.scheme?.lowercased(),
              let host = comps.host, !host.isEmpty else {
            return nil
        }
        let scheme: ParsedProxy.Scheme
        let defaultPort: UInt16
        switch schemeStr {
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

    /// Builds an iOS 17 `Network.ProxyConfiguration` for `WKWebsiteDataStore` and `URLSession`.
    /// Tunnel proxies (`vless`, `anytls`, `trojan`, etc. or raw JSON) route through the in-process
    /// sing-box loopback proxy with Fail-Closed leak protection.
    public static func makeProxyConfiguration(forAccountId accountId: Int64? = nil, from raw: String?) -> ProxyConfiguration? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if ProxyNodeParser.isTunnelProxy(trimmed) {
            return EmbeddedProxyRuntime.shared.localProxyConfiguration(forAccountId: accountId ?? 0)
        }
        guard let parsed = parse(trimmed) else { return nil }
        guard let port = NWEndpoint.Port(rawValue: parsed.port) else { return nil }
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(parsed.host), port: port)
        var config: ProxyConfiguration
        switch parsed.scheme {
        case .socks5:
            config = ProxyConfiguration(socksv5Proxy: endpoint)
        case .http, .https:
            config = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: parsed.scheme == .https ? .init() : nil)
        }
        if let user = parsed.username, !user.isEmpty {
            config.applyCredential(username: user, password: parsed.password ?? "")
        }
        return config
    }

    /// Creates an ephemeral `URLSession` routed through the specified account proxy (or direct if blank).
    public static func makeURLSession(proxy: String?, accountId: Int64? = nil, timeout: TimeInterval = 15) -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout + 5
        cfg.httpCookieAcceptPolicy = .never
        cfg.httpShouldSetCookies = false
        if let proxyConfig = makeProxyConfiguration(forAccountId: accountId, from: proxy) {
            cfg.proxyConfigurations = [proxyConfig]
        }
        return URLSession(configuration: cfg)
    }

    public struct HealthCheckResult: Equatable {
        public let success: Bool
        public let latencyMs: Int
        public let protocolLabel: String
        public let exitIp: ExitIpInfo?
        public let errorMessage: String?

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
    public static func testProxy(_ raw: String, timeout: TimeInterval = 10) async -> HealthCheckResult {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return await probeExitIp(session: makeURLSession(proxy: nil, timeout: timeout), protocolLabel: "SYSTEM")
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
        let session = makeURLSession(proxy: parsed.normalizedURL, timeout: timeout)
        defer { session.invalidateAndCancel() }
        return await probeExitIp(session: session, protocolLabel: ProxyProbe.protocolLabel(parsed.normalizedURL))
    }

    private static func probeExitIp(session: URLSession, protocolLabel: String) async -> HealthCheckResult {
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
                        errorMessage: nil
                    )
                }
                // Even if JSON format differed, reachable 200 confirms proxy works.
                return HealthCheckResult(
                    success: true,
                    latencyMs: latency,
                    protocolLabel: protocolLabel,
                    exitIp: nil,
                    errorMessage: nil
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
