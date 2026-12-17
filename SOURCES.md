# Streaming source audit

Checked on 2026-12-14 from this Mac, IPv4, desktop Chrome UA, following redirects.

| Source | URL tested | Status | X-Frame-Options | Verdict |
|---|---|---|---|---|
| VidSrc | `vsembed.su/embed/movie/550` | 200 | none | keep |
| Vidfast | `vidfast.vc/movie/550` | 200 | none | keep |
| Vidrift | `embed.vidrift.net/embed/movie/550` | 200 | none | keep (default) |
| Vidnest | `vidnest.fun/movie/550` | 200 | none | keep |
| DeVideoSrc | `devideosrc.co/custom/movie/tt0137523` | 200 | none | keep (needs IMDb ID) |
| Frembed | `frembed.uno/embed/movie/550` | 200 → `frembed.rest` | none | keep, domain updated |
| KinoHub | `on.kinohub.vip/movie/361` | 200 | none | keep (movies only, Kinopoisk ID) |
| HiAnime | `hianime.at/` | 200 → `hianime.fm` | none | keep, domain updated |
| Vidlove | `player.vidlove.cc/embed/movie/550` | **000 (DNS)** | – | **removed, dead** |
| Aether | `aether.ist/media/tmdb-movie-550` | **451 Unavailable For Legal Reasons** | SAMEORIGIN | **removed, blocked** |

Notes:

- The top-level embed pages above don't send `X-Frame-Options`, so they load in a plain
  `WKWebView`. Some of them then nest provider iframes that may still refuse framing;
  the Electron app stripped those headers at the session level, which iOS cannot do.
  If a source shows a blank frame, it needs a local header-stripping proxy (future work).
- HiAnime's search/API answered normally to `URLSession`-style requests (curl with a
  desktop UA), so the native resolver has a realistic chance of working. If Cloudflare
  starts challenging non-Chromium TLS, a `WKWebView`-based resolver is the fallback.
- Embed hosts rotate domains frequently; re-check a source whenever it stops loading.
