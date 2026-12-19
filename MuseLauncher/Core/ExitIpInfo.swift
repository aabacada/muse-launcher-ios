import Foundation

/// Exit IP response parser matching upstream `ExitIpInfo.java`.
public struct ExitIpInfo: Equatable {
    public let ip: String
    public let country: String

    public init(ip: String, country: String = "") {
        self.ip = ip
        self.country = country
    }

    public static func parse(_ json: String?) -> ExitIpInfo? {
        guard let json,
              let data = json.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        if let success = o["success"] as? Bool, !success { return nil }
        if let status = o["status"] as? String, status != "success" { return nil }
        let ipCandidate = ((o["ip"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let ip = ipCandidate.isEmpty
            ? ((o["query"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            : ipCandidate
        guard !ip.isEmpty else { return nil }
        let country = ((o["country"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return ExitIpInfo(ip: ip, country: country)
    }

    public static func display(ip: String, country: String?) -> String {
        guard let country, !country.isEmpty else { return ip }
        return "\(ip) (\(country))"
    }

    public var display: String {
        Self.display(ip: ip, country: country)
    }
}
