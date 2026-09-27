import SwiftUI

struct NavigationButtons: View {
    @ObservedObject var tab: BrowserTab

    var body: some View {
        Button { tab.goBack() } label: { Image(systemName: "chevron.left") }
            .disabled(!tab.canGoBack)
            .help("Back")
        Button { tab.goForward() } label: { Image(systemName: "chevron.right") }
            .disabled(!tab.canGoForward)
            .help("Forward")
    }
}

struct HeaderActions: View {
    @ObservedObject var window: WindowModel
    @ObservedObject var tab: BrowserTab
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button { tab.toggleSearch() } label: {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(tab.isSearching ? Adw.accent : .primary)
        }
        .help("Search")

        Button {
            settings.viewMode = settings.viewMode == .grid ? .list : .grid
        } label: {
            Image(systemName: settings.viewMode == .grid ? "list.bullet" : "square.grid.2x2")
        }
        .help(settings.viewMode == .grid ? "View as List" : "View as Grid")

        Menu {
            ViewOptionsMenu(tab: tab)
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        .help("View Options")

        Menu {
            Button("New Window") { openWindow(value: tab.folderURL ?? SpecialFolders.home) }
            Button("New Tab") { window.newTab() }
            Divider()
            Button("New Folder…") { tab.promptNewFolder() }
                .disabled(tab.folderURL == nil)
            Button("Bookmark This Location") { tab.bookmarkCurrentLocation() }
                .disabled(tab.folderURL == nil)
            if let folder = tab.folderURL {
                Button("Open in Terminal") { Actions.openInTerminal(folder) }
            }
            Divider()
            Toggle("Show Hidden Files", isOn: $settings.showHidden)
            Divider()
            Button("Properties") { tab.showProperties([]) }
                .disabled(tab.folderURL == nil)
        } label: {
            Image(systemName: "line.3.horizontal")
        }
        .help("Main Menu")
    }
}

struct ViewOptionsMenu: View {
    @ObservedObject var tab: BrowserTab
    @ObservedObject private var settings = AppSettings.shared

    private var sortBinding: Binding<SortChoice> {
        Binding(get: { SortChoice(tab.sortOrder) ?? .nameAscending },
                set: { tab.sortOrder = $0.comparators })
    }

    var body: some View {
        Picker("Sort", selection: sortBinding) {
            ForEach(SortChoice.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.inline)
        Divider()
        Toggle("Show Hidden Files", isOn: $settings.showHidden)
        Toggle("Sort Folders Before Files", isOn: $settings.foldersFirst)
        Divider()
        Button("Zoom In") { settings.zoomIn() }
        Button("Zoom Out") { settings.zoomOut() }
        Button("Reset Zoom") { settings.resetZoom() }
    }
}

struct OperationsButton: View {
    @ObservedObject private var center = OperationCenter.shared
    @State private var showingPopover = false

    var body: some View {
        if !center.operations.isEmpty {
            Button { showingPopover.toggle() } label: {
                if center.hasActiveOperations {
                    ProgressView(value: center.overallFraction)
                        .progressViewStyle(.circular)
                        .controlSize(.small)
                } else {
                    Image(systemName: "checkmark.circle")
                }
            }
            .help("File Operations")
            .popover(isPresented: $showingPopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(center.operations) { OperationRow(operation: $0) }
                }
                .padding(14)
                .frame(width: 320)
            }
        }
    }
}

private struct OperationRow: View {
    @ObservedObject var operation: FileOperation

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(operation.title).font(.callout).lineLimit(2)
                ProgressView(value: operation.fraction)
                Text(operation.isFinished ? "Done" : "\(operation.completed) of \(operation.total) — \(operation.currentName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if !operation.isFinished {
                Button { OperationCenter.shared.cancel(operation) } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
                .help("Cancel")
            }
        }
    }
}
