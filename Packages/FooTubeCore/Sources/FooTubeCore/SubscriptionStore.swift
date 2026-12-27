import Foundation
import os

/// A subscribed channel.
public struct Subscription: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let avatar: URL?

    public init(id: String, name: String, avatar: URL?) {
        self.id = id
        self.name = name
        self.avatar = avatar
    }

    public var channel: ChannelRef {
        ChannelRef(id: id, name: name)
    }
}

/// Subscriptions kept on this device (and synced to the household's Worker when sync is on). No
/// Google account involved.
///
/// Kept in `UserDefaults` as a `SubscriptionsDocument`: on tvOS that is the persistent local store
/// (up to ~500 KB); files in Application Support or Caches can be purged while the app is not
/// running. A few hundred channels fit comfortably. Unsubscribing leaves a removal marker that the
/// readers hide, so another device's sync can't bring the channel back.
public struct SubscriptionStore: SyncableStore {
    let defaults: UserDefaults
    let now: @Sendable () -> Date
    private let key = "subscriptions.v2"
    private let legacyKey = "subscriptions.v1"
    private let logger = Logger(subsystem: AppInfo.logSubsystem, category: "storage")

    /// `now` stamps changes and the one-time migration from `subscriptions.v1`.
    public init(defaults: UserDefaults = .standard, now: @escaping @Sendable () -> Date = { .now }) {
        self.defaults = defaults
        self.now = now
    }

