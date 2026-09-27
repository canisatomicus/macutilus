import SwiftUI

struct BatchRenameSheet: View {
    let items: [FileItem]
    let commit: ([BatchRename.Entry]) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var options = BatchRenameOptions()
    @State private var failure: String?
    @FocusState private var focusedField: Field?

    private enum Field { case find }

    var body: some View {
        let entries = BatchRename.preview(items, options: options)
        let problems = entries.compactMap(\.problem)
        let changedCount = entries.filter(\.isChanged).count

        VStack(alignment: .leading, spacing: 14) {
            Text("Rename \(items.count) Items").font(.headline)

            Picker("Mode", selection: $options.mode) {
                ForEach(BatchRenameOptions.Mode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if options.mode == .template {
                templateControls
            } else {
                replaceControls
            }

            List(entries) { entry in
                PreviewRow(entry: entry)
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            .frame(minHeight: 220)

            HStack(alignment: .firstTextBaseline) {
                if let failure {
                    Label(failure, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                } else if let first = problems.first {
                    Label(problems.count == 1 ? first : "\(problems.count) conflicts — \(first)",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                } else {
                    Text(changedCount == 1 ? "1 item will be renamed" : "\(changedCount) items will be renamed")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Rename") { save(entries) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!problems.isEmpty || changedCount == 0)
            }
            .font(.callout)
            .lineLimit(1)
        }
        .padding(20)
        .frame(width: 580, height: 540)
        .onChange(of: options.mode) { _, mode in
            failure = nil
            if mode == .replace { focusedField = .find }
        }
        .onChange(of: options) { failure = nil }
    }

    private var templateControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TemplateField(text: $options.template)
                Menu("Add") {
                    ForEach(BatchRename.Tag.allCases, id: \.self) { tag in
                        Button(tag.title) { options.template += tag.token }
                    }
                }
                .fixedSize()
            }
            Picker("Automatic Numbering Order", selection: $options.order) {
                ForEach(BatchRenameOptions.Order.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            .fixedSize()
            .disabled(!BatchRename.templateUsesNumbering(options.template))
        }
    }

    private var replaceControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("Existing Text").gridColumnAlignment(.trailing)
                    TextField("Text to find", text: $options.find)
                        .textFieldStyle(.roundedBorder)
                        .focused($focusedField, equals: .find)
                }
                GridRow {
                    Text("Replace With")
                    TextField("Replacement", text: $options.replacement)
                        .textFieldStyle(.roundedBorder)
                }
            }
            Toggle("Match case", isOn: $options.matchCase)
        }
    }

    private func save(_ entries: [BatchRename.Entry]) {
        do {
            try commit(entries)
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// Focuses on appear with the cursor after the default template (instead of selecting it), so typing appends.
private struct TemplateField: View {
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if #available(macOS 15, *) {
                CursorAtEndField(text: $text)
            } else {
                TextField("Template", text: $text).textFieldStyle(.roundedBorder)
            }
        }
        .focused($focused)
        .onAppear { focused = true }
    }
}

@available(macOS 15, *)
private struct CursorAtEndField: View {
    @Binding var text: String
    @State private var selection: TextSelection?

    var body: some View {
        TextField("Template", text: $text, selection: $selection)
            .textFieldStyle(.roundedBorder)
            .onAppear {
                DispatchQueue.main.async { selection = TextSelection(insertionPoint: text.endIndex) }
            }
    }
}

private struct PreviewRow: View {
    let entry: BatchRename.Entry

    var body: some View {
        HStack(spacing: 8) {
            Text(entry.item.name)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "arrow.right")
                .foregroundStyle(.tertiary)
            Text(entry.newName)
                .fontWeight(entry.isChanged ? .medium : .regular)
                .foregroundStyle(entry.problem != nil ? .red : (entry.isChanged ? .primary : .secondary))
                .frame(maxWidth: .infinity, alignment: .leading)
            if entry.problem != nil {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
        }
        .lineLimit(1)
        .truncationMode(.middle)
        .help(entry.problem ?? "")
    }
}
