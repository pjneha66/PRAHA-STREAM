// One bundle of the React app's runtime engines for the Flutter app.
//
// Everything here is the original TypeScript from ../../services, bundled
// verbatim (with the shims beside this file standing in for Capacitor and the
// native bridge). The sandbox loads this once and Dart calls the functions on
// globalThis.__PRAHA_ENGINES.
import { FILM_SOURCES, type FilmQuery, type FoundStream } from '../../../services/filmSources';
import { findPlayTorrioStreams } from '../../../services/playtorrioScrapers';
import * as Sanka from '../../../services/sankaService';
import { MangaService } from '../../../services/mangaService';
import { extraKotatsuProviders } from '../../../services/kotatsuMangaService';
import { webtoonsCatalog, webtoonsChapters, webtoonsPages } from '../../../services/webtoonsMangaService';
import * as Flow from '../../../services/flowService';
import { fetchYoutubeDetail, resolveChannelId, FLOW_RADIO, FLOW_SEARCH_SUGGESTIONS } from '../../../services/youtubeService';
import { fetchDislikeStats, fetchSponsorSegments, fetchLyrics } from '../../../services/youtubeExtras';
import { parseHeatMarkers } from '../../../services/youtubeHeat';
import {
  parsePluginRepo,
  parsePluginStreams,
  pluginStreamToResult,
} from '../../../services/jsPlugins';
import { createScraperAdapter, composeScraperScript } from '../../../services/scraperAdapter';
import { createVegaRuntime } from '../../../services/vegaRuntime';
import { assertPublicHttpUrl } from '../../../services/pluginNetwork';
import { pluginFetch } from '../../../services/pluginTransport';
import {
  ruleScraperBrowse,
  ruleScraperCatalogs,
  ruleScraperSearch,
  ruleScraperStreamsFor,
  openRuleTitle,
} from '../../../services/ruleScraper';
import {
  DEFAULT_ECOSYSTEM_REPOS,
  installEcosystemExtensions,
  listEcosystemExtensions,
  removeEcosystemExtension,
  setEcosystemEnabled,
  type EcosystemExtension,
} from '../../../services/ecosystems/store';
import {
  SORA_CATALOGS,
  installSoraModule,
  parseSoraManifest,
  parseSoraRepo,
  saveSoraSetting,
  soraCatalogPage,
  soraChapters,
  soraDetail,
  soraEpisodes,
  soraModuleKind,
  soraNovelText,
  soraPages,
  soraSearch,
  soraSettingsSchema,
  soraStreams,
  validateSora,
} from '../../../services/ecosystems/sora';
import {
  installSkyStreamPackage,
  loadSkyStreamRepo,
  skyStreamHome,
  skyStreamSearch,
  skyStreamStreams,
  unpackSkyArchive,
  validateSkyStream,
} from '../../../services/ecosystems/skystream';
import {
  installZangetsuEntries,
  parseZangetsuRepo,
  validateZangetsu,
  zangetsuDetail,
  zangetsuEpisodes,
  zangetsuHomeRows,
  zangetsuSearch,
  zangetsuStreams,
} from '../../../services/ecosystems/zangetsu';
import {
  anymexCatalog,
  anymexChapters,
  anymexDetail,
  anymexEpisodes,
  anymexPages,
  anymexSearch,
  anymexStreams,
  inspectAnymex,
  installAnymexEntries,
  parseAnymexRepo,
} from '../../../services/ecosystems/anymex';
import { fetchEcosystemScript } from '../../../services/ecosystems/scripts';
import { findEcosystemStreams } from '../../../services/ecosystems/streams';
import {
  ecoMangaCatalog,
  ecoMangaChapters,
  ecoMangaDetail,
  ecoMangaPages,
  ecoNovelChapters,
  ecoNovelSearch,
  ecoNovelText,
  installedReadingExtensions,
} from '../../../services/ecosystems/reading';
import {
  COMIC_BOOK_SITES,
  comicBookSiteUrl,
  isComicDownloadSite,
  listingOpensInBrowser,
  loadComicBookSite,
  loadPublicationFiles,
} from '../../../services/comicBookSites';
import { BookracyService } from '../../../services/bookracyService';
import { imdxService } from '../../../services/imdxService';
import { loadReadingCatalog } from '../../../services/readingCatalogs';
import {
  NOVEL_SOURCES,
  loadNovelChapters as loadBuiltinNovelChapters,
  loadNovelText as loadBuiltinNovelText,
  searchNovels as searchBuiltinNovels,
} from '../../../services/novelService';
import {
  anikuraIds,
  anikuraService,
  animeService,
  seasonsFromEpisodes,
} from '../../../services/animeService';
import axiosShim from './shims/axios';

const g: any = globalThis;

