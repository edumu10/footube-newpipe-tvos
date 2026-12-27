import FooTubeCore
import Observation

/// Resolves a video and owns the current `PlayerSession`; every screen plays through this.
@MainActor
@Observable
final class PlaybackController {
    enum Status: Equatable {
        case idle
        /// Title when started from a list; nil for a bare ID.
        case resolving(title: String?)
        case failed(String)
    }

    var session: PlayerSession? {
        didSet {
            if let oldValue, session == nil {
                // Records the final position before the immediate history push (stopping is
                // idempotent; the player view stops it again when it goes away).
                oldValue.stop()
                onPlayerClosed?()
            }
        }
    }

    /// Called when the player closes (not when Up next replaces the session).
    @ObservationIgnored var onPlayerClosed: (@MainActor () -> Void)?
    private(set) var status: Status = .idle

    private let resolver: any StreamResolver
    private let catalog: any Catalog
    private let sponsorBlock: SponsorBlockClient
    private let history: WatchHistoryModel
    private let settings: SettingsModel
    let queue: QueueModel
    /// Queued videos YouTube refused to play since the queue was started. They stay in the queue, but
    /// it goes on without them.
    private var unavailable: Set<VideoID> = []
    private var task: Task<Void, Never>?
    private var clearTask: Task<Void, Never>?

    init(resolver: any StreamResolver, catalog: any Catalog, sponsorBlock: SponsorBlockClient, history: WatchHistoryModel, settings: SettingsModel, queue: QueueModel) {
        self.resolver = resolver
        self.catalog = catalog
        self.sponsorBlock = sponsorBlock
        self.history = history
        self.settings = settings
        self.queue = queue
    }

    /// Plays a video from a list; its summary is kept in the watch history (History tab).
    func play(_ video: VideoSummary) {
        start(video.id, summary: video)
    }

    /// Plays by ID only (`-play` launch argument); History shows it once it was played from a list.
    func play(_ id: VideoID) {
        start(id, summary: nil)
    }

    #if os(tvOS)
        /// The queued video that plays when the current one ends.
        var nextInQueue: VideoSummary? {
            queue.videos.first { !unavailable.contains($0.id) }
        }

        /// Plays the queue from its first video.
        func playQueue() {
            unavailable = []
            playNextInQueue()
        }

        /// A video leaves the queue once it plays. Does nothing at the end of the queue.
        private func playNextInQueue() {
            guard let next = nextInQueue else { return }
            session?.finish()
            start(next.id, summary: next, continuesQueue: true)
        }

        /// The user closed the player, perhaps while the next video was loading: that one must not
        /// open it again.
        func close() {
            guard session != nil else { return }
            task?.cancel()
            if case .resolving = status {
                status = .idle
            }
            session = nil
        }
    #endif

    /// `continuesQueue`: started by the queue, which goes on with its next video if YouTube says this
    /// one can't be played. Other failures (such as no network) stop it.
    private func start(_ id: VideoID, summary: VideoSummary?, continuesQueue: Bool = false) {
        let requestedAt = ContinuousClock.now
        task?.cancel()
        clearTask?.cancel()
        status = .resolving(title: summary?.title)
        task = Task {
            do throws(ResolveError) {
                let stream = try await resolver.resolve(id)
                guard !Task.isCancelled else { return }
                status = .idle
                queue.remove(id)
                let session = PlayerSession(
                    source: PlaybackSource(stream: stream),
                    video: summary,
                    catalog: catalog,
                    sponsorBlock: sponsorBlock,
                    history: history,
                    skipSettings: settings.skip,
                    requestedAt: requestedAt,
                )
                #if os(tvOS)
                    session.onEnded = { [weak self] in self?.playNextInQueue() }
                #endif
                self.session = session
            } catch {
                guard !Task.isCancelled else { return }
                #if os(tvOS)
                    if continuesQueue, case .unavailable = error {
                        unavailable.insert(id)
                        if nextInQueue != nil {
                            playNextInQueue()
                            return
                        }
                    }
                #endif
                // Up next failed: close the finished player so the message is visible.
                session = nil
                fail(error.userMessage)
            }
        }
    }

    /// Shows a message in the status banner for a few seconds.
    func fail(_ message: String) {
        status = .failed(message)
        clearTask?.cancel()
        clearTask = Task {
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            status = .idle
        }
    }
}
