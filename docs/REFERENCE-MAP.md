# Reference map — Nuvio, VyseTV and the Vyse server

The four projects PRAHA is measured against, what each one actually contains,
and where PRAHA stands against every part of them. Written after reading the
sources at the commits below; recheck a claim here against the source before
relying on it, because these projects move.

| Reference | Address | Branch read | Stack |
|---|---|---|---|
| Nuvio Mobile | `github.com/NuvioMedia/NuvioMobile` | `cmp-rewrite` | Kotlin Multiplatform + Compose Multiplatform (Android, iOS) |
| VyseTV (GitHub) | `github.com/ayman700-UX/VyseTV` | `main` | Flutter + native mpv per platform |
| VyseTV (GitLab) | `gitlab.com/ayman707-ux/vysetv` | `main` | same source, the canonical one |
| Vyse extensions | `gitlab.com/ayman707-ux/vyse-extensions` | `main` | plugin formats + examples (docs, MIT) |
| Vyse server | `gitlab.com/ayman707-ux/vyseserver` | `main` | PocketBase hooks + LiveKit + Go relay |

Both apps are GPL-3.0. PRAHA is GPL-3.0-only, so porting stays inside the
licence; `NOTICE.md` records what came from where.

## What each repository is

**Nuvio Mobile** is one shared app for Android and iOS in Compose. Its layout is
`composeApp/` (the shared UI and data), `androidApp/` and `iosApp/` (the two
shells), plus `native/usenet`, `libass-android` and a vendored `MPVKit` git
submodule. It is the app PRAHA's *screens* derive from: home, catalog, details,
player, addons, settings. Its data layer is what the backlog calls "N".

**VyseTV** is a Flutter app with a native mpv surface underneath the interface
on every platform (Windows, macOS, Linux, Android, iOS, tvOS, webOS, Tizen). It
is the app PRAHA's *sources and player behaviour* derive from, and it is the
one whose server side exists. Its own layout, from its README:

```
lib/main.dart            start-up
lib/core/                theme, layout rules, navigation, logs, platform class
lib/data/                everything the screens ask for
  sources/               Stremio addons, built-in film sources, torrents, Knaben, debrid
  playback/              progress, intro timings, the local relay, audio focus
  subtitles/             finding, decoding, styling
  anime/ manga/ music/ audiobooks/ live_tv/ downloads/
  party/                 friends, messages, rooms, voice, watching together
  trackers/              AniList, Simkl, Trakt, the outbox
  updates/               the update check and its signature
lib/dpad/                remote and keyboard navigation: where an arrow key goes
lib/media_servers/       Plex, Jellyfin, Emby
lib/mpv/                 the Dart side of the player
lib/screens/             one folder per section
windows/ linux/ android/ ios/ macos/   the native players
packages/torrserver_flutter/          the torrent engine and its binaries
```

**Vyse extensions** documents the five plugin formats VyseTV reads — Stremio
addon, `repo.json` plugin, scraper list, comic plugin, novel plugin, Vega
provider — and ships a working example of each. This is the format spec PRAHA's
`pluginRepositories` / `jsPlugins` / `vegaRuntime` aim at.

**Vyse server** is the account half: PocketBase 0.40 (hooks, migrations, admin
page), LiveKit (voice) and a Go live relay behind nginx. PRAHA has **none** of
it, and does not ship an account server; see *Deliberately out of scope*.

## Feature map

Legend: **yes** = PRAHA ships it · **partial** = a narrower version ships ·
**no** = absent. The "where" column names PRAHA's file; the "reference" column
names the behaviour worth copying.

### Catalogue, home and search

