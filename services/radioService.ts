import { nativeFetchText } from './androidBridge';

/**
 * Internet radio, ported from VyseTV's `lib/data/radio/radio_service.dart`.
 *
 * Two directories feed it: SomaFM's curated, ad-free channels, and Radio
 * Browser's community directory (with its four public mirrors asked in turn,
 * because one being down is routine). The categories below are VyseTV's, with
 * the same Radio Browser queries behind each, so the same stations come back.
 *
 * Everything here is pure data or a parser until `browseRadio`/`searchRadio`
 * ask the network: the parsers are exported so the shape they produce can be
 * pinned by tests instead of by a live request.
 */

export type RadioCategory =
  | 'featured'
  | 'somafm'
  | 'anime'
  | 'lofi'
  | 'synthwave'
  | 'jazz'
  | 'electronic'
  | 'rock'
  | 'classical'
  | 'news'
  | 'top'
  | 'favorites'
  | 'recents'
  | 'custom';

/** The browse rail, in the order VyseTV shows it. */
export const RADIO_CATEGORIES: Array<{ id: RadioCategory; label: string }> = [
  { id: 'featured', label: 'Featured' },
  { id: 'somafm', label: 'SomaFM' },
  { id: 'anime', label: 'Anime & J-Pop' },
  { id: 'lofi', label: 'Lo-Fi & Chill' },
  { id: 'synthwave', label: 'Synthwave' },
  { id: 'jazz', label: 'Jazz' },
  { id: 'electronic', label: 'Electronic' },
  { id: 'rock', label: 'Rock & Metal' },
  { id: 'classical', label: 'Classical' },
  { id: 'news', label: 'News & Talk' },
  { id: 'top', label: 'World Top' },
  { id: 'favorites', label: 'Favorites' },
  { id: 'recents', label: 'Recent' },
  { id: 'custom', label: 'My Streams' },
];

export interface RadioStation {
  /** `somafm:<channel>` or `rb:<uuid>`. */
  id: string;
  name: string;
  streamUrl: string;
  /** A `.pls`/`.m3u` to resolve when `streamUrl` is not a direct stream. */
  playlistUrl?: string;
  logoUrl?: string;
  genre: string;
  tags: string[];
  country: string;
  countryCode: string;
  codec: string;
  bitrate: number;
  listeners?: number;
  votes?: number;
  homepage?: string;
  nowPlaying?: string;
  description?: string;
  source: 'somafm' | 'radiobrowser' | 'custom';
  /** Radio Browser's own id, needed for its click count. */
  stationUuid?: string;
}

const USER_AGENT = 'PRAHA-STREAM/1.0 (https://github.com/pjneha66/PRAHA-STREAM)';

/** Radio Browser's public mirrors, asked in this order until one answers. */
export const RADIO_BROWSER_HOSTS = [
  'de1.api.radio-browser.info',
  'fr1.api.radio-browser.info',
  'at1.api.radio-browser.info',
  'all.api.radio-browser.info',
];

export const SOMAFM_CHANNELS_URL = 'https://api.somafm.com/channels.json';
const CACHE_TTL_MS = 10 * 60 * 1000;

const RB_VOTED = (tag: string, limit: number) =>
  `/json/stations/${tag === '' ? 'topvote' : `bytagexact/${tag}`}?order=votes&reverse=true&hidebroken=true&limit=${limit}`;

/**
 * What one category asks for. `soma` names SomaFM channels to lead with (the
 * ones that actually fit the category — SomaFM has no jazz *tag*, so the
 * channel ids are listed), and `rb` the Radio Browser queries, in order.
 */
const CATEGORY_RECIPES: Record<
  Exclude<RadioCategory, 'featured' | 'favorites' | 'recents' | 'custom'>,
  { soma?: string[]; rb: string[] }