/** Dart's StreamResult shape the orchestrator hands back. */
function foundToStream(found: FoundStream, sourceName: string) {
  const isTorrent = found.type === 'torrent' || Boolean(found.infoHash && !found.url);
  return {
    id: `vysetv:${sourceName}:${found.url || found.infoHash}`,
    url: found.url,
    title: found.description || found.quality || found.server || sourceName,
    sourceName: `${sourceName} · ${found.server}`,
    sourceType: 'scraper',
    quality: found.quality,
    provider: sourceName,
    format: isTorrent ? undefined : found.type === 'hls' ? 'hls' : found.type === 'dash' ? 'dash' : undefined,
    headers: found.headers,
    referer: found.headers?.Referer || found.headers?.referer,
    infoHash: isTorrent ? found.infoHash : undefined,
    seeders: found.seeders,
    size: found.size,
    language: found.audio,
  };
}

async function filmScrape(query: FilmQuery, enabledIds: string[] | null, timeoutMs = 9000) {
  const enabled = (!enabledIds || !enabledIds.length
    ? FILM_SOURCES.filter((source) => {
        if (source.filmsOnly && (query.season === undefined || query.season === null)) return false;
        if (source.showsOnly && (query.season === undefined || query.season === null)) return false;
        if (source.animeOnly && !(query as any).anime) return false;
        return true;
      })
    : FILM_SOURCES.filter((source) => enabledIds.includes(source.id)));

  const failures: Array<{ source: string; message: string }> = [];
  const answers = new Map<string, FoundStream[] | Error>();

  const runOne = async (source: (typeof FILM_SOURCES)[number]) => {
    let timer: any;
    try {
      const timeout = new Promise<never>((_, reject) => {
        timer = setTimeout(() => reject(new Error('timeout')), Math.max(timeoutMs, source.timeoutMs || 0));
      });
      const found = await Promise.race([source.scraper(query, {}), timeout]);
      answers.set(source.id, Array.isArray(found) ? found : []);
    } catch (error: any) {
      answers.set(source.id, error instanceof Error ? error : new Error(String(error && error.message || error)));
    } finally {
      if (timer) clearTimeout(timer);
    }
  };

  const longLane = enabled.filter((source) => (source.timeoutMs || 0) > timeoutMs);
  const wavable = enabled.filter((source) => !longLane.includes(source));
  const queue = wavable.slice();
  const worker = async () => {
    while (queue.length) {
      const source = queue.shift();
      if (source) await runOne(source);
    }
  };
  await Promise.all([...longLane.map(runOne), ...Array.from({ length: Math.min(6, wavable.length) }, worker)]);

  const streams: any[] = [];
  for (const source of enabled) {
    const answer = answers.get(source.id);
    if (answer instanceof Error) failures.push({ source: source.name, message: answer.message || 'failed' });
    else if (Array.isArray(answer)) for (const found of answer) streams.push(foundToStream(found, source.name));
  }
  return { streams, failures };
}

