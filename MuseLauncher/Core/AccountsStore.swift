import Foundation

/// Minimal key-value store abstraction for pure-Swift testability matching upstream `KeyValueStore.java`.
public protocol KeyValueStore: AnyObject {
    func string(forKey key: String) -> String?
    func int64(forKey key: String) -> Int64?
    func bool(forKey key: String) -> Bool?
    func double(forKey key: String) -> Double?
    func set(_ value: String?, forKey key: String)
    func set(_ value: Int64, forKey key: String)
    func set(_ value: Bool, forKey key: String)
    func set(_ value: Double, forKey key: String)
    func remove(forKey key: String)
}

public final class UserDefaultsStore: KeyValueStore {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func string(forKey key: String) -> String? { defaults.string(forKey: key) }
    public func int64(forKey key: String) -> Int64? {
        defaults.object(forKey: key) == nil ? nil : Int64(defaults.integer(forKey: key))
    }
    public func bool(forKey key: String) -> Bool? {
        defaults.object(forKey: key) == nil ? nil : defaults.bool(forKey: key)
    }
    public func double(forKey key: String) -> Double? {
        defaults.object(forKey: key) == nil ? nil : defaults.double(forKey: key)
    }
    public func set(_ value: String?, forKey key: String) {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }
    public func set(_ value: Int64, forKey key: String) { defaults.set(Int(truncatingIfNeeded: value), forKey: key) }
    public func set(_ value: Bool, forKey key: String) { defaults.set(value, forKey: key) }
    public func set(_ value: Double, forKey key: String) { defaults.set(value, forKey: key) }
    public func remove(forKey key: String) { defaults.removeObject(forKey: key) }
}

public final class InMemoryKeyValueStore: KeyValueStore {
    private var storage: [String: Any] = [:]
    public init() {}
    public func string(forKey key: String) -> String? { storage[key] as? String }
    public func int64(forKey key: String) -> Int64? { storage[key] as? Int64 }
    public func bool(forKey key: String) -> Bool? { storage[key] as? Bool }
    public func double(forKey key: String) -> Double? { storage[key] as? Double }
    public func set(_ value: String?, forKey key: String) {
        if let value { storage[key] = value } else { storage.removeValue(forKey: key) }
    }
    public func set(_ value: Int64, forKey key: String) { storage[key] = value }
    public func set(_ value: Bool, forKey key: String) { storage[key] = value }
    public func set(_ value: Double, forKey key: String) { storage[key] = value }
    public func remove(forKey key: String) { storage.removeValue(forKey: key) }
}

/// Account metadata & global settings store with `list_prev` rolling backup and
/// `list_corrupt` recovery, matching upstream `AccountsStore.java` 1:1.
public final class AccountsStore {
    public enum LoadNotice: Equatable {
        case recoveredFromBackup
        case resetAfterCorruption
    }

    public static let startupModeLastUsed = "last_used"
    public static let startupModeFixedAccount = "fixed_account"
    public static let startupModeBlank = "blank"

    private static let keyList = "accounts.list"
    private static let keyListPrev = "accounts.list_prev"
    private static let keyListCorrupt = "accounts.list_corrupt"
    private static let keyGroups = "accounts.groups"
    private static let keyNextId = "accounts.next_id"
    private static let keyCurrentId = "accounts.current_id"
    private static let keyFullscreen = "settings.fullscreen"
    private static let keyThemeMode = "settings.theme_mode" // "system" | "light" | "dark"
    private static let keyLanguage = "settings.language" // "system" | "zh" | "en"
    private static let keyAutoApprove = "settings.auto_approve_level"
    private static let keyTaskBoard = "settings.task_board_enabled"
    private static let keyBgKeepAlive = "settings.background_keep_alive"
    private static let keyDownloadBookmark = "settings.download_folder_bookmark"
    private static let keyDownloadFolderName = "settings.download_folder_name"
    private static let keyLastUpdateCheck = "settings.last_update_check"
    private static let keyIgnoredUpdateTag = "settings.ignored_update_tag"
    private static let keyStartupMode = "settings.startup_mode"
    private static let keyStartupAccountId = "settings.startup_account_id"
    private static let keyAntigravityHansEnabled = "settings.antigravity_hans_enabled"
    private static let keyAntigravityKeepEnglishLabels = "settings.antigravity_keep_english_labels"
    private static let keyBlockWebRTC = "settings.block_webrtc"
    private static let keyGithubHansEnabled = "settings.github_hans_enabled"
    private static let keyXSwipeBackEnabled = "settings.x_swipe_back_enabled"
    private static let keyPageTranslateBilingual = "settings.page_translate_bilingual"

