import { parseTorrentTitle, torrentFileMatches } from '../torrentTitle';

/**
 * Picks the file to play inside one TorrServer torrent.
 *
 * TorrServer's `index` is **not** the number an addon gives it. `/stream`
 * matches the value against `file_stats[].id`, and `Torrent.Status()` numbers
 * those 1-based in **path order** (`server/torr/torrent.go`: the files are
 * sorted by `Path`, then written `Id: i + 1`). Stremio's `fileIdx` counts the
 * torrent's own file order instead, so for any torrent that holds more than one
 * file the two numbers are different numbers.
 *
 * Passing an addon's `fileIdx` straight to `/stream` therefore opened whatever
 * sorts first — an `.nfo`, a sample, or an `Extras/` clip — instead of the
 * film, and `fileIdx: 0` (the main file of most releases) was clamped to 1 for
 * the same reason. The file is chosen here the way the WebTorrent path chooses
 * it (`pickVideoFile` in `torrentStreamingService.ts`): the episode the release
 * name asks for, else the largest video file.
 */

/** One entry of TorrServer's `file_stats`, as `Torrent.Status()` writes it. */
export interface TorrServerFileStat {
  id: number;
  path: string;
  length: number;
}

const VIDEO_FILE_RE = /\.(mp4|mkv|webm|avi|mov|m4v|ts|m2ts|mpg|mpeg|wmv|flv)$/i;

const baseName = (path: string) => path.split('/').pop() || path;

/**
 * Returns the `file_stats` id to ask `/stream` for, or `undefined` when the
 * torrent holds no video file (nothing to play) — the caller then sends no
 * index and TorrServer answers with its own error instead of a silent blank.
 */
export function pickTorrServerFileId(
  files: TorrServerFileStat[] | null | undefined,
  options: { title?: string; fileIdx?: number } = {},
): number | undefined {
  const entries = (files || []).filter(
    (file) => file && Number.isFinite(file.id) && typeof file.path === 'string',
  );
  if (!entries.length) return undefined;
  if (entries.length === 1) return entries[0].id;

  const videos = entries.filter((file) => VIDEO_FILE_RE.test(file.path));
  if (!videos.length) return undefined;

  // `fileIdx` is deliberately not used: it counts a different order (see the
  // note above), and a wrong index plays the wrong file. Name and size are the
  // two things the two orders do agree on.
  const parsed = options.title ? parseTorrentTitle(options.title) : null;
  const matching = parsed
    ? videos.filter((file) => torrentFileMatches(parsed, baseName(file.path)))
    : [];
  const pool = matching.length ? matching : videos;
  return pool.reduce((best, file) => (file.length > best.length ? file : best), pool[0]).id;
}
