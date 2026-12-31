import Foundation

/// A row in the main window sidebar.
enum SidebarItem: Hashable, Sendable {
    case home
    case discover
    case library(LibraryFilter)
    case cleanup
    case storage
    case running
    case worktrees
    case clean
    case apps
    case optimize
    case health
    case explorer
}