g.__PRAHA_ENGINES = {
  // ── Films and TV ─────────────────────────────────────────────────────────
  filmSources: () =>
    FILM_SOURCES.map((source) => ({
      id: source.id,
      name: source.name,
      note: source.note,
      filmsOnly: source.filmsOnly === true,
      showsOnly: source.showsOnly === true,
      animeOnly: source.animeOnly === true,
      timeoutMs: source.timeoutMs || 0,
    })),
  filmScrape: (query: FilmQuery, enabledIds: string[] | null, timeoutMs?: number) => filmScrape(query, enabledIds, timeoutMs),
  playtorrio: (
    title: string,
    type: 'movie' | 'series',
    tmdbId?: number | string,
    year?: number,
    season?: number,
    episode?: number,
  ) => findPlayTorrioStreams(title, type, tmdbId, year, season, episode),

  // ── YouTube / Flow ───────────────────────────────────────────────────────
  ytHome: () => Flow.flowHome(),
  ytMusicHome: () => Flow.flowMusicHome(),
  ytHomeMirror: () => Flow.flowHomeViaMirror(),
  ytMusicMirror: () => Flow.flowMusicViaMirror(),
  ytSearch: (query: string) => Flow.flowSearch(query),
  ytMusicSearch: (query: string) => Flow.flowMusicSearch(query),
  ytDetail: (videoId: string) => Flow.flowDetail(videoId),
  ytDetailDirect: (videoId: string) => fetchYoutubeDetail(videoId),
  ytChannel: (channel: string) => Flow.flowChannel(channel),
  ytResolveChannel: (input: string) => resolveChannelId(input),
  ytProbeMirrors: () => Flow.probeMirrors(),
  ytMirrors: () => Flow.readMirrors(),
  ytResetCache: () => Flow.resetFlowCache(),
  ytExtras: async (videoId: string) => ({
    dislikes: await fetchDislikeStats(videoId).catch(() => null),
    sponsors: await fetchSponsorSegments(videoId).catch(() => []),
  }),
  ytLyrics: (title: string, channel?: string) => fetchLyrics(title, channel),
  ytParseHeat: (payload: unknown) => parseHeatMarkers(payload),
  ytSuggestions: () => ({ suggestions: FLOW_SEARCH_SUGGESTIONS, radio: FLOW_RADIO }),

  // ── Comics, webtoons and extra manga sources ─────────────────────────────
  sankaSources: () => ({ comic: Sanka.SANKA_COMIC_SOURCES, anime: Sanka.SANKA_ANIME_SOURCES }),
  sankaTitles: (opts: any) =>
    Sanka.fetchSankaTitlesPage(opts?.kind === 'anime' ? 'anime' : 'comic', {
      query: opts?.query || '',
      source: opts?.source,
      feed: opts?.feed === 'popular' ? 'popular' : 'latest',
      page: Number(opts?.page) || 1,
      language: opts?.language || 'all',
      subSource: opts?.subSource,
    }),
  sankaDetail: (opts: any) =>
    Sanka.fetchSankaMangaDetail(
      String(opts?.source || ''),
      String(opts?.slug || ''),
      undefined,
      opts?.detailPath,
      opts?.language || 'all',
      Number(opts?.page) || 1,
    ),
  sankaPages: (opts: any) =>
    Sanka.fetchSankaChapterImages(
      String(opts?.source || ''),
      String(opts?.slug || ''),
      undefined,
      opts?.chapterPath,
      opts?.language || 'all',
    ),
  weebcentralCatalog: async (query: string, page: number) =>
    (query ? await MangaService.searchManga(query, page) : await MangaService.getManga(page)).map((m) => ({
      ...m,
      kotatsuProvider: 'weebcentral',
    })),
  weebcentralDetail: (id: string) => MangaService.getSeriesDetail(id),
  weebcentralChapters: (id: string) => MangaService.getChapters(id),
  weebcentralPages: (chapterId: string) => MangaService.getChapterImages(chapterId),
  webtoonsCatalog: (query: string, page: number) => webtoonsCatalog(query, page),
  webtoonsChapters: (item: any, page: number) => webtoonsChapters(item, page),
  webtoonsPages: (chapter: any) => webtoonsPages(chapter),
  kotatsuProviders: () => Object.keys(extraKotatsuProviders),
  kotatsuCatalog: (provider: 'mangakatana' | 'mangatellers' | 'guyacubari', query: string, page: number) =>
    extraKotatsuProviders[provider].catalog(query, page, 'off'),
  kotatsuChapters: (provider: 'mangakatana' | 'mangatellers' | 'guyacubari', item: any) =>
    extraKotatsuProviders[provider].chapters(item, 'off'),
  kotatsuPages: (provider: 'mangakatana' | 'mangatellers' | 'guyacubari', chapter: any) =>
    extraKotatsuProviders[provider].pages(chapter),
};


// ── Plugin repositories: JS plugins, scraper lists and Vega providers ────────
// The same composition and runtimes the full app uses (jsPlugins,
// scraperAdapter, vegaRuntime, pluginNetwork) driven by the sandbox's http()
// door. Scripts run in this runtime with fetch hidden.

function pluginHttp(url: string, opts: any = {}): Promise<any> {
  return new Promise((resolve, reject) => {
    let safe: string;
    try {
      safe = assertPublicHttpUrl(String(url)).toString();
    } catch (error) {
      reject(error);
      return;
    }
    g.http(safe, {
      method: opts && opts.method ? opts.method : 'GET',
      headers: (opts && opts.headers) || {},
      body: opts && opts.body != null ? (typeof opts.body === 'string' ? opts.body : JSON.stringify(opts.body)) : null,
      timeout: opts && opts.timeout ? opts.timeout : 20000,
    }).then((res: any) => {
      const status = Number(res && res.status) || 0;
      resolve({
        status,
        url: (res && res.url) || safe,
        headers: (res && res.headers) || {},
        text: String(res && res.text != null ? res.text : ''),
        error: res && res.error,
      });
    }, (error: any) => resolve({ status: 0, url: safe, headers: {}, text: '', error: String(error && error.message || error) }));
  });
}

const PLUGIN_GLOBALS = [
  'getStreams', '__scraperCatalog', '__scraperMeta', '__vegaCatalog', '__vegaMeta', '__vyseDescribe',
  '__scrapers', '__vega', 'module', 'exports', '__pluginExports',
];

function clearPluginGlobals() {
  for (const name of PLUGIN_GLOBALS) {
    try { delete g[name]; } catch (_) { /* ignore */ }
  }
}

async function fetchScriptText(url: string): Promise<string> {
  const res = await pluginHttp(url, { timeout: 20000 });
  if (!res.status) throw new Error(res.error || `Could not download ${url}.`);
  if (res.status === 404) throw new Error(`That script is missing (404): ${url}`);
  if (res.status < 200 || res.status >= 300) throw new Error(`The script's server answered ${res.status}: ${url}`);
  if (res.text.length > 512 * 1024) throw new Error('That script is larger than 512 KB, so it was not run.');
  return res.text;
}

