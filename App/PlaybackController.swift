import FooTubeCore
import Foundation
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

    #if os(tvOS)
        /// A video that didn't load at the second attempt either; the user can try again.
        struct Failure {
            fileprivate let id: VideoID
            fileprivate let summary: VideoSummary?
            fileprivate let continuesQueue: Bool
            /// What failed, in the user's language.
            let message: String
        }

        private(set) var failure: Failure?
        /// The last failure, shown in Settings.
        private(set) var lastFailure = LastPlaybackFailure().load()
        /// Queued videos the queue goes on without since it was started.
        private var skips = QueueSkips()
        /// Title of a queued video that was just left out, to say so once the next one plays.
        private var skippedTitle: String?
        /// Stops playback for the night; nil when off.
        private(set) var sleepTimer: SleepTimer?
        @ObservationIgnored private var sleepTask: Task<Void, Never>?
    #endif

    var session: PlayerSession? {
        didSet {
            if let oldValue, session == nil {
                // Records the final position before the immediate history push (stopping is
                // idempotent; the player view stops it again when it goes away).
                oldValue.stop()
                #if os(tvOS)
                    if sleepTimer?.outlastsPlayer == false {
                        setSleepTimer(nil)
                    }
                #endif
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
            queue.videos.first { !skips.contains($0.id) }
        }

        /// Plays the queue from its first video.
        func playQueue() {
            skips = QueueSkips()
            skippedTitle = nil
            playNextInQueue()
        }

        /// Plays the videos one after another; the ones already queued follow.
        func playList(_ videos: [VideoSummary]) {
            guard !videos.isEmpty else { return }
            queue.playNext(videos)
            playQueue()
        }

        /// Tries a failed video again; if the queue stopped at it, the queue starts again.
        func retry(_ failure: Failure) {
            if failure.continuesQueue, !queue.videos.isEmpty {
                playQueue()
            } else {
                start(failure.id, summary: failure.summary)
            }
        }

        func dismissFailure() {
            failure = nil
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

        /// Turns the sleep timer on, from now, or off with nil.
        func setSleepTimer(_ timer: SleepTimer?) {
            sleepTask?.cancel()
            sleepTask = nil
            sleepTimer = timer
            guard let duration = timer?.duration else { return }
            sleepTask = Task { [weak self] in
                try? await Task.sleep(for: duration)
                guard !Task.isCancelled else { return }
                self?.sleepTimeIsUp()
            }
        }

        private func sleepTimeIsUp() {
            setSleepTimer(nil)
            switch SleepTimer.actionWhenDue(isVideoOver: session.map { $0.isStopped || $0.isAtEnd }) {
            case .pause: session?.pauseForSleep()
            case .close: close()
            case .nothing: break
            }
        }

        /// The queue goes on, unless the sleep timer waited for this end.
        private func videoEnded(_ ended: PlayerSession) {
            guard sleepTimer == .endOfVideo else {
                playNextInQueue()
                return
            }
            ended.endedForSleep = true
            setSleepTimer(nil)
        }
    #endif

    /// `continuesQueue`: started by the queue, which goes on with its next video if this one can't be
    /// played, until two in a row fail to load (such as without network).
    private func start(_ id: VideoID, summary: VideoSummary?, continuesQueue: Bool = false) {
        let requestedAt = ContinuousClock.now
        task?.cancel()
        clearTask?.cancel()
        status = .resolving(title: summary?.title)
        #if os(tvOS)
            failure = nil
            if !continuesQueue {
                skippedTitle = nil
            }
        #endif
        task = Task {
            do throws(ResolveError) {
                let stream = try await resolver.resolveRetryingOnce(id)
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
                    session.onEnded = { [weak self, weak session] in
                        guard let session else { return }
                        self?.videoEnded(session)
                    }
                    skips.videoLoaded()
                    if let skippedTitle {
                        session.show(notice: String(localized: "Skipped “\(skippedTitle)”: it couldn't be loaded"), for: .seconds(5))
                    }
                    skippedTitle = nil
                #endif
                self.session = session
            } catch {
                guard !Task.isCancelled else { return }
                #if os(tvOS)
                    if error.isWorthRetrying {
                        let last = PlaybackFailure(videoID: id, date: .now, error: error)
                        LastPlaybackFailure().save(last)
                        lastFailure = last
                    }
                    if continuesQueue, skips.videoFailed(id, with: error), nextInQueue != nil {
                        skippedTitle = summary?.title
                        playNextInQueue()
                        return
                    }
                    if error.isWorthRetrying {
                        status = .idle
                        // Up next or the queue failed: close the finished player, the alert comes after it.
                        session = nil
                        failure = Failure(id: id, summary: summary, continuesQueue: continuesQueue, message: error.userMessage)
                        return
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
