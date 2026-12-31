import AVKit
import FooTubeCore
import SwiftUI

/// Full-screen system player. Siri Remote transport controls come from `AVPlayerViewController`;
/// SponsorBlock skip buttons use its `contextualActions`; the queue, chapters, subtitles and the sleep timer are menus in
/// the transport bar, next to the favorite button, so nothing stays over the video; chapters are also
/// the item's navigation markers; "Up next" is the system content proposal at the end, unless the queue goes on.
struct PlayerView: UIViewControllerRepresentable {
    let session: PlayerSession
    let playback: PlaybackController
    let favoriteVideos: FavoriteVideosModel

    func makeCoordinator() -> Coordinator {
        Coordinator(session: session, playback: playback, favoriteVideos: favoriteVideos)
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = session.player
        controller.view.accessibilityIdentifier = "player" // UI tests
        controller.delegate = context.coordinator
        context.coordinator.observe(controller)
        context.coordinator.trackSkipAction(in: controller)
        context.coordinator.trackMenus(in: controller)
        session.start()
        return controller
    }

    func updateUIViewController(_: AVPlayerViewController, context _: Context) {}

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: Coordinator) {
        coordinator.session.stop()
        controller.player = nil
    }

    @MainActor
    final class Coordinator: NSObject, @MainActor AVPlayerViewControllerDelegate {
        let session: PlayerSession
        private let playback: PlaybackController
        private let favoriteVideos: FavoriteVideosModel
        private var observation: NSKeyValueObservation?
        /// The proposal is answered once (the countdown and a button press can race).
        private var answeredProposal = false

        init(session: PlayerSession, playback: PlaybackController, favoriteVideos: FavoriteVideosModel) {
            self.session = session
            self.playback = playback
            self.favoriteVideos = favoriteVideos
        }

        func observe(_ controller: AVPlayerViewController) {
            observation = controller.observe(\.isReadyForDisplay, options: [.initial, .new]) { [session] controller, _ in
                MainActor.assumeIsolated {
                    if controller.isReadyForDisplay {
                        session.firstFrameShown()
                    }
                }
            }
        }

        /// Mirrors `session.offeredSegment` into the controller's contextual actions. Registers again
        /// after every change (Observation's `onChange` fires once).
        func trackSkipAction(in controller: AVPlayerViewController) {
            let segment = withObservationTracking {
                session.offeredSegment
            } onChange: { [weak self, weak controller] in
                Task { @MainActor in
                    guard let controller else { return }
                    self?.trackSkipAction(in: controller)
                }
            }
            controller.contextualActions = segment.map { segment in
                [UIAction(title: String(localized: "Skip \(segment.category.localizedName)")) { [session] _ in
                    session.skipOffered()
                }]
            } ?? []
        }

        /// Keeps the transport bar's menus (queue, chapters, subtitles, each only if it has entries; sleep timer) and
        /// favorite button up to date. Separate from the skip action, so a segment starting never rebuilds
        /// a menu that is open; for the same reason the chapter menu doesn't mark the current chapter.
        func trackMenus(in controller: AVPlayerViewController) {
            let items: [UIMenuElement?] = withObservationTracking {
                [queueMenu(), chapterMenu(), subtitleMenu(), sleepMenu(), favoriteAction()]
            } onChange: { [weak self, weak controller] in
                Task { @MainActor in
                    guard let controller else { return }
                    self?.trackMenus(in: controller)
                }
            }
            controller.transportBarCustomMenuItems = items.compactMap(\.self)
        }

        /// The queued videos, next one first; choosing one plays it right away.
        private func queueMenu() -> UIMenu? {
            let videos = playback.queue.videos
            guard !videos.isEmpty else { return nil }
            return UIMenu(
                title: String(localized: "Queue"),
                image: UIImage(systemName: "text.line.first.and.arrowtriangle.forward"),
                children: videos.map { video in
                    UIAction(title: video.title) { [weak self] _ in self?.play(video) }
                },
            )
        }

        /// Next and previous chapter, then all of them with their start times.
        private func chapterMenu() -> UIMenu? {
            let chapters = session.chapters
            guard !chapters.isEmpty else { return nil }
            let jumps = [
                UIAction(title: String(localized: "Next Chapter"), image: UIImage(systemName: "forward.end")) { [session] _ in
                    session.seekToNextChapter()
                },
                UIAction(title: String(localized: "Previous Chapter"), image: UIImage(systemName: "backward.end")) { [session] _ in
                    session.seekToPreviousChapter()
                },
            ]
            let list = chapters.map { chapter in
                let start = Duration.seconds(chapter.start).formatted(.time(pattern: chapter.start >= 3600 ? .hourMinuteSecond : .minuteSecond))
                return UIAction(title: "\(start) · \(chapter.title)") { [session] _ in
                    session.seek(to: chapter)
                }
            }
            return UIMenu(
                title: String(localized: "Chapters"),
                image: UIImage(systemName: "list.bullet"),
                children: jumps + [UIMenu(options: .displayInline, children: list)],
            )
        }

        /// Off plus the video's subtitle tracks.
        private func subtitleMenu() -> UIMenu? {
            let tracks = session.subtitleTracks
            let selectedID = session.selectedSubtitle?.id
            guard !tracks.isEmpty else { return nil }
            let off = UIAction(title: String(localized: "Off"), state: selectedID == nil ? .on : .off) { [session] _ in
                session.selectSubtitle(nil)
            }
            let choices = tracks.map { track in
                UIAction(title: track.displayName, state: track.id == selectedID ? .on : .off) { [session] _ in
                    session.selectSubtitle(track)
                }
            }
            return UIMenu(
                title: String(localized: "Subtitles"),
                image: UIImage(systemName: selectedID == nil ? "captions.bubble" : "captions.bubble.fill"),
                children: [off] + choices,
            )
        }

        /// Stops playback for the night. The moon is filled while the timer is on; no countdown is shown.
        private func sleepMenu() -> UIMenu {
            let current = playback.sleepTimer
            let choices: [(title: String, timer: SleepTimer?)] = [
                (String(localized: "When This Video Ends"), .endOfVideo),
                (String(localized: "In 30 Minutes"), .thirtyMinutes),
                (String(localized: "In 60 Minutes"), .sixtyMinutes),
                (String(localized: "No Timer"), nil),
            ]
            return UIMenu(
                title: String(localized: "Sleep Timer"),
                image: UIImage(systemName: current == nil ? "moon.zzz" : "moon.zzz.fill"),
                children: choices.map { choice in
                    UIAction(title: choice.title, state: choice.timer == current ? .on : .off) { [playback] _ in
                        playback.setSleepTimer(choice.timer)
                    }
                },
            )
        }

        /// A heart, filled while the video is a favorite; nil when played by ID only (no title to list).
        private func favoriteAction() -> UIMenuElement? {
            guard let video = session.video else { return nil }
            let isFavorite = favoriteVideos.contains(video.id)
            return UIAction(
                title: isFavorite ? String(localized: "Remove from Favorite Videos") : String(localized: "Add to Favorite Videos"),
                image: UIImage(systemName: isFavorite ? "heart.fill" : "heart"),
            ) { [favoriteVideos, playback] _ in
                if let message = favoriteVideos.toggle(video) {
                    playback.fail(message)
                }
            }
        }

        /// Replaces the current video.
        private func play(_ video: VideoSummary) {
            session.finish()
            playback.play(video)
        }

        func playerViewController(_ controller: AVPlayerViewController, shouldPresent _: AVContentProposal) -> Bool {
            // The queue goes on by itself, before or after AVKit asks here.
            // AVKit may ask before or after the end is reported, so the sleep timer is checked both ways.
            guard playback.sleepTimer != .endOfVideo, !session.endedForSleep else { return false }
            guard !session.isStopped, playback.nextInQueue == nil, let next = session.upNext else { return false }
            controller.contentProposalViewController = UpNextViewController(video: next)
            return true
        }

        func playerViewController(_: AVPlayerViewController, didAccept _: AVContentProposal) {
            guard !answeredProposal, let next = session.upNext else { return }
            answeredProposal = true
            play(next)
        }

        func playerViewController(_: AVPlayerViewController, didReject _: AVContentProposal) {
            guard !answeredProposal else { return }
            answeredProposal = true
            playback.close()
        }
    }
}

