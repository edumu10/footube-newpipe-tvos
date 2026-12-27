import Foundation
import Network
import Observation
import os
#if canImport(Darwin)
import Darwin
#endif

/// Minimal HTTP/1.1 exchange for transferring backups (`AppBackup`, `subscriptions.json`) with a phone or
/// computer on the same Wi-Fi. Used on Apple TV because tvOS has no document picker or file sharing UI.
///
/// The URL carries a random 128-bit token and the listener exists only while the transfer page is
/// open (and stops after 10 minutes). It binds to an ephemeral port on all local interfaces and
/// never touches the internet. Incoming TCP listening does not require local network permission.
public enum BackupHTTP {
    public struct Request: Equatable, Sendable {
        public let method: String
        public let path: String
        public let headers: [String: String]
        public let body: Data
    }

    public enum ParseOutcome: Equatable, Sendable {
        case incomplete
        case request(Request)
        case error(status: Int, message: String)
    }

    /// The page for people (`BackupPage`); the files are next to it.
    public static func pagePath(token: String) -> String {
        "/\(token)/"
    }

    public static func filePath(token: String) -> String {
        "/\(token)/subscriptions.json"
    }

    /// The full backup, see `AppBackup`.
    public static func backupPath(token: String) -> String {
        "/\(token)/backup.json"
    }

    private static func isKnown(_ path: String, token: String) -> Bool {
        [pagePath(token: token), filePath(token: token), backupPath(token: token)].contains(path)
    }

    /// Bytes of request line and headers accepted; browsers send well under 4 KB.
    public static let maxHeaderBytes = 16 * 1024

    /// Parses one request from an accumulating connection buffer. Returns `.incomplete` until both
    /// the headers and the `Content-Length` bytes have arrived, so callers can keep receiving.
    public static func parse(_ buffer: Data, token: String, maxBody: Int) -> ParseOutcome {
        let tooLarge = ParseOutcome.error(status: 431, message: "Request Header Fields Too Large")
        guard let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)) else {
            return buffer.count > maxHeaderBytes ? tooLarge : .incomplete
        }
        guard headerEnd.lowerBound - buffer.startIndex <= maxHeaderBytes else { return tooLarge }
        let headerText = String(decoding: buffer[..<headerEnd.lowerBound], as: UTF8.self)
        let lines = headerText.split(separator: "\r\n", omittingEmptySubsequences: false)
        guard let requestLine = lines.first else {
            return .error(status: 400, message: "Bad Request")
        }
        let parts = requestLine.split(separator: " ")
        guard parts.count == 3, String(parts[2]).hasPrefix("HTTP/") else {
            return .error(status: 400, message: "Bad Request")
        }
        let method = String(parts[0])
        let path = String(parts[1])
        let headers = parseHeaders(lines.dropFirst())

        guard isKnown(path, token: token) else {
            return .error(status: 404, message: "Not Found")
        }
        let lengthHeader = headers["content-length"]
        let contentLength: Int
        if let lengthHeader {
            guard let parsed = Int(lengthHeader), parsed >= 0 else {
                return .error(status: 400, message: "Bad Request")
            }
            contentLength = parsed
        } else {
            contentLength = 0
        }
        guard contentLength <= maxBody else {
            return .error(status: 413, message: "Payload Too Large")
        }
        let bodyStart = headerEnd.upperBound
        guard buffer.count - bodyStart >= contentLength else { return .incomplete }
        return .request(Request(method: method, path: path, headers: headers, body: Data(buffer[bodyStart ..< bodyStart + contentLength])))
    }

    /// Parses the header lines after the request line, lowercasing field names.
    public static func parseHeaders(_ lines: some Sequence<Substring>) -> [String: String] {
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[String(line[..<colon]).lowercased()] = String(line[line.index(after: colon)...])
                .trimmingCharacters(in: .whitespaces)
        }
        return headers
    }

    /// Produces the full HTTP response for a parsed request. GET returns the transfer page or, on the
    /// files' paths, the full backup or just the subscriptions; POST (on any) restores either file. The
    /// backup covers `store` and the lists and settings next to it. Every other method gets 405.
    @MainActor
    public static func handle(
        _ request: Request,
        token: String,
        store: SubscriptionStore,
        onImport: (@MainActor (AppBackup.Result) -> Void)? = nil,
    ) -> Data {
        guard isKnown(request.path, token: token) else {
            return response(status: 404, body: Data("Not Found".utf8))
        }
        switch request.method {
        case "GET" where request.path == pagePath(token: token):
            return response(
                status: 200,
                body: Data(BackupPage.html.utf8),
                contentType: "text/html; charset=utf-8",
                extraHeaders: ["Content-Security-Policy": BackupPage.securityPolicy, "Referrer-Policy": "no-referrer"],
            )
        case "GET":
            do {
                let isFull = request.path == backupPath(token: token)
                let data = try isFull ? AppBackup(store).export() : store.exportBackupJSON()
                let name = isFull ? "footube-\(Date.now.formatted(.iso8601.year().month().day())).json" : "subscriptions.json"
                return response(
                    status: 200,
                    body: data,
                    contentType: "application/json; charset=utf-8",
                    extraHeaders: ["Content-Disposition": "attachment; filename=\"\(name)\""],
                )
            } catch {
                log.error("export failed: \(error.localizedDescription, privacy: .public)")
                return response(status: 500, body: Data("Export failed".utf8))
            }
        case "POST":
            do {
                let result = try AppBackup(store).restore(request.body)
                let summary = BackupSummary(
                    imported: result.channels.count,
                    skipped: result.skipped,
                    videos: result.videos,
                    leftOut: result.leftOut,
                )
                let body = (try? JSONEncoder().encode(summary)) ?? Data("{}".utf8)
                onImport?(result)
                log.info("imported \(result.channels.count, privacy: .public) channels, skipped \(result.skipped, privacy: .public)")
                return response(status: 200, body: body, contentType: "application/json; charset=utf-8")
            } catch let failure as SubscriptionBackup.Failure {
                return response(status: failure.httpStatus, body: Data(failure.message.utf8))
            } catch {
                log.error("import failed: \(error.localizedDescription, privacy: .public)")
                return response(status: 400, body: Data("Import failed".utf8))
            }
        default:
            return response(status: 405, body: Data("Method Not Allowed".utf8))
        }
    }

    public static func response(
        status: Int,
        body: Data,
        contentType: String = "text/plain; charset=utf-8",
        extraHeaders: [String: String] = [:],
    ) -> Data {
        var header = "HTTP/1.1 \(status) \(reasonPhrase(status))\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Cache-Control: no-store\r\n"
        header += "Connection: close\r\n"
        for key in extraHeaders.keys.sorted() {
            header += "\(key): \(extraHeaders[key] ?? "")\r\n"
        }
        header += "\r\n"
        return Data(header.utf8) + body
    }

    private static let log = Logger(subsystem: AppInfo.logSubsystem, category: "backup")

    private struct BackupSummary: Encodable {
        let imported: Int
        let skipped: Int
        /// Absent for a file with only subscriptions.
        let videos: Int?
        let leftOut: Int
    }

    private static func reasonPhrase(_ status: Int) -> String {
        switch status {
        case 200: "OK"
        case 400: "Bad Request"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 409: "Conflict"
        case 413: "Payload Too Large"
        case 422: "Unprocessable Content"
        case 431: "Request Header Fields Too Large"
        default: "Internal Server Error"
        }
    }
}

