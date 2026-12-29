import SwiftUI

/// Cross-account task board sheet showing Running / Needs Review / Completed conversations.
public struct TaskBoardSheetView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    public init() {}

    public var body: some View {
        let zh = Strings.isZh(state.languagePref)
        NavigationStack {
            Group {
                if !state.store.taskBoardEnabled {
                    ContentUnavailableView(
                        zh ? "任务面板已关闭" : "Task Board Disabled",
                        systemImage: "checklist",
                        description: Text(zh ? "可在「全局设置」中开启跨账号主任务面板。" : "Enable Cross-Account Task Board in Global Settings.")
                    )
                } else if state.tasks.isEmpty {
                    ContentUnavailableView(
                        zh ? "暂无活跃任务" : "No Active Tasks",
                        systemImage: "checkmark.circle",
                        description: Text(zh ? "各账号发起的对话任务将自动汇总于此。" : "Active tasks across your accounts will appear here.")
                    )
                } else {
                    List {
                        ForEach(state.tasks) { item in
                            Button {
                                state.switchAccount(id: item.accountId, targetURL: item.url)
                                state.taskBoard.removeTask(key: item.key)
                                state.refreshTasks()
                                dismiss()
                            } label: {
                                HStack(spacing: 10) {
                                    Circle()
                                        .fill(badgeColor(item.state))
                                        .frame(width: 9, height: 9)
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack {
                                            Text(item.title)
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundColor(.primary)
                                                .lineLimit(1)
                                            Spacer()
                                            Text(stateLabel(item.state, zh: zh))
                                                .font(.caption2.weight(.semibold))
                                                .foregroundColor(badgeColor(item.state))
                                        }
                                        Text("\(state.accountName(item.accountId)) · \(item.summary)")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                            .lineLimit(2)
                                    }
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    state.taskBoard.removeTask(key: item.key)
                                    state.refreshTasks()
                                } label: {
                                    Label(zh ? "移除" : "Remove", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .appleFormSurface(palette: state.palette)
                }
            }
            .background(state.palette.style == .classicDefault ? Color.clear : state.palette.bg)
            .navigationTitle(zh ? "跨账号任务面板" : "Task Board")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !state.tasks.isEmpty {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(zh ? "清空" : "Clear") {
                            state.taskBoard.clearAll()
                            state.refreshTasks()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(zh ? "完成" : "Done") { dismiss() }
                }
            }
        }
    }

    private func badgeColor(_ st: TaskBoardStore.State) -> Color {
        switch st {
        case .running: return state.palette.blue
        case .needsReview: return .orange
        case .completed: return .green
        }
    }

    private func stateLabel(_ st: TaskBoardStore.State, zh: Bool) -> String {
        switch st {
        case .running: return zh ? "进行中" : "Running"
        case .needsReview: return zh ? "待审核" : "Review"
        case .completed: return zh ? "已完成" : "Done"
        }
    }
}