async function composePluginCode(plugin: any, suppliedCode?: string): Promise<{ code: string; kind: string }> {
  if (suppliedCode) return { code: suppliedCode, kind: plugin && plugin.vega ? 'vega' : plugin && plugin.scraper ? 'scraper' : 'plugin' };
  if (plugin.vega) {
    const distUrl = String(plugin.url || '').replace(/\/+$/, '');
    const value = distUrl.slice(distUrl.lastIndexOf('/') + 1);
    const base = distUrl.slice(0, distUrl.length - `/dist/${value}`.length);
    const modules = ['posts', 'meta', 'stream', 'episodes', 'catalog'];
    const codes = await Promise.all(modules.map(async (module) => {
      try {
        return await fetchScriptText(`${distUrl}/${module}.js`);
      } catch (error) {
        if (module === 'episodes' || module === 'catalog') return null;
        throw error;
      }
    }));
    const parts = [
      `// @vega-provider ${value}`,
      `// @vega-version ${plugin.version || ''}`,
      `__vega.source(${JSON.stringify(base)}, ${JSON.stringify(value)});`,
    ];
    modules.forEach((module, index) => {
      const code = codes[index];
      if (code == null) return;
      parts.push(
        `__vega.module(${JSON.stringify(module)}, function (exports, module, require, __awaiter, providerGlobal) {`,
        code,
        '});',
      );
    });
    parts.push(
      'globalThis.__vegaCatalog = function (q) { return __vega.catalog(q); };',
      'globalThis.__vegaMeta = function (q) { return __vega.meta(q); };',
      'globalThis.__vyseDescribe = function () { return __vega.describe(); };',
    );
    return { code: parts.join('\n'), kind: 'vega' };
  }
  const code = await fetchScriptText(String(plugin.url || ''));
  if (plugin.scraper) {
    return { code: composeScraperScript(plugin.id, plugin.version || '', code), kind: 'scraper' };
  }
  return { code, kind: 'plugin' };
}

function pluginRequire(name: string): any {
  if (name === 'cheerio' || name === 'cheerio-without-node-native' || name === 'react-native-cheerio') return g.cheerio;
  if (name === 'crypto-js') return g.CryptoJS;
  if (name === 'axios') return axiosShim;
  throw new Error(`Cannot find module '${name}'`);
}

async function runPluginJob(plugin: any, composed: { code: string; kind: string }, query: any, entry?: string, args?: any) {
  clearPluginGlobals();
  const previousFetch = g.fetch;
  const previousXhr = g.XMLHttpRequest;
  const previousSocket = g.WebSocket;
  g.fetch = undefined;
  g.XMLHttpRequest = undefined;
  g.WebSocket = undefined;
  try {
    if (composed.kind === 'scraper') g.__scrapers = createScraperAdapter(g);
    if (composed.kind === 'vega') {
      const runtime = createVegaRuntime(pluginHttp as any, axiosShim as any, g.cheerio);
      g.__vega = {
        source: runtime.source,
        module: runtime.module,
        catalog: runtime.catalog,
        meta: runtime.meta,
        describe: runtime.describe,
      };
    }
    const moduleObj = { exports: {} as any };
    const factory = new Function(
      'module', 'exports', 'require',
      `${composed.code}\n;return { exported: module.exports, localGetStreams: typeof getStreams === 'function' ? getStreams : undefined, local: function (name) { var fn = globalThis[name]; return typeof fn === 'function' ? fn : undefined; } };`,
    );
    const context = factory(moduleObj, moduleObj.exports, pluginRequire);
    const exported = (context && context.exported) || {};
    if (entry) {
      const fn = (typeof exported[entry] === 'function' ? exported[entry] : undefined) || (context && context.local ? context.local(entry) : undefined);
      if (typeof fn !== 'function') throw new Error(`This plugin has no ${entry}().`);
      const callArgs = Array.isArray(args) ? args : [query];
      const value = await fn.apply(exported, callArgs);
      return { ok: true, value: value == null ? null : JSON.parse(JSON.stringify(value)) };
    }
    const getStreams = exported.getStreams || (context && context.localGetStreams) || g.getStreams;
    if (typeof getStreams !== 'function') throw new Error('This plugin does not define getStreams().');
    const raw = parsePluginStreams(await getStreams(query));
    const streams = raw.map((stream, index) => pluginStreamToResult(stream, plugin, index));
    return { ok: true, streams, raw };
  } catch (error: any) {
    return { ok: false, error: String((error && error.message) || error), streams: [], raw: [] };
  } finally {
    g.fetch = previousFetch;
    g.XMLHttpRequest = previousXhr;
    g.WebSocket = previousSocket;
    clearPluginGlobals();
  }
}

