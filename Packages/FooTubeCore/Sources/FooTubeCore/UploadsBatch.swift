import Foundation

/// Uploads loaded over one or more pages, see `Catalog.moreUploads`.
public struct UploadsBatch: Sendable {
    /// Pages loaded in a row while none brings enough videos to show.
    public static let maxPages = 5
    /// Videos that fill a first screen; fewer may never show the card that asks for the next page.
    public static let firstScreen = 12

    /// The known videos and the new ones, without duplicates.
    public let videos: [VideoSummary]
    /// The page after the last one loaded; nil once there are no more.
    public let next: PageCursor?
    /// Why loading stopped early; `next` is then the page that failed.
    public let error: CatalogError?
    /// As many new videos to show as wanted; otherwise the pages ran out, one failed or `maxPages` was
    /// reached.
    public let isEnough: Bool
}

public extension Catalog {
    /// Loads pages of a channel's uploads until `wanted` new videos pass `isShown`. Pages can hold
    /// nothing but Shorts, which the Full Videos Only filter leaves out.
    func moreUploads(
        after cursor: PageCursor,
        known: [VideoSummary],
        wanted: Int,
        isShown: @Sendable (VideoSummary) -> Bool,
    ) async -> UploadsBatch {
        var videos = known
        var next: PageCursor? = cursor
        var pages = 0
        func isEnough() -> Bool {
            videos.dropFirst(known.count).count(where: isShown) >= wanted
        }
        while let cursor = next, pages < UploadsBatch.maxPages, !isEnough() {
            do throws(CatalogError) {
                let page = try await moreChannelVideos(cursor)
                videos = videos.appendingUnique(page.items)
                next = page.next
                pages += 1
            } catch {
                return UploadsBatch(videos: videos, next: cursor, error: error, isEnough: false)
            }
        }
        return UploadsBatch(videos: videos, next: next, error: nil, isEnough: isEnough())
    }
}
