import Foundation

struct HiAnimeShow: Identifiable, Hashable {
    let id: String
    let title: String
    let japaneseTitle: String?
}

struct HiAnimeEpisode: Identifiable, Hashable {
    let id: String
    let number: Int
}

/// Native port of the scraping half of `src/ipc/hianime.js`:
///
/// 1. `GET /search?keyword=…`                       → parse `<h3 class="film-name">`
/// 2. `GET /api/theme/episode/list/{numericId}`      → episode list
/// 3. `GET /api/theme/episode/servers?episodeId=…`   → find the ZokoAnime server
/// 4. `data-hash` is base64(embed URL); the embed page ships `window.__P="<blob>"`
/// 5. blob = base64(json XOR "otaku-embed-v1")       → master.m3u8 + subtitles
///
/// Playback then goes through `LocalProxy`, so the CDN sees the right Referer.
struct HiAnimeResolver {
    enum ResolverError: LocalizedError {
        case blockedByCloudflare
        case invalidShowID
        case noResults(String)
        case noEpisodes(String)
        case noServer(String)
        case invalidEmbedURL
        case embedConfigMissing
        case noStreamURL
        case invalidURL(String)

        var errorDescription: String? {
            switch self {
            case .blockedByCloudflare:
                return "HiAnime returned a Cloudflare challenge. Try again later or use another source."
            case .invalidShowID:
                return "HiAnime show id is invalid."
            case let .noResults(query):
                return "No HiAnime results for “\(query)”."
            case let .noEpisodes(show):
                return "No HiAnime episodes found for \(show)."
            case let .noServer(mode):
                return "HiAnime has no ZokoAnime \(mode) server for this episode."
            case .invalidEmbedURL:
                return "HiAnime returned an invalid embed URL."
            case .embedConfigMissing:
                return "HiAnime's embed config could not be decoded."
            case .noStreamURL:
                return "No HLS stream URL in HiAnime's embed config."
            case let .invalidURL(value):
                return "Invalid URL: \(value)"
            }
        }
    }

    static let baseURL = URL(string: "https://hianime.fm")!
    static let serverName = "ZokoAnime"

    /// Same desktop UA the Electron app uses for scraping.
    static let desktopUserAgent =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
        "(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

    private static let obfuscationKey = Array("otaku-embed-v1".utf8)

    // MARK: - Search

    func search(_ query: String) async throws -> [HiAnimeShow] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var components = URLComponents(url: Self.baseURL.appendingPathComponent("search"), resolvingAgainstBaseURL: false)!
        // Electron encodes spaces as "+", which HiAnime's search expects.
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        components.percentEncodedQuery = "keyword=\(encoded)"

        guard let url = components.url else {
            throw ResolverError.invalidURL(trimmed)
        }
        let html = try await fetchText(url, referer: nil)

        // The top-10 sidebar repeats result markup; cut it off.
        let main = html.components(separatedBy: "id=\"main-sidebar\"").first ?? html

        var shows: [HiAnimeShow] = []
        let pattern = #"<h3 class="film-name">([\s\S]*?)<\/h3>"#
        for match in Self.regexMatches(pattern, in: main) {
            guard let block = Self.group(match, 1, in: main),
                  let anchor = Self.firstGroup(#"<a\s+([^>]*)>"#, in: block),
                  let href = Self.attr("href", in: anchor),
                  let title = Self.attr("title", in: anchor) else { continue }

            let path = href.components(separatedBy: "?").first ?? href
            guard let slug = path.components(separatedBy: "/").filter({ !$0.isEmpty }).last,
                  !slug.isEmpty else { continue }

            shows.append(
                HiAnimeShow(
                    id: slug,
                    title: Self.decodeEntities(title),
                    japaneseTitle: Self.attr("data-jname", in: anchor).map(Self.decodeEntities)
                )
            )
        }

        guard !shows.isEmpty else { throw ResolverError.noResults(trimmed) }
        return shows
    }

    // MARK: - Episodes

