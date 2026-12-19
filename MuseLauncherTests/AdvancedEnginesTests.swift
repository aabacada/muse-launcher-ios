import XCTest
import ZIPFoundation
@testable import MuseLauncher

final class AdvancedEnginesTests: XCTestCase {

    func testTaskBoardStoreMigrationAndSorting() {
        let board = TaskBoardStore()
        XCTAssertTrue(board.reportEvent(accountId: 1, type: "running", url: "https://muse.ai/", title: "Draft", summary: "Working", nowMs: 1000))
        XCTAssertTrue(board.reportEvent(accountId: 1, type: "needs_review", url: "https://muse.ai/thread/abc", title: "Ready", summary: "Approve", nowMs: 5000))
        let list = board.listSorted()
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list[0].state, .needsReview)
        XCTAssertEqual(list[0].key, "1|/thread/abc")
    }

    func testMergedPoolWeeklyFirstScheduling() {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("pool_test_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = MergedPoolStore(baseDir: tmp)
        let pool = store.createPool(name: "Team", memberAccountIds: [1, 2])
        store.recordMemberQuota(poolId: pool.id, accountId: 1, weeklyRemainingPercent: 0, balanceRemaining: 50, weeklyExhausted: true, balanceExhausted: false, nowMs: 1000)
        store.recordMemberQuota(poolId: pool.id, accountId: 2, weeklyRemainingPercent: 40, balanceRemaining: 0, weeklyExhausted: false, balanceExhausted: true, nowMs: 1000)

        // Must switch silently to member 2 (weekly quota) before touching member 1 balance.
        let dec1 = store.evaluateQuotaAction(poolId: pool.id, currentAccountId: 1, nowMs: 1000)
        XCTAssertEqual(dec1.action, MergedPoolStore.quotaActionSilentSwitchWeekly)
        XCTAssertEqual(dec1.targetAccountId, 2)

        // Exhaust member 2 weekly quota -> must prompt before using paid balance.
        store.recordMemberQuota(poolId: pool.id, accountId: 2, weeklyRemainingPercent: 0, balanceRemaining: 0, weeklyExhausted: true, balanceExhausted: true, nowMs: 1000)
        let dec2 = store.evaluateQuotaAction(poolId: pool.id, currentAccountId: 1, nowMs: 1000)
        XCTAssertEqual(dec2.action, MergedPoolStore.quotaActionConfirmBalance)

        store.confirmBalanceMode(poolId: pool.id, confirmed: true)
        let dec3 = store.evaluateQuotaAction(poolId: pool.id, currentAccountId: 1, nowMs: 1000)
        XCTAssertEqual(dec3.action, MergedPoolStore.quotaActionOK)
    }

    func testSharedSpaceZipRoundTrip() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ws_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = SharedSpaceStore(baseDir: tmp)
        let ws = try store.createWorkspace(name: "ProjectX", boundAccounts: [(1, "A"), (2, "B")])
        _ = try store.addNote(workspaceId: ws.id, title: "spec", content: "Hello shared space", sourceAccountId: 1, sourceAccountName: "A")
        let zipURL = try store.exportZip(workspaceId: ws.id)
        defer { try? FileManager.default.removeItem(at: zipURL) }

        let tmp2 = FileManager.default.temporaryDirectory.appendingPathComponent("ws_test2_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp2) }
        let store2 = SharedSpaceStore(baseDir: tmp2)
        let imported = try store2.importZip(zipURL)
        XCTAssertEqual(imported.name, "ProjectX")
        XCTAssertEqual(imported.boundAccountIds, [1, 2])
        XCTAssertEqual(imported.artifacts.count, 1)
    }

    func testWorkflowEngineDAG() {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("wf_test_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let engine = WorkflowEngine(baseDir: tmp)
        var state = WorkflowEngine.WorkflowState(name: "DAG", nodes: [
            .init(nodeId: "n1", title: "Step 1"),
            .init(nodeId: "n2", title: "Step 2", deps: ["n1"], criticRequired: true)
        ])
        engine.recomputeReadyNodes(&state)
        XCTAssertEqual(state.nodes[0].status, .ready)
        XCTAssertEqual(state.nodes[1].status, .pending)
        XCTAssertFalse(engine.hasCycle(nodes: state.nodes))

        XCTAssertTrue(engine.dispatchNode(state: &state, nodeId: "n1", accountId: 1))
        XCTAssertEqual(engine.submitL1Result(state: &state, nodeId: "n1", success: true, summary: "ok"), .committed)
        XCTAssertEqual(state.nodes[1].status, .ready)
        XCTAssertTrue(engine.dispatchNode(state: &state, nodeId: "n2", accountId: 2))
        XCTAssertEqual(engine.submitL1Result(state: &state, nodeId: "n2", success: true, summary: "draft"), .verifying)
        XCTAssertEqual(engine.submitCriticVerdict(state: &state, nodeId: "n2", approved: true), .committed)
    }

    func testPluginManifestAndStorage() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("pl_test_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let manifest = try PluginManifest.parse(json: "{\"id\":\"demo-game\",\"name\":\"Demo\",\"version\":\"1.0.0\",\"entry\":\"index.html\",\"platform\":\"ios\"}")
        XCTAssertEqual(manifest.id, "demo-game")
        XCTAssertEqual(manifest.platform, "mobile")
        XCTAssertThrowsError(try PluginManifest.parse(json: "{\"id\":\"../evil\",\"name\":\"Bad\",\"entry\":\"../x.html\"}"))

        let storage = PluginStorage(dataDir: tmp)
        XCTAssertTrue(storage.set("score", "42"))
        XCTAssertEqual(storage.get("score"), "42")
        XCTAssertTrue(storage.remove("score"))
        XCTAssertNil(storage.get("score"))
    }
}
