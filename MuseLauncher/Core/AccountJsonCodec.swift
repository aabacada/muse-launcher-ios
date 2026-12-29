import Foundation

/// Resilient JSON codec matching upstream `AccountJsonCodec.java`.
public enum AccountJsonCodec {

    public static func toJson(_ accounts: [Account]) -> String? {
        var arr: [[String: Any]] = []
        arr.reserveCapacity(accounts.count)
        for a in accounts {
            var o: [String: Any] = [
                "id": a.id,
                "name": a.name,
                "avatar": a.avatar,
                "hasImage": a.hasImage,
                "proxy": a.proxy,
                "tags": a.tags,
                "home_url": MuseUrlHelper.normalizeAccountHomeURL(a.homeURL)
            ]
            if let tok = a.shortcutToken, !tok.isEmpty {
                o["shortcut_token"] = tok
            }
            if let gid = a.groupId?.trimmingCharacters(in: .whitespacesAndNewlines), !gid.isEmpty {
                o["group_id"] = gid
            }
            if let fp = a.fingerprint {
                o["fingerprint"] = fp.toDictionary()
            }
            arr.append(o)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: arr, options: [.withoutEscapingSlashes]) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    /// Returns `nil` if top-level JSON is not a valid array; skips individually corrupted entries.
    public static func fromJsonOrNull(_ raw: String?) -> [Account]? {
        guard let raw, let data = raw.data(using: .utf8) else { return nil }
        guard let obj = try? JSONSerialization.jsonObject(with: data, options: []),
              let arr = obj as? [Any] else {
            return nil
        }
        var out: [Account] = []
        for item in arr {
            guard let o = item as? [String: Any] else { continue }
            guard let idNum = parseInt64(o["id"]),
                  let name = o["name"] as? String else {
                continue
            }
            let avatar = (o["avatar"] as? String) ?? "m"
            let hasImage = (o["hasImage"] as? Bool) ?? false
            let rawTok = o["shortcut_token"] as? String
            let tok = (rawTok?.isEmpty == false) ? rawTok : nil
            let proxy = (o["proxy"] as? String) ?? ""
            var tags: [String] = []
            if let tagArr = o["tags"] as? [Any] {
                for t in tagArr {
                    if let s = t as? String, !s.isEmpty {
                        tags.append(s)
                    }
                }
            }
            let homeURL = MuseUrlHelper.normalizeAccountHomeURL(o["home_url"] as? String)
            let rawGroup = (o["group_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let groupId = (rawGroup?.isEmpty == false) ? rawGroup : nil
            let fingerprint = (o["fingerprint"] as? [String: Any]).flatMap { AccountFingerprint.fromDictionary($0) }
            out.append(Account(
                id: idNum,
                name: name,
                avatar: avatar,
                hasImage: hasImage,
                shortcutToken: tok,
                proxy: proxy,
                tags: tags,
                homeURL: homeURL,
                groupId: groupId,
                fingerprint: fingerprint
            ))
        }
        return out
    }

    private static func parseInt64(_ value: Any?) -> Int64? {
        if let v = value as? Int64 { return v }
        if let v = value as? Int { return Int64(v) }
        if let v = value as? NSNumber { return v.int64Value }
        return nil
    }
}
