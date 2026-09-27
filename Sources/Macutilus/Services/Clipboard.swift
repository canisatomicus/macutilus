import AppKit

/// File clipboard on top of NSPasteboard, so copy/paste interoperates with Finder.
/// "Cut" is tracked locally by pasteboard change count, like Nautilus does.
@MainActor
final class ClipboardState: ObservableObject {
    static let shared = ClipboardState()

    @Published private(set) var cutURLs: Set<URL> = []
    private var cutChangeCount: Int?
    private let readOptions: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]

    func write(_ urls: [URL], cut: Bool) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(urls.map { $0 as NSURL })
        cutChangeCount = cut ? pasteboard.changeCount : nil
        cutURLs = cut ? Set(urls) : []
    }

    func read() -> (urls: [URL], isCut: Bool) {
        let pasteboard = NSPasteboard.general
        let urls = (pasteboard.readObjects(forClasses: [NSURL.self], options: readOptions) as? [URL] ?? [])
            .map(\.normalized)
        let isCut = cutChangeCount != nil && cutChangeCount == pasteboard.changeCount
        if !isCut && !cutURLs.isEmpty { cutURLs = [] }
        return (urls, isCut)
    }

    func clearCut() {
        cutChangeCount = nil
        cutURLs = []
        NSPasteboard.general.clearContents()
    }

    var canPaste: Bool {
        NSPasteboard.general.canReadObject(forClasses: [NSURL.self], options: readOptions)
    }

    func isCut(_ url: URL) -> Bool {
        !cutURLs.isEmpty && cutURLs.contains(url) && cutChangeCount == NSPasteboard.general.changeCount
    }
}
