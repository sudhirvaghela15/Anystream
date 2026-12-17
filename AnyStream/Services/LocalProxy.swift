import Foundation
import Network
import Security

/// Local HLS proxy for the HiAnime path.
///
/// The CDN requires the embed site's `Referer`, which AVPlayer cannot set.
/// AVPlayer therefore talks to `127.0.0.1` and this proxy forwards every
/// request with the correct headers, rewriting playlists so nested variants,
/// segments and keys also stay on loopback.
///
/// Hardening mirrors the Electron server:
/// - listens on loopback only, rejects non-loopback peers
/// - every route requires a random per-session token
/// - Host header must match (DNS-rebinding guard)
/// - upstream targets must resolve to public addresses (`NetworkSafety`)
final class LocalProxy: @unchecked Sendable {
    enum ProxyError: LocalizedError {
        case listenerFailed(String)
        case invalidTarget
        case upstream(Int)

        var errorDescription: String? {
            switch self {
            case let .listenerFailed(message):
                return "Could not start the local player proxy: \(message)"
            case .invalidTarget:
                return "The stream URL was rejected by the safety checks."
            case let .upstream(status):
                return "The stream host returned HTTP \(status)."
            }
        }
    }

    private let token: String
    private let referer: URL
    private let queue = DispatchQueue(label: "com.local.anystream.proxy")
    private let session: URLSession
    private var listener: NWListener?
    private(set) var port: UInt16 = 0

    init(referer: URL) {
        self.referer = referer
        self.token = Self.randomToken()

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        config.httpMaximumConnectionsPerHost = 16
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
    }

    deinit {
        stop()
    }

    // MARK: - Lifecycle

    func start() async throws {
        if listener != nil { return }

        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)

