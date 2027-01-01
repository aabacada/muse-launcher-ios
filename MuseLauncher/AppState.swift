import Combine
import Foundation
import SwiftUI
import UIKit

/// Central observable state coordinating accounts, stores, WebViews, merged pools,
/// task board, plugins, shared spaces, workflows, and updates.
@MainActor
public final class AppState: ObservableObject {
    public struct PendingExternalJump: Identifiable, Equatable {
        public let id = UUID()
        public let url: URL
        public let targetKey: String
        public let appName: String
    }

    public let store: AccountsStore
    public let bookmarksStore = BookmarksStore()
    public let appLock = AppLockManager()
    public let subscriptions = SubscriptionStore()
    public let taskBoard = TaskBoardStore()
    public let mergedPools = MergedPoolStore()
    public let sharedSpaces = SharedSpaceStore()
    public let workflows = WorkflowEngine()
    public let pluginManager = PluginManager()
    public let downloadManager = MediaDownloadManager()
    public let webViewPool = WebViewPoolManager()
    public let webdavStore = WebDAVConfigStore()
    private var downloadManagerCancellable: AnyCancellable?
    private var autoBackupTask: Task<Void, Never>?

    @Published public var accounts: [Account] = []
    @Published public var accountGroups: [AccountGroup] = []
    @Published public var expandedGroupIds: Set<String> = []
    @Published public var currentAccountId: Int64 = 1
    @Published public var isFullscreen: Bool = false
    @Published public var isDrawerOpen: Bool = false
    @Published public var searchQuery: String = ""
    @Published public var themeMode: String = "system"
    @Published public var languagePref: String = "system"
    @Published public var systemColorScheme: ColorScheme = .light

    @Published public var pageProgress: Double = 0
    @Published public var isExternalPage: Bool = false
    @Published public var currentURL: String = MuseUrlHelper.startURL
    @Published public var currentPageTitle: String = ""
    @Published public var isBlankStartScreen: Bool = false
    @Published public var showAddressBar: Bool = false
    @Published public var showBookmarksSheet: Bool = false
    @Published public var bookmarks: [Bookmark] = []
    @Published public var pendingExternalJump: PendingExternalJump?
    private var sessionBlockedExternalKeys: Set<String> = []
    @Published public var appLockEnabled: Bool = false
    @Published public var appLockHint: String = ""
    @Published public var isAppLocked: Bool = false
    @Published public var blockWebRTC: Bool = true
    private var lastBackgroundEnteredAt: Date?
    private var isReactivatingProxy: Bool = false
    @Published public var canGoBack: Bool = false
    @Published public var canGoForward: Bool = false
    @Published public var startupMode: String = AccountsStore.startupModeLastUsed
    @Published public var startupAccountId: Int64 = 0
    @Published public var antigravityHansEnabled: Bool = true
    @Published public var antigravityKeepEnglishLabels: Bool = false
    @Published public var githubHansEnabled: Bool = true
    @Published public var xSwipeBackEnabled: Bool = true
    @Published public var isCurrentPageTranslated: Bool = false
    @Published public var isCurrentPageTranslating: Bool = false
    @Published public var pageTranslateBilingual: Bool = false
    @Published public var notifiedAccountIds: Set<Int64> = []

    @Published public var tasks: [TaskBoardStore.TaskBrief] = []
    @Published public var subscriptionList: [ProxySubscription] = []
    @Published public var pools: [MergedPoolStore.MergedAccountPool] = []
    @Published public var activeMergedPoolId: String?
    @Published public var balanceConfirmPoolId: String?

    @Published public var installedPlugins: [PluginManager.InstalledPlugin] = []
    @Published public var activePlugin: PluginManager.InstalledPlugin?
    @Published public var activeFuelAccountId: Int64?
    public var onFuelEvent: ((Int64, String) -> Void)?

    @Published public var toastMessage: String?
    @Published public var pendingUpdate: AppUpdateHelper.ReleaseInfo?
    @Published public var showUpdateAlert: Bool = false

    // Navigation sheets
    @Published public var editingAccount: Account?
    @Published public var fingerprintEditingAccount: Account?
    @Published public var selectableTextSheetContent: String?
    @Published public var showAddAccountSheet: Bool = false
    @Published public var showGlobalSettings: Bool = false
    @Published public var showDownloadsSheet: Bool = false
    @Published public var showTaskBoard: Bool = false
    @Published public var showMergedPoolConfig: Bool = false
    @Published public var editingPool: MergedPoolStore.MergedAccountPool?
    @Published public var showPoolThreads: Bool = false
    @Published public var showSharedSpaces: Bool = false
    @Published public var showWorkflows: Bool = false
    @Published public var showPlugins: Bool = false

    public var effectiveIsDark: Bool {
        switch themeMode {
        case "dark": return true
        case "light": return false
        default: return systemColorScheme == .dark
        }
    }

    public var palette: ThemePalette {
        effectiveIsDark ? .dark : .light
    }

    public var currentAccount: Account? {
        accounts.first { $0.id == currentAccountId } ?? accounts.first
    }

    public var activeMergedPool: MergedPoolStore.MergedAccountPool? {
        guard let id = activeMergedPoolId else { return nil }
        return mergedPools.findById(id)
    }

    public var filteredAccounts: [Account] {
        store.filteredAccounts(query: searchQuery)
    }

