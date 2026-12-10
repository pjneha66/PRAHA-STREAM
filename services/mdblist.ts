import type { AppSettings, MediaItem } from '../types';
import { nativeFetchText } from './androidBridge';

/**
 * MDBList (api.mdblist.com) — port of Nuvio's MdbList ratings + watchlist surface.
 *
 * Ratings are additive: PRAHA keeps TMDB/IMDb enrichment as-is and shows the
 * extra sources (Trakt, RT, Metacritic, Letterboxd, MAL) only when a key is set
 * and the title has an IMDb id. Library writes mirror local watchlist toggles
 * into the account's MDBList watchlist; nothing is pulled back.
 */

export type MdbListRatingSource =
  | 'imdb' | 'tmdb' | 'trakt' | 'tomatoes' | 'audience' | 'metacritic' | 'letterboxd' | 'mal';

export interface MdbListRating {
  source: MdbListRatingSource;
  /** On the source's own scale: 10 for IMDb/MAL, 5 for Letterboxd, 100 for the rest. */
  value: number;
  certified?: boolean;
}

const SOURCE_ALIASES: Record<string, MdbListRatingSource> = {
  imdb: 'imdb',
  tmdb: 'tmdb',
  trakt: 'trakt',
  tomatoes: 'tomatoes',
  audience: 'audience',
  popcorn: 'audience',
  tomatoesaudience: 'audience',
  metacritic: 'metacritic',
  letterboxd: 'letterboxd',
  myanimelist: 'mal',
  mal: 'mal',
};

const SOURCE_MAX: Record<MdbListRatingSource, number> = {
  imdb: 10,
  mal: 10,
  letterboxd: 5,
  tmdb: 100,
  trakt: 100,
  tomatoes: 100,
  audience: 100,
  metacritic: 100,
};

export const MDBLIST_SOURCE_LABELS: Record<MdbListRatingSource, string> = {
  imdb: 'IMDb',
  tmdb: 'TMDB',
  trakt: 'Trakt',
  tomatoes: 'RT',
  audience: 'Popcorn',
  metacritic: 'MC',
  letterboxd: 'LB',
  mal: 'MAL',
};

export function mdblistConfigured(settings: Pick<AppSettings, 'mdblist'>): boolean {
  return Boolean(settings.mdblist?.apiKey?.trim());
}

function keywordName(value: unknown): string | null {
  if (typeof value === 'string') return value.slice(value.lastIndexOf('.') + 1);
  if (value && typeof value === 'object') {
    const name = (value as Record<string, unknown>).name;
    if (typeof name === 'string') return name.slice(name.lastIndexOf('.') + 1);
  }
  return null;
}

/** Pure decoder over one media object; exported for tests. Mirrors Nuvio's MdbListRatingsDecoder. */
export function parseMdbListRatings(payload: unknown): MdbListRating[] {
  const root = payload && typeof payload === 'object' ? (payload as Record<string, unknown>) : null;
  const ratings = Array.isArray(root?.ratings) ? (root.ratings as Array<Record<string, unknown>>) : [];
  const keywordNames = new Set(
    (Array.isArray(root?.keywords) ? root.keywords : [])
      .map(keywordName)
      .filter((name): name is string => Boolean(name)),
  );
  const result: MdbListRating[] = [];
  for (const entry of ratings) {
    if (!entry || typeof entry !== 'object') continue;
    const source = typeof entry.source === 'string' ? SOURCE_ALIASES[entry.source] : undefined;
    if (!source) continue;
    const raw = typeof entry.value === 'number' && Number.isFinite(entry.value) && entry.value >= 0
      ? entry.value
      : null;
    if (raw === null) continue;
    const score = typeof entry.score === 'number' && Number.isFinite(entry.score) ? entry.score : null;
    const value = source === 'letterboxd' && score !== null ? score / 20 : raw;
    if (value > SOURCE_MAX[source]) continue;
    if (result.some((rating) => rating.source === source)) continue;
    result.push({
      source,
      value,
      certified: source === 'tomatoes'
        ? keywordNames.has('certified-fresh')
        : source === 'audience' ? keywordNames.has('certified-hot') : false,
    });
  }
  return result;
}

export function formatMdbListRating(rating: MdbListRating): string {
  return SOURCE_MAX[rating.source] === 100 ? `${Math.round(rating.value)}%` : rating.value.toFixed(1);
}

const cache = new Map<string, MdbListRating[]>();
const CACHE_LIMIT = 200;

function cacheKey(apiKey: string, mediaType: string, imdbId: string): string {
  let hash = 5381;
  for (let index = 0; index < apiKey.length; index += 1) {
    hash = (((hash << 5) + hash) + apiKey.charCodeAt(index)) >>> 0;
  }
  return `${hash.toString(36)}|${mediaType}|${imdbId}`;
}

export async function fetchMdblistRatings(
  apiKey: string,
  mediaType: 'movie' | 'show',
  imdbId: string,
): Promise<MdbListRating[]> {
  const key = apiKey.trim();
  const id = imdbId.trim();
  if (!key || !id) return [];
  const cacheId = cacheKey(key, mediaType, id);
  const cached = cache.get(cacheId);
  if (cached) return cached;
  try {
    const url = `https://api.mdblist.com/imdb/${mediaType}/${encodeURIComponent(id)}/?apikey=${encodeURIComponent(key)}&append_to_response=keyword`;
    const response = await nativeFetchText(url);
    if (!response.ok) return [];
    const ratings = parseMdbListRatings(JSON.parse(response.data) as unknown);
    if (cache.size >= CACHE_LIMIT) cache.clear();
    cache.set(cacheId, ratings);
    return ratings;
  } catch {
    return [];
  }
}

export type MdbListWatchlistResult = 'added' | 'removed' | 'skipped' | 'failed';

/**
 * Mirrors one local watchlist toggle into MDBList. MDBList can only address a
 * title by an external id, so items without an IMDb/TMDB id are skipped.
 */
export async function syncMdblistWatchlist(
  apiKey: string,
  item: Pick<MediaItem, 'imdbId' | 'tmdbId' | 'type'>,
  add: boolean,
): Promise<MdbListWatchlistResult> {
  const key = apiKey.trim();
  if (!key) return 'skipped';
  if (item.type !== 'movie' && item.type !== 'series') return 'skipped';
  const ids: Record<string, string | number> = {};
  if (item.imdbId) ids.imdb = item.imdbId;
  if (typeof item.tmdbId === 'number') ids.tmdb = item.tmdbId;
  if (Object.keys(ids).length === 0) return 'skipped';
  const bucket = item.type === 'movie' ? 'movies' : 'shows';
  const action = add ? 'add' : 'remove';
  try {
    const response = await nativeFetchText(
      `https://api.mdblist.com/watchlist/items/${action}?apikey=${encodeURIComponent(key)}`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ [bucket]: [{ ids }] }),
      },
    );
    return response.ok ? (add ? 'added' : 'removed') : 'failed';
  } catch {
    return 'failed';
  }
}