g.__PRAHA_ENGINES.pluginFetchRepo = async (rawUrl: string) => {
  const url = assertPublicHttpUrl(String(rawUrl || '').trim()).toString();
  const res = await pluginHttp(url, { timeout: 20000, headers: { Accept: 'application/json, text/plain, */*' } });
  if (!res.status) throw new Error(res.error || `Could not reach ${url}.`);
  if (res.status < 200 || res.status >= 300) throw new Error(`That repository's server answered ${res.status}.`);
  if (res.text.length > 2 * 1024 * 1024) throw new Error('That repository file is too large to be a plugin list.');
  return parsePluginRepo(res.text, url);
};

g.__PRAHA_ENGINES.pluginRun = async (plugin: any, query: any, entry?: string, args?: any, suppliedCode?: string) => {
  try {
    const composed = await composePluginCode(plugin, suppliedCode);
    return await runPluginJob(plugin, composed, query, entry, args);
  } catch (error: any) {
    return { ok: false, error: String((error && error.message) || error), streams: [], raw: [] };
  }
};

// ── Rule scrapers: JSON-rule sources (Hikari's UniversalScraper rules) ───────
// The same module the Extensions tab uses: catalogs, browse, search and the
// title -> streams flow, with the config handed in from Dart's store.

g.__PRAHA_ENGINES.ruleCatalogs = (config: any) => ruleScraperCatalogs(config);
g.__PRAHA_ENGINES.ruleBrowse = (config: any, catalogId: string, page?: number) =>
  ruleScraperBrowse(config, String(catalogId || ''), Number(page) || 1);
g.__PRAHA_ENGINES.ruleSearch = (config: any, query: string, page?: number) =>
  ruleScraperSearch(config, String(query || ''), Number(page) || 1);
g.__PRAHA_ENGINES.ruleOpen = (config: any, media: any) => openRuleTitle(config, media);
g.__PRAHA_ENGINES.ruleStreams = (title: any, season?: number, episode?: number) =>
  ruleScraperStreamsFor(title, season, episode);

// ── Extension ecosystems: Sora, SkyStream, Zangetsu and AnymeX ──────────────

async function ecoFetchText(url: string): Promise<string> {
  const answer = await pluginFetch(url, { timeout: 20000 });
  if (answer.status === 0) throw new Error(answer.error || `Could not download ${url}.`);
  if (answer.status < 200 || answer.status >= 300) {
    throw new Error(`The server answered ${answer.status}: ${url}`);
  }
  return answer.text;
}

/** The infos the panel lists: each entry keeps the repo record install needs. */
function ecoListings(parsed: any[], kind: 'sora-manifest' | 'skystream' | 'zangetsu' | 'anymex'): any[] {
  return parsed.map((entry) => {
    if (kind === 'skystream') {
      return { key: `skystream:${entry.id}`, name: entry.name, description: entry.description || 'SkyStream plugin', entry };
    }
    if (kind === 'sora-manifest') {
      return { key: `sora-manifest:${entry.manifestUrl}`, name: entry.name, description: entry.description, entry };
    }
    if (kind === 'zangetsu') {
      return {
        key: `zangetsu:${entry.id}`,
        name: entry.name,
        description: entry.type ? `${entry.type}${entry.lang ? ` · ${entry.lang}` : ''}` : 'Zangetsu provider',
        entry,
      };
    }
    return {
      key: `anymex${entry.isManga ? 'm' : ''}:${entry.id}`,
      name: entry.name,
      description: `${entry.isManga ? 'Manga' : 'Anime'}${entry.lang ? ` · ${entry.lang}` : ''}`,
      entry,
    };
  });
}

g.__PRAHA_ENGINES.ecoDefaults = () => DEFAULT_ECOSYSTEM_REPOS;
g.__PRAHA_ENGINES.ecoList = () => listEcosystemExtensions();
g.__PRAHA_ENGINES.ecoSetEnabled = (key: string, enabled: boolean) =>
  setEcosystemEnabled(String(key || ''), Boolean(enabled));
g.__PRAHA_ENGINES.ecoRemove = (key: string) => removeEcosystemExtension(String(key || ''));

g.__PRAHA_ENGINES.ecoLoadRepo = async (rawUrl: string) => {
  const url = String(rawUrl || '').trim();
  const text = await ecoFetchText(url);
  // Each ecosystem's own parser; whatever it lists becomes install cards.
  if (url.includes('skystream') || url.endsWith('repo.json')) {
    try {
      const entries = await loadSkyStreamRepo(text, url, ecoFetchText);
      return { ecosystem: 'skystream', listings: ecoListings(entries as any[], 'skystream') };
    } catch (_) {
      // Not a SkyStream repo: try the others.
    }
  }
  try {
    const entries = parseSoraRepo(text, url);
    return { ecosystem: 'sora', listings: ecoListings(entries as any[], 'sora-manifest') };
  } catch (_) {
    // Not a Sora repo.
  }
  try {
    const entries = parseZangetsuRepo(text, url);
    return { ecosystem: 'zangetsu', listings: ecoListings(entries as any[], 'zangetsu') };
  } catch (_) {
    // Not a Zangetsu repo.
  }
  const entries = parseAnymexRepo(text, url);
  return { ecosystem: 'anymex', listings: ecoListings(entries as any[], 'anymex') };
};

