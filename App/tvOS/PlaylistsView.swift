import FooTubeCore
import SwiftUI

/// A channel's playlists, series and podcasts; selecting one opens it.
struct PlaylistsView: View {
    private let channelName: String?
    @State private var model: ChannelPlaylistsModel

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 48), count: 4)

    init(catalog: any Catalog, playlists: ChannelPlaylists) {
        channelName = playlists.channel.name
        _model = State(initialValue: ChannelPlaylistsModel(catalog: catalog, start: playlists.start))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 48) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Playlists")
                        .font(.title2)
                        .accessibilityAddTraits(.isHeader)
                    if let channelName {
                        Text(verbatim: channelName)
                            .foregroundStyle(.secondary)
                    }
                }
                LazyVGrid(columns: columns, alignment: .leading, spacing: 64) {
                    ForEach(model.playlists) { playlist in
                        NavigationLink(value: playlist) {
                            PlaylistCard(playlist: playlist)
                        }
                        .buttonStyle(.borderless)
                        .buttonBorderShape(.roundedRectangle(radius: VideoThumbnail.cornerRadius))
                        .onAppear {
                            if playlist.id == model.playlists.last?.id {
                                model.loadMore()
                            }
                        }
                    }
                }
                if let error = model.error {
                    ErrorMessage(message: error)
                    Button("Try Again", action: model.loadMore)
                } else if model.isEmpty {
                    Text("This channel has no playlists.")
                        .foregroundStyle(.secondary)
                        .focusable() // keeps the focus on this page, not on the tab bar
                } else if model.playlists.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .focusable()
                } else if model.isLoading {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .padding(80)
        }
        .scrollClipDisabled() // focused cards lift past the edges
        .task { await model.load() }
    }
}

/// Label of a borderless playlist button, like `VideoCard`.
private struct PlaylistCard: View {
    let playlist: PlaylistSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PlaylistThumbnail(playlist: playlist)
                .clipShape(VideoThumbnail.shape)
                .hoverEffect(.highlight)
            Text(playlist.title)
                .font(.callout)
                .foregroundStyle(.primary)
                .lineLimit(2, reservesSpace: true)
        }
    }
}

/// A playlist's videos in its order. Selecting one plays only that video; Play All, or "Play List from
/// Here" in the long-press menu, puts the rest in the queue.
struct PlaylistView: View {
    @State private var model: PlaylistModel
    /// Play All is loading the rest of a long playlist.
    @State private var preparing: Task<Void, Never>?

    @Environment(PlaybackController.self) private var playback

    init(catalog: any Catalog, playlist: PlaylistSummary) {
        _model = State(initialValue: PlaylistModel(catalog: catalog, playlist: playlist))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 48) {
                header
                VideoGrid(videos: model.videos, onReachEnd: model.loadMore, onPlayFromHere: { play(from: $0.id) })
                if let error = model.error {
                    ErrorMessage(message: error)
                    Button("Try Again", action: model.loadMore)
                } else if model.isEmpty {
                    Text("This playlist has no videos.")
                        .foregroundStyle(.secondary)
                } else if model.isLoading {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .padding(80)
        }
        .scrollClipDisabled() // focused cards lift past the edges
        .task { await model.load() }
        .onDisappear { preparing?.cancel() } // left the page: don't open the player anymore
    }

    /// A full-width focus section, so pressing up from any first-row card lands on Play All. The button
    /// is there from the start and keeps the focus on this page while the videos load.
    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: model.playlist.title)
                .font(.title2)
                .accessibilityAddTraits(.isHeader)
            Group {
                if let count = model.shownCount {
                    Text("\(count) videos")
                } else if let count = model.playlist.videoCount {
                    Text(verbatim: count) // YouTube's, while there is more to load
                }
            }
            .foregroundStyle(.secondary)
            HStack(spacing: 32) {
                Button("Play All", systemImage: "play.fill") { play() }
                if preparing != nil {
                    ProgressView()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
    }

    private func play(from first: VideoID? = nil) {
        guard preparing == nil else { return }
        preparing = Task {
            let videos = await model.videosToPlay(from: first)
            if !Task.isCancelled {
                playback.playList(videos)
            }
            preparing = nil
        }
    }
}
