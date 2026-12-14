import { load, type CheerioAPI } from 'cheerio';
import { nativeFetchText } from './androidBridge';
import { base64UrlBytes, mangaHubAccess, mangaHubDataSourceKey, mangaHubPageUrls, openSealedList, sealedParts, unpackJs } from './jsPacker';
import { pluginFetch } from './pluginTransport';
import { mangaPlusChapters, mangaPlusPages, mangaPlusTitles } from './mangaPlus';
import { fetchReadingPage } from './readingRelay';
import type { MangaSite } from './mangaSites';

/**
 * The five biggest parser families in VyseTV's manga roster, ported.
 *
 * Each function here mirrors one class in `lib/data/manga/sites/`, and the
 * selectors are copied from it rather than guessed: Madara
 * (`madara.dart`), MangaThemesia (`themesia.dart`), one-series sites
 * (`one_series.dart`), Blogger sites (`blogger.dart`), GigaViewer
 * (`gigaviewer.dart`). Together they are the engines of 239 of the 264 sites
 * in `mangaSites.ts`.
 *
 * Pages come through `fetchReadingPage`, the same path the rest of the reader
 * uses: the native bridge on Android, the relay where the bridge is absent.
 */

export interface MangaCard {
  /** Stable within the site: its absolute series URL. */
  id: string;
  url: string;
  title: string;
  cover?: string;
  author?: string;
}

export interface MangaChapterLink {
  url: string;
  title: string;
  number?: number;
}

export type MangaEngineId =
  | 'Madara' | 'Themesia' | 'OneSeries' | 'BloggerSite' | 'GigaViewer'
  | 'FoOlSlide' | 'Guya' | 'MangaPark' | 'MangaBats' | 'MangaKatana' | 'MangaTown' | 'FlameComics'
  | 'FoxHere' | 'MangaHubSite' | 'MangaPlus';

/** The engines this module actually parses. */
export const ENGINE_FAMILIES: ReadonlySet<MangaEngineId> = new Set<MangaEngineId>([
  'Madara', 'Themesia', 'OneSeries', 'BloggerSite', 'GigaViewer', 'FoOlSlide', 'Guya',
  'MangaPark', 'MangaBats', 'MangaKatana', 'MangaTown', 'FlameComics', 'FoxHere', 'MangaHubSite',
  'MangaPlus',
]);

export const hasEngine = (engine: string): engine is MangaEngineId =>
  ENGINE_FAMILIES.has(engine as MangaEngineId);

const UA = {
  'User-Agent': 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0 Mobile Safari/537.36',
};

const clean = (value?: string | null): string =>
  (value || '').replace(/\s+/g, ' ').trim();

const absolute = (href: string | undefined, base: string): string => {
  if (!href) return '';
  try {
    return new URL(href, base).toString();
  } catch {
    return '';
  }
};

