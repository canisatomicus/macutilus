import Foundation
import UniformTypeIdentifiers

extension URL {
    /// Canonical form used for identity: standardized path, no trailing slash.
    var normalized: URL {
        URL(fileURLWithPath: standardizedFileURL.path, isDirectory: false)
    }
}

struct FileItem: Identifiable, Hashable {
    let url: URL
    let name: String
    let isDirectory: Bool
    let isPackage: Bool
    let isHidden: Bool
    let isSymlink: Bool
    let fileSize: Int64?
    var childCount: Int?
    let modified: Date?
    let created: Date?
    let kind: String
    let contentType: UTType?

    var id: URL { url }

    /// Folders the browser navigates into (app bundles and other packages open instead).
    var isFolder: Bool { isDirectory && !isPackage }

    var sortSize: Int64 { isFolder ? Int64(childCount ?? 0) : (fileSize ?? 0) }
    var sortDate: Date { modified ?? .distantPast }

    static let resourceKeys: [URLResourceKey] = [
        .isDirectoryKey, .isPackageKey, .isHiddenKey, .isSymbolicLinkKey,
        .fileSizeKey, .contentModificationDateKey, .creationDateKey,
        .localizedTypeDescriptionKey, .contentTypeKey,
    ]

    init?(url rawURL: URL) {
        let url = rawURL.normalized
        guard let values = try? url.resourceValues(forKeys: Set(Self.resourceKeys)) else { return nil }
        self.url = url
        name = url.path == "/" ? SpecialFolders.rootVolumeName : url.lastPathComponent
        isSymlink = values.isSymbolicLink ?? false

        var directory = values.isDirectory ?? false
        var package = values.isPackage ?? false
        if isSymlink,
           let target = try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]) {
            directory = target.isDirectory ?? false
            package = target.isPackage ?? false
        }
        isDirectory = directory
        isPackage = package
        isHidden = values.isHidden ?? name.hasPrefix(".")
        fileSize = values.fileSize.map(Int64.init)
        childCount = nil
        modified = values.contentModificationDate
        created = values.creationDate
        kind = directory && !package ? "Folder" : (values.localizedTypeDescription ?? "Document")
        contentType = values.contentType
    }

    static func countChildren(of url: URL) -> Int? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: url.path) else { return nil }
        return names.reduce(0) { $1.hasPrefix(".") ? $0 : $0 + 1 }
    }
}

extension FileItem {
    var sizeDescription: String {
        if isFolder {
            guard let childCount else { return "—" }
            return childCount == 1 ? "1 item" : "\(childCount) items"
        }
        guard let fileSize else { return "—" }
        return ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    var modifiedDescription: String {
        modified.map(Formatters.shortDate) ?? "—"
    }
}

enum Formatters {
    /// Nautilus-style dates: "14:03", "Yesterday", "12 Mar", "12 Mar 2023".
    static func shortDate(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        if calendar.isDate(date, equalTo: .now, toGranularity: .year) {
            return date.formatted(.dateTime.day().month(.abbreviated))
        }
        return date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    static func itemCount(_ urls: [URL]) -> String {
        urls.count == 1 ? "“\(urls[0].lastPathComponent)”" : "\(urls.count) items"
    }
}
