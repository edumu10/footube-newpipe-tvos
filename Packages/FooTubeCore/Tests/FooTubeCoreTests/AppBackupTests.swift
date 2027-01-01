import FooTubeCore
import Foundation
import Testing

@Suite("Full backup")
@MainActor
struct AppBackupTests {
    let blender = ChannelRef(id: "UCSMOQeBJ2RAnuFungnQOxLg", name: "Blender")
    let rick = ChannelRef(id: "UCuAXFkgsw1L7xaCfnd5JJOw", name: "Rick Astley")
    let noon = Date(timeIntervalSince1970: 1_800_000_000)

    private func freshDefaults() -> UserDefaults {
        let suite = "footube-app-backup-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func backup(_ defaults: UserDefaults, at date: Date? = nil) -> AppBackup {
        let date = date ?? noon
        return AppBackup(SubscriptionStore(defaults: defaults, now: { date }))
    }

    /// `number` makes the ID, e.g. "video000007".
    private func video(_ number: Int) -> VideoSummary {
        VideoSummary(
            id: VideoID("video" + String(format: "%06d", number))!,
            title: "Video \(number)",
            channel: blender,
            duration: "10:00",
            viewCount: nil,
            published: nil,
            thumbnail: URL(string: "https://i.ytimg.com/vi/\(number)/hq.jpg"),
        )
    }

