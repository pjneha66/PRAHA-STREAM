// @vitest-environment jsdom
import { describe, expect, it } from 'vitest';
import { localBookAsNovel, localBookChapters, localChapterTarget } from '../services/localEpub';

/**
 * The shelf's own shapes, which do not open a file: the `.epub` path itself
 * needs `epubjs` over real bytes and IndexedDB, and both are exercised on a
 * device. What is pinned here is the seam between the shelf and the reader.
 */
describe('a book on this device', () => {
  const book = {
    id: 'local:abc',
    title: 'The Moonstone',
    author: 'Wilkie Collins',
    cover: 'blob:cover',
    chapters: ['Prologue', 'Chapter 1', 'Chapter 2'],
    addedAt: 1,
  };

  it('lists beside its sources with its own key', () => {
    const novel = localBookAsNovel(book);
    expect(novel.url).toBe('local:abc');
    expect(novel.title).toBe('The Moonstone');
    expect(novel.author).toBe('Wilkie Collins');
    // No `source` and no `ecoKey`: it is not a network reader.
    expect(novel.source).toBeUndefined();
    expect(novel.ecoKey).toBeUndefined();
  });

  it('gives each chapter its place in the spine', () => {
    const chapters = localBookChapters(book);
    expect(chapters.map((chapter) => chapter.title)).toEqual(['Prologue', 'Chapter 1', 'Chapter 2']);
    expect(chapters[1].url).toBe('local:abc#1');
  });

  it('reads a chapter url back as the book the store holds it under', () => {
    // The key keeps its `local:` prefix: the store is keyed by it, so a chapter
    // that dropped it opened a shelf book and was told it was gone.
    expect(localChapterTarget('local:abc#1')).toEqual({ id: 'local:abc', index: 1 });
    expect(localChapterTarget('local:abc')).toEqual({ id: 'local:abc', index: 0 });
    expect(localChapterTarget('https://site.example/book/2')).toBeNull();
  });
});
