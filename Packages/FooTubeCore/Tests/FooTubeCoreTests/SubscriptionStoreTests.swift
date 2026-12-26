import FooTubeCore
import Foundation
import Testing

@Suite("Local subscriptions")
struct SubscriptionStoreTests {
    let blender = ChannelRef(id: "UCSMOQeBJ2RAnuFungnQOxLg", name: "Blender")
    let rick = ChannelRef(id: "UCuAXFkgsw1L7xaCfnd5JJOw", name: "Rick Astley")

    private func freshDefaults() -> UserDefaults {
        let suite = "footube-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func `subscribing twice keeps one entry and unsubscribing removes it`() throws {
        let store = SubscriptionStore(defaults: freshDefaults())
        try store.subscribe(blender, avatar: nil)
        try store.subscribe(blender, avatar: URL(string: "https://yt3.ggpht.com/a.jpg"))
        #expect(store.channels().map(\.id) == [blender.id])
        #expect(store.channels().first?.avatar != nil)
        #expect(store.isSubscribed(blender.id))
        try store.unsubscribe(blender.id)
        #expect(store.channels().isEmpty)
        #expect(!store.isSubscribed(blender.id))
    }

    @Test func `re-subscribing without an avatar keeps the stored one`() throws {
        let store = SubscriptionStore(defaults: freshDefaults())
        try store.subscribe(blender, avatar: URL(string: "https://yt3.ggpht.com/a.jpg"))
        try store.subscribe(ChannelRef(id: blender.id, name: nil), avatar: nil)
        #expect(store.channels() == [Subscription(id: blender.id, name: "Blender", avatar: URL(string: "https://yt3.ggpht.com/a.jpg"))])
    }

    @Test func `filling avatars only touches subscribed channels without one`() throws {
        let store = SubscriptionStore(defaults: freshDefaults())
        let old = try #require(URL(string: "https://yt3.ggpht.com/old.jpg"))
        let new = try #require(URL(string: "https://yt3.ggpht.com/new.jpg"))
        try store.subscribe(blender, avatar: nil)
        try store.subscribe(rick, avatar: old)
        #expect(try store.fillAvatars([blender.id: new, rick.id: new, "unknown": new]))
        #expect(store.channels().map(\.avatar) == [new, old])
        #expect(try !store.fillAvatars([blender.id: old]))
        try store.unsubscribe(blender.id)
        #expect(try !store.fillAvatars([blender.id: new]))
        #expect(!store.isSubscribed(blender.id))
    }

    @Test func `a filled avatar doesn't undo a later unsubscribe on another device`() throws {
        let clock = TestClock(Date(timeIntervalSince1970: 1_800_000_000))
        let here = SubscriptionStore(defaults: freshDefaults(), now: clock.now)
        let there = SubscriptionStore(defaults: freshDefaults(), now: clock.now)
        try here.subscribe(blender, avatar: nil)
        try there.replace(here.document())
        clock.advance(by: 60)
        try there.unsubscribe(blender.id)
        clock.advance(by: 60)
        let avatar = try #require(URL(string: "https://yt3.ggpht.com/a.jpg"))
        #expect(try here.fillAvatars([blender.id: avatar]))
        let filled = try #require(here.document().entries.first)
        let removed = try #require(there.document().entries.first)
        #expect(filled.changedAt < removed.changedAt)
    }

    @Test func `channels are listed alphabetically by name`() throws {
        let store = SubscriptionStore(defaults: freshDefaults())
        try store.subscribe(rick, avatar: nil)
        try store.subscribe(blender, avatar: nil)
        #expect(store.channels().map(\.name) == ["Blender", "Rick Astley"])
    }

    @Test func `subscriptions survive a new store instance on the same defaults`() throws {
        let defaults = freshDefaults()
        try SubscriptionStore(defaults: defaults).subscribe(blender, avatar: URL(string: "https://yt3.ggpht.com/a.jpg"))
        let channels = SubscriptionStore(defaults: defaults).channels()
        #expect(channels.map(\.id) == [blender.id])
        #expect(channels.first?.avatar?.absoluteString == "https://yt3.ggpht.com/a.jpg")
    }
}
