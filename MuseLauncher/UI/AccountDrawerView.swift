import SwiftUI

/// Slide-out account drawer with tree-structured group folders synced 1:1 with the left rail,
/// real-time search (auto-expanding matched groups without mutating collapsed state),
/// scoped in-group reordering, double-confirm delete, merged pools, and module hub.
public struct AccountDrawerView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var deleteTarget: Account?
    @State private var deleteGroupTarget: AccountGroup?
    @State private var showGroupEditor = false
    @State private var editingGroup: AccountGroup?
    @State private var assignAfterCreateAccountId: Int64?

    public init() {}

    public var body: some View {
        let p = state.palette
        let zh = Strings.isZh(state.languagePref)
        let isSearching = !state.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let visibleGroups = state.visibleGroupsForDrawer()
        let ungrouped = state.filteredUngroupedAccounts()

        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                Text("网页多开")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(p.textPrimary)
                Spacer()
                Button {
                    state.enterBlankStartScreen()
                } label: {
                    Image(systemName: "rectangle.grid.2x2")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(p.iconGray)
                        .frame(width: 32, height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: p.controlRadius, style: .continuous)
                                .fill(Color.clear)
                        )
                }
                .buttonStyle(ApplePressButtonStyle())
                .accessibilityLabel(zh ? "空白待选页" : "Idle Launcher")

                Button {
                    withAnimation(p.springAnimation(reduceMotion: reduceMotion)) {
                        state.isDrawerOpen = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(p.iconPrimary)
                        .frame(width: 32, height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: p.controlRadius, style: .continuous)
                                .fill(Color.clear)
                        )
                }
                .buttonStyle(ApplePressButtonStyle())
                .accessibilityLabel(zh ? "关闭抽屉" : "Close Drawer")
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            // Search box
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(p.iconSearch)
                TextField(zh ? "搜索账号名称、标签或域名" : "Search name, tag, or host", text: $state.searchQuery)
                    .font(.system(size: 13))
                    .foregroundColor(p.textPrimary)
                if !state.searchQuery.isEmpty {
                    Button { state.searchQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundColor(p.iconSearch)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: p.controlRadius, style: .continuous)
                    .fill(p.inputBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: p.controlRadius, style: .continuous)
                    .stroke(p.line, lineWidth: 1)
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 10)

            // Tree-structured Groups, Ungrouped Accounts & Merged Pools
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    // 1. Account Groups Tree Section
                    if !state.accountGroups.isEmpty || !isSearching {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(isSearching
                                     ? (zh ? "匹配的分组" : "Matching Groups")
                                     : (zh ? "账号分组" : "Account Groups"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(p.textMuted)
                                Spacer()
                                if !isSearching {
                                    Button {
                                        editingGroup = nil
                                        assignAfterCreateAccountId = nil
                                        showGroupEditor = true
                                    } label: {
                                        Label(zh ? "新建分组" : "New Group", systemImage: "folder.badge.plus")
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundColor(p.blue)
                                    }
                                    .buttonStyle(ApplePressButtonStyle())
                                }
                            }
                            .padding(.horizontal, 4)

                            if visibleGroups.isEmpty && !isSearching {
                                Button {
                                    editingGroup = nil
                                    assignAfterCreateAccountId = nil
                                    showGroupEditor = true
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "folder.badge.plus")
                                            .font(.system(size: 14))
                                            .foregroundColor(p.blue)
                                        Text(zh ? "新建账号分组（折叠管理多个账号）" : "New Account Group")
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundColor(p.blue)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(groupedCardBackground(palette: p))
                                    .overlay(groupedCardBorder(palette: p))
                                }
                                .buttonStyle(ApplePressButtonStyle())
                            } else {
                                ForEach(Array(visibleGroups.enumerated()), id: \.element.id) { gIdx, group in
                                    groupFolderCard(
                                        group: group,
                                        groupIndex: gIdx,
                                        groupCount: visibleGroups.count,
                                        isSearching: isSearching,
                                        palette: p,
                                        zh: zh
                                    )
                                }
                            }
                        }
                    }

                    // 2. Ungrouped Accounts Section (zero duplication with grouped accounts)
                    if !isSearching || !ungrouped.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(state.accountGroups.isEmpty
                                     ? (zh ? "账号环境" : "Accounts")
                                     : (zh ? "未分组账号" : "Ungrouped Accounts"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(p.textMuted)
                                Spacer()
                                if !ungrouped.isEmpty {
                                    Text("\(ungrouped.count)")
                                        .font(.system(size: 11))
                                        .foregroundColor(p.textDim)
                                }
                            }
                            .padding(.horizontal, 4)

                            VStack(spacing: 0) {
                                if ungrouped.isEmpty {
                                    Text(zh ? "所有账号均已归入上方分组文件夹" : "All accounts are organized in groups above")
                                        .font(.system(size: 12))
                                        .foregroundColor(p.textDim)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 11)
                                } else {
                                    ForEach(Array(ungrouped.enumerated()), id: \.element.id) { idx, acct in
                                        accountRow(
                                            acct: acct,
                                            insideGroup: false,
                                            indexInScope: idx,
                                            scopeCount: ungrouped.count,
                                            isSearching: isSearching,
                                            palette: p,
                                            zh: zh
                                        )
                                        if idx < ungrouped.count - 1 {
                                            Rectangle()
                                                .fill(p.line)
                                                .frame(height: 0.5)
                                                .padding(.leading, 54)
                                        }
                                    }
                                }

                                if !isSearching {
                                    if !ungrouped.isEmpty || !state.accountGroups.isEmpty {
                                        Rectangle()
                                            .fill(p.line)
                                            .frame(height: 0.5)
                                    }
                                    Button {
                                        state.isDrawerOpen = false
                                        state.showAddAccountSheet = true
                                    } label: {
                                        HStack(spacing: 8) {
                                            Image(systemName: "plus.circle.fill")
                                                .font(.system(size: 15))
                                                .foregroundColor(p.blue)
                                            Text(zh ? "新建隔离账号" : "Add Isolated Account")
                                                .font(.system(size: 13, weight: .medium))
                                                .foregroundColor(p.blue)
                                            Spacer()
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                    }
                                    .buttonStyle(ApplePressButtonStyle())
                                }
                            }
                            .background(groupedCardBackground(palette: p))
                            .overlay(groupedCardBorder(palette: p))
                        }
                    }

                    // 3. Search Empty State
                    if isSearching && visibleGroups.isEmpty && ungrouped.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 20))
                                .foregroundColor(p.textDim)
                            Text(zh ? "未找到匹配的账号或分组" : "No matching accounts or groups")
                                .font(.system(size: 13))
                                .foregroundColor(p.textMuted)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    }

                    // 4. Merged Workgroups Section
                    if !isSearching {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(zh ? "联合工作组 / 合并会话" : "Merged Workgroups")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(p.textMuted)
                                .padding(.horizontal, 4)

                            VStack(spacing: 0) {
                                ForEach(Array(state.pools.enumerated()), id: \.element.id) { idx, pool in
                                    let isActive = state.activeMergedPoolId == pool.id
                                    HStack(spacing: 10) {
                                        Button {
                                            state.activateMergedPool(pool)
                                        } label: {
                                            HStack(spacing: 10) {
                                                Image(systemName: "person.2.circle.fill")
                                                    .font(.system(size: 24))
                                                    .foregroundColor(p.blue)
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(pool.name)
                                                        .font(.system(size: 13.5, weight: .medium))
                                                        .foregroundColor(p.textPrimary)
                                                        .lineLimit(1)
                                                    Text(zh ? "\(pool.memberAccountIds.count) 个成员 · 周额优先" : "\(pool.memberAccountIds.count) members · Weekly first")
                                                        .font(.system(size: 11))
                                                        .foregroundColor(p.textMuted)
                                                }
                                                Spacer()
                                            }
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(ApplePressButtonStyle())

                                        Button {
                                            state.editingPool = pool
                                            state.showMergedPoolConfig = true
                                        } label: {
                                            Image(systemName: "gearshape")
                                                .font(.system(size: 13))
                                                .foregroundColor(p.iconGray)
                                                .frame(width: 28, height: 28)
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, p.rowVerticalPadding)
                                    .background(isActive ? p.rowActive : .clear)

                                    Rectangle()
                                        .fill(p.line)
                                        .frame(height: 0.5)
                                        .padding(.leading, idx < state.pools.count - 1 ? 46 : 0)
                                }

                                Button {
                                    state.editingPool = nil
                                    state.showMergedPoolConfig = true
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "plus.square.on.square")
                                            .font(.system(size: 14))
                                            .foregroundColor(p.blue)
                                        Text(zh ? "新建合并会话组" : "New Merged Pool")
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundColor(p.blue)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                }
                                .buttonStyle(ApplePressButtonStyle())
                            }
                            .background(groupedCardBackground(palette: p))
                            .overlay(groupedCardBorder(palette: p))
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 14)
            }

            Rectangle().fill(p.line).frame(height: 0.5)

            // Bottom module hub bar
            VStack(spacing: 4) {
                HStack(spacing: 0) {
                    drawerToolButton(icon: "checklist", label: zh ? "任务" : "Tasks", palette: p) {
                        state.isDrawerOpen = false
                        state.showTaskBoard = true
                    }
                    drawerToolButton(icon: "folder.badge.person.crop", label: zh ? "共享区" : "Spaces", palette: p) {
                        state.isDrawerOpen = false
                        state.showSharedSpaces = true
                    }
                    drawerToolButton(
                        icon: "arrow.down.circle.fill",
                        label: zh ? "下载" : "Downloads",
                        badgeCount: state.downloadManager.activeDownloads.count,
                        palette: p
                    ) {
                        state.isDrawerOpen = false
                        state.presentAfterMenuDismiss {
                            state.showDownloadsSheet = true
                        }
                    }
                    drawerToolButton(icon: "puzzlepiece.extension", label: zh ? "插件" : "Plugins", palette: p) {
                        state.isDrawerOpen = false
                        state.showPlugins = true
                    }
                    drawerToolButton(icon: "gearshape.fill", label: zh ? "设置" : "Settings", palette: p) {
                        state.isDrawerOpen = false
                        state.showGlobalSettings = true
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 2)

                Text("网页多开 v\(AppUpdateHelper.currentAppVersion())")
                    .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                    .foregroundColor(p.textDim)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.bottom, 6)
            }
            .background(AppleChromeBackground(palette: p, surface: .rail, ignoresSafeAreaEdges: .bottom))
        }
        .background(AppleChromeBackground(palette: p, surface: .drawer, ignoresSafeAreaEdges: [.top, .bottom]))
        .confirmationDialog(
            zh ? "删除账号「\(deleteTarget?.name ?? "")」？" : "Delete \"\(deleteTarget?.name ?? "")\"?",
            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
            titleVisibility: .visible
        ) {
            Button(zh ? "确认删除并清空隔离数据" : "Delete & Wipe Data", role: .destructive) {
                if let t = deleteTarget {
                    state.deleteAccount(id: t.id)
                }
                deleteTarget = nil
            }
            Button(zh ? "取消" : "Cancel", role: .cancel) { deleteTarget = nil }
        } message: {
            Text(zh ? "该账号的独立 Cookie、缓存与登录态将被彻底移除。" : "All isolated cookies, storage, and login sessions for this account will be wiped.")
        }
        .confirmationDialog(
            zh ? "删除分组「\(deleteGroupTarget?.name ?? "")」？" : "Delete group \"\(deleteGroupTarget?.name ?? "")\"?",
            isPresented: Binding(get: { deleteGroupTarget != nil }, set: { if !$0 { deleteGroupTarget = nil } }),
            titleVisibility: .visible
        ) {
            Button(zh ? "仅删除分组（保留账号）" : "Delete Group (Keep Accounts)", role: .destructive) {
                if let g = deleteGroupTarget {
                    state.deleteAccountGroup(id: g.id)
                }
                deleteGroupTarget = nil
            }
            Button(zh ? "取消" : "Cancel", role: .cancel) { deleteGroupTarget = nil }
        } message: {
            Text(zh ? "组内账号不会被删除，将恢复为未分组独立显示在左侧导航栏。" : "Member accounts will be kept and shown ungrouped in the left rail.")
        }
        .sheet(isPresented: $showGroupEditor) {
            AccountGroupEditorSheet(
                existing: editingGroup,
                palette: p,
                zh: zh
            ) { name, icon in
                if var g = editingGroup {
                    g.name = name
                    g.icon = icon
                    state.updateAccountGroup(g)
                } else {
                    let created = state.addAccountGroup(name: name, icon: icon)
                    if let acctId = assignAfterCreateAccountId {
                        state.assignAccountToGroup(accountId: acctId, groupId: created.id)
                    } else {
                        state.expandedGroupIds.insert(created.id)
                    }
                }
                assignAfterCreateAccountId = nil
                editingGroup = nil
            }
            .appleSheetChrome(palette: p)
        }
    }

    @ViewBuilder
    private func groupFolderCard(
        group: AccountGroup,
        groupIndex: Int,
        groupCount: Int,
        isSearching: Bool,
        palette p: ThemePalette,
        zh: Bool
    ) -> some View {
        let totalCount = state.accounts(inGroupId: group.id).count
        let members = state.displayedMembersForDrawer(group: group)
        let isExpanded = isSearching ? true : state.expandedGroupIds.contains(group.id)
        let hasActive = state.groupContainsActiveAccount(group.id)
        let hasUnread = state.groupHasUnreadNotification(group.id)

        VStack(spacing: 0) {
            // Folder Header Row (Button + sibling Menu, never nested)
            HStack(spacing: 6) {
                Button {
                    withAnimation(p.springAnimation(reduceMotion: reduceMotion)) {
                        state.toggleGroupExpanded(group.id)
                    }
                } label: {
                    HStack(spacing: 10) {
                        ZStack(alignment: .bottomTrailing) {
                            ZStack {
                                RoundedRectangle(cornerRadius: min(p.controlRadius, 10), style: .continuous)
                                    .fill(isExpanded || hasActive ? p.rowActive : p.fillTertiary)
                                Text(group.displayBadge)
                                    .font(.system(size: group.displayBadge.count >= 2 ? 11.5 : 13.5, weight: .bold))
                                    .foregroundColor(isExpanded || hasActive ? p.blue : p.textPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                            }
                            .frame(width: 32, height: 32)
                            .overlay(
                                RoundedRectangle(cornerRadius: min(p.controlRadius, 10), style: .continuous)
                                    .stroke(isExpanded || hasActive ? p.blue.opacity(0.45) : p.line, lineWidth: p.cardStrokeWidth > 0 ? p.cardStrokeWidth : 0.5)
                            )

                            if !isExpanded && hasUnread {
                                Circle()
                                    .fill(p.yellow)
                                    .frame(width: 9, height: 9)
                                    .overlay(Circle().stroke(p.groupedBg, lineWidth: 1.5))
                                    .offset(x: 2, y: 2)
                            }
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.name)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(p.textPrimary)
                                .lineLimit(1)
                            Text(zh
                                 ? "\(totalCount) 个账号 · \(isExpanded ? "已展开" : "已折叠")"
                                 : "\(totalCount) accounts · \(isExpanded ? "Expanded" : "Collapsed")")
                                .font(.system(size: 11))
                                .foregroundColor(p.textMuted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(p.textDim)
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(ApplePressButtonStyle())
                .disabled(isSearching)

                if !isSearching {
                    Menu {
                        Button {
                            editingGroup = group
                            assignAfterCreateAccountId = nil
                            showGroupEditor = true
                        } label: {
                            Label(zh ? "编辑分组" : "Edit Group", systemImage: "pencil")
                        }
                        Divider()
                        Button {
                            state.reorderAccountGroup(id: group.id, action: .up)
                        } label: {
                            Label(zh ? "上移分组" : "Move Up", systemImage: "arrow.up")
                        }
                        .disabled(groupIndex == 0)
                        Button {
                            state.reorderAccountGroup(id: group.id, action: .down)
                        } label: {
                            Label(zh ? "下移分组" : "Move Down", systemImage: "arrow.down")
                        }
                        .disabled(groupIndex >= groupCount - 1)
                        Divider()
                        Button(role: .destructive) {
                            deleteGroupTarget = group
                        } label: {
                            Label(zh ? "删除分组" : "Delete Group", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(p.iconGray)
                            .frame(width: 28, height: 32)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(zh ? "分组操作" : "Group Actions")
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .padding(.vertical, p.rowVerticalPadding)

            // Expanded Child Accounts nested directly under folder
            if isExpanded {
                Rectangle().fill(p.line).frame(height: 0.5)

                if members.isEmpty {
                    Text(zh ? "暂无账号 · 可通过账号「…」菜单移入" : "No accounts yet · Move one via the account menu")
                        .font(.system(size: 12))
                        .foregroundColor(p.textDim)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 28)
                        .padding(.trailing, 12)
                        .padding(.vertical, 10)
                } else {
                    HStack(alignment: .top, spacing: 0) {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(p.guideLine)
                            .frame(width: 2)
                            .padding(.leading, 15)
                            .padding(.vertical, 8)

                        VStack(spacing: 0) {
                            ForEach(Array(members.enumerated()), id: \.element.id) { mIdx, acct in
                                accountRow(
                                    acct: acct,
                                    insideGroup: true,
                                    indexInScope: mIdx,
                                    scopeCount: members.count,
                                    isSearching: isSearching,
                                    palette: p,
                                    zh: zh
                                )
                                if mIdx < members.count - 1 {
                                    Rectangle()
                                        .fill(p.line)
                                        .frame(height: 0.5)
                                        .padding(.leading, 50)
                                }
                            }
                        }
                        .padding(.leading, 6)
                    }
                }
            }
        }
        .background(groupedCardBackground(palette: p))
        .overlay(groupedCardBorder(palette: p))
        .clipShape(RoundedRectangle(cornerRadius: p.cardRadius, style: .continuous))
    }

    @ViewBuilder
    private func accountRow(
        acct: Account,
        insideGroup: Bool,
        indexInScope: Int,
        scopeCount: Int,
        isSearching: Bool,
        palette p: ThemePalette,
        zh: Bool
    ) -> some View {
        let isActive = !state.isBlankStartScreen && acct.id == state.currentAccountId && state.activeMergedPoolId == nil
        let isStartupDefault = state.startupMode == AccountsStore.startupModeFixedAccount && state.startupAccountId == acct.id
        let avatarSize: CGFloat = insideGroup ? 31 : 34

        HStack(spacing: 4) {
            Button {
                state.exitMergedPool()
                state.switchAccount(id: acct.id)
            } label: {
                HStack(spacing: 10) {
                    AvatarBadgeView(
                        account: acct,
                        size: avatarSize,
                        palette: p,
                        hasNotification: state.hasUnreadNotification(accountId: acct.id)
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(acct.name)
                                .font(.system(size: insideGroup ? 13.5 : 14, weight: isActive ? .semibold : .regular))
                                .foregroundColor(p.textPrimary)
                                .lineLimit(1)
                            if isStartupDefault {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(.orange)
                            }
                            if !acct.proxy.isEmpty {
                                Image(systemName: "network")
                                    .font(.system(size: 10))
                                    .foregroundColor(p.blue)
                            }
                        }
                        if !acct.tags.isEmpty {
                            Text("\(acct.siteHost) · \(acct.tags.joined(separator: " · "))")
                                .font(.system(size: 11))
                                .foregroundColor(p.textMuted)
                                .lineLimit(1)
                        } else {
                            HStack(spacing: 4) {
                                Text(acct.siteHost)
                                    .foregroundColor(p.textMuted)
                                Text("·")
                                    .foregroundColor(p.textDim)
                                Text(acct.logged
                                     ? (zh ? "已登录" : "Signed in")
                                     : (zh ? "未登录" : "Signed out"))
                                    .foregroundColor(acct.logged ? p.green : p.textDim)
                            }
                            .font(.system(size: 11))
                            .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(ApplePressButtonStyle())

            Button {
                state.editingAccount = acct
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13))
                    .foregroundColor(p.iconGray)
                    .frame(width: 26, height: 30)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(zh ? "配置账号" : "Configure Account")

            Menu {
                Button {
                    state.setStartupAccount(acct.id, switchModeToFixed: true)
                    state.showToast(zh ? "已将「\(acct.name)」设为启动默认" : "Set \"\(acct.name)\" as default")
                } label: {
                    Label(zh ? "设为启动默认账号" : "Set as Startup Default", systemImage: isStartupDefault ? "star.fill" : "star")
                }
                Menu {
                    ForEach(state.accountGroups) { g in
                        Button {
                            withAnimation(p.springAnimation(reduceMotion: reduceMotion)) {
                                state.assignAccountToGroup(accountId: acct.id, groupId: g.id)
                            }
                            state.showToast(zh ? "已移入「\(g.name)」" : "Moved to \"\(g.name)\"")
                        } label: {
                            Label(g.name, systemImage: acct.groupId == g.id ? "checkmark.circle.fill" : "folder")
                        }
                    }
                    if acct.groupId != nil {
                        Divider()
                        Button {
                            withAnimation(p.springAnimation(reduceMotion: reduceMotion)) {
                                state.assignAccountToGroup(accountId: acct.id, groupId: nil)
                            }
                            state.showToast(zh ? "已移出分组" : "Removed from group")
                        } label: {
                            Label(zh ? "移出分组（独立显示）" : "Remove from Group", systemImage: "folder.badge.minus")
                        }
                    }
                    Divider()
                    Button {
                        editingGroup = nil
                        assignAfterCreateAccountId = acct.id
                        showGroupEditor = true
                    } label: {
                        Label(zh ? "新建分组并移入…" : "New Group & Move…", systemImage: "folder.badge.plus")
                    }
                } label: {
                    Label(zh ? "移入分组" : "Move to Group", systemImage: "folder")
                }
                if !isSearching && scopeCount > 1 {
                    Divider()
                    Button(insideGroup ? (zh ? "组内上移" : "Move Up in Group") : (zh ? "上移" : "Move Up")) {
                        state.reorderAccount(id: acct.id, action: .up)
                    }
                    .disabled(indexInScope == 0)
                    Button(insideGroup ? (zh ? "组内下移" : "Move Down in Group") : (zh ? "下移" : "Move Down")) {
                        state.reorderAccount(id: acct.id, action: .down)
                    }
                    .disabled(indexInScope >= scopeCount - 1)
                    Button(insideGroup ? (zh ? "组内置顶" : "Move to Top") : (zh ? "置顶" : "Move to Top")) {
                        state.reorderAccount(id: acct.id, action: .top)
                    }
                    .disabled(indexInScope == 0)
                    Button(insideGroup ? (zh ? "组内置底" : "Move to Bottom") : (zh ? "置底" : "Move to Bottom")) {
                        state.reorderAccount(id: acct.id, action: .bottom)
                    }
                    .disabled(indexInScope >= scopeCount - 1)
                }
                Divider()
                Button(role: .destructive) {
                    deleteTarget = acct
                } label: {
                    Label(zh ? "删除账号" : "Delete", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13))
                    .foregroundColor(p.iconGray)
                    .frame(width: 26, height: 30)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(zh ? "账号菜单" : "Account Menu")
        }
        .padding(.leading, insideGroup ? 6 : 10)
        .padding(.trailing, 4)
        .padding(.vertical, p.rowVerticalPadding)
        .background(isActive ? p.rowActive : .clear)
    }

    private func groupedCardBackground(palette p: ThemePalette) -> some View {
        RoundedRectangle(cornerRadius: p.cardRadius, style: .continuous)
            .fill(p.groupedBg)
    }

    @ViewBuilder
    private func groupedCardBorder(palette p: ThemePalette) -> some View {
        if p.cardStrokeWidth > 0 {
            RoundedRectangle(cornerRadius: p.cardRadius, style: .continuous)
                .strokeBorder(p.line, lineWidth: p.cardStrokeWidth)
        }
    }

    private func drawerToolButton(icon: String, label: String, badgeCount: Int = 0, palette p: ThemePalette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: icon)
                        .font(.system(size: 16))
                        .foregroundColor(badgeCount > 0 ? p.blue : p.iconPrimary)
                    if badgeCount > 0 {
                        Text("\(badgeCount)")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundColor(p.accentText)
                            .padding(.horizontal, 3.5)
                            .frame(minWidth: 13, minHeight: 13)
                            .background(Capsule().fill(p.blue))
                            .offset(x: 8, y: -5)
                    }
                }
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(badgeCount > 0 ? p.blue : p.textMuted)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ApplePressButtonStyle())
    }
}

private struct AccountGroupEditorSheet: View {
    let existing: AccountGroup?
    let palette: ThemePalette
    let zh: Bool
    let onSave: (String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var icon: String

    init(existing: AccountGroup?, palette: ThemePalette, zh: Bool, onSave: @escaping (String, String) -> Void) {
        self.existing = existing
        self.palette = palette
        self.zh = zh
        self.onSave = onSave
        _name = State(initialValue: existing?.name ?? "")
        _icon = State(initialValue: existing?.icon ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text(zh ? "分组信息" : "Group Info")) {
                    TextField(zh ? "分组名称（如 工作、AI、社交）" : "Group Name (e.g. Work, AI)", text: $name)
                    TextField(zh ? "左侧栏简称 / Emoji（可选，1-2 字符）" : "Short Badge / Emoji (optional)", text: $icon)
                }
            }
            .appleFormSurface(palette: palette)
            .navigationTitle(existing == nil ? (zh ? "新建分组" : "New Group") : (zh ? "编辑分组" : "Edit Group"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(zh ? "取消" : "Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(zh ? "保存" : "Save") {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        onSave(trimmed, icon.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.height(260)])
    }
}
