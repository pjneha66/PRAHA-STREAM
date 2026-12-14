# Android APK releases

Reuse passing test results for the same source and configuration. Never run the same test twice after it passes. For APK releases, carry forward those results and check only what is still unverified, such as the signed artifact and its direct download link.

# Code map (graphify)

`graphify-out/` holds an AST map of this repository (~16.8k nodes, ~36k edges,
669 communities). Query it before a raw search; it is generated, gitignored, and
costs nothing to rebuild:

- `graphify query "<how does X work?>"` — start here for a feature question
- `graphify def NAME` / `callers NAME` / `callees NAME` / `chain A B` — `file:line` lookups
- `graphify importers FILE` / `tests NAME` / `outline FILE` — dependencies and coverage
- `graphify god-nodes` / `cycles` — architectural hubs and import cycles

Rebuild after code changes with `graphify update .` (add `--force` only when
files were deleted). Scope is set by `.graphifyignore`: `node_modules`, `dist`,
`dist-apk`, `outputs`, native build output, `android/upstream` (fetched, not
committed), binaries and media are excluded, so the map stays source-level.

## Where things live

- `App.tsx` — the shell: routing, tab state, and every screen's lazy import.
- `services/` — one module per data source (Stremio/Nuvio addons, TMDB, IPTV,
  CloudStream, Hikari, debrid, downloads). Pure logic, no JSX.
- `components/` — screens and the player. `components/player/` holds the live-TV
  players; `components/music/` the audio bar and sheet.
- `android/app/src/main/java/com/praha/stream/` — native plugins: `media3/`,
  `mpv/`, `download/`, `cloudstream/`, `hiki/`, `nowplaying/`.
- `relay/` — standalone Vercel functions for scrapers the web build cannot run.
- `components/library-view.css` — the Library tab's look, in the same language
  as Radio and Shorts: tonal surfaces, a chip rail that scrolls instead of
  wrapping, artwork carrying the colour. The view keeps every behaviour it had
  (statuses, collections, reading list, history, search, sort).
- `services/radio*.ts` + `components/RadioView.tsx` — the Radio tab: SomaFM and
  Radio Browser stations over `radioPlayback.ts`, one element, one station.
- `services/liveTv/liveSmartChannels.ts` + the Channels tab — VyseTV's smart
  groups: a name and its words gather the built-in catalogue, the M3U playlists
  and the channels you starred, one entry per stream, favourites first. A
  channel's own `exclude` words travel with the rule. Kept on the device under
  `praha.live.smart.v1`; `addSmartRule` is the only writer.
- `index.css` `.app-haze` — VyseTV's page glow, one fixed layer behind
  `.app-shell` (the content sits above it). `.main-content > *` rises 6px into
  place inside `prefers-reduced-motion: no-preference` only.
- `services/youtubeHeat.ts` + the watch page — YouTube's **Most replayed**:
  its heat windows arrive inside the `player` response (`heatMarkers`), so the
  parse walks the whole tree; the windows are even, which is why the duration is
  the last start plus one step. A video without a graph, or a flat one, draws
  nothing. `tests/youtube-heat.test.ts` holds this.
- `services/downloadEngine.ts` + the Downloads tab — Gopeed's engine, as
  decisions: a range per connection, each resuming from its own offset, the
  queue's next task while fewer than the limit run, the retry waits, and the
  speed and time left from the bytes the panel has seen. The downloading stays
  native; `tests/download-engine.test.ts` holds the decisions.
- `services/comicBookSites.ts` — the Books tab's publication sites: Anna's
  Archive (`/md5/` listings), WeLib (its mirror, the same markup, its own host)
  and Z-Library (`/book/<id>/<slug>`, its reviews under it and not a book of
  their own). Z-Library and WeLib answer a browser check — `z-lib.gd` says
  "Checking your browser", `welib.gl` redirects to `/verify_captcha` (both
  verified live) — so `listingOpensInBrowser` sends their listings to the
  browser and `fetchReadingPage` names the check rather than failing silently.
  `tests/book-sources.test.ts` holds this.
