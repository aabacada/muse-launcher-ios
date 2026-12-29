import Foundation

/// Account backup export/import matching upstream `AccountBackup.java`.
public enum AccountBackup {

    public struct ImportSummary: Equatable {
        public let total: Int
        public let update: Int
        public let add: Int
    }

    public static func exportJson(_ accounts: [Account]?, includeCredentials: Bool = false) -> String? {
        guard let accounts else { return nil }
        let copies = accounts.map { src -> Account in
            Account(
                id: src.id,
                name: src.name,
                avatar: src.avatar,
                hasImage: false,
                shortcutToken: nil,
                proxy: includeCredentials ? src.proxy : stripProxyCredentials(src.proxy),
                tags: src.tags,
                homeURL: src.homeURL,
                groupId: src.groupId,
                fingerprint: src.fingerprint
            )
        }
        return AccountJsonCodec.toJson(copies)
    }

    public static func stripProxyCredentials(_ proxy: String?) -> String {
        guard let proxy, !proxy.isEmpty else { return "" }
        if ProxyNodeParser.isTunnelProxy(proxy) {
            return ProxyNodeParser.redact(proxy)
        }
        guard let atIdx = proxy.firstIndex(of: "@") else { return proxy }
        let head: String
        if let schemeRange = proxy.range(of: "://"), schemeRange.upperBound <= atIdx {
            head = String(proxy[..<schemeRange.upperBound])
        } else {
            head = ""
        }
        return head + String(proxy[proxy.index(after: atIdx)...])
    }

    public static func parseImport(_ raw: String?) -> [Account]? {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return AccountJsonCodec.fromJsonOrNull(raw)
    }

    public static func summarize(existing: [Account], imported: [Account]) -> ImportSummary {
        let existingIds = Set(existing.filter { $0.id > 0 }.map(\.id))
        var update = 0
        var add = 0
        var seen = Set<Int64>()
        for src in imported {
            if src.id > 0 {
                if !seen.insert(src.id).inserted { continue }
                if existingIds.contains(src.id) {
                    update += 1
                } else {
                    add += 1
                }
            } else {
                add += 1
            }
        }
        return ImportSummary(total: update + add, update: update, add: add)
    }
}
