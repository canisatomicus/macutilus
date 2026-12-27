import SwiftUI

struct IconGridView: View {
    @ObservedObject var tab: BrowserTab
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var clipboard = ClipboardState.shared
    @FocusState private var focused: Bool
    @State private var columnCount = 4
    @State private var viewportHeight: CGFloat = 0

    private var iconSize: CGFloat { settings.iconSize }
    private var cellWidth: CGFloat { max(iconSize + 36, 92) }
    private let spacing: CGFloat = 6
    private let padding: CGFloat = 14

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top),
                                             count: columnCount),
                              spacing: 10) {
                        ForEach(tab.displayedItems) { item in
                            cell(for: item).id(item.id)
                        }
                    }
                    .padding(padding)
                    .modifier(SelectionDragContainer(tab: tab))
                    .frame(minHeight: geometry.size.height, alignment: .top)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        focused = true
                        tab.selection = []
                    }
                    .contextMenu { ItemContextMenu(tab: tab, targets: []) }
                }
                .onChange(of: tab.scrollTarget) { _, target in
                    if let target { proxy.scrollTo(target) }
                }
            }
            .onAppear {
                updateColumns(geometry.size.width)
                viewportHeight = geometry.size.height
            }
            .onChange(of: geometry.size.width) { _, width in updateColumns(width) }
            .onChange(of: geometry.size.height) { _, height in viewportHeight = height }
            .onChange(of: iconSize) { updateColumns(geometry.size.width) }
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat], action: handleKey)
        // The view reappears when results do; don't take focus from the search field.
        .onAppear { if !tab.isSearching { focused = true } }
        .onChange(of: tab.viewFocusRequest) { focused = true }
    }

    private func cell(for item: FileItem) -> some View {
        IconCell(item: item,
                 iconSize: iconSize,
                 isSelected: tab.selection.contains(item.id),
                 isCut: clipboard.isCut(item.url),
                 isStarred: settings.isStarred(item.url)) { urls in
            tab.handleDrop(urls, onto: item.isFolder ? item.url : nil)
        }
        .gesture(TapGesture(count: 2).onEnded { tab.open([item]) })
        .simultaneousGesture(TapGesture().onEnded {
            focused = true
            tab.click(item)
        })
        .modifier(SelectionDraggable(item: item))
        .contextMenu { ItemContextMenu(tab: tab, targets: tab.contextTargets(for: item)) }
    }

    private func updateColumns(_ width: CGFloat) {
        let available = width - padding * 2 + spacing
        columnCount = max(1, Int(available / (cellWidth + spacing)))
    }

    /// Number of whole rows that fit in the viewport. Row height is estimated from the
    /// icon size plus cell padding and two lines of label text.
    private var rowsPerPage: Int {
        let rowHeight = iconSize + 46 + 10
        return max(1, Int((viewportHeight - padding * 2) / rowHeight))
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        guard !press.modifiers.contains(.command) else { return .ignored }
        let extend = press.modifiers.contains(.shift)
        switch press.key {
        case .leftArrow: tab.moveCursor(by: -1, extend: extend)
        case .rightArrow: tab.moveCursor(by: 1, extend: extend)
        case .upArrow: tab.moveCursor(by: -columnCount, extend: extend)
        case .downArrow: tab.moveCursor(by: columnCount, extend: extend)
        case .home: tab.moveCursor(by: -tab.displayedItems.count, extend: extend)
        case .end: tab.moveCursor(by: tab.displayedItems.count, extend: extend)
        case .pageUp: tab.moveCursor(by: -columnCount * rowsPerPage, extend: extend)
        case .pageDown: tab.moveCursor(by: columnCount * rowsPerPage, extend: extend)
        default:
            // Only navigation keys auto-repeat; holding Return or Delete must not act repeatedly.
            if press.phase == .repeat { return .handled }
            return tab.handleKey(press)
        }
        return .handled
    }
}

/// Dragging a selected item drags the whole selection. Multi-item drags need macOS 26;
/// older systems fall back to dragging just the item under the cursor.
private struct SelectionDragContainer: ViewModifier {
    @ObservedObject var tab: BrowserTab

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content
                .dragContainer(for: URL.self, itemID: \.self) { ids in ids }
                .dragContainerSelection(tab.selectedItems.map(\.id))
        } else {
            content
        }
    }
}

private struct SelectionDraggable: ViewModifier {
    let item: FileItem

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.draggable(containerItemID: item.id)
        } else {
            content.onDrag { NSItemProvider(object: item.url as NSURL) }
        }
    }
}

private struct IconCell: View {
    let item: FileItem
    let iconSize: CGFloat
    let isSelected: Bool
    let isCut: Bool
    let isStarred: Bool
    let onDrop: ([URL]) -> Bool
    @State private var hovering = false
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 4) {
            FileIconView(item: item, size: iconSize)
                .overlay(alignment: .topTrailing) {
                    if isStarred {
                        Image(systemName: "star.fill")
                            .font(.system(size: max(10, iconSize * 0.16)))
                            .foregroundStyle(Adw.star)
                            .shadow(color: .black.opacity(0.3), radius: 1)
                    }
                }
            Text(item.name)
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
                .lineLimit(isSelected ? 5 : 2)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(isSelected ? Adw.selection : (hovering ? Adw.hover : .clear)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Adw.accent, lineWidth: 2)
            .opacity(targeted ? 1 : 0))
        .opacity(isCut ? 0.45 : (item.isHidden ? 0.7 : 1))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .dropDestination(for: URL.self) { urls, _ in
            onDrop(urls)
        } isTargeted: { targeted = $0 && item.isFolder }
    }
}