- `services/shortsService.ts` + `components/ShortsView.tsx` — the Shorts tab,
  built from the addons already installed. It follows VyseTV's contract: a
  catalog of type `shorts` is one, a plugin whose own `types` name `shorts` does
  short dramas (its catalogs are listed, retyped `shorts`), and a Stremio catalog
  falls back to its id or name because it has no such type. `SHORTS_QUERY` is the
  query the reference sends: `{ type: 'tv', isShorts: true }`.
- `services/mangaSites.ts` — VyseTV's manga roster as data: 308 sites copied
  from its `site_list`/`more_sites`/`next_sites`. `isMangaSitePorted` is what
  says which families PRAHA can actually read; do not mark one ported without a
  reader behind it. The readers are `services/mangaEngines.ts` (Madara,
  MangaThemesia, one-series, Blogger, GigaViewer, FoOlSlide, Guya, MangaPark,
  Flame Comics, MangaBats, MangaKatana, MangaTown, FoxHere, MangaHubSite —
  selectors copied from the reference classes) plus `mangaDexService` and the
  generic selector site: **all 308**. MANGA Plus needs protobuf
  (`services/protobuf.ts`) and a device registration that is a `PUT`, which is
  why `nativeFetchBytes` takes a `method`. The Manga page's `Vyse` source reads
  any readable site. MangaHubSite reaches for `pluginFetch`, not the reader's own
  path, because its access token is a `set-cookie` header and that is the only
  fetch that reports response headers.
- `services/novelPlugins.ts` — LNReader's novel plugin format: a repository's
  `plugins.json`, its scripts, and the five calls (`popularNovels`,
  `searchNovels`, `parseNovel`, `parsePage`, `parseChapter`). They run in
  `services/nuvioWorker.ts`, which carries the LNReader `require` libraries;
  the plugin's store travels in and out of each run, per plugin.
- `services/localEpub.ts` — a book on this device (VyseTV's `local_epub` +
  `novel_library`): the `.epub` kept in IndexedDB with its metadata and chapter
  list, so the shelf paints before a book opens. A chapter is rendered through
  `epubjs` and read with the same `htmlToParagraphs` the extension readers use.
  Its own tests pin the seam to the reader, not `epubjs` itself.
- `services/novelPosition.ts` — where a reader stopped inside a chapter: one
  paragraph per (novel, chapter), capped at 400 entries so a shelf stays small.
  The reader restores it after the text is in and saves it on scroll, throttled
  to a second — a scroll event fires per frame.
- `services/novelSources.ts` — which novel readers a profile reads from (VyseTV's
  Sources page): the readers that are off are kept by id, the picker offers only
  the ones on, and a choice that is no longer offered falls back to the first
  reader that is. Empty means every reader is on.
- `services/playerExtras.ts` — the six player extras' decisions, pure: chapter
  marks, subtitle delay steps, a style as mpv properties (with
  `sub-ass-override=force`), a shader chain, and refresh-rate matching. The
  player writes them through `useMpvEngine`; the mini player is a **class**
  (`player-backdrop is-mini`), never a second render tree.
- `services/protobuf.ts` — protobuf read by its wire format alone (no schema).
  MANGA Plus answers in it, and `services/mangaPlus.ts` parses that with it.
- `services/jsPacker.ts` — the Dean Edwards packer, decoded. FoxHere and
  several film scrapers ship their reader packed; the unpacker is pure, and
  its own tests pin the dictionary and the whole-word rule.
- `public/shaders/*.hook` — the two user shaders the player ships. The native
  side unpacks them at `initialize` and answers the folder, because
  `glsl-shaders` takes paths and an asset has none.
- `docs/REFERENCE-MAP.md` — every feature of Nuvio, VyseTV, vyse-extensions and
  vyseserver against PRAHA's status, plus the protocol contracts (TorrServer's
  `index`, Stremio's `behaviorHints`) that cost playback bugs when guessed at.
  Read it before porting anything from those repositories.

## Invariants worth preserving

- **Never remount the live player to change its size.** Full screen is a CSS
  class, not a render branch — a remount tears the stream down
  (`tests/livetv-pane.test.tsx` holds this).
