import FooTubeCore
import Foundation
import Testing

@Suite("Favorite channels")
struct FavoriteChannelsTests {
    private func freshDefaults() -> UserDefaults {
        let suite = "footube-favorites-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func `favorites are kept across instances and can be removed`() {
        let defaults = freshDefaults()
        #expect(FavoriteChannels(defaults: defaults).ids().isEmpty)
        FavoriteChannels(defaults: defaults).set(true, for: "A")
        FavoriteChannels(defaults: defaults).set(true, for: "A")
        FavoriteChannels(defaults: defaults).set(true, for: "B")
        #expect(FavoriteChannels(defaults: defaults).ids() == ["A", "B"])
        FavoriteChannels(defaults: defaults).set(false, for: "A")
        #expect(FavoriteChannels(defaults: defaults).ids() == ["B"])
    }

    @Test func `favorites come first and each group keeps its order`() {
        let subscriptions = ["A", "B", "C", "D"].map { Subscription(id: $0, name: $0, avatar: nil) }
        let sorted = FavoriteChannels.favoritesFirst(subscriptions, favorites: ["D", "B", "unsubscribed"])
        #expect(sorted.map(\.id) == ["B", "D", "A", "C"])
    }

    @Test func `new favorites go last and moving swaps neighbors`() {
        let store = FavoriteChannels(defaults: freshDefaults())
        for id in ["C", "gone", "A", "B"] {
            store.set(true, for: id)
        }
        let visible: Set = ["A", "B", "C"]
        store.move("A", by: -1, visible: visible) // past the channel that is no longer subscribed
        #expect(store.ordered() == ["A", "gone", "C", "B"])
        store.move("C", by: 1, visible: visible)
        #expect(store.ordered() == ["A", "gone", "B", "C"])
        store.move("C", by: 1, visible: visible)
        store.move("A", by: -1, visible: visible)
        store.move("unknown", by: 1, visible: visible)
        #expect(store.ordered() == ["A", "gone", "B", "C"])
    }

    @Test func `the list follows the favorites' own order`() {
        let subscriptions = ["A", "B", "C", "D"].map { Subscription(id: $0, name: $0, avatar: nil) }
        let sorted = FavoriteChannels.favoritesFirst(subscriptions, order: ["D", "gone", "B"])
        #expect(sorted.map(\.id) == ["D", "B", "A", "C"])
    }

    @Test func `favorites saved without an order are kept as they were listed`() {
        let defaults = freshDefaults()
        defaults.set(["A", "B", "gone"], forKey: "favoriteChannels.v1")
        #expect(FavoriteChannels(defaults: defaults).ids() == ["A", "B", "gone"])
        // Listed by name, not by ID.
        let subscriptions = [Subscription(id: "B", name: "Ant", avatar: nil), Subscription(id: "A", name: "Bee", avatar: nil)]
        FavoriteChannels(defaults: defaults).migrate(subscriptions)
        #expect(FavoriteChannels(defaults: defaults).ordered() == ["B", "A", "gone"])

        // Only once: a later launch keeps the user's order.
        FavoriteChannels(defaults: defaults).move("A", by: -1, visible: ["A", "B"])
        FavoriteChannels(defaults: defaults).migrate(subscriptions)
        #expect(FavoriteChannels(defaults: defaults).ordered() == ["A", "B", "gone"])
    }
}