    private let kv: KeyValueStore
    private let useKeychain: Bool
    private var loadNotice: LoadNotice?

    public private(set) var accounts: [Account] = []
    public private(set) var groups: [AccountGroup] = []
    public var currentId: Int64 = 1

    public init(store: KeyValueStore = UserDefaultsStore(), useKeychain: Bool = true) {
        self.kv = store
        self.useKeychain = useKeychain
        load()
        if accounts.isEmpty {
            let first = addAccount(name: "Muse 1", avatar: "m", proxy: "")
            currentId = first.id
            saveCurrentId()
        } else if findById(currentId) == nil {
            currentId = accounts[0].id
            saveCurrentId()
        }
    }

    public func takeLoadNotice() -> LoadNotice? {
        defer { loadNotice = nil }
        return loadNotice
    }

    private func load() {
        let rawList = kv.string(forKey: Self.keyList)
        let rawPrev = kv.string(forKey: Self.keyListPrev)
        if let rawList {
            if let parsed = AccountJsonCodec.fromJsonOrNull(rawList) {
                accounts = unsealAll(parsed)
            } else {
                kv.set(rawList, forKey: Self.keyListCorrupt)
                if let rawPrev, let backup = AccountJsonCodec.fromJsonOrNull(rawPrev) {
                    accounts = unsealAll(backup)
                    loadNotice = .recoveredFromBackup
                    saveList()
                } else {
                    accounts = []
                    loadNotice = .resetAfterCorruption
                }
            }
        }
        let storedCur = kv.int64(forKey: Self.keyCurrentId) ?? (accounts.first?.id ?? 1)
        currentId = storedCur
        let maxId = accounts.map(\.id).max() ?? 0
        let storedNext = kv.int64(forKey: Self.keyNextId) ?? (maxId + 1)
        if storedNext <= maxId {
            kv.set(maxId + 1, forKey: Self.keyNextId)
        }
        if let rawGroups = kv.string(forKey: Self.keyGroups),
           let data = rawGroups.data(using: .utf8),
           let parsedGroups = try? JSONDecoder().decode([AccountGroup].self, from: data) {
            groups = parsedGroups
        } else {
            groups = []
        }
        sanitizeDanglingGroupIds()
    }

    private func sanitizeDanglingGroupIds() {
        let validIds = Set(groups.map(\.id))
        var changed = false
        for i in accounts.indices {
            if let gid = accounts[i].groupId, !validIds.contains(gid) {
                accounts[i].groupId = nil
                changed = true
            }
        }
        if changed {
            saveList()
        }
    }

    private func saveGroups() {
        guard let data = try? JSONEncoder().encode(groups),
              let raw = String(data: data, encoding: .utf8) else { return }
        kv.set(raw, forKey: Self.keyGroups)
    }

    @discardableResult
    public func addGroup(name: String, icon: String = "") -> AccountGroup {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let group = AccountGroup(name: trimmedName.isEmpty ? "分组 \(groups.count + 1)" : trimmedName, icon: icon)
        groups.append(group)
        saveGroups()
        return group
    }

