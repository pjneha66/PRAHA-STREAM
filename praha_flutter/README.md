# PRAHA STREAM — Flutter (v3.7.0, preview)

A fresh, Flutter-only rewrite of PRAHA STREAM's interface: the **Aurora** UI.
Same app id (`com.praha.stream`) and version code higher than 2.11.59, so a
build signed with the release key installs straight over the old Capacitor app.

> **Status: preview (GitHub pre-release).** This codebase covers more of the full
> app with every release, but is not at parity yet. The complete PRAHA STREAM is
> **v2.11.59** at the repository root (`App.tsx`, `components/`, `services/`,
> `android/`) — nothing there was removed.
> Every feature on the port list is now in this preview; the full 2.11.59 app
> above stays the default download and update target while this one stabilises.
>
> Ported in 3.7.0: the **native mpv engine** — libmpv from the same mpv-android
> AAR the full app ships, hosted in a Flutter platform view with the same
> option set (GL output, hardware decoder chain, cache/read-ahead, no unused
> built-in scripts), a glass mpv player screen with the same queue fallback,
> double-tap/±10s seek, speed and resume, an engine switch in the Media3 player
> ('Play with mpv') and a "Prefer mpv engine" setting. Media3/ExoPlayer remains
> the default player engine.
>
> Ported in 3.6.0: **CloudStream extensions** (the native host is back: the
> CloudStream API library AAR is bundled, .cs3 extensions are installed from
> repositories, providers are searched, titles loaded and links turned into
> playable sources); **Hikari extensions** (.hiki packages installed from a
> repository, enabled/disabled, providers and catalogs browsed, episodes and
> movies streamed); and the **native TorrServer/Media3 playback stack** —
> the bundled TorrServer executable is managed from Dart, torrents are added,
> their file list is waited for and the right video file is picked by name and
> size (never the addon's fileIdx), giving a playable loopback URL for magnet
> and info-hash sources in the source sheet; Media3/ExoPlayer remains the
> player engine (via video_player).
>
> Ported in 3.5.0: **Novels** (LNReader-compatible repositories: add a
> plugins.json, browse popular/latest, search with relevance ranking, paged
> chapter lists, chapter text split into headings and paragraphs with a text
> size control, Continue reading shelf; plugins run in a QuickJS sandbox whose
> only door out is an HTTP bridge, with cheerio and CryptoJS bundled and
> LNReader's `@libs/*` libraries provided); **Dub Studio** (load a video from a
> URL or local path, paste/URL-load SRT/VTT/ASS subtitles, optional Google
> translation — v2 key or the free endpoint — and device text-to-speech
> speaking each cue while the video's own audio ducks, with cue timing matched
> to the speech rate); and **Nuvio scrapers** (install manifest repositories,
> toggle scrapers, update/remove; every enabled scraper runs in the sandbox
> with fetch/cheerio/CryptoJS and its streams are merged and ranked with the
> Stremio addons' in the source sheet).
>
> Ported in 3.4.0: **Profiles & PIN** (several profiles each with its own
> library, sources, settings and 4–8 digit PIN — PBKDF2-HMAC-SHA-256 with a
> per-PIN salt, legacy SHA-256 digests still accepted and upgraded on first
> unlock; lock screen with keypad, profile picker, switch/rename/delete);
> **Downloads** (Gopeed's engine decisions in Dart: 16-connection ranges with a
> 1 MB floor, resume from the bytes on disk, a queue with a running limit,
> doubling retry waits, live speed/ETA, pause/resume/remove, files kept in the
> app documents folder and played from the player; a download button on every
> stream source); **Comics** (Comick gateway: multi-source NDJSON search with a
> source filter, chapter lists, page scraping with the largest-directory rule
> and a vertical reader); and **the full manga roster** — all 308 sites from
> VyseTV's roster with ported engines (Madara, MangaThemesia, OneSeries,
> BloggerSite, GigaViewer, FoOlSlide, Guya, MangaPark, MangaBats, MangaKatana,
> MangaTown, FlameComics, FoxHere, MangaHubSite with AES-GCM sealed lists, and
> MANGA Plus with protobuf, device registration and signed picture headers).
>
> Ported in 3.1.0: the **More** hub and five sections — **Radio** (SomaFM +
> Radio Browser, favourites/recents/custom streams, audioplayers playback),
> **Manga** (MangaDex browse/search, chapters, full-page reader, Continue
> shelf), **Books** (Project Gutenberg via Gutendex + built-in text reader),
> **Shorts** (short-film catalogs from installed Stremio addons, including
> catalog upgrading for older installs) and **Release Calendar** (SIMKL anime +
> TMDB films/series with region and Today/Tomorrow buckets).
>
> Ported in 3.2.0: **Anime** (AniList trending/popular/search, detail page,
> Watch resolving the IMDb id through Cinemeta and opening the stream sheet),
> **Music** (Audius free full tracks: trending by genre, search, a queue player
> with auto-next, prev/next) and **Audiobooks** (LibriVox: latest list, title
> and author search, chapter player with auto-next and prev/next).
>
> Ported in 3.3.0: **Live TV upgrades** — Xtream-Codes portals (login, live
> categories and streams over the player API, stored on device), channel
> favourites, and VyseTV-style **smart groups** (a name and its words gather
> matching channels from playlists, portals and favourites, whole-word matching
> for short words, exclude words); **Collections** (the 12 curated franchises
> and shared universes from the full app plus TMDB collection search, titles
> in release order); and **Telegram** (public t.me channel video previews with
> saved channels, Load older and in-app playback).

## What is in 3.7.0

- **Aurora UI** — obsidian base, animated aurora glow, glass cards, Manrope
  typography, springy press feedback, staggered reveals, hero transitions and a
  floating glass navigation bar that becomes a side rail on tablets/TVs.
- **Five accent palettes** — Aurora, Gold, Jade, Rose, Arctic — switchable live
  in Settings, plus a Reduce motion switch.
- **TMDB built in** — the build ships the same TMDB key FlockPlay and PrahaPlay (the Streamlah 1.5.1 port) carry, so Home, Discover and Details work on first launch without pasting anything. Override with `--dart-define=TMDB_API_KEY=...` or your own key in Settings (it takes precedence).
- **Home** — TMDB spotlight carousel (auto-advancing, with Ken Burns zoom),
  Trending / Popular / Top rated rows, and a "Because you watched" row built
  from local progress.
- **Aurora Pick** (unique) — a mood picker: type, time available and genre go
  in; one well-rated title comes out, with a glowing spin before the reveal.
- **Discover** — live TMDB multi-search (debounced), type + genre filters,
  search history, trending grid, one row per title.
- **Details** — collapsing backdrop header, metadata, genres, expandable
  storyline, trailer link (YouTube), cast, similar titles, season/episode
  browser with per-episode ratings and air dates.
- **Sources** — Stremio addon protocol: every enabled addon is asked in
  parallel, results merged and ranked best-first (resolution, seeders, size,
  debrid cache, CAM penalty, playable before torrent-only).
- **Player** — video_player under a custom glass control layer: double-tap ±10 s,
  drag seek bar with buffered track, speed 0.5–2×, fit/fill, vertical-drag
  volume HUD, auto-hiding controls, immersive landscape, resume from saved
  progress, and **automatic next-source fallback** when a source fails.
- **Live TV** — add M3U/M3U8 playlists (with iptv-org suggestions), grouped
  channel list with search, per-playlist management, plays in the player.
- **Library** — Continue watching with progress bars and Watchlist grid,
  stored on device (long-press a poster to remove).
- **Extensions** — install Stremio addons by URL or from suggestions
  (Cinemeta, Torrentio, OpenSubtitles v3), toggle and remove them.
- **Settings** — TMDB key (v3 key or v4 read token, validated before saving),
  accent palette, reduce motion, extensions, playlists, about.

## Still on the roadmap from FlockPlay / PrahaPlay

Torrent/debrid engine, Manga/Novels/Books/Comics readers, YouTube/Tube tab,
music player, profiles, trackers (Trakt/Simkl/AniList), subtitle styling and
downloads. The architecture (pure services + ChangeNotifier state) leaves room
for each of them.

## Build

```bash
cd praha_flutter
flutter pub get
flutter analyze
flutter test
flutter build apk --release            # app-release.apk (universal)
flutter build apk --release --split-per-abi
```

Release signing reads the same environment variables as the Capacitor build:
`ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`,
`ANDROID_KEY_PASSWORD`. Without them a local build falls back to the debug key.

Tag `flutter-v*` triggers `.github/workflows/flutter-release.yml`, which
analyses, tests, builds the signed APKs and publishes the GitHub release.