/// A short-lived local HTTP listener that serves and accepts backups. Observable, because
/// `port` (and so `urls`) is only known once the listener is ready, after `start()` returned.
@MainActor
@Observable
public final class SubscriptionBackupServer {
    private let store: SubscriptionStore
    private let token: String
    private let idleTimeout: Duration
    private let logger = Logger(subsystem: AppInfo.logSubsystem, category: "backup")
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var handlers: [ObjectIdentifier: ConnectionHandler] = [:]

    /// Called on the main actor after a successful POST import, so the app can refresh its UI and
    /// schedule a sync round.
    @ObservationIgnored public var onImport: (@MainActor (AppBackup.Result) -> Void)?

    public private(set) var port: UInt16?

    /// A connection that sends nothing for `idleTimeout` is closed.
    public init(
        store: SubscriptionStore,
        token: String = UUID().uuidString.replacingOccurrences(of: "-", with: ""),
        idleTimeout: Duration = .seconds(15),
    ) {
        self.store = store
        self.token = token
        self.idleTimeout = idleTimeout
    }

    public var isRunning: Bool { listener != nil }

    /// URLs on the home network that open the transfer page, Ethernet or Wi-Fi first.
    public var urls: [URL] {
        guard let port else { return [] }
        return Self.localIPv4Addresses().compactMap { address in
            URL(string: "http://\(address):\(port)\(BackupHTTP.pagePath(token: token))")
        }
    }