| Feature | PRAHA | Where | Reference |
|---|---|---|---|
| TMDB catalogue, artwork, cast | yes | `services/tmdbService.ts`, `components/HomeView.tsx` | both apps |
| Discover wall with filters | yes | `components/DiscoverView.tsx` | VyseTV, Nuvio |
| Details page: cast, seasons, episodes | yes | `components/DetailsModal.tsx` | both |
| Person pages | yes | `components/PersonModal.tsx` | both |
| Search across addons, relevance-ranked | yes | `services/searchRelevance.ts`, `services/stremioService.ts` | VyseTV `RelevanceScorer` |
| Paste a link, magnet or HLS into search and play it | yes | `services/filmSources.ts`, `App.tsx` | both |
| My List, History, continue watching | yes | `services/collectionsStore.ts`, `services/continueStore.ts` | both |
| Multi-source ratings (RT, MC, Trakt, LB, MAL) | yes | `services/mdblist.ts` | Nuvio |
| Streaming home rows (each source paints as it answers) | yes | `services/sourceOrchestrator.ts` | VyseTV, Nuvio |
| Catalogue in-flight de-duplication | yes | `services/stremioService.ts` (`catalogInflight`) | Nuvio `CatalogData` |
| MDBList watchlist mirroring | yes | `services/mdblist.ts` | Nuvio |

### Player

| Feature | PRAHA | Where | Reference |
|---|---|---|---|
| Native mpv player (MKV/HEVC/AC-3) | yes | `android/…/mpv/`, `services/nativePlayerAdapter.ts` | VyseTV `lib/mpv` |
| Media3 / ExoPlayer fallback | yes | `android/…/media3/`, `services/media3Engine.ts` | VyseTV (Android TV) |
| HLS / DASH / MPEG-TS / progressive | yes | `services/playerSelection.ts` | both |
| Buffering recovery, retries, startup watchdog | yes | `services/playbackTuning.ts`, `components/player/` | VyseTV |
| Subtitle finding (addons + built-in), charset, RTL | yes | `services/subtitleService.ts`, `services/subtitleCharset.ts` | VyseTV |
| Intro skipping (TheIntroDB) | **partial** — intro only | `services/introService.ts` | VyseTV: intros, recaps, previews, credits, AniSkip |
| Audio track switching | yes | `services/nativePlayback.ts` | VyseTV |
| Night-mode audio levelling | yes | `services/playbackTuning.ts` | VyseTV |
| Lock-screen / now-playing metadata | yes | `services/nowPlaying.ts`, `android/…/nowplaying/` | VyseTV |
| Picture-in-picture | yes | `components/player/useMpvEngine.ts` | VyseTV |
| Subtitle sync / delay panel | **no** | — | VyseTV (subtitle sync panel) |
| ASS style menu | **no** | — | VyseTV (libass style menu) |
| Chapters on the seek bar | **no** | — | VyseTV, Nuvio |
| Episode list inside the player | **no** | — | VyseTV, Nuvio |
| Mini player while browsing | **no** | — | VyseTV, Nuvio |
| Upscaling shaders (Anime4K, ArtCNN, NVScaler) | **no** | — | VyseTV |
| Refresh-rate matching | **no** | — | VyseTV |
| Next-episode preload / binge-group continuity | **no** | — | Nuvio `PlayerNextEpisodeAutoPlay` |

### Sources

