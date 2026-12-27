import FooTubeCore
import Foundation
import Observation
import os

/// Observable view of the local subscriptions for SwiftUI.
@MainActor
@Observable
final class SubscriptionsModel {
    private(set) var subscriptions: [Subscription] = []
    /// IDs of the channels listed first. `subscriptions` is already in that order.
    private(set) var favorites: Set<String> = []
    /// The same IDs in the user's order.
    private var favoriteOrder: [String] = []
    private(set) var groups: [ChannelGroup]
    private(set) var lastError: String?

    /// Called after this model changed the store (`SyncModel` schedules a round).
    @ObservationIgnored var onLocalChange: (@MainActor () -> Void)?

    private let store: SubscriptionStore
    private let favoriteStore: FavoriteChannels
    private let groupStore: ChannelGroups
    private let logger = Logger(subsystem: AppInfo.logSubsystem, category: "storage")

    init(store: SubscriptionStore, favoriteStore: FavoriteChannels = FavoriteChannels(), groupStore: ChannelGroups = ChannelGroups()) {
        self.store = store
        self.groupStore = groupStore
        groups = groupStore.groups()
        self.favoriteStore = favoriteStore
        favoriteStore.migrate(store.channels())
        readFavorites()
        readChannels()
    }

    /// Reads the store again after sync merged other devices' changes into it.
    func reload() {
        readChannels()
    }

    func isSubscribed(_ channelID: String) -> Bool {
        subscriptions.contains { $0.id == channelID }
    }

    func isFavorite(_ channelID: String) -> Bool {
        favorites.contains(channelID)
    }

    /// Favorites that are still subscribed: sync can remove a channel and leave its mark behind.
    var subscribedFavorites: Set<String> {
        favorites.intersection(subscriptions.map(\.id))
    }

    /// `filter`, or `.all` when its channel, its group or the last favorite is gone.
    func available(_ filter: FeedFilter) -> FeedFilter {
        filter.available(channels: Set(subscriptions.map(\.id)), favorites: subscribedFavorites, groups: Set(groups.map(\.id)))
    }

    /// Makes a group with one channel in it.
    func createGroup(_ name: String, with channelID: String) {
        changeGroups { try groupStore.create(name, with: channelID) }
    }

    func renameGroup(_ groupID: String, to name: String) {
        changeGroups { try groupStore.rename(groupID, to: name) }
    }

    func toggleGroup(_ groupID: String, for channelID: String) {
        changeGroups { try groupStore.toggle(channelID, in: groupID) }
    }

    /// The group's channels stay subscribed.
    func deleteGroup(_ groupID: String) {
        changeGroups { try groupStore.delete(groupID) }
    }

    private func changeGroups(_ change: () throws -> Void) {
        do {
            try change()
            lastError = nil
        } catch {
            lastError = String(localized: "Couldn't save the group: \(error.localizedDescription)")
        }
        groups = groupStore.groups()
    }

    func toggleFavorite(_ channelID: String) {
        setFavorite(!isFavorite(channelID), for: channelID)
        readChannels()
    }

    private func setFavorite(_ isFavorite: Bool, for channelID: String) {
        favoriteStore.set(isFavorite, for: channelID)
        readFavorites()
    }

    /// Whether the favorite has another one before (-1) or after it (1).
    func canMoveFavorite(_ channelID: String, by offset: Int) -> Bool {
        FavoriteChannels.moved(channelID, by: offset, in: favoriteOrder, visible: subscribedFavorites) != nil
    }

    func moveFavorite(_ channelID: String, by offset: Int) {
        favoriteStore.move(channelID, by: offset, visible: subscribedFavorites)
        readFavorites()
        readChannels()
    }

    private func readFavorites() {
        favoriteOrder = favoriteStore.ordered()
        favorites = Set(favoriteOrder)
    }

    private func readChannels() {
        subscriptions = FavoriteChannels.favoritesFirst(store.channels(), order: favoriteOrder)
    }

    func toggle(_ channel: ChannelRef, avatar: URL?) {
        do {
            if isSubscribed(channel.id) {
                try store.unsubscribe(channel.id)
                setFavorite(false, for: channel.id)
            } else {
                try store.subscribe(channel, avatar: avatar)
            }
            readChannels()
            lastError = nil
            onLocalChange?()
        } catch {
            lastError = String(localized: "Couldn't save subscription: \(error.localizedDescription)")
        }
    }

    /// Keeps avatars the feed refresh found for channels that have none. Runs unasked, so a failure is
    /// only logged; the next refresh tries again.
    func fillAvatars(_ avatars: [String: URL]) {
        do {
            guard try store.fillAvatars(avatars) else { return }
            readChannels()
            onLocalChange?()
        } catch {
            logger.error("Couldn't save avatars: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// A local transfer server backed by this model's store, so imports are visible right away.
    var backupServer: SubscriptionBackupServer {
        SubscriptionBackupServer(store: store)
    }

    /// Exports the channels in NewPipe's `subscriptions.json` format.
    func exportBackupJSON() throws -> Data {
        try store.exportBackupJSON()
    }

    /// Merges a NewPipe-compatible backup into the local subscriptions.
    @discardableResult
    func importBackupJSON(_ data: Data) throws -> SubscriptionBackup.ParseResult {
        let result = try store.importBackupJSON(data)
        readChannels()
        lastError = nil
        onLocalChange?()
        return result
    }

    /// Refreshes the UI and schedules a sync after an external writer (the local transfer server)
    /// changed the store.
    func reloadAndNotifyChange() {
        readChannels()
        onLocalChange?()
    }
}
