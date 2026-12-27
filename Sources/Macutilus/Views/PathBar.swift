import SwiftUI

/// Nautilus-style location bar: breadcrumbs that turn into a text entry (⌘L) or a search entry (⌘F).
struct PathBar: View {
    @ObservedObject var tab: BrowserTab
    @State private var editText = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        HStack(spacing: 4) {
            if tab.isSearching {
                searchField
            } else if tab.isEditingLocation {
                locationField
            } else {
                breadcrumbs
            }
        }
        .padding(.horizontal, 6)
        .frame(minWidth: 240, idealWidth: 420, maxWidth: 560, minHeight: 28, maxHeight: 28)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Adw.fieldFill))
    }

    // MARK: Search

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search \(tab.location.title)", text: $tab.searchText)
                .textFieldStyle(.plain)
                .background(TextFieldFocuser(request: tab.searchFocusRequest))
                .onExitCommand { tab.endSearch() }
                .onSubmit { tab.focusFiles() }
                .onKeyPress(.downArrow) {
                    tab.focusFiles()
                    return .handled
                }
            if !tab.searchText.isEmpty {
                Button { tab.searchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Location entry

    private var locationField: some View {
        TextField("Location", text: $editText)
            .textFieldStyle(.plain)
            .focused($fieldFocused)
            .onSubmit(commitLocation)
            .onExitCommand { tab.isEditingLocation = false }
            .onAppear {
                editText = tab.folderURL.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? ""
                fieldFocused = true
            }
            .onChange(of: fieldFocused) { _, focused in
                if !focused { tab.isEditingLocation = false }
            }
    }

    private func commitLocation() {
        let path = (editText.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        var isDirectory: ObjCBool = false
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            NSSound.beep()
            return
        }
        let url = URL(fileURLWithPath: path)
        if isDirectory.boolValue {
            tab.navigate(to: .at(url))
        } else {
            tab.navigate(to: .at(url.deletingLastPathComponent()), select: url.normalized)
        }
        tab.isEditingLocation = false
    }

    // MARK: Breadcrumbs

    private var breadcrumbs: some View {
        HStack(spacing: 0) {
            let segments = Self.segments(for: tab.location)
            ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                if index > 0 {
                    Text("/").foregroundStyle(.tertiary).padding(.horizontal, 1)
                }
                PathSegmentButton(tab: tab, segment: segment, isCurrent: index == segments.count - 1)
                    .layoutPriority(index == segments.count - 1 ? 2 : 1)
            }
            Color.clear
                .frame(minWidth: 16, maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { if tab.folderURL != nil { tab.editLocation() } }
        }
    }

    struct Segment {
        let title: String
        let icon: String?
        let url: URL?
    }

    static func segments(for location: Location) -> [Segment] {
        guard let url = location.folderURL else {
            return [Segment(title: location.title, icon: location.systemImage, url: nil)]
        }
        let path = url.path
        let home = SpecialFolders.home.path
        var result: [Segment] = []
        var base: URL
        var remainder: [String]

        if path == home || path.hasPrefix(home + "/") {
            base = SpecialFolders.home
            result.append(Segment(title: "Home", icon: "house", url: base))
            remainder = Array(url.pathComponents.dropFirst(SpecialFolders.home.pathComponents.count))
        } else if url.pathComponents.count >= 3 && url.pathComponents[1] == "Volumes" {
            base = URL(fileURLWithPath: "/Volumes").appendingPathComponent(url.pathComponents[2])
            result.append(Segment(title: url.pathComponents[2], icon: "externaldrive", url: base))
            remainder = Array(url.pathComponents.dropFirst(3))
        } else {
            base = SpecialFolders.root
            result.append(Segment(title: SpecialFolders.rootVolumeName, icon: "internaldrive", url: base))
            remainder = Array(url.pathComponents.dropFirst())
        }
        for component in remainder {
            base = base.appendingPathComponent(component, isDirectory: false)
            result.append(Segment(title: component, icon: nil, url: base))
        }
        return result
    }
}

/// Focuses the text field it is the background of, on appearance and whenever `request` changes.
/// `@FocusState` can't take focus from the window's content for a field in the toolbar.
private struct TextFieldFocuser: NSViewRepresentable {
    let request: Int

    func makeNSView(context: Context) -> FocuserView { FocuserView() }

    func updateNSView(_ view: FocuserView, context: Context) {
        guard view.request != request else { return }
        view.request = request
        view.focusField()
    }

    final class FocuserView: NSView {
        var request: Int?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { focusField() }
        }

        func focusField() {
            // The field may not be in the window until this update is over.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window, let field = self.nearestField() else { return }
                if field.currentEditor() == nil { window.makeFirstResponder(field) }
                // Focusing selects the whole query; put the caret at the end so typing continues it.
                field.currentEditor()?.selectedRange = NSRange(location: field.stringValue.utf16.count, length: 0)
            }
        }

        private func nearestField() -> NSTextField? {
            var ancestor = superview
            while let view = ancestor {
                if let field = Self.editableField(in: view) { return field }
                ancestor = view.superview
            }
            return nil
        }

        private static func editableField(in view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            return view.subviews.lazy.compactMap { editableField(in: $0) }.first
        }
    }
}

private struct PathSegmentButton: View {
    let tab: BrowserTab
    let segment: PathBar.Segment
    let isCurrent: Bool
    @State private var hovering = false
    @State private var targeted = false

    var body: some View {
        HStack(spacing: 4) {
            if let icon = segment.icon { Image(systemName: icon) }
            Text(segment.title)
                .fontWeight(isCurrent ? .semibold : .regular)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(targeted ? Adw.selection : (hovering && segment.url != nil ? Adw.hover : .clear)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture {
            if let url = segment.url { tab.navigate(to: .at(url)) }
        }
        .contextMenu {
            if let url = segment.url {
                Button("Open in New Tab") { tab.window?.newTab(.at(url)) }
                Button("Copy Path") { Actions.copyPaths([url]) }
                Button("Open in Terminal") { Actions.openInTerminal(url) }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = segment.url else { return false }
            return tab.handleDrop(urls, onto: url)
        } isTargeted: { targeted = $0 && segment.url != nil }
    }
}