| Feature | PRAHA | Where | Reference |
|---|---|---|---|
| Stremio addons: catalogs, streams, metadata | yes | `services/stremioService.ts` | both |
| Stremio **subtitle** addons | yes | `services/stremioService.ts` (`findStremioSubtitles`) | VyseTV |
| Nuvio scraper repositories | yes | `services/nuvioService.ts`, `services/nuvioWorker.ts` | Nuvio |
| `repo.json` plugins (sandboxed JS) | yes | `services/pluginRepositories.ts`, `services/pluginRuntime.ts` | Vyse extensions |
| CloudStream extensions | yes | `services/cloudstreamService.ts`, `android/…/cloudstream/` | — |
| Hikari extensions | yes | `services/hikariExtensions.ts`, `android/…/hiki/` | — |
| Vega providers | yes | `services/vegaRuntime.ts` | Vyse extensions |
| Scraper adapters / rule scrapers | yes | `services/scraperAdapter.ts`, `services/ruleScraper.ts` | Vyse extensions |
| 39 built-in film scrapers | yes | `services/filmSources.ts` | VyseTV / PlayTorrio |
| P2P via bundled TorrServer | yes | `services/p2p/` | VyseTV |
| WebTorrent fallback (web/PWA) | yes | `services/torrentStreamingService.ts` | — |
| Debrid: Real-Debrid, AllDebrid, TorBox, Premiumize | yes | `services/debridService.ts` | VyseTV |
| Debrid: **Debrid-Link** | **no** | — | VyseTV (fifth provider) |
| Local relay for protected streams | yes | `android/…/PrahaStreamProxy.java` | VyseTV local relay |
| DNS-over-HTTPS when local DNS is blocked | yes | `android/…/AppDns.java`, `android/…/PrahaDnsVpnService.java` | VyseTV |
| Stream health probe | yes | `services/streamHealth.ts` | VyseTV, PlayTorrio |
| Source order / per-source toggles | yes | `services/sourcePreferences.ts` | VyseTV |
| Binge-group link cache | **no** | — | Nuvio `BingeGroupCache` |
| Stream badge rules (user regex packs) | **partial** — `badgeRules.ts` ships fixed packs | `services/badgeRules.ts` | Nuvio `StreamBadgeRules` |

### Live TV, music, reading

| Feature | PRAHA | Where | Reference |
|---|---|---|---|
| IPTV portals (Xtream-Codes), M3U playlists | yes | `services/iptvService.ts`, `services/m3uWorker.ts` | VyseTV, PlayTorrio |
| EPG now/next | yes | `services/liveTv/epg.ts` | VyseTV |
| Live sport fixtures + which feed carries a game | yes | `services/liveTv/matchFinder.ts`, `relay/` | VyseTV (ESPN scoreboard) |
| Per-portal favourites, portal browser | yes | `services/liveTv/portalBrowser.ts` | VyseTV |
| Multi-playlist manager | yes | `services/liveTv/multiPlaylist.ts` | PlayTorrio |
| Smart keyword groups (catalogue + playlists + favourites) | yes | `services/liveTv/liveSmartChannels.ts` | VyseTV `live_smart_channels.dart` |
| Live TV sections: Favorites · Matches · Channels · Portals · Playlists | yes | `components/LiveTvView.tsx` | VyseTV `live_tv_page.dart` |
| YouTube Music browse + lyrics | yes | `services/youtubeService.ts`, `services/music/` | VyseTV |
| MeeTune equalizer: ten bands, presets, applied live | yes | `services/music/equalizer.ts`, `services/music/audioGraph.ts` | meetube (MeeTune) |
| MeeTune speed 0.25x–4x, Nightcore / Slowed + reverb | yes | `services/music/equalizer.ts`, `MusicPlayerProvider.tsx` | meetube (MeeTune) |
| MeeTune volume to 200% (boost after the bands) | yes | `services/music/equalizer.ts`, `services/music/audioGraph.ts` | meetube (MeeTune) |
| MeeTube Most replayed graph | yes | `services/youtubeHeat.ts`, the watch page | meetube (Innertube `heatMarkers`) |
| DeArrow titles and thumbnails | **no** — needs the DeArrow API over Innertube ids | — | meetube |
| Community posts, live chat, channel posts | **no** — needs a signed-in YouTube session | — | meetube |
| AI Karaoke (vocal removal), MeeTuneMix crossfade | **no** — needs stem separation and two elements | — | meetube |
| Reels, the eight in-player games, spatial sound / KEMAR | **no** — separate screens and a DSP chain | — | meetube |
| Ask about this video (Gemini with your own key) | **no** | — | meetube |
| Android Auto, MeeTube TV | **no** — separate targets | — | meetube |
| Manga: MangaDex, Comick, Kotatsu, webtoons, Pepper&Carrot | yes | `services/mangaDexService.ts`, `services/comickService.ts` | VyseTV, PlayTorrio |
| Books + audiobooks + archive scans | yes | `services/novelService.ts`, `services/audiobookService.ts`, `services/archiveService.ts` | VyseTV |
| Books: Anna’s Archive, WeLib (its mirror), Z-Library | yes — search; a listing opens in the browser | `services/comicBookSites.ts`, `components/BooksView.tsx` | — |
| Books: Z-Library / WeLib downloads in the app | **no** — both answer a browser check, and Z-Library wants a signed-in session | — | — |
| Downloads: direct, HLS with tracks, torrent | yes | `services/videoDownloads.ts`, `android/…/VideoDownloads.java` | VyseTV |
| Gopeed's engine: ranges over connections, resume, a queue, retries | yes | `services/downloadEngine.ts` | Gopeed (`pkg/download`) |
| Gopeed's speed, time left and byte formatting | yes | `services/downloadEngine.ts`, `VideoDownloadsView.tsx` | Gopeed |
| Gopeed's BitTorrent/FTP and its own web UI | **no** — the native downloader is HTTP only | — | Gopeed |
| Media servers: **Jellyfin** | yes | `services/jellyfinService.ts` | VyseTV |
| Media servers: Plex, Emby | **no** | — | VyseTV |
| Party: profiles, friends, DMs, rooms, voice | **no** | — | VyseTV + vyseserver |
| Watch together / listen together | **no** | — | VyseTV + vyseserver |

