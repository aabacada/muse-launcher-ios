import Foundation
import WebKit
import UIKit
import Network

/// Isolated per-account `WKWebView` pool manager enforcing:
/// - `WKWebsiteDataStore(forIdentifier:)` hard isolation per account
/// - `WKWebsiteDataStore.proxyConfigurations` applied strictly BEFORE creating `WKWebView`
/// - Recreates `WKWebView` cleanly if an account's proxy configuration changes
/// - LRU eviction cap (`ResourcePolicy.recommendedWebViewCapacity()`)
/// - Login status detection via `hatch_sess` cookie
/// - Theme, language, auto-approve, task probe, and merged-pool JS bridges
@MainActor
private final class MuseSelectableWebView: WKWebView {
    var onRequestFreeTextSelect: ((String) -> Void)?

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .context else { return }
        let action = UIAction(
            title: "自由选词",
            image: UIImage(systemName: "text.viewfinder")
        ) { [weak self] _ in
            self?.extractAndEmitSelection()
        }
        let inlineMenu = UIMenu(title: "", options: .displayInline, children: [action])
        if builder.menu(for: .standardEdit) != nil {
            builder.insertSibling(inlineMenu, afterMenu: .standardEdit)
        } else {
            builder.insertChild(inlineMenu, atStartOfMenu: .root)
        }
    }

    private func extractAndEmitSelection() {
        let js = """
        (function(){
          try {
            var s = window.getSelection ? String(window.getSelection()).trim() : '';
            if (s) return s;
            var el = document.activeElement;
            if (el && (el.tagName === 'TEXTAREA' || el.tagName === 'INPUT') && typeof el.selectionStart === 'number') {
              return String(el.value || '').slice(el.selectionStart, el.selectionEnd).trim();
            }
          } catch (_) {}
          return '';
        })();
        """
        evaluateJavaScript(js) { [weak self] result, _ in
            guard let text = (result as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else {
                return
            }
            DispatchQueue.main.async {
                self?.onRequestFreeTextSelect?(text)
            }
        }
    }
}

@MainActor
public final class WebViewPoolManager: NSObject, ObservableObject {
    public final class Entry {
        public let accountId: Int64
        public let proxySignature: String
        public let webView: WKWebView
        public let dataStore: WKWebsiteDataStore
        public var homeURL: String
        public var currentURL: String
        public var pageTitle: String = ""
        public var lastTitleUnreadCount: Int = 0
        public var estimatedProgress: Double = 0
        public var isExternalPage: Bool = false
        public var canGoBack: Bool = false
        public var canGoForward: Bool = false
        public var isPageTranslated: Bool = false
        public var isPageTranslating: Bool = false

        init(accountId: Int64, proxySignature: String, webView: WKWebView, dataStore: WKWebsiteDataStore, homeURL: String) {
            self.accountId = accountId
            self.proxySignature = proxySignature
            self.webView = webView
            self.dataStore = dataStore
            self.homeURL = homeURL
            self.currentURL = homeURL
        }
    }

    private final class ScriptHandlerProxy: NSObject, WKScriptMessageHandler {
        weak var owner: WebViewPoolManager?
        let accountId: Int64
        let channel: String

        init(owner: WebViewPoolManager, accountId: Int64, channel: String) {
            self.owner = owner
            self.accountId = accountId
            self.channel = channel
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            owner?.handleScriptMessage(accountId: accountId, channel: channel, body: message.body)
        }
    }

    private final class ActiveWKDownload {
        let token: String
        let download: WKDownload
        var tempURL: URL?
        var fileName: String
        var mimeType: String
        var totalBytes: Int64
        var completedObs: NSKeyValueObservation?
        var totalObs: NSKeyValueObservation?

        init(token: String, download: WKDownload, fileName: String = "download", mimeType: String = "application/octet-stream", totalBytes: Int64 = 0) {
            self.token = token
            self.download = download
            self.fileName = fileName
            self.mimeType = mimeType
            self.totalBytes = totalBytes
        }

        func invalidateObservers() {
            completedObs?.invalidate()
            completedObs = nil
            totalObs?.invalidate()
            totalObs = nil
        }
    }

    private let registry: LruAccountRegistry<Entry>
    private var progressObservations: [Int64: NSKeyValueObservation] = [:]
    private var urlObservations: [Int64: NSKeyValueObservation] = [:]
    private var titleObservations: [Int64: NSKeyValueObservation] = [:]
    private var canGoBackObservations: [Int64: NSKeyValueObservation] = [:]
    private var canGoForwardObservations: [Int64: NSKeyValueObservation] = [:]
    private var activeMediaStreams: [String: (token: String, accountId: Int64, tempURL: URL, handle: FileHandle?, kind: String, name: String)] = [:]
    private var activeWKDownloads: [ObjectIdentifier: ActiveWKDownload] = [:]
    private var wkDownloadByToken: [String: ObjectIdentifier] = [:]
    private var collectedHandoffFiles: [String: [URL]] = [:]
    private var pendingRevealCallbacks: [String: () -> Void] = [:]
    private var backgroundEvictTask: DispatchWorkItem?

    public weak var appState: AppState?

    public override init() {
        let cap = ResourcePolicy.recommendedWebViewCapacity()
        self.registry = LruAccountRegistry<Entry>(maxAlive: cap)
        super.init()
    }

    private func acceptLanguage(for account: Account?) -> String {
        if let fp = account?.fingerprint, fp.enabled {
            return fp.resolvedAcceptLanguage
        }
        return LocaleHelper.acceptLanguageHeader(pref: appState?.store.languagePref)
    }

