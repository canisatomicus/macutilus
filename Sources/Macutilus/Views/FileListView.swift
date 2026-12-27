import SwiftUI

struct FileListView: View {
    @ObservedObject var tab: BrowserTab
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var clipboard = ClipboardState.shared
    @FocusState private var focused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            Table(of: FileItem.self, selection: $tab.selection, sortOrder: $tab.sortOrder) {
                TableColumn("Name", value: \FileItem.name, comparator: .localizedStandard) { item in
                    HStack(spacing: 6) {
                        FileIconView(item: item, size: 18)
                        Text(item.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if settings.isStarred(item.url) {
                            Image(systemName: "star.fill")
                                .font(.caption2)
                                .foregroundStyle(Adw.star)
                        }
                    }
                    .opacity(clipboard.isCut(item.url) ? 0.45 : (item.isHidden ? 0.7 : 1))
                }
                .width(min: 180, ideal: 340)

                TableColumn("Size", value: \FileItem.sortSize) { item in
                    Text(item.sizeDescription).foregroundStyle(.secondary)
                }
                .width(min: 60, ideal: 90)

                TableColumn("Modified", value: \FileItem.sortDate) { item in
                    Text(item.modifiedDescription).foregroundStyle(.secondary)
                }
                .width(min: 80, ideal: 120)

                TableColumn("Type", value: \FileItem.kind, comparator: .localizedStandard) { item in
                    Text(item.kind).foregroundStyle(.secondary).lineLimit(1)
                }
                .width(min: 80, ideal: 150)
            } rows: {
                ForEach(tab.displayedItems) { item in
                    TableRow(item)
                        .itemProvider {
                            DragSession.begin(tab.contextTargets(for: item).map(\.url))
                            return NSItemProvider(object: item.url as NSURL)
                        }
                        .dropDestination(for: URL.self) { urls in
                            tab.handleDrop(urls, onto: item.isFolder ? item.url : nil)
                        }
                }
            }
            .contextMenu(forSelectionType: URL.self) { ids in
                ItemContextMenu(tab: tab, targets: tab.items(for: ids))
            } primaryAction: { ids in
                tab.open(tab.items(for: ids))
            }
            .tableStyle(.inset(alternatesRowBackgrounds: false))
            .scrollContentBackground(.hidden)
            .focused($focused)
            .onKeyPress(phases: .down) { press in
                // Arrow keys and Return belong to the table itself.
                switch press.key {
                case .upArrow, .downArrow, .leftArrow, .rightArrow, .return: return .ignored
                default: return tab.handleKey(press)
                }
            }
            .onChange(of: tab.scrollTarget) { _, target in
                if let target { proxy.scrollTo(target) }
            }
            // The view reappears when results do; don't take focus from the search field.
            .onAppear {
                // The table can't take focus until it is in the window.
                DispatchQueue.main.async { if !tab.isSearching { focused = true } }
            }
            .onChange(of: tab.viewFocusRequest) { focused = true }
        }
    }
}
