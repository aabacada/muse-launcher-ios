import SwiftUI
import WebKit
import UniformTypeIdentifiers

/// Plugin manager sheet: online catalog (`seekstars306/muse-launcher-plugins`),
/// local `.zip` import, uninstall (keep/delete save data), and launch sandboxed plugin.
public struct PluginsView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var catalog: [PluginManager.CatalogEntry] = []
    @State private var loadingCatalog = false
    @State private var installingId: String?
    @State private var showZipImporter = false
    @State private var uninstallTarget: PluginManager.InstalledPlugin?

    public init() {}

    public var body: some View {
        let zh = Strings.isZh(state.languagePref)
        NavigationStack {
            List {
                Section(header: Text(zh ? "已安装插件" : "Installed Plugins")) {
                    if state.installedPlugins.isEmpty {
                        Text(zh ? "尚未安装任何插件" : "No plugins installed")
                            .font(.caption).foregroundColor(.secondary)
                    } else {
                        ForEach(state.installedPlugins) { plugin in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(plugin.manifest.name).font(.subheadline.weight(.semibold))
                                    Text("v\(plugin.manifest.version) · \(plugin.manifest.description)")
                                        .font(.caption).foregroundColor(.secondary).lineLimit(2)
                                }
                                Spacer()
                                Button(zh ? "启动" : "Launch") {
                                    dismiss()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                        state.activePlugin = plugin
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    uninstallTarget = plugin
                                } label: {
                                    Label(zh ? "卸载" : "Uninstall", systemImage: "trash")
                                }
                            }
                        }
                    }
                }

                Section(header: HStack {
                    Text(zh ? "在线插件库" : "Plugin Catalog")
                    Spacer()
                    if loadingCatalog { ProgressView().scaleEffect(0.75) }
                }) {
                    if catalog.isEmpty && !loadingCatalog {
                        Button(zh ? "刷新插件列表" : "Refresh Catalog") {
                            Task { await loadCatalog() }
                        }
                    }
                    ForEach(catalog) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.name).font(.subheadline.weight(.medium))
                                Text("\(entry.version) · \(PluginManifest.formatPlatformLabel(entry.platform, zh: zh)) · \(entry.description)")
                                    .font(.caption).foregroundColor(.secondary).lineLimit(2)
                            }
                            Spacer()
                            if installingId == entry.id {
                                ProgressView()
                            } else {
                                Button(zh ? "安装" : "Install") {
                                    Task { await installCatalogEntry(entry) }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }
            .appleFormSurface(palette: state.palette)
            .navigationTitle(zh ? "扩展插件" : "Plugins")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(zh ? "导入 ZIP" : "Import ZIP") { showZipImporter = true }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(zh ? "完成" : "Done") { dismiss() }
                }
            }
            .task {
                state.refreshPlugins()
                await loadCatalog()
            }
            .fileImporter(isPresented: $showZipImporter, allowedContentTypes: [.zip]) { res in
                if case .success(let url) = res {
                    let acc = url.startAccessingSecurityScopedResource()
                    defer { if acc { url.stopAccessingSecurityScopedResource() } }
                    do {
                        _ = try state.pluginManager.installFromZip(url)
                        state.refreshPlugins()
                        state.showToast(zh ? "插件安装成功" : "Plugin installed")
                    } catch {
                        state.showToast(error.localizedDescription)
                    }
                }
            }
            .confirmationDialog(
                zh ? "卸载「\(uninstallTarget?.manifest.name ?? "")」" : "Uninstall \"\(uninstallTarget?.manifest.name ?? "")\"",
                isPresented: Binding(get: { uninstallTarget != nil }, set: { if !$0 { uninstallTarget = nil } }),
                titleVisibility: .visible
            ) {
                Button(zh ? "仅卸载（保留存档）" : "Uninstall (Keep Save Data)") {
                    if let t = uninstallTarget {
                        try? state.pluginManager.uninstall(id: t.manifest.id, deleteData: false)
                        state.refreshPlugins()
                    }
                }
                Button(zh ? "彻底卸载并清除存档" : "Uninstall & Delete Data", role: .destructive) {
                    if let t = uninstallTarget {
                        try? state.pluginManager.uninstall(id: t.manifest.id, deleteData: true)
                        state.refreshPlugins()
                    }
                }
                Button(zh ? "取消" : "Cancel", role: .cancel) {}
            }
        }
    }

    private func loadCatalog() async {
        loadingCatalog = true
        defer { loadingCatalog = false }
        catalog = (try? await PluginManager.fetchCatalog(proxy: state.currentAccount?.proxy, accountId: state.currentAccount?.id)) ?? []
    }

    private func installCatalogEntry(_ entry: PluginManager.CatalogEntry) async {
        installingId = entry.id
        defer { installingId = nil }
        do {
            _ = try await state.pluginManager.downloadAndInstall(entry: entry, proxy: state.currentAccount?.proxy, accountId: state.currentAccount?.id)
            state.refreshPlugins()
            state.showToast(Strings.t("插件安装成功", "Plugin installed", langPref: state.languagePref))
        } catch {
            state.showToast(error.localizedDescription)
        }
    }
}

