import AgentDEKit
import Foundation
import Testing
@testable import AgentDE

/// `AgentDEHost.resumeSession`: what `agentde-msg spawn --resume` reaches. It never asks, so every refusal says why.
@Suite("Resuming a session for an extension", .serialized)
@MainActor
struct ResumeSessionTests {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("agentde-resume-\(UUID().uuidString)")
    let repo = UUID(), docs = UUID(), open = UUID()

    func store() throws -> Store {
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("docs/api"), withIntermediateDirectories: true)
        let state = """
        {"groups": [
          {"id": "\(repo)", "name": "repo", "colorIndex": 0, "dir": "\(dir.path)",
           "tabs": [{"id": "\(open)", "kind": "agent", "agentID": "claude", "agentSession": "s-open", "cwd": "\(dir.path)"}]},
          {"id": "\(docs)", "name": "docs", "colorIndex": 1, "dir": "\(dir.path)/docs", "tabs": []}
        ]}
        """
        try state.write(to: dir.appendingPathComponent("state.json"), atomically: true, encoding: .utf8)
        setenv("AGENTDE_STATE", dir.appendingPathComponent("state.json").path, 1)
        setenv("AGENTDE_LOG_DIR", dir.appendingPathComponent("logs").path, 1)
        return Store()
    }

    @Test func anOpenSessionIsItsTab() throws {
        let store = try store()
        #expect(try store.resumeSession("s-open", agent: nil, in: nil, folder: nil).get() == open)
        #expect(store.groups.flatMap(\.tabs).count == 1)
    }

    /// A tab closed since launch comes back as Reopen Closed Tab brings it, in the group asked for.
    @Test func aClosedTabComesBack() throws {
        let store = try store()
        store.closeTab(open)
        #expect(store.groups.flatMap(\.tabs).isEmpty)
        let id = try store.resumeSession("s-open", agent: nil, in: docs, folder: nil).get()
        #expect(store.groups.first { $0.id == docs }?.tabs.map(\.id) == [id])
        #expect(store.closedTabs.isEmpty)
    }

    /// Given its agent and folder, a session the app hasn't seen resumes in the deepest group holding the folder.
    @Test func aGivenFolderPicksTheGroup() throws {
        let store = try store()
        let id = try store.resumeSession("s-new", agent: "claude", in: nil, folder: dir.path + "/docs/api").get()
        let tab = try #require(store.groups.first { $0.id == docs }?.tabs.first { $0.id == id })
        #expect(tab.agentSession == "s-new" && tab.cwd == dir.path + "/docs/api")
    }

    @Test func refusalsSayWhy() throws {
        let store = try store()
        func message(_ result: Result<UUID, HostError>) -> String? { if case .failure(let e) = result { e.message } else { nil } }
        #expect(message(store.resumeSession("s-unknown", agent: nil, in: nil, folder: nil))?.contains("Give its agent and folder") == true)
        #expect(message(store.resumeSession("s-x", agent: "nope", in: nil, folder: dir.path))?.contains("no agent nope") == true)
        #expect(message(store.resumeSession("s-x", agent: "claude", in: nil, folder: dir.path + "/gone"))?.contains("no longer exists") == true)
        #expect(message(store.resumeSession("s-x", agent: "claude", in: UUID(), folder: dir.path))?.contains("no group") == true)
        store.liveSessionIds = ["s-live"]
        #expect(message(store.resumeSession("s-live", agent: "claude", in: nil, folder: dir.path))?.contains("outside AgentDE") == true)
        #expect(store.groups.flatMap(\.tabs).count == 1)   // nothing opened
    }

    /// A Recent session needs neither: its agent and folder are known.
    @Test func aRecentSessionNeedsNoDetails() throws {
        let store = try store()
        store.recentSessions = [RecentSession(sessionId: "s-recent", name: "fix login", cwd: dir.path, lastActive: Date(), agent: CodexAgent.id)]
        let id = try store.resumeSession("s-recent", agent: nil, in: docs, folder: nil).get()
        let tab = try #require(store.groups.first { $0.id == docs }?.tabs.first { $0.id == id })
        #expect(tab.agentID == CodexAgent.id && tab.cwd == dir.path && tab.lastAgentName == "fix login")
    }
}
