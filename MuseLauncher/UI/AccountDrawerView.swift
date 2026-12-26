import SwiftUI

/// Slide-out account drawer with real-time search (name + tags), drag reorder,
/// reorder menu (Up/Down/Top/Bottom), double-confirm delete, merged pools, and module hub.
public struct AccountDrawerView: View {
    @EnvironmentObject private var state: AppState
    @State private var deleteTarget: Account?
    @State private var deleteGroupTarget: AccountGroup?
    @State private var showGroupEditor = false
    @State private var editingGroup: AccountGroup?
    @State private var assignAfterCreateAccountId: Int64?

    public init() {}

    public var body: some View {
        let p = state.palette
        let zh = Strings.isZh(state.languagePref)

        VStack(spacing: 0) {
            // Header
            HStack {
                Text("网页多开")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(p.textPrimary)
                Spacer()
                Button {
                    state.enterBlankStartScreen()
                } label: {
                    Image(systemName: "rectangle.grid.2x2")
                        .font(.system(size: 14))
                        .foregroundColor(p.iconGray)
                        .padding(6)
                }
                .accessibilityLabel(zh ? "空白待选页" : "Idle Launcher")
                Button {
                    withAnimation { state.isDrawerOpen = false }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(p.iconPrimary)
                        .padding(6)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            // Search box
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13))
                    .foregroundColor(p.iconSearch)
                TextField(zh ? "搜索账号名称或标签" : "Search name or tag", text: $state.searchQuery)
                    .font(.system(size: 13))
                    .foregroundColor(p.textPrimary)
                if !state.searchQuery.isEmpty {
                    Button { state.searchQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(p.iconSearch)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(p.inputBg))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(p.line, lineWidth: 1))
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            // Accounts, Groups & Merged Pools list
            List {
                Section(header: Text(zh ? "账号分组（左侧栏折叠）" : "Account Groups").font(.caption)) {
                    ForEach(state.accountGroups) { group in
                        let memberCount = state.accounts(inGroupId: group.id).count
                        let isExpanded = state.expandedGroupIds.contains(group.id)
                        HStack(spacing: 10) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(isExpanded ? p.rowActive : p.cardBg)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .stroke(isExpanded ? p.blue.opacity(0.55) : p.line, lineWidth: 1)
                                    )
                                Text(group.displayBadge)
                                    .font(.system(size: group.displayBadge.count >= 2 ? 12 : 14, weight: .bold))
                                    .foregroundColor(isExpanded ? p.blue : p.textPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                            }
                            .frame(width: 32, height: 32)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.name)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(p.textPrimary)
                                    .lineLimit(1)
                                Text(zh ? "\(memberCount) 个账号 · \(isExpanded ? "已展开" : "已折叠")" : "\(memberCount) accounts · \(isExpanded ? "Expanded" : "Collapsed")")
                                    .font(.system(size: 11))
                                    .foregroundColor(p.textMuted)
                            }
                            Spacer()
                            Button {
                                editingGroup = group
                                assignAfterCreateAccountId = nil
                                showGroupEditor = true
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.system(size: 13))
                                    .foregroundColor(p.iconGray)
                                    .padding(6)
                            }
                            .buttonStyle(.borderless)

                            Button {
                                deleteGroupTarget = group
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 13))
                                    .foregroundColor(p.iconGray)
                                    .padding(6)
                            }
                            .buttonStyle(.borderless)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                                state.toggleGroupExpanded(group.id)
                            }
                        }
                        .listRowBackground(p.drawerBg)
                    }
                    .onMove { source, destination in
                        state.moveAccountGroups(fromOffsets: source, toOffset: destination)
                    }

                    Button {
                        editingGroup = nil
                        assignAfterCreateAccountId = nil
                        showGroupEditor = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "folder.badge.plus")
                                .foregroundColor(p.blue)
                            Text(zh ? "新建账号分组" : "New Account Group")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(p.blue)
                        }
                    }
                    .listRowBackground(p.drawerBg)
                }

                Section(header: Text(zh ? "账号环境" : "Accounts").font(.caption)) {
                    ForEach(state.filteredAccounts) { acct in
                        let isActive = !state.isBlankStartScreen && acct.id == state.currentAccountId && state.activeMergedPoolId == nil
                        let isStartupDefault = state.startupMode == AccountsStore.startupModeFixedAccount && state.startupAccountId == acct.id
                        HStack(spacing: 10) {
                            AvatarBadgeView(account: acct, size: 36, palette: p)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Text(acct.name)
                                        .font(.system(size: 14, weight: isActive ? .semibold : .regular))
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
                                    if let gName = state.groupName(for: acct.groupId) {
                                        Text(gName)
                                            .font(.system(size: 9, weight: .semibold))
                                            .foregroundColor(p.blue)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Capsule().fill(p.rowActive))
                                            .lineLimit(1)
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
                            Spacer()
                            Button {
                                state.editingAccount = acct
                            } label: {
                                Image(systemName: "gearshape")
                                    .font(.system(size: 14))
                                    .foregroundColor(p.iconGray)
                                    .padding(6)
                            }
                            .buttonStyle(.borderless)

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
                                            state.assignAccountToGroup(accountId: acct.id, groupId: g.id)
                                            state.showToast(zh ? "已移入「\(g.name)」" : "Moved to \"\(g.name)\"")
                                        } label: {
                                            Label(g.name, systemImage: acct.groupId == g.id ? "checkmark.circle.fill" : "folder")
                                        }
                                    }
                                    if acct.groupId != nil {
                                        Divider()
                                        Button {
                                            state.assignAccountToGroup(accountId: acct.id, groupId: nil)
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
                                Divider()
                                Button(zh ? "上移" : "Move Up") { state.reorderAccount(id: acct.id, action: .up) }
                                Button(zh ? "下移" : "Move Down") { state.reorderAccount(id: acct.id, action: .down) }
                                Button(zh ? "置顶" : "Move to Top") { state.reorderAccount(id: acct.id, action: .top) }
                                Button(zh ? "置底" : "Move to Bottom") { state.reorderAccount(id: acct.id, action: .bottom) }
                                Divider()
                                Button(role: .destructive) {
                                    deleteTarget = acct
                                } label: {
                                    Label(zh ? "删除账号" : "Delete", systemImage: "trash")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 14))
                                    .foregroundColor(p.iconGray)
                                    .padding(6)
                            }
                            .buttonStyle(.borderless)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            state.exitMergedPool()
                            state.switchAccount(id: acct.id)
                        }
                        .listRowBackground(isActive ? p.rowActive : p.drawerBg)
                    }
                    .onMove { source, destination in
                        if state.searchQuery.isEmpty {
                            state.moveAccounts(fromOffsets: source, toOffset: destination)
                        }
                    }

                    Button {
                        state.isDrawerOpen = false
                        state.showAddAccountSheet = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.circle.fill")
                                .foregroundColor(p.blue)
                            Text(zh ? "新建隔离账号" : "Add Isolated Account")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(p.blue)
                        }
                    }
                    .listRowBackground(p.drawerBg)
                }

                Section(header: Text(zh ? "联合工作组 / 合并会话" : "Merged Workgroups").font(.caption)) {
                    ForEach(state.pools) { pool in
                        HStack(spacing: 10) {
                            Image(systemName: "person.2.circle.fill")
                                .font(.system(size: 26))
                                .foregroundColor(p.blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pool.name)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(p.textPrimary)
                                Text(zh ? "\(pool.memberAccountIds.count) 个成员 · 周额优先" : "\(pool.memberAccountIds.count) members · Weekly first")
                                    .font(.system(size: 11))
                                    .foregroundColor(p.textMuted)
                            }
                            Spacer()
                            Button {
                                state.editingPool = pool
                                state.showMergedPoolConfig = true
                            } label: {
                                Image(systemName: "gearshape")
                                    .font(.system(size: 14))
                                    .foregroundColor(p.iconGray)
                            }
                            .buttonStyle(.borderless)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            state.activateMergedPool(pool)
                        }
                        .listRowBackground(state.activeMergedPoolId == pool.id ? p.rowActive : p.drawerBg)
                    }

                    Button {
                        state.editingPool = nil
                        state.showMergedPoolConfig = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.square.on.square")
                                .foregroundColor(p.blue)
                            Text(zh ? "新建合并会话组" : "New Merged Pool")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(p.blue)
                        }
                    }
                    .listRowBackground(p.drawerBg)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(p.drawerBg)

            Divider().background(p.line)

            // Bottom module hub bar
            HStack(spacing: 0) {
                drawerToolButton(icon: "checklist", label: zh ? "任务" : "Tasks", palette: p) {
                    state.isDrawerOpen = false
                    state.showTaskBoard = true
                }
                drawerToolButton(icon: "folder.badge.person.crop", label: zh ? "共享区" : "Spaces", palette: p) {
                    state.isDrawerOpen = false
                    state.showSharedSpaces = true
                }
                drawerToolButton(icon: "point.3.connected.trianglepath.dotted", label: zh ? "工作流" : "Flow", palette: p) {
                    state.isDrawerOpen = false
                    state.showWorkflows = true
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
            .padding(.vertical, 8)
            .background(p.railBg)
        }
        .background(p.drawerBg)
        .overlay(alignment: .trailing) {
            Rectangle().fill(p.line).frame(width: 0.5)
        }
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
                        state.expandedGroupIds.insert(created.id)
                    }
                }
                assignAfterCreateAccountId = nil
                editingGroup = nil
            }
        }
    }

    private func drawerToolButton(icon: String, label: String, palette p: ThemePalette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 16))
                    .foregroundColor(p.iconPrimary)
                Text(label)
                    .font(.system(size: 10))
                    .foregroundColor(p.textMuted)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private struct AccountGroupEditorSheet: View {
    let existing: AccountGroup?
    let zh: Bool
    let onSave: (String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var icon: String

    init(existing: AccountGroup?, zh: Bool, onSave: @escaping (String, String) -> Void) {
        self.existing = existing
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
