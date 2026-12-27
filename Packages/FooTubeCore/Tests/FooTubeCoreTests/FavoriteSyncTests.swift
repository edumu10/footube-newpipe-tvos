@testable import FooTubeCore
import Foundation
import Testing

@Suite("Synced favorites")
struct FavoriteSyncTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let blender = ChannelRef(id: "UC1", name: "Blender")

    private func freshDefaults() -> UserDefaults {
        let suite = "footube-favorite-sync-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func store(_ defaults: UserDefaults, at seconds: Double) -> SubscriptionStore {
        let date = start + seconds
        return SubscriptionStore(defaults: defaults, now: { date })
    }

    private func record(changed: Double = 0, removed: Bool = false, favorite: Bool? = nil, at marked: Double? = nil) -> SubscriptionRecord {
        SubscriptionRecord(
            id: "UC1", name: "Blender", avatar: nil, changedAt: start + changed, removedAt: removed ? start + changed : nil,
            isFavorite: favorite, favoriteChangedAt: marked.map { start + $0 },
        )
    }

    /// Merges both ways round, which must give the same document.
    private func merged(_ first: SubscriptionRecord, _ second: SubscriptionRecord) throws -> SubscriptionRecord {
        let one = merge(SubscriptionsDocument(entries: [first]), SubscriptionsDocument(entries: [second]), lastSyncAt: nil, now: start + 1000)
        let other = merge(SubscriptionsDocument(entries: [second]), SubscriptionsDocument(entries: [first]), lastSyncAt: nil, now: start + 1000)
        #expect(one == other)
        return try #require(one.entries.first)
    }

    @Test func `the later favorite change wins, whichever subscription change is later`() throws {
        let result = try merged(record(changed: 50, favorite: true, at: 10), record(changed: 0, favorite: false, at: 20))
        #expect(result == record(changed: 50, favorite: false, at: 20))
        #expect(try merged(record(favorite: true, at: 10), record(favorite: false, at: 10)).isFavorite == true)
    }

    @Test func `marking a channel doesn't undo an unsubscribe`() throws {
        let result = try merged(record(changed: 50, removed: true, favorite: false, at: 50), record(changed: 0, favorite: true, at: 60))
        #expect(result.removedAt == start + 50)
    }

    @Test func `a document without the fields never removes a favorite`() throws {
        #expect(try merged(record(changed: 90), record(changed: 0, favorite: true, at: 10)) == record(changed: 90, favorite: true, at: 10))
        let old = Data(#"{"entries":[{"changedAt":"2027-01-15T08:00:00.000Z","id":"UC1","name":"Blender"}],"format":1}"#.utf8)
        let document = try SyncCoding.decode(SubscriptionsDocument.self, from: old)
        #expect(document.entries == [record()])
        #expect(try SyncCoding.encode(document) == old)
    }

    @Test func `marking keeps the subscription's own date and survives a new subscribe`() throws {
        let defaults = freshDefaults()
        try store(defaults, at: 0).subscribe(blender, avatar: nil)
        try store(defaults, at: 10).setFavorite(true, for: "UC1")
        #expect(store(defaults, at: 10).document().entries == [record(favorite: true, at: 10)])
        try store(defaults, at: 20).subscribe(ChannelRef(id: "UC1", name: "Blender Studio"), avatar: nil)
        #expect(store(defaults, at: 20).favorites() == ["UC1"])

        try store(defaults, at: 30).unsubscribe("UC1")
        #expect(store(defaults, at: 30).favorites().isEmpty)
        try store(defaults, at: 40).subscribe(blender, avatar: nil)
        #expect(store(defaults, at: 40).favorites().isEmpty)
    }

    @Test func `a change here is newer than one from a clock that runs ahead`() throws {
        let defaults = freshDefaults()
        try store(defaults, at: 0).replace(SubscriptionsDocument(entries: [record(favorite: true, at: 500)]))
        try store(defaults, at: 10).setFavorite(false, for: "UC1")
        let changed = try #require(store(defaults, at: 10).document().entries.first)
        #expect(try merged(changed, record(favorite: true, at: 500)).isFavorite == false)
    }

    @Test func `favorites kept only on the device move over once`() throws {
        let defaults = freshDefaults()
        let subscriptions = store(defaults, at: 0)
        try subscriptions.subscribe(blender, avatar: nil)
        let order = FavoriteChannels(defaults: defaults)
        order.set(true, for: "UC1")
        try order.moveMarks(to: subscriptions)
        #expect(subscriptions.document().entries == [record(favorite: true, at: 0)])

        // A server that never heard of favorites doesn't take the mark away.
        let server = SubscriptionsDocument(entries: [record()])
        #expect(merge(subscriptions.document(), server, lastSyncAt: start + 5, now: start + 10).entries == [record(favorite: true, at: 0)])

        try store(defaults, at: 20).setFavorite(false, for: "UC1")
        try order.moveMarks(to: subscriptions)
        #expect(subscriptions.favorites().isEmpty)
    }

    @Test func `the order follows favorites changed on another device`() {
        let order = FavoriteChannels(defaults: freshDefaults())
        for id in ["C", "A"] {
            order.set(true, for: id)
        }
        #expect(order.update(favorites: ["A", "B", "D"], channels: ["D", "A", "B", "C"]) == ["A", "D", "B"])
        #expect(order.update(favorites: ["A", "B", "D"], channels: ["A", "B", "C", "D"]) == ["A", "D", "B"])
    }
}
