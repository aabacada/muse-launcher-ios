import SwiftUI
import UniformTypeIdentifiers

/// Unified Global Settings sheet matching upstream `dialog_global_settings.xml`.
public struct GlobalSettingsView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var autoApprove: Int = 0
    @State private var taskBoardEnabled = false
    @State private var bgKeepAlive = false
    @State private var includeCredsInBackup = false
    @State private var showExportSheet = false
    @State private var exportURL: URL?
    @State private var showImportPicker = false
    @State private var showFolderPicker = false
    @State private var pendingImportAccounts: [Account]?
    @State private var pendingImportSummary: AccountBackup.ImportSummary?
    @State private var showImportConfirm = false
    @State private var showSubscriptions = false
    @State private var checkingUpdate = false
    @State private var updatingHansDict = false
    @State private var hansVersionLabel = AntigravityHansHelper.currentVersionLabel()
    @State private var hansHasCache = AntigravityHansHelper.hasCachedUpdate()
    @State private var updatingGhDict = false
    @State private var ghDictVersionLabel = GitHubChineseHelper.currentVersionLabel()
    @State private var ghDictHasCache = GitHubChineseHelper.hasCachedUpdate()
    @State private var passwordSheetMode: AppPasswordConfigSheet.Mode?
    @State private var reconnectingProxy = false

    public init() {}

    public var body: some View {
        let zh = Strings.isZh(state.languagePref)
        NavigationStack {
            Form {
                Section(
                    header: Text(zh ? "启动行为" : "Startup"),
                    footer: Text(zh
                        ? "设为「启动空白界面」后，冷启动不会自动加载任何网页，手动点选账号后再加载。通过快捷指令或 URL Scheme 仍可直接进入目标账号。"
                        : "Blank screen mode skips loading any WebView on launch until you manually pick an account. Shortcuts and URL Schemes still open the targeted account directly.")
                ) {
                    Picker(zh ? "打开应用时" : "On Launch", selection: Binding(
                        get: { state.startupMode },
                        set: { state.setStartupMode($0) }
                    )) {
                        Text(zh ? "记住上次打开的账号" : "Last Used Account").tag(AccountsStore.startupModeLastUsed)
                        Text(zh ? "指定默认账号" : "Specific Account").tag(AccountsStore.startupModeFixedAccount)
                        Text(zh ? "启动空白界面（不自动加载）" : "Blank Screen (Manual)").tag(AccountsStore.startupModeBlank)
                    }

                    if state.startupMode == AccountsStore.startupModeFixedAccount {
                        Picker(zh ? "默认进入账号" : "Default Account", selection: Binding(
                            get: {
                                if state.accounts.contains(where: { $0.id == state.startupAccountId }) {
                                    return state.startupAccountId
                                }
                                return state.accounts.first?.id ?? 0
                            },
                            set: { state.setStartupAccount($0, switchModeToFixed: true) }
                        )) {
                            ForEach(state.accounts) { acct in
                                Text("\(acct.name) (\(acct.siteHost))").tag(acct.id)
                            }
                        }
                    }
                }

                Section(
                    header: Text(zh ? "安全与隐私" : "Security & Privacy"),
                    footer: Text(zh
                        ? "「禁止 WebRTC」默认开启，可防止网页通过 STUN/ICE 绕过代理泄露真实本地与公网 IP；如需网页音视频通话可临时关闭。应用密码仅保存加盐 SHA-256 哈希。"
                        : "Block WebRTC is ON by default to prevent IP leaks bypassing proxies (disable temporarily if web voice/video calls require it). Passcodes store salted SHA-256 hashes only.")
                ) {
                    Toggle(zh ? "禁止 WebRTC（防 IP 泄露）" : "Block WebRTC (Prevent IP Leak)", isOn: Binding(
                        get: { state.blockWebRTC },
                        set: { state.setBlockWebRTC($0) }
                    ))
                    .tint(state.palette.green)

                    HStack {
                        Text(zh ? "应用密码锁" : "App Passcode")
                        Spacer()
                        Text(state.appLockEnabled ? (zh ? "已开启" : "Enabled") : (zh ? "未开启" : "Off"))
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(state.appLockEnabled ? .green : .secondary)
                    }

                    if !state.appLockEnabled {
                        Button {
                            passwordSheetMode = .setup
                        } label: {
                            Label(zh ? "设置应用密码" : "Set App Passcode", systemImage: "lock.fill")
                        }
                    } else {
                        if !state.appLockHint.isEmpty {
                            HStack {
                                Text(zh ? "密码提示词" : "Hint")
                                Spacer()
                                Text(state.appLockHint)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Button {
                            passwordSheetMode = .change
                        } label: {
                            Label(zh ? "修改密码与提示词" : "Change Passcode & Hint", systemImage: "key.fill")
                        }
                        Button {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                state.lockAppIfEnabled()
                            }
                        } label: {
                            Label(zh ? "立即锁定应用" : "Lock App Now", systemImage: "lock.shield")
                        }
                        Button(role: .destructive) {
                            passwordSheetMode = .disable
                        } label: {
                            Label(zh ? "关闭应用密码" : "Disable Passcode", systemImage: "lock.open")
                        }
                    }
                }

                Section(
                    header: Text(zh ? "网页汉化与浏览增强" : "Web Translation & Gestures"),
                    footer: Text(zh
                        ? "地址栏右侧「⋮」菜单提供全站通用的复制网址与微软翻译（参考 OnlyTranslate）；Antigravity 汉化基于 yuexps/Antigravity-Hans；GitHub 完整汉化基于 setube/github-chinese（均避开代码与正文）。"
                        : "The address bar ⋮ menu provides universal Copy URL and Microsoft Page Translate (inspired by OnlyTranslate). Antigravity uses yuexps/Antigravity-Hans; GitHub uses setube/github-chinese.")
                ) {
                    Toggle(zh ? "微软网页翻译使用双语对照模式" : "Bilingual Mode for Web Translation", isOn: Binding(
                        get: { state.pageTranslateBilingual },
                        set: { state.setPageTranslateBilingual($0) }
                    ))
                    .tint(state.palette.green)

                    Toggle(zh ? "自动汉化 github.com（完整词库）" : "Translate github.com (Full)", isOn: Binding(
                        get: { state.githubHansEnabled },
                        set: { state.setGithubHansEnabled($0) }
                    ))
                    .tint(state.palette.green)

                    HStack {
                        Text(zh ? "GitHub 词库版本" : "GitHub Dictionary Version")
                        Spacer()
                        Text("\(ghDictVersionLabel)\(ghDictHasCache ? (zh ? " · 在线缓存" : " · cached") : (zh ? " · 内置" : " · bundled"))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Button {
                        Task {
                            updatingGhDict = true
                            _ = await state.updateGitHubChineseDictionary()
                            ghDictVersionLabel = GitHubChineseHelper.currentVersionLabel()
                            ghDictHasCache = GitHubChineseHelper.hasCachedUpdate()
                            updatingGhDict = false
                        }
                    } label: {
                        HStack {
                            Label(zh ? "在线更新 GitHub 词库 (GitHub)" : "Update GitHub Dictionary", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if updatingGhDict { ProgressView() }
                        }
                    }
                    .disabled(updatingGhDict)

                    if ghDictHasCache {
                        Button(zh ? "恢复内置 GitHub 词库" : "Reset GitHub Dictionary to Bundled", role: .destructive) {
                            state.resetGitHubChineseDictionary()
                            ghDictVersionLabel = GitHubChineseHelper.currentVersionLabel()
                            ghDictHasCache = GitHubChineseHelper.hasCachedUpdate()
                        }
                    }

                    Toggle(zh ? "x.com 屏幕中间右滑返回" : "X.com Mid-Screen Swipe Back", isOn: Binding(
                        get: { state.xSwipeBackEnabled },
                        set: { state.setXSwipeBackEnabled($0) }
                    ))
                    .tint(state.palette.green)

                    Toggle(zh ? "自动汉化 antigravity.google.com" : "Translate antigravity.google.com", isOn: Binding(
                        get: { state.antigravityHansEnabled },
                        set: { state.setAntigravityHansEnabled($0) }
                    ))
                    .tint(state.palette.green)

                    Toggle(zh ? "选项名保留英文" : "Keep Option Labels in English", isOn: Binding(
                        get: { state.antigravityKeepEnglishLabels },
                        set: { state.setAntigravityKeepEnglishLabels($0) }
                    ))
                    .tint(state.palette.green)
                    .disabled(!state.antigravityHansEnabled)

                    HStack {
                        Text(zh ? "当前词库版本" : "Dictionary Version")
                        Spacer()
                        Text("\(hansVersionLabel)\(hansHasCache ? (zh ? " · 在线缓存" : " · cached") : (zh ? " · 内置" : " · bundled"))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Button {
                        Task {
                            updatingHansDict = true
                            _ = await state.updateAntigravityHansDictionary()
                            hansVersionLabel = AntigravityHansHelper.currentVersionLabel()
                            hansHasCache = AntigravityHansHelper.hasCachedUpdate()
                            updatingHansDict = false
                        }
                    } label: {
                        HStack {
                            Label(zh ? "在线更新汉化词库 (GitHub)" : "Update Dictionary from GitHub", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if updatingHansDict { ProgressView() }
                        }
                    }
                    .disabled(updatingHansDict)

                    if hansHasCache {
                        Button(zh ? "恢复内置汉化词库" : "Reset to Bundled Dictionary", role: .destructive) {
                            state.resetAntigravityHansDictionary()
                            hansVersionLabel = AntigravityHansHelper.currentVersionLabel()
                            hansHasCache = AntigravityHansHelper.hasCachedUpdate()
                        }
                    }
                }

                Section(
                    header: Text(zh ? "外观与语言" : "Appearance & Language"),
                    footer: Text(state.uiStyle.summary(zh: zh))
                ) {
                    Picker(zh ? "外观主题" : "Theme", selection: Binding(
                        get: { state.themeMode },
                        set: { state.setThemeMode($0) }
                    )) {
                        Text(zh ? "跟随系统" : "System").tag("system")
                        Text(zh ? "日间模式" : "Light").tag("light")
                        Text(zh ? "夜间模式" : "Dark").tag("dark")
                    }

                    Picker(zh ? "界面风格" : "UI Style", selection: Binding(
                        get: { state.uiStyle },
                        set: { state.setUIStyle($0) }
                    )) {
                        ForEach(AppUIStyle.allCases) { style in
                            Text(style.displayName(zh: zh)).tag(style)
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(AppUIStyle.allCases) { style in
                                let preview = ThemePalette.palette(for: style, isDark: state.effectiveIsDark)
                                let selected = state.uiStyle == style
                                Button {
                                    withAnimation(preview.springAnimation(reduceMotion: reduceMotion)) {
                                        state.setUIStyle(style)
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        ZStack(alignment: .topLeading) {
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(preview.bg)
                                                .frame(width: 78, height: 48)
                                                .overlay(
                                                    HStack(spacing: 0) {
                                                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                                                            .fill(preview.railBg)
                                                            .frame(width: 14)
                                                            .overlay(alignment: .top) {
                                                                Circle()
                                                                    .fill(preview.blue)
                                                                    .frame(width: 6, height: 6)
                                                                    .padding(.top, 6)
                                                            }
                                                        VStack(alignment: .leading, spacing: 4) {
                                                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                                                .fill(preview.groupedBg)
                                                                .frame(height: 14)
                                                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                                                .fill(preview.rowActive)
                                                                .frame(width: 40, height: 8)
                                                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                                                .fill(preview.groupedBg)
                                                                .frame(height: 10)
                                                        }
                                                        .padding(5)
                                                    }
                                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                                )
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                        .strokeBorder(selected ? preview.blue : preview.line, lineWidth: selected ? 1.8 : 0.6)
                                                )
                                            if selected {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.system(size: 13))
                                                    .foregroundColor(preview.blue)
                                                    .background(Circle().fill(preview.groupedBg))
                                                    .offset(x: 62, y: -4)
                                            }
                                        }
                                        Text(style.shortName(zh: zh))
                                            .font(.system(size: 11, weight: selected ? .semibold : .regular))
                                            .foregroundColor(selected ? state.palette.blue : state.palette.textPrimary)
                                            .lineLimit(1)
                                    }
                                    .padding(.vertical, 4)
                                }
                                .buttonStyle(ApplePressButtonStyle())
                            }
                        }
                        .padding(.horizontal, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))

                    Picker(zh ? "界面语言" : "Language", selection: Binding(
                        get: { state.languagePref },
                        set: { state.setLanguage($0) }
                    )) {
                        Text(zh ? "跟随系统" : "System").tag(LocaleHelper.langSystem)
                        Text("简体中文").tag(LocaleHelper.langZh)
                        Text("English").tag(LocaleHelper.langEn)
                    }
                }

                Section(
                    header: Text(zh ? "自动化与任务面板" : "Automation & Task Board"),
                    footer: Text(zh
                        ? "L0 关闭 / L1 仅当前页 / L2 多账号同步 / L3 全后台保活。后台持续保活默认关闭，开启后在退后台期间使用静音音频通道尽量维持网页运行（会增加耗电）。"
                        : "L0 Off / L1 Active Tab / L2 Multi-Account / L3 Full Background. Background Keep-Alive is OFF by default and uses a silent audio session to keep tasks running in background (uses more battery).")
                ) {
                    Picker(zh ? "自动审批等级" : "Auto-Approve Level", selection: $autoApprove) {
                        Text("L0 · \(AutoApproveHelper.levelShortName(0, chinese: zh))").tag(0)
                        Text("L1 · \(AutoApproveHelper.levelShortName(1, chinese: zh))").tag(1)
                        Text("L2 · \(AutoApproveHelper.levelShortName(2, chinese: zh))").tag(2)
                        Text("L3 · \(AutoApproveHelper.levelShortName(3, chinese: zh))").tag(3)
                    }
                    .onChange(of: autoApprove) { _, val in
                        state.setAutoApproveLevel(val)
                    }

                    Toggle(zh ? "启用跨账号主任务面板" : "Enable Cross-Account Task Board", isOn: $taskBoardEnabled)
                        .tint(state.palette.green)
                        .onChange(of: taskBoardEnabled) { _, val in
                            state.setTaskBoardEnabled(val)
                        }

                    Toggle(zh ? "后台持续保活（可选）" : "Background Keep-Alive (Opt-in)", isOn: $bgKeepAlive)
                        .tint(state.palette.green)
                        .onChange(of: bgKeepAlive) { _, val in
                            state.setBackgroundKeepAlive(val)
                        }
                }

                Section(header: Text(zh ? "代理与订阅" : "Proxy & Subscriptions")) {
                    Button {
                        showSubscriptions = true
                    } label: {
                        HStack {
                            Label(zh ? "代理订阅管理与测活筛选" : "Manage Subscriptions", systemImage: "list.bullet.rectangle")
                            Spacer()
                            Text("\(state.subscriptionList.count)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    Button {
                        Task {
                            reconnectingProxy = true
                            await state.reactivateProxyIfNeeded(force: true, reason: "manual")
                            reconnectingProxy = false
                        }
                    } label: {
                        HStack {
                            Label(zh ? "重新激活内置代理" : "Reconnect Embedded Proxy", systemImage: "arrow.clockwise.circle")
                            Spacer()
                            if reconnectingProxy { ProgressView() }
                        }
                    }
                    .disabled(reconnectingProxy)
                }

                Section(header: Text(zh ? "下载目录" : "Download Folder")) {
                    HStack {
                        Text(zh ? "当前非相册文件保存位置" : "Document download folder")
                        Spacer()
                        Text(state.store.downloadFolderName ?? "Files / Muse")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Button(zh ? "选择自定义目录" : "Choose Custom Folder") {
                        showFolderPicker = true
                    }
                    if state.store.downloadFolderBookmarkBase64 != nil {
                        Button(zh ? "恢复默认目录" : "Reset to Default", role: .destructive) {
                            state.store.downloadFolderBookmarkBase64 = nil
                            state.store.downloadFolderName = nil
                        }
                    }
                }

                Section(
                    header: Text(zh ? "账号备份与恢复" : "Backup & Restore"),
                    footer: Text(zh
                        ? "默认导出不包含代理账密。导入按 ID 原地更新，避免重复建号。"
                        : "Exports exclude proxy credentials by default. Imports upsert idempotently by account ID.")
                ) {
                    Toggle(zh ? "导出时包含代理账密（敏感）" : "Include proxy credentials on export", isOn: $includeCredsInBackup)
                        .tint(state.palette.green)
                    Button {
                        exportBackup()
                    } label: {
                        Label(zh ? "导出账号 JSON 备份" : "Export Accounts JSON", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        showImportPicker = true
                    } label: {
                        Label(zh ? "导入账号 JSON 备份" : "Import Accounts JSON", systemImage: "square.and.arrow.down")
                    }
                }

                Section(header: Text(zh ? "关于与更新" : "About & Updates")) {
                    HStack {
                        Text(zh ? "当前版本" : "Version")
                        Spacer()
                        Text("v\(AppUpdateHelper.currentAppVersion())").foregroundColor(.secondary)
                    }
                    Button {
                        Task {
                            checkingUpdate = true
                            await state.checkForUpdates(manual: true)
                            checkingUpdate = false
                        }
                    } label: {
                        HStack {
                            Text(zh ? "检查更新 (GitHub Releases)" : "Check for Updates")
                            Spacer()
                            if checkingUpdate { ProgressView() }
                        }
                    }
                    .disabled(checkingUpdate)
                }
            }
            .appleFormSurface(palette: state.palette)
            .navigationTitle(zh ? "全局设置" : "Global Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(zh ? "完成" : "Done") { dismiss() }
                }
            }
            .onAppear {
                autoApprove = state.store.autoApproveLevel
                taskBoardEnabled = state.store.taskBoardEnabled
                bgKeepAlive = state.store.backgroundKeepAliveEnabled
                hansVersionLabel = AntigravityHansHelper.currentVersionLabel()
                hansHasCache = AntigravityHansHelper.hasCachedUpdate()
                ghDictVersionLabel = GitHubChineseHelper.currentVersionLabel()
                ghDictHasCache = GitHubChineseHelper.hasCachedUpdate()
            }
            .sheet(isPresented: $showSubscriptions) {
                SubscriptionPickerView()
                    .environmentObject(state)
                    .appleSheetChrome(palette: state.palette)
            }
            .sheet(item: $passwordSheetMode) { mode in
                AppPasswordConfigSheet(mode: mode)
                    .environmentObject(state)
                    .appleSheetChrome(palette: state.palette)
            }
            .sheet(isPresented: $showExportSheet) {
                if let exportURL {
                    ActivityShareSheet(items: [exportURL])
                }
            }
            .fileImporter(isPresented: $showImportPicker, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result {
                    let acc = url.startAccessingSecurityScopedResource()
                    defer { if acc { url.stopAccessingSecurityScopedResource() } }
                    if let raw = try? String(contentsOf: url, encoding: .utf8),
                       let list = AccountBackup.parseImport(raw) {
                        pendingImportAccounts = list
                        pendingImportSummary = AccountBackup.summarize(existing: state.accounts, imported: list)
                        showImportConfirm = true
                    } else {
                        state.showToast(zh ? "备份文件无效或已损坏" : "Invalid backup JSON")
                    }
                }
            }
            .fileImporter(isPresented: $showFolderPicker, allowedContentTypes: [.folder]) { result in
                if case .success(let url) = result {
                    let acc = url.startAccessingSecurityScopedResource()
                    defer { if acc { url.stopAccessingSecurityScopedResource() } }
                    if let bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                        state.store.downloadFolderBookmarkBase64 = bookmark.base64EncodedString()
                        state.store.downloadFolderName = url.lastPathComponent
                    }
                }
            }
            .alert(isPresented: $showImportConfirm) {
                let s = pendingImportSummary
                return Alert(
                    title: Text(zh ? "确认导入账号备份" : "Confirm Import"),
                    message: Text(zh
                        ? "共 \(s?.total ?? 0) 个账号（更新 \(s?.update ?? 0) 个，新增 \(s?.add ?? 0) 个）。"
                        : "Total \(s?.total ?? 0) accounts (update \(s?.update ?? 0), add \(s?.add ?? 0))."),
                    primaryButton: .default(Text(zh ? "导入" : "Import")) {
                        if let list = pendingImportAccounts {
                            state.store.importAccounts(list)
                            state.accounts = state.store.accounts
                            EmbeddedProxyRuntime.shared.sync(accounts: state.accounts)
                            state.showToast(zh ? "备份导入成功" : "Backup imported")
                        }
                    },
                    secondaryButton: .cancel(Text(zh ? "取消" : "Cancel"))
                )
            }
        }
    }

    private func exportBackup() {
        guard let json = AccountBackup.exportJson(state.accounts, includeCredentials: includeCredsInBackup) else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("muse_accounts_backup.json")
        try? Data(json.utf8).write(to: url, options: .atomic)
        exportURL = url
        showExportSheet = true
    }
}

public struct ActivityShareSheet: UIViewControllerRepresentable {
    public let items: [Any]
    public func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    public func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