> = {
  somafm: { rb: [] },
  anime: { rb: ['/json/stations/bytagexact/anime?order=votes&reverse=true&hidebroken=true&limit=45', '/json/stations/bytagexact/jpop?order=votes&reverse=true&hidebroken=true&limit=25'] },
  lofi: {
    soma: ['groovesalad', 'gsclassic', 'dronezone', 'lush', 'spacestation', 'vaporwaves', 'chillits'],
    rb: ['/json/stations/bytag/lofi?order=votes&reverse=true&hidebroken=true&limit=40', '/json/stations/bytagexact/chillout?order=votes&reverse=true&hidebroken=true&limit=30'],
  },
  synthwave: {
    soma: ['defcon', 'vaporwaves', 'thetrip', 'synphaera'],
    rb: ['/json/stations/bytag/synthwave?order=votes&reverse=true&hidebroken=true&limit=50'],
  },
  jazz: {
    soma: ['sonicuniverse', 'secretagent', 'illstreet'],
    rb: [RB_VOTED('jazz', 50)],
  },
  electronic: {
    soma: ['cliqhop', 'beatblender', 'dubstep', 'thetrip', 'fluid'],
    rb: [RB_VOTED('electronic', 50)],
  },
  rock: {
    soma: ['metal', 'bagel', 'indiepop', 'u80s'],
    rb: [RB_VOTED('rock', 50)],
  },
  classical: { rb: [RB_VOTED('classical', 50)] },
  news: { rb: [RB_VOTED('news', 50)] },
  top: { rb: ['/json/stations/topvote?limit=75&hidebroken=true'] },
};

const cache = new Map<string, { at: number; items: RadioStation[] }>();
const resolvedCache = new Map<string, string>();

const headers = () => ({ 'User-Agent': USER_AGENT, Accept: 'application/json' });

/** True for a station *playlist*; `.m3u8` is HLS and plays as it is. */
export function isPlaylistUrl(url: string): boolean {
  const path = (url || '').toLowerCase().split('?')[0];
  return path.endsWith('.pls') || path.endsWith('.m3u');
}

