import Foundation
import CryptoKit

/// Account metadata model matching upstream Android `Account.java` 1:1.
public struct Account: Identifiable, Codable, Equatable, Hashable {
    public let id: Int64
    public var name: String
    /// Text avatar: 1–2 chars or emoji, default "m".
    public var avatar: String
    /// True when custom image avatar exists at `acct_<id>.png`.
    public var hasImage: Bool
    /// Token used to validate URL scheme / shortcut launches.
    public var shortcutToken: String?
    /// Proxy URL string; empty means follow system network / VPN / TUN.
    public var proxy: String
    /// Searchable tags for sidebar/drawer filtering.
    public var tags: [String]
    /// Bound homepage URL for this isolated account (defaults to Muse).
    public var homeURL: String
    /// Optional parent `AccountGroup.id` for left-rail folder grouping.
    public var groupId: String? = nil
    /// Optional per-account browser fingerprint spoofing configuration (default nil = real device).
    public var fingerprint: AccountFingerprint? = nil
    /// Runtime login state probed from site session cookies (not persisted).
    public var logged: Bool = false

    public var isMuseAccount: Bool {
        MuseUrlHelper.isMusePage(homeURL)
    }

    public var siteHost: String {
        MuseUrlHelper.shortSiteLabel(for: homeURL)
    }

    public init(
        id: Int64,
        name: String,
        avatar: String = "m",
        hasImage: Bool = false,
        shortcutToken: String? = nil,
        proxy: String = "",
        tags: [String] = [],
        homeURL: String = MuseUrlHelper.startURL,
        groupId: String? = nil,
        fingerprint: AccountFingerprint? = nil,
        logged: Bool = false
    ) {
        self.id = id
        self.name = name
        self.avatar = avatar
        self.hasImage = hasImage
        self.shortcutToken = shortcutToken
        self.proxy = proxy
        self.tags = tags
        self.homeURL = MuseUrlHelper.normalizeAccountHomeURL(homeURL)
        let trimmedGroup = groupId?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.groupId = (trimmedGroup?.isEmpty == false) ? trimmedGroup : nil
        self.fingerprint = fingerprint
        self.logged = logged
    }

    enum CodingKeys: String, CodingKey {
        case id, name, avatar, hasImage, shortcutToken = "shortcut_token", proxy, tags, homeURL = "home_url", groupId = "group_id", fingerprint
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int64.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        avatar = (try? c.decode(String.self, forKey: .avatar)) ?? "m"
        hasImage = (try? c.decode(Bool.self, forKey: .hasImage)) ?? false
        if let tok = try? c.decodeIfPresent(String.self, forKey: .shortcutToken), !tok.isEmpty {
            shortcutToken = tok
        } else {
            shortcutToken = nil
        }
        proxy = (try? c.decode(String.self, forKey: .proxy)) ?? ""
        tags = ((try? c.decode([String].self, forKey: .tags)) ?? []).filter { !$0.isEmpty }
        homeURL = MuseUrlHelper.normalizeAccountHomeURL(try? c.decodeIfPresent(String.self, forKey: .homeURL))
        if let gid = try? c.decodeIfPresent(String.self, forKey: .groupId),
           !gid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            groupId = gid.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            groupId = nil
        }
        fingerprint = try? c.decodeIfPresent(AccountFingerprint.self, forKey: .fingerprint)
        logged = false
    }

    /// Deterministic UUID for iOS 17+ `WKWebsiteDataStore(forIdentifier:)` isolation.
    public var dataStoreUUID: UUID {
        Self.dataStoreUUID(forAccountId: id)
    }

    public static func dataStoreUUID(forAccountId id: Int64) -> UUID {
        let seed = "com.aabacada.muselauncher.profile.\(id)"
        let digest = SHA256.hash(data: Data(seed.utf8))
        var bytes = Array(digest.prefix(16))
        // Set UUID v5-style version & RFC 4122 variant bits for deterministic stability.
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        let uuidTuple: uuid_t = (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        )
        return UUID(uuid: uuidTuple)
    }

    /// Dedicated deterministic UUID for the isolated plugin sandbox data store.
    public static let pluginSandboxDataStoreUUID: UUID = {
        let seed = "com.aabacada.muselauncher.plugin.sandbox.v1"
        let digest = SHA256.hash(data: Data(seed.utf8))
        var bytes = Array(digest.prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        let uuidTuple: uuid_t = (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        )
        return UUID(uuid: uuidTuple)
    }()
}
