import SwiftUI

/// Create / edit Merged Account Pool (joint workgroup) sheet.
public struct MergedPoolConfigView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    let existing: MergedPoolStore.MergedAccountPool?
    @State private var name: String = ""
    @State private var selectedIds: Set<Int64> = []
    @State private var autoHandoff = true
    @State private var heavyMediaSticky = true

    public init(existing: MergedPoolStore.MergedAccountPool?) {
        self.existing = existing
    }

    public var body: some View {
        let zh = Strings.isZh(state.languagePref)
        NavigationStack {
            Form {
                Section(header: Text(zh ? "工作组信息" : "Workgroup Info")) {
                    TextField(zh ? "工作组名称" : "Workgroup Name", text: $name)
                    Toggle(zh ? "周额耗尽自动无感切号" : "Auto-handoff on weekly quota exhaustion", isOn: $autoHandoff)
                        .tint(state.palette.green)
                    Toggle(zh ? "大媒体粘性会话" : "Heavy media sticky session", isOn: $heavyMediaSticky)
                        .tint(state.palette.green)
                }

                Section(header: Text(zh ? "选择成员账号（至少 2 个推荐）" : "Member Accounts")) {
                    ForEach(state.accounts) { acct in
                        Button {
                            if selectedIds.contains(acct.id) { selectedIds.remove(acct.id) }
                            else { selectedIds.insert(acct.id) }
                        } label: {
                            HStack {
                                AvatarBadgeView(account: acct, size: 30, palette: state.palette)
                                Text(acct.name).foregroundColor(.primary)
                                Spacer()
                                Image(systemName: selectedIds.contains(acct.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(selectedIds.contains(acct.id) ? state.palette.blue : .secondary)
                            }
                        }
                    }
                }

                if let existing {
                    Section {
                        Button(zh ? "删除此联合工作组" : "Delete Workgroup", role: .destructive) {
                            state.mergedPools.deletePool(id: existing.id)
                            if state.activeMergedPoolId == existing.id { state.exitMergedPool() }
                            state.refreshPools()
                            dismiss()
                        }
                    }
                }
            }
            .appleFormSurface(palette: state.palette)
            .navigationTitle(existing == nil ? (zh ? "新建联合工作组" : "New Workgroup") : (zh ? "编辑联合工作组" : "Edit Workgroup"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(zh ? "取消" : "Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(zh ? "保存" : "Save") {
                        save()
                    }
                    .disabled(selectedIds.isEmpty)
                }
            }
            .onAppear {
                if let existing {
                    name = existing.name
                    selectedIds = Set(existing.memberAccountIds)
                    autoHandoff = existing.autoHandoffOnQuota
                    heavyMediaSticky = existing.heavyMediaSticky
                } else {
                    name = zh ? "联合工作组" : "Workgroup"
                    selectedIds = Set(state.accounts.prefix(2).map(\.id))
                }
            }
        }
    }

    private func save() {
        let orderedMembers = state.accounts.map(\.id).filter { selectedIds.contains($0) }
        if var pool = existing {
            pool.name = name.isEmpty ? pool.name : name
            pool.memberAccountIds = orderedMembers
            pool.autoHandoffOnQuota = autoHandoff
            pool.heavyMediaSticky = heavyMediaSticky
            state.mergedPools.updatePool(pool)
        } else {
            let pool = state.mergedPools.createPool(name: name.isEmpty ? "Workgroup" : name, memberAccountIds: orderedMembers)
            state.activateMergedPool(pool)
        }
        state.refreshPools()
        dismiss()
    }
}

/// Unified native conversation list for the active Merged Pool.
public struct MergedPoolThreadsSheet: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    public let pool: MergedPoolStore.MergedAccountPool

    public init(pool: MergedPoolStore.MergedAccountPool) {
        self.pool = pool
    }

    public var body: some View {
        let zh = Strings.isZh(state.languagePref)
        NavigationStack {
            List {
                Button {
                    state.switchAccount(id: state.currentAccountId, targetURL: MergedPoolBridgeHelper.newThreadURL)
                    dismiss()
                } label: {
                    Label(zh ? "新建统一对话 / 旁聊" : "New Unified Thread", systemImage: "plus.bubble.fill")
                        .foregroundColor(state.palette.blue)
                }

                ForEach(pool.threads) { t in
                    Button {
                        if t.unavailableReason.isEmpty {
                            state.switchAccount(id: t.ownerAccountId, targetURL: "https://muse.ai\(t.path)")
                            dismiss()
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(t.title)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(t.unavailableReason.isEmpty ? .primary : .secondary)
                                    .lineLimit(1)
                                Spacer()
                                if !t.unavailableReason.isEmpty {
                                    Text(MergedPoolBridgeHelper.unavailableBadgeLabel(reason: t.unavailableReason, chinese: zh))
                                        .font(.caption2)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Color.orange.opacity(0.18)))
                                        .foregroundColor(.orange)
                                }
                            }
                            Text("\(state.accountName(t.ownerAccountId)) · \(t.path)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .appleFormSurface(palette: state.palette)
            .navigationTitle(pool.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(zh ? "关闭" : "Close") { dismiss() }
                }
            }
        }
    }
}