    public func webView(for account: Account, initialURL: String? = nil) -> WKWebView {
        let rawProxy = account.proxy.trimmingCharacters(in: .whitespacesAndNewlines)
        let fpSig = account.fingerprint?.runtimeSignature ?? "fp_off"
        let proxySig: String
        if ProxyNodeParser.isTunnelProxy(rawProxy) {
            proxySig = "\(rawProxy)|\(EmbeddedProxyRuntime.shared.signatureToken(for: account.id))|\(fpSig)"
        } else {
            proxySig = "\(rawProxy)|\(fpSig)"
        }
        if let existing = registry.get(account.id), existing.proxySignature == proxySig {
            existing.homeURL = account.homeURL
            if let initialURL, let u = URL(string: initialURL), existing.webView.url?.absoluteString != initialURL {
                var req = URLRequest(url: u)
                req.setValue(acceptLanguage(for: account), forHTTPHeaderField: "Accept-Language")
                existing.webView.load(req)
            }
            return existing.webView
        }

        // Proxy changed or first creation -> tear down stale instance first.
        if registry.contains(account.id) {
            destroyWebView(forAccountId: account.id)
        }

        let targetStart = initialURL ?? account.homeURL
        let entry = buildEntry(for: account, rawProxy: rawProxy, proxySignature: proxySig, initialURL: targetStart)
        let evicted = registry.touchAndEvict(account.id, entry)
        for id in evicted where !shouldProtectInactive(accountId: id) {
            destroyWebView(forAccountId: id)
        }
        return entry.webView
    }

    public func existingWebView(forAccountId id: Int64) -> WKWebView? {
        registry.peek(id)?.webView
    }

    public func destroyWebView(forAccountId id: Int64) {
        progressObservations.removeValue(forKey: id)?.invalidate()
        urlObservations.removeValue(forKey: id)?.invalidate()
        titleObservations.removeValue(forKey: id)?.invalidate()
        canGoBackObservations.removeValue(forKey: id)?.invalidate()
        canGoForwardObservations.removeValue(forKey: id)?.invalidate()
        guard let entry = registry.remove(id) else { return }
        let ucc = entry.webView.configuration.userContentController
        ucc.removeScriptMessageHandler(forName: "MuseDownload")
        ucc.removeScriptMessageHandler(forName: "MuseTask")
        ucc.removeScriptMessageHandler(forName: "MusePool")
        ucc.removeScriptMessageHandler(forName: "MuseFuelNative")
        ucc.removeScriptMessageHandler(forName: "MuseNotify")
        ucc.removeScriptMessageHandler(forName: "MuseTranslate")
        entry.webView.stopLoading()
        entry.webView.navigationDelegate = nil
        entry.webView.uiDelegate = nil
    }

    public func wipeDataStore(forAccountId id: Int64) async {
        destroyWebView(forAccountId: id)
        let uuid = Account.dataStoreUUID(forAccountId: id)
        try? await WKWebsiteDataStore.remove(forIdentifier: uuid)
    }

    public func destroyAllWebViews() {
        for id in Array(registry.snapshot().keys) {
            destroyWebView(forAccountId: id)
        }
    }

    public func destroyTunnelWebViews(accounts: [Account]) {
        let tunnelIds = Set(accounts.filter { ProxyNodeParser.isTunnelProxy($0.proxy) }.map(\.id))
        for id in Array(registry.snapshot().keys) where tunnelIds.contains(id) {
            destroyWebView(forAccountId: id)
        }
    }

    public func reloadAccount(id: Int64) {
        guard let entry = registry.peek(id) else { return }
        entry.webView.reload()
    }

    public func navigate(accountId: Int64, to urlString: String) {
        guard let account = appState?.store.findById(accountId),
              let url = URL(string: urlString) else { return }
        let wv = webView(for: account)
        var req = URLRequest(url: url)
        req.setValue(acceptLanguage(for: account), forHTTPHeaderField: "Accept-Language")
        wv.load(req)
    }

    public func goBack(accountId: Int64) {
        guard let entry = registry.peek(accountId), entry.webView.canGoBack else { return }
        entry.webView.goBack()
    }

    public func goForward(accountId: Int64) {
        guard let entry = registry.peek(accountId), entry.webView.canGoForward else { return }
        entry.webView.goForward()
    }

    public func navigateToHome(accountId: Int64) {
        guard let entry = registry.peek(accountId) else { return }
        let homeURL = appState?.store.findById(accountId)?.homeURL ?? entry.homeURL
        entry.homeURL = homeURL
        let wv = entry.webView
        let list = wv.backForwardList.backList.map { $0.url.absoluteString }
        let step = MuseUrlHelper.findLastHomeHistoryStep(list + [wv.url?.absoluteString ?? ""], currentIndex: list.count, homeURL: homeURL)
        if step < 0, let target = wv.backForwardList.item(at: step) {
            wv.go(to: target)
        } else if let url = URL(string: homeURL) {
            var req = URLRequest(url: url)
            req.setValue(acceptLanguage(for: appState?.store.findById(accountId)), forHTTPHeaderField: "Accept-Language")
            wv.load(req)
        }
    }

    public func navigateToMuse(accountId: Int64) {
        navigateToHome(accountId: accountId)
    }

    public func syncNavigationStateToAppState(accountId: Int64) {
        guard let appState, !appState.isBlankStartScreen else { return }
        let home = appState.store.findById(accountId)?.homeURL ?? MuseUrlHelper.startURL
        if let entry = registry.peek(accountId) {
            let liveURL = entry.webView.url?.absoluteString
            let resolvedURL = (liveURL?.isEmpty == false) ? liveURL! : entry.currentURL
            let ext = MuseUrlHelper.isExternalPage(resolvedURL, homeURL: home)
            entry.currentURL = resolvedURL
            entry.pageTitle = entry.webView.title ?? entry.pageTitle
            entry.isExternalPage = ext
            entry.canGoBack = entry.webView.canGoBack
            entry.canGoForward = entry.webView.canGoForward
            appState.currentURL = resolvedURL
            appState.currentPageTitle = entry.pageTitle
            appState.isExternalPage = ext
            appState.canGoBack = entry.canGoBack
            appState.canGoForward = entry.canGoForward
            appState.pageProgress = entry.webView.estimatedProgress
            appState.isCurrentPageTranslated = entry.isPageTranslated
            appState.isCurrentPageTranslating = entry.isPageTranslating
        } else {
            appState.currentURL = home
            appState.currentPageTitle = ""
            appState.isExternalPage = false
            appState.canGoBack = false
            appState.canGoForward = false
            appState.pageProgress = 0
            appState.isCurrentPageTranslated = false
            appState.isCurrentPageTranslating = false
        }
    }