    public func updateGroup(_ updated: AccountGroup) {
        guard let idx = groups.firstIndex(where: { $0.id == updated.id }) else { return }
        let trimmedName = updated.name.trimmingCharacters(in: .whitespacesAndNewlines)
        var copy = updated
        if !trimmedName.isEmpty { copy.name = trimmedName }
        copy.icon = updated.icon.trimmingCharacters(in: .whitespacesAndNewlines)
        groups[idx] = copy
        saveGroups()
    }

    @discardableResult
    public func deleteGroup(id: String) -> Bool {
        guard let idx = groups.firstIndex(where: { $0.id == id }) else { return false }
        groups.remove(at: idx)
        saveGroups()
        var touched = false
        for i in accounts.indices where accounts[i].groupId == id {
            accounts[i].groupId = nil
            touched = true
        }
        if touched {
            saveList()
        }
        return true
    }

    public func moveGroups(fromOffsets source: IndexSet, toOffset destination: Int) {
        var copy = groups
        let moving = source.sorted().map { copy[$0] }
        for index in source.sorted(by: >) {
            copy.remove(at: index)
        }
        let adjusted = destination - source.filter { $0 < destination }.count
        let clamped = max(0, min(adjusted, copy.count))
        copy.insert(contentsOf: moving, at: clamped)
        groups = copy
        saveGroups()
    }

    public func assignAccount(id: Int64, toGroupId groupId: String?) {
        guard let idx = accounts.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = groupId?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let gid = trimmed, !gid.isEmpty {
            guard groups.contains(where: { $0.id == gid }) else { return }
            accounts[idx].groupId = gid
        } else {
            accounts[idx].groupId = nil
        }
        saveList()
    }

    public func reorderGroup(id: String, toPosition action: ReorderAction) {
        guard let idx = groups.firstIndex(where: { $0.id == id }) else { return }
        let item = groups.remove(at: idx)
        let target: Int
        switch action {
        case .up: target = max(0, idx - 1)
        case .down: target = min(groups.count, idx + 1)
        case .top: target = 0
        case .bottom: target = groups.count
        }
        groups.insert(item, at: target)
        saveGroups()
    }

    private func normalizedScopeGroupId(for rawGroupId: String?) -> String? {
        guard let gid = rawGroupId?.trimmingCharacters(in: .whitespacesAndNewlines),
              !gid.isEmpty,
              groups.contains(where: { $0.id == gid }) else {
            return nil
        }
        return gid
    }

    public func reorderAccountWithinScope(id: Int64, toPosition action: ReorderAction) {
        guard let globalIdx = accounts.firstIndex(where: { $0.id == id }) else { return }
        let scopeId = normalizedScopeGroupId(for: accounts[globalIdx].groupId)
        let slotIndices = accounts.indices.filter {
            normalizedScopeGroupId(for: accounts[$0].groupId) == scopeId
        }
        guard let pos = slotIndices.firstIndex(of: globalIdx) else { return }
        var scopedItems = slotIndices.map { accounts[$0] }
        let moving = scopedItems.remove(at: pos)
        let target: Int
        switch action {
        case .up: target = max(0, pos - 1)
        case .down: target = min(scopedItems.count, pos + 1)
        case .top: target = 0
        case .bottom: target = scopedItems.count
        }
        scopedItems.insert(moving, at: target)
        for (slot, acct) in zip(slotIndices, scopedItems) {
            accounts[slot] = acct
        }
        saveList()
    }

    public func moveAccountsInScope(groupId: String?, fromOffsets source: IndexSet, toOffset destination: Int) {
        let scopeId = normalizedScopeGroupId(for: groupId)
        let slotIndices = accounts.indices.filter {
            normalizedScopeGroupId(for: accounts[$0].groupId) == scopeId
        }
        var scopedItems = slotIndices.map { accounts[$0] }
        let moving = source.sorted().map { scopedItems[$0] }
        for index in source.sorted(by: >) {
            scopedItems.remove(at: index)
        }
        let adjusted = destination - source.filter { $0 < destination }.count
        let clamped = max(0, min(adjusted, scopedItems.count))
        scopedItems.insert(contentsOf: moving, at: clamped)
        for (slot, acct) in zip(slotIndices, scopedItems) {
            accounts[slot] = acct
        }
        saveList()
    }

