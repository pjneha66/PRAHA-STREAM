/**
 * Where a reader stopped inside a chapter.
 *
 * VyseTV keeps the place in the book, not just the chapter: opening a chapter
 * again lands on the paragraph the reader left. The key is the novel and the
 * chapter together, so a chapter's place survives switching between chapters and
 * between sessions — and a book kept on this device keeps it too.
 */

const KEY = 'praha.novel.positions.v1';
/** Chapters remembered before the oldest are dropped: a shelf, not a log. */
const MAX_ENTRIES = 400;

type Positions = Record<string, number>;

function readAll(): Positions {
  try {
    const raw = localStorage.getItem(KEY);
    const parsed: unknown = raw ? JSON.parse(raw) : null;
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return {};
    const out: Positions = {};
    for (const [key, value] of Object.entries(parsed as Record<string, unknown>)) {
      if (typeof value === 'number' && Number.isSafeInteger(value) && value >= 0) out[key] = value;
    }
    return out;
  } catch {
    return {};
  }
}

const entryKey = (novelUrl: string, chapterUrl: string): string => `${novelUrl}|${chapterUrl}`;

/** The paragraph a chapter was left on, or 0. */
export function readNovelPosition(novelUrl: string, chapterUrl: string): number {
  return readAll()[entryKey(novelUrl, chapterUrl)] ?? 0;
}

/**
 * Remembers one chapter's paragraph. Dropping the oldest keeps the store inside
 * a phone's storage: a reader with a thousand chapters still opens the last one
 * at their place.
 */
export function saveNovelPosition(novelUrl: string, chapterUrl: string, paragraph: number): void {
  if (!Number.isSafeInteger(paragraph) || paragraph < 0) return;
  try {
    const all = readAll();
    const key = entryKey(novelUrl, chapterUrl);
    if (all[key] === paragraph) return;
    all[key] = paragraph;
    const entries = Object.entries(all);
    const kept = entries.length > MAX_ENTRIES
      ? Object.fromEntries(entries.slice(entries.length - MAX_ENTRIES))
      : all;
    localStorage.setItem(KEY, JSON.stringify(kept));
  } catch {
    // Quota or storage unavailable: the place is best-effort.
  }
}

/** Forgets a chapter's place, when a book is reopened from the start. */
export function clearNovelPosition(novelUrl: string, chapterUrl: string): void {
  try {
    const all = readAll();
    delete all[entryKey(novelUrl, chapterUrl)];
    localStorage.setItem(KEY, JSON.stringify(all));
  } catch {
    // Nothing to clear.
  }
}