    public func cancelDownloadToken(_ token: String) {
        if let oid = wkDownloadByToken.removeValue(forKey: token),
           let active = activeWKDownloads.removeValue(forKey: oid) {
            active.invalidateObservers()
            let tempToClean = active.tempURL
            active.download.cancel { _ in
                if let tempToClean {
                    try? FileManager.default.removeItem(at: tempToClean)
                }
            }
            return
        }
        let js = "window.__museCancelledDownloads&&window.__museCancelledDownloads.add(\(ScriptResources.jsonQuote(token)));"
        for entry in registry.snapshot().values {
            entry.webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    private func registerWKDownload(_ download: WKDownload) -> ActiveWKDownload {
        let oid = ObjectIdentifier(download)
        if let existing = activeWKDownloads[oid] {
            download.delegate = self
            return existing
        }
        let token = "wk_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(10).lowercased()
        let guessedName = download.originalRequest?.url?.lastPathComponent ?? "download"
        let active = ActiveWKDownload(token: token, download: download, fileName: guessedName.isEmpty ? "download" : guessedName)
        activeWKDownloads[oid] = active
        wkDownloadByToken[token] = oid
        download.delegate = self
        attachProgressObservers(for: active)
        return active
    }

    private func attachProgressObservers(for active: ActiveWKDownload) {
        active.invalidateObservers()
        let token = active.token
        let progress = active.download.progress
        active.completedObs = progress.observe(\.completedUnitCount, options: [.new]) { [weak self] prog, _ in
            let done = prog.completedUnitCount
            let total = prog.totalUnitCount
            DispatchQueue.main.async {
                self?.appState?.downloadManager.updateNativeDownloadProgress(token: token, downloadedBytes: done, totalBytes: total)
            }
        }
        active.totalObs = progress.observe(\.totalUnitCount, options: [.new]) { [weak self] prog, _ in
            let done = prog.completedUnitCount
            let total = prog.totalUnitCount
            DispatchQueue.main.async {
                self?.appState?.downloadManager.updateNativeDownloadProgress(token: token, downloadedBytes: done, totalBytes: total)
            }
        }
    }

    public func syncThemeToAll(isDark: Bool) {
        let script = ThemeCookieHelper.buildDomThemeSyncScript(dark: isDark)
        let cookieValue = isDark ? "dark" : "light"
        for entry in registry.snapshot().values where MuseUrlHelper.isMusePage(entry.currentURL) {
            entry.dataStore.httpCookieStore.getAllCookies { cookies in
                let existing = cookies.first(where: { $0.name == "theme" })?.value
                let raw = ThemeCookieHelper.buildThemeCookieHeader(existingCookies: existing.map { "theme=\($0)" }, dark: isDark)
                _ = raw // Kept for header parity; DOM cookie update executes directly below.
                _ = cookieValue
                DispatchQueue.main.async {
                    entry.webView.evaluateJavaScript(script, completionHandler: nil)
                }
            }
        }
    }

    public func syncAutoApproveToAll(level: Int) {
        let script = AutoApproveHelper.buildSyncScript(level: level)
        for (id, entry) in registry.snapshot() where MuseUrlHelper.isMusePage(entry.currentURL) {
            if level == AutoApproveHelper.levelForeground && id != appState?.store.currentId {
                entry.webView.evaluateJavaScript(AutoApproveHelper.buildStopScript(), completionHandler: nil)
            } else {
                entry.webView.evaluateJavaScript(script, completionHandler: nil)
            }
        }
    }

    public func syncTaskProbeToAll(enabled: Bool) {
        // Keep TaskProbe running on muse.ai tabs even when Task Board UI is off so
        // Muse reply completion / approval events always drive the yellow-dot reminder.
        _ = enabled
        let script = TaskProbeHelper.buildStartScript()
        for entry in registry.snapshot().values where MuseUrlHelper.isMusePage(entry.currentURL) {
            entry.webView.evaluateJavaScript(script, completionHandler: nil)
        }
    }

    public func syncAntigravityHansToAll(enabled: Bool, keepEnglishLabels: Bool, forceReinstall: Bool = false) {
        guard let script = AntigravityHansHelper.buildInjectScript(
            enabled: enabled,
            keepEnglishLabels: keepEnglishLabels,
            forceReinstall: forceReinstall
        ) else { return }
        for entry in registry.snapshot().values where MuseUrlHelper.isAntigravityPage(entry.currentURL) {
            entry.webView.evaluateJavaScript(script, completionHandler: nil)
        }
    }

    public func syncGitHubChineseToAll(enabled: Bool, forceReinstall: Bool = false) {
        for entry in registry.snapshot().values where MuseUrlHelper.isGitHubPage(entry.currentURL) {
            injectGitHubChinese(into: entry.webView, enabled: enabled, forceReinstall: forceReinstall)
        }
    }

    public func injectGitHubChinese(into webView: WKWebView, enabled: Bool, forceReinstall: Bool = false) {
        if !enabled && !forceReinstall {
            webView.evaluateJavaScript(GitHubChineseHelper.buildSyncScript(enabled: false), completionHandler: nil)
            return
        }
        if forceReinstall {
            guard let localeJS = GitHubChineseHelper.loadLocaleScript(),
                  let engineJS = GitHubChineseHelper.loadEngineScript() else { return }
            webView.evaluateJavaScript(localeJS) { [weak webView] _, _ in
                guard let webView else { return }
                let script = """
                window.__webmultiGitHubHansTargetLang = '\(enabled ? "zh" : "en")';
                if (window.__webmultiGitHubHansInstalled === true) {
                  \(GitHubChineseHelper.buildReinstallSyncScript(enabled: enabled))
                } else {
                  \(engineJS)
                }
                """
                webView.evaluateJavaScript(script, completionHandler: nil)
            }
            return
        }
        // Check if already installed on this document so we avoid re-evaluating ~4.2MB bundle on SPA URL changes.
        webView.evaluateJavaScript("window.__webmultiGitHubHansInstalled === true") { [weak webView] result, _ in
            guard let webView else { return }
            if (result as? Bool) == true {
                webView.evaluateJavaScript(GitHubChineseHelper.buildSyncScript(enabled: enabled), completionHandler: nil)
                return
            }
            guard let engineJS = GitHubChineseHelper.loadEngineScript() else { return }
            if let localeJS = GitHubChineseHelper.loadLocaleScript() {
                webView.evaluateJavaScript(localeJS) { [weak webView] _, _ in
                    guard let webView else { return }
                    let script = "window.__webmultiGitHubHansTargetLang = 'zh';\n\(engineJS)"
                    webView.evaluateJavaScript(script, completionHandler: nil)
                }
            } else {
                let script = "window.__webmultiGitHubHansTargetLang = 'zh';\n\(engineJS)"
                webView.evaluateJavaScript(script, completionHandler: nil)
            }
        }
    }

    public func togglePageTranslation(accountId: Int64, targetLang: String, bilingual: Bool) {
        guard let entry = registry.peek(accountId) else { return }
        if entry.isPageTranslated || entry.isPageTranslating {
            entry.isPageTranslated = false
            entry.isPageTranslating = false
            if accountId == appState?.currentAccountId {
                appState?.isCurrentPageTranslated = false
                appState?.isCurrentPageTranslating = false
            }
            entry.webView.evaluateJavaScript(MicrosoftPageTranslateHelper.buildRestoreScript(), completionHandler: nil)
            return
        }
        guard let script = MicrosoftPageTranslateHelper.buildStartScript(targetLang: targetLang, bilingual: bilingual) else { return }
        entry.isPageTranslating = true
        if accountId == appState?.currentAccountId {
            appState?.isCurrentPageTranslating = true
        }
        entry.webView.evaluateJavaScript(script, completionHandler: nil)
    }

    public func syncPageTranslateBilingualToAll(bilingual: Bool) {
        let script = MicrosoftPageTranslateHelper.buildUpdateModeScript(bilingual: bilingual)
        for entry in registry.snapshot().values where entry.isPageTranslated || entry.isPageTranslating {
            entry.webView.evaluateJavaScript(script, completionHandler: nil)
        }
    }

    public func syncXSwipeBackToAll(enabled: Bool) {
        guard let script = XSwipeBackHelper.buildInjectScript(enabled: enabled) else { return }
        for entry in registry.snapshot().values where MuseUrlHelper.isXPage(entry.currentURL) {
            entry.webView.evaluateJavaScript(script, completionHandler: nil)
        }
    }

    public func injectScripts(into webView: WKWebView, accountId: Int64) {
        guard let appState else { return }
        let currentUrl = webView.url?.absoluteString ?? ""

        if MuseUrlHelper.isMusePage(currentUrl) {
            webView.evaluateJavaScript(ThemeCookieHelper.buildDomThemeSyncScript(dark: appState.effectiveIsDark), completionHandler: nil)

            let level = appState.store.autoApproveLevel
            if level > 0 {
                let allowHere = level >= AutoApproveHelper.levelMultiAccount || accountId == appState.store.currentId
                if allowHere {
                    webView.evaluateJavaScript(AutoApproveHelper.buildSyncScript(level: level), completionHandler: nil)
                }
            }

            // Always start lightweight Muse task probe so reply completions trigger the yellow dot.
            webView.evaluateJavaScript(TaskProbeHelper.buildStartScript(), completionHandler: nil)

            // Inject "自由选词" option into Muse's native long-press menu.
            if let selectScript = MuseTextSelectHelper.buildInjectScript(chinese: Strings.isZh(appState.languagePref)) {
                webView.evaluateJavaScript(selectScript, completionHandler: nil)
            }

            if let pool = appState.activeMergedPool, pool.memberAccountIds.contains(accountId) {
                let early = MergedPoolBridgeHelper.buildEarlyNetworkSpyScript()
                let start = MergedPoolBridgeHelper.buildStartBridgeScript(poolId: pool.id, poolName: pool.name, accountId: accountId)
                webView.evaluateJavaScript(early, completionHandler: nil)
                webView.evaluateJavaScript(start, completionHandler: nil)
            }
        } else if MuseUrlHelper.isAntigravityPage(currentUrl) {
            if let script = AntigravityHansHelper.buildInjectScript(
                enabled: appState.antigravityHansEnabled,
                keepEnglishLabels: appState.antigravityKeepEnglishLabels
            ) {
                webView.evaluateJavaScript(script, completionHandler: nil)
            }
            if let probe = NotificationProbeHelper.buildDomBadgeProbeScript(for: currentUrl) {
                webView.evaluateJavaScript(probe, completionHandler: nil)
            }
        } else if MuseUrlHelper.isGitHubPage(currentUrl) {
            injectGitHubChinese(into: webView, enabled: appState.githubHansEnabled)
            if let probe = NotificationProbeHelper.buildDomBadgeProbeScript(for: currentUrl) {
                webView.evaluateJavaScript(probe, completionHandler: nil)
            }
        } else if MuseUrlHelper.isXPage(currentUrl) {
            if let script = XSwipeBackHelper.buildInjectScript(enabled: appState.xSwipeBackEnabled) {
                webView.evaluateJavaScript(script, completionHandler: nil)
            }
            if let probe = NotificationProbeHelper.buildDomBadgeProbeScript(for: currentUrl) {
                webView.evaluateJavaScript(probe, completionHandler: nil)
            }
        }
    }

    public func checkLoginStatus(accountId: Int64) {
        guard let entry = registry.peek(accountId) else { return }
        let homeURL = appState?.store.findById(accountId)?.homeURL ?? entry.homeURL
        entry.dataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            let logged: Bool
            if MuseUrlHelper.isMusePage(homeURL) {
                logged = cookies.contains { c in
                    c.name == MuseUrlHelper.loginCookieName
                        && c.domain.lowercased().contains("muse.ai")
                        && !c.value.isEmpty
                }
            } else if MuseUrlHelper.isXPage(homeURL) {
                logged = cookies.contains { c in
                    let domain = c.domain.lowercased()
                    let isXDomain = domain.contains("x.com") || domain.contains("twitter.com")
                    return isXDomain && (c.name == "auth_token" || c.name == "ct0") && !c.value.isEmpty
                }
            } else if MuseUrlHelper.isAntigravityPage(homeURL) {
                let authNames: Set<String> = ["SID", "__Secure-1PSID", "__Secure-3PSID", "SAPISID", "OSID"]
                logged = cookies.contains { c in
                    let domain = c.domain.lowercased()
                    let isGoogleDomain = domain.contains("google.com")
                    return isGoogleDomain && authNames.contains(c.name) && !c.value.isEmpty
                }
            } else if MuseUrlHelper.isGitHubPage(homeURL) {
                logged = cookies.contains { c in
                    guard c.domain.lowercased().contains("github.com") else { return false }
                    return (c.name == "logged_in" && c.value.lowercased() == "yes")
                        || (c.name == "user_session" && !c.value.isEmpty)
                }
            } else if let canonical = MuseUrlHelper.canonicalSiteDomain(for: homeURL)?.lowercased() {
                logged = cookies.contains { c in
                    c.domain.lowercased().contains(canonical) && !c.value.isEmpty
                }
            } else {
                logged = false
            }
            DispatchQueue.main.async {
                self?.appState?.updateLoginState(accountId: accountId, logged: logged)
            }
        }
    }

    public func scheduleBackgroundEviction() {
        backgroundEvictTask?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let cur = self.appState?.store.currentId
            for id in self.registry.snapshot().keys where id != cur && !self.shouldProtectInactive(accountId: id) {
                self.destroyWebView(forAccountId: id)
            }
            AvatarStore.shared.clearMemoryCache()
        }
        backgroundEvictTask = item
        DispatchQueue.main.asyncAfter(deadline: .now() + ResourcePolicy.backgroundEvictDelaySeconds, execute: item)
    }

