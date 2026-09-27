import SwiftUI

/// Context menu for items, or for the view background when `targets` is empty.
struct ItemContextMenu: View {
    let tab: BrowserTab
    let targets: [FileItem]
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if targets.isEmpty {
            backgroundMenu
        } else {
            itemMenu
        }
    }

    @ViewBuilder
    private var itemMenu: some View {
        let single = targets.count == 1 ? targets[0] : nil
        let allFolders = targets.allSatisfy(\.isFolder)
        let settings = AppSettings.shared

        Button("Open") { tab.open(targets) }
        if allFolders {
            Button("Open in New Tab") { tab.open(targets, inNewTab: true) }
            if let single {
                Button("Open in New Window") { openWindow(value: single.url) }
            }
        }
        if let single, !single.isFolder {
            OpenWithMenu(item: single)
        }
        if let single, single.url.deletingLastPathComponent().normalized != tab.folderURL {
            Button("Open Item Location") { tab.reveal(single) }
        }

        Divider()
        Button("Cut") { tab.copy(targets, cut: true) }
        Button("Copy") { tab.copy(targets, cut: false) }
        if let single, single.isFolder {
            Button("Paste Into Folder") { tab.paste(into: single.url) }
                .disabled(!ClipboardState.shared.canPaste)
        }

        Divider()
        if let single {
            Button("Rename…") { tab.promptRename(single) }
        }
        if tab.isTrash {
            Button("Delete Permanently…") { tab.deletePermanently(targets) }
        } else {
            Button("Move to Trash") { tab.trash(targets) }
        }

        Divider()
        Button(targets.allSatisfy { settings.isStarred($0.url) } ? "Unstar" : "Star") {
            tab.toggleStar(targets)
        }
        if let single, single.isFolder {
            Button("Add to Bookmarks") { settings.addBookmark(single.url) }
            Button("Open in Terminal") { Actions.openInTerminal(single.url) }
        }
        Button("Copy Path") { tab.copyPath(targets) }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(targets.map(\.url)) }

        Divider()
        Button("Properties") { tab.showProperties(targets) }
    }

    @ViewBuilder
    private var backgroundMenu: some View {
        if let folder = tab.folderURL {
            Button("New Folder…") { tab.promptNewFolder() }
            Button("Paste") { tab.paste() }
                .disabled(!ClipboardState.shared.canPaste)
            Button("Select All") { tab.selectAll() }
            Divider()
            Button("Open in Terminal") { Actions.openInTerminal(folder) }
            Button("Bookmark This Location") { tab.bookmarkCurrentLocation() }
            Divider()
        }
        Menu("View Options") { ViewOptionsMenu(tab: tab) }
        if tab.folderURL != nil {
            Divider()
            Button("Properties") { tab.showProperties([]) }
        }
    }
}

private struct OpenWithMenu: View {
    let item: FileItem

    var body: some View {
        Menu("Open With") {
            let workspace = NSWorkspace.shared
            let defaultApp = workspace.urlForApplication(toOpen: item.url)
            ForEach(workspace.urlsForApplications(toOpen: item.url).prefix(15), id: \.self) { app in
                Button {
                    workspace.open([item.url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                } label: {
                    Label {
                        Text(app.deletingPathExtension().lastPathComponent + (app == defaultApp ? " (Default)" : ""))
                    } icon: {
                        Image(nsImage: Self.smallIcon(for: app))
                    }
                }
            }
            Divider()
            Button("Other Application…") { Actions.chooseApplication(toOpen: item.url) }
        }
    }

    private static func smallIcon(for app: URL) -> NSImage {
        let icon = (NSWorkspace.shared.icon(forFile: app.path).copy() as? NSImage) ?? NSImage()
        icon.size = NSSize(width: 16, height: 16)
        return icon
    }
}
