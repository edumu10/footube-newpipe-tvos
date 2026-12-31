import AVFoundation
import AVKit
import FooTubeCore
import Observation
import os
import UIKit

/// One selectable subtitle track of the current video. `AVMediaSelectionOption` is not Sendable;
/// all access stays on the main actor through `PlayerSession`.
struct SubtitleTrack: Identifiable {
    let id: String
    let displayName: String
    let languageTag: String?
    let option: AVMediaSelectionOption

    init(option: AVMediaSelectionOption) {
        self.option = option
        displayName = option.displayName
        languageTag = option.extendedLanguageTag ?? option.locale?.language.languageCode?.identifier
        id = "\(languageTag ?? "und")|\(displayName)"
    }
}

/// One playback: owns the player, applies SponsorBlock skips, resumes and records the watch
/// position, plays at the speed last chosen for the channel, offers the video's subtitle tracks (off by default, remembering the chosen language),
/// loads the video's chapters (`chapters` for the player's chapter list; tvOS: also chapter markers),
/// proposes a related video at the end on tvOS ("Up next"), and logs playback metrics
/// (time to first frame, resolution, dropped frames).
@MainActor
@Observable
final class PlayerSession: Identifiable {
    let source: PlaybackSource
    let player: AVPlayer
    /// When the user asked to play (before resolving), for time to first frame.
    let requestedAt: ContinuousClock.Instant
    let resolvedAt: ContinuousClock.Instant

    /// Playback metrics for the log lines at first frame and stop.
    private var timeToFirstFrame: Duration?
    private var presentationHeight = 0
    private var droppedFrames = 0

    /// Non-sponsor segment the playhead is in; the player shows a skip button for it.
    private(set) var offeredSegment: SkipSegment?
    /// Brief message after an automatic skip, or about a queued video left out before this one.
    private(set) var notice: String?
    /// Subtitle tracks available in this video's stream; empty when there are none.
    private(set) var subtitleTracks: [SubtitleTrack] = []
    /// ID of the selected subtitle track; nil means subtitles are off.
    private(set) var selectedSubtitleID: String?

    var selectedSubtitle: SubtitleTrack? {
        subtitleTracks.first { $0.id == selectedSubtitleID }
    }

    #if os(tvOS)
        /// Related video proposed when this one ends; nil until the watch page has loaded, or if none fits.
        private(set) var upNext: VideoSummary?
        /// Called when the video has played to its end (the queue goes on).
        @ObservationIgnored var onEnded: (@MainActor () -> Void)?
        /// The sleep timer stopped playback at this video's end: no Up next.
        @ObservationIgnored var endedForSleep = false
        /// The sleep timer paused before playback began (such as while seeking to the saved position).
        @ObservationIgnored private var staysPaused = false
    #else
        /// Playhead in seconds, updated twice a second (the chapter list marks the current chapter).
        private(set) var position = 0.0
    #endif

    /// The video's chapters once the watch page has loaded; empty for videos without chapters.
    private(set) var chapters: [Chapter] = []

    /// Title, channel and thumbnail for the History tab and the favorite videos; nil when played by ID only.
    let video: VideoSummary?
    private let catalog: any Catalog
    private let sponsorBlock: SponsorBlockClient
    private let history: WatchHistoryModel
    private let skipSettings: SkipSettings
    private var skipPolicy = SkipPolicy(segments: [])
    private var pollTask: Task<Void, Never>?
    private var segmentsTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private var prepareTask: Task<Void, Never>?
    private var detailsTask: Task<Void, Never>?
    private var timeObserver: Any?
    private var endObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var legibleGroup: AVMediaSelectionGroup?
    /// The track turned on at the start for the remembered language.
    @ObservationIgnored private var automaticSubtitleID: String?
    @ObservationIgnored private var subtitleObservation: NSKeyValueObservation?
    private let channelSpeeds = ChannelSpeeds()
    /// The speed stored for the video's channel; nil until the item is known not to be a live stream.
    private var savedSpeed: Float?
    /// Set once playback runs from the intended start, so the position at 0 before the resume
    /// seek never overwrites the saved one.
    private var tracksProgress = false
    private var lastRecordedPosition = 0.0
    private(set) var isStopped = false
    private let logger = Logger(subsystem: AppInfo.logSubsystem, category: "playback")

