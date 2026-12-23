import Foundation

/// Which files on the shelf are selected. Works like Finder: ⌘-click adds or removes one, ⇧-click selects a range.
nonisolated struct FileSelection: Equatable, Sendable {
    private(set) var ids: Set<UUID> = []
    /// The file that the arrow keys, Quick Look and scrolling follow.
    private(set) var lead: UUID?
    /// Where a range starts.
    private var anchor: UUID?

    init(_ id: UUID? = nil) {
        ids = id.map { [$0] } ?? []
        lead = id
        anchor = id
    }

    mutating func toggle(_ id: UUID, in order: [UUID]) {
        if ids.remove(id) == nil {
            ids.insert(id)
            lead = id
        } else if lead == id {
            lead = order.last { ids.contains($0) }
        }
        anchor = lead
    }

    mutating func extend(to id: UUID, in order: [UUID]) {
        guard let anchor, let start = order.firstIndex(of: anchor), let end = order.firstIndex(of: id) else {
            self = FileSelection(id)
            return
        }
        ids = Set(order[min(start, end)...max(start, end)])
        lead = id
    }

    mutating func selectAll(in order: [UUID]) {
        ids = Set(order)
        if lead.map(ids.contains) != true { lead = order.first }
        anchor = order.first
    }
}
