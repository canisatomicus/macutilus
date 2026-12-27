import SwiftUI
import AppKit
import Combine

enum TabSheet: Identifiable {
    case rename(FileItem)
    case batchRename([FileItem])
    case newFolder(URL)
    case properties([FileItem])

    var id: String {
        switch self {
        case .rename(let item): "rename:\(item.url.path)"
        case .batchRename(let items): "batch:" + items.map(\.url.path).joined(separator: "|")
        case .newFolder(let url): "new:\(url.path)"
        case .properties(let items): "props:" + items.map(\.url.path).joined(separator: "|")
        }
    }
}

/// One browsing context: a location, its history, its contents and the selection.
@MainActor
final class BrowserTab: ObservableObject, Identifiable {
    let id = UUID()
    weak var window: WindowModel?

    @Published private(set) var location: Location
    @Published private(set) var items: [FileItem] = []
    @Published private(set) var displayedItems: [FileItem] = []
    @Published var selection: Set<URL> = []
    @Published var sortOrder: [KeyPathComparator<FileItem>] {
        didSet {
            if !isRestoringSort { AppSettings.shared.setSortOrder(sortOrder, for: location) }
            refreshDisplayed()
        }
    }
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var isSearching = false
    @Published var searchText = "" { didSet { if searchText != oldValue { runSearch() } } }
    @Published var quickLookURL: URL?
    @Published var isEditingLocation = false
    @Published var sheet: TabSheet?
    @Published var scrollTarget: URL?
    /// Bumped to move keyboard focus to the search field.
    @Published private(set) var searchFocusRequest = 0
    /// Bumped to give keyboard focus back to the file view when a search ends.
    @Published private(set) var viewFocusRequest = 0

    /// Nil until the first results for the current search are in.
    private var searchResults: [FileItem]?
    /// The query typed but not searched yet, while waiting for typing to pause.
    private var pendingQuery: String?
    private var isRestoringSort = false
    private(set) var selectionAnchor: URL?
    private(set) var cursor: URL?
    private var pendingSelection: Set<URL> = []
    private var backStack: [Location] = []
    private var forwardStack: [Location] = []
    private var watcher: DirectoryWatcher?
    private var loadTask: Task<Void, Never>?
    private var countTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var reloadWork: DispatchWorkItem?
    private var cancellables = Set<AnyCancellable>()

