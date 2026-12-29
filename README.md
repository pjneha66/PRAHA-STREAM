# PRAHA STREAM

A local-first **Android, Android TV, and Web/PWA** streaming interface for Stremio addons and Nuvio plugins. PRAHA combines catalogs, streams, and subtitles in one cohesive app — you bring your own sources.

**No media is bundled in this repository.** Every title, poster, trailer, cast list, rating, and backdrop is fetched live from TMDB with your own API key, and every stream comes from the addons/repositories you install.

Current version: **2.11.59** · Android phone release: [v2.11.59](https://github.com/pjneha66/PRAHA-STREAM/releases/tag/android-phone-v2.11.59)

> **Flutter rewrite (v5.1.0, Aurora UI) is the full port of the app, as a preview.** [`praha_flutter/`](praha_flutter/README.md) is a fresh Flutter codebase that covers TMDB Home/Discover/Details, Stremio addon sources, the player (Media3/ExoPlayer and the native mpv engine), Library, Extensions, Settings, a built-in TMDB key, and the **More** hub: **Anime** (AniList + addon streams), **Music** (Audius queue player), **Audiobooks** (LibriVox chapters), **Radio** (SomaFM + Radio Browser), **Manga** (MangaDex + the 308-site VyseTV roster with ported engines), **Comics** (Comick multi-source search & reader), **Novels** (LNReader plugins in a QuickJS sandbox), **Books** (Project Gutenberg reader), **Shorts** (addon catalogs), **Release Calendar** (SIMKL anime + TMDB), **Collections** (curated franchises/universes + TMDB collections), **Telegram** (public channel videos), **Downloads** (multi-connection offline engine), **Dub Studio** (text-to-speech subtitle dubbing), **Nuvio scrapers**, **CloudStream** (.cs3 extensions through the native host), **Hikari** (.hiki packages), **Profiles & PIN**, a native **TorrServer** process for torrent sources, **Flow** (YouTube & Music with direct/mirror fallback), **Jellyfin**, **Internet Archive / Open Library**, a local **EPUB library**, the **extra comic & manga sources** (Sanka, WEBTOON, WeebCentral, MangaDex, Twokinds, Pepper&Carrot, Kotatsu providers), the 41 **VyseTV film scrapers** and **PlayTorrio embed scrapers** with debrid (Real-Debrid, AllDebrid, TorBox, Premiumize) resolved before TorrServer, **embed providers** in a WebView player, **subtitles** (SRT/VTT/ASS overlay, sync delay, style), IntroDB **skip intro**, chapters, MDBList ratings/watchlist, Trakt/Simkl scrobbling, JSON backups, an in-app **update check**, a **now-playing notification with lock-screen controls**, **picture-in-picture**, **Google/Piper voice** dubbing, **Telegram account (TDLib)**, **DNS-only VPN / encrypted DNS / stream proxy / protected embed**, the **native background download engine**, **plugin repositories** (JS/scraper/Vega), **rule scrapers** (JSON-rule sources with catalogs, browse/search and streams), the **Sora/SkyStream/Zangetsu/AnymeX extension ecosystems** (installs validated in the sandbox, ecosystem browser, anime rows, manga and novel readers), **book sites** (Anna's Archive, WeLib, Z-Library, OceanofPDF, Comics-All, GetComics), **Bookracy**, **IMDx metadata**, the **reading source directories**, **built-in novel readers** (ReadNovelFull, The Wandering Inn, Standard Ebooks, Novgo) with **paragraph-level reading positions**, the **AniCore anime catalogue** with **Anikura episode discussions**, **Telegram account playback in the Flutter player**, the **native Moctale page meter**, **mpv player extras** (tracks, chapters, delays, subtitle style, shaders, refresh-rate matching), **most-replayed heat, sponsor skip and lyrics** on Flow, an **external-player chooser** and a **mini audio bar**; Live TV now also takes Xtream portals, favourites and smart groups. All of the full app remains in **v2.11.59** above, whose release is the default download and update target (`flutter-v*` releases are GitHub pre-releases).

**What's new in 2.11.59** — the **Shorts** tab now takes its rows from every extension you have on, not one family of them. A repository that has both short-drama plugins and shorts catalogs of its own lists both; the same catalog reaching the tab twice (its plugin's list and its own) is one row, because the key is its id within the addon — the plugin's copy is retyped `shorts`, which used to list it a second time.

---

## Features

- **Home & Discovery** — TMDB-backed rows, search, watchlist, continue watching, and profile support.
- **Live TV** — curated channels, M3U/M3U8 playlists, Xtream-Codes portals, live sports matches, and a virtualized channel list for large playlists.
- **Movies & Series** — Stremio addon catalogs/streams, Nuvio scraper repositories, source filtering, and quality/codec ranking.
- **Anime & Comics** — All Sources search across comic catalogs, in-app MangaDex and Pepper&Carrot chapters, and archive.org scans.
- **Books & Audiobooks** — Open Library, archive.org folkscanomy, and Bookracy downloads with an in-app scan reader.
- **Music & Flow** — YouTube-backed music and Flow tab.
- **Player** — HLS/DASH/MPEG-TS/progressive playback with buffering recovery, retries, subtitles, audio track switching, and external player handoff.
- **Extensions** — install, reorder, configure, and manage Stremio addons and Nuvio repositories.
- **Settings** — TMDB key, DNS, network/proxy, player, profiles, backup/restore, and in-app updates.

## Android & TV

PRAHA runs on Android phones, tablets, and Android TV / Fire TV via Capacitor plus native bridges:

- Native LibVLC playback for MKV/HEVC/AC-3 and other formats.
- Embedded stream header proxy for protected HLS streams.
- Immersive fullscreen, landscape lock, Picture-in-Picture, and remote/D-pad navigation.
- External player intents (VLC, mpv, MX Player, etc.).
- In-app auto-updater from GitHub Releases.

## Quick start (Web / PWA)

```bash
npm install
npm run dev
```

The Vite dev server listens on `0.0.0.0:3000`.

Live TV fixtures use Vite’s ESPN relay in development. To use the relay with a production build, set `VITE_API_PROXY=1` at build time and route `/espn-scoreboard/*` to `https://site.api.espn.com/apis/site/v2/sports/*`. Vite preview includes this route.

Hosted Comics uses the standalone Vercel relay for MangaDex and supported Comick providers. Android uses its native HTTP bridge. Vite handles MangaDex and Comick locally in development. Set `VITE_COMICS_RELAY_URL` to use another relay deployment, or set `VITE_MANGADEX_RELAY=1` to use a same-origin MangaDex route.

Deploy the relay independently with `vercel deploy --cwd relay --prod`. The relay exposes public catalog and chapter metadata and permits chapter HTML only from supported comic hosts. It also exposes English repository metadata at `/api/relay?route=/reading-index/<repository>` and allowlisted reading pages for selected sources. Repository listings carry metadata only. The Moctale Meter relay looks up public values. On Android, PRAHA can read the Meter from the title page automatically. Open Moctale to complete sign-in when needed. Archive.org and Sanka already allow cross-origin catalog requests.

Quality checks:

```bash
npm run typecheck
npm test
npm run build
```

## Build Android APK

```bash
npm install
npm run build:android
```

Output: `android/app/build/outputs/apk/release/app-release.apk`

Release signing uses `ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD` when provided; otherwise Gradle can generate a local keystore for debug-style builds.

## Project structure

- `components/` — React UI
- `services/` — data, streaming, parsing, health, and storage logic
- `android/` — Capacitor Android project
- `tests/` — Vitest unit tests
- `docs/` — feature roadmap and Android player evaluation

## Notes

- TMDB API key is required for metadata; streams come from sources you install.
- Private DNS and network settings are device/browser-wide where applicable.
- No copyrighted media is included in this repository.

## License

PRAHA STREAM is free software under the **GNU General Public License v3.0 only**
(`GPL-3.0-only`). See [`LICENSE`](LICENSE) for the full text and
[`NOTICE.md`](NOTICE.md) for third-party component attributions, including the
VyseTV-derived code, the bundled mpv and TorrServer binaries.

The Android build ships both the mpv and Media3 players plus the bundled
TorrServer engine in every ABI-specific and universal APK.
