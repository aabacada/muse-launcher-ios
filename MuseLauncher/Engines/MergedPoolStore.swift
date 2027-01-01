import Foundation

/// Merged virtual account pool storage & weekly-quota-first scheduler,
/// compatible with `merged_pools.json` v1 shared across Android & Windows.
public final class MergedPoolStore {
    public static let currentSchemaVersion = 1
    public static let maxThreadsPerPool = 80
    public static let defaultCooldownMs: Int64 = 12 * 60 * 60 * 1000
    public static let handoffMediaTTLMs: Int64 = 2 * 60 * 60 * 1000

    public static let reasonMemberRemoved = "member_removed"
    public static let reasonAccountDeleted = "account_deleted"
    public static let reasonAccountLoggedOut = "account_logged_out"
    public static let reasonAccountChanged = "account_changed"
    public static let reasonThreadMissing = "thread_missing"

    public static let quotaActionOK = "ok"
    public static let quotaActionSilentSwitchWeekly = "switch_weekly"
    public static let quotaActionConfirmBalance = "confirm_balance"
    public static let quotaActionSilentSwitchBalance = "switch_balance"
    public static let quotaActionAllExhausted = "all_exhausted"

    public struct PoolMemberStats: Codable, Equatable {
        public var accountId: Int64
        public var weeklyRemainingPercent: Double?
        public var balanceRemaining: Double?
        public var weeklyExhausted: Bool = false
        public var balanceExhausted: Bool = false
        public var cooldownUntilMs: Int64 = 0
        public var lastQuotaCheckMs: Int64 = 0
        public var lastError: String = ""

        public init(accountId: Int64) {
            self.accountId = accountId
        }

        public func hasWeeklyQuota(nowMs: Int64) -> Bool {
            if cooldownUntilMs > nowMs { return false }
            if weeklyExhausted { return false }
            if let pct = weeklyRemainingPercent { return pct > 0.01 }
            return true
        }

        public func hasBalanceQuota(nowMs: Int64) -> Bool {
            if balanceExhausted { return false }
            if let bal = balanceRemaining { return bal > 0.001 }
            return false
        }
    }

    public struct MergedPoolThread: Codable, Equatable, Identifiable {
        public var id: String { "\(ownerAccountId)|\(path)" }
        public var path: String
        public var title: String
        public var ownerAccountId: Int64
        public var updatedAtMs: Int64
        public var unavailableReason: String = ""
        public var handoffSummary: String = ""

        public init(path: String, title: String, ownerAccountId: Int64, updatedAtMs: Int64, unavailableReason: String = "", handoffSummary: String = "") {
            self.path = path
            self.title = title
            self.ownerAccountId = ownerAccountId
            self.updatedAtMs = updatedAtMs
            self.unavailableReason = unavailableReason
            self.handoffSummary = handoffSummary
        }
    }

    public struct MergedAccountPool: Codable, Equatable, Identifiable {
        public var id: String
        public var name: String
        public var avatar: String
        public var hasImage: Bool
        public var proxy: String
        public var forceProxy: Bool
        public var shortcutToken: String
        public var tags: [String]
        public var memberAccountIds: [Int64]
        public var activeAccountId: Int64
        public var heavyMediaSticky: Bool
        public var autoHandoffOnQuota: Bool
        public var quotaPolicyVersion: Int
        public var memberStats: [String: PoolMemberStats]
        public var threads: [MergedPoolThread]
        public var balanceModeConfirmed: Bool

        public init(
            id: String = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
            name: String,
            avatar: String = "G",
            hasImage: Bool = false,
            proxy: String = "",
            forceProxy: Bool = false,
            shortcutToken: String = "",
            tags: [String] = [],
            memberAccountIds: [Int64],
            activeAccountId: Int64? = nil,
            heavyMediaSticky: Bool = true,
            autoHandoffOnQuota: Bool = true,
            quotaPolicyVersion: Int = 1,
            memberStats: [String: PoolMemberStats] = [:],
            threads: [MergedPoolThread] = [],
            balanceModeConfirmed: Bool = false
        ) {
            self.id = id
            self.name = name
            self.avatar = avatar
            self.hasImage = hasImage
            self.proxy = proxy
            self.forceProxy = forceProxy
            self.shortcutToken = shortcutToken
            self.tags = tags
            self.memberAccountIds = memberAccountIds
            self.activeAccountId = activeAccountId ?? memberAccountIds.first ?? 0
            self.heavyMediaSticky = heavyMediaSticky
            self.autoHandoffOnQuota = autoHandoffOnQuota
            self.quotaPolicyVersion = quotaPolicyVersion
            self.memberStats = memberStats
            self.threads = threads
            self.balanceModeConfirmed = balanceModeConfirmed
        }
    }

