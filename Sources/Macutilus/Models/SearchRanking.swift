import Foundation

enum SearchRanking {
    /// How many folders below `folder` an item is: 0 for its direct children, nil outside of it.
    static func depth(of url: URL, below folder: URL) -> Int? {
        let base = folder.pathComponents
        let path = url.pathComponents
        guard path.count > base.count, path.starts(with: base) else { return nil }
        return path.count - base.count - 1
    }

    /// Puts the items nearest to `folder` first, keeping the existing order among equally near ones.
    static func nearestFirst<T>(_ items: [T], to folder: URL, url: (T) -> URL) -> [T] {
        let groups = Dictionary(grouping: items) { depth(of: url($0), below: folder) ?? .max }
        return groups.keys.sorted().flatMap { groups[$0] ?? [] }
    }
}
