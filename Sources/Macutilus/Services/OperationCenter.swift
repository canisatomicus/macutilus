import AppKit

enum TransferMode { case copy, move }

struct OperationError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

@MainActor
final class FileOperation: ObservableObject, Identifiable {
    let id = UUID()
    let title: String
    let total: Int
    @Published var completed = 0
    @Published var currentName = ""
    @Published var isFinished = false
    @Published var isCancelled = false

    init(title: String, total: Int) {
        self.title = title
        self.total = total
    }

    var fraction: Double { total == 0 ? 1 : Double(completed) / Double(total) }
}

/// Runs file operations in the background, shows their progress and registers undo.
@MainActor
final class OperationCenter: ObservableObject {
    static let shared = OperationCenter()

    @Published private(set) var operations: [FileOperation] = []

    var hasActiveOperations: Bool { operations.contains { !$0.isFinished } }
    var overallFraction: Double {
        let active = operations.filter { !$0.isFinished }
        guard !active.isEmpty else { return 1 }
        return active.map(\.fraction).reduce(0, +) / Double(active.count)
    }

    // MARK: Copy / move

    func transfer(_ sources: [URL], to destination: URL, mode: TransferMode,
                  undoManager: UndoManager?, completion: (([URL]) -> Void)? = nil) {
        let verb = mode == .copy ? "Copying" : "Moving"
        let op = begin("\(verb) \(Formatters.itemCount(sources)) to “\(destination.lastPathComponent)”", sources.count)
        Task {
            var created: [(from: URL, to: URL)] = []
            var errors: [String] = []
            for source in sources {
                if op.isCancelled { break }
                op.currentName = source.lastPathComponent
                let result = await Task.detached { () -> Result<URL?, Error> in
                    Result { try FileOps.transfer(source, into: destination, mode: mode) }
                }.value
                switch result {
                case .success(let url?): created.append((source, url))
                case .success(nil): break
                case .failure(let error): errors.append(error.localizedDescription)
                }
                step(op)
            }
            finish(op, errors: errors)
            if let undoManager, !created.isEmpty {
                undoManager.registerUndo(withTarget: self) { center in
                    switch mode {
                    case .copy: center.trash(created.map(\.to), undoManager: nil)
                    case .move: center.restore(created.map { ($0.to, $0.from) })
                    }
                }
                undoManager.setActionName(mode == .copy ? "Copy" : "Move")
            }
            completion?(created.map(\.to))
        }
    }

    // MARK: Trash / delete

    func trash(_ urls: [URL], undoManager: UndoManager?, completion: (() -> Void)? = nil) {
        let op = begin("Moving \(Formatters.itemCount(urls)) to Trash", urls.count)
        Task {
            var trashed: [(original: URL, inTrash: URL)] = []
            var errors: [String] = []
            for url in urls {
                if op.isCancelled { break }
                op.currentName = url.lastPathComponent
                let result = await Task.detached { () -> Result<URL, Error> in
                    Result {
                        var resulting: NSURL?
                        try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
                        return (resulting as URL?) ?? url
                    }
                }.value
                switch result {
                case .success(let inTrash): trashed.append((url, inTrash))
                case .failure(let error): errors.append(error.localizedDescription)
                }
                step(op)
            }
            finish(op, errors: errors)
            if let undoManager, !trashed.isEmpty {
                undoManager.registerUndo(withTarget: self) { center in
                    center.restore(trashed.map { ($0.inTrash, $0.original) })
                }
                undoManager.setActionName("Move to Trash")
            }
            completion?()
        }
    }

    func deletePermanently(_ urls: [URL], completion: (() -> Void)? = nil) {
        let op = begin("Deleting \(Formatters.itemCount(urls))", urls.count)
        Task {
            var errors: [String] = []
            for url in urls {
                if op.isCancelled { break }
                op.currentName = url.lastPathComponent
                let result = await Task.detached { Result { try FileManager.default.removeItem(at: url) } }.value
                if case .failure(let error) = result { errors.append(error.localizedDescription) }
                step(op)
            }
            finish(op, errors: errors)
            completion?()
        }
    }

