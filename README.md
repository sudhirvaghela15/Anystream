# AnyStream iOS

A SwiftUI app for **macOS 14+** and **iOS 17+**.
It is built for personal sideloading only — not for the App Store.

- Two targets from one shared source tree: `AnyStream-macOS` and `AnyStream-iOS`
- No third-party Swift packages
- TMDB + AniList metadata, `WKWebView` embed sources, native `AVPlayer` HLS playback
- Local-only HLS proxy for HiAnime, with Referer injection and SSRF guards
- TMDB token in the Keychain, watchlist/progress in Application Support

## Requirements

| Tool | Version used |
|---|---|
| Xcode | 27.1 (Swift 6.4 toolchain, Swift 5 language mode) |
| [Tuist](https://tuist.dev) | 4.124.1 |
| Deployment targets | iOS 17.0 / macOS 14.0 |

```sh
brew install tuist
cd anystream
tuist generate --no-open
open AnyStream.xcodeproj
```

The generated `AnyStream.xcodeproj` is intentionally git-ignored; regenerate it with `tuist generate`.

### Command-line builds

```sh
# macOS
xcodebuild -project AnyStream.xcodeproj -scheme AnyStream-macOS \
  -configuration Debug -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO build

# iOS Simulator
xcodebuild -project AnyStream.xcodeproj -scheme AnyStream-iOS \
  -sdk iphonesimulator -configuration Debug \
  CODE_SIGNING_ALLOWED=NO build
```

For a device build, open the project in Xcode, pick your personal team under
**Signing & Capabilities**, and run. A free Apple ID gives you 7-day provisioning;
a paid developer account gives 1 year. No App Store review is involved.

## First run

1. Create a free TMDB account and request an API key.
2. Copy the **API Read Access Token** (the long JWT, not the v3 key) from
   <https://www.themoviedb.org/settings/api>.
3. Paste it into the setup screen. It is validated against `/trending/movie/week`
   and stored in the Keychain.
4. Browse, search, open a title, pick a source, play.

## Streaming architecture

```
TMDB (metadata, posters)  ──┐
AniList (anime seasons)   ──┤
                            ├─> SwiftUI browse/search/detail/library
                            │
Embed sources ──────────────┴─> WKWebView (adblock + popup suppression)
  VidSrc, Vidfast, Vidrift, Vidnest,
  DeVideoSrc, Frembed, KinoHub

HiAnime ──> URLSession scrape + XOR decrypt ──> LocalProxy (127.0.0.1)
                                                └─> AVPlayer (native HLS)
```

### Embed sources

The embed page is loaded in a `WKWebView`; the host's own player resolves and
plays the stream. The app:

- compiles a `WKContentRuleList` for ad/tracker domains
- suppresses `window.open` popups (hidden dummy web view, like the Electron app)
- uses a clean Chromium UA for Vidfast
- tracks `video.currentTime` for top-level players and saves progress

**Known limitation:** iOS/macOS `WKWebView` has no public API to strip
`X-Frame-Options` / CSP from HTTPS responses. The Electron app stripped those at
the session level. Sources whose player sits in a nested iframe may therefore
render blank here. `NEEDS_INTERCEPT` in the original app was
`vidsrc`, `devideosrc`, `frembed`, `kinohub`; expect those to be the most fragile.
The clean fix is a local header-stripping reverse proxy (future work).

### HiAnime path (native)

`Services/HiAnimeResolver.swift` is a direct port of `src/ipc/hianime.js`:

1. `GET /search?keyword=…` → parse film links
2. `GET /api/theme/episode/list/{id}` → episode IDs
3. `GET /api/theme/episode/servers?episodeId=…` → pick `ZokoAnime`
4. base64-decode `data-hash` → embed URL
5. extract `window.__P`, base64 + XOR `"otaku-embed-v1"` → master `.m3u8`

`Services/LocalProxy.swift` then serves the playlist to `AVPlayer` from
`127.0.0.1`, injecting the embed origin as `Referer` and rewriting nested
playlists/segments/keys. It mirrors the Electron hardening:

- listener bound to loopback, non-loopback peers rejected
- random 24-byte per-session token on every route
- `Host` header check (DNS rebinding)
- upstream targets must resolve to public addresses (`NetworkSafety`)
- playlist and body size caps

If HiAnime starts returning a Cloudflare challenge to non-Chromium TLS, the
fallback is a `WKWebView`-based resolver; the error message says so.

## Source list

Verified **2026-12-14** (IPv4, desktop Chrome UA, redirects followed). See
`SOURCES.md`.

| Source | Domain | Notes |
|---|---|---|
| VidSrc | `vsembed.su` | embed |
| Vidfast | `vidfast.vc` | embed, clean UA |
| Vidrift | `embed.vidrift.net` | default for movies/TV |
| Vidnest | `vidnest.fun` | embed, anime route |
| DeVideoSrc | `devideosrc.co` | needs IMDb ID |
| Frembed | `frembed.rest` | French; moved from `.uno` |
| KinoHub | `on.kinohub.vip` | movies only, Kinopoisk ID |
| HiAnime | `hianime.fm` | default anime, native HLS |

Removed from the Electron list:

- **Vidlove** (`player.vidlove.cc`) — DNS no longer resolves
- **Aether** (`aether.ist`) — HTTP 451 + `X-Frame-Options: SAMEORIGIN`

Embed hosts rotate domains frequently; re-check a source when it stops loading.

## Data & privacy

| Data | Where |
|---|---|
| TMDB token | Keychain (`kSecClassGenericPassword`) |
| Preferences | `UserDefaults` |
| Watchlist / progress | `~/Library/Application Support/AnyStream/*.json` (or the iOS app container) |
| Web cookies | `WKWebsiteDataStore.default()` |
| HLS traffic | loopback only; outbound requests go directly to the CDN |

No analytics, no telemetry, no AnyStream server, no accounts. The app does not
host or relay video. Third-party embed hosts, TMDB, AniList and stream CDNs see
your IP and requests, as with any browser.

## Security notes

- Audit of the original Electron code found no malware; this port only translates
  the metadata/scraping logic into Swift and does not execute downloaded code.
- The local proxy is token-gated and SSRF-guarded; it never listens on a LAN
  interface.
- `NSAllowsArbitraryLoads` is enabled because embed players and CDNs are outside
  App Transport Security's defaults. This is a personal-use trade-off; the app is
  not sandboxed for App Store distribution.
- The app is not notarized or distributed. Review any source changes before
  building.

## Not implemented (yet)

- Downloads / offline playback (Electron shells out to `vid-dl` + `ffmpeg`)
- External subtitles from SubDL/Wyzie and subtitle ZIP parsing
- Trailers (Invidious/YouTube)
- AniSkip intro/outro skip markers
- Header-stripping reverse proxy for nested embed iframes
- PiP/pop-out window, Discord RPC, gamepad support, update checker

The Electron app remains the reference for these features.

## Attribution & legal

This product uses the TMDB API but is not endorsed or certified by TMDB.

Metadata and images are provided by TMDB (free for non-commercial use with
attribution) and AniList. Video is served by independent third-party hosts; the
app is an aggregator and hosts no content. AnyStream Native is a derivative of
a GPL-3.0 Electron project and is intended solely for personal use. Only
stream content you have the right to watch. The author does not endorse piracy.