### Tracking, updates, devices

| Feature | PRAHA | Where | Reference |
|---|---|---|---|
| AniList catalogue, MAL lookup | yes | `services/anilistService.ts` | both |
| AniList **list sync / scrobbling** | **no** | — | VyseTV `trackers/` |
| Trakt / Simkl scrobbling | **no** | — (Trakt appears only as an MDBList rating) | VyseTV `trackers/` |
| Tracker outbox (state, not a call log) | **no** | — | VyseTV `outbox` |
| Update check with stable/beta channels | yes | `services/autoUpdateService.ts` | VyseTV, Nuvio |
| Signed version list (ECDSA P-256) + SHA-256 per file | **no** — GitHub Releases over TLS | `services/autoUpdateService.ts` | VyseTV `updates/` |
| Remote / D-pad navigation | yes | `components/Navigation.tsx`, `components/SettingsView.tsx` | VyseTV `lib/dpad` |
| Platforms shipped | Android, Android TV, web/PWA | `android/`, `index.html` | VyseTV also Win/macOS/Linux/iOS/tvOS/webOS/Tizen |

## Protocol contracts pinned from the reference sources

These cost real playback bugs when they are guessed at, so they are written
down here with the line in the reference source that decides them.

**TorrServer `/stream?index=` is a different number from Stremio's `fileIdx`.**
`server/torr/torrent.go` numbers `file_stats` as `Id: i + 1` over a slice it
sorted by `Path`, with the comment "in web id 0 is undefined" — so the id is
1-based and in **path order**. Stremio's `fileIdx` is 0-based in the torrent's
own order. `server/web/api/stream.go` then matches `index` against
`file_stats[].id` and rejects a `play` request with `"index" is empty or wrong`
when it cannot resolve one; it only fills in `index = 1` by itself for a
**single-file** torrent. Forwarding an addon's `fileIdx` therefore played a
different file for every multi-file release — the alphabetically first one, an
`.nfo`, a sample, or an extra. PRAHA converts through `pickTorrServerFileId`
(`services/p2p/torrFilePick.ts`).

**`POST /torrents {action:"add"}` answers before the metadata.** The handler
starts `GotInfo()` in a goroutine and returns the status it already has, so the
`file_stats` needed for the index above is usually absent in that answer. PRAHA
waits for it (`TorrServerClient.waitForFiles`); `/stream` waits for the same
metadata itself, so this moves the wait rather than adding one.

**The three subtitle hints live in `behaviorHints`.** The Stremio protocol
lists `videoHash`, `videoSize` and `filename` there, all "passed to the
subtitle addons to identify correct subtitles", and calls `filename` "highly
recommended". PRAHA sends all three.

**`proxyHeaders` requires `notWebReady: true`.** The protocol says so; PRAHA
reads `behaviorHints.proxyHeaders.request` as the headers to send.

