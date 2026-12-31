import Foundation
import Testing
@testable import Clove

struct AgentConfigTests {
    private func makeHome(_ files: [String: String]) throws -> URL {
        let home = URL.temporaryDirectory.appending(path: "clove-config-\(UUID().uuidString)")
        for (path, text) in files {
            let file = home.appending(path: path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        return home
    }

    /// Activity labels a running server with the name it was configured under.
    @Test func findsConfiguredServersInEveryFormat() async throws {
        let home = try makeHome([
            ".cursor/mcp.json": #"{"mcpServers": {"github": {"command": "npx", "args": ["-y", "server-github"]}, "figma": {"url": "https://mcp.figma.com"}}}"#,
            ".codex/config.toml": """
            notify = ["say", "done"]

            [mcp_servers."Node REPL"]
            command = "node"
            args = ["repl.js"]

            [mcp_servers."Node REPL".env]
            API_KEY = "secret"
            """,
            ".claude.json": #"{"mcpServers": {"runner": {"command": "/opt/runner"}}, "projects": {"/x/app": {"mcpServers": {"app-db": {"command": "uvx", "args": ["db-mcp"]}}}}}"#,
            "Developer/app/.mcp.json": #"{"mcpServers": {"browser": {"command": "npx", "args": ["@playwright/mcp@latest"]}}}"#,
            "Developer/broken/.mcp.json": "not json",
        ])
        defer { try? FileManager.default.removeItem(at: home) }
        let scanner = AgentConfigScanner(home: home)
        let projects = scanner.projects(in: [home.appending(path: "Developer")])
        #expect(Set(projects.map(\.lastPathComponent)) == ["app", "broken"])

        let servers = await scanner.knownServers(projects: projects)
        // Home folder first, then projects. Servers reached by URL have no process.
        #expect(servers.map(\.name) == ["github", "Node REPL", "runner", "app-db", "browser"])
        #expect(servers.map(\.signature) == ["server-github", "repl.js", "/opt/runner", "db-mcp", "@playwright/mcp@latest"])
    }

    /// Cleanup suggests commands and subagents nobody has used in a while.
    @Test func suggestsUnusedCommandsAndSubagents() async throws {
        let home = try makeHome([
            ".claude/commands/review.md": "---\ndescription: Review the diff\n---\nLook for bugs.",
            ".claude/commands/git/ship.md": "Push the branch.",
            ".claude/agents/tester.md": "---\nname: test-writer\ndescription: Writes tests\n---\n",
            ".claude/agents/notes.txt": "ignored",
        ])
        defer { try? FileManager.default.removeItem(at: home) }
        let commands = await AgentConfigScanner(home: home).commands()
        #expect(Set(commands.map(\.usageKey)) == ["review", "git:ship", "agent:test-writer"])

        let review = try #require(commands.first { $0.name == "review" })
        // "Always keep" saves these ids, so their shape has to stay.
        #expect(review.id == "commands:" + review.fileURL.path(percentEncoded: false))
        #expect(review.tokens > 0)

        let later = Date.now.addingTimeInterval(60 * 86_400)
        let candidates = CleanupCandidate.candidates(
            in: [], commands: commands,
            lastUsed: ["git:ship": later.addingTimeInterval(-86_400)],
            window: .month, now: later
        )
        #expect(candidates.map(\.displayName) == ["/review", "test-writer"])
        #expect(candidates.map(\.kindTitle) == ["Command", "Subagent"])
        // Just added: no chance to be used yet.
        #expect(CleanupCandidate.candidates(in: [], commands: commands, lastUsed: [:], window: .month).isEmpty)
    }

    @Test func masksCredentialsInCommandLines() {
        #expect(SecretRedactor.redact("run --api-key abc123") == "run --api-key ••••••")
        #expect(SecretRedactor.redact("run TOKEN=abc") == "run TOKEN=••••••")
        #expect(SecretRedactor.redact("npx -y @scope/server /Users/me/project") == "npx -y @scope/server /Users/me/project")
    }

    @Test func tracksSubagents() {
        let transcript = #"{"type":"tool_use","id":"toolu_2","name":"Task","input":{"subagent_type":"code-reviewer"}}"#
        #expect(AgentUsageScanner.skillNames(in: Data(transcript.utf8)).contains("agent:code-reviewer"))
    }
}
