import Foundation
import Testing
@testable import Macutilus

struct SearchRankingTests {
    private let folder = URL(fileURLWithPath: "/a/b")

    private func rank(_ paths: [String], in folder: URL? = nil) -> [String] {
        SearchRanking.nearestFirst(paths, to: folder ?? self.folder) { URL(fileURLWithPath: $0) }
    }

    @Test func nearerItemsComeFirst() {
        #expect(rank(["/a/b/c/d/x", "/a/b/c/x", "/a/b/x"]) == ["/a/b/x", "/a/b/c/x", "/a/b/c/d/x"])
    }

    @Test func equallyNearItemsKeepTheirOrder() {
        #expect(rank(["/a/b/z/2", "/a/b/9", "/a/b/c/1", "/a/b/3"]) == ["/a/b/9", "/a/b/3", "/a/b/z/2", "/a/b/c/1"])
    }

    @Test func itemsOutsideTheFolderComeLast() {
        #expect(rank(["/a/bc/x", "/x", "/a/b/c/d/x"]) == ["/a/b/c/d/x", "/a/bc/x", "/x"])
    }

    @Test func worksFromTheRootFolder() {
        #expect(rank(["/a/x", "/x"], in: URL(fileURLWithPath: "/")) == ["/x", "/a/x"])
    }
}
