// @vitest-environment jsdom
import { afterEach, describe, expect, it, vi } from 'vitest';
import { matchesSearchFilter } from '../components/FlowView';
import {
  activeLyricIndex, fetchDislikeStats, fetchLyrics, fetchSponsorSegments, formatExtrasCount,
  parseLrc, parseMusicTitle, sponsorSegmentAt,
} from '../services/youtubeExtras';

afterEach(() => { vi.unstubAllGlobals(); });

function stubFetch(body: unknown, status = 200) {
  const fetchMock = vi.fn(async () => ({
    ok: status >= 200 && status < 300,
    status,
    text: async () => JSON.stringify(body),
  }));
  vi.stubGlobal('fetch', fetchMock);
  return fetchMock;
}

describe('MeeTube extras — Return YouTube Dislike', () => {
  it('reads like/dislike counts from the RYD API', async () => {
    stubFetch({ likes: 1200, dislikes: 34, rating: 4.8, viewCount: 9000 });
    await expect(fetchDislikeStats('abc12345678')).resolves.toEqual({
      likes: 1200, dislikes: 34, rating: 4.8, views: 9000,
    });
  });

  it('returns null for bad ids and failed requests', async () => {
    await expect(fetchDislikeStats('nope')).resolves.toBeNull();
    stubFetch({}, 404);
    await expect(fetchDislikeStats('def12345678')).resolves.toBeNull();
  });
});

describe('MeeTube extras — SponsorBlock', () => {
  it('flattens skip segments and sorts them by start', async () => {
    stubFetch([
      { segments: [{ category: 'outro', segment: [300, 320], actionType: 'skip' }] },
      { segments: [{ category: 'sponsor', segment: [12, 40] }] },
    ]);
    await expect(fetchSponsorSegments('ghi12345678')).resolves.toEqual([
      { category: 'sponsor', start: 12, end: 40 },
      { category: 'outro', start: 300, end: 320 },
    ]);
  });

  it('treats 404 as "no segments" and drops muted entries', async () => {
    stubFetch([], 404);
    await expect(fetchSponsorSegments('jkl12345678')).resolves.toEqual([]);
    stubFetch([{ segments: [{ category: 'sponsor', segment: [5, 9], actionType: 'mute' }] }]);
    await expect(fetchSponsorSegments('mno12345678')).resolves.toEqual([]);
  });

  it('finds the segment covering a playback position', () => {
    const segments = [{ category: 'sponsor' as const, start: 10, end: 20 }];
    expect(sponsorSegmentAt(segments, 9.9)).toBeUndefined();
    expect(sponsorSegmentAt(segments, 10)?.category).toBe('sponsor');
    expect(sponsorSegmentAt(segments, 19.99)).toBeTruthy();
    expect(sponsorSegmentAt(segments, 20)).toBeUndefined();
  });
});

describe('MeeTube extras — lyrics', () => {
  it('parses LRC timestamps and skips metadata and empty lines', () => {
    const lines = parseLrc('[ar:Artist]\n[00:12.34]First line\n[00:15.00]Second\n[00:20.5]\n[01:02.00]Last');
    expect(lines).toEqual([
      { time: 12.34, text: 'First line' },
      { time: 15, text: 'Second' },
      { time: 62, text: 'Last' },
    ]);
  });

  it('splits "Artist - Song" and strips video noise', () => {
    expect(parseMusicTitle('Daft Punk - Veridis Quo (Official Video)')).toEqual({ artist: 'Daft Punk', track: 'Veridis Quo' });
    expect(parseMusicTitle('Song feat. Someone [Lyrics]')).toEqual({ track: 'Song' });
  });

  it('prefers synced lyrics from LRCLIB', async () => {
    stubFetch([
      { syncedLyrics: '[00:01.00]Hello\n[00:05.00]World', plainLyrics: 'Hello\nWorld' },
    ]);
    const lyrics = await fetchLyrics('Someone - Hello (Official Audio)');
    expect(lyrics?.synced).toBe(true);
    expect(lyrics?.provider).toBe('LRCLIB');
    expect(lyrics?.lines).toEqual([{ time: 1, text: 'Hello' }, { time: 5, text: 'World' }]);
  });

  it('falls back to plain lyrics and returns null when nothing matches', async () => {
    stubFetch([{ plainLyrics: 'Just words\nNo timing' }]);
    const plain = await fetchLyrics('Nobody - Just Words');
    expect(plain?.synced).toBe(false);
    expect(plain?.lines.map((line) => line.text)).toEqual(['Just words', 'No timing']);

    stubFetch([]);
    await expect(fetchLyrics('Nobody - Missing')).resolves.toBeNull();
  });

  it('finds the active lyric line by time', () => {
    const lines = [{ time: 0, text: 'a' }, { time: 10, text: 'b' }, { time: 20, text: 'c' }];
    expect(activeLyricIndex(lines, -1)).toBe(-1);
    expect(activeLyricIndex(lines, 0)).toBe(0);
    expect(activeLyricIndex(lines, 15)).toBe(1);
    expect(activeLyricIndex(lines, 99)).toBe(2);
  });

  it('formats counts like the video pages', () => {
    expect(formatExtrasCount(999)).toBe('999');
    expect(formatExtrasCount(1234)).toBe('1.2K');
    expect(formatExtrasCount(45000)).toBe('45K');
    expect(formatExtrasCount(1500000)).toBe('1.5M');
    expect(formatExtrasCount(2_400_000_000)).toBe('2.4B');
    expect(formatExtrasCount(null)).toBe('0');
  });
});

describe('MeeTube search filters', () => {
  const base = { id: 'abc12345678', title: 'Demo', channel: 'C', thumbnail: '' };

  it('groups rows into videos, live, shorts and recent', () => {
    expect(matchesSearchFilter({ ...base, live: true }, 'videos')).toBe(false);
    expect(matchesSearchFilter(base, 'videos')).toBe(true);
    expect(matchesSearchFilter({ ...base, live: true }, 'live')).toBe(true);
    expect(matchesSearchFilter({ ...base, duration: '0:45' }, 'shorts')).toBe(true);
    expect(matchesSearchFilter({ ...base, duration: '12:45' }, 'shorts')).toBe(false);
    expect(matchesSearchFilter({ ...base, published: '3 hours ago' }, 'recent')).toBe(true);
    expect(matchesSearchFilter({ ...base, published: '2 years ago' }, 'recent')).toBe(false);
  });
});
