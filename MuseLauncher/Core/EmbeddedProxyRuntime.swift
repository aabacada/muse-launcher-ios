import Foundation
import Network
#if canImport(MuseProxyCore)
import MuseProxyCore
#endif

/// Manages the single in-process `sing-box` 1.12 loopback proxy instance that multiplexes
/// per-account tunnel nodes (`vless`, `anytls`, `trojan`, `ss`, `vmess`, `hysteria2`, `tuic`, raw JSON)
/// with strict Fail-Closed leak protection (NO VPN entitlement required).
public final class EmbeddedProxyRuntime {
    public enum ReactivateResult: Equatable {
        case notNeeded
        case healthy
        case restartedSamePort
        case restartedNewPort
        case failed(String)
    }

    public static let shared = EmbeddedProxyRuntime()
    /// Dead discard loopback port used when a tunnel account cannot route safely (Fail-Closed).
    private static let deadLoopbackPort: UInt16 = 9

    private let lock = NSLock()
    private var listenPort: UInt16 = 0
    private var sessionSecret: String = UUID().uuidString.replacingOccurrences(of: "-", with: "")
    private var lastConfigJSON: String = ""
    private var activeAccountIds: Set<Int64> = []
    private var pathMonitor: NWPathMonitor?
    private let monitorQueue = DispatchQueue(label: "com.aabacada.muselauncher.netmonitor")
    private var lastPathSignature: String?
    private var networkDebounceWork: DispatchWorkItem?
    public private(set) var generation: Int = 0
    public private(set) var lastStartError: String?

    private init() {}

    public var isCoreLinked: Bool {
        #if canImport(MuseProxyCore)
        return true
        #else
        return false
        #endif
    }

    public func isAccountActive(_ accountId: Int64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return activeAccountIds.contains(accountId) && listenPort > 0
    }

    public func signatureToken(for accountId: Int64) -> String {
        lock.lock()
        defer { lock.unlock() }
        let ok = activeAccountIds.contains(accountId)
        return "sb:\(generation):\(listenPort):\(ok ? 1 : 0)"
    }

    /// Rebuilds & reloads the in-process sing-box config if any account's tunnel proxy changed.
    /// Returns `true` if the runtime port/generation changed (caller should recreate tunnel WebViews).
    @discardableResult
    public func sync(accounts: [Account]) -> Bool {
        var entries: [(accountId: Int64, outbound: [String: Any])] = []
        var validIds: Set<Int64> = []

        for acct in accounts {
            let trimmed = acct.proxy.trimmingCharacters(in: .whitespacesAndNewlines)
            guard ProxyNodeParser.isTunnelProxy(trimmed) else { continue }
            if case .success(let node) = ProxyNodeParser.parse(trimmed) {
                entries.append((accountId: acct.id, outbound: node.outboundDict))
                validIds.insert(acct.id)
            }
        }

        lock.lock()
        if entries.isEmpty {
            let hadActive = !activeAccountIds.isEmpty
            activeAccountIds.removeAll()
            lastConfigJSON = ""
            lastStartError = nil
            lock.unlock()
            if hadActive { stopCore() }
            return hadActive
        }

        let targetPort = listenPort > 0 ? listenPort : allocateFreeLoopbackPort()
        guard let configJSON = ProxyNodeParser.buildMultiAccountSingBoxConfig(
            listenPort: targetPort,
            sessionSecret: sessionSecret,
            accountOutbounds: entries
        ) else {
            activeAccountIds.removeAll()
            lastStartError = "Failed to build sing-box config"
            lock.unlock()
            stopCore()
            return true
        }

        if configJSON == lastConfigJSON && activeAccountIds == validIds && isCoreRunning() {
            lock.unlock()
            return false
        }

        listenPort = targetPort
        let err = startCore(configJSON: configJSON)
        if let err, !err.isEmpty {
            activeAccountIds.removeAll()
            lastConfigJSON = ""
            lastStartError = err
            generation += 1
            lock.unlock()
            return true
        }

        lastConfigJSON = configJSON
        activeAccountIds = validIds
        lastStartError = nil
        generation += 1
        lock.unlock()
        return true
    }