**A catalog's `extra` is a path segment, not a query string.**
`/catalog/{type}/{id}/search=x&skip=0.json` — the extras are joined with `&`
straight before `.json`. A manifest's query string is carried over after it.
PRAHA builds both this way in `services/stremioService.ts`.

**The plugin formats are Vyse extensions' five.** Stremio addon (JSON files or a
web service), `repo.json` plugin, scraper list, comic plugin, novel plugin,
Vega provider. `pluginRepositories.ts` reads all five; the format spec, not the
code, is the authority, so port a change against `examples/` there first.

**The server side is three programs, not one.** PocketBase (accounts, sync,
Party data; hooks in `pb_hooks/`, schema in `pb_migrations/`), LiveKit (voice,
token minted by the account server), and a Go live relay on `:8098` that holds
one live TV connection per room. Nothing else may face the internet.

**An outbox holds state, not a log.** VyseTV's tracker outbox keeps the state
the user wants sent, so a later episode replaces an earlier one; a failed write
waits and goes later rather than piling up. Worth copying if scrobbling lands.

## Ported in this pass

The tabs and source rosters the reference has and PRAHA did not:

- **Radio** — a new tab. `services/radioService.ts` is VyseTV's
  `radio_service.dart`: the same thirteen categories, the same SomaFM channel
  scoring, the same Radio Browser queries, the same four mirrors asked in turn,
  the same `.pls`/`.m3u` resolution and HTTPS preference. Favourites, recent and
  pasted streams are `services/radioLibrary.ts`; playback is
  `services/radioPlayback.ts`, and tuning a station stops the music player in
  the same direction `playTrack` stops the radio.