    /// Alphabetical by name.
    public func channels() -> [Subscription] {
        document().entries
            .filter { $0.removedAt == nil }
            .map(\.subscription)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func isSubscribed(_ channelID: String) -> Bool {
        document().entries.contains { $0.id == channelID && $0.removedAt == nil }
    }

    /// Adds the channel, or refreshes its name/avatar if already subscribed.
    public func subscribe(_ channel: ChannelRef, avatar: URL?) throws {
        var document = document()
        let index = document.entries.firstIndex { $0.id == channel.id }
        let live = index.map { document.entries[$0] }.flatMap { $0.removedAt == nil ? $0 : nil }
        let name = channel.name ?? live?.name ?? channel.id
        let avatar = avatar ?? live?.avatar
        if let live, live.name == name, live.avatar == avatar {
            return
        }
        var record = SubscriptionRecord(id: channel.id, name: name, avatar: avatar, changedAt: SyncCoding.timestamp(now()))
        if let index {
            record.isFavorite = document.entries[index].isFavorite
            record.favoriteChangedAt = document.entries[index].favoriteChangedAt
            document.entries[index] = record
        } else {
            document.entries.append(record)
        }
        try save(document)
    }

    /// Adds avatars to subscribed channels that have none (imported ones), in one write. Returns
    /// whether anything changed. `changedAt` moves by just one millisecond: enough to reach the other
    /// devices, but this automatic change never beats an unsubscribe made there in the meantime.
    public func fillAvatars(_ avatars: [String: URL]) throws -> Bool {
        var document = document()
        var changed = false
        for index in document.entries.indices {
            let entry = document.entries[index]
            guard entry.removedAt == nil, entry.avatar == nil, let avatar = avatars[entry.id] else { continue }
            let milliseconds = (entry.changedAt.timeIntervalSince1970 * 1000).rounded() + 1
            document.entries[index].avatar = avatar
            document.entries[index].changedAt = Date(timeIntervalSince1970: milliseconds / 1000)
            changed = true
        }
        if changed {
            try save(document)
        }
        return changed
    }

    /// IDs of the subscribed channels marked as favorites.
    public func favorites() -> Set<String> {
        Set(document().entries.filter { $0.removedAt == nil && $0.isFavorite == true }.map(\.id))
    }

    /// Marks a subscribed channel as a favorite or not. `changedAt` stays, so this never competes with
    /// subscribing and unsubscribing on other devices.
    public func setFavorite(_ isFavorite: Bool, for channelID: String) throws {
        var document = document()
        guard let index = document.entries.firstIndex(where: { $0.id == channelID && $0.removedAt == nil }) else { return }
        document.entries[index].mark(isFavorite, at: SyncCoding.timestamp(now()))
        try save(document)
    }

    /// For `AppBackup`: marks the subscribed ones of these channels as favorites too, in one write.
    func addFavorites(_ channelIDs: Set<String>) throws {
        var document = document()
        let date = SyncCoding.timestamp(now())
        for index in document.entries.indices {
            let entry = document.entries[index]
            guard entry.removedAt == nil, entry.isFavorite != true, channelIDs.contains(entry.id) else { continue }
            document.entries[index].mark(true, at: date)
        }
        try save(document)
    }

    /// Takes over favorites kept before they were part of the subscriptions. They count as marked when
    /// the subscription last changed, so any change made on purpose, here or elsewhere, is newer.
    func adoptFavorites(_ channelIDs: [String]) throws {
        guard !channelIDs.isEmpty else { return }
        var document = document()
        for index in document.entries.indices {
            let entry = document.entries[index]
            guard entry.removedAt == nil, entry.favoriteChangedAt == nil, channelIDs.contains(entry.id) else { continue }
            document.entries[index].mark(true, at: entry.changedAt)
        }
        try save(document)
    }

    /// Turns the subscription into a removal marker, no longer a favorite.
    public func unsubscribe(_ channelID: String) throws {
        var document = document()
        guard let index = document.entries.firstIndex(where: { $0.id == channelID && $0.removedAt == nil }) else { return }
        let date = SyncCoding.timestamp(now())
        document.entries[index].changedAt = date
        document.entries[index].removedAt = date
        if document.entries[index].isFavorite == true {
            document.entries[index].mark(false, at: date)
        }
        try save(document)
    }

    /// For sync: every entry including removal markers. Migrates `subscriptions.v1` on first use.
    public func document() -> SubscriptionsDocument {
        defaults.syncDocument(SubscriptionsDocument.self, forKey: key, migratingFrom: legacyKey, logger: logger) {
            let date = SyncCoding.timestamp(now())
            let list = defaults.data(forKey: legacyKey).flatMap { try? JSONDecoder().decode([Subscription].self, from: $0) } ?? []
            let records = list.map { SubscriptionRecord(id: $0.id, name: $0.name, avatar: $0.avatar, changedAt: date) }
            return SubscriptionsDocument(entries: records.sorted { $0.id < $1.id })
        }
    }

    /// For sync: saves a merged document as is.
    public func replace(_ document: SubscriptionsDocument) throws(SyncDocumentError) {
        try defaults.setSyncDocument(document, forKey: key)
    }

    private func save(_ document: SubscriptionsDocument) throws(SyncDocumentError) {
        let entries = SyncMerge.withoutExpiredMarkers(document.entries, now: now())
        try replace(SubscriptionsDocument(entries: entries.sorted { $0.id < $1.id }))
    }
}

private extension SubscriptionRecord {
    /// Always later than the previous change, even one stamped by a device whose clock is ahead.
    mutating func mark(_ isFavorite: Bool, at date: Date) {
        self.isFavorite = isFavorite
        favoriteChangedAt = favoriteChangedAt.map { max(date, SyncCoding.timestamp($0 + 0.0015)) } ?? date
    }
}

extension SubscriptionStore {
    /// Exports the current channels in NewPipe's `subscriptions.json` format.
    public func exportBackupJSON() throws -> Data {
        try SubscriptionBackup.encode(channels())
    }

    /// Merges a NewPipe-compatible backup into the local subscriptions with one store write.
    /// Existing avatars are kept; a channel that was unsubscribed becomes active again. Channels
    /// absent from the backup are left untouched, so an import never wipes the current list.
    @discardableResult
    public func importBackupJSON(_ data: Data) throws -> SubscriptionBackup.ParseResult {
        let result = try SubscriptionBackup.parse(data, saved: Set(channels().map(\.id)))
        guard !result.channels.isEmpty else { return result }
        var document = document()
        let date = SyncCoding.timestamp(now())
        for channel in result.channels {
            let record = SubscriptionRecord(id: channel.id, name: channel.name, avatar: nil, changedAt: date)
            if let index = document.entries.firstIndex(where: { $0.id == channel.id }) {
                let existing = document.entries[index]
                document.entries[index] = SubscriptionRecord(
                    id: channel.id,
                    name: channel.name,
                    avatar: existing.removedAt == nil ? existing.avatar : nil,
                    changedAt: date,
                    isFavorite: existing.isFavorite,
                    favoriteChangedAt: existing.favoriteChangedAt,
                )
            } else {
                document.entries.append(record)
            }
        }
        try save(document)
        return result
    }
}
