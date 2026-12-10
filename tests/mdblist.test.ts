import { describe, it, expect } from 'vitest';
import { DEFAULT_SETTINGS } from '../data/defaults';
import {
  MDBLIST_SOURCE_LABELS,
  formatMdbListRating,
  mdblistConfigured,
  parseMdbListRatings,
} from '../services/mdblist';
import { debridLabel, selectPremiumizeLink } from '../services/debridService';

describe('MDBList ratings', () => {
  it('maps every supported source onto its own scale', () => {
    const ratings = parseMdbListRatings({
      ratings: [
        { source: 'imdb', value: 8.1 },
        { source: 'tmdb', value: 78 },
        { source: 'trakt', value: 84 },
        { source: 'tomatoes', value: 91 },
        { source: 'popcorn', value: 88 },
        { source: 'metacritic', value: 74 },
        { source: 'letterboxd', value: 4.0, score: 80 },
        { source: 'myanimelist', value: 7.9 },
      ],
    });
    expect(ratings.map((rating) => [rating.source, rating.value])).toEqual([
      ['imdb', 8.1],
      ['tmdb', 78],
      ['trakt', 84],
      ['tomatoes', 91],
      ['audience', 88],
      ['metacritic', 74],
      ['letterboxd', 4],
      ['mal', 7.9],
    ]);
  });

  it('marks certified tomato/audience scores from keyword names', () => {
    const ratings = parseMdbListRatings({
      ratings: [
        { source: 'tomatoes', value: 94 },
        { source: 'tomatoesaudience', value: 90 },
        { source: 'imdb', value: 7 },
      ],
      keywords: ['imdb.certified-fresh', { name: 'imdb.certified-hot' }],
    });
    expect(ratings.find((rating) => rating.source === 'tomatoes')?.certified).toBe(true);
    expect(ratings.find((rating) => rating.source === 'audience')?.certified).toBe(true);
    expect(ratings.find((rating) => rating.source === 'imdb')?.certified).toBe(false);
  });

  it('drops unknown sources, duplicates, negatives and out-of-range values', () => {
    const ratings = parseMdbListRatings({
      ratings: [
        { source: 'letterboxd', value: 4.2 },
        { source: 'letterboxd', value: 3.1 },
        { source: 'unknown', value: 50 },
        { source: 'imdb', value: -1 },
        { source: 'imdb', value: 42 },
        { source: 'trakt', value: 120 },
      ],
    });
    expect(ratings).toEqual([{ source: 'letterboxd', value: 4.2, certified: false }]);
  });

  it('formats on the source scale and labels every chip', () => {
    expect(formatMdbListRating({ source: 'imdb', value: 8.06 })).toBe('8.1');
    expect(formatMdbListRating({ source: 'letterboxd', value: 4.25 })).toBe('4.3');
    expect(formatMdbListRating({ source: 'tomatoes', value: 87.6 })).toBe('88%');
    expect(formatMdbListRating({ source: 'trakt', value: 83.4 })).toBe('83%');
    expect(MDBLIST_SOURCE_LABELS.tomatoes).toBe('RT');
    expect(MDBLIST_SOURCE_LABELS.metacritic).toBe('MC');
  });

  it('reports configuration only for a non-blank key', () => {
    expect(mdblistConfigured(DEFAULT_SETTINGS)).toBe(false);
    expect(mdblistConfigured({ ...DEFAULT_SETTINGS, mdblist: { apiKey: '   ' } })).toBe(false);
    expect(mdblistConfigured({ ...DEFAULT_SETTINGS, mdblist: { apiKey: ' abc ' } })).toBe(true);
  });
});

describe('Premiumize', () => {
  it('picks the largest playable video from directdl content', () => {
    expect(selectPremiumizeLink([
      { path: 'release/sample.mkv', size: 40, link: 'https://cdn/sample' },
      { path: 'release/movie.1080p.mkv', size: 8_000, link: 'https://cdn/1080' },
      { path: 'release/movie.2160p.mkv', size: 16_000, link: 'https://cdn/2160' },
      { path: 'release/readme.nfo', size: 99_000, link: 'https://cdn/nfo' },
      { path: 'release/no-link.mkv', size: 20_000 },
    ])).toBe('https://cdn/2160');
  });

  it('returns null when nothing is playable', () => {
    expect(selectPremiumizeLink(undefined)).toBeNull();
    expect(selectPremiumizeLink([{ path: 'readme.txt', link: 'https://cdn/txt' }])).toBeNull();
  });

  it('labels the provider in stream names', () => {
    expect(debridLabel('premiumize')).toBe('Premiumize');
    expect(debridLabel('realdebrid')).toBe('Real-Debrid');
    expect(debridLabel('none')).toBe('Debrid');
  });
});