    public func accounts(inGroupId groupId: String, matching query: String = "") -> [Account] {
        filteredAccounts(query: query).filter { $0.groupId == groupId }
    }

    public func ungroupedAccounts(matching query: String = "") -> [Account] {
        let validIds = Set(groups.map(\.id))
        return filteredAccounts(query: query).filter { acct in
            guard let gid = acct.groupId, !gid.isEmpty else { return true }
            return !validIds.contains(gid)
        }
    }

    private func unsealAll(_ list: [Account]) -> [Account] {
        guard useKeychain else { return list }
        return list.map { a in
            var copy = a
            copy.proxy = KeychainProxyCrypto.unseal(accountId: a.id, storedValue: a.proxy)
            return copy
        }
    }

    private func sealAll(_ list: [Account]) -> [Account] {
        guard useKeychain else { return list }
        return list.map { a in
            var copy = a
            copy.proxy = KeychainProxyCrypto.seal(accountId: a.id, proxy: a.proxy)
            return copy
        }
    }

    private func saveList() {
        let sealed = sealAll(accounts)
        guard let encoded = AccountJsonCodec.toJson(sealed) else { return }
        if let prev = kv.string(forKey: Self.keyList),
           prev != encoded,
           AccountJsonCodec.fromJsonOrNull(prev) != nil {
            kv.set(prev, forKey: Self.keyListPrev)
        }
        kv.set(encoded, forKey: Self.keyList)
    }

    private func saveCurrentId() {
        kv.set(currentId, forKey: Self.keyCurrentId)
    }

    public func nextId() -> Int64 {
        let maxExisting = accounts.map(\.id).max() ?? 0
        let stored = kv.int64(forKey: Self.keyNextId) ?? (maxExisting + 1)
        let id = max(stored, maxExisting + 1)
        kv.set(id + 1, forKey: Self.keyNextId)
        return id
    }

    public func findById(_ id: Int64) -> Account? {
        accounts.first { $0.id == id }
    }

    public func setCurrentId(_ id: Int64) {
        currentId = id
        saveCurrentId()
    }

    @discardableResult
    public func addAccount(
        name: String? = nil,
        avatar: String = "m",
        proxy: String = "",
        tags: [String] = [],
        homeURL: String = MuseUrlHelper.startURL,
        groupId: String? = nil
    ) -> Account {
        let id = nextId()
        let normalizedURL = MuseUrlHelper.normalizeAccountHomeURL(homeURL)
        let trimmedName = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let finalName = trimmedName.isEmpty
            ? "\(MuseUrlHelper.defaultNamePrefix(for: normalizedURL)) \(id)"
            : trimmedName
        let trimmedAvatar = avatar.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalAvatar = trimmedAvatar.isEmpty
            ? MuseUrlHelper.defaultAvatar(for: normalizedURL)
            : trimmedAvatar
        let validGroupId: String?
        if let gid = groupId?.trimmingCharacters(in: .whitespacesAndNewlines),
           !gid.isEmpty,
           groups.contains(where: { $0.id == gid }) {
            validGroupId = gid
        } else {
            validGroupId = nil
        }
        let acct = Account(
            id: id,
            name: finalName,
            avatar: finalAvatar,
            hasImage: false,
            shortcutToken: nil,
            proxy: proxy.trimmingCharacters(in: .whitespacesAndNewlines),
            tags: tags.filter { !$0.isEmpty },
            homeURL: normalizedURL,
            groupId: validGroupId
        )
        accounts.append(acct)
        saveList()
        return acct
    }

