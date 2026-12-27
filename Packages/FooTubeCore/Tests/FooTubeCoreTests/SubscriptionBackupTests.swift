import FooTubeCore
import Foundation
import Testing

@Suite("NewPipe subscription backup")
struct SubscriptionBackupTests {
    let blender = ChannelRef(id: "UCSMOQeBJ2RAnuFungnQOxLg", name: "Blender")
    let rick = ChannelRef(id: "UCuAXFkgsw1L7xaCfnd5JJOw", name: "Rick Astley")

    private func freshDefaults() -> UserDefaults {
        let suite = "footube-backup-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func json(_ text: String) -> Data {
        Data(text.utf8)
    }

    @Test func `export writes NewPipe subscriptions JSON that imports back`() throws {
        let store = SubscriptionStore(defaults: freshDefaults())
        try store.subscribe(blender, avatar: nil)
        try store.subscribe(rick, avatar: nil)

        let exported = try store.exportBackupJSON()
        let object = try JSONSerialization.jsonObject(with: exported) as? [String: Any]
        let entries = try #require(object?["subscriptions"] as? [[String: Any]])
        #expect(entries.count == 2)
        #expect(entries.allSatisfy { ($0["service_id"] as? Int) == 0 })
        #expect(entries.contains { ($0["url"] as? String) == "https://www.youtube.com/channel/\(blender.id)" && ($0["name"] as? String) == "Blender" })

        let restored = SubscriptionStore(defaults: freshDefaults())
        let result = try restored.importBackupJSON(exported)
        #expect(result.skipped == 0)
        #expect(restored.channels().map(\.id) == [blender.id, rick.id])
        #expect(restored.channels().map(\.name) == ["Blender", "Rick Astley"])
    }

    @Test func `parse skips other services, handles, bad URLs and duplicate IDs`() throws {
        let data = json("""
        {"app_version":"0.27.0","subscriptions":[
          {"service_id":0,"url":"https://www.youtube.com/channel/\(blender.id)","name":"Blender"},
          {"service_id":1,"url":"https://soundcloud.com/artist","name":"SoundCloud"},
          {"service_id":0,"url":"https://www.youtube.com/@handle","name":"Handle"},
          {"service_id":0,"url":"https://www.youtube.com/channel/\(blender.id)","name":"Duplicate"},
          {"service_id":0,"url":"https://m.youtube.com/channel/\(rick.id)","name":"  Rick Astley  "}
        ]}
        """)
        let result = try SubscriptionBackup.parse(data)
        #expect(result.channels == [
            SubscriptionBackup.ImportedChannel(id: blender.id, name: "Blender"),
            SubscriptionBackup.ImportedChannel(id: rick.id, name: "Rick Astley"),
        ])
        #expect(result.skipped == 3)
    }

    @Test func `parse accepts bare channel IDs and URLs without a scheme`() throws {
        #expect(SubscriptionBackup.channelID(from: blender.id) == blender.id)
        #expect(SubscriptionBackup.channelID(from: "youtube.com/channel/\(rick.id)") == rick.id)
        #expect(SubscriptionBackup.channelID(from: "https://music.youtube.com/channel/\(rick.id)") == rick.id)
        #expect(SubscriptionBackup.channelID(from: "https://example.com/channel/\(rick.id)") == nil)
        #expect(SubscriptionBackup.channelID(from: "https://www.youtube.com/@handle") == nil)
    }

    @Test func `parse rejects malformed JSON and oversized files`() {
        #expect(throws: SubscriptionBackup.Failure.self) {
            try SubscriptionBackup.parse(json("not json"))
        }
        let oversized = Data(repeating: UInt8(ascii: " "), count: SubscriptionBackup.maxBytes + 1)
        #expect(throws: SubscriptionBackup.Failure.tooLarge(bytes: oversized.count)) {
            try SubscriptionBackup.parse(oversized)
        }
    }

    @Test func `import merges without removing existing channels or avatars`() throws {
        let defaults = freshDefaults()
        let store = SubscriptionStore(defaults: defaults)
        let avatar = URL(string: "https://yt3.ggpht.com/a.jpg")
        try store.subscribe(blender, avatar: avatar)
        try store.subscribe(rick, avatar: nil)
        try store.unsubscribe(rick.id)

        let backup = try SubscriptionBackup.encode([
            Subscription(id: blender.id, name: "Blender New Name", avatar: nil),
            Subscription(id: rick.id, name: "Rick Astley", avatar: nil),
        ])
        let result = try store.importBackupJSON(backup)

        #expect(result.skipped == 0)
        let channels = store.channels()
        #expect(channels.map(\.id) == [blender.id, rick.id])
        #expect(channels.first?.name == "Blender New Name")
        #expect(channels.first?.avatar == avatar)
    }

    @Test func `an import adds at most 2000 channels, not counting saved ones`() throws {
        func channels(_ range: Range<Int>) -> [Subscription] {
            range.map { index in
                let digits = String(index)
                return Subscription(id: "UC" + String(repeating: "0", count: 22 - digits.count) + digits, name: "Channel \(index)", avatar: nil)
            }
        }
        let max = SubscriptionBackup.maxSubscriptions
        let store = SubscriptionStore(defaults: freshDefaults())
        #expect(throws: SubscriptionBackup.Failure.tooManySubscriptions(count: max + 1)) {
            try store.importBackupJSON(SubscriptionBackup.encode(channels(0 ..< max + 1)))
        }
        #expect(store.channels().isEmpty)
        try store.importBackupJSON(SubscriptionBackup.encode(channels(0 ..< max)))
        #expect(store.channels().count == max)
        try store.importBackupJSON(SubscriptionBackup.encode(channels(0 ..< max + 5)))
        #expect(store.channels().count == max + 5)
    }
}