    public func cancelBackgroundEviction() {
        backgroundEvictTask?.cancel()
        backgroundEvictTask = nil
    }

    public func handleMemoryWarning() {
        let cur = appState?.store.currentId
        for id in registry.snapshot().keys where id != cur && !shouldProtectInactive(accountId: id) {
            destroyWebView(forAccountId: id)
        }
        AvatarStore.shared.clearMemoryCache()
    }

    private func shouldProtectInactive(accountId: Int64) -> Bool {
        guard let appState else { return false }
        if appState.store.autoApproveLevel >= AutoApproveHelper.levelFullBackground { return true }
        if appState.activeFuelAccountId == accountId { return true }
        if appState.downloadManager.bannerDownload != nil && appState.store.currentId == accountId { return true }
        if !appState.downloadManager.activeDownloads.isEmpty || appState.downloadManager.pendingConfirmation != nil { return true }
        return false
    }

    // MARK: - Construction

    private func buildEntry(for account: Account, rawProxy: String, proxySignature: String, initialURL: String) -> Entry {
        let dataStore = WKWebsiteDataStore(forIdentifier: account.dataStoreUUID)
        dataStore.proxyConfigurations = ProxyHelper.makeProxyConfigurations(forAccountId: account.id, from: rawProxy)

        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = dataStore
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true

        let fp = (account.fingerprint?.enabled == true) ? account.fingerprint : nil
        let shouldBlockWebRTC = fp != nil ? fp!.blockWebRTC : (appState?.blockWebRTC ?? true)
        let ucc = WKUserContentController()
        if shouldBlockWebRTC {
            ucc.addUserScript(WKUserScript(
                source: WebViewBridgeShims.webRTCBlockScript(),
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            ))
        }
        let lang = fp?.languageList.first ?? LocaleHelper.navigatorLanguage(pref: appState?.store.languagePref)
        ucc.addUserScript(WKUserScript(
            source: WebViewBridgeShims.accountBridgeShimScript(navigatorLanguage: lang),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        ))
        if let fp {
            ucc.addUserScript(WKUserScript(
                source: WebViewBridgeShims.fingerprintSpoofScript(for: fp),
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            ))
        }
        let earlySpy = MergedPoolBridgeHelper.buildEarlyNetworkSpyScript()
        if !earlySpy.isEmpty {
            ucc.addUserScript(WKUserScript(source: earlySpy, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }

        ucc.add(ScriptHandlerProxy(owner: self, accountId: account.id, channel: "MuseDownload"), name: "MuseDownload")
        ucc.add(ScriptHandlerProxy(owner: self, accountId: account.id, channel: "MuseTask"), name: "MuseTask")
        ucc.add(ScriptHandlerProxy(owner: self, accountId: account.id, channel: "MusePool"), name: "MusePool")
        ucc.add(ScriptHandlerProxy(owner: self, accountId: account.id, channel: "MuseFuelNative"), name: "MuseFuelNative")
        ucc.add(ScriptHandlerProxy(owner: self, accountId: account.id, channel: "MuseNotify"), name: "MuseNotify")
        ucc.add(ScriptHandlerProxy(owner: self, accountId: account.id, channel: "MuseTranslate"), name: "MuseTranslate")
        ucc.add(ScriptHandlerProxy(owner: self, accountId: account.id, channel: "MuseTextSelect"), name: "MuseTextSelect")
        cfg.userContentController = ucc

        let wv = MuseSelectableWebView(frame: .zero, configuration: cfg)
        wv.onRequestFreeTextSelect = { [weak self] text in
            self?.appState?.selectableTextSheetContent = text
        }
        wv.isOpaque = true
        wv.backgroundColor = appState?.effectiveIsDark == true ? UIColor(red: 0.07, green: 0.075, blue: 0.086, alpha: 1) : UIColor(red: 0.988, green: 0.988, blue: 0.988, alpha: 1)
        wv.allowsBackForwardNavigationGestures = true
        // Clean desktop-friendly Safari UA avoiding forced app-store redirects; overridden when fingerprint spoofing is enabled.
        wv.customUserAgent = fp?.resolvedUserAgent ?? AccountFingerprint.defaultSafariUA
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.tag = Int(account.id)

        let entry = Entry(accountId: account.id, proxySignature: proxySignature, webView: wv, dataStore: dataStore, homeURL: account.homeURL)

        progressObservations[account.id] = wv.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
            guard let self else { return }
            let accId = Int64(view.tag)
            let progress = view.estimatedProgress
            DispatchQueue.main.async {
                if let e = self.registry.peek(accId) {
                    e.estimatedProgress = progress
                }
                if accId == self.appState?.currentAccountId && self.appState?.isBlankStartScreen == false {
                    self.appState?.pageProgress = progress
                }
            }
        }
        urlObservations[account.id] = wv.observe(\.url, options: [.new]) { [weak self] view, _ in
            guard let self else { return }
            let accId = Int64(view.tag)
            let urlStr = view.url?.absoluteString ?? ""
            DispatchQueue.main.async {
                let home = self.appState?.store.findById(accId)?.homeURL ?? MuseUrlHelper.startURL
                let ext = MuseUrlHelper.isExternalPage(urlStr, homeURL: home)
                if let e = self.registry.peek(accId) {
                    e.currentURL = urlStr
                    e.isExternalPage = ext
                }
                if accId == self.appState?.currentAccountId && self.appState?.isBlankStartScreen == false {
                    self.appState?.isExternalPage = ext
                    self.appState?.currentURL = urlStr
                }
                if MuseUrlHelper.isMusePage(urlStr),
                   let appState = self.appState,
                   let selectScript = MuseTextSelectHelper.buildInjectScript(chinese: Strings.isZh(appState.languagePref)) {
                    view.evaluateJavaScript(selectScript, completionHandler: nil)
                } else if MuseUrlHelper.isAntigravityPage(urlStr),
                   let appState = self.appState,
                   appState.antigravityHansEnabled,
                   let script = AntigravityHansHelper.buildInjectScript(
                       enabled: true,
                       keepEnglishLabels: appState.antigravityKeepEnglishLabels
                   ) {
                    view.evaluateJavaScript(script, completionHandler: nil)
                } else if MuseUrlHelper.isGitHubPage(urlStr),
                          let appState = self.appState,
                          appState.githubHansEnabled {
                    self.injectGitHubChinese(into: view, enabled: true)
                } else if MuseUrlHelper.isXPage(urlStr),
                          let appState = self.appState,
                          appState.xSwipeBackEnabled,
                          let script = XSwipeBackHelper.buildInjectScript(enabled: true) {
                    view.evaluateJavaScript(script, completionHandler: nil)
                }
            }
        }
        titleObservations[account.id] = wv.observe(\.title, options: [.new]) { [weak self] view, _ in
            guard let self else { return }
            let accId = Int64(view.tag)
            let titleStr = view.title ?? ""
            DispatchQueue.main.async {
                let unread = NotificationProbeHelper.extractTitleUnreadCount(titleStr)
                if let e = self.registry.peek(accId) {
                    let isCurrentlyViewed = (accId == self.appState?.currentAccountId
                        && self.appState?.isBlankStartScreen == false
                        && self.appState?.isAppLocked == false)
                    if !isCurrentlyViewed && unread > e.lastTitleUnreadCount {
                        self.appState?.markAccountNotification(accountId: accId, reason: "title_badge")
                    }
                    e.lastTitleUnreadCount = unread
                    e.pageTitle = titleStr
                }
                if accId == self.appState?.currentAccountId && self.appState?.isBlankStartScreen == false {
                    self.appState?.currentPageTitle = titleStr
                }
            }
        }
        canGoBackObservations[account.id] = wv.observe(\.canGoBack, options: [.new]) { [weak self] view, _ in
            guard let self else { return }
            let accId = Int64(view.tag)
            let value = view.canGoBack
            DispatchQueue.main.async {
                if let e = self.registry.peek(accId) {
                    e.canGoBack = value
                }
                if accId == self.appState?.currentAccountId && self.appState?.isBlankStartScreen == false {
                    self.appState?.canGoBack = value
                }
            }
        }
        canGoForwardObservations[account.id] = wv.observe(\.canGoForward, options: [.new]) { [weak self] view, _ in
            guard let self else { return }
            let accId = Int64(view.tag)
            let value = view.canGoForward
            DispatchQueue.main.async {
                if let e = self.registry.peek(accId) {
                    e.canGoForward = value
                }
                if accId == self.appState?.currentAccountId && self.appState?.isBlankStartScreen == false {
                    self.appState?.canGoForward = value
                }
            }
        }

        if let u = URL(string: initialURL) {
            var req = URLRequest(url: u)
            req.setValue(acceptLanguage(for: account), forHTTPHeaderField: "Accept-Language")
            wv.load(req)
        }
        return entry
    }

    // MARK: - Bridge Message Dispatch

    private func handleScriptMessage(accountId: Int64, channel: String, body: Any) {
        guard let dict = body as? [String: Any], let appState else { return }
        switch channel {
        case "MuseDownload":
            let method = (dict["method"] as? String) ?? ""
            let token = (dict["token"] as? String) ?? ""
            switch method {
            case "onBegin":
                let ct = (dict["contentType"] as? String) ?? ""
                let len = Int64((dict["length"] as? Double) ?? 0)
                appState.downloadManager.beginWebDownload(token: token, suggestedName: nil, contentType: ct, length: len)
            case "onChunk":
                let chunk = (dict["chunk"] as? String) ?? ""
                appState.downloadManager.appendChunk(token: token, base64: chunk)
            case "onEnd":
                appState.downloadManager.finishDownload(token: token, customFolderBookmarkBase64: appState.store.downloadFolderBookmarkBase64)
            case "onFetchFailed":
                let reason = (dict["reason"] as? String) ?? "Download failed"
                appState.downloadManager.failDownload(token: token, message: reason)
            default:
                break
            }

        case "MuseTask":
            guard let json = dict["json"] as? String,
                  let ev = TaskBoardStore.parseEventJSON(json) else { return }
            if ev.type == "completed" || ev.type == "needs_review" {
                appState.markAccountNotification(accountId: accountId, reason: "muse_\(ev.type)")
            }
            if appState.store.taskBoardEnabled {
                let changed = appState.taskBoard.reportEvent(
                    accountId: accountId,
                    type: ev.type,
                    url: ev.url,
                    title: ev.title,
                    summary: ev.summary
                )
                if changed { appState.refreshTasks() }
            }

        case "MuseNotify":
            let reason = (dict["reason"] as? String) ?? "web"
            appState.markAccountNotification(accountId: accountId, reason: reason)

        case "MusePool":
            let method = (dict["method"] as? String) ?? ""
            switch method {
            case "onPoolEvent":
                if let json = dict["json"] as? String, let ev = MergedPoolBridgeHelper.parsePoolEvent(json) {
                    appState.handlePoolEvent(accountId: accountId, event: ev)
                }
            case "onMediaBegin":
                let token = (dict["token"] as? String) ?? ""
                let kind = (dict["kind"] as? String) ?? "file"
                let name = (dict["fileName"] as? String) ?? "media.bin"
                let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("handoff_\(token)_\(UUID().uuidString.prefix(6))_\(name)")
                FileManager.default.createFile(atPath: tempURL.path, contents: nil)
                let h = try? FileHandle(forWritingTo: tempURL)
                activeMediaStreams[token] = (token, accountId, tempURL, h, kind, name)
            case "onMediaChunk":
                let token = (dict["token"] as? String) ?? ""
                if let s = activeMediaStreams[token], let b64 = dict["chunk"] as? String,
                   let data = Data(base64Encoded: b64, options: .ignoreUnknownCharacters) {
                    s.handle?.write(data)
                }
            case "onMediaEnd":
                let token = (dict["token"] as? String) ?? ""
                if let s = activeMediaStreams.removeValue(forKey: token) {
                    try? s.handle?.close()
                    if (dict["ok"] as? Bool) == true {
                        collectedHandoffFiles[token, default: []].append(s.tempURL)
                    } else {
                        try? FileManager.default.removeItem(at: s.tempURL)
                    }
                }
            case "onHandoffStreamConsumed":
                let token = (dict["token"] as? String) ?? ""
                if let consumed = LocalLoopbackServer.shared.removeEphemeralMedia(token: token) {
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3.0) {
                        _ = MergedPoolStore.deleteTempMediaFiles(consumed)
                    }
                }
            case "onHandoffRevealReady":
                let tok = (dict["revealToken"] as? String) ?? ""
                pendingRevealCallbacks.removeValue(forKey: tok)?()
            default:
                break
            }

        case "MuseFuelNative":
            if let json = dict["json"] as? String {
                appState.onFuelEvent?(accountId, json)
            }
        case "MuseTranslate":
            handleTranslateMessage(accountId: accountId, dict: dict)
        case "MuseTextSelect":
            if let text = (dict["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                DispatchQueue.main.async {
                    appState.selectableTextSheetContent = text
                }
            }
        default:
            break
        }
    }