    public func updateAccount(_ updated: Account) {
        guard let idx = accounts.firstIndex(where: { $0.id == updated.id }) else { return }
        accounts[idx] = updated
        saveList()
    }

    public func updateLoginState(id: Int64, logged: Bool) {
        guard let idx = accounts.firstIndex(where: { $0.id == id }) else { return }
        if accounts[idx].logged != logged {
            accounts[idx].logged = logged
        }
    }

    public func ensureShortcutToken(for id: Int64) -> String {
        guard let idx = accounts.firstIndex(where: { $0.id == id }) else { return "" }
        if let existing = accounts[idx].shortcutToken, !existing.isEmpty {
            return existing
        }
        let tok = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        accounts[idx].shortcutToken = tok
        saveList()
        return tok
    }

    @discardableResult
    public func deleteAccount(id: Int64) -> Bool {
        guard let idx = accounts.firstIndex(where: { $0.id == id }) else { return false }
        accounts.remove(at: idx)
        if useKeychain { KeychainProxyCrypto.delete(accountId: id) }
        if currentId == id {
            currentId = accounts.first?.id ?? 0
            saveCurrentId()
        }
        if startupAccountId == id {
            startupAccountId = 0
            if startupMode == Self.startupModeFixedAccount {
                startupMode = Self.startupModeLastUsed
            }
        }
        saveList()
        return true
    }

    public func moveAccount(fromOffsets source: IndexSet, toOffset destination: Int) {
        var copy = accounts
        let moving = source.sorted().map { copy[$0] }
        for index in source.sorted(by: >) {
            copy.remove(at: index)
        }
        let adjusted = destination - source.filter { $0 < destination }.count
        let clamped = max(0, min(adjusted, copy.count))
        copy.insert(contentsOf: moving, at: clamped)
        accounts = copy
        saveList()
    }

    public func reorderAccount(id: Int64, toPosition action: ReorderAction) {
        guard let idx = accounts.firstIndex(where: { $0.id == id }) else { return }
        let item = accounts.remove(at: idx)
        let target: Int
        switch action {
        case .up: target = max(0, idx - 1)
        case .down: target = min(accounts.count, idx + 1)
        case .top: target = 0
        case .bottom: target = accounts.count
        }
        accounts.insert(item, at: target)
        saveList()
    }

    public enum ReorderAction {
        case up, down, top, bottom
    }

    /// Idempotent backup import matching upstream Android behavior (updates existing IDs in place, appends new ones).
    @discardableResult
    public func importAccounts(_ imported: [Account]) -> AccountBackup.ImportSummary {
        let summary = AccountBackup.summarize(existing: accounts, imported: imported)
        var seen = Set<Int64>()
        for src in imported {
            if src.id > 0 {
                if !seen.insert(src.id).inserted { continue }
                let resolvedGroupId: String? = {
                    guard let gid = src.groupId, groups.contains(where: { $0.id == gid }) else { return nil }
                    return gid
                }()
                if let idx = accounts.firstIndex(where: { $0.id == src.id }) {
                    var existing = accounts[idx]
                    existing.name = src.name
                    existing.avatar = src.avatar.isEmpty ? existing.avatar : src.avatar
                    existing.proxy = src.proxy
                    existing.tags = src.tags
                    existing.homeURL = src.homeURL
                    if let gid = resolvedGroupId { existing.groupId = gid }
                    if let fp = src.fingerprint { existing.fingerprint = fp }
                    accounts[idx] = existing
                } else {
                    let created = Account(
                        id: src.id,
                        name: src.name,
                        avatar: src.avatar.isEmpty ? MuseUrlHelper.defaultAvatar(for: src.homeURL) : src.avatar,
                        hasImage: false,
                        shortcutToken: nil,
                        proxy: src.proxy,
                        tags: src.tags,
                        homeURL: src.homeURL,
                        groupId: resolvedGroupId,
                        fingerprint: src.fingerprint
                    )
                    accounts.append(created)
                }
            } else {
                let resolvedGroupId = src.groupId.flatMap { gid in groups.contains(where: { $0.id == gid }) ? gid : nil }
                _ = addAccount(name: src.name, avatar: src.avatar, proxy: src.proxy, tags: src.tags, homeURL: src.homeURL, groupId: resolvedGroupId)
            }
        }
        let maxId = accounts.map(\.id).max() ?? 0
        if (kv.int64(forKey: Self.keyNextId) ?? 0) <= maxId {
            kv.set(maxId + 1, forKey: Self.keyNextId)
        }
        if !accounts.isEmpty && findById(currentId) == nil {
            currentId = accounts[0].id
            saveCurrentId()
        }
        saveList()
        return summary
    }

