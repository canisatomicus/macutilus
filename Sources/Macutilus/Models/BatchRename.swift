import Foundation

struct BatchRenameOptions: Equatable {
    enum Mode: String, CaseIterable, Identifiable {
        case template, replace
        var id: String { rawValue }
        var title: String { self == .template ? "Rename Using a Template" : "Find and Replace Text" }
    }

    enum Order: String, CaseIterable, Identifiable {
        case nameAscending, nameDescending, firstModified, lastModified
        var id: String { rawValue }
        var title: String {
            switch self {
            case .nameAscending: "Original Name (Ascending)"
            case .nameDescending: "Original Name (Descending)"
            case .firstModified: "First Modified"
            case .lastModified: "Last Modified"
            }
        }
    }

    var mode: Mode = .template
    var template = BatchRename.Tag.originalName.token
    var order: Order = .nameAscending
    var find = ""
    var replacement = ""
    var matchCase = false
}

/// Nautilus-style batch rename: name generation and conflict detection.
/// Extensions are preserved; templates and replacements apply to the base name.
enum BatchRename {
    enum Tag: CaseIterable {
        case originalName, number, number2, number3, dateModified

        var token: String {
            switch self {
            case .originalName: "[Original File Name]"
            case .number: "[1, 2, 3]"
            case .number2: "[01, 02, 03]"
            case .number3: "[001, 002, 003]"
            case .dateModified: "[Date Modified]"
            }
        }

        var title: String { String(token.dropFirst().dropLast()) }
        var isNumber: Bool { [.number, .number2, .number3].contains(self) }

        func value(for item: FileItem, base: String, index: Int) -> String {
            switch self {
            case .originalName: base
            case .number: String(index + 1)
            case .number2: String(format: "%02d", index + 1)
            case .number3: String(format: "%03d", index + 1)
            case .dateModified: item.modified.map { Self.dateFormatter.string(from: $0) } ?? ""
            }
        }

        private static let dateFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter
        }()
    }

    struct Entry: Identifiable {
        let item: FileItem
        let newName: String
        let problem: String?
        var id: URL { item.id }
        var isChanged: Bool { newName != item.name }
    }

    static func templateUsesNumbering(_ template: String) -> Bool {
        Tag.allCases.contains { $0.isNumber && template.contains($0.token) }
    }

    static func preview(_ items: [FileItem], options: BatchRenameOptions) -> [Entry] {
        let list = ordered(items, by: options.mode == .template ? options.order : .nameAscending)
        let names = list.enumerated().map { newName(for: $1, index: $0, options: options) }
        return validate(list, names)
    }

    static func ordered(_ items: [FileItem], by order: BatchRenameOptions.Order) -> [FileItem] {
        switch order {
        case .nameAscending:
            items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .nameDescending:
            items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedDescending }
        case .firstModified:
            items.sorted { $0.sortDate < $1.sortDate }
        case .lastModified:
            items.sorted { $0.sortDate > $1.sortDate }
        }
    }

    static func split(_ item: FileItem) -> (base: String, ext: String) {
        let ext = (item.name as NSString).pathExtension
        guard !item.isFolder, !ext.isEmpty else { return (item.name, "") }
        return ((item.name as NSString).deletingPathExtension, "." + ext)
    }

    static func newName(for item: FileItem, index: Int, options: BatchRenameOptions) -> String {
        let (base, ext) = split(item)
        switch options.mode {
        case .template:
            return expand(options.template, item: item, base: base, index: index) + ext
        case .replace:
            guard !options.find.isEmpty else { return item.name }
            let replaced = base.replacingOccurrences(of: options.find, with: options.replacement,
                                                     options: options.matchCase ? [] : [.caseInsensitive])
            return replaced + ext
        }
    }

    /// Single left-to-right pass, so tag-like text inside original names is never re-expanded.
    private static func expand(_ template: String, item: FileItem, base: String, index: Int) -> String {
        var result = ""
        var rest = Substring(template)
        while !rest.isEmpty {
            let next = Tag.allCases
                .compactMap { tag in rest.range(of: tag.token).map { (tag, $0) } }
                .min { $0.1.lowerBound < $1.1.lowerBound }
            guard let (tag, range) = next else {
                result += rest
                break
            }
            result += rest[..<range.lowerBound]
            result += tag.value(for: item, base: base, index: index)
            rest = rest[range.upperBound...]
        }
        return result
    }

    /// Flags empty/invalid names, duplicates within the batch, and clashes with files outside it.
    /// Comparisons are case-insensitive, matching the default APFS behaviour.
    static func validate(_ items: [FileItem], _ names: [String]) -> [Entry] {
        let key = { (item: FileItem, name: String) in
            (item.url.deletingLastPathComponent().path + "/" + name).lowercased()
        }
        let sourceKeys = Set(items.map { key($0, $0.name) })
        var counts: [String: Int] = [:]
        for (item, name) in zip(items, names) { counts[key(item, name), default: 0] += 1 }

        return zip(items, names).map { item, name in
            let target = key(item, name)
            let problem: String?
            if name.trimmingCharacters(in: .whitespaces).isEmpty {
                problem = "The name can’t be empty."
            } else if name.contains("/") {
                problem = "Names can’t contain “/”."
            } else if name == "." || name == ".." {
                problem = "“\(name)” is not a valid name."
            } else if counts[target, default: 0] > 1 {
                problem = "Several items would be named “\(name)”."
            } else if !sourceKeys.contains(target),
                      FileManager.default.fileExists(atPath: item.url.deletingLastPathComponent().appendingPathComponent(name).path) {
                problem = "An item named “\(name)” already exists."
            } else {
                problem = nil
            }
            return Entry(item: item, newName: name, problem: problem)
        }
    }
}

extension FileOps {
    /// Renames in two phases (via temporary names) so swaps and chains like a→b, b→c work.
    /// Rolls everything back if any step fails.
    static func batchRename(_ renames: [(from: URL, to: URL)]) throws {
        let fm = FileManager.default
        var staged: [(temp: URL, from: URL, to: URL)] = []
        do {
            for rename in renames {
                let temp = rename.from.deletingLastPathComponent()
                    .appendingPathComponent(".macutilus-rename-\(UUID().uuidString)")
                try fm.moveItem(at: rename.from, to: temp)
                staged.append((temp, rename.from, rename.to))
            }
        } catch {
            for step in staged.reversed() { try? fm.moveItem(at: step.temp, to: step.from) }
            throw error
        }

        var finished: [(temp: URL, from: URL, to: URL)] = []
        do {
            for step in staged {
                try fm.moveItem(at: step.temp, to: step.to)
                finished.append(step)
            }
        } catch {
            for step in finished.reversed() { try? fm.moveItem(at: step.to, to: step.temp) }
            for step in staged.reversed() { try? fm.moveItem(at: step.temp, to: step.from) }
            throw error
        }
    }
}
