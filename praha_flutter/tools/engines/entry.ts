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
