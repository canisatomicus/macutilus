import SwiftUI
import AppKit

struct AppCommands: Commands {
    @FocusedObject private var window: WindowModel?
    @ObservedObject private var settings = AppSettings.shared

    private var tab: BrowserTab? { window?.activeTab }

    var body: some Commands {
        SidebarCommands()

        CommandGroup(after: .newItem) {
            Button("New Tab") { window?.newTab() }
                .keyboardShortcut("t")
            Button("New Folder…") { tab?.promptNewFolder() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Divider()
            Button("Open") { textOr(#selector(NSResponder.moveToEndOfDocument(_:))) { tab?.open() } }
                .keyboardShortcut(.downArrow)
            Button("Open in New Tab") { tab?.open(inNewTab: true) }
            Button("Properties") { tab?.showProperties() }
                .keyboardShortcut("i")
        }

        CommandGroup(replacing: .saveItem) {
            Button("Close Tab") {
                if let window { window.closeActiveTab() } else { NSApp.keyWindow?.performClose(nil) }
            }
            .keyboardShortcut("w")
        }

        CommandGroup(replacing: .pasteboard) {
            Button("Cut") { textOr(#selector(NSText.cut(_:))) { tab?.copy(cut: true) } }
                .keyboardShortcut("x")
            Button("Copy") { textOr(#selector(NSText.copy(_:))) { tab?.copy(cut: false) } }
                .keyboardShortcut("c")
            Button("Paste") { textOr(#selector(NSText.paste(_:))) { tab?.paste() } }
                .keyboardShortcut("v")
            Button("Move Here") { tab?.paste(forceMove: true) }
                .keyboardShortcut("v", modifiers: [.command, .option])
            Button("Select All") { textOr(#selector(NSText.selectAll(_:))) { tab?.selectAll() } }
                .keyboardShortcut("a")
            Divider()
            Button("Rename…") { tab?.promptRename() }
                .keyboardShortcut(KeyEquivalent(Character(BrowserTab.f2Key)), modifiers: [])
            Button("Move to Trash") {
                textOr(#selector(NSResponder.deleteToBeginningOfLine(_:))) { tab?.trash() }
            }
            .keyboardShortcut(.delete)
            Button("Delete Permanently…") { tab?.deletePermanently() }
                .keyboardShortcut(.delete, modifiers: [.command, .option])
            Divider()
            Button("Star / Unstar") { tab?.toggleStar() }
            Button("Copy Path") { tab?.copyPath() }
                .keyboardShortcut("c", modifiers: [.command, .option])
        }

        CommandGroup(before: .toolbar) {
            Button("Icons") { settings.viewMode = .grid }
                .keyboardShortcut("1")
            Button("List") { settings.viewMode = .list }
                .keyboardShortcut("2")
            Divider()
            Toggle("Show Hidden Files", isOn: $settings.showHidden)
                .keyboardShortcut(".", modifiers: [.command, .shift])
            Toggle("Sort Folders Before Files", isOn: $settings.foldersFirst)
            Button("Zoom In") { settings.zoomIn() }
                .keyboardShortcut("=")
            Button("Zoom Out") { settings.zoomOut() }
                .keyboardShortcut("-")
            Button("Reset Zoom") { settings.resetZoom() }
                .keyboardShortcut("0")
            Divider()
            Button("Search") { tab?.toggleSearch() }
                .keyboardShortcut("f")
            Button("Reload") { tab?.reload() }
                .keyboardShortcut("r")
            Divider()
        }

        CommandMenu("Go") {
            Button("Back") { tab?.goBack() }
                .keyboardShortcut("[")
            Button("Forward") { tab?.goForward() }
                .keyboardShortcut("]")
            Button("Enclosing Folder") {
                textOr(#selector(NSResponder.moveToBeginningOfDocument(_:))) { tab?.goUp() }
            }
            .keyboardShortcut(.upArrow)
            Button("Location…") { tab?.editLocation() }
                .keyboardShortcut("l")
            Divider()
            Button("Recent") { tab?.navigate(to: .recent) }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Button("Starred") { tab?.navigate(to: .starred) }
            Button("Home") { tab?.navigate(to: .at(SpecialFolders.home)) }
                .keyboardShortcut("h", modifiers: [.command, .shift])
            Button("Desktop") { tab?.navigate(to: .at(SpecialFolders.desktop)) }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            Button("Documents") { tab?.navigate(to: .at(SpecialFolders.documents)) }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            Button("Downloads") { tab?.navigate(to: .at(SpecialFolders.downloads)) }
                .keyboardShortcut("l", modifiers: [.command, .option])
            Button("Applications") { tab?.navigate(to: .at(SpecialFolders.applications)) }
                .keyboardShortcut("a", modifiers: [.command, .shift])
            Button("Trash") { tab?.navigate(to: .at(SpecialFolders.trash)) }
            Divider()
            Button("Bookmark This Location") { tab?.bookmarkCurrentLocation() }
                .keyboardShortcut("d")
            Divider()
            Button("Next Tab") { window?.selectTab(offset: 1) }
                .keyboardShortcut("]", modifiers: [.command, .shift])
            Button("Previous Tab") { window?.selectTab(offset: -1) }
                .keyboardShortcut("[", modifiers: [.command, .shift])
        }
    }
}

/// When a text field is being edited, standard shortcuts must keep working on the text.
@MainActor
private func textOr(_ textAction: Selector, _ fileAction: () -> Void) {
    if NSApp.keyWindow?.firstResponder is NSText {
        NSApp.sendAction(textAction, to: nil, from: nil)
    } else {
        fileAction()
    }
}
