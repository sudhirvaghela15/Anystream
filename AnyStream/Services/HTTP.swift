import Foundation

enum HTTPError: LocalizedError {
    case invalidResponse
    case status(Int, URL?)
    case tooLarge
    case notPublic(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "The server sent an invalid response."
        case let .status(code, url):
            if let url {
                return "HTTP \(code) from \(url.host ?? url.absoluteString)"
            }
            return "HTTP \(code)"
        case .tooLarge:
            return "The response was too large."
        case let .notPublic(host):
            return "Blocked non-public address: \(host)"
        }
    }
}

/// Small URLSession wrapper used by every metadata/scraping client.
/// Uses an ephemeral session so third-party cookies never leak between hosts.
struct HTTP {
    static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 " +
        "(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

    /// Clean mobile Safari UA for embed pages on iPhone/iPad. Serving them the
    /// desktop UA makes the player render a tiny desktop layout that is hard
    /// to control on a touch screen.
    static let mobileUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 " +
        "(KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1"

    static let maxTextBytes = 5 * 1024 * 1024

    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 45
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = ["Accept-Language": "en-US,en;q=0.9"]
        return URLSession(configuration: config)
    }()

    /// Session with an on-disk cache for TMDB/AniList metadata and images.
    static let cachedSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 45
        config.requestCachePolicy = .useProtocolCachePolicy
        // An absolute path keeps the cache in the app's caches directory.
        // A relative disk path would resolve against the process working
        // directory and litter wherever the app was launched from.
        let cacheDirectory = FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AnyStream/URLCache", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: cacheDirectory.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        config.urlCache = URLCache(
            memoryCapacity: 32 * 1024 * 1024,
            diskCapacity: 256 * 1024 * 1024,
            directory: cacheDirectory
        )
        return URLSession(configuration: config)
    }()

    static func request(
        _ url: URL,
        headers: [String: String] = [:],
        timeout: TimeInterval = 20,
        cached: Bool = false
    ) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
        }

        let urlSession = cached ? cachedSession : session
        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw HTTPError.invalidResponse
        }
        return (data, http)
    }

    /// Fetches a page as UTF-8 text and throws on non-2xx.
    static func text(
        _ url: URL,
        headers: [String: String] = [:],
        timeout: TimeInterval = 20
    ) async throws -> String {
        var headers = headers
        if headers["User-Agent"] == nil {
            headers["User-Agent"] = desktopUserAgent
        }
        let (data, http) = try await request(url, headers: headers, timeout: timeout)
        guard (200 ..< 300).contains(http.statusCode) else {
            throw HTTPError.status(http.statusCode, url)
        }
        guard data.count <= maxTextBytes else { throw HTTPError.tooLarge }
        return String(decoding: data, as: UTF8.self)
    }

    static func json<T: Decodable>(
        _ type: T.Type,
        _ url: URL,
        headers: [String: String] = [:],
        cached: Bool = true
    ) async throws -> T {
        let (data, http) = try await request(url, headers: headers, cached: cached)
        guard (200 ..< 300).contains(http.statusCode) else {
            throw HTTPError.status(http.statusCode, url)
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .useDefaultKeys
        return try decoder.decode(type, from: data)
    }
}
