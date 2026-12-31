import FooTubeCore
import Observation

/// A channel's playlists with paging, shared by both platforms' playlists view.
@MainActor
@Observable
final class ChannelPlaylistsModel {
    private(set) var playlists: [PlaylistSummary] = []
    private(set) var isLoading = false
    private(set) var error: String?

    private let catalog: any Catalog
    private var next: PlaylistsCursor?

    init(catalog: any Catalog, start: PlaylistsCursor) {
        self.catalog = catalog
        next = start
    }

    /// Everything is loaded and there is nothing to show.
    var isEmpty: Bool {
        playlists.isEmpty && next == nil && !isLoading
    }

    func load() async {
        guard playlists.isEmpty else { return } // `.task` re-runs when navigating back; keep paged results
        await loadPage()
    }

    /// The next page: once the last card appeared, or after an error.
    func loadMore() {
        Task { await loadPage() }
    }

    private func loadPage() async {
        guard let cursor = next, !isLoading else { return }
        isLoading = true
        do throws(CatalogError) {
            let page = try await catalog.playlists(cursor)
            playlists = playlists.appendingUnique(page.items)
            next = page.next
            error = nil
        } catch {
            self.error = error.userMessage
        }
        isLoading = false
    }
}

/// A playlist's videos with paging, shared by both platforms' playlist view.
@MainActor
@Observable
final class PlaylistModel {
    let playlist: PlaylistSummary
    private(set) var videos: [VideoSummary] = []
    private(set) var isLoading = false
    private(set) var error: String?

    private let catalog: any Catalog
    private var next: PageCursor?
    private var hasFirstPage = false
    /// The page being loaded; a second caller waits for it instead of loading it twice.
    private var loading: Task<Void, Never>?

    init(catalog: any Catalog, playlist: PlaylistSummary) {
        self.catalog = catalog
        self.playlist = playlist
    }

    /// Everything is loaded and there is nothing to show.
    var isEmpty: Bool {
        hasFirstPage && videos.isEmpty && next == nil && !isLoading
    }

    /// How many videos the page shows; nil until the last page is loaded. YouTube's own count includes
    /// unavailable and repeated videos, which aren't shown.
    var shownCount: Int? {
        hasFirstPage && next == nil ? videos.count : nil
    }

    func load() async {
        guard !hasFirstPage else { return } // `.task` re-runs when navigating back; keep paged results
        await loadPage()
    }

    /// The next page: once the last card appeared, or after an error.
    func loadMore() {
        Task { await loadPage() }
    }

    /// The videos to play one after another, from `first` or the start: as many as the queue holds, so
    /// long playlists load more pages first. Live streams and premieres are left out, a live stream
    /// would never get to the next video.
    func videosToPlay(from first: VideoID? = nil) async -> [VideoSummary] {
        await load()
        while playable(from: first).count < PlaybackQueue.limit, next != nil, error == nil {
            await loadPage()
        }
        return Array(playable(from: first).prefix(PlaybackQueue.limit))
    }

    private func playable(from first: VideoID?) -> [VideoSummary] {
        let start = videos.firstIndex { $0.id == first } ?? 0
        return videos[start...].filter(\.isFullVideo)
    }

    private func loadPage() async {
        if let loading {
            await loading.value
            return
        }
        guard !hasFirstPage || next != nil else { return }
        let task = Task {
            await fetchPage()
            loading = nil
        }
        loading = task
        await task.value
    }

    private func fetchPage() async {
        isLoading = true
        do throws(CatalogError) {
            let page = try await nextPage()
            videos = videos.appendingUnique(page.items)
            next = page.next
            hasFirstPage = true
            error = nil
        } catch {
            self.error = error.userMessage
        }
        isLoading = false
    }

    private func nextPage() async throws(CatalogError) -> ResultsPage {
        if let next {
            return try await catalog.morePlaylistVideos(next)
        }
        return try await catalog.playlistVideos(playlist.id)
    }
}
