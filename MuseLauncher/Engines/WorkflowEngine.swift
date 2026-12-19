import Foundation

/// Deterministic multi-account DAG workflow engine compatible with `workflow.json` v1
/// shared across Android & Windows Muse Launcher.
public final class WorkflowEngine {
    public static let currentSchemaVersion = 1
    public static let maxNodesPerDAG = 30
    public static let maxL1InlineRetries = 2
    public static let defaultLeaseMs: Int64 = 30 * 60 * 1000
    public static let defaultCooldownMs: Int64 = 12 * 60 * 60 * 1000

    public enum NodeStatus: String, Codable {
        case pending = "PENDING"
        case ready = "READY"
        case running = "RUNNING"
        case verifying = "VERIFYING"
        case rework = "REWORK"
        case committed = "COMMITTED"
        case failed = "FAILED"
    }

    public struct AccountCapabilityProfile: Codable, Equatable {
        public var accountId: Int64
        public var capabilities: [String]
        public var capabilityCooldowns: [String: Int64]

        public init(accountId: Int64, capabilities: [String] = [], capabilityCooldowns: [String: Int64] = [:]) {
            self.accountId = accountId
            self.capabilities = capabilities
            self.capabilityCooldowns = capabilityCooldowns
        }
    }

    public struct WorkflowNode: Codable, Equatable, Identifiable {
        public var id: String { nodeId }
        public let nodeId: String
        public var title: String
        public var deps: [String]
        public var requiredCaps: [String]
        public var instructions: String
        public var requiredFields: [String]
        public var acceptanceCriteria: [String]
        public var minArtifacts: Int
        public var criticRequired: Bool
        public var status: NodeStatus
        public var assignedAccountId: Int64?
        public var criticAccountId: Int64?
        public var attempt: Int
        public var l1Retries: Int
        public var leaseExpiresAtMs: Int64
        public var lastOutputSummary: String
        public var lastError: String

        public init(
            nodeId: String,
            title: String,
            deps: [String] = [],
            requiredCaps: [String] = [],
            instructions: String = "",
            requiredFields: [String] = [],
            acceptanceCriteria: [String] = [],
            minArtifacts: Int = 0,
            criticRequired: Bool = false,
            status: NodeStatus = .pending
        ) {
            self.nodeId = nodeId
            self.title = title
            self.deps = deps
            self.requiredCaps = requiredCaps
            self.instructions = instructions
            self.requiredFields = requiredFields
            self.acceptanceCriteria = acceptanceCriteria
            self.minArtifacts = minArtifacts
            self.criticRequired = criticRequired
            self.status = status
            self.assignedAccountId = nil
            self.criticAccountId = nil
            self.attempt = 0
            self.l1Retries = 0
            self.leaseExpiresAtMs = 0
            self.lastOutputSummary = ""
            self.lastError = ""
        }
    }

    public struct WorkflowState: Codable, Equatable, Identifiable {
        public var schemaVersion: Int = currentSchemaVersion
        public let id: String
        public var name: String
        public var nodes: [WorkflowNode]
        public var capabilityProfiles: [AccountCapabilityProfile]
        public var createdAtMs: Int64
        public var updatedAtMs: Int64

        public init(id: String = UUID().uuidString.prefix(12).lowercased(), name: String, nodes: [WorkflowNode], capabilityProfiles: [AccountCapabilityProfile] = []) {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            self.id = String(id)
            self.name = name
            self.nodes = Array(nodes.prefix(WorkflowEngine.maxNodesPerDAG))
            self.capabilityProfiles = capabilityProfiles
            self.createdAtMs = now
            self.updatedAtMs = now
        }
    }

    private let dirURL: URL
    private let fm = FileManager.default

    public init(baseDir: URL = AccountsStore.appSupportDirectory()) {
        self.dirURL = baseDir.appendingPathComponent("workflows", isDirectory: true)
        try? fm.createDirectory(at: dirURL, withIntermediateDirectories: true)
    }