/** "Chapter 12.5", "Ch. 4", "Vol.2 Ch.7" → 12.5, 4, 7. */
export function chapterNumberOf(...candidates: Array<string | undefined>): number | undefined {
  for (const candidate of candidates) {
    if (!candidate) continue;
    const match = candidate.match(/(?:chapter|chap|ch\.?|episode|ep\.?|#)\s*(\d+(?:\.\d+)?)/i)
      ?? candidate.match(/(\d+(?:\.\d+)?)/);
    if (match) {
      const value = Number(match[1]);
      if (Number.isFinite(value)) return value;
    }
  }
  return undefined;
}

/** A page's HTML, through the reader's own path. */
export async function enginePage(site: MangaSite, url: string, headers?: Record<string, string>): Promise<CheerioAPI> {
  const html = await fetchReadingPage(site.engine === 'OneSeries' ? 'oneseries' : site.id, url, headers ? { ...UA, ...headers } : UA);
  return load(html);
}

async function engineText(site: MangaSite, url: string, headers?: Record<string, string>): Promise<string> {
  return fetchReadingPage(site.engine === 'OneSeries' ? 'oneseries' : site.id, url, headers ? { ...UA, ...headers } : UA);
}

/**
 * A form POST, straight through the native bridge: `fetchReadingPage` only
 * forwards headers, so a body cannot ride on it. Two sites answer nothing but
 * a form (`FoOlSlide`'s search and its adult question).
 */
async function engineTextPost(url: string, body: Record<string, string>): Promise<string> {
  const answer = await nativeFetchText(url, {
    method: 'POST',
    headers: { ...UA, 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams(body).toString(),
    timeoutMs: 8000,
  });
  if (!answer.ok || !answer.data) throw new Error(`HTTP ${answer.status}`);
  return answer.data;
}

async function engineJson(site: MangaSite, url: string): Promise<Record<string, any> | null> {
  try {
    const body = await engineText(site, url);
    return JSON.parse(body) as Record<string, any>;
  } catch {
    return null;
  }
}

const imageOf = ($: CheerioAPI, element: ReturnType<CheerioAPI>, base: string): string | undefined => {
  const img = element.find('img').first();
  const src = img.attr('data-src') || img.attr('data-lazy-src') || img.attr('src') || '';
  const absoluteSrc = absolute(src.trim(), base);
  return absoluteSrc && !absoluteSrc.startsWith('data:') ? absoluteSrc : undefined;
};

// ── Madara ───────────────────────────────────────────────────────────────────
// `madara.dart`: WordPress's manga theme and the one most scanlation sites run
// on. Its search is `?s=&post_type=wp-manga`, its cards are
// `.c-tabs-item__content` rows, and a series' chapter list is often fetched
// afterwards over `ajax/chapters/`.

const MADARA_CARDS = '.c-tabs-item__content, .page-item-detail, .manga-item, .page-listing-item .col-6, .row.c-tabs-item';

function madaraPage(page: number): string {
  return page > 1 ? `page/${page}/` : '';
}

function madaraCards($: CheerioAPI, base: string): MangaCard[] {
  const out: MangaCard[] = [];
  const seen = new Set<string>();
  $(MADARA_CARDS).each((_, element) => {
    const card = $(element);
    const anchor = card.find('.post-title a, h3 a, h4 a, h5 a, .manga-title a, .item-summary a').first()
      .length ? card.find('.post-title a, h3 a, h4 a, h5 a, .manga-title a, .item-summary a').first() : card.find('a[href]').first();
    const url = absolute(anchor.attr('href'), base);
    const title = clean(anchor.text()) || clean(anchor.attr('title'));
    if (!url || !title || seen.has(url)) return;
    seen.add(url);
    out.push({ id: url, url, title, cover: imageOf($, card, base) });
  });
  return out;
}

async function madaraSearch(site: MangaSite, query: string, page: number): Promise<MangaCard[]> {
  const url = `${site.base}/${madaraPage(page)}?s=${encodeURIComponent(query)}&post_type=wp-manga`;
  return madaraCards(await enginePage(site, url), site.base);
}

async function madaraList(site: MangaSite, list: string, page: number): Promise<MangaCard[]> {
  const order = list === 'Popular' ? 'views' : 'latest';
  const url = `${site.base}/${madaraPage(page)}?s=&post_type=wp-manga&m_orderby=${order}`;
  return madaraCards(await enginePage(site, url), site.base);
}

async function madaraChapters(site: MangaSite, url: string): Promise<MangaChapterLink[]> {
  const $ = await enginePage(site, url);
  const collect = (root: CheerioAPI) => {
    const chapters: MangaChapterLink[] = [];
    root('li.wp-manga-chapter').each((_, element) => {
      const row = root(element);
      const anchor = row.find('a').first();
      const link = absolute(anchor.attr('href'), site.base);
      if (!link) return;
      // A paid chapter carries no link to read, or a coin or a lock on it.
      const locked = row.hasClass('premium-block')
        || (row.find('.premium, .coin, i.fa-lock').length > 0 && !link.includes('/chapter'));
      if (locked) return;
      const title = clean(row.find('.chapter-release-date, .chapter-title, a').first().text()) || clean(anchor.text());
      chapters.push({ url: link, title, number: chapterNumberOf(title, link) });
    });
    return chapters;
  };

  const direct = collect($);
  if (direct.length) return direct;

  // Most sites load the list afterwards: from the series' own `ajax/chapters/`.
  try {
    const ajax = load(await engineText(site, `${url}ajax/chapters/`, {
      Referer: url, 'X-Requested-With': 'XMLHttpRequest',
    }));
    const fetched = collect(ajax);
    if (fetched.length) return fetched;
  } catch {
    // The series page itself is all this site offers.
  }
  return [];
}

async function madaraPages(site: MangaSite, url: string): Promise<string[]> {
  const $ = await enginePage(site, url);
  const pages: string[] = [];
  $('.reading-content img, .page-break img, img.wp-manga-chapter-img, .read-container img').each((_, element) => {
    const img = $(element);
    const src = img.attr('data-src') || img.attr('src') || '';
    const full = absolute(src.trim(), site.base);
    if (full && !pages.includes(full)) pages.push(full);
  });
  return pages;
}

// ── MangaThemesia ────────────────────────────────────────────────────────────
// `themesia.dart`: `#chapterlist` for chapters, and `ts_reader.run({...})` for
// the pictures — a JSON blob inside the page rather than `<img>` tags.

const THEMESIA_CARDS = '.bsx, .bs .bsx, .listupd .bs, .listupd .utao .uta, .film-list .flw-item';

async function themesiaDir(site: MangaSite): Promise<string> {
  try {
    const $ = await enginePage(site, `${site.base}/`);
    const counts = new Map<string, number>();
    $('.bsx a[href], .bs a[href], .listupd a[href]').each((_, element) => {
      const href = absolute($(element).attr('href'), site.base);
      if (!href) return;
      const segment = new URL(href).pathname.split('/').filter(Boolean)[0];
      if (segment) counts.set(segment, (counts.get(segment) ?? 0) + 1);
    });
    const top = [...counts.entries()].sort((a, b) => b[1] - a[1])[0];
    return top?.[0] ?? 'manga';
  } catch {
    return 'manga';
  }
}

function themesiaCards($: CheerioAPI, base: string): MangaCard[] {
  const out: MangaCard[] = [];
  const seen = new Set<string>();
  $(THEMESIA_CARDS).each((_, element) => {
    const card = $(element);
    const anchor = card.find('a[href]').first();
    const url = absolute(anchor.attr('href'), base);
    let title = clean(card.find('.tt, .ntitle, h3, h4, .title').first().text());
    if (!title) title = clean(anchor.attr('title'));
    if (!url || !title || seen.has(url)) return;
    seen.add(url);
    out.push({ id: url, url, title, cover: imageOf($, card, base) });
  });
  return out;
}

async function themesiaSearch(site: MangaSite, query: string, page: number): Promise<MangaCard[]> {
  const q = encodeURIComponent(query);
  const first = themesiaCards(await enginePage(site, page > 1 ? `${site.base}/page/${page}/?s=${q}` : `${site.base}/?s=${q}`), site.base);
  if (first.length || page > 1) return first;
  try {
    const dir = await themesiaDir(site);
    return themesiaCards(await enginePage(site, `${site.base}/${dir}/?title=${q}&page=${page}`), site.base);
  } catch {
    return first;
  }
}

async function themesiaList(site: MangaSite, list: string, page: number): Promise<MangaCard[]> {
  const dir = await themesiaDir(site);
  const order = list === 'Popular' ? 'popular' : 'update';
  return themesiaCards(await enginePage(site, `${site.base}/${dir}/?page=${page}&order=${order}`), site.base);
}

async function themesiaChapters(site: MangaSite, url: string): Promise<MangaChapterLink[]> {
  const $ = await enginePage(site, url);
  const chapters: MangaChapterLink[] = [];
  const seen = new Set<string>();
  $('#chapterlist li, .eplister li, .cl li').each((_, element) => {
    const row = $(element);
    const anchor = row.find('a[href]').first();
    const link = absolute(anchor.attr('href'), site.base);
    if (!link || seen.has(link)) return;
    seen.add(link);
    const title = clean(row.find('.chapternum, .epl-num, .lchx').first().text()) || clean(anchor.text());
    const declared = Number(row.attr('data-num'));
    chapters.push({ url: link, title, number: Number.isFinite(declared) ? declared : chapterNumberOf(title, link) });
  });
  return chapters;
}

/** `ts_reader.run({...})`, then the `"images": [...]` inside it. */
export async function themesiaPagesFromHtml(html: string, base: string): Promise<string[]> {
  const blob = html.match(/ts_reader\.run\((\{[\s\S]*?\})\);/)?.[1];
  if (blob) {
    try {
      const parsed = JSON.parse(blob) as { sources?: Array<{ images?: string[] }> };
      for (const source of parsed.sources ?? []) {
        const images = (source.images ?? []).map((image) => absolute(String(image), base)).filter(Boolean);
        if (images.length) return images;
      }
    } catch {
      const list = blob.match(/"images"\s*:\s*\[([\s\S]*?)\]/)?.[1];
      if (list) {
        const images = [...list.matchAll(/"([^"]+)"/g)]
          .map((match) => absolute(match[1].replace(/\\\//g, '/'), base))
          .filter(Boolean);
        if (images.length) return images;
      }
    }
  }
  const $ = load(html);
  const pages: string[] = [];
  $('#readerarea img, .reader-area img, .rdminimal img').each((_, element) => {
    const src = $(element).attr('src') || $(element).attr('data-src') || '';
    const full = absolute(src.trim(), base);
    if (full && !/\.(svg|gif)$/i.test(full) && !pages.includes(full)) pages.push(full);
  });
  return pages;
}

async function themesiaPages(site: MangaSite, url: string): Promise<string[]> {
  return themesiaPagesFromHtml(await engineText(site, url), site.base);
}

// ── OneSeries ────────────────────────────────────────────────────────────────
// `one_series.dart`: a site for one series. Its home page is the series, and a
// chapter's link numbers it (`chapter-12`, `/ch-3`).

const ONE_SERIES_LINK = /(chapter|\/ch|episode)[-_/]?\d/i;
/* Copied verbatim from `one_series.dart`: the words a site wraps its title in. */
const ONE_SERIES_NOISE = /^\s*(read|online)\s+|\s*[-–—|:]\s*(read|latest|all|full|new|\[).*$|\s+(manga|manhwa|manhua)\s+(online|series).*$|\s+online\b.*$|\s*\[.*?\]\s*/gi;

/* An error page names itself after its status — live, a Weeb Central proxy
   answered `<title>400 | Weeb Central</title>` and the card below was the only
   thing its site had to show. A status is never a series name. */
const ONE_SERIES_STATUS_TITLE = /^\s*[1-5]\d\d\b/;

async function oneSeriesCard(site: MangaSite): Promise<MangaCard | null> {
  const $ = await enginePage(site, site.base);
  const meta = (property: string) => $(`meta[property="${property}"]`).attr('content') || '';
  let title = clean($('h1').first().text());
  if (!title || title.length > 80) title = clean(meta('og:title'));
  if (!title) title = clean($('title').first().text());
  title = title.replace(ONE_SERIES_NOISE, '').replace(/\s+/g, ' ').trim();
  if (ONE_SERIES_STATUS_TITLE.test(title)) return null;
  const coverSrc = $('meta[property="og:image"]').attr('content')
    || $('.entry-content img, article img, main img, .summary_image img').first().attr('src')
    || '';
  const cover = absolute(coverSrc.trim(), site.base);
  return {
    id: site.base,
    url: site.base,
    title: title || new URL(site.base).hostname,
    cover: cover || undefined,
  };
}

async function oneSeriesChapters(site: MangaSite, url: string): Promise<MangaChapterLink[]> {
  const $ = await enginePage(site, url);
  const chapters: MangaChapterLink[] = [];
  const seen = new Set<string>();
  $('a[href]').each((_, element) => {
    const anchor = $(element);
    const link = absolute(anchor.attr('href'), site.base);
    if (!link || seen.has(link)) return;
    if (!link.startsWith(new URL(site.base).origin)) return;
    const path = new URL(link).pathname;
    if (!ONE_SERIES_LINK.test(path)) return;
    seen.add(link);
    const copy = anchor.clone();
    copy.find('img, svg, .date, time').remove();
    let title = clean(copy.text());
    const number = chapterNumberOf(title, link, path.replace(/-/g, ' '));
    if (!title) title = number !== undefined ? `Chapter ${number}` : path.split('/').filter(Boolean).pop() || 'Chapter';
    if (title.length > 80) title = `Chapter ${number ?? ''}`.trim();
    chapters.push({ url: link, title, number });
  });
  return chapters;
}

// ── BloggerSite ─────────────────────────────────────────────────────────────
// `blogger.dart`: chapters are Blogger posts, read through the JSON feeds.

function bloggerPost(entry: Record<string, any>, base: string): MangaCard {
  const title = clean(entry?.title?.$t) || '';
  const url = clean((entry?.link as Array<{ rel?: string; href?: string }> | undefined)
    ?.find((link) => link.rel === 'alternate')?.href) || '';
  const html = String(entry?.content?.$t ?? entry?.summary?.$t ?? '');
  const src = html.match(/<img[^>]+src="([^"]+)"/)?.[1] || '';
  const cover = absolute(src.replace(/\/s\d+(-c)?\//, '/s400/').replace(/=s\d+(-c)?$/, '=s400'), base);
  return { id: absolute(url, base), url: absolute(url, base), title, cover: cover || undefined };
}

async function bloggerSeriesLabel(site: MangaSite): Promise<string> {
  const feed = await engineJson(site, `${site.base}/feeds/posts/summary?alt=json&max-results=0`);
  const terms = (feed?.feed?.category as Array<{ term?: string }> | undefined)?.map((entry) => String(entry.term ?? '')) ?? [];
  return terms.find((term) => /chapter/i.test(term)) ?? terms[0] ?? '';
}

async function bloggerSearch(site: MangaSite, query: string, page: number): Promise<MangaCard[]> {
  const label = await bloggerSeriesLabel(site);
  const start = (page - 1) * 30 + 1;
  const path = label
    ? `feeds/posts/default/-/${encodeURIComponent(label)}?alt=json&max-results=30&start-index=${start}&q=${encodeURIComponent(query)}`
    : `feeds/posts/default?alt=json&max-results=30&start-index=${start}&q=${encodeURIComponent(query)}`;
  const feed = await engineJson(site, `${site.base}/${path}`);
  const entries = (feed?.feed?.entry as Array<Record<string, any>> | undefined) ?? [];
  return entries
    .map((entry) => bloggerPost(entry, site.base))
    .filter((card) => card.url && card.title);
}

async function bloggerChapters(site: MangaSite, url: string): Promise<MangaChapterLink[]> {
  const label = await bloggerSeriesLabel(site);
  const feed = label
    ? await engineJson(site, `${site.base}/feeds/posts/default/-/${encodeURIComponent(label)}?alt=json&max-results=150`)
    : await engineJson(site, `${site.base}/feeds/posts/default?alt=json&max-results=150&q=${encodeURIComponent(`"${url}"`)}`);
  const entries = (feed?.feed?.entry as Array<Record<string, any>> | undefined) ?? [];
  return entries
    .map((entry) => bloggerPost(entry, site.base))
    .filter((card) => card.url && card.title)
    .sort((a, b) => (chapterNumberOf(b.title) ?? 0) - (chapterNumberOf(a.title) ?? 0))
    .map((card) => ({ url: card.url, title: card.title, number: chapterNumberOf(card.title, card.url) }));
}

async function bloggerPages(site: MangaSite, url: string): Promise<string[]> {
  const post = url.match(/#post=(\d+)/)?.[1];
  if (post) {
    const feed = await engineJson(site, `${site.base}/feeds/posts/default/${post}?alt=json`);
    const entry = (feed?.feed?.entry as Array<Record<string, any>> | undefined)?.[0];
    const html = String(entry?.content?.$t ?? '');
    const images = [...html.matchAll(/<img[^>]+?src=["']([^"']+)["']/g)]
      .map((match) => absolute(match[1].replace(/&amp;/g, '&').replace(/\/s\d+(-c)?\//, '/s0/'), site.base))
      .filter((image) => image && !/\.(gif|svg)$/i.test(image) && !/logo|icon|avatar|banner/i.test(image));
    if (images.length) return images;
  }
  const $ = await enginePage(site, url);
  const scoped = $('.post-body, .entry-content, #reader, article').first();
  const pages: string[] = [];
  // The post's own images when it has a body, the whole page otherwise.
  const container = scoped.length ? scoped.find('img') : $('img');
  container.each((_, element) => {
    const src = $(element).attr('src') || $(element).attr('data-src') || '';
    const full = absolute(src.trim(), site.base);
    if (full && !/\.(svg|gif)$/i.test(full) && !pages.includes(full)) pages.push(full);
  });
  return pages;
}

// ── GigaViewer ──────────────────────────────────────────────────────────────
// `gigaviewer.dart`: a series page is `/episode/<n>`, and the reader state is
// in an `#episode-json` blob.

async function gigaViewerCards(site: MangaSite): Promise<MangaCard[]> {
  const $ = await enginePage(site, site.base);
  const out: MangaCard[] = [];
  const seen = new Set<string>();
  $('.series-list-item, .search-result-item, li[class*="series"], .test-readable-product-item').each((_, element) => {
    const card = $(element);
    const anchor = card.find('a[href*="/episode/"]').first();
    const url = absolute(anchor.attr('href'), site.base);
    if (!url || seen.has(url)) return;
    seen.add(url);
    const title = clean(card.find('h2, h3, .series-list-title, p').first().text())
      || clean(card.find('img').first().attr('alt'));
    if (!title) return;
    const cover = imageOf($, card, site.base);
    out.push({ id: url, url, title, cover: cover && !cover.includes('spacer') ? cover : undefined });
  });
  return out;
}

async function gigaViewerSearch(site: MangaSite, query: string, page: number): Promise<MangaCard[]> {
  const cards = await gigaViewerCards(site);
  const needle = query.toLowerCase();
  const matched = cards.filter((card) => card.title.toLowerCase().includes(needle));
  return page > 1 ? [] : matched;
}

async function gigaViewerChapters(site: MangaSite, url: string): Promise<MangaChapterLink[]> {
  const $ = await enginePage(site, url);
  const chapters: MangaChapterLink[] = [];
  const seen = new Set<string>();
  $('a[href*="/episode/"]').each((_, element) => {
    const anchor = $(element);
    const link = absolute(anchor.attr('href'), site.base);
    if (!link || seen.has(link)) return;
    seen.add(link);
    const title = clean(anchor.find('h2, h3, h4, p').first().text()) || clean(anchor.text());
    chapters.push({ url: link, title: title || 'Episode', number: chapterNumberOf(title, link) });
  });
  return chapters;
}

async function gigaViewerPages(site: MangaSite, url: string): Promise<string[]> {
  const $ = await enginePage(site, url);
  const raw = $('#episode-json').attr('data-value');
  if (raw) {
    try {
      const parsed = JSON.parse(raw) as { readableProduct?: { page?: Array<{ src?: string }> } };
      const images = (parsed.readableProduct?.page ?? [])
        .map((page) => absolute(String(page.src ?? ''), site.base))
        .filter(Boolean);
      if (images.length) return images;
    } catch {
      // No usable blob — read the page instead.
    }
  }
  const pages: string[] = [];
  $('img[src*="/books/"], .page-image img, img.js-page-image').each((_, element) => {
    const src = $(element).attr('src') || $(element).attr('data-src') || '';
    const full = absolute(src.trim(), site.base);
    if (full && !pages.includes(full)) pages.push(full);
  });
  return pages;
}


// ── FoOlSlide ───────────────────────────────────────────────────────────────
// `more_sites.dart`: a directory and a search form, with the pictures in the
// reader's `var pages`. An adult series asks once, and the answer is a field.

async function foOlSlideCards(site: MangaSite, url: string): Promise<MangaCard[]> {
  const $ = await enginePage(site, url);
  const out: MangaCard[] = [];
  const seen = new Set<string>();
  $('.list .element').each((_, element) => {
    const card = $(element);
    const anchor = card.find('.title a').first();
    const link = absolute(anchor.attr('href'), site.base);
    const title = clean(anchor.text());
    if (!link || !title || seen.has(link)) return;
    seen.add(link);
    out.push({ id: link, url: link, title, cover: imageOf($, card, site.base) });
  });
  return out;
}

async function foOlSlideList(site: MangaSite, list: string, page: number): Promise<MangaCard[]> {
  const path = list === 'Directory' ? 'directory' : 'latest';
  return foOlSlideCards(site, `${site.base}/${path}/${page}/`);
}

async function foOlSlideSearch(site: MangaSite, query: string, page: number): Promise<MangaCard[]> {
  if (page > 1) return [];
  try {
    return foOlSlideCardsFrom(load(await engineTextPost(`${site.base}/search/`, { search: query })), site.base);
  } catch {
    return [];
  }
}

function foOlSlideCardsFrom($: CheerioAPI, base: string): MangaCard[] {
  const out: MangaCard[] = [];
  const seen = new Set<string>();
  $('.list .element').each((_, element) => {
    const card = $(element);
    const anchor = card.find('.title a').first();
    const link = absolute(anchor.attr('href'), base);
    const title = clean(anchor.text());
    if (!link || !title || seen.has(link)) return;
    seen.add(link);
    out.push({ id: link, url: link, title, cover: imageOf($, card, base) });
  });
  return out;
}

async function foOlSlideChapters(site: MangaSite, url: string): Promise<MangaChapterLink[]> {
  const $ = await enginePage(site, url);
  const chapters: MangaChapterLink[] = [];
  const seen = new Set<string>();
  $('.list .element, .chapter-list .element, #chapterlist li').each((_, element) => {
    const row = $(element);
    const anchor = row.find('.title a, a[href*="/series/"]').first();
    const link = absolute(anchor.attr('href'), site.base);
    if (!link || seen.has(link)) return;
    seen.add(link);
    const title = clean(anchor.text()) || clean(row.find('.title').first().text());
    chapters.push({ url: link, title: title || 'Chapter', number: chapterNumberOf(title, link) });
  });
  return chapters;
}

/** The reader's own `var pages = [...]`, then the `<img>` tags. */
export function foOlSlidePagesFromHtml(html: string, base: string): string[] {
  const declared = html.match(/var\s+pages\s*=\s*\[([\s\S]*?)\]/)?.[1];
  if (declared) {
    const images = [...declared.matchAll(/["']([^"']+)["']/g)]
      .map((match) => absolute(match[1].trim(), base))
      .filter(Boolean);
    if (images.length) return images;
  }
  const $ = load(html);
  const pages: string[] = [];
  $('img.open, .web_pictures img.web_img').each((_, element) => {
    const src = $(element).attr('src') || $(element).attr('data-src') || '';
    const full = absolute(src.trim(), base);
    if (full && !pages.includes(full)) pages.push(full);
  });
  return pages;
}

async function foOlSlidePages(site: MangaSite, url: string): Promise<string[]> {
  const html = await engineText(site, url, { Cookie: 'adult=true' });
  const pages = foOlSlidePagesFromHtml(html, site.base);
  if (pages.length) return pages;
  // An adult chapter shows a question first, and its answer is a field.
  const answer = await engineTextPost(url, { adult: 'true' });
  return foOlSlidePagesFromHtml(answer, site.base);
}

// ── Guya ────────────────────────────────────────────────────────────────────
// `more_sites.dart`: one JSON call lists every series, and the chapter's own
// JSON names its pictures.

async function guyaAll(site: MangaSite): Promise<MangaCard[]> {
  const body = await engineJson(site, `${site.base}/api/get_all_series/`);
  if (!body) return [];
  const out: MangaCard[] = [];
  for (const [title, value] of Object.entries(body)) {
    const entry = value as Record<string, any> | null;
    if (!entry || typeof entry !== 'object' || !entry.slug) continue;
    const url = `${site.base}/read/manga/${entry.slug}/`;
    out.push({
      id: url,
      url,
      title,
      cover: entry.cover ? absolute(String(entry.cover), site.base) : undefined,
      author: typeof entry.author === 'string' ? entry.author : undefined,
    });
  }
  return out;
}

async function guyaChapters(site: MangaSite, url: string): Promise<MangaChapterLink[]> {
  const slug = url.match(/\/read\/manga\/([^/]+)/)?.[1];
  if (!slug) return [];
  const body = await engineJson(site, `${site.base}/api/series/${slug}/`);
  if (!body) return [];
  const groups = (body.groups ?? {}) as Record<string, string>;
  const chapters = (body.chapters ?? {}) as Record<string, { title?: string; groups?: Record<string, string[]> }>;
  const out: MangaChapterLink[] = [];
  for (const number of Object.keys(chapters).sort((a, b) => Number(a) - Number(b))) {
    const entry = chapters[number];
    for (const group of Object.keys(entry?.groups ?? {})) {
      out.push({
        url: `${site.base}/read/manga/${slug}/${number}/1/#${group}`,
        title: `Chapter ${number}`,
        number: Number(number),
      });
    }
  }
  void groups;
  return out;
}

async function guyaPages(site: MangaSite, url: string): Promise<string[]> {
  const match = url.match(/\/read\/manga\/([^/]+)\/([^/]+)\/\d+\/#(.+)$/);
  if (!match) return [];
  const [, slug, number, group] = match;
  const body = await engineJson(site, `${site.base}/api/series/${slug}/`);
  const chapter = (body?.chapters ?? {})[number] as { folder?: string; groups?: Record<string, string[]> } | undefined;
  const files = chapter?.groups?.[group] ?? [];
  return files
    .map((file) => absolute(`${site.base}/media/manga/${slug}/chapters/${chapter?.folder ?? ''}/${group}/${file}`, site.base))
    .filter(Boolean);
}


// ── MangaPark ───────────────────────────────────────────────────────────────
// `custom_sites.dart`: `/search?sort=…`, chapters from `/chapters?offset=…` in
// batches of 200, and `section.chapter-reader` for the pictures.

const mangaparkSeries = /^https:\/\/[^/]*mangapark[^/]*\/manga\/[^/?#]+$/;

async function mangaParkCards(site: MangaSite, url: string): Promise<MangaCard[]> {
  const $ = await enginePage(site, url);
  const out: MangaCard[] = [];
  const seen = new Set<string>();
  $('.original a[href]').each((_, element) => {
    const anchor = $(element);
    const link = absolute(anchor.attr('href'), site.base);
    if (!link || seen.has(link)) return;
    seen.add(link);
    const card = anchor.closest('div, li, article');
    const title = clean(anchor.text()) || clean(anchor.attr('title'));
    if (!title) return;
    out.push({ id: link, url: link, title, cover: imageOf($, card.length ? card : anchor, site.base) });
  });
  return out;
}

async function mangaParkList(site: MangaSite, list: string, page: number): Promise<MangaCard[]> {
  const sort = list === 'Popular' ? 'views' : 'update';
  return mangaParkCards(site, `${site.base}/search?sort=${sort}&page=${page}`);
}

async function mangaParkSearch(site: MangaSite, query: string, page: number): Promise<MangaCard[]> {
  return mangaParkCards(site, `${site.base}/search?q=${encodeURIComponent(query)}&page=${page}`);
}

async function mangaParkChapters(site: MangaSite, url: string): Promise<MangaChapterLink[]> {
  const out: MangaChapterLink[] = [];
  const seen = new Set<string>();
  let offset = 0;
  // The list arrives 200 at a time, and the page says whether more remain.
  for (let guard = 0; guard < 40; guard += 1) {
    const $ = await enginePage(site, `${url}/chapters?lang=EN&offset=${offset}`, { Referer: url });
    $('li.item').each((_, element) => {
      const row = $(element);
      const anchor = row.find('a[href]').first();
      const link = absolute(anchor.attr('href'), site.base);
      if (!link || seen.has(link)) return;
      seen.add(link);
      const label = clean(row.find('a span').first().text());
      const title = label || clean(anchor.attr('title'));
      const declared = Number(row.attr('data-number'));
      out.push({
        url: link,
        title: title || 'Chapter',
        number: Number.isFinite(declared) ? declared : chapterNumberOf(title, link),
      });
    });
    const meta = $('span.chapter-batch-meta');
    if (meta.attr('data-has-more') !== 'true') break;
    offset = Number(meta.attr('data-next-offset')) || offset + 200;
  }
  return out;
}

async function mangaParkPages(site: MangaSite, url: string): Promise<string[]> {
  const $ = await enginePage(site, url);
  const pages: string[] = [];
  $('section.chapter-reader img').each((_, element) => {
    const src = $(element).attr('src') || $(element).attr('data-src') || '';
    const full = absolute(src.trim(), site.base);
    if (full && !pages.includes(full)) pages.push(full);
  });
  return pages;
}

// ── Flame Comics ────────────────────────────────────────────────────────────
// `custom_sites.dart`: everything is in the `__NEXT_DATA__` blob of `/browse`,
// and a chapter's pictures are keys of its `images` object.

const FLAME_CDN = 'https://cdn.flamecomics.xyz/uploads/images/series';

async function flamePageProps(site: MangaSite, url: string): Promise<Record<string, any>> {
  const html = await engineText(site, url);
  const blob = html.match(/<script id="__NEXT_DATA__"[^>]*>([\s\S]*?)<\/script>/)?.[1];
  if (!blob) throw new Error('This site changed its pages.');
  const parsed = JSON.parse(blob) as { props?: { pageProps?: Record<string, any> } };
  return parsed.props?.pageProps ?? {};
}

function flameCard(series: Record<string, any>, base: string): MangaCard {
  const id = String(series.series_id ?? '');
  return {
    id: `${base}/series/${id}`,
    url: `${base}/series/${id}`,
    title: String(series.title ?? ''),
    cover: series.cover ? `${FLAME_CDN}/${id}/${series.cover}?${series.last_edit ?? ''}` : undefined,
    author: Array.isArray(series.author) ? series.author.join(', ') : undefined,
  };
}

async function flameAll(site: MangaSite): Promise<MangaCard[]> {
  const props = await flamePageProps(site, `${site.base}/browse`);
  const series = (props.series ?? []) as Array<Record<string, any>>;
  return series.map((entry) => flameCard(entry, site.base)).filter((card) => card.title);
}

async function flameList(site: MangaSite, list: string, page: number): Promise<MangaCard[]> {
  if (page > 1) return [];
  const props = await flamePageProps(site, `${site.base}/browse`);
  const series = [...((props.series ?? []) as Array<Record<string, any>>)];
  if (list === 'Popular') {
    series.sort((a, b) => Number(a.popularityRank ?? 1e9) - Number(b.popularityRank ?? 1e9));
  } else {
    series.sort((a, b) => Number(b.last_edit ?? 0) - Number(a.last_edit ?? 0));
  }
  return series.map((entry) => flameCard(entry, site.base)).filter((card) => card.title);
}

async function flameChapters(site: MangaSite, url: string): Promise<MangaChapterLink[]> {
  const props = await flamePageProps(site, url);
  const chapters = (props.chapters ?? []) as Array<Record<string, any>>;
  return chapters.map((entry) => ({
    url: `${site.base}/series/${entry.series_id}/${entry.token}`,
    title: `Chapter ${entry.chapter}`,
    number: Number.isFinite(Number(entry.chapter)) ? Number(entry.chapter) : undefined,
  }));
}

async function flamePages(site: MangaSite, url: string): Promise<string[]> {
  const props = await flamePageProps(site, url);
  const chapter = (props.chapter ?? {}) as Record<string, any>;
  const images = (chapter.images ?? {}) as Record<string, { name?: string }>;
  return Object.keys(images)
    .map((key) => Number(key))
    .filter((key) => Number.isFinite(key))
    .sort((a, b) => a - b)
    .map((key) => `${FLAME_CDN}/${chapter.series_id}/${chapter.token}/${images[String(key)]?.name}?${chapter.release_date ?? ''}`)
    .filter((url) => !url.includes('undefined'));
}

// ── MangaBats ───────────────────────────────────────────────────────────────
// `custom_sites.dart`: `manga-list/{latest,hot,new}-manga`, and a search that
// wants the words joined by underscores.

const mangaBatsSeries = /^https:\/\/[^/]+\/manga\/[^/?#]+$/;

function mangaBatsCards($: CheerioAPI, base: string): MangaCard[] {
  const out: MangaCard[] = [];
  $('.list-comic-item-wrap, .story_item, .search-story-item').each((_, element) => {
    const row = $(element);
    const anchor = row.find('h3 a[href], a.list-story-item[href], a[href*="/manga/"]').first();
    const link = absolute(anchor.attr('href'), base);
    if (!link || !mangaBatsSeries.test(link)) return;
    const title = clean(anchor.attr('title'))
      || clean(anchor.text())
      || clean(row.find('h3').first().text())
      || clean(row.find('img').first().attr('alt'));
    if (!title) return;
    out.push({ id: link, url: link, title, cover: imageOf($, row, base) });
  });
  return out;
}

async function mangaBatsList(site: MangaSite, list: string, page: number): Promise<MangaCard[]> {
  const kind = list === 'Popular' ? 'hot-manga' : list === 'New' ? 'new-manga' : 'latest-manga';
  return mangaBatsCards(await enginePage(site, `${site.base}/manga-list/${kind}?page=${page}`), site.base);
}

async function mangaBatsSearch(site: MangaSite, query: string, page: number): Promise<MangaCard[]> {
  const slug = query.toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_+|_+$/g, '');
  return mangaBatsCards(await enginePage(site, `${site.base}/search/story/${slug}?page=${page}`), site.base);
}

async function mangaBatsChapters(site: MangaSite, url: string): Promise<MangaChapterLink[]> {
  const $ = await enginePage(site, url);
  const out: MangaChapterLink[] = [];
  const seen = new Set<string>();
  $('.chapter-list a[href], .row-content-chapter a[href], a[href*="/chapter-"]').each((_, element) => {
    const anchor = $(element);
    const link = absolute(anchor.attr('href'), site.base);
    if (!link || seen.has(link)) return;
    seen.add(link);
    const title = clean(anchor.text()) || clean(anchor.attr('title'));
    out.push({ url: link, title: title || 'Chapter', number: chapterNumberOf(title, link) });
  });
  return out;
}

async function mangaBatsPages(site: MangaSite, url: string): Promise<string[]> {
  const $ = await enginePage(site, url);
  const pages: string[] = [];
  $('.container-chapter-reader img, .reading-chapter-container img, .chapter-content img').each((_, element) => {
    const src = $(element).attr('src') || $(element).attr('data-src') || '';
    const full = absolute(src.trim(), site.base);
    if (full && !pages.includes(full)) pages.push(full);
  });
  return pages;
}

// ── MangaKatana ─────────────────────────────────────────────────────────────
// `custom_sites.dart`: `/latest`, `/new-manga`, `?search=…&search_by=book_name`,
// and the pictures in `var {name} = [...]` keyed by the reader's `data-src`.

const mangaKatanaSeries = /^https:\/\/[^/]*mangakatana[^/]*\/manga\/[^/?#]+\.\d+$/;

async function mangaKatanaList(site: MangaSite, list: string, page: number): Promise<MangaCard[]> {
  const leaf = list === 'New' ? 'new-manga' : 'latest';
  const url = `${site.base}/${leaf}${page > 1 ? `/page/${page}` : ''}`;
  const $ = await enginePage(site, url);
  const out: MangaCard[] = [];
  const seen = new Set<string>();
  $('#book_list a[href], .book_list a[href]').each((_, element) => {
    const anchor = $(element);
    const link = absolute(anchor.attr('href'), site.base);
    if (!link || !mangaKatanaSeries.test(link) || seen.has(link)) return;
    seen.add(link);
    const row = anchor.closest('.item, .book, div');
    const title = clean(row.find('h3 a').first().text()) || clean(anchor.attr('title')) || clean(anchor.text());
    if (!title) return;
    out.push({ id: link, url: link, title, cover: imageOf($, row.length ? row : anchor, site.base) });
  });
  return out;
}

async function mangaKatanaSearch(site: MangaSite, query: string, page: number): Promise<MangaCard[]> {
  const url = `${site.base}${page > 1 ? `/page/${page}` : ''}?search=${encodeURIComponent(query)}&search_by=book_name`;
  const $ = await enginePage(site, url);
  const out: MangaCard[] = [];
  const seen = new Set<string>();
  $('a[href]').each((_, element) => {
    const anchor = $(element);
    const link = absolute(anchor.attr('href'), site.base);
    if (!link || !mangaKatanaSeries.test(link) || seen.has(link)) return;
    seen.add(link);
    const row = anchor.closest('.item, .book, div');
    const title = clean(row.find('h3 a').first().text()) || clean(anchor.text());
    if (!title) return;
    out.push({ id: link, url: link, title, cover: imageOf($, row.length ? row : anchor, site.base) });
  });
  return out;
}

async function mangaKatanaChapters(site: MangaSite, url: string): Promise<MangaChapterLink[]> {
  const $ = await enginePage(site, url);
  const out: MangaChapterLink[] = [];
  $('.chapters tr .chapter a').each((_, element) => {
    const anchor = $(element);
    const link = absolute(anchor.attr('href'), site.base);
    if (!link) return;
    const title = clean(anchor.text());
    out.push({ url: link, title: title || 'Chapter', number: chapterNumberOf(title, link) });
  });
  return out;
}

/** The pictures live in `var {name} = [...]`, named by the reader's `data-src`. */
export function mangaKatanaPagesFromHtml(html: string, base: string): string[] {
  const name = html.match(/data-src',\s*(\w+)\[i\]/)?.[1];
  if (!name) return [];
  const list = html.match(new RegExp(`var\\s+${name}\\s*=\\s*\\[(.*?)\\];`, 's'))?.[1] ?? '';
  return [...list.matchAll(/'([^']+)'/g)]
    .map((match) => absolute(match[1], base))
    .filter(Boolean);
}

async function mangaKatanaPages(site: MangaSite, url: string): Promise<string[]> {
  return mangaKatanaPagesFromHtml(await engineText(site, url), site.base);
}

// ── MangaTown ───────────────────────────────────────────────────────────────
// `custom_sites.dart`: `/latest`, `/hot`, `?name=…`, `/c{n}/` for a chapter's
// number, and one picture per `1.html`, `2.html` page.

const mangaTownSeries = /^https:\/\/[^/]*mangatown[^/]*\/manga\/[^/?#]+\/$/;

async function mangaTownCards(site: MangaSite, url: string): Promise<MangaCard[]> {
  const $ = await enginePage(site, url);
  const out: MangaCard[] = [];
  const seen = new Set<string>();
  $('.manga_pic_list a[href]').each((_, element) => {
    const anchor = $(element);
    const link = absolute(anchor.attr('href'), site.base);
    if (!link || !mangaTownSeries.test(link) || seen.has(link)) return;
    seen.add(link);
    const title = clean(anchor.attr('title')) || clean(anchor.text());
    if (!title) return;
    out.push({ id: link, url: link, title, cover: imageOf($, anchor.closest('li, div'), site.base) });
  });
  return out;
}

async function mangaTownList(site: MangaSite, list: string, page: number): Promise<MangaCard[]> {
  const leaf = list === 'Popular' ? 'hot' : 'latest';
  return mangaTownCards(site, `${site.base}/${leaf}/${page > 1 ? `${page}.htm` : ''}`);
}

async function mangaTownSearch(site: MangaSite, query: string, page: number): Promise<MangaCard[]> {
  return mangaTownCards(site, `${site.base}/search?name=${encodeURIComponent(query)}&page=${page}`);
}

async function mangaTownChapters(site: MangaSite, url: string): Promise<MangaChapterLink[]> {
  const $ = await enginePage(site, url);
  const out: MangaChapterLink[] = [];
  $('ul.chapter_list li a').each((_, element) => {
    const anchor = $(element);
    const link = absolute(anchor.attr('href'), site.base);
    if (!link) return;
    const number = Number(link.match(/\/c(\d+(?:\.\d+)?)/)?.[1]);
    const cleaned = link.split('/c').pop()?.split('/')[0]?.replace(/^0+(?=\d)/, '') ?? '';
    out.push({
      url: link,
      title: `Chapter ${cleaned}`,
      number: Number.isFinite(number) ? number : undefined,
    });
  });
  return out;
}

async function mangaTownPages(site: MangaSite, url: string): Promise<string[]> {
  const $ = await enginePage(site, url);
  const strip: string[] = [];
  $('#viewer img.image').each((_, element) => {
    const src = $(element).attr('src') || '';
    const full = absolute(src.trim(), site.base);
    if (full && !strip.includes(full)) strip.push(full);
  });
  if (strip.length > 1) return strip;
  // One picture per address: `1.html`, `2.html`…, counted by the page select.
  const count = $('.page_select select option')
    .toArray()
    .filter((option) => !clean($(option).text()).toLowerCase().includes('featured')).length;
  if (!count) return strip;
  const dir = url.slice(0, url.lastIndexOf('/') + 1);
  return Array.from({ length: count }, (_, index) => `${dir}${index + 1}.html`);
}


// ── FoxHere ────────────────────────────────────────────────────────────────
// `custom_sites.dart`: FanFox and MangaHere. A chapter's pictures are not in
// the page at all — they are packed JavaScript fetched from `chapterfun.ashx`,
// which `services/jsPacker.ts` decodes.

const FOX_SERIES = /\/manga\/[^/?#]+\/$/;

function foxCards($: CheerioAPI, base: string): MangaCard[] {
  const out: MangaCard[] = [];
  const seen = new Set<string>();
  $('.manga-list-4 a[href], .line-list a[href], .ranking-list a[href], .container a[href]').each((_, element) => {
    const anchor = $(element);
    const link = absolute(anchor.attr('href'), base);
    if (!link || !FOX_SERIES.test(new URL(link, base).pathname) || seen.has(link)) return;
    const row = anchor.closest('li, div');
    const title = clean(anchor.attr('title')) || clean(row.find('.manga-list-4-item-title, .title, p').first().text()) || clean(anchor.text());
    if (!title) return;
    seen.add(link);
    out.push({ id: link, url: link, title, cover: imageOf($, row.length ? row : anchor, base) });
  });
  return out;
}

function foxSearchCards($: CheerioAPI, base: string): MangaCard[] {
  const out: MangaCard[] = [];
  const seen = new Set<string>();
  $('.line-list a[href], .manga-list-4 a[href]').each((_, element) => {
    const anchor = $(element);
    const link = absolute(anchor.attr('href'), base);
    const title = clean(anchor.attr('title')) || clean(anchor.text());
    if (!link || !title || !FOX_SERIES.test(new URL(link, base).pathname) || seen.has(link)) return;
    seen.add(link);
    const row = anchor.closest('li, div');
    out.push({ id: link, url: link, title, cover: imageOf($, row.length ? row : anchor, base) });
  });
  return out;
}

async function foxList(site: MangaSite, list: string, page: number): Promise<MangaCard[]> {
  if (list === 'Popular') {
    if (page > 1) return [];
    return foxCards(await enginePage(site, `${site.base}/ranking/`), site.base);
  }
  const url = site.base.includes('fanfox')
    ? `${site.base}/releases/${page > 1 ? `${page}.html` : ''}`
    : `${site.base}/latest/${page > 1 ? `${page}/` : ''}`;
  return foxCards(await enginePage(site, url), site.base);
}

async function foxSearch(site: MangaSite, query: string, page: number): Promise<MangaCard[]> {
  return foxSearchCards(await enginePage(site, `${site.base}/search?title=${encodeURIComponent(query)}&page=${page}`), site.base);
}

async function foxChapters(site: MangaSite, url: string): Promise<MangaChapterLink[]> {
  const $ = await enginePage(site, url);
  const out: MangaChapterLink[] = [];
  const seen = new Set<string>();
  $('.detail-main-list li a, #chapterlist li a').each((_, element) => {
    const anchor = $(element);
    const link = absolute(anchor.attr('href'), site.base);
    if (!link || seen.has(link)) return;
    seen.add(link);
    const label = clean(anchor.find('.title3, .detail-main-list-main p').first().text());
    const title = label || clean(anchor.attr('title'));
    const number = Number(link.match(/\/c(\d+(?:\.\d+)?)/)?.[1]);
    out.push({ url: link, title: title || `Chapter ${Number.isFinite(number) ? number : ''}`.trim(), number: Number.isFinite(number) ? number : undefined });
  });
  return out;
}

/**
 * A FoxHere chapter's pictures: `chapterfun.ashx` answers packed JavaScript
 * per page, and the picture names are the `pvalue` array inside it. The
 * `dm5_key` on the chapter page is what the script asks for, so a page fetched
 * without it answers nothing.
 */
async function foxPages(site: MangaSite, url: string): Promise<string[]> {
  const html = await engineText(site, url);
  const chapterId = html.match(/var\s+chapterid\s*=\s*(\d+)/)?.[1];
  const count = Number(html.match(/var\s+imagecount\s*=\s*(\d+)/)?.[1]);
  if (!chapterId || !Number.isFinite(count) || count <= 0) return [];
  const key = html.match(/id="dm5_key"[^>]*value="([^"]*)"/)?.[1] ?? '';
  const dir = url.slice(0, url.lastIndexOf('/') + 1);
  const pages: string[] = [];
  for (let page = 1; page <= count; page += 1) {
    let script = '';
    try {
      script = await engineText(site, `${dir}chapterfun.ashx?cid=${chapterId}&page=${page}&key=${key}`, {
        Referer: url, 'X-Requested-With': 'XMLHttpRequest',
      });
    } catch {
      break;
    }
    const unpacked = unpackJs(script) ?? '';
    const prefix = unpacked.match(/var\s+pix\s*=\s*"([^"]*)"/)?.[1] ?? '';
    const first = unpacked.match(/pvalue\[i\]\s*=\s*"([^"]*)"\s*\+\s*pvalue\[i\]/)?.[1];
    const list = unpacked.match(/var\s+pvalue\s*=\s*\[([^\]]*)\]/)?.[1] ?? '';
    const names = [...list.matchAll(/"((?:[^"\\]|\\.)*)"/g)].map((match) => match[1]);
    if (!names.length) continue;
    const full = absolute(`${first ?? prefix}${names[0]}`, site.base);
    if (full && !pages.includes(full)) pages.push(full);
  }
  return pages;
}


// ── MangaHubSite ───────────────────────────────────────────────────────────
// `mangahub.dart`: one app on many mirrors (1Manga, MangaFox.fun, MangaHere.onl,
// MangaHub.us…). Its pages give an `mhub_access` token, its client bundle gives
// the GraphQL `dataSourceKey` for this host, and a chapter's page list arrives
// sealed with a key its own `/api/chapter-crypto` hands out.

const MANGAHUB_SERIES = /\/manga\/[^/?#]+$/;

/** One mirror's token and key, kept for the session: both cost two requests. */
const mangaHubReady = new Map<string, { access: string; code: string }>();
const mangaHubKeys = new Map<string, Uint8Array>();

/** For tests: the mirrors already prepared, and the keys already fetched. */
export function clearMangaHubCache(): void {
  mangaHubReady.clear();
  mangaHubKeys.clear();
}

/**
 * The token and key for one mirror.
 *
 * `pluginFetch` is used here rather than the reader's own path because it is
 * the only fetch in the app that reports **response headers**, and the token is
 * a `set-cookie` header — the page body never carries it.
 */
async function mangaHubPrepare(site: MangaSite): Promise<{ access: string; code: string }> {
  const cached = mangaHubReady.get(site.base);
  if (cached) return cached;
  const page = await pluginFetch(site.base, { timeout: 15000 });
  if (page.status < 200 || page.status >= 300) throw new Error(`MangaHub answered ${page.status}.`);
  const access = mangaHubAccess(page.headers?.['set-cookie'] ?? page.headers?.['Set-Cookie']);
  if (!access) throw new Error('This MangaHub mirror gave no access to its library.');
  const bundle = page.text.match(/src="(\/assets\/client[^"]*)"/)?.[1];
  if (!bundle) throw new Error('This MangaHub mirror changed its pages.');
  const script = await pluginFetch(new URL(bundle, site.base).toString(), { timeout: 20000 });
  const code = mangaHubDataSourceKey(script.text, site.base);
  if (!code) throw new Error('This MangaHub mirror\'s library could not be found.');
  const ready = { access, code };
  mangaHubReady.set(site.base, ready);
  return ready;
}

/** One GraphQL query, with the mirror's token and its own error text. */
async function mangaHubQuery(
  site: MangaSite,
  ready: { access: string; code: string },
  query: string,
): Promise<Record<string, any>> {
  const url = `${site.base}/graphql?query=${encodeURIComponent(query)}`;
  const answer = await pluginFetch(url, { headers: { 'x-mhub-access': ready.access }, timeout: 15000 });
  if (answer.status < 200 || answer.status >= 300) throw new Error(`MangaHub answered ${answer.status}.`);
  let parsed: Record<string, any>;
  try {
    parsed = JSON.parse(answer.text) as Record<string, any>;
  } catch {
    throw new Error('MangaHub answered no JSON.');
  }
  const errors = parsed?.errors;
  if (Array.isArray(errors) && errors.length) throw new Error(String((errors[0] as { message?: unknown })?.message ?? 'MangaHub refused the query.'));
  return (parsed?.data ?? {}) as Record<string, any>;
}

function mangaHubCards($: CheerioAPI, base: string): MangaCard[] {
  const out: MangaCard[] = [];
  const seen = new Set<string>();
  $('a[href*="/manga/"]').each((_, element) => {
    const anchor = $(element);
    const link = absolute(anchor.attr('href'), base);
    if (!link || !MANGAHUB_SERIES.test(new URL(link, base).pathname) || seen.has(link)) return;
    const row = anchor.closest('li, div, article');
    const title = clean(anchor.text()) || clean(row.find('h3, h4, .title').first().text()) || clean(anchor.attr('title'));
    if (!title) return;
    seen.add(link);
    out.push({ id: link, url: link, title, cover: imageOf($, row.length ? row : anchor, base) });
  });
  return out;
}

async function mangaHubList(site: MangaSite, list: string, page: number): Promise<MangaCard[]> {
  const leaf = list === 'Popular' ? 'popular' : 'updates';
  return mangaHubCards(await enginePage(site, `${site.base}/${leaf}${page > 1 ? `?page=${page}` : ''}`), site.base);
}

async function mangaHubSearch(site: MangaSite, query: string, page: number): Promise<MangaCard[]> {
  const url = `${site.base}/search?q=${encodeURIComponent(query)}${page > 1 ? `&page=${page}` : ''}`;
  return mangaHubCards(await enginePage(site, url), site.base);
}

const mangaHubNumber = (value: unknown): string => {
  const number = Number(value);
  if (!Number.isFinite(number)) return String(value ?? '');
  return Number.isInteger(number) ? String(number) : String(number);
};

async function mangaHubChapters(site: MangaSite, url: string): Promise<MangaChapterLink[]> {
  const ready = await mangaHubPrepare(site);
  const slug = url.match(/\/manga\/([^/?#]+)/)?.[1];
  if (!slug) return [];
  const query = `{ manga(x: ${ready.code}, slug: ${JSON.stringify(slug)}) { title, image, author, status, genres, description, chapters { number, title } } }`;
  const data = await mangaHubQuery(site, ready, query);
  const series = data?.manga as Record<string, any> | null | undefined;
  if (!series) throw new Error('This MangaHub mirror does not have that series any more.');
  const rows = Array.isArray(series.chapters) ? (series.chapters as Array<Record<string, unknown>>) : [];
  return rows
    .map((chapter) => {
      const number = mangaHubNumber(chapter.number);
      return {
        url: `${site.base}/chapter/${slug}/chapter-${number}`,
        title: `Chapter ${number}`,
        number: Number.isFinite(Number(chapter.number)) ? Number(chapter.number) : undefined,
      };
    })
    .filter((chapter) => chapter.url.includes('chapter-') && !chapter.url.endsWith('chapter-'));
}

/** A chapter's pictures: the sealed list, opened with the mirror's own key. */
async function mangaHubPages(site: MangaSite, url: string): Promise<string[]> {
  const match = url.match(/\/chapter\/([^/?#]+)\/chapter-([^/?#]+)/);
  if (!match) return [];
  const [, slug, number] = match;
  const ready = await mangaHubPrepare(site);
  const warm = `{ manga(x: ${ready.code}, slug: ${JSON.stringify(slug)}) { title } }`;
  const query = `{ chapter(x: ${ready.code}, slug: ${JSON.stringify(slug)}, number: ${number}) { pages } }`;
  let raw = String((await mangaHubQuery(site, ready, query))?.chapter?.pages ?? '');
  const parts = sealedParts(raw);
  if (parts) raw = await mangaHubOpen(site, ready, parts, warm);
  return mangaHubPageUrls(raw);
}

/**
 * The key for a sealed list, fetched once per mirror.
 *
 * `/api/chapter-crypto` answers `409` until the reader has asked for the series
 * once — a warm-up pass, which is why the caller keeps its `warm` query to send
 * again before retrying.
 */
async function mangaHubOpen(
  site: MangaSite,
  ready: { access: string; code: string },
  parts: string[],
  warm: string,
): Promise<string> {
  const fetchKey = async () => {
    const answer = await pluginFetch(`${site.base}/api/chapter-crypto`, {
      headers: { 'x-mhub-access': ready.access, Accept: 'application/json' },
      timeout: 15000,
    });
    if (answer.status === 409) return false;
    if (answer.status < 200 || answer.status >= 300) throw new Error(`MangaHub gave no key (${answer.status}).`);
    const parsed = JSON.parse(answer.text) as { keyId?: string; key?: string };
    if (!parsed?.keyId || !parsed?.key) return false;
    mangaHubKeys.set(String(parsed.keyId), base64UrlBytes(String(parsed.key)));
    return true;
  };

  let key = mangaHubKeys.get(parts[2]);
  if (!key) {
    if (!(await fetchKey())) {
      await mangaHubQuery(site, ready, warm);
      if (!(await fetchKey())) throw new Error('MangaHub gave no key for this chapter.');
    }
    key = mangaHubKeys.get(parts[2]);
  }
  if (!key) throw new Error('MangaHub gave no key for this chapter.');
  return openSealedList(key, parts);
}


// ── MANGA Plus ──────────────────────────────────────────────────────────────
// `mangaplus.dart`: the website's API lists titles, the app's API answers a
// title's chapters and a chapter's pictures — schema-less protobuf in both
// cases, read by `services/protobuf.ts` in `services/mangaPlus.ts`.

async function mangaPlusCards(site: MangaSite, list: string, query: string): Promise<MangaCard[]> {
  const titles = await mangaPlusTitles();
  const needle = query.trim().toLowerCase();
  const matching = needle
    ? titles.filter((title) => title.title.toLowerCase().includes(needle) || title.author.toLowerCase().includes(needle))
    : list === 'Popular'
      ? [...titles].sort((a, b) => b.order - a.order)
      : titles;
  return matching.map((title) => ({
    id: `${site.base}/titles/${title.id}`,
    url: `${site.base}/titles/${title.id}`,
    title: title.title,
    cover: title.cover,
    author: title.author || undefined,
  }));
}

async function mangaPlusChaptersOf(site: MangaSite, url: string): Promise<MangaChapterLink[]> {
  const titleId = url.split('/').filter(Boolean).pop() ?? '';
  if (!titleId) return [];
  return mangaPlusChapters(titleId, site.base);
}

async function mangaPlusPagesOf(url: string): Promise<string[]> {
  const chapterId = url.split('/').filter(Boolean).pop() ?? '';
  return chapterId ? mangaPlusPages(chapterId) : [];
}

// ── The dispatch ────────────────────────────────────────────────────────────

export async function searchSite(site: MangaSite, query: string, page = 1): Promise<MangaCard[]> {
  switch (site.engine) {
    case 'Madara': return madaraSearch(site, query, page);
    case 'Themesia': return themesiaSearch(site, query, page);
    case 'OneSeries': {
      if (page > 1) return [];
      // One page, one read: the card used to be fetched twice to be searched.
      const card = await oneSeriesCard(site);
      return card && card.title.toLowerCase().includes(query.toLowerCase()) ? [card] : [];
    }
    case 'BloggerSite': return bloggerSearch(site, query, page);
    case 'GigaViewer': return gigaViewerSearch(site, query, page);
    case 'FoOlSlide': return foOlSlideSearch(site, query, page);
    case 'Guya': return page > 1 ? [] : (await guyaAll(site)).filter((card) => card.title.toLowerCase().includes(query.toLowerCase()));
    case 'MangaPark': return mangaParkSearch(site, query, page);
    case 'MangaBats': return mangaBatsSearch(site, query, page);
    case 'MangaKatana': return mangaKatanaSearch(site, query, page);
    case 'MangaTown': return mangaTownSearch(site, query, page);
    case 'FlameComics': return page > 1 ? [] : (await flameAll(site)).filter((card) => card.title.toLowerCase().includes(query.toLowerCase()));
    case 'FoxHere': return foxSearch(site, query, page);
    case 'MangaHubSite': return mangaHubSearch(site, query, page);
    case 'MangaPlus': return page > 1 ? [] : mangaPlusCards(site, 'All', query);
    default: return [];
  }
}

export async function listSite(site: MangaSite, list: string, page = 1): Promise<MangaCard[]> {
  switch (site.engine) {
    case 'Madara': return madaraList(site, list, page);
    case 'Themesia': return themesiaList(site, list, page);
    case 'OneSeries': {
      if (page > 1) return [];
      const card = await oneSeriesCard(site);
      return card ? [card] : [];
    }
    case 'BloggerSite': return bloggerSearch(site, '', page);
    case 'GigaViewer': return page > 1 ? [] : gigaViewerCards(site);
    case 'FoOlSlide': return foOlSlideList(site, list, page);
    case 'Guya': return page > 1 ? [] : guyaAll(site);
    case 'MangaPark': return mangaParkList(site, list, page);
    case 'MangaBats': return mangaBatsList(site, list, page);
    case 'MangaKatana': return mangaKatanaList(site, list, page);
    case 'MangaTown': return mangaTownList(site, list, page);
    case 'FlameComics': return flameList(site, list, page);
    case 'FoxHere': return foxList(site, list, page);
    case 'MangaHubSite': return mangaHubList(site, list, page);
    case 'MangaPlus': return page > 1 ? [] : mangaPlusCards(site, list, '');
    default: return [];
  }
}

export async function chaptersOf(site: MangaSite, url: string): Promise<MangaChapterLink[]> {
  switch (site.engine) {
    case 'Madara': return madaraChapters(site, url);
    case 'Themesia': return themesiaChapters(site, url);
    case 'OneSeries': return oneSeriesChapters(site, url);
    case 'BloggerSite': return bloggerChapters(site, url);
    case 'GigaViewer': return gigaViewerChapters(site, url);
    case 'FoOlSlide': return foOlSlideChapters(site, url);
    case 'Guya': return guyaChapters(site, url);
    case 'MangaPark': return mangaParkChapters(site, url);
    case 'MangaBats': return mangaBatsChapters(site, url);
    case 'MangaKatana': return mangaKatanaChapters(site, url);
    case 'MangaTown': return mangaTownChapters(site, url);
    case 'FlameComics': return flameChapters(site, url);
    case 'FoxHere': return foxChapters(site, url);
    case 'MangaHubSite': return mangaHubChapters(site, url);
    case 'MangaPlus': return mangaPlusChaptersOf(site, url);
    default: return [];
  }
}

export async function pagesOf(site: MangaSite, url: string): Promise<string[]> {
  switch (site.engine) {
    case 'Madara': return madaraPages(site, url);
    case 'Themesia': return themesiaPages(site, url);
    case 'OneSeries': return [];
    case 'BloggerSite': return bloggerPages(site, url);
    case 'GigaViewer': return gigaViewerPages(site, url);
    case 'FoOlSlide': return foOlSlidePages(site, url);
    case 'Guya': return guyaPages(site, url);
    case 'MangaPark': return mangaParkPages(site, url);
    case 'MangaBats': return mangaBatsPages(site, url);
    case 'MangaKatana': return mangaKatanaPages(site, url);
    case 'MangaTown': return mangaTownPages(site, url);
    case 'FlameComics': return flamePages(site, url);
    case 'FoxHere': return foxPages(site, url);
    case 'MangaHubSite': return mangaHubPages(site, url);
    case 'MangaPlus': return mangaPlusPagesOf(url);
    default: return [];
  }
}
