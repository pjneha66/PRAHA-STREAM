/**
 * Which novel readers a profile reads from.
 *
 * VyseTV's Sources page switches a reader on or off without removing it: the
 * list stays, and a reader nobody wants is simply not asked. The choice is kept
 * per device and applied to the picker and to the loaders together, so a source
 * that is off is neither offered nor searched.
 */

const KEY = 'praha.novel.sources.v1';

/** The readers that are off. Empty means every reader is on. */
export function readDisabledNovelSources(): string[] {
  try {
    const raw = localStorage.getItem(KEY);
    const parsed = raw ? (JSON.parse(raw) as unknown) : [];
    return Array.isArray(parsed) ? parsed.filter((entry): entry is string => typeof entry === 'string') : [];
  } catch {
    return [];
  }
}

/** True when nothing is switched off — the default, so a new build shows all. */
export const isNovelSourceEnabled = (id: string, disabled = readDisabledNovelSources()): boolean =>
  !disabled.includes(id);

/** One reader on or off, and the list that now stands. */
export function toggleNovelSource(id: string): string[] {
  const current = readDisabledNovelSources();
  const next = current.includes(id) ? current.filter((entry) => entry !== id) : [...current, id];
  try {
    localStorage.setItem(KEY, JSON.stringify(next));
  } catch {
    // Quota: the choice stands for this session.
  }
  return next;
}

/** Every reader that is off, cleared: the Sources page's "turn everything on". */
export function enableAllNovelSources(): void {
  try {
    localStorage.removeItem(KEY);
  } catch {
    // Nothing to clear.
  }
}
