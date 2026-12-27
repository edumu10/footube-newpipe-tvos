import FooTubeCore
import Observation

/// One channel page (header and uploads, newest first) with paging, shared by both platforms'
/// channel view.
@MainActor
@Observable
final class ChannelModel {
    let channel: ChannelRef
    private(set) var page: ChannelPage?
    private(set) var videos: [VideoSummary] = []
    private(set) var isLoadingMore = false
    private(set) var error: String?

    private let catalog: any Catalog
    private var next: PageCursor?
    private var fullVideosOnly = true
    /// Loading stopped without enough videos to show: only the button goes on.
    private var needsButton = false

    init(catalog: any Catalog, channel: ChannelRef) {
        self.catalog = catalog
        self.channel = channel
    }

    /// The name to show: the loaded one, else the one the link carried.
    var name: String? {
        page?.channel.name ?? channel.name
    }

    /// "@handle · 1.2M subscribers · 1,594 videos", as YouTube words them; nil until loaded.
    var facts: String? {
        let parts = [page?.handle, page?.subscriberCount, page?.videoCount].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    func load() async {
        guard page == nil else { return } // `.task` re-runs when navigating back; keep paged results
        do throws(CatalogError) {
            let loaded = try await catalog.channel(channel.id)
            page = loaded
            videos = [].appendingUnique(loaded.videos.items)
            next = loaded.videos.next
            error = nil
            fill()
        } catch {
            self.error = error.userMessage
        }
    }

    var shownVideos: [VideoSummary] {
        fullVideosOnly ? videos.filter(\.isFullVideo) : videos
    }

    var showsLoadMoreButton: Bool {
        needsButton && !isLoadingMore
    }

    /// Everything is loaded and there is nothing to show.
    var isEmpty: Bool {
        page != nil && next == nil && !isLoadingMore && shownVideos.isEmpty
    }

    /// `isEmpty` only because of the filter.
    var hidesEverything: Bool {
        isEmpty && !videos.isEmpty
    }

    /// Shows only full videos, or everything, and loads more if that leaves too few on screen.
    func setFullVideosOnly(_ isOn: Bool) {
        fullVideosOnly = isOn
        needsButton = false
        fill()
    }

    /// More uploads, once the last card appeared.
    func loadMore() {
        guard !needsButton else { return }
        loadPages(wanted: 1)
    }

    /// The Load More button.
    func loadMoreFromButton() {
        loadPages(wanted: max(1, UploadsBatch.firstScreen - shownVideos.count))
    }

    /// Loads on while the videos don't fill a screen: with too few, no card may appear that would.
    private func fill() {
        let missing = UploadsBatch.firstScreen - shownVideos.count
        if page != nil, missing > 0 {
            loadPages(wanted: missing)
        }
    }

    private func loadPages(wanted: Int) {
        guard let cursor = next, !isLoadingMore else { return }
        isLoadingMore = true
        let onlyFull = fullVideosOnly
        Task {
            let batch = await catalog.moreUploads(after: cursor, known: videos, wanted: wanted) { !onlyFull || $0.isFullVideo }
            videos = batch.videos
            next = batch.next
            needsButton = !batch.isEnough && batch.next != nil
            error = batch.error?.userMessage
            isLoadingMore = false
            if onlyFull != fullVideosOnly { // changed meanwhile
                needsButton = false
                fill()
            }
        }
    }
}