    func episodes(showID: String) async throws -> [HiAnimeEpisode] {
        guard let numericID = showID.components(separatedBy: "-").last,
              numericID.allSatisfy(\.isNumber) else {
            throw ResolverError.invalidShowID
        }

        let url = Self.baseURL.appendingPathComponent("api/theme/episode/list/\(numericID)")
        let body = try await fetchText(url, referer: Self.baseURL)
        let html = Self.unwrapAPIHTML(body)

        var episodes: [HiAnimeEpisode] = []
        for chunk in html.components(separatedBy: "ep-item").dropFirst() {
            guard let numberText = Self.attr("data-number", in: chunk),
                  let number = Int(numberText),
                  let episodeID = Self.attr("data-id", in: chunk),
                  episodeID.allSatisfy(\.isNumber),
                  chunk.contains("/watch/\(showID)?ep=") else { continue }
            episodes.append(HiAnimeEpisode(id: episodeID, number: number))
        }

        guard !episodes.isEmpty else { throw ResolverError.noEpisodes(showID) }
        return episodes.sorted { $0.number < $1.number }
    }

    // MARK: - Stream resolution

    func stream(
        episodeID: String,
        mode: String,
        matchedShow: String?
    ) async throws -> ResolvedHiAnimeStream {
        let serversURL = Self.baseURL
            .appendingPathComponent("api/theme/episode/servers")
            .appending(queryItems: [URLQueryItem(name: "episodeId", value: episodeID)])
        let serversBody = try await fetchText(serversURL, referer: Self.baseURL)
        let serversHTML = Self.unwrapAPIHTML(serversBody)

        var hash: String?
        for chunk in serversHTML.components(separatedBy: "server-item").dropFirst() {
            if Self.attr("data-type", in: chunk) == mode,
               Self.attr("data-server-name", in: chunk) == Self.serverName {
                hash = Self.attr("data-hash", in: chunk)
                if hash != nil { break }
            }
        }

        guard let hash,
              let embedData = Data(base64Encoded: hash),
              let embedString = String(data: embedData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              let embedURL = URL(string: embedString),
              embedURL.scheme == "https" || embedURL.scheme == "http" else {
            throw ResolverError.noServer(mode)
        }

        // The stream CDN wants the embed site's origin as Referer.
        guard let scheme = embedURL.scheme, let host = embedURL.host,
              let referer = URL(string: "\(scheme)://\(host)/") else {
            throw ResolverError.invalidEmbedURL
        }

        let embedHTML = try await fetchText(embedURL, referer: nil)
        guard let blob = Self.firstGroup(#"window\.__P="([^"]*)""#, in: embedHTML) else {
            throw ResolverError.embedConfigMissing
        }

        let jsonText = Self.deobfuscate(blob)
        let extracted = Self.extractStreams(from: jsonText)

        guard let master = extracted.master, let masterURL = URL(string: master) else {
            throw ResolverError.noStreamURL
        }

        return ResolvedHiAnimeStream(
            masterURL: masterURL,
            referer: referer,
            subtitleURL: extracted.subtitle.flatMap(URL.init(string:)),
            matchedShow: matchedShow
        )
    }

    /// Convenience: search, pick the closest title, and resolve the requested
    /// episode in one call. Used by the player when only a title is known.
    func resolve(
        title: String,
        episode: Int,
        dub: Bool,
        progress: ((String) -> Void)? = nil
    ) async throws -> ResolvedHiAnimeStream {
        progress?("Searching HiAnime…")
        let shows = try await search(title)
        let show = Self.bestMatch(title: title, from: shows)

        progress?("Loading episode list…")
        let episodes = try await episodes(showID: show.id)
        guard let match = episodes.first(where: { $0.number == max(episode, 1) })
                ?? episodes.first(where: { $0.number == episode }) else {
            throw ResolverError.noEpisodes(show.title)
        }

        let mode = dub ? "dub" : "sub"
        progress?("Resolving \(mode) stream…")
        return try await stream(episodeID: match.id, mode: mode, matchedShow: show.title)
    }

    // MARK: - HTTP

    private func fetchText(_ url: URL, referer: URL?) async throws -> String {
        _ = try await NetworkSafety.validate(url)

        var headers: [String: String] = [
            "User-Agent": Self.desktopUserAgent,
            "Accept": "text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8",
        ]
        if let referer {
            headers["Referer"] = referer.absoluteString
        }

        let body = try await HTTP.text(url, headers: headers, timeout: 20)
        if body.contains("<title>Just a moment") || body.contains("cf-browser-verification") {
            throw ResolverError.blockedByCloudflare
        }
        return body
    }

    // MARK: - De-obfuscation

    /// base64(json XOR "otaku-embed-v1"), key repeated cyclically.
    static func deobfuscate(_ blob: String) -> String {
        guard let data = Data(base64Encoded: blob) else { return "" }
        var output = [UInt8](repeating: 0, count: data.count)
        let key = obfuscationKey
        for (index, byte) in data.enumerated() {
            output[index] = byte ^ key[index % key.count]
        }
        return String(decoding: output, as: UTF8.self)
    }

    static func extractStreams(from jsonText: String) -> (master: String?, subtitle: String?) {
        if let data = jsonText.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) {
            var master: String?
            var subtitle: String?

            func walk(_ value: Any) {
                guard master == nil else { return }
                if let string = value as? String {
                    if string.contains(".m3u8") { master = string }
                    return
                }
                if let array = value as? [Any] {
                    array.forEach(walk)
                    return
                }
                if let dictionary = value as? [String: Any] {
                    if let src = dictionary["src"] as? String, src.contains(".m3u8") {
                        master = src
                        return
                    }
                    dictionary.values.forEach(walk)
                }
            }
            walk(object)

            if let subtitles = object as? [String: Any],
               let tracks = subtitles["subtitles"] as? [[String: Any]] {
                let preferred = tracks.first { ($0["default"] as? Bool) == true } ?? tracks.first
                subtitle = preferred?["src"] as? String
            }

            if master != nil {
                return (
                    master?.replacingOccurrences(of: "\\/", with: "/"),
                    subtitle?.replacingOccurrences(of: "\\/", with: "/")
                )
            }
        }

        // Regex fallback (same idea as ani-cli when JSON parsing fails).
        let master = firstGroup(#""src":"([^"]*\.m3u8[^"]*)""#, in: jsonText)
        let subtitle = firstGroup(#""src":"([^"]*)"[^}]*"default":true"#, in: jsonText)
            ?? firstGroup(#""default":true[^}]*"src":"([^"]*)""#, in: jsonText)
        return (
            master?.replacingOccurrences(of: "\\/", with: "/"),
            subtitle?.replacingOccurrences(of: "\\/", with: "/")
        )
    }

    // MARK: - Parsing helpers

    /// The theme API wraps HTML in JSON with escaped quotes/slashes.
    static func unwrapAPIHTML(_ body: String) -> String {
        guard let data = body.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            return body
        }

        var parts: [String] = []
        func walk(_ value: Any) {
            if let string = value as? String {
                parts.append(string)
            } else if let array = value as? [Any] {
                array.forEach(walk)
            } else if let dictionary = value as? [String: Any] {
                dictionary.values.forEach(walk)
            }
        }
        walk(object)

        guard !parts.isEmpty else { return body }
        return parts
            .joined(separator: "\n")
            .replacingOccurrences(of: #"\""#, with: #"""#)
            .replacingOccurrences(of: #"\/"#, with: "/")
            .replacingOccurrences(of: #"\"#, with: "")
    }

    static func bestMatch(title: String, from shows: [HiAnimeShow]) -> HiAnimeShow {
        let wanted = normalize(title)
        if let exact = shows.first(where: { normalize($0.title) == wanted }) {
            return exact
        }
        if let contains = shows.first(where: {
            let candidate = normalize($0.title)
            return candidate.contains(wanted) || wanted.contains(candidate)
        }) {
            return contains
        }
        return shows[0]
    }

    static func normalize(_ value: String) -> String {
        value.lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    static func decodeEntities(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&#0?39;", with: "'", options: .regularExpression)
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    static func attr(_ name: String, in tag: String) -> String? {
        firstGroup("\(NSRegularExpression.escapedPattern(for: name))=\"([^\"]*)\"", in: tag)
    }

    static func regexMatches(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            return []
        }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    static func firstGroup(_ pattern: String, in text: String) -> String? {
        guard let match = regexMatches(pattern, in: text).first else { return nil }
        return group(match, 1, in: text)
    }

    static func group(_ match: NSTextCheckingResult, _ index: Int, in text: String) -> String? {
        guard match.numberOfRanges > index,
              let range = Range(match.range(at: index), in: text) else {
            return nil
        }
        return String(text[range])
    }
}

private extension URL {
    func appending(queryItems: [URLQueryItem]) -> URL {
        guard var components = URLComponents(url: self, resolvingAgainstBaseURL: false) else {
            return self
        }
        components.queryItems = (components.queryItems ?? []) + queryItems
        return components.url ?? self
    }
}