    /// Seconds of playback between saved positions.
    private static let recordInterval = 5.0
    #if os(tvOS)
        /// Seconds the Up next countdown runs after the video ends before the proposal plays.
        private static let upNextCountdown = 10.0
        private static let chapterArtwork = (width: 320, height: 180)
    #endif

    nonisolated var id: VideoID {
        source.id
    }

    init(
        source: PlaybackSource,
        video: VideoSummary?,
        catalog: any Catalog,
        sponsorBlock: SponsorBlockClient,
        history: WatchHistoryModel,
        skipSettings: SkipSettings,
        requestedAt: ContinuousClock.Instant,
    ) {
        self.source = source
        self.video = video
        self.catalog = catalog
        self.sponsorBlock = sponsorBlock
        self.history = history
        self.skipSettings = skipSettings
        self.requestedAt = requestedAt
        resolvedAt = .now
        let item = AVPlayerItem(asset: source.asset)
        item.externalMetadata = Self.infoMetadata(for: video)
        player = AVPlayer(playerItem: item)
    }

    /// Title and channel for the system player's info panel (shown on pause) and Now Playing.
    private static func infoMetadata(for video: VideoSummary?) -> [AVMetadataItem] {
        let fields: [(AVMetadataIdentifier, String?)] = [
            (.commonIdentifierTitle, video?.title),
            (.iTunesMetadataTrackSubTitle, video?.channel?.name),
        ]
        return fields.compactMap { identifier, text in
            guard let text, !text.isEmpty else { return nil }
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = text as NSString
            item.extendedLanguageTag = "und"
            return item
        }
    }

    /// Called by the player view once the first video frame is ready for display.
    func firstFrameShown() {
        guard timeToFirstFrame == nil else { return }
        let total = ContinuousClock.now - requestedAt
        timeToFirstFrame = total
        log("first frame after \(total) (resolve \(resolvedAt - requestedAt)), \(source.stream.summary)")
    }

