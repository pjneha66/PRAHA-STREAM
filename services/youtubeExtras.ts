/**
 * MeeTube extras — the key-free companion data MeeTube shows beside YouTube:
 * Return YouTube Dislike counts, SponsorBlock segments and LRCLIB lyrics.
 * Every call is best-effort and cached; a third-party outage must never break
 * the watch page or the player.
 */

import { nativeFetchText } from './androidBridge';

const EXTRAS_TTL = 10 * 60 * 1000;
const extrasCache = new Map<string, { at: number; value: Promise<unknown> }>();

function cached<T>(key: string, run: () => Promise<T>): Promise<T> {
  const hit = extrasCache.get(key);
  if (hit && Date.now() - hit.at < EXTRAS_TTL) return hit.value as Promise<T>;
  const value = run();
  extrasCache.set(key, { at: Date.now(), value });
  if (extrasCache.size > 200) {
    const oldest = extrasCache.keys().next().value;
    if (oldest) extrasCache.delete(oldest);
  }
  // A transport failure must not poison the cache.
  value.catch(() => { if (extrasCache.get(key)?.value === value) extrasCache.delete(key); });
  return value;
}

const isVideoId = (id: string) => /^[\w-]{11}$/.test(id);

/* ------------------------------------------------------------------ *
 * Return YouTube Dislike
 * ------------------------------------------------------------------ */

export interface DislikeStats {
  likes: number;
  dislikes: number;
  rating: number;
  views: number;
}

const toCount = (value: unknown) => (typeof value === 'number' && Number.isFinite(value) && value > 0 ? value : 0);

export function fetchDislikeStats(videoId: string): Promise<DislikeStats | null> {
  if (!isVideoId(videoId)) return Promise.resolve(null);
  return cached(`ryd:${videoId}`, async () => {
    const response = await nativeFetchText(
      `https://returnyoutubedislikeapi.com/votes?videoId=${videoId}`,
      { timeoutMs: 6000 },
    );
    if (!response.ok) return null;
    try {
      const body = JSON.parse(response.data) as Record<string, unknown>;
      return {
        likes: toCount(body.likes),
        dislikes: toCount(body.dislikes),
        rating: toCount(body.rating),
        views: toCount(body.viewCount),
      };
    } catch {
      return null;
    }
  });
}

/* ------------------------------------------------------------------ *
 * SponsorBlock
 * ------------------------------------------------------------------ */

export type SponsorCategory = 'sponsor' | 'selfpromo' | 'interaction' | 'intro' | 'outro' | 'music_offtopic';

export interface SponsorSegment {
  category: SponsorCategory;
  start: number;
  end: number;
}

export const SPONSOR_LABELS: Record<string, string> = {
  sponsor: 'sponsor',
  selfpromo: 'self-promo',
  interaction: 'like & subscribe reminder',
  intro: 'intro',
  outro: 'outro',
  music_offtopic: 'non-music part',
};

const SPONSOR_CATEGORIES = ['sponsor', 'selfpromo', 'interaction', 'intro', 'outro'];

export function fetchSponsorSegments(videoId: string): Promise<SponsorSegment[]> {
  if (!isVideoId(videoId)) return Promise.resolve([]);
  return cached(`sb:${videoId}`, async () => {
    const categories = encodeURIComponent(JSON.stringify(SPONSOR_CATEGORIES));
    const response = await nativeFetchText(
      `https://sponsor.ajay.app/api/skipSegments?videoID=${videoId}&categories=${categories}`,
      { timeoutMs: 6000 },
    );
    // 404 means "this video has no submitted segments", not an error.
    if (!response.ok) return [];
    try {
      const rows = JSON.parse(response.data) as Array<{
        segments?: Array<{ category?: string; segment?: [number, number]; actionType?: string }>;
      }>;
      if (!Array.isArray(rows)) return [];
      return rows
        .flatMap((row) => (Array.isArray(row.segments) ? row.segments : []))
        .filter((entry): entry is { category: SponsorCategory; segment: [number, number]; actionType?: string } =>
          Boolean(entry && Array.isArray(entry.segment) && entry.segment.length === 2)
          && (entry.actionType === undefined || entry.actionType === 'skip'))
        .map((entry) => ({ category: entry.category, start: entry.segment[0], end: entry.segment[1] }))
        .filter((segment) => segment.end > segment.start && segment.start >= 0)
        .sort((a, b) => a.start - b.start);
    } catch {
      return [];
    }
  });
}

