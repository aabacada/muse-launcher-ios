import SwiftUI
import UniformTypeIdentifiers

/// Full App Data Backup/Restore & WebDAV Cloud Sync sheet matching the approved prototype.
public struct BackupSyncView: View {
    private enum BackupSheetRoute: Identifiable {
        case shareZip(URL)
        case restorePreview(FullBackupInspectResult)

        var id: String {
            switch self {
            case .shareZip(let u): return "share_\(u.lastPathComponent)"
            case .restorePreview(let r): return "restore_\(r.id.uuidString)"
            }
        }
    }

    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var includeCreds = true
    @State private var includeCookies = false
    @State private var enableEncryption = false
    @State private var exportPassword = ""

    @State private var isExporting = false
    @State private var isImporting = false
    @State private var showFileImporter = false
    @State private var activeSheet: BackupSheetRoute?
    @State private var statusBanner: (isError: Bool, message: String)?

    @State private var davConfig = WebDAVConfig()
    @State private var isTestingDav = false
    @State private var davTestResult: WebDAVTestResult?
    @State private var isBackingUpDav = false
    @State private var isLoadingHistory = false
    @State private var remoteFiles: [WebDAVRemoteFile] = []
    @State private var downloadingRemoteId: String?

    public init() {}

    public var body: some View {
        let zh = Strings.isZh(state.languagePref)
        let p = state.palette
        NavigationStack {
            Form {
                if let banner = statusBanner {
                    Section {
                        HStack(spacing: 8) {
                            Image(systemName: banner.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .foregroundColor(banner.isError ? .red : p.green)
                            Text(banner.message)
                                .font(.caption)
                                .foregroundColor(banner.isError ? .red : p.textPrimary)
                        }
                    }
                }

                localBackupSection(zh: zh, palette: p)
                webdavConfigSection(zh: zh, palette: p)
                webdavAutoAndHistorySection(zh: zh, palette: p)
            }
            .appleFormSurface(palette: p)
            .navigationTitle(zh ? "数据备份与同步" : "Backup & Sync")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(zh ? "完成" : "Done") {
                        persistDavConfig()
                        dismiss()
                    }
                }
            }
            .onAppear {
                let loaded = state.webdavStore.load()
                davConfig = loaded
                includeCreds = loaded.includeProxyCredentials
                includeCookies = loaded.includeCookies
                enableEncryption = !loaded.backupPassword.isEmpty
                exportPassword = loaded.backupPassword
                if loaded.isConfigured && !loaded.username.isEmpty {
                    Task { await refreshRemoteHistory(silent: true) }
                }
            }
            .sheet(item: $activeSheet) { route in
                switch route {
                case .shareZip(let url):
                    ActivityShareSheet(items: [url])
                case .restorePreview(let info):
                    RestorePreviewSheet(inspectResult: info) {
                        statusBanner = (false, zh ? "数据已恢复完成" : "Backup restored")
                    }
                    .environmentObject(state)
                    .appleSheetChrome(palette: p)
                }
            }
            .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.zip, .json]) { result in
                handlePickedImportFile(result, zh: zh)
            }
        }
    }

    // MARK: - Section 1: Local Full Export / Import

    @ViewBuilder
    private func localBackupSection(zh: Bool, palette p: ThemePalette) -> some View {
        let avatarCount = state.accounts.filter(\.hasImage).count
        let spaceCount = state.sharedSpaces.listWorkspaces().count
        let poolCount = state.pools.count
        let workflowCount = state.workflows.listWorkflows().count
        let pluginCount = state.installedPlugins.count

        Section(
            header: Text(zh ? "本地全量导出 / 导入备份" : "Local Full Backup"),
            footer: Text(zh
                ? "导出的 .zip 备份包可在另一台安装「网页多开」的 iPhone 上直接导入恢复。"
                : "Exported .zip archives can be imported directly on another iPhone.")
        ) {
            VStack(alignment: .leading, spacing: 8) {
                Text(zh ? "包含全部应用数据：" : "Included app data:")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(p.textMuted)
                backupInventoryGrid(
                    items: [
                        zh ? "账号与分组 \(state.accounts.count)/\(state.accountGroups.count)" : "Accounts \(state.accounts.count)",
                        zh ? "头像 \(avatarCount)" : "Avatars \(avatarCount)",
                        zh ? "全局设置" : "Settings",
                        zh ? "代理订阅 \(state.subscriptionList.count)" : "Subs \(state.subscriptionList.count)",
                        zh ? "书签 \(state.bookmarks.count)" : "Bookmarks \(state.bookmarks.count)",
                        zh ? "共享/池/流/插件 \(spaceCount + poolCount + workflowCount + pluginCount)" : "Engines \(spaceCount + poolCount + workflowCount + pluginCount)"
                    ],
                    palette: p
                )
            }
            .padding(.vertical, 2)

            Toggle(zh ? "包含代理账密" : "Include proxy credentials", isOn: $includeCreds)
                .tint(p.green)
                .onChange(of: includeCreds) { _, _ in persistDavConfig() }

            VStack(alignment: .leading, spacing: 6) {
                Toggle(zh ? "包含网页登录 Cookie" : "Include web login cookies", isOn: $includeCookies)
                    .tint(p.green)
                    .onChange(of: includeCookies) { _, _ in persistDavConfig() }
                if includeCookies {
                    Text(zh ? "安全提示：Cookie 属于敏感登录凭证，强烈建议同时开启下方备份密码加密。" : "Warning: Cookies are sensitive session credentials. Enable encryption below.")
                        .font(.caption2)
                        .foregroundColor(.orange)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle(zh ? "设置备份密码（AES-256 加密）" : "Encrypt backup (AES-256)", isOn: $enableEncryption)
                    .tint(p.green)
                    .onChange(of: enableEncryption) { _, on in
                        if !on { exportPassword = "" }
                        persistDavConfig()
                    }
                if enableEncryption {
                    SecureField(zh ? "输入备份加密密码" : "Backup password", text: $exportPassword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: exportPassword) { _, _ in persistDavConfig() }
                }
            }

            Button {
                Task { await runLocalExport(zh: zh) }
            } label: {
                HStack {
                    Label(zh ? "导出全量备份 (.zip)" : "Export Full Backup (.zip)", systemImage: "square.and.arrow.up.fill")
                        .fontWeight(.semibold)
                    Spacer()
                    if isExporting { ProgressView() }
                }
            }
            .disabled(isExporting || isImporting)

            Button {
                showFileImporter = true
            } label: {
                HStack {
                    Label(zh ? "从本地文件导入恢复 (.zip / .json)" : "Import Backup (.zip / .json)", systemImage: "square.and.arrow.down")
                    Spacer()
                    if isImporting { ProgressView() }
                }
            }
            .disabled(isExporting || isImporting)
        }
    }

    @ViewBuilder
    private func backupInventoryGrid(items: [String], palette p: ThemePalette) -> some View {
        let cols = [GridItem(.adaptive(minimum: 112), spacing: 6)]
        LazyVGrid(columns: cols, alignment: .leading, spacing: 6) {
            ForEach(items, id: \.self) { label in
                Text(label)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(p.textPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(p.fillTertiary))
            }
        }
    }

    // MARK: - Section 2: WebDAV Server Config

    @ViewBuilder
    private func webdavConfigSection(zh: Bool, palette p: ThemePalette) -> some View {
        Section(header: Text(zh ? "WebDAV 云端备份与恢复" : "WebDAV Cloud Sync")) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(WebDAVPreset.allCases) { preset in
                        let selected = davConfig.serverURL.lowercased().hasPrefix(preset.defaultServerURL.lowercased())
                        Button {
                            davConfig.serverURL = preset.defaultServerURL
                            if davConfig.remoteDirectory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                davConfig.remoteDirectory = preset.defaultRemoteDir
                            }
                            davTestResult = nil
                            persistDavConfig()
                        } label: {
                            Text(preset.title)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .foregroundColor(selected ? p.accentText : p.textPrimary)
                                .background(Capsule().fill(selected ? p.blue : p.fillTertiary))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))

            TextField(zh ? "服务器地址" : "Server URL", text: $davConfig.serverURL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(.footnote, design: .monospaced))
                .onChange(of: davConfig.serverURL) { _, _ in davTestResult = nil }

            TextField(zh ? "用户名 / 邮箱" : "Username", text: $davConfig.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            SecureField(zh ? "应用密码 / 访问令牌" : "App Password", text: $davConfig.password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            TextField(zh ? "远端目录（例如 /MuseLauncherBackup/）" : "Remote Directory", text: $davConfig.remoteDirectory)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(.footnote, design: .monospaced))

            Button {
                Task { await testDavConnection() }
            } label: {
                HStack {
                    Label(zh ? "测试连接" : "Test Connection", systemImage: "network")
                    Spacer()
                    if isTestingDav {
                        ProgressView()
                    } else if let res = davTestResult {
                        Text(res.message)
                            .font(.caption2)
                            .foregroundColor(res.success ? p.green : .red)
                            .lineLimit(1)
                    }
                }
            }
            .disabled(isTestingDav)
        }
    }

    // MARK: - Section 3: Auto-Backup & Remote History

    @ViewBuilder
    private func webdavAutoAndHistorySection(zh: Bool, palette p: ThemePalette) -> some View {
        Section(header: Text(zh ? "自动备份与云端历史" : "Auto-Backup & History")) {
            Toggle(zh ? "自动备份到 WebDAV" : "Auto-backup to WebDAV", isOn: $davConfig.autoBackupEnabled)
                .tint(p.green)
                .onChange(of: davConfig.autoBackupEnabled) { _, _ in persistDavConfig() }

            if davConfig.autoBackupEnabled {
                Picker(zh ? "备份频率" : "Frequency", selection: $davConfig.autoFrequency) {
                    ForEach(WebDAVAutoFrequency.allCases) { f in
                        Text(f.label(zh: zh)).tag(f)
                    }
                }
                .onChange(of: davConfig.autoFrequency) { _, _ in persistDavConfig() }

                Picker(zh ? "保留份数" : "Keep Latest", selection: $davConfig.retentionCount) {
                    ForEach([3, 5, 10, 20], id: \.self) { n in
                        Text(zh ? "最近 \(n) 份" : "Latest \(n)").tag(n)
                    }
                }
                .onChange(of: davConfig.retentionCount) { _, _ in persistDavConfig() }
            }

            Button {
                Task { await backupToWebDavNow(zh: zh) }
            } label: {
                HStack {
                    Label(zh ? "立即备份到 WebDAV" : "Backup to WebDAV Now", systemImage: "icloud.and.arrow.up")
                        .fontWeight(.semibold)
                    Spacer()
                    if isBackingUpDav { ProgressView() }
                }
            }
            .disabled(isBackingUpDav)

            Button {
                Task { await refreshRemoteHistory(silent: false) }
            } label: {
                HStack {
                    Label(zh ? "刷新云端备份列表" : "Refresh Cloud Backups", systemImage: "arrow.clockwise")
                    Spacer()
                    if isLoadingHistory { ProgressView() }
                }
            }
            .disabled(isLoadingHistory)

            if remoteFiles.isEmpty {
                Text(zh ? "暂无云端备份记录（配置好 WebDAV 后点击刷新或立即备份）" : "No cloud backups found.")
                    .font(.caption)
                    .foregroundColor(p.textMuted)
            } else {
                ForEach(remoteFiles) { file in
                    remoteFileRow(file: file, zh: zh, palette: p)
                }
            }
        }
    }

    @ViewBuilder
    private func remoteFileRow(file: WebDAVRemoteFile, zh: Bool, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(file.name)
                .font(.system(.caption, design: .monospaced).weight(.semibold))
                .lineLimit(1)
            HStack(spacing: 8) {
                Text(MediaDownloadManager.formatByteCount(file.sizeBytes))
                    .font(.caption2)
                    .foregroundColor(p.textMuted)
                if let date = file.modifiedAt {
                    Text(Self.formatDate(date))
                        .font(.caption2)
                        .foregroundColor(p.textMuted)
                }
                Spacer()
                if downloadingRemoteId == file.id {
                    ProgressView().scaleEffect(0.7)
                } else {
                    Button(zh ? "恢复" : "Restore") {
                        Task { await downloadAndPreviewRemote(file, zh: zh) }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(p.blue)
                    .buttonStyle(.borderless)
                }
                Button(zh ? "删除" : "Delete", role: .destructive) {
                    Task { await deleteRemote(file, zh: zh) }
                }
                .font(.caption)
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: - Actions

    private func persistDavConfig() {
        davConfig.includeProxyCredentials = includeCreds
        davConfig.includeCookies = includeCookies
        davConfig.backupPassword = enableEncryption ? exportPassword.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        state.webdavStore.save(davConfig)
    }

    private func currentOptions() -> FullBackupOptions {
        FullBackupOptions(
            includeProxyCredentials: includeCreds,
            includeCookies: includeCookies,
            password: enableEncryption ? exportPassword : nil
        )
    }

    private func runLocalExport(zh: Bool) async {
        if enableEncryption && exportPassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            statusBanner = (true, zh ? "请先输入备份加密密码，或关闭 AES-256 加密开关" : "Enter a backup password first")
            return
        }
        persistDavConfig()
        isExporting = true
        defer { isExporting = false }
        do {
            let zipURL = try await state.createFullBackupArchive(options: currentOptions())
            activeSheet = .shareZip(zipURL)
            statusBanner = (false, zh ? "已生成备份包：\(zipURL.lastPathComponent)" : "Created \(zipURL.lastPathComponent)")
        } catch {
            statusBanner = (true, error.localizedDescription)
        }
    }

    private func handlePickedImportFile(_ result: Result<URL, Error>, zh: Bool) {
        guard case .success(let pickedURL) = result else { return }
        let accessing = pickedURL.startAccessingSecurityScopedResource()
        defer { if accessing { pickedURL.stopAccessingSecurityScopedResource() } }

        let ext = pickedURL.pathExtension.lowercased()
        if ext == "json" {
            if let raw = try? String(contentsOf: pickedURL, encoding: .utf8),
               let list = AccountBackup.parseImport(raw) {
                state.store.importAccounts(list)
                state.accounts = state.store.accounts
                EmbeddedProxyRuntime.shared.sync(accounts: state.accounts)
                statusBanner = (false, zh ? "已从 JSON 导入 \(list.count) 个账号" : "Imported \(list.count) accounts")
            } else {
                statusBanner = (true, zh ? "JSON 备份文件无效" : "Invalid JSON backup")
            }
            return
        }

        let tempCopy = FileManager.default.temporaryDirectory.appendingPathComponent("imp_\(UUID().uuidString.prefix(6))_\(pickedURL.lastPathComponent)")
        do {
            try? FileManager.default.removeItem(at: tempCopy)
            try FileManager.default.copyItem(at: pickedURL, to: tempCopy)
            let info = try FullBackupManager.inspectBackup(at: tempCopy, deleteFileOnDismiss: true)
            activeSheet = .restorePreview(info)
        } catch {
            try? FileManager.default.removeItem(at: tempCopy)
            statusBanner = (true, error.localizedDescription)
        }
    }

    private func testDavConnection() async {
        persistDavConfig()
        isTestingDav = true
        defer { isTestingDav = false }
        let res = await WebDAVClient.testConnection(config: davConfig)
        davTestResult = res
        if res.success {
            await refreshRemoteHistory(silent: true)
        }
    }

    private func backupToWebDavNow(zh: Bool) async {
        if enableEncryption && exportPassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            statusBanner = (true, zh ? "请先输入备份加密密码，或关闭 AES-256 加密开关" : "Enter a backup password first")
            return
        }
        persistDavConfig()
        isBackingUpDav = true
        defer { isBackingUpDav = false }
        do {
            let zipURL = try await state.createFullBackupArchive(options: currentOptions())
            defer { try? FileManager.default.removeItem(at: zipURL) }
            try await WebDAVClient.uploadBackup(localFileURL: zipURL, fileName: zipURL.lastPathComponent, config: davConfig)
            if davConfig.autoBackupEnabled {
                await WebDAVClient.pruneOldBackups(config: davConfig)
            }
            davConfig.lastBackupTimestamp = Date().timeIntervalSince1970
            state.webdavStore.save(davConfig)
            statusBanner = (false, zh ? "已上传备份至 WebDAV：\(zipURL.lastPathComponent)" : "Uploaded \(zipURL.lastPathComponent)")
            await refreshRemoteHistory(silent: true)
        } catch {
            statusBanner = (true, error.localizedDescription)
        }
    }

    private func refreshRemoteHistory(silent: Bool) async {
        persistDavConfig()
        isLoadingHistory = true
        defer { isLoadingHistory = false }
        do {
            remoteFiles = try await WebDAVClient.listBackups(config: davConfig)
        } catch {
            if !silent {
                statusBanner = (true, error.localizedDescription)
            }
        }
    }

    private func downloadAndPreviewRemote(_ file: WebDAVRemoteFile, zh: Bool) async {
        persistDavConfig()
        downloadingRemoteId = file.id
        defer { downloadingRemoteId = nil }
        do {
            let localURL = try await WebDAVClient.downloadBackup(remoteFile: file, config: davConfig)
            let info = try FullBackupManager.inspectBackup(at: localURL, deleteFileOnDismiss: true)
            activeSheet = .restorePreview(info)
        } catch {
            statusBanner = (true, error.localizedDescription)
        }
    }

    private func deleteRemote(_ file: WebDAVRemoteFile, zh: Bool) async {
        persistDavConfig()
        do {
            try await WebDAVClient.deleteBackup(remoteFile: file, config: davConfig)
            remoteFiles.removeAll { $0.id == file.id }
            statusBanner = (false, zh ? "已删除云端备份：\(file.name)" : "Deleted \(file.name)")
        } catch {
            statusBanner = (true, error.localizedDescription)
        }
    }

    static func formatDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: date)
    }
}

