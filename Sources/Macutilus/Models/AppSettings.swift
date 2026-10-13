import SwiftUI

enum ViewMode: String {
    case grid, list
}

enum SortChoice: String, CaseIterable, Identifiable {
    case nameAscending, nameDescending, modifiedNewest, modifiedOldest, size, type

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nameAscending: "A–Z"
        case .nameDescending: "Z–A"
        case .modifiedNewest: "Last Modified"
        case .modifiedOldest: "First Modified"
        case .size: "Size"
        case .type: "Type"
        }
    }

    var comparators: [KeyPathComparator<FileItem>] {
        switch self {
        case .nameAscending: [KeyPathComparator(\.name, comparator: .localizedStandard)]
        case .nameDescending: [KeyPathComparator(\.name, comparator: .localizedStandard, order: .reverse)]
        case .modifiedNewest: [KeyPathComparator(\.sortDate, order: .reverse)]
        case .modifiedOldest: [KeyPathComparator(\.sortDate)]
        case .size: [KeyPathComparator(\.sortSize, order: .reverse)]
        case .type: [KeyPathComparator(\.kind, comparator: .localizedStandard)]
        }
    }

    init?(_ comparators: [KeyPathComparator<FileItem>]) {
        guard let first = comparators.first else { return nil }
        let forward = first.order == .forward
        switch first.keyPath {
        case \FileItem.name: self = forward ? .nameAscending : .nameDescending
        case \FileItem.sortDate: self = forward ? .modifiedOldest : .modifiedNewest
        case \FileItem.sortSize: self = .size
        case \FileItem.kind: self = .type
        default: return nil
        }
    }
}

/// Stores a sort order as a string like "name:asc" so it can be persisted per folder.
enum SortCoding {
    private static let keys: [(String, PartialKeyPath<FileItem>)] = [
        ("name", \FileItem.name), ("modified", \FileItem.sortDate), ("size", \FileItem.sortSize), ("kind", \FileItem.kind),
    ]

    static func encode(_ comparators: [KeyPathComparator<FileItem>]) -> String? {
        guard let first = comparators.first,
              let key = keys.first(where: { $0.1 == first.keyPath })?.0 else { return nil }
        return key + (first.order == .forward ? ":asc" : ":desc")
    }

    static func decode(_ string: String) -> [KeyPathComparator<FileItem>]? {
        let parts = string.split(separator: ":")
        guard parts.count == 2 else { return nil }
        let order: SortOrder = parts[1] == "asc" ? .forward : .reverse
        switch parts[0] {
        case "name": return [KeyPathComparator(\.name, comparator: .localizedStandard, order: order)]
        case "modified": return [KeyPathComparator(\.sortDate, order: order)]
        case "size": return [KeyPathComparator(\.sortSize, order: order)]
        case "kind": return [KeyPathComparator(\.kind, comparator: .localizedStandard, order: order)]
        default: return nil
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    static let iconSizes: [CGFloat] = [32, 48, 64, 80, 96, 128, 192, 256]
    static let defaultZoom = 3

    private let defaults = UserDefaults.standard

    @Published var showHidden: Bool { didSet { defaults.set(showHidden, forKey: "showHidden") } }
    @Published var foldersFirst: Bool { didSet { defaults.set(foldersFirst, forKey: "foldersFirst") } }
    @Published var viewMode: ViewMode { didSet { defaults.set(viewMode.rawValue, forKey: "viewMode") } }
    @Published var zoomIndex: Int { didSet { defaults.set(zoomIndex, forKey: "zoomIndex") } }
    @Published private(set) var bookmarks: [URL] {
        didSet { defaults.set(bookmarks.map(\.path), forKey: "bookmarks") }
    }
    @Published private(set) var starred: Set<String> {
        didSet { defaults.set(Array(starred), forKey: "starred") }
    }
    private var folderSorts: [String: String] {
        didSet { defaults.set(folderSorts, forKey: "folderSorts") }
    }

    private init() {
        showHidden = defaults.bool(forKey: "showHidden")
        foldersFirst = defaults.object(forKey: "foldersFirst") as? Bool ?? true
        viewMode = ViewMode(rawValue: defaults.string(forKey: "viewMode") ?? "") ?? .grid
        zoomIndex = defaults.object(forKey: "zoomIndex") as? Int ?? Self.defaultZoom
        bookmarks = (defaults.stringArray(forKey: "bookmarks") ?? []).map { URL(fileURLWithPath: $0).normalized }
        starred = Set(defaults.stringArray(forKey: "starred") ?? [])
        folderSorts = defaults.dictionary(forKey: "folderSorts") as? [String: String] ?? [:]
    }

    var iconSize: CGFloat {
        Self.iconSizes[min(max(zoomIndex, 0), Self.iconSizes.count - 1)]
    }

    func zoomIn() { if zoomIndex < Self.iconSizes.count - 1 { zoomIndex += 1 } }
    func zoomOut() { if zoomIndex > 0 { zoomIndex -= 1 } }
    func resetZoom() { zoomIndex = Self.defaultZoom }

    func isStarred(_ url: URL) -> Bool { starred.contains(url.path) }

    func setStarred(_ urls: [URL], _ isStarred: Bool) {
        var updated = starred
        for url in urls {
            if isStarred { updated.insert(url.normalized.path) } else { updated.remove(url.normalized.path) }
        }
        starred = updated
    }

    func sortOrder(for location: Location) -> [KeyPathComparator<FileItem>] {
        folderSorts[location.settingsKey].flatMap(SortCoding.decode) ?? SortChoice.nameAscending.comparators
    }

    func setSortOrder(_ comparators: [KeyPathComparator<FileItem>], for location: Location) {
        let encoded = SortCoding.encode(comparators)
        let isDefault = encoded == SortCoding.encode(SortChoice.nameAscending.comparators)
        folderSorts[location.settingsKey] = isDefault ? nil : encoded
    }

    func addBookmark(_ url: URL) {
        let url = url.normalized
        if !bookmarks.contains(url) { bookmarks.append(url) }
    }

    func removeBookmark(_ url: URL) { bookmarks.removeAll { $0 == url } }

    func moveBookmarks(from source: IndexSet, to destination: Int) {
        bookmarks.move(fromOffsets: source, toOffset: destination)
    }
}
