import FooTubeCore
import Foundation
import Observation
import os

/// Observable view of the local subscriptions for SwiftUI.
@MainActor
@Observable
final class SubscriptionsModel {
    private(set) var subscriptions: [Subscription] = []
    private(set) var lastError: String?

    /// Called after this model changed the store (`SyncModel` schedules a round).
    @ObservationIgnored var onLocalChange: (@MainActor () -> Void)?

    private let store: SubscriptionStore
    private let logger = Logger(subsystem: AppInfo.logSubsystem, category: "storage")

    init(store: SubscriptionStore) {
        self.store = store
        subscriptions = store.channels()
    }

    /// Reads the store again after sync merged other devices' changes into it.
    func reload() {
        subscriptions = store.channels()
    }

    func isSubscribed(_ channelID: String) -> Bool {
        subscriptions.contains { $0.id == channelID }
    }

    func toggle(_ channel: ChannelRef, avatar: URL?) {
        do {
            if isSubscribed(channel.id) {
                try store.unsubscribe(channel.id)
            } else {
                try store.subscribe(channel, avatar: avatar)
            }
            subscriptions = store.channels()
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
            subscriptions = store.channels()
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
        subscriptions = store.channels()
        lastError = nil
        onLocalChange?()
        return result
    }

    /// Refreshes the UI and schedules a sync after an external writer (the local transfer server)
    /// changed the store.
    func reloadAndNotifyChange() {
        subscriptions = store.channels()
        onLocalChange?()
    }
}