    func start() {
        guard timeObserver == nil else { return }
        if let channel = video?.channel?.id {
            // The rate `play()` starts at, and the one AVKit's speed menu shows and changes.
            player.defaultRate = channelSpeeds.speed(for: channel)
        }
        let resume = history.resumePosition(for: id)
        if resume == nil {
            beginPlayback()
        }
        prepareTask = Task { [weak self] in
            await self?.prepare(resumingAt: resume)
        }
        detailsTask = Task { [weak self] in
            await self?.loadDetails()
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: player.currentItem,
            queue: .main,
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.recordProgress(reachedEnd: true)
                #if os(tvOS)
                    self?.onEnded?()
                #endif
            }
        }
        segmentsTask = Task { [sponsorBlock, id, skipSettings] in
            let segments = await sponsorBlock.segments(for: id)
            guard !Task.isCancelled else { return }
            skipPolicy = SkipPolicy(segments: segments, settings: skipSettings)
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 2), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.timeChanged(to: time.seconds) }
        }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                sample()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func stop() {
        guard !isStopped else { return }
        isStopped = true
        recordProgress()
        recordSpeed()
        prepareTask?.cancel()
        detailsTask?.cancel()
        pollTask?.cancel()
        segmentsTask?.cancel()
        noticeTask?.cancel()
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        subtitleObservation?.invalidate()
        subtitleObservation = nil
        tracksProgress = false
        player.pause()
        log("stopped at \(presentationHeight)p, \(droppedFrames) dropped frames")
    }

    #if os(tvOS)
        /// Another video follows (Up next or the queue): stops and empties the player. After Up next
        /// AVKit expects the next item right away
        /// and otherwise replays this finished one from the start while the next video resolves.
        func finish() {
            stop()
            player.replaceCurrentItem(with: nil)
        }

        /// The playhead is at the video's end, where Up next may be counting down.
        var isAtEnd: Bool {
            guard let duration = player.currentItem?.duration.seconds, duration.isFinite else { return false }
            return player.currentTime().seconds >= duration - 0.5
        }

        /// The sleep timer is due: pauses and saves the position. The user can go on with Play.
        func pauseForSleep() {
            staysPaused = !tracksProgress
            player.pause()
            recordProgress()
            log("paused by the sleep timer")
        }

        func seekToNextChapter() {
            if let chapter = chapters.next(after: player.currentTime().seconds) {
                seek(to: chapter)
            }
        }

        func seekToPreviousChapter() {
            if let chapter = chapters.previous(before: player.currentTime().seconds) {
                seek(to: chapter)
            }
        }
    #endif

    /// The user chose a chapter in the chapter list or menu.
    func seek(to chapter: Chapter) {
        log("seeking to chapter at \(chapter.start)")
        #if os(iOS)
            position = chapter.start
        #endif
        player.seek(
            to: CMTime(seconds: chapter.start, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: CMTime(seconds: 0.5, preferredTimescale: 600),
        )
    }

    /// The user pressed the skip button for the offered segment.
    func skipOffered() {
        guard let segment = offeredSegment else { return }
        skipPolicy.markSkipped(segment)
        offeredSegment = nil
        seek(past: segment)
    }

    private func timeChanged(to seconds: Double) {
        guard seconds.isFinite else { return }
        #if os(iOS)
            position = seconds
        #endif
        if tracksProgress, abs(seconds - lastRecordedPosition) >= Self.recordInterval {
            recordProgress()
        }
        switch skipPolicy.evaluate(at: seconds) {
        case let .autoSkip(segment):
            offeredSegment = nil
            seek(past: segment)
            show(notice: String(localized: "\(segment.category.localizedName) skipped"))
        case let .offer(segment):
            if offeredSegment != segment {
                log("offering skip of \(segment.category.rawValue) \(segment.start)-\(segment.end)")
                offeredSegment = segment
            }
        case .none:
            if offeredSegment != nil {
                offeredSegment = nil
            }
        }
    }

    /// Starts playback; from here on the position is saved.
    private func beginPlayback() {
        tracksProgress = true
        let position = player.currentTime().seconds
        lastRecordedPosition = position.isFinite ? position : 0
        #if os(tvOS)
            guard !staysPaused else { return }
        #endif
        player.play()
    }

    /// Once the item is ready: applies the remembered subtitle language (off by default, overriding
    /// the system's automatic subtitle setting), then seeks to `resume`, if any, and starts playback.
    /// A seek is only reliable once the item is ready.
    private func prepare(resumingAt resume: Double?) async {
        guard let item = await readyItem() else { return }
        applySpeedLimit(of: item)
        if let legible = try? await source.asset.loadMediaSelectionGroup(for: .legible) {
            legibleGroup = legible
            let tracks = Self.subtitleTracks(in: legible)
            subtitleTracks = tracks
            let preferred = UserDefaults.standard.string(forKey: DevicePreference.subtitleLanguage)
            let chosen = preferred.flatMap { SubtitlePreference.index(of: $0, in: tracks.map(\.languageTag)) }.map { tracks[$0] }
            item.select(chosen?.option, in: legible)
            selectedSubtitleID = chosen?.id
            automaticSubtitleID = chosen?.id
            observeSubtitleSelection(on: item)
            log("subtitles: \(chosen?.displayName ?? "off") (\(tracks.count) tracks)")
        }
        if let audible = try? await source.asset.loadMediaSelectionGroup(for: .audible) {
            let audio = item.currentMediaSelection.selectedMediaOption(in: audible)?.displayName ?? "none"
            log("audio: \(audio) (\(audible.options.count) tracks)")
        }
        guard let resume, !Task.isCancelled else { return }
        // Up to 3 s before the saved position so AVPlayer can start at a keyframe.
        let finished = await player.seek(
            to: CMTime(seconds: resume, preferredTimescale: 600),
            toleranceBefore: CMTime(seconds: 3, preferredTimescale: 600),
            toleranceAfter: .zero,
        )
        log("resuming at \(resume) s, seek finished: \(finished)")
        guard !Task.isCancelled else { return }
        beginPlayback()
    }

    /// Live streams play at normal speed and never change the channel's.
    private func applySpeedLimit(of item: AVPlayerItem) {
        guard !item.duration.seconds.isFinite else {
            savedSpeed = (video?.channel?.id).map { channelSpeeds.speed(for: $0) }
            return
        }
        player.defaultRate = 1
        if player.rate != 0 {
            player.rate = 1
        }
    }

    /// Keeps the speed chosen in AVKit's menu for the channel. `defaultRate` is that choice alone:
    /// pausing and scanning only change `rate`.
    private func recordSpeed() {
        guard let savedSpeed, let channel = video?.channel?.id, player.defaultRate != savedSpeed else { return }
        self.savedSpeed = player.defaultRate
        channelSpeeds.set(player.defaultRate, for: channel)
        log("speed \(player.defaultRate)")
    }

    /// Subtitle and closed-caption renditions of the stream, with the device's language first.
    private static func subtitleTracks(in group: AVMediaSelectionGroup) -> [SubtitleTrack] {
        let tracks = group.options
            .filter { $0.mediaType == .subtitle || $0.mediaType == .closedCaption }
            .map(SubtitleTrack.init(option:))
        let preferred = Locale.current.language.languageCode?.identifier
        func matchesPreferred(_ tag: String?) -> Bool {
            guard let preferred, let tag else { return false }
            return tag == preferred || tag.hasPrefix("\(preferred)-")
        }
        return tracks.sorted { lhs, rhs in
            let left = matchesPreferred(lhs.languageTag)
            let right = matchesPreferred(rhs.languageTag)
            return left == right
                ? lhs.displayName.localizedCompare(rhs.displayName) == .orderedAscending
                : left
        }
    }

    /// Keeps the UI and the remembered language in sync when AVKit's own subtitle button is used.
    private func observeSubtitleSelection(on item: AVPlayerItem) {
        subtitleObservation = item.observe(\.currentMediaSelection, options: [.initial, .new]) { [weak self] item, _ in
            MainActor.assumeIsolated { self?.subtitleSelectionChanged(on: item) }
        }
    }

    private func subtitleSelectionChanged(on item: AVPlayerItem) {
        guard let legibleGroup, let chosen = item.currentMediaSelection.selectedMediaOption(in: legibleGroup) else {
            selectedSubtitleID = nil
            return
        }
        guard let track = subtitleTracks.first(where: { $0.option === chosen }) else { return }
        selectedSubtitleID = track.id
        // The track FooTube chose itself can be another variant of the remembered language ("es-419" for
        // "es"), which stays the one to remember.
        if track.id != automaticSubtitleID, let tag = track.languageTag {
            UserDefaults.standard.set(tag, forKey: DevicePreference.subtitleLanguage)
        }
    }

    /// Chooses a subtitle track, or nil for Off, and remembers the language for the next video.
    func selectSubtitle(_ track: SubtitleTrack?) {
        guard let item = player.currentItem, let legibleGroup else { return }
        item.select(track?.option, in: legibleGroup)
        selectedSubtitleID = track?.id
        if let tag = track?.languageTag {
            UserDefaults.standard.set(tag, forKey: DevicePreference.subtitleLanguage)
        } else {
            UserDefaults.standard.removeObject(forKey: DevicePreference.subtitleLanguage)
        }
        log("subtitles: \(track?.displayName ?? "off")")
    }

    /// The current item once it is ready to play; nil if it failed or the task was cancelled.
    private func readyItem() async -> AVPlayerItem? {
        guard let item = player.currentItem else { return nil }
        while item.status == .unknown {
            try? await Task.sleep(for: .milliseconds(50))
            guard !Task.isCancelled else { return nil }
        }
        return item.status == .readyToPlay ? item : nil
    }

    /// Loads the watch page. tvOS: proposes the first fitting related video for the end, then shows
    /// the chapters as chapter markers, first titles only, then again with their thumbnails once
    /// loaded. Both publish `chapters` for the player's chapter list; iOS has no system Up next or
    /// chapter markers. Live streams (no finite duration) get neither.
    private func loadDetails() async {
        let details: VideoDetails
        do throws(CatalogError) {
            details = try await catalog.details(id)
        } catch {
            log("no chapters or up next: \(error.message)", error: true)
            return
        }
        guard let item = await readyItem(), item.duration.seconds.isFinite else { return }
        #if os(tvOS)
            let duration = item.duration.seconds
            if let next = details.upNext(after: id, isWatched: { history.isWatched($0) }) {
                await propose(next, on: item)
            }
            guard !details.chapters.isEmpty, !Task.isCancelled else { return }
            chapters = details.chapters.filter { $0.start < duration }
            item.navigationMarkerGroups = Self.markerGroups(details.chapters, duration: duration, artwork: [:])
            var artwork: [URL: Data] = [:]
            for url in details.chapters.compactMap(\.thumbnail) {
                let request = RemoteImageLoader.Request(url: url, pixelWidth: Self.chapterArtwork.width, pixelHeight: Self.chapterArtwork.height)
                artwork[url] = await RemoteImageLoader.shared.image(for: request)?.jpegData(compressionQuality: 0.8)
                guard !Task.isCancelled else { return }
            }
            item.navigationMarkerGroups = Self.markerGroups(details.chapters, duration: duration, artwork: artwork)
            if let next = upNext?.id {
                let id = source.id
                logger.info("\(id, privacy: .private(mask: .hash)) \(details.chapters.count) chapters, up next: \(next, privacy: .private(mask: .hash))")
            } else {
                log("\(details.chapters.count) chapters, no up next")
            }
        #else
            guard !details.chapters.isEmpty, !Task.isCancelled else { return }
            chapters = details.chapters
            log("\(details.chapters.count) chapters")
        #endif
    }

    #if os(tvOS)
        /// Sets the item's content proposal; the player presents it when the video ends.
        private func propose(_ next: VideoSummary, on item: AVPlayerItem) async {
            var preview: UIImage?
            if let url = next.thumbnail {
                preview = await RemoteImageLoader.shared.image(for: .init(url: url, pixelWidth: 960, pixelHeight: 540))
            }
            guard !Task.isCancelled else { return }
            let proposal = AVContentProposal(contentTimeForTransition: .indefinite, title: next.title, previewImage: preview)
            proposal.automaticAcceptanceInterval = Self.upNextCountdown
            item.nextContentProposal = proposal
            upNext = next
        }

        /// One chapter marker per chapter, each lasting until the next one (the last until the end).
        private static func markerGroups(_ chapters: [Chapter], duration: Double, artwork: [URL: Data]) -> [AVNavigationMarkersGroup] {
            let markers = chapters.enumerated().compactMap { index, chapter -> AVTimedMetadataGroup? in
                let end = min(index + 1 < chapters.count ? chapters[index + 1].start : duration, duration)
                guard chapter.start < end else { return nil }
                let title = AVMutableMetadataItem()
                title.identifier = .commonIdentifierTitle
                title.value = chapter.title as NSString
                title.extendedLanguageTag = "und"
                var items: [AVMetadataItem] = [title]
                if let data = chapter.thumbnail.flatMap({ artwork[$0] }) {
                    let image = AVMutableMetadataItem()
                    image.identifier = .commonIdentifierArtwork
                    image.value = data as NSData
                    image.dataType = kCMMetadataBaseDataType_JPEG as String
                    image.extendedLanguageTag = "und"
                    items.append(image)
                }
                let range = CMTimeRange(start: CMTime(seconds: chapter.start, preferredTimescale: 600), end: CMTime(seconds: end, preferredTimescale: 600))
                return AVTimedMetadataGroup(items: items, timeRange: range)
            }
            return [AVNavigationMarkersGroup(title: nil, timedNavigationMarkers: markers)]
        }
    #endif

    /// Saves the position, or marks the video watched at its end. The history skips live streams
    /// (indefinite duration).
    private func recordProgress(reachedEnd: Bool = false) {
        let position = player.currentTime().seconds
        guard tracksProgress, position.isFinite, let item = player.currentItem else { return }
        history.record(id, position: position, duration: item.duration.seconds, reachedEnd: reachedEnd, video: video)
        lastRecordedPosition = position
    }

    private func seek(past segment: SkipSegment) {
        log("skipping \(segment.category.rawValue) \(segment.start)-\(segment.end)")
        // Zero tolerance before the end: a keyframe-snapped seek could land inside the segment.
        player.seek(
            to: CMTime(seconds: segment.end, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: CMTime(seconds: 0.5, preferredTimescale: 600),
        )
    }

    func show(notice text: String, for duration: Duration = .seconds(3)) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    private func sample() {
        recordSpeed()
        guard let item = player.currentItem else { return }
        presentationHeight = Int(min(item.presentationSize.width, item.presentationSize.height))
        if let event = item.accessLog()?.events.last {
            droppedFrames = event.numberOfDroppedVideoFrames
        }
    }

    /// Logs `line` (no video data) after the video ID, which is hashed: lines about one video stay
    /// recognizable together, but the log doesn't show what was watched.
    private func log(_ line: String, error: Bool = false) {
        let id = source.id
        if error {
            logger.error("\(id, privacy: .private(mask: .hash)) \(line, privacy: .public)")
        } else {
            logger.info("\(id, privacy: .private(mask: .hash)) \(line, privacy: .public)")
        }
    }
}
