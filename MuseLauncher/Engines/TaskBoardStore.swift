import Foundation

/// Cross-account task board state store matching upstream `TaskBoardStore.java`.
public final class TaskBoardStore {
    public static let maxTasks = 50
    private static let homeToChatMigrationWindowMs: Int64 = 15_000

    public enum State: String, Codable {
        case running = "running"
        case needsReview = "needs_review"
        case completed = "completed"

        public var rank: Int {
            switch self {
            case .running: return 0
            case .needsReview: return 1
            case .completed: return 2
            }
        }
    }

    public struct TaskBrief: Identifiable, Equatable, Codable {
        public var id: String { key }
        public let key: String
        public let accountId: Int64
        public var url: String
        public var title: String
        public var summary: String
        public var state: State
        public var updatedAtMs: Int64
        public var createdAtMs: Int64
    }

    public struct ParsedTaskEvent: Equatable {
        public let type: String
        public let url: String
        public let title: String
        public let summary: String
    }

    private var tasks: [String: TaskBrief] = [:]

    public init() {}

    public static func parseEventJSON(_ json: String?) -> ParsedTaskEvent? {
        guard let json, json.count <= 16_384,
              let data = json.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        let type = ((o["type"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard type == "running" || type == "needs_review" || type == "completed" || type == "heartbeat" || type == "clear" else {
            return nil
        }
        let url = ((o["url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let title = ((o["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = ((o["summary"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return ParsedTaskEvent(type: type, url: url, title: title, summary: summary)
    }

    public static func canonicalTaskKey(accountId: Int64, url: String) -> String {
        let normalized = normalizePath(url)
        return "\(accountId)|\(normalized)"
    }

    public static func normalizePath(_ url: String) -> String {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "/" }
        if let comps = URLComponents(string: trimmed) {
            var p = comps.path
            if p.isEmpty { p = "/" }
            if p.count > 1 && p.hasSuffix("/") { p.removeLast() }
            return p
        }
        return "/"
    }

    @discardableResult
    public func reportEvent(
        accountId: Int64,
        type: String,
        url: String,
        title: String,
        summary: String,
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) -> Bool {
        if type == "clear" {
            let key = Self.canonicalTaskKey(accountId: accountId, url: url)
            return tasks.removeValue(forKey: key) != nil
        }

        let normPath = Self.normalizePath(url)
        let key = "\(accountId)|\(normPath)"

        // Migrate temporary "/" home task to concrete "/chat/..." or "/thread/..." path within 15s window.
        if normPath != "/" {
            let homeKey = "\(accountId)|/"
            if let homeTask = tasks[homeKey], (nowMs - homeTask.updatedAtMs) <= Self.homeToChatMigrationWindowMs {
                tasks.removeValue(forKey: homeKey)
                if tasks[key] == nil {
                    tasks[key] = TaskBrief(
                        key: key,
                        accountId: accountId,
                        url: url.isEmpty ? MuseUrlHelper.startURL : url,
                        title: title.isEmpty ? homeTask.title : title,
                        summary: summary.isEmpty ? homeTask.summary : summary,
                        state: homeTask.state,
                        updatedAtMs: nowMs,
                        createdAtMs: homeTask.createdAtMs
                    )
                }
            }
        }

        let newState: State
        switch type {
        case "running": newState = .running
        case "needs_review": newState = .needsReview
        case "completed": newState = .completed
        case "heartbeat":
            if var existing = tasks[key] {
                existing.updatedAtMs = nowMs
                if !title.isEmpty { existing.title = title }
                if !summary.isEmpty { existing.summary = summary }
                tasks[key] = existing
                return false
            }
            return false
        default:
            return false
        }

        if var existing = tasks[key] {
            let changed = existing.state != newState
                || (!title.isEmpty && existing.title != title)
                || (!summary.isEmpty && existing.summary != summary)
            existing.state = newState
            if !url.isEmpty { existing.url = url }
            if !title.isEmpty { existing.title = truncate(title, max: 60) }
            if !summary.isEmpty { existing.summary = truncate(summary, max: 140) }
            existing.updatedAtMs = nowMs
            tasks[key] = existing
            return changed
        }

        tasks[key] = TaskBrief(
            key: key,
            accountId: accountId,
            url: url.isEmpty ? MuseUrlHelper.startURL : url,
            title: truncate(title.isEmpty ? "Muse Task" : title, max: 60),
            summary: truncate(summary, max: 140),
            state: newState,
            updatedAtMs: nowMs,
            createdAtMs: nowMs
        )
        pruneIfNeeded()
        return true
    }

    public func removeTask(key: String) {
        tasks.removeValue(forKey: key)
    }

    public func removeTasks(forAccountId accountId: Int64) {
        tasks = tasks.filter { $0.value.accountId != accountId }
    }

    public func clearAll() {
        tasks.removeAll()
    }

    public func listSorted() -> [TaskBrief] {
        tasks.values.sorted { a, b in
            if a.state.rank != b.state.rank { return a.state.rank < b.state.rank }
            return a.updatedAtMs > b.updatedAtMs
        }
    }

    public var count: Int { tasks.count }
    public var activeCount: Int { tasks.values.filter { $0.state != .completed }.count }

    private func pruneIfNeeded() {
        guard tasks.count > Self.maxTasks else { return }
        let sorted = tasks.values.sorted { a, b in
            if a.state == .completed && b.state != .completed { return true }
            if a.state != .completed && b.state == .completed { return false }
            return a.updatedAtMs < b.updatedAtMs
        }
        let dropCount = tasks.count - Self.maxTasks
        for i in 0..<dropCount {
            tasks.removeValue(forKey: sorted[i].key)
        }
    }

    private func truncate(_ s: String, max: Int) -> String {
        guard s.count > max else { return s }
        return String(s.prefix(max)) + "…"
    }
}