/// Fullscreen sandboxed plugin WebView host wired to `PluginStorage`, `PluginVoiceHelper`, and live Muse fuel.
public struct PluginHostView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    public let plugin: PluginManager.InstalledPlugin

    @State private var fuelAccountId: Int64?
    @State private var showFuelPicker = false
    @State private var controller: PluginHostController?

    public init(plugin: PluginManager.InstalledPlugin) {
        self.plugin = plugin
    }

    public var body: some View {
        let zh = Strings.isZh(state.languagePref)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    controller?.cleanup()
                    state.activeFuelAccountId = nil
                    state.activePlugin = nil
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.title3).foregroundColor(.secondary)
                }
                Text(plugin.manifest.name).font(.headline).lineLimit(1)
                Spacer()
                Button {
                    showFuelPicker = true
                } label: {
                    Label(fuelAccountId.map { state.accountName($0) } ?? "Demo", systemImage: "flame.fill")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(state.palette.drawerBg)

            if let wv = controller?.webView {
                AccountWebViewContainer(webView: wv)
                    .ignoresSafeArea(edges: .bottom)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            LocalLoopbackServer.shared.registerPlugin(id: plugin.manifest.id, rootDir: plugin.installDir)
            let storage = state.pluginManager.storage(for: plugin.manifest.id)
            let ctrl = PluginHostController(plugin: plugin, storage: storage, appState: state, onClose: {
                state.activeFuelAccountId = nil
                state.activePlugin = nil
                dismiss()
            }, onPickFuel: {
                showFuelPicker = true
            })
            controller = ctrl
        }
        .onDisappear {
            controller?.cleanup()
        }
        .confirmationDialog(zh ? "选择插件 AI 燃料账号" : "Select Fuel Account", isPresented: $showFuelPicker) {
            Button("Demo Mode") {
                fuelAccountId = nil
                state.activeFuelAccountId = nil
                controller?.setFuelAccount(nil)
            }
            ForEach(state.accounts) { acct in
                Button(acct.name) {
                    fuelAccountId = acct.id
                    state.activeFuelAccountId = acct.id
                    controller?.setFuelAccount(acct)
                }
            }
            Button(zh ? "取消" : "Cancel", role: .cancel) {}
        }
    }
}

@MainActor
private final class PluginHostController: NSObject, WKScriptMessageHandler {
    let webView: WKWebView
    private let plugin: PluginManager.InstalledPlugin
    private let storage: PluginStorage
    private weak var appState: AppState?
    private var voiceHelper: PluginVoiceHelper?
    private var fuelAccountId: Int64?
    private var activeRequestId: String?
    private let onClose: () -> Void
    private let onPickFuel: () -> Void