    /// A device with something in every list.
    private func filledDefaults() throws -> UserDefaults {
        let defaults = freshDefaults()
        let date = noon
        let channels = SubscriptionStore(defaults: defaults, now: { date })
        for channel in [blender, rick] {
            try channels.subscribe(channel, avatar: nil)
            try channels.setFavorite(true, for: channel.id)
        }
        FavoriteChannels(defaults: defaults).set(true, for: rick.id)
        FavoriteChannels(defaults: defaults).set(true, for: blender.id)
        try ChannelGroups(defaults: defaults).create("Music", with: rick.id)
        try FavoriteVideos(defaults: defaults).add(video(1))
        try FavoriteVideos(defaults: defaults).add(video(2))
        let later = WatchLaterStore(defaults: defaults, now: { date })
        try later.add(video(3))
        try later.add(video(4))
        PlaybackQueue(defaults: defaults).append(video(5))
        PlaybackQueue(defaults: defaults).append(video(6))
        let history = WatchHistory(defaults: defaults)
        try history.record(video(7).id, position: 100, duration: 600, at: noon, video: video(7))
        try history.record(video(8).id, position: 600, duration: 600, at: noon + 60, video: video(8))
        try ContinueWatching(defaults: defaults).remove(#require(history.entry(for: video(7).id)))
        SkipSettingsStore(defaults: defaults, now: { date }).save(SkipSettings([.intro: .off]))
        ChannelSpeeds(defaults: defaults).set(1.5, for: rick.id)
        defaults.set(false, forKey: DevicePreference.hideWatchedInSubscriptions)
        defaults.set("es", forKey: DevicePreference.subtitleLanguage)
        defaults.set(2, forKey: DevicePreference.minimumDuration)
        return defaults
    }

    @Test func `a backup restores every list and setting on an empty device`() throws {
        let source = try filledDefaults()
        let target = freshDefaults()
        let result = try backup(target).restore(backup(source).export())

        #expect(result.channels.map(\.id) == [blender.id, rick.id])
        #expect(result.videos == 8)
        #expect(result.leftOut == 0)
        #expect(SubscriptionStore(defaults: target).favorites() == [blender.id, rick.id])
        #expect(FavoriteChannels(defaults: target).ordered() == [rick.id, blender.id])
        #expect(ChannelGroups(defaults: target).groups() == ChannelGroups(defaults: source).groups())
        #expect(FavoriteVideos(defaults: target).videos() == [video(2), video(1)])
        #expect(WatchLaterStore(defaults: target).items() == [video(4), video(3)])
        #expect(PlaybackQueue(defaults: target).videos() == [video(5), video(6)])
        #expect(WatchHistory(defaults: target).entries() == WatchHistory(defaults: source).entries())
        #expect(ContinueWatching(defaults: target).removed() == [video(7).id: noon])
        #expect(SkipSettingsStore(defaults: target).load() == SkipSettings([.intro: .off]))
        #expect(ChannelSpeeds(defaults: target).speed(for: rick.id) == 1.5)
        #expect(target.object(forKey: DevicePreference.hideWatchedInSubscriptions) as? Bool == false)
        #expect(target.object(forKey: DevicePreference.hideWatchedInFavorites) == nil)
        #expect(target.string(forKey: DevicePreference.subtitleLanguage) == "es")
        #expect(target.object(forKey: DevicePreference.minimumDuration) as? Int == 2)
    }

    @Test func `restoring keeps what the device already has`() throws {
        let file = try backup(filledDefaults()).export()
        let target = freshDefaults()
        let date = noon + 3600
        let other = ChannelRef(id: "UCBJycsmduvYEL83R_U4JriQ", name: "Other")
        let channels = SubscriptionStore(defaults: target, now: { date })
        try channels.subscribe(other, avatar: nil)
        try channels.setFavorite(true, for: other.id)
        FavoriteChannels(defaults: target).set(true, for: other.id)
        try ChannelGroups(defaults: target).create("music", with: other.id)
        try FavoriteVideos(defaults: target).add(video(9))
        try WatchLaterStore(defaults: target, now: { date }).add(video(10))
        PlaybackQueue(defaults: target).append(video(6))
        try WatchHistory(defaults: target).record(video(8).id, position: 30, duration: 600, at: date)
        ChannelSpeeds(defaults: target).set(2, for: other.id)

        let result = try backup(target, at: date).restore(file)

        #expect(result.videos == 6)
        #expect(Set(channels.channels().map(\.id)) == [blender.id, rick.id, other.id])
        #expect(FavoriteChannels(defaults: target).ordered() == [rick.id, blender.id, other.id])
        #expect(ChannelGroups(defaults: target).groups().map(\.name) == ["music"])
        #expect(ChannelGroups(defaults: target).groups().first?.channels == [other.id, rick.id])
        #expect(FavoriteVideos(defaults: target).videos() == [video(9), video(2), video(1)])
        #expect(WatchLaterStore(defaults: target).items() == [video(10), video(4), video(3)])
        #expect(PlaybackQueue(defaults: target).videos() == [video(6), video(5)])
        let seen = try #require(WatchHistory(defaults: target).entry(for: video(8).id))
        #expect(seen.position == 30)
        #expect(seen.watched)
        #expect(ChannelSpeeds(defaults: target).speed(for: other.id) == 2)

        let again = try backup(target, at: date).restore(file)
        #expect(again.videos == 0)
        #expect(again.leftOut == 0)
    }

    @Test func `removed and cleared videos come back, also after a later sync`() throws {
        let defaults = try filledDefaults()
        let file = try backup(defaults).export()
        let date = noon + 3600
        let later = WatchLaterStore(defaults: defaults, now: { date })
        let history = WatchHistory(defaults: defaults, now: { date })
        later.clear()
        history.clear()
        let server = (later: later.document(), history: history.document())

        #expect(try backup(defaults, at: date + 60).restore(file).videos == 4)

        #expect(later.items() == [video(4), video(3)])
        #expect(history.entries().map(\.videoID) == [video(8).id, video(7).id])
        let laterMerge = merge(later.document(), server.later, lastSyncAt: date + 30, now: date + 90)
        #expect(laterMerge.entries.count { $0.removedAt == nil } == 2)
        let historyMerge = merge(history.document(), server.history, lastSyncAt: date + 30, now: date + 90)
        #expect(historyMerge.entries.map(\.videoID) == [video(8).id, video(7).id])
    }

    @Test func `a full list keeps its videos and counts those left out`() throws {
        let file = try backup(filledDefaults()).export()
        let target = freshDefaults()
        let date = noon - 3600
        let later = (0 ..< WatchLaterStore.capacity - 1).map {
            WatchLaterRecord(video: video(1000 + $0), addedAt: date, changedAt: date)
        }
        try WatchLaterStore(defaults: target).replace(WatchLaterDocument(entries: later))
        let watched = (0 ..< WatchHistory.capacity).map {
            WatchEntry(videoID: video(3000 + $0).id, position: 60, duration: 600, updatedAt: date, watched: false)
        }
        try WatchHistory(defaults: target).replace(HistoryDocument(entries: watched))

        let result = try backup(target).restore(file)

        #expect(result.videos == 5)
        #expect(result.leftOut == 3)
        let items = WatchLaterStore(defaults: target).items()
        #expect(items.count == WatchLaterStore.capacity)
        #expect(items.first == video(4))
        #expect(Set(later.map(\.video)).isSubset(of: items))
        #expect(Set(WatchHistory(defaults: target).entries().map(\.videoID)) == Set(watched.map(\.videoID)))
    }

    @Test func `NewPipe reads the channels of a backup, and its files restore only channels`() throws {
        let source = try filledDefaults()
        let file = try backup(source).export()
        #expect(try SubscriptionBackup.parse(file).channels.map(\.id) == [blender.id, rick.id])

        let target = try filledDefaults()
        let before = try backup(target).export()
        let result = try backup(target).restore(SubscriptionStore(defaults: source).exportBackupJSON())
        #expect(result.channels.count == 2)
        #expect(result.videos == nil)
        #expect(try backup(target).export().count == before.count)
    }

    @Test func `damaged and newer backups change nothing`() throws {
        let file = try String(decoding: backup(filledDefaults()).export(), as: UTF8.self)
        let target = freshDefaults()
        let newer = file.replacingOccurrences(of: "\"format\":1", with: "\"format\":2")
        #expect(throws: SubscriptionBackup.Failure.newerFormat(2)) {
            try backup(target).restore(Data(newer.utf8))
        }
        let damaged = file.replacingOccurrences(of: "\"queue\":[", with: "\"queue\":[{},")
        #expect(throws: SubscriptionBackup.Failure.self) {
            try backup(target).restore(Data(damaged.utf8))
        }
        #expect(SubscriptionStore(defaults: target).channels().isEmpty)
        #expect(FavoriteVideos(defaults: target).videos().isEmpty)
    }

    @Test func `the sync address is not in the backup`() throws {
        let defaults = try filledDefaults()
        defaults.set("https://sync.example.com", forKey: "sync.url.v1")
        let file = try String(decoding: backup(defaults).export(), as: UTF8.self)
        #expect(!file.contains("sync.example.com"))
    }

    private func answer(to method: String, _ path: String, body: Data = Data(), store: SubscriptionStore) throws -> Data {
        let data = Data("\(method) \(path) HTTP/1.1\r\nContent-Length: \(body.count)\r\n\r\n".utf8) + body
        guard case let .request(request) = BackupHTTP.parse(data, token: "token", maxBody: SubscriptionBackup.maxBytes) else {
            throw CocoaError(.coderInvalidValue)
        }
        return BackupHTTP.handle(request, token: "token", store: store)
    }

    @Test func `the transfer server offers the backup and restores it`() throws {
        let source = try SubscriptionStore(defaults: filledDefaults())
        let path = BackupHTTP.backupPath(token: "token")
        let response = try answer(to: "GET", path, store: source)
        let headerEnd = try #require(response.range(of: Data("\r\n\r\n".utf8)))
        let header = String(decoding: response[..<headerEnd.lowerBound], as: UTF8.self)
        #expect(header.contains("attachment; filename=\"footube-20"))

        let target = freshDefaults()
        let body = Data(response[headerEnd.upperBound...])
        let post = try answer(to: "POST", path, body: body, store: SubscriptionStore(defaults: target))
        let answer = String(decoding: post, as: UTF8.self)
        #expect(answer.hasPrefix("HTTP/1.1 200 OK\r\n"))
        #expect(answer.contains("\"videos\":8"))
        #expect(PlaybackQueue(defaults: target).videos() == [video(5), video(6)])
    }
}
