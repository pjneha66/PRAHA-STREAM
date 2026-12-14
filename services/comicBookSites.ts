import { load } from 'cheerio';
import { openPublicationUrl, openReaderFile } from './androidBridge';
import { fetchReadingPage } from './readingRelay';
import type { BookFile } from './archiveService';
import type { ComicLanguageFilter } from './comicLanguages';
import type { SankaTitle, SankaTitlesPage } from './sankaService';

export const COMIC_BOOK_SITES = {
  annasarchive: { label: 'Anna’s Archive', origin: 'https://annas-archive.gl' },
  // WeLib is Anna's Archive's own mirror: the same `/md5/` listings, its own host.
  welib: { label: 'WeLib', origin: 'https://welib.gl' },
  // Z-Library's public host; `/book/<id>/<slug>` is one title.
  zlib: { label: 'Z-Library', origin: 'https://z-lib.gd' },
  oceanofpdf: { label: 'OceanofPDF', origin: 'https://theoceanofpdf.com' },
  comicsall: { label: 'Comics-All', origin: 'https://comics-all.com' },
  getcomics: { label: 'GetComics', origin: 'https://getcomics.org' },
};

export type ComicBookSite = keyof typeof COMIC_BOOK_SITES;

export function isComicDownloadSite(source: ComicBookSite): boolean {
  return source === 'comicsall' || source === 'getcomics';
}

const CATALOG_MARKUP = {
  annasarchive: { link: 'a[href^="/md5/"]', card: '', image: '', next: '' },
  welib: { link: 'a[href^="/md5/"]', card: '', image: '', next: '' },
  // Z-Library's results are its own markup, which a browser check hides from
  // an HTTP fetch: the link shape is what is known, not the classes.
  zlib: { link: 'a[href*="/book/"]', card: '', image: '', next: '' },
  oceanofpdf: { link: '.wp-block-post-title a[href]', card: '.wp-block-post', image: '.wp-block-post-featured-image img', next: '.wp-block-query-pagination-next' },
  comicsall: { link: '.preview-title[href]', card: '.preview-in', image: 'img', next: '.pagi-nav' },
  getcomics: { link: 'article.post:not(.category-news, .category-sponsored) .post-title a[href]', card: 'article.post', image: '.post-header-image img', next: '.page-contents .page-numbers' },
};

export function isComicBookSite(source: string): source is ComicBookSite {
  return Object.hasOwn(COMIC_BOOK_SITES, source);
}

/**
 * A site whose listing opens in the browser rather than in the app.
 *
 * Z-Library answers a JavaScript check and hands files only to a signed-in
 * session, and WeLib's `/verify_captcha` stands in front of its pages too, so
 * a listing is opened where the browser can pass the check — never pretended
 * to be read here.
 */
export function listingOpensInBrowser(source: ComicBookSite): boolean {
  return source === 'zlib' || source === 'welib';
}

export function comicBookSiteUrl(source: ComicBookSite, query: string, language: ComicLanguageFilter = 'all', page = 1, books = false): string {
  const url = new URL('/', COMIC_BOOK_SITES[source].origin);
  if (source === 'zlib') {
    url.pathname = `/s/${encodeURIComponent(query)}`;
    if (page > 1) url.searchParams.set('page', String(page));
  } else if (source === 'annasarchive' || source === 'welib') {
    url.pathname = '/search';
    if (books) {
      url.searchParams.append('content', 'book_fiction');
      url.searchParams.append('content', 'book_nonfiction');
    } else url.searchParams.set('content', 'book_comic');
    if (query) url.searchParams.set('q', query);
    if (language !== 'all') url.searchParams.set('lang', language);
    if (page > 1) url.searchParams.set('page', String(page));
  } else if (source === 'oceanofpdf') {
    url.searchParams.set('s', query || (books ? 'books' : 'comics'));
    if (page > 1) url.searchParams.set('paged', String(page));
  } else if (!query || source === 'getcomics') {
    if (page > 1) url.pathname = `/page/${page}/`;
    if (query) url.searchParams.set('s', query);
  } else {
    url.pathname = '/index.php';
    url.search = new URLSearchParams({ do: 'search', subaction: 'search', story: query }).toString();
    if (page > 1 && source === 'comicsall') {
      url.searchParams.set('search_start', String(page));
      url.searchParams.set('result_from', String((page - 1) * 150 + 1));
    }
  }
  return url.href;
}

export async function openComicBookSite(url: string): Promise<boolean> {
  return openPublicationUrl(url);
}