export function sponsorSegmentAt(segments: SponsorSegment[], time: number): SponsorSegment | undefined {
  return segments.find((segment) => time >= segment.start && time < segment.end);
}

/* ------------------------------------------------------------------ *
 * LRCLIB lyrics
 * ------------------------------------------------------------------ */

export interface LyricLine {
  time: number;
  text: string;
}

export interface Lyrics {
  lines: LyricLine[];
  synced: boolean;
  provider: string;
}

/** Parses LRC timestamps (`[mm:ss.xx] line`) and ignores metadata tags. */
export function parseLrc(raw: string): LyricLine[] {
  const lines: LyricLine[] = [];
  for (const row of raw.split(/\r?\n/)) {
    const match = /^\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]\s*(.*)$/.exec(row.trim());
    if (!match) continue;
    const text = match[3].trim();
    if (!text) continue;
    lines.push({ time: Number(match[1]) * 60 + Number(match[2].replace(':', '.')), text });
  }
  return lines.sort((a, b) => a.time - b.time);
}

const TITLE_NOISE = /\s*[([][^)\]]*(official|video|audio|lyric|lyrics|visuali[sz]er|remaster|4k|hd|m\/v|mv)([^)\]]*)[)\]]/gi;

/** "Artist - Song (Official Video)" → { artist, track } for LRCLIB. */
export function parseMusicTitle(title: string): { artist?: string; track: string } {
  const cleaned = title
    .replace(TITLE_NOISE, ' ')
    .replace(/\s*[([][^)\]]*[)\]]\s*$/g, ' ')
    .replace(/\s{2,}/g, ' ')
    .trim();
  const split = /^(.+?)\s+[-–—]\s+(.+)$/.exec(cleaned);
  const stripFeat = (value: string) => value.replace(/\s+(feat|ft)\.?\s+.*$/i, '').trim();
  if (split) return { artist: split[1].trim(), track: stripFeat(split[2]) };
  return { track: stripFeat(cleaned) || title };
}

export function fetchLyrics(title: string, channel?: string): Promise<Lyrics | null> {
  const parsed = parseMusicTitle(title);
  if (!parsed.track) return Promise.resolve(null);
  const artist = parsed.artist || channel;
  const key = `lyrics:${parsed.track.toLowerCase()}|${(artist || '').toLowerCase()}`;
  return cached(key, async () => {
    const params = new URLSearchParams({ track_name: parsed.track });
    if (artist) params.set('artist_name', artist);
    const response = await nativeFetchText(`https://lrclib.net/api/search?${params.toString()}`, { timeoutMs: 7000 });
    if (!response.ok) return null;
    let rows: Array<Record<string, unknown>>;
    try {
      rows = JSON.parse(response.data) as Array<Record<string, unknown>>;
    } catch {
      return null;
    }
    if (!Array.isArray(rows)) return null;
    const synced = rows.find((row) => typeof row.syncedLyrics === 'string' && row.syncedLyrics.trim());
    if (synced) {
      const lines = parseLrc(String(synced.syncedLyrics));
      if (lines.length) return { lines, synced: true, provider: 'LRCLIB' };
    }
    const plain = rows.find((row) => typeof row.plainLyrics === 'string' && row.plainLyrics.trim());
    if (plain) {
      const lines = String(plain.plainLyrics)
        .split(/\r?\n/)
        .map((text) => text.trim())
        .filter(Boolean)
        .map((text) => ({ time: 0, text }));
      if (lines.length) return { lines, synced: false, provider: 'LRCLIB' };
    }
    return null;
  });
}

/** Index of the last line whose timestamp has passed; -1 before the first. */
export function activeLyricIndex(lines: LyricLine[], time: number): number {
  let low = 0;
  let high = lines.length - 1;
  let found = -1;
  while (low <= high) {
    const mid = (low + high) >> 1;
    if (lines[mid].time <= time) {
      found = mid;
      low = mid + 1;
    } else {
      high = mid - 1;
    }
  }
  return found;
}

export function formatExtrasCount(value?: number | null): string {
  const count = Math.max(0, Math.round(value ?? 0));
  const scaled = (divisor: number, suffix: string) => {
    const size = count / divisor;
    return `${size >= 10 ? Math.round(size) : size.toFixed(1).replace(/\.0$/, '')}${suffix}`;
  };
  if (count >= 1_000_000_000) return scaled(1_000_000_000, 'B');
  if (count >= 1_000_000) return scaled(1_000_000, 'M');
  if (count >= 1_000) return scaled(1_000, 'K');
  return String(count);
}