    init(location: Location) {
        self.location = location
        let settings = AppSettings.shared
        sortOrder = settings.sortOrder(for: location)
        settings.$showHidden.dropFirst()
            .merge(with: settings.$foldersFirst.dropFirst())
            .sink { [weak self] _ in DispatchQueue.main.async { self?.refreshDisplayed() } }
            .store(in: &cancellables)
        settings.$starred.dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async { if self?.location == .starred { self?.reload() } }
            }
            .store(in: &cancellables)
        startWatching()
        reload()
    }

    // MARK: Derived state

    var folderURL: URL? { location.folderURL }
    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }
    var canGoUp: Bool { folderURL.map { $0.path != "/" } ?? false }
    var isTrash: Bool { folderURL == SpecialFolders.trash }
    var hasActiveSearch: Bool { isSearching && !searchText.trimmingCharacters(in: .whitespaces).isEmpty }
    var selectedItems: [FileItem] { displayedItems.filter { selection.contains($0.id) } }

    func items(for ids: Set<URL>) -> [FileItem] { displayedItems.filter { ids.contains($0.id) } }

    /// Right-clicking inside the selection acts on the selection, outside it on the clicked item.
    func contextTargets(for item: FileItem) -> [FileItem] {
        selection.contains(item.id) ? selectedItems : [item]
    }

    var quickLookURLs: [URL] {
        let selected = selectedItems
        return (selected.count > 1 ? selected : displayedItems).map(\.url)
    }

    var statusText: String? {
        let selected = selectedItems
        if selected.isEmpty {
            if hasActiveSearch, searchResults != nil { return displayedItems.count == 1 ? "1 result" : "\(displayedItems.count) results" }
            return nil
        }
        if selected.count == 1 {
            return "“\(selected[0].name)” selected (\(selected[0].sizeDescription))"
        }
        let folders = selected.filter(\.isFolder).count
        let files = selected.count - folders
        let bytes = selected.compactMap { $0.isFolder ? nil : $0.fileSize }.reduce(0, +)
        var parts: [String] = []
        if folders > 0 { parts.append(folders == 1 ? "1 folder" : "\(folders) folders") }
        if files > 0 {
            let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            parts.append((files == 1 ? "1 file" : "\(files) files") + " (\(size))")
        }
        return parts.joined(separator: ", ") + " selected"
    }

    // MARK: Navigation

    func navigate(to newLocation: Location, select: URL? = nil) {
        guard newLocation != location else {
            if isSearching { endSearch() }
            return
        }
        backStack.append(location)
        forwardStack.removeAll()
        setLocation(newLocation, select: select)
    }

    func goBack() {
        guard let previous = backStack.popLast() else { return }
        forwardStack.append(location)
        setLocation(previous, select: location.folderURL)
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { return }
        backStack.append(location)
        setLocation(next, select: nil)
    }

    func goUp() {
        guard let url = folderURL, url.path != "/" else { return }
        navigate(to: .at(url.deletingLastPathComponent()), select: url)
    }

    func editLocation() {
        if isSearching { endSearch() }
        isEditingLocation = true
    }

    /// "Open Item Location" for search, Recent and Starred results.
    func reveal(_ item: FileItem) {
        navigate(to: .at(item.url.deletingLastPathComponent()), select: item.url)
    }

    private func setLocation(_ newLocation: Location, select: URL?) {
        location = newLocation
        isRestoringSort = true
        sortOrder = AppSettings.shared.sortOrder(for: newLocation)
        isRestoringSort = false
        searchTask?.cancel()
        if isSearching { viewFocusRequest += 1 }
        isSearching = false
        searchText = ""
        searchResults = nil
        isEditingLocation = false
        items = []
        displayedItems = []
        selection = []
        selectionAnchor = nil
        cursor = nil
        errorMessage = nil
        startWatching()
        reload(select: select)
    }

    // MARK: Loading

    func reload(select: URL? = nil) {
        if let select { pendingSelection = [select] }
        loadTask?.cancel()
        isLoading = true
        let requested = location
        loadTask = Task { [weak self] in
            let result: Result<[FileItem], Error>
            do { result = .success(try await DirectoryLoader.load(requested)) } catch { result = .failure(error) }
            guard let self, !Task.isCancelled, self.location == requested else { return }
            self.apply(result)
        }
    }

    private func apply(_ result: Result<[FileItem], Error>) {
        isLoading = false
        switch result {
        case .success(let loaded):
            items = loaded
            countChildren()
            errorMessage = nil
            let ids = Set(loaded.map(\.id))
            let wanted = pendingSelection.intersection(ids)
            if let first = wanted.first {
                selection = wanted
                selectionAnchor = first
                cursor = first
                scrollTarget = first
            } else {
                selection.formIntersection(ids)
            }
        case .failure(let error):
            items = []
            selection = []
            errorMessage = describe(error)
        }
        pendingSelection = []
        refreshDisplayed()
    }

    /// Folder item counts come in a second pass so slow or permission-gated folders
    /// never hold up the listing itself.
    private func countChildren() {
        countTask?.cancel()
        let folders = items.filter(\.isFolder).map(\.url)
        guard !folders.isEmpty else { return }
        let requested = location
        countTask = Task { [weak self] in
            let counts = await Task.detached(priority: .utility) {
                Dictionary(uniqueKeysWithValues: folders.map { ($0, FileItem.countChildren(of: $0)) })
            }.value
            guard let self, !Task.isCancelled, self.location == requested else { return }
            self.items = self.items.map { item in
                var item = item
                if let count = counts[item.url] { item.childCount = count }
                return item
            }
            self.refreshDisplayed()
        }
    }

    private func describe(_ error: Error) -> String {
        let nsError = error as NSError
        let denied = nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileReadNoPermissionError
        if denied && isTrash {
            return "Macutilus needs Full Disk Access to show the Trash. Enable it in System Settings › Privacy & Security › Full Disk Access."
        }
        return error.localizedDescription
    }

    private func startWatching() {
        watcher = nil
        guard let url = folderURL else { return }
        watcher = DirectoryWatcher(url: url) { [weak self] in
            MainActor.assumeIsolated { self?.scheduleReload() }
        }
    }

    private func scheduleReload() {
        reloadWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.reload() }
        }
        reloadWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    func refreshDisplayed() {
        let settings = AppSettings.shared
        let results = hasActiveSearch ? searchResults : nil
        var list = results ?? items
        if !settings.showHidden { list.removeAll { $0.isHidden } }
        list.sort(using: sortOrder)
        if settings.foldersFirst {
            list = list.filter(\.isFolder) + list.filter { !$0.isFolder }
        }
        if results != nil, let folderURL {
            list = SearchRanking.nearestFirst(list, to: folderURL, url: \.url)
        }
        displayedItems = list
    }

    // MARK: Search

    /// How long typing must pause before the search runs.
    private static let searchDelay = Duration.milliseconds(100)

    func beginSearch() {
        isEditingLocation = false
        isSearching = true
    }

    func endSearch() {
        searchTask?.cancel()
        isSearching = false
        searchText = ""
        searchResults = nil
        refreshDisplayed()
        viewFocusRequest += 1
    }

    func toggleSearch() { isSearching ? endSearch() : beginSearch() }

    /// Typing in the file view starts a search with what was typed, like Nautilus.
    func typeIntoSearch(_ characters: String) {
        beginSearch()
        searchText += characters
        searchFocusRequest += 1
    }

    /// Moves keyboard focus from the search field to the files, selecting the first if none is.
    func focusFiles() {
        // Don't select from the previous results when the key comes right after typing.
        if let pendingQuery { filterCurrentFolder(pendingQuery) }
        guard !displayedItems.isEmpty else { return }
        moveCursor(by: 0, extend: false)
        viewFocusRequest += 1
    }

    /// Letters, digits and punctuation typed outside a text field go to the search.
    func handleTyping(_ press: KeyPress) -> KeyPress.Result {
        guard press.modifiers.isDisjoint(with: [.command, .control, .option]),
              let character = press.characters.first,
              character.isLetter || character.isNumber || character.isPunctuation else { return .ignored }
        typeIntoSearch(press.characters)
        return .handled
    }

    private func filterCurrentFolder(_ query: String) {
        pendingQuery = nil
        searchResults = items.filter { $0.name.localizedCaseInsensitiveContains(query) }
        refreshDisplayed()
    }

    /// Once typing pauses, filters the current folder and then merges recursive Spotlight results.
    private func runSearch() {
        searchTask?.cancel()
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        pendingQuery = nil
        guard isSearching, !query.isEmpty else {
            searchResults = nil
            refreshDisplayed()
            return
        }
        pendingQuery = query
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: Self.searchDelay)
            guard let self, !Task.isCancelled else { return }
            self.filterCurrentFolder(query)
            guard let root = self.folderURL else { return }
            let urls = await Spotlight.search(name: query, in: root)
            if Task.isCancelled { return }
            let found = await DirectoryLoader.items(for: urls)
            if Task.isCancelled { return }
            var merged = self.searchResults ?? []
            var seen = Set(merged.map(\.id))
            for item in found where seen.insert(item.id).inserted {
                merged.append(item)
            }
            self.searchResults = merged
            self.refreshDisplayed()
        }
    }

    // MARK: Selection

    private func index(of id: URL) -> Int? { displayedItems.firstIndex { $0.id == id } }

    func click(_ item: FileItem) {
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
            selectionAnchor = item.id
        } else if flags.contains(.shift), let anchor = selectionAnchor,
                  let a = index(of: anchor), let b = index(of: item.id) {
            selection = Set(displayedItems[min(a, b)...max(a, b)].map(\.id))
        } else {
            selection = [item.id]
            selectionAnchor = item.id
        }
        cursor = item.id
    }

    func selectAll() { selection = Set(displayedItems.map(\.id)) }

    func moveCursor(by delta: Int, extend: Bool) {
        guard !displayedItems.isEmpty else { return }
        let ids = displayedItems.map(\.id)
        let clamp = { (i: Int) in min(max(i, 0), ids.count - 1) }
        let newIndex: Int
        if let cursor, selection.contains(cursor), let i = ids.firstIndex(of: cursor) {
            newIndex = clamp(i + delta)
        } else if let i = ids.firstIndex(where: selection.contains) {
            newIndex = clamp(i + delta)
        } else {
            newIndex = delta >= 0 ? 0 : ids.count - 1
        }
        let target = ids[newIndex]
        if extend, let anchor = selectionAnchor, let a = ids.firstIndex(of: anchor) {
            selection = Set(ids[min(a, newIndex)...max(a, newIndex)])
        } else {
            selection = [target]
            selectionAnchor = target
        }
        cursor = target
        scrollTarget = target
    }

    // MARK: Opening

    func open(_ targets: [FileItem]? = nil, inNewTab: Bool = false) {
        let list = targets ?? selectedItems
        let folders = list.filter(\.isFolder)
        let files = list.filter { !$0.isFolder }
        for file in files { NSWorkspace.shared.open(file.url) }
        for (index, folder) in folders.enumerated() {
            let destination = Location.at(folder.isSymlink ? folder.url.resolvingSymlinksInPath() : folder.url)
            if index == 0 && folders.count == 1 && !inNewTab {
                navigate(to: destination)
            } else {
                window?.newTab(destination, activate: false)
            }
        }
    }

    func toggleQuickLook() {
        if quickLookURL != nil {
            quickLookURL = nil
        } else if let cursor, selection.contains(cursor) {
            quickLookURL = cursor
        } else {
            quickLookURL = selectedItems.first?.url
        }
    }

    // MARK: File operations

    private var undoManager: UndoManager? { window?.undoManager }

    func copy(_ targets: [FileItem]? = nil, cut: Bool) {
        let urls = (targets ?? selectedItems).map(\.url)
        guard !urls.isEmpty else { return }
        ClipboardState.shared.write(urls, cut: cut)
    }

    func paste(into destination: URL? = nil, forceMove: Bool = false) {
        guard let destination = destination ?? folderURL else { return }
        let clipboard = ClipboardState.shared.read()
        guard !clipboard.urls.isEmpty else { return }
        let move = clipboard.isCut || forceMove
        OperationCenter.shared.transfer(clipboard.urls, to: destination, mode: move ? .move : .copy,
                                        undoManager: undoManager) { [weak self] created in
            self?.didCreate(created)
        }
        if clipboard.isCut { ClipboardState.shared.clearCut() }
    }

    @discardableResult
    func handleDrop(_ urls: [URL], onto destination: URL?) -> Bool {
        guard let destination = (destination ?? folderURL)?.normalized else { return false }
        let sources = DragSession.resolve(urls).map(\.normalized).filter { $0 != destination }
        guard !sources.isEmpty else { return false }
        let mode: TransferMode
        if NSEvent.modifierFlags.contains(.option) {
            mode = .copy
        } else {
            mode = sources.allSatisfy { Self.onSameVolume($0, destination) } ? .move : .copy
        }
        if mode == .move && sources.allSatisfy({ $0.deletingLastPathComponent().normalized == destination }) {
            return false
        }
        OperationCenter.shared.transfer(sources, to: destination, mode: mode, undoManager: undoManager) { [weak self] created in
            self?.didCreate(created)
        }
        return true
    }

    private static func onSameVolume(_ a: URL, _ b: URL) -> Bool {
        let volumeA = (try? a.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject
        let volumeB = (try? b.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject
        return volumeA != nil && volumeA == volumeB
    }

    private func didCreate(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        pendingSelection = Set(urls)
        reload()
    }

    func trash(_ targets: [FileItem]? = nil) {
        let list = targets ?? selectedItems
        guard !list.isEmpty else { return }
        if isTrash {
            deletePermanently(list)
            return
        }
        OperationCenter.shared.trash(list.map(\.url), undoManager: undoManager) { [weak self] in self?.reload() }
    }

    func deletePermanently(_ targets: [FileItem]? = nil) {
        let list = targets ?? selectedItems
        guard !list.isEmpty else { return }
        let title = list.count == 1
            ? "Permanently delete “\(list[0].name)”?"
            : "Permanently delete the \(list.count) selected items?"
        guard Dialogs.confirm(title: title, message: "If you delete an item, it will be permanently lost.",
                              action: "Delete") else { return }
        OperationCenter.shared.deletePermanently(list.map(\.url)) { [weak self] in self?.reload() }
    }

    func emptyTrash() {
        guard isTrash, !items.isEmpty else { return }
        guard Dialogs.confirm(title: "Empty all items from Trash?",
                              message: "All items in the Trash will be permanently deleted.",
                              action: "Empty Trash") else { return }
        OperationCenter.shared.deletePermanently(items.map(\.url)) { [weak self] in self?.reload() }
    }

    /// One item gets the simple rename dialog, several get batch rename.
    func promptRename(_ targets: [FileItem]? = nil) {
        let list = targets ?? selectedItems
        if list.count > 1 {
            sheet = .batchRename(list)
        } else if let item = list.first {
            sheet = .rename(item)
        }
    }

    func rename(_ item: FileItem, to newName: String) throws {
        let url = try OperationCenter.shared.rename(item.url, to: newName, undoManager: undoManager)
        if AppSettings.shared.isStarred(item.url) {
            AppSettings.shared.setStarred([item.url], false)
            AppSettings.shared.setStarred([url], true)
        }
        didCreate([url])
    }

    func batchRename(_ entries: [BatchRename.Entry]) throws {
        let renames = entries.filter(\.isChanged).map { entry in
            (from: entry.item.url,
             to: entry.item.url.deletingLastPathComponent().appendingPathComponent(entry.newName).normalized)
        }
        try OperationCenter.shared.batchRename(renames, undoManager: undoManager)
        let settings = AppSettings.shared
        let starredRenames = renames.filter { settings.isStarred($0.from) }
        settings.setStarred(starredRenames.map(\.from), false)
        settings.setStarred(starredRenames.map(\.to), true)
        didCreate(renames.map(\.to))
    }

    func promptNewFolder() {
        guard let folderURL else { return }
        sheet = .newFolder(folderURL)
    }

    func createFolder(named name: String, in parent: URL) throws {
        let url = try OperationCenter.shared.createFolder(named: name, in: parent, undoManager: undoManager)
        didCreate([url])
    }

    func showProperties(_ targets: [FileItem]? = nil) {
        var list = targets ?? selectedItems
        if list.isEmpty, let folderURL, let current = FileItem(url: folderURL) { list = [current] }
        guard !list.isEmpty else { return }
        sheet = .properties(list)
    }

    func toggleStar(_ targets: [FileItem]? = nil) {
        let list = targets ?? selectedItems
        guard !list.isEmpty else { return }
        let settings = AppSettings.shared
        let allStarred = list.allSatisfy { settings.isStarred($0.url) }
        settings.setStarred(list.map(\.url), !allStarred)
    }

    func copyPath(_ targets: [FileItem]? = nil) {
        let list = targets ?? selectedItems
        Actions.copyPaths(list.isEmpty ? folderURL.map { [$0] } ?? [] : list.map(\.url))
    }

    func bookmarkCurrentLocation() {
        if let folderURL { AppSettings.shared.addBookmark(folderURL) }
    }

    // MARK: Keyboard

    static let f2Key = String(Character(UnicodeScalar(UInt32(NSF2FunctionKey))!))

    /// The Backspace key sends U+007F, but SwiftUI's `.delete` is U+0008.
    static let backspaceKey = KeyEquivalent("\u{7F}")

    /// Keys shared by the grid and list views (Nautilus bindings).
    func handleKey(_ press: KeyPress) -> KeyPress.Result {
        if press.modifiers.contains(.command) { return .ignored }
        switch press.key {
        case .return:
            open()
        case .space:
            toggleQuickLook()
        case .delete, Self.backspaceKey:
            if hasActiveSearch {
                searchText.removeLast()
                searchFocusRequest += 1
            } else {
                goUp()
            }
        case .deleteForward:
            trash()
        case .escape:
            if isSearching { endSearch() } else if !selection.isEmpty { selection = [] } else { return .ignored }
        default:
            if press.characters == Self.f2Key {
                promptRename()
            } else {
                return handleTyping(press)
            }
        }
        return .handled
    }
}