    /// Moves items back to exact paths (used by undo).
    func restore(_ moves: [(from: URL, to: URL)]) {
        let op = begin("Restoring \(Formatters.itemCount(moves.map(\.to)))", moves.count)
        Task {
            var errors: [String] = []
            for move in moves {
                let result = await Task.detached {
                    Result { try FileManager.default.moveItem(at: move.from, to: move.to) }
                }.value
                if case .failure(let error) = result { errors.append(error.localizedDescription) }
                step(op)
            }
            finish(op, errors: errors)
        }
    }

    // MARK: Quick synchronous operations

    @discardableResult
    func rename(_ url: URL, to newName: String, undoManager: UndoManager?) throws -> URL {
        let destination = url.deletingLastPathComponent().appendingPathComponent(newName).normalized
        try FileManager.default.moveItem(at: url, to: destination)
        let originalName = url.lastPathComponent
        undoManager?.registerUndo(withTarget: self) { center in
            _ = try? center.rename(destination, to: originalName, undoManager: nil)
        }
        undoManager?.setActionName("Rename")
        return destination
    }

    func batchRename(_ renames: [(from: URL, to: URL)], undoManager: UndoManager?) throws {
        guard !renames.isEmpty else { return }
        try FileOps.batchRename(renames)
        let inverse = renames.map { (from: $0.to, to: $0.from) }
        undoManager?.registerUndo(withTarget: self) { _ in
            do {
                try FileOps.batchRename(inverse)
            } catch {
                Dialogs.showError(title: "Unable to undo rename", message: error.localizedDescription)
            }
        }
        undoManager?.setActionName("Rename \(renames.count) Items")
    }

    func createFolder(named name: String, in parent: URL, undoManager: UndoManager?) throws -> URL {
        let url = parent.appendingPathComponent(name).normalized
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        undoManager?.registerUndo(withTarget: self) { center in
            center.trash([url], undoManager: nil)
        }
        undoManager?.setActionName("New Folder")
        return url
    }

    func cancel(_ op: FileOperation) { op.isCancelled = true }

    // MARK: Bookkeeping

    private func begin(_ title: String, _ total: Int) -> FileOperation {
        let op = FileOperation(title: title, total: total)
        operations.append(op)
        return op
    }

    private func step(_ op: FileOperation) {
        op.completed += 1
        objectWillChange.send()
    }

    private func finish(_ op: FileOperation, errors: [String]) {
        op.isFinished = true
        objectWillChange.send()
        if !errors.isEmpty {
            Dialogs.showError(title: "Some items could not be processed", message: errors.prefix(8).joined(separator: "\n"))
        }
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            operations.removeAll { $0.id == op.id }
        }
    }
}

enum FileOps {
    /// Copies or moves one item into `directory`. Returns nil when there is nothing to do.
    static func transfer(_ source: URL, into directory: URL, mode: TransferMode) throws -> URL? {
        let source = source.normalized
        let directory = directory.normalized
        let sameFolder = source.deletingLastPathComponent().normalized == directory
        if mode == .move && sameFolder { return nil }
        if directory == source || directory.path.hasPrefix(source.path + "/") {
            throw OperationError("You can’t \(mode == .copy ? "copy" : "move") “\(source.lastPathComponent)” into itself.")
        }
        let destination = uniqueDestination(for: source.lastPathComponent, in: directory)
        switch mode {
        case .copy: try FileManager.default.copyItem(at: source, to: destination)
        case .move: try FileManager.default.moveItem(at: source, to: destination)
        }
        return destination.normalized
    }

    /// "name.txt" → "name (copy).txt" → "name (copy 2).txt" … when the name is taken.
    static func uniqueDestination(for name: String, in directory: URL) -> URL {
        let fm = FileManager.default
        var candidate = directory.appendingPathComponent(name)
        let ext = (name as NSString).pathExtension
        let base = (name as NSString).deletingPathExtension
        var attempt = 1
        while fm.fileExists(atPath: candidate.path) || (try? fm.destinationOfSymbolicLink(atPath: candidate.path)) != nil {
            let suffix = attempt == 1 ? " (copy)" : " (copy \(attempt))"
            candidate = directory.appendingPathComponent(ext.isEmpty ? base + suffix : "\(base)\(suffix).\(ext)")
            attempt += 1
        }
        return candidate
    }
}
