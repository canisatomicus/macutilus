import SwiftUI
import QuickLook

struct BrowserView: View {
    @ObservedObject var tab: BrowserTab
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Adw.viewBackground)
            .overlay(alignment: .bottomTrailing) { StatusOverlay(tab: tab) }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if tab.isTrash { TrashBar(tab: tab) }
            }
            .quickLookPreview($tab.quickLookURL, in: tab.quickLookURLs)
            .sheet(item: $tab.sheet) { sheetView($0) }
            .navigationTitle(tab.location.title)
            .dropDestination(for: URL.self) { urls, _ in tab.handleDrop(urls, onto: nil) }
    }

    @ViewBuilder
    private var content: some View {
        if let message = tab.errorMessage {
            placeholder("exclamationmark.triangle", "Unable to Open \(tab.location.title)", message)
        } else if tab.displayedItems.isEmpty && !tab.isLoading {
            emptyState
        } else if settings.viewMode == .grid {
            IconGridView(tab: tab)
        } else {
            FileListView(tab: tab)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if tab.hasActiveSearch {
            placeholder("magnifyingglass", "No Results Found", "Try a different search.")
        } else if tab.location == .starred {
            placeholder("star", "No Starred Files", "Star files and folders to find them here.")
        } else if tab.location == .recent {
            placeholder("clock", "No Recent Files", "Files you open will appear here.")
        } else if tab.isTrash {
            placeholder("trash", "Trash is Empty", "")
        } else {
            placeholder("folder", "Folder is Empty", "")
        }
    }

    private func placeholder(_ icon: String, _ title: String, _ message: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: icon)
        } description: {
            if !message.isEmpty { Text(message) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .contextMenu { ItemContextMenu(tab: tab, targets: []) }
    }

    @ViewBuilder
    private func sheetView(_ sheet: TabSheet) -> some View {
        switch sheet {
        case .rename(let item):
            NameEntrySheet(title: item.isFolder ? "Rename Folder" : "Rename File",
                           actionTitle: "Rename",
                           initialName: item.name,
                           directory: item.url.deletingLastPathComponent(),
                           originalName: item.name) { try tab.rename(item, to: $0) }
        case .batchRename(let items):
            BatchRenameSheet(items: items) { try tab.batchRename($0) }
        case .newFolder(let directory):
            NameEntrySheet(title: "New Folder",
                           actionTitle: "Create",
                           initialName: "Untitled Folder",
                           directory: directory,
                           originalName: nil) { try tab.createFolder(named: $0, in: directory) }
        case .properties(let items):
            PropertiesSheet(items: items)
        }
    }
}

private struct StatusOverlay: View {
    @ObservedObject var tab: BrowserTab

    var body: some View {
        Group {
            if let text = tab.statusText {
                Text(text)
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.1)))
            } else if tab.isLoading {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: 480, alignment: .trailing)
        .padding(12)
        .allowsHitTesting(false)
    }
}

private struct TrashBar: View {
    @ObservedObject var tab: BrowserTab

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Text("Items in the Trash can be restored with Undo (⌘Z) right after deleting.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Empty Trash…") { tab.emptyTrash() }
                    .disabled(tab.items.isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(.bar)
    }
}