export async function loadComicBookSite(source: ComicBookSite, query: string, language: ComicLanguageFilter, page: number, books = false): Promise<SankaTitlesPage> {
  if (source !== 'annasarchive' && language !== 'all' && !(language === 'en' && (isComicDownloadSite(source) || books))) {
    return { page, items: [], hasMore: false };
  }
  const url = comicBookSiteUrl(source, query, language, page, books);
  const $ = load(await fetchReadingPage(source, url));
  const origin = COMIC_BOOK_SITES[source].origin;
  const items = new Map<string, SankaTitle>();
  const markup = CATALOG_MARKUP[source];
  const normalize = (value: string) => value.normalize('NFKD').toLowerCase().replace(/[\u0300-\u036f]/g, '').replace(/[^\p{L}\p{N}]+/gu, ' ');
  const terms = normalize(query).split(' ').filter(Boolean);
  $(markup.link).each((_, link) => {
    const href = $(link).attr('href');
    const title = $(link).text().trim().replace(/^Download\s+/i, '').replace(/\s*\((?:pdf|epub|mobi|azw3|fb2|djvu|txt)\)\s*$/i, '');
    if (!href || !title) return;
    let detail: URL;
    try { detail = new URL(href, origin); } catch { return; }
    if (detail.origin !== origin || detail.username || detail.password || items.has(detail.pathname)) return;
    // Z-Library's anchors carry its navigation as well as its books: only a
    // `/book/<id>/<slug>` is a title.
    // A title is `/book/<id>/<slug>`: its reviews and its other tabs hang
    // under that path, and they are not a second book.
    if (source === 'zlib' && !/^\/book\/\d+\/[^/]+\/?$/.test(detail.pathname)) return;
    const card = markup.card ? $(link).closest(markup.card) : null;
    const image = card?.find(markup.image).first();
    const imageSrc = image?.attr('data-lazy-src') || image?.attr('data-src') || image?.attr('src');
    if (source === 'oceanofpdf' && books) {
      if (card?.hasClass('category-blog')) return;
      const metadata = normalize([title, card?.find('.wp-block-post-author-name').text(), image?.attr('alt'), imageSrc?.split('/').pop()].filter(Boolean).join(' '));
      if (!terms.every((term) => metadata.includes(term))) return;
    }
    let poster: string | undefined;
    try {
      const cover = imageSrc && new URL(imageSrc, url);
      if (cover && cover.protocol === 'https:' && !cover.username && !cover.password) poster = cover.href;
    } catch { /* Missing cover. */ }
    const slug = detail.pathname;
    items.set(slug, {
      id: `${source}:${slug}`, slug, title, sourceUrl: detail.href, kind: 'comic', source,
      poster,
      summary: card?.find('.wp-block-post-excerpt__excerpt').text().trim(),
      genres: [],
    });
  });
  return {
    page, items: [...items.values()],
    // Z-Library pages with `?page=`, while its own link is the one to match.
    hasMore: source === 'zlib' ? Boolean(query) && items.size > 0
      : source === 'oceanofpdf' ? $(markup.next).length > 0
      : Boolean(markup.next) && $(markup.next).find('a').toArray().some((link) => {
        const target = $(link).attr('href');
        return target === comicBookSiteUrl(source, query, language, page + 1)
          || $(link).text().trim() === String(page + 1);
      }),
  };
}


const fileExtension = /\.(pdf|epub|cbz|cbr|zip|rar)$/i;

export async function loadPublicationFiles(source: ComicBookSite, location: string): Promise<BookFile[]> {
  const page = new URL(location);
  if (page.origin !== COMIC_BOOK_SITES[source].origin || page.username || page.password) return [];
  const $ = load(await fetchReadingPage(source, page.href));
  const files = new Map<string, BookFile>();
  const add = (href: string | undefined, mayRedirect = false) => {
    if (!href) return;
    try {
      const url = new URL(href, page);
      if (url.protocol !== 'https:' || url.username || url.password) return;
      const format = url.pathname.match(fileExtension)?.[1]?.toUpperCase();
      if (!format && !mayRedirect) return;
      if (mayRedirect && (url.origin !== page.origin || !url.pathname.startsWith('/dls/'))) return;
      files.set(url.href, {
        name: format ? decodeURIComponent(url.pathname.split('/').pop() || format) : 'Read comic',
        format: format || 'Comic',
        url: url.href,
      });
    } catch { /* Ignore malformed links. */ }
  };
  const content = $('article, main, .fullstory, .comics_full');
  (content.length ? content : $('body')).find('a[href]').each((_, link) => {
    add($(link).attr('href'), source === 'getcomics' && $(link).is('a.aio-red[title="DOWNLOAD NOW"]'));
  });
  return [...files.values()];
}

export async function readPublicationIssue(source: ComicBookSite, url: string, isCurrent = () => true): Promise<boolean> {
  const files = await loadPublicationFiles(source, url);
  const bestFile = files.find((file) => file.format !== 'ZIP' && file.format !== 'RAR') || files[0];
  if (!isCurrent()) return false;
  if (bestFile) return openReaderFile(bestFile.url);
  throw new Error('This listing has no direct reader file. Try another source or open the listing.');
}
