import Foundation
import Network

/// Local Clash/proxy port protocol prober matching upstream `ProxyProbe.java` + iOS common ports.
public enum ProxyProbe {
    public static let protocolMixed = "mixed"
    public static let protocolHTTP = "http"
    public static let protocolSOCKS5 = "socks5"
    public static let defaultScanPorts: [Int] = Array(7890...7899) + [1999, 6152, 6153, 1082, 8888]

    public struct Result: Equatable {
        public let port: Int
        public let protocolName: String

        public var proxyURL: String {
            ProxyProbe.proxyUrlFor(port: port, protocolName: protocolName)
        }
    }

    public static func proxyUrlFor(port: Int, protocolName: String, host: String = "127.0.0.1") -> String {
        let formattedHost = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        switch protocolName {
        case protocolMixed:
            return "mixed://\(formattedHost):\(port)"
        case protocolSOCKS5:
            return "socks5://\(formattedHost):\(port)"
        default:
            return "http://\(formattedHost):\(port)"
        }
    }

    public static func protocolLabel(_ proxy: String?) -> String {
        guard let proxy else { return "HTTP" }
        let trimmed = proxy.trimmingCharacters(in: .whitespacesAndNewlines)
        if ProxyNodeParser.isTunnelProxy(trimmed) {
            if case .success(let node) = ProxyNodeParser.parse(trimmed) {
                return node.protocolLabel
            }
            return ProxyNodeParser.detectKind(trimmed).label
        }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("mixed://") { return "MIXED" }
        if lower.hasPrefix("socks5://") || lower.hasPrefix("socks://") { return "SOCKS5" }
        if lower.hasPrefix("socks4://") { return "SOCKS4" }
        if lower.hasPrefix("https://") { return "HTTPS" }
        return "HTTP"
    }

    public static func isHttpResponse(_ data: Data) -> Bool {
        guard data.count >= 5 else { return false }
        let prefix = Array(data.prefix(5))
        return prefix == [0x48, 0x54, 0x54, 0x50, 0x2F] // "HTTP/"
    }

    public static func isSocks5Reply(_ data: Data) -> Bool {
        guard data.count >= 2 else { return false }
        let bytes = Array(data.prefix(2))
        return bytes[0] == 0x05 && bytes[1] == 0x00
    }

    public static func probeDefaultPorts() async -> Result? {
        await probePorts(defaultScanPorts)
    }

    public static func probePorts(_ ports: [Int]) async -> Result? {
        for port in ports {
            if let proto = await detectProtocol(host: "127.0.0.1", port: port) {
                return Result(port: port, protocolName: proto)
            }
        }
        return nil
    }

    public static func detectProtocol(host: String, port: Int) async -> String? {
        guard port > 0 && port <= 65535 else { return nil }
        async let httpOk = probeHTTP(host: host, port: UInt16(port))
        async let socksOk = probeSOCKS5(host: host, port: UInt16(port))
        let (h, s) = await (httpOk, socksOk)
        if h && s { return protocolMixed }
        if h { return protocolHTTP }
        if s { return protocolSOCKS5 }
        return nil
    }

    private static func probeHTTP(host: String, port: UInt16) async -> Bool {
        let payload = Data("GET / HTTP/1.0\r\nHost: \(host)\r\n\r\n".utf8)
        guard let reply = await sendAndRead(host: host, port: port, payload: payload, minBytes: 5) else {
            return false
        }
        return isHttpResponse(reply)
    }

    private static func probeSOCKS5(host: String, port: UInt16) async -> Bool {
        let payload = Data([0x05, 0x01, 0x00])
        guard let reply = await sendAndRead(host: host, port: port, payload: payload, minBytes: 2) else {
            return false
        }
        return isSocks5Reply(reply)
    }

    private static func sendAndRead(host: String, port: UInt16, payload: Data, minBytes: Int) async -> Data? {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return nil }
        return await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "com.aabacada.muselauncher.probe.\(port)")
            let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
            let lock = NSLock()
            var finished = false
            let finish: (Data?) -> Void = { data in
                lock.lock()
                defer { lock.unlock() }
                guard !finished else { return }
                finished = true
                connection.cancel()
                continuation.resume(returning: data)
            }
            queue.asyncAfter(deadline: .now() + 0.45) {
                finish(nil)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.send(content: payload, completion: .contentProcessed { err in
                        if err != nil {
                            finish(nil)
                            return
                        }
                        connection.receive(minimumIncompleteLength: minBytes, maximumLength: 64) { data, _, _, rErr in
                            if rErr != nil {
                                finish(nil)
                            } else {
                                finish(data)
                            }
                        }
                    })
                case .failed, .cancelled:
                    finish(nil)
                default:
                    break
                }
            }
            connection.start(queue: queue)
        }
    }
}
