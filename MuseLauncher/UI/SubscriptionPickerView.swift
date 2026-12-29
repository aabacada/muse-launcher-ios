import SwiftUI

/// Persistent subscription pool manager & node picker with 5-way concurrent
/// real `sing-box` health-check filtering and cross-account occupancy badges.
public struct SubscriptionPickerView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    public let currentAccountId: Int64?
    public let onSelect: ((SubscriptionNode, ProxyHelper.HealthCheckResult?) -> Void)?

    @State private var selectedSubId: String? = nil // nil = All
    @State private var searchText = ""
    @State private var onlyAvailable = false
    @State private var onlyUnassigned = false

    @State private var showAddSheet = false
    @State private var newSubName = ""
    @State private var newSubURL = ""
    @State private var newSubForceDirect = false
    @State private var deleteSubTarget: ProxySubscription?

    @State private var refreshingSubId: String?
    @State private var statusBanner: String?
    @State private var statusIsError = false

    @State private var testResults: [String: ProxyHelper.HealthCheckResult] = [:]
    @State private var testingNodeIds: Set<String> = []
    @State private var batchTask: Task<Void, Never>?
    @State private var batchDone = 0
    @State private var batchTotal = 0
    @State private var batchPass = 0

    public init(
        currentAccountId: Int64? = nil,
        onSelect: ((SubscriptionNode, ProxyHelper.HealthCheckResult?) -> Void)? = nil
    ) {
        self.currentAccountId = currentAccountId
        self.onSelect = onSelect
    }

    public var body: some View {
        let zh = Strings.isZh(state.languagePref)
        NavigationStack {
            VStack(spacing: 0) {
                subscriptionBar(zh: zh)
                filterBar(zh: zh)

                if let banner = statusBanner {
                    HStack(spacing: 6) {
                        Image(systemName: statusIsError ? "exclamationmark.triangle.fill" : "info.circle.fill")
                            .foregroundColor(statusIsError ? .red : state.palette.blue)
                        Text(banner).font(.caption).foregroundColor(statusIsError ? .red : .primary)
                        Spacer()
                        Button { statusBanner = nil } label: {
                            Image(systemName: "xmark").font(.caption2).foregroundColor(.secondary)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(statusIsError ? Color.red.opacity(0.08) : state.palette.rowActive)
                }

                if batchTask != nil {
                    HStack(spacing: 10) {
                        ProgressView(value: Double(batchDone), total: Double(max(1, batchTotal)))
                        Text(zh ? "已测 \(batchDone)/\(batchTotal) · 可用 \(batchPass)" : "\(batchDone)/\(batchTotal) · OK \(batchPass)")
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                }

                if displayedNodes.isEmpty {
                    Spacer()
                    ContentUnavailableView(
                        state.subscriptionList.isEmpty
                            ? (zh ? "尚未添加订阅" : "No Subscriptions")
                            : (zh ? "无匹配节点" : "No Matching Nodes"),
                        systemImage: "network",
                        description: Text(
                            state.subscriptionList.isEmpty
                                ? (zh ? "点击右上角 + 添加订阅链接，自动解析并并发测活筛选可用节点。" : "Tap + to add a subscription link and filter working nodes.")
                                : (zh ? "可调整筛选条件或刷新订阅。" : "Adjust filters or refresh your subscription.")
                        )
                    )
                    Spacer()
                } else {
                    List(displayedNodes) { node in
                        nodeRow(node, zh: zh)
                    }
                    .listStyle(.plain)
                    .appleFormSurface(palette: state.palette)
                }
            }
            .background(state.palette.style == .classicDefault ? Color.clear : state.palette.bg)
            .navigationTitle(onSelect != nil ? (zh ? "从订阅选节点" : "Pick Node") : (zh ? "代理订阅管理" : "Subscriptions"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(zh ? "关闭" : "Close") {
                        batchTask?.cancel()
                        dismiss()
                    }
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    if batchTask != nil {
                        Button(zh ? "停止" : "Stop") {
                            batchTask?.cancel()
                            batchTask = nil
                        }
                        .foregroundColor(.red)
                    } else if !displayedNodes.isEmpty {
                        Button(zh ? "一键测活" : "Test All") {
                            startBatchTest()
                        }
                    }
                    Button { showAddSheet = true } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .onAppear {
                state.refreshSubscriptions()
            }
            .onDisappear {
                batchTask?.cancel()
            }
            .sheet(isPresented: $showAddSheet) {
                addSubscriptionSheet(zh: zh)
                    .appleSheetChrome(palette: state.palette)
            }
            .confirmationDialog(
                zh ? "删除订阅「\(deleteSubTarget?.name ?? "")」？" : "Delete \"\(deleteSubTarget?.name ?? "")\"?",
                isPresented: Binding(get: { deleteSubTarget != nil }, set: { if !$0 { deleteSubTarget = nil } }),
                titleVisibility: .visible
            ) {
                Button(zh ? "确认删除" : "Delete", role: .destructive) {
                    if let target = deleteSubTarget {
                        state.subscriptions.deleteSubscription(id: target.id)
                        if selectedSubId == target.id { selectedSubId = nil }
                        state.refreshSubscriptions()
                    }
                    deleteSubTarget = nil
                }
                Button(zh ? "取消" : "Cancel", role: .cancel) { deleteSubTarget = nil }
            }
        }
    }

    private func subscriptionBar(zh: Bool) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(title: zh ? "全部 (\(allRawNodes.count))" : "All (\(allRawNodes.count))", active: selectedSubId == nil) {
                    selectedSubId = nil
                }
                ForEach(state.subscriptionList) { sub in
                    HStack(spacing: 4) {
                        Button {
                            selectedSubId = sub.id
                        } label: {
                            HStack(spacing: 4) {
                                Text(sub.name)
                                    .font(.caption.weight(.semibold))
                                Text("\(sub.nodes.count)")
                                    .font(.caption2)
                                    .opacity(0.75)
                            }
                        }
                        if refreshingSubId == sub.id {
                            ProgressView().scaleEffect(0.6)
                        } else {
                            Menu {
                                Button {
                                    Task { await refresh(sub) }
                                } label: {
                                    Label(zh ? "刷新节点" : "Refresh", systemImage: "arrow.clockwise")
                                }
                                Button(role: .destructive) {
                                    deleteSubTarget = sub
                                } label: {
                                    Label(zh ? "删除订阅" : "Delete", systemImage: "trash")
                                }
                            } label: {
                                Image(systemName: "chevron.down.circle.fill")
                                    .font(.caption2)
                                    .opacity(0.7)
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(selectedSubId == sub.id ? state.palette.blue : state.palette.fillTertiary))
                    .foregroundColor(selectedSubId == sub.id ? state.palette.accentText : state.palette.textPrimary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(state.palette.drawerBg)
    }

    private func filterBar(zh: Bool) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(.secondary).font(.caption)
                TextField(zh ? "搜索名称、地区或协议 (vless/trojan/anytls)" : "Search name, region, or protocol", text: $searchText)
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: state.palette.controlRadius, style: .continuous)
                    .fill(state.palette.style == .classicDefault ? state.palette.inputBg : state.palette.fillTertiary)
            )
            .overlay(
                RoundedRectangle(cornerRadius: state.palette.controlRadius, style: .continuous)
                    .stroke(state.palette.line, lineWidth: state.palette.style == .classicDefault ? 1 : 0)
            )

            HStack(spacing: 12) {
                Toggle(zh ? "仅看可用" : "Working only", isOn: $onlyAvailable)
                    .toggleStyle(.button)
                    .font(.caption.weight(.medium))
                    .controlSize(.small)
                Toggle(zh ? "仅看未分配" : "Unassigned only", isOn: $onlyUnassigned)
                    .toggleStyle(.button)
                    .font(.caption.weight(.medium))
                    .controlSize(.small)
                Spacer()
                if let activeSub = state.subscriptionList.first(where: { $0.id == selectedSubId }) {
                    Button {
                        Task { await refresh(activeSub) }
                    } label: {
                        Label(zh ? "刷新" : "Refresh", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                    }
                    .disabled(refreshingSubId != nil)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .background(state.palette.drawerBg)
        .overlay(alignment: .bottom) { Rectangle().fill(state.palette.line).frame(height: 0.5) }
    }

    private func nodeRow(_ node: SubscriptionNode, zh: Bool) -> some View {
        let res = testResults[node.id]
        let usedNames = usedByOtherAccounts(for: node)
        let isTesting = testingNodeIds.contains(node.id)

        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(node.name)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                    if !usedNames.isEmpty {
                        Text(zh ? "已用: \(usedNames.joined(separator: ","))" : "Used: \(usedNames.joined(separator: ","))")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.orange.opacity(0.16)))
                            .foregroundColor(.orange)
                            .lineLimit(1)
                    }
                }
                Text(node.subtitle)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)

                if let res {
                    HStack(spacing: 5) {
                        Image(systemName: res.success ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(.caption2)
                            .foregroundColor(res.success ? .green : .red)
                        Text(res.summary)
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(res.success ? .green : .red)
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            if isTesting {
                ProgressView().scaleEffect(0.75)
            } else {
                Button(zh ? "测" : "Test") {
                    Task { await testSingleNode(node) }
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            if let onSelect {
                Button(zh ? "选用" : "Use") {
                    onSelect(node, res)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
            }
        }
        .padding(.vertical, 2)
    }

    private func chip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(active ? state.palette.blue : state.palette.fillTertiary))
                .foregroundColor(active ? state.palette.accentText : state.palette.textPrimary)
        }
    }

    private func addSubscriptionSheet(zh: Bool) -> some View {
        NavigationStack {
            Form {
                Section(header: Text(zh ? "订阅信息" : "Subscription")) {
                    TextField(zh ? "名称（可选，如：主力机场）" : "Name (optional)", text: $newSubName)
                    TextField("https://...", text: $newSubURL, axis: .vertical)
                        .lineLimit(1...3)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Button {
                        if let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !clip.isEmpty {
                            newSubURL = clip
                        }
                    } label: {
                        Label(zh ? "粘贴剪贴板链接" : "Paste from Clipboard", systemImage: "doc.on.clipboard")
                    }
                    Toggle(zh ? "强制直连拉取（不借用当前账号代理）" : "Force direct fetch", isOn: $newSubForceDirect)
                        .tint(state.palette.green)
                }
            }
            .appleFormSurface(palette: state.palette)
            .navigationTitle(zh ? "添加订阅链接" : "Add Subscription")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(zh ? "取消" : "Cancel") { showAddSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(zh ? "添加并拉取" : "Add & Fetch") {
                        let url = newSubURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        let sub = state.subscriptions.addSubscription(name: newSubName, url: url, forceDirect: newSubForceDirect)
                        state.refreshSubscriptions()
                        selectedSubId = sub.id
                        newSubName = ""; newSubURL = ""; newSubForceDirect = false
                        showAddSheet = false
                        Task { await refresh(sub) }
                    }
                    .disabled(newSubURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private var allRawNodes: [SubscriptionNode] {
        let sourceSubs = selectedSubId == nil
            ? state.subscriptionList
            : state.subscriptionList.filter { $0.id == selectedSubId }
        var seen = Set<String>()
        var out: [SubscriptionNode] = []
        for s in sourceSubs {
            for n in s.nodes where seen.insert(n.rawProxy).inserted {
                out.append(n)
            }
        }
        return out
    }

    private var displayedNodes: [SubscriptionNode] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var list = allRawNodes.filter { n in
            if !q.isEmpty {
                let hay = "\(n.name) \(n.subtitle) \(n.protocolLabel) \(n.server)".lowercased()
                if !hay.contains(q) { return false }
            }
            if onlyAvailable && testResults[n.id]?.success != true { return false }
            if onlyUnassigned && !usedByOtherAccounts(for: n).isEmpty { return false }
            return true
        }
        list.sort { a, b in
            let ra = testResults[a.id]
            let rb = testResults[b.id]
            let rankA = ra == nil ? 1 : (ra!.success ? 0 : 2)
            let rankB = rb == nil ? 1 : (rb!.success ? 0 : 2)
            if rankA != rankB { return rankA < rankB }
            if rankA == 0 { return (ra?.latencyMs ?? Int.max) < (rb?.latencyMs ?? Int.max) }
            return a.name < b.name
        }
        return list
    }

    private func usedByOtherAccounts(for node: SubscriptionNode) -> [String] {
        state.accounts.compactMap { acct in
            if let cur = currentAccountId, acct.id == cur { return nil }
            let trimmed = acct.proxy.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            if trimmed == node.rawProxy { return acct.name }
            if ProxyNodeParser.isTunnelProxy(trimmed),
               case .success(let parsed) = ProxyNodeParser.parse(trimmed) {
                let fp = "\(parsed.protocolLabel.lowercased())|\(parsed.server.lowercased())|\(parsed.port)"
                if fp == node.fingerprint { return acct.name }
            }
            return nil
        }
    }

    private func refresh(_ sub: ProxySubscription) async {
        refreshingSubId = sub.id
        statusBanner = nil
        defer { refreshingSubId = nil }
        let zh = Strings.isZh(state.languagePref)
        do {
            let count = try await state.subscriptions.refreshSubscription(
                id: sub.id,
                proxy: state.currentAccount?.proxy,
                accountId: state.currentAccount?.id
            )
            state.refreshSubscriptions()
            statusIsError = false
            statusBanner = zh ? "「\(sub.name)」刷新成功，共 \(count) 个节点" : "Refreshed \"\(sub.name)\": \(count) nodes"
        } catch {
            statusIsError = true
            statusBanner = zh ? "刷新失败：\(error.localizedDescription)" : "Refresh failed: \(error.localizedDescription)"
        }
    }

    private func testSingleNode(_ node: SubscriptionNode) async {
        testingNodeIds.insert(node.id)
        defer { testingNodeIds.remove(node.id) }
        let res = await ProxyHelper.testProxy(node.rawProxy, timeout: 8)
        testResults[node.id] = res
    }

    private func startBatchTest() {
        let targets = displayedNodes
        guard !targets.isEmpty else { return }
        batchTask?.cancel()
        batchDone = 0
        batchTotal = targets.count
        batchPass = 0

        batchTask = Task {
            let maxConcurrency = 5
            var index = 0
            await withTaskGroup(of: (String, ProxyHelper.HealthCheckResult).self) { group in
                while index < min(maxConcurrency, targets.count) {
                    let node = targets[index]
                    index += 1
                    testingNodeIds.insert(node.id)
                    group.addTask {
                        let res = await ProxyHelper.testProxy(node.rawProxy, timeout: 8)
                        return (node.id, res)
                    }
                }
                for await (nodeId, res) in group {
                    testingNodeIds.remove(nodeId)
                    testResults[nodeId] = res
                    batchDone += 1
                    if res.success { batchPass += 1 }
                    if Task.isCancelled {
                        group.cancelAll()
                        break
                    }
                    if index < targets.count {
                        let nextNode = targets[index]
                        index += 1
                        testingNodeIds.insert(nextNode.id)
                        group.addTask {
                            let r = await ProxyHelper.testProxy(nextNode.rawProxy, timeout: 8)
                            return (nextNode.id, r)
                        }
                    }
                }
            }
            testingNodeIds.removeAll()
            batchTask = nil
        }
    }
}
