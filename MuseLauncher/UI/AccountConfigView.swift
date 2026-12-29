import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// Account configuration sheet matching upstream `AccountConfigActivity`:
/// avatar (text/emoji + photo + SVG), name, tags, per-account proxy with local port probe
/// and mandatory 10s health check before saving, and iOS shortcut launcher guide.
public struct AccountConfigView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var draft: Account
    @State private var tagsText: String
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showSVGPicker = false
    @State private var showSubPicker = false
    @State private var showFingerprintSheet = false

    @State private var isProbing = false
    @State private var isTesting = false
    @State private var lastTestedProxy: String?
    @State private var testResult: ProxyHelper.HealthCheckResult?
    @State private var saveError: String?

    public init(account: Account) {
        _draft = State(initialValue: account)
        _tagsText = State(initialValue: account.tags.joined(separator: ", "))
    }

    public var body: some View {
        let zh = Strings.isZh(state.languagePref)
        NavigationStack {
            Form {
                Section(header: Text(zh ? "基础信息" : "Profile")) {
                    HStack(spacing: 14) {
                        AvatarBadgeView(account: draft, size: 56, palette: state.palette, showLoginDot: false)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                                    Text(zh ? "选图片" : "Photo")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.bordered)

                                Button(zh ? "选 SVG" : "SVG") {
                                    showSVGPicker = true
                                }
                                .buttonStyle(.bordered)
                                .font(.caption.weight(.semibold))

                                if draft.hasImage {
                                    Button(zh ? "清除" : "Clear", role: .destructive) {
                                        AvatarStore.shared.delete(for: draft.id)
                                        draft.hasImage = false
                                    }
                                    .font(.caption)
                                }
                            }
                            TextField(zh ? "文字头像 (1-2字符或Emoji)" : "Text avatar (1-2 chars/Emoji)", text: $draft.avatar)
                                .font(.subheadline)
                        }
                    }

                    TextField(zh ? "账号名称" : "Account Name", text: $draft.name)
                    TextField(zh ? "标签（逗号分隔）" : "Tags (comma-separated)", text: $tagsText)
                    if !state.accountGroups.isEmpty {
                        Picker(zh ? "所属分组" : "Group", selection: Binding(
                            get: { draft.groupId ?? "" },
                            set: { draft.groupId = $0.isEmpty ? nil : $0 }
                        )) {
                            Text(zh ? "不分组（独立显示）" : "None (Ungrouped)").tag("")
                            ForEach(state.accountGroups) { g in
                                Text(g.name).tag(g.id)
                            }
                        }
                    }
                }

                Section(
                    header: Text(zh ? "目标网址 / 站点" : "Target URL / Site"),
                    footer: Text(zh
                        ? "修改后保存将跳转到新网址，并保留该账号独立的 Cookie 与代理环境。"
                        : "Saving a new URL navigates this account to it while preserving isolated cookies and proxy.")
                ) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(MuseUrlHelper.SitePreset.presets) { preset in
                                let active = MuseUrlHelper.isSameSite(draft.homeURL, as: preset.url)
                                Button {
                                    draft.homeURL = preset.url
                                } label: {
                                    Text(preset.name)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .foregroundColor(active ? state.palette.accentText : state.palette.textPrimary)
                                        .background(Capsule().fill(active ? state.palette.blue : state.palette.fillTertiary))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))

                    TextField("https://muse.ai/", text: $draft.homeURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.footnote, design: .monospaced))

                    let isDefaultStartup = state.startupMode == AccountsStore.startupModeFixedAccount && state.startupAccountId == draft.id
                    Button {
                        if isDefaultStartup {
                            state.setStartupMode(AccountsStore.startupModeLastUsed)
                            state.showToast(zh ? "已取消固定启动默认" : "Cleared fixed startup default")
                        } else {
                            state.setStartupAccount(draft.id, switchModeToFixed: true)
                            state.showToast(zh ? "已设为启动默认账号" : "Set as startup default")
                        }
                    } label: {
                        Label(
                            isDefaultStartup
                                ? (zh ? "当前为启动默认账号（点击取消）" : "Startup default (tap to clear)")
                                : (zh ? "设为启动默认账号" : "Set as Startup Default"),
                            systemImage: isDefaultStartup ? "star.fill" : "star"
                        )
                        .font(.subheadline)
                    }
                }

                Section(
                    header: Text(zh ? "独立代理" : "Per-Account Proxy"),
                    footer: Text(zh
                        ? "留空跟随系统网络 / VPN。支持 http://、https://、socks5://，以及直贴 vless://、anytls://、trojan://、ss://、vmess://、hysteria2://、tuic:// 或 sing-box outbound JSON（{...}）。内置 sing-box 内核无需 VPN 权限，配置加密存于 Keychain，断线严格阻断防 IP 泄漏。修改后需测活通过才允许保存。"
                        : "Leave blank to follow system/TUN network. Supports http://, https://, socks5://, plus direct vless://, anytls://, trojan://, ss://, vmess://, hysteria2://, tuic:// or sing-box outbound JSON ({...}). In-process sing-box needs no VPN entitlement, encrypts secrets in Keychain, and fails closed to prevent IP leaks. Changed proxies must pass health check before saving.")
                ) {
                    TextField(
                        zh ? "代理地址 / 节点链接 / sing-box JSON" : "Proxy URL / Node URI / sing-box JSON",
                        text: $draft.proxy,
                        axis: .vertical
                    )
                    .lineLimit(1...4)
                    .font(.system(.footnote, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: draft.proxy) { _, _ in
                        testResult = nil
                    }

                    // Live node summary preview for tunnel URIs / raw JSON
                    let trimmedDraft = draft.proxy.trimmingCharacters(in: .whitespacesAndNewlines)
                    if ProxyNodeParser.isTunnelProxy(trimmedDraft) {
                        switch ProxyNodeParser.parse(trimmedDraft) {
                        case .success(let node):
                            HStack(spacing: 6) {
                                Image(systemName: "shield.lefthalf.filled")
                                    .foregroundColor(state.palette.blue)
                                Text(node.displaySummary)
                                    .font(.caption2.weight(.medium))
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                            }
                        case .failure(let err):
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundColor(.red)
                                Text(err.localizedDescription)
                                    .font(.caption2)
                                    .foregroundColor(.red)
                                    .lineLimit(2)
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        Button {
                            if let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !clip.isEmpty {
                                draft.proxy = clip
                                testResult = nil
                            }
                        } label: {
                            Label(zh ? "粘贴" : "Paste", systemImage: "doc.on.clipboard")
                                .font(.caption.weight(.semibold))
                        }
                        .disabled(isProbing || isTesting)

                        Button {
                            showSubPicker = true
                        } label: {
                            Label(zh ? "从订阅选" : "Sub", systemImage: "list.bullet.rectangle")
                                .font(.caption.weight(.semibold))
                        }
                        .disabled(isProbing || isTesting)

                        Button {
                            Task { await probeLocalPorts() }
                        } label: {
                            HStack(spacing: 4) {
                                if isProbing { ProgressView().scaleEffect(0.7) }
                                Text(zh ? "探测端口" : "Probe")
                                    .font(.caption.weight(.semibold))
                            }
                        }
                        .disabled(isProbing || isTesting)

                        if !trimmedDraft.isEmpty {
                            Button(role: .destructive) {
                                draft.proxy = ""
                                testResult = nil
                                lastTestedProxy = nil
                            } label: {
                                Text(zh ? "清空" : "Clear")
                                    .font(.caption)
                            }
                            .disabled(isProbing || isTesting)
                        }

                        Spacer()

                        Button {
                            Task { await runProxyTest() }
                        } label: {
                            HStack(spacing: 4) {
                                if isTesting { ProgressView().scaleEffect(0.7) }
                                Text(zh ? "测活" : "Test")
                                    .font(.caption.weight(.semibold))
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isProbing || isTesting)
                    }

                    if let res = testResult {
                        HStack(spacing: 8) {
                            Image(systemName: res.success ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundColor(res.success ? .green : .red)
                            Text(res.summary)
                                .font(.caption)
                                .foregroundColor(res.success ? .primary : .red)
                        }
                    }
                }

                Section(header: Text(zh ? "浏览器指纹伪装" : "Browser Fingerprint")) {
                    let fp = draft.fingerprint ?? .disabled
                    let risk = fp.evaluateRisk()
                    Button {
                        showFingerprintSheet = true
                    } label: {
                        HStack {
                            Label(zh ? "指纹与区域伪装" : "Fingerprint & Region", systemImage: "shield.lefthalf.filled")
                                .foregroundColor(state.palette.textPrimary)
                            Spacer()
                            Text(fp.enabled
                                 ? "\(fp.shortBadgeText(zh: zh)) · \(risk.totalScore)/100"
                                 : (zh ? "未开启（跟随设备）" : "Off (Real Device)"))
                                .font(.caption.weight(.medium))
                                .foregroundColor(fp.enabled ? state.palette.blue : .secondary)
                        }
                    }
                }

                Section(header: Text(zh ? "快捷启动（iOS 替代桌面快捷方式）" : "Quick Launch Shortcut")) {
                    let token = state.store.ensureShortcutToken(for: draft.id)
                    let schemeURL = "muselauncher://open?account=\(draft.id)&token=\(token)&fullscreen=1"
                    Button {
                        UIPasteboard.general.string = schemeURL
                        state.showToast(zh ? "已复制直达 URL Scheme" : "Copied launch URL Scheme")
                    } label: {
                        Label(zh ? "复制 URL Scheme（可用于快捷指令）" : "Copy URL Scheme (for Shortcuts)", systemImage: "doc.on.doc")
                    }

                    Button {
                        let png = draft.hasImage ? AvatarStore.shared.loadImage(for: draft.id)?.pngData() : nil
                        LocalLoopbackServer.shared.registerWebClip(accountId: draft.id, name: draft.name, launchURL: schemeURL, pngData: png)
                        if let u = LocalLoopbackServer.shared.webClipURL(accountId: draft.id) {
                            UIApplication.shared.open(u)
                        }
                    } label: {
                        Label(zh ? "在 Safari 打开添加到主屏幕向导" : "Open Safari Home Screen Guide", systemImage: "plus.app")
                    }
                }

                if let saveError {
                    Section {
                        Text(saveError).foregroundColor(.red).font(.caption)
                    }
                }
            }
            .appleFormSurface(palette: state.palette)
            .navigationTitle(zh ? "账号配置" : "Account Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(zh ? "取消" : "Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(zh ? "保存" : "Save") {
                        Task { await saveChanges() }
                    }
                    .disabled(isTesting || isProbing)
                }
            }
            .onChange(of: selectedPhoto) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let uiImg = UIImage(data: data),
                       AvatarStore.shared.saveSquareAvatar(uiImg, for: draft.id) {
                        draft.hasImage = true
                    }
                }
            }
            .sheet(isPresented: $showSubPicker) {
                SubscriptionPickerView(currentAccountId: draft.id) { node, preVerified in
                    draft.proxy = node.rawProxy
                    if let preVerified, preVerified.success {
                        testResult = preVerified
                        lastTestedProxy = node.rawProxy.trimmingCharacters(in: .whitespacesAndNewlines)
                    } else {
                        testResult = nil
                        lastTestedProxy = nil
                    }
                }
                .environmentObject(state)
                .appleSheetChrome(palette: state.palette)
            }
            .sheet(isPresented: $showFingerprintSheet) {
                FingerprintConfigView(account: draft, initial: draft.fingerprint) { updatedFP, openCheck in
                    draft.fingerprint = updatedFP
                    if openCheck {
                        state.saveAccountFingerprint(accountId: draft.id, fingerprint: updatedFP, openCheckPage: true)
                        dismiss()
                    }
                }
                .environmentObject(state)
                .appleSheetChrome(palette: state.palette)
            }
            .fileImporter(isPresented: $showSVGPicker, allowedContentTypes: [.svg]) { result in
                if case .success(let url) = result {
                    let accessing = url.startAccessingSecurityScopedResource()
                    defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) {
                        Task {
                            if let img = await AvatarStore.shared.rasterizeSVG(data: data),
                               AvatarStore.shared.saveSquareAvatar(img, for: draft.id) {
                                draft.hasImage = true
                            }
                        }
                    }
                }
            }
        }
    }

    private func probeLocalPorts() async {
        isProbing = true
        defer { isProbing = false }
        if let hit = await ProxyProbe.probeDefaultPorts() {
            draft.proxy = hit.proxyURL
            await runProxyTest()
        } else {
            testResult = ProxyHelper.HealthCheckResult(
                success: false, latencyMs: 0, protocolLabel: "LOCAL", exitIp: nil,
                errorMessage: Strings.t("未探测到本机可用代理端口 (7890-7899/6152/1082)", "No local proxy port detected", langPref: state.languagePref)
            )
        }
    }

    private func runProxyTest() async {
        isTesting = true
        defer { isTesting = false }
        let trimmed = draft.proxy.trimmingCharacters(in: .whitespacesAndNewlines)
        let res = await ProxyHelper.testProxy(trimmed)
        testResult = res
        if res.success {
            lastTestedProxy = trimmed
        }
    }

    private func saveChanges() async {
        saveError = nil
        guard let normalizedHomeURL = MuseUrlHelper.normalizeUserInputURL(draft.homeURL) else {
            saveError = Strings.t("目标网址无效，请输入有效网址（如 x.com 或 https://...）", "Invalid target URL", langPref: state.languagePref)
            return
        }
        let trimmedProxy = draft.proxy.trimmingCharacters(in: .whitespacesAndNewlines)
        // Enforce mandatory health check before saving any changed non-empty proxy.
        let originalProxy = state.store.findById(draft.id)?.proxy.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedProxy.isEmpty && trimmedProxy != originalProxy && lastTestedProxy != trimmedProxy {
            await runProxyTest()
            guard testResult?.success == true else {
                saveError = Strings.t("代理测活未通过，已阻止保存", "Proxy health check failed; save blocked", langPref: state.languagePref)
                return
            }
        }

        draft.homeURL = normalizedHomeURL
        draft.proxy = trimmedProxy.isEmpty ? "" : ProxyHelper.normalize(trimmedProxy)
        draft.tags = tagsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        state.saveAccount(draft)
        dismiss()
    }
}
