import SwiftUI

struct SidebarView: View {
    @ObservedObject var window: WindowModel
    @ObservedObject var tab: BrowserTab
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var volumes = VolumesModel.shared
    @Environment(\.openWindow) private var openWindow

    private var selection: Binding<Location?> {
        Binding(get: { tab.location },
                set: { if let location = $0 { tab.navigate(to: location) } })
    }

    var body: some View {
        List(selection: selection) {
            Section {
                row(.recent)
                row(.starred)
                    .dropDestination(for: URL.self) { urls, _ in
                        settings.setStarred(DragSession.resolve(urls), true)
                        return true
                    }
                folderRow(SpecialFolders.home)
                ForEach(SpecialFolders.places, id: \.self) { folderRow($0) }
                row(.at(SpecialFolders.trash))
                    .dropDestination(for: URL.self) { urls, _ in
                        OperationCenter.shared.trash(DragSession.resolve(urls), undoManager: window.undoManager) { tab.reload() }
                        return true
                    }
            }

            if !settings.bookmarks.isEmpty {
                Section("Bookmarks") {
                    ForEach(settings.bookmarks, id: \.self) { url in
                        folderRow(url, removable: true)
                    }
                    .onMove { settings.moveBookmarks(from: $0, to: $1) }
                }
            }

            Section("Devices") {
                ForEach(volumes.volumes) { volume in
                    HStack {
                        Label(volume.name, systemImage: volume.systemImage)
                        Spacer()
                        if volume.isEjectable {
                            Button { volumes.eject(volume) } label: { Image(systemName: "eject.fill") }
                                .buttonStyle(.borderless)
                                .help("Eject")
                        }
                    }
                    .tag(Location.at(volume.url))
                    .contextMenu { folderMenu(volume.url, removable: false) }
                    .dropDestination(for: URL.self) { urls, _ in tab.handleDrop(urls, onto: volume.url) }
                }
            }
        }
        .listStyle(.sidebar)
        .onKeyPress(phases: .down, action: tab.handleTyping)
    }

    private func row(_ location: Location) -> some View {
        Label(location.title, systemImage: location.systemImage)
            .tag(location)
            .contextMenu {
                Button("Open in New Tab") { window.newTab(location) }
            }
    }

    private func folderRow(_ url: URL, removable: Bool = false) -> some View {
        Label(SpecialFolders.displayName(for: url), systemImage: SpecialFolders.sidebarIcon(for: url))
            .tag(Location.at(url))
            .contextMenu { folderMenu(url, removable: removable) }
            .dropDestination(for: URL.self) { urls, _ in tab.handleDrop(urls, onto: url) }
    }

    @ViewBuilder
    private func folderMenu(_ url: URL, removable: Bool) -> some View {
        Button("Open in New Tab") { window.newTab(.at(url)) }
        Button("Open in New Window") { openWindow(value: url) }
        Divider()
        Button("Open in Terminal") { Actions.openInTerminal(url) }
        Button("Copy Path") { Actions.copyPaths([url]) }
        if removable {
            Divider()
            Button("Remove Bookmark") { settings.removeBookmark(url) }
        }
    }
}
