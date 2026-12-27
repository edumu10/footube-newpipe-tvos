import FooTubeCore
import SwiftUI

/// Latest uploads from subscribed channels, with a row of the channels above to filter the feed by
/// one of them and open its channel page. Watched videos are left out unless Settings turns that
/// off. Pull to refresh.
struct SubscriptionsView: View {
    let catalog: any Catalog
    /// Switches to the Search tab (empty state action).
    let onSearch: () -> Void

    @Environment(SubscriptionsModel.self) private var subscriptions
    @Environment(FeedModel.self) private var feed
    @Environment(WatchHistoryModel.self) private var watchHistory
    @AppStorage(DevicePreference.hideWatchedInSubscriptions) private var hideWatched = true
    @AppStorage(DevicePreference.hideWatchedInFavorites) private var hideWatchedInFavorites = true
    @State private var path: [ChannelRef] = []
    /// Selection in the row above the feed. Can name a channel that is gone; `current` is the one in effect.
    @AppStorage(DevicePreference.subscriptionsFilter) private var filter = FeedFilter.all

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if subscriptions.subscriptions.isEmpty {
                    ContentUnavailableView {
                        Label("No Subscriptions", systemImage: "person.2")
                    } description: {
                        Text("Search for a channel, open it and choose Subscribe. New videos from your channels appear here.")
                    } actions: {
                        if let error = subscriptions.lastError {
                            ErrorMessage(message: error)
                        }
                        Button("Search YouTube", action: onSearch)
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    feedList
                }
            }
            .navigationTitle("Subscriptions")
            .task(id: Set(subscriptions.subscriptions.map(\.id))) {
                await feed.refresh(subscriptions.subscriptions)
            }
            .onChange(of: current) { _, current in
                // Its channel or the last favorite was just removed: subscribing or marking one again
                // later must not bring the filter back. A saved filter that isn't valid yet at launch
                // is no change, so it is kept.
                if current == .all, filter != .all {
                    filter = .all
                }
            }
            .navigationDestination(for: ChannelRef.self) { channel in
                ChannelView(catalog: catalog, channel: channel)
            }
        }
    }

    /// The filter in effect: "All" after unsubscribing from the selected channel.
    private var current: FeedFilter {
        subscriptions.available(filter)
    }

    /// The selected channel; nil for the other filters.
    private var selected: Subscription? {
        guard case let .channel(id) = current else { return nil }
        return subscriptions.subscriptions.first { $0.id == id }
    }

    private var selectedGroup: ChannelGroup? {
        guard case let .group(id) = current else { return nil }
        return subscriptions.groups.first { $0.id == id }
    }

    /// The filter's videos, watched ones included.
    private var allVideos: [VideoSummary] {
        feed.snapshot?.videos(for: current, favorites: subscriptions.subscribedFavorites, groups: subscriptions.groups) ?? []
    }

    private var videos: [VideoSummary] {
        guard current.hidesWatched(general: hideWatched, inFavorites: hideWatchedInFavorites) else { return allVideos }
        return allVideos.filter { !watchHistory.isWatched($0.id) }
    }

    private var feedList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ChannelFilter(filter: $filter, onOpen: { path.append($0) })
                VStack(alignment: .leading, spacing: 16) {
                    if let error = subscriptions.lastError {
                        ErrorMessage(message: error)
                    }
                    if let error = feed.lastError {
                        ErrorMessage(message: error)
                    }
                    header
                    if current == .all {
                        ContinueWatchingRow(onOpenChannel: { path.append($0) })
                    }
                    if feed.snapshot == nil, feed.isRefreshing {
                        // First load only; later refreshes show the system pull-to-refresh spinner.
                        ProgressView().frame(maxWidth: .infinity)
                    }
                    if let selected, videos.isEmpty, !feed.isRefreshing {
                        Text("No recent videos from \(selected.name) in the feed.")
                            .foregroundStyle(.secondary)
                    } else if current == .favorites, videos.isEmpty, !feed.isRefreshing {
                        Group {
                            if allVideos.isEmpty {
                                Text("No recent videos from your favorites in the feed.")
                            } else {
                                Text("You've watched all recent videos from your favorites.")
                            }
                        }
                        .foregroundStyle(.secondary)
                    } else if selectedGroup != nil, videos.isEmpty, !feed.isRefreshing {
                        Text("No recent videos from this group in the feed. Long-press a channel to add it to the group.")
                            .foregroundStyle(.secondary)
                    }
                    VideoGrid(videos: videos, onOpenChannel: { path.append($0) })
                        .id(current) // a new filter starts with fresh cards
                }
                .padding(.horizontal)
            }
            .padding(.bottom)
        }
        .refreshable {
            await feed.refresh(subscriptions.subscriptions, force: true)
        }
    }

    /// The filter's name with a link to its channel page, and when the feed was updated.
    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let selected {
                Button {
                    path.append(selected.channel)
                } label: {
                    HStack(spacing: 4) {
                        Text(selected.name)
                            .font(.headline)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Opens the channel"))
            }
            HStack(alignment: .firstTextBaseline) {
                if let fetchedAt = feed.snapshot?.fetchedAt {
                    Text("Updated \(fetchedAt, format: .relative(presentation: .named))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if current == .favorites {
                    Spacer()
                    FavoritesWatchedButton()
                        .font(.footnote)
                }
            }
        }
    }
}

