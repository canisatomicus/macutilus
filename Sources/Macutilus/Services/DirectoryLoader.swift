import Foundation

enum DirectoryLoader {
    static func load(_ location: Location) async throws -> [FileItem] {
        switch location {
        case .folder(let url):
            return try await Task.detached(priority: .userInitiated) {
                let urls = try FileManager.default.contentsOfDirectory(
                    at: url, includingPropertiesForKeys: FileItem.resourceKeys, options: [])
                return urls.compactMap(FileItem.init(url:))
            }.value
        case .recent:
            let urls = await Spotlight.recentFiles()
            return await items(for: urls).filter { !$0.isFolder }
        case .starred:
            let paths = await MainActor.run { AppSettings.shared.starred }
            return await items(for: paths.map { URL(fileURLWithPath: $0) })
        }
    }

    static func items(for urls: [URL]) async -> [FileItem] {
        await Task.detached(priority: .userInitiated) {
            urls.compactMap(FileItem.init(url:))
        }.value
    }
}

/// Watches a directory for entries being added, removed or renamed.
final class DirectoryWatcher {
    private let source: DispatchSourceFileSystemObject

    init?(url: URL, onChange: @escaping () -> Void) {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .delete, .rename, .link], queue: .main)
        source.setEventHandler(handler: onChange)
        source.setCancelHandler { close(fd) }
        source.resume()
    }

    deinit { source.cancel() }
}

enum Spotlight {
    @MainActor
    static func query(predicate: NSPredicate, scopes: [Any], sortKey: String? = nil, limit: Int) async -> [URL] {
        await withCheckedContinuation { continuation in
            let query = NSMetadataQuery()
            query.predicate = predicate
            query.searchScopes = scopes
            if let sortKey {
                query.sortDescriptors = [NSSortDescriptor(key: sortKey, ascending: false)]
            }
            var observer: NSObjectProtocol?
            observer = NotificationCenter.default.addObserver(
                forName: .NSMetadataQueryDidFinishGathering, object: query, queue: .main
            ) { _ in
                query.disableUpdates()
                query.stop()
                var urls: [URL] = []
                for index in 0..<min(query.resultCount, limit) {
                    if let item = query.result(at: index) as? NSMetadataItem,
                       let path = item.value(forAttribute: NSMetadataItemPathKey) as? String {
                        urls.append(URL(fileURLWithPath: path).normalized)
                    }
                }
                if let observer { NotificationCenter.default.removeObserver(observer) }
                continuation.resume(returning: urls)
            }
            if !query.start() {
                if let observer { NotificationCenter.default.removeObserver(observer) }
                continuation.resume(returning: [])
            }
        }
    }

    static func recentFiles() async -> [URL] {
        let since = Date().addingTimeInterval(-30 * 86_400) as NSDate
        let predicate = NSPredicate(format: "kMDItemLastUsedDate >= %@", since)
        return await query(predicate: predicate, scopes: [NSMetadataQueryUserHomeScope],
                           sortKey: "kMDItemLastUsedDate", limit: 150)
    }

    static func search(name: String, in folder: URL) async -> [URL] {
        let escaped = name
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "*", with: "\\*")
            .replacingOccurrences(of: "?", with: "\\?")
        let predicate = NSPredicate(format: "%K LIKE[cd] %@", NSMetadataItemFSNameKey, "*\(escaped)*")
        return await query(predicate: predicate, scopes: [folder], limit: 500)
    }
}