/// Interactive Restore Preview modal showing backup manifest, optional password prompt,
/// and Overwrite / Merge strategy chooser.
public struct RestorePreviewSheet: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    public let inspectResult: FullBackupInspectResult
    public var onRestored: () -> Void

    @State private var password = ""
    @State private var strategy: RestoreStrategy = .overwrite
    @State private var isRestoring = false
    @State private var errorMessage: String?

    public var body: some View {
        let zh = Strings.isZh(state.languagePref)
        let p = state.palette
        let m = inspectResult.manifest

        NavigationStack {
            Form {
                Section(header: Text(zh ? "备份清单" : "Backup Manifest")) {
                    Text(inspectResult.fileName)
                        .font(.system(.footnote, design: .monospaced).weight(.semibold))
                    Text("\(m.deviceName) · v\(m.appVersion) · \(MediaDownloadManager.formatByteCount(inspectResult.fileSizeBytes))")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(BackupSyncView.formatDate(Date(timeIntervalSince1970: Double(m.createdAtMs) / 1000.0)))
                        .font(.caption)
                        .foregroundColor(.secondary)

                    HStack(spacing: 8) {
                        badge(
                            m.encrypted ? (zh ? "AES-256 已加密" : "Encrypted") : (zh ? "未加密" : "Plain"),
                            color: m.encrypted ? p.green : p.textMuted,
                            bg: p.fillTertiary
                        )
                        badge(
                            m.includesCookies ? (zh ? "含登录 Cookie" : "Cookies") : (zh ? "不含 Cookie" : "No Cookies"),
                            color: m.includesCookies ? .orange : p.textMuted,
                            bg: p.fillTertiary
                        )
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(zh ? "账号 / 分组：\(m.accountCount) / \(m.groupCount) · 头像：\(m.avatarCount)" : "Accounts/Groups: \(m.accountCount)/\(m.groupCount) · Avatars: \(m.avatarCount)")
                        Text(zh ? "代理订阅：\(m.subscriptionCount) · 全局书签：\(m.bookmarkCount)" : "Subs: \(m.subscriptionCount) · Bookmarks: \(m.bookmarkCount)")
                        Text(zh ? "共享区：\(m.sharedSpaceCount) · 融合池：\(m.mergedPoolCount) · 工作流：\(m.workflowCount) · 插件：\(m.pluginCount)" : "Spaces: \(m.sharedSpaceCount) · Pools: \(m.mergedPoolCount) · Flows: \(m.workflowCount) · Plugins: \(m.pluginCount)")
                    }
                    .font(.caption)
                    .foregroundColor(p.textMuted)
                }

                if m.encrypted {
                    Section(header: Text(zh ? "输入解密密码" : "Decryption Password")) {
                        SecureField(zh ? "备份密码" : "Backup password", text: $password)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }

                Section(header: Text(zh ? "恢复策略" : "Restore Strategy")) {
                    Picker(zh ? "策略" : "Strategy", selection: $strategy) {
                        Text(zh ? "覆盖恢复（换机推荐）" : "Overwrite (New Device)").tag(RestoreStrategy.overwrite)
                        Text(zh ? "智能合并（保留现有并增量更新）" : "Smart Merge").tag(RestoreStrategy.merge)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }

                Section {
                    Button {
                        Task { await performRestore(zh: zh) }
                    } label: {
                        HStack {
                            Spacer()
                            if isRestoring {
                                ProgressView().padding(.trailing, 6)
                            }
                            Text(zh ? "确认恢复数据" : "Confirm Restore")
                                .fontWeight(.semibold)
                            Spacer()
                        }
                    }
                    .disabled(isRestoring)
                }
            }
            .appleFormSurface(palette: p)
            .navigationTitle(zh ? "备份清单预览" : "Restore Preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(zh ? "取消" : "Cancel") { dismiss() }
                }
            }
            .onDisappear {
                if inspectResult.deleteFileOnDismiss {
                    try? FileManager.default.removeItem(at: inspectResult.fileURL)
                }
            }
        }
    }

    @ViewBuilder
    private func badge(_ text: String, color: Color, bg: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(bg))
    }

    private func performRestore(zh: Bool) async {
        errorMessage = nil
        if inspectResult.manifest.encrypted && password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errorMessage = zh ? "请输入解密密码" : "Please enter decryption password"
            return
        }
        isRestoring = true
        defer { isRestoring = false }
        do {
            let (summary, cookies) = try FullBackupManager.restoreFullBackup(
                from: inspectResult.fileURL,
                password: inspectResult.manifest.encrypted ? password : nil,
                strategy: strategy,
                accountsStore: state.store,
                bookmarksStore: state.bookmarksStore,
                subscriptionStore: state.subscriptions,
                avatarStore: AvatarStore.shared
            )
            await state.reloadAllStateAfterRestore(restoredCookies: cookies)
            state.showToast(zh
                ? "恢复成功：\(summary.accountsCount) 账号 / \(summary.bookmarksCount) 书签"
                : "Restored \(summary.accountsCount) accounts")
            onRestored()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
