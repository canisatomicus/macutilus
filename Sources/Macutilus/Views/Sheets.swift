import SwiftUI

/// Name entry used for both "Rename" and "New Folder", validated like Nautilus.
struct NameEntrySheet: View {
    let title: String
    let actionTitle: String
    let directory: URL
    let originalName: String?
    let commit: (String) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var failure: String?
    @FocusState private var focused: Bool

    init(title: String, actionTitle: String, initialName: String, directory: URL,
         originalName: String?, commit: @escaping (String) throws -> Void) {
        self.title = title
        self.actionTitle = actionTitle
        self.directory = directory
        self.originalName = originalName
        self.commit = commit
        _name = State(initialValue: initialName)
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var problem: String? {
        if trimmed.isEmpty { return nil }
        if trimmed.contains("/") { return "Names cannot contain “/”." }
        if trimmed == "." || trimmed == ".." { return "“\(trimmed)” is not a valid name." }
        if trimmed != originalName,
           trimmed.lowercased() != originalName?.lowercased(),
           FileManager.default.fileExists(atPath: directory.appendingPathComponent(trimmed).path) {
            return "An item named “\(trimmed)” already exists."
        }
        return nil
    }

    private var hint: String? {
        trimmed.hasPrefix(".") ? "Names starting with a dot are hidden." : nil
    }

    private var canCommit: Bool { !trimmed.isEmpty && problem == nil && trimmed != originalName }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(save)
            if let message = failure ?? problem ?? hint {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(failure != nil || problem != nil ? .red : .secondary)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(actionTitle, action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canCommit)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear { focused = true }
    }

    private func save() {
        guard canCommit else { return }
        do {
            try commit(trimmed)
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}

struct PropertiesSheet: View {
    let items: [FileItem]
    @Environment(\.dismiss) private var dismiss
    @State private var measured: (bytes: Int64, count: Int)?

    private var single: FileItem? { items.count == 1 ? items[0] : nil }

    var body: some View {
        VStack(spacing: 14) {
            if let single {
                FileIconView(item: single, size: 72)
            } else {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 48))
                    .foregroundStyle(.secondary)
            }
            Text(single?.name ?? "\(items.count) items")
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .textSelection(.enabled)

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
                if let single { row("Type", single.kind) }
                row("Size", sizeText)
                if let parent = commonParent { row("Location", (parent.path as NSString).abbreviatingWithTildeInPath) }
                if let single {
                    if let modified = single.modified { row("Modified", modified.formatted(date: .long, time: .shortened)) }
                    if let created = single.created { row("Created", created.formatted(date: .long, time: .shortened)) }
                    if !single.isFolder, let app = NSWorkspace.shared.urlForApplication(toOpen: single.url) {
                        row("Opens With", app.deletingPathExtension().lastPathComponent)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .task {
            let urls = items.map(\.url)
            measured = await Task.detached(priority: .utility) { Self.measure(urls) }.value
        }
    }

    private var commonParent: URL? {
        let parents = Set(items.map { $0.url.deletingLastPathComponent().normalized })
        return parents.count == 1 ? parents.first : nil
    }

    private var sizeText: String {
        guard let measured else { return "Calculating…" }
        let size = ByteCountFormatter.string(fromByteCount: measured.bytes, countStyle: .file)
        if single?.isFolder == false { return size }
        return "\(size) (\(measured.count) items)"
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.trailing)
            Text(value)
                .textSelection(.enabled)
                .lineLimit(3)
        }
    }

    nonisolated private static func measure(_ urls: [URL]) -> (bytes: Int64, count: Int) {
        var bytes: Int64 = 0
        var count = 0
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey]
        for url in urls {
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true,
               let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys) {
                for case let child as URL in enumerator {
                    count += 1
                    bytes += Int64((try? child.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
                }
            } else {
                count += 1
                bytes += Int64(values?.fileSize ?? 0)
            }
        }
        return (bytes, count)
    }
}
