import { pluginFetch } from './pluginTransport';
import { MAX_SCRIPT_BYTES } from './jsPlugins';
import { runPluginEntry, type ComposedPlugin } from './pluginRuntime';
import { sortByRelevance } from './searchRelevance';

/**
 * Novel plugins: LNReader's format, run in PRAHA's sandbox.
 *
 * A repository is a `plugins.json` listing its plugins, and each one is a single
 * CommonJS script exporting one object (`module.exports = plugin`). The script
 * is handed to the same worker a scraper runs in — one door out (`pluginHttp`),
 * no `XMLHttpRequest`, a 20-second budget — with LNReader's own `require`
 * libraries added (`services/nuvioWorker.ts`).
 *
 * The contract is VyseTV's, and it is the same one `docs/novel-plugins.md` in
 * `vyse-extensions` documents: `popularNovels`, `searchNovels`, `parseNovel`,
 * `parsePage` and `parseChapter`. A book is `{ path, name, cover }`; a chapter
 * `{ name, path, chapterNumber }`; a chapter's text is HTML.
 */

/** One plugin inside a repository's list. */
export interface NovelPluginEntry {
  id: string;
  name: string;
  site: string;
  lang?: string;
  version?: string;
  icon?: string;
  /** Absolute URL of the script. */
  url: string;
}

/** A repository and its plugins. */
export interface NovelPluginRepository {
  repoUrl: string;
  plugins: NovelPluginEntry[];
}

export interface NovelBook {
  /** The plugin's own key for the book, handed back to `parseNovel`. */
  path: string;
  name: string;
  cover?: string;
}

export interface NovelChapterLink {
  path: string;
  name: string;
  chapterNumber?: number;
}

export interface NovelDetails extends NovelBook {
  summary?: string;
  author?: string;
  genres?: string[];
  status?: string;
  chapters: NovelChapterLink[];
  /** When the list is paged, the chapters here are page 1 of `totalPages`. */
  totalPages?: number;
}

type Asked<T> = { value: T | null; error?: string; log: string[] };

const scriptCache = new Map<string, ComposedPlugin>();
const storeCache = new Map<string, Record<string, unknown>>();

/** Where one plugin's own store lives between runs. */
const storeKey = (plugin: NovelPluginEntry) => `praha.novel.store.${plugin.url}`;

function readStore(plugin: NovelPluginEntry): Record<string, unknown> {
  const cached = storeCache.get(storeKey(plugin));
  if (cached) return cached;
  try {
    const raw = localStorage.getItem(storeKey(plugin));
    const parsed = raw ? JSON.parse(raw) : {};
    return parsed && typeof parsed === 'object' ? (parsed as Record<string, unknown>) : {};
  } catch {
    return {};
  }
}

function writeStore(plugin: NovelPluginEntry, store: Record<string, unknown> | undefined): void {
  if (!store) return;
  storeCache.set(storeKey(plugin), store);
  try {
    localStorage.setItem(storeKey(plugin), JSON.stringify(store));
  } catch {
    // Quota: the plugin keeps its session values, they just do not survive.
  }
}

/**
 * A repository's `plugins.json`. A list is accepted as it comes — the reference
 * writes it as a bare array, and some repositories wrap it in `{ plugins: [] }`.
 */
export function parseNovelPluginList(payload: unknown): NovelPluginEntry[] {
  const rows = Array.isArray(payload)
    ? payload
    : (payload as { plugins?: unknown })?.plugins;
  if (!Array.isArray(rows)) return [];
  const out: NovelPluginEntry[] = [];
  for (const raw of rows as Array<Record<string, unknown>>) {
    if (!raw || typeof raw !== 'object') continue;
    const id = String(raw.id ?? '').trim();
    const name = String(raw.name ?? '').trim();
    const url = String(raw.url ?? '').trim();
    if (!id || !name || !url) continue;
    out.push({
      id,
      name,
      url,
      site: String(raw.site ?? '').trim(),
      lang: String(raw.lang ?? '').trim() || undefined,
      version: String(raw.version ?? '').trim() || undefined,
      icon: String(raw.icon ?? '').trim() || undefined,
    });
  }
  return out;
}

/** Resolves a list's script path against the repository's own address. */
export function resolveNovelPluginUrl(repoUrl: string, scriptUrl: string): string {
  try {
    return new URL(scriptUrl, repoUrl).toString();
  } catch {
    return scriptUrl;
  }
}

