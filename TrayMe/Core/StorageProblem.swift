import Foundation

/// Something went wrong with saved data, in words a person can act on.
nonisolated enum StorageProblem: Equatable, Sendable {
    /// The file was damaged and the last good version is in use.
    case recovered(URL)
    /// The file was damaged and there was no backup.
    case unreadable(URL?)
    case saving(String)

    var message: String {
        switch self {
        case .recovered: "A saved file was damaged. The last good version is open, and the damaged file was kept."
        case .unreadable(.some): "A saved file couldn't be read. It was kept, not deleted."
        case .unreadable(.none): "A saved file couldn't be read, so changes won't be saved until TrayMe restarts."
        case .saving(let reason): "Changes couldn't be saved. \(reason)"
        }
    }

    var file: URL? {
        switch self {
        case .recovered(let url): url
        case .unreadable(let url): url
        case .saving: nil
        }
    }
}