/// "All", "Favorites" (once there is one), the channel groups and one avatar per subscribed channel in a horizontal row,
/// favorites first; tapping one filters the feed, a long press on a channel opens its page or marks it
/// as a favorite.
private struct ChannelFilter: View {
    @Binding var filter: FeedFilter
    let onOpen: (ChannelRef) -> Void

    @Environment(SubscriptionsModel.self) private var subscriptions
    @Environment(FeedModel.self) private var feed
    @Environment(WatchHistoryModel.self) private var watchHistory

    @ScaledMetric(relativeTo: .caption) private var avatarSize: CGFloat = 56
    @State private var groupPrompt: GroupPrompt?

    var body: some View {
        let current = subscriptions.available(filter)
        let favorites = subscriptions.subscribedFavorites
        let withNew = feed.newVideos.channelIDs { watchHistory.isWatched($0) } // once for all channels
        // A line separates the favorites from the other channels; titles don't fit in the row.
        let firstOther = favorites.isEmpty ? nil : subscriptions.subscriptions.first { !favorites.contains($0.id) }?.id
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 12) {
                FilterItem(title: String(localized: "All"), isSelected: current == .all, width: avatarSize + 20) {
                    filter = .all
                } icon: {
                    Image(systemName: "square.grid.2x2")
                        .font(.title3)
                        .frame(width: avatarSize, height: avatarSize)
                        .background(.fill.tertiary, in: .circle)
                }
                if !favorites.isEmpty {
                    FilterItem(title: String(localized: "Favorites"), isSelected: current == .favorites, width: avatarSize + 20) {
                        filter = current == .favorites ? .all : .favorites
                    } icon: {
                        Image(systemName: "star.fill")
                            .font(.title3)
                            .foregroundStyle(.yellow)
                            .frame(width: avatarSize, height: avatarSize)
                            .background(.fill.tertiary, in: .circle)
                    }
                }
                ForEach(subscriptions.groups) { group in
                    groupItem(group, isSelected: current == .group(group.id))
                }
                ForEach(subscriptions.subscriptions) { subscription in
                    HStack(alignment: .top, spacing: 12) {
                        if subscription.id == firstOther {
                            Divider()
                                .frame(height: avatarSize)
                                .accessibilityHidden(true)
                        }
                        item(subscription, isSelected: current == .channel(subscription.id), hasNew: withNew.contains(subscription.id))
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
        .groupPrompts($groupPrompt)
    }

    private func groupItem(_ group: ChannelGroup, isSelected: Bool) -> some View {
        FilterItem(title: group.name, isSelected: isSelected, width: avatarSize + 20) {
            filter = isSelected ? .all : .group(group.id)
        } icon: {
            Image(systemName: "folder")
                .font(.title3)
                .frame(width: avatarSize, height: avatarSize)
                .background(.fill.tertiary, in: .circle)
        }
        .contextMenu {
            GroupMenu(group: group, prompt: $groupPrompt)
        }
    }

    private func item(_ subscription: Subscription, isSelected: Bool, hasNew: Bool) -> some View {
        FilterItem(title: subscription.name, isSelected: isSelected, width: avatarSize + 20) {
            filter = isSelected ? .all : .channel(subscription.id)
        } icon: {
            RemoteImage(url: subscription.avatar, size: CGSize(width: avatarSize, height: avatarSize))
                .frame(width: avatarSize, height: avatarSize)
                .clipShape(.circle)
                .overlay(alignment: .bottomTrailing) {
                    if subscriptions.isFavorite(subscription.id) {
                        FavoriteBadge()
                            .font(.caption2)
                            .padding(3)
                            .background(.background, in: .circle)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if hasNew {
                        NewVideosBadge()
                            .font(.system(size: 10))
                            .padding(3)
                            .background(.background, in: .circle)
                    }
                }
        }
        .contextMenu {
            ChannelMenu(
                channel: subscription.channel,
                onOpen: onOpen,
                onNewGroup: { groupPrompt = .create(channelID: subscription.id) },
            )
        }
    }
}

private struct FilterItem<Icon: View>: View {
    let title: String
    let isSelected: Bool
    let width: CGFloat
    let action: () -> Void
    @ViewBuilder let icon: Icon

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                icon
                    .padding(3)
                    .overlay {
                        Circle().strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2.5)
                    }
                Text(title)
                    .font(.caption)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
            }
            .frame(width: width)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