- **Shorts** — a new tab. A short is a catalog, marked only by its id or name
  (`services/shortsService.ts`); the tab lists the ones the installed addons
  carry and offers VyseTV's own example addon
  (`vyse-extensions/examples/stremio-static`, catalog `pdshorts` / "Silent
  shorts") as a one-tap install rather than bundling it.
- **Manga roster** — `services/mangaSites.ts` carries every site VyseTV ships,
  copied from its three roster files: **308 sites** across 19 parser families
  (the 264 named ones plus the 44 one-series hosts, which the reference names
  by host). The Manga page shows them in `components/MangaSiteRoster.tsx`.
- **Manga engines** — `services/mangaEngines.ts` parses seven families:
  Madara, MangaThemesia, one-series, Blogger, GigaViewer, FoOlSlide and Guya,
  with the selectors copied from `madara.dart`, `themesia.dart`,
  `one_series.dart`, `blogger.dart`, `gigaviewer.dart` and `more_sites.dart`.
  Then MangaPark, Flame Comics, MangaBats, MangaKatana and MangaTown, from
  `custom_sites.dart` — the `__NEXT_DATA__` blob, the `var {name} = [...]`
  picture list, and MangaPark's 200-at-a-time chapter batches. With the engines
  PRAHA already had (MangaDex, the generic selector site), that is **307 of 308
  sites readable (99.7%)**. FoxHere came with `services/jsPacker.ts`: its
  reader ships as packed JavaScript from `chapterfun.ashx`, and the packer is
  the decoder every reader of that family shares. MangaHubSite came with the
  rest of that module: the `mhub_access` token out of a `set-cookie` header (the
  only fetch in the app that reports response headers), the GraphQL
  `dataSourceKey` out of the mirror's compiled bundle — matched on **this** host,
  because another mirror's key is refused silently — and its sealed page list
  opened with AES-GCM. What is left is MANGA Plus (1), its own protobuf API plus
  anonymous device registration. The Manga page's `Vyse` source reads any of them:
  search, latest, chapters and pages.
- **LibriVox** — the ninth audiobook source, from
  `audiobook_scraper_service.dart`. Its feed narrows by the first word as a
  prefix (`title=%5E…`), so the remaining words are matched against the answer,
  and a book's sections are its chapters. Audiobooks are now 9 of 9.
- **Novel plugins** — LNReader's format now runs. `services/novelPlugins.ts`
  loads a repository's `plugins.json`, downloads each script through the
  guarded transport, and calls its `popularNovels` / `searchNovels` /
  `parseNovel` / `parsePage` / `parseChapter` positionally in the same worker
  a scraper runs in. The worker gained LNReader's `require` libraries
  (`@libs/fetch` over its one door out, `@libs/storage` as a per-plugin store
  carried in and out of the run, `@libs/novelStatus`, `FilterTypes`,
  `PluginError`, `defaultCover`, `isUrlAbsolute`, `urlize`), and `@libs/aes`
  and `fetchProto` throw, as the reference's do. The Novels page takes a
  repository link and lists its plugins as sources, so a novel source is now
  data rather than a code change.

## The player extras

The six the player had none of, now built on `services/playerExtras.ts` — which
is where every decision lives, so each one is pinned by a test:

| Extra | How it works |
|---|---|
| **Chapter marks** | libmpv's `chapter-list`, read node by node (`getChapters`), drawn as notches under the intro segments at their second on the bar; the menu shows the chapter you are in. |
| **Subtitle sync** | `sub-delay` by ±0.1 s per press, ±60 s limit, always signed, reset to 0. |
| **ASS style menu** | font size, bold, outline, background, and **`sub-ass-override=force`** — the property an ASS menu is worthless without, because libass otherwise draws the script's own style and ignores every size here. |
| **Mini player** | a **class** on the same element (`player-backdrop is-mini`), never a second render tree: the stage keeps its session, its `<video>` and its native surface. Unmounting to shrink would tear the stream down. |
| **Upscaling shaders** | two real user shaders in `public/shaders/` (mild and strong 3×3 unsharp), unpacked out of the APK at `initialize` into the app's files dir, because `glsl-shaders` takes paths and an asset has none. |
| **Refresh-rate matching** | the video's `container-fps` → the smallest whole multiple a panel offers (23.976 → 24, 25 → 25, 30 → 30), applied through `window.attributes.preferredRefreshRate`, and released back to 0 when switched off. A rate that divides nothing leaves the display alone. |

## Deliberately out of scope

These are absent by decision, not by omission. Each needs something PRAHA does
not ship: an account server, a signing key, or a platform build.

- **Party, accounts, sync.** Needs a PocketBase and LiveKit deployment
  (`vyseserver/`). PRAHA is local-first: nothing leaves the device today.
- **Signed update lists.** Needs an ECDSA P-256 release key held off-repo and a
  published `latest.json`. PRAHA updates from GitHub Releases over TLS instead;
  adding a signature without a key that lives anywhere else would be theatre.
- **Plex and Emby.** Jellyfin is the one server PRAHA speaks; the other two are
  separate auth and API surfaces.
- **Debrid-Link.** The four providers PRAHA has cover the services its sources
  name; a fifth is a small addition, not a gap in behaviour.
- **Windows, macOS, Linux, iOS, tvOS, webOS, Tizen builds.** PRAHA is Android,
  Android TV and web/PWA. Every other platform is VyseTV's native player work,
  which does not port to a Capacitor web view.

## Fixed in the earlier pass

Found by walking the contracts above against the code:

1. **Torrent playback opened the wrong file.** `streamUrl` passed an addon's
   `fileIdx` straight through as TorrServer's `index` (clamped to `>= 1`), and
   `resolveViaTorrServer` invented `index = 1`. Both were converted to
   `file_stats` ids in path order by the new `pickTorrServerFileId`, which picks
   the episode the release names, else the largest video file, and never an
   `.nfo`, a sample or an extra. `streamUrl` now omits `index` when nothing was
   picked, so a single-file torrent still plays and a multi-file one fails
   loudly instead of silently playing the wrong file.
2. **The file list was read from a field that does not exist.**
   `TorrentInfo.files` was typed, but TorrServer writes `file_stats`; nothing
   read it, so the type was harmless and the bug was the missing data. Both the
   type and the wait now use the real field.
3. **Subtitle addons were not told the filename.** The protocol's third
   subtitle hint was never sent, so an addon matching by filename got nothing to
   match on.
