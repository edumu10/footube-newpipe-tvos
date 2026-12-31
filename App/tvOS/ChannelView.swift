import FooTubeCore
import SwiftUI

/// Channel header with Subscribe and Playlists, then its uploads, newest first, with paging.
struct ChannelView: View {
    @State private var model: ChannelModel
    @AppStorage(DevicePreference.fullVideosOnlyInChannel) private var fullVideosOnly = true

    @Environment(SubscriptionsModel.self) private var subscriptions

    init(catalog: any Catalog, channel: ChannelRef) {
        _model = State(initialValue: ChannelModel(catalog: catalog, channel: channel))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 48) {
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
            .padding(80)
        }
        .scrollClipDisabled() // focused cards lift past the edges
        .task(id: model.channel.id) { await model.load() }
    }

    /// A full-width focus section, so pressing up from any first-row card lands on Subscribe.
    private var header: some View {
        HStack(spacing: 32) {
            RemoteImage(url: model.page?.avatar, size: CGSize(width: 160, height: 160))
                .frame(width: 160, height: 160)
                .clipShape(.circle)
            VStack(alignment: .leading, spacing: 12) {
                Text(model.name ?? String(localized: "Channel"))
                    .font(.title2)
                if let facts = model.facts {
                    Text(verbatim: facts)
                        .foregroundStyle(.secondary)
                }
                if let description = model.page?.description {
                    Text(verbatim: description)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .frame(maxWidth: 1200, alignment: .leading)
                }
                HStack(spacing: 24) {
                    Button(subscriptions.isSubscribed(model.channel.id) ? LocalizedStringKey("Unsubscribe") : LocalizedStringKey("Subscribe")) {
                        subscriptions.toggle(model.page?.channel ?? model.channel, avatar: model.page?.avatar)
                    }
                    .disabled(model.page == nil) // wait for the real name and avatar
                    if subscriptions.isSubscribed(model.channel.id) {
                        FavoriteButton(channelID: model.channel.id)
                    }
                    if let page = model.page, let start = page.playlists {
                        NavigationLink("Playlists", value: ChannelPlaylists(channel: page.channel, start: start))
                    }
                }
                Button {
                    fullVideosOnly.toggle()
                } label: {
                    LabeledContent("Full Videos Only") {
                        Text(fullVideosOnly ? "On" : "Off")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
    }
}
