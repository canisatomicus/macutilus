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
    /// Cancelling the task stops the query and returns no results.
    @MainActor
    static func query(predicate: NSPredicate, scopes: [Any], sortKey: String? = nil, limit: Int) async -> [URL] {
        let query = NSMetadataQuery()
        query.predicate = predicate
        query.searchScopes = scopes
        if let sortKey {
            query.sortDescriptors = [NSSortDescriptor(key: sortKey, ascending: false)]
        }
        let run = Run(query: query, limit: limit)
        return await withTaskCancellationHandler {
            await run.results()
        } onCancel: {
            Task { @MainActor in run.finish([]) }
        }
    }

    @MainActor
    private final class Run {
        private let query: NSMetadataQuery
        private let limit: Int
        private var observer: NSObjectProtocol?
        private var continuation: CheckedContinuation<[URL], Never>?

        init(query: NSMetadataQuery, limit: Int) {
            self.query = query
            self.limit = limit
        }

        func results() async -> [URL] {
            if Task.isCancelled { return [] }
            return await withCheckedContinuation { continuation in
                self.continuation = continuation
                observer = NotificationCenter.default.addObserver(
                    forName: .NSMetadataQueryDidFinishGathering, object: query, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.collect() }
                }
                if !query.start() { finish([]) }
            }
        }

        private func collect() {
            query.disableUpdates()
            var urls: [URL] = []
            for index in 0..<min(query.resultCount, limit) {
                if let item = query.result(at: index) as? NSMetadataItem,
                   let path = item.value(forAttribute: NSMetadataItemPathKey) as? String {
                    urls.append(URL(fileURLWithPath: path).normalized)
                }
            }
            finish(urls)
        }

        func finish(_ urls: [URL]) {
            guard let continuation else { return }
            self.continuation = nil
            query.stop()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            continuation.resume(returning: urls)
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
        // Spotlight's order is arbitrary: look at more matches than are shown, to keep the nearest.
        let urls = await query(predicate: predicate, scopes: [folder], limit: 5000)
        return Array(SearchRanking.nearestFirst(urls, to: folder, url: \.self).prefix(500))
    }
}
