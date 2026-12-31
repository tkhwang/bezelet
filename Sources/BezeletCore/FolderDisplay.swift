import Foundation

/// How a folder is shown: as rows or icons, and in which order.
public struct FolderDisplay: Equatable, Sendable {
    public enum View: String, CaseIterable, Sendable { case list, icons, largeIcons }

    public enum Order: String, CaseIterable, Sendable {
        case name, kind, dateAdded, dateModified, size

        /// The direction one expects at first: A to Z, but the newest and the largest on top.
        public var isUsuallyAscending: Bool { self == .name || self == .kind }
    }

    public var view = View.list
    public private(set) var order = Order.dateAdded
    public var isAscending = false

    public init() {}

    /// Sorts by `order`, in its usual direction.
    public mutating func sort(by order: Order) {
        guard order != self.order else { return }
        self.order = order
        isAscending = order.isUsuallyAscending
    }

    public func sorted(_ items: [FolderItem]) -> [FolderItem] {
        items.sorted { a, b in
            let result = switch order {
            case .name: ComparisonResult.orderedSame
            case .kind: (a.kind ?? "").localizedStandardCompare(b.kind ?? "")
            case .dateAdded: compare(a.date, b.date)
            case .dateModified: compare(a.modified ?? .distantPast, b.modified ?? .distantPast)
            case .size: compare(a.size ?? -1, b.size ?? -1) // folders have none
            }
            if result != .orderedSame { return result == (isAscending ? .orderedAscending : .orderedDescending) }
            // Equal items go by name, from A to Z unless the names themselves are reversed.
            let names = a.name.localizedStandardCompare(b.name)
            if names != .orderedSame { return names == (order != .name || isAscending ? .orderedAscending : .orderedDescending) }
            return a.url.path < b.url.path
        }
    }
}

private func compare<T: Comparable>(_ a: T, _ b: T) -> ComparisonResult {
    a < b ? .orderedAscending : a > b ? .orderedDescending : .orderedSame
}

// MARK: - Storage

extension FolderDisplay {
    init(stored: [String: String]) {
        view = stored["view"].flatMap(View.init) ?? view
        order = stored["order"].flatMap(Order.init) ?? order
        isAscending = stored["direction"].map { $0 == "ascending" } ?? order.isUsuallyAscending
    }

    var stored: [String: String] {
        ["view": view.rawValue, "order": order.rawValue, "direction": isAscending ? "ascending" : "descending"]
    }
}