    public func start() throws {
        guard listener == nil else { return }
        let listener = try NWListener(using: .tcp)
        listener.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in self?.stateChanged(state) }
        }
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in self?.accept(connection) }
        }
        listener.start(queue: DispatchQueue.global(qos: .userInitiated))
        self.listener = listener
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        port = nil
        for handler in handlers.values {
            handler.cancel()
        }
        handlers.removeAll()
    }

    /// The addresses another device at home can reach: private IPv4 ranges only, so neither public nor
    /// link-local ones, nor those of a VPN (`utun…` interfaces, 100.64.0.0/10). `en…` interfaces
    /// (Ethernet, Wi-Fi) come first.
    public static func lanAddresses(_ candidates: [(interface: String, address: String)]) -> [String] {
        let tunnels = ["utun", "ipsec", "ppp", "tun", "tap"]
        let local = candidates.filter { candidate in
            isPrivateIPv4(candidate.address) && !tunnels.contains { candidate.interface.hasPrefix($0) }
        }
        let isEthernet = { (candidate: (interface: String, address: String)) in candidate.interface.hasPrefix("en") }
        return (local.filter(isEthernet) + local.filter { !isEthernet($0) }).map { $0.address }
    }

    private static func isPrivateIPv4(_ address: String) -> Bool {
        let parts = address.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4 else { return false }
        return switch (parts[0], parts[1]) {
        case (10, _), (172, 16 ... 31), (192, 168): true
        default: false
        }
    }

    /// The device's IPv4 addresses on the home network, for the transfer URL.
    public static func localIPv4Addresses() -> [String] {
        var addresses: [(interface: String, address: String)] = []
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0 else { return [] }
        defer { freeifaddrs(interfaces) }
        var cursor = interfaces
        while let current = cursor {
            defer { cursor = current.pointee.ifa_next }
            guard let address = current.pointee.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET) else { continue }
            var socketAddress = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in.self).pointee
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &socketAddress.sin_addr, &buffer, socklen_t(buffer.count)) != nil else { continue }
            let ip = String(decoding: buffer.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
            addresses.append((interface: String(cString: current.pointee.ifa_name), address: ip))
        }
        return lanAddresses(addresses)
    }

    private func stateChanged(_ state: NWListener.State) {
        switch state {
        case .ready:
            port = listener?.port?.rawValue
        case let .failed(error):
            logger.error("listener failed: \(error.localizedDescription, privacy: .public)")
            stop()
        case .cancelled:
            stop()
        default:
            break
        }
    }

    private func accept(_ connection: NWConnection) {
        let handler = ConnectionHandler(connection: connection, token: token, store: store, idleTimeout: idleTimeout)
        handler.onFinished = { [weak self] finished in
            self?.handlers[ObjectIdentifier(finished)] = nil
        }
        handler.onImport = onImport
        handlers[ObjectIdentifier(handler)] = handler
        handler.start()
    }
}

@MainActor
private final class ConnectionHandler {
    private let connection: NWConnection
    private let token: String
    private let store: SubscriptionStore
    private var buffer = Data()
    private var sentExpectContinue = false
    private let idleTimeout: Duration
    private var idleTask: Task<Void, Never>?
    var onFinished: (@MainActor (ConnectionHandler) -> Void)?
    var onImport: (@MainActor (AppBackup.Result) -> Void)?

    init(connection: NWConnection, token: String, store: SubscriptionStore, idleTimeout: Duration) {
        self.idleTimeout = idleTimeout
        self.connection = connection
        self.token = token
        self.store = store
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                if case .failed = state {
                    self?.finish()
                }
            }
        }
        connection.start(queue: DispatchQueue.global(qos: .userInitiated))
        restartIdleTimer()
        receive()
    }

    /// Runs again from every block received, and from the response: a client that doesn't read it is
    /// idle too.
    private func restartIdleTimer() {
        idleTask?.cancel()
        idleTask = Task { [weak self, idleTimeout] in
            try? await Task.sleep(for: idleTimeout)
            guard !Task.isCancelled else { return }
            self?.finish()
        }
    }

    func cancel() {
        idleTask?.cancel()
        connection.cancel()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] content, _, isComplete, error in
            Task { @MainActor in
                guard let self else { return }
                if let content {
                    self.buffer.append(content)
                    self.restartIdleTimer()
                    // Before looking at `isComplete`: the last block can arrive together with the end.
                    if self.process() {
                        return
                    }
                }
                if error != nil || isComplete {
                    self.finish()
                } else {
                    self.receive()
                }
            }
        }
    }

    /// Returns true once a response is on its way; `send` then closes the connection.
    private func process() -> Bool {
        switch BackupHTTP.parse(buffer, token: token, maxBody: SubscriptionBackup.maxBytes) {
        case .incomplete:
            if let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let headerText = String(decoding: buffer[..<headerEnd.lowerBound], as: UTF8.self)
                let headers = BackupHTTP.parseHeaders(headerText.split(separator: "\r\n").dropFirst())
                if headers["expect"]?.lowercased() == "100-continue", !sentExpectContinue {
                    sentExpectContinue = true
                    connection.send(content: Data("HTTP/1.1 100 Continue\r\n\r\n".utf8), completion: .contentProcessed { _ in })
                }
            }
            return false
        case let .error(status, message):
            send(BackupHTTP.response(status: status, body: Data(message.utf8)))
            return true
        case let .request(request):
            send(BackupHTTP.handle(request, token: token, store: store, onImport: onImport))
            return true
        }
    }

    private func send(_ response: Data) {
        connection.send(content: response, completion: .contentProcessed { [weak self] _ in
            Task { @MainActor in self?.finish() }
        })
    }

    private func finish() {
        idleTask?.cancel()
        connection.cancel()
        onFinished?(self)
    }
}