    public struct QuotaDecision: Equatable {
        public let action: String
        public let targetAccountId: Int64?
        public let reason: String
    }

    private struct StorageEnvelope: Codable {
        var schemaVersion: Int = currentSchemaVersion
        var pools: [MergedAccountPool] = []
    }

    private let fileURL: URL
    public private(set) var pools: [MergedAccountPool] = []

    public init(baseDir: URL = AccountsStore.appSupportDirectory()) {
        self.fileURL = baseDir.appendingPathComponent("merged_pools.json")
        load()
    }

    public func findById(_ id: String) -> MergedAccountPool? {
        pools.first { $0.id == id }
    }

    public func poolContaining(accountId: Int64) -> MergedAccountPool? {
        pools.first { $0.memberAccountIds.contains(accountId) }
    }

    @discardableResult
    public func createPool(name: String, memberAccountIds: [Int64], avatar: String = "G", tags: [String] = []) -> MergedAccountPool {
        let deduped = Array(NSOrderedSet(array: memberAccountIds)).compactMap { $0 as? Int64 }
        let pool = MergedAccountPool(name: name, avatar: avatar, tags: tags, memberAccountIds: deduped)
        pools.append(pool)
        save()
        return pool
    }

    public func updatePool(_ updated: MergedAccountPool) {
        guard let idx = pools.firstIndex(where: { $0.id == updated.id }) else { return }
        var p = updated
        // Mark threads belonging to removed members as unavailable so UI offers one-tap recovery.
        let members = Set(p.memberAccountIds)
        for i in p.threads.indices {
            if !members.contains(p.threads[i].ownerAccountId) && p.threads[i].unavailableReason.isEmpty {
                p.threads[i].unavailableReason = Self.reasonMemberRemoved
            }
        }
        if !members.contains(p.activeAccountId) {
            p.activeAccountId = p.memberAccountIds.first ?? 0
        }
        pools[idx] = p
        save()
    }

    public func deletePool(id: String) {
        pools.removeAll { $0.id == id }
        save()
    }

    public func removeDeletedAccount(_ accountId: Int64) {
        var changed = false
        for i in pools.indices {
            if pools[i].memberAccountIds.contains(accountId) {
                pools[i].memberAccountIds.removeAll { $0 == accountId }
                changed = true
            }
            for t in pools[i].threads.indices where pools[i].threads[t].ownerAccountId == accountId {
                pools[i].threads[t].unavailableReason = Self.reasonAccountDeleted
                changed = true
            }
            if pools[i].activeAccountId == accountId {
                pools[i].activeAccountId = pools[i].memberAccountIds.first ?? 0
                changed = true
            }
        }
        if changed { save() }
    }

    public func setActiveMember(poolId: String, accountId: Int64) {
        guard let idx = pools.firstIndex(where: { $0.id == poolId }),
              pools[idx].memberAccountIds.contains(accountId) else { return }
        pools[idx].activeAccountId = accountId
        save()
    }

    public func upsertThread(poolId: String, path: String, title: String, ownerAccountId: Int64, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        guard let idx = pools.firstIndex(where: { $0.id == poolId }) else { return }
        let normPath = TaskBoardStore.normalizePath(path)
        guard normPath != "/" else { return }
        if let tIdx = pools[idx].threads.firstIndex(where: { $0.ownerAccountId == ownerAccountId && $0.path == normPath }) {
            if !title.isEmpty { pools[idx].threads[tIdx].title = title }
            pools[idx].threads[tIdx].updatedAtMs = nowMs
            pools[idx].threads[tIdx].unavailableReason = ""
        } else {
            pools[idx].threads.insert(MergedPoolThread(path: normPath, title: title.isEmpty ? normPath : title, ownerAccountId: ownerAccountId, updatedAtMs: nowMs), at: 0)
        }
        pools[idx].threads.sort { $0.updatedAtMs > $1.updatedAtMs }
        if pools[idx].threads.count > Self.maxThreadsPerPool {
            pools[idx].threads = Array(pools[idx].threads.prefix(Self.maxThreadsPerPool))
        }
        save()
    }

