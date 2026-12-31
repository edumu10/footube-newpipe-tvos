import FooTubeCore
import Observation

/// Observable view of the playback queue (Apple TV): video card menus fill it, Watch Later and the
/// player list it, and `PlaybackController` plays it.
@MainActor
@Observable
final class QueueModel {
    /// Next video first.
    private(set) var videos: [VideoSummary]

    private let store: PlaybackQueue

    init(store: PlaybackQueue = PlaybackQueue()) {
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

    func append(_ video: VideoSummary) {
        store.append(video)
        videos = store.videos()
    }

    func playNext(_ video: VideoSummary) {
        store.playNext(video)
        videos = store.videos()
    }

    /// Puts the videos first, in this order.
    func playNext(_ first: [VideoSummary]) {
        store.playNext(first)
        videos = store.videos()
    }

    func remove(_ id: VideoID) {
        guard contains(id) else { return }
        store.remove(id)
        videos = store.videos()
    }

    func clear() {
        store.clear()
        videos = []
    }
}