        let listener: NWListener
        do {
            listener = try NWListener(using: parameters)
        } catch {
            throw ProxyError.listenerFailed(error.localizedDescription)
        }
        self.listener = listener

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let gate = ResumeGate()

            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self, let listener else { return }
                switch state {
                case .ready:
                    self.port = listener.port?.rawValue ?? 0
                    gate.once { continuation.resume() }
                case let .failed(error):
                    gate.once {
                        continuation.resume(throwing: ProxyError.listenerFailed(error.localizedDescription))
                    }
                default:
                    break
                }
            }

            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }

            listener.start(queue: queue)
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        session.invalidateAndCancel()
    }

    // MARK: - Playback URL

    /// Loopback URL AVPlayer can open; it points at the proxied master playlist.
    func playbackURL(for master: URL) -> URL? {
        guard port > 0 else { return nil }
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = Int(port)
        components.path = "/hls/master.m3u8"
        components.queryItems = [
            URLQueryItem(name: "t", value: token),
            URLQueryItem(name: "url", value: master.absoluteString),
        ]
        return components.url
    }

    // MARK: - Connections

    private func accept(_ connection: NWConnection) {
        if case let .hostPort(host, _) = connection.endpoint {
            let peer = "\(host)"
            if peer != "127.0.0.1" && peer != "::1" {
                connection.cancel()
                return
            }
        }

        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }

            var buffer = buffer
            if let data { buffer.append(data) }

            if let headerRange = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let header = String(decoding: buffer[buffer.startIndex ..< headerRange.lowerBound], as: UTF8.self)
                self.handle(header: header, connection: connection)
                return
            }

            if error != nil || isComplete || buffer.count > 32 * 1024 {
                connection.cancel()
                return
            }
            self.receive(on: connection, buffer: buffer)
        }
    }

    private func handle(header: String, connection: NWConnection) {
        let lines = header.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            respond(connection, status: 400, body: Data())
            return
        }

        let parts = requestLine.components(separatedBy: " ")
        guard parts.count >= 2 else {
            respond(connection, status: 400, body: Data())
            return
        }
        let method = parts[0]
        let target = parts[1]

        guard method == "GET" || method == "HEAD" else {
            respond(connection, status: 405, body: Data())
            return
        }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[name] = value
        }

        // DNS-rebinding guard: the Host header must be our loopback listener.
        guard headers["host"] == "127.0.0.1:\(port)" else {
            respond(connection, status: 403, body: Data())
            return
        }

        guard let components = URLComponents(string: "http://127.0.0.1\(target)") else {
            respond(connection, status: 400, body: Data())
            return
        }
        let query = components.queryItems ?? []
        let givenToken = query.first { $0.name == "t" }?.value ?? ""
        guard constantTimeEquals(givenToken, token) else {
            respond(connection, status: 403, body: Data())
            return
        }
        guard let rawTarget = query.first(where: { $0.name == "url" })?.value,
              let targetURL = URL(string: rawTarget) else {
            respond(connection, status: 400, body: Data())
            return
        }

        let headOnly = method == "HEAD"
        let range = headers["range"]

        if components.path.hasSuffix(".m3u8") {
            loadPlaylist(targetURL, range: range, headOnly: headOnly, connection: connection)
        } else if components.path == "/proxy" {
            loadMedia(targetURL, range: range, headOnly: headOnly, connection: connection)
        } else {
            respond(connection, status: 404, body: Data())
        }
    }

    // MARK: - Upstream requests

    private func upstreamRequest(_ target: URL, range: String?) async throws -> (Data, HTTPURLResponse) {
        _ = try await NetworkSafety.validate(target)

        var request = URLRequest(url: target)
        request.timeoutInterval = 30
        request.setValue(HiAnimeResolver.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if let range {
            request.setValue(range, forHTTPHeaderField: "Range")
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ProxyError.invalidTarget
        }
        return (data, http)
    }

    private func loadPlaylist(
        _ target: URL,
        range: String?,
        headOnly: Bool,
        connection: NWConnection
    ) {
        Task {
            do {
                let (data, response) = try await upstreamRequest(target, range: range)
                guard (200 ..< 300).contains(response.statusCode) else {
                    respond(connection, status: response.statusCode, body: Data())
                    return
                }
                let text = String(decoding: data, as: UTF8.self)
                let rewritten = rewritePlaylist(text, base: target)
                respond(
                    connection,
                    status: 200,
                    headers: ["Content-Type": "application/vnd.apple.mpegurl"],
                    body: Data(rewritten.utf8),
                    headOnly: headOnly
                )
            } catch {
                respond(connection, status: 502, body: Data("proxy error".utf8))
            }
        }
    }

    private func loadMedia(
        _ target: URL,
        range: String?,
        headOnly: Bool,
        connection: NWConnection
    ) {
        Task {
            do {
                let (data, response) = try await upstreamRequest(target, range: range)

                var headers: [String: String] = [:]
                for field in [
                    "Content-Type", "Content-Range", "Accept-Ranges", "Last-Modified", "ETag",
                ] {
                    if let value = response.value(forHTTPHeaderField: field) {
                        headers[field] = value
                    }
                }
                if headers["Content-Type"] == nil {
                    headers["Content-Type"] = "application/octet-stream"
                }

                respond(
                    connection,
                    status: response.statusCode,
                    headers: headers,
                    body: data,
                    headOnly: headOnly
                )
            } catch {
                respond(connection, status: 502, body: Data("proxy error".utf8))
            }
        }
    }

    // MARK: - Playlist rewriting

    func rewritePlaylist(_ text: String, base: URL) -> String {
        guard text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("#EXTM3U") else {
            return text
        }

        return text.components(separatedBy: .newlines).map { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { return line }

            if trimmed.hasPrefix("#") {
                return replaceURIAttributes(in: line, base: base)
            }

            guard let absolute = URL(string: trimmed, relativeTo: base)?.absoluteURL else {
                return line
            }
            return proxiedPath(for: absolute)
        }.joined(separator: "\n")
    }

    private func replaceURIAttributes(in line: String, base: URL) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"URI="([^"]+)""#) else {
            return line
        }
        var result = line
        let matches = regex.matches(in: line, range: NSRange(line.startIndex..., in: line))
        for match in matches.reversed() {
            guard let range = Range(match.range(at: 1), in: line) else { continue }
            let raw = String(line[range])
            guard let absolute = URL(string: raw, relativeTo: base)?.absoluteURL else { continue }
            let replacement = "URI=\"\(proxiedPath(for: absolute))\""
            if let fullRange = Range(match.range(at: 0), in: result) {
                result.replaceSubrange(fullRange, with: replacement)
            }
        }
        return result
    }

    /// Playlists keep a `.m3u8` path so AVFoundation recognizes them as HLS.
    private func proxiedPath(for url: URL) -> String {
        let isPlaylist = url.path.lowercased().hasSuffix(".m3u8")
            || url.absoluteString.lowercased().contains(".m3u8")

        var components = URLComponents()
        components.path = isPlaylist ? "/hls/\(UUID().uuidString).m3u8" : "/proxy"
        components.queryItems = [
            URLQueryItem(name: "t", value: token),
            URLQueryItem(name: "url", value: url.absoluteString),
        ]
        return components.string ?? url.absoluteString
    }

    // MARK: - Responses

    private func respond(
        _ connection: NWConnection,
        status: Int,
        headers: [String: String] = [:],
        body: Data,
        headOnly: Bool = false
    ) {
        var responseHeaders = headers
        responseHeaders["Content-Length"] = String(body.count)
        responseHeaders["Cache-Control"] = "no-store"
        responseHeaders["X-Content-Type-Options"] = "nosniff"
        responseHeaders["Connection"] = "close"

        var text = "HTTP/1.1 \(status) \(Self.reason(status))\r\n"
        for (name, value) in responseHeaders {
            text += "\(name): \(value)\r\n"
        }
        text += "\r\n"

        var payload = Data(text.utf8)
        if !headOnly {
            payload.append(body)
        }

        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private static func reason(_ status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 206: return "Partial Content"
        case 400: return "Bad Request"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 502: return "Bad Gateway"
        default: return "Error"
        }
    }

    // MARK: - Helpers

    private func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let left = Array(lhs.utf8)
        let right = Array(rhs.utf8)
        guard left.count == right.count else { return false }
        var difference: UInt8 = 0
        for index in left.indices {
            difference |= left[index] ^ right[index]
        }
        return difference == 0
    }

    private static func randomToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}

/// One-shot gate so the listener's state handler cannot resume a continuation twice.
private final class ResumeGate: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func once(_ body: () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard !done else { return }
        done = true
        body()
    }
}