    public init() {
        self.store = AccountsStore()
        self.accounts = store.accounts
        self.accountGroups = store.groups
        self.bookmarks = bookmarksStore.bookmarks
        self.appLockEnabled = appLock.isEnabled
        self.appLockHint = appLock.passwordHint
        self.isAppLocked = appLock.isEnabled
        self.blockWebRTC = store.blockWebRTC
        self.isFullscreen = store.isFullscreen
        self.themeMode = store.themeMode
        self.languagePref = store.languagePref
        self.startupMode = store.startupMode
        self.startupAccountId = store.startupAccountId
        self.antigravityHansEnabled = store.antigravityHansEnabled
        self.antigravityKeepEnglishLabels = store.antigravityKeepEnglishLabels
        self.githubHansEnabled = store.githubHansEnabled
        self.xSwipeBackEnabled = store.xSwipeBackEnabled
        self.pageTranslateBilingual = store.pageTranslateBilingual
        self.pools = mergedPools.pools
        self.subscriptionList = subscriptions.subscriptions
        self.installedPlugins = pluginManager.listInstalled()

        switch store.startupMode {
        case AccountsStore.startupModeBlank:
            self.currentAccountId = store.currentId
            self.isBlankStartScreen = true
            self.currentURL = ""
            self.isExternalPage = false
        case AccountsStore.startupModeFixedAccount:
            if let fixed = store.findById(store.startupAccountId) {
                self.currentAccountId = fixed.id
                store.setCurrentId(fixed.id)
                self.isBlankStartScreen = false
                self.currentURL = fixed.homeURL
            } else {
                self.currentAccountId = store.currentId
                self.isBlankStartScreen = false
                self.currentURL = accounts.first(where: { $0.id == store.currentId })?.homeURL ?? MuseUrlHelper.startURL
            }
        default:
            self.currentAccountId = store.currentId
            self.isBlankStartScreen = false
            self.currentURL = accounts.first(where: { $0.id == store.currentId })?.homeURL ?? MuseUrlHelper.startURL
        }

        // Auto-expand only the active account's group on cold launch.
        if !self.isBlankStartScreen,
           let gid = accounts.first(where: { $0.id == self.currentAccountId })?.groupId,
           !gid.isEmpty {
            self.expandedGroupIds = [gid]
        }

        webViewPool.appState = self
        EmbeddedProxyRuntime.shared.sync(accounts: accounts)
        EmbeddedProxyRuntime.shared.startNetworkMonitorIfNeeded { [weak self] in
            Task { @MainActor in
                await self?.reactivateProxyIfNeeded(force: true, reason: "network")
            }
        }
        downloadManager.onCancelToken = { [weak self] token in
            self?.webViewPool.cancelDownloadToken(token)
        }
        downloadManagerCancellable = downloadManager.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
        LocalLoopbackServer.shared.startIfNeeded()

        if let notice = store.takeLoadNotice() {
            let msg = notice == .recoveredFromBackup
                ? Strings.t("账号列表已从备份自动恢复", "Account list recovered from backup", langPref: languagePref)
                : Strings.t("账号数据异常，已重置为初始状态", "Account data corrupted; reset to defaults", langPref: languagePref)
            showToast(msg)
        }

        // Cleanup stale temp files on launch.
        ResourcePolicy.cleanupStaleCacheFiles(in: FileManager.default.temporaryDirectory, maxAgeSeconds: ResourcePolicy.captureCacheMaxAgeSeconds)

        // Check for updates automatically at most once per 24h.
        if AppUpdateHelper.shouldAutoCheck(lastCheckTimestamp: store.lastUpdateCheckTimestamp) {
            Task { await checkForUpdates(manual: false) }
        }

        // Run time-based WebDAV auto-backup silently if configured.
        if WebDAVClient.shouldAutoBackup(config: webdavStore.load()) {
            Task { await performWebDAVAutoBackupIfNeeded(trigger: "launch") }
        }
    }

    public func switchAccount(id: Int64, targetURL: String? = nil) {
        guard accounts.contains(where: { $0.id == id }) else { return }
        isBlankStartScreen = false
        currentAccountId = id
        notifiedAccountIds.remove(id)
        if let gid = accounts.first(where: { $0.id == id })?.groupId, !gid.isEmpty {
            expandedGroupIds.insert(gid)
        }
        store.setCurrentId(id)
        if let pool = activeMergedPool, pool.memberAccountIds.contains(id) {
            mergedPools.setActiveMember(poolId: pool.id, accountId: id)
            pools = mergedPools.pools
        } else if let ownerPool = mergedPools.poolContaining(accountId: id), activeMergedPoolId != nil {
            activeMergedPoolId = ownerPool.id
        }
        if let acct = currentAccount {
            _ = webViewPool.webView(for: acct, initialURL: targetURL)
            webViewPool.syncNavigationStateToAppState(accountId: id)
            webViewPool.checkLoginStatus(accountId: id)
        }
        isDrawerOpen = false
    }

    public func enterBlankStartScreen() {
        activeMergedPoolId = nil
        isBlankStartScreen = true
        isDrawerOpen = false
        pageProgress = 0
        isExternalPage = false
        canGoBack = false
        canGoForward = false
        isCurrentPageTranslated = false
        isCurrentPageTranslating = false
        currentURL = ""
    }

