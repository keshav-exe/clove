import Foundation

/// The little Clove reads from agents' own config: Claude Code's commands and
/// subagents for Cleanup, and the names of configured MCP servers so Activity
/// can label the running ones. Read-only: nothing here writes.
struct AgentConfigScanner: Sendable {
    let home: URL

    init(home: URL = .homeDirectory) {
        self.home = home
    }

    /// Each folder directly inside a project container, like ~/Developer/app.
    func projects(in containers: [URL]) -> [URL] {
        let fileManager = FileManager.default
        return containers.flatMap { container in
            ((try? fileManager.contentsOfDirectory(
                at: container,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )) ?? []).filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        }
    }

    // MARK: - Commands and subagents

    @concurrent
    func commands() async -> [AgentCommand] {
        // Claude Code names commands in subfolders `folder:name`.
        markdownFiles(in: home.appending(path: ".claude/commands")).compactMap { file, path in
            AgentCommand(kind: .command, fileURL: file, name: path.joined(separator: ":"))
        } + markdownFiles(in: home.appending(path: ".claude/agents")).compactMap { file, _ in
            AgentCommand(kind: .subagent, fileURL: file)
        }
    }

    /// Each markdown file and its path inside `folder`, without the extension.
    private func markdownFiles(in folder: URL) -> [(file: URL, path: [String])] {
        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        var files: [(file: URL, path: [String])] = []
        while let file = enumerator.nextObject() as? URL {
            guard file.pathExtension.lowercased() == "md" else { continue }
            files.append((file, file.deletingPathExtension().pathComponents.suffix(enumerator.level)))
        }
        return files
    }

    // MARK: - MCP servers

    /// Configured MCP servers from every agent, home folder first.
    @concurrent
    func knownServers(projects: [URL]) async -> [RunningScanner.KnownServer] {
        var global: [RunningScanner.KnownServer] = []
        var local: [RunningScanner.KnownServer] = []

        for path in [
            ".cursor/mcp.json",
            ".gemini/settings.json",
            "Library/Application Support/Claude/claude_desktop_config.json",
            ".codeium/windsurf/mcp_config.json",
        ] {
            global += Self.servers(in: Self.json(at: home.appending(path: path)))
        }
        if let text = try? String(contentsOf: home.appending(path: ".codex/config.toml"), encoding: .utf8) {
            global += Self.servers(inTOML: text)
        }
        let claude = Self.json(at: home.appending(path: ".claude.json"))
        global += Self.servers(in: claude)
        // Servers added with `claude mcp add` inside a project live in ~/.claude.json too.
        for project in (claude["projects"] as? [String: Any] ?? [:]).values {
            local += Self.servers(in: project as? [String: Any] ?? [:])
        }
        for project in projects {
            for path in [".mcp.json", ".cursor/mcp.json"] {
                local += Self.servers(in: Self.json(at: project.appending(path: path)))
            }
        }
        return Self.byName(global) + Self.byName(local)
    }

    /// `{"mcpServers": {...}}`, the shape every agent but Codex uses.
    static func servers(in root: [String: Any]) -> [RunningScanner.KnownServer] {
        (root["mcpServers"] as? [String: Any] ?? [:]).compactMap { name, value in
            guard let config = value as? [String: Any] else { return nil }
            let args = (config["args"] as? [Any])?.map { "\($0)" } ?? []
            return server(name, command: config["command"] as? String, args: args)
        }
    }

    /// `[mcp_servers.<name>]` tables in Codex's config.toml.
    static func servers(inTOML text: String) -> [RunningScanner.KnownServer] {
        TOMLTables.tables(in: text, prefix: "mcp_servers").compactMap { name, values in
            server(
                name,
                command: values["command"].flatMap(TOMLTables.string),
                args: values["args"].map(TOMLTables.array) ?? []
            )
        }
    }

    /// Nil for servers reached by URL: they have no process to label.
    private static func server(_ name: String, command: String?, args: [String]) -> RunningScanner.KnownServer? {
        guard let signature = args.first(where: { !$0.hasPrefix("-") }) ?? command, !signature.isEmpty else { return nil }
        return RunningScanner.KnownServer(name: name, signature: signature)
    }

    private static func json(at file: URL) -> [String: Any] {
        guard let data = try? Data(contentsOf: file) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private static func byName(_ servers: [RunningScanner.KnownServer]) -> [RunningScanner.KnownServer] {
        servers.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
