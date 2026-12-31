import Foundation

/// The one line under the disk: what Storage is doing, or what's worth doing.
enum StorageAdvice: Equatable {
    case busy(String)
    case unmeasured
    case clean(StorageClean, bytes: Int64)
    case needsAccess
    case nothing

    var text: String {
        switch self {
        case .busy(let what): "\(what)…"
        case .unmeasured: "Rescan to see what you can clear."
        case .clean(.caches, let bytes): "\(StorageFormat.gb(bytes)) of caches you can clear. Apps rebuild them as needed."
        case .clean(.trash, let bytes): "\(StorageFormat.gb(bytes)) in the Trash. Emptying it is permanent."
        case .needsAccess: "Clove needs Full Disk Access to see what's in the Trash."
        case .nothing: "No large caches or Trash to clear."
        }
    }

    /// The same, at panel width.
    var shortText: String {
        switch self {
        case .busy, .unmeasured: text
        case .clean(.caches, let bytes): "\(StorageFormat.gb(bytes)) of caches"
        case .clean(.trash, let bytes): "\(StorageFormat.gb(bytes)) in the Trash"
        case .needsAccess: "Trash needs access"
        case .nothing: "Nothing worth clearing"
        }
    }
}

extension StorageStore {
    var advice: StorageAdvice {
        switch phase {
        case .scanning: return .busy("Measured \(finished.count) of \(StorageKind.allCases.count - 1)")
        case .cleaning(let clean): return .busy(clean.doing)
        case .idle: break
        }
        guard hasScanned else { return .unmeasured }
        if let clean = recommendation { return .clean(clean, bytes: clearableBytes(for: clean)) }
        return reports[.trash]?.isRestricted == true ? .needsAccess : .nothing
    }
}