- **TorrServer's `index` is not Stremio's `fileIdx`.** `file_stats[].id` is
  1-based and numbered in path order; an addon's number counts the torrent's own
  order. Convert through `pickTorrServerFileId` — forwarding an addon's number
  plays an `.nfo`, a sample or an extra instead of the film
  (`tests/torrserver-file-pick.test.ts` holds this).
- **Inline players use `player-pane-active`, not `player-vlc-active`**: the
  latter hides `.app-shell` and would blank the portal browser around the pane.
- **Heavy players are lazy-loaded.** A static `hls.js`/`p2p-media-loader` import
  breaks every jsdom test that renders `App`.
- **No signing credentials in source.** `android/app/build.gradle` reads the
  keystore path, password, alias and key password from the environment only.
- **Native libraries are prebuilt.** This host is aarch64 and the NDK ships only
  an x86_64 toolchain, so nothing may use `externalNativeBuild` — see
  `docs/NATIVE-BUILD-CONSTRAINTS.md`.
- **An HTTP status is never a series.** A one-series site that answers an error
  page names itself `400 | Weeb Central` in its own `<title>`; `oneSeriesCard`
  drops that title rather than adding a card behind it, and the card is read once
  per page, not once per pass (`tests/manga-engines.test.ts` holds this).
- **A local chapter url keeps its book id.** `local:abc#2` belongs to `local:abc`
  — the key IndexedDB holds; slicing off `local:` looked a kept book up by its
  bare uuid and called it gone. `localChapterTarget` is the only splitter
  (`tests/local-epub.test.ts` holds this), and the chapter is read out of the
  file with `book.load`, not the section's own XHR fallback.
- **An aborted `play()` is not a refusal.** A live station's first `play()`
  rejects with `AbortError` while its own redirect restarts the load; the bar
  keeps loading and the element's `playing` event raises the state. Only a real
  rejection says "Playback was refused"
  (`tests/radio-playback.test.ts` holds this).
- **The fixed bars clear the bottom navigation.** `.radio-bar` sits above it the
  way `.music-bar` does, or Play and Close vanish under the nav
  (`tests/radio-bar-css.test.ts` holds this).
- **The haze is behind the content, never over it.** `.app-haze` is one fixed,
  `pointer-events: none` layer at `z-index: 0`, with `.sidebar` and
  `.main-column` above it at `z-index: 1`; and the entrance motion runs only
  inside `prefers-reduced-motion: no-preference`
  (`tests/vyse-look-css.test.ts` holds this).
- **Every extension feeds the Shorts tab, each catalog once.** An addon that is
  on contributes all of its shorts catalogs — its plugins' and its own — and the
  key is the catalog's id within its addon, never the retyped type: a plugin's
  catalog is retyped `shorts` on purpose, so a key with the type listed the same
  row twice (`tests/radio-shorts-sources.test.ts` holds this).
- **A smart group is the words, not the label.** The same label replaces the
  group's keywords rather than adding a second chip, and the same stream is
  listed once however many lists it is in (favourites first;
  `tests/live-smart-channels.test.ts` holds this).
- **A listing behind a browser check opens in the browser.** Z-Library and
  WeLib cannot be read by an HTTP fetch, so the view says so and hands the
  listing over rather than showing an empty file list
  (`tests/book-sources.test.ts` holds this).
- **A heat map is data, never a guess.** The brightest window is "Most
  replayed"; a flat map (under 0.05) has none, and a bar joins equal neighbours
  rather than drawing a sliver per window
  (`tests/youtube-heat.test.ts` holds this).
- **A resumed task fetches only what is missing.** A slice already finished is
  left out and a part one is trimmed to its offset — a resume that restarts the
  range re-downloads the file (`tests/download-engine.test.ts` holds this).
- **The version is declared in four places** (`package.json`,
  `package-lock.json`, `types.ts` `APP_VERSION`, and `versionName` in
  `android/app/build.gradle`); `tests/version.test.ts` pins them together, so a
  bump that misses one fails `npm run ci`.
