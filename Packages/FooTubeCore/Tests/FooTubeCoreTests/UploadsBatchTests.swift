@testable import FooTubeCore
import Foundation
import Testing

/// Catalog double: numbered pages of uploads; the cursor's token is the page index.
private actor FakeUploads: Catalog {
    let pages: [[VideoSummary]]
    let failing: Int?
    private(set) var loaded: [Int] = []

    init(_ pages: [[VideoSummary]], failing: Int? = nil) {
        self.pages = pages
        self.failing = failing
    }

    func moreChannelVideos(_ cursor: PageCursor) async throws(CatalogError) -> ResultsPage {
        guard let index = Int(cursor.token), index != failing else { throw .requestFailed("offline") }
        loaded.append(index)
        return ResultsPage(items: pages[index], next: index + 1 < pages.count ? .page(index + 1) : nil)
    }

    func channel(_: String) async throws(CatalogError) -> ChannelPage {
        throw .requestFailed("unused")
    }

    func search(_: String) async throws(CatalogError) -> ResultsPage {
        throw .requestFailed("unused")
    }

    func moreSearchResults(_: PageCursor) async throws(CatalogError) -> ResultsPage {
        throw .requestFailed("unused")
    }

    func details(_: VideoID) async throws(CatalogError) -> VideoDetails {
        throw .requestFailed("unused")
    }

    func playlists(_: PlaylistsCursor) async throws(CatalogError) -> PlaylistsPage {
        throw .requestFailed("unused")
    }

    func playlistVideos(_: String) async throws(CatalogError) -> ResultsPage {
        throw .requestFailed("unused")
    }

    func morePlaylistVideos(_: PageCursor) async throws(CatalogError) -> ResultsPage {
        throw .requestFailed("unused")
    }

    func suggestions(_: String) async throws(CatalogError) -> [String] {
        throw .requestFailed("unused")
    }
}

private extension PageCursor {
    static func page(_ index: Int) -> PageCursor {
        PageCursor(token: String(index), visitorData: nil, channel: nil)
    }
}

@Suite("Channel uploads over several pages")
struct UploadsBatchTests {
    private func video(_ index: Int, isShort: Bool) -> VideoSummary {
        let id = String(format: "v%010d", index)
        return VideoSummary(id: VideoID(id)!, title: id, channel: nil, duration: "10:00", viewCount: nil, published: nil, thumbnail: nil, isShort: isShort)
    }

    @Test func `pages with only Shorts are passed until a full video shows up`() async {
        let catalog = FakeUploads([[video(1, isShort: true)], [video(2, isShort: true)], [video(3, isShort: false)], [video(4, isShort: false)]])
        let batch = await catalog.moreUploads(after: .page(0), known: [video(0, isShort: false)], wanted: 1) { $0.isFullVideo }
        #expect(batch.videos.map(\.id.rawValue) == (0 ... 3).map { String(format: "v%010d", $0) })
        #expect(batch.next == .page(3))
        #expect(batch.isEnough)
        #expect(await catalog.loaded == [0, 1, 2])
    }

    @Test func `loading stops after five pages without a full video`() async {
        let catalog = FakeUploads((0 ..< 9).map { [video($0, isShort: true)] })
        let batch = await catalog.moreUploads(after: .page(0), known: [], wanted: 1) { $0.isFullVideo }
        #expect(await catalog.loaded.count == UploadsBatch.maxPages)
        #expect(batch.next == .page(UploadsBatch.maxPages))
        #expect(!batch.isEnough)
        #expect(batch.error == nil)
    }

    @Test func `loading stops at the last page`() async {
        let catalog = FakeUploads([[video(1, isShort: true)], [video(1, isShort: true)]])
        let batch = await catalog.moreUploads(after: .page(0), known: [], wanted: 1) { $0.isFullVideo }
        #expect(batch.next == nil)
        #expect(!batch.isEnough)
        #expect(batch.videos.count == 1)
    }

    @Test func `a failing page keeps the videos before it and can be tried again`() async {
        let catalog = FakeUploads([[video(1, isShort: true)], [video(2, isShort: false)]], failing: 1)
        let batch = await catalog.moreUploads(after: .page(0), known: [], wanted: 1) { $0.isFullVideo }
        #expect(batch.videos.count == 1)
        #expect(batch.next == .page(1))
        #expect(batch.error == .requestFailed("offline"))
        #expect(!batch.isEnough)
    }
}
