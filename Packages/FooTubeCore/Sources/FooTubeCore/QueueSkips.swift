/// Which queued videos the running queue goes on without, and when it stops instead. The videos stay
/// in the queue.
public struct QueueSkips: Sendable {
    /// Videos in a row that may fail to load: with the last one the cause is hardly the video.
    public static let failureLimit = 2

    /// YouTube refused to play these.
    private var unavailable: Set<VideoID> = []
    /// These couldn't be loaded, although they may at another time.
    private var failed: Set<VideoID> = []
    private var failuresInARow = 0

    public init() {}

    public func contains(_ id: VideoID) -> Bool {
        unavailable.contains(id) || failed.contains(id)
    }

    /// A video loaded, so the failures before it were not a general problem.
    public mutating func videoLoaded() {
        failuresInARow = 0
    }

    /// Notes a queued video that didn't load. Returns whether the queue goes on without it; if not, the
    /// videos that may load at another time are no longer left out.
    public mutating func videoFailed(_ id: VideoID, with error: ResolveError) -> Bool {
        guard error.isWorthRetrying else {
            unavailable.insert(id)
            return true
        }
        failuresInARow += 1
        guard failuresInARow < Self.failureLimit else {
            failed = []
            failuresInARow = 0
            return false
        }
        failed.insert(id)
        return true
    }
}
