import SwiftUI

/// Slide-out account drawer with real-time search (name + tags), drag reorder,
/// reorder menu (Up/Down/Top/Bottom), double-confirm delete, merged pools, and module hub.
public struct AccountDrawerView: View {
    @EnvironmentObject private var state: AppState
    @State private var deleteTarget: Account?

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

            // Accounts & Merged Pools list
            List {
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