/** Loads one repository: its `plugins.json`, then each script's absolute URL. */
export async function loadNovelRepository(repoUrl: string): Promise<NovelPluginRepository> {
  const answer = await pluginFetch(repoUrl, { timeout: 20000 });
  if (answer.status === 0) throw new Error(answer.error || 'The repository did not answer.');
  if (answer.status < 200 || answer.status >= 300) throw new Error(`The repository answered ${answer.status}.`);
  let parsed: unknown;
  try {
    parsed = JSON.parse(answer.text);
  } catch {
    throw new Error('This link did not return a plugin list.');
  }
  const plugins = parseNovelPluginList(parsed).map((plugin) => ({
    ...plugin,
    url: resolveNovelPluginUrl(repoUrl, plugin.url),
  }));
  if (!plugins.length) throw new Error('That list holds no novel plugin.');
  return { repoUrl, plugins };
}

async function compose(plugin: NovelPluginEntry): Promise<ComposedPlugin> {
  const cached = scriptCache.get(plugin.url);
  if (cached) return cached;
  const answer = await pluginFetch(plugin.url, { timeout: 20000 });
  if (answer.status === 0) throw new Error(answer.error || `Could not download ${plugin.url}.`);
  if (answer.status < 200 || answer.status >= 300) throw new Error(`The script's server answered ${answer.status}.`);
  if (answer.text.length > MAX_SCRIPT_BYTES) throw new Error('That script is larger than 512 KB, so it was not run.');
  const composed: ComposedPlugin = { code: answer.text, kind: 'plugin' };
  scriptCache.set(plugin.url, composed);
  return composed;
}

/** Asks one of a plugin's functions, and keeps its store afterwards. */
async function ask<T>(
  plugin: NovelPluginEntry,
  entry: string,
  args: unknown[],
): Promise<Asked<T>> {
  let composed: ComposedPlugin;
  try {
    composed = await compose(plugin);
  } catch (error) {
    return { value: null, error: error instanceof Error ? error.message : 'The plugin could not be loaded.', log: [] };
  }
  const result = await runPluginEntry(
    plugin as unknown as Parameters<typeof runPluginEntry>[0],
    composed,
    entry,
    args,
    // Only a store with something in it is handed over: an empty one would be
    // carried across the worker boundary on every ask for nothing.
    Object.keys(readStore(plugin)).length ? { storage: readStore(plugin) } : {},
  );
  writeStore(plugin, result.storage);
  return { value: (result.value as T) ?? null, error: result.error, log: result.log };
}

/** A book in a list, as a plugin writes it. */
export function novelBook(raw: unknown, site: string): NovelBook | null {
  if (!raw || typeof raw !== 'object') return null;
  const row = raw as Record<string, unknown>;
  const path = String(row.path ?? row.url ?? '').trim();
  if (!path) return null;
  const name = String(row.name ?? row.title ?? '').trim();
  if (!name) return null;
  const coverRaw = String(row.cover ?? row.image ?? '').trim();
  let cover = coverRaw;
  if (coverRaw && !/^https?:\/\//i.test(coverRaw)) {
    const absolute = coverRaw.startsWith('//') ? `https:${coverRaw}` : coverRaw;
    try {
      cover = new URL(absolute, site || 'https://localhost').toString();
    } catch {
      cover = absolute;
    }
  }
  return { path, name, cover: cover || undefined };
}

function booksFrom(value: unknown, site: string): NovelBook[] {
  if (!Array.isArray(value)) return [];
  const seen = new Set<string>();
  const out: NovelBook[] = [];
  for (const raw of value) {
    const book = novelBook(raw, site);
    if (!book || seen.has(book.path)) continue;
    seen.add(book.path);
    out.push(book);
  }
  return out;
}

/** The plugin's latest or popular books. `latest` asks for its newest first. */
export async function popularNovels(
  plugin: NovelPluginEntry,
  page = 1,
  options: { latest?: boolean; filters?: Record<string, unknown> } = {},
): Promise<NovelBook[]> {
  const asked = await ask<unknown>(plugin, 'popularNovels', [page, {
    showLatestNovels: options.latest === true,
    filters: options.filters ?? {},
  }]);
  if (asked.error) throw new Error(asked.error);
  return booksFrom(asked.value, plugin.site);
}

export async function searchNovels(plugin: NovelPluginEntry, term: string, page = 1): Promise<NovelBook[]> {
  const looked = term.trim();
  if (!looked) return [];
  const asked = await ask<unknown>(plugin, 'searchNovels', [looked, page]);
  if (asked.error) throw new Error(asked.error);
  return sortByRelevance(looked, booksFrom(asked.value, plugin.site).map((book) => ({ ...book, title: book.name })));
}

