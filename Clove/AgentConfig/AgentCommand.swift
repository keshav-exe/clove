import Foundation

/// One of Claude Code's own slash commands or subagents, a markdown file in
/// the home folder. Cleanup suggests the ones nobody uses.
struct AgentCommand: Identifiable, Hashable, Sendable {
    /// Raw values lead the ids saved in "always keep", so they can't change.
    enum Kind: String, Sendable {
        case command = "commands"
        case subagent = "subagents"
    }

    let kind: Kind
    let name: String
    let fileURL: URL
    /// Approximate tokens its name and description take in every session.
    let tokens: Int
    let modifiedAt: Date

    var id: String { kind.rawValue + ":" + fileURL.path(percentEncoded: false) }

    /// The name transcripts use for it.
    var usageKey: String {
        switch kind {
        case .command: name
        case .subagent: "agent:" + name
        }
    }

    init?(kind: Kind, fileURL: URL, name: String? = nil) {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return nil }
        let (matter, _) = SkillFrontmatterParser.parse(text)
        self.kind = kind
        self.fileURL = fileURL
        self.name = name ?? matter.name ?? fileURL.deletingPathExtension().lastPathComponent
        // Roughly four characters per token, plus list formatting.
        tokens = (self.name.count + (matter.summary?.count ?? 0) + 16 + 3) / 4
        modifiedAt = (try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
    }
}
