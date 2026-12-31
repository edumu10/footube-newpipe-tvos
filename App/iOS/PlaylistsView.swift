import FooTubeCore
import SwiftUI

/// A channel's playlists, series and podcasts; tapping one opens it.
struct PlaylistsView: View {
    @State private var model: ChannelPlaylistsModel
    @ScaledMetric(relativeTo: .body) private var minimumWidth: CGFloat = 300

    init(catalog: any Catalog, playlists: ChannelPlaylists) {
        _model = State(initialValue: ChannelPlaylistsModel(catalog: catalog, start: playlists.start))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: minimumWidth), spacing: 16, alignment: .top)], alignment: .leading, spacing: 24) {
                    ForEach(model.playlists) { playlist in
                        NavigationLink(value: playlist) {
                            VStack(alignment: .leading, spacing: 8) {
                                PlaylistThumbnail(playlist: playlist)
                                    .clipShape(VideoThumbnail.shape)
                                Text(playlist.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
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
                } else if model.isLoading {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .padding()
        }
        .navigationTitle("Playlists")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }
}

/// A playlist's videos in its order; tapping one plays it.
struct PlaylistView: View {
    @State private var model: PlaylistModel

    init(catalog: any Catalog, playlist: PlaylistSummary) {
        _model = State(initialValue: PlaylistModel(catalog: catalog, playlist: playlist))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VideoGrid(videos: model.videos, onReachEnd: model.loadMore)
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
            .padding()
        }
        .navigationTitle(Text(verbatim: model.playlist.title))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }
}