g.__PRAHA_ENGINES.ecoInstall = async (ecosystem: string, repoUrl: string, entry: any) => {
  try {
    if (ecosystem === 'skystream') {
      const answer = await pluginFetch(entry.url, { timeout: 30000 });
      if (answer.status !== 200) throw new Error(`Could not download the .sky package (${answer.status}).`);
      // A binary answer is one char per byte (latin-1), so the archive's bytes
      // are recovered exactly as sent.
      const latin = String(answer.text || '');
      const bytes = new Uint8Array(latin.length);
      for (let i = 0; i < latin.length; i++) bytes[i] = latin.charCodeAt(i) & 0xff;
      const unpacked = await unpackSkyArchive(bytes);
      const entries = installSkyStreamPackage(unpacked.manifest, entry.url, repoUrl, false);
      const [installedEntry] = entries;
      const check = await validateSkyStream(installedEntry);
      if (!check.ok) throw new Error(`Not a valid SkyStream extension: ${check.error}`);
      installEcosystemExtensions(entries);
      return { ok: true, entries };
    }
    if (ecosystem === 'sora') {
      const manifestText = await ecoFetchText(entry.manifestUrl);
      const manifest = parseSoraManifest(manifestText);
      const kind = soraModuleKind(manifest.type);
      if (!kind) throw new Error(`"${manifest.sourceName}" is not a Sora module (type "${manifest.type}")`);
      const extension = installSoraModule(
        { ...manifest, nsfw: manifest.nsfw || entry.nsfw },
        manifest.scriptUrl,
        entry.manifestUrl,
        false,
      );
      const check = await validateSora(extension, kind);
      if (!check.ok) throw new Error(`Not a valid Sora module: ${check.error}`);
      installEcosystemExtensions([extension]);
      return { ok: true, entries: [extension] };
    }
    if (ecosystem === 'zangetsu') {
      const [installedEntry] = installZangetsuEntries([entry], repoUrl, false);
      const check = await validateZangetsu(installedEntry);
      if (!check.ok) throw new Error(`Not a valid Zangetsu provider: ${check.error}`);
      installEcosystemExtensions([installedEntry]);
      return { ok: true, entries: [installedEntry] };
    }
    const script = await fetchEcosystemScript(entry.url);
    if (!script.includes('DefaultExtension') || !script.includes('MProvider')) {
      throw new Error('This extension is Dart-only and needs the Mangayomi app — PRAHA runs JavaScript Anymex modules only.');
    }
    const [installedEntry] = installAnymexEntries([entry], repoUrl, false);
    const probe = await inspectAnymex(installedEntry);
    if (!probe.ok) throw new Error(`Not a valid AnymeX extension: ${probe.error}`);
    installEcosystemExtensions([installedEntry]);
    return { ok: true, entries: [installedEntry] };
  } catch (error: any) {
    return { ok: false, error: String((error && error.message) || error) };
  }
};

g.__PRAHA_ENGINES.ecoBrowseRows = async (extension: EcosystemExtension) => {
  if (extension.ecosystem === 'zangetsu') return zangetsuHomeRows(extension);
  if (extension.ecosystem === 'skystream') return skyStreamHome(extension);
  if (extension.ecosystem === 'sora') {
    // A Sora module has no browse endpoint: page 1 of each seeded row.
    const catalogs = extension.kind === 'series' ? ['browse', 'popular', 'series'] : ['browse', 'movies'];
    const pages = await Promise.all(catalogs.map(async (catalogId) => ({
      title: catalogId === 'browse' ? 'Browse' : catalogId === 'popular' ? 'Popular' : catalogId === 'series' ? 'Series' : 'Movies',
      items: await soraCatalogPage(extension, catalogId, 1),
    })));
    return pages.filter((row) => row.items.length);
  }
  const popular = await anymexCatalog(extension, 'popular');
  const latest = await anymexCatalog(extension, 'latest');
  return [
    { title: 'Popular', items: popular },
    { title: 'Latest', items: latest },
  ].filter((row) => row.items.length);
};

g.__PRAHA_ENGINES.ecoSearch = async (extension: EcosystemExtension, query: string, page?: number) => {
  const term = String(query || '').trim();
  if (!term) return [];
  if (extension.ecosystem === 'sora') return soraSearch(extension, term, Number(page) || 1);
  if (extension.ecosystem === 'skystream') return skyStreamSearch(extension, term);
  if (extension.ecosystem === 'zangetsu') return zangetsuSearch(extension, term, Number(page) || 1);
  return anymexSearch(extension, term, Number(page) || 1);
};

