# PRAHA STREAM — Flutter (v5.2.0, preview)

A fresh, Flutter-only rewrite of PRAHA STREAM's interface: the **Aurora** UI.
Same app id (`com.praha.stream`) and version code higher than 2.11.59, so a
build signed with the release key installs straight over the old Capacitor app.

> **Status: preview (GitHub pre-release).** The complete PRAHA STREAM is
> **v2.11.59** at the repository root (`App.tsx`, `components/`, `services/`,
> `android/`) — nothing there was removed, and it stays the default download
> and update target while this preview stabilises.
>
> Added in 5.2.0: **SkyStream repositories in the official shape** — a
> `repo.json` whose `pluginLists` point at one or more `plugins.json` files
> (bare array or `{plugins}`) is followed, each list read against its own URL
> so relative `.sky` paths resolve where they were listed; the older inline
> `plugins` shape still reads as before. The fix lives in the shared parser, so
> the Flutter app, the engine bundle and the React app all list the official
> SkyStream repo again (verified live: 4 plugins listed, first one installed and
> validated).
>
> Added in 5.1.0: **rule scrapers** (JSON-rule sources in the Extensions
> family: paste a UniversalScraper config, browse its catalogs and search,
> open a title and play its streams from the source sheet), the **extension
> ecosystems** (Sora, SkyStream, Zangetsu and AnymeX: repository lists with
> one-tap validated installs, Sora module settings, an ecosystem browser with
> their streams in the source sheet, Zangetsu/AnymeX anime rows on the Anime
> tab, AnymeX/Sora manga reader and Sora novel modules in Novels), **book
> sites** (Anna's Archive, WeLib, Z-Library, OceanofPDF, Comics-All and
> GetComics, with their file lists and the in-app reader), **Bookracy** in
> Books, **IMDx/Tiffara** metadata (Settings dialog with Verify, Discover
> search results and a fallback catalog, details enrichment), the **reading
> source directories** (Kotatsu Redo, LNReader, IReader), **built-in novel
> readers** (ReadNovelFull, The Wandering Inn, Standard Ebooks, Novgo) with
> source toggles, **paragraph-level novel position** (restored after the text
> is in, saved on scroll), the **AniCore anime catalogue** (trending, this
> season, top rated, airing, movies, filterable browse, search with IMDx) and
> **Anikura episode discussions** in the Anime detail and the title details,
> **Telegram account videos in the Flutter player** (a native Media3 platform
> view over the TDLib data source, with the chat's videos as the queue), the
> **native Moctale page meter** (hidden WebView reading the live Meter when
> the relay has none), **mpv extras** (audio/subtitle tracks, chapters, audio
> and subtitle delay, subtitle style, sharpen shaders, refresh-rate matching),
> **YouTube most-replayed heat, sponsor skip and lyrics**, the
> **external-player chooser**, the **mini audio bar with now-playing for
> music, radio and audiobooks**, and Media3 tuning settings that now play
> through mpv.
>
> Added in 5.0.0: **reading extras** (saved comics/manga reading list, chapter
> order toggle, pinch-zoom pages in the extra reader), **person pages** from
> cast chips (TMDB photo, birthday/place, bio and "Known for" credits), the
> **Moctale community meter** on details through the relay, and the **native
> downloads queue** in the Downloads screen (live progress with play,
> pause/resume, share, export and remove actions).
>
> Ported in 4.1.0: **the plugin repository runtime and browser** — repo.json
> plugin lists, scraper lists and Vega manifests are parsed by the full app's
> own `jsPlugins`/`scraperAdapter`/`vegaRuntime` modules compiled into the engine
> bundle, installed and refreshed from a settings screen, and their enabled
> plugins are asked for streams in the source sheet (each run composes the
> plugin script or Vega modules and executes it in the QuickJS sandbox with only
> the guarded `http()` door). **Playback tuning** — night-mode compression, the
> peak limiter and the demuxer buffer size — is in Settings and applied to the
> mpv engine's audio filter chain and cache properties.
>
> Ported in 4.0.0: the remaining native stack. **Piper voice packs** for Dub
> Studio (sherpa-onnx AAR, downloadable English/Hindi voices with checksum
> verification, install and offline synthesis). **Telegram account** sign-in and
> chat video streaming through TDLib (API ID/hash, phone/code/password login,
> chats, channel browsing, search, older-videos paging and playback through the
> native TdDataSource ExoPlayer dialog). **DNS-only VPN**, encrypted **DNS**
> (Cloudflare/Google/AdGuard/Quad9 with system fallback), the **loopback stream
> proxy** and the **protected embed/reader activity** (unprivileged WebView with
> the host blocklist, archive-loan and book readers). The full **native
> multi-connection download engine** with its foreground service and queue is
> bundled and wired to a download action on Hikari episodes/movies.
>
> Ported in 3.9.0: **lock-screen controls, picture-in-picture and Google
> voice**. The player now drives an Android media session through a foreground
> service: the notification and headset buttons show the title, artwork,
> progress and transport controls, and play/pause/seek presses come back to the
> player. PiP is available from the player's top bar (16:9 or portrait aspect
> follows the video). Dub Studio gains a **Google voice** engine beside the
> device TTS (Google Translate's voice, synthesized natively and played over
> the video) and the native channel also exposes it to any screen.
>
> Ported in 3.8.0: **everything else on the port list.** The React app's scraper
> engines are bundled verbatim into `assets/js/engines.js` and run in the QuickJS
> sandbox: all **41 VyseTV film/TV scrapers** (Knaben, Movy, VidLink, VidCore,
> CineBros, Torrentio, the anime sources and the rest, with TMDB/IMDb lookup and
> per-source switches) and the nine **PlayTorrio embed scrapers**. Sources are
> ranked by the React app's priority chain (scrapers → debrid → TorrServer →
> Nuvio → Stremio → PlayTorrio → embeds) and the **debrid** resolvers
> (Real-Debrid, AllDebrid, TorBox, Premiumize) turn cached torrents into direct
> links with a 6-hour link cache before TorrServer is asked. **20 embed
> providers** open in an in-app WebView player. **Flow** brings the YouTube /
> YouTube Music tab (InnerTube home, search, channels, direct playback with
> chapter marks, embed fallback, dislikes, sponsor segments, lyrics, related and
> comments, with Piped/Invidious mirror fallback). **Jellyfin** signs in, lists
> movies/series and episodes and plays them with your server token. **Comics &
> manga sources** — Sanka Comic (BacaKomik, Komikindo, Shinigami, Kiryuu),
> Comick's WEBTOON gateway, WEBTOON English, WeebCentral, MangaDex, Twokinds,
> Pepper&Carrot and the Kotatsu providers (MangaKatana, MangaTellers, Guya
> Cubari) — have a catalog/detail/reader flow linked from Comics and Manga.
> **Books**: Internet Archive and Open Library search across the folkscanomy
> collections, item files, and a local **EPUB library** (native file picker or
> URL import, metadata/spine parsing, chapter reader). **Player extras**: load
> SRT/VTT/ASS subtitles as an overlay with ±0.1 s sync delay and font/bold/box
> styling, chapter marks with current-chapter labels, IntroDB "Skip Intro",
> and Trakt/Simkl scrobbling at 75 % watched. **MDBList** ratings and watchlist
> mirroring, **JSON backup/restore** of every profile and its data, and an
> in-app **update check** against the Flutter release train (beta/stable).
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

## What is in 3.8.0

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

## Port notes

The port list is complete: film/PlayTorrio scrapers and debrid, embeds, Flow,
Jellyfin, every comic/manga/novel/book/EPUB/Archive source, subtitles and
player extras, sync/backup/updates, CloudStream/Hikari/Nuvio, Dub Studio,
profiles/PIN, Downloads, TorrServer, Media3 and mpv, plugin repositories and
playback tuning. The Media3 plugin's audio processors are applied on the mpv
path; the video_player/ExoPlayer path keeps its defaults.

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