/** Every stream URL in a `.pls` or `.m3u` body, in file order. */
export function parsePlaylistUrls(body: string): string[] {
  const pls: Array<[number, string]> = [];
  const m3u: string[] = [];
  for (const raw of (body || '').split(/\r?\n/)) {
    const line = raw.trim();
    if (!line) continue;
    const match = line.match(/^file(\d+)\s*=\s*(https?:\/\/\S+)/i);
    if (match) {
      pls.push([Number(match[1]) || 999, match[2].trim()]);
      continue;
    }
    if (!line.startsWith('#') && /^https?:\/\//i.test(line)) m3u.push(line);
  }
  if (pls.length) return pls.sort((a, b) => a[0] - b[0]).map(([, url]) => url);
  return m3u;
}

/** HTTPS first, so Android's cleartext limit never blocks a station. */
export function pickBestStream(urls: string[]): string | null {
  if (!urls.length) return null;
  return urls.find((url) => url.startsWith('https://')) ?? urls[0];
}

/** Drops the same station listed twice, and the same stream under two names. */
export function dedupeStations(stations: RadioStation[]): RadioStation[] {
  const seenIds = new Set<string>();
  const seenUrls = new Set<string>();
  const out: RadioStation[] = [];
  for (const station of stations) {
    if (seenIds.has(station.id)) continue;
    seenIds.add(station.id);
    const url = station.streamUrl.trim().toLowerCase().replace(/\/+$/, '');
    if (url && seenUrls.has(url)) continue;
    if (url) seenUrls.add(url);
    out.push(station);
  }
  return out;
}

interface SomaPlaylist { url?: string; format?: string; quality?: string }

/** SomaFM's `channels.json`, one station per channel, loudest first. */
export function parseSomafmJson(body: string): RadioStation[] {
  let decoded: unknown;
  try {
    decoded = JSON.parse(body);
  } catch {
    return [];
  }
  const channels = (decoded as { channels?: unknown })?.channels;
  if (!Array.isArray(channels)) return [];

  const out: RadioStation[] = [];
  for (const item of channels as Array<Record<string, unknown>>) {
    if (!item || typeof item !== 'object') continue;
    const id = String(item.id ?? '').trim();
    const title = String(item.title ?? '').trim();
    if (!id || !title) continue;

    let bestUrl: string | undefined;
    let bestScore = -1;
    let codec = 'mp3';
    let bitrate = 128;
    for (const raw of (Array.isArray(item.playlists) ? item.playlists : []) as SomaPlaylist[]) {
      const url = String(raw?.url ?? '').trim();
      if (!url) continue;
      const format = String(raw?.format ?? '').toLowerCase();
      const quality = String(raw?.quality ?? '').toLowerCase();
      // SomaFM's `/nossl/` links are plain HTTP; the `.pls` serves HTTPS.
      const isSsl = url.startsWith('https://') && !url.includes('/nossl/');
      let score = isSsl ? 100 : 0;
      if (quality === 'highest') score += 30;
      else if (quality === 'high') score += 20;
      else if (quality === 'low') score += 5;
      if (format === 'mp3') score += 15;
      else if (format === 'aac') score += 12;
      else if (format === 'aacp') score += 6;
      if (score > bestScore) {
        bestScore = score;
        bestUrl = url;
        codec = format || 'mp3';
        bitrate = quality === 'highest' && format === 'mp3' ? 256 : format === 'aac' && quality === 'highest' ? 130 : 128;
      }
    }

    const genreRaw = String(item.genre ?? '').trim();
    const art = String(item.xlimage ?? item.largeimage ?? item.image ?? '').trim();
    out.push({
      id: `somafm:${id}`,
      name: `SomaFM: ${title}`,
      streamUrl: `https://ice1.somafm.com/${id}-128-mp3`,
      playlistUrl: bestUrl ?? `https://somafm.com/${id}.pls`,
      logoUrl: art || undefined,
      genre: genreRaw ? genreRaw.replace(/\|/g, ' · ') : 'Ambient · Electronic',
      tags: genreRaw.split('|').map((tag) => tag.trim()).filter(Boolean),
      country: 'United States',
      countryCode: 'US',
      codec,
      bitrate,
      listeners: Number(item.listeners ?? 0) || 0,
      homepage: `https://somafm.com/${id}/`,
      nowPlaying: String(item.lastPlaying ?? '').trim() || undefined,
      description: String(item.description ?? '').trim() || undefined,
      source: 'somafm',
    });
  }
  return out.sort((a, b) => (b.listeners ?? 0) - (a.listeners ?? 0));
}

/** Radio Browser's station list. Broken stations (`lastcheckok: 0`) are dropped. */
export function parseRadioBrowserJson(body: string): RadioStation[] {
  let decoded: unknown;
  try {
    decoded = JSON.parse(body);
  } catch {
    return [];
  }
  if (!Array.isArray(decoded)) return [];

  const out: RadioStation[] = [];
  for (const item of decoded as Array<Record<string, unknown>>) {
    if (!item || typeof item !== 'object') continue;
    const uuid = String(item.stationuuid ?? '').trim();
    const name = String(item.name ?? '').trim();
    const resolved = String(item.url_resolved ?? '').trim();
    const raw = String(item.url ?? '').trim();
    const streamUrl = resolved || raw;
    if (!name || !streamUrl) continue;
    if (Number(item.lastcheckok ?? 1) === 0) continue;

    const tags = String(item.tags ?? '').split(',').map((tag) => tag.trim()).filter(Boolean);
    const favicon = String(item.favicon ?? '').trim();
    const playlistUrl = isPlaylistUrl(streamUrl) ? streamUrl : isPlaylistUrl(raw) ? raw : undefined;
    out.push({
      id: uuid ? `rb:${uuid}` : `rb:${name.toLowerCase().replace(/[^a-z0-9]+/g, '-')}`,
      name,
      streamUrl,
      playlistUrl,
      logoUrl: favicon.startsWith('http') ? favicon : undefined,
      genre: tags.length ? tags.slice(0, 2).join(' · ') : 'Internet Radio',
      tags,
      country: String(item.country ?? '').trim(),
      countryCode: String(item.countrycode ?? '').trim(),
      codec: String(item.codec ?? '').trim(),
      bitrate: Number(item.bitrate ?? 0) || 0,
      votes: Number(item.votes ?? 0) || 0,
      homepage: String(item.homepage ?? '').trim() || undefined,
      source: 'radiobrowser',
      stationUuid: uuid || undefined,
    });
  }
  return dedupeStations(out);
}

/** One Radio Browser path, on the first mirror that answers. */
async function fetchRadioBrowser(pathWithQuery: string): Promise<RadioStation[]> {
  let lastError = 'no mirror answered';
  for (const host of RADIO_BROWSER_HOSTS) {
    try {
      const answer = await nativeFetchText(`https://${host}${pathWithQuery}`, { headers: headers(), timeoutMs: 10000 });
      if (answer.ok && answer.status >= 200 && answer.status < 300) return parseRadioBrowserJson(answer.data);
      lastError = `HTTP ${answer.status} from ${host}`;
    } catch (error) {
      lastError = error instanceof Error ? error.message : String(error);
    }
  }
  throw new Error(`Every Radio Browser mirror failed: ${lastError}`);
}

async function cached(key: string, forceRefresh: boolean, load: () => Promise<RadioStation[]>): Promise<RadioStation[]> {
  const hit = cache.get(key);
  if (!forceRefresh && hit && Date.now() - hit.at < CACHE_TTL_MS) return hit.items;
  const items = await load();
  if (items.length) cache.set(key, { at: Date.now(), items });
  return items;
}

/** Every SomaFM channel in one request. */
export async function fetchSomafmStations(forceRefresh = false): Promise<RadioStation[]> {
  return cached('somafm', forceRefresh, async () => {
    const answer = await nativeFetchText(SOMAFM_CHANNELS_URL, { headers: headers(), timeoutMs: 12000 });
    if (!answer.ok || answer.status < 200 || answer.status >= 300) {
      throw new Error(`SomaFM HTTP ${answer.status}`);
    }
    return parseSomafmJson(answer.data);
  });
}

const settle = <T,>(job: Promise<T>, fallback: T): Promise<T> => job.catch(() => fallback);

async function somafmMatching(ids: string[]): Promise<RadioStation[]> {
  if (!ids.length) return [];
  const all = await settle(fetchSomafmStations(), [] as RadioStation[]);
  const wanted = new Set(ids.map((id) => `somafm:${id}`));
  return all.filter((station) => wanted.has(station.id));
}

/** Featured: SomaFM's best first, then the world's, so it feels varied. */
async function featured(): Promise<RadioStation[]> {
  const [soma, rb] = await Promise.all([
    settle(fetchSomafmStations(), [] as RadioStation[]),
    settle(fetchRadioBrowser('/json/stations/topvote?limit=45&hidebroken=true'), [] as RadioStation[]),
  ]);
  const out = [...soma.slice(0, 12), ...rb.slice(0, 36), ...soma.slice(12)];
  return dedupeStations(out);
}

/**
 * The stations of one browse category. The four personal ones — favourites,
 * recent, custom — are the library's to answer, so they come back empty here.
 */
export async function browseRadio(category: RadioCategory, forceRefresh = false): Promise<RadioStation[]> {
  if (category === 'favorites' || category === 'recents' || category === 'custom') return [];
  if (category === 'featured') return cached('featured', forceRefresh, featured);
  if (category === 'somafm') return fetchSomafmStations(forceRefresh);

  const recipe = CATEGORY_RECIPES[category];
  if (!recipe) return [];
  return cached(category, forceRefresh, async () => {
    const soma = recipe.soma ? await somafmMatching(recipe.soma) : [];
    const groups = await Promise.all(recipe.rb.map((path) => settle(fetchRadioBrowser(path), [] as RadioStation[])));
    return dedupeStations([...soma, ...groups.flat()]);
  });
}

/** Radio Browser search, with SomaFM's own channels matched on the same words. */
export async function searchRadio(
  query: string,
  options: { tag?: string; countryCode?: string } = {},
): Promise<RadioStation[]> {
  const text = query.trim();
  const { tag, countryCode } = options;
  if (!text && !tag && !countryCode) return browseRadio('featured');

  const params = new URLSearchParams({
    order: 'votes',
    reverse: 'true',
    hidebroken: 'true',
    limit: '60',
  });
  if (text) params.set('name', text);
  if (tag) params.set('tag', tag);
  if (countryCode) params.set('countrycode', countryCode.toUpperCase());

  // A one-word query is also a tag often enough to be worth a second ask.
  const byTag = text && !text.includes(' ') && !tag
    ? settle(fetchRadioBrowser(`/json/stations/bytag/${encodeURIComponent(text.toLowerCase())}?order=votes&reverse=true&hidebroken=true&limit=25`), [] as RadioStation[])
    : Promise.resolve([] as RadioStation[]);

  const [soma, direct, tagged] = await Promise.all([
    settle(fetchSomafmStations(), [] as RadioStation[]),
    settle(fetchRadioBrowser(`/json/stations/search?${params.toString()}`), [] as RadioStation[]),
    byTag,
  ]);

  const needle = text.toLowerCase();
  const somaMatches = soma.filter((station) =>
    !needle
    || station.name.toLowerCase().includes(needle)
    || station.genre.toLowerCase().includes(needle)
    || (station.description ?? '').toLowerCase().includes(needle));
  return dedupeStations([...somaMatches, ...direct, ...tagged]);
}

/**
 * The URL a player can open: a `.pls`/`.m3u` is read and its best stream
 * picked, because neither the web view nor mpv treats one as audio itself.
 */
export async function resolvePlayableUrl(station: RadioStation): Promise<string> {
  const cachedUrl = resolvedCache.get(station.id);
  if (cachedUrl) return cachedUrl;

  const pick = async (url: string) => {
    const answer = await nativeFetchText(url, { headers: { 'User-Agent': USER_AGENT }, timeoutMs: 8000 });
    if (!answer.ok || answer.status < 200 || answer.status >= 300) return null;
    return pickBestStream(parsePlaylistUrls(answer.data));
  };

  if (station.playlistUrl && isPlaylistUrl(station.playlistUrl)) {
    try {
      const picked = await pick(station.playlistUrl);
      if (picked) {
        resolvedCache.set(station.id, picked);
        return picked;
      }
    } catch {
      // Fall through to the direct URL below.
    }
  }
  if (isPlaylistUrl(station.streamUrl)) {
    try {
      const picked = await pick(station.streamUrl);
      if (picked) {
        resolvedCache.set(station.id, picked);
        return picked;
      }
    } catch {
      // Fall through: the playlist itself is the best left.
    }
  }
  if (station.streamUrl.trim()) return station.streamUrl.trim();
  if (station.playlistUrl) return station.playlistUrl;
  throw new Error(`"${station.name}" has no playable stream URL.`);
}

/**
 * Tells Radio Browser the station was tuned, which is what its vote counts
 * are made of. Fire and forget: a station plays whether or not the ping lands.
 */
export function registerRadioClick(station: RadioStation): void {
  const uuid = station.stationUuid;
  if (!uuid || station.source !== 'radiobrowser') return;
  void (async () => {
    for (const host of RADIO_BROWSER_HOSTS) {
      try {
        const answer = await nativeFetchText(`https://${host}/json/url/${uuid}`, { headers: headers(), timeoutMs: 5000 });
        if (answer.ok) return;
      } catch {
        // Next mirror.
      }
    }
  })();
}

/** For tests: the empty cache. */
export function clearRadioCache(): void {
  cache.clear();
  resolvedCache.clear();
}
