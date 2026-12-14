// @vitest-environment jsdom
import { beforeEach, describe, expect, it, vi } from 'vitest';

/**
 * Z-Library and WeLib in the Books tab.
 *
 * Both stand behind a browser check — `z-lib.gd` answers "Checking your
 * browser …" and `welib.gl` redirects to `/verify_captcha` (both verified live)
 * — so what is ported is the search, the listing's own host, and the fact that
 * a listing opens in the browser rather than pretending to be read here.
 */
vi.mock('../services/androidBridge', () => ({
  nativeFetchText: vi.fn(),
  isAndroidApp: () => false,
}));
vi.mock('../services/comicsRelay', () => ({ comicsRelayUrl: (path: string) => `https://relay.example${path}` }));

const page = (html: string) => ({ ok: true, status: 200, data: html });

describe('Z-Library and WeLib', () => {
  beforeEach(async () => {
    vi.resetModules();
    const { nativeFetchText } = await import('../services/androidBridge');
    vi.mocked(nativeFetchText).mockReset();
  });

  it('builds each site’s own search url', async () => {
    const { comicBookSiteUrl } = await import('../services/comicBookSites');
    expect(comicBookSiteUrl('zlib', 'the time machine')).toBe('https://z-lib.gd/s/the%20time%20machine');
    expect(comicBookSiteUrl('zlib', 'dune', 'all', 2)).toBe('https://z-lib.gd/s/dune?page=2');
    // WeLib is Anna's Archive's own mirror: the same search, its own host.
    expect(comicBookSiteUrl('welib', 'dune', 'en', 1, true)).toBe(
      'https://welib.gl/search?content=book_fiction&content=book_nonfiction&q=dune&lang=en',
    );
  });

  it('opens a listing in the browser on both, and never here', async () => {
    const { listingOpensInBrowser } = await import('../services/comicBookSites');
    expect(listingOpensInBrowser('zlib')).toBe(true);
    expect(listingOpensInBrowser('welib')).toBe(true);
    expect(listingOpensInBrowser('annasarchive')).toBe(false);
    expect(listingOpensInBrowser('oceanofpdf')).toBe(false);
  });

  it('reads Z-Library’s results: a `/book/` link is a title, its navigation is not', async () => {
    const { nativeFetchText } = await import('../services/androidBridge');
    vi.mocked(nativeFetchText).mockResolvedValue(page(`
      <div class="book-item">
        <a href="/book/1234/the-time-machine">The Time Machine (EPUB)</a>
      </div>
      <a href="/book/1234/the-time-machine/reviews">Reviews</a>
      <a href="/book/9999">A Book With No Slug</a>
      <a href="/s/science-fiction">Science fiction</a>`));
    const { loadComicBookSite } = await import('../services/comicBookSites');
    const result = await loadComicBookSite('zlib', 'the time machine', 'en', 1, true);
    expect(result.items.map((item) => item.title)).toEqual(['The Time Machine']);
    expect(result.items[0].sourceUrl).toBe('https://z-lib.gd/book/1234/the-time-machine');
    expect(result.items[0].source).toBe('zlib');
    expect(result.hasMore).toBe(true);
  });

  it('reads WeLib’s results the way Anna’s Archive lists them', async () => {
    const { nativeFetchText } = await import('../services/androidBridge');
    vi.mocked(nativeFetchText).mockResolvedValue(page(`
      <a href="/md5/abc123def456">Download The Time Machine: A Novel</a>
      <a href="/search?q=other">Other books</a>`));
    const { loadComicBookSite } = await import('../services/comicBookSites');
    const result = await loadComicBookSite('welib', 'time machine', 'en', 1, true);
    expect(result.items).toHaveLength(1);
    expect(result.items[0].sourceUrl).toBe('https://welib.gl/md5/abc123def456');
    expect(result.items[0].title).toBe('The Time Machine: A Novel');
  });

  it('says so when the site answers its browser check', async () => {
    const { ReadingVerificationRequired } = await import('../services/readingRelay');
    const { nativeFetchText } = await import('../services/androidBridge');
    vi.mocked(nativeFetchText).mockResolvedValue({
      ok: true, status: 200, data: '<html><head><title>Checking your browser ...</title></head></html>',
    });
    const { fetchReadingPage } = await import('../services/readingRelay');
    await expect(fetchReadingPage('zlib', 'https://z-lib.gd/s/dune')).rejects.toBeInstanceOf(ReadingVerificationRequired);
  });
});