g.__PRAHA_ENGINES.ecoStreams = (extension: EcosystemExtension, query: any) =>
  findEcosystemStreams(extension, query || {});

g.__PRAHA_ENGINES.ecoEpisodes = (extension: EcosystemExtension, ownId: string) => {
  const id = String(ownId || '');
  if (extension.ecosystem === 'sora') return soraEpisodes(extension, id);
  if (extension.ecosystem === 'zangetsu') return zangetsuEpisodes(extension, id);
  if (extension.ecosystem === 'anymex') return anymexEpisodes(extension, id);
  return Promise.resolve([]);
};

g.__PRAHA_ENGINES.ecoDetail = (extension: EcosystemExtension, ownId: string, known?: any) => {
  const id = String(ownId || '');
  if (extension.ecosystem === 'sora') return soraDetail(extension, id, known);
  if (extension.ecosystem === 'zangetsu') return zangetsuDetail(extension, id, known);
  if (extension.ecosystem === 'anymex') return anymexDetail(extension, id, known);
  return Promise.resolve(known ?? null);
};

g.__PRAHA_ENGINES.ecoStreamsByEpisode = (extension: EcosystemExtension, episodeId: string) => {
  const id = String(episodeId || '');
  if (extension.ecosystem === 'sora') return soraStreams(extension, id);
  if (extension.ecosystem === 'skystream') return skyStreamStreams(extension, id, null, null);
  if (extension.ecosystem === 'zangetsu') return zangetsuStreams(extension, id);
  return anymexStreams(extension, id);
};

g.__PRAHA_ENGINES.ecoSettingsSchema = (extension: EcosystemExtension) => soraSettingsSchema(extension);
g.__PRAHA_ENGINES.ecoSaveSetting = (extension: EcosystemExtension, field: any, value: any) =>
  saveSoraSetting(extension, field, value);

// Reading facades (manga and novel ecosystems)
g.__PRAHA_ENGINES.ecoReadingList = (kind: 'manga' | 'novel', mode?: string) =>
  installedReadingExtensions(kind, mode as any);
g.__PRAHA_ENGINES.ecoMangaCatalog = (extension: EcosystemExtension, query: string, page?: number) =>
  ecoMangaCatalog(extension, String(query || ''), Number(page) || 1);
g.__PRAHA_ENGINES.ecoMangaDetail = (extension: EcosystemExtension, item: any) => ecoMangaDetail(extension, item);
g.__PRAHA_ENGINES.ecoMangaChapters = (extension: EcosystemExtension, item: any) => ecoMangaChapters(extension, item);
g.__PRAHA_ENGINES.ecoMangaPages = (extension: EcosystemExtension, item: any, chapter: any) =>
  ecoMangaPages(extension, item, chapter);
g.__PRAHA_ENGINES.ecoNovelSearch = (extension: EcosystemExtension, query: string, page?: number) =>
  ecoNovelSearch(extension, String(query || ''), Number(page) || 1);
g.__PRAHA_ENGINES.ecoNovelChapters = (extension: EcosystemExtension, ownId: string) =>
  ecoNovelChapters(extension, String(ownId || ''));
g.__PRAHA_ENGINES.ecoNovelText = (extension: EcosystemExtension, chapterId: string) =>
  ecoNovelText(extension, String(chapterId || ''));

// Direct manga chapter calls some screens need (Sora/AnymeX by extension)
g.__PRAHA_ENGINES.ecoRawChapters = (extension: EcosystemExtension, ownId: string) =>
  extension.ecosystem === 'anymex' ? anymexChapters(extension, String(ownId || '')) : soraChapters(extension, String(ownId || ''));
g.__PRAHA_ENGINES.ecoRawPages = (extension: EcosystemExtension, ownId: string, chapterId: string) =>
  extension.ecosystem === 'anymex' ? anymexPages(extension, String(ownId || ''), String(chapterId || '')) : soraPages(extension, String(chapterId || ''));
g.__PRAHA_ENGINES.ecoNovelRawText = (extension: EcosystemExtension, chapterId: string) =>
  soraNovelText(extension, String(chapterId || ''));

// ── Book sites (Anna's Archive, WeLib, Z-Library, OceanofPDF, Comics-All, GetComics)
g.__PRAHA_ENGINES.bookSites = () => Object.fromEntries(
  Object.entries(COMIC_BOOK_SITES).map(([id, site]) => [id, {
    id,
    label: site.label,
    origin: site.origin,
    browser: listingOpensInBrowser(id as any),
    download: isComicDownloadSite(id as any),
  }]),
);
g.__PRAHA_ENGINES.bookSiteUrl = (source: any, query: string, language?: string, page?: number, books?: boolean) =>
  comicBookSiteUrl(source, String(query || ''), (language || 'all') as any, Number(page) || 1, Boolean(books));
