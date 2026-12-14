import { describe, expect, it } from 'vitest';
import { pickTorrServerFileId, type TorrServerFileStat } from '../services/p2p/torrFilePick';

/**
 * `file_stats[].id` is what `/stream` calls `index`: 1-based, numbered in
 * **path order** (`server/torr/torrent.go` sorts the files by `Path`, then
 * writes `Id: i + 1`). An addon's `fileIdx` counts the torrent's own order
 * instead, so forwarding it played a different file. These pin the conversion.
 */
const file = (id: number, path: string, length: number): TorrServerFileStat => ({ id, path, length });

describe('pickTorrServerFileId', () => {
  it('returns nothing when the torrent has no file list yet', () => {
    expect(pickTorrServerFileId(undefined)).toBeUndefined();
    expect(pickTorrServerFileId([])).toBeUndefined();
    expect(pickTorrServerFileId(null)).toBeUndefined();
  });

  it('uses the only file of a single-file torrent', () => {
    expect(pickTorrServerFileId([file(1, 'Big.Buck.Bunny.2008.1080p.mkv', 700_000_000)])).toBe(1);
  });

  it('never returns the alphabetically-first file when it is not a video', () => {
    // TorrServer sorts by path, so an `.nfo` sorts before the film and holds
    // id 1. Passing an addon's `fileIdx` played exactly that.
    const files = [
      file(1, 'Movie.2019.1080p.nfo', 4_000),
      file(2, 'Movie.2019.1080p.srt', 90_000),
      file(3, 'Movie.2019.1080p.mkv', 8_000_000_000),
    ];
    expect(pickTorrServerFileId(files)).toBe(3);
  });

  it('prefers the episode a season pack names, not merely the largest file', () => {
    // Every file carries an S/E marker, so the pool narrows to E02 and the
    // larger E03 is never played. This is the whole point of the match: a
    // season pack holds every episode, and size ranking would grab whichever
    // one happens to be the longest.
    const files = [
      file(1, 'Show.S01E01.1080p.mkv', 2_100_000_000),
      file(2, 'Show.S01E02.1080p.mkv', 1_900_000_000),
      file(3, 'Show.S01E03.1080p.mkv', 2_300_000_000),
    ];
    expect(pickTorrServerFileId(files, { title: 'Show S01E02 1080p WEB-DL' })).toBe(2);
  });

  it('keeps a file with no S/E marker in the pool', () => {
    // A single-file release names the film, not an episode, so it cannot be
    // judged against the episode asked for and must stay playable.
    const files = [
      file(1, 'Show.2019.1080p.nfo', 4_000),
      file(2, 'Show.S01E02.1080p.mkv', 1_900_000_000),
    ];
    expect(pickTorrServerFileId(files, { title: 'Show 2019 1080p' })).toBe(2);
  });

  it('ignores an addon fileIdx that counts the other order', () => {
    // fileIdx 0 in the torrent's own order is the film; the addon's number is
    // not TorrServer's, so 0 must not become index 1 (the `.nfo`).
    const files = [
      file(1, 'Movie.2019.1080p.nfo', 4_000),
      file(2, 'Movie.2019.1080p.mkv', 8_000_000_000),
    ];
    expect(pickTorrServerFileId(files, { title: 'Movie 2019 1080p', fileIdx: 0 })).toBe(2);
  });

  it('returns nothing when the torrent holds no playable video', () => {
    expect(pickTorrServerFileId([
      file(1, 'Album/01.flac', 40_000_000),
      file(2, 'Album/cover.jpg', 900_000),
    ])).toBeUndefined();
  });

  it('skips entries without a usable id or path', () => {
    const files = [
      { id: Number.NaN, path: 'x.mkv', length: 1 },
      file(4, 'Movie.2019.1080p.mkv', 8_000_000_000),
    ];
    expect(pickTorrServerFileId(files as TorrServerFileStat[])).toBe(4);
  });
});
