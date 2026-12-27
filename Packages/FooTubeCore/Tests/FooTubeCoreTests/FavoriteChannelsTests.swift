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
}
