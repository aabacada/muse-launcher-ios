import SwiftUI
import UniformTypeIdentifiers

/// Local cross-account Shared Space browser (`.musespace.zip` v1 compatible).
public struct SharedSpaceView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var spaces: [SharedSpaceStore.WorkspaceManifest] = []
    @State private var showCreate = false
    @State private var newName = ""
    @State private var selectedAccounts: Set<Int64> = []
    @State private var showImport = false
    @State private var shareURL: URL?
    @State private var showShare = false
    @State private var activeSpace: SharedSpaceStore.WorkspaceManifest?
    @State private var noteTitle = ""
    @State private var noteBody = ""

    public init() {}

    public var body: some View {
        let zh = Strings.isZh(state.languagePref)
        NavigationStack {
            List {
                if spaces.isEmpty {
                    ContentUnavailableView(
                        zh ? "暂无共享项目" : "No Shared Spaces",
                        systemImage: "folder.badge.person.crop",
                        description: Text(zh ? "创建项目后绑定成员账号（创建后锁定不可改），支持导入/导出 .musespace.zip。" : "Create a space bound to locked member accounts, compatible with .musespace.zip.")
                    )
                } else {
                    ForEach(spaces) { ws in
                        Button {
                            activeSpace = ws
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(ws.name).font(.headline).foregroundColor(.primary)
                                Text(zh
                                     ? "绑定成员：\(ws.boundAccountNames.joined(separator: ", ")) · \(ws.artifacts.count) 项"
                                     : "Members: \(ws.boundAccountNames.joined(separator: ", ")) · \(ws.artifacts.count) items")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                try? state.sharedSpaces.deleteWorkspace(id: ws.id)
                                reload()
                            } label: { Label(zh ? "删除" : "Delete", systemImage: "trash") }
                            Button {
                                if let url = try? state.sharedSpaces.exportZip(workspaceId: ws.id) {
                                    shareURL = url
                                    showShare = true
                                }
                            } label: { Label(zh ? "导出" : "Export", systemImage: "square.and.arrow.up") }
                            .tint(state.palette.blue)
                        }
                    }
                }
            }
            .appleFormSurface(palette: state.palette)
            .navigationTitle(zh ? "跨账号共享区" : "Shared Spaces")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(zh ? "导入" : "Import") { showImport = true }
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    Button { showCreate = true } label: { Image(systemName: "plus") }
                    Button(zh ? "完成" : "Done") { dismiss() }
                }
            }
            .onAppear(perform: reload)
            .sheet(isPresented: $showCreate) {
                NavigationStack {
                    Form {
                        TextField(zh ? "项目名称" : "Space Name", text: $newName)
                        Section(header: Text(zh ? "锁定参与账号" : "Lock Member Accounts")) {
                            ForEach(state.accounts) { a in
                                Button {
                                    if selectedAccounts.contains(a.id) { selectedAccounts.remove(a.id) }
                                    else { selectedAccounts.insert(a.id) }
                                } label: {
                                    HStack {
                                        Text(a.name).foregroundColor(.primary)
                                        Spacer()
                                        Image(systemName: selectedAccounts.contains(a.id) ? "checkmark.circle.fill" : "circle")
                                    }
                                }
                            }
                        }
                    }
                    .appleFormSurface(palette: state.palette)
                    .navigationTitle(zh ? "新建共享项目" : "New Space")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button(zh ? "取消" : "Cancel") { showCreate = false } }
                        ToolbarItem(placement: .confirmationAction) {
                            Button(zh ? "创建" : "Create") {
                                let bound = state.accounts.filter { selectedAccounts.contains($0.id) }.map { ($0.id, $0.name) }
                                _ = try? state.sharedSpaces.createWorkspace(name: newName, boundAccounts: bound)
                                newName = ""; showCreate = false; reload()
                            }.disabled(selectedAccounts.isEmpty)
                        }
                    }
                }
                .appleSheetChrome(palette: state.palette)
            }
            .sheet(item: $activeSpace) { ws in
                NavigationStack {
                    List {
                        Section(header: Text(zh ? "添加共享笔记" : "Add Note")) {
                            TextField(zh ? "标题" : "Title", text: $noteTitle)
                            TextField(zh ? "内容" : "Content", text: $noteBody, axis: .vertical).lineLimit(3...6)
                            Button(zh ? "保存到共享区" : "Save Note") {
                                let cur = state.currentAccount
                                _ = try? state.sharedSpaces.addNote(workspaceId: ws.id, title: noteTitle, content: noteBody, sourceAccountId: cur?.id ?? 0, sourceAccountName: cur?.name ?? "Muse")
                                noteTitle = ""; noteBody = ""; reload()
                                activeSpace = try? state.sharedSpaces.loadManifest(workspaceId: ws.id)
                            }.disabled(noteBody.isEmpty)
                        }
                        Section(header: Text(zh ? "共享产物 (\(ws.artifacts.count))" : "Artifacts (\(ws.artifacts.count))")) {
                            ForEach(ws.artifacts) { item in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.fileName).font(.subheadline.weight(.medium))
                                    Text("\(item.sourceAccountName) · \(item.summary)").font(.caption).foregroundColor(.secondary).lineLimit(2)
                                }
                            }
                        }
                    }
                    .appleFormSurface(palette: state.palette)
                    .navigationTitle(ws.name)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(zh ? "关闭" : "Close") { activeSpace = nil }
                        }
                    }
                }
                .appleSheetChrome(palette: state.palette)
            }
            .fileImporter(isPresented: $showImport, allowedContentTypes: [.zip]) { res in
                if case .success(let url) = res {
                    let acc = url.startAccessingSecurityScopedResource()
                    defer { if acc { url.stopAccessingSecurityScopedResource() } }
                    _ = try? state.sharedSpaces.importZip(url)
                    reload()
                }
            }
            .sheet(isPresented: $showShare) {
                if let shareURL { ActivityShareSheet(items: [shareURL]) }
            }
        }
    }

    private func reload() {
        spaces = state.sharedSpaces.listWorkspaces()
    }
}

