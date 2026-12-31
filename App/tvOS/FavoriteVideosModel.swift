import FooTubeCore
import Foundation
import Observation

/// Observable view of the favorite videos: video menus and the player toggle them, their tab lists them.
@MainActor
@Observable
final class FavoriteVideosModel {
    /// Most recently marked first.
    private(set) var videos: [VideoSummary]

    private let store: FavoriteVideos

    init(store: FavoriteVideos = FavoriteVideos()) {
        self.store = store
        videos = store.videos()
    }

    /// Reads the store again after a restored backup changed it.
    func reload() {
        videos = store.videos()
    }

    func contains(_ id: VideoID) -> Bool {
        videos.contains { $0.id == id }
    }

    /// Marks the video as a favorite, or removes the mark. Returns a message for the user if that failed.
    func toggle(_ video: VideoSummary) -> String? {
        do {
            if contains(video.id) {
                try store.remove(video.id)
            } else {
                try store.add(video)
            }
            videos = store.videos()
            return nil
        } catch FavoriteVideos.Failure.full {
            return String(localized: "Favorite Videos is full (\(FavoriteVideos.capacity) videos). Remove one to add another.")
        } catch {
            return String(localized: "Couldn't save Favorite Videos: \(error.localizedDescription)")
        }
    }
}