g.__PRAHA_ENGINES.bookSiteSearch = (source: any, query: string, language?: string, page?: number, books?: boolean) =>
  loadComicBookSite(source, String(query || ''), (language || 'all') as any, Number(page) || 1, Boolean(books));
g.__PRAHA_ENGINES.bookSiteFiles = (source: any, url: string) => loadPublicationFiles(source, String(url || ''));

// ── Bookracy (the third Books source beside Open Library and archive.org) ────
g.__PRAHA_ENGINES.bookracySearch = (query: string, page?: number, limit?: number, lang?: string) =>
  BookracyService.search(String(query || ''), Number(page) || 1, Number(limit) || 24, lang || 'en');
g.__PRAHA_ENGINES.bookracyFeatured = (lang?: string) => BookracyService.featuredCategories(lang || 'en');

// ── IMDx / Tiffara metadata (optional, additive to TMDB) ─────────────────────
g.__PRAHA_ENGINES.imdxSearch = (query: string, settings?: any) =>
  imdxService.search(String(query || ''), settings || {});
g.__PRAHA_ENGINES.imdxList = (settings?: any, types?: string[], sortBy?: string) =>
  imdxService.list(settings || {}, Array.isArray(types) && types.length ? (types as any) : ['MOVIE', 'TV_SERIES'], sortBy || 'SORT_BY_POPULARITY');
g.__PRAHA_ENGINES.imdxVerify = (settings?: any) => imdxService.verify(settings || {});
g.__PRAHA_ENGINES.imdxEnrich = (media: any, settings?: any) => imdxService.enrich(media, settings || {});
g.__PRAHA_ENGINES.imdxTitle = (imdbId: string, settings?: any) => imdxService.getTitle(String(imdbId || ''), settings || {});
g.__PRAHA_ENGINES.imdxSeasons = (imdbId: string, settings?: any) => imdxService.getSeasons(String(imdbId || ''), settings || {});
g.__PRAHA_ENGINES.imdxEpisodes = (imdbId: string, settings?: any) => imdxService.getEpisodes(String(imdbId || ''), settings || {});

// ── Reading source directories (Kotatsu / LNReader / IReader indexes) ────────
g.__PRAHA_ENGINES.readingCatalog = (repository: 'kotatsu' | 'lnreader' | 'ireader') =>
  loadReadingCatalog(repository);

// ── Anime: AniCore catalogue and Anikura episode discussion ──────────────────
g.__PRAHA_ENGINES.animeBrowse = (options: any) => animeService.browse(options || {});
g.__PRAHA_ENGINES.animeDetail = (slug: string) => animeService.getAnime(String(slug || ''));
g.__PRAHA_ENGINES.animeEpisodes = (slug: string, pages?: number) =>
  animeService.getEpisodes(String(slug || ''), Number(pages) || 3);
g.__PRAHA_ENGINES.animeCharacters = (slug: string, limit?: number) =>
  animeService.getCharacters(String(slug || ''), Number(limit) || 10);
g.__PRAHA_ENGINES.animeRecommendations = (slug: string, limit?: number) =>
  animeService.getRecommendations(String(slug || ''), Number(limit) || 12);
g.__PRAHA_ENGINES.animeEnrich = (item: any) => animeService.enrich(item);
g.__PRAHA_ENGINES.animeFind = (item: any) => animeService.findForMedia(item);
g.__PRAHA_ENGINES.animeSeasons = (slug: string, episodes: any) =>
  seasonsFromEpisodes(String(slug || ''), Array.isArray(episodes) ? episodes : []);
g.__PRAHA_ENGINES.anikuraIds = (item: any) => anikuraIds(item);
g.__PRAHA_ENGINES.anikuraCatalog = (ids: any) => anikuraService.getCatalog(ids || {});
g.__PRAHA_ENGINES.anikuraComments = (ids: any, episode: number, options?: any) =>
  anikuraService.getComments(ids || {}, Number(episode) || 1, options || {});

// ── Built-in novel readers (ReadNovelFull, The Wandering Inn, Standard Ebooks, Novgo)
g.__PRAHA_ENGINES.novelBuiltins = () => NOVEL_SOURCES;
g.__PRAHA_ENGINES.novelBuiltinSearch = (source: string, query: string, page?: number) =>
  searchBuiltinNovels(source as any, String(query || ''), Number(page) || 1);
g.__PRAHA_ENGINES.novelBuiltinChapters = (novel: any, page?: number) =>
  loadBuiltinNovelChapters(novel, Number(page) || 1);
g.__PRAHA_ENGINES.novelBuiltinText = (chapter: any) => loadBuiltinNovelText(chapter);
