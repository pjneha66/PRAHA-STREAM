import ePub from 'epubjs';
import { htmlToParagraphs } from './ecosystems/reading';
import type { Novel, NovelChapter } from './novelService';

/**
 * A book on this device: VyseTV's `local_epub.dart` and `novel_library.dart`.
 *
 * An `.epub` is a ZIP of XHTML chapters, and `epubjs` is what reads both. The
 * file itself is kept in IndexedDB — a book is far past what localStorage will
 * hold — and its metadata and chapter list go there with it, so the shelf can
 * paint before a book is opened.
 */

const DB_NAME = 'praha.epub.v1';
const STORE = 'books';

/** What the shelf knows about one kept book, without opening it. */
export interface LocalBook {
  /** Its key on this device: `local:<uuid>`. */
  id: string;
  title: string;
  author?: string;
  cover?: string;
  /** Chapter labels, in spine order — the list a book opens to. */
  chapters: string[];
  addedAt: number;
}

interface StoredBook extends LocalBook {
  /** The `.epub` itself, as its bytes. */
  bytes: ArrayBuffer;
}

function openDb(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(DB_NAME, 1);
    request.onupgradeneeded = () => {
      const db = request.result;
      if (!db.objectStoreNames.contains(STORE)) db.createObjectStore(STORE, { keyPath: 'id' });
    };
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error ?? new Error('IndexedDB is unavailable.'));
  });
}

function run<T>(mode: IDBTransactionMode, work: (store: IDBObjectStore) => IDBRequest<T>): Promise<T> {
  return openDb().then((db) => new Promise<T>((resolve, reject) => {
    const tx = db.transaction(STORE, mode);
    const request = work(tx.objectStore(STORE));
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error ?? new Error('The book store failed.'));
    tx.oncomplete = () => db.close();
  }));
}

/** One book, or `undefined` when it is not kept (or the store is shut). */
export async function readLocalBook(id: string): Promise<StoredBook | undefined> {
  try {
    return await run<StoredBook | undefined>('readonly', (store) => store.get(id));
  } catch {
    return undefined;
  }
}

/** The shelf: every kept book, without its bytes. */
export async function listLocalBooks(): Promise<LocalBook[]> {
  const books = await readAll();
  return books
    .map(({ bytes: _bytes, ...book }) => book)
    .sort((a, b) => b.addedAt - a.addedAt);
}

async function readAll(): Promise<StoredBook[]> {
  try {
    return (await run<StoredBook[]>('readonly', (store) => store.getAll())) ?? [];
  } catch {
    return [];
  }
}

export async function removeLocalBook(id: string): Promise<void> {
  try {
    await run('readwrite', (store) => store.delete(id));
  } catch {
    // Nothing to remove, or the store is shut.
  }
}

/** The chapters a book's spine holds, by its label or its place in it. */
async function chaptersOfBook(book: ReturnType<typeof ePub>): Promise<string[]> {
  const nav = await book.loaded.navigation.catch(() => null);
  const labels = new Map<string, string>();
  for (const item of nav?.toc ?? []) {
    if (item.href) labels.set(String(item.href).split('#')[0], String(item.label ?? '').trim());
  }
  const spine = (book.spine as unknown as { spineItems?: Array<{ href: string; index: number }> })?.spineItems ?? [];
  return spine.map((item, index) => {
    const href = String(item.href ?? '').split('#')[0];
    return labels.get(href) || `Chapter ${index + 1}`;
  });
}

/** A cover, as a data URL: `epubjs` answers one when the book has a cover. */
async function coverOfBook(book: ReturnType<typeof ePub>): Promise<string | undefined> {
  try {
    const url = await book.coverUrl();
    return typeof url === 'string' && url ? url : undefined;
  } catch {
    return undefined;
  }
}

/**
 * Adds one `.epub` to the shelf: its metadata, its chapter list and its bytes.
 * A file `epubjs` cannot open is refused here rather than kept and failing
 * later, when a reader taps it.
 */
export async function addLocalEpub(file: File): Promise<LocalBook> {
  const bytes = await file.arrayBuffer();
  const book = ePub(bytes.slice(0));
  const meta = await book.loaded.metadata.catch(() => null);
  const title = String(meta?.title ?? '').trim() || file.name.replace(/\.epub$/i, '');
  if (!title) throw new Error('That file has no title.');
  const chapters = await chaptersOfBook(book);
  if (!chapters.length) throw new Error('That file has no chapters.');
  const cover = await coverOfBook(book);
  const id = `local:${Date.now().toString(36)}${Math.random().toString(36).slice(2, 8)}`;
  const stored: StoredBook = {
    id,
    title,
    author: String(meta?.creator ?? '').trim() || undefined,
    cover,
    chapters,
    addedAt: Date.now(),
    bytes,
  };
  await run('readwrite', (store) => store.put(stored));
  const { bytes: _bytes, ...shelf } = stored;
  return shelf;
}

/** A kept book as the Novels page's own shape, so it lists beside its sources. */
export const localBookAsNovel = (book: LocalBook): Novel => ({
  title: book.title,
  url: book.id,
  source: undefined,
  cover: book.cover,
  author: book.author,
});

/** Its chapters as the reader's own shape. */
export const localBookChapters = (book: LocalBook): NovelChapter[] =>
  book.chapters.map((label, index) => ({ title: label, url: `${book.id}#${index}` }));

/**
 * A chapter url as the book it belongs to and its place in the spine.
 *
 * `local:abc#2` is the third chapter of `local:abc`, and the id keeps its
 * `local:` prefix: that is the key the store holds, so a chapter that dropped
 * it looked a kept book up by its bare uuid and called it gone.
 */
export function localChapterTarget(url: string): { id: string; index: number } | null {
  if (!url.startsWith('local:')) return null;
  const [id, index] = url.split('#');
  return { id, index: Number(index) || 0 };
}

/**
 * One chapter's text, as paragraphs.
 *
 * The chapter is loaded through `epubjs`, which hands back the XHTML; the same
 * `htmlToParagraphs` the extension readers use turns it into paragraphs, so a
 * locally kept book reads exactly like a fetched one.
 */
export async function localChapterText(id: string, chapterIndex: number): Promise<string[]> {
  const stored = await readLocalBook(id);
  if (!stored) throw new Error('This book is no longer on this device.');
  const book = ePub(stored.bytes.slice(0));
  await book.ready;
  // The spine must be in before a section is asked for: until it is, the
  // section carries no reader of its own and falls back to an XHR against a
  // file that is not there ("Empty Response" live).
  await (book as unknown as { loaded: { spine: Promise<unknown> } }).loaded.spine;
  const spine = book.spine as unknown as { get: (index: number) => { href: string } | undefined };
  const section = spine.get(chapterIndex);
  if (!section) throw new Error('This chapter is missing from the file.');
  // `book.load` reads the chapter out of the file that is already here; the
  // section's own `render` looked for it over the network instead.
  const document = await book.load(String(section.href)) as Document | null;
  const html = document?.documentElement?.outerHTML ?? '';
  const paragraphs = htmlToParagraphs(html);
  if (!paragraphs.length) throw new Error('This chapter has no readable text.');
  return paragraphs;
}