    /// Starts observing Wi-Fi / Cellular network changes once and triggers `onNetworkChange`
    /// after a short debounce whenever an active satisfied path switches interfaces.
    public func startNetworkMonitorIfNeeded(onNetworkChange: @escaping () -> Void) {
        lock.lock()
        if pathMonitor != nil {
            lock.unlock()
            return
        }
        let monitor = NWPathMonitor()
        pathMonitor = monitor
        lock.unlock()

        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            var tags: [String] = [path.status == .satisfied ? "ok" : "down"]
            if path.usesInterfaceType(.wifi) { tags.append("wifi") }
            if path.usesInterfaceType(.cellular) { tags.append("cell") }
            if path.usesInterfaceType(.wiredEthernet) { tags.append("eth") }
            if path.usesInterfaceType(.other) { tags.append("other") }
            let sig = tags.joined(separator: ",")

            self.lock.lock()
            let previous = self.lastPathSignature
            self.lastPathSignature = sig
            guard previous != nil, previous != sig, path.status == .satisfied else {
                self.lock.unlock()
                return
            }
            self.networkDebounceWork?.cancel()
            let work = DispatchWorkItem {
                onNetworkChange()
            }
            self.networkDebounceWork = work
            self.lock.unlock()

            self.monitorQueue.asyncAfter(deadline: .now() + 1.2, execute: work)
        }
        monitor.start(queue: monitorQueue)
    }

    /// Probes whether a local `127.0.0.1` TCP loopback port is actively accepting connections.
    public func isLoopbackPortReachable(_ port: UInt16, timeoutMs: Int32 = 350) -> Bool {
        guard port > 0 else { return false }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }

        let flags = fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if rc == 0 {
            return true
        }
        guard errno == EINPROGRESS else {
            return false
        }

        var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        let pollRc = poll(&pfd, 1, timeoutMs)
        guard pollRc > 0, (pfd.revents & Int16(POLLOUT)) != 0 else {
            return false
        }

        var soErr: Int32 = 0
        var soLen = socklen_t(MemoryLayout<Int32>.size)
        let gs = getsockopt(fd, SOL_SOCKET, SO_ERROR, &soErr, &soLen)
        return gs == 0 && soErr == 0
    }

    /// Checks loopback listener health and restarts sing-box if needed (preferring the same port
    /// so existing WKWebViews keep scrolling/input state intact without forced reload).
    public func reactivateIfNeeded(accounts: [Account], forceRestart: Bool = false) -> ReactivateResult {
        var entries: [(accountId: Int64, outbound: [String: Any])] = []
        var validIds: Set<Int64> = []

        for acct in accounts {
            let trimmed = acct.proxy.trimmingCharacters(in: .whitespacesAndNewlines)
            guard ProxyNodeParser.isTunnelProxy(trimmed) else { continue }
            if case .success(let node) = ProxyNodeParser.parse(trimmed) {
                entries.append((accountId: acct.id, outbound: node.outboundDict))
                validIds.insert(acct.id)
            }
        }

        lock.lock()
        if entries.isEmpty {
            let hadActive = !activeAccountIds.isEmpty
            activeAccountIds.removeAll()
            lastConfigJSON = ""
            lastStartError = nil
            lock.unlock()
            if hadActive { stopCore() }
            return .notNeeded
        }

        let currentPort = listenPort
        let currentIds = activeAccountIds
        let secret = sessionSecret
        lock.unlock()

        if !forceRestart
            && isCoreRunning()
            && currentPort > 0
            && currentIds == validIds
            && isLoopbackPortReachable(currentPort) {
            return .healthy
        }

        // First try restarting on the exact same port to preserve existing WKWebView proxy configs.
        if currentPort > 0,
           let samePortConfig = ProxyNodeParser.buildMultiAccountSingBoxConfig(
               listenPort: currentPort,
               sessionSecret: secret,
               accountOutbounds: entries
           ) {
            stopCore()
            let err = startCore(configJSON: samePortConfig)
            if (err == nil || err?.isEmpty == true) && isLoopbackPortReachable(currentPort, timeoutMs: 500) {
                lock.lock()
                listenPort = currentPort
                lastConfigJSON = samePortConfig
                activeAccountIds = validIds
                lastStartError = nil
                lock.unlock()
                return .restartedSamePort
            }
        }

        // Fallback to a freshly allocated loopback port if the old port cannot be rebound.
        let newPort = allocateFreeLoopbackPort()
        guard let newConfig = ProxyNodeParser.buildMultiAccountSingBoxConfig(
            listenPort: newPort,
            sessionSecret: secret,
            accountOutbounds: entries
        ) else {
            lock.lock()
            activeAccountIds.removeAll()
            lastConfigJSON = ""
            lastStartError = "Failed to build sing-box config"
            generation += 1
            lock.unlock()
            stopCore()
            return .failed("Failed to build sing-box config")
        }

        stopCore()
        let err = startCore(configJSON: newConfig)
        if let err, !err.isEmpty {
            lock.lock()
            activeAccountIds.removeAll()
            lastConfigJSON = ""
            lastStartError = err
            generation += 1
            lock.unlock()
            return .failed(err)
        }

        lock.lock()
        listenPort = newPort
        lastConfigJSON = newConfig
        activeAccountIds = validIds
        lastStartError = nil
        generation += 1
        lock.unlock()
        return .restartedNewPort
    }

    /// Returns a `ProxyConfiguration` targeting this account's authenticated loopback route.
    /// Fail-Closed: returns dead loopback `127.0.0.1:9` if core isn't ready so real IP NEVER leaks.
    public func localProxyConfiguration(forAccountId accountId: Int64) -> ProxyConfiguration {
        lock.lock()
        let port = listenPort
        let secret = sessionSecret
        let ready = activeAccountIds.contains(accountId) && port > 0
        lock.unlock()

        if !ready {
            return ProxyConfiguration(socksv5Proxy: NWEndpoint.hostPort(
                host: NWEndpoint.Host("127.0.0.1"),
                port: NWEndpoint.Port(rawValue: Self.deadLoopbackPort)!
            ))
        }

        var cfg = ProxyConfiguration(socksv5Proxy: NWEndpoint.hostPort(
            host: NWEndpoint.Host("127.0.0.1"),
            port: NWEndpoint.Port(rawValue: port)!
        ))
        cfg.applyCredential(username: "acct_\(accountId)", password: secret)
        return cfg
    }

    public func validateConfig(_ configJSON: String) -> String? {
        #if canImport(MuseProxyCore)
        return configJSON.withCString { cStr in
            guard let resPtr = MuseProxyValidateConfig(UnsafeMutablePointer(mutating: cStr)) else {
                return "null response from core"
            }
            defer { MuseProxyFree(resPtr) }
            let msg = String(cString: resPtr)
            return msg.isEmpty ? nil : msg
        }
        #else
        return "MuseProxyCore not linked in this build"
        #endif
    }

    public func testTunnelNode(_ raw: String, timeout: TimeInterval = 10) async -> ProxyHelper.HealthCheckResult {
        switch ProxyNodeParser.parse(raw) {
        case .failure(let err):
            return ProxyHelper.HealthCheckResult(
                success: false,
                latencyMs: 0,
                protocolLabel: ProxyNodeParser.detectKind(raw).label,
                exitIp: nil,
                errorMessage: err.localizedDescription
            )
        case .success(let node):
            guard let obJSON = node.outboundJSON(tag: "test-out") else {
                return ProxyHelper.HealthCheckResult(
                    success: false,
                    latencyMs: 0,
                    protocolLabel: node.protocolLabel,
                    exitIp: nil,
                    errorMessage: "Failed to serialize node config"
                )
            }
            let protoLabel = node.protocolLabel
            let timeoutMs = Int32(max(2000, Int(timeout * 1000)))
            return await Task.detached(priority: .userInitiated) {
                #if canImport(MuseProxyCore)
                let rawRes: String = obJSON.withCString { cStr in
                    guard let resPtr = MuseProxyTestOutbound(UnsafeMutablePointer(mutating: cStr), timeoutMs) else {
                        return "{\"success\":false,\"error\":\"null result\"}"
                    }
                    defer { MuseProxyFree(resPtr) }
                    return String(cString: resPtr)
                }
                guard let data = rawRes.data(using: .utf8),
                      let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                    return ProxyHelper.HealthCheckResult(success: false, latencyMs: 0, protocolLabel: protoLabel, exitIp: nil, errorMessage: "Invalid test response")
                }
                let ok = (obj["success"] as? Bool) ?? false
                let latency = (obj["latencyMs"] as? Int) ?? 0
                if ok {
                    let ip = (obj["ip"] as? String) ?? ""
                    let country = (obj["country"] as? String) ?? ""
                    let exit = ip.isEmpty ? nil : ExitIpInfo(ip: ip, country: country)
                    return ProxyHelper.HealthCheckResult(success: true, latencyMs: latency, protocolLabel: protoLabel, exitIp: exit, errorMessage: nil)
                } else {
                    return ProxyHelper.HealthCheckResult(success: false, latencyMs: latency, protocolLabel: protoLabel, exitIp: nil, errorMessage: (obj["error"] as? String) ?? "Connection failed")
                }
                #else
                return ProxyHelper.HealthCheckResult(success: false, latencyMs: 0, protocolLabel: protoLabel, exitIp: nil, errorMessage: "Embedded sing-box core not linked")
                #endif
            }.value
        }
    }

    // MARK: - Native Core Bridges

    private func startCore(configJSON: String) -> String? {
        #if canImport(MuseProxyCore)
        return configJSON.withCString { cStr in
            guard let resPtr = MuseProxyStart(UnsafeMutablePointer(mutating: cStr)) else {
                return "null response from core"
            }
            defer { MuseProxyFree(resPtr) }
            let msg = String(cString: resPtr)
            return msg.isEmpty ? nil : msg
        }
        #else
        return "MuseProxyCore not linked"
        #endif
    }

    private func stopCore() {
        #if canImport(MuseProxyCore)
        MuseProxyStop()
        #endif
    }

    private func isCoreRunning() -> Bool {
        #if canImport(MuseProxyCore)
        return MuseProxyIsRunning() != 0
        #else
        return false
        #endif
    }

    private func allocateFreeLoopbackPort() -> UInt16 {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return 18890 }
        defer { close(fd) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindResult = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else { return 18890 }

        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(fd, $0, &len)
            }
        }
        guard nameResult == 0 else { return 18890 }
        return UInt16(bigEndian: addr.sin_port)
    }
}
