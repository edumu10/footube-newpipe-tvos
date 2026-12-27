import Foundation

/// NewPipe-compatible subscription backup format (`subscriptions.json`):
/// `{"app_version": "...", "subscriptions": [{"service_id": 0, "url": "...", "name": "..."}]}`.
/// Only YouTube channels (`service_id` 0) are imported; other services and handles that cannot be
/// resolved to a channel ID offline are counted as skipped.
public enum SubscriptionBackup {
    /// Guards the local HTTP endpoint and the JSON decoder against oversized uploads.
    public static let maxBytes = 2 * 1024 * 1024
    /// Channels one import can add. Channels that are already saved don't count, so a backup of a longer
    /// list saved earlier can still be imported on the same device.
    public static let maxSubscriptions = 2000

    public struct File: Codable, Sendable {
        public var app_version: String?
        public var app_version_int: Int?
        public var subscriptions: [Entry]

        public init(app_version: String? = nil, app_version_int: Int? = nil, subscriptions: [Entry]) {
            self.app_version = app_version
            self.app_version_int = app_version_int
            self.subscriptions = subscriptions
        }
    }

    public struct Entry: Codable, Sendable {
        public var service_id: Int?
        public var url: String
        public var name: String?

        public init(service_id: Int? = 0, url: String, name: String?) {
            self.service_id = service_id
            self.url = url
            self.name = name
        }
    }

    public struct ImportedChannel: Hashable, Sendable {
        public let id: String
        public let name: String

        public init(id: String, name: String) {
            self.id = id
            self.name = name
        }
    }

    public struct ParseResult: Hashable, Sendable {
        /// Deduplicated YouTube channels, in file order.
        public let channels: [ImportedChannel]
        /// Entries ignored because of a non-YouTube service, an unresolvable URL or a duplicate ID.
        public let skipped: Int
    }

    public enum Failure: Error, Hashable, Sendable {
        case tooLarge(bytes: Int)
        case tooManySubscriptions(count: Int)
        case unreadable(detail: String)
        /// An `AppBackup` written by a newer FooTube.
        case newerFormat(Int)

        public var httpStatus: Int {
            switch self {
            case .tooLarge: 413
            case .tooManySubscriptions: 422
            case .unreadable: 400
            case .newerFormat: 409
            }
        }

        public var message: String {
            switch self {
            case let .tooLarge(bytes): "Payload too large (\(bytes) bytes)"
            case let .tooManySubscriptions(count): "Too many new channels (\(count), at most \(maxSubscriptions))"
            case let .unreadable(detail): "Unreadable backup: \(detail)"
            case let .newerFormat(format): "Backup has format \(format), newer than this build"
            }
        }
    }

    /// Writes the channels in a format NewPipe, PipePipe and similar clients can import.
    public static func encode(_ channels: [Subscription]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(file(channels))
    }

    static func file(_ channels: [Subscription]) -> File {
        let entries = channels.map { channel in
            Entry(
                service_id: 0,
                url: "https://www.youtube.com/channel/\(channel.id)",
                name: channel.name,
            )
        }
        return File(app_version: "0.1.0", app_version_int: 1, subscriptions: entries)
    }

    /// Reads a NewPipe-compatible backup. Invalid entries are skipped rather than failing the whole
    /// import, so a backup containing a few handles or SoundCloud channels still restores YouTube.
    /// `saved` are the IDs of the channels that don't count towards `maxSubscriptions`.
    public static func parse(_ data: Data, saved: Set<String> = []) throws -> ParseResult {
        guard data.count <= maxBytes else { throw Failure.tooLarge(bytes: data.count) }
        guard let file = try? JSONDecoder().decode(File.self, from: data) else {
            throw Failure.unreadable(detail: "Expected a NewPipe subscriptions JSON object")
        }

        var channels: [ImportedChannel] = []
        var seen: Set<String> = []
        var skipped = 0
        for entry in file.subscriptions {
            guard entry.service_id == nil || entry.service_id == 0,
                  let id = channelID(from: entry.url),
                  !seen.contains(id) else {
                skipped += 1
                continue
            }
            seen.insert(id)
            let name = entry.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            channels.append(ImportedChannel(id: id, name: name.isEmpty ? id : name))
        }
        let added = channels.count { !saved.contains($0.id) }
        guard added <= maxSubscriptions else { throw Failure.tooManySubscriptions(count: added) }
        return ParseResult(channels: channels, skipped: skipped)
    }

    /// Accepts a bare `UC…` channel ID or a YouTube `/channel/UC…` URL (with or without scheme,
    /// including `www`, `m` and `music` subdomains). Returns nil for handles, user URLs or other hosts.
    public static func channelID(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if isValidChannelID(trimmed) {
            return trimmed
        }
        let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let components = URLComponents(string: withScheme),
              let host = components.host?.lowercased(),
              host == "youtube.com" || host.hasSuffix(".youtube.com") else {
            return nil
        }
        let segments = components.path.split(separator: "/").map(String.init)
        guard let channelIndex = segments.firstIndex(of: "channel"),
              channelIndex + 1 < segments.count else {
            return nil
        }
        let candidate = segments[channelIndex + 1]
        return isValidChannelID(candidate) ? candidate : nil
    }

    private static func isValidChannelID(_ candidate: String) -> Bool {
        guard candidate.utf8.count == 24, candidate.hasPrefix("UC") else { return false }
        return candidate.utf8.dropFirst(2).allSatisfy { byte in
            switch byte {
            case UInt8(ascii: "a") ... UInt8(ascii: "z"),
                 UInt8(ascii: "A") ... UInt8(ascii: "Z"),
                 UInt8(ascii: "0") ... UInt8(ascii: "9"),
                 UInt8(ascii: "-"), UInt8(ascii: "_"):
                true
            default:
                false
            }
        }
    }
}