    public func listWorkflows() -> [WorkflowState] {
        guard let files = try? fm.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            return []
        }
        return files.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(WorkflowState.self, from: data)
        }.sorted { $0.updatedAtMs > $1.updatedAtMs }
    }

    public func save(_ state: WorkflowState) {
        var copy = state
        copy.updatedAtMs = Int64(Date().timeIntervalSince1970 * 1000)
        recomputeReadyNodes(&copy)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        guard let data = try? enc.encode(copy) else { return }
        try? data.write(to: dirURL.appendingPathComponent("\(copy.id).json"), options: .atomic)
    }

    public func delete(id: String) {
        try? fm.removeItem(at: dirURL.appendingPathComponent("\(id).json"))
    }

    /// Recomputes PENDING -> READY transitions when all dependencies are COMMITTED.
    public func recomputeReadyNodes(_ state: inout WorkflowState) {
        let committedIds = Set(state.nodes.filter { $0.status == .committed }.map(\.nodeId))
        for i in state.nodes.indices {
            if state.nodes[i].status == .pending {
                let depsMet = state.nodes[i].deps.allSatisfy { committedIds.contains($0) }
                if depsMet { state.nodes[i].status = .ready }
            }
        }
    }

    public func dispatchNode(state: inout WorkflowState, nodeId: String, accountId: Int64, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> Bool {
        recomputeReadyNodes(&state)
        guard let idx = state.nodes.firstIndex(where: { $0.nodeId == nodeId }),
              state.nodes[idx].status == .ready || state.nodes[idx].status == .rework else {
            return false
        }
        state.nodes[idx].status = .running
        state.nodes[idx].assignedAccountId = accountId
        state.nodes[idx].attempt += 1
        state.nodes[idx].leaseExpiresAtMs = nowMs + Self.defaultLeaseMs
        state.nodes[idx].lastError = ""
        return true
    }

    public func submitL1Result(state: inout WorkflowState, nodeId: String, success: Bool, summary: String, error: String = "") -> NodeStatus? {
        guard let idx = state.nodes.firstIndex(where: { $0.nodeId == nodeId }) else { return nil }
        if success {
            state.nodes[idx].lastOutputSummary = summary
            state.nodes[idx].status = state.nodes[idx].criticRequired ? .verifying : .committed
        } else {
            state.nodes[idx].lastError = error
            if state.nodes[idx].l1Retries < Self.maxL1InlineRetries {
                state.nodes[idx].l1Retries += 1
                state.nodes[idx].status = .rework
            } else {
                state.nodes[idx].status = .failed
            }
        }
        recomputeReadyNodes(&state)
        return state.nodes[idx].status
    }

    public func submitCriticVerdict(state: inout WorkflowState, nodeId: String, approved: Bool, notes: String = "") -> NodeStatus? {
        guard let idx = state.nodes.firstIndex(where: { $0.nodeId == nodeId }),
              state.nodes[idx].status == .verifying else {
            return nil
        }
        if approved {
            state.nodes[idx].status = .committed
            if !notes.isEmpty { state.nodes[idx].lastOutputSummary += "\n[Critic] \(notes)" }
        } else {
            state.nodes[idx].lastError = notes
            state.nodes[idx].status = .rework
        }
        recomputeReadyNodes(&state)
        return state.nodes[idx].status
    }

    public func hasCycle(nodes: [WorkflowNode]) -> Bool {
        let map = Dictionary(uniqueKeysWithValues: nodes.map { ($0.nodeId, $0.deps) })
        var state: [String: Int] = [:] // 0=unvisited, 1=visiting, 2=done
        func dfs(_ id: String) -> Bool {
            if state[id] == 1 { return true }
            if state[id] == 2 { return false }
            state[id] = 1
            for dep in (map[id] ?? []) {
                if dfs(dep) { return true }
            }
            state[id] = 2
            return false
        }
        return nodes.contains { dfs($0.nodeId) }
    }
}
