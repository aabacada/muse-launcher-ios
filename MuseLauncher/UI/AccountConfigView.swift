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
                }

                Section(
                    header: Text(zh ? "独立代理" : "Per-Account Proxy"),
                    footer: Text(zh
                        ? "留空跟随系统网络 / VPN。支持 http://、https://、socks5:// 及 user:pass@ 账密（加密存于 Keychain）。修改代理后需测活通过才允许保存。"
                        : "Leave blank to follow system/TUN network. Supports http://, https://, socks5:// with optional user:pass@ stored in Keychain. Non-empty proxy must pass health check before saving.")
                ) {
                    TextField("http://user:pass@host:port", text: $draft.proxy)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .onChange(of: draft.proxy) { _, _ in
                            testResult = nil
                        }

                    HStack(spacing: 12) {
                        Button {
                            Task { await probeLocalPorts() }
                        } label: {
                            HStack {
                                if isProbing { ProgressView().scaleEffect(0.75) }
                                Text(zh ? "探测本机端口" : "Probe Local Ports")
                            }
                        }
                        .disabled(isProbing || isTesting)

                        Spacer()

                        Button {
                            Task { await runProxyTest() }
                        } label: {
                            HStack {
                                if isTesting { ProgressView().scaleEffect(0.75) }
                                Text(zh ? "测活" : "Test Proxy")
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

        draft.proxy = trimmedProxy.isEmpty ? "" : ProxyHelper.normalize(trimmedProxy)
        draft.tags = tagsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        state.saveAccount(draft)
        dismiss()
    }
}