    public func filteredAccounts(query: String) -> [Account] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return accounts }
        return accounts.filter { a in
            if a.name.lowercased().contains(q)
                || a.tags.contains(where: { $0.lowercased().contains(q) }) {
                return true
            }
            let host = a.siteHost.lowercased()
            if q.contains(".") {
                return host.contains(q)
            }
            if q.count >= 3 {
                let parts = host.split(separator: ".")
                let stem = parts.count > 1 ? parts.dropLast().joined(separator: ".") : host
                return stem.contains(q)
            }
            return false
        }
    }

    // MARK: - Global Settings & Full Backup Hooks

    public struct GlobalSettingsSnapshot: Codable, Equatable {
        public var isFullscreen: Bool
        public var themeMode: String
        public var languagePref: String
        public var autoApproveLevel: Int
        public var taskBoardEnabled: Bool
        public var backgroundKeepAliveEnabled: Bool
        public var startupMode: String
        public var startupAccountId: Int64
        public var antigravityHansEnabled: Bool
        public var antigravityKeepEnglishLabels: Bool
        public var blockWebRTC: Bool
        public var githubHansEnabled: Bool
        public var xSwipeBackEnabled: Bool
        public var pageTranslateBilingual: Bool

        public init(
            isFullscreen: Bool = false,
            themeMode: String = "system",
            languagePref: String = LocaleHelper.langSystem,
            autoApproveLevel: Int = 0,
            taskBoardEnabled: Bool = false,
            backgroundKeepAliveEnabled: Bool = false,
            startupMode: String = AccountsStore.startupModeLastUsed,
            startupAccountId: Int64 = 0,
            antigravityHansEnabled: Bool = true,
            antigravityKeepEnglishLabels: Bool = false,
            blockWebRTC: Bool = true,
            githubHansEnabled: Bool = true,
            xSwipeBackEnabled: Bool = true,
            pageTranslateBilingual: Bool = false
        ) {
            self.isFullscreen = isFullscreen
            self.themeMode = themeMode
            self.languagePref = languagePref
            self.autoApproveLevel = autoApproveLevel
            self.taskBoardEnabled = taskBoardEnabled
            self.backgroundKeepAliveEnabled = backgroundKeepAliveEnabled
            self.startupMode = startupMode
            self.startupAccountId = startupAccountId
            self.antigravityHansEnabled = antigravityHansEnabled
            self.antigravityKeepEnglishLabels = antigravityKeepEnglishLabels
            self.blockWebRTC = blockWebRTC
            self.githubHansEnabled = githubHansEnabled
            self.xSwipeBackEnabled = xSwipeBackEnabled
            self.pageTranslateBilingual = pageTranslateBilingual
        }
    }

    public func exportGlobalSettings() -> GlobalSettingsSnapshot {
        GlobalSettingsSnapshot(
            isFullscreen: isFullscreen,
            themeMode: themeMode,
            languagePref: languagePref,
            autoApproveLevel: autoApproveLevel,
            taskBoardEnabled: taskBoardEnabled,
            backgroundKeepAliveEnabled: backgroundKeepAliveEnabled,
            startupMode: startupMode,
            startupAccountId: startupAccountId,
            antigravityHansEnabled: antigravityHansEnabled,
            antigravityKeepEnglishLabels: antigravityKeepEnglishLabels,
            blockWebRTC: blockWebRTC,
            githubHansEnabled: githubHansEnabled,
            xSwipeBackEnabled: xSwipeBackEnabled,
            pageTranslateBilingual: pageTranslateBilingual
        )
    }

    public func applyGlobalSettings(_ s: GlobalSettingsSnapshot) {
        isFullscreen = s.isFullscreen
        themeMode = s.themeMode
        languagePref = s.languagePref
        autoApproveLevel = s.autoApproveLevel
        taskBoardEnabled = s.taskBoardEnabled
        backgroundKeepAliveEnabled = s.backgroundKeepAliveEnabled
        startupMode = s.startupMode
        startupAccountId = s.startupAccountId
        antigravityHansEnabled = s.antigravityHansEnabled
        antigravityKeepEnglishLabels = s.antigravityKeepEnglishLabels
        blockWebRTC = s.blockWebRTC
        githubHansEnabled = s.githubHansEnabled
        xSwipeBackEnabled = s.xSwipeBackEnabled
        pageTranslateBilingual = s.pageTranslateBilingual
    }

    public func mergeGroups(_ imported: [AccountGroup]) {
        for g in imported {
            let trimmedName = g.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !g.id.isEmpty, !trimmedName.isEmpty else { continue }
            if let idx = groups.firstIndex(where: { $0.id == g.id }) {
                groups[idx].name = trimmedName
                groups[idx].icon = g.icon.trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                groups.append(AccountGroup(id: g.id, name: trimmedName, icon: g.icon.trimmingCharacters(in: .whitespacesAndNewlines)))
            }
        }
        saveGroups()
    }

    public func replaceAllAccountsAndGroups(accounts newAccounts: [Account], groups newGroups: [AccountGroup], currentId newCurrentId: Int64?) {
        let newIds = Set(newAccounts.map(\.id))
        if useKeychain {
            for old in accounts where !newIds.contains(old.id) {
                KeychainProxyCrypto.delete(accountId: old.id)
            }
        }
        groups = newGroups
        saveGroups()
        let validGroupIds = Set(groups.map(\.id))
        accounts = newAccounts.map { src in
            var copy = src
            if let gid = copy.groupId, !validGroupIds.contains(gid) {
                copy.groupId = nil
            }
            return copy
        }
        if accounts.isEmpty {
            let first = Account(id: 1, name: "Muse 1", avatar: "m", proxy: "")
            accounts = [first]
        }
        let maxId = accounts.map(\.id).max() ?? 1
        kv.set(maxId + 1, forKey: Self.keyNextId)
        if let cid = newCurrentId, accounts.contains(where: { $0.id == cid }) {
            currentId = cid
        } else {
            currentId = accounts[0].id
        }
        saveCurrentId()
        saveList()
    }

    public func setAccountHasImage(id: Int64, hasImage: Bool) {
        guard let idx = accounts.firstIndex(where: { $0.id == id }) else { return }
        if accounts[idx].hasImage != hasImage {
            accounts[idx].hasImage = hasImage
            saveList()
        }
    }

    public var isFullscreen: Bool {
        get { kv.bool(forKey: Self.keyFullscreen) ?? false }
        set { kv.set(newValue, forKey: Self.keyFullscreen) }
    }

    public var themeMode: String {
        get { kv.string(forKey: Self.keyThemeMode) ?? "system" }
        set { kv.set(newValue, forKey: Self.keyThemeMode) }
    }

    public var languagePref: String {
        get { LocaleHelper.normalize(kv.string(forKey: Self.keyLanguage)) }
        set { kv.set(LocaleHelper.normalize(newValue), forKey: Self.keyLanguage) }
    }

    public var autoApproveLevel: Int {
        get { AutoApproveHelper.clampLevel(Int(kv.int64(forKey: Self.keyAutoApprove) ?? 0)) }
        set { kv.set(Int64(AutoApproveHelper.clampLevel(newValue)), forKey: Self.keyAutoApprove) }
    }

    public var taskBoardEnabled: Bool {
        get { kv.bool(forKey: Self.keyTaskBoard) ?? false }
        set { kv.set(newValue, forKey: Self.keyTaskBoard) }
    }

    public var backgroundKeepAliveEnabled: Bool {
        get { kv.bool(forKey: Self.keyBgKeepAlive) ?? false }
        set { kv.set(newValue, forKey: Self.keyBgKeepAlive) }
    }

    public var downloadFolderBookmarkBase64: String? {
        get { kv.string(forKey: Self.keyDownloadBookmark) }
        set { kv.set(newValue, forKey: Self.keyDownloadBookmark) }
    }

    public var downloadFolderName: String? {
        get { kv.string(forKey: Self.keyDownloadFolderName) }
        set { kv.set(newValue, forKey: Self.keyDownloadFolderName) }
    }

    public var lastUpdateCheckTimestamp: TimeInterval {
        get { kv.double(forKey: Self.keyLastUpdateCheck) ?? 0 }
        set { kv.set(newValue, forKey: Self.keyLastUpdateCheck) }
    }

    public var ignoredUpdateTag: String? {
        get { kv.string(forKey: Self.keyIgnoredUpdateTag) }
        set { kv.set(newValue, forKey: Self.keyIgnoredUpdateTag) }
    }

    public var startupMode: String {
        get {
            let raw = kv.string(forKey: Self.keyStartupMode) ?? Self.startupModeLastUsed
            switch raw {
            case Self.startupModeFixedAccount, Self.startupModeBlank, Self.startupModeLastUsed:
                return raw
            default:
                return Self.startupModeLastUsed
            }
        }
        set {
            switch newValue {
            case Self.startupModeFixedAccount, Self.startupModeBlank, Self.startupModeLastUsed:
                kv.set(newValue, forKey: Self.keyStartupMode)
            default:
                kv.set(Self.startupModeLastUsed, forKey: Self.keyStartupMode)
            }
        }
    }

    public var startupAccountId: Int64 {
        get { kv.int64(forKey: Self.keyStartupAccountId) ?? 0 }
        set { kv.set(newValue, forKey: Self.keyStartupAccountId) }
    }

    public var antigravityHansEnabled: Bool {
        get { kv.bool(forKey: Self.keyAntigravityHansEnabled) ?? true }
        set { kv.set(newValue, forKey: Self.keyAntigravityHansEnabled) }
    }

    public var antigravityKeepEnglishLabels: Bool {
        get { kv.bool(forKey: Self.keyAntigravityKeepEnglishLabels) ?? false }
        set { kv.set(newValue, forKey: Self.keyAntigravityKeepEnglishLabels) }
    }

    public var blockWebRTC: Bool {
        get { kv.bool(forKey: Self.keyBlockWebRTC) ?? true }
        set { kv.set(newValue, forKey: Self.keyBlockWebRTC) }
    }

    public var githubHansEnabled: Bool {
        get { kv.bool(forKey: Self.keyGithubHansEnabled) ?? true }
        set { kv.set(newValue, forKey: Self.keyGithubHansEnabled) }
    }

    public var xSwipeBackEnabled: Bool {
        get { kv.bool(forKey: Self.keyXSwipeBackEnabled) ?? true }
        set { kv.set(newValue, forKey: Self.keyXSwipeBackEnabled) }
    }

    public var pageTranslateBilingual: Bool {
        get { kv.bool(forKey: Self.keyPageTranslateBilingual) ?? false }
        set { kv.set(newValue, forKey: Self.keyPageTranslateBilingual) }
    }

    public static func appSupportDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("MuseLauncher", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