/// "Up next" screen over the finished video, which shrinks to the top right corner: the proposed
/// video with a countdown, "Play Now" and "Close". Menu also closes.
final class UpNextViewController: AVContentProposalViewController {
    private let video: VideoSummary

    init(video: VideoSummary) {
        self.video = video
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override var preferredPlayerViewFrame: CGRect {
        let bounds = view.bounds
        let width = bounds.width * 0.4
        return CGRect(x: bounds.width - width - 80, y: 80, width: width, height: width * 9 / 16)
    }

    /// Built on appearance, when the countdown starts. AVKit's `dateOfAutomaticAcceptance` is not
    /// usable (it reported a date around `distantFuture` in tvOS 26.2), so the countdown runs from
    /// the proposal's `automaticAcceptanceInterval`.
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard children.isEmpty else { return }
        let content = UpNextContent(
            video: video,
            preview: contentProposal?.previewImage,
            acceptsAt: contentProposal.flatMap { $0.automaticAcceptanceInterval.isNaN ? nil : Date.now.addingTimeInterval($0.automaticAcceptanceInterval) },
            onPlay: { [weak self] in self?.dismissContentProposal(for: .accept, animated: true) },
            onClose: { [weak self] in self?.dismissContentProposal(for: .reject, animated: true) },
        )
        let host = UIHostingController(rootView: content)
        host.overrideUserInterfaceStyle = .dark // over video: light text whatever the system appearance
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .menu }) {
            dismissContentProposal(for: .reject, animated: true)
        } else {
            super.pressesBegan(presses, with: event)
        }
    }
}

private struct UpNextContent: View {
    let video: VideoSummary
    let preview: UIImage?
    /// When the countdown plays the video; nil when it doesn't count down.
    let acceptsAt: Date?
    let onPlay: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 24) {
                Text("Up Next").font(.headline).foregroundStyle(.secondary)
                if let preview {
                    Image(uiImage: preview)
                        .resizable()
                        .aspectRatio(16 / 9, contentMode: .fill)
                        .frame(width: 560, height: 315)
                        .clipShape(.rect(cornerRadius: 16))
                }
                Text(video.title).font(.title3).lineLimit(2)
                if let channel = video.channel?.name {
                    Text(channel).foregroundStyle(.secondary)
                }
                HStack(spacing: 32) {
                    Button(action: onPlay) {
                        if let acceptsAt {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                Text("Play Now (\(max(0, Int(acceptsAt.timeIntervalSince(context.date).rounded(.up)))))")
                            }
                        } else {
                            Text("Play Now")
                        }
                    }
                    Button("Close", action: onClose)
                }
            }
            .frame(width: 720, alignment: .leading)
            Spacer()
        }
        .padding(80)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .background(.black.opacity(0.6))
        .task {
            // The countdown accepts on its own; AVKit only shows the date.
            guard let acceptsAt else { return }
            try? await Task.sleep(for: .seconds(max(0, acceptsAt.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            onPlay()
        }
    }
}
