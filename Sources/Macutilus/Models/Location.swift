import Foundation

enum Location: Hashable {
    case folder(URL)
    case recent
    case starred

    /// Always build folder locations through this so URLs compare equal.
    static func at(_ url: URL) -> Location { .folder(url.normalized) }

    var folderURL: URL? {
        if case .folder(let url) = self { return url }
        return nil
    }

    /// Key for per-location preferences stored in user defaults.
    var settingsKey: String {
        switch self {
        case .recent: "recent:"
        case .starred: "starred:"
        case .folder(let url): url.path
        }
    }

    var title: String {
        switch self {
        case .recent: "Recent"
        case .starred: "Starred"
        case .folder(let url): SpecialFolders.displayName(for: url)
        }
    }

    var systemImage: String {
        switch self {
        case .recent: "clock"
        case .starred: "star"
        case .folder(let url): SpecialFolders.sidebarIcon(for: url)
        }
    }
}

enum SpecialFolders {
    static let home = FileManager.default.homeDirectoryForCurrentUser.normalized
    static let desktop = folder("Desktop")
    static let documents = folder("Documents")
    static let downloads = folder("Downloads")
    static let music = folder("Music")
    static let pictures = folder("Pictures")
    static let movies = folder("Movies")
    static let publicFolder = folder("Public")
    static let trash = folder(".Trash")
    static let applications = URL(fileURLWithPath: "/Applications").normalized
    static let root = URL(fileURLWithPath: "/").normalized

    static let rootVolumeName: String =
        (try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeLocalizedNameKey]).volumeLocalizedName)
        ?? "Computer"

    /// Places listed in the sidebar between Home and Trash.
    static let places: [URL] = [desktop, documents, downloads, music, pictures, movies, applications]

    private static func folder(_ name: String) -> URL {
        home.appendingPathComponent(name, isDirectory: false).normalized
    }

    static func displayName(for url: URL) -> String {
        switch url {
        case home: "Home"
        case trash: "Trash"
        case root: rootVolumeName
        default: url.lastPathComponent
        }
    }

    static func sidebarIcon(for url: URL) -> String {
        switch url {
        case home: "house"
        case desktop: "menubar.dock.rectangle"
        case documents: "doc"
        case downloads: "arrow.down.circle"
        case music: "music.note"
        case pictures: "photo"
        case movies: "film"
        case applications: "square.grid.3x3"
        case trash: "trash"
        case root: "internaldrive"
        default: "folder"
        }
    }

    /// Emblem drawn on top of the folder icon for well-known folders.
    static func glyph(for url: URL) -> String? {
        switch url {
        case home: "house.fill"
        case desktop: "menubar.dock.rectangle"
        case documents: "doc.text.fill"
        case downloads: "arrow.down"
        case music: "music.note"
        case pictures: "photo.fill"
        case movies: "film.fill"
        case publicFolder: "person.2.fill"
        case applications: "square.grid.2x2.fill"
        default: nil
        }
    }
}