    private func handleTranslateMessage(accountId: Int64, dict: [String: Any]) {
        guard let appState else { return }
        let method = (dict["method"] as? String) ?? ""
        switch method {
        case "status":
            let active = (dict["active"] as? Bool) ?? false
            let translating = (dict["translating"] as? Bool) ?? false
            if let entry = registry.peek(accountId) {
                entry.isPageTranslated = active
                entry.isPageTranslating = translating
            }
            if accountId == appState.currentAccountId && !appState.isBlankStartScreen {
                appState.isCurrentPageTranslated = active
                appState.isCurrentPageTranslating = translating
            }
            if let errMsg = dict["error"] as? String, !errMsg.isEmpty {
                appState.showToast(Strings.t("网页翻译失败：\(errMsg)", "Page translate failed: \(errMsg)", langPref: appState.languagePref))
            }

        case "translateBatch":
            guard let requestId = dict["requestId"] as? String,
                  let texts = dict["texts"] as? [String],
                  !texts.isEmpty else { return }
            let targetLang = (dict["targetLang"] as? String) ?? MicrosoftPageTranslateHelper.targetLanguage(for: appState.languagePref)
            let proxy = appState.store.findById(accountId)?.proxy
            Task { [weak self] in
                do {
                    let translated = try await MicrosoftPageTranslateHelper.translateBatch(
                        texts: texts,
                        targetLang: targetLang,
                        proxy: proxy,
                        accountId: accountId
                    )
                    await MainActor.run {
                        guard let entry = self?.registry.peek(accountId) else { return }
                        let js = MicrosoftPageTranslateHelper.buildResolveCallbackScript(
                            requestId: requestId,
                            translations: translated,
                            error: nil
                        )
                        entry.webView.evaluateJavaScript(js, completionHandler: nil)
                    }
                } catch {
                    await MainActor.run {
                        guard let entry = self?.registry.peek(accountId) else { return }
                        let js = MicrosoftPageTranslateHelper.buildResolveCallbackScript(
                            requestId: requestId,
                            translations: nil,
                            error: error.localizedDescription
                        )
                        entry.webView.evaluateJavaScript(js, completionHandler: nil)
                    }
                }
            }
        default:
            break
        }
    }