/** A book's details and its first page of chapters. */
export async function novelDetails(plugin: NovelPluginEntry, path: string): Promise<NovelDetails> {
  const asked = await ask<Record<string, unknown>>(plugin, 'parseNovel', [path]);
  if (asked.error) throw new Error(asked.error);
  const raw = asked.value;
  if (!raw || typeof raw !== 'object') throw new Error('This plugin answered nothing for that book.');
  const book = novelBook({ ...raw, path: String(raw.path ?? path) }, plugin.site);
  if (!book) throw new Error('This plugin answered no title for that book.');

  const rawChapters = Array.isArray(raw.chapters) ? (raw.chapters as Array<Record<string, unknown>>) : [];
  const chapters: NovelChapterLink[] = [];
  const seen = new Set<string>();
  for (const chapter of rawChapters) {
    const chapterPath = String(chapter?.path ?? '').trim();
    if (!chapterPath || seen.has(chapterPath)) continue;
    seen.add(chapterPath);
    const name = String(chapter.name ?? chapter.title ?? '').trim();
    const number = Number(chapter.chapterNumber);
    chapters.push({
      path: chapterPath,
      name: name || (Number.isFinite(number) ? `Chapter ${number}` : 'Chapter'),
      chapterNumber: Number.isFinite(number) ? number : undefined,
    });
  }

  const genresRaw = raw.genres;
  const genres = Array.isArray(genresRaw)
    ? genresRaw.map((genre) => String(genre).trim()).filter(Boolean)
    : typeof genresRaw === 'string'
      ? genresRaw.split(',').map((genre) => genre.trim()).filter(Boolean)
      : undefined;

  const totalPages = Number(raw.totalPages);
  return {
    ...book,
    summary: String(raw.summary ?? raw.description ?? '').trim() || undefined,
    author: String(raw.author ?? '').trim() || undefined,
    genres,
    status: String(raw.status ?? '').trim() || undefined,
    chapters,
    totalPages: Number.isFinite(totalPages) && totalPages > 1 ? totalPages : undefined,
  };
}

/** Chapters 2 and on, for a book whose list is paged. */
export async function novelChapterPage(
  plugin: NovelPluginEntry,
  path: string,
  page: number,
): Promise<NovelChapterLink[]> {
  if (page < 2) return [];
  const asked = await ask<{ chapters?: unknown }>(plugin, 'parsePage', [path, String(page)]);
  if (asked.error || !asked.value) return [];
  const rawChapters = Array.isArray(asked.value.chapters) ? (asked.value.chapters as Array<Record<string, unknown>>) : [];
  return rawChapters
    .map((chapter) => ({
      path: String(chapter?.path ?? '').trim(),
      name: String(chapter?.name ?? chapter?.title ?? '').trim(),
      chapterNumber: Number.isFinite(Number(chapter?.chapterNumber)) ? Number(chapter?.chapterNumber) : undefined,
    }))
    .filter((chapter) => chapter.path)
    .map((chapter) => ({ ...chapter, name: chapter.name || 'Chapter' }));
}

/** One chapter's text, as HTML. */
export async function novelChapterText(plugin: NovelPluginEntry, path: string): Promise<string> {
  const asked = await ask<unknown>(plugin, 'parseChapter', [path]);
  if (asked.error) throw new Error(asked.error);
  return typeof asked.value === 'string' ? asked.value : '';
}

/** For tests: the loaded scripts and stores. */
export function clearNovelPluginCache(): void {
  scriptCache.clear();
  storeCache.clear();
}

/** The picker's id for one plugin: `plugin:<repoUrl>#<id>`. */
export const novelPluginKey = (plugin: NovelPluginEntry): string =>
  `plugin:${plugin.url}`;

/** A picker id back to its plugin, given the repositories that were loaded. */
export function novelPluginFromKey(
  key: string,
  repositories: NovelPluginRepository[],
): NovelPluginEntry | null {
  const url = key.startsWith('plugin:') ? key.slice('plugin:'.length) : '';
  if (!url) return null;
  for (const repository of repositories) {
    const found = repository.plugins.find((plugin) => plugin.url === url);
    if (found) return found;
  }
  return null;
}

const REPOSITORIES_KEY = 'praha.novel.repos.v1';

/** The repositories the user added, newest first. */
export function readNovelRepositories(): string[] {
  try {
    const raw = localStorage.getItem(REPOSITORIES_KEY);
    const parsed = raw ? (JSON.parse(raw) as unknown) : [];
    return Array.isArray(parsed) ? parsed.filter((entry): entry is string => typeof entry === 'string') : [];
  } catch {
    return [];
  }
}

export function saveNovelRepositories(repositories: string[]): void {
  try {
    localStorage.setItem(REPOSITORIES_KEY, JSON.stringify([...new Set(repositories)]));
  } catch {
    // Quota: the list stays for this session only.
  }
}

/** Loads every added repository; one that fails is left out, not the rest. */
export async function loadNovelRepositories(repositories: string[]): Promise<NovelPluginRepository[]> {
  const settled = await Promise.allSettled(repositories.map((url) => loadNovelRepository(url)));
  const out: NovelPluginRepository[] = [];
  for (const result of settled) {
    if (result.status === 'fulfilled') out.push(result.value);
  }
  return out;
}
