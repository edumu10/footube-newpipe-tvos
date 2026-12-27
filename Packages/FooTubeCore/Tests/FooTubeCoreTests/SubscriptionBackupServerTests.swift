import FooTubeCore
import Foundation
import Network
import Testing

@Suite("Local subscription backup transfer")
@MainActor
struct SubscriptionBackupServerTests {
    let token = "testtoken"
    let blender = ChannelRef(id: "UCSMOQeBJ2RAnuFungnQOxLg", name: "Blender")

    private func freshDefaults() -> UserDefaults {
        let suite = "footube-backup-http-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func request(_ method: String, _ path: String, body: Data = Data(), headers: String = "") -> Data {
        Data("\(method) \(path) HTTP/1.1\r\nHost: 192.168.1.2\r\n\(headers)Content-Length: \(body.count)\r\n\r\n".utf8) + body
    }

    @Test func `parse waits for the full body and rejects unknown paths or oversized bodies`() {
        let path = "/\(token)/subscriptions.json"
        let partial = Data("POST \(path) HTTP/1.1\r\nContent-Length: 10\r\n\r\nabc".utf8)
        #expect(BackupHTTP.parse(partial, token: token, maxBody: 100) == .incomplete)

        let complete = request("POST", path, body: Data("abcdefghij".utf8))
        let outcome = BackupHTTP.parse(complete, token: token, maxBody: 100)
        guard case let .request(parsed) = outcome else {
            Issue.record("expected a request")
            return
        }
        #expect(parsed.method == "POST")
        #expect(parsed.body == Data("abcdefghij".utf8))

        #expect(BackupHTTP.parse(request("GET", "/other"), token: token, maxBody: 100) == .error(status: 404, message: "Not Found"))
        #expect(BackupHTTP.parse(partial, token: token, maxBody: 5) == .error(status: 413, message: "Payload Too Large"))
        #expect(BackupHTTP.parse(Data("garbage\r\n\r\n".utf8), token: token, maxBody: 100) == .error(status: 400, message: "Bad Request"))
    }

    @Test func `GET exports NewPipe JSON and POST imports it back`() throws {
        let store = SubscriptionStore(defaults: freshDefaults())
        try store.subscribe(blender, avatar: nil)
        let path = "/\(token)/subscriptions.json"

        let get = BackupHTTP.parse(request("GET", path), token: token, maxBody: SubscriptionBackup.maxBytes)
        guard case let .request(getRequest) = get else { Issue.record("expected a GET request"); return }
        let getResponse = BackupHTTP.handle(getRequest, token: token, store: store)
        #expect(String(decoding: getResponse, as: UTF8.self).hasPrefix("HTTP/1.1 200 OK\r\n"))
        let bodyStart = try #require(getResponse.range(of: Data("\r\n\r\n".utf8))).upperBound
        let body = Data(getResponse[bodyStart...])
        #expect(try SubscriptionBackup.parse(body).channels.map(\.id) == [blender.id])

        let other = SubscriptionStore(defaults: freshDefaults())
        var notified: SubscriptionBackup.ParseResult?
        let post = BackupHTTP.parse(request("POST", path, body: body), token: token, maxBody: SubscriptionBackup.maxBytes)
        guard case let .request(postRequest) = post else { Issue.record("expected a POST request"); return }
        let postResponse = BackupHTTP.handle(postRequest, token: token, store: other, onImport: { notified = $0 })
        #expect(String(decoding: postResponse, as: UTF8.self).hasPrefix("HTTP/1.1 200 OK\r\n"))
        #expect(other.channels().map(\.id) == [blender.id])
        #expect(notified?.channels.count == 1)
        #expect(notified?.skipped == 0)
    }

    @Test func `GET on the page path returns the transfer page and POST there imports`() throws {
        let store = SubscriptionStore(defaults: freshDefaults())
        let path = BackupHTTP.pagePath(token: token)
        let get = BackupHTTP.parse(request("GET", path), token: token, maxBody: SubscriptionBackup.maxBytes)
        guard case let .request(getRequest) = get else { Issue.record("expected a GET request"); return }
        let page = String(decoding: BackupHTTP.handle(getRequest, token: token, store: store), as: UTF8.self)
        #expect(page.hasPrefix("HTTP/1.1 200 OK\r\n"))
        #expect(page.contains("Content-Type: text/html; charset=utf-8\r\n"))
        #expect(page.contains("Content-Security-Policy: default-src 'none'"))
        #expect(page.contains("type=\"file\""))
        #expect(!page.contains(token))

        let body = try SubscriptionBackup.encode([Subscription(id: blender.id, name: "Blender", avatar: nil)])
        let post = BackupHTTP.parse(request("POST", path, body: body), token: token, maxBody: SubscriptionBackup.maxBytes)
        guard case let .request(postRequest) = post else { Issue.record("expected a POST request"); return }
        #expect(String(decoding: BackupHTTP.handle(postRequest, token: token, store: store), as: UTF8.self).hasPrefix("HTTP/1.1 200 OK\r\n"))
        #expect(store.channels().map(\.id) == [blender.id])
    }

