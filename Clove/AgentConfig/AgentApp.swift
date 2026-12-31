import Foundation

/// An agent app Clove knows by name.
enum AgentApp: String, CaseIterable, Identifiable, Hashable, Sendable, Codable {
    case claudeCode
    case claudeDesktop
    case cursor
    case codex
    case gemini
    case copilot
    case windsurf

    var id: String { rawValue }

    var title: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .claudeDesktop: "Claude Desktop"
        case .cursor: "Cursor"
        case .codex: "Codex"
        case .gemini: "Gemini"
        case .copilot: "Copilot"
        case .windsurf: "Windsurf"
        }
    }
}