    public func activateMergedPool(_ pool: MergedPoolStore.MergedAccountPool) {
        activeMergedPoolId = pool.id
        let targetId = pool.memberAccountIds.contains(pool.activeAccountId) ? pool.activeAccountId : (pool.memberAccountIds.first ?? currentAccountId)
        switchAccount(id: targetId)
    }

    public func exitMergedPool() {
        activeMergedPoolId = nil
    }

    @discardableResult
    public func addAccount() -> Account {
        addAccount(name: nil, avatar: "", proxy: nil, tags: [], homeURL: MuseUrlHelper.startURL)
    }

    @discardableResult
    public func addAccount(
        name: String? = nil,
        avatar: String = "",
        proxy: String? = nil,
        tags: [String] = [],
        homeURL: String = MuseUrlHelper.startURL,
        groupId: String? = nil
    ) -> Account {
        let inheritProxy = proxy ?? (currentAccount?.proxy ?? "")
        let acct = store.addAccount(name: name, avatar: avatar, proxy: inheritProxy, tags: tags, homeURL: homeURL, groupId: groupId)
        accounts = store.accounts
        EmbeddedProxyRuntime.shared.sync(accounts: accounts)
        switchAccount(id: acct.id)
        return acct
    }

    public func presentAfterMenuDismiss(_ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: action)
    }

    public func saveAccount(_ updated: Account) {
        let old = store.findById(updated.id)
        let oldProxy = old?.proxy
        let oldHomeURL = old?.homeURL
        let oldFingerprint = old?.fingerprint
        let preservedLiveURL = (oldHomeURL == updated.homeURL)
            ? webViewPool.existingWebView(forAccountId: updated.id)?.url?.absoluteString
            : nil
        store.updateAccount(updated)
        accounts = store.accounts
        if let newGid = updated.groupId, !newGid.isEmpty, newGid != old?.groupId {
            expandedGroupIds.insert(newGid)
        }
        let runtimeChanged = EmbeddedProxyRuntime.shared.sync(accounts: accounts)
        if oldProxy != updated.proxy || oldFingerprint != updated.fingerprint || runtimeChanged {
            webViewPool.destroyWebView(forAccountId: updated.id)
            if !isBlankStartScreen && updated.id == currentAccountId {
                _ = webViewPool.webView(for: updated, initialURL: preservedLiveURL ?? updated.homeURL)
                webViewPool.syncNavigationStateToAppState(accountId: updated.id)
            }
        } else if oldHomeURL != updated.homeURL {
            if webViewPool.existingWebView(forAccountId: updated.id) != nil {
                webViewPool.navigate(accountId: updated.id, to: updated.homeURL)
                webViewPool.checkLoginStatus(accountId: updated.id)
            }
            if !isBlankStartScreen && updated.id == currentAccountId {
                currentURL = updated.homeURL
                isExternalPage = false
            }
        }
        scheduleWebDAVAccountChangeBackup()
    }

    public func createFullBackupArchive(options: FullBackupOptions) async throws -> URL {
        let cookies: [Int64: [[String: Any]]] = options.includeCookies
            ? await FullBackupManager.collectCookies(for: accounts)
            : [:]
        return try FullBackupManager.exportFullBackup(
            accountsStore: store,
            bookmarksStore: bookmarksStore,
            subscriptionStore: subscriptions,
            avatarStore: AvatarStore.shared,
            options: options,
            cookiesByAccountId: cookies
        )
    }

    public func reloadAllStateAfterRestore(restoredCookies: [Int64: [[String: Any]]] = [:]) async {
        AvatarStore.shared.clearMemoryCache()
        accounts = store.accounts
        accountGroups = store.groups
        bookmarks = bookmarksStore.bookmarks
        subscriptionList = subscriptions.subscriptions
        mergedPools.reloadFromDisk()
        pools = mergedPools.pools
        installedPlugins = pluginManager.listInstalled()

        themeMode = store.themeMode
        languagePref = store.languagePref
        startupMode = store.startupMode
        startupAccountId = store.startupAccountId
        blockWebRTC = store.blockWebRTC
        antigravityHansEnabled = store.antigravityHansEnabled
        antigravityKeepEnglishLabels = store.antigravityKeepEnglishLabels
        githubHansEnabled = store.githubHansEnabled
        xSwipeBackEnabled = store.xSwipeBackEnabled
        pageTranslateBilingual = store.pageTranslateBilingual
        isFullscreen = store.isFullscreen

        webViewPool.destroyAllWebViews()
        if !restoredCookies.isEmpty {
            await FullBackupManager.restoreCookies(restoredCookies, accounts: accounts)
        }
        EmbeddedProxyRuntime.shared.sync(accounts: accounts)

        if let first = accounts.first(where: { $0.id == store.currentId }) ?? accounts.first {
            currentAccountId = first.id
            store.setCurrentId(first.id)
            if !isBlankStartScreen {
                currentURL = first.homeURL
                _ = webViewPool.webView(for: first)
                webViewPool.syncNavigationStateToAppState(accountId: first.id)
            }
        }
    }

    public func scheduleWebDAVAccountChangeBackup() {
        let cfg = webdavStore.load()
        guard cfg.autoBackupEnabled, cfg.autoFrequency == .onAccountChange, cfg.isConfigured else { return }
        autoBackupTask?.cancel()
        autoBackupTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            await self?.performWebDAVAutoBackupIfNeeded(trigger: "account_change")
        }
    }

    public func performWebDAVAutoBackupIfNeeded(trigger: String) async {
        var cfg = webdavStore.load()
        guard cfg.autoBackupEnabled, cfg.isConfigured else { return }
        if trigger == "launch" && !WebDAVClient.shouldAutoBackup(config: cfg) { return }
        do {
            let options = FullBackupOptions(
                includeProxyCredentials: cfg.includeProxyCredentials,
                includeCookies: cfg.includeCookies,
                password: cfg.backupPassword.isEmpty ? nil : cfg.backupPassword
            )
            let url = try await createFullBackupArchive(options: options)
            defer { try? FileManager.default.removeItem(at: url) }
            try await WebDAVClient.uploadBackup(localFileURL: url, fileName: url.lastPathComponent, config: cfg)
            await WebDAVClient.pruneOldBackups(config: cfg)
            cfg.lastBackupTimestamp = Date().timeIntervalSince1970
            webdavStore.save(cfg)
        } catch {
            // Silent on background auto-backup so normal browsing is never interrupted.
        }
    }

    public func saveAccountFingerprint(accountId: Int64, fingerprint: AccountFingerprint, openCheckPage: Bool = false) {
        guard var acct = store.findById(accountId) else { return }
        let oldFP = acct.fingerprint
        acct.fingerprint = fingerprint
        store.updateAccount(acct)
        accounts = store.accounts

        let targetURL: String?
        if openCheckPage {
            targetURL = AccountFingerprint.checkPageURL
        } else {
            targetURL = webViewPool.existingWebView(forAccountId: accountId)?.url?.absoluteString ?? acct.homeURL
        }

        if oldFP != fingerprint || openCheckPage {
            webViewPool.destroyWebView(forAccountId: accountId)
            if openCheckPage {
                isBlankStartScreen = false
                activeMergedPoolId = nil
                currentAccountId = accountId
                store.setCurrentId(accountId)
            }
            if !isBlankStartScreen && accountId == currentAccountId {
                _ = webViewPool.webView(for: acct, initialURL: targetURL)
                webViewPool.syncNavigationStateToAppState(accountId: accountId)
            }
        }
        let zh = Strings.isZh(languagePref)
        showToast(fingerprint.enabled
                  ? (zh ? "指纹配置已应用：\(fingerprint.shortBadgeText(zh: true))" : "Fingerprint applied: \(fingerprint.shortBadgeText(zh: false))")
                  : (zh ? "已恢复跟随真实设备" : "Restored real device fingerprint"))
    }

    public func deleteAccount(id: Int64) {
        taskBoard.removeTasks(forAccountId: id)
        notifiedAccountIds.remove(id)
        mergedPools.removeDeletedAccount(id)
        AvatarStore.shared.delete(for: id)
        store.deleteAccount(id: id)
        accounts = store.accounts
        startupMode = store.startupMode
        startupAccountId = store.startupAccountId
        EmbeddedProxyRuntime.shared.sync(accounts: accounts)
        pools = mergedPools.pools
        tasks = taskBoard.listSorted()
        if accounts.isEmpty {
            _ = addAccount()
        } else if isBlankStartScreen {
            if !accounts.contains(where: { $0.id == currentAccountId }) {
                currentAccountId = accounts[0].id
                store.setCurrentId(currentAccountId)
            }
        } else if currentAccountId == id || !accounts.contains(where: { $0.id == currentAccountId }) {
            switchAccount(id: accounts[0].id)
        }
        Task { await webViewPool.wipeDataStore(forAccountId: id) }
    }

    public func reorderAccount(id: Int64, action: AccountsStore.ReorderAction) {
        store.reorderAccountWithinScope(id: id, toPosition: action)
        accounts = store.accounts
    }

    public func moveAccounts(fromOffsets: IndexSet, toOffset: Int) {
        store.moveAccount(fromOffsets: fromOffsets, toOffset: toOffset)
        accounts = store.accounts
    }

    public func moveAccounts(inGroupId groupId: String?, fromOffsets source: IndexSet, toOffset destination: Int) {
        store.moveAccountsInScope(groupId: groupId, fromOffsets: source, toOffset: destination)
        accounts = store.accounts
    }

    public func updateLoginState(accountId: Int64, logged: Bool) {
        store.updateLoginState(id: accountId, logged: logged)
        accounts = store.accounts
    }

    public func toggleFullscreen() {
        isFullscreen.toggle()
        store.isFullscreen = isFullscreen
    }

    public func toggleTheme() {
        if effectiveIsDark {
            themeMode = "light"
        } else {
            themeMode = "dark"
        }
        store.themeMode = themeMode
        webViewPool.syncThemeToAll(isDark: effectiveIsDark)
    }

    public func setThemeMode(_ mode: String) {
        themeMode = mode
        store.themeMode = mode
        webViewPool.syncThemeToAll(isDark: effectiveIsDark)
    }

    public func setLanguage(_ pref: String) {
        languagePref = LocaleHelper.normalize(pref)
        store.languagePref = languagePref
    }

    public func setStartupMode(_ mode: String) {
        store.startupMode = mode
        startupMode = store.startupMode
        if startupMode == AccountsStore.startupModeFixedAccount && store.findById(startupAccountId) == nil,
           let first = accounts.first {
            store.startupAccountId = first.id
            startupAccountId = first.id
        }
    }

    public func setStartupAccount(_ accountId: Int64, switchModeToFixed: Bool = true) {
        guard store.findById(accountId) != nil else { return }
        store.startupAccountId = accountId
        startupAccountId = accountId
        if switchModeToFixed {
            store.startupMode = AccountsStore.startupModeFixedAccount
            startupMode = store.startupMode
        }
    }

    public func setAntigravityHansEnabled(_ enabled: Bool) {
        antigravityHansEnabled = enabled
        store.antigravityHansEnabled = enabled
        webViewPool.syncAntigravityHansToAll(
            enabled: enabled,
            keepEnglishLabels: antigravityKeepEnglishLabels
        )
    }

    public func setAntigravityKeepEnglishLabels(_ keep: Bool) {
        antigravityKeepEnglishLabels = keep
        store.antigravityKeepEnglishLabels = keep
        webViewPool.syncAntigravityHansToAll(
            enabled: antigravityHansEnabled,
            keepEnglishLabels: keep
        )
    }

    public func setGithubHansEnabled(_ enabled: Bool) {
        githubHansEnabled = enabled
        store.githubHansEnabled = enabled
        webViewPool.syncGitHubChineseToAll(enabled: enabled)
    }

    public func setXSwipeBackEnabled(_ enabled: Bool) {
        xSwipeBackEnabled = enabled
        store.xSwipeBackEnabled = enabled
        webViewPool.syncXSwipeBackToAll(enabled: enabled)
    }

    public func markAccountNotification(accountId: Int64, reason: String) {
        _ = reason
        guard accounts.contains(where: { $0.id == accountId }) else { return }
        let isCurrentlyViewed = (accountId == currentAccountId && !isBlankStartScreen && !isAppLocked)
        guard !isCurrentlyViewed else { return }
        notifiedAccountIds.insert(accountId)
    }

    public func clearAccountNotification(accountId: Int64) {
        notifiedAccountIds.remove(accountId)
    }

    public func hasUnreadNotification(accountId: Int64) -> Bool {
        notifiedAccountIds.contains(accountId)
    }

    public func updateAntigravityHansDictionary() async -> Result<String, Error> {
        do {
            let ver = try await AntigravityHansHelper.updateFromGitHub(
                proxy: currentAccount?.proxy,
                accountId: currentAccount?.id
            )
            webViewPool.syncAntigravityHansToAll(
                enabled: antigravityHansEnabled,
                keepEnglishLabels: antigravityKeepEnglishLabels,
                forceReinstall: true
            )
            showToast(Strings.t("汉化词库已更新 (\(ver))", "Translation dictionary updated (\(ver))", langPref: languagePref))
            return .success(ver)
        } catch {
            showToast(Strings.t("汉化词库更新失败：\(error.localizedDescription)", "Dictionary update failed: \(error.localizedDescription)", langPref: languagePref))
            return .failure(error)
        }
    }

    public func resetAntigravityHansDictionary() {
        AntigravityHansHelper.clearCachedUpdate()
        webViewPool.syncAntigravityHansToAll(
            enabled: antigravityHansEnabled,
            keepEnglishLabels: antigravityKeepEnglishLabels,
            forceReinstall: true
        )
        showToast(Strings.t("已恢复内置汉化词库", "Restored bundled translation dictionary", langPref: languagePref))
    }

    public func updateGitHubChineseDictionary() async -> Result<String, Error> {
        do {
            let ver = try await GitHubChineseHelper.updateFromGitHub(
                proxy: currentAccount?.proxy,
                accountId: currentAccount?.id
            )
            webViewPool.syncGitHubChineseToAll(enabled: githubHansEnabled, forceReinstall: true)
            showToast(Strings.t("GitHub 词库已更新 (\(ver))", "GitHub dictionary updated (\(ver))", langPref: languagePref))
            return .success(ver)
        } catch {
            showToast(Strings.t("GitHub 词库更新失败：\(error.localizedDescription)", "GitHub dictionary update failed: \(error.localizedDescription)", langPref: languagePref))
            return .failure(error)
        }
    }

    public func resetGitHubChineseDictionary() {
        GitHubChineseHelper.clearCachedUpdate()
        webViewPool.syncGitHubChineseToAll(enabled: githubHansEnabled, forceReinstall: true)
        showToast(Strings.t("已恢复内置 GitHub 词库", "Restored bundled GitHub dictionary", langPref: languagePref))
    }

    // MARK: - Address Bar Actions & Microsoft Page Translation

    public func copyCurrentURL() {
        let raw = currentURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = raw.isEmpty ? (currentAccount?.homeURL ?? "") : raw
        guard !target.isEmpty else { return }
        UIPasteboard.general.string = target
        showToast(Strings.t("已复制网址", "URL copied", langPref: languagePref))
    }

    public func toggleCurrentPageTranslation() {
        guard !isBlankStartScreen else { return }
        let targetLang = MicrosoftPageTranslateHelper.targetLanguage(for: languagePref)
        webViewPool.togglePageTranslation(
            accountId: currentAccountId,
            targetLang: targetLang,
            bilingual: pageTranslateBilingual
        )
    }

    public func setPageTranslateBilingual(_ enabled: Bool) {
        pageTranslateBilingual = enabled
        store.pageTranslateBilingual = enabled
        webViewPool.syncPageTranslateBilingualToAll(bilingual: enabled)
    }

    // MARK: - Left-Rail Account Groups

    public func toggleGroupExpanded(_ groupId: String) {
        if expandedGroupIds.contains(groupId) {
            expandedGroupIds.remove(groupId)
        } else {
            expandedGroupIds.insert(groupId)
        }
    }

    public func groupName(for groupId: String?) -> String? {
        guard let gid = groupId, !gid.isEmpty else { return nil }
        return accountGroups.first(where: { $0.id == gid })?.name
    }

    public func accounts(inGroupId groupId: String) -> [Account] {
        store.accounts(inGroupId: groupId, matching: "")
    }

    public func filteredAccounts(inGroupId groupId: String) -> [Account] {
        store.accounts(inGroupId: groupId, matching: searchQuery)
    }

    public func ungroupedAccounts() -> [Account] {
        store.ungroupedAccounts(matching: "")
    }

    public func filteredUngroupedAccounts() -> [Account] {
        store.ungroupedAccounts(matching: searchQuery)
    }

    public func visibleGroupsForDrawer() -> [AccountGroup] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return accountGroups }
        return accountGroups.filter { group in
            group.name.lowercased().contains(q) || !filteredAccounts(inGroupId: group.id).isEmpty
        }
    }

    public func displayedMembersForDrawer(group: AccountGroup) -> [Account] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return accounts(inGroupId: group.id) }
        let matched = filteredAccounts(inGroupId: group.id)
        if !matched.isEmpty { return matched }
        return accounts(inGroupId: group.id)
    }

    public func groupHasUnreadNotification(_ groupId: String) -> Bool {
        accounts.contains { $0.groupId == groupId && notifiedAccountIds.contains($0.id) }
    }

    public func groupContainsActiveAccount(_ groupId: String) -> Bool {
        guard !isBlankStartScreen && activeMergedPoolId == nil else { return false }
        return accounts.contains { $0.groupId == groupId && $0.id == currentAccountId }
    }

    @discardableResult
    public func addAccountGroup(name: String, icon: String = "") -> AccountGroup {
        let created = store.addGroup(name: name, icon: icon)
        accountGroups = store.groups
        return created
    }

    public func updateAccountGroup(_ group: AccountGroup) {
        store.updateGroup(group)
        accountGroups = store.groups
    }

    public func deleteAccountGroup(id: String) {
        _ = store.deleteGroup(id: id)
        accountGroups = store.groups
        accounts = store.accounts
        expandedGroupIds.remove(id)
    }

    public func moveAccountGroups(fromOffsets source: IndexSet, toOffset destination: Int) {
        store.moveGroups(fromOffsets: source, toOffset: destination)
        accountGroups = store.groups
    }

    public func reorderAccountGroup(id: String, action: AccountsStore.ReorderAction) {
        store.reorderGroup(id: id, toPosition: action)
        accountGroups = store.groups
    }

    public func assignAccountToGroup(accountId: Int64, groupId: String?) {
        store.assignAccount(id: accountId, toGroupId: groupId)
        accounts = store.accounts
        if let gid = groupId?.trimmingCharacters(in: .whitespacesAndNewlines), !gid.isEmpty {
            expandedGroupIds.insert(gid)
        }
    }

    public func navigateCurrentAccount(to rawURL: String) {
        guard let normalized = MuseUrlHelper.normalizeUserInputURL(rawURL) else {
            showToast(Strings.t("请输入有效的网址（如 x.com 或 https://...）", "Please enter a valid URL", langPref: languagePref))
            return
        }
        guard let acct = currentAccount else { return }
        if isBlankStartScreen {
            switchAccount(id: acct.id, targetURL: normalized)
        } else {
            webViewPool.navigate(accountId: acct.id, to: normalized)
        }
    }

    // MARK: - Bookmarks

    public func isCurrentURLBookmarked() -> Bool {
        bookmarksStore.containsURL(currentURL)
    }

    @discardableResult
    public func addBookmark(title: String, url: String) -> Bookmark? {
        let created = bookmarksStore.add(title: title, url: url)
        bookmarks = bookmarksStore.bookmarks
        return created
    }

    @discardableResult
    public func updateBookmark(_ bookmark: Bookmark) -> Bool {
        let ok = bookmarksStore.update(bookmark)
        bookmarks = bookmarksStore.bookmarks
        return ok
    }

    public func deleteBookmark(id: String) {
        bookmarksStore.delete(id: id)
        bookmarks = bookmarksStore.bookmarks
    }

    public func moveBookmarks(fromOffsets source: IndexSet, toOffset destination: Int) {
        bookmarksStore.move(fromOffsets: source, toOffset: destination)
        bookmarks = bookmarksStore.bookmarks
    }

    public func openBookmark(_ bookmark: Bookmark) {
        navigateCurrentAccount(to: bookmark.url)
        showBookmarksSheet = false
    }

    // MARK: - External App Redirect Prompt

    public func requestExternalAppJump(_ url: URL) {
        let key = MuseUrlHelper.externalLaunchKey(for: url)
        if sessionBlockedExternalKeys.contains(key) {
            return
        }
        if pendingExternalJump?.url == url {
            return
        }
        let appName = MuseUrlHelper.externalAppDisplayName(for: url, chinese: Strings.isZh(languagePref))
        pendingExternalJump = PendingExternalJump(url: url, targetKey: key, appName: appName)
    }

    public func allowPendingExternalJump() {
        guard let jump = pendingExternalJump else { return }
        pendingExternalJump = nil
        UIApplication.shared.open(jump.url)
    }

    public func denyPendingExternalJump(blockForSession: Bool) {
        if let jump = pendingExternalJump, blockForSession {
            sessionBlockedExternalKeys.insert(jump.targetKey)
            showToast(Strings.t(
                "本次会话已屏蔽跳转至「\(jump.appName)」",
                "Blocked opening \(jump.appName) for this session",
                langPref: languagePref
            ))
        }
        pendingExternalJump = nil
    }

    // MARK: - App Password Lock

    public func lockAppIfEnabled() {
        if appLockEnabled {
            isAppLocked = true
        }
    }

    public func unlockApp(with password: String) -> Bool {
        if appLock.verify(password) {
            isAppLocked = false
            if !isBlankStartScreen {
                notifiedAccountIds.remove(currentAccountId)
            }
            return true
        }
        return false
    }

    @discardableResult
    public func enableAppLock(password: String, hint: String) -> Bool {
        guard appLock.setPassword(password, hint: hint) else { return false }
        appLockEnabled = appLock.isEnabled
        appLockHint = appLock.passwordHint
        return true
    }

    @discardableResult
    public func changeAppLock(oldPassword: String, newPassword: String, hint: String) -> Bool {
        guard appLock.changePassword(oldPassword: oldPassword, newPassword: newPassword, hint: hint) else {
            return false
        }
        appLockEnabled = appLock.isEnabled
        appLockHint = appLock.passwordHint
        return true
    }

    @discardableResult
    public func disableAppLock(oldPassword: String) -> Bool {
        guard appLock.disable(oldPassword: oldPassword) else { return false }
        appLockEnabled = false
        appLockHint = ""
        isAppLocked = false
        return true
    }

    // MARK: - WebRTC Leak Protection & Proxy Recovery

    public func setBlockWebRTC(_ enabled: Bool) {
        blockWebRTC = enabled
        store.blockWebRTC = enabled
        webViewPool.destroyAllWebViews()
        if !isBlankStartScreen && !isAppLocked, let acct = currentAccount {
            _ = webViewPool.webView(for: acct)
            webViewPool.syncNavigationStateToAppState(accountId: acct.id)
        }
    }

    public func noteDidEnterBackground() {
        lastBackgroundEnteredAt = Date()
    }

    public func handleReturnToForeground() {
        let elapsed = lastBackgroundEnteredAt.map { Date().timeIntervalSince($0) } ?? 0
        lastBackgroundEnteredAt = nil
        LocalLoopbackServer.shared.startIfNeeded()
        Task {
            await self.reactivateProxyIfNeeded(force: elapsed >= 15, reason: "foreground")
        }
    }

    public func reactivateProxyIfNeeded(force: Bool, reason: String) async {
        guard !isReactivatingProxy else { return }
        isReactivatingProxy = true
        defer { isReactivatingProxy = false }

        let currentAccounts = accounts
        let result = await Task.detached(priority: .userInitiated) {
            EmbeddedProxyRuntime.shared.reactivateIfNeeded(accounts: currentAccounts, forceRestart: force)
        }.value

        switch result {
        case .restartedSamePort:
            if reason == "manual" || reason == "foreground" {
                showToast(Strings.t("内置代理已自动重新激活", "Embedded proxy reactivated", langPref: languagePref))
            }
        case .restartedNewPort:
            webViewPool.destroyTunnelWebViews(accounts: accounts)
            if !isBlankStartScreen && !isAppLocked,
               let acct = currentAccount,
               ProxyNodeParser.isTunnelProxy(acct.proxy) {
                _ = webViewPool.webView(for: acct)
                webViewPool.syncNavigationStateToAppState(accountId: acct.id)
            }
            showToast(Strings.t("代理端口已刷新并重新连接", "Proxy port refreshed and reconnected", langPref: languagePref))
        case .failed(let msg):
            showToast(Strings.t("代理重连失败：\(msg)", "Proxy reconnect failed: \(msg)", langPref: languagePref))
        case .healthy:
            if reason == "manual" {
                showToast(Strings.t("内置代理运行正常", "Embedded proxy is healthy", langPref: languagePref))
            }
        case .notNeeded:
            if reason == "manual" {
                showToast(Strings.t("当前没有使用内置隧道代理的账号", "No tunnel proxy accounts configured", langPref: languagePref))
            }
        }
    }

    public func setAutoApproveLevel(_ level: Int) {
        let clamped = AutoApproveHelper.clampLevel(level)
        store.autoApproveLevel = clamped
        webViewPool.syncAutoApproveToAll(level: clamped)
        updateBackgroundKeepAliveState()
    }

    public func setTaskBoardEnabled(_ enabled: Bool) {
        store.taskBoardEnabled = enabled
        webViewPool.syncTaskProbeToAll(enabled: enabled)
        if !enabled {
            taskBoard.clearAll()
            refreshTasks()
        }
    }

    public func setBackgroundKeepAlive(_ enabled: Bool) {
        store.backgroundKeepAliveEnabled = enabled
        updateBackgroundKeepAliveState()
    }

    public func updateBackgroundKeepAliveState() {
        let needed = store.autoApproveLevel >= AutoApproveHelper.levelFullBackground || taskBoard.activeCount > 0
        BackgroundKeepAliveManager.shared.updateKeepAlive(enabled: store.backgroundKeepAliveEnabled, shouldKeepActive: needed)
    }

    public func refreshTasks() {
        tasks = taskBoard.listSorted()
        updateBackgroundKeepAliveState()
    }

    public func refreshPools() {
        pools = mergedPools.pools
    }

    public func refreshSubscriptions() {
        subscriptionList = subscriptions.subscriptions
    }

    public func refreshPlugins() {
        installedPlugins = pluginManager.listInstalled()
    }

    public func handlePoolEvent(accountId: Int64, event: MergedPoolBridgeHelper.ParsedPoolEvent) {
        guard let pool = activeMergedPool ?? mergedPools.poolContaining(accountId: accountId) else { return }
        switch event.type {
        case "QUOTA_EXHAUSTED", "QUOTA_SIGNAL":
            mergedPools.recordMemberQuota(
                poolId: pool.id,
                accountId: accountId,
                weeklyRemainingPercent: 0,
                balanceRemaining: nil,
                weeklyExhausted: true,
                balanceExhausted: false
            )
            let decision = mergedPools.evaluateQuotaAction(poolId: pool.id, currentAccountId: accountId)
            if decision.action == MergedPoolStore.quotaActionSilentSwitchWeekly, let nextId = decision.targetAccountId {
                showToast(Strings.t("周额已用完，自动无感切换到 \(accountName(nextId))", "Weekly quota exhausted, switching to \(accountName(nextId))", langPref: languagePref))
                switchAccount(id: nextId)
            } else if decision.action == MergedPoolStore.quotaActionConfirmBalance {
                balanceConfirmPoolId = pool.id
            } else if decision.action == MergedPoolStore.quotaActionAllExhausted {
                showToast(Strings.t("联合工作组所有成员额度已耗尽", "All workgroup member quotas are exhausted", langPref: languagePref))
            }
            refreshPools()

        case "QUOTA_INFO":
            let w = event.raw["weeklyRemainingPercent"] as? Double
            let b = event.raw["balanceRemaining"] as? Double
            let wEx = (event.raw["weeklyExhausted"] as? Bool) ?? false
            let bEx = (event.raw["balanceExhausted"] as? Bool) ?? false
            mergedPools.recordMemberQuota(poolId: pool.id, accountId: accountId, weeklyRemainingPercent: w, balanceRemaining: b, weeklyExhausted: wEx, balanceExhausted: bEx)
            refreshPools()

        case "THREAD_ACTIVE", "THREAD_TITLE":
            if let path = event.raw["path"] as? String {
                let title = (event.raw["title"] as? String) ?? ""
                mergedPools.upsertThread(poolId: pool.id, path: path, title: title, ownerAccountId: accountId)
                refreshPools()
            }

        case "HANDOFF_SNAPSHOT":
            let tok = (event.raw["token"] as? String) ?? ""
            let files = webViewPool.takeCollectedHandoffFiles(token: tok)
            if !files.isEmpty, let targetId = (event.raw["targetAccountId"] as? NSNumber)?.int64Value {
                LocalLoopbackServer.shared.registerEphemeralMedia(token: tok, files: files)
                switchAccount(id: targetId, targetURL: MergedPoolBridgeHelper.newThreadURL)
                let meta = files.map { (name: $0.lastPathComponent, mime: MergedPoolBridgeHelper.guessMime(fromName: $0.lastPathComponent)) }
                let js = MergedPoolBridgeHelper.buildAttachFilesViaLoopbackScript(
                    baseURL: LocalLoopbackServer.shared.baseURLString,
                    token: tok,
                    files: meta,
                    revealToken: tok,
                    autoSend: false
                )
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                    self?.webViewPool.existingWebView(forAccountId: targetId)?.evaluateJavaScript(js, completionHandler: nil)
                }
            }
        default:
            break
        }
    }

    public func accountName(_ id: Int64) -> String {
        accounts.first(where: { $0.id == id })?.name ?? "账号 \(id)"
    }

    public func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "muselauncher" else { return }
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = comps?.queryItems ?? []
        let accId = items.first(where: { $0.name == "account" })?.value.flatMap(Int64.init)
        let token = items.first(where: { $0.name == "token" })?.value
        let fs = items.first(where: { $0.name == "fullscreen" })?.value == "1"

        if let accId, let acct = store.findById(accId) {
            if let expected = acct.shortcutToken, !expected.isEmpty, expected != token {
                showToast(Strings.t("快捷方式令牌无效", "Invalid shortcut token", langPref: languagePref))
                return
            }
            if fs {
                isFullscreen = true
                store.isFullscreen = true
            }
            switchAccount(id: accId)
        }
    }

    public func checkForUpdates(manual: Bool) async {
        store.lastUpdateCheckTimestamp = Date().timeIntervalSince1970
        let current = AppUpdateHelper.currentAppVersion()
        guard let info = try? await AppUpdateHelper.fetchLatestRelease(proxy: currentAccount?.proxy, accountId: currentAccount?.id) else {
            if manual {
                showToast(Strings.t("检查更新失败，请稍后重试", "Update check failed", langPref: languagePref))
            }
            return
        }
        if AppUpdateHelper.isNewerVersion(remote: info.versionName, current: current) {
            if manual || store.ignoredUpdateTag != info.tagName {
                pendingUpdate = info
                showUpdateAlert = true
            }
        } else if manual {
            showToast(Strings.t("已是最新版本 (v\(current))", "Up to date (v\(current))", langPref: languagePref))
        }
    }

    public func showToast(_ text: String) {
        toastMessage = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) { [weak self] in
            if self?.toastMessage == text {
                self?.toastMessage = nil
            }
        }
    }
}
