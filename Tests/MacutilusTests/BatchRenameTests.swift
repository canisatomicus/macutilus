import Foundation
import Testing
@testable import Macutilus

@Suite struct BatchRenameTests {
    let directory: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("macutilus-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func makeFiles(_ names: [String]) throws -> [FileItem] {
        try names.map { name in
            let url = directory.appendingPathComponent(name)
            try Data(name.utf8).write(to: url)
            return try #require(FileItem(url: url))
        }
    }

    private func names(_ entries: [BatchRename.Entry]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: entries.map { ($0.item.name, $0.newName) })
    }

    @Test func templateNumbersInNameOrderAndKeepsExtensions() throws {
        let items = try makeFiles(["b.txt", "a.txt", "c.jpg"])
        var options = BatchRenameOptions()
        options.mode = .template
        options.template = "Photo [01, 02, 03]"
        let entries = BatchRename.preview(items, options: options)
        #expect(names(entries) == ["a.txt": "Photo 01.txt", "b.txt": "Photo 02.txt", "c.jpg": "Photo 03.jpg"])
        #expect(entries.allSatisfy { $0.problem == nil })
    }

    @Test func descendingOrderReversesNumbering() throws {
        let items = try makeFiles(["a.txt", "b.txt"])
        var options = BatchRenameOptions()
        options.mode = .template
        options.template = "[Original File Name]-[1, 2, 3]"
        options.order = .nameDescending
        #expect(names(BatchRename.preview(items, options: options)) == ["b.txt": "b-1.txt", "a.txt": "a-2.txt"])
    }

    @Test func tagLikeTextInOriginalNameIsNotExpanded() throws {
        let items = try makeFiles(["x [1, 2, 3].txt"])
        var options = BatchRenameOptions()
        options.mode = .template
        options.template = "[Original File Name] - [001, 002, 003]"
        #expect(BatchRename.preview(items, options: options).first?.newName == "x [1, 2, 3] - 001.txt")
    }

    private func maskPreview(_ items: [FileItem], _ find: String, _ replacement: String,
                             matchCase: Bool = false) -> [String: String] {
        var options = BatchRenameOptions()
        options.mode = .replace
        options.find = find
        options.replacement = replacement
        options.matchCase = matchCase
        return names(BatchRename.preview(items, options: options))
    }

    @Test func maskChangesExtensionAndLeavesNonMatchingAlone() throws {
        let items = try makeFiles(["a.jpg", "b.JPG", "notes.txt"])
        #expect(maskPreview(items, "*.jpg", "*.jpeg") ==
                ["a.jpg": "a.jpeg", "b.JPG": "b.jpeg", "notes.txt": "notes.txt"])
    }

    @Test func maskMatchCaseRestrictsMatches() throws {
        let items = try makeFiles(["IMG_1.jpg", "img_2.jpg"])
        #expect(maskPreview(items, "IMG_*", "Holiday *", matchCase: true) ==
                ["IMG_1.jpg": "Holiday 1.jpg", "img_2.jpg": "img_2.jpg"])
        #expect(maskPreview(items, "IMG_*", "Holiday *") ==
                ["IMG_1.jpg": "Holiday 1.jpg", "img_2.jpg": "Holiday 2.jpg"])
    }

    @Test func maskWildcardsFillInOrder() throws {
        let items = try makeFiles(["file01.txt", "file2.txt"])
        #expect(maskPreview(items, "file??.*", "doc-??.*") ==
                ["file01.txt": "doc-01.txt", "file2.txt": "file2.txt"])
    }

    @Test func maskNumberedReferencesReorder() throws {
        let items = try makeFiles(["Artist - Title.mp3"])
        #expect(maskPreview(items, "* - *.*", "\\2 - \\1.\\3") == ["Artist - Title.mp3": "Title - Artist.mp3"])
    }

    @Test func maskCharacterSetsAndRegexCharactersAreLiteral() throws {
        let items = try makeFiles(["a+b (1).txt", "c+d (2).txt", "a.b.txt"])
        // A [set] is a wildcard too, so it fills a slot in the destination.
        #expect(maskPreview(items, "[a]+b (*).txt", "?-*.txt") ==
                ["a+b (1).txt": "a-1.txt", "c+d (2).txt": "c+d (2).txt", "a.b.txt": "a.b.txt"])
        #expect(maskPreview(items, "[!a]*", "Z-?*") ==
                ["a+b (1).txt": "a+b (1).txt", "c+d (2).txt": "Z-c+d (2).txt", "a.b.txt": "a.b.txt"])
    }

    @Test func maskEscapedStarIsLiteralInDestination() throws {
        let items = try makeFiles(["draft.md"])
        #expect(maskPreview(items, "*.md", "\\**.md") == ["draft.md": "*draft.md"])
    }

    @Test func duplicateNamesAreConflicts() throws {
        let items = try makeFiles(["a.txt", "b.txt"])
        var options = BatchRenameOptions()
        options.mode = .template
        options.template = "same"
        #expect(BatchRename.preview(items, options: options).allSatisfy { $0.problem != nil })
    }

    @Test func existingFileOutsideTheBatchIsAConflict() throws {
        let items = try makeFiles(["a.txt", "b.txt"])
        _ = try makeFiles(["taken 1.txt"])
        var options = BatchRenameOptions()
        options.mode = .template
        options.template = "taken [1, 2, 3]"
        let entries = BatchRename.preview(items, options: options)
        #expect(entries.first { $0.item.name == "a.txt" }?.problem != nil)
        #expect(entries.first { $0.item.name == "b.txt" }?.problem == nil)
    }

    @Test func swappingNamesIsAllowedAndWorksOnDisk() throws {
        let items = try makeFiles(["a.txt", "b.txt"])
        let entries = BatchRename.validate(items, ["b.txt", "a.txt"])
        #expect(entries.allSatisfy { $0.problem == nil })

        let renames = entries.map { ($0.item.url, directory.appendingPathComponent($0.newName)) }
        try FileOps.batchRename(renames)
        let aContents = try String(contentsOf: directory.appendingPathComponent("a.txt"), encoding: .utf8)
        let bContents = try String(contentsOf: directory.appendingPathComponent("b.txt"), encoding: .utf8)
        #expect(aContents == "b.txt")
        #expect(bContents == "a.txt")
    }

    @Test func failedBatchRollsBack() throws {
        let items = try makeFiles(["a.txt", "b.txt"])
        let missingFolder = directory.appendingPathComponent("does-not-exist/b-renamed.txt")
        let renames = [(items[0].url, directory.appendingPathComponent("a-renamed.txt")),
                       (items[1].url, missingFolder)]
        #expect(throws: (any Error).self) { try FileOps.batchRename(renames) }
        let remaining = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
        #expect(remaining == ["a.txt", "b.txt"])
    }
}
