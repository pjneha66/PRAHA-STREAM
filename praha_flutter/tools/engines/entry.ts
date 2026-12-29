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
