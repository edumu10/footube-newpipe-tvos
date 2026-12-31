import FooTubeCore
import SwiftUI

/// Channel header with Subscribe and Playlists, then its uploads, newest first, with paging.
struct ChannelView: View {
    @State private var model: ChannelModel
    @AppStorage(DevicePreference.fullVideosOnlyInChannel) private var fullVideosOnly = true

    @Environment(SubscriptionsModel.self) private var subscriptions
    @ScaledMetric(relativeTo: .title) private var avatarSize: CGFloat = 80

    init(catalog: any Catalog, channel: ChannelRef) {
        _model = State(initialValue: ChannelModel(catalog: catalog, channel: channel))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let error = model.error {
                    ErrorMessage(message: error)
                }
                if model.page == nil, model.error == nil {
                    ProgressView().frame(maxWidth: .infinity)
                }
                // All uploads belong to this channel, so no "Open channel" menu here.
                VideoGrid(videos: model.shownVideos, onReachEnd: model.loadMore)
                if model.isLoadingMore {
                    ProgressView().frame(maxWidth: .infinity)
                }
                if model.showsLoadMoreButton {
                    Button("Load More", action: model.loadMoreFromButton)
                        .frame(maxWidth: .infinity)
                } else if model.hidesEverything {
                    Text("This channel has no full videos. Turn off Full Videos Only to see its Shorts and live streams.")
                        .foregroundStyle(.secondary)
                } else if model.isEmpty {
                    Text("This channel has no videos.")
                        .foregroundStyle(.secondary)
                }
            }
            .onChange(of: fullVideosOnly, initial: true) { _, isOn in
                model.setFullVideosOnly(isOn)
            }
            .padding()
        }
        .navigationTitle(model.name ?? String(localized: "Channel"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                RemoteImage(url: model.page?.avatar, size: CGSize(width: avatarSize, height: avatarSize))
                    .frame(width: avatarSize, height: avatarSize)
                    .clipShape(.circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.name ?? String(localized: "Channel"))
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    if let facts = model.facts {
                        Text(verbatim: facts)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    subscribeButton
                        .disabled(model.page == nil) // wait for the real name and avatar
                }
            }
            if let description = model.page?.description {
                Text(verbatim: description)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            if let page = model.page, let start = page.playlists {
                NavigationLink("Playlists", value: ChannelPlaylists(channel: page.channel, start: start))
                    .buttonStyle(.bordered)
            }
            Toggle("Full Videos Only", isOn: $fullVideosOnly)
                .font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var subscribeButton: some View {
        let toggle = { subscriptions.toggle(model.page?.channel ?? model.channel, avatar: model.page?.avatar) }
        if subscriptions.isSubscribed(model.channel.id) {
            Button("Unsubscribe", action: toggle)
                .buttonStyle(.bordered)
        } else {
            Button("Subscribe", action: toggle)
                .buttonStyle(.borderedProminent)
        }
    }
}
