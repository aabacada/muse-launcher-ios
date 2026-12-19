import Foundation
import SwiftUI

/// Central observable state coordinating accounts, stores, WebViews, merged pools,
/// task board, plugins, shared spaces, workflows, and updates.
@MainActor
public final class AppState: ObservableObject {
    public let store: AccountsStore
    public let subscriptions = SubscriptionStore()
    public let taskBoard = TaskBoardStore()
    public let mergedPools = MergedPoolStore()
    public let sharedSpaces = SharedSpaceStore()
    public let workflows = WorkflowEngine()
    public let pluginManager = PluginManager()
    public let downloadManager = MediaDownloadManager()
    public let webViewPool = WebViewPoolManager()

    @Published public var accounts: [Account] = []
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
    @Published public var showGlobalSettings: Bool = false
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
        self.currentAccountId = store.currentId
        self.isFullscreen = store.isFullscreen
        self.themeMode = store.themeMode
        self.languagePref = store.languagePref
        self.pools = mergedPools.pools
        self.subscriptionList = subscriptions.subscriptions
        self.installedPlugins = pluginManager.listInstalled()

        webViewPool.appState = self
        EmbeddedProxyRuntime.shared.sync(accounts: accounts)
        downloadManager.onCancelToken = { [weak self] token in
            self?.webViewPool.cancelDownloadToken(token)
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
    }

    public func switchAccount(id: Int64, targetURL: String? = nil) {
        guard accounts.contains(where: { $0.id == id }) else { return }
        currentAccountId = id
        store.setCurrentId(id)
        if let pool = activeMergedPool, pool.memberAccountIds.contains(id) {
            mergedPools.setActiveMember(poolId: pool.id, accountId: id)
            pools = mergedPools.pools
        } else if let ownerPool = mergedPools.poolContaining(accountId: id), activeMergedPoolId != nil {
            activeMergedPoolId = ownerPool.id
        }
        if let acct = currentAccount {
            _ = webViewPool.webView(for: acct, initialURL: targetURL)
            webViewPool.checkLoginStatus(accountId: id)
        }
        isDrawerOpen = false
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
        let inheritProxy = currentAccount?.proxy ?? ""
        let acct = store.addAccount(proxy: inheritProxy)
        accounts = store.accounts
        EmbeddedProxyRuntime.shared.sync(accounts: accounts)
        switchAccount(id: acct.id)
        return acct
    }

    public func saveAccount(_ updated: Account) {
        let oldProxy = store.findById(updated.id)?.proxy
        store.updateAccount(updated)
        accounts = store.accounts
        let runtimeChanged = EmbeddedProxyRuntime.shared.sync(accounts: accounts)
        if oldProxy != updated.proxy || runtimeChanged {
            webViewPool.destroyWebView(forAccountId: updated.id)
            if updated.id == currentAccountId {
                _ = webViewPool.webView(for: updated)
            }
        }
    }

    public func deleteAccount(id: Int64) {
        taskBoard.removeTasks(forAccountId: id)
        mergedPools.removeDeletedAccount(id)
        AvatarStore.shared.delete(for: id)
        store.deleteAccount(id: id)
        accounts = store.accounts
        EmbeddedProxyRuntime.shared.sync(accounts: accounts)
        pools = mergedPools.pools
        tasks = taskBoard.listSorted()
        if accounts.isEmpty {
            _ = addAccount()
        } else if currentAccountId == id || !accounts.contains(where: { $0.id == currentAccountId }) {
            switchAccount(id: accounts[0].id)
        }
        Task { await webViewPool.wipeDataStore(forAccountId: id) }
    }

    public func reorderAccount(id: Int64, action: AccountsStore.ReorderAction) {
        store.reorderAccount(id: id, toPosition: action)
        accounts = store.accounts
    }

    public func moveAccounts(fromOffsets: IndexSet, toOffset: Int) {
        store.moveAccount(fromOffsets: fromOffsets, toOffset: toOffset)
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
        accounts.first(where: { $0.id == id })?.name ?? "Muse \(id)"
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