    @Test func `only home network addresses are offered, Ethernet and Wi-Fi first`() {
        let addresses = SubscriptionBackupServer.lanAddresses([
            (interface: "lo0", address: "127.0.0.1"),
            (interface: "utun3", address: "100.101.102.103"),
            (interface: "utun4", address: "10.8.0.2"),
            (interface: "bridge0", address: "172.31.0.1"),
            (interface: "en0", address: "169.254.10.20"),
            (interface: "en0", address: "192.168.1.40"),
            (interface: "en1", address: "10.0.0.7"),
            (interface: "en2", address: "172.32.0.1"),
            (interface: "en3", address: "83.45.12.9"),
        ])
        #expect(addresses == ["192.168.1.40", "10.0.0.7", "172.31.0.1"])
    }

    @Test func `the address appears once the listener is ready`() async throws {
        let server = SubscriptionBackupServer(store: SubscriptionStore(defaults: freshDefaults()), token: token)
        try server.start()
        defer { server.stop() }
        for _ in 0 ..< 100 where server.port == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        let port = try #require(server.port)
        let url = try #require(URL(string: "http://localhost:\(port)\(BackupHTTP.pagePath(token: token))"))
        let (data, response) = try await URLSession.shared.data(from: url)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(String(decoding: data, as: UTF8.self).contains("<title>FooTube</title>"))
    }

    @Test func `POST rejects bad JSON with 400 and unknown methods with 405`() {
        let store = SubscriptionStore(defaults: freshDefaults())
        let path = "/\(token)/subscriptions.json"
        let post = BackupHTTP.parse(request("POST", path, body: Data("nope".utf8)), token: token, maxBody: SubscriptionBackup.maxBytes)
        guard case let .request(postRequest) = post else { Issue.record("expected a POST request"); return }
        #expect(String(decoding: BackupHTTP.handle(postRequest, token: token, store: store), as: UTF8.self).hasPrefix("HTTP/1.1 400 Bad Request\r\n"))

        let delete = BackupHTTP.parse(request("DELETE", path), token: token, maxBody: SubscriptionBackup.maxBytes)
        guard case let .request(deleteRequest) = delete else { Issue.record("expected a DELETE request"); return }
        #expect(String(decoding: BackupHTTP.handle(deleteRequest, token: token, store: store), as: UTF8.self).hasPrefix("HTTP/1.1 405 Method Not Allowed\r\n"))
    }

    @Test func `endless headers are rejected`() {
        let endless = Data(("GET / HTTP/1.1\r\nX: " + String(repeating: "a", count: BackupHTTP.maxHeaderBytes)).utf8)
        let error = BackupHTTP.ParseOutcome.error(status: 431, message: "Request Header Fields Too Large")
        #expect(BackupHTTP.parse(endless, token: token, maxBody: 100) == error)
        #expect(BackupHTTP.parse(endless + Data("\r\n\r\n".utf8), token: token, maxBody: 100) == error)
    }

    /// Connects to a started server, sends `data` (then the end of the stream if `isLast`) and returns the
    /// first bytes of the answer, nil if the server closes without one.
    private func exchange(_ data: Data, isLast: Bool, with server: SubscriptionBackupServer) async throws -> Data? {
        for _ in 0 ..< 100 where server.port == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        let port = try #require(server.port.flatMap(NWEndpoint.Port.init(rawValue:)))
        let connection = NWConnection(host: "localhost", port: port, using: .tcp)
        connection.start(queue: .global())
        defer { connection.cancel() }
        connection.send(content: data, contentContext: isLast ? .finalMessage : .defaultMessage, isComplete: isLast, completion: .contentProcessed { _ in })
        return await withCheckedContinuation { continuation in
            connection.receive(minimumIncompleteLength: 12, maximumLength: 1024) { content, _, _, _ in
                continuation.resume(returning: content)
            }
        }
    }

    @Test(.timeLimit(.minutes(1))) func `an idle connection is closed`() async throws {
        let server = SubscriptionBackupServer(store: SubscriptionStore(defaults: freshDefaults()), token: token, idleTimeout: .milliseconds(300))
        try server.start()
        defer { server.stop() }
        let answer = try await exchange(Data("POST /\(token)/ HTTP/1.1\r\n".utf8), isLast: false, with: server)
        #expect(answer == nil)
    }

    @Test(.timeLimit(.minutes(1))) func `a request that ends with the stream is answered`() async throws {
        let store = SubscriptionStore(defaults: freshDefaults())
        let server = SubscriptionBackupServer(store: store, token: token)
        try server.start()
        defer { server.stop() }
        let body = try SubscriptionBackup.encode([Subscription(id: blender.id, name: "Blender", avatar: nil)])
        let answer = try await exchange(request("POST", "/\(token)/", body: body), isLast: true, with: server)
        #expect(answer?.starts(with: Data("HTTP/1.1 200".utf8)) == true)
        #expect(store.channels().map(\.id) == [blender.id])
    }
}
