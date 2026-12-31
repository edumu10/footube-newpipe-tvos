@testable import FooTubeCore
import Foundation
import InnerTubeKit
import Testing

/// Fixtures recorded (trimmed) from the "Playlists" tabs of Marques Brownlee and Blender, and from a series.
@Suite("Channel playlists")
struct ChannelPlaylistsTests {
    private func fixture(_ name: String) throws -> JSON {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try JSON(data: Data(contentsOf: url))
    }

    @Test func `the tab lists series, playlists and podcasts in the channel's order`() throws {
        let page = try ChannelPlaylistsResponse.decodeJSON(json: fixture("channel-playlists")).page
        #expect(page.items.map(\.id) == ["PLBsP89CPrMeNIuvr9j3_EQaMwaNJ6rhuQ", "PLBsP89CPrMeMV1oP42Zn2DrWpnFoSaufA", "PLa1F2ddGya__t5L-fgRpzUZmbjFLTDI1o"])
        #expect(page.items.map(\.title) == ["Retro Tech S2", "Retro Tech", "Blender Conference 2022 Podcasts"])
        #expect(page.items.map(\.videoCount) == ["5 episodios", "6 vídeos", "8 episodios"])
        // A playlist with its own cover has it on another image host, i9.ytimg.com.
        #expect(page.items.map { $0.thumbnail?.host() } == ["i.ytimg.com", "i9.ytimg.com", "i.ytimg.com"])
        #expect(page.items.allSatisfy { $0.thumbnail.map(ArtworkURL.isAllowed) == true })
        #expect(page.next == .next(token: "next"))
    }

    @Test func `the last continuation page has no next one`() throws {
        let page = try ChannelPlaylistsResponse.Continuation.decodeJSON(json: fixture("channel-playlists-continuation")).page
        #expect(page.items.map(\.title) == ["Retro Tech"])
        #expect(page.next == nil)
    }

    @Test func `an answer without playlists is an empty page`() {
        let page = ChannelPlaylistsResponse.decodeJSON(json: JSON(parseJSON: "{}")).page
        #expect(page.items.isEmpty)
        #expect(page.next == nil)
    }

    @Test func `playlist videos keep their order, without members-only videos`() throws {
        let response = try PlaylistVideosResponse.decodeJSON(json: fixture("playlist-videos"))
        #expect(response.videos.map(\.videoId) == ["ifI_fwg55k8", "b2tfSJ7ED6s", "tEmLMCPK8OE"])
        let page = InnerTubeCatalog.page(response.videos, token: response.continuation, visitorData: nil)
        #expect(page.items.map(\.id.rawValue) == ["ifI_fwg55k8", "tEmLMCPK8OE"])
        #expect(page.items.map(\.duration) == ["19:23", "20:12"])
        #expect(page.items.allSatisfy { $0.channel == ChannelRef(id: "UCBJycsmduvYEL83R_U4JriQ", name: "Marques Brownlee") })
        #expect(page.next?.token == "next")
    }

    @Test func `playlist continuation leaves out members-only videos`() throws {
        let response = try PlaylistVideosResponse.Continuation.decodeJSON(json: fixture("playlist-videos-continuation"))
        let page = InnerTubeCatalog.page(response.videos, token: response.continuation, visitorData: nil)
        #expect(page.items.map(\.id.rawValue) == ["tEmLMCPK8OE"])
        #expect(page.next == nil)
    }
}