    public func recordMemberQuota(
        poolId: String,
        accountId: Int64,
        weeklyRemainingPercent: Double?,
        balanceRemaining: Double?,
        weeklyExhausted: Bool,
        balanceExhausted: Bool,
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        guard let idx = pools.firstIndex(where: { $0.id == poolId }) else { return }
        let key = String(accountId)
        var st = pools[idx].memberStats[key] ?? PoolMemberStats(accountId: accountId)
        if let w = weeklyRemainingPercent { st.weeklyRemainingPercent = w }
        if let b = balanceRemaining { st.balanceRemaining = b }
        st.weeklyExhausted = weeklyExhausted
        st.balanceExhausted = balanceExhausted
        st.lastQuotaCheckMs = nowMs
        if weeklyExhausted {
            st.cooldownUntilMs = max(st.cooldownUntilMs, nowMs + Self.defaultCooldownMs)
        }
        pools[idx].memberStats[key] = st
        save()
    }

    /// Weekly-quota-first scheduling policy matching upstream Android v1.6.0:
    /// Never silently spends paid balance while ANY member has weekly quota.
    public func evaluateQuotaAction(poolId: String, currentAccountId: Int64, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> QuotaDecision {
        guard let pool = findById(poolId), !pool.memberAccountIds.isEmpty else {
            return QuotaDecision(action: Self.quotaActionAllExhausted, targetAccountId: nil, reason: "empty_pool")
        }
        let statsOf: (Int64) -> PoolMemberStats = { id in
            pool.memberStats[String(id)] ?? PoolMemberStats(accountId: id)
        }

        if statsOf(currentAccountId).hasWeeklyQuota(nowMs: nowMs) {
            return QuotaDecision(action: Self.quotaActionOK, targetAccountId: currentAccountId, reason: "current_has_weekly")
        }
        if let nextWeekly = pool.memberAccountIds.first(where: { $0 != currentAccountId && statsOf($0).hasWeeklyQuota(nowMs: nowMs) }) {
            return QuotaDecision(action: Self.quotaActionSilentSwitchWeekly, targetAccountId: nextWeekly, reason: "weekly_handoff")
        }
        // All weekly quotas exhausted -> check paid balance.
        let balanceCandidates = pool.memberAccountIds.filter { statsOf($0).hasBalanceQuota(nowMs: nowMs) }
        if balanceCandidates.isEmpty {
            return QuotaDecision(action: Self.quotaActionAllExhausted, targetAccountId: nil, reason: "no_quota_left")
        }
        if !pool.balanceModeConfirmed {
            return QuotaDecision(action: Self.quotaActionConfirmBalance, targetAccountId: balanceCandidates.first, reason: "needs_balance_consent")
        }
        if balanceCandidates.contains(currentAccountId) {
            return QuotaDecision(action: Self.quotaActionOK, targetAccountId: currentAccountId, reason: "current_has_balance")
        }
        return QuotaDecision(action: Self.quotaActionSilentSwitchBalance, targetAccountId: balanceCandidates.first, reason: "balance_handoff")
    }

    public func confirmBalanceMode(poolId: String, confirmed: Bool) {
        guard let idx = pools.firstIndex(where: { $0.id == poolId }) else { return }
        pools[idx].balanceModeConfirmed = confirmed
        save()
    }

    public static func deleteTempMediaFiles(_ urls: [URL]) -> Int {
        var count = 0
        for url in urls {
            if (try? FileManager.default.removeItem(at: url)) != nil {
                count += 1
            }
        }
        return count
    }

    public func reloadFromDisk() {
        pools = []
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let env = try? JSONDecoder().decode(StorageEnvelope.self, from: data) else {
            return
        }
        pools = env.pools
    }

    private func save() {
        let env = StorageEnvelope(schemaVersion: Self.currentSchemaVersion, pools: pools)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        guard let data = try? encoder.encode(env) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