/// Deterministic multi-account DAG Workflow runner (`workflow.json` v1 compatible).
public struct WorkflowView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var items: [WorkflowEngine.WorkflowState] = []
    @State private var showCreate = false
    @State private var newName = ""
    @State private var activeWorkflow: WorkflowEngine.WorkflowState?

    public init() {}

    public var body: some View {
        let zh = Strings.isZh(state.languagePref)
        NavigationStack {
            List {
                if items.isEmpty {
                    ContentUnavailableView(
                        zh ? "暂无联合工作流" : "No Workflows",
                        systemImage: "point.3.connected.trianglepath.dotted",
                        description: Text(zh ? "创建多账号有向无环图 (DAG) 工作流并按依赖顺序调度执行。" : "Create multi-account DAG workflows compatible with workflow.json v1.")
                    )
                } else {
                    ForEach(items) { wf in
                        Button { activeWorkflow = wf } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(wf.name).font(.headline).foregroundColor(.primary)
                                Text(zh ? "\(wf.nodes.count) 个节点" : "\(wf.nodes.count) nodes").font(.caption).foregroundColor(.secondary)
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                state.workflows.delete(id: wf.id)
                                reload()
                            } label: { Label(zh ? "删除" : "Delete", systemImage: "trash") }
                        }
                    }
                }
            }
            .appleFormSurface(palette: state.palette)
            .navigationTitle(zh ? "联合工作流" : "Workflows")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .confirmationAction) {
                    Button { showCreate = true } label: { Image(systemName: "plus") }
                    Button(zh ? "完成" : "Done") { dismiss() }
                }
            }
            .onAppear(perform: reload)
            .alert(zh ? "新建示例工作流" : "New Workflow", isPresented: $showCreate) {
                TextField(zh ? "工作流名称" : "Workflow Name", text: $newName)
                Button(zh ? "创建" : "Create") {
                    let nodes = [
                        WorkflowEngine.WorkflowNode(nodeId: "n1", title: zh ? "需求拆解与调研" : "Research & Spec", status: .ready),
                        WorkflowEngine.WorkflowNode(nodeId: "n2", title: zh ? "方案生成" : "Draft Solution", deps: ["n1"], criticRequired: true),
                        WorkflowEngine.WorkflowNode(nodeId: "n3", title: zh ? "最终汇总" : "Final Synthesis", deps: ["n2"])
                    ]
                    let wf = WorkflowEngine.WorkflowState(name: newName.isEmpty ? "Muse DAG" : newName, nodes: nodes)
                    state.workflows.save(wf)
                    newName = ""; reload()
                }
                Button(zh ? "取消" : "Cancel", role: .cancel) {}
            }
            .sheet(item: $activeWorkflow) { wf in
                WorkflowDetailView(workflow: wf) {
                    reload()
                }
                .environmentObject(state)
                .appleSheetChrome(palette: state.palette)
            }
        }
    }

    private func reload() {
        items = state.workflows.listWorkflows()
    }
}

private struct WorkflowDetailView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State var workflow: WorkflowEngine.WorkflowState
    let onSaved: () -> Void

    var body: some View {
        let zh = Strings.isZh(state.languagePref)
        NavigationStack {
            List {
                ForEach(workflow.nodes) { node in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(node.title).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(node.status.rawValue).font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(state.palette.rowActive)).foregroundColor(state.palette.blue)
                        }
                        if node.status == .ready || node.status == .rework {
                            Button(zh ? "分派到当前账号执行" : "Dispatch to Active Account") {
                                _ = state.workflows.dispatchNode(state: &workflow, nodeId: node.nodeId, accountId: state.currentAccountId)
                                state.workflows.save(workflow); onSaved()
                            }.font(.caption)
                        } else if node.status == .running {
                            Button(zh ? "标记执行完成" : "Mark Completed") {
                                _ = state.workflows.submitL1Result(state: &workflow, nodeId: node.nodeId, success: true, summary: "Done by \(state.accountName(state.currentAccountId))")
                                state.workflows.save(workflow); onSaved()
                            }.font(.caption)
                        } else if node.status == .verifying {
                            HStack(spacing: 12) {
                                Button(zh ? "审核通过" : "Approve") {
                                    _ = state.workflows.submitCriticVerdict(state: &workflow, nodeId: node.nodeId, approved: true)
                                    state.workflows.save(workflow); onSaved()
                                }.font(.caption)
                                Button(zh ? "退回返工" : "Rework", role: .destructive) {
                                    _ = state.workflows.submitCriticVerdict(state: &workflow, nodeId: node.nodeId, approved: false, notes: "Needs revision")
                                    state.workflows.save(workflow); onSaved()
                                }.font(.caption)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .appleFormSurface(palette: state.palette)
            .navigationTitle(workflow.name)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(zh ? "完成" : "Done") { dismiss() }
                }
            }
        }
    }
}