    init(plugin: PluginManager.InstalledPlugin, storage: PluginStorage, appState: AppState, onClose: @escaping () -> Void, onPickFuel: @escaping () -> Void) {
        self.plugin = plugin
        self.storage = storage
        self.appState = appState
        self.onClose = onClose
        self.onPickFuel = onPickFuel

        let cfg = WKWebViewConfiguration()
        // Dedicated sandbox data store completely isolated from all muse.ai accounts.
        cfg.websiteDataStore = WKWebsiteDataStore(forIdentifier: Account.pluginSandboxDataStoreUUID)
        cfg.allowsInlineMediaPlayback = true
        let ucc = WKUserContentController()
        let vh = PluginVoiceHelper { [weak appState] channel, eventName, payload in
            _ = appState
            NotificationCenter.default.post(name: .pluginVoiceEvent, object: nil, userInfo: [
                "channel": channel, "event": eventName, "payload": payload
            ])
        }
        let ctxJSON = "{\"pluginId\":\(ScriptResources.jsonQuote(plugin.manifest.id)),\"fuelMode\":\"demo\",\"platform\":\"ios\"}"
        ucc.addUserScript(WKUserScript(
            source: WebViewBridgeShims.pluginHostNativeShimScript(
                contextJSON: ctxJSON,
                storageSnapshot: storage.snapshot(),
                voicesJSON: vh.listVoicesJSON(),
                ttsAvailable: vh.isTtsAvailable(),
                sttAvailable: vh.isSttAvailable(),
                fuelMode: "demo"
            ),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        ucc.addUserScript(WKUserScript(
            source: MuseFuelHelper.buildPluginHostShimScript(initialContextJSON: ctxJSON),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        cfg.userContentController = ucc

        let wv = WKWebView(frame: .zero, configuration: cfg)
        self.webView = wv
        self.voiceHelper = vh
        super.init()

        ucc.add(self, name: "MusePluginHost")
        appState.onFuelEvent = { [weak self] _, rawJson in
            self?.forwardFuelEvent(rawJson)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(handleVoiceNotification(_:)), name: .pluginVoiceEvent, object: nil)

        if let entryURL = LocalLoopbackServer.shared.pluginEntryURL(id: plugin.manifest.id, entry: plugin.manifest.entry) {
            wv.load(URLRequest(url: entryURL))
        }
    }

    func setFuelAccount(_ account: Account?) {
        fuelAccountId = account?.id
        if let account, let appState {
            let fuelWV = appState.webViewPool.webView(for: account)
            fuelWV.evaluateJavaScript(MuseFuelHelper.buildFuelBridgeScript(), completionHandler: nil)
        }
    }

    func cleanup() {
        NotificationCenter.default.removeObserver(self)
        voiceHelper?.releaseAll()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "MusePluginHost")
        webView.stopLoading()
    }

    @objc private func handleVoiceNotification(_ note: Notification) {
        guard let info = note.userInfo,
              let channel = info["channel"] as? String,
              let event = info["event"] as? String,
              let payload = info["payload"] as? [String: Any] else { return }
        var obj = payload
        obj["event"] = "\(channel):\(event)"
        if let data = try? JSONSerialization.data(withJSONObject: obj),
           let json = String(data: data, encoding: .utf8) {
            DispatchQueue.main.async {
                self.webView.evaluateJavaScript(MuseFuelHelper.buildDispatchToPluginScript(eventJSON: json), completionHandler: nil)
            }
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let dict = message.body as? [String: Any],
              let method = dict["method"] as? String else { return }
        let args = (dict["args"] as? [String: Any]) ?? [:]
        switch method {
        case "storageSet":
            storage.set((args["key"] as? String) ?? "", (args["value"] as? String) ?? "")
        case "storageRemove":
            storage.remove((args["key"] as? String) ?? "")
        case "storageClear":
            storage.clear()
        case "ttsSpeak":
            voiceHelper?.speak(utteranceId: (args["utteranceId"] as? String) ?? "", text: (args["text"] as? String) ?? "", optsJSON: args["optsJson"] as? String)
        case "ttsStop":
            voiceHelper?.stopTts()
        case "sttStart":
            voiceHelper?.startStt(langTag: args["langTag"] as? String)
        case "sttStop":
            voiceHelper?.stopStt()
        case "closePlugin":
            onClose()
        case "openFuelPicker":
            onPickFuel()
        case "sendTurnWithMarker":
            let reqId = (args["requestId"] as? String) ?? ""
            let prompt = (args["prompt"] as? String) ?? ""
            let newChat = (args["newChat"] as? Bool) ?? false
            let marker = (args["stopMarker"] as? String) ?? ""
            activeRequestId = reqId
            if let accId = fuelAccountId, let fuelWV = appState?.webViewPool.existingWebView(forAccountId: accId) {
                fuelWV.evaluateJavaScript(MuseFuelHelper.buildFuelBridgeScript(), completionHandler: nil)
                if newChat { fuelWV.evaluateJavaScript(MuseFuelHelper.buildFuelNewChatCall(), completionHandler: nil) }
                fuelWV.evaluateJavaScript(MuseFuelHelper.buildFuelSendCall(requestId: reqId, promptText: prompt, stopMarker: marker), completionHandler: nil)
            } else {
                let demo = "{\"event\":\"fuelDone\",\"requestId\":\(ScriptResources.jsonQuote(reqId)),\"text\":\"[Demo Mode] Please select a Muse account as fuel.\",\"fuelMode\":\"demo\"}"
                webView.evaluateJavaScript(MuseFuelHelper.buildDispatchToPluginScript(eventJSON: demo), completionHandler: nil)
            }
        case "cancelTurn":
            if let accId = fuelAccountId, let fuelWV = appState?.webViewPool.existingWebView(forAccountId: accId) {
                fuelWV.evaluateJavaScript(MuseFuelHelper.buildFuelStopScript(), completionHandler: nil)
            }
        default:
            break
        }
    }

    private func forwardFuelEvent(_ rawJson: String) {
        guard let data = rawJson.data(using: .utf8),
              let msg = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              (msg["requestId"] as? String) == activeRequestId else { return }
        let type = (msg["type"] as? String) ?? ""
        var out: [String: Any] = ["requestId": activeRequestId ?? ""]
        if type == "delta" {
            out["event"] = "fuelDelta"
            out["text"] = (msg["text"] as? String) ?? ""
        } else if type == "done" {
            activeRequestId = nil
            out["event"] = "fuelDone"
            out["text"] = (msg["text"] as? String) ?? ""
            out["fuelMode"] = "live"
        } else if type == "error" {
            activeRequestId = nil
            out["event"] = "fuelError"
            out["code"] = (msg["code"] as? String) ?? "FUEL_ERROR"
            out["message"] = (msg["message"] as? String) ?? ""
        } else {
            return
        }
        if let outData = try? JSONSerialization.data(withJSONObject: out),
           let outStr = String(data: outData, encoding: .utf8) {
            webView.evaluateJavaScript(MuseFuelHelper.buildDispatchToPluginScript(eventJSON: outStr), completionHandler: nil)
        }
    }
}

private extension Notification.Name {
    static let pluginVoiceEvent = Notification.Name("com.aabacada.muselauncher.pluginVoiceEvent")
}