    public func takeCollectedHandoffFiles(token: String) -> [URL] {
        collectedHandoffFiles.removeValue(forKey: token) ?? []
    }
}

extension WebViewPoolManager: WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        let accId = Int64(webView.tag)
        if let entry = registry.peek(accId) {
            entry.isPageTranslated = false
            entry.isPageTranslating = false
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, let appState = self.appState else { return }
            if accId == appState.currentAccountId && !appState.isBlankStartScreen {
                appState.isCurrentPageTranslated = false
                appState.isCurrentPageTranslating = false
            }
        }
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let accId = Int64(webView.tag)
        injectScripts(into: webView, accountId: accId)
        checkLoginStatus(accountId: accId)
        if let url = webView.url?.absoluteString {
            if let pool = appState?.activeMergedPool, pool.memberAccountIds.contains(accId), MuseUrlHelper.isMusePage(url) {
                let title = webView.title ?? ""
                appState?.mergedPools.upsertThread(poolId: pool.id, path: url, title: title, ownerAccountId: accId)
            }
        }
    }

    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        if MuseUrlHelper.shouldPromptExternalAppLaunch(url) {
            decisionHandler(.cancel)
            DispatchQueue.main.async { [weak self] in
                self?.appState?.requestExternalAppJump(url)
            }
            return
        }
        if MuseUrlHelper.isWebViewInternalScheme(url.scheme) {
            if MediaDownloadManager.shouldDownloadNavigationAction(shouldPerformDownload: navigationAction.shouldPerformDownload, url: url) {
                decisionHandler(.download)
            } else {
                decisionHandler(.allow)
            }
        } else {
            decisionHandler(.cancel)
            DispatchQueue.main.async { [weak self] in
                self?.appState?.requestExternalAppJump(url)
            }
        }
    }

    public func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let httpResp = navigationResponse.response as? HTTPURLResponse
        let contentDisposition = httpResp?.value(forHTTPHeaderField: "Content-Disposition")
        if MediaDownloadManager.shouldDownloadNavigationResponse(
            canShowMIMEType: navigationResponse.canShowMIMEType,
            contentDisposition: contentDisposition,
            mimeType: navigationResponse.response.mimeType,
            url: navigationResponse.response.url
        ) {
            decisionHandler(.download)
        } else {
            decisionHandler(.allow)
        }
    }

    public func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        _ = registerWKDownload(download)
    }

    public func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        _ = registerWKDownload(download)
    }

    public func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            if MuseUrlHelper.shouldPromptExternalAppLaunch(url) {
                DispatchQueue.main.async { [weak self] in
                    self?.appState?.requestExternalAppJump(url)
                }
            } else if MediaDownloadManager.shouldDownloadNavigationAction(shouldPerformDownload: navigationAction.shouldPerformDownload, url: url) {
                webView.startDownload(using: navigationAction.request) { [weak self] download in
                    _ = self?.registerWKDownload(download)
                }
            } else {
                webView.load(URLRequest(url: url))
            }
        }
        return nil
    }

    public func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        let originStr = "\(origin.protocol)://\(origin.host)"
        if MuseUrlHelper.isTrustedWebPermissionOrigin(originStr) {
            decisionHandler(.grant)
        } else {
            decisionHandler(.prompt)
        }
    }

    public func webView(_ webView: WKWebView, contextMenuConfigurationForElement elementInfo: WKContextMenuElementInfo, completionHandler: @escaping (UIContextMenuConfiguration?) -> Void) {
        guard let url = elementInfo.linkURL else {
            completionHandler(nil)
            return
        }
        let lower = url.pathExtension.lowercased()
        let isMedia = ["png","jpg","jpeg","webp","gif","mp4","mov"].contains(lower)
        let isDownloadableFile = MediaDownloadManager.isDownloadableLinkURL(url)
        guard isMedia || isDownloadableFile else {
            completionHandler(nil)
            return
        }
        let accId = Int64(webView.tag)
        let proxy = appState?.store.findById(accId)?.proxy
        let langPref = self.appState?.store.languagePref ?? "system"
        let config = UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
            let primaryAction: UIAction
            if isMedia {
                primaryAction = UIAction(title: Strings.t("保存媒体", "Save Media", langPref: langPref), image: UIImage(systemName: "square.and.arrow.down")) { _ in
                    self.appState?.downloadManager.downloadDirectURL(url, proxy: proxy, accountId: accId, customFolderBookmarkBase64: nil)
                }
            } else {
                primaryAction = UIAction(title: Strings.t("下载文件", "Download File", langPref: langPref), image: UIImage(systemName: "arrow.down.circle")) { [weak self, weak webView] _ in
                    webView?.startDownload(using: URLRequest(url: url)) { download in
                        _ = self?.registerWKDownload(download)
                    }
                }
            }
            let copy = UIAction(title: Strings.t("复制链接", "Copy Link", langPref: langPref), image: UIImage(systemName: "doc.on.doc")) { _ in
                UIPasteboard.general.string = url.absoluteString
            }
            return UIMenu(title: "", children: [primaryAction, copy])
        }
        completionHandler(config)
    }

    // MARK: - WKDownloadDelegate

    public func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let active = registerWKDownload(download)
        let mime = response.mimeType ?? MergedPoolBridgeHelper.guessMime(fromName: suggestedFilename)
        let resolvedName = MediaDownloadManager.resolveFileName(suggested: suggestedFilename, mimeType: mime)
        let expectedBytes = max(0, response.expectedContentLength)
        let sourceURL = download.originalRequest?.url ?? response.url

        guard let appState else {
            activeWKDownloads.removeValue(forKey: ObjectIdentifier(download))
            wkDownloadByToken.removeValue(forKey: active.token)
            active.invalidateObservers()
            completionHandler(nil)
            return
        }

        appState.downloadManager.requestConfirmation(
            token: active.token,
            fileName: resolvedName,
            totalBytes: expectedBytes,
            sourceURL: sourceURL
        ) { [weak self, weak download] approved in
            guard let self, let download else {
                completionHandler(nil)
                return
            }
            guard approved else {
                self.activeWKDownloads.removeValue(forKey: ObjectIdentifier(download))
                self.wkDownloadByToken.removeValue(forKey: active.token)
                active.invalidateObservers()
                completionHandler(nil)
                return
            }
            let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("wkdl_\(active.token)_\(resolvedName)")
            try? FileManager.default.removeItem(at: tempURL)

            active.tempURL = tempURL
            active.fileName = resolvedName
            active.mimeType = mime
            active.totalBytes = expectedBytes

            self.appState?.downloadManager.beginNativeDownload(
                token: active.token,
                fileName: resolvedName,
                totalBytes: expectedBytes,
                sourceHost: sourceURL?.host ?? ""
            )
            completionHandler(tempURL)
        }
    }

    public func downloadDidFinish(_ download: WKDownload) {
        let oid = ObjectIdentifier(download)
        guard let active = activeWKDownloads.removeValue(forKey: oid) else { return }
        wkDownloadByToken.removeValue(forKey: active.token)
        active.invalidateObservers()

        guard let tempURL = active.tempURL else { return }
        appState?.downloadManager.completeNativeDownload(
            token: active.token,
            tempURL: tempURL,
            fileName: active.fileName,
            mimeType: active.mimeType,
            customFolderBookmarkBase64: appState?.store.downloadFolderBookmarkBase64
        )
    }

    public func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        let oid = ObjectIdentifier(download)
        guard let active = activeWKDownloads.removeValue(forKey: oid) else { return }
        wkDownloadByToken.removeValue(forKey: active.token)
        active.invalidateObservers()
        appState?.downloadManager.dropPendingConfirmation(id: active.token)
        if let tempURL = active.tempURL {
            try? FileManager.default.removeItem(at: tempURL)
        }
        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
            return
        }
        appState?.downloadManager.failNativeDownload(
            token: active.token,
            fileName: active.fileName,
            message: error.localizedDescription
        )
    }
}
