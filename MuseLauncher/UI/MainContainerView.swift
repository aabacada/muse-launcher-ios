import SwiftUI

/// High-fidelity main container matching upstream Android layout:
/// collapsible left avatar rail + slide-out drawer + full-height WKWebView +
/// merged pool top bar + floating "Back to Muse" button + download banner.
public struct MainContainerView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fabOffset: CGSize = .zero
    @GestureState private var fabDrag: CGSize = .zero
    @State private var addressInput: String = ""
    @FocusState private var addressFieldFocused: Bool
    @State private var shareDownloadURL: URL?

    private enum MainSheetRoute: Identifiable {
        case editingAccount(Account)
        case fingerprint(Account)
        case addAccount
        case bookmarks
        case globalSettings
        case downloads
        case taskBoard
        case mergedPoolConfig
        case poolThreads(MergedPoolStore.MergedAccountPool)
        case sharedSpaces
        case workflows
        case plugins
        case shareDownload(URL)

        var id: String {
            switch self {
            case .editingAccount(let a): return "edit_\(a.id)"
            case .fingerprint(let a): return "fp_\(a.id)"
            case .addAccount: return "addAccount"
            case .bookmarks: return "bookmarks"
            case .globalSettings: return "globalSettings"
            case .downloads: return "downloads"
            case .taskBoard: return "taskBoard"
            case .mergedPoolConfig: return "mergedPoolConfig"
            case .poolThreads(let p): return "poolThreads_\(p.id)"
            case .sharedSpaces: return "sharedSpaces"
            case .workflows: return "workflows"
            case .plugins: return "plugins"
            case .shareDownload(let u): return "share_\(u.lastPathComponent)"
            }
        }
    }

    private var activeSheetBinding: Binding<MainSheetRoute?> {
        Binding(
            get: {
                if let url = shareDownloadURL { return .shareDownload(url) }
                if let acct = state.fingerprintEditingAccount { return .fingerprint(acct) }
                if let acct = state.editingAccount { return .editingAccount(acct) }
                if state.showDownloadsSheet { return .downloads }
                if state.showAddAccountSheet { return .addAccount }
                if state.showBookmarksSheet { return .bookmarks }
                if state.showGlobalSettings { return .globalSettings }
                if state.showTaskBoard { return .taskBoard }
                if state.showMergedPoolConfig { return .mergedPoolConfig }
                if state.showPoolThreads, let pool = state.activeMergedPool { return .poolThreads(pool) }
                if state.showSharedSpaces { return .sharedSpaces }
                if state.showWorkflows { return .workflows }
                if state.showPlugins { return .plugins }
                return nil
            },
            set: { next in
                if next == nil {
                    shareDownloadURL = nil
                    state.fingerprintEditingAccount = nil
                    state.editingAccount = nil
                    state.showDownloadsSheet = false
                    state.showAddAccountSheet = false
                    state.showBookmarksSheet = false
                    state.showGlobalSettings = false
                    state.showTaskBoard = false
                    state.showMergedPoolConfig = false
                    state.showPoolThreads = false
                    state.showSharedSpaces = false
                    state.showWorkflows = false
                    state.showPlugins = false
                }
            }
        )
    }

    public init() {}

    public var body: some View {
        let p = state.palette
        ZStack(alignment: .leading) {
            HStack(spacing: 0) {
                if !state.isFullscreen {
                    leftRail(palette: p)
                }

                VStack(spacing: 0) {
                    if state.showAddressBar && !state.isBlankStartScreen {
                        addressControlBar(palette: p)
                    }

                    if !state.isBlankStartScreen && state.pageProgress > 0.01 && state.pageProgress < 0.99 {
                        ProgressView(value: state.pageProgress)
                            .progressViewStyle(.linear)
                            .tint(p.blue)
                            .frame(height: 2)
                    }

                    if let pool = state.activeMergedPool, !state.isBlankStartScreen {
                        mergedPoolTopBar(pool: pool, extendsIntoTopSafeArea: !state.showAddressBar, palette: p)
                    }

                    ZStack {
                        if state.isAppLocked {
                            p.chatBg
                        } else if state.isBlankStartScreen {
                            blankStartView(palette: p)
                        } else if let acct = state.currentAccount {
                            let wv = state.webViewPool.webView(for: acct)
                            AccountWebViewContainer(webView: wv)
                                .ignoresSafeArea(.all, edges: .bottom)
                        } else {
                            p.chatBg
                        }

                        // Subtle left-edge swipe trigger to exit fullscreen or open drawer
                        HStack {
                            Color.clear
                                .frame(width: 14)
                                .contentShape(Rectangle())
                                .gesture(
                                    DragGesture(minimumDistance: 20)
                                        .onEnded { val in
                                            if val.translation.width > 45 {
                                                if state.isFullscreen {
                                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                                        state.toggleFullscreen()
                                                    }
                                                } else {
                                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                                        state.isDrawerOpen = true
                                                    }
                                                }
                                            }
                                        }
                                )
                            Spacer()
                        }

                        // Floating draggable "Return Home" button when on external web page
                        if !state.isBlankStartScreen && state.isExternalPage {
                            VStack {
                                Spacer()
                                HStack {
                                    Spacer()
                                    returnToHomeButton(palette: p)
                                        .offset(x: fabOffset.width + fabDrag.width, y: fabOffset.height + fabDrag.height)
                                        .gesture(
                                            DragGesture()
                                                .updating($fabDrag) { value, dragState, _ in
                                                    dragState = value.translation
                                                }
                                                .onEnded { value in
                                                    fabOffset.width += value.translation.width
                                                    fabOffset.height += value.translation.height
                                                }
                                        )
                                        .padding(.trailing, 16)
                                        .padding(.bottom, 28)
                                }
                            }
                        }

                        // Floating download progress / saved banner (bottom)
                        if let dl = state.downloadManager.bannerDownload {
                            VStack {
                                Spacer()
                                downloadBanner(dl: dl, palette: p)
                                    .padding(.horizontal, 12)
                                    .padding(.bottom, state.toastMessage != nil ? 64 : 16)
                            }
                        }

                        // Toast banner
                        if let msg = state.toastMessage {
                            VStack {
                                Spacer()
                                Text(msg)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(
                                        Group {
                                            if p.usesGlassChrome {
                                                Capsule()
                                                    .fill(.ultraThinMaterial)
                                                    .overlay(Capsule().fill(Color.black.opacity(0.68)))
                                            } else {
                                                Capsule().fill(Color.black.opacity(0.82))
                                            }
                                        }
                                    )
                                    .shadow(color: Color.black.opacity(0.18), radius: 10, y: 4)
                                    .padding(.bottom, 24)
                            }
                            .transition(.opacity)
                        }
                    }
                }
                .ignoresSafeArea(.keyboard, edges: .bottom)
            }
            .background(p.chatBg)

            // Slide-out drawer overlay (full-bleed top-to-bottom seamless across all styles)
            if state.isDrawerOpen {
                p.scrim
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(p.springAnimation(reduceMotion: reduceMotion)) {
                            state.isDrawerOpen = false
                        }
                    }
                AccountDrawerView()
                    .frame(width: min(UIScreen.main.bounds.width * 0.82, 320))
                    .overlay(alignment: .trailing) {
                        Rectangle()
                            .fill(p.line)
                            .frame(width: 0.5)
                            .ignoresSafeArea(edges: [.top, .bottom])
                    }
                    .shadow(color: Color.black.opacity(p.usesGlassChrome ? p.shadowOpacity : 0.12), radius: 14, x: 4, y: 0)
                    .transition(.move(edge: .leading))
            }

            if state.isAppLocked {
                AppLockOverlayView()
                    .transition(.opacity)
                    .zIndex(999)
            }
        }
        .preferredColorScheme(state.effectiveIsDark ? .dark : .light)
        .onAppear {
            state.systemColorScheme = colorScheme
            addressInput = state.currentURL
        }
        .onChange(of: state.currentURL) { _, newURL in
            if !addressFieldFocused {
                addressInput = newURL
            }
        }
        .onChange(of: state.showAddressBar) { _, shown in
            if shown {
                addressInput = state.currentURL
            } else {
                addressFieldFocused = false
            }
        }
        .onChange(of: colorScheme) { _, newValue in
            state.systemColorScheme = newValue
            if state.themeMode == "system" {
                state.webViewPool.syncThemeToAll(isDark: newValue == .dark)
            }
        }
        .sheet(item: activeSheetBinding) { route in
            switch route {
            case .editingAccount(let acct):
                AccountConfigView(account: acct)
                    .environmentObject(state)
                    .appleSheetChrome(palette: p)
            case .fingerprint(let acct):
                FingerprintConfigView(account: acct) { fp, openCheck in
                    state.saveAccountFingerprint(accountId: acct.id, fingerprint: fp, openCheckPage: openCheck)
                }
                .environmentObject(state)
                .appleSheetChrome(palette: p)
            case .addAccount:
                AddAccountSheetView()
                    .environmentObject(state)
                    .appleSheetChrome(palette: p)
            case .bookmarks:
                BookmarksSheetView()
                    .environmentObject(state)
                    .appleSheetChrome(palette: p)
            case .globalSettings:
                GlobalSettingsView()
                    .environmentObject(state)
                    .appleSheetChrome(palette: p)
            case .downloads:
                DownloadsSheetView()
                    .environmentObject(state)
                    .appleSheetChrome(palette: p)
            case .taskBoard:
                TaskBoardSheetView()
                    .environmentObject(state)
                    .appleSheetChrome(palette: p)
            case .mergedPoolConfig:
                MergedPoolConfigView(existing: state.editingPool)
                    .environmentObject(state)
                    .appleSheetChrome(palette: p)
            case .poolThreads(let pool):
                MergedPoolThreadsSheet(pool: pool)
                    .environmentObject(state)
                    .appleSheetChrome(palette: p)
            case .sharedSpaces:
                SharedSpaceView()
                    .environmentObject(state)
                    .appleSheetChrome(palette: p)
            case .workflows:
                WorkflowView()
                    .environmentObject(state)
                    .appleSheetChrome(palette: p)
            case .plugins:
                PluginsView()
                    .environmentObject(state)
                    .appleSheetChrome(palette: p)
            case .shareDownload(let fileURL):
                ActivityShareSheet(items: [fileURL])
            }
        }
        .fullScreenCover(item: $state.activePlugin) { plugin in
            PluginHostView(plugin: plugin).environmentObject(state)
        }
        .background(
            Color.clear
                .alert(isPresented: $state.showUpdateAlert) {
                    let info = state.pendingUpdate
                    return Alert(
                        title: Text(Strings.t("发现新版本 \(info?.tagName ?? "")", "Update Available \(info?.tagName ?? "")", langPref: state.languagePref)),
                        message: Text(info?.notes ?? ""),
                        primaryButton: .default(Text(Strings.t("前往下载", "Download", langPref: state.languagePref))) {
                            if let urlStr = info?.ipaURL.isEmpty == false ? info?.ipaURL : info?.htmlURL,
                               let u = URL(string: urlStr) {
                                UIApplication.shared.open(u)
                            }
                        },
                        secondaryButton: .cancel(Text(Strings.t("暂不更新", "Later", langPref: state.languagePref))) {
                            if let tag = info?.tagName { state.store.ignoredUpdateTag = tag }
                        }
                    )
                }
        )
        .background(
            Color.clear
                .alert(isPresented: Binding(
                    get: { state.balanceConfirmPoolId != nil },
                    set: { if !$0 { state.balanceConfirmPoolId = nil } }
                )) {
                    let poolId = state.balanceConfirmPoolId ?? ""
                    return Alert(
                        title: Text(Strings.t("周额已全部耗尽", "All Weekly Quotas Exhausted", langPref: state.languagePref)),
                        message: Text(Strings.t("联合工作组内所有账号周额已用完。是否确认切换至付费余额模式继续？", "All members have exhausted weekly quotas. Switch to paid balance mode?", langPref: state.languagePref)),
                        primaryButton: .default(Text(Strings.t("确认使用余额", "Use Balance", langPref: state.languagePref))) {
                            state.mergedPools.confirmBalanceMode(poolId: poolId, confirmed: true)
                            let decision = state.mergedPools.evaluateQuotaAction(poolId: poolId, currentAccountId: state.currentAccountId)
                            if let target = decision.targetAccountId {
                                state.switchAccount(id: target)
                            }
                            state.refreshPools()
                            state.balanceConfirmPoolId = nil
                        },
                        secondaryButton: .cancel(Text(Strings.t("取消", "Cancel", langPref: state.languagePref))) {
                            state.balanceConfirmPoolId = nil
                        }
                    )
                }
        )
        .background(
            Color.clear
                .alert(
                    Strings.t("确认下载文件？", "Download File?", langPref: state.languagePref),
                    isPresented: Binding(
                        get: { state.downloadManager.pendingConfirmation != nil },
                        set: { _ in }
                    ),
                    presenting: state.downloadManager.pendingConfirmation
                ) { req in
                    Button(Strings.t("下载", "Download", langPref: state.languagePref)) {
                        state.downloadManager.confirmPendingDownload(id: req.id)
                    }
                    Button(Strings.t("取消", "Cancel", langPref: state.languagePref), role: .cancel) {
                        state.downloadManager.cancelPendingDownload(id: req.id)
                    }
                } message: { req in
                    let zh = Strings.isZh(state.languagePref)
                    let sizeText = req.totalBytes > 0
                        ? MediaDownloadManager.formatByteCount(req.totalBytes)
                        : (zh ? "大小未知" : "Unknown")
                    let sourceText = req.sourceHost.isEmpty
                        ? (zh ? "当前网页" : "Current page")
                        : req.sourceHost
                    Text(zh
                         ? "文件名：\(req.fileName)\n大小：\(sizeText)\n来源：\(sourceText)"
                         : "File: \(req.fileName)\nSize: \(sizeText)\nSource: \(sourceText)")
                }
        )
        .background(
            Color.clear
                .alert(
                    Strings.t("允许跳转到外部应用？", "Allow Opening External App?", langPref: state.languagePref),
                    isPresented: Binding(
                        get: { state.pendingExternalJump != nil },
                        set: { if !$0 { state.denyPendingExternalJump(blockForSession: false) } }
                    ),
                    presenting: state.pendingExternalJump
                ) { jump in
                    Button(Strings.t("允许跳转", "Allow", langPref: state.languagePref)) {
                        state.allowPendingExternalJump()
                    }
                    Button(Strings.t("本次会话不再提示「\(jump.appName)」", "Block \(jump.appName) This Session", langPref: state.languagePref), role: .destructive) {
                        state.denyPendingExternalJump(blockForSession: true)
                    }
                    Button(Strings.t("拒绝", "Deny", langPref: state.languagePref), role: .cancel) {
                        state.denyPendingExternalJump(blockForSession: false)
                    }
                } message: { jump in
                    Text(Strings.t(
                        "当前网页请求打开「\(jump.appName)」：\n\(jump.url.absoluteString)",
                        "This page wants to open \"\(jump.appName)\":\n\(jump.url.absoluteString)",
                        langPref: state.languagePref
                    ))
                }
        )
    }

    private func leftRail(palette p: ThemePalette) -> some View {
        VStack(spacing: 10) {
            // Drawer button
            Button {
                withAnimation(p.springAnimation(reduceMotion: reduceMotion)) {
                    state.isDrawerOpen = true
                }
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(p.iconPrimary)
                    .frame(width: 36, height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: p.controlRadius, style: .continuous)
                            .fill(p.cardBg)
                    )
            }
            .buttonStyle(ApplePressButtonStyle())

            Divider().background(p.line).padding(.horizontal, 8)

            // Scrollable account groups & avatars
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    ForEach(state.accountGroups) { group in
                        let members = state.accounts(inGroupId: group.id)
                        let isExpanded = state.expandedGroupIds.contains(group.id)
                        let hasActive = state.groupContainsActiveAccount(group.id)
                        let hasUnread = state.groupHasUnreadNotification(group.id)

                        VStack(spacing: 6) {
                            Button {
                                withAnimation(p.springAnimation(reduceMotion: reduceMotion)) {
                                    state.toggleGroupExpanded(group.id)
                                }
                            } label: {
                                HStack(spacing: 0) {
                                    Capsule()
                                        .fill(!isExpanded && hasActive ? p.blue : .clear)
                                        .frame(width: 3, height: 22)
                                    Spacer(minLength: 2)
                                    RailGroupTileView(
                                        group: group,
                                        memberCount: members.count,
                                        isExpanded: isExpanded,
                                        hasActive: hasActive,
                                        hasNotification: !isExpanded && hasUnread,
                                        palette: p
                                    )
                                    Spacer(minLength: 2)
                                }
                            }
                            .buttonStyle(ApplePressButtonStyle())
                            .accessibilityLabel("\(group.name) (\(members.count))")

                            if isExpanded {
                                VStack(spacing: 6) {
                                    ForEach(members) { acct in
                                        let active = !state.isBlankStartScreen && acct.id == state.currentAccountId && state.activeMergedPoolId == nil
                                        Button {
                                            state.exitMergedPool()
                                            state.switchAccount(id: acct.id)
                                        } label: {
                                            HStack(spacing: 0) {
                                                Capsule()
                                                    .fill(active ? p.blue : .clear)
                                                    .frame(width: 3, height: 18)
                                                Spacer(minLength: 1)
                                                AvatarBadgeView(
                                                    account: acct,
                                                    size: 32,
                                                    palette: p,
                                                    hasNotification: state.hasUnreadNotification(accountId: acct.id)
                                                )
                                                Spacer(minLength: 1)
                                            }
                                        }
                                        .buttonStyle(ApplePressButtonStyle())
                                    }
                                }
                                .padding(.vertical, 5)
                                .frame(maxWidth: .infinity)
                                .background(
                                    RoundedRectangle(cornerRadius: p.controlRadius, style: .continuous)
                                        .fill(p.cardBg.opacity(0.65))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: p.controlRadius, style: .continuous)
                                        .stroke(p.line, lineWidth: 0.6)
                                )
                                .padding(.horizontal, 4)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            }
                        }
                    }

                    ForEach(state.ungroupedAccounts()) { acct in
                        let active = !state.isBlankStartScreen && acct.id == state.currentAccountId && state.activeMergedPoolId == nil
                        Button {
                            state.exitMergedPool()
                            state.switchAccount(id: acct.id)
                        } label: {
                            HStack(spacing: 0) {
                                Capsule()
                                    .fill(active ? p.blue : .clear)
                                    .frame(width: 3, height: 22)
                                Spacer(minLength: 2)
                                AvatarBadgeView(
                                    account: acct,
                                    size: 36,
                                    palette: p,
                                    hasNotification: state.hasUnreadNotification(accountId: acct.id)
                                )
                                Spacer(minLength: 2)
                            }
                        }
                        .buttonStyle(ApplePressButtonStyle())
                    }

                    // Merged pool rail icons
                    ForEach(state.pools) { pool in
                        let active = state.activeMergedPoolId == pool.id
                        Button {
                            state.activateMergedPool(pool)
                        } label: {
                            HStack(spacing: 0) {
                                Capsule()
                                    .fill(active ? p.blue : .clear)
                                    .frame(width: 3, height: 22)
                                Spacer(minLength: 2)
                                Image(systemName: "person.2.circle.fill")
                                    .font(.system(size: 20))
                                    .foregroundColor(active ? p.blue : p.iconPrimary)
                                    .frame(width: 36, height: 36)
                                    .background(
                                        RoundedRectangle(cornerRadius: p.controlRadius, style: .continuous)
                                            .fill(active ? p.rowActive : p.cardBg)
                                    )
                                Spacer(minLength: 2)
                            }
                        }
                        .buttonStyle(ApplePressButtonStyle())
                    }

                    // Add account button
                    Button {
                        state.showAddAccountSheet = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(p.iconPrimary)
                            .frame(width: 36, height: 36)
                            .overlay(
                                RoundedRectangle(cornerRadius: p.controlRadius, style: .continuous)
                                    .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                                    .foregroundColor(p.line)
                            )
                    }
                    .buttonStyle(ApplePressButtonStyle())
                }
                .padding(.vertical, 2)
            }

            Divider().background(p.line).padding(.horizontal, 8)

            // Bottom quick icons
            VStack(spacing: 8) {
                if state.store.taskBoardEnabled {
                    Button { state.showTaskBoard = true } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "checklist")
                                .font(.system(size: 15))
                                .foregroundColor(p.iconPrimary)
                                .frame(width: 34, height: 34)
                            if state.taskBoard.activeCount > 0 {
                                Text("\(state.taskBoard.activeCount)")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(p.accentText)
                                    .padding(3)
                                    .background(Circle().fill(p.blue))
                                    .offset(x: 2, y: -2)
                            }
                        }
                    }
                    .buttonStyle(ApplePressButtonStyle())
                }

                Button {
                    state.showDownloadsSheet = true
                } label: {
                    let dlCount = state.downloadManager.activeDownloads.count
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 15))
                            .foregroundColor(dlCount > 0 ? p.blue : p.iconPrimary)
                            .frame(width: 34, height: 34)
                        if dlCount > 0 {
                            Text("\(dlCount)")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(p.accentText)
                                .padding(3)
                                .background(Circle().fill(p.blue))
                                .offset(x: 2, y: -2)
                        }
                    }
                }
                .buttonStyle(ApplePressButtonStyle())
                .accessibilityLabel(Strings.t("下载", "Downloads", langPref: state.languagePref))

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        state.showAddressBar.toggle()
                    }
                } label: {
                    Image(systemName: "globe")
                        .font(.system(size: 15))
                        .foregroundColor(state.showAddressBar && !state.isBlankStartScreen ? p.blue : p.iconPrimary)
                        .frame(width: 34, height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: min(p.controlRadius, 10), style: .continuous)
                                .fill(state.showAddressBar && !state.isBlankStartScreen ? p.rowActive : .clear)
                        )
                }
                .buttonStyle(ApplePressButtonStyle())

                Button { state.toggleTheme() } label: {
                    Image(systemName: state.effectiveIsDark ? "sun.max.fill" : "moon.fill")
                        .font(.system(size: 15))
                        .foregroundColor(p.iconPrimary)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(ApplePressButtonStyle())

                Button {
                    withAnimation(p.springAnimation(reduceMotion: reduceMotion)) {
                        state.toggleFullscreen()
                    }
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 14))
                        .foregroundColor(p.iconPrimary)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(ApplePressButtonStyle())
            }
            .padding(.bottom, 6)
        }
        .padding(.vertical, 8)
        .frame(width: 52)
        .background(AppleChromeBackground(palette: p, surface: .rail, ignoresSafeAreaEdges: [.top, .bottom]))
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(p.line)
                .frame(width: 0.5)
                .ignoresSafeArea(edges: [.top, .bottom])
        }
    }

    private func mergedPoolTopBar(pool: MergedPoolStore.MergedAccountPool, extendsIntoTopSafeArea: Bool, palette p: ThemePalette) -> some View {
        HStack(spacing: 8) {
            Button {
                state.isDrawerOpen = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 12))
                    Text(pool.name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text("· \(state.accountName(state.currentAccountId))")
                        .font(.system(size: 12))
                        .foregroundColor(p.textMuted)
                        .lineLimit(1)
                }
                .foregroundColor(p.textPrimary)
            }

            Spacer()

            Button {
                state.showPoolThreads = true
            } label: {
                Image(systemName: "bubble.left.and.text.bubble.right")
                    .font(.system(size: 14))
                    .foregroundColor(p.blue)
                    .padding(6)
            }

            Menu {
                ForEach(pool.memberAccountIds, id: \.self) { mId in
                    Button {
                        state.switchAccount(id: mId)
                    } label: {
                        HStack {
                            Text(state.accountName(mId))
                            if mId == state.currentAccountId { Image(systemName: "checkmark") }
                        }
                    }
                }
                Divider()
                Button(Strings.t("编辑工作组", "Edit Workgroup", langPref: state.languagePref)) {
                    state.editingPool = pool
                    state.showMergedPoolConfig = true
                }
                Button(Strings.t("退出工作组视图", "Exit Workgroup View", langPref: state.languagePref)) {
                    state.exitMergedPool()
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 15))
                    .foregroundColor(p.iconPrimary)
                    .padding(6)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(AppleChromeBackground(palette: p, surface: .bar, ignoresSafeAreaEdges: extendsIntoTopSafeArea ? .top : []))
        .overlay(alignment: .bottom) {
            Rectangle().fill(p.line).frame(height: 0.5)
        }
    }

    private func addressControlBar(palette p: ThemePalette) -> some View {
        let zh = Strings.isZh(state.languagePref)
        let isAntigravity = MuseUrlHelper.isAntigravityPage(state.currentURL)
        let isGitHub = MuseUrlHelper.isGitHubPage(state.currentURL)
        let isBookmarked = state.isCurrentURLBookmarked()

        return HStack(spacing: 4) {
            Button {
                state.webViewPool.goBack(accountId: state.currentAccountId)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(state.canGoBack ? p.iconPrimary : p.textDim.opacity(0.5))
                    .frame(width: 24, height: 30)
            }
            .disabled(!state.canGoBack)

            Button {
                state.webViewPool.goForward(accountId: state.currentAccountId)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(state.canGoForward ? p.iconPrimary : p.textDim.opacity(0.5))
                    .frame(width: 24, height: 30)
            }
            .disabled(!state.canGoForward)

            Button {
                state.webViewPool.reloadAccount(id: state.currentAccountId)
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(p.iconPrimary)
                    .frame(width: 24, height: 30)
            }

            Button {
                state.webViewPool.navigateToHome(accountId: state.currentAccountId)
            } label: {
                Image(systemName: "house")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(p.iconPrimary)
                    .frame(width: 24, height: 30)
            }

            Button {
                addressFieldFocused = false
                state.showBookmarksSheet = true
            } label: {
                Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(isBookmarked ? p.blue : p.iconPrimary)
                    .frame(width: 24, height: 30)
            }
            .accessibilityLabel(zh ? "书签" : "Bookmarks")

            HStack(spacing: 4) {
                TextField(zh ? "输入网址…" : "Enter URL…", text: $addressInput)
                    .font(.system(size: 12))
                    .foregroundColor(p.textPrimary)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .focused($addressFieldFocused)
                    .onSubmit {
                        state.navigateCurrentAccount(to: addressInput)
                        addressFieldFocused = false
                    }
                if addressFieldFocused && !addressInput.isEmpty {
                    Button {
                        addressInput = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundColor(p.iconSearch)
                    }
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(p.inputBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(
                        addressFieldFocused ? p.blue.opacity(0.7) : p.line,
                        lineWidth: addressFieldFocused ? 1.2 : 1
                    )
            )

            Menu {
                Button {
                    state.copyCurrentURL()
                } label: {
                    Label(zh ? "复制网址" : "Copy URL", systemImage: "doc.on.doc")
                }

                Button {
                    state.toggleCurrentPageTranslation()
                } label: {
                    if state.isCurrentPageTranslating {
                        Label(zh ? "正在翻译…（点击取消）" : "Translating… (Cancel)", systemImage: "xmark.circle")
                    } else if state.isCurrentPageTranslated {
                        Label(zh ? "恢复原文" : "Show Original", systemImage: "arrow.uturn.backward")
                    } else {
                        Label(
                            zh
                                ? (state.pageTranslateBilingual ? "翻译当前页（双语对照）" : "翻译当前页")
                                : (state.pageTranslateBilingual ? "Translate Page (Bilingual)" : "Translate Page"),
                            systemImage: "character.bubble"
                        )
                    }
                }

                Button {
                    state.presentAfterMenuDismiss {
                        state.showDownloadsSheet = true
                    }
                } label: {
                    let activeCount = state.downloadManager.activeDownloads.count
                    Label(
                        activeCount > 0
                            ? (zh ? "下载（\(activeCount) 进行中）" : "Downloads (\(activeCount) active)")
                            : (zh ? "下载" : "Downloads"),
                        systemImage: "arrow.down.circle"
                    )
                }

                Button {
                    state.presentAfterMenuDismiss {
                        if let acct = state.currentAccount {
                            state.fingerprintEditingAccount = acct
                        }
                    }
                } label: {
                    let fp = state.currentAccount?.fingerprint
                    let suffix = (fp?.enabled == true) ? " · \(fp!.shortBadgeText(zh: zh))" : ""
                    Label(
                        (zh ? "指纹伪装" : "Fingerprint") + suffix,
                        systemImage: "shield.lefthalf.filled"
                    )
                }

                if isGitHub {
                    Divider()
                    Button {
                        state.setGithubHansEnabled(!state.githubHansEnabled)
                    } label: {
                        Label(
                            zh ? "GitHub 界面汉化" : "GitHub Chinese UI",
                            systemImage: state.githubHansEnabled ? "checkmark.circle.fill" : "circle"
                        )
                    }
                } else if isAntigravity {
                    Divider()
                    Button {
                        state.setAntigravityHansEnabled(!state.antigravityHansEnabled)
                    } label: {
                        Label(
                            zh ? "Antigravity 界面汉化" : "Antigravity Chinese UI",
                            systemImage: state.antigravityHansEnabled ? "checkmark.circle.fill" : "circle"
                        )
                    }
                }
            } label: {
                Group {
                    if state.isCurrentPageTranslating {
                        ProgressView()
                            .scaleEffect(0.65)
                    } else {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 14, weight: .bold))
                            .rotationEffect(.degrees(90))
                            .foregroundColor(state.isCurrentPageTranslated ? p.blue : p.iconPrimary)
                    }
                }
                .frame(width: 26, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(state.isCurrentPageTranslated ? p.rowActive : .clear)
                )
            }
            .accessibilityLabel(zh ? "更多操作" : "More Actions")

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    state.showAddressBar = false
                    addressFieldFocused = false
                }
            } label: {
                Image(systemName: "chevron.up")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(p.iconGray)
                    .frame(width: 24, height: 30)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 42)
        .background(AppleChromeBackground(palette: p, surface: .bar, ignoresSafeAreaEdges: .top))
        .overlay(alignment: .bottom) {
            Rectangle().fill(p.line).frame(height: 0.5)
        }
    }

    private func blankStartView(palette p: ThemePalette) -> some View {
        let zh = Strings.isZh(state.languagePref)
        let columns = [GridItem(.adaptive(minimum: 140), spacing: 12)]

        return ScrollView {
            VStack(alignment: .center, spacing: 20) {
                VStack(alignment: .center, spacing: 6) {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: 36))
                        .foregroundColor(p.blue)
                        .padding(.bottom, 2)
                    Text(zh ? "网页多开" : "网页多开")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(p.textPrimary)
                    Text(zh ? "选择账号后开始加载网页，未选择前不预加载" : "Pick an account to load its web page. Nothing loads until selected.")
                        .font(.system(size: 13))
                        .foregroundColor(p.textMuted)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 36)

                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(state.accounts) { acct in
                        let isDefault = state.startupMode == AccountsStore.startupModeFixedAccount && state.startupAccountId == acct.id
                        Button {
                            state.exitMergedPool()
                            state.switchAccount(id: acct.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .top) {
                                    AvatarBadgeView(account: acct, size: 40, palette: p, showLoginDot: false)
                                    Spacer()
                                    if isDefault {
                                        Image(systemName: "star.fill")
                                            .font(.system(size: 11))
                                            .foregroundColor(.orange)
                                    }
                                    if !acct.proxy.isEmpty {
                                        Image(systemName: "network")
                                            .font(.system(size: 11))
                                            .foregroundColor(p.blue)
                                    }
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(acct.name)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(p.textPrimary)
                                        .lineLimit(1)
                                    Text(acct.siteHost)
                                        .font(.system(size: 11))
                                        .foregroundColor(p.textMuted)
                                        .lineLimit(1)
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: p.cardRadius, style: .continuous)
                                    .fill(p.groupedBg)
                            )
                            .overlay(
                                Group {
                                    if p.cardStrokeWidth > 0 {
                                        RoundedRectangle(cornerRadius: p.cardRadius, style: .continuous)
                                            .strokeBorder(p.line, lineWidth: p.cardStrokeWidth)
                                    }
                                }
                            )
                        }
                        .buttonStyle(ApplePressButtonStyle())
                    }
                }

                HStack(spacing: 12) {
                    Button {
                        state.showAddAccountSheet = true
                    } label: {
                        Label(zh ? "新建多开账号" : "New Account", systemImage: "plus.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(p.accentText)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(p.blue))
                    }
                    .buttonStyle(ApplePressButtonStyle())

                    Button {
                        state.showGlobalSettings = true
                    } label: {
                        Label(zh ? "全局设置" : "Settings", systemImage: "gearshape")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(p.textPrimary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(p.btnGray))
                    }
                    .buttonStyle(ApplePressButtonStyle())
                }
                .padding(.top, 4)

                if state.isFullscreen {
                    Button {
                        withAnimation(p.springAnimation(reduceMotion: reduceMotion)) {
                            state.toggleFullscreen()
                        }
                    } label: {
                        Text(zh ? "显示左侧账号栏" : "Show Side Rail")
                            .font(.system(size: 12))
                            .foregroundColor(p.textMuted)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: 520, alignment: .center)
            .frame(maxWidth: .infinity)
        }
        .background(p.chatBg)
    }

    private func returnToHomeButton(palette p: ThemePalette) -> some View {
        let isMuse = state.currentAccount?.isMuseAccount ?? true
        let label = isMuse
            ? Strings.t("返回 Muse", "Back to Muse", langPref: state.languagePref)
            : Strings.t("返回首页", "Back Home", langPref: state.languagePref)
        return Button {
            state.webViewPool.navigateToHome(accountId: state.currentAccountId)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 13, weight: .semibold))
                Text(label)
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundColor(p.fabText)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(AppleChromeBackground(palette: p, surface: .floating))
            .clipShape(Capsule())
            .overlay {
                if p.usesGlassChrome {
                    AppleSpecularBorder(cornerRadius: 999, palette: p, isCapsule: true)
                } else {
                    Capsule().stroke(p.fabStroke, lineWidth: 1.2)
                }
            }
            .shadow(color: Color.black.opacity(p.shadowOpacity), radius: 10, y: 4)
        }
        .buttonStyle(ApplePressButtonStyle())
    }

    private func downloadBanner(dl: MediaDownloadManager.ActiveDownload, palette p: ThemePalette) -> some View {
        let zh = Strings.isZh(state.languagePref)
        let speedSuffix = dl.bytesPerSecond > 0 ? " · \(MediaDownloadManager.formatSpeed(dl.bytesPerSecond))" : ""
        let savedSizeSuffix = dl.downloadedBytes > 0 ? " · \(MediaDownloadManager.formatByteCount(dl.downloadedBytes))" : ""
        return HStack(spacing: 10) {
            Button {
                state.downloadManager.cancelAutoDismiss()
                state.showDownloadsSheet = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: dl.errorMessage != nil ? "exclamationmark.triangle.fill" : (dl.isFinished ? "checkmark.circle.fill" : "arrow.down.circle.fill"))
                        .foregroundColor(dl.errorMessage != nil ? .red : (dl.isFinished ? p.green : p.blue))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(dl.fileName)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(p.textPrimary)
                            .lineLimit(1)
                        if let err = dl.errorMessage {
                            Text(err).font(.system(size: 11)).foregroundColor(.red).lineLimit(1)
                        } else if dl.isFinished {
                            Text((dl.isSavedToPhotos
                                  ? Strings.t("已保存到相册", "Saved to Photos", langPref: state.languagePref)
                                  : Strings.t("已保存到文件 (点击查看)", "Saved to Files (Tap)", langPref: state.languagePref))
                                 + savedSizeSuffix)
                                .font(.system(size: 11))
                                .foregroundColor(p.textMuted)
                                .lineLimit(1)
                        } else if dl.totalBytes > 0 {
                            ProgressView(value: dl.progress).tint(p.blue)
                            Text("\(MediaDownloadManager.formatByteCount(dl.downloadedBytes)) / \(MediaDownloadManager.formatByteCount(dl.totalBytes)) (\(Int(dl.progress * 100))%)\(speedSuffix)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(p.textMuted)
                                .lineLimit(1)
                        } else if dl.downloadedBytes > 0 {
                            Text((zh
                                  ? "正在下载… \(MediaDownloadManager.formatByteCount(dl.downloadedBytes))"
                                  : "Downloading… \(MediaDownloadManager.formatByteCount(dl.downloadedBytes))")
                                 + speedSuffix)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(p.textMuted)
                                .lineLimit(1)
                        } else {
                            Text(Strings.t("正在下载…（点击查看）", "Downloading… (Tap)", langPref: state.languagePref))
                                .font(.system(size: 11))
                                .foregroundColor(p.textMuted)
                        }
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !dl.isFinished {
                Button(Strings.t("取消", "Cancel", langPref: state.languagePref)) {
                    state.downloadManager.cancel(token: dl.id)
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(p.blue)
            } else {
                if let fileURL = dl.savedFileURL, dl.errorMessage == nil {
                    Button {
                        state.downloadManager.cancelAutoDismiss()
                        shareDownloadURL = fileURL
                    } label: {
                        Text(zh ? "分享 / 打开" : "Share / Open")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(p.accentText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(p.blue))
                    }
                    .buttonStyle(ApplePressButtonStyle())
                }
                Button {
                    state.downloadManager.dismissBanner()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(p.iconGray)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(zh ? "关闭下载提示" : "Dismiss")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(AppleChromeBackground(palette: p, surface: .floating))
        .clipShape(RoundedRectangle(cornerRadius: p.cardRadius, style: .continuous))
        .overlay {
            if p.usesGlassChrome {
                AppleSpecularBorder(cornerRadius: p.cardRadius, palette: p)
            } else {
                RoundedRectangle(cornerRadius: p.cardRadius, style: .continuous)
                    .stroke(p.line, lineWidth: 1)
            }
        }
        .shadow(color: Color.black.opacity(p.shadowOpacity), radius: 10, y: 4)
    }
}

private struct RailGroupTileView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let group: AccountGroup
    let memberCount: Int
    let isExpanded: Bool
    let hasActive: Bool
    let hasNotification: Bool
    let palette: ThemePalette
    @State private var pulse = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: palette.controlRadius, style: .continuous)
                .fill(isExpanded || hasActive ? palette.rowActive : palette.groupedBg)
                .overlay(
                    RoundedRectangle(cornerRadius: palette.controlRadius, style: .continuous)
                        .stroke(
                            isExpanded || hasActive ? palette.blue.opacity(0.55) : palette.line,
                            lineWidth: palette.cardStrokeWidth > 0 ? palette.cardStrokeWidth : 0.6
                        )
                )

            VStack(spacing: 1) {
                Text(group.displayBadge)
                    .font(.system(size: group.displayBadge.count >= 2 ? 11 : 13, weight: .bold))
                    .foregroundColor(isExpanded || hasActive ? palette.blue : palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundColor(isExpanded || hasActive ? palette.blue : palette.textDim)
            }
            .padding(.horizontal, 2)
        }
        .frame(width: 36, height: 36)
        .overlay(alignment: .topTrailing) {
            if memberCount > 0 {
                Text("\(memberCount)")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(palette.accentText)
                    .padding(.horizontal, 3.5)
                    .frame(minWidth: 13, minHeight: 13)
                    .background(Capsule().fill(palette.blue.opacity(0.92)))
                    .offset(x: 4, y: -4)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if hasNotification {
                let shouldPulse = !reduceMotion
                Circle()
                    .fill(palette.yellow)
                    .frame(width: 9, height: 9)
                    .overlay(Circle().stroke(palette.railBg, lineWidth: 1.5))
                    .scaleEffect(shouldPulse && pulse ? 1.15 : (shouldPulse ? 0.9 : 1.0))
                    .opacity(shouldPulse && pulse ? 0.55 : 1.0)
                    .animation(
                        shouldPulse ? .easeInOut(duration: 0.95).repeatForever(autoreverses: true) : .default,
                        value: pulse
                    )
                    .offset(x: 2, y: 2)
                    .onAppear { pulse = shouldPulse }
            }
        }
    }
}
